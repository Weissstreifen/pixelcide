# Pixelcide

Oldschool arena shooter (Godot 4.7, GL Compatibility) where every asset is built from
**8x8 pixel tiles** – including the players, who are paper-thin planes made of two stacked
tiles. Paper has no side view: look away from someone and you turn edge-on and become
(almost) impossible to see or hit.

Maps are parkour arenas: **easy to traverse, hard to traverse quickly**. Every spot is
reachable with ramps, pads and jumps. Strafe-jumping, duck-jumps, slides,
grenade and rocket jumps get you there faster.

## Run

```
godot --path .                                   # main menu: offline vs bots, or join a server
godot --path . -- --level levels/atoll.level  # straight into a level (offline)
godot --path . -- --edit levels/atoll.level   # level editor
godot --path . -- --connect host:27500 --name Me # straight onto a server
godot --path . --editor                          # Godot editor
```

## Playtest builds

Every push to `main` builds a release on Forgejo (`.forgejo/workflows/build.yml`, runner label `parin-ci`):
**Releases > playtest** has

- `Pixelcide-windows-x86_64.zip` and `Pixelcide-linux-x86_64.tar.gz`: the game, one file, no Feel
  Studio. Unpack, run, *Join server* in the menu with `host:27500`. (Windows warns about an unknown
  publisher: More info > Run anyway.)
- `pixelcide-server-linux-x86_64.tar.gz`: unpack on the server, `docker compose up -d`, open UDP port
  27500. It rotates the maps atoll, bastion, tanker, launchpad and treehouse in 10 minute rounds (the player with the
  most frags wins the round) and fills up to 6 players with bots while humans play. `MAPS`,
  `ROUND_TIME` and `MIN_PLAYERS` in a `.env` file change that; `README.txt` inside has the rest.
  The server sends the gameplay values of `data/tuning.json` to every player.

**Your own server** (with Docker and the compose plugin; the user, default `ecsomie`, in the docker group):

```
git clone <this repository> ~/pixel_shooter
cd ~/pixel_shooter && tools/install_server.sh        # -> ~/pixelcide_server, docker compose up -d
cd ~/pixel_shooter && tools/install_server.sh        # update: pulls, rebuilds (keeps the settings in .env)
```

It builds the server from the checkout inside Docker (no compiler needed on the machine), copies the
levels, the game (the bots are the game running headless) and the gameplay values of `data/tuning.json`,
and starts it on UDP 27500. `--help` lists the options (`--maps`, `--port`, `--user`, `--package` for a
release package instead).

A tag `v*` makes a normal release the same way. When a build fails, the end of its log is posted to the
issue "CI build log".

## Multiplayer

The dedicated server is written in D (openD) and lives in `server/` (see `server/README.md`):

```
cd server && dub build
./paper_server --level ../levels/atoll.level [--port 27500] [--rules ../data/tuning.json]
./paper_server --level ../levels/atoll.level,../levels/tanker.level --round-time 600 \
    --min-players 6 --bot-cmd "godot --headless --path .. -- --connect 127.0.0.1:{port} --net-bot --name {name}"
```

`tools/online_soak.sh <level> <bots> <seconds>` runs a local server with headless bot clients and counts
the kills (compare with the offline `--soak`).

Players who don't have the server's version of a level get it from the server when they join or the map
changes (saved in the game's user folder, `maps/`), so a new or edited map only has to be on the server.
Models (`.bbmodel`) and new surface textures a level uses are not sent.

Several levels are a map rotation: every round lasts `--round-time` seconds (the timer is shown at the
top), then the winner screen and the next map. `--min-players` starts bot clients with `--bot-cmd` while
humans are on, and lets them go when humans take their places.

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

Levels are grids of cells built **layer by layer** (1 m x 1 m cells, 0.5 m layers), plus objects and
Blockbench models: `levels/*.level`, format in `docs/level_format.md`. The game, the editor and the
server all read the same file.

The five maps (Sky Atoll, Bastion, Tanker, Launch Site, Treehouse: 100 x 100 m, symmetric for teams) and
their models come from `tools/make_<map>.py` (shared code: `tools/mapgen.py`; run e.g.
`python3 tools/make_tanker.py`, then bake the nav). Rerunning a script overwrites editor changes to that map.
`movement_lab` is a test map for movement.

Open the editor from the main menu (**Level editor**) or with `godot --path . -- --edit levels/atoll.level`.
It works like a sandbox game's creative mode: you fly through the real level and build with what you hold.

- **Fly**: WASD + mouse, Space up, C down, Shift faster. The Esc menu switches between flying level (default) and
  flying where you look.
- **Build**: left click places what you hold. **E** toggles the eraser: then left click breaks what you
  look at (red). Holding the button keeps going. Middle click picks what you look at into your hand
  (objects keep their settings: a model's scale, a pad's launch ...). 1-9 / wheel choose the hotbar slot.
- **Inventory** (Q): every block, ramp, model and object, with a search box. Click puts the item
  into the selected slot, 1-9 over an item puts it into that slot.
- **Big areas** (Tab switches the mode): *rectangle* - click two corners, it stays flat on the face you
  clicked first (floor or wall); *box* - click two corners of the ground area, then look up or down for
  the height and click a third time. It fills with what you hold, or with the eraser empties (and removes
  the objects inside). Right click or Esc forgets the corners. One undo step each.
  *Ramp*: click where the ramp starts (at the bottom), then where it should arrive: on top of a wall it
  ends right at the edge, so you walk onto it; at the same height it runs that far. It rises 0.5 m per
  metre, is as wide as the two clicks span and gets solid blocks underneath. Built from the held block.
- **Blocks** are 1 m and sit on whole metres (breaking takes the whole block). **H** toggles half
  blocks: 0.5 m layers, placed and broken one at a time. **Ramps** rise away from you.
  Building past the edge of the level makes it bigger.
- **R** turns what you look at (ramps, models, spawns ...; Shift: models by 15°). **F** shows the
  properties of an object: spawn team, pickup item, jump pad launch (or "Aim": look where it should send
  you and press F), teleporter name and target, sign text, model scale and ghost (no collision).
- Ctrl+Z / Ctrl+Y undo / redo, Ctrl+S save, **F5** saves and plays the level, **Esc** menu (open, save,
  new, bake nav, level name and bots), F1 help.

**New blocks and models need no code:**

- **Block**: draw `assets/sprites/surface_<name>.png` (a multiple of 8 pixels, it tiles). It shows up in
  the inventory as block and ramp the next time you open it.
- **Model**: save a `.bbmodel` from Blockbench in `assets/models/`. It shows up in the inventory (with a
  rendered picture) and reloads in the level when Blockbench saves it. Cubes of a model are solid unless
  the model is set to ghost. Faces of different cubes that share a plane and overlap don't flicker: every
  cube has a small depth priority (its index in the model, 8 levels), so the same face always wins.
  (`tools/bb_zfight.py` can still move faces apart in the file.)

Movement and the grid fit together: 0.5 m steps you walk up, 1 m needs a jump, 1.5 m a duck jump,
higher needs a grenade or rocket jump (there is no climbing up edges). Ramps rise one layer per cell.

Bots follow a navigation graph `levels/<name>.nav`. Bake it after changing a level:

```
godot --headless --path . --fixed-fps 120 -- --bake-nav levels/atoll.level
```

The baker puts points on every walkable surface and tests every nearby pair with real fighters
and the real movement code (walk, jump, duck jump, jump pads), keeping only what worked.

## Controls

| Key | Action |
|---|---|
| WASD | move |
| Space | jump (hold = auto bunny hop) |
| Ctrl / C / Shift | crouch – in the air: **duck jump** (feet tuck up, hitbox shrinks), at speed on the ground: slide |
| LMB | fire |
| RMB | crossbow zoom |
| G / MMB | grenade – hold to cook, release to throw |
| R | reload |
| 1-3, wheel | crossbow, rocket launcher, saw launcher |
| Tab | scoreboard |
| **F1** | **Feel Studio** |
| Q / E | quick 90° turn left / right (1 s cooldown) |
| F2 | debug numbers (FPS, timings, draw calls, GPU, movement, ping) |
| F3 | third person (look at your own paper body) |
| Esc | menu (resume, volume, Feel Studio, leave, quit) |
| M | sound on / off |

## Esc menu, announcer, replays

- **Esc menu**: volume, *Crosshair* (shape +, + with dot, x, dot, circle; color, size, thickness, gap,
  opacity, outline, opening with the spread; live preview), *Switch to picked-up weapons* (off by
  default), *Announcer* on/off. All personal, saved in the user folder (`settings.cfg`).
- **Announcer**: First Blood, Double / Multi / Mega / Ultra / Monster Kill (kills within 3 s), Killing
  Spree / Rampage / Dominating / Unstoppable / Godlike (5 / 10 / 15 / 20 / 25 kills without dying). Your
  own as a callout with a sound, other players' sprees in the kill feed. Recorded voices in
  `assets/sounds/announcer/` replace the synthesized stingers (see the README there).
- **Replays**: at the end of a round (online) or match (offline, frag limit) the round's farthest kill and
  its coolest kill (an air shot, or a kill from the air) play from the killer's eyes during the winner
  screen. Every client records what it saw; nothing extra goes over the network.

## Feel Studio (F1)

Every gameplay number lives in `scripts/tuning.gd` and shows up in the studio with a slider,
description and reset button: movement, air control, jump, duck, slide,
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

## Explosion jumps

Grenades and rockets push you far and hurt you little (`grenade.*` / `rocket.*` in the Feel Studio):
a grenade jump reaches about 6.8 m, a rocket jump 8-11 m (depending on timing), for 8-10 health.
The push has its own radius (`knockback_radius`) and falls off fast (`knockback_falloff`), so a blast
right next to you launches you and one a few meters away barely does. Blasts stack in the air up to
`move.blast_speed_cap`: throw a cooked grenade up, rocket-jump into it as it goes off and you fly
about 19 m. Rockets set off grenades they fly past. `scripts/dev/blast_jump_test.gd` measures all of it.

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
- **The collision body is paper too**: a box as wide as the sprite (0.88 m) and only 0.24 m thick
  (`char.body_depth`), turning with you. Turn sideways to fit through slits (Movement Lab has a slit
  wall and a squeeze corridor). Turning next to a wall pushes you away from it; where there is no
  room to turn, the body stays as it is while you look around. `char.paper_collision` off = capsule.
- In first person you see your own legs when they fold forward (duck, slide): `camera.show_legs`.
- **Hit detection uses the same planes + pixel alpha** as the renderer: shots between the legs
  miss, the top `char.headshot_rows` rows are the head, edge-on characters can't be hit.

## Art

Every sprite is its own PNG in `assets/sprites/` – draw them in Aseprite (export PNG) or any
pixel editor. Width and height must be multiples of 8. **The running game watches the files**
and swaps in a changed sprite within half a second.

| File | Size | What |
|---|---|---|
| `char_front.png`, `char_back.png` | 40x16 | the character, front and back side: a sheet of five 8x16 frames, left to right: **standing, walk 1, walk 2, walk 3, dead** (the walk plays 1 2 3 2 as the legs move; corpses show dead). A single 8x16 frame still works: the legs then swing as a paper flap. Ducking folds rows `char.flap_pixels` of any frame. The back sheet is drawn as seen from behind |
| `vm_crossbow/rocket/saw/hand.png` | 16x16 | first-person weapons |
| `pickup_<weapon>.png` | 16x8 | weapon pickups on the map (also the inventory bar) |
| `held_<weapon>.png` | 16x8 | the weapon in a player's hand, a side view, muzzle to the right (missing: the pickup sprite) |
| `health.png`, `ammo.png`, `grenade.png` | 8x8 | items |
| `hole.png`, `spark.png`, `flash.png`, `boom1-3.png` | 8x8 | effects |
| `saw.png` | 16x16 | the flying saw blade (spins in the game) |
| `killfeed_crossbow/rocket/saw/grenade/fall.png` | 16x8 | kill feed icons (drawn 3x, also in the console) |
| `surface_<name>.png` | 8x8 (or 16, ...) | level surfaces, 8 px per meter; any new file is a new surface |

Pixels of exactly `#29adff` in the character sprites become the player's color. Shadows are cast
by the same pixels (`char.shadows`). Sounds are synthesized at startup (`scripts/sfx.gd`).

**Sprite Lab** (`tools/sprite_lab.sh`, or Title screen > Sprite lab, or `godot --path . -- --sprites`):
every PNG of `assets/sprites/` big on the left, and on the right in the game's 3D look (a turning character
with each weapon in hand, the pickups and items, a block of every surface). Draw in Aseprite / GIMP / any
editor and save (in Aseprite: export / "Save Copy As" PNG into `assets/sprites/`): the lab updates within half a
second, new files get a card. The running game (from source, `godot --path .`) reloads sprites live the same
way, so you can also keep a match open next to your editor. Exported builds can't (they have no PNG files).

New sprites need `importer="image"` in their `.png.import` (copy one of the others): exported builds
then read them straight from the pack instead of reading a texture back from the GPU.

## UI look

Menus follow the Weißstreifen look (`../weissstreifen_design`, see its `STYLE_GUIDE.md`): flat warm
charcoal canvas `#34302f`, the eight vibrant colors as flat accents (amber `#ffb627` for the main
buttons), Monocraft with Victor Mono as fallback, and 9-slice frames with a 1 art px dark outline
(open corners) and a hard drop shadow; buttons press into their shadow.

| Path | What |
|---|---|
| `assets/ui/*.png` | the 9-slice frames, made by `tools/make_ui.py` (3 px per art pixel). Redraw them freely; keep the size and the margins (2 art px left / top, 3 right / bottom) |
| `assets/ui/theme.tres` | the Godot theme (project setting `gui/theme/custom`), applies to every Control. Made by `scripts/dev/make_theme.gd`; edit it in the Godot editor from here on (running the script again overwrites it) |
| `assets/ui/logo.png`, `palette.json` | copied from the design repo |
| `assets/fonts/` | Monocraft (pixel font, crisp at sizes that are multiples of 9) and Victor Mono, with their OFL licenses |
| `scripts/ui/ui_style.gd` | `UiStyle`: the palette, font sizes and helpers (headings with outline + shadow, the rainbow title, panels, captions) |
| `scripts/ui/main_menu.gd` | the title screen |

Theme variations: `AccentButton` (amber, dark text), `Caption` (dim label), `Heading`.
Screenshots: `godot --path . --script res://scripts/dev/menu_shot.gd -- --out DIR` (title screen) and
`godot --path . -- --level levels/atoll.level --mute --dev-script res://scripts/dev/ui_shot.gd --out DIR`
(HUD, Esc menu, options, crosshair editor, Feel Studio).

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
| `scripts/levels/` | level data (`level_data.gd`), tile meshes + collision (`tile_mesher.gd`), Blockbench models (`bb_model.gd`), building a level (`level_builder.gd`) |
| `scripts/editor/` | the level editor: flying, building, undo (`level_editor.gd`), inventory items found on disk (`editor_items.gd`), hotbar and panels (`editor_ui.gd`), model pictures (`editor_thumbs.gd`) |
| `scripts/ai/` | nav graph (A*), nav baker, link maneuvers shared by baker and bots |
| `scripts/net/` | network client, online session, remote player interpolation |
| `scripts/ui/` | HUD, Feel Studio, pattern preview, main menu, pause menu |
| `server/` | dedicated server (D) |
| `common/source/paper/levelfile.d` | level file reader for the server |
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
