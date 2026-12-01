extends Node3D
## Equipos con modelo propio (generado por código, una malla por tipo):
##   - Luz: poste con foco(s) y cono de luz.
##   - Agua: depósito(s) con tuberías y burbujas.
##   - Electricidad: caja con turbina que gira.
##   - Cámara de descompresión: cápsula con ventanas.
## Los tiers altos son más grandes y con más piezas. Con poca salud parpadean, y al llegar al
## suelo de salud se apagan (la turbina se para, el foco no alumbra, no salen burbujas).

const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Ambience = preload("res://scripts/world/ambience.gd")
const CONE_SHADER = preload("res://assets/shaders/light_cone.gdshader")

const METAL := Color(0.5, 0.56, 0.6)
## Los equipos son secundarios: más pequeños y con colores apagados (los corales destacan).
const SIZE := 0.7
const DESATURATE := 0.55
const DARK := Color(0.22, 0.25, 0.3)

var grid: Node3D  # SandGrid
var _items: Array = []  # [{root, body, spinner, cone, lamp, bubbles, flicker}]
var _mesh_cache: Dictionary = {}
var _body_material: StandardMaterial3D
var _lamp_on: StandardMaterial3D
var _lamp_off: StandardMaterial3D
var _cone_material: ShaderMaterial
var _select_overlay: StandardMaterial3D
var _selected: int = -1
var _time := 0.0


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	_body_material = LowPoly.vertex_color_material(0.7)
	_lamp_on = StandardMaterial3D.new()
	_lamp_on.albedo_color = Color(1.0, 0.95, 0.75)
	_lamp_on.emission_enabled = true
	_lamp_on.emission = Color(1.0, 0.9, 0.6)
	_lamp_on.emission_energy_multiplier = 1.4
	_lamp_off = StandardMaterial3D.new()
	_lamp_off.albedo_color = Color(0.3, 0.3, 0.28)
	_cone_material = ShaderMaterial.new()
	_cone_material.shader = CONE_SHADER
	_select_overlay = StandardMaterial3D.new()
	_select_overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_select_overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_select_overlay.albedo_color = Color(0.25, 0.88, 0.77, 0.45)
	rebuild()
	Events.equipment_changed.connect(rebuild)
	Events.game_loaded.connect(rebuild)
	Events.maintenance_done.connect(refresh)
	Events.sim_tick.connect(func(_dt: float) -> void: refresh())


func rebuild() -> void:
	for item: Dictionary in _items:
		(item["root"] as Node).queue_free()
	_items.clear()
	for i in GameState.equipment.size():
		_items.append(_build_item(GameState.equipment_data(i)))
	refresh()


## Resalta el equipo que se está moviendo (-1 = ninguno).
func set_selected(index: int) -> void:
	_selected = index
	refresh()


func refresh() -> void:
	for i in _items.size():
		if i >= GameState.equipment.size():
			return
		var e: Dictionary = GameState.equipment[i]
		var item: Dictionary = _items[i]
		(item["root"] as Node3D).position = grid.cell_to_world(e["cell"])
		(item["body"] as MeshInstance3D).material_overlay = _select_overlay if i == _selected else null
		var health := float(e["health"])
		# 0 = apagado (suelo de salud), 1 = parpadea (necesita cuidados), 2 = bien
		var state := 2
		if health <= GameState.econ("health_floor") + 0.01:
			state = 0
		elif GameState.needs_care(health):
			state = 1
		item["state"] = state
		if item["bubbles"] != null:
			(item["bubbles"] as GPUParticles3D).emitting = state == 2


func _process(delta: float) -> void:
	_time += delta
	for item: Dictionary in _items:
		var state := int(item.get("state", 2))
		var on := state == 2 or (state == 1 and _flicker(float(item["seed"])))
		if item["spinner"] != null:
			var speed := 0.0 if state == 0 else (1.2 if state == 1 else 4.0)
			(item["spinner"] as Node3D).rotate_object_local(Vector3.FORWARD, speed * delta)
		if item["cone"] != null:
			(item["cone"] as GeometryInstance3D).set_instance_shader_parameter("power", 1.0 if on else 0.0)
		for lamp: MeshInstance3D in item["lamps"]:
			lamp.material_override = _lamp_on if on else _lamp_off


## Parpadeo irregular (encendido la mayor parte del tiempo).
func _flicker(seed: float) -> bool:
	var t := _time * 7.0 + seed * 13.0
	return sin(t) + sin(t * 2.3 + 1.0) * 0.6 > -0.4


## Equipo bajo un punto de la pantalla (por su caja 3D), o -1.
func pick(camera: Camera3D, screen_pos: Vector2) -> int:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var best := -1
	var best_dist := INF
	for i in _items.size():
		var body: MeshInstance3D = _items[i]["body"]
		var aabb := body.global_transform * body.get_aabb()
		var hit: Variant = aabb.intersects_ray(origin, dir)
		if hit != null:
			var d := origin.distance_to(hit)
			if d < best_dist:
				best_dist = d
				best = i
	return best


# --- Modelos ---------------------------------------------------------------------

func _build_item(data: Dictionary) -> Dictionary:
	var root := Node3D.new()
	add_child(root)
	var tier := int(data.get("tier", 1))
	var color := _muted(Color.from_string(str(data.get("color", "#ffffff")), Color.WHITE))
	var res := str(data["resource"])
	var s := (0.8 + 0.08 * tier) * SIZE  # los tiers altos, más grandes
	var body := MeshInstance3D.new()
	body.mesh = _body_mesh(str(data["id"]), res, tier, color)
	body.material_override = _body_material
	body.scale = Vector3.ONE * s
	root.add_child(body)
	var item := {"root": root, "body": body, "spinner": null, "cone": null, "lamps": [], "bubbles": null,
		"seed": randf(), "state": 2}
	match res:
		"light":
			var heads := 1 + int(tier >= 3) + int(tier >= 5)
			var pole_h := 1.3 + tier * 0.18
			# Todas las bombillas del foco en una sola malla (una llamada de dibujo)
			var bulbs := LowPoly.new()
			for k in heads:
				var a := TAU * k / heads + 0.6
				var off := Vector3(cos(a), 0, sin(a)) * (0.0 if heads == 1 else 0.28)
				bulbs.sphere((off + Vector3(0.18, pole_h - 0.12, 0)) * s, Vector3.ONE * (0.1 + tier * 0.012), Color.WHITE, 6, 3)
			var lamp := MeshInstance3D.new()
			lamp.mesh = bulbs.commit()
			lamp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(lamp)
			item["lamps"].append(lamp)
			var cone := MeshInstance3D.new()
			var cm := CylinderMesh.new()
			cm.top_radius = 0.12 * s
			cm.bottom_radius = 0.95 + tier * 0.08
			cm.height = (pole_h - 0.1) * s
			cm.radial_segments = 10
			cm.rings = 1
			cm.cap_top = false
			cm.cap_bottom = false
			cone.mesh = cm
			cone.material_override = _cone_material
			cone.position = Vector3(0.18 * s, cm.height / 2.0, 0)
			cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(cone)
			item["cone"] = cone
		"electricity":
			var spinner := MeshInstance3D.new()
			spinner.mesh = _turbine_mesh(tier, color)
			spinner.material_override = _body_material
			var hub := Node3D.new()
			hub.position = Vector3(0, (0.55 + tier * 0.06) * s, 0.42 * s)
			hub.scale = Vector3.ONE * s
			root.add_child(hub)
			hub.add_child(spinner)
			item["spinner"] = spinner
		"water":
			var p := GPUParticles3D.new()
			p.amount = 2 + tier
			p.lifetime = 2.5
			var pm := ParticleProcessMaterial.new()
			pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
			pm.emission_sphere_radius = 0.12
			pm.direction = Vector3.UP
			pm.spread = 12.0
			pm.initial_velocity_min = 0.6
			pm.initial_velocity_max = 1.0
			pm.gravity = Vector3(0, 0.4, 0)
			pm.scale_min = 0.6
			pm.scale_max = 1.2
			p.process_material = pm
			p.draw_pass_1 = Ambience.bubble_mesh(0.06)
			p.position = Vector3(0, (1.05 + tier * 0.12) * s, 0)
			p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(p)
			item["bubbles"] = p
	return item


static func _muted(c: Color) -> Color:
	var lum := c.get_luminance()
	return c.lerp(Color(lum, lum, lum), DESATURATE).darkened(0.12)


func _body_mesh(id: String, res: String, tier: int, color: Color) -> ArrayMesh:
	if _mesh_cache.has(id):
		return _mesh_cache[id]
	var lp := LowPoly.new()
	# Base común: losa de hormigón
	lp.box(Vector3(0, 0.05, 0), Vector3(1.0, 0.1, 1.0), DARK.lightened(0.25))
	match res:
		"light":
			_lamp_post(lp, tier, color)
		"water":
			_filter(lp, tier, color)
		"electricity":
			_generator(lp, tier, color)
		_:
			_chamber(lp, color)
	var mesh := lp.commit()
	_mesh_cache[id] = mesh
	return mesh


## Foco: poste con brazo y carcasa(s) de foco; los tiers altos, con anillo y más focos.
func _lamp_post(lp: LowPoly, tier: int, color: Color) -> void:
	var h := 1.3 + tier * 0.18
	lp.cylinder(Vector3(0, 0.1, 0), Vector3(0, h, 0), 0.07, 0.05, METAL, 6)
	var heads := 1 + int(tier >= 3) + int(tier >= 5)
	for k in heads:
		var a := TAU * k / heads + 0.6
		var off := Vector3(cos(a), 0, sin(a)) * (0.0 if heads == 1 else 0.28)
		var head := off + Vector3(0.18, h - 0.05, 0)
		lp.cylinder(Vector3(0, h - 0.1, 0), head + Vector3(0, 0.05, 0), 0.03, 0.03, METAL, 4)
		lp.cylinder(head + Vector3(0, 0.12, 0), head - Vector3(0, 0.08, 0), 0.08, 0.17 + tier * 0.015, color, 7)
	if tier >= 2:
		lp.cylinder(Vector3(0, h * 0.55, 0), Vector3(0, h * 0.55 + 0.08, 0), 0.14, 0.14, color.darkened(0.2), 8)
	if tier >= 4:
		lp.box(Vector3(0, 0.3, 0), Vector3(0.45, 0.35, 0.45), DARK, Basis.IDENTITY)


## Filtro: depósito con tapas, tuberías y (tiers altos) un segundo depósito y manómetro.
func _filter(lp: LowPoly, tier: int, color: Color) -> void:
	var h := 0.85 + tier * 0.12
	var tanks := 1 + int(tier >= 3) + int(tier >= 5)
	for k in tanks:
		var off := Vector3((k - (tanks - 1) / 2.0) * 0.42, 0, 0)
		var r := 0.32 if tanks == 1 else 0.2
		lp.cylinder(off + Vector3(0, 0.12, 0), off + Vector3(0, h, 0), r, r, color, 8)
		lp.cylinder(off + Vector3(0, h, 0), off + Vector3(0, h + 0.1, 0), r * 0.9, r * 0.6, METAL, 8)
		lp.cylinder(off + Vector3(0, 0.3, 0), off + Vector3(0, 0.36, 0), r * 1.05, r * 1.05, METAL, 8)
	# Tuberías que entran en la arena
	lp.cylinder(Vector3(-0.35, 0.5, 0.25), Vector3(-0.55, 0.5, 0.45), 0.05, 0.05, METAL.darkened(0.1), 5)
	lp.cylinder(Vector3(-0.55, 0.5, 0.45), Vector3(-0.55, 0.05, 0.45), 0.05, 0.05, METAL.darkened(0.1), 5)
	lp.cylinder(Vector3(0.3, 0.35, -0.3), Vector3(0.55, 0.35, -0.5), 0.045, 0.045, METAL.darkened(0.1), 5)
	if tier >= 2:
		lp.sphere(Vector3(0.0, h * 0.65, 0.33), Vector3(0.07, 0.07, 0.03), Color(0.95, 0.95, 0.9), 6, 2)


## Generador: caja con rejillas y chimenea; la turbina va aparte (gira).
func _generator(lp: LowPoly, tier: int, color: Color) -> void:
	var h := 0.75 + tier * 0.1
	lp.box(Vector3(0, 0.12 + h / 2.0, -0.05), Vector3(0.95, h, 0.75), color)
	lp.box(Vector3(0, 0.12 + h + 0.04, -0.05), Vector3(1.0, 0.08, 0.8), color.darkened(0.25))
	# Rejillas
	for k in 3:
		lp.box(Vector3(0.48, 0.3 + k * 0.15, -0.05), Vector3(0.02, 0.06, 0.55), DARK)
	# Soporte del eje de la turbina
	lp.cylinder(Vector3(0, 0.55 + tier * 0.06, 0.3), Vector3(0, 0.55 + tier * 0.06, 0.42), 0.08, 0.08, METAL, 6)
	if tier >= 3:
		lp.cylinder(Vector3(-0.3, 0.12 + h, -0.25), Vector3(-0.3, 0.12 + h + 0.4 + tier * 0.05, -0.25), 0.09, 0.07, DARK, 6)
	if tier >= 5:
		lp.cylinder(Vector3(0.3, 0.12 + h, -0.25), Vector3(0.3, 0.12 + h + 0.35, -0.25), 0.08, 0.06, DARK, 6)


## Turbina (gira alrededor de su eje Z): buje y aspas; más aspas en los tiers altos.
func _turbine_mesh(tier: int, color: Color) -> ArrayMesh:
	var key := "turbine_%d" % tier
	if _mesh_cache.has(key):
		return _mesh_cache[key]
	var lp := LowPoly.new()
	lp.sphere(Vector3.ZERO, Vector3(0.09, 0.09, 0.07), METAL, 6, 3)
	var blades := 3 + int(tier >= 3) + int(tier >= 5)
	var length := 0.32 + tier * 0.03
	for k in blades:
		var a := TAU * k / blades
		var dir := Vector3(cos(a), sin(a), 0)
		var side := Vector3(-sin(a), cos(a), 0)
		lp.tri_double(dir * 0.05, dir * length + side * 0.06, dir * length - side * 0.02 + Vector3(0, 0, 0.03), color.lightened(0.3))
		lp.tri_double(dir * 0.05, dir * length - side * 0.02 + Vector3(0, 0, 0.03), dir * 0.05 - side * 0.04, color.lightened(0.15))
	var mesh := lp.commit()
	_mesh_cache[key] = mesh
	return mesh


## Cámara de descompresión: cápsula tumbada con ojos de buey.
func _chamber(lp: LowPoly, color: Color) -> void:
	lp.cylinder(Vector3(-0.5, 0.5, 0), Vector3(0.5, 0.5, 0), 0.38, 0.38, color, 10)
	lp.sphere(Vector3(-0.5, 0.5, 0), Vector3(0.2, 0.38, 0.38), color.darkened(0.1), 8, 4)
	lp.sphere(Vector3(0.5, 0.5, 0), Vector3(0.2, 0.38, 0.38), color.darkened(0.1), 8, 4)
	for k in 2:
		lp.sphere(Vector3(-0.2 + k * 0.4, 0.55, 0.37), Vector3(0.09, 0.09, 0.03), Color(0.3, 0.75, 0.95), 6, 2)
	lp.box(Vector3(-0.35, 0.18, 0), Vector3(0.12, 0.16, 0.5), METAL)
	lp.box(Vector3(0.35, 0.18, 0), Vector3(0.12, 0.16, 0.5), METAL)
