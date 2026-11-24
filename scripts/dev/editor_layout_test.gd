extends Node
## Dev: the editor layout keeps its size while the status line changes (hovering, scrolling, long object
## hints): the 2D and 3D views must not resize. Prints any size change.
## godot --path . -- --edit levels/castle.level --mute --dev-script res://scripts/dev/editor_layout_test.gd
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var ed: LevelEditor = get_parent()
	var v0 := ed.view.size
	var p0 := ed.preview.size
	var changes := 0
	# short and very long status lines, as hovering / switching tools makes them
	for k in 40:
		ed.view.hover = Vector3i(k * 3, 0, k * 2) if k % 2 == 0 else Vector3i(-9999, 0, 0)
		ed.tool = "object" if k % 3 == 0 else "brush"
		ed.selected_objects.clear()
		if k % 4 == 0:
			ed.selected_objects.append_array([0, 1, 2])
		ed._update_status()
		await get_tree().process_frame
		if ed.view.size != v0 or ed.preview.size != p0:
			changes += 1
	print("[layout] 2D view %s, 3D view %s, size changes: %d (0 = steady), window %s" % [v0, p0, changes, get_viewport().get_visible_rect().size])
	get_tree().quit()
