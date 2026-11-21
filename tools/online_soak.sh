#!/usr/bin/env bash
# Online bot soak: a local paper_server plus N headless bot clients (--net-bot) on one level for some seconds,
# then the kills from the server log. Compare with the offline soak (same level, same number of bots):
#   godot --headless --path . --fixed-fps 120 --quit-after 7200 -- --level levels/<map>.level --soak --mute
#
#   tools/online_soak.sh [level=arena_01] [bots=5] [seconds=60] [port=27890]
# Needs server/paper_server (cd server && dub build). Logs go to a temp dir that is printed at the end.
set -uo pipefail
cd "$(dirname "$0")/.."
LEVEL=${1:-arena_01}; N=${2:-5}; T=${3:-60}; PORT=${4:-27890}
OUT=$(mktemp -d)
server/paper_server --level "levels/$LEVEL.level" --port "$PORT" --rules data/tuning.json > "$OUT/server.log" 2>&1 &
SERVER=$!
sleep 0.3
BOTS=()
for k in $(seq 1 "$N"); do
    godot --headless --path . -- --connect "127.0.0.1:$PORT" --net-bot --mute --name "Bot$k" > "$OUT/bot$k.log" 2>&1 &
    BOTS+=($!)
done
sleep "$T"
kill "$SERVER"; wait "$SERVER" 2>/dev/null
sleep 2   # the bots quit when the server says goodbye
kill "${BOTS[@]}" 2>/dev/null; wait 2>/dev/null
echo "$LEVEL, $N bots, $T s: $(grep -c 'kill:' "$OUT/server.log") kills ($(grep -o 'weapon [0-9]*' "$OUT/server.log" | sort | uniq -c | awk '{printf "%s x weapon %s  ", $1, $3}'))"
echo "logs: $OUT"
