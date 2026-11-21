#!/usr/bin/env python3
"""Generates levels/castle.level: a compact medieval castle arena (docs/level_format.md, version 2).

40 x 40 m, the castle walls are the edge of the map (no moat, no fields, no path around the outside).
Layout (mirror symmetric north/south):
- keep in the middle: ground hall, first floor at 3 m (stairs inside), roof at 7 m (jump pads, hatch)
- wooden bridges into the keep's first floor: from the north and south battlements and from the
  barracks roof (west)
- north and south courtyards with cover (well, cart, hay, crates, the bridge pillars)
- great hall (east, slate gable roof) and barracks (west, flat roof at 3 m, stairs at both ends)
- battlement walks at 3 m on the north and south walls (ramps from the courtyard, gatehouse arch)
- four corner towers with stairs from the courtyard up to the battlements

Grid: 1 m cells, 0.5 m layers. Courtyard floor at y 0, outer walls 10.5 m (11.5 with merlons).
"""
import math, sys

OX, OY, OZ = -20.0, -0.5, -20.0
SX, SY, SZ = 40, 28, 40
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

def box(x0, x1, z0, z1, y0, y1, surface, shape="block"):
    """Fills the cells inside world box [x0,x1) x [y0,y1) x [z0,z1) (meters)."""
    ch = "." if surface is None else tile(surface, shape)
    for y in range(cl(y0), cl(y1)):
        for z in range(ck(z0), ck(z1)):
            for x in range(ci(x0), ci(x1)):
                put(x, y, z, ch)

def air(x0, x1, z0, z1, y0, y1):
    box(x0, x1, z0, z1, y0, y1, None)

def ramp(x0, x1, z0, z1, y_low, rise, direction, surface, fill_below_to=None, clear=4, fill_surface=None):
    """A ramp rising `rise` meters (one layer per cell) toward `direction` (n e s w). The strip is
    [x0,x1) x [z0,z1); the ramp runs along it. Cells above the ramp are cleared (`clear` layers above the
    top), below it filled down to `fill_below_to`."""
    n = int(round(rise / H))
    ch = tile(surface, "ramp_" + direction)
    solid = tile(fill_surface or surface)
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
                for y in range(layer + 1, cl(y_low + rise) + clear):
                    put(x, y, z, ".")
                if fill_below_to is not None:
                    for y in range(cl(fill_below_to), layer):
                        put(x, y, z, solid)

# ---- mirrored helpers: coordinates are given for the north-east (x > 0 east, z < 0 north) and
# multiplied by sx / sz (+1 or -1)
FLIP_X = {"e": "w", "w": "e", "n": "n", "s": "s"}
FLIP_Z = {"n": "s", "s": "n", "e": "e", "w": "w"}
def _mx(sx, a, b): return (min(sx * a, sx * b), max(sx * a, sx * b))
def mbox(sx, sz, x0, x1, z0, z1, y0, y1, surface):
    X0, X1 = _mx(sx, x0, x1); Z0, Z1 = _mx(sz, z0, z1)
    box(X0, X1, Z0, Z1, y0, y1, surface)
def mair(sx, sz, x0, x1, z0, z1, y0, y1):
    mbox(sx, sz, x0, x1, z0, z1, y0, y1, None)
def mramp(sx, sz, x0, x1, z0, z1, y_low, rise, d, surface, fill_below_to=None, clear=4, fill_surface=None):
    X0, X1 = _mx(sx, x0, x1); Z0, Z1 = _mx(sz, z0, z1)
    if sx < 0: d = FLIP_X[d]
    if sz < 0: d = FLIP_Z[d]
    ramp(X0, X1, Z0, Z1, y_low, rise, d, surface, fill_below_to, clear, fill_surface)

QUADS = [(1, 1), (-1, 1), (1, -1), (-1, -1)]
HALVES = [1, -1]  # sz: north, south

def obj(line): objects.append(line)
def yaw_to_center(x, z): return round(math.degrees(math.atan2(x, z)))
def spawn(x, z, yaw=None, y=0):
    obj("spawn %g %g %g %g" % (x, y, z, yaw_to_center(x, z) if yaw is None else yaw))
def pickup(x, y, z, kind): obj("pickup %g %g %g %s" % (x, y, z, kind))
def pad(x, y, z, vx, vy, vz): obj("pad %g %g %g %g %g %g 2 2" % (x, y, z, vx, vy, vz))
def waypoint(x, y, z): obj("waypoint %g %g %g" % (x, y, z))

def merlons(x0, x1, z0, z1, y, surface="stone"):
    """Battlement teeth (1 m tall) on the rim of the rectangle [x0,x1) x [z0,z1), every other cell."""
    for x in range(int(x0), int(x1)):
        for z in range(int(z0), int(z1)):
            rim = x in (x0, x1 - 1) or z in (z0, z1 - 1)
            if rim and (x + z) % 2 == 0:
                box(x, x + 1, z, z + 1, y, y + 1, surface)

WALL_TOP = 10.5       # outer walls (out of rocket-jump reach from the battlements)
TOWER_TOP = 12.5
WALK = 3.0            # battlements, keep first floor, barracks roof

# =============================================================================== ground + outer walls
box(-20, 20, -20, 20, -0.5, 0, "cobble")
for sz in HALVES:
    mbox(1, sz, -13, 13, -20, -19, 0, WALL_TOP, "stone")        # north / south outer wall
    mbox(1, sz, -13, 13, -20, -19, 0, 1.5, "moss")
for sx in HALVES:
    mbox(sx, 1, 19, 20, -13, 13, 0, WALL_TOP, "stone")         # east / west outer wall
    mbox(sx, 1, 19, 20, -13, 13, 0, 1.5, "moss")
for x in range(-13, 13):                                     # merlons on the outer walls
    if x % 2 == 0:
        for sz in HALVES:
            mbox(1, sz, x, x + 1, -20, -19, WALL_TOP, WALL_TOP + 1, "stone")
for z in range(-13, 13):
    if z % 2 == 0:
        for sx in HALVES:
            mbox(sx, 1, 19, 20, z, z + 1, WALL_TOP, WALL_TOP + 1, "stone")

# =============================================================================== battlement walks
for sz in HALVES:
    mbox(1, sz, -13, 13, -19, -17, 0, WALK, "stone")
    mbox(1, sz, -13, 13, -19, -17, WALK - 0.5, WALK, "cobble")
    for x in (-11, -8, 7, 10):                                # slits in the wall above the walk
        mbox(1, sz, x, x + 1, -20, -19, 5.0, 6.5, "dark")
    # gatehouse: tall block over the middle of the wall, the walk passes through an arch
    mbox(1, sz, -3, 3, -20, -17, 0, TOWER_TOP, "stone")
    merlons(-3, 3, *sorted((sz * -20, sz * -17)), TOWER_TOP)
    mair(1, sz, -3, 3, -19, -17, WALK, WALK + 2.5)            # arch for the walk
    mbox(1, sz, -3, 3, -19, -17, WALK - 0.5, WALK, "cobble")
    mair(1, sz, -2, 2, -19, -17, 0, 2.5)                      # gate niche below
    for x in range(-2, 2):                                    # closed portcullis (solid bars)
        mbox(1, sz, x, x + 1, -20, -19, 0, 2.5, "metal" if x % 2 == 0 else "dark")
    mbox(1, sz, -3, 3, -17, -16, 6.5, 7.5, "dark")            # lintel decoration
    mbox(1, sz, -1, 1, -17, -16, 7.5, 9.5, "brick")           # banner
# ramps from the courtyard to the walks, with a stepped parapet on the courtyard side
for (sx, sz) in QUADS:
    mramp(sx, sz, 4, 10, -17, -15, 0, WALK, "e", "cobble", fill_below_to=0, fill_surface="stone")
    for k in range(2, 6):
        mbox(sx, sz, 4 + k, 5 + k, -15, -14, 0, 0.5 * (k + 1) + 1.0, "stone")

# =============================================================================== corner towers
for (sx, sz) in QUADS:
    mbox(sx, sz, 13, 20, -20, -13, 0, TOWER_TOP, "stone")
    X0, X1 = _mx(sx, 13, 20); Z0, Z1 = _mx(sz, -20, -13)
    merlons(X0, X1, Z0, Z1, TOWER_TOP)
    mair(sx, sz, 14, 19, -19, -14, 0, 5.5)
    mbox(sx, sz, 14, 19, -19, -14, -0.5, 0, "wood")
    mair(sx, sz, 14, 16, -14, -13, 0, 2.5)                     # door to the courtyard (south face)
    mair(sx, sz, 13, 14, -16, -14, 0, 2.5)                     # door to the courtyard (west face)
    mair(sx, sz, 13, 14, -19, -17, WALK, WALK + 2.5)           # door to the battlements
    mramp(sx, sz, 17, 19, -17, -14, 0, 1.5, "n", "wood", fill_below_to=0, fill_surface="stone")
    mbox(sx, sz, 17, 19, -19, -17, 0, 1.5, "stone")            # landing
    mbox(sx, sz, 17, 19, -19, -17, 1, 1.5, "wood")
    mramp(sx, sz, 14, 17, -19, -17, 1.5, 1.5, "w", "wood", fill_below_to=0, fill_surface="stone")
    mbox(sx, sz, 14, 17, -17, -14, WALK - 0.5, WALK, "wood")   # upper landing
    mbox(sx, sz, 15, 16, -14, -13, 7, 8.5, "dark")             # slits
    mbox(sx, sz, 13, 14, -17, -16, 7, 8.5, "dark")

# =============================================================================== keep
box(-5, 5, -5, 5, 0, 7, "stone")
air(-4, 4, -4, 4, 0, 6.5)
box(-4, 4, -4, 4, -0.5, 0, "wood")
box(-4, 4, -4, 4, WALK - 0.5, WALK, "wood")             # first floor
merlons(-5, 5, -5, 5, 7)
# stairs (point symmetric): north-west one rises north, south-east one rises south
ramp(-4, -2, -4, 2, 0, WALK, "n", "wood", fill_below_to=0, fill_surface="stone")
ramp(2, 4, -2, 4, 0, WALK, "s", "wood", fill_below_to=0, fill_surface="stone")
air(-1, 1, -1, 1, 6.5, 7)                               # roof hatch
for sz in HALVES:
    mair(1, sz, -1, 1, -5, -4, 0, 2.5)                      # ground doors north / south
    mair(1, sz, -1, 1, -5, -4, WALK, WALK + 2.5)            # first floor doors (bridges)
    mbox(1, sz, -4, -3, -6, -5, 3.5, 6, "brick")            # banners
    mbox(1, sz, 3, 4, -6, -5, 3.5, 6, "brick")
air(-5, -4, 2, 4, 0, 2.5)                               # west ground door
air(-5, -4, 2, 4, WALK, WALK + 2.5)                     # west first floor door (barracks bridge)
air(4, 5, -4, -2, 0, 2.5)                               # east ground door
air(4, 5, -4, -2, WALK + 0.5, WALK + 2.5)               # east window (jump out)
air(4, 5, 2, 3, 1, 2.5); air(-5, -4, -3, -2, 1, 2.5)    # slits

# bridges into the keep's first floor
for sz in HALVES:
    mbox(1, sz, -1, 1, -17, -5, WALK - 0.5, WALK, "wood")
    for x in (-2, 1):
        mbox(1, sz, x, x + 1, -16, -6, WALK - 0.5, WALK + 0.5, "wood")    # low side rails
    mbox(1, sz, -1, 1, -12, -10, 0, WALK - 0.5, "stone")    # pillar
box(-9, -5, 2, 4, WALK - 0.5, WALK, "wood")             # barracks roof -> keep

# =============================================================================== great hall (east)
box(9, 19, -6, 6, 0, 4.5, "stone")
air(10, 18, -5, 5, 0, 4)
box(10, 18, -5, 5, -0.5, 0, "wood")
box(10, 18, -5, 5, 4, 4.5, "wood")                      # ceiling
for k in range(5):                                      # gable roof, ridge along z at x 14
    ramp(9 + k, 10 + k, -7, 7, 4.5 + k * 0.5, 0.5, "e", "slate", fill_below_to=4.5, clear=0)
    ramp(18 - k, 19 - k, -7, 7, 4.5 + k * 0.5, 0.5, "w", "slate", fill_below_to=4.5, clear=0)
box(9, 19, -7, -6, 4, 4.5, "slate"); box(9, 19, 6, 7, 4, 4.5, "slate")
air(9, 10, -1, 1, 0, 2.5)                               # west door
for sz in HALVES:
    mair(1, sz, 13, 15, -6, -5, 0, 2.5)                     # end doors
    mair(1, sz, 9, 10, -4, -2, 1, 3)                        # windows (jump through)
    mbox(1, sz, 11, 12, -4, -1, 0, 1, "wood")               # tables
    mbox(1, sz, 16, 17, -4, -1, 0, 1, "wood")
box(17, 18, -1, 1, 0, 3, "brick")                       # hearth
box(17, 18, -1, 0, 0, 1.5, "dark")

# =============================================================================== barracks (west)
box(-19, -9, -6, 6, 0, WALK, "stone")
air(-18, -10, -5, 5, 0, WALK - 0.5)
box(-18, -10, -5, 5, -0.5, 0, "wood")
box(-19, -9, -6, 6, WALK - 0.5, WALK, "wood")           # flat roof deck
for sz in HALVES:
    mramp(-1, sz, 11, 13, -12, -6, 0, WALK, "s", "wood", fill_below_to=0)   # stairs up to the roof
    mair(-1, sz, 9, 10, -4, -2, 0, 2.5)                     # doors (east face)
    mbox(-1, sz, 17, 18, -4, -1, 0, 0.5, "wood")            # bunks
    mbox(-1, sz, 14, 16, -5, -4, 0, 1, "wood")
    mbox(-1, sz, 18, 19, -6, -2, WALK, WALK + 0.5, "stone") # low parapet on the roof (west edge)
for (x, z) in [(-17, -1), (-16, 0), (-13, 4)]:          # crates on the roof
    box(x, x + 1, z, z + 1, WALK, WALK + 1, "wood")

# =============================================================================== courtyard cover
def well(x, z):
    box(x - 1, x + 2, z - 1, z + 2, 0, 1, "stone")
    box(x, x + 1, z, z + 1, 0, 1, "dark")
    for (px, pz) in [(x - 1, z - 1), (x + 1, z + 1)]:
        box(px, px + 1, pz, pz + 1, 1, 2.5, "wood")
    box(x - 1, x + 2, z - 1, z + 2, 2.5, 3, "slate")
well(-7, -10)
box(6, 9, -12, -10, 0.5, 1.5, "wood"); box(6, 7, -12, -10, 0, 0.5, "dark"); box(8, 9, -12, -10, 0, 0.5, "dark")  # cart
box(6, 9, 10, 12, 0, 1.5, "sand")                       # hay (south)
box(-8, -6, 9, 11, 0, 1, "wood"); box(-8, -7, 9, 10, 1, 2, "wood")   # crates (south)
box(-5, -3, 10, 11, 0, 1.5, "stone")                    # trough (south)

# jump pads to the keep roof
for sz in HALVES:
    pad(-3, 0, sz * -8, 0, 21, sz * 5)

# =============================================================================== objects
for (sx, sz) in QUADS:
    spawn(sx * 15, sz * -15.5)                         # tower ground rooms
spawn(13, -3, 70); spawn(-14, 3, -110)               # hall, barracks
spawn(-10, -12); spawn(11, 12)                          # courtyards

pickup(2, 7, 2, "weapon:rocket")                     # keep roof
pickup(14, 0, 0, "weapon:saw")                       # great hall
pickup(-14, 0, 0, "weapon:saw")                      # barracks
pickup(-15, WALK, -15.5, "grenade")                  # NW tower upper landing
pickup(15, WALK, 15.5, "grenade")                    # SE tower upper landing
pickup(-14, WALK, -2, "grenade")                     # barracks roof
pickup(-8, WALK, -18, "health"); pickup(8, WALK, 18, "health")   # battlements
pickup(0, 0, -18, "health"); pickup(0, 0, 18, "health")   # gate niches
pickup(9, 0, -8, "ammo"); pickup(-9, 0, 8, "ammo")

for sz in HALVES:
    waypoint(0, WALK, sz * -11)                        # bridges
    waypoint(14, 7, sz * -3)                           # hall roof ridge
waypoint(0, 7, -3); waypoint(0, 7, 3)                # keep roof
waypoint(-14, WALK, 0)

# =============================================================================== checks
# nothing may stick out above the walls, and no stray cells above the intended heights
for y in range(cl(TOWER_TOP + 1), SY):
    start = y * SZ * SX
    assert cells[start:start + SZ * SX].count(b".") == SZ * SX, "cells above the towers at layer %d" % y
for z in range(SZ):
    for x in range(SX):
        wx, wz = x + OX, z + OZ
        inner = -13 <= wx < 13 and -13 <= wz < 13
        if inner:
            top = max((y for y in range(SY) if cells[(y * SZ + z) * SX + x] != ord(".")), default=0)
            assert top < cl(8.5), "tall column in the courtyard at %g %g (y %g)" % (wx, wz, top * H + OY)

# =============================================================================== write
pal_lines = ["tile %s %s %s" % (k, v[0], v[1]) for k, v in sorted(palette.items())]
out = ["paper_level 2", 'name "Castle"', "cell 1 0.5", "origin %g %g %g" % (OX, OY, OZ),
       "size %d %d %d" % (SX, SY, SZ), ""] + pal_lines
for y in range(SY):
    start = y * SZ * SX
    layer = cells[start:start + SZ * SX]
    if layer.count(b".") == SZ * SX:
        continue
    out += ["", "layer %d" % y] + [layer[z * SX:(z + 1) * SX].decode() for z in range(SZ)]
out += [""] + objects
open(sys.argv[1] if len(sys.argv) > 1 else "levels/castle.level", "w").write("\n".join(out) + "\n")
print("written, %d tiles, %d objects" % (len(palette), len(objects)))
