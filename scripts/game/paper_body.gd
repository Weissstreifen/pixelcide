class_name PaperBody
extends Node3D
## The paper-thin character: 2 stacked 8x8 tiles on a single plane that faces the
## look direction. Front and back show different tiles; edge-on it is invisible.
## The bottom `char.flap_pixels` rows of the leg tile are a separate flap that rotates
## forward around a hinge when ducking (and swings while running).
##
## Hit detection (ray_hit) uses the exact same planes + pixel alpha as the renderer, and so does the
## shadow: the planes cast shadows through the same pixel test (edge-on to the sun = no shadow).
## The sprites are assets/sprites/char_front.png and char_back.png (8x16), reloaded when they change.

const W_PX := 8
const H_PX := 16
const EYE_PX := 13.5   # eye height in pixels measured from the feet (rows 2-3 of 16)

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;
uniform sampler2D front_tex : filter_nearest;
uniform sampler2D back_tex : filter_nearest;
uniform float row_start = 0.0;
uniform float row_count = 16.0;
uniform float flash = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
varying float side;
void vertex() {
	// Plane normal is local -Z (the character's forward). Positive side = viewer in front.
	vec3 n = (MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz;
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// orthographic views (the sun's shadow pass) look along -Z, perspective views at the vertex
	bool ortho = PROJECTION_MATRIX[3][3] != 0.0;
	side = ortho ? n.z : dot(n, -p);
}
void fragment() {
	bool front = side > 0.0;
	float u = front ? UV.x : 1.0 - UV.x;
	ivec2 px = ivec2(clamp(int(floor(u * 8.0)), 0, 7), clamp(int(floor(row_start + UV.y * row_count)), 0, 15));
	vec4 c = front ? texelFetch(front_tex, px, 0) : texelFetch(back_tex, px, 0);
	if (c.a < 0.5) discard;
	ALBEDO = mix(c.rgb * tint.rgb, vec3(1.0, 0.95, 0.9), flash);
}
"""

static var _shader: Shader

var front_sprite := "char_front"
var back_sprite := "char_back"
var swaps := {}
var front_img: Image
var back_img: Image
var front_tex: Texture2D
var back_tex: Texture2D
var _revision := -1

var upper: MeshInstance3D        # rows 0 .. 16-N
var flap_pivot: Node3D
var flap: MeshInstance3D         # rows 16-N .. 16
var _upper_mat: ShaderMaterial
var _flap_mat: ShaderMaterial

var px := 0.11
var flap_n := 4
var duck_t := 0.0        # 0 standing .. 1 ducked (animated)
var vis_offset := 0.0    # visual y compensation for air tucks (decays to 0)
var swing_phase := 0.0
var swing_amount := 0.0  # 0..1 how much the run swing applies
var flash := 0.0
var render_layers := 1:
	set(v):
		render_layers = v
		if upper:
			upper.layers = v
			flap.layers = v


func setup(p_front: String, p_back: String, p_swaps: Dictionary) -> void:
	front_sprite = p_front
	back_sprite = p_back
	swaps = p_swaps
	_refresh_images()
	front_tex = Tiles.texture(front_sprite, swaps)
	back_tex = Tiles.texture(back_sprite, swaps)
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	_upper_mat = _make_mat()
	_flap_mat = _make_mat()
	upper = MeshInstance3D.new()
	upper.material_override = _upper_mat
	add_child(upper)
	flap_pivot = Node3D.new()
	add_child(flap_pivot)
	flap = MeshInstance3D.new()
	flap.material_override = _flap_mat
	flap_pivot.add_child(flap)
	render_layers = render_layers
	rebuild()


func _refresh_images() -> void:
	_revision = Tiles.revision
	front_img = Tiles.image(front_sprite, swaps)
	back_img = Tiles.image(back_sprite, swaps)
	for img in [front_img, back_img]:
		if img.get_width() != W_PX or img.get_height() != H_PX:
			push_warning("character sprites must be %dx%d (two 8x8 tiles), got %dx%d" % [W_PX, H_PX, img.get_width(), img.get_height()])


func _make_mat() -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("front_tex", front_tex)
	m.set_shader_parameter("back_tex", back_tex)
	return m


## Rebuild meshes from current tuning (pixel size / flap rows).
func rebuild() -> void:
	px = Tuning.f("char.pixel_size")
	var cast := GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED if Tuning.b("char.shadows") else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	upper.cast_shadow = cast
	flap.cast_shadow = cast
	flap_n = clampi(Tuning.i("char.flap_pixels"), 1, 8)
	var upper_rows := H_PX - flap_n
	upper.mesh = _quad(W_PX * px, 0.0, upper_rows * px)
	flap.mesh = _quad(W_PX * px, -flap_n * px, 0.0)
	_upper_mat.set_shader_parameter("row_start", 0.0)
	_upper_mat.set_shader_parameter("row_count", float(upper_rows))
	_flap_mat.set_shader_parameter("row_start", float(upper_rows))
	_flap_mat.set_shader_parameter("row_count", float(flap_n))
	apply_pose()


func standing_height() -> float:
	return H_PX * px


func ducked_height() -> float:
	return (H_PX - flap_n) * px


func flap_height() -> float:
	return flap_n * px


func eye_height(ducked: bool) -> float:
	return (EYE_PX - (flap_n if ducked else 0)) * px


static func _quad(w: float, y0: float, y1: float) -> ArrayMesh:
	# UV.x = 0 at +X (viewer-in-front's left), 1 at -X. UV.y = 0 at top.
	var verts := PackedVector3Array([
		Vector3(w * 0.5, y1, 0), Vector3(-w * 0.5, y1, 0), Vector3(-w * 0.5, y0, 0),
		Vector3(w * 0.5, y1, 0), Vector3(-w * 0.5, y0, 0), Vector3(w * 0.5, y0, 0),
	])
	var uvs := PackedVector2Array([
		Vector2(0, 0), Vector2(1, 0), Vector2(1, 1),
		Vector2(0, 0), Vector2(1, 1), Vector2(0, 1),
	])
	var normals := PackedVector3Array()
	for k in 6:
		normals.append(Vector3(0, 0, -1))
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	arr[Mesh.ARRAY_NORMAL] = normals
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m


## Called every frame by the owner.
## ducked: target duck state. speed01: horizontal speed relative to max (for swing).
func animate(delta: float, ducked: bool, on_floor: bool, hspeed: float) -> void:
	if _revision != Tiles.revision:
		_refresh_images()
	var k := 1.0 - exp(-Tuning.f("duck.anim_speed") * delta)
	duck_t = lerpf(duck_t, 1.0 if ducked else 0.0, k)
	vis_offset = lerpf(vis_offset, 0.0, k)
	var freq := Tuning.f("char.run_swing_freq")
	swing_phase = fmod(swing_phase + hspeed * delta * freq * TAU, TAU * 1000.0)
	var target_swing := clampf(hspeed / maxf(0.1, Tuning.f("move.speed")), 0.0, 1.0) if on_floor else 0.0
	swing_amount = lerpf(swing_amount, target_swing, 1.0 - exp(-10.0 * delta))
	flash = maxf(0.0, flash - delta * 6.0)
	apply_pose()


## When the collision body jumps up by `dy` (air tuck), keep the visual in place.
func compensate(dy: float) -> void:
	vis_offset -= dy


func apply_pose() -> void:
	if upper == null:
		return
	var hinge := flap_height() * (1.0 - duck_t) + vis_offset + 0.01
	upper.position = Vector3(0, hinge, 0)
	flap_pivot.position = Vector3(0, hinge, 0)
	var swing := sin(swing_phase) * deg_to_rad(Tuning.f("char.run_swing")) * swing_amount
	var ang := lerpf(swing, deg_to_rad(Tuning.f("char.flap_angle")), duck_t)
	flap_pivot.rotation = Vector3(ang, 0, 0)
	_upper_mat.set_shader_parameter("flash", flash)
	_flap_mat.set_shader_parameter("flash", flash)


func hit_flash() -> void:
	flash = 1.0


## Pixel-perfect ray test against both planes.
## Returns {} on miss or {dist, pos, row, col, front, head}.
func ray_hit(from: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var best := {}
	var best_d := max_dist
	var upper_rows := H_PX - flap_n
	var parts := [
		[upper, 0, upper_rows, 0.0, upper_rows * px],
		[flap, upper_rows, flap_n, -flap_n * px, 0.0],
	]
	var w := W_PX * px
	for part in parts:
		var mi: MeshInstance3D = part[0]
		var xf := mi.global_transform
		var inv := xf.affine_inverse()
		var lo := inv * from
		var ld := inv.basis * dir
		if absf(ld.z) < 1e-6:
			continue   # perfectly edge-on: paper has no side
		var t := -lo.z / ld.z
		if t < 0.0 or t > best_d:
			continue
		var p := lo + ld * t
		var y0: float = part[3]
		var y1: float = part[4]
		var u := (w * 0.5 - p.x) / w
		var v := (y1 - p.y) / (y1 - y0)
		if u < 0.0 or u >= 1.0 or v < 0.0 or v >= 1.0:
			continue
		var front := lo.z < 0.0
		var col := int(floor((u if front else 1.0 - u) * W_PX))
		var row := int(floor(part[1] + v * part[2]))
		col = clampi(col, 0, W_PX - 1)
		row = clampi(row, 0, H_PX - 1)
		var img := front_img if front else back_img
		if col >= img.get_width() or row >= img.get_height() or img.get_pixel(col, row).a < 0.5:
			continue
		best_d = t
		best = {
			"dist": t, "pos": xf * p, "row": row, "col": col, "front": front,
			"head": row < Tuning.i("char.headshot_rows"),
		}
	# the head also has a small 3D box (char.head_hitbox_depth): a hit on it is a headshot even where
	# the sprite has no pixel - also when the paper is edge-on
	var hb := _head_box_hit(from, dir, best_d)
	if not hb.is_empty():
		best = hb
	return best


## Ray against the head box (in the upper part's space). {} on a miss or if it is behind `max_dist`.
func _head_box_hit(from: Vector3, dir: Vector3, max_dist: float) -> Dictionary:
	var depth := Tuning.f("char.head_hitbox_depth")
	var rows := Tuning.i("char.headshot_rows")
	if depth <= 0.0 or rows <= 0 or upper == null:
		return {}
	var upper_rows := H_PX - flap_n
	var half := Vector3(Tuning.f("char.head_hitbox_width_px") * px * 0.5, rows * px * 0.5, depth * 0.5)
	var center := Vector3(0, (upper_rows - rows * 0.5) * px, 0)
	var xf := upper.global_transform
	var inv := xf.affine_inverse()
	var lo := inv * from - center
	var ld := inv.basis * dir
	var t0 := 0.0
	var t1 := max_dist
	for a in 3:
		if absf(ld[a]) < 1e-8:
			if absf(lo[a]) > half[a]:
				return {}
			continue
		var ta := (-half[a] - lo[a]) / ld[a]
		var tb := (half[a] - lo[a]) / ld[a]
		t0 = maxf(t0, minf(ta, tb))
		t1 = minf(t1, maxf(ta, tb))
		if t0 > t1:
			return {}
	if t0 >= max_dist:
		return {}
	return {"dist": t0, "pos": from + dir * t0, "row": 0, "col": W_PX / 2, "front": lo.z < 0.0, "head": true}
