class_name TileMesher
extends RefCounted
## Turns the cell grid of a LevelData into meshes (one per surface, faces between solid cells left out)
## and collision shapes (blocks merged into big boxes, ramps as wedges). Works in chunks of
## CHUNK x CHUNK columns, so the editor only rebuilds what changed.

const CHUNK := 16

# ramp_e in a unit cell (x right, y up, z south): low at x = 0, high at x = 1
const _RAMP_PTS := [
	Vector3(0, 0, 0), Vector3(1, 0, 0), Vector3(1, 0, 1), Vector3(0, 0, 1),   # bottom 0..3
	Vector3(1, 1, 0), Vector3(1, 1, 1),                                       # high edge 4, 5
]
const _RAMP_YAW := {"ramp_e": 0.0, "ramp_n": PI * 0.5, "ramp_w": PI, "ramp_s": -PI * 0.5}


static func chunk_count(d: LevelData) -> Vector2i:
	return Vector2i(ceili(float(d.sx) / CHUNK), ceili(float(d.sz) / CHUNK))


## {"meshes": {surface: ArrayMesh}, "shapes": [[Shape3D, Transform3D], ...]} for one chunk.
static func build_chunk(d: LevelData, cx: int, cz: int, with_collision := true) -> Dictionary:
	var x0 := cx * CHUNK
	var z0 := cz * CHUNK
	var x1 := mini(x0 + CHUNK, d.sx)
	var z1 := mini(z0 + CHUNK, d.sz)
	var buf := {}   # surface -> [verts, normals]
	var air := LevelData.AIR.unicode_at(0)
	var block_of := {}   # char code -> true if a full block
	for ch in d.palette:
		block_of[ch.unicode_at(0)] = d.palette[ch].shape == "block"
	var w := d.cell_w
	var h := d.cell_h
	for y in d.sy:
		for z in range(z0, z1):
			var row := (y * d.sz + z) * d.sx
			for x in range(x0, x1):
				var c := d.cells[row + x]
				if c == air:
					continue
				var ch := char(c)
				var surf := d.surface_of(ch)
				if not buf.has(surf):
					buf[surf] = [PackedVector3Array(), PackedVector3Array()]
				var b: Array = buf[surf]
				var o := d.cell_min(x, y, z)
				if block_of.get(c, true):
					_block_faces(d, x, y, z, o, w, h, b, block_of)
				else:
					_ramp_faces(d, x, y, z, o, w, h, d.shape_of(ch), b, block_of)
	var meshes := {}
	for surf in buf:
		var b: Array = buf[surf]
		if b[0].is_empty():
			continue
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = b[0]
		arr[Mesh.ARRAY_NORMAL] = b[1]
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		meshes[surf] = m
	var shapes := []
	if with_collision:
		shapes = _collision(d, x0, z0, x1, z1, block_of)
	return {"meshes": meshes, "shapes": shapes}


static func _full(d: LevelData, x: int, y: int, z: int, block_of: Dictionary) -> bool:
	if x < 0 or y < 0 or z < 0 or x >= d.sx or y >= d.sy or z >= d.sz:
		return false
	var c := d.cells[(y * d.sz + z) * d.sx + x]
	return c != 46 and block_of.get(c, true)   # 46 = '.'


static func _quad(b: Array, a: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, n: Vector3) -> void:
	var v: PackedVector3Array = b[0]
	var nn: PackedVector3Array = b[1]
	v.append_array([a, p1, p2, a, p2, p3])
	for k in 6:
		nn.append(n)
	b[0] = v
	b[1] = nn


static func _tri(b: Array, a: Vector3, p1: Vector3, p2: Vector3, n: Vector3) -> void:
	var v: PackedVector3Array = b[0]
	var nn: PackedVector3Array = b[1]
	v.append_array([a, p1, p2])
	for k in 3:
		nn.append(n)
	b[0] = v
	b[1] = nn


# Godot faces are clockwise seen from the front.
static func _block_faces(d: LevelData, x: int, y: int, z: int, o: Vector3, w: float, h: float, b: Array, bo: Dictionary) -> void:
	var X := Vector3(w, 0, 0)
	var Y := Vector3(0, h, 0)
	var Z := Vector3(0, 0, w)
	if not _full(d, x, y + 1, z, bo):   # top
		_quad(b, o + Y, o + Y + X, o + Y + X + Z, o + Y + Z, Vector3.UP)
	if not _full(d, x, y - 1, z, bo):   # bottom
		_quad(b, o, o + Z, o + X + Z, o + X, Vector3.DOWN)
	if not _full(d, x + 1, y, z, bo):   # east
		_quad(b, o + X, o + X + Z, o + X + Z + Y, o + X + Y, Vector3.RIGHT)
	if not _full(d, x - 1, y, z, bo):   # west
		_quad(b, o + Z, o, o + Y, o + Z + Y, Vector3.LEFT)
	if not _full(d, x, y, z + 1, bo):   # south
		_quad(b, o + Z + X, o + Z, o + Z + Y, o + Z + X + Y, Vector3.BACK)
	if not _full(d, x, y, z - 1, bo):   # north
		_quad(b, o, o + X, o + X + Y, o + Y, Vector3.FORWARD)


static func _ramp_basis(shape: String) -> Basis:
	return Basis(Vector3.UP, _RAMP_YAW.get(shape, 0.0))


## Corner k of a ramp in world space.
static func _ramp_point(k: int, o: Vector3, w: float, h: float, basis: Basis) -> Vector3:
	var p: Vector3 = _RAMP_PTS[k] - Vector3(0.5, 0, 0.5)
	p = basis * p + Vector3(0.5, 0, 0.5)
	return o + Vector3(p.x * w, p.y * h, p.z * w)


static func _ramp_faces(d: LevelData, x: int, y: int, z: int, o: Vector3, w: float, h: float, shape: String, b: Array, bo: Dictionary) -> void:
	var basis := _ramp_basis(shape)
	var P := func(k: int) -> Vector3: return _ramp_point(k, o, w, h, basis)
	var p0: Vector3 = P.call(0)
	var p1: Vector3 = P.call(1)
	var p2: Vector3 = P.call(2)
	var p3: Vector3 = P.call(3)
	var p4: Vector3 = P.call(4)
	var p5: Vector3 = P.call(5)
	# slope
	var n := (p4 - p0).cross(p3 - p0).normalized()
	if n.y < 0.0:
		n = -n
	_quad(b, p0, p4, p5, p3, n)
	# bottom
	if not _full(d, x, y - 1, z, bo):
		_quad(b, p0, p3, p2, p1, Vector3.DOWN)
	# high side (unless a block is there)
	var hi_dir := basis * Vector3.RIGHT
	var nb := Vector3i(x, y, z) + Vector3i(roundi(hi_dir.x), 0, roundi(hi_dir.z))
	if not _full(d, nb.x, nb.y, nb.z, bo):
		_quad(b, p1, p2, p5, p4, hi_dir)
	# two triangle sides
	var side := basis * Vector3.FORWARD
	_tri(b, p0, p1, p4, side)
	_tri(b, p3, p5, p2, -side)


## Collision: blocks merged greedily per layer into rectangles, then stacked rectangles merged upward.
static func _collision(d: LevelData, x0: int, z0: int, x1: int, z1: int, bo: Dictionary) -> Array:
	var shapes := []
	var nx := x1 - x0
	var nz := z1 - z0
	var open := {}   # "x0,z0,x1,z1" -> [y_start, y_end] of a box still growing upward
	var rects_prev := {}
	for y in d.sy + 1:
		var rects := {}
		if y < d.sy:
			var used := PackedByteArray()
			used.resize(nx * nz)
			for z in nz:
				for x in nx:
					if used[z * nx + x] or not _full(d, x0 + x, y, z0 + z, bo):
						continue
					var ex := x
					while ex + 1 < nx and not used[z * nx + ex + 1] and _full(d, x0 + ex + 1, y, z0 + z, bo):
						ex += 1
					var ez := z
					var grow := true
					while grow and ez + 1 < nz:
						for k in range(x, ex + 1):
							if used[(ez + 1) * nx + k] or not _full(d, x0 + k, y, z0 + ez + 1, bo):
								grow = false
								break
						if grow:
							ez += 1
					for zz in range(z, ez + 1):
						for xx in range(x, ex + 1):
							used[zz * nx + xx] = 1
					rects["%d,%d,%d,%d" % [x, z, ex, ez]] = true
		# close boxes that don't continue on this layer, extend those that do
		for key in rects_prev:
			if rects.has(key):
				open[key][1] = y
			else:
				shapes.append(_box_shape(d, key, open[key][0], open[key][1], x0, z0))
				open.erase(key)
		for key in rects:
			if not open.has(key):
				open[key] = [y, y]
		rects_prev = rects
	# ramps: one wedge each
	for y in d.sy:
		for z in range(z0, z1):
			for x in range(x0, x1):
				var c := d.cells[(y * d.sz + z) * d.sx + x]
				if c == 46 or bo.get(c, true):
					continue
				var basis := _ramp_basis(d.shape_of(char(c)))
				var o := d.cell_min(x, y, z)
				var pts := PackedVector3Array()
				for k in 6:
					pts.append(_ramp_point(k, o, d.cell_w, d.cell_h, basis))
				var cs := ConvexPolygonShape3D.new()
				cs.points = pts
				shapes.append([cs, Transform3D.IDENTITY])
	return shapes


static func _box_shape(d: LevelData, key: String, ya: int, yb: int, x0: int, z0: int) -> Array:
	var p := key.split(",")
	var ax := x0 + int(p[0])
	var az := z0 + int(p[1])
	var bx := x0 + int(p[2])
	var bz := z0 + int(p[3])
	var lo := d.cell_min(ax, ya, az)
	var hi := d.cell_min(bx + 1, yb + 1, bz + 1)
	var bs := BoxShape3D.new()
	bs.size = hi - lo
	return [bs, Transform3D(Basis(), (lo + hi) * 0.5)]
