# Network protocol (version 3)

UDP, one dedicated server (`server/`, D) and up to 16 Godot clients. Default port **27500**.

## Authority: no input delay

The goal is that a player with a good connection never feels the network:

- **Movement is client authoritative.** Every client simulates its own fighter exactly like offline and sends
  its state 60 times a second. No input ever waits for the server, there is nothing to correct.
- **Shots are judged by the shooter** against what the shooter sees on screen (remote fighters drawn slightly in
  the past, see interpolation). The shooter shows the hit marker at once and sends a `HIT` claim. This is
  "favor the shooter": what you hit is what you hit.
- **Grenade blasts are judged by the victim.** The thrower's client owns the grenade and announces where it
  exploded; every client applies damage and knockback to its *own* fighter and reports the damage. Knockback is
  therefore felt without delay too.
- **The server owns the match:** health, deaths, frags, the frag limit, who respawns where, and which pickups are
  available. It sanity checks claims (attacker and target alive, damage below a cap, rate limits).

Remote fighters are drawn with interpolation in the *sender's* timeline: each state carries the sender's clock,
the receiver estimates the clock offset and plays the states back with a small adaptive delay (one send interval
plus twice the measured jitter, 25-120 ms). If a state is late, the fighter is extrapolated for up to 100 ms.

## Packets

All numbers little endian. `f32` float, `u8/u16/u32` unsigned, `i16` signed, `vec3` = 3 x f32,
`str8` = u8 length + UTF-8 bytes, `str16` = u16 length + bytes. Every packet starts with

```
u32 magic = 0x31504150  ("PAP1")
u8  kind
```

| kind | name | direction | body |
|---|---|---|---|
| 1 | CONNECT | c -> s | `u16 version (=3; a different one gets REJECT)`, `str8 name`, `u8 color`, optional `u8 flags` (bit 0: a bot the server started) . Resent every 250 ms until ACCEPT or REJECT. |
| 2 | ACCEPT | s -> c | `u8 your_id`, `u32 token`, `str8 level_name` (file stem, e.g. `atoll`), `u32 level_hash` (FNV-1a 32 of the level file bytes), `str16 rules` (JSON object of tuning overrides, `{}` if none) |
| 3 | REJECT | s -> c | `str8 reason` |
| 4 | DATA | both | see below |
| 5 | BYE | both | `u32 token` (c -> s; s -> c on kick / shutdown) |

A repeated CONNECT from an address that is already connected gets the same ACCEPT again (the first one may be
lost). A client that sends nothing for 5 s is dropped.

### DATA

```
u32 token                 # the client's token (both directions)
u32 ack                   # highest reliable seq received in order from the other side
u8  reliable_count
  reliable_count x { u32 seq, u16 len, len bytes message }
u8  unreliable_count
  unreliable_count x { u16 len, len bytes message }
```

Reliable messages are numbered per direction from 1. The sender puts *every* message the other side has not
acked yet into each DATA packet (oldest first, as many as fit into 1200 bytes) until it is acked. The receiver
handles a message only if `seq == last_handled + 1`, so they arrive exactly once and in order. Both sides send a
DATA packet at least 60 times a second (the client with its state, the server with its snapshot), which also
carries the acks.

Every message starts with a `u8` type.

### Client -> server, reliable

| type | name | body |
|---|---|---|
| 10 | HIT | `u8 target`, `f32 damage`, `u8 weapon`, `u8 head (0/1)` |
| 11 | SELF_DAMAGE | `u8 attacker (255 = none)`, `f32 damage`, `u8 weapon` (grenade blasts, falling out of the world) |
| 12 | FIRE | `u8 weapon`, `vec3 origin`, `u8 n`, `n x { vec3 end, u8 what (0 nothing, 1 wall, 2 fighter) }` |
| 13 | GRENADE | `u16 gid`, `vec3 pos`, `vec3 vel`, `f32 fuse` |
| 14 | EXPLODE | `u16 gid`, `vec3 pos`, `u8 kind` (0 grenade, 1 rocket; optional, missing = grenade) |
| 15 | PICKUP | `u16 item` (index of the pickup line in the level file) |
| 16 | CHAT | `str8 text` (a line starting with `/` is a command for the server, not said to anyone: `/bot add`, `/bot remove <name>`, `/yes`, `/no`, `/help`; only the commands the server has on, `--commands`, never on `--ranked` servers; the server answers with a CHAT from 255) |
| 18 | ROCKET | `u16 gid`, `vec3 pos`, `vec3 velocity` (a rocket was fired; its EXPLODE uses the same gid) |
| 19 | BOLT | `u16 gid`, `vec3 pos`, `vec3 velocity` (a crossbow bolt was fired; its hit is a normal HIT claim) |
| 20 | BOLT_STUCK | `u16 gid`, `vec3 tip`, `vec3 dir` (your bolt stuck in the world; everyone places it exactly there) |
| 21 | NAME | `str8 name` (a new name, BBCode allowed; clients clean it before showing it) |
| 24 | VOTE | `u8 vote_id`, `u8 yes` (our answer to the running vote; asking counts as yes) |
| 23 | MAP_REQUEST | `str8 name` (we don't have this version of the server's level: send it; only levels of the server's rotation, at most one download every 3 s) |
| 22 | SAW | `u16 gid`, `vec3 pos`, `vec3 vel` (you threw a saw blade; others fly and bounce a ghost of it, your client judges its hits) |
| 17 | RESPAWN_ME | (empty) asks for a respawn now, e.g. after joining or when stuck dead |

### Server -> client, reliable

| type | name | body |
|---|---|---|
| 30 | JOIN | `u8 id`, `str8 name`, `u8 color` (also sent for every player already there when you join, yourself included) |
| 31 | LEAVE | `u8 id` |
| 32 | DAMAGE | `u8 victim`, `u8 attacker (255 none)`, `f32 amount`, `f32 health_after`, `u8 weapon`, `u8 head` |
| 33 | KILL | `u8 victim`, `u8 killer (255 none)`, `u8 weapon`, `i16 killer_frags`, `i16 victim_frags`, `i16 victim_deaths` |
| 34 | SPAWN | `u8 id`, `u8 spawn_seq`, `vec3 pos`, `f32 yaw (radians)`, `f32 health` |
| 35 | ITEM | `u16 item`, `u8 by (255 = available again)` |
| 36 | FIRE | `u8 shooter` + the client FIRE body |
| 37 | GRENADE | `u8 thrower` + the client GRENADE body |
| 38 | EXPLODE | `u8 thrower` + the client EXPLODE body |
| 39 | MATCH | `u8 state (0 playing, 1 over)`, `u8 winner (255 none)`, `f32 seconds` (until restart when over), `f32 round_left` (seconds left in the round while playing, 0 = no time limit), `str8 next` (the level after this round) |
| 40 | SCORES | `u8 n`, `n x { u8 id, i16 frags, i16 deaths }` |
| 41 | CHAT | `u8 from (255 server)`, `str8 text` |
| 42 | HEALTH | `u8 id`, `f32 health` (pickups) |
| 44 | ROCKET | `u8 shooter` + the client ROCKET body |
| 45 | BOLT | `u8 shooter` + the client BOLT body |
| 46 | BOLT_STUCK | `u8 shooter` + the client BOLT_STUCK body. The server keeps the newest 3 per player and sends them to players who join; a client drops a player's oldest stuck bolt when a 4th arrives, removes a player's bolts on LEAVE and all of them when a new match starts. |
| 47 | NAME | `u8 id`, `str8 name` (someone changed their name; to everyone) |
| 48 | SAW | `u8 shooter` + the client SAW body |
| 55 | VOTE | `u8 vote_id`, `u8 asked_by`, `str8 question`, `u8 seconds` (a vote everyone answers: it passes when more than half of the human players say yes, fails when that can't happen any more or after `seconds`) |
| 56 | VOTE_END | `u8 vote_id`, `u8 passed`, `u8 yes`, `u8 no` |
| 54 | MAP_DATA | `str8 name`, `u32 hash`, `u32 size`, `u32 packed_total`, `u32 offset`, `u16 n`, `n bytes` (a piece of the zlib-compressed level file, 1000 bytes each, in order; after the last piece the server sends ITEMS again. The client unpacks, checks the hash, saves it to `user://maps/<name>.level` and plays it) |
| 49 | LEVEL | `str8 name`, `u32 hash` (map rotation: load `levels/<name>.level` now; the spawns, SCORES and ITEMS of the new round follow) |
| 43 | ITEMS | `u16 n`, `n x u8 (0 taken, 1 available)` (sent on join) |

Messages relayed to everyone (FIRE, GRENADE, EXPLODE, ROCKET, BOLT) are not sent back to their sender.

### Unreliable

| type | name | direction | body |
|---|---|---|---|
| 50 | STATE | c -> s | `u32 time_ms` (sender clock), `u8 spawn_seq`, `vec3 pos`, `vec3 vel`, `f32 yaw`, `f32 pitch`, `u8 flags`, `u8 weapon`, `f32 vis_offset` |
| 51 | SNAPSHOT | s -> c | `u32 server_time_ms`, `u8 n`, `n x { u8 id, u8 alive, f32 health, STATE body without the type byte }` |
| 52 | PING | both | `u32 time_ms` |
| 53 | PONG | both | `u32 time_ms` (echo of the PING) |

`flags`: bit 0 ducked, 1 on floor, 2 sliding, 3 zoomed, 4 cooking a grenade, 5 flips on every teleport
(receivers jump the player there instead of interpolating across the map).
`weapon`: 0 pistol, 1 mg, 2 shotgun, 3 sniper, 4 grenade, 5 world (falling, void), 6 rocket, 7 crossbow, 8 saw.

The server ignores STATEs whose `spawn_seq` is not the player's current one (left over from before a respawn),
and puts in each SNAPSHOT the newest STATE of every player except the receiver. The receiver uses the `time_ms`
of each player for interpolation, not `server_time_ms`.

## Server rules

The server starts with `--level levels/atoll.level` and optionally `--rules data/tuning.json` (the file the
Feel Studio saves). It sends the rules JSON to every client (the clients apply it on top of their defaults,
except the `camera.*` and `game.volume` keys), and reads these keys itself (defaults in brackets):
`char.max_health` (100), `char.respawn_time` (2), `game.frag_limit` (25), `game.pickup_respawn` (15),
`game.health_respawn` (20), `game.health_amount` (25).

- Damage: HIT and SELF_DAMAGE are capped at 400 per message. A HIT is ignored if the attacker or victim is
  dead. A SELF_DAMAGE from a grenade still counts when its thrower has died meanwhile (the frag goes to the
  thrower); if the thrower left, nobody gets it. SCORES are also sent after every KILL.
- Death: frags +1 for the killer, -1 for suicides (no killer or killer == victim). The server sends KILL, then
  SPAWN `respawn_time` later at the spawn point farthest from living players (plus a little randomness).
- Frag limit: MATCH over with the winner, 16 s later (winner screen with replays) scores reset (SCORES), everyone respawns, items reset (ITEMS).
- Rounds and map rotation (`--round-time`, several `--level`s): when the time is up (or the frag limit is
  reached) MATCH over names the player with the most frags; 16 s later (winner screen and the replays of the round's farthest and coolest kill, played by every client from what it recorded) LEVEL switches everyone to the next
  level, then scores reset, everyone respawns and items reset as above. Pickups are refused while the
  round is over.
- Maps: on ACCEPT and LEVEL the client looks for the level with that hash in the game (`levels/`) and in
  `user://maps/`; if neither has it, MAP_REQUEST, and the server sends the file (MAP_DATA). Models
  (`.bbmodel`) and new surfaces a level uses are not sent.
- Bots (`--min-players`, `--bot-cmd`): while humans are connected the server starts bot clients (headless
  game clients with `--net-bot`, JOIN flag bit 0) until there are min-players players, and drops the newest
  bot when a human needs the place.
- Pickups: the first PICKUP for an available item wins, ITEM goes to everyone; health items also add
  `health_amount` (up to max health) and send HEALTH. The item comes back after `pickup_respawn` /
  `health_respawn` (ITEM with by = 255). Clients only send PICKUP when they would actually take the item.
