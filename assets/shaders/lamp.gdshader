shader_type spatial;
// Bombillas de los focos (MultiMesh): el color de la instancia dice si están encendidas.
// COLOR.rgb = color, COLOR.a = encendida (1) o apagada (0).

void fragment() {
	ALBEDO = COLOR.rgb;
	EMISSION = COLOR.rgb * COLOR.a * 1.4;
	ROUGHNESS = 0.4;
}
