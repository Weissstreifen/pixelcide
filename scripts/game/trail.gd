class_name Trail
extends MeshInstance3D
## A thin fading streak behind a projectile: a camera-facing ribbon through its last positions (world
## space). The owner calls add() each tick and release() when it goes away; the trail then fades out by
## itself and frees itself.

var life := 0.15          # how long a point stays (s)
var width := 0.035        # at the head (m); it narrows to 0 at the tail
var color := Color("ff6a1a")
var _pts: Array[Vector3] = []
var _ages: Array[float] = []
var _released := false
var _im := ImmediateMesh.new()


func _init() -> void:
	top_level = true
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mesh = _im
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.no_depth_test = false
	material_override = m


func add(p: Vector3) -> void:
	_pts.append(p)
	_ages.append(0.0)


## The projectile is gone: keep fading where it is, then free.
func release() -> void:
	if _released:
		return
	_released = true
	var keep := global_transform
	var game := Game.instance
	if game and get_parent() != game:
		get_parent().remove_child(self)
		game.add_child(self)
		global_transform = keep


func _process(delta: float) -> void:
	for i in _ages.size():
		_ages[i] += delta
	while not _ages.is_empty() and _ages[0] > life:
		_ages.pop_front()
		_pts.pop_front()
	if _released and _pts.size() < 2:
		queue_free()
		return
	_im.clear_surfaces()
	var cam := get_viewport().get_camera_3d()
	if cam == null or _pts.size() < 2:
		return
	var eye := cam.global_position
	_im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var n := _pts.size()
	for i in n:
		var p := _pts[i]
		var seg := (_pts[mini(i + 1, n - 1)] - _pts[maxi(i - 1, 0)])
		var side := seg.cross(eye - p).normalized() if seg.length() > 0.0001 else Vector3.ZERO
		var k := 1.0 - clampf(_ages[i] / life, 0.0, 1.0)   # 1 at the head, 0 at the tail
		var c := Color(color, color.a * k * 0.8)
		var w := width * k
		_im.surface_set_color(c)
		_im.surface_add_vertex(p - side * w)
		_im.surface_set_color(c)
		_im.surface_add_vertex(p + side * w)
	_im.surface_end()
