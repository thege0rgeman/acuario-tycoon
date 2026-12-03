shader_type spatial;
// Cuerpos de los equipos (MultiMesh, equipment_models.gd). Alfa del color por vértice:
//   1 = pieza normal · 0 = brilla con el color del recurso · 0,5 = piloto de estado.
// INSTANCE_CUSTOM = (piloto r, g, b, encendido 0..1): verde, ámbar o rojo según la salud.

varying vec4 v_custom;

void vertex() {
	v_custom = INSTANCE_CUSTOM;
}

void fragment() {
	vec3 c = pow(COLOR.rgb, vec3(2.2));
	float flag = COLOR.a;
	ALBEDO = c;
	ROUGHNESS = 0.6;
	METALLIC = 0.15;
	RIM = 0.5;
	RIM_TINT = 0.3;
	if (flag < 0.25) {
		// Brillo del recurso (anillo, franjas): se apaga si el equipo está roto
		EMISSION = c * 2.2 * v_custom.a;
		ALBEDO = c * mix(0.35, 1.0, v_custom.a);
	} else if (flag < 0.75) {
		vec3 p = v_custom.rgb;
		ALBEDO = p * 0.6;
		EMISSION = p * 2.6;
	}
}
