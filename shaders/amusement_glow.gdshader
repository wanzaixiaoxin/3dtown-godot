shader_type spatial;
render_mode unshaded;

uniform float night_energy = 0.08;

varying vec4 tube_color;

void vertex() {
	tube_color = COLOR;
}

void fragment() {
	ALBEDO = tube_color.rgb;
	EMISSION = tube_color.rgb * night_energy;
}
