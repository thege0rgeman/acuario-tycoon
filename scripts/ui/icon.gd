extends Control
## Icono vectorial sencillo dibujado por código (sin imágenes): se ve nítido a cualquier
## tamaño. Tipos: money, science, popularity, attraction, electricity, water, light, warning, gear.

const UI = preload("res://scripts/ui/ui_kit.gd")

var kind := "money"
var color := Color.WHITE


static func make(icon_kind: String, icon_color: Color, side: float) -> Control:
	var icon: Control = load("res://scripts/ui/icon.gd").new()
	icon.kind = icon_kind
	icon.color = icon_color
	icon.custom_minimum_size = Vector2(side, side)
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return icon


func _draw() -> void:
	var s := minf(size.x, size.y)
	var c := size / 2.0
	var dark := Color(0.04, 0.12, 0.18)
	match kind:
		"money":
			# Moneda con borde y "$"
			draw_circle(c, s * 0.46, color.darkened(0.25))
			draw_circle(c, s * 0.38, color)
			_text("$", c, s * 0.62, dark)
		"science":
			# Matraz
			var neck := s * 0.12
			var pts := PackedVector2Array([
				c + Vector2(-neck, -s * 0.42), c + Vector2(neck, -s * 0.42), c + Vector2(neck, -s * 0.1),
				c + Vector2(s * 0.4, s * 0.38), c + Vector2(-s * 0.4, s * 0.38), c + Vector2(-neck, -s * 0.1)])
			draw_colored_polygon(pts, color.darkened(0.3))
			var liquid := PackedVector2Array([
				c + Vector2(-s * 0.22, s * 0.08), c + Vector2(s * 0.22, s * 0.08),
				c + Vector2(s * 0.36, s * 0.34), c + Vector2(-s * 0.36, s * 0.34)])
			draw_colored_polygon(liquid, color)
			draw_circle(c + Vector2(-s * 0.05, s * 0.2), s * 0.05, color.lightened(0.6))
		"warning":
			# Triángulo de aviso con "!"
			draw_colored_polygon(PackedVector2Array([c + Vector2(0, -s * 0.44), c + Vector2(s * 0.46, s * 0.38),
				c + Vector2(-s * 0.46, s * 0.38)]), color)
			draw_rect(Rect2(c + Vector2(-s * 0.05, -s * 0.18), Vector2(s * 0.1, s * 0.3)), dark)
			draw_circle(c + Vector2(0, s * 0.24), s * 0.06, dark)
		"popularity":
			draw_colored_polygon(_star(c, s * 0.48, s * 0.21, 5), color)
		"attraction":
			# Pez
			var body := PackedVector2Array()
			for i in 12:
				var a := TAU * i / 12.0
				body.append(c + Vector2(cos(a) * s * 0.3 + s * 0.08, sin(a) * s * 0.2))
			draw_colored_polygon(body, color)
			draw_colored_polygon(PackedVector2Array([c + Vector2(-s * 0.18, 0), c + Vector2(-s * 0.46, -s * 0.22),
				c + Vector2(-s * 0.46, s * 0.22)]), color.darkened(0.2))
			draw_circle(c + Vector2(s * 0.24, -s * 0.04), s * 0.05, dark)
		"electricity":
			draw_colored_polygon(PackedVector2Array([c + Vector2(s * 0.08, -s * 0.46), c + Vector2(-s * 0.26, s * 0.06),
				c + Vector2(-s * 0.02, s * 0.06), c + Vector2(-s * 0.1, s * 0.46), c + Vector2(s * 0.26, -s * 0.08),
				c + Vector2(s * 0.02, -s * 0.08)]), color)
		"water":
			var drop := PackedVector2Array([c + Vector2(0, -s * 0.46)])
			for i in 13:
				var a := PI * 1.15 * i / 12.0 - PI * 0.075
				drop.append(c + Vector2(cos(a) * s * 0.3, sin(a) * s * 0.3 + s * 0.12))
			draw_colored_polygon(drop, color)
			draw_circle(c + Vector2(-s * 0.1, s * 0.12), s * 0.06, color.lightened(0.6))
		"gear":
			# Engranaje (ajustes)
			for i in 8:
				var a := TAU * i / 8.0
				var d := Vector2(cos(a), sin(a))
				var t := Vector2(-d.y, d.x)
				draw_colored_polygon(PackedVector2Array([c + d * s * 0.3 - t * s * 0.08, c + d * s * 0.46 - t * s * 0.06,
					c + d * s * 0.46 + t * s * 0.06, c + d * s * 0.3 + t * s * 0.08]), color)
			draw_circle(c, s * 0.34, color)
			draw_circle(c, s * 0.14, dark)
		"light":
			# Bombilla con rayos
			draw_circle(c + Vector2(0, -s * 0.06), s * 0.26, color)
			draw_rect(Rect2(c + Vector2(-s * 0.12, s * 0.18), Vector2(s * 0.24, s * 0.2)), color.darkened(0.4))
			for i in 5:
				var a := PI + PI * i / 4.0
				var d := Vector2(cos(a), sin(a))
				draw_line(c + Vector2(0, -s * 0.06) + d * s * 0.33, c + Vector2(0, -s * 0.06) + d * s * 0.46, color, maxf(1.5, s * 0.06))


func _text(t: String, center: Vector2, font_size: float, col: Color) -> void:
	var font := get_theme_default_font()
	var fs := int(font_size)
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, center + Vector2(-w / 2.0, fs * 0.36), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


static func _star(c: Vector2, outer: float, inner: float, points: int) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in points * 2:
		var r := outer if i % 2 == 0 else inner
		var a := -PI / 2.0 + PI * i / points
		pts.append(c + Vector2(cos(a), sin(a)) * r)
	return pts
