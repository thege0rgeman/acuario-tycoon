shader_type spatial;
// Cristal de las cúpulas: casi transparente en el centro y más visible en los bordes (fresnel).
// ghost = 1: silueta de la siguiente sala (turquesa, con un brillo que recorre la cúpula).
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform vec3 tint : source_color = vec3(0.624, 0.953, 0.918);  // #9FF3EA (ARTE.md §2)
uniform float base_alpha = 0.05;
uniform float rim_alpha = 0.62;
uniform float ghost = 0.0;
// vertex_tint: varias cúpulas en una sola malla; cada una lleva su tinte (rgb) y su alfa (a) en el vértice
uniform bool vertex_tint = false;
// build >= 0: obras de la sala siguiente; el alfa del vértice es el orden de construcción (build.gdshader)
uniform float build = -1.0;
uniform float ready = 0.0;

varying float height;

void vertex() {
	height = VERTEX.y;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	vec3 t = vertex_tint ? pow(COLOR.rgb, vec3(2.2)) : tint;
	if (build >= 0.0 && COLOR.a > build) {
		discard;
	}
	float base = vertex_tint ? COLOR.a : base_alpha;
	ALBEDO = t;
	ROUGHNESS = 0.05;
	SPECULAR = 0.8;
	float a = base + fres * rim_alpha;
	EMISSION = t * fres * 0.18;  // borde de la cúpula visible también en la penumbra
	EMISSION += t * fres * ready * (0.5 + 0.5 * sin(TIME * 3.0)) * 0.8;
	if (ghost > 0.5) {
		float scan = smoothstep(0.92, 1.0, sin(height * 6.0 - TIME * 1.5) * 0.5 + 0.5);
		EMISSION = tint * (fres * 0.6 + scan * 0.4);
		a = (base_alpha + fres * rim_alpha) * (0.7 + 0.3 * sin(TIME * 1.2)) + scan * 0.15;
	}
	ALPHA = clamp(a, 0.0, 1.0);
}
