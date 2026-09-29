shader_type spatial;
render_mode cull_back;

// The lianas of the route — the ones that can be caught. Paler and more fibrous than the dark lianas
// that only decorate the trees, with a faint warm glow so they read in the shade of the canopy.
// `highlight` lights up the one within reach (1) or the one ahead on the route (~0.45); `grab` puts a
// bright band where the hands will close on the rope.
// UV: (around, along in metres).

#include "res://shaders/noise.gdshaderinc"
#include "res://shaders/world.gdshaderinc"

instance uniform float highlight = 0.0;
instance uniform vec4 grab = vec4(0.0);
uniform float glow_on = 1.0;

varying vec3 wp;

void vertex() {
	wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	float u = UV.x;
	float h = UV.y;
	// twisted strands with pale fibre showing between them
	float twist = ss(0.25, 0.75, abs(fract(u * 3.0 + h * 1.6) - 0.5) * 2.0);
	vec3 alb = mix(vec3(0.17, 0.12, 0.06), vec3(0.42, 0.33, 0.17), twist);
	alb *= 0.85 + 0.3 * vnoise(vec2(u * 6.0, h * 2.0));
	ALBEDO = alb;
	ROUGHNESS = 0.65;
	SPECULAR = 0.35;
	RIM = 0.2 * glow_on;
	RIM_TINT = 0.7;
	AO = sky_visibility(wp);
	AO_LIGHT_AFFECT = 0.0;
	vec3 warm = vec3(1.0, 0.7, 0.3);
	float pulse = 0.65 + 0.35 * sin(TIME * 4.5);
	vec3 e = warm * alb * 0.12 * glow_on;
	e += warm * highlight * pulse * 0.12 * glow_on;
	// the band where the hands will grip
	float d = distance(wp, grab.xyz);
	e += warm * grab.w * ss(0.45, 0.15, d) * (0.6 + 0.4 * pulse);
	EMISSION = e;
}
