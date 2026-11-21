class_name CrosshairEditor
extends CanvasLayer
## Esc menu > Crosshair: shape, color, size, thickness, gap, outline and spread, with a live preview on a
## few backgrounds (bright, dark, mixed). Saved at once (Crosshair.save_settings).

signal closed

var _preview: Control


func _ready() -> void:
	layer = 45
	visible = false
	Crosshair.load_settings()
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	panel.add_child(row)
	var form := VBoxContainer.new()
	form.add_theme_constant_override("separation", 8)
	form.custom_minimum_size = Vector2(300, 0)
	row.add_child(form)
	var title := Label.new()
	title.text = "Crosshair"
	title.add_theme_font_size_override("font_size", 22)
	form.add_child(title)

	var style := OptionButton.new()
	for s in Crosshair.STYLES:
		style.add_item(Crosshair.STYLE_NAMES[s])
	style.selected = Crosshair.STYLES.find(Crosshair.style)
	style.item_selected.connect(func(i: int) -> void:
		Crosshair.style = Crosshair.STYLES[i]
		_changed())
	_field(form, "Shape", style)

	var col := ColorPickerButton.new()
	col.color = Crosshair.color
	col.custom_minimum_size = Vector2(120, 28)
	col.color_changed.connect(func(c: Color) -> void:
		Crosshair.color = c
		_changed())
	_field(form, "Color", col)
	var swatches := HBoxContainer.new()
	for hex in ["ffffff", "00e436", "29adff", "ffec27", "ff004d", "ff77a8", "00ffff"]:
		var b := Button.new()
		b.custom_minimum_size = Vector2(26, 22)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(hex)
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.pressed.connect(func() -> void:
			Crosshair.color = Color(hex, Crosshair.color.a)
			col.color = Crosshair.color
			_changed())
		swatches.add_child(b)
	form.add_child(swatches)

	_slider(form, "Size", 1, 30, 1, Crosshair.size, func(v: float) -> void: Crosshair.size = v)
	_slider(form, "Thickness", 1, 8, 1, Crosshair.thickness, func(v: float) -> void: Crosshair.thickness = v)
	_slider(form, "Gap", 0, 20, 1, Crosshair.gap, func(v: float) -> void: Crosshair.gap = v)
	_slider(form, "Opacity", 0.2, 1, 0.05, Crosshair.color.a, func(v: float) -> void: Crosshair.color.a = v)
	_check(form, "Black outline", Crosshair.outline, func(on: bool) -> void: Crosshair.outline = on)
	_check(form, "Opens with the weapon's spread", Crosshair.spread, func(on: bool) -> void: Crosshair.spread = on)

	var buttons := HBoxContainer.new()
	var reset := Button.new()
	reset.text = "Default"
	reset.pressed.connect(func() -> void:
		var c := ConfigFile.new()
		c.load(Crosshair.CFG)
		if c.has_section("crosshair"):
			c.erase_section("crosshair")
			c.save(Crosshair.CFG)
		Crosshair.style = "plus_dot"
		Crosshair.color = Color(1, 1, 1, 0.9)
		Crosshair.size = 8.0
		Crosshair.thickness = 2.0
		Crosshair.gap = 4.0
		Crosshair.outline = true
		Crosshair.spread = true
		close()
		open())
	buttons.add_child(reset)
	var done := Button.new()
	done.text = "Done"
	done.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	done.pressed.connect(close)
	buttons.add_child(done)
	form.add_child(buttons)

	# preview: the crosshair on bright, dark and busy backgrounds
	_preview = Control.new()
	_preview.custom_minimum_size = Vector2(300, 300)
	_preview.draw.connect(_draw_preview.bind(_preview))
	row.add_child(_preview)


func _unhandled_input(event: InputEvent) -> void:
	if visible and event.is_action_pressed("release_mouse"):
		close()
		get_viewport().set_input_as_handled()


func open() -> void:
	# rebuild so the controls show the current values
	for c in get_children():
		c.queue_free()
	_ready()
	visible = true


func close() -> void:
	visible = false
	closed.emit()


func _changed() -> void:
	Crosshair.save_settings()
	_preview.queue_redraw()


func _draw_preview(pv: Control) -> void:
	var s := pv.size
	var cells := [Color("fff1e8"), Color("1d2b53"), Color("008751"), Color("ab5236")]
	var h := s.y / 2.0
	var w := s.x / 2.0
	for k in 4:
		pv.draw_rect(Rect2(Vector2((k % 2) * w, (k / 2) * h), Vector2(w, h)), cells[k])
		Crosshair.draw(pv, Vector2((k % 2) * w + w * 0.5, (k / 2) * h + h * 0.5), 0.0)


func _field(form: Control, label: String, ctl: Control) -> void:
	var r := HBoxContainer.new()
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(90, 0)
	r.add_child(l)
	ctl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	r.add_child(ctl)
	form.add_child(r)


func _slider(form: Control, label: String, mn: float, mx: float, step: float, value: float, set_fn: Callable) -> void:
	var sl := HSlider.new()
	sl.min_value = mn
	sl.max_value = mx
	sl.step = step
	sl.value = value
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.value_changed.connect(func(v: float) -> void:
		set_fn.call(v)
		_changed())
	_field(form, label, sl)


func _check(form: Control, label: String, on: bool, set_fn: Callable) -> void:
	var cb := CheckBox.new()
	cb.text = label
	cb.button_pressed = on
	cb.toggled.connect(func(v: bool) -> void:
		set_fn.call(v)
		_changed())
	form.add_child(cb)
