class_name EditorUI
extends CanvasLayer
## The level editor's screen: crosshair, hotbar, what you look at, and the panels that free the mouse:
## inventory (Q), eraser (E), properties of an object (F), menu (Esc), help (F1).

const SLOT := 56
const GAP := 4
const DIM := Color("83769c")
const YELLOW := Color("ffec27")

var editor: LevelEditor
var status_extra := ""       # e.g. "Baking nav... 12 s"

var _root: Control
var _hud: Control            # crosshair + hotbar (drawn)
var _title: Label
var _status: Label
var _toast: Label
var _toast_t := 0.0
var _item_name: Label
var _item_name_t := 0.0
var _inventory: PanelContainer
var _search: LineEdit
var _inv_list: VBoxContainer
var _inv_buttons: Array = []   # [Button, item]
var _inv_hover := {}
var _thumbs_seen := -1
var _menu: PanelContainer
var _menu_box: VBoxContainer
var _props: PanelContainer
var _props_box: VBoxContainer
var _props_index := -1
var _help: PanelContainer
var _open_dialog: FileDialog
var _save_dialog: FileDialog
var _confirm_t := 0.0        # a second click within this time confirms losing unsaved changes
var aiming_pad := -1         # the pad whose launch direction F sets (props: "Aim")


func _ready() -> void:
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	_hud = Control.new()
	_hud.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.draw.connect(_draw_hud)
	_root.add_child(_hud)

	_title = _label(Vector2(12, 8), 18, Color.WHITE)
	_status = _label(Vector2(12, 0), 16, Color("c2c3c7"))
	_status.anchor_top = 1.0
	_status.anchor_bottom = 1.0
	_status.offset_top = -30
	_toast = _label(Vector2.ZERO, 20, YELLOW)
	_toast.anchor_right = 1.0
	_toast.offset_top = 48
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_item_name = _label(Vector2.ZERO, 18, Color.WHITE)
	_item_name.anchor_right = 1.0
	_item_name.anchor_top = 1.0
	_item_name.anchor_bottom = 1.0
	_item_name.offset_top = -SLOT - 50
	_item_name.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_build_inventory()
	_build_menu()
	_build_props()
	_build_help()
	_open_dialog = _file_dialog(FileDialog.FILE_MODE_OPEN_FILE, func(p: String) -> void:
		editor.open_level(p)
		_close_all())
	_save_dialog = _file_dialog(FileDialog.FILE_MODE_SAVE_FILE, func(p: String) -> void:
		editor.save_as(p)
		_close_all())
	refresh_title()


func _label(pos: Vector2, font_size: int, color: Color) -> Label:
	var l := Label.new()
	l.position = pos
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_constant_override("outline_size", 6)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(l)
	return l


func _panel(min_size: Vector2) -> PanelContainer:
	var p := PanelContainer.new()
	p.custom_minimum_size = min_size
	p.visible = false
	_root.add_child(p)
	return p


## Keeps a panel in the middle of the window, whatever its size (anchoring it to the center point let it
## grow off screen).
func _center(p: PanelContainer) -> void:
	var c := CenterContainer.new()
	c.set_anchors_preset(Control.PRESET_FULL_RECT)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(c)
	p.reparent(c)


func _btn(parent: Control, text: String, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.focus_mode = Control.FOCUS_NONE
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _heading(parent: Control, text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", YELLOW)
	parent.add_child(l)
	return l


func _file_dialog(mode: int, cb: Callable) -> FileDialog:
	var d := FileDialog.new()
	d.file_mode = mode
	d.access = FileDialog.ACCESS_FILESYSTEM
	d.current_dir = ProjectSettings.globalize_path("res://levels")
	d.filters = PackedStringArray(["*.level ; Paper Arena levels"])
	d.file_selected.connect(cb)
	d.canceled.connect(_after_panel)
	add_child(d)
	return d


# =========================================================================== frame

func _process(delta: float) -> void:
	_toast_t -= delta
	_toast.modulate.a = clampf(_toast_t, 0.0, 1.0)
	_item_name_t -= delta
	_item_name.modulate.a = clampf(_item_name_t, 0.0, 1.0)
	_confirm_t -= delta
	_status.text = _describe(editor.target) + ("     " + status_extra if status_extra != "" else "")
	if EditorThumbs.revision != _thumbs_seen:   # model pictures got ready
		_thumbs_seen = EditorThumbs.revision
		for bi in _inv_buttons:
			if bi[1].kind == "model":
				bi[3].texture = EditorItems.icon(bi[1])
	_hud.queue_redraw()


func _describe(t: Dictionary) -> String:
	if aiming_pad >= 0:
		return "Look where the jump pad should send you and press F (Esc cancels)"
	if not editor.corner.is_empty():
		var r := editor.region(t)
		var n: int = 0 if r.is_empty() else (r[1].x - r[0].x + 1) * (r[1].y - r[0].y + 1) * (r[1].z - r[0].z + 1)
		var verb := "fill" if editor.corner.action == "place" else "empty"
		if editor.mode == "ramp":
			return "Ramp: click where it should arrive (a wall top: it ends there) or how far it should run (%d cells)  right click cancels" % n
		if editor.mode == "box" and not editor.corner.has("base"):
			return "Box: click the other corner of the ground area (%d cells)  right click cancels" % n
		if editor.mode == "box":
			return "Box: look up or down for the height, click to %s it (%d cells)  right click cancels" % [verb, n]
		return "Rectangle: click the other corner to %s it (%d cells)  right click cancels" % [verb, n]
	t = editor.live(t)
	if t.is_empty() or editor.data == null:
		return ""
	if t.type == "cell":
		var it := EditorItems.for_cell(editor.data, t.cell)
		return "%s  (cell %d %d %d)" % [it.get("name", "?"), t.cell.x, t.cell.y, t.cell.z]
	var o: Dictionary = editor.data.objects[t.index]
	var it := EditorItems.for_object(o)
	var extra := ""
	match o.kind:
		"teleporter": extra = "  %s -> %s" % [o.name, o.target if o.target != "" else "(nowhere)"]
		"sign": extra = '  "%s"' % o.text
		"model": extra = ("  x%s" % LevelData._n(o.scale) if o.scale != 1.0 else "") + ("  ghost" if o.ghost else "")
	return "%s%s  (F: properties, R: turn)" % [it.get("name", o.kind.capitalize()), extra]


func refresh_title() -> void:
	if _title == null or editor.data == null:
		return
	var f := editor.path.get_file() if editor.path != "" else "new level"
	_title.text = "%s  –  %s%s        F1 help" % [editor.data.level_name, f, "  *" if editor.dirty else ""]


func toast(text: String) -> void:
	_toast.text = text
	_toast_t = 3.0


func slot_changed() -> void:
	var it: Dictionary = editor.hotbar[editor.slot]
	_item_name.text = it.get("name", "")
	_item_name_t = 2.0


func _draw_hud() -> void:
	var s := _hud.size
	var c := (s * 0.5).floor()
	if not panel_open():   # crosshair
		for r in [Rect2(c.x - 9, c.y - 1, 18, 2), Rect2(c.x - 1, c.y - 9, 2, 18)]:
			_hud.draw_rect(r.grow(1), Color(0, 0, 0, 0.6))
		for r in [Rect2(c.x - 9, c.y - 1, 18, 2), Rect2(c.x - 1, c.y - 9, 2, 18)]:
			_hud.draw_rect(r, Color("ff004d") if editor.erasing else Color.WHITE)
	var w := 9 * SLOT + 8 * GAP
	var x0 := floorf((s.x - w) * 0.5)
	var y0 := s.y - SLOT - 14
	var font := ThemeDB.fallback_font
	for k in 9:
		var r := Rect2(x0 + k * (SLOT + GAP), y0, SLOT, SLOT)
		_hud.draw_rect(r, Color(0.06, 0.07, 0.14, 0.75))
		var it: Dictionary = editor.hotbar[k]
		var tex := EditorItems.icon(it)
		if tex:
			var ts := tex.get_size()
			var fit := minf((SLOT - 12) / ts.x, (SLOT - 12) / ts.y)
			var size := ts * fit
			_hud.draw_texture_rect(tex, Rect2(r.position + (r.size - size) * 0.5, size), false)
		elif not it.is_empty():
			_hud.draw_string(font, r.position + Vector2(6, SLOT * 0.6), it.name.left(5), HORIZONTAL_ALIGNMENT_LEFT, -1, 14)
		if it.has("template"):   # a picked copy with its own settings
			_hud.draw_rect(Rect2(r.position + Vector2(SLOT - 10, 4), Vector2(6, 6)), YELLOW)
		_hud.draw_string(font, r.position + Vector2(4, 14), str(k + 1), HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(1, 1, 1, 0.7))
		var sel := k == editor.slot
		_hud.draw_rect(r, YELLOW if sel else Color(1, 1, 1, 0.25), false, 3.0 if sel else 1.0)
	# the build mode right of the hotbar, "Eraser Mode" above it while the eraser is on
	var mx := x0 + w + 14
	var above := y0 - 14
	if editor.half:
		_text(font, Vector2(mx, above), "Half Blocks  H", 16, Color("29adff"))
		above -= 20
	if editor.erasing:
		_text(font, Vector2(mx, above), "Eraser Mode  E", 16, Color("ff004d"))
	for m in LevelEditor.MODES:
		var on: bool = m == editor.mode
		_text(font, Vector2(mx, y0 + 6 + LevelEditor.MODES.find(m) * 16), m.capitalize() + ("  Tab" if on else ""),
			14, YELLOW if on else Color(1, 1, 1, 0.6))


## HUD text with a dark outline (readable on grass and sky).
func _text(font: Font, pos: Vector2, text: String, font_size: int, color: Color) -> void:
	_hud.draw_string_outline(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, 6, Color(0, 0, 0, 0.85))
	_hud.draw_string(font, pos, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


# =========================================================================== panels

func panel_open() -> bool:
	return _inventory.visible or _menu.visible or _props.visible or _help.visible \
		or _open_dialog.visible or _save_dialog.visible


func _open(p: Control) -> void:
	for q in [_inventory, _menu, _props, _help]:
		q.visible = q == p
	editor.capture_mouse(false)


func _close_all() -> void:
	for q in [_inventory, _menu, _props, _help]:
		q.visible = false
	_after_panel()


func _after_panel() -> void:
	if not panel_open():
		editor.capture_mouse(true)


## Keys from the editor while a panel may be open. Returns true if the UI used the key.
func key(k: InputEventKey) -> bool:
	if aiming_pad >= 0 and k.keycode in [KEY_F, KEY_ESCAPE]:
		if k.keycode == KEY_F:
			_aim_pad()
		aiming_pad = -1
		return true
	if k.keycode >= KEY_1 and k.keycode <= KEY_9 and _inventory.visible and not _inv_hover.is_empty():
		editor.set_slot_item(k.keycode - KEY_1, _inv_hover)   # 1-9 over an item: into that slot
		return true
	if not panel_open():
		return false
	match k.keycode:
		KEY_ESCAPE:
			_close_all()
		KEY_Q:
			if _inventory.visible:
				_close_all()
		KEY_F:
			if _props.visible:
				_close_all()
		KEY_F1:
			if _help.visible:
				_close_all()
			else:
				_open(_help)
	return true   # nothing else while a panel is open


func toggle_inventory() -> void:
	if _inventory.visible:
		_close_all()
	else:
		_fill_inventory()
		_open(_inventory)


func toggle_menu() -> void:
	if panel_open():
		_close_all()
	else:
		_fill_menu()
		_open(_menu)


func toggle_help() -> void:
	if _help.visible:
		_close_all()
	else:
		_open(_help)


func ask_save_as() -> void:
	_close_all()
	editor.capture_mouse(false)
	_save_dialog.popup_centered_ratio(0.6)


# --------------------------------------------------------------------------- inventory

func _build_inventory() -> void:
	_inventory = _panel(Vector2(760, 0))
	_inventory.set_anchors_preset(Control.PRESET_FULL_RECT)
	_inventory.anchor_left = 0.5
	_inventory.anchor_right = 0.5
	_inventory.offset_left = -400
	_inventory.offset_right = 400
	_inventory.offset_top = 40
	_inventory.offset_bottom = -SLOT - 70
	var v := VBoxContainer.new()
	_inventory.add_child(v)
	var top := HBoxContainer.new()
	v.add_child(top)
	_heading(top, "Inventory")
	_search = LineEdit.new()
	_search.placeholder_text = "Search"
	_search.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_search.text_changed.connect(func(_t: String) -> void: _filter_inventory())
	top.add_child(_search)
	var hint := Label.new()
	hint.text = "Click: into the selected slot. 1-9 over an item: into that slot. New blocks: draw assets/sprites/surface_<name>.png, new models: save a .bbmodel in assets/models/."
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.add_theme_color_override("font_color", DIM)
	hint.add_theme_font_size_override("font_size", 14)
	v.add_child(hint)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	v.add_child(scroll)
	_inv_list = VBoxContainer.new()
	_inv_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_inv_list)


## Lists everything again (new surface PNGs and models show up).
func _fill_inventory() -> void:
	for c in _inv_list.get_children():
		c.free()
	_inv_buttons.clear()
	_inv_hover = {}
	var flows := {}
	for it in EditorItems.all():
		var sec := EditorItems.section_of(it)
		if not flows.has(sec):
			var head := _heading(_inv_list, sec)
			var f := HFlowContainer.new()
			f.add_theme_constant_override("h_separation", 4)
			f.add_theme_constant_override("v_separation", 4)
			_inv_list.add_child(f)
			flows[sec] = [head, f]
		var b := Button.new()
		b.custom_minimum_size = Vector2(SLOT, SLOT)
		var pic := TextureRect.new()   # the icon, as big as the button (a Button's own icon stays small)
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		pic.offset_left = 6
		pic.offset_top = 6
		pic.offset_right = -6
		pic.offset_bottom = -6
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.texture = EditorItems.icon(it)
		b.add_child(pic)
		b.tooltip_text = it.name
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(func() -> void: editor.set_slot_item(editor.slot, it))
		b.mouse_entered.connect(func() -> void: _inv_hover = it)
		b.mouse_exited.connect(func() -> void:
			if _inv_hover == it:
				_inv_hover = {})
		flows[sec][1].add_child(b)
		_inv_buttons.append([b, it, flows[sec], pic])
	_filter_inventory()


func _filter_inventory() -> void:
	var q := _search.text.strip_edges().to_lower()
	var shown := {}
	for bi in _inv_buttons:
		var vis: bool = q == "" or bi[1].name.to_lower().contains(q) or bi[1].id.contains(q)
		bi[0].visible = vis
		if vis:
			shown[bi[2][1]] = true
	for bi in _inv_buttons:
		bi[2][0].visible = shown.has(bi[2][1])
		bi[2][1].visible = shown.has(bi[2][1])


# --------------------------------------------------------------------------- menu (Esc)

func _build_menu() -> void:
	_menu = _panel(Vector2(380, 0))
	_center(_menu)
	_menu_box = VBoxContainer.new()
	_menu_box.add_theme_constant_override("separation", 6)
	_menu.add_child(_menu_box)


func _fill_menu() -> void:
	for c in _menu_box.get_children():
		c.free()
	_heading(_menu_box, "Level editor")
	_btn(_menu_box, "Back to building", _close_all)
	_btn(_menu_box, "Save (Ctrl+S)", func() -> void:
		editor.save()
		_fill_menu())
	_btn(_menu_box, "Save as...", ask_save_as)
	_btn(_menu_box, "Open...", func() -> void:
		if _careful():
			_menu.visible = false
			_open_dialog.popup_centered_ratio(0.6))
	_btn(_menu_box, "New level", func() -> void:
		if _careful():
			editor.new_level()
			_close_all())
	_btn(_menu_box, "Play this level (F5)", func() -> void:
		editor.play()
		_fill_menu())
	_btn(_menu_box, "Bake nav (bot routes, about a minute)", func() -> void:
		editor.bake_nav()
		_close_all())
	_heading(_menu_box, "Level")
	var name_row := HBoxContainer.new()
	var nl := Label.new()
	nl.text = "Name"
	nl.custom_minimum_size = Vector2(90, 0)
	name_row.add_child(nl)
	var le := LineEdit.new()
	le.text = editor.data.level_name
	le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	le.text_submitted.connect(func(t: String) -> void: editor.set_level_name(t))
	le.focus_exited.connect(func() -> void:
		if le.text != editor.data.level_name:
			editor.set_level_name(le.text))
	name_row.add_child(le)
	_menu_box.add_child(name_row)
	var bots_row := HBoxContainer.new()
	var bl := Label.new()
	bl.text = "Bots"
	bl.custom_minimum_size = Vector2(90, 0)
	bots_row.add_child(bl)
	var sb := SpinBox.new()
	sb.min_value = -1
	sb.max_value = 12
	sb.value = editor.data.bots
	sb.tooltip_text = "Bots offline on this level (-1 = the Feel Studio's bots.count)"
	sb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sb.value_changed.connect(func(v: float) -> void: editor.set_bots(int(v)))
	bots_row.add_child(sb)
	_menu_box.add_child(bots_row)
	var d := editor.data
	var info := Label.new()
	info.text = "%d x %d m, %d layers, %d spawns, %d pickups, %d models" % [d.sx * d.cell_w, d.sz * d.cell_w, d.sy,
		d.objects_of("spawn").size(), d.objects_of("pickup").size(), d.objects_of("model").size()]
	info.add_theme_color_override("font_color", DIM)
	_menu_box.add_child(info)
	_heading(_menu_box, "Flying")
	var fly := CheckBox.new()
	fly.text = "Fly where you look (W / S go up and down with the view)"
	fly.tooltip_text = "Off: W / S stay level, Space / C go up and down"
	fly.button_pressed = editor.fly_look
	fly.focus_mode = Control.FOCUS_NONE
	fly.toggled.connect(func(on: bool) -> void: editor.set_fly_look(on))
	_menu_box.add_child(fly)
	_btn(_menu_box, "Help (F1)", func() -> void: _open(_help))
	_btn(_menu_box, "Main menu", func() -> void:
		if _careful():
			editor.back_to_menu())


## With unsaved changes the first click only warns; a second one within 3 seconds goes on.
func _careful() -> bool:
	if not editor.dirty or _confirm_t > 0.0:
		return true
	_confirm_t = 3.0
	toast("Unsaved changes! Click again to throw them away (or save first)")
	return false


# --------------------------------------------------------------------------- properties (F)

func _build_props() -> void:
	_props = _panel(Vector2(400, 0))
	_props.anchor_left = 1.0
	_props.anchor_right = 1.0
	_props.offset_left = -420
	_props.offset_right = -20
	_props.offset_top = 60
	_props_box = VBoxContainer.new()
	_props.add_child(_props_box)


func show_props(i: int) -> void:
	if _props.visible:
		_close_all()
		return
	if i < 0:
		toast("Look at an object (model, spawn, pickup, pad ...) and press F")
		return
	_props_index = i
	_fill_props()
	_open(_props)


func _row(label: String) -> HBoxContainer:
	var h := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(80, 0)
	h.add_child(l)
	_props_box.add_child(h)
	return h


## A number field: drag left / right to change it, or click and type (EditorNumber). One drag is one
## undo step.
func _num(parent: Control, value: float, step: float, cb: Callable, lo := -10000.0, hi := 10000.0) -> EditorNumber:
	var n := EditorNumber.new().setup(value, step, lo, hi)
	n.changed.connect(cb)
	n.drag_started.connect(func() -> void: editor.merge_undo = Time.get_ticks_usec())
	n.drag_ended.connect(func() -> void: editor.merge_undo = 0)
	parent.add_child(n)
	return n


func _fill_props() -> void:
	for c in _props_box.get_children():
		c.free()
	var i := _props_index
	if i < 0 or i >= editor.data.objects.size():
		_close_all()
		return
	var o: Dictionary = editor.data.objects[i]
	var it := EditorItems.for_object(o)
	_heading(_props_box, it.get("name", o.kind.capitalize()) + ("   " + o.file if o.kind == "model" else ""))
	var change := func(apply: Callable) -> void: editor.change_object(i, apply)
	if o.has("pos"):
		var r := _row("Position")
		for axis in 3:
			_num(r, o.pos[axis], 0.05, func(v: float) -> void: change.call(func(x: Dictionary) -> void: x.pos[axis] = v))
	if o.has("yaw"):
		_num(_row("Turned"), o.yaw, 15.0, func(v: float) -> void: change.call(func(x: Dictionary) -> void: x.yaw = v), -360, 360)
	match o.kind:
		"spawn":
			var ob := OptionButton.new()
			for n in LevelData.SPAWN_NAMES:
				ob.add_item(n)
			ob.select(clampi(int(o.get("team", 0)), 0, 2))
			ob.tooltip_text = "Free for all uses every spawn. In team modes team 1 spawns only on team 1 spawns, team 2 on team 2 spawns."
			ob.item_selected.connect(func(k: int) -> void: change.call(func(x: Dictionary) -> void: x.team = k))
			_row("Team").add_child(ob)
		"pickup":
			var items := EditorItems.OBJECTS.filter(func(e: Array) -> bool: return e[0].begins_with("pickup:"))
			var ob := OptionButton.new()
			var sel := 0
			for k in items.size():
				ob.add_item(items[k][1])
				if items[k][0] == "pickup:" + o.item:
					sel = k
			ob.select(sel)
			ob.item_selected.connect(func(k: int) -> void:
				change.call(func(x: Dictionary) -> void: x.item = items[k][0].substr(7)))
			_row("Item").add_child(ob)
		"pad":
			var r := _row("Launch")
			for axis in 3:
				_num(r, o.vel[axis], 0.5, func(v: float) -> void: change.call(func(x: Dictionary) -> void: x.vel[axis] = v), -60, 60)
			var r2 := _row("Size")
			for axis in 2:
				_num(r2, o.size[axis], 0.5, func(v: float) -> void: change.call(func(x: Dictionary) -> void: x.size[axis] = v), 0.5, 20)
			_btn(_props_box, "Aim: look where it should send you, press F", func() -> void:
				aiming_pad = i
				_close_all())
		"dummy":
			var modes := ["normal", "spin", "duck"]
			var ob := OptionButton.new()
			for m in modes:
				ob.add_item(m)
			ob.select(maxi(0, modes.find(o.mode)))
			ob.item_selected.connect(func(k: int) -> void: change.call(func(x: Dictionary) -> void: x.mode = modes[k]))
			_row("Mode").add_child(ob)
		"sign":
			var le := LineEdit.new()
			le.text = o.text
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			le.text_submitted.connect(func(t: String) -> void: change.call(func(x: Dictionary) -> void: x.text = t))
			_row("Text").add_child(le)
		"teleporter":
			var le := LineEdit.new()
			le.text = o.name
			le.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			le.text_submitted.connect(func(t: String) -> void:
				var old: String = o.name
				change.call(func(x: Dictionary) -> void:
					for other in editor.data.objects:   # keep links to it
						if other.kind == "teleporter" and other.target == old:
							other.target = t
					x.name = t)
				_fill_props())
			_row("Name").add_child(le)
			var ob := OptionButton.new()
			var names := ["(nowhere)"]
			for other in editor.data.objects:
				if other.kind == "teleporter" and other != o:
					names.append(other.name)
			for n in names:
				ob.add_item(n)
			ob.select(maxi(0, names.find(o.target)))
			ob.item_selected.connect(func(k: int) -> void:
				change.call(func(x: Dictionary) -> void: x.target = "" if k == 0 else names[k]))
			_row("Goes to").add_child(ob)
			var hint := Label.new()
			hint.text = "Turned = the way you face when you arrive here"
			hint.add_theme_color_override("font_color", DIM)
			_props_box.add_child(hint)
		"model":
			_num(_row("Scale"), o.scale, 0.05, func(v: float) -> void: change.call(func(x: Dictionary) -> void: x.scale = v), 0.05, 20)
			var cb := CheckBox.new()
			cb.text = "Ghost (no collision)"
			cb.button_pressed = o.ghost
			cb.toggled.connect(func(on: bool) -> void: change.call(func(x: Dictionary) -> void: x.ghost = on))
			_props_box.add_child(cb)
	var row := HBoxContainer.new()
	_props_box.add_child(row)
	_btn(row, "Delete", func() -> void:
		editor.remove_object(i)
		_close_all())
	_btn(row, "Close (F)", _close_all)


## F while aiming: the pad launches the way you look, as fast as before.
func _aim_pad() -> void:
	var i := aiming_pad
	if i < 0 or i >= editor.data.objects.size() or editor.data.objects[i].kind != "pad":
		return
	var dir := -editor.camera.global_transform.basis.z
	var speed: float = maxf(editor.data.objects[i].vel.length(), 8.0)
	editor.change_object(i, func(x: Dictionary) -> void:
		x.vel = Vector3(snappedf(dir.x * speed, 0.5), snappedf(dir.y * speed, 0.5), snappedf(dir.z * speed, 0.5)))
	toast("Jump pad aimed: %s" % LevelData._v(editor.data.objects[i].vel))


# --------------------------------------------------------------------------- help (F1)

func _build_help() -> void:
	_help = _panel(Vector2(560, 0))
	_center(_help)
	var v := VBoxContainer.new()
	_help.add_child(v)
	_heading(v, "Level editor")
	var rows := [
		["WASD, mouse", "fly and look"],
		["Space / C", "up / down"],
		["Shift", "fly faster"],
		["Left click", "place what you hold, or break with the eraser (hold: keep going)"],
		["E", "eraser on / off"],
		["H", "half blocks on / off (0.5 m instead of 1 m)"],
		["Right click", "forget a started rectangle / box"],
		["Middle click", "pick what you look at (objects with their settings)"],
		["1-9, wheel", "hotbar"],
		["Tab", "mode: single / rectangle (2 corners) / box (2 corners, then the height) / ramp"],
		["Ramp mode", "click the bottom start, then where it should arrive (a wall top) or how far it runs"],
		["Q", "inventory: all blocks, models, objects"],
		["R", "turn a ramp or object (Shift: models by 15°)"],
		["F", "properties of an object (pad launch, teleporter, scale ...)"],
		["Ctrl+Z / Ctrl+Y", "undo / redo"],
		["Ctrl+S, F5", "save, play"],
		["Esc", "menu: open, save, new, bake nav, level name"],
	]
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 18)
	v.add_child(g)
	for r in rows:
		var a := Label.new()
		a.text = r[0]
		a.add_theme_color_override("font_color", YELLOW)
		g.add_child(a)
		var b := Label.new()
		b.text = r[1]
		g.add_child(b)
	var more := Label.new()
	more.text = "Blocks are 1 m and sit on whole metres; with half blocks (H) you place and break 0.5 m layers. Ramps rise away from you. Building past the edge makes the level bigger.\nNew block: draw assets/sprites/surface_<name>.png (a multiple of 8 pixels). New model: save a .bbmodel in assets/models/. Both show up in the inventory, and changes show up live."
	more.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	more.custom_minimum_size = Vector2(540, 0)
	more.add_theme_color_override("font_color", DIM)
	v.add_child(more)
