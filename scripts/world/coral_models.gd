extends RefCounted
## Modelos low-poly de coral por tier, generados por código (una malla por tier y nivel de detalle,
## compartida). Tamaño unidad: ~1 m de ancho y 1 m de alto; ReefView los escala a la ranura y a la
## altura del coral (data/corals.json). Siluetas (ARTE.md §5b):
##   T1 matas blandas con pólipos · T2 ramificado con puntas claras · T3 cerebro con surcos marcados
##   T4 abanico de celosía fina · T5 púas con las puntas encendidas · T6 bioluminiscente
## Dos niveles de detalle (LOD): `detail` = con todo detalle (de cerca); si no, simple (vista general).
## Datos por vértice que lee coral_mm.gdshader:
##   - COLOR.a: 0 en la base .. 1 en las puntas (degradado y brillo).
##   - CUSTOM0.xyz: hacia dónde se recoge la punta de cada tentáculo de pólipo (se abren y cierran).
##   - CUSTOM0.w: estrellas que necesita la pieza para verse (0 = siempre): más ramas con cada estrella.

const LowPoly = preload("res://scripts/world/lowpoly.gd")

static var _cache: Dictionary = {}


static func mesh_for(tier: int, base_color: Color, detail: bool = false) -> ArrayMesh:
	var key := "%d_%s_%d" % [tier, base_color.to_html(), int(detail)]
	if not _cache.has(key):
		_cache[key] = _build(tier, base_color, detail)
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


## Brillo propio, latido y vaivén por tier: [glow, pulse, sway].
static func style(tier: int) -> Array:
	match tier:
		1:
			return [0.15, 0.0, 0.5]
		2:
			return [0.2, 0.0, 0.5]
		3:
			return [0.1, 0.0, 0.15]
		4:
			return [0.25, 0.0, 1.0]
		5:
			return [1.3, 0.0, 0.3]
		6:
			return [1.8, 1.0, 0.25]
	return [0.0, 0.0, 0.3]


# ---------------------------------------------------------------- construcción

## Estado de un modelo en construcción: la malla y los rangos de vértices con datos extra.
class Build:
	var lp := LowPoly.new()
	var rng := RandomNumberGenerator.new()
	var d := false             # con todo detalle
	var polyps: Array = []     # [desde, hasta, base, punta]: tentáculos que se recogen hacia la base
	var stars: Array = []      # [desde, hasta, estrellas]


static func _build(tier: int, c: Color, detail: bool) -> ArrayMesh:
	var b := Build.new()
	b.d = detail
	b.rng.seed = 1000 + tier
	match tier:
		1:
			_soft(b, c)
		2:
			_staghorn(b, c)
		3:
			_brain(b, c)
		4:
			_fan(b, c)
		5:
			_fire(b, c)
		_:
			_luminous(b, c)
	return _commit(b)


static func _commit(b: Build) -> ArrayMesh:
	var lp := b.lp
	lp.shade_vertical(0)  # oclusión falsa: más oscuro abajo (ARTE.md §3)
	var n := lp._verts.size()
	var custom := PackedFloat32Array()
	custom.resize(n * 4)
	for s: Array in b.stars:
		for k in range(int(s[0]), int(s[1])):
			custom[k * 4 + 3] = float(s[2])
	for p: Array in b.polyps:
		var base: Vector3 = p[2]
		var tip: Vector3 = p[3]
		for k in range(int(p[0]), int(p[1])):
			if lp._verts[k].distance_to(tip) < 0.004:
				var back := base - tip
				custom[k * 4] = back.x
				custom[k * 4 + 1] = back.y
				custom[k * 4 + 2] = back.z
	var mesh := ArrayMesh.new()
	if n == 0:
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = lp._verts
	arrays[Mesh.ARRAY_NORMAL] = lp._normals
	arrays[Mesh.ARRAY_COLOR] = lp._colors
	arrays[Mesh.ARRAY_CUSTOM0] = custom
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {},
		Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	return mesh


static func _col(c: Color, light: float, tip: float) -> Color:
	var out := c.lightened(light) if light >= 0.0 else c.darkened(-light)
	out.a = tip
	return out


## Marca las piezas añadidas desde `from` como "solo con `need` estrellas o más".
static func _star(b: Build, from: int, need: int) -> void:
	if need > 0:
		b.stars.append([from, b.lp.mark(), need])


## Pólipo: boca clara y una corona de tentáculos que se abren y se cierran (shader).
static func _polyp(b: Build, p: Vector3, nrm: Vector3, size: float, c: Color) -> void:
	var lp := b.lp
	var n := nrm.normalized()
	var t := n.cross(Vector3.FORWARD if absf(n.z) < 0.9 else Vector3.RIGHT).normalized()
	var u := n.cross(t)
	var tentacles := 4 if b.d else 3
	lp.sphere(p, Vector3.ONE * size * 0.45, _col(c, 0.35, 0.8), 4, 2)
	for k in tentacles:
		var a := TAU * k / tentacles
		var dir := (n * 0.8 + (t * cos(a) + u * sin(a)) * 0.75).normalized()
		var from := lp.mark()
		var tip := p + dir * size * 1.6
		lp.cylinder(p, tip, size * 0.22, 0.0, _col(c, 0.5, 1.0), 3)
		b.polyps.append([from, lp.mark(), p, tip])


# ---------------------------------------------------------------- tiers

## T1 matas blandas: lóbulos carnosos con pólipos que se abren y cierran.
static func _soft(b: Build, c: Color) -> void:
	var lp := b.lp
	var rng := b.rng
	lp.sphere(Vector3(0, 0.2, 0), Vector3(0.38, 0.24, 0.38), _col(c, -0.35, 0.1), 8 if b.d else 5, 3, 0.03, 1)
	var lobes := 8 if b.d else 4
	for i in lobes + 5:
		var need := maxi(0, i - lobes + 1)  # 5 lóbulos más, uno por estrella
		if need > 0 and not b.d and need % 2 == 1:
			continue
		var from := lp.mark()
		var a := TAU * i / lobes + rng.randf_range(-0.3, 0.3) + (0.5 if need > 0 else 0.0)
		var r := rng.randf_range(0.12, 0.32)
		var h := rng.randf_range(0.42, 0.82) * (0.85 if need > 0 else 1.0)
		var size := rng.randf_range(0.12, 0.18)
		var p := Vector3(cos(a) * r, h, sin(a) * r)
		var root := Vector3(p.x * 0.4, 0.22, p.z * 0.4)
		lp.cylinder(root, p, size * 0.75, size * 0.6, _col(c, -0.15, 0.35), 6 if b.d else 5)
		lp.sphere(p, Vector3(size, size * 0.85, size), _col(c, 0.1, 0.75), 7 if b.d else 5, 3 if b.d else 2, 0.012, i)
		var out := (p - root).normalized()
		if b.d:
			_polyp(b, p + out * size * 0.8, out, 0.045, c)
		_star(b, from, need)


## T2 ramificado (cuerno de ciervo): ramas que se dividen, con puntas claras.
static func _staghorn(b: Build, c: Color) -> void:
	var lp := b.lp
	var rng := b.rng
	lp.sphere(Vector3(0, 0.05, 0), Vector3(0.22, 0.1, 0.22), _col(c, -0.4, 0.05), 6, 3)
	var trunks := 5 if b.d else 4
	var sides := 5 if b.d else 3
	for i in trunks + 3:
		var need: int = 0 if i < trunks else [1, 3, 5][i - trunks]
		if need > 0 and not b.d and need != 3:
			continue
		var from := lp.mark()
		var a := TAU * i / trunks + rng.randf_range(-0.35, 0.35) + (0.6 if need > 0 else 0.0)
		var mid := Vector3(cos(a) * 0.2, rng.randf_range(0.35, 0.48), sin(a) * 0.2)
		lp.cylinder(Vector3(0, 0.05, 0), mid, 0.075, 0.055, _col(c, -0.2, 0.25), sides)
		for j in 2:
			var bj := a + (j - 0.5) * 0.95 + rng.randf_range(-0.2, 0.2)
			var reach := rng.randf_range(0.14, 0.26)
			var fork := mid + Vector3(cos(bj) * reach, rng.randf_range(0.22, 0.34), sin(bj) * reach)
			lp.cylinder(mid, fork, 0.05, 0.038, _col(c, -0.05, 0.55), sides)
			var tips := 2 if b.d else 1
			for t in tips:
				var bt := bj + (t - 0.5) * 0.7 * float(tips - 1)
				var tip := fork + Vector3(cos(bt) * 0.1, rng.randf_range(0.18, 0.3), sin(bt) * 0.1)
				# Puntas claras: casi blancas, como el coral vivo que crece
				lp.cylinder(fork, tip, 0.036, 0.016, _col(c.lerp(Color.WHITE, 0.55), 0.1, 1.0), sides)
				if b.d and t == 0:
					_polyp(b, tip, tip - fork, 0.022, c)
				elif b.d:
					lp.sphere(tip, Vector3.ONE * 0.03, _col(c.lerp(Color.WHITE, 0.7), 0.2, 1.0), 4, 2)
		# Más ramitas en la estrella 2 y 4
		if b.d and need == 0 and i < 2:
			var f2 := lp.mark()
			var side := mid + Vector3(cos(a + 1.6) * 0.18, 0.12, sin(a + 1.6) * 0.18)
			lp.cylinder(mid, side, 0.04, 0.02, _col(c.lerp(Color.WHITE, 0.5), 0.1, 1.0), sides)
			_star(b, f2, 2 + i * 2)
		_star(b, from, need)


## T3 cerebro: cúpula achatada con surcos sinuosos hundidos (relieve de verdad con detalle).
static func _brain(b: Build, c: Color) -> void:
	var lp := b.lp
	var rings := 11 if b.d else 5
	var segs := 28 if b.d else 12
	# Crestas sinuosas (meandros) de un cerebro de verdad: con volumen en la geometría
	var groove := func(p: Vector3) -> float:
		return sin(p.x * 13.0 + sin(p.z * 8.0) * 2.2 + p.y * 5.0)
	var amp := 0.15 if b.d else 0.08
	var pts: Array = []
	for i in rings + 1:
		var phi := PI / 2.0 * i / rings
		var row: Array = []
		for j in segs:
			var a := TAU * j / segs
			var p := Vector3(cos(a) * cos(phi) * 0.5, 0.05 + sin(phi) * 0.42, sin(a) * cos(phi) * 0.5)
			if i > 0 and i < rings:
				# Cresta redondeada y surco estrecho y hondo: sqrt de la onda (0..1)
				var g: float = groove.call(p)
				var ridge := sqrt(clampf(0.5 + 0.5 * g, 0.0, 1.0))
				p = Vector3(0, 0.05, 0) + (p - Vector3(0, 0.05, 0)) * (1.0 - amp + amp * ridge)
			row.append(p)
		pts.append(row)
	var apex := Vector3(0, 0.47, 0)
	for i in rings:
		for j in segs:
			var k := (j + 1) % segs
			var q: Array = [pts[i][j], pts[i][k], pts[i + 1][k], pts[i + 1][j]]
			var tris: Array = [[q[0], q[1], q[2]], [q[0], q[2], q[3]]] if i + 1 < rings else [[q[0], q[1], apex]]
			for t: Array in tris:
				var center: Vector3 = (t[0] + t[1] + t[2]) / 3.0
				var g: float = groove.call(center)
				# Surcos con mucho contraste: crestas claras y surcos casi negros, algo más fríos
				var col := _col(c, 0.38, 0.95)
				if g < -0.35:
					col = _col(c.lerp(Color("#1A2236"), 0.35), -0.72, 0.0)
				elif g < 0.25:
					col = _col(c, -0.25, 0.4)  # ladera de la cresta
				var out := center - Vector3(0, 0.0, 0)
				out.y = maxf(out.y, 0.1)
				lp.tri_facing(t[0], t[1], t[2], col, out)
	# Pólipos diminutos en las crestas y cerebros pequeños que crecen con las estrellas
	if b.d:
		for k in 6:
			var a := TAU * k / 6.0 + 0.4
			var p := Vector3(cos(a) * 0.26, 0.42, sin(a) * 0.26)
			_polyp(b, p, p - Vector3(0, 0.1, 0), 0.025, c)
	for k in 2:
		var from := lp.mark()
		var a := 0.8 + k * 2.6
		lp.sphere(Vector3(cos(a) * 0.5, 0.1, sin(a) * 0.5), Vector3(0.17, 0.13, 0.17), _col(c, 0.05, 0.5), 7 if b.d else 5, 3, 0.02, 40 + k)
		_star(b, from, 2 + k * 2)


## T4 abanico (gorgonia): celosía fina de radios y travesaños, con abanicos extra por estrella.
static func _fan(b: Build, c: Color) -> void:
	var lp := b.lp
	lp.cylinder(Vector3.ZERO, Vector3(0, 0.25, 0), 0.06, 0.04, _col(c, -0.4, 0.1), 5)
	_fan_blade(b, c, Vector3(0, 0.25, 0), 1.0, 0.0, 0)
	if b.d:
		_fan_blade(b, c, Vector3(0.04, 0.2, -0.06), 0.62, 0.5, 0)
	_fan_blade(b, c, Vector3(-0.05, 0.12, 0.02), 0.5, -0.9, 1)
	_fan_blade(b, c, Vector3(0.05, 0.12, 0.02), 0.5, 0.9, 3)
	if b.d:
		_fan_blade(b, c, Vector3(0, 0.6, 0.03), 0.4, 0.2, 5)


static func _fan_blade(b: Build, c: Color, root: Vector3, s: float, lean: float, need: int) -> void:
	var lp := b.lp
	var from := lp.mark()
	var spokes := (11 if b.d else 7) if s > 0.7 else (7 if b.d else 5)
	var arcs: Array = [0.28, 0.42, 0.56, 0.7, 0.82, 0.93] if b.d else [0.35, 0.6, 0.85]
	var tips: Array[Vector3] = []
	var rot := Basis(Vector3.BACK, lean * 0.5)
	for i in spokes:
		var a := lerpf(-1.15, 1.15, float(i) / (spokes - 1))
		var r := (0.75 + b.rng.randf_range(-0.06, 0.06)) * s
		tips.append(root + rot * Vector3(sin(a) * r * 0.62, cos(a) * r, b.rng.randf_range(-0.03, 0.03)))
	var w := 0.018 if b.d else 0.022
	for t in tips:
		_bar(lp, root, t, w, _col(c, -0.1, 0.5))
	for k: float in arcs:
		for i in spokes - 1:
			_bar(lp, root.lerp(tips[i], k), root.lerp(tips[i + 1], k), w * 0.65, _col(c, 0.2 * k, k))
	if b.d:
		for i in range(0, spokes, 3):
			_polyp(b, tips[i], tips[i] - root, 0.02, c)
	_star(b, from, need)


## Barra fina como prisma plano visible por las dos caras.
static func _bar(lp: LowPoly, a: Vector3, b: Vector3, w: float, col: Color) -> void:
	var dir := (b - a).normalized()
	var side := dir.cross(Vector3.FORWARD).normalized() * w
	lp.tri_double(a - side, b - side, b + side, col)
	lp.tri_double(a - side, b + side, a + side, col)


## T5 fuego: púas que salen de una base oscura, con las puntas encendidas.
static func _fire(b: Build, c: Color) -> void:
	var lp := b.lp
	var rng := b.rng
	lp.sphere(Vector3(0, 0.08, 0), Vector3(0.38, 0.14, 0.38), _col(c, -0.45, 0.0), 7, 3, 0.03, 3)
	var spikes := 15 if b.d else 9
	var sides := 5 if b.d else 4
	var hot := c.lerp(Color(1.0, 0.86, 0.35), 0.65)
	for i in spikes + 5:
		var need := maxi(0, i - spikes + 1)
		if need > 0 and not b.d and need % 2 == 1:
			continue
		var from := lp.mark()
		var a := rng.randf() * TAU
		var r := sqrt(rng.randf()) * 0.3
		var base := Vector3(cos(a) * r, 0.1, sin(a) * r)
		var lean := Vector3(cos(a), 0, sin(a)) * (r * 0.6 + 0.05)
		var h := rng.randf_range(0.55, 1.0) * (1.0 - r * 0.8) * (0.8 if need > 0 else 1.0)
		var tip := base + lean + Vector3(0, h, 0)
		var mid := base.lerp(tip, 0.5)
		var w := rng.randf_range(0.06, 0.09)
		lp.cylinder(base, mid, w, w * 0.65, _col(c, -0.2, 0.3), sides)
		if b.d:
			var hi := mid.lerp(tip, 0.55)
			lp.cylinder(mid, hi, w * 0.65, w * 0.35, _col(c, 0.0, 0.6), sides)
			lp.cylinder(hi, tip, w * 0.35, 0.0, _col(hot, 0.15, 1.0), sides)
			lp.sphere(tip, Vector3.ONE * w * 0.3, _col(hot.lerp(Color.WHITE, 0.5), 0.3, 1.0), 4, 2)
		else:
			lp.cylinder(mid, tip, w * 0.65, 0.0, _col(hot, 0.1, 1.0), sides)
		_star(b, from, need)
	if b.d:
		for k in 4:
			var a := TAU * k / 4.0 + 0.3
			var p := Vector3(cos(a) * 0.3, 0.17, sin(a) * 0.3)
			_polyp(b, p, p, 0.03, c)


## T6 bioluminiscente: cristales y zarcillos que brillan y laten, con perlas de luz.
static func _luminous(b: Build, c: Color) -> void:
	var lp := b.lp
	var rng := b.rng
	lp.sphere(Vector3(0, 0.06, 0), Vector3(0.4, 0.13, 0.4), Color(0.1, 0.12, 0.2, 0.0), 7, 3, 0.04, 6)
	var stalks := 9 if b.d else 6
	var sides := 5 if b.d else 4
	for i in stalks + 5:
		var need := maxi(0, i - stalks + 1)
		if need > 0 and not b.d and need % 2 == 1:
			continue
		var from := lp.mark()
		var a := TAU * i / stalks + rng.randf_range(-0.3, 0.3) + (0.35 if need > 0 else 0.0)
		var r := 0.08 + rng.randf() * 0.22
		var base := Vector3(cos(a) * r, 0.08, sin(a) * r)
		var h := rng.randf_range(0.5, 1.0) * (1.0 - r) * (0.75 if need > 0 else 1.0)
		var tip := base + Vector3(cos(a) * r * 0.5, h, sin(a) * r * 0.5)
		var w := rng.randf_range(0.06, 0.1)
		var mid := base.lerp(tip, 0.7)
		lp.cylinder(base, mid, w * 0.7, w, _col(c, -0.25, 0.35), sides)
		lp.cylinder(mid, tip, w, 0.0, _col(c, 0.45, 1.0), sides)
		if b.d:
			# Perlas de luz a lo largo del tallo
			for k in 2:
				var q := base.lerp(mid, 0.35 + k * 0.4) + Vector3(cos(a + 1.6), 0, sin(a + 1.6)) * w * 0.9
				lp.sphere(q, Vector3.ONE * 0.03, _col(c.lerp(Color.WHITE, 0.4), 0.4, 1.0), 4, 2)
		_star(b, from, need)
	lp.sphere(Vector3(0, 0.3, 0), Vector3.ONE * 0.1, _col(c, 0.6, 1.0), 6, 3)
	if b.d:
		# Zarcillos luminosos que se recogen y se estiran
		for k in 5:
			var a := TAU * k / 5.0 + 0.6
			var p := Vector3(cos(a) * 0.22, 0.14, sin(a) * 0.22)
			_polyp(b, p, p + Vector3(0, 0.15, 0), 0.045, c.lerp(Color.WHITE, 0.3))
