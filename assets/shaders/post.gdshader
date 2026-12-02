shader_type canvas_item;
// Pase final de pantalla (por encima del mundo y por debajo del HUD), ARTE.md §3:
//  1. Tilt-shift: desenfoque suave en la franja de arriba y de abajo (efecto maqueta).
//     tilt_shift = 0 lo desactiva (calidad baja): entonces no se lee ningún mipmap extra.
//  2. Gradación de color: algo más de contraste y de saturación en los tonos medios.
//  3. Agua: el centro tira a turquesa apagado (#2D6E73) y los bordes se hunden en azul
//     profundo (#06202E): viñeta suave, sin bordes visibles.

uniform sampler2D screen_tex : hint_screen_texture, filter_linear_mipmap;
uniform float tilt_shift = 1.0;
uniform float tilt_band = 0.55;      // fracción central de la altura que queda nítida
uniform float tilt_max_lod = 2.6;    // desenfoque máximo en el borde de arriba/abajo
uniform float contrast = 1.08;
uniform float mid_saturation = 0.16;
uniform vec3 water_deep : source_color = vec3(0.0235, 0.1255, 0.1804);
uniform vec3 water_center : source_color = vec3(0.176, 0.431, 0.451);
uniform float center_tint = 0.03;
uniform float vignette = 0.92;

vec3 blurred(vec2 uv, float lod, vec2 pixel) {
	vec2 px = pixel * exp2(lod) * 0.75;
	vec3 c = textureLod(screen_tex, uv, lod).rgb * 0.4;
	c += textureLod(screen_tex, uv + vec2(px.x, px.y), lod).rgb * 0.15;
	c += textureLod(screen_tex, uv + vec2(-px.x, px.y), lod).rgb * 0.15;
	c += textureLod(screen_tex, uv + vec2(px.x, -px.y), lod).rgb * 0.15;
	c += textureLod(screen_tex, uv + vec2(-px.x, -px.y), lod).rgb * 0.15;
	return c;
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec3 col;
	float band = smoothstep(tilt_band * 0.5, 0.5, abs(uv.y - 0.5));
	if (tilt_shift > 0.5 && band > 0.001) {
		col = blurred(uv, band * band * tilt_max_lod, SCREEN_PIXEL_SIZE);
	} else {
		col = textureLod(screen_tex, uv, 0.0).rgb;
	}
	// Gradación: contraste alrededor del gris medio y saturación en los tonos medios
	col = clamp((col - 0.5) * contrast + 0.5, 0.0, 1.0);
	float lum = dot(col, vec3(0.299, 0.587, 0.114));
	float mids = 1.0 - abs(lum - 0.5) * 2.0;
	col = mix(vec3(lum), col, 1.0 + mid_saturation * mids);
	// Agua: turquesa suave hacia el centro y azul profundo en los bordes
	// Distancia al centro en una pantalla vertical: los lados (cerca) cuentan tanto como arriba/abajo.
	vec2 d = (UV - vec2(0.5)) * vec2(2.0, 1.9);
	float r = length(d);
	col = mix(col, water_center, center_tint * (1.0 - smoothstep(0.2, 0.9, r)));
	float v = smoothstep(0.45, 1.25, r) * vignette;
	col = mix(col, water_deep, v);
	COLOR = vec4(clamp(col, 0.0, 1.0), 1.0);
}
