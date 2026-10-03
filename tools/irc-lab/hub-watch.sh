#!/usr/bin/env bash
# The hub's eye: EVERY packet crossing the room (the hub bridge), decoded in
# FULL - Ethernet, IP, TCP, ARP, and the IRC text - plus the raw hex and
# ASCII of the frame itself, streamed in real time (flushed per packet).
# Watch each packet that operates through the hub, from the ARP introduction
# to the final FIN.
#
#   ./hub-watch.sh           full packet decode + raw bytes (default)
#   ./hub-watch.sh --short   one compact row per frame (decoded payload text)
#
# Terminal 3 alongside chat-a.sh and chat-b.sh. All values come from
# ~/.little-internet-irc/lab.conf (written by lab-up.sh).
LAB="$HOME/.little-internet-irc"
DIR="$(cd "$(dirname "$0")" && pwd)"
if [ -f "$LAB/pid.hub" ] && kill -0 "$(cat "$LAB/pid.hub")" 2>/dev/null; then
  :
else
  echo "lab not running - starting it…"
  nohup bash "$DIR/lab-up.sh" > "$LAB/lab-up.out" 2>&1 &
  sleep 3
fi
# shellcheck source=/dev/null
. "$LAB/lab.conf" 2>/dev/null || { echo "lab failed to start - see $LAB/lab-up.out" >&2; exit 1; }
HUB="$(cat "$LAB/pid.hub")"
FILTER="arp or tcp port $IRC_PORT"

if [ "${1:-}" = "--short" ]; then
  echo "watching the hub ($BRIDGE @ $HUB_IP) - one row per frame, Ctrl+C to stop"
  sudo nsenter -t "$HUB" -n -- \
    tshark -l -n -i "$BRIDGE" -f "$FILTER" \
    -T fields -e frame.time_relative \
    -e ip.src -e ip.dst \
    -e arp.opcode -e arp.src.proto_ipv4 -e arp.dst.proto_ipv4 -e arp.src.hw_mac \
    -e tcp.stream -e tcp.flags.str -e tcp.payload 2>/dev/null |
  while IFS=$'\t' read -r t ips ipd op arps arpd arpmac stream flags payload; do
    if [ -n "$op" ]; then
      if [ "$op" = "1" ]; then text="ARP request: who has $arpd? tell $arps"
      else                      text="ARP reply: $arps is at $arpmac"; fi
      printf '\033[33m%8s  %-3s %-12s -> %-12s  %-12s %s\033[0m\n' \
        "${t:0:8}" "-" "$arps" "$arpd" "" "$text"
    else
      text=""
      if [ -n "$payload" ]; then
        text=$(printf '%s' "$payload" | xxd -r -p 2>/dev/null | tr '\r' ' ' | tr -d '\000-\037\177')
      fi
      if [ "$ips" = "$HUB_IP" ]; then color=$'\033[36m'; else color=""; fi
      printf '%b%8s  %-3s %-12s -> %-12s  %-12s %s\033[0m\n' \
        "$color" "${t:0:8}" "${stream:--}" "$ips" "$ipd" "$flags" "$text"
    fi
  done
  exit 0
fi

echo "watching the hub ($BRIDGE @ $HUB_IP) - full packet decode, real time, Ctrl+C to stop"
exec sudo nsenter -t "$HUB" -n -- \
  tshark -l -n -V -x -i "$BRIDGE" -f "$FILTER"
