extends RefCounted
## La Estación Abisal (docs/ARTE.md §10b): un único edificio excavado en un macizo de roca, con
## terrazas que bajan hacia la cámara hasta una fosa, y una torre-ascensor en la cima.
##
## Capa visual de posiciones: el juego (scripts/core, data/rooms.json) sigue trabajando con sus
## casillas de siempre; aquí se traduce cada casilla a su sitio en el edificio:
##   - el arrecife de cada sala (2 x 2 casillas) va a su hueco en una terraza;
##   - sus 12 plataformas de equipos (annex_offsets) pasan a ser bahías técnicas delante de la sala;
##   - lo que queda fuera de las salas (Cámara, buzos de paso) usa el marco de la sala más cercana.
## Ejes del edificio: u = a lo ancho de la pantalla, v = hacia la cámara (cuesta abajo), y = altura.

const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Palette = preload("res://scripts/world/palette.gd")
const DataLoader = preload("res://scripts/core/data_loader.gd")

## Sala -> [u, v, altura] del centro de su arrecife (reparto de ARTE.md §10b, ajustado a vertical)
const ROOMS := {
	1: [0.0, 0.0, 12.0], 2: [-7.0, 0.0, 12.0], 3: [7.0, 0.0, 12.0],          # cima, junto a la torre
	4: [-7.0, 10.0, 9.0], 5: [0.0, 10.0, 9.0], 6: [7.0, 10.0, 9.0],          # terraza 2
	7: [-7.0, 20.0, 6.0], 8: [0.0, 20.0, 6.0], 9: [7.0, 18.5, 6.0],          # terraza 3 (la 9, en la pared)
	10: [-3.5, 30.0, 3.0], 11: [4.5, 30.0, 3.0],                             # terraza 4
	12: [0.0, 40.0, 0.3],                                                    # fondo de la fosa
	13: [-13.5, 24.0, 2.0], 14: [13.5, 12.0, 9.0], 15: [13.0, 34.0, 0.5],    # pared exterior
}
## Terrazas: [altura, borde delantero (v), media anchura]
const TERRACES := [[12.0, 5.2, 11.5], [9.0, 15.2, 11.5], [6.0, 25.2, 11.0], [3.0, 35.2, 9.0], [0.3, 46.0, 6.0]]
const BACK_V := -15.0          # parte de atrás del macizo
const TOWER := Vector3(0.0, 12.0, -7.0)  # pie de la torre-ascensor (u, altura, v)
const BAY_PITCH := 1.3         # separación entre bahías técnicas
const BAY_FRONT := 3.3         # distancia del centro del arrecife a la primera fila de bahías

## u (a lo ancho de la pantalla) y v (hacia la cámara) en el mundo, con la cámara a 45°.
const U_AXIS := Vector3(0.70710678, 0.0, -0.70710678)
const V_AXIS := Vector3(0.70710678, 0.0, 0.70710678)

static var _cell_size := 2.0
static var _origin := Vector2.ZERO  # esquina de la cuadrícula lógica (mundo antiguo)


static func configure(cell_size: float, logical_origin: Vector2) -> void:
	_cell_size = cell_size
	_origin = logical_origin


## Rotación del marco de una sala: la X lógica va a lo ancho (u) y la Z lógica hacia la cámara (v).
static func basis() -> Basis:
	return Basis(U_AXIS, Vector3.UP, V_AXIS)


## El macizo queda centrado en el origen del mundo: v = CENTER_V cae en el centro.
const CENTER_V := 16.0


static func uvy(u: float, v: float, y: float) -> Vector3:
	return U_AXIS * u + V_AXIS * (v - CENTER_V) + Vector3(0, y, 0)


## Centro del arrecife de una sala en el edificio.
static func room_origin(room: int) -> Vector3:
	var r: Array = ROOMS.get(room, [0.0, 0.0, 0.0])
	return uvy(float(r[0]), float(r[1]), float(r[2]))


static func room_count() -> int:
	return ROOMS.size()


## Centro lógico (mundo antiguo, y = 0) del arrecife de una sala.
static func _logical_center(room: int) -> Vector2:
	var c: Array = DataLoader.rooms()[room - 1]["reef_cell"]
	return _origin + Vector2((float(c[0]) + 1.0) * _cell_size, (float(c[1]) + 1.0) * _cell_size)


## Sala cuyo bloque (arrecife + plataformas, 4 x 4 casillas) contiene la casilla, o la más cercana.
static func room_of_cell_pos(pos: Vector2) -> int:
	var best := 1
	var best_d := INF
	for n in range(1, DataLoader.rooms().size() + 1):
		var c: Array = DataLoader.rooms()[n - 1]["reef_cell"]
		var d := Vector2(pos.x - float(c[0]), pos.y - float(c[1]))
		if d.x >= -0.5 and d.y >= -0.5 and d.x < 3.5 and d.y < 3.5:
			return n
		var dist := (d - Vector2(1.5, 1.5)).length()
		if dist < best_d:
			best_d = dist
			best = n
	return best


## Índice de bahía (0-11) de una casilla del anexo de la sala, o -1 si no es plataforma.
static func bay_index(room: int, cell: Vector2i) -> int:
	var c: Array = DataLoader.rooms()[room - 1]["reef_cell"]
	var rel := [cell.x - int(c[0]), cell.y - int(c[1])]
	var offs := DataLoader.annex_offsets()
	for k in offs.size():
		if int(offs[k][0]) == rel[0] and int(offs[k][1]) == rel[1]:
			return k
	return -1


## Bahía técnica k de una sala, en coordenadas locales (u, v) respecto al arrecife: 4 columnas
## x 3 filas delante de la sala; la primera fila (las 6 primeras plataformas) es la más cercana.
static func bay_local(k: int) -> Vector2:
	var order := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
	var i: int = order[k]
	var col := i % 4
	var row := i / 4
	return Vector2(-1.5 * BAY_PITCH + col * BAY_PITCH, BAY_FRONT + row * BAY_PITCH)


## Posición en el edificio de un punto lógico (casillas con decimales).
static func cell_pos_to_world(pos: Vector2) -> Vector3:
	var room := room_of_cell_pos(pos)
	var k := bay_index(room, Vector2i(roundi(pos.x), roundi(pos.y)))
	if k >= 0 and absf(pos.x - roundi(pos.x)) < 0.01 and absf(pos.y - roundi(pos.y)) < 0.01:
		var b := bay_local(k)
		return room_origin(room) + U_AXIS * b.x + V_AXIS * b.y
	var logical := _origin + (pos + Vector2(0.5, 0.5)) * _cell_size
	var local := logical - _logical_center(room)
	return room_origin(room) + U_AXIS * local.x + V_AXIS * local.y


## Inversa para tocar la pantalla: el rayo se cruza con el suelo de cada sala; devuelve la posición
## lógica (casillas con decimales) más cercana a la cámara, o (-INF, -INF) si no toca ninguna.
## `lift` sube el plano (p. ej. la altura de la roca para las ranuras de coral).
static func ray_to_cell_pos(from: Vector3, dir: Vector3, lift: float = 0.0, only_room: int = 0) -> Vector2:
	var best := Vector2(-INF, -INF)
	var best_d := INF
	for n in range(1, DataLoader.rooms().size() + 1):
		if only_room > 0 and n != only_room:
			continue
		var o := room_origin(n)
		var hit: Variant = Plane(Vector3.UP, o.y + lift).intersects_ray(from, dir)
		if hit == null:
			continue
		var d := from.distance_to(hit)
		if d >= best_d:
			continue
		var rel: Vector3 = (hit as Vector3) - o
		var lu := rel.dot(U_AXIS)
		var lv := rel.dot(V_AXIS)
		var c: Array = DataLoader.rooms()[n - 1]["reef_cell"]
		var half := _cell_size  # el arrecife mide 2 x 2 casillas
		if absf(lu) <= half and absf(lv) <= half:
			best = Vector2(float(c[0]) + 0.5 + lu / _cell_size, float(c[1]) + 0.5 + lv / _cell_size)
			best_d = d
			continue
		var offs := DataLoader.annex_offsets()
		for k in offs.size():
			var b := bay_local(k)
			if absf(lu - b.x) <= BAY_PITCH / 2.0 and absf(lv - b.y) <= BAY_PITCH / 2.0:
				best = Vector2(float(c[0]) + float(offs[k][0]), float(c[1]) + float(offs[k][1]))
				best_d = d
				break
	return best


## Caja del edificio en el plano del suelo (para los límites de la cámara).
static func bounds() -> Rect2:
	var r := Rect2()
	var first := true
	for t: Array in TERRACES:
		for p in [uvy(-float(t[2]) - 5.0, BACK_V, 0), uvy(float(t[2]) + 5.0, BACK_V, 0), uvy(-float(t[2]) - 5.0, float(t[1]) + 4.0, 0), uvy(float(t[2]) + 5.0, float(t[1]) + 4.0, 0)]:
			var q := Vector2(p.x, p.z)
			r = Rect2(q, Vector2.ZERO) if first else r.expand(q)
			first = false
	return r


# ---------------------------------------------------------------- el macizo

## Color de la roca según la altura: cuanto más abajo, más azul y oscuro (ARTE.md §10b).
static func rock_color(y: float, shade: float = 1.0) -> Color:
	var t := clampf(1.0 - y / 13.0, 0.0, 1.0)
	var c := Palette.ROCK.lerp(Color("#1E3442"), t * 0.75)
	return Color(c.r * shade, c.g * shade, c.b * shade)


## Macizo con sus terrazas, paredes con estratos y la torre-ascensor. Devuelve [roca, brillo].
static func build_massif(rock: LowPoly, glow: LowPoly) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for i in TERRACES.size():
		var t: Array = TERRACES[i]
		var y := float(t[0])
		var front := float(t[1])
		var w := float(t[2])
		var back := BACK_V if i == 0 else float(TERRACES[i - 1][1]) - 0.6
		# Cara de arriba de la terraza (facetas con algo de variación)
		var cols := 8
		var rows := maxi(2, int((front - back) / 3.0))
		for a in cols:
			for b in rows:
				var u0 := -w + 2.0 * w * a / cols
				var u1 := -w + 2.0 * w * (a + 1) / cols
				var v0 := back + (front - back) * b / rows
				var v1 := back + (front - back) * (b + 1) / rows
				var sh := 1.0 + rng.randf_range(-0.05, 0.05)
				# Cara de arriba: roca apagada (le da el sol de lleno; no debe competir con las salas)
				var col := rock_color(y, sh * 0.62).lerp(Palette.MOSS.darkened(0.5), 0.15)
				rock.tri_facing(uvy(u0, v0, y), uvy(u1, v0, y), uvy(u1, v1, y), col)
				rock.tri_facing(uvy(u0, v0, y), uvy(u1, v1, y), uvy(u0, v1, y), col)
		# Pared delantera (acantilado) hasta la terraza de abajo (o el lecho marino), con estratos
		var bottom := float(TERRACES[i + 1][0]) if i + 1 < TERRACES.size() else -1.0
		_cliff(rock, rng, -w, w, front, y, bottom, Vector3(0, 0, 0))
		# Paredes laterales
		for side in [-1.0, 1.0]:
			var u: float = side * w
			var segs := maxi(2, int((front - back) / 3.0))
			for s in segs:
				var v0 := back + (front - back) * s / segs
				var v1 := back + (front - back) * (s + 1) / segs
				var col := rock_color((y - 1.0) * 0.5, 0.78 + rng.randf_range(-0.05, 0.05))
				rock.tri_facing(uvy(u, v0, y), uvy(u, v1, y), uvy(u + side * 2.5, v1, -1.0), col, U_AXIS * side)
				rock.tri_facing(uvy(u, v0, y), uvy(u + side * 2.5, v1, -1.0), uvy(u + side * 2.5, v0, -1.0), col, U_AXIS * side)
	# Salientes de la pared exterior para las salas 13, 14 y 15
	for room in [13, 14, 15]:
		var r: Array = ROOMS[room]
		_ledge(rock, rng, float(r[0]), float(r[1]), float(r[2]))
	_tower(rock, glow)


## Acantilado entre dos alturas a lo largo de u, en el borde v = front.
static func _cliff(rock: LowPoly, rng: RandomNumberGenerator, u0: float, u1: float, front: float, top: float, bottom: float, _o: Vector3) -> void:
	var cols := 10
	var bands := maxi(2, int((top - bottom) / 1.2))
	var pts: Array = []
	for b in bands + 1:
		var row: Array = []
		var y := lerpf(top, bottom, float(b) / bands)
		for a in cols + 1:
			var u := lerpf(u0, u1, float(a) / cols)
			var jut := 0.0 if (b == 0 or a == 0 or a == cols) else rng.randf_range(-0.25, 0.35)
			row.append(uvy(u, front + jut + float(b) / bands * 0.8, y))
		pts.append(row)
	for b in bands:
		for a in cols:
			var y := lerpf(top, bottom, (b + 0.5) / bands)
			var strata := 0.9 if b % 2 == 0 else 0.8
			var col := rock_color(y, strata + rng.randf_range(-0.04, 0.04))
			var p00: Vector3 = pts[b][a]
			var p10: Vector3 = pts[b][a + 1]
			var p01: Vector3 = pts[b + 1][a]
			var p11: Vector3 = pts[b + 1][a + 1]
			rock.tri_facing(p00, p10, p11, col, V_AXIS)
			rock.tri_facing(p00, p11, p01, col, V_AXIS)


## Saliente de roca para una sala de la pared exterior.
static func _ledge(rock: LowPoly, rng: RandomNumberGenerator, u: float, v: float, y: float) -> void:
	var n := 10
	var r := 3.6
	var top: Array[Vector3] = []
	var bot: Array[Vector3] = []
	for i in n:
		var a := TAU * i / n
		var rr := r + rng.randf_range(-0.2, 0.3)
		top.append(uvy(u + cos(a) * rr, v + 1.2 + sin(a) * rr * 1.25, y))
		bot.append(uvy(u + cos(a) * rr * 0.5, v + 1.2 + sin(a) * rr * 0.6, y - 4.5))
	var c := uvy(u, v + 1.2, y)
	for i in n:
		var j := (i + 1) % n
		rock.tri_facing(c, top[i], top[j], rock_color(y, 0.6))
		var out := (top[i] + top[j]) / 2.0 - c
		rock.tri_facing(top[i], bot[i], bot[j], rock_color(y - 2.0, 0.8), out)
		rock.tri_facing(top[i], bot[j], top[j], rock_color(y - 2.0, 0.8), out)


## Torre-ascensor de cristal y metal que sube hacia la superficie (el ascensor va aparte, animado).
static func _tower(rock: LowPoly, glow: LowPoly) -> void:
	var base := uvy(TOWER.x, TOWER.z, TOWER.y)
	var h := 16.0
	rock.cylinder(base, base + Vector3(0, 0.6, 0), 2.0, 1.8, Palette.METAL.darkened(0.3), 8)
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4.0
		var off := Vector3(cos(a), 0, sin(a)) * 1.1
		rock.cylinder(base + off, base + off + Vector3(0, h, 0), 0.12, 0.1, Palette.METAL, 4)
	for level in 6:
		var y := 0.6 + level * h / 6.0
		rock.cylinder(base + Vector3(0, y, 0), base + Vector3(0, y + 0.15, 0), 1.3, 1.3, Palette.METAL.darkened(0.1), 8)
		glow.cylinder(base + Vector3(0, y + 0.15, 0), base + Vector3(0, y + 0.2, 0), 1.2, 1.2, Palette.GLASS_RIM, 8)
	rock.cylinder(base + Vector3(0, h, 0), base + Vector3(0, h + 0.8, 0), 1.5, 0.6, Palette.METAL.darkened(0.2), 8)


## Ascensor (cabina) para animarlo: malla local con el pivote en el pie de la torre.
static func elevator_mesh() -> ArrayMesh:
	var lp := LowPoly.new()
	lp.box(Vector3(0, 1.5, 0), Vector3(1.1, 1.2, 1.1), Palette.BRASS)
	lp.box(Vector3(0, 1.5, 0.56), Vector3(0.8, 0.7, 0.02), Palette.GLASS_RIM)
	return lp.commit()


static func tower_base() -> Vector3:
	return uvy(TOWER.x, TOWER.z, TOWER.y)


## Hueco de una sala dormida: nicho, cúpula cerrada opaca con algas y compuertas. Apagada y
## desaturada: nunca llama más la atención que una sala abierta.
static func dormant_room(lp: LowPoly, room: int) -> void:
	var o := room_origin(room)
	var dull := Color("#1E272C")
	lp.cylinder(o + Vector3(0, -0.1, 0), o + Vector3(0, 0.2, 0), 2.2, 2.1, dull, 12)
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.is_hemisphere = true
	m.radial_segments = 12
	m.rings = 3
	# Cúpula baja, oscura y sin brillo: se ve el hueco, pero no compite con las salas abiertas
	lp.add_mesh(m, Transform3D(Basis.from_scale(Vector3(2.05, 1.25, 2.05)), o + Vector3(0, 0.2, 0)), Color("#1C292C"))
	# Algas sobre el cristal opaco
	var rng := RandomNumberGenerator.new()
	rng.seed = room * 31
	for i in 7:
		var a := rng.randf() * TAU
		var p := o + Vector3(cos(a) * 1.5, 0.2 + rng.randf_range(0.4, 0.9), sin(a) * 1.5)
		lp.sphere(p, Vector3(0.3, 0.16, 0.3), Color("#24342B"), 5, 2)
	# Compuerta cerrada hacia la cámara
	var door := o + V_AXIS * 1.95 + Vector3(0, 0.55, 0)
	lp.box(door, Vector3(0.9, 0.8, 0.12), Color("#262D33"), basis())
	lp.box(door + V_AXIS * 0.07, Vector3(0.7, 0.06, 0.04), Color("#323A40"), basis())
