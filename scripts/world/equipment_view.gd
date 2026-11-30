extends Node3D
## Dibuja los equipos de GameState.equipment como bloques de color por recurso.
## Con poca salud se oscurecen; el equipo que se está moviendo se resalta.

const DataLoader = preload("res://scripts/core/data_loader.gd")

const MARGIN := 0.4  # hueco alrededor del bloque dentro de su casilla (m)

var grid: Node3D  # SandGrid
var _meshes: Array[MeshInstance3D] = []
var _materials: Dictionary = {}
var _selected: int = -1


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	rebuild()
	Events.equipment_changed.connect(rebuild)
	Events.game_loaded.connect(rebuild)
	Events.maintenance_done.connect(refresh)
	Events.sim_tick.connect(func(_dt: float) -> void: refresh())


func rebuild() -> void:
	for m in _meshes:
		m.queue_free()
	_meshes.clear()
	for i in GameState.equipment.size():
		var data := GameState.equipment_data(i)
		var mi := MeshInstance3D.new()
		var box := BoxMesh.new()
		var side: float = grid.cell_size - MARGIN * 2.0
		box.size = Vector3(side, float(data.get("height", 1.0)), side)
		mi.mesh = box
		add_child(mi)
		_meshes.append(mi)
	refresh()


## Resalta el equipo que se está moviendo (-1 = ninguno).
func set_selected(index: int) -> void:
	_selected = index
	refresh()


func refresh() -> void:
	for i in _meshes.size():
		var e: Dictionary = GameState.equipment[i]
		var data := GameState.equipment_data(i)
		var mi := _meshes[i]
		var h := float(data.get("height", 1.0))
		mi.position = grid.cell_to_world(e["cell"]) + Vector3(0, h / 2.0, 0)
		var color := Color.from_string(str(data["color"]), Color.WHITE)
		var health := float(e["health"])
		if GameState.needs_care(health):
			color = color.darkened(0.55 * (1.0 - health / maxf(0.01, GameState.econ("care_alert_health"))))
		mi.material_override = _material(color, i == _selected)


## Equipo bajo un punto de la pantalla (por su caja 3D), o -1.
func pick(camera: Camera3D, screen_pos: Vector2) -> int:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var best := -1
	var best_dist := INF
	for i in _meshes.size():
		var aabb := _meshes[i].global_transform * _meshes[i].get_aabb()
		var hit: Variant = aabb.intersects_ray(origin, dir)
		if hit != null:
			var d := origin.distance_to(hit)
			if d < best_dist:
				best_dist = d
				best = i
	return best


func _material(color: Color, glow: bool) -> StandardMaterial3D:
	var key := color.to_html() + ("_glow" if glow else "")
	if _materials.has(key):
		return _materials[key]
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 1.0
	if glow:
		mat.emission_enabled = true
		mat.emission = Color("#3fe0c5")
		mat.emission_energy_multiplier = 0.8
	_materials[key] = mat
	return mat
