extends Node
## Herramienta de depuración: monta una partida de prueba con N salas llenas (sin tocar la
## partida guardada), hace capturas desde varias cámaras y mide los FPS. Luego se cierra.
## Ejecutar (con ventana, no headless):
##   godot --path . res://scenes/debug/capture.tscn -- [--shots=C:/ruta/carpeta] [--rooms=6] [--prefix=parte1]
## Escribe parte1_*.png y parte1_fps.txt en la carpeta (por defecto, capturas/ del proyecto).

const DataLoader = preload("res://scripts/core/data_loader.gd")
const MainScene = preload("res://scenes/main.tscn")
const Diorama = preload("res://scripts/world/diorama.gd")
const ROLES := ["buzo", "tecnico", "guia"]

var _dir := ProjectSettings.globalize_path("res://capturas")  # en .gitignore
var _rooms := 6
var _prefix := "captura"
var _main: Node3D
var _close: Array[int] = []  # --salas=7,12: solo vista general y primer plano de esas salas
var _tris := false  # --tris: solo cuenta triángulos por parte del mundo y sale
var _open_anim := false  # --abrir: vista general y la apertura de la sala siguiente a mitad
var _progress := -1.0  # --progreso=0.6: obra de la sala siguiente a ese progreso
var _only_rooms := false  # --solo-salas: con --salas, sin la vista general
var _only_general := false  # --general: solo la vista general (y, con --salas, sus primeros planos)
var _zoom := 46.0  # --zoom=70: tamaño de la cámara en la vista general
var _mid := Vector2i.ZERO  # --medio=5:22: vista intermedia centrada en la sala 5 con cámara de 22


func _ready() -> void:
	SaveSystem.enabled = false
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			_dir = arg.substr(8)
		elif arg.begins_with("--rooms="):
			_rooms = int(arg.substr(8))
		elif arg.begins_with("--salas="):
			for part in arg.substr(8).split(","):
				_close.append(int(part))
		elif arg == "--tris":
			_tris = true
		elif arg.begins_with("--progreso="):
			_progress = float(arg.substr(11))
		elif arg.begins_with("--zoom="):
			_zoom = float(arg.substr(7))
		elif arg.begins_with("--medio="):
			var mp := arg.substr(8).split(":")
			_mid = Vector2i(int(mp[0]), int(mp[1]) if mp.size() > 1 else 22)
		elif arg == "--general":
			_only_general = true
		elif arg == "--solo-salas":
			_only_rooms = true
		elif arg == "--abrir":
			_open_anim = true
		elif arg.begins_with("--prefix="):
			_prefix = arg.substr(9)
	DisplayServer.window_set_size(Vector2i(540, 1170))
	# Sin límite de FPS: mide el tiempo real de cada fotograma
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	GameState.from_dict(_test_state(_rooms))
	_main = MainScene.instantiate()
	add_child(_main)
	_run.call_deferred()


func _run() -> void:
	if _tris:
		await _wait(1.0)
		_count_triangles()
		get_tree().quit()
		return
	if _progress >= 0.0:
		var life := _main.find_child("StationLife", true, false)
		life.debug_progress = _progress
		life._update_bar()
	var cam: Camera3D = _main.get_node("IsoCamera")
	var grid: Node3D = _main.get_node("SandGrid")
	var reef0: Vector3 = grid.reef_center(GameState.reefs[0]["cell"])
	var last: Vector3 = grid.reef_center(GameState.reefs[GameState.reefs.size() - 1]["cell"])
	var eq: Vector3 = grid.cell_to_world(GameState.equipment[0]["cell"])
	# Vista general: centro de todas las salas, incluida la siguiente (fantasma)
	var sum := Vector3.ZERO
	var count := mini(GameState.rooms_open + 1, GameState.room_count())
	for n in range(1, count + 1):
		var c: Array = GameState.room_data(n)["reef_cell"]
		sum += grid.reef_center(Vector2i(int(c[0]), int(c[1])))
	var shots := [
		["general", sum / count + Vector3(0, 0, 0), _zoom],
		["arrecife", reef0, 13.0],
		["equipos", eq, 10.0],
		["sala_ultima", last, 18.0],
	]
	if not _close.is_empty() or _open_anim or _only_general:
		shots = [] if _only_rooms else [shots[0]]
		for n: int in _close:
			var c: Array = GameState.room_data(n)["reef_cell"]
			shots.append(["sala%d" % n, grid.reef_center(Vector2i(int(c[0]), int(c[1]))), 11.0])
	if _mid.x > 0:
		var mc: Array = GameState.room_data(_mid.x)["reef_cell"]
		shots.append(["medio", grid.reef_center(Vector2i(int(mc[0]), int(mc[1]))), float(_mid.y)])
	var fps: Array[String] = []
	for shot: Array in shots:
		cam.size = shot[2]
		cam.center_on(shot[1])
		await _wait(2.5)
		if str(shot[0]) == "medio" and OS.get_cmdline_user_args().has("--efectos"):
			await _trigger_effects(_mid.x - 1)
		_save(str(shot[0]))
		if OS.get_cmdline_user_args().has("--desglose"):
			await _breakdown(str(shot[0]))
		fps.append("%s: %d FPS (%.1f ms) · %d llamadas de dibujo · %d k triángulos" % [shot[0], Engine.get_frames_per_second(),
			1000.0 / maxf(1.0, Engine.get_frames_per_second()),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
			RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000])
	if _open_anim:
		GameState._open_next_room()
		await _wait(1.25)  # mitad de la apertura (2,5 s)
		_save("apertura")
		fps.append("apertura: %d llamadas de dibujo" % RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		print("
".join(fps))
		get_tree().quit()
		return
	if not _close.is_empty() or _only_general:
		print("
".join(fps))
		get_tree().quit()
		return
	# Panel CONSTRUIR abierto (fuentes, iconos y botones)
	var hud: Control = _main.get_node("UI/HUD")
	hud.open_tab(0)
	await _wait(1.0)
	_save("panel")
	hud.open_tab(3)
	await _wait(1.0)
	_save("panel_instalaciones")
	# HUD desplegado (alertas y grupos)
	hud.close_panel()
	hud.set_alerts_expanded(true)
	hud.get_node("%ActiveGroupsBar").set_expanded(true)
	await _wait(1.0)
	_save("hud_desplegado")
	var f := FileAccess.open(_dir.path_join(_prefix + "_fps.txt"), FileAccess.WRITE)
	f.store_string("\n".join(fps) + "\n" + RenderingServer.get_video_adapter_name() + "\n")
	f.close()
	print("\n".join(fps))
	get_tree().quit()


## Triángulos de la escena (geometría, sin contar pases de sombra) por nodo de primer nivel.
func _count_triangles() -> void:
	var totals := {}
	var nodes := {}  # mallas visibles (aprox. llamadas de dibujo) por parte del mundo
	var casters := 0
	for node: Node in _main.find_children("*", "GeometryInstance3D", true, false):
		var gi := node as GeometryInstance3D
		if not gi.is_visible_in_tree():
			continue
		var mesh: Mesh = null
		var count := 1
		if gi is MeshInstance3D:
			mesh = (gi as MeshInstance3D).mesh
		elif gi is MultiMeshInstance3D and (gi as MultiMeshInstance3D).multimesh != null:
			mesh = (gi as MultiMeshInstance3D).multimesh.mesh
			count = (gi as MultiMeshInstance3D).multimesh.visible_instance_count
			if count < 0:
				count = (gi as MultiMeshInstance3D).multimesh.instance_count
		if mesh == null:
			continue
		var tris := 0
		for i in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(i)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			tris += ((idx as PackedInt32Array).size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
		tris *= count
		var top := node
		while top.get_parent() != _main:
			top = top.get_parent()
		totals[top.name] = int(totals.get(top.name, 0)) + tris
		nodes[top.name] = int(nodes.get(top.name, 0)) + 1
		var detail := "  %s/%s" % [top.name, str(gi.name).left(14)]
		totals[detail] = int(totals.get(detail, 0)) + tris
		if gi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			casters += tris
			if tris >= 500:
				print("  sombra: %s/%s %d" % [top.name, str(gi.get_path()).get_file(), tris])
	var sum := 0
	for k: String in totals:
		if not k.begins_with(" "):
			sum += int(totals[k])
		elif int(totals[k]) < 2000:
			continue
		print("%s: %d k" % [k, int(totals[k]) / 1000])
	print("TOTAL geometría: %d k triángulos · proyectan sombra: %d k" % [sum / 1000, casters / 1000])
	print("Mallas visibles por parte: %s" % str(nodes))


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	await RenderingServer.frame_post_draw


func _save(name: String) -> void:
	if _dir == "":
		return
	var img := get_viewport().get_texture().get_image()
	img.save_png(_dir.path_join("%s_%s.png" % [_prefix, name]))


## Partida de prueba: N salas con arrecifes al nivel 4 llenos de corales de todos los tiers
## desbloqueados (alguno construyéndose y alguno blanqueado), equipos alrededor y plantilla.
func _test_state(rooms: int) -> Dictionary:
	var corals_by_tier := {}
	for id: String in DataLoader.corals():
		var c: Dictionary = DataLoader.corals()[id]
		if int(c.get("unlock_room", 1)) <= rooms:
			corals_by_tier[int(c["tier"])] = id
	var tiers: Array = corals_by_tier.keys()
	tiers.sort()
	var reefs: Array = []
	var equipment: Array = []
	var eq_by_res := {"light": [], "water": [], "electricity": []}
	for id: String in DataLoader.equipment_types():
		var e: Dictionary = DataLoader.equipment_types()[id]
		if eq_by_res.has(e["resource"]) and int(e.get("unlock_room", 1)) <= rooms:
			eq_by_res[e["resource"]].append(id)
	var n := 0
	for r in rooms:
		var cell: Array = GameState.room_data(r + 1)["reef_cell"]
		var slots: Array = []
		for s in 10:
			var tier: int = tiers[(s + r) % tiers.size()]
			var slot := {"coral": corals_by_tier[tier], "build_left": 0.0, "build_total": 1.0, "health": 1.0, "stars": s % 6}
			if s == 7:
				slot["health"] = 0.42  # blanqueado
			if s == 9 and r == 0:
				slot["build_left"] = 0.5  # construyéndose
			slots.append(slot)
		reefs.append({"type": DataLoader.room_reef_type(), "cell": cell, "level": 4, "slots": slots})
		# Equipos en el anexo de 6 plataformas de la sala (2 de cada recurso)
		var annex := Diorama.annex_cells(Vector2i(int(cell[0]), int(cell[1])))
		var k_pos := 0
		for res: String in ["light", "water", "electricity"]:
			var list: Array = eq_by_res[res]
			for k in 2:
				var c: Vector2i = annex[k_pos]
				k_pos += 1
				var type_id: String = list[mini(list.size() - 1, (r + k) % list.size())]
				equipment.append({"type": type_id, "cell": [c.x, c.y], "health": 0.3 if (r == 1 and k == 0) else 1.0})
		n += 1
	equipment.append({"type": "camara_descompresion", "cell": [int(reefs[0]["cell"][0]) - 6, int(reefs[0]["cell"][1]) - 6], "health": 1.0})
	var staff: Array = []
	for i in 6:
		var c: Array = reefs[i % reefs.size()]["cell"]
		staff.append({"id": i + 1, "name": "Prueba %d" % (i + 1), "role": ROLES[i % 3], "rank": 1, "trait": "",
			"salary": 25, "pos": [float(c[0]) - 1.5 + i * 0.3, float(c[1]) + 0.5], "oxygen": 1.0})
	var groups: Array = []
	var ids: Array = DataLoader.visitor_groups().keys()
	for i in mini(2, ids.size()):
		groups.append({"type": ids[i], "elapsed": 15.0 + i * 30.0})
	return {"money": 1e9, "reefs": reefs, "active_groups": groups, "equipment": equipment, "staff": staff, "next_staff_id": 7,
		"rooms_open": rooms, "room_levels": [4, 4, 3, 2, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1].slice(0, rooms),
		"workshop_unlocked": true, "workshop_seen": true, "popularity": 50}


## --desglose: triángulos del fotograma que aporta cada parte del mundo (ocultándola un momento).
func _breakdown(label: String) -> void:
	var full := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	for child in _main.get_children():
		if not child is Node3D or not (child as Node3D).visible:
			continue
		(child as Node3D).visible = false
		await _wait(0.2)
		var without := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
		(child as Node3D).visible = true
		print("%s · %s: %d k" % [label, child.name, (full - without) / 1000])
	await _wait(0.2)


## --efectos: dispara la respuesta al tocar en una sala (ARTE.md §7) justo antes de la foto:
## un pago de grupo, una estrella, un coral nuevo, un equipo roto y un mantenimiento.
func _trigger_effects(r: int) -> void:
	var slots: Array = GameState.reefs[r]["slots"]
	for s in slots.size():
		if (slots[s] as Dictionary).is_empty():
			GameState.place_coral(r, s, "blando_comun" if DataLoader.corals().has("blando_comun") else DataLoader.corals().keys()[0])
			break
	for s in slots.size():
		if not (slots[s] as Dictionary).is_empty() and GameState.coral_star_price(r, s) > 0.0:
			GameState.upgrade_coral_star(r, s)
			break
	var grid: Node3D = _main.get_node("SandGrid")
	var center: Vector3 = grid.reef_center(GameState.reefs[r]["cell"])
	var near: Array[int] = []
	for i in GameState.equipment.size():
		if grid.cell_to_world(GameState.equipment[i]["cell"]).distance_to(center) < 8.0:
			near.append(i)
	if near.size() >= 2:
		GameState.equipment[near[0]]["health"] = GameState.econ("health_floor")
		GameState.equipment[near[1]]["health"] = 0.5
		Events.sim_tick.emit(0.0)
		GameState.maintain_equipment(near[1])
	Events.group_finished.emit("escolares", 25000.0)
	await _wait(0.85)
