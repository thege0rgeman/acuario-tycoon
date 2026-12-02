extends Node3D
## Dibuja los arrecifes de GameState: base de roca, corales con forma propia por tier
## (coral_models.gd), crecimiento al construir, blanqueamiento según la salud y una cúpula de
## cristal por sala. La siguiente sala se ve como silueta fantasma.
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
	Events.room_opened.connect(func(_n: int) -> void: rebuild())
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
	var next := GameState.next_room()
	if next > 0:
		_build_ghost(next)
	refresh()
	# Sin animación al reconstruir
	for row: Array in _slots:
		for d: Dictionary in row:
			if not d.is_empty():
				d["scale"] = d["target"]
	_write_transforms(true)


## Centro (en el suelo) del arrecife de una sala.
func _room_center(cell: Vector2i) -> Vector3:
	var size_cells: Array = DataLoader.reef_types()[DataLoader.room_reef_type()]["size_cells"]
	var first: Vector3 = grid.cell_to_world(cell)
	var last: Vector3 = grid.cell_to_world(cell + Vector2i(int(size_cells[0]), int(size_cells[1])) - Vector2i.ONE)
	return (first + last) / 2.0


## Silueta de la siguiente sala: cúpula fantasma turquesa y la huella de la roca.
func _build_ghost(room_number: int) -> void:
	var room := GameState.room_data(room_number)
	var center := _room_center(Vector2i(int(room["reef_cell"][0]), int(room["reef_cell"][1])))
	add_child(_dome(center, true, RoomThemes.dome_shape(room_number)))  # silueta de la sala que viene
	var outline := MeshInstance3D.new()
	var disc := CylinderMesh.new()
	disc.top_radius = DOME_RADIUS
	disc.bottom_radius = DOME_RADIUS
	disc.height = 0.04
	disc.radial_segments = 20
	outline.mesh = disc
	outline.position = center + Vector3(0, 0.2, 0)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.25, 0.88, 0.77, 0.12)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	outline.material_override = mat
	outline.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(outline)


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
			mm.set_instance_custom_data(int(d["index"]), Color(_bleach(float(slot["health"])), 1.0 if progress < 1.0 else 0.0, float(d["phase"]), 0.0))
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
			var gkey := r * 10 + tier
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
			var id := _coral_of_tier(tier)
			mm.mesh = CoralModels.mesh_for(tier, Palette.coral(tier, Color.from_string(str(DataLoader.corals()[id]["color"]), Color.WHITE)))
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
	return Transform3D(Basis(Vector3.UP, float(d["yaw"])).scaled(d["scale"]), slot_world(r, s))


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
		var plane := Plane(Vector3.UP, reef_top(r))
		var hit: Variant = plane.intersects_ray(origin, dir)
		if hit == null:
			continue
		var p: Vector2 = grid.world_to_cell_pos(hit)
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
	for r in GameState.reefs.size():
		var room := r + 1
		var cell: Vector2i = GameState.reefs[r]["cell"]
		var center := _room_center(cell)
		centers.append(center)
		var top := reef_top(r)
		var shape := RoomThemes.dome_shape(room)
		var rocks := LowPoly.new()
		var decor := LowPoly.new()
		var glass := LowPoly.new()
		var frame := LowPoly.new()
		var props := LowPoly.new()
		var lights := LowPoly.new()
		var holder := Node3D.new()
		holder.name = "Sala%d" % room
		add_child(holder)
		Diorama.rock(rocks, center, top, r)
		ContactShadow.append(shadow_v, shadow_c, Vector3(center.x, ContactShadow.HEIGHT, center.z), Diorama.ROCK_RADIUS * 1.55, 0.6)
		if RoomThemes.theme(room).get("dark", false):
			# Fosa abisal: la arena de alrededor se hunde en la oscuridad
			ContactShadow.append(shadow_v, shadow_c, Vector3(center.x, ContactShadow.HEIGHT + 0.01, center.z), 4.6, 0.8)
		Diorama.decor(decor, center, top, r)
		Diorama.dome_glass(glass, center, shape)
		Diorama.dome_frame(frame, center, shape)
		RoomThemes.build(room, center, top, props, lights, holder)
		var cells: Array = []
		for c in GameState.annex_cells(room).slice(0, GameState.room_platforms(room)):
			cells.append(grid.cell_to_world(c))
		Diorama.annex(props, cells, center, grid.cell_size)  # anexo y atrezo, en una sola malla
		Diorama.annex_glow(glow, cells, grid.cell_size)
		_add_static(rocks.commit(false), solid_mat, true, holder)
		var decor_mi := _add_static(decor.commit(false), _coral_material, false, holder)
		decor_mi.set_instance_shader_parameter("sway", 1.4)
		_add_static(props.commit(false), solid_mat, false, holder)
		_add_static(lights.commit(false), _glow_material, false, holder)
		frames.append([frame, holder])
		var glass_mat := ShaderMaterial.new()
		glass_mat.shader = GLASS_SHADER
		glass_mat.set_shader_parameter("tint", RoomThemes.glass_tint(room))
		if RoomThemes.theme(room).has("glass"):
			glass_mat.set_shader_parameter("base_alpha", 0.22)
		glasses.append([glass, glass_mat, holder])
	# Túnel de cada sala a la sala anterior más cercana (va con la sala nueva)
	for n in range(1, centers.size()):
		var best := -1
		for m in n:
			if best < 0 or centers[m].distance_to(centers[n]) < centers[best].distance_to(centers[n]):
				best = m
		if best >= 0 and centers[best].distance_to(centers[n]) <= grid.cell_size * 4.5:
			Diorama.tunnel(glasses[n][0], frames[n][0], centers[best], centers[n])
	for f: Array in frames:
		_add_static((f[0] as LowPoly).commit(false), frame_mat, false, f[1])
	for g: Array in glasses:
		_add_static((g[0] as LowPoly).commit(false), g[1], false, g[2])
	_annex_glow = _add_static(glow.commit(false), _marker_glow, false)
	_annex_glow.visible = false
	add_child(ContactShadow.build(shadow_v, shadow_c))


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


## Cúpula fantasma de la siguiente sala.
func _dome(center: Vector3, ghost: bool, shape: Dictionary = {}) -> Node3D:
	var lp := LowPoly.new()
	Diorama.dome_glass(lp, center, shape)
	var glass := MeshInstance3D.new()
	glass.mesh = lp.commit(false)
	var mat := ShaderMaterial.new()
	mat.shader = GLASS_SHADER
	if ghost:
		mat.set_shader_parameter("ghost", 1.0)
		mat.set_shader_parameter("tint", Color("#3fe0c5"))
		mat.set_shader_parameter("base_alpha", 0.03)
		mat.set_shader_parameter("rim_alpha", 0.45)
	glass.material_override = mat
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return glass
