#!/usr/bin/env python3
"""Generates levels/western.level: a wild west town in a canyon (docs/level_format.md, version 2).

Layout (180 degree rotational symmetry around the saloon, x east, z south):
- Main street runs north-south (x -15..15). The two-story saloon stands in the middle of it (x -8..8,
  z -7..7) with a balcony all around the upper floor, outside stairs (north and south), inside stairs, an
  open atrium over the bar room and a roof reached through a hatch.
- West row (north to south): general store, bank (2 floors, plank bridge to the saloon balcony), sheriff
  office with jail, stable with a gable roof. The east row is the same rotated: stable, sheriff, bank, store.
  Boardwalks with awnings (walkable at 3.5 m) in front of the rows; alley gaps between the buildings.
- Back alleys behind both rows with a water tower each (jump pad up, rocket on the platform); a railroad
  runs along the west canyon wall only (decoration).
- Church at the north end of the street, barn at the south end (same shape): pews / stalls, gable roof
  reached by a jump pad, bell / hay tower on the ridge.
- Corner lots: a corral (north-west / south-east), graves by the church, hay bales by the barn.
- Canyon walls (sandstone) enclose everything.

Grid: 1 m cells, 0.5 m layers, ground is one sand layer at y -0.5..0.
"""
import math, random, sys

OX, OY, OZ = -38.0, -0.5, -42.0
SX, SY, SZ = 76, 40, 84
H = 0.5
cells = bytearray(b"." * (SX * SY * SZ))
palette = {}
objects = []
rng = random.Random(7)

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

def ramp(x0, x1, z0, z1, y_low, rise, direction, surface, fill_below_to=None, clear=4):
    """A ramp rising `rise` meters (one layer per cell) toward `direction` (n e s w), starting at
    the low edge of the given strip. Cells above the ramp are cleared; below it filled down to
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
                for y in range(layer + 1, cl(y_low + rise) + clear):
                    put(x, y, z, ".")
                if fill_below_to is not None:
                    for y in range(cl(fill_below_to), layer):
                        put(x, y, z, solid)

def obj(line): objects.append(line)
def sign(x, y, z, text, yaw=0): obj('sign %g %g %g %g "%s"' % (x, y, z, yaw, text))
def spawn(x, y, z, yaw): obj("spawn %g %g %g %g" % (x, y, z, yaw))
def pickup(x, y, z, kind): obj("pickup %g %g %g %s" % (x, y, z, kind))
def pad(x, y, z, vx, vy, vz): obj("pad %g %g %g %g %g %g 2 2" % (x, y, z, vx, vy, vz))
def waypoint(x, y, z): obj("waypoint %g %g %g" % (x, y, z))

# ------------------------------------------------------------------ 180 degree rotation helpers
FLIP = {"n": "s", "s": "n", "e": "w", "w": "e"}
def rbox(x0, x1, z0, z1, y0, y1, surface, surface_b=None):
    """Box and its rotated twin (optionally with another surface: asymmetric decoration)."""
    box(x0, x1, z0, z1, y0, y1, surface)
    box(-x1, -x0, -z1, -z0, y0, y1, surface if surface_b is None else surface_b)

def rair(x0, x1, z0, z1, y0, y1):
    air(x0, x1, z0, z1, y0, y1)
    air(-x1, -x0, -z1, -z0, y0, y1)

def rramp(x0, x1, z0, z1, y_low, rise, d, surface, fill_below_to=None, surface_b=None, clear=4):
    ramp(x0, x1, z0, z1, y_low, rise, d, surface, fill_below_to, clear)
    ramp(-x1, -x0, -z1, -z0, y_low, rise, FLIP[d], surface if surface_b is None else surface_b,
         fill_below_to, clear)

def rspawn(x, y, z, yaw):
    spawn(x, y, z, yaw)
    spawn(-x, y, -z, yaw + 180 if yaw <= 0 else yaw - 180)

def rpickup(x, y, z, kind):
    pickup(x, y, z, kind)
    pickup(-x, y, -z, kind)

def rpad(x, y, z, vx, vy, vz):
    pad(x, y, z, vx, vy, vz)
    pad(-x, y, -z, -vx, vy, -vz)

def rwaypoint(x, y, z):
    waypoint(x, y, z)
    waypoint(-x, y, -z)

# =================================================================== ground and canyon walls
box(-38, 38, -42, 42, -0.5, 0, "sand")
# wagon ruts down the street
for rx in (-12, -4, 3, 11):
    box(rx, rx + 1, -30, 30, -0.5, 0, "mud")
# canyon walls: 2 m thick, 16..19 m tall (out of reach even with a rocket jump from the bell tower)
def canyon(x0, x1, z0, z1, along_x, inward):
    box(x0, x1, z0, z1, 0, 16, "sandstone")
    n = (x1 - x0) if along_x else (z1 - z0)
    i = 0
    while i < n:
        w = rng.randint(2, 5)
        top = 16 + rng.choice([0, 0.5, 1, 1.5, 2, 3])
        if along_x:
            box(x0 + i, min(x0 + i + w, x1), z0, z1, 16, top, "sandstone")
        else:
            box(x0, x1, z0 + i, min(z0 + i + w, z1), 16, top, "sandstone")
        i += w
canyon(-38, -36, -42, 42, False, 1)
canyon(36, 38, -42, 42, False, -1)
canyon(-38, 38, -42, -40, True, 1)
canyon(-38, 38, 40, 42, True, -1)
# outcrops (rotationally placed so they stay fair)
for (x0, x1, z0, z1, h) in [(-36, -35, -38, -35, 4), (-36, -34, -40, -38, 6), (-30, -27, -40, -39, 5),
                            (-36, -35, 33, 37, 3.5), (-19, -16, -40, -39, 3)]:
    rbox(x0, x1, z0, z1, 0, h, "sandstone")

# =================================================================== helpers for buildings
def shell(x0, x1, z0, z1, h, wall, roof, floor="wood"):
    """Hollow building, walls 1 m thick, roof slab on top (top surface at h), wooden floor."""
    box(x0, x1, z0, z1, 0, h, wall)
    air(x0 + 1, x1 - 1, z0 + 1, z1 - 1, 0, h - 0.5)
    box(x0, x1, z0, z1, h - 0.5, h, roof)
    box(x0 + 1, x1 - 1, z0 + 1, z1 - 1, -0.5, 0, floor)

def rshell(x0, x1, z0, z1, h, wall, roof, floor="wood", wall_b=None, roof_b=None):
    shell(x0, x1, z0, z1, h, wall, roof, floor)
    shell(-x1, -x0, -z1, -z0, h, wall_b or wall, roof_b or roof, floor)

# =================================================================== the saloon (centre)
# defined for the north half (z -7..0); the rotation builds the south half
SAL_H = 7.0
rbox(-8, 8, -7, -6, 0, SAL_H, "wood")                 # north facade
rbox(-8, -7, -6, 0, 0, SAL_H, "wood")                 # west wall (north half)
rbox(7, 8, -6, 0, 0, SAL_H, "wood")                   # east wall (north half)
rbox(-7, 7, -6, 0, -0.5, 0, "wood")                   # bar room floor
rbox(-7, 7, -6, 0, 3, 3.5, "wood")                    # upper floor
rair(-3, 3, -2, 0, 3, 3.5)                            # atrium over the bar room
rbox(-8, 8, -7, 0, SAL_H - 0.5, SAL_H, "shingle")     # roof
rbox(-8, 8, -7, -6, SAL_H, SAL_H + 0.5, "wood")       # roof parapet
rbox(-8, -7, -6, 0, SAL_H, SAL_H + 0.5, "wood")
rbox(7, 8, -6, 0, SAL_H, SAL_H + 0.5, "wood")
rbox(-5, 5, -7, -6, SAL_H + 0.5, SAL_H + 3.5, "wood") # false front with the name (too tall to mantle)
rbox(-3, 3, -7, -6, SAL_H + 3.5, SAL_H + 4, "wood")
# openings
rair(-1, 2, -7, -6, 0, 2.5)                           # swinging doors (north)
rair(-8, -7, -3, -1, 0, 2.5)                          # side doors
rair(7, 8, -3, -1, 0, 2.5)
rair(-6, -4, -7, -6, 1, 3)                            # bar room windows
rair(4, 6, -7, -6, 1, 3)
rair(-6, -4, -7, -6, 3.5, 6)                          # upper floor: doors onto the balcony
rair(4, 6, -7, -6, 3.5, 6)
rair(-8, -7, -6, -4, 3.5, 6)
rair(7, 8, -6, -4, 3.5, 6)
rair(-8, -7, -2, 0, 3.5, 6)                           # (rotation adds 0..2: a 4 m wide opening)
rair(7, 8, -2, 0, 3.5, 6)
# inside stairs: ground -> upper floor (west, rising west from the door), upper floor -> roof (east, rising west)
rramp(-7, 0, -6, -4, 0, 3.5, "w", "wood", fill_below_to=0)
rramp(1, 7, -6, -4, 3.5, 3.0, "w", "wood", fill_below_to=3.5, clear=8)
rbox(0, 1, -6, -4, 6.0, 6.5, "wood")                  # landing under the roof hatch edge
air(0, 1, -6, -4, 6.5, 7); air(-1, 0, 4, 6, 6.5, 7)
# balcony around the upper floor (top 3.5) on posts
rbox(-10, 10, -9, -7, 3, 3.5, "wood")
rbox(-10, -8, -7, 0, 3, 3.5, "wood")
rbox(8, 10, -7, 0, 3, 3.5, "wood")
for (px, pz) in [(-10, -9), (-5, -9), (4, -9), (9, -9), (-10, -4), (9, -4)]:
    rbox(px, px + 1, pz, pz + 1, 0, 3, "bark")
for (px0, px1) in [(-10, -7), (-4, -2), (4, 7)]:   # balcony railing (low, jumpable)
    rbox(px0, px1, -9, -8, 3.5, 4, "wood")
# outside stairs up to the balcony (north side, rising west)
rramp(2, 9, -11, -9, 0, 3.5, "w", "wood", fill_below_to=0)
rbox(1, 2, -11, -9, 0, 3.5, "wood")
# bar room: bar counter, tables, piano (asymmetric decoration)
box(3, 7, -4, -3, 0, 1, "wood")                      # bar counter
box(3, 7, -6, -5, 0, 2, "dark")                      # shelf of bottles behind the bar
box(-6, -4, 2, 3, 0, 1.5, "dark")                    # piano
for (tx, tz) in [(-5, -1), (2, 3), (-2, -3)]:
    box(tx, tx + 1, tz, tz + 1, 0, 1, "wood")
sign(0, 9.8, -7.6, "SALOON", 0)
sign(0, 9.8, 7.6, "SALOON", 180)

# =================================================================== west row (rotation = east row)
# boardwalk and awnings
rbox(-17, -15, -30, 30, 0, 0.5, "wood")
for (z0, z1) in [(-30, -19), (-15, -4), (0, 12), (16, 30)]:
    rbox(-17, -14, z0, z1, 3, 3.5, "shingle")
    rbox(-15, -14, z0, z0 + 1, 0, 3, "bark")
    rbox(-15, -14, z1 - 1, z1, 0, 3, "bark")

# --- general store (z -30..-19): one floor, roof 4 m, false front
rshell(-27, -17, -30, -19, 4, "western_planks", "wood")
rbox(-18, -17, -28, -21, 4, 7.5, "western_planks")     # false front (too tall to mantle)
rair(-18, -17, -26, -24, 0.5, 3)                       # front door (from the boardwalk)
rair(-18, -17, -22, -20, 1.5, 3)                       # shop window
rair(-27, -26, -26, -24, 0, 2.5)                       # back door
for sz in (-28, -23):                                  # shelves
    rbox(-24, -20, sz, sz + 1, 0, 2.5, "dark")
rbox(-26, -25, -21, -20, 0, 1, "wood")                 # crates
sign(-17.4, 6.2, -24.5, "GENERAL STORE", -90)
sign(17.4, 6.2, 24.5, "GENERAL STORE", 90)
# alley gap z -19..-15: stairs from the back alley up to the store roof
rramp(-27, -19, -19, -17, 0, 4, "e", "wood", fill_below_to=0)
rbox(-19, -18, -19, -17, 0, 4, "wood")

# --- bank (z -15..-4): two floors, adobe, bridge to the saloon balcony
rshell(-27, -17, -15, -4, 7, "adobe", "shingle", wall_b="brick")
rbox(-26, -18, -14, -5, 3, 3.5, "wood")                # upper floor
rramp(-26, -19, -14, -12, 0, 3.5, "e", "wood", fill_below_to=0)
rair(-18, -17, -11, -9, 0.5, 3)                        # front door
rair(-27, -26, -11, -9, 0, 2.5)                        # back door
rair(-18, -17, -14, -12, 1.5, 3)                       # front window
rair(-18, -17, -7, -5, 3.5, 6)                         # upper door to the bridge
rair(-27, -26, -9, -7, 4.5, 6.5)                       # upper window to the alley (jump out)
rair(-23, -21, -15, -14, 4, 6)                         # upper window north (over the store roof)
rbox(-26, -24, -9, -5, 0, 2.5, "metal")                # the vault
rbox(-27, -17, -15, -4, 7, 7.5, "adobe", "brick")      # parapet ring
rair(-26, -18, -14, -5, 7, 7.5)
rbox(-17, -10, -7, -5, 3, 3.5, "wood")                 # plank bridge
sign(-17.4, 8.6, -9.5, "BANK", -90)
sign(17.4, 8.6, 9.5, "BANK", 90)

# --- cross gap z -4..0: water trough
rbox(-24, -22, -3, -2, 0, 1, "wood")

# --- sheriff office (z 0..12): brick, jail
rshell(-27, -17, 0, 12, 4, "brick", "wood", wall_b="adobe")
rair(-18, -17, 2, 4, 0.5, 3)                           # front door
rair(-18, -17, 7, 9, 1.5, 3)                           # window
rair(-27, -26, 2, 4, 0, 2.5)                           # back door
rair(-27, -26, 8, 10, 1.5, 3)                          # back window
for bz in range(6, 11, 2):                             # jail bars
    rbox(-23, -22, bz, bz + 1, 0, 3.5, "metal")
rbox(-26, -22, 5, 6, 0, 3.5, "brick", "adobe")         # jail wall
rbox(-20, -19, 5, 6, 0, 1, "wood")                     # desk
sign(-17.4, 4.8, 6, "SHERIFF", -90)
sign(17.4, 4.8, -6, "SHERIFF", 90)
# alley gap z 12..16: stairs from the back alley up to the sheriff roof, crates at the foot
rramp(-27, -19, 12, 14, 0, 4, "e", "wood", fill_below_to=0)
rbox(-19, -18, 12, 14, 0, 4, "wood")
rbox(-29, -28, 12, 13, 0, 1, "wood")

# --- stable (z 16..30): wood, open front, gable roof
rshell(-27, -17, 16, 30, 4.5, "wood", "wood")
rair(-18, -17, 20, 26, 0.5, 3.5)                       # wide front opening
rair(-27, -26, 22, 24, 0, 2.5)                         # back door
rramp(-27, -22, 16, 30, 4.5, 2.5, "e", "shingle", fill_below_to=4.5)
rramp(-22, -17, 16, 30, 4.5, 2.5, "w", "shingle", fill_below_to=4.5)
for sz in (19, 23, 27):                                # stall partitions
    rbox(-26, -23, sz, sz + 1, 0, 1.5, "wood")
rbox(-21, -19, 28, 29, 0, 1, "sand", "sand")           # hay bales
rbox(-26, -25, 17, 18, 0, 1, "sand")
sign(-17.4, 5.6, 23, "STABLE", -90)
sign(17.4, 5.6, -23, "STABLE", 90)

# =================================================================== back alleys
# railroad along the west canyon wall (decoration, flush with the ground)
for z in range(-40, 40):
    box(-35, -32, z, z + 1, -0.5, 0, "wood" if z % 2 == 0 else "sand")
    box(-35, -34, z, z + 1, -0.5, 0, "metal")
    box(-33, -32, z, z + 1, -0.5, 0, "metal")
box(32, 35, -40, 40, -0.5, 0, "mud")                   # the east side: a dry creek bed
# hand car on the rails, rock piles by the creek (asymmetric)
box(-35, -32, -16, -14, 0, 1, "metal"); box(-34, -33, -15, -14, 1, 2, "dark")
box(33, 35, 5, 7, 0, 1, "stone"); box(34, 35, 6, 7, 1, 1.5, "stone")
# water tower (west at z 18..26, rotation east)
for (lx, lz) in [(-34, 18), (-28, 18), (-34, 25), (-28, 25)]:
    rbox(lx, lx + 1, lz, lz + 1, 0, 5.5, "bark")
rbox(-35, -27, 18, 26, 5.5, 6, "wood")
rbox(-33, -29, 20, 24, 6, 9, "wood")
rbox(-32, -30, 21, 23, 9, 9.5, "shingle")
rbox(-35, -27, 18, 19, 6, 6.5, "wood"); rair(-32, -30, 18, 19, 6, 6.5)   # rim (gap at the pad side)
rbox(-35, -27, 25, 26, 6, 6.5, "wood")
rpad(-31, 0, 14, 0, 19, 5)
rpickup(-28.5, 6, 22, "weapon:rocket")
# crates and barrels in the alleys
for (x0, x1, z0, z1, h) in [(-33, -31, -27, -25, 1), (-32, -31, -26, -25, 2), (-30, -29, -10, -9, 1),
                            (-33, -32, 4, 6, 1.5), (-30, -28, -1, 1, 1), (-34, -33, 10, 11, 1)]:
    rbox(x0, x1, z0, z1, 0, h, "wood")
rbox(-29, -28, -14, -13, 0, 1, "bark"); rbox(-29, -28, -13, -12, 0, 1, "bark")
# outhouse
rbox(-35, -33, -6, -4, 0, 2.5, "western_planks")
rbox(-35, -33, -6, -4, 2.5, 3, "shingle")

# =================================================================== corner lots
# north-west: corral with a fence (1 m, jumpable) and gates
fence = [(-34, -20, -39, -38), (-34, -20, -32, -31), (-34, -33, -38, -32), (-21, -20, -38, -32)]
for (x0, x1, z0, z1) in fence:
    rbox(x0, x1, z0, z1, 0, 0.5, "wood")               # low rail (a step), posts every 3 m
    for px in range(x0, x1, 3):
        for pz in range(z0, z1, 3):
            rbox(px, px + 1, pz, pz + 1, 0.5, 1.5, "bark")
rair(-29, -26, -32, -31, 0, 1.5)                       # gates
rair(-21, -20, -36, -34, 0, 1.5)
rbox(-29, -27, -36, -35, 0, 1, "wood")                 # feed trough
# south-west lot (rotation: north-east, by the church): hay bales here, graves there
for (x0, x1, z0, z1, h) in [(-30, -28, 33, 35, 1), (-26, -24, 36, 38, 1), (-22, -20, 32, 34, 1.5),
                            (-31, -29, 37, 39, 1)]:
    rbox(x0, x1, z0, z1, 0, h, "sand", "cobble")
# cacti (asymmetric)
def cactus(x, z, h):
    box(x, x + 1, z, z + 1, 0, h, "leaves")
    box(x - 1, x, z, z + 1, h * 0.5, h * 0.5 + 0.5, "leaves"); box(x - 1, x, z, z + 1, h * 0.5 + 0.5, h * 0.5 + 1.5, "leaves")
cactus(-24, -36, 3); cactus(26, 31, 2.5); cactus(-12, 37, 3); cactus(30, -2, 2)

# =================================================================== church (north end) / barn (south end)
CH_H = 6.0
rshell(-7, 7, -40, -30, CH_H, "adobe", "adobe", wall_b="wood")
rair(-2, 2, -31, -30, 0, 3.5)                          # front door
for wz in (-37, -34):
    rair(-7, -6, wz, wz + 2, 1, 3)                     # side windows (jump through)
    rair(6, 7, wz, wz + 2, 1, 3)
# gable roof (ridge north-south at x 0, top 9.5)
rramp(-7, 0, -40, -30, CH_H, 3.5, "e", "shingle", fill_below_to=CH_H)
rramp(0, 7, -40, -30, CH_H, 3.5, "w", "shingle", fill_below_to=CH_H)
# tower at the back: solid base, open bell room on the ridge (floor 9.5)
rbox(-2, 2, -40, -36, 0, 9.5, "adobe", "wood")
for (px, pz) in [(-2, -40), (1, -40), (-2, -37), (1, -37)]:
    rbox(px, px + 1, pz, pz + 1, 9.5, 12, "adobe", "wood")
rbox(-2, 2, -40, -36, 12, 12.5, "shingle")
rbox(-1, 1, -39, -37, 12.5, 13.5, "shingle")
rbox(-1, 0, -39, -38, 10.5, 11.5, "metal", "metal")   # the bell / the hoist
# inside: pews (church) / stalls (barn), altar
for pz in (-34, -32):
    rbox(-5, -2, pz, pz + 1, 0, 0.5, "wood")
    rbox(2, 5, pz, pz + 1, 0, 0.5, "wood")
rbox(-3, 3, -35, -34, 0, 1, "wood", "sand")
# jump pads onto the roof (west of the church / east of the barn)
rpad(-9.5, 0, -35, 5, 20, 0)
rpickup(0, 0, -33, "weapon:saw")
rpickup(0.5, 9.5, -37.5, "ammo")
sign(0, 4.6, -29.6, "CHURCH", 180)
sign(0, 4.6, 29.6, "BARN", 0)

# =================================================================== street cover (rotated)
# covered wagon
rbox(-5, -1, -23, -21, 0, 1.5, "wood")
rbox(-5, -4, -24, -23, 0, 1, "dark"); rbox(-2, -1, -24, -23, 0, 1, "dark")
rbox(-5, -4, -21, -20, 0, 1, "dark"); rbox(-2, -1, -21, -20, 0, 1, "dark")
rbox(-5, -1, -23, -21, 1.5, 3, "adobe", "adobe")
rbox(-1, 1, -22, -21, 0, 0.5, "wood")                 # tongue
# well
rbox(7, 10, -21, -18, 0, 1, "cobble")
rair(8, 9, -20, -19, 0, 1); rbox(8, 9, -20, -19, -0.5, 0, "dark")
rbox(7, 8, -21, -20, 1, 2.5, "bark"); rbox(9, 10, -19, -18, 1, 2.5, "bark")
rbox(7, 10, -21, -18, 2.5, 3, "shingle")
# water troughs and barrels by the boardwalks
for (x0, x1, z0, z1, h, s) in [(-14, -13, -27, -25, 1, "wood"), (-14, -13, 7, 9, 1, "wood"),
                               (-14, -13, -1, 0, 1, "wood")]:
    rbox(x0, x1, z0, z1, 0, h, s)
# crates in front of the church
rbox(-12, -10, -29, -27, 0, 1, "wood"); rbox(-11, -10, -28, -27, 1, 2, "wood")
rbox(10, 11, -15, -14, 0, 1, "bark")

# =================================================================== spawns, pickups, waypoints
rspawn(-21, 0, -24.5, -90)          # general store
rspawn(-21, 0, 9.5, -90)            # sheriff office
rspawn(-22, 0, 21, -90)             # stable
rspawn(-31, 0, -8, 180)             # back alley
rspawn(-26, 0, -36, -90)            # corral
rspawn(-22, 3.5, -8, -90)           # bank upper floor
rpickup(-25, 0, -21, "health")      # general store
rpickup(-25, 0, 9, "health")        # jail
rpickup(-5.5, 3.5, -1, "health")    # saloon upper floor
rpickup(-21, 3.5, -10, "grenade")   # bank upper floor
rpickup(-31, 0, -2, "grenade")      # back alley
pickup(0, 0, 0, "weapon:saw")       # saloon bar room, under the atrium
pickup(0, 7, 2.5, "ammo")           # saloon roof
for (x, y, z) in [(-9, 3.5, -3), (-15.5, 3.5, -24), (-15.5, 3.5, 6), (-22, 4, -24), (-22, 4, 6),
                  (-31, 6, 19.5), (0, 7, -2), (-5, 3.5, -3), (-12, 3.5, -6)]:
    rwaypoint(x, y, z)

# =================================================================== write
pal_lines = ["tile %s %s %s" % (k, v[0], v[1]) for k, v in sorted(palette.items())]
out = ["paper_level 2", 'name "Western"', "cell 1 0.5", "origin %g %g %g" % (OX, OY, OZ),
       "size %d %d %d" % (SX, SY, SZ), ""] + pal_lines
for y in range(SY):
    start = y * SZ * SX
    layer = cells[start:start + SZ * SX]
    if layer.count(b".") == SZ * SX:
        continue
    out += ["", "layer %d" % y] + [layer[z * SX:(z + 1) * SX].decode() for z in range(SZ)]
out += [""] + objects
open(sys.argv[1] if len(sys.argv) > 1 else "levels/western.level", "w").write("\n".join(out) + "\n")
print("written, %d tiles, %d objects" % (len(palette), len(objects)))
