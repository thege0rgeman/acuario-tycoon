extends RefCounted
## Utilidad para leer los JSON de balance de `data/`.
## Uso: const DataLoader = preload("res://scripts/core/data_loader.gd")

static var _cache: Dictionary = {}


static func load_json(path: String) -> Dictionary:
	if _cache.has(path):
		return _cache[path]
	if not FileAccess.file_exists(path):
		push_error("DataLoader: no existe %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_error("DataLoader: JSON inválido en %s" % path)
		return {}
	_cache[path] = parsed
	return parsed


static func config() -> Dictionary:
	return load_json("res://data/config.json")
