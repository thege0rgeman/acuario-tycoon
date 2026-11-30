extends Node
## Estado de la partida: recursos, arrecifes con sus corales y grupos de visitantes.
## Las reglas de "qué se puede hacer" viven aquí; el paso del tiempo, en Economy.

const DataLoader = preload("res://scripts/core/data_loader.gd")

var money: float = 0.0
var science: float = 0.0
var popularity: float = 0.0

## Arrecifes: [{ "type": String, "cell": Vector2i, "slots": [ranura, ...] }]
## Ranura vacía = {}. Ocupada = { "coral": id, "build_left": segundos que faltan }.
var reefs: Array = []

## Grupos activos: [{ "type": id, "elapsed": segundos de visita completados }]
var active_groups: Array = []


func _ready() -> void:
	reset()


## Vuelve al inicio de partida definido en los JSON de data/.
func reset() -> void:
	var start: Dictionary = DataLoader.config().get("start", {})
	money = econ("start_money")
	science = float(start.get("science", 0))
	popularity = float(start.get("popularity", 0))
	reefs = _initial_reefs()
	active_groups = []
	_emit_all()


# --- Recursos -----------------------------------------------------------------

func add_money(amount: float) -> void:
	money += amount
	Events.money_changed.emit(money)


func can_afford(amount: float) -> bool:
	return money >= amount


func spend_money(amount: float) -> bool:
	if not can_afford(amount):
		return false
	add_money(-amount)
	return true


func add_science(amount: float) -> void:
	science += amount
	Events.science_changed.emit(science)


func add_popularity(amount: float) -> void:
	popularity = maxf(0.0, popularity + amount)
	Events.popularity_changed.emit(popularity)


# --- Arrecifes y corales ------------------------------------------------------

func get_slot(reef_index: int, slot_index: int) -> Dictionary:
	if reef_index < 0 or reef_index >= reefs.size():
		return {}
	var slots: Array = reefs[reef_index]["slots"]
	if slot_index < 0 or slot_index >= slots.size():
		return {}
	return slots[slot_index]


func is_valid_slot(reef_index: int, slot_index: int) -> bool:
	return reef_index >= 0 and reef_index < reefs.size() \
		and slot_index >= 0 and slot_index < (reefs[reef_index]["slots"] as Array).size()


func can_place_coral(reef_index: int, slot_index: int, coral_id: String) -> bool:
	var coral: Dictionary = DataLoader.corals().get(coral_id, {})
	return not coral.is_empty() \
		and is_valid_slot(reef_index, slot_index) \
		and get_slot(reef_index, slot_index).is_empty() \
		and can_afford(float(coral["price"]))


func place_coral(reef_index: int, slot_index: int, coral_id: String) -> bool:
	if not can_place_coral(reef_index, slot_index, coral_id):
		return false
	var coral: Dictionary = DataLoader.corals()[coral_id]
	spend_money(float(coral["price"]))
	reefs[reef_index]["slots"][slot_index] = {"coral": coral_id, "build_left": float(coral["build_seconds"])}
	Events.coral_placed.emit(reef_index, slot_index)
	return true


func has_empty_slot() -> bool:
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if slot.is_empty():
				return true
	return false


## Progreso de construcción de una ranura (0..1). 1 si está terminado.
func build_progress(slot: Dictionary) -> float:
	if slot.is_empty():
		return 0.0
	var total := float(DataLoader.corals()[slot["coral"]]["build_seconds"])
	if total <= 0.0:
		return 1.0
	return clampf(1.0 - float(slot["build_left"]) / total, 0.0, 1.0)


## Atractivo/s total que generan los corales ya construidos.
func attraction_capacity() -> float:
	var total := 0.0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if not slot.is_empty() and float(slot["build_left"]) <= 0.0:
				total += float(DataLoader.corals()[slot["coral"]]["attraction_per_second"])
	return total


## Atractivo/s que piden los grupos activos (comparten la capacidad).
func attraction_used() -> float:
	var total := 0.0
	for g: Dictionary in active_groups:
		total += float(DataLoader.visitor_groups()[g["type"]]["required_attraction"])
	return total


## Atractivo/s que no está reservado por grupos: es el que genera taquilla.
func attraction_free() -> float:
	return maxf(0.0, attraction_capacity() - attraction_used())


## Constante global de data/economy.json (docs/ECONOMIA.md §2).
func econ(key: String) -> float:
	return float(DataLoader.economy().get(key, 0.0))


## Taquilla (ingreso pasivo) = Atractivo libre x R x ticket_ratio.
func ticket_income_per_minute() -> float:
	return attraction_free() * econ("R") * econ("ticket_ratio")


## Mantenimiento de un coral concreto (para mostrarlo en la UI).
func coral_upkeep_per_minute(coral_id: String) -> float:
	var att := float(DataLoader.corals()[coral_id]["attraction_per_second"])
	return att * econ("R") * econ("coral_upkeep_ratio")


## Gastos continuos = Atractivo de los corales construidos x R x coral_upkeep_ratio.
## (Fase 2 añadirá la factura de Luz/Agua/Electricidad; Fase 3, los sueldos.)
func expenses_per_minute() -> float:
	return attraction_capacity() * econ("R") * econ("coral_upkeep_ratio")


## Flujo continuo que se aplica cada tick: taquilla - gastos.
func cashflow_per_minute() -> float:
	return ticket_income_per_minute() - expenses_per_minute()


## Ritmo al que los grupos activos generan su pago (se cobra al terminar la visita).
func group_income_per_minute() -> float:
	var total := 0.0
	var factor := group_speed_factor()
	for g: Dictionary in active_groups:
		var data: Dictionary = DataLoader.visitor_groups()[g["type"]]
		total += group_payment(str(g["type"])) / (float(data["duration_seconds"]) / 60.0) * factor
	return total


## Balance neto por minuto que se muestra en el HUD: taquilla + grupos - gastos.
func net_per_minute() -> float:
	return cashflow_per_minute() + group_income_per_minute()


# --- Visitantes ---------------------------------------------------------------

## Pago al terminar = Atractivo requerido x duración (min) x R x bonus del grupo.
func group_payment(group_id: String) -> float:
	var g: Dictionary = DataLoader.visitor_groups()[group_id]
	return float(g["required_attraction"]) * float(g["duration_seconds"]) / 60.0 * econ("R") * float(g.get("bonus", 1.0))


func group_slots() -> int:
	return int(DataLoader.visitor_settings().get("group_slots", 1))


## Velocidad a la que avanzan los grupos: 1 si hay Atractivo de sobra, menos si falta.
func group_speed_factor() -> float:
	var used := attraction_used()
	if used <= 0.0:
		return 1.0
	return clampf(attraction_capacity() / used, 0.0, 1.0)


## Devuelve "" si el grupo se puede aceptar, o el motivo por el que no.
func group_lock_reason(group_id: String) -> String:
	var g: Dictionary = DataLoader.visitor_groups().get(group_id, {})
	if g.is_empty():
		return "Desconocido"
	if popularity < float(g.get("min_popularity", 0)):
		return "Requiere %d ★" % int(g["min_popularity"])
	if active_groups.size() >= group_slots():
		return "Sin ranuras libres"
	if attraction_capacity() - attraction_used() < float(g["required_attraction"]):
		return "Falta Atractivo"
	return ""


func start_group(group_id: String) -> bool:
	if group_lock_reason(group_id) != "":
		return false
	active_groups.append({"type": group_id, "elapsed": 0.0})
	Events.group_started.emit(group_id)
	return true


# --- Guardado -----------------------------------------------------------------

func to_dict() -> Dictionary:
	var reefs_out: Array = []
	for reef: Dictionary in reefs:
		var cell: Vector2i = reef["cell"]
		reefs_out.append({"type": reef["type"], "cell": [cell.x, cell.y], "slots": (reef["slots"] as Array).duplicate(true)})
	return {
		"money": money,
		"science": science,
		"popularity": popularity,
		"reefs": reefs_out,
		"active_groups": active_groups.duplicate(true),
	}


func from_dict(d: Dictionary) -> void:
	money = maxf(econ("money_floor"), float(d.get("money", money)))
	science = float(d.get("science", science))
	popularity = float(d.get("popularity", popularity))
	if d.has("reefs"):
		reefs = []
		for r: Dictionary in d["reefs"]:
			if not DataLoader.reef_types().has(str(r.get("type", ""))):
				continue
			var reef := _new_reef(str(r["type"]), Vector2i(int(r["cell"][0]), int(r["cell"][1])))
			var saved_slots: Array = r.get("slots", [])
			for i in mini(saved_slots.size(), (reef["slots"] as Array).size()):
				var s: Dictionary = saved_slots[i]
				if not s.is_empty() and DataLoader.corals().has(str(s.get("coral", ""))):
					reef["slots"][i] = {"coral": str(s["coral"]), "build_left": float(s.get("build_left", 0))}
			reefs.append(reef)
	active_groups = []
	for g: Dictionary in d.get("active_groups", []):
		if DataLoader.visitor_groups().has(str(g.get("type", ""))):
			active_groups.append({"type": str(g["type"]), "elapsed": float(g.get("elapsed", 0))})
	_emit_all()


func _initial_reefs() -> Array:
	var out: Array = []
	for r: Dictionary in DataLoader.initial_reefs():
		out.append(_new_reef(str(r["type"]), Vector2i(int(r["cell"][0]), int(r["cell"][1]))))
	return out


func _new_reef(type_id: String, cell: Vector2i) -> Dictionary:
	var slots: Array = []
	for i in int(DataLoader.reef_types().get(type_id, {}).get("slots", 0)):
		slots.append({})
	return {"type": type_id, "cell": cell, "slots": slots}


func _emit_all() -> void:
	Events.money_changed.emit(money)
	Events.science_changed.emit(science)
	Events.popularity_changed.emit(popularity)
