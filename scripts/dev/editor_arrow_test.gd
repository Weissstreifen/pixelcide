extends Node
## Dev: arrow keys move the selected object (a model) and the keyboard focus stays where it is (it used to
## jump from control to control).
## godot --path . -- --edit levels/movement_lab.level --mute --dev-script res://scripts/dev/editor_arrow_test.gd
func _ready() -> void:
	_run.call_deferred()

func _key(k: Key, shift := false) -> void:
	var e := InputEventKey.new()
	e.keycode = k
	e.physical_keycode = k
	e.shift_pressed = shift
	e.pressed = true
	Input.parse_input_event(e)
	var up := e.duplicate()
	up.pressed = false
	Input.parse_input_event(up)

func _run() -> void:
	await get_tree().process_frame
	var ed: LevelEditor = get_parent()
	var d := ed.data
	var mi := -1
	for i in d.objects.size():
		if d.objects[i].kind == "model":
			mi = i
			break
	ed.set_tool("object")
	ed.select_object(mi, false)
	ed.view.grab_focus()   # as after a click in the map
	await get_tree().process_frame
	var p0: Vector3 = d.objects[mi].pos
	var f0 := get_viewport().gui_get_focus_owner()
	for k in [KEY_RIGHT, KEY_RIGHT, KEY_DOWN, KEY_LEFT, KEY_UP, KEY_UP]:
		_key(k)
		await get_tree().process_frame
	var f1 := get_viewport().gui_get_focus_owner()
	print("[arrows] model %s moved %s (expect (0.5, 0, -0.5)), focus %s -> %s (same: %s)" % [
		d.objects[mi].file, d.objects[mi].pos - p0, f0.get_class() if f0 else "none", f1.get_class() if f1 else "none", f0 == f1])
	_key(KEY_E)
	await get_tree().process_frame
	print("[arrows] E turned it to yaw %.0f" % d.objects[mi].yaw)
	get_tree().quit()
