shader_type spatial;
// Ventanas de la Estación Abisal (ARTE.md §10b). El color del vértice no es un color:
//   r = grupo / 32 (pasillo 0-15, franjas de la terraza 16+), g = orden de encendido (0..1).
// lit[grupo] dice hasta dónde está encendido cada grupo (0 = apagado, 1 = entero): animando ese
// valor, las luces se encienden en cadena desde la sala anterior.

uniform float lit[24];
uniform vec3 dark : source_color = vec3(0.169, 0.298, 0.337);   // #2B4C56 apagada
uniform vec3 warm : source_color = vec3(1.0, 0.86, 0.6);        // luz de dentro
uniform float glow = 2.2;

varying float v_on;

void vertex() {
	int g = clamp(int(round(COLOR.r * 32.0)), 0, 23);
	// Cada ventana se enciende con un pequeño fundido al pasarle el frente de luz
	v_on = clamp((lit[g] - COLOR.g) * 12.0, 0.0, 1.0);
}

void fragment() {
	vec3 d = dark;
	vec3 w = warm;
	ALBEDO = mix(d, w * 0.6, v_on);
	ROUGHNESS = 0.25;
	EMISSION = w * glow * v_on;
}
