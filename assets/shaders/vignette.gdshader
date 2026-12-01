shader_type canvas_item;
// Viñeta y tinte azul verdoso por encima del mundo (y por debajo del HUD):
// oscurece los bordes como si el agua se tragara la luz.

uniform vec3 deep_color : source_color = vec3(0.01, 0.07, 0.09);
uniform vec3 tint_color : source_color = vec3(0.1, 0.45, 0.45);
uniform float tint_amount = 0.07;
uniform float strength = 0.8;

void fragment() {
	vec2 d = (UV - vec2(0.5)) * vec2(1.0, 1.25);
	float v = smoothstep(0.32, 0.85, length(d));
	vec3 col = mix(tint_color, deep_color, v);
	COLOR = vec4(col, tint_amount + v * strength * (1.0 - tint_amount));
}
