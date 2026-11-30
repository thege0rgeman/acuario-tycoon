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
	var m0 := GameState.money
	var pc0 := GameState.science
	var pop0 := GameState.popularity
	var net := GameState.net_per_minute()
	var ticks := Economy.advance(float(g["duration_seconds"]) + 0.5)
	var flow := net / 60.0 * ticks * Economy.tick_interval
	check(GameState.active_groups.is_empty(), "el grupo termina tras su duración")
	check(is_equal_approx(GameState.money, m0 + float(g["payment"]) + flow), "el grupo paga al terminar")
	check(is_equal_approx(GameState.science, pc0 + float(g["science"])), "el grupo da PC")
	check(is_equal_approx(GameState.popularity, pop0 + float(g["popularity"])), "el grupo da popularidad")

	var b := _group("buceadores")
	if float(b.get("min_popularity", 0)) > 0.0:
		GameState.popularity = 0.0
		check(GameState.group_lock_reason("buceadores").begins_with("Requiere"), "buceadores bloqueados por popularidad")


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
	var per_min := GameState.expenses_per_minute()
	check(per_min > 0.0, "hay gastos base")
	Economy.advance(60.0)
	check(is_equal_approx(GameState.money, 1000.0 - per_min), "sin corales, en 1 minuto se cobran los gastos/min")
	GameState.place_coral(0, 0, "blando")
	check(GameState.expenses_per_minute() > per_min, "cada coral suma mantenimiento")
	check(GameState.ticket_income_per_minute() == 0.0, "un coral en construcción no da taquilla")

	_fresh(0.0)
	Economy.advance(30.0)
	check(GameState.money == 0.0, "los gastos no bajan el dinero de 0")
	GameState.from_dict({"money": -50.0})
	check(GameState.money == 0.0, "un guardado con dinero negativo se carga como 0")


func _test_ticket_income() -> void:
	_fresh()
	var blando := _coral("blando")
	check(float(blando.get("ticket_per_minute", 0)) > 0.0, "el coral blando tiene taquilla")
	_build_corals("blando", 2)
	var income := GameState.ticket_income_per_minute()
	var expenses := GameState.expenses_per_minute()
	check(is_equal_approx(income, 2.0 * float(blando["ticket_per_minute"])), "la taquilla suma la de cada coral construido")
	check(income > expenses, "con 2 corales blandos la taquilla supera los gastos")
	check(GameState.net_per_minute() < expenses * 0.5, "... pero solo ligeramente (balance +%s/min)" % GameState.net_per_minute())
	var m0 := GameState.money
	Economy.advance(60.0)
	check(is_equal_approx(GameState.money, m0 + GameState.net_per_minute()), "en 1 minuto se suma el balance neto")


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
