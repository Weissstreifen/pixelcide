#!/usr/bin/env python3
"""The 9-slice UI art in the Weissstreifen look (../weissstreifen_design): flat fills, a 1 art px outline with open
corners and a hard drop shadow (2 right 1 down + 1 right 2 down), like stock_heatmap's drawFrame.

Writes assets/ui/*.png at PX texels per art pixel (the game draws UI 1:1, so PX is the on-screen art pixel at the
1600x900 base size). The theme (assets/ui/theme.tres, made by scripts/dev/make_theme.gd) slices them with
texture margins of SLICE art px. Redraw the PNGs by hand if you like: keep the margins (2 art px left / top,
3 right / bottom) and the size.

    python3 tools/make_ui.py
"""
import json
import os

from PIL import Image

PX = 3
ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "assets", "ui")
C = {k: tuple(int(v[i:i + 2], 16) for i in (1, 3, 5)) + (255,) for k, v in
     json.load(open(os.path.join(OUT, "palette.json"))).items()}
C["accent-hi"] = (0xff, 0xc9, 0x5a, 255)
N = 6            # fill size of a 9-slice source (art px); the canvas is N + 3 (outline left/top, outline + shadow)


def canvas(w, h):
    return [[None] * w for _ in range(h)]


def rect(g, x, y, w, h, col):
    for yy in range(y, y + h):
        for xx in range(x, x + w):
            if 0 <= yy < len(g) and 0 <= xx < len(g[0]):
                g[yy][xx] = col


def framed(g, x, y, w, h, fill, shadow=True, line="outline"):
    """The box `fill` at x, y (w x h art px, the fill area) with its outline around it and the shadow."""
    if shadow:
        rect(g, x + 2, y + 1, w, h, C["shadow"])
        rect(g, x + 1, y + 2, w, h, C["shadow"])
    lc = C[line]
    rect(g, x - 1, y, 1, h, lc)
    rect(g, x + w, y, 1, h, lc)
    rect(g, x, y - 1, w, 1, lc)
    rect(g, x, y + h, w, 1, lc)
    if shadow:
        g[y + h][x + w] = C["outline"]   # the bottom-right corner, where the shadow starts (see the README)
    if fill is not None:
        rect(g, x, y, w, h, fill)


def save(g, name):
    h, w = len(g), len(g[0])
    img = Image.new("RGBA", (w * PX, h * PX), (0, 0, 0, 0))
    for y in range(h):
        for x in range(w):
            if g[y][x]:
                for dy in range(PX):
                    for dx in range(PX):
                        img.putpixel((x * PX + dx, y * PX + dy), g[y][x])
    img.save(os.path.join(OUT, name + ".png"))


def box(name, fill, pressed=False, line="outline"):
    g = canvas(N + 3, N + 3)
    if pressed:
        framed(g, 2, 2, N, N, fill, shadow=False, line=line)   # pressed into its shadow
    else:
        framed(g, 1, 1, N, N, fill, line=line)
    save(g, name)


# panels
box("panel", C["panel"])
box("inset", C["panel-lo"])
# buttons: panel, hover = panel-hi, pressed into the shadow
box("button", C["panel"])
box("button_hover", C["panel-hi"])
box("button_pressed", C["panel-hi"], pressed=True)
box("button_disabled", C["panel-lo"])
box("button_focus", None, line="s4")        # drawn over the button: a blue outline
# the accent button (Play, Join): amber with dark text
box("accent", C["s2"])
box("accent_hover", C["accent-hi"])
box("accent_pressed", C["accent-hi"], pressed=True)
# fields (LineEdit, slider track)
box("field", C["panel-lo"])
box("field_focus", C["panel-lo"], line="s4")

# check box: a 5 x 5 art px plate; on = amber, pressed in
for name, fill, pressed in [("check_off", C["panel-lo"], False), ("check_on", C["s2"], True),
                            ("check_off_hover", C["panel-hi"], False)]:
    g = canvas(8, 8)
    framed(g, 2 if pressed else 1, 2 if pressed else 1, 5, 5, fill, shadow=not pressed)
    save(g, name)
# radio (OptionButton menu items): the same plate
# slider grabber: 3 x 6 art px amber block
for name, fill in [("grabber", C["s2"]), ("grabber_hover", C["accent-hi"])]:
    g = canvas(6, 9)
    framed(g, 1, 1, 3, 6, fill)
    save(g, name)
# drop-down arrow: 5 x 3 art px
g = canvas(7, 5)
for row, (x0, x1) in enumerate([(1, 6), (2, 5), (3, 4)]):
    rect(g, x0, row + 1, x1 - x0, 1, C["ink"])
save(g, "arrow")
print("wrote", OUT)
