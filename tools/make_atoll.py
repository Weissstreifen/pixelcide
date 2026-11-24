#!/usr/bin/env python3
# Run from the repo root: python3 tools/make_atoll.py .   (overwrites levels/atoll.level/.views and the models)
"""Generates the Sky Atoll map (levels/atoll.level + .views) and its Blockbench models (assets/models/*.bbmodel).

A floating island: grass on top, rocky underside tapering into the sky, a hill with a ruin in the middle,
two huts on wooden decks with docks out over the void, two watchtowers, two sunken basins, palms, rocks.
Rotationally symmetric (180 degrees) so both halves (team 1 west, team 2 east) play the same.
"""
import base64, io, json, math, sys, uuid
from pathlib import Path
from PIL import Image

ROOT = Path(sys.argv[1])
SPR = ROOT / "assets/sprites"
MODELS = ROOT / "assets/models"
TEX = 64   # model textures: 64 px = 8 m at 8 px per meter

# ============================================================================ Blockbench models

def tex_entry(surface: str, idx: int) -> dict:
    tile = Image.open(SPR / f"surface_{surface}.png").convert("RGBA")
    img = Image.new("RGBA", (TEX, TEX))
    for y in range(0, TEX, tile.height):
        for x in range(0, TEX, tile.width):
            img.paste(tile, (x, y))
    buf = io.BytesIO()
    img.save(buf, "PNG")
    return {"name": f"{surface}.png", "id": str(idx), "width": TEX, "height": TEX, "uv_width": TEX,
            "uv_height": TEX, "mode": "bitmap", "saved": True, "uuid": str(uuid.uuid4()),
            "source": "data:image/png;base64," + base64.b64encode(buf.getvalue()).decode()}


class Model:
    def __init__(self, name: str, surfaces: list):
        self.name = name
        self.surfaces = surfaces
        self.elements = []
        self.outliner = []

    def cube(self, name, frm, to, surface, rot=None, origin=None, parent=None):
        frm = [float(v) for v in frm]
        to = [float(v) for v in to]
        dx, dy, dz = (abs(to[k] - frm[k]) / 2.0 for k in range(3))   # px at 8 px per meter (16 units)
        t = self.surfaces.index(surface)
        c = lambda w, h: {"uv": [0, 0, round(min(w, TEX), 3), round(min(h, TEX), 3)], "texture": t}
        e = {"name": name, "uuid": str(uuid.uuid4()), "type": "cube", "from": frm, "to": to,
             "origin": origin or [(frm[k] + to[k]) / 2 for k in range(3)],
             "faces": {"north": c(dx, dy), "south": c(dx, dy), "east": c(dz, dy), "west": c(dz, dy),
                       "up": c(dx, dz), "down": c(dx, dz)}}
        if rot:
            e["rotation"] = rot
        self.elements.append(e)
        (parent["children"] if parent else self.outliner).append(e["uuid"])
        return e

    def group(self, name, origin, rot=None, parent=None):
        g = {"name": name, "uuid": str(uuid.uuid4()), "origin": origin, "rotation": rot or [0, 0, 0],
             "export": True, "isOpen": False, "children": []}
        (parent["children"] if parent else self.outliner).append(g)
        return g

    def save(self):
        d = {"meta": {"format_version": "4.10", "model_format": "free", "box_uv": False},
             "name": self.name, "resolution": {"width": TEX, "height": TEX},
             "elements": self.elements, "outliner": self.outliner,
             "textures": [tex_entry(s, i) for i, s in enumerate(self.surfaces)]}
        (MODELS / f"{self.name}.bbmodel").write_text(json.dumps(d, indent=1))


def palm():
    """A palm: a curved bark trunk (5 m), a crown of 7 drooping leaf fronds, coconuts."""
    m = Model("palm", ["bark", "leaves", "wood"])
    x = 0.0
    y = 0.0
    seg_h = 14
    lean = 0.0
    for i in range(6):
        w = 7 - i * 0.4
        m.cube(f"trunk_{i}", [x - w / 2, y, -w / 2], [x + w / 2, y + seg_h + 1, w / 2], "bark",
               rot=[0, 0, -lean], origin=[x, y, 0])
        # the next segment starts where this (tilted) one ends
        lean += 4.5
        x += seg_h * math.sin(math.radians(lean))
        y += seg_h * math.cos(math.radians(lean))
    top = [x, y, 0]
    crown = m.group("crown", top)
    for k, (cx, cz) in enumerate([(-3, -2), (2, -3), (0, 3)]):
        m.cube(f"coconut_{k}", [x + cx - 2, y - 4, cz - 2], [x + cx + 2, y, cz + 2], "wood", parent=crown)
    m.cube("crown_top", [x - 4, y - 1, -4], [x + 4, y + 3, 4], "leaves", parent=crown)
    for k in range(7):
        g = m.group(f"frond_{k}", top, rot=[0, k * 360 / 7 + 10, 0], parent=crown)
        # inner part rises a little, the outer part droops
        m.cube(f"frond_{k}_in", [x, y + 1, -5], [x + 26, y + 3, 5], "leaves", rot=[0, 0, 12],
               origin=[x, y + 2, 0], parent=g)
        ix = x + 26 * math.cos(math.radians(12))
        iy = y + 2 + 26 * math.sin(math.radians(12))
        m.cube(f"frond_{k}_out", [ix - 1, iy - 1, -4], [ix + 20, iy + 1, 4], "leaves", rot=[0, 0, -40],
               origin=[ix, iy, 0], parent=g)
    m.save()


def hut():
    """A 4 x 4 m wooden hut, 2.5 m walls, door on the south (+z) side, windows east and west, gabled leaf roof."""
    m = Model("hut", ["wood", "leaves", "bark"])
    h = 40   # wall height (2.5 m)
    t = 4    # wall thickness
    # north wall (full)
    m.cube("wall_n", [-32, 0, -32], [32, h, -32 + t], "wood")
    # south wall with a 20 unit door in the middle
    m.cube("wall_s_l", [-32, 0, 32 - t], [-10, h, 32], "wood")
    m.cube("wall_s_r", [10, 0, 32 - t], [32, h, 32], "wood")
    m.cube("lintel_s", [-10, 30, 32 - t], [10, h, 32], "wood")
    for side, x0, x1 in (("w", -32, -32 + t), ("e", 32 - t, 32)):
        # side walls with a window (z -8..8, y 16..28)
        m.cube(f"wall_{side}_a", [x0, 0, -32 + t], [x1, h, -8], "wood")
        m.cube(f"wall_{side}_b", [x0, 0, 8], [x1, h, 32 - t], "wood")
        m.cube(f"wall_{side}_sill", [x0, 0, -8], [x1, 16, 8], "wood")
        m.cube(f"wall_{side}_top", [x0, 28, -8], [x1, h, 8], "wood")
    # corner posts (bark)
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.cube(f"post_{sx}_{sz}", [sx * 34 - 3, 0, sz * 34 - 3], [sx * 34 + 3, h + 2, sz * 34 + 3], "bark")
    # gable roof along x: two slabs from the wall tops up to a ridge at z = 0
    slope = 30
    run = 40
    m.cube("roof_n", [-38, h, -38], [38, h + 3, -38 + run], "leaves", rot=[-slope, 0, 0], origin=[0, h, -38])
    m.cube("roof_s", [-38, h, 38 - run], [38, h + 3, 38], "leaves", rot=[slope, 0, 0], origin=[0, h, 38])
    # gable ends: stacked wood, narrowing
    ridge = run * math.sin(math.radians(slope))
    steps = 4
    for side, x0, x1 in (("w", -32, -32 + t), ("e", 32 - t, 32)):
        for i in range(steps):
            half = 32 * (1 - (i + 1) / (steps + 0.5))
            y0 = h + i * ridge / steps
            m.cube(f"gable_{side}_{i}", [x0, y0, -half], [x1, y0 + ridge / steps, half], "wood")
    m.save()


def dock():
    """A wooden dock: 2.5 m wide, 10 m long along +x from the origin, deck top at y = 0, posts hanging down
    into the void, low railings on both sides, a bollard at the end."""
    m = Model("dock", ["wood", "bark"])
    half_w = 20
    for i in range(5):   # deck in 2 m pieces (textures stay within 8 m)
        m.cube(f"deck_{i}", [i * 32, -3, -half_w], [(i + 1) * 32, 0, half_w], "wood")
    for i in range(5):
        x = 16 + i * 32
        for sz in (-1, 1):
            # posts under the deck, down into the sky
            m.cube(f"pile_{i}_{sz}", [x - 3, -70 + (i % 2) * 12, sz * (half_w - 3) - 3], [x + 3, -3, sz * (half_w - 3) + 3], "bark")
            # railing posts
            m.cube(f"rail_post_{i}_{sz}", [x - 1.5, 0, sz * (half_w - 1.5) - 1.5], [x + 1.5, 15, sz * (half_w - 1.5) + 1.5], "bark")
    for sz in (-1, 1):
        for i in range(5):
            m.cube(f"rail_{i}_{sz}", [i * 32, 13, sz * (half_w - 1.5) - 1], [(i + 1) * 32, 15, sz * (half_w - 1.5) + 1], "wood")
    # cross beams under the deck
    for i in range(5):
        m.cube(f"beam_{i}", [16 + i * 32 - 2, -8, -half_w], [16 + i * 32 + 2, -3, half_w], "bark")
    m.cube("bollard", [150, 0, -4], [158, 10, 4], "bark")
    m.save()


def watchtower():
    """A 4 x 4 m watchtower: platform top at 4.5 m, railings on three sides (south open: the jump pad lands you
    there), a leaf roof at 7.5 m on four posts, cross braces."""
    m = Model("watchtower", ["wood", "bark", "leaves"])
    top = 72   # platform top (4.5 m)
    for sx in (-1, 1):
        for sz in (-1, 1):
            m.cube(f"leg_{sx}_{sz}", [sx * 28 - 3, 0, sz * 28 - 3], [sx * 28 + 3, 120, sz * 28 + 3], "bark")
    m.cube("platform", [-34, top - 4, -34], [34, top, 34], "wood")
    # braces: one diagonal board per side, between the legs
    length = math.hypot(56, 56)
    ang = math.degrees(math.atan2(56, 56))
    for k, (axis_rot, pos) in enumerate([((0, 0, ang), (0, 0, -28)), ((0, 0, -ang), (0, 0, 28)),
                                         ((ang, 0, 0), (-28, 0, 0)), ((-ang, 0, 0), (28, 0, 0))]):
        cx, cz = pos[0], pos[2]
        if cx == 0:
            m.cube(f"brace_{k}", [-length / 2, 34, cz - 1.5], [length / 2, 37, cz + 1.5], "wood",
                   rot=list(axis_rot), origin=[0, 35.5, cz])
        else:
            m.cube(f"brace_{k}", [cx - 1.5, 34, -length / 2], [cx + 1.5, 37, length / 2], "wood",
                   rot=list(axis_rot), origin=[cx, 35.5, 0])
    # railings: north, east, west (south open)
    m.cube("rail_n", [-32, top + 13, -33], [32, top + 16, -30], "wood")
    m.cube("rail_e", [30, top + 13, -32], [33, top + 16, 32], "wood")
    m.cube("rail_w", [-33, top + 13, -32], [-30, top + 16, 32], "wood")
    m.cube("board_n", [-26, top, -32], [26, top + 8, -31], "wood")
    # roof
    m.cube("roof", [-38, 120, -38], [38, 124, 38], "leaves")
    m.cube("roof_top", [-24, 124, -24], [24, 130, 24], "leaves")
    m.save()


def ruin_arch():
    """A broken brick arch: two pillars (one broken off), a lintel stone resting on the tall one, rubble."""
    m = Model("ruin_arch", ["brick", "stone"])
    m.cube("pillar_l", [-40, 0, -8], [-24, 64, 8], "brick")
    m.cube("pillar_r", [24, 0, -8], [40, 34, 8], "brick")
    m.cube("cap_l", [-42, 64, -10], [-22, 68, 10], "stone")
    m.cube("lintel", [-42, 68, -8], [14, 76, 8], "stone", rot=[0, 0, -8], origin=[-32, 68, 0])
    m.cube("fallen_1", [30, 0, 14], [46, 10, 26], "brick", rot=[0, 25, 0])
    m.cube("fallen_2", [14, 0, -30], [26, 8, -18], "brick", rot=[0, -15, 0])
    m.cube("fallen_3", [-12, 0, 20], [2, 6, 30], "stone", rot=[0, 40, 0])
    m.save()


def boulder():
    """A boulder made of a few turned stone blocks (about 2 x 1.4 x 2 m)."""
    m = Model("boulder", ["stone"])
    m.cube("core", [-14, 0, -12], [14, 18, 12], "stone", rot=[0, 20, 0])
    m.cube("side", [-18, 0, -6], [4, 12, 14], "stone", rot=[0, -35, 0])
    m.cube("top", [-8, 14, -8], [8, 23, 7], "stone", rot=[0, 50, 8])
    m.cube("chip", [8, 0, 6], [18, 7, 16], "stone", rot=[0, 10, 0])
    m.save()


def crates():
    """Two stacked crates and one beside them (wood with bark bands)."""
    m = Model("crates", ["wood", "bark"])
    for name, x, y, z, s, r in [("a", -8, 0, 0, 14, 0), ("b", 9, 0, -2, 13, 12), ("c", -6, 14, 1, 12, -9)]:
        g = m.group(f"crate_{name}", [x, y, z], rot=[0, r, 0])
        m.cube(f"box_{name}", [x - s / 2, y, z - s / 2], [x + s / 2, y + s, z + s / 2], "wood", parent=g)
        m.cube(f"band_{name}", [x - s / 2 - 0.5, y + s / 2 - 1, z - s / 2 - 0.5], [x + s / 2 + 0.5, y + s / 2 + 1, z + s / 2 + 0.5], "bark", parent=g)
    m.save()


# ============================================================================ the map (100 x 100)

SX, SY, SZ = 100, 52, 100
OX, OY, OZ = -50.0, -16.0, -50.0
CELL, LAYER = 1.0, 0.5
PLATEAU = 3.0      # hill height (m)
HILL_R = 8.5       # hill plateau radius


def cx(i): return OX + i + 0.5        # cell center x
def cz(k): return OZ + k + 0.5


def coast(theta):
    # point symmetric (only even harmonics): both halves have the same shape
    return 43.0 + 2.6 * math.sin(2 * theta + 0.6) + 1.6 * math.sin(4 * theta + 1.9) + 0.9 * math.sin(6 * theta + 0.3)


def coast_at(x, z): return coast(math.atan2(z, x))


H = {}       # (i, k) -> surface height (m), only island cells
TOP = {}     # (i, k) -> top surface material
NORAMP = set()   # cells that never get an automatic ramp (pads, decks)
for i in range(SX):
    for k in range(SZ):
        x, z = cx(i), cz(k)
        if math.hypot(x, z) <= coast_at(x, z):
            H[(i, k)] = 0.0
            TOP[(i, k)] = "grass"


def cell_of(x, z): return (int(math.floor(x - OX)), int(math.floor(z - OZ)))


def set_area(pred, h=None, mat=None, noramp=False):
    for key in list(H):
        x, z = cx(key[0]), cz(key[1])
        if pred(x, z):
            if h is not None:
                H[key] = h
            if mat is not None:
                TOP[key] = mat
            if noramp:
                NORAMP.add(key)


def both(x, z):   # a point and its 180 degree twin
    return [(x, z), (-x, -z)]


# central hill: a plateau with stone cliffs (the lighthouse stands on it), stairs north and south
set_area(lambda x, z: math.hypot(x, z) <= HILL_R, h=PLATEAU)
for sgn in (-1, 1):
    for step, h in enumerate([2.5, 2.0, 1.5, 1.0, 0.5]):
        z = sgn * (HILL_R + 0.5 + step)
        set_area(lambda x, zz, z=z: abs(x) < 1.6 and abs(zz - z) < 0.1, h=h, mat="stone")

# gentle rises (each with its twin)
for (bx, bz, rad, top) in [(-19, 7, 7.0, 1.5), (30, -4, 6.0, 1.0), (-7, 34, 6.0, 1.0), (16, 22, 5.0, 0.5)]:
    for (px, pz) in both(bx, bz):
        for key in list(H):
            d = math.hypot(cx(key[0]) - px, cz(key[1]) - pz)
            if d < rad:
                hh = math.floor(min(top, (rad - d) / rad * top * 2) / LAYER) * LAYER
                H[key] = max(H[key], hh)

# sunken basins north and south: 2.5 m deep, sloping sides
for (px, pz) in both(0.0, -28.0):
    for key in list(H):
        d = math.hypot(cx(key[0]) - px, cz(key[1]) - pz)
        if d < 6.5:
            H[key] = min(H[key], -min(2.5, math.floor(6.5 - d) * 0.5))

# hut decks (wood, 1 m) near the west / east coast, a ramp toward the middle, docks out over the void
DECK_Z = -14.0
deck_x = -(coast_at(-40.0, DECK_Z) - 6.0)   # the deck's west edge ~2 m inside the coast
DECKS = [(deck_x, DECK_Z), (-deck_x, -DECK_Z)]
for (dx, dz) in DECKS:
    set_area(lambda x, z, dx=dx, dz=dz: abs(x - dx) < 4.0 and abs(z - dz) < 4.0, h=1.0, mat="wood", noramp=True)
    s = 1 if dx < 0 else -1   # toward the middle
    set_area(lambda x, z, dx=dx, dz=dz, s=s: abs(x - (dx + s * 4.5)) < 0.1 and abs(z - dz) < 1.6, h=0.5, mat="wood")

# flat ground for pads, teleporters and the watchtowers
HILL_PADS = both(13.0, 0.0)
TOWERS = both(21.0, -24.0)
TOWER_PADS = both(21.0, -19.5)
TELEPORTS = both(-22.0, -2.0)
for (x, z) in HILL_PADS + TOWER_PADS + TELEPORTS:
    set_area(lambda xx, zz, x=x, z=z: abs(xx - x) < 1.6 and abs(zz - z) < 1.6, h=0.0, noramp=True)
for (tx, tz) in TOWERS:
    set_area(lambda x, z, tx=tx, tz=tz: abs(x - tx) < 2.6 and abs(z - tz) < 2.6, h=0.0, noramp=True)

# brick walls on the hill around the lighthouse (cover), in world meters, cell aligned
WALLS = []   # (x0, x1, z0, z1, y0, y1, mat)
for s in (1, -1):
    WALLS.append((s * 5.0, s * 8.0, s * -6.0, s * -5.0, PLATEAU, PLATEAU + 1.5, "brick"))
    WALLS.append((s * -8.0, s * -6.0, s * -4.0, s * -3.0, PLATEAU, PLATEAU + 1.0, "brick"))
    WALLS.append((s * 6.0, s * 7.0, s * 2.0, s * 5.0, PLATEAU, PLATEAU + 1.5, "brick"))

# ---------------------------------------------------------------- cells
cells = [["."] * (SX * SZ) for _ in range(SY)]
def L(h): return int(round((h - OY) / LAYER))   # layer whose bottom is at height h

def put(i, y, k, ch):
    if 0 <= i < SX and 0 <= k < SZ and 0 <= y < SY:
        cells[y][k * SX + i] = ch

PAL = {"grass": "G", "stone": "S", "wood": "W", "brick": "B", "bark": "K", "leaves": "V"}
RAMPCH = {("grass", "n"): "a", ("grass", "e"): "b", ("grass", "s"): "c", ("grass", "w"): "d",
          ("stone", "n"): "e", ("stone", "e"): "f", ("stone", "s"): "h", ("stone", "w"): "i",
          ("wood", "n"): "j", ("wood", "e"): "k", ("wood", "s"): "l", ("wood", "w"): "m"}

for (i, k), h in H.items():
    x, z = cx(i), cz(k)
    r = math.hypot(x, z) / coast_at(x, z)
    # the underside: thick in the middle, thin at the coast, a bit ragged
    depth = 1.5 + 13.0 * (1.0 - r) ** 0.8 + 1.0 * math.sin(x * 0.5) * math.cos(z * 0.45)
    bottom = max(OY, math.floor((min(h, 0.0) - depth) / LAYER) * LAYER)
    for y in range(L(bottom), L(h) - 1):
        put(i, y, k, "S")
    put(i, L(h) - 1, k, PAL[TOP[(i, k)]])

# automatic ramps: a cell one layer below a neighbor slopes up toward it
DIRS = [((0, -1), "n"), ((1, 0), "e"), ((0, 1), "s"), ((-1, 0), "w")]
for (i, k), h in H.items():
    if (i, k) in NORAMP:
        continue
    ups = [d for (off, d) in DIRS if H.get((i + off[0], k + off[1]), -99) == h + LAYER]
    if len(ups) == 1 or (len(ups) == 2 and set(ups) not in ({"n", "s"}, {"e", "w"})):
        mat = TOP[(i, k)] if TOP[(i, k)] in ("grass", "stone", "wood") else "grass"
        put(i, L(h), k, RAMPCH[(mat, ups[0])])

for (x0, x1, z0, z1, y0, y1, mat) in WALLS:
    for i in range(cell_of(min(x0, x1), 0)[0], cell_of(max(x0, x1) - 0.01, 0)[0] + 1):
        for k in range(cell_of(0, min(z0, z1))[1], cell_of(0, max(z0, z1) - 0.01)[1] + 1):
            for y in range(L(y0), L(y1)):
                put(i, y, k, PAL[mat])

# ---------------------------------------------------------------- objects
def ground(x, z):
    return H.get(cell_of(x, z), 0.0)

def yaw_to_center(x, z):
    return round(math.degrees(math.atan2(x, z)), 1)

objs = []
def obj(line): objs.append(line)

OFF = []   # things that don't stand on the island (printed as warnings)
def check(what, x, z):
    if cell_of(x, z) not in H:
        OFF.append(f"{what} at {x:g} {z:g}")

def model_pair(f, x, z, yaw, dy=0.0, y=None):
    pts = [(x, z, yaw)] if x == 0 and z == 0 else [(x, z, yaw), (-x, -z, yaw + 180)]
    for (px, pz, pyaw) in pts:
        if f != "dock.bbmodel":
            check(f, px, pz)
        py = (ground(px, pz) if y is None else y) + dy
        obj(f"model {f} {px:g} {py:g} {pz:g} {(pyaw + 180) % 360 - 180:g} 1")

# the lighthouse in the middle of the hill: the spiral inside climbs to the gallery at 11.5 m
LH_TOP = PLATEAU + 11.5
model_pair("lighthouse.bbmodel", 0.0, 0.0, 0, y=PLATEAU)
for (dx, dz) in DECKS[:1]:
    model_pair("hut.bbmodel", dx + 0.5, dz, 90)
    model_pair("dock.bbmodel", dx - 4.0, dz, 180)
model_pair("watchtower.bbmodel", TOWERS[0][0], TOWERS[0][1], 0)
model_pair("ruin_arch.bbmodel", -34.0, 14.0, 30)
model_pair("ruin_arch.bbmodel", 8.0, -38.0, -20)
for (x, z, yaw) in [(-10, -27, 20), (-37, 6, 140), (-16, -35, 80), (32, -20, 200), (-6, 19, 310),
                    (14, 12, 60), (-41, -3, 10), (3, 39, 250), (-28, -26, 120), (-25, 30, 35),
                    (22, 30, 290), (-3, -15, 170), (-32, 22, 80), (40, 12, 330)]:
    model_pair("palm.bbmodel", float(x), float(z), yaw)
for (x, z, yaw) in [(-14, -21, 30), (26, -4, 75), (-35, 14.5, 160), (8, -15, 300), (-20, 18, 10),
                    (-8, -42, 60), (28, -24, 120)]:
    model_pair("boulder.bbmodel", float(x), float(z), yaw)
model_pair("crates.bbmodel", deck_x + 7.0, DECK_Z - 4.5, 15)
model_pair("crates.bbmodel", deck_x + 2.0, DECK_Z + 6.0, 70)
model_pair("crates.bbmodel", 17.0, -28.0, 40)

# jump pads (2 x 2): onto the hill from east / west, onto the watchtowers from the side facing the middle
for (x, z) in HILL_PADS:
    obj(f"pad {x:g} 0 {z:g} {-7 if x > 0 else 7} 15 0 2 2")
for (x, z), (tx, tz) in zip(TOWER_PADS, TOWERS):
    obj(f"pad {x:g} 0 {z:g} 0 16 {-4.5 if tz < z else 4.5} 2 2")

# teleporters up to the lighthouse gallery (one per side); the gallery pad is an exit only
for n, (x, z) in enumerate(TELEPORTS):
    obj(f"teleporter {x:g} 0 {z:g} up{n} gallery {yaw_to_center(x, z):g}")
obj(f"teleporter 0 {LH_TOP:g} -4.35 gallery - -90")

# spawns: team 1 west, team 2 east (each spawn's twin is the other team's)
for (x, z) in [(-38.0, -8.0), (-24.0, 6.0), (-13.0, -32.0), (-32.0, 22.0), (-4.0, -22.0), (-27.0, -22.0)]:
    for (px, pz), team in zip(both(x, z), (1, 2)):
        check("spawn", px, pz)
        obj(f"spawn {px:g} {ground(px, pz):g} {pz:g} {yaw_to_center(px, pz):g} {team}")

def pickup(x, z, kind, y=None):
    for (px, pz) in both(x, z):
        if y is None:
            check(kind, px, pz)
        obj(f"pickup {px:g} {ground(px, pz) if y is None else y:g} {pz:g} {kind}")

obj(f"pickup 0 {LH_TOP:g} 4.35 weapon:rocket")          # on the lighthouse gallery
pickup(DECKS[0][0] + 0.5, DECK_Z, "weapon:saw", y=1.0)   # inside the huts
pickup(TOWERS[0][0], TOWERS[0][1], "weapon:crossbow", y=4.5)   # on the watchtowers
pickup(0.0, -28.0, "health")                             # basin floors
pickup(deck_x - 13.0, DECK_Z, "grenade", y=1.0)          # dock ends, out over the void
pickup(-19.0, 7.0, "health")                             # on the rises
pickup(30.0, -4.0, "ammo")
pickup(-7.0, 34.0, "ammo")
pickup(-34.0, 16.5, "health")                            # by the ruins
pickup(0.0, -11.0, "grenade", y=0.0)                     # at the foot of the stairs

lines = ["paper_level 2", 'name "Sky Atoll"', f"cell {CELL:g} {LAYER:g}", f"origin {OX:g} {OY:g} {OZ:g}",
         f"size {SX} {SY} {SZ}", ""]
used = set(ch for layer in cells for ch in layer) - {"."}
for mat, ch in PAL.items():
    if ch in used:
        lines.append(f"tile {ch} {mat} block")
for (mat, d), ch in RAMPCH.items():
    if ch in used:
        lines.append(f"tile {ch} {mat} ramp_{d}")
lines.append("")
for y in range(SY):
    if all(c == "." for c in cells[y]):
        continue
    lines.append(f"layer {y}")
    for k in range(SZ):
        lines.append("".join(cells[y][k * SX:(k + 1) * SX]))
lines.append("")
lines += objs
(ROOT / "levels/atoll.level").write_text("\n".join(lines) + "\n")

(ROOT / "levels/atoll.views").write_text("""# name x y z yaw pitch (feet, degrees)
00_aerial -52 30 52 -45 -30
01_aerial_east 58 16 -18 108 -14
02_from_below -50 -24 50 -45 22
03_lighthouse_gallery 0 14.55 -4.4 -90 -12
04_west_deck -34 1.05 -14 -90 0
05_dock_end -45 1.05 -14 90 4
06_tower_top 21 4.55 -23 160 -15
07_basin 0 -2.45 -24 0 8
08_east_spawn 24 0.05 -6 90 4
09_hill -12 0.05 -14 -40 10
10_ruins -30 0.05 18 -60 5
11_sun -10 0.05 30 -145 42
""")

print("level written:", len(H), "island cells,", len(objs), "objects")
for w in OFF:
    print("WARNING off the island:", w)

for f in (palm, hut, dock, watchtower, ruin_arch, boulder, crates):
    f()
print("models written")
