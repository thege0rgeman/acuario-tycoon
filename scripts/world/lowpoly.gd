extends RefCounted
## Utilidades para construir mallas low-poly por código (flat shading y color por vértice).
## Todas las piezas de un objeto se juntan en una sola malla con colores por vértice, para que
## cada objeto sea una sola llamada de dibujo (importante en móviles de gama media).

var st := SurfaceTool.new()


func _init() -> void:
	st.begin(Mesh.PRIMITIVE_TRIANGLES)


## Triángulo con normal plana (aspecto facetado). Godot dibuja la cara delantera con los
## vértices en sentido horario vistos desde delante; la normal sale hacia ese lado.
func tri(a: Vector3, b: Vector3, c: Vector3, color: Color) -> void:
	var n := (c - a).cross(b - a)
	if n.length_squared() < 1e-12:
		return
	n = n.normalized()
	for v in [a, b, c]:
		st.set_color(color)
		st.set_normal(n)
		st.add_vertex(v)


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


## Esfera low-poly.
func sphere(center: Vector3, radius: Vector3, color: Color, segments: int = 8, rings: int = 4, jitter: float = 0.0, seed: int = 0) -> void:
	var m := SphereMesh.new()
	m.radius = 1.0
	m.height = 2.0
	m.radial_segments = segments
	m.rings = rings
	add_mesh(m, Transform3D(Basis.from_scale(radius), center), color, jitter, seed)


## Cilindro (o cono si top_radius = 0) entre dos puntos.
func cylinder(from: Vector3, to: Vector3, bottom_radius: float, top_radius: float, color: Color, segments: int = 6) -> void:
	var m := CylinderMesh.new()
	m.bottom_radius = bottom_radius
	m.top_radius = top_radius
	m.height = from.distance_to(to)
	m.radial_segments = segments
	m.rings = 1
	m.cap_top = top_radius > 0.0
	add_mesh(m, Transform3D(_basis_towards(to - from), (from + to) / 2.0), color)


func box(center: Vector3, size: Vector3, color: Color, rot: Basis = Basis.IDENTITY) -> void:
	var m := BoxMesh.new()
	m.size = size
	add_mesh(m, Transform3D(rot, center), color)


func commit() -> ArrayMesh:
	return st.commit()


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
