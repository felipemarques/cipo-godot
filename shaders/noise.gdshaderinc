// Value noise on an integer PCG hash: exact across cell borders, so no blocky seams far from the origin.

uint pcg(uint v) {
	uint s = v * 747796405u + 2891336453u;
	uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u;
	return (w >> 22u) ^ w;
}

float hash2i(ivec2 p) {
	return float(pcg(uint(p.x) + pcg(uint(p.y)))) / 4294967295.0;
}

float hash21(vec2 p) {
	return hash2i(ivec2(floor(p)));
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	vec2 u = f * f * (3.0 - 2.0 * f);
	ivec2 c = ivec2(i);
	float a = hash2i(c);
	float b = hash2i(c + ivec2(1, 0));
	float d = hash2i(c + ivec2(0, 1));
	float e = hash2i(c + ivec2(1, 1));
	return mix(mix(a, b, u.x), mix(d, e, u.x), u.y);
}

float fbm(vec2 p) {
	float s = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		s += a * vnoise(p);
		p = p * 2.03 + vec2(17.1, 3.7);
		a *= 0.5;
	}
	return s;
}

// smoothstep that also takes reversed edges
float ss(float a, float b, float x) {
	float t = clamp((x - a) / (b - a), 0.0, 1.0);
	return t * t * (3.0 - 2.0 * t);
}
