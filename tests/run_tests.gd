extends Node
## Pruebas de la lógica core. Ejecutar:
##   godot --headless --path . res://tests/run_tests.tscn
## Sale con código 0 si todo pasa, 1 si algo falla.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")

var _failures := 0
var _checks := 0


func _ready() -> void:
	SaveSystem.enabled = false
	SaveSystem.save_path = "user://test_save.json"
	Economy.paused = true  # en los tests el tiempo solo avanza con Economy.advance()

	_test_config()
	_test_money()
	_test_ticks()
	_test_corals()
	_test_groups()
	_test_doc_values()
	_test_slow_groups()
	_test_expenses()
	_test_ticket_income()
	_test_save_load()
	_test_format()

	print("Tests: %d comprobaciones, %d fallos" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FALLO: " + msg)


## Reinicia y pone dinero de sobra para no depender del balance actual.
func _fresh(money: float = 1_000_000.0) -> void:
	GameState.reset()
	GameState.money = money


func _coral(id: String) -> Dictionary:
	return DataLoader.corals()[id]


func _group(id: String) -> Dictionary:
	return DataLoader.visitor_groups()[id]


func _test_config() -> void:
	var cfg := DataLoader.config()
	check(cfg.has("simulation") and cfg.has("camera") and cfg.has("world"), "config.json tiene secciones básicas")
	check(DataLoader.corals().size() >= 2, "hay al menos 2 corales")
	check(DataLoader.visitor_groups().size() >= 3, "hay al menos 3 grupos")
	check(GameState.reefs.size() >= 1, "empieza con un arrecife")
	check((GameState.reefs[0]["slots"] as Array).size() == 4, "el arrecife inicial tiene 4 ranuras")


func _test_money() -> void:
	GameState.reset()
	var start := GameState.money
	GameState.add_money(100)
	check(is_equal_approx(GameState.money, start + 100), "add_money suma")
	check(not GameState.spend_money(start + 1000), "no se puede gastar más de lo que hay")
	check(GameState.spend_money(100), "spend_money con fondos")
	check(is_equal_approx(GameState.money, start), "spend_money resta")


func _test_ticks() -> void:
	var before := Economy.tick_count
	var n := Economy.advance(1.0)
	check(n == int(round(1.0 / Economy.tick_interval)), "1 segundo = ticks_per_second ticks")
	check(Economy.tick_count == before + n, "tick_count avanza")


func _test_corals() -> void:
	_fresh()
	var c := _coral("blando")
	var m0 := GameState.money
	check(GameState.place_coral(0, 0, "blando"), "colocar coral en ranura libre")
	check(is_equal_approx(GameState.money, m0 - float(c["price"])), "colocar cobra el precio")
	check(not GameState.place_coral(0, 0, "blando"), "no se coloca en ranura ocupada")
	check(not GameState.place_coral(0, 99, "blando"), "no se coloca en ranura inexistente")
	check(GameState.attraction_capacity() == 0.0, "un coral en construcción no produce")
	Economy.advance(float(c["build_seconds"]) + 0.5)
	check(is_equal_approx(GameState.attraction_capacity(), float(c["attraction_per_second"])), "coral terminado produce Atractivo/s")

	_fresh(float(c["price"]) - 1.0)
	check(not GameState.place_coral(0, 1, "blando"), "sin dinero no se coloca")


func _build_corals(id: String, count: int) -> void:
	for i in count:
		GameState.place_coral(0, i, id)
	Economy.advance(float(_coral(id)["build_seconds"]) + 0.5)


func _test_groups() -> void:
	_fresh()
	check(GameState.group_lock_reason("escolares") == "Falta Atractivo", "sin corales falta Atractivo")
	_build_corals("blando", 4)
	check(GameState.start_group("escolares"), "aceptar escolares con Atractivo suficiente")
	check(GameState.group_lock_reason("escolares") == "Sin ranuras libres", "con 1 ranura no caben 2 grupos")
	var g := _group("escolares")
	var payment := GameState.group_payment("escolares")
	var m0 := GameState.money
	var pc0 := GameState.science
	var pop0 := GameState.popularity
	# Durante la visita parte del Atractivo está reservado; en el último tick ya no.
	var flow_during := GameState.cashflow_per_minute()
	var ticks := Economy.advance(float(g["duration_seconds"]) + 0.5)
	var flow_after := GameState.cashflow_per_minute()
	var dt := Economy.tick_interval
	var expected := m0 + payment + (flow_during * (ticks - 1) + flow_after) * dt / 60.0
	check(GameState.active_groups.is_empty(), "el grupo termina tras su duración")
	check(is_equal_approx(GameState.money, expected), "el grupo paga al terminar (%.2f vs %.2f)" % [GameState.money, expected])
	check(is_equal_approx(GameState.science, pc0 + float(g["science"])), "el grupo da PC")
	check(is_equal_approx(GameState.popularity, pop0 + float(g["popularity"])), "el grupo da popularidad")

	GameState.popularity = 0.0
	check(GameState.group_lock_reason("familias").begins_with("Requiere"), "familias bloqueadas sin popularidad")
	check(GameState.group_lock_reason("cruceristas").begins_with("Requiere"), "cruceristas bloqueados sin popularidad")


## Los datos de data/ coinciden con las tablas de docs/ECONOMIA.md.
func _test_doc_values() -> void:
	check(GameState.econ("R") == 30.0 and GameState.econ("ticket_ratio") == 0.35 and GameState.econ("coral_upkeep_ratio") == 0.12, "constantes globales del §2")
	check(GameState.econ("start_money") == 500.0 and GameState.econ("money_floor") == 0.0, "dinero inicial 500 y suelo 0")
	var corals_doc := {"blando": [3, 220, 8], "cuerno_ciervo": [15, 3200, 30]}
	for id: String in corals_doc:
		var c := _coral(id)
		var v: Array = corals_doc[id]
		check(float(c["attraction_per_second"]) == v[0] and float(c["price"]) == v[1] and float(c["build_seconds"]) == v[2], "coral %s según §3" % id)
	check(is_equal_approx(GameState.coral_upkeep_per_minute("blando"), 10.8), "mantenimiento del coral blando ≈ 11 $/min (§3)")
	check(is_equal_approx(GameState.coral_upkeep_per_minute("cuerno_ciervo"), 54.0), "mantenimiento del cuerno de ciervo = 54 $/min (§3)")
	var pay_doc := {"escolares": 180.0, "familias": 540.0, "cruceristas": 2640.0}
	for id: String in pay_doc:
		check(is_equal_approx(GameState.group_payment(id), pay_doc[id]), "pago de %s = %s (§6)" % [id, pay_doc[id]])


func _test_slow_groups() -> void:
	_fresh()
	_build_corals("blando", 4)
	GameState.start_group("escolares")
	# Quitamos corales "a mano" para simular que falta Atractivo a mitad de visita.
	for i in 4:
		GameState.reefs[0]["slots"][i] = {}
	GameState.reefs[0]["slots"][0] = {"coral": "blando", "build_left": 0.0}
	var factor := GameState.group_speed_factor()
	check(factor > 0.0 and factor < 1.0, "con poco Atractivo la visita va más lenta (factor %.2f)" % factor)
	var before := float(GameState.active_groups[0]["elapsed"])
	Economy.advance(1.0)
	var after := float(GameState.active_groups[0]["elapsed"])
	check(is_equal_approx(after - before, factor), "el avance es proporcional al Atractivo disponible")


func _test_expenses() -> void:
	_fresh(1000.0)
	check(GameState.expenses_per_minute() == 0.0, "sin corales no hay gastos (no hay gasto base)")
	Economy.advance(60.0)
	check(GameState.money == 1000.0, "sin corales el dinero no cambia")
	GameState.place_coral(0, 0, "blando")
	check(GameState.expenses_per_minute() == 0.0 and GameState.ticket_income_per_minute() == 0.0, "un coral en construcción ni cobra ni paga")
	Economy.advance(float(_coral("blando")["build_seconds"]) + 0.5)
	var att := GameState.attraction_capacity()
	check(is_equal_approx(GameState.expenses_per_minute(), att * 30.0 * 0.12), "mantenimiento = Atractivo x R x coral_upkeep_ratio")

	# Suelo: con un grupo reservando todo el Atractivo el flujo continuo es negativo.
	_fresh()
	_build_corals("blando", 2)
	GameState.start_group("escolares")
	check(GameState.cashflow_per_minute() < 0.0, "con todo el Atractivo reservado el flujo continuo es negativo")
	GameState.money = 0.0
	Economy.advance(30.0)
	check(GameState.money == 0.0, "los gastos no bajan el dinero de 0")
	GameState.from_dict({"money": -50.0})
	check(GameState.money == 0.0, "un guardado con dinero negativo se carga como 0")


func _test_ticket_income() -> void:
	_fresh()
	_build_corals("blando", 1)
	var att := GameState.attraction_capacity()
	check(is_equal_approx(GameState.ticket_income_per_minute(), att * 30.0 * 0.35), "taquilla = Atractivo libre x R x ticket_ratio")
	var net := GameState.net_per_minute()
	check(net > 0.0, "con 1 coral blando y sin grupos el balance es positivo (+%.1f/min)" % net)
	var m0 := GameState.money
	Economy.advance(60.0)
	check(is_equal_approx(GameState.money, m0 + net), "en 1 minuto se suma el balance neto")

	# Los grupos reservan Atractivo: esa parte deja de dar taquilla.
	_fresh()
	_build_corals("blando", 4)
	var full := GameState.ticket_income_per_minute()
	GameState.start_group("escolares")
	var req := float(_group("escolares")["required_attraction"])
	check(is_equal_approx(GameState.attraction_free(), GameState.attraction_capacity() - req), "el grupo reserva su Atractivo")
	check(is_equal_approx(GameState.ticket_income_per_minute(), full - req * 30.0 * 0.35), "el Atractivo reservado no da taquilla")
	var group_rate := GameState.group_payment("escolares") / (float(_group("escolares")["duration_seconds"]) / 60.0)
	check(is_equal_approx(GameState.net_per_minute(), GameState.cashflow_per_minute() + group_rate), "el balance del HUD incluye el ritmo de pago de los grupos")


func _test_save_load() -> void:
	_fresh()
	GameState.add_science(5)
	GameState.place_coral(0, 2, "cuerno_ciervo")
	_build_corals("blando", 2)
	check(GameState.start_group("escolares"), "grupo aceptado antes de guardar")
	check(SaveSystem.save_game(), "save_game escribe")
	GameState.reset()
	check(SaveSystem.load_game(), "load_game lee")
	check(is_equal_approx(GameState.science, 5.0), "la ciencia se restaura")
	check(GameState.get_slot(0, 2).get("coral", "") == "cuerno_ciervo", "los corales se restauran")
	check(GameState.active_groups.size() == 1, "los grupos activos se restauran")

	var migrated := SaveSystem.migrate({"version": 1, "state": {"money": 50}})
	check(int(migrated["version"]) == SaveSystem.SAVE_VERSION, "migrate sube la versión")
	GameState.from_dict(migrated["state"])
	check(GameState.reefs.size() >= 1, "un guardado v1 conserva el arrecife inicial")
	SaveSystem.delete_save()
	GameState.reset()


func _test_format() -> void:
	check(UI.fmt(999) == "999", "formato < 1000")
	check(UI.fmt(1500) == "1.5K", "formato K")
	check(UI.fmt(2500000) == "2.5M", "formato M")
	check(UI.fmt_time(75) == "1:15", "formato tiempo")
