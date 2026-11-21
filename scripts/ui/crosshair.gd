class_name Crosshair
## The player's crosshair: shape, color, size, thickness, gap, outline. Personal, saved in
## user://settings.cfg [crosshair]; edited in the Esc menu (CrosshairEditor).

const STYLES := ["plus", "plus_dot", "x", "dot", "circle"]
const STYLE_NAMES := {"plus": "+", "plus_dot": "+ with dot", "x": "x", "dot": "dot", "circle": "circle"}
const CFG := "user://settings.cfg"

static var style := "plus_dot"
static var color := Color(1, 1, 1, 0.9)
static var size := 8.0        # length of the arms (px)
static var thickness := 2.0
static var gap := 4.0         # empty space in the middle (px)
static var outline := true
static var spread := true     # the gap opens with the weapon's spread
static var _loaded := false


static func load_settings() -> void:
	if _loaded:
		return
	_loaded = true
	var c := ConfigFile.new()
	if c.load(CFG) != OK:
		return
	style = str(c.get_value("crosshair", "style", style))
	if not style in STYLES:
		style = "plus_dot"
	color = c.get_value("crosshair", "color", color)
	size = float(c.get_value("crosshair", "size", size))
	thickness = float(c.get_value("crosshair", "thickness", thickness))
	gap = float(c.get_value("crosshair", "gap", gap))
	outline = bool(c.get_value("crosshair", "outline", outline))
	spread = bool(c.get_value("crosshair", "spread", spread))


static func save_settings() -> void:
	var c := ConfigFile.new()
	c.load(CFG)
	c.set_value("crosshair", "style", style)
	c.set_value("crosshair", "color", color)
	c.set_value("crosshair", "size", size)
	c.set_value("crosshair", "thickness", thickness)
	c.set_value("crosshair", "gap", gap)
	c.set_value("crosshair", "outline", outline)
	c.set_value("crosshair", "spread", spread)
	c.save(CFG)


## Draws the crosshair on `ci` around `c`; `extra_gap` is the spread opening (px).
static func draw(ci: CanvasItem, c: Vector2, extra_gap := 0.0) -> void:
	load_settings()
	var g := gap + (extra_gap if spread else 0.0)
	var t := thickness
	var o := Color(0, 0, 0, color.a) if outline else Color.TRANSPARENT
	match style:
		"plus", "plus_dot":
			for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
				_line(ci, c + d * g, c + d * (g + size), t, o)
			if style == "plus_dot":
				_dot(ci, c, t, o)
		"x":
			for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
				var n: Vector2 = d.normalized()
				_line(ci, c + n * g, c + n * (g + size), t, o)
		"dot":
			_dot(ci, c, maxf(t, 2.0) + size * 0.25, o)
		"circle":
			var r := g + size * 0.5
			if outline:
				ci.draw_arc(c, r, 0, TAU, 48, o, t + 2.0, true)
			ci.draw_arc(c, r, 0, TAU, 48, color, t, true)
			_dot(ci, c, t, o)


static func _line(ci: CanvasItem, a: Vector2, b: Vector2, t: float, o: Color) -> void:
	if o.a > 0.0:
		var d := (b - a).normalized()
		ci.draw_line(a - d, b + d, o, t + 2.0)
	ci.draw_line(a, b, color, t)


static func _dot(ci: CanvasItem, c: Vector2, t: float, o: Color) -> void:
	var s := Vector2(t, t)
	if o.a > 0.0:
		ci.draw_rect(Rect2(c - s * 0.5 - Vector2.ONE, s + Vector2(2, 2)), o)
	ci.draw_rect(Rect2(c - s * 0.5, s), color)
