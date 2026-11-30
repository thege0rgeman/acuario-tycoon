extends RefCounted
## Simulación de escenarios de juego sobre la lógica real (GameState + Economy).
## Usado por el test permanente y por tests/sim_scenarios.tscn (tabla minuto a minuto).
##
## Todos empiezan con 2 corales blandos ya construidos y los equipos iniciales.
##   "a": sin hacer nada (ni grupos ni mantenimiento).
##   "b": acepta Escolares en cuanto hay ranura y hace mantenimiento cuando salta la alerta.
##   "c": acepta Escolares en cuanto hay ranura, pero nunca hace mantenimiento.

const SCENARIOS := {
	"a": "sin hacer nada",
	"b": "Escolares sin parar + mantenimiento",
	"c": "Escolares sin parar, sin mantenimiento",
}


## Devuelve el dinero al empezar y al final de cada minuto: [m0, m1, ..., m_minutes].
static func run(scenario: String, minutes: int) -> Array[float]:
	GameState.reset()
	GameState.place_coral(0, 0, "blando")
	GameState.place_coral(0, 1, "blando")
	for i in 2:
		GameState.reefs[0]["slots"][i]["build_left"] = 0.0
	var history: Array[float] = [GameState.money]
	var accept := scenario == "b" or scenario == "c"
	var maintain := scenario == "b"
	for minute in minutes:
		for second in 60:
			if accept and GameState.active_groups.is_empty() and GameState.group_lock_reason("escolares") == "":
				GameState.start_group("escolares")
			if maintain:
				_maintain_all()
			Economy.advance(1.0)
		history.append(GameState.money)
	return history


static func _maintain_all() -> void:
	for r in GameState.reefs.size():
		for s in (GameState.reefs[r]["slots"] as Array).size():
			var slot := GameState.get_slot(r, s)
			if GameState.is_built(slot) and GameState.needs_care(float(slot["health"])):
				GameState.maintain_coral(r, s)
	for i in GameState.equipment.size():
		if GameState.needs_care(float(GameState.equipment[i]["health"])):
			GameState.maintain_equipment(i)
