extends Node
## Imprime la evolución del dinero minuto a minuto en los escenarios de economy_scenarios.gd.
## Ejecutar:  godot --headless --path . res://tests/sim_scenarios.tscn

const Scenarios = preload("res://tests/economy_scenarios.gd")
const MINUTES := 30


func _ready() -> void:
	SaveSystem.enabled = false
	Economy.paused = true
	var results := {}
	for key: String in Scenarios.SCENARIOS:
		results[key] = Scenarios.run(key, MINUTES)
	var header := "min"
	for key: String in Scenarios.SCENARIOS:
		header += "\t(%s)" % key
	print(header)
	for m in MINUTES + 1:
		var line := str(m)
		for key: String in Scenarios.SCENARIOS:
			line += "\t%.1f" % float(results[key][m])
		print(line)
	for key: String in Scenarios.SCENARIOS:
		print("(%s) %s: %.1f -> %.1f" % [key, Scenarios.SCENARIOS[key], results[key][0], results[key][MINUTES]])
	# Flujo continuo (sin contar el pago final) durante una visita de Escolares con 2 corales sanos.
	Scenarios.run("a", 0)
	print("Flujo continuo sin grupo: %+.2f $/min" % GameState.cashflow_per_minute())
	GameState.start_group("escolares")
	print("Flujo continuo durante Escolares: %+.2f $/min (+ %.0f $ al terminar)" % [GameState.cashflow_per_minute(), GameState.group_payment("escolares")])
	get_tree().quit()
