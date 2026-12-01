extends Node
## Pruebas de la lógica core. Ejecutar:
##   godot --headless --path . res://tests/run_tests.tscn
## Sale con código 0 si todo pasa, 1 si algo falla.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const Scenarios = preload("res://tests/economy_scenarios.gd")
const StaffLogic = preload("res://scripts/core/staff_logic.gd")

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
	_test_doc_one_coral()
	_test_resources()
	_test_overload()
	_test_health()
	_test_equipment_placement()
	_test_scenarios()
	_test_staff_salaries()
	_test_staff_maintenance()
	_test_staff_oxygen()
	_test_guide()
	_test_workshop()
	_test_staff_payback()
	_test_doc_tables()
	_test_rooms()
	_test_recycle_sell()
	_test_offers()
	_test_workshop_unlock()
	_test_salary_stage()
	_test_cache()
	_test_reef_levels()
	_test_platforms()
	_test_fire()
	_test_room_levels_marketing()
	_test_overload_never_traps()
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
	check(float(_coral("blando")["decay_minutes"]) == 40.0 and float(_coral("cuerno_ciervo")["decay_minutes"]) == 50.0, "degradación de corales T1/T2 según §3")
	for type_id: String in DataLoader.equipment_types():
		var eq: Dictionary = DataLoader.equipment_types()[type_id]
		if eq["resource"] == "rest":
			continue  # la Cámara de descompresión no se degrada
		var coral_decay := 0.0
		for coral_id: String in DataLoader.corals():
			if int(DataLoader.corals()[coral_id]["tier"]) == int(eq["tier"]):
				coral_decay = float(DataLoader.corals()[coral_id]["decay_minutes"])
		check(float(eq["decay_minutes"]) == 2.0 * coral_decay, "%s se degrada al doble que su coral del mismo tier" % type_id)
	check(GameState.econ("health_floor") == 0.4 and GameState.econ("group_ticket_share") == 0.75, "suelo de salud 40 % y taquilla de grupos 75 % (§3, §13)")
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
	GameState.reefs[0]["slots"][0] = {"coral": "blando", "build_left": 0.0, "health": 1.0}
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
	var bill := GameState.resource_bill_per_minute()
	check(bill > 0.0, "un coral construido genera factura de recursos")
	check(is_equal_approx(GameState.expenses_per_minute(), att * 30.0 * 0.12 + bill), "gastos = Atractivo x R x coral_upkeep_ratio + factura")

	# Suelo: con sueldos y sin ingresos el flujo continuo es negativo.
	_fresh()
	_hire("buzo")
	check(GameState.cashflow_per_minute() < 0.0, "con sueldos y sin corales el flujo continuo es negativo")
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
	var share := GameState.econ("group_ticket_share")
	check(is_equal_approx(GameState.ticket_income_per_minute(), full - req * 30.0 * 0.35 * (1.0 - share)), "el Atractivo reservado da el %d %% de la taquilla" % int(share * 100.0))
	var group_rate := GameState.group_payment("escolares") / (float(_group("escolares")["duration_seconds"]) / 60.0)
	check(is_equal_approx(GameState.net_per_minute(), GameState.cashflow_per_minute() + group_rate), "el balance del HUD incluye el ritmo de pago de los grupos")

	# Con 2 corales blandos y Escolares reservando todo el Atractivo, el dinero no baja durante la visita.
	_fresh()
	_build_corals("blando", 2)
	GameState.start_group("escolares")
	check(GameState.cashflow_per_minute() > 0.0, "durante una visita el dinero no baja (%+.2f $/min)" % GameState.cashflow_per_minute())


## docs/ECONOMIA.md §2: "con 1 coral blando y sin grupos el balance ya es positivo (+13 $/min)".
func _test_doc_one_coral() -> void:
	_fresh()
	_build_corals("blando", 1)
	check(is_equal_approx(GameState.resource_used("light"), 3.0), "1 coral blando usa 3 de Luz")
	check(is_equal_approx(GameState.resource_used("water"), 2.4), "1 coral blando usa 2,4 de Agua")
	check(is_equal_approx(GameState.resource_used("electricity"), 3.0 * 0.5 + 2.4 * 0.3), "Electricidad = 0,5 x Luz + 0,3 x Agua")
	var net := GameState.net_per_minute()
	check(absf(net - 13.0) < 0.5, "1 coral blando sin grupos = +13 $/min como en el documento (%.2f)" % net)


func _test_resources() -> void:
	_fresh()
	check(GameState.equipment.size() == 3, "la partida empieza con 3 equipos")
	check(is_equal_approx(GameState.resource_capacity("light"), 15.0), "capacidad inicial de Luz = Foco LED")
	check(is_equal_approx(GameState.resource_capacity("water"), 12.0), "capacidad inicial de Agua = Filtro basico")
	check(is_equal_approx(GameState.resource_capacity("electricity"), 11.0), "capacidad inicial de Electricidad = Generador")
	check(GameState.resource_used("light") == 0.0, "sin corales no se consume Luz")
	_build_corals("blando", 4)
	for res in GameState.RESOURCES:
		check(GameState.resource_ratio(res) <= 1.0, "4 corales blandos caben en el equipo inicial (%s)" % res)
	check(is_equal_approx(GameState.production_multiplier(), 1.0), "sin exceso no hay penalizacion")


func _test_overload() -> void:
	_fresh()
	_build_corals("blando", 1)  # usa 3 de Luz
	# Con la salud del foco controlamos su capacidad: 15 x salida(salud), salida = salud / 0,5.
	GameState.equipment[0]["health"] = 0.1  # capacidad 3 -> 100 %
	check(is_equal_approx(GameState.resource_capacity("light"), 3.0), "con poca salud el equipo da menos capacidad")
	check(is_equal_approx(GameState.overload_multiplier("light"), 1.0), "al 100 % no hay penalizacion")
	GameState.equipment[0]["health"] = 0.1 / 1.1
	check(absf(GameState.overload_multiplier("light") - 0.9) < 0.001, "al 110 % la produccion cae un 10 %")
	GameState.equipment[0]["health"] = 0.1 / 1.5
	check(absf(GameState.overload_multiplier("light") - 0.5) < 0.001, "al 150 % la produccion cae un 50 %")
	check(absf(GameState.attraction_capacity() - 3.0 * 0.5) < 0.01, "el exceso de Luz baja el Atractivo de los corales")
	GameState.equipment[0]["health"] = 0.1 / 3.0
	var m3 := GameState.overload_multiplier("light")
	check(m3 > 0.0 and m3 < 0.5, "al 300 %% sigue bajando pero no se para (x%.2f)" % m3)
	GameState.equipment[0]["health"] = 0.0
	check(GameState.overload_multiplier("light") > 0.0, "sin capacidad nunca se para del todo")
	# Sin Electricidad, focos y filtros rinden menos.
	GameState.equipment[0]["health"] = 1.0
	GameState.equipment[2]["health"] = 0.0
	check(GameState.resource_capacity("light") < 15.0, "sin Electricidad los focos rinden menos")


func _test_health() -> void:
	_fresh()
	_build_corals("blando", 1)
	var decay := float(_coral("blando")["decay_minutes"])
	var base := float(_coral("blando")["attraction_per_second"])
	var floor_health := GameState.econ("health_floor")
	var slot := GameState.get_slot(0, 0)
	slot["health"] = 1.0
	Economy.advance(decay * 60.0 * 0.4)
	check(absf(float(slot["health"]) - 0.6) < 0.01, "la salud baja con el tiempo (%.2f)" % float(slot["health"]))
	check(is_equal_approx(GameState.coral_attraction(slot), base), "por encima del 50 % el coral rinde al 100 %")
	check(int(GameState.care_needed()["corals"]) == 0, "aun no necesita cuidados")
	Economy.advance(decay * 60.0)
	check(is_equal_approx(float(slot["health"]), floor_health), "la salud nunca baja del %d %%" % int(floor_health * 100.0))
	var out := GameState.health_output(floor_health)
	check(absf(GameState.coral_attraction(slot) - base * out) < 0.01, "en el suelo el coral rinde al %d %%" % int(out * 100.0))
	check(int(GameState.care_needed()["corals"]) == 1, "el coral aparece en las alertas de cuidados")

	# Un coral degradado paga mantenimiento y factura en proporción a lo que rinde.
	check(is_equal_approx(GameState.slot_upkeep_per_minute(slot), GameState.coral_upkeep_per_minute("blando") * out), "mantenimiento escalado por salud")
	check(is_equal_approx(GameState.resource_used("light"), float(_coral("blando")["light"]) * out), "consumo de Luz escalado por salud")
	check(GameState.cashflow_per_minute() > 0.0, "un coral degradado nunca da balance negativo (%+.2f/min)" % GameState.cashflow_per_minute())

	var cost := GameState.coral_maintenance_cost(0, 0)
	check(is_equal_approx(cost, float(_coral("blando")["price"]) * 0.05), "mantenimiento = 5 % del precio")
	var m0 := GameState.money
	check(GameState.maintain_coral(0, 0), "se puede hacer mantenimiento")
	check(is_equal_approx(GameState.money, m0 - cost), "el mantenimiento cobra")
	check(float(slot["health"]) == 1.0, "el mantenimiento devuelve la salud al 100 %")
	check(not GameState.maintain_coral(0, 0), "no se cobra mantenimiento a un coral sano")

	for e: Dictionary in GameState.equipment:
		e["health"] = 1.0
	var e_decay := float(DataLoader.equipment_types()["foco_led"]["decay_minutes"])
	Economy.advance(e_decay * 60.0 * 0.5 + 1.0)
	check(float(GameState.equipment[0]["health"]) < 0.5, "los equipos tambien se degradan")
	check(int(GameState.care_needed()["equipment"]) >= 1, "el equipo aparece en las alertas")
	Economy.advance(e_decay * 60.0)
	check(is_equal_approx(float(GameState.equipment[0]["health"]), floor_health), "los equipos tampoco bajan del suelo")
	check(GameState.maintain_equipment(0) and float(GameState.equipment[0]["health"]) == 1.0, "mantenimiento de equipo")


func _test_equipment_placement() -> void:
	_fresh()
	var reef_cell: Vector2i = GameState.reefs[0]["cell"]
	var used_cell: Vector2i = GameState.equipment[0]["cell"]
	check(not GameState.is_cell_free(reef_cell), "no se coloca encima del arrecife")
	check(not GameState.is_cell_free(used_cell), "no se coloca encima de otro equipo")
	check(not GameState.is_cell_free(Vector2i(-1, 0)), "no se coloca fuera de la cuadricula")
	var m0 := GameState.money
	var price := float(DataLoader.equipment_types()["foco_led"]["price"])
	# PROPUESTA §19: los equipos solo van en plataformas libres del anexo de una sala abierta.
	check(not GameState.place_equipment("foco_led", Vector2i(0, 0)), "un equipo no se coloca en la arena")
	check(GameState.equipment_cell_reason("foco_led", Vector2i(0, 0)) != "", "y se explica por qué")
	var pad := GameState.free_platform_cell()
	check(pad in GameState.annex_cells(1), "hay plataforma libre en el anexo de la sala 1")
	check(GameState.place_equipment("foco_led", pad), "colocar un foco en una plataforma libre")
	check(is_equal_approx(GameState.money, m0 - price), "colocar un equipo cobra su precio")
	check(is_equal_approx(GameState.resource_capacity("light"), 30.0), "el foco nuevo suma capacidad")
	var m1 := GameState.money
	var idx := GameState.equipment.size() - 1
	var pad2 := GameState.free_platform_cell()
	check(GameState.move_equipment(idx, pad2), "mover un equipo a otra plataforma")
	check(GameState.money == m1, "mover es gratis")
	check(not GameState.move_equipment(idx, used_cell), "no se mueve a una plataforma ocupada")
	check(not GameState.move_equipment(idx, Vector2i(0, 0)), "no se mueve a la arena")
	check(GameState.move_equipment(idx, pad2), "se puede mover a su propia casilla")
	check(GameState.place_equipment("camara_descompresion", Vector2i(0, 0)), "la Cámara sí va en la arena")
	check(not GameState.place_equipment("camara_descompresion", GameState.free_platform_cell()), "la Cámara no ocupa plataformas")
	_fresh(0.0)
	check(not GameState.place_equipment("foco_led", GameState.free_platform_cell()), "sin dinero no se coloca")


## Test permanente (ECONOMIA.md §13): en los 3 escenarios de 30 minutos el dinero sube.
func _test_scenarios() -> void:
	for key: String in Scenarios.SCENARIOS:
		var history := Scenarios.run(key, 30)
		check(history[30] > history[0], "escenario (%s) %s: %.0f -> %.0f a los 30 min" % [key, Scenarios.SCENARIOS[key], history[0], history[30]])


## Contrata un empleado concreto (rango y rasgo fijos) y lo deja en el origen de la cuadrícula.
func _hire(role: String, rank: int = 1, trait_id: String = "") -> Dictionary:
	StaffLogic.hire(StaffLogic.make_candidate(role, rank, trait_id))
	return GameState.staff[-1]


func _test_staff_salaries() -> void:
	_fresh()
	check(is_equal_approx(StaffLogic.salary_for("buzo", 1, ""), 25.0), "sueldo del buzo de rango 1 = 25 $/min (§7, etapa 1)")
	check(is_equal_approx(StaffLogic.salary_for("tecnico", 1, ""), 25.0), "sueldo del técnico de rango 1 = 25 $/min")
	check(is_equal_approx(StaffLogic.salary_for("guia", 1, ""), 20.0), "el Guía cobra un 20 % menos (§14)")
	check(is_equal_approx(StaffLogic.salary_for("buzo", 3, ""), 25.0 * 1.25 * 1.25), "cada rango sube el sueldo x1,25")
	check(is_equal_approx(StaffLogic.salary_for("buzo", 1, "ahorrador"), 25.0 * 0.85), "Ahorrador: -15 % de sueldo")
	check(is_equal_approx(StaffLogic.salary_for("buzo", 1, "despistado"), 25.0 * 0.7), "Despistado: -30 % de sueldo")
	var cand := StaffLogic.make_candidate("buzo", 1, "")
	check(is_equal_approx(StaffLogic.hire_cost(cand), 750.0), "contratar cuesta 30 x sueldo")
	var m0 := GameState.money
	check(StaffLogic.hire(cand), "contratar con dinero")
	check(is_equal_approx(GameState.money, m0 - 750.0), "contratar cobra")
	check(is_equal_approx(GameState.salaries_per_minute(), 25.0), "el sueldo cuenta en la plantilla")
	var before := GameState.expenses_per_minute()
	_hire("tecnico")
	check(is_equal_approx(GameState.expenses_per_minute(), before + 25.0), "los sueldos entran en los gastos")
	_fresh(0.0)
	check(not StaffLogic.hire(StaffLogic.make_candidate("buzo", 1, "")), "sin dinero no se contrata")
	# Candidatos aleatorios: 3 por rol, rango 1-5, rasgo válido.
	_fresh()
	var list := StaffLogic.get_candidates("guia")
	check(list.size() == 3, "3 candidatos por rol")
	var valid := true
	for c: Dictionary in list:
		valid = valid and int(c["rank"]) >= 1 and int(c["rank"]) <= 5 and DataLoader.staff_traits().has(str(c["trait"])) and str(c["name"]) != ""
	check(valid, "los candidatos tienen nombre, rango 1-5 y un rasgo")
	check(DataLoader.staff_traits().size() == 9 and float(DataLoader.staff_traits()["despistado"]["weight"]) < float(DataLoader.staff_traits()["manitas"]["weight"]), "9 rasgos; Despistado es poco frecuente")


func _test_staff_maintenance() -> void:
	_fresh()
	_build_corals("blando", 2)
	var buzo := _hire("buzo")
	GameState.get_slot(0, 0)["health"] = 0.6
	GameState.get_slot(0, 1)["health"] = 0.75
	GameState.equipment[0]["health"] = 0.6
	Economy.advance(0.25)
	check((buzo["queue"] as Array).size() == 1, "el buzo solo coge lo que está por debajo del 70 %")
	check(buzo["state"] == "walking", "el buzo camina hacia su tarea")
	var m0 := GameState.money
	var flow := GameState.cashflow_per_minute()
	var ticks := Economy.advance(30.0)
	check(float(GameState.get_slot(0, 0)["health"]) > 0.99, "el buzo hace el mantenimiento del coral solo")
	check(absf(GameState.money - (m0 + flow * ticks * Economy.tick_interval / 60.0)) < 1.0, "el mantenimiento de los empleados es gratis")
	check(float(GameState.equipment[0]["health"]) < 0.7, "el buzo no toca los equipos")
	check(float(GameState.get_slot(0, 1)["health"]) < 0.8 and float(GameState.get_slot(0, 1)["health"]) > 0.7, "un coral por encima del 70 % no se toca")
	check(float(buzo["oxygen"]) < 1.0, "trabajar gasta oxígeno")

	var tec := _hire("tecnico")
	Economy.advance(30.0)
	check(float(GameState.equipment[0]["health"]) > 0.99, "el técnico cuida los equipos")

	# Perfeccionista actúa al 80 %
	_fresh()
	_build_corals("blando", 1)
	var perf := _hire("buzo", 1, "perfeccionista")
	GameState.get_slot(0, 0)["health"] = 0.75
	Economy.advance(0.25)
	check((perf["queue"] as Array).size() == 1, "Perfeccionista actúa al 80 %")

	# Cola: hasta 3 tareas y sin repetir entre dos buzos
	_fresh()
	_build_corals("blando", 4)
	for i in 4:
		GameState.get_slot(0, i)["health"] = 0.5
	var b1 := _hire("buzo")
	var b2 := _hire("buzo")
	Economy.advance(0.25)
	var keys := {}
	var total := 0
	for b: Dictionary in [b1, b2]:
		for t: Dictionary in b["queue"]:
			keys[StaffLogic.task_key(t)] = true
			total += 1
	check((b1["queue"] as Array).size() <= 3, "la cola tiene como mucho 3 tareas")
	check(total == 4 and keys.size() == 4, "dos buzos no se reparten la misma tarea")
	Economy.advance(120.0)
	var all_ok := true
	for i in 4:
		all_ok = all_ok and float(GameState.get_slot(0, i)["health"]) > 0.95
	check(all_ok, "entre los dos cuidan los 4 corales")

	# El mantenimiento a mano sigue existiendo y quita la tarea de la cola
	_fresh()
	_build_corals("blando", 1)
	var b := _hire("buzo")
	GameState.get_slot(0, 0)["health"] = 0.5
	Economy.advance(0.25)
	check(GameState.maintain_coral(0, 0), "el mantenimiento a mano sigue existiendo")
	Economy.advance(0.25)
	check((b["queue"] as Array).is_empty(), "la tarea se quita de la cola si ya está hecha")


func _test_staff_oxygen() -> void:
	_fresh()
	_build_corals("blando", 1)
	var b := _hire("buzo")
	b["oxygen"] = 0.2
	GameState.get_slot(0, 0)["health"] = 0.5
	Economy.advance(0.25)
	check(b["state"] == "resting", "sin Cámara descansa donde está")
	var o0 := float(b["oxygen"])
	Economy.advance(60.0)
	var no_chamber := float(b["oxygen"]) - o0
	check(absf(no_chamber - 60.0 / (6.0 * 60.0)) < 0.01, "sin Cámara recupera el oxígeno en 6 min")

	_fresh()
	GameState.place_equipment("camara_descompresion", Vector2i(14, 20))
	_build_corals("blando", 1)
	var b2 := _hire("buzo")
	b2["oxygen"] = 0.2
	GameState.get_slot(0, 0)["health"] = 0.5
	Economy.advance(0.25)
	check(b2["state"] == "to_rest", "con Cámara va a descansar a ella")
	Economy.advance(5.0)
	check(b2["state"] == "resting", "llega a la Cámara y descansa")
	var o1 := float(b2["oxygen"])
	Economy.advance(30.0)
	check(absf((float(b2["oxygen"]) - o1) - 30.0 / (2.0 * 60.0)) < 0.01, "en la Cámara recupera el oxígeno en 2 min")
	Economy.advance(120.0)
	check(b2["state"] != "resting" and float(GameState.get_slot(0, 0)["health"]) > 0.95, "con el oxígeno lleno vuelve al trabajo y hace la tarea")


func _test_guide() -> void:
	_fresh()
	_build_corals("blando", 2)
	var base := GameState.base_group_payment("escolares")
	var g := _hire("guia")
	check(is_equal_approx(GameState.group_payment("escolares"), base * 1.15), "el Guía da +15 % al pago de los grupos")
	g["state"] = "resting"
	check(is_equal_approx(GameState.group_payment("escolares"), base), "un Guía descansando no da bonus")
	g["state"] = "idle"
	_hire("buzo", 1, "carismatico")
	check(is_equal_approx(GameState.group_payment("escolares"), base * 1.20), "Carismático suma +5 %")
	GameState.start_group("escolares")
	Economy.advance(1.0)
	check(g["state"] == "guiding", "el Guía acompaña al grupo")
	check(float(g["oxygen"]) < 1.0, "guiar gasta oxígeno")


func _test_workshop() -> void:
	_fresh()
	check(GameState.stage() == 1, "al empezar la etapa es 1")
	check(is_equal_approx(GameState.upgrade_price("formacion"), 400.0), "rango 1 del taller cuesta 400 en la etapa 1")
	check(GameState.buy_upgrade("formacion"), "comprar una mejora")
	check(GameState.workshop_rank("formacion") == 1, "la mejora sube de rango")
	check(is_equal_approx(GameState.upgrade_price("formacion"), 720.0), "rango 2 cuesta 400 x 1,8")
	var b := _hire("buzo")
	check(is_equal_approx(StaffLogic.work_seconds(b), 8.0 * 0.95), "Formación: -5 % tiempo de trabajo por rango (D1)")
	GameState.buy_upgrade("equipo_buceo")
	check(is_equal_approx(StaffLogic.walk_speed(b), 2.0 * 1.05), "Equipo de buceo: +5 % velocidad al caminar")
	GameState.buy_upgrade("kits")
	GameState.place_coral(0, 0, "blando")
	check(is_equal_approx(float(GameState.get_slot(0, 0)["build_left"]), 8.0 * 0.95), "Kits de despliegue: -5 % construcción")
	GameState.get_slot(0, 0)["build_left"] = 0.0
	GameState.buy_upgrade("preventivo")
	var h0 := float(GameState.get_slot(0, 0)["health"])
	Economy.advance(60.0)
	var lost := h0 - float(GameState.get_slot(0, 0)["health"])
	check(absf(lost - 0.96 / 40.0) < 0.001, "Mantenimiento preventivo: -4 % degradación")
	check(is_equal_approx(StaffLogic.rest_per_second(b, true), 1.0 / 120.0), "Cámara sin mejorar: 2 min")
	GameState.buy_upgrade("camara_mejorada")
	check(is_equal_approx(StaffLogic.rest_per_second(b, true), 1.1 / 120.0), "Cámara mejorada: +10 % descanso")
	for i in 10:
		GameState.buy_upgrade("formacion")
	check(GameState.workshop_rank("formacion") == 2 and GameState.upgrade_price("formacion") < 0.0, "en la etapa 1 el máximo es rango 2 (2 por etapa)")
	# En la etapa 2 se abren 2 rangos más y el precio sube x4,8
	_open_rooms(2)
	check(GameState.stage() == 2, "la sala 2 sube a la etapa 2")
	check(GameState.upgrade_max_rank("formacion") == 4, "en la etapa 2 el máximo es rango 4")
	check(is_equal_approx(GameState.upgrade_price("formacion"), 400.0 * pow(1.8, 2) * 4.8), "el precio escala con la etapa (x4,8)")


## Test permanente (ECONOMIA.md §14): contratar 1 buzo + 1 técnico se recupera en menos de 20 min.
func _test_staff_payback() -> void:
	var c := Scenarios.run("c", Scenarios.HIRE_MINUTE + 20)
	var d := Scenarios.run("d", Scenarios.HIRE_MINUTE + 20)
	var payback := Scenarios.payback_minute(d, c)
	check(payback > 0 and payback < 20, "contratar 1 buzo + 1 técnico se recupera en menos de 20 min (%d min)" % payback)


## Abre salas hasta `n` (con dinero de sobra y Atractivo forzado).
func _open_rooms(n: int) -> void:
	while GameState.rooms_open < n:
		var room := GameState.room_data(GameState.next_room())
		GameState.money = maxf(GameState.money, float(room["price"]) + 1_000_000.0)
		# Atractivo suficiente: rellenamos el arrecife de la sala 1 con corales "virtuales" sanos
		_force_attraction(float(room["min_attraction"]))
		check(GameState.open_room(), "abrir la sala %d" % GameState.next_room())


## Garantiza al menos `att` de Atractivo poniendo el mejor coral desbloqueado en todas las ranuras.
func _force_attraction(att: float) -> void:
	var best := "blando"
	for id: String in DataLoader.corals():
		var c: Dictionary = DataLoader.corals()[id]
		if GameState.is_unlocked(c) and int(c["tier"]) > int(DataLoader.corals()[best]["tier"]):
			best = id
	for r in GameState.reefs.size():
		for s in (GameState.reefs[r]["slots"] as Array).size():
			GameState.reefs[r]["slots"][s] = {"coral": best, "build_left": 0.0, "build_total": 1.0, "health": 1.0}
	# Si no llega (salas altas sin el tier siguiente), arrecifes al nivel máximo (PROPUESTA §17)
	if GameState.attraction_capacity() < att and GameState.rooms_open >= 10:
		for r in GameState.reefs.size():
			var levels := GameState.reef_levels(r)
			GameState.reefs[r]["level"] = levels.size()
			var slots: Array = GameState.reefs[r]["slots"]
			while slots.size() < int(levels[-1]["slots"]):
				slots.append({"coral": best, "build_left": 0.0, "build_total": 1.0, "health": 1.0})
		GameState.invalidate_cache()
	# Equipo de sobra (el de tier más alto desbloqueado) para que no haya penalización por exceso
	GameState.equipment = []
	var best_eq := {}
	for id: String in DataLoader.equipment_types():
		var e: Dictionary = DataLoader.equipment_types()[id]
		if e["resource"] != "rest" and GameState.is_unlocked(e) and (not best_eq.has(e["resource"]) or float(e["capacity"]) > float(DataLoader.equipment_types()[best_eq[e["resource"]]]["capacity"])):
			best_eq[e["resource"]] = id
	for res: String in ["light", "water", "electricity"]:
		var cap := float(DataLoader.equipment_types()[best_eq[res]]["capacity"])
		var used := GameState.resource_used(res) * 1.5 + GameState.resource_used("light") + GameState.resource_used("water")
		for i in int(ceil(used / cap)) + 1:
			GameState.equipment.append({"type": best_eq[res], "cell": Vector2i(1 + i % 5, 1 + i / 5), "health": 1.0})
	GameState.invalidate_cache()
	if GameState.attraction_capacity() < att:
		push_warning("_force_attraction: no llega a %s" % att)


## Las tablas §3-6 de ECONOMIA.md están en data/.
func _test_doc_tables() -> void:
	var corals_doc := {"cerebro": [3, 80, 43000, 120, 64, 51, 4], "gorgonia": [4, 450, 610000, 300, 315, 252, 6],
		"fuego": [5, 2800, 9200000, 600, 1680, 1340, 9], "luminiscente": [6, 18000, 140000000, 1200, 9000, 7200, 13]}  # T6: sala 13 (PROPUESTA §18)
	for id: String in corals_doc:
		var c := _coral(id)
		var v: Array = corals_doc[id]
		check(int(c["tier"]) == v[0] and float(c["attraction_per_second"]) == v[1] and float(c["price"]) == v[2] \
			and float(c["build_seconds"]) == v[3] and float(c["light"]) == v[4] and float(c["water"]) == v[5] and int(c["unlock_room"]) == v[6], "coral %s según §3" % id)
	var decays := [40, 50, 65, 80, 100, 120]
	for id: String in DataLoader.corals():
		var c: Dictionary = DataLoader.corals()[id]
		check(float(c["decay_minutes"]) == decays[int(c["tier"]) - 1], "degradación de %s según §3" % id)
	var eq_doc := {"proyector_solar": [320, 30000], "biofiltro": [260, 27000], "central_diesel": [240, 19000],
		"matriz_luminica": [1600, 430000], "depuradora_uv": [1300, 390000], "turbina_mareomotriz": [1200, 270000],
		"sol_artificial": [8400, 6400000], "planta_osmosis": [6700, 5600000], "planta_geotermica": [6200, 4000000],
		"aurora_abisal": [45000, 98000000], "pradera_posidonia": [36000, 86000000], "reactor_fusion": [33000, 61000000]}
	# PROPUESTA §18: capacidades de §4; precio por unidad x2,5 por tier respecto al T1 de su recurso.
	var t1_unit := {}
	for id: String in DataLoader.equipment_types():
		var e: Dictionary = DataLoader.equipment_types()[id]
		if int(e["tier"]) == 1 and e["resource"] != "rest":
			t1_unit[e["resource"]] = float(e["price"]) / float(e["capacity"])
	for id: String in eq_doc:
		var e: Dictionary = DataLoader.equipment_types()[id]
		var unit := float(e["price"]) / float(e["capacity"])
		var expected: float = float(t1_unit[e["resource"]]) * pow(2.5, int(e["tier"]) - 1)
		check(float(e["capacity"]) == eq_doc[id][0] and absf(unit - expected) / expected < 0.02, "equipo %s: capacidad §4, precio x2,5 por tier (§18)" % id)
	var rooms_doc := [[0, 0], [880, 4.5], [13000, 45], [28000, 140], [170000, 480], [380000, 1200], [2400000, 4000],
		[5400000, 9400], [12000000, 11000], [37000000, 38000], [81000000, 84000], [180000000, 92000],
		[560000000, 320000], [1200000000, 700000], [2700000000, 760000]]
	check(GameState.room_count() == 15, "15 salas")
	for i in rooms_doc.size():
		var room := GameState.room_data(i + 1)
		check(float(room["price"]) == rooms_doc[i][0] and float(room["min_attraction"]) == rooms_doc[i][1], "sala %d según §5" % (i + 1))
	var pay_doc := {"escolares": 180, "familias": 540, "cruceristas": 2640, "buceadores": 11900, "fotografos": 57600,
		"cientificos": 216000, "influencers": 780000, "vip": 2800000, "boda": 13400000, "congreso": 50000000,
		"documental": 216000000, "expedicion": 540000000}
	check(DataLoader.visitor_groups().size() == 12, "12 grupos")
	for id: String in pay_doc:
		var pay := GameState.base_group_payment(id)
		check(absf(pay - float(pay_doc[id])) / float(pay_doc[id]) < 0.02, "pago de %s ≈ %s (§6; calculado %.0f)" % [id, pay_doc[id], pay])


func _test_rooms() -> void:
	_fresh()
	check(GameState.rooms_open == 1 and GameState.reefs.size() == 1, "se empieza con la sala 1 y su arrecife")
	check(GameState.next_room() == 2, "la siguiente es la sala 2")
	check(not GameState.place_coral(0, 0, "cuerno_ciervo"), "el cuerno de ciervo está bloqueado hasta la sala 2")
	check(not GameState.place_equipment("panel_luz", Vector2i(0, 0)), "los equipos T2 están bloqueados hasta la sala 2")
	check(GameState.room_lock_reason() == "Falta Atractivo", "sin Atractivo no se abre la sala 2")
	_build_corals("blando", 2)
	GameState.money = 879.0
	check(GameState.room_lock_reason() == "Falta dinero", "sin dinero no se abre")
	check(is_equal_approx(GameState.next_room_progress(), 879.0 / 880.0), "progreso = el menor de dinero y Atractivo")
	GameState.money = 1000.0
	var stages := []
	Events.stage_changed.connect(func(o: int, n: int) -> void: stages.append([o, n]), CONNECT_ONE_SHOT)
	check(GameState.open_room(), "abrir la sala 2")
	check(is_equal_approx(GameState.money, 120.0), "abrir cobra el precio")
	check(GameState.reefs.size() == 2 and (GameState.reefs[1]["slots"] as Array).size() == 4, "la sala 2 trae un arrecife de 4 ranuras")
	check(stages == [[1, 2]], "abrir la sala 2 sube a la etapa 2 (aviso de sueldos)")
	check(GameState.is_unlocked(_coral("cuerno_ciervo")), "la sala 2 desbloquea el cuerno de ciervo")
	var room3_cell: Array = GameState.room_data(3)["reef_cell"]
	check(not GameState.is_cell_free(Vector2i(int(room3_cell[0]), int(room3_cell[1]))), "las casillas de salas futuras están reservadas")

	check(GameState.group_slots() == 1, "1 ranura de grupo al empezar")
	_open_rooms(3)
	check(GameState.group_slots() == 2, "la sala 3 da +1 ranura de grupo")
	_open_rooms(5)
	var cap_before := GameState.resource_capacity("water") / 1.1
	check(is_equal_approx(GameState.room_effect("water_capacity"), 0.10), "la sala 5 da +10 % de Agua")
	_open_rooms(15)
	check(GameState.group_slots() == 4, "salas 3, 7 y 11: 4 ranuras de grupo")
	check(GameState.stage() == 6, "con todas las salas la etapa es 6")
	check(GameState.next_room() == -1 and GameState.room_lock_reason() != "", "no hay más salas")
	check(is_equal_approx(GameState.room_effect("ticket"), 0.15) and is_equal_approx(GameState.room_effect("group_payment"), 0.10), "bonus de taquilla y pago de grupos")
	check(GameState.reefs.size() == 15, "15 arrecifes")


func _test_recycle_sell() -> void:
	_fresh()
	_build_corals("blando", 1)
	var m0 := GameState.money
	check(GameState.recycle_coral(0, 0), "reciclar un coral")
	check(is_equal_approx(GameState.money, m0 + 220.0 * 0.25), "reciclar devuelve el 25 %")
	check(GameState.get_slot(0, 0).is_empty(), "reciclar libera la ranura")
	_test_stars()
	var m1 := GameState.money
	var n := GameState.equipment.size()
	var b := _hire("tecnico")
	GameState.equipment[2]["health"] = 0.5
	Economy.advance(0.25)
	check(not (b["queue"] as Array).is_empty(), "el técnico tiene una tarea")
	var m2 := GameState.money
	check(GameState.sell_equipment(0), "vender un equipo")
	check(is_equal_approx(GameState.money, m2 + 150.0 * 0.5), "vender devuelve el 50 %")
	check(GameState.equipment.size() == n - 1, "el equipo desaparece")
	check((b["queue"] as Array).is_empty(), "los empleados sueltan las tareas de equipos al vender")
	Economy.advance(30.0)
	check(float(GameState.equipment[1]["health"]) > 0.95, "y vuelven a pedir la tarea correcta")


func _test_offers() -> void:
	_fresh()
	check(GameState.offers.size() == 4, "hay 4 ofertas")
	var all_ok := true
	for id in GameState.offers:
		all_ok = all_ok and id in GameState.unlocked_groups()
	check(all_ok, "las ofertas son de grupos desbloqueados")
	check(GameState.unlocked_groups() == ["escolares"], "al empezar solo están los Escolares")
	GameState.popularity = 30.0
	check(GameState.unlocked_groups().size() == 4, "con 30 ★ se desbloquean 4 grupos")
	_build_corals("blando", 4)
	GameState.offers = ["escolares", "familias", "familias", "familias"]
	check(GameState.accept_offer(0), "aceptar una oferta")
	check(GameState.offers.size() == 4 and GameState.active_groups.size() == 1, "la oferta aceptada se repone al momento")
	# Si ninguna oferta cabe, la siguiente que se genera sí cabe; y no se repiten si hay variedad.
	GameState.active_groups = []
	GameState.offers = ["familias", "familias", "familias"]
	GameState.reefs[0]["slots"][2] = {}
	GameState.reefs[0]["slots"][3] = {}
	GameState.refill_offers()
	check(GameState.offers[3] == "escolares", "si ninguna oferta cabe, se añade una que quepa")
	GameState.offers = []
	GameState.refill_offers()
	var distinct := {}
	for id in GameState.offers:
		distinct[id] = true
	check(distinct.size() == 4, "con 4 grupos desbloqueados las 4 ofertas son distintas")
	check(GameState.renew_offers(), "renovar es gratis")
	check(not GameState.renew_offers(), "después hay que esperar")
	Economy.advance(119.0)
	check(not GameState.renew_offers(), "a los 119 s aún no se puede")
	Economy.advance(1.5)
	check(GameState.renew_offers(), "a los 2 min se puede renovar otra vez")


func _test_workshop_unlock() -> void:
	_fresh()
	check(not GameState.workshop_unlocked, "el Taller está oculto al empezar")
	_build_corals("blando", 3)
	check(not GameState.workshop_unlocked, "con 3 corales sigue oculto")
	GameState.place_coral(0, 3, "blando")
	Economy.advance(0.25)
	check(GameState.workshop_unlocked, "con 4 corales aparece el Taller")
	_fresh()
	_build_corals("blando", 1)
	GameState.get_slot(0, 0)["health"] = 0.45
	Economy.advance(0.25)
	check(GameState.workshop_unlocked, "con la primera alerta de cuidados aparece el Taller")


func _test_salary_stage() -> void:
	# PROPUESTA §18: sueldo base = 1,5 % del ingreso bruto medio (media móvil de 1 h), mínimo 25.
	_fresh()
	var b := _hire("buzo")
	check(is_equal_approx(StaffLogic.employee_salary(b), 25.0), "sin ingresos: sueldo mínimo 25 $/min")
	_open_rooms(2)
	check(is_equal_approx(StaffLogic.employee_salary(b), 25.0), "abrir salas ya no sube los sueldos de golpe")
	GameState.money = 0.0
	_build_corals("blando", 4)
	var target := 0.015 * GameState.gross_income_per_minute()
	GameState.salary_base = 25.0
	StaffLogic.update_salary_base(60.0)
	var expected := 25.0 + (maxf(25.0, target) - 25.0) * 60.0 / 3600.0
	check(is_equal_approx(GameState.salary_base, expected), "el sueldo se acerca poco a poco al 1,5 %% del ingreso (1/60 en 1 min)")
	GameState.salary_base = 2000.0
	StaffLogic.update_salary_base(3600.0)
	check(is_equal_approx(GameState.salary_base, maxf(25.0, target)), "en 1 h llega al 1,5 %% del ingreso bruto")
	check(is_equal_approx(GameState.salaries_per_minute(), StaffLogic.employee_salary(b)), "los gastos usan el sueldo actual")
	var cand := StaffLogic.make_candidate("buzo", 1, "")
	check(is_equal_approx(StaffLogic.hire_cost(cand), 30.0 * StaffLogic.salary_for("buzo", 1, "")), "contratar = 30 x sueldo actual")


func _test_cache() -> void:
	_fresh()
	_build_corals("blando", 2)
	var plain := GameState.attraction_capacity()
	GameState.begin_cache()
	var cached := GameState.attraction_capacity()
	GameState.get_slot(0, 0)["health"] = 0.1
	var stale := GameState.attraction_capacity()
	GameState.end_cache()
	check(plain == cached and stale == cached, "dentro de un tick la caché devuelve el mismo valor")
	check(GameState.attraction_capacity() < plain, "fuera de un tick no hay caché")


## PROPUESTA §19: estrellas de coral.
func _test_stars() -> void:
	_fresh()
	_build_corals("blando", 1)
	var att := GameState.attraction_capacity()
	var upkeep := GameState.upkeep_attraction()
	check(GameState.coral_stars(GameState.get_slot(0, 0)) == 0, "un coral nuevo no tiene estrellas")
	check(is_equal_approx(GameState.coral_star_price(0, 0), 0.5 * 220.0), "la 1.ª estrella cuesta 0,5 x el coral")
	var m0 := GameState.money
	check(GameState.upgrade_coral_star(0, 0), "subir una estrella")
	check(is_equal_approx(GameState.money, m0 - 110.0), "cobra la estrella")
	check(is_equal_approx(GameState.attraction_capacity(), att * 1.2), "+20 % de Atractivo por estrella")
	check(is_equal_approx(GameState.upkeep_attraction(), upkeep * 1.2), "el mantenimiento sigue al Atractivo")
	GameState.money = 1e9
	var costs := [220.0, 440.0, 880.0, 1760.0]
	for k in 4:
		check(is_equal_approx(GameState.coral_star_price(0, 0), costs[k]), "estrella %d: precio" % (k + 2))
		GameState.upgrade_coral_star(0, 0)
	check(GameState.coral_stars(GameState.get_slot(0, 0)) == 5 and GameState.coral_star_price(0, 0) < 0.0, "5 estrellas como máximo")
	check(is_equal_approx(GameState.attraction_capacity(), att * 2.0), "5 estrellas = x2 de Atractivo")
	var invested := 220.0 * (1.0 + 0.5 + 1.0 + 2.0 + 4.0 + 8.0)
	check(is_equal_approx(GameState.coral_recycle_refund(0, 0), invested * 0.25), "reciclar devuelve el 25 % de todo lo invertido")
	check(SaveSystem.save_game(), "guardar con estrellas")
	GameState.reset()
	SaveSystem.load_game()
	check(GameState.coral_stars(GameState.get_slot(0, 0)) == 5, "las estrellas se guardan")
	SaveSystem.delete_save()


func _test_reef_levels() -> void:
	_fresh()
	check(GameState.reef_level(0) == 1 and (GameState.reefs[0]["slots"] as Array).size() == 4, "nivel 1 = 4 ranuras")
	var room2 := float(GameState.room_data(2)["price"])
	check(is_equal_approx(GameState.reef_upgrade_price(0), 0.10 * room2), "nivel 2 cuesta el 10 % de la sala siguiente (§19)")
	_build_corals("blando", 4)
	check(GameState.upgrade_reef(0), "mejorar el arrecife a nivel 2")
	check((GameState.reefs[0]["slots"] as Array).size() == 6, "nivel 2 = 6 ranuras")
	check(GameState.get_slot(0, 3).get("coral", "") == "blando", "los corales se conservan al mejorar")
	check(GameState.reef_upgrade_lock_reason(0).begins_with("Requiere investigación"), "el nivel 3 requiere Densidad de arrecife")
	# Las ranuras quedan dentro de la plataforma y no se solapan
	var inside := true
	var cell: Vector2i = GameState.reefs[0]["cell"]
	for s in 6:
		var p := GameState.slot_position(0, s)
		inside = inside and p.x > cell.x - 0.5 and p.x < cell.x + 1.5 and p.y > cell.y - 0.5 and p.y < cell.y + 1.5
	check(inside, "las 6 ranuras caben en la plataforma")
	check(GameState.slot_position(0, 0) != GameState.slot_position(0, 1), "las ranuras no se solapan")
	_open_rooms(4)
	check(GameState.research_unlocked("densidad_arrecife"), "Densidad de arrecife desbloqueada en la sala 4 (provisional)")
	GameState.money = 1e12
	check(GameState.upgrade_reef(0) and GameState.upgrade_reef(0), "niveles 3 y 4")
	check((GameState.reefs[0]["slots"] as Array).size() == 10, "nivel 4 = 10 ranuras")
	check(not GameState.upgrade_reef(0) and GameState.reef_upgrade_lock_reason(0) == "Nivel máximo", "no hay nivel 5")
	check(is_equal_approx(GameState.reef_upgrade_price(1), 0.10 * float(GameState.room_data(3)["price"])), "el arrecife de la sala 2 usa el precio de la sala 3")
	GameState.reefs[1]["level"] = 2
	check(is_equal_approx(GameState.reef_upgrade_price(1), 0.25 * float(GameState.room_data(3)["price"])), "nivel 3 = 25 %")
	GameState.reefs[1]["level"] = 3
	check(is_equal_approx(GameState.reef_upgrade_price(1), 0.50 * float(GameState.room_data(3)["price"])), "nivel 4 = 50 %")
	GameState.reefs[1]["level"] = 1
	# Un buzo atiende las ranuras nuevas
	_fresh()
	_build_corals("blando", 4)
	GameState.upgrade_reef(0)
	GameState.place_coral(0, 5, "blando")
	GameState.get_slot(0, 5)["build_left"] = 0.0
	GameState.get_slot(0, 5)["health"] = 0.5
	_hire("buzo")
	Economy.advance(40.0)
	check(float(GameState.get_slot(0, 5)["health"]) > 0.95, "el buzo cuida los corales de las ranuras nuevas")
	# Guardado
	check(SaveSystem.save_game(), "guardar con arrecife de nivel 2")
	GameState.reset()
	SaveSystem.load_game()
	check(GameState.reef_level(0) == 2 and (GameState.reefs[0]["slots"] as Array).size() == 6, "el nivel del arrecife se guarda")
	SaveSystem.delete_save()


func _test_platforms() -> void:
	_fresh()
	check(GameState.equipment_platforms() == 6 and GameState.platforms_used() == 3, "sala 1: 6 plataformas, 3 ocupadas")
	for i in 3:
		check(GameState.place_equipment("foco_led", GameState.free_platform_cell()), "colocar equipo %d" % (i + 4))
	check(GameState.equipment_lock_reason("foco_led") == "Sin plataformas libres", "con 6 equipos no caben más")
	check(GameState.free_platform_cell() == Vector2i(-1, -1), "no queda plataforma libre")
	check(GameState.place_equipment("camara_descompresion", Vector2i(6, 0)), "la Cámara no ocupa plataforma")
	GameState.sell_equipment(0)
	check(GameState.place_equipment("foco_led", GameState.free_platform_cell()), "al vender queda una plataforma libre")
	_open_rooms(2)
	check(GameState.equipment_platforms() == 12, "cada sala da 6 plataformas más")
	check(GameState.platforms_used() <= GameState.equipment_platforms(), "al abrir la sala, los equipos sueltos pasan a plataformas")
	GameState.equipment = []
	GameState.invalidate_cache()
	var pad := GameState.free_platform_cell(Vector2i(10, 14))
	check(pad in GameState.annex_cells(2), "la plataforma libre más cercana es la del anexo de la sala 2")
	# Una Cámara encima de una plataforma nueva se aparta al subir la sala de nivel.
	_fresh()
	var extra: Vector2i = GameState.annex_cells(1)[6]
	check(GameState.place_equipment("camara_descompresion", extra), "la Cámara puede ir donde aún no hay plataforma")
	GameState.money = 1e9
	GameState.upgrade_room(1)
	check(GameState.platform_cells().has(extra) and GameState.equipment_at(extra) == -1, "al subir de nivel la sala, la Cámara deja libre la plataforma nueva")
	check(GameState.room_platforms(1) == 8, "8 plataformas en la sala 1 de nivel 2")
	# Migración (§19): equipos fuera de plataforma pasan a la libre más cercana; si no cabe, se devuelve su precio.
	_fresh()
	var d := GameState.to_dict()
	var eq: Array = d["equipment"]
	eq[0]["cell"] = [0, 0]
	for i in 5:
		eq.append({"type": "foco_led", "cell": [i, 1], "health": 1.0})
	var m0 := float(d["money"])
	GameState.from_dict(d)
	var ok := true
	for e: Dictionary in GameState.equipment:
		ok = ok and GameState.platform_cells().has(e["cell"])
	check(ok and GameState.equipment.size() == 6, "migración: los 6 equipos que caben quedan en plataformas")
	check(is_equal_approx(GameState.money, m0 + 2.0 * float(DataLoader.equipment_types()["foco_led"]["price"])), "los que no caben se devuelven a precio completo")


## PROPUESTA §17: con exceso de Luz/Agua el mantenimiento y la factura bajan (nunca atasca).
func _test_overload_never_traps() -> void:
	_fresh()
	_build_corals("blando", 4)
	GameState.equipment = []
	check(GameState.cashflow_per_minute() >= 0.0, "sin equipos el flujo no es negativo (paga lo que rinde y lo que se sirve)")
	check(is_equal_approx(GameState.resource_bill_per_minute(), 0.0), "sin capacidad no hay factura")


func _test_fire() -> void:
	_fresh()
	var b := _hire("buzo")
	_hire("tecnico")
	check(StaffLogic.fire(int(b["id"])), "despedir")
	check(GameState.staff.size() == 1 and is_equal_approx(GameState.salaries_per_minute(), 25.0), "despedir quita el sueldo")


func _test_room_levels_marketing() -> void:
	# PROPUESTA §18
	_fresh()
	_build_corals("blando", 4)
	var att := GameState.attraction_capacity()
	var next_price := float(GameState.room_data(2)["price"])
	check(GameState.room_level(1) == 1 and is_equal_approx(GameState.room_level_price(1), 0.10 * next_price), "sala 1: el nivel 2 cuesta el 10 % de la sala 2 (§19)")
	GameState.money = 1e6
	check(GameState.upgrade_room(1), "subir la sala 1 a nivel 2")
	check(is_equal_approx(GameState.attraction_capacity(), att * 1.1), "+10 %% de Atractivo de la sala")
	check(GameState.equipment_platforms() == 8, "+2 plataformas por nivel")
	check(is_equal_approx(GameState.room_level_price(1), 0.25 * next_price), "nivel 3 = 25 % de la sala siguiente")
	check(GameState.upgrade_room(1) and is_equal_approx(GameState.room_level_price(1), 0.50 * next_price), "nivel 4 = 50 %")
	check(GameState.upgrade_room(1) and not GameState.upgrade_room(1), "4 niveles como máximo")
	_open_rooms(2)
	check(is_equal_approx(GameState.room_level_price(2), 0.10 * float(GameState.room_data(3)["price"])), "el precio sigue a la sala siguiente")
	var last := GameState.room_count()
	check(is_equal_approx(GameState.level_reference_price(last), float(GameState.room_data(last)["price"])), "la última sala usa su propio precio")
	var ticket := GameState.ticket_income_per_minute()
	var price := GameState.marketing_price()
	check(GameState.buy_marketing() and is_equal_approx(GameState.ticket_income_per_minute(), ticket * 1.02), "marketing: +2 %% de taquilla")
	check(is_equal_approx(GameState.marketing_price(), price * 1.5), "marketing: precio x1,5 por nivel")
	check(SaveSystem.save_game(), "guardar con niveles de sala y marketing")
	GameState.reset()
	SaveSystem.load_game()
	check(GameState.room_level(1) == 4 and GameState.marketing_level == 1, "niveles de sala y marketing se guardan")
	SaveSystem.delete_save()
	# Ventajas de prestigio (provisional)
	GameState.perks = {"start_rooms": 1, "attraction": 0.05}
	GameState.reset()
	check(GameState.rooms_open == 2 and GameState.reefs.size() == 2, "ventaja: empezar con la sala 2 abierta")
	GameState.perks = {}
	GameState.reset()


func _test_save_load() -> void:
	_fresh()
	GameState.add_science(5)
	GameState.place_coral(0, 2, "blando")
	_build_corals("blando", 2)
	check(GameState.start_group("escolares"), "grupo aceptado antes de guardar")
	StaffLogic.hire(StaffLogic.make_candidate("buzo", 2, "manitas"))
	GameState.buy_upgrade("formacion")
	check(SaveSystem.save_game(), "save_game escribe")
	GameState.reset()
	check(SaveSystem.load_game(), "load_game lee")
	check(is_equal_approx(GameState.science, 5.0), "la ciencia se restaura")
	check(GameState.get_slot(0, 2).get("coral", "") == "blando", "los corales se restauran")
	check(GameState.active_groups.size() == 1, "los grupos activos se restauran")
	check(GameState.equipment.size() == 3, "los equipos se restauran")
	check(GameState.staff.size() == 1 and int(GameState.staff[0]["rank"]) == 2 and GameState.staff[0]["trait"] == "manitas", "los empleados se restauran")
	check(GameState.workshop_rank("formacion") == 1, "las mejoras del taller se restauran")
	var v4 := SaveSystem.migrate({"version": 4, "state": {"reefs": [{"type": "arrecife_basico", "cell": [9, 9], "slots": []}], "equipment": [{"type": "foco_led", "cell": [12, 9]}], "staff": [{"role": "buzo", "pos": [10, 12]}]}})
	var st: Dictionary = v4["state"]
	check(st["reefs"][0]["cell"] == [14, 14] and st["equipment"][0]["cell"] == [17, 14] and st["staff"][0]["pos"] == [15.0, 17.0], "migración v4 -> v5: todo se desplaza +5 casillas")

	var migrated := SaveSystem.migrate({"version": 1, "state": {"money": 50}})
	check(int(migrated["version"]) == SaveSystem.SAVE_VERSION, "migrate sube la versión")
	GameState.from_dict(migrated["state"])
	check(GameState.reefs.size() >= 1, "un guardado v1 conserva el arrecife inicial")
	GameState.equipment = []
	GameState.from_dict({"money": 10, "reefs": [{"type": "arrecife_basico", "cell": [9, 9], "slots": [{"coral": "blando", "build_left": 0}]}]})
	check(GameState.equipment.size() == 3, "un guardado v2 recibe los equipos iniciales")
	check(float(GameState.get_slot(0, 0)["health"]) == 1.0, "un guardado v2 pone salud 100 % a sus corales")
	SaveSystem.delete_save()
	GameState.reset()


func _test_format() -> void:
	check(UI.fmt(999) == "999", "formato < 1000")
	check(UI.fmt(1500) == "1,5 K", "formato K (coma decimal)")
	check(UI.fmt(2500000) == "2,5 M", "formato M")
	check(UI.fmt(43000) == "43,0 K", "formato 43,0 K")
	check(UI.fmt(1e9) == "1,0 B", "formato B")
	check(UI.fmt(0.5) == "0,5", "formato decimal < 1")
	check(UI.fmt(999960) == "1,0 M", "999,96 K redondea a 1,0 M")
	check(UI.fmt_time(75) == "1:15", "formato tiempo")
