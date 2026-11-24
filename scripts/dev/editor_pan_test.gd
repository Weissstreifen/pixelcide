extends Node
## Dev: middle mouse panning in the editor's 3D view stays when the 2D view redraws (it used to snap back).
## godot --path . -- --edit levels/castle.level --mute --dev-script res://scripts/dev/editor_pan_test.gd
func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	await get_tree().process_frame
	await get_tree().process_frame
	var ed: LevelEditor = get_parent()
	var pv: EditorPreview3D = ed.preview
	var before := pv._target
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_MIDDLE
	press.pressed = true
	pv._gui_input(press)
	var move := InputEventMouseMotion.new()
	move.relative = Vector2(-200, 80)
	pv._gui_input(move)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_MIDDLE
	pv._gui_input(release)
	var panned := pv._target
	# the 2D view redraws (hover, edits): it calls follow()
	ed.view.queue_redraw()
	await get_tree().process_frame
	await get_tree().process_frame
	var after := pv._target
	print("[pantest] moved %.2f m by the drag, %.3f m off after the 2D redraw (0 = stays)" % [
		before.distance_to(panned), panned.distance_to(after)])
	get_tree().quit()
