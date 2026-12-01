extends Node3D
## Dibuja los arrecifes de GameState: base de roca, corales con forma propia por tier
## (coral_models.gd), crecimiento al construir, blanqueamiento según la salud y una cúpula de
## cristal por sala. La siguiente sala se ve como silueta fantasma.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const CoralModels = preload("res://scripts/world/coral_models.gd")
const CORAL_SHADER = preload("res://assets/shaders/coral.gdshader")
const GLASS_SHADER = preload("res://assets/shaders/glass.gdshader")
const Diorama = preload("res://scripts/world/diorama.gd")

const FOOTPRINT := 0.85        # parte del ancho de la ranura que ocupa el coral
const GROW_SPEED := 6.0        # rapidez con la que el coral alcanza su tamaño
const DOME_RADIUS := Diorama.DOME_RADIUS

var grid: Node3D  # SandGrid
var _slot_markers: Array = []  # [reef][slot] -> MeshInstance3D
var _coral_meshes: Array = []  # [reef][slot] -> MeshInstance3D
var _targets: Dictionary = {}  # MeshInstance3D -> escala objetivo
var _coral_material: ShaderMaterial
var _marker_material: StandardMaterial3D
var _marker_glow: StandardMaterial3D
var _highlight := false
var _annex_glow: MeshInstance3D  # plataformas de equipos resaltadas al colocar equipos
var _rng := RandomNumberGenerator.new()


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	_coral_material = ShaderMaterial.new()
	_coral_material.shader = CORAL_SHADER
	_marker_material = StandardMaterial3D.new()
	_marker_material.albedo_color = Color(0.2, 0.18, 0.17)
	_marker_material.roughness = 1.0
	_marker_glow = StandardMaterial3D.new()
	_marker_glow.albedo_color = Color("#3fe0c5")
	_marker_glow.emission_enabled = true
	_marker_glow.emission = Color("#3fe0c5")
	_marker_glow.emission_energy_multiplier = 1.2
	rebuild()
	Events.coral_placed.connect(func(_r: int, _s: int) -> void: refresh())
	Events.coral_built.connect(_on_coral_built)
	Events.maintenance_done.connect(refresh)
	Events.sim_tick.connect(func(_dt: float) -> void: refresh())
	Events.game_loaded.connect(rebuild)
	Events.room_opened.connect(func(_n: int) -> void: rebuild())
	Events.reef_changed.connect(func(_r: int) -> void: rebuild())


func rebuild() -> void:
	for child in get_children():
		child.queue_free()
	_slot_markers.clear()
	_coral_meshes.clear()
	_targets.clear()
	for r in GameState.reefs.size():
		_build_reef(r)
	_build_static()
	var next := GameState.next_room()
	if next > 0:
		_build_ghost(next)
	refresh()
	for mi: MeshInstance3D in _targets:
		mi.scale = _targets[mi]  # sin animación al reconstruir


## Centro (en el suelo) del arrecife de una sala.
func _room_center(cell: Vector2i) -> Vector3:
	var size_cells: Array = DataLoader.reef_types()[DataLoader.room_reef_type()]["size_cells"]
	var first: Vector3 = grid.cell_to_world(cell)
	var last: Vector3 = grid.cell_to_world(cell + Vector2i(int(size_cells[0]), int(size_cells[1])) - Vector2i.ONE)
	return (first + last) / 2.0


## Silueta de la siguiente sala: cúpula fantasma turquesa y la huella de la roca.
func _build_ghost(room_number: int) -> void:
	var room := GameState.room_data(room_number)
	var center := _room_center(Vector2i(int(room["reef_cell"][0]), int(room["reef_cell"][1])))
	add_child(_dome(center, true))
	var outline := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = DOME_RADIUS
	disc.bottom_radius = DOME_RADIUS
	disc.height = 0.04
	disc.radial_segments = 20
	outline.mesh = disc
	outline.position = center + Vector3(0, 0.2, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.88, 0.77, 0.12)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline.material_override = mat
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outline)


## Muestra u oculta el resaltado de las ranuras libres (modo colocar).
func set_highlight(enabled: bool) -> void:
	_highlight = enabled
	refresh()


func refresh() -> void:
	for r in _coral_meshes.size():
		if r >= GameState.reefs.size():
			return
		var slots: Array = GameState.reefs[r]["slots"]
		var footprint := minf(GameState.slot_width(r) * grid.cell_size * FOOTPRINT, 1.3)
		for s in slots.size():
			var slot: Dictionary = slots[s]
			var marker: MeshInstance3D = _slot_markers[r][s]
			var mesh: MeshInstance3D = _coral_meshes[r][s]
			marker.visible = slot.is_empty()
			marker.material_override = _marker_glow if _highlight else _marker_material
			if slot.is_empty():
				mesh.visible = false
				_targets.erase(mesh)
				continue
			var coral: Dictionary = DataLoader.corals()[slot["coral"]]
			var tier := int(coral["tier"])
			var color := Color.from_string(str(coral["color"]), Color.WHITE)
			var wanted: Mesh = CoralModels.mesh_for(tier, color)
			if mesh.mesh != wanted:
				mesh.mesh = wanted
				mesh.scale = Vector3.ONE * 0.05
				var st: Array = CoralModels.style(tier)
				mesh.set_instance_shader_parameter("glow", st[0])
				mesh.set_instance_shader_parameter("pulse", st[1])
				mesh.set_instance_shader_parameter("sway", st[2])
				mesh.set_instance_shader_parameter("phase", _rng.randf() * TAU)
				# Los abanicos miran a la cámara; el resto, orientación al azar.
				mesh.rotation.y = deg_to_rad(45.0 + _rng.randf_range(-20, 20)) if tier == 4 else _rng.randf() * TAU
			var progress := GameState.build_progress(slot)
			var prop: Vector2 = CoralModels.proportions(tier)
			var w := footprint * prop.x * lerpf(0.4, 1.0, progress)
			var h := (w if prop.y <= 0.0 else float(coral.get("height", 1.0)) * prop.y) * lerpf(0.15, 1.0, progress)
			_targets[mesh] = Vector3(w, h, w)
			mesh.set_instance_shader_parameter("building", 1.0 if progress < 1.0 else 0.0)
			mesh.set_instance_shader_parameter("bleach", _bleach(float(slot["health"])))
			mesh.visible = true


## Blanqueamiento progresivo: color pleno con salud alta; casi blanco en el suelo de salud.
func _bleach(health: float) -> float:
	var floor_h := GameState.econ("health_floor")
	return clampf((0.95 - health) / maxf(0.05, 0.95 - floor_h), 0.0, 1.0) * 0.85


func _process(delta: float) -> void:
	var t := clampf(delta * GROW_SPEED, 0.0, 1.0)
	for mi: MeshInstance3D in _targets:
		if is_instance_valid(mi):
			mi.scale = mi.scale.lerp(_targets[mi], t)


## Al terminar de construirse, el coral da un pequeño "salto".
func _on_coral_built(r: int, s: int) -> void:
	refresh()
	if r < _coral_meshes.size() and s < (_coral_meshes[r] as Array).size():
		var mi: MeshInstance3D = _coral_meshes[r][s]
		if _targets.has(mi):
			mi.scale = _targets[mi] * Vector3(1.0, 1.25, 1.0)


## Altura de la cara superior de la roca.
func reef_top(reef_index: int) -> float:
	var reef_type: Dictionary = DataLoader.reef_types()[GameState.reefs[reef_index]["type"]]
	return float(reef_type.get("height", 0.4))


## Centro en el mundo de una ranura (sobre la roca).
func slot_world(reef_index: int, slot_index: int) -> Vector3:
	return grid.cell_pos_to_world(GameState.slot_position(reef_index, slot_index)) + Vector3(0, reef_top(reef_index), 0)


## Ranura bajo un punto de la pantalla: Vector2i(arrecife, ranura) o (-1, -1).
## Primero mira los corales (que son altos) y luego la superficie del arrecife.
func pick_slot(camera: Camera3D, screen_pos: Vector2) -> Vector2i:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	for r in _coral_meshes.size():
		for s in (_coral_meshes[r] as Array).size():
			var mesh: MeshInstance3D = _coral_meshes[r][s]
			if mesh.visible and mesh.mesh != null and (mesh.global_transform * mesh.get_aabb()).intersects_ray(origin, dir) != null:
				return Vector2i(r, s)
	for r in GameState.reefs.size():
		var plane := Plane(Vector3.UP, reef_top(r))
		var hit: Variant = plane.intersects_ray(origin, dir)
		if hit == null:
			continue
		var p: Vector2 = grid.world_to_cell_pos(hit)
		var half := GameState.slot_width(r) / 2.0
		for s in (GameState.reefs[r]["slots"] as Array).size():
			var c := GameState.slot_position(r, s)
			if absf(p.x - c.x) <= half and absf(p.y - c.y) <= 0.5:
				return Vector2i(r, s)
	return Vector2i(-1, -1)


func _build_reef(r: int) -> void:
	var reef: Dictionary = GameState.reefs[r]

	var markers: Array = []
	var corals: Array = []
	var w := minf(GameState.slot_width(r) * grid.cell_size, grid.cell_size) * 0.32
	for s in (reef["slots"] as Array).size():
		var pos := slot_world(r, s)
		var marker := MeshInstance3D.new()
		var socket := CylinderMesh.new()
		socket.top_radius = w
		socket.bottom_radius = w
		socket.height = 0.04
		socket.radial_segments = 8
		socket.rings = 1
		marker.mesh = socket
		marker.position = pos + Vector3(0, 0.02, 0)
		marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(marker)
		markers.append(marker)

		var coral := MeshInstance3D.new()
		coral.material_override = _coral_material
		coral.position = pos
		coral.visible = false
		add_child(coral)
		corals.append(coral)
	_slot_markers.append(markers)
	_coral_meshes.append(corals)


## Piezas fijas de todas las salas abiertas, juntas en pocas mallas (diorama.gd):
## rocas, algas y anémonas, cúpulas, túneles entre salas y anexos de equipos.
func _build_static() -> void:
	var rocks := LowPoly.new()
	var decor := LowPoly.new()
	var glass := LowPoly.new()
	var frame := LowPoly.new()
	var annex := LowPoly.new()
	var glow := LowPoly.new()
	var centers: Array[Vector3] = []
	for r in GameState.reefs.size():
		var cell: Vector2i = GameState.reefs[r]["cell"]
		var center := _room_center(cell)
		centers.append(center)
		var top := reef_top(r)
		Diorama.rock(rocks, center, top, r)
		Diorama.decor(decor, center, top, r)
		Diorama.dome_glass(glass, center)
		Diorama.dome_frame(frame, center)
		var cells: Array = []
		for c in Diorama.annex_cells(cell):
			cells.append(grid.cell_to_world(c))
			glow.box(grid.cell_to_world(c) + Vector3(0, 0.19, 0), Vector3(grid.cell_size * 0.78, 0.02, grid.cell_size * 0.78), Color.WHITE)
		Diorama.annex(annex, cells, center, grid.cell_size)
	# Túnel de cada sala a la sala anterior más cercana
	for n in range(1, centers.size()):
		var best := -1
		for m in n:
			if best < 0 or centers[m].distance_to(centers[n]) < centers[best].distance_to(centers[n]):
				best = m
		if best >= 0 and centers[best].distance_to(centers[n]) <= grid.cell_size * 4.5:
			Diorama.tunnel(glass, frame, centers[best], centers[n])
	_add_static(rocks.commit(), LowPoly.vertex_color_material(), true)
	var decor_mi := _add_static(decor.commit(), _coral_material, false)
	decor_mi.set_instance_shader_parameter("sway", 1.4)
	var glass_mat := ShaderMaterial.new()
	glass_mat.shader = GLASS_SHADER
	_add_static(glass.commit(), glass_mat, false)
	_add_static(frame.commit(), LowPoly.vertex_color_material(0.4), false)
	_add_static(annex.commit(), LowPoly.vertex_color_material(), false)
	_annex_glow = _add_static(glow.commit(), _marker_glow, false)
	_annex_glow.visible = false


func _add_static(mesh: ArrayMesh, mat: Material, shadows: bool) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi)
	return mi


## Resalta las plataformas de los anexos (al colocar o mover equipos).
func set_annex_highlight(enabled: bool) -> void:
	if _annex_glow != null:
		_annex_glow.visible = enabled


## Cúpula fantasma de la siguiente sala.
func _dome(center: Vector3, ghost: bool) -> Node3D:
	var lp := LowPoly.new()
	Diorama.dome_glass(lp, center)
	var glass := MeshInstance3D.new()
	glass.mesh = lp.commit()
	var mat := ShaderMaterial.new()
	mat.shader = GLASS_SHADER
	if ghost:
		mat.set_shader_parameter("ghost", 1.0)
		mat.set_shader_parameter("tint", Color("#3fe0c5"))
		mat.set_shader_parameter("base_alpha", 0.03)
		mat.set_shader_parameter("rim_alpha", 0.45)
	glass.material_override = mat
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return glass
