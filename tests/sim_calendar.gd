extends Node
## Simulación en días de calendario con un "jugador realista" (ECONOMIA.md §1):
##   4 sesiones al día de 10 min activos (8, 14, 19 y 23 h) en las que juega el bot.
##   Entre sesiones solo hay progreso offline (taquilla + grupos ya activos; los empleados
##   siguen trabajando). El resto del hueco no cuenta (la noche es el más largo).
##   Límite offline (PROPUESTA §18, lo dará la investigación en la Fase 4b): 30 min, 1 h desde
##   la sala 6 y 2 h desde la sala 10, más las horas de las perlas de prestigio.
## Ejecutar:  godot --headless --path . res://tests/sim_calendar.tscn
##   -- --rooms=ruta.json          prueba otras salas (precios y Atractivo mínimo)
##   -- --calibrate=A|B --out=ruta  modo calibración: las salas se abren solas en el día objetivo
##                                  del calendario A o B y se escribe una propuesta de salas.
##   -- --expeditions=2             al abrir la sala 15 hace una "Nueva expedición" (§16, §18):
##                                  gana Perlas negras, el bot las gasta y juega otra partida.

const Bot = preload("res://tests/bot_player.gd")
const Report = preload("res://tests/sim_report.gd")
const DataLoader = preload("res://scripts/core/data_loader.gd")
const SNAPSHOT_DAYS := [1, 5, 14, 28, 49, 56]
const SESSIONS := [8, 14, 19, 23]       # hora de inicio de cada sesión
const SESSION_SECONDS := 600            # 10 min activos
const MAX_DAYS := 80
const TICK_ACTIVE := 1.0
const TICK_OFFLINE := 5.0
## Espera máxima entre salas: 5 días hasta la sala 10; 7 días desde la sala 10 (§18).
const MAX_GAP_EARLY := 5.0
const MAX_GAP_LATE := 7.0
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
var _expeditions := 1
var _sim_seconds := 0.0  # segundos simulados (activos + offline)
var _calib: Array = []   # [{room, sim_seconds, income, attraction}]
var _bot: Bot


func _ready() -> void:
	SaveSystem.enabled = false
	Economy.paused = true
	var note := Report.apply_overrides()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--calibrate="):
			_calibrate = arg.substr(12)
		elif arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg.begins_with("--expeditions="):
			_expeditions = maxi(1, int(arg.substr(14)))
	if _calibrate != "":
		note = "CALIBRACIÓN con el calendario " + _calibrate
		_lock_rooms()
	if note != "":
		print("Modo: " + note)
	var t0 := Time.get_ticks_msec()
	var pearls_total := 0
	var bought: Array = []  # nodos comprados: [[rama, posición], ...]
	var summary: Array[String] = []
	for exp_n in range(1, _expeditions + 1):
		print("")
		print("===== Expedición %d =====" % exp_n)
		if exp_n > 1:
			print("Perlas negras acumuladas: %d · ventajas: %s" % [pearls_total, JSON.stringify(GameState.perks)])
		var result := _run()
		_report(result)
		var earned: float = result["total_earned"]
		var pearls := _pearls_for(earned)
		summary.append("Expedición %d: sala 15 el día %s · dinero total ganado %s · %d perlas al reiniciar" % [
			exp_n, ("%.1f" % result["day15"]) if result["day15"] > 0.0 else "—", _fmt(earned), pearls])
		if exp_n < _expeditions:
			pearls_total += pearls
			_spend_pearls(pearls_total, bought)
	print("")
	for line in summary:
		print(line)
	print("Simulación: %.0f s reales" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if _calibrate != "":
		_write_proposal()
	get_tree().quit()


## Una partida completa. Devuelve {opened, opened_active, snapshots, purchases_by_day, total_earned, day15}.
func _run() -> Dictionary:
	_sim_seconds = 0.0
	_calib = []
	_bot = Bot.new()
	_bot.setup()
	_bot.always_grow = _calibrate != ""
	if _calibrate != "":
		_lock_rooms()  # bot.setup() reinicia la partida, pero no los datos
	_calib.append({"room": 1, "sim_seconds": 0.0, "income": GameState.net_per_minute(), "attraction": 0.0})
	var opened := {}  # sala -> segundo real (desde las 0:00 del día 1)
	for n in range(1, GameState.rooms_open + 1):
		opened[n] = 8.0 * 3600.0
	var opened_active := {}
	var snapshots := {}
	var purchases_by_day := {}
	var active_minutes := 0.0
	var last_end := -1.0
	var done := false
	for day in range(1, MAX_DAYS + 1):
		var purchases_before := _bot.purchases
		for h: int in SESSIONS:
			var start := (day - 1) * 86400.0 + h * 3600.0
			if last_end >= 0.0:
				_offline(minf(start - last_end, _offline_cap()))
			for sec in SESSION_SECONDS:
				if sec % Bot.DECISION_SECONDS == 0:
					if _calibrate != "":
						_calibration_open(day, h)
					_bot.decide()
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
		purchases_by_day[day] = _bot.purchases - purchases_before
		print("[día %d] salas %d · $ %s · Atractivo %s/s · neto %s/min · plantilla %d (sueldo base %s) · equipos %d · marketing %d · compras %d" % [
			day, GameState.rooms_open, _fmt(GameState.money), _fmt(GameState.attraction_capacity()), _fmt(GameState.net_per_minute()),
			GameState.staff.size(), _fmt(GameState.salary_base), GameState.equipment.size(), GameState.marketing_level, purchases_by_day[day]])
		if day in SNAPSHOT_DAYS:
			snapshots[day] = Report.snapshot()
		if done:
			break
	var day15 := float(opened[15]) / 86400.0 + 1.0 if opened.has(15) else -1.0
	return {"opened": opened, "opened_active": opened_active, "snapshots": snapshots,
		"purchases_by_day": purchases_by_day, "total_earned": GameState.total_earned, "day15": day15}


func _report(res: Dictionary) -> void:
	var opened: Dictionary = res["opened"]
	print("")
	print("sala\tcuándo\t\tdía\tespera\tlímite\tobjetivo\t¿cumple?")
	var prev := float(opened[1])
	var max_gap := 0.0
	var max_gap_room := 0
	var gaps_ok := true
	for n in range(2, GameState.room_count() + 1):
		if not opened.has(n):
			print("%d\t—\t\t—\t—\t\t%s\tno abierta en %d días" % [n, _target_text(n), MAX_DAYS])
			gaps_ok = false
			continue
		var t: float = opened[n]
		var day := t / 86400.0 + 1.0
		var gap := (t - prev) / 86400.0
		var limit := MAX_GAP_EARLY if n <= 10 else MAX_GAP_LATE
		if gap > limit:
			gaps_ok = false
		if gap > max_gap:
			max_gap = gap
			max_gap_room = n
		prev = t
		var ok := ""
		if TARGETS.has(n):
			var cal_day := floorf(day)  # día de calendario (día 15 23:00 -> 15)
			ok = "sí" if cal_day >= TARGETS[n][0] and cal_day <= floorf(TARGETS[n][1]) else ("antes" if cal_day < TARGETS[n][0] else "tarde")
		print("%d\t%s\t%.2f\t%.2f d\t%.0f d\t%s\t%s" % [n, _when(t), day, gap, limit, _target_text(n), ok])
	var oa: Dictionary = res["opened_active"]
	if oa.has(2):
		print("Sala 2 abierta tras %.0f min de juego activo" % oa[2])
	for n in [5, 10, 12, 15]:
		if oa.has(n):
			print("Sala %d tras %.1f h de juego activo" % [n, float(oa[n]) / 60.0])
	for d: int in SNAPSHOT_DAYS:
		print("Día %d: %s" % [d, res["snapshots"].get(d, "(no llegó)")])
	print("Espera más larga entre salas: %.2f días (hasta la sala %d) · límites 5 d (hasta la 10) y 7 d (desde la 10): %s" % [
		max_gap, max_gap_room, "cumple" if gaps_ok else "NO cumple"])
	if opened.has(10) and opened.has(15):
		var d10 := int(float(opened[10]) / 86400.0) + 1
		var d15 := int(float(opened[15]) / 86400.0) + 1
		var empty: Array[String] = []
		var pbd: Dictionary = res["purchases_by_day"]
		for d in range(d10, d15 + 1):
			if int(pbd.get(d, 0)) == 0:
				empty.append(str(d))
		print("Días sin ninguna compra entre la sala 10 (día %d) y la 15 (día %d): %d de %d%s" % [
			d10, d15, empty.size(), d15 - d10 + 1, (" (días " + ", ".join(empty) + ")") if not empty.is_empty() else ""])


## Límite offline supuesto (investigación de la Fase 4b) + horas de prestigio.
func _offline_cap() -> float:
	var hours := 0.5
	if GameState.rooms_open >= 10:
		hours = 2.0
	elif GameState.rooms_open >= 6:
		hours = 1.0
	return (hours + GameState.perk("offline_hours")) * 3600.0


func _offline(seconds: float) -> void:
	Economy.tick_interval = TICK_OFFLINE
	if GameState.perk("autoaccept") > 0.0:
		# Autoaceptar: se aceptan grupos también sin jugar.
		var left := seconds
		while left > 0.0:
			var step := minf(60.0, left)
			_bot.accept_groups()
			Economy.advance(step)
			left -= step
	else:
		Economy.advance(seconds)
	_sim_seconds += seconds


# --- Prestigio (propuesta §18; la implementación completa es una fase propia) -------

func _pearls_for(total_earned: float) -> int:
	var p := DataLoader.load_json("res://data/prestige.json")
	return int(floor(float(p["pearl_scale"]) * sqrt(maxf(0.0, total_earned) / float(p["pearl_unit"]))))


## El bot compra siempre el nodo siguiente más barato (en empate, en el orden de las ramas).
func _spend_pearls(pearls_total: int, bought: Array) -> void:
	var p := DataLoader.load_json("res://data/prestige.json")
	var costs: Array = p["node_costs"]
	var branches: Array = p["branches"]
	var spent := 0
	for b: Array in bought:
		spent += int(costs[int(b[1])])
	var left := pearls_total - spent
	while true:
		var best := -1
		var best_cost := INF
		for bi in branches.size():
			var next := 0
			for b: Array in bought:
				if int(b[0]) == bi:
					next += 1
			if next >= (branches[bi]["nodes"] as Array).size():
				continue
			if float(costs[next]) < best_cost:
				best_cost = float(costs[next])
				best = bi
		if best < 0 or best_cost > left:
			break
		var pos := 0
		for b: Array in bought:
			if int(b[0]) == best:
				pos += 1
		bought.append([best, pos])
		left -= int(best_cost)
	var perks := {}
	var texts: Array[String] = []
	for b: Array in bought:
		var node: Dictionary = branches[int(b[0])]["nodes"][int(b[1])]
		perks[node["perk"]] = float(perks.get(node["perk"], 0.0)) + float(node["value"])
		texts.append(str(node["text"]))
	GameState.perks = perks
	print("Árbol de expedición (%d perlas, sobran %d): %s" % [pearls_total, left, "; ".join(texts)])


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
	data["_fuente"] = "PROPUESTA §18 (calendario %s). Calibrado con tests/sim_calendar.tscn -- --calibrate=%s" % [_calibrate, _calibrate]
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
	if absf(v) >= 1e12:
		return "%.1f T" % (v / 1e12)
	if absf(v) >= 1e9:
		return "%.1f B" % (v / 1e9)
	if absf(v) >= 1e6:
		return "%.1f M" % (v / 1e6)
	if absf(v) >= 1e3:
		return "%.1f K" % (v / 1e3)
	return "%.0f" % v


func _when(t: float) -> String:
	var day := int(t / 86400.0) + 1
	var rem := int(t) % 86400
	return "día %d %02d:%02d" % [day, rem / 3600, (rem % 3600) / 60]


func _target_text(n: int) -> String:
	return str(TARGETS[n][2]) if TARGETS.has(n) else ""
