extends Node
## Simulación en días de calendario con un "jugador realista" (ECONOMIA.md §1):
##   4 sesiones al día de 10 min activos (8, 14, 19 y 23 h) en las que juega el bot.
##   Entre sesiones solo hay progreso offline (taquilla + grupos ya activos; los empleados
##   siguen trabajando). El resto del hueco no cuenta (la noche es el más largo).
##   Límite offline (§19): jugador gratuito 30 min y 1 h desde la sala 6 (investigación);
##   con --paid (compra única "Generador de reserva") 3 h desde el inicio. Las perlas de
##   prestigio (+15 min por nodo) se suman en ambos casos. Autoaceptar desde la sala 5 (§8).
## Ejecutar:  godot --headless --path . res://tests/sim_calendar.tscn
##   -- --rooms=ruta.json          prueba otras salas (precios y Atractivo mínimo)
##   -- --calibrate=A|B --out=ruta  modo calibración: las salas se abren solas en el día objetivo
##                                  del calendario A o B y se escribe una propuesta de salas.
##   -- --paid                     jugador que ha comprado el Generador de reserva (offline 3 h)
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
##   A: cumple los días de §1 con esperas de 7 días desde la sala 10 (10 el día 14 ... 15 el día 49; §19).
##   B: cumple "ninguna espera de más de 5 días" (la sala 15 llega hacia el día 39).
const SCHEDULES := {
	"A": {2: [1, 8], 3: [1, 14], 4: [1, 19], 5: [1, 23], 6: [2, 19], 7: [3, 19], 8: [4, 23], 9: [9, 19],
		10: [14, 19], 11: [21, 19], 12: [28, 19], 13: [35, 19], 14: [42, 19], 15: [49, 19]},
	"B": {2: [1, 8], 3: [1, 14], 4: [1, 19], 5: [1, 23], 6: [2, 19], 7: [3, 19], 8: [4, 23], 9: [8, 19],
		10: [13, 19], 11: [18, 19], 12: [23, 19], 13: [28, 19], 14: [33, 19], 15: [38, 19]},
}
const SAVE_SHARE := 0.5   # parte del ingreso entre salas que se pide como precio
const ATT_SHARE := 0.8    # parte del Atractivo del día objetivo que se pide como mínimo
## Objetivos desde la sala 10 (§19): compra importante = gasto del día >= IMPORTANT_SHARE del
## dinero ahorrado; al menos IMPORTANT_DAYS de cada 7 días; dinero parado <= PARKED_DAYS días de ingresos.
const IMPORTANT_SHARE := 0.05
## Autoaceptar supuesto por investigación (ECONOMIA.md §8: ~150 PC, hacia la sala 5).
const AUTOACCEPT_ROOM := 5
const IMPORTANT_DAYS := 3  # §19: aceptado 3 de 7 (Jordi); el resto, investigación y objetivos diarios
const PARKED_DAYS := 2.0

var _calibrate := ""
var _out := ""
var _expeditions := 1
var _paid := false  # Generador de reserva (compra única): offline máx. 3 h
var _sim_seconds := 0.0  # segundos simulados (activos + offline)
var _calib: Array = []   # [{room, sim_seconds, income, attraction}]
var _bot: Bot
var _ck_path := ""
var _exp_n := 1
var _pearls_total := 0
var _bought: Array = []  # nodos comprados: [[rama, posición], ...]
var _summary: Array[String] = []


func _ready() -> void:
	SaveSystem.enabled = false
	Economy.paused = true
	var note := Report.apply_overrides()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--calibrate="):
			_calibrate = arg.substr(12)
		elif arg.begins_with("--out="):
			_out = arg.substr(6)
		elif arg == "--paid":
			_paid = true
		elif arg.begins_with("--expeditions="):
			_expeditions = maxi(1, int(arg.substr(14)))
		elif arg.begins_with("--checkpoint="):
			_ck_path = arg.substr(13)
	if _calibrate != "":
		note = "CALIBRACIÓN con el calendario " + _calibrate + note
	if note != "":
		print("Modo: " + note)
	var t0 := Time.get_ticks_msec()
	var ck := _load_checkpoint()
	_pearls_total = int(ck.get("pearls_total", 0))
	_bought = ck.get("bought", [])
	_summary = []
	for line in ck.get("summary", []):
		_summary.append(str(line))
	GameState.perks = ck.get("perks", {})
	var first_exp := int(ck.get("exp_n", 1))
	for exp_n in range(first_exp, _expeditions + 1):
		_exp_n = exp_n
		print("")
		print("===== Expedición %d =====" % exp_n)
		if exp_n > 1:
			print("Perlas negras acumuladas: %d · ventajas: %s" % [_pearls_total, JSON.stringify(GameState.perks)])
		var result := _run(ck.get("run", {}) if exp_n == first_exp else {})
		_report(result)
		var earned: float = result["total_earned"]
		var pearls := _pearls_for(earned)
		_summary.append("Expedición %d: sala 15 el día %s · dinero total ganado %s · %d perlas al reiniciar" % [
			exp_n, ("%.1f" % result["day15"]) if result["day15"] > 0.0 else "—", _fmt(earned), pearls])
		if exp_n < _expeditions:
			_pearls_total += pearls
			_spend_pearls(_pearls_total, _bought)
			_save_checkpoint({"exp_n": exp_n + 1})
	print("")
	for line in _summary:
		print(line)
	print("Simulación: %.0f s reales" % ((Time.get_ticks_msec() - t0) / 1000.0))
	if _calibrate != "":
		_write_proposal()
	if _ck_path != "":
		_save_checkpoint({"finished": true})
	get_tree().quit()


## Una partida completa (o su continuación desde un punto de guardado).
## Devuelve {opened, opened_active, snapshots, purchases_by_day, spent_by_day, money_by_day, money_at_open, total_earned, day15}.
func _run(resume: Dictionary) -> Dictionary:
	_bot = Bot.new()
	_bot.setup()
	_bot.always_grow = _calibrate != ""
	_bot.auto_open = _calibrate == ""  # calibración: las salas las abre el calendario
	var r := {"day": 0, "sim_seconds": 0.0, "calib": [], "opened": {}, "opened_active": {}, "snapshots": {},
		"purchases_by_day": {}, "spent_by_day": {}, "money_by_day": {}, "money_at_open": {},
		"earned_by_day": {}, "parked_by_day": {},
		"active_minutes": 0.0, "last_end": -1.0}
	if resume.is_empty():
		_sim_seconds = 0.0
		_calib = [{"room": 1, "sim_seconds": 0.0, "income": GameState.net_per_minute(), "attraction": 0.0,
			"money": GameState.money, "earned": GameState.total_earned}]
		for n in range(1, GameState.rooms_open + 1):
			r["opened"][n] = 8.0 * 3600.0
	else:
		GameState.from_dict(resume["state"])
		for k: String in ["day", "sim_seconds", "calib", "active_minutes", "last_end"]:
			r[k] = resume[k]
		for k: String in ["opened", "opened_active", "snapshots", "purchases_by_day", "spent_by_day", "money_by_day", "money_at_open", "earned_by_day", "parked_by_day"]:
			r[k] = _int_keys(resume.get(k, {}))
		_sim_seconds = float(r["sim_seconds"])
		_calib = r["calib"]
		_bot.purchases = int(resume["bot_purchases"])
		_bot.spent = float(resume["bot_spent"])
		print("Continuando desde el punto de guardado: fin del día %d" % int(r["day"]))
	var opened: Dictionary = r["opened"]
	var done := GameState.rooms_open >= GameState.room_count()
	for day in range(int(r["day"]) + 1, MAX_DAYS + 1):
		if done:
			break
		var purchases_before := _bot.purchases
		var spent_before := _bot.spent
		var earned_before := GameState.total_earned
		for h: int in SESSIONS:
			var start := (day - 1) * 86400.0 + h * 3600.0
			if float(r["last_end"]) >= 0.0:
				_offline(minf(start - float(r["last_end"]), _offline_cap()))
			for sec in SESSION_SECONDS:
				if sec % Bot.DECISION_SECONDS == 0:
					if _calibrate != "":
						_calibration_open(day, h)
						_bot.minutes_to_next_room = _calib_minutes_left(day, h, sec)
					_bot.decide()
					if not opened.has(GameState.rooms_open):
						opened[GameState.rooms_open] = start + sec
						r["opened_active"][GameState.rooms_open] = float(r["active_minutes"]) + sec / 60.0
						r["money_at_open"][GameState.rooms_open] = _bot.money_before_open
				Economy.tick_interval = TICK_ACTIVE
				Economy.advance(TICK_ACTIVE)
				_sim_seconds += TICK_ACTIVE
			r["last_end"] = start + SESSION_SECONDS
			r["active_minutes"] = float(r["active_minutes"]) + SESSION_SECONDS / 60.0
			if GameState.rooms_open >= GameState.room_count():
				done = true
				break
		r["purchases_by_day"][day] = _bot.purchases - purchases_before
		r["spent_by_day"][day] = _bot.spent - spent_before
		r["money_by_day"][day] = GameState.money
		r["earned_by_day"][day] = GameState.total_earned - earned_before
		var nxt := GameState.next_room()
		r["parked_by_day"][day] = maxf(0.0, GameState.money - (float(GameState.room_data(nxt)["price"]) if nxt > 0 else 0.0))
		print("[día %d] salas %d · $ %s · Atractivo %s/s · neto %s/min · plantilla %d (sueldo base %s) · equipos %d · marketing %d · compras %d ($ %s)" % [
			day, GameState.rooms_open, _fmt(GameState.money), _fmt(GameState.attraction_capacity()), _fmt(GameState.net_per_minute()),
			GameState.staff.size(), _fmt(GameState.salary_base), GameState.equipment.size(), GameState.marketing_level,
			r["purchases_by_day"][day], _fmt(r["spent_by_day"][day])])
		if day in SNAPSHOT_DAYS:
			r["snapshots"][day] = Report.snapshot()
		r["day"] = day
		r["sim_seconds"] = _sim_seconds
		r["calib"] = _calib
		_save_checkpoint({"exp_n": _exp_n, "run": _run_checkpoint(r)})
	r["total_earned"] = GameState.total_earned
	r["day15"] = float(opened[15]) / 86400.0 + 1.0 if opened.has(15) else -1.0
	return r


## Calibración: minutos de juego (activo + offline que cuenta) hasta la fecha de la siguiente sala.
func _calib_minutes_left(day: int, hour: int, sec: int) -> float:
	var n := GameState.next_room()
	if n < 0:
		return -1.0
	var when: Array = SCHEDULES[_calibrate].get(n, [999, 0])
	var minutes := (SESSION_SECONDS - sec) / 60.0
	var d := day
	var i := SESSIONS.find(hour)
	while true:
		i += 1
		if i >= SESSIONS.size():
			i = 0
			d += 1
		if d > int(when[0]) or (d == int(when[0]) and int(SESSIONS[i]) > int(when[1])) or d > MAX_DAYS:
			break
		minutes += _offline_cap() / 60.0
		if d == int(when[0]) and int(SESSIONS[i]) == int(when[1]):
			break
		minutes += SESSION_SECONDS / 60.0
	return minutes


# --- Punto de guardado (para continuar si el PC se suspende o se corta) -----------

func _run_checkpoint(r: Dictionary) -> Dictionary:
	var out := r.duplicate()
	out["state"] = GameState.to_dict()
	out["bot_purchases"] = _bot.purchases
	out["bot_spent"] = _bot.spent
	return out


func _save_checkpoint(extra: Dictionary) -> void:
	if _ck_path == "":
		return
	var data := {"pearls_total": _pearls_total, "bought": _bought, "summary": _summary, "perks": GameState.perks}
	data.merge(extra, true)
	var tmp := _ck_path + ".tmp"
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	f.store_string(JSON.stringify(data))
	f.close()
	DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(_ck_path))


func _load_checkpoint() -> Dictionary:
	if _ck_path == "" or not FileAccess.file_exists(_ck_path):
		return {}
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(_ck_path))
	if not data is Dictionary or data.get("finished", false):
		return {}
	print("Punto de guardado encontrado: %s" % _ck_path)
	return data


static func _int_keys(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[int(k)] = d[k]
	return out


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
		# Compras importantes (§19): gasto del día >= IMPORTANT_SHARE del dinero ahorrado al final del día.
		var sbd: Dictionary = res["spent_by_day"]
		var mbd: Dictionary = res["money_by_day"]
		var important := {}
		var imp_list: Array[String] = []
		for d in range(d10, d15 + 1):
			var spent_d := float(sbd.get(d, 0.0))
			important[d] = spent_d > 0.0 and spent_d >= IMPORTANT_SHARE * float(mbd.get(d, 0.0))
			if important[d]:
				imp_list.append(str(d))
		print("Días con compra importante (gasto del día >= %d %% de lo ahorrado) entre la sala 10 y la 15: %d de %d (días %s)" % [
			int(IMPORTANT_SHARE * 100.0), imp_list.size(), d15 - d10 + 1, ", ".join(imp_list)])
		var worst_week := 7
		var worst_start := d10
		for d in range(d10, d15 - 5):
			var n_imp := 0
			for k in 7:
				if important.get(d + k, false):
					n_imp += 1
			if n_imp < worst_week:
				worst_week = n_imp
				worst_start = d
		print("Peor semana (7 días seguidos): %d días con compra importante (días %d-%d) · objetivo >= %d: %s" % [
			worst_week, worst_start, worst_start + 6, IMPORTANT_DAYS, "cumple" if worst_week >= IMPORTANT_DAYS else "NO cumple"])
		# Dinero parado al final del día (por encima del precio de la siguiente sala) frente a los ingresos del día.
		var ebd: Dictionary = res["earned_by_day"]
		var pkd: Dictionary = res["parked_by_day"]
		var over: Array[String] = []
		var worst_ratio := 0.0
		var worst_day := d10
		for d in range(d10, d15 + 1):
			var ratio := float(pkd.get(d, 0.0)) / maxf(1.0, float(ebd.get(d, 0.0)))
			if ratio > worst_ratio:
				worst_ratio = ratio
				worst_day = d
			if ratio > PARKED_DAYS:
				over.append(str(d))
		print("Dinero parado al final del día: máximo %.2f días de ingresos (día %d) · objetivo <= %.0f: %s%s" % [
			worst_ratio, worst_day, PARKED_DAYS, "cumple" if over.is_empty() else "NO cumple",
			(" (días " + ", ".join(over) + ")") if not over.is_empty() else ""])
	# Dinero justo antes de abrir cada sala: "ahorrado" (hasta el precio) y "parado" (lo que sobra).
	var mao: Dictionary = res["money_at_open"]
	print("sala	ahorrado para la sala	parado (por encima del precio)")
	for n in range(2, GameState.room_count() + 1):
		if mao.has(n):
			var price := float(GameState.room_data(n)["price"])
			var before := float(mao[n])
			print("%d	%s	%s" % [n, _fmt(minf(before, price)), _fmt(maxf(0.0, before - price))])


## Límite offline (§19): gratuito 30 min, 1 h desde la sala 6 (investigación); con el
## Generador de reserva, 3 h desde el inicio. Más las horas de prestigio en ambos casos.
func _offline_cap() -> float:
	var hours := 0.5
	if _paid:
		hours = 3.0
	elif GameState.rooms_open >= 6:
		hours = 1.0
	return (hours + GameState.perk("offline_hours")) * 3600.0


func _offline(seconds: float) -> void:
	Economy.tick_interval = TICK_OFFLINE
	if GameState.perk("autoaccept") > 0.0 or GameState.rooms_open >= AUTOACCEPT_ROOM:
		# Autoaceptar (investigación hacia la sala 5, §8; o ventaja de prestigio): se aceptan grupos también sin jugar.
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

func _calibration_open(day: int, hour: int) -> void:
	var n := GameState.next_room()
	if n < 0:
		return
	var when: Array = SCHEDULES[_calibrate].get(n, [999, 0])
	if day < int(when[0]) or (day == int(when[0]) and hour < int(when[1])):
		return
	if n == 2 and _sim_seconds < 480.0:
		return  # la sala 2, hacia el minuto 8 de la primera sesión
	_bot.money_before_open = GameState.money
	_calib.append({"room": n, "sim_seconds": _sim_seconds, "income": GameState.net_per_minute(), "attraction": GameState.attraction_capacity(),
		"money": GameState.money, "earned": GameState.total_earned})
	GameState._open_next_room()


## Propuesta: precio = dinero que se acumula sin gastar entre salas + SAVE_SHARE x lo que se gasta
## (ganado - acumulado). Así, si al final no hay nada que comprar, la sala pide todo lo ahorrado.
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
		var saved := maxf(0.0, float(cur["money"]) - float(prev["money"]))
		var spent := maxf(0.0, float(cur["earned"]) - float(prev["earned"]) - saved)
		var price := _round2(saved + SAVE_SHARE * spent)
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
