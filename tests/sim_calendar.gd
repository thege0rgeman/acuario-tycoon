extends Node
## Simulación en días de calendario con un "jugador realista" (ECONOMIA.md §1):
##   4 sesiones al día de 10 min activos (8, 14, 19 y 23 h) en las que juega el bot.
##   Entre sesiones solo hay progreso offline, limitado a 30 min (taquilla + grupos ya activos;
##   los empleados siguen trabajando). El resto del hueco no cuenta (la noche es el más largo).
## Ejecutar:  godot --headless --path . res://tests/sim_calendar.tscn

const Bot = preload("res://tests/bot_player.gd")
const SESSIONS := [8, 14, 19, 23]       # hora de inicio de cada sesión
const SESSION_SECONDS := 600            # 10 min activos
const OFFLINE_CAP_SECONDS := 1800       # 30 min de progreso offline como máximo
const MAX_DAYS := 120
const TICK_ACTIVE := 1.0
const TICK_OFFLINE := 5.0
const MAX_GAP_DAYS := 5.0
## Objetivos de calendario (§1): sala -> [día mínimo, día máximo, texto]
const TARGETS := {
	2: [1.0, 1.0, "1ª sesión (~15 min)"],
	5: [1.0, 1.99, "día 1"],
	8: [4.0, 5.99, "día 4-5"],
	10: [12.0, 14.99, "día 12-14"],
	12: [21.0, 28.99, "día 21-28"],
	15: [49.0, 56.99, "día 49-56"],
}


func _ready() -> void:
	SaveSystem.enabled = false
	Economy.paused = true
	var bot := Bot.new()
	bot.setup()
	var opened := {1: 8.0 * 3600.0}  # sala -> segundo real (desde las 0:00 del día 1)
	var t0 := Time.get_ticks_msec()
	var last_end := -1.0
	var done := false
	for day in range(1, MAX_DAYS + 1):
		for h: int in SESSIONS:
			var start := (day - 1) * 86400.0 + h * 3600.0
			if last_end >= 0.0:
				_offline(minf(start - last_end, OFFLINE_CAP_SECONDS))
			for sec in SESSION_SECONDS:
				if sec % Bot.DECISION_SECONDS == 0:
					bot.decide()
					if not opened.has(GameState.rooms_open):
						opened[GameState.rooms_open] = start + sec
				Economy.tick_interval = TICK_ACTIVE
				Economy.advance(TICK_ACTIVE)
			last_end = start + SESSION_SECONDS
			if GameState.rooms_open >= GameState.room_count():
				done = true
				break
		print("[día %d] salas %d · $ %.0f · Atractivo %.0f/s · ★ %.0f · plantilla %d · equipos %d" % [
			day, GameState.rooms_open, GameState.money, GameState.attraction_capacity(),
			GameState.popularity, GameState.staff.size(), GameState.equipment.size()])
		if done:
			break

	print("")
	print("Simulación: %.0f s reales" % ((Time.get_ticks_msec() - t0) / 1000.0))
	print("sala\tcuándo\t\tdía\tespera\tobjetivo\t¿cumple?")
	var prev := float(opened[1])
	var max_gap := 0.0
	var max_gap_room := 0
	for n in range(2, GameState.room_count() + 1):
		if not opened.has(n):
			print("%d\t—\t\t—\t—\t%s\tno abierta en %d días" % [n, _target_text(n), MAX_DAYS])
			continue
		var t: float = opened[n]
		var day := t / 86400.0 + 1.0
		var gap := (t - prev) / 86400.0
		if gap > max_gap:
			max_gap = gap
			max_gap_room = n
		prev = t
		var ok := ""
		if TARGETS.has(n):
			ok = "sí" if day >= TARGETS[n][0] and day < TARGETS[n][1] + 1.0 else ("antes" if day < TARGETS[n][0] else "tarde")
		print("%d\t%s\t%.2f\t%.2f d\t%s\t%s" % [n, _when(t), day, gap, _target_text(n), ok])
	print("Espera más larga entre salas: %.2f días (hasta la sala %d) · límite %.0f días: %s" % [
		max_gap, max_gap_room, MAX_GAP_DAYS, "cumple" if max_gap <= MAX_GAP_DAYS else "NO cumple"])
	get_tree().quit()


func _offline(seconds: float) -> void:
	Economy.tick_interval = TICK_OFFLINE
	Economy.advance(seconds)


func _when(t: float) -> String:
	var day := int(t / 86400.0) + 1
	var rem := int(t) % 86400
	return "día %d %02d:%02d" % [day, rem / 3600, (rem % 3600) / 60]


func _target_text(n: int) -> String:
	return str(TARGETS[n][2]) if TARGETS.has(n) else ""
