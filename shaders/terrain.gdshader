shader_type spatial;
render_mode cull_back;

// Leaf litter, moss and wet mud on the banks. The noise is a baked tileable texture (one cell per
// world unit at scale 1), much cheaper per pixel than hashing it.

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/world.gdshaderinc"

uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;

varying vec3 wp;

float tn(vec2 p) {
	return texture(noise_tex, p * (1.0 / 32.0)).r;
}

float litter(vec2 p) {
	return tn(p * 1.7) * 0.35 + tn(p * 4.1 + 7.0) * 0.25 + tn(p * 9.0) * 0.4;
}

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float dist = length(wp - CAMERA_POSITION_WORLD);
	float h0 = litter(wp.xz);
	// detail normal from the leaf litter, faded with distance
	float k = 0.9 * ss(60.0, 5.0, dist);
	vec3 wn = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz;
	if (k > 0.0) {
		float e = 0.05;
		float dx = litter(wp.xz + vec2(e, 0.0)) - h0;
		float dz = litter(wp.xz + vec2(0.0, e)) - h0;
		wn = normalize(wn + vec3(-dx, 0.0, -dz) / e * 0.06 * k);
	}
	NORMAL = normalize((VIEW_MATRIX * vec4(wn, 0.0)).xyz);
	float wet = ss(WATER_LEVEL + 1.4, WATER_LEVEL + 0.1, wp.y);
	float moss = ss(0.45, 0.68, tn(wp.xz * 0.08 + 7.0) * 0.65 + tn(wp.xz * 0.3) * 0.35) * (1.0 - wet);
	float leaves = tn(wp.xz * 3.1);
	vec3 alb = mix(vec3(0.06, 0.04, 0.022), vec3(0.13, 0.085, 0.04), leaves);
	alb = mix(alb, vec3(0.13, 0.1, 0.045), ss(0.6, 0.9, tn(wp.xz * 0.9 + 3.0)) * 0.5);
	alb = mix(alb, vec3(0.035, 0.07, 0.018), moss * 0.85);
	alb = mix(alb, vec3(0.035, 0.028, 0.02), wet * 0.85);
	alb *= 0.75 + 0.5 * h0;
	ALBEDO = alb;
	ROUGHNESS = mix(0.85, 0.25, wet);
	SPECULAR = mix(0.2, 0.9, wet);
	AO = sky_visibility(wp);
	AO_LIGHT_AFFECT = 0.0;
}
