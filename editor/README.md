# Paper Editor

The level editor of Paper Arena, in the style of the classic three-view editors: Top (X/Z), Front (X/Y) and Side
(Z/Y) views plus a 3D preview, all sharing one selection, and a property panel on the right. It is written in D with
[Parin](https://github.com/Kapendev/parin) and the studio shell of parin_kit (`parin_kit.core.tool`), and reads and
writes `levels/*.level` through `common/source/paper/levelfile.d`, the parser the server uses too
(format: [docs/level_format.md](../docs/level_format.md)).

## Build and run

Needs the openD toolchain (`dmd` on the `PATH`, e.g. `~/Programs/opend/bin`), `dub`, and parin_kit checked out next
to this repository (`../../parin_kit` from here).

```sh
cd editor
dub build
./paper_editor                          # the last session, else levels/arena_01.level
./paper_editor ../levels/arena_01.level
./paper_editor --game /path/to/pixel_shooter --godot /opt/godot/godot some.level
```

The game folder is the folder above the program (where `project.godot` is), or `--game PATH`. Godot is `godot` on
the `PATH` unless `--godot PROGRAM` or Level > Godot program... says otherwise (kept in `~/.config/paper_editor`).

## Views

- **Top** looks down (X right, Z down), **Front** looks along -Z (X right, Y up), **Side** looks along -X (-Z right,
  Y up). The 3D preview (top right, View > 3D preview) shows the boxes shaded from above.
- Boxes, ramps and pads are their oriented boxes, filled with their surface texture (`assets/sprites/surface_<name>.png`,
  8 px = 1 m; see-through in Front and Side). Ramps show an arrow from a to b, pads their launch.
- Spawns, dummies, pickups, waypoints and signs are icons; spawns and dummies show their facing in Top.
- Grid lines every meter, stronger every 8 m. Nav (View > Nav, N) shows `levels/<stem>.nav`: nodes and links colored
  by kind (walk green, jump yellow, duck orange, pad pink, drop blue).

## Mouse and keys

| | |
| --- | --- |
| Click | Select; another click on the same spot selects the next thing under it |
| Shift+click | Add to or take from the selection |
| Drag a thing | Move the selection in the view's plane, snapped |
| Ctrl+drag, drag on empty space | Box select (Shift: add) |
| Handles | Resize boxes (edges and corners in every view) and pads, move the ends of ramps |
| Middle drag, Space+drag | Pan |
| Wheel | Zoom at the cursor |
| Arrows / Page up, Page down | Nudge by the snap step in the hovered view / up and down |
| R / Shift+R | Turn the selection 15° left / right (ramps turn around their middle) |
| Ctrl+D, Del (Ctrl+Del) | Duplicate, delete |
| Ctrl+A, Ctrl+Shift+A | Select all, deselect |
| Ctrl+1 ... Ctrl+9 | Tools: Select, Box, Ramp, Pad, Spawn, Waypoint, Pickup, Dummy, Sign |
| Esc | Back to Select, then deselect |
| F, Shift+F, Ctrl+0 | Fit the level, fit the selection, 8 px per meter (textures 1:1) |
| Ctrl+Z, Ctrl+Y | Undo, redo |
| Ctrl+P | Play level: saves, then runs `godot --path <game> -- --level <file>` |
| Ctrl+B | Bake nav: saves, runs `godot --headless --path <game> --fixed-fps 120 -- --bake-nav <file>`, then reads the nav again |
| F1 | Every shortcut |

Drawing: Box and Pad take their footprint from a drag in Top (bottom and height from Base and Height in the toolbar,
which follow the last box drawn or resized), or their face from a drag in Front or Side (the depth of the selected
box). Ramp drags from a to b. Point things are placed with a click. The toolbar picks the snap (0.25, 0.5, 1, 2 m).

The property panel edits every field of the selected thing (drag numbers sideways, wheel, double click to type, right
click resets); surface, pickup kind and dummy mode are lists. Several selected things share a surface list.

## Tests without the desktop

```sh
tools/shot.sh /abs/out.png --fresh --script "wait:3;select:19;top:24,-24;wait:1;down;wait:1;top:26,-23;wait:2;up;wait:2;expect:line=box_26_3_-23_6_6_6_0_brick"
```

Besides the steps of `parin_kit.core.tool.harness`: `top:X,Z`, `front:X,Y`, `side:Z,Y` move the mouse to a world point
of a view, `select:N[,N...]` selects things (0-based), `tool:box` picks a tool, `set:snap=1` (`snapping`, `base`,
`height`), `fit`. Queries for `print:`/`expect:`: `count`, `selected`, `sel`, `line` (the selected thing's file line,
spaces as `_`), `line:N`, `dirty`, `undo`, `tool`, `name`, `nav`, `path`, `hovered`. Test runs print the Play
command instead of starting the game.

## Notes

- Lines the editor doesn't know are kept and written back unchanged. Comment lines and empty lines are not kept
  (the shared parser drops them).
- A bake that runs longer than 5 minutes is stopped; Level > Stop the bake stops it earlier.
