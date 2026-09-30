shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_always, shadows_disabled;

// The igarapé: blackwater that sees the scene behind and in front of it.
//
//   refraction   the riverbed and anything under the surface, bent by the ripples and filtered by
//                tannin-stained water (red passes, blue is gone within a metre)
//   reflection   screen-space ray march against the depth buffer — trees, lianas, the hunter —
//                falling back to the forest wall and the sky off screen
//   surface      ripples carried downstream by the current (two-phase flow), faster mid-channel,
//                glassy and ruffled patches from the breeze, rings from splashes and strokes
//   foam         a fringe along the banks, churn around splashes

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/world.gdshaderinc"

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform float time = 0.0;
uniform vec4 ripples[4];
uniform vec3 sun_dir = vec3(0.3, 0.6, -0.4);
uniform vec3 sun_color = vec3(3.0, 2.6, 2.1);
uniform vec3 ambient = vec3(0.35, 0.45, 0.55);
uniform vec3 sky_horizon = vec3(0.9, 1.0, 1.1);
uniform vec3 sky_zenith = vec3(0.35, 0.6, 1.1);
uniform vec3 forest_wall = vec3(0.03, 0.05, 0.02);
uniform int ssr_steps = 30;
uniform float step_grow = 1.2;
uniform int debug = 0; // 1 path/depth/fresnel, 2 foam, 3 what is behind

varying vec3 wp;

float river_center_z(float x) { return 62.0 * sin(x / 105.0 + 0.6) + 20.0 * sin(x / 38.0 + 2.1) - 10.0; }

// current along the channel (towards +x), fastest mid-stream
vec2 river_flow(vec2 p) {
	float dz = 62.0 / 105.0 * cos(p.x / 105.0 + 0.6) + 20.0 / 38.0 * cos(p.x / 38.0 + 2.1);
	vec2 t = normalize(vec2(1.0, dz));
	float w = 26.0 + 5.0 * sin(p.x / 57.0 + 1.3);
	float across = abs(p.y - river_center_z(p.x)) / sqrt(1.0 + dz * dz);
	return t * (0.12 + 0.5 * (1.0 - ss(0.0, w * 0.8, across)));
}

// ripples, stretched along the current
float ripple(vec2 p, vec2 along) {
	vec2 across = vec2(-along.y, along.x);
	vec2 q = vec2(dot(p, along) * 0.55, dot(p, across));
	return vnoise(q * 1.3) * 0.5 + vnoise(q * 3.1 + 7.3) * 0.28 + vnoise(q * 7.9 - 3.1) * 0.14 + vnoise(q * 17.0 + 1.7) * 0.08;
}

// two-phase flow: two copies of the ripples slide downstream half a period apart and cross-fade,
// so the pattern moves with the current without ever stretching
float surface_height(vec2 p, vec2 flow, float t) {
	vec2 along = normalize(flow + vec2(1e-4, 0.0));
	float period = 3.0;
	float ph0 = fract(t / period);
	float ph1 = fract(t / period + 0.5);
	float w0 = 1.0 - abs(ph0 * 2.0 - 1.0);
	float h0 = ripple(p - flow * ph0 * period * 2.5, along);
	float h1 = ripple(p - flow * ph1 * period * 2.5 + vec2(13.1, 5.7), along);
	return mix(h1, h0, w0);
}

vec2 rings(vec2 p) {
	float h = 0.0;
	float foam = 0.0;
	for (int i = 0; i < 4; i++) {
		vec4 r = ripples[i];
		float age = time - r.z;
		if (age <= 0.0 || age > 9.0 || r.w <= 0.0) continue;
		float d = distance(p, r.xy);
		float front = age * 2.4;
		float width = 0.35 + age * 0.35;
		float env = exp(-(d - front) * (d - front) / (2.0 * width * width)) * exp(-age * 0.45) * r.w;
		h += env * sin((d - front) * 6.0) * 0.5;
		foam += r.w * ss(1.0 + age * 0.8, 0.0, d) * exp(-age * 0.5) * (0.6 + 0.4 * vnoise(p * 3.0 + age));
		foam += env * 0.6;
	}
	return vec2(h, foam);
}

float d_ggx(float noh, float r) {
	float a = r * r;
	float d = noh * noh * (a - 1.0) + 1.0;
	return a / (PI * d * d);
}

vec3 view_at(vec2 uv, mat4 inv_proj) {
	float z = texture(depth_tex, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	// OpenGL (the web): depth runs -1..1 in clip space
	vec4 v = inv_proj * vec4(vec3(uv, z) * 2.0 - 1.0, 1.0);
#else
	vec4 v = inv_proj * vec4(uv * 2.0 - 1.0, z, 1.0);
#endif
	return v.xyz / v.w;
}

vec3 project(vec3 q, mat4 proj) {
	vec4 c = proj * vec4(q, 1.0);
	if (c.w <= 0.01) return vec3(-1.0);
	return vec3(c.xy / c.w * 0.5 + 0.5, c.w);
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 cam = CAMERA_POSITION_WORLD;
	float wd = length(VERTEX);
	float t = time;
	vec3 v = normalize(cam - wp);
	vec2 flow = river_flow(wp.xz);

	// --- surface normal (world space) ---
	float calm = ss(0.3, 0.75, vnoise(wp.xz * 0.025 + vec2(t * 0.03, -t * 0.02)));
	// mostly glassy: the forest mirrors in it; the breeze ruffles patches
	float amp = mix(0.025, 0.1, calm) * ss(160.0, 6.0, wd) + 0.008;
	float e = 0.06;
	float h0 = surface_height(wp.xz, flow, t);
	float hx = surface_height(wp.xz + vec2(e, 0.0), flow, t);
	float hz = surface_height(wp.xz + vec2(0.0, e), flow, t);
	vec2 rg = rings(wp.xz);
	float rx = rings(wp.xz + vec2(0.05, 0.0)).x - rg.x;
	float rz = rings(wp.xz + vec2(0.0, 0.05)).x - rg.x;
	vec3 n = normalize(vec3((h0 - hx) / e * amp - rx * 18.0, 1.0, (h0 - hz) / e * amp - rz * 18.0));
	vec3 nv = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	// --- refraction through tannin water ---
	vec2 uv = SCREEN_UV;
	float scene_d = length(view_at(uv, INV_PROJECTION_MATRIX));
	float thick0 = max(scene_d - wd, 0.0);
	vec2 ruv = uv + n.xz * 0.045 * clamp(thick0, 0.0, 1.0) * clamp(12.0 / wd, 0.15, 1.0);
	float rd = length(view_at(ruv, INV_PROJECTION_MATRIX));
	if (rd < wd) {
		ruv = uv;
		rd = scene_d;
	}
	vec3 behind = textureLod(screen_tex, ruv, 0.0).rgb;
	float path = min(max(rd - wd, 0.0), 40.0);
	// Rio Negro: humic acids swallow blue first, then green; about a metre of visibility
	vec3 sigma = vec3(2.3, 3.6, 5.2);
	vec3 T = exp(-sigma * path);
	float vis = sky_visibility(wp + vec3(0.0, 14.0, 0.0));
	vec3 light = sun_color * max(sun_dir.y, 0.05) * 0.4 * vis + ambient * vis;
	vec3 inscatter = vec3(0.045, 0.02, 0.006) * light * (1.0 - T);
	vec3 refracted = behind * T + inscatter;
	// the depth of water under this point (for the bank foam)
	float depth = max(rd - wd, 0.0) * max(v.y, 0.05);

	// --- reflection ---
	vec3 r = reflect(-v, n);
	vec3 rr = normalize(vec3(r.x, max(r.y, 0.01), r.z));
	vec3 sky = mix(sky_horizon, sky_zenith, ss(0.0, 0.6, rr.y));
	// off screen, low rays meet the wall of forest on the far bank
	vec3 refl = mix(forest_wall, sky, ss(0.12, 0.55, rr.y) * mix(0.4, 1.0, vis));
	// screen-space ray march in view space — only where the surface reflects enough to see it
	float fres = 0.02 + 0.98 * pow(1.0 - max(dot(n, v), 0.0), 5.0);
	vec3 p0 = VERTEX + nv * 0.02;
	vec3 rv = normalize((VIEW_MATRIX * vec4(rr, 0.0)).xyz);
	float jitter = fract(52.9829189 * fract(dot(FRAGCOORD.xy, vec2(0.06711056, 0.00583715))));
	float tt = 0.35 + jitter * 0.3;
	float prev = 0.0;
	int steps = fres > 0.06 ? ssr_steps : 0;
	// a ray that escapes to the sky: the sky itself is on screen more often than not
	vec3 inf = project(p0 + rv * 4000.0, PROJECTION_MATRIX);
	if (inf.z > 0.0 && inf.x > 0.0 && inf.y > 0.0 && inf.x < 1.0 && inf.y < 1.0 && length(view_at(inf.xy, INV_PROJECTION_MATRIX)) > 1500.0) {
		float edge = ss(0.0, 0.08, min(min(inf.x, 1.0 - inf.x), min(inf.y, 1.0 - inf.y)));
		refl = mix(refl, textureLod(screen_tex, inf.xy, 0.0).rgb, edge * ss(0.02, 0.1, rr.y));
	}
	for (int i = 0; i < steps; i++) {
		vec3 q = p0 + rv * tt;
		vec3 s = project(q, PROJECTION_MATRIX);
		if (s.z < 0.0 || s.x < 0.0 || s.y < 0.0 || s.x > 1.0 || s.y > 1.0) break;
		float sd = length(view_at(s.xy, INV_PROJECTION_MATRIX));
		float qd = length(q);
		if (qd > sd + 0.05 && qd < sd + max(1.2, tt * 0.2) && sd < 5000.0) {
			float a = prev;
			float b = tt;
			for (int k = 0; k < 4; k++) {
				float m = (a + b) * 0.5;
				vec3 qm = p0 + rv * m;
				vec3 sm = project(qm, PROJECTION_MATRIX);
				if (length(qm) > length(view_at(sm.xy, INV_PROJECTION_MATRIX)) + 0.05) b = m; else a = m;
			}
			vec3 hit = project(p0 + rv * b, PROJECTION_MATRIX);
			float edge = ss(0.0, 0.08, min(min(hit.x, 1.0 - hit.x), min(hit.y, 1.0 - hit.y)));
			float fade = edge * ss(90.0, 35.0, b);
			refl = mix(refl, textureLod(screen_tex, hit.xy, 0.0).rgb, fade);
			break;
		}
		prev = tt;
		tt = tt * step_grow + 0.12;
	}
	vec3 c = mix(refracted, refl, fres);

	// --- sun glint ---
	vec3 hv = normalize(sun_dir + v);
	float rough = mix(0.07, 0.16, calm);
	c += d_ggx(max(dot(n, hv), 0.0), rough) * 0.012 * sun_color * vis * (0.2 + fres);

	// --- foam: a thin fringe where the water laps the bank, drifting with the current,
	// and churn around splashes ---
	vec2 fp = wp.xz - flow * t * 1.5;
	float cells = vnoise(fp * 2.2) * 0.6 + vnoise(fp * 6.5 + 3.0) * 0.4;
	float foam = ss(0.3, 0.04, depth) * ss(0.55, 0.75, cells) * 0.45;
	foam += clamp(rg.y, 0.0, 1.0) * ss(0.3, 0.6, vnoise(wp.xz * 6.0 + t * 0.5) + rg.y * 0.3) * 0.6;
	foam = clamp(foam, 0.0, 1.0) * ss(0.0, 0.08, depth);
	// bubbles are bright but thin: tea-coloured more than white
	c = mix(c, vec3(0.62, 0.55, 0.42) * light * 0.35, foam * 0.7);

	ALBEDO = c;
	if (debug == 1) ALBEDO = vec3(path / 5.0, depth / 3.0, fres);
	if (debug == 2) ALBEDO = vec3(foam, clamp(rg.y, 0.0, 1.0), 0.0);
	if (debug == 3) ALBEDO = behind;
	ALPHA = 1.0;
}
