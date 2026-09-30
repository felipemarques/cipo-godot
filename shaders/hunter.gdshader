shader_type spatial;
render_mode cull_disabled;

// The hunter's skin and ornaments, on a skinned mesh. CUSTOM0: (bone, material); CUSTOM1: the
// position in the bone's own frame, which the paint patterns follow. Materials: 0 skin (painted), 1 hair, 2 cotton dyed with urucum,
// 3 white beads and bands, 4 macaw feathers, 5 woven straw.

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/world.gdshaderinc"

uniform float wet = 0.0;
// what sets one person apart from another
uniform float paint_amount = 1.0; // genipapo
uniform float urucum_amount = 1.0;
uniform int feather_style = 0; // 0 scarlet macaw, 1 blue-and-yellow macaw, 2 harpy eagle
uniform bool cocar = true;
uniform vec3 cloth = vec3(0.36, 0.03, 0.014);
uniform float skin_tone = 1.0;

varying vec3 lp;
varying vec3 wp;
varying flat vec2 bm;

float diag(float u, float v, float k) {
	float a = abs(fract((u + v) * k) - 0.5);
	float b = abs(fract((u - v) * k) - 0.5);
	return ss(0.11, 0.06, min(a, b));
}

// x: black genipapo, y: red urucum
vec2 paint(int bone, vec3 p) {
	float ang = atan(p.x, p.z);
	if (bone == 1) {
		float u = ang * 0.15;
		float v = p.y;
		float region = ss(0.04, 0.07, v) * ss(0.4, 0.36, v);
		float lattice = diag(u, v, 7.0) * region;
		float collar = ss(0.385, 0.39, v) * ss(0.425, 0.42, v);
		return vec2(max(lattice, collar), 0.0);
	}
	if (bone == 4 || bone == 7) {
		float v = -p.y;
		float zig = abs(fract(v * 16.0 + 0.35 * abs(fract(ang * 1.5) - 0.5)) - 0.5);
		return vec2(ss(0.2, 0.13, zig) * ss(0.08, 0.1, v) * ss(0.26, 0.24, v), 0.0);
	}
	// genipapo "gloves" from mid-forearm to the fingers
	if (bone == 5 || bone == 8) return vec2(ss(0.1, 0.12, -p.y), 0.0);
	if (bone == 6 || bone == 9) return vec2(1.0, 0.0);
	if (bone == 10 || bone == 13) {
		float v = -p.y;
		float lines = abs(fract(ang * 2.2 + 0.25 * abs(fract(v * 7.0) - 0.5)) - 0.5);
		return vec2(ss(0.1, 0.05, lines) * ss(0.1, 0.14, v) * ss(0.4, 0.36, v), 0.0);
	}
	if (bone == 11 || bone == 14) return vec2(0.0, ss(0.07, 0.09, -p.y));
	if (bone == 12 || bone == 15) return vec2(0.0, 1.0);
	if (bone == 3) {
		// urucum mask across the eyes and forehead
		float front = ss(0.0, 0.05, p.z);
		return vec2(0.0, ss(0.095, 0.1, p.y) * ss(0.15, 0.145, p.y) * front);
	}
	return vec2(0.0);
}

float feather_alpha(vec2 uv) {
	float x = abs(fract(uv.x * 2.0) - 0.5) * 2.0;
	float v = uv.y;
	float w = sin(3.14159 * pow(clamp(v, 0.0, 1.0), 0.7)) * 0.95 + 0.05;
	return (x < w && v > 0.0 && v < 1.0) ? 1.0 : 0.0;
}

void vertex() {
	// VERTEX is already skinned; the position in the bone's own frame comes in CUSTOM1
	lp = CUSTOM1.xyz;
	bm = CUSTOM0.xy;
	if (CUSTOM0.y > 3.5 && CUSTOM0.y < 4.5) {
		// feathers flutter in the airflow
		VERTEX += NORMAL * UV.y * UV.y * (0.02 * sin(TIME * 23.0 + CUSTOM1.x * 40.0));
	}
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	int bone = int(bm.x + 0.5);
	int mat = int(bm.y + 0.5);
	// no cocar: the feathers and the straw band are not there (the spear shares the straw material)
	if (!cocar && (mat == 4 || (mat == 5 && bone == 3))) discard;
	vec3 alb = vec3(0.3, 0.115, 0.055) * skin_tone;
	float rough = 0.5;
	float spec = 0.6;
	float a = 1.0;
	if (mat == 0) {
		vec2 p = paint(bone, lp) * vec2(paint_amount, urucum_amount);
		alb = mix(alb, vec3(0.5, 0.03, 0.012), p.y);
		alb = mix(alb, vec3(0.012, 0.014, 0.02), p.x * 0.92);
		rough = mix(0.45, 0.6, p.x);
		if (bone == 3) {
			// eyes and mouth
			vec2 e = vec2(abs(lp.x) - 0.033, lp.y - 0.118);
			float eye = ss(0.014, 0.01, length(e * vec2(1.0, 1.6))) * ss(0.04, 0.08, lp.z);
			alb = mix(alb, vec3(0.01), eye);
			float mouth = ss(0.004, 0.0, abs(lp.y - 0.058)) * ss(0.028, 0.02, abs(lp.x)) * ss(0.06, 0.09, lp.z);
			alb = mix(alb, vec3(0.08, 0.02, 0.015), mouth);
		}
	} else if (mat == 1) {
		alb = vec3(0.012, 0.01, 0.009);
		rough = 0.3;
		spec = 1.0;
	} else if (mat == 2) {
		float weave = 0.85 + 0.15 * sin(lp.y * 900.0) * sin(atan(lp.x, lp.z) * 60.0);
		alb = cloth * weave;
		rough = 0.9;
		spec = 0.1;
		if (bone == 16 || bone == 17) {
			float stripe = ss(0.4, 0.5, abs(fract(UV.y * 4.0) - 0.5) * 2.0);
			alb = mix(vec3(0.3, 0.06, 0.02), vec3(0.02, 0.018, 0.015), stripe * 0.8);
		}
	} else if (mat == 3) {
		float bead = fract(atan(lp.x, lp.z) * 9.0);
		alb = mix(vec3(0.7, 0.68, 0.6), vec3(0.03, 0.03, 0.04), step(0.7, bead) * (bone == 1 ? 1.0 : 0.0));
		rough = 0.35;
		spec = 0.8;
	} else if (mat == 4) {
		a = feather_alpha(UV);
		float t = UV.y;
		bool blue_tip = UV.x > 0.9;
		vec3 base = vec3(0.6, 0.02, 0.012);
		vec3 mid = blue_tip ? vec3(0.6, 0.03, 0.012) : vec3(0.8, 0.45, 0.02);
		vec3 tip = vec3(0.02, 0.1, 0.45);
		if (feather_style == 1) {
			base = vec3(0.75, 0.5, 0.03);
			mid = vec3(0.8, 0.55, 0.05);
			tip = vec3(0.03, 0.2, 0.55);
		} else if (feather_style == 2) {
			base = vec3(0.7, 0.68, 0.62);
			mid = blue_tip ? vec3(0.08, 0.08, 0.08) : vec3(0.6, 0.58, 0.52);
			tip = vec3(0.04, 0.04, 0.045);
		}
		alb = mix(base, mid, ss(0.35, 0.55, t));
		alb = mix(alb, tip, ss(0.78, 0.86, t));
		float rachis = ss(0.06, 0.0, abs(fract(UV.x * 2.0) - 0.5));
		alb = mix(alb, vec3(0.6, 0.55, 0.45), rachis * 0.5);
		rough = 0.45;
		spec = 0.5;
	} else {
		alb = vec3(0.45, 0.3, 0.1) * (0.8 + 0.2 * sin(atan(lp.x, lp.z) * 80.0));
		rough = 0.8;
		spec = 0.2;
	}
	// wet from the river: darker, glossier
	float w = wet * (mat == 4 ? 0.6 : 1.0);
	alb *= 1.0 - 0.35 * w;
	ALBEDO = alb;
	ROUGHNESS = mix(rough, 0.18, w);
	SPECULAR = mix(spec, 1.0, w) * 0.5;
	ALPHA = a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	// skin lets a little light through at the silhouette
	RIM = 0.25;
	RIM_TINT = 0.6;
	AO = sky_visibility(wp);
	AO_LIGHT_AFFECT = 0.0;
}
