class_name MainMenu
extends Control
## Start screen: your name and color, play offline against bots (pick a level), or join a server.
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


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a == "--edit":
			get_tree().change_scene_to_file.call_deferred("res://scenes/editor.tscn")
			return
		for s in SKIP_ARGS:
			if a == s or a.begins_with(s + "="):
				get_tree().change_scene_to_file.call_deferred("res://scenes/main.tscn")
				return
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color("1d2b53")
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(bg)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var box := VBoxContainer.new()
	box.custom_minimum_size = Vector2(460, 0)
	box.add_theme_constant_override("separation", 12)
	center.add_child(box)

	var title := Label.new()
	title.text = "PAPER ARENA"
	title.add_theme_font_size_override("font_size", 56)
	title.add_theme_color_override("font_color", Color("ffec27"))
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)
	var sub := Label.new()
	sub.text = "no side view - look away to dodge"
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.add_theme_color_override("font_color", Color("c2c3c7"))
	box.add_child(sub)

	var cfg := ConfigFile.new()
	cfg.load(SETTINGS)
	box.add_child(_caption("Name"))
	_name = LineEdit.new()
	_name.text = cfg.get_value("player", "name", "Player")
	_name.max_length = 200
	_name.placeholder_text = "[color=#29adff]Name[/color]  or  [rainbow]Name[/rainbow]"
	box.add_child(_name)
	var preview := RichTextLabel.new()
	preview.bbcode_enabled = true
	preview.fit_content = true
	preview.scroll_active = false
	preview.add_theme_font_size_override("normal_font_size", 22)
	preview.add_theme_font_size_override("bold_font_size", 22)
	box.add_child(preview)
	var upd := func(t: String) -> void: preview.text = PlayerName.clean(t)
	_name.text_changed.connect(upd)
	upd.call(_name.text)
	var hint := Label.new()
	hint.text = "BBCode: [color=#ff004d]..[/color]  [rainbow]..[/rainbow]  [wave]..[/wave]  [b] [i]"
	hint.add_theme_font_size_override("font_size", 12)
	hint.add_theme_color_override("font_color", Color("83769c"))
	box.add_child(hint)
	box.add_child(_caption("Color"))
	var row := HBoxContainer.new()
	box.add_child(row)
	_color = int(cfg.get_value("player", "color", 0))
	for k in Tiles.TEAM_COLORS.size():
		var b := Button.new()
		b.custom_minimum_size = Vector2(34, 34)
		var sb := StyleBoxFlat.new()
		sb.bg_color = Tiles.TEAM_COLORS[k]
		b.add_theme_stylebox_override("normal", sb)
		b.add_theme_stylebox_override("hover", sb)
		b.add_theme_stylebox_override("pressed", sb)
		b.pressed.connect(_pick_color.bind(k))
		row.add_child(b)
		_swatches.append(b)
	_pick_color(_color)

	box.add_child(HSeparator.new())
	box.add_child(_caption("Offline against bots"))
	_level = OptionButton.new()
	for f in DirAccess.get_files_at("res://levels"):
		if f.ends_with(".level"):
			_levels.append("res://levels/" + f)
			_level.add_item(f.get_basename())
	var last_level: String = cfg.get_value("offline", "level", "res://levels/arena_01.level")
	_level.select(maxi(0, _levels.find(last_level)))
	box.add_child(_level)
	box.add_child(_button("Play offline", _play_offline))

	box.add_child(HSeparator.new())
	box.add_child(_caption("Online"))
	_address = LineEdit.new()
	_address.text = cfg.get_value("online", "address", "127.0.0.1:27500")
	_address.placeholder_text = "host:port"
	box.add_child(_address)
	box.add_child(_button("Join server", _join))
	_status = Label.new()
	_status.add_theme_color_override("font_color", Color("ff77a8"))
	box.add_child(_status)
	box.add_child(HSeparator.new())
	box.add_child(_button("Level editor", func() -> void:
		_save()
		get_tree().change_scene_to_file("res://scenes/editor.tscn")))
	box.add_child(_button("Quit", func() -> void: get_tree().quit()))


func _caption(text: String) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_color_override("font_color", Color("83769c"))
	return l


func _button(text: String, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(0, 40)
	b.pressed.connect(cb)
	return b


func _pick_color(k: int) -> void:
	_color = k
	for i in _swatches.size():
		_swatches[i].text = "X" if i == k else ""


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
