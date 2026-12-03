extends Node3D
## Vida alrededor de la Estación Abisal (ARTE.md §6, bloque V3). Solo lee GameState; pocos nodos y
## casi todo animado en la GPU:
##   - visitantes: personitas por las salas abiertas y por los pasillos, con el color de su grupo
##     (una MultiMesh; el script solo mueve sus posiciones);
##   - submarino de suministros que llega cada cierto tiempo al muelle del Centro de buceo (o a la
##     torre si aún no está abierto), descarga una caja y se va;
##   - fauna por fuera: tortugas y mantas que cruzan despacio (shader drift) y bancos salvajes que
##     rodean el macizo (shader de los peces);
##   - un pecio al pie del macizo, con algas que se mecen y un banco de peces;
##   - partículas: nieve marina que cae y burbujas que suben de las grietas.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Palette = preload("res://scripts/world/palette.gd")
const Station = preload("res://scripts/world/station.gd")
const Diorama = preload("res://scripts/world/diorama.gd")
const FishView = preload("res://scripts/world/fish_view.gd")
const VISITOR_SHADER = preload("res://assets/shaders/visitor.gdshader")
const DRIFT_SHADER = preload("res://assets/shaders/drift.gdshader")
const FISH_SHADER = preload("res://assets/shaders/fish.gdshader")
const PROP_SHADER = preload("res://assets/shaders/prop_anim.gdshader")

const PER_GROUP := 8          # personitas por grupo activo
const MAX_VISITORS := 70
const VISITOR_SIZE := 3.75    # chibi: cabeza grande; se distinguen en la vista intermedia
const SUB_CYCLE := 48.0       # s entre llegadas del submarino de suministros
const WRECK := Vector3(9.5, 54.0, 0.0)  # pecio: (u, v, altura) al pie del macizo, junto a la fosa
const BIG_BOX := AABB(Vector3(-90, -5, -90), Vector3(180, 50, 180))

var grid: Node3D
var _visitors: MultiMeshInstance3D
var _walkers: Array = []      # {ring: bool, c/a/b, r, w, a0 / len, v, t0}
var _group_count := -1
var _rooms_open := -1
var _sub: Node3D
var _crate: Node3D
var _time := 0.0
var _check := 0.0


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	_build_visitors()
	_build_sub()
	_build_drifters()
	_build_wild_fish()
	_build_wreck()
	add_child(_snow())
	add_child(_crack_bubbles())
	Events.group_started.connect(func(_id: String) -> void: _refresh_visitors())
	Events.group_finished.connect(func(_id: String, _p: float) -> void: _refresh_visitors())
	Events.room_opened.connect(func(_n: int) -> void: _refresh_visitors())
	Events.game_loaded.connect(_refresh_visitors)
	_refresh_visitors()


func _process(delta: float) -> void:
	_time += delta
	_check += delta
	if _check > 3.0:
		_check = 0.0
		if GameState.active_groups.size() != _group_count or GameState.rooms_open != _rooms_open:
			_refresh_visitors()
	_move_visitors()
	_move_sub()


# ------------------------------------------------------------------ visitantes

func _build_visitors() -> void:
	var lp := LowPoly.new()
	var skin := Color("#F2C7A0")
	skin.a = 0.0
	var dark := Color("#2A2F3A")
	dark.a = 0.0
	var mark := Color(1, 1, 1, 1)  # camiseta y gorra: color del grupo
	# Sombra de contacto: disco oscuro pegado al suelo (COLOR.a = 0,5: el shader no la mueve)
	var shade := Color(0.02, 0.05, 0.08, 0.5)
	for k in 8:
		var a1 := TAU * k / 8.0
		var a2 := TAU * (k + 1) / 8.0
		lp.tri_facing(Vector3(0, 0.004, 0), Vector3(cos(a1) * 0.085, 0.004, sin(a1) * 0.085), Vector3(cos(a2) * 0.085, 0.004, sin(a2) * 0.085), shade, Vector3.UP)
	for side in [-1.0, 1.0]:
		lp.box(Vector3(side * 0.024, 0.035, 0), Vector3(0.032, 0.07, 0.036), dark)
	lp.cylinder(Vector3(0, 0.065, 0), Vector3(0, 0.16, 0), 0.05, 0.04, mark, 5)
	lp.sphere(Vector3(0, 0.235, 0), Vector3.ONE * 0.092, skin, 6, 3)  # cabeza grande (chibi)
	lp.cylinder(Vector3(0, 0.29, 0), Vector3(0, 0.33, 0), 0.094, 0.07, mark, 6)
	lp.box(Vector3(0, 0.292, 0.08), Vector3(0.12, 0.014, 0.07), mark)  # visera
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = lp.commit(false)
	_visitors = MultiMeshInstance3D.new()
	_visitors.name = "Visitantes"
	_visitors.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = VISITOR_SHADER
	_visitors.material_override = mat
	_visitors.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_visitors.custom_aabb = BIG_BOX
	add_child(_visitors)


## Reparte las personitas: unas dando vueltas por dentro de las salas abiertas y otras yendo y
## viniendo por los pasillos entre salas abiertas. Su número sigue a los grupos activos.
func _refresh_visitors() -> void:
	_group_count = GameState.active_groups.size()
	_rooms_open = GameState.rooms_open
	_walkers.clear()
	var rooms: Array[int] = []
	for r in mini(GameState.rooms_open, GameState.reefs.size()):
		rooms.append(r)
	var paths: Array = []
	for ci in Station.CORRIDORS.size():
		var m := int(Station.CORRIDORS[ci][0])
		var n := int(Station.CORRIDORS[ci][1])
		if n > GameState.rooms_open or Station.terrace_of(n) != Station.terrace_of(m):
			continue  # cerrado, o baja por el acantilado (dentro de la roca)
		var a := Station.room_origin(m)
		var b := Station.room_origin(n)
		var d := Vector3(b.x - a.x, 0, b.z - a.z).normalized()
		var side := d.cross(Vector3.UP) * 0.85
		paths.append([a + d * 2.9 + side + Vector3(0, 0.05, 0), b - d * 2.9 + side + Vector3(0, 0.05, 0)])
	# Bahías y pasillo delante de cada sala abierta: paseo delante del cristal, dos pasillos entre las
	# columnas de bahías y el borde de delante (coordenadas locales u, v de la sala)
	var walks: Array = []
	var off0: Array = DataLoader.annex_offsets()[0]
	for r: int in rooms:
		var cell: Vector2i = GameState.reefs[r]["cell"]
		var c: Vector3 = grid.reef_center(cell)
		var by: float = grid.cell_to_world(cell + Vector2i(int(off0[0]), int(off0[1]))).y + 0.03
		var lb := Station.basis()
		var at := func(u: float, v: float) -> Vector3: return Vector3(c.x, by, c.z) + lb * Vector3(u, 0, v)
		var front := 2.85 * Diorama.module_scale(r + 1)
		walks.append([at.call(-2.6, front), at.call(2.6, front)])
		walks.append([at.call(-1.3, front), at.call(-1.3, 6.4)])
		walks.append([at.call(1.3, front), at.call(1.3, 6.4)])
		walks.append([at.call(-2.6, 6.55), at.call(2.6, 6.55)])
	var groups: Dictionary = DataLoader.visitor_groups()
	var mm := _visitors.multimesh
	var total := mini(MAX_VISITORS, _group_count * PER_GROUP)
	mm.instance_count = total if not rooms.is_empty() else 0
	if rooms.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	for k in mm.instance_count:
		var gi := k / PER_GROUP
		var g: Dictionary = GameState.active_groups[gi]
		# Cada grupo va junto por 3 salas (el primero, desde la Cúpula de entrada)
		var home: int = rooms[(gi * 5 + rng.randi() % 3 * 2) % rooms.size()]
		var col := Color(str((groups.get(str(g.get("type", "")), {}) as Dictionary).get("color", "#FFC857")))
		col = Color.from_hsv(col.h, clampf(col.s * 1.35 + 0.1, 0.0, 1.0), clampf(col.v * 1.1 + 0.1, 0.0, 1.0))  # colores vivos
		var wk := {}
		var kind := k % 5  # 0, 1: dentro de la sala · 2, 3: bahías y paseo delantero · 4: pasillos
		if kind >= 2 and (kind < 4 or not paths.is_empty()):
			var p: Array = walks[rooms.find(home) * 4 + rng.randi() % 4] if kind < 4 else paths[rng.randi() % paths.size()]
			var a: Vector3 = p[0]
			var b: Vector3 = p[1]
			wk = {"ring": false, "a": a, "b": b, "len": a.distance_to(b), "v": rng.randf_range(0.35, 0.55), "t0": rng.randf() * 100.0}
		else:
			var r: int = home
			var cell: Vector2i = GameState.reefs[r]["cell"]
			var c: Vector3 = grid.reef_center(cell)
			var rt: Dictionary = DataLoader.reef_types().get(str(GameState.reefs[r]["type"]), {})
			c.y += float(rt.get("height", 0.4))
			var rad := 1.95 * Diorama.module_scale(r + 1) + rng.randf_range(-0.1, 0.1)
			wk = {"ring": true, "c": c, "r": rad, "w": rng.randf_range(0.25, 0.4) / rad * (1.0 if rng.randf() < 0.5 else -1.0), "a0": rng.randf() * TAU}
		_walkers.append(wk)
		mm.set_instance_custom_data(k, Color(col.r, col.g, col.b, rng.randf()))
	_move_visitors()


func _move_visitors() -> void:
	var mm := _visitors.multimesh
	for k in mini(_walkers.size(), mm.instance_count):
		var wk: Dictionary = _walkers[k]
		var pos: Vector3
		var dir: Vector3
		if wk["ring"]:
			var ang: float = wk["a0"] + _time * float(wk["w"])
			pos = (wk["c"] as Vector3) + Vector3(cos(ang), 0, sin(ang)) * float(wk["r"])
			dir = Vector3(-sin(ang), 0, cos(ang)) * signf(wk["w"])
		else:
			var L: float = wk["len"]
			var d := fposmod(float(wk["t0"]) + _time * float(wk["v"]), 2.0 * L)
			var a: Vector3 = wk["a"]
			var b: Vector3 = wk["b"]
			pos = a.lerp(b, (d if d < L else 2.0 * L - d) / L)
			dir = (b - a).normalized() * (1.0 if d < L else -1.0)
		var bz := Basis.looking_at(-dir, Vector3.UP)  # el modelo mira a +Z
		mm.set_instance_transform(k, Transform3D(bz.scaled(Vector3.ONE * VISITOR_SIZE), pos))


# ------------------------------------------------------------------ submarino de suministros

func _build_sub() -> void:
	var lp := LowPoly.new()
	var hull := Color("#E8743B")
	lp.sphere(Vector3.ZERO, Vector3(1.0, 0.42, 0.42), hull, 8, 4)
	lp.box(Vector3(0.05, 0.42, 0), Vector3(0.4, 0.28, 0.28), hull.darkened(0.25))
	lp.sphere(Vector3(0.75, 0.05, 0), Vector3(0.2, 0.18, 0.24), Palette.GLASS_RIM, 6, 3)
	lp.box(Vector3(-1.05, 0, 0), Vector3(0.12, 0.5, 0.06), hull.darkened(0.4))
	lp.box(Vector3(-0.3, -0.42, 0), Vector3(0.7, 0.08, 0.5), Palette.METAL)  # pinzas de carga
	_sub = MeshInstance3D.new()
	(_sub as MeshInstance3D).mesh = lp.commit(false)
	(_sub as MeshInstance3D).material_override = LowPoly.vertex_color_material(0.5)
	_sub.name = "SubmarinoSuministros"
	(_sub as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_sub)
	var crate := LowPoly.new()
	crate.box(Vector3.ZERO, Vector3(0.45, 0.35, 0.45), Color("#C79A5B"))
	crate.box(Vector3(0, 0.18, 0), Vector3(0.47, 0.04, 0.12), Palette.METAL)
	_crate = MeshInstance3D.new()
	(_crate as MeshInstance3D).mesh = crate.commit(false)
	(_crate as MeshInstance3D).material_override = LowPoly.vertex_color_material(0.8)
	_crate.name = "Caja"
	(_crate as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_crate)


## Llega (0-10 s), atraca y descarga (10-20 s), se va (20-30 s) y no está el resto del ciclo.
func _move_sub() -> void:
	var dock: Vector3
	var out: Vector3
	if GameState.rooms_open >= 13:
		dock = Station.room_origin(13) + Station.basis() * Vector3(-3.2, 1.6, -2.6)
		out = -Station.U_AXIS
	else:
		dock = Station.tower_base() + Vector3(0, 1.8, 0) - Station.V_AXIS * 3.2
		out = -Station.V_AXIS
	var far := dock + out * 32.0 + Vector3(0, 6.0, 0)
	var t := fposmod(_time + 6.0, SUB_CYCLE)
	_sub.visible = t < 30.0
	_crate.visible = t > 13.0 and t < SUB_CYCLE - 4.0
	if t < 10.0:
		var k := smoothstep(0.0, 1.0, t / 10.0)
		_sub.position = far.lerp(dock, k)
		_face(-out)
	elif t < 20.0:
		_sub.position = dock + Vector3(0, sin(_time * 1.4) * 0.06, 0)
	elif t < 30.0:
		var k := smoothstep(0.0, 1.0, (t - 20.0) / 10.0)
		_sub.position = dock.lerp(far + Vector3(0, 3, 0), k)
		_face(out)
	# Caja: baja de las pinzas al muelle y se queda un rato
	var ground := dock - Vector3(0, 1.0, 0)
	_crate.position = (dock - Vector3(0, 0.5, 0)).lerp(ground, clampf((t - 13.0) / 4.0, 0.0, 1.0))


func _face(dir: Vector3) -> void:
	_sub.basis = Basis.looking_at(Vector3(dir.x, 0, dir.z).normalized(), Vector3.UP).rotated(Vector3.UP, PI / 2.0)


# ------------------------------------------------------------------ fauna por fuera

## Tortugas y mantas: muchos recorridos repartidos por todo el macizo (también por delante de las
## terrazas, a poca altura sobre ellas) y en varias direcciones, con las fases escalonadas: casi
## siempre hay alguna cruzando (en cada zona pasa una cada 20-30 s).
func _build_drifters() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2024
	var turtles: Array = []
	var mantas: Array = []
	var n := 18
	for i in n:
		var v := lerpf(2.0, 54.0, (i + rng.randf_range(0.0, 0.8)) / n)
		var u := rng.randf_range(-10.0, 10.0)
		var ground := _terrace_height(v)
		var dir := Station.U_AXIS * (1.0 if i % 2 == 0 else -1.0)
		var y := ground + rng.randf_range(7.0, 8.5)  # por encima de las cúpulas (no tapan las bahías)
		if i % 3 == 2:
			# En diagonal o cuesta abajo: más alto, por encima de todo
			dir = ((Station.V_AXIS if i % 6 == 2 else -Station.V_AXIS) + Station.U_AXIS * rng.randf_range(-0.6, 0.6)).normalized()
			y = 17.0 + rng.randf_range(0.0, 3.0)
		var speed := rng.randf_range(1.0, 1.4)  # m/s: despacio
		var path := [u, v, y, dir, speed / 140.0, float(i) / n + rng.randf_range(0.0, 0.03)]
		if i % 3 == 1:
			path.append(rng.randf_range(1.8, 2.3) * 0.75)
			mantas.append(path)
		else:
			path.append(rng.randf_range(1.4, 1.7) * 0.75)
			turtles.append(path)
	_drift_group("Tortugas", _turtle_mesh(), turtles, {"flap_amount": 0.55, "flap_speed": 1.2, "wing_from": 0.22})
	_drift_group("Mantas", _manta_mesh(), mantas, {"flap_amount": 0.32, "flap_speed": 1.0, "wing_from": 0.18})


## Altura aproximada de la roca a una distancia v (terraza en la que cae).
static func _terrace_height(v: float) -> float:
	for t: Array in Station.TERRACES:
		if v < float(t[1]):
			return float(t[0])
	return 0.3


## [u, v, altura, dirección, vueltas/s, fase, tamaño]: el recorrido (140 m) pasa por (u, v, altura).
func _drift_group(n: String, mesh: ArrayMesh, paths: Array, params: Dictionary) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	mm.mesh = mesh
	mm.instance_count = paths.size()
	for i in paths.size():
		var p: Array = paths[i]
		var dir: Vector3 = p[3]
		var b := Basis(dir, Vector3.UP, dir.cross(Vector3.UP)).scaled(Vector3.ONE * float(p[6]))
		mm.set_instance_transform(i, Transform3D(b, Station.uvy(float(p[0]), float(p[1]), float(p[2]))))
		mm.set_instance_custom_data(i, Color(float(p[5]), float(p[4]), 140.0, 0.0))
	var mi := MultiMeshInstance3D.new()
	mi.name = n
	mi.multimesh = mm
	var mat := ShaderMaterial.new()
	mat.shader = DRIFT_SHADER
	for k: String in params:
		mat.set_shader_parameter(k, params[k])
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = BIG_BOX
	add_child(mi)


## Tortuga marina mirando a +X: caparazón con placas, cabeza y cuatro aletas.
static func _turtle_mesh() -> ArrayMesh:
	var lp := LowPoly.new()
	var shell := Color("#5E7A3C")
	lp.sphere(Vector3.ZERO, Vector3(0.5, 0.17, 0.38), shell, 8, 3)
	lp.sphere(Vector3(0, 0.06, 0), Vector3(0.36, 0.14, 0.26), Color("#8A9A4A"), 6, 2)
	lp.sphere(Vector3(0, -0.06, 0), Vector3(0.44, 0.08, 0.32), Color("#D9C99A"), 6, 2)
	lp.sphere(Vector3(0.58, 0.02, 0), Vector3(0.14, 0.1, 0.1), Color("#7C8F5A"), 6, 3)
	var fl := Color("#6F8550")
	for side in [-1.0, 1.0]:
		lp.tri_double(Vector3(0.25, 0, side * 0.3), Vector3(0.05, 0, side * 0.82), Vector3(0.1, 0, side * 0.3), fl)
		lp.tri_double(Vector3(0.3, 0, side * 0.3), Vector3(0.05, 0, side * 0.82), Vector3(0.25, 0, side * 0.3), fl.darkened(0.1))
		lp.tri_double(Vector3(-0.3, 0, side * 0.25), Vector3(-0.5, 0, side * 0.45), Vector3(-0.4, 0, side * 0.2), fl)
	return lp.commit(false)


## Manta raya mirando a +X: rombo plano con alas, lomo oscuro, vientre claro y cola.
static func _manta_mesh() -> ArrayMesh:
	var lp := LowPoly.new()
	var back := Color("#2E3E52")
	var belly := Color("#D8E2EA")
	var nose := Vector3(0.55, 0.05, 0)
	var tail := Vector3(-0.5, 0.0, 0)
	for side in [-1.0, 1.0]:
		var tip := Vector3(-0.1, 0.0, side * 1.2)
		var mid := Vector3(0.05, 0.12, side * 0.3)
		lp.tri_facing(nose, mid, Vector3(0, 0.12, 0), back, Vector3.UP)
		lp.tri_facing(nose, tip, mid, back, Vector3.UP)
		lp.tri_facing(mid, tip, tail, back, Vector3.UP)
		lp.tri_facing(Vector3(0, 0.12, 0), mid, tail, back, Vector3.UP)
		lp.tri_facing(nose, tip, tail, belly, Vector3.DOWN)
		lp.tri_double(nose + Vector3(0, 0, side * 0.12), nose + Vector3(0.22, -0.02, side * 0.18), nose + Vector3(0.02, -0.02, side * 0.22), back)
	lp.cylinder(tail, tail + Vector3(-1.1, 0, 0), 0.03, 0.005, back, 3)
	return lp.commit(false)


## Bancos salvajes que rodean el macizo y uno pequeño en el pecio (shader de los peces: órbitas).
func _build_wild_fish() -> void:
	var wreck := Station.uvy(WRECK.x, WRECK.y, WRECK.z)
	# [tier, centro, n, radio, altura, velocidad (rad/s), tamaño]
	var schools := [
		[2, Vector3.ZERO, 16, 33.0, 16.0, 0.05, 2.2],
		[1, Vector3.ZERO, 14, 27.0, 9.0, -0.06, 2.0],
		[1, Station.uvy(-2.0, 16.0, 0.0), 12, 13.0, 13.5, 0.09, 1.8],
		[6, wreck, 12, 3.0, 1.6, 0.35, 1.5],
	]
	for tier in [1, 2, 6]:
		var list: Array = schools.filter(func(s: Array) -> bool: return int(s[0]) == tier)
		var n := 0
		for s: Array in list:
			n += int(s[2])
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = FishView.fish_mesh(tier, false)
		mm.instance_count = n
		var rng := RandomNumberGenerator.new()
		rng.seed = 900 + tier
		var i := 0
		for s: Array in list:
			var ph := rng.randf() * TAU
			for k in int(s[2]):
				var size := float(s[6]) * rng.randf_range(0.85, 1.15)
				mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * size), s[1]))
				mm.set_instance_custom_data(i, Color(ph + k * 0.035 + rng.randf_range(-0.01, 0.01), float(s[5]) * rng.randf_range(0.97, 1.03),
					float(s[3]) + rng.randf_range(-1.2, 1.2) * minf(1.0, float(s[3]) / 10.0), float(s[4]) + rng.randf_range(-0.8, 0.8) * minf(1.0, float(s[3]) / 6.0)))
				mm.set_instance_color(i, Color(1, 1, 1))
				i += 1
		var mi := MultiMeshInstance3D.new()
		mi.name = "BancoSalvaje%d" % tier
		mi.multimesh = mm
		var mat := ShaderMaterial.new()
		mat.shader = FISH_SHADER
		mat.set_shader_parameter("wag_speed", 8.0)
		mat.set_shader_parameter("glow", float(FishView.SPECIES[tier]["glow"]) * 1.5)  # los del pecio brillan
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.custom_aabb = BIG_BOX
		add_child(mi)


# ------------------------------------------------------------------ pecio

## Barco hundido escorado y medio enterrado, con un mástil roto, algas y un banco de peces.
func _build_wreck() -> void:
	var lp := LowPoly.new()
	var hull := Color("#5A4636")
	var moss := Color("#4E6B3E")
	var rng := RandomNumberGenerator.new()
	rng.seed = 5150
	var xs := [-3.0, -1.5, 0.0, 1.5, 3.2]
	var ws := [0.9, 1.1, 1.1, 0.85, 0.05]
	var secs: Array = []
	for i in xs.size():
		var x: float = xs[i]
		var w: float = ws[i]
		secs.append([Vector3(x, 1.0, -w), Vector3(x, 0.3, -w * 0.85), Vector3(x, 0.0, 0), Vector3(x, 0.3, w * 0.85), Vector3(x, 1.0, w)])
	for i in xs.size() - 1:
		for j in 4:
			var a: Vector3 = secs[i][j]
			var b: Vector3 = secs[i][j + 1]
			var c: Vector3 = secs[i + 1][j + 1]
			var d: Vector3 = secs[i + 1][j]
			var col := hull.darkened(rng.randf_range(0.0, 0.2))
			if rng.randf() < 0.3:
				col = col.lerp(moss, 0.6)
			if i == 1 and j == 3:
				col = Color("#151A1E")  # boquete en el costado
			var out := (a + c) / 2.0 - Vector3((a.x + c.x) / 2.0, 0.6, 0)
			lp.tri_facing(a, b, c, col, out)
			lp.tri_facing(a, c, d, col, out)
	# Popa cerrada y cubierta de tablones (con un hueco)
	var st: Array = secs[0]
	for j in 3:
		lp.tri_facing(st[0], st[j + 1], st[j + 2], hull.darkened(0.15), Vector3(-1, 0, 0))
	for i in xs.size() - 2:
		if i == 2:
			continue
		var x0: float = xs[i]
		var x1: float = xs[i + 1]
		lp.box(Vector3((x0 + x1) / 2.0, 0.93, 0), Vector3(x1 - x0, 0.06, float(ws[i]) * 1.7), Color("#6B5644").darkened(0.1 * (i % 2)))
	lp.box(Vector3(-2.0, 1.35, 0), Vector3(1.1, 0.75, 1.1), Color("#6B5644"))
	lp.box(Vector3(-2.0, 1.4, 0.56), Vector3(0.7, 0.25, 0.02), Color("#151A1E"))
	lp.cylinder(Vector3(0.4, 0.95, 0), Vector3(0.75, 3.0, 0.35), 0.1, 0.07, Color("#4A3A2C"), 5)
	lp.cylinder(Vector3(1.8, -0.1, 1.4), Vector3(4.6, 0.1, 2.2), 0.08, 0.06, Color("#4A3A2C"), 5)  # mástil caído
	for k in 7:
		lp.sphere(Vector3(rng.randf_range(-2.5, 2.5), rng.randf_range(0.3, 0.9), 1.0 * (1.0 if k % 2 == 0 else -1.0)),
			Vector3.ONE * rng.randf_range(0.08, 0.15), [Color("#FF6FA8"), Color("#B07CFF"), Color("#FF9A3C")][k % 3], 5, 2)
	var pos := Station.uvy(WRECK.x, WRECK.y, WRECK.z)
	# Farol tenue colgado del mástil y ojos de buey encendidos: llaman la atención desde lejos
	var glow := LowPoly.new()
	glow.sphere(Vector3(0.72, 2.75, 0.33), Vector3.ONE * 0.16, Color("#FFC46B"), 6, 3)
	for k in 3:
		glow.sphere(Vector3(-1.4 + k * 0.9, 0.62, 0.98), Vector3(0.09, 0.09, 0.03), Color("#7FF6FF"), 5, 2)
	var gm := MeshInstance3D.new()
	gm.name = "LucesPecio"
	gm.mesh = glow.commit(false)
	var gmat := ShaderMaterial.new()
	gmat.shader = PROP_SHADER
	gmat.set_shader_parameter("emission", 3.0)
	gm.material_override = gmat
	gm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(gm)
	var mi := MeshInstance3D.new()
	mi.name = "Pecio"
	mi.mesh = lp.commit()
	mi.material_override = LowPoly.vertex_color_material(0.9)
	mi.position = pos - Vector3(0, 0.35, 0)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.basis = Basis(Vector3.UP, deg_to_rad(25.0)) * Basis(Vector3.RIGHT, deg_to_rad(-16.0))
	add_child(mi)
	gm.transform = mi.transform
	# Halo: luz tenue en la arena alrededor del pecio
	var halo := MeshInstance3D.new()
	halo.name = "HaloPecio"
	var hq := QuadMesh.new()
	hq.size = Vector2(9, 9)
	hq.orientation = PlaneMesh.FACE_Y
	halo.mesh = hq
	var hmat := StandardMaterial3D.new()
	hmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	hmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	hmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var grad := Gradient.new()
	grad.set_color(0, Color(0.55, 0.95, 1.0, 0.35))
	grad.set_color(1, Color(0.55, 0.95, 1.0, 0.0))
	var gt := GradientTexture2D.new()
	gt.gradient = grad
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5)
	gt.fill_to = Vector2(1.0, 0.5)
	hmat.albedo_texture = gt
	halo.material_override = hmat
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.position = pos + Vector3(0, 0.12, 0)
	add_child(halo)
	# Algas (kelp) alrededor, que se mecen
	var kelp := LowPoly.new()
	for k in 9:
		var a := rng.randf() * TAU
		var r := rng.randf_range(2.2, 4.2)
		var base := Vector3(cos(a) * r, -0.1, sin(a) * r)
		var h := rng.randf_range(1.8, 3.8)
		var prev := base
		for s in 4:
			var p := base + Vector3(sin(s * 1.3 + k) * 0.15, h * (s + 1) / 4.0, 0)
			kelp.cylinder(prev, p, 0.07 * (1.0 - s * 0.2), 0.06 * (1.0 - s * 0.2), Station.KELP.lightened(0.05 * s), 4)
			prev = p
	var km := MeshInstance3D.new()
	km.name = "AlgasPecio"
	km.mesh = kelp.commit()
	var kmat := ShaderMaterial.new()
	kmat.shader = PROP_SHADER
	kmat.set_shader_parameter("sway", 0.08)
	km.material_override = kmat
	km.position = pos
	km.extra_cull_margin = 1.0
	km.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(km)


# ------------------------------------------------------------------ partículas

## Nieve marina: motas blancas que caen despacio sobre todo el macizo.
func _snow() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "NieveMarina"
	p.amount = 300
	p.lifetime = 40.0
	p.preprocess = 40.0
	p.position = Vector3(0, 30, 0)
	p.visibility_aabb = AABB(Vector3(-50, -35, -50), Vector3(100, 40, 100))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(44, 1, 44)
	pm.direction = Vector3(0.15, -1, 0.05)
	pm.spread = 12.0
	pm.initial_velocity_min = 0.5
	pm.initial_velocity_max = 0.9
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.4
	pm.turbulence_noise_scale = 6.0
	pm.scale_min = 0.6
	pm.scale_max = 1.3
	pm.color_ramp = _fade_ramp()
	p.process_material = pm
	p.draw_pass_1 = _dot(0.13, Color(0.92, 0.97, 1.0, 0.6))
	return p


## Burbujas que suben de las grietas del acantilado (bajo el borde de cada terraza).
func _crack_bubbles() -> GPUParticles3D:
	var pts := PackedVector3Array()
	var rng := RandomNumberGenerator.new()
	rng.seed = 333
	for t: Array in Station.TERRACES:
		for k in 5:
			var u := rng.randf_range(float(t[2]) + 2.0, float(t[3]) - 2.0)
			pts.append(Station.uvy(u, float(t[1]) - 0.4, float(t[0]) - rng.randf_range(1.0, 2.2)))
	var img := Image.create(pts.size(), 1, false, Image.FORMAT_RGBF)
	for i in pts.size():
		img.set_pixel(i, 0, Color(pts[i].x, pts[i].y, pts[i].z))
	var p := GPUParticles3D.new()
	p.name = "BurbujasGrietas"
	p.amount = 110
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.visibility_aabb = BIG_BOX
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_POINTS
	pm.emission_point_texture = ImageTexture.create_from_image(img)
	pm.emission_point_count = pts.size()
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 8.0
	pm.initial_velocity_min = 0.9
	pm.initial_velocity_max = 1.5
	pm.gravity = Vector3(0, 0.15, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	pm.color_ramp = _fade_ramp()
	p.process_material = pm
	p.draw_pass_1 = _dot(0.16, Color(0.75, 0.95, 1.0, 0.7))
	return p


static func _fade_ramp() -> GradientTexture1D:
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.1, Color(1, 1, 1, 1))
	fade.add_point(0.85, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	return ramp


static func _dot(size: float, col: Color) -> QuadMesh:
	var quad := QuadMesh.new()
	quad.size = Vector2(size, size)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = col
	quad.material = mat
	return quad
