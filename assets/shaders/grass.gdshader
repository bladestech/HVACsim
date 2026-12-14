// Instanced grass clumps. UV.y = 0 at the root, 1 at the tip.
// INSTANCE_CUSTOM.r = color variation, .g = height variation.
shader_type spatial;
render_mode cull_disabled, diffuse_burley, specular_schlick_ggx;

uniform vec3 root_color : source_color = vec3(0.09, 0.15, 0.05);
uniform vec3 tip_color : source_color = vec3(0.38, 0.5, 0.18);
uniform vec3 dry_color : source_color = vec3(0.55, 0.52, 0.28);
uniform float wind_strength = 0.06;

varying float var_c;

void vertex() {
	var_c = INSTANCE_CUSTOM.r;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float h = UV.y * UV.y;
	float w = sin(TIME * 1.8 + wp.x * 0.7 + wp.z * 0.5) * 0.7 + sin(TIME * 3.1 + wp.x * 1.9) * 0.3;
	VERTEX.x += w * wind_strength * h;
	VERTEX.z += w * wind_strength * 0.5 * h;
	VERTEX.y *= 0.7 + INSTANCE_CUSTOM.g * 0.6;
	// Lighting normal leans up so the lawn shades like a soft surface, not paper strips.
	NORMAL = normalize(mix(NORMAL, (inverse(MODEL_MATRIX) * vec4(0.0, 1.0, 0.0, 0.0)).xyz, 0.75));
}

void fragment() {
	vec3 tip = mix(tip_color, dry_color, smoothstep(0.6, 1.0, var_c) * 0.7);
	vec3 col = mix(root_color, tip, smoothstep(0.0, 1.0, UV.y));
	ALBEDO = col * (0.85 + var_c * 0.3);
	ROUGHNESS = 0.85;
	SPECULAR = 0.25;
	BACKLIGHT = col * 0.4;
	AO = mix(0.45, 1.0, UV.y);
}
