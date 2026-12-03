extends Node
## Miniaturas renderizadas de corales y equipos para los paneles (CONSTRUIR, INSTALACIONES), y
## retratos chibi del personal ("staff", id = rol: su buzo con el traje del color del rol).
## Cada modelo se dibuja una sola vez en un SubViewport aparte (mundo propio, fondo
## transparente) y se guarda como textura. Uso desde la UI:
##   row.add_child(Thumbnails.rect(self, "coral", coral_id, 110.0))
## El TextureRect aparece vacío y recibe su imagen en cuanto está lista (1-2 fotogramas).

const DataLoader = preload("res://scripts/core/data_loader.gd")
const CoralModels = preload("res://scripts/world/coral_models.gd")
const EquipmentModels = preload("res://scripts/world/equipment_models.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Palette = preload("res://scripts/world/palette.gd")
const CORAL_SHADER = preload("res://assets/shaders/coral.gdshader")
const StaffView = preload("res://scripts/world/staff_view.gd")
const SIZE := 192

var _viewport: SubViewport
var _pivot: Node3D
var _camera: Camera3D
var _queue: Array = []        # [kind, id]
var _waiting: Dictionary = {} # clave -> [TextureRect]
var _cache: Dictionary = {}   # clave -> Texture2D
var _busy := false


## TextureRect con la miniatura de un coral ("coral") o un equipo ("equipment").
static func rect(owner: Node, kind: String, id: String, side: float) -> TextureRect:
	var r := TextureRect.new()
	r.custom_minimum_size = Vector2(side, side)
	r.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_service(owner).request(kind, id, r)
	if kind == "equipment":
		var d: Dictionary = DataLoader.equipment_types().get(id, {})
		if d.get("resource", "rest") != "rest":
			r.add_child(_tier_badge(int(d.get("tier", 1)), EquipmentModels.RESOURCE_COLORS.get(d["resource"], Color.WHITE), side))
	return r


## Insignia "T3" en la esquina de la miniatura, del color del recurso.
static func _tier_badge(tier: int, color: Color, side: float) -> Control:
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.04, 0.1, 0.15, 0.85)
	sb.border_color = color
	sb.set_border_width_all(2)
	sb.set_corner_radius_all(8)
	sb.content_margin_left = 6
	sb.content_margin_right = 6
	panel.add_theme_stylebox_override("panel", sb)
	var l := Label.new()
	l.text = "T%d" % tier
	l.add_theme_font_size_override("font_size", int(side * 0.2))
	l.add_theme_color_override("font_color", color.lightened(0.3))
	panel.add_child(l)
	panel.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	panel.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return panel


static var _instance: Node


static func _service(owner: Node) -> Node:
	if _instance == null or not is_instance_valid(_instance):
		_instance = load("res://scripts/ui/thumbnails.gd").new()
		_instance.name = "Thumbnails"
		owner.get_tree().root.add_child.call_deferred(_instance)
	return _instance


func _ready() -> void:
	_viewport = SubViewport.new()
	_viewport.size = Vector2i(SIZE, SIZE)
	_viewport.own_world_3d = true
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_viewport)
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.6, 0.75, 0.8)
	env.ambient_light_energy = 0.7
	var we := WorldEnvironment.new()
	we.environment = env
	_viewport.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, 30, 0)
	sun.light_energy = 1.1
	_viewport.add_child(sun)
	_camera = Camera3D.new()
	_camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	_camera.rotation_degrees = Vector3(-28, 45, 0)
	_viewport.add_child(_camera)
	_pivot = Node3D.new()
	_viewport.add_child(_pivot)
	if not _queue.is_empty():
		_next.call_deferred()


func request(kind: String, id: String, r: TextureRect) -> void:
	var key := kind + ":" + id
	if _cache.has(key):
		r.texture = _cache[key]
		return
	if not _waiting.has(key):
		_waiting[key] = []
		_queue.append([kind, id])
	(_waiting[key] as Array).append(r)
	if is_inside_tree() and not _busy:
		_next.call_deferred()


func _next() -> void:
	if _busy or _queue.is_empty() or _viewport == null:
		return
	_busy = true
	while not _queue.is_empty():
		var item: Array = _queue.pop_front()
		var key := str(item[0]) + ":" + str(item[1])
		for child in _pivot.get_children():
			child.queue_free()
		await get_tree().process_frame
		var aabb := _build(str(item[0]), str(item[1]))
		_frame(aabb)
		_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img := _viewport.get_texture().get_image()
		if img == null or img.is_empty():
			continue  # sin GPU (p. ej. headless): se quedan sin miniatura
		var tex := ImageTexture.create_from_image(img)
		_cache[key] = tex
		for r in _waiting.get(key, []):
			if is_instance_valid(r):  # el panel pudo rehacerse mientras tanto
				(r as TextureRect).texture = tex
		_waiting.erase(key)
	_busy = false


## Coloca el modelo y devuelve su caja (para encuadrarlo).
func _build(kind: String, id: String) -> AABB:
	var parts: Array = []  # [mesh, material, transform, instance_params]
	if kind == "staff":
		var role: Dictionary = DataLoader.staff_roles().get(id, {})
		var mesh := StaffView.diver_mesh(Color.from_string(str(role.get("color", "#ffffff")), Color.WHITE), true)
		var mi := MeshInstance3D.new()
		mi.mesh = mesh
		mi.material_override = LowPoly.vertex_color_material(0.6)
		mi.rotation_degrees = Vector3(0, -20, 0)
		_pivot.add_child(mi)
		# Retrato: de la cintura para arriba
		var full := mesh.get_aabb()
		return AABB(Vector3(full.position.x, 0.5, full.position.z), Vector3(full.size.x, full.end.y - 0.5, full.size.z))
	if kind == "coral":
		var c: Dictionary = DataLoader.corals()[id]
		var tier := int(c["tier"])
		var prop: Vector2 = CoralModels.proportions(tier)
		var h := 1.0 if prop.y <= 0.0 else float(c.get("height", 1.0)) * prop.y / prop.x
		var mat := ShaderMaterial.new()
		mat.shader = CORAL_SHADER
		var st: Array = CoralModels.style(tier)
		parts.append([CoralModels.mesh_for(tier, Palette.coral(tier, Color.from_string(str(c["color"]), Color.WHITE))), mat,
			Transform3D(Basis.from_scale(Vector3(1, h, 1)), Vector3.ZERO), {"glow": st[0], "pulse": 0.0}])
	else:
		var d: Dictionary = DataLoader.equipment_types()[id]
		var tier := int(d.get("tier", 1))
		parts.append([EquipmentModels.body(d), LowPoly.vertex_color_material(0.7), Transform3D.IDENTITY, {}])
		match str(d["resource"]):
			"light":
				var lamp := StandardMaterial3D.new()
				lamp.albedo_color = Color(1.0, 0.95, 0.75)
				lamp.emission_enabled = true
				lamp.emission = Color(1.0, 0.9, 0.6)
				lamp.emission_energy_multiplier = 1.5
				parts.append([EquipmentModels.bulbs(tier), lamp, Transform3D.IDENTITY, {}])
			"water":
				var glass := StandardMaterial3D.new()
				glass.vertex_color_use_as_albedo = true
				glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				glass.albedo_color = Color(1, 1, 1, 0.55)
				parts.append([EquipmentModels.tank(tier), glass, Transform3D.IDENTITY, {}])
			"electricity":
				parts.append([EquipmentModels.turbine(tier, Color.from_string(str(d["color"]), Color.WHITE)),
					LowPoly.vertex_color_material(0.7), Transform3D(Basis.IDENTITY, EquipmentModels.hub_position(tier)), {}])
	var box := AABB()
	var first := true
	for p: Array in parts:
		var mi := MeshInstance3D.new()
		mi.mesh = p[0]
		mi.material_override = p[1]
		mi.transform = p[2]
		_pivot.add_child(mi)
		for k: String in p[3]:
			mi.set_instance_shader_parameter(k, p[3][k])
		var b: AABB = mi.transform * (p[0] as Mesh).get_aabb()
		box = b if first else box.merge(b)
		first = false
	return box


## Encuadra la caja con la cámara isométrica.
func _frame(box: AABB) -> void:
	var center := box.get_center()
	var radius := box.size.length() * 0.5
	_camera.size = radius * 1.45
	_camera.position = center + _camera.global_transform.basis.z * 10.0
	_camera.near = 0.1
	_camera.far = 30.0
