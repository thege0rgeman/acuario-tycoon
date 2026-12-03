extends RefCounted
## Calidad gráfica (ARTE.md §9): "bajo", "medio" o "alto". Ajusta tilt-shift, sombras, partículas,
## número de peces y el umbral del nivel de detalle (LOD). "alto" es lo que mide el presupuesto
## (menos de 200.000 triángulos y 250 llamadas de dibujo con 15 salas); medio y bajo recortan.
## La primera vez se elige sola según los FPS (main.gd); luego, en Ajustes (rueda arriba a la derecha).
## Se guarda en user://graficos.cfg y se puede forzar al lanzar: -- --calidad=bajo

const PATH := "user://graficos.cfg"
const LEVELS := ["bajo", "medio", "alto"]
const LABELS := {"bajo": "Bajo", "medio": "Medio", "alto": "Alto"}
## Por nivel: [tilt-shift, sombras, partículas (parte de la cantidad), peces (parte), LOD (tamaño de cámara)]
const SETTINGS := {
	"bajo": [false, false, 0.35, 0.45, 9.0],
	"medio": [true, true, 0.7, 0.75, 13.0],
	"alto": [true, true, 1.0, 1.0, 16.0],
}

static var _cached := ""


static func level() -> String:
	if _cached != "":
		return _cached
	_cached = "medio"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--calidad="):
			var forced := arg.substr(10)
			if forced in LEVELS:
				_cached = forced
				return _cached
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		var saved := str(cfg.get_value("graficos", "calidad", "medio"))
		if saved in LEVELS:
			_cached = saved
	return _cached


## ¿Ya hay una calidad elegida (guardada o forzada al lanzar)?
static func has_choice() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--calidad="):
			return true
	var cfg := ConfigFile.new()
	return cfg.load(PATH) == OK and cfg.has_section_key("graficos", "calidad")


static func set_level(value: String) -> void:
	if not value in LEVELS:
		return
	_cached = value
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("graficos", "calidad", value)
	cfg.save(PATH)


## Calidad según los FPS medidos en el primer arranque (con la calidad media puesta).
static func level_for_fps(fps: float) -> String:
	if fps >= 50.0:
		return "alto"
	if fps >= 30.0:
		return "medio"
	return "bajo"


static func tilt_shift_enabled() -> bool:
	return bool(SETTINGS[level()][0])


static func shadows_enabled() -> bool:
	return bool(SETTINGS[level()][1])


static func particle_ratio() -> float:
	return float(SETTINGS[level()][2])


static func fish_ratio() -> float:
	return float(SETTINGS[level()][3])


## Tamaño de cámara por debajo del cual corales y peces cercanos van con todo detalle.
static func lod_size() -> float:
	return float(SETTINGS[level()][4])


## Aplica la parte de partículas a todos los sistemas que cuelgan de `root`.
static func apply_particles(root: Node) -> void:
	for p in root.find_children("*", "GPUParticles3D", true, false):
		(p as GPUParticles3D).amount_ratio = particle_ratio()
