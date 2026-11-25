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


const BUDGET_MS := 8   # build_async: main-thread work per frame (the loading screen keeps moving)
var timing := {}   # build_async: ms in total, the longest chunk-adding step, placing the objects

## The same as build, for loading screens: the chunks' meshes and collision are computed on worker threads
## (TileMesher only reads the level data), the main thread just adds the finished chunks each frame, so the
## screen keeps moving. `progress(p)` gets 0..1 along the way.
func build_async(d: LevelData, progress: Callable) -> void:
	var t0 := Time.get_ticks_msec()
	var longest := 0                  # the longest main-thread step (ms), for timing
	clear()
	data = d
	level_name = d.level_name
	_ensure_body()
	var n := TileMesher.chunk_count(d)
	var keys: Array[Vector2i] = []
	for cz in n.y:
		for cx in n.x:
			keys.append(Vector2i(cx, cz))
	var finished: Array = []          # [index, result] from the workers
	var lock := Mutex.new()
	var task := WorkerThreadPool.add_group_task(func(i: int) -> void:
		var r := TileMesher.build_chunk(d, keys[i].x, keys[i].y)
		lock.lock()
		finished.append([i, r])
		lock.unlock(), keys.size(), -1, false, "level chunks")
	var added := 0
	while added < keys.size():
		await get_tree().process_frame
		lock.lock()
		var ready := finished.duplicate()
		finished.clear()
		lock.unlock()
		var ta := Time.get_ticks_msec()
		for e in ready:
			if Time.get_ticks_msec() - ta > BUDGET_MS:
				lock.lock()
				finished.push_front(e)   # the rest next frame
				lock.unlock()
				continue
			_free_chunk(keys[e[0]])
			_add_chunk(keys[e[0]], e[1])
			added += 1
		longest = maxi(longest, Time.get_ticks_msec() - ta)
		progress.call(float(added) / (keys.size() + 1))
	WorkerThreadPool.wait_for_group_task_completion(task)
	# the Blockbench models (JSON with embedded textures: the slow part of the objects) load on the workers
	# too; build_objects then finds them in the cache
	var files: Array[String] = []
	for o in d.objects:
		if o.kind == "model" and not BBModel.DIR + str(o.file) in files:
			files.append(BBModel.DIR + str(o.file))
	if not files.is_empty():
		var models := WorkerThreadPool.add_group_task(func(i: int) -> void: BBModel.load_model(files[i]),
			files.size(), -1, false, "level models")
		while not WorkerThreadPool.is_group_task_completed(models):
			await get_tree().process_frame
		WorkerThreadPool.wait_for_group_task_completion(models)
	var tb := Time.get_ticks_msec()
	await build_objects_async()
	timing = {"total": Time.get_ticks_msec() - t0, "chunk_add_max": longest, "objects": Time.get_ticks_msec() - tb}
	progress.call(1.0)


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
	_add_chunk(k, TileMesher.build_chunk(data, k.x, k.y))


## Puts a computed chunk (TileMesher.build_chunk) into the scene: its meshes and collision shapes.
func _add_chunk(k: Vector2i, r: Dictionary) -> void:
	var root := Node3D.new()
	root.name = "Chunk_%d_%d" % [k.x, k.y]
	add_child(root)
	for surf in r.meshes:
		var mi := MeshInstance3D.new()
		mi.mesh = r.meshes[surf]
		mi.material_override = material_for.call(surf)
		root.add_child(mi)
	# its own small body, filled before it enters the scene: one registration, however big the level is
	# (all shapes on one body made every new shape cost more than the one before)
	var body := _solid_body()
	for s in r.shapes:
		var cs := CollisionShape3D.new()
		cs.shape = s[0]
		cs.transform = s[1]
		body.add_child(cs)
	root.add_child(body)
	_chunks[k] = [root, []]


## Rebuilds the chunks that hold any of these cells (and their neighbors' faces).
func rebuild_cells(cells: Array) -> void:
	var todo := {}
	var n := TileMesher.CHUNK
	for c: Vector3i in cells:
		var k := Vector2i(c.x / n, c.z / n)
		todo[k] = true
		# a neighbor chunk only when the cell is on its edge (its faces toward the cell change)
		var dx := -1 if c.x % n == 0 else (1 if c.x % n == n - 1 else 0)
		var dz := -1 if c.z % n == 0 else (1 if c.z % n == n - 1 else 0)
		if dx != 0:
			todo[Vector2i(clampi((c.x + dx) / n, 0, (data.sx - 1) / n), k.y)] = true
		if dz != 0:
			todo[Vector2i(k.x, clampi((c.z + dz) / n, 0, (data.sz - 1) / n))] = true
		if dx != 0 and dz != 0:
			todo[Vector2i(clampi((c.x + dx) / n, 0, (data.sx - 1) / n), clampi((c.z + dz) / n, 0, (data.sz - 1) / n))] = true
	for k in todo:
		rebuild_chunk(k)


## (Re)creates every object of the level: spawns, pickups, pads, dummies, signs, models.
func build_objects() -> void:
	_objects_begin()
	for o in data.objects:
		_object(o)


## build_objects for loading screens: at most BUDGET_MS of work per frame.
func build_objects_async() -> void:
	_objects_begin()
	var ta := Time.get_ticks_msec()
	for o in data.objects:
		_object(o)
		if Time.get_ticks_msec() - ta > BUDGET_MS:
			await get_tree().process_frame
			ta = Time.get_ticks_msec()


func _objects_begin() -> void:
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


func _object(o: Dictionary) -> void:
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
		var body := _solid_body()   # each model its own body (see _add_chunk)
		for s in m.collision():
			var cs := CollisionShape3D.new()
			cs.shape = s[0]
			cs.transform = xf * s[1]
			body.add_child(cs)
		_objects_root.add_child(body)


## Every solid box of the level as [Transform3D, Vector3 size] (for the nav baker): the chunks' and the
## models' bodies (all at the level's origin, so a shape's transform is its place in the level).
func solid_boxes() -> Array:
	var out := []
	var bodies: Array = []
	for c in _chunks.values():
		if is_instance_valid(c[0]):
			bodies.append_array(c[0].get_children().filter(func(n: Node) -> bool: return n is StaticBody3D))
	if _objects_root:
		bodies.append_array(_objects_root.get_children().filter(func(n: Node) -> bool: return n is StaticBody3D))
	if _body:
		bodies.append(_body)
	for b in bodies:
		for cs in b.get_children():
			if cs is CollisionShape3D and cs.shape is BoxShape3D:
				out.append([cs.transform, (cs.shape as BoxShape3D).size])
	return out


func _solid_body() -> StaticBody3D:
	var b := StaticBody3D.new()
	b.collision_layer = Fighter.LAYER_WORLD
	b.collision_mask = 0
	return b


static func fnv1a(bytes: PackedByteArray) -> int:
	var h := 2166136261
	for b in bytes:
		h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	return h
