shader_type canvas_item;
// Viñeta por encima del mundo (y por debajo del HUD): el centro queda limpio y algo más
// cálido; la oscuridad azul solo llega a los bordes, como si el agua se tragara la luz.

uniform vec3 deep_color : source_color = vec3(0.01, 0.06, 0.1);
uniform vec3 warm_color : source_color = vec3(1.0, 0.86, 0.62);
uniform float warm_amount = 0.05;
uniform float strength = 0.9;

void fragment() {
	vec2 d = (UV - vec2(0.5)) * vec2(1.0, 1.2);
	float r = length(d);
	float v = smoothstep(0.28, 0.8, r);
	float warm = (1.0 - smoothstep(0.0, 0.38, r)) * warm_amount;
	vec3 col = mix(warm_color, deep_color, v);
	COLOR = vec4(col, max(warm, v * strength));
}
