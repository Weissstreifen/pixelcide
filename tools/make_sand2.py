#!/usr/bin/env python3
"""Generates levels/sand2.level: a compact desert town (docs/level_format.md, version 2).

40 x 40 m inside sandstone walls, 180 degree rotational symmetry around the centre. Every route leads
into the plaza in the middle (the main fight area), there is no loop along the outer wall:
  - the plaza: planters, crates, a wooden catwalk at 3.5 m crossing it north-south, a ramp up to it;
  - the catwalk ends on the flat roofs of two houses (N and S, stairs inside), each joined to the roof
    of a covered market arcade next to it, so the roofs form a second level across the map;
  - two small courtyards in the NE / SW corners with a raised dais and crates, walled from the street by
    a wall with an arch;
  - two-storey towers on the W / E side (stairs inside, a jump pad onto the 5.5 m roof, windows onto
    the plaza).
Heights: ground 0, dais 1, roofs / catwalk 3.5, tower floor 3, tower roofs 5.5.

Grid: 1 m cells, 0.5 m layers, sand ground from y -1 to 0, outer walls 9.5 m + crenellations
(out of jump + mantle reach from the highest roof).
"""
import math, sys

OX, OY, OZ = -20.0, -1.0, -20.0
SX, SY, SZ = 40, 24, 40
H = 0.5
cells = bytearray(b"." * (SX * SY * SZ))
palette = {}
objects = []
H = 0.5
cells = bytearray(b"." * (SX * SY * SZ))
palette = {}
objects = []

CHARS = "BMWGDHPFTSRLKNCOQUVXYZ0123456789abcdefghijklmnopqrstuvwxyz"
def tile(surface, shape="block"):
    for k, v in palette.items():
        if v == (surface, shape):
            return k
    for c in CHARS:
        if c not in palette:
            palette[c] = (surface, shape)
            return c
    raise RuntimeError("palette full")

def ci(x): return int(math.floor(x - OX + 1e-6))
def ck(z): return int(math.floor(z - OZ + 1e-6))
def cl(y): return int(round((y - OY) / H))

def put(x, y, z, ch):
    if 0 <= x < SX and 0 <= y < SY and 0 <= z < SZ:
        cells[(y * SZ + z) * SX + x] = ord(ch)

# ROT = True mirrors every following call through the centre (x, z) -> (-x, -z).
ROT = False
FLIP = {"n": "s", "s": "n", "e": "w", "w": "e"}

def _r(x0, x1, z0, z1):
    return (-x1, -x0, -z1, -z0) if ROT else (x0, x1, z0, z1)

def box(x0, x1, z0, z1, y0, y1, surface, shape="block"):
    """Fills the cells inside world box [x0,x1) x [y0,y1) x [z0,z1) (meters)."""
    x0, x1, z0, z1 = _r(x0, x1, z0, z1)
    ch = "." if surface is None else tile(surface, shape)
    for y in range(cl(y0), cl(y1)):
        for z in range(ck(z0), ck(z1)):
            for x in range(ci(x0), ci(x1)):
                put(x, y, z, ch)

def air(x0, x1, z0, z1, y0, y1):
    box(x0, x1, z0, z1, y0, y1, None)

def ramp(x0, x1, z0, z1, y_low, rise, direction, surface, fill_below_to=None):
    """A ramp rising `rise` meters (one layer per cell) toward `direction` (n e s w) along the strip
    [x0,x1) x [z0,z1). Cells above are cleared; below filled down to `fill_below_to`."""
    x0, x1, z0, z1 = _r(x0, x1, z0, z1)
    if ROT:
        direction = FLIP[direction]
    n = int(round(rise / H))
    ch = tile(surface, "ramp_" + direction)
    solid = tile(surface)
    for k in range(n):
        layer = cl(y_low) + k
        if direction in "ew":
            xs = [ci(x0) + k] if direction == "e" else [ci(x1) - 1 - k]
            zs = range(ck(z0), ck(z1))
        else:
            zs = [ck(z0) + k] if direction == "s" else [ck(z1) - 1 - k]
            xs = range(ci(x0), ci(x1))
        for x in xs:
            for z in zs:
                put(x, layer, z, ch)
                for y in range(layer + 1, cl(y_low + rise) + 4):
                    put(x, y, z, ".")
                if fill_below_to is not None:
                    for y in range(cl(fill_below_to), layer):
                        put(x, y, z, solid)

def _p(x, z, yaw=0.0):
    return (-x, -z, (yaw + 180.0 + 180.0) % 360.0 - 180.0) if ROT else (x, z, yaw)

def obj(line): objects.append(line)
def spawn(x, y, z, yaw):
    x, z, yaw = _p(x, z, yaw); obj("spawn %g %g %g %g" % (x, y, z, yaw))
def pickup(x, y, z, kind):
    x, z, _ = _p(x, z); obj("pickup %g %g %g %s" % (x, y, z, kind))
def pad(x, y, z, vx, vy, vz):
    x, z, _ = _p(x, z)
    if ROT: vx, vz = -vx, -vz
    obj("pad %g %g %g %g %g %g 2 2" % (x, y, z, vx, vy, vz))
def waypoint(x, y, z):
    x, z, _ = _p(x, z); obj("waypoint %g %g %g" % (x, y, z))

# ------------------------------------------------------------------------------- building helpers
def house(x0, x1, z0, z1, top, wall="adobe", roof="adobe", parapet=1.0, floors=()):
    """Hollow house: walls, flat walkable roof slab (top = roof surface), parapet ring, a sandstone
    plinth and a trim band under the roof. `floors` = heights of inner wooden floors (surface)."""
    box(x0, x1, z0, z1, 0, top, wall)
    box(x0, x1, z0, z1, 0, 0.5, "sandstone")                     # plinth
    box(x0, x1, z0, z1, top - 1.0, top - 0.5, "sandstone")       # trim band
    air(x0 + 1, x1 - 1, z0 + 1, z1 - 1, 0, top - 0.5)
    for f in floors:
        box(x0 + 1, x1 - 1, z0 + 1, z1 - 1, f - 0.5, f, "wood")
    box(x0, x1, z0, z1, top - 0.5, top, roof)
    if parapet:
        for (a0, a1, b0, b1) in [(x0, x1, z0, z0 + 1), (x0, x1, z1 - 1, z1), (x0, x0 + 1, z0, z1),
                                 (x1 - 1, x1, z0, z1)]:
            box(a0, a1, b0, b1, top, top + parapet, wall)

def arch_x(x0, x1, zw, y_top, wall_z1=None):
    """Arched opening in a wall that runs along x (wall cells z = zw..zw+1), from x0 to x1:
    clear to y_top, then the two top corners filled back for an arch silhouette."""
    z1 = zw + 1 if wall_z1 is None else wall_z1
    air(x0, x1, zw, z1, 0, y_top)
    if x1 - x0 >= 3:
        box(x0, x0 + 1, zw, z1, y_top - 0.5, y_top, "sandstone")
        box(x1 - 1, x1, zw, z1, y_top - 0.5, y_top, "sandstone")

def arch_z(xw, z0, z1, y_top, wall_x1=None):
    x1 = xw + 1 if wall_x1 is None else wall_x1
    air(xw, x1, z0, z1, 0, y_top)
    if z1 - z0 >= 3:
        box(xw, x1, z0, z0 + 1, y_top - 0.5, y_top, "sandstone")
        box(xw, x1, z1 - 1, z1, y_top - 0.5, y_top, "sandstone")

def palm(x, z, h=5.0):
    box(x, x + 1, z, z + 1, 0, h, "bark")
    box(x - 2, x + 3, z - 1, z + 2, h, h + 0.5, "leaves")
    box(x - 1, x + 2, z - 2, z + 3, h, h + 0.5, "leaves")
    box(x - 1, x + 2, z - 1, z + 2, h + 0.5, h + 1.0, "leaves")
    box(x - 3, x - 2, z, z + 1, h - 0.5, h, "leaves")
    box(x + 3, x + 4, z, z + 1, h - 0.5, h, "leaves")
    box(x, x + 1, z - 3, z - 2, h - 0.5, h, "leaves")
    box(x, x + 1, z + 3, z + 4, h - 0.5, h, "leaves")

def crate(x, z, w=1, d=1, h=1.0, y=0.0):
    box(x, x + w, z, z + d, y, y + h, "wood")

def door_leaves_x(x0, x1, zw, h=2.5):
    """Closed wooden double door set into a wall along x (decoration)."""
    box(x0, x1, zw, zw + 1, 0, h, "wood")
    box(x0, x1, zw, zw + 1, h, h + 0.5, "sandstone")

def door_leaves_z(xw, z0, z1, h=2.5):
    box(xw, xw + 1, z0, z1, 0, h, "wood")
    box(xw, xw + 1, z0, z1, h, h + 0.5, "sandstone")

# =============================================================================== ground + outer wall
box(-20, 20, -20, 20, -1, 0, "sand")
for (x0, x1, z0, z1) in [(-20, 20, -20, -19), (-20, 20, 19, 20), (-20, -19, -20, 20), (19, 20, -20, 20)]:
    box(x0, x1, z0, z1, 0, 9.5, "sandstone")
    box(x0, x1, z0, z1, 8.5, 9.0, "adobe")                       # plaster band near the top
    box(x0, x1, z0, z1, 0, 0.5, "adobe")
for i in range(-20, 20, 2):                                        # crenellations
    for (x0, x1, z0, z1) in [(i, i + 1, -20, -19), (i, i + 1, 19, 20), (-20, -19, i, i + 1), (19, 20, i, i + 1)]:
        box(x0, x1, z0, z1, 9.5, 10.5, "sandstone")

# =============================================================================== one half (twice)
def half():
    # ---------------------------------------------------------------- courtyard (NE corner)
    box(6, 19, -19, -9, -0.5, 0, "sandstone")                     # paving
    box(7, 18, -18, -10, -0.5, 0, "brick")
    box(8, 17, -17, -11, -0.5, 0, "sandstone")
    box(13, 19, -19, -14, 0, 1.0, "sandstone")                    # dais
    box(13, 19, -19, -14, 0.5, 1.0, "adobe")
    box(12, 13, -18, -14, 0, 0.5, "sandstone")                    # steps
    box(14, 18, -14, -13, 0, 0.5, "sandstone")
    crate(17, -19, 2, 2, 1.0, 1.0)
    pickup(15.5, 1.0, -16.5, "grenade")
    crate(7, -18, 2, 2, 1.5); crate(9, -18, 1, 1, 1.0)
    crate(9, -13, 2, 1, 1.0); crate(16, -11, 2, 2, 1.5)
    # wall between courtyard and the east street, with an arch
    box(10, 19, -9, -8, 0, 3.5, "sandstone")
    box(10, 19, -9, -8, 2.5, 3.0, "adobe")
    for i in range(10, 19, 2):
        box(i, i + 1, -9, -8, 3.5, 4.0, "sandstone")
    arch_x(13, 17, -9, 3.0)
    spawn(17.5, 1.0, -17.5, 135)

    # ---------------------------------------------------------------- house N (catwalk end), against the wall
    house(-5, 5, -19, -9, 3.5, wall="adobe")
    ramp(-4, 3, -18, -16, 0, 3.5, "e", "wood", fill_below_to=0)    # stairs to the roof
    arch_x(-4, -1, -10, 2.5)                                         # south door (plaza)
    arch_z(-5, -13, -10, 2.5)                                        # west door
    arch_z(4, -13, -10, 2.5)                                         # east door (courtyard)
    air(-1, 1, -10, -9, 3.5, 4.5)                                    # parapet gap for the catwalk
    air(-5, -4, -18, -13, 3.5, 4.5)                                  # parapet gap to the arcade roof
    air(1, 3, -10, -9, 1.0, 2.5)                                     # window
    crate(1, -13, 1, 2, 1.0)
    pickup(-2, 0, -12, "health")
    spawn(2, 0, -12.5, 180)
    ramp(1, 8, -9, -7, 0, 3.5, "w", "sandstone", fill_below_to=0)    # plaza ramp up to the catwalk

    # ---------------------------------------------------------------- market arcade (NW), roof joins house N
    box(-19, -5, -19, -13, 3.0, 3.5, "adobe")                         # roof slab
    box(-19, -5, -19, -13, 2.5, 3.0, "wood")                          # beams
    air(-18, -5, -18, -14, 2.5, 3.0)
    for px in (-18, -14, -10, -6):
        box(px, px + 1, -14, -13, 0, 3.0, "sandstone")
        box(px, px + 1, -14, -13, 0, 0.5, "adobe")
    box(-19, -5, -14, -13, 3.5, 4.0, "adobe")                         # parapet along the street
    air(-9, -7, -14, -13, 3.5, 4.0)
    box(-17, -14, -18, -17, 0, 1.0, "wood")                           # stall counter
    crate(-11, -18, 2, 1, 1.0); crate(-8, -16, 1, 1, 1.5)
    pickup(-13, 0, -15.5, "weapon:saw")
    pickup(-12, 3.5, -17, "ammo")
    crate(-16, -18, 1, 1, 1.0, 3.5)
    spawn(-16.5, 0, -15.5, -150)
    # crate steps from the yard up to the arcade roof
    crate(-9, -13, 2, 1, 1.0)
    crate(-9, -12, 2, 1, 2.0)
    box(-9, -7, -14, -13, 2.5, 3.0, "sandstone")                      # ledge (pillar gap filled)

    # ---------------------------------------------------------------- tower W (two storeys)
    house(-19, -11, -6, 3, 5.5, wall="adobe", floors=(3.0,), parapet=0.5)
    ramp(-18, -16, -4, 2, 0, 3.0, "n", "wood", fill_below_to=0)       # stairs to floor 2
    ramp(-14, -12, -5, 0, 3.0, 2.5, "s", "wood", fill_below_to=3.0)    # stairs to the roof
    arch_z(-12, -2, 1, 2.5)                                            # east door (plaza)
    arch_x(-17, -14, -6, 2.5)                                          # north door
    air(-12, -11, -5, -3, 4.0, 5.0)                                    # windows onto the plaza
    air(-12, -11, 0, 2, 4.0, 5.0)
    air(-17, -15, 2, 3, 4.0, 5.0)
    pickup(-17, 3.0, -5, "health")
    spawn(-15.5, 3.0, 1, -90)

    # ---------------------------------------------------------------- yards and plaza details
    crate(-19, -12, 2, 2, 1.0); crate(-19, -10, 1, 1, 1.5)
    pad(-16, 0, -9, 0, 18, 5)                                          # up onto the tower roof
    crate(11, -6, 1, 2, 1.0); crate(12, -6, 1, 1, 2.0)
    for (px, pz) in [(4, -5), (-6, -5)]:
        box(px, px + 2, pz, pz + 2, 0, 1.0, "brick")
        box(px, px + 2, pz, pz + 2, 1.0, 2.0, "leaves")
    box(-1, 1, -5, -4, 0, 3.0, "sandstone")                            # catwalk post
    box(-1, 1, -5, -4, 0, 0.5, "brick")
    crate(-5, 0, 1, 2, 1.0)                                            # low cover in the plaza

ROT = False
half()
ROT = True
half()
ROT = False

# =============================================================================== self-symmetric middle
box(-8, 8, -7, 7, -0.5, 0, "sandstone")
box(-3, 3, -3, 3, -0.5, 0, "brick")
box(-1, 1, -9, 9, 3.0, 3.5, "wood")                                    # catwalk
pickup(0, 3.5, 0, "weapon:rocket")
# a little asymmetric decoration
palm(-9, -9.5)
palm(8, 9)
door_leaves_z(19, -6, -4)
door_leaves_x(-3, -1, 19)

# =============================================================================== write
pal_lines = ["tile %s %s %s" % (k, v[0], v[1]) for k, v in sorted(palette.items())]
out = ["paper_level 2", 'name "Sand Town"', "cell 1 0.5", "origin %g %g %g" % (OX, OY, OZ),
       "size %d %d %d" % (SX, SY, SZ), ""] + pal_lines
for y in range(SY):
    start = y * SZ * SX
    layer = cells[start:start + SZ * SX]
    if layer.count(b".") == SZ * SX:
        continue
    out += ["", "layer %d" % y] + [layer[z * SX:(z + 1) * SX].decode() for z in range(SZ)]
out += [""] + objects
open(([a for a in sys.argv[1:] if not a.startswith("--")] + ["levels/sand2.level"])[0], "w").write("\n".join(out) + "\n")

if "--plan" in sys.argv:          # top-down height map for a quick look
    for z in range(SZ):
        row = ""
        for x in range(SX):
            top = 0
            for y in range(SY):
                if cells[(y * SZ + z) * SX + x] != ord("."):
                    top = y
            row += " .:-=+*#%@ABCDEFGHIJKLM"[max(0, top - 1)]
        print(row)
print("written, %d tiles, %d objects" % (len(palette), len(objects)))
