extends Node
## Dev: prints FPS and render stats for a few seconds (vsync off), then quits.
## godot --path . -- --level levels/arena_01.level --mute --dev-script res://scripts/dev/fps_probe.gd
var _t := 0.0
var _n := 0
func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
func _process(delta: float) -> void:
	_t += delta
	if _t >= 1.0:
		_t = 0.0
		_n += 1
		print("FPS %d  frame %.2f ms  process %.2f ms  physics %.2f ms  draws %d  objects %d  nodes %d" % [
			Engine.get_frames_per_second(), 1000.0 / maxf(1, Engine.get_frames_per_second()),
			Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
			Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
		if _n >= 6:
			get_tree().quit()
