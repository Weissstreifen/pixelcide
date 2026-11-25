#!/usr/bin/env python3
"""Treehouse: a forest on a floating island. A giant tree in the middle carries a treehouse: a big deck around
the trunk at 6 m (cabins on two corners, railings), a lookout deck at 12 m (jump pads up through hatches).
Long wooden stairs lead up from two sides; sagging rope bridges run from the deck to platforms in two tall
oaks. Around it: dense trees, bushes, fallen logs, two stream gullies, two campfire clearings.
Point symmetric: team 1 north, team 2 south.   python3 tools/make_treehouse.py
"""
import math
import mapgen
from mapgen import Level, Model, paint

lv = Level("treehouse", "Treehouse", sym="rot180")
lv.island(lambda t: 45.0 + 1.8 * math.sin(2 * t + 0.3) + 1.2 * math.sin(4 * t + 2.2) + 0.7 * math.sin(6 * t + 0.9))

DECK1, DECK2 = 6.0, 12.0
D1, D2 = 8.0, 4.5          # half sizes of the decks (around the 4 x 4 m trunk)
SAT = (24.0, -12.0)        # a satellite oak with a platform (its twin: the other one)
SAT_HALF = 3.0

# ============================================================================ models

def giant_tree():
    m = Model("giant_tree", {"bark": "bark", "leaves": "leaves", "wood": "wood"})
    u = 16
    m.cube("trunk", [-2 * u, 0, -2 * u], [2 * u, 17 * u, 2 * u], "bark")
    m.cube("trunk_top", [-1.6 * u, 17 * u, -1.6 * u], [1.6 * u, 22 * u, 1.6 * u], "bark")
    for k in range(4):   # root flares
        g = m.group(f"root_{k}", [0, 0, 0], rot=[0, k * 90 + 20, 0])
        m.cube(f"root_{k}", [1.5 * u, 0, -0.6 * u], [4.0 * u, 1.4 * u, 0.6 * u], "bark", rot=[0, 0, -18],
               origin=[1.5 * u, 1.4 * u, 0], parent=g)
    for k in range(5):   # big branches up into the canopy (above the lookout deck)
        g = m.group(f"branch_{k}", [0, 0, 0], rot=[0, k * 72 + 10, 0])
        m.cube(f"branch_{k}", [1.5 * u, 14.5 * u, -0.5 * u], [8.5 * u, 15.5 * u, 0.5 * u], "bark", rot=[0, 0, 22],
               origin=[1.5 * u, 15 * u, 0], parent=g)
    # the canopy: big leaf blocks from 16 m up
    for name, a, b in [("c1", (-12, 16, -11), (12, 21, 11)), ("c2", (-9, 21, -10), (10, 25, 9)),
                       ("c3", (-6, 25, -6), (6, 28, 6)), ("c4", (6, 17, -4), (14, 22, 6)),
                       ("c5", (-14, 18, -6), (-6, 23, 4)), ("c6", (-4, 17.5, 8), (6, 22, 14)),
                       ("c7", (-5, 18.5, -14), (5, 23, -8))]:
        m.cube(name, [a[0] * u, a[1] * u, a[2] * u], [b[0] * u, b[1] * u, b[2] * u], "leaves")
    return m.save()


def rope_bridge(length):
    """A sagging plank bridge along +x, `length` m, 1.6 m wide, deck at y 0 at both ends, rope rails."""
    m = Model("rope_bridge", {"wood": "wood", "rope": paint("c8a46a", 0.06, seed=60)})
    u = 16
    n = int(length / 0.8)
    for k in range(n):
        x0 = k * length / n
        x1 = (k + 1) * length / n - 0.08
        t = (k + 0.5) / n
        sag = -0.7 * math.sin(math.pi * t)
        m.cube(f"plank_{k}", [x0 * u, (sag * u) - 2, -0.8 * u], [x1 * u, sag * u, 0.8 * u], "wood")
    for s in (1, -1):   # rope rails (straight, 1 m up) and a few hangers
        m.cube(f"rope_{s}", [0, 1.0 * u, s * 0.8 * u - 0.5], [length * u, 1.0 * u + 1, s * 0.8 * u + 0.5], "rope")
        for k in range(1, 4):
            x = length * k / 4 * u
            sag = -0.7 * math.sin(math.pi * k / 4) * u
            m.cube(f"hanger_{s}_{k}", [x - 0.5, sag, s * 0.8 * u - 0.5], [x + 0.5, 1.0 * u, s * 0.8 * u + 0.5], "rope")
    return m.save()


def wood_stairs(rise, run):
    """A wooden stair along +x: from the ground at x 0 up `rise` m over `run` m, 2 m wide, with stringers."""
    m = Model("tree_stairs", {"wood": "wood", "bark": "bark"})
    u = 16
    ln = math.hypot(run, rise) * u
    ang = math.degrees(math.atan2(rise, run))
    g = m.group("slope", [0, 0, 0], rot=[0, 0, ang])
    m.cube("steps", [0, -3, -1 * u], [ln, 0, 1 * u], "wood", parent=g)
    for s in (1, -1):
        m.cube(f"stringer_{s}", [0, -6, s * 1 * u - 1.5], [ln, 14, s * 1 * u + 1.5], "bark", parent=g)
    for k in range(1, 4):   # posts down to the ground
        x = run * k / 4 * u
        y = rise * k / 4 * u
        for s in (1, -1):
            m.cube(f"post_{k}_{s}", [x - 1.5, 0, s * 1 * u - 1.5], [x + 1.5, y - 3, s * 1 * u + 1.5], "bark")
    return m.save()


GIANT = giant_tree()
TALL_OAK = mapgen.oak("tall_oak", height=2.4)   # leaves from 9.3 m: headroom over the 6 m platforms
OAK = mapgen.oak()
PINE = mapgen.pine()
BUSH = mapgen.bush()
LOG = mapgen.log()
STAIRS = wood_stairs(DECK1, 12.0)

# ============================================================================ terrain

# two shallow stream gullies (and their twins), winding chains of basins
for k in range(9):
    t = k / 8
    x = -40 + 26 * t
    z = -26 + 6 * math.sin(t * 5.0)
    for (px, pz, _) in lv.twins(x, z):
        lv.basin(px, pz, 4.0, 1.5)
# low hills
for (hx, hz, hr, ht) in [(-30, 6, 6, 1.5), (-8, -36, 5, 1.0), (-38, -12, 5, 1.0)]:
    for (px, pz, _) in lv.twins(hx, hz):
        lv.hill(px, pz, hr, ht)
# clearings around the giant tree, the stairs' feet and the campfires stay flat
lv.disc(0, 0, 12, h=0.0, noramp=True)
lv.flat(-21.0, 0.0, half=3)
lv.flat(-20.0, 24.0, half=4)

# ============================================================================ the treehouse (grid: wood decks)
lv.box(-D1, D1, DECK1 - 0.5, DECK1, -D1, D1, "wood")
lv.hole(-2, 2, DECK1 - 0.5, DECK1, -2, 2)                    # the trunk goes through
lv.box(-D2, D2, DECK2 - 0.5, DECK2, -D2, D2, "wood")
lv.hole(-2, 2, DECK2 - 0.5, DECK2, -2, 2)
for (hx, hz, _) in lv.twins(3.5, -3.5):                       # hatches over the jump pads
    lv.hole(hx - 1, hx + 1, DECK2 - 0.5, DECK2, hz - 1, hz + 1)
# railings (1 m) round both decks, open where the stairs and the bridges arrive
def rail(half, y, gaps):
    for k in range(int(-half), int(half)):
        for (a, b, z0, z1) in [(k, k + 1, -half, -half + 1), (k, k + 1, half - 1, half),
                               (-half, -half + 1, k, k + 1), (half - 1, half, k, k + 1)]:
            cx, cz = (a + b) / 2, (z0 + z1) / 2
            if any(math.hypot(cx - gx, cz - gz) < 2.0 for (gx, gz) in gaps):
                continue
            lv.box(a, b, y, y + 1.0, z0, z1, "wood")
gaps1 = [(-D1 + 0.5, 0.0), (D1 - 0.5, 0.0), (D1 - 0.5, -D1 + 0.5), (-D1 + 0.5, D1 - 0.5)]   # stairs west / east, bridges at two corners
rail(D1, DECK1, gaps1)
rail(D2, DECK2, [])
lv.stand.append((-D1, D1, -D1, D1))

# satellite platforms in the two tall oaks
for (px, pz, _) in lv.twins(*SAT):
    lv.box(px - SAT_HALF, px + SAT_HALF, DECK1 - 0.5, DECK1, pz - SAT_HALF, pz + SAT_HALF, "wood")
    lv.stand.append((px - SAT_HALF, px + SAT_HALF, pz - SAT_HALF, pz + SAT_HALF))

# campfires: a ring of stones in the clearings
for (cx, cz, _) in lv.twins(-20.0, 24.0):
    for a in range(8):
        x = cx + math.cos(a * math.pi / 4) * 1.6
        z = cz + math.sin(a * math.pi / 4) * 1.6
        lv.box(math.floor(x), math.floor(x) + 1, 0, 0.5, math.floor(z), math.floor(z) + 1, "stone")

# ============================================================================ objects
lv.model(GIANT, 0.0, 0.0, 0, pair=False)
lv.model(STAIRS, -D1 - 12.0, 0.0, 0, y=0.0, axis="x")         # west: up toward +x onto the deck (twin: east)
# the bridges: from the deck's corners to the satellite platforms
cx, cz = D1 - 0.5, -D1 + 0.5
tx, tz = SAT[0] - SAT_HALF + 0.3, SAT[1] + SAT_HALF - 0.3
length = math.hypot(tx - cx, tz - cz)
BRIDGE = rope_bridge(length)
yaw = math.degrees(math.atan2(-(tz - cz), tx - cx))   # the model runs along +x; yaw turns +x toward the target
lv.model(BRIDGE, cx, cz, yaw, y=DECK1, check=False)
lv.model(TALL_OAK, SAT[0], SAT[1], 30)
for (x, z) in [(-5.5, -5.5)]:
    lv.model("hut.bbmodel", x, z, 135, y=DECK1, check=False)   # cabins on two deck corners

for (x, z, yaw, f) in [(-14, -14, 20, OAK), (-28, -20, 140, PINE), (-36, -2, 80, PINE), (-10, -30, 200, OAK),
                       (-40, 16, 300, PINE), (-22, -36, 60, PINE), (-30, 30, 10, OAK), (-6, -42, 250, PINE),
                       (-16, 36, 120, PINE), (-38, -18, 35, OAK), (-24, 12, 80, PINE), (-4, -20, 170, PINE),
                       (14, -30, 300, PINE), (30, -30, 30, OAK)]:
    lv.model(f, float(x), float(z), yaw)
for (x, z, yaw) in [(-12, -8, 30), (-18, -26, 75), (-34, 10, 160), (-8, 14, 300), (-26, -8, 10), (-30, 22, 60),
                    (6, -16, 120)]:
    lv.model(BUSH, float(x), float(z), yaw)
for (x, z, yaw) in [(-22.5, 21.0, 0), (-17.0, 26.5, 90), (-34, -28, 40), (-12, 24, 120)]:
    lv.model(LOG, float(x), float(z), yaw)
for (x, z, yaw) in [(-38, 4, 30), (-14, -40, 160), (-22, 34, 80)]:
    lv.model("boulder.bbmodel", float(x), float(z), yaw)

# jump pads: deck -> lookout (through the hatches), and from the ground onto the satellite platforms
lv.pad(3.5, -3.5, (0, 18, 3.0), y=DECK1)
lv.pad(SAT[0] + 5.5, SAT[1], (-3.5, 18.5, 0), y=0.0)

# items
lv.pickup(-3.5, -1.0, "weapon:rocket", y=DECK2, pair=False)           # the lookout
lv.pickup(SAT[0], SAT[1] - 1.5, "weapon:crossbow", y=DECK1)           # the oak platforms
lv.pickup(-20.0, 21.5, "weapon:saw", y=0.0)                           # by the campfires
lv.pickup(-5.5, -5.5, "grenade", y=DECK1)                             # in the cabins
lv.pickup(-27.0, -22.0, "health")                                     # in the gullies
lv.pickup(-30.0, 6.0, "health")
lv.pickup(-8.0, -36.0, "ammo")
lv.pickup(4.0, -10.0, "ammo")
lv.pickup(-5.0, 7.0, "health", y=DECK1)
lv.spawns([(-30.0, -10.0), (-18.0, -18.0), (-6.0, -28.0), (-32.0, 22.0), (10.0, -38.0), (-40.0, -2.0)])

lv.view("00_aerial", -46, 34, 46, -45, -30)
lv.view("01_low", 60, 10, -14, 104, -6)
lv.view("02_deck", -6, DECK1 + 0.05, 6.5, 90, 2)
lv.view("03_lookout", 3, DECK2 + 0.05, 3, 45, -8)
lv.view("04_bridge", 7.5, DECK1 + 0.05, -7.5, -60, -4)
lv.view("05_forest", -32, 0.05, -14, -60, 4)
lv.view("06_campfire", -14, 0.05, 28, 110, -4)
lv.view("07_stairs_foot", -26, 0.05, 3, -100, 12)

lv.build(underside=lambda x, z, r: 1.5 + 12.0 * (1.0 - r) ** 0.8 + math.sin(x * 0.45) * math.cos(z * 0.5))
lv.write()
