extends Node
## Estado de la partida: dinero, arrecifes con corales, equipos de infraestructura y grupos.
## Las reglas ("qué se puede hacer" y "cuánto rinde") viven aquí; el paso del tiempo, en Economy.
## Fórmulas: docs/ECONOMIA.md §2-4.

const DataLoader = preload("res://scripts/core/data_loader.gd")

const RESOURCES: Array[String] = ["electricity", "water", "light"]

var money: float = 0.0
var science: float = 0.0
var popularity: float = 0.0

## Arrecifes: [{ "type": String, "cell": Vector2i, "slots": [ranura, ...] }]
## Ranura vacía = {}. Ocupada = { "coral": id, "build_left": s que faltan, "health": 0..1 }.
var reefs: Array = []

## Equipos: [{ "type": id, "cell": Vector2i, "health": 0..1 }]
var equipment: Array = []

## Grupos activos: [{ "type": id, "elapsed": segundos de visita completados }]
var active_groups: Array = []

## Empleados: [{ "id", "name", "role", "rank", "trait", "salary", "pos": Vector2 (en casillas),
##   "oxygen": 0..1, "state": String, "queue": [tarea, ...], "work_left": s, "rest_spot": Vector2 }]
## La lógica que los mueve está en staff_logic.gd.
var staff: Array = []
var next_staff_id: int = 1

## Mejoras del taller: id -> rango comprado (0 si no está).
var workshop: Dictionary = {}

## Candidatos a contratar por rol (no se guardan; se regeneran).
var candidates: Dictionary = {}


func _ready() -> void:
	reset()


## Vuelve al inicio de partida definido en los JSON de data/.
func reset() -> void:
	var start: Dictionary = DataLoader.config().get("start", {})
	money = econ("start_money")
	science = float(start.get("science", 0))
	popularity = float(start.get("popularity", 0))
	reefs = _initial_reefs()
	equipment = _initial_equipment()
	active_groups = []
	staff = []
	next_staff_id = 1
	workshop = {}
	candidates = {}
	_emit_all()


## Constante global de data/economy.json (docs/ECONOMIA.md §2).
func econ(key: String) -> float:
	return float(DataLoader.economy().get(key, 0.0))


# --- Dinero, ciencia, popularidad --------------------------------------------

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


# --- Cuadrícula ----------------------------------------------------------------

func grid_size() -> Vector2i:
	var world: Dictionary = DataLoader.config().get("world", {})
	return Vector2i(int(world.get("grid_width", 20)), int(world.get("grid_depth", 20)))


func reef_cells(reef_index: int) -> Array[Vector2i]:
	var reef: Dictionary = reefs[reef_index]
	var size_cells: Array = DataLoader.reef_types()[reef["type"]]["size_cells"]
	var origin: Vector2i = reef["cell"]
	var out: Array[Vector2i] = []
	for z in int(size_cells[1]):
		for x in int(size_cells[0]):
			out.append(origin + Vector2i(x, z))
	return out


## Índice del equipo en una casilla, o -1.
func equipment_at(cell: Vector2i) -> int:
	for i in equipment.size():
		if equipment[i]["cell"] == cell:
			return i
	return -1


## Casilla dentro de la cuadrícula, sin arrecife ni equipo (se puede ignorar un equipo al moverlo).
func is_cell_free(cell: Vector2i, ignore_equipment: int = -1) -> bool:
	var size := grid_size()
	if cell.x < 0 or cell.y < 0 or cell.x >= size.x or cell.y >= size.y:
		return false
	for r in reefs.size():
		if cell in reef_cells(r):
			return false
	var at := equipment_at(cell)
	return at == -1 or at == ignore_equipment


# --- Salud (docs/ECONOMIA.md §3) -----------------------------------------------

## Rendimiento según la salud: 100 % por encima del umbral; por debajo baja proporcionalmente.
func health_output(health: float) -> float:
	var threshold := econ("health_full_output_above")
	if threshold <= 0.0 or health >= threshold:
		return 1.0
	return clampf(health / threshold, 0.0, 1.0)


func needs_care(health: float) -> bool:
	return health < econ("care_alert_health")


## Cuántos corales construidos y equipos necesitan mantenimiento.
func care_needed() -> Dictionary:
	var corals := 0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if is_built(slot) and needs_care(float(slot["health"])):
				corals += 1
	var equip := 0
	for e: Dictionary in equipment:
		if needs_care(float(e["health"])):
			equip += 1
	return {"corals": corals, "equipment": equip}


# --- Arrecifes y corales -------------------------------------------------------

func get_slot(reef_index: int, slot_index: int) -> Dictionary:
	if not is_valid_slot(reef_index, slot_index):
		return {}
	return reefs[reef_index]["slots"][slot_index]


func is_valid_slot(reef_index: int, slot_index: int) -> bool:
	return reef_index >= 0 and reef_index < reefs.size() \
		and slot_index >= 0 and slot_index < (reefs[reef_index]["slots"] as Array).size()


func is_built(slot: Dictionary) -> bool:
	return not slot.is_empty() and float(slot["build_left"]) <= 0.0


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
	var build := float(coral["build_seconds"]) * maxf(0.1, 1.0 + workshop_effect("build_time"))
	reefs[reef_index]["slots"][slot_index] = {"coral": coral_id, "build_left": build, "build_total": build, "health": 1.0}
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
	var total := float(slot.get("build_total", DataLoader.corals()[slot["coral"]]["build_seconds"]))
	if total <= 0.0:
		return 1.0
	return clampf(1.0 - float(slot["build_left"]) / total, 0.0, 1.0)


## Atractivo/s real de un coral: base x salud x penalización por exceso de Luz/Agua.
func coral_attraction(slot: Dictionary, production_mult: float = -1.0) -> float:
	if not is_built(slot):
		return 0.0
	if production_mult < 0.0:
		production_mult = production_multiplier()
	var base := float(DataLoader.corals()[slot["coral"]]["attraction_per_second"])
	return base * health_output(float(slot["health"])) * production_mult


## Atractivo/s total que generan los corales construidos (con salud y penalizaciones).
func attraction_capacity() -> float:
	var mult := production_multiplier()
	var total := 0.0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			total += coral_attraction(slot, mult)
	return total


## Atractivo nominal (sin salud ni penalizaciones).
func nominal_attraction() -> float:
	var total := 0.0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if is_built(slot):
				total += float(DataLoader.corals()[slot["coral"]]["attraction_per_second"])
	return total


## Atractivo escalado por salud: base del mantenimiento (ECONOMIA.md §13).
## Un coral que rinde al 30 % paga el 30 % del mantenimiento.
func upkeep_attraction() -> float:
	var total := 0.0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if is_built(slot):
				total += float(DataLoader.corals()[slot["coral"]]["attraction_per_second"]) * health_output(float(slot["health"]))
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


func coral_maintenance_cost(reef_index: int, slot_index: int) -> float:
	var slot := get_slot(reef_index, slot_index)
	if slot.is_empty():
		return 0.0
	return float(DataLoader.corals()[slot["coral"]]["price"]) * econ("maintenance_cost_ratio")


## Mantenimiento manual (Fase 3: lo harán los empleados). Devuelve la salud al 100 %.
func maintain_coral(reef_index: int, slot_index: int) -> bool:
	var slot := get_slot(reef_index, slot_index)
	if not is_built(slot) or float(slot["health"]) >= 1.0:
		return false
	if not spend_money(coral_maintenance_cost(reef_index, slot_index)):
		return false
	slot["health"] = 1.0
	Events.maintenance_done.emit()
	return true


# --- Infraestructura (docs/ECONOMIA.md §4) -------------------------------------

## Casillas de las Cámaras de descompresión colocadas.
func chamber_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	for e: Dictionary in equipment:
		if DataLoader.equipment_types()[e["type"]]["resource"] == "rest":
			out.append(e["cell"])
	return out


func equipment_data(index: int) -> Dictionary:
	return DataLoader.equipment_types()[equipment[index]["type"]]


func can_place_equipment(type_id: String, cell: Vector2i) -> bool:
	var data: Dictionary = DataLoader.equipment_types().get(type_id, {})
	return not data.is_empty() and is_cell_free(cell) and can_afford(float(data["price"]))


func place_equipment(type_id: String, cell: Vector2i) -> bool:
	if not can_place_equipment(type_id, cell):
		return false
	spend_money(float(DataLoader.equipment_types()[type_id]["price"]))
	equipment.append({"type": type_id, "cell": cell, "health": 1.0})
	Events.equipment_changed.emit()
	return true


## Mover es gratis.
func move_equipment(index: int, cell: Vector2i) -> bool:
	if index < 0 or index >= equipment.size() or not is_cell_free(cell, index):
		return false
	equipment[index]["cell"] = cell
	Events.equipment_changed.emit()
	return true


func equipment_maintenance_cost(index: int) -> float:
	return float(equipment_data(index)["price"]) * econ("maintenance_cost_ratio")


func maintain_equipment(index: int) -> bool:
	if index < 0 or index >= equipment.size() or float(equipment[index]["health"]) >= 1.0:
		return false
	if not spend_money(equipment_maintenance_cost(index)):
		return false
	equipment[index]["health"] = 1.0
	Events.maintenance_done.emit()
	return true


## Consumo de un recurso. Luz y Agua: los corales construidos, escalado por su salud
## (un coral al 30 % consume el 30 %, ECONOMIA.md §13). Electricidad: depende de la
## Luz y el Agua usadas (los focos y filtros consumen al trabajar).
func resource_used(resource: String) -> float:
	match resource:
		"light", "water":
			var total := 0.0
			for reef: Dictionary in reefs:
				for slot: Dictionary in reef["slots"]:
					if is_built(slot):
						total += float(DataLoader.corals()[slot["coral"]].get(resource, 0)) * health_output(float(slot["health"]))
			return total
		"electricity":
			var settings := DataLoader.equipment_settings()
			return resource_used("light") * float(settings.get("electricity_per_light", 0)) \
				+ resource_used("water") * float(settings.get("electricity_per_water", 0))
	return 0.0


## Capacidad instalada (con salud). Si falta Electricidad, focos y filtros rinden menos.
func resource_capacity(resource: String) -> float:
	var total := 0.0
	for e: Dictionary in equipment:
		var data: Dictionary = DataLoader.equipment_types()[e["type"]]
		if data["resource"] == resource:
			total += float(data["capacity"]) * health_output(float(e["health"]))
	if resource != "electricity":
		total *= overload_multiplier("electricity")
	return total


## Uso / capacidad (1.0 = al 100 %).
func resource_ratio(resource: String) -> float:
	var used := resource_used(resource)
	if used <= 0.0:
		return 0.0
	var cap := resource_capacity(resource)
	return INF if cap <= 0.0 else used / cap


## Penalización progresiva por exceso: 110 % -> x0,9; 150 % -> x0,5; más allá sigue bajando
## (x0,5 · 1,5 / ratio) pero nunca por debajo de overload_min_output.
func overload_multiplier(resource: String) -> float:
	var r := resource_ratio(resource)
	if r <= 1.0:
		return 1.0
	var linear_until := maxf(1.0, econ("overload_linear_until"))
	var m := 2.0 - r if r <= linear_until else (2.0 - linear_until) * linear_until / r
	return maxf(econ("overload_min_output"), m)


## Multiplicador de producción de los corales por falta de Luz y Agua.
func production_multiplier() -> float:
	return overload_multiplier("light") * overload_multiplier("water")


# --- Dinero por minuto ---------------------------------------------------------

## Taquilla = (Atractivo libre + Atractivo reservado x group_ticket_share) x R x ticket_ratio.
## Los visitantes de un grupo también compran entrada (ECONOMIA.md §13).
func ticket_income_per_minute() -> float:
	var reserved := minf(attraction_used(), attraction_capacity())
	var ticketed := attraction_free() + reserved * econ("group_ticket_share")
	return ticketed * econ("R") * econ("ticket_ratio")


## Mantenimiento de un tipo de coral sano (para la tarjeta de CONSTRUIR).
func coral_upkeep_per_minute(coral_id: String) -> float:
	var att := float(DataLoader.corals()[coral_id]["attraction_per_second"])
	return att * econ("R") * econ("coral_upkeep_ratio")


## Mantenimiento real de un coral colocado (escalado por su salud).
func slot_upkeep_per_minute(slot: Dictionary) -> float:
	if not is_built(slot):
		return 0.0
	return coral_upkeep_per_minute(str(slot["coral"])) * health_output(float(slot["health"]))


## Factura por consumo: resource_bill $/min por unidad de Luz, Agua y Electricidad usada.
func resource_bill_per_minute() -> float:
	var used := 0.0
	for res in RESOURCES:
		used += resource_used(res)
	return used * econ("resource_bill")


## Sueldos de toda la plantilla por minuto.
func salaries_per_minute() -> float:
	var total := 0.0
	for e: Dictionary in staff:
		total += float(e["salary"])
	return total


## Gastos continuos = mantenimiento de corales (escalado por salud) + factura de recursos + sueldos.
func expenses_per_minute() -> float:
	return upkeep_attraction() * econ("R") * econ("coral_upkeep_ratio") + resource_bill_per_minute() + salaries_per_minute()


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


# --- Visitantes ----------------------------------------------------------------

## Pago base = Atractivo requerido x duración (min) x R x bonus del grupo (§6).
func base_group_payment(group_id: String) -> float:
	var g: Dictionary = DataLoader.visitor_groups()[group_id]
	return float(g["required_attraction"]) * float(g["duration_seconds"]) / 60.0 * econ("R") * float(g.get("bonus", 1.0))


## Pago real al terminar: el base más el bonus de Guías y rasgos de la plantilla.
func group_payment(group_id: String) -> float:
	return base_group_payment(group_id) * (1.0 + staff_group_bonus())


## Bonus al pago de los grupos de los empleados que no están descansando (Guía +15 %, Carismático +5 %).
func staff_group_bonus() -> float:
	var total := 0.0
	for e: Dictionary in staff:
		if e["state"] == "resting" or e["state"] == "to_rest":
			continue
		total += float(DataLoader.staff_roles()[e["role"]].get("group_payment_bonus", 0))
		var tr: Dictionary = DataLoader.staff_traits().get(str(e.get("trait", "")), {})
		total += float(tr.get("group_payment", 0))
	return total


# --- Taller --------------------------------------------------------------------

func workshop_rank(upgrade_id: String) -> int:
	return int(workshop.get(upgrade_id, 0))


## Suma de los efectos de las mejoras compradas para un tipo de efecto (p. ej. "work_time" -> -0,2).
func workshop_effect(effect: String) -> float:
	var total := 0.0
	for id: String in DataLoader.workshop_upgrades():
		var u: Dictionary = DataLoader.workshop_upgrades()[id]
		if u["effect"] == effect:
			total += float(u["per_rank"]) * workshop_rank(id)
	return total


## Precio del rango siguiente = base_price x price_growth ^ rango_actual. -1 si ya está al máximo.
func upgrade_price(upgrade_id: String) -> float:
	var u: Dictionary = DataLoader.workshop_upgrades()[upgrade_id]
	var rank := workshop_rank(upgrade_id)
	if rank >= int(u["max_rank"]):
		return -1.0
	return float(u["base_price"]) * pow(float(u["price_growth"]), rank)


func buy_upgrade(upgrade_id: String) -> bool:
	var price := upgrade_price(upgrade_id)
	if price < 0.0 or not spend_money(price):
		return false
	workshop[upgrade_id] = workshop_rank(upgrade_id) + 1
	Events.workshop_changed.emit()
	return true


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


# --- Guardado ------------------------------------------------------------------

func to_dict() -> Dictionary:
	var reefs_out: Array = []
	for reef: Dictionary in reefs:
		var cell: Vector2i = reef["cell"]
		reefs_out.append({"type": reef["type"], "cell": [cell.x, cell.y], "slots": (reef["slots"] as Array).duplicate(true)})
	var equipment_out: Array = []
	for e: Dictionary in equipment:
		var ecell: Vector2i = e["cell"]
		equipment_out.append({"type": e["type"], "cell": [ecell.x, ecell.y], "health": e["health"]})
	return {
		"money": money,
		"science": science,
		"popularity": popularity,
		"reefs": reefs_out,
		"equipment": equipment_out,
		"active_groups": active_groups.duplicate(true),
		"staff": _staff_to_save(),
		"next_staff_id": next_staff_id,
		"workshop": workshop.duplicate(),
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
					reef["slots"][i] = {
						"coral": str(s["coral"]),
						"build_left": float(s.get("build_left", 0)),
						"build_total": float(s.get("build_total", DataLoader.corals()[str(s["coral"])]["build_seconds"])),
						"health": clampf(float(s.get("health", 1.0)), 0.0, 1.0),
					}
			reefs.append(reef)
	if d.has("equipment"):
		equipment = []
		for e: Dictionary in d["equipment"]:
			if DataLoader.equipment_types().has(str(e.get("type", ""))):
				equipment.append({
					"type": str(e["type"]),
					"cell": Vector2i(int(e["cell"][0]), int(e["cell"][1])),
					"health": clampf(float(e.get("health", 1.0)), 0.0, 1.0),
				})
	else:
		equipment = _initial_equipment()  # guardados anteriores a la v3
	active_groups = []
	for g: Dictionary in d.get("active_groups", []):
		if DataLoader.visitor_groups().has(str(g.get("type", ""))):
			active_groups.append({"type": str(g["type"]), "elapsed": float(g.get("elapsed", 0))})
	_staff_from_save(d.get("staff", []))
	next_staff_id = int(d.get("next_staff_id", staff.size() + 1))
	workshop = {}
	var saved_workshop: Dictionary = d.get("workshop", {})
	for id: String in saved_workshop:
		if DataLoader.workshop_upgrades().has(id):
			workshop[id] = clampi(int(saved_workshop[id]), 0, int(DataLoader.workshop_upgrades()[id]["max_rank"]))
	candidates = {}
	_emit_all()
	Events.staff_changed.emit()
	Events.workshop_changed.emit()


## Los empleados se guardan sin su cola de tareas (al cargar empiezan libres).
func _staff_to_save() -> Array:
	var out: Array = []
	for e: Dictionary in staff:
		var pos: Vector2 = e["pos"]
		out.append({
			"id": e["id"], "name": e["name"], "role": e["role"], "rank": e["rank"],
			"trait": e["trait"], "salary": e["salary"], "pos": [pos.x, pos.y], "oxygen": e["oxygen"],
		})
	return out


func _staff_from_save(list: Array) -> void:
	staff = []
	for e: Dictionary in list:
		if not DataLoader.staff_roles().has(str(e.get("role", ""))):
			continue
		var pos: Array = e.get("pos", [0, 0])
		staff.append({
			"id": int(e.get("id", 0)), "name": str(e.get("name", "")), "role": str(e["role"]),
			"rank": clampi(int(e.get("rank", 1)), 1, 5), "trait": str(e.get("trait", "")),
			"salary": float(e.get("salary", 0)), "pos": Vector2(float(pos[0]), float(pos[1])),
			"oxygen": clampf(float(e.get("oxygen", 1.0)), 0.0, 1.0),
			"state": "idle", "queue": [], "work_left": 0.0, "rest_spot": Vector2.ZERO,
		})


func _initial_reefs() -> Array:
	var out: Array = []
	for r: Dictionary in DataLoader.initial_reefs():
		out.append(_new_reef(str(r["type"]), Vector2i(int(r["cell"][0]), int(r["cell"][1]))))
	return out


func _initial_equipment() -> Array:
	var out: Array = []
	for e: Dictionary in DataLoader.initial_equipment():
		out.append({"type": str(e["type"]), "cell": Vector2i(int(e["cell"][0]), int(e["cell"][1])), "health": 1.0})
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
