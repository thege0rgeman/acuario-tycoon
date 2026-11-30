extends RefCounted
## Simulación de escenarios de juego sobre la lógica real (GameState + Economy + empleados).
## Usado por el test permanente y por tests/sim_scenarios.tscn (tabla minuto a minuto).
##
## Todos empiezan con 2 corales blandos ya construidos y los equipos iniciales.
##   "a": sin hacer nada (ni grupos ni mantenimiento).
##   "b": acepta Escolares en cuanto hay ranura y hace mantenimiento cuando salta la alerta.
##   "c": acepta Escolares en cuanto hay ranura, pero nunca hace mantenimiento.
##   "d": como "c" hasta el minuto 30; entonces contrata 1 buzo y 1 técnico (rango 1, sin rasgo)
##        y sigue sin mantenimiento a mano (ECONOMIA.md §14).

const StaffLogic = preload("res://scripts/core/staff_logic.gd")

const SCENARIOS := {
	"a": "sin hacer nada",
	"b": "Escolares sin parar + mantenimiento",
	"c": "Escolares sin parar, sin mantenimiento",
}
const HIRE_MINUTE := 30


## Devuelve el dinero al empezar y al final de cada minuto: [m0, m1, ..., m_minutes].
static func run(scenario: String, minutes: int) -> Array[float]:
	_setup()
	var history: Array[float] = [GameState.money]
	for minute in minutes:
		if scenario == "d" and minute == HIRE_MINUTE:
			hire_basic_team()
		var accept := scenario != "a"
		_play_minute(accept, scenario == "b")
		history.append(GameState.money)
	return history


## Contrata 1 buzo y 1 técnico de rango 1 sin rasgo (paga el coste de contratación).
static func hire_basic_team() -> bool:
	var ok := StaffLogic.hire(StaffLogic.make_candidate("buzo", 1, ""))
	ok = StaffLogic.hire(StaffLogic.make_candidate("tecnico", 1, "")) and ok
	return ok


## Primer minuto (desde HIRE_MINUTE) en que (d) tiene más dinero que (c); -1 si no ocurre.
static func payback_minute(d: Array[float], c: Array[float]) -> int:
	for m in range(HIRE_MINUTE + 1, mini(d.size(), c.size())):
		if d[m] > c[m]:
			return m - HIRE_MINUTE
	return -1


static func _setup() -> void:
	GameState.reset()
	GameState.place_coral(0, 0, "blando")
	GameState.place_coral(0, 1, "blando")
	for i in 2:
		GameState.reefs[0]["slots"][i]["build_left"] = 0.0


static func _play_minute(accept: bool, maintain: bool) -> void:
	for second in 60:
		if accept and GameState.active_groups.is_empty() and GameState.group_lock_reason("escolares") == "":
			GameState.start_group("escolares")
		if maintain:
			_maintain_all()
		Economy.advance(1.0)


static func _maintain_all() -> void:
	for r in GameState.reefs.size():
		for s in (GameState.reefs[r]["slots"] as Array).size():
			var slot := GameState.get_slot(r, s)
			if GameState.is_built(slot) and GameState.needs_care(float(slot["health"])):
				GameState.maintain_coral(r, s)
	for i in GameState.equipment.size():
		if GameState.needs_care(float(GameState.equipment[i]["health"])):
			GameState.maintain_equipment(i)
