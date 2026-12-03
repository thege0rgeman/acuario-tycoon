extends Node3D
## Estados de las salas de la Estación Abisal (docs/ARTE.md §10b), solo presentación:
##   - Siguiente: plano holográfico turquesa del módulo, andamios, grúa pequeña, barra de progreso y
##     obra por fases según el progreso (base, nervios, cristal e interior apagado; a 100 %, late).
##   - Abriendo (2,5 s): ¡pum! se encienden las luces de la sala, caen los andamios, destello y burbujas, las ventanas de los
##     pasillos se encienden en cadena desde la sala anterior; la cámara se acerca.
##   - Con las 15 abiertas: faro en la torre y submarinos que van y vienen.
## Las ventanas (sand_grid "Ventanas", windows.gdshader) se encienden por grupos con `lit`.

const Station = preload("res://scripts/world/station.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Palette = preload("res://scripts/world/palette.gd")
const Diorama = preload("res://scripts/world/diorama.gd")
const RoomThemes = preload("res://scripts/world/room_themes.gd")
const PROP_SHADER = preload("res://assets/shaders/prop_anim.gdshader")
const HOLO_SHADER = preload("res://assets/shaders/holo.gdshader")
const BUILD_SHADER = preload("res://assets/shaders/build.gdshader")
const GLASS_SHADER = preload("res://assets/shaders/glass.gdshader")
const DataLoader = preload("res://scripts/core/data_loader.gd")

const OPEN_TIME := 2.5
const GROUPS := 24
const BAR_W := 2.6
const BAR_Y := 4.1  # por encima del remate del módulo

var grid: Node3D
var reef_view: Node3D
var camera: Camera3D

var _open := 0                      # salas abiertas que ya se ven abiertas
var _lit := PackedFloat32Array()    # encendido de cada grupo de ventanas (0..1)
var _next: Node3D                   # obras de la sala siguiente
var _bar_fill: MeshInstance3D
var _build_mats: Array = []         # plano, obra y cristal de la sala siguiente (umbral de construcción)
## Progreso forzado (capturas de depuración); < 0 = el del juego
var debug_progress := -1.0
const OBRAS_FILE := "user://obras.cfg"
var _best := -1.0                   # máximo progreso alcanzado por la obra actual
var _best_room := -1
var _earned_seen := 0.0             # total ganado en esta partida (si baja: partida nueva o prestigio)
var _finale: Node3D                 # faro y submarinos (todo abierto)
var _subs: Array[Node3D] = []
var _time := 0.0


func setup(sand_grid: Node3D, reefs: Node3D, cam: Camera3D) -> void:
	grid = sand_grid
	reef_view = reefs
	camera = cam
	_lit.resize(GROUPS)
	Events.room_opened.connect(_on_room_opened)
	Events.game_loaded.connect(_sync)
	Events.game_loaded.connect(func() -> void: _best_room = -1)  # otra partida: se vuelve a leer
	Events.game_saved.connect(_save_best)
	Events.sim_tick.connect(func(_dt: float) -> void: _update_bar())
	_sync()


## Estado sin animación (al cargar o al empezar).
func _sync() -> void:
	_open = GameState.rooms_open
	for g in GROUPS:
		_lit[g] = 0.0
	for ci in Station.CORRIDORS.size():
		if int(Station.CORRIDORS[ci][1]) <= _open:
			_lit[ci] = 1.1
	for n in range(1, _open + 1):
		var t := Station.terrace_of(n)
		if t >= 0:
			_lit[Station.STRIP_GROUP + t] = 1.1
	_push_lit()
	_build_next()
	_build_finale()


func _push_lit() -> void:
	var mat: ShaderMaterial = grid.windows_material
	if mat != null:
		mat.set_shader_parameter("lit", _lit)


func _on_room_opened(n: int) -> void:
	if n <= _open:
		return  # subida de nivel: nada que abrir
	if n != _open + 1:
		_sync()
		return
	_open = n
	_play_opening(n)


# ---------------------------------------------------------------- sala siguiente

func _build_next() -> void:
	if _next != null:
		_next.queue_free()
		_next = null
		_bar_fill = null
	var n := GameState.next_room()
	if n < 0:
		return
	var c := Station.room_origin(n)
	_next = Node3D.new()
	_next.name = "SalaSiguiente"
	add_child(_next)
	_build_mats.clear()
	var top := float(DataLoader.reef_types()[DataLoader.room_reef_type()].get("height", 0.4))
	var accent: Color = RoomThemes.theme(n)["accent"]
	# Plano holográfico: el mismo módulo de sala y círculos en el suelo. Solo se ven las piezas
	# que aún faltan (el orden de construcción va en el vértice; holo.gdshader `build`).
	var holo := LowPoly.new()
	Diorama.module(n, c, top, accent, holo, holo, holo, true)
	var r0 := holo.mark()
	for r in [1.0, 1.6, 2.15]:
		_ring(holo, c + Vector3(0, 0.08, 0), r, 0.025)
	Diorama._tag(holo, r0, Diorama.STAGE_BASE)
	var hm := ShaderMaterial.new()
	hm.shader = HOLO_SHADER
	hm.set_shader_parameter("strength", 0.3)  # tenue: que se lea la obra ya hecha
	_mesh(_next, holo.commit(false), hm, "Plano")
	# Obra por fases (ARTE.md §10b), una malla hecha una sola vez; el progreso es un umbral:
	#   0-25 % hueco, andamios y grúa · 25-50 % base y suelo · 50-75 % nervios uno a uno ·
	#   75-99 % interior apagado y paneles de cristal uno a uno · 100 % todo puesto, apagado, latiendo.
	var obra := LowPoly.new()
	var obra_glass := LowPoly.new()
	var obra_lights := LowPoly.new()
	var m0 := obra.mark()
	Diorama.plate_floor(obra, c, top)
	Diorama._tag(obra, m0, Diorama.STAGE_BASE)
	Diorama.module(n, c, top, accent, obra, obra_glass, obra_lights, true)
	m0 = obra.mark()
	var l0 := obra_lights.mark()
	var scratch := Node3D.new()  # piezas animadas del interior: aún no
	RoomThemes.build(n, c, top, obra, obra_lights, scratch)
	scratch.free()
	Diorama._tag(obra, m0, Diorama.STAGE_GLASS + 0.01)
	Diorama._tag(obra_lights, l0, Diorama.STAGE_GLASS + 0.01)
	# Luces apagadas: lo que brillará, oscuro y en la misma malla que el metal
	for k in obra_lights._colors.size():
		var col := obra_lights._colors[k]
		var a := col.a
		col = col.darkened(0.65)
		col.a = a
		obra_lights._colors[k] = col
	obra._verts.append_array(obra_lights._verts)
	obra._normals.append_array(obra_lights._normals)
	obra._colors.append_array(obra_lights._colors)
	var bm := ShaderMaterial.new()
	bm.shader = BUILD_SHADER
	_mesh(_next, obra.commit(false), bm, "Obra")
	var gm := ShaderMaterial.new()
	gm.shader = GLASS_SHADER
	gm.set_shader_parameter("tint", RoomThemes.glass_tint(n))
	if RoomThemes.theme(n).has("glass"):
		gm.set_shader_parameter("base_alpha", 0.22)
	_mesh(_next, obra_glass.commit(false), gm, "ObraCristal")
	_build_mats = [hm, bm, gm]
	# Andamios alrededor del hueco (no delante: ahí va la compuerta)
	var sc := LowPoly.new()
	_scaffold(sc)
	var scaffold := _mesh(_next, sc.commit(false), LowPoly.vertex_color_material(0.8), "Andamios")
	scaffold.position = c
	# Grúa pequeña: mástil fijo y pluma que gira despacio
	var crane := LowPoly.new()
	var foot := -Station.U_AXIS * 2.3 - Station.V_AXIS * 1.7
	crane.box(foot + Vector3(0, 0.1, 0), Vector3(0.6, 0.2, 0.6), Palette.METAL.darkened(0.3))
	crane.box(foot + Vector3(0, 2.4, 0), Vector3(0.16, 4.4, 0.16), Palette.BRASS)
	var crane_mi := _mesh(_next, crane.commit(false), LowPoly.vertex_color_material(0.7), "Grua")
	crane_mi.position = c
	var jib := LowPoly.new()
	jib.box(Vector3(1.4, 0, 0), Vector3(3.4, 0.14, 0.14), Palette.BRASS)
	jib.box(Vector3(-0.9, 0, 0), Vector3(1.0, 0.12, 0.12), Palette.BRASS.darkened(0.2))
	jib.box(Vector3(-1.3, -0.15, 0), Vector3(0.35, 0.35, 0.3), Palette.METAL.darkened(0.4))
	jib.cylinder(Vector3(2.6, 0, 0), Vector3(2.6, -2.2, 0), 0.015, 0.015, Color("#2A2F33"), 3)
	jib.box(Vector3(2.6, -2.3, 0), Vector3(0.16, 0.2, 0.16), Palette.LIGHT)
	var jm := ShaderMaterial.new()
	jm.shader = PROP_SHADER
	jm.set_shader_parameter("spin_speed", 0.25)
	var jib_mi := _mesh(_next, jib.commit(false), jm, "Pluma")
	jib_mi.position = c + foot + Vector3(0, 4.6, 0)
	jib_mi.extra_cull_margin = 4.0
	# Barra de progreso sobre el hueco, de cara a la cámara
	var bar := LowPoly.new()
	bar.box(Vector3.ZERO, Vector3(BAR_W + 0.16, 0.3, 0.06), Color("#0B1E2D"), Station.basis())
	var bar_mi := _mesh(_next, bar.commit(false), LowPoly.vertex_color_material(0.9), "Barra")
	bar_mi.position = c + Vector3(0, BAR_Y, 0)
	var fill := LowPoly.new()
	fill.box(Vector3(0.5, 0, 0), Vector3(1.0, 0.18, 0.08), Palette.REST)
	var fm := ShaderMaterial.new()
	fm.shader = PROP_SHADER
	fm.set_shader_parameter("emission", 1.6)
	_bar_fill = _mesh(_next, fill.commit(false), fm, "Progreso")
	_bar_fill.position = c + Vector3(0, BAR_Y, 0) - Station.U_AXIS * (BAR_W / 2.0) + Station.V_AXIS * 0.02
	_update_bar()


func _update_bar() -> void:
	if _bar_fill == null:
		return
	var p := clampf(GameState.next_room_progress() if debug_progress < 0.0 else debug_progress, 0.0, 1.0)
	_bar_fill.basis = Station.basis() * Basis.from_scale(Vector3(maxf(p, 0.01) * BAR_W, 1, 1))
	# Obra por fases: solo cambia el umbral (las mallas no se rehacen)
	# La obra nunca retrocede: guarda el máximo progreso alcanzado aunque baje el dinero (solo
	# bajan las barras). Va con la partida: ver _best_progress.
	var best := p if debug_progress >= 0.0 else _best_progress(p)
	var ready := 1.0 if best >= 1.0 else 0.0
	var built := 1.0 if best >= 1.0 else minf(best, 0.995)
	if _build_mats.size() == 3:
		(_build_mats[0] as ShaderMaterial).set_shader_parameter("build", built)
		(_build_mats[1] as ShaderMaterial).set_shader_parameter("progress", built)
		(_build_mats[1] as ShaderMaterial).set_shader_parameter("ready", ready)
		(_build_mats[2] as ShaderMaterial).set_shader_parameter("build", built)
		(_build_mats[2] as ShaderMaterial).set_shader_parameter("ready", ready)


## Andamio en coordenadas locales: postes, barandillas y tablones en dos alturas.
func _scaffold(lp: LowPoly) -> void:
	var pts: Array[Vector3] = []
	for k in 7:
		var a := deg_to_rad(110.0 + k * 40.0)  # rodea el hueco por detrás y los lados
		pts.append(Station.U_AXIS * cos(a) * 2.9 + Station.V_AXIS * sin(a) * 2.9)
	for p in pts:
		lp.cylinder(p, p + Vector3(0, 2.7, 0), 0.04, 0.04, Palette.METAL, 4)
	for k in pts.size() - 1:
		var a := pts[k]
		var b := pts[k + 1]
		for h in [1.2, 2.4]:
			lp.cylinder(a + Vector3(0, h, 0), b + Vector3(0, h, 0), 0.03, 0.03, Palette.METAL.darkened(0.15), 3)
			var mid := (a + b) / 2.0 + Vector3(0, h - 0.06, 0)
			var dir := (b - a).normalized()
			lp.box(mid, Vector3(0.3, 0.025, (b - a).length() * 0.95), Color("#3B342C"), Basis(dir.cross(Vector3.UP), Vector3.UP, dir).orthonormalized())
		lp.cylinder(a + Vector3(0, 0.1, 0), b + Vector3(0, 1.2, 0), 0.025, 0.025, Palette.METAL.darkened(0.25), 3)


func _ring(lp: LowPoly, c: Vector3, r: float, w: float) -> void:
	var n := 16
	for i in n:
		var a1 := TAU * i / n
		var a2 := TAU * (i + 1) / n
		lp.cylinder(c + Vector3(cos(a1), 0, sin(a1)) * r, c + Vector3(cos(a2), 0, sin(a2)) * r, w, w, Palette.REST, 3)


func _mesh(parent: Node3D, mesh: Mesh, mat: Material, name_: String) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.name = name_
	mi.mesh = mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(mi)
	return mi


# ---------------------------------------------------------------- apertura

func _play_opening(n: int) -> void:
	var c := Station.room_origin(n)
	var tw := create_tween().set_parallel(true)
	# 1) ¡Pum! La obra (ya construida y apagada) deja paso a la sala de verdad, con las luces
	#    encendidas (franja de acento, ojos de buey, foco e interior), y caen los andamios y la grúa
	var pum := 0.12
	if _next != null:
		var old := _next
		_next = null
		_bar_fill = null
		_build_mats = []
		for part: String in ["Andamios", "Grua", "Pluma"]:
			var node := old.get_node_or_null(part) as Node3D
			if node != null:
				tw.tween_property(node, "position:y", node.position.y - 4.5, 0.7).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD).set_delay(pum)
				tw.tween_property(node, "rotation:z", 0.35, 0.7).set_delay(pum)
		for part: String in ["Plano", "Barra", "Progreso", "Obra", "ObraCristal"]:
			var node := old.get_node_or_null(part) as Node3D
			if node != null:
				tw.tween_callback(node.hide).set_delay(pum)
		tw.tween_callback(old.queue_free).set_delay(0.9)
	var holder := reef_view.get_node_or_null("Sala%d" % n) as Node3D
	if holder != null:
		holder.visible = false
		_set_pop(holder, c, 0.94)
		tw.tween_callback(holder.show).set_delay(pum)
		tw.tween_method(func(s: float) -> void: _set_pop(holder, c, s), 0.94, 1.0, 0.5).set_delay(pum).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 2) Burbujas y destello
	tw.tween_callback(_burst.bind(c)).set_delay(pum)
	# 3) Luces en cadena por el pasillo desde la sala anterior, y por las franjas de su terraza
	var ci := Station.corridor_into(n)
	if ci >= 0:
		tw.tween_method(func(v: float) -> void: _set_lit(ci, v), 0.0, 1.1, 1.4).set_delay(0.25)
	var t := Station.terrace_of(n)
	if t >= 0 and _lit[Station.STRIP_GROUP + t] < 1.0:
		tw.tween_method(func(v: float) -> void: _set_lit(Station.STRIP_GROUP + t, v), 0.0, 1.1, 0.9).set_delay(1.4)
	# 4) La cámara se acerca suavemente a la sala
	var from_focus: Vector3 = camera.focus
	var from_size: float = camera.size
	var to_focus := _ground_focus(c + Vector3(0, 0.5, 0))
	var to_size := clampf(minf(from_size, 22.0), camera.zoom_min, camera.zoom_max)
	tw.tween_method(_camera_step.bind(from_focus, to_focus, from_size, to_size), 0.0, 1.0, 1.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	# 5) Al terminar: obras de la sala siguiente, o el final si ya están todas
	tw.tween_callback(_after_opening).set_delay(OPEN_TIME)


func _camera_step(k: float, from_focus: Vector3, to_focus: Vector3, from_size: float, to_size: float) -> void:
	camera.focus = from_focus.lerp(to_focus, k)
	camera.size = lerpf(from_size, to_size, k)
	camera._apply()


func _after_opening() -> void:
	_build_next()
	_build_finale()


func _set_pop(holder: Node3D, c: Vector3, s: float) -> void:
	holder.transform = Transform3D(Basis.from_scale(Vector3(s, s, s)), c - c * s)


func _set_lit(group: int, v: float) -> void:
	_lit[group] = v
	_push_lit()


## Punto del suelo (y = 0) donde la cámara ve el punto dado (el foco de la cámara vive en y = 0).
func _ground_focus(p: Vector3) -> Vector3:
	var back := camera.global_transform.basis.z
	if absf(back.y) > 0.01:
		p -= back * (p.y / back.y)
	return p


func _burst(c: Vector3) -> void:
	var bubbles := CPUParticles3D.new()
	bubbles.one_shot = true
	bubbles.amount = 40
	bubbles.lifetime = 1.6
	bubbles.explosiveness = 0.85
	bubbles.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	bubbles.emission_sphere_radius = 1.8
	bubbles.direction = Vector3.UP
	bubbles.spread = 30.0
	bubbles.initial_velocity_min = 1.5
	bubbles.initial_velocity_max = 3.2
	bubbles.gravity = Vector3(0, 1.2, 0)
	bubbles.scale_amount_min = 0.6
	bubbles.scale_amount_max = 1.5
	var m := SphereMesh.new()
	m.radius = 0.07
	m.height = 0.14
	m.radial_segments = 6
	m.rings = 3
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.albedo_color = Color(0.8, 0.97, 1.0, 0.55)
	m.material = bm
	bubbles.mesh = m
	bubbles.position = c + Vector3(0, 1.0, 0)
	add_child(bubbles)
	bubbles.emitting = true
	# Destello: luz turquesa y una esfera clara que crece y se apaga
	var light := OmniLight3D.new()
	light.light_color = Palette.GLASS_RIM
	light.omni_range = 9.0
	light.light_energy = 0.0
	light.position = c + Vector3(0, 2.0, 0)
	add_child(light)
	var flash := MeshInstance3D.new()
	var fs := SphereMesh.new()
	fs.radial_segments = 12
	fs.rings = 6
	flash.mesh = fs
	var fmat := StandardMaterial3D.new()
	fmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	fmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	fmat.albedo_color = Color(0.75, 1.0, 0.95, 0.7)
	flash.material_override = fmat
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.position = c + Vector3(0, 1.0, 0)
	flash.scale = Vector3.ONE * 0.5
	add_child(flash)
	var tw := create_tween().set_parallel(true)
	tw.tween_property(light, "light_energy", 7.0, 0.15)
	tw.tween_property(light, "light_energy", 0.0, 0.8).set_delay(0.15)
	tw.tween_property(flash, "scale", Vector3.ONE * 5.0, 0.6).set_ease(Tween.EASE_OUT)
	tw.tween_property(fmat, "albedo_color:a", 0.0, 0.6)
	tw.tween_callback(light.queue_free).set_delay(1.0)
	tw.tween_callback(flash.queue_free).set_delay(1.0)
	tw.tween_callback(bubbles.queue_free).set_delay(2.0)


# ---------------------------------------------------------------- todo abierto

func _build_finale() -> void:
	if _finale != null or GameState.rooms_open < GameState.room_count():
		return
	_finale = Node3D.new()
	_finale.name = "Final"
	add_child(_finale)
	var top := Station.tower_base() + Vector3(0, 16.9, 0)
	# Faro: linterna que brilla y un haz que gira
	var lamp := LowPoly.new()
	lamp.sphere(Vector3.ZERO, Vector3.ONE * 0.45, Palette.LIGHT, 8, 4)
	var lm := ShaderMaterial.new()
	lm.shader = PROP_SHADER
	lm.set_shader_parameter("emission", 4.0)
	var lamp_mi := _mesh(_finale, lamp.commit(false), lm, "Faro")
	lamp_mi.position = top
	var beam := LowPoly.new()
	for side in [-1.0, 1.0]:
		var d := Vector3(side, -0.12, 0)
		beam.cylinder(Vector3.ZERO, d * 9.0, 0.15, 1.3, Color(1, 1, 1), 8)
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bm.albedo_color = Color(1.0, 0.85, 0.5, 0.12)
	var beam_mi := _mesh(_finale, beam.commit(false), bm, "Haz")
	beam_mi.position = top
	beam_mi.set_meta("spin", true)
	# Submarinos de ida y vuelta entre el muelle y mar abierto
	for i in 2:
		var sub := _mesh(_finale, _sub_mesh(i), LowPoly.vertex_color_material(0.5), "Submarino%d" % i)
		_subs.append(sub)
	set_process(true)


func _sub_mesh(i: int) -> ArrayMesh:
	var lp := LowPoly.new()
	var hull := Palette.BRASS if i == 0 else Palette.METAL
	lp.sphere(Vector3.ZERO, Vector3(1.1, 0.45, 0.45), hull, 8, 4)
	lp.box(Vector3(0.1, 0.45, 0), Vector3(0.45, 0.3, 0.3), hull.darkened(0.2))
	lp.sphere(Vector3(0.8, 0.05, 0), Vector3(0.22, 0.2, 0.25), Palette.GLASS_RIM, 6, 3)
	lp.box(Vector3(-1.15, 0, 0), Vector3(0.12, 0.5, 0.06), hull.darkened(0.35))
	return lp.commit(false)


func _process(delta: float) -> void:
	if _finale == null:
		set_process(false)
		return
	_time += delta
	var beam := _finale.get_node_or_null("Haz") as Node3D
	if beam != null:
		beam.rotation.y = _time * 0.9
	# Cada submarino: sale del muelle (sala 13 / sala 15), da una vuelta por mar abierto y vuelve
	var docks := [Station.room_origin(13) + Vector3(0, 1.5, 0), Station.room_origin(15) + Vector3(0, 2.0, 0)]
	for i in _subs.size():
		var w := 0.12 + 0.03 * i
		var a := _time * w + i * PI
		var out: Vector3 = -Station.U_AXIS if i == 0 else Station.U_AXIS
		var dock: Vector3 = docks[i]
		var far := dock + out * 16.0 + Station.V_AXIS * 6.0
		var mid := (dock + far) / 2.0
		var r1 := dock.distance_to(far) / 2.0
		var axis := (far - dock).normalized()
		var side := axis.cross(Vector3.UP).normalized()
		var p := mid + axis * cos(a) * r1 + side * sin(a) * 4.0 + Vector3(0, sin(a * 2.0) * 0.6, 0)
		var vel := -axis * sin(a) * r1 + side * cos(a) * 4.0
		_subs[i].position = p
		if vel.length() > 0.01:
			_subs[i].basis = Basis.looking_at(Vector3(vel.x, 0, vel.z).normalized(), Vector3.UP).rotated(Vector3.UP, PI / 2.0)


## Máximo progreso alcanzado por la obra de la sala siguiente (no baja nunca).
## Va con la partida sin tocar el guardado (scripts/core): se escribe en user://obras.cfg solo
## cuando se guarda la partida, junto con su "huella" (sala siguiente y total ganado). Al cargar,
## solo vale si la huella coincide con la partida cargada; con partida nueva o prestigio el total
## ganado vuelve a 0, la huella no coincide y la obra empieza de cero.
func _best_progress(p: float) -> float:
	var n := GameState.next_room()
	if GameState.total_earned < _earned_seen - 0.01:
		_best_room = -1  # el total ganado ha bajado: partida nueva o prestigio
	_earned_seen = GameState.total_earned
	if n != _best_room:
		_best_room = n
		_best = 0.0
		var cfg := ConfigFile.new()
		if SaveSystem.enabled and cfg.load(OBRAS_FILE) == OK and int(cfg.get_value("obra", "sala", -1)) == n 				and absf(float(cfg.get_value("obra", "ganado", -1.0)) - GameState.total_earned) <= 0.01 + GameState.total_earned * 1e-6:
			_best = float(cfg.get_value("obra", "progreso", 0.0))
	_best = maxf(_best, p)
	return _best


## Al guardar la partida, la obra se guarda con su huella (ver _best_progress).
func _save_best() -> void:
	if not SaveSystem.enabled or _best_room != GameState.next_room():
		return
	var cfg := ConfigFile.new()
	cfg.set_value("obra", "sala", _best_room)
	cfg.set_value("obra", "ganado", GameState.total_earned)
	cfg.set_value("obra", "progreso", _best)
	cfg.save(OBRAS_FILE)
