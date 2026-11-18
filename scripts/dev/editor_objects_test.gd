extends Node
## Dev: the editor's object handling for assembling a map from Blockbench parts.
## godot --headless --path . -- --edit levels/movement_lab.level --mute --dev-script res://scripts/dev/editor_objects_test.gd
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	var ed: LevelEditor = get_parent()
	var d := ed.data
	var n0 := d.objects.size()
	ed.set_layer(2)
	ed.object_kind = "model:example_arch.bbmodel"
	ed.place_object(Vector2(0.2, 0.2))
	ed.object_kind = "model:slit_wall.bbmodel"
	ed.place_object(Vector2(4.0, 0.0))
	var a: int = d.objects.size() - 2
	var b: int = d.objects.size() - 1
	var pa: Vector3 = d.objects[a].pos
	var pb: Vector3 = d.objects[b].pos
	print("[edtest] placed at %s and %s" % [pa, pb])
	ed.selected_objects = [a, b]
	ed.move_object_to(a, Vector2(pa.x + 2.2, pa.z + 1.0))
	print("[edtest] dragged both: %s %s (both +2 / +1)" % [d.objects[a].pos - pa, d.objects[b].pos - pb])
	ed.nudge_selected(Vector3(0, d.cell_h, 0))
	print("[edtest] raised one layer: y %.2f %.2f" % [d.objects[a].pos.y, d.objects[b].pos.y])
	ed.rotate_selected(90.0)
	print("[edtest] turned 90: yaws %.0f %.0f, positions %s %s" % [d.objects[a].yaw, d.objects[b].yaw, d.objects[a].pos, d.objects[b].pos])
	ed.duplicate_objects()
	print("[edtest] duplicated: %d objects more, selection %s" % [d.objects.size() - n0, ed.selected_objects])
	ed.copy_objects()
	ed.paste_objects(Vector2(-10, -10))
	print("[edtest] pasted: first at %s, %d objects more" % [d.objects[ed.selected_objects[0]].pos, d.objects.size() - n0])
	for k in 6:
		ed.undo()
	print("[edtest] after 6 undos: %d objects more (want 0)" % (d.objects.size() - n0))
	get_tree().quit()
