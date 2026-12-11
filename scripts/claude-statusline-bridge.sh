#!/bin/bash
# Statusline-Bridge für WingDeck.
#
# Claude Code übergibt der Statusline JSON auf stdin, bei Pro/Max inklusive
# rate_limits (five_hour/seven_day mit used_percentage und resets_at).
# Dieses Skript speichert den rate_limits-Teil nach
#   ~/Library/Application Support/WingDeck/claude-usage.json
# und reicht stdin unverändert an die eigentliche Statusline weiter.
#
# Einbindung in ~/.claude/settings.json (bestehende Statusline als Argumente):
#   "statusLine": { "type": "command",
#     "command": "bash \"$HOME/Library/Application Support/WingDeck/bin/claude-statusline-bridge.sh\" bash /pfad/zur/statusline.sh" }

input=$(cat)
out="$HOME/Library/Application Support/WingDeck/claude-usage.json"

printf '%s' "$input" | /usr/bin/python3 -I -c '
import json, os, sys, time
try:
    data = json.load(sys.stdin)
except Exception:
    sys.exit(0)
limits = data.get("rate_limits")
if not isinstance(limits, dict) or not limits:
    sys.exit(0)
path = sys.argv[1]
os.makedirs(os.path.dirname(path), exist_ok=True)
tmp = path + ".tmp"
with open(tmp, "w") as f:
    json.dump({"updated_at": int(time.time()), "rate_limits": limits}, f)
os.replace(tmp, path)
' "$out" 2>/dev/null

if [ $# -gt 0 ]; then
    printf '%s' "$input" | "$@"
fi
