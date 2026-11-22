class_name PlayerController
extends Node
## Local player: reads input, owns the camera (first / third person) and camera feel.

const BODY_LAYER := 2   # render layer for the local player's own paper body

var fighter: Fighter
var camera: Camera3D
var input_enabled := true

var _wheel := 0
var _cam_h := 1.5
var _bob_phase := 0.0
var _roll := 0.0
var _dip := 0.0
var _dip_vel := 0.0
var _trauma := 0.0
var _fov := 95.0
var _zoom_t := 0.0
var _rng := RandomNumberGenerator.new()
var _was_captured := false
var _fire_block := 0.0   # ignore fire right after the click that captured the mouse
var _legs: MeshInstance3D  # first person: your legs when ducking / sliding (the paper itself is edge-on to you)
var _legs_mat: StandardMaterial3D
var _turn_left := 0.0      # Q / E quick turn: radians still to turn (+ = left)
var _turn_cd := 0.0


func attach(f: Fighter) -> void:
	fighter = f
	f.controller = self
	f.paper.render_layers = BODY_LAYER
	camera = Camera3D.new()
	camera.top_level = true
	camera.near = 0.03
	camera.far = 500.0
	camera.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(camera)
	camera.current = true
	_cam_h = f.paper.eye_height(false)
	_legs = MeshInstance3D.new()
	_legs.top_level = true
	_legs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_legs.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	_legs_mat = StandardMaterial3D.new()
	_legs_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_legs_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	_legs_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	_legs_mat.alpha_scissor_threshold = 0.5
	_legs_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_legs_mat.albedo_texture = Tiles.texture(f.paper.front_sprite, f.paper.swaps)
	_legs.material_override = _legs_mat
	_legs.visible = false
	add_child(_legs)
	f.landed.connect(_on_landed)
	f.damaged.connect(func(amount: float, _a: Fighter) -> void:
		add_shake(clampf(amount / 60.0, 0.1, 0.6))
		Sfx.play("hurt", 0.1))


func mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if not mouse_captured() or fighter == null:
		return
	if event is InputEventMouseMotion and fighter.alive:
		var sens := Tuning.f("camera.sensitivity")
		if fighter.zoomed:
			sens *= Tuning.f("crossbow.zoom_sens_mult")
		var d: Vector2 = event.relative * sens
		if Tuning.b("camera.invert_y"):
			d.y = -d.y
		fighter.yaw -= deg_to_rad(d.x)
		fighter.pitch = clampf(fighter.pitch - deg_to_rad(d.y), deg_to_rad(-89), deg_to_rad(89))
	elif (event.is_action_pressed("turn_left") or event.is_action_pressed("turn_right")) and not event.is_echo() \
			and fighter.alive and _turn_cd <= 0.0:
		var a := deg_to_rad(Tuning.f("move.quick_turn_angle"))
		_turn_left += a if event.is_action_pressed("turn_left") else -a
		_turn_cd = Tuning.f("move.quick_turn_cooldown")
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_wheel -= 1
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_wheel += 1


## Called by the fighter at the start of every physics tick.
func update_input(f: Fighter, _delta: float) -> void:
	var c := f.cmd
	c.look_abs = false
	if not input_enabled or not mouse_captured():
		_was_captured = false
		c.move = Vector2.ZERO
		c.jump = false
		c.crouch = false
		c.fire = false
		c.alt = false
		c.grenade = false
		return
	c.move = Vector2(
		Input.get_action_strength("move_right") - Input.get_action_strength("move_left"),
		Input.get_action_strength("move_forward") - Input.get_action_strength("move_back"))
	c.jump = Input.is_action_pressed("jump")
	c.jump_pressed = c.jump_pressed or Input.is_action_just_pressed("jump")
	c.crouch = Input.is_action_pressed("crouch")
	var captured_now := not _was_captured
	_was_captured = true
	if captured_now:
		_fire_block = 0.2
	_fire_block -= _delta
	if _fire_block > 0.0:
		c.fire = false
	else:
		c.fire = Input.is_action_pressed("fire")
		c.fire_pressed = c.fire_pressed or Input.is_action_just_pressed("fire")
	c.alt = Input.is_action_pressed("alt_fire")
	c.alt_pressed = c.alt_pressed or Input.is_action_just_pressed("alt_fire")
	c.grenade = Input.is_action_pressed("grenade")
	c.reload_pressed = c.reload_pressed or Input.is_action_just_pressed("reload")
	for k in Weapons.IDS.size():
		if Input.is_action_just_pressed("weapon_%d" % (k + 1)):
			c.select_slot = k
	if _wheel != 0:
		c.cycle = signi(_wheel)
		_wheel = 0


func speed_mult() -> float:
	return 1.0


func on_tuck(dy: float) -> void:
	_cam_h -= dy


func _on_landed(impact: float) -> void:
	if impact > 4.0:
		_dip_vel -= clampf(impact / 20.0, 0.0, 1.0) * Tuning.f("camera.land_dip") * 12.0


func add_shake(amount: float) -> void:
	_trauma = clampf(_trauma + amount * Tuning.f("camera.shake_mult"), 0.0, 1.0)


func _process(delta: float) -> void:
	if fighter == null:
		return
	var f := fighter
	_quick_turn(f, delta)
	var origin := f.get_global_transform_interpolated().origin
	var target_h := f.paper.eye_height(f.ducked)
	_cam_h = lerpf(_cam_h, target_h, 1.0 - exp(-Tuning.f("duck.camera_lerp") * delta))

	var hs := f.hspeed()
	var max_speed := maxf(0.1, Tuning.f("move.speed"))
	# head bob
	var bob := Vector3.ZERO
	if f.is_on_floor() and hs > 0.5 and not f.sliding:
		_bob_phase += hs * delta * Tuning.f("camera.bob_freq")
		var amt := Tuning.f("camera.bob_amount") * clampf(hs / max_speed, 0.0, 1.5)
		bob = Vector3(cos(_bob_phase) * amt * 0.5, absf(sin(_bob_phase)) * amt, 0)
	# strafe roll
	var right := Basis.from_euler(Vector3(0, f.yaw, 0)).x
	var side_v := f.velocity.dot(right) / max_speed
	_roll = lerpf(_roll, -side_v * deg_to_rad(Tuning.f("camera.strafe_roll")), 1.0 - exp(-10.0 * delta))
	# landing dip (spring)
	_dip_vel += (-_dip * 120.0 - _dip_vel * 14.0) * delta
	_dip += _dip_vel * delta
	# shake
	_trauma = maxf(0.0, _trauma - delta * 1.5)
	var sh := _trauma * _trauma
	var shake_rot := Vector3(_rng.randf_range(-1, 1), _rng.randf_range(-1, 1), _rng.randf_range(-1, 1)) * sh * 0.05

	var basis := Basis.from_euler(Vector3(f.pitch, f.yaw, _roll)) * Basis.from_euler(shake_rot)
	var eye := origin + Vector3(0, _cam_h + _dip, 0) + Basis.from_euler(Vector3(0, f.yaw, 0)) * bob

	var third := Tuning.b("camera.third_person")
	if third:
		var dist := Tuning.f("camera.third_person_dist")
		var want := eye + basis * Vector3(0.5, 0.4, dist)
		var q := PhysicsRayQueryParameters3D.create(eye, want, Fighter.LAYER_WORLD)
		var hit := f.get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			want = hit.position + (eye - want).normalized() * 0.2
		eye = want
	camera.global_transform = Transform3D(basis, eye)
	camera.cull_mask = 0xFFFFF if third else (0xFFFFF & ~BODY_LAYER)
	_update_legs(f, third)

	# fov + zoom
	var speed_bonus := clampf((hs - max_speed) / max_speed, 0.0, 1.0) * Tuning.f("camera.speed_fov")
	var base_fov := Tuning.f("camera.fov") + speed_bonus
	_zoom_t = lerpf(_zoom_t, 1.0 if f.zoomed else 0.0, 1.0 - exp(-Tuning.f("crossbow.zoom_speed") * delta))
	camera.fov = lerpf(base_fov, Weapons.zoom_fov(f.weapon), _zoom_t)


## First person, ducking or sliding: a stand-in body (torso leaning back + the leg tile forward to the
## feet). Your own paper is edge-on to your eyes, so the real legs can't show without a gap.
## Q / E: a fast 90 degree turn (move.quick_turn_*), spread over a few frames so it reads as a turn.
func _quick_turn(f: Fighter, delta: float) -> void:
	_turn_cd = maxf(0.0, _turn_cd - delta)
	if _turn_left == 0.0:
		return
	if not f.alive:
		_turn_left = 0.0
		return
	var t := Tuning.f("move.quick_turn_time")
	var step := _turn_left
	if t > 0.0:
		var rate := deg_to_rad(Tuning.f("move.quick_turn_angle")) / t
		step = clampf(_turn_left, -rate * delta, rate * delta)
	f.yaw += step
	_turn_left -= step


func _update_legs(f: Fighter, third: bool) -> void:
	var t := clampf((f.paper.duck_t - 0.2) / 0.6, 0.0, 1.0)
	var show := not third and f.alive and t > 0.0 and Tuning.b("camera.show_legs")
	_legs.visible = show
	if not show:
		return
	var px := f.paper.px
	var w := PaperBody.W_PX * px
	var origin := f.get_global_transform_interpolated().origin + Vector3(0, f.paper.vis_offset, 0)
	var fwd := Vector3(-sin(f.yaw), 0, -cos(f.yaw))
	var right := Vector3(fwd.z, 0, -fwd.x) * -1.0
	var hip := origin + Vector3.UP * (f.paper.flap_n * px + 0.04) - fwd * 0.08
	var leg_len := 8.0 * px   # rows 8..16 of the sprite
	# fold out with the duck animation: from straight down to forward and down
	var dir := (Vector3.DOWN * (1.0 - t) + (fwd * 0.92 + Vector3.DOWN * 0.38) * t).normalized()
	var feet := hip + dir * leg_len
	# torso: from the hips back and up to below / behind the eyes, so looking straight down
	# (the bottom of the screen then looks behind you) the body runs off the screen, no floating legs
	var chest := origin + Vector3.UP * (_cam_h - 0.22) - fwd * 0.5
	var hw := right * w * 0.5
	var verts := PackedVector3Array([
		chest - hw, chest + hw, hip + hw, chest - hw, hip + hw, hip - hw,      # torso: sprite rows 4..8
		hip - hw, hip + hw, feet + hw, hip - hw, feet + hw, feet - hw])        # legs: rows 8..16
	var fu := 1.0 / maxf(1.0, f.paper.frames)   # the standing frame of the sheet
	var uvs := PackedVector2Array([
		Vector2(0, 0.25), Vector2(fu, 0.25), Vector2(fu, 0.5), Vector2(0, 0.25), Vector2(fu, 0.5), Vector2(0, 0.5),
		Vector2(0, 0.5), Vector2(fu, 0.5), Vector2(fu, 1), Vector2(0, 0.5), Vector2(fu, 1), Vector2(0, 1)])
	var arr := []
	arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = verts
	arr[Mesh.ARRAY_TEX_UV] = uvs
	var m := ArrayMesh.new()
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	_legs.mesh = m


func zoom_amount() -> float:
	return _zoom_t
