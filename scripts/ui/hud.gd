class_name Hud
extends CanvasLayer
## Crosshair, viewmodel, health/ammo, kill feed, scoreboard, hit markers.

const VM_SCALE := 14.0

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
var _feed: VBoxContainer
var _score: RichTextLabel
var _vignette: ColorRect
var _hint: Label

var _hit_t := 0.0
var _hit_head := false
var _hit_kill := false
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
	_vm.material = InkStyle.vm_material()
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

	_health = _label(root, 40, Control.PRESET_BOTTOM_LEFT, Vector2(24, -70))
	_nades = _label(root, 22, Control.PRESET_BOTTOM_LEFT, Vector2(24, -110))
	_ammo = _label(root, 40, Control.PRESET_BOTTOM_RIGHT, Vector2(-260, -70))
	_weapon = _label(root, 22, Control.PRESET_BOTTOM_RIGHT, Vector2(-260, -110))
	_frags = _label(root, 22, Control.PRESET_TOP_LEFT, Vector2(24, 16))
	_speed = _label(root, 16, Control.PRESET_TOP_LEFT, Vector2(24, 48))
	_hint = _label(root, 14, Control.PRESET_BOTTOM_LEFT, Vector2(24, -30))
	_hint.modulate = Color(1, 1, 1, 0.6)
	_hint.text = ("F1 Feel Studio   " if Game.studio_allowed() else "") + "^ console   T chat   F2 debug   F3 3rd person   F8 ink style   Tab scores   G grenade (hold = cook)   RMB zoom   Esc release mouse"
	_center = Label.new()
	_center.set_anchors_preset(Control.PRESET_CENTER)
	_center.add_theme_font_size_override("font_size", 32)
	_center.add_theme_constant_override("outline_size", 8)
	_center.add_theme_color_override("font_outline_color", Color.BLACK)
	_center.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_center.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_center.position.y += 80
	root.add_child(_center)
	_feed = VBoxContainer.new()
	_feed.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_feed.position = Vector2(-380, 16)
	_feed.custom_minimum_size = Vector2(360, 0)
	_feed.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_feed)
	_score = RichTextLabel.new()
	_score.bbcode_enabled = true
	_score.fit_content = true
	_score.scroll_active = false
	_score.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_score.set_anchors_preset(Control.PRESET_CENTER)
	_score.position = Vector2(-260, -200)
	_score.custom_minimum_size = Vector2(520, 0)
	_score.add_theme_font_size_override("normal_font_size", 20)
	_score.add_theme_constant_override("outline_size", 6)
	_score.add_theme_color_override("font_outline_color", Color.BLACK)
	root.add_child(_score)
	_score.visible = false


func _label(parent: Control, size: int, preset: int, offset: Vector2) -> Label:
	var l := Label.new()
	l.set_anchors_preset(preset)
	l.position += offset
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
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
		Sfx.play("kill" if killed else ("headshot" if head else "hit"), 0.05))
	f.damaged.connect(func(amount: float, _a: Fighter) -> void:
		_hurt = clampf(_hurt + amount / 60.0, 0.0, 0.6))


## A kill feed / chat line in BBCode (names with their colors); also goes into the console.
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
	l.add_theme_font_size_override("normal_font_size", 18)
	l.add_theme_font_size_override("bold_font_size", 18)
	l.add_theme_constant_override("outline_size", 6)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	_feed.add_child(l)
	if Game.instance and Game.instance.console:
		Game.instance.console.add_line(text)
	while _feed.get_child_count() > 6:
		_feed.get_child(0).free()
	var tw := l.create_tween()
	tw.tween_interval(5.0)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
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
	_hurt = maxf(0.0, _hurt - delta * 0.8)
	_flash_t -= delta
	_vignette.color.a = _hurt * 0.5

	if _center_t > 0.0:
		_center_t -= delta
		if _center_t <= 0.0:
			_center.text = ""
	if not f.alive:
		_center.text = "Respawning..."
		_center_t = 0.1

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

	# --- scoreboard
	_score.visible = Input.is_action_pressed("scores")
	if _score.visible:
		var rows: Array = Game.instance.fighters.filter(func(x: Fighter) -> bool: return not x.is_dummy)
		rows.sort_custom(func(a: Fighter, b: Fighter) -> bool: return a.frags > b.frags)
		var t := "[table=3][cell][color=#ffec27]NAME[/color]      [/cell][cell][color=#ffec27]FRAGS  [/color][/cell][cell][color=#ffec27]DEATHS[/color][/cell]"
		for r: Fighter in rows:
			t += "[cell]%s      [/cell][cell]%d[/cell][cell]%d[/cell]" % [r.display_name, r.frags, r.deaths]
		_score.text = t + "[/table]"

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
		var gap := tan(spread) / tan(fov * 0.5) * vp.y * 0.5 + 4.0
		var col := Color(1, 1, 1, 0.9)
		var ln := 8.0
		for d in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
			_cross.draw_line(c + d * gap, c + d * (gap + ln), Color.BLACK, 4.0)
			_cross.draw_line(c + d * gap, c + d * (gap + ln), col, 2.0)
		_cross.draw_rect(Rect2(c - Vector2(1, 1), Vector2(2, 2)), col)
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
