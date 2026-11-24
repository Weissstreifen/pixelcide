class_name MainMenu
extends Control
## Start screen: your name (click it to edit name and color) above Play / Options / Exit. Play: Ranked (not
## yet), Online (join a server), Offline (against bots, pick a level). Options: the same list as the Esc menu.
## Command line runs (--level, --connect, --soak, --autoshot, --bake-nav) skip it.

const SETTINGS := "user://player.cfg"
const SKIP_ARGS := ["--level", "--connect", "--soak", "--autoshot", "--bake-nav"]

var _name: LineEdit
var _address: LineEdit
var _level: OptionButton
var _status: Label
var _color := 0
var _swatches: Array[Button] = []
var _levels: PackedStringArray = []
var _title: HBoxContainer
var _bob_t := 0.0
var _pages := {}          # name -> the page's panel
var _back := {}           # name -> the page Esc goes back to
var _current := ""
var _name_button: Button
var _name_label: RichTextLabel
var _options: OptionsPage
var _keys: KeyBinds
var _xhair: CrosshairEditor
var _mid: Control
var _backdrop: MenuBackdrop


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--edit":
			get_tree().change_scene_to_file.call_deferred("res://scenes/editor.tscn")
			return
		if a == "--sprites":
			get_tree().change_scene_to_file.call_deferred("res://scenes/sprite_lab.tscn")
			return
		for s in SKIP_ARGS:
			if a == s or a.begins_with(s + "="):
				get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")
				return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	InputSetup.register()   # the key actions (+ the player's bindings) for Options > Controls
	set_anchors_preset(Control.PRESET_FULL_RECT)
	# behind everything: a random map with a slowly circling camera, dimmed so the panels stay readable
	_backdrop = MenuBackdrop.new()
	add_child(_backdrop)
	var dim := UiStyle.canvas()
	dim.color = Color(UiStyle.BG, 0.35)
	add_child(dim)
	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)

	var page := VBoxContainer.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override("separation", 0)
	add_child(page)
	var top_gap := Control.new()
	top_gap.custom_minimum_size = Vector2(0, 48)
	page.add_child(top_gap)

	# title: PAPER ARENA in the eight colors, the letters bob in steps
	_title = UiStyle.rainbow("PAPER ARENA", UiStyle.FONT_TITLE * 3 / 2)   # 108: whole font pixels
	page.add_child(_title)

	var mid := CenterContainer.new()
	mid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	page.add_child(mid)
	var pages := VBoxContainer.new()   # the pages, one shown at a time
	mid.add_child(pages)

	# home: your name (click: the name editor), Play, Options, Exit
	var home := _page(pages, "home", "")
	_name_button = Button.new()
	_name_button.custom_minimum_size = Vector2(360, 64)
	_name_button.focus_mode = Control.FOCUS_NONE
	_name_button.tooltip_text = "Change your name and color"
	_name_button.pressed.connect(func() -> void: _show("name"))
	home.add_child(_name_button)
	_name_label = RichTextLabel.new()
	_name_label.bbcode_enabled = true
	_name_label.scroll_active = false
	_name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_name_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_name_label.offset_top = 14
	_style_name(_name_label)
	_name_button.add_child(_name_label)
	home.add_child(_big_button("Play", func() -> void: _show("play"), true))
	home.add_child(_big_button("Options", func() -> void: _show("options")))
	home.add_child(_big_button("Exit", func() -> void:
		_save()
		get_tree().quit()))

	# name: name and color
	var lbox := _page(pages, "name", "PLAYER", UiStyle.S[3], "home")
	lbox.add_child(UiStyle.caption("Name"))
	_name = LineEdit.new()
	_name.text = cfg.get_value("player", "name", "Player")
	_name.max_length = 200
	_name.placeholder_text = "Name"
	lbox.add_child(_name)
	var preview := RichTextLabel.new()
	preview.bbcode_enabled = true
	preview.fit_content = true
	preview.scroll_active = false
	_style_name(preview)
	lbox.add_child(preview)
	var upd := func(t: String) -> void: preview.text = PlayerName.clean(t)
	_name.text_changed.connect(upd)
	upd.call(_name.text)
	var hint := UiStyle.caption("[color=#ff4d6d]..[/color]  [rainbow]..[/rainbow]  [wave]..[/wave]")
	lbox.add_child(hint)
	lbox.add_child(UiStyle.caption("Color"))
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 12)
	grid.add_theme_constant_override("v_separation", 12)
	lbox.add_child(grid)
	_color = int(cfg.get_value("player", "color", 0))
	for k in Tiles.TEAM_COLORS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(48, 36)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_pick_color.bind(k))
		grid.add_child(b)
		_swatches.append(b)
	_pick_color(_color)
	lbox.add_child(_big_button("Done", func() -> void: _show("home"), true))

	# play: Ranked (not yet), Online, Offline
	var play := _page(pages, "play", "PLAY", UiStyle.S[2], "home")
	var ranked := _big_button("Ranked", func() -> void: pass)
	ranked.disabled = true
	ranked.tooltip_text = "Coming soon"
	play.add_child(ranked)
	play.add_child(_big_button("Online", func() -> void: _show("online")))
	play.add_child(_big_button("Offline", func() -> void: _show("offline")))
	play.add_child(_big_button("Back", func() -> void: _show("home")))

	# online: join a server
	var online := _page(pages, "online", "ONLINE", UiStyle.S[2], "play")
	online.add_child(UiStyle.caption("Server"))
	_address = LineEdit.new()
	_address.text = cfg.get_value("online", "address", "127.0.0.1:27500")
	_address.placeholder_text = "host:port"
	_address.text_submitted.connect(func(_t: String) -> void: _join())
	online.add_child(_address)
	online.add_child(_big_button("Join server", _join, true))
	_status = Label.new()
	_status.add_theme_color_override("font_color", UiStyle.S[0])
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	online.add_child(_status)
	online.add_child(_big_button("Back", func() -> void: _show("play")))

	# offline: against bots, pick a level
	var offline := _page(pages, "offline", "OFFLINE", UiStyle.S[2], "play")
	offline.add_child(UiStyle.caption("Against bots"))
	_level = OptionButton.new()
	for f in DirAccess.get_files_at("res://levels"):
		if f.ends_with(".level"):
			_levels.append("res://levels/" + f)
			_level.add_item(f.get_basename())
	var last_level: String = cfg.get_value("offline", "level", "res://levels/arena_01.level")
	_level.select(maxi(0, _levels.find(last_level)))
	offline.add_child(_level)
	offline.add_child(_big_button("Play", _play_offline, true))
	offline.add_child(_big_button("Back", func() -> void: _show("play")))

	# options: the same list as in the Esc menu; Controls and Crosshair open over the menu
	var opts := _page(pages, "options", "OPTIONS", UiStyle.S[4], "home")
	_options = OptionsPage.new(false)
	opts.add_child(_options)
	_options.back_requested.connect(func() -> void: _show("home"))
	_keys = KeyBinds.new()
	add_child(_keys)
	_xhair = CrosshairEditor.new()
	add_child(_xhair)
	_options.controls_requested.connect(func() -> void:
		pages.visible = false
		_keys.open())
	_options.crosshair_requested.connect(func() -> void:
		pages.visible = false
		_xhair.open())
	for ed: CanvasLayer in [_keys, _xhair]:
		ed.closed.connect(func() -> void:
			pages.visible = true
			_options.refresh())
	_mid = pages   # hidden while Controls / Crosshair are open (the layout keeps its space)
	_show("home")

	# bottom: the Weissstreifen mark; level editor, sprite lab
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 18)
	var bottom_margin := MarginContainer.new()
	for side in ["left", "right", "bottom"]:
		bottom_margin.add_theme_constant_override("margin_" + side, 30)
	bottom_margin.add_child(bottom)
	page.add_child(bottom_margin)
	var logo := TextureRect.new()
	logo.texture = load("res://assets/ui/logo.png")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	logo.custom_minimum_size = Vector2(102, 102)   # x1; the logo is 102 x 102
	bottom.add_child(logo)
	var by := UiStyle.caption("weissstreifen")
	by.size_flags_vertical = Control.SIZE_SHRINK_END
	bottom.add_child(by)
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(spacer)
	var editor := _button("Level editor", func() -> void:
		_save()
		get_tree().change_scene_to_file("res://scenes/editor.tscn"))
	editor.size_flags_vertical = Control.SIZE_SHRINK_END
	bottom.add_child(editor)
	if OS.has_feature("editor") or DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(Tiles.DIR)):
		var lab := _button("Sprite lab", func() -> void:
			_save()
			get_tree().change_scene_to_file("res://scenes/sprite_lab.tscn"))
		lab.size_flags_vertical = Control.SIZE_SHRINK_END
		bottom.add_child(lab)


## The title letters bob one art pixel up and down, in steps (stepped motion, like sprites).
func _process(delta: float) -> void:
	if _title == null:
		return
	_bob_t += delta
	var step := floorf(_bob_t / 0.15)
	var k := 0
	for l: Control in _title.get_children():
		var y := roundf(sin(step * 0.5 + k * 0.7)) * UiStyle.PX
		l.position.y = y
		k += 1


## A page: a framed panel with an optional heading; returns the box to fill. `back`: where Esc goes.
func _page(parent: Control, id: String, heading: String, color := UiStyle.ACCENT, back := "") -> VBoxContainer:
	var panel := UiStyle.panel()
	panel.custom_minimum_size = Vector2(460, 0)
	parent.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)
	if heading != "":
		box.add_child(UiStyle.heading(heading, UiStyle.FONT_H2, color))
	_pages[id] = panel
	_back[id] = back
	return box


func _show(id: String) -> void:
	if _current == "name" and id != "name":
		_save()   # leaving the name editor keeps the name
	_current = id
	for k in _pages:
		_pages[k].visible = k == id
	if id == "home":
		_name_label.text = "[center]%s[/center]" % PlayerName.clean(_player_name())
	elif id == "online":
		_address.grab_focus()
	elif id == "options":
		_options.refresh()


## Esc: one page back (the key / crosshair editors handle their own Esc).
func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_ESCAPE:
		if _mid and _mid.visible and _back.get(_current, "") != "":
			_show(_back[_current])
			get_viewport().set_input_as_handled()


func _style_name(l: RichTextLabel) -> void:
	l.add_theme_font_size_override("normal_font_size", 27)
	l.add_theme_font_size_override("bold_font_size", 27)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", UiStyle.OUTLINE)


func _big_button(text: String, cb: Callable, accent := false) -> Button:
	var b := _button(text, cb, accent)
	b.custom_minimum_size = Vector2(360, 48)
	return b


func _button(text: String, cb: Callable, accent := false) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(180, 0)
	if accent:
		b.theme_type_variation = "AccentButton"
	b.pressed.connect(cb)
	return b


func _pick_color(k: int) -> void:
	_color = k
	for i in _swatches.size():
		# a flat swatch with the dark outline; the picked one has the highlight frame
		var sb := StyleBoxFlat.new()
		sb.bg_color = Tiles.TEAM_COLORS[i]
		sb.set_border_width_all(UiStyle.PX * (2 if i == k else 1))
		sb.border_color = UiStyle.HIGHLIGHT if i == k else UiStyle.OUTLINE
		sb.anti_aliasing = false
		for st in ["normal", "hover", "pressed", "hover_pressed", "focus"]:
			_swatches[i].add_theme_stylebox_override(st, sb)


func _save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("player", "name", _name.text.strip_edges())
	cfg.set_value("player", "color", _color)
	cfg.set_value("online", "address", _address.text.strip_edges())
	if _level.selected >= 0 and _level.selected < _levels.size():
		cfg.set_value("offline", "level", _levels[_level.selected])
	cfg.save(SETTINGS)


func _player_name() -> String:
	var n := _name.text.strip_edges()
	return n if PlayerName.plain(PlayerName.clean(n)) != "" else "Player"


func _play_offline() -> void:
	_save()
	Game.launch = {"mode": "offline", "name": _player_name(), "color": _color,
		"level": _levels[_level.selected] if _level.selected >= 0 else ""}
	get_tree().change_scene_to_file("res://scenes/main.tscn")


func _join() -> void:
	var addr := _address.text.strip_edges()
	if addr == "":
		_status.text = "Type the server address (host:port)"
		return
	_save()
	var parts := addr.rsplit(":", true, 1)
	var port := int(parts[1]) if parts.size() > 1 and parts[1].is_valid_int() else 27500
	Game.launch = {"mode": "online", "host": parts[0], "port": port, "name": _player_name(), "color": _color}
	get_tree().change_scene_to_file("res://scenes/main.tscn")
