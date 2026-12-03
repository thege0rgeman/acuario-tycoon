shader_type spatial;
// Obras de la sala siguiente (ARTE.md §10b). Malla hecha una sola vez; el alfa del color de cada
// vértice es su orden de construcción (Diorama.module con `staged`) y `progress` dice hasta dónde
// está construida: se ve lo que ya está puesto, sin rehacer mallas (como las ventanas).
// Las últimas piezas puestas brillan un momento en turquesa (soldadura); con `ready` = 1, todo
// late suave en turquesa: la sala está lista para abrirse.
render_mode cull_back;

uniform float progress = 0.0;
uniform float ready = 0.0;
uniform vec3 weld : source_color = vec3(0.247, 0.878, 0.773);  // #3FE0C5

varying float order;

void vertex() {
	order = COLOR.a;
}

void fragment() {
	if (order > progress) {
		discard;
	}
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 0.6;
	float fresh = smoothstep(0.03, 0.0, progress - order) * (1.0 - ready);
	float pulse = ready * (0.5 + 0.5 * sin(TIME * 3.0));
	EMISSION = weld * (fresh * 1.6 + pulse * 0.45);
}
