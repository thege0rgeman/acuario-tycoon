shader_type spatial;
// Peces en MultiMesh: todo el movimiento se calcula aquí (sin coste por pez en la CPU).
// El transform de cada instancia es el centro del arrecife (y el tamaño del pez).
// INSTANCE_CUSTOM = (fase, velocidad angular en rad/s, radio de la órbita, altura).
// El modelo mira hacia +X; la cola está en -X.

uniform float glow = 0.0;          // brillo propio de la especie (T6)
uniform float wag_speed = 9.0;
uniform float wag_amount = 0.18;

void vertex() {
	float phase = INSTANCE_CUSTOM.x;
	float speed = INSTANCE_CUSTOM.y;
	float radius = INSTANCE_CUSTOM.z;
	float height = INSTANCE_CUSTOM.w;
	float s = length(MODEL_MATRIX[0].xyz);

	// Cola: ondulación lateral que crece hacia atrás
	float back = clamp(-VERTEX.x * 1.6, 0.0, 1.0);
	VERTEX.z += sin(TIME * wag_speed + phase * 7.0 + VERTEX.x * 3.0) * wag_amount * back;

	// Órbita (algo elíptica y ondulada) alrededor del centro del arrecife
	float ang = phase + TIME * speed;
	float r = radius * (1.0 + 0.12 * sin(ang * 2.0 + phase));
	vec3 offset = vec3(cos(ang) * r, height + 0.25 * sin(ang * 3.0 + phase * 2.0), sin(ang) * r);
	// Dirección de avance: tangente a la órbita
	vec3 fwd = normalize(vec3(-sin(ang), 0.0, cos(ang)) * sign(speed));
	vec3 side = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
	mat3 rot = mat3(fwd, vec3(0.0, 1.0, 0.0), -side);
	VERTEX = rot * VERTEX + offset / max(s, 0.001);
	NORMAL = rot * NORMAL;
}

void fragment() {
	// En una MultiMesh, COLOR ya lleva el color de la instancia (variación de tono).
	// Los peces son joyas (ARTE.md §1): la saturación sube. Los dibujos oscuros (bordes del payaso,
	// paleta del cirujano, motas del globo) se quedan oscuros para que se lean.
	vec3 c = COLOR.rgb;
	float l = dot(c, vec3(0.299, 0.587, 0.114));
	c = clamp(mix(vec3(l), c, 1.35), 0.0, 1.0);
	vec3 base = pow(c, vec3(2.2));
	ALBEDO = base;
	ROUGHNESS = 0.6;
	RIM = 0.5;  // rim light turquesa (ARTE.md §3)
	RIM_TINT = 0.25;
	EMISSION = base * (0.18 + glow * COLOR.a);  // un poco de luz propia: se leen bajo el agua
}
