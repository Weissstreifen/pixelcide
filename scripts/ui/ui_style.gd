class_name UiStyle
## The Weissstreifen look (../weissstreifen_design): warm charcoal canvas, the eight vibrant series colors as
## flat accents, Monocraft, 1 art px outlines with open corners and a hard drop shadow.
## The Godot theme is assets/ui/theme.tres (project setting gui/theme/custom), made by scripts/dev/make_theme.gd
## from the 9-slice PNGs of tools/make_ui.py. This file has the colors and sizes for code that draws by hand.

const PX := 3                      # one art pixel on screen at the 1600x900 base size
const BG := Color("34302f")        # the canvas: flat, always
const PANEL := Color("292524")
const PANEL_HI := Color("433d3b")
const PANEL_LO := Color("1f1c1b")
const GRID := Color("4a4341")
const INK := Color("f4f4f8")
const DIM := Color("bdb3aa")
const OUTLINE := Color("1a1514")
const SHADOW := Color("0e0b0a")
const HIGHLIGHT := Color("ffd23f")
const S := [Color("ff4d6d"), Color("ffb627"), Color("3ddc84"), Color("2fb8ff"),
	Color("a66cff"), Color("ff7b29"), Color("29e0d0"), Color("ff5ec4")]   # s1 red .. s8 pink
const ACCENT := Color("ffb627")    # s2 amber

## Monocraft draws whole pixels at multiples of 9 (one font pixel = size / 9).
const FONT_SMALL := 18
const FONT_BODY := 18
const FONT_H2 := 27
const FONT_H1 := 36
const FONT_TITLE := 72


## A heading: accent color, outline and the hard shadow.
static func heading(text: String, size := FONT_H1, color := ACCENT) -> Label:
	var l := Label.new()
	l.text = text
	style_heading(l, size, color)
	return l


static func style_heading(l: Label, size := FONT_H1, color := ACCENT) -> void:
	var fpx := maxi(1, size / 9)   # one font pixel
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", OUTLINE)
	l.add_theme_constant_override("outline_size", fpx * 2)
	l.add_theme_color_override("font_shadow_color", SHADOW)
	l.add_theme_constant_override("shadow_offset_x", fpx)   # the hard shadow: one font pixel right and down
	l.add_theme_constant_override("shadow_offset_y", fpx)
	l.add_theme_constant_override("shadow_outline_size", fpx * 2)


## Text over the game (HUD, kill feed, callouts, replay titles): Monocraft at `size` (snapped to a multiple of 9,
## where its pixels are whole), the dark outline (1 font pixel) and the hard shadow (1 font pixel right and down).
## Works for Label and RichTextLabel.
static func text(c: Control, size: int) -> void:
	size = snap_size(size)
	var fpx := size / 9
	if c is RichTextLabel:
		for k in ["normal_font_size", "bold_font_size", "italics_font_size", "bold_italics_font_size", "mono_font_size"]:
			c.add_theme_font_size_override(k, size)
	else:
		c.add_theme_font_size_override("font_size", size)
	c.add_theme_constant_override("outline_size", fpx * 2)
	c.add_theme_color_override("font_outline_color", OUTLINE)
	c.add_theme_color_override("font_shadow_color", SHADOW)
	c.add_theme_constant_override("shadow_offset_x", fpx)
	c.add_theme_constant_override("shadow_offset_y", fpx)
	c.add_theme_constant_override("shadow_outline_size", fpx * 2)


## The nearest Monocraft size with whole pixels (a multiple of 9, at least 18).
static func snap_size(size: int) -> int:
	return maxi(18, int(round(size / 9.0)) * 9)


## "PAPER ARENA" in all eight colors, one per letter (the .rainbow title of the style guide).
static func rainbow(text: String, size := FONT_TITLE) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	var k := 0
	for ch in text:
		var l := Label.new()
		l.text = ch
		style_heading(l, size, S[k % S.size()] if ch != " " else INK)
		row.add_child(l)
		if ch != " ":
			k += 1
	return row


## A full-screen flat canvas behind a menu.
static func canvas() -> ColorRect:
	var bg := ColorRect.new()
	bg.color = BG
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bg


## A framed panel (9-slice) with `pad` px inside.
static func panel(pad := 18) -> PanelContainer:
	var p := PanelContainer.new()
	var sb: StyleBox = p.get_theme_stylebox("panel").duplicate()
	sb.content_margin_left = pad + 2 * PX
	sb.content_margin_top = pad + 2 * PX
	sb.content_margin_right = pad + 3 * PX
	sb.content_margin_bottom = pad + 3 * PX
	p.add_theme_stylebox_override("panel", sb)
	return p


## The quiet caption above a field.
static func caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.theme_type_variation = "Caption"
	return l
