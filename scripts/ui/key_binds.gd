class_name KeyBinds
extends CanvasLayer
## Options > Controls: every rebindable action with two key slots. Click a slot, then press a key or a mouse
## button (Esc cancels); right click clears a slot. Saved at once (Settings.bind); a key taken from another
## action is moved.

signal closed

var _slots := {}         # [action, slot] -> the Button that shows that key
var _waiting := []       # [action, slot] waiting for a key ([] = none)
var _hint: Label


func _ready() -> void:
	layer = 45
	visible = false
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 6)
	panel.add_child(form)
	var title := Label.new()
	title.text = "Controls"
	UiStyle.style_heading(title, UiStyle.FONT_H2)
	form.add_child(title)
	_hint = Label.new()
	_hint.modulate = UiStyle.DIM
	form.add_child(_hint)
	var cols := HBoxContainer.new()
	cols.add_theme_constant_override("separation", 36)
	form.add_child(cols)
	var grids: Array[GridContainer] = []
	for k in 2:   # left: movement, scores, chat; right: fire, zoom, reload, grenade, the weapons
		var grid := GridContainer.new()
		grid.columns = 1 + Settings.SLOTS   # action, key 1, key 2
		grid.add_theme_constant_override("h_separation", 10)
		grid.add_theme_constant_override("v_separation", 3)
		grid.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
		cols.add_child(grid)
		grids.append(grid)
	for row in Settings.BINDABLE:
		var action: String = row[0]
		var grid := grids[int(row[2])]
		var l := Label.new()
		l.text = row[1]
		l.custom_minimum_size = Vector2(210, 0)
		grid.add_child(l)
		for slot in Settings.SLOTS:
			var b := Button.new()
			b.custom_minimum_size = Vector2(160, 30)
			b.focus_mode = Control.FOCUS_NONE   # Space / Enter must not press it again while it waits
			b.pressed.connect(func() -> void: _wait_for(action, slot))
			b.gui_input.connect(func(e: InputEvent) -> void:
				if _waiting.is_empty() and e is InputEventMouseButton and e.pressed and e.button_index == MOUSE_BUTTON_RIGHT:
					Settings.bind(action, slot, null)
					_refresh())
			grid.add_child(b)
			_slots[[action, slot]] = b
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	form.add_child(buttons)
	var reset := Button.new()
	reset.text = "Reset to defaults"
	reset.custom_minimum_size = Vector2(240, 40)
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void:
		_waiting = []
		Settings.reset_keys()
		_refresh())
	buttons.add_child(reset)
	var back := Button.new()
	back.text = "Back"
	back.custom_minimum_size = Vector2(240, 40)
	back.focus_mode = Control.FOCUS_NONE
	back.pressed.connect(close)
	buttons.add_child(back)
	_refresh()


func _wait_for(action: String, slot: int) -> void:
	_waiting = [action, slot]
	_refresh()


func _refresh() -> void:
	for key in _slots:
		var b: Button = _slots[key]
		if key == _waiting:
			b.text = "press a key ..."
		else:
			var t := Settings.slot_text(key[0], key[1])
			b.text = t if t != "" else "-"
	_hint.text = "Esc cancels" if not _waiting.is_empty() \
		else "Click a slot, then press a key or mouse button. Right click clears a slot."


## While waiting, the next key or mouse button becomes the binding (before the game sees it).
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _waiting.is_empty():
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		return
	var take := false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			_waiting = []
			_refresh()
			get_viewport().set_input_as_handled()
			return
		take = true
	elif event is InputEventMouseButton and event.pressed:
		# the wheel switches weapons; it is not a binding
		take = not event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]
	if take:
		Settings.bind(_waiting[0], _waiting[1], event)
		_waiting = []
		_refresh()
		get_viewport().set_input_as_handled()


func open() -> void:
	_waiting = []
	_refresh()
	visible = true


func close() -> void:
	_waiting = []
	visible = false
	closed.emit()
