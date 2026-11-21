#!/usr/bin/env python3
"""Generates levels/sand2.level: a desert town (docs/level_format.md, version 2).

Layout (180 degree rotational symmetry around the centre, so both halves play the same):
  - two open courtyards ("sites") in the NE and SW corners, each with a raised dais, crates and a
    rampart along the outer wall, walled off from the town by a sandstone wall with an arch;
  - next to each site a two-storey gatehouse (stairs to a balcony and the roof) and a narrow alley
    with beams along the outer wall;
  - a covered market (pillars, stalls, roof reachable by a wooden ramp or a crate stack) in the NW / SE;
  - a long covered hall along the west / east wall with staggered crates (the flank route);
  - the contested middle: a plaza with planters, crossed by a wooden catwalk between two flat-roofed
    houses, a three-level watchtower per side joined to the house roofs by a plank bridge,
    and a flat-roofed house reached with a jump pad.
Heights: ground 0, dais 1.5, roofs / catwalk 3.5, market roof 4.5, tower and gatehouse roofs 6 / 6.5.

Grid: 1 m cells, 0.5 m layers, sand ground from y -1 to 0, outer walls 10.5 m (out of jump +
mantle reach from the 7 m gatehouse parapet).
"""
import math, sys

OX, OY, OZ = -36.0, -1.0, -36.0
SX, SY, SZ = 72, 24, 72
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
box(-36, 36, -36, 36, -1, 0, "sand")
for (x0, x1, z0, z1) in [(-36, 36, -36, -35), (-36, 36, 35, 36), (-36, -35, -36, 36), (35, 36, -36, 36)]:
    box(x0, x1, z0, z1, 0, 9.5, "sandstone")
    box(x0, x1, z0, z1, 8.5, 9.0, "adobe")                       # plaster band near the top
for i in range(-36, 36, 2):                                        # crenellations
    for (x0, x1, z0, z1) in [(i, i + 1, -36, -35), (i, i + 1, 35, 36), (-36, -35, i, i + 1), (35, 36, i, i + 1)]:
        box(x0, x1, z0, z1, 9.5, 10.5, "sandstone")

# =============================================================================== one half (twice)
def half():
    # ---------------------------------------------------------------- site (NE courtyard)
    box(7, 34, -34, -18, -0.5, 0, "sandstone")                    # paving
    box(8, 33, -33, -19, -0.5, 0, "brick")
    box(9, 32, -32, -20, -0.5, 0, "sandstone")
    # dais with a ramp (west) and steps (south)
    box(22, 30, -31, -25, 0, 1.5, "sandstone")
    box(22, 30, -31, -25, 1.0, 1.5, "adobe")
    ramp(19, 22, -30, -26, 0, 1.5, "e", "sandstone", fill_below_to=0)
    box(24, 28, -25, -24, 0, 1.0, "sandstone")
    box(24, 28, -24, -23, 0, 0.5, "sandstone")
    crate(27, -30, 2, 2, 1.0, 1.5)
    crate(23, -30, 1, 1, 1.0, 1.5)
    pickup(25.5, 1.5, -27.5, "weapon:rocket")
    # crates around the site
    crate(10, -30, 2, 2, 2.0); crate(12, -29, 1, 1, 1.0); crate(10, -28, 1, 1, 1.0)
    crate(14, -23, 2, 2, 1.5); crate(16, -22, 1, 1, 1.0)
    crate(31, -22, 2, 2, 2.0); crate(33, -22, 1, 1, 1.0); crate(31, -20, 1, 1, 1.0)
    # rampart along the north wall with a ramp up from the west
    box(15, 35, -35, -33, 0, 3.5, "adobe")
    box(15, 35, -35, -33, 0, 0.5, "sandstone")
    box(15, 35, -35, -33, 3.0, 3.5, "sandstone")
    box(15, 35, -33, -32, 0, 0.5, "sandstone")
    ramp(8, 15, -35, -33, 0, 3.5, "e", "sandstone", fill_below_to=0)
    crate(22, -35, 1, 1, 1.0, 3.5)
    pickup(33.5, 3.5, -34, "grenade")
    # wall between site and town, an arch in the middle (open at both ends)
    box(9, 27, -17, -16, 0, 4.0, "sandstone")
    box(9, 27, -17, -16, 3.0, 3.5, "adobe")
    for i in range(9, 27, 2):
        box(i, i + 1, -17, -16, 4.0, 4.5, "sandstone")
    arch_x(16, 20, -17, 3.5)
    box(15, 16, -18, -15, 0, 4.5, "sandstone")                    # arch piers
    box(20, 21, -18, -15, 0, 4.5, "sandstone")
    spawn(32.5, 0, -29.5, 135)

    # ---------------------------------------------------------------- gatehouse (two storeys)
    house(-6, 4, -31, -19, 6.0, wall="adobe", floors=(3.0,))
    ramp(-5, 1, -30, -28, 0, 3.0, "e", "wood", fill_below_to=0)       # stairs to floor 2
    ramp(-3, 3, -22, -20, 3.0, 3.0, "w", "wood", fill_below_to=3.0)   # stairs to the roof
    arch_z(3, -27, -24, 3.0)                                             # east door (site)
    arch_z(-6, -27, -24, 3.0)                                            # west door (yard)
    arch_x(-3, 0, -20, 3.0)                                              # south door (street)
    air(3, 4, -26, -24, 3.0, 5.5)                                        # balcony door
    box(4, 6, -27, -23, 2.5, 3.0, "wood")                                # balcony
    box(5, 6, -27, -23, 3.0, 3.5, "wood")                                # balcony rail
    for zz in (-30, -22):
        air(3, 4, zz, zz + 2, 4.0, 5.5)                                  # windows over the site
    air(-6, -5, -30, -28, 4.0, 5.5)
    air(-5, -3, -20, -19, 4.0, 5.5)
    pickup(-2.5, 3.0, -25, "health")
    spawn(-3.5, 3.0, -25.5, -90)
    crate(1, -30, 2, 1, 1.0, 3.0)                                        # stuff upstairs
    # north alley between the gatehouse and the outer wall: beams overhead
    for bx in (-4, 0):
        box(bx, bx + 1, -35, -31, 3.5, 4.0, "wood")
    door_leaves_x(-1, 1, -36)                                            # a door in the outer wall

    # ---------------------------------------------------------------- yard between gatehouse and market
    crate(-10, -21, 2, 2, 1.0)                                           # crate stack up to the market roof
    crate(-10, -23, 1, 2, 2.5)
    crate(-9, -33, 2, 2, 1.5)
    crate(-8, -31, 1, 1, 1.0)

    # ---------------------------------------------------------------- covered market
    box(-30, -10, -35, -21, 4.0, 4.5, "adobe")                          # roof slab
    box(-30, -10, -35, -21, 3.5, 4.0, "wood")                           # beams under it
    air(-29, -11, -34, -22, 3.5, 4.0)
    for bz in (-31, -26):
        box(-29, -11, bz, bz + 1, 3.5, 4.0, "wood")
    for px in (-30, -25, -20, -15, -11):
        for pz in (-28, -22):
            box(px, px + 1, pz, pz + 1, 0, 4.0, "sandstone")
            box(px, px + 1, pz, pz + 1, 0, 0.5, "adobe")
    box(-30, -29, -35, -28, 0, 4.0, "sandstone")                        # back corner piers
    box(-11, -10, -35, -32, 0, 4.0, "sandstone")
    # parapet on the roof (gaps at the ramp and the crate stack)
    box(-30, -10, -22, -21, 4.5, 5.0, "adobe")
    air(-12, -10, -22, -21, 4.5, 5.0)
    box(-30, -29, -35, -21, 4.5, 5.0, "adobe")
    box(-11, -10, -35, -21, 4.5, 5.0, "adobe")
    air(-11, -10, -23, -21, 4.5, 5.0)
    ramp(-29, -27, -33, -23, 0, 4.5, "n", "wood", fill_below_to=0)     # wooden ramp to the roof
    # stalls (counters, awnings, goods)
    for (sx0, sx1) in [(-24, -21), (-18, -14)]:
        box(sx0, sx1, -32, -31, 0, 1.0, "wood")
        box(sx0, sx1, -33, -30, 2.5, 3.0, "adobe")                      # awning
    crate(-22, -26, 2, 1, 1.0); crate(-17, -25, 1, 1, 1.5); crate(-13, -27, 1, 2, 1.0)
    pickup(-20, 4.5, -30, "grenade")
    crate(-17, -33, 2, 2, 1.5, 4.5); crate(-24, -26, 1, 1, 1.0, 4.5)     # junk on the market roof
    spawn(-24.5, 0, -24.5, 180)

    # ---------------------------------------------------------------- long hall along the west wall
    box(-30, -29, -19, 10, 0, 4.5, "sandstone")                          # its east wall
    box(-35, -29, -19, 10, 3.5, 4.0, "wood")                             # roof
    box(-35, -29, -19, 10, 4.0, 4.5, "adobe")
    for bz in range(-17, 10, 4):
        box(-35, -30, bz, bz + 1, 3.0, 3.5, "wood")                      # beams
    arch_z(-30, -9, -6, 3.0)                                             # side door to the west yard
    for wz in (-15, 3):
        air(-30, -29, wz, wz + 2, 1.5, 2.5)                              # small windows
    box(-35, -29, -20, -19, 3.0, 4.5, "sandstone")                       # lintels over both ends
    box(-35, -29, 10, 11, 3.0, 4.5, "sandstone")
    box(-36, -35, -19, 10, 3.0, 3.5, "adobe")
    crate(-35, -14, 2, 2, 1.5); crate(-32, -3, 2, 1, 1.0); crate(-35, 4, 1, 2, 2.0)
    crate(-31, 7, 1, 1, 1.0)
    pickup(-33, 0, 0, "weapon:saw")
    spawn(-32.5, 0, -17, 180)

    # ---------------------------------------------------------------- west yard
    crate(-24, -14, 2, 2, 1.5); crate(-22, -14, 1, 1, 1.0)
    crate(-11, -9, 2, 1, 1.0)
    pad(-17, 0, -9.5, 0, 13, 3.5)                                        # up onto the house south of it
    box(-18.5, -15.5, -11, -8, -0.5, 0, "brick")
    pickup(-26, 0, -9, "ammo")
    spawn(-27, 0, -12.5, -90)

    # ---------------------------------------------------------------- north house (catwalk end)
    house(-6, 10, -15, -9, 3.5, wall="adobe")
    arch_x(0, 3, -15, 2.5)                                               # north door
    arch_x(-5, -2, -10, 2.5)                                             # south door (plaza)
    arch_z(-6, -13, -11, 2.5)                                            # west door
    arch_z(9, -13, -11, 2.5)                                             # east door
    air(-1, 1, -10, -9, 3.5, 4.5)                                        # parapet gap for the catwalk
    air(9, 10, -11, -9, 3.5, 4.5)                                        # parapet gap for the bridge
    air(4, 6, -10, -9, 1.0, 2.5)                                         # window
    pickup(5, 0, -12, "health")
    ramp(1, 8, -9, -7, 0, 3.5, "w", "sandstone", fill_below_to=0)        # ramp up to the catwalk

    # ---------------------------------------------------------------- watchtower (three levels)
    house(17, 27, -14, -5, 6.5, wall="adobe", floors=(3.5,))
    ramp(18, 25, -13, -11, 0, 3.5, "e", "wood", fill_below_to=0)
    ramp(20, 26, -8, -6, 3.5, 3.0, "w", "wood", fill_below_to=3.5)
    arch_z(17, -10, -7, 2.5)                                             # ground doors
    arch_x(21, 24, -6, 2.5)
    air(17, 18, -11, -9, 3.5, 6.0)                                       # upper door to the bridge
    box(10, 17, -11, -9, 3.0, 3.5, "wood")                               # plank bridge
    box(12, 13, -11, -9, 0, 3.0, "wood")                                 # bridge post
    for (wx0, wx1, wz) in [(20, 22, -14), (23, 25, -6)]:
        air(wx0, wx1, wz, wz + 1, 4.5, 6.0)
    air(26, 27, -12, -10, 4.5, 6.0)
    pickup(22, 6.5, -10, "ammo")
    spawn(25, 0, -7.5, 90)

    # ---------------------------------------------------------------- house west of the plaza (pad roof)
    house(-26, -13, -7, 2, 4.0, wall="adobe")
    arch_x(-21, -18, -7, 2.5)
    arch_z(-14, -4, -1, 2.5)
    arch_z(-26, -4, -2, 2.5)
    air(-24, -22, 1, 2, 1.0, 2.5)                                        # window south
    pickup(-19.5, 4.0, -2.5, "health")
    crate(-23, -1, 1, 1, 1.0, 4.0)                                       # rooftop crate

    # ---------------------------------------------------------------- east lane / ne yard
    crate(28, -15, 1, 2, 1.0); crate(13, -3, 2, 1, 1.5)
    crate(10, 2, 2, 2, 2.0); crate(10, 4, 1, 1, 1.0)                     # cart in the east street
    spawn(30.5, 0, -13, 90)

    # ---------------------------------------------------------------- plaza (one pair of planters)
    for (px, pz) in [(4, -6), (-6, -6)]:
        box(px, px + 2, pz, pz + 2, 0, 1.0, "brick")
        box(px, px + 2, pz, pz + 2, 1.0, 2.0, "leaves")
    box(-1, 1, -5, -4, 0, 3.0, "sandstone")                              # catwalk post
    box(-1, 1, -5, -4, 0, 0.5, "brick")

ROT = False
half()
ROT = True
half()
ROT = False

# =============================================================================== self-symmetric middle
box(-9, 9, -9, 9, -0.5, 0, "sandstone")
box(-3, 3, -3, 3, -0.5, 0, "brick")
box(-1, 1, -9, 9, 3.0, 3.5, "wood")                                      # catwalk
pickup(0, 3.5, 0, "weapon:rocket")
# a few things that break the symmetry a little (decoration only)
palm(-20, -12)
palm(14, -5)
palm(-12, 27)
door_leaves_z(35, -28, -26)
door_leaves_z(-36, 20, 22)
crate(-5, 20, 1, 1, 1.0, 1.0)
box(-34, -33, -10, -9, 0, 0.5, "wood")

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
