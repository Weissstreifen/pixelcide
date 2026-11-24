class_name EditorLayerView
extends Control
## The main view of the level editor: one layer of the grid seen from above, like a map in Tiled.
## The layer below shows through dimmed, so you see what you are building on (3D printer style).
## Ramps are shaded from dark (low edge) to light (high edge). Objects standing in this layer show
## as their sprites; models show the outline of their part in this layer.
##
## Mouse: left = use the tool, right = erase (brush / rectangle), middle drag or space + drag = pan,
## wheel = zoom at the cursor, Ctrl + wheel = layer up / down.

signal hovered(cell: Vector3i)

var editor: LevelEditor
var zoom := 24.0          # pixels per meter
var pan := Vector2(40, 40)
var hover := Vector3i(-9999, 0, 0)
var _panning := false
var _space := false
var _painting := 0        # 0 none, 1 paint, -1 erase
var _drag_start := Vector3i.ZERO
var _dragging_rect := false
var _move_obj := -1
var _font: Font


func _ready() -> void:
	focus_mode = Control.FOCUS_ALL
	clip_contents = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	_font = get_theme_default_font()


func world_to_screen(p: Vector2) -> Vector2:
	var d: LevelData = editor.data
	return pan + (p - Vector2(d.origin.x, d.origin.z)) * zoom


func screen_to_cell(sp: Vector2) -> Vector3i:
	var d: LevelData = editor.data
	var w := (sp - pan) / zoom
	return Vector3i(floori(w.x / d.cell_w), editor.layer, floori(w.y / d.cell_w))


func screen_to_world(sp: Vector2) -> Vector2:
	var d: LevelData = editor.data
	return (sp - pan) / zoom + Vector2(d.origin.x, d.origin.z)


func center_on(d: LevelData) -> void:
	var b := d.used_bounds()
	var lo := Vector2(0, 0)
	var hi := Vector2(d.sx, d.sz) * d.cell_w
	if not b.is_empty():
		lo = Vector2(b[0].x, b[0].z) * d.cell_w
		hi = Vector2(b[1].x + 1, b[1].z + 1) * d.cell_w
	var s := size if size.x > 10 else Vector2(900, 700)
	zoom = clampf(minf(s.x / (hi.x - lo.x + 4), s.y / (hi.y - lo.y + 4)), 2.0, 64.0)
	pan = s * 0.5 - (lo + hi) * 0.5 * zoom
	queue_redraw()


# --------------------------------------------------------------------------- drawing

## Tells the 3D view where we are looking.
func _sync_preview() -> void:
	var d: LevelData = editor.data
	var c := screen_to_world(size * 0.5)
	editor.preview.follow(Vector3(c.x, d.layer_y(editor.layer), c.y), size.x / zoom)


func _draw() -> void:
	var d: LevelData = editor.data
	if d == null:
		return
	_sync_preview()
	draw_rect(Rect2(Vector2.ZERO, size), Color("161b33"))
	var cw := d.cell_w * zoom
	var y := editor.layer
	# visible cell range
	var a := screen_to_cell(Vector2.ZERO)
	var b := screen_to_cell(size)
	var x0 := maxi(0, a.x)
	var z0 := maxi(0, a.z)
	var x1 := mini(d.sx - 1, b.x)
	var z1 := mini(d.sz - 1, b.z)
	# level area
	draw_rect(Rect2(pan, Vector2(d.sx, d.sz) * cw), Color("1d2b53"))
	var air := 46
	var deep := editor.show_below
	for z in range(z0, z1 + 1):
		for x in range(x0, x1 + 1):
			var r := Rect2(pan + Vector2(x, z) * cw, Vector2(cw, cw))
			var c := d.cells[(y * d.sz + z) * d.sx + x] if y < d.sy else air
			if c != air:
				_draw_cell(d, char(c), x, z, r, 1.0)
				continue
			# what is below: the closest solid cell under this one, dimmed by depth
			for k in range(1, deep + 1):
				var yy := y - k
				if yy < 0:
					break
				var cb := d.cells[(yy * d.sz + z) * d.sx + x]
				if cb != air:
					_draw_cell(d, char(cb), x, z, r, 0.55 - 0.1 * (k - 1))
					break
	# grid
	if cw >= 6.0:
		var gc := Color(1, 1, 1, 0.07)
		var gc8 := Color(1, 1, 1, 0.16)
		for x in range(x0, x1 + 2):
			var sx := pan.x + x * cw
			draw_line(Vector2(sx, pan.y + z0 * cw), Vector2(sx, pan.y + (z1 + 1) * cw), gc8 if x % 8 == 0 else gc)
		for z in range(z0, z1 + 2):
			var sz := pan.y + z * cw
			draw_line(Vector2(pan.x + x0 * cw, sz), Vector2(pan.x + (x1 + 1) * cw, sz), gc8 if z % 8 == 0 else gc)
	draw_rect(Rect2(pan, Vector2(d.sx, d.sz) * cw), Color(1, 1, 1, 0.35), false, 1.0)
	_draw_models(d)
	_draw_objects(d)
	_draw_nav(d)
	_draw_tool_preview(d, cw)


func _draw_cell(d: LevelData, ch: String, x: int, z: int, r: Rect2, bright: float) -> void:
	var tile: Dictionary = d.palette.get(ch, {"surface": "stone", "shape": "block"})
	var tex := Tiles.texture("surface_" + tile.surface) if Tiles.exists("surface_" + tile.surface) else Tiles.texture("surface_stone")
	var tw := tex.get_width()
	var th := tex.get_height()
	var px := 8.0 * d.cell_w
	var src := Rect2(fposmod(x * px, tw), fposmod(z * px, th), minf(px, tw), minf(px, th))
	draw_texture_rect_region(tex, r, src, Color(bright, bright, bright * 1.05))
	if tile.shape != "block":
		# ramp: dark at the low edge, clear at the high edge
		var low := Color(0, 0, 0, 0.55)
		var high := Color(1, 1, 1, 0.12)
		var p := [r.position, r.position + Vector2(r.size.x, 0), r.end, r.position + Vector2(0, r.size.y)]
		var cols: Array
		match tile.shape:
			"ramp_e": cols = [low, high, high, low]
			"ramp_w": cols = [high, low, low, high]
			"ramp_n": cols = [high, high, low, low]
			_: cols = [low, low, high, high]   # ramp_s
		draw_polygon(PackedVector2Array(p), PackedColorArray(cols))


## Objects whose feet are inside this layer's air space (they stand on the layer below).
func _in_layer(d: LevelData, pos_y: float) -> bool:
	var ly := d.layer_y(editor.layer)
	return pos_y >= ly - 0.01 and pos_y < ly + d.cell_h - 0.01


func _draw_objects(d: LevelData) -> void:
	var i := -1
	for o in d.objects:
		i += 1
		if o.kind == "raw" or o.kind == "model" or not _in_layer(d, o.pos.y):
			continue
		var sp := world_to_screen(Vector2(o.pos.x, o.pos.z))
		var sel: bool = i in editor.selected_objects
		var s := clampf(zoom * 0.9, 10.0, 48.0)
		match o.kind:
			"spawn", "dummy":
				var team := int(o.get("team", 0))
				var col: int = LevelData.SPAWN_COLORS[clampi(team, 0, 2)] if o.kind == "spawn" else 8
				var tex := Tiles.texture("char_front")
				# tinted with the spawn's team color (green any, red team 1, blue team 2; dummies grey)
				var tint := Color.WHITE.lerp(Tiles.TEAM_COLORS[col], 0.6)
				draw_texture_rect_region(tex, Rect2(sp - Vector2(s * 0.25, s * 0.5), Vector2(s * 0.5, s)), Rect2(0, 0, 8, 16), tint)
				if o.kind == "spawn" and team != 0:   # the team number next to it
					draw_string(get_theme_default_font(), sp + Vector2(s * 0.3, -s * 0.2), str(team),
						HORIZONTAL_ALIGNMENT_LEFT, -1, int(clampf(s * 0.5, 10, 24)), Tiles.TEAM_COLORS[col])
				var dir := Vector2(-sin(deg_to_rad(o.yaw)), -cos(deg_to_rad(o.yaw)))
				draw_line(sp, sp + dir * s * 0.7, Color("ffec27"), 2.0)
			"pickup":
				var name: String = "pickup_" + o.item.substr(7) if o.item.begins_with("weapon:") else o.item
				var tex := Tiles.texture(name)
				var ar := float(tex.get_width()) / tex.get_height()
				draw_texture_rect(tex, Rect2(sp - Vector2(s * 0.5 * ar, s * 0.5), Vector2(s * ar, s)), false)
			"pad":
				var r := Rect2(world_to_screen(Vector2(o.pos.x - o.size.x * 0.5, o.pos.z - o.size.y * 0.5)), o.size * zoom)
				draw_texture_rect(Tiles.texture("surface_pad"), r, true)
				var hv := Vector2(o.vel.x, o.vel.z)
				if hv.length() > 0.1:
					draw_line(sp, sp + hv.normalized() * s, Color("ffec27"), 2.0)
			"waypoint":
				draw_circle(sp, maxf(3.0, zoom * 0.15), Color("83769c"))
			"teleporter":
				var r := maxf(6.0, zoom * 0.8)
				draw_texture_rect(Tiles.texture("teleporter"), Rect2(sp - Vector2(r, r), Vector2(r, r) * 2), false)
				var dir := Vector2(-sin(deg_to_rad(o.yaw)), -cos(deg_to_rad(o.yaw)))
				draw_line(sp + dir * r, sp + dir * r * 1.6, Color("29adff"), 2.0)
				draw_string(_font, sp + Vector2(-30, -r - 4), "%s > %s" % [o.name, o.target if o.target != "" else "-"],
					HORIZONTAL_ALIGNMENT_CENTER, 60, 11, Color("29adff"))
				if sel and o.target != "":
					for other in d.objects:
						if other.kind == "teleporter" and other.name == o.target:
							draw_dashed_line(sp, world_to_screen(Vector2(other.pos.x, other.pos.z)), Color(0.16, 0.68, 1, 0.7), 2.0, 8.0)
			"sign":
				draw_string(_font, sp + Vector2(-20, 5), str(o.text), HORIZONTAL_ALIGNMENT_CENTER, 40, 12, Color("ffec27"))
		if sel:
			draw_rect(Rect2(sp - Vector2(s, s) * 0.6, Vector2(s, s) * 1.2), Color("29adff"), false, 2.0)


func _draw_models(d: LevelData) -> void:
	var ly := d.layer_y(editor.layer)
	var i := -1
	for o in d.objects:
		i += 1
		if o.kind != "model":
			continue
		var m := BBModel.load_model(BBModel.DIR + o.file)
		if m == null:
			continue
		var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(o.yaw)).scaled(Vector3.ONE * o.scale), o.pos)
		var sel: bool = i in editor.selected_objects
		var any := false
		for bx in m.boxes:
			var bxf: Transform3D = xf * bx[0]
			var half: Vector3 = bx[1] * 0.5
			# vertical extent of this box in the world
			var ext := absf(bxf.basis.y.y) * half.y + absf(bxf.basis.x.y) * half.x + absf(bxf.basis.z.y) * half.z
			if bxf.origin.y + ext < ly or bxf.origin.y - ext > ly + d.cell_h:
				continue
			any = true
			var pts := PackedVector2Array()
			for c in [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1), Vector3(-1, 0, -1)]:
				var p: Vector3 = bxf * (c * half)
				pts.append(world_to_screen(Vector2(p.x, p.z)))
			draw_colored_polygon(pts.slice(0, 4), Color(0.5, 0.85, 1.0, 0.25))
			draw_polyline(pts, Color("29adff") if sel else Color(0.6, 0.9, 1.0, 0.8), 2.0 if sel else 1.0)
		var sp := world_to_screen(Vector2(o.pos.x, o.pos.z))
		if any or _in_layer(d, o.pos.y):
			draw_string(_font, sp + Vector2(4, -4), o.file.get_basename(), HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color(0.7, 0.9, 1.0))
			draw_circle(sp, 3.0, Color("29adff"))


func _draw_nav(d: LevelData) -> void:
	if not editor.show_nav or editor.nav == null:
		return
	var nav: NavGraph = editor.nav
	var ly := d.layer_y(editor.layer)
	for i in nav.points.size():
		var p := nav.points[i]
		if absf(p.y - ly) > 0.3:
			continue
		var sp := world_to_screen(Vector2(p.x, p.z))
		draw_circle(sp, 3.0, Color("00e436"))
		if editor.show_nav_links:
			for l in nav.links[i]:
				var q := nav.points[l[0]]
				var col: Color = {"walk": Color(0, 0.9, 0.2, 0.35), "jump": Color(1, 0.64, 0, 0.6),
					"duck": Color(1, 0.47, 0.66, 0.6), "pad": Color(0.16, 0.68, 1, 0.6),
					"drop": Color(0.5, 0.5, 0.5, 0.25)}.get(l[1], Color.WHITE)
				draw_line(sp, world_to_screen(Vector2(q.x, q.z)), col, 1.0)


func _draw_tool_preview(d: LevelData, cw: float) -> void:
	if hover.x < -9000:
		return
	var tool: String = editor.tool
	if _dragging_rect and (tool == "rect" or tool == "select"):
		var r := _rect_cells(_drag_start, hover)
		var col := Color(1, 1, 1, 0.15) if tool == "rect" else Color(0.16, 0.68, 1, 0.15)
		draw_rect(Rect2(pan + Vector2(r.position) * cw, Vector2(r.size) * cw), col)
		draw_rect(Rect2(pan + Vector2(r.position) * cw, Vector2(r.size) * cw), Color(1, 1, 1, 0.8), false, 1.0)
	elif tool in ["brush", "rect", "fill", "pick"]:
		draw_rect(Rect2(pan + Vector2(hover.x, hover.z) * cw, Vector2(cw, cw)), Color(1, 1, 1, 0.8), false, 2.0)
	if editor.selection_rect.size != Vector2i.ZERO:
		var r: Rect2i = editor.selection_rect
		draw_rect(Rect2(pan + Vector2(r.position) * cw, Vector2(r.size) * cw), Color("29adff"), false, 2.0)


static func _rect_cells(a: Vector3i, b: Vector3i) -> Rect2i:
	var lo := Vector2i(mini(a.x, b.x), mini(a.z, b.z))
	var hi := Vector2i(maxi(a.x, b.x), maxi(a.z, b.z))
	return Rect2i(lo, hi - lo + Vector2i.ONE)


# --------------------------------------------------------------------------- input

func _gui_input(event: InputEvent) -> void:
	if editor.data == null:
		return
	if event is InputEventMouseMotion:
		if _panning:
			pan += event.relative
			queue_redraw()
			return
		var c := screen_to_cell(event.position)
		if c != hover:
			hover = c
			hovered.emit(c)
			queue_redraw()
		if _painting != 0 and editor.tool == "brush":
			editor.paint_cell(c, _painting < 0)
		elif _move_obj >= 0:
			editor.move_object_to(_move_obj, screen_to_world(event.position), Input.is_key_pressed(KEY_ALT))
	elif event is InputEventMouseButton:
		grab_focus()
		var mb: InputEventMouseButton = event
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if not mb.pressed:
				return
			var up := mb.button_index == MOUSE_BUTTON_WHEEL_UP
			if mb.ctrl_pressed:
				editor.set_layer(editor.layer + (1 if up else -1))
			else:
				var before := screen_to_world(mb.position)
				zoom = clampf(zoom * (1.15 if up else 1.0 / 1.15), 2.0, 96.0)
				pan += (world_to_screen(before) - mb.position) * -1.0
				queue_redraw()
			accept_event()
			return
		if mb.button_index == MOUSE_BUTTON_MIDDLE or (mb.button_index == MOUSE_BUTTON_LEFT and _space):
			_panning = mb.pressed
			return
		var c := screen_to_cell(mb.position)
		if mb.button_index == MOUSE_BUTTON_LEFT or mb.button_index == MOUSE_BUTTON_RIGHT:
			var erase := mb.button_index == MOUSE_BUTTON_RIGHT
			if mb.pressed:
				_press(c, erase, mb)
			else:
				_release(c, erase)
		accept_event()


func _press(c: Vector3i, erase: bool, mb: InputEventMouseButton) -> void:
	match editor.tool:
		"brush":
			editor.begin_stroke()
			_painting = -1 if erase else 1
			editor.paint_cell(c, erase)
		"rect", "select":
			_drag_start = c
			_dragging_rect = true
			_painting = -1 if erase else 1
		"fill":
			editor.flood_fill(c, erase)
		"pick":
			editor.pick(c)
		"object":
			if erase:
				editor.delete_object_at(screen_to_world(mb.position), self)
			else:
				var hit: int = editor.object_at(screen_to_world(mb.position), self)
				if hit >= 0:
					# clicking one of several selected objects keeps the selection (drag them together)
					if mb.shift_pressed or not hit in editor.selected_objects:
						editor.select_object(hit, mb.shift_pressed)
					editor.begin_stroke()
					_move_obj = hit
				else:
					editor.place_object(screen_to_world(mb.position))


func _release(c: Vector3i, _erase: bool) -> void:
	if _dragging_rect:
		_dragging_rect = false
		var r := _rect_cells(_drag_start, c)
		if editor.tool == "rect":
			editor.fill_rect(r, _painting < 0)
		else:
			editor.selection_rect = r
	if _painting != 0 and editor.tool == "brush":
		editor.end_stroke()
	if _move_obj >= 0:
		editor.end_stroke()
	_move_obj = -1
	_painting = 0
	queue_redraw()


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.keycode == KEY_SPACE:
		_space = event.pressed
