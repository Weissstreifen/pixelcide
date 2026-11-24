class_name Fighter
extends CharacterBody3D
## A paper character: movement, weapons, grenades, health. Driven by a controller
## (PlayerController / BotController) that fills `cmd` every physics tick.

signal fired(weapon_id: String)
signal damaged(amount: float, attacker: Fighter)
signal died(killer: Fighter, weapon_id: String)
signal landed(impact_speed: float)
signal jumped
signal hit_confirmed(head: bool, killed: bool)
signal weapon_switched(weapon_id: String)
signal reload_started(weapon_id: String)
signal grenade_thrown

const LAYER_WORLD := 1
const LAYER_FIGHTER := 2
const LAYER_GRENADE := 4
const LAYER_TRIGGER := 8
const RADIUS := 0.3

var display_name := "Fighter"
var team := 0
var squad := 0      # team in a team mode (1 / 2; 0 = free for all): picks the spawns. `team` is the color.
var is_dummy := false
var puppet := false          # drawn from network states (RemoteController), not simulated here
var puppet_on_floor := false
var net_id := -1
var _void_reported := false
var last_hit_dir := Vector3.ZERO   # flight direction of the last bolt that hit us (pinned corpses)
var last_hit_ms := 0
var teleport_count := 0      # goes up on every teleport (online: others snap instead of sliding)
var controller: Node = null
var cmd := FighterInput.new()

# --- look
var yaw := 0.0      # radians
var pitch := 0.0    # radians
var recoil_debt := 0.0   # degrees of pitch still to recover

# --- state
var health := 100.0
var alive := true
var frags := 0
var deaths := 0
var ducked := false
var _on_floor_prev := false
var _coyote := 0.0
var _jump_buffer := 0.0
var _jump_cut_ready := false
var _bhop_grace := 0.0
var _wall_normal := Vector3.ZERO
var _wall_time := 10.0
var _air_speed_cap := 1000.0   # air strafe speeds you up to this (the speed you left the ground with, unless you jumped)
var _slide_t := 0.0
var _slide_cd := 0.0
var _mantle_cd := 0.0
var _crouch_prev := false
var _fall_speed := 0.0
var sliding := false
var _slide_dir := Vector3.ZERO   # a slide goes straight where you looked when it started (no sideways drift)

# --- weapons: id -> {mag:int, reserve:int}
var inventory := {}
var weapon := "crossbow"
var _pending_weapon := ""
var _switch_t := 0.0
var _fire_cd := 0.0
var _reload_t := 0.0
var bloom := 0.0
var zoomed := false
var _fire_prev := false

# --- grenades
var grenades := 0
var cooking := false
var cook_t := 0.0
var _grenade_cd := 0.0

var paper: PaperBody
var head: Node3D
var shape_node: CollisionShape3D
var capsule: CapsuleShape3D
var box: BoxShape3D            # paper collision: as wide as the sprite, thin, turns with the body
var body_yaw := 0.0            # the collision body's yaw (follows `yaw` unless there is no room to turn)
var _probe_box := BoxShape3D.new()
var _probe := PhysicsShapeQueryParameters3D.new()
var debug_mesh: MeshInstance3D
var rng := RandomNumberGenerator.new()


func _init() -> void:
	collision_layer = LAYER_FIGHTER
	collision_mask = LAYER_WORLD
	floor_max_angle = deg_to_rad(46)
	floor_snap_length = 0.25
	floor_constant_speed = false
	wall_min_slide_angle = deg_to_rad(5)
	max_slides = 6


func setup(p_name: String, p_team: int, front_sprite := "char_front", back_sprite := "char_back") -> void:
	display_name = p_name
	team = p_team
	rng.randomize()
	paper = PaperBody.new()
	paper.name = "Paper"
	add_child(paper)
	paper.setup(front_sprite, back_sprite, Tiles.team_swap(p_team))
	capsule = CapsuleShape3D.new()
	capsule.radius = RADIUS
	box = BoxShape3D.new()
	shape_node = CollisionShape3D.new()
	add_child(shape_node)
	_probe.shape = _probe_box
	_probe.collision_mask = LAYER_WORLD
	head = Node3D.new()
	head.name = "Head"
	add_child(head)
	debug_mesh = MeshInstance3D.new()
	var dm := StandardMaterial3D.new()
	dm.albedo_color = Color(1, 0, 1, 0.25)
	dm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	debug_mesh.material_override = dm
	debug_mesh.visible = false   # game.show_hitboxes shows it
	add_child(debug_mesh)
	_apply_shape()
	Tuning.changed.connect(_on_tuning_changed)
	Tuning.reloaded.connect(_on_tuning_reloaded)


func _on_tuning_changed(key: String) -> void:
	if key in ["char.pixel_size", "char.visual_scale", "char.flap_pixels", "char.shadows", "char.paper_collision", "char.body_depth", "char.held_weapon_scale"]:
		paper.rebuild()
		_apply_shape()


func _on_tuning_reloaded() -> void:
	paper.rebuild()
	_apply_shape()


func body_height() -> float:
	return paper.ducked_height() if ducked else paper.standing_height()


func apply_shape() -> void:
	_apply_shape()


## Paper collision: a thin box as wide as the sprite, turned like the body. Otherwise a round capsule.
func paper_collision() -> bool:
	return Tuning.b("char.paper_collision")


func body_width() -> float:
	return PaperBody.W_PX * Tuning.f("char.pixel_size")


func _apply_shape() -> void:
	var h := body_height()
	shape_node.position = Vector3(0, h * 0.5, 0)
	if paper_collision():
		box.size = Vector3(body_width(), h, Tuning.f("char.body_depth"))
		shape_node.shape = box
		shape_node.rotation = Vector3(0, body_yaw, 0)
		var bm := BoxMesh.new()
		bm.size = box.size
		debug_mesh.mesh = bm
	else:
		capsule.height = maxf(h, RADIUS * 2.0 + 0.01)
		shape_node.shape = capsule
		shape_node.rotation = Vector3.ZERO
		var cm := CapsuleMesh.new()
		cm.radius = RADIUS
		cm.height = capsule.height
		debug_mesh.mesh = cm
	debug_mesh.position = shape_node.position
	debug_mesh.rotation = shape_node.rotation


## True if the body (box, at `body_yaw`) would overlap the world at feet position `pos`.
func _body_overlaps(pos: Vector3, at_yaw: float) -> bool:
	var h := body_height()
	_probe_box.size = Vector3(body_width(), h, Tuning.f("char.body_depth")) - Vector3(0.02, 0.06, 0.02)
	_probe.transform = Transform3D(Basis(Vector3.UP, at_yaw), pos + Vector3(0, h * 0.5 + 0.02, 0))
	_probe.exclude = [get_rid()]
	return not get_world_3d().direct_space_state.intersect_shape(_probe, 1).is_empty()


## The body turns with the view. The paper is much wider than deep, so turning next to a wall pushes
## you away from it; where there is no room at all (a slit you entered sideways) the body stays as it
## is (you can still look around) and turns as far as it fits.
func _update_body_turn() -> void:
	if not paper_collision():
		return
	var diff := angle_difference(body_yaw, yaw)
	if absf(diff) < 0.0005:
		return
	if not _body_overlaps(global_position, yaw):
		_set_body_yaw(yaw)
		return
	# push out: try the nearest free spot (thin axis first, then all around)
	var fwd := Vector3(-sin(yaw), 0, -cos(yaw))
	var side := Vector3(fwd.z, 0, -fwd.x)
	var dirs := [fwd, -fwd, side, -side, (fwd + side).normalized(), (fwd - side).normalized(),
		(-fwd + side).normalized(), (-fwd - side).normalized()]
	for dist in [0.04, 0.08, 0.13, 0.2, 0.28, 0.36, 0.45]:
		for dir: Vector3 in dirs:
			var p: Vector3 = global_position + dir * dist
			if not _body_overlaps(p, yaw):
				global_position = p
				_set_body_yaw(yaw)
				return
	# no room: turn only as far as it fits
	var step := signf(diff) * deg_to_rad(5.0)
	var a := body_yaw
	for k in int(absf(diff) / absf(step)):
		if _body_overlaps(global_position, a + step):
			break
		a += step
	_set_body_yaw(a)


func _set_body_yaw(a: float) -> void:
	body_yaw = wrapf(a, -PI, PI)
	shape_node.rotation = Vector3(0, body_yaw, 0)
	debug_mesh.rotation = shape_node.rotation


func center() -> Vector3:
	return global_position + Vector3(0, body_height() * 0.5, 0)


func eye_position() -> Vector3:
	return global_position + Vector3(0, paper.eye_height(ducked), 0)


func aim_basis() -> Basis:
	return Basis.from_euler(Vector3(pitch, yaw, 0))


func forward() -> Vector3:
	return -aim_basis().z


func hspeed() -> float:
	return Vector2(velocity.x, velocity.z).length()


# =========================================================================== spawn / life

func spawn_at(pos: Vector3, p_yaw: float) -> void:
	global_position = pos
	yaw = p_yaw
	body_yaw = p_yaw
	pitch = 0.0
	velocity = Vector3.ZERO
	health = Tuning.f("char.max_health")
	alive = true
	visible = true
	ducked = false
	_apply_shape()
	shape_node.disabled = false
	inventory = {"crossbow": {"mag": Tuning.i("crossbow.mag"), "reserve": Tuning.i("crossbow.reserve")}}
	weapon = "crossbow"
	_pending_weapon = ""
	_switch_t = 0.0
	_reload_t = 0.0
	_fire_cd = 0.0
	bloom = 0.0
	recoil_debt = 0.0
	zoomed = false
	grenades = Tuning.i("grenade.count")
	cooking = false
	cook_t = 0.0
	_slide_t = 0.0
	sliding = false
	_jump_buffer = 0.0
	_grenade_cd = 0.0
	paper.duck_t = 0.0
	paper.vis_offset = 0.0
	paper.swing_amount = 0.0
	paper.rebuild()
	_void_reported = false
	reset_physics_interpolation()
	weapon_switched.emit(weapon)


func take_damage(amount: float, attacker: Fighter, weapon_id: String, head_hit := false) -> void:
	if not alive or amount <= 0.0:
		return
	health -= amount
	paper.hit_flash()
	damaged.emit(amount, attacker)
	var killed := health <= 0.0
	if attacker and attacker != self:
		attacker.hit_confirmed.emit(head_hit, killed)
	if killed:
		die(attacker, weapon_id)


func die(killer: Fighter, weapon_id: String) -> void:
	if not alive:
		return
	alive = false
	health = 0.0
	deaths += 1
	cooking = false
	visible = false
	shape_node.set_deferred("disabled", true)
	died.emit(killer, weapon_id)


func apply_knockback(v: Vector3) -> void:
	var before := velocity.length()
	velocity += v * Tuning.f("move.knockback_mult")
	var cap := Tuning.f("move.blast_speed_cap")
	if cap > 0.0 and velocity.length() > maxf(cap, before):
		velocity = velocity.normalized() * maxf(cap, before)
	if v.y > 0.5:
		_coyote = 0.0
		_jump_cut_ready = false


## Teleporter: jump to `pos`, face `new_yaw`, keep the horizontal speed in the new direction.
func teleport_to(pos: Vector3, new_yaw: float) -> void:
	var speed := Vector2(velocity.x, velocity.z).length()
	global_position = pos
	yaw = new_yaw
	_set_body_yaw(new_yaw)
	var fwd := Vector3(-sin(new_yaw), 0, -cos(new_yaw))
	velocity = Vector3(fwd.x * speed, maxf(velocity.y, 0.0), fwd.z * speed)
	_slide_dir = fwd   # a slide keeps going out of the exit
	teleport_count += 1
	reset_physics_interpolation()
	if controller and controller.has_method("on_teleport"):
		controller.on_teleport()


func launch(v: Vector3) -> void:
	# jump pads: replace vertical, add horizontal
	var m := Tuning.f("move.jump_pad_mult")
	velocity.y = v.y * m
	velocity.x += v.x * m
	velocity.z += v.z * m
	_coyote = 0.0
	_jump_cut_ready = false
	Sfx.play_at("pad", global_position)


# =========================================================================== tick

func _physics_process(delta: float) -> void:
	if puppet:
		return
	if controller and controller.has_method("update_input"):
		controller.update_input(self, delta)
	if not alive:
		cmd.clear_edges()
		return
	_apply_look()
	_update_body_turn()
	_update_duck()
	_update_movement(delta)
	_update_weapon(delta)
	_update_grenade(delta)
	paper.rotation = Vector3(0, yaw, 0)
	head.position = Vector3(0, paper.eye_height(ducked), 0)
	head.rotation = Vector3(pitch, yaw, 0)
	debug_mesh.visible = Tuning.b("game.show_hitboxes")
	if global_position.y < -30.0:
		if Game.instance.net and not is_dummy:
			if not _void_reported:   # the server decides; report once per life
				_void_reported = true
				Game.instance.apply_hit(self, 1000.0, null, "void", false)
		else:
			die(self, "void")
	cmd.clear_edges()


func _process(delta: float) -> void:
	if paper and alive and not puppet:
		paper.animate(delta, ducked, is_on_floor(), hspeed())
	if paper:
		paper.set_held_weapon(weapon if alive and not is_dummy else "")
	if debug_mesh.visible != Tuning.b("game.show_hitboxes"):
		debug_mesh.visible = Tuning.b("game.show_hitboxes")


func _apply_look() -> void:
	if cmd.look_abs:
		yaw = cmd.yaw
		pitch = cmd.pitch
	else:
		yaw -= deg_to_rad(cmd.look_delta.x)
		pitch -= deg_to_rad(cmd.look_delta.y)
	pitch = clampf(pitch, deg_to_rad(-89), deg_to_rad(89))


# --------------------------------------------------------------------------- duck

func _update_duck() -> void:
	var want := cmd.crouch or (sliding and _slide_t > 0.0)
	var dy := paper.flap_height()
	if want and not ducked:
		if not is_on_floor() and Tuning.b("duck.air_tuck") and not test_move(global_transform, Vector3.UP * dy):
			# duck jump: feet tuck up, head stays where it is
			global_position.y += dy
			reset_physics_interpolation()
			paper.compensate(dy)
			if controller and controller.has_method("on_tuck"):
				controller.on_tuck(dy)
		ducked = true
		_apply_shape()
	elif not want and ducked:
		var ducked_xf := global_transform
		if not is_on_floor() and Tuning.b("duck.air_tuck") and not test_move(ducked_xf, Vector3.DOWN * dy):
			# untuck in air: feet come back down
			global_position.y -= dy
			reset_physics_interpolation()
			paper.compensate(-dy)
			if controller and controller.has_method("on_tuck"):
				controller.on_tuck(-dy)
			ducked = false
			_apply_shape()
		elif not test_move(ducked_xf, Vector3.UP * dy):
			ducked = false
			_apply_shape()


# --------------------------------------------------------------------------- movement

func _wish_dir() -> Vector3:
	var m := cmd.move
	if m.length() > 1.0:
		m = m.normalized()
	var b := Basis.from_euler(Vector3(0, yaw, 0))
	return b * Vector3(m.x, 0, -m.y)


func _update_movement(delta: float) -> void:
	var on_floor := is_on_floor()
	var wish := _wish_dir()
	var wish_len := wish.length()
	var wish_dir := wish.normalized() if wish_len > 0.001 else Vector3.ZERO
	var max_speed := Tuning.f("move.speed")
	if controller and controller.has_method("speed_mult"):
		max_speed *= controller.speed_mult()

	# the floor's slope: how steep, and which way is down
	var floor_n := get_floor_normal() if on_floor else Vector3.UP
	var slope_sin := sqrt(maxf(0.0, 1.0 - floor_n.y * floor_n.y))
	var on_slope := slope_sin > 0.1
	var downhill := Vector3(floor_n.x, 0, floor_n.z).normalized() if on_slope else Vector3.ZERO

	# landing
	var just_landed := on_floor and not _on_floor_prev
	if just_landed:
		_bhop_grace = Tuning.f("jump.bhop_friction_grace")
		landed.emit(_fall_speed)
		if _fall_speed > 6.0:
			Sfx.play_at("land", global_position, 0.1)
		# landing ducked on flat ground costs speed at once: no endless move / duck / jump chains
		if (cmd.crouch or ducked) and not on_slope:
			var m := Tuning.f("duck.landing_speed_mult")
			velocity.x *= m
			velocity.z *= m
		# landing on a slope with duck held: the fall turns into speed down the slope
		if on_slope and cmd.crouch and Tuning.b("parkour.slide_enabled") and _fall_speed > 0.0:
			var hv0 := Vector3(velocity.x, 0, velocity.z)
			var gain := _fall_speed * slope_sin * Tuning.f("parkour.slope_landing_mult")
			var out := hv0 + downhill * gain
			var limit := maxf(hv0.length(), Tuning.f("move.max_speed_cap"))
			if out.length() > limit:
				out = out.normalized() * limit
			velocity.x = out.x
			velocity.z = out.z
	_on_floor_prev = on_floor
	_wall_time += delta
	_slide_cd -= delta
	_mantle_cd -= delta

	if on_floor:
		_coyote = Tuning.f("jump.coyote_time")
	else:
		_coyote -= delta
	if cmd.jump_pressed:
		_jump_buffer = Tuning.f("jump.buffer_time")
	else:
		_jump_buffer -= delta
	var wants_jump := _jump_buffer > 0.0 or (cmd.jump and Tuning.b("jump.auto_bhop") and on_floor)

	# slide start
	var crouch_edge := cmd.crouch and not _crouch_prev
	_crouch_prev = cmd.crouch
	# on a slope (looking downhill, not going uphill) crouching always slides: gravity does the rest
	var look := Vector3(-sin(yaw), 0, -cos(yaw))
	var slope_slide := on_slope and Vector3(velocity.x, 0, velocity.z).dot(downhill) > -1.0 and look.dot(downhill) > 0.2
	var fast := hspeed() >= Tuning.f("parkour.slide_min_speed")
	if Tuning.b("parkour.slide_enabled") and on_floor and cmd.crouch and not sliding \
			and ((fast and _slide_cd <= 0.0 and (crouch_edge or just_landed)) or slope_slide):
		sliding = true
		_slide_t = Tuning.f("parkour.slide_duration")
		# the slide goes where you look: only the speed in that direction carries over, sideways
		# momentum (strafing, landing from an air strafe) is dropped
		_slide_dir = Vector3(-sin(yaw), 0, -cos(yaw))
		var along := maxf(0.0, Vector3(velocity.x, 0, velocity.z).dot(_slide_dir))
		if fast and _slide_cd <= 0.0 and crouch_edge:   # holding duck through landings gives no boost
			_slide_cd = Tuning.f("parkour.slide_cooldown")
			# the boost tops out at run speed (and slide_boost_max_speed): a slide is never faster than running
			var boosted := along + Tuning.f("parkour.slide_boost")
			along = minf(boosted, maxf(along, minf(Tuning.f("parkour.slide_boost_max_speed"), max_speed)))
		velocity.x = _slide_dir.x * along
		velocity.z = _slide_dir.z * along
		Sfx.play_at("slide", global_position, 0.05)
	if sliding:
		if on_slope and _slide_dir.dot(downhill) > 0.2 and Vector3(velocity.x, 0, velocity.z).dot(downhill) > 0.0:
			_slide_t = maxf(_slide_t, 0.2)   # going downhill: the slide doesn't run out
		_slide_t -= delta
		var downhill_slide := on_slope and _slide_dir.dot(downhill) > 0.2
		if _slide_t <= 0.0 or not cmd.crouch or (hspeed() < 2.0 and not downhill_slide):
			sliding = false

	var jumped_now := false
	if wants_jump and (on_floor or _coyote > 0.0):
		velocity.y = Tuning.f("jump.velocity")
		_jump_buffer = 0.0
		_coyote = 0.0
		_jump_cut_ready = true
		on_floor = false
		jumped_now = true
		sliding = false
		jumped.emit()
		Sfx.play_at("jump", global_position, 0.08)

	# variable jump height
	if _jump_cut_ready and not cmd.jump and velocity.y > 0.0:
		velocity.y *= Tuning.f("jump.release_cut")
		_jump_cut_ready = false
	if velocity.y <= 0.0:
		_jump_cut_ready = false

	var hv := Vector3(velocity.x, 0, velocity.z)
	var hv_before := hv.length()
	if on_floor and not jumped_now:
		# friction
		if _bhop_grace > 0.0:
			_bhop_grace -= delta
		else:
			var fric := Tuning.f("parkour.slide_friction") if sliding else Tuning.f("move.friction")
			var speed := hv.length()
			if speed > 0.0001:
				var control := maxf(speed, Tuning.f("move.stop_speed"))
				var new_speed := maxf(speed - control * fric * delta, 0.0)
				hv *= new_speed / speed
		var wish_speed := max_speed * wish_len
		if ducked:
			wish_speed *= Tuning.f("duck.ground_speed_mult")
		if not sliding:
			hv = _accelerate(hv, wish_dir, wish_speed, Tuning.f("move.ground_accel"), delta)
		else:
			if on_slope:
				# sliding on a slope: gravity pulls you along it (faster downhill, slower uphill)
				hv += downhill * Tuning.f("move.gravity") * slope_sin * Tuning.f("parkour.slope_slide_accel") * delta
			# no sideways drift: only the speed along the slide direction stays
			hv = _slide_dir * maxf(0.0, hv.dot(_slide_dir))
	else:
		var wish_speed := max_speed * wish_len
		if ducked:
			wish_speed *= Tuning.f("duck.air_speed_mult")
		hv = _air_accelerate(hv, wish_dir, wish_speed, delta)
		hv = _air_strafe(hv, wish_dir, wish_speed, minf(max_speed, _air_speed_cap), delta)
		hv = _air_control(hv, wish_dir, delta)
	# top speed: keys and strafing never push you above move.max_speed_cap (knockback, pads and
	# grenades still can; you then slow down from there as usual)
	var cap := Tuning.f("move.max_speed_cap")
	var hl := hv.length()
	if cap > 0.0 and hl > cap and hl > hv_before:
		hv *= maxf(cap, hv_before) / hl
	velocity.x = hv.x
	velocity.z = hv.z

	# gravity
	if not jumped_now:
		var g := Tuning.f("move.gravity")
		if velocity.y < 0.0 and not on_floor:
			g *= Tuning.f("jump.fall_gravity_mult")
			if _wall_time < 0.1 and wish_dir.dot(-_wall_normal) > 0.5:
				g *= Tuning.f("parkour.wall_slide_gravity")
		velocity.y -= g * delta
		velocity.y = maxf(velocity.y, -Tuning.f("move.max_fall"))
	_fall_speed = -velocity.y

	var pre_vel := velocity
	var was_on_floor := on_floor
	move_and_slide()
	if jumped_now:
		_air_speed_cap = 1000.0                     # a real jump: full air strafe
	elif was_on_floor and not is_on_floor():
		_air_speed_cap = Vector2(velocity.x, velocity.z).length()   # walked / crouched off a ledge
	if on_floor and not jumped_now and is_on_wall():
		_try_step(pre_vel, delta)

	if not is_on_floor() and is_on_wall():
		_wall_normal = get_wall_normal()
		_wall_normal.y = 0.0
		_wall_normal = _wall_normal.normalized()
		_wall_time = 0.0
		_try_mantle(wish_dir)


## Walks up a step of up to `move.step_height` (one 0.5 m layer by default) instead of stopping at it.
func _try_step(vel: Vector3, delta: float) -> void:
	var step := Tuning.f("move.step_height")
	var motion := Vector3(vel.x, 0, vel.z) * delta
	if step <= 0.0 or motion.length() < 0.0005:
		return
	motion = motion.normalized() * maxf(motion.length(), 0.05)
	var xf := global_transform
	if test_move(xf, Vector3.UP * step):
		return   # no room above
	var up_xf := xf.translated(Vector3.UP * step)
	if test_move(up_xf, motion):
		return   # a wall, not a step
	var fwd_xf := up_xf.translated(motion)
	var col := KinematicCollision3D.new()
	if not test_move(fwd_xf, Vector3.DOWN * step, col):
		return   # nothing to stand on
	if col.get_normal().y < 0.7:
		return
	var dy := step + col.get_travel().y
	if dy < 0.02:
		return
	global_position = fwd_xf.origin + col.get_travel()
	velocity.x = vel.x
	velocity.z = vel.z
	velocity.y = 0.0
	apply_floor_snap()
	paper.compensate(dy)   # the body rises smoothly instead of popping
	if controller and controller.has_method("on_tuck"):
		controller.on_tuck(dy)


func _accelerate(hv: Vector3, dir: Vector3, wish_speed: float, accel: float, delta: float) -> Vector3:
	if dir == Vector3.ZERO:
		return hv
	var current := hv.dot(dir)
	var add := wish_speed - current
	if add <= 0.0:
		return hv
	var acc := minf(accel * delta * wish_speed, add)
	return hv + dir * acc


func _air_accelerate(hv: Vector3, dir: Vector3, wish_speed: float, delta: float) -> Vector3:
	if dir == Vector3.ZERO:
		return hv
	var capped := minf(wish_speed, Tuning.f("jump.air_wish_cap"))
	var current := hv.dot(dir)
	var add := capped - current
	if add <= 0.0:
		return hv
	var acc := minf(Tuning.f("jump.air_accel") * wish_speed * delta, add)
	return hv + dir * acc


## Air strafe: in the air the pressed direction accelerates you up to run speed (A / D strafe, W / S
## speed up or brake). It never makes you faster than run speed or than you already were, so at bunny
## hop speed it turns your velocity toward the keys instead. Strafe jumping (_air_accelerate) still
## adds speed above run speed. 0 = pure Quake air movement.
func _air_strafe(hv: Vector3, dir: Vector3, wish_speed: float, max_speed: float, delta: float) -> Vector3:
	var k := Tuning.f("jump.air_strafe")
	if k <= 0.0 or dir == Vector3.ZERO:
		return hv
	var limit := maxf(hv.length(), max_speed)
	var current := hv.dot(dir)
	var add := wish_speed - current
	if add <= 0.0:
		return hv
	var out := hv + dir * minf(k * wish_speed * delta, add)
	var len := out.length()
	if len > limit:
		out *= limit / len
	return out


## CPMA style: holding only forward lets you steer velocity toward the view.
func _air_control(hv: Vector3, dir: Vector3, delta: float) -> Vector3:
	var ac := Tuning.f("jump.air_control")
	if ac <= 0.0 or dir == Vector3.ZERO or absf(cmd.move.x) > 0.01 or cmd.move.y <= 0.0:
		return hv
	var speed := hv.length()
	if speed < 0.1:
		return hv
	var n := hv / speed
	var dot := n.dot(dir)
	if dot > 0.0:
		var k := 32.0 * ac * dot * dot * delta
		n = (n * speed + dir * k).normalized()
		return n * speed
	return hv


func _try_mantle(wish_dir: Vector3) -> void:
	if not Tuning.b("parkour.mantle_enabled") or _mantle_cd > 0.0:
		return
	if wish_dir.dot(-_wall_normal) < 0.5 or velocity.y > 3.0:
		return
	var h := Tuning.f("parkour.mantle_height")
	var xf := global_transform
	if test_move(xf, Vector3.UP * h):
		return   # ceiling
	var up_xf := xf.translated(Vector3.UP * h)
	if test_move(up_xf, -_wall_normal * 0.35):
		return   # still a wall up there - not a ledge
	velocity.y = maxf(velocity.y, Tuning.f("parkour.mantle_speed"))
	var fwd := Tuning.f("parkour.mantle_forward")
	velocity.x = -_wall_normal.x * fwd
	velocity.z = -_wall_normal.z * fwd
	_mantle_cd = 0.35
	Sfx.play_at("mantle", global_position, 0.05)


# =========================================================================== weapons

func has_weapon(id: String) -> bool:
	return inventory.has(id)


func ammo_of(id: String) -> Dictionary:
	return inventory.get(id, {"mag": 0, "reserve": 0})


func give_weapon(id: String) -> bool:
	if not inventory.has(id):
		inventory[id] = {"mag": Tuning.i(id + ".mag"), "reserve": maxi(0, Tuning.i(id + ".reserve"))}
		# no automatic switch unless the player wants it (Esc menu); bots choose their weapon themselves
		if Tuning.b("game.pickup_switch") and Weapons.slot_of(id) > Weapons.slot_of(weapon):
			select_weapon(id)
		return true
	return give_ammo(id, Tuning.i(id + ".mag"))


func give_ammo(id: String, amount: int) -> bool:
	if not inventory.has(id) or Weapons.infinite(id):
		return false
	var cap := maxi(Tuning.i(id + ".reserve") * 2, Tuning.i(id + ".mag"))
	var inv: Dictionary = inventory[id]
	if inv.reserve >= cap:
		return false
	inv.reserve = mini(cap, inv.reserve + amount)
	return true


func select_weapon(id: String) -> void:
	if not inventory.has(id) or (id == weapon and _pending_weapon == "") or id == _pending_weapon:
		return
	if id == weapon:
		_pending_weapon = ""   # switching back to the held weapon cancels the switch
		return
	Sfx.play_at("switch", global_position)
	_pending_weapon = id
	_switch_t = Tuning.f("game.switch_time")
	_reload_t = 0.0
	zoomed = false


func is_reloading() -> bool:
	return _reload_t > 0.0


func reload_progress() -> float:
	if _reload_t <= 0.0:
		return 0.0
	return 1.0 - _reload_t / maxf(0.01, Weapons.stat(weapon, "reload"))


func switch_progress() -> float:
	if _pending_weapon == "":
		return 0.0
	return clampf(_switch_t / maxf(0.01, Tuning.f("game.switch_time")), 0.0, 1.0)


func _start_reload() -> void:
	var inv: Dictionary = inventory[weapon]
	if _reload_t > 0.0 or inv.mag >= Tuning.i(weapon + ".mag"):
		return
	if not Weapons.infinite(weapon) and inv.reserve <= 0:
		return
	_reload_t = Weapons.stat(weapon, "reload")
	zoomed = false
	reload_started.emit(weapon)
	Sfx.play_at("reload", global_position, 0.05)


func _finish_reload() -> void:
	var inv: Dictionary = inventory[weapon]
	var need: int = Tuning.i(weapon + ".mag") - inv.mag
	if Weapons.infinite(weapon):
		inv.mag += need
	else:
		var take := mini(need, inv.reserve)
		inv.mag += take
		inv.reserve -= take


func current_spread() -> float:
	var s := Weapons.stat(weapon, "spread") + bloom
	if not is_on_floor():
		s *= Weapons.stat(weapon, "air_spread")
	elif hspeed() > 1.0:
		s *= Weapons.stat(weapon, "move_spread")
	if ducked:
		s *= Weapons.stat(weapon, "crouch_spread")
	return s


func _update_weapon(delta: float) -> void:
	_fire_cd -= delta
	bloom = move_toward(bloom, 0.0, Weapons.stat(weapon, "bloom_recover") * delta)
	# recoil recovery
	if recoil_debt > 0.0:
		var r := minf(recoil_debt, Weapons.stat(weapon, "recoil_recover") * delta)
		recoil_debt -= r
		pitch -= deg_to_rad(r)

	# switching
	if cmd.select_slot >= 0 and cmd.select_slot < Weapons.IDS.size():
		select_weapon(Weapons.IDS[cmd.select_slot])
	if cmd.cycle != 0:
		var idx := Weapons.slot_of(_pending_weapon if _pending_weapon != "" else weapon)
		for k in Weapons.IDS.size():
			idx = posmod(idx + cmd.cycle, Weapons.IDS.size())
			if inventory.has(Weapons.IDS[idx]):
				select_weapon(Weapons.IDS[idx])
				break
	if _pending_weapon != "":
		_switch_t -= delta
		if _switch_t <= 0.0:
			weapon = _pending_weapon
			_pending_weapon = ""
			bloom = 0.0
			weapon_switched.emit(weapon)
		return

	# zoom
	if Weapons.can_zoom(weapon):
		if Tuning.s("crossbow.scope_mode") == "toggle":
			if cmd.alt_pressed and _reload_t <= 0.0:
				zoomed = not zoomed
		else:
			zoomed = cmd.alt and _reload_t <= 0.0
	else:
		zoomed = false

	# reload
	if _reload_t > 0.0:
		_reload_t -= delta
		if _reload_t <= 0.0:
			_reload_t = 0.0
			_finish_reload()
		return
	if cmd.reload_pressed:
		_start_reload()
		return

	var wants_fire := cmd.fire if Tuning.b(weapon + ".auto") else cmd.fire_pressed
	if wants_fire and _fire_cd <= 0.0:
		var inv: Dictionary = inventory[weapon]
		if inv.mag <= 0:
			if Weapons.infinite(weapon) or inv.reserve > 0:
				_start_reload()
			else:
				Sfx.play_at("empty", global_position)
				_fire_cd = 0.3
			return
		_shoot()
		inv.mag -= 1
		if inv.mag <= 0 and (Weapons.infinite(weapon) or inv.reserve > 0):
			_start_reload()   # auto reload on empty


func _shoot() -> void:
	_fire_cd = Weapons.stat(weapon, "interval")
	var spread := current_spread()
	var aim := aim_basis()
	var from := eye_position()
	var rng_range := Weapons.stat(weapon, "range")
	var offsets := Weapons.pattern(weapon, spread, rng)
	var game := Game.instance
	if Weapons.is_projectile(weapon):
		# rocket / bolt: leaves from just in front of the eye, flies along the aim (with spread, if any)
		var rdir := Weapons.offset_dir(aim, offsets[0])
		if weapon == "rocket":
			game.spawn_rocket(self, from + rdir * 0.35 + aim * Vector3(0.15, -0.15, 0), rdir * Tuning.f("rocket.speed"))
		elif weapon == "saw":
			game.spawn_saw(self, from + rdir * 0.3 + aim * Vector3(0.1, -0.12, 0), rdir * Tuning.f("saw.speed"))
		else:
			game.spawn_bolt(self, from + rdir * 0.2, rdir * Tuning.f("crossbow.speed"))
		offsets = []
	var ends := []   # [Vector3 end, int what (0 nothing, 1 wall, 2 fighter)] for the network
	for off in offsets:
		var dir := Weapons.offset_dir(aim, off)
		var hit := game.hitscan(self, from, dir, rng_range)
		var end_pos: Vector3 = hit.get("pos", from + dir * rng_range)
		game.spawn_tracer(from + aim * Vector3(0.12, -0.12, -0.3), end_pos, weapon)
		if hit.is_empty():
			ends.append([end_pos, 0])
			continue
		var target: Fighter = hit.get("fighter")
		if target:
			var dmg := Weapons.stat(weapon, "damage") * Weapons.falloff(weapon, hit.dist)
			if hit.head:
				dmg *= Weapons.stat(weapon, "head_mult")
			game.apply_hit(target, dmg, self, weapon, hit.head)
			game.spawn_blood(end_pos, -dir)
			ends.append([end_pos, 2])
		else:
			game.spawn_decal(end_pos, hit.normal)
			ends.append([end_pos, 1])
	if not ends.is_empty():
		game.on_fired(self, weapon, from, ends)
	bloom = minf(bloom + Weapons.stat(weapon, "bloom"), Weapons.stat(weapon, "bloom_max"))
	var rp := Weapons.stat(weapon, "recoil_pitch")
	var ry := Weapons.stat(weapon, "recoil_yaw")
	pitch += deg_to_rad(rp)
	recoil_debt += rp
	yaw += deg_to_rad(rng.randf_range(-ry, ry))
	fired.emit(weapon)
	Sfx.play_at(Weapons.SOUND[weapon], from, 0.06)


# =========================================================================== grenades

func _update_grenade(delta: float) -> void:
	_grenade_cd -= delta
	if cmd.grenade and not cooking and grenades > 0 and _grenade_cd <= 0.0:
		cooking = true
		cook_t = 0.0
		Sfx.play_at("pin", global_position)
	if cooking:
		cook_t += delta
		var fuse := Tuning.f("grenade.fuse")
		if Tuning.b("grenade.cook") and cook_t >= fuse:
			# held too long
			cooking = false
			grenades -= 1
			_grenade_cd = Tuning.f("grenade.cooldown")
			Game.instance.explode(eye_position() + forward() * 0.3, self)
			return
		if not cmd.grenade:
			cooking = false
			grenades -= 1
			_grenade_cd = Tuning.f("grenade.cooldown")
			var remaining := fuse - cook_t if Tuning.b("grenade.cook") else fuse
			var dir := forward()
			var v := dir * Tuning.f("grenade.throw_speed") + Vector3.UP * Tuning.f("grenade.throw_up")
			v += velocity * Tuning.f("grenade.inherit_velocity")
			Game.instance.spawn_grenade(self, eye_position() + dir * 0.4, v, remaining)
			grenade_thrown.emit()
			Sfx.play_at("throw", global_position)
