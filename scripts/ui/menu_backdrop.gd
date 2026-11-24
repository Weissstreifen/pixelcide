class_name MenuBackdrop
extends Node3D
## Behind the title screen and its menus: a random map (not the movement lab) under the game's sky, with a
## camera circling it slowly and looking at its middle.

const SKIP := ["movement_lab"]      # test maps that make a poor backdrop
const TURN_SPEED := 0.05            # radians per second (one lap in about two minutes)

var level: LevelBuilder
var level_path := ""
var _cam: Camera3D
var _center := Vector3.ZERO
var _radius := 40.0
var _height := 15.0
var _angle := 0.0


func _ready() -> void:
	Game.add_environment(self)
	var maps: Array[String] = []
	for f in DirAccess.get_files_at("res://levels"):
		if f.ends_with(".level") and not f.get_basename() in SKIP:
			maps.append("res://levels/" + f)
	if maps.is_empty():
		return
	level_path = maps.pick_random()
	level = LevelBuilder.new()
	level.name = "Level"
	add_child(level)
	if not level.load_file(level_path):
		return
	_frame(level.data)
	_angle = randf() * TAU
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
	if _cam == null:
		return
	_angle += TURN_SPEED * delta
	_place_camera()


func _place_camera() -> void:
	_cam.global_position = _center + Vector3(cos(_angle) * _radius, 0.0, sin(_angle) * _radius) \
		+ Vector3(0, _height - _center.y, 0)
	_cam.look_at(_center)
