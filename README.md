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
godot --path .            # play
godot --path . --editor   # edit
```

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
| Esc | release mouse (click the game to capture again) |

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

All art is text in `scripts/art/tiles.gd` – one char per pixel, PICO-8-like palette,
dimensions must be multiples of 8. Team colors are palette swaps of `c`. Level surfaces are
8x8 tiles mapped at 1 tile per meter. Sounds are synthesized at startup (`scripts/sfx.gd`).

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
| `scripts/levels/level_builder.gd` | box / ramp / pad / pickup / spawn helpers |
| `scripts/levels/arena_01.gd` | the first map + shooting range |
| `scripts/ui/` | HUD, Feel Studio, pattern preview |
| `scripts/dev/autoshot.gd` | scripted screenshot tour for checking changes |

## Dev: screenshot tour

```
godot --path . -- --autoshot --out=/tmp/shots
```

Runs a scripted tour (spawn, range, weapon test, third-person duck jump, studio, grenade jump,
bots), saves PNGs and prints a few measurements (jump apex, grenade jump apex, damage per weapon).
