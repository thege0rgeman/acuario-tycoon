shader_type spatial;
// Ventanas de la Estación Abisal (ARTE.md §10b). El color del vértice no es un color:
//   r = grupo / 32 (pasillo 0-15, franjas de la terraza 16+), g = orden de encendido (0..1),
//   b = azar de esa ventana (0..1): unas pocas quedan apagadas y otras parpadean.
// lit[grupo] dice hasta dónde está encendido cada grupo (0 = apagado, 1 = entero): animando ese
// valor, las luces se encienden en cadena desde la sala anterior.

uniform float lit[24];
uniform vec3 dark : source_color = vec3(0.169, 0.298, 0.337);   // #2B4C56 apagada
uniform vec3 warm : source_color = vec3(1.0, 0.74, 0.42);       // luz cálida de dentro (no blanca)
uniform float glow = 1.25;
uniform float off_share = 0.16;      // parte de ventanas que siguen apagadas
uniform float flicker_share = 0.07;  // parte de ventanas que parpadean

varying float v_on;
varying float v_rand;

void vertex() {
	int g = clamp(int(round(COLOR.r * 32.0)), 0, 23);
	// Cada ventana se enciende con un pequeño fundido al pasarle el frente de luz
	v_on = clamp((lit[g] - COLOR.g) * 12.0, 0.0, 1.0);
	v_rand = COLOR.b;
}

void fragment() {
	float on = v_on;
	if (v_rand < off_share) {
		on = 0.0;
	} else if (v_rand < off_share + flicker_share) {
		// Parpadeo: casi siempre encendida, con cortes breves y a destiempo
		float t = TIME * (1.3 + v_rand * 5.0) + v_rand * 40.0;
		float cut = step(0.82, fract(t)) * step(0.5, fract(t * 0.37));
		on *= 1.0 - cut * 0.85;
	}
	// Cada ventana con un tono algo distinto (unas más doradas, otras más anaranjadas)
	vec3 w = warm * mix(vec3(1.0, 0.94, 0.88), vec3(1.0, 1.04, 1.1), fract(v_rand * 7.3));
	ALBEDO = mix(dark, w * 0.5, on);
	ROUGHNESS = 0.25;
	EMISSION = w * glow * on;
}
