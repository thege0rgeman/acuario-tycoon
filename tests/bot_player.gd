extends RefCounted
## Jugador-bot que juega sobre la lógica real (GameState + Economy + StaffLogic).
## Toma decisiones cada DECISION_SECONDS de juego. Reglas inspiradas en tools/sim_economia.py:
##   - Abre la siguiente sala en cuanto puede.
##   - Acepta la oferta que más paga entre las que caben; si no cabe ninguna, renueva.
##   - Llena cada ranura vacía con el coral que mejor se amortiza (coral + equipos que necesite),
##     si se amortiza en < patience() min (la mitad del tiempo que falta para la siguiente sala, mínimo 45). Si le falta Atractivo para la siguiente sala, compra el
##     que más Atractivo da de los que puede pagar. Sin ranuras libres, sustituye el coral de peor
##     tier por uno mejor con el mismo criterio (reciclando el viejo).
##   - Compra equipos para que Luz, Agua y Electricidad no pasen del 100 %: la opción más
##     barata que cubra lo que falte con como mucho MAX_UNITS equipos (como haría una persona).
##   - Contrata buzos (1 por cada 8 corales), técnicos (1 por cada 10 equipos) y un Guía si
##     el sueldo cabe en el staff_target_ratio (10 %) del ingreso bruto (§7).
##   - Con las plataformas de equipos llenas, vende el equipo más débil y pone uno de tier superior.
##   - Mejora arrecifes (más ranuras) si las ranuras nuevas se amortizan en < PATIENCE min,
##     salvo que esté ahorrando para la siguiente sala (Atractivo cubierto y la puede pagar en
##     < SAVE_MINUTES min de ingreso): entonces no gasta en corales ni arrecifes.
##   - Despide al empleado más caro si los sueldos pasan del FIRE_RATIO del ingreso bruto.
##   - Hace a mano el mantenimiento que no cubren sus empleados (salud < 50 %).
##   - Compra mejoras del taller que cuesten menos de 5 min de ingreso.
##   - PROPUESTA §18: sube niveles de sala y la Campaña de marketing si se amortizan en
##     < PATIENCE min (o si necesita plataformas), salvo que esté ahorrando para la sala.
##   - PROPUESTA §19: sube estrellas de coral (+20 % de Atractivo cada una) con el mismo criterio
##     de paciencia, y pone cada equipo en una plataforma libre (la más cercana a su sala).
##   - Cuenta en `purchases` cada decisión en la que ha gastado dinero (para medir días sin compras).

const DataLoader = preload("res://scripts/core/data_loader.gd")
const StaffLogic = preload("res://scripts/core/staff_logic.gd")

const DECISION_SECONDS := 5
# Parámetros del simulador de ECONOMIA.md (tools/sim_economia.py)
const UTIL := 0.7
const TAQ := 0.35
const UPKEEP := 0.30
const PATIENCE := 45.0  # paciencia mínima (min)
const GROUP_BONUS := [1.0, 1.1, 1.2, 1.3, 1.4, 1.5]
const MAX_UNITS := 3
const SAVE_MINUTES := 30.0
const FIRE_RATIO := 0.2
const CORALS_PER_DIVER := 8
const EQUIPMENT_PER_TECH := 10

## Calibración: se comporta como si siempre le faltara Atractivo (crece en cuanto puede).
var always_grow := false
## Calibración: las salas las abre el calendario, no el bot.
var auto_open := true
## Minutos que faltan para la siguiente sala, si los fija la simulación (calibración: hasta la
## fecha del calendario). Si es < 0, se estiman como (precio - dinero) / ingreso neto.
var minutes_to_next_room := -1.0
## Dinero justo antes de abrir la última sala (para separar "ahorrado" de "parado").
var money_before_open := 0.0
## Número de decisiones con alguna compra (abrir sala, corales, equipos, mejoras, contratar...).
var purchases := 0
## Dinero gastado en todo menos abrir salas y mantenimiento manual (corales, equipos, mejoras, plantilla...).
var spent := 0.0


func setup() -> void:
	GameState.reset()


## Una decisión del bot (llamar cada DECISION_SECONDS).
func decide() -> void:
	var before := GameState.money
	if auto_open and GameState.room_lock_reason() == "":
		money_before_open = GameState.money
		GameState.open_room()
	accept_groups()
	_manual_maintenance()
	var bought := GameState.money < before
	before = GameState.money
	if not _saving_for_room():
		_upgrade_reefs()
		_buy_corals()
		_upgrade_rooms()
		_buy_stars()
		_buy_marketing()
	_ensure_infrastructure()
	_recover()
	_fire()
	_hire()
	_buy_upgrades()
	if bought or GameState.money < before:
		purchases += 1
	spent += maxf(0.0, before - GameState.money)


## Paciencia (min) de un jugador real: compra una mejora si se amortiza en menos de la mitad del
## tiempo que le falta para la siguiente sala, con un mínimo de PATIENCE.
func patience() -> float:
	var minutes := minutes_to_next_room
	if minutes < 0.0:
		var n := GameState.next_room()
		if n < 0:
			return INF  # todas las salas abiertas: cualquier mejora vale la pena
		var missing := float(GameState.room_data(n)["price"]) - GameState.money
		minutes = maxf(0.0, missing) / maxf(1.0, GameState.net_per_minute())
	return maxf(PATIENCE, 0.5 * minutes)


## Valor por minuto de 1 Atractivo/s extra sin mantenimiento (bonus de nivel de sala).
func _attraction_value() -> float:
	var t := clampi(GameState.stage() - 1, 0, GROUP_BONUS.size() - 1)
	return GameState.econ("R") * (UTIL * GROUP_BONUS[t] + (1.0 - UTIL) * TAQ) * GameState.marketing_multiplier()


func _upgrade_rooms() -> void:
	for attempt in 4:
		var best := -1
		var best_payback := INF
		for n in range(1, GameState.rooms_open + 1):
			var price := GameState.room_level_price(n)
			if price < 0.0 or price > GameState.money:
				continue
			var att := 0.0
			for slot: Dictionary in GameState.reefs[n - 1]["slots"]:
				att += GameState.coral_attraction(slot)
			var gain := 0.1 * att * _attraction_value()
			var payback := price / maxf(gain, 1e-9)
			# Plataformas llenas: también vale la pena por las 2 plataformas nuevas.
			if _free_platforms() <= 0 and price < 0.1 * GameState.money:
				payback = minf(payback, PATIENCE * 0.5)
			if payback < best_payback:
				best_payback = payback
				best = n
		if best < 0 or best_payback >= patience():
			return
		GameState.upgrade_room(best)


## Estrellas de coral: la que antes se amortiza, mientras sea en menos de patience() min.
func _buy_stars() -> void:
	for attempt in 20:
		var best := Vector2i(-1, -1)
		var best_payback := INF
		var mult := GameState.production_multiplier()
		var bonus := float(DataLoader.coral_stars().get("attraction_bonus", 0.0))
		for r in GameState.reefs.size():
			var room_mult := GameState.room_attraction_multiplier(r + 1)
			for s in (GameState.reefs[r]["slots"] as Array).size():
				var price := GameState.coral_star_price(r, s)
				if price < 0.0 or price > GameState.money:
					continue
				var slot := GameState.get_slot(r, s)
				if not GameState.is_built(slot):
					continue
				var gain := _gain(str(slot["coral"])) * bonus * room_mult * mult
				var payback := price / maxf(gain, 1e-9)
				if payback < best_payback:
					best_payback = payback
					best = Vector2i(r, s)
		if best.x < 0 or best_payback >= patience():
			return
		GameState.upgrade_coral_star(best.x, best.y)


func _buy_marketing() -> void:
	for attempt in 5:
		var price := GameState.marketing_price()
		if price > GameState.money:
			return
		var gain := _gross_income() * GameState.econ("marketing_bonus_per_level") / GameState.marketing_multiplier()
		if price / maxf(gain, 1e-9) >= patience():
			return
		GameState.buy_marketing()


## Atascado (producción hundida por exceso y sin dinero para equipos): recicla el coral que más
## consume hasta que vuelva a caber en la capacidad instalada.
func _recover() -> void:
	for attempt in 10:
		if GameState.production_multiplier() >= 0.9:
			return
		var worst := Vector2i(-1, -1)
		var worst_use := 0.0
		for r in GameState.reefs.size():
			for s in (GameState.reefs[r]["slots"] as Array).size():
				var slot := GameState.get_slot(r, s)
				if not slot.is_empty():
					var c: Dictionary = DataLoader.corals()[slot["coral"]]
					if float(c["light"]) > worst_use:
						worst_use = float(c["light"])
						worst = Vector2i(r, s)
		if worst.x < 0:
			return
		GameState.recycle_coral(worst.x, worst.y)
		_ensure_infrastructure()


## Ahorra para la sala si ya tiene el Atractivo y le falta poco dinero.
func _saving_for_room() -> bool:
	var n := GameState.next_room()
	if n < 0 or _need_attraction():
		return false
	var missing := float(GameState.room_data(n)["price"]) - GameState.money
	var net := maxf(1.0, GameState.net_per_minute())
	return missing / net < SAVE_MINUTES


func _upgrade_reefs() -> void:
	# El arrecife de menor nivel primero.
	var best_r := -1
	for r in GameState.reefs.size():
		if GameState.reef_upgrade_price(r) < 0.0:
			continue
		if best_r < 0 or GameState.reef_level(r) < GameState.reef_level(best_r):
			best_r = r
	if best_r < 0:
		return
	var reason := GameState.reef_upgrade_lock_reason(best_r)
	if reason != "" and reason != "Falta dinero":
		return
	var coral := _best_payback_coral()
	if coral == "":
		return
	var c: Dictionary = DataLoader.corals()[coral]
	var price := GameState.reef_upgrade_price(best_r)
	var total := price + 2.0 * (float(c["price"]) + _infra_cost_for(coral, {}))
	if GameState.money < total:
		return
	if total / (2.0 * _gain(coral)) < patience() or _need_attraction():
		GameState.upgrade_reef(best_r)


## Coral con mejor amortización (precio + equipos) para una ranura vacía.
func _best_payback_coral() -> String:
	var best := ""
	var best_payback := INF
	for id: String in DataLoader.corals():
		var c: Dictionary = DataLoader.corals()[id]
		if not GameState.is_unlocked(c) or _gain(id) <= 0.0:
			continue
		var payback := (float(c["price"]) + _infra_cost_for(id, {})) / _gain(id)
		if payback < best_payback:
			best_payback = payback
			best = id
	return best


func _fire() -> void:
	var gross := _gross_income()
	while not GameState.staff.is_empty() and GameState.salaries_per_minute() > FIRE_RATIO * gross:
		var worst: Dictionary = GameState.staff[0]
		for e: Dictionary in GameState.staff:
			if StaffLogic.employee_salary(e) > StaffLogic.employee_salary(worst):
				worst = e
		StaffLogic.fire(int(worst["id"]))


func accept_groups() -> void:
	while GameState.active_groups.size() < GameState.group_slots():
		var best := -1
		var best_pay := 0.0
		for i in GameState.offers.size():
			var id := str(GameState.offers[i])
			if GameState.group_lock_reason(id) == "" and GameState.group_payment(id) > best_pay:
				best = i
				best_pay = GameState.group_payment(id)
		if best >= 0:
			GameState.accept_offer(best)
		else:
			GameState.renew_offers()
			return


func _manual_maintenance() -> void:
	var has_diver := _count_role("buzo") > 0
	var has_tech := _count_role("tecnico") > 0
	for r in GameState.reefs.size():
		for s in (GameState.reefs[r]["slots"] as Array).size():
			var slot := GameState.get_slot(r, s)
			if GameState.is_built(slot) and GameState.needs_care(float(slot["health"])) and not has_diver:
				GameState.maintain_coral(r, s)
	for i in GameState.equipment.size():
		if GameState.needs_care(float(GameState.equipment[i]["health"])) and not has_tech:
			GameState.maintain_equipment(i)


# --- Corales ------------------------------------------------------------------

## Ganancia por minuto estimada de un coral (fórmula de sim_economia.py).
func _gain(coral_id: String) -> float:
	var c: Dictionary = DataLoader.corals()[coral_id]
	var t := int(c["tier"]) - 1
	return float(c["attraction_per_second"]) * GameState.econ("R") * (UTIL * GROUP_BONUS[t] + (1.0 - UTIL) * TAQ - UPKEEP)


func _need_attraction() -> bool:
	if always_grow:
		return true
	var n := GameState.next_room()
	return n > 0 and GameState.attraction_capacity() < float(GameState.room_data(n)["min_attraction"])


func _buy_corals() -> void:
	for attempt in 12:
		var target := _empty_slot()
		var replacing := false
		if target.x < 0:
			target = _worst_slot()
			replacing = true
		if target.x < 0:
			return
		var slot := GameState.get_slot(target.x, target.y)
		var old_tier := int(DataLoader.corals()[slot["coral"]]["tier"]) if replacing else 0
		var need_att := _need_attraction()
		var best := ""
		var best_score := INF
		for id: String in DataLoader.corals():
			var c: Dictionary = DataLoader.corals()[id]
			if not GameState.is_unlocked(c) or int(c["tier"]) <= old_tier:
				continue
			var gain := _gain(id) - (_gain(str(slot["coral"])) * GameState.star_multiplier(slot) if replacing else 0.0)
			if gain <= 0.0:
				continue
			var refund := GameState.coral_recycle_refund(target.x, target.y) if replacing else 0.0
			var total := float(c["price"]) + _infra_cost_for(id, slot) - refund
			if total > GameState.money:
				continue
			var payback := total / gain
			# Con prisa por la sala: el que más Atractivo da; si no, el que antes se amortiza.
			var score := -float(c["attraction_per_second"]) if need_att else payback
			if not need_att and payback >= patience():
				continue
			if score < best_score:
				best_score = score
				best = id
		if best == "":
			return
		if replacing:
			GameState.recycle_coral(target.x, target.y)
		GameState.place_coral(target.x, target.y, best)
		_ensure_infrastructure()


func _empty_slot() -> Vector2i:
	for r in GameState.reefs.size():
		for s in (GameState.reefs[r]["slots"] as Array).size():
			if GameState.get_slot(r, s).is_empty():
				return Vector2i(r, s)
	return Vector2i(-1, -1)


## Ranura del coral de tier más bajo (si hay alguno peor que el mejor desbloqueado).
func _worst_slot() -> Vector2i:
	var best_tier := 1
	for id: String in DataLoader.corals():
		if GameState.is_unlocked(DataLoader.corals()[id]):
			best_tier = maxi(best_tier, int(DataLoader.corals()[id]["tier"]))
	var worst := Vector2i(-1, -1)
	var worst_tier := best_tier
	for r in GameState.reefs.size():
		for s in (GameState.reefs[r]["slots"] as Array).size():
			var slot := GameState.get_slot(r, s)
			var t := int(DataLoader.corals()[slot["coral"]]["tier"])
			if t < worst_tier:
				worst_tier = t
				worst = Vector2i(r, s)
	return worst


# --- Infraestructura ------------------------------------------------------------

func _free_platforms() -> int:
	return GameState.equipment_platforms() - GameState.platforms_used()


## Opción más barata para cubrir `missing` de un recurso con <= MAX_UNITS equipos y sin
## pasar de las plataformas libres: { "type": id, "count": n, "cost": $ }.
## Si ninguna cabe, el tier más alto (y habrá que vender equipos débiles para hacerle sitio).
func _cheapest_cover(resource: String, missing: float) -> Dictionary:
	var limit := mini(MAX_UNITS, _free_platforms())
	var best := {}
	var top := {}
	for id: String in DataLoader.equipment_types():
		var e: Dictionary = DataLoader.equipment_types()[id]
		if e["resource"] != resource or not GameState.is_unlocked(e):
			continue
		var n := int(ceil(missing / float(e["capacity"])))
		var option := {"type": id, "count": n, "cost": n * float(e["price"])}
		if top.is_empty() or int(e["tier"]) > int(DataLoader.equipment_types()[top["type"]]["tier"]):
			top = option
		if n <= limit and (best.is_empty() or float(option["cost"]) < float(best["cost"])):
			best = option
	return best if not best.is_empty() else top


## Coste de los equipos que harán falta para un coral nuevo (sustituyendo a `replaced`).
func _infra_cost_for(coral_id: String, replaced: Dictionary) -> float:
	var c: Dictionary = DataLoader.corals()[coral_id]
	var light := float(c["light"])
	var water := float(c["water"])
	if not replaced.is_empty():
		var old: Dictionary = DataLoader.corals()[replaced["coral"]]
		light -= float(old["light"])
		water -= float(old["water"])
	var settings := DataLoader.equipment_settings()
	var elec := light * float(settings.get("electricity_per_light", 0)) + water * float(settings.get("electricity_per_water", 0))
	var cost := 0.0
	var free := _free_platforms()
	for pair: Array in [["light", light], ["water", water], ["electricity", elec]]:
		var spare := GameState.resource_capacity(pair[0]) - GameState.resource_used(pair[0])
		var missing := float(pair[1]) - spare
		if missing <= 0.0:
			continue
		var cover := _cheapest_cover(pair[0], missing)
		if cover.is_empty():
			return INF
		var n := int(cover["count"])
		if n > free:
			# Hay que vender equipos más débiles para hacer sitio; si no los hay, no se puede.
			var cap := float(DataLoader.equipment_types()[cover["type"]]["capacity"])
			if _weaker_equipment_count(cap) < n - free:
				return INF
			free = 0
		else:
			free -= n
		cost += float(cover["cost"])
	return cost


## Equipos (sin contar la Cámara) con menos capacidad que `cap`: candidatos a venderse.
func _weaker_equipment_count(cap: float) -> int:
	var n := 0
	for i in GameState.equipment.size():
		var d := GameState.equipment_data(i)
		if d["resource"] != "rest" and float(d["capacity"]) < cap:
			n += 1
	return n


func _ensure_infrastructure() -> void:
	# Primero la Electricidad: si falta, focos y filtros rinden menos y parece que falta Luz/Agua.
	for res: String in ["electricity", "light", "water"]:
		for attempt in 6:
			var missing := GameState.resource_used(res) - GameState.resource_capacity(res)
			if missing <= 0.0:
				break
			var cover := _cheapest_cover(res, missing)
			if cover.is_empty():
				break
			var placed := 0
			for i in int(cover["count"]):
				if _free_platforms() <= 0 and not _make_room_for(str(cover["type"])):
					break
				var cell := GameState.free_platform_cell()
				if cell.x < 0 or not GameState.place_equipment(str(cover["type"]), cell):
					break
				placed += 1
			if placed == 0:
				break


## Plataformas llenas: vende el equipo de menor capacidad (si es peor que `type_id`).
func _make_room_for(type_id: String) -> bool:
	var new_data: Dictionary = DataLoader.equipment_types()[type_id]
	if not GameState.can_afford(float(new_data["price"])):
		return false
	var worst := -1
	var worst_cap := float(new_data["capacity"])
	for i in GameState.equipment.size():
		var d := GameState.equipment_data(i)
		if d["resource"] == "rest":
			continue
		# Solo se vende un equipo si después no falta su recurso
		var res := str(d["resource"])
		var spare := GameState.resource_capacity(res) - GameState.resource_used(res)
		if d["resource"] != new_data["resource"] and spare < float(d["capacity"]):
			continue
		if float(d["capacity"]) < worst_cap:
			worst_cap = float(d["capacity"])
			worst = i
	if worst < 0:
		return false
	return GameState.sell_equipment(worst)


# --- Plantilla y taller ---------------------------------------------------------

func _count_role(role: String) -> int:
	var n := 0
	for e: Dictionary in GameState.staff:
		if e["role"] == role:
			n += 1
	return n


func _gross_income() -> float:
	return GameState.ticket_income_per_minute() + GameState.group_income_per_minute()


func _hire() -> void:
	var corals := 0
	for reef: Dictionary in GameState.reefs:
		for slot: Dictionary in reef["slots"]:
			if not slot.is_empty():
				corals += 1
	var wanted := {
		"buzo": int(ceil(float(corals) / CORALS_PER_DIVER)),
		"tecnico": int(ceil(float(GameState.equipment.size()) / EQUIPMENT_PER_TECH)),
		"guia": 1 if GameState.group_slots() >= 2 else 0,
	}
	for role: String in wanted:
		if _count_role(role) >= int(wanted[role]):
			continue
		var cand := _cheapest_candidate(role)
		var budget := GameState.econ("staff_target_ratio") * _gross_income()
		if GameState.salaries_per_minute() + _salary(cand) > budget:
			continue
		if GameState.money >= StaffLogic.hire_cost(cand) * 2.0:
			StaffLogic.hire(cand)


func _cheapest_candidate(role: String) -> Dictionary:
	var best: Dictionary = {}
	for c: Dictionary in StaffLogic.get_candidates(role):
		if best.is_empty() or _salary(c) < _salary(best):
			best = c
	return best


func _salary(c: Dictionary) -> float:
	return StaffLogic.salary_for(str(c["role"]), int(c["rank"]), str(c["trait"]))


func _buy_upgrades() -> void:
	if GameState.staff.is_empty():
		return
	var income := maxf(0.0, GameState.net_per_minute())
	for id: String in DataLoader.workshop_upgrades():
		var price := GameState.upgrade_price(id)
		if price > 0.0 and price < income * 5.0 and GameState.money > price * 3.0:
			GameState.buy_upgrade(id)
