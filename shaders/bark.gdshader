shader_type spatial;
render_mode cull_back;

// Trunks, limbs, palm stems and lianas. UV: (around, along in metres); CUSTOM0: (ao, kind).
//   0 smooth pale bark of the kapok-like giants, with lichen and moss   1 ringed palm stem
//   2 twisted liana                                                      3 green petiole / crownshaft

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/world.gdshaderinc"


varying vec3 wp;
varying vec2 kind_ao;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	kind_ao = CUSTOM0.xy;
}

void fragment() {
	int kind = int(kind_ao.y + 0.5);
	float u = UV.x;
	float h = UV.y;
	vec3 alb;
	float rough = 0.85;
	float spec = 0.2;
	if (kind == 0) {
		float fiss = vnoise(vec2(u * 22.0, h * 0.7));
		alb = mix(vec3(0.13, 0.105, 0.08), vec3(0.24, 0.21, 0.17), fiss);
		float lichen = ss(0.62, 0.75, fbm(vec2(u * 9.0, h * 0.9) + wp.xz * 0.1));
		alb = mix(alb, vec3(0.36, 0.37, 0.30), lichen * 0.7);
		float moss = ss(0.7, 0.45, kind_ao.x) * ss(0.3, 0.6, fbm(vec2(u * 6.0, h * 1.3)));
		alb = mix(alb, vec3(0.04, 0.075, 0.018), moss);
	} else if (kind == 1) {
		float ring = ss(0.8, 1.0, sin(h * 6.2831 / 0.16));
		alb = mix(vec3(0.25, 0.23, 0.2), vec3(0.12, 0.11, 0.09), ring * 0.6) * (0.8 + 0.4 * vnoise(vec2(u * 8.0, h * 3.0)));
	} else if (kind == 2) {
		float twist = ss(0.3, 0.7, abs(fract(u * 2.0 + h * 1.4) - 0.5) * 2.0);
		alb = mix(vec3(0.07, 0.05, 0.03), vec3(0.15, 0.12, 0.06), twist);
	} else if (kind == 4) {
		// split planks of the tree house deck, laid out from the trunk
		float board = u * 44.0;
		float seam = ss(0.06, 0.0, abs(fract(board) - 0.5) - 0.44);
		float grain = vnoise(vec2(floor(board) * 7.3, h * 9.0)) * 0.5 + vnoise(vec2(board * 3.0, h * 30.0)) * 0.3;
		alb = mix(vec3(0.3, 0.21, 0.12), vec3(0.45, 0.33, 0.19), grain) * (0.8 + 0.25 * hash21(vec2(floor(board), 3.0)));
		alb *= 1.0 - 0.7 * seam;
		rough = 0.8;
	} else if (kind == 5) {
		// cotton hammock, stripes of urucum red and undyed white
		float stripe = step(0.5, fract(u * 5.0 + 0.25));
		alb = mix(vec3(0.62, 0.58, 0.5), vec3(0.45, 0.05, 0.02), stripe);
		rough = 0.9;
		spec = 0.1;
	} else {
		alb = vec3(0.08, 0.15, 0.04) * (0.8 + 0.3 * vnoise(vec2(u * 5.0, h * 4.0)));
		rough = 0.5;
		spec = 0.5;
	}
	ALBEDO = alb;
	ROUGHNESS = rough;
	SPECULAR = spec;
	AO = kind_ao.x * sky_visibility(wp);
	AO_LIGHT_AFFECT = 0.25;
}
