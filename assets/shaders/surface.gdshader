// Procedural PBR surface. Patterns are generated in world space (triplanar-style: the
// dominant axis of the surface normal picks the projection), so sculta meshes need no UVs.
// Each pattern yields a height (for bump), a 0..1 mix between base_color and alt_color,
// and a roughness offset.
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_burley, specular_schlick_ggx;

#define P_PLAIN 0
#define P_SIDING 1
#define P_PLANKS 2
#define P_SHINGLES 3
#define P_CARPET 4
#define P_CONCRETE 5
#define P_GALV 6
#define P_FINS 7
#define P_BRUSHED 8
#define P_FABRIC 9
#define P_PAINT 10
#define P_GRASS 11
#define P_FOAM 12
#define P_WOODGRAIN 13
#define P_SPECKLE 14

uniform int pattern = 0;
uniform vec3 base_color : source_color = vec3(0.8);
uniform vec3 alt_color : source_color = vec3(0.6);
uniform float roughness_base : hint_range(0.0, 1.0) = 0.6;
uniform float roughness_var : hint_range(0.0, 1.0) = 0.15;
uniform float metallic_base : hint_range(0.0, 1.0) = 0.0;
uniform float scale = 1.0;           // >1 makes the pattern finer
uniform float bump = 0.004;          // bump strength (meters of apparent height)
uniform float clearcoat_amount : hint_range(0.0, 1.0) = 0.0;
uniform float dirt = 0.0;            // grime toward the bottom of vertical faces

varying vec3 wpos;
varying vec3 wnrm;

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

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 5; i++) {
		v += a * vnoise(p);
		p = p * 2.03 + vec2(1.7, 9.2);
		a *= 0.5;
	}
	return v;
}

// Distance to nearest cell feature point + that cell's random value.
vec2 voronoi(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float best = 8.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = vec2(hash12(i + g), hash12(i + g + 17.0));
			float d = length(g + o - f);
			if (d < best) {
				best = d;
				id = hash12(i + g + 3.0);
			}
		}
	}
	return vec2(best, id);
}

// uv: 2D coordinate on the projection plane, v = world height (for siding etc.)
void surface(vec2 uv, float height, out float h, out float t, out float r) {
	h = 0.0;
	t = 0.0;
	r = 0.0;
	if (pattern == P_SIDING) {
		float board = 0.2;
		float v = height / board;
		float f = fract(v);
		float row = floor(v);
		h = smoothstep(0.0, 0.06, f) * (0.4 + 0.6 * f);
		t = fbm(vec2(uv.x * 1.5 + row * 7.0, v * 6.0)) * 0.6 + (1.0 - smoothstep(0.0, 0.05, f)) * 0.6;
		r = (vnoise(uv * 30.0) - 0.5) * 0.4;
	} else if (pattern == P_PLANKS) {
		float w = 0.127;
		float len = 1.4;
		float row = floor(uv.y / w);
		float x = uv.x + hash12(vec2(row, 3.0)) * len;
		float col = floor(x / len);
		vec2 id = vec2(row, col);
		float fy = fract(uv.y / w);
		float fx = fract(x / len);
		float seam = min(min(fy, 1.0 - fy) * w, min(fx, 1.0 - fx) * len);
		h = smoothstep(0.0, 0.0025, seam);
		float grain = fbm(vec2(x * 2.0, uv.y * 55.0) + id * 13.0);
		t = clamp(hash12(id) * 0.6 + grain * 0.7 - 0.15 + (1.0 - h) * 0.6, 0.0, 1.0);
		r = (grain - 0.5) * 0.3;
	} else if (pattern == P_SHINGLES) {
		float rowh = 0.143;
		float row = floor(uv.y / rowh);
		float fy = fract(uv.y / rowh);
		float x = uv.x / 0.33 + mod(row, 2.0) * 0.5;
		float tab = fract(x);
		float gap = smoothstep(0.0, 0.03, tab) * smoothstep(1.0, 0.97, tab);
		h = fy * gap;
		t = clamp(hash12(vec2(floor(x), row)) * 0.5 + vnoise(uv * 160.0) * 0.6 + (1.0 - gap) * 0.5, 0.0, 1.0);
		r = 0.0;
	} else if (pattern == P_CARPET) {
		t = fbm(uv * 25.0) * 0.6 + vnoise(uv * 420.0) * 0.4;
		h = vnoise(uv * 420.0);
	} else if (pattern == P_CONCRETE) {
		t = fbm(uv * 1.3) * 0.6 + vnoise(uv * 45.0) * 0.25 + step(0.985, vnoise(uv * 140.0)) * 0.5;
		h = vnoise(uv * 90.0) * 0.6 + fbm(uv * 8.0) * 0.4;
		vec2 j = abs(fract(uv / 1.5 + 0.5) - 0.5) * 1.5;
		float joint = 1.0 - smoothstep(0.0, 0.006, min(j.x, j.y));
		h -= joint;
		t += joint * 0.6;
		r = (t - 0.5) * 0.3;
	} else if (pattern == P_GALV) {
		vec2 c = voronoi(uv * 22.0);
		t = c.y * 0.7 + vnoise(uv * 200.0) * 0.3;
		h = c.y * 0.3;
		r = (c.y - 0.5) * 0.35;
	} else if (pattern == P_FINS) {
		float fin = abs(sin(uv.x * 3.14159 * 450.0));
		h = fin;
		t = fin * 0.5 + fbm(uv * 6.0) * 0.5;
		r = -fin * 0.2;
	} else if (pattern == P_BRUSHED) {
		t = vnoise(vec2(uv.x * 3.0, uv.y * 600.0)) * 0.6 + fbm(uv * 4.0) * 0.4;
		h = vnoise(vec2(uv.x * 3.0, uv.y * 900.0)) * 0.3;
		r = (t - 0.5) * 0.25;
	} else if (pattern == P_FABRIC) {
		float weave = sin(uv.x * 900.0) * sin(uv.y * 900.0) * 0.5 + 0.5;
		h = weave;
		t = fbm(uv * 8.0) * 0.6 + weave * 0.3;
	} else if (pattern == P_PAINT) {
		h = vnoise(uv * 260.0) * 0.5 + vnoise(uv * 90.0) * 0.5;
		t = fbm(uv * 1.5) * 0.5;
		r = (vnoise(uv * 12.0) - 0.5) * 0.3;
	} else if (pattern == P_GRASS) {
		t = clamp(fbm(uv * 0.35) * 0.9 + vnoise(uv * 5.0) * 0.35 - 0.25, 0.0, 1.0);
		h = vnoise(uv * 60.0);
		r = 0.0;
	} else if (pattern == P_FOAM) {
		h = vnoise(uv * 180.0) * 0.6 + vnoise(uv * 40.0) * 0.4;
		t = fbm(uv * 10.0) * 0.4;
	} else if (pattern == P_WOODGRAIN) {
		float g = fbm(vec2(uv.x * 2.0, uv.y * 45.0));
		t = g;
		h = g * 0.3;
		r = (g - 0.5) * 0.2;
	} else if (pattern == P_SPECKLE) {
		vec2 c = voronoi(uv * 120.0);
		t = step(0.55, c.y) * 0.8 + vnoise(uv * 30.0) * 0.3;
		h = 0.0;
	} else {
		t = fbm(uv * 2.0) * 0.5;
		h = vnoise(uv * 120.0) * 0.3;
	}
}

void project(vec3 p, vec3 n, out vec2 uv, out vec3 ta, out vec3 tb) {
	vec3 a = abs(n);
	if (a.y > a.x && a.y > a.z) {
		uv = p.xz; ta = vec3(1, 0, 0); tb = vec3(0, 0, 1);
	} else if (a.x > a.z) {
		uv = vec2(p.z, p.y); ta = vec3(0, 0, 1); tb = vec3(0, 1, 0);
	} else {
		uv = vec2(p.x, p.y); ta = vec3(1, 0, 0); tb = vec3(0, 1, 0);
	}
}

void fragment() {
	vec3 n = normalize(wnrm);
	vec3 p = wpos * scale;
	vec2 uv;
	vec3 ta;
	vec3 tb;
	project(p, n, uv, ta, tb);
	float h0, t, r;
	surface(uv, p.y, h0, t, r);
	// Bump from finite differences of the height field.
	float e = 0.0015 * scale;
	float h1, h2, d1, d2, d3, d4;
	surface(uv + vec2(e, 0.0), (p + ta * e).y, h1, d1, d2);
	surface(uv + vec2(0.0, e), (p + tb * e).y, h2, d3, d4);
	vec3 grad = ((h1 - h0) * ta + (h2 - h0) * tb) / e;
	vec3 nw = normalize(n - bump * scale * (grad - dot(grad, n) * n));
	NORMAL = normalize((VIEW_MATRIX * vec4(nw, 0.0)).xyz);

	vec3 col = mix(base_color, alt_color, clamp(t, 0.0, 1.0));
	// Gentle grime near the ground on vertical outdoor surfaces.
	if (dirt > 0.0) {
		float g = (1.0 - smoothstep(0.0, 0.6, wpos.y)) * (1.0 - abs(n.y));
		col *= 1.0 - dirt * g * (0.5 + 0.5 * fbm(wpos.xz * 3.0 + wpos.y));
	}
	ALBEDO = col;
	ROUGHNESS = clamp(roughness_base + r * roughness_var * 3.0, 0.02, 1.0);
	METALLIC = metallic_base;
	CLEARCOAT = clearcoat_amount;
	CLEARCOAT_ROUGHNESS = 0.08;
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wnrm = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}
