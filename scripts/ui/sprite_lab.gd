class_name SpriteLab
extends Control
## Sprite Lab: draw the game's sprites and see them change live. Every PNG in assets/sprites/ is shown big
## (left) and in the game's 3D look (right: a turning character with each weapon in hand, the pickups and
## items, and a block of every surface). Save a PNG in Aseprite / GIMP / anything and it updates within half a
## second (Tiles watches the files). New files show up too.
## Start: title screen > Sprite lab, or  godot --path . -- --sprites  (tools/sprite_lab.sh).
## Needs the project from source (an exported build has no PNG files to watch).

const ZOOM := 6          # gallery: screen pixels per sprite pixel (big sprites are fitted to the card)
const CARD := 132        # gallery card size (px)

var _gallery: HFlowContainer
var _cards := {}         # sprite name -> card
var _scan_t := 0.0
var _status: Label
var _world: Node3D
var _body: PaperBody
var _turn := 0.0
var _weapon_t := 0.0
var _weapon_i := 0
var _surfaces_root: Node3D
var _surface_names := PackedStringArray()
var _paused := false
var _pose_t := 0.0
var _pose: Label
var _speed := 0.6        # character turn (rad/s)
const WEAPONS := ["crossbow", "rocket", "saw"]


func _ready() -> void:
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(UiStyle.canvas())
	var page := VBoxContainer.new()
	page.set_anchors_preset(Control.PRESET_FULL_RECT)
	page.add_theme_constant_override("separation", 12)
	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 18)
	add_child(margin)
	margin.add_child(page)

	# top bar
	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 18)
	page.add_child(bar)
	bar.add_child(UiStyle.heading("SPRITE LAB", UiStyle.FONT_H2, UiStyle.S[7]))
	_status = UiStyle.caption("save a PNG in assets/sprites/ - it updates live")
	_status.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(_status)
	var turn := Button.new()
	turn.text = "Pause turning"
	turn.pressed.connect(func() -> void:
		_paused = not _paused
		turn.text = "Turn" if _paused else "Pause turning")
	bar.add_child(turn)
	var open := Button.new()
	open.text = "Open folder"
	open.pressed.connect(func() -> void: OS.shell_open(ProjectSettings.globalize_path(Tiles.DIR)))
	bar.add_child(open)
	var back := Button.new()
	back.text = "Back"
	back.pressed.connect(func() -> void: get_tree().change_scene_to_file("res://scenes/menu.tscn"))
	bar.add_child(back)

	var cols := HBoxContainer.new()
	cols.size_flags_vertical = Control.SIZE_EXPAND_FILL
	cols.add_theme_constant_override("separation", 24)
	page.add_child(cols)

	# left: the gallery
	var left := UiStyle.panel(8)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.2
	cols.add_child(left)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	left.add_child(scroll)
	_gallery = HFlowContainer.new()
	_gallery.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_gallery.add_theme_constant_override("h_separation", 12)
	_gallery.add_theme_constant_override("v_separation", 12)
	scroll.add_child(_gallery)

	# right: the 3D stage
	var right := UiStyle.panel(0)
	right.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	cols.add_child(right)
	var svc := SubViewportContainer.new()
	svc.stretch = true
	right.add_child(svc)
	var vp := SubViewport.new()
	_pose = UiStyle.caption("")
	_pose.position = Vector2(12, 8)
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_DISABLED
	svc.add_child(vp)
	_world = Node3D.new()
	vp.add_child(_world)
	right.add_child(_pose)   # over the stage
	_build_stage()
	_scan()


func _build_stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = UiStyle.BG
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.55, 0.55, 0.6)
	_world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.shadow_enabled = true
	_world.add_child(sun)
	var cam := Camera3D.new()
	cam.position = Vector3(0, 2.3, 5.2)
	cam.rotation_degrees = Vector3(-10, 0, 0)
	cam.keep_aspect = Camera3D.KEEP_WIDTH   # the stage is taller than wide: keep everything in view sideways
	cam.fov = 70
	_world.add_child(cam)
	# floor
	var floor_mi := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(12, 12)
	floor_mi.mesh = pm
	floor_mi.material_override = Tiles.surface_material("floor")
	_world.add_child(floor_mi)
	# the character (team color 0)
	_body = PaperBody.new()
	_world.add_child(_body)
	_body.position = Vector3(0.6, 0, 1.0)
	_body.setup("char_front", "char_back", Tiles.team_swap(0))
	_body.set_held_weapon(WEAPONS[0])
	# pickups and items on the left, billboards like in the game
	var items := ["pickup_crossbow", "pickup_rocket", "pickup_saw", "health", "ammo", "grenade"]
	for k in items.size():
		var s := Sprite3D.new()
		s.texture = Tiles.texture(items[k])
		s.pixel_size = 0.05
		s.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		s.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		s.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
		s.position = Vector3(-1.9 + (k % 2) * 0.9, 0.35 + (k / 2) * 0.75, 0.5)
		_world.add_child(s)
	# surfaces: a wall of blocks behind
	_surfaces_root = Node3D.new()
	_world.add_child(_surfaces_root)
	_build_surfaces()


func _build_surfaces() -> void:
	for c in _surfaces_root.get_children():
		c.queue_free()
	_surface_names = Tiles.surface_names()
	var n := _surface_names.size()
	var per_row := 6
	for k in n:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(1, 1, 1)
		mi.mesh = bm
		mi.material_override = Tiles.surface_material(_surface_names[k])
		mi.position = Vector3((k % per_row - (per_row - 1) * 0.5) * 1.05, 0.5 + (k / per_row) * 1.05, -3.5)
		_surfaces_root.add_child(mi)
		var l := Label3D.new()
		l.text = _surface_names[k]
		l.font_size = 18
		l.pixel_size = 0.006
		l.outline_size = 4
		l.outline_modulate = UiStyle.OUTLINE
		l.position = mi.position + Vector3(0, 0, 0.52)
		_surfaces_root.add_child(l)


## Finds sprite files and adds a card for each new one.
func _scan() -> void:
	var names := PackedStringArray()
	for f in DirAccess.get_files_at(Tiles.DIR):
		if f.ends_with(".png"):
			names.append(f.get_basename())
	names.sort()
	var added := false
	for n in names:
		if not _cards.has(n):
			_cards[n] = _card(n)
			_gallery.add_child(_cards[n])
			added = true
	if added:
		# keep them sorted
		for i in names.size():
			_gallery.move_child(_cards[names[i]], i)
	if Tiles.surface_names() != _surface_names:
		_build_surfaces()


func _card(sprite_name: String) -> Control:
	var card := VBoxContainer.new()
	card.custom_minimum_size = Vector2(CARD, 0)
	var well := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = UiStyle.PANEL_LO
	sb.anti_aliasing = false
	sb.set_content_margin_all(6)
	well.add_theme_stylebox_override("panel", sb)
	card.add_child(well)
	var tr := TextureRect.new()
	tr.texture = Tiles.texture(sprite_name)   # updated in place when the file changes
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	tr.custom_minimum_size = Vector2(CARD - 12, CARD - 12)
	well.add_child(tr)
	var l := Label.new()
	l.text = sprite_name
	l.clip_text = true
	l.custom_minimum_size = Vector2(CARD, 0)
	card.add_child(l)
	var img := Tiles.raw(sprite_name)
	var sz := UiStyle.caption("%dx%d" % [img.get_width(), img.get_height()])
	card.add_child(sz)
	card.set_meta("size_label", sz)
	return card


func _process(delta: float) -> void:
	var rev := Tiles.revision
	Tiles.poll(delta)
	if Tiles.revision != rev:
		_status.text = "updated  %s" % Time.get_time_string_from_system()
		for n in _cards:
			var img := Tiles.raw(n)
			(_cards[n].get_meta("size_label") as Label).text = "%dx%d" % [img.get_width(), img.get_height()]
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 1.0
		_scan()
	# the character turns (front, edge-on, back) and switches weapons now and then
	if not _paused:
		_turn += delta * _speed
	_body.rotation.y = _turn
	# stand 2 s, walk (in place) 4 s, lie dead 2 s: shows every frame of the sheets
	_pose_t = fmod(_pose_t + delta, 8.0)
	var walking := _pose_t >= 2.0 and _pose_t < 6.0
	_body.dead = _pose_t >= 6.0
	_body.animate(delta, false, true, 3.0 if walking else 0.0)
	_pose.text = "dead" if _body.dead else ("walk  frame %d" % _body.shown_frame() if walking else "stand")
	_weapon_t += delta
	if _weapon_t > 4.0:
		_weapon_t = 0.0
		_weapon_i = (_weapon_i + 1) % WEAPONS.size()
		_body.set_held_weapon(WEAPONS[_weapon_i])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("release_mouse"):
		get_tree().change_scene_to_file("res://scenes/menu.tscn")
