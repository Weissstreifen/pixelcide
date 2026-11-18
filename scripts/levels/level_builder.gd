class_name LevelBuilder
extends Node3D
## Builds a level from simple primitives. Level scripts (see arena_01.gd) call these helpers.
## Every surface is textured with an 8x8 tile at 1 tile per meter (world triplanar).

var spawns: Array = []        # [Vector3 pos, float yaw]
var waypoints: Array[Vector3] = []
var dummy_spots: Array = []   # [Vector3 pos, float yaw, String mode ("normal", "spin", "duck")]
var pickups: Array[Pickup] = []
var _body: StaticBody3D
var level_name := "Untitled"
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
