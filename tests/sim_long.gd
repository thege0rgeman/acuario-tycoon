extends Node
## Simulación larga: el jugador-bot juega hasta abrir las 15 salas (o MAX_HOURS).
## Ejecutar:  godot --headless --path . res://tests/sim_long.tscn
## Para ir rápido usa ticks de 1 s (las reglas son las mismas que con 0,25 s).

const Bot = preload("res://tests/bot_player.gd")
const Report = preload("res://tests/sim_report.gd")
const MAX_HOURS := 80
const TICK := 1.0
## Referencia: objetivos ANTERIORES de ECONOMIA.md §1 (buen jugador, horas activas), en minutos.
## Los objetivos actuales son de calendario: ver tests/sim_calendar.tscn.
const TARGETS := {2: 15, 5: 150, 10: 810, 15: 2340}


func _ready() -> void:
	SaveSystem.enabled = false
	Economy.paused = true
	Economy.tick_interval = TICK
	var note := Report.apply_overrides()
	if note != "":
		print("Propuesta: " + note)
	var bot := Bot.new()
	bot.setup()
	var opened := {1: 0.0}
	var t0 := Time.get_ticks_msec()
	var seconds := 0
	var last_hour := -1
	while GameState.rooms_open < GameState.room_count() and seconds < MAX_HOURS * 3600:
		if seconds % Bot.DECISION_SECONDS == 0:
			bot.decide()
			if not opened.has(GameState.rooms_open):
				opened[GameState.rooms_open] = seconds / 60.0
		Economy.advance(TICK)
		seconds += int(TICK)
		var hour := seconds / 3600
		if hour != last_hour:
			last_hour = hour
			print("[%d h] salas %d · $ %.0f · Atractivo %.0f/s · ★ %.0f" % [
				hour, GameState.rooms_open, GameState.money, GameState.attraction_capacity(), GameState.popularity])
			if hour % 5 == 0:
				print("      " + Report.snapshot())
	print("")
	print("Simulación: %.0f s reales para %.1f h de juego" % [(Time.get_ticks_msec() - t0) / 1000.0, seconds / 3600.0])
	print("sala\tminuto\thoras\tobjetivo §1\tdesviación")
	for n in range(2, GameState.room_count() + 1):
		if not opened.has(n):
			print("%d\t—\t—\t%s\tno abierta en %d h" % [n, _target_text(n), MAX_HOURS])
			continue
		var m: float = opened[n]
		var dev := ""
		if TARGETS.has(n):
			dev = "%+.0f %%" % ((m - float(TARGETS[n])) / float(TARGETS[n]) * 100.0)
		print("%d\t%.0f\t%.1f\t%s\t%s" % [n, m, m / 60.0, _target_text(n), dev])
	get_tree().quit()


func _target_text(n: int) -> String:
	return "%d min (%.1f h)" % [TARGETS[n], TARGETS[n] / 60.0] if TARGETS.has(n) else ""


func _coral_summary() -> String:
	var counts := {}
	for reef: Dictionary in GameState.reefs:
		for slot: Dictionary in reef["slots"]:
			if not slot.is_empty():
				var t := int(GameState.DataLoader.corals()[slot["coral"]]["tier"])
				counts[t] = int(counts.get(t, 0)) + 1
	var parts: Array[String] = []
	for t in range(1, 7):
		if counts.has(t):
			parts.append("T%d×%d" % [t, counts[t]])
	return "corales " + " ".join(parts) + " · equipos %d" % GameState.equipment.size()
