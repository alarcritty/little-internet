# Build log 03: Two Pis, one room

So far, every conversation on the little internet has been a private affair.
One Pi ARPs for the other's address, gets its MAC, and the two exchange ping
after ping, point to point. `10.10.0.1` asks `10.10.0.2`, `10.10.0.2` answers
`10.10.0.1`. Nobody else is invited, and nobody else would even understand
what they're saying to each other.

But chat doesn't work that way. I don't want `pi-foo-01` to *ping* `pi-foo-02`.
I want to sit at one Pi, type a message, and have it appear on the other Pi
while I watch the whole conversation in both places. I want a *room*.

Today's question: *how do more than two hosts share one conversation?*

The answer is a protocol from 1988 that predates the web as we know it: IRC,
the Internet Relay Chat. And in its architecture is the exact shape the little
internet has been missing - the hub.

## The shape of the thing

A ping conversation has two ends. An IRC conversation has three kinds of
participants: the **server** (one), the **clients** (many), and the
**channels** (the rooms the clients gather in). Clients never talk to each
other. Every line of text travels from a client to the server, and the server
relays it to everyone else in the channel. One copy in, many copies out.

That server - the room, the relay, the hub - is exactly the job for the third
Pi. `pi-foo-dhcp` already sits at the center of the network handing out
addresses; now it also hosts the room everyone chats in. Meanwhile
`pi-foo-01` and `pi-foo-02`, whose conversations have been point-to-point
until now, become spokes.

There's another first hiding in this lesson: IRC rides on **TCP**, and the
little internet has never spoken TCP before. ARP, ICMP, DHCP - all one-off
messages or UDP datagrams, fire and forget. TCP is a *connection*: before any
chat, the two ends must shake hands.

## The plan

| Pi | Address | Job | Software |
| --- | --- | --- | --- |
| `pi-foo-01` | `10.10.0.1` | IRC client | [irssi](https://irssi.org/) |
| `pi-foo-02` | `10.10.0.2` | IRC client | irssi |
| `pi-foo-dhcp` | `10.10.0.254` | IRC server - the hub | [ngIRCd](https://ngircd.barton.de/) |

`ngIRCd` is the right server for this network: tiny, one config file, very
happy on a Pi. `irssi` is the classic terminal IRC client - at home on
headless Pis over SSH.

## Setting up the hub

On `pi-foo-dhcp`, the hub:

```shell
sudo apt install ngircd
sudo cp /etc/ngircd.conf /etc/ngircd.conf.bak
```

And then the whole config, `/etc/ngircd.conf`:

```conf
[Global]
	Name = irc.little-internet
	Info = The little internet IRC hub
	Listen = 10.10.0.254
	Ports = 6667
	MotdFile = /etc/ngircd/ngircd.motd

[Channel]
	Name = #little-internet
	Topic = where the little internet talks
```

Three details matter:

- **`Listen = 10.10.0.254`** pins the IRC server to the Ethernet address. The
  little internet stays on the wires; Wi-Fi remains the management path, just
  like the image's isolation rule enforces. (And no firewall changes are
  needed - the image leaves `eth0` wide open on purpose.)
- **The server name needs a dot.** My first attempt used `Name =
  little-internet`, and ngIRCd refused to start: `No (valid) server name
  configured`. IRC keeps server names and nicknames apart by shape - servers
  always contain a dot, nicks never do. `irc.little-internet` it is, which is
  also the name DNS will resolve one day.
- **The `[Channel]` block pre-creates the room**, so both Pis walk into a
  channel that already exists instead of racing to be first.

A message of the day, and the hub is live:

```shell
echo "Welcome to the little internet. You are chatting over Ethernet." | sudo tee /etc/ngircd/ngircd.motd
sudo systemctl restart ngircd
sudo systemctl status ngircd        # active (running)?
ss -tln | grep 6667                 # 10.10.0.254:6667
```

One boot-order gotcha: ngIRCd binds to `10.10.0.254`, an address that only
exists while the Ethernet cable is in. Boot the hub with the cable unplugged
and the service fails to start - so keep the ritual from build log 02:
`sudo systemctl stop ngircd` before pulling cables, `start` once assembled.

## Setting up the clients

On both `pi-foo-01` and `pi-foo-02`:

```shell
sudo apt install irssi
irssi -c 10.10.0.254 -n pi-foo-01   # pi-foo-02 on the other Pi
/join #little-internet
```

There's no DNS on the little internet yet, so we connect by IP. Naming the
nick after the hostname keeps the hardware identity visible in the room.

## The room in the middle

The physical Pis were powered off while this entry was written, so I ran the
experiment in the repo's virtual-lab style: three network namespaces at the
same addresses, the same software, the same config file - and captures from
all three nodes, which is the part that makes IRC visible. The commands are
identical to the hardware runbook above; the frames below are as real as any
frames can be without copper.

First, captures on all three nodes, filtered to IRC's port:

```shell
# on pi-foo-01, pi-foo-02, and pi-foo-dhcp
tsharkie lesson-03_irc_$(hostname).pcapng -f 'tcp port 6667'
```

Then `pi-foo-02` connects and joins the room, followed by `pi-foo-01`, who
says hello and leaves. Here is everything `pi-foo-02` received, from
[its transcript](captures/03-irc/irc-pib.log):

```text
:irc.little-internet 001 pib :Welcome to the Internet Relay Network pib!~pib@10.10.0.2
:irc.little-internet 002 pib :Your host is irc.little-internet, running version ngircd-27 (x86_64/pc/linux-gnu)
...
:irc.little-internet 353 pib = #little-internet :pib
:irc.little-internet 366 pib #little-internet :End of NAMES list
:pia!~pia@10.10.0.1 JOIN :#little-internet
:pia!~pia@10.10.0.1 PRIVMSG #little-internet :hello from piA via the hub
:pia!~pia@10.10.0.1 QUIT :"goodbye from piA"
```

Look at the last three lines. `piB` was alone in the room (`NAMES :pib`),
then - without `piB` doing anything - `pia` *appears*, says hello, and
leaves. The `:pia!~pia@10.10.0.1` prefix doesn't mean the lines came *from*
`10.10.0.1` on the wire; it means the server stamped them with the sender's
identity before relaying. Which brings us to the frames.

## The hub, visible in the frames

[The hub's capture](captures/03-irc/lesson-03_irc_hub.pcapng) opens with the
little internet's first TCP handshake:

```
 1 |    0.000 | 10.10.0.2   → 10.10.0.254  TCP  SYN     33932 → 6667
 2 |    0.000 | 10.10.0.254 → 10.10.0.2    TCP  SYN, ACK 6667 → 33932
 3 |    0.000 | 10.10.0.2   → 10.10.0.254  TCP  ACK     33932 → 6667
```

Three frames to establish a connection: `piB` asks, the hub agrees, `piB`
confirms. Only then does IRC begin - `NICK`, `USER`, `JOIN`, `PRIVMSG`, all
of it readable plaintext in the frames. TCP is a conversation *about* a
conversation.

And in frame 14, `piA` shows up the same way - a SYN of its own, from
`10.10.0.1` to `10.10.0.254`. Both spokes converge on the hub; they never
touch each other.

The proof is in one message, seen from both ends. `piA`'s "hello" leaves
[piA's wire](captures/03-irc/lesson-03_irc_piA.pcapng) like this:

```
 14 | eth.src 0e:4e:7c:27:bc:29 → eth.dst 56:d1:9b:fb:79:6f | 10.10.0.1 → 10.10.0.254
```

`piA`'s MAC on the left, the **hub's bridge MAC** (`56:d1:9b:fb:79:6f`) as the
destination. piA's words are addressed to the hub, not to piB - piA doesn't
even need piB's MAC.

The same message arrives at
[piB's wire](captures/03-irc/lesson-03_irc_piB.pcapng):

```
 16 | eth.src 56:d1:9b:fb:79:6f → eth.dst e2:25:36:85:e7:76 | 10.10.0.254 → 10.10.0.2
```

The hub's MAC as the *source* this time, and piB's MAC as the destination.
One MAC - `56:d1:9b:fb:79:6f` - is the destination on one Pi and the source
on the other. The relay isn't an abstraction; it's right there at Layer 2.

And [the server's log](captures/03-irc/ngircd-server.log) shows the hub's own
view - it alone saw both sides:

```text
[140882:6    0] Created pre-defined channel "#little-internet", mode "P"
[140882:6   11] Connection 9 with "10.10.0.1:54990" closed (in: 0.1k, out: 1.8k).
[140882:6   17] Connection 8 with "10.10.0.2:33932" closed (in: 0.1k, out: 2.0k).
```

That's the whole architecture in three facts: a room created in advance, two
clients connected, and every byte of chat passing through the middle.

## What changed on the little internet

- **Peer-to-peer became hub-and-spoke.** ARP and ping need exactly two ends;
  IRC proves a third role exists on a network: the node everyone sends
  everything to, so everyone can see what everyone says.
- **The little internet speaks TCP.** The three-way handshake - SYN,
  SYN-ACK, ACK - is the first *connection* in any capture so far, and it
  happens before a single word of chat. UDP shouts; TCP shakes hands first.
- **The application layer is readable.** Every IRC command crossed the wire
  in plaintext: `NICK pia`, `USER pia 0 * :Pi A`, `JOIN #little-internet`,
  `PRIVMSG #little-internet :hello from piA via the hub`. The protocol *is*
  the text. `tshark -z follow,tcp,ascii` reassembles the whole conversation
  into a script you can read.
- **Only the hub sees everything.** Each client's capture contains its own
  words plus the hub's relays; the hub's capture contains both sides. That's
  what being the hub means.

## What's next

- **What if there are two rooms?** IRC servers can link to each other and
  relay between servers, not just between clients - an internet of rooms, in
  miniature. That would look an awful lot like Phase 3.
- **TLS on 6697.** ngIRCd can serve both; the moment it does, `follow,tcp,
  ascii` stops working, which is its own lesson in what encryption hides.
- **DNS.** Once the little internet has a DNS server, both Pis connect to
  `irc.little-internet` instead of an IP - the name I gave the hub today.

## Run it yourself

Hardware: follow the commands above on the three Pis. Everything is already
reproducible with the existing image.

No hardware handy? The virtual version of this build log lives in
[`tools/irc-lab/`](../tools/irc-lab/): one command builds the three-namespace
lab at the same addresses, runs this experiment end to end, saves the
captures into `build-log/captures/03-irc/`, and leaves the room open. Then
open three terminals: `chat-a.sh` and `chat-b.sh` for the two ends, and
`hub-watch.sh` for the hub's eye - every frame crossing the bridge, with the
TCP payload decoded to text, so you can watch a message leave one client,
enter the hub, and get relayed to the other.
