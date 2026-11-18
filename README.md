# Paper Arena

Oldschool arena shooter (Godot 4.7, GL Compatibility) where every asset is built from
**8x8 pixel tiles** – including the players, who are paper-thin planes made of two stacked
tiles. Paper has no side view: look away from someone and you turn edge-on and become
(almost) impossible to see or hit.

Maps are parkour arenas: **easy to traverse, hard to traverse quickly**. Every spot is
reachable with ramps, pads and the forgiving mantle. Strafe-jumping, duck-jumps, slides,
wall jumps and grenade jumps get you there faster.

## Run

```
godot --path .                                   # main menu: offline vs bots, or join a server
godot --path . -- --level levels/arena_01.level  # straight into a level (offline)
godot --path . -- --connect host:27500 --name Me # straight onto a server
godot --path . --editor                          # Godot editor
```

## Multiplayer

The dedicated server is written in D (openD) and lives in `server/` (see `server/README.md`):

```
cd server && dub build
./paper_server --level ../levels/arena_01.level [--port 27500] [--rules ../data/tuning.json]
```

Players join from the main menu with `host:port`. The netcode is built so a good connection
feels like playing offline (details in `docs/net_protocol.md`):

- your movement is simulated on your machine and never waits for the server;
- shots are judged by the shooter against what they see (hit marker at once);
- grenade blasts are judged by the player they hit, so knockback is instant too;
- the server owns health, frags, respawns and pickups, and forwards states, hits and shots the
  moment they arrive;
- other players are drawn ~25 ms behind their newest state on a LAN (adaptive to jitter),
  extrapolated for up to 100 ms when a packet is late.

The server's `--rules` file (a Feel Studio save) is sent to every client; camera, volume and a
few other personal settings stay your own. The ping is shown under the speed in the HUD.

## Levels and the level editor

Levels are text files in `levels/*.level` (format: `docs/level_format.md`), shared by the game,
the server and the level editor in `editor/` (D + Parin + parin_kit's studio shell, see
`editor/README.md`; parin_kit must be checked out next to this repo).

Bots follow a navigation graph `levels/<name>.nav`. Bake it after changing a level (the editor
has a button for it):

```
godot --headless --path . --fixed-fps 120 -- --bake-nav levels/arena_01.level
```

The baker puts points on every walkable surface and tests every nearby pair with real fighters
and the real movement code (walk, jump, duck jump, jump pads), keeping only what worked. Bots
plan with A* over it, go for health and weapons they need, and run the parkour routes.
Re-bake after changing movement tuning.

## Controls

| Key | Action |
|---|---|
| WASD | move |
| Space | jump (hold = auto bunny hop) |
| Ctrl / C / Shift | crouch – in the air: **duck jump** (feet tuck up, hitbox shrinks), at speed on the ground: slide |
| LMB | fire |
| RMB | sniper zoom |
| G / Q / MMB | grenade – hold to cook, release to throw |
| R | reload |
| 1-4, wheel | pistol, machine gun, shotgun, sniper |
| Tab | scoreboard |
| **F1** | **Feel Studio** |
| F2 | third person (look at your own paper body) |
| Esc | menu (resume, Feel Studio, leave, quit) |

## Feel Studio (F1)

Every gameplay number lives in `scripts/tuning.gd` and shows up in the studio with a slider,
description and reset button: movement, air control, jump, duck, slide, wall jump, mantle,
camera, character sprite (pixel size, number of flapping rows, flap angle, run swing),
every weapon stat (damage, rate, spread, bloom, recoil, recovery, pellets, pattern,
falloff, headshots…), grenades (fuse, cook, bounce, knockback, self damage), bots, time scale.

- Changes apply live. Click into the game to test, Esc to get back to the panel.
- **Save** writes only the changed values to `data/tuning.json` – commit it to make them the
  new defaults for everyone. Code defaults stay in `tuning.gd`.
- **Presets** are stored in `data/presets/*.json`.
- **Hit Pattern** tab simulates a burst (pattern, bloom, recoil, recovery) against a paper
  target at any distance and reports pellets hit, damage and shots-to-kill.
- The shooting range (through the door in the south wall) has dummies at 5/10/20/40/70 m,
  plus edge-on, back-facing, spinning and ducked dummies. They show damage numbers and
  impact decals stay visible for `game.decal_life` seconds.

## Paper characters

`scripts/game/paper_body.gd`

- Character = 8x16 px (upper tile: head + torso, lower tile: legs), front and back tiles differ.
- One plane, rotates with the look yaw. A shader picks the front or back texture depending on
  which side the camera is on.
- The bottom `char.flap_pixels` rows (default 4, 1–8) are a separate flap. Ducking rotates it
  forward by `char.flap_angle` (default 90°) – a ducking player is shorter by exactly those rows.
  The same flap swings while running (`char.run_swing`).
- Duck in the air = the feet tuck up and the head stays put (collision shrinks from the bottom).
  Duck on the ground = the body lowers.
- **Hit detection uses the same planes + pixel alpha** as the renderer: shots between the legs
  miss, the top `char.headshot_rows` rows are the head, edge-on characters can't be hit.

## Art

Every sprite is its own PNG in `assets/sprites/` – draw them in Aseprite (export PNG) or any
pixel editor. Width and height must be multiples of 8. **The running game watches the files**
and swaps in a changed sprite within half a second.

| File | Size | What |
|---|---|---|
| `char_front.png`, `char_back.png` | 8x16 | the character, front and back side |
| `vm_pistol/mg/shotgun/sniper/hand.png` | 16x16 | first-person weapons |
| `pickup_<weapon>.png` | 16x8 | weapon pickups |
| `health.png`, `ammo.png`, `grenade.png` | 8x8 | items |
| `hole.png`, `spark.png`, `flash.png`, `boom1-3.png` | 8x8 | effects |
| `surface_<name>.png` | 8x8 (or 16, ...) | level surfaces, 8 px per meter; any new file is a new surface |

Pixels of exactly `#29adff` in the character sprites become the player's color. Shadows are cast
by the same pixels (`char.shadows`). Sounds are synthesized at startup (`scripts/sfx.gd`).

## Code map

| Path | What |
|---|---|
| `scripts/tuning.gd` | autoload – all tunables, save/load, presets |
| `scripts/sfx.gd` | autoload – procedural sound effects |
| `scripts/game/game.gd` | match root: world, spawns, hitscan, explosions, frags, mouse |
| `scripts/game/fighter.gd` | movement, duck, weapons, grenades, health (controller-agnostic) |
| `scripts/game/fighter_input.gd` | one tick of input intent (player / bot / future network) |
| `scripts/game/player_controller.gd` | local input + camera feel |
| `scripts/game/bot_controller.gd` | bots (they also can't see edge-on players) |
| `scripts/game/paper_body.gd` | paper sprite, flap animation, pixel hit test |
| `scripts/game/weapons.gd` | weapon ids, spread patterns, falloff |
| `scripts/levels/level_builder.gd` | loads `.level` files: boxes, ramps, pads, pickups, spawns |
| `scripts/ai/` | nav graph (A*), nav baker, link maneuvers shared by baker and bots |
| `scripts/net/` | network client, online session, remote player interpolation |
| `scripts/ui/` | HUD, Feel Studio, pattern preview, main menu, pause menu |
| `server/` | dedicated server (D) |
| `editor/` | level editor (D, Parin, parin_kit) |
| `common/source/paper/levelfile.d` | level file reader/writer shared by server and editor |
| `scripts/dev/autoshot.gd` | scripted screenshot tour for checking changes |

## Dev: screenshot tour, soaks, online test

```
godot --path . -- --autoshot --out=/tmp/shots                         # screenshot tour
godot --headless --path . --fixed-fps 120 --quit-after 30000 -- --soak  # bot match, prints scores + nav stats
godot --headless --path . -- --connect 127.0.0.1:27500 --name B --net-bot   # a bot playing online
```

Test runs are muted (`--mute` mutes any run).

Runs a scripted tour (spawn, range, weapon test, third-person duck jump, studio, grenade jump,
bots), saves PNGs and prints a few measurements (jump apex, grenade jump apex, damage per weapon).
