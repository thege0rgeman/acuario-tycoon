shader_type spatial;
// Fauna que cruza por fuera de la Estación (tortugas, mantas; ARTE.md §6), en una MultiMesh.
// Todo en la GPU: el modelo mira a +X y avanza por su eje X de un extremo a otro del recorrido.
// INSTANCE_CUSTOM = (fase 0..1, vueltas por segundo, largo del recorrido en metros, -).
// Las aletas (lo que está a más de wing_from del eje, en Z) aletean.

uniform float flap_amount = 0.35;
uniform float flap_speed = 1.4;
uniform float wing_from = 0.2;

void vertex() {
	float ph = INSTANCE_CUSTOM.x;
	float s = max(length(MODEL_MATRIX[0].xyz), 0.001);
	float t = fract(TIME * INSTANCE_CUSTOM.y + ph);
	float w = max(abs(VERTEX.z) - wing_from, 0.0);
	VERTEX.y += sin(TIME * flap_speed + ph * 20.0 - abs(VERTEX.z) * 1.5) * w * flap_amount;
	VERTEX.x += (t - 0.5) * INSTANCE_CUSTOM.z / s;
	VERTEX.y += sin(TIME * 0.3 + ph * 9.0) * 0.6 / s;
}

void fragment() {
	ALBEDO = pow(COLOR.rgb, vec3(2.2));
	ROUGHNESS = 0.7;
	RIM = 0.5;
	RIM_TINT = 0.3;
	EMISSION = ALBEDO * 0.12;
}
