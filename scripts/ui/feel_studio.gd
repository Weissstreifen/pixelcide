class_name FeelStudio
extends CanvasLayer
## In-game tuning panel (F1). Every value in Tuning gets a live control.
## Click into the game to test (panel stays open), Esc to get the mouse back.

signal restart_requested

const WIDTH := 470

var _panel: PanelContainer
var _tabs: TabContainer
var _status: Label
var _presets: OptionButton
var _preset_name: LineEdit
var _rows := {}   # key -> {control, reset, label}
var _preview: PatternPreview
var _preview_label: Label
var _filter: LineEdit
var _syncing := false


func _ready() -> void:
	layer = 20
	_panel = PanelContainer.new()
	_panel.set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	_panel.offset_left = -WIDTH
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.07, 0.08, 0.14, 0.94)
	sb.border_color = Color("ffa300")
	sb.border_width_left = 3
	sb.content_margin_left = 10
	sb.content_margin_right = 10
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)

	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	_panel.add_child(v)

	var title := Label.new()
	title.text = "FEEL STUDIO"
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color("ffa300"))
	v.add_child(title)
	var help := Label.new()
	help.text = "Click the game to test, Esc to come back. F1 closes."
	help.add_theme_font_size_override("font_size", 12)
	help.modulate = Color(1, 1, 1, 0.6)
	v.add_child(help)

	var row1 := HBoxContainer.new()
	v.add_child(row1)
	_button(row1, "Save", _on_save, "Write changed values to data/tuning.json (committable)")
	_button(row1, "Revert", _on_revert, "Reload the saved values")
	_button(row1, "Reset tab", _on_reset_tab, "Reset all values in the current tab to code defaults")
	_button(row1, "Reset all", _on_reset_all, "Reset everything to code defaults")
	_button(row1, "Restart", func() -> void: restart_requested.emit(), "Restart the match (applies bot count)")

	var row2 := HBoxContainer.new()
	v.add_child(row2)
	_presets = OptionButton.new()
	_presets.custom_minimum_size.x = 140
	_presets.tooltip_text = "Presets in data/presets/"
	row2.add_child(_presets)
	_button(row2, "Load", _on_load_preset, "Load the selected preset")
	_preset_name = LineEdit.new()
	_preset_name.placeholder_text = "preset name"
	_preset_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row2.add_child(_preset_name)
	_button(row2, "Save as", _on_save_preset, "Save current values as a preset")

	_filter = LineEdit.new()
	_filter.placeholder_text = "filter values..."
	_filter.text_changed.connect(_apply_filter)
	v.add_child(_filter)

	_status = Label.new()
	_status.add_theme_font_size_override("font_size", 12)
	_status.modulate = Color("00e436")
	v.add_child(_status)

	_tabs = TabContainer.new()
	_tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	v.add_child(_tabs)
	for sec in Tuning.SECTIONS:
		_build_section(sec[0], sec[1])
	_build_pattern_tab()

	_refresh_presets()
	Tuning.reloaded.connect(_sync_all)
	Tuning.changed.connect(_sync_key)
	visible = false


func _button(parent: Control, text: String, cb: Callable, tip := "") -> Button:
	var b := Button.new()
	b.text = text
	b.tooltip_text = tip
	b.pressed.connect(cb)
	parent.add_child(b)
	return b


func _build_section(sec: String, label: String) -> void:
	var scroll := ScrollContainer.new()
	scroll.name = sec
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	_tabs.set_tab_title(_tabs.get_tab_count() - 1, label)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	for key in Tuning.keys_in(sec):
		list.add_child(_build_row(key))


func _build_row(key: String) -> Control:
	var d := Tuning.def(key)
	var row := HBoxContainer.new()
	row.name = key
	row.tooltip_text = d.desc
	var lab := Label.new()
	lab.text = (key.get_slice(".", 0) + ": " if key in Tuning.BLAST_KEYS else "") + key.get_slice(".", 1).replace("_", " ")
	lab.custom_minimum_size.x = 150
	lab.tooltip_text = "%s\n\n%s   (default: %s)" % [d.desc, key, str(d.default)]
	lab.mouse_filter = Control.MOUSE_FILTER_PASS
	lab.clip_text = true
	row.add_child(lab)
	var ctrl: Control
	var def: Variant = d.default
	if def is bool:
		var cb := CheckBox.new()
		cb.button_pressed = Tuning.b(key)
		cb.toggled.connect(func(on: bool) -> void: _set_tuning(key, on))
		cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ctrl = cb
		row.add_child(cb)
	elif def is String:
		var ob := OptionButton.new()
		for o in d.options:
			ob.add_item(o)
		ob.select(d.options.find(Tuning.s(key)))
		ob.item_selected.connect(func(idx: int) -> void: _set_tuning(key, d.options[idx]))
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ctrl = ob
		row.add_child(ob)
	else:
		var slider := HSlider.new()
		slider.min_value = d.min
		slider.max_value = d.max
		slider.step = d.step
		slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value = float(Tuning.get_value(key))
		row.add_child(slider)
		var spin := SpinBox.new()
		spin.min_value = d.min
		spin.max_value = d.max
		spin.step = d.step
		spin.allow_greater = true
		spin.allow_lesser = true
		spin.custom_minimum_size.x = 92
		spin.value = float(Tuning.get_value(key))
		spin.select_all_on_focus = true
		row.add_child(spin)
		slider.value_changed.connect(func(val: float) -> void:
			if not _syncing:
				_set_tuning(key, val))
		spin.value_changed.connect(func(val: float) -> void:
			if not _syncing:
				_set_tuning(key, val))
		ctrl = slider
		_rows[key] = {"control": slider, "spin": spin}
	var reset := Button.new()
	reset.text = "R"
	reset.tooltip_text = "Reset to default (%s)" % str(def)
	reset.pressed.connect(func() -> void: Tuning.reset(key))
	row.add_child(reset)
	if not _rows.has(key):
		_rows[key] = {"control": ctrl}
	_rows[key]["reset"] = reset
	_rows[key]["label"] = lab
	_rows[key]["row"] = row
	_style_row(key)
	return row


func _set_tuning(key: String, val: Variant) -> void:
	Tuning.set_value(key, val)


func _sync_key(key: String) -> void:
	if not _rows.has(key):
		return
	_syncing = true
	var r: Dictionary = _rows[key]
	var c: Control = r.control
	var val: Variant = Tuning.get_value(key)
	if c is CheckBox:
		(c as CheckBox).set_pressed_no_signal(bool(val))
	elif c is OptionButton:
		(c as OptionButton).select(Tuning.def(key).options.find(str(val)))
	elif c is HSlider:
		(c as HSlider).set_value_no_signal(float(val))
		(r.spin as SpinBox).set_value_no_signal(float(val))
	_syncing = false
	_style_row(key)


func _sync_all() -> void:
	for key in _rows:
		_sync_key(key)


func _style_row(key: String) -> void:
	var r: Dictionary = _rows[key]
	var changed := not Tuning.is_default(key)
	(r.label as Label).add_theme_color_override("font_color", Color("ffec27") if changed else Color(0.85, 0.85, 0.9))
	(r.reset as Button).disabled = not changed


func _apply_filter(text: String) -> void:
	var t := text.strip_edges().to_lower()
	for key in _rows:
		(_rows[key].row as Control).visible = t.is_empty() or key.to_lower().contains(t) \
				or Tuning.def(key).desc.to_lower().contains(t)


# --------------------------------------------------------------------------- pattern tab

func _build_pattern_tab() -> void:
	var scroll := ScrollContainer.new()
	scroll.name = "Hit Pattern"
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_tabs.add_child(scroll)
	var v := VBoxContainer.new()
	v.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(v)
	_preview = PatternPreview.new()
	_preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL

	var r1 := HBoxContainer.new()
	v.add_child(r1)
	var wsel := OptionButton.new()
	for id in Weapons.IDS:
		wsel.add_item(Weapons.NAMES[id])
	wsel.select(Weapons.slot_of(_preview.weapon))
	wsel.item_selected.connect(func(i: int) -> void:
		_preview.weapon = Weapons.IDS[i]
		_preview.shots = 1 if Weapons.IDS[i] in ["shotgun", "sniper"] else 10
		shots_spin.value = _preview.shots
		_preview.queue_redraw())
	r1.add_child(wsel)
	var stance := OptionButton.new()
	for s in ["standing", "moving", "air", "crouch"]:
		stance.add_item(s)
	stance.item_selected.connect(func(i: int) -> void:
		_preview.stance = stance.get_item_text(i)
		_preview.queue_redraw())
	r1.add_child(stance)
	_button(r1, "Re-roll", func() -> void:
		_preview.seed_value += 1
		_preview.queue_redraw())

	var r2 := HBoxContainer.new()
	v.add_child(r2)
	var dl := Label.new()
	dl.text = "distance"
	r2.add_child(dl)
	var ds := HSlider.new()
	ds.min_value = 2
	ds.max_value = 120
	ds.step = 1
	ds.value = _preview.distance
	ds.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	ds.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ds.value_changed.connect(func(x: float) -> void:
		_preview.distance = x
		_preview.queue_redraw())
	r2.add_child(ds)
	var sl := Label.new()
	sl.text = "shots"
	r2.add_child(sl)
	shots_spin = SpinBox.new()
	shots_spin.min_value = 1
	shots_spin.max_value = 60
	shots_spin.value = _preview.shots
	shots_spin.value_changed.connect(func(x: float) -> void:
		_preview.shots = int(x)
		_preview.queue_redraw())
	r2.add_child(shots_spin)

	v.add_child(_preview)
	_preview_label = Label.new()
	_preview_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_preview_label.add_theme_font_size_override("font_size", 12)
	v.add_child(_preview_label)
	var note := Label.new()
	note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	note.add_theme_font_size_override("font_size", 12)
	note.modulate = Color(1, 1, 1, 0.6)
	note.text = "Simulates a burst with bloom, recoil and recovery against a front-facing paper target aimed at the chest. Colors go yellow -> red with shot order. Tweak values in the weapon tabs and watch this update live. Impact decals in the world (Game tab: decal life) show real patterns too."
	v.add_child(note)

var shots_spin: SpinBox


func _process(_delta: float) -> void:
	if visible and _preview and _preview.is_visible_in_tree():
		_preview_label.text = _preview.result_text()


# --------------------------------------------------------------------------- buttons

func _on_save() -> void:
	if Game.instance and Game.instance.net:
		_status.text = "Online the server's rules are active: saving is off (changes are local and gone when you leave)"
		return
	var path := Tuning.save()
	_status.text = "Saved %d changed values to %s" % [Tuning.to_dict().size(), path]


func _on_revert() -> void:
	Tuning.load_saved()
	_status.text = "Reverted to saved values"


func _on_reset_tab() -> void:
	var idx := _tabs.current_tab
	if idx < Tuning.SECTIONS.size():
		Tuning.reset_section(Tuning.SECTIONS[idx][0])
		_status.text = "Reset " + Tuning.SECTIONS[idx][1]


func _on_reset_all() -> void:
	Tuning.reset_all()
	_status.text = "Everything reset to defaults (not saved yet)"


func _refresh_presets() -> void:
	_presets.clear()
	for p in Tuning.list_presets():
		_presets.add_item(p)


func _on_load_preset() -> void:
	if _presets.item_count == 0 or _presets.selected < 0:
		return
	var n := _presets.get_item_text(_presets.selected)
	Tuning.load_preset(n)
	_status.text = "Loaded preset " + n


func _on_save_preset() -> void:
	var path := Tuning.save_preset(_preset_name.text)
	if path.is_empty():
		_status.text = "Enter a preset name first"
		return
	_refresh_presets()
	_status.text = "Saved preset to " + path


func is_over_panel(pos: Vector2) -> bool:
	return visible and _panel.get_global_rect().has_point(pos)
