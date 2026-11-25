class_name MenuBackdrop
extends Node3D
## Behind the title screen and its menus: a random map (not the movement lab) under the game's sky, with a
## camera circling it slowly and looking at its middle.
## At start the splash builds it (prepare: chunk by chunk, then one look around so every material is ready
## on the graphics card) and the menu takes that one over (take_prepared); otherwise the menu builds its own.

const SKIP := ["movement_lab"]      # test maps that make a poor backdrop
const TURN_SPEED := 0.05            # radians per second (one lap in about two minutes)

static var _prepared: MenuBackdrop  # built by the splash, waiting for the menu

var deferred := false               # true: wait for prepare() instead of building in _ready
var level: LevelBuilder
var level_path := ""
var _cam: Camera3D
var _center := Vector3.ZERO
var _radius := 40.0
var _height := 15.0
var _angle := 0.0
var _preparing := false             # the splash turns the camera (warm-up) until it is done


func _ready() -> void:
	Game.add_environment(self)
	_angle = randf() * TAU
	if deferred:
		return
	var d := _pick()
	if d:
		level.build(d)
		_finish()


## The backdrop the splash built (or null); the caller adds it to its tree.
static func take_prepared() -> MenuBackdrop:
	var b := _prepared
	_prepared = null
	return b if is_instance_valid(b) else null


## For the splash: builds the map a chunk per frame, then turns the camera once around it (shaders get ready
## for everything it will show). `progress(p)` gets 0..1.
func prepare(progress: Callable) -> void:
	_preparing = true
	var d := _pick()
	if d == null:
		progress.call(1.0)
		_preparing = false
		return
	await level.build_async(d, func(p: float) -> void: progress.call(p * 0.75))
	_finish()
	var steps := 8
	for k in steps:
		_angle += TAU / steps
		_place_camera()
		await get_tree().process_frame
		await get_tree().process_frame
		progress.call(0.75 + 0.25 * (k + 1) / steps)
	_preparing = false
	_prepared = self


## Shows its view (after it moved into the menu).
func activate() -> void:
	if _cam:
		_cam.make_current()


func _pick() -> LevelData:
	var maps: Array[String] = []
	for f in DirAccess.get_files_at("res://levels"):
		if f.ends_with(".level") and not f.get_basename() in SKIP:
			maps.append("res://levels/" + f)
	if maps.is_empty():
		return null
	level_path = maps.pick_random()
	var d := LevelData.load_file(level_path)
	if d == null:
		return null
	level = LevelBuilder.new()
	level.name = "Level"
	level.file_path = level_path
	add_child(level)
	return d


func _finish() -> void:
	_frame(level.data)
	_cam = Camera3D.new()
	_cam.fov = 70.0
	_cam.far = 600.0
	add_child(_cam)
	_cam.current = true
	_place_camera()


## The circle: around the middle of what is built, wide enough to see the whole map, from above.
func _frame(d: LevelData) -> void:
	var b := d.used_bounds()
	if b.is_empty():
		return
	var lo := d.cell_min(b[0].x, b[0].y, b[0].z)
	var hi := d.cell_min(b[1].x + 1, b[1].y + 1, b[1].z + 1)
	_center = (lo + hi) * 0.5
	var extent := maxf(hi.x - lo.x, hi.z - lo.z)
	_radius = extent * 0.62 + 6.0
	_height = hi.y + extent * 0.18
	_center.y = lerpf(lo.y, hi.y, 0.4)


func _process(delta: float) -> void:
	if _cam == null or _preparing:
		return
	_angle += TURN_SPEED * delta
	_place_camera()


func _place_camera() -> void:
	_cam.global_position = _center + Vector3(cos(_angle) * _radius, 0.0, sin(_angle) * _radius) \
		+ Vector3(0, _height - _center.y, 0)
	_cam.look_at(_center)
