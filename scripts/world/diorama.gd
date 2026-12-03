extends RefCounted
## Piezas fijas del "diorama" de cada sala, que se juntan en una sola malla para todas las
## salas (pocas llamadas de dibujo): roca con arena, algas y anémonas; cúpula de cristal con
## nervios; túneles de cristal entre salas; anexo de 6 plataformas de equipos.
## Todas las funciones añaden triángulos a un LowPoly en coordenadas del mundo.

const LowPoly = preload("res://scripts/world/lowpoly.gd")
const DataLoader = preload("res://scripts/core/data_loader.gd")
const Palette = preload("res://scripts/world/palette.gd")

const Station = preload("res://scripts/world/station.gd")

const DOME_RADIUS := 2.5       # radio exterior del módulo de sala (la roca mide ~4,3 m de ancho)
## Módulo de sala (module())
const WALL_R := 2.5            # radio exterior de la base
const WALL_T := 0.14           # grosor de la pared
const WALL_H := 0.6            # altura de la pared sobre la cara de arriba de la roca
const GLASS_R := 2.4           # radio de la cúpula semiesférica
const WALL_SEG := 16
const RIBS := 8
const GLASS_RINGS := 5
const HATCH_H := 0.2           # escotilla del remate (el atrezo del tejado va encima)
const BIG := 1.3               # escala del Santuario
const TUNNEL_L := 2.7          # medio largo del Túnel de cristal (a lo ancho de la pantalla)
const TUNNEL_W := 2.3          # medio ancho
const TUNNEL_SEG := 8
const TUNNEL_BAYS := 5
const PORTHOLE := Color("#E8C48C")
const PORTHOLE_R := 0.22
## Orden de construcción por fases (alfa del color con `staged`, build.gdshader)
const STAGE_BASE := 0.26
const STAGE_RIBS := 0.5
const STAGE_GLASS := 0.75
const ROCK_RADIUS := 2.15
const ROCK_COLOR := Palette.ROCK
const MOSS_COLOR := Palette.MOSS
const SAND_COLOR := Palette.SAND_CENTER
const METAL := Palette.METAL
const TUNNEL_RADIUS := 0.42
const TUNNEL_HEIGHT := 0.75
const PAD_COLOR := Color("#5C6873")  # metal en sombra (ARTE.md §2)
const PAD_EDGE := Palette.BRASS
const BRASS_RAIL := Palette.BRASS


## Roca redondeada con la cara de arriba casi plana, manchas de arena y musgo, y piedras.
static func rock(lp: LowPoly, center: Vector3, top: float, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 500 + seed
	var start := lp.mark()
	var n := 18
	var top_pts: Array[Vector3] = []
	var inner: Array[Vector3] = []
	var bottom_pts: Array[Vector3] = []
	for i in n:
		var a := TAU * i / n
		var c := cos(a)
		var sn := sin(a)
		var k := pow(pow(absf(c), 3.0) + pow(absf(sn), 3.0), -1.0 / 3.0)  # cuadrado muy redondeado
		var r := ROCK_RADIUS * lerpf(1.0, k, 0.5) + rng.randf_range(-0.06, 0.08)
		top_pts.append(center + Vector3(c * r, top + rng.randf_range(-0.03, 0.04), sn * r))
		inner.append(center + Vector3(c * r * 0.6, top + rng.randf_range(0.0, 0.04), sn * r * 0.6))
		var rb := r * 1.12 + rng.randf_range(0.0, 0.12)
		bottom_pts.append(center + Vector3(c * rb, -0.12, sn * rb))
	var center_top := center + Vector3(0, top + 0.02, 0)
	for i in n:
		var j := (i + 1) % n
		var pick := rng.randf()
		var col_in := (SAND_COLOR if pick < 0.35 else ROCK_COLOR).lightened(rng.randf_range(0.02, 0.1))
		var pick2 := rng.randf()
		var col_out := (MOSS_COLOR if pick2 < 0.3 else (SAND_COLOR if pick2 < 0.45 else ROCK_COLOR)).lightened(rng.randf_range(0.0, 0.08))
		lp.tri_facing(center_top, inner[i], inner[j], col_in)
		lp.tri_facing(inner[i], top_pts[i], top_pts[j], col_out)
		lp.tri_facing(inner[i], top_pts[j], inner[j], col_out.darkened(0.03))
		var out := (top_pts[i] + top_pts[j]) * 0.5 - center
		out.y = 0.0
		var side_col := ROCK_COLOR.darkened(0.15 + rng.randf_range(-0.05, 0.05))
		var mid_i := top_pts[i].lerp(bottom_pts[i], 0.5) + (top_pts[i] - center) * Vector3(1, 0, 1) * 0.04
		var mid_j := top_pts[j].lerp(bottom_pts[j], 0.5) + (top_pts[j] - center) * Vector3(1, 0, 1) * 0.04
		lp.tri_facing(top_pts[i], mid_i, mid_j, side_col.lightened(0.05), out)
		lp.tri_facing(top_pts[i], mid_j, top_pts[j], side_col.lightened(0.05), out)
		lp.tri_facing(mid_i, bottom_pts[i], bottom_pts[j], side_col, out)
		lp.tri_facing(mid_i, bottom_pts[j], mid_j, side_col, out)
	lp.shade_vertical(start, 0.55, 1.05)  # oclusión falsa: la base de la roca, más oscura (ARTE.md §3)
	for i in 4:
		var a := rng.randf() * TAU
		var d := ROCK_RADIUS * 1.2 + rng.randf_range(0.0, 0.3)
		var s := rng.randf_range(0.1, 0.22)
		lp.sphere(center + Vector3(cos(a) * d, s * 0.3, sin(a) * d), Vector3(s, s * 0.7, s), ROCK_COLOR.darkened(rng.randf_range(0.0, 0.2)), 5, 3, s * 0.2, i)


## Algas y anémonas en el borde de la roca (se mecen con el shader de los corales).
static func decor(lp: LowPoly, center: Vector3, top: float, seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 900 + seed
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf_range(-0.25, 0.25)
		var r := ROCK_RADIUS * rng.randf_range(0.86, 0.96)
		var p := center + Vector3(cos(a) * r, top, sin(a) * r)
		if i % 2 == 0:
			_seaweed(lp, rng, p)
		else:
			_anemone(lp, rng, p)


static func _seaweed(lp: LowPoly, rng: RandomNumberGenerator, base: Vector3) -> void:
	var green := Color(0.25, 0.6, 0.35).lerp(Color(0.5, 0.65, 0.25), rng.randf())
	green.a = 1.0
	for k in 3:
		var off := Vector3(rng.randf_range(-0.12, 0.12), 0, rng.randf_range(-0.12, 0.12))
		var h := rng.randf_range(0.5, 0.9)
		var w := 0.06
		var bend := Vector3(rng.randf_range(-0.15, 0.15), 0, rng.randf_range(-0.15, 0.15))
		var p0 := base + off
		var p1 := p0 + Vector3(0, h * 0.5, 0) + bend * 0.5
		var p2 := p0 + Vector3(0, h, 0) + bend
		var side := Vector3(w, 0, w * 0.4)
		lp.tri_double(p0 - side, p0 + side, p1 + side * 0.8, green.darkened(0.15))
		lp.tri_double(p0 - side, p1 + side * 0.8, p1 - side * 0.8, green.darkened(0.15))
		lp.tri_double(p1 - side * 0.8, p1 + side * 0.8, p2, green)


static func _anemone(lp: LowPoly, rng: RandomNumberGenerator, base: Vector3) -> void:
	var colors := [Color(0.95, 0.45, 0.6), Color(0.7, 0.45, 0.95), Color(1.0, 0.6, 0.3)]
	var col: Color = colors[rng.randi() % colors.size()]
	lp.cylinder(base, base + Vector3(0, 0.12, 0), 0.1, 0.12, col.darkened(0.3), 6)
	for k in 8:
		var a := TAU * k / 8.0
		var dir := Vector3(cos(a) * 0.5, 1.0, sin(a) * 0.5).normalized()
		var from := base + Vector3(cos(a) * 0.08, 0.12, sin(a) * 0.08)
		lp.cylinder(from, from + dir * rng.randf_range(0.18, 0.26), 0.025, 0.0, Color(col.r, col.g, col.b, 1.0), 4)


## Módulo de sala (ARTE.md §5), igual para todas: base cilíndrica de metal (pared baja con ojos de
## buey y franja de luz del acento) y encima una cúpula de cristal semiesférica con armazón fino y
## remate (escotilla y foco). Excepciones: el Túnel de cristal (sala 3), tubo de cristal rectangular
## con arcos metálicos, y el Santuario (sala 15), el mismo módulo en grande.
## Con `staged`, cada pieza guarda en el alfa de su color el orden de construcción (0..1) para que
## la sala siguiente se construya por fases sin rehacer mallas (build.gdshader): base y suelo
## 0,25-0,5, nervios 0,5-0,75, interior y paneles de cristal 0,75-0,99.
static func module(room: int, c: Vector3, top: float, accent: Color, metal: LowPoly, glass: LowPoly, lights: LowPoly, staged := false) -> void:
	if room == 3:
		_tunnel_module(c, top, accent, metal, glass, lights, staged)
		return
	var s := module_scale(room)
	var ro := WALL_R * s
	var ri := ro - WALL_T * s
	var wt := c.y + wall_top(room, top)
	var floor_y := c.y + top - 0.05
	var foot := c.y - 0.15
	var wall_col := METAL.darkened(0.25)
	for i in WALL_SEG:
		var m0 := metal.mark()
		var l0 := lights.mark()
		var a1 := TAU * i / WALL_SEG
		var a2 := TAU * (i + 1) / WALL_SEG
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var d2 := Vector3(cos(a2), 0, sin(a2))
		var mid := Vector3(cos((a1 + a2) / 2.0), 0, sin((a1 + a2) / 2.0))
		_wall_piece(metal, lights, c + d1 * ro, c + d2 * ro, c + d1 * ri, c + d2 * ri, mid, foot, floor_y, wt, s, accent, wall_col)
		if i % 8 in [0, 3, 5]:
			_porthole(metal, lights, c + mid * (ro * cos(PI / WALL_SEG) + 0.01), (c.y + wt - 0.16 * s) * 0.5, mid, PORTHOLE_R * s)
		if staged:
			_tag(metal, m0, STAGE_BASE + 0.22 * i / WALL_SEG)
			_tag(lights, l0, STAGE_BASE + 0.22 * i / WALL_SEG)
	# Cúpula semiesférica: paneles de cristal entre cada par de nervios
	var g := GLASS_R * s
	var cg := Vector3(c.x, wt, c.z)
	var segs := RIBS * 2
	for j in segs:
		var g0 := glass.mark()
		for k in GLASS_RINGS:
			var p0 := _sph(cg, g, j, k, segs)
			var p1 := _sph(cg, g, j + 1, k, segs)
			var p2 := _sph(cg, g, j + 1, k + 1, segs)
			var p3 := _sph(cg, g, j, k + 1, segs)
			var out := (p0 + p2) * 0.5 - cg
			if k == GLASS_RINGS - 1:
				glass.tri_facing(p0, p1, p2, Color.WHITE, out)
			else:
				_quad_out(glass, p0, p1, p2, p3, Color.WHITE, out)
		if staged:
			_tag(glass, g0, STAGE_GLASS + 0.04 + 0.2 * (((j + segs - 1) % segs) / 2) / RIBS)
	# Armazón fino: un nervio entre cada dos paneles, de la base a la escotilla; girado medio paso
	# para que ninguno quede en el centro, delante de la cámara
	var w := 0.03 * s
	for m in RIBS:
		var m0 := metal.mark()
		var prev := _sph(cg, g + 0.02, m * 2 + 1, 0, segs)
		for k in range(1, GLASS_RINGS + 1):
			var p := _sph(cg, g + 0.02, m * 2 + 1, k, segs)
			metal.cylinder(prev, p, w, w, METAL.lightened(0.2), 3)
			prev = p
		if staged:
			_tag(metal, m0, STAGE_RIBS + 0.22 * m / RIBS)
	_remate(metal, lights, cg + Vector3(0, g - 0.06, 0), s, staged, accent)


## Túnel de cristal (sala 3): base rectangular con ojos de buey y franja de acento, bóveda de
## cristal a lo largo y arcos metálicos.
static func _tunnel_module(c: Vector3, top: float, accent: Color, metal: LowPoly, glass: LowPoly, lights: LowPoly, staged: bool) -> void:
	var u := Station.U_AXIS
	var v := Station.V_AXIS
	var wt := c.y + wall_top(3, top)
	var floor_y := c.y + top - 0.05
	var foot := c.y - 0.15
	var wall_col := METAL.darkened(0.25)
	var corners := [Vector2(-TUNNEL_L, -TUNNEL_W), Vector2(TUNNEL_L, -TUNNEL_W), Vector2(TUNNEL_L, TUNNEL_W), Vector2(-TUNNEL_L, TUNNEL_W)]
	var to_w := func(p: Vector2) -> Vector3: return c + u * p.x + v * p.y
	var n := 0
	for side in 4:
		var a: Vector2 = corners[side]
		var b: Vector2 = corners[(side + 1) % 4]
		var out2 := Vector2(0.0, signf(a.y + b.y)) if side % 2 == 0 else Vector2(signf(a.x + b.x), 0.0)
		var out := u * out2.x + v * out2.y
		for k in 3:
			var m0 := metal.mark()
			var l0 := lights.mark()
			var p1 := a.lerp(b, k / 3.0)
			var p2 := a.lerp(b, (k + 1) / 3.0)
			_wall_piece(metal, lights, to_w.call(p1), to_w.call(p2), to_w.call(p1 - out2 * WALL_T), to_w.call(p2 - out2 * WALL_T), out, foot, floor_y, wt, 1.0, accent, wall_col)
			if side % 2 == 0:
				_porthole(metal, lights, to_w.call((p1 + p2) * 0.5) + out * 0.01, (c.y + wt - 0.16) * 0.5, out, PORTHOLE_R)
			if staged:
				_tag(metal, m0, STAGE_BASE + 0.22 * n / 12.0)
				_tag(lights, l0, STAGE_BASE + 0.22 * n / 12.0)
			n += 1
	# Bóveda: perfil de medio círculo en el plano (V, arriba), a lo largo de U
	var rv := TUNNEL_W - WALL_T * 0.5
	var xe := TUNNEL_L - WALL_T * 0.5
	var prof := func(x: float, q: int, r: float) -> Vector3:
		var th := PI * q / TUNNEL_SEG
		return c + u * x + v * (cos(th) * r) + Vector3(0, wt - c.y + sin(th) * r, 0)
	for bay in TUNNEL_BAYS:
		var g0 := glass.mark()
		var x1 := lerpf(-xe, xe, float(bay) / TUNNEL_BAYS)
		var x2 := lerpf(-xe, xe, float(bay + 1) / TUNNEL_BAYS)
		for q in TUNNEL_SEG:
			var p0: Vector3 = prof.call(x1, q, rv)
			var p1: Vector3 = prof.call(x2, q, rv)
			var p2: Vector3 = prof.call(x2, q + 1, rv)
			var p3: Vector3 = prof.call(x1, q + 1, rv)
			var o := (p0 + p2) * 0.5 - (c + u * ((x1 + x2) * 0.5) + Vector3(0, wt - c.y, 0))
			_quad_out(glass, p0, p1, p2, p3, Color.WHITE, o)
		if staged:
			_tag(glass, g0, STAGE_GLASS + 0.04 + 0.18 * bay / TUNNEL_BAYS)
	for e in [-1.0, 1.0]:
		var g0 := glass.mark()
		var cap: Vector3 = c + u * (xe * e) + Vector3(0, wt - c.y, 0)
		for q in TUNNEL_SEG:
			glass.tri_facing(cap, prof.call(xe * e, q, rv), prof.call(xe * e, q + 1, rv), Color.WHITE, u * e)
		if staged:
			_tag(glass, g0, STAGE_GLASS + 0.23)
	# Arcos metálicos
	for i in TUNNEL_BAYS + 1:
		var m0 := metal.mark()
		var x := lerpf(-xe, xe, float(i) / TUNNEL_BAYS)
		for q in TUNNEL_SEG:
			metal.cylinder(prof.call(x, q, rv + 0.03), prof.call(x, q + 1, rv + 0.03), 0.05, 0.05, METAL.lightened(0.1), 3)
		if staged:
			_tag(metal, m0, STAGE_RIBS + 0.22 * i / TUNNEL_BAYS)
	_remate(metal, lights, c + Vector3(0, wt - c.y + rv - 0.04, 0), 1.0, staged, accent)


## Un tramo de la pared baja: cara de fuera, borde de arriba, cara de dentro y la franja de luz.
static func _wall_piece(metal: LowPoly, lights: LowPoly, o1: Vector3, o2: Vector3, i1: Vector3, i2: Vector3, out: Vector3, foot: float, floor_y: float, wt: float, s: float, accent: Color, col: Color) -> void:
	_quad_out(metal, _y(o1, foot), _y(o2, foot), _y(o2, wt), _y(o1, wt), col, out)
	_quad_out(metal, _y(o1, wt), _y(o2, wt), _y(i2, wt), _y(i1, wt), METAL.lightened(0.05), Vector3.UP)
	_quad_out(metal, _y(i1, floor_y), _y(i2, floor_y), _y(i2, wt), _y(i1, wt), col.darkened(0.25), -out)
	var e := out * 0.012
	var hy := wt - 0.1 * s
	_quad_out(lights, _y(o1 + e, hy - 0.045 * s), _y(o2 + e, hy - 0.045 * s), _y(o2 + e, hy + 0.035 * s), _y(o1 + e, hy + 0.035 * s), accent, out)


## Ojo de buey: aro de latón hexagonal y cristal que se enciende por dentro.
static func _porthole(metal: LowPoly, lights: LowPoly, p: Vector3, y: float, n: Vector3, r: float) -> void:
	var o := Vector3(p.x, y, p.z)
	var t := n.cross(Vector3.UP).normalized()
	var ring: Array[Vector3] = []
	for k in 6:
		var a := TAU * k / 6.0 + PI / 6.0
		ring.append(t * cos(a) + Vector3.UP * sin(a))
	for k in 6:
		var a: Vector3 = ring[k]
		var b: Vector3 = ring[(k + 1) % 6]
		_quad_out(metal, o + a * r + n * 0.02, o + b * r + n * 0.02, o + b * r * 0.7 + n * 0.02, o + a * r * 0.7 + n * 0.02, BRASS_RAIL.darkened(0.15), n)
		lights.tri_facing(o + n * 0.012, o + a * r * 0.72 + n * 0.012, o + b * r * 0.72 + n * 0.012, PORTHOLE, n)


## Remate de la cúpula: escotilla redonda y un foco que mira a la cámara.
## Remate: escotilla, foco y baliza del color de acento (se ve de lejos: identifica la sala).
static func _remate(metal: LowPoly, lights: LowPoly, base: Vector3, s: float, staged: bool, accent: Color) -> void:
	var m0 := metal.mark()
	var l0 := lights.mark()
	metal.cylinder(base, base + Vector3(0, HATCH_H * s, 0), 0.36 * s, 0.34 * s, METAL.darkened(0.1), 8)
	metal.cylinder(base + Vector3(0, HATCH_H * s, 0), base + Vector3(0, (HATCH_H + 0.05) * s, 0), 0.26 * s, 0.22 * s, BRASS_RAIL, 8)
	var v := Station.V_AXIS
	var lit := accent.lightened(0.25)
	# Foco hacia la cámara: la cara encendida es del acento
	var lamp := base + Vector3(0, HATCH_H * 0.55 * s, 0) + v * 0.38 * s
	metal.box(lamp, Vector3(0.26, 0.2, 0.16) * s, METAL.darkened(0.35), Station.basis())
	lights.box(lamp + v * 0.085 * s, Vector3(0.2, 0.14, 0.02) * s, lit, Station.basis())
	# Baliza: mástil corto y farol del acento con jaula (punto de color que se lee de lejos)
	var top := base + Vector3(0, (HATCH_H + 0.05) * s, 0)
	var head := top + Vector3(0, 0.42 * s, 0)
	metal.cylinder(top, head - Vector3(0, 0.1 * s, 0), 0.04 * s, 0.035 * s, METAL, 5)
	lights.sphere(head, Vector3(0.15, 0.19, 0.15) * s, lit, 8, 4)
	for k in 4:
		var a := TAU * k / 4.0 + PI / 4.0
		var o := Vector3(cos(a), 0, sin(a)) * 0.17 * s
		metal.cylinder(head + o - Vector3(0, 0.17 * s, 0), head + o + Vector3(0, 0.17 * s, 0), 0.015 * s, 0.015 * s, METAL.darkened(0.2), 3)
	metal.cylinder(head + Vector3(0, 0.17 * s, 0), head + Vector3(0, 0.22 * s, 0), 0.19 * s, 0.1 * s, METAL.darkened(0.2), 6)
	if staged:
		_tag(metal, m0, STAGE_RIBS + 0.235)
		_tag(lights, l0, STAGE_RIBS + 0.235)


static func module_scale(room: int) -> float:
	return BIG if room == 15 else 1.0


## Altura (sobre el suelo de la sala) del borde de arriba de la pared baja.
static func wall_top(room: int, top: float) -> float:
	return top + WALL_H * module_scale(room)


## Altura del cristal sobre el punto (x a lo ancho, z hacia la cámara) de la sala: para poner el
## atrezo del tejado encima del módulo.
static func roof_at(room: int, top: float, x: float = 0.0, z: float = 0.0) -> float:
	if room == 3:
		var rv := TUNNEL_W - WALL_T * 0.5
		return wall_top(room, top) + sqrt(maxf(0.0, rv * rv - z * z))
	var g := GLASS_R * module_scale(room)
	return wall_top(room, top) + sqrt(maxf(0.0, g * g - x * x - z * z))


static func _sph(cg: Vector3, r: float, j: int, k: int, segs: int) -> Vector3:
	var a := TAU * j / segs
	var phi := PI / 2.0 * k / GLASS_RINGS
	return cg + Vector3(cos(a) * cos(phi), sin(phi), sin(a) * cos(phi)) * r


static func _y(p: Vector3, y: float) -> Vector3:
	return Vector3(p.x, y, p.z)


static func _quad_out(lp: LowPoly, a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color, out: Vector3) -> void:
	lp.tri_facing(a, b, c, col, out)
	lp.tri_facing(a, c, d, col, out)


## Guarda el orden de construcción en el alfa de los vértices añadidos desde `from`.
static func _tag(lp: LowPoly, from: int, order: float) -> void:
	for k in range(from, lp.mark()):
		var col := lp._colors[k]
		col.a = order
		lp._colors[k] = col


## Túnel de cristal entre dos cúpulas (de borde a borde). El cristal va en `glass`;
## los aros y el suelo, en `frame`.
static func tunnel(glass: LowPoly, frame: LowPoly, a: Vector3, b: Vector3) -> void:
	var dir := (b - a)
	dir.y = 0.0
	var dist := dir.length()
	dir = dir.normalized()
	var from := a + dir * (DOME_RADIUS * 0.9) + Vector3(0, TUNNEL_HEIGHT, 0)
	var to := b - dir * (DOME_RADIUS * 0.9) + Vector3(0, TUNNEL_HEIGHT, 0)
	if (to - from).dot(dir) <= 0.2:
		return
	var m := CylinderMesh.new()
	m.top_radius = TUNNEL_RADIUS
	m.bottom_radius = TUNNEL_RADIUS
	m.height = from.distance_to(to)
	m.radial_segments = 10
	m.rings = 1
	m.cap_top = false
	m.cap_bottom = false
	glass.add_mesh(m, Transform3D(LowPoly._basis_towards(to - from), (from + to) / 2.0), Color.WHITE)
	# Aros cada ~1,2 m y pasarela
	var n := maxi(2, int((to - from).length() / 1.2))
	for i in n + 1:
		var p := from.lerp(to, float(i) / n)
		frame.cylinder(p - dir * 0.04, p + dir * 0.04, TUNNEL_RADIUS + 0.03, TUNNEL_RADIUS + 0.03, METAL.darkened(0.1), 10)
	var side := dir.cross(Vector3.UP).normalized() * TUNNEL_RADIUS * 0.7
	var floor_y := Vector3(0, -TUNNEL_RADIUS * 0.75, 0)
	frame.quad(from + floor_y - side, from + floor_y + side, to + floor_y + side, to + floor_y - side, Palette.METAL.darkened(0.3))
	frame.quad(from + floor_y - side, to + floor_y - side, to + floor_y + side, from + floor_y + side, Palette.METAL.darkened(0.3))
	# Pilares hasta la arena en los extremos
	for p in [from, to]:
		frame.cylinder(Vector3(p.x, 0.0, p.z), p + floor_y, 0.06, 0.06, METAL.darkened(0.25), 5)


## Anexo de equipos: una sola losa compacta pegada a la cúpula, con las plataformas apenas
## marcadas (el borde turquesa va aparte, en annex_glow, y solo se ve al colocar o mover).
## Bahía técnica (ARTE.md §10b): balcón excavado delante de la sala, con las plataformas de los
## equipos marcadas, barandilla en los bordes que dan al vacío y unión con la cúpula.
## `cells` son los centros en el mundo de las plataformas activas; `rot` orienta el balcón.
static func annex(lp: LowPoly, cells: Array, dome: Vector3, pitch: float, rot: Basis = Basis.IDENTITY) -> void:
	if cells.is_empty():
		return
	var slab := PAD_COLOR.darkened(0.2)
	var u := rot.x
	var v := rot.z
	for c: Vector3 in cells:
		lp.box(c + Vector3(0, -0.06, 0), Vector3(pitch, 0.3, pitch), slab, rot)
		lp.box(c + Vector3(0, 0.1, 0), Vector3(pitch * 0.84, 0.03, pitch * 0.84), PAD_COLOR, rot)
	# Barandilla en los bordes sin vecina (salvo el que mira a la cúpula)
	for c: Vector3 in cells:
		for d: Vector3 in [u, -u, v, -v]:
			var n: Vector3 = c + d * pitch
			var has := false
			for o: Vector3 in cells:
				if o.distance_to(n) < pitch * 0.3:
					has = true
					break
			if has or d.dot(dome - c) > pitch * 0.4:
				continue
			var edge := c + d * pitch * 0.48
			var side := d.cross(Vector3.UP).normalized() * pitch * 0.5
			for e in [-1.0, 1.0]:
				lp.cylinder(edge + side * e, edge + side * e + Vector3(0, 0.42, 0), 0.025, 0.025, METAL, 4)
			lp.cylinder(edge - side + Vector3(0, 0.42, 0), edge + side + Vector3(0, 0.42, 0), 0.03, 0.03, BRASS_RAIL, 4)
	# Pasarela hasta la cúpula
	var near: Vector3 = cells[0]
	for c: Vector3 in cells:
		if c.distance_to(dome) < near.distance_to(dome):
			near = c
	var to_dome := dome - near
	to_dome.y = 0.0
	var gap := to_dome.length() - DOME_RADIUS * 0.9 - pitch * 0.5
	if gap > 0.05:
		var dir := to_dome.normalized()
		var mid := near + dir * (pitch * 0.5 + gap / 2.0)
		lp.box(mid + Vector3(0, 0.0, 0), Vector3(pitch * 0.7, 0.18, gap + 0.1), slab, Basis(Vector3.UP, atan2(dir.x, dir.z)))


## Bordes turquesa de las plataformas (malla aparte que se enciende al colocar o mover equipos).
static func annex_glow(lp: LowPoly, cells: Array, pitch: float, rot: Basis = Basis.IDENTITY) -> void:
	for c: Vector3 in cells:
		var e := pitch * 0.43
		for k in 4:
			var r := rot * Basis(Vector3.UP, PI / 2.0 * k)
			lp.box(c + r * Vector3(0, 0.14, e), Vector3(pitch * 0.86, 0.03, 0.06), Color.WHITE, r)


## Casillas de las 6 plataformas iniciales del anexo de una sala (data/rooms.json annex_offsets).
static func annex_cells(reef_cell: Vector2i) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for o: Array in DataLoader.annex_offsets().slice(0, 6):
		out.append(reef_cell + Vector2i(int(o[0]), int(o[1])))
	return out


## Suelo de obra (sala siguiente): placas metálicas en anillos concéntricos sobre un zócalo.
static func plate_floor(lp: LowPoly, c: Vector3, top: float) -> void:
	var y := c.y + top
	var plinth := ROCK_COLOR.darkened(0.35)
	var n := 16
	for i in n:
		var a1 := TAU * i / n
		var a2 := TAU * (i + 1) / n
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var d2 := Vector3(cos(a2), 0, sin(a2))
		var mid := (d1 + d2).normalized()
		_quad_out(lp, c + d1 * 2.3 + Vector3(0, -0.15, 0), c + d2 * 2.3 + Vector3(0, -0.15, 0), _y(c + d2 * 2.3, y - 0.02), _y(c + d1 * 2.3, y - 0.02), plinth, mid)
	var rings := [[0.0, 0.62, 6], [0.68, 1.36, 12], [1.42, 2.22, 18]]
	for ri in rings.size():
		var r0: float = rings[ri][0]
		var r1: float = rings[ri][1]
		var k: int = rings[ri][2]
		for i in k:
			var gap := 0.03 / maxf(r1, 0.3)
			var a1 := TAU * i / k + gap
			var a2 := TAU * (i + 1) / k - gap
			var col := (METAL.darkened(0.3) if (i + ri) % 2 == 0 else METAL.darkened(0.42))
			var p := [Vector3(cos(a1) * r0, 0, sin(a1) * r0), Vector3(cos(a2) * r0, 0, sin(a2) * r0),
				Vector3(cos(a2) * r1, 0, sin(a2) * r1), Vector3(cos(a1) * r1, 0, sin(a1) * r1)]
			if r0 <= 0.0:
				lp.tri_facing(_y(c, y), _y(c + p[2], y), _y(c + p[3], y), col, Vector3.UP)
			else:
				_quad_out(lp, _y(c + p[0], y), _y(c + p[1], y), _y(c + p[2], y), _y(c + p[3], y), col, Vector3.UP)
