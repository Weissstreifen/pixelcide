class_name InkStyle
## The second art style (F8): everything is drawn with ink on old paper, the players are drawings cut out
## of paper (rounded outline, white paper margin, boiling ink lines). Only the look changes: hit tests,
## collision and the netcode are the same in both styles.
##
## Two parts, both switched by the global shader uniform `ink_style` (project.godot [shader_globals]):
##  - PaperBody's shader draws the characters as cutouts,
##  - a full-screen pass (make_pass) turns the 3D view into the drawing: paper color and grain, ink
##    outlines from depth (silhouettes and creases) and color edges, cross-hatching in the shadows.
## The choice is remembered in user://settings.cfg.

const CFG := "user://settings.cfg"

const PASS_CODE := """
shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;
uniform vec3 paper : source_color = vec3(0.95, 0.90, 0.78);
uniform vec3 ink : source_color = vec3(0.12, 0.09, 0.08);

void vertex() {
	POSITION = vec4(VERTEX.xy * 2.0, 0.0, 1.0);   // a 1x1 quad covering the whole screen
}
float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p); vec2 f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x), mix(hash(i + vec2(0, 1)), hash(i + vec2(1, 1)), f.x), f.y);
}
// 1 / view distance: linear across flat surfaces on screen, so its 2nd derivative only shows edges
float inv_depth(vec2 uv, mat4 inv_proj) {
	float d = texture(depth_tex, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(uv * 2.0 - 1.0, d * 2.0 - 1.0);
#else
	vec3 ndc = vec3(uv * 2.0 - 1.0, d);
#endif
	vec4 v = inv_proj * vec4(ndc, 1.0);
	return 1.0 / max(0.001, -v.z / v.w);
}
float lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }

void fragment() {
	vec2 res = VIEWPORT_SIZE;
	float s = res.y / 720.0;                    // line widths scale with the resolution
	vec2 frag = FRAGCOORD.xy / s;
	float boil = floor(TIME * 7.0);             // hand-drawn frames: the lines move 7 times a second
	vec2 j = (vec2(vnoise(frag * 0.05 + boil * 3.1), vnoise(frag * 0.05 + boil * 5.7 + 9.0)) - 0.5) * 2.2 * s / res;
	vec2 uv = SCREEN_UV + j;
	vec2 o = vec2(1.3 * s) / res;

	// ink edges from depth
	float z = inv_depth(uv, INV_PROJECTION_MATRIX);
	float zl = inv_depth(uv - vec2(o.x, 0), INV_PROJECTION_MATRIX), zr = inv_depth(uv + vec2(o.x, 0), INV_PROJECTION_MATRIX);
	float zd = inv_depth(uv - vec2(0, o.y), INV_PROJECTION_MATRIX), zu = inv_depth(uv + vec2(0, o.y), INV_PROJECTION_MATRIX);
	float lap = (abs(zl + zr - 2.0 * z) + abs(zd + zu - 2.0 * z)) / max(z, 1e-4);
	float edge = smoothstep(0.03, 0.09, lap);
	// and from color (texture detail gets thinner, lighter lines)
	vec3 c = texture(screen_tex, uv).rgb;
	float cl = lum(c);
	float gx = lum(texture(screen_tex, uv + vec2(o.x, 0)).rgb) - lum(texture(screen_tex, uv - vec2(o.x, 0)).rgb);
	float gy = lum(texture(screen_tex, uv + vec2(0, o.y)).rgb) - lum(texture(screen_tex, uv - vec2(0, o.y)).rgb);
	edge = max(edge, smoothstep(0.22, 0.45, length(vec2(gx, gy))) * 0.6);
	bool sky = z < 0.0025;                      // nothing there (farther than 400 m)
	if (sky) edge = 0.0;

	// paper with grain and fibers
	float grain = vnoise(frag * 0.9) * 0.5 + vnoise(frag * 0.23) * 0.35 + vnoise(vec2(frag.x * 0.04, frag.y * 1.3)) * 0.15;
	vec3 pap = paper * (0.93 + 0.1 * grain);
	// the scene as a watercolor wash on that paper: less saturated, lighter, multiplied onto the paper
	vec3 wash = mix(vec3(cl), c, 0.7);
	vec3 col = pap * clamp(0.28 + wash * 0.95, 0.0, 1.0);
	if (sky) col = mix(pap, pap * (0.75 + c * 0.35), 0.35);

	// cross-hatching in the dark parts (the stroke direction boils a little too)
	float hl = cl + (grain - 0.5) * 0.08;
	float h1 = abs(fract((frag.x + frag.y + boil * 1.7) / 7.0) - 0.5);
	float h2 = abs(fract((frag.x - frag.y + boil * 2.3) / 7.0) - 0.5);
	float hatch = 0.0;
	if (!sky) {
		hatch = max(hatch, (1.0 - smoothstep(0.06, 0.14, h1)) * (1.0 - smoothstep(0.2, 0.34, hl)) * 0.55);
		hatch = max(hatch, (1.0 - smoothstep(0.06, 0.14, h2)) * (1.0 - smoothstep(0.08, 0.18, hl)) * 0.6);
	}
	col = mix(col, ink, hatch);
	col = mix(col, ink, edge * 0.92);

	// darker, burnt paper toward the corners
	vec2 v = SCREEN_UV - 0.5;
	col *= 1.0 - 0.45 * pow(clamp(length(v) * 1.35, 0.0, 1.0), 3.0);
	ALBEDO = col;
}
"""

## The view model (the weapon at the bottom of the screen) gets an ink outline too.
const VM_CODE := """
shader_type canvas_item;
global uniform float ink_style;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	if (ink_style > 0.5 && c.a > 0.5) {
		vec2 t = TEXTURE_PIXEL_SIZE;
		vec2 f = fract(UV / t);
		float w = 0.22;
		bool e = (f.x < w && texture(TEXTURE, UV - vec2(t.x, 0)).a < 0.5) || (f.x > 1.0 - w && texture(TEXTURE, UV + vec2(t.x, 0)).a < 0.5)
			|| (f.y < w && texture(TEXTURE, UV - vec2(0, t.y)).a < 0.5) || (f.y > 1.0 - w && texture(TEXTURE, UV + vec2(0, t.y)).a < 0.5);
		c.rgb = e ? vec3(0.1, 0.08, 0.08) : mix(vec3(dot(c.rgb, vec3(0.3, 0.59, 0.11))), c.rgb, 0.75) * vec3(1.0, 0.96, 0.86);
	}
	COLOR = c;
}
"""

static var on := false
static var _passes: Array[MeshInstance3D] = []


## Reads the saved choice and sets the shader global (call once at start).
static func init() -> void:
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	_apply(bool(cfg.get_value("video", "ink_style", false)))


static func toggle() -> void:
	set_on(not on)


static func set_on(v: bool) -> void:
	_apply(v)
	var cfg := ConfigFile.new()
	cfg.load(CFG)
	cfg.set_value("video", "ink_style", v)
	cfg.save(CFG)


static func _apply(v: bool) -> void:
	on = v
	RenderingServer.global_shader_parameter_set("ink_style", 1.0 if v else 0.0)
	for p in _passes:
		if is_instance_valid(p):
			p.visible = v


## The full-screen pass for a 3D scene (add it anywhere in the world; it is never culled).
static func make_pass() -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "InkPass"
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	mi.mesh = q
	var sh := Shader.new()
	sh.code = PASS_CODE
	var m := ShaderMaterial.new()
	m.shader = sh
	m.render_priority = -128   # first of the transparent things: effects drawn after it stay on top
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 16384.0
	mi.ignore_occlusion_culling = true
	mi.layers = 0xFFFFF
	mi.visible = on
	_passes.append(mi)
	return mi


static func vm_material() -> ShaderMaterial:
	var sh := Shader.new()
	sh.code = VM_CODE
	var m := ShaderMaterial.new()
	m.shader = sh
	return m
