extends Node3D
## Escena principal: monta el mundo y conecta la UI con las acciones del jugador
## (por ahora: elegir un coral en CONSTRUIR y tocar una ranura para colocarlo).

const DataLoader = preload("res://scripts/core/data_loader.gd")

@onready var sand_grid: Node3D = $SandGrid
@onready var reef_view: Node3D = $ReefView
@onready var camera: Camera3D = $IsoCamera
@onready var hud: Control = $UI/HUD

var placing_coral: String = ""


func _ready() -> void:
	var cfg := DataLoader.config()
	sand_grid.build(cfg.get("world", {}))
	reef_view.setup(sand_grid)
	var half: Vector2 = sand_grid.world_size() / 2.0
	camera.setup(cfg.get("camera", {}), Rect2(-half, half * 2.0))
	_center_camera_on_first_reef()

	camera.tapped.connect(_on_world_tapped)
	hud.coral_selected.connect(start_placing)
	hud.placement_cancelled.connect(stop_placing)


func start_placing(coral_id: String) -> void:
	placing_coral = coral_id
	reef_view.set_highlight(true)
	var coral: Dictionary = DataLoader.corals()[coral_id]
	hud.show_placement("Toca una ranura libre para colocar: %s" % coral["name"])


func stop_placing() -> void:
	placing_coral = ""
	reef_view.set_highlight(false)
	hud.hide_placement()


func _on_world_tapped(screen_pos: Vector2) -> void:
	if placing_coral == "":
		return
	var hit: Vector2i = reef_view.pick_slot(camera, screen_pos)
	if hit.x < 0:
		return
	var price := float(DataLoader.corals()[placing_coral]["price"])
	if not GameState.get_slot(hit.x, hit.y).is_empty():
		hud.toast("Esa ranura ya está ocupada", hud.COLOR_WARN)
		return
	if not GameState.place_coral(hit.x, hit.y, placing_coral):
		hud.toast("No tienes dinero suficiente", hud.COLOR_WARN)
		return
	# Se sigue colocando mientras haya ranuras libres y dinero.
	if not GameState.has_empty_slot() or not GameState.can_afford(price):
		stop_placing()


func _center_camera_on_first_reef() -> void:
	if GameState.reefs.is_empty():
		return
	var center: Vector3 = sand_grid.cell_to_world(GameState.reefs[0]["cell"]) + Vector3(sand_grid.cell_size / 2.0, 0, sand_grid.cell_size / 2.0)
	camera.center_on(center)
