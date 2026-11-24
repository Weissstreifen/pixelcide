class_name BlockySky
extends RefCounted
## The sky of every map: a stepped gradient, a square pixel sun where the directional light comes from, and
## blocky clouds drifting on a plane overhead (snapped to a grid, a darker underside, thinning toward the
## horizon). All in one sky shader; the colors and sizes are uniforms.

const HORIZON := Color("9fd3ff")
const TOP := Color("2a59c9")

const SHADER_CODE := """
shader_type sky;
render_mode use_debanding;

uniform vec3 top_color : source_color = vec3(0.165, 0.349, 0.788);
uniform vec3 horizon_color : source_color = vec3(0.624, 0.827, 1.0);
uniform vec3 bottom_color : source_color = vec3(0.161, 0.212, 0.435);
uniform float bands = 14.0;                  // steps in the gradient (pixel look)
uniform vec3 sun_color : source_color = vec3(1.0, 0.96, 0.72);
uniform vec3 sun_rim : source_color = vec3(1.0, 0.75, 0.25);
uniform float sun_size = 0.1;                // half width of the square sun (tangent units)
uniform float sun_pixel = 0.0125;            // one sun pixel
uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform vec3 cloud_shade : source_color = vec3(0.78, 0.84, 0.95);
uniform float cloud_cover = 0.42;            // 0 none .. 1 overcast
uniform float cloud_block = 7.0;             // blocks per unit of the cloud plane (bigger = smaller blocks)
uniform vec2 cloud_wind = vec2(0.006, 0.0025);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p *= 2.03;
		a *= 0.5;
	}
	return v;
}

// cloud or not for one block of the cloud plane
float cloud(vec2 cell) {
	return step(1.0 - cloud_cover, fbm(cell * 0.16));
}

void sky() {
	vec3 d = EYEDIR;
	// stepped gradient
	float t = clamp(d.y, -1.0, 1.0);
	float q = floor(abs(t) * bands) / bands;
	vec3 col = t >= 0.0 ? mix(horizon_color, top_color, pow(q, 0.7)) : mix(horizon_color, bottom_color, pow(q, 0.5));

	// sun: a square in the plane facing the light, snapped to sun pixels, with a rim and a faint halo
	if (LIGHT0_ENABLED) {
		vec3 s = normalize(LIGHT0_DIRECTION);
		float dd = dot(d, s);
		if (dd > 0.0) {
			vec3 up = abs(s.y) < 0.99 ? vec3(0.0, 1.0, 0.0) : vec3(1.0, 0.0, 0.0);
			vec3 tx = normalize(cross(up, s));
			vec3 ty = cross(s, tx);
			vec2 p = vec2(dot(d, tx), dot(d, ty)) / dd;
			p = (floor(p / sun_pixel) + 0.5) * sun_pixel;
			float m = max(abs(p.x), abs(p.y));
			if (m < sun_size) {
				col = m < sun_size - sun_pixel * 1.5 ? sun_color : sun_rim;
			} else if (m < sun_size * 1.6) {
				col = mix(col, vec3(1.0), 0.18);   // a faint glow around it
			}
		}
	}

	// clouds: blocks on a plane above, drifting with the wind, thinner toward the horizon
	if (d.y > 0.015) {
		vec2 uv = d.xz / d.y + cloud_wind * TIME;
		vec2 cell = floor(uv * cloud_block);
		float c = cloud(cell);
		if (c > 0.0) {
			// the block toward the sun side lit, the others in shade: a simple two tone look
			float lit = cloud(cell + vec2(0.0, -1.0));
			vec3 cc = mix(cloud_color, cloud_shade, 1.0 - lit);
			float fade = smoothstep(0.015, 0.22, d.y);
			col = mix(col, cc, fade * 0.95);
		}
	}
	COLOR = col;
}
"""

static var _shader: Shader


## Sets `env` up with the blocky sky as its background (lighting stays as the caller set it).
static func apply(env: Environment) -> void:
	if _shader == null:
		_shader = Shader.new()
		_shader.code = SHADER_CODE
	var mat := ShaderMaterial.new()
	mat.shader = _shader
	var sky := Sky.new()
	sky.sky_material = mat
	sky.process_mode = Sky.PROCESS_MODE_REALTIME   # the clouds drift (TIME)
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.fog_sky_affect = 0.0          # the sky stays clear; only the world fades into the haze
	env.fog_light_color = HORIZON.darkened(0.15)
