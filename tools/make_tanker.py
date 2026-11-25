#!/usr/bin/env python3
"""Tanker: an oil tanker moored between two concrete jetties, out at sea. The ship's deck has a pipe rack, a
raised catwalk down the middle, hose cranes, a forecastle at the bow and the bridge superstructure at the stern
(stairs and jump pads up its tiers, a crossbow on the bridge roof). Gangways connect the jetties, which carry
container stacks, a loading arm and a control hut. Over the side is the sea: you sink.
Mirror symmetric (port / starboard): team 1 on the west jetty, team 2 on the east.   python3 tools/make_tanker.py
"""
import math
import mapgen
from mapgen import Level, Model, paint

lv = Level("tanker", "Tanker", sym="mirror")

DECK = 2.0          # ship deck height
BEAM = 9.0          # half the ship's width
BOW_Z, STERN_Z = -44.0, 42.0
JETTY_X0, JETTY_X1 = 18.0, 30.0
JETTY_Z = 42.0
SEA_Y = -6.0

# ============================================================================ models

def sea():
    m = Model("sea", {"water": paint("1f5fa8", 0.05, "waves", accent="3d86d4", seed=3)})
    for i in range(-4, 5):
        for k in range(-4, 5):
            x, z = i * 1024, k * 1024   # 64 m tiles: 576 m across, its edge lost in the haze
            m.cube(f"sea_{i}_{k}", [x - 512, -16, z - 512], [x + 512, 0, z + 512], "water", split=False)
    return m.save()


def hull():
    m = Model("tanker_hull", {
        "hull": paint("7a1e1e", 0.04, "plates", seed=4),
        "top": paint("1c1c22", 0.05, "rivets", seed=5),
        "deck": paint("3f6b3a", 0.04, "plates", seed=6),
        "rail": paint("d8d8d0", 0.03, seed=7),
    })
    u = 16
    top = DECK * u
    # main hull: stern to the start of the bow taper; the topside band dark, the rest red
    z0, z1 = -30 * u, STERN_Z * u
    m.cube("hull_main", [-BEAM * u, -10 * u, z0], [BEAM * u, top - 1.5 * u, z1], "hull")
    m.cube("topside", [-BEAM * u, top - 1.5 * u, z0], [BEAM * u, top - 0.1 * u, z1], "top")
    m.cube("deck", [-BEAM * u, top - 0.1 * u, z0], [BEAM * u, top, z1], "deck")
    # the bow: narrowing sections
    for k, (w, za, zb) in enumerate([(8.2, -33, -30), (7.0, -36, -33), (5.4, -39, -36), (3.4, -42, -39), (1.6, BOW_Z, -42)]):
        m.cube(f"bow_{k}", [-w * u, -10 * u, za * u], [w * u, top - 1.5 * u, zb * u], "hull")
        m.cube(f"bow_top_{k}", [-w * u, top - 1.5 * u, za * u], [w * u, top - 0.1 * u, zb * u], "top")
        m.cube(f"bow_deck_{k}", [-w * u, top - 0.1 * u, za * u], [w * u, top, zb * u], "deck")
    # bulwarks (1 m) along both sides, with gaps at the gangways (z -20, 0, 20)
    gaps = [(-21.5, -18.5), (-1.5, 1.5), (18.5, 21.5)]
    edges = [-30.0] + [v for g in gaps for v in g] + [STERN_Z - 0.5]
    for s in (1, -1):
        for a, b in zip(edges[0::2], edges[1::2]):
            m.cube(f"bulwark_{s}_{a}", [(s * BEAM - 0.2 * s) * u, top, a * u], [s * BEAM * u, top + 16, b * u], "rail")
    # forecastle: a raised deck at the bow (+2.5 m) with stairs down to the main deck on both sides
    fz0, fz1 = -42.0, -32.0
    m.cube("forecastle", [-7 * u, top, fz0 * u], [7 * u, top + 2.5 * u, fz1 * u], "top")
    m.cube("forecastle_deck", [-7 * u, top + 2.5 * u - 2, fz0 * u], [7 * u, top + 2.5 * u, fz1 * u], "deck")
    ln = math.hypot(6.2, 2.5) * u
    ang = math.degrees(math.atan2(2.5, 6.2))
    for s in (1, -1):
        # a slope from the forecastle edge (z -32, 2.5 m up) down toward the stern onto the main deck
        y = top + 2.5 * u
        m.cube(f"fc_stairs_{s}", [s * 4.5 * u - 24, y - 4, fz1 * u], [s * 4.5 * u + 24, y, fz1 * u + ln], "top",
               rot=[ang, 0, 0], origin=[s * 4.5 * u, y, fz1 * u])
    return m.save()


def deck_gear():
    """Pipe rack and catwalk down the middle, the manifold, hose cranes, tank hatches."""
    m = Model("tanker_deck", {
        "pipe": paint("b8b8b0", 0.04, seed=8),
        "steel": paint("e0a020", 0.04, "hazard", accent="303030", seed=9),
        "grate": paint("8a8a84", 0.05, "rivets", seed=10),
        "valve": paint("c03030", 0.04, seed=11),
    })
    u = 16
    top = DECK * u
    # pipe rack: three pipes at knee height on short posts (cover), z -28 .. 24
    for k, x in enumerate([-1.6, 0.0, 1.6]):
        m.cube(f"pipe_{k}", [x * u - 4, top + 8, -28 * u], [x * u + 4, top + 16, 24 * u], "pipe")
    for z in range(-28, 25, 4):
        m.cube(f"rack_post_{z}", [-2.2 * u, top, z * u - 2], [2.2 * u, top + 8, z * u + 2], "grate")
    # catwalk at 4.5 m above the deck, on posts, with stairs at both ends and in the middle
    cw = DECK + 4.5
    m.cube("catwalk", [-1.0 * u, cw * u - 3, -26 * u], [1.0 * u, cw * u, 24 * u], "grate")
    for z in range(-24, 23, 6):
        m.cube(f"cw_post_{z}", [-0.15 * u, top, z * u - 2], [0.15 * u, cw * u - 3, z * u + 2], "steel")
    # at the bow end it slopes down 2 m onto the forecastle (z -26 -> -32)
    ln = math.hypot(6.0, 2.0) * u
    ang = math.degrees(math.atan2(2.0, 6.0))
    m.cube("cw_stairs", [-0.9 * u, cw * u - 3, -26 * u - ln], [0.9 * u, cw * u, -26 * u], "grate",
           rot=[-ang, 0, 0], origin=[0, cw * u, -26 * u])
    # the manifold amidships: pipes across the ship with valves, crossing under the catwalk
    for k, z in enumerate([-3.0, 3.0]):
        m.cube(f"manifold_{k}", [-8 * u, top + 4, z * u - 5], [8 * u, top + 14, z * u + 5], "pipe")
        for s in (1, -1):
            m.cube(f"valve_{k}_{s}", [s * 7 * u - 6, top + 2, z * u - 8], [s * 7 * u + 6, top + 22, z * u + 8], "valve")
    # hose cranes (port and starboard) at z 8: a post and a jib out over the side
    for s in (1, -1):
        m.cube(f"crane_post_{s}", [s * 6 * u - 6, top, 8 * u - 6], [s * 6 * u + 6, top + 6.5 * u, 8 * u + 6], "steel")
        m.cube(f"crane_jib_{s}", [s * 6 * u - 4, top + 6 * u, 8 * u - 4], [s * 6 * u + s * 5 * u + 4 * s, top + 6.5 * u, 8 * u + 4], "steel")
    # tank hatches (low boxes: cover)
    for z in (-22, -14, 12, 18):
        for s in (1, -1):
            m.cube(f"hatch_{z}_{s}", [s * 5 * u - 12, top, z * u - 12], [s * 5 * u + 12, top + 12, z * u + 12], "grate")
    return m.save()


def superstructure():
    """The bridge block at the stern: tiers at 4, 8, 12 m above the deck, the bridge with wings on top,
    the funnel behind. Stairs from the deck up to the first tier roof on both sides; walkways around."""
    m = Model("tanker_bridge", {
        "white": paint("e8e8e0", 0.03, "window", accent="304060", seed=12),
        "plain": paint("e8e8e0", 0.03, seed=13),
        "funnel": paint("202024", 0.04, "stripe", accent="c03030", seed=14),
        "grate": paint("8a8a84", 0.05, "rivets", seed=10),
    })
    u = 16
    top = DECK * u
    tiers = [(8.0, 24.0, 40.0, 4.0), (7.0, 29.0, 40.0, 8.0), (6.0, 34.0, 40.0, 12.0)]   # half width, z0, z1, roof (above deck)
    y = top
    for k, (hw, z0, z1, roof) in enumerate(tiers):
        m.cube(f"tier_{k}", [-hw * u, y, z0 * u], [hw * u, top + roof * u - 3, z1 * u], "white")
        m.cube(f"tier_{k}_roof", [-hw * u, top + roof * u - 3, z0 * u], [hw * u, top + roof * u, z1 * u], "plain")
        y = top + roof * u
    # the bridge wings: the top tier's roof reaches out over both sides; a low wall along its front
    for s in (1, -1):
        m.cube(f"wing_{s}", [s * 6 * u, y - 3, 34 * u], [s * 11 * u, y, 36.5 * u], "grate")
    m.cube("bridge_front", [-6 * u, y, 34 * u], [6 * u, y + 0.8 * u, 34.5 * u], "plain")
    # the funnel at the back of the top roof
    m.cube("funnel", [-2.5 * u, y, 37 * u], [2.5 * u, y + 7 * u, 40 * u], "funnel")
    # stairs: deck -> first tier roof, along both sides (a slope ending at the tier's front, z 24)
    ln = math.hypot(9.0, 4.0) * u
    ang = math.degrees(math.atan2(4.0, 9.0))
    for s in (1, -1):
        y1 = top + 4 * u
        m.cube(f"stairs_0_{s}", [s * 6.5 * u - 16, y1 - 4, 24 * u - ln], [s * 6.5 * u + 16, y1, 24 * u], "grate",
               rot=[ang, 0, 0], origin=[s * 6.5 * u, y1, 24 * u])
    return m.save()


def container(name, color, seed):
    m = Model(name, {"box": paint(color, 0.05, "container", seed=seed), "end": paint(color, 0.05, "plates", seed=seed + 1)})
    u = 16
    m.cube("box", [-1.2 * u, 0, -3 * u], [1.2 * u, 2.6 * u, 3 * u], "box")
    m.cube("door", [-1.2 * u, 2, 3 * u - 1], [1.2 * u, 2.6 * u - 2, 3 * u + 1], "end")
    return m.save()


def container_stack():
    """Two containers below, one turned on top (about 5 m)."""
    m = Model("container_stack", {"blue": paint("2c5aa0", 0.05, "container", seed=21),
                                   "orange": paint("d0702a", 0.05, "container", seed=22),
                                   "grey": paint("8a8f96", 0.05, "container", seed=23)})
    u = 16
    m.cube("a", [-2.6 * u, 0, -3 * u], [-0.2 * u, 2.6 * u, 3 * u], "blue")
    m.cube("b", [0.2 * u, 0, -3 * u], [2.6 * u, 2.6 * u, 3 * u], "orange")
    m.cube("c", [-3 * u, 2.6 * u, -1.2 * u], [3 * u, 5.2 * u, 1.2 * u], "grey")
    return m.save()


def gangway():
    """A sloped walkway with rails, 9 m long along +x, rising 2 m (jetty -> ship), 2 m wide."""
    m = Model("gangway", {"grate": paint("8a8a84", 0.05, "rivets", seed=10), "rail": paint("e0a020", 0.04, seed=24)})
    u = 16
    ln = math.hypot(9.2, 2.0) * u
    ang = math.degrees(math.atan2(2.0, 9.2))
    g = m.group("slope", [0, 0, 0], rot=[0, 0, ang])
    m.cube("walk", [0, -3, -1 * u], [ln, 0, 1 * u], "grate", parent=g)
    for s in (1, -1):
        m.cube(f"rail_{s}", [0, 14, s * u - 1], [ln, 16, s * u + 1], "rail", parent=g)
        for k in range(4):
            x = ln * (k + 0.5) / 4
            m.cube(f"post_{s}_{k}", [x - 1, 0, s * u - 1], [x + 1, 14, s * u + 1], "rail", parent=g)
    return m.save()


def loading_arm():
    """A yellow loading arm on the jetty: a lattice tower with an arm reaching toward the ship."""
    m = Model("loading_arm", {"lattice": paint("e0b020", 0.04, "lattice", seed=25), "steel": paint("e0b020", 0.04, seed=26),
                              "pipe": paint("b8b8b0", 0.04, seed=8)})
    u = 16
    m.cube("tower", [-1 * u, 0, -1 * u], [1 * u, 9 * u, 1 * u], "lattice")
    m.cube("base", [-1.4 * u, 0, -1.4 * u], [1.4 * u, 0.6 * u, 1.4 * u], "steel")
    m.cube("arm", [-7 * u, 8.4 * u, -0.4 * u], [0.5 * u, 9 * u, 0.4 * u], "steel")
    m.cube("hose", [-7 * u, 4 * u, -0.3 * u], [-6.4 * u, 8.4 * u, 0.3 * u], "pipe")
    return m.save()


SEA = sea()
HULL = hull()
GEAR = deck_gear()
BRIDGE = superstructure()
STACK = container_stack()
CONT_RED = container("container_red", "a83232", 31)
CONT_GREEN = container("container_green", "3f7a3a", 33)
GANG = gangway()
ARM = loading_arm()

# ============================================================================ the level

# jetties: concrete decks at 0 on pillars down into the sea, mirror symmetric
lv.box_sym(JETTY_X0, JETTY_X1, -1.0, 0.0, -JETTY_Z, JETTY_Z, "stone")
for z in range(-40, 41, 10):
    for x in (JETTY_X0 + 1, JETTY_X1 - 3):
        lv.box_sym(x, x + 2, SEA_Y - 4, -1.0, z - 1, z + 1, "stone")
# a low kerb along the jetties' outer edges, a raised loading platform in the middle of each
lv.box_sym(JETTY_X1 - 0.5, JETTY_X1, 0.0, 0.5, -JETTY_Z, JETTY_Z, "stone")
lv.box_sym(24.0, 30.0, 0.0, 1.5, -6.0, 6.0, "brick")
for s in (1, -1):   # stairs up the platform's north side
    lv.stairs(s * 25.5, -8.5, 0.0, "brick", "s", 3, width=2, side="e" if s > 0 else "w")
for s in (1, -1):
    lv.stand.append((s * JETTY_X0 if s > 0 else -JETTY_X1, JETTY_X1 if s > 0 else -JETTY_X0, -JETTY_Z, JETTY_Z))
lv.stand.append((-BEAM, BEAM, -42, STERN_Z))

lv.model(SEA, 0.0, 0.0, 0, y=SEA_Y, ghost=True, pair=False, check=False)
lv.model(HULL, 0.0, 0.0, 0, y=0.0, pair=False, check=False)
lv.model(GEAR, 0.0, 0.0, 0, y=0.0, pair=False, check=False)
lv.model(BRIDGE, 0.0, 0.0, 0, y=0.0, pair=False, check=False)
for z in (-20.0, 0.0, 20.0):
    lv.model(GANG, -JETTY_X0, z, 0, y=0.0, check=False, axis="x")   # west jetty -> ship (its mirror: east)
lv.model(ARM, -27.0, 12.0, 180, y=0.0, axis="x")                     # arms reach toward the ship
lv.model(ARM, -27.0, -26.0, 180, y=0.0, axis="x")
for (x, z, yaw, f, y) in [(-26.0, -16.0, 0, STACK, 0.0), (-21.5, 30.0, 0, STACK, 0.0), (-27.5, 30.0, 90, CONT_RED, 0.0),
                          (-22.0, -34.0, 15, CONT_GREEN, 0.0), (-27.0, 2.0, 0, CONT_RED, 1.5)]:
    lv.model(f, x, z, yaw, y=y)
lv.model("crates.bbmodel", -21.0, 8.0, 30, y=0.0)
lv.model("crates.bbmodel", -20.5, -28.0, 110, y=0.0)
lv.model("hut.bbmodel", -26.5, 38.0, 0, y=0.0)

# jump pads up the superstructure tiers (both sides): tier 1 roof -> tier 2 roof -> top tier roof
lv.pad(-5.0, 26.5, (0, 16, 4.0), y=DECK + 4.0)
lv.pad(-5.0, 31.0, (0, 16, 4.0), y=DECK + 8.0)
# from the deck onto the catwalk
lv.pad(-4.0, -8.0, (3.6, 16, 0), y=DECK)
# from the jetty onto the ship's forecastle
lv.pad(-20.0, -38.0, (6, 15, 0), y=0.0)

# waypoints over the ship (its deck is a model)
for z in range(-28, 26, 6):
    for x in (-6.0, 6.0):
        lv.obj(f"waypoint {x:g} {DECK:g} {z:g}")
for z in (-20, -8, 4, 16):
    lv.obj(f"waypoint 0 {DECK + 4.5:g} {z:g}")

# items
lv.pickup(0.0, -2.0, "weapon:rocket", y=DECK + 4.5, pair=False)    # the middle of the catwalk
lv.pickup(0.0, 36.0, "weapon:crossbow", y=DECK + 12.0, pair=False) # on the bridge roof
lv.pickup(0.0, -37.0, "weapon:saw", y=DECK + 2.5, pair=False)      # on the forecastle
lv.pickup(-27.0, 0.0, "health", y=1.5)                              # the loading platforms
lv.pickup(-6.5, -10.0, "health", y=DECK)
lv.pickup(-24.0, 22.0, "ammo", y=0.0)
lv.pickup(-24.0, -24.0, "ammo", y=0.0)
lv.pickup(-5.0, 20.0, "grenade", y=DECK)
lv.pickup(-9.5, 35.0, "health", y=DECK + 12.0)                     # bridge wings
lv.spawns([(-24.0, -10.0, 0.0), (-21.0, 16.0, 0.0), (-26.0, 26.0, 0.0), (-22.0, -40.0, 0.0), (-6.5, -18.0, DECK), (-6.5, 14.0, DECK)])

lv.view("00_aerial", -48, 30, 52, -40, -30)
lv.view("01_side", 60, 8, 0, 90, -6)
lv.view("02_deck_bow", 4, DECK + 0.05, 20, 0, 0)
lv.view("03_catwalk", 0, DECK + 4.55, -20, 180, -6)
lv.view("04_bridge_roof", 0, DECK + 12.05, 35, 0, -15)
lv.view("05_jetty", -24, 0.05, -38, 180, 2)
lv.view("06_gangway", -20, 0.05, 4, 90, 6)
lv.view("07_stern", 0, 8, 62, 0, -6)

lv.build(ramps=False)
lv.write()
