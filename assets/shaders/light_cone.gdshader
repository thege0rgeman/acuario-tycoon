shader_type spatial;
// Cono de luz de los focos: aditivo, se desvanece hacia el suelo. power = 0 (apagado) .. 1.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 light_color : source_color = vec3(1.0, 0.92, 0.6);
instance uniform float power = 1.0;

void fragment() {
	// UV.y: 0 arriba (en el foco), 1 abajo (en el suelo)
	float fade = (1.0 - UV.y) * (1.0 - UV.y);
	ALBEDO = light_color * fade * 0.22 * power;
}
