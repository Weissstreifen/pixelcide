class_name LevelEditor
extends Control
## Paper Arena level editor: a tile map editor with layers. You build the level one layer at a time
## (like a 3D printer prints slices): paint blocks and ramps on the current layer, look at the 3D view
## to see the result, go one layer up, continue. Objects (spawns, pickups, pads, ...) and Blockbench
## models are placed on the layer they stand on.
##
## Keys: B brush, R rectangle, F fill, I pick, S select, O objects; Q / E turn the ramp (objects tool:
## turn the selected objects 90 degrees, Shift 15); arrows nudge selected objects, Shift+PgUp / PgDn move
## them a layer up / down, Ctrl+D duplicates them, Ctrl+C / Ctrl+V copy them (in the objects tool);
## PgUp / PgDn (or Ctrl + wheel) change the layer; Ctrl+Z / Ctrl+Y undo / redo; Ctrl+C / Ctrl+V copy and
## paste the selection (on the current layer, with all layers it spans); Del clears the selection or
## deletes the selected objects; Ctrl+S save; F5 play.

const TOOLS := [["brush", "Brush (B)"], ["rect", "Rectangle (R)"], ["fill", "Fill (F)"],
	["pick", "Pick (I)"], ["select", "Select (S)"], ["object", "Objects (O)"]]
const SHAPES := [["block", "Block"], ["ramp_n", "Ramp N"], ["ramp_e", "Ramp E"], ["ramp_s", "Ramp S"], ["ramp_w", "Ramp W"]]
const ITEMS := ["health", "ammo", "grenade", "weapon:rocket", "weapon:crossbow"]
const DUMMY_MODES := ["normal", "spin", "duck"]
const UNDO_MAX := 80

var data: LevelData
var path := ""
var dirty := false
var layer := 2
var tool := "brush"
var surface := "brick"
var shape := "block"
var brush_height := 1
var object_kind := "spawn"     # spawn spawn:<team> waypoint pad dummy sign pickup:<item> model:<file>
var selected_objects: Array[int] = []
var selection_rect := Rect2i()
var show_below := 3
var show_nav := false
var show_nav_links := false
var nav: NavGraph

var view: EditorLayerView
var preview: EditorPreview3D
var _status: Label
var _title: Label
var _layers: ItemList
var _props: VBoxContainer
var _surface_box: HFlowContainer
var _tool_buttons := {}
var _shape_buttons := {}
var _objects: ItemList
var _height_spin: SpinBox
var _open_dialog: FileDialog
var _save_dialog: FileDialog
var _undo: Array = []
var _redo: Array = []
var _stroke_open := false
var _pending_cells := {}
var _clipboard := {}
var _bake_thread: Thread
var _bake_started := 0
var _bake_output: Array = []
var _model_mtimes := {}
var _model_poll := 0.0


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_build_ui()
	var start := ""
	var args := OS.get_cmdline_user_args()
	var i := args.find("--edit")
	if i >= 0 and i + 1 < args.size():
		start = args[i + 1]
	if start == "":
		var cfg := ConfigFile.new()
		cfg.load("user://editor.cfg")
		start = cfg.get_value("editor", "last", "res://levels/arena_01.level")
	if start != "" and not start.begins_with("res://") and not start.is_absolute_path():
		start = "res://" + start
	if not open_level(start):
		new_level()
	var dev := args.find("--dev-script")
	if dev >= 0 and dev + 1 < args.size():
		add_child(load(args[dev + 1]).new())
	var shots := args.find("--editor-shots")
	if shots >= 0 and shots + 1 < args.size():
		_dev_shots(args[shots + 1])


# =========================================================================== UI

func _build_ui() -> void:
	var bg := ColorRect.new()
	bg.color = Color("10142a")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var root := VBoxContainer.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.add_theme_constant_override("separation", 0)
	add_child(root)

	# --- top bar
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 4)
	root.add_child(top)
	_btn(top, "New", new_level, "New empty level")
	_btn(top, "Open", func() -> void: _open_dialog.popup_centered_ratio(0.6), "Open a .level file")
	_btn(top, "Save", save, "Save (Ctrl+S)")
	_btn(top, "Save as", func() -> void: _save_dialog.popup_centered_ratio(0.6), "Save under a new name")
	top.add_child(VSeparator.new())
	_btn(top, "Undo", undo, "Ctrl+Z")
	_btn(top, "Redo", redo, "Ctrl+Y")
	top.add_child(VSeparator.new())
	_btn(top, "Play", play, "Save and play this level (F5)")
	_btn(top, "Bake nav", bake_nav, "Compute the bot routes (takes about a minute)")
	var nav_cb := CheckBox.new()
	nav_cb.text = "Nav points"
	nav_cb.toggled.connect(func(on: bool) -> void:
		show_nav = on
		view.queue_redraw())
	top.add_child(nav_cb)
	var links_cb := CheckBox.new()
	links_cb.text = "Nav links"
	links_cb.toggled.connect(func(on: bool) -> void:
		show_nav_links = on
		view.queue_redraw())
	top.add_child(links_cb)
	var below_label := Label.new()
	below_label.text = "  Show below:"
	top.add_child(below_label)
	var below := SpinBox.new()
	below.min_value = 0
	below.max_value = 12
	below.value = show_below
	below.tooltip_text = "How many layers below shine through (dimmed)"
	below.value_changed.connect(func(v: float) -> void:
		show_below = int(v)
		view.queue_redraw())
	top.add_child(below)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(spacer)
	_title = Label.new()
	_title.clip_text = true   # " *" when changed: never widens the top bar
	_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	top.add_child(_title)
	_btn(top, "Menu", func() -> void: get_tree().change_scene_to_file("res://scenes/menu.tscn"), "Back to the main menu")

	# --- main area
	var main := HSplitContainer.new()
	main.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(main)
	var left_scroll := ScrollContainer.new()
	left_scroll.custom_minimum_size = Vector2(250, 0)
	left_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	main.add_child(left_scroll)
	var left := VBoxContainer.new()
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left_scroll.add_child(left)
	_build_left(left)

	var center := HSplitContainer.new()
	center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	main.add_child(center)
	view = EditorLayerView.new()
	view.editor = self
	view.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	view.hovered.connect(_on_hover)
	center.add_child(view)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(440, 0)
	center.add_child(right)
	preview = EditorPreview3D.new()
	preview.editor = self
	preview.custom_minimum_size = Vector2(440, 330)
	right.add_child(preview)
	var cut := CheckBox.new()
	cut.text = "Cut away everything above the current layer"
	cut.toggled.connect(func(on: bool) -> void:
		preview.cut = on
		preview.set_layer(layer))
	right.add_child(cut)
	right.add_child(_heading("Layers"))
	var lrow := HBoxContainer.new()
	right.add_child(lrow)
	_btn(lrow, "Up", func() -> void: set_layer(layer + 1), "PgUp")
	_btn(lrow, "Down", func() -> void: set_layer(layer - 1), "PgDn")
	_btn(lrow, "Copy below", copy_layer_below, "Copy the layer below into this one")
	_btn(lrow, "Clear", clear_layer, "Empty the selected layers (Shift / Ctrl + click in the list selects several)")
	_btn(lrow, "Insert", insert_layer, "Insert an empty layer here (everything above moves up)")
	_btn(lrow, "Remove", remove_layer, "Remove this layer (everything above moves down)")
	_layers = ItemList.new()
	_layers.custom_minimum_size = Vector2(0, 150)
	_layers.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_layers.select_mode = ItemList.SELECT_MULTI   # Shift / Ctrl + click: several layers (Clear empties them all)
	_layers.item_selected.connect(func(idx: int) -> void: set_layer(data.sy - 1 - idx))
	_layers.multi_selected.connect(func(idx: int, on: bool) -> void:
		if on:
			set_layer(data.sy - 1 - idx))
	right.add_child(_layers)
	right.add_child(_heading("Properties"))
	var props_scroll := ScrollContainer.new()
	props_scroll.custom_minimum_size = Vector2(0, 200)
	props_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	props_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	right.add_child(props_scroll)
	_props = VBoxContainer.new()
	_props.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	props_scroll.add_child(_props)

	_status = Label.new()
	_status.add_theme_color_override("font_color", Color("c2c3c7"))
	# its text changes with every hover and scroll: clipped, it never widens (and so shakes) the layout
	_status.clip_text = true
	_status.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	root.add_child(_status)

	_open_dialog = _file_dialog(FileDialog.FILE_MODE_OPEN_FILE, func(p: String) -> void: open_level(p))
	_save_dialog = _file_dialog(FileDialog.FILE_MODE_SAVE_FILE, func(p: String) -> void: save_as(p))


func _build_left(left: VBoxContainer) -> void:
	left.add_child(_heading("Tool"))
	var tools := GridContainer.new()
	tools.columns = 2
	left.add_child(tools)
	for t in TOOLS:
		var b := _btn(tools, t[1], set_tool.bind(t[0]))
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_tool_buttons[t[0]] = b
	left.add_child(_heading("Shape  (Q / E turn ramps)"))
	var shapes := GridContainer.new()
	shapes.columns = 3
	left.add_child(shapes)
	for s in SHAPES:
		var b := _btn(shapes, s[1], set_shape.bind(s[0]), "Ramps rise toward the named side (N = up on the map)")
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		_shape_buttons[s[0]] = b
	var hrow := HBoxContainer.new()
	left.add_child(hrow)
	var hl := Label.new()
	hl.text = "Brush height (layers)"
	hl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hrow.add_child(hl)
	_height_spin = SpinBox.new()
	_height_spin.min_value = 1
	_height_spin.max_value = 60
	_height_spin.value = 1
	_height_spin.tooltip_text = "Paint this many layers at once, upward from the current one (walls)"
	_height_spin.value_changed.connect(func(v: float) -> void: brush_height = int(v))
	hrow.add_child(_height_spin)
	left.add_child(_heading("Surface"))
	_surface_box = HFlowContainer.new()
	left.add_child(_surface_box)
	_fill_surfaces()
	left.add_child(_heading("Objects"))
	_objects = ItemList.new()
	_objects.custom_minimum_size = Vector2(0, 260)
	_objects.item_selected.connect(_on_object_kind)
	left.add_child(_objects)
	_fill_objects()
	var hint := Label.new()
	hint.text = "Models: put .bbmodel files from\nBlockbench in assets/models/."
	hint.add_theme_color_override("font_color", Color("83769c"))
	left.add_child(hint)


func _fill_surfaces() -> void:
	for c in _surface_box.get_children():
		c.queue_free()
	for s in Tiles.surface_names():
		var b := Button.new()
		b.icon = Tiles.texture("surface_" + s)
		b.expand_icon = true
		b.custom_minimum_size = Vector2(44, 44)
		b.tooltip_text = s
		b.toggle_mode = true
		b.button_pressed = s == surface
		b.pressed.connect(set_surface.bind(s))
		b.set_meta("surface", s)
		_surface_box.add_child(b)


func _fill_objects() -> void:
	_objects.clear()
	for k in ["spawn", "spawn:1", "spawn:2", "waypoint", "pad", "teleporter", "dummy", "sign"]:
		_objects.add_item(LevelData.SPAWN_NAMES[int(k.substr(6))] if k.begins_with("spawn") else k.capitalize())
		_objects.set_item_metadata(_objects.item_count - 1, k)
	for it in ITEMS:
		_objects.add_item("Pickup: " + it)
		_objects.set_item_metadata(_objects.item_count - 1, "pickup:" + it)
	for m in BBModel.list():
		_objects.add_item("Model: " + m.get_basename())
		_objects.set_item_metadata(_objects.item_count - 1, "model:" + m)


func _btn(parent: Control, text: String, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _heading(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color("ffec27"))
	return l


func _file_dialog(mode: int, cb: Callable) -> FileDialog:
	var d := FileDialog.new()
	d.file_mode = mode
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.current_dir = ProjectSettings.globalize_path("res://levels")
	d.filters = PackedStringArray(["*.level ; Paper Arena levels"])
	d.file_selected.connect(cb)
	add_child(d)
	return d


# =========================================================================== state

func set_tool(t: String) -> void:
	tool = t
	for k in _tool_buttons:
		_tool_buttons[k].button_pressed = k == t
	if t != "select":
		selection_rect = Rect2i()
	view.queue_redraw()
	_update_status()


func set_shape(s: String) -> void:
	shape = s
	for k in _shape_buttons:
		_shape_buttons[k].button_pressed = k == s
	if tool not in ["brush", "rect", "fill"]:
		set_tool("brush")
	_update_status()


func set_surface(s: String) -> void:
	surface = s
	for b in _surface_box.get_children():
		b.button_pressed = b.get_meta("surface") == s
	if tool not in ["brush", "rect", "fill"]:
		set_tool("brush")
	_update_status()


func _on_object_kind(idx: int) -> void:
	object_kind = _objects.get_item_metadata(idx)
	set_tool("object")


func set_layer(y: int) -> void:
	if data == null:
		return
	if y >= data.sy:
		_snapshot()
		data.resize(data.sx, y + 1, data.sz)
		_refresh_layers()
	layer = clampi(y, 0, data.sy - 1)
	if not _layers.is_selected(data.sy - 1 - layer):   # a layer of a multi selection keeps the selection
		_layers.select(data.sy - 1 - layer)
	_layers.ensure_current_is_visible()
	preview.set_layer(layer)
	view.queue_redraw()
	_update_status()


func _refresh_layers() -> void:
	# keep a multi selection, unless layers were inserted / removed (then the old rows mean other layers)
	var picked := selected_layers() if _layers.item_count == data.sy else ([] as Array[int])
	_layers.clear()
	var air := 46
	for y in range(data.sy - 1, -1, -1):
		var n := 0
		var start := y * data.sz * data.sx
		for k in data.sz * data.sx:
			if data.cells[start + k] != air:
				n += 1
		_layers.add_item("Layer %d    y %s m    %s" % [y, LevelData._n(data.layer_y(y)), ("%d cells" % n) if n > 0 else "empty"])
	for y in picked:   # keep a multi selection
		if y < data.sy and y != layer:
			_layers.select(data.sy - 1 - y, false)
	if layer < data.sy:
		_layers.select(data.sy - 1 - layer, false)


## The layers selected in the list (the current one at least).
func selected_layers() -> Array[int]:
	var out: Array[int] = []
	if data == null:
		return out
	for idx in _layers.get_selected_items():
		var y := data.sy - 1 - idx
		if y >= 0 and y < data.sy:
			out.append(y)
	if out.is_empty():
		out.append(layer)
	return out


func _update_title() -> void:
	_title.text = "%s%s   %s  " % [data.level_name, " *" if dirty else "", path.get_file() if path != "" else "(not saved)"]


func _update_status() -> void:
	if data == null:
		return
	var h := view.hover if view else Vector3i(-9999, 0, 0)
	var where := ""
	if h.x > -9000:
		var w := data.cell_min(h.x, layer, h.z)
		where = "cell %d, %d   layer %d   world x %s z %s (floor y %s)" % [h.x, h.z, layer, LevelData._n(w.x), LevelData._n(w.z), LevelData._n(w.y)]
	var what := ""
	match tool:
		"brush", "rect", "fill":
			what = "%s %s%s" % [surface, shape.replace("_", " "), ("  x%d layers" % brush_height) if brush_height > 1 else ""]
		"object":
			what = object_kind + ("   (%d selected: drag / arrows move, Q E turn, Shift+PgUp/PgDn up/down, Ctrl+D duplicate, Ctrl+C/V copy)" % selected_objects.size() if not selected_objects.is_empty() else "   (click places, click an object selects, right click deletes)")
	_status.text = "  %s   |   %s   |   %s   |   left: use  right: erase  middle: pan  wheel: zoom  ctrl+wheel: layer" % [tool, what, where]


func _on_hover(c: Vector3i) -> void:
	preview.set_hover(c if data.in_bounds(c) else Vector3i(-9999, 0, 0), Vector3i(1, mini(brush_height, data.sy - layer), 1))
	_update_status()


# =========================================================================== files

func new_level() -> void:
	_set_data(LevelData.create(48, 16, 48, Vector3(-24, -0.5, -24)), "")
	var ch := data.tile_char("stone", "block")
	for z in data.sz:
		for x in data.sx:
			data.set_cell(x, 0, z, ch)
	data.objects.append({"kind": "spawn", "pos": data.cell_min(24, 1, 24) + Vector3(0.5, 0, 0.5), "yaw": 0.0})
	layer = 1
	_full_rebuild()


func open_level(p: String) -> bool:
	var d := LevelData.load_file(p)
	if d == null:
		return false
	_set_data(d, p)
	layer = _ground_layer(d)
	_full_rebuild()
	_remember(p)
	return true


## The layer players stand in: the one above the fullest layer (the ground).
func _ground_layer(d: LevelData) -> int:
	var best := 0
	var best_n := -1
	for y in d.sy:
		var n := 0
		var start := y * d.sz * d.sx
		for k in d.sz * d.sx:
			if d.cells[start + k] != 46:
				n += 1
		if n > best_n:
			best_n = n
			best = y
	return clampi(best + 1, 0, d.sy - 1)


func _set_data(d: LevelData, p: String) -> void:
	data = d
	path = p
	dirty = false
	_undo.clear()
	_redo.clear()
	selected_objects.clear()
	selection_rect = Rect2i()
	nav = NavGraph.load_for_level(p) if p != "" else null


func _full_rebuild() -> void:
	_refresh_layers()
	preview.rebuild_all(data)
	view.center_on(data)
	set_layer(layer)
	_refresh_props()
	_update_title()


func save() -> void:
	if path == "":
		_save_dialog.popup_centered_ratio(0.6)
		return
	save_as(path)


func save_as(p: String) -> void:
	if not p.ends_with(".level"):
		p += ".level"
	if data.save_file(p):
		path = p
		dirty = false
		_remember(p)
		_update_title()
		_toast("Saved " + p.get_file())


func _remember(p: String) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("editor", "last", p)
	cfg.save("user://editor.cfg")


func _toast(text: String) -> void:
	_status.text = "  " + text


# =========================================================================== undo

func _snapshot() -> void:
	_undo.append(_state())
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_redo.clear()
	dirty = true
	_update_title()


func _state() -> Array:
	return [data.cells.duplicate(), data.objects.duplicate(true), data.palette.duplicate(true),
		Vector3i(data.sx, data.sy, data.sz), data.origin, data.level_name]


func _restore(s: Array) -> void:
	var size: Vector3i = s[3]
	var resized: bool = size != Vector3i(data.sx, data.sy, data.sz) or s[4] != data.origin
	data.sx = size.x
	data.sy = size.y
	data.sz = size.z
	data.cells = s[0]
	data.objects = s[1]
	data.palette = s[2]
	data.origin = s[4]
	data.level_name = s[5]
	selected_objects.clear()
	if resized:
		_full_rebuild()
	else:
		_refresh_layers()
		preview.rebuild_all(data)
		set_layer(layer)
		_refresh_props()
	dirty = true
	_update_title()


func undo() -> void:
	if _undo.is_empty():
		return
	_redo.append(_state())
	_restore(_undo.pop_back())


func redo() -> void:
	if _redo.is_empty():
		return
	_undo.append(_state())
	_restore(_redo.pop_back())


func begin_stroke() -> void:
	if not _stroke_open:
		_snapshot()
		_stroke_open = true


func end_stroke() -> void:
	_stroke_open = false
	_refresh_layers()
	_refresh_props()


# =========================================================================== painting

func _tile() -> String:
	return data.tile_char(surface, shape)


func _put(x: int, y: int, z: int, ch: String) -> void:
	if not data.in_bounds(Vector3i(x, y, z)) or data.get_cell(x, y, z) == ch:
		return
	data.set_cell(x, y, z, ch)
	_pending_cells[Vector3i(x, y, z)] = true


func _ensure_height(top: int) -> void:
	if top >= data.sy:
		data.resize(data.sx, top + 1, data.sz)
		_refresh_layers()
		preview.rebuild_all(data)


func paint_cell(c: Vector3i, erase: bool) -> void:
	if c.x < 0 or c.z < 0 or c.x >= data.sx or c.z >= data.sz:
		return
	_ensure_height(layer + brush_height - 1)
	var ch := LevelData.AIR if erase else _tile()
	for k in brush_height:
		_put(c.x, layer + k, c.z, ch)


func fill_rect(r: Rect2i, erase: bool) -> void:
	_snapshot()
	_ensure_height(layer + brush_height - 1)
	var ch := LevelData.AIR if erase else _tile()
	for z in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			for k in brush_height:
				_put(x, layer + k, z, ch)
	_refresh_layers()


func flood_fill(c: Vector3i, erase: bool) -> void:
	if not data.in_bounds(c):
		return
	var from := data.get_cell(c.x, layer, c.z)
	var to := LevelData.AIR if erase else _tile()
	if from == to:
		return
	_snapshot()
	var todo := [Vector2i(c.x, c.z)]
	var n := 0
	while not todo.is_empty() and n < 200000:
		var p: Vector2i = todo.pop_back()
		if p.x < 0 or p.y < 0 or p.x >= data.sx or p.y >= data.sz or data.get_cell(p.x, layer, p.y) != from:
			continue
		_put(p.x, layer, p.y, to)
		n += 1
		todo.append_array([p + Vector2i(1, 0), p + Vector2i(-1, 0), p + Vector2i(0, 1), p + Vector2i(0, -1)])
	_refresh_layers()


func pick(c: Vector3i) -> void:
	var ch := data.get_cell(c.x, layer, c.z)
	if ch == LevelData.AIR:
		ch = data.get_cell(c.x, layer - 1, c.z)
	if ch == LevelData.AIR:
		return
	set_surface(data.surface_of(ch))
	set_shape(data.shape_of(ch))


## Q / E: turn the ramp (from a block: start with a north ramp).
func turn_ramp(dir: int) -> void:
	var order := ["ramp_n", "ramp_e", "ramp_s", "ramp_w"]
	var i := order.find(shape)
	set_shape("ramp_n" if i < 0 else order[posmod(i + dir, 4)])


func copy_layer_below() -> void:
	if layer <= 0:
		return
	_snapshot()
	for z in data.sz:
		for x in data.sx:
			_put(x, layer, z, data.get_cell(x, layer - 1, z))
	_refresh_layers()


## Empties the selected layers (one undo step).
func clear_layer() -> void:
	_snapshot()
	for y in selected_layers():
		for z in data.sz:
			for x in data.sx:
				_put(x, y, z, LevelData.AIR)
	_refresh_layers()


func insert_layer() -> void:
	_snapshot()
	data.resize(data.sx, data.sy + 1, data.sz)
	for y in range(data.sy - 1, layer, -1):
		for z in data.sz:
			for x in data.sx:
				data.set_cell(x, y, z, data.get_cell(x, y - 1, z))
	for z in data.sz:
		for x in data.sx:
			data.set_cell(x, layer, z, LevelData.AIR)
	_shift_objects_above(data.layer_y(layer), data.cell_h)
	_full_rebuild()


func remove_layer() -> void:
	if data.sy <= 1:
		return
	_snapshot()
	for y in range(layer, data.sy - 1):
		for z in data.sz:
			for x in data.sx:
				data.set_cell(x, y, z, data.get_cell(x, y + 1, z))
	data.resize(data.sx, data.sy - 1, data.sz)
	_shift_objects_above(data.layer_y(layer) + data.cell_h, -data.cell_h)
	layer = mini(layer, data.sy - 1)
	_full_rebuild()


func _shift_objects_above(y: float, dy: float) -> void:
	for o in data.objects:
		if o.has("pos") and o.pos.y >= y - 0.01:
			o.pos.y += dy


# --- selection copy / paste (all layers the copy was taken from)

func copy_selection() -> void:
	if selection_rect.size == Vector2i.ZERO:
		return
	var r := selection_rect
	var cells := PackedStringArray()
	for y in range(layer, data.sy):
		var rows := ""
		var any := false
		for z in range(r.position.y, r.end.y):
			for x in range(r.position.x, r.end.x):
				var ch := data.get_cell(x, y, z)
				rows += ch
				any = any or ch != LevelData.AIR
		if not any and y > layer:
			break
		cells.append(rows)
	var pal := {}
	for rows in cells:
		for ch in rows:
			if ch != LevelData.AIR:
				pal[ch] = data.palette[ch].duplicate()
	_clipboard = {"size": r.size, "layers": cells, "palette": pal}
	_toast("Copied %dx%d cells, %d layers" % [r.size.x, r.size.y, cells.size()])


func paste_at(c: Vector3i) -> void:
	if _clipboard.is_empty():
		return
	_snapshot()
	var s: Vector2i = _clipboard.size
	var layers: PackedStringArray = _clipboard.layers
	_ensure_height(layer + layers.size() - 1)
	for k in layers.size():
		var rows: String = layers[k]
		for z in s.y:
			for x in s.x:
				var ch := rows[z * s.x + x]
				if ch == LevelData.AIR:
					continue
				var p: Dictionary = _clipboard.palette[ch]
				_put(c.x + x, layer + k, c.z + z, data.tile_char(p.surface, p.shape))
	selection_rect = Rect2i(Vector2i(c.x, c.z), s)
	_refresh_layers()


func delete_selection() -> void:
	if not selected_objects.is_empty():
		_snapshot()
		selected_objects.sort()
		for k in range(selected_objects.size() - 1, -1, -1):
			data.objects.remove_at(selected_objects[k])
		selected_objects.clear()
		preview.rebuild_objects()
		_refresh_props()
		view.queue_redraw()
		return
	if selection_rect.size != Vector2i.ZERO:
		_snapshot()
		for z in range(selection_rect.position.y, selection_rect.end.y):
			for x in range(selection_rect.position.x, selection_rect.end.x):
				for k in brush_height:
					_put(x, layer + k, z, LevelData.AIR)
		_refresh_layers()


# =========================================================================== objects

func _snap(v: float, step: float) -> float:
	return roundf(v / step) * step


## Puts the selected object kind at a map point (snapped to cell centers, on the current layer).
func place_object(w: Vector2) -> void:
	var c := data.cell_at(Vector3(w.x, 0, w.y))
	var center := data.cell_min(c.x, layer, c.z) + Vector3(data.cell_w * 0.5, 0, data.cell_w * 0.5)
	var o := {}
	if object_kind.begins_with("pickup:"):
		o = {"kind": "pickup", "item": object_kind.substr(7)}
	elif object_kind.begins_with("spawn:"):
		o = {"kind": "spawn", "yaw": 0.0, "team": int(object_kind.substr(6))}
	elif object_kind.begins_with("model:"):
		o = {"kind": "model", "file": object_kind.substr(6), "yaw": 0.0, "scale": 1.0, "ghost": false}
	else:
		match object_kind:
			"spawn": o = {"kind": "spawn", "yaw": 0.0, "team": 0}
			"waypoint": o = {"kind": "waypoint"}
			"pad": o = {"kind": "pad", "vel": Vector3(0, 14, 0), "size": Vector2(2, 2)}
			"dummy": o = {"kind": "dummy", "yaw": 0.0, "mode": "normal"}
			"sign": o = {"kind": "sign", "yaw": 0.0, "text": "sign"}
			"teleporter":
				o = {"kind": "teleporter", "name": _free_teleporter_name(), "target": "", "yaw": 0.0}
				# pair it with the last teleporter that has no target yet
				for other in data.objects:
					if other.kind == "teleporter" and other.target == "":
						other.target = o.name
						o.target = other.name
						break
	o["pos"] = center
	_snapshot()
	data.objects.append(o)
	selected_objects = [data.objects.size() - 1]
	preview.rebuild_objects()
	_refresh_props()
	view.queue_redraw()


func _free_teleporter_name() -> String:
	var n := 1
	while true:
		var nm := "tp%d" % n
		if data.objects.filter(func(o: Dictionary) -> bool: return o.kind == "teleporter" and o.name == nm).is_empty():
			return nm
		n += 1
	return ""


func object_at(w: Vector2, v: EditorLayerView) -> int:
	var best := -1
	var best_d := maxf(0.7, 14.0 / v.zoom)
	for i in data.objects.size():
		var o: Dictionary = data.objects[i]
		if not o.has("pos"):
			continue
		var on_layer := v._in_layer(data, o.pos.y)
		if o.kind == "model" and not on_layer:
			on_layer = true   # models span layers; pick them by their origin
		if not on_layer:
			continue
		var d := Vector2(o.pos.x, o.pos.z).distance_to(w)
		if o.kind == "pad":
			d = maxf(0.0, d - minf(o.size.x, o.size.y) * 0.5)
		if d < best_d:
			best_d = d
			best = i
	return best


func select_object(i: int, add: bool) -> void:
	if add:
		if i in selected_objects:
			selected_objects.erase(i)
		else:
			selected_objects.append(i)
	else:
		selected_objects = [i]
	_refresh_props()
	view.queue_redraw()


func delete_object_at(w: Vector2, v: EditorLayerView) -> void:
	var i := object_at(w, v)
	if i < 0:
		return
	_snapshot()
	data.objects.remove_at(i)
	selected_objects.clear()
	preview.rebuild_objects()
	_refresh_props()
	view.queue_redraw()


## Drags object i (and every other selected object with it) so i's origin is at map point w,
## snapped to 0.5 m (`fine`: 0.1 m).
func move_object_to(i: int, w: Vector2, fine := false) -> void:
	var o: Dictionary = data.objects[i]
	var step := 0.1 if fine else data.cell_w * 0.5
	var nx := _snap(w.x - data.origin.x, step) + data.origin.x
	var nz := _snap(w.y - data.origin.z, step) + data.origin.z
	var d := Vector3(nx - o.pos.x, 0, nz - o.pos.z)
	if d.length() < 0.001:
		return
	var moved := selected_objects.duplicate() if i in selected_objects else [i]
	for k in moved:
		if data.objects[k].has("pos"):
			data.objects[k].pos += d
	preview.rebuild_objects()
	view.queue_redraw()
	_refresh_props()


## Arrow keys / Shift+PgUp/PgDn: moves the selected objects by `d`.
func nudge_selected(d: Vector3) -> void:
	if selected_objects.is_empty():
		return
	_snapshot()
	for k in selected_objects:
		if data.objects[k].has("pos"):
			data.objects[k].pos += d
	preview.rebuild_objects()
	view.queue_redraw()
	_refresh_props()


## Q / E in the object tool: turns the selected objects around their middle (each one also turns).
func rotate_selected(deg: float) -> void:
	if selected_objects.is_empty():
		return
	_snapshot()
	var center := Vector3.ZERO
	for k in selected_objects:
		center += data.objects[k].get("pos", Vector3.ZERO)
	center /= selected_objects.size()
	var r := deg_to_rad(deg)
	for k in selected_objects:
		var o: Dictionary = data.objects[k]
		if o.has("pos"):
			var rel: Vector3 = o.pos - center
			o.pos = center + Vector3(rel.x * cos(r) + rel.z * sin(r), rel.y, -rel.x * sin(r) + rel.z * cos(r))
		if o.has("yaw"):
			o.yaw = wrapf(o.yaw + deg, -180.0, 180.0)
		if o.has("vel"):   # jump pads: turn the launch direction too
			var v: Vector3 = o.vel
			o.vel = Vector3(v.x * cos(r) + v.z * sin(r), v.y, -v.x * sin(r) + v.z * cos(r))
	preview.rebuild_objects()
	view.queue_redraw()
	_refresh_props()


var _object_clipboard: Array = []


func copy_objects() -> void:
	_object_clipboard = []
	for k in selected_objects:
		_object_clipboard.append(data.objects[k].duplicate(true))
	_toast("Copied %d objects" % _object_clipboard.size())


## Pastes copied objects so their first one lands at the mouse, on the current layer (layout kept).
func paste_objects(at: Vector2) -> void:
	if _object_clipboard.is_empty():
		return
	_snapshot()
	var first: Vector3 = _object_clipboard[0].get("pos", Vector3.ZERO)
	var target := Vector3(_snap(at.x - data.origin.x, 0.5) + data.origin.x, data.layer_y(layer),
		_snap(at.y - data.origin.z, 0.5) + data.origin.z)
	selected_objects.clear()
	for o in _object_clipboard:
		var c: Dictionary = o.duplicate(true)
		if c.has("pos"):
			c.pos = target + (c.pos - first)
		if c.kind == "teleporter":
			c.name = _free_teleporter_name()
		data.objects.append(c)
		selected_objects.append(data.objects.size() - 1)
	preview.rebuild_objects()
	view.queue_redraw()
	_refresh_props()


func duplicate_objects() -> void:
	if selected_objects.is_empty():
		return
	copy_objects()
	var first: Vector3 = _object_clipboard[0].get("pos", Vector3.ZERO)
	_snapshot()
	selected_objects.clear()
	for o in _object_clipboard:
		var c: Dictionary = o.duplicate(true)
		if c.has("pos"):
			c.pos += Vector3(data.cell_w, 0, data.cell_w)
		if c.kind == "teleporter":
			c.name = _free_teleporter_name()
		data.objects.append(c)
		selected_objects.append(data.objects.size() - 1)
	preview.rebuild_objects()
	view.queue_redraw()
	_refresh_props()


# --- properties panel

func _refresh_props() -> void:
	for c in _props.get_children():
		c.queue_free()
	if selected_objects.size() == 1 and selected_objects[0] < data.objects.size():
		_object_props(selected_objects[0])
	else:
		_level_props()


func _row(label: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(80, 0)
	h.add_child(l)
	_props.add_child(h)
	return h


func _num(parent: Control, value: float, step: float, cb: Callable, lo := -10000.0, hi := 10000.0) -> SpinBox:
	var s := SpinBox.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	s.value_changed.connect(cb)
	parent.add_child(s)
	return s


func _object_props(i: int) -> void:
	var o: Dictionary = data.objects[i]
	_props.add_child(_heading(o.kind.capitalize() + ("  " + o.file if o.kind == "model" else "")))
	var change := func(apply: Callable) -> void:
		_snapshot()
		apply.call()
		preview.rebuild_objects()
		view.queue_redraw()
	if o.has("pos"):
		var r := _row("Position")
		for axis in 3:
			_num(r, o.pos[axis], 0.05, func(v: float) -> void: change.call(func() -> void: o.pos[axis] = v))
	if o.has("yaw"):
		_num(_row("Yaw"), o.yaw, 15.0, func(v: float) -> void: change.call(func() -> void: o.yaw = v), -360, 360)
	match o.kind:
		"spawn":
			var ob := OptionButton.new()
			for n in LevelData.SPAWN_NAMES:
				ob.add_item(n)
			ob.select(clampi(int(o.get("team", 0)), 0, 2))
			ob.tooltip_text = "Free for all uses every spawn. In team modes team 1 spawns only on team 1 spawns, team 2 on team 2 spawns."
			ob.item_selected.connect(func(k: int) -> void: change.call(func() -> void: o.team = k))
			_row("Team").add_child(ob)
		"pickup":
			var ob := OptionButton.new()
			for it in ITEMS:
				ob.add_item(it)
			ob.select(maxi(0, ITEMS.find(o.item)))
			ob.item_selected.connect(func(k: int) -> void: change.call(func() -> void: o.item = ITEMS[k]))
			_row("Item").add_child(ob)
		"pad":
			var r := _row("Launch")
			for axis in 3:
				_num(r, o.vel[axis], 0.5, func(v: float) -> void: change.call(func() -> void: o.vel[axis] = v), -60, 60)
			var r2 := _row("Size")
			for axis in 2:
				_num(r2, o.size[axis], 0.5, func(v: float) -> void: change.call(func() -> void: o.size[axis] = v), 0.5, 20)
		"dummy":
			var ob := OptionButton.new()
			for m in DUMMY_MODES:
				ob.add_item(m)
			ob.select(maxi(0, DUMMY_MODES.find(o.mode)))
			ob.item_selected.connect(func(k: int) -> void: change.call(func() -> void: o.mode = DUMMY_MODES[k]))
			_row("Mode").add_child(ob)
		"sign":
			var le := LineEdit.new()
			le.text = o.text
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			le.text_submitted.connect(func(t: String) -> void: change.call(func() -> void: o.text = t))
			_row("Text").add_child(le)
		"teleporter":
			var le := LineEdit.new()
			le.text = o.name
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			le.text_submitted.connect(func(t: String) -> void: change.call(func() -> void:
				for other in data.objects:   # keep links to it
					if other.kind == "teleporter" and other.target == o.name:
						other.target = t
				o.name = t))
			_row("Name").add_child(le)
			var ob := OptionButton.new()
			var names := ["(none)"]
			for other in data.objects:
				if other.kind == "teleporter" and other != o:
					names.append(other.name)
			for n in names:
				ob.add_item(n)
			ob.select(maxi(0, names.find(o.target)))
			ob.item_selected.connect(func(k: int) -> void: change.call(func() -> void: o.target = "" if k == 0 else names[k]))
			_row("Goes to").add_child(ob)
			var hint := Label.new()
			hint.text = "Yaw = the direction you face when you arrive here"
			hint.add_theme_color_override("font_color", Color("83769c"))
			_props.add_child(hint)
		"model":
			_num(_row("Scale"), o.scale, 0.05, func(v: float) -> void: change.call(func() -> void: o.scale = v), 0.05, 20)
			var cb := CheckBox.new()
			cb.text = "Ghost (no collision)"
			cb.button_pressed = o.ghost
			cb.toggled.connect(func(on: bool) -> void: change.call(func() -> void: o.ghost = on))
			_props.add_child(cb)
	var del := Button.new()
	del.text = "Delete (Del)"
	del.pressed.connect(delete_selection)
	_props.add_child(del)


func _level_props() -> void:
	_props.add_child(_heading("Level"))
	var le := LineEdit.new()
	le.text = data.level_name
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_submitted.connect(func(t: String) -> void:
		_snapshot()
		data.level_name = t
		_update_title())
	_row("Name").add_child(le)
	_num(_row("Bots"), data.bots, 1, func(v: float) -> void:
		_snapshot()
		data.bots = int(v), -1, 12).tooltip_text = "Bots offline on this level (-1 = Feel Studio's bots.count)"
	var info := Label.new()
	info.text = "%d x %d cells, %d layers\ncell %s m, layer %s m\n%d spawns, %d pickups, %d models" % [
		data.sx, data.sz, data.sy, LevelData._n(data.cell_w), LevelData._n(data.cell_h),
		data.objects_of("spawn").size(), data.objects_of("pickup").size(), data.objects_of("model").size()]
	_props.add_child(info)
	var r := _row("Grow")
	_btn(r, "N", func() -> void: grow(Vector3i(0, 0, -8)), "8 cells more to the north")
	_btn(r, "S", func() -> void: grow(Vector3i(0, 0, 8)), "8 cells more to the south")
	_btn(r, "W", func() -> void: grow(Vector3i(-8, 0, 0)), "8 cells more to the west")
	_btn(r, "E", func() -> void: grow(Vector3i(8, 0, 0)), "8 cells more to the east")
	_btn(r, "Crop", crop, "Cut the empty border away")


## Grows the grid by `by` cells (negative = on the low side).
func grow(by: Vector3i) -> void:
	_snapshot()
	var shift := Vector3i(maxi(0, -by.x), 0, maxi(0, -by.z))
	data.resize(data.sx + absi(by.x), data.sy + absi(by.y), data.sz + absi(by.z), shift)
	_full_rebuild()


func crop() -> void:
	var b := data.used_bounds()
	if b.is_empty():
		return
	_snapshot()
	var lo: Vector3i = b[0]
	var hi: Vector3i = b[1]
	var shift := Vector3i(-lo.x, 0, -lo.z)
	data.resize(hi.x - lo.x + 1, data.sy, hi.z - lo.z + 1, shift)
	_full_rebuild()


# =========================================================================== play + bake

func play() -> void:
	if path == "" or dirty:
		if path == "":
			_save_dialog.popup_centered_ratio(0.6)
			return
		save()
	var args := ["--path", ProjectSettings.globalize_path("res://"), "--", "--level", ProjectSettings.globalize_path(path)]
	OS.create_process(OS.get_executable_path(), args)
	_toast("Started the game with " + path.get_file())


func bake_nav() -> void:
	if _bake_thread:
		_toast("Already baking...")
		return
	if path == "" or dirty:
		save()
		if path == "":
			return
	_bake_output = []
	_bake_started = Time.get_ticks_msec()
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--fixed-fps", "120", "--",
		"--bake-nav", ProjectSettings.globalize_path(path)]
	_bake_thread = Thread.new()
	_bake_thread.start(func() -> int: return OS.execute(OS.get_executable_path(), args, _bake_output, true))


func _poll_bake() -> void:
	if _bake_thread == null:
		return
	if _bake_thread.is_alive():
		_status.text = "  Baking nav... %d s" % ((Time.get_ticks_msec() - _bake_started) / 1000)
		return
	var code: int = _bake_thread.wait_to_finish()
	_bake_thread = null
	var out := "\n".join(_bake_output)
	var last := ""
	for line in out.split("\n"):
		if line.begins_with("[nav]"):
			last = line
	nav = NavGraph.load_for_level(path)
	view.queue_redraw()
	_toast(last if code == 0 and last != "" else "Bake failed (%d): %s" % [code, out.right(300)])


# =========================================================================== frame + keys

func _process(delta: float) -> void:
	Tiles.poll(delta)
	if not _pending_cells.is_empty():
		preview.rebuild_cells(_pending_cells.keys())
		_pending_cells.clear()
		view.queue_redraw()
		dirty = true
		_update_title()
	_poll_bake()
	_model_poll -= delta
	if _model_poll <= 0.0:
		_model_poll = 1.0
		_check_models()


## Rebuilds models when their files change (Blockbench saves).
func _check_models() -> void:
	var changed := false
	for m in BBModel.list():
		var t := FileAccess.get_modified_time(BBModel.DIR + m)
		if _model_mtimes.get(m, t) != t:
			changed = true
		_model_mtimes[m] = t
	if _model_mtimes.size() != _objects.item_count - 11 and _objects.item_count > 0:
		_fill_objects()
	if changed and data:
		preview.rebuild_objects()
		view.queue_redraw()


## Arrow keys, Q / E and Shift+PgUp/PgDn on selected objects. Handled here, before the GUI: otherwise the
## arrows first move the keyboard focus from control to control.
func _input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or data == null or event.ctrl_pressed:
		return
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is SpinBox or focus is TextEdit:
		return
	if _open_dialog.visible or _save_dialog.visible:
		return
	if _object_key(event):
		get_viewport().set_input_as_handled()


func _object_key(k: InputEventKey) -> bool:
	if tool != "object" or selected_objects.is_empty():
		return false
	if not (k.keycode in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_Q, KEY_E] \
			or k.shift_pressed and k.keycode in [KEY_PAGEUP, KEY_PAGEDOWN]):
		return false
	var fine := k.shift_pressed
	var step := 0.1 if fine else data.cell_w * 0.5
	match k.keycode:
		KEY_LEFT: nudge_selected(Vector3(-step, 0, 0))
		KEY_RIGHT: nudge_selected(Vector3(step, 0, 0))
		KEY_UP: nudge_selected(Vector3(0, 0, -step))
		KEY_DOWN: nudge_selected(Vector3(0, 0, step))
		KEY_Q: rotate_selected(15.0 if fine else 90.0)
		KEY_E: rotate_selected(-15.0 if fine else -90.0)
		KEY_PAGEUP: nudge_selected(Vector3(0, data.cell_h, 0))
		KEY_PAGEDOWN: nudge_selected(Vector3(0, -data.cell_h, 0))
	return true


func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or data == null:
		return
	var k: InputEventKey = event
	var focus := get_viewport().gui_get_focus_owner()
	if focus is LineEdit or focus is SpinBox:
		return
	var objects := tool == "object"
	if k.ctrl_pressed:
		match k.keycode:
			KEY_Z: undo()
			KEY_Y: redo()
			KEY_S: save()
			KEY_C:
				if objects: copy_objects()
				else: copy_selection()
			KEY_V:
				if objects: paste_objects(view.screen_to_world(view.get_local_mouse_position()))
				else: paste_at(view.hover)
			KEY_D:
				if objects: duplicate_objects()
			_: return
	elif _object_key(k):
		pass
	else:
		match k.keycode:
			KEY_B: set_tool("brush")
			KEY_R: set_tool("rect")
			KEY_F: set_tool("fill")
			KEY_I: set_tool("pick")
			KEY_S: set_tool("select")
			KEY_O: set_tool("object")
			KEY_Q: turn_ramp(-1)
			KEY_E: turn_ramp(1)
			KEY_PAGEUP: set_layer(layer + 1)
			KEY_PAGEDOWN: set_layer(layer - 1)
			KEY_DELETE: delete_selection()
			KEY_F5: play()
			KEY_ESCAPE:
				selection_rect = Rect2i()
				selected_objects.clear()
				_refresh_props()
				view.queue_redraw()
			_: return
	get_viewport().set_input_as_handled()


func _exit_tree() -> void:
	if _bake_thread:
		_bake_thread.wait_to_finish()


# =========================================================================== dev: screenshots

## `-- --edit LEVEL --editor-shots DIR`: a few scripted screenshots, then quit (for checking the editor).
func _dev_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	var shot := func(n: String) -> void:
		for k in 4:
			await get_tree().process_frame
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, n])
		print("[editor-shot] ", n)
	await shot.call("01_layer2")
	set_layer(9)
	await shot.call("02_layer9")
	preview.cut = true
	set_layer(9)
	await shot.call("03_layer9_cut")
	# paint a little building: a 6x4 floor, a ramp up, walls
	set_layer(2)
	set_surface("wood")
	set_shape("block")
	fill_rect(Rect2i(Vector2i(40, 40), Vector2i(6, 4)), false)
	set_shape("ramp_e")
	fill_rect(Rect2i(Vector2i(39, 40), Vector2i(1, 4)), false)
	set_layer(3)
	set_shape("block")
	set_surface("brick")
	brush_height = 3
	fill_rect(Rect2i(Vector2i(45, 40), Vector2i(1, 4)), false)
	brush_height = 1
	object_kind = "pickup:weapon:rocket"
	place_object(Vector2(data.origin.x + 42.5, data.origin.z + 41.5))
	set_layer(2)
	object_kind = "model:example_arch.bbmodel"
	place_object(Vector2(data.origin.x + 42.5, data.origin.z + 47.5))
	set_layer(5)
	view.zoom = 40.0
	view.pan = view.size * 0.5 - Vector2(42, 42) * 40.0
	await shot.call("04_painted")
	preview.cut = false
	set_layer(5)
	await shot.call("05_model")
	undo()
	undo()
	undo()
	await shot.call("06_undone")
	get_tree().quit()
