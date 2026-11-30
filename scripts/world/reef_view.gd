extends Node3D
## Dibuja los arrecifes de GameState: plataforma gris, marcas de ranura y corales
## como bloques de color (prototipo gris). Los corales en construcción crecen.

const DataLoader = preload("res://scripts/core/data_loader.gd")

const SLOT_MARGIN := 0.35       # hueco entre bloques de coral (m)
const BUILDING_TINT := 0.45     # oscurece los corales que aún se construyen
const BLEACH_MAX := 0.85        # cuánto se acerca al blanco un coral con salud 0

var grid: Node3D  # SandGrid
var _slot_markers: Array = []  # [reef][slot] -> MeshInstance3D
var _coral_meshes: Array = []  # [reef][slot] -> MeshInstance3D
var _materials: Dictionary = {}
var _highlight := false


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	rebuild()
	Events.coral_placed.connect(func(_r: int, _s: int) -> void: refresh())
	Events.coral_built.connect(func(_r: int, _s: int) -> void: refresh())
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
	for r in GameState.reefs.size():
		_build_reef(r)
	for n in range(GameState.rooms_open + 1, GameState.room_count() + 1):
		_build_ghost(n)
	refresh()


## Placa translúcida donde aparecerá el arrecife de una sala que aún no está abierta.
func _build_ghost(room_number: int) -> void:
	var room := GameState.room_data(room_number)
	var size_cells: Array = DataLoader.reef_types()[DataLoader.room_reef_type()]["size_cells"]
	var cell := Vector2i(int(room["reef_cell"][0]), int(room["reef_cell"][1]))
	var first: Vector3 = grid.cell_to_world(cell)
	var last: Vector3 = grid.cell_to_world(cell + Vector2i(int(size_cells[0]), int(size_cells[1])) - Vector2i.ONE)
	var plate := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(int(size_cells[0]) * grid.cell_size - 0.4, 0.06, int(size_cells[1]) * grid.cell_size - 0.4)
	plate.mesh = box
	plate.position = (first + last) / 2.0 + Vector3(0, 0.05, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.88, 0.77, 0.18) if room_number == GameState.next_room() else Color(0.1, 0.25, 0.35, 0.18)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	plate.material_override = mat
	plate.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(plate)


## Muestra u oculta el resaltado de las ranuras libres (modo colocar).
func set_highlight(enabled: bool) -> void:
	_highlight = enabled
	refresh()


func refresh() -> void:
	for r in _coral_meshes.size():
		var slots: Array = GameState.reefs[r]["slots"]
		for s in slots.size():
			var slot: Dictionary = slots[s]
			var marker: MeshInstance3D = _slot_markers[r][s]
			var mesh: MeshInstance3D = _coral_meshes[r][s]
			marker.material_override = _material("#3fe0c5" if (_highlight and slot.is_empty()) else "#5d636b", _highlight and slot.is_empty())
			if slot.is_empty():
				mesh.visible = false
				continue
			var coral: Dictionary = DataLoader.corals()[slot["coral"]]
			var progress := GameState.build_progress(slot)
			var h := float(coral.get("height", 1.0)) * lerpf(0.15, 1.0, progress)
			(mesh.mesh as BoxMesh).size.y = h
			mesh.position.y = reef_top(r) + h / 2.0
			var color := Color.from_string(str(coral["color"]), Color.WHITE)
			if progress < 1.0:
				color = color.darkened(BUILDING_TINT)
			elif GameState.needs_care(float(slot["health"])):
				# Blanqueamiento: con poca salud el coral pierde color.
				var care := maxf(0.01, GameState.econ("care_alert_health"))
				var t := clampf(1.0 - float(slot["health"]) / care, 0.0, 1.0)
				color = color.lerp(Color(0.95, 0.95, 0.92), t * BLEACH_MAX)
			mesh.material_override = _material(color.to_html(), false)
			mesh.visible = true


## Altura de la cara superior de la plataforma.
func reef_top(reef_index: int) -> float:
	var reef_type: Dictionary = DataLoader.reef_types()[GameState.reefs[reef_index]["type"]]
	return float(reef_type.get("height", 0.4))


## Centro en el mundo de una ranura (sobre la plataforma).
func slot_world(reef_index: int, slot_index: int) -> Vector3:
	return grid.cell_pos_to_world(GameState.slot_position(reef_index, slot_index)) + Vector3(0, reef_top(reef_index), 0)


## Ranura bajo un punto de la pantalla: Vector2i(arrecife, ranura) o (-1, -1).
## Primero mira los bloques de coral (que son altos) y luego la superficie del arrecife.
func pick_slot(camera: Camera3D, screen_pos: Vector2) -> Vector2i:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	for r in _coral_meshes.size():
		for s in (_coral_meshes[r] as Array).size():
			var mesh: MeshInstance3D = _coral_meshes[r][s]
			if mesh.visible and (mesh.global_transform * mesh.get_aabb()).intersects_ray(origin, dir) != null:
				return Vector2i(r, s)
	for r in GameState.reefs.size():
		var plane := Plane(Vector3.UP, reef_top(r))
		var hit: Variant = plane.intersects_ray(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))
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
	var reef_type: Dictionary = DataLoader.reef_types()[reef["type"]]
	var size_cells := Vector2i(int(reef_type["size_cells"][0]), int(reef_type["size_cells"][1]))
	var cell_size: float = grid.cell_size
	var top := reef_top(r)

	# Plataforma
	var first: Vector3 = grid.cell_to_world(reef["cell"])
	var last: Vector3 = grid.cell_to_world(reef["cell"] + size_cells - Vector2i.ONE)
	var platform := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(size_cells.x * cell_size - 0.2, top, size_cells.y * cell_size - 0.2)
	platform.mesh = box
	platform.position = (first + last) / 2.0 + Vector3(0, top / 2.0, 0)
	platform.material_override = _material(str(reef_type.get("color", "#8a9099")), false)
	add_child(platform)

	# Ranuras y corales
	var markers: Array = []
	var corals: Array = []
	var w := GameState.slot_width(r) * cell_size
	for s in (reef["slots"] as Array).size():
		var center := slot_world(r, s)
		var marker := MeshInstance3D.new()
		var plate := BoxMesh.new()
		plate.size = Vector3(w - SLOT_MARGIN * w / cell_size, 0.05, cell_size - SLOT_MARGIN)
		marker.mesh = plate
		marker.position = Vector3(center.x, top + 0.025, center.z)
		add_child(marker)
		markers.append(marker)

		var coral := MeshInstance3D.new()
		var cbox := BoxMesh.new()
		cbox.size = Vector3(w - SLOT_MARGIN * 2.0 * w / cell_size, 1.0, cell_size - SLOT_MARGIN * 2.0)
		coral.mesh = cbox
		coral.position = Vector3(center.x, top, center.z)
		coral.visible = false
		add_child(coral)
		corals.append(coral)
	_slot_markers.append(markers)
	_coral_meshes.append(corals)


func _material(html: String, glow: bool) -> StandardMaterial3D:
	var key := html + ("_glow" if glow else "")
	if _materials.has(key):
		return _materials[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color.from_string(html, Color.MAGENTA)
	mat.roughness = 1.0
	if glow:
		mat.emission_enabled = true
		mat.emission = mat.albedo_color
		mat.emission_energy_multiplier = 0.6
	_materials[key] = mat
	return mat
