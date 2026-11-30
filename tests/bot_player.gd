extends RefCounted
## Jugador-bot que juega sobre la lógica real (GameState + Economy + StaffLogic).
## Toma decisiones cada DECISION_SECONDS de juego. Reglas inspiradas en tools/sim_economia.py:
##   - Abre la siguiente sala en cuanto puede.
##   - Acepta la oferta que más paga entre las que caben; si no cabe ninguna, renueva.
##   - Llena cada ranura vacía con el coral que mejor se amortiza (coral + equipos que necesite),
##     si se amortiza en < PATIENCE min. Si le falta Atractivo para la siguiente sala, compra el
##     que más Atractivo da de los que puede pagar. Sin ranuras libres, sustituye el coral de peor
##     tier por uno mejor con el mismo criterio (reciclando el viejo).
##   - Compra equipos para que Luz, Agua y Electricidad no pasen del 100 %: la opción más
##     barata que cubra lo que falte con como mucho MAX_UNITS equipos (como haría una persona).
##   - Contrata buzos (1 por cada 8 corales), técnicos (1 por cada 10 equipos) y un Guía si
##     el sueldo cabe en el staff_target_ratio (10 %) del ingreso bruto (§7).
##   - Hace a mano el mantenimiento que no cubren sus empleados (salud < 50 %).
##   - Compra mejoras del taller que cuesten menos de 5 min de ingreso.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const StaffLogic = preload("res://scripts/core/staff_logic.gd")

const DECISION_SECONDS := 5
# Parámetros del simulador de ECONOMIA.md (tools/sim_economia.py)
const UTIL := 0.7
const TAQ := 0.35
const UPKEEP := 0.30
const PATIENCE := 45.0
const GROUP_BONUS := [1.0, 1.1, 1.2, 1.3, 1.4, 1.5]
const MAX_UNITS := 3
const CORALS_PER_DIVER := 8
const EQUIPMENT_PER_TECH := 10

var _cell_cursor := 0


func setup() -> void:
	GameState.reset()
	_cell_cursor = 0


## Una decisión del bot (llamar cada DECISION_SECONDS).
func decide() -> void:
	if GameState.room_lock_reason() == "":
		GameState.open_room()
	_accept_groups()
	_manual_maintenance()
	_buy_corals()
	_ensure_infrastructure()
	_hire()
	_buy_upgrades()


func _accept_groups() -> void:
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
			var gain := _gain(id) - (_gain(str(slot["coral"])) if replacing else 0.0)
			if gain <= 0.0:
				continue
			var refund := GameState.coral_recycle_refund(target.x, target.y) if replacing else 0.0
			var total := float(c["price"]) + _infra_cost_for(id, slot) - refund
			if total > GameState.money:
				continue
			var payback := total / gain
			# Con prisa por la sala: el que más Atractivo da; si no, el que antes se amortiza.
			var score := -float(c["attraction_per_second"]) if need_att else payback
			if not need_att and payback >= PATIENCE:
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

## Opción más barata para cubrir `missing` de un recurso con <= MAX_UNITS equipos:
## { "type": id, "count": n, "cost": $ }. Si ninguna cabe en MAX_UNITS, el tier más alto.
func _cheapest_cover(resource: String, missing: float) -> Dictionary:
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
		if n <= MAX_UNITS and (best.is_empty() or float(option["cost"]) < float(best["cost"])):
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
	for pair: Array in [["light", light], ["water", water], ["electricity", elec]]:
		var spare := GameState.resource_capacity(pair[0]) - GameState.resource_used(pair[0])
		var missing := float(pair[1]) - spare
		if missing > 0.0:
			cost += float(_cheapest_cover(pair[0], missing).get("cost", 0.0))
	return cost


func _ensure_infrastructure() -> void:
	# Primero Luz y Agua, después Electricidad (depende de las otras dos).
	for res: String in ["light", "water", "electricity"]:
		for attempt in 6:
			var missing := GameState.resource_used(res) - GameState.resource_capacity(res)
			if missing <= 0.0:
				break
			var cover := _cheapest_cover(res, missing)
			if cover.is_empty():
				break
			var placed := 0
			for i in int(cover["count"]):
				var cell := _free_cell()
				if cell.x < 0 or not GameState.place_equipment(str(cover["type"]), cell):
					break
				placed += 1
			if placed == 0:
				break


func _free_cell() -> Vector2i:
	var size := GameState.grid_size()
	var total := size.x * size.y
	for i in total:
		var idx := (_cell_cursor + i) % total
		var cell := Vector2i(idx % size.x, idx / size.x)
		if GameState.is_cell_free(cell):
			_cell_cursor = idx
			return cell
	return Vector2i(-1, -1)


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
		if GameState.salaries_per_minute() + float(cand["salary"]) > budget:
			continue
		if GameState.money >= StaffLogic.hire_cost(cand) * 2.0:
			StaffLogic.hire(cand)


func _cheapest_candidate(role: String) -> Dictionary:
	var best: Dictionary = {}
	for c: Dictionary in StaffLogic.get_candidates(role):
		if best.is_empty() or float(c["salary"]) < float(best["salary"]):
			best = c
	return best


func _buy_upgrades() -> void:
	if GameState.staff.is_empty():
		return
	var income := maxf(0.0, GameState.net_per_minute())
	for id: String in DataLoader.workshop_upgrades():
		var price := GameState.upgrade_price(id)
		if price > 0.0 and price < income * 5.0 and GameState.money > price * 3.0:
			GameState.buy_upgrade(id)
