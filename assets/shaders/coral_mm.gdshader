shader_type spatial;
// Corales en MultiMesh (una por tier y tramo de salas). Que parezcan vivos y bajo el agua (ARTE.md §5b):
//   - degradado de base oscura a puntas brillantes (COLOR.a = 0 base .. 1 punta) y contraluz suave;
//   - cáusticas de luz que se mueven por encima; vaivén con la corriente;
//   - pólipos que se abren y cierran (CUSTOM0.xyz: hacia dónde se recoge cada tentáculo);
//   - con cada estrella, más ramas (CUSTOM0.w = estrellas que necesita la pieza) y más brillo.
// INSTANCE_CUSTOM = (blanqueamiento 0..1, en construcción 0/1, fase, estrellas 0..5).
// glow, pulse y sway son del tier (uniforms del material).

uniform float glow = 0.0;      // brillo propio
uniform float pulse = 0.0;     // 0 = brillo fijo, 1 = late
uniform float sway = 0.0;      // balanceo con la corriente
uniform vec3 bleach_color : source_color = vec3(0.93, 0.92, 0.88);
uniform vec3 caustic_color : source_color = vec3(0.62, 0.95, 1.0);

varying float v_bleach;
varying float v_building;
varying float v_phase;
varying float v_stars;
varying float v_height;
varying vec3 v_world;

void vertex() {
	v_bleach = INSTANCE_CUSTOM.x;
	v_building = INSTANCE_CUSTOM.y;
	v_phase = INSTANCE_CUSTOM.z;
	v_stars = INSTANCE_CUSTOM.w;
	v_height = clamp(VERTEX.y, 0.0, 1.2);
	if (CUSTOM0.w > v_stars + 0.5) {
		VERTEX = vec3(0.0);  // rama que aún no tiene sus estrellas: triángulo vacío
	} else {
		// Pólipos: se recogen y se abren despacio, cada uno a su ritmo
		float open = 0.5 + 0.5 * sin(TIME * 0.9 + v_phase + (VERTEX.x + VERTEX.z) * 9.0);
		VERTEX += CUSTOM0.xyz * (1.0 - open) * 0.8;
		float h = max(VERTEX.y, 0.0);
		VERTEX.x += sin(TIME * 1.3 + v_phase + VERTEX.z * 2.0) * sway * h * h * 0.06;
		VERTEX.z += sin(TIME * 1.1 + v_phase * 1.7 + VERTEX.x * 2.0) * sway * h * h * 0.035;
	}
	v_world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	// Más saturados que el resto de la escena: los corales son los protagonistas.
	float lum = dot(base, vec3(0.3, 0.59, 0.11));
	base = max(mix(vec3(lum), base, 1.6), vec3(0.0));
	float tip = clamp(COLOR.a, 0.0, 1.0);
	// Degradado: base oscura, puntas brillantes
	base *= mix(0.5, 1.25, clamp(tip * 0.7 + v_height * 0.45, 0.0, 1.0));
	vec3 c = mix(base, bleach_color, v_bleach);
	c *= 1.0 - v_building * 0.55;
	ALBEDO = c;
	ROUGHNESS = 0.8;
	RIM = 0.55;  // rim light turquesa (ARTE.md §3)
	RIM_TINT = 0.25;
	// Contraluz: la luz los atraviesa un poco (tejido translúcido)
	BACKLIGHT = c * 0.45;
	float alive = (1.0 - v_bleach) * (1.0 - v_building);
	float star_glow = 1.0 + v_stars * 0.18;
	float beat = mix(1.0, 0.55 + 0.45 * sin(TIME * 2.2 + v_phase), pulse);
	EMISSION = base * glow * beat * alive * star_glow * (0.12 + tip * tip * 1.1);
	EMISSION += c * (0.12 + 0.03 * v_stars) * (1.0 - v_building);
	// Cáusticas: red de luz que se mueve por las caras que miran arriba
	vec2 p = v_world.xz * 1.7;
	float c1 = sin(p.x + TIME * 0.9 + sin(p.y * 1.3 + TIME * 0.6) * 1.4);
	float c2 = sin(p.y * 1.1 - TIME * 0.7 + sin(p.x * 0.9 - TIME * 0.5) * 1.4);
	float caus = pow(clamp(1.0 - abs(c1 + c2) * 0.5, 0.0, 1.0), 6.0);
	float up = clamp((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y, 0.0, 1.0);
	EMISSION += caustic_color * caus * up * 0.3;
}
