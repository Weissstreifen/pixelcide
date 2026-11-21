extends Node
## Dev: `-- --level LEVEL --viewpoints DIR`: screenshots from viewpoints, then quit. The viewpoints come from
## `levels/<name>.views` next to the level (one per line: `name x y z yaw pitch`, # comments), else the
## movement_lab list below.

const VIEWS := [
	["01_plaza", Vector3(0, 0.05, 14), 0.0, -5.0],
	["02_steps", Vector3(-30, 0.05, -30), 160.0, 5.0],
	["03_pit", Vector3(-30, 0.05, -38), 0.0, -25.0],
	["04_duck_walls", Vector3(-34, 0.05, -10), 0.0, 5.0],
	["05_climb_tower", Vector3(-4, 0.05, -6), 50.0, 15.0],
	["06_town", Vector3(16, 0.05, -12), 10.0, 12.0],
	["07_house_inside", Vector3(15, 3.05, -36), -60.0, 0.0],
	["08_bridge", Vector3(13, 6.55, -37.5), -90.0, -5.0],
	["09_bhop_strip", Vector3(-44, 0.05, 10.5), -90.0, -3.0],
	["10_pads", Vector3(-44, 0.05, 24), -60.0, 15.0],
	["11_holes", Vector3(14, 0.05, 15), -130.0, -20.0],
	["12_tunnel", Vector3(9.5, -3.45, 30), 0.0, 0.0],
	["13_crawl", Vector3(13, -3.45, 26), -90.0, 0.0],
	["14_lighthouse", Vector3(38, 0.05, 30), 140.0, 18.0],
]


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var dir := Game._arg_value("--viewpoints")
	DirAccess.make_dir_recursive_absolute(dir)
	var g: Game = Game.instance
	var p := g.player
	p.controller = null
	Tuning.set_value("bots.count", 0)
	g.restart()
	Tuning.set_value("camera.third_person", false)
	g.hud.visible = false
	var views := VIEWS
	var vf := g.level.file_path.get_basename() + ".views"
	if FileAccess.file_exists(vf):
		views = []
		for line in FileAccess.get_file_as_string(vf).split("\n"):
			var t := line.strip_edges().split(" ", false)
			if t.size() >= 6 and not t[0].begins_with("#"):
				views.append([t[0], Vector3(float(t[1]), float(t[2]), float(t[3])), float(t[4]), float(t[5])])
	for v in views:
		p.global_position = v[1]
		p.velocity = Vector3.ZERO
		p.yaw = deg_to_rad(v[2])
		p.pitch = deg_to_rad(v[3])
		p.reset_physics_interpolation()
		for k in 20:
			await get_tree().physics_frame
			p.global_position = v[1]
			p.velocity = Vector3.ZERO
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png("%s/%s.png" % [dir, v[0]])
	get_tree().quit()
