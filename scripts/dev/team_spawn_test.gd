extends Node
## Dev: team spawns. The editor places "Spawn team 1 / 2", they survive save + load (`spawn x y z yaw team`),
## and the game picks spawns by squad: free for all every spawn, team 1 / 2 only their own.
## godot --path . -- --edit levels/castle.level --mute --dev-script res://scripts/dev/team_spawn_test.gd [--out DIR]
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	var ed: LevelEditor = get_parent()
	var d := ed.data
	ed.set_layer(1)
	for kind in ["spawn:1", "spawn:2", "spawn"]:
		ed.object_kind = kind
		ed.place_object(Vector2(2.0 + d.objects.size() % 7, 3.0))
	var placed := d.objects.slice(d.objects.size() - 3)
	if Game._arg_value("--out") != "":   # a screenshot of the markers (green any, red 1, blue 2)
		ed.view.zoom = 60.0
		var c := Vector2(placed[1].pos.x, placed[1].pos.z)   # the middle one
		ed.view.pan = ed.view.size * 0.5 - (c - Vector2(d.origin.x, d.origin.z)) * ed.view.zoom
		ed.view.queue_redraw()
		await get_tree().process_frame
		RenderingServer.force_draw()
		get_viewport().get_texture().get_image().save_png(Game._arg_value("--out") + "/team_spawns.png")
	print("[teamspawn] placed teams %s" % [placed.map(func(o: Dictionary) -> int: return o.team)])
	var text := d.to_text()
	var lines := Array(text.split("\n")).filter(func(l: String) -> bool: return l.begins_with("spawn "))
	print("[teamspawn] saved: %s" % [lines.slice(lines.size() - 3)])
	var back := LevelData.parse(text)
	var teams := back.objects_of("spawn").map(func(o: Dictionary) -> int: return o.team)
	print("[teamspawn] reloaded teams (last 3): %s" % [teams.slice(teams.size() - 3)])
	# spawn picking on a level with two team spawns
	var lb := LevelBuilder.new()
	lb.spawns = [[Vector3(0, 0, 0), 0.0, 0], [Vector3(10, 0, 0), 0.0, 1], [Vector3(20, 0, 0), 0.0, 2]]
	var g := Game.new()
	g.level = lb
	var pick := func(squad: int) -> Array: return g.spawns_for(squad).map(func(s: Array) -> float: return s[0].x)
	print("[teamspawn] free for all: %s   team 1: %s   team 2: %s" % [pick.call(0), pick.call(1), pick.call(2)])
	lb.spawns = [[Vector3(0, 0, 0), 0.0, 0], [Vector3(10, 0, 0), 0.0, 0]]
	print("[teamspawn] no team spawns, team 1 gets: %s" % [pick.call(1)])
	g.free()
	lb.free()
	get_tree().quit()
