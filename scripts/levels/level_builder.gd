class_name LevelBuilder
extends Node3D
## Builds a level from a `.level` file (docs/level_format.md): the cell grid becomes meshes and
## collision (TileMesher, in chunks), objects become spawns, pickups, jump pads, dummies, signs and
## Blockbench models. Every surface is textured with its 8x8 tile at 8 px per meter (world triplanar).

var spawns: Array = []        # [Vector3 pos, float yaw, int team (0 any, 1 / 2)]
var waypoints: Array[Vector3] = []
var dummy_spots: Array = []   # [Vector3 pos, float yaw, String mode ("normal", "spin", "duck")]
var pickups: Array[Pickup] = []
var pads: Array = []          # [Vector3 pos, Vector3 velocity, Vector2 size]
var teleporters: Array[Teleporter] = []
var data: LevelData
var level_name := "Untitled"
var file_path := ""
var file_hash := 0
var _body: StaticBody3D
var _chunks := {}             # Vector2i -> [Node3D meshes, Array of CollisionShape3D]
var _objects_root: Node3D
var _model_shapes: Array = []   # collision of models (rebuilt with the objects)
## Material for a surface name (the editor swaps in one that can cut away the layers above).
var material_for: Callable = Tiles.surface_material


func _ensure_body() -> void:
	if _body == null:
		_body = StaticBody3D.new()
		_body.collision_layer = Fighter.LAYER_WORLD
		_body.collision_mask = 0
		add_child(_body)


## Builds the level from a file. Returns false if the file can't be read.
func load_file(path: String) -> bool:
	var d := LevelData.load_file(path)
	if d == null:
		return false
	file_path = path
	file_hash = fnv1a(FileAccess.get_file_as_bytes(path))
	build(d)
	return true


## Builds everything from level data (replaces what was built before).
func build(d: LevelData) -> void:
	clear()
	data = d
	level_name = d.level_name
	_ensure_body()
	var n := TileMesher.chunk_count(d)
	for cz in n.y:
		for cx in n.x:
			rebuild_chunk(Vector2i(cx, cz))
	build_objects()


func clear() -> void:
	for k in _chunks.keys():   # a copy: _free_chunk erases from _chunks (erasing while iterating skipped chunks,
		_free_chunk(k)         # so after switching levels pieces of the old one stayed: walls, floors, collision)
	_chunks.clear()
	if _objects_root:
		_objects_root.queue_free()
		_objects_root = null
	spawns.clear()
	waypoints.clear()
	dummy_spots.clear()
	pickups.clear()
	pads.clear()


func _free_chunk(k: Vector2i) -> void:
	if not _chunks.has(k):
		return
	var c: Array = _chunks[k]
	if is_instance_valid(c[0]):
		c[0].queue_free()
	for cs in c[1]:
		if is_instance_valid(cs):
			cs.queue_free()
	_chunks.erase(k)


## Rebuilds the meshes and collision of one chunk (the editor calls this after painting).
func rebuild_chunk(k: Vector2i) -> void:
	_free_chunk(k)
	_ensure_body()
	var r := TileMesher.build_chunk(data, k.x, k.y)
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [k.x, k.y]
	add_child(root)
	for surf in r.meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = r.meshes[surf]
		mi.material_override = material_for.call(surf)
		root.add_child(mi)
	var shapes := []
	for s in r.shapes:
		var cs := CollisionShape3D.new()
		cs.shape = s[0]
		cs.transform = s[1]
		_body.add_child(cs)
		shapes.append(cs)
	_chunks[k] = [root, shapes]


## Rebuilds the chunks that hold any of these cells (and their neighbors' faces).
func rebuild_cells(cells: Array) -> void:
	var todo := {}
	for c: Vector3i in cells:
		for dx in [-1, 0, 1]:
			for dz in [-1, 0, 1]:
				var x: int = clampi(c.x + dx, 0, data.sx - 1)
				var z: int = clampi(c.z + dz, 0, data.sz - 1)
				todo[Vector2i(x / TileMesher.CHUNK, z / TileMesher.CHUNK)] = true
	for k in todo:
		rebuild_chunk(k)


## (Re)creates every object of the level: spawns, pickups, pads, dummies, signs, models.
func build_objects() -> void:
	if _objects_root:
		_objects_root.free()
	for cs in _model_shapes:
		if is_instance_valid(cs):
			cs.free()
	_model_shapes.clear()
	_objects_root = Node3D.new()
	_objects_root.name = "Objects"
	add_child(_objects_root)
	spawns.clear()
	waypoints.clear()
	dummy_spots.clear()
	pickups.clear()
	pads.clear()
	teleporters.clear()
	for o in data.objects:
		match o.kind:
			"spawn": spawn(o.pos, o.yaw, int(o.get("team", 0)))
			"waypoint": waypoints.append(o.pos)
			"pickup": pickup(o.pos, o.item)
			"pad": pad(o.pos, o.vel, o.size)
			"dummy": dummy_spots.append([o.pos, deg_to_rad(o.yaw), o.mode])
			"sign": sign_text(o.pos, o.text, o.yaw)
			"model": model(o)
			"teleporter": teleporter(o)


func pad(pos: Vector3, vel: Vector3, size := Vector2(2, 2)) -> void:
	pads.append([pos, vel, size])
	var plate := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x, 0.1, size.y)
	plate.mesh = bm
	plate.material_override = material_for.call("pad")
	plate.position = pos + Vector3(0, 0.05, 0)
	_objects_root.add_child(plate)
	var p := JumpPad.new()
	p.setup(size, vel)
	p.position = pos
	_objects_root.add_child(p)


func spawn(pos: Vector3, yaw_deg := 0.0, team := 0) -> void:
	spawns.append([pos, deg_to_rad(yaw_deg), team])
	waypoints.append(pos)


func pickup(pos: Vector3, kind: String) -> void:
	var p := Pickup.new()
	p.setup(kind)
	p.position = pos
	_objects_root.add_child(p)
	pickups.append(p)
	waypoints.append(pos)


func teleporter(o: Dictionary) -> void:
	var plate := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.8
	cm.bottom_radius = 0.8
	cm.height = 0.1
	cm.radial_segments = 8
	plate.mesh = cm
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = Tiles.texture("teleporter")
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	mat.emission_enabled = true
	mat.emission = Color("29adff") * 0.35
	plate.material_override = mat
	plate.position = o.pos + Vector3(0, 0.05, 0)
	_objects_root.add_child(plate)
	# a see-through column so you spot teleporters from afar
	var col := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = 0.6
	cyl.bottom_radius = 0.75
	cyl.height = 2.2
	cyl.radial_segments = 8
	cyl.cap_top = false
	cyl.cap_bottom = false
	col.mesh = cyl
	var cmat := StandardMaterial3D.new()
	cmat.albedo_color = Color(0.16, 0.68, 1.0, 0.22)
	cmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	col.material_override = cmat
	col.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	col.position = o.pos + Vector3(0, 1.1, 0)
	_objects_root.add_child(col)
	var t := Teleporter.new()
	t.setup(o.name, o.target, o.yaw)
	t.position = o.pos
	_objects_root.add_child(t)
	teleporters.append(t)


func teleporter_named(n: String) -> Teleporter:
	for t in teleporters:
		if t.pad_name == n:
			return t
	return null


## Floating text (the shooting range distances).
func sign_text(pos: Vector3, text: String, yaw_deg := 0.0) -> void:
	var l := Label3D.new()
	l.text = text
	l.font_size = 48
	l.pixel_size = 0.01
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	l.position = pos
	l.rotation_degrees.y = yaw_deg
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y   # readable from every side
	l.modulate = Color("ffec27")
	l.outline_size = 8
	_objects_root.add_child(l)


## Editor only: stand-ins for things the game doesn't draw (spawns, dummies, waypoints).
func preview_objects() -> void:
	for o in data.objects:
		match o.kind:
			"spawn", "dummy":
				var spr := Sprite3D.new()
				var col: int = LevelData.SPAWN_COLORS[clampi(int(o.get("team", 0)), 0, 2)] if o.kind == "spawn" else 8
				spr.texture = Tiles.texture("char_front")
				spr.modulate = Color.WHITE.lerp(Tiles.TEAM_COLORS[col], 0.6)   # the spawn's team color
				spr.pixel_size = Tuning.f("char.pixel_size")
				spr.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
				spr.centered = false
				spr.offset = Vector2(-4, 0)
				spr.region_enabled = true
				spr.region_rect = Rect2(0, 0, 8, 16)   # the standing frame of the sheet
				spr.alpha_cut = SpriteBase3D.ALPHA_CUT_DISCARD
				spr.position = o.pos
				spr.rotation.y = deg_to_rad(o.yaw)
				spr.double_sided = true
				_objects_root.add_child(spr)
			"waypoint":
				var mi := MeshInstance3D.new()
				var sm := SphereMesh.new()
				sm.radius = 0.15
				sm.height = 0.3
				mi.mesh = sm
				mi.position = o.pos + Vector3(0, 0.15, 0)
				_objects_root.add_child(mi)


## A Blockbench model: meshes + one collision box per cube (unless ghost).
func model(o: Dictionary) -> void:
	var m := BBModel.load_model(BBModel.DIR + o.file)
	if m == null:
		return
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(o.yaw)).scaled(Vector3.ONE * o.scale), o.pos)
	var inst := m.instantiate()
	inst.transform = xf
	_objects_root.add_child(inst)
	if not o.ghost:
		_ensure_body()
		for s in m.collision():
			var cs := CollisionShape3D.new()
			cs.shape = s[0]
			cs.transform = xf * s[1]
			_body.add_child(cs)
			_model_shapes.append(cs)


## Every solid box of the level as [Transform3D, Vector3 size] (for the nav baker).
func solid_boxes() -> Array:
	var out := []
	if _body:
		for cs in _body.get_children():
			if cs is CollisionShape3D and cs.shape is BoxShape3D:
				out.append([cs.transform, (cs.shape as BoxShape3D).size])
	return out


static func fnv1a(bytes: PackedByteArray) -> int:
	var h := 2166136261
	for b in bytes:
		h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	return h
