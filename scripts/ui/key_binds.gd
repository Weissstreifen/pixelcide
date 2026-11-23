class_name KeyBinds
extends CanvasLayer
## Esc menu > Options > Controls: every rebindable action with its keys. Click one, then press a key or a
## mouse button (Esc cancels). Saved at once (Settings.bind); a key taken from another action is moved.

signal closed

var _rows := {}          # action -> the Button that shows its keys
var _waiting := ""       # the action waiting for a key ("" = none)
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
	var grid := GridContainer.new()
	grid.columns = 4   # two columns of [action, keys] so it fits the screen
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 4)
	form.add_child(grid)
	for row in Settings.BINDABLE:
		var action: String = row[0]
		var l := Label.new()
		l.text = row[1]
		l.custom_minimum_size = Vector2(230, 0)
		grid.add_child(l)
		var b := Button.new()
		b.custom_minimum_size = Vector2(200, 32)
		b.focus_mode = Control.FOCUS_NONE   # Space / Enter must not press it again while it waits
		b.pressed.connect(func() -> void: _wait_for(action))
		grid.add_child(b)
		_rows[action] = b
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 10)
	form.add_child(buttons)
	var reset := Button.new()
	reset.text = "Reset to defaults"
	reset.custom_minimum_size = Vector2(240, 40)
	reset.focus_mode = Control.FOCUS_NONE
	reset.pressed.connect(func() -> void:
		_waiting = ""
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


func _wait_for(action: String) -> void:
	_waiting = action
	_refresh()


func _refresh() -> void:
	for action in _rows:
		var b: Button = _rows[action]
		b.text = "press a key ..." if action == _waiting else Settings.action_text(action)
	_hint.text = "Esc cancels" if _waiting != "" else "Click an action, then press a key or mouse button"


## While waiting, the next key or mouse button becomes the binding (before the game sees it).
func _input(event: InputEvent) -> void:
	if not visible:
		return
	if _waiting == "":
		if event is InputEventKey and event.pressed and event.physical_keycode == KEY_ESCAPE:
			close()
			get_viewport().set_input_as_handled()
		return
	var take := false
	if event is InputEventKey and event.pressed and not event.echo:
		if event.physical_keycode == KEY_ESCAPE or event.keycode == KEY_ESCAPE:
			_waiting = ""
			_refresh()
			get_viewport().set_input_as_handled()
			return
		take = true
	elif event is InputEventMouseButton and event.pressed:
		# the wheel switches weapons; it is not a binding
		take = not event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN, MOUSE_BUTTON_WHEEL_LEFT, MOUSE_BUTTON_WHEEL_RIGHT]
	if take:
		Settings.bind(_waiting, event)
		_waiting = ""
		_refresh()
		get_viewport().set_input_as_handled()


func open() -> void:
	_waiting = ""
	_refresh()
	visible = true


func close() -> void:
	_waiting = ""
	visible = false
	closed.emit()
