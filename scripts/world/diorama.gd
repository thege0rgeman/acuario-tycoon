extends RefCounted
## Piezas fijas del "diorama" de cada sala, que se juntan en una sola malla para todas las
## salas (pocas llamadas de dibujo): roca con arena, algas y anémonas; cúpula de cristal con
## nervios; túneles de cristal entre salas; anexo de 6 plataformas de equipos.
## Todas las funciones añaden triángulos a un LowPoly en coordenadas del mundo.

const LowPoly = preload("res://scripts/world/lowpoly.gd")
const DataLoader = preload("res://scripts/core/data_loader.gd")
const Palette = preload("res://scripts/world/palette.gd")

const DOME_RADIUS := 2.35      # m (la roca mide ~4,3 m de ancho)
const DOME_HEIGHT := 2.45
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


## Forma de la cúpula de cada sala (ARTE.md §5; ver room_themes.gd). Claves opcionales:
##   r, h: radio y altura relativos · seg: lados (6 = hexagonal) · stretch: escala X/Z (planta
##   alargada) · yaw: giro en grados · ribs: meridianos · rib_w: grosor · ring: color del anillo
##   de la base (acento de la sala) · top: {"r", "h"} segunda cúpula encima (cúpula doble).
static func dome_basis(shape: Dictionary) -> Basis:
	var st: Vector2 = shape.get("stretch", Vector2.ONE)
	var r := float(shape.get("r", 1.0))
	return Basis(Vector3.UP, deg_to_rad(float(shape.get("yaw", 0.0)))) * Basis.from_scale(
		Vector3(DOME_RADIUS * r * st.x, DOME_HEIGHT * float(shape.get("h", 1.0)), DOME_RADIUS * r * st.y))


## Cúpula de cristal (solo el cristal; los nervios van en dome_frame()).
static func dome_glass(lp: LowPoly, center: Vector3, shape: Dictionary = {}) -> void:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.is_hemisphere = true
	m.radial_segments = int(shape.get("seg", 20))
	m.rings = int(shape.get("rings", 6))
	lp.add_mesh(m, Transform3D(dome_basis(shape), center), Color.WHITE)
	if shape.has("top"):
		var t: Dictionary = shape["top"]
		var b := dome_basis(shape)
		var top_center := center + Vector3(0, b.y.length() * 0.92, 0)
		lp.add_mesh(m, Transform3D(Basis.from_scale(Vector3(DOME_RADIUS * float(t["r"]), DOME_HEIGHT * float(t["h"]), DOME_RADIUS * float(t["r"]))), top_center), Color.WHITE)


## Nervios de la cúpula: anillo en la base (del color de acento de la sala) y meridianos.
static func dome_frame(lp: LowPoly, center: Vector3, shape: Dictionary = {}) -> void:
	var start := lp.mark()
	var b := dome_basis(shape)
	var ring_col: Color = shape.get("ring", METAL.darkened(0.2))
	var seg := int(shape.get("seg", 20))
	var ring := 20 if seg > 8 else seg
	for i in ring:
		var a1 := TAU * i / ring
		var a2 := TAU * (i + 1) / ring
		lp.cylinder(center + b * Vector3(cos(a1), 0.02, sin(a1)), center + b * Vector3(cos(a2), 0.02, sin(a2)), 0.05, 0.05, ring_col, 3)
	var ribs := int(shape.get("ribs", 6))
	var w := float(shape.get("rib_w", 0.022))
	for m in ribs:
		var a := TAU * m / ribs + (PI / 6.0 if seg > 8 else 0.0)
		var prev := center + b * Vector3(cos(a), 0, sin(a))
		for k in range(1, 7):
			var phi := PI / 2.0 * k / 6.0
			var p := center + b * Vector3(cos(a) * cos(phi), sin(phi), sin(a) * cos(phi))
			lp.cylinder(prev, p, w, w, METAL.lightened(0.2), 3)
			prev = p
	lp.shade_vertical(start, 0.6, 1.08)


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
