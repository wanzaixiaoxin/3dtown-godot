shader_type spatial;
render_mode unshaded, cull_disabled;

uniform sampler2D atlas : source_color, filter_linear_mipmap, repeat_disable;

varying vec4 custom_data;

void vertex() {
	custom_data = INSTANCE_CUSTOM;
}

void fragment() {
	vec2 cell = custom_data.rg;
	vec2 uv = (UV + cell) * 0.25;
	vec4 tex = texture(atlas, uv);
	ALBEDO = tex.rgb;
	ALPHA = tex.a;
}
