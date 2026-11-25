#!/usr/bin/env python3
"""Launch Site: a rocket on a raised concrete launch pad on a floating island. A flame trench runs through the
pad under the rocket (a tunnel); two lattice service towers stand on opposite corners, their decks ringing
the tower at three heights (jump pads deck to deck, a crossbow on top). Around it: hangars with open doors
and an upper floor, control bunkers with walkable roofs, fuel tank spheres, radar dishes, roads, pines.
Point symmetric: team 1 north, team 2 south.   python3 tools/make_launchpad.py
"""
import math
import mapgen
from mapgen import Level, Model, paint

lv = Level("launchpad", "Launch Site", sym="rot180")
lv.island(lambda t: 45.0 + 1.4 * math.sin(2 * t + 1.0) + 1.2 * math.sin(4 * t + 0.2) + 0.5 * math.sin(6 * t + 1.5))

PAD_H = 4.0         # the launch platform's height
PAD_HALF = 10.0
TOWER = (6.5, -6.5) # a service tower's middle (the other: its twin)
DECKS = [8.0, 16.0, 24.0]   # tower decks above the platform

# ============================================================================ models

def rocket():
    m = Model("rocket", {"body": paint("eeeeea", 0.03, seed=40), "band": paint("eeeeea", 0.03, "stripe", accent="e06a1a", seed=41),
                         "dark": paint("2a2a30", 0.04, seed=42), "metal": paint("9aa0a8", 0.04, "rivets", seed=43)})
    u = 16
    r = 1.8 * u
    # the mount: a ring on four legs over the flame trench
    for k in range(4):
        a = math.radians(45 + k * 90)
        x, z = math.cos(a) * 3.2 * u, math.sin(a) * 3.2 * u
        m.cube(f"leg_{k}", [x - 6, 0, z - 6], [x + 6, 1.2 * u, z + 6], "metal")
    m.cylinder("mount_ring", (0, 0), 1.0 * u, 1.6 * u, 3.6 * u, "metal")
    y = 1.6 * u
    # stages: body, a striped band, body, a dark interstage, body, the nose
    for name, h, tex, rr in [("stage1", 9, "body", r), ("band1", 2, "band", r), ("stage1b", 5, "body", r),
                             ("interstage", 1.5, "dark", r * 0.96), ("stage2", 6, "body", r * 0.9),
                             ("band2", 1.5, "band", r * 0.9), ("payload", 3, "body", r * 0.9)]:
        m.cylinder(name, (0, 0), y, y + h * u, rr, tex)
        y += h * u
    for k, (rr, h) in enumerate([(0.8, 1.2), (0.6, 1.0), (0.38, 0.9), (0.18, 0.8)]):
        m.cylinder(f"nose_{k}", (0, 0), y, y + h * u, r * rr, "body")
        y += h * u
    # four fins at the base
    for k in range(4):
        g = m.group(f"fin_{k}", [0, 0, 0], rot=[0, k * 90 + 45, 0])
        m.cube(f"fin_{k}", [r - 2, 1.6 * u, -2], [r + 1.6 * u, 6.6 * u, 2], "dark", parent=g)
    # engine bells under it
    m.cylinder("bell", (0, 0), 0.4 * u, 1.6 * u, 1.2 * u, "dark")
    return m.save()


def service_tower():
    """A lattice tower (3 x 3 m core, 30 m) with ring decks at 8 / 16 / 24 m; the ring above each jump pad
    has a gap (the pads sit in the north-east / south-west / north-east corners) and railings outside."""
    m = Model("service_tower", {"lattice": paint("b8332a", 0.04, "lattice", seed=44), "deck": paint("8a8a84", 0.05, "rivets", seed=45),
                                "rail": paint("e0b020", 0.04, seed=46), "steel": paint("b8332a", 0.04, seed=47)})
    u = 16
    m.cube("core", [-1.5 * u, 0, -1.5 * u], [1.5 * u, 30 * u, 1.5 * u], "lattice")
    m.cube("cap", [-1.8 * u, 30 * u, -1.8 * u], [1.8 * u, 30.4 * u, 1.8 * u], "steel")
    # each deck has a gap in the corner above the jump pad below it: deck 0 north-east (the pad on the
    # platform), deck 1 south-east, deck 2 south-west
    gaps = {0: "ne", 1: "se", 2: "sw"}
    for k, h in enumerate(DECKS):
        y = h * u
        gap = gaps[k]
        # north slab (z -3.5..-1.5), south slab (1.5..3.5), west / east slabs between them
        n0, n1 = -3.5, (1.5 if gap == "ne" else 3.5)
        s0, s1 = (-1.5 if gap == "sw" else -3.5), (1.5 if gap == "se" else 3.5)
        m.cube(f"deck_{k}_n", [n0 * u, y - 3, -3.5 * u], [n1 * u, y, -1.5 * u], "deck")
        m.cube(f"deck_{k}_s", [s0 * u, y - 3, 1.5 * u], [s1 * u, y, 3.5 * u], "deck")
        m.cube(f"deck_{k}_w", [-3.5 * u, y - 3, -1.5 * u], [-1.5 * u, y, 1.5 * u], "deck")
        m.cube(f"deck_{k}_e", [1.5 * u, y - 3, -1.5 * u], [3.5 * u, y, 1.5 * u], "deck")
        # railings on the outer edges (gaps left at the corners with pads)
        for side, a, b in (("n", (-3.5, -3.6), (3.5, -3.4)), ("s", (-3.5, 3.4), (3.5, 3.6)),
                           ("w", (-3.6, -3.5), (-3.4, 3.5)), ("e", (3.4, -3.5), (3.6, 3.5))):
            m.cube(f"rail_{k}_{side}", [a[0] * u, y + 15, a[1] * u], [b[0] * u, y + 17, b[1] * u], "rail")
        # an access arm toward the rocket (the rocket stands toward the south-west of the tower)
        g = m.group(f"arm_{k}", [0, y, 0], rot=[0, -45, 0])
        m.cube(f"arm_{k}", [-1.0 * u, y - 3, 3.5 * u], [1.0 * u, y, 6.3 * u], "deck", parent=g)
    return m.save()


def fuel_tank():
    m = Model("fuel_tank", {"tank": paint("e8e8e0", 0.03, "stripe", accent="2c5aa0", seed=48), "steel": paint("8a8f96", 0.04, seed=49)})
    u = 16
    for k in range(4):
        a = math.radians(45 + k * 90)
        x, z = math.cos(a) * 2.4 * u, math.sin(a) * 2.4 * u
        m.cube(f"leg_{k}", [x - 4, 0, z - 4], [x + 4, 3 * u, z + 4], "steel")
    m.sphere("tank", (0, 5.5 * u, 0), 3.2 * u, "tank", rings=5, sides=8)
    return m.save()


def radar():
    m = Model("radar", {"steel": paint("8a8f96", 0.04, "rivets", seed=50), "dish": paint("e8e8e0", 0.03, seed=51)})
    u = 16
    m.cube("base", [-1.5 * u, 0, -1.5 * u], [1.5 * u, 1 * u, 1.5 * u], "steel")
    m.cylinder("mast", (0, 0), 1 * u, 5 * u, 0.4 * u, "steel")
    g = m.group("dish", [0, 5 * u, 0], rot=[35, 0, 0])
    for k in range(4):
        gg = m.group(f"ring_{k}", [0, 5 * u, 0], rot=[0, 0, 0], parent=g)
        rr = (3.2 - k * 0.7) * u
        m.cube(f"dish_{k}", [-rr, 5 * u + k * 6, -rr], [rr, 5 * u + k * 6 + 4, rr], "dish", parent=gg)
    m.cube("feed", [-2, 5 * u, -2], [2, 8 * u, 2], "steel", parent=g)
    return m.save()


def fence():
    """A 7 m chain-link fence section along x: see-through mesh, posts, a top rail and a strand of wire."""
    m = Model("fence", {"mesh": paint("9aa0a8", 0.05, "lattice", seed=52), "post": paint("8a8f96", 0.04, seed=53)})
    u = 16
    half = 3.5 * u
    m.cube("mesh", [-half, 0, -1], [half, 2.2 * u, 1], "mesh")
    for x in (-half, 0, half):
        m.cube(f"post_{x}", [x - 1.5, 0, -1.5], [x + 1.5, 2.6 * u, 1.5], "post")
    m.cube("rail", [-half, 2.2 * u, -1], [half, 2.2 * u + 2, 1], "post")
    m.cube("wire", [-half, 2.55 * u, -0.5], [half, 2.55 * u + 1, 0.5], "post")
    return m.save()


ROCKET = rocket()
FENCE = fence()
FENCE_R = 18.5   # the fence ring around the launch pad (openings at the stairs and the trench ends)
TOWER_M = service_tower()
TANK = fuel_tank()
RADAR = radar()
mapgen.pine()

# ============================================================================ terrain + buildings

# roads: concrete strips from the hangars to the pad and a ring road
lv.rect(-2.5, 2.5, -44, 44, mat="stone", noramp=True)
lv.area(lambda x, z: 27 < max(abs(x), abs(z)) < 31 and max(abs(x), abs(z)) < 31, mat="stone")
# low rises at the island's edges (cover), basins by the tanks
for (hx, hz, hr, ht) in [(-34, -12, 6, 1.5), (-14, -36, 5, 1.0), (-38, 14, 5, 1.0)]:
    for (px, pz, _) in lv.twins(hx, hz):
        lv.hill(px, pz, hr, ht)

# the launch platform with the flame trench through it (along x), stairs up from north and south
lv.box(-PAD_HALF, PAD_HALF, 0, PAD_H, -PAD_HALF, PAD_HALF, "stone")
lv.hole(-PAD_HALF, PAD_HALF, 0, PAD_H - 0.5, -2, 2)                  # the trench (a tunnel under the rocket)
lv.hole(-2.5, 2.5, PAD_H - 0.5, PAD_H, -2, 2)                         # the opening right under the rocket
for s in (1, -1):
    lv.stairs(1.0 if s > 0 else -2.0, s * -(PAD_HALF + 7.5), 0.0, "stone", "s" if s > 0 else "n", 8, width=4,
              side="w" if s > 0 else "e")
lv.stand.append((-PAD_HALF, PAD_HALF, -PAD_HALF, PAD_HALF))
# blast walls along the trench's ends (cover in the open)
lv.box_sym(PAD_HALF + 3, PAD_HALF + 4, 0, 2, -4, 4, "brick")

# hangars north and south: brick shells with a big door toward the pad and an upper floor at 5 m
for (hx, hz, s) in [(0.0, -38.0, 1), (0.0, 38.0, -1)]:
    x0, x1, z0, z1 = hx - 8, hx + 8, hz - 5, hz + 5
    lv.box(x0, x1, 0, 10, z0, z1, "brick")
    lv.hole(x0 + 1, x1 - 1, 0, 9.5, z0 + 1, z1 - 1)
    door_z = z1 if s > 0 else z0
    lv.hole(hx - 4, hx + 4, 0, 6, door_z - 1, door_z + 1)            # the big door toward the pad
    lv.hole(x0 - 0.01, x0 + 1, 1, 3, hz - 1, hz + 1)                  # side doors
    lv.hole(x1 - 1, x1 + 0.01, 1, 3, hz - 1, hz + 1)
    # the upper floor (2.5 m) at the back, stairs up to it from the door side
    back0, back1 = (z0 + 1, z0 + 4) if s > 0 else (z1 - 4, z1 - 1)
    lv.box(x0 + 1, x1 - 1, 2.0, 2.5, back0, back1, "wood")
    lv.stairs(hx + 5.5, (z1 - 1.5) if s > 0 else (z0 + 1.5), 0.0, "wood", "n" if s > 0 else "s", 5, width=2, side="e" if s > 0 else "w")
    lv.stand.append((x0, x1, z0, z1))

# control bunkers: low concrete blocks with slit windows; stairs onto the roof
for (bx, bz) in [(-26.0, -20.0)]:
    for (px, pz, _) in lv.twins(bx, bz):
        lv.box(px - 5, px + 5, 0, 3, pz - 3, pz + 3, "stone")
        lv.hole(px - 4, px + 4, 0, 2.5, pz - 2, pz + 2)
        lv.hole(px - 1, px + 1, 0, 2.2, pz - 3.01, pz + 3.01)        # doors on both long sides
        lv.hole(px - 4, px - 2, 1.5, 2, pz - 3.01, pz + 3.01)        # slit windows
        lv.hole(px + 2, px + 4, 1.5, 2, pz - 3.01, pz + 3.01)
        lv.stand.append((px - 5, px + 5, pz - 3, pz + 3))
for s in (1, -1):   # from the outer side up onto the bunker roof
    lv.stairs(s * -36.5, s * -18.5, 0.0, "stone", "e" if s > 0 else "w", 6, width=2, side="n" if s > 0 else "s")

# ============================================================================ objects
lv.model(ROCKET, 0.0, 0.0, 0, y=PAD_H, pair=False, check=False)
lv.model(TOWER_M, TOWER[0], TOWER[1], 0, y=PAD_H)
lv.model(TANK, 24.0, -14.0, 0)
lv.model(TANK, 30.0, -6.0, 30)
lv.model(RADAR, -36.0, 2.0, 120)
lv.model("container_stack.bbmodel", -23.0, -6.0, 90)
lv.model("container_stack.bbmodel", 12.0, -24.0, 20)
lv.model("crates.bbmodel", -10.0, -22.5, 40)
# the fence around the launch pad: 7 m sections, 9 m openings north / south (stairs) and east / west (trench)
for c in (-15.0, -8.0, 8.0, 15.0):
    lv.model(FENCE, c, -FENCE_R, 0, y=0.0)       # north side (its twins: south)
    lv.model(FENCE, FENCE_R, c, 90, y=0.0)       # east side (its twins: west)
lv.model("crates.bbmodel", 20.0, -32.0, 160)
for (x, z, yaw) in [(-40, -6, 20), (-30, -32, 70), (33, -22, 160), (-12, -40, 250), (-38, 18, 300), (16, -38, 10)]:
    lv.model("pine.bbmodel", float(x), float(z), yaw)
lv.model("boulder.bbmodel", -28.0, 8.0, 60)

# jump pads: onto the platform from the trench ends; tower decks (ne corner of the platform ring -> deck 1 ...)
tx, tz = TOWER
lv.pad(tx + 2.5, tz - 2.5, (0, 20, 3.0), y=PAD_H)                    # platform (ne corner) -> deck 0's east side
lv.pad(tx + 2.5, tz + 2.5, (-3.0, 20, 0), y=PAD_H + DECKS[0])        # deck 0 (se corner) -> deck 1's south side
lv.pad(tx - 2.5, tz + 2.5, (0, 20, -3.0), y=PAD_H + DECKS[1])        # deck 1 (sw corner) -> deck 2's west side
lv.pad(PAD_HALF + 1.5, 0.0, (-5.0, 18, 0), y=0.0)                     # trench mouth -> platform top

# items
lv.pickup(0.0, 0.0, "weapon:rocket", y=0.0, pair=False)              # in the flame trench, under the rocket
lv.pickup(tx, tz - 2.5, "weapon:crossbow", y=PAD_H + DECKS[2])       # tower top decks
lv.pickup(0.0, -40.0, "weapon:saw", y=0.0)                           # in the hangars
lv.pickup(0.0, -41.0, "health", y=2.5)                               # hangar upper floors
lv.pickup(-26.0, -20.0, "health", y=0.0)                             # inside the bunkers
lv.pickup(-26.0, -20.0, "grenade", y=3.0)                            # bunker roofs
lv.pickup(26.0, -10.0, "ammo")
lv.pickup(-34.0, -12.0, "health")
lv.pickup(tx - 2.5, tz, "ammo", y=PAD_H + DECKS[0])
lv.pickup(-7.0, -6.5, "grenade", y=PAD_H)
lv.spawns([(-18.0, -37.0), (14.0, -34.0), (-36.0, -20.0), (30.0, -16.0), (-16.0, -24.0), (6.0, -20.0)])

lv.view("00_aerial", -46, 34, 46, -45, -30)
lv.view("01_low", 60, 10, -14, 104, -6)
lv.view("02_pad_stairs", 0, 0.05, -26, 180, 14)
lv.view("03_tower_top", 9, PAD_H + 24.05, -9, -135, -25)
lv.view("04_trench", -18, 0.05, 0, -90, 2)
lv.view("05_hangar", 4, 0.05, -40, 180, 4)
lv.view("06_bunker_roof", -26, 3.05, -20, -135, 0)
lv.view("07_from_below", -55, -22, 55, -45, 22)
lv.view("08_fence", -24, 1.7, -24, -135, -4)

lv.build(underside=lambda x, z, r: 1.5 + 12.0 * (1.0 - r) ** 0.8 + math.sin(x * 0.4) * math.cos(z * 0.5))
lv.write()
