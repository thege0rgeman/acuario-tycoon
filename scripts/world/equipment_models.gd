extends RefCounted
## Modelos low-poly de los equipos (generados por código, cacheados por tipo).
## Todo en "espacio del modelo" (sin escalar); quien los usa aplica scale_for(tier).
## Los usan el mundo (equipment_view.gd) y las miniaturas de la interfaz.
## Se reconocen por la silueta y el color del recurso (ARTE.md §5c):
##   - Electricidad: turbina mareomotriz con aspas dentro de una jaula, cables y anillo amarillo
##     encendido (las aspas van aparte: giran).
##   - Agua: depuradora con tanque transparente donde el agua gira (tank(), aparte), bomba,
##     tuberías y burbujas, en azul.
##   - Luz: brazo de foco en naranja cálido; la lente y el cono de luz van aparte (se encienden).
##   - Cámara de descompresión: cápsula con ojos de buey.
## Todos llevan un piloto de estado (verde, ámbar o rojo según su salud) y el tier se nota: de T1
## sencillo y algo oxidado a T6 de alta tecnología, con brillos y piezas extra.
## Alfa del color por vértice (equipment.gdshader): 1 = pieza normal, 0 = brilla con el color del
## recurso (se apaga si el equipo está roto), 0,5 = piloto de estado (color de la instancia).

const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Palette = preload("res://scripts/world/palette.gd")

const METAL := Palette.METAL
const DARK := Color(0.22, 0.25, 0.3)
const RUST := Color("#8A5A3C")
const SIZE := 0.95
## Color de cada recurso en los equipos (el mismo que los iconos del HUD; ARTE.md §2)
const RESOURCE_COLORS := {
	"light": Color("#FF9A3C"),
	"water": Palette.WATER,
	"electricity": Palette.LIGHT,
	"rest": Palette.REST,
}
const DESATURATE := 0.55
const GLOW := 0.0
const PILOT := 0.5
const PILOT_OK := Color("#4CE06A")
## Eje de la turbina: mira a la cámara (en diagonal), así se ven girar las aspas.
const TURBINE_AXIS := Vector3(0.70710678, 0.0, 0.70710678)
const TURBINE_SIDE := Vector3(0.70710678, 0.0, -0.70710678)

static var _cache: Dictionary = {}


static func scale_for(tier: int) -> float:
	return (0.8 + 0.08 * tier) * SIZE  # los tiers altos, más grandes


static func muted(c: Color) -> Color:
	var lum := c.get_luminance()
	return c.lerp(Color(lum, lum, lum), DESATURATE).darkened(0.12)


## Metal según el tier: T1 algo oxidado, T6 cromado.
static func metal(tier: int) -> Color:
	if tier <= 2:
		return METAL.lerp(RUST, 0.4 - 0.15 * (tier - 1))
	return METAL.lightened(0.06 * (tier - 3))


static func pole_height(tier: int) -> float:
	return 1.05 + tier * 0.1


static func heads(tier: int) -> int:
	return 1 + int(tier >= 4)


static func hub_position(tier: int) -> Vector3:
	return Vector3(0, 0.6 + tier * 0.04, 0)


static func cage_radius(tier: int) -> float:
	return 0.34 + tier * 0.015


static func tank_height(tier: int) -> float:
	return 0.55 + tier * 0.07


static func tank_radius(tier: int) -> float:
	return 0.24 + tier * 0.012


const TANK_CENTER := Vector3(-0.1, 0.0, -0.1)


static func bubble_position(tier: int) -> Vector3:
	return TANK_CENTER + Vector3(0, 0.2 + tank_height(tier) + 0.08, 0)


## Lámpara del brazo (punto) y hacia dónde apunta, para cada cabeza.
static func lamp(tier: int, k: int) -> Array:
	var n := heads(tier)
	var spread := 0.0 if n == 1 else (k - 0.5) * 0.7
	var tip := Vector3(0.38, pole_height(tier), 0.0)
	var dir := (Vector3(cos(spread), 0, sin(spread)) * 0.55 + Vector3(0, -1, 0)).normalized()
	var pos := tip + Vector3(cos(spread), 0, sin(spread)) * (0.0 if n == 1 else 0.14)
	return [pos, dir]


## Cuerpo del equipo (sin piezas móviles, ni lente, ni agua).
static func body(data: Dictionary) -> ArrayMesh:
	var id := str(data["id"])
	if _cache.has(id):
		return _cache[id]
	var tier := int(data.get("tier", 1))
	var color := muted(Color.from_string(str(data.get("color", "#ffffff")), Color.WHITE))
	var lp := LowPoly.new()
	var res := str(data["resource"])
	var accent: Color = RESOURCE_COLORS.get(res, Color.WHITE)
	var m := metal(tier)
	lp.box(Vector3(0, 0.05, 0), Vector3(1.0, 0.1, 1.0), DARK.lightened(0.2))  # losa
	if res != "rest":
		_tier_marks(lp, tier, accent)
	match res:
		"light":
			_lamp_arm(lp, tier, m, color, accent)
		"water":
			_filter(lp, tier, m, color, accent)
		"electricity":
			_generator(lp, tier, m, color, accent)
		_:
			_chamber(lp, color)
	if tier <= 2 and res != "rest":
		_rust(lp, tier)
	var mesh := lp.commit()
	_cache[id] = mesh
	return mesh


## Lente de los focos (una malla con todas las cabezas): se enciende con el color de la instancia.
static func bulbs(tier: int) -> ArrayMesh:
	var key := "bulbs_%d" % tier
	if not _cache.has(key):
		var lp := LowPoly.new()
		for k in heads(tier):
			var l := lamp(tier, k)
			var pos: Vector3 = l[0]
			var dir: Vector3 = l[1]
			lp.cylinder(pos + dir * 0.13, pos + dir * 0.15, 0.1 + tier * 0.008, 0.1 + tier * 0.008, Color.WHITE, 8)
		_cache[key] = lp.commit(false)
	return _cache[key]


## Cono de luz de cada cabeza, inclinado hasta el suelo (aditivo; UV.y 0 en el foco, 1 abajo).
static func cone(tier: int) -> ArrayMesh:
	var key := "cone_%d" % tier
	if not _cache.has(key):
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for k in heads(tier):
			var l := lamp(tier, k)
			var pos: Vector3 = l[0]
			var dir: Vector3 = l[1]
			var from := pos + dir * 0.15
			var length := (from.y - 0.12) / maxf(0.2, -dir.y)
			var m := CylinderMesh.new()
			m.top_radius = 0.1
			m.bottom_radius = 0.55 + tier * 0.06
			m.height = length
			m.radial_segments = 10
			m.rings = 0
			m.cap_top = false
			m.cap_bottom = false
			var xf := Transform3D(LowPoly._basis_towards(-dir), from + dir * length / 2.0)
			st.append_from(m, 0, xf)
		_cache[key] = st.commit()
	return _cache[key]


## Aspas de la turbina (giran alrededor de TURBINE_AXIS, en hub_position): más aspas con el tier.
static func turbine(tier: int, color: Color) -> ArrayMesh:
	var key := "turbine_%d" % tier
	if _cache.has(key):
		return _cache[key]
	var lp := LowPoly.new()
	var ax := TURBINE_AXIS
	lp.cylinder(-ax * 0.06, ax * 0.12, 0.08, 0.0, metal(tier).lightened(0.15), 6)
	var blades := 3 + int(tier >= 3) + int(tier >= 5)
	var length := cage_radius(tier) - 0.05
	var c := muted(color).lightened(0.3)
	for k in blades:
		var a := TAU * k / blades
		var dir := TURBINE_SIDE * cos(a) + Vector3.UP * sin(a)
		var side := TURBINE_SIDE * -sin(a) + Vector3.UP * cos(a)
		var twist := ax * 0.04
		lp.tri_double(dir * 0.05, dir * length + side * 0.07 + twist, dir * length - side * 0.03 - twist, c)
		lp.tri_double(dir * 0.05, dir * length - side * 0.03 - twist, dir * 0.05 - side * 0.05, c.darkened(0.15))
		if tier >= 5:
			lp.box(dir * length, Vector3(0.04, 0.04, 0.04), Color(c.r, c.g, c.b, GLOW))
	var mesh := lp.commit(false)
	_cache[key] = mesh
	return mesh


## Tanque transparente de la depuradora: cristal por fuera (alfa 0) y agua que gira por dentro
## (alfa 1), ya colocado (water_tank.gdshader).
static func tank(tier: int) -> ArrayMesh:
	var key := "tank_%d" % tier
	if not _cache.has(key):
		var lp := LowPoly.new()
		var r := tank_radius(tier)
		var h := tank_height(tier)
		var b := TANK_CENTER + Vector3(0, 0.2, 0)
		var water := Palette.WATER
		water.a = 1.0
		_tube(lp, b + Vector3(0, 0.03, 0), b + Vector3(0, h * 0.88, 0), r * 0.9, water, 12, true)
		var glass := Color(0.75, 0.95, 1.0, 0.0)
		_tube(lp, b, b + Vector3(0, h, 0), r, glass, 12, true)
		_cache[key] = lp.commit(false)
	return _cache[key]


## Tubo vertical de caras planas (con tapa arriba).
static func _tube(lp: LowPoly, a: Vector3, b: Vector3, r: float, col: Color, n: int, cap: bool) -> void:
	for i in n:
		var a1 := TAU * i / n
		var a2 := TAU * (i + 1) / n
		var d1 := Vector3(cos(a1), 0, sin(a1)) * r
		var d2 := Vector3(cos(a2), 0, sin(a2)) * r
		var out := (d1 + d2).normalized()
		lp.tri_facing(a + d1, a + d2, b + d2, col, out)
		lp.tri_facing(a + d1, b + d2, b + d1, col, out)
		if cap:
			lp.tri_facing(b, b + d1, b + d2, col, Vector3.UP)


## Marcas del tier: tantos tacos claros como el tier en los dos frentes visibles de la base.
static func _tier_marks(lp: LowPoly, tier: int, accent: Color) -> void:
	var mark := accent.lightened(0.45)
	for k in tier:
		var x := (k - (tier - 1) / 2.0) * 0.13
		lp.box(Vector3(x, 0.06, 0.505), Vector3(0.07, 0.07, 0.02), mark)
		lp.box(Vector3(0.505, 0.06, x), Vector3(0.02, 0.07, 0.07), mark)


## Manchas de óxido en la losa (T1-T2).
static func _rust(lp: LowPoly, tier: int) -> void:
	var col := RUST.darkened(0.15)
	for p: Vector3 in [Vector3(-0.3, 0.101, 0.32), Vector3(0.33, 0.101, -0.28), Vector3(0.1, 0.101, 0.4)].slice(0, 4 - tier):
		lp.tri_facing(p + Vector3(-0.09, 0, -0.04), p + Vector3(0.08, 0, -0.07), p + Vector3(0.02, 0, 0.08), col)


## Piloto de estado: bombilla pequeña (verde, ámbar o rojo con el color de la instancia).
static func _pilot(lp: LowPoly, p: Vector3) -> void:
	lp.cylinder(p - Vector3(0, 0.05, 0), p, 0.05, 0.05, DARK, 6)
	var c := PILOT_OK
	c.a = PILOT
	lp.sphere(p + Vector3(0, 0.03, 0), Vector3.ONE * 0.05, c, 6, 3)


static func _glow(c: Color) -> Color:
	return Color(c.r, c.g, c.b, GLOW)


## Electricidad: turbina mareomotriz dentro de una jaula entre dos pilonos, con cables y un anillo
## amarillo encendido.
## Tramo de anillo plano (de p1 a p2, de radio r y medio ancho w) que mira hacia `face`.
static func _ring_quad(lp: LowPoly, c: Vector3, p1: Vector3, p2: Vector3, r: float, w: float, col: Color, face: Vector3) -> void:
	var i1 := c + p1 * (r - w) / r
	var o1 := c + p1 * (r + w) / r
	var i2 := c + p2 * (r - w) / r
	var o2 := c + p2 * (r + w) / r
	lp.tri_facing(i1, o1, o2, col, face)
	lp.tri_facing(i1, o2, i2, col, face)


static func _generator(lp: LowPoly, tier: int, m: Color, color: Color, accent: Color) -> void:
	var hub := hub_position(tier)
	var r := cage_radius(tier)
	var ax := TURBINE_AXIS
	var q := TURBINE_SIDE
	# Pilonos a los lados de la jaula, con travesaño
	for s in [-1.0, 1.0]:
		var foot: Vector3 = Vector3(hub.x, 0.1, hub.z) + q * s * (r + 0.08)
		lp.cylinder(foot, foot + Vector3(0, hub.y + 0.05, 0), 0.07, 0.055, color, 6)
		lp.cylinder(foot + Vector3(0, hub.y, 0), hub + q * s * (r - 0.02), 0.035, 0.035, m, 4)
		if tier >= 5:
			lp.box(foot + Vector3(0, hub.y * 0.5, 0) + ax * 0.06, Vector3(0.03, hub.y * 0.6, 0.03), _glow(accent))
	# Jaula: anillo de atrás de metal, anillo de delante encendido y barras que los unen
	var seg := 12
	for i in seg:
		var a1 := TAU * i / seg
		var a2 := TAU * (i + 1) / seg
		var p1 := q * cos(a1) * r + Vector3.UP * sin(a1) * r
		var p2 := q * cos(a2) * r + Vector3.UP * sin(a2) * r
		# Anillos planos de cara a la cámara (como tubos, pero con 2 triángulos por tramo)
		_ring_quad(lp, hub - ax * 0.12, p1, p2, r, 0.025, m, ax)
		_ring_quad(lp, hub + ax * 0.14, p1, p2, r, 0.032, _glow(accent), ax)
		if i % 3 == 0:
			lp.cylinder(hub - ax * 0.12 + p1, hub + ax * 0.14 + p1, 0.018, 0.018, m.darkened(0.2), 3)
	# Rejilla de la jaula por delante (dos barras finas en cruz)
	for v: Vector3 in [q, Vector3.UP]:
		lp.cylinder(hub + ax * 0.15 - v * r, hub + ax * 0.15 + v * r, 0.012, 0.012, m.darkened(0.3), 3)
	# Eje de atrás y caja de conexiones con cables por la losa
	lp.cylinder(hub - ax * 0.12, hub - ax * 0.3, 0.07, 0.07, m.darkened(0.15), 6)
	var box := Vector3(-0.3, 0.22, -0.3)
	lp.box(box, Vector3(0.26, 0.24, 0.2), color.darkened(0.2), Basis(Vector3.UP, PI / 4.0))
	lp.box(box + ax * 0.075 + Vector3(0, 0.05, 0), Vector3(0.16, 0.04, 0.02), _glow(accent), Basis(Vector3.UP, PI / 4.0))
	for s in [-1.0, 1.0]:
		var foot: Vector3 = Vector3(hub.x, 0.12, hub.z) + q * s * (r + 0.08)
		lp.cylinder(foot, box + Vector3(0, -0.08, 0), 0.025, 0.025, DARK.darkened(0.3), 3)
	lp.cylinder(box + Vector3(0, -0.08, 0), Vector3(-0.5, 0.12, -0.45), 0.03, 0.03, DARK.darkened(0.3), 3)
	_pilot(lp, Vector3(hub.x, 0.1, hub.z) + q * (r + 0.08) + Vector3(0, hub.y + 0.1, 0))
	if tier >= 3:
		# Condensador con franja
		lp.cylinder(Vector3(0.32, 0.1, -0.32), Vector3(0.32, 0.45, -0.32), 0.09, 0.08, m.darkened(0.1), 6)
		lp.cylinder(Vector3(0.32, 0.35, -0.32), Vector3(0.32, 0.39, -0.32), 0.095, 0.095, _glow(accent), 6)
	if tier >= 6:
		# Antena de alta tecnología con punta brillante
		var top: Vector3 = Vector3(hub.x, 0.1, hub.z) - q * (r + 0.08) + Vector3(0, hub.y + 0.05, 0)
		lp.cylinder(top, top + Vector3(0, 0.35, 0), 0.02, 0.01, m.lightened(0.2), 3)
		lp.sphere(top + Vector3(0, 0.37, 0), Vector3.ONE * 0.04, _glow(accent), 5, 2)


## Agua: depuradora con tanque transparente (aparte), bomba, tuberías y franja azul.
static func _filter(lp: LowPoly, tier: int, m: Color, color: Color, accent: Color) -> void:
	var c := TANK_CENTER
	var r := tank_radius(tier)
	var h := tank_height(tier)
	var b := c + Vector3(0, 0.1, 0)
	# Zócalo y tapa del tanque, con tres montantes
	lp.cylinder(b, b + Vector3(0, 0.1, 0), r + 0.06, r + 0.05, color, 10)
	lp.cylinder(b + Vector3(0, 0.1 + h, 0), b + Vector3(0, 0.18 + h, 0), r + 0.05, r * 0.7, m, 10)
	for k in 3:
		var a := TAU * k / 3.0 + 0.4
		var d := Vector3(cos(a), 0, sin(a)) * (r + 0.02)
		lp.cylinder(b + d + Vector3(0, 0.1, 0), b + d + Vector3(0, 0.1 + h, 0), 0.022, 0.022, m.darkened(0.1), 3)
	lp.cylinder(b + Vector3(0, 0.1 + h * 0.5, 0), b + Vector3(0, 0.14 + h * 0.5, 0), r + 0.035, r + 0.035, _glow(accent), 10)
	# Bomba: motor horizontal con ventilador y tubería hasta el tanque
	var pump := Vector3(0.28, 0.24, 0.24)
	lp.cylinder(pump - TURBINE_SIDE * 0.16, pump + TURBINE_SIDE * 0.16, 0.12, 0.12, color.darkened(0.15), 8)
	lp.cylinder(pump + TURBINE_SIDE * 0.16, pump + TURBINE_SIDE * 0.2, 0.09, 0.09, m, 8)
	lp.box(pump - Vector3(0, 0.12, 0), Vector3(0.3, 0.06, 0.3), DARK, Basis(Vector3.UP, PI / 4.0))
	var inlet := c + Vector3(0, 0.3, 0) + Vector3(0.7, 0, 0.7).normalized() * r
	lp.cylinder(pump, pump.lerp(inlet, 0.5) + Vector3(0, 0.08, 0), 0.045, 0.045, accent.darkened(0.25), 5)
	lp.cylinder(pump.lerp(inlet, 0.5) + Vector3(0, 0.08, 0), inlet, 0.045, 0.045, accent.darkened(0.25), 5)
	# Tubería de salida por arriba y bajada a la losa
	var top := c + Vector3(0, 0.28 + h, 0)
	var out := Vector3(-0.42, top.y, 0.25)
	lp.cylinder(top, out, 0.04, 0.04, m.darkened(0.1), 5)
	lp.cylinder(out, Vector3(-0.42, 0.1, 0.25), 0.04, 0.04, m.darkened(0.1), 5)
	lp.sphere(out, Vector3.ONE * 0.05, m, 5, 2)
	_pilot(lp, pump + Vector3(0, 0.15, 0))
	if tier >= 3:
		# Cartuchos de filtro
		for k in (1 if tier < 5 else 2):
			var p := Vector3(0.32 - k * 0.0, 0.1, -0.3 + k * 0.0) + Vector3(-0.2, 0, 0.2) * k
			lp.cylinder(p, p + Vector3(0, 0.36, 0), 0.08, 0.08, m.lightened(0.1), 6)
			lp.cylinder(p + Vector3(0, 0.36, 0), p + Vector3(0, 0.4, 0), 0.06, 0.06, accent, 6)
	if tier >= 5:
		# Lámpara UV alrededor de la tapa
		lp.cylinder(b + Vector3(0, 0.2 + h, 0), b + Vector3(0, 0.23 + h, 0), r * 0.75, r * 0.75, _glow(Color("#8FD8FF")), 10)


## Luz: brazo articulado con foco que apunta al suelo, en naranja cálido.
static func _lamp_arm(lp: LowPoly, tier: int, m: Color, color: Color, accent: Color) -> void:
	var h := pole_height(tier)
	var base := Vector3(-0.15, 0.1, 0)
	lp.cylinder(base, base + Vector3(0, 0.14, 0), 0.22, 0.19, color.darkened(0.1), 8)
	lp.cylinder(base + Vector3(0, 0.14, 0), base + Vector3(0, 0.18, 0), 0.2, 0.2, _glow(accent), 8)
	var shoulder := base + Vector3(0, 0.24, 0)
	var elbow := Vector3(-0.22, h * 0.78, 0)
	var wrist := Vector3(0.3, h + 0.08, 0)
	lp.sphere(shoulder, Vector3.ONE * 0.08, m, 6, 3)
	lp.cylinder(shoulder, elbow, 0.055, 0.045, accent.darkened(0.2), 6)
	lp.sphere(elbow, Vector3.ONE * 0.07, m, 6, 3)
	lp.cylinder(elbow, wrist, 0.045, 0.035, accent.darkened(0.2), 6)
	# Muelles del brazo
	lp.cylinder(shoulder + Vector3(0.06, 0.05, 0.05), elbow.lerp(shoulder, 0.25) + Vector3(0.05, 0, 0.05), 0.012, 0.012, DARK, 3)
	for k in heads(tier):
		var l := lamp(tier, k)
		var pos: Vector3 = l[0]
		var dir: Vector3 = l[1]
		lp.cylinder(wrist, pos, 0.03, 0.03, m, 4)
		# Carcasa del foco: cono que se abre hacia la lente, con aletas
		lp.cylinder(pos - dir * 0.1, pos + dir * 0.13, 0.08, 0.13 + tier * 0.008, color, 8)
		lp.cylinder(pos - dir * 0.14, pos - dir * 0.1, 0.06, 0.08, accent, 8)
		if tier >= 5:
			lp.cylinder(pos + dir * 0.12, pos + dir * 0.135, 0.15 + tier * 0.008, 0.15 + tier * 0.008, _glow(accent), 8)
	_pilot(lp, base + Vector3(0.14, 0.22, 0.14))
	if tier >= 3:
		# Caja de la reactancia
		lp.box(Vector3(-0.32, 0.2, 0.3), Vector3(0.22, 0.2, 0.18), m.darkened(0.15))
	if tier >= 6:
		lp.box(Vector3(-0.32, 0.31, 0.3), Vector3(0.18, 0.03, 0.14), _glow(accent))


static func _chamber(lp: LowPoly, color: Color) -> void:
	lp.cylinder(Vector3(-0.5, 0.5, 0), Vector3(0.5, 0.5, 0), 0.38, 0.38, color, 10)
	lp.sphere(Vector3(-0.5, 0.5, 0), Vector3(0.2, 0.38, 0.38), color.darkened(0.1), 8, 4)
	lp.sphere(Vector3(0.5, 0.5, 0), Vector3(0.2, 0.38, 0.38), color.darkened(0.1), 8, 4)
	for k in 2:
		lp.sphere(Vector3(-0.2 + k * 0.4, 0.55, 0.37), Vector3(0.09, 0.09, 0.03), Color(0.3, 0.75, 0.95), 6, 2)
	lp.box(Vector3(-0.35, 0.18, 0), Vector3(0.12, 0.16, 0.5), METAL)
	lp.box(Vector3(0.35, 0.18, 0), Vector3(0.12, 0.16, 0.5), METAL)
	_pilot(lp, Vector3(0, 0.92, 0))
