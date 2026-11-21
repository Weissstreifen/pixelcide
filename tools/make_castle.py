#!/usr/bin/env python3
"""Generates levels/castle.level: a medieval castle arena (docs/level_format.md, version 2).

Layout (mirror symmetric north/south, mostly east/west too):
- keep in the middle (two floors, roof with battlements, ramps inside), a jump pad on each side to its roof
- courtyard (cobble) with a well, carts, hay and crates for cover
- great hall (east, slate gable roof) and barracks (west, two floors, wooden stairs and balcony)
- curtain walls with a corridor inside (connects towers, gatehouses, hall and barracks) and a walkable
  battlement on top, reached by ramps from the courtyard, the towers and the gatehouses
- four corner towers (three levels: ground, battlement level, roof)
- two gatehouses (north and south): gate passage with portcullis, guard rooms, upper room, roof
- a sunken moat (dry, mud floor) all around, wooden bridges at the gates, ramps and jump pads
- a grass field with trees and rocks outside, closed by a high outer wall

Grid: 1 m cells, 0.5 m layers. Courtyard and fields at y 0, moat floor at y -2.5.
"""
import math, sys

OX, OY, OZ = -44.0, -3.0, -44.0
SX, SY, SZ = 88, 28, 88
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

# =============================================================================== ground
box(-44, 44, -44, 44, -3, -0.5, "mud")              # earth
box(-44, 44, -44, 44, -0.5, 0, "grass")             # fields
box(-26, 26, -26, 26, -3, -0.5, "stone")            # castle platform
box(-22, 22, -22, 22, -0.5, 0, "cobble")            # courtyard
# moat: dry ditch 8 m wide, floor at -2.5
for (x0, x1, z0, z1) in [(-34, 34, -34, -26), (-34, 34, 26, 34), (-34, -26, -26, 26), (26, 34, -26, 26)]:
    air(x0, x1, z0, z1, -2.5, 0)
# outer wall (closes the map)
for (x0, x1, z0, z1) in [(-44, 44, -44, -43), (-44, 44, 43, 44), (-44, -43, -44, 44), (43, 44, -44, 44)]:
    box(x0, x1, z0, z1, -3, 10, "stone")
    box(x0, x1, z0, z1, 0, 2, "moss")
# ramps out of the moat (to the fields), 8 of them
for (sx, sz) in QUADS:
    mramp(sx, sz, 12, 14, -39, -34, -2.5, 2.5, "n", "mud", fill_below_to=-3)
    mramp(sx, sz, 34, 39, -14, -12, -2.5, 2.5, "e", "mud", fill_below_to=-3)
# a few stones in the moat
for (x, z) in [(30, -8), (-31, 9), (8, -31), (-9, 30), (31, 20), (-30, -20)]:
    box(x, x + 1, z, z + 1, -2.5, -1.5, "moss")

# =============================================================================== curtain walls
# north / south walls: band z [-26,-22), corridor z [-25,-23) inside, battlement walk on top at 6
for sz in HALVES:
    mbox(1, sz, -19, 19, -26, -22, -2.5, 6, "stone")
    mbox(1, sz, -19, 19, -26, -22, 5.5, 6, "cobble")    # walkway
    mair(1, sz, -19, 19, -25, -23, 0, 3)                # corridor
    mbox(1, sz, -19, 19, -25, -23, -0.5, 0, "wood")
    for x in range(-19, 19):                            # merlons on the outer edge
        if x % 2 == 0:
            mbox(1, sz, x, x + 1, -26, -25, 6, 7, "stone")
    for sx in HALVES:
        mair(sx, sz, 10, 12, -26, -25, 0.5, 2.5)          # windows to the moat
# east / west walls: band x [22,26), corridor x [23,25)
for sx in HALVES:
    mbox(sx, 1, 22, 26, -19, 19, -2.5, 6, "stone")
    mbox(sx, 1, 22, 26, -19, 19, 5.5, 6, "cobble")
    mair(sx, 1, 23, 25, -19, 19, 0, 3)
    mbox(sx, 1, 23, 25, -19, 19, -0.5, 0, "wood")
    for z in range(-19, 19):
        if z % 2 == 0:
            mbox(sx, 1, 25, 26, z, z + 1, 6, 7, "stone")
    for sz in HALVES:
        mair(sx, sz, 25, 26, -7, -5, 0.5, 2.5)            # windows to the moat
        mair(sx, sz, 22, 23, -14, -12, 0, 3)              # doors from the courtyard
# ramps from the courtyard up to the walls (north and south walls, both sides of the gate)
for (sx, sz) in QUADS:
    mramp(sx, sz, 6, 18, -22, -20, 0, 6, "e", "cobble", fill_below_to=0, fill_surface="stone")
    for k in range(3, 12):                               # stepped parapet on the courtyard side
        mbox(sx, sz, 6 + k, 7 + k, -20, -19, 0, 0.5 * (k + 1) + 1.0, "stone")

# =============================================================================== corner towers
for (sx, sz) in QUADS:
    mbox(sx, sz, 19, 29, -29, -19, -2.5, 9, "stone")
    mair(sx, sz, 20, 28, -28, -20, 0, 8.5)
    mbox(sx, sz, 20, 28, -28, -20, -0.5, 0, "wood")
    mair(sx, sz, 20, 22, -20, -19, 0, 3)                 # door to the courtyard
    mair(sx, sz, 19, 20, -25, -23, 0, 3)                 # north/south wall corridor
    mair(sx, sz, 23, 25, -20, -19, 0, 3)                 # east/west wall corridor
    mair(sx, sz, 19, 20, -25, -23, 6, 8.5)               # battlement doors
    mair(sx, sz, 23, 25, -20, -19, 6, 8.5)
    # stairs: ground -> 3 (along the outer side), landing, 3 -> 6, middle floor, 6 -> roof
    mramp(sx, sz, 26, 28, -26, -20, 0, 3, "n", "wood", fill_below_to=0, fill_surface="stone")
    mbox(sx, sz, 26, 28, -28, -26, 0, 3, "stone")
    mbox(sx, sz, 26, 28, -28, -26, 2.5, 3, "wood")
    mramp(sx, sz, 20, 26, -28, -26, 3, 3, "w", "wood", fill_below_to=0, fill_surface="stone")
    mbox(sx, sz, 20, 26, -26, -20, 5.5, 6, "wood")
    mbox(sx, sz, 20, 26, -26, -25, 0, 5.5, "stone")      # wall between the stairs and the ground room
    mbox(sx, sz, 25, 26, -25, -20, 6, 7, "wood")         # rail along the stair shaft
    mramp(sx, sz, 22, 24, -26, -20, 6, 3, "n", "wood", fill_below_to=6, clear=6)
    # arrow slits on the outer faces
    mair(sx, sz, 23, 25, -29, -28, 6.5, 8)
    mair(sx, sz, 28, 29, -25, -23, 6.5, 8)
    mair(sx, sz, 23, 24, -29, -28, 1, 2.5)
    # roof battlements
    X0, X1 = _mx(sx, 19, 29); Z0, Z1 = _mx(sz, -29, -19)
    merlons(X0, X1, Z0, Z1, 9)

# =============================================================================== gatehouses (north, south)
for sz in HALVES:
    mbox(1, sz, -6, 6, -30, -20, -2.5, 9, "stone")
    mair(1, sz, -2, 2, -30, -20, 0, 4)                   # gate passage
    mbox(1, sz, -2, 2, -30, -20, -0.5, 0, "cobble")
    for sx in HALVES:
        mair(sx, sz, 3, 5, -29, -21, 0, 3.5)             # guard room
        mbox(sx, sz, 3, 5, -29, -21, -0.5, 0, "wood")
        mair(sx, sz, 5, 6, -25, -23, 0, 3)               # -> wall corridor
        mair(sx, sz, 2, 3, -25, -23, 0, 3)               # -> gate passage
        mair(sx, sz, 3, 5, -21, -20, 0, 3)               # -> courtyard
        mair(sx, sz, 5, 6, -25, -23, 6, 8.5)             # upper room -> battlements
    mair(1, sz, -5, 5, -29, -21, 6, 8.5)                 # upper room
    mbox(1, sz, -5, 5, -29, -21, 5.5, 6, "wood")
    mair(1, sz, -2, 2, -30, -29, 6.5, 8)                 # window over the bridge
    mair(1, sz, -2, 2, -21, -20, 6.5, 8.5)               # window over the courtyard (jump down)
    mramp(1, sz, -3, 3, -29, -27, 6, 3, "e", "wood", fill_below_to=6, clear=6)   # stairs to the roof
    merlons(-6, 6, *sorted((sz * -30, sz * -20)), 9)
    # portcullis (raised): iron bar and teeth at the outer end of the passage
    mbox(1, sz, -2, 2, -30, -29, 3.5, 4, "dark")
    for x in (-2, 1):
        mbox(1, sz, x, x + 1, -30, -29, 3, 3.5, "metal")
    mbox(1, sz, -2, 2, -29, -28, 3.5, 4, "dark")         # second bar
    # wooden bridge over the moat
    mbox(1, sz, -2, 2, -34, -30, -0.5, 0, "wood")
    for x in (-3, 2):
        mbox(1, sz, x, x + 1, -34, -30, -0.5, 0.5, "wood")
        mbox(1, sz, x, x + 1, -34, -33, 0.5, 1.5, "wood")
        mbox(1, sz, x, x + 1, -31, -30, 0.5, 1.5, "wood")
    mbox(1, sz, -2, 2, -43, -34, -0.5, 0, "mud")         # road through the field

# =============================================================================== keep
box(-6, 6, -6, 6, 0, 8, "stone")
air(-5, 5, -5, 5, 0, 7.5)
box(-5, 5, -5, 5, -0.5, 0, "wood")
box(-5, 5, -5, 5, 3.5, 4, "wood")                    # first floor
box(-6, 6, -6, 6, 7.5, 8, "stone")                   # roof
merlons(-6, 6, -6, 6, 8)
for sz in HALVES:
    mramp(1, sz, -5, 3, -5, -3, 0, 4, "e", "wood", fill_below_to=0, fill_surface="stone")
    mair(1, sz, 3, 5, -6, -5, 0, 3)                      # north / south door (beside the stairs)
    # wall between the lower stairs and the hall, rising as a parapet beside the upper stairs
    for x in range(-5, 3):
        top = 4 + 0.5 * (3 - x) + 1.0
        mbox(1, sz, x, x + 1, -3, -2, 0 if x >= -3 else 3.0, top, "stone")
ramp(-5, 3, -2, 2, 4, 4, "w", "wood", fill_below_to=4, clear=6)   # wide stairs to the roof
for sx in HALVES:
    mair(sx, 1, 5, 6, -1, 1, 0, 3)                       # east / west door
    mair(sx, 1, 5, 6, -1, 1, 4.5, 6.5)                   # first floor windows (jump out)
    mair(sx, 1, 5, 6, -4, -3, 1, 2.5)                    # slits
    mair(sx, 1, 5, 6, 3, 4, 1, 2.5)
# banners (decoration) on the keep's north and south faces
for sz in HALVES:
    mbox(1, sz, -3, -2, -7, -6, 4.5, 7, "brick")
    mbox(1, sz, 0, 1, -7, -6, 4.5, 7, "brick")

# =============================================================================== great hall (east)
box(12, 22, -9, 9, 0, 6, "stone")
air(13, 21, -8, 8, 0, 5.5)
box(13, 21, -8, 8, -0.5, 0, "wood")
for k in range(5):                                   # gable roof, ridge along z at x 17
    ramp(12 + k, 13 + k, -10, 10, 6 + k * 0.5, 0.5, "e", "slate", fill_below_to=5.5, clear=0)
    ramp(21 - k, 22 - k, -10, 10, 6 + k * 0.5, 0.5, "w", "slate", fill_below_to=5.5, clear=0)
box(12, 22, -10, -9, 5.5, 6, "slate"); box(12, 22, 9, 10, 5.5, 6, "slate")
box(13, 21, -8, 8, 5.5, 6, "wood")                   # ceiling
air(12, 13, -1, 1, 0, 3)                             # west door
for sz in HALVES:
    mair(1, sz, 16, 18, -9, -8, 0, 3)                    # end doors
    mair(1, sz, 12, 13, -6, -4, 1, 3)                    # windows (jump through)
    mbox(1, sz, 15, 16, -7, -2, 0, 1, "wood")            # long tables
    mbox(1, sz, 18, 19, -7, -2, 0, 1, "wood")
box(20, 21, -6, -3, 0, 3.5, "brick")                 # hearth
box(20, 21, -5, -4, 0, 1.5, "dark")
box(20, 21, 3, 6, 0, 2, "wood")                      # cupboard

# =============================================================================== barracks (west)
box(-22, -12, -9, 9, 0, 6, "stone")
air(-21, -13, -8, 8, 0, 5.5)
box(-21, -13, -8, 8, -0.5, 0, "wood")
box(-21, -13, -8, 8, 2.5, 3, "wood")                 # upper floor
for sz in HALVES:
    mramp(-1, sz, 19, 21, -6, 0, 3, 3, "n", "wood", fill_below_to=3)    # up to the roof
    mair(-1, sz, 16, 18, -9, -8, 0, 2.5)                 # end doors
    mair(-1, sz, 12, 13, -6, -4, 3.5, 5.5)               # upper windows
    mbox(-1, sz, 20, 21, -7, -2, 0, 0.5, "wood")         # bunks
    mbox(-1, sz, 14, 15, -7, -5, 0, 1, "wood")
    mramp(-1, sz, 10, 12, -8, -2, 0, 3, "s", "wood", fill_below_to=0)   # outside stairs to the balcony
air(-13, -12, -1, 1, 3, 5.5)                         # upper door to the balcony
box(-12, -10, -2, 2, 2.5, 3, "wood")                 # balcony
for z in (-2, 1):
    box(-11, -10, z, z + 1, 0, 2.5, "wood")
air(21, 23, -1, 1, 0, 3)                             # hall <-> east wall corridor
air(-23, -21, -1, 1, 0, 2.5)                         # barracks <-> west wall corridor
for (x, z) in [(-16, -1), (-15, 0), (-17, 6)]:       # crates on the roof
    box(x, x + 1, z, z + 1, 6, 7, "wood")

# =============================================================================== courtyard cover
def well(x, z):
    box(x - 1, x + 2, z - 1, z + 2, 0, 1, "stone")
    box(x, x + 1, z, z + 1, 0, 1, "dark")
    for (px, pz) in [(x - 1, z - 1), (x + 1, z + 1)]:
        box(px, px + 1, pz, pz + 1, 1, 2.5, "wood")
    box(x - 1, x + 2, z - 1, z + 2, 2.5, 3, "slate")
def cart(x, z, along_x=True):
    if along_x:
        box(x, x + 3, z, z + 2, 0.5, 1.5, "wood")
        box(x, x + 1, z - 0.01, z + 2, 0, 0.5, "dark")
    else:
        box(x, x + 2, z, z + 3, 0.5, 1.5, "wood")
        box(x, x + 2, z, z + 1, 0, 0.5, "dark")
def hay(x, z, w=2, d=2, h=1):
    box(x, x + w, z, z + d, 0, h, "sand")
def crates(x, z):
    box(x, x + 2, z, z + 1, 0, 1, "wood")
    box(x, x + 1, z, z + 1, 1, 2, "wood")

# north courtyard
well(-12, -14)
cart(10, -15)
hay(-19, -18, 2, 2, 1); hay(-18, -17, 1, 1, 2)
crates(15, -12)
crates(-6, -16)
box(5, 7, -12, -11, 0, 1.5, "stone")                 # trough
# south courtyard (same cover, different things)
hay(11, 13, 3, 2, 1.5)
cart(-13, 14)
hay(17, 16, 2, 2, 1); hay(18, 17, 1, 1, 2)
crates(-17, 11)
crates(4, 15)
box(-7, -5, 11, 12, 0, 1.5, "stone")
# east / west lanes
for sz in HALVES:
    mbox(1, sz, 8, 10, -9, -8, 0, 1.5, "wood")
    mbox(-1, sz, 7, 8, -9, -8, 0, 1, "wood")

# jump pads to the keep roof (north and south of the keep)
for sz in HALVES:
    pad(0, 0, sz * -11, 0, 22, sz * 6)
# jump pads from the moat up to the battlements (east/west walls and north/south walls)
for (sx, sz) in QUADS:
    pad(sx * 29.5, -2.5, sz * -16, sx * -4.5, 23, 0)
    pad(sx * 15, -2.5, sz * -29.5, 0, 23, sz * 4.5)

# =============================================================================== fields outside
def tree(x, z, h=3):
    box(x, x + 1, z, z + 1, 0, h, "bark")
    box(x - 1, x + 2, z - 1, z + 2, h - 0.5, h + 1.5, "leaves")
    box(x, x + 1, z, z + 1, h + 1.5, h + 2, "leaves")
def rock(x, z, w=2, d=2, h=1.5):
    box(x, x + w, z, z + d, 0, h, "moss")
    box(x, x + 1, z, z + 1, h, h + 0.5, "moss")
# north field (rotated copy in the south)
for (sx, sz) in [(1, 1), (-1, -1)]:
    for (x, z, h) in [(-30, -39, 3), (-18, -40, 4), (9, -38, 3), (24, -40, 3.5), (38, -38, 3),
                      (38, -20, 3), (39, 4, 4), (37, 26, 3.5)]:
        tree(sx * x - (1 if sx < 0 else 0), sz * z - (1 if sz < 0 else 0), h)
    for (x, z, w, d) in [(-10, -40, 3, 2), (16, -37, 2, 2), (31, -40, 2, 3), (37, -6, 2, 3), (40, 15, 2, 2)]:
        X0, X1 = _mx(sx, x, x + w); Z0, Z1 = _mx(sz, z, z + d)
        rock(X0, Z0, w, d)
    # low ruined wall pieces
    mbox(sx, sz, -24, -20, -37, -36, 0, 2, "moss")
    mbox(sx, sz, -24, -23, -37, -34.5, 0, 1.5, "stone")
    mbox(sx, sz, 36, 37, 30, 36, 0, 2, "stone")
    mbox(sx, sz, 36, 38, 35, 36, 0, 1, "moss")
# a woodpile and a haystack (asymmetric decoration)
box(-38, -35, 16, 18, 0, 1, "bark"); box(-37, -35, 16, 18, 1, 1.5, "bark")
hay(36, -30, 2, 2, 1.5)

# =============================================================================== objects
# spawns (12)
for (sx, sz) in QUADS:
    spawn(sx * 23.5, sz * -22.5)                        # tower ground floors
spawn(-26, -38, 160); spawn(26, 38, -20)              # fields
spawn(39, -24, 135); spawn(-39, 24, -45)
spawn(17, -5, 70); spawn(-17, 5, -110)                # hall, barracks
spawn(-15, -13); spawn(15, 13)                        # courtyard

pickup(4, 8, 0, "weapon:rocket")                     # keep roof
pickup(30, -2.5, 0, "weapon:rocket")                 # moat east / west
pickup(-30, -2.5, 0, "weapon:rocket")
pickup(17, 0, 0, "weapon:saw")                       # great hall
pickup(-17, 0, 0, "weapon:saw")                      # barracks
for (sx, sz) in QUADS:
    pickup(sx * 24.5, 6, sz * -23, "grenade")           # tower middle floors
pickup(0, 6, -24, "health"); pickup(0, 6, 24, "health")   # gatehouse upper rooms
pickup(4, 4, 0, "health")                            # keep first floor
pickup(-17, 3, -2, "health")                         # barracks upper floor
pickup(14, 0, -39, "health"); pickup(-14, 0, 39, "health")
pickup(24, 0, -8, "ammo"); pickup(-24, 0, 8, "ammo")      # wall corridors
pickup(-4, 0, -27, "ammo"); pickup(4, 0, 27, "ammo")      # guard rooms

# waypoints for the bots on high places
for sz in HALVES:
    waypoint(0, 9, sz * -25)                            # gatehouse roofs
    waypoint(17, 8.5, sz * -4)                          # hall roof ridge
    waypoint(-17, 6, sz * -4)                           # barracks roof
for (sx, sz) in QUADS:
    waypoint(sx * 24, 9, sz * -24)                      # tower roofs
    waypoint(sx * 12, 6, sz * -24)                      # wall walks
    waypoint(sx * 24, 6, sz * -10)

for sx in HALVES:                                    # wall corridors
    for z in (-16, -4, 4, 16):
        waypoint(sx * 24, 0, z)
    for sz in HALVES:
        waypoint(sx * 12, 0, sz * -24)
obj('sign 0 10.4 -25 0 "Castle"')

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
