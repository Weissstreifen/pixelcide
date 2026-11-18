class_name Effects
extends Node3D
## Cheap world effects: tracers, impact decals, explosion sprites, hit sparks.

var _tracers: Array = []   # [MeshInstance3D, life]
var _tracer_mat: StandardMaterial3D
var _decal_mat: StandardMaterial3D
var _spark_mat: StandardMaterial3D
var _boom_mats: Array[StandardMaterial3D] = []
var _decals: Array[Node3D] = []


func _ready() -> void:
	_tracer_mat = StandardMaterial3D.new()
	_tracer_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_tracer_mat.vertex_color_use_as_albedo = true
	_decal_mat = Tiles.sprite_material(Tiles.texture("hole", Tiles.MISC.hole), false)
	_spark_mat = Tiles.sprite_material(Tiles.texture("spark", Tiles.MISC.spark), true)
	for id in ["boom1", "boom2", "boom3"]:
		_boom_mats.append(Tiles.sprite_material(Tiles.texture(id, Tiles.MISC[id])))


const TRACER_COLORS := {
	"pistol": Color("ffec27"), "mg": Color("ffa300"), "shotgun": Color("fff1e8"), "sniper": Color("29adff"),
}


func tracer(from: Vector3, to: Vector3, weapon_id: String) -> void:
	var life := Tuning.f("game.tracer_life")
	if life <= 0.0:
		return
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES, _tracer_mat)
	var c: Color = TRACER_COLORS.get(weapon_id, Color.WHITE)
	im.surface_set_color(c)
	im.surface_add_vertex(from)
	im.surface_add_vertex(to)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	_tracers.append([mi, life])


func decal(pos: Vector3, normal: Vector3) -> void:
	var life := Tuning.f("game.decal_life")
	if life <= 0.0:
		return
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.18, 0.18)
	mi.mesh = q
	mi.material_override = _decal_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	var n := normal.normalized()
	mi.global_position = pos + n * 0.01
	var up := Vector3.UP if absf(n.y) < 0.95 else Vector3.FORWARD
	mi.look_at(mi.global_position - n, up)   # quad faces +Z, look_at points -Z at target
	_decals.append(mi)
	var tw := mi.create_tween()
	tw.tween_interval(life)
	tw.tween_callback(func() -> void:
		_decals.erase(mi)
		mi.queue_free())
	while _decals.size() > 300:
		var old: Node3D = _decals.pop_front()
		if is_instance_valid(old):
			old.queue_free()
	spark(pos, 0.25)


func spark(pos: Vector3, size := 0.35) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	mi.mesh = q
	mi.material_override = _spark_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = pos
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * 0.1, 0.12)
	tw.tween_callback(mi.queue_free)


func explosion(pos: Vector3, radius: float) -> void:
	var mi := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	mi.mesh = q
	mi.material_override = _boom_mats[0]
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	mi.global_position = pos
	mi.scale = Vector3.ONE * radius * 0.4
	var light := OmniLight3D.new()
	light.light_color = Color("ffa300")
	light.light_energy = 4.0
	light.omni_range = radius * 2.0
	mi.add_child(light)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * radius * 1.2, 0.08)
	tw.tween_callback(func() -> void: mi.material_override = _boom_mats[1])
	tw.tween_property(mi, "scale", Vector3.ONE * radius * 1.6, 0.12)
	tw.parallel().tween_property(light, "light_energy", 1.0, 0.12)
	tw.tween_callback(func() -> void: mi.material_override = _boom_mats[2])
	tw.tween_property(mi, "scale", Vector3.ONE * radius * 1.8, 0.15)
	tw.parallel().tween_property(light, "light_energy", 0.0, 0.15)
	tw.tween_callback(mi.queue_free)


func _process(delta: float) -> void:
	for k in range(_tracers.size() - 1, -1, -1):
		_tracers[k][1] -= delta
		if _tracers[k][1] <= 0.0:
			_tracers[k][0].queue_free()
			_tracers.remove_at(k)
