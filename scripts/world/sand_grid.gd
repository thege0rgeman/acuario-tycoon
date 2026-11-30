extends Node3D
## Suelo de arena low-poly (flat shading) con líneas de cuadrícula encima.
## Centrado en el origen; cada celda mide `cell_size` metros.

var grid_width: int = 20
var grid_depth: int = 20
var cell_size: float = 2.0

var _sand: MeshInstance3D
var _lines: MeshInstance3D


func build(cfg: Dictionary) -> void:
	grid_width = int(cfg.get("grid_width", 20))
	grid_depth = int(cfg.get("grid_depth", 20))
	cell_size = float(cfg.get("cell_size", 2.0))
	var jitter := float(cfg.get("sand_jitter", 0.06))
	var sand_color := Color.from_string(str(cfg.get("sand_color", "#d8c48e")), Color.TAN)
	var line_color := Color.from_string(str(cfg.get("grid_line_color", "#ffffff40")), Color(1, 1, 1, 0.25))

	for child in get_children():
		child.queue_free()
	_sand = _build_sand(jitter, sand_color)
	_lines = _build_lines(jitter + 0.03, line_color)
	add_child(_sand)
	add_child(_lines)


## Tamaño total en metros (X, Z).
func world_size() -> Vector2:
	return Vector2(grid_width * cell_size, grid_depth * cell_size)


## Centro en el mundo de la celda (x, z).
func cell_to_world(cell: Vector2i) -> Vector3:
	var origin := -world_size() / 2.0
	return Vector3(origin.x + (cell.x + 0.5) * cell_size, 0.0, origin.y + (cell.y + 0.5) * cell_size)


## Punto del mundo para una posición en casillas con decimales (0,0 = centro de la casilla 0,0).
func cell_pos_to_world(pos: Vector2) -> Vector3:
	var origin := -world_size() / 2.0
	return Vector3(origin.x + (pos.x + 0.5) * cell_size, 0.0, origin.y + (pos.y + 0.5) * cell_size)


## Inversa de cell_pos_to_world: posición en casillas con decimales de un punto del mundo.
func world_to_cell_pos(pos: Vector3) -> Vector2:
	var origin := -world_size() / 2.0
	return Vector2((pos.x - origin.x) / cell_size - 0.5, (pos.z - origin.y) / cell_size - 0.5)


## Celda que contiene un punto del mundo, o (-1, -1) si está fuera.
func world_to_cell(pos: Vector3) -> Vector2i:
	var origin := -world_size() / 2.0
	var c := Vector2i(floori((pos.x - origin.x) / cell_size), floori((pos.z - origin.y) / cell_size))
	if c.x < 0 or c.y < 0 or c.x >= grid_width or c.y >= grid_depth:
		return Vector2i(-1, -1)
	return c


func _build_sand(jitter: float, color: Color) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234  # siempre el mismo relieve
	var origin := -world_size() / 2.0
	var heights: Array = []
	for z in grid_depth + 1:
		var row: Array = []
		for x in grid_width + 1:
			row.append(rng.randf_range(-jitter, jitter))
		heights.append(row)

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in grid_depth:
		for x in grid_width:
			var p := func(ix: int, iz: int) -> Vector3:
				return Vector3(origin.x + ix * cell_size, heights[iz][ix], origin.y + iz * cell_size)
			var a: Vector3 = p.call(x, z)
			var b: Vector3 = p.call(x + 1, z)
			var c: Vector3 = p.call(x + 1, z + 1)
			var d: Vector3 = p.call(x, z + 1)
			_add_flat_tri(st, a, b, c)
			_add_flat_tri(st, a, c, d)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED

	var mi := MeshInstance3D.new()
	mi.name = "Sand"
	mi.mesh = st.commit()
	mi.material_override = mat
	return mi


## Triángulo con una sola normal (aspecto facetado low-poly).
func _add_flat_tri(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	var n := (b - a).cross(c - a).normalized()
	if n.y < 0.0:
		n = -n
	for v in [a, b, c]:
		st.set_normal(n)
		st.add_vertex(v)


func _build_lines(height: float, color: Color) -> MeshInstance3D:
	var size := world_size()
	var origin := -size / 2.0
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for x in grid_width + 1:
		var px := origin.x + x * cell_size
		im.surface_add_vertex(Vector3(px, height, origin.y))
		im.surface_add_vertex(Vector3(px, height, origin.y + size.y))
	for z in grid_depth + 1:
		var pz := origin.y + z * cell_size
		im.surface_add_vertex(Vector3(origin.x, height, pz))
		im.surface_add_vertex(Vector3(origin.x + size.x, height, pz))
	im.surface_end()

	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = color

	var mi := MeshInstance3D.new()
	mi.name = "GridLines"
	mi.mesh = im
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi
