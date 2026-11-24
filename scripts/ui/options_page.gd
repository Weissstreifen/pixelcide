class_name OptionsPage
extends VBoxContainer
## The options (one list for the start menu and the Esc menu): volume, mouse sensitivity, the gameplay
## toggles, and buttons for Controls (key bindings), Crosshair and (when allowed) the Feel Studio.
## Everything is saved at once (Settings / Sfx). The owner opens the editors on the signals.

signal controls_requested
signal crosshair_requested
signal studio_requested
signal back_requested

var _vol: HSlider
var _sens: HSlider
var _sens_label: Label
var _switch: CheckBox
var _announcer: CheckBox


func _init(with_studio := false) -> void:
	add_theme_constant_override("separation", 10)
	Settings.apply()   # the saved values (the start menu runs before any match applied them)
	_vol = _slider("Volume", 0.0, 1.0, 0.01, Tuning.f("game.volume"))
	_vol.value_changed.connect(func(v: float) -> void:
		Sfx.set_volume(v)
		Sfx.play("pickup"))
	_sens = _slider("Mouse sensitivity", Settings.SENS_MIN, Settings.SENS_MAX, 0.005, Tuning.f("camera.sensitivity"))
	_sens_label = Label.new()
	_sens_label.custom_minimum_size = Vector2(60, 0)
	_sens.get_parent().add_child(_sens_label)
	_sens.value_changed.connect(func(v: float) -> void:
		Settings.set_sensitivity(v)
		_sens_label.text = "%.3f" % v)
	# switch to picked-up weapons (off: you keep what you hold and switch with 1-3 / the wheel)
	_switch = _check("Automatically use new weapon", "pickup_switch")
	_announcer = _check("Announcer", "announcer")
	_button("Controls", controls_requested.emit)
	_button("Crosshair", crosshair_requested.emit)
	if with_studio:
		_button("Feel Studio (F1)", studio_requested.emit)
	_button("Back", back_requested.emit)
	refresh()


## Shows the current values (they may have changed elsewhere, e.g. in the Feel Studio).
func refresh() -> void:
	_vol.set_value_no_signal(Tuning.f("game.volume"))
	_sens.set_value_no_signal(Tuning.f("camera.sensitivity"))
	_sens_label.text = "%.3f" % _sens.value
	_switch.set_pressed_no_signal(Tuning.b("game.pickup_switch"))
	_announcer.set_pressed_no_signal(Tuning.b("game.announcer"))


func _slider(text: String, mn: float, mx: float, step: float, value: float) -> HSlider:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = text
	l.custom_minimum_size = Vector2(200, 0)
	row.add_child(l)
	var s := HSlider.new()
	s.min_value = mn
	s.max_value = mx
	s.step = step
	s.value = value
	s.custom_minimum_size = Vector2(190, 0)
	s.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(s)
	add_child(row)
	return s


func _check(text: String, key: String) -> CheckBox:
	var c := CheckBox.new()
	c.text = text
	c.toggled.connect(func(on: bool) -> void: Settings.set_gameplay(key, on))
	add_child(c)
	return c


func _button(text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(260, 40)
	b.pressed.connect(cb)
	add_child(b)
