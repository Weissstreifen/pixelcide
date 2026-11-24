# Level files (`levels/*.level`), version 2

A level is a **grid of cells built layer by layer** (like a 3D printer: each layer is one slice,
edited top-down like a map in Tiled), plus objects (spawns, pickups, jump pads, ...) and imported
Blockbench models for everything that is not on the grid.

Read by the game (`scripts/levels/level_builder.gd`), the level editor (`editor/`, D) and the server
(`server/`, D), the last two through `common/source/paper/levelfile.d`.

## Text rules

- One statement per line. Tokens are separated by spaces. A token that starts with `"` runs to the next `"`.
- `#` starts a comment when it is the first character of a token.
- Units: meters and degrees. Y is up. North is -Z, east is +X. Yaw 0 faces north (-Z), positive yaw turns
  left (counter-clockwise seen from above), like Godot's `rotation.y`.
- Unknown keywords are kept by the editor and skipped by the game.

## Grid

```
paper_level 2
name "Scaffold"
bots 0                # optional: bots offline on this level (default: the Feel Studio's bots.count)
cell 1 0.5            # width of a cell in x and z, height of a layer (meters)
origin -33 -1 -33     # world position of the minimum corner of cell (0, 0, 0)
size 66 30 146        # cells in x, layers (y), cells in z

tile B brick block    # palette: one character -> surface + shape
tile m stone block
tile > stone ramp_e   # shapes: block, ramp_n, ramp_e, ramp_s, ramp_w

layer 0               # layer index (0 = bottom); then exactly size.z rows (z = 0 first, north to south),
BBBBBBBBBBB...        # each exactly size.x characters (x = 0 first, west to east); '.' = air
...
layer 1
...
```

- Layers that are completely empty can be left out.
- Cell (x, y, z) spans `origin + (x*w, y*h, z*w)` to `origin + ((x+1)*w, (y+1)*h, (z+1)*w)`.
- A **ramp** fills the cell under a slope that rises by one layer height across the cell toward the named
  side: `ramp_e` is low at its west edge and full height at its east edge.
- `surface` names `assets/sprites/surface_<surface>.png` (8 px per meter, world aligned).
- Palette characters: any printable ASCII except `.`, space, `#` and `"`.

## Objects

```
spawn x y z yaw [team]              # player start (feet); team 1 / 2: only that team spawns here in team
                                    # modes (2v2); none / 0: any team (free for all uses every spawn)
pickup x y z kind                   # health ammo grenade weapon:mg weapon:shotgun weapon:sniper
pad x y z vx vy vz w d              # jump pad: floor point, launch velocity, footprint
waypoint x y z                      # extra bot navigation point
dummy x y z yaw mode                # training dummy: normal spin duck
sign x y z yaw "text"               # floating text
teleporter x y z name target yaw    # pad; you arrive 1.4 m in front of the pad named `target`,
									# facing that pad's `yaw` ("-" = no target: an exit only)
model file x y z yaw scale [ghost]  # Blockbench model from assets/models/<file> (.bbmodel)
```

Objects use world coordinates (the editor snaps them to cell centers and tops, but any value works).
The n-th `pickup` line is item n of the network protocol.

## Blockbench models

`assets/models/*.bbmodel`, saved by Blockbench (any format: generic model, Java block, ...).

- 16 Blockbench units = 1 m (times `scale`). The model's (0, 0, 0) sits at the object's position, rotated by
  `yaw` around it.
- Every cube element becomes geometry with its face UVs and rotation, textured with the model's texture
  (embedded in the file or a PNG next to it). Draw textures at 8 px per meter (8 px per 16 units) to match the
  rest of the game.
- Every cube is also a solid collision box, unless the model line ends with `ghost`.

## Navigation (`levels/<name>.nav`)

Written by the nav baker (`godot --headless --path . --fixed-fps 120 -- --bake-nav levels/<name>.level`),
read by the bots and shown by the editor.

```
paper_nav 1
node id x y z                 # standing point (feet)
link from to kind time        # kind: walk jump duck pad drop; time = seconds the test run took
```
