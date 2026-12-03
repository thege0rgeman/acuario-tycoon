shader_type spatial;
// Tanque transparente de las depuradoras (MultiMesh). Alfa del color: 0 = cristal, 1 = agua que
// gira dentro, con remolinos que van más rápido cuanto más produce el equipo.
// INSTANCE_CUSTOM.x = velocidad del remolino, .y = en marcha (0..1).
render_mode blend_mix, depth_draw_never, cull_back, shadows_disabled;

uniform vec3 glass_tint : source_color = vec3(0.62, 0.95, 0.92);

varying vec3 v_local;
varying vec2 v_custom;

void vertex() {
	v_local = VERTEX;
	v_custom = INSTANCE_CUSTOM.xy;
}

void fragment() {
	float fres = pow(1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0), 2.5);
	if (COLOR.a > 0.5) {
		// Agua: bandas en espiral que giran alrededor del eje del tanque
		vec3 w = pow(COLOR.rgb, vec3(2.2));
		float ang = atan(v_local.z + 0.1, v_local.x + 0.1);
		float swirl = 0.5 + 0.5 * sin(ang * 3.0 + v_local.y * 9.0 - TIME * v_custom.x);
		float on = v_custom.y;
		ALBEDO = w * (0.6 + 0.4 * swirl);
		EMISSION = w * (0.25 + 0.75 * swirl * swirl) * (0.3 + 0.7 * on);
		ALPHA = 0.5 + 0.2 * swirl;
	} else {
		ALBEDO = glass_tint;
		EMISSION = glass_tint * fres * 0.2;
		ROUGHNESS = 0.05;
		SPECULAR = 0.8;
		ALPHA = clamp(0.06 + fres * 0.6, 0.0, 1.0);
	}
}
