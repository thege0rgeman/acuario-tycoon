extends Node3D
## Dibuja a los empleados como cápsulas de color por rol. La posición lógica cambia 4 veces
## por segundo (tick); aquí se interpola para que se muevan suaves.

const DataLoader = preload("res://scripts/core/data_loader.gd")

const SMOOTH := 10.0  # rapidez con la que la cápsula alcanza su posición lógica

var grid: Node3D  # SandGrid
var _capsules: Dictionary = {}  # id de empleado -> MeshInstance3D
var _materials: Dictionary = {}


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	rebuild()
	Events.staff_changed.connect(rebuild)
	Events.game_loaded.connect(rebuild)


func rebuild() -> void:
	var alive := {}
	for e: Dictionary in GameState.staff:
		var id := int(e["id"])
		alive[id] = true
		if not _capsules.has(id):
			var mi := MeshInstance3D.new()
			var cap := CapsuleMesh.new()
			cap.radius = 0.28
			cap.height = 1.2
			cap.radial_segments = 8
			cap.rings = 2
			mi.mesh = cap
			mi.position = _target(e)
			add_child(mi)
			_capsules[id] = mi
	for id: int in _capsules.keys():
		if not alive.has(id):
			(_capsules[id] as Node).queue_free()
			_capsules.erase(id)


func _process(delta: float) -> void:
	var t := clampf(delta * SMOOTH, 0.0, 1.0)
	for e: Dictionary in GameState.staff:
		var mi: MeshInstance3D = _capsules.get(int(e["id"]))
		if mi == null:
			continue
		mi.position = mi.position.lerp(_target(e), t)
		var color := Color.from_string(str(DataLoader.staff_roles()[e["role"]]["color"]), Color.WHITE)
		var resting: bool = e["state"] == "resting"
		if resting:
			color = color.darkened(0.45)
		mi.material_override = _material(color)
		# Tumbados mientras descansan
		mi.rotation.z = lerpf(mi.rotation.z, PI / 2.0 if resting else 0.0, t)


## Empleado bajo un punto de la pantalla, o -1.
func pick(camera: Camera3D, screen_pos: Vector2) -> int:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	for id: int in _capsules:
		var mi: MeshInstance3D = _capsules[id]
		var aabb := (mi.global_transform * mi.get_aabb()).grow(0.2)
		if aabb.intersects_ray(origin, dir) != null:
			return id
	return -1


func _target(e: Dictionary) -> Vector3:
	var pos: Vector2 = e["pos"]
	return grid.cell_pos_to_world(pos) + Vector3(0, 0.6, 0)


func _material(color: Color) -> StandardMaterial3D:
	var key := color.to_html()
	if not _materials.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.8
		_materials[key] = mat
	return _materials[key]
