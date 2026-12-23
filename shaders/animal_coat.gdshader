shader_type spatial;
render_mode diffuse_lambert_wrap, specular_schlick_ggx;

// COLOR.rgb 存线性毛色（原生顶点色×材质色或指定分面毛色），COLOR.a 存粗糙度
varying vec3 v_col;
varying float v_rough;
varying vec3 v_local;

float hash31(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

float vnoise(vec3 p) {
	vec3 i = floor(p);
	vec3 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(hash31(i), hash31(i + vec3(1, 0, 0)), f.x), mix(hash31(i + vec3(0, 1, 0)), hash31(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(hash31(i + vec3(0, 0, 1)), hash31(i + vec3(1, 0, 1)), f.x), mix(hash31(i + vec3(0, 1, 1)), hash31(i + vec3(1, 1, 1)), f.x), f.y),
		f.z);
}

void vertex() {
	v_col = COLOR.rgb;
	v_rough = COLOR.a;
	v_local = VERTEX;
}

void fragment() {
	// 双尺度皮毛斑驳：打破低多边形纯平涂色块的塑料感，幅度克制不改变整体花纹
	float n1 = vnoise(v_local * 7.0);
	float n2 = vnoise(v_local * 23.0);
	float fur = 0.90 + 0.14 * n1 + 0.06 * n2;
	// 近距离细毛颗粒，远处淡出避免高频闪烁
	float near_fade = 1.0 - smoothstep(6.0, 18.0, length(VERTEX));
	float strand = sin(v_local.x * 180.0 + v_local.z * 150.0) * sin(v_local.y * 210.0);
	float detail = fur + strand * 0.035 * near_fade;
	ALBEDO = v_col * detail;
	ROUGHNESS = clamp(v_rough, 0.58, 0.94);
	SPECULAR = 0.26;
	// 柔和绒边光（控制在很弱幅度，只柔化轮廓不生硬发光）
	float rim = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 3.5);
	ALBEDO = mix(ALBEDO, ALBEDO * 1.16 + vec3(0.012), rim * 0.35);
}
