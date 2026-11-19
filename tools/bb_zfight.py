#!/usr/bin/env python3
"""Fixes z-fighting in a Blockbench model (.bbmodel): cubes whose top (or bottom) faces lie in the same
plane and overlap seen from above flicker in the game. This moves them apart by a tiny step (default
1/16 of a Blockbench unit per cube = 4 mm), alternating, so neighbors never share a plane. Tops move down,
bottoms up, so nothing gets bigger and walkable surfaces change by millimeters.

Typical cause: round shapes made of several turned boxes (octagon rings, a square + the same square turned
45 degrees), or a floor that ends exactly where another one starts.

    tools/bb_zfight.py assets/models/lighthouse.bbmodel            # fixes the file in place
    tools/bb_zfight.py model.bbmodel --check                         # only lists what overlaps
"""
import argparse, json, math, sys

STEP = 1.0 / 16.0   # Blockbench units (16 units = 1 m): 1/16 unit = ~4 mm


def footprint(e):
    """Rectangle of the cube seen from above, as an axis-aligned box of its (rotated) corners."""
    f, t = e["from"], e["to"]
    ox, oy, oz = e.get("origin", [0, 0, 0])
    ry = math.radians((e.get("rotation") or [0, 0, 0])[1])
    xs, zs = [], []
    for x in (f[0], t[0]):
        for z in (f[2], t[2]):
            dx, dz = x - ox, z - oz
            # rotation around Y (Blockbench / Godot: x' = x cos + z sin, z' = -x sin + z cos)
            xs.append(ox + dx * math.cos(ry) + dz * math.sin(ry))
            zs.append(oz - dx * math.sin(ry) + dz * math.cos(ry))
    return min(xs), max(xs), min(zs), max(zs)


def overlap(a, b, eps=0.01):
    return a[0] < b[1] - eps and b[0] < a[1] - eps and a[2] < b[3] - eps and b[2] < a[3] - eps


def tilted(e):
    r = e.get("rotation") or [0, 0, 0]
    return abs(r[0]) > 0.01 or abs(r[2]) > 0.01


def covered(e, side, y, cubes):
    """A top face with a cube standing on it (or a bottom face resting on one) is inside the model:
    moving it would open a gap, and nobody sees it anyway."""
    fp = footprint(e)
    for o in cubes:
        if o is e:
            continue
        oy = o["from"][1] if side == "top" else o["to"][1]
        if abs(oy - y) < 0.01 and overlap(fp, footprint(o)):
            return True
    return False


def fix(model, check_only):
    cubes = [e for e in model.get("elements", []) if e.get("type", "cube") == "cube" and not tilted(e)]
    if not cubes:
        return 0
    ground = min(e["from"][1] for e in cubes)   # bottoms down there stand on the ground: nobody sees them
    changed = 0
    for side in ("top", "bottom"):
        k = 1 if side == "top" else 0
        groups = {}
        for e in cubes:
            y = e["to" if k else "from"][1]
            if side == "bottom" and abs(y - ground) < 0.01:
                continue
            if not covered(e, side, y, cubes):
                groups.setdefault(round(y, 3), []).append(e)
        for y, group in groups.items():
            if len(group) < 2:
                continue
            fps = [footprint(e) for e in group]
            # cubes in this plane that overlap at least one other one, in a stable order (by angle round the middle)
            clash = [i for i in range(len(group)) if any(j != i and overlap(fps[i], fps[j]) for j in range(len(group)))]
            if not clash:
                continue
            cx = sum((fps[i][0] + fps[i][1]) / 2 for i in clash) / len(clash)
            cz = sum((fps[i][2] + fps[i][3]) / 2 for i in clash) / len(clash)
            clash.sort(key=lambda i: math.atan2((fps[i][2] + fps[i][3]) / 2 - cz, (fps[i][0] + fps[i][1]) / 2 - cx))
            for n, i in enumerate(clash):
                e = group[i]
                d = (n % 3) * STEP
                if check_only:
                    print("%s face at y %.3f: %s overlaps" % (side, y, e.get("name", "?")))
                    continue
                if d == 0:
                    continue
                if k:
                    e["to"][1] = round(e["to"][1] - d, 4)
                else:
                    e["from"][1] = round(e["from"][1] + d, 4)
                changed += 1
    return changed


if __name__ == "__main__":
    a = argparse.ArgumentParser()
    a.add_argument("model")
    a.add_argument("--check", action="store_true")
    args = a.parse_args()
    model = json.load(open(args.model))
    n = fix(model, args.check)
    if not args.check:
        for rounds in range(5):   # moving faces can line some up again: repeat until nothing overlaps
            more = fix(model, False)
            n += more
            if more == 0:
                break
        json.dump(model, open(args.model, "w"), indent=1)
        print("moved %d faces in %s" % (n, args.model))
