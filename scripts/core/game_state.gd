extends Node
## Estado de la partida: dinero, arrecifes con corales, equipos de infraestructura y grupos.
## Las reglas ("qué se puede hacer" y "cuánto rinde") viven aquí; el paso del tiempo, en Economy.
## Fórmulas: docs/ECONOMIA.md §2-4.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const StaffLogic = preload("res://scripts/core/staff_logic.gd")

const RESOURCES: Array[String] = ["electricity", "water", "light"]

var money: float = 0.0
var science: float = 0.0
var popularity: float = 0.0

## Arrecifes: [{ "type": String, "cell": Vector2i, "level": 1-4, "slots": [ranura, ...] }]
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

## Salas abiertas (1 = solo la Cúpula de entrada). El arrecife de la sala N es reefs[N-1].
var rooms_open: int = 1
## Etapa conocida (para avisar cuando suben los sueldos).
var last_stage: int = 1

## Ofertas de grupos (ids) y segundos que faltan para poder renovarlas.
var offers: Array = []
var renew_cooldown: float = 0.0
var rng := RandomNumberGenerator.new()

## Taller: visible a partir de 4 corales o la primera alerta; "visto" quita el aviso de nuevo.
var workshop_unlocked: bool = false
var workshop_seen: bool = false

## PROPUESTA §18: nivel de cada sala abierta (índice N-1), Campaña de marketing,
## sueldo base (rango 1, media móvil del ingreso bruto) y dinero total ganado en la partida.
var room_levels: Array = [1]
var marketing_level: int = 0
var salary_base: float = 0.0
var total_earned: float = 0.0
## Ventajas permanentes de las expediciones (prestigio, §16/§18). No se reinician con reset().
## Claves: attraction, ticket, group_payment, salary (fracciones), capacity, group_slots,
## platforms_per_room, start_rooms, start_money. Provisional: la fase de prestigio las guardará.
var perks: Dictionary = {}

## Caché de cálculos derivados durante un tick (Economy la activa). Fuera de un tick
## no se usa, así que modificar el estado a mano (tests, UI) nunca deja valores viejos.
var _cache_on: bool = false
var _cache: Dictionary = {}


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
	rooms_open = 1
	room_levels = [1]
	marketing_level = 0
	salary_base = StaffLogic.min_salary()
	total_earned = 0.0
	money += perk("start_money")
	last_stage = stage()
	offers = []
	renew_cooldown = 0.0
	refill_offers()
	workshop_unlocked = false
	workshop_seen = false
	for i in int(perk("start_rooms")):
		_open_next_room()
	_emit_all()


## Valor de una ventaja de prestigio (0 si no la hay).
func perk(key: String) -> float:
	return float(perks.get(key, 0.0))


func begin_cache() -> void:
	_cache.clear()
	_cache_on = true


func end_cache() -> void:
	_cache_on = false
	_cache.clear()


func invalidate_cache() -> void:
	_cache.clear()


func _cached(key: String) -> Variant:
	return _cache.get(key) if _cache_on else null


func _store(key: String, value: Variant) -> Variant:
	if _cache_on:
		_cache[key] = value
	return value


## Constante global de data/economy.json (docs/ECONOMIA.md §2).
func econ(key: String) -> float:
	return float(DataLoader.economy().get(key, 0.0))


# --- Dinero, ciencia, popularidad --------------------------------------------

func add_money(amount: float) -> void:
	money += amount
	if amount > 0.0:
		total_earned += amount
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


# --- Salas (docs/ECONOMIA.md §5) ------------------------------------------------

func room_data(room_number: int) -> Dictionary:
	var rooms := DataLoader.rooms()
	if room_number < 1 or room_number > rooms.size():
		return {}
	return rooms[room_number - 1]


func room_count() -> int:
	return DataLoader.rooms().size()


## Siguiente sala por abrir, o -1 si ya están todas.
func next_room() -> int:
	return rooms_open + 1 if rooms_open < room_count() else -1


## "" si se puede abrir la siguiente sala, o el motivo.
func room_lock_reason() -> String:
	var n := next_room()
	if n < 0:
		return "Todas las salas abiertas"
	var room := room_data(n)
	if attraction_capacity() < float(room["min_attraction"]):
		return "Falta Atractivo"
	if not can_afford(float(room["price"])):
		return "Falta dinero"
	return ""


## Progreso hacia la siguiente sala (0..1): el menor de dinero y Atractivo.
func next_room_progress() -> float:
	var n := next_room()
	if n < 0:
		return 1.0
	var room := room_data(n)
	var p_money := 1.0 if float(room["price"]) <= 0.0 else clampf(money / float(room["price"]), 0.0, 1.0)
	var p_att := 1.0 if float(room["min_attraction"]) <= 0.0 else clampf(attraction_capacity() / float(room["min_attraction"]), 0.0, 1.0)
	return minf(p_money, p_att)


func open_room() -> bool:
	if room_lock_reason() != "":
		return false
	spend_money(float(room_data(next_room())["price"]))
	_open_next_room()
	return true


func _open_next_room() -> void:
	var n := next_room()
	var room := room_data(n)
	rooms_open = n
	room_levels.append(1)
	var cell: Array = room["reef_cell"]
	reefs.append(_new_reef(DataLoader.room_reef_type(), Vector2i(int(cell[0]), int(cell[1]))))
	invalidate_cache()
	fit_equipment_to_platforms()  # una Cámara que estuviera en el anexo nuevo se aparta
	Events.room_opened.emit(n)
	check_stage()
	refill_offers()


# --- Niveles de sala (PROPUESTA §18; la UI completa llega en la Fase 4b) ------------

func room_level(room_number: int) -> int:
	return int(room_levels[room_number - 1]) if room_number >= 1 and room_number <= room_levels.size() else 0


## Precio de referencia de los niveles de una sala y de su arrecife (PROPUESTA §19): el de la
## SIGUIENTE sala, para que mejorar compita con ahorrar. La última sala usa su propio precio.
func level_reference_price(room_number: int) -> float:
	var n := mini(room_number + 1, room_count())
	return float(room_data(n).get("price", 0.0))


## Precio del siguiente nivel de la sala, o -1 si está al máximo (o no está abierta).
## Nivel L (2-4) = price_next_room[L-2] x precio de la siguiente sala.
func room_level_price(room_number: int) -> float:
	var cfg := DataLoader.room_levels_config()
	var level := room_level(room_number)
	if level <= 0 or level >= int(cfg.get("max_level", 1)):
		return -1.0
	var fractions: Array = cfg.get("price_next_room", [0.1])
	return float(fractions[mini(level - 1, fractions.size() - 1)]) * level_reference_price(room_number)


func upgrade_room(room_number: int) -> bool:
	var price := room_level_price(room_number)
	if price < 0.0 or not spend_money(price):
		return false
	room_levels[room_number - 1] = room_level(room_number) + 1
	invalidate_cache()
	if fit_equipment_to_platforms() > 0:  # plataformas nuevas: se aparta lo que estuviera encima
		Events.equipment_changed.emit()
	Events.room_opened.emit(rooms_open)  # refresca paneles (plataformas, Atractivo)
	return true


## Multiplicador de Atractivo de los corales de una sala (+10 % por nivel por encima del 1).
func room_attraction_multiplier(room_number: int) -> float:
	var cfg := DataLoader.room_levels_config()
	return 1.0 + float(cfg.get("attraction_bonus_per_level", 0.0)) * maxi(0, room_level(room_number) - 1)


# --- Campaña de marketing (PROPUESTA §18): mejora infinita -------------------------

func marketing_price() -> float:
	return econ("marketing_base_price") * pow(econ("marketing_price_growth"), marketing_level)


func buy_marketing() -> bool:
	if not spend_money(marketing_price()):
		return false
	marketing_level += 1
	invalidate_cache()
	return true


## Multiplicador de visitantes (taquilla y pago de grupos).
func marketing_multiplier() -> float:
	return 1.0 + econ("marketing_bonus_per_level") * marketing_level


## Ingreso bruto por minuto (taquilla + ritmo de pago de los grupos activos).
func gross_income_per_minute() -> float:
	return ticket_income_per_minute() + group_income_per_minute()


## Suma de un efecto de las salas abiertas (p. ej. "group_slots", "ticket", "water_capacity").
func room_effect(key: String) -> float:
	var total := 0.0
	for i in rooms_open:
		total += float((room_data(i + 1).get("effects", {}) as Dictionary).get(key, 0.0))
	return total


## Un coral o equipo está desbloqueado si su sala ya está abierta.
func is_unlocked(item: Dictionary) -> bool:
	return int(item.get("unlock_room", 1)) <= rooms_open


## Etapa = tier de coral más alto desbloqueado (ECONOMIA.md §7, §15).
func stage() -> int:
	var best := 1
	for id: String in DataLoader.corals():
		var c: Dictionary = DataLoader.corals()[id]
		if is_unlocked(c):
			best = maxi(best, int(c["tier"]))
	return best


## Avisa si la etapa ha subido (los sueldos y las mejoras del taller escalan con ella).
func check_stage() -> void:
	var s := stage()
	if s != last_stage:
		var old := last_stage
		last_stage = s
		candidates = {}  # los candidatos se regeneran con los sueldos de la nueva etapa
		Events.stage_changed.emit(old, s)


## Casillas que ocupan (o ocuparán) los arrecifes de todas las salas.
func all_room_cells() -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var size_cells: Array = DataLoader.reef_types()[DataLoader.room_reef_type()]["size_cells"]
	for room: Dictionary in DataLoader.rooms():
		var c: Array = room["reef_cell"]
		for z in int(size_cells[1]):
			for x in int(size_cells[0]):
				out.append(Vector2i(int(c[0]) + x, int(c[1]) + z))
	return out


# --- Cuadrícula ----------------------------------------------------------------

func grid_size() -> Vector2i:
	var world: Dictionary = DataLoader.config().get("world", {})
	return Vector2i(int(world.get("grid_width", 20)), int(world.get("grid_depth", 20)))


## Posición (en casillas, con decimales) del centro de una ranura. El arrecife ocupa
## size_cells casillas; las ranuras se reparten en layout_rows filas (2x2, 3x2, 4x2, 5x2).
func slot_position(reef_index: int, slot_index: int) -> Vector2:
	var reef: Dictionary = reefs[reef_index]
	var rt: Dictionary = DataLoader.reef_types()[reef["type"]]
	var size_cells: Array = rt["size_cells"]
	var rows := int(rt.get("layout_rows", 2))
	var count := (reef["slots"] as Array).size()
	var cols := int(ceil(float(count) / rows))
	var origin: Vector2i = reef["cell"]
	var w := float(size_cells[0])
	var h := float(size_cells[1])
	var col := slot_index % cols
	var row := slot_index / cols
	return Vector2(origin.x - 0.5 + (col + 0.5) * w / cols, origin.y - 0.5 + (row + 0.5) * h / rows)


## Ancho (en casillas) de una ranura del arrecife, para dibujar y tocar.
func slot_width(reef_index: int) -> float:
	var reef: Dictionary = reefs[reef_index]
	var rt: Dictionary = DataLoader.reef_types()[reef["type"]]
	var rows := int(rt.get("layout_rows", 2))
	var cols := int(ceil(float((reef["slots"] as Array).size()) / rows))
	return float(rt["size_cells"][0]) / cols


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
	if cell in all_room_cells():
		return false  # reservado para el arrecife de una sala futura
	if cell in platform_cells():
		return false  # plataforma de equipos activa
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
## El Taller aparece con workshop_unlock_corals corales o la primera alerta de cuidados.
func check_workshop_unlock() -> void:
	if workshop_unlocked:
		return
	var corals := 0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if not slot.is_empty():
				corals += 1
	var care := care_needed()
	if corals >= int(DataLoader.staff_settings().get("workshop_unlock_corals", 4)) or int(care["corals"]) + int(care["equipment"]) > 0:
		workshop_unlocked = true
		Events.workshop_unlocked.emit()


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


# --- Niveles de arrecife (PROPUESTA §17) ---------------------------------------

func reef_levels(reef_index: int) -> Array:
	return DataLoader.reef_types()[reefs[reef_index]["type"]].get("levels", [{"slots": 4}])


func reef_level(reef_index: int) -> int:
	return int(reefs[reef_index].get("level", 1))


## Investigación: hasta la Fase 4b se considera desbloqueada al abrir su sala (data/research.json).
func research_unlocked(research_id: String) -> bool:
	var r: Dictionary = DataLoader.research().get(research_id, {})
	return not r.is_empty() and rooms_open >= int(r.get("unlock_room", 99))


## Precio del siguiente nivel del arrecife, o -1 si ya está al máximo.
## = price_next_room x precio de la sala siguiente a la del arrecife (PROPUESTA §19).
func reef_upgrade_price(reef_index: int) -> float:
	var levels := reef_levels(reef_index)
	var next := reef_level(reef_index) + 1
	if next > levels.size():
		return -1.0
	return float(levels[next - 1].get("price_next_room", 0)) * level_reference_price(reef_index + 1)


## "" si se puede mejorar el arrecife, o el motivo.
func reef_upgrade_lock_reason(reef_index: int) -> String:
	var levels := reef_levels(reef_index)
	var next := reef_level(reef_index) + 1
	if next > levels.size():
		return "Nivel máximo"
	var need := str(levels[next - 1].get("requires_research", ""))
	if need != "" and not research_unlocked(need):
		return "Requiere investigación: %s" % DataLoader.research().get(need, {}).get("name", need)
	if not can_afford(reef_upgrade_price(reef_index)):
		return "Falta dinero"
	return ""


func upgrade_reef(reef_index: int) -> bool:
	if reef_upgrade_lock_reason(reef_index) != "":
		return false
	spend_money(reef_upgrade_price(reef_index))
	var level := reef_level(reef_index) + 1
	reefs[reef_index]["level"] = level
	var slots: Array = reefs[reef_index]["slots"]
	while slots.size() < int(reef_levels(reef_index)[level - 1]["slots"]):
		slots.append({})
	# Las tareas de corales de los empleados guardan índices de ranura: siguen siendo válidos
	# (las ranuras nuevas se añaden al final), pero las posiciones cambian; se recalculan solas.
	invalidate_cache()
	Events.reef_changed.emit(reef_index)
	return true


# --- Plataformas de equipos (PROPUESTA §17) --------------------------------------

## Plataformas de una sala abierta: equipment_platforms + platforms_per_level por nivel por encima
## del 1 (+ ventaja de prestigio), hasta las que caben en su anexo (annex_offsets).
func room_platforms(room_number: int) -> int:
	if room_number < 1 or room_number > rooms_open:
		return 0
	var per_level := int(DataLoader.room_levels_config().get("platforms_per_level", 0))
	var n := int(room_data(room_number).get("equipment_platforms", 6)) + per_level * maxi(0, room_level(room_number) - 1)
	n += int(perk("platforms_per_room"))
	return mini(n, DataLoader.annex_offsets().size())


## Casillas del anexo de equipos de una sala (todas las posibles, en orden de desbloqueo).
func annex_cells(room_number: int) -> Array[Vector2i]:
	var out: Array[Vector2i] = []
	var room := room_data(room_number)
	if room.is_empty():
		return out
	var base := Vector2i(int(room["reef_cell"][0]), int(room["reef_cell"][1]))
	for o: Array in DataLoader.annex_offsets():
		out.append(base + Vector2i(int(o[0]), int(o[1])))
	return out


## Plataformas activas (salas abiertas, según su nivel): casillas donde se pueden poner equipos.
func platform_cells() -> Array[Vector2i]:
	var c: Variant = _cached("platform_cells")
	if c != null:
		return c
	var out: Array[Vector2i] = []
	for n in range(1, rooms_open + 1):
		var cells := annex_cells(n)
		for i in room_platforms(n):
			out.append(cells[i])
	return _store("platform_cells", out)


## Plataformas para equipos (suma de las salas abiertas). La Cámara de descompresión no ocupa plataforma.
func equipment_platforms() -> int:
	var total := 0
	for n in range(1, rooms_open + 1):
		total += room_platforms(n)
	return total


## "" si un equipo de este tipo puede ir en esa casilla (sin mirar el dinero), o el motivo.
## Los equipos van en una plataforma libre de una sala abierta; la Cámara, en arena libre.
func equipment_cell_reason(type_id: String, cell: Vector2i, ignore_equipment: int = -1) -> String:
	var data: Dictionary = DataLoader.equipment_types().get(type_id, {})
	if data.get("resource", "") == "rest":
		return "" if is_cell_free(cell, ignore_equipment) else "Esa casilla no está libre"
	if not cell in platform_cells():
		return "Los equipos van en las plataformas de las salas"
	var at := equipment_at(cell)
	return "" if at == -1 or at == ignore_equipment else "Esa plataforma está ocupada"


## Plataforma libre más cercana a `near` (o la primera), o (-1, -1) si no queda ninguna.
func free_platform_cell(near: Vector2i = Vector2i(-1, -1)) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := INF
	for cell in platform_cells():
		if equipment_at(cell) != -1:
			continue
		if near.x < 0:
			return cell
		var d := Vector2(cell - near).length()
		if d < best_d:
			best_d = d
			best = cell
	return best


func platforms_used() -> int:
	var n := 0
	for e: Dictionary in equipment:
		if DataLoader.equipment_types()[e["type"]]["resource"] != "rest":
			n += 1
	return n


## "" si se puede colocar un equipo de este tipo (sin mirar la casilla), o el motivo.
func equipment_lock_reason(type_id: String) -> String:
	var data: Dictionary = DataLoader.equipment_types().get(type_id, {})
	if data.is_empty():
		return "Desconocido"
	if not is_unlocked(data):
		return "Bloqueado"
	if data["resource"] != "rest" and platforms_used() >= equipment_platforms():
		return "Sin plataformas libres"
	if not can_afford(float(data["price"])):
		return "Falta dinero"
	return ""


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
		and is_unlocked(coral) \
		and is_valid_slot(reef_index, slot_index) \
		and get_slot(reef_index, slot_index).is_empty() \
		and can_afford(float(coral["price"]))


func place_coral(reef_index: int, slot_index: int, coral_id: String) -> bool:
	if not can_place_coral(reef_index, slot_index, coral_id):
		return false
	var coral: Dictionary = DataLoader.corals()[coral_id]
	spend_money(float(coral["price"]))
	var build := float(coral["build_seconds"]) * maxf(0.1, 1.0 + workshop_effect("build_time") + room_effect("build_time"))
	reefs[reef_index]["slots"][slot_index] = {"coral": coral_id, "build_left": build, "build_total": build, "health": 1.0, "stars": 0}
	invalidate_cache()
	Events.coral_placed.emit(reef_index, slot_index)
	return true


# --- Estrellas de coral (PROPUESTA §19) ---------------------------------------------

func coral_stars(slot: Dictionary) -> int:
	return int(slot.get("stars", 0))


func max_coral_stars() -> int:
	return int(DataLoader.coral_stars().get("max", 0))


## Multiplicador de Atractivo por estrellas: 1 + attraction_bonus x estrellas.
func star_multiplier(slot: Dictionary) -> float:
	return 1.0 + float(DataLoader.coral_stars().get("attraction_bonus", 0.0)) * coral_stars(slot)


## Precio de la estrella número `star` (1..max) de un coral: price_multipliers[star-1] x precio del coral.
func star_price_for(coral_id: String, star: int) -> float:
	var mults: Array = DataLoader.coral_stars().get("price_multipliers", [])
	if star < 1 or star > mults.size():
		return -1.0
	return float(mults[star - 1]) * float(DataLoader.corals()[coral_id]["price"])


## Precio de la siguiente estrella del coral de una ranura, o -1 (vacía o al máximo).
func coral_star_price(reef_index: int, slot_index: int) -> float:
	var slot := get_slot(reef_index, slot_index)
	if slot.is_empty() or coral_stars(slot) >= max_coral_stars():
		return -1.0
	return star_price_for(str(slot["coral"]), coral_stars(slot) + 1)


func upgrade_coral_star(reef_index: int, slot_index: int) -> bool:
	var price := coral_star_price(reef_index, slot_index)
	if price < 0.0 or not spend_money(price):
		return false
	var slot: Dictionary = reefs[reef_index]["slots"][slot_index]
	slot["stars"] = coral_stars(slot) + 1
	invalidate_cache()
	Events.coral_placed.emit(reef_index, slot_index)
	return true


## Todo lo invertido en un coral: su precio y sus estrellas.
func coral_invested(slot: Dictionary) -> float:
	if slot.is_empty():
		return 0.0
	var total := float(DataLoader.corals()[slot["coral"]]["price"])
	for k in range(1, coral_stars(slot) + 1):
		total += star_price_for(str(slot["coral"]), k)
	return total


func coral_recycle_refund(reef_index: int, slot_index: int) -> float:
	return coral_invested(get_slot(reef_index, slot_index)) * econ("recycle_refund")


## Reciclar (esquejes): libera la ranura y devuelve recycle_refund de todo lo invertido
## en el coral, estrellas incluidas (§2, §15, §19).
func recycle_coral(reef_index: int, slot_index: int) -> bool:
	var slot := get_slot(reef_index, slot_index)
	if slot.is_empty():
		return false
	var refund := coral_recycle_refund(reef_index, slot_index)
	reefs[reef_index]["slots"][slot_index] = {}
	add_money(refund)
	invalidate_cache()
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
	var base := float(DataLoader.corals()[slot["coral"]]["attraction_per_second"]) * star_multiplier(slot)
	return base * health_output(float(slot["health"])) * production_mult * (1.0 + perk("attraction"))


## Atractivo/s total que generan los corales construidos (con salud y penalizaciones).
func attraction_capacity() -> float:
	var c: Variant = _cached("att_cap")
	if c != null:
		return c
	var mult := production_multiplier()
	var total := 0.0
	for r in reefs.size():
		var room_mult := room_attraction_multiplier(r + 1)
		for slot: Dictionary in reefs[r]["slots"]:
			total += coral_attraction(slot, mult) * room_mult
	return _store("att_cap", total)


## Atractivo nominal (sin salud ni penalizaciones).
func nominal_attraction() -> float:
	var total := 0.0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if is_built(slot):
				total += float(DataLoader.corals()[slot["coral"]]["attraction_per_second"]) * star_multiplier(slot)
	return total


## Atractivo escalado por salud: base del mantenimiento (ECONOMIA.md §13).
## Un coral que rinde al 30 % paga el 30 % del mantenimiento.
func upkeep_attraction() -> float:
	var c: Variant = _cached("upkeep_att")
	if c != null:
		return c
	var total := 0.0
	for reef: Dictionary in reefs:
		for slot: Dictionary in reef["slots"]:
			if is_built(slot):
				total += float(DataLoader.corals()[slot["coral"]]["attraction_per_second"]) * star_multiplier(slot) * health_output(float(slot["health"]))
	# PROPUESTA §17: también en proporción a la penalización por exceso (paga lo que rinde).
	return _store("upkeep_att", total * production_multiplier())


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
	return equipment_lock_reason(type_id) == "" and equipment_cell_reason(type_id, cell) == ""


func place_equipment(type_id: String, cell: Vector2i) -> bool:
	if not can_place_equipment(type_id, cell):
		return false
	spend_money(float(DataLoader.equipment_types()[type_id]["price"]))
	equipment.append({"type": type_id, "cell": cell, "health": 1.0})
	invalidate_cache()
	Events.equipment_changed.emit()
	return true


func equipment_sell_refund(index: int) -> float:
	return float(equipment_data(index)["price"]) * econ("equipment_sell_refund")


## Vender un equipo devuelve equipment_sell_refund del precio (§15). Los empleados
## sueltan sus tareas de equipos (los índices cambian) y las vuelven a pedir.
func sell_equipment(index: int) -> bool:
	if index < 0 or index >= equipment.size():
		return false
	var refund := equipment_sell_refund(index)
	equipment.remove_at(index)
	for e: Dictionary in staff:
		var queue: Array = e["queue"]
		var had := false
		for t: Dictionary in queue:
			had = had or t["kind"] == "equipment"
		if had:
			queue.clear()
			e["work_left"] = 0.0
			if e["state"] == "walking" or e["state"] == "working":
				e["state"] = "idle"
	add_money(refund)
	invalidate_cache()
	Events.equipment_changed.emit()
	return true


## Mover es gratis.
func move_equipment(index: int, cell: Vector2i) -> bool:
	if index < 0 or index >= equipment.size() or equipment_cell_reason(str(equipment[index]["type"]), cell, index) != "":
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
	var c: Variant = _cached("used_" + resource)
	if c != null:
		return c
	return _store("used_" + resource, _resource_used(resource))


func _resource_used(resource: String) -> float:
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
	var c: Variant = _cached("cap_" + resource)
	if c != null:
		return c
	var total := 0.0
	for e: Dictionary in equipment:
		var data: Dictionary = DataLoader.equipment_types()[e["type"]]
		if data["resource"] == resource:
			total += float(data["capacity"]) * health_output(float(e["health"]))
	total *= 1.0 + perk("capacity")
	if resource == "water":
		total *= 1.0 + room_effect("water_capacity")
	elif resource == "electricity":
		total *= 1.0 + room_effect("electricity_capacity")
	if resource != "electricity":
		total *= overload_multiplier("electricity")
	return _store("cap_" + resource, total)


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
	return ticketed * econ("R") * econ("ticket_ratio") * (1.0 + room_effect("ticket") + perk("ticket")) * marketing_multiplier()


## Mantenimiento de un tipo de coral sano (para la tarjeta de CONSTRUIR).
func coral_upkeep_per_minute(coral_id: String) -> float:
	var att := float(DataLoader.corals()[coral_id]["attraction_per_second"])
	return att * econ("R") * econ("coral_upkeep_ratio")


## Mantenimiento real de un coral colocado (escalado por su salud).
func slot_upkeep_per_minute(slot: Dictionary) -> float:
	if not is_built(slot):
		return 0.0
	return coral_upkeep_per_minute(str(slot["coral"])) * star_multiplier(slot) * health_output(float(slot["health"]))


## Factura por consumo: resource_bill $/min por unidad de Luz, Agua y Electricidad usada.
func resource_bill_per_minute() -> float:
	var used := 0.0
	for res in RESOURCES:
		# PROPUESTA §17: solo se factura lo que se sirve (hasta la capacidad instalada).
		used += minf(resource_used(res), resource_capacity(res))
	return used * econ("resource_bill")


## Sueldos de toda la plantilla por minuto.
func salaries_per_minute() -> float:
	var total := 0.0
	for e: Dictionary in staff:
		total += StaffLogic.employee_salary(e)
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
	return base_group_payment(group_id) * (1.0 + staff_group_bonus() + room_effect("group_payment") + perk("group_payment")) * marketing_multiplier()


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


## Rango máximo disponible ahora: ranks_per_stage x etapa, hasta max_rank (§15, D1).
func upgrade_max_rank(upgrade_id: String) -> int:
	var u: Dictionary = DataLoader.workshop_upgrades()[upgrade_id]
	return mini(int(u["max_rank"]), int(u.get("ranks_per_stage", u["max_rank"])) * stage())


## Precio del rango siguiente = base_price x price_growth ^ rango_actual x factor de etapa.
## -1 si ya está al máximo disponible.
func upgrade_price(upgrade_id: String) -> float:
	var u: Dictionary = DataLoader.workshop_upgrades()[upgrade_id]
	var rank := workshop_rank(upgrade_id)
	if rank >= upgrade_max_rank(upgrade_id):
		return -1.0
	return float(u["base_price"]) * pow(float(u["price_growth"]), rank) * StaffLogic.stage_factor()


func buy_upgrade(upgrade_id: String) -> bool:
	var price := upgrade_price(upgrade_id)
	if price < 0.0 or not spend_money(price):
		return false
	workshop[upgrade_id] = workshop_rank(upgrade_id) + 1
	Events.workshop_changed.emit()
	return true


func group_slots() -> int:
	return int(DataLoader.visitor_settings().get("group_slots", 1)) + int(room_effect("group_slots")) + int(perk("group_slots"))


# --- Ofertas de grupos (§15) -----------------------------------------------------

## Grupos desbloqueados por popularidad.
func unlocked_groups() -> Array:
	var out: Array = []
	for id: String in DataLoader.visitor_groups():
		if popularity >= float(DataLoader.visitor_groups()[id].get("min_popularity", 0)):
			out.append(id)
	return out


## Oferta aleatoria entre los grupos desbloqueados. Evita repetir los que ya están en la
## lista si hay variedad, y si ninguna oferta cabe en el Atractivo actual, elige una que quepa
## (para que el jugador nunca se quede sin nada que aceptar durante los 2 min de espera).
func _random_offer() -> String:
	var pool := unlocked_groups()
	if pool.is_empty():
		return ""
	var fresh := pool.filter(func(id: String) -> bool: return not offers.has(id))
	if not fresh.is_empty():
		pool = fresh
	var cap := attraction_capacity()
	var fits := func(id: String) -> bool: return float(DataLoader.visitor_groups()[id]["required_attraction"]) <= cap
	if not offers.any(fits):
		var fitting := unlocked_groups().filter(fits)
		if not fitting.is_empty():
			pool = fitting
	return str(pool[rng.randi_range(0, pool.size() - 1)])


## Completa la lista hasta offer_count ofertas.
func refill_offers() -> void:
	var count := int(DataLoader.visitor_settings().get("offer_count", 4))
	while offers.size() < count:
		var id := _random_offer()
		if id == "":
			break
		offers.append(id)
	Events.offers_changed.emit()


## Acepta la oferta i: empieza el grupo y la oferta se repone al momento.
func accept_offer(index: int) -> bool:
	if index < 0 or index >= offers.size():
		return false
	if not start_group(str(offers[index])):
		return false
	offers.remove_at(index)
	offers.insert(index, _random_offer())
	Events.offers_changed.emit()
	return true


## Cambia las 4 ofertas. Gratis, pero luego hay que esperar renew_cooldown_seconds.
func renew_offers() -> bool:
	if renew_cooldown > 0.0:
		return false
	offers = []
	refill_offers()
	renew_cooldown = float(DataLoader.visitor_settings().get("renew_cooldown_seconds", 120))
	return true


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
		reefs_out.append({"type": reef["type"], "cell": [cell.x, cell.y], "level": reef.get("level", 1), "slots": (reef["slots"] as Array).duplicate(true)})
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
		"rooms_open": rooms_open,
		"room_levels": room_levels.duplicate(),
		"marketing_level": marketing_level,
		"salary_base": salary_base,
		"total_earned": total_earned,
		"last_stage": last_stage,
		"offers": offers.duplicate(),
		"renew_cooldown": renew_cooldown,
		"workshop_unlocked": workshop_unlocked,
		"workshop_seen": workshop_seen,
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
			var reef := _new_reef(str(r["type"]), Vector2i(int(r["cell"][0]), int(r["cell"][1])), int(r.get("level", 1)))
			var saved_slots: Array = r.get("slots", [])
			for i in mini(saved_slots.size(), (reef["slots"] as Array).size()):
				var s: Dictionary = saved_slots[i]
				if not s.is_empty() and DataLoader.corals().has(str(s.get("coral", ""))):
					reef["slots"][i] = {
						"coral": str(s["coral"]),
						"build_left": float(s.get("build_left", 0)),
						"build_total": float(s.get("build_total", DataLoader.corals()[str(s["coral"])]["build_seconds"])),
						"health": clampf(float(s.get("health", 1.0)), 0.0, 1.0),
						"stars": clampi(int(s.get("stars", 0)), 0, max_coral_stars()),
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
	rooms_open = clampi(int(d.get("rooms_open", 1)), 1, room_count())
	room_levels = []
	var saved_levels: Array = d.get("room_levels", [])
	var max_level := int(DataLoader.room_levels_config().get("max_level", 1))
	for i in rooms_open:
		room_levels.append(clampi(int(saved_levels[i]) if i < saved_levels.size() else 1, 1, max_level))
	marketing_level = maxi(0, int(d.get("marketing_level", 0)))
	salary_base = maxf(StaffLogic.min_salary(), float(d.get("salary_base", 0.0)))
	total_earned = float(d.get("total_earned", 0.0))
	last_stage = int(d.get("last_stage", stage()))
	offers = []
	for id in d.get("offers", []):
		if DataLoader.visitor_groups().has(str(id)):
			offers.append(str(id))
	renew_cooldown = float(d.get("renew_cooldown", 0.0))
	refill_offers()
	workshop_unlocked = bool(d.get("workshop_unlocked", not staff.is_empty()))
	workshop_seen = bool(d.get("workshop_seen", workshop_unlocked))
	candidates = {}
	invalidate_cache()
	fit_equipment_to_platforms()
	_emit_all()
	Events.staff_changed.emit()
	Events.workshop_changed.emit()


## PROPUESTA §19 (también migra guardados): cada equipo debe estar en una plataforma libre de una
## sala abierta. Los que no lo están pasan a la plataforma libre más cercana; si no queda
## ninguna, se venden devolviendo su precio entero. Una Cámara que esté en una plataforma activa
## pasa a la casilla de arena libre más cercana. Devuelve cuántos equipos se han movido o vendido.
func fit_equipment_to_platforms() -> int:
	var changed := 0
	var valid := platform_cells()
	var taken := {}
	var pending: Array[int] = []
	for i in equipment.size():
		var e: Dictionary = equipment[i]
		var rest: bool = DataLoader.equipment_types()[e["type"]]["resource"] == "rest"
		var cell: Vector2i = e["cell"]
		if rest:
			continue
		if cell in valid and not taken.has(cell):
			taken[cell] = true
		else:
			pending.append(i)
	var sold: Array[int] = []
	for i in pending:
		var from: Vector2i = equipment[i]["cell"]
		var best := Vector2i(-1, -1)
		var best_d := INF
		for cell in valid:
			if taken.has(cell):
				continue
			var d := Vector2(cell - from).length()
			if d < best_d:
				best_d = d
				best = cell
		if best.x >= 0:
			equipment[i]["cell"] = best
			taken[best] = true
		else:
			sold.append(i)
		changed += 1
	sold.reverse()
	for i in sold:
		money += float(equipment_data(i)["price"])
		equipment.remove_at(i)
	# Cámaras: fuera de los anexos y de las plataformas ocupadas.
	for i in equipment.size():
		var e: Dictionary = equipment[i]
		if DataLoader.equipment_types()[e["type"]]["resource"] != "rest":
			continue
		if is_cell_free(e["cell"], i):
			continue
		var spot := _nearest_free_sand(e["cell"], i)
		if spot.x >= 0:
			e["cell"] = spot
			changed += 1
	if changed > 0:
		invalidate_cache()
	return changed


func _nearest_free_sand(from: Vector2i, ignore: int) -> Vector2i:
	var size := grid_size()
	for radius in range(1, maxi(size.x, size.y)):
		for dz in range(-radius, radius + 1):
			for dx in range(-radius, radius + 1):
				if maxi(absi(dx), absi(dz)) != radius:
					continue
				var c := from + Vector2i(dx, dz)
				if is_cell_free(c, ignore):
					return c
	return Vector2i(-1, -1)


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
	var cell: Array = room_data(1)["reef_cell"]
	return [_new_reef(DataLoader.room_reef_type(), Vector2i(int(cell[0]), int(cell[1])))]


func _initial_equipment() -> Array:
	var out: Array = []
	for e: Dictionary in DataLoader.initial_equipment():
		out.append({"type": str(e["type"]), "cell": Vector2i(int(e["cell"][0]), int(e["cell"][1])), "health": 1.0})
	return out


func _new_reef(type_id: String, cell: Vector2i, level: int = 1) -> Dictionary:
	var rt: Dictionary = DataLoader.reef_types().get(type_id, {})
	var levels: Array = rt.get("levels", [{"slots": rt.get("slots", 0)}])
	level = clampi(level, 1, levels.size())
	var slots: Array = []
	for i in int(levels[level - 1]["slots"]):
		slots.append({})
	return {"type": type_id, "cell": cell, "level": level, "slots": slots}


func _emit_all() -> void:
	Events.money_changed.emit(money)
	Events.science_changed.emit(science)
	Events.popularity_changed.emit(popularity)
