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

const PAD_PX := 0.6     # the quads reach this far past the sprite: room for the ink style's paper margin

const SHADER_CODE := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_opaque;
uniform sampler2D front_tex : filter_nearest;
uniform sampler2D back_tex : filter_nearest;
uniform float flash = 0.0;
uniform vec4 tint : source_color = vec4(1.0);
global uniform float ink_style;   // F8: 0 pixel paper, 1 ink drawing (see InkStyle)
varying float side;
void vertex() {
	// Plane normal is local -Z (the character's forward). Positive side = viewer in front.
	vec3 n = (MODELVIEW_MATRIX * vec4(0.0, 0.0, -1.0, 0.0)).xyz;
	vec3 p = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	// orthographic views (the sun's shadow pass) look along -Z, perspective views at the vertex
	bool ortho = PROJECTION_MATRIX[3][3] != 0.0;
	side = ortho ? n.z : dot(n, -p);
}
vec4 texel(bool front, ivec2 q) {
	if (q.x < 0 || q.x > 7 || q.y < 0 || q.y > 15) return vec4(0.0);
	return front ? texelFetch(front_tex, q, 0) : texelFetch(back_tex, q, 0);
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
void fragment() {
	bool front = side > 0.0;
	// UV is in sprite pixels (x 0..8, y = row 0..16), plus PAD_PX of margin on the outer edges
	vec2 p = vec2(front ? UV.x : 8.0 - UV.x, UV.y);
	vec3 col;
	if (ink_style < 0.5) {
		if (p.x < 0.0 || p.x >= 8.0 || p.y < 0.0 || p.y >= 16.0) discard;
		vec4 c = texel(front, ivec2(floor(p)));
		if (c.a < 0.5) discard;
		col = c.rgb * tint.rgb;
	} else {
		// a drawing cut out of paper: smooth (rounded) silhouette, a white paper margin around it,
		// ink lines on the outline and between color areas; the lines boil like hand-drawn frames
		float boil = floor(TIME * 7.0);
		float wob = (vnoise(p * 2.3 + boil * 7.13) - 0.5) * 0.16;
		vec2 g = p - 0.5;
		ivec2 i = ivec2(floor(g));
		vec2 f = fract(g);
		f = f * f * (3.0 - 2.0 * f);
		vec4 c00 = texel(front, i), c10 = texel(front, i + ivec2(1, 0));
		vec4 c01 = texel(front, i + ivec2(0, 1)), c11 = texel(front, i + ivec2(1, 1));
		float a00 = step(0.5, c00.a), a10 = step(0.5, c10.a), a01 = step(0.5, c01.a), a11 = step(0.5, c11.a);
		float a = mix(mix(a00, a10, f.x), mix(a01, a11, f.x), f.y) + wob;
		if (a < 0.16) discard;
		vec3 paper = vec3(0.97, 0.94, 0.86) * (0.95 + 0.05 * vnoise(p * 9.0));
		vec3 ink = vec3(0.10, 0.08, 0.08);
		if (a < 0.38) {
			col = paper;
		} else if (a < 0.58) {
			col = ink;
		} else {
			// the color of the nearest opaque pixel
			float w00 = (1.0 - f.x) * (1.0 - f.y) * a00, w10 = f.x * (1.0 - f.y) * a10;
			float w01 = (1.0 - f.x) * f.y * a01, w11 = f.x * f.y * a11;
			vec4 c = c00; float w = w00;
			if (w10 > w) { c = c10; w = w10; }
			if (w01 > w) { c = c01; w = w01; }
			if (w11 > w) { c = c11; w = w11; }
			col = c.rgb * tint.rgb;
			// ink between differently colored areas
			ivec2 q = ivec2(floor(p));
			vec2 fp = fract(p);
			float lw = 0.07 + wob * 0.4;
			ivec2 nx = q + ivec2(fp.x < 0.5 ? -1 : 1, 0);
			ivec2 ny = q + ivec2(0, fp.y < 0.5 ? -1 : 1);
			vec4 cq = texel(front, q), cx = texel(front, nx), cy = texel(front, ny);
			bool lx = cq.a > 0.5 && cx.a > 0.5 && distance(cq.rgb, cx.rgb) > 0.3 && min(fp.x, 1.0 - fp.x) < lw;
			bool ly = cq.a > 0.5 && cy.a > 0.5 && distance(cq.rgb, cy.rgb) > 0.3 && min(fp.y, 1.0 - fp.y) < lw;
			if (lx || ly) col = ink;
			else col *= 0.93 + 0.07 * vnoise(p * 11.0);   // a bit of paper grain in the color
		}
	}
	ALBEDO = mix(col, vec3(1.0, 0.95, 0.9), flash);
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
var held: MeshInstance3D          # the weapon in the hand: a small paper sprite in the body's plane
var _held_weapon := ""
var render_layers := 1:
	set(v):
		render_layers = v
		if upper:
			upper.layers = v
			flap.layers = v
		if held:
			held.layers = v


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
	held = MeshInstance3D.new()
	held.mesh = QuadMesh.new()
	upper.add_child(held)   # moves with the upper body (ducking)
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
	# the upper part gets the margin at the top, the flap at the bottom (none at the hinge between them)
	upper.mesh = _quad(px, 0.0, upper_rows * px + PAD_PX * px, upper_rows, -PAD_PX)
	flap.mesh = _quad(px, -flap_n * px - PAD_PX * px, 0.0, H_PX + PAD_PX, upper_rows)
	held.cast_shadow = cast
	_place_held()
	apply_pose()


## Shows `weapon` in the hand (its pickup sprite, at char.held_weapon_scale of the body's pixel size),
## in front of the body plane, so it is seen from the front and the back and vanishes edge-on like the body.
func set_held_weapon(weapon: String) -> void:
	if weapon == _held_weapon or held == null:
		return
	_held_weapon = weapon
	var sprite := "pickup_" + weapon
	if weapon == "" or not Tiles.exists(sprite):
		held.visible = false
		return
	held.visible = true
	var m := Tiles.sprite_material(Tiles.texture(sprite), false, true)
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	held.material_override = m
	_place_held()


func _place_held() -> void:
	if held == null:
		return
	var tex: Texture2D = null
	if held.material_override:
		tex = (held.material_override as StandardMaterial3D).albedo_texture
	var w := float(tex.get_width()) if tex else 16.0
	var h := float(tex.get_height()) if tex else 8.0
	var s := px * Tuning.f("char.held_weapon_scale")
	(held.mesh as QuadMesh).size = Vector2(w * s, h * s)
	# the hand: at the side of the body (the character's right = +X), about at row 9 of 16, a bit in front
	var upper_rows := H_PX - flap_n
	held.position = Vector3(W_PX * px * 0.25, (upper_rows - 9.0) * px, -0.03)


func standing_height() -> float:
	return H_PX * px


func ducked_height() -> float:
	return (H_PX - flap_n) * px


func flap_height() -> float:
	return flap_n * px


func eye_height(ducked: bool) -> float:
	return (EYE_PX - (flap_n if ducked else 0)) * px


## A quad from y0 to y1 (meters), PAD_PX wider than the sprite on both sides. UV is in sprite pixels:
## UV.x = -PAD at +X (viewer-in-front's left) .. 8+PAD at -X; UV.y = row_bottom at y0 .. row_top at y1.
static func _quad(p: float, y0: float, y1: float, row_bottom: float, row_top: float) -> ArrayMesh:
	var hw := (W_PX * 0.5 + PAD_PX) * p
	var verts := PackedVector3Array([
		Vector3(hw, y1, 0), Vector3(-hw, y1, 0), Vector3(-hw, y0, 0),
		Vector3(hw, y1, 0), Vector3(-hw, y0, 0), Vector3(hw, y0, 0),
	])
	var u0 := -PAD_PX
	var u1 := W_PX + PAD_PX
	var uvs := PackedVector2Array([
		Vector2(u0, row_top), Vector2(u1, row_top), Vector2(u1, row_bottom),
		Vector2(u0, row_top), Vector2(u1, row_bottom), Vector2(u0, row_bottom),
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
	return best
