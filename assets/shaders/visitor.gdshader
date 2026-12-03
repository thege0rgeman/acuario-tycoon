shader_type spatial;
// Visitantes (ARTE.md §6): personitas en una MultiMesh. La posición la pone el script; aquí, el paso
// (piernas y un pequeño bote) y el color de su grupo.
// INSTANCE_CUSTOM = (color del grupo r, g, b, fase 0..1). COLOR.a = 1 en camiseta y gorra (color del grupo).

varying vec3 v_group;
varying float v_mark;

void vertex() {
	v_group = INSTANCE_CUSTOM.rgb;
	v_mark = COLOR.a;
	float step_t = TIME * 8.0 + INSTANCE_CUSTOM.a * 6.2832;
	if (VERTEX.y < 0.07) {
		VERTEX.z += sin(step_t) * sign(VERTEX.x) * (0.07 - VERTEX.y) * 0.9;
	}
	VERTEX.y += abs(sin(step_t)) * 0.012;
}

void fragment() {
	vec3 c = mix(COLOR.rgb, v_group, v_mark);
	ALBEDO = pow(c, vec3(2.2));
	ROUGHNESS = 0.8;
	RIM = 0.4;
	RIM_TINT = 0.25;
	EMISSION = ALBEDO * (0.15 + 0.25 * v_mark);  // el color del grupo se lee de lejos
}
