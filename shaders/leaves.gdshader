shader_type spatial;
render_mode cull_disabled, depth_draw_opaque;

// Leaf cards from the baked atlas: alpha-to-coverage edges, cluster normals, light through the leaves.
// CUSTOM0: (ao, sway, seed, tint). `mode` picks the distance band: 0 full crowns up close,
// 1 the sparse far crowns, 2 understorey plants. Bands cross-fade by dithered coverage.

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/world.gdshaderinc"

uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform int mode = 0;
uniform float lod_near = 90.0;
uniform float lod_far = 120.0;

varying vec3 wp;
varying vec4 P;

vec3 tint_color(float i) {
	int k = int(mod(i, 10.0) + 0.5);
	if (k == 1) return vec3(1.25, 1.2, 0.7);
	if (k == 2) return vec3(0.7, 0.9, 0.95);
	if (k == 3) return vec3(1.5, 0.95, 0.6);
	if (k == 4) return vec3(1.1, 1.05, 0.6);
	return vec3(1.0);
}

void vertex() {
	vec3 w = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	vec3 off = wind_offset(w, CUSTOM0.y, CUSTOM0.z, TIME);
	// instances are rotated and uniformly scaled: the inverse is the transpose over the scale squared
	mat3 m = mat3(MODEL_MATRIX);
	VERTEX += transpose(m) * off / dot(m[0], m[0]);
	wp = w + off;
	P = CUSTOM0;
}

void fragment() {
	vec4 tex = texture(atlas, UV);
	float cam_d = length(wp - CAMERA_POSITION_WORLD);
	float fade = 1.0;
	// shadow maps are orthographic: they see the crowns whole
	bool shadow_pass = PROJECTION_MATRIX[3][3] > 0.5;
	if (!shadow_pass) {
		if (mode == 0) fade = 1.0 - ss(lod_near, lod_far, cam_d);
		else if (mode == 1) fade = ss(lod_near, lod_far, cam_d);
		else fade = 1.0 - ss(lod_near, lod_far, cam_d);
		// keep the view of the hunter clear: foliage at the lens or between the camera and him dissolves
		if (focus.w > 0.5) {
			fade *= ss(0.6, 1.9, cam_d);
			vec3 seg = focus.xyz - CAMERA_POSITION_WORLD;
			float len = length(seg);
			float t = clamp(dot(wp - CAMERA_POSITION_WORLD, seg) / max(len * len, 1e-4), 0.0, 1.0);
			float off = length(wp - (CAMERA_POSITION_WORLD + seg * t));
			fade *= mix(1.0, ss(0.45, 1.4, off), step(t, 0.93) * step(1.0, len));
		}
		// dither the fade so it does not thin every card at once
		float dither = hash21(FRAGCOORD.xy);
		if (fade < 0.999 && fade < dither) discard;
	}
	float var_ = 0.85 + 0.3 * hash21(vec2(P.z * 100.0, 1.0));
	vec3 alb = tex.rgb * tint_color(P.w) * var_;
	ALBEDO = alb;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = 0.5;
	ALPHA_ANTIALIASING_EDGE = 0.3;
	ALPHA_TEXTURE_COORDINATE = UV * vec2(textureSize(atlas, 0));
	ROUGHNESS = 0.55;
	SPECULAR = 0.4;
	// light through the leaf
	BACKLIGHT = alb * vec3(1.1, 1.5, 0.45) * 0.5;
	AO = abs(P.x) * sky_visibility(wp);
	AO_LIGHT_AFFECT = 0.35;
}
