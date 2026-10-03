#!/usr/bin/env bash
# pi-foo-02: chat from "Pi B" on the little internet IRC hub.
LAB="$HOME/.little-internet-irc"
DIR="$(cd "$(dirname "$0")" && pwd)"
[ -f "$LAB/lab.conf" ] && . "$LAB/lab.conf"
if [ -n "${NODE_B:-}" ] && [ -f "$LAB/pid.$NODE_B" ] && \
   kill -0 "$(cat "$LAB/pid.$NODE_B")" 2>/dev/null; then
  :
else
  echo "lab not running - starting it…"
  nohup bash "$DIR/lab-up.sh" > "$LAB/lab-up.out" 2>&1 &
  sleep 3
fi
# shellcheck source=/dev/null
. "$LAB/lab.conf" 2>/dev/null || { echo "lab failed to start - see $LAB/lab-up.out" >&2; exit 1; }
exec sudo nsenter -t "$(cat "$LAB/pid.$NODE_B")" -n -- \
  sudo -u "$(id -un)" irssi -c "$HUB_IP" -p "$IRC_PORT" -n "$NICK_B"
