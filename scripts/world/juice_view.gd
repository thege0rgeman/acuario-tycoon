extends Node3D
## Respuesta al tocar (ARTE.md §7, bloque V4). Solo escucha Events y lee GameState; los efectos son
## nodos pasajeros (partículas de un disparo, destellos y textos que se borran solos):
##   - coral o equipo colocado: cae y rebota (0 -> 1,15 -> 1), anillo de burbujas y destello;
##   - dinero de un grupo: "+X" dorado que sube desde una sala (agrupado, como mucho 4 a la vez);
##   - estrella nueva: estrellitas y el coral late una vez;
##   - mantenimiento hecho: chispa verde sobre el objeto.
## La caída y el latido los dibujan reef_view y equipment_view con pop_curve().

const UI = preload("res://scripts/ui/ui_kit.gd")

const POP_TIME := 0.55         # duración de la caída con rebote
const MONEY_WINDOW := 0.6      # s: los pagos que llegan juntos salen en un solo "+X"
const MAX_LABELS := 4
const GOLD := Color("#FFC857")
const MINT := Color("#4CE06A")

static var _dot_tex: GradientTexture2D

var grid: Node3D
var reef_view: Node3D
var equipment_view: Node3D
var _corals: Dictionary = {}    # Vector2i(sala, ranura) -> [coral, estrellas]
var _equip: Dictionary = {}     # casilla -> tipo
var _health_c: Dictionary = {}  # Vector2i(sala, ranura) -> salud en el último tick
var _health_e: Dictionary = {}  # casilla -> salud en el último tick
var _pending: Dictionary = {}   # sala (índice) -> dinero por mostrar
var _pending_t := 0.0
var _labels: Array[Label3D] = []


## Escala y altura extra de una pieza que cae y rebota ("drop") o late ("beat"), a los t segundos.
static func pop_curve(t: float, kind: String) -> Vector2:
	if kind == "beat":
		var b := clampf(t / 0.45, 0.0, 1.0)
		return Vector2(1.0 + 0.25 * sin(PI * b), 0.0)
	if t < 0.22:
		var k := t / 0.22
		return Vector2(1.15 * k, 1.3 * (1.0 - k * k))  # cae acelerando y crece hasta 1,15
	var k2 := clampf((t - 0.22) / (POP_TIME - 0.22), 0.0, 1.0)
	return Vector2(lerpf(1.15, 1.0, 1.0 - (1.0 - k2) * (1.0 - k2)), 0.12 * sin(PI * k2) * (1.0 - k2))


static func fade_ramp() -> GradientTexture1D:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.1, Color(1, 1, 1, 1))
	fade.add_point(0.7, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	return ramp


## Punto difuminado (destellos, humo).
static func soft_dot() -> GradientTexture2D:
	if _dot_tex == null:
		var g := Gradient.new()
		g.set_color(0, Color(1, 1, 1, 1))
		g.set_color(1, Color(1, 1, 1, 0))
		_dot_tex = GradientTexture2D.new()
		_dot_tex.gradient = g
		_dot_tex.fill = GradientTexture2D.FILL_RADIAL
		_dot_tex.fill_from = Vector2(0.5, 0.5)
		_dot_tex.fill_to = Vector2(1.0, 0.5)
		_dot_tex.width = 64
		_dot_tex.height = 64
	return _dot_tex


func setup(sand_grid: Node3D, reefs: Node3D, equipment: Node3D) -> void:
	grid = sand_grid
	reef_view = reefs
	equipment_view = equipment
	_snapshot()
	Events.coral_placed.connect(_on_coral_placed)
	Events.equipment_changed.connect(_on_equipment_changed)
	Events.maintenance_done.connect(_on_maintenance)
	Events.sim_tick.connect(func(_dt: float) -> void: _snapshot_health())
	Events.game_loaded.connect(_snapshot)
	Events.group_finished.connect(_on_group_finished)


func _process(delta: float) -> void:
	if not _pending.is_empty():
		_pending_t += delta
		if _pending_t >= MONEY_WINDOW and _labels.size() < MAX_LABELS:
			for r: int in _pending.keys():
				if _labels.size() >= MAX_LABELS:
					break
				_float_money(r, float(_pending[r]))
				_pending.erase(r)
			_pending_t = 0.0


# ------------------------------------------------------------------ eventos

func _snapshot() -> void:
	_corals.clear()
	for r in GameState.reefs.size():
		var slots: Array = GameState.reefs[r]["slots"]
		for s in slots.size():
			var slot: Dictionary = slots[s]
			if not slot.is_empty():
				_corals[Vector2i(r, s)] = [str(slot["coral"]), GameState.coral_stars(slot)]
	_equip.clear()
	for e: Dictionary in GameState.equipment:
		_equip[e["cell"]] = str(e["type"])
	_snapshot_health()


func _snapshot_health() -> void:
	_health_c.clear()
	for r in GameState.reefs.size():
		var slots: Array = GameState.reefs[r]["slots"]
		for s in slots.size():
			if not (slots[s] as Dictionary).is_empty():
				_health_c[Vector2i(r, s)] = float(slots[s]["health"])
	_health_e.clear()
	for e: Dictionary in GameState.equipment:
		_health_e[e["cell"]] = float(e["health"])


func _on_coral_placed(r: int, s: int) -> void:
	var key := Vector2i(r, s)
	var slot := GameState.get_slot(r, s)
	var prev: Array = _corals.get(key, [])
	if slot.is_empty():
		_corals.erase(key)
		return
	var now := [str(slot["coral"]), GameState.coral_stars(slot)]
	_corals[key] = now
	var pos: Vector3 = reef_view.slot_world(r, s)
	if prev.is_empty() or prev[0] != now[0]:
		reef_view.pop_coral(r, s, "drop")
		_bubble_ring(pos + Vector3(0, 0.1, 0), 0.5)
		_flash(pos + Vector3(0, 0.4, 0), Color(0.75, 1.0, 0.95), 1.6)
	elif int(now[1]) > int(prev[1]):
		reef_view.pop_coral(r, s, "beat")
		_star_burst(pos + Vector3(0, 0.6, 0))
		_flash(pos + Vector3(0, 0.6, 0), GOLD, 1.4)


func _on_equipment_changed() -> void:
	var now := {}
	for e: Dictionary in GameState.equipment:
		now[e["cell"]] = str(e["type"])
	var fresh: Array = []
	for cell: Vector2i in now:
		if _equip.get(cell, "") != now[cell]:
			fresh.append(cell)
	_equip = now
	if fresh.size() > 3:
		return  # cambio en bloque (cargar partida...): sin efectos
	for cell: Vector2i in fresh:
		equipment_view.pop(cell)
		var pos: Vector3 = grid.cell_to_world(cell)
		_bubble_ring(pos + Vector3(0, 0.2, 0), 0.6)
		_flash(pos + Vector3(0, 0.5, 0), Color(0.75, 1.0, 0.95), 1.8)


## Mantenimiento hecho: chispa verde sobre lo que acaba de volver al 100 %.
func _on_maintenance() -> void:
	for r in GameState.reefs.size():
		var slots: Array = GameState.reefs[r]["slots"]
		for s in slots.size():
			var slot: Dictionary = slots[s]
			if not slot.is_empty() and float(slot["health"]) >= 0.999 and float(_health_c.get(Vector2i(r, s), 1.0)) < 0.99:
				_spark((reef_view.slot_world(r, s) as Vector3) + Vector3(0, 0.7, 0))
	for e: Dictionary in GameState.equipment:
		if float(e["health"]) >= 0.999 and float(_health_e.get(e["cell"], 1.0)) < 0.99:
			_spark((grid.cell_to_world(e["cell"]) as Vector3) + Vector3(0, 0.9, 0))
	_snapshot_health()


## Pago de un grupo: sale de una sala abierta (siempre la misma para cada tipo de grupo).
func _on_group_finished(id: String, payment: float) -> void:
	if payment <= 0.0:
		return
	var open := maxi(1, mini(GameState.rooms_open, GameState.reefs.size()))
	var r := absi(hash(id)) % open
	_pending[r] = float(_pending.get(r, 0.0)) + payment


# ------------------------------------------------------------------ efectos

func _float_money(r: int, amount: float) -> void:
	var cam := get_viewport().get_camera_3d()
	var size := cam.size if cam != null else 22.0
	var label := Label3D.new()
	label.text = "+$ " + UI.fmt(amount)
	label.modulate = GOLD
	label.outline_modulate = Color(0.12, 0.08, 0.0, 0.9)
	label.outline_size = 14
	label.font_size = 72
	label.pixel_size = size * 0.00047
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 10
	var start: Vector3 = grid.reef_center(GameState.reefs[r]["cell"]) + Vector3(0, 4.6, 0)
	label.position = start
	add_child(label)
	_labels.append(label)
	var tw := label.create_tween()
	tw.tween_property(label, "position", start + Vector3(0, size * 0.1, 0), 1.6).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(label, "modulate:a", 0.0, 0.6).set_delay(1.0)
	tw.parallel().tween_property(label, "outline_modulate:a", 0.0, 0.6).set_delay(1.0)
	tw.tween_callback(func() -> void:
		_labels.erase(label)
		label.queue_free())


## Destello: un punto de luz que se abre y se apaga en 0,35 s.
func _flash(pos: Vector3, col: Color, size: float) -> void:
	var mi := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	mi.mesh = quad
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.albedo_texture = soft_dot()
	mat.albedo_color = Color(col.r, col.g, col.b, 0.9)
	mat.no_depth_test = true
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = pos
	mi.scale = Vector3.ONE * size * 0.2
	add_child(mi)
	var tw := mi.create_tween()
	tw.tween_property(mi, "scale", Vector3.ONE * size, 0.35).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(mat, "albedo_color:a", 0.0, 0.35)
	tw.tween_callback(mi.queue_free)


## Partículas de un disparo; el nodo se borra solo al acabar.
func _one_shot(pos: Vector3, amount: int, lifetime: float, pm: ParticleProcessMaterial, mesh: Mesh) -> void:
	var p := GPUParticles3D.new()
	p.one_shot = true
	p.explosiveness = 0.9
	p.amount = amount
	p.lifetime = lifetime
	p.process_material = pm
	p.draw_pass_1 = mesh
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-3, -2, -3), Vector3(6, 6, 6))
	p.position = pos
	add_child(p)
	p.emitting = true
	p.finished.connect(p.queue_free)


func _bubble_ring(pos: Vector3, radius: float) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	pm.emission_ring_axis = Vector3.UP
	pm.emission_ring_radius = radius
	pm.emission_ring_inner_radius = radius * 0.8
	pm.emission_ring_height = 0.05
	pm.direction = Vector3.UP
	pm.spread = 20.0
	pm.initial_velocity_min = 0.8
	pm.initial_velocity_max = 1.6
	pm.gravity = Vector3(0, 0.6, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.color_ramp = fade_ramp()
	_one_shot(pos, 18, 1.3, pm, _dot_mesh(0.12, Color(0.8, 0.97, 1.0, 0.8), false))


func _star_burst(pos: Vector3) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 55.0
	pm.initial_velocity_min = 1.6
	pm.initial_velocity_max = 2.6
	pm.gravity = Vector3(0, -2.5, 0)
	pm.angular_velocity_min = -180.0
	pm.angular_velocity_max = 180.0
	pm.scale_min = 0.7
	pm.scale_max = 1.2
	pm.color_ramp = fade_ramp()
	_one_shot(pos, 10, 1.1, pm, _star_mesh())


func _spark(pos: Vector3) -> void:
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 80.0
	pm.initial_velocity_min = 1.0
	pm.initial_velocity_max = 2.2
	pm.gravity = Vector3(0, -1.5, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	pm.color_ramp = fade_ramp()
	_one_shot(pos, 14, 0.8, pm, _dot_mesh(0.1, MINT, true))
	_flash(pos, MINT, 1.2)


static func _dot_mesh(size: float, col: Color, additive: bool) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * size
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_texture = soft_dot()
	mat.albedo_color = col
	if additive:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	quad.material = mat
	return quad


## Estrellita plana de 5 puntas (dorada, brilla).
static func _star_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var r1 := 0.12
	var r2 := 0.05
	for k in 10:
		var a1 := TAU * k / 10.0 + PI / 2.0
		var a2 := TAU * (k + 1) / 10.0 + PI / 2.0
		var p1 := Vector3(cos(a1), sin(a1), 0) * (r1 if k % 2 == 0 else r2)
		var p2 := Vector3(cos(a2), sin(a2), 0) * (r1 if (k + 1) % 2 == 0 else r2)
		st.add_vertex(Vector3.ZERO)
		st.add_vertex(p2)
		st.add_vertex(p1)
	var mesh := st.commit()
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(1.0, 0.85, 0.3, 1.0)
	mat.emission_enabled = true
	mat.emission = Color(1.0, 0.8, 0.3)
	mat.emission_energy_multiplier = 2.0
	mesh.surface_set_material(0, mat)
	return mesh
