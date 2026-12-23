shader_type spatial;
render_mode cull_disabled, specular_schlick_ggx;

uniform float wave_amp = 0.075;
uniform float wave_k = 5.0;
uniform float patch_amount = 0.0;
uniform vec3 belly_color : source_color = vec3(0.95, 0.93, 0.88);

varying vec3 v_local;
varying vec4 v_custom;

void vertex() {
	v_local = VERTEX;
	v_custom = INSTANCE_CUSTOM;
	float phase = INSTANCE_CUSTOM.x * 6.2831853;
	float rate = 1.5 + INSTANCE_CUSTOM.y * 1.4;
	float t = TIME * rate * 6.2831853 + phase;
	// 越靠尾部摆幅越大（头在 +Z）
	float w = clamp(0.55 - VERTEX.z, 0.0, 1.3);
	VERTEX.x += sin(t - VERTEX.z * wave_k) * wave_amp * w * w;
	VERTEX.x += sin(t) * 0.010;
}

void fragment() {
	vec3 base = COLOR.rgb;
	vec3 pc = mix(vec3(0.97, 0.96, 0.93), vec3(0.86, 0.22, 0.06), v_custom.w);
	float n = sin(v_local.z * 8.5 + v_custom.z * 37.0) * cos(v_local.x * 15.0 + v_custom.z * 23.0)
		+ 0.55 * sin(v_local.z * 19.0 + v_custom.z * 11.0 + v_local.y * 12.0);
	float p = smoothstep(0.18, 0.42, n) * patch_amount;
	vec3 col = mix(base, pc, p);
	col = mix(col, belly_color, smoothstep(-0.02, -0.12, v_local.y) * 0.55);
	ALBEDO = col;
	ROUGHNESS = 0.32;
	SPECULAR = 0.55;
	if (!FRONT_FACING) {
		NORMAL = -NORMAL;
	}
}
