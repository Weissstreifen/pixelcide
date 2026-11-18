# Level files (`levels/*.level`)

Plain text, one thing per line, read by the game (`scripts/levels/level_file.gd`), the level editor
(`editor/`, D) and the server (`server/`, D) through `common/source/paper/levelfile.d`.

- Tokens are separated by spaces or tabs. A token that starts with `"` runs to the next `"` (no escapes).
- `#` starts a comment when it is the first character of a token. Empty lines are ignored.
- Numbers are decimal (`-1.5`, `12`). Units are meters and degrees. Y is up; yaw 0 faces -Z
  (Godot's forward), positive yaw turns left (counter-clockwise seen from above), like Godot's `rotation.y`.
- Unknown keywords are kept by the editor (written back unchanged) and skipped by the game, so the format
  can grow without breaking old tools.
- Line order matters for `pickup`: the n-th pickup line is item n of the network protocol.

```
paper_level 1                                 # header, always first
name "Scaffold"                               # display name

box  cx cy cz  sx sy sz  yaw  surface         # solid box: center, full size, rotation around Y
ramp ax ay az  bx by bz  width thickness surface
                                              # slab whose top surface runs from a to b (both on the
                                              # walking surface); also used for flat bridges
pad  x y z  vx vy vz  w d                     # jump pad: floor point, launch velocity, footprint size
spawn x y z yaw                               # player start (feet position)
waypoint x y z                                # extra bot navigation point
pickup x y z kind                             # kind: health ammo grenade weapon:mg weapon:shotgun weapon:sniper
dummy x y z yaw mode                          # training dummy, mode: normal spin duck
sign x y z yaw "text"                         # floating text (range distances)
```

`surface` names a texture `assets/sprites/surface_<surface>.png` (floor, brick, metal, pad, hazard, grass,
dark, wood, ... any PNG you add there becomes a surface). Surfaces map 1 pixel tile (8x8) to 1 m, world aligned.

## Ramp geometry

The ramp is a box with size `(width, thickness, |b - a|)`. Its local Z axis runs from `b` to `a`, its local X
axis is `normalize(fwd x up)` with `fwd = normalize(b - a)`, and its local Y is `x cross fwd`. The box center is
`(a + b) / 2 - localY * thickness / 2`, so the top face contains the segment a-b.

## Navigation (`levels/<name>.nav`)

Written by the nav baker (`godot --headless --path . -- --bake-nav levels/<name>.level`), read by the bots
and shown by the editor.

```
paper_nav 1
node id x y z                                 # standing point (feet)
link from to kind time                        # kind: walk jump duck pad drop; time = seconds the test run took
```

A link means: a bot standing on `from`, facing `to`, reaches `to` with the maneuver `kind`:

- `walk`  hold forward, steering at the target.
- `jump`  walk, jump at a ledge, a wall or when the target is above and close; mantle happens on its own.
- `duck`  like `jump`, but crouch in the air (duck jump: feet tuck up, fits through windows and onto 1.8 m steps).
- `pad`   walk onto a jump pad, then air-steer to the target.
- `drop`  walk off an edge.
