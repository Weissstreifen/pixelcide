#!/usr/bin/env python3
"""Generates levels/jungle.level: a compact jungle arena around an ancient stepped temple
(docs/level_format.md, v2). 40 x 40 m, closed by cliffs.

Layout (180-degree rotationally symmetric around (0, 0); every route leads into the temple):
- Center: two-tier stepped temple. Stairs ground -> tier 1 (3 m) on N/S, tier 1 -> tier 2 (5 m) on E/W,
  altar with four pillars and a roof frame on top. Inside tier 1: a hall around a tall chamber; doors E/W,
  side doors N/S, drop holes from both terraces.
- West / east: a giant tree with a platform at 3 m (ramp up from the outside), a short plank bridge straight
  onto the temple's first terrace, plank steps spiralling round the trunk to a leaf canopy (8.5 m).
- North-east / south-west: a ruined shrine (room inside, collapsed roof, stairs to the roof at 3 m) with a
  plank landing onto the temple's tier 1 corner.
- Small mud dips, broken walls, pillars and bushes as cover.

Grid: 1 m cells, 0.5 m layers, ground top at y 0.
"""
import math, random, sys


OX, OY, OZ = -20.0, -2.0, -20.0
SX, SY, SZ = 40, 36, 40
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

def get(x, y, z):
    if 0 <= x < SX and 0 <= y < SY and 0 <= z < SZ:
        return chr(cells[(y * SZ + z) * SX + x])
    return "."

def box(x0, x1, z0, z1, y0, y1, surface, shape="block"):
    """Fills the cells inside world box [x0,x1) x [y0,y1) x [z0,z1) (meters)."""
    ch = "." if surface is None else tile(surface, shape)
    for y in range(cl(y0), cl(y1)):
        for z in range(ck(z0), ck(z1)):
            for x in range(ci(x0), ci(x1)):
                put(x, y, z, ch)

def air(x0, x1, z0, z1, y0, y1):
    box(x0, x1, z0, z1, y0, y1, None)

def ramp(x0, x1, z0, z1, y_low, rise, direction, surface, fill_below_to=None, clear=2.0):
    """A ramp rising `rise` meters (one layer per cell) toward `direction` (n e s w) along the strip
    [x0,x1) x [z0,z1). Cells above it are cleared (`clear` m above the top); below filled down to
    `fill_below_to`."""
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
                for y in range(layer + 1, cl(y_low + rise + clear)):
                    put(x, y, z, ".")
                if fill_below_to is not None:
                    for y in range(cl(fill_below_to), layer):
                        put(x, y, z, solid)

# ---------------------------------------------------------------- symmetry helpers
FLIP = {"n": "s", "s": "n", "e": "w", "w": "e"}
ROT2 = [(False, False), (True, True)]                       # identity + 180 degree rotation
MIR4 = [(False, False), (True, False), (False, True), (True, True)]

def _tx(x0, x1, mx): return (-x1, -x0) if mx else (x0, x1)

def sbox(x0, x1, z0, z1, y0, y1, surface, sym=ROT2):
    for mx, mz in sym:
        a, b = _tx(x0, x1, mx)
        c, d = _tx(z0, z1, mz)
        box(a, b, c, d, y0, y1, surface)

def sair(x0, x1, z0, z1, y0, y1, sym=ROT2):
    sbox(x0, x1, z0, z1, y0, y1, None, sym)

def sramp(x0, x1, z0, z1, y_low, rise, direction, surface, fill_below_to=None, sym=ROT2, clear=2.0):
    for mx, mz in sym:
        a, b = _tx(x0, x1, mx)
        c, d = _tx(z0, z1, mz)
        dr = direction
        if mx and dr in "ew": dr = FLIP[dr]
        if mz and dr in "ns": dr = FLIP[dr]
        ramp(a, b, c, d, y_low, rise, dr, surface, fill_below_to, clear)

def obj(line): objects.append(line)
def face(x, z, tx=0.0, tz=0.0):
    return round(math.degrees(math.atan2(-(tx - x), -(tz - z))) / 15) * 15
def spawn(x, z, yaw, y=0): obj("spawn %g %g %g %g" % (x, y, z, yaw))
def pickup(x, y, z, kind): obj("pickup %g %g %g %s" % (x, y, z, kind))
def pad(x, y, z, vx, vy, vz): obj("pad %g %g %g %g %g %g 2 2" % (x, y, z, vx, vy, vz))
def waypoint(x, y, z): obj("waypoint %g %g %g" % (x, y, z))

def spickup(x, y, z, kind, sym=ROT2):
    for mx, mz in sym:
        pickup(-x if mx else x, y, -z if mz else z, kind)

rng = random.Random(7)
DECK = 3.0

# ================================================================== ground
box(-20, 20, -20, 20, -1.5, -0.5, "mud")
box(-20, 20, -20, 20, -0.5, 0, "grass")

# ================================================================== temple
box(-7, 7, -7, 7, -0.5, 0, "cobble")                    # floor inside
box(-7, 7, -7, 7, 0, 3, "sandstone")                    # tier 1
box(-4, 4, -4, 4, 3, 5, "sandstone")                    # tier 2
box(-7, 7, -7, 7, 0, 0.5, "adobe")                      # darker base courses
box(-4, 4, -4, 4, 3, 3.5, "adobe")
box(-7, 7, -7, 7, 2.5, 3, "moss")                       # moss rims on the terraces
box(-4, 4, -4, 4, 4.5, 5, "moss")
air(-6, 6, -6, 6, 0, 2.5)                               # hall
air(-3, 3, -3, 3, 2.5, 4.5)                             # tall chamber in the middle
sbox(-4, -3, -4, -3, 0, 4.5, "moss", MIR4)              # chamber corner pillars
# doors: E/W 4 wide, N/S side doors
sair(-7, -6, -2, 2, 0, 2.5)
sair(3, 5, -7, -6, 0, 2.5)
sair(-5, -3, -7, -6, 0, 2.5)                            # second door on each N/S face
sair(-7, -6, -6, -4, 1.0, 2.5, MIR4)                    # windows on the E/W faces
# drop holes: tier 1 terrace -> hall, tier 2 terrace -> chamber
sair(4, 6, -6, -4, 2.5, 3)
sair(1, 3, -3, -1, 4.5, 5)
# stairs ground -> tier 1 (N/S) with cheek walls
for k in range(6):
    sbox(-2, 2, -13 + k, -12 + k, 0, 0.5 * (k + 1), "stone")
    sbox(-3, -2, -13 + k, -12 + k, 0, 0.5 * (k + 1) + 0.5, "sandstone", MIR4)
# stairs tier 1 -> tier 2 (E/W)
for k in range(3):
    sbox(6 - k, 7 - k, -2, 2, 3, 3.5 + 0.5 * k, "stone")
# altar top: altar block and four pillars
box(-1, 1, -1, 1, 5, 5.5, "sandstone")
sbox(-4, -3, -4, -3, 5, 7.5, "moss", MIR4)
# overgrowth (asymmetric)
for (x0, x1, z0, z1, y0, y1) in [(-7, -5, 7, 8, 0, 1.5), (5, 7, -8, -7, 0, 1.0), (7, 8, 3, 5, 0, 2.0),
                                 (-8, -7, -6, -4, 0, 1.0), (-4, -2, 4, 5, 3, 4)]:
    box(x0, x1, z0, z1, y0, y1, "leaves")

# ================================================================== trees (west, and rotated east)
for mx, mz in ROT2:
    sx = -1 if mx else 1
    def B(x0, x1, z0, z1, y0, y1, s, mx=mx, mz=mz):
        a, b = _tx(x0, x1, mx)
        c, d = _tx(z0, z1, mz)
        box(a, b, c, d, y0, y1, s)
    B(-18, -10, -10, -2, DECK - 0.5, DECK, "wood")      # platform
    for (px, pz) in [(-11, -3), (-11, -10), (-18, -3)]:
        B(px, px + 1, pz, pz + 1, 0, DECK - 0.5, "bark")
    B(-15, -12, -7, -4, -1, 7.5, "bark")                # trunk
    B(-12, -11, -6, -5, 0, 1.5, "bark")                 # roots
    B(-16, -15, -5, -4, 0, 1.0, "bark")
    for z in range(-12, 2):
        for x in range(-20, -6):
            d = math.hypot(x + 0.5 + 13.5, z + 0.5 + 5.5)
            if d < 5.2:
                B(x, x + 1, z, z + 1, 7, 8, "leaves")
            if d < 3.2:
                B(x, x + 1, z, z + 1, 8, 8.5, "leaves")
    # spiral steps round the trunk to the canopy
    ring = [(-11 - k, -8) for k in range(6)] + [(-16, -7 + k) for k in range(5)]
    for k, (rx, rz) in enumerate(ring):
        top = DECK + 0.5 * (k + 1)
        B(rx, rx + 1, rz, rz + 1, top - 0.5, top, "wood")
        B(rx, rx + 1, rz, rz + 1, top, top + 2.0, None)
        if k in (2, 5, 8):
            waypoint(sx * (rx + 0.5), top, sx * (rz + 0.5))
    # ramp from the north up to the platform
    a, b = _tx(-17, -15, mx)
    c, d = _tx(-16, -10, mz)
    ramp(a, b, c, d, 0, DECK, "n" if mz else "s", "wood", clear=2.5)
    B(-18, -17, -16, -15, 0, 1.5, "bark")               # rope posts at the foot
    B(-15, -14, -16, -15, 0, 1.5, "bark")
    # bridge straight onto the temple's first terrace
    B(-10, -7, -5, -3, DECK - 0.5, DECK, "wood")
    B(-9, -8, -6, -5, DECK - 0.5, DECK + 1, "bark")
    B(-9, -8, -3, -2, DECK - 0.5, DECK + 1, "bark")

# ================================================================== ruined shrines (NE, and rotated SW)
for mx, mz in ROT2:
    def B(x0, x1, z0, z1, y0, y1, s, mx=mx, mz=mz):
        a, b = _tx(x0, x1, mx)
        c, d = _tx(z0, z1, mz)
        box(a, b, c, d, y0, y1, s)
    B(9, 16, -16, -9, 0, DECK, "moss")
    B(9, 16, -16, -9, 0, 0.5, "cobble")
    B(10, 15, -15, -10, 0.5, DECK - 0.5, None)          # room (cobble floor at 0.5)
    B(10, 15, -16, -15, DECK - 0.5, DECK, "cobble")
    B(11, 13, -15, -13, DECK - 0.5, DECK, None)          # collapsed roof
    B(9, 10, -14, -12, 0, 2.5, None)                     # door west
    B(12, 14, -10, -9, 0, 2.5, None)                     # door south
    B(15, 16, -12, -10, 1.0, 2.5, None)                  # window east
    B(12, 14, -16, -15, 1.0, 2.5, None)                  # window north
    B(15, 16, -16, -15, DECK, DECK + 1.5, "moss")        # broken corner stub
    B(9, 10, -10, -9, DECK, DECK + 1.0, "moss")
    for k in range(6):                                   # stairs up the north side to the roof
        B(9 + k, 10 + k, -18, -16, 0, 0.5 * (k + 1), "cobble")
    B(6, 10, -10, -6, DECK - 0.5, DECK, "wood")           # landing onto the temple's corner

# ================================================================== cover
for mx, mz in ROT2:
    def B(x0, x1, z0, z1, y0, y1, s, mx=mx, mz=mz):
        a, b = _tx(x0, x1, mx)
        c, d = _tx(z0, z1, mz)
        box(a, b, c, d, y0, y1, s)
    # mud dip north-west of the stairs, a log lying in it
    B(-11, -5, -17, -14, -1, 0, None)
    B(-11, -5, -17, -14, -1.5, -1, "mud")
    B(-10, -9, -17, -14, -1, -0.5, "bark")
    B(4, 7, -14, -13, 0, 2, "moss")                      # broken wall
    B(5, 6, -14, -13, 2, 2.5, "moss")
    B(-9, -7, -11, -9, 0, 1.0, "leaves")                 # low bush
    B(13, 15, -7, -5, 0, 2, "leaves")
    B(9, 11, -3, -1, 0, 1.0, "moss")                     # low rock east of the temple door
    B(-3, -1, -19, -18, 0, 1.0, "bark")                  # log at the north cliff
# asymmetric details
for (x, z, h, s) in [(-3, 9, 1.0, "leaves"), (16, 15, 1.5, "leaves"), (-17, 12, 1.0, "bark"),
                     (11, -18, 1.0, "leaves"), (-12, 6, 1.5, "leaves"), (17, -2, 1.0, "bark")]:
    box(x, x + 1, z, z + 1, 0, h, s)

# ================================================================== cliffs (enclosure), drawn last
for z in range(SZ):
    for x in range(SX):
        cx, cz = x + OX + 0.5, z + OZ + 0.5
        m = max(abs(cx), abs(cz))
        if m < 17:
            continue
        if m < 18:                                       # irregular inner face: only into empty space
            if rng.random() < 0.6 or any(get(x, y, z) != "." for y in range(cl(0), cl(10))):
                continue
        top = 14 + rng.choice([0, 0, 0.5, 1, 1.5])
        for y in range(cl(-1.5), cl(top)):
            yy = y * H + OY
            if get(x, y, z) != "." and yy < 10 and m < 18:
                continue
            band_k = int(yy + (x * 7 + z * 3) % 3) // 3
            surf = "moss" if yy < 2.5 or (top - yy) < 1.5 else ("stone", "moss", "cobble", "moss")[band_k % 4]
            put(x, y, z, tile(surf))
        if rng.random() < 0.35:
            for y in range(cl(top), cl(top + rng.choice([0.5, 1.0]))):
                put(x, y, z, tile("leaves"))
for _ in range(50):                                      # vines
    side = rng.randrange(4)
    t = rng.randrange(-16, 16)
    y1 = 14
    y0 = y1 - rng.choice([3, 4, 5, 6])
    if side == 0: box(t, t + 1, -18, -17, y0, y1, "leaves")
    elif side == 1: box(t, t + 1, 17, 18, y0, y1, "leaves")
    elif side == 2: box(-18, -17, t, t + 1, y0, y1, "leaves")
    else: box(17, 18, t, t + 1, y0, y1, "leaves")

# ================================================================== jump pads: west / east of the temple onto tier 2
pad(-11.5, 0, 0, 7, 18, 0)
pad(11.5, 0, 0, -7, 18, 0)

# ================================================================== spawns, pickups
for (x, z) in [(-16.5, -16.5), (0.5, -16.5), (-16.5, 4.5), (5.5, -11.5)]:
    spawn(x, z, face(x, z))
    spawn(-x, -z, face(-x, -z))
pickup(0, 5.5, 0, "weapon:rocket")                       # altar top
spickup(12.5, 0.5, -12.5, "weapon:saw")                  # shrine rooms
pickup(0, 0, 0, "grenade")                               # chamber
spickup(-7.5, -1, -15.5, "grenade")                      # mud dips
spickup(5.5, DECK, 5.5, "health")                        # tier 1 terrace corners
spickup(-12.5, DECK, -9.5, "health")                     # tree platforms
spickup(14.5, DECK, -10.5, "ammo")                       # shrine roofs

# ================================================================== sanity check of objects
for line in objects:
    t = line.split()
    if t[0] not in ("spawn", "pickup", "pad"):
        continue
    x, y, z = float(t[1]), float(t[2]), float(t[3])
    X, Y, Z = ci(x), cl(y), ck(z)
    free = all(get(X, yy, Z) == "." for yy in range(Y, Y + 4))
    floor = get(X, Y - 1, Z) != "."
    if not (free and floor):
        print("WARN %s: free=%s floor=%s" % (line, free, floor))

# ================================================================== write
pal_lines = ["tile %s %s %s" % (k, v[0], v[1]) for k, v in sorted(palette.items())]
out = ["paper_level 2", 'name "Jungle Temple"', "cell 1 0.5", "origin %g %g %g" % (OX, OY, OZ),
       "size %d %d %d" % (SX, SY, SZ), ""] + pal_lines
for y in range(SY):
    start = y * SZ * SX
    layer = cells[start:start + SZ * SX]
    if layer.count(b".") == SZ * SX:
        continue
    out += ["", "layer %d" % y] + [layer[z * SX:(z + 1) * SX].decode() for z in range(SZ)]
out += [""] + objects
open(sys.argv[1] if len(sys.argv) > 1 else "levels/jungle.level", "w").write("\n".join(out) + "\n")
print("written, %d tiles, %d objects" % (len(palette), len(objects)))
