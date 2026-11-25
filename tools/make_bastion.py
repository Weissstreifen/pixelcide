#!/usr/bin/env python3
"""Bastion: a castle on a floating island. A square curtain wall (6 m, walkable, battlements) with a hollow
round tower in each corner (jump pads inside take you floor by floor to the roof), gatehouses north and south
over a dry moat, a small chapel in the middle (a pad inside takes you onto its roof), oaks and fields outside.
Point symmetric: team 1 north, team 2 south.   python3 tools/make_bastion.py
"""
import math
import mapgen
from mapgen import Level, Model

lv = Level("bastion", "Bastion", sym="rot180")
lv.island(lambda t: 45.0 + 1.6 * math.sin(2 * t + 0.4) + 1.0 * math.sin(4 * t + 1.1) + 0.6 * math.sin(6 * t + 2.0))

W = 28.0          # the curtain wall's outer edge (half size)
T = 3.0           # wall thickness
WALL_H = 6.0
TOWER_R = 6.0
TOWER_H = 12.0
TC = W - 2.0      # tower centers at (+-TC, +-TC)

# ---------------------------------------------------------------- the dry moat around the walls
def cheb(x, z): return max(abs(x), abs(z))
for key in list(lv.H):
    x, z = lv.cx(key[0]), lv.cz(key[1])
    d = cheb(x, z)
    if W < d < W + 6 and math.hypot(abs(x) - TC, abs(z) - TC) > TOWER_R + 0.5:
        lv.H[key] = -min(2.0, 0.5 * math.floor(min(d - W, W + 6 - d)))
lv.box_sym(-2, 2, -0.5, 0, -(W + 6), -W, "wood")   # bridges over the moat to the gates

# ---------------------------------------------------------------- curtain walls + battlements
for s in (1, -1):
    lv.box(-W, W, 0, WALL_H, s * W - (T if s > 0 else -T), s * W, "stone")   # north / south walls
    lv.box(s * W - (T if s > 0 else -T), s * W, 0, WALL_H, -W, W, "stone")   # west / east walls
for k in range(int(-W), int(W), 2):   # merlons on the outer edge
    for s in (1, -1):
        lv.box(k, k + 1, WALL_H, WALL_H + 1, s * W - (1 if s > 0 else -1), s * W, "stone")
        lv.box(s * W - (1 if s > 0 else -1), s * W, WALL_H, WALL_H + 1, k, k + 1, "stone")

# gatehouses north and south: thicker brick blocks with a gate passage
for s in (1, -1):
    z0, z1 = s * (W - T - 2), s * (W + 1)
    lv.box(-5, 5, 0, WALL_H + 2, z0, z1, "brick")
    lv.hole(-2, 2, 0, 4, z0, z1)              # the passage
    for k in range(-5, 5, 2):
        lv.box(k, k + 1, WALL_H + 2, WALL_H + 3, z1 - (1 if s > 0 else -1), z1, "brick")
    # stairs from the wall walk up onto the gatehouse roof (2 m: 4 steps), east / west of it
    for side in (1, -1):
        x = side * 6.5
        lv.stairs(x + side * 2.0, s * (W - 1.5), WALL_H, "brick", "w" if side > 0 else "e", 4, width=1)

# corner towers: round, hollow, three floors (0, 6, 12), doors to the courtyard and both wall walks
for sx in (1, -1):
    for sz in (1, -1):
        cx, cz = sx * TC, sz * TC
        for key in [(i, k) for i in range(lv.SX) for k in range(lv.SZ)]:
            x, z = lv.cx(key[0]), lv.cz(key[1])
            r = math.hypot(x - cx, z - cz)
            if r < TOWER_R:
                fx, fz = math.floor(x), math.floor(z)
                if r >= TOWER_R - 1:
                    lv.box(fx, fx + 1, 0, TOWER_H, fz, fz + 1, "stone")
                    if (key[0] + key[1]) % 2 == 0:
                        lv.box(fx, fx + 1, TOWER_H, TOWER_H + 1, fz, fz + 1, "stone")   # battlements
                else:
                    lv.hole(fx, fx + 1, 0, WALL_H - 0.5, fz, fz + 1)                   # hollow inside
                    lv.hole(fx, fx + 1, WALL_H, TOWER_H - 0.5, fz, fz + 1)
                    lv.box(fx, fx + 1, WALL_H - 0.5, WALL_H, fz, fz + 1, "wood")      # middle floor
                    lv.box(fx, fx + 1, TOWER_H - 0.5, TOWER_H, fz, fz + 1, "wood")    # roof floor
        # door to the courtyard (toward the middle), doors to the two wall walks
        dx, dz = -sx, -sz
        lv.hole(cx + dx * 4.0 - 1, cx + dx * 4.0 + 1, 0, 3, cz + dz * 4.0 - 1, cz + dz * 4.0 + 1)
        lv.hole(cx + dx * 4.5, cx + dx * 6.5, WALL_H, WALL_H + 2.5, cz - 1, cz + 1)
        lv.hole(cx - 1, cx + 1, WALL_H, WALL_H + 2.5, cz + dz * 4.5, cz + dz * 6.5)
        # jump pads: ground -> middle floor (through a hole above it) -> roof
        lv.hole(cx - 1, cx + 1, WALL_H - 0.5, WALL_H, cz - 1, cz + 1)
        hx, hz = cx + sx * 2.5, cz - sz * 1.5
        lv.hole(hx - 1, hx + 1, TOWER_H - 0.5, TOWER_H, hz - 1, hz + 1)
        lv.obj(f"pad {cx:g} 0 {cz:g} {-sx * 3:g} 18 {-sz * 1:g} 2 2")
        lv.obj(f"pad {hx:g} {WALL_H:g} {hz:g} {-sx * 3:g} 18 {sz * 2:g} 2 2")
        lv.stand.append((cx - 5, cx + 5, cz - 5, cz + 5))

# stairs from the courtyard up to the east and west wall walks (6 m: 12 steps, 2 wide, along the wall)
for s in (1, -1):
    x = s * (W - T - 0.5)   # the stairs run along the wall's inner face
    z0 = s * 6.0
    lv.stairs(x, z0, 0.0, "stone", "n" if s > 0 else "s", 12, width=2, side="w" if s > 0 else "e")

# ---------------------------------------------------------------- the chapel in the middle
CW, CD, CH = 7.0, 6.0, 6.0
lv.box(-CW, CW, 0, CH, -CD, CD, "brick")
lv.hole(-CW + 1, CW - 1, 0, CH - 0.5, -CD + 1, CD - 1)        # hollow inside
for s in (1, -1):
    lv.hole(-1.5, 1.5, 0, 3.5, s * CD - 1, s * CD + 0.01 if s > 0 else s * CD + 1)   # doors north / south
    lv.hole(s * CW - (1 if s > 0 else -1), s * CW, 2, 4, -3, -1)                     # windows
    lv.hole(s * CW - (1 if s > 0 else -1), s * CW, 2, 4, 1, 3)
lv.hole(-1, 1, CH - 0.5, CH, -1, 1)                            # the roof hatch over the pad
lv.box(-2, 2, CH, CH + 4, 3, 5, "brick")                       # a little bell tower on the roof
lv.box(-2, 2, CH + 4, CH + 4.5, 3, 5, "wood")
lv.hole(-1, 1, CH + 1, CH + 3.5, 3, 5)
for k in range(-7, 7, 2):                                      # roof battlements
    for s in (1, -1):
        lv.box(k, k + 1, CH, CH + 0.5, s * CD - (1 if s > 0 else -1), s * CD, "brick")
lv.obj("pad 0 0 0 0 18 -2.5 2 2")
lv.stand.append((-CW, CW, -CD, CD))

# ---------------------------------------------------------------- outside: fields, oaks, a farm corner
for (hx, hz, hr, ht) in [(-36, 6, 6, 1.5), (-34, -8, 5, 1.0)]:
    for (px, pz, _) in lv.twins(hx, hz):
        lv.hill(px, pz, hr, ht)
lv.flat(-37.0, 20.0, half=2.6)   # the farm huts

oak = mapgen.oak()
for (x, z, yaw) in [(-38, 14, 20), (-40, -14, 140), (-20, 38, 80), (14, 40, 200), (36, 18, 300),
                    (-12, -41, 60), (40, -2, 10), (-26, -36, 250)]:
    lv.model(oak, float(x), float(z), yaw)
for (x, z, yaw) in [(-34, 24, 30), (18, -38, 75), (-41, 2, 160)]:
    lv.model("boulder.bbmodel", float(x), float(z), yaw)
lv.model("crates.bbmodel", -6.0, 20.0, 15)
lv.model("crates.bbmodel", 18.0, -8.0, 70)
lv.model("hut.bbmodel", -37.0, 20.0, 60)      # a farm hut outside each gate side
lv.model(mapgen.bush(), -14.0, 14.0, 20)
lv.model("bush.bbmodel", 12.0, 18.0, 70)
lv.model("bush.bbmodel", -18.0, -2.0, 0)

# ---------------------------------------------------------------- items, spawns
lv.pickup(3.5, 0, "weapon:rocket", y=CH, pair=False)            # on the chapel roof
lv.pickup(TC, -TC, "weapon:crossbow", y=TOWER_H)                 # two tower roofs
lv.pickup(-TC, -TC, "grenade", y=TOWER_H)                        # the other two
lv.pickup(0.0, -(W - 1.5), "weapon:saw")                         # in the gate passages
lv.pickup(-14.0, -14.0, "health")
lv.pickup(14.0, -16.0, "ammo")
lv.pickup(-37.0, 6.0, "health")                                  # on the hills outside
lv.pickup(-30.0, -26.0, "ammo")
lv.pickup(4.0, -(W + 3), "grenade", y=-2.0)                      # in the moat by the bridge
lv.pickup(TC - 2.0, -TC + 2.0, "health", y=WALL_H)              # tower middle floors
lv.spawns([(-16.0, -18.0), (10.0, -20.0), (-36.0, -20.0), (16.0, -38.0), (-14.0, -38.0), (-40.0, 8.0)])

lv.view("00_aerial", -46, 30, 46, -45, -32)
lv.view("01_aerial_low", 62, 12, -20, 108, -12)
lv.view("02_courtyard", -18, 0.05, 18, -135, 8)
lv.view("03_wall_walk", 26.5, 6.05, 12, 180, -2)
lv.view("04_tower_roof", 26, 12.05, -26, 135, -15)
lv.view("05_gate", 0, 0.05, -40, 180, 6)
lv.view("06_chapel_roof", 0, 6.05, -2, 0, -8)
lv.view("07_from_below", -55, -22, 55, -45, 22)

lv.build(underside=lambda x, z, r: 1.5 + 12.0 * (1.0 - r) ** 0.8 + math.sin(x * 0.5) * math.cos(z * 0.45))
lv.write()
