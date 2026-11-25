extends Node
## Central registry of every tunable value in the game.
## Read with Tuning.f("move.speed"), Tuning.b("move.auto_bhop"), Tuning.i(...), Tuning.s(...).
## The Feel Studio edits these live. Saved overrides live in res://data/tuning.json
## (when running from the editor binary) or user://tuning.json (exported builds).

signal changed(key: String)
signal reloaded

const SAVE_RES := "res://data/tuning.json"
const SAVE_USER := "user://tuning.json"
const PRESET_DIR := "res://data/presets"

## Section display order + labels for the studio.
const SECTIONS := [
	["move", "Movement"],
	["jump", "Jump & Air"],
	["duck", "Crouch / Duck"],
	["parkour", "Slide / Mantle"],
	["camera", "Camera"],
	["char", "Character Sprite"],
	["grenade", "Grenade"],
	["rocket", "Rocket Launcher"],
	["crossbow", "Crossbow"],
	["saw", "Saw Launcher"],
	["blast", "Explosions"],
	["bots", "Bots"],
	["game", "Game"],
]

## The "Explosions" tab: every knockback setting in one place (they don't show in the other tabs).
const BLAST_KEYS := [
	"move.knockback_mult", "move.blast_speed_cap",
	"grenade.knockback", "grenade.self_knockback_mult", "grenade.knockback_radius", "grenade.knockback_falloff",
	"grenade.knockback_up_bias", "grenade.self_damage_mult",
	"rocket.knockback", "rocket.self_knockback_mult", "rocket.knockback_radius", "rocket.knockback_falloff",
	"rocket.knockback_up_bias", "rocket.self_damage_mult",
]

const PATTERNS := ["random", "ring", "grid", "spiral"]
const SCOPE_MODES := ["hold", "toggle"]

var _defs: Dictionary = {}   # key -> {default, min, max, step, desc, options}
var _order: Array[String] = []
var _values: Dictionary = {}


func _init() -> void:
	_move_old_user_data()
	_define_all()
	for k in _order:
		_values[k] = _defs[k].default
	load_saved()


## The game was called Paper Arena: its settings (keys, name, feel, editor) lived in the user folder of
## that name. Copied once into the new one, so nobody loses them.
static func _move_old_user_data() -> void:
	var now := OS.get_user_data_dir()
	var old := now.get_base_dir().path_join("Paper Arena")
	if now.get_file() == "Paper Arena" or not DirAccess.dir_exists_absolute(old) \
			or FileAccess.file_exists(now.path_join("settings.cfg")) or FileAccess.file_exists(now.path_join(".moved")):
		return
	DirAccess.make_dir_recursive_absolute(now)
	_copy_dir(old, now)
	var f := FileAccess.open(now.path_join(".moved"), FileAccess.WRITE)
	if f:
		f.store_string("copied from " + old + "\n")
	print("[user data] settings copied from ", old)


static func _copy_dir(from: String, to: String) -> void:
	for f in DirAccess.get_files_at(from):
		if not FileAccess.file_exists(to.path_join(f)):
			DirAccess.copy_absolute(from.path_join(f), to.path_join(f))
	for d in DirAccess.get_directories_at(from):
		if d == "shader_cache" or d == "vulkan":
			continue
		DirAccess.make_dir_recursive_absolute(to.path_join(d))
		_copy_dir(from.path_join(d), to.path_join(d))


# --------------------------------------------------------------------------- definitions

func _define_all() -> void:
	# --- Movement (Quake-ish units in meters)
	d("move.speed", 7.5, 1, 20, 0.1, "Max ground run speed (m/s)")
	d("move.ground_accel", 12.0, 1, 60, 0.5, "Ground acceleration (Quake style accel factor)")
	d("move.friction", 7.0, 0, 20, 0.1, "Ground friction")
	d("move.stop_speed", 2.5, 0, 10, 0.1, "Below this speed friction acts as if moving at this speed (snappy stops)")
	d("move.gravity", 24.0, 1, 60, 0.5, "Gravity (m/s^2)")
	d("move.max_fall", 40.0, 5, 100, 1, "Terminal fall speed")
	d("move.jump_pad_mult", 1.0, 0, 3, 0.05, "Multiplier for all jump pad launch strengths")
	d("move.max_speed_cap", 16.0, 0, 60, 0.5, "Top speed from keys, strafe jumps and slides (knockback / pads can go beyond). 0 = no limit")
	d("move.step_height", 0.55, 0, 1.5, 0.05, "Highest step you walk up without jumping (a level layer is 0.5 m)")
	d("move.blast_speed_cap", 24.0, 0, 80, 0.5, "Explosions can't push you faster than this (stacked blasts, double boosts). 0 = no limit")
	d("move.knockback_mult", 1.0, 0, 5, 0.05, "Multiplier for all knockback received")

	# --- Jump / air
	d("jump.velocity", 8.2, 1, 20, 0.1, "Jump take-off velocity (m/s)")
	d("jump.air_accel", 40.0, 0, 200, 1, "Air acceleration. High + low wish cap = strafe jumping")
	d("jump.air_wish_cap", 1.0, 0.1, 20, 0.1, "Max wish speed in air (Quake: ~0.9). Lower = more bhop-able, less direct air control")
	d("jump.air_strafe", 1.0, 0, 30, 0.1, "Air strafe: keys accelerate you in the air up to run speed (at bhop speed they turn you). Higher = more strafing, less strafe-jump speed gain (2+ = none). 0 = pure Quake")
	d("jump.air_control", 0.0, 0, 20, 0.1, "CPMA-style air control when only holding forward (turns velocity toward view)")
	d("jump.buffer_time", 0.12, 0, 0.5, 0.01, "Jump press is remembered this long before landing")
	d("jump.coyote_time", 0.1, 0, 0.5, 0.01, "Can still jump this long after walking off a ledge")
	d("jump.auto_bhop", true, 0, 0, 0, "Holding jump re-jumps on landing")
	d("jump.bhop_friction_grace", 0.0, 0, 0.3, 0.01, "Seconds after landing without friction (helps chaining jumps)")
	d("jump.fall_gravity_mult", 1.15, 0.5, 3, 0.05, "Gravity multiplier when falling (snappier arcs)")
	d("jump.release_cut", 1.0, 0.2, 1, 0.05, "Upward velocity multiplier when jump released early (1 = no variable jump)")

	# --- Crouch / duck
	d("duck.ground_speed_mult", 0.35, 0.1, 1, 0.05, "Speed multiplier while crouched on ground")
	d("duck.air_speed_mult", 0.6, 0.1, 1, 0.05, "Air strafe / air control speed while crouched in the air (duck jumps are for clearing edges, not for going fast)")
	d("duck.landing_speed_mult", 0.6, 0, 1, 0.05, "Landing while ducked (flat ground) keeps this much of the speed. 1 = no loss")
	d("duck.anim_speed", 18.0, 1, 60, 1, "How fast the leg flap animates (1/s)")
	d("duck.air_tuck", true, 0, 0, 0, "Crouching in air tucks the feet up (duck jump). Off = shrinks from top like ground crouch")
	d("duck.camera_lerp", 14.0, 1, 60, 1, "Camera height smoothing when crouching")

	# --- Parkour: slide / mantle
	d("parkour.slide_enabled", true, 0, 0, 0, "Crouching at speed on ground starts a slide")
	d("parkour.slide_min_speed", 6.0, 0, 20, 0.1, "Minimum horizontal speed to start a slide")
	d("parkour.slide_boost", 0.5, 0, 10, 0.1, "Speed added when the slide starts (only on a fresh duck press, not when landing with duck held)")
	d("parkour.slide_friction", 2.5, 0, 10, 0.05, "Friction while sliding")
	d("parkour.slide_boost_max_speed", 10.0, 0, 40, 0.5, "The slide boost doesn't push you above this speed, nor above run speed (stops endless duck + jump chains)")
	d("parkour.slope_slide_accel", 1.0, 0, 5, 0.05, "Sliding on a slope: gravity pulls you along it (x gravity x slope). 0 = slopes don't matter")
	d("parkour.slope_landing_mult", 1.0, 0, 3, 0.05, "Landing on a slope with duck held turns this much of the fall speed into speed down the slope")
	d("parkour.slide_duration", 0.8, 0.1, 3, 0.05, "Max slide time")
	d("parkour.slide_cooldown", 0.6, 0, 3, 0.05, "Time before the next slide boost")
	d("parkour.wall_slide_gravity", 0.6, 0.1, 1, 0.05, "Gravity multiplier when falling while pressing into a wall")
	d("parkour.mantle_enabled", true, 0, 0, 0, "Auto-climb ledges when pressing into them in air")
	d("parkour.mantle_height", 0.9, 0, 3, 0.05, "Highest ledge (above feet) you can mantle")
	d("parkour.mantle_speed", 6.5, 1, 20, 0.1, "Upward speed of the mantle pop")
	d("parkour.mantle_forward", 2.0, 0, 15, 0.1, "Horizontal speed after a mantle (low = mantling is easy but slow)")

	# --- Camera
	d("camera.fov", 95.0, 60, 130, 1, "Field of view")
	d("camera.sensitivity", 0.12, 0.01, 1, 0.005, "Mouse sensitivity (deg per pixel)")
	d("camera.invert_y", false, 0, 0, 0, "Invert mouse Y")
	d("camera.bob_amount", 0.04, 0, 0.3, 0.005, "Head bob height")
	d("camera.bob_freq", 1.8, 0, 5, 0.05, "Head bob cycles per meter / 1.5")
	d("camera.strafe_roll", 1.5, 0, 10, 0.1, "Camera roll when strafing (deg)")
	d("camera.land_dip", 0.12, 0, 1, 0.01, "Camera dip on hard landings")
	d("camera.shake_mult", 1.0, 0, 5, 0.05, "Screen shake multiplier")
	d("camera.show_legs", true, 0, 0, 0, "First person: see your own folded legs when ducking or sliding")
	d("camera.third_person", false, 0, 0, 0, "Third person camera (to look at your own paper body)")
	d("camera.third_person_dist", 3.5, 1, 10, 0.1, "Third person distance")
	d("camera.speed_fov", 6.0, 0, 30, 0.5, "Extra FOV at high speed")

	# --- Character sprite
	d("char.pixel_size", 0.11, 0.05, 0.25, 0.005, "World size of one sprite pixel. Character = 16px tall")
	d("char.visual_scale", 1.3, 0.5, 2.5, 0.05, "Drawn size of the characters and their hit area (x pixel_size). Collision, eye height and the bots' nav stay at pixel_size")
	d("char.flap_pixels", 4, 1, 8, 1, "How many bottom pixels of the leg tile flap forward when ducking")
	d("char.flap_angle", 90.0, 0, 180, 1, "Flap angle when ducking (deg, forward)")
	d("char.run_swing", 25.0, 0, 90, 1, "Leg flap swing while running (deg)")
	d("char.run_swing_freq", 1.3, 0, 5, 0.05, "Leg swing cycles per meter")
	d("char.turn_speed", 0.0, 0, 60, 1, "Sprite yaw smoothing (0 = instant, faces look direction)")
	d("char.headshot_rows", 4, 0, 8, 1, "Top rows of the upper tile that count as head")
	d("char.paper_collision", true, 0, 0, 0, "Collision body = the paper: as wide as the sprite, thin, turns with you (fit through slits sideways). Off = round capsule")
	d("char.body_depth", 0.24, 0.1, 0.8, 0.01, "Thickness of the paper collision body (m)")
	d("char.shadows", true, 0, 0, 0, "Characters cast shadows shaped by their sprite pixels (gives away edge-on players)")
	d("char.held_weapon_scale", 0.45, 0.1, 1.5, 0.05, "Size of the weapon in a player's hand (fraction of the body's pixel size)")
	d("char.max_health", 100, 1, 500, 1, "Max health")
	d("char.respawn_time", 2.0, 0, 10, 0.1, "Respawn delay")

	# --- Weapons. Machine gun = pistol stats with higher fire rate.
	# --- Rocket launcher: a projectile, explodes on contact (splash only), strong self push for rocket jumps
	_weapon("rocket", {
		"damage": 0.0, "interval": 0.8, "mag": 4, "reserve": 12, "reload": 1.8,
		"spread": 0.0, "bloom": 0.0, "bloom_max": 0.0, "bloom_recover": 6.0,
		"recoil_pitch": 2.5, "recoil_yaw": 0.3, "recoil_recover": 8.0, "kick": 20.0,
		"pellets": 1, "range": 150.0, "falloff_start": 500.0, "falloff_end": 500.0, "falloff_min": 1.0,
		"head_mult": 1.0, "auto": false, "move_spread": 1.0, "air_spread": 1.0, "crouch_spread": 1.0,
	})
	d("rocket.speed", 30.0, 5, 120, 1, "Rocket flight speed (m/s)")
	d("rocket.radius", 4.0, 0.5, 15, 0.1, "Explosion radius")
	d("rocket.damage", 100.0, 0, 300, 1, "Damage at the center of the blast")
	d("rocket.min_damage", 15.0, 0, 300, 1, "Damage at the edge of the radius")
	d("rocket.knockback", 14.0, 0, 60, 0.5, "Knockback speed at the center")
	d("rocket.knockback_radius", 3.0, 0.5, 15, 0.1, "The push reaches this far (damage uses rocket.radius)")
	d("rocket.knockback_falloff", 1.5, 0.5, 5, 0.1, "How fast the push drops with distance (1 = like damage, 2 = only close blasts push hard)")
	d("rocket.knockback_up_bias", 0.25, 0, 1, 0.01, "Adds upward direction to the knockback (0..1)")
	d("rocket.self_damage_mult", 0.12, 0, 2, 0.01, "Self damage multiplier (rocket jumps)")
	d("rocket.self_knockback_mult", 1.4, 0, 5, 0.05, "Self knockback multiplier (rocket jumps)")
	d("rocket.shake", 0.5, 0, 3, 0.05, "Screen shake strength")
	d("rocket.detonates_grenades", true, 0, 0, 0, "A rocket flying past a grenade sets it off (air combos)")

	# --- Crossbow (the main weapon): a bolt with a little drop, one hit kills, one bolt per load, long
	# reload, unlimited bolts; a kill pins the body to the wall behind
	_weapon("crossbow", {
		"damage": 120.0, "interval": 0.3, "mag": 1, "reserve": -1, "reload": 2.0,
		"spread": 0.0, "bloom": 0.0, "bloom_max": 0.0, "bloom_recover": 6.0,
		"recoil_pitch": 1.5, "recoil_yaw": 0.2, "recoil_recover": 6.0, "kick": 14.0,
		"pellets": 1, "range": 300.0, "falloff_start": 500.0, "falloff_end": 500.0, "falloff_min": 1.0,
		"head_mult": 1.0, "auto": false, "move_spread": 1.0, "air_spread": 1.0, "crouch_spread": 1.0,
	})
	d("crossbow.speed", 50.0, 10, 300, 1, "Bolt speed (m/s)")
	d("crossbow.gravity", 4.0, 0, 30, 0.5, "Bolt drop (m/s^2): lead and aim a bit high at range")
	d("crossbow.trail_time", 0.15, 0, 1, 0.01, "Glowing streak behind a flying bolt: how long it lingers (s). 0 = no trail")
	d("crossbow.zoom_fov", 35.0, 5, 90, 1, "Zoomed FOV (right mouse)")
	d("crossbow.zoom_sens_mult", 0.5, 0.05, 1, 0.01, "Mouse sensitivity multiplier while zoomed")
	d("crossbow.scope_mode", "hold", 0, 0, 0, "Zoom on hold or toggle", SCOPE_MODES)
	d("crossbow.zoom_speed", 14.0, 1, 60, 1, "Zoom transition speed")
	d("crossbow.pin_distance", 8.0, 0, 30, 0.5, "A crossbow kill pins the body to a wall up to this far behind (0 = no pinning)")
	d("crossbow.pin_speed", 22.0, 1, 80, 1, "How fast the body flies to the wall")
	d("crossbow.corpse_time", 10.0, 1, 60, 1, "Pinned / fallen bodies stay this long")
	d("crossbow.cool_time", 4.0, 0.1, 30, 0.1, "A stuck bolt cools from red-hot to dark metal in this many seconds")
	d("crossbow.persistent_bolts", 3, 0, 20, 1, "Stuck bolts each player keeps (a new one removes the oldest)")
	d("crossbow.standable", true, 0, 0, 0, "Bolts stuck in walls are ledges you can stand on (bolt ladders)")

	# --- Saw launcher: bouncing saw blades
	_weapon("saw", {
		"damage": 75.0, "interval": 0.55, "mag": 4, "reserve": 12, "reload": 1.6,
		"spread": 0.0, "bloom": 0.0, "bloom_max": 0.0, "bloom_recover": 6.0,
		"recoil_pitch": 1.2, "recoil_yaw": 0.3, "recoil_recover": 8.0, "kick": 12.0,
		"pellets": 1, "range": 200.0, "falloff_start": 500.0, "falloff_end": 500.0, "falloff_min": 1.0,
		"head_mult": 1.0, "auto": false, "move_spread": 1.0, "air_spread": 1.0, "crouch_spread": 1.0,
	})
	d("saw.speed", 26.0, 5, 120, 1, "Blade speed (m/s)")
	d("saw.bounces", 4, 0, 20, 1, "How often a blade bounces off walls before it breaks")
	d("saw.bounce_keep", 0.9, 0.1, 1, 0.01, "Speed a blade keeps on every bounce (1 = no loss)")
	d("saw.life", 3.0, 0.2, 15, 0.1, "Seconds a blade flies at most")
	d("saw.gravity", 0.0, 0, 30, 0.5, "Blade drop (m/s^2, 0 = flies straight)")
	d("saw.hit_radius", 0.12, 0, 0.6, 0.01, "How far beside its center the blade still cuts (m)")
	d("saw.self_hit", true, 0, 0, 0, "After its first bounce your own blade can hit you")
	d("saw.self_damage_mult", 0.5, 0, 2, 0.05, "Damage multiplier when your own blade hits you")
	d("saw.size", 0.45, 0.1, 2, 0.01, "Size of the blade sprite (m, only the look)")
	d("saw.spin", 30.0, 0, 120, 1, "Blade spin (radians per second, only the look)")

	# --- Grenade
	d("grenade.count", 2, 0, 10, 1, "Grenades on spawn")
	d("grenade.max", 4, 1, 20, 1, "Max grenades carried")
	d("grenade.fuse", 1.6, 0.1, 5, 0.05, "Fuse time (starts when you press - cook by holding)")
	d("grenade.cook", true, 0, 0, 0, "Fuse starts on press (cooking). Off = fuse starts on throw")
	d("grenade.throw_speed", 17.0, 0, 50, 0.5, "Throw speed")
	d("grenade.throw_up", 2.5, 0, 15, 0.1, "Extra upward throw speed")
	d("grenade.inherit_velocity", 0.8, 0, 1, 0.05, "Fraction of thrower velocity added")
	d("grenade.bounce", 0.45, 0, 1, 0.01, "Bounciness")
	d("grenade.friction", 0.6, 0, 1, 0.01, "Surface friction")
	d("grenade.gravity_scale", 1.0, 0, 3, 0.05, "Gravity multiplier")
	d("grenade.impact_detonate", false, 0, 0, 0, "Explode on first world contact (rocket style)")
	d("grenade.cooldown", 0.5, 0, 3, 0.05, "Time between throws")
	d("grenade.radius", 5.0, 0.5, 20, 0.1, "Explosion radius")
	d("grenade.damage", 90.0, 0, 300, 1, "Damage at center")
	d("grenade.min_damage", 10.0, 0, 300, 1, "Damage at the edge of the radius")
	d("grenade.knockback", 12.0, 0, 60, 0.5, "Knockback speed at center")
	d("grenade.knockback_radius", 3.5, 0.5, 15, 0.1, "The push reaches this far (damage uses grenade.radius)")
	d("grenade.knockback_falloff", 1.5, 0.5, 5, 0.1, "How fast the push drops with distance (1 = like damage, 2 = only close blasts push hard)")
	d("grenade.knockback_up_bias", 0.35, 0, 1, 0.01, "Adds upward direction to knockback (0..1)")
	d("grenade.self_damage_mult", 0.12, 0, 2, 0.05, "Self damage multiplier (grenade jumps)")
	d("grenade.self_knockback_mult", 2.9, 0, 5, 0.05, "Self knockback multiplier (grenade jumps)")
	d("grenade.shake", 0.6, 0, 3, 0.05, "Screen shake strength")

	# --- Bots
	d("bots.count", 4, 0, 12, 1, "Number of bots (applied on respawn / Restart)")
	d("bots.frozen", false, 0, 0, 0, "Bots stand still and don't shoot")
	d("bots.reaction", 0.35, 0, 2, 0.01, "Seconds before a bot reacts to a new target")
	d("bots.aim_error", 3.0, 0, 20, 0.1, "Aim error (deg)")
	d("bots.aim_speed", 5.0, 0.5, 30, 0.5, "How fast bots track targets")
	d("bots.speed_mult", 0.85, 0.1, 1.5, 0.05, "Bot speed multiplier")
	d("bots.view_dist", 60.0, 5, 200, 1, "How far bots see")
	d("bots.use_grenades", true, 0, 0, 0, "Bots throw grenades")

	# --- Game
	d("game.time_scale", 1.0, 0.05, 2, 0.05, "Global time scale (slow motion for tuning)")
	d("game.switch_time", 0.22, 0, 1.5, 0.01, "Weapon switch time")
	d("game.frag_limit", 25, 0, 200, 1, "Frags to win (0 = endless)")
	d("game.show_hitboxes", false, 0, 0, 0, "Draw collision bodies (debug)")
	d("game.announcer", true, 0, 0, 0, "Kill streak announcer: Double Kill, Killing Spree, ... (personal; also in the Esc menu)")
	d("game.pickup_switch", false, 0, 0, 0, "Switch to a weapon when you pick it up (personal; also in the Esc menu)")
	d("game.decal_life", 6.0, 0, 30, 0.5, "Bullet impact decal lifetime (great for checking hit patterns)")
	d("game.tracer_life", 0.08, 0, 1, 0.01, "Tracer lifetime")
	d("game.pickup_respawn", 15.0, 1, 120, 1, "Weapon/ammo pickup respawn time")
	d("game.health_amount", 25.0, 1, 200, 1, "Health given by a health pickup")
	d("game.health_respawn", 20.0, 1, 120, 1, "Health pickup respawn time")
	d("game.volume", 0.15, 0, 1, 0.01, "Master volume (also in the Esc menu; M mutes)")
	d("game.dummy_spin", 0.6, 0, 5, 0.05, "Rotation speed of the spinning range dummy (rev/s)")


const _WEAPON_DESC := {
	"damage": ["Damage per hit (per pellet)", 0, 300, 0.5],
	"interval": ["Seconds between shots", 0.02, 3, 0.01],
	"mag": ["Magazine size", 1, 200, 1],
	"reserve": ["Reserve ammo on pickup (-1 = infinite)", -1, 999, 1],
	"reload": ["Reload time", 0.1, 5, 0.05],
	"spread": ["Base spread cone (deg)", 0, 30, 0.1],
	"bloom": ["Spread added per shot (deg)", 0, 10, 0.05],
	"bloom_max": ["Max bloom (deg)", 0, 30, 0.1],
	"bloom_recover": ["Bloom recovery (deg/s)", 0, 60, 0.5],
	"recoil_pitch": ["Aim kick up per shot (deg)", 0, 20, 0.1],
	"recoil_yaw": ["Random horizontal aim kick (deg)", 0, 10, 0.05],
	"recoil_recover": ["Aim returns at this rate (deg/s, 0 = never)", 0, 60, 0.5],
	"kick": ["Viewmodel kick (px)", 0, 60, 1],
	"pellets": ["Pellets per shot", 1, 40, 1],
	"range": ["Max range (m)", 1, 1000, 1],
	"falloff_start": ["Damage falloff start (m)", 0, 1000, 1],
	"falloff_end": ["Damage falloff end (m)", 0, 1000, 1],
	"falloff_min": ["Damage multiplier after falloff end", 0, 1, 0.01],
	"head_mult": ["Headshot multiplier", 1, 5, 0.05],
	"auto": ["Full auto (hold to fire)", 0, 0, 0],
	"move_spread": ["Spread multiplier while moving", 0, 5, 0.05],
	"air_spread": ["Spread multiplier while airborne", 0, 5, 0.05],
	"crouch_spread": ["Spread multiplier while crouched", 0, 5, 0.05],
}


func _weapon(id: String, stats: Dictionary) -> void:
	for k in stats:
		var meta: Array = _WEAPON_DESC[k]
		d(id + "." + k, stats[k], meta[1], meta[2], meta[3], meta[0])


func d(key: String, default: Variant, mn: float, mx: float, step: float, desc: String, options: Array = []) -> void:
	_defs[key] = {"default": default, "min": mn, "max": mx, "step": step, "desc": desc, "options": options}
	_order.append(key)


# --------------------------------------------------------------------------- access

func f(key: String) -> float:
	return float(_values[key])


func i(key: String) -> int:
	return int(_values[key])


func b(key: String) -> bool:
	return bool(_values[key])


func s(key: String) -> String:
	return str(_values[key])


func get_value(key: String) -> Variant:
	return _values[key]


func set_value(key: String, v: Variant) -> void:
	if not _defs.has(key):
		push_warning("Unknown tuning key " + key)
		return
	var def: Variant = _defs[key].default
	if def is int:
		v = int(round(float(v)))
	elif def is float:
		v = float(v)
	elif def is bool:
		v = bool(v)
	else:
		v = str(v)
	if _values[key] == v:
		return
	_values[key] = v
	changed.emit(key)


func reset(key: String) -> void:
	set_value(key, _defs[key].default)


func reset_section(section: String) -> void:
	for k in keys_in(section):
		reset(k)


func reset_all() -> void:
	for k in _order:
		_values[k] = _defs[k].default
	reloaded.emit()


func def(key: String) -> Dictionary:
	return _defs[key]


func has(key: String) -> bool:
	return _defs.has(key)


func keys_in(section: String) -> Array[String]:
	var out: Array[String] = []
	if section == "blast":
		for k in BLAST_KEYS:
			if _defs.has(k):
				out.append(k)
		return out
	for k in _order:
		if k.begins_with(section + ".") and not k in BLAST_KEYS:
			out.append(k)
	return out


func is_default(key: String) -> bool:
	return _values[key] == _defs[key].default


# --------------------------------------------------------------------------- persistence

func _save_path() -> String:
	return SAVE_RES if OS.has_feature("editor") else SAVE_USER


## Only non-default values are written, so new defaults in code still apply.
func to_dict(only_changed := true) -> Dictionary:
	var out := {}
	for k in _order:
		if not only_changed or not is_default(k):
			out[k] = _values[k]
	return out


func apply_dict(data: Dictionary, reset_first := true) -> void:
	if reset_first:
		for k in _order:
			_values[k] = _defs[k].default
	for k in data:
		if _defs.has(k):
			var def: Variant = _defs[k].default
			var v: Variant = data[k]
			if def is int:
				v = int(v)
			elif def is float:
				v = float(v)
			elif def is bool:
				v = bool(v)
			else:
				v = str(v)
			_values[k] = v
	reloaded.emit()


func _write_json(path: String, data: Dictionary) -> bool:
	var fa := FileAccess.open(path, FileAccess.WRITE)
	if fa == null:
		push_warning("Could not write " + path)
		return false
	fa.store_string(JSON.stringify(data, "\t", false))
	return true


func _read_json(path: String) -> Variant:
	if not FileAccess.file_exists(path):
		return null
	var txt := FileAccess.get_file_as_string(path)
	var parsed: Variant = JSON.parse_string(txt)
	return parsed if parsed is Dictionary else null


func save() -> String:
	var path := _save_path()
	_write_json(path, to_dict())
	return path


## Personal values in the repository's tuning file (your camera and volume while you tune) are not
## shipped: release builds start with the defaults for these.
const PERSONAL_PREFIXES := ["camera.", "game.volume", "game.show_hitboxes", "game.pickup_switch", "game.announcer"]


func load_saved() -> void:
	var data: Variant = _read_json(SAVE_RES)
	if data is Dictionary and not OS.has_feature("editor"):
		for k in data.keys():
			for pre in PERSONAL_PREFIXES:
				if str(k).begins_with(pre):
					data.erase(k)
	apply_dict(data if data != null else {})
	if not OS.has_feature("editor"):
		var user: Variant = _read_json(SAVE_USER)
		if user != null:
			apply_dict(user, false)


func list_presets() -> PackedStringArray:
	var out := PackedStringArray()
	var dir := DirAccess.open(PRESET_DIR)
	if dir:
		for f_name in dir.get_files():
			if f_name.ends_with(".json"):
				out.append(f_name.get_basename())
	out.sort()
	return out


func save_preset(preset_name: String) -> String:
	var clean := preset_name.strip_edges().validate_filename()
	if clean.is_empty():
		return ""
	DirAccess.make_dir_recursive_absolute(PRESET_DIR)
	var path := PRESET_DIR + "/" + clean + ".json"
	_write_json(path, to_dict())
	return path


func load_preset(preset_name: String) -> void:
	var data: Variant = _read_json(PRESET_DIR + "/" + preset_name + ".json")
	if data != null:
		apply_dict(data)
