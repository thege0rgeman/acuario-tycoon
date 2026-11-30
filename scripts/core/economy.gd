extends Node
## Tick fijo de simulación (producción/consumo), independiente de los FPS.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const StaffLogic = preload("res://scripts/core/staff_logic.gd")
const MAX_FRAME_DELTA := 1.0  # evita una avalancha de ticks tras un tirón

var tick_interval: float = 0.25
var tick_count: int = 0
var paused: bool = false
var _accumulator: float = 0.0


func _ready() -> void:
	var sim: Dictionary = DataLoader.config().get("simulation", {})
	tick_interval = 1.0 / maxf(1.0, float(sim.get("ticks_per_second", 4)))


func _process(delta: float) -> void:
	if paused:
		return
	advance(minf(delta, MAX_FRAME_DELTA))


## Acumula tiempo y ejecuta tantos ticks fijos como quepan. Devuelve cuántos.
func advance(seconds: float) -> int:
	_accumulator += seconds
	var ticks := 0
	while _accumulator >= tick_interval:
		_accumulator -= tick_interval
		_simulate_tick(tick_interval)
		ticks += 1
	return ticks


func _simulate_tick(dt: float) -> void:
	tick_count += 1
	_update_corals(dt)
	_update_health(dt)
	StaffLogic.tick(dt)
	GameState.begin_cache()
	_update_groups(dt)
	_apply_cashflow(dt)
	StaffLogic.update_salary_base(dt)
	GameState.end_cache()
	if GameState.renew_cooldown > 0.0:
		GameState.renew_cooldown = maxf(0.0, GameState.renew_cooldown - dt)
	GameState.check_workshop_unlock()
	Events.sim_tick.emit(dt)


## Avanza la construcción de los corales.
func _update_corals(dt: float) -> void:
	for r in GameState.reefs.size():
		var slots: Array = GameState.reefs[r]["slots"]
		for s in slots.size():
			var slot: Dictionary = slots[s]
			if slot.is_empty() or float(slot["build_left"]) <= 0.0:
				continue
			slot["build_left"] = maxf(0.0, float(slot["build_left"]) - dt)
			if float(slot["build_left"]) <= 0.0:
				Events.coral_built.emit(r, s)


## Desgaste: la salud baja de 1 a 0 en decay_minutes (docs/ECONOMIA.md §3), pero nunca
## por debajo de health_floor (suelo permanente, §3).
func _update_health(dt: float) -> void:
	dt *= maxf(0.0, 1.0 + GameState.workshop_effect("decay"))  # Mantenimiento preventivo
	var corals := DataLoader.corals()
	for reef: Dictionary in GameState.reefs:
		for slot: Dictionary in reef["slots"]:
			if GameState.is_built(slot):
				slot["health"] = _decay(float(slot["health"]), float(corals[slot["coral"]].get("decay_minutes", 0)), dt)
	var types := DataLoader.equipment_types()
	for e: Dictionary in GameState.equipment:
		e["health"] = _decay(float(e["health"]), float(types[e["type"]].get("decay_minutes", 0)), dt)


func _decay(health: float, minutes: float, dt: float) -> float:
	if minutes <= 0.0:
		return health
	var floor_health := GameState.econ("health_floor")
	if health <= floor_health:
		return health
	return maxf(floor_health, health - dt / (minutes * 60.0))


## Avanza las visitas. Si falta Atractivo, avanzan más despacio (no se paran de golpe).
func _update_groups(dt: float) -> void:
	var factor := GameState.group_speed_factor()
	var groups_data := DataLoader.visitor_groups()
	for i in range(GameState.active_groups.size() - 1, -1, -1):
		var g: Dictionary = GameState.active_groups[i]
		var data: Dictionary = groups_data[g["type"]]
		g["elapsed"] = float(g["elapsed"]) + dt * factor
		if float(g["elapsed"]) >= float(data["duration_seconds"]):
			GameState.active_groups.remove_at(i)
			GameState.invalidate_cache()
			var payment := GameState.group_payment(str(g["type"]))
			GameState.add_money(payment)
			GameState.add_science(float(data.get("science", 0)))
			GameState.add_popularity(float(data.get("popularity", 0)))
			Events.group_finished.emit(str(g["type"]), payment)


## Flujo continuo: taquilla menos gastos. Los gastos nunca bajan el dinero de money_floor.
func _apply_cashflow(dt: float) -> void:
	var delta := GameState.cashflow_per_minute() / 60.0 * dt
	if delta < 0.0:
		var floor_money := GameState.econ("money_floor")
		delta = maxf(delta, minf(0.0, floor_money - GameState.money))
	if delta != 0.0:
		GameState.add_money(delta)
