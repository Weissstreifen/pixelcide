class_name Hud
extends CanvasLayer
## Crosshair, viewmodel, health/ammo, kill feed, scoreboard, hit markers.

const VM_SCALE := 20.0   # screen pixels per viewmodel art pixel (the sprites are 16x16)

var player: Fighter
var pc: PlayerController

var _cross: Control
var _vm: TextureRect
var _flash: TextureRect
var _health: Label
var _ammo: Label
var _weapon: Label
var _nades: Label
var _frags: Label
var _speed: Label
var _center: Label
var _timer: Label              # online rounds: time left, top center
var _banner: RichTextLabel     # end of a round: the winner and the next map
var _round_end_ms := -1        # Time.get_ticks_msec() when the round ends (-1 = no time limit)
var _banner_end_ms := 0
var _banner_text := ""
var _feed: VBoxContainer
var _chat: VBoxContainer       # chat + server lines, bottom left (they fade; the console keeps them all)
var _score: CenterContainer
var _score_rows: VBoxContainer
var _score_sig := ""                       # what the rows show (rebuilt only when it changes)
const SCORE_COLS := [340, 110, 120, 120]   # name, frags, deaths, streak (px)
var _vignette: ColorRect
var _hint: Label
var _vote: PanelContainer      # a running vote (left, middle): the question, the keys, the time left
var _vote_text: RichTextLabel
var _vote_end_ms := 0          # when the vote runs out (its countdown)
var _vote_hide_ms := 0         # after the result: hide then
var _vote_head := ""
var _vote_keys := ""
var _slots: Control            # the inventory bar: slots 1 2 3, bottom center
var _slot_tex := {}
var _slot_keys: Array[String] = []   # the first key of weapon_1..3 (refresh_hint)
const SLOT_SIZE := Vector2(72, 52)
const SLOT_GAP := 6.0

var _hit_t := 0.0
var _hit_head := false
var _hit_kill := false
var _kill_t := 0.0             # the big kill marker (seconds left)
const KILL_MARK_TIME := 0.6
var _kick := 0.0
var _kick_vel := 0.0
var _flash_t := 0.0
var _hurt := 0.0
var _bob := 0.0
var _vm_tex := {}
var _center_t := 0.0


func _ready() -> void:
	layer = 5
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_vignette = ColorRect.new()
	_vignette.set_anchors_preset(Control.PRESET_FULL_RECT)
	_vignette.color = Color(1, 0, 0.2, 0)
	_vignette.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_vignette)

	for id in Weapons.IDS:
		_vm_tex[id] = Tiles.texture("vm_" + id)
	_vm = TextureRect.new()
	_vm.texture = _vm_tex[Weapons.IDS[0]]
	_vm.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_vm.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_vm.size = Vector2(16, 16) * VM_SCALE
	_vm.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_vm)
	_flash = TextureRect.new()
	_flash.texture = Tiles.texture("flash")
	_flash.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_flash.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_flash.size = Vector2(8, 8) * VM_SCALE
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_flash)

	_cross = Control.new()
	_cross.set_anchors_preset(Control.PRESET_FULL_RECT)
	_cross.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_cross.draw.connect(_draw_cross)
	root.add_child(_cross)
	for id in Weapons.IDS:
		_slot_tex[id] = Tiles.texture("pickup_" + id)
	_slots = Control.new()
	_slots.set_anchors_preset(Control.PRESET_FULL_RECT)
	_slots.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_slots.draw.connect(_draw_slots)
	root.add_child(_slots)
	_pop_root = root

	_health = _label(root, 45, Control.PRESET_BOTTOM_LEFT, Vector2(24, -130))
	_nades = _label(root, 18, Control.PRESET_BOTTOM_LEFT, Vector2(24, -160))
	_ammo = _label(root, 45, Control.PRESET_BOTTOM_RIGHT, Vector2(-260, -130))
	_weapon = _label(root, 18, Control.PRESET_BOTTOM_RIGHT, Vector2(-260, -160))
	_frags = _label(root, 22, Control.PRESET_TOP_LEFT, Vector2(24, 16))
	_speed = _label(root, 16, Control.PRESET_TOP_LEFT, Vector2(24, 48))
	_hint = _label(root, 18, Control.PRESET_BOTTOM_LEFT, Vector2(24, -64))
	_hint.modulate = Color(1, 1, 1, 0.6)
	refresh_hint()
	_center = Label.new()
	_center.set_anchors_preset(Control.PRESET_CENTER)
	UiStyle.text(_center, 32)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.position.y += 80
	root.add_child(_center)
	_timer = Label.new()
	_timer.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_timer.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_timer.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_timer.position.y = 12
	UiStyle.text(_timer, 28)
	_timer.visible = false
	root.add_child(_timer)
	_banner = RichTextLabel.new()
	_banner.bbcode_enabled = true
	_banner.fit_content = true
	_banner.scroll_active = false
	_banner.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_banner.custom_minimum_size = Vector2(900, 0)
	_banner.position = Vector2(-450, 70)
	UiStyle.text(_banner, 30)
	_banner.visible = false
	root.add_child(_banner)
	_feed = VBoxContainer.new()
	_feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_feed.position = Vector2(-380, 16)
	_feed.custom_minimum_size = Vector2(360, 0)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)
	_chat = VBoxContainer.new()
	_chat.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_chat.grow_vertical = Control.GROW_DIRECTION_BEGIN   # new lines at the bottom, older ones move up
	_chat.alignment = BoxContainer.ALIGNMENT_END
	_chat.offset_left = 24
	_chat.offset_bottom = -200          # above grenades / health
	_chat.offset_top = -200
	_chat.custom_minimum_size = Vector2(620, 0)
	_chat.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_chat)
	# scoreboard (Tab): a framed panel in the middle, one row per player, yours highlighted
	_score = CenterContainer.new()
	_score.set_anchors_preset(Control.PRESET_FULL_RECT)
	_score.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_score)
	var sp := UiStyle.panel(12)
	sp.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score.add_child(sp)
	_score_rows = VBoxContainer.new()
	_score_rows.add_theme_constant_override("separation", 2)
	sp.add_child(_score_rows)
	_score.visible = false
	# the vote panel: left, vertically centered
	_vote = UiStyle.panel(12)
	_vote.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vote.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_vote.position = Vector2(24, 0)
	_vote.custom_minimum_size = Vector2(340, 0)
	_vote_text = RichTextLabel.new()
	_vote_text.bbcode_enabled = true
	_vote_text.fit_content = true
	_vote_text.scroll_active = false
	_vote_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_vote_text.custom_minimum_size = Vector2(320, 0)
	UiStyle.text(_vote_text, 18)
	_vote.add_child(_vote_text)
	_vote.visible = false
	root.add_child(_vote)


# =========================================================================== votes

## The server asks everyone (online): `question` by `by`; `answered`: we asked (that counts as yes).
func show_vote(question: String, by: String, seconds: int, answered: bool) -> void:
	_vote_head = "[color=#ffd23f]VOTE[/color]  %s\n[color=#bdb3aa]asked by[/color] %s" % [PlayerName.esc(question), by]
	var k1 := Settings.action_text("weapon_1").split(" / ")[0]
	var k2 := Settings.action_text("weapon_2").split(" / ")[0]
	_vote_keys = "[color=#3ddc84][%s] Yes[/color]     [color=#ff4d6d][%s] No[/color]" % [k1, k2]
	if answered:
		_vote_keys = "[color=#bdb3aa]you voted[/color] [color=#3ddc84]yes[/color]"
	_vote_end_ms = Time.get_ticks_msec() + seconds * 1000
	_vote_hide_ms = 0
	_vote.visible = true
	_update_vote()


func vote_answered(yes: bool) -> void:
	_vote_keys = "[color=#bdb3aa]you voted[/color] " + ("[color=#3ddc84]yes[/color]" if yes else "[color=#ff4d6d]no[/color]")
	_update_vote()


func end_vote(passed: bool, yes: int, no: int) -> void:
	_vote_keys = ("[color=#3ddc84]passed[/color]" if passed else "[color=#ff4d6d]failed[/color]") \
		+ "  [color=#bdb3aa](%d yes, %d no)[/color]" % [yes, no]
	_vote_end_ms = 0
	_vote_hide_ms = Time.get_ticks_msec() + 3000
	_vote.visible = _vote_head != ""
	_update_vote()


func _update_vote() -> void:
	var left := ""
	if _vote_end_ms > 0:
		left = "   [color=#bdb3aa]%d s[/color]" % maxi(0, int(ceil((_vote_end_ms - Time.get_ticks_msec()) / 1000.0)))
	_vote_text.text = "%s\n%s%s" % [_vote_head, _vote_keys, left]
	_vote.position.y = get_viewport().get_visible_rect().size.y * 0.5 - _vote.size.y * 0.5


## The key hints (bottom left) with the player's current bindings.
func refresh_hint() -> void:
	var k := Settings.action_text
	_slot_keys.clear()
	for i in Weapons.IDS.size():
		_slot_keys.append(Settings.action_text("weapon_%d" % (i + 1)).split(" / ")[0])
	_hint.text = ("F1 Feel Studio   " if Game.studio_allowed() else "") \
		+ "^ console   %s chat   F2 debug   F3 3rd person   %s scores\n" % [k.call("chat"), k.call("scores")] \
		+ "%s grenade (hold = cook)   %s zoom   Esc menu" % [k.call("grenade"), k.call("alt_fire")]


## The inventory bar: one box per fixed slot (1 crossbow, 2 saw, 3 rocket) with its key and the weapon;
## the held one is framed, weapons you don't have are dark.
func _draw_slots() -> void:
	if player == null or not player.alive:
		return
	if pc and pc.zoom_amount() > 0.5:
		return
	var vp := _slots.size
	var n := Weapons.IDS.size()
	var w := n * SLOT_SIZE.x + (n - 1) * SLOT_GAP
	var x0 := (vp.x - w) * 0.5
	var y0 := vp.y - SLOT_SIZE.y - 80.0   # above the key hints
	var font := _slots.get_theme_default_font()
	for i in n:
		var id: String = Weapons.IDS[i]
		var r := Rect2(Vector2(x0 + i * (SLOT_SIZE.x + SLOT_GAP), y0), SLOT_SIZE)
		var held := player.weapon == id
		var owned := player.has_weapon(id)
		_slots.draw_rect(r, Color(UiStyle.PANEL_HI if held else UiStyle.PANEL, 0.9 if held else 0.75))
		_slots.draw_rect(r, UiStyle.HIGHLIGHT if held else Color(UiStyle.OUTLINE, 0.9), false, 3.0 if held else 2.0)
		var tex: Texture2D = _slot_tex[id]
		var icon := Vector2(tex.get_width(), tex.get_height()) * 3.0
		var tint := Color.WHITE if owned else Color(0.25, 0.25, 0.25, 0.6)
		_slots.draw_texture_rect(tex, Rect2(r.position + (SLOT_SIZE - icon) * 0.5 + Vector2(4, 4), icon), false, tint)
		var key: String = _slot_keys[i] if i < _slot_keys.size() else str(i + 1)
		_slots.draw_string(font, r.position + Vector2(5, 17), key, HORIZONTAL_ALIGNMENT_LEFT, -1, 18,
			UiStyle.HIGHLIGHT if held else (UiStyle.INK if owned else UiStyle.DIM))


## The scoreboard rows: a header, then one row per player; your own row sits on panel-hi with an amber mark.
func _build_scores(data: Array) -> void:
	for c in _score_rows.get_children():
		c.free()
	_score_rows.add_child(_score_row(["NAME", "FRAGS", "DEATHS", "STREAK"], false, true))
	for d: Array in data:
		_score_rows.add_child(_score_row(d.slice(0, 4), d[4], false))


func _score_row(cells: Array, mine: bool, header: bool) -> Control:
	var row := PanelContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiStyle.PANEL_HI if mine else Color.TRANSPARENT
	sb.anti_aliasing = false
	sb.content_margin_left = 12
	sb.content_margin_right = 12
	sb.content_margin_top = 4
	sb.content_margin_bottom = 4
	if mine:
		sb.border_width_left = UiStyle.PX * 2   # the amber mark in front of your row
		sb.border_color = UiStyle.ACCENT
	row.add_theme_stylebox_override("panel", sb)
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 0)
	row.add_child(h)
	for k in cells.size():
		var l := RichTextLabel.new()
		l.bbcode_enabled = true
		l.fit_content = true
		l.scroll_active = false
		l.autowrap_mode = TextServer.AUTOWRAP_OFF
		l.mouse_filter = Control.MOUSE_FILTER_IGNORE
		l.custom_minimum_size = Vector2(SCORE_COLS[k], 0)
		UiStyle.text(l, 18)
		var txt: String = cells[k] if k == 0 and not header else PlayerName.esc(str(cells[k]))
		if header:
			txt = "[color=#%s]%s[/color]" % [UiStyle.ACCENT.to_html(false), txt]
		elif k == 3 and txt != "":
			txt = "[color=#%s]%s[/color]" % [UiStyle.S[5].to_html(false), txt]   # streak in orange
		l.text = txt if k == 0 else "[right]%s[/right]" % txt
		h.add_child(l)
	return row


func _label(parent: Control, size: int, preset: int, offset: Vector2) -> Label:
	var l := Label.new()
	l.set_anchors_preset(preset)
	l.position += offset
	UiStyle.text(l, size)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(l)
	return l


func bind(f: Fighter, controller: PlayerController) -> void:
	player = f
	pc = controller
	f.fired.connect(func(id: String) -> void:
		_kick_vel += Weapons.stat(id, "kick") * 30.0
		_flash_t = 0.05)
	f.hit_confirmed.connect(func(head: bool, killed: bool) -> void:
		_hit_t = 0.25
		_hit_head = head
		_hit_kill = killed
		if killed:
			_kill_t = KILL_MARK_TIME
		Sfx.play("kill" if killed else ("headshot" if head else "hit"), 0.05))
	f.damaged.connect(func(amount: float, _a: Fighter) -> void:
		_hurt = clampf(_hurt + amount / 60.0, 0.0, 0.6))


## A chat or server line in BBCode (names with their colors), bottom left; also goes into the console.
func chat(text: String) -> void:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.custom_minimum_size = Vector2(620, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	PlayerName.append_rich(l, text, 24)
	UiStyle.text(l, 18)
	_chat.add_child(l)
	if Game.instance and Game.instance.console:
		Game.instance.console.add_line(text)
	while _chat.get_child_count() > 7:
		_chat.get_child(0).free()
	var tw := l.create_tween()
	tw.tween_interval(6.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.8)
	tw.tween_callback(l.queue_free)


## A kill feed line (kills, streaks) in BBCode, top right. Not in the console (that is the chat's history).
func feed(text: String) -> void:
	var l := RichTextLabel.new()
	l.bbcode_enabled = true
	l.fit_content = true
	l.scroll_active = false
	l.autowrap_mode = TextServer.AUTOWRAP_OFF
	l.custom_minimum_size = Vector2(360, 0)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.push_paragraph(HORIZONTAL_ALIGNMENT_RIGHT)
	PlayerName.append_rich(l, text, 24)
	l.pop()
	UiStyle.text(l, 18)
	_feed.add_child(l)
	while _feed.get_child_count() > 6:
		_feed.get_child(0).free()
	var tw := l.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	tw.tween_callback(l.queue_free)


## "castle" -> "Castle" (level files are named in lower case).
static func level_title(level_name: String) -> String:
	return level_name.capitalize() if level_name != "" else ""


## Online rounds: `seconds` left (0 = no time limit, the timer hides).
func set_round_time(seconds: float) -> void:
	_round_end_ms = Time.get_ticks_msec() + int(seconds * 1000.0) if seconds > 0.0 else -1


## End of a round: the winner (BBCode name) with their frags and the next map, for `seconds`.
func show_round_end(winner_bb: String, frags: int, next_title: String, seconds: float) -> void:
	_round_end_ms = -1
	_banner_end_ms = Time.get_ticks_msec() + int(seconds * 1000.0)
	if winner_bb == "":
		_banner_text = "[center][font_size=27][color=#ffec27]ROUND OVER[/color][/font_size]\n[font_size=45]Nobody scored[/font_size]"
	else:
		_banner_text = "[center][font_size=27][color=#ffec27]ROUND OVER[/color][/font_size]\n[font_size=45]%s[/font_size]\nwins the round with %d frag%s" % [
			winner_bb, frags, "" if frags == 1 else "s"]
	if next_title != "":
		_banner_text += "\n[font_size=18][color=#c2c3c7]Next map: [color=#ffffff]%s[/color] in {s} s[/color][/font_size]" % next_title
	_banner_text += "[/center]"
	_banner.visible = true


func hide_round_end() -> void:
	_banner.visible = false


var _pop_root: Control


## A big callout in the upper middle (announcer: DOUBLE KILL, KILLING SPREE, ...); pops in and fades.
func callout(text: String, color: Color) -> void:
	if _pop_root == null:
		return
	var l := Label.new()
	l.text = text
	UiStyle.text(l, 46)
	l.add_theme_color_override("font_color", color)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pop_root.add_child(l)
	var vp := get_viewport().get_visible_rect().size
	l.size = Vector2(vp.x, 60)
	l.position = Vector2(0, vp.y * 0.14)   # above the scoreboard
	l.pivot_offset = Vector2(vp.x * 0.5, 30)
	l.scale = Vector2(1.5, 1.5)
	var tw := l.create_tween()
	tw.tween_property(l, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.tween_interval(0.9)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(l.queue_free)


func message(text: String, duration := 2.0) -> void:
	_center.text = text
	_center_t = duration


func _process(delta: float) -> void:
	if player == null:
		return
	var f := player
	var vp := get_viewport().get_visible_rect().size
	_hit_t = maxf(0.0, _hit_t - delta)
	_kill_t = maxf(0.0, _kill_t - delta)
	_hurt = maxf(0.0, _hurt - delta * 0.8)
	_flash_t -= delta
	_vignette.color.a = _hurt * 0.5

	if _center_t > 0.0:
		_center_t -= delta
		if _center_t <= 0.0:
			_center.text = ""
	if not f.alive:
		if _center_t <= 0.0:
			_center.text = "Respawning..."   # a message (like why the connection failed) stays on top
	elif _center.text == "Respawning..." and _center_t <= 0.0:
		_center.text = ""   # back alive

	# --- labels
	_health.text = "+ %d" % int(ceil(f.health))
	_health.modulate = Color("ff004d") if f.health < 30 else Color.WHITE
	var inv := f.ammo_of(f.weapon)
	var reserve: String = "inf" if Weapons.infinite(f.weapon) else str(inv.reserve)
	_ammo.text = "%d / %s" % [inv.mag, reserve]
	_weapon.text = Weapons.NAMES[f.weapon] + ("  (reloading)" if f.is_reloading() else "")
	var cook := ""
	if f.cooking:
		cook = "  COOKING %.1f" % maxf(0.0, Tuning.f("grenade.fuse") - f.cook_t)
	_nades.text = "Grenades %d%s" % [f.grenades, cook]
	_frags.text = "Frags %d   Deaths %d" % [f.frags, f.deaths]
	_speed.text = "speed %.1f m/s%s%s" % [f.hspeed(), "  DUCK" if f.ducked else "", "  SLIDE" if f.sliding else ""]
	if Game.instance and Game.instance.net:
		_speed.text += "    " + Game.instance.net.status_text()

	# --- round timer and winner screen (online)
	var now_ms := Time.get_ticks_msec()
	_timer.visible = _round_end_ms >= 0
	if _timer.visible:
		var left := maxi(0, int(ceil((_round_end_ms - now_ms) / 1000.0)))
		_timer.text = "%d:%02d" % [left / 60, left % 60]
		_timer.modulate = Color("ff004d") if left <= 30 else Color.WHITE
	if _banner.visible:
		var s := maxi(0, int(ceil((_banner_end_ms - now_ms) / 1000.0)))
		_banner.text = _banner_text.replace("{s}", str(s))
		_center.text = ""   # no "Respawning..." over it

	# --- scoreboard (also on the winner screen)
	_score.visible = Input.is_action_pressed("scores") or _banner.visible
	if _score.visible:
		var rows: Array = Game.instance.fighters.filter(func(x: Variant) -> bool: return is_instance_valid(x) and not x.is_dummy)
		rows.sort_custom(func(a: Fighter, b: Fighter) -> bool: return a.frags > b.frags)
		var ann: Announcer = Game.instance.announcer
		var data := []
		for r: Fighter in rows:
			var st := ann.streak(r) if ann else 0   # kills since the last death, shown from 3 on
			data.append([r.display_name, str(r.frags), str(r.deaths), str(st) if st >= 3 else "", r == player])
		var sig := str(data)
		if sig != _score_sig:
			_score_sig = sig
			_build_scores(data)

	# --- viewmodel
	_kick_vel += (-_kick * 250.0 - _kick_vel * 22.0) * delta
	_kick += _kick_vel * delta
	if f.is_on_floor():
		_bob += f.hspeed() * delta * 1.6
	var bob_amt := clampf(f.hspeed() / maxf(0.1, Tuning.f("move.speed")), 0.0, 1.0) * 12.0
	var dip := 0.0
	if f.is_reloading():
		dip = sin(f.reload_progress() * PI) * 120.0
	dip += sin(f.switch_progress() * PI * 0.5) * 220.0
	var zoom := pc.zoom_amount() if pc else 0.0
	_vm.texture = _vm_tex[f.weapon]
	_vm.visible = f.alive and not Tuning.b("camera.third_person") and zoom < 0.5
	var vm_pos := Vector2(vp.x * 0.5 + 40.0, vp.y - _vm.size.y + 16.0)
	vm_pos += Vector2(cos(_bob) * bob_amt, absf(sin(_bob)) * bob_amt)
	vm_pos.y += _kick + dip + zoom * 300.0
	_vm.position = vm_pos
	_flash.visible = _flash_t > 0.0 and _vm.visible
	_flash.position = vm_pos + Vector2(4.0 * VM_SCALE, -5.0 * VM_SCALE)
	_cross.queue_redraw()
	_slots.queue_redraw()
	if _vote.visible:
		if _vote_hide_ms > 0 and Time.get_ticks_msec() > _vote_hide_ms:
			_vote.visible = false
			_vote_head = ""
		else:
			_update_vote()


func _draw_cross() -> void:
	if player == null or not player.alive:
		return
	var vp := _cross.size
	var c := vp * 0.5
	var zoom := pc.zoom_amount() if pc else 0.0
	if Weapons.can_zoom(player.weapon) and zoom > 0.5:
		# scope overlay
		var r := vp.y * 0.46
		var black := Color(0, 0, 0, 1)
		_cross.draw_rect(Rect2(0, 0, c.x - r, vp.y), black)
		_cross.draw_rect(Rect2(c.x + r, 0, vp.x - c.x - r, vp.y), black)
		_cross.draw_arc(c, r + 60.0, 0, TAU, 96, black, 120.0)
		_cross.draw_line(Vector2(c.x - r, c.y), Vector2(c.x + r, c.y), black, 2.0)
		_cross.draw_line(Vector2(c.x, c.y - r), Vector2(c.x, c.y + r), black, 2.0)
	else:
		var fov := deg_to_rad(pc.camera.fov if pc else 90.0)
		var spread := deg_to_rad(player.current_spread())
		var spread_px := tan(spread) / tan(fov * 0.5) * vp.y * 0.5
		Crosshair.draw(_cross, c, spread_px)   # the player's own crosshair (Esc menu > Crosshair)
	if player.is_reloading():
		# reload bar under the crosshair: fills up while reloading (crossbow: after every shot)
		# kept subtle: a thin, half transparent line
		var bw := 40.0
		var bh := 3.0
		var top := c + Vector2(-bw * 0.5, 22.0)
		var prog := clampf(player.reload_progress(), 0.0, 1.0)
		_cross.draw_rect(Rect2(top, Vector2(bw, bh)), Color(0, 0, 0, 0.35))
		_cross.draw_rect(Rect2(top, Vector2(bw * prog, bh)), Color(1, 1, 1, 0.75))
	if player.cooking:
		var t := clampf(player.cook_t / maxf(0.01, Tuning.f("grenade.fuse")), 0.0, 1.0)
		_cross.draw_arc(c, 26.0, -PI * 0.5, -PI * 0.5 + TAU * t, 32, Color("ffa300"), 3.0)
	if _hit_t > 0.0:
		var a := _hit_t / 0.25
		var hc := Color("ff004d") if _hit_kill else (Color("ffec27") if _hit_head else Color.WHITE)
		hc.a = a
		var s := 10.0 + (1.0 - a) * 4.0
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_cross.draw_line(c + d * s * 0.5, c + d * s * 1.4, hc, 3.0)
	if _kill_t > 0.0:
		# a kill: a big red X that pops out and fades
		var k := 1.0 - _kill_t / KILL_MARK_TIME            # 0 .. 1
		var pop := 1.0 + 0.6 * exp(-k * 10.0)            # starts 60 % bigger, settles
		var a := clampf(_kill_t / (KILL_MARK_TIME * 0.5), 0.0, 1.0)
		var inner := 12.0 * pop
		var outer := 34.0 * pop
		for d in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			var dn: Vector2 = d.normalized()
			_cross.draw_line(c + dn * inner, c + dn * outer, Color(0, 0, 0, a), 9.0)
			_cross.draw_line(c + dn * inner, c + dn * outer, Color(1, 0, 0.3, a), 5.0)
