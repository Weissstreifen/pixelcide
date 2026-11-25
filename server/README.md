# paper_server

Dedicated UDP server for Paper Arena. It implements protocol version 1 from `docs/net_protocol.md`. It is a
headless D program: Phobos sockets only, no window, no Parin/raylib.

## Build

```sh
cd server && dub build                                # debug build -> server/paper_server
cd server && dub build --compiler=ldc2 -b release     # optimized build for a VPS
```

It needs the openD toolchain (`dmd` / `ldc2` from `~/Programs/opend/bin`) and `dub`. Level files are read with
`../common/source/paper/levelfile.d`, which `dub.json` adds to the source and import paths.

## Run

```sh
cd server
./paper_server --level ../levels/atoll.level
./paper_server --level ../levels/atoll.level --port 27500 --rules ../data/tuning.json --max-players 16
```

| flag | default | meaning |
|---|---|---|
| `--level <path>` | required | level file. Clients get its file stem as `level_name` and the FNV-1a 32 hash of its bytes as `level_hash`, and must have the same file. |
| `--port <n>` | 27500 | UDP port (IPv4, all interfaces) |
| `--rules <path>` | none | rules file, see below |
| `--max-players <n>` | 16 | player slots (ids `0 .. n-1`), 1-254 |
| `--commands <list>` | none | chat commands players may use (comma separated). `bot`: `/bot add` and `/bot remove <name>` start a vote; every human player gets the question (keys 1 = yes, 2 = no, or `/yes` `/no`); more than half saying yes runs it. Needs `--bot-cmd`. In the Docker package: `SERVER_COMMANDS` in `.env` |
| `--ranked` | off | a ranked server: no chat commands at all |
| `--help` | | print usage |

Joins, leaves (left / timed out / kicked), kills, match ends and restarts are logged to stdout with timestamps.
Ctrl+C or SIGTERM sends BYE to every client and exits.

## Rules file

`--rules` takes a JSON object with flat, dotted keys. This is the format the Feel Studio saves to
`data/tuning.json`, for example `{"char.max_health": 150, "game.frag_limit": 10}`.

- The **raw file text** goes unchanged to every client in ACCEPT (`str16 rules`, so at most 65535 bytes). The
  clients apply it on top of their defaults, except `camera.*` and `game.volume`. Without `--rules` the server
  sends `{}`.
- The server reads these keys itself. A missing key keeps its default:

| key | default | used for |
|---|---|---|
| `char.max_health` | 100 | spawn health, cap for health pickups |
| `char.respawn_time` | 2 | seconds from KILL to SPAWN |
| `game.frag_limit` | 25 | frags to win. 0 means endless. |
| `game.pickup_respawn` | 15 | seconds until a weapon, ammo or grenade pickup comes back |
| `game.health_respawn` | 20 | seconds until a `health` pickup comes back |
| `game.health_amount` | 25 | health added by a `health` pickup |

The server rejects a file that is not valid JSON or not an object at startup. It ignores all other keys.

## Behaviour notes

- 60 Hz loop on one thread. Each tick every client gets one DATA packet with its unacked reliable messages (oldest
  first, up to 1200 bytes for header + reliable part; the oldest is always sent even if it is bigger), queued
  PONGs and a SNAPSHOT.
- A client with more than 2000 unacked reliable messages is dropped (BYE). A client that sends nothing for 5 s
  is dropped (BYE).
- On connect: JOIN of every player (the new one included) to the new client, JOIN of the new player to the
  others, then SCORES, ITEMS and MATCH to the new client, then SPAWN (spawn_seq 1) to everyone.
- Spawn point: the farthest from the living players' last known positions, plus a random 0-8 m score bonus.
  Position is the spawn line + (0, 0.05, 0), yaw in radians.
- After every KILL the server also sends SCORES to everyone.
- HIT is rate limited to 60 per second per client (sliding 1 s window). The rest are ignored. Damage is clamped
  to 0..400.
- Between MATCH over and the restart (5 s), HIT and SELF_DAMAGE are ignored.

## Tests

```sh
cd server && ./test.sh
```

`test.sh` runs the unit tests (`dub test`) and builds the server and the test client (`dub build -c client` ->
`paper_bot`). It then starts the server with a rules file that uses short timers and runs the scenario in
`source/bot_client.d`. Two clients connect, and one of them drops 30 % of the datagrams it receives and sends.
The scenario checks REJECT, ACCEPT, the join sequence, SNAPSHOT, PING/PONG, the HIT rate limit, damage, KILL,
respawn timing, SCORES, pickups and HEALTH, item respawn, suicide, FIRE/GRENADE/EXPLODE relay, chat ordering,
frag limit and restart, BYE and timeout. It also checks that both clients handled the identical broadcast message
stream. The script exits non-zero on any failure.

To watch the server by hand: `./paper_bot --port 27500 --idle 10 --name Bob --loss 0`. The bot connects, prints
every reliable message it gets for 10 s, then sends BYE.
