extends RefCounted
## Modelos low-poly de coral por tier, generados por código (una malla por tier, compartida).
## Tamaño unidad: ~1 m de ancho y 1 m de alto; ReefView los escala a la ranura y a la altura
## del coral (data/corals.json). Color base = color del coral en data; el alfa del color por
## vértice marca las puntas (más brillo en el shader).

const LowPoly = preload("res://scripts/world/lowpoly.gd")

static var _cache: Dictionary = {}


static func mesh_for(tier: int, base_color: Color) -> ArrayMesh:
	var key := "%d_%s" % [tier, base_color.to_html()]
	if not _cache.has(key):
		_cache[key] = _build(tier, base_color)
	return _cache[key]


## Proporciones por tier: [ancho, alto] respecto a la huella de la ranura (alto relativo a la
## altura de data; el cerebro y el blando son redondos y su alto sigue al ancho).
static func proportions(tier: int) -> Vector2:
	match tier:
		1:
			return Vector2(1.25, 0.0)
		3:
			return Vector2(1.2, 0.0)
		4:
			return Vector2(1.5, 1.25)
		5:
			return Vector2(1.2, 1.1)
		6:
			return Vector2(1.15, 1.2)
	return Vector2(1.3, 1.2)


## Brillo propio y latido por tier: [glow, pulse, sway].
static func style(tier: int) -> Array:
	match tier:
		2:
			return [0.0, 0.0, 0.6]
		4:
			return [0.0, 0.0, 1.0]
		5:
			return [0.9, 0.0, 0.3]
		6:
			return [1.6, 1.0, 0.2]
	return [0.0, 0.0, 0.3]


static func _build(tier: int, c: Color) -> ArrayMesh:
	var lp := LowPoly.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 1000 + tier
	match tier:
		1:
			_soft(lp, rng, c)
		2:
			_staghorn(lp, rng, c)
		3:
			_brain(lp, rng, c)
		4:
			_fan(lp, rng, c)
		5:
			_fire(lp, rng, c)
		_:
			_luminous(lp, rng, c)
	return lp.commit()


static func _col(c: Color, light: float, tip: float) -> Color:
	var out := c.lightened(light) if light >= 0.0 else c.darkened(-light)
	out.a = tip
	return out


## T1 blando: racimo de bultos redondeados.
static func _soft(lp: LowPoly, rng: RandomNumberGenerator, c: Color) -> void:
	lp.sphere(Vector3(0, 0.28, 0), Vector3(0.36, 0.3, 0.36), _col(c, -0.1, 0.3), 7, 4, 0.03, 1)
	for i in 6:
		var a := TAU * i / 6.0 + rng.randf_range(-0.3, 0.3)
		var r := rng.randf_range(0.16, 0.3)
		var h := rng.randf_range(0.45, 0.85)
		var size := rng.randf_range(0.13, 0.2)
		var p := Vector3(cos(a) * r, h, sin(a) * r)
		lp.cylinder(Vector3(p.x * 0.5, 0.25, p.z * 0.5), p, 0.07, 0.06, _col(c, -0.05, 0.4), 5)
		lp.sphere(p, Vector3(size, size * 0.9, size), _col(c, 0.15, 1.0), 6, 3, 0.015, i)


## T2 cuerno de ciervo: ramas que se dividen.
static func _staghorn(lp: LowPoly, rng: RandomNumberGenerator, c: Color) -> void:
	lp.sphere(Vector3(0, 0.05, 0), Vector3(0.2, 0.1, 0.2), _col(c, -0.25, 0.2), 6, 3)
	for i in 4:
		var a := TAU * i / 4.0 + rng.randf_range(-0.4, 0.4)
		var mid := Vector3(cos(a) * 0.18, 0.45, sin(a) * 0.18)
		lp.cylinder(Vector3(0, 0.05, 0), mid, 0.07, 0.05, _col(c, -0.1, 0.3), 5)
		for j in 2:
			var b := a + (j - 0.5) * 0.9 + rng.randf_range(-0.2, 0.2)
			var tip := mid + Vector3(cos(b) * rng.randf_range(0.15, 0.3), rng.randf_range(0.35, 0.55), sin(b) * rng.randf_range(0.15, 0.3))
			lp.cylinder(mid, tip, 0.05, 0.02, _col(c, 0.1, 0.8), 5)
			lp.sphere(tip, Vector3.ONE * 0.035, _col(c, 0.35, 1.0), 4, 2)


## T3 cerebro: esfera achatada con surcos sinuosos (bandas claras y oscuras).
static func _brain(lp: LowPoly, rng: RandomNumberGenerator, c: Color) -> void:
	var rings := 6
	var segs := 16
	var pts: Array = []
	for i in rings + 1:
		var phi := PI / 2.0 * i / rings
		var row: Array = []
		for j in segs:
			var a := TAU * j / segs
			var r := cos(phi) * 0.5 + rng.randf_range(-0.015, 0.015)
			row.append(Vector3(cos(a) * r, 0.05 + sin(phi) * 0.42, sin(a) * r))
		pts.append(row)
	var apex := Vector3(0, 0.47, 0)
	for i in rings:
		for j in segs:
			var k := (j + 1) % segs
			var quad := [pts[i][j], pts[i][k], pts[i + 1][k], pts[i + 1][j]]
			for t in 2:
				var a: Vector3 = quad[0]
				var b: Vector3 = quad[1 + t]
				var d: Vector3 = quad[2 + t] if i + 1 < rings else apex
				if t == 1:
					b = quad[2]
					d = quad[3] if i + 1 < rings else apex
				var center := (a + b + d) / 3.0
				# Surcos: bandas onduladas que serpentean sobre la superficie
				var band := sin(center.x * 30.0 + sin(center.z * 18.0) * 2.5 + center.y * 10.0)
				var col := _col(c, 0.15, 0.6) if band > 0.0 else _col(c, -0.28, 0.2)
				var out := center
				out.y = maxf(out.y, 0.1)
				lp.tri_facing(a, b, d, col, out)


## T4 gorgonia abanico: abanico plano en celosía (barras finas que se cruzan).
static func _fan(lp: LowPoly, rng: RandomNumberGenerator, c: Color) -> void:
	var base := Vector3(0, 0.0, 0)
	lp.cylinder(base, Vector3(0, 0.25, 0), 0.06, 0.04, _col(c, -0.3, 0.2), 5)
	var root := Vector3(0, 0.25, 0)
	var spokes := 7
	var tips: Array[Vector3] = []
	for i in spokes:
		var a := lerpf(-1.1, 1.1, float(i) / (spokes - 1))
		var r := 0.75 + rng.randf_range(-0.06, 0.06)
		tips.append(root + Vector3(sin(a) * r * 0.62, cos(a) * r, rng.randf_range(-0.03, 0.03)))
	# Radios
	for t in tips:
		_bar(lp, root, t, 0.022, _col(c, 0.0, 0.7))
	# Travesaños en arcos concéntricos (la celosía)
	for k in [0.35, 0.55, 0.75, 0.92]:
		for i in spokes - 1:
			var p1: Vector3 = root.lerp(tips[i], k)
			var p2: Vector3 = root.lerp(tips[i + 1], k)
			_bar(lp, p1, p2, 0.014, _col(c, 0.15 * k, k))


## Barra fina como prisma de 4 caras visible por las dos caras.
static func _bar(lp: LowPoly, a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var dir := (b - a).normalized()
	var side := dir.cross(Vector3.FORWARD).normalized() * w
	var up := Vector3.FORWARD * w
	lp.tri_double(a - side, b - side, b + side, col)
	lp.tri_double(a - side, b + side, a + side, col)
	lp.tri_double(a - up, b - up, b + up, col.darkened(0.15))
	lp.tri_double(a - up, b + up, a + up, col.darkened(0.15))


## T5 fuego: púas (conos) que salen de una base, naranjas con puntas claras.
static func _fire(lp: LowPoly, rng: RandomNumberGenerator, c: Color) -> void:
	lp.sphere(Vector3(0, 0.08, 0), Vector3(0.38, 0.14, 0.38), _col(c, -0.35, 0.1), 7, 3, 0.03, 3)
	for i in 11:
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 0.3
		var from := Vector3(cos(a) * r, 0.1, sin(a) * r)
		var lean := Vector3(cos(a), 0, sin(a)) * r * 0.6
		var h := rng.randf_range(0.55, 1.0) * (1.0 - r * 0.8)
		var tip := from + lean + Vector3(0, h, 0)
		var mid := from.lerp(tip, 0.55)
		lp.cylinder(from, mid, rng.randf_range(0.06, 0.09), 0.045, _col(c, -0.1, 0.4), 5)
		lp.cylinder(mid, tip, 0.045, 0.0, _col(c.lerp(Color(1.0, 0.85, 0.3), 0.6), 0.1, 1.0), 5)


## T6 luminiscente: cristales alargados que salen de una roca oscura.
static func _luminous(lp: LowPoly, rng: RandomNumberGenerator, c: Color) -> void:
	lp.sphere(Vector3(0, 0.06, 0), Vector3(0.4, 0.13, 0.4), Color(0.12, 0.14, 0.22, 0.0), 7, 3, 0.04, 6)
	for i in 7:
		var a := TAU * i / 7.0 + rng.randf_range(-0.3, 0.3)
		var r := 0.08 + rng.randf() * 0.22
		var from := Vector3(cos(a) * r, 0.08, sin(a) * r)
		var h := rng.randf_range(0.5, 1.0) * (1.0 - r)
		var tip := from + Vector3(cos(a) * r * 0.5, h, sin(a) * r * 0.5)
		var w := rng.randf_range(0.06, 0.1)
		var mid := from.lerp(tip, 0.7)
		lp.cylinder(from, mid, w * 0.7, w, _col(c, -0.05, 0.6), 4)
		lp.cylinder(mid, tip, w, 0.0, _col(c, 0.4, 1.0), 4)
	lp.sphere(Vector3(0, 0.35, 0), Vector3.ONE * 0.1, _col(c, 0.6, 1.0), 6, 3)
