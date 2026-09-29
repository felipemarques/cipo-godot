shader_type canvas_item;
render_mode blend_disabled;

// Procedural foliage atlas, drawn once into a viewport at load: four tiles side by side
//   0  broadleaf twig (canopy trees)      1  açaí palm frond (whole frond, tip at the top)
//   2  fern frond                          3  large heart-shaped understorey leaf (taioba)

#include "res://shaders/noise.gdshaderinc"

const float TILES = 4.0;

// leaf with its base at the origin pointing along +x; returns (coverage, across, along, edge)
vec4 leaf_shape(vec2 q, float len, float wid) {
	float t = q.x / len;
	if (t < 0.0 || t > 1.0) return vec4(0.0);
	float w = wid * pow(sin(3.14159 * pow(t, 0.8)), 0.75);
	float d = abs(q.y) - w;
	return vec4(ss(0.004, -0.004, d), q.y / max(w, 1e-4), t, clamp(-d / max(wid * 0.3, 1e-4), 0.0, 1.0));
}

mat2 rot2(float a) { return mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))); }

vec3 leaf_color(vec4 l, float seed, vec3 base) {
	float vein = ss(0.06, 0.0, abs(l.y)) * 0.5;
	float lateral = ss(0.9, 1.0, sin((l.z * 18.0 - abs(l.y) * 3.0) * 3.14159)) * 0.12 * (1.0 - abs(l.y));
	vec3 c = base * (0.8 + 0.4 * seed);
	c = mix(c, c * 0.65, 1.0 - l.w);
	return c + vec3(0.08, 0.1, 0.03) * (vein + lateral);
}

vec4 twig(vec2 uv) {
	// a branchlet of broad, glossy, simple leaves fanning out from a short stem
	vec2 p = vec2(uv.x - 0.5, 1.0 - uv.y);
	vec3 col = vec3(0.0);
	float a = 0.0;
	float stem_w = 0.01 * (1.2 - p.y * 2.0);
	if (abs(p.x) < stem_w && p.y < 0.42 && p.y > 0.02) { col = vec3(0.14, 0.1, 0.05); a = 1.0; }
	for (int i = 0; i < 7; i++) {
		float fi = float(i);
		float y0 = 0.1 + fi * 0.05;
		float spread = (fi / 6.0 - 0.5) * 2.0;
		float ang = 1.5708 + spread * 1.05 + sin(fi * 7.3) * 0.12;
		vec2 q = rot2(-ang) * (p - vec2(0.0, y0));
		float len = 0.52 - abs(spread) * 0.1;
		// slight curl of the blade
		vec2 qq = vec2(q.x, q.y - 0.05 * sin(q.x / len * 3.14159) * sign(spread + 0.01));
		vec4 l = leaf_shape(qq, len, len * 0.27);
		if (l.x > 0.01) {
			float s = hash21(vec2(fi, 3.0));
			col = mix(col, leaf_color(l, s, vec3(0.045, 0.13, 0.028)), l.x);
			a = max(a, l.x);
		}
	}
	return vec4(col, a);
}

vec4 palm(vec2 uv) {
	// rachis runs up the middle; tip at the top, leaflets droop outwards
	float v = 1.0 - uv.y;
	float x = uv.x - 0.5;
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (abs(x) < 0.012 * (1.2 - v) && v > 0.02 && v < 0.98) { col = vec3(0.22, 0.24, 0.10); a = 1.0; }
	float N = 38.0;
	float ax = abs(x);
	float env = sin(3.14159 * clamp(v * 1.02, 0.0, 1.0));
	float len_l = 0.46 * pow(env, 0.6) + 0.03;
	for (int k = -1; k <= 1; k++) {
		float droop = ax * 0.55 + ax * ax * 0.9;
		float idx = floor((v + droop) * N) + float(k);
		float y0 = (idx + 0.5) / N;
		float yl = y0 - droop;
		float t = ax / len_l;
		if (t < 1.0 && y0 > 0.02 && y0 < 0.99) {
			float w = 0.010 * sin(3.14159 * pow(t, 0.6)) + 0.002;
			float d = abs(v - yl) - w;
			float c = ss(0.003, -0.002, d);
			if (c > 0.0) {
				float s = hash21(vec2(idx, sign(x)));
				vec3 lc = vec3(0.06, 0.16, 0.035) * (0.75 + 0.5 * s) * (0.8 + 0.3 * t);
				col = mix(col, lc, c);
				a = max(a, c);
			}
		}
	}
	return vec4(col, a);
}

vec4 fern(vec2 uv) {
	float v = 1.0 - uv.y;
	float x = uv.x - 0.5;
	vec3 col = vec3(0.0);
	float a = 0.0;
	if (abs(x) < 0.008 * (1.1 - v) && v < 0.97) { col = vec3(0.12, 0.16, 0.05); a = 1.0; }
	float N = 22.0;
	float env = pow(sin(3.14159 * clamp(v * 0.95 + 0.05, 0.0, 1.0)), 0.8);
	float ax = abs(x);
	for (int k = -1; k <= 1; k++) {
		float rise = ax * 0.35;
		float idx = floor((v - rise) * N) + float(k);
		float y0 = (idx + 0.5) / N;
		float len = 0.44 * env * (1.0 - y0 * 0.5);
		float t = ax / max(len, 1e-3);
		if (t < 1.0 && y0 > 0.0 && y0 < 0.97) {
			// pinna made of little lobes
			float lobe = 0.5 + 0.5 * cos(t * 3.14159 * 9.0);
			float w = (0.014 + 0.006 * lobe) * (1.0 - t * 0.8);
			float d = abs(v - (y0 + rise)) - w;
			float c = ss(0.003, -0.002, d);
			if (c > 0.0) {
				vec3 lc = vec3(0.07, 0.19, 0.03) * (0.8 + 0.4 * hash21(vec2(idx, 7.0))) * (1.0 - 0.3 * t);
				col = mix(col, lc, c);
				a = max(a, c);
			}
		}
	}
	return vec4(col, a);
}

vec4 heart(vec2 uv) {
	// tip at the top, heart-shaped base at the bottom where the petiole attaches
	vec2 p = vec2(uv.x - 0.5, 1.0 - uv.y);
	float t = clamp((0.97 - p.y) / 0.9, 0.0, 1.0);
	float w = 0.46 * pow(sin(3.14159 * pow(t, 0.62)), 0.8);
	float notch = ss(0.85, 1.0, t) * ss(0.12, 0.0, abs(p.x)) * 0.2;
	bool inside = abs(p.x) < w && p.y > 0.07 + notch && p.y < 0.97;
	float edge = clamp((w - abs(p.x)) / 0.05, 0.0, 1.0);
	if (!inside) {
		if (abs(p.x) < 0.01 && p.y < 0.1) return vec4(0.1, 0.2, 0.05, 1.0);
		return vec4(0.0);
	}
	float mid = ss(0.012, 0.0, abs(p.x));
	float lat = ss(0.93, 1.0, sin((p.y * 11.0 + abs(p.x) * 5.0) * 3.14159)) * ss(0.0, 0.05, abs(p.x));
	vec3 c = vec3(0.05, 0.17, 0.035) * (0.9 + 0.2 * vnoise(p * 30.0));
	c = mix(c * 0.6, c, edge);
	c += vec3(0.08, 0.12, 0.04) * (mid + lat * 0.5);
	return vec4(c, 1.0);
}

void fragment() {
	float tile = floor(UV.x * TILES);
	// a 3% gutter keeps the mips from bleeding between tiles
	vec2 tuv = (vec2(fract(UV.x * TILES), UV.y) - 0.5) / 0.94 + 0.5;
	vec4 c;
	if (tuv.x < 0.0 || tuv.y < 0.0 || tuv.x > 1.0 || tuv.y > 1.0) c = vec4(0.0);
	else if (tile < 0.5) c = twig(tuv);
	else if (tile < 1.5) c = palm(tuv);
	else if (tile < 2.5) c = fern(tuv);
	else c = heart(tuv);
	// colour spills into the transparent texels so the mips do not darken the edges
	if (c.a < 0.01) c = vec4(0.08, 0.2, 0.04, 0.0);
	// stored sRGB-encoded (8 bits are too coarse for dark linear greens); sampled as source_color
	COLOR = vec4(pow(c.rgb, vec3(1.0 / 2.2)), c.a);
}
