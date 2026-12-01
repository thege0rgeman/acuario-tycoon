extends Node
## Guardado local en JSON con versión de formato para futuras migraciones.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const SAVE_VERSION := 6

var save_path: String = "user://save.json"
var enabled: bool = true  # los tests lo desactivan para no tocar la partida real
var autosave_seconds: float = 30.0
var _timer: float = 0.0


func _ready() -> void:
	var sim: Dictionary = DataLoader.config().get("simulation", {})
	autosave_seconds = float(sim.get("autosave_seconds", 30))
	load_game()


func _process(delta: float) -> void:
	if not enabled:
		return
	_timer += delta
	if _timer >= autosave_seconds:
		_timer = 0.0
		save_game()


func _notification(what: int) -> void:
	if not enabled:
		return
	if what == NOTIFICATION_WM_CLOSE_REQUEST or what == NOTIFICATION_APPLICATION_PAUSED:
		save_game()


func save_game() -> bool:
	var data := {
		"version": SAVE_VERSION,
		"saved_at": Time.get_unix_time_from_system(),
		"state": GameState.to_dict(),
	}
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		push_error("SaveSystem: no se pudo escribir %s" % save_path)
		return false
	file.store_string(JSON.stringify(data, "\t"))
	file.close()
	Events.game_saved.emit()
	return true


func load_game() -> bool:
	if not FileAccess.file_exists(save_path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("SaveSystem: guardado corrupto, se ignora")
		return false
	var data := migrate(parsed)
	GameState.from_dict(data.get("state", {}))
	Events.game_loaded.emit()
	return true


func delete_save() -> void:
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(save_path)


## Actualiza guardados de versiones antiguas al formato actual.
static func migrate(data: Dictionary) -> Dictionary:
	var version := int(data.get("version", 0))
	# v1 -> v2: la v1 no tenía arrecifes ni grupos; GameState.from_dict deja
	# los arrecifes iniciales si faltan, así que solo hay que subir la versión.
	# v2 -> v3: sin equipos ni salud; from_dict pone los equipos iniciales y salud 100 %.
	# v3 -> v4: sin empleados ni taller; from_dict los deja vacíos.
	# v4 -> v5: la cuadrícula pasa de 20x20 a 30x30 centrada: todo se desplaza +5 casillas.
	# v5 -> v6 (PROPUESTA §19): estrellas de coral (0 si faltan) y plataformas obligatorias:
	#   GameState.from_dict recoloca cada equipo en la plataforma libre más cercana.
	if version < 5 and data.has("state"):
		var st: Dictionary = data["state"]
		for r: Dictionary in st.get("reefs", []):
			r["cell"] = [int(r["cell"][0]) + 5, int(r["cell"][1]) + 5]
		for e: Dictionary in st.get("equipment", []):
			e["cell"] = [int(e["cell"][0]) + 5, int(e["cell"][1]) + 5]
		for w: Dictionary in st.get("staff", []):
			var pos: Array = w.get("pos", [0, 0])
			w["pos"] = [float(pos[0]) + 5.0, float(pos[1]) + 5.0]
	if version < SAVE_VERSION:
		data["version"] = SAVE_VERSION
	return data
