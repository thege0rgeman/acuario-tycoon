extends RefCounted
## Modelos low-poly de los equipos (generados por código, cacheados por tipo).
## Todo en "espacio del modelo" (sin escalar); quien los usa aplica scale_for(tier).
## Los usan el mundo (equipment_view.gd) y las miniaturas de la interfaz.
##   - Luz: poste con foco(s); bombillas y cono de luz van aparte (se encienden y apagan).
##   - Agua: depósito(s) con tuberías (las burbujas, aparte).
##   - Electricidad: caja con rejillas; la turbina va aparte (gira).
##   - Cámara de descompresión: cápsula con ojos de buey.
## Cada equipo lleva un detalle del color de su recurso (amarillo Luz, azul Agua, naranja
## Electricidad) para reconocerlo de lejos, y tantas marcas en el frente de la base como su tier.

const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Palette = preload("res://scripts/world/palette.gd")

const METAL := Palette.METAL
const DARK := Color(0.22, 0.25, 0.3)
## Los equipos son secundarios: colores apagados (los corales destacan), salvo el detalle del recurso.
const SIZE := 0.95
const RESOURCE_COLORS := {
	"light": Palette.LIGHT,
	"water": Palette.WATER,
	"electricity": Palette.ELECTRICITY,
	"rest": Palette.REST,
}
const DESATURATE := 0.55

static var _cache: Dictionary = {}


static func scale_for(tier: int) -> float:
	return (0.8 + 0.08 * tier) * SIZE  # los tiers altos, más grandes


static func muted(c: Color) -> Color:
	var lum := c.get_luminance()
	return c.lerp(Color(lum, lum, lum), DESATURATE).darkened(0.12)


static func pole_height(tier: int) -> float:
	return 1.3 + tier * 0.18


static func heads(tier: int) -> int:
	return 1 + int(tier >= 3) + int(tier >= 5)


static func hub_position(tier: int) -> Vector3:
	return Vector3(0, 0.55 + tier * 0.06, 0.42)


static func bubble_position(tier: int) -> Vector3:
	return Vector3(0, 1.05 + tier * 0.12, 0)


## Cuerpo del equipo (sin piezas móviles ni luces).
static func body(data: Dictionary) -> ArrayMesh:
	var id := str(data["id"])
	if _cache.has(id):
		return _cache[id]
	var tier := int(data.get("tier", 1))
	var color := muted(Color.from_string(str(data.get("color", "#ffffff")), Color.WHITE))
	var lp := LowPoly.new()
	var res := str(data["resource"])
	var accent: Color = RESOURCE_COLORS.get(res, Color.WHITE)
	lp.box(Vector3(0, 0.05, 0), Vector3(1.0, 0.1, 1.0), DARK.lightened(0.25))  # losa
	# Ribete del color del recurso alrededor de la losa
	lp.box(Vector3(0, 0.105, 0.47), Vector3(1.0, 0.03, 0.06), accent)
	lp.box(Vector3(0, 0.105, -0.47), Vector3(1.0, 0.03, 0.06), accent)
	lp.box(Vector3(0.47, 0.105, 0), Vector3(0.06, 0.03, 0.88), accent)
	lp.box(Vector3(-0.47, 0.105, 0), Vector3(0.06, 0.03, 0.88), accent)
	if res != "rest":
		_tier_marks(lp, tier, accent)
	match res:
		"light":
			_lamp_post(lp, tier, color, accent)
		"water":
			_filter(lp, tier, color, accent)
		"electricity":
			_generator(lp, tier, color, accent)
		_:
			_chamber(lp, color)
	var mesh := lp.commit()
	_cache[id] = mesh
	return mesh


## Bombillas de un foco (una malla con todas).
static func bulbs(tier: int) -> ArrayMesh:
	var key := "bulbs_%d" % tier
	if not _cache.has(key):
		var lp := LowPoly.new()
		var n := heads(tier)
		for k in n:
			var a := TAU * k / n + 0.6
			var off := Vector3(cos(a), 0, sin(a)) * (0.0 if n == 1 else 0.28)
			lp.sphere(off + Vector3(0.18, pole_height(tier) - 0.12, 0), Vector3.ONE * (0.1 + tier * 0.012), Color.WHITE, 6, 3)
		_cache[key] = lp.commit()
	return _cache[key]


## Cono de luz de un foco (desde las bombillas hasta la arena), ya colocado.
static func cone(tier: int) -> ArrayMesh:
	var key := "cone_%d" % tier
	if not _cache.has(key):
		var h := pole_height(tier) - 0.1
		var m := CylinderMesh.new()
		m.top_radius = 0.12
		m.bottom_radius = 1.2 + tier * 0.1
		m.height = h
		m.radial_segments = 10
		m.rings = 1
		m.cap_top = false
		m.cap_bottom = false
		# Se copia con su UV (el shader del cono la usa para desvanecerse)
		var arrays := m.get_mesh_arrays()
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			verts[i] += Vector3(0.18, h / 2.0, 0)
		arrays[Mesh.ARRAY_VERTEX] = verts
		var out := ArrayMesh.new()
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_cache[key] = out
	return _cache[key]


## Turbina (gira alrededor de su eje Z): buje y aspas; más aspas en los tiers altos.
static func turbine(tier: int, color: Color) -> ArrayMesh:
	var key := "turbine_%d" % tier
	if _cache.has(key):
		return _cache[key]
	var lp := LowPoly.new()
	lp.sphere(Vector3.ZERO, Vector3(0.09, 0.09, 0.07), METAL, 6, 3)
	var blades := 3 + int(tier >= 3) + int(tier >= 5)
	var length := 0.32 + tier * 0.03
	var c := muted(color)
	for k in blades:
		var a := TAU * k / blades
		var dir := Vector3(cos(a), sin(a), 0)
		var side := Vector3(-sin(a), cos(a), 0)
		lp.tri_double(dir * 0.05, dir * length + side * 0.06, dir * length - side * 0.02 + Vector3(0, 0, 0.03), c.lightened(0.3))
		lp.tri_double(dir * 0.05, dir * length - side * 0.02 + Vector3(0, 0, 0.03), dir * 0.05 - side * 0.04, c.lightened(0.15))
	var mesh := lp.commit()
	_cache[key] = mesh
	return mesh


## Marcas del tier: tantos tacos claros como el tier en los dos frentes visibles de la base.
static func _tier_marks(lp: LowPoly, tier: int, accent: Color) -> void:
	var mark := accent.lightened(0.55)
	for k in tier:
		var x := (k - (tier - 1) / 2.0) * 0.13
		lp.box(Vector3(x, 0.06, 0.505), Vector3(0.07, 0.07, 0.02), mark)
		lp.box(Vector3(0.505, 0.06, x), Vector3(0.02, 0.07, 0.07), mark)


static func _lamp_post(lp: LowPoly, tier: int, color: Color, accent: Color) -> void:
	var h := pole_height(tier)
	lp.cylinder(Vector3(0, 0.1, 0), Vector3(0, h, 0), 0.07, 0.05, METAL, 6)
	var n := heads(tier)
	for k in n:
		var a := TAU * k / n + 0.6
		var off := Vector3(cos(a), 0, sin(a)) * (0.0 if n == 1 else 0.28)
		var head := off + Vector3(0.18, h - 0.05, 0)
		lp.cylinder(Vector3(0, h - 0.1, 0), head + Vector3(0, 0.05, 0), 0.03, 0.03, METAL, 4)
		lp.cylinder(head + Vector3(0, 0.12, 0), head - Vector3(0, 0.08, 0), 0.08, 0.17 + tier * 0.015, color, 7)
		lp.cylinder(head + Vector3(0, 0.12, 0), head + Vector3(0, 0.17, 0), 0.09, 0.07, accent, 7)
	lp.cylinder(Vector3(0, h * 0.55, 0), Vector3(0, h * 0.55 + 0.1, 0), 0.13, 0.13, accent, 8)
	if tier >= 4:
		lp.box(Vector3(0, 0.3, 0), Vector3(0.45, 0.35, 0.45), DARK, Basis.IDENTITY)


static func _filter(lp: LowPoly, tier: int, color: Color, accent: Color) -> void:
	var h := 0.85 + tier * 0.12
	var tanks := 1 + int(tier >= 3) + int(tier >= 5)
	for k in tanks:
		var off := Vector3((k - (tanks - 1) / 2.0) * 0.42, 0, 0)
		var r := 0.32 if tanks == 1 else 0.2
		lp.cylinder(off + Vector3(0, 0.12, 0), off + Vector3(0, h, 0), r, r, color, 8)
		lp.cylinder(off + Vector3(0, h, 0), off + Vector3(0, h + 0.1, 0), r * 0.9, r * 0.6, METAL, 8)
		lp.cylinder(off + Vector3(0, 0.3, 0), off + Vector3(0, 0.36, 0), r * 1.05, r * 1.05, METAL, 8)
		lp.cylinder(off + Vector3(0, h * 0.7, 0), off + Vector3(0, h * 0.7 + 0.1, 0), r * 1.06, r * 1.06, accent, 8)
	lp.cylinder(Vector3(-0.35, 0.5, 0.25), Vector3(-0.55, 0.5, 0.45), 0.05, 0.05, METAL.darkened(0.1), 5)
	lp.cylinder(Vector3(-0.55, 0.5, 0.45), Vector3(-0.55, 0.05, 0.45), 0.05, 0.05, METAL.darkened(0.1), 5)
	lp.cylinder(Vector3(0.3, 0.35, -0.3), Vector3(0.55, 0.35, -0.5), 0.045, 0.045, METAL.darkened(0.1), 5)
	if tier >= 2:
		lp.sphere(Vector3(0.0, h * 0.65, 0.33), Vector3(0.07, 0.07, 0.03), Color(0.95, 0.95, 0.9), 6, 2)


static func _generator(lp: LowPoly, tier: int, color: Color, accent: Color) -> void:
	var h := 0.75 + tier * 0.1
	lp.box(Vector3(0, 0.12 + h / 2.0, -0.05), Vector3(0.95, h, 0.75), color)
	lp.box(Vector3(0, 0.12 + h + 0.04, -0.05), Vector3(1.0, 0.08, 0.8), color.darkened(0.25))
	# Franja del color de la Electricidad en el frente
	lp.box(Vector3(0, 0.12 + h * 0.8, 0.335), Vector3(0.95, 0.1, 0.02), accent)
	for k in 3:
		lp.box(Vector3(0.48, 0.3 + k * 0.15, -0.05), Vector3(0.02, 0.06, 0.55), DARK)
	var hub := hub_position(tier)
	lp.cylinder(hub - Vector3(0, 0, 0.12), hub, 0.08, 0.08, METAL, 6)
	if tier >= 3:
		lp.cylinder(Vector3(-0.3, 0.12 + h, -0.25), Vector3(-0.3, 0.12 + h + 0.4 + tier * 0.05, -0.25), 0.09, 0.07, DARK, 6)
	if tier >= 5:
		lp.cylinder(Vector3(0.3, 0.12 + h, -0.25), Vector3(0.3, 0.12 + h + 0.35, -0.25), 0.08, 0.06, DARK, 6)


static func _chamber(lp: LowPoly, color: Color) -> void:
	lp.cylinder(Vector3(-0.5, 0.5, 0), Vector3(0.5, 0.5, 0), 0.38, 0.38, color, 10)
	lp.sphere(Vector3(-0.5, 0.5, 0), Vector3(0.2, 0.38, 0.38), color.darkened(0.1), 8, 4)
	lp.sphere(Vector3(0.5, 0.5, 0), Vector3(0.2, 0.38, 0.38), color.darkened(0.1), 8, 4)
	for k in 2:
		lp.sphere(Vector3(-0.2 + k * 0.4, 0.55, 0.37), Vector3(0.09, 0.09, 0.03), Color(0.3, 0.75, 0.95), 6, 2)
	lp.box(Vector3(-0.35, 0.18, 0), Vector3(0.12, 0.16, 0.5), METAL)
	lp.box(Vector3(0.35, 0.18, 0), Vector3(0.12, 0.16, 0.5), METAL)
