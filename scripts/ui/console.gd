class_name GameConsole
extends CanvasLayer
## The drop-down console (like the old Jedi Knight games): the key left of 1 (^ / ~) slides it down from the
## top, T opens it ready to chat. It keeps the chat's history: chat, server messages, joins and leaves (the kills
## stay in the kill feed).
## Typing a line and Enter says it to everyone (online) - lines starting with / are commands:
##   /name <name>   your name, BBCode allowed ([color=#ff004d]..[/color], [rainbow].., [wave]..)
##   /clear  /help  /quit
## Esc or the console key closes it.

const HEIGHT := 0.45          # of the screen
const SLIDE := 0.12           # seconds

var is_open := false
var _panel: PanelContainer
var _log: RichTextLabel
var _input: LineEdit
var _t := 0.0                 # 0 closed .. 1 open
var _was_captured := false
var _history: PackedStringArray = []
var _hist_i := -1


func _ready() -> void:
	layer = 60
	_panel = PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.06, 0.07, 0.14, 0.88)
	sb.border_color = Color("ffa300")
	sb.border_width_bottom = 2
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 8
	sb.content_margin_bottom = 8
	_panel.add_theme_stylebox_override("panel", sb)
	add_child(_panel)
	var v := VBoxContainer.new()
	_panel.add_child(v)
	_log = RichTextLabel.new()
	_log.bbcode_enabled = true
	_log.scroll_following = true
	_log.selection_enabled = true
	_log.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_log.add_theme_font_size_override("normal_font_size", 18)
	_log.add_theme_font_size_override("bold_font_size", 18)
	v.add_child(_log)
	var row := HBoxContainer.new()
	v.add_child(row)
	var prompt := Label.new()
	prompt.text = "]"
	prompt.add_theme_color_override("font_color", Color("ffa300"))
	row.add_child(prompt)
	_input = LineEdit.new()
	_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_input.placeholder_text = "say something - or /name, /help"
	_input.max_length = 200
	_input.flat = true
	_input.keep_editing_on_text_submit = true   # Godot 4.4+ stops editing on Enter otherwise: you could not type the next line
	_input.text_submitted.connect(_submit)
	_input.gui_input.connect(_input_keys)
	row.add_child(_input)
	_layout()
	get_viewport().size_changed.connect(_layout)
	add_line("[color=#83769c]Console: chat and server messages. ^ opens and closes it, T to chat, /help for commands.[/color]")


func _layout() -> void:
	var s := get_viewport().get_visible_rect().size
	_panel.size = Vector2(s.x, s.y * HEIGHT)
	_panel.position = Vector2(0, -s.y * HEIGHT * (1.0 - _t))
	_panel.visible = _t > 0.001


## A line of BBCode (names are already cleaned; escape other text with PlayerName.esc).
func add_line(bb: String) -> void:
	var time := Time.get_time_string_from_system().substr(0, 5)
	_log.append_text("[color=#5f574f]%s[/color]  " % time)
	PlayerName.append_rich(_log, bb, 18)
	_log.append_text("\n")


func toggle(chat := false) -> void:
	if is_open:
		close()
	else:
		open(chat)


func open(_chat := false) -> void:
	if is_open:
		return
	is_open = true
	_was_captured = Input.mouse_mode == Input.MOUSE_MODE_CAPTURED
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_input.clear()
	_input.grab_focus()
	_hist_i = -1


func close() -> void:
	if not is_open:
		return
	is_open = false
	_input.release_focus()
	if _was_captured:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _process(delta: float) -> void:
	var target := 1.0 if is_open else 0.0
	if _t != target:
		_t = move_toward(_t, target, delta / SLIDE)
		_layout()


func _input_keys(e: InputEvent) -> void:
	if not e is InputEventKey or not e.pressed:
		return
	var k: InputEventKey = e
	if k.physical_keycode == KEY_QUOTELEFT or k.keycode == KEY_ESCAPE:
		close()
		_input.accept_event()
	elif k.keycode == KEY_UP and not _history.is_empty():
		_hist_i = clampi(_hist_i + 1, 0, _history.size() - 1)
		_input.text = _history[_history.size() - 1 - _hist_i]
		_input.caret_column = _input.text.length()
		_input.accept_event()
	elif k.keycode == KEY_DOWN and _hist_i >= 0:
		_hist_i -= 1
		_input.text = "" if _hist_i < 0 else _history[_history.size() - 1 - _hist_i]
		_input.caret_column = _input.text.length()
		_input.accept_event()


func _submit(text: String) -> void:
	text = text.strip_edges()
	_input.clear()
	if text == "":
		close()
		return
	_history.append(text)
	_hist_i = -1
	if text.begins_with("/"):
		_command(text)
		return
	var g := Game.instance
	if g and g.net:
		g.net.send_chat(text)   # the server sends it back to everyone, us included
	elif g:
		g.hud.chat("%s[color=#c2c3c7]:[/color] %s" % [g.player.display_name, PlayerName.clean(text, 200)])


func _command(text: String) -> void:
	var parts := text.split(" ", false, 1)
	var arg := parts[1] if parts.size() > 1 else ""
	match parts[0].to_lower():
		"/name":
			if arg == "":
				add_line("[color=#ff77a8]/name <name> - BBCode works: [lb]color=#29adff[rb]Blue[lb]/color[rb], [lb]rainbow[rb]..[lb]/rainbow[rb], [lb]wave[rb]..[lb]/wave[rb][/color]")
				return
			Game.instance.set_player_name(arg)
		"/bot":
			# offline: right away (you are the only player); online the server asks everyone (a vote)
			var g := Game.instance
			if g and g.net:
				g.net.send_chat(text)
				return
			var words := arg.split(" ", false, 1)
			var sub := words[0].to_lower() if words.size() > 0 else ""
			if g and sub == "add":
				var n := g.add_bot()
				g.hud.chat(PlayerName.esc(n + " joined") if n != "" else "[color=#ff77a8]no more bot names free[/color]")
			elif g and sub == "remove" and words.size() > 1:
				var gone := g.remove_bot(words[1])
				if gone != "":
					g.hud.chat(PlayerName.esc(gone + " left"))
				else:
					add_line("[color=#ff77a8]no bot called %s - bots: %s[/color]" % [PlayerName.esc(words[1]), PlayerName.esc(", ".join(g.bot_names()))])
			else:
				add_line("[color=#ff77a8]/bot add  or  /bot remove <name>   (bots: %s)[/color]" % PlayerName.esc(", ".join(g.bot_names()) if g else ""))
		"/clear":
			_log.clear()
		"/quit":
			get_tree().quit()
		"/help":
			add_line("[color=#ffec27]Enter[/color] says the line to everyone.  [color=#ffec27]/name <name>[/color] (BBCode: color, rainbow, wave, shake, pulse, b, i)  [color=#ffec27]/bot add, /bot remove <name>  /clear  /quit[/color]")
			if Game.instance and Game.instance.net:
				Game.instance.net.send_chat(text)   # the server lists its own commands (/bot ...)
		_:
			# online, other commands go to the server (/bot add, /bot remove <name>, /yes, /no)
			if Game.instance and Game.instance.net:
				Game.instance.net.send_chat(text)
			else:
				add_line("[color=#ff77a8]unknown command %s - /help[/color]" % PlayerName.esc(parts[0]))
