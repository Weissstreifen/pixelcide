class_name PauseMenu
extends CanvasLayer
## Esc in a match: resume, Feel Studio, leave to the main menu, quit.

var _panel: PanelContainer
var _title: Label


func _ready() -> void:
	layer = 40
	visible = false
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	_panel = PanelContainer.new()
	center.add_child(_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_panel.add_child(box)
	_title = Label.new()
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_title)
	_button(box, "Resume", close)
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
	if Game.studio_allowed():
		_button(box, "Feel Studio (F1)", func() -> void:
			visible = false
			Game.instance.studio.visible = true)
	_button(box, "Leave to menu", _leave)
	_button(box, "Quit", func() -> void: get_tree().quit())


func _button(box: Control, text: String, cb: Callable) -> void:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(260, 40)
	b.pressed.connect(cb)
	box.add_child(b)


func open() -> void:
	_title.text = "Menu" if Game.instance.net == null else "Menu (the match goes on)"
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
