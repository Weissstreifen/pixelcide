class_name BBModel
extends RefCounted
## Loads Blockbench models (.bbmodel, any format) from assets/models/: every cube element becomes
## textured geometry (face UVs, face UV rotation, element and group rotations) and a collision box.
## 16 Blockbench units = 1 m. Models are cached and reloaded when the file changes.

const DIR := "res://assets/models/"

static var _cache := {}   # path -> [mtime, BBModel]
static var _lock := Mutex.new()   # models may load on worker threads (LevelBuilder.build_async): cache + shader

## Overlapping faces in one plane (round shapes made of turned boxes: octagon rings, a square + the same
## square turned 45 degrees) would z-fight. Instead of moving geometry, every cube gets a depth priority
## (its index, 0..PRIORITIES-1, in UV2.x): its faces are drawn a hair closer in the depth buffer, so where two
## faces share a plane the same one always wins. The nudge grows with distance like the depth buffer's steps
## do: ~2.5 mm per level at 5 m, ~2 cm at 45 m (more than the depth buffer's step there). Collision is not touched.
const PRIORITIES := 8
const SHADER_CODE := """
shader_type spatial;
render_mode diffuse_burley, specular_disabled;
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap;   // mipmaps: no shimmer far away
uniform vec4 albedo : source_color = vec4(1.0);
uniform float depth_nudge = 0.001;
void vertex() {
	POSITION = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	// a constant in clip z = a nudge in view depth proportional to the distance (with the near plane)
	POSITION.z -= UV2.x * depth_nudge * 0.03;
}
void fragment() {
	vec4 c = texture(albedo_tex, UV) * albedo;
	if (c.a < 0.5) discard;
	ALBEDO = c.rgb;
	ROUGHNESS = 1.0;
}
"""
static var _shader: Shader

var path := ""
var mesh: ArrayMesh
var boxes: Array = []      # [Transform3D (model space, box centered), Vector3 size]
var bounds := AABB()


static func load_model(p: String) -> BBModel:
	var mtime := FileAccess.get_modified_time(p)
	_lock.lock()
	var hit: Array = _cache.get(p, [])
	_lock.unlock()
	if not hit.is_empty() and hit[0] == mtime:
		return hit[1]
	if not FileAccess.file_exists(p):
		push_warning("model not found: " + p)
		return null
	var json: Variant = JSON.parse_string(FileAccess.get_file_as_string(p))
	if not json is Dictionary:
		push_warning("not a Blockbench model: " + p)
		return null
	var m := BBModel.new()
	m.path = p
	m._build(json)
	_lock.lock()
	_cache[p] = [mtime, m]
	_lock.unlock()
	return m


static func clear_cache() -> void:
	_cache.clear()


## All .bbmodel files in assets/models/ (names relative to it).
static func list() -> PackedStringArray:
	var out := PackedStringArray()
	for f in DirAccess.get_files_at(DIR):
		if f.ends_with(".bbmodel"):
			out.append(f)
	return out


func instantiate() -> Node3D:
	var n := Node3D.new()
	n.name = path.get_file().get_basename()
	if mesh:
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		n.add_child(mi)
	return n


## [[Shape3D, Transform3D]] in model space.
func collision() -> Array:
	var out := []
	for b in boxes:
		var bs := BoxShape3D.new()
		bs.size = b[1]
		out.append([bs, b[0]])
	return out


# --------------------------------------------------------------------------- building

func _textures(json: Dictionary) -> Array:
	var out := []
	for t in json.get("textures", []):
		var img: Image = null
		var src: String = t.get("source", "")
		if src.begins_with("data:image/png;base64,"):
			img = Image.new()
			if img.load_png_from_buffer(Marshalls.base64_to_raw(src.substr(22))) != OK:
				img = null
		if img == null:
			for cand in [path.get_base_dir().path_join(str(t.get("relative_path", ""))),
					path.get_base_dir().path_join(str(t.get("name", ""))),
					str(t.get("path", ""))]:
				if cand != "" and FileAccess.file_exists(cand):
					img = Image.load_from_file(cand)
					break
		var size := Vector2(float(t.get("uv_width", json.get("resolution", {}).get("width", 16))),
			float(t.get("uv_height", json.get("resolution", {}).get("height", 16))))
		_lock.lock()
		if _shader == null:
			_shader = Shader.new()
			_shader.code = SHADER_CODE
		_lock.unlock()
		var mat := ShaderMaterial.new()
		mat.shader = _shader
		if img:
			img.convert(Image.FORMAT_RGBA8)
			img.generate_mipmaps()
			mat.set_shader_parameter("albedo_tex", ImageTexture.create_from_image(img))
		else:
			mat.set_shader_parameter("albedo", Color.MAGENTA)
		out.append({"mat": mat, "uv_size": size})
	return out


## Transforms of groups (bones) by element uuid, from the outliner tree.
func _group_xforms(json: Dictionary) -> Dictionary:
	var out := {}
	var groups := {}
	for g in json.get("groups", []):   # newer files keep groups apart from the outliner
		if g is Dictionary and g.has("uuid"):
			groups[g.uuid] = g
	var walk := func(walk_ref: Callable, nodes: Array, parent: Transform3D) -> void:
		for n in nodes:
			if n is String:
				out[n] = parent
			elif n is Dictionary:
				var g: Dictionary = groups.get(n.get("uuid", ""), n)
				var xf := parent * _pivot_xform(g.get("origin", [0, 0, 0]), g.get("rotation", [0, 0, 0]))
				walk_ref.call(walk_ref, n.get("children", []), xf)
	walk.call(walk, json.get("outliner", []), Transform3D.IDENTITY)
	return out


static func _v(a: Variant) -> Vector3:
	if a is Array and a.size() >= 3:
		return Vector3(float(a[0]), float(a[1]), float(a[2]))
	return Vector3.ZERO


## Rotation around a pivot, in Blockbench units -> meters.
static func _pivot_xform(origin: Variant, rotation: Variant) -> Transform3D:
	var o := _v(origin) / 16.0
	var r := _v(rotation)
	if r == Vector3.ZERO:
		return Transform3D.IDENTITY
	var b := Basis.from_euler(Vector3(deg_to_rad(r.x), deg_to_rad(r.y), deg_to_rad(r.z)), EULER_ORDER_ZYX)
	return Transform3D(Basis(), o) * Transform3D(b, Vector3.ZERO) * Transform3D(Basis(), -o)


const _FACES := {
	# face: [normal, 4 corners as (x, y, z) picks: 0 = from, 1 = to] in order top-left, top-right,
	# bottom-right, bottom-left of the texture (Minecraft / Blockbench convention)
	"north": [Vector3.FORWARD, [Vector3(1, 1, 0), Vector3(0, 1, 0), Vector3(0, 0, 0), Vector3(1, 0, 0)]],
	"south": [Vector3.BACK, [Vector3(0, 1, 1), Vector3(1, 1, 1), Vector3(1, 0, 1), Vector3(0, 0, 1)]],
	"east": [Vector3.RIGHT, [Vector3(1, 1, 1), Vector3(1, 1, 0), Vector3(1, 0, 0), Vector3(1, 0, 1)]],
	"west": [Vector3.LEFT, [Vector3(0, 1, 0), Vector3(0, 1, 1), Vector3(0, 0, 1), Vector3(0, 0, 0)]],
	"up": [Vector3.UP, [Vector3(0, 1, 0), Vector3(1, 1, 0), Vector3(1, 1, 1), Vector3(0, 1, 1)]],
	"down": [Vector3.DOWN, [Vector3(0, 0, 1), Vector3(1, 0, 1), Vector3(1, 0, 0), Vector3(0, 0, 0)]],
}


func _build(json: Dictionary) -> void:
	var tex := _textures(json)
	var gx := _group_xforms(json)
	var per_tex := {}   # texture index -> [verts, normals, uvs, uv2s (depth priority)]
	var index := -1
	var first := true
	for e in json.get("elements", []):
		if not e is Dictionary or str(e.get("type", "cube")) != "cube" or e.get("visibility", true) == false:
			continue
		index += 1
		var prio := Vector2(float(index % PRIORITIES), 0.0)
		var inflate := float(e.get("inflate", 0.0))
		var a := (_v(e.get("from")) - Vector3.ONE * inflate) / 16.0
		var b := (_v(e.get("to")) + Vector3.ONE * inflate) / 16.0
		var xf: Transform3D = gx.get(e.get("uuid", ""), Transform3D.IDENTITY) * _pivot_xform(e.get("origin", [0, 0, 0]), e.get("rotation", [0, 0, 0]))
		var size := (b - a).abs()
		boxes.append([xf * Transform3D(Basis(), (a + b) * 0.5), size])
		var box_aabb := xf * AABB(a, b - a)
		bounds = box_aabb if first else bounds.merge(box_aabb)
		first = false
		var faces: Dictionary = e.get("faces", {})
		for fname in _FACES:
			if not faces.has(fname):
				continue
			var f: Dictionary = faces[fname]
			if f.get("texture") == null:
				continue   # face turned off
			var ti := int(f.get("texture", 0))
			var uv_size: Vector2 = tex[ti].uv_size if ti < tex.size() else Vector2(16, 16)
			var uv: Array = f.get("uv", [0, 0, 16, 16])
			var u1 := float(uv[0]) / uv_size.x
			var v1 := float(uv[1]) / uv_size.y
			var u2 := float(uv[2]) / uv_size.x
			var v2 := float(uv[3]) / uv_size.y
			var uvs := [Vector2(u1, v1), Vector2(u2, v1), Vector2(u2, v2), Vector2(u1, v2)]
			var rot := int(f.get("rotation", 0)) / 90
			for k in posmod(rot, 4):
				uvs.push_front(uvs.pop_back())
			var spec: Array = _FACES[fname]
			var pts := []
			for pick: Vector3 in spec[1]:
				pts.append(xf * Vector3(b.x if pick.x > 0 else a.x, b.y if pick.y > 0 else a.y, b.z if pick.z > 0 else a.z))
			var n: Vector3 = (xf.basis * spec[0]).normalized()
			if not per_tex.has(ti):
				per_tex[ti] = [PackedVector3Array(), PackedVector3Array(), PackedVector2Array(), PackedVector2Array()]
			var buf: Array = per_tex[ti]
			# corners 0 1 2 3 are clockwise seen from outside: triangles 0-1-2, 0-2-3
			for k in [0, 1, 2, 0, 2, 3]:
				buf[0].append(pts[k])
				buf[1].append(n)
				buf[2].append(uvs[k])
				buf[3].append(prio)
	if per_tex.is_empty():
		return
	mesh = ArrayMesh.new()
	for ti in per_tex:
		var buf: Array = per_tex[ti]
		var arr := []
		arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = buf[0]
		arr[Mesh.ARRAY_NORMAL] = buf[1]
		arr[Mesh.ARRAY_TEX_UV] = buf[2]
		arr[Mesh.ARRAY_TEX_UV2] = buf[3]
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		if ti < tex.size():
			mesh.surface_set_material(mesh.get_surface_count() - 1, tex[ti].mat)
