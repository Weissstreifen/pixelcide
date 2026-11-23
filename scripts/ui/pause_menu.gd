class_name PauseMenu
extends CanvasLayer
## Esc in a match: resume, options (volume, mouse sensitivity, gameplay toggles, controls, Feel Studio, crosshair), leave to the main menu, quit.

var _panel: PanelContainer
var _title: Label


var _main: VBoxContainer
var _options: VBoxContainer
var _switch: CheckBox
var _xhair: CrosshairEditor
var _keys: KeyBinds
var _sens: HSlider


func _ready() -> void:
	layer = 40
	visible = false
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	center.add_child(_panel)
	var pages := VBoxContainer.new()
	_panel.add_child(pages)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	UiStyle.style_heading(_title, UiStyle.FONT_H2)
	pages.add_child(_title)
	pages.add_theme_constant_override("separation", 12)

	# main page: Resume, Options, Leave to menu, Quit
	_main = VBoxContainer.new()
	_main.add_theme_constant_override("separation", 10)
	pages.add_child(_main)
	_button(_main, "Resume", close)
	_button(_main, "Options", func() -> void: _show_options(true))
	_button(_main, "Leave to menu", _leave)
	_button(_main, "Quit", func() -> void: get_tree().quit())

	# options page
	_options = VBoxContainer.new()
	_options.add_theme_constant_override("separation", 10)
	_options.visible = false
	pages.add_child(_options)
	var box := _options
	var vrow := HBoxContainer.new()
	var vl := Label.new()
	vl.text = "Volume"
	vrow.add_child(vl)
	var vol := HSlider.new()
	vol.min_value = 0.0
	vol.max_value = 1.0
	vol.step = 0.01
	vol.value = Tuning.f("game.volume")
	vol.custom_minimum_size = Vector2(190, 0)
	vol.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	vol.value_changed.connect(func(v: float) -> void:
		Sfx.set_volume(v)
		Sfx.play("pickup"))
	vrow.add_child(vol)
	box.add_child(vrow)
	# mouse sensitivity (degrees per pixel of mouse movement)
	var srow := HBoxContainer.new()
	var sl := Label.new()
	sl.text = "Mouse sensitivity"
	srow.add_child(sl)
	var sens := HSlider.new()
	_sens = sens
	sens.min_value = Settings.SENS_MIN
	sens.max_value = Settings.SENS_MAX
	sens.step = 0.005
	sens.value = Tuning.f("camera.sensitivity")
	sens.custom_minimum_size = Vector2(190, 0)
	sens.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	srow.add_child(sens)
	var sv := Label.new()
	sv.custom_minimum_size = Vector2(60, 0)
	sv.text = "%.3f" % sens.value
	srow.add_child(sv)
	sens.value_changed.connect(func(v: float) -> void:
		Settings.set_sensitivity(v)
		sv.text = "%.3f" % v)
	box.add_child(srow)
	# switch to picked-up weapons (off: you keep what you hold and switch with 1-3 / the wheel)
	var cfg := ConfigFile.new()
	cfg.load(Sfx.SETTINGS)
	Tuning.set_value("game.pickup_switch", bool(cfg.get_value("gameplay", "pickup_switch", false)))
	var sw := CheckBox.new()
	_switch = sw
	sw.text = "Automatically use new weapon"
	sw.button_pressed = Tuning.b("game.pickup_switch")
	sw.toggled.connect(func(on: bool) -> void:
		Tuning.set_value("game.pickup_switch", on)
		var c := ConfigFile.new()
		c.load(Sfx.SETTINGS)
		c.set_value("gameplay", "pickup_switch", on)
		c.save(Sfx.SETTINGS))
	box.add_child(sw)
	# the kill streak announcer
	Tuning.set_value("game.announcer", bool(cfg.get_value("gameplay", "announcer", true)))
	var an := CheckBox.new()
	an.text = "Announcer"
	an.button_pressed = Tuning.b("game.announcer")
	an.toggled.connect(func(on: bool) -> void:
		Tuning.set_value("game.announcer", on)
		var c := ConfigFile.new()
		c.load(Sfx.SETTINGS)
		c.set_value("gameplay", "announcer", on)
		c.save(Sfx.SETTINGS))
	box.add_child(an)
	if Game.studio_allowed():
		_button(box, "Feel Studio (F1)", func() -> void:
			visible = false
			Game.instance.studio.visible = true)
	_button(box, "Controls", func() -> void:
		visible = false
		_keys.open())
	_keys = KeyBinds.new()
	add_child(_keys)
	_keys.closed.connect(func() -> void:
		if Game.instance and Game.instance.hud:
			Game.instance.hud.refresh_hint()   # the hints show the new keys
		open()
		_show_options(true))
	_button(box, "Crosshair", func() -> void:
		visible = false
		_xhair.open())
	_xhair = CrosshairEditor.new()
	add_child(_xhair)
	_xhair.closed.connect(func() -> void:
		open()
		_show_options(true))
	_button(box, "Back", func() -> void: _show_options(false))


func _show_options(on: bool) -> void:
	_main.visible = not on
	_options.visible = on
	if on:
		_title.text = "Options"
	elif Game.instance:
		_title.text = "Menu" if Game.instance.net == null else "Menu (the match goes on)"


## Esc: from the options page back to the main page (true), else nothing to go back to (false).
func back() -> bool:
	if visible and _options.visible:
		_show_options(false)
		return true
	return false


func _button(box: Control, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(260, 40)
	b.pressed.connect(cb)
	box.add_child(b)


func open() -> void:
	if _switch:
		_switch.set_pressed_no_signal(Tuning.b("game.pickup_switch"))   # may have changed in the Feel Studio
	if _sens:
		_sens.set_value_no_signal(Tuning.f("camera.sensitivity"))
	_show_options(false)
	visible = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func close() -> void:
	visible = false
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _leave() -> void:
	var g := Game.instance
	if g.net:
		g.net.leave()
	get_tree().change_scene_to_file("res://scenes/menu.tscn")
