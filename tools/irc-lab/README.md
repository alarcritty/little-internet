# The IRC lab: two clients, one hub

A three-node "little internet" in network namespaces for build log 03: an IRC
hub and two clients, at the same addresses the real Pis use.

| Node | Address | Role |
|---|---|---|
| hub (master namespace, bridge `libr0`) | `10.10.0.254` | ngircd - the room |
| `piA` (child namespace) | `10.10.0.1` | irssi client |
| `piB` (child namespace) | `10.10.0.2` | irssi client |

The hub runs the same `ngircd.conf` the hardware runbook uses: server name
`irc.little-internet`, port 6667 on `10.10.0.254`, pre-created channel
`#little-internet`. Everything is unprivileged (user namespaces); no root.

```bash
./lab-up.sh      # builds the lab, runs the demo, holds the lab open (~1 min)
```

The demo captures `tcp port 6667` on all three nodes and drives two scripted
IRC clients: `piB` joins and waits, `piA` joins, says hello, leaves. Captures
and transcripts land in `build-log/captures/03-irc/` and the relay is verified
(`RELAY VERIFIED: piA -> hub -> piB`).

Then chat for real, from three terminals:

```bash
# terminal 1          # terminal 2          # terminal 3
./chat-a.sh           ./chat-b.sh           ./hub-watch.sh
```

`irssi` connects as `pi-foo-01` / `pi-foo-02`; type to talk, `/join
#little-internet` to enter the room, `/quit` to leave. Terminal 3 is the
hub's eye: **every packet** crossing the bridge, decoded in full - Ethernet,
IP, TCP, ARP, and the IRC text - with the raw hex and ASCII of the frame
itself, from the ARP introduction to the final FIN. Prefer one line per
frame? `./hub-watch.sh --short` prints compact rows (amber = ARP, cyan =
hub relays) with the payload decoded to text. The launchers ask for your
sudo password: `sudo nsenter` is how a terminal outside the user namespace
enters the lab's network namespace, then irssi/tshark do their thing. Stop
everything with `./teardown.sh` (holders also self-expire after 2h).

## Prerequisites

- Linux with unprivileged user namespaces (`kernel.unprivileged_userns_clone=1`)
- Arch: `sudo pacman -Sy --noconfirm --needed irssi wireshark-cli`, then
  `yay -S --noconfirm ngircd` (ngircd lives in the AUR now, not `extra`)
- Debian / Raspberry Pi OS: `sudo apt install ngircd irssi tshark`

## Configuration

Nothing is hardcoded. `lab-up.sh` has one config block at the top; every
value has a default and can be overridden by environment variable:

```bash
HUB_IP=10.10.0.200 IRC_PORT=6668 ./lab-up.sh
```

| Variable | Default | Meaning |
|---|---|---|
| `HUB_IP` | `10.10.0.254` | hub / ngircd listen address |
| `PIA_IP` / `PIB_IP` | `10.10.0.1` / `10.10.0.2` | client addresses |
| `IRC_PORT` | `6667` | IRC port (also the capture filter) |
| `SERVER_NAME` | `irc.little-internet` | ngircd server name (needs a dot) |
| `CHANNEL` | `#little-internet` | pre-created room |
| `NICK_A` / `NICK_B` | `pi-foo-01` / `pi-foo-02` | irssi nicks |
| `NODE_A` / `NODE_B` | `piA` / `piB` | namespace + pid-file names |
| `BRIDGE` | `libr0` | hub bridge interface |

The resolved values are written to `~/.little-internet-irc/lab.conf`, which
`chat-a.sh`, `chat-b.sh`, and `hub-watch.sh` all source - one source of truth.

## Notes from the field

- `ngircd` rejects server names without a dot - `Name = little-internet` fails,
  `Name = irc.little-internet` starts. IRC keeps server names and nicknames
  apart by shape.
- `/usr/bin/dumpcap` carries file capabilities, which cannot be honored inside
  an unprivileged user namespace (exec fails with EPERM). The lab runs plain
  copies from `~/.little-internet-irc/bin/` instead; as mapped root in the
  hub's user namespace, the kernel grants `CAP_NET_RAW` per-request.
- `nsenter -U` (entering a foreign user namespace) fails on some kernels with
  `setgroups: Operation not permitted`; the lab never changes credentials via
  nsenter - all privileged work happens inside the hub namespace, and the chat
  launchers use `sudo nsenter` from outside.
