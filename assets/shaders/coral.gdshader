shader_type spatial;
// Corales: color por vértice (sRGB), blanqueamiento según la salud, oscurecidos mientras se
// construyen y brillo (fijo o que late) para los tiers 5 y 6. Un solo material para todos;
// cada coral cambia sus valores con "instance uniform" (sin materiales duplicados).

instance uniform float bleach = 0.0;      // 0 = sano, 1 = blanco
instance uniform float building = 0.0;    // 1 = en construcción (más oscuro)
instance uniform float glow = 0.0;        // intensidad del brillo propio
instance uniform float pulse = 0.0;       // 0 = brillo fijo, 1 = late
instance uniform float phase = 0.0;       // desfase del latido
instance uniform float sway = 0.0;        // balanceo con la corriente (abanicos, ramas)

uniform vec3 bleach_color : source_color = vec3(0.93, 0.92, 0.88);

void vertex() {
	// Las puntas (más altas) se balancean un poco con la corriente.
	float h = max(VERTEX.y, 0.0);
	VERTEX.x += sin(TIME * 1.3 + phase + VERTEX.z * 2.0) * sway * h * h * 0.06;
}

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	// Más saturados que el resto de la escena: los corales son los protagonistas.
	float lum = dot(base, vec3(0.3, 0.59, 0.11));
	base = max(mix(vec3(lum), base, 1.6), vec3(0.0));
	vec3 c = mix(base, bleach_color, bleach);
	c *= 1.0 - building * 0.55;
	ALBEDO = c;
	ROUGHNESS = 0.85;
	RIM = 0.55;  // rim light turquesa (ARTE.md §3)
	RIM_TINT = 0.25;
	float beat = mix(1.0, 0.55 + 0.45 * sin(TIME * 2.2 + phase), pulse);
	// El brillo se apaga al blanquearse; las partes claras (puntas) brillan más.
	float tip = clamp(COLOR.a, 0.0, 1.0);
	EMISSION = base * glow * beat * (1.0 - bleach) * (1.0 - building) * (0.4 + tip);
	EMISSION += c * 0.16 * (1.0 - building);  // un poco de luz propia para que no se apaguen con la niebla
}
