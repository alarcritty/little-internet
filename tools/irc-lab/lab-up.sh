#!/usr/bin/env bash
# Build the little internet IRC lab, run the build-log-03 experiment inside
# it, and hold the lab open.
#   hub: master user+net namespace, bridge libr0 @ $HUB_IP - runs ngircd
#   piA: child net ns @ $PIA_IP        piB: child net ns @ $PIB_IP
# Everything is unprivileged (user namespaces). All privileged work happens
# INSIDE the hub user namespace as mapped root (lab-inner.sh); nsenter is only
# used for network namespaces, never credentials. The lab lives as long as
# this script runs; stop it with teardown.sh. Holders self-expire after 2h.
#
# Prereqs (Arch): sudo pacman -Sy --noconfirm --needed irssi wireshark-cli
#                 yay -S --noconfirm ngircd          # AUR on Arch
# Prereqs (Debian/RPi OS): sudo apt install ngircd irssi tshark
set -euo pipefail

# --- the lab's one config block (each value can be overridden by env) ---------
HUB_IP="${HUB_IP:-10.10.0.254}"
PIA_IP="${PIA_IP:-10.10.0.1}"
PIB_IP="${PIB_IP:-10.10.0.2}"
IRC_PORT="${IRC_PORT:-6667}"
SERVER_NAME="${SERVER_NAME:-irc.little-internet}"
CHANNEL="${CHANNEL:-#little-internet}"
NICK_A="${NICK_A:-pi-foo-01}"
NICK_B="${NICK_B:-pi-foo-02}"
NODE_A="${NODE_A:-piA}"
NODE_B="${NODE_B:-piB}"
BRIDGE="${BRIDGE:-libr0}"

LAB="$HOME/.little-internet-irc"
REPO="$(cd "$(dirname "$0")/../../.." && pwd)"
OUT="$REPO/build-log/captures/03-irc"
mkdir -p "$LAB" "$LAB/bin" "$OUT"

# the single source of truth every other script sources
cat > "$LAB/lab.conf" <<EOF
HUB_IP=$HUB_IP
PIA_IP=$PIA_IP
PIB_IP=$PIB_IP
IRC_PORT=$IRC_PORT
SERVER_NAME=$SERVER_NAME
CHANNEL=$CHANNEL
NICK_A=$NICK_A
NICK_B=$NICK_B
NODE_A=$NODE_A
NODE_B=$NODE_B
BRIDGE=$BRIDGE
EOF

export LAB OUT HUB_IP PIA_IP PIB_IP IRC_PORT SERVER_NAME CHANNEL NICK_A NICK_B NODE_A NODE_B BRIDGE

say() { printf '\n== %s\n' "$*"; }

# --- teardown any previous lab ----------------------------------------------
for f in "$LAB"/pid.*; do
  [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null || true
done
rm -f "$LAB"/pid.*
pkill -f "ngircd -n -f $LAB/ngircd.conf" 2>/dev/null || true
sleep 0.5

# --- ngircd config + motd -----------------------------------------------------
cat > "$LAB/ngircd.conf" <<EOF
[Global]
	Name = $SERVER_NAME
	Info = The little internet IRC hub
	Listen = $HUB_IP
	Ports = $IRC_PORT
	MotdFile = $LAB/motd.txt
	PidFile = $LAB/ngircd.pid

[Channel]
	Name = $CHANNEL
	Topic = where the little internet talks
EOF
cat > "$LAB/motd.txt" <<'EOF'
Welcome to the little internet. You are chatting over virtual Ethernet.
EOF

# --- plain copies of tshark + dumpcap ------------------------------------------
# /usr/bin/dumpcap has file capabilities (cap_net_raw=eip). Executing a file
# with file caps inside an unprivileged user namespace fails with EPERM, so we
# run plain copies (new inodes, no caps): as mapped root in the userns, the
# kernel grants CAP_NET_RAW for the lab netns per-request anyway.
cp -f /usr/bin/tshark /usr/bin/dumpcap "$LAB/bin/" 2>/dev/null || {
  echo "could not copy tshark/dumpcap - are they installed?" >&2
  exit 1
}

# --- the inner script (runs inside the hub user+net namespace) ------------------
cat > "$LAB/lab-inner.sh" <<'INNER'
#!/usr/bin/env bash
set -euo pipefail
ip link set lo up
ip link add "$BRIDGE" type bridge
ip addr add "$HUB_IP/24" dev "$BRIDGE"
ip link set "$BRIDGE" up

make_node() {
  local name="$1" ip="$2"
  unshare -n bash -c 'exec -a li-holder sleep 7200' &
  local pid=$!
  echo "$pid" > "$LAB/pid.$name"
  sleep 0.3
  ip link add "veth-$name" type veth peer name "eth-$name"
  ip link set "eth-$name" netns "$pid"
  ip link set "veth-$name" master "$BRIDGE"
  ip link set "veth-$name" up
  nsenter -t "$pid" -n -- ip link set "eth-$name" name eth0
  nsenter -t "$pid" -n -- ip addr add "$ip/24" dev eth0
  nsenter -t "$pid" -n -- ip link set eth0 up
}
make_node "$NODE_A" "$PIA_IP"
make_node "$NODE_B" "$PIB_IP"

ngircd -n -f "$LAB/ngircd.conf" > "$LAB/ngircd.log" 2>&1 &
echo $! > "$LAB/pid.ngircd"
sleep 1
ss -tln | grep ":$IRC_PORT"
echo "LAB UP (hub ns ready, ngircd listening on $HUB_IP:$IRC_PORT)"

# --- the experiment: captures on all three nodes -----------------------------
PIA=$(cat "$LAB/pid.$NODE_A"); PIB=$(cat "$LAB/pid.$NODE_B")
echo "== captures: hub ($BRIDGE), $NODE_A (eth0), $NODE_B (eth0)"
"$LAB/bin/tshark" -i "$BRIDGE" -f "tcp port $IRC_PORT" -w "$OUT/lesson-03_irc_hub.pcapng" -Q 2>/dev/null &
CAP_HUB=$!
nsenter -t "$PIA" -n -- "$LAB/bin/tshark" -i eth0 -f "tcp port $IRC_PORT" -w "$OUT/lesson-03_irc_piA.pcapng" -Q 2>/dev/null &
CAP_A=$!
nsenter -t "$PIB" -n -- "$LAB/bin/tshark" -i eth0 -f "tcp port $IRC_PORT" -w "$OUT/lesson-03_irc_piB.pcapng" -Q 2>/dev/null &
CAP_B=$!
sleep 2

# --- two IRC clients, hub in the middle ---------------------------------------
echo "== $NODE_B joins and waits; $NODE_A joins, says hello, leaves"
timeout 30 nsenter -t "$PIB" -n -- bash -c '
  exec 3<>/dev/tcp/'"$HUB_IP"'/'"$IRC_PORT"'
  printf "NICK pib\r\nUSER pib 0 * :Pi B\r\n" >&3
  sleep 2
  printf "JOIN '"$CHANNEL"'\r\n" >&3
  sleep 12
  printf "QUIT :goodbye from piB\r\n" >&3
  sleep 1
  cat <&3' > "$OUT/irc-pib.log" 2>&1 &
PIB_JOB=$!

sleep 2
timeout 20 nsenter -t "$PIA" -n -- bash -c '
  exec 3<>/dev/tcp/'"$HUB_IP"'/'"$IRC_PORT"'
  printf "NICK pia\r\nUSER pia 0 * :Pi A\r\n" >&3
  sleep 2
  printf "JOIN '"$CHANNEL"'\r\n" >&3
  sleep 2
  printf "PRIVMSG '"$CHANNEL"' :hello from piA via the hub\r\n" >&3
  sleep 2
  printf "QUIT :goodbye from piA\r\n" >&3
  sleep 1
  cat <&3' | tee "$OUT/irc-pia.log" || true

wait "$PIB_JOB" 2>/dev/null || true
sleep 1
kill "$CAP_HUB" "$CAP_A" "$CAP_B" 2>/dev/null || true
sleep 1
cp "$LAB/ngircd.log" "$OUT/ngircd-server.log"

if grep -q "hello from piA via the hub" "$OUT/irc-pib.log"; then
  echo "RELAY VERIFIED: piA -> hub -> piB"
else
  echo "WARNING: piB never saw piA message"
  exit 1
fi
echo "DEMO DONE"
exec -a li-hub sleep 7200
INNER
chmod +x "$LAB/lab-inner.sh"

# --- run the inner script inside a fresh hub user+net namespace -----------------
say "hub + clients + ngircd + demo (inside the hub namespace)"
unshare -Urn bash "$LAB/lab-inner.sh" > "$LAB/lab-up.out" 2>&1 &
HUB=$!
echo "$HUB" > "$LAB/pid.hub"

# wait for the inner setup to report success
ok=false
for _ in $(seq 1 40); do
  if grep -q "LAB UP" "$LAB/lab-up.out" 2>/dev/null; then ok=true; break; fi
  sleep 0.5
done
if ! $ok; then
  echo "lab failed to come up:" >&2
  cat "$LAB/lab-up.out" >&2
  exit 1
fi

# wait for the demo to finish
ok=false
for _ in $(seq 1 160); do
  if grep -q "DEMO DONE" "$LAB/lab-up.out" 2>/dev/null; then ok=true; break; fi
  sleep 0.5
done
cat "$LAB/lab-up.out"
$ok || { echo "demo did not complete" >&2; exit 1; }

echo "$$" > "$LAB/pid.labup"
printf 'LAB UP: hub=%s %s=%s %s=%s ngircd=%s (pid files + lab.conf in %s)\n' \
  "$HUB" "$NODE_A" "$(cat "$LAB/pid.$NODE_A")" "$NODE_B" "$(cat "$LAB/pid.$NODE_B")" \
  "$(cat "$LAB/pid.ngircd")" "$LAB"

# Hold the lab open: keep this task running so the harness never reaps the
# namespace holders. teardown.sh kills this process.
exec -a li-labup sleep 7200
