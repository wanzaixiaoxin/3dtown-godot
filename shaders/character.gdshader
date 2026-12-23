shader_type spatial;
render_mode diffuse_burley, specular_schlick_ggx;

// COLOR.rgb 存放线性颜色，COLOR.a 存放按部位编码的粗糙度（皮肤~0.48、头发~0.55、布料~0.86、皮鞋~0.38）
varying vec3 v_col;
varying float v_rough;

void vertex() {
	v_col = COLOR.rgb;
	v_rough = COLOR.a;
}

void fragment() {
	float r = clamp(v_rough, 0.28, 0.95);
	ALBEDO = v_col;
	ROUGHNESS = r;
	// 皮肤/头发/皮革略带光泽，棉麻布料低高光
	float gloss = 1.0 - smoothstep(0.35, 0.85, r);
	SPECULAR = mix(0.22, 0.52, gloss);
	// 布料微织物粗糙度纹理：只在近距离可见，远距离淡出防闪烁（VERTEX 在 fragment 中为视空间坐标）
	float cloth_mask = smoothstep(0.72, 0.84, r);
	float near_fade = 1.0 - smoothstep(5.0, 14.0, length(VERTEX));
	if (cloth_mask > 0.01 && near_fade > 0.01) {
		float weave = sin(VERTEX.x * 900.0 + VERTEX.z * 700.0) * cos(VERTEX.y * 900.0 - VERTEX.x * 500.0);
		ROUGHNESS = clamp(r + weave * 0.055 * cloth_mask * near_fade, 0.35, 0.98);
	}
}
