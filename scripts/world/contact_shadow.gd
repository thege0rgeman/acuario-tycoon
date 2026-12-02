extends RefCounted
## Sombras de contacto (ARTE.md §3): un disco oscuro y difuminado bajo cada objeto, para que
## nada parezca flotar. Es una malla plana barata (abanico con alfa por vértice), no un Decal:
## va un poco por encima de la arena para no quedar enterrada en las dunas.

const SEGMENTS := 14
const HEIGHT := 0.2   # por encima de las ondulaciones de la arena

static var _mesh: ArrayMesh
static var _material: StandardMaterial3D


## Disco de radio 1 en el plano XZ (escalar con la transformación de cada instancia).
static func mesh() -> ArrayMesh:
	if _mesh == null:
		var verts := PackedVector3Array()
		var colors := PackedColorArray()
		append(verts, colors, Vector3.ZERO, 1.0, 1.0)
		_mesh = _build(verts, colors)
	return _mesh


static func material() -> StandardMaterial3D:
	if _material == null:
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.vertex_color_use_as_albedo = true
		m.albedo_color = Color(0.0, 0.03, 0.05, 1.0)  # azul casi negro: la sombra bajo el agua
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		m.render_priority = -1
		_material = m
	return _material


## Añade un disco (centro opaco `alpha`, borde transparente) a unos arrays.
static func append(verts: PackedVector3Array, colors: PackedColorArray, center: Vector3, radius: float, alpha: float = 0.5) -> void:
	var inner := 0.45  # anillo intermedio: núcleo más denso y borde suave
	for i in SEGMENTS:
		var a1 := TAU * i / SEGMENTS
		var a2 := TAU * (i + 1) / SEGMENTS
		var d1 := Vector3(cos(a1), 0, sin(a1))
		var d2 := Vector3(cos(a2), 0, sin(a2))
		var core := Color(1, 1, 1, alpha)
		var mid := Color(1, 1, 1, alpha * 0.7)
		var edge := Color(1, 1, 1, 0.0)
		# núcleo
		verts.append_array([center, center + d1 * radius * inner, center + d2 * radius * inner])
		colors.append_array([core, mid, mid])
		# anillo exterior
		verts.append_array([center + d1 * radius * inner, center + d1 * radius, center + d2 * radius])
		colors.append_array([mid, edge, edge])
		verts.append_array([center + d1 * radius * inner, center + d2 * radius, center + d2 * radius * inner])
		colors.append_array([mid, edge, mid])


## Malla estática con muchos discos (los de append()).
static func build(verts: PackedVector3Array, colors: PackedColorArray) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = "ContactShadows"
	mi.mesh = _build(verts, colors)
	mi.material_override = material()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## MultiMesh de discos para objetos que cambian (corales, equipos).
static func multimesh() -> MultiMeshInstance3D:
	var mmi := MultiMeshInstance3D.new()
	mmi.name = "ContactShadows"
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh()
	mmi.multimesh = mm
	mmi.material_override = material()
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mmi


## Transformación de un disco de radio `radius` en `pos` (a la altura y indicada).
static func at(pos: Vector3, radius: float) -> Transform3D:
	return Transform3D(Basis.from_scale(Vector3(radius, 1.0, radius)), pos)


static func _build(verts: PackedVector3Array, colors: PackedColorArray) -> ArrayMesh:
	var m := ArrayMesh.new()
	if verts.is_empty():
		return m
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	normals.fill(Vector3.UP)
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
