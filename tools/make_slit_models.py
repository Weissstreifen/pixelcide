#!/usr/bin/env python3
"""Generates two Blockbench models with gaps you only fit through sideways (the paper body is 0.88 m wide
and 0.24 m thick): assets/models/slit_wall.bbmodel and assets/models/squeeze.bbmodel.
16 Blockbench units = 1 m. Textures 64 px = 8 m at 8 px per meter."""
import base64, io, json, uuid
from PIL import Image

PAL = {"0": (0, 0, 0), "1": (29, 43, 83), "5": (95, 87, 79), "6": (194, 195, 199), "a": (255, 236, 39), "d": (131, 118, 156)}
TILES = {
    "stone": ["55555556", "56555555", "55555555", "55556555", "65555555", "55555565", "55655555", "55555555"],
    "trim": ["aaaaaaaa", "a1a1a1a1", "1a1a1a1a", "aaaaaaaa", "55555555", "55555555", "55555555", "55555555"],
    "floor": ["dddddddd", "d666666d", "d6dddd6d", "d6d66d6d", "d6d66d6d", "d6dddd6d", "d666666d", "dddddddd"],
}
SIZE = 64

def tex(rows):
    im = Image.new("RGBA", (SIZE, SIZE))
    for y in range(SIZE):
        for x in range(SIZE):
            im.putpixel((x, y), PAL[rows[y % 8][x % 8]] + (255,))
    b = io.BytesIO(); im.save(b, "PNG")
    return "data:image/png;base64," + base64.b64encode(b.getvalue()).decode()

def model(name, cubes):
    names = list(TILES)
    elements = []
    for (cname, frm, to, t) in cubes:
        f = [round(v * 16, 3) for v in frm]; to_ = [round(v * 16, 3) for v in to]
        w, h, d = (to_[0] - f[0]) / 2, (to_[1] - f[1]) / 2, (to_[2] - f[2]) / 2
        uv = {"north": (w, h), "south": (w, h), "east": (d, h), "west": (d, h), "up": (w, d), "down": (w, d)}
        elements.append({"name": cname, "uuid": str(uuid.uuid4()), "type": "cube", "from": f, "to": to_, "origin": [0, 0, 0],
                         "faces": {k: {"uv": [0, 0, min(SIZE, max(1, a)), min(SIZE, max(1, b))], "texture": names.index(t)}
                                   for k, (a, b) in uv.items()}})
    return {"meta": {"format_version": "4.10", "model_format": "free", "box_uv": False}, "name": name,
            "resolution": {"width": SIZE, "height": SIZE}, "elements": elements,
            "outliner": [{"name": name, "uuid": str(uuid.uuid4()), "origin": [0, 0, 0], "children": [e["uuid"] for e in elements]}],
            "textures": [{"name": n + ".png", "width": SIZE, "height": SIZE, "uv_width": SIZE, "uv_height": SIZE,
                          "uuid": str(uuid.uuid4()), "source": tex(TILES[n])} for n in names]}

# --- slit wall: 12 m long along x (from 0), 3 m tall, 0.5 m thick; slits from x = 1.5 every 3 m
H, T = 3.0, 0.5
cubes = []
x = 0.0
for i, w in enumerate([0.3, 0.45, 0.6, 0.8]):
    left = 1.5 + i * 3.0 - w / 2
    cubes.append(("wall%d" % i, (x, 0, -T / 2), (left, H, T / 2), "stone"))
    x = left + w
cubes.append(("wall_end", (x, 0, -T / 2), (12.0, H, T / 2), "stone"))
cubes.append(("lintel", (0, H, -T / 2 - 0.05), (12.0, H + 0.3, T / 2 + 0.05), "trim"))
json.dump(model("slit_wall", cubes), open("assets/models/slit_wall.bbmodel", "w"), indent=1)

# --- squeeze: a 0.45 m corridor, 6 m along x, then 4 m along z, into a 3 x 3 m room with a roof
G = 0.45
cubes = [
    ("a_north", (0, 0, -G / 2 - 0.5), (6.0 + G / 2, 3, -G / 2), "stone"),     # first leg, along x
    ("a_south", (0, 0, G / 2), (6.0 - G / 2, 3, G / 2 + 0.5), "stone"),
    ("bend", (6.0 + G / 2, 0, -G / 2 - 0.5), (6.0 + G / 2 + 0.5, 3, 4.0), "stone"),
    ("b_west", (6.0 - G / 2 - 0.5, 0, G / 2), (6.0 - G / 2, 3, 4.0), "stone"),  # second leg, along z
    # room 3 x 3 m at the end of the second leg (z 4 .. 7), the corridor enters in its middle
    ("room_w1", (4.5, 0, 4.0), (6.0 - G / 2, 3, 4.5), "stone"),
    ("room_w2", (6.0 + G / 2, 0, 4.0), (7.5, 3, 4.5), "stone"),
    ("room_west", (4.5, 0, 4.5), (5.0, 3, 7.5), "stone"),
    ("room_east", (7.0, 0, 4.5), (7.5, 3, 7.5), "stone"),
    ("room_south", (4.5, 0, 7.0), (7.5, 3, 7.5), "stone"),
    ("room_roof", (4.5, 3, 4.0), (7.5, 3.3, 7.5), "trim"),
    ("room_floor", (5.0, 0, 4.5), (7.0, 0.05, 7.0), "floor"),
    ("roof_a", (0, 3, -G / 2 - 0.5), (6.0 + G / 2 + 0.5, 3.3, G / 2 + 0.5), "trim"),
]
json.dump(model("squeeze", cubes), open("assets/models/squeeze.bbmodel", "w"), indent=1)
print("written")
