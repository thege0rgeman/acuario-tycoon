extends RefCounted
## Utilidades para construir mallas low-poly por código (flat shading y color por vértice).
## Todas las piezas de un objeto se juntan en una sola malla con colores por vértice, para que
## cada objeto sea una sola llamada de dibujo (importante en móviles de gama media).
## ARTE.md §3-4: cada pieza es más clara arriba y más oscura abajo (degradado por vértice) y
## las cajas y cilindros llevan un bisel pequeño que atrapa la luz.

## Degradado de cada pieza (esfera, cilindro, caja) y del objeto entero (en commit).
const PIECE_BOTTOM := 0.86
const PIECE_TOP := 1.04
const OBJECT_BOTTOM := 0.62
const OBJECT_TOP := 1.06
## Tamaño mínimo para biselar: cajas con su lado menor >= 0,18 m; cilindros de radio >= 0,15 m.
const BEVEL_MIN_SIZE := 0.18
const BEVEL_MIN_RADIUS := 0.15

var _verts := PackedVector3Array()
var _normals := PackedVector3Array()
var _colors := PackedColorArray()


## Índice del siguiente vértice: para oscurecer luego un grupo de piezas con shade_vertical().
func mark() -> int:
	return _verts.size()


## Degradado vertical (más oscuro abajo) en los vértices añadidos desde `from`.
func shade_vertical(from: int, bottom: float = OBJECT_BOTTOM, top: float = OBJECT_TOP) -> void:
	if from >= _verts.size():
		return
	var lo := INF
	var hi := -INF
	for i in range(from, _verts.size()):
		lo = minf(lo, _verts[i].y)
		hi = maxf(hi, _verts[i].y)
	var span := maxf(hi - lo, 0.001)
	for i in range(from, _verts.size()):
		var k := lerpf(bottom, top, clampf((_verts[i].y - lo) / span, 0.0, 1.0))
		var c := _colors[i]
		_colors[i] = Color(c.r * k, c.g * k, c.b * k, c.a)


## Triángulo con normal plana (aspecto facetado). Godot dibuja la cara delantera con los
## vértices en sentido horario vistos desde delante; la normal sale hacia ese lado.
func tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	for v in [a, b, c]:
		_verts.append(v)
		_normals.append(n)
		_colors.append(color)


func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, color: Color) -> void:
	tri(a, b, c, color)
	tri(a, c, d, color)


## Triángulo orientado para que su cara delantera mire hacia `up` (suelos, abanicos...).
func tri_facing(a: Vector3, b: Vector3, c: Vector3, color: Color, up: Vector3 = Vector3.UP) -> void:
	if (c - a).cross(b - a).dot(up) < 0.0:
		tri(a, c, b, color)
	else:
		tri(a, b, c, color)


## Triángulo visible por las dos caras (abanicos finos).
func tri_double(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	tri(a, b, c, color)
	tri(a, c, b, color)


## Copia una malla (p. ej. SphereMesh) con flat shading, un color y una transformación.
func add_mesh(mesh: Mesh, xform: Transform3D, color: Color, jitter: float = 0.0, seed: int = 0) -> void:
	var start := mark()
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var arrays := mesh.surface_get_arrays(0)
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	# Deformación aleatoria por vértice compartido (rocas, corales irregulares)
	var moved := {}
	if jitter > 0.0:
		for v in verts:
			var key := v.snapped(Vector3.ONE * 0.001)
			if not moved.has(key):
				moved[key] = Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * jitter
	var get_v := func(i: int) -> Vector3:
		var v := verts[i]
		if jitter > 0.0:
			v += moved[v.snapped(Vector3.ONE * 0.001)]
		return xform * v
	if idx.is_empty():
		for i in range(0, verts.size(), 3):
			tri(get_v.call(i), get_v.call(i + 1), get_v.call(i + 2), color)
	else:
		for i in range(0, idx.size(), 3):
			tri(get_v.call(idx[i]), get_v.call(idx[i + 1]), get_v.call(idx[i + 2]), color)
	shade_vertical(start, PIECE_BOTTOM, PIECE_TOP)


## Esfera low-poly.
func sphere(center: Vector3, radius: Vector3, color: Color, segments: int = 8, rings: int = 4, jitter: float = 0.0, seed: int = 0) -> void:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.radial_segments = segments
	m.rings = rings
	add_mesh(m, Transform3D(Basis.from_scale(radius), center), color, jitter, seed)


## Cilindro (o cono si top_radius = 0) entre dos puntos, con los bordes de las tapas
## biselados (ARTE.md §4) si es lo bastante grueso.
func cylinder(from: Vector3, to: Vector3, bottom_radius: float, top_radius: float, color: Color, segments: int = 6) -> void:
	var length := from.distance_to(to)
	var bevel := minf(0.035, minf(length, maxf(bottom_radius, top_radius)) * 0.22)
	if maxf(bottom_radius, top_radius) >= BEVEL_MIN_RADIUS and length >= 0.2 and minf(bottom_radius, top_radius if top_radius > 0.0 else bottom_radius) > bevel * 1.5:
		_bevel_cylinder(Transform3D(_basis_towards(to - from), from), length, bottom_radius, top_radius, color, segments, bevel)
		return
	var m := CylinderMesh.new()
	m.bottom_radius = bottom_radius
	m.top_radius = top_radius
	m.height = from.distance_to(to)
	m.radial_segments = segments
	m.rings = 0  # sin anillos intermedios: no cambian nada en flat shading y gastan triángulos
	m.cap_top = top_radius > 0.0
	# La tapa de abajo de una pieza que sube no se ve nunca desde la cámara isométrica (de arriba)
	m.cap_bottom = (to - from).normalized().y < 0.5
	add_mesh(m, Transform3D(_basis_towards(to - from), (from + to) / 2.0), color)


## Caja con aristas biseladas (chaflán) si es lo bastante grande (ARTE.md §4).
func box(center: Vector3, size: Vector3, color: Color, rot: Basis = Basis.IDENTITY) -> void:
	var smallest := minf(size.x, minf(size.y, size.z))
	var bevel := minf(0.045, smallest * 0.2)
	# Solo las piezas grandes llevan bisel (en las pequeñas no se ve y cuesta triángulos)
	if smallest < BEVEL_MIN_SIZE or maxf(size.x, maxf(size.y, size.z)) < 0.5:
		var m := BoxMesh.new()
		m.size = size
		add_mesh(m, Transform3D(rot, center), color)
		return
	var start := mark()
	var xf := Transform3D(rot, center)
	var h := size / 2.0
	var inner := h - Vector3.ONE * bevel
	# Caras: cada eje y cada sentido, reducidas por el bisel
	for ax in 3:
		for sgn in [-1.0, 1.0]:
			var pts: Array[Vector3] = []
			for corner in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
				var v := Vector3.ZERO
				v[ax] = sgn * h[ax]
				v[(ax + 1) % 3] = corner.x * inner[(ax + 1) % 3]
				v[(ax + 2) % 3] = corner.y * inner[(ax + 2) % 3]
				pts.append(xf * v)
			var out := Vector3.ZERO
			out[ax] = sgn
			_quad_facing(pts, color, rot * out)
	# Chaflanes de las 12 aristas
	for ai in 3:
		var aj := (ai + 1) % 3
		var ak := (ai + 2) % 3
		for si in [-1.0, 1.0]:
			for sj in [-1.0, 1.0]:
				var pts: Array[Vector3] = []
				for sk in [-1.0, 1.0]:
					var p1 := Vector3.ZERO
					p1[ai] = si * h[ai]
					p1[aj] = sj * inner[aj]
					p1[ak] = sk * inner[ak]
					var p2 := Vector3.ZERO
					p2[ai] = si * inner[ai]
					p2[aj] = sj * h[aj]
					p2[ak] = sk * inner[ak]
					pts.append(xf * p1)
					pts.append(xf * p2)
				var out := Vector3.ZERO
				out[ai] = si
				out[aj] = sj
				_quad_facing([pts[0], pts[1], pts[3], pts[2]], color, rot * out)
	# Esquinas: 8 triángulos
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			for sz in [-1.0, 1.0]:
				var sg := Vector3(sx, sy, sz)
				var a := sg * Vector3(h.x, inner.y, inner.z)
				var b := sg * Vector3(inner.x, h.y, inner.z)
				var c := sg * Vector3(inner.x, inner.y, h.z)
				tri_facing(xf * a, xf * b, xf * c, color, rot * sg)
	shade_vertical(start, PIECE_BOTTOM, PIECE_TOP)


func _quad_facing(pts: Array, color: Color, out: Vector3) -> void:
	tri_facing(pts[0], pts[1], pts[2], color, out)
	tri_facing(pts[0], pts[2], pts[3], color, out)


## Cilindro a lo largo de Y local (desde y = 0 hasta `length`) con chaflán en las tapas.
func _bevel_cylinder(xf: Transform3D, length: float, rb: float, rt: float, color: Color, n: int, bevel: float) -> void:
	var start := mark()
	var cone := rt <= 0.0
	# Anillos de abajo arriba: [altura, radio]
	var rings: Array = [[0.0, rb - bevel], [bevel, rb]]
	if cone:
		rings.append([length, 0.0])
	else:
		var r_top_side := lerpf(rb, rt, (length - bevel) / length)
		rings.append([length - bevel, r_top_side])
		rings.append([length, rt - bevel])
	var ring_pts: Array = []
	for ring: Array in rings:
		var pts: Array[Vector3] = []
		for i in n:
			var a := TAU * i / n
			pts.append(xf * Vector3(cos(a) * ring[1], ring[0], sin(a) * ring[1]))
		ring_pts.append(pts)
	var axis := xf.basis.y.normalized()
	var center_bottom := xf * Vector3.ZERO
	var center_top := xf * Vector3(0, length, 0)
	for i in n:
		var j := (i + 1) % n
		# Tapa de abajo
		tri_facing(center_bottom, ring_pts[0][i], ring_pts[0][j], color, -axis)
		# Costados y chaflanes
		for r in ring_pts.size() - 1:
			var a: Vector3 = ring_pts[r][i]
			var b: Vector3 = ring_pts[r][j]
			var c: Vector3 = ring_pts[r + 1][j]
			var d: Vector3 = ring_pts[r + 1][i]
			var mid := (a + b + c + d) / 4.0
			var out := mid - (center_bottom + axis * axis.dot(mid - center_bottom))
			tri_facing(a, b, c, color, out)
			tri_facing(a, c, d, color, out)
		# Tapa de arriba
		if not cone:
			tri_facing(center_top, ring_pts[-1][i], ring_pts[-1][j], color, axis)
	shade_vertical(start, PIECE_BOTTOM, PIECE_TOP)


## Malla final. Con `object_gradient`, todo el objeto se oscurece hacia abajo (ARTE.md §3);
## las mallas que juntan muchos objetos del mundo lo hacen por objeto y pasan false.
func commit(object_gradient: bool = true) -> ArrayMesh:
	if object_gradient:
		shade_vertical(0)
	var mesh := ArrayMesh.new()
	if _verts.is_empty():
		return mesh
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = _verts
	arrays[Mesh.ARRAY_NORMAL] = _normals
	arrays[Mesh.ARRAY_COLOR] = _colors
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Base cuyo eje Y apunta en la dirección dada.
static func _basis_towards(dir: Vector3) -> Basis:
	var y := dir.normalized()
	var x := y.cross(Vector3.FORWARD)
	if x.length_squared() < 1e-6:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z := x.cross(y).normalized()
	return Basis(x, y, z)


## Material común: color por vértice, sin texturas.
static func vertex_color_material(roughness: float = 0.95) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo = true
	mat.vertex_color_is_srgb = true
	mat.roughness = roughness
	# Rim light (ARTE.md §3): la luz turquesa de contra (RimLight) recorta las siluetas.
	mat.rim_enabled = true
	mat.rim = 0.5
	mat.rim_tint = 0.3
	return mat
