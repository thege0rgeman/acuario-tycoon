extends RefCounted
## Piezas de UI reutilizables (tarjetas, etiquetas, colores) y formato de números.
## Uso: const UI = preload("res://scripts/ui/ui_kit.gd")

const COLOR_ACCENT := Color("#3fe0c5")
const COLOR_WARN := Color("#ff7a6b")
const COLOR_POSITIVE := Color("#7ce38b")
const COLOR_MONEY := Color("#ffc857")
const COLOR_SCIENCE := Color("#88ccff")
const COLOR_TEXT := Color("#e6f2f8")
const COLOR_DIM := Color("#8fb0c4")


## Formato español: coma decimal y espacio antes del sufijo.
## 0.5 -> "0,5", 1234 -> "1,2 K", 43000 -> "43,0 K", 2500000 -> "2,5 M", 1e9 -> "1,0 B".
static func fmt(v: float) -> String:
	var suffixes := ["", "K", "M", "B", "T"]
	var i := 0
	var x := absf(v)
	while x >= 1000.0 and i < suffixes.size() - 1:
		x /= 1000.0
		i += 1
	# 999.96 K redondearía a "1000,0 K": se pasa al sufijo siguiente
	if i > 0 and x >= 999.95 and i < suffixes.size() - 1:
		x /= 1000.0
		i += 1
	var prefix := "-" if v < 0 else ""
	if i == 0:
		# Por debajo de 100 se muestra un decimal si hace falta (2,4 de Agua, 7,5 $).
		if x < 100.0 and absf(x - roundf(x)) >= 0.05:
			return prefix + dec(x)
		return prefix + str(int(round(x)))
	return prefix + dec(x) + " " + suffixes[i]


## Corto, para la barra superior: sin decimales a partir de 10 y sin espacio ("196K", "2,5M", "7,5").
static func fmt_short(v: float) -> String:
	var suffixes := ["", "K", "M", "B", "T"]
	var i := 0
	var x := absf(v)
	while x >= 999.5 and i < suffixes.size() - 1:
		x /= 1000.0
		i += 1
	var prefix := "-" if v < 0 else ""
	var num := str(int(round(x))) if x >= 10.0 or absf(x - roundf(x)) < 0.05 else dec(x)
	return prefix + num + suffixes[i]


## Texto de los datos listo para el jugador: quita las notas técnicas entre paréntesis
## ("(Fase 4b)", "(investigación en la Fase 4b)", "§17"...).
static func player_text(t: String) -> String:
	var re := RegEx.new()
	re.compile("\\s*\\([^)]*(Fase|§|ECONOMIA|PROPUESTA)[^)]*\\)")
	var out := re.sub(t, "", true)
	re.compile("\\s*(Fase \\w+|§\\s*\\d+)")
	return re.sub(out, "", true).strip_edges()


## Número con un decimal y coma: 2.45 -> "2,5".
static func dec(x: float, decimals: int = 1) -> String:
	return (("%." + str(decimals) + "f") % x).replace(".", ",")


## 75 -> "1:15", 8 -> "8 s"
static func fmt_time(seconds: float) -> String:
	var s := int(ceil(seconds))
	if s < 60:
		return "%d s" % s
	return "%d:%02d" % [s / 60, s % 60]


## "Requiere sala 4: Laboratorio de biología"
static func room_lock_text(room_number: int) -> String:
	return "Requiere sala %d: %s" % [room_number, GameState.room_data(room_number).get("name", "?")]


static func card() -> PanelContainer:
	var c := PanelContainer.new()
	c.theme_type_variation = &"Card"
	return c


## `wrap`: el texto salta de línea en vez de ensanchar la tarjeta (úsalo en tarjetas).
static func label(text: String, variation: StringName = &"", color: Color = Color(0, 0, 0, 0), wrap: bool = false) -> Label:
	var l := Label.new()
	l.text = text
	if wrap:
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	if variation != &"":
		l.theme_type_variation = variation
	if color.a > 0.0:
		l.add_theme_color_override("font_color", color)
	return l


## Botón de ancho fijo: el texto se recorta en vez de ensanchar la fila.
static func fixed_button(text: String, width: float = 270.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(width, 100)
	b.clip_text = true
	b.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return b


## Cuadrado de color que hace de icono mientras no hay arte.
static func swatch(color: Color, side: float = 110.0) -> ColorRect:
	var r := ColorRect.new()
	r.color = color
	r.custom_minimum_size = Vector2(side, side)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return r
