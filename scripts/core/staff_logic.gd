extends RefCounted
## Empleados: contratación, tareas de mantenimiento, movimiento, oxígeno y descanso.
## Lógica pura sobre GameState.staff (sin nodos de escena). Valores: data/staff.json, ECONOMIA.md §7 y §14.
## Uso: const StaffLogic = preload("res://scripts/core/staff_logic.gd")
##
## Estados de un empleado:
##   "idle"     libre, sin tareas
##   "walking"  va hacia su tarea
##   "working"  hace mantenimiento
##   "guiding"  (Guía) acompaña a un grupo
##   "to_rest"  va a la Cámara de descompresión
##   "resting"  recupera oxígeno

const DataLoader = preload("res://scripts/core/data_loader.gd")

const STATE_NAMES := {
	"idle": "Libre", "walking": "De camino", "working": "Trabajando", "guiding": "Con un grupo",
	"to_rest": "Va a descansar", "resting": "Descansando",
}

static var rng := RandomNumberGenerator.new()


static func settings() -> Dictionary:
	return DataLoader.staff_settings()


static func _s(key: String) -> float:
	return float(settings().get(key, 0.0))


# --- Sueldo y contratación ------------------------------------------------------

## Etapa económica = tier de coral más alto desbloqueado (§7, §15).
static func current_stage() -> int:
	return GameState.stage()


## Sueldo de la etapa actual / sueldo de la etapa 1 (x1, x4,8, x24...). Escala el taller.
static func stage_factor() -> float:
	var stages: Array = settings().get("stage_salaries", [25])
	var base := float(stages[0])
	var now := float(stages[clampi(current_stage() - 1, 0, stages.size() - 1)])
	return now / base if base > 0.0 else 1.0


## PROPUESTA §18: sueldo base (rango 1) = salary_income_share x ingreso bruto medio de la
## última hora (media móvil), nunca por debajo de min_salary. Sin saltos por etapa.
static func min_salary() -> float:
	return _s("min_salary") if settings().has("min_salary") else 25.0


## Acerca poco a poco el sueldo base al objetivo (lo llama Economy cada tick).
static func update_salary_base(dt: float) -> void:
	if not settings().has("salary_income_share"):
		return
	var target := maxf(min_salary(), _s("salary_income_share") * GameState.gross_income_per_minute())
	var k := clampf(dt / maxf(1.0, _s("salary_average_seconds")), 0.0, 1.0)
	GameState.salary_base = maxf(min_salary(), GameState.salary_base + (target - GameState.salary_base) * k)


static func base_salary() -> float:
	if settings().has("salary_income_share"):
		return maxf(min_salary(), GameState.salary_base)
	var stages: Array = settings().get("stage_salaries", [25])
	return float(stages[clampi(current_stage() - 1, 0, stages.size() - 1)])


## Sueldo actual de un empleado: se recalcula con el sueldo base.
static func employee_salary(e: Dictionary) -> float:
	return salary_for(str(e["role"]), int(e["rank"]), str(e.get("trait", "")))


static func salary_for(role_id: String, rank: int, trait_id: String) -> float:
	var base := base_salary() * (1.0 - GameState.perk("salary"))
	var role: Dictionary = DataLoader.staff_roles()[role_id]
	var tr: Dictionary = DataLoader.staff_traits().get(trait_id, {})
	return base * float(role.get("salary_multiplier", 1.0)) \
		* pow(_s("rank_salary_multiplier"), rank - 1) * (1.0 + float(tr.get("salary", 0.0)))


static func hire_cost(candidate: Dictionary) -> float:
	return salary_for(str(candidate["role"]), int(candidate["rank"]), str(candidate["trait"])) * _s("hire_cost_salary_multiplier")


## Crea un candidato. rank <= 0 y trait_id == "?" -> aleatorios.
static func make_candidate(role_id: String, rank: int = 0, trait_id: String = "?") -> Dictionary:
	if rank <= 0:
		rank = _weighted_index(settings().get("rank_weights", [1])) + 1
	if trait_id == "?":
		var weights: Array = []
		var ids: Array = DataLoader.staff_traits().keys()
		for id: String in ids:
			weights.append(float(DataLoader.staff_traits()[id].get("weight", 1)))
		trait_id = str(ids[_weighted_index(weights)])
	var names := DataLoader.staff_names()
	var first: Array = names["first"]
	var last: Array = names["last"]
	var full_name := "%s %s" % [first[rng.randi_range(0, first.size() - 1)], last[rng.randi_range(0, last.size() - 1)]]
	return {"name": full_name, "role": role_id, "rank": rank, "trait": trait_id, "salary": salary_for(role_id, rank, trait_id)}


static func get_candidates(role_id: String) -> Array:
	if not GameState.candidates.has(role_id):
		refresh_candidates(role_id)
	return GameState.candidates[role_id]


static func refresh_candidates(role_id: String) -> void:
	var list: Array = []
	for i in int(_s("candidates_per_role")):
		list.append(make_candidate(role_id))
	GameState.candidates[role_id] = list
	Events.staff_changed.emit()


## Contrata un candidato (cobra 30 x sueldo). Lo quita de la lista y pone otro en su lugar.
static func hire(candidate: Dictionary) -> bool:
	if not GameState.spend_money(hire_cost(candidate)):
		return false
	var spawn: Array = settings().get("spawn_cell", [0, 0])
	var e := {
		"id": GameState.next_staff_id, "name": candidate["name"], "role": candidate["role"],
		"rank": int(candidate["rank"]), "trait": candidate["trait"], "salary": float(candidate["salary"]),
		"pos": Vector2(float(spawn[0]), float(spawn[1])), "oxygen": 1.0,
		"state": "idle", "queue": [], "work_left": 0.0, "rest_spot": Vector2.ZERO,
	}
	GameState.next_staff_id += 1
	GameState.staff.append(e)
	var role_id := str(candidate["role"])
	if GameState.candidates.has(role_id):
		var list: Array = GameState.candidates[role_id]
		var i := list.find(candidate)
		if i >= 0:
			list[i] = make_candidate(role_id)
	Events.staff_changed.emit()
	return true


## Despedir es gratis; el empleado deja sus tareas.
static func fire(employee_id: int) -> bool:
	for i in GameState.staff.size():
		if int(GameState.staff[i]["id"]) == employee_id:
			GameState.staff.remove_at(i)
			Events.staff_changed.emit()
			return true
	return false


static func _weighted_index(weights: Array) -> int:
	var total := 0.0
	for w in weights:
		total += float(w)
	var r := rng.randf() * total
	for i in weights.size():
		r -= float(weights[i])
		if r < 0.0:
			return i
	return weights.size() - 1


# --- Estadísticas de un empleado -----------------------------------------------

static func trait_of(e: Dictionary) -> Dictionary:
	return DataLoader.staff_traits().get(str(e.get("trait", "")), {})


## Velocidad general: +15 % por rango y rasgos (Pulmones de acero, Despistado).
static func speed(e: Dictionary) -> float:
	return (1.0 + _s("rank_speed_bonus") * (int(e["rank"]) - 1)) * (1.0 + float(trait_of(e).get("speed", 0.0)))


static func walk_speed(e: Dictionary) -> float:
	return _s("walk_cells_per_second") * speed(e) * maxf(0.1, 1.0 + GameState.workshop_effect("walk_speed"))


static func work_seconds(e: Dictionary) -> float:
	return _s("work_seconds") / speed(e) \
		* maxf(0.1, 1.0 + GameState.workshop_effect("work_time")) \
		* maxf(0.1, 1.0 + float(trait_of(e).get("work_time", 0.0)))


static func care_threshold(e: Dictionary) -> float:
	return float(trait_of(e).get("care_threshold", _s("care_threshold")))


## Qué atiende: "coral", "equipment" o "groups". Polivalente: corales y equipos.
static func targets(e: Dictionary) -> Array:
	if bool(trait_of(e).get("all_targets", false)):
		return ["coral", "equipment"]
	return DataLoader.staff_roles()[e["role"]].get("targets", [])


static func oxygen_drain_per_second(e: Dictionary) -> float:
	var minutes := _s("oxygen_minutes") * (1.0 + float(trait_of(e).get("oxygen_duration", 0.0)))
	return 1.0 / maxf(1.0, minutes * 60.0)


static func rest_per_second(e: Dictionary, in_chamber: bool) -> float:
	var minutes := _s("rest_minutes_chamber") if in_chamber else _s("rest_minutes_no_chamber")
	var mult := 1.0 + float(trait_of(e).get("rest_speed", 0.0))
	if in_chamber:
		mult *= 1.0 + GameState.workshop_effect("rest_speed")
	return mult / maxf(1.0, minutes * 60.0)


# --- Tareas ---------------------------------------------------------------------

## Tarea: { "kind": "coral", "reef": r, "slot": s } o { "kind": "equipment", "index": i }.
static func task_key(task: Dictionary) -> String:
	if task["kind"] == "coral":
		return "c:%d:%d" % [task["reef"], task["slot"]]
	return "e:%d" % task["index"]


static func task_health(task: Dictionary) -> float:
	if task["kind"] == "coral":
		var slot := GameState.get_slot(int(task["reef"]), int(task["slot"]))
		return float(slot["health"]) if GameState.is_built(slot) else 1.0
	var i := int(task["index"])
	return float(GameState.equipment[i]["health"]) if i < GameState.equipment.size() else 1.0


## Punto (en casillas) donde se pone el empleado para trabajar: junto al objeto.
static func task_spot(task: Dictionary) -> Vector2:
	if task["kind"] == "coral":
		return GameState.slot_position(int(task["reef"]), int(task["slot"])) + Vector2(0.0, 0.45)
	var c: Vector2i = GameState.equipment[int(task["index"])]["cell"]
	return Vector2(c.x, c.y) + Vector2(0.0, 0.45)


static func task_name(task: Dictionary) -> String:
	if task["kind"] == "coral":
		var slot := GameState.get_slot(int(task["reef"]), int(task["slot"]))
		var coral_name := str(DataLoader.corals()[slot["coral"]]["name"]) if not slot.is_empty() else "Coral"
		return "%s (ranura %d)" % [coral_name, int(task["slot"]) + 1]
	return str(GameState.equipment_data(int(task["index"]))["name"])


## Tareas pendientes (salud por debajo del umbral) que este empleado puede atender.
static func _open_tasks(e: Dictionary, assigned: Dictionary) -> Array:
	var out: Array = []
	var threshold := care_threshold(e)
	var kinds := targets(e)
	if "coral" in kinds:
		for r in GameState.reefs.size():
			for s in (GameState.reefs[r]["slots"] as Array).size():
				var t := {"kind": "coral", "reef": r, "slot": s}
				if not assigned.has(task_key(t)) and task_health(t) < threshold:
					out.append(t)
	if "equipment" in kinds:
		for i in GameState.equipment.size():
			var t := {"kind": "equipment", "index": i}
			if not assigned.has(task_key(t)) and task_health(t) < threshold:
				out.append(t)
	return out


## Llena la cola con las tareas libres más cercanas, encadenando desde la última.
static func _fill_queue(e: Dictionary, assigned: Dictionary) -> void:
	var queue: Array = e["queue"]
	var from: Vector2 = e["pos"] if queue.is_empty() else task_spot(queue[-1])
	var open := _open_tasks(e, assigned)
	while queue.size() < int(_s("queue_size")) and not open.is_empty():
		var best := 0
		for i in open.size():
			if from.distance_to(task_spot(open[i])) < from.distance_to(task_spot(open[best])):
				best = i
		var t: Dictionary = open[best]
		open.remove_at(best)
		queue.append(t)
		assigned[task_key(t)] = true
		from = task_spot(t)


# --- Simulación -----------------------------------------------------------------

static func tick(dt: float) -> void:
	var assigned := {}
	for e: Dictionary in GameState.staff:
		for t: Dictionary in e["queue"]:
			assigned[task_key(t)] = true
	for e: Dictionary in GameState.staff:
		_tick_employee(e, dt, assigned)


static func _tick_employee(e: Dictionary, dt: float, assigned: Dictionary) -> void:
	match str(e["state"]):
		"resting":
			var in_chamber: bool = e.get("in_chamber", false)
			e["oxygen"] = minf(1.0, float(e["oxygen"]) + rest_per_second(e, in_chamber) * dt)
			if float(e["oxygen"]) >= 1.0:
				e["state"] = "idle"
			return
		"to_rest":
			if _walk(e, e["rest_spot"], dt):
				e["state"] = "resting"
			return

	if "groups" in targets(e):
		_tick_guide(e, dt)
		return

	# Quita de la cola lo que ya está sano (p. ej. mantenimiento a mano), salvo la tarea en curso.
	var queue: Array = e["queue"]
	for i in range(queue.size() - 1, -1, -1):
		var in_progress: bool = i == 0 and e["state"] == "working"
		if not in_progress and task_health(queue[i]) >= care_threshold(e):
			assigned.erase(task_key(queue[i]))
			queue.remove_at(i)
			if i == 0:
				e["work_left"] = 0.0

	var low_oxygen := float(e["oxygen"]) <= _s("rest_at_oxygen")
	if low_oxygen and e["state"] != "working":
		for t: Dictionary in queue:
			assigned.erase(task_key(t))
		queue.clear()
		_go_rest(e)
		return
	if queue.is_empty():
		_fill_queue(e, assigned)
	if queue.is_empty():
		e["state"] = "idle"
		return

	var task: Dictionary = queue[0]
	e["oxygen"] = maxf(0.0, float(e["oxygen"]) - oxygen_drain_per_second(e) * dt)
	if e["state"] != "working":
		if _walk(e, task_spot(task), dt):
			e["state"] = "working"
			e["work_left"] = work_seconds(e)
		else:
			e["state"] = "walking"
		return
	e["work_left"] = float(e["work_left"]) - dt
	if float(e["work_left"]) <= 0.0:
		_finish_task(task)
		GameState.invalidate_cache()
		assigned.erase(task_key(task))
		queue.remove_at(0)
		e["state"] = "idle"
		e["work_left"] = 0.0


## Mantenimiento hecho por un empleado: gratis (solo cuesta el sueldo, §14).
static func _finish_task(task: Dictionary) -> void:
	if task["kind"] == "coral":
		var slot := GameState.get_slot(int(task["reef"]), int(task["slot"]))
		if GameState.is_built(slot):
			slot["health"] = 1.0
	else:
		GameState.equipment[int(task["index"])]["health"] = 1.0
	Events.maintenance_done.emit()


static func _tick_guide(e: Dictionary, dt: float) -> void:
	if GameState.active_groups.is_empty():
		e["state"] = "idle"
		return
	e["state"] = "guiding"
	e["oxygen"] = maxf(0.0, float(e["oxygen"]) - oxygen_drain_per_second(e) * dt)
	if float(e["oxygen"]) <= _s("rest_at_oxygen"):
		_go_rest(e)


## Va a la Cámara más cercana; si no hay, descansa donde está (más despacio).
static func _go_rest(e: Dictionary) -> void:
	var chambers := GameState.chamber_cells()
	if chambers.is_empty():
		e["in_chamber"] = false
		e["state"] = "resting"
		return
	var pos: Vector2 = e["pos"]
	var best: Vector2 = Vector2(chambers[0].x, chambers[0].y)
	for c in chambers:
		var v := Vector2(c.x, c.y)
		if pos.distance_to(v) < pos.distance_to(best):
			best = v
	e["rest_spot"] = best + Vector2(0.0, 0.45)
	e["in_chamber"] = true
	e["state"] = "to_rest"


## Avanza hacia `target` en línea recta. Devuelve true al llegar.
static func _walk(e: Dictionary, target: Vector2, dt: float) -> bool:
	var pos: Vector2 = e["pos"]
	var step := walk_speed(e) * dt
	if pos.distance_to(target) <= step:
		e["pos"] = target
		return true
	e["pos"] = pos.move_toward(target, step)
	return false
