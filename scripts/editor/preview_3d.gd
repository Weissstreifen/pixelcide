class_name EditorPreview3D
extends SubViewportContainer
## The 3D view of the level editor: the real level meshes (same builder as the game) in their own world,
## an orbit camera (right drag: turn, middle drag: pan, wheel: zoom), a marker for the current layer
## and the hovered cell. "Cut" hides everything above the current layer, like a 3D printer's slice.

const SHADER := """
shader_type spatial;
render_mode cull_disabled;
uniform sampler2D tex : filter_nearest_mipmap, source_color;
uniform float clip_y = 10000.0;
uniform float uv_scale = 1.0;
varying vec3 wpos;
varying vec3 wnrm;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
void fragment() {
	if (wpos.y > clip_y + 0.002) discard;
	vec3 n = abs(wnrm);
	vec2 uv = n.y >= n.x && n.y >= n.z ? wpos.xz : (n.x >= n.z ? vec2(wpos.z, -wpos.y) : vec2(wpos.x, -wpos.y));
	vec3 c = texture(tex, uv * uv_scale).rgb;
	if (!FRONT_FACING) c = vec3(0.12, 0.1, 0.16);   // the inside of a cut block
	ALBEDO = c;
	ROUGHNESS = 1.0;
	SPECULAR = 0.0;
}
"""

var editor: LevelEditor
var viewport: SubViewport
var builder: LevelBuilder
var camera: Camera3D
var cut := false
var _materials := {}
var _shader: Shader
var _layer_plane: MeshInstance3D
var _hover_box: MeshInstance3D
var _yaw := deg_to_rad(35.0)
var _pitch := deg_to_rad(-50.0)
var _dist := 60.0
var _target := Vector3.ZERO
var _drag := 0   # 0 none, 1 orbit, 2 pan


func _ready() -> void:
	stretch = true
	viewport = SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_DISABLED
	add_child(viewport)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("29366f")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8a8fb8")
	env.ambient_light_energy = 0.8
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, 35, 0)
	sun.light_color = Color("fff1e8")
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 200.0
	viewport.add_child(sun)
	camera = Camera3D.new()
	camera.far = 1000.0
	viewport.add_child(camera)
	_shader = Shader.new()
	_shader.code = SHADER
	builder = LevelBuilder.new()
	builder.name = "Level"
	builder.material_for = _material
	viewport.add_child(builder)
	_layer_plane = MeshInstance3D.new()
	var pm := StandardMaterial3D.new()
	pm.albedo_color = Color(1.0, 0.93, 0.15, 0.18)
	pm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	pm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	pm.no_depth_test = false
	_layer_plane.material_override = pm
	_layer_plane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport.add_child(_layer_plane)
	_hover_box = MeshInstance3D.new()
	var hm := StandardMaterial3D.new()
	hm.albedo_color = Color(1, 1, 1, 0.35)
	hm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_hover_box.material_override = hm
	_hover_box.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	viewport.add_child(_hover_box)
	_update_camera()


func _material(surface: String) -> Material:
	if _materials.has(surface):
		return _materials[surface]
	var sprite := "surface_" + surface
	if not Tiles.exists(sprite):
		sprite = "surface_stone"
	var m := ShaderMaterial.new()
	m.shader = _shader
	m.set_shader_parameter("tex", Tiles.texture(sprite))
	m.set_shader_parameter("uv_scale", 8.0 / maxf(8.0, Tiles.raw(sprite).get_width()))
	_materials[surface] = m
	return m


func rebuild_all(d: LevelData) -> void:
	builder.build(d)
	builder.preview_objects()
	set_layer(editor.layer)


func rebuild_cells(cells: Array) -> void:
	builder.rebuild_cells(cells)


func rebuild_objects() -> void:
	builder.build_objects()
	builder.preview_objects()
	_apply_object_cut()


func frame_level(d: LevelData) -> void:
	_pan_offset = Vector3.ZERO
	var b := d.used_bounds()
	if b.is_empty():
		_target = d.cell_center(d.sx / 2, 0, d.sz / 2)
		_dist = 30.0
	else:
		var lo := d.cell_min(b[0].x, b[0].y, b[0].z)
		var hi := d.cell_min(b[1].x + 1, b[1].y + 1, b[1].z + 1)
		_target = (lo + hi) * 0.5
		_dist = clampf((hi - lo).length() * 0.9, 10.0, 400.0)
	_update_camera()


## Moves the layer marker (and the cut) to layer y.
func set_layer(y: int) -> void:
	var d: LevelData = editor.data
	if d == null:
		return
	var w := d.sx * d.cell_w
	var dd := d.sz * d.cell_w
	var pl := PlaneMesh.new()
	pl.size = Vector2(w, dd)
	_layer_plane.mesh = pl
	_layer_plane.position = d.origin + Vector3(w * 0.5, (y + 1) * d.cell_h + 0.01, dd * 0.5)
	var clip := d.origin.y + (y + 1) * d.cell_h if cut else 10000.0
	for m in _materials.values():
		m.set_shader_parameter("clip_y", clip)
	_apply_object_cut()


func _apply_object_cut() -> void:
	var d: LevelData = editor.data
	if d == null or builder._objects_root == null:
		return
	var clip := d.origin.y + (editor.layer + 1) * d.cell_h if cut else 10000.0
	for n in builder._objects_root.get_children():
		if n is Node3D:
			n.visible = n.global_position.y <= clip + 0.01


func set_hover(cell: Vector3i, size := Vector3i.ONE) -> void:
	var d: LevelData = editor.data
	if d == null or cell.x < -9000:
		_hover_box.visible = false
		return
	_hover_box.visible = true
	var bm := BoxMesh.new()
	bm.size = Vector3(size.x * d.cell_w, size.y * d.cell_h, size.z * d.cell_w) + Vector3.ONE * 0.02
	_hover_box.mesh = bm
	_hover_box.position = d.cell_min(cell.x, cell.y, cell.z) + bm.size * 0.5 - Vector3.ONE * 0.01


## Looks at the middle of what the 2D view shows, at the current layer, from a distance that fits
## the 2D view's zoom (turning, zooming and panning in the 3D view stay on top of that: the 2D view calls
## this on every redraw).
func follow(center: Vector3, view_width_m: float) -> void:
	_target = center + _pan_offset
	_dist = clampf(view_width_m * 0.75 * _zoom_mult, 3.0, 600.0)
	_update_camera()


var _zoom_mult := 1.0
var _pan_offset := Vector3.ZERO   # middle mouse panning in the 3D view, kept across follow()


func _update_camera() -> void:
	var dir := Basis.from_euler(Vector3(_pitch, _yaw, 0)) * Vector3.BACK
	camera.position = _target + dir * _dist
	camera.look_at(_target)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP and event.pressed:
			_dist = maxf(2.0, _dist * 0.88)
			_zoom_mult *= 0.88
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN and event.pressed:
			_dist = minf(800.0, _dist / 0.88)
			_zoom_mult /= 0.88
		elif event.button_index == MOUSE_BUTTON_RIGHT or event.button_index == MOUSE_BUTTON_LEFT:
			_drag = 1 if event.pressed else 0
		elif event.button_index == MOUSE_BUTTON_MIDDLE:
			_drag = 2 if event.pressed else 0
		_update_camera()
		accept_event()
	elif event is InputEventMouseMotion and _drag != 0:
		if _drag == 1:
			_yaw -= event.relative.x * 0.008
			_pitch = clampf(_pitch - event.relative.y * 0.008, deg_to_rad(-89), deg_to_rad(89))
		else:
			var b := camera.global_transform.basis
			var move: Vector3 = (-b.x * event.relative.x + b.y * event.relative.y) * _dist * 0.0015
			_target += move
			_pan_offset += move
		_update_camera()
		accept_event()
