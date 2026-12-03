extends Node3D
## Dibuja los arrecifes de GameState: base de roca, corales con forma propia por tier
## (coral_models.gd), crecimiento al construir, blanqueamiento según la salud y una cúpula de
## cristal por sala. (La siguiente sala la dibuja station_life.gd: plano holográfico y obras.)
## Rendimiento: los corales van en una MultiMesh por tier y las marcas de ranura libre en otra;
## las piezas fijas de todas las salas, juntas en pocas mallas (diorama.gd).

const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const CoralModels = preload("res://scripts/world/coral_models.gd")
const CORAL_SHADER = preload("res://assets/shaders/coral.gdshader")
const CORAL_MM_SHADER = preload("res://assets/shaders/coral_mm.gdshader")
const GLASS_SHADER = preload("res://assets/shaders/glass.gdshader")
const Diorama = preload("res://scripts/world/diorama.gd")
const Palette = preload("res://scripts/world/palette.gd")
const ContactShadow = preload("res://scripts/world/contact_shadow.gd")
const RoomThemes = preload("res://scripts/world/room_themes.gd")
const Station = preload("res://scripts/world/station.gd")
const Juice = preload("res://scripts/world/juice_view.gd")
const PROP_SHADER = preload("res://assets/shaders/prop_anim.gdshader")

const FOOTPRINT := 0.85        # parte del ancho de la ranura que ocupa el coral
const GROW_SPEED := 6.0        # rapidez con la que el coral alcanza su tamaño
const DOME_RADIUS := Diorama.DOME_RADIUS

var _coral_shadows: MultiMeshInstance3D
var grid: Node3D  # SandGrid
## [reef][slot] -> {} (vacía) o {coral, tier, index, scale, target, yaw, phase}
var _slots: Array = []
var _layout := ""                  # firma de qué coral hay en cada ranura
var _coral_mm: Dictionary = {}     # sala*10 + tier -> MultiMeshInstance3D (agrupadas por sala: descarte fuera de cámara)
var _built := false
var _markers: MultiMeshInstance3D  # ranuras libres
var _growing := false
var _coral_material: ShaderMaterial
var _marker_material: StandardMaterial3D
const STAR_GROWTH := 0.06
var _marker_glow: StandardMaterial3D
var _glow_material: ShaderMaterial  # atrezo que brilla (letreros, luces, bioluminiscencia)
var _highlight := false
var _annex_glow: MeshInstance3D  # plataformas de equipos resaltadas al colocar equipos
var _rng := RandomNumberGenerator.new()
## Sala que se construye en su propio nodo "Sala%d" (para animarla); las demás van juntas en
## pocas mallas para toda la Estación (menos llamadas de dibujo).
var isolated_room := -1
## Nivel de detalle de los corales (LOD): con todo detalle de cerca y simples desde la vista general.
const Graphics = preload("res://scripts/world/graphics.gd")  # umbral del LOD según la calidad
var _pops: Dictionary = {}          # Vector2i(sala, ranura) -> [segundos, "drop" o "beat"] (ARTE.md §7)
var _near: Dictionary = {}          # salas (índice) cuyos corales se ven con todo detalle
const Ambience = preload("res://scripts/world/ambience.gd")


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	_coral_material = ShaderMaterial.new()
	_coral_material.shader = CORAL_SHADER
	_marker_material = StandardMaterial3D.new()
	_marker_material.albedo_color = Color(0.2, 0.18, 0.17)
	_marker_material.roughness = 1.0
	_marker_glow = StandardMaterial3D.new()
	_marker_glow.albedo_color = Color("#3fe0c5")
	_marker_glow.emission_enabled = true
	_marker_glow.emission = Color("#3fe0c5")
	_marker_glow.emission_energy_multiplier = 1.2
	_glow_material = ShaderMaterial.new()
	_glow_material.shader = PROP_SHADER
	_glow_material.set_shader_parameter("emission", 2.5)
	rebuild()
	Events.coral_placed.connect(func(_r: int, _s: int) -> void: refresh())
	Events.coral_built.connect(_on_coral_built)
	Events.maintenance_done.connect(refresh)
	Events.sim_tick.connect(func(_dt: float) -> void: refresh())
	Events.game_loaded.connect(rebuild)
	Events.room_opened.connect(func(n: int) -> void:
		isolated_room = n  # la sala recién abierta va aparte: station_life.gd anima su apertura
		rebuild())
	Events.reef_changed.connect(func(_r: int) -> void: rebuild())


func rebuild() -> void:
	for child in get_children():
		child.queue_free()
	_coral_mm.clear()
	_slots.clear()
	_layout = ""
	_coral_shadows = null
	_built = true
	_markers = MultiMeshInstance3D.new()
	var mm2 := MultiMesh.new()
	mm2.transform_format = MultiMesh.TRANSFORM_3D
	var socket := CylinderMesh.new()
	socket.top_radius = 1.0
	socket.bottom_radius = 1.0
	socket.height = 0.04
	socket.radial_segments = 8
	socket.rings = 1
	mm2.mesh = socket
	_markers.multimesh = mm2
	_markers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_markers)
	_build_static()
	refresh()
	# Sin animación al reconstruir
	for row: Array in _slots:
		for d: Dictionary in row:
			if not d.is_empty():
				d["scale"] = d["target"]
	_write_transforms(true)


## Centro (en el suelo) del arrecife de una sala.
func _room_center(cell: Vector2i) -> Vector3:
	return grid.reef_center(cell)


## Muestra u oculta el resaltado de las ranuras libres (modo colocar).
func set_highlight(enabled: bool) -> void:
	_highlight = enabled
	refresh()


func refresh() -> void:
	if not _built:
		return
	_sync_layout()
	var empty: Array[Transform3D] = []
	for r in _slots.size():
		var slots: Array = GameState.reefs[r]["slots"]
		var footprint := minf(GameState.slot_width(r) * grid.cell_size * FOOTPRINT, 1.3)
		var marker_r := minf(GameState.slot_width(r) * grid.cell_size, grid.cell_size) * 0.32
		for s in slots.size():
			var slot: Dictionary = slots[s]
			var d: Dictionary = _slots[r][s]
			if slot.is_empty():
				empty.append(Transform3D(Basis.from_scale(Vector3(marker_r, 1, marker_r)), slot_world(r, s) + Vector3(0, 0.02, 0)))
				continue
			var coral: Dictionary = DataLoader.corals()[slot["coral"]]
			var tier := int(d["tier"])
			var progress := GameState.build_progress(slot)
			var prop: Vector2 = CoralModels.proportions(tier)
			var w := footprint * prop.x * lerpf(0.4, 1.0, progress)
			var h := (w if prop.y <= 0.0 else float(coral.get("height", 1.0)) * prop.y) * lerpf(0.15, 1.0, progress)
			# Estrellas (§19): el coral crece un poco con cada una (+6 %; con 5, +30 %).
			var star_grow := 1.0 + STAR_GROWTH * GameState.coral_stars(slot)
			d["target"] = Vector3(w, h, w) * star_grow
			if not (d["scale"] as Vector3).is_equal_approx(d["target"]):
				_growing = true
			var mm: MultiMesh = (_coral_mm[int(d["key"])] as MultiMeshInstance3D).multimesh
			mm.set_instance_custom_data(int(d["index"]), Color(_bleach(float(slot["health"])), 1.0 if progress < 1.0 else 0.0, float(d["phase"]), float(GameState.coral_stars(slot))))
	var mm2: MultiMesh = _markers.multimesh
	if mm2.instance_count != empty.size():
		mm2.instance_count = empty.size()
	for i in empty.size():
		mm2.set_instance_transform(i, empty[i])
	_markers.material_override = _marker_glow if _highlight else _marker_material


## Reparte las ranuras ocupadas entre las MultiMesh de cada tier cuando cambia qué coral hay
## en alguna ranura (colocar, reciclar, mejorar arrecife). Conserva el tamaño de los que siguen.
func _sync_layout() -> void:
	var parts: PackedStringArray = []
	for reef: Dictionary in GameState.reefs:
		for slot: Dictionary in reef["slots"]:
			parts.append(str(slot.get("coral", "")))
		parts.append("|")
	var key := ",".join(parts)
	if key == _layout:
		return
	_layout = key
	var old := _slots
	_slots = []
	var counts := {}
	for r in GameState.reefs.size():
		var row: Array = []
		var slots: Array = GameState.reefs[r]["slots"]
		for s in slots.size():
			var slot: Dictionary = slots[s]
			if slot.is_empty():
				row.append({})
				continue
			var id := str(slot["coral"])
			var tier := int(DataLoader.corals()[id]["tier"])
			var prev: Dictionary = old[r][s] if r < old.size() and s < (old[r] as Array).size() else {}
			# Por tramo de 5 salas (pocas llamadas de dibujo); las salas cercanas al centro de la cámara,
			# cuando está de cerca, van aparte y con todo detalle (LOD)
			var gkey := (100 + tier) if _near.has(r) else (r / 5) * 10 + tier
			var d := {"coral": id, "tier": tier, "key": gkey, "index": int(counts.get(gkey, 0)),
				"scale": Vector3.ONE * 0.05, "target": Vector3.ONE * 0.05,
				# Los abanicos miran a la cámara; el resto, orientación al azar.
				"yaw": deg_to_rad(45.0 + _rng.randf_range(-20, 20)) if tier == 4 else _rng.randf() * TAU,
				"phase": _rng.randf() * TAU}
			if not prev.is_empty() and prev["coral"] == id:
				for k: String in ["scale", "target", "yaw", "phase"]:
					d[k] = prev[k]
			counts[gkey] = int(d["index"]) + 1
			_coral_group(gkey, tier)
			row.append(d)
		_slots.append(row)
	for gkey: int in _coral_mm:
		var tier := gkey % 10
		var mm: MultiMesh = (_coral_mm[gkey] as MultiMeshInstance3D).multimesh
		var n := int(counts.get(gkey, 0))
		if n > 0 and mm.mesh == null:
			mm.mesh = _coral_mesh(tier, gkey >= 100)
		mm.instance_count = n
	_update_coral_shadows()
	_write_transforms(true)


## MultiMesh de los corales de un tier en una sala (se crea la primera vez que hace falta).
func _coral_group(key: int, tier: int) -> void:
	if _coral_mm.has(key):
		return
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mmi.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = CORAL_MM_SHADER
	var st: Array = CoralModels.style(tier)
	mat.set_shader_parameter("glow", st[0])
	mat.set_shader_parameter("pulse", st[1])
	mat.set_shader_parameter("sway", st[2])
	mmi.material_override = mat
	# Sin sombra del sol: ya tienen sombra de contacto (y ahorra la mitad de sus triángulos)
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mmi)
	_coral_mm[key] = mmi


## Sombra de contacto bajo cada coral, sobre la roca (ARTE.md §3).
func _update_coral_shadows() -> void:
	if _coral_shadows == null:
		_coral_shadows = ContactShadow.multimesh()
		add_child(_coral_shadows)
	var xforms: Array[Transform3D] = []
	for r in _slots.size():
		for s in (_slots[r] as Array).size():
			var d: Dictionary = _slots[r][s]
			if not d.is_empty():
				xforms.append(ContactShadow.at(slot_world(r, s) + Vector3(0, 0.03, 0), 0.3 + 0.04 * int(d["tier"])))
	var mm := _coral_shadows.multimesh
	mm.instance_count = xforms.size()
	for i in xforms.size():
		mm.set_instance_transform(i, xforms[i])


func _coral_of_tier(tier: int) -> String:
	for id: String in DataLoader.corals():
		if int(DataLoader.corals()[id]["tier"]) == tier:
			return id
	return ""


func _slot_transform(r: int, s: int, d: Dictionary) -> Transform3D:
	var xf := Transform3D(Basis(Vector3.UP, float(d["yaw"])).scaled(d["scale"]), slot_world(r, s))
	var key := Vector2i(r, s)
	if _pops.has(key):
		# Respuesta al tocar (ARTE.md §7): cae y rebota al colocarlo, o late al subir de estrella
		var c := Juice.pop_curve(float(_pops[key][0]), str(_pops[key][1]))
		xf.basis = xf.basis.scaled(Vector3.ONE * maxf(c.x, 0.01))
		xf.origin.y += c.y
	return xf


## El coral de la ranura cae y rebota ("drop") o late una vez ("beat").
func pop_coral(r: int, s: int, kind: String) -> void:
	_pops[Vector2i(r, s)] = [0.0, kind]


## Escribe la posición/tamaño de los corales (all = todos; si no, solo los que crecen).
func _write_transforms(all: bool) -> void:
	for r in _slots.size():
		for s in (_slots[r] as Array).size():
			var d: Dictionary = _slots[r][s]
			if d.is_empty():
				continue
			if all or not (d["scale"] as Vector3).is_equal_approx(d["target"]):
				var mm: MultiMesh = (_coral_mm[int(d["key"])] as MultiMeshInstance3D).multimesh
				mm.set_instance_transform(int(d["index"]), _slot_transform(r, s, d))


## Blanqueamiento progresivo: color pleno con salud alta; casi blanco en el suelo de salud.
func _bleach(health: float) -> float:
	var floor_h := GameState.econ("health_floor")
	return clampf((0.95 - health) / maxf(0.05, 0.95 - floor_h), 0.0, 1.0) * 0.85


func _process(delta: float) -> void:
	_update_lod()
	if not _pops.is_empty():
		for key: Vector2i in _pops.keys():
			_pops[key][0] = float(_pops[key][0]) + delta
			var done := float(_pops[key][0]) > Juice.POP_TIME
			if done:
				_pops.erase(key)
			if key.x < _slots.size() and key.y < (_slots[key.x] as Array).size():
				var d: Dictionary = _slots[key.x][key.y]
				if not d.is_empty() and _coral_mm.has(int(d["key"])):
					(_coral_mm[int(d["key"])] as MultiMeshInstance3D).multimesh.set_instance_transform(int(d["index"]), _slot_transform(key.x, key.y, d))
	if not _growing:
		return
	var t := clampf(delta * GROW_SPEED, 0.0, 1.0)
	var still := false
	for r in _slots.size():
		for s in (_slots[r] as Array).size():
			var d: Dictionary = _slots[r][s]
			if d.is_empty() or (d["scale"] as Vector3).is_equal_approx(d["target"]):
				continue
			var sc: Vector3 = (d["scale"] as Vector3).lerp(d["target"], t)
			if sc.distance_to(d["target"]) < 0.002:
				sc = d["target"]
			else:
				still = true
			d["scale"] = sc
			var mm: MultiMesh = (_coral_mm[int(d["key"])] as MultiMeshInstance3D).multimesh
			mm.set_instance_transform(int(d["index"]), _slot_transform(r, s, d))
	_growing = still


## Al terminar de construirse, el coral da un pequeño "salto".
func _on_coral_built(r: int, s: int) -> void:
	refresh()
	if r < _slots.size() and s < (_slots[r] as Array).size():
		var d: Dictionary = _slots[r][s]
		if not d.is_empty():
			d["scale"] = (d["target"] as Vector3) * Vector3(1.0, 1.25, 1.0)
			_growing = true


## Altura de la cara superior de la roca.
func reef_top(reef_index: int) -> float:
	var reef_type: Dictionary = DataLoader.reef_types()[GameState.reefs[reef_index]["type"]]
	return float(reef_type.get("height", 0.4))


## Centro en el mundo de una ranura (sobre la roca).
func slot_world(reef_index: int, slot_index: int) -> Vector3:
	return grid.cell_pos_to_world(GameState.slot_position(reef_index, slot_index)) + Vector3(0, reef_top(reef_index), 0)


## Ranura bajo un punto de la pantalla: Vector2i(arrecife, ranura) o (-1, -1).
## Primero mira los corales (que son altos) y luego la superficie del arrecife.
func pick_slot(camera: Camera3D, screen_pos: Vector2) -> Vector2i:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	for r in _slots.size():
		for s in (_slots[r] as Array).size():
			var d: Dictionary = _slots[r][s]
			if d.is_empty():
				continue
			var mm: MultiMesh = (_coral_mm[int(d["key"])] as MultiMeshInstance3D).multimesh
			if mm.mesh != null and (_slot_transform(r, s, d) * mm.mesh.get_aabb()).intersects_ray(origin, dir) != null:
				return Vector2i(r, s)
	for r in GameState.reefs.size():
		var p: Vector2 = grid.ray_to_cell_pos(origin, dir, reef_top(r), r + 1)
		if p.x == -INF:
			continue
		var half := GameState.slot_width(r) / 2.0
		for s in (GameState.reefs[r]["slots"] as Array).size():
			var c := GameState.slot_position(r, s)
			if absf(p.x - c.x) <= half and absf(p.y - c.y) <= 0.5:
				return Vector2i(r, s)
	return Vector2i(-1, -1)


## Piezas fijas de todas las salas abiertas, juntas en pocas mallas (diorama.gd):
## rocas, algas y anémonas, cúpulas, túneles entre salas y anexos de equipos.
## Piezas fijas, en mallas separadas por sala (descarte fuera de cámara): roca, algas, cúpula con
## la forma y el acento de la sala, anexo de equipos, túneles y el atrezo de su identidad
## (room_themes.gd, ARTE.md §5).
func _build_static() -> void:
	var glow := LowPoly.new()
	var shadow_v := PackedVector3Array()
	var shadow_c := PackedColorArray()
	var centers: Array[Vector3] = []
	var frames: Array = []
	var glasses: Array = []
	var frame_mat := LowPoly.vertex_color_material(0.4)
	var solid_mat := LowPoly.vertex_color_material()
	# Piezas fijas de todas las salas juntas (la sala aislada lleva las suyas)
	var all := {"rocks": LowPoly.new(), "glass": LowPoly.new(), "frame": LowPoly.new(), "props": LowPoly.new(), "lights": LowPoly.new()}
	var all_holder := Node3D.new()
	all_holder.name = "Salas"
	add_child(all_holder)
	var all_glass := ShaderMaterial.new()
	all_glass.shader = GLASS_SHADER
	all_glass.set_shader_parameter("vertex_tint", true)
	for r in GameState.reefs.size():
		var room := r + 1
		var cell: Vector2i = GameState.reefs[r]["cell"]
		var center := _room_center(cell)
		centers.append(center)
		var top := reef_top(r)
		var alone := room == isolated_room
		var rocks: LowPoly = LowPoly.new() if alone else all["rocks"]
		var decor := LowPoly.new()
		var glass: LowPoly = LowPoly.new() if alone else all["glass"]
		var frame: LowPoly = LowPoly.new() if alone else all["frame"]
		var props: LowPoly = LowPoly.new() if alone else all["props"]
		var lights: LowPoly = LowPoly.new() if alone else all["lights"]
		var holder := Node3D.new()
		holder.name = "Sala%d" % room
		if alone:
			add_child(holder)
		else:
			all_holder.add_child(holder)
		var glass_from := glass.mark()
		Diorama.rock(rocks, center, top, r)
		ContactShadow.append(shadow_v, shadow_c, center + Vector3(0, 0.05, 0), Diorama.ROCK_RADIUS * 1.4, 0.6)
		if RoomThemes.theme(room).get("dark", false):
			# Fosa abisal: la arena de alrededor se hunde en la oscuridad
			ContactShadow.append(shadow_v, shadow_c, center + Vector3(0, 0.06, 0), 5.2, 1.0)
		# Algas en coordenadas locales: el vaivén del shader depende de la altura del vértice
		Diorama.decor(decor, Vector3.ZERO, top, r)
		Diorama.module(room, center, top, RoomThemes.theme(room)["accent"], frame, glass, lights)
		RoomThemes.build(room, center, top, props, lights, holder)
		var cells: Array = []
		for c in GameState.annex_cells(room).slice(0, GameState.room_platforms(room)):
			cells.append(grid.cell_to_world(c))
		Diorama.annex(props, cells, center, Station.BAY_PITCH, Station.basis())  # bahías técnicas y atrezo, en una sola malla
		Diorama.annex_glow(glow, cells, Station.BAY_PITCH, Station.basis())
		var decor_mi := _add_static(decor.commit(false), _coral_material, false, holder)
		decor_mi.position = center
		decor_mi.set_instance_shader_parameter("sway", 1.4)
		if not alone:
			# Tinte y transparencia de esta cúpula, en sus vértices
			var tint := RoomThemes.glass_tint(room)
			tint.a = 0.22 if RoomThemes.theme(room).has("glass") else 0.05
			for k in range(glass_from, glass.mark()):
				glass._colors[k] = tint
			continue
		_add_static(rocks.commit(false), solid_mat, true, holder)
		_add_static(props.commit(false), solid_mat, false, holder)
		_add_static(lights.commit(false), _glow_material, false, holder)
		frames.append([frame, holder])
		var glass_mat := ShaderMaterial.new()
		glass_mat.shader = GLASS_SHADER
		glass_mat.set_shader_parameter("tint", RoomThemes.glass_tint(room))
		if RoomThemes.theme(room).has("glass"):
			glass_mat.set_shader_parameter("base_alpha", 0.22)
		glasses.append([glass, glass_mat, holder])
	_add_static((all["rocks"] as LowPoly).commit(false), solid_mat, true, all_holder)
	_add_static((all["props"] as LowPoly).commit(false), solid_mat, false, all_holder)
	_add_static((all["lights"] as LowPoly).commit(false), _glow_material, false, all_holder)
	_add_static((all["frame"] as LowPoly).commit(false), frame_mat, false, all_holder)
	_add_static((all["glass"] as LowPoly).commit(false), all_glass, false, all_holder)
	# (Los túneles de cristal sobre la arena los sustituyen los pasillos excavados del macizo, §10b)
	for f: Array in frames:
		_add_static((f[0] as LowPoly).commit(false), frame_mat, false, f[1])
	for g: Array in glasses:
		_add_static((g[0] as LowPoly).commit(false), g[1], false, g[2])
	_annex_glow = _add_static(glow.commit(false), _marker_glow, false)
	_annex_glow.visible = false
	add_child(ContactShadow.build(shadow_v, shadow_c))
	_build_motes(centers)


func _add_static(mesh: ArrayMesh, mat: Material, shadows: bool, parent: Node3D = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = mat
	if not shadows:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent != null else self).add_child(mi)
	return mi


## Resalta las plataformas de los anexos (al colocar o mover equipos).
func set_annex_highlight(enabled: bool) -> void:
	if _annex_glow != null:
		_annex_glow.visible = enabled


func _coral_mesh(tier: int, detail: bool) -> ArrayMesh:
	var id := _coral_of_tier(tier)
	return CoralModels.mesh_for(tier, Palette.coral(tier, Color.from_string(str(DataLoader.corals()[id]["color"]), Color.WHITE)), detail)


## Nivel de detalle: de cerca, los corales de las salas próximas al centro de la cámara van con todo
## detalle (en sus propias MultiMesh); el resto y la vista general, simples.
func _update_lod() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or grid == null:
		return
	var near := {}
	if cam.size < Graphics.lod_size():  # según la calidad gráfica (graphics.gd)
		var focus: Vector3 = cam.get("focus") if cam.get("focus") != null else Vector3.ZERO
		var reach := cam.size * 0.3  # solo la sala del centro (y alguna pegada)
		for r in GameState.reefs.size():
			var c := _room_center(GameState.reefs[r]["cell"])
			if Vector2(c.x - focus.x, c.z - focus.z).length() < reach:
				near[r] = true
	if near.keys() == _near.keys():
		return
	_near = near
	_layout = ""  # reparte otra vez los corales entre las MultiMesh
	refresh()


## Motas en suspensión y alguna burbuja que sube de los corales (dos sistemas para toda la Estación).
func _build_motes(centers: Array[Vector3]) -> void:
	if centers.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var motes := Image.create(centers.size() * 16, 1, false, Image.FORMAT_RGBF)
	var bubbles := Image.create(centers.size() * 4, 1, false, Image.FORMAT_RGBF)
	for i in centers.size():
		for k in 16:
			var a := rng.randf() * TAU
			var r := sqrt(rng.randf()) * 2.1
			var p: Vector3 = centers[i] + Vector3(cos(a) * r, rng.randf_range(0.6, 2.6), sin(a) * r)
			motes.set_pixel(i * 16 + k, 0, Color(p.x, p.y, p.z))
		for k in 4:
			var a := rng.randf() * TAU
			var r := rng.randf_range(0.4, 1.6)
			var p: Vector3 = centers[i] + Vector3(cos(a) * r, 0.9, sin(a) * r)
			bubbles.set_pixel(i * 4 + k, 0, Color(p.x, p.y, p.z))
	add_child(_particles(motes, centers.size() * 10, 7.0, Vector3(0.05, 0.02, 0.04), 0.06, false))
	add_child(_particles(bubbles, centers.size() * 2, 3.0, Vector3(0, 0.6, 0), 0.04, true))


func _particles(points: Image, amount: int, life: float, vel: Vector3, size: float, bubble: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.emission_point_texture = ImageTexture.create_from_image(points)
	pm.emission_point_count = points.get_width()
	pm.direction = vel.normalized() if vel.length() > 0.0 else Vector3.UP
	pm.spread = 25.0 if bubble else 180.0
	pm.initial_velocity_min = vel.length() * 0.6
	pm.initial_velocity_max = vel.length() * 1.4
	pm.gravity = Vector3(0, 0.35, 0) if bubble else Vector3.ZERO
	pm.turbulence_enabled = not bubble
	pm.turbulence_noise_strength = 0.3
	pm.turbulence_noise_speed_random = 0.2
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.2, Color(1, 1, 1, 1))
	fade.add_point(0.8, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	p.process_material = pm
	if bubble:
		p.draw_pass_1 = Ambience.bubble_mesh(size)
	else:
		var quad := QuadMesh.new()
		quad.size = Vector2(size, size)
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.vertex_color_use_as_albedo = true
		mat.albedo_color = Color(0.9, 1.0, 0.92, 0.7)
		quad.material = mat
		p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-60, -10, -60), Vector3(120, 40, 120))
	return p
