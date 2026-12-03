extends Node3D
## Suelo de arena low-poly (flat shading) con líneas de cuadrícula encima.
## Centrado en el origen; cada celda mide `cell_size` metros.

const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Station = preload("res://scripts/world/station.gd")
const PROP_SHADER = preload("res://assets/shaders/prop_anim.gdshader")

var grid_width: int = 20
var grid_depth: int = 20
var cell_size: float = 2.0

var _sand: MeshInstance3D
var _lines: MeshInstance3D
var _dormant: MeshInstance3D  # huecos de las salas aún cerradas (ARTE.md §10b)
var windows_material: ShaderMaterial  # ventanas: station_life.gd las enciende por grupos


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
	_lines = _build_lines(0.24, line_color)
	_lines.visible = false
	add_child(_sand)
	add_child(_lines)
	Station.configure(cell_size, -world_size() / 2.0)
	_build_station()
	Events.room_opened.connect(func(_n: int) -> void: _build_dormant())
	Events.game_loaded.connect(_build_dormant)


## El macizo de la Estación Abisal (una malla de roca y otra de luces) y su ascensor animado.
func _build_station() -> void:
	var rock := LowPoly.new()
	var glow := LowPoly.new()
	var win := LowPoly.new()
	Station.build_massif(rock, glow, win)
	var mi := MeshInstance3D.new()
	mi.name = "Macizo"
	mi.mesh = rock.commit(false)
	mi.material_override = LowPoly.vertex_color_material()
	add_child(mi)
	var gmat := ShaderMaterial.new()
	gmat.shader = PROP_SHADER
	gmat.set_shader_parameter("emission", 2.0)
	var gi := MeshInstance3D.new()
	gi.mesh = glow.commit(false)
	gi.material_override = gmat
	gi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gi)
	# Ventanas de las paredes y los pasillos: apagadas (se encenderán con las salas)
	var wi := MeshInstance3D.new()
	wi.name = "Ventanas"
	wi.mesh = win.commit(false)
	windows_material = ShaderMaterial.new()
	windows_material.shader = preload("res://assets/shaders/windows.gdshader")
	wi.material_override = windows_material
	wi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(wi)
	var lift := MeshInstance3D.new()
	lift.name = "Ascensor"
	lift.mesh = Station.elevator_mesh()
	var lmat := ShaderMaterial.new()
	lmat.shader = PROP_SHADER
	lmat.set_shader_parameter("bob_amp", 6.5)
	lmat.set_shader_parameter("bob_speed", 0.35)
	lmat.set_shader_parameter("emission", 0.4)
	lift.material_override = lmat
	lift.position = Station.tower_base() + Vector3(0, 7.0, 0)
	lift.extra_cull_margin = 8.0
	lift.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(lift)
	_build_dormant()


## Salas dormidas: visibles pero apagadas y desaturadas (se rehace al abrir una sala).
func _build_dormant() -> void:
	if _dormant != null:
		_dormant.queue_free()
	var lp := LowPoly.new()
	var pilot := LowPoly.new()
	for n in range(GameState.rooms_open + 1, Station.room_count() + 1):
		Station.dormant_room(lp, pilot, n, n == GameState.rooms_open + 1)
	_dormant = MeshInstance3D.new()
	_dormant.name = "SalasDormidas"
	_dormant.mesh = lp.commit(false)
	var mat := LowPoly.vertex_color_material(1.0)
	mat.rim_enabled = false  # sin el contraluz turquesa: apagadas
	_dormant.material_override = mat
	_dormant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_dormant)
	if pilot.mark() > 0:
		var pi := MeshInstance3D.new()
		pi.name = "LucesPiloto"
		pi.mesh = pilot.commit(false)
		var pmat := ShaderMaterial.new()
		pmat.shader = PROP_SHADER
		pmat.set_shader_parameter("emission", 1.2)
		pi.material_override = pmat
		pi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_dormant.add_child(pi)


## Tamaño total en metros (X, Z).
func world_size() -> Vector2:
	return Vector2(grid_width * cell_size, grid_depth * cell_size)


## Centro en el mundo de la celda (x, z): su sitio en la Estación Abisal (station.gd).
func cell_to_world(cell: Vector2i) -> Vector3:
	return Station.cell_pos_to_world(Vector2(cell))


## Punto del mundo para una posición en casillas con decimales (0,0 = centro de la casilla 0,0).
func cell_pos_to_world(pos: Vector2) -> Vector3:
	return Station.cell_pos_to_world(pos)


## Centro del arrecife (y de la cúpula) de una sala, a partir de su casilla de arrecife.
func reef_center(reef_cell: Vector2i) -> Vector3:
	return Station.cell_pos_to_world(Vector2(reef_cell) + Vector2(0.5, 0.5))


## Casilla (con decimales) que hay bajo un rayo de la cámara, sobre el suelo de las salas
## (o `lift` metros más arriba). (-INF, -INF) si no toca ninguna sala.
func ray_to_cell_pos(from: Vector3, dir: Vector3, lift: float = 0.0, only_room: int = 0) -> Vector2:
	return Station.ray_to_cell_pos(from, dir, lift, only_room)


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


## Arena con ondulaciones suaves (flat shading) y un borde que se funde con la niebla.
## Las cáusticas animadas las pinta el shader assets/shaders/sand.gdshader.
func _build_sand(jitter: float, color: Color) -> MeshInstance3D:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234  # siempre el mismo relieve
	var size := world_size()
	var border := 16.0              # metros de arena fuera de la cuadrícula
	var step := cell_size * 1.25    # resolución del relieve (2,5 m: casi todo queda bajo el macizo)
	var nx := int(ceil((size.x + border * 2.0) / step))
	var nz := int(ceil((size.y + border * 2.0) / step))
	var x0 := -size.x / 2.0 - border
	var z0 := -size.y / 2.0 - border
	var pts: Array = []
	for iz in nz + 1:
		var row: Array = []
		for ix in nx + 1:
			var x := x0 + ix * step
			var z := z0 + iz * step
			# Ondulaciones (dunas pequeñas en diagonal) + ruido
			var h := 0.11 * sin(x * 0.85 + 0.6 * sin(z * 0.28)) + 0.05 * sin(z * 0.45 + x * 0.2)
			h += rng.randf_range(-jitter, jitter)
			# Fuera de la cuadrícula el suelo baja un poco y se oscurece
			var out := maxf(absf(x) - size.x / 2.0, absf(z) - size.y / 2.0)
			if out > 0.0:
				h -= out * 0.06
			row.append(Vector3(x, h, z))
		pts.append(row)
	var lp := LowPoly.new()
	for iz in nz:
		for ix in nx:
			var a: Vector3 = pts[iz][ix]
			var b: Vector3 = pts[iz][ix + 1]
			var c: Vector3 = pts[iz + 1][ix + 1]
			var d: Vector3 = pts[iz + 1][ix]
			var center := (a + c) / 2.0
			var out := maxf(absf(center.x) - size.x / 2.0, absf(center.z) - size.y / 2.0)
			# Solo la variación de la faceta: el color lo pone la paleta en sand.gdshader (ARTE.md §2).
			var shade := 1.0 + rng.randf_range(-0.04, 0.04)
			if out > 0.0:
				shade *= 1.0 - clampf(out / border, 0.0, 1.0) * 0.25
			var col := Color(shade, shade, shade, 1.0)
			lp.tri_facing(a, b, c, col)
			lp.tri_facing(a, c, d, col)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://assets/shaders/sand.gdshader")
	mat.set_shader_parameter("play_half", maxf(size.x, size.y) / 2.0)
	var mi := MeshInstance3D.new()
	mi.name = "Sand"
	mi.mesh = lp.commit(false)
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## La cuadrícula solo se ve al colocar o mover equipos.
func set_lines_visible(v: bool) -> void:
	v = false  # La Estación Abisal no usa la cuadrícula de arena: las bahías se resaltan solas
	if _lines != null:
		_lines.visible = v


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
