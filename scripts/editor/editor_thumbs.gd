class_name EditorThumbs
extends SubViewport
## Renders the inventory icons of Blockbench models: one model at a time in this small hidden viewport,
## seen from the front left, framed to its bounds. Redrawn when the .bbmodel file changes.

const SIZE := 96

static var _inst: EditorThumbs
static var _cache := {}   # file -> [mtime, Texture2D]
static var revision := 0  # goes up whenever a thumbnail is ready (the UI redraws its icons)

var _queue: Array[String] = []
var _busy := false
var _pivot: Node3D
var _camera: Camera3D


static func get_thumb(file: String) -> Texture2D:
	var mtime := FileAccess.get_modified_time(BBModel.DIR + file)
	var c: Array = _cache.get(file, [])
	if not c.is_empty() and c[0] == mtime:
		return c[1]
	if _inst and not file in _inst._queue:
		_inst._queue.append(file)
	return null if c.is_empty() else c[1]   # the old picture until the new one is ready


func _ready() -> void:
	_inst = self
	size = Vector2i(SIZE, SIZE)
	own_world_3d = true
	transparent_bg = true
	msaa_3d = Viewport.MSAA_DISABLED
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c2c3c7")
	env.ambient_light_energy = 0.8
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	add_child(sun)
	_camera = Camera3D.new()
	_camera.fov = 30.0
	add_child(_camera)
	_pivot = Node3D.new()
	add_child(_pivot)


func _exit_tree() -> void:
	if _inst == self:
		_inst = null


func _process(_delta: float) -> void:
	if _busy or _queue.is_empty():
		return
	if DisplayServer.get_name() == "headless":   # nothing is drawn: no thumbnails
		_queue.clear()
		return
	_render(_queue.pop_front())


func _render(file: String) -> void:
	_busy = true
	var m := BBModel.load_model(BBModel.DIR + file)
	if m == null:
		_busy = false
		return
	for c in _pivot.get_children():
		c.free()
	var inst := m.instantiate()
	_pivot.add_child(inst)
	var b := m.bounds
	var center := b.get_center()
	var radius := maxf(0.25, b.size.length() * 0.5)
	var dir := Basis.from_euler(Vector3(deg_to_rad(-25), deg_to_rad(-35), 0)) * Vector3.BACK
	_camera.position = center + dir * radius / sin(deg_to_rad(_camera.fov * 0.5)) * 1.02
	_camera.look_at(center)
	_camera.far = radius * 8.0 + 10.0
	render_target_update_mode = SubViewport.UPDATE_ONCE
	for k in 3:   # (frame_post_draw may never come when the window isn't drawn)
		await get_tree().process_frame
	var img := get_texture().get_image()
	if img:
		_cache[file] = [FileAccess.get_modified_time(BBModel.DIR + file), ImageTexture.create_from_image(img)]
		revision += 1
	_busy = false
