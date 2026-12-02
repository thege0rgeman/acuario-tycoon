shader_type spatial;
// Atrezo de las salas (ARTE.md §5): color por vértice con brillo propio opcional y animación
// barata en la GPU (sin coste por fotograma en la CPU):
//   bob   - sube y baja (cada pieza con su fase según su posición: medusas, globos, buzos)
//   spin  - gira alrededor de un eje que pasa por el origen del nodo (turbinas, válvulas, paseantes)
//   hue   - el color va cambiando de tono (pulpo)
//   sway  - se mece con la corriente (más arriba, más)

uniform float emission = 0.0;
uniform float bob_amp = 0.0;
uniform float bob_speed = 1.0;
uniform float spin_speed = 0.0;
uniform vec3 spin_axis = vec3(0.0, 1.0, 0.0);
uniform float hue_speed = 0.0;
uniform float sway = 0.0;

vec3 rotate_axis(vec3 v, vec3 k, float a) {
	return v * cos(a) + cross(k, v) * sin(a) + k * dot(k, v) * (1.0 - cos(a));
}

vec3 hue_shift(vec3 c, float h) {
	const vec3 k = vec3(0.57735);
	float ca = cos(h);
	return c * ca + cross(k, c) * sin(h) + k * dot(k, c) * (1.0 - ca);
}

void vertex() {
	if (spin_speed != 0.0) {
		vec3 k = normalize(spin_axis);
		VERTEX = rotate_axis(VERTEX, k, TIME * spin_speed);
		NORMAL = rotate_axis(NORMAL, k, TIME * spin_speed);
	}
	if (bob_amp > 0.0) {
		float ph = (VERTEX.x * 1.7 + VERTEX.z * 2.3) * 2.0;
		VERTEX.y += sin(TIME * bob_speed + ph) * bob_amp;
	}
	if (sway > 0.0) {
		VERTEX.x += sin(TIME * 1.3 + VERTEX.y * 2.0) * sway * max(VERTEX.y, 0.0);
	}
}

void fragment() {
	vec3 c = COLOR.rgb;
	if (hue_speed != 0.0) {
		c = clamp(hue_shift(c, TIME * hue_speed), 0.0, 1.0);
	}
	vec3 lin = pow(c, vec3(2.2));
	ALBEDO = lin;
	ROUGHNESS = 0.7;
	RIM = 0.4;
	RIM_TINT = 0.3;
	EMISSION = lin * emission;
}
