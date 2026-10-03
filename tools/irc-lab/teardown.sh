#!/usr/bin/env bash
# Stop the little internet IRC lab: kill ngircd, the namespace-holding
# sleepers, and the lab-up task; the namespaces vanish with them.
LAB="$HOME/.little-internet-irc"
for f in "$LAB"/pid.*; do
  [ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null && echo "stopped $(basename "$f")"
done
rm -f "$LAB"/pid.*
echo "lab down"
