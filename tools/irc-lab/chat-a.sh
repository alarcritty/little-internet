#!/usr/bin/env bash
# pi-foo-01: chat from "Pi A" on the little internet IRC hub.
# sudo is needed to enter the lab netns from your terminal (real root caps
# apply to every user namespace); irssi itself then runs as your user.
# All values come from ~/.little-internet-irc/lab.conf (written by lab-up.sh).
LAB="$HOME/.little-internet-irc"
DIR="$(cd "$(dirname "$0")" && pwd)"
[ -f "$LAB/lab.conf" ] && . "$LAB/lab.conf"
if [ -n "${NODE_A:-}" ] && [ -f "$LAB/pid.$NODE_A" ] && \
   kill -0 "$(cat "$LAB/pid.$NODE_A")" 2>/dev/null; then
  :
else
  echo "lab not running - starting it…"
  nohup bash "$DIR/lab-up.sh" > "$LAB/lab-up.out" 2>&1 &
  sleep 3
fi
# shellcheck source=/dev/null
. "$LAB/lab.conf" 2>/dev/null || { echo "lab failed to start - see $LAB/lab-up.out" >&2; exit 1; }
exec sudo nsenter -t "$(cat "$LAB/pid.$NODE_A")" -n -- \
  sudo -u "$(id -un)" irssi -c "$HUB_IP" -p "$IRC_PORT" -n "$NICK_A"
