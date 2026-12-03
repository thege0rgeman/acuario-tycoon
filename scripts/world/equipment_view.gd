extends Node3D
## Equipos con modelo propio (equipment_models.gd). Con poca salud parpadean, y al llegar al
## suelo de salud se apagan (la turbina se para, el foco no alumbra, no salen burbujas).
## Rendimiento: una MultiMesh por tipo de equipo para los cuerpos, y otras por tier para
## bombillas, conos de luz y turbinas; las burbujas de todos los filtros salen de un único
## sistema de partículas. Las llamadas de dibujo ya no crecen con el número de equipos.

const ContactShadow = preload("res://scripts/world/contact_shadow.gd")
const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Ambience = preload("res://scripts/world/ambience.gd")
const Models = preload("res://scripts/world/equipment_models.gd")
const CONE_SHADER = preload("res://assets/shaders/light_cone.gdshader")
const LAMP_SHADER = preload("res://assets/shaders/lamp.gdshader")
const BODY_SHADER = preload("res://assets/shaders/equipment.gdshader")
const TANK_SHADER = preload("res://assets/shaders/water_tank.gdshader")
## Piloto de estado (ARTE.md §5c): bien, necesita cuidados, roto
const PILOT_COLORS := [Color("#FF3B30"), Color("#FFB020"), Color("#4CE06A")]
const LAMP_ON := Color(1.0, 0.8, 0.5, 1.0)
const LAMP_OFF := Color(0.3, 0.3, 0.28, 0.0)
const MAX_BUBBLES := 240

var _shadows: MultiMeshInstance3D
var grid: Node3D  # SandGrid
## Por equipo: {type, tier, res, base: Transform3D, body, bulb, cone, turbine (índices), angle, seed, state}
var _items: Array = []
var _groups: Dictionary = {}  # clave ("z1_2|body:id", "z1_2|bulbs:t"...: agrupadas por sala para el descarte) -> MultiMeshInstance3D
var _body_material: ShaderMaterial
var _tank_material: ShaderMaterial
var _lamp_material: ShaderMaterial
var _cone_material: ShaderMaterial
var _select: MeshInstance3D
var _bubbles: GPUParticles3D
var _bubble_key := ""
var _selected: int = -1
var _time := 0.0


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	_body_material = ShaderMaterial.new()
	_body_material.shader = BODY_SHADER
	_tank_material = ShaderMaterial.new()
	_tank_material.shader = TANK_SHADER
	_lamp_material = ShaderMaterial.new()
	_lamp_material.shader = LAMP_SHADER
	_cone_material = ShaderMaterial.new()
	_cone_material.shader = CONE_SHADER
	_select = MeshInstance3D.new()
	var overlay := StandardMaterial3D.new()
	overlay.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	overlay.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	overlay.albedo_color = Color(0.25, 0.88, 0.77, 0.5)
	_select.material_override = overlay
	_select.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_select.visible = false
	add_child(_select)
	_bubbles = _make_bubbles()
	add_child(_bubbles)
	rebuild()
	Events.equipment_changed.connect(rebuild)
	Events.game_loaded.connect(rebuild)
	Events.maintenance_done.connect(refresh)
	Events.sim_tick.connect(func(_dt: float) -> void: refresh())


func rebuild() -> void:
	for key: String in _groups:
		(_groups[key] as Node).queue_free()
	_groups.clear()
	_items.clear()
	if _shadows == null:
		_shadows = ContactShadow.multimesh()
		add_child(_shadows)
	_shadows.multimesh.instance_count = GameState.equipment.size()
	var counts := {}
	for i in GameState.equipment.size():
		var data := GameState.equipment_data(i)
		var tier := int(data.get("tier", 1))
		var res := str(data["resource"])
		var item := {"type": str(data["id"]), "tier": tier, "res": res, "seed": randf(), "angle": randf() * TAU,
			"state": 2, "bulb": -1, "cone": -1, "turbine": -1, "tank": -1, "speed": 1.0,
			"g": _zone(GameState.equipment[i]["cell"])}
		item["body"] = _count(counts, str(item["g"]) + "body:" + str(item["type"]))
		if res == "light":
			item["bulb"] = _count(counts, str(item["g"]) + "bulbs:%d" % tier)
			item["cone"] = _count(counts, str(item["g"]) + "cone:%d" % tier)
		elif res == "water":
			item["tank"] = _count(counts, str(item["g"]) + "tank:%d" % tier)
		elif res == "electricity":
			item["turbine"] = _count(counts, str(item["g"]) + "turbine:%d" % tier)
		_items.append(item)
	for key: String in counts:
		var parts := key.split("|")[1].split(":")
		var mesh: Mesh
		var mat: Material = _body_material
		var colors := false
		var custom := false
		match parts[0]:
			"body":
				mesh = Models.body(DataLoader.equipment_types()[parts[1]])
				custom = true
			"tank":
				mesh = Models.tank(int(parts[1]))
				mat = _tank_material
				custom = true
			"bulbs":
				mesh = Models.bulbs(int(parts[1]))
				mat = _lamp_material
				colors = true
			"cone":
				mesh = Models.cone(int(parts[1]))
				mat = _cone_material
				colors = true
			"turbine":
				mesh = Models.turbine(int(parts[1]), _turbine_color(int(parts[1])))
		var mmi := MultiMeshInstance3D.new()
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = colors
		mm.use_custom_data = custom
		mm.mesh = mesh
		mm.instance_count = int(counts[key])
		mmi.multimesh = mm
		mmi.material_override = mat
		# Sin sombra del sol: los equipos tienen sombra de contacto (ARTE.md §3) y así se ahorran triángulos
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
		_groups[key] = mmi
	refresh()
	_update_lights()
	_update_turbines(0.0)


## Zona de las MultiMesh de equipos. En la Estación Abisal se ve casi todo a la vez, así que una
## sola zona (una llamada de dibujo por modelo) sale más barata que repartirlas por salas.
static func _zone(_cell: Vector2i) -> String:
	return "z|"


static func _count(counts: Dictionary, key: String) -> int:
	var n := int(counts.get(key, 0))
	counts[key] = n + 1
	return n


func _turbine_color(tier: int) -> Color:
	for id: String in DataLoader.equipment_types():
		var d: Dictionary = DataLoader.equipment_types()[id]
		if d["resource"] == "electricity" and int(d.get("tier", 1)) == tier:
			return Color.from_string(str(d["color"]), Color.WHITE)
	return Color.WHITE


## Resalta el equipo que se está moviendo (-1 = ninguno).
func set_selected(index: int) -> void:
	_selected = index
	refresh()


func _mm(key: String) -> MultiMesh:
	return (_groups[key] as MultiMeshInstance3D).multimesh


func refresh() -> void:
	var bubble_points: Array[Vector3] = []
	for i in _items.size():
		if i >= GameState.equipment.size():
			break
		var e: Dictionary = GameState.equipment[i]
		var item: Dictionary = _items[i]
		var s := Models.scale_for(int(item["tier"]))
		var base := Transform3D(Basis.from_scale(Vector3.ONE * s), grid.cell_to_world(e["cell"]))
		item["base"] = base
		# Sombra de contacto (ARTE.md §3): sobre la plataforma, o sobre la arena (Cámara)
		var y := ContactShadow.HEIGHT if item["res"] == "rest" else 0.17
		_shadows.multimesh.set_instance_transform(i, ContactShadow.at(base.origin + Vector3(0, y, 0), 0.62 * s * (1.6 if item["res"] == "rest" else 1.0)))
		_mm(str(item["g"]) + "body:" + str(item["type"])).set_instance_transform(int(item["body"]), base)
		if int(item["bulb"]) >= 0:
			_mm(str(item["g"]) + "bulbs:%d" % item["tier"]).set_instance_transform(int(item["bulb"]), base)
			_mm(str(item["g"]) + "cone:%d" % item["tier"]).set_instance_transform(int(item["cone"]), base)
		var health := float(e["health"])
		# 0 = apagado (suelo de salud), 1 = parpadea (necesita cuidados), 2 = bien
		var state := 2
		if health <= GameState.econ("health_floor") + 0.01:
			state = 0
		elif GameState.needs_care(health):
			state = 1
		item["state"] = state
		# Más rápido cuanto más produce: capacidad del tier y rendimiento según la salud
		item["speed"] = 0.0 if state == 0 else GameState.health_output(health) * (0.7 + 0.15 * int(item["tier"]))
		if int(item["tank"]) >= 0:
			var tm := _mm(str(item["g"]) + "tank:%d" % item["tier"])
			tm.set_instance_transform(int(item["tank"]), base)
			tm.set_instance_custom_data(int(item["tank"]), Color(3.0 * float(item["speed"]), 0.0 if state == 0 else 1.0, 0, 0))
		if item["res"] == "water" and state == 2:
			bubble_points.append(base * Models.bubble_position(int(item["tier"])))
	_update_bubbles(bubble_points)
	if _selected >= 0 and _selected < _items.size() and _items[_selected].has("base"):
		_select.mesh = Models.body(DataLoader.equipment_types()[_items[_selected]["type"]])
		_select.transform = (_items[_selected]["base"] as Transform3D).scaled_local(Vector3.ONE * 1.04)
		_select.visible = true
	else:
		_select.visible = false


func _process(delta: float) -> void:
	_time += delta
	_update_turbines(delta)
	_update_lights()


func _update_turbines(delta: float) -> void:
	for item: Dictionary in _items:
		if int(item["turbine"]) < 0 or not item.has("base"):
			continue
		var state := int(item["state"])
		var speed := 4.0 * float(item["speed"])
		item["angle"] = float(item["angle"]) + speed * delta
		var tier := int(item["tier"])
		var local := Transform3D(Basis(Models.TURBINE_AXIS, float(item["angle"])), Models.hub_position(tier))
		_mm(str(item["g"]) + "turbine:%d" % tier).set_instance_transform(int(item["turbine"]), (item["base"] as Transform3D) * local)


func _update_lights() -> void:
	for item: Dictionary in _items:
		if not item.has("base"):
			continue
		var state := int(item["state"])
		var on := state == 2 or (state == 1 and _flicker(float(item["seed"])))
		# Piloto de estado y brillo del recurso (anillo, franjas), en los datos de la instancia
		var pilot: Color = PILOT_COLORS[state]
		_mm(str(item["g"]) + "body:" + str(item["type"])).set_instance_custom_data(int(item["body"]), Color(pilot.r, pilot.g, pilot.b, 1.0 if on else 0.0))
		if int(item["bulb"]) < 0:
			continue
		var tier := int(item["tier"])
		_mm(str(item["g"]) + "bulbs:%d" % tier).set_instance_color(int(item["bulb"]), LAMP_ON if on else LAMP_OFF)
		_mm(str(item["g"]) + "cone:%d" % tier).set_instance_color(int(item["cone"]), Color(float(item["speed"]), 1, 1, 1.0 if on else 0.0))


## Parpadeo irregular (encendido la mayor parte del tiempo).
func _flicker(seed: float) -> bool:
	var t := _time * 7.0 + seed * 13.0
	return sin(t) + sin(t * 2.3 + 1.0) * 0.6 > -0.4


## Burbujas de todos los filtros sanos: un solo sistema de partículas que sale de sus tapas.
func _make_bubbles() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.lifetime = 2.5
	p.amount = 8
	p.emitting = false
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.direction = Vector3.UP
	pm.spread = 12.0
	pm.initial_velocity_min = 0.6
	pm.initial_velocity_max = 1.0
	pm.gravity = Vector3(0, 0.4, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.2
	p.process_material = pm
	p.draw_pass_1 = Ambience.bubble_mesh(0.05)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-40, -1, -40), Vector3(80, 12, 80))
	return p


func _update_bubbles(points: Array[Vector3]) -> void:
	var key := str(points)
	if key == _bubble_key:
		return
	_bubble_key = key
	if points.is_empty():
		_bubbles.emitting = false
		return
	var img := Image.create(points.size(), 1, false, Image.FORMAT_RGBF)
	for i in points.size():
		img.set_pixel(i, 0, Color(points[i].x, points[i].y, points[i].z))
	var pm: ParticleProcessMaterial = _bubbles.process_material
	pm.emission_point_texture = ImageTexture.create_from_image(img)
	pm.emission_point_count = points.size()
	_bubbles.amount = clampi(points.size() * 3, 3, MAX_BUBBLES)
	_bubbles.emitting = true


## Equipo bajo un punto de la pantalla (por su caja 3D), o -1.
func pick(camera: Camera3D, screen_pos: Vector2) -> int:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	var best := -1
	var best_dist := INF
	for i in _items.size():
		var item: Dictionary = _items[i]
		if not item.has("base"):
			continue
		var aabb := (item["base"] as Transform3D) * Models.body(DataLoader.equipment_types()[item["type"]]).get_aabb()
		var hit: Variant = aabb.intersects_ray(origin, dir)
		if hit != null:
			var d := origin.distance_to(hit)
			if d < best_dist:
				best_dist = d
				best = i
	return best
