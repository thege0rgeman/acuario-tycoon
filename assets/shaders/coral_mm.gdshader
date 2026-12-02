shader_type spatial;
// Corales en MultiMesh (una por tier): como coral.gdshader, pero los valores de cada coral
// llegan en INSTANCE_CUSTOM = (blanqueamiento 0..1, en construcción 0/1, fase, -).
// glow, pulse y sway son del tier (uniforms del material).

uniform float glow = 0.0;      // brillo propio
uniform float pulse = 0.0;     // 0 = brillo fijo, 1 = late
uniform float sway = 0.0;      // balanceo con la corriente
uniform vec3 bleach_color : source_color = vec3(0.93, 0.92, 0.88);

varying float v_bleach;
varying float v_building;
varying float v_phase;

void vertex() {
	v_bleach = INSTANCE_CUSTOM.x;
	v_building = INSTANCE_CUSTOM.y;
	v_phase = INSTANCE_CUSTOM.z;
	float h = max(VERTEX.y, 0.0);
	VERTEX.x += sin(TIME * 1.3 + v_phase + VERTEX.z * 2.0) * sway * h * h * 0.06;
}

void fragment() {
	vec3 base = pow(COLOR.rgb, vec3(2.2));
	// Más saturados que el resto de la escena: los corales son los protagonistas.
	float lum = dot(base, vec3(0.3, 0.59, 0.11));
	base = max(mix(vec3(lum), base, 1.6), vec3(0.0));
	vec3 c = mix(base, bleach_color, v_bleach);
	c *= 1.0 - v_building * 0.55;
	ALBEDO = c;
	ROUGHNESS = 0.85;
	RIM = 0.55;  // rim light turquesa (ARTE.md §3)
	RIM_TINT = 0.25;
	float beat = mix(1.0, 0.55 + 0.45 * sin(TIME * 2.2 + v_phase), pulse);
	float tip = clamp(COLOR.a, 0.0, 1.0);
	EMISSION = base * glow * beat * (1.0 - v_bleach) * (1.0 - v_building) * (0.4 + tip);
	EMISSION += c * 0.16 * (1.0 - v_building);
}
