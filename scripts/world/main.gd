extends Node3D
## Escena principal: monta el mundo y conecta la UI con las acciones del jugador.
## Al tocar el mundo, según el modo: colocar coral, colocar equipo, mover equipo
## o (sin modo) abrir el popup del coral/equipo tocado.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const Graphics = preload("res://scripts/world/graphics.gd")
const Station = preload("res://scripts/world/station.gd")
const StationLife = preload("res://scripts/world/station_life.gd")
const SeaLife = preload("res://scripts/world/sea_life.gd")
const JuiceView = preload("res://scripts/world/juice_view.gd")

enum Mode { NONE, PLACE_CORAL, PLACE_EQUIPMENT, MOVE_EQUIPMENT }

@onready var sand_grid: Node3D = $SandGrid
@onready var reef_view: Node3D = $ReefView
@onready var equipment_view: Node3D = $EquipmentView
@onready var staff_view: Node3D = $StaffView
@onready var ambience: Node3D = $Ambience
@onready var fish_view: Node3D = $FishView
@onready var camera: Camera3D = $IsoCamera
@onready var hud: Control = $UI/HUD

var mode: Mode = Mode.NONE
var mode_item: String = ""   # coral o tipo de equipo que se coloca
var moving_index: int = -1   # equipo que se mueve
var _sun_shadows := true     # si la escena trae sombras del sol (la calidad baja las quita)


func _ready() -> void:
	var cfg := DataLoader.config()
	_sun_shadows = ($Sun as DirectionalLight3D).shadow_enabled
	sand_grid.build(cfg.get("world", {}))
	reef_view.setup(sand_grid)
	equipment_view.setup(sand_grid)
	staff_view.setup(sand_grid)
	ambience.setup(sand_grid.world_size())
	fish_view.setup(sand_grid)
	# Límites de la cámara: el macizo de la Estación Abisal (ARTE.md §10b)
	camera.setup(cfg.get("camera", {}), Station.bounds().grow(4.0))
	_center_camera_on_rooms()

	camera.tapped.connect(_on_world_tapped)
	# Estados de las salas (siguiente, abriendo, todo abierto) y ventanas encendidas: ARTE.md §10b
	var life: Node3D = StationLife.new()
	life.name = "StationLife"
	add_child(life)
	life.setup(sand_grid, reef_view, camera)
	# Vida alrededor: visitantes, submarino de suministros, fauna, pecio y partículas (ARTE.md §6)
	var sea: Node3D = SeaLife.new()
	sea.name = "SeaLife"
	add_child(sea)
	sea.setup(sand_grid)
	# Respuesta al tocar: caídas con rebote, burbujas, destellos, "+X" dorado, estrellitas, chispas (ARTE.md §7)
	var juice: Node3D = JuiceView.new()
	juice.name = "Juice"
	add_child(juice)
	juice.setup(sand_grid, reef_view, equipment_view)
	# Calidad gráfica (ARTE.md §9); la primera vez se elige sola según los FPS
	apply_quality()
	hud.quality_changed.connect(apply_quality)
	if not Graphics.has_choice():
		_pick_quality.call_deferred()
	hud.coral_selected.connect(start_placing_coral)
	hud.equipment_selected.connect(start_placing_equipment)
	hud.move_requested.connect(start_moving_equipment)
	hud.placement_cancelled.connect(stop_mode)


## Aplica la calidad gráfica en vivo: tilt-shift, sombras del sol, partículas y peces. El umbral
## del LOD lo leen reef_view y fish_view en cada fotograma, así que también cambia al momento.
func apply_quality() -> void:
	($PostFX/Rect.material as ShaderMaterial).set_shader_parameter("tilt_shift", 1.0 if Graphics.tilt_shift_enabled() else 0.0)
	($Sun as DirectionalLight3D).shadow_enabled = _sun_shadows and Graphics.shadows_enabled()
	Graphics.apply_particles(self)
	fish_view.set("_dirty", true)  # recuenta los peces con la parte nueva


## Primer arranque: espera 5 s (carga y primeros fotogramas, que van a tirones), mide 4 s con la
## calidad media y elige según la mediana del tiempo por fotograma (no le afectan los tirones sueltos).
func _pick_quality() -> void:
	await get_tree().create_timer(5.0).timeout
	var times: Array[float] = []
	var t0 := Time.get_ticks_usec()
	var last := t0
	while last - t0 < 4000000:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		times.append(float(now - last))
		last = now
	times.sort()
	var median := times[times.size() / 2] / 1000000.0
	Graphics.set_level(Graphics.level_for_fps(1.0 / maxf(median, 0.0001)))
	apply_quality()


func start_placing_coral(coral_id: String) -> void:
	stop_mode()
	mode = Mode.PLACE_CORAL
	mode_item = coral_id
	reef_view.set_highlight(true)
	hud.show_placement("Toca una ranura libre para colocar: %s" % DataLoader.corals()[coral_id]["name"])


func start_placing_equipment(type_id: String) -> void:
	stop_mode()
	mode = Mode.PLACE_EQUIPMENT
	mode_item = type_id
	sand_grid.set_lines_visible(true)
	reef_view.set_annex_highlight(true)
	hud.show_placement("Toca una plataforma libre para colocar: %s" % DataLoader.equipment_types()[type_id]["name"])


func start_moving_equipment(index: int) -> void:
	stop_mode()
	mode = Mode.MOVE_EQUIPMENT
	moving_index = index
	sand_grid.set_lines_visible(true)
	reef_view.set_annex_highlight(true)
	equipment_view.set_selected(index)
	hud.show_placement("Toca una plataforma libre para mover: %s (gratis)" % GameState.equipment_data(index)["name"])


func stop_mode() -> void:
	mode = Mode.NONE
	mode_item = ""
	moving_index = -1
	reef_view.set_highlight(false)
	sand_grid.set_lines_visible(false)
	reef_view.set_annex_highlight(false)
	equipment_view.set_selected(-1)
	hud.hide_placement()


func _on_world_tapped(screen_pos: Vector2) -> void:
	match mode:
		Mode.PLACE_CORAL:
			_tap_place_coral(screen_pos)
		Mode.PLACE_EQUIPMENT:
			_tap_place_equipment(screen_pos)
		Mode.MOVE_EQUIPMENT:
			_tap_move_equipment(screen_pos)
		_:
			_tap_inspect(screen_pos)


func _tap_place_coral(screen_pos: Vector2) -> void:
	var hit: Vector2i = reef_view.pick_slot(camera, screen_pos)
	if hit.x < 0:
		return
	if not GameState.get_slot(hit.x, hit.y).is_empty():
		hud.toast("Esa ranura ya está ocupada", hud.COLOR_WARN)
		return
	if not GameState.place_coral(hit.x, hit.y, mode_item):
		hud.toast("No tienes dinero suficiente", hud.COLOR_WARN)
		return
	# Se sigue colocando mientras haya ranuras libres y dinero.
	var price := float(DataLoader.corals()[mode_item]["price"])
	if not GameState.has_empty_slot() or not GameState.can_afford(price):
		stop_mode()


func _tap_place_equipment(screen_pos: Vector2) -> void:
	var cell := _ground_cell(screen_pos)
	var reason := GameState.equipment_cell_reason(mode_item, cell)
	if reason != "":
		hud.toast(reason, hud.COLOR_WARN)
		return
	if not GameState.place_equipment(mode_item, cell):
		hud.toast("No tienes dinero suficiente", hud.COLOR_WARN)
		return
	stop_mode()


func _tap_move_equipment(screen_pos: Vector2) -> void:
	var cell := _ground_cell(screen_pos)
	if GameState.move_equipment(moving_index, cell):
		stop_mode()
	else:
		var reason := GameState.equipment_cell_reason(str(GameState.equipment[moving_index]["type"]), cell, moving_index)
		hud.toast(reason if reason != "" else "No se puede mover ahí", hud.COLOR_WARN)


func _tap_inspect(screen_pos: Vector2) -> void:
	var worker: int = staff_view.pick(camera, screen_pos)
	if worker >= 0:
		hud.show_employee_info(worker)
		return
	var eq: int = equipment_view.pick(camera, screen_pos)
	if eq >= 0:
		hud.show_equipment_info(eq)
		return
	var hit: Vector2i = reef_view.pick_slot(camera, screen_pos)
	if hit.x >= 0 and not GameState.get_slot(hit.x, hit.y).is_empty():
		hud.show_coral_info(hit.x, hit.y)
		return
	hud.hide_info()


## Casilla de arena bajo un punto de la pantalla (puede estar fuera de la cuadrícula).
func _ground_cell(screen_pos: Vector2) -> Vector2i:
	var p: Vector2 = sand_grid.ray_to_cell_pos(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))
	if p.x > -INF:
		return Vector2i(roundi(p.x), roundi(p.y))
	# Fuera de las salas (p. ej. la Cámara de descompresión): suelo lógico de siempre
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(camera.project_ray_origin(screen_pos), camera.project_ray_normal(screen_pos))
	if hit == null:
		return Vector2i(-1, -1)
	return sand_grid.world_to_cell(hit)


## Cámara inicial: encuadra las salas abiertas desde la cima y deja ver el edificio de debajo
## (con solo la sala 1: la cima con la torre y las terrazas que bajan).
func _center_camera_on_rooms() -> void:
	if GameState.reefs.is_empty():
		return
	var sum := Vector3.ZERO
	var lo := Vector2(INF, INF)
	var hi := Vector2(-INF, -INF)
	for reef: Dictionary in GameState.reefs:
		var c: Vector3 = sand_grid.reef_center(reef["cell"])
		sum += c
		lo = Vector2(minf(lo.x, c.x), minf(lo.y, c.z))
		hi = Vector2(maxf(hi.x, c.x), maxf(hi.y, c.z))
	# Encuadre desde la cima y algo por debajo de las salas abiertas: se ve el edificio de debajo
	var center := sum / GameState.reefs.size() + Station.V_AXIS * 6.0 + Vector3(0, -2.0, 0)
	camera.center_on(center)
	var span := (hi - lo).length() + 16.0
	var fit := span * camera.get_viewport().get_visible_rect().size.y / maxf(1.0, camera.get_viewport().get_visible_rect().size.x) * 0.75
	camera.size = clampf(maxf(30.0, fit), camera.zoom_min, camera.zoom_max)
