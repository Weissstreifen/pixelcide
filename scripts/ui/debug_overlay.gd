class_name DebugOverlay
extends CanvasLayer
## F2: debug numbers in the top left corner - frame rate and timings, what the renderer draws (and on
## which GPU: "llvmpipe" means software rendering, i.e. a broken graphics driver), your movement state,
## and the connection when online.

var _label: Label
var _t := 0.0
var _worst := 0.0      # slowest frame in the last half second


func _ready() -> void:
	layer = 55
	visible = false
	_label = Label.new()
	_label.position = Vector2(24, 90)
	_label.add_theme_font_size_override("font_size", 15)
	_label.add_theme_constant_override("outline_size", 5)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_color_override("font_color", Color("c2ffb0"))
	add_child(_label)


func _process(delta: float) -> void:
	if not visible:
		return
	_worst = maxf(_worst, delta)
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.5
	var g := Game.instance
	var lines := PackedStringArray()
	var fps := Engine.get_frames_per_second()
	lines.append("FPS %d   frame %.1f ms   worst %.1f ms" % [fps, 1000.0 / maxf(1.0, fps), _worst * 1000.0])
	_worst = 0.0
	lines.append("process %.1f ms   physics %.1f ms (%d Hz)" % [
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Engine.physics_ticks_per_second])
	lines.append("draw calls %d   objects %d   triangles %dk" % [
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
	lines.append("video memory %d MB   nodes %d   static memory %d MB" % [
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576,
		Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
		Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576])
	lines.append("GPU %s (%s)   %s   vsync %s" % [RenderingServer.get_video_adapter_name(),
		RenderingServer.get_video_adapter_api_version(), "ink style" if InkStyle.on else "pixel style",
		["off", "on", "adaptive", "mailbox"][DisplayServer.window_get_vsync_mode()]])
	if g and g.player:
		var f := g.player
		var v := f.velocity
		lines.append("")
		lines.append("pos %.2f %.2f %.2f   yaw %.0f°  pitch %.0f°" % [f.global_position.x, f.global_position.y,
			f.global_position.z, rad_to_deg(f.yaw), rad_to_deg(f.pitch)])
		lines.append("speed %.2f m/s (vertical %.2f)   %s%s%s" % [f.hspeed(), v.y,
			"floor" if f.is_on_floor() else "air", "  duck" if f.ducked else "", "  slide" if f.sliding else ""])
		lines.append("health %d   weapon %s   fighters %d   level %s" % [int(ceil(f.health)), f.weapon,
			g.fighters.size(), g.level.file_path.get_file()])
	if g and g.net and g.net.client:
		var c: NetClient = g.net.client
		lines.append("")
		lines.append("online %s:%d   id %d   ping %s   players %d" % [c.host, c.port, c.my_id,
			("%d ms" % int(c.rtt_ms)) if c.rtt_ms >= 0.0 else "?", g.net.remotes.size() + 1])
	_label.text = "\n".join(lines)
