extends SceneTree
## Dev: Sprite Lab screenshot, then changes a sprite file on disk and checks that the lab picks it up.
## godot --path . --script res://scripts/dev/sprite_lab_shot.gd -- --out DIR --mute
func _initialize() -> void:
	_run.call_deferred()

func _out() -> String:
	var a := OS.get_cmdline_user_args()
	var i := a.find("--out")
	return a[i + 1] if i >= 0 and i + 1 < a.size() else "user://"

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("%s/%s.png" % [_out(), n])

func _run() -> void:
	change_scene_to_file("res://scenes/sprite_lab.tscn")
	await create_timer(1.5).timeout
	await _shot("lab")
	# edit health.png on disk (a copy is restored afterwards)
	var path := ProjectSettings.globalize_path("res://assets/sprites/health.png")
	var orig := FileAccess.get_file_as_bytes(path)
	var img := Image.load_from_file(path)
	img.fill(Color("ff00ff"))
	await create_timer(1.1).timeout   # a new modification time (seconds)
	img.save_png(path)
	await create_timer(1.5).timeout
	await _shot("lab_changed")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_buffer(orig)
	f.close()
	await create_timer(1.5).timeout
	await _shot("lab_restored")
	quit()
