#!/usr/bin/env bash
# Builds paper_server and the paper_bot test client, runs the unit tests, then runs the server and the
# scenario (two clients, one of them losing 30 % of its datagrams). Exits non-zero on any failure.
set -euo pipefail
cd "$(dirname "$0")"

PORT="${PORT:-$((27600 + RANDOM % 300))}"
TMP="$(mktemp -d)"
SERVER_PID=""
cleanup() {
    if [[ -n "$SERVER_PID" ]] && kill -0 "$SERVER_PID" 2>/dev/null; then kill "$SERVER_PID"; wait "$SERVER_PID" || true; fi
    rm -rf "$TMP"
}
trap cleanup EXIT

echo "== unit tests"
dub test -q

echo "== build"
dub build -q
dub build -q -c client

# Short timers so the scenario runs in ~20 s. camera.fov is a client-only key, passed through untouched.
cat > "$TMP/rules.json" <<'JSON'
{
	"char.max_health": 100,
	"char.respawn_time": 1,
	"game.frag_limit": 3,
	"game.pickup_respawn": 3,
	"game.health_respawn": 2,
	"game.health_amount": 25,
	"camera.fov": 80
}
JSON

echo "== server on UDP $PORT"
./paper_server --level ../levels/arena_01.level --port "$PORT" --rules "$TMP/rules.json" > "$TMP/server.log" 2>&1 &
SERVER_PID=$!
sleep 0.3
kill -0 "$SERVER_PID" || { cat "$TMP/server.log"; echo "server did not start"; exit 1; }

echo "== scenario"
status=0
./paper_bot --port "$PORT" --level ../levels/arena_01.level --rules "$TMP/rules.json" --loss 0.3 || status=$?

kill -INT "$SERVER_PID"
wait "$SERVER_PID" || true
SERVER_PID=""
echo "== server log"
cat "$TMP/server.log"

if [[ $status -ne 0 ]]; then echo "== FAILED"; exit "$status"; fi
grep -q "kill: " "$TMP/server.log" || { echo "server log has no kills"; exit 1; }
grep -q "round over: winner" "$TMP/server.log" || { echo "server log has no match end"; exit 1; }
echo "== ALL PASSED"
