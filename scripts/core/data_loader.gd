extends RefCounted
## Utilidad para leer los JSON de balance de `data/`.
## Uso: const DataLoader = preload("res://scripts/core/data_loader.gd")

const CONFIG := "res://data/config.json"
const CORALS := "res://data/corals.json"
const REEFS := "res://data/reefs.json"
const VISITORS := "res://data/visitors.json"
const ECONOMY := "res://data/economy.json"
const EQUIPMENT := "res://data/equipment.json"
const STAFF := "res://data/staff.json"
const WORKSHOP := "res://data/workshop.json"
const ROOMS := "res://data/rooms.json"
const RESEARCH := "res://data/research.json"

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


## Convierte una lista de objetos con "id" en un diccionario id -> objeto (mantiene el orden).
static func list_by_id(path: String, key: String) -> Dictionary:
	var cache_key := path + "#" + key
	if _cache.has(cache_key):
		return _cache[cache_key]
	var out: Dictionary = {}
	for item: Dictionary in load_json(path).get(key, []):
		out[str(item["id"])] = item
	_cache[cache_key] = out
	return out


static func config() -> Dictionary:
	return load_json(CONFIG)


static func corals() -> Dictionary:
	return list_by_id(CORALS, "corals")


static func reef_types() -> Dictionary:
	return list_by_id(REEFS, "reef_types")


## Salas en orden (sala 1 = índice 0).
static func rooms() -> Array:
	return load_json(ROOMS).get("rooms", [])


## Niveles de sala (PROPUESTA §18).
static func room_levels_config() -> Dictionary:
	return load_json(ROOMS).get("room_levels", {"max_level": 1})


## Plataformas del anexo de equipos, relativas a reef_cell, en orden de desbloqueo (PROPUESTA §19).
static func annex_offsets() -> Array:
	return load_json(ROOMS).get("annex_offsets", [[2, 1], [3, 1], [2, 2], [3, 2], [2, 3], [3, 3]])


## Estrellas de coral (PROPUESTA §19).
static func coral_stars() -> Dictionary:
	return load_json(CORALS).get("stars", {"max": 0})


static func room_reef_type() -> String:
	return str(load_json(ROOMS).get("reef_type", "arrecife_basico"))


static func visitor_groups() -> Dictionary:
	return list_by_id(VISITORS, "groups")


static func visitor_settings() -> Dictionary:
	return load_json(VISITORS).get("settings", {})


static func economy() -> Dictionary:
	return load_json(ECONOMY)


static func equipment_types() -> Dictionary:
	return list_by_id(EQUIPMENT, "equipment")


static func equipment_settings() -> Dictionary:
	return load_json(EQUIPMENT).get("settings", {})


static func initial_equipment() -> Array:
	return load_json(EQUIPMENT).get("initial_equipment", [])


static func staff_settings() -> Dictionary:
	return load_json(STAFF).get("settings", {})


static func staff_roles() -> Dictionary:
	return list_by_id(STAFF, "roles")


static func staff_traits() -> Dictionary:
	return list_by_id(STAFF, "traits")


static func staff_names() -> Dictionary:
	var d := load_json(STAFF)
	return {"first": d.get("first_names", []), "last": d.get("last_names", [])}


static func workshop_upgrades() -> Dictionary:
	return list_by_id(WORKSHOP, "upgrades")


static func research() -> Dictionary:
	return list_by_id(RESEARCH, "research")
