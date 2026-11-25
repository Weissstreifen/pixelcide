"""Shared map building for the open 100 x 100 maps (tools/make_<map>.py): the level grid with terrain
(islands, ramps, walls), objects with symmetry, viewpoints, and Blockbench models (assets/models/*.bbmodel).

Units: meters in the level, Blockbench units in models (16 = 1 m). Model textures are 64 x 64 at 8 px per
meter (8 m per texture); cubes longer than 8 m are split so the texture never stretches.
"""
import base64, io, json, math, random, uuid
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
SPR = ROOT / "assets/sprites"
MODELS = ROOT / "assets/models"
LEVELS = ROOT / "levels"
TEX = 64
MAX_PIECE = 128   # units (8 m): longer cubes are split

# ============================================================================ textures

def _png(img: Image.Image) -> str:
    buf = io.BytesIO()
    img.save(buf, "PNG")
    return "data:image/png;base64," + base64.b64encode(buf.getvalue()).decode()


def surface_tex(surface: str) -> Image.Image:
    tile = Image.open(SPR / f"surface_{surface}.png").convert("RGBA")
    img = Image.new("RGBA", (TEX, TEX))
    for y in range(0, TEX, tile.height):
        for x in range(0, TEX, tile.width):
            img.paste(tile, (x, y))
    return img


def _rgb(hexs: str):
    hexs = hexs.lstrip("#")
    return tuple(int(hexs[i:i + 2], 16) for i in (0, 2, 4))


def paint(base: str, var=0.05, pattern=None, accent=None, seed=1) -> Image.Image:
    """A painted pixel texture: `base` color with per-pixel noise and an optional pattern:
    plates (seams every 2 m), rivets, stripe (an accent band through the middle), hazard (diagonal accent
    stripes), lattice (a see-through truss: transparent holes), waves (water), window (accent panes),
    container (vertical ribs), checker (accent 1 m checks)."""
    rnd = random.Random(seed)
    r0, g0, b0 = _rgb(base)
    ac = _rgb(accent) if accent else (0, 0, 0)
    img = Image.new("RGBA", (TEX, TEX))
    px = img.load()
    for y in range(TEX):
        for x in range(TEX):
            k = 1.0 + rnd.uniform(-var, var)
            c = (r0 * k, g0 * k, b0 * k, 255)
            if pattern == "plates" and (x % 16 == 0 or y % 16 == 0):
                c = (c[0] * 0.8, c[1] * 0.8, c[2] * 0.8, 255)
            elif pattern == "rivets" and x % 8 == 3 and y % 8 == 3:
                c = (c[0] * 0.75, c[1] * 0.75, c[2] * 0.75, 255)
            elif pattern == "stripe" and 26 <= y < 38:
                c = (*ac, 255)
            elif pattern == "hazard" and ((x + y) // 8) % 2 == 0:
                c = (*ac, 255)
            elif pattern == "lattice":
                edge = x % 16 in (0, 1) or y % 16 in (0, 1) or abs((x % 16) - (y % 16)) <= 1
                c = c if edge else (0, 0, 0, 0)
            elif pattern == "waves" and rnd.random() < 0.06:
                c = (*ac, 255)
            elif pattern == "window" and 4 <= x % 16 < 12 and 4 <= y % 16 < 11:
                c = (*ac, 255)
            elif pattern == "container" and x % 4 == 0:
                c = (c[0] * 0.82, c[1] * 0.82, c[2] * 0.82, 255)
            elif pattern == "checker" and ((x // 8) + (y // 8)) % 2 == 0:
                c = (*ac, 255)
            px[x, y] = tuple(max(0, min(255, int(v))) for v in c)
    return img


# ============================================================================ Blockbench models

class Model:
    """A Blockbench model. `textures`: {name: PIL image} (a surface name -> the game's surface texture)."""

    def __init__(self, name: str, textures: dict):
        self.name = name
        self.tex_names = list(textures)
        self.tex_imgs = [surface_tex(v) if isinstance(v, str) else v for v in textures.values()]
        self.elements = []
        self.outliner = []

    def cube(self, name, frm, to, tex, rot=None, origin=None, parent=None, split=True):
        frm, to = ([float(min(a, b)) for a, b in zip(frm, to)], [float(max(a, b)) for a, b in zip(frm, to)])
        # split long unrotated cubes into pieces of at most 8 m (the texture's size)
        if rot is None and split:
            for axis in range(3):
                length = to[axis] - frm[axis]
                if length > MAX_PIECE + 0.01:
                    n = math.ceil(length / MAX_PIECE)
                    for p in range(n):
                        a = list(frm)
                        b = list(to)
                        a[axis] = frm[axis] + length * p / n
                        b[axis] = frm[axis] + length * (p + 1) / n
                        self.cube(f"{name}_{p}", a, b, tex, parent=parent)
                    return None
        dx, dy, dz = ((to[k] - frm[k]) / 2.0 for k in range(3))   # px at 8 px per meter
        t = self.tex_names.index(tex)
        f = lambda w, h: {"uv": [0, 0, round(min(w, TEX), 3), round(min(h, TEX), 3)], "texture": t}
        e = {"name": name, "uuid": str(uuid.uuid4()), "type": "cube", "from": frm, "to": to,
             "origin": origin or [(frm[k] + to[k]) / 2 for k in range(3)],
             "faces": {"north": f(dx, dy), "south": f(dx, dy), "east": f(dz, dy), "west": f(dz, dy),
                       "up": f(dx, dz), "down": f(dx, dz)}}
        if rot:
            e["rotation"] = list(rot)
        self.elements.append(e)
        (parent["children"] if parent else self.outliner).append(e["uuid"])
        return e

    def box(self, name, center, size, tex, **kw):
        """A cube by center and size (units)."""
        c, s = center, size
        return self.cube(name, [c[k] - s[k] / 2 for k in range(3)], [c[k] + s[k] / 2 for k in range(3)], tex, **kw)

    def cylinder(self, name, center_xz, y0, y1, radius, tex, sides=8, parent=None):
        """A round post / tank: `sides` / 2 boxes turned around the middle (overlaps are fine: the game
        gives every cube its own depth priority)."""
        cx, cz = center_xz
        w = 2 * radius * math.tan(math.pi / sides) * 1.02
        for k in range(sides // 2):
            g = self.group(f"{name}_r{k}", [cx, y0, cz], rot=[0, k * 360 / sides, 0], parent=parent)
            self.cube(f"{name}_{k}", [cx - radius, y0, cz - w / 2], [cx + radius, y1, cz + w / 2], tex, parent=g)

    def sphere(self, name, center, radius, tex, rings=4, sides=8, parent=None):
        """A round tank: stacked cylinders, widest in the middle."""
        cx, cy, cz = center
        for i in range(rings):
            t0 = -1 + 2 * i / rings
            t1 = -1 + 2 * (i + 1) / rings
            tm = (t0 + t1) / 2
            r = radius * math.sqrt(max(0.05, 1 - tm * tm))
            self.cylinder(f"{name}_{i}", (cx, cz), cy + t0 * radius, cy + t1 * radius, r, tex, sides, parent)

    def group(self, name, origin, rot=None, parent=None):
        g = {"name": name, "uuid": str(uuid.uuid4()), "origin": list(origin), "rotation": list(rot or [0, 0, 0]),
             "export": True, "isOpen": False, "children": []}
        (parent["children"] if parent else self.outliner).append(g)
        return g

    def save(self):
        textures = []
        for i, (n, img) in enumerate(zip(self.tex_names, self.tex_imgs)):
            textures.append({"name": f"{n}.png", "id": str(i), "width": TEX, "height": TEX, "uv_width": TEX,
                             "uv_height": TEX, "mode": "bitmap", "saved": True, "uuid": str(uuid.uuid4()),
                             "source": _png(img)})
        d = {"meta": {"format_version": "4.10", "model_format": "free", "box_uv": False},
             "name": self.name, "resolution": {"width": TEX, "height": TEX},
             "elements": self.elements, "outliner": self.outliner, "textures": textures}
        (MODELS / f"{self.name}.bbmodel").write_text(json.dumps(d, indent=1))
        return f"{self.name}.bbmodel"


# ============================================================================ the level

PAL = {"grass": "G", "stone": "S", "wood": "W", "brick": "B", "bark": "K", "leaves": "V"}
RAMPCH = {}
for _mat, _chars in (("grass", "abcd"), ("stone", "efhi"), ("wood", "jklm"), ("brick", "nopq")):
    for _d, _c in zip("nesw", _chars):
        RAMPCH[(_mat, _d)] = _c
DIRS = [((0, -1), "n"), ((1, 0), "e"), ((0, 1), "s"), ((-1, 0), "w")]


class Level:
    """A 100 x 100 level: terrain (H: surface height per island cell, TOP: its material), solid boxes,
    explicit ramps, objects. `sym`: "rot180" (x, z) -> (-x, -z) or "mirror" (x, z) -> (-x, z)."""

    def __init__(self, name, title, sym="rot180", sx=100, sy=64, sz=100, origin=(-50.0, -16.0, -50.0)):
        self.name, self.title, self.sym = name, title, sym
        self.SX, self.SY, self.SZ = sx, sy, sz
        self.OX, self.OY, self.OZ = origin
        self.LAYER = 0.5
        self.H, self.TOP, self.NORAMP = {}, {}, set()
        self.cells = [["."] * (sx * sz) for _ in range(sy)]
        self.objs = []
        self.views = []
        self.warn = []
        self.boxes = []   # solid boxes (x0, x1, y0, y1, z0, z1, mat), applied after the terrain
        self.ramps = []   # explicit ramps (x, z, y_bottom, mat, dir)
        self.holes = []   # air boxes cut after everything (doors, windows, holes for jump pads)
        self.stand = []   # extra standing areas for the checks: (x0, x1, z0, z1) (decks of models)

    # ------------------------------------------------------------ coordinates
    def cx(self, i): return self.OX + i + 0.5
    def cz(self, k): return self.OZ + k + 0.5
    def cell_of(self, x, z): return (int(math.floor(x - self.OX)), int(math.floor(z - self.OZ)))
    def L(self, h): return int(round((h - self.OY) / self.LAYER))

    def twins(self, x, z, yaw=0.0, axis="z"):
        """A point (with a yaw) and its symmetric twin. Mirrored, a model is turned so its `axis` ("z": built
        along z, symmetric left / right; "x": built along x) points the mirrored way."""
        if self.sym == "mirror":
            return [(x, z, yaw), (-x, z, -yaw if axis == "z" else 180 - yaw)]
        return [(x, z, yaw), (-x, -z, yaw + 180)]

    # ------------------------------------------------------------ terrain
    def island(self, coast):
        """Every cell within coast(theta) meters of the middle: grass at height 0."""
        for i in range(self.SX):
            for k in range(self.SZ):
                x, z = self.cx(i), self.cz(k)
                if math.hypot(x, z) <= coast(math.atan2(z, x)):
                    self.H[(i, k)] = 0.0
                    self.TOP[(i, k)] = "grass"
        self.coast = coast

    def area(self, pred, h=None, mat=None, noramp=False, add=False):
        for key in list(self.H):
            x, z = self.cx(key[0]), self.cz(key[1])
            if pred(x, z):
                if h is not None:
                    self.H[key] = max(self.H[key], h) if add else h
                if mat is not None:
                    self.TOP[key] = mat
                if noramp:
                    self.NORAMP.add(key)

    def rect(self, x0, x1, z0, z1, **kw):
        lo_x, hi_x, lo_z, hi_z = min(x0, x1), max(x0, x1), min(z0, z1), max(z0, z1)
        self.area(lambda x, z: lo_x < x < hi_x and lo_z < z < hi_z, **kw)

    def disc(self, px, pz, r, **kw):
        self.area(lambda x, z: math.hypot(x - px, z - pz) < r, **kw)

    def hill(self, px, pz, rad, top):
        """A rounded rise (steps of a layer; the automatic ramps smooth it)."""
        for key in list(self.H):
            d = math.hypot(self.cx(key[0]) - px, self.cz(key[1]) - pz)
            if d < rad:
                hh = math.floor(min(top, (rad - d) / rad * top * 2) / self.LAYER) * self.LAYER
                self.H[key] = max(self.H[key], hh)

    def basin(self, px, pz, rad, depth):
        for key in list(self.H):
            d = math.hypot(self.cx(key[0]) - px, self.cz(key[1]) - pz)
            if d < rad:
                self.H[key] = min(self.H[key], -min(depth, math.floor(rad - d) * 0.5))

    # ------------------------------------------------------------ solid things
    def box(self, x0, x1, y0, y1, z0, z1, mat):
        """Solid cells from (x0, y0, z0) to (x1, y1, z1), world meters, cell aligned."""
        self.boxes.append((min(x0, x1), max(x0, x1), y0, y1, min(z0, z1), max(z0, z1), mat))

    def box_sym(self, x0, x1, y0, y1, z0, z1, mat):
        self.box(x0, x1, y0, y1, z0, z1, mat)
        if self.sym == "mirror":
            self.box(-x1, -x0, y0, y1, z0, z1, mat)
        else:
            self.box(-x1, -x0, y0, y1, -z1, -z0, mat)

    def hole(self, x0, x1, y0, y1, z0, z1):
        self.holes.append((min(x0, x1), max(x0, x1), y0, y1, min(z0, z1), max(z0, z1)))

    def ramp(self, x, z, y, mat, d):
        """One ramp cell at world point (x, z) with its bottom at y, rising toward d (n e s w)."""
        self.ramps.append((x, z, y, mat, d))

    def stairs(self, x, z, y, mat, d, steps, width=2, side="e"):
        """A straight stair of ramps: `steps` cells rising one layer each toward d, `width` cells wide
        (extending toward `side`), with solid fill under each ramp. Starts at cell (x, z), bottom y."""
        dx, dz = {"n": (0, -1), "e": (1, 0), "s": (0, 1), "w": (-1, 0)}[d]
        sx, sz = {"n": (0, -1), "e": (1, 0), "s": (0, 1), "w": (-1, 0)}[side]
        for s in range(steps):
            for w in range(width):
                px = x + dx * s + sx * w
                pz = z + dz * s + sz * w
                yb = y + s * self.LAYER
                if yb > y:
                    self.box(math.floor(px), math.floor(px) + 1, y, yb, math.floor(pz), math.floor(pz) + 1, mat)
                self.ramp(px, pz, yb, mat, d)

    # ------------------------------------------------------------ objects
    def obj(self, line): self.objs.append(line)

    def ground(self, x, z): return self.H.get(self.cell_of(x, z), 0.0)

    def on_land(self, x, z):
        if self.cell_of(x, z) in self.H:
            return True
        return any(a <= x <= b and c <= z <= d for (a, b, c, d) in self.stand)

    def check(self, what, x, z):
        if not self.on_land(x, z):
            self.warn.append(f"{what} at {x:g} {z:g}")

    def model(self, f, x, z, yaw=0.0, y=None, dy=0.0, scale=1.0, ghost=False, pair=True, check=True, axis="z"):
        pts = self.twins(x, z, yaw, axis) if pair and not (x == 0 and (z == 0 or self.sym == "mirror")) else [(x, z, yaw)]
        for (px, pz, pyaw) in pts:
            if check:
                self.check(f, px, pz)
            py = (self.ground(px, pz) if y is None else y) + dy
            self.obj(f"model {f} {px:g} {py:g} {pz:g} {(pyaw + 180) % 360 - 180:g} {scale:g}{' ghost' if ghost else ''}")

    def yaw_to(self, x, z, tx=0.0, tz=0.0):
        return round(math.degrees(math.atan2(x - tx, z - tz)), 1)

    def spawns(self, pts, y=None):
        """Team spawns: each point (x, z) or (x, z, y) is team 1, its twin team 2; facing the middle."""
        for p in pts:
            x, z = p[0], p[1]
            for (px, pz, _), team in zip(self.twins(x, z), (1, 2)):
                self.check("spawn", px, pz)
                py = p[2] if len(p) > 2 else (self.ground(px, pz) if y is None else y)
                self.obj(f"spawn {px:g} {py:g} {pz:g} {self.yaw_to(px, pz):g} {team}")

    def pickup(self, x, z, kind, y=None, pair=True):
        pts = self.twins(x, z) if pair and not (x == 0 and (z == 0 or self.sym == "mirror")) else [(x, z, 0)]
        for (px, pz, _) in pts:
            if y is None:
                self.check(kind, px, pz)
            self.obj(f"pickup {px:g} {self.ground(px, pz) if y is None else y:g} {pz:g} {kind}")

    def pad(self, x, z, vel, y=None, size=2, pair=True):
        """A jump pad; its twin gets the mirrored launch."""
        vx, vy, vz = vel
        pts = [(x, z, vx, vz)]
        if pair:
            pts.append((-x, z, -vx, vz) if self.sym == "mirror" else (-x, -z, -vx, -vz))
        for (px, pz, pvx, pvz) in pts:
            py = self.ground(px, pz) if y is None else y
            self.obj(f"pad {px:g} {py:g} {pz:g} {pvx:g} {vy:g} {pvz:g} {size:g} {size:g}")

    def flat(self, x, z, half=1.6, h=None):
        """Flat ground (no automatic ramps) around a point and its twin: for pads and teleporters."""
        for (px, pz, _) in self.twins(x, z):
            self.rect(px - half, px + half, pz - half, pz + half, h=h, noramp=True)

    def view(self, name, x, y, z, yaw, pitch):
        self.views.append(f"{name} {x:g} {y:g} {z:g} {yaw:g} {pitch:g}")

    # ------------------------------------------------------------ writing
    def put(self, i, y, k, ch):
        if 0 <= i < self.SX and 0 <= k < self.SZ and 0 <= y < self.SY:
            self.cells[y][k * self.SX + i] = ch

    def _cells_in(self, x0, x1, z0, z1):
        i0, k0 = self.cell_of(x0 + 0.001, z0 + 0.001)
        i1, k1 = self.cell_of(x1 - 0.001, z1 - 0.001)
        for i in range(i0, i1 + 1):
            for k in range(k0, k1 + 1):
                yield i, k

    def build(self, underside=None, ramps=True):
        """Terrain columns (stone under a top cell), automatic ramps, boxes, explicit ramps, holes.
        `underside(x, z, r)`: depth below the surface (r: 0 middle .. 1 coast); None = 2 m."""
        for (i, k), h in self.H.items():
            x, z = self.cx(i), self.cz(k)
            r = math.hypot(x, z) / max(1.0, self.coast(math.atan2(z, x))) if hasattr(self, "coast") else 0.5
            depth = underside(x, z, min(1.0, r)) if underside else 2.0
            bottom = max(self.OY, math.floor((min(h, 0.0) - depth) / self.LAYER) * self.LAYER)
            for y in range(self.L(bottom), self.L(h) - 1):
                self.put(i, y, k, "S")
            self.put(i, self.L(h) - 1, k, PAL[self.TOP[(i, k)]])
        if ramps:
            for (i, k), h in self.H.items():
                if (i, k) in self.NORAMP:
                    continue
                ups = [d for (off, d) in DIRS if self.H.get((i + off[0], k + off[1]), -99) == h + self.LAYER]
                if len(ups) == 1 or (len(ups) == 2 and set(ups) not in ({"n", "s"}, {"e", "w"})):
                    mat = self.TOP[(i, k)] if self.TOP[(i, k)] in ("grass", "stone", "wood", "brick") else "grass"
                    self.put(i, self.L(h), k, RAMPCH[(mat, ups[0])])
        for (x0, x1, y0, y1, z0, z1, mat) in self.boxes:
            for i, k in self._cells_in(x0, x1, z0, z1):
                for y in range(self.L(y0), self.L(y1)):
                    self.put(i, y, k, PAL[mat])
        for (x, z, y, mat, d) in self.ramps:
            i, k = self.cell_of(x, z)
            self.put(i, self.L(y), k, RAMPCH[(mat, d)])
        for (x0, x1, y0, y1, z0, z1) in self.holes:
            for i, k in self._cells_in(x0, x1, z0, z1):
                for y in range(self.L(y0), self.L(y1)):
                    self.put(i, y, k, ".")

    def write(self):
        lines = ["paper_level 2", f'name "{self.title}"', f"cell 1 {self.LAYER:g}",
                 f"origin {self.OX:g} {self.OY:g} {self.OZ:g}", f"size {self.SX} {self.SY} {self.SZ}", ""]
        used = set(ch for layer in self.cells for ch in layer) - {"."}
        for mat, ch in PAL.items():
            if ch in used:
                lines.append(f"tile {ch} {mat} block")
        for (mat, d), ch in RAMPCH.items():
            if ch in used:
                lines.append(f"tile {ch} {mat} ramp_{d}")
        lines.append("")
        for y in range(self.SY):
            if all(c == "." for c in self.cells[y]):
                continue
            lines.append(f"layer {y}")
            for k in range(self.SZ):
                lines.append("".join(self.cells[y][k * self.SX:(k + 1) * self.SX]))
        lines.append("")
        lines += self.objs
        (LEVELS / f"{self.name}.level").write_text("\n".join(lines) + "\n")
        (LEVELS / f"{self.name}.views").write_text("# name x y z yaw pitch (feet, degrees)\n" + "\n".join(self.views) + "\n")
        print(f"{self.name}: {len(self.H)} terrain cells, {len(self.objs)} objects")
        for w in self.warn:
            print("  WARNING not on land:", w)


# ============================================================================ shared vegetation

def oak(name="oak", height=1.0):
    """A broad tree: a thick bark trunk with two branches, a canopy of stacked leaf blocks (about 7 m)."""
    m = Model(name, {"bark": "bark", "leaves": "leaves"})
    s = height
    m.cube("trunk", [-6, 0, -6], [6, 64 * s, 6], "bark")
    m.cube("branch_a", [0, 48 * s, -3], [30, 54 * s, 3], "bark", rot=[0, 0, 25], origin=[0, 48 * s, 0])
    m.cube("branch_b", [-26, 54 * s, -3], [0, 60 * s, 3], "bark", rot=[0, 30, -20], origin=[0, 54 * s, 0])
    m.cube("crown_low", [-44, 62 * s, -40], [44, 86 * s, 40], "leaves")
    m.cube("crown_mid", [-34, 86 * s, -36], [36, 104 * s, 34], "leaves")
    m.cube("crown_top", [-20, 104 * s, -22], [22, 116 * s, 20], "leaves")
    m.cube("crown_side_a", [24, 58 * s, -16], [52, 80 * s, 14], "leaves")
    m.cube("crown_side_b", [-52, 66 * s, -10], [-30, 84 * s, 20], "leaves")
    return m.save()


def pine(name="pine"):
    """A tall pine: a bark trunk, four leaf tiers getting smaller (about 9 m)."""
    m = Model(name, {"bark": "bark", "leaves": "leaves"})
    m.cube("trunk", [-4, 0, -4], [4, 120, 4], "bark")
    for i, (r, y0) in enumerate([(36, 32), (28, 60), (20, 86), (11, 110)]):
        m.cube(f"tier_{i}", [-r, y0, -r], [r, y0 + 22, r], "leaves")
        m.cube(f"tier_{i}_x", [-r * 0.7, y0 - 3, -r * 0.7], [r * 0.7, y0 + 25, r * 0.7], "leaves", rot=[0, 45, 0])
    return m.save()


def bush(name="bush"):
    """A leaf bush (about 2 m wide, 1.2 m high): cover you can't see through."""
    m = Model(name, {"leaves": "leaves"})
    m.cube("a", [-16, 0, -12], [16, 18, 12], "leaves")
    m.cube("b", [-10, 6, -14], [12, 20, 10], "leaves", rot=[0, 35, 0])
    return m.save()


def log(name="log"):
    """A fallen trunk (6 m) with a broken branch."""
    m = Model(name, {"bark": "bark", "wood": "wood"})
    m.cube("trunk", [-48, 0, -7], [48, 13, 6], "bark")
    m.cube("end_a", [-49, 1, -6], [-47, 12, 5], "wood")
    m.cube("end_b", [47, 1, -6], [49, 12, 5], "wood")
    m.cube("branch", [10, 8, 0], [34, 13, 5], "bark", rot=[0, -35, 20], origin=[10, 10, 2])
    return m.save()
