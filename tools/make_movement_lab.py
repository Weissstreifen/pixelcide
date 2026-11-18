#!/usr/bin/env python3
"""Generates levels/movement_lab.level: a test map for movement (docs/level_format.md, version 2).

Areas: central plaza; NW parkour course (steps, gaps over a pit, stepping stones, wall-jump shaft,
duck windows, crawl gaps, climbing tower); NE town (houses with floors, stairs, windows, roofs, a plank
bridge); SW speed (bunny hop strip with markers, slide corridor, jump pad chain, grenade jump wall);
SE underground (tunnel loop under holes and ramps, crawl tunnel) with the lighthouse.

Grid: 1 m cells, 0.5 m layers. The ground is solid from y -4 to 0 so tunnels can run under it.
"""
import math, sys

OX, OY, OZ = -48.0, -4.0, -48.0
SX, SY, SZ = 96, 44, 96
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

def ramp(x0, x1, z0, z1, y_low, rise, direction, surface, fill_below_to=None):
    """A ramp rising `rise` meters (one layer per cell) toward `direction` (n e s w), starting at
    the low edge of the given strip. The strip is [x0,x1) x [z0,z1); the ramp runs along it.
    Cells above the ramp are cleared; below it filled down to `fill_below_to`."""
    n = int(round(rise / H))
    shape = "ramp_" + direction
    ch = tile(surface, shape)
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

def obj(line): objects.append(line)
def sign(x, y, z, text, yaw=0): obj('sign %g %g %g %g "%s"' % (x, y, z, yaw, text))
def spawn(x, z, yaw, y=0): obj("spawn %g %g %g %g" % (x, y, z, yaw))
def pickup(x, y, z, kind): obj("pickup %g %g %g %s" % (x, y, z, kind))
def pad(x, y, z, vx, vy, vz): obj("pad %g %g %g %g %g %g 2 2" % (x, y, z, vx, vy, vz))
def teleporter(x, y, z, name, target, yaw): obj("teleporter %g %g %g %s %s %g" % (x, y, z, name, target, yaw))

# =============================================================================== ground, walls, plaza
box(-48, 48, -48, 48, -4, -0.5, "dark")             # rock (tunnels are carved into it)
box(-48, 48, -48, 48, -0.5, 0, "grass")             # ground surface
for (x0, x1, z0, z1) in [(-48, 48, -48, -47), (-48, 48, 47, 48), (-48, -47, -48, 48), (47, 48, -48, 48)]:
    box(x0, x1, z0, z1, 0, 16, "brick")
box(-8, 8, -8, 8, -0.5, 0, "floor")                 # plaza
box(-2, 2, -2, 2, 0, 4, "metal")                    # plaza tower, top 4 m
ramp(-1, 1, -10, -2, 0, 4, "s", "metal", fill_below_to=0)   # ramp up its north side
sign(0, 5.2, 0, "Movement Lab", 0)
for (x, z, yaw) in [(-5, -5, 135), (5, -5, -135), (-5, 5, 45), (5, 5, -45)]:
    spawn(x, z, yaw)
pickup(0, 4, 0, "weapon:sniper")
pickup(6, 0, 0, "weapon:shotgun")
pickup(-6, 0, 0, "weapon:mg")
pickup(0, 0, -12, "weapon:rocket")
pickup(0, 0, 12, "weapon:crossbow")
pickup(-11, 0, 37, "weapon:rocket")                  # at the grenade jump wall
for x in (-3, 3):
    pickup(x, 0, 7, "grenade")
teleporter(0, 0, 6.5, "plaza", "tower_top", 180)   # arriving here you face south

# =============================================================================== NW: parkour course
# steps: 0.5 .. 3 m (0.5 walks, 1 jumps, 1.5 duck-jumps, 2 / 2.5 mantles, 3 = grenade / rocket jump)
for i, h in enumerate([0.5, 1.0, 1.5, 2.0, 2.5, 3.0]):
    x0 = -45 + i * 5
    box(x0, x0 + 3, -45, -41, 0, h, "wood")
    sign(x0 + 1.5, h + 1.4, -40.5, "%g m" % h, 0)
sign(-31, 4.5, -40, "steps", 0)

# rocket jump shaft: 2 m wide, 8 m tall, platform on top (rockets next to it)
box(-14, -13, -46, -39, 0, 8, "metal")
box(-11, -10, -46, -39, 0, 8, "metal")
box(-14, -10, -47, -46, 0, 8, "metal")
box(-14, -10, -46, -43, 7.5, 8, "metal")            # roof platform over the shaft end
sign(-12, 3, -38.5, "rocket jump", 0)
pickup(-12, 0, -37, "weapon:rocket")
pickup(-12, 8, -45, "health")

# the pit: falls into the tunnels (floor -3.5); a ramp leads back up at its east end
air(-46, -16, -34, -22, -3.5, 0)
# lane 1 (z -34..-30): ground islands at y 0 with growing gaps 2..7 m
x = -46
box(-46, -44, -34, -27, -3.5, 0, "wood")            # first island also leads to the stepping stones
for gap in [2, 3, 4, 5, 6, 7]:
    box(x, x + 2, -34, -30, -3.5, 0, "wood")
    sign(x + 2 + gap / 2, 1.8, -32, "%d m" % gap, 0)
    x += 2 + gap
box(x, -16, -34, -30, -3.5, 0, "wood")
# lane 2 (z -28..-26): stepping stones 1 x 1, 2 m apart, slowly rising
for k in range(10):
    xs = -45 + k * 2.5
    box(xs + 1, xs + 2, -28, -27, -3.5, 0 + (k // 3) * 0.5, "metal")
# ramp out of the pit (east end, rising east)
ramp(-23, -16, -25, -22, -3.5, 3.5, "e", "wood", fill_below_to=-3.5)
sign(-30, 2.5, -22.5, "gaps / stones (fall = tunnels)", 0)

# duck windows and crawl gaps: a wall at z -16 with openings
box(-46, -20, -17, -16, 0, 4, "brick")
air(-44, -41, -17, -16, 1.0, 2.5)                   # duck-jump window (1.5 m tall, 1 m up)
air(-38, -35, -17, -16, 0.5, 2.0)                   # step + duck window
air(-32, -29, -17, -16, 0, 1.5)                     # crawl gap (crouch / slide)
air(-26, -23, -17, -16, 1.5, 3.0)                   # high window: jump + duck
sign(-42.5, 3.4, -15.5, "duck jump", 0)
sign(-36.5, 3.4, -15.5, "step + duck", 0)
sign(-30.5, 3.4, -15.5, "crawl / slide", 0)
sign(-24.5, 3.4, -15.5, "jump + duck", 0)

# climbing tower: 1 m jumps around a pillar up to 8 m
box(-12, -10, -14, -12, 0, 8, "dark")
spiral = [(-14, -16), (-14, -14), (-14, -12), (-14, -10), (-12, -10), (-10, -10), (-8, -10), (-8, -12),
          (-8, -14), (-8, -16), (-10, -16), (-12, -16), (-14, -16), (-14, -14), (-14, -12), (-14, -10)]
for k, (sx, sz) in enumerate(spiral[:7]):
    top = 1.0 * (k + 1)                              # one jump (1 m) per step
    box(sx, sx + 2, sz, sz + 2, top - 0.5, top, "wood")
box(-13, -9, -15, -11, 8, 8.5, "metal")              # top platform (the 7 m step jumps onto it)
teleporter(-11, 8.5, -13, "tower_top", "plaza", -90)
sign(-11, 10.2, -13, "climb", 0)

# sideways-only places (the paper body is 0.88 m wide, 0.24 m thin): Blockbench models
obj("model slit_wall.bbmodel -46 0 -7 0 1")          # wall along x from -46 to -34 at z -7
for i, w in enumerate([0.3, 0.45, 0.6, 0.8]):
    sign(-44.5 + i * 3, 3.9, -6.5, "%g m" % w, 0)
sign(-40, 4.8, -6.5, "turn sideways", 0)
obj("model squeeze.bbmodel -32 0 -10 0 1")          # corridor from x -32 east, then south into a room
sign(-32.5, 3.8, -10, "squeeze", -90)
pickup(-26, 0.05, -4.25, "weapon:sniper")             # the reward in the little room

# =============================================================================== NE: town
def house(x0, x1, z0, z1, floors, fh, door_side, surf="brick", floor_surf="wood"):
    top = floors * fh
    box(x0, x1, z0, z1, 0, top, surf)
    air(x0 + 1, x1 - 1, z0 + 1, z1 - 1, 0, top)
    for f in range(1, floors):
        box(x0 + 1, x1 - 1, z0 + 1, z1 - 1, f * fh - 0.5, f * fh, floor_surf)
    box(x0, x1, z0, z1, top, top + 0.5, "dark")      # roof
    box(x0, x1, z0, z0 + 1, top + 0.5, top + 1.0, surf)   # parapet
    box(x0, x1, z1 - 1, z1, top + 0.5, top + 1.0, surf)
    box(x0, x0 + 1, z0, z1, top + 0.5, top + 1.0, surf)
    box(x1 - 1, x1, z0, z1, top + 0.5, top + 1.0, surf)
    mid_x = (x0 + x1) // 2
    if door_side == "s":
        air(mid_x - 1, mid_x + 1, z1 - 1, z1, 0, 2.5)
    else:
        air(x0, x0 + 1, (z0 + z1) // 2 - 1, (z0 + z1) // 2 + 1, 0, 2.5)
    # windows on every floor
    for f in range(floors):
        y = f * fh + 1.0
        air(x0 + 2, x0 + 4, z0, z0 + 1, y, y + 1.5)
        air(x1 - 4, x1 - 2, z0, z0 + 1, y, y + 1.5)
        air(x1 - 1, x1, z0 + 2, z0 + 4, y, y + 1.5)
    return top

# house 1: 2 floors, stairs inside along the west wall, roof hatch
t1 = house(10, 22, -42, -32, 2, 3.0, "s")
ramp(11, 12, -41, -35, 0, 3.0, "n", "wood", fill_below_to=0)   # stairs up to floor 2 (rising north)
air(11, 12, -41, -35, 2.5, 3.0)                                 # hole in floor 2 above the stairs
ramp(20, 21, -39, -33, 3.0, 3.0, "n", "wood", fill_below_to=3.0)  # stairs to the roof
air(20, 21, -39, -33, 5.5, 6.5)                                 # roof hatch
# house 2: tower, 3 floors, zigzag stairs
t2 = house(28, 36, -42, -34, 3, 3.0, "w")
ramp(29, 30, -41, -35, 0, 3.0, "n", "wood", fill_below_to=0)
air(29, 30, -41, -35, 2.5, 3.0)
ramp(34, 35, -41, -35, 3.0, 3.0, "s", "wood", fill_below_to=3.0)
air(34, 35, -41, -35, 5.5, 6.0)
ramp(29, 30, -41, -35, 6.0, 3.0, "n", "wood", fill_below_to=6.0)
air(29, 30, -41, -35, 8.5, 9.5)
# plank bridge from the roof of house 1 (6.5) to the tower's top floor window
box(22, 28, -38, -37, 6.0, 6.5, "wood")
air(28, 29, -38, -37, 6.5, 8.5)                    # opening in the tower wall for the bridge
air(21, 22, -38, -37, 6.5, 7.0)                    # gap in house 1's parapet
sign(25, 8.2, -37.5, "bridge", 0)
# house 3: one big hall with columns and big windows, roof via a jump pad
box(10, 26, -26, -16, 0, 4, "brick")
air(11, 25, -25, -17, 0, 4)
for cx in (14, 18, 22):
    box(cx, cx + 1, -22, -21, 0, 4, "metal")
for wx in (12, 16, 20):
    air(wx, wx + 3, -16, -15, 1.0, 2.5)            # duck-jump windows on the south side
air(17, 19, -26, -25, 0, 2.5)                      # door north
box(10, 26, -26, -16, 4, 4.5, "dark")
pad(8, 0, -21, 6, 16, 0)
sign(8, 2.5, -19, "pad to roof", 0)
# crates in the alleys
for (cx, cz, h) in [(24, -30, 1.0), (25, -30, 2.0), (38, -28, 1.0), (39, -28, 1.5), (39, -27, 2.0)]:
    box(cx, cx + 1, cz, cz + 1, 0, h, "wood")
spawn(16, -28, 180)
spawn(32, -26, 90)
pickup(16, 3.0, -37, "health")
pickup(32, 9.0, -38, "weapon:sniper")
pickup(18, 4.5, -21, "ammo")

# =============================================================================== SW: speed
# bunny hop strip with markers every 10 m
box(-46, -6, 8, 13, -0.5, 0, "metal")
for k in range(0, 5):
    x = -46 + k * 10
    box(x, x + 1, 8, 13, -0.5, 0, "hazard")
    sign(x + 0.5, 2.0, 13.5, "%d m" % (k * 10), 0)
spawn(-44, 10.5, -90)
sign(-26, 3.5, 7.5, "bunny hop strip", 180)
# slide corridor: 3 m tall, the last part only 1.5 m
box(-40, -10, 16, 17, 0, 3.5, "brick")
box(-40, -10, 20, 21, 0, 3.5, "brick")
box(-40, -10, 16, 21, 3.0, 3.5, "dark")
box(-16, -10, 17, 20, 1.5, 3.0, "dark")
sign(-40.5, 2.0, 18.5, "slide (crouch at speed)", -90)
# jump pad chain to a high platform, teleporter back
pad(-42, 0, 30, 8, 14, 0)
box(-37, -31, 27, 33, 0, 3, "metal")
pad(-34, 3, 30, 8, 16, 0)
box(-28, -21, 27, 33, 0, 7.5, "metal")
teleporter(-24.5, 7.5, 30, "pads_top", "plaza", 90)
sign(-42, 2.5, 32.5, "pads", 0)
# grenade jump wall: 4 m wall with a ledge, grenades in front
box(-16, -6, 40, 41, 0, 4.0, "brick")
box(-16, -6, 41, 44, 3.5, 4.0, "metal")
for gx in (-14, -11, -8):
    pickup(gx, 0, 37, "grenade")
sign(-11, 5.6, 39.5, "grenade jump", 180)
spawn(-20, 40, -90)

# =============================================================================== SE: underground + lighthouse
# tunnel loop 3 m wide at y -3.5 .. -0.5 (1 m of rock overhead is the -0.5..0 grass layer + more)
def tunnel(x0, x1, z0, z1):
    air(x0, x1, z0, z1, -3.5, -0.5)
tunnel(8, 44, 8, 11)
tunnel(8, 44, 41, 44)
tunnel(8, 11, 8, 44)
tunnel(41, 44, 8, 44)
tunnel(-16, 11, -28, -25)   # tunnel from the NW pit to the loop (under the plaza's west side)
tunnel(8, 11, -28, 8)
# crawl tunnel across the middle: only 1.5 m tall
air(11, 41, 25, 27, -3.5, -2.0)
sign(26, 1.5, 24, "crawl tunnel below", 0)
# ramps from the ground down into the loop
ramp(12, 19, 8, 11, -3.5, 3.5, "w", "metal", fill_below_to=-3.5)
ramp(33, 40, 41, 44, -3.5, 3.5, "e", "metal", fill_below_to=-3.5)
# holes in the ground above the tunnels
for (hx, hz, s) in [(24, 9, 2), (42, 20, 2), (9, 32, 2), (40, 41, 3), (20, 42, 2)]:
    air(hx, hx + s, hz, hz + s, -0.5, 0)
sign(25, 1.8, 12, "holes into the tunnels", 0)
spawn(14, 20, 180)
pickup(26, -3.5, 42.5, "health")
pickup(42.5, -3.5, 26, "weapon:mg")
# lighthouse in the middle of the loop
obj("model lighthouse.bbmodel 26 0 18 180 1")

# =============================================================================== write
pal_lines = ["tile %s %s %s" % (k, v[0], v[1]) for k, v in sorted(palette.items())]
out = ["paper_level 2", 'name "Movement Lab"', "bots 0", "cell 1 0.5", "origin %g %g %g" % (OX, OY, OZ),
       "size %d %d %d" % (SX, SY, SZ), ""] + pal_lines
for y in range(SY):
    start = y * SZ * SX
    layer = cells[start:start + SZ * SX]
    if layer.count(b".") == SZ * SX:
        continue
    out += ["", "layer %d" % y] + [layer[z * SX:(z + 1) * SX].decode() for z in range(SZ)]
out += [""] + objects
open(sys.argv[1] if len(sys.argv) > 1 else "levels/movement_lab.level", "w").write("\n".join(out) + "\n")
print("written, %d tiles, %d objects" % (len(palette), len(objects)))
