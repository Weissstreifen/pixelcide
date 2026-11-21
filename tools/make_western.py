#!/usr/bin/env python3
"""Generates levels/western.level: a compact wild west town in a canyon (docs/level_format.md, version 2).

36 x 40 m inside the canyon walls (40 x 44 with them). 180 degree rotational symmetry around the saloon.
- Saloon in the middle (12 x 12 m, two floors): doors on all sides, inside stairs, an atrium over the bar
  room, a balcony around the upper floor (3.5 m), outside stairs from the street to the balcony and from the
  balcony on up to the roof (7 m, rocket).
- West side (rotation: east side): bank (two floors, bridge to the balcony), stairs up to the sheriff office
  roof, the sheriff office, an awning (3.5 m) along both that links roof, bridge and balcony.
- The street ends (north / south) are small plazas against the canyon wall, with a wagon and a well; the
  corner lots hold a water tower (jump pad up, ammo on the platform).
All routes lead into the street around the saloon; there is no loop along the outer walls.
Grid: 1 m cells, 0.5 m layers, ground is one sand layer at y -0.5..0.
"""
import math, random, sys

OX, OY, OZ = -20.0, -0.5, -22.0
SX, SY, SZ = 40, 36, 44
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

# ------------------------------------------------------------------ buildings
def shell(x0, x1, z0, z1, h, wall, roof, floor="wood"):
    """Hollow building, walls 1 m thick, roof slab on top (top surface at h), wooden floor."""
    box(x0, x1, z0, z1, 0, h, wall)
    air(x0 + 1, x1 - 1, z0 + 1, z1 - 1, 0, h - 0.5)
    box(x0, x1, z0, z1, h - 0.5, h, roof)
    box(x0 + 1, x1 - 1, z0 + 1, z1 - 1, -0.5, 0, floor)

def rshell(x0, x1, z0, z1, h, wall, roof, floor="wood", wall_b=None, roof_b=None):
    shell(x0, x1, z0, z1, h, wall, roof, floor)
    shell(-x1, -x0, -z1, -z0, h, wall_b or wall, roof_b or roof, floor)

# =================================================================== ground and canyon walls
box(-20, 20, -22, 22, -0.5, 0, "sand")
for rx in (-3, 2):                                    # wagon ruts
    box(rx, rx + 1, -20, 20, -0.5, 0, "mud")
def canyon(x0, x1, z0, z1, along_x):
    """Canyon wall, 14..17 m tall (out of reach even with a rocket jump from the saloon roof)."""
    box(x0, x1, z0, z1, 0, 14, "sandstone")
    n = (x1 - x0) if along_x else (z1 - z0)
    i = 0
    while i < n:
        w = rng.randint(2, 5)
        top = 14 + rng.choice([0, 0.5, 1, 1.5, 2, 3])
        if along_x:
            box(x0 + i, min(x0 + i + w, x1), z0, z1, 14, top, "sandstone")
        else:
            box(x0, x1, z0 + i, min(z0 + i + w, z1), 14, top, "sandstone")
        i += w
canyon(-20, -18, -22, 22, False)
canyon(18, 20, -22, 22, False)
canyon(-20, 20, -22, -20, True)
canyon(-20, 20, 20, 22, True)
rbox(9, 12, -20, -19, 0, 2.5, "sandstone")           # rock at the foot of the wall

# =================================================================== the saloon (centre)
# defined for the north half (z -6..0); the rotation builds the south half
rbox(-6, 6, -6, -5, 0, 7, "wood")                    # north facade
rbox(-6, -5, -5, 0, 0, 7, "wood")                    # side walls (north half)
rbox(5, 6, -5, 0, 0, 7, "wood")
rbox(-5, 5, -5, 0, -0.5, 0, "wood")                  # bar room floor
rbox(-5, 5, -5, 0, 3, 3.5, "wood")                   # upper floor
rair(-2, 2, -2, 0, 3, 3.5)                           # atrium over the bar room
rbox(-6, 6, -6, 0, 6.5, 7, "shingle")                # roof
rbox(-4, 4, -6, -5, 7, 10.5, "wood")                 # false front with the name (too tall to mantle)
rbox(-2, 2, -6, -5, 10.5, 11, "wood")
rair(2, 4, -6, -5, 0, 2.5)                           # swinging doors
rair(-6, -5, -2, 0, 0, 2.5)                          # side doors (with the rotation: 4 m wide)
rair(5, 6, -2, 0, 0, 2.5)
rair(-4, -2, -6, -5, 1, 3)                           # window
rair(2, 4, -6, -5, 3.5, 6)                           # upper floor doors onto the balcony
rair(-6, -5, -3, -1, 3.5, 6)
rair(5, 6, -3, -1, 3.5, 6)
rramp(-5, 2, -5, -3, 0, 3.5, "w", "wood", fill_below_to=0)    # inside stairs (from the door, rising west)
# balcony (top 3.5) on posts
rbox(-8, 8, -8, -6, 3, 3.5, "wood")
rbox(-8, -6, -6, 0, 3, 3.5, "wood")
rbox(6, 8, -6, 0, 3, 3.5, "wood")
for (px, pz) in [(-8, -8), (7, -8), (-8, -3), (7, -3)]:
    rbox(px, px + 1, pz, pz + 1, 0, 3, "bark")
# outside stairs: street -> balcony (rising west), balcony -> roof (rising west on the balcony)
rramp(1, 8, -10, -8, 0, 3.5, "w", "wood", fill_below_to=0)
rramp(-6, 1, -8, -6, 3.5, 3.5, "w", "wood", fill_below_to=3.5)
box(-4, -2, 3, 4, 0, 1.5, "dark")                    # piano (asymmetric decoration)
box(3, 4, -2, -1, 0, 1, "wood")                      # table
sign(0, 9.5, -6.6, "SALOON", 0)
sign(0, 9.5, 6.6, "SALOON", 180)

# =================================================================== west side (rotation = east side)
# bank: two floors, stairs inside along the back wall, bridge to the saloon balcony
rshell(-18, -12, -20, -4, 7, "adobe", "shingle", wall_b="brick")
rbox(-17, -13, -19, -5, 3, 3.5, "wood")
rramp(-17, -15, -14, -7, 0, 3.5, "s", "wood", fill_below_to=0)
rair(-13, -12, -12, -10, 0, 2.5)                     # front door
rair(-13, -12, -17, -15, 1, 3)                       # window
rair(-13, -12, -17, -15, 4, 6)                       # upper window (jump out onto the awning)
rair(-13, -12, -7, -5, 3.5, 6)                       # upper door to the bridge
rbox(-12, -8, -7, -5, 3, 3.5, "wood")                # bridge
sign(-12.4, 8, -12, "BANK", -90)
sign(12.4, 8, 12, "BANK", 90)
# stairs between bank and sheriff office, up to its roof
rramp(-18, -12, -4, -2, 0, 3.0, "w", "wood", fill_below_to=0)
# sheriff office: one floor, roof 3.5
rshell(-18, -12, -2, 8, 3.5, "brick", "wood", wall_b="adobe")
rair(-13, -12, 1, 3, 0, 2.5)                         # door
rair(-13, -12, 5, 7, 0, 2.5)                         # second door
rbox(-17, -16, 5, 7, 0, 1, "wood")                   # desk
sign(-12.4, 4.5, 2, "SHERIFF", -90)
sign(12.4, 4.5, -2, "SHERIFF", 90)
# awning along both (top 3.5): links the sheriff roof, the bridge and (by a short jump) the balcony
rbox(-12, -10, -8, 8, 3, 3.5, "shingle")
rbox(-11, -10, 7, 8, 0, 3, "bark")
rbox(-11, -10, -8, -7, 0, 3, "bark")
# corner lot: water tower (platform 6 m) with a jump pad
for (lx, lz) in [(-17, 13), (-12, 13), (-17, 18), (-12, 18)]:
    rbox(lx, lx + 1, lz, lz + 1, 0, 5.5, "bark")
rbox(-17, -11, 13, 19, 5.5, 6, "wood")
rbox(-15, -13, 15, 17, 6, 8.5, "wood")
rbox(-15, -13, 15, 17, 8.5, 9, "shingle")
rpad(-14, 0, 10.5, 0, 19, 3.5)
box(-9, -8, 17, 18, 0, 2.5, "leaves"); box(-10, -9, 17, 18, 1, 2, "leaves")   # cactus (asymmetric)

# =================================================================== street ends
rbox(-3, 1, -16, -14, 0, 1.5, "wood")                # covered wagon
rbox(-3, 1, -16, -14, 1.5, 2.5, "adobe")
rbox(-3, -2, -17, -16, 0, 1, "dark"); rbox(0, 1, -17, -16, 0, 1, "dark")
rbox(-8, -6, -16, -14, 0, 1, "cobble")               # well
rbox(-8, -7, -16, -15, 1, 2.5, "bark"); rbox(-7, -6, -15, -14, 1, 2.5, "bark")
rbox(-8, -6, -16, -14, 2.5, 3, "shingle")
rbox(6, 7, -14, -13, 0, 1, "wood")                   # crate

# =================================================================== spawns, pickups, waypoints
rspawn(-15, 0, -17, -90)            # bank, ground floor
rspawn(-15, 0, 4, -90)              # sheriff office
rspawn(-10, 0, 16, -30)             # corner lot
rspawn(2, 0, -18, 180)              # north plaza
pickup(0, 7, 0, "weapon:rocket")    # saloon roof
pickup(0, 0, 0, "weapon:saw")       # bar room, under the atrium
rpickup(-14, 3.5, -11, "grenade")   # bank upper floor
rpickup(-15, 0, 1, "health")        # sheriff office
rpickup(-3.5, 3.5, 1, "health")     # saloon upper floor
rpickup(-12, 6, 16, "ammo")         # water tower
for (x, y, z) in [(-11, 3.5, 0), (-7, 3.5, -3), (-15, 3.5, 3), (0, 7, -3), (-14, 6, 14)]:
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
