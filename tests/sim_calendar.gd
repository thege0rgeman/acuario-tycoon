extends Node
## Simulación en días de calendario con un "jugador realista" (ECONOMIA.md §1):
##   4 sesiones al día de 10 min activos (8, 14, 19 y 23 h) en las que juega el bot.
##   Entre sesiones solo hay progreso offline, limitado a 30 min (taquilla + grupos ya activos;
##   los empleados siguen trabajando). El resto del hueco no cuenta (la noche es el más largo).
## Ejecutar:  godot --headless --path . res://tests/sim_calendar.tscn
##   -- --rooms=ruta.json          prueba otras salas (precios y Atractivo mínimo)
##   -- --calibrate=A|B --out=ruta  modo calibración: las salas se abren solas en el día objetivo
##                                  del calendario A o B y se escribe una propuesta de salas.

const Bot = preload("res://tests/bot_player.gd")
const Report = preload("res://tests/sim_report.gd")
const DataLoader = preload("res://scripts/core/data_loader.gd")
const SNAPSHOT_DAYS := [1, 5, 14, 56]
const SESSIONS := [8, 14, 19, 23]       # hora de inicio de cada sesión
const SESSION_SECONDS := 600            # 10 min activos
const OFFLINE_CAP_SECONDS := 1800       # 30 min de progreso offline como máximo
const MAX_DAYS := 70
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
## Calendarios de calibración: sala -> [día, hora de la sesión]
##   A: cumple los días de §1 (esperas finales de ~7 días).
##   B: cumple "ninguna espera de más de 5 días" (la sala 15 llega hacia el día 39).
const SCHEDULES := {
	"A": {2: [1, 8], 3: [1, 14], 4: [1, 19], 5: [1, 23], 6: [2, 19], 7: [3, 19], 8: [4, 23], 9: [8, 19],
		10: [13, 19], 11: [20, 19], 12: [27, 19], 13: [34, 19], 14: [41, 19], 15: [49, 19]},
	"B": {2: [1, 8], 3: [1, 14], 4: [1, 19], 5: [1, 23], 6: [2, 19], 7: [3, 19], 8: [4, 23], 9: [8, 19],
		10: [13, 19], 11: [18, 19], 12: [23, 19], 13: [28, 19], 14: [33, 19], 15: [38, 19]},
}
const SAVE_SHARE := 0.5   # parte del ingreso entre salas que se pide como precio
const ATT_SHARE := 0.8    # parte del Atractivo del día objetivo que se pide como mínimo

var _calibrate := ""
var _out := ""
var _sim_seconds := 0.0  # segundos simulados (activos + offline)
var _calib: Array = []   # [{room, sim_seconds, income, attraction}]


func _ready() -> void:
	SaveSystem.enabled = false
	Economy.paused = true
	var note := Report.apply_overrides()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--calibrate="):
			_calibrate = arg.substr(12)
		elif arg.begins_with("--out="):
			_out = arg.substr(6)
	if _calibrate != "":
		note = "CALIBRACIÓN con el calendario " + _calibrate
		_lock_rooms()
	if note != "":
		print("Modo: " + note)
	var snapshots := {}
	var active_minutes := 0.0
	var opened_active := {}
	var bot := Bot.new()
	bot.setup()
	bot.always_grow = _calibrate != ""
	if _calibrate != "":
		_lock_rooms()  # bot.setup() reinicia la partida, pero no los datos
	_calib.append({"room": 1, "sim_seconds": 0.0, "income": GameState.net_per_minute(), "attraction": 0.0})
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
					if _calibrate != "":
						_calibration_open(day, h)
					bot.decide()
					if not opened.has(GameState.rooms_open):
						opened[GameState.rooms_open] = start + sec
						opened_active[GameState.rooms_open] = active_minutes + sec / 60.0
				Economy.tick_interval = TICK_ACTIVE
				Economy.advance(TICK_ACTIVE)
				_sim_seconds += TICK_ACTIVE
			last_end = start + SESSION_SECONDS
			active_minutes += SESSION_SECONDS / 60.0
			if GameState.rooms_open >= GameState.room_count():
				done = true
				break
		print("[día %d] salas %d · $ %.0f · Atractivo %.0f/s · neto %.0f/min · ★ %.0f · plantilla %d · equipos %d" % [
			day, GameState.rooms_open, GameState.money, GameState.attraction_capacity(), GameState.net_per_minute(),
			GameState.popularity, GameState.staff.size(), GameState.equipment.size()])
		if day in SNAPSHOT_DAYS:
			snapshots[day] = Report.snapshot()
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
			var cal_day := floorf(day)  # día de calendario (día 15 23:00 -> 15)
			ok = "sí" if cal_day >= TARGETS[n][0] and cal_day <= floorf(TARGETS[n][1]) else ("antes" if cal_day < TARGETS[n][0] else "tarde")
		print("%d\t%s\t%.2f\t%.2f d\t%s\t%s" % [n, _when(t), day, gap, _target_text(n), ok])
	if opened_active.has(2):
		print("Sala 2 abierta tras %.0f min de juego activo" % opened_active[2])
	for d: int in SNAPSHOT_DAYS:
		print("Día %d: %s" % [d, snapshots.get(d, "(no llegó)")])
	print("Espera más larga entre salas: %.2f días (hasta la sala %d) · límite %.0f días: %s" % [
		max_gap, max_gap_room, MAX_GAP_DAYS, "cumple" if max_gap <= MAX_GAP_DAYS else "NO cumple"])
	if _calibrate != "":
		_write_proposal()
	get_tree().quit()


func _offline(seconds: float) -> void:
	Economy.tick_interval = TICK_OFFLINE
	Economy.advance(seconds)
	_sim_seconds += seconds


# --- Calibración ------------------------------------------------------------------

## Copia de rooms.json con todas las salas inalcanzables para el bot (las abre el calendario).
func _lock_rooms() -> void:
	var data: Dictionary = DataLoader.load_json(DataLoader.ROOMS).duplicate(true)
	for room: Dictionary in data["rooms"]:
		if not room.has("_orig_price"):
			room["_orig_price"] = room["price"]
			room["_orig_att"] = room["min_attraction"]
		room["price"] = 1e30
		room["min_attraction"] = 0
	DataLoader._cache[DataLoader.ROOMS] = data


func _calibration_open(day: int, hour: int) -> void:
	var n := GameState.next_room()
	if n < 0:
		return
	var when: Array = SCHEDULES[_calibrate].get(n, [999, 0])
	if day < int(when[0]) or (day == int(when[0]) and hour < int(when[1])):
		return
	if n == 2 and _sim_seconds < 480.0:
		return  # la sala 2, hacia el minuto 8 de la primera sesión
	_calib.append({"room": n, "sim_seconds": _sim_seconds, "income": GameState.net_per_minute(), "attraction": GameState.attraction_capacity()})
	var room := GameState.room_data(n)
	room["price"] = 0
	GameState.open_room()
	room["price"] = 1e30


## Propuesta: precio = SAVE_SHARE x ingreso medio entre salas x minutos simulados entre salas;
## Atractivo mínimo = ATT_SHARE x Atractivo en el día objetivo. Redondeo a 2 cifras.
func _write_proposal() -> void:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/rooms.json"))
	data["_fuente"] = "PROPUESTA §17 (calendario %s). Calibrado con tests/sim_calendar.tscn -- --calibrate=%s" % [_calibrate, _calibrate]
	print("")
	print("Propuesta de salas (calendario %s):" % _calibrate)
	print("sala\tprecio actual\tprecio propuesto\tAtractivo actual\tAtractivo propuesto")
	for i in range(1, _calib.size()):
		var prev: Dictionary = _calib[i - 1]
		var cur: Dictionary = _calib[i]
		var minutes := (float(cur["sim_seconds"]) - float(prev["sim_seconds"])) / 60.0
		var income := (maxf(0.0, float(prev["income"])) + maxf(0.0, float(cur["income"]))) / 2.0
		var price := _round2(SAVE_SHARE * income * minutes)
		var att := _round2(ATT_SHARE * float(cur["attraction"]))
		var room: Dictionary = data["rooms"][int(cur["room"]) - 1]
		print("%d\t%s\t%s\t%s\t%s" % [cur["room"], _fmt(float(room["price"])), _fmt(price), _fmt(float(room["min_attraction"])), _fmt(att)])
		room["price"] = price
		room["min_attraction"] = att
	if _out != "":
		var f := FileAccess.open(_out, FileAccess.WRITE)
		f.store_string(JSON.stringify(data, "\t"))
		f.close()
		print("Escrito en " + _out)


static func _round2(v: float) -> float:
	if v <= 0.0:
		return 0.0
	var mag := pow(10.0, floor(log(v) / log(10.0)) - 1.0)
	return round(v / mag) * mag


static func _fmt(v: float) -> String:
	if v >= 1e9:
		return "%.1f B" % (v / 1e9)
	if v >= 1e6:
		return "%.1f M" % (v / 1e6)
	if v >= 1e3:
		return "%.1f K" % (v / 1e3)
	return "%.0f" % v


func _when(t: float) -> String:
	var day := int(t / 86400.0) + 1
	var rem := int(t) % 86400
	return "día %d %02d:%02d" % [day, rem / 3600, (rem % 3600) / 60]


func _target_text(n: int) -> String:
	return str(TARGETS[n][2]) if TARGETS.has(n) else ""
