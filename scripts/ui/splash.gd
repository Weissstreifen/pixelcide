class_name Splash
extends Node
## The splash at start: the Weissstreifen logo fades in on the title screen's sky, a pixel-sharp shine sweeps
## across it again and again, and a loading bar fills under it while the title screen's map is built and made
## ready (MenuBackdrop.prepare). Then the logo goes, then the sky, and the menu (which took the map over) shows.
## Command line runs (--level, --edit, tests, bots) skip it.

const MENU := "res://scenes/menu.tscn"
const LOGO_SCALE := 3.0          # the logo is 102 px pixel art
const MIN_TIME := 1.6            # seconds the logo shows at least
const SKIP_ARGS := ["--level", "--connect", "--soak", "--autoshot", "--bake-nav", "--edit", "--sprites", "--net-bot"]

const SHINE_SHADER := """
shader_type canvas_item;
uniform float progress = -0.5;   // where the shine band is (along the diagonal, 0..1 crosses the logo)
uniform float width = 0.16;
void fragment() {
	// snap to the logo's own pixels: the shine moves in whole art pixels
	vec2 px = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 uv = (floor(UV * px) + 0.5) / px;
	vec4 c = texture(TEXTURE, uv);
	float d = abs((uv.x * 0.75 + uv.y * 0.25) * 1.0 - progress);
	float band = d < width * 0.35 ? 0.85 : (d < width ? 0.45 : 0.0);
	c.rgb = mix(c.rgb, vec3(1.0), band * c.a);
	COLOR = c;
}
"""

var _layer: CanvasLayer
var _root: Control
var _logo: TextureRect
var _mat: ShaderMaterial
var _cam: Camera3D
var _bar: Control
var _shine: Tween
var _target := 0.0                # loading progress 0..1
var _shown := 0.0                 # the bar follows it smoothly


func _process(delta: float) -> void:
	if _cam:
		_cam.rotation_degrees.y += 1.5 * delta   # the sky turns slowly behind the logo
	if _bar:
		_shown = move_toward(_shown, _target, delta * 1.6)
		_bar.queue_redraw()


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		for skip in SKIP_ARGS:
			if a == skip or a.begins_with(skip + "="):
				get_tree().change_scene_to_file.call_deferred(MENU)   # the menu sends these runs where they go
				return
	_layer = CanvasLayer.new()
	_layer.layer = 100   # over the menu while it is built underneath
	add_child(_layer)
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
	_layer.add_child(_root)
	# behind the logo: the title screen's sky (its own little 3D world, so the menu building underneath
	# doesn't mix in), turning slowly
	var view := SubViewportContainer.new()
	view.stretch = true
	view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(view)
	var sv := SubViewport.new()
	sv.own_world_3d = true
	view.add_child(sv)
	Game.add_environment(sv)
	_cam = Camera3D.new()
	_cam.fov = 75.0
	_cam.rotation_degrees = Vector3(14, 35, 0)   # away from the sun, a little up: the gradient and some clouds
	sv.add_child(_cam)
	_cam.current = true
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(center)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	center.add_child(box)
	_logo = TextureRect.new()
	_logo.texture = load("res://assets/ui/logo.png")
	_logo.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.custom_minimum_size = _logo.texture.get_size() * LOGO_SCALE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.size_flags_horizontal = Control.SIZE_SHRINK_CENTER   # not as wide as the name below it
	var shader := Shader.new()
	shader.code = SHINE_SHADER
	_mat = ShaderMaterial.new()
	_mat.shader = shader
	_logo.material = _mat
	box.add_child(_logo)
	# the loading bar under the logo: the title screen's map being built and made ready
	_bar = Control.new()
	_bar.custom_minimum_size = Vector2(_logo.custom_minimum_size.x, 12)
	_bar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_bar.draw.connect(_draw_bar)
	box.add_child(_bar)
	box.modulate.a = 0.0
	ResourceLoader.load_threaded_request(MENU)
	_run.call_deferred(box)


func _draw_bar() -> void:
	var r := Rect2(Vector2.ZERO, _bar.size)
	_bar.draw_rect(r, UiStyle.OUTLINE)
	var inner := r.grow(-UiStyle.PX)
	_bar.draw_rect(inner, UiStyle.PANEL_LO)
	_bar.draw_rect(Rect2(inner.position, Vector2(floorf(inner.size.x * _shown / UiStyle.PX) * UiStyle.PX, inner.size.y)), UiStyle.ACCENT)


func _run(box: Control) -> void:
	var t0 := Time.get_ticks_msec()
	var fade := create_tween()
	fade.tween_property(box, "modulate:a", 1.0, 0.35)
	# the shine sweeps over the logo again and again while it loads
	_shine = create_tween().set_loops()
	_shine.tween_interval(0.25)
	_shine.tween_method(func(p: float) -> void: _mat.set_shader_parameter("progress", p), -0.3, 1.3, 0.9) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_shine.tween_interval(0.6)
	await fade.finished
	# the title screen's map: built here, a chunk per frame, then looked at from all around (so its materials
	# are ready on the graphics card); the menu takes it over when it starts
	var backdrop := MenuBackdrop.new()
	backdrop.deferred = true
	get_tree().root.add_child(backdrop)
	await backdrop.prepare(func(p: float) -> void: _target = p * 0.95)
	while ResourceLoader.load_threaded_get_status(MENU) == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		await get_tree().process_frame
	var scene: PackedScene = ResourceLoader.load_threaded_get(MENU)
	var menu := scene.instantiate()
	get_tree().root.add_child(menu)
	get_tree().current_scene = menu   # (the splash still covers it and takes the clicks until it is gone)
	_target = 1.0
	while _shown < 0.999 or (Time.get_ticks_msec() - t0) / 1000.0 < MIN_TIME:
		await get_tree().process_frame
	# first the logo and the bar go, then the sky: the logo never stands over the menu
	_shine.kill()
	var out := create_tween()
	out.tween_property(box, "modulate:a", 0.0, 0.25)
	out.tween_property(_root, "modulate:a", 0.0, 0.35)
	await out.finished
	print_verbose("[splash] gone after %.2f s" % ((Time.get_ticks_msec() - t0) / 1000.0))
	queue_free()
