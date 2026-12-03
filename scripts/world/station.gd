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

## Sala -> [u, v, altura] del centro de su arrecife (reparto de ARTE.md §10b, al tresbolillo:
## cada terraza desplazada respecto a la de arriba, sin columnas alineadas)
const ROOMS := {
	1: [0.0, 0.0, 12.0], 2: [-7.5, -1.3, 12.0], 3: [7.0, 0.8, 12.0],        # cima, junto a la torre
	4: [-10.5, 13.0, 9.0], 5: [-3.5, 14.2, 9.0], 6: [3.5, 12.8, 9.0],        # terraza 2
	7: [-7.0, 25.8, 6.0], 8: [0.0, 27.0, 6.0], 9: [7.0, 25.4, 6.0],          # terraza 3
	10: [-3.5, 38.3, 3.0], 11: [4.0, 39.4, 3.0],                             # terraza 4
	12: [0.5, 50.4, 0.3],                                                    # fondo de la fosa
	13: [-15.5, 30.0, 2.5], 14: [15.5, 15.0, 8.0], 15: [13.5, 44.0, 0.8],    # salientes de la pared exterior
}
## Terrazas: [altura, borde delantero (v, en el centro), u izquierda, u derecha, fase del contorno]
const TERRACES := [
	[12.0, 8.4, -11.5, 11.0, 0.0],
	[9.0, 21.5, -14.5, 12.5, 1.7],
	[6.0, 34.0, -12.0, 12.5, 3.1],
	[3.0, 46.0, -9.5, 10.0, 4.4],
	[0.3, 56.5, -6.0, 6.5, 5.3],
]
## Pasillos excavados: [sala de la que sale, sala a la que llega] (se encenderán por tramos)
const CORRIDORS := [[1, 2], [1, 3], [2, 4], [1, 5], [3, 6], [4, 7], [5, 8], [6, 9], [8, 10], [8, 11], [10, 12], [7, 13], [6, 14], [11, 15]]
const WINDOW_FRAME := Color("#4E5B66")  # marco metálico de las hileras de ventanas
## Roca gris azulada: la pizarra de ARTE.md §2 enfriada hacia el metal (decisión de Jordi)
const ROCK_BLUE := Color("#5F6870")
## Ventanas: el color del vértice no es un color, sino (grupo / 32, orden de encendido 0..1, azar 0..1
## de esa ventana: algunas quedan apagadas o parpadean).
## Grupos 0-15: pasillo n de CORRIDORS; 16 + i: franjas de la terraza i (windows.gdshader).
const STRIP_GROUP := 16
const KELP := Color("#35583A")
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
const CENTER_V := 21.0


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
	var last_front := float(TERRACES[TERRACES.size() - 1][1]) + 3.0
	for p in [uvy(-21.0, BACK_V, 0), uvy(21.0, BACK_V, 0), uvy(-21.0, last_front, 0), uvy(21.0, last_front, 0)]:
		var q := Vector2(p.x, p.z)
		r = Rect2(q, Vector2.ZERO) if first else r.expand(q)
		first = false
	return r


# ---------------------------------------------------------------- el macizo

## Color de la roca según la altura: cada terraza más azul y oscura que la de arriba (niebla de
## profundidad, ARTE.md §10b).
static func rock_color(y: float, shade: float = 1.0) -> Color:
	var t := clampf(1.0 - y / 12.0, 0.0, 1.0)
	var c := ROCK_BLUE.lerp(Color("#1A3550"), t * 0.8)
	var k := shade * (1.0 - 0.3 * t)
	return Color(c.r * k, c.g * k, c.b * k)


## Terraza en la que está una sala (-1: saliente de la pared exterior).
static func terrace_of(room: int) -> int:
	var r: Array = ROOMS[room]
	for i in TERRACES.size():
		if absf(float(TERRACES[i][0]) - float(r[2])) < 0.01:
			return i
	return -1


static func _back(i: int) -> float:
	return BACK_V if i == 0 else float(TERRACES[i - 1][1]) - 2.5


## Borde delantero (v) de la terraza i en u: curvo e irregular, con las esquinas redondeadas, pero
## siempre por delante de las bahías técnicas de sus salas.
static func _front_v(i: int, u: float, s: float) -> float:
	var t: Array = TERRACES[i]
	var ph := float(t[4])
	var f := float(t[1]) - 1.0 * (1.0 - sin(PI * s)) + 0.45 * sin(s * 7.0 + ph) + 0.2 * sin(s * 17.0 + ph * 2.0)
	for room: int in ROOMS:
		if terrace_of(room) == i:
			var r: Array = ROOMS[room]
			f = maxf(f, float(r[1]) + 6.9 - maxf(0.0, absf(u - float(r[0])) - 2.7) * 2.0)
	return f


## Punto (u, v) de la cara de arriba de la terraza i: s de izquierda a derecha, t de atrás adelante.
static func _plat(i: int, s: float, t: float) -> Vector2:
	var tr: Array = TERRACES[i]
	var ph := float(tr[4])
	var q := pow(maxf(0.0, (t - 0.7) / 0.3), 2.0)
	var ul := float(tr[2]) * (1.0 - 0.1 * q) + 0.3 * sin(t * 9.0 + ph)
	var ur := float(tr[3]) * (1.0 - 0.1 * q) + 0.3 * sin(t * 8.0 + ph * 1.3)
	var u := lerpf(ul, ur, s)
	return Vector2(u, lerpf(_back(i), _front_v(i, u, s), t))


## ¿Hay una sala (o sus bahías) en este punto de la terraza? (para no tapar con rocas ni musgo)
static func _near_room(u: float, v: float, y: float) -> bool:
	for room: int in ROOMS:
		var r: Array = ROOMS[room]
		if absf(float(r[2]) - y) < 0.5 and absf(u - float(r[0])) < 3.4 and v > float(r[1]) - 2.8 and v < float(r[1]) + 7.4:
			return true
	return false


## Macizo: terrazas de contorno curvo, acantilados con estratos, grietas, salientes, rocas sueltas,
## musgo y kelp; pasillos excavados y franjas de ventanas (apagadas); torre-ascensor.
static func build_massif(rock: LowPoly, glow: LowPoly, windows: LowPoly) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2026
	for i in TERRACES.size():
		_terrace(i, rock, windows, rng)
	for room in [13, 14, 15]:
		var r: Array = ROOMS[room]
		_ledge(rock, rng, float(r[0]), float(r[1]), float(r[2]))
	for ci in CORRIDORS.size():
		_level_corridor(rock, windows, ci)
	_tower(rock, glow)


static func _terrace(i: int, rock: LowPoly, windows: LowPoly, rng: RandomNumberGenerator) -> void:
	var t: Array = TERRACES[i]
	var y := float(t[0])
	var nxt: Array = TERRACES[i + 1] if i + 1 < TERRACES.size() else []
	var cols := int((float(t[3]) - float(t[2])) / 1.0)
	var rows := maxi(3, int((_front_v(i, 0.0, 0.5) - _back(i)) / 2.5))
	# Cara de arriba: rejilla deformada, roca apagada (le da el sol de lleno; no compite con las salas)
	var top: Array = []
	for b in rows + 1:
		var row: Array = []
		for a in cols + 1:
			var p := _plat(i, float(a) / cols, float(b) / rows)
			# Suelo de roca ondulado, salvo donde hay salas y bahías (allí, plano)
			var bump := 0.0
			if a > 0 and a < cols and b > 0 and b < rows and not _near_room(p.x, p.y, y):
				bump = rng.randf_range(-0.12, 0.2)
			row.append(uvy(p.x, p.y, y + bump))
		top.append(row)
	for b in rows:
		for a in cols:
			var sh := 0.52 + rng.randf_range(-0.06, 0.06)
			var col := rock_color(y, sh)
			rock.tri_facing(top[b][a], top[b][a + 1], top[b + 1][a + 1], col)
			rock.tri_facing(top[b][a], top[b + 1][a + 1], top[b + 1][a], col)
	# Perímetro (lado izquierdo de atrás adelante, borde delantero, lado derecho hacia atrás)
	var per: Array[Vector3] = []
	var is_front: Array[bool] = []
	for b in rows + 1:
		per.append(top[b][0])
		is_front.append(b == rows)
	for a in range(1, cols + 1):
		per.append(top[rows][a])
		is_front.append(true)
	for b in range(rows - 1, -1, -1):
		per.append(top[b][cols])
		is_front.append(false)
	var j0 := rows  # índice del perímetro donde empieza el borde delantero
	# Acantilado: 4 bandas (estratos) hasta la terraza de abajo, o hasta el lecho marino
	const B := 4
	var grid: Array = []
	for k in B + 1:
		grid.append([])
	var bottoms: Array[float] = []
	for j in per.size():
		var prev: Vector3 = per[maxi(j - 1, 0)]
		var next: Vector3 = per[mini(j + 1, per.size() - 1)]
		var tan := next - prev
		var tu := tan.dot(U_AXIS)
		var tv := tan.dot(V_AXIS)
		var out := (U_AXIS * -tv + V_AXIS * tu).normalized()
		var pu: float = per[j].dot(U_AXIS)
		var bottom := -1.0
		if is_front[j] and not nxt.is_empty() and pu > float(nxt[2]) + 0.8 and pu < float(nxt[3]) - 0.8:
			bottom = float(nxt[0])
		bottoms.append(bottom)
		var talus := 0.9 if bottom > -1.0 else (y - bottom) * 0.18
		for k in B + 1:
			var f := float(k) / B
			var jut := 0.0
			if k > 0:
				var rough := 0.15 if bottom > -1.0 else 0.35  # los laterales, más toscos
				jut = (0.22 if k % 2 == 1 and k < B else 0.0) + rng.randf_range(-rough, rough)
			grid[k].append(per[j] + out * (talus * f + jut) + Vector3(0, (bottom - y) * f, 0))
	# Ventanas apagadas: escalera de cada pasillo que baja a la terraza de abajo y franjas sueltas
	var win := {}
	var tube_from: Array = []
	if not nxt.is_empty():
		# Hileras ordenadas: dos filas, una encima de otra, sobre las mismas columnas
		var a0 := rng.randi_range(1, maxi(1, cols / 2 - 7))
		for g in 2:
			var start := a0 + g * (cols / 2)
			var run := rng.randi_range(5, 7)
			for k in [1, 2]:
				for a in range(start, mini(start + run, cols)):
					if bottoms[j0 + a] > -1.0 and bottoms[j0 + a + 1] > -1.0:
						win[Vector2i(j0 + a, k)] = Vector2(STRIP_GROUP + i, float(a - start) / run)
	for ci in CORRIDORS.size():
		var m := int(CORRIDORS[ci][0])
		var n := int(CORRIDORS[ci][1])
		if terrace_of(m) != i or terrace_of(n) != i + 1:
			continue
		var am := _front_col(per, j0, cols, float(ROOMS[m][0]))
		var an := _front_col(per, j0, cols, float(ROOMS[n][0]))
		for k in B:
			var x0 := roundi(lerpf(am, an, float(k) / B))
			var x1 := roundi(lerpf(am, an, float(k + 1) / B))
			var span := absi(x1 - x0) + 1
			for e in span:
				var a := x0 + e * signi(x1 - x0)
				win[Vector2i(j0 + a, k)] = Vector2(ci, (k + float(e) / span) / B * 0.8)
		tube_from.append([grid[B][j0 + an], n, ci])
	# Caras del acantilado: estratos alternos (cálido / frío), musgo arriba, grietas
	for j in per.size() - 1:
		for k in B:
			var p00: Vector3 = grid[k][j]
			var p10: Vector3 = grid[k][j + 1]
			var p01: Vector3 = grid[k + 1][j]
			var p11: Vector3 = grid[k + 1][j + 1]
			var face := (p10 - p00).cross(p01 - p00).normalized()
			var mid := (p00 + p11) / 2.0
			var outw := (mid - (per[j] + per[j + 1]) / 2.0)
			outw.y = 0.0
			if face.dot(outw) < 0.0:
				face = -face
			var col := rock_color(mid.y, (0.9 if k % 2 == 0 else 0.76) * (1.0 if is_front[j] else 0.8) + rng.randf_range(-0.05, 0.05))
			if k % 2 == 1:
				col = col.lerp(Color("#56707E"), 0.12)
			if k == 0 and rng.randf() < 0.12:
				col = col.lerp(Palette.MOSS.darkened(0.3), 0.3)  # musgo, solo en manchas
			rock.tri_facing(p00, p10, p11, col, face)
			rock.tri_facing(p00, p11, p01, col, face)
			if win.has(Vector2i(j, k)):
				# Marco metálico corrido (enlaza con el del tramo de al lado) y dos cristales
				var info: Vector2 = win[Vector2i(j, k)]
				var wc := Color(info.x / 32.0, info.y, 0.0)
				var fq := [_bilerp(p00, p10, p01, p11, 0.0, 0.22), _bilerp(p00, p10, p01, p11, 1.0, 0.22), _bilerp(p00, p10, p01, p11, 1.0, 0.78), _bilerp(p00, p10, p01, p11, 0.0, 0.78)]
				for e in 4:
					fq[e] += face * 0.05
				rock.tri_facing(fq[0], fq[1], fq[2], WINDOW_FRAME, face)
				rock.tri_facing(fq[0], fq[2], fq[3], WINDOW_FRAME, face)
				for x in [[0.17, 0.4], [0.6, 0.83]]:
					var q := [_bilerp(p00, p10, p01, p11, x[0], 0.38), _bilerp(p00, p10, p01, p11, x[1], 0.38), _bilerp(p00, p10, p01, p11, x[1], 0.62), _bilerp(p00, p10, p01, p11, x[0], 0.62)]
					for e in 4:
						q[e] += face * 0.08
					wc.b = _window_rand(q[0])
					windows.tri_facing(q[0], q[1], q[2], wc, face)
					windows.tri_facing(q[0], q[2], q[3], wc, face)
			elif k > 0 and k < B - 1 and is_front[j] and rng.randf() < 0.06:
				# Grieta: una raja oscura que baja por la cara
				var a1 := p00.lerp(p10, 0.5) + face * 0.04
				var b1 := p01.lerp(p11, 0.55) + face * 0.04
				var w := (p10 - p00).normalized() * 0.07
				rock.tri_facing(a1 - w, a1 + w, b1, Color("#10191F"), face)
			elif k >= 1 and k <= 2 and rng.randf() < 0.05:
				# Saliente de roca
				var c := (p00 + p11) / 2.0 + face * 0.3
				rock.sphere(c, Vector3(0.75, 0.42, 0.75), rock_color(c.y, 0.95), 5, 3, 0.12, rng.randi())
	# Kelp colgando del borde delantero (donde no hay ventanas)
	for a in range(1, cols - 1):
		if rng.randf() > 0.3 or win.has(Vector2i(j0 + a, 0)) or win.has(Vector2i(j0 + a, 1)):
			continue
		var pts: Array[Vector3] = []
		var hang := rng.randi_range(2, B)
		for k in hang + 1:
			var p: Vector3 = (grid[k][j0 + a] as Vector3).lerp(grid[k][j0 + a + 1], 0.5)
			pts.append(p + V_AXIS * 0.18 + U_AXIS * (0.08 if k % 2 == 1 else -0.05))
		for k in hang:
			var w0 := U_AXIS * 0.1
			var col := KELP.darkened(0.12 * k)
			rock.tri_double(pts[k] - w0, pts[k] + w0, pts[k + 1] + w0 * 0.6, col)
			rock.tri_double(pts[k] - w0, pts[k + 1] + w0 * 0.6, pts[k + 1] - w0 * 0.6, col)
	# Rocas sueltas y musgo sobre la terraza (lejos de las salas)
	for n in 26:
		var p := _plat(i, rng.randf_range(0.03, 0.97), rng.randf_range(0.25, 0.97))
		if _near_room(p.x, p.y, y):
			continue
		var w := uvy(p.x, p.y, y)
		if n % 2 == 0:
			var r := rng.randf_range(0.35, 0.85)
			rock.sphere(w + Vector3(0, r * 0.25, 0), Vector3(r, r * 0.7, r * 0.9), rock_color(y, 0.85), 5, 3, 0.1, rng.randi())
		elif n % 4 == 1:
			_tuft(rock, rng, w)
	# Tramo final de cada pasillo: del pie del acantilado a la cúpula de abajo
	for tf: Array in tube_from:
		var n: int = tf[1]
		var o := room_origin(n)
		var foot: Vector3 = tf[0]
		_tube(rock, windows, Vector3(foot.x, o.y, foot.z) - V_AXIS * 0.3, o - V_AXIS * 2.0, int(tf[2]), 0.8, 1.0)
		# Compuerta redonda donde el pasillo sale de la roca
		rock.cylinder(Vector3(foot.x, o.y + 0.5, foot.z) - V_AXIS * 0.35, Vector3(foot.x, o.y + 0.5, foot.z) - V_AXIS * 0.2, 0.62, 0.62, Palette.METAL.darkened(0.45), 8)


## Punto de un cuadrilátero (p00 arriba izquierda, p10 arriba derecha, p01 abajo izquierda...).
static func _bilerp(p00: Vector3, p10: Vector3, p01: Vector3, p11: Vector3, x: float, y: float) -> Vector3:
	return p00.lerp(p10, x).lerp(p01.lerp(p11, x), y)


## Mata de algas con volumen: hojas finas que salen del suelo, cada una con su inclinación.
static func _tuft(rock: LowPoly, rng: RandomNumberGenerator, at: Vector3) -> void:
	for b in 5:
		var a := rng.randf() * TAU
		var base := at + Vector3(cos(a), 0, sin(a)) * rng.randf_range(0.0, 0.25)
		var tip := base + Vector3(cos(a) * 0.2, rng.randf_range(0.4, 0.85), sin(a) * 0.2)
		var col := Palette.MOSS.darkened(rng.randf_range(0.1, 0.4))
		rock.cylinder(base, tip, 0.08, 0.0, col, 4)


## Pasillo que llega a una sala (índice en CORRIDORS), o -1.
static func corridor_into(room: int) -> int:
	for ci in CORRIDORS.size():
		if int(CORRIDORS[ci][1]) == room:
			return ci
	return -1


## Columna del borde delantero más cercana a u.
static func _front_col(per: Array[Vector3], j0: int, cols: int, u: float) -> int:
	var best := 0
	for a in cols:
		var mu: float = ((per[j0 + a] + per[j0 + a + 1]) / 2.0).dot(U_AXIS)
		var bu: float = ((per[j0 + best] + per[j0 + best + 1]) / 2.0).dot(U_AXIS)
		if absf(mu - u) < absf(bu - u):
			best = a
	return best


## Pasillo medio enterrado entre dos salas a (casi) la misma altura, o hacia un saliente.
static func _level_corridor(rock: LowPoly, windows: LowPoly, ci: int) -> void:
	var m := int(CORRIDORS[ci][0])
	var n := int(CORRIDORS[ci][1])
	var tm := terrace_of(m)
	var tn := terrace_of(n)
	if tm >= 0 and tn == tm + 1:
		return  # baja por el acantilado: lo hace _terrace
	var a := room_origin(m)
	var b := room_origin(n)
	var d := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
	_tube(rock, windows, a + d * 2.0, b - d * 2.0, ci, 0.0, 1.0)


## Tubo de pasillo medio hundido en la roca, con anillos y una franja de ventanas apagadas.
static func _tube(rock: LowPoly, windows: LowPoly, a: Vector3, b: Vector3, group: int, o0: float, o1: float) -> void:
	var len := a.distance_to(b)
	if len < 0.4:
		return
	var d := (b - a) / len
	# Excavado: casi todo bajo la roca, del color de la piedra con algo de metal
	var shell := rock_color(a.y, 0.75).lerp(Palette.METAL.darkened(0.5), 0.35)
	rock.cylinder(a + Vector3(0, -0.12, 0), b + Vector3(0, -0.12, 0), 0.5, 0.5, shell, 6)
	var side := d.cross(Vector3.UP).normalized()
	if side.dot(V_AXIS + U_AXIS * 0.3) < 0.0:
		side = -side
	var up := (Vector3.UP * 0.94 - side * 0.34).normalized()
	var steps := int(len / 0.8)
	# Marco metálico corrido bajo los cristales
	var fa := a + side * 0.4 + Vector3.UP * 0.1
	var fb := b + side * 0.4 + Vector3.UP * 0.1
	var fn := (side + Vector3.UP * 0.4).normalized()
	rock.tri_facing(fa - up * 0.15, fb - up * 0.15, fb + up * 0.15, WINDOW_FRAME, fn)
	rock.tri_facing(fa - up * 0.15, fb + up * 0.15, fa + up * 0.15, WINDOW_FRAME, fn)
	for s in steps:
		var c := a.lerp(b, (s + 0.5) / steps) + Vector3(0, 0.05, 0)
		if s % 3 == 0:
			rock.cylinder(c - d * 0.05 - Vector3(0, 0.17, 0), c + d * 0.05 - Vector3(0, 0.17, 0), 0.56, 0.56, shell.darkened(0.2), 6)
			continue
		var p := c + side * 0.42 + Vector3.UP * 0.05
		var n := (side + Vector3.UP * 0.4).normalized()
		var du := d * 0.13
		var dv := up * 0.07
		var wc := Color(group / 32.0, lerpf(o0, o1, (s + 0.5) / steps), _window_rand(p))
		windows.tri_facing(p - du - dv, p + du - dv, p + du + dv, wc, n)
		windows.tri_facing(p - du - dv, p + du + dv, p - du + dv, wc, n)


## Saliente de roca de la pared exterior para una sala (13, 14 y 15): borde irregular con estratos.
static func _ledge(rock: LowPoly, rng: RandomNumberGenerator, u: float, v: float, y: float) -> void:
	var n := 12
	var top: Array[Vector3] = []
	var mid: Array[Vector3] = []
	var bot: Array[Vector3] = []
	for i in n:
		var a := TAU * i / n
		var rr := 3.7 + rng.randf_range(-0.25, 0.4)
		top.append(uvy(u + cos(a) * rr, v + 1.2 + sin(a) * rr * 1.25, y))
		mid.append(uvy(u + cos(a) * rr * 0.85, v + 1.2 + sin(a) * rr * 1.05, y - 1.6) + Vector3(rng.randf_range(-0.2, 0.2), 0, rng.randf_range(-0.2, 0.2)))
		bot.append(uvy(u + cos(a) * rr * 0.4, v + 1.2 + sin(a) * rr * 0.5, y - 5.0))
	var c := uvy(u, v + 1.2, y)
	for i in n:
		var j := (i + 1) % n
		rock.tri_facing(c, top[i], top[j], rock_color(y, 0.55))
		var out := (top[i] + top[j]) / 2.0 - c
		rock.tri_facing(top[i], mid[i], mid[j], rock_color(y - 0.8, 0.9), out)
		rock.tri_facing(top[i], mid[j], top[j], rock_color(y - 0.8, 0.9), out)
		rock.tri_facing(mid[i], bot[i], bot[j], rock_color(y - 3.0, 0.74), out)
		rock.tri_facing(mid[i], bot[j], mid[j], rock_color(y - 3.0, 0.74), out)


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


## Sala dormida: medio hundida en la roca y del color de la piedra (cúpula baja tapada de algas,
## compuerta redonda y una luz piloto tenue). Nunca llama más la atención que una sala abierta.
## Con hole_only (la sala siguiente) solo queda el hueco: suelo y rocas; las obras van aparte.
static func dormant_room(lp: LowPoly, pilot: LowPoly, room: int, hole_only: bool = false) -> void:
	var o := room_origin(room)
	var stone := rock_color(o.y, 0.8)
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.is_hemisphere = true
	m.radial_segments = 10
	m.rings = 3
	if hole_only:
		lp.cylinder(o + Vector3(0, -0.05, 0), o + Vector3(0, 0.05, 0), 2.1, 2.1, stone.darkened(0.3), 12)
	else:
		lp.add_mesh(m, Transform3D(Basis.from_scale(Vector3(2.0, 1.15, 2.0)), o + Vector3(0, -0.45, 0)), stone.lerp(Palette.METAL, 0.12))
	var rng := RandomNumberGenerator.new()
	rng.seed = room * 31
	# Rocas alrededor: la cúpula sale de la piedra
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf_range(-0.3, 0.3)
		if absf(wrapf(a - PI / 4.0, -PI, PI)) < 0.45:
			continue  # delante de la compuerta, nada
		var r := rng.randf_range(0.45, 0.75)
		lp.sphere(o + Vector3(cos(a) * 2.05, r * 0.15, sin(a) * 2.05), Vector3(r, r * 0.65, r), rock_color(o.y, 0.85), 5, 3, 0.1, rng.randi())
	if hole_only:
		return
	# Algas que tapan el cristal
	var alga := Palette.MOSS.lerp(stone, 0.5).darkened(0.15)
	for i in 8:
		var a := rng.randf() * TAU
		var h := rng.randf_range(0.0, 0.85)
		var rr := 1.95 * sqrt(1.0 - h * h)
		lp.sphere(o + Vector3(cos(a) * rr, -0.45 + h * 1.15, sin(a) * rr), Vector3(0.5, 0.15, 0.45), alga, 5, 2)
	# Compuerta redonda hacia la cámara, con su luz piloto
	var door := o + V_AXIS * 1.75 + Vector3(0, 0.25, 0)
	lp.cylinder(door, door + V_AXIS * 0.14, 0.42, 0.42, stone.lerp(Palette.METAL, 0.35), 8)
	lp.cylinder(door + V_AXIS * 0.14, door + V_AXIS * 0.18, 0.2, 0.2, stone.lerp(Palette.METAL, 0.5), 6)
	pilot.sphere(door + V_AXIS * 0.12 + Vector3(0, 0.55, 0), Vector3.ONE * 0.07, Color("#D9963F"), 5, 3)


## Número "al azar" fijo de una ventana (según su sitio): 0..1.
static func _window_rand(p: Vector3) -> float:
	return fposmod(sin(p.x * 12.9898 + p.y * 4.1414 + p.z * 78.233) * 43758.5453, 1.0)
