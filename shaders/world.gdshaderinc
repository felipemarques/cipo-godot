// What every world shader shares: the canopy map (how much sky the crowns hide) and the wind.

global uniform sampler2D canopy_map : filter_linear, repeat_disable;
global uniform vec4 wind; // xy direction, z strength
global uniform vec4 focus; // xyz the hunter, w 1 when the view to him should be kept clear

const float WORLD_HALF = 400.0;
const float WATER_LEVEL = -0.6;

// 1 in the open, down to ~0.25 under dense crowns (only below the canopy)
float sky_visibility(vec3 wp) {
	float c = texture(canopy_map, (wp.xz + WORLD_HALF) / (2.0 * WORLD_HALF)).r;
	float below = ss(36.0, 18.0, wp.y);
	return 1.0 - 0.75 * c * below;
}

vec3 wind_offset(vec3 wp, float amount, float seed, float t) {
	vec3 wd = vec3(wind.x, 0.0, wind.y);
	float gust = 0.6 + 0.4 * sin(t * 0.35 + dot(wp.xz, vec2(0.013, 0.009))) * sin(t * 0.21 + wp.x * 0.004);
	float sway = sin(t * 1.1 + seed * 6.28 + dot(wp.xz, vec2(0.06, 0.045))) * 0.6 + sin(t * 2.3 + seed * 13.0) * 0.25;
	float flutter = sin(t * 7.0 + seed * 31.0 + wp.y) * 0.12;
	return (wd * (0.5 + sway) * gust + vec3(0.0, flutter, 0.0) + vec3(wd.z, 0.0, -wd.x) * sway * 0.4) * amount * wind.z;
}
