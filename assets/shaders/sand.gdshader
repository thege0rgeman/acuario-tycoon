shader_type spatial;
// Arena low-poly (normales planas de la malla) con cáusticas de luz animadas.
// Cáusticas: patrón procedural barato (3 iteraciones), en coordenadas del mundo.

uniform vec3 caustic_color : source_color = vec3(0.75, 0.95, 1.0);
// Tono cálido sobre el color de data/config.json
uniform vec3 warm_tint = vec3(1.04, 0.9, 0.7);
uniform float caustic_strength = 0.24;
uniform float caustic_scale = 0.42;
uniform float caustic_speed = 0.35;

varying vec3 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

// Dos familias de líneas onduladas que se cruzan: red de luz tipo cáustica.
float caustic(vec2 p, float t) {
	float a = sin(p.x + 1.6 * sin(p.y * 0.9 + t) + 0.8 * sin(p.y * 1.7 - t * 0.7));
	float b = sin(p.y + 1.6 * sin(p.x * 0.8 - t * 0.9) + 0.8 * sin(p.x * 1.9 + t * 0.6));
	float la = pow(1.0 - abs(a), 9.0);
	float lb = pow(1.0 - abs(b), 9.0);
	return clamp(la + lb + la * lb * 2.0, 0.0, 1.0);
}

void fragment() {
	// El color por vértice viene en sRGB: se pasa a lineal.
	ALBEDO = pow(COLOR.rgb, vec3(2.2)) * warm_tint;
	ROUGHNESS = 1.0;
	vec2 p = world_pos.xz * caustic_scale;
	float c = caustic(p * 2.2, TIME * caustic_speed);
	// Las cáusticas se apagan lejos del centro (fuera de la zona de juego).
	float fade = 1.0 - smoothstep(30.0, 46.0, max(abs(world_pos.x), abs(world_pos.z)));
	EMISSION = caustic_color * c * caustic_strength * fade;
}
