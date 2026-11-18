class_name LevelBuilder
extends Node3D
## Builds a level from simple primitives, usually from a `.level` file (docs/level_format.md).
## Every surface is textured with an 8x8 tile at 1 tile per meter (world triplanar).

var spawns: Array = []        # [Vector3 pos, float yaw]
var waypoints: Array[Vector3] = []
var dummy_spots: Array = []   # [Vector3 pos, float yaw, String mode ("normal", "spin", "duck")]
var pickups: Array[Pickup] = []
var pads: Array = []          # [Vector3 pos, Vector3 velocity, Vector2 size]
var _body: StaticBody3D
var level_name := "Untitled"
var file_path := ""
var file_hash := 0
var records: PackedStringArray = []   # the level as file lines (see docs/level_format.md)


func _ensure_body() -> void:
	if _body == null:
		_body = StaticBody3D.new()
		_body.collision_layer = Fighter.LAYER_WORLD
		_body.collision_mask = 0
		add_child(_body)


## Axis-aligned box given its min corner-ish center: center position, size.
func box(center: Vector3, size: Vector3, mat := "floor", yaw_deg := 0.0) -> void:
	_rec(["box", center.x, center.y, center.z, size.x, size.y, size.z, yaw_deg, mat])
	var xf := Transform3D(Basis.from_euler(Vector3(0, deg_to_rad(yaw_deg), 0)), center)
	_add_box(xf, size, mat)


## Box described by its floor footprint: x/z = min corner, y0 = bottom, y1 = top.
func block(x0: float, z0: float, x1: float, z1: float, y0: float, y1: float, mat := "floor") -> void:
	var c := Vector3((x0 + x1) * 0.5, (y0 + y1) * 0.5, (z0 + z1) * 0.5)
	box(c, Vector3(absf(x1 - x0), absf(y1 - y0), absf(z1 - z0)), mat)


## A ramp whose top surface goes from `a` to `b` (both points on the walking surface).
func ramp(a: Vector3, b: Vector3, width: float, mat := "metal", thickness := 0.4) -> void:
	_rec(["ramp", a.x, a.y, a.z, b.x, b.y, b.z, width, thickness, mat])
	var dir := b - a
	var length := dir.length()
	var fwd := dir / length
	var side := fwd.cross(Vector3.UP).normalized()
	var up := side.cross(fwd).normalized()
	var basis := Basis(side, up, -fwd)
	var center := (a + b) * 0.5 - up * thickness * 0.5
	_add_box(Transform3D(basis, center), Vector3(width, thickness, length), mat)


## Bridge between two points (flat, rotated around Y).
func bridge(a: Vector3, b: Vector3, width: float, mat := "wood", thickness := 0.4) -> void:
	ramp(a, b, width, mat, thickness)


func _add_box(xf: Transform3D, size: Vector3, mat: String) -> void:
	_ensure_body()
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = Tiles.surface_material(mat)
	mi.transform = xf
	add_child(mi)
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	cs.transform = xf
	_body.add_child(cs)


func pad(pos: Vector3, vel: Vector3, size := Vector2(2, 2)) -> void:
	_rec(["pad", pos.x, pos.y, pos.z, vel.x, vel.y, vel.z, size.x, size.y])
	_add_box(Transform3D(Basis(), pos + Vector3(0, 0.05, 0)), Vector3(size.x, 0.1, size.y), "pad")
	pads.append([pos, vel, size])
	var p := JumpPad.new()
	p.setup(size, vel)
	p.position = pos
	add_child(p)


func spawn(pos: Vector3, yaw_deg := 0.0) -> void:
	_rec(["spawn", pos.x, pos.y, pos.z, yaw_deg])
	spawns.append([pos, deg_to_rad(yaw_deg)])
	waypoints.append(pos)


func waypoint(pos: Vector3) -> void:
	_rec(["waypoint", pos.x, pos.y, pos.z])
	waypoints.append(pos)


func pickup(pos: Vector3, kind: String) -> void:
	_rec(["pickup", pos.x, pos.y, pos.z, kind])
	var p := Pickup.new()
	p.setup(kind)
	p.position = pos
	add_child(p)
	pickups.append(p)
	waypoints.append(pos)


func dummy(pos: Vector3, yaw_deg := 0.0, mode := "normal") -> void:
	_rec(["dummy", pos.x, pos.y, pos.z, yaw_deg, mode])
	dummy_spots.append([pos, deg_to_rad(yaw_deg), mode])


## Sign made of a label in 3D (for the shooting range distances).
func sign_text(pos: Vector3, text: String, yaw_deg := 0.0) -> void:
	_rec(["sign", pos.x, pos.y, pos.z, yaw_deg, '"%s"' % text])
	var l := Label3D.new()
	l.text = text
	l.font_size = 48
	l.pixel_size = 0.01
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	l.position = pos
	l.rotation_degrees.y = yaw_deg
	l.modulate = Color("ffec27")
	l.outline_size = 8
	add_child(l)


func _rec(parts: Array) -> void:
	var out := PackedStringArray()
	for p in parts:
		if p is float or p is int:
			var t := "%.3f" % p
			t = t.rstrip("0").rstrip(".")
			out.append("0" if t == "-0" or t == "" else t)
		else:
			out.append(str(p))
	records.append(" ".join(out))


func save_file(path: String) -> void:
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_line("paper_level 1")
	f.store_line('name "%s"' % level_name)
	for r in records:
		f.store_line(r)


## Splits a level file line into tokens ("quoted" = one token, # = comment).
static func tokenize(line: String) -> PackedStringArray:
	var out := PackedStringArray()
	var i := 0
	var n := line.length()
	while i < n:
		var c := line[i]
		if c == " " or c == "\t" or c == "\r":
			i += 1
			continue
		if c == "#":
			break
		if c == '"':
			var j := line.find('"', i + 1)
			if j < 0:
				j = n
			out.append(line.substr(i + 1, j - i - 1))
			i = j + 1
			continue
		var k := i
		while k < n and line[k] != " " and line[k] != "\t" and line[k] != "\r":
			k += 1
		out.append(line.substr(i, k - i))
		i = k
	return out


## Builds the level from a `.level` file (docs/level_format.md). Returns false if the file can't be read.
func load_file(path: String) -> bool:
	var text := FileAccess.get_file_as_string(path)
	if text == "" and not FileAccess.file_exists(path):
		push_error("level file not found: " + path)
		return false
	file_path = path
	file_hash = fnv1a(text.to_utf8_buffer())
	for line in text.split("\n"):
		var t := tokenize(line)
		if t.is_empty():
			continue
		var v := func(k: int) -> Vector3: return Vector3(float(t[k]), float(t[k + 1]), float(t[k + 2]))
		match t[0]:
			"name":
				level_name = t[1] if t.size() > 1 else "Untitled"
			"box":
				box(v.call(1), v.call(4), t[8] if t.size() > 8 else "floor", float(t[7]))
			"ramp":
				ramp(v.call(1), v.call(4), float(t[7]), t[9] if t.size() > 9 else "metal", float(t[8]))
			"pad":
				pad(v.call(1), v.call(4), Vector2(float(t[7]), float(t[8])))
			"spawn":
				spawn(v.call(1), float(t[4]))
			"waypoint":
				waypoint(v.call(1))
			"pickup":
				pickup(v.call(1), t[4])
			"dummy":
				dummy(v.call(1), float(t[4]), t[5] if t.size() > 5 else "normal")
			"sign":
				sign_text(v.call(1), t[5] if t.size() > 5 else "", float(t[4]))
	return true


static func fnv1a(data: PackedByteArray) -> int:
	var h := 2166136261
	for b in data:
		h = ((h ^ b) * 16777619) & 0xFFFFFFFF
	return h


## Every solid box of the level as [Transform3D, Vector3 size] (for the nav baker).
func solid_boxes() -> Array:
	var out := []
	if _body:
		for cs in _body.get_children():
			if cs is CollisionShape3D and cs.shape is BoxShape3D:
				out.append([cs.transform, (cs.shape as BoxShape3D).size])
	return out
