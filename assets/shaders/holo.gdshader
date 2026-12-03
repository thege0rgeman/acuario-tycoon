shader_type spatial;
// Plano holográfico turquesa de la sala siguiente y cúpula que se forma al abrirla (ARTE.md §10b).
// Aditivo, con líneas de barrido que suben y un leve parpadeo. `cut`: solo se ve por debajo de esa
// altura (la cúpula se forma de abajo arriba), con un borde brillante en el frente.
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.247, 0.878, 0.773);  // #3FE0C5
uniform float strength = 1.0;
uniform float cut = 1000.0;
// build >= 0: solo se ven las piezas que faltan por construir (alfa del vértice = orden, build.gdshader)
uniform float build = -1.0;

varying vec3 wpos;
varying float order;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	order = COLOR.a;
}

void fragment() {
	if (wpos.y > cut || (build >= 0.0 && order <= build)) {
		discard;
	}
	float scan = 0.55 + 0.45 * step(0.5, fract(wpos.y * 5.0 - TIME * 0.8));
	float flick = 0.88 + 0.12 * sin(TIME * 7.0 + wpos.x * 3.0);
	float edge = cut < 999.0 ? smoothstep(0.4, 0.0, cut - wpos.y) * 2.5 : 0.0;
	ALBEDO = tint * ((0.32 * scan * flick) * strength + edge);
}
