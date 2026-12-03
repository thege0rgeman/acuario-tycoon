extends Node3D
## Peces: cada tier de coral atrae su especie, que nada en bancos alrededor de su arrecife.
## Una MultiMesh por especie y sala (así se descartan las salas fuera de cámara); el nado y la cola
## los anima assets/shaders/fish.gdshader. La cantidad crece con el Atractivo de los corales
## de ese tier en esa sala, con un límite total por rendimiento.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const FISH_SHADER = preload("res://assets/shaders/fish.gdshader")

const MAX_FISH := 240          # límite total (móviles de gama media; con 13 salas, < 200.000 triángulos)
const MAX_PER_GROUP := 18      # por especie y arrecife
const FISH_PER_CORAL := 2.5
const REFRESH_SECONDS := 4.0   # la salud cambia despacio: se recalcula cada pocos segundos
const FISH_SIZE := 1.4         # los peces son protagonistas
const WILD_SCHOOL := 9         # peces de cada banco "salvaje" que nada entre las cúpulas

## Especie por tier: tamaño, colores (cuerpo, franjas, aletas), forma y brillo.
const SPECIES := {
	1: {"name": "payaso", "len": 0.32, "h": 0.16, "w": 0.09, "body": "#ff8a2a", "stripe": "#ffffff", "fin": "#1d1d1d", "stripes": 3, "glow": 0.0},
	2: {"name": "cirujano", "len": 0.4, "h": 0.22, "w": 0.08, "body": "#2f6fe0", "stripe": "#14306e", "fin": "#ffd23f", "stripes": 0, "glow": 0.0},
	3: {"name": "mariposa", "len": 0.34, "h": 0.3, "w": 0.06, "body": "#ffd84a", "stripe": "#2a2a2a", "fin": "#ffffff", "stripes": 1, "glow": 0.0},
	4: {"name": "angel", "len": 0.3, "h": 0.32, "w": 0.06, "body": "#9fb3cc", "stripe": "#2c3446", "fin": "#7f93b0", "stripes": 4, "glow": 0.0, "tall_fins": true},
	5: {"name": "leon", "len": 0.5, "h": 0.24, "w": 0.1, "body": "#c8402e", "stripe": "#fff2e0", "fin": "#ff9c7a", "stripes": 5, "glow": 0.15, "spiky": true},
	6: {"name": "linterna", "len": 0.42, "h": 0.18, "w": 0.09, "body": "#1b3a5a", "stripe": "#5ff4ff", "fin": "#5ff4ff", "stripes": 2, "glow": 1.4},
}

var grid: Node3D
var _multimeshes: Dictionary = {}  # sala*10 + tier -> MultiMeshInstance3D
var _meshes: Dictionary = {}       # tier -> malla del pez
var _materials: Dictionary = {}    # tier -> material
var _timer := 0.0
var _dirty := true


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	for tier: int in SPECIES:
		_meshes[tier] = _fish_mesh(SPECIES[tier])
		var mat := ShaderMaterial.new()
		mat.shader = FISH_SHADER
		mat.set_shader_parameter("glow", SPECIES[tier]["glow"])
		mat.set_shader_parameter("wag_speed", 7.0 + tier * 0.6)
		_materials[tier] = mat
	for sig: Signal in [Events.coral_built, Events.coral_placed]:
		sig.connect(func(_r: int, _s: int) -> void: _dirty = true)
	Events.room_opened.connect(func(_n: int) -> void: _dirty = true)
	Events.reef_changed.connect(func(_r: int) -> void: _dirty = true)
	Events.game_loaded.connect(func() -> void: _dirty = true)
	_rebuild()


func _process(delta: float) -> void:
	_timer += delta
	if _dirty or _timer >= REFRESH_SECONDS:
		_rebuild()


## Cuenta los peces de cada especie en cada arrecife y rellena las MultiMesh.
func _rebuild() -> void:
	_dirty = false
	_timer = 0.0
	var groups: Array = []  # [tier, reef, count, salvaje]
	var total := 0
	var best_tier := 0
	for r in GameState.reefs.size():
		var per_tier := {}
		for slot: Dictionary in GameState.reefs[r]["slots"]:
			if not GameState.is_built(slot):
				continue
			var tier := int(DataLoader.corals()[slot["coral"]]["tier"])
			# Cada estrella (§19) atrae algún pez más: +0,25 "corales" de peces por estrella.
			var weight := 1.0 + 0.25 * GameState.coral_stars(slot)
			per_tier[tier] = float(per_tier.get(tier, 0.0)) + GameState.health_output(float(slot["health"])) * weight
		for tier: int in per_tier:
			var n := mini(MAX_PER_GROUP, int(round(float(per_tier[tier]) * FISH_PER_CORAL)) + 1)
			groups.append([tier, r, n, false])
			total += n
			best_tier = maxi(best_tier, tier)
	# Bancos salvajes fuera de las cúpulas (uno por cada dos salas), de las especies que ya hay
	if best_tier > 0:
		for r in range(0, GameState.reefs.size(), 2):
			var tier := clampi(best_tier - (r / 2) % 3, 1, best_tier)
			groups.append([tier, r, WILD_SCHOOL, true])
			total += WILD_SCHOOL
	var factor := minf(1.0, float(MAX_FISH) / maxf(1.0, total))
	var per_key := {}
	for g: Array in groups:
		g[2] = maxi(1, int(round(g[2] * factor)))
		var key := _key(int(g[1]), int(g[0]))
		per_key[key] = int(per_key.get(key, 0)) + int(g[2])
		_group(key)
	for key: int in _multimeshes:
		var mm: MultiMesh = (_multimeshes[key] as MultiMeshInstance3D).multimesh
		(_multimeshes[key] as MultiMeshInstance3D).custom_aabb = _zone_box(key / 10)
		var count := int(per_key.get(key, 0))
		if mm.instance_count != count:
			mm.instance_count = count
		var i := 0
		for g: Array in groups:
			if _key(int(g[1]), int(g[0])) != key:
				continue
			i = _fill_school(mm, i, int(g[1]), int(g[0]), int(g[2]), bool(g[3]))


## Grupo de una especie: por tramo de 5 salas (pocas llamadas de dibujo con la Estación entera).
static func _key(reef: int, tier: int) -> int:
	return (reef / 5) * 10 + tier


## Caja de un tramo de salas (los peces se mueven en el shader: la caja cubre sus órbitas).
func _zone_box(zone: int) -> AABB:
	var box := AABB()
	for r in range(zone * 5, mini(zone * 5 + 5, GameState.reefs.size())):
		var center: Vector3 = grid.reef_center(GameState.reefs[r]["cell"])
		var b := AABB(center + Vector3(-7, -1, -7), Vector3(14, 7, 14))
		box = b if r == zone * 5 else box.merge(b)
	return box


## MultiMesh de una especie en un tramo de salas. Los peces se mueven en el shader, así que su caja
## (custom_aabb) cubre la sala y los bancos salvajes de alrededor, no todo el mundo.
func _group(key: int) -> void:
	if _multimeshes.has(key):
		return
	var reef := key / 10
	var tier := key % 10
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _meshes[tier]
	mmi.multimesh = mm
	mmi.material_override = _materials[tier]
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = _zone_box(reef)
	add_child(mmi)
	_multimeshes[key] = mmi


## Un banco de peces: comparten órbita y velocidad, con pequeñas diferencias entre ellos.
func _fill_school(mm: MultiMesh, start: int, reef: int, tier: int, count: int, wild: bool = false) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = reef * 100 + tier + (7777 if wild else 0)  # el mismo banco no "salta" al recalcular
	var cell: Vector2i = GameState.reefs[reef]["cell"]
	var center: Vector3 = grid.reef_center(cell)
	var speed := rng.randf_range(0.25, 0.45) * (1.0 if rng.randf() < 0.5 else -1.0) / (1.0 + tier * 0.08)
	var base_phase := rng.randf() * TAU
	var radius := rng.randf_range(1.2, 2.0)
	var height := 0.9 + tier * 0.15 + rng.randf_range(0.0, 0.4)
	if wild:
		# Órbita grande entre las cúpulas, más alta
		radius = rng.randf_range(4.2, 5.6)
		height = rng.randf_range(2.8, 3.6)
		speed *= 0.6
	for k in count:
		var size := rng.randf_range(0.85, 1.15) * FISH_SIZE
		var xf := Transform3D(Basis.from_scale(Vector3.ONE * size), center)
		mm.set_instance_transform(start + k, xf)
		mm.set_instance_custom_data(start + k, Color(base_phase + k * 0.13 + rng.randf_range(-0.05, 0.05),
			speed * rng.randf_range(0.95, 1.05), radius + rng.randf_range(-0.35, 0.35), height + rng.randf_range(-0.3, 0.3)))
		var v := rng.randf_range(0.9, 1.1)
		mm.set_instance_color(start + k, Color(v, v, v))
	return start + count


## Pez low-poly mirando a +X: cuerpo facetado con franjas, cola en V, aleta dorsal y ojos.
static func _fish_mesh(sp: Dictionary) -> ArrayMesh:
	var lp := LowPoly.new()
	var length: float = sp["len"]
	var h: float = sp["h"]
	var w: float = sp["w"]
	var body := Color(sp["body"])
	var stripe := Color(sp["stripe"])
	var fin := Color(sp["fin"])
	var stripes: int = sp["stripes"]
	var glow_a := 1.0 if float(sp["glow"]) > 0.0 else 0.0
	# Cuerpo: anillos a lo largo de X (sección en rombo redondeado)
	var xs := [0.5, 0.32, 0.1, -0.15, -0.38, -0.5]
	var hs := [0.0, 0.75, 1.0, 0.85, 0.45, 0.18]
	var segs := 6
	var rings: Array = []
	for i in xs.size():
		var ring: Array = []
		for j in segs:
			var a := TAU * j / segs
			ring.append(Vector3(xs[i] * length, sin(a) * hs[i] * h * 0.5, cos(a) * hs[i] * w * 0.5))
		rings.append(ring)
	for i in xs.size() - 1:
		var x_mid := (float(xs[i]) + float(xs[i + 1])) * 0.5
		var col := body
		if stripes > 0:
			var band := int(floor((0.5 - x_mid) * (stripes * 2 + 1)))
			if band % 2 == 1:
				col = stripe
		col.a = glow_a if col == stripe else 0.0
		for j in segs:
			var k := (j + 1) % segs
			var shade := 0.92 if j >= segs / 2 else 1.0  # vientre algo más oscuro
			var c2 := Color(col.r * shade, col.g * shade, col.b * shade, col.a)
			var center := Vector3(x_mid * length, 0, 0)
			var a: Vector3 = rings[i][j]
			var b: Vector3 = rings[i][k]
			var c: Vector3 = rings[i + 1][k]
			var d: Vector3 = rings[i + 1][j]
			lp.tri_facing(a, b, c, c2, (a + b + c) / 3.0 - center)
			lp.tri_facing(a, c, d, c2, (a + c + d) / 3.0 - center)
	# Cola en V
	var tail_root := Vector3(-0.5 * length, 0, 0)
	var fin_c := fin
	fin_c.a = glow_a
	lp.tri_double(tail_root, Vector3(-0.78 * length, h * 0.45, 0), Vector3(-0.68 * length, 0, 0), fin_c)
	lp.tri_double(tail_root, Vector3(-0.68 * length, 0, 0), Vector3(-0.78 * length, -h * 0.45, 0), fin_c)
	# Aletas dorsal y ventral
	var tall := 1.6 if sp.get("tall_fins", false) else 0.7
	lp.tri_double(Vector3(0.15 * length, h * 0.45, 0), Vector3(-0.3 * length, h * 0.4 + h * 0.4 * tall, 0), Vector3(-0.35 * length, h * 0.25, 0), fin_c)
	lp.tri_double(Vector3(0.0, -h * 0.4, 0), Vector3(-0.3 * length, -h * 0.35 - h * 0.3 * tall, 0), Vector3(-0.32 * length, -h * 0.2, 0), fin_c)
	if sp.get("spiky", false):
		for i in 5:
			var x := (0.2 - i * 0.12) * length
			lp.tri_double(Vector3(x, h * 0.4, 0), Vector3(x - 0.05 * length, h * 1.3, 0), Vector3(x - 0.08 * length, h * 0.4, 0), fin_c)
	# Ojos: un rombo plano a cada lado (a esta distancia no hace falta una esfera)
	var eye := Color(0.05, 0.05, 0.05, 0.0)
	for side in [-1.0, 1.0]:
		var e := Vector3(0.33 * length, h * 0.12, side * w * 0.37)
		var r := h * 0.1
		var out := Vector3(0, 0, side)
		lp.tri_facing(e + Vector3(r, 0, 0), e + Vector3(0, r, 0), e + Vector3(-r, 0, 0), eye, out)
		lp.tri_facing(e + Vector3(r, 0, 0), e + Vector3(-r, 0, 0), e + Vector3(0, -r, 0), eye, out)
	return lp.commit()
