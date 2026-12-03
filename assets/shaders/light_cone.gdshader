shader_type spatial;
// Conos de luz de los focos (MultiMesh): aditivos, se desvanecen hacia el suelo.
// Color de la instancia: a = potencia, 0 (apagado) .. 1; r = velocidad de los destellos que bajan
// por el haz (más rápido cuanto más produce el foco).
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 light_color : source_color = vec3(1.0, 0.72, 0.38);  // naranja cálido (Luz)

void fragment() {
	// UV.y: 0 arriba (en el foco), 1 abajo (en el suelo)
	float fade = (1.0 - UV.y) * (1.0 - UV.y);
	float bands = 0.8 + 0.2 * sin(UV.y * 16.0 - TIME * COLOR.r * 6.0);
	ALBEDO = light_color * fade * 0.12 * bands * COLOR.a;
}
