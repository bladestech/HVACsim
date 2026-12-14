// Foliage cards for trees and shrubs. Each card draws a ragged clump of leaves with
// alpha scissor. INSTANCE_CUSTOM: rgb = world-space direction from the canopy center
// (used as the lighting normal, so the canopy shades like a soft volume), a = depth 0..1
// (0 = outer shell, 1 = core) with a small random added.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 color_light : source_color = vec3(0.36, 0.46, 0.17);
uniform vec3 color_dark : source_color = vec3(0.14, 0.24, 0.08);
uniform float leaf_scale = 5.0;
uniform float wind_strength = 0.05;

varying vec3 dir;
varying float depth;
varying float rnd;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
		mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	dir = normalize(INSTANCE_CUSTOM.rgb + vec3(0.0001));
	depth = floor(INSTANCE_CUSTOM.a * 10.0) / 10.0;
	rnd = fract(INSTANCE_CUSTOM.a * 10.0);
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = sin(TIME * 1.3 + wp.x * 0.4 + wp.z * 0.3) + 0.5 * sin(TIME * 2.7 + wp.y);
	VERTEX += vec3(sway, 0.0, sway * 0.6) * wind_strength * (1.0 - depth);
	NORMAL = normalize((inverse(MODEL_MATRIX) * vec4(dir, 0.0)).xyz);
}

void fragment() {
	vec2 uv = UV - 0.5;
	// Several overlapping leaf blobs; holes between them.
	float a = 0.0;
	vec2 p = UV * leaf_scale + rnd * 31.0;
	vec2 cell = floor(p);
	vec2 f = fract(p);
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			float hr = hash12(cell + g);
			vec2 o = vec2(hr, hash12(cell + g + 7.0)) * 0.7 + 0.15;
			vec2 d = g + o - f;
			float ang = hr * 6.283;
			vec2 r = vec2(cos(ang) * d.x - sin(ang) * d.y, sin(ang) * d.x + cos(ang) * d.y);
			float leaf = 1.0 - length(r * vec2(1.0, 2.1)) / 0.55;
			a = max(a, leaf);
		}
	}
	a *= 1.0 - smoothstep(0.32, 0.5, length(uv));
	if (a < 0.08) {
		discard;
	}
	float shade = vnoise(UV * 9.0 + rnd * 11.0);
	vec3 col = mix(color_dark, color_light, clamp(shade * 0.7 + (1.0 - depth) * 0.5 + (rnd - 0.5) * 0.3, 0.0, 1.0));
	ALBEDO = col * mix(1.0, 0.55, depth);
	ROUGHNESS = 0.7;
	SPECULAR = 0.3;
	BACKLIGHT = col * 0.6;
	AO = mix(1.0, 0.5, depth);
}
