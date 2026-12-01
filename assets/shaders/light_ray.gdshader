shader_type spatial;
// Rayo de luz desde la superficie: franja aditiva que se desvanece arriba, abajo y en los bordes,
// y se balancea despacio. Siempre de cara a la cámara (girando solo alrededor de su eje).
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec3 ray_color : source_color = vec3(0.6, 0.9, 1.0);
uniform float intensity = 0.12;
uniform float sway = 0.6;
uniform float phase = 0.0;

void vertex() {
	// Balanceo: la parte de arriba se mueve más que la de abajo.
	VERTEX.x += sin(TIME * 0.25 + phase) * sway * (1.0 - UV.y);
	// Billboard alrededor del eje Y local
	vec3 cam_dir = normalize((inverse(MODEL_MATRIX) * vec4(INV_VIEW_MATRIX[3].xyz, 1.0)).xyz);
	vec3 right = normalize(cross(vec3(0.0, 1.0, 0.0), cam_dir));
	VERTEX = right * VERTEX.x + vec3(0.0, VERTEX.y, 0.0);
}

void fragment() {
	float along = smoothstep(0.0, 0.35, UV.y) * (1.0 - smoothstep(0.7, 1.0, UV.y));
	float across = 1.0 - abs(UV.x * 2.0 - 1.0);
	across = across * across;
	float flicker = 0.75 + 0.25 * sin(TIME * 0.7 + phase * 3.0);
	ALBEDO = ray_color * along * across * intensity * flicker;
}
