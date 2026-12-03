extends Node3D
## Empleados: buzos pequeños con casco, botella y aletas, del color de su rol. La posición
## lógica cambia 4 veces por segundo (tick); aquí se interpola, se balancean al andar, miran
## hacia donde van y sueltan burbujas. Al descansar se tumban.

const ContactShadow = preload("res://scripts/world/contact_shadow.gd")
const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Ambience = preload("res://scripts/world/ambience.gd")

const SMOOTH := 10.0  # rapidez con la que el buzo alcanza su posición lógica
const BRASS := Color(0.85, 0.66, 0.3)
const VISOR := Color(0.25, 0.6, 0.75)

var grid: Node3D  # SandGrid
var _divers: Dictionary = {}  # id de empleado -> {root, body, last}
var _meshes: Dictionary = {}  # color -> ArrayMesh
var _material: StandardMaterial3D
var _time := 0.0


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	_material = LowPoly.vertex_color_material(0.6)
	rebuild()
	Events.staff_changed.connect(rebuild)
	Events.game_loaded.connect(rebuild)


func rebuild() -> void:
	var alive := {}
	for e: Dictionary in GameState.staff:
		var id := int(e["id"])
		alive[id] = true
		if not _divers.has(id):
			_divers[id] = _make_diver(e)
	for id: int in _divers.keys():
		if not alive.has(id):
			(_divers[id]["root"] as Node).queue_free()
			_divers.erase(id)


func _make_diver(e: Dictionary) -> Dictionary:
	var root := Node3D.new()
	root.position = _target(e)
	add_child(root)
	var body := MeshInstance3D.new()
	var color := Color.from_string(str(DataLoader.staff_roles()[e["role"]]["color"]), Color.WHITE)
	body.mesh = _diver_mesh(color)
	body.material_override = _material
	root.add_child(body)
	# Sombra de contacto que acompaña al buzo (ARTE.md §3)
	var shadow := MeshInstance3D.new()
	shadow.mesh = ContactShadow.mesh()
	shadow.material_override = ContactShadow.material()
	shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shadow.transform = ContactShadow.at(Vector3(0, ContactShadow.HEIGHT, 0), 0.32)
	root.add_child(shadow)
	var bubbles := GPUParticles3D.new()
	bubbles.amount = 3
	bubbles.lifetime = 2.2
	var pm := ParticleProcessMaterial.new()
	pm.direction = Vector3.UP
	pm.spread = 15.0
	pm.initial_velocity_min = 0.7
	pm.initial_velocity_max = 1.0
	pm.gravity = Vector3(0, 0.3, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.1
	bubbles.process_material = pm
	bubbles.draw_pass_1 = Ambience.bubble_mesh(0.045)
	bubbles.position = Vector3(0, 0.95, -0.05)
	bubbles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(bubbles)
	return {"root": root, "body": body, "phase": randf() * TAU}


func _process(delta: float) -> void:
	_time += delta
	var t := clampf(delta * SMOOTH, 0.0, 1.0)
	for e: Dictionary in GameState.staff:
		var d: Dictionary = _divers.get(int(e["id"]), {})
		if d.is_empty():
			continue
		var root: Node3D = d["root"]
		var body: MeshInstance3D = d["body"]
		var target := _target(e)
		var move := target - root.position
		move.y = 0.0
		root.position = root.position.lerp(target, t)
		var resting: bool = e["state"] == "resting"
		var walking := move.length() > 0.02 and not resting
		var ph := float(d["phase"])
		# Mira hacia donde va
		if walking:
			var yaw := atan2(move.x, move.z)
			root.rotation.y = lerp_angle(root.rotation.y, yaw, t)
		# Balanceo al andar (o flotar suave quieto) y tumbado al descansar
		var bob := sin(_time * (9.0 if walking else 2.0) + ph) * (0.06 if walking else 0.03)
		body.position.y = bob
		body.rotation.z = lerpf(body.rotation.z, PI / 2.0 if resting else sin(_time * 9.0 + ph) * 0.12 * float(walking), t)


## Buzo bajo un punto de la pantalla, o -1.
func pick(camera: Camera3D, screen_pos: Vector2) -> int:
	var origin := camera.project_ray_origin(screen_pos)
	var dir := camera.project_ray_normal(screen_pos)
	for id: int in _divers:
		var mi: MeshInstance3D = _divers[id]["body"]
		var aabb := (mi.global_transform * mi.get_aabb()).grow(0.2)
		if aabb.intersects_ray(origin, dir) != null:
			return id
	return -1


func _target(e: Dictionary) -> Vector3:
	var pos: Vector2 = e["pos"]
	return grid.cell_pos_to_world(pos)


## Buzo low-poly (~1,1 m) mirando a +Z: traje del color del rol, casco de latón con visera,
## botella amarilla a la espalda, cinturón y aletas.
func _diver_mesh(color: Color) -> ArrayMesh:
	var key := color.to_html()
	if not _meshes.has(key):
		_meshes[key] = diver_mesh(color)
	return _meshes[key]


## Malla del buzo. `chibi`: cabeza (casco) grande, para los retratos del panel de personal.
static func diver_mesh(color: Color, chibi: bool = false) -> ArrayMesh:
	var lp := LowPoly.new()
	var suit := color
	var dark := color.darkened(0.35)
	var hs := 1.55 if chibi else 1.0  # tamaño del casco
	# Piernas y aletas
	for side in [-1.0, 1.0]:
		lp.cylinder(Vector3(side * 0.09, 0.05, 0), Vector3(side * 0.09, 0.38, 0), 0.06, 0.08, dark, 5)
		lp.box(Vector3(side * 0.1, 0.03, 0.12), Vector3(0.13, 0.03, 0.3), Color(0.1, 0.1, 0.12))
	# Cuerpo y cinturón
	lp.sphere(Vector3(0, 0.55, 0), Vector3(0.19, 0.22, 0.15), suit, 7, 4)
	lp.cylinder(Vector3(0, 0.4, 0), Vector3(0, 0.45, 0), 0.17, 0.17, Color(0.15, 0.15, 0.18), 7)
	# Brazos
	for side in [-1.0, 1.0]:
		lp.cylinder(Vector3(side * 0.18, 0.68, 0), Vector3(side * 0.24, 0.45, 0.06), 0.05, 0.04, suit.darkened(0.1), 5)
	# Botella
	lp.cylinder(Vector3(0, 0.42, -0.17), Vector3(0, 0.78, -0.17), 0.08, 0.08, Color(1.0, 0.82, 0.2), 6)
	# Casco de latón con visera (y, en el retrato, una franja del color del rol)
	var hc := Vector3(0, 0.74 + 0.14 * hs, 0)
	lp.sphere(hc, Vector3(0.16, 0.15, 0.16) * hs, BRASS, 8 if not chibi else 12, 4 if not chibi else 6)
	lp.sphere(hc + Vector3(0, 0, 0.12 * hs), Vector3(0.09, 0.08, 0.05) * hs, VISOR, 6 if not chibi else 10, 3 if not chibi else 5)
	lp.cylinder(Vector3(0, 0.74, 0), Vector3(0, 0.78, 0), 0.15 * (1.0 + (hs - 1.0) * 0.5), 0.15 * (1.0 + (hs - 1.0) * 0.5), BRASS.darkened(0.2), 8)
	if chibi:
		lp.cylinder(hc + Vector3(0, 0.1 * hs, 0), hc + Vector3(0, 0.14 * hs, 0), 0.135 * hs, 0.11 * hs, suit, 12)
		# Ojos detrás de la visera
		for side in [-1.0, 1.0]:
			lp.sphere(hc + Vector3(side * 0.035 * hs, 0.01, 0.15 * hs), Vector3.ONE * 0.016 * hs, Color(0.05, 0.05, 0.08), 5, 2)
	return lp.commit()
