#!/usr/bin/env python3
"""Generates levels/jungle.level: a jungle arena around an ancient stepped temple (docs/level_format.md, v2).

Layout (main layout is 180-degree rotationally symmetric around (0, 0), most of it even mirror symmetric):
- Center: a three-tier stepped temple. Stairs: ground -> tier 1 on N/S, tier 1 -> tier 2 on E/W, tier 2 ->
  altar top on N/S. Inside tier 1: an ambulatory (ring corridor) around a tall central chamber; doors E/W at
  ground, side doors on N/S faces, drop holes from the tier 1 and tier 2 terraces.
- A sunken mud moat (2 m deep ravine) rings the temple island; crossed by stone causeways N/S, plank bridges
  E/W (you can walk underneath both), fallen logs; ramps notched into both banks.
- Outer jungle: four giant trees in the corners (wooden platform at 3 m, leaf canopy you can stand on, pad up),
  four ruined towers in the middle of each side; rope-plank bridges at 3 m link trees and towers into an
  elevated ring; high bridges E/W from the towers to the temple's first terrace.
- Cliffs enclose everything (16-18 m).

Grid: 1 m cells, 0.5 m layers, ground top at y 0, moat floor at y -2.
"""
import math, random, sys

OX, OY, OZ = -36.0, -3.0, -36.0
SX, SY, SZ = 72, 46, 72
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

# ================================================================== ground + moat
box(-36, 36, -36, 36, -1, -0.5, "mud")
box(-36, 36, -36, 36, -0.5, 0, "grass")

def band(c):          # cell center inside the moat band (19 < |c| < 23 in the max norm)
    return 19 < c < 23

MOAT_Y = -2.0
for z in range(SZ):
    for x in range(SX):
        cx, cz = x + OX + 0.5, z + OZ + 0.5
        m = max(abs(cx), abs(cz))
        if 18 < m < 24:                                       # banks + bed: mud down to -2.5
            for y in range(cl(-2.5), cl(-1)):
                put(x, y, z, tile("mud"))
        if 19 < m < 23:
            for y in range(cl(MOAT_Y), cl(0)):
                put(x, y, z, ".")

# ramps notched into the banks (both rotational pairs)
def notch_n_outer(x0, x1):   # outer bank on the north side, ramp rising north out of the moat
    sbox(x0 - 1, x1 + 1, -28, -23, -2.5, -1, "mud")
    sramp(x0, x1, -27, -23, MOAT_Y, 2, "n", "mud", fill_below_to=-2.5)
def notch_n_inner(x0, x1):   # inner bank on the north side, ramp rising south onto the island
    sbox(x0 - 1, x1 + 1, -19, -14, -2.5, -1, "mud")
    sramp(x0, x1, -19, -15, MOAT_Y, 2, "s", "mud", fill_below_to=-2.5)
def notch_w_outer(z0, z1):
    sbox(-28, -23, z0 - 1, z1 + 1, -2.5, -1, "mud")
    sramp(-27, -23, z0, z1, MOAT_Y, 2, "w", "mud", fill_below_to=-2.5)
def notch_w_inner(z0, z1):
    sbox(-19, -14, z0 - 1, z1 + 1, -2.5, -1, "mud")
    sramp(-19, -15, z0, z1, MOAT_Y, 2, "e", "mud", fill_below_to=-2.5)
notch_n_outer(8, 11)
notch_n_inner(-12, -9)
notch_w_outer(-12, -9)
notch_w_inner(8, 11)
# the grass edge over the notches: put grass back on the cells next to the ramps' tops
# (ramp() cleared only the ramp cells themselves)

# stone causeways N/S (deck 0..0.5, 2 m clearance below), parapets
sbox(-3, 3, -24, -18, 0, 0.5, "cobble")
sbox(-3, -2, -23, -19, 0.5, 1.0, "stone")
sbox(2, 3, -23, -19, 0.5, 1.0, "stone")
sbox(-3, -2, -24, -23, 0.5, 2.0, "moss", MIR4)          # gate posts on both banks
sbox(-3, -2, -19, -18, 0.5, 2.0, "moss", MIR4)
sbox(-3, 3, -23, -19, -2.5, -2, "cobble")               # paved ford under the causeway
# plank bridges E/W (deck 0..0.5), rope posts
sbox(-24, -18, -2, 2, 0, 0.5, "wood")
for xp in (-24, -21, -19):
    sbox(xp, xp + 1, -3, -2, 0, 1.5, "bark")
    sbox(xp, xp + 1, 2, 3, 0 if xp != -21 else MOAT_Y, 1.5, "bark")
sbox(-21, -20, -3, -2, MOAT_Y, 0, "bark")
# fallen logs across the moat (1 m wide balance crossing, top at ground level)
sbox(14, 15, -24, -18, -1, 0, "bark")
sbox(-24, -18, -16, -15, -1, 0, "bark")
# boulders and bushes in the moat break the long channel sightlines
sbox(-16, -14, -22, -21, MOAT_Y, -0.5, "moss")
sbox(5, 6, -21, -19, MOAT_Y, -1.0, "moss")
sbox(-22, -20, 13, 15, MOAT_Y, 0.0, "leaves")
sbox(19, 20, -6, -4, MOAT_Y, -1.0, "moss")
sbox(-22, -21, 20, 22, MOAT_Y, -0.5, "moss", MIR4)       # corner rocks
sbox(-23, -21, -23, -21, MOAT_Y, -1.5, "moss", MIR4)

# ================================================================== temple
box(-11, 11, -11, 11, -0.5, 0, "cobble")                # floor inside
box(-11, 11, -11, 11, 0, 3, "sandstone")                # tier 1
box(-7, 7, -7, 7, 3, 5, "sandstone")                    # tier 2
box(-3, 3, -3, 3, 5, 7, "sandstone")                    # tier 3
for (a, y0) in [(11, 0), (7, 3), (3, 5)]:                # a darker base course on every tier
    box(-a, a, -a, a, y0, y0 + 0.5, "adobe")
# moss rims on the terrace tops
box(-11, 11, -11, 11, 2.5, 3, "moss")
box(-7, 7, -7, 7, 4.5, 5, "moss")
box(-3, 3, -3, 3, 6.5, 7, "moss")
air(-10, 10, -10, 10, 0, 2.5)                           # ambulatory hall
air(-6, 6, -6, 6, 2.5, 4.5)                             # tall central chamber
air(-2, 2, -2, 2, 5, 6.5)                               # (hollow top tier)
# chamber walls (ring between ambulatory and chamber) with doors N/S
for (x0, x1, z0, z1) in [(-7, 7, -7, -6), (-7, 7, 6, 7), (-7, -6, -7, 7), (6, 7, -7, 7)]:
    box(x0, x1, z0, z1, 0, 4.5, "moss")
sair(-1, 1, -7, -6, 0, 2.5)                             # chamber doors N/S
sair(-7, -6, 2, 4, 0, 2.5)                              # and one side door each W/E (rotated)
# outer doors E/W (4 wide) and side doors on the N/S faces
sair(-11, -10, -2, 2, 0, 2.5)
sair(4, 6, -11, -10, 0, 2.5)
# temple columns in the ambulatory corners
sbox(-9, -8, -9, -8, 0, 2.5, "moss", MIR4)
# chamber: four pillars and a low altar step
sbox(-4, -3, -4, -3, 0, 4.5, "moss", MIR4)
box(-1, 1, -1, 1, 0, 0.5, "sandstone")
# drop holes: tier 1 terrace -> ambulatory corner, tier 2 terrace -> chamber
sair(8, 10, -10, -8, 2.5, 3)
sair(4, 6, -6, -4, 4.5, 5)
# stairs: ground -> tier 1 (N/S), tier 1 -> tier 2 (E/W), tier 2 -> top (N/S)
for k in range(6):
    sbox(-2, 2, -17 + k, -16 + k, 0, 0.5 * (k + 1), "stone")
sbox(-3, -2, -17, -11, 0, 3.5, "sandstone", MIR4)       # stair cheek walls
for k in range(6):                                       # cheek walls step down with the stairs
    sbox(-3, -2, -17 + k, -16 + k, 0.5 * (k + 1) + 0.5, 3.5, None, MIR4)
for k in range(4):
    sbox(10 - k, 11 - k, -2, 2, 3, 3 + 0.5 * (k + 1), "stone")
for k in range(4):
    sbox(-2, 2, -7 + k, -6 + k, 5, 5 + 0.5 * (k + 1), "stone")
# altar top: sandstone altar, four pillars, a flat roof
box(-1, 1, -1, 1, 7, 7.5, "sandstone")
sbox(-3, -2, -3, -2, 7, 10, "moss", MIR4)
box(-3, 3, -3, 3, 10, 10.5, "sandstone")
box(-2, 2, -2, 2, 10, 10.5, None)                       # open oculus
box(-3, 3, -3, 3, 10.5, 11, "moss")
box(-2, 2, -2, 2, 10.5, 11, None)
# overgrowth on the temple (asymmetric decoration)
for (x0, x1, z0, z1, y0, y1) in [(-11, -9, 11, 12, 0, 2), (9, 11, -12, -11, 0, 1.5), (11, 12, 6, 9, 0, 2.5),
                                 (-12, -11, -9, -6, 0, 1.0), (-7, -5, 7, 8, 3, 4), (6, 7, 4, 7, 5, 6)]:
    box(x0, x1, z0, z1, y0, y1, "leaves")

# ================================================================== inner island cover
sbox(-15, -14, -15, -14, 0, 4, "moss", MIR4)             # corner pillars
sbox(-15, -14, -15, -12, 4, 4.5, "moss", ROT2)           # ...a fallen lintel on two of them
sbox(-14, -13, 13, 14, 0, 2.5, "moss", ROT2)
sbox(5, 10, -15, -14, 0, 2, "moss")                      # broken walls
sbox(7, 8, -15, -14, 2, 3, "moss")
sbox(14, 15, 3, 8, 0, 2.5, "moss")
sbox(14, 15, 3, 4, 2.5, 3.5, "moss")
sbox(-9, -7, -16, -14, 0, 2, "leaves")                   # bushes
sbox(15, 17, -10, -8, 0, 2, "leaves")
sbox(-17, -15, -3, -1, 0, 1.5, "leaves")

# ================================================================== cliffs (enclosure)
for z in range(SZ):
    for x in range(SX):
        cx, cz = x + OX + 0.5, z + OZ + 0.5
        m = max(abs(cx), abs(cz))
        if m < 33:
            continue
        corner = min(abs(cx), abs(cz)) > 22
        edge = 34 < m
        if not edge and (corner or min(abs(cx), abs(cz)) < 5 or rng.random() < 0.55):
            continue                                      # irregular inner face (1 m deep notches)
        top = 16 + rng.choice([0, 0, 0.5, 1, 1.5, 2])
        for y in range(cl(-1), cl(top)):
            yy = y * H + OY
            band_k = int(yy + (x * 7 + z * 3) % 3) // 3
            surf = "moss" if yy < 2.5 or (top - yy) < 1.5 else ("stone", "moss", "cobble", "moss")[band_k % 4]
            put(x, y, z, tile(surf))
        if rng.random() < 0.35:
            for y in range(cl(top), cl(top + rng.choice([0.5, 1.0, 1.5]))):
                put(x, y, z, tile("leaves"))
# vines hanging down the cliff faces
for _ in range(110):
    side = rng.randrange(4)
    t = rng.randrange(-30, 30)
    y1 = 16 - rng.choice([0, 0.5])
    y0 = y1 - rng.choice([3, 4, 5, 6, 8])
    if side == 0: box(t, t + 1, -34, -33, y0, y1, "leaves")
    elif side == 1: box(t, t + 1, 33, 34, y0, y1, "leaves")
    elif side == 2: box(-34, -33, t, t + 1, y0, y1, "leaves")
    else: box(33, 34, t, t + 1, y0, y1, "leaves")

# ================================================================== giant trees (corners)
DECK = 3.0

for mx, mz in MIR4:
    sx, sz = (-1 if mx else 1), (-1 if mz else 1)
    def B(x0, x1, z0, z1, y0, y1, s):
        a, b = _tx(x0, x1, mx)
        c, d = _tx(z0, z1, mz)
        box(a, b, c, d, y0, y1, s)
    # platform around the trunk, posts under its corners
    B(-34, -24, -34, -24, DECK - 0.5, DECK, "wood")
    for (px, pz) in [(-25, -25), (-25, -33), (-33, -25)]:
        B(px, px + 1, pz, pz + 1, 0, DECK - 0.5, "bark")
    # trunk + roots
    B(-31, -27, -31, -27, -1, 8.5, "bark")
    B(-29, -28, -27, -26, 0, 1.5, "bark")
    B(-27, -26, -30, -29, 0, 1.0, "bark")
    B(-32, -31, -28, -27, 0, 2.0, "bark")
    # canopy: a 1 m thick disc of leaves with a smaller hump on top (both walkable)
    for z in range(-36, -20):
        for x in range(-36, -20):
            d = math.hypot(x + 0.5 + 29, z + 0.5 + 29)
            if d < 6.6:
                B(x, x + 1, z, z + 1, 8, 9, "leaves")
            if d < 4.2:
                B(x, x + 1, z, z + 1, 9, 9.5, "leaves")
    B(-27, -24, -27, -24, 8, 9.5, None)                  # opening for the jump pad
    # plank steps spiralling up around the trunk to the canopy (0.5 m per step)
    ring = [(-27, -27 - k) for k in range(6)] + [(-28 - k, -32) for k in range(5)] + [(-32, -31), (-32, -30)]
    for k, (rx, rz) in enumerate(ring):
        top = DECK + 0.5 * (k + 1)
        B(rx, rx + 1, rz, rz + 1, top - 0.5, top, "wood")
        B(rx, rx + 1, rz, rz + 1, top, top + 2.0, None)
        if k in (2, 5, 8, 11):                           # guide the nav baker up the narrow steps
            waypoint(sx * (rx + 0.5), top, sz * (rz + 0.5))
    # ramp from the ground up to the platform (inner side)
    rx0, rx1 = _tx(-24, -18, mx)
    rz0, rz1 = _tx(-26, -24, mz)
    ramp(rx0, rx1, rz0, rz1, 0, DECK, "e" if mx else "w", "wood", fill_below_to=None, clear=2.5)
    B(-18, -17, -27, -26, 0, 1.5, "bark")                # rope posts at the ramp foot
    # jump pad up through the canopy opening
    pad(sx * -25.5, DECK, sz * -25.5, sx * -1.6, 19.5, sz * -1.6)
    waypoint(sx * -28.5, 9.5, sz * -28.5)

# ================================================================== ruined towers (middle of each side)
def tower(x0, x1, z0, z1, doors):
    box(x0, x1, z0, z1, 0, DECK, "cobble")
    box(x0 + 1, x1 - 1, z0 + 1, z1 - 1, 0, DECK - 0.5, None)
    box(x0, x1, z0, z1, DECK - 0.5, DECK, "moss")
    box(x0, x1, z0, z0 + 1, DECK, DECK + 1, "moss")       # crumbling parapet
    box(x0, x1, z1 - 1, z1, DECK, DECK + 1, "moss")
    box(x0, x0 + 1, z0, z1, DECK, DECK + 1, "moss")
    box(x1 - 1, x1, z0, z1, DECK, DECK + 1, "moss")
    for d in doors:
        air(*d)

# N / S towers: x -3..3, z -32..-26; doors E, W, S, parapet gaps for the bridges
for mz in (False, True):
    s = -1 if mz else 1
    def Z(a, b): return _tx(a, b, mz)
    za, zb = Z(-32, -26)
    tower(-3, 3, za, zb, [])
    a, b = Z(-30, -28)
    air(-3, -2, a, b, 0, 2.5); air(2, 3, a, b, 0, 2.5)
    air(-3, -2, a, b, DECK, DECK + 1); air(2, 3, a, b, DECK, DECK + 1)
    a, b = Z(-27, -26)
    air(-1, 1, a, b, 0, 2.5)
# E / W towers: x 26..32, z -3..3
for mx in (False, True):
    xa, xb = _tx(26, 32, mx)
    tower(xa, xb, -3, 3, [])
    a, b = _tx(26, 27, mx)
    air(a, b, -1, 1, 0, 2.5)                              # door toward the temple
    air(a, b, -1, 1, DECK, DECK + 1)                       # parapet gap for the high bridge
    for zz in ((-3, -2), (2, 3)):
        a, b = _tx(28, 30, mx)
        air(a, b, zz[0], zz[1], 0, 2.5)
        air(a, b, zz[0], zz[1], DECK, DECK + 1)
# tower stairs (outside, against the back), rotational pairs: N tower rising west, E tower rising north
for k in range(6):
    sbox(2 - k, 3 - k, -34, -32, 0, 0.5 * (k + 1), "cobble")
    sbox(32, 34, 2 - k, 3 - k, 0, 0.5 * (k + 1), "cobble")
sair(-3, -2, -32, -31, DECK, DECK + 1)                   # parapet gap at the stair top
sair(31, 32, -3, -2, DECK, DECK + 1)

# ================================================================== rope-plank bridges (elevated ring)
def plank_x(x0, x1, zc, sag=True):
    """Bridge along x from x0 to x1 (x0 < x1), 2 wide centered on zc, deck top at DECK, middle third
    0.5 lower; rope posts every few meters."""
    L = x1 - x0
    for x in range(x0, x1):
        t = (x - x0) / L
        top = DECK - (0.5 if sag and 1 / 3 <= t < 2 / 3 else 0)
        box(x, x + 1, zc - 1, zc + 1, top - 0.5, top, "wood")
    for x in range(x0 + 1, x1 - 1, 5):
        t = (x - x0) / L
        top = DECK - (0.5 if sag and 1 / 3 <= t < 2 / 3 else 0)
        box(x, x + 1, zc - 2, zc - 1, top - 0.5, top + 1.0, "bark")
        box(x, x + 1, zc + 1, zc + 2, top - 0.5, top + 1.0, "bark")

def plank_z(z0, z1, xc, sag=True):
    L = z1 - z0
    for z in range(z0, z1):
        t = (z - z0) / L
        top = DECK - (0.5 if sag and 1 / 3 <= t < 2 / 3 else 0)
        box(xc - 1, xc + 1, z, z + 1, top - 0.5, top, "wood")
    for z in range(z0 + 1, z1 - 1, 5):
        t = (z - z0) / L
        top = DECK - (0.5 if sag and 1 / 3 <= t < 2 / 3 else 0)
        box(xc - 2, xc - 1, z, z + 1, top - 0.5, top + 1.0, "bark")
        box(xc + 1, xc + 2, z, z + 1, top - 0.5, top + 1.0, "bark")

for s in (-1, 1):
    plank_x(-24, -3, s * 29); plank_x(3, 24, s * 29)
    plank_z(-24, -3, s * 29); plank_z(3, 24, s * 29)
# high bridges E/W: tower -> temple tier 1 terrace (flat, over the moat and the low plank bridge)
sair(-26, -11, -1, 1, DECK, DECK + 2.5)                  # keep the space above the deck free
sbox(-26, -11, -1, 1, DECK - 0.5, DECK, "wood")
for xp in (-24, -19, -14):
    sbox(xp, xp + 1, -2, -1, DECK - 0.5, DECK + 1.0, "bark", MIR4)


# ================================================================== outer jungle cover
sbox(-10, -6, -26, -25, 0, 3, "moss")                    # ruined walls near the towers
air(-9, -8, -26, -25, 1, 3)
sbox(-26, -25, 6, 10, 0, 3, "moss")
air(-26, -25, 7, 8, 1, 3)
sbox(14, 17, -26, -24, 0, 2, "leaves")                   # bushes
sbox(-26, -24, -17, -14, 0, 2, "leaves")
sbox(-32, -30, -17, -15, 0, 2.5, "leaves")
sbox(13, 15, -33, -31, 0, 2, "leaves")
sbox(-20, -17, -33, -32, 0, 1, "bark")                   # fallen log
sbox(-33, -32, 17, 20, 0, 1, "bark")
sbox(19, 21, -29, -27, 0, 1.5, "moss")                   # boulders under the bridges
# a few asymmetric decorations: stumps, small bushes
for (x, z, h, s) in [(-12, -30, 1.0, "bark"), (11, 30, 1.5, "leaves"), (30, -9, 1.0, "leaves"),
                     (-29, 11, 1.5, "bark"), (8, -33, 1.0, "moss"), (-24, 31, 1.0, "leaves"),
                     (24, -20, 1.0, "bark"), (-6, 32, 2.0, "leaves")]:
    box(x, x + 1, z, z + 1, 0, h, s)

# ================================================================== spawns, pickups
for (x, z) in [(-14, -32), (-32, 14), (16, -31), (-31, -18), (-17, -7), (7, -17)]:
    spawn(x, z, face(x, z))
    spawn(-x, -z, face(-x, -z))

pickup(0, 7.5, 0, "weapon:rocket")                       # altar top
spickup(29, 9.5, -29, "weapon:rocket")                   # NE / SW canopies
spickup(0, 0, -29, "weapon:saw")                         # N / S tower rooms
spickup(-21, MOAT_Y, -12, "grenade")                     # in the moat
spickup(-9, 3, -9, "grenade")                            # tier 1 terrace corners
spickup(-29, 0, 0, "health")                             # E / W tower rooms
spickup(-31, 0, -8, "health")
pickup(0, 0.5, 0, "health")                              # chamber altar
spickup(-32, DECK, -26, "ammo")                          # NW / SE tree platforms
spickup(29, DECK, 0, "ammo")                             # E / W tower tops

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
