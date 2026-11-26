class_name LevelEditor
extends Node3D
## Pixelcide level editor, like a sandbox game's creative mode: you fly through the real level (the
## game's meshes, sky and models) and build with what you hold.
##
## Fly: WASD, Space up, C down, Shift faster, mouse to look. Left click uses what you hold (places
## it), or breaks what you look at when the eraser is on (E toggles it). Holding the button keeps going.
## Blocks are 1 m (they sit on whole metres, breaking takes the whole block); H switches to half blocks
## (0.5 m layers, placed and broken one at a time).
## Middle click picks what you look at into your hand, right click forgets a started rectangle / box.
## Tab switches the mode: single, rectangle (a flat area, on a floor or a wall), box (a volume): click one
## corner, then the other (a box: then look up or down for the height and click a third time); it fills,
## or with the eraser empties (and removes the objects inside). 1-9 / wheel choose the hotbar slot, Q opens
## the inventory (all blocks, models and objects; click one or press 1-9 over it). R turns what you look at
## (ramps, models, spawns ...; Shift: models by 15 degrees), F shows its properties (jump pad launch,
## teleporter target, model scale ...).
## Ctrl+Z / Ctrl+Y undo / redo, Ctrl+S save, F5 play, Esc menu (open, save, new, bake nav, level name).
##
## What the inventory offers comes from the files (see EditorItems): a new surface_<name>.png is a new
## block, a new .bbmodel a new model. Building past the edge of the level makes the level bigger.

const UNDO_MAX := 200
const REACH := 120.0
const SPEED := 12.0
const FAST := 3.5            # Shift: speed times this
const REPEAT := 0.18         # holding a mouse button: one more action every this many seconds
const LAYER_PICK := 1 << 10  # editor only: boxes around the objects, so you can look at them
const MAX_SIZE := 512        # cells per axis at most (growing the level)
const GROW_STEP := 16
const MODES := ["single", "rectangle", "box", "ramp"]
const MAX_FILL := 2000000    # cells per rectangle / box at most

var data: LevelData
var path := ""
var dirty := false
var builder: LevelBuilder
var camera: Camera3D
var ui: EditorUI
var nav: NavGraph
var hotbar: Array = []       # 9 items (Dictionary, {} = empty); objects picked with middle click keep a "template"
var slot := 0
var target := {}             # what the crosshair is on: {"type": "cell" / "object", "cell", "place", "point", "normal", "index"}
var yaw := 0.0
var pitch := 0.0
var mode := "single"
var erasing := false         # the eraser (E): left click breaks / empties instead of placing
var fly_look := false        # true: W / S fly where you look (up and down too); false: level (menu toggle)
var half := false            # half blocks (H): place and erase single 0.5 m layers instead of 1 m blocks
var corner := {}             # rectangle / box: the first corner, {"action": "place" / "erase", "cell", "normal"}

var _vel := Vector3.ZERO
var _picks: Node3D
var _outline: MeshInstance3D
var _ghost: MeshInstance3D
var _ghost_mat: StandardMaterial3D
var _model_ghost: Node3D      # a see-through copy of the held model where it would go
var _model_ghost_key := ""
var _undo: Array = []
var _redo: Array = []
var _pending_cells := {}
var _held := {}              # mouse button -> seconds until it acts again
var _model_bodies: Array[RID] = []
var _bake_thread: Thread
var _bake_started := 0
var _bake_output: Array = []
var _model_mtimes := {}
var _model_poll := 0.0


func _ready() -> void:
	InputSetup.register()
	Game.add_environment(self)
	builder = LevelBuilder.new()
	builder.name = "Level"
	add_child(builder)
	_picks = Node3D.new()
	_picks.name = "Picks"
	add_child(_picks)
	camera = Camera3D.new()
	camera.fov = 80.0
	camera.far = 1500.0
	camera.near = 0.05
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF   # it moves every frame, not per tick
	add_child(camera)
	camera.make_current()
	_outline = _line_box_instance(Color(0.05, 0.05, 0.08))
	_ghost = MeshInstance3D.new()
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(1, 1, 1, 0.22)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_ghost.material_override = gm
	_ghost_mat = gm
	_ghost.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ghost.visible = false
	add_child(_ghost)
	add_child(EditorThumbs.new())
	ui = EditorUI.new()
	ui.editor = self
	add_child(ui)
	_load_hotbar()
	var start := ""
	var args := OS.get_cmdline_user_args()
	var i := args.find("--edit")
	if i >= 0 and i + 1 < args.size() and not args[i + 1].begins_with("--"):
		start = args[i + 1]
	if start == "":
		start = _cfg().get_value("editor", "last", "res://levels/atoll.level")
	if not start.begins_with("res://") and not start.is_absolute_path():
		start = "res://" + start
	start = _local(start)
	if not FileAccess.file_exists(start) and FileAccess.file_exists("res://levels/" + start.get_file()):
		start = "res://levels/" + start.get_file()   # an old absolute path (the project folder moved)
	if not open_level(start):
		new_level()
	var dev := args.find("--dev-script")
	if dev >= 0 and dev + 1 < args.size():
		add_child(load(args[dev + 1]).new())
	else:
		capture_mouse(true)


# =========================================================================== files

func new_level() -> void:
	var d := LevelData.create(64, 24, 64, Vector3(-32, -1.0, -32))
	var ch := d.tile_char("grass", "block")
	for z in d.sz:
		for x in d.sx:
			d.set_cell(x, 0, z, ch)
			d.set_cell(x, 1, z, ch)
	d.objects.append({"kind": "spawn", "pos": Vector3(0.5, 0, 0.5), "yaw": 0.0, "team": 0})
	_set_data(d, "")
	_place_camera()


## Paths inside the project as res:// (so they survive moving the project folder).
static func _local(p: String) -> String:
	var l := ProjectSettings.localize_path(p)
	return l if l.begins_with("res://") else p


func open_level(p: String) -> bool:
	p = _local(p)
	var d := LevelData.load_file(p)
	if d == null:
		return false
	_set_data(d, p)
	_remember(p)
	_place_camera()
	return true


func _set_data(d: LevelData, p: String) -> void:
	data = d
	path = p
	dirty = false
	_undo.clear()
	_redo.clear()
	_pending_cells.clear()
	nav = NavGraph.load_for_level(p) if p != "" else null
	_full_rebuild()
	if ui:
		ui.refresh_title()


func _full_rebuild() -> void:
	builder.build(data)
	_rebuild_objects()


## Where the camera starts: where you left this level, else above the first spawn looking at the middle.
func _place_camera() -> void:
	var cfg := _cfg()
	var saved: Variant = cfg.get_value("camera", path) if path != "" and cfg.has_section_key("camera", path) else null
	if saved is Array and saved.size() == 3:
		camera.position = saved[0]
		yaw = saved[1]
		pitch = saved[2]
	else:
		var spawns := data.objects_of("spawn")
		var p: Vector3 = spawns[0].pos if not spawns.is_empty() else data.cell_center(data.sx / 2, data.sy / 2, data.sz / 2)
		camera.position = p + Vector3(0, 6, 0)
		var mid := data.origin + Vector3(data.sx * data.cell_w, 0, data.sz * data.cell_w) * 0.5
		var to := mid - camera.position
		yaw = atan2(-to.x, -to.z) if Vector2(to.x, to.z).length() > 1.0 else 0.0
		pitch = deg_to_rad(-20)
	_vel = Vector3.ZERO
	_apply_look()


func save() -> void:
	if path == "":
		ui.ask_save_as()
		return
	save_as(path)


func save_as(p: String) -> void:
	if not p.ends_with(".level"):
		p += ".level"
	p = _local(p)
	if data.save_file(p):
		path = p
		dirty = false
		_remember(p)
		ui.refresh_title()
		ui.toast("Saved " + p.get_file())


func _cfg() -> ConfigFile:
	var cfg := ConfigFile.new()
	cfg.load("user://editor.cfg")
	return cfg


## Dev scripts (tests) leave the player's editor.cfg alone (last level, camera, hotbar).
func _testing() -> bool:
	return "--dev-script" in OS.get_cmdline_user_args()


func _remember(p: String) -> void:
	if _testing():
		return
	var cfg := _cfg()
	cfg.set_value("editor", "last", p)
	cfg.save("user://editor.cfg")


func _save_view() -> void:
	if path == "" or camera == null or _testing():
		return
	var cfg := _cfg()
	cfg.set_value("camera", path, [camera.position, yaw, pitch])
	cfg.set_value("editor", "hotbar", hotbar.map(func(it: Dictionary) -> Variant:
		return [it.id, it.get("template", {})] if not it.is_empty() else []))
	cfg.save("user://editor.cfg")


func set_fly_look(on: bool) -> void:
	fly_look = on
	if _testing():
		return
	var cfg := _cfg()
	cfg.set_value("editor", "fly_look", on)
	cfg.save("user://editor.cfg")


func _load_hotbar() -> void:
	fly_look = bool(_cfg().get_value("editor", "fly_look", false))
	hotbar = []
	var saved: Variant = _cfg().get_value("editor", "hotbar", [])
	for k in 9:
		var it := {}
		if saved is Array and k < saved.size() and saved[k] is Array and saved[k].size() == 2:
			it = EditorItems.by_id(saved[k][0])
			if not it.is_empty() and saved[k][1] is Dictionary and not saved[k][1].is_empty():
				it["template"] = saved[k][1]
		hotbar.append(it)
	if hotbar.all(func(it: Dictionary) -> bool: return it.is_empty()):
		var ids := ["block:brick", "block:stone", "block:wood", "block:grass", "ramp:wood", "ramp:stone",
			"block:bark", "block:leaves", "spawn"]
		for k in 9:
			hotbar[k] = EditorItems.by_id(ids[k])


func _exit_tree() -> void:
	_save_view()
	if _bake_thread:
		_bake_thread.wait_to_finish()


# =========================================================================== flying + looking

func capture_mouse(on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


func flying() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _apply_look() -> void:
	camera.rotation = Vector3(pitch, yaw, 0)


func _process(delta: float) -> void:
	Tiles.poll(delta)
	if not _pending_cells.is_empty():
		builder.rebuild_cells(_pending_cells.keys())
		_pending_cells.clear()
	_fly(delta)
	_repeat(delta)
	_poll_bake()
	_model_poll -= delta
	if _model_poll <= 0.0:
		_model_poll = 1.0
		_check_models()


func _physics_process(_delta: float) -> void:
	if data:
		target = ray_target()
		_show_target()


func _fly(delta: float) -> void:
	var wish := Vector3.ZERO
	if flying():
		var basis := camera.global_transform.basis if fly_look else Basis(Vector3.UP, yaw)
		wish += basis * Vector3(Input.get_axis("move_left", "move_right"), 0, Input.get_axis("move_forward", "move_back"))
		if Input.is_key_pressed(KEY_SPACE):
			wish.y += 1.0
		if Input.is_key_pressed(KEY_C):
			wish.y -= 1.0
	var speed := SPEED * (FAST if Input.is_key_pressed(KEY_SHIFT) and flying() else 1.0)
	var goal := wish.normalized() * speed if wish.length() > 0.01 else Vector3.ZERO
	_vel = _vel.lerp(goal, 1.0 - exp(-delta * 12.0))
	camera.position += _vel * delta


func _unhandled_input(event: InputEvent) -> void:
	if data == null:
		return
	if event is InputEventMouseMotion and flying():
		var d: Vector2 = event.relative * Tuning.f("camera.sensitivity")
		if Tuning.b("camera.invert_y"):
			d.y = -d.y
		yaw -= deg_to_rad(d.x)
		pitch = clampf(pitch - deg_to_rad(d.y), deg_to_rad(-89), deg_to_rad(89))
		_apply_look()
	elif event is InputEventMouseButton:
		var b: int = event.button_index
		if not flying():
			if event.pressed and b == MOUSE_BUTTON_LEFT and not ui.panel_open():
				capture_mouse(true)
			return
		if event.pressed and b in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			select_slot(slot + (1 if b == MOUSE_BUTTON_WHEEL_DOWN else -1))
		elif b == MOUSE_BUTTON_RIGHT:
			if event.pressed and not corner.is_empty():
				corner = {}
				ui.toast("Corners forgotten")
		elif b in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_MIDDLE]:
			if event.pressed:
				_act(b)
				if mode == "single" or b == MOUSE_BUTTON_MIDDLE:
					_held[b] = REPEAT * 1.6   # the first repeat waits a bit longer
			else:
				_held.erase(b)
	elif event is InputEventKey and event.pressed and not event.echo:
		_key(event)


func _repeat(delta: float) -> void:
	if not flying():
		_held.clear()
		return
	for b in _held.keys():
		_held[b] -= delta
		if _held[b] <= 0.0:
			_held[b] = REPEAT
			target = ray_target()   # the block placed a moment ago is there now
			_act(b)


func _act(button: int) -> void:
	if button == MOUSE_BUTTON_MIDDLE:
		pick(target)
	elif mode != "single":
		region_click("erase" if erasing else "place", target)
	elif erasing:
		break_target(target)
	else:
		place(hotbar[slot], target)


## H: half blocks on / off.
func toggle_half() -> void:
	half = not half
	corner = {}
	ui.toast("Half blocks: 0.5 m layers" if half else "Whole blocks: 1 m")


## E: the eraser on / off.
func toggle_eraser() -> void:
	erasing = not erasing
	corner = {}
	ui.toast("Eraser on: left click breaks" if erasing else "Eraser off: left click places")


func _key(k: InputEventKey) -> void:
	if ui.key(k):
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_ESCAPE and not corner.is_empty():   # first Esc: forget the first corner
		corner = {}
		get_viewport().set_input_as_handled()
		return
	if k.ctrl_pressed:
		match k.keycode:
			KEY_Z: undo()
			KEY_Y: redo()
			KEY_S: save()
			_: return
	else:
		match k.keycode:
			KEY_Q: ui.toggle_inventory()
			KEY_E: toggle_eraser()
			KEY_H: toggle_half()
			KEY_TAB: cycle_mode()
			KEY_R: rotate_target(target, (-15.0 if k.shift_pressed else -90.0))
			KEY_F: ui.show_props(live(target).get("index", -1) if target.get("type", "") == "object" else -1)
			KEY_F1: ui.toggle_help()
			KEY_F5: play()
			KEY_ESCAPE: ui.toggle_menu()
			_:
				if k.keycode >= KEY_1 and k.keycode <= KEY_9:
					select_slot(k.keycode - KEY_1)
				else:
					return
	get_viewport().set_input_as_handled()


func cycle_mode() -> void:
	set_mode(MODES[(MODES.find(mode) + 1) % MODES.size()])


func set_mode(m: String) -> void:
	mode = m
	corner = {}
	ui.toast("Mode: %s   (Tab switches)" % m.capitalize())


func select_slot(k: int) -> void:
	slot = posmod(k, 9)
	ui.slot_changed()


## The hotbar slot `k` holds `item` now (inventory clicks, middle click).
func set_slot_item(k: int, item: Dictionary) -> void:
	hotbar[k] = item
	ui.slot_changed()


# =========================================================================== looking at things

## What a ray from the camera hits first: a cell of the grid or an object (models, spawns, pickups ...).
func ray_target(from := Vector3.INF, dir := Vector3.INF) -> Dictionary:
	if from == Vector3.INF:
		from = camera.global_position
		dir = -camera.global_transform.basis.z
	var space := get_world_3d().direct_space_state
	var to := from + dir * REACH
	var q := PhysicsRayQueryParameters3D.create(from, to, Fighter.LAYER_WORLD, _model_bodies)
	var hw := space.intersect_ray(q)
	var qp := PhysicsRayQueryParameters3D.create(from, to, LAYER_PICK)
	var hp := space.intersect_ray(qp)
	var dw := from.distance_to(hw.position) if not hw.is_empty() else INF
	var dp := from.distance_to(hp.position) if not hp.is_empty() else INF
	if dp < INF and dp <= dw + 0.02:
		return {"type": "object", "index": int(hp.collider.get_meta("index")), "point": hp.position,
			"normal": hp.normal, "dist": dp, "cell": data.cell_at(hp.position + hp.normal * 0.01),
			"place": data.cell_at(hp.position + hp.normal * 0.01)}
	if dw < INF:
		var cell := data.cell_at(hw.position - hw.normal * 0.01)
		if not data.is_solid(cell.x, cell.y, cell.z):   # on a ramp's slope the point may be just outside
			cell = data.cell_at(hw.position - hw.normal * 0.2)
		return {"type": "cell", "cell": cell, "place": cell + _axis(hw.normal), "point": hw.position,
			"normal": hw.normal, "dist": dw}
	return {}


## `t`, or {} if it points at an object that is gone (deleted, undone: the next physics frame aims again).
func live(t: Dictionary) -> Dictionary:
	if t.get("type", "") == "object" and (data == null or t.index < 0 or t.index >= data.objects.size()):
		return {}
	return t


## The main axis of a normal (a ramp's slope counts as its top).
static func _axis(n: Vector3) -> Vector3i:
	var a := n.abs()
	if a.y >= a.x and a.y >= a.z:
		return Vector3i(0, signi(roundi(signf(n.y))), 0)
	if a.x >= a.z:
		return Vector3i(signi(roundi(signf(n.x))), 0, 0)
	return Vector3i(0, 0, signi(roundi(signf(n.z))))


func _show_target() -> void:
	_outline.visible = false
	_ghost.visible = false
	target = live(target)
	(_outline.material_override as StandardMaterial3D).albedo_color = Color("ff004d") if erasing else Color(0.05, 0.05, 0.08)
	_show_model_ghost()
	if not flying() and ui.panel_open():
		return
	if target.is_empty() and not corner.has("base"):   # the box height step needs no aim
		return
	if not target.is_empty() and target.type == "cell":
		var lo := data.cell_min(target.cell.x, target.cell.y, target.cell.z)
		_set_line_box(_outline, AABB(lo, Vector3(data.cell_w, data.cell_h, data.cell_w)).grow(0.01))
	elif not target.is_empty():
		_set_line_box(_outline, _object_aabb(target.index).grow(0.02))
	if not corner.is_empty():
		var r := region(target)
		if not r.is_empty():
			var lo := data.cell_min(r[0].x, r[0].y, r[0].z)
			var hi := data.cell_min(r[1].x + 1, r[1].y + 1, r[1].z + 1)
			var bm := BoxMesh.new()
			bm.size = hi - lo + Vector3.ONE * 0.04
			_ghost.mesh = bm
			_ghost.position = (lo + hi) * 0.5
			_ghost_mat.albedo_color = Color(1, 0.2, 0.25, 0.3) if corner.action == "erase" else Color(1, 1, 1, 0.25)
			_ghost.visible = true
		return
	_ghost_mat.albedo_color = Color(1, 1, 1, 0.22)
	if erasing:   # red over the cell a click would break (objects: a red outline, see above)
		if not target.is_empty() and target.type == "cell":
			var bc := block_cells(target.cell)
			var box := AABB(data.cell_min(bc[0].x, bc[0].y, bc[0].z), Vector3(data.cell_w, data.cell_h * bc.size(), data.cell_w))
			var bm := BoxMesh.new()
			bm.size = box.size + Vector3.ONE * 0.04
			_ghost.mesh = bm
			_ghost.position = box.get_center()
			_ghost_mat.albedo_color = Color(1, 0.2, 0.25, 0.3)
			_ghost.visible = true
		return
	var item: Dictionary = hotbar[slot]
	if mode == "single" and not item.is_empty() and item.kind in ["block", "ramp"]:
		var cells := _cells_for(item, target)
		if not cells.is_empty():
			var lo := data.cell_min(cells[0].x, cells[0].y, cells[0].z)
			var bm := BoxMesh.new()
			bm.size = Vector3(data.cell_w, data.cell_h * cells.size(), data.cell_w) + Vector3.ONE * 0.02
			_ghost.mesh = bm
			_ghost.position = lo + bm.size * 0.5 - Vector3.ONE * 0.01
			_ghost.visible = true


const GHOST_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never;
uniform sampler2D albedo_tex : source_color, filter_nearest;
void fragment() {
	vec4 c = texture(albedo_tex, UV);
	if (c.a < 0.5) discard;
	ALBEDO = mix(c.rgb, vec3(1.0), 0.25);
	ALPHA = 0.5;
}
"""
static var _ghost_shader: Shader


## Holding a model: a see-through copy of it where a click would put it, turned the way it would be.
func _show_model_ghost() -> void:
	var item: Dictionary = hotbar[slot]
	var show: bool = not erasing and mode == "single" and not target.is_empty() and item.get("kind", "") == "model" \
		and (flying() or not ui.panel_open())
	if not show:
		if _model_ghost:
			_model_ghost.visible = false
		return
	var key := "%s@%d" % [item.file, FileAccess.get_modified_time(BBModel.DIR + item.file)]
	if key != _model_ghost_key:
		_model_ghost_key = key
		if _model_ghost:
			_model_ghost.queue_free()
			_model_ghost = null
		var m := BBModel.load_model(BBModel.DIR + item.file)
		if m == null or m.mesh == null:
			return
		if _ghost_shader == null:
			_ghost_shader = Shader.new()
			_ghost_shader.code = GHOST_SHADER
		var mi := MeshInstance3D.new()
		mi.mesh = m.mesh
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for k in m.mesh.get_surface_count():
			var src := m.mesh.surface_get_material(k)
			var gm := ShaderMaterial.new()
			gm.shader = _ghost_shader
			if src is ShaderMaterial:
				gm.set_shader_parameter("albedo_tex", (src as ShaderMaterial).get_shader_parameter("albedo_tex"))
			mi.set_surface_override_material(k, gm)
		_model_ghost = Node3D.new()
		_model_ghost.add_child(mi)
		add_child(_model_ghost)
	if _model_ghost == null:
		return
	var scale_by: float = item.get("template", {}).get("scale", 1.0)
	_model_ghost.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(_facing_yaw())).scaled(Vector3.ONE * scale_by),
		_object_spot(item, target))
	_model_ghost.visible = true


func _line_box_instance(color: Color) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := StandardMaterial3D.new()
	m.albedo_color = color
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.mesh = ImmediateMesh.new()
	mi.visible = false
	add_child(mi)
	return mi


func _set_line_box(mi: MeshInstance3D, b: AABB) -> void:
	var im: ImmediateMesh = mi.mesh
	im.clear_surfaces()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for e in [[0, 1], [1, 3], [3, 2], [2, 0], [4, 5], [5, 7], [7, 6], [6, 4], [0, 4], [1, 5], [2, 6], [3, 7]]:
		for k in e:
			im.surface_add_vertex(b.position + b.size * Vector3(k & 1, (k >> 1) & 1, (k >> 2) & 1))
	im.surface_end()
	mi.visible = true


# =========================================================================== building

## The cells of the 1 m block that holds cell c: the layers of that metre of height (blocks sit on whole
## metres, like the ground), or only c itself in half block mode.
func block_cells(c: Vector3i) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	var per := maxi(1, roundi(1.0 / data.cell_h))
	if half or per == 1:
		out.append(c)
		return out
	var base := c.y - posmod(roundi(data.origin.y / data.cell_h) + c.y, per)
	for k in per:
		out.append(Vector3i(c.x, base + k, c.z))
	return out


## The cells a block item fills when used on target `t` (bottom first; [] if there is no room): the free
## layers of the 1 m block in front of what you look at (a half block below or above stays, the rest is
## filled up), one layer in half block mode. A ramp is always one layer (the lowest free one).
func _cells_for(item: Dictionary, t: Dictionary) -> Array[Vector3i]:
	var out: Array[Vector3i] = []
	if t.is_empty():
		return out
	var c: Vector3i = t.place
	if data.is_solid(c.x, c.y, c.z):
		return out   # no room (e.g. the block placed a moment ago, before its collision exists)
	for b in block_cells(c):
		if not data.is_solid(b.x, b.y, b.z):
			out.append(b)
			if item.kind == "ramp":
				break
	return out


## Uses `item` on target `t`: puts the block / ramp in the cell(s) in front of what you look at, or
## the object or model onto it. Returns whether something was placed.
func place(item: Dictionary, t: Dictionary) -> bool:
	if item.is_empty() or t.is_empty():
		return false
	if item.kind in ["block", "ramp"]:
		var shape := ramp_facing() if item.kind == "ramp" else "block"
		var ch := data.tile_char(item.surface, shape)
		if ch == "":
			ui.toast("The level has 90 different tiles already")
			return false
		var cells := _cells_for(item, t)
		if cells.is_empty():
			return false
		var changes := {}
		for c in cells:
			changes[c] = ch
		set_cells(changes)
		return true
	var o := make_object(item, _object_spot(item, t), _facing_yaw())
	add_object(o)
	return true


## Where an object goes: on top of what you look at (0.5 m grid; models 0.5 m too), or at the foot of
## the cell in front of a wall.
func _object_spot(_item: Dictionary, t: Dictionary) -> Vector3:
	var p: Vector3 = t.point
	var step := 0.5
	if t.normal.y > 0.6:
		return Vector3(snappedf(p.x - data.origin.x, step) + data.origin.x, snappedf(p.y, 0.01),
			snappedf(p.z - data.origin.z, step) + data.origin.z)
	var c: Vector3i = t.place
	var foot := data.cell_center(c.x, c.y, c.z)
	foot.y = data.layer_y(c.y)
	return foot


## A new object for `item` (a copy of the item's template if it was picked from the level).
func make_object(item: Dictionary, pos: Vector3, yaw_deg: float) -> Dictionary:
	var o: Dictionary
	if item.has("template"):
		o = item.template.duplicate(true)
	elif item.kind == "model":
		o = {"kind": "model", "file": item.file, "scale": 1.0, "ghost": false}
	else:
		var id: String = item.object
		if id.begins_with("spawn"):
			o = {"kind": "spawn", "team": int(id.substr(6)) if id.length() > 5 else 0}
		elif id.begins_with("pickup:"):
			o = {"kind": "pickup", "item": id.substr(7)}
		else:
			match id:
				"pad": o = {"kind": "pad", "vel": Vector3(0, 18, 0), "size": Vector2(2, 2)}
				"teleporter": o = {"kind": "teleporter", "name": _free_teleporter_name(), "target": ""}
				"dummy": o = {"kind": "dummy", "mode": "normal"}
				"sign": o = {"kind": "sign", "text": "Sign"}
				_: o = {"kind": id}
	o["pos"] = pos
	if o.kind in ["spawn", "dummy", "teleporter", "model", "sign"]:
		o["yaw"] = yaw_deg
	if o.kind == "teleporter" and item.has("template"):
		o["name"] = _free_teleporter_name()
	return o


func _free_teleporter_name() -> String:
	var used := {}
	for o in data.objects:
		if o.kind == "teleporter":
			used[o.name] = true
	var k := 1
	while used.has("tp%d" % k):
		k += 1
	return "tp%d" % k


## The way you look, snapped to 90 degrees (yaw in degrees, the level file's convention): spawns, dummies,
## teleporters and models you place turn the way you look (R turns them afterwards).
func _facing_yaw() -> float:
	return wrapf(snappedf(rad_to_deg(yaw), 90.0), -180.0, 180.0)


## A ramp placed now rises away from you.
func ramp_facing() -> String:
	var f := -camera.global_transform.basis.z
	if absf(f.x) > absf(f.z):
		return "ramp_e" if f.x > 0.0 else "ramp_w"
	return "ramp_n" if f.z < 0.0 else "ramp_s"


## Rectangle / box mode: the first click sets a corner, the second (same button) fills or empties.
func region_click(action: String, t: Dictionary) -> void:
	if mode == "ramp" and action == "erase":
		ui.toast("The ramp tool builds: switch the eraser off (E), or use box mode to erase")
		return
	if corner.is_empty() or corner.action != action:
		if t.is_empty():
			return
		var item: Dictionary = hotbar[slot]
		if action == "place" and (item.is_empty() or not item.kind in ["block", "ramp"]):
			ui.toast("Rectangles, boxes and ramps are built from blocks or ramps: hold one")
			return
		corner = {"action": action, "cell": t.place if action == "place" else t.cell, "normal": _axis(t.normal)}
		return
	if mode == "ramp":
		var cells := ramp_cells(corner.cell, t)
		corner = {}
		build_ramp(cells)
		return
	var r := region(t)
	if r.is_empty():
		return
	if mode == "box" and not corner.has("base"):   # the ground area is set: now the height
		corner.base = r
		corner.pillar = data.cell_center(corner.far.x, corner.far.y, corner.far.z)
		return
	var action_was: String = corner.action
	corner = {}
	fill_region(r[0], r[1], action_was)


## The cells between the first corner and target `t`: [lo, hi] (inclusive), [] if nothing is aimed at.
## A rectangle stays in the plane of the face the first click was on (floor, ceiling or wall); placed
## on a floor with blocks it is as thick as a block. A box: first a flat ground area (like a rectangle
## on the floor), then its height follows where you look (up or down) at the second corner.
func region(t: Dictionary) -> Array:
	if corner.is_empty():
		return []
	if mode == "ramp":   # the box around the ramp it would build
		var cells := ramp_cells(corner.cell, t)
		if cells.is_empty():
			return []
		var lo: Vector3i = cells.keys()[0]
		var hi: Vector3i = lo
		for c: Vector3i in cells:
			lo = Vector3i(mini(lo.x, c.x), mini(lo.y, c.y), mini(lo.z, c.z))
			hi = Vector3i(maxi(hi.x, c.x), maxi(hi.y, c.y), maxi(hi.z, c.z))
		return [lo, hi]
	var a: Vector3i = corner.cell
	if corner.has("base"):
		var lo: Vector3i = corner.base[0]
		var hi: Vector3i = corner.base[1]
		var p: Vector3 = corner.pillar
		var cy := clampi(data.cell_at(Vector3(p.x, _aim_height(p), p.z)).y, a.y - 200, a.y + 200)
		lo.y = mini(lo.y, cy)
		hi.y = maxi(hi.y, cy)
		return _whole_blocks(lo, hi)
	if t.is_empty():
		return []
	var b: Vector3i = t.place if corner.action == "place" else t.cell
	var n: Vector3i = corner.normal
	if mode == "box":
		b.y = a.y
	elif n.x != 0:
		b.x = a.x
	elif n.z != 0:
		b.z = a.z
	else:
		b.y = a.y
	corner.far = b
	var lo := Vector3i(mini(a.x, b.x), mini(a.y, b.y), mini(a.z, b.z))
	var hi := Vector3i(maxi(a.x, b.x), maxi(a.y, b.y), maxi(a.z, b.z))
	return _whole_blocks(lo, hi)


## Ramp mode: the cells of a ramp from `a` (the first click: where it starts, at the bottom) toward target
## `t` (cell -> shape: "block" for the solid part under the slope, ramp_n/e/s/w for the slope). It rises
## one layer (0.5 m) per metre toward the second click and is as wide as the two clicks span across.
## Second click higher up (on a wall top): the ramp ends right at it, you walk onto the top. Second click
## at the same height or lower: the ramp runs that far.
func ramp_cells(a: Vector3i, t: Dictionary) -> Dictionary:
	var out := {}
	if t.is_empty():
		return out
	var b: Vector3i = t.place
	var d := Vector2i(b.x - a.x, b.z - a.z)
	var dir: Vector3i
	if d == Vector2i.ZERO:   # straight above / below the start: the way you look
		var f := -camera.global_transform.basis.z
		dir = Vector3i(signi(roundi(signf(f.x))), 0, 0) if absf(f.x) > absf(f.z) else Vector3i(0, 0, signi(roundi(signf(f.z))))
	elif absi(d.x) >= absi(d.y):
		dir = Vector3i(signi(d.x), 0, 0)
	else:
		dir = Vector3i(0, 0, signi(d.y))
	var shape: String = {Vector3i(1, 0, 0): "ramp_e", Vector3i(-1, 0, 0): "ramp_w",
		Vector3i(0, 0, -1): "ramp_n", Vector3i(0, 0, 1): "ramp_s"}[dir]
	var across_x := dir.z != 0   # the width runs along x when the ramp runs along z
	var w0 := mini(a.x, b.x) if across_x else mini(a.z, b.z)
	var w1 := maxi(a.x, b.x) if across_x else maxi(a.z, b.z)
	var columns := []   # [cell on the run line, the layer of its slope cell]
	if b.y > a.y:
		var rise := mini(b.y - a.y, 200)
		for k in range(1, rise + 1):
			columns.append([b - dir * k, b.y - k])
	else:
		var run := absi(d.x) if dir.x != 0 else absi(d.y)
		for i in mini(run + 1, 200):
			columns.append([a + dir * i, a.y + i])
	for col in columns:
		var base: Vector3i = col[0]
		var top: int = col[1]
		for w in range(w0, w1 + 1):
			var c := Vector3i(w, 0, base.z) if across_x else Vector3i(base.x, 0, w)
			for y in range(mini(a.y, top), top):
				out[Vector3i(c.x, y, c.z)] = "block"
			out[Vector3i(c.x, top, c.z)] = shape
	return out


## Builds ramp_cells' result from the held block / ramp's surface. One undo step.
func build_ramp(cells: Dictionary) -> void:
	var item: Dictionary = hotbar[slot]
	if cells.is_empty() or item.is_empty() or not item.kind in ["block", "ramp"]:
		return
	if cells.size() > MAX_FILL:
		ui.toast("Too big: %d cells" % cells.size())
		return
	var changes := {}
	for c: Vector3i in cells:
		var ch := data.tile_char(item.surface, cells[c])
		if ch == "":
			return
		changes[c] = ch
	set_cells(changes)
	ui.toast("Ramp: %d cells" % changes.size())


## lo..hi grown to whole 1 m blocks in height (not in half block mode).
func _whole_blocks(lo: Vector3i, hi: Vector3i) -> Array:
	lo.y = block_cells(lo)[0].y
	hi.y = block_cells(hi)[-1].y
	return [lo, hi]


## The height you look at on the vertical line through `p`: the point of that line nearest the view ray.
func _aim_height(p: Vector3) -> float:
	var o := camera.global_position
	var d := -camera.global_transform.basis.z
	var w := o - p
	var denom := 1.0 - d.y * d.y
	if denom < 0.0001:   # looking straight up / down
		return p.y
	return p.y + (w.y - d.y * d.dot(w)) / denom


## Fills cells lo..hi with the held block (ramps turned the way you look), or empties them and removes
## the objects in there. One undo step.
func fill_region(lo: Vector3i, hi: Vector3i, action: String) -> void:
	var size := hi - lo + Vector3i.ONE
	if size.x * size.y * size.z > MAX_FILL:
		ui.toast("Too big: %d cells (at most %d)" % [size.x * size.y * size.z, MAX_FILL])
		return
	var changes := {}
	if action == "place":
		var item: Dictionary = hotbar[slot]
		if item.is_empty() or not item.kind in ["block", "ramp"]:
			return
		var ch := data.tile_char(item.surface, ramp_facing() if item.kind == "ramp" else "block")
		if ch == "":
			return
		for y in range(lo.y, hi.y + 1):
			for z in range(lo.z, hi.z + 1):
				for x in range(lo.x, hi.x + 1):
					changes[Vector3i(x, y, z)] = ch
		set_cells(changes)
		ui.toast("Filled %d cells" % changes.size())
		return
	var a := Vector3i(maxi(lo.x, 0), maxi(lo.y, 0), maxi(lo.z, 0))
	var b := Vector3i(mini(hi.x, data.sx - 1), mini(hi.y, data.sy - 1), mini(hi.z, data.sz - 1))
	for y in range(a.y, b.y + 1):
		for z in range(a.z, b.z + 1):
			for x in range(a.x, b.x + 1):
				if data.is_solid(x, y, z):
					changes[Vector3i(x, y, z)] = LevelData.AIR
	var entry := set_cells(changes, false)
	var box := AABB(data.cell_min(lo.x, lo.y, lo.z), Vector3(size.x * data.cell_w, size.y * data.cell_h, size.z * data.cell_w)).grow(0.01)
	var before := data.objects.duplicate(true)
	var kept := data.objects.filter(func(o: Dictionary) -> bool: return not (o.has("pos") and box.has_point(o.pos)))
	var removed := data.objects.size() - kept.size()
	var items: Array = [] if entry.is_empty() else [entry]
	if removed > 0:
		data.objects = kept
		items.append({"t": "objects", "before": before, "after": data.objects.duplicate(true)})
		_rebuild_objects()
	if not items.is_empty():
		_push({"t": "group", "items": items})
	ui.toast("Emptied %d cells%s" % [changes.size(), ", removed %d objects" % removed if removed > 0 else ""])


func break_target(t: Dictionary) -> void:
	t = live(t)
	if t.is_empty():
		return
	if t.type == "cell":
		var changes := {}
		for c in block_cells(t.cell):   # the whole 1 m block (half block mode: the one layer)
			if data.is_solid(c.x, c.y, c.z):
				changes[c] = LevelData.AIR
		set_cells(changes)
	else:
		remove_object(t.index)


## Middle click: what you look at goes into your hand (the slot that already has it, else the current one).
## Objects keep their settings (a model's scale, a pad's launch ...).
func pick(t: Dictionary) -> void:
	t = live(t)
	if t.is_empty():
		return
	var item: Dictionary
	if t.type == "cell":
		item = EditorItems.for_cell(data, t.cell)
	else:
		var o: Dictionary = data.objects[t.index]
		item = EditorItems.for_object(o)
		if item.is_empty():
			return
		var tmpl := o.duplicate(true)
		tmpl.erase("pos")
		var plain := make_object(EditorItems.by_id(item.id), Vector3.ZERO, 0.0)
		plain.erase("pos")
		tmpl.erase("yaw")
		plain.erase("yaw")
		if o.kind == "teleporter":
			tmpl.erase("name")
			plain.erase("name")
		if tmpl != plain:   # only if it differs from a new one
			item["template"] = tmpl
			item["name"] += " (copy)"
	if item.is_empty():
		return
	for k in 9:
		if not hotbar[k].is_empty() and hotbar[k].id == item.id and hotbar[k].get("template", {}) == item.get("template", {}):
			select_slot(k)
			return
	set_slot_item(slot, item)


## R: turns ramps and objects (models, spawns, dummies, teleporters, signs) by `deg`.
func rotate_target(t: Dictionary, deg: float) -> void:
	t = live(t)
	if t.is_empty():
		return
	if t.type == "cell":
		var ch := data.get_cell(t.cell.x, t.cell.y, t.cell.z)
		var shape := data.shape_of(ch)
		if not shape.begins_with("ramp"):
			return
		var order := ["ramp_n", "ramp_e", "ramp_s", "ramp_w"]
		var next: String = order[(order.find(shape) + (1 if deg < 0 else 3)) % 4]
		set_cells({t.cell: data.tile_char(data.surface_of(ch), next)})
	else:
		var o: Dictionary = data.objects[t.index]
		if not o.has("yaw"):
			return
		var step := deg if o.kind == "model" else signf(deg) * 90.0
		change_object(t.index, func(x: Dictionary) -> void: x.yaw = wrapf(x.yaw + step, -180.0, 180.0))


# =========================================================================== changing the level (undo)

## Sets cells (Vector3i -> palette char); grows the level first when a cell is outside it. One undo
## step (push = false: returns the step for the caller to push with more).
func set_cells(changes: Dictionary, push := true) -> Dictionary:
	var lo := Vector3i(0, 0, 0)
	var hi := Vector3i(data.sx - 1, data.sy - 1, data.sz - 1)
	for c: Vector3i in changes:
		lo = Vector3i(mini(lo.x, c.x), mini(lo.y, c.y), mini(lo.z, c.z))
		hi = Vector3i(maxi(hi.x, c.x), maxi(hi.y, c.y), maxi(hi.z, c.z))
	var group := []
	if lo != Vector3i.ZERO or hi != Vector3i(data.sx - 1, data.sy - 1, data.sz - 1):
		var before := _state()
		var shift: Variant = _grow(lo, hi)
		if shift == null:
			ui.toast("The level can't get any bigger (%d cells)" % MAX_SIZE)
			return {}
		group.append({"t": "full", "before": before, "after": _state()})
		var moved := {}
		for c: Vector3i in changes:
			moved[c + (shift as Vector3i)] = changes[c]
		changes = moved
	var diff := {}
	for c: Vector3i in changes:
		var old := data.get_cell(c.x, c.y, c.z)
		if old != changes[c]:
			diff[c] = [old, changes[c]]
	if diff.is_empty() and group.is_empty():
		return {}
	group.append({"t": "cells", "diff": diff})
	_apply_cells(diff, 1)
	var entry := {"t": "group", "items": group}
	if push:
		_push(entry)
	return entry


func _apply_cells(diff: Dictionary, side: int) -> void:
	for c: Vector3i in diff:
		data.set_cell(c.x, c.y, c.z, diff[c][side])
		_pending_cells[c] = true


## Makes the grid hold cells lo..hi (in today's cell coordinates). Returns how far the old cells moved,
## or null if the level would get too big.
func _grow(lo: Vector3i, hi: Vector3i) -> Variant:
	var pad := func(v: int) -> int: return ceili(float(v) / GROW_STEP) * GROW_STEP
	var shift := Vector3i(pad.call(maxi(0, -lo.x)), maxi(0, -lo.y) + (4 if lo.y < 0 else 0), pad.call(maxi(0, -lo.z)))
	var grow_hi := Vector3i(pad.call(maxi(0, hi.x - data.sx + 1)), maxi(0, hi.y - data.sy + 1) + (4 if hi.y >= data.sy else 0),
		pad.call(maxi(0, hi.z - data.sz + 1)))
	var n := Vector3i(data.sx, data.sy, data.sz) + shift + grow_hi
	if n.x > MAX_SIZE or n.y > MAX_SIZE or n.z > MAX_SIZE:
		return null
	data.resize(n.x, n.y, n.z, shift)
	_full_rebuild()
	return shift


func add_object(o: Dictionary) -> void:
	var before := data.objects.duplicate(true)
	data.objects.append(o)
	_objects_changed(before)


func remove_object(i: int) -> void:
	if i < 0 or i >= data.objects.size():
		return
	var before := data.objects.duplicate(true)
	var gone: Dictionary = data.objects[i]
	data.objects.remove_at(i)
	if gone.kind == "teleporter":   # nothing goes to it any more
		for o in data.objects:
			if o.kind == "teleporter" and o.target == gone.name:
				o.target = ""
	_objects_changed(before)


## Changes object i with `apply` (called with the object), one undo step.
func change_object(i: int, apply: Callable) -> void:
	if i < 0 or i >= data.objects.size():
		return
	var before := data.objects.duplicate(true)
	apply.call(data.objects[i])
	_objects_changed(before)


var merge_undo := 0   # while > 0 (a number field being dragged): changes with that number are one undo step


func _objects_changed(before: Array) -> void:
	var after := data.objects.duplicate(true)
	var last: Dictionary = _undo[-1] if not _undo.is_empty() else {}
	if merge_undo > 0 and last.get("merge", 0) == merge_undo and _redo.is_empty():
		last.after = after   # the same drag: keep the first "before"
		dirty = true
	else:
		_push({"t": "objects", "before": before, "after": after, "merge": merge_undo})
	_rebuild_objects()


func change_level(apply: Callable) -> void:
	var before := _state()
	apply.call()
	_push({"t": "full", "before": before, "after": _state()})
	ui.refresh_title()


func _push(entry: Dictionary) -> void:
	_undo.append(entry)
	if _undo.size() > UNDO_MAX:
		_undo.pop_front()
	_redo.clear()
	dirty = true
	ui.refresh_title()


func undo() -> void:
	if _undo.is_empty():
		ui.toast("Nothing to undo")
		return
	var e: Dictionary = _undo.pop_back()
	_apply_entry(e, 0)
	_redo.append(e)


func redo() -> void:
	if _redo.is_empty():
		ui.toast("Nothing to redo")
		return
	var e: Dictionary = _redo.pop_back()
	_apply_entry(e, 1)
	_undo.append(e)


## side 0: back to before, 1: to after.
func _apply_entry(e: Dictionary, side: int) -> void:
	match e.t:
		"group":
			var items: Array = e.items.duplicate()
			if side == 0:
				items.reverse()
			for it in items:
				_apply_entry(it, side)
		"cells":
			_apply_cells(e.diff, side)
		"objects":
			data.objects = (e.before if side == 0 else e.after).duplicate(true)
			_rebuild_objects()
		"full":
			_restore(e.before if side == 0 else e.after)
	dirty = true
	ui.refresh_title()


func _state() -> Array:
	return [data.cells.duplicate(), data.objects.duplicate(true), data.palette.duplicate(true),
		Vector3i(data.sx, data.sy, data.sz), data.origin, data.level_name, data.bots]


func _restore(s: Array) -> void:
	var size: Vector3i = s[3]
	var regrid: bool = size != Vector3i(data.sx, data.sy, data.sz) or s[4] != data.origin
	data.cells = s[0].duplicate()
	data.objects = s[1].duplicate(true)
	data.palette = s[2].duplicate(true)
	data.sx = size.x
	data.sy = size.y
	data.sz = size.z
	data.origin = s[4]
	data.level_name = s[5]
	data.bots = s[6]
	if regrid:
		_full_rebuild()
	else:
		_pending_cells.clear()
		builder.build(data)
		_rebuild_objects()


# =========================================================================== objects in the scene

func _rebuild_objects() -> void:
	target = {}   # an object index may point elsewhere now; aimed again next physics frame
	builder.build_objects()
	builder.preview_objects()
	_model_bodies.clear()
	for n in builder._objects_root.get_children():
		if n is StaticBody3D:
			_model_bodies.append(n.get_rid())
	for c in _picks.get_children():
		c.free()
	for i in data.objects.size():
		var body := StaticBody3D.new()
		body.collision_layer = LAYER_PICK
		body.collision_mask = 0
		body.set_meta("index", i)
		for s in _pick_shapes(data.objects[i]):
			var cs := CollisionShape3D.new()
			cs.shape = s[0]
			cs.transform = s[1]
			body.add_child(cs)
		_picks.add_child(body)


## Boxes you can look at for an object: a model's cubes, a spawn's body, a pad's plate ...
func _pick_shapes(o: Dictionary) -> Array:
	var box := func(size: Vector3, center: Vector3) -> Array:
		var b := BoxShape3D.new()
		b.size = size
		return [b, Transform3D(Basis(), center)]
	var p: Vector3 = o.get("pos", Vector3.ZERO)
	match o.kind:
		"model":
			var m := BBModel.load_model(BBModel.DIR + o.file)
			if m == null:
				return [box.call(Vector3.ONE, p + Vector3(0, 0.5, 0))]
			var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(o.yaw)).scaled(Vector3.ONE * o.scale), p)
			var out := []
			for s in m.collision():
				out.append([s[0], xf * s[1]])
			if out.is_empty():
				var b := BoxShape3D.new()
				b.size = m.bounds.size.max(Vector3.ONE * 0.1)
				out.append([b, xf * Transform3D(Basis(), m.bounds.get_center())])
			return out
		"spawn", "dummy": return [box.call(Vector3(0.8, 1.8, 0.8), p + Vector3(0, 0.9, 0))]
		"pickup": return [box.call(Vector3(1.0, 1.2, 1.0), p + Vector3(0, 0.6, 0))]
		"pad": return [box.call(Vector3(o.size.x, 0.3, o.size.y), p + Vector3(0, 0.15, 0))]
		"teleporter": return [box.call(Vector3(1.6, 2.2, 1.6), p + Vector3(0, 1.1, 0))]
		"sign": return [box.call(Vector3(1.2, 0.5, 1.2), p)]
		"waypoint": return [box.call(Vector3(0.4, 0.4, 0.4), p + Vector3(0, 0.15, 0))]
	return [box.call(Vector3(0.5, 0.5, 0.5), p)]


func _object_aabb(i: int) -> AABB:
	var out := AABB()
	var first := true
	for s in _pick_shapes(data.objects[i]):
		var b: BoxShape3D = s[0]
		var a: AABB = s[1] * AABB(-b.size * 0.5, b.size)
		out = a if first else out.merge(a)
		first = false
	return out


## Rebuilds models when their files change (Blockbench saves).
func _check_models() -> void:
	var changed := false
	for m in BBModel.list():
		var t := FileAccess.get_modified_time(BBModel.DIR + m)
		if _model_mtimes.get(m, t) != t:
			changed = true
		_model_mtimes[m] = t
	if changed and data:
		_rebuild_objects()


# =========================================================================== level settings, play, nav

func set_level_name(n: String) -> void:
	change_level(func() -> void: data.level_name = n)


func set_bots(n: int) -> void:
	change_level(func() -> void: data.bots = n)


func play() -> void:
	if path == "":
		ui.ask_save_as()
		return
	if dirty:
		save()
	_save_view()
	var args := ["--path", ProjectSettings.globalize_path("res://"), "--", "--level", ProjectSettings.globalize_path(path)]
	OS.create_process(OS.get_executable_path(), args)
	ui.toast("Started the game with " + path.get_file())


func bake_nav() -> void:
	if _bake_thread:
		ui.toast("Already baking...")
		return
	if path == "" or dirty:
		save()
		if path == "":
			return
	_bake_output = []
	_bake_started = Time.get_ticks_msec()
	var args := ["--headless", "--path", ProjectSettings.globalize_path("res://"), "--fixed-fps", "120", "--",
		"--bake-nav", ProjectSettings.globalize_path(path)]
	_bake_thread = Thread.new()
	_bake_thread.start(func() -> int: return OS.execute(OS.get_executable_path(), args, _bake_output, true))


func _poll_bake() -> void:
	if _bake_thread == null:
		return
	if _bake_thread.is_alive():
		ui.status_extra = "Baking nav... %d s" % ((Time.get_ticks_msec() - _bake_started) / 1000)
		return
	ui.status_extra = ""
	var code: int = _bake_thread.wait_to_finish()
	_bake_thread = null
	var out := "\n".join(_bake_output)
	var last := ""
	for line in out.split("\n"):
		if line.begins_with("[nav]"):
			last = line
	nav = NavGraph.load_for_level(path)
	ui.toast(last if code == 0 and last != "" else "Bake failed (%d): %s" % [code, out.right(200)])


func back_to_menu() -> void:
	_save_view()
	capture_mouse(false)
	get_tree().change_scene_to_file("res://scenes/menu.tscn")
