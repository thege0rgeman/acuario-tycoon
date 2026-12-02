extends RefCounted
## Calidad gráfica (ARTE.md §9): "bajo", "medio" (por defecto) o "alto".
## Por ahora solo decide el tilt-shift (desactivado en "bajo"); el panel de ajustes llegará en la
## Fase 6. Se guarda en user://graficos.cfg y se puede forzar al lanzar: -- --calidad=bajo

const PATH := "user://graficos.cfg"
const LEVELS := ["bajo", "medio", "alto"]


static func level() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--calidad="):
			var forced := arg.substr(10)
			if forced in LEVELS:
				return forced
	var cfg := ConfigFile.new()
	if cfg.load(PATH) == OK:
		var saved := str(cfg.get_value("graficos", "calidad", "medio"))
		if saved in LEVELS:
			return saved
	return "medio"


static func set_level(value: String) -> void:
	if not value in LEVELS:
		return
	var cfg := ConfigFile.new()
	cfg.load(PATH)
	cfg.set_value("graficos", "calidad", value)
	cfg.save(PATH)


static func tilt_shift_enabled() -> bool:
	return level() != "bajo"
