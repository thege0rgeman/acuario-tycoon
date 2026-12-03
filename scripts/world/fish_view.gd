extends Node3D
## Peces: cada tier de coral atrae su especie, que nada en bancos entre los corales de su sala.
## Una MultiMesh por especie y tramo de 5 salas (pocas llamadas de dibujo); el nado y la cola los
## anima assets/shaders/fish.gdshader. La cantidad crece con el Atractivo de los corales de ese
## tier en esa sala, con un límite total por rendimiento.
## Nivel de detalle (como los corales, ARTE.md §5d): de cerca, los peces de las salas próximas al
## centro de la cámara van en MultiMesh propias con la malla detallada; el resto, con la simple.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const LowPoly = preload("res://scripts/world/lowpoly.gd")
const FISH_SHADER = preload("res://assets/shaders/fish.gdshader")

const MAX_FISH := 250          # límite total (móviles de gama media)
const MAX_PER_GROUP := 22      # por especie y arrecife
const FISH_PER_CORAL := 2.8
const REFRESH_SECONDS := 4.0   # la salud cambia despacio: se recalcula cada pocos segundos
const FISH_SIZE := 1.04        # pequeños: nadan entre los corales sin taparlos
const WILD_SCHOOL := 9         # peces de cada banco "salvaje" que nada entre las cúpulas
const Graphics = preload("res://scripts/world/graphics.gd")  # umbral del LOD según la calidad
const NEAR_KEY := 1000         # claves de las MultiMesh detalladas: 1000 + sala*10 + tier

## Especie por tier (ARTE.md §5d): tamaño, forma del cuerpo, colores y dibujo propios.
##   shape: perfil del cuerpo y forma de la cola (PROFILES, TAILS)
##   pattern: dibujo del cuerpo (_body_color)
##   dorsal / anal: [x delante, x detrás (en largos), altura (en alturas del cuerpo)]
const SPECIES := {
	1: {"name": "payaso", "len": 0.3, "h": 0.16, "w": 0.1, "body": "#FF7A1F", "mark": "#FFFFFF", "edge": "#161616", "fin": "#FF8F33",
		"shape": "round", "pattern": "bands3", "dorsal": [0.15, -0.36, 0.38], "anal": [-0.08, -0.36, 0.3], "glow": 0.0},
	2: {"name": "cirujano", "len": 0.36, "h": 0.21, "w": 0.07, "body": "#2D63E0", "mark": "#0C1730", "edge": "#0C1730", "fin": "#FFD23F",
		"shape": "oval", "pattern": "palette", "dorsal": [0.26, -0.44, 0.24], "anal": [0.05, -0.44, 0.22], "glow": 0.0},
	3: {"name": "angel", "len": 0.28, "h": 0.3, "w": 0.06, "body": "#FFC83A", "mark": "#2C5FD0", "edge": "#1B2E66", "fin": "#3A74E8",
		"shape": "disc", "pattern": "hstripes", "dorsal": [0.12, -0.62, 1.0], "anal": [0.02, -0.62, 0.9], "glow": 0.0},
	4: {"name": "globo", "len": 0.28, "h": 0.24, "w": 0.24, "body": "#D9BE6A", "mark": "#3B3222", "edge": "#F4EEDC", "fin": "#EBDDA6",
		"shape": "ball", "pattern": "spots", "dorsal": [-0.22, -0.4, 0.3], "anal": [-0.22, -0.4, 0.25], "glow": 0.0},
	5: {"name": "leon", "len": 0.4, "h": 0.2, "w": 0.09, "body": "#C8402E", "mark": "#FFF2E0", "edge": "#5A1A12", "fin": "#E86A4E",
		"shape": "lion", "pattern": "bands", "dorsal": [0.25, -0.4, 1.1], "anal": [-0.1, -0.4, 0.4], "glow": 0.15},
	6: {"name": "luminoso", "len": 0.34, "h": 0.15, "w": 0.08, "body": "#1B2F4A", "mark": "#5FF4FF", "edge": "#0D1826", "fin": "#2C4A6E",
		"shape": "slim", "pattern": "photophores", "dorsal": [0.02, -0.26, 0.32], "anal": [-0.1, -0.36, 0.3], "glow": 1.6},
}

## Perfil del cuerpo (altura relativa) en XS, de la nariz (+0,5) a la raíz de la cola (-0,5).
const XS := [0.5, 0.38, 0.2, 0.0, -0.2, -0.38, -0.5]
const SIMPLE_RINGS := [0, 2, 3, 4, 6]
const PROFILES := {
	"round": [0.0, 0.7, 0.95, 1.0, 0.85, 0.55, 0.3],
	"oval": [0.0, 0.6, 0.92, 1.0, 0.9, 0.6, 0.24],
	"disc": [0.0, 0.78, 1.0, 1.0, 0.82, 0.46, 0.2],
	"ball": [0.15, 0.8, 0.98, 1.0, 0.86, 0.5, 0.22],
	"lion": [0.0, 0.6, 0.9, 1.0, 0.8, 0.5, 0.25],
	"slim": [0.0, 0.55, 0.85, 0.95, 0.8, 0.5, 0.25],
}
## Contorno de la cola: puntos (hacia atrás en largos, altura en alturas) desde la raíz.
const TAILS := {
	"round": [Vector2(0.17, 0.42), Vector2(0.23, 0.2), Vector2(0.24, 0.0), Vector2(0.23, -0.2), Vector2(0.17, -0.42)],
	"oval": [Vector2(0.28, 0.58), Vector2(0.15, 0.22), Vector2(0.13, 0.0), Vector2(0.15, -0.22), Vector2(0.28, -0.58)],
	"disc": [Vector2(0.34, 0.66), Vector2(0.2, 0.25), Vector2(0.18, 0.0), Vector2(0.2, -0.25), Vector2(0.34, -0.66)],
	"ball": [Vector2(0.12, 0.32), Vector2(0.16, 0.12), Vector2(0.16, -0.12), Vector2(0.12, -0.32)],
	"lion": [Vector2(0.2, 0.46), Vector2(0.27, 0.16), Vector2(0.27, -0.16), Vector2(0.2, -0.46)],
	"slim": [Vector2(0.32, 0.5), Vector2(0.13, 0.06), Vector2(0.13, -0.06), Vector2(0.32, -0.5)],
}

var grid: Node3D
var _multimeshes: Dictionary = {}  # clave -> MultiMeshInstance3D
var _meshes: Dictionary = {}       # tier (simple) / 10 + tier (detallada) -> malla del pez
var _materials: Dictionary = {}    # tier -> material
var _near: Dictionary = {}         # salas cuyos peces van con todo detalle
var _timer := 0.0
var _dirty := true


func setup(sand_grid: Node3D) -> void:
	grid = sand_grid
	for tier: int in SPECIES:
		_meshes[tier] = fish_mesh(tier, false)
		_meshes[10 + tier] = fish_mesh(tier, true)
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
	_update_lod()
	_timer += delta
	if _dirty or _timer >= REFRESH_SECONDS:
		_rebuild()


## Salas cerca del centro de la cámara con zoom de cerca: sus peces, con todo detalle.
func _update_lod() -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null or grid == null:
		return
	var near := {}
	if cam.size < Graphics.lod_size():  # según la calidad gráfica (graphics.gd)
		var focus: Vector3 = cam.get("focus") if cam.get("focus") != null else Vector3.ZERO
		var reach := cam.size * 0.3  # solo la sala del centro (y alguna pegada)
		for r in GameState.reefs.size():
			var c: Vector3 = grid.reef_center(GameState.reefs[r]["cell"])
			if Vector2(c.x - focus.x, c.z - focus.z).length() < reach:
				near[r] = true
	if near.keys() != _near.keys():
		_near = near
		_dirty = true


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
	var factor := minf(1.0, float(MAX_FISH) / maxf(1.0, total)) * Graphics.fish_ratio()  # menos peces en calidad baja/media
	var per_key := {}
	for g: Array in groups:
		g[2] = maxi(1, int(round(g[2] * factor)))
		var key := _key(int(g[1]), int(g[0]), bool(g[3]))
		per_key[key] = int(per_key.get(key, 0)) + int(g[2])
		_group(key)
	for key: int in _multimeshes:
		var mm: MultiMesh = (_multimeshes[key] as MultiMeshInstance3D).multimesh
		var count := int(per_key.get(key, 0))
		if mm.instance_count != count:
			mm.instance_count = count
		var i := 0
		for g: Array in groups:
			if _key(int(g[1]), int(g[0]), bool(g[3])) != key:
				continue
			i = _fill_school(mm, i, int(g[1]), int(g[0]), int(g[2]), bool(g[3]))


## Grupo de una especie: por tramo de 5 salas (pocas llamadas de dibujo con la Estación entera),
## o propio de la sala si se ve de cerca (malla detallada). Los bancos salvajes, siempre simples.
func _key(reef: int, tier: int, wild: bool = false) -> int:
	if not wild and _near.has(reef):
		return NEAR_KEY + reef * 10 + tier
	return (reef / 5) * 10 + tier


## Caja de los peces de una clave (se mueven en el shader: la caja cubre sus órbitas).
func _box(key: int) -> AABB:
	var first := (key / 10) * 5
	var last := mini(first + 5, GameState.reefs.size())
	if key >= NEAR_KEY:
		first = (key - NEAR_KEY) / 10
		last = first + 1
	var box := AABB()
	for r in range(first, last):
		var center: Vector3 = grid.reef_center(GameState.reefs[r]["cell"])
		var b := AABB(center + Vector3(-7, -1, -7), Vector3(14, 7, 14))
		box = b if r == first else box.merge(b)
	return box


## MultiMesh de una especie (en un tramo de salas o en una sala de cerca).
func _group(key: int) -> void:
	if _multimeshes.has(key):
		return
	var tier := key % 10
	var mmi := MultiMeshInstance3D.new()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	mm.mesh = _meshes[(10 + tier) if key >= NEAR_KEY else tier]
	mmi.multimesh = mm
	mmi.material_override = _materials[tier]
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = _box(key)
	add_child(mmi)
	_multimeshes[key] = mmi


## Un banco de peces: comparten órbita y velocidad, con pequeñas diferencias entre ellos.
## Nadan a la altura de los corales y entre ellos (no por encima): así no los tapan.
func _fill_school(mm: MultiMesh, start: int, reef: int, tier: int, count: int, wild: bool = false) -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = reef * 100 + tier + (7777 if wild else 0)  # el mismo banco no "salta" al recalcular
	var cell: Vector2i = GameState.reefs[reef]["cell"]
	var center: Vector3 = grid.reef_center(cell)
	var speed := rng.randf_range(0.25, 0.45) * (1.0 if rng.randf() < 0.5 else -1.0) / (1.0 + tier * 0.08)
	var base_phase := rng.randf() * TAU
	var radius := rng.randf_range(1.0, 1.9)
	var height := 0.5 + tier * 0.05 + rng.randf_range(0.0, 0.3)
	var spread := 0.45  # cada pez a su radio: el banco se mezcla entre los corales
	if wild:
		# Órbita grande entre las cúpulas, más alta
		radius = rng.randf_range(4.2, 5.6)
		height = rng.randf_range(2.8, 3.6)
		speed *= 0.6
		spread = 0.35
	for k in count:
		var size := rng.randf_range(0.85, 1.15) * FISH_SIZE
		var xf := Transform3D(Basis.from_scale(Vector3.ONE * size), center)
		mm.set_instance_transform(start + k, xf)
		mm.set_instance_custom_data(start + k, Color(base_phase + k * 0.13 + rng.randf_range(-0.05, 0.05),
			speed * rng.randf_range(0.95, 1.05), radius + rng.randf_range(-spread, spread), height + rng.randf_range(-0.25, 0.3)))
		var v := rng.randf_range(0.92, 1.08)
		mm.set_instance_color(start + k, Color(v, v, v))
	return start + count


# ------------------------------------------------------------------ mallas de las especies

## Pez low-poly mirando a +X (la cola en -X). `detail`: con todo detalle (de cerca) o simple.
## COLOR.a = brillo propio (fotóforos del pez luminoso, franjas del pez león).
static func fish_mesh(tier: int, detail: bool) -> ArrayMesh:
	var sp: Dictionary = SPECIES[tier]
	var lp := LowPoly.new()
	var L: float = sp["len"]
	var h: float = sp["h"]
	var w: float = sp["w"]
	var shape: String = sp["shape"]
	var prof: Array = PROFILES[shape]
	var fin := Color(sp["fin"])
	fin.a = 0.0
	# Cuerpo: anillos a lo largo de X (sección elíptica)
	var idx: Array = range(XS.size()) if detail else SIMPLE_RINGS
	var segs := 8 if detail else 5
	var rings: Array = []
	for i: int in idx:
		var ring: Array = []
		for j in segs:
			var a := TAU * j / segs + PI / 2.0
			ring.append(Vector3(float(XS[i]) * L, sin(a) * float(prof[i]) * h * 0.5, cos(a) * float(prof[i]) * w * 0.5))
		rings.append(ring)
	for i in rings.size() - 1:
		var axis := Vector3((rings[i][0].x + rings[i + 1][0].x) * 0.5, 0, 0)
		for j in segs:
			var k := (j + 1) % segs
			var q: Array = [rings[i][j], rings[i][k], rings[i + 1][k], rings[i + 1][j]]
			for t: Array in [[q[0], q[1], q[2]], [q[0], q[2], q[3]]]:
				var c: Vector3 = (t[0] + t[1] + t[2]) / 3.0
				var col := _body_color(sp, c.x / L, c.y / (h * 0.5), detail)
				lp.tri_facing(t[0], t[1], t[2], col, c - axis)
	# Cola
	var tail: Array = TAILS[shape]
	var pts: Array = tail if detail else [tail[0], tail[tail.size() / 2], tail[tail.size() - 1]]
	var root := Vector3(-0.5 * L, 0, 0)
	var tail_col := fin
	if shape == "oval":
		tail_col = Color(sp["fin"])  # cirujano: cola amarilla
		tail_col.a = 0.0
	for i in pts.size() - 1:
		var a: Vector2 = pts[i]
		var b: Vector2 = pts[i + 1]
		var tc := tail_col
		if shape == "lion" and i % 2 == 1:
			tc = Color(sp["mark"])
			tc.a = 0.0
		lp.tri_double(root, Vector3(-(0.5 + a.x) * L, a.y * h, 0), Vector3(-(0.5 + b.x) * L, b.y * h, 0), tc)
	# Aletas dorsal y anal
	_fin(lp, sp, prof, sp["dorsal"], 1.0, detail)
	_fin(lp, sp, prof, sp["anal"], -1.0, detail)
	# Aletas pectorales (el pez león, grandes abanicos a rayas)
	var px := 0.18 * L
	for side in [-1.0, 1.0]:
		var base := Vector3(px, -0.12 * h, side * w * 0.45)
		if shape == "lion":
			var rays := 4 if detail else 2
			for r in rays:
				var a0 := lerpf(-0.3, -1.4, float(r) / rays)
				var a1 := lerpf(-0.3, -1.4, float(r + 1) / rays)
				var pc := Color(sp["mark"]) if r % 2 == 0 else fin
				pc.a = 0.0
				lp.tri_double(base, base + Vector3(-cos(a0) * 0.55 * L, sin(a0) * 0.55 * L, side * 0.12 * L),
					base + Vector3(-cos(a1) * 0.55 * L, sin(a1) * 0.55 * L, side * 0.12 * L), pc)
		elif detail:
			lp.tri_double(base, base + Vector3(-0.2 * L, 0.05 * h, side * 0.1 * L), base + Vector3(-0.14 * L, -0.3 * h, side * 0.08 * L), fin)
	# Púas del pez globo (de cerca)
	if shape == "ball" and detail:
		for k in 10:
			var a := TAU * k / 10.0
			var x := (0.18 - (k % 3) * 0.16) * L
			var p := Vector3(x, sin(a) * h * 0.47, cos(a) * w * 0.47)
			var out := Vector3(0, sin(a), cos(a))
			var t := Vector3(L * 0.03, 0, 0)
			lp.tri_facing(p - t, p + t, p + out * h * 0.14 - t * 0.5, Color(sp["edge"]).darkened(0.3), out + Vector3(0, 0, 0.01))
	# Ojos
	var ex := 0.34 * L
	var eh := 0.15 * h
	var hw := _half(prof, ex / L) * w * 0.5
	var er := h * (0.14 if shape == "ball" else 0.1)
	for side in [-1.0, 1.0]:
		var e := Vector3(ex, eh, side * (hw + 0.004))
		var out := Vector3(0, 0, side)
		if detail:
			var iris := Color("#F2F2E8") if tier != 6 else Color(sp["mark"])
			iris.a = 1.0 if tier == 6 else 0.0
			_disc(lp, e, er, iris, out, 6)
			_disc(lp, e + out * 0.003 + Vector3(0.1 * er, 0, 0), er * 0.6, Color(0.03, 0.03, 0.05, 0.0), out, 4)
		else:
			var dark := Color(0.04, 0.04, 0.05, 1.0 if tier == 6 else 0.0)
			lp.tri_facing(e + Vector3(er, 0, 0), e + Vector3(0, er, 0), e + Vector3(-er, 0, 0), dark, out)
			lp.tri_facing(e + Vector3(er, 0, 0), e + Vector3(-er, 0, 0), e + Vector3(0, -er, 0), dark, out)
	return lp.commit(false)


## Altura relativa del cuerpo en u (-0,5 cola .. 0,5 nariz).
static func _half(prof: Array, u: float) -> float:
	for i in XS.size() - 1:
		var a: float = XS[i]
		var b: float = XS[i + 1]
		if u <= a and u >= b:
			return lerpf(float(prof[i]), float(prof[i + 1]), (a - u) / (a - b))
	return 0.0


## Aleta dorsal (dir 1) o anal (dir -1). El pez león la lleva de púas sueltas.
static func _fin(lp: LowPoly, sp: Dictionary, prof: Array, f: Array, dir: float, detail: bool) -> void:
	var L: float = sp["len"]
	var h: float = sp["h"]
	var x0 := float(f[0])
	var x1 := float(f[1])
	var ht := float(f[2]) * h
	var col := Color(sp["fin"])
	col.a = 0.0
	var top := func(u: float) -> float: return _half(prof, clampf(u, -0.5, 0.5)) * h * 0.5 * 0.92
	if sp["shape"] == "lion" and dir > 0.0:
		var n := 7 if detail else 3
		for k in n:
			var u := lerpf(x0, x1, float(k) / (n - 1))
			var y: float = top.call(u)
			var c := Color(sp["mark"]) if k % 2 == 0 else col
			c.a = 0.0
			lp.tri_double(Vector3(u * L + 0.02 * L, y, 0), Vector3(u * L - 0.1 * L, y + ht * (1.0 - 0.06 * k), 0), Vector3(u * L - 0.04 * L, y, 0), c)
		return
	var xm := lerpf(x0, x1, 0.4)
	var a := Vector3(x0 * L, dir * float(top.call(x0)), 0)
	var b := Vector3(x1 * L, dir * float(top.call(x1)), 0)
	var peak := Vector3((xm - 0.08) * L, dir * (float(top.call(xm)) + ht), 0)
	var tip := Vector3((x1 - (0.12 if ht > h * 0.6 else 0.03)) * L, dir * (float(top.call(x1)) + ht * 0.55), 0)
	lp.tri_double(a, peak, b, col)
	lp.tri_double(peak, tip, b, col)
	if detail:
		# Borde oscuro de la aleta (payaso, ángel...)
		var edge := Color(sp["edge"])
		edge.a = 0.0
		var d := Vector3(0, dir * 0.012, 0)
		lp.tri_double(peak - d * 2.0, tip, peak + d, edge)


## Disco plano de `n` lados mirando a `out` (ojos).
static func _disc(lp: LowPoly, c: Vector3, r: float, col: Color, out: Vector3, n: int) -> void:
	for k in n:
		var a1 := TAU * k / n
		var a2 := TAU * (k + 1) / n
		lp.tri_facing(c, c + Vector3(cos(a1), sin(a1), 0) * r, c + Vector3(cos(a2), sin(a2), 0) * r, col, out)


## Color del cuerpo en (u a lo largo: -0,5 cola .. 0,5 nariz; v en altura: -1 vientre .. 1 lomo).
static func _body_color(sp: Dictionary, u: float, v: float, detail: bool) -> Color:
	var body := Color(sp["body"])
	var mark := Color(sp["mark"])
	var edge := Color(sp["edge"])
	var col := body
	var glow := 0.0
	match String(sp["pattern"]):
		"bands3":  # payaso: tres bandas blancas con borde negro
			for c: float in [0.27, 0.0, -0.33]:
				var d := absf(u - c)
				if d < 0.06:
					col = mark
				elif d < 0.09 and detail:
					col = edge
		"palette":  # cirujano: azul con la "paleta" negra en el lomo
			var inner := Vector2((u + 0.02) / 0.3, (v - 0.05) / 0.45).length() < 1.0
			var outer := Vector2((u + 0.02) / 0.42, (v - 0.12) / 0.72).length() < 1.0
			if outer and not inner and v > -0.45:
				col = mark
		"hstripes":  # ángel: amarillo con rayas azules y cara azul
			if sin(v * 8.0 - u * 3.0) > 0.45 or u > 0.36:
				col = mark
		"spots":  # globo: lomo con motas oscuras y vientre claro
			if v < -0.35:
				col = edge
			elif sin(u * 46.0) * sin(v * 11.0 + u * 7.0) > 0.45:
				col = mark
		"bands":  # león: franjas rojas y blancas
			if sin(u * 36.0 + v * 1.5) > 0.25:
				col = mark
				glow = 1.0
		"photophores":  # luminoso: oscuro, con hileras de puntos que brillan en el vientre
			if v < -0.4 and v > -0.85 and sin(u * 34.0) > 0.2:
				col = mark
				glow = 1.0
			elif v > 0.5:
				col = body.darkened(0.3)
	if v < -0.2 and col == body:
		col = col.lightened(0.12)  # vientre algo más claro
	col.a = glow
	return col
