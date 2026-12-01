extends RefCounted
## Utilidades comunes de las simulaciones largas: resúmenes y datos alternativos.

const DataLoader = preload("res://scripts/core/data_loader.gd")


## Argumentos tras "--": --rooms=res://... sustituye data/rooms.json (para probar propuestas).
static func apply_overrides() -> String:
	var note := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--rooms="):
			var path := arg.substr(8)
			DataLoader._cache[DataLoader.ROOMS] = DataLoader.load_json(path)
			note = "salas de %s" % path
		elif arg.begins_with("--marketing-growth="):
			var econ: Dictionary = DataLoader.load_json(DataLoader.ECONOMY).duplicate(true)
			econ["marketing_price_growth"] = float(arg.substr(19))
			DataLoader._cache[DataLoader.ECONOMY] = econ
			note += " · marketing x%s por nivel" % arg.substr(19)
	return note


## "corales T1×4 T2×6 · equipos 9/12 (L:T1×2 T2×1 · A:… · E:…) · arrecifes niv. 2,2,1 · plantilla 3"
static func snapshot() -> String:
	var corals := {}
	var count := 0
	var stars := 0
	for reef: Dictionary in GameState.reefs:
		for slot: Dictionary in reef["slots"]:
			if not slot.is_empty():
				stars += GameState.coral_stars(slot)
				var t := int(DataLoader.corals()[slot["coral"]]["tier"])
				corals[t] = int(corals.get(t, 0)) + 1
				count += 1
	var eq := {"light": {}, "water": {}, "electricity": {}}
	for e: Dictionary in GameState.equipment:
		var d: Dictionary = DataLoader.equipment_types()[e["type"]]
		if eq.has(d["resource"]):
			var t := int(d["tier"])
			eq[d["resource"]][t] = int(eq[d["resource"]].get(t, 0)) + 1
	var levels: Array[String] = []
	for r in GameState.reefs.size():
		levels.append(str(GameState.reef_level(r)))
	var slots := 0
	for reef: Dictionary in GameState.reefs:
		slots += (reef["slots"] as Array).size()
	var room_lv: Array[String] = []
	for n in range(1, GameState.rooms_open + 1):
		room_lv.append(str(GameState.room_level(n)))
	return "corales %d/%d ranuras (%s, %d ★) · equipos %d/%d plataformas (Luz %s · Agua %s · Elec %s) · arrecifes niv. %s · salas niv. %s · marketing %d · plantilla %d" % [
		count, slots, _tiers(corals), stars, GameState.platforms_used(), GameState.equipment_platforms(),
		_tiers(eq["light"]), _tiers(eq["water"]), _tiers(eq["electricity"]), ",".join(levels), ",".join(room_lv),
		GameState.marketing_level, GameState.staff.size()]


static func _tiers(d: Dictionary) -> String:
	var parts: Array[String] = []
	for t in range(1, 7):
		if d.has(t):
			parts.append("T%d×%d" % [t, d[t]])
	return " ".join(parts) if not parts.is_empty() else "—"
