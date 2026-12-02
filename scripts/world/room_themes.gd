extends RefCounted
## Identidad visual de cada una de las 15 salas (docs/ARTE.md §5): forma de la cúpula, color de
## acento, cristal y suelo, y el atrezo de su interior (y de su tejado), para reconocer cada sala
## sin leer. Todo se construye una vez por sala:
##   - props: piezas fijas con color por vértice (una malla por sala, en reef_view.gd)
##   - glow: piezas fijas que brillan (letreros, luces de cultivo, ventanas, bioluminiscencia)
##   - nodos animados en la GPU (assets/shaders/prop_anim.gdshader): medusas, turbinas, paseantes...
## Coordenadas: el atrezo vive en las franjas libres de la roca (la de atrás, z ≈ -1,85, y los
## laterales), fuera de las dos filas de ranuras de coral (z = ±1).

const LowPoly = preload("res://scripts/world/lowpoly.gd")
const Palette = preload("res://scripts/world/palette.gd")
const ANIM_SHADER = preload("res://assets/shaders/prop_anim.gdshader")
const Diorama = preload("res://scripts/world/diorama.gd")
const Station = preload("res://scripts/world/station.gd")

const WHITE := Color("#EEF3F5")
const WOOD := Color("#8A6A4F")
const DARK := Color("#2A333B")
const SKIN := Color("#F2C7A5")

## Sala -> acento y forma de la cúpula (ver Diorama.dome_basis)
const THEMES := {
	1: {"name": "Cúpula de entrada", "accent": Color("#FFC857"), "dome": {}},
	2: {"name": "Arrecife somero", "accent": Color("#FF9A6B"), "dome": {"h": 0.7, "r": 1.04}, "floor": Color("#D9CFAE")},
	3: {"name": "Túnel de cristal", "accent": Color("#3FF0FF"), "dome": {"h": 0.6, "stretch": Vector2(1.12, 0.92), "yaw": 45.0, "ribs": 10}},
	4: {"name": "Laboratorio de biología", "accent": Color("#E6F4FF"), "dome": {"seg": 6, "rings": 3, "ribs": 6, "rib_w": 0.03}},
	5: {"name": "Planta depuradora", "accent": Color("#3FA9FF"), "dome": {"h": 0.85}},
	6: {"name": "Criadero de corales", "accent": Color("#B07CFF"), "dome": {"h": 0.9}},
	7: {"name": "Sala de medusas", "accent": Color("#7C6BFF"), "dome": {"h": 1.5, "r": 0.96, "ribs": 8}, "glass": Color("#3A3F8F"), "floor": Color("#3C3F5C"), "light": [Color("#8A7CFF"), 1.2]},
	8: {"name": "Central mareomotriz", "accent": Color("#FF8A2A"), "dome": {"h": 0.72, "top": {"r": 0.5, "h": 0.5}}},
	9: {"name": "Cueva de pulpos", "accent": Color("#FF4FA0"), "dome": {"h": 0.8}, "floor": Color("#5A514C")},
	10: {"name": "Restaurante submarino", "accent": Color("#FFB347"), "dome": {"h": 0.85, "r": 1.04, "ribs": 12, "rib_w": 0.045}},
	11: {"name": "Tienda de recuerdos", "accent": Color("#8BE05F"), "dome": {"h": 0.95}},
	12: {"name": "Fosa abisal", "accent": Color("#2CE6D6"), "dome": {"h": 1.0}, "glass": Color("#123047"), "floor": Color("#1E2428"), "dark": true, "light": [Color.WHITE, -2.5]},
	13: {"name": "Centro de buceo", "accent": Color("#FFD23F"), "dome": {"h": 0.8}},
	14: {"name": "Hotel submarino", "accent": Color("#C9A253"), "dome": {"h": 0.95}},
	15: {"name": "Santuario de ballenas", "accent": Color("#5FA8FF"), "dome": {"h": 1.35, "r": 1.12, "seg": 24, "ribs": 8}},
}


static func theme(room: int) -> Dictionary:
	return THEMES.get(room, THEMES[1])


## Forma de la cúpula con el anillo de la base del color de acento.
static func dome_shape(room: int) -> Dictionary:
	var t := theme(room)
	var shape: Dictionary = (t["dome"] as Dictionary).duplicate()
	shape["ring"] = (t["accent"] as Color).darkened(0.15)
	return shape


## Tinte del cristal: el turquesa de la paleta teñido con el acento (o el propio de la sala).
static func glass_tint(room: int) -> Color:
	var t := theme(room)
	return t.get("glass", Palette.GLASS_RIM.lerp(t["accent"], 0.65))


## Construye el atrezo de la sala `room` con su roca centrada en `center` y la cara de arriba a `top`.
static func build(room: int, center: Vector3, top: float, props: LowPoly, glow: LowPoly, parent: Node3D) -> void:
	var t := theme(room)
	var ctx := {"c": center, "top": top, "p": props, "g": glow, "n": parent, "a": t["accent"], "room": room}
	if t.has("floor"):
		_floor(ctx, t["floor"])
	# Anillo luminoso del color de acento en la base de la cúpula: se reconoce la sala de lejos
	_accent_ring(ctx, dome_shape(room))
	if t.has("light"):
		var l := OmniLight3D.new()
		l.light_color = t["light"][0]
		l.light_energy = float(t["light"][1])  # negativa = oscurece (Fosa abisal)
		l.omni_range = 4.2
		l.light_specular = 0.0
		l.position = center + Vector3(0, 1.6, 0)
		parent.add_child(l)
	match room:
		1: _entrance(ctx)
		2: _shallow(ctx)
		3: _tunnel(ctx)
		4: _lab(ctx)
		5: _water_plant(ctx)
		6: _nursery(ctx)
		7: _jellies(ctx)
		8: _tidal(ctx)
		9: _octopus(ctx)
		10: _restaurant(ctx)
		11: _shop(ctx)
		12: _abyss(ctx)
		13: _dive_center(ctx)
		14: _hotel(ctx)
		15: _whales(ctx)


# ---------------------------------------------------------------- utilidades

## Punto sobre la roca (x a lo ancho, z hacia la cámara, relativos al centro de la sala en la
## Estación Abisal; y sobre la cara de arriba de la roca).
static func _at(ctx: Dictionary, x: float, z: float, y: float = 0.0) -> Vector3:
	return (ctx["c"] as Vector3) + Station.basis() * Vector3(x, float(ctx["top"]) + y, z)


## Punto relativo a la cúpula (y desde el suelo de la sala).
static func _dome_at(ctx: Dictionary, x: float, y: float, z: float) -> Vector3:
	return (ctx["c"] as Vector3) + Station.basis() * Vector3(x, y, z)


## Lámina fina que tiñe la cara de arriba de la roca (arena clara, roca oscura...).
static func _floor(ctx: Dictionary, col: Color) -> void:
	var lp: LowPoly = ctx["p"]
	var n := 16
	for i in n:
		var a1 := TAU * i / n
		var a2 := TAU * (i + 1) / n
		# Por encima de la cara de arriba de la roca (que sube hasta ~0,05)
		lp.tri_facing(_at(ctx, 0, 0, 0.06), _at(ctx, cos(a1) * 1.95, sin(a1) * 1.95, 0.06), _at(ctx, cos(a2) * 1.95, sin(a2) * 1.95, 0.06), col)


## Personita "chibi" (cabezona): cuerpo, cabeza y, si se pide, gorro.
static func _person(lp: LowPoly, base: Vector3, body: Color, s: float = 1.0, hat: Color = Color(0, 0, 0, 0)) -> void:
	lp.cylinder(base, base + Vector3(0, 0.16 * s, 0), 0.06 * s, 0.045 * s, body, 5)
	lp.sphere(base + Vector3(0, 0.23 * s, 0), Vector3.ONE * 0.075 * s, SKIN, 6, 3)
	if hat.a > 0.0:
		lp.cylinder(base + Vector3(0, 0.28 * s, 0), base + Vector3(0, 0.33 * s, 0), 0.07 * s, 0.06 * s, hat, 6)


static func _accent_ring(ctx: Dictionary, shape: Dictionary) -> void:
	var b := Diorama.dome_basis(shape)
	var c: Vector3 = ctx["c"]
	var n := 16
	for i in n:
		var a1 := TAU * i / n
		var a2 := TAU * (i + 1) / n
		(ctx["g"] as LowPoly).cylinder(c + b * Vector3(cos(a1), 0.035, sin(a1)), c + b * Vector3(cos(a2), 0.035, sin(a2)), 0.06, 0.06, ctx["a"], 3)


## Nodo animado con su propia malla (pivote en `pivot`).
static func _anim(ctx: Dictionary, lp: LowPoly, pivot: Vector3, params: Dictionary) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = lp.commit()
	var mat := ShaderMaterial.new()
	mat.shader = ANIM_SHADER
	for k: String in params:
		mat.set_shader_parameter(k, params[k])
	mi.material_override = mat
	mi.position = pivot
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.extra_cull_margin = 3.0  # se mueve en el shader
	(ctx["n"] as Node3D).add_child(mi)
	return mi


## Cartel luminoso (marco + panel que brilla).
static func _sign(ctx: Dictionary, pos: Vector3, size: Vector2, col: Color) -> void:
	var b := Station.basis()
	(ctx["p"] as LowPoly).box(pos, Vector3(size.x + 0.08, size.y + 0.08, 0.06), DARK, b)
	(ctx["g"] as LowPoly).box(pos + b * Vector3(0, 0, 0.035), Vector3(size.x, size.y, 0.02), col, b)


# ---------------------------------------------------------------- salas

## 1. Arco de bienvenida delante, taquilla, bancos y cartel luminoso dorado.
static func _entrance(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var a: Color = ctx["a"]
	var b := Station.basis()
	var front := _dome_at(ctx, 0.0, 0.0, 2.5)  # delante, hacia la cámara
	for side in [-1.0, 1.0]:
		var foot := front + b * Vector3(side * 0.75, 0, 0)
		lp.cylinder(foot, foot + Vector3(0, 1.3, 0), 0.12, 0.1, Palette.METAL, 6)
	lp.box(front + Vector3(0, 1.38, 0), Vector3(1.8, 0.18, 0.18), Palette.METAL, b)
	_sign(ctx, front + Vector3(0, 1.62, 0), Vector2(1.2, 0.3), a)
	# Taquilla y bancos sobre la roca
	lp.box(_at(ctx, -1.2, -1.85, 0.22), Vector3(0.5, 0.44, 0.34), Color("#B5503C"), Station.basis())
	lp.box(_at(ctx, -1.2, -1.85, 0.47), Vector3(0.6, 0.06, 0.42), a.darkened(0.2), Station.basis())
	(ctx["g"] as LowPoly).box(_at(ctx, -1.2, -1.67, 0.3), Vector3(0.3, 0.14, 0.02), a, Station.basis())
	for x in [0.2, 1.1]:
		lp.box(_at(ctx, x, -1.85, 0.12), Vector3(0.6, 0.06, 0.18), WOOD, Station.basis())
		lp.box(_at(ctx, x, -1.93, 0.22), Vector3(0.6, 0.18, 0.04), WOOD.darkened(0.1), Station.basis())
	_person(lp, _at(ctx, 0.0, -1.7), Color("#3FA9FF"))
	_person(lp, _at(ctx, 0.35, -1.75), Color("#FF6FA8"), 0.8)


## 2. Arena clara, conchas y estrellas de mar; luz más cálida.
static func _shallow(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 22
	var stars := [Color("#FF7A3C"), Color("#FF6FA8"), Color("#FFD23F")]
	for i in 9:
		var ang := rng.randf_range(0.0, TAU)
		var r := rng.randf_range(1.75, 2.0)
		var p := _at(ctx, cos(ang) * r, sin(ang) * r, 0.03)
		if i % 2 == 0:
			_starfish(lp, p, 0.16, stars[i % 3], rng.randf() * TAU)
		else:
			lp.sphere(p, Vector3(0.11, 0.05, 0.09), Color("#F4E6D0"), 6, 2)
	# Sombrillas de luz cálida (rayos dorados) en el interior
	(ctx["g"] as LowPoly).sphere(_dome_at(ctx, 0, 1.5, 0), Vector3(0.35, 0.08, 0.35), Color("#FFC98A"), 8, 2)


static func _starfish(lp: LowPoly, p: Vector3, r: float, col: Color, rot: float) -> void:
	for k in 5:
		var a := rot + TAU * k / 5.0
		var tip := p + Vector3(cos(a), 0, sin(a)) * r
		var l := p + Vector3(cos(a - 0.5), 0, sin(a - 0.5)) * r * 0.32
		var rr := p + Vector3(cos(a + 0.5), 0, sin(a + 0.5)) * r * 0.32
		lp.tri_facing(l, tip, rr, col)
		lp.tri_facing(p + Vector3(0, 0.02, 0), l, rr, col.darkened(0.1))


## 3. Túnel largo transitable: pasarela en anillo con visitantes paseando por dentro.
static func _tunnel(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var n := 24
	for i in n:
		var a1 := TAU * i / n
		var a2 := TAU * (i + 1) / n
		var r := 2.0
		lp.tri_facing(_at(ctx, cos(a1) * r, sin(a1) * r, 0.03), _at(ctx, cos(a2) * r, sin(a2) * r, 0.03), _at(ctx, cos(a2) * 1.75, sin(a2) * 1.75, 0.03), Palette.METAL)
		lp.tri_facing(_at(ctx, cos(a1) * r, sin(a1) * r, 0.03), _at(ctx, cos(a2) * 1.75, sin(a2) * 1.75, 0.03), _at(ctx, cos(a1) * 1.75, sin(a1) * 1.75, 0.03), Palette.METAL)
	# Paseantes: giran despacio alrededor del arrecife
	var walkers := LowPoly.new()
	var cols := [Color("#FF6FA8"), Color("#3FA9FF"), Color("#FFD23F"), Color("#8BE05F"), Color("#FF8A2A"), Color("#B07CFF")]
	for i in 6:
		var ang := TAU * i / 6.0 + 0.3
		_person(walkers, Vector3(cos(ang) * 1.88, 0.03, sin(ang) * 1.88), cols[i], 1.1, Color("#FFD23F") if i % 3 == 0 else Color(0, 0, 0, 0))
	_anim(ctx, walkers, _at(ctx, 0, 0), {"spin_speed": 0.12})
	# Luces cian a lo largo del túnel
	for i in 8:
		var ang := TAU * i / 8.0
		(ctx["g"] as LowPoly).sphere(_at(ctx, cos(ang) * 2.08, sin(ang) * 2.08, 0.06), Vector3.ONE * 0.05, ctx["a"], 4, 2)


## 4. Laboratorio: mesas con microscopios, tanques pequeños, pizarra; antena en el tejado.
static func _lab(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	for x in [-1.0, 0.3]:
		lp.box(_at(ctx, x, -1.82, 0.2), Vector3(0.8, 0.06, 0.36), WHITE, Station.basis())
		for leg in [-0.34, 0.34]:
			lp.cylinder(_at(ctx, x + leg, -1.82, 0.0), _at(ctx, x + leg, -1.82, 0.18), 0.025, 0.025, Palette.METAL, 4)
		# microscopio
		lp.cylinder(_at(ctx, x - 0.15, -1.82, 0.23), _at(ctx, x - 0.15, -1.82, 0.42), 0.04, 0.03, DARK, 5)
		lp.sphere(_at(ctx, x - 0.15, -1.82, 0.44), Vector3.ONE * 0.04, WHITE, 5, 2)
		# tanque pequeño con agua verde
		(ctx["g"] as LowPoly).cylinder(_at(ctx, x + 0.2, -1.82, 0.23), _at(ctx, x + 0.2, -1.82, 0.4), 0.09, 0.09, Color("#4FE3B0"), 6)
	_person(lp, _at(ctx, -0.35, -1.6), WHITE, 1.0)  # bata blanca
	# pizarra
	lp.box(_at(ctx, 1.35, -1.85, 0.45), Vector3(0.7, 0.5, 0.04), Color("#2F5D46"), Station.basis())
	lp.box(_at(ctx, 1.35, -1.83, 0.45), Vector3(0.5, 0.02, 0.01), WHITE, Station.basis())
	# antena parabólica en el tejado
	var roof := _dome_at(ctx, 0, 2.45, 0)
	lp.cylinder(roof, roof + Vector3(0, 0.55, 0), 0.04, 0.04, Palette.METAL, 4)
	lp.cylinder(roof + Vector3(0, 0.55, 0), roof + Vector3(0.12, 0.75, 0.12), 0.32, 0.0, WHITE, 8)
	(ctx["g"] as LowPoly).sphere(roof + Vector3(0, 0.6, 0), Vector3.ONE * 0.06, Color("#E6F4FF"), 5, 2)


## 5. Depuradora: tuberías gruesas por encima de la cúpula, tanques que burbujean, válvulas que giran.
static func _water_plant(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var blue: Color = ctx["a"]
	# Dos tubos en arco por encima de la cúpula
	for side in [-1.0, 1.0]:
		var prev := _dome_at(ctx, -2.3, 0.0, side * 0.9)
		for k in range(1, 9):
			var ang := PI * k / 8.0
			var p := _dome_at(ctx, -cos(ang) * 2.3, sin(ang) * 2.45, side * 0.9)
			lp.cylinder(prev, p, 0.16, 0.16, Palette.METAL.darkened(0.1), 6)
			prev = p
		lp.cylinder(_dome_at(ctx, 0, 2.3, side * 0.9), _dome_at(ctx, 0, 2.6, side * 0.9), 0.22, 0.22, blue.darkened(0.3), 6)
	# Tanques sobre la roca, con agua que brilla
	for x in [-1.2, 1.2]:
		lp.cylinder(_at(ctx, x, -1.8), _at(ctx, x, -1.8, 0.7), 0.24, 0.24, Palette.METAL, 8)
		(ctx["g"] as LowPoly).cylinder(_at(ctx, x, -1.8, 0.72), _at(ctx, x, -1.8, 0.76), 0.2, 0.2, blue, 8)
	# Válvulas que giran
	for x in [-0.4, 0.4]:
		var wheel := LowPoly.new()
		for k in 4:
			var a := TAU * k / 4.0
			wheel.cylinder(Vector3.ZERO, Vector3(cos(a), sin(a), 0) * 0.16, 0.02, 0.02, Color("#FF4A3D"), 4)
		wheel.cylinder(Vector3(0, 0, -0.02), Vector3(0, 0, 0.02), 0.17, 0.17, Color("#FF4A3D").darkened(0.2), 10)
		lp.cylinder(_at(ctx, x, -1.9), _at(ctx, x, -1.9, 0.4), 0.04, 0.04, Palette.METAL, 4)
		_anim(ctx, wheel, _at(ctx, x, -1.86, 0.45), {"spin_speed": 1.2, "spin_axis": Vector3(0, 0, 1)})


## 6. Criadero: bandejas con esquejes en hileras bajo luces violetas de cultivo.
static func _nursery(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var glow: LowPoly = ctx["g"]
	for row in 2:
		var z := -1.68 - row * 0.28
		lp.box(_at(ctx, 0, z, 0.16), Vector3(2.6, 0.06, 0.22), WHITE.darkened(0.25), Station.basis())
		for i in 9:
			var x := -1.2 + i * 0.3
			lp.cylinder(_at(ctx, x, z, 0.19), _at(ctx, x, z, 0.3), 0.03, 0.0, Palette.CORAL_TIERS[(i + row) % 3], 4)
	# Barras de luz de cultivo violeta y su resplandor
	for row in 2:
		glow.box(_at(ctx, 0, -1.68 - row * 0.28, 0.8), Vector3(2.4, 0.05, 0.08), Color("#C9A2FF"), Station.basis())
	for x in [-1.2, 1.2]:
		lp.cylinder(_at(ctx, x, -1.82), _at(ctx, x, -1.82, 0.82), 0.025, 0.025, Palette.METAL, 4)
	glow.sphere(_dome_at(ctx, 0, 2.2, 0), Vector3(0.5, 0.1, 0.5), Color("#B07CFF"), 8, 2)


## 7. Medusas: columnas-tanque altas con medusas luminosas que suben y bajan; luz tenue.
static func _jellies(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var jellies := LowPoly.new()
	var cols := [Color("#C9A2FF"), Color("#7CE6FF"), Color("#FF9AD5")]
	var spots := [Vector2(-1.3, -1.75), Vector2(0.0, -1.95), Vector2(1.3, -1.75), Vector2(-1.95, 0.0)]
	for i in spots.size():
		var s: Vector2 = spots[i]
		var base := _at(ctx, s.x, s.y)
		lp.cylinder(base, base + Vector3(0, 0.14, 0), 0.3, 0.3, DARK, 8)
		lp.cylinder(base + Vector3(0, 2.0, 0), base + Vector3(0, 2.12, 0), 0.3, 0.26, DARK, 8)
		# columna de agua (brillo tenue) y medusas
		(ctx["g"] as LowPoly).cylinder(base + Vector3(0, 0.14, 0), base + Vector3(0, 0.18, 0), 0.26, 0.26, Color("#3A3F8F"), 8)
		for k in 3:
			var p := _at(ctx, s.x + (k - 1) * 0.07, s.y, 0.5 + k * 0.48) - (ctx["c"] as Vector3)
			jellies.sphere(p, Vector3(0.13, 0.09, 0.13), cols[(i + k) % 3], 6, 2)
			for t in 3:
				var a := TAU * t / 3.0
				jellies.cylinder(p + Vector3(cos(a) * 0.06, -0.03, sin(a) * 0.06), p + Vector3(cos(a) * 0.06, -0.26, sin(a) * 0.06), 0.015, 0.0, cols[(i + k) % 3], 3)
	_anim(ctx, jellies, ctx["c"], {"emission": 2.2, "bob_amp": 0.18, "bob_speed": 0.9})
	# cilindros de cristal de los tanques (piezas finas, brillo azul violeta)
	for s: Vector2 in spots:
		var base := _at(ctx, s.x, s.y)
		for k in 6:
			var a := TAU * k / 6.0
			lp.cylinder(base + Vector3(cos(a) * 0.27, 0.14, sin(a) * 0.27), base + Vector3(cos(a) * 0.27, 2.0, sin(a) * 0.27), 0.012, 0.012, Color("#9FB4FF"), 3)


## 8. Mareomotriz: turbinas grandes que giran en el tejado, cables y chispas eléctricas.
static func _tidal(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var a: Color = ctx["a"]
	for side in [-1.0, 1.0]:
		var hub := _dome_at(ctx, side * 1.3, 2.1, -side * 1.3)
		lp.cylinder(_dome_at(ctx, side * 1.3, 1.2, -side * 1.3), hub, 0.09, 0.07, Palette.METAL, 6)
		lp.sphere(hub, Vector3(0.18, 0.18, 0.3), a.darkened(0.2), 6, 3)
		var blades := LowPoly.new()
		for k in 3:
			var ang := TAU * k / 3.0
			var d := Vector3(cos(ang), sin(ang), 0)
			blades.box(d * 0.45, Vector3(0.8, 0.14, 0.03), WHITE, Basis(Vector3.BACK, ang))
		var mi := _anim(ctx, blades, hub + Vector3(0, 0, 0.2), {"spin_speed": 2.2 * side, "spin_axis": Vector3(0, 0, 1)})
		mi.rotation.y = deg_to_rad(45.0)
	# cables hasta la arena
	for side in [-1.0, 1.0]:
		lp.cylinder(_dome_at(ctx, side * 1.3, 1.2, -side * 1.3), _dome_at(ctx, side * 2.1, 0.05, -side * 1.8), 0.035, 0.035, DARK, 4)
	# rayos eléctricos sutiles (brillan) sobre la roca
	var glow: LowPoly = ctx["g"]
	for x in [-1.0, 0.0, 1.0]:
		glow.box(_at(ctx, x, -1.85, 0.4), Vector3(0.04, 0.5, 0.04), Color("#FFC47A"), Basis(Vector3.BACK, 0.4 * x))
		lp.box(_at(ctx, x, -1.85, 0.08), Vector3(0.3, 0.16, 0.3), DARK, Station.basis())


## 9. Cueva de pulpos: roca en forma de cueva sobre la cúpula y un pulpo que asoma y cambia de color.
static func _octopus(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 99
	for k in 9:
		var ang := deg_to_rad(150.0 + k * 15.0)
		var r := 2.0 + rng.randf_range(-0.1, 0.15)
		lp.sphere(_dome_at(ctx, cos(ang) * r, 0.5 + rng.randf_range(0.0, 0.9) + sin(k * 0.7) * 0.4, sin(ang) * r),
			Vector3(0.55, 0.6, 0.55) * rng.randf_range(0.8, 1.2), Palette.ROCK.darkened(rng.randf_range(0.05, 0.25)), 6, 3, 0.12, k)
	# Arco de cueva sobre la cúpula
	for k in 7:
		var ang := PI * k / 6.0
		lp.sphere(_dome_at(ctx, -cos(ang) * 1.6 - 0.6, 1.8 + sin(ang) * 0.9, -cos(ang) * 1.6 - 0.6), Vector3(0.45, 0.4, 0.45), Palette.ROCK.darkened(0.1), 6, 3, 0.1, 20 + k)
	# Pulpo asomando (cambia de tono)
	var octo := LowPoly.new()
	octo.sphere(Vector3(0, 0.3, 0), Vector3(0.28, 0.32, 0.28), Color("#FF4FA0"), 8, 4)
	for e in [-1.0, 1.0]:
		octo.sphere(Vector3(e * 0.12, 0.36, 0.22), Vector3.ONE * 0.06, WHITE, 5, 2)
		octo.sphere(Vector3(e * 0.12, 0.36, 0.27), Vector3.ONE * 0.03, DARK, 4, 2)
	for k in 6:
		var a := TAU * k / 6.0
		octo.cylinder(Vector3(cos(a) * 0.18, 0.08, sin(a) * 0.18), Vector3(cos(a) * 0.5, 0.0, sin(a) * 0.5), 0.06, 0.02, Color("#FF4FA0"), 4)
	var mi := _anim(ctx, octo, _at(ctx, -1.2, -1.6), {"hue_speed": 0.6, "bob_amp": 0.05, "bob_speed": 1.5, "emission": 0.3})
	mi.rotation.y = deg_to_rad(-40.0)


## 10. Restaurante: mesas con mantel, chef, ventanales y luces cálidas colgantes.
static func _restaurant(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var glow: LowPoly = ctx["g"]
	for x in [-1.2, 0.0, 1.2]:
		lp.cylinder(_at(ctx, x, -1.8), _at(ctx, x, -1.8, 0.24), 0.03, 0.03, DARK, 4)
		lp.cylinder(_at(ctx, x, -1.8, 0.24), _at(ctx, x, -1.8, 0.3), 0.24, 0.26, WHITE, 8)
		lp.cylinder(_at(ctx, x, -1.8, 0.3), _at(ctx, x, -1.8, 0.33), 0.06, 0.06, Color("#FF4A3D"), 5)
		# lámpara colgante cálida
		lp.cylinder(_dome_at(ctx, x * 0.8, 2.3, -1.2), _at(ctx, x, -1.8, 1.0), 0.008, 0.008, DARK, 3)
		glow.sphere(_at(ctx, x, -1.8, 0.95), Vector3(0.1, 0.08, 0.1), Color("#FFC47A"), 6, 2)
	_person(lp, _at(ctx, 1.75, -0.6), WHITE, 1.1, WHITE)  # chef con gorro
	_person(lp, _at(ctx, -0.6, -1.55), Color("#B07CFF"))
	_person(lp, _at(ctx, 0.6, -1.55), Color("#3FA9FF"), 0.9)


## 11. Tienda: estanterías con peluches, globos con forma de pez y cartel.
static func _shop(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var a: Color = ctx["a"]
	var plush := [Color("#FF6FA8"), Color("#FFD23F"), Color("#3FA9FF"), Color("#8BE05F"), Color("#FF8A2A")]
	for x in [-0.9, 0.5]:
		lp.box(_at(ctx, x, -1.88, 0.4), Vector3(1.0, 0.8, 0.12), WOOD, Station.basis())
		for shelf in 3:
			lp.box(_at(ctx, x, -1.8, 0.12 + shelf * 0.26), Vector3(1.0, 0.04, 0.2), WOOD.lightened(0.15), Station.basis())
			for i in 4:
				lp.sphere(_at(ctx, x - 0.36 + i * 0.24, -1.78, 0.2 + shelf * 0.26), Vector3.ONE * 0.08, plush[(i + shelf) % 5], 5, 2)
	_sign(ctx, _dome_at(ctx, 0.0, 2.1, -1.4), Vector2(1.0, 0.32), a)
	# Toldo a rayas en el tejado
	var roof := _dome_at(ctx, 0, 2.3, 0)
	for k in 8:
		var a1 := TAU * k / 8.0
		var a2 := TAU * (k + 1) / 8.0
		var col := a if k % 2 == 0 else WHITE
		lp.tri_facing(roof + Vector3(0, 0.6, 0), roof + Vector3(cos(a1), 0, sin(a1)) * 0.7, roof + Vector3(cos(a2), 0, sin(a2)) * 0.7, col)
	# Globos con forma de pez que flotan
	var balloons := LowPoly.new()
	for i in 3:
		var p := Vector3(-0.6 + i * 0.6, 3.2 + (i % 2) * 0.3, -0.5 + i * 0.3)
		balloons.sphere(p, Vector3(0.26, 0.17, 0.12), plush[i], 6, 3)
		balloons.tri_double(p + Vector3(-0.22, 0, 0), p + Vector3(-0.42, 0.13, 0), p + Vector3(-0.42, -0.13, 0), plush[i])
		balloons.cylinder(p - Vector3(0, 0.15, 0), p - Vector3(0, 0.9, 0), 0.006, 0.006, WHITE, 3)
	_anim(ctx, balloons, ctx["c"], {"bob_amp": 0.12, "bob_speed": 1.1, "emission": 0.2})


## 12. Fosa abisal: casi a oscuras; puntos bioluminiscentes y un rape con su farolillo.
static func _abyss(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var glow: LowPoly = ctx["g"]
	var rng := RandomNumberGenerator.new()
	rng.seed = 1212
	for i in 26:
		var ang := rng.randf() * TAU
		var r := rng.randf_range(1.6, 2.05)
		glow.sphere(_at(ctx, cos(ang) * r, sin(ang) * r, rng.randf_range(0.02, 0.5)), Vector3.ONE * rng.randf_range(0.025, 0.05),
			[Color("#2CE6D6"), Color("#3FF0FF"), Color("#8A7CFF")][i % 3], 4, 2)
	# Rape (anglerfish) oscuro con su farolillo que se balancea
	var fish := LowPoly.new()
	fish.sphere(Vector3.ZERO, Vector3(0.42, 0.32, 0.3), Color("#2B3440"), 8, 4)
	fish.tri_double(Vector3(-0.38, 0, 0), Vector3(-0.68, 0.2, 0), Vector3(-0.68, -0.2, 0), Color("#2B3440"))
	for k in 5:
		fish.cylinder(Vector3(0.36, -0.05, -0.15 + k * 0.075), Vector3(0.43, 0.05, -0.15 + k * 0.075), 0.015, 0.0, WHITE, 3)
	fish.cylinder(Vector3(0.1, 0.3, 0), Vector3(0.45, 0.55, 0), 0.015, 0.015, Color("#2B3440"), 3)
	var lure := LowPoly.new()
	lure.sphere(Vector3(0.48, 0.52, 0), Vector3.ONE * 0.07, Color("#FFE66B"), 6, 3)
	var pos := _dome_at(ctx, -0.4, 1.7, -0.9)
	var a1 := _anim(ctx, fish, pos, {"bob_amp": 0.08, "bob_speed": 0.7})
	var a2 := _anim(ctx, lure, pos, {"bob_amp": 0.08, "bob_speed": 0.7, "emission": 6.0})
	a1.rotation.y = deg_to_rad(40.0)
	a2.rotation.y = deg_to_rad(40.0)
	# Grietas oscuras en la roca
	for k in 5:
		lp.box(_at(ctx, -1.6 + k * 0.8, -1.9, 0.02), Vector3(0.5, 0.03, 0.08), Color("#0E1418"), Station.basis() * Basis(Vector3.UP, k * 0.7))


## 13. Centro de buceo: muelle, trajes colgados, botellas y buzos entrando y saliendo.
static func _dive_center(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var a: Color = ctx["a"]
	# Muelle de tablones que sale de la cúpula hacia atrás
	for k in 6:
		lp.box(_dome_at(ctx, -1.7 - k * 0.0, 0.42, -1.2 - k * 0.0) + Basis(Vector3.UP, deg_to_rad(45.0)) * Vector3(0, 0, -k * 0.22),
			Vector3(1.0, 0.05, 0.18), WOOD.lightened(0.05 * (k % 2)), Basis(Vector3.UP, deg_to_rad(45.0)))
	for p in [Vector2(-1.5, -1.0), Vector2(-1.0, -1.5), Vector2(-2.2, -1.7), Vector2(-1.7, -2.2)]:
		lp.cylinder(_dome_at(ctx, p.x, 0.0, p.y), _dome_at(ctx, p.x, 0.45, p.y), 0.05, 0.05, WOOD.darkened(0.3), 5)
	# Perchero con trajes amarillos y botellas
	lp.box(_at(ctx, 0.6, -1.9, 0.75), Vector3(1.4, 0.04, 0.04), Palette.METAL, Station.basis())
	for i in 4:
		lp.box(_at(ctx, 0.1 + i * 0.32, -1.9, 0.48), Vector3(0.2, 0.46, 0.06), a if i % 2 == 0 else Color("#2A2F35"), Station.basis())
	for i in 3:
		lp.cylinder(_at(ctx, -0.8 + i * 0.2, -1.85), _at(ctx, -0.8 + i * 0.2, -1.85, 0.45), 0.08, 0.08, Color("#FF4A3D") if i == 1 else a, 6)
	# Buzos que suben y bajan (entran y salen por la escotilla)
	var divers := LowPoly.new()
	for i in 2:
		var p := Vector3(-2.4 - i * 0.5, 1.0 + i * 0.6, -2.0 + i * 0.3)
		_person(divers, p, a, 1.3, Color("#2A2F35"))
		divers.cylinder(p + Vector3(-0.07, 0.1, 0), p + Vector3(-0.07, 0.25, 0), 0.05, 0.05, Palette.METAL, 5)
	_anim(ctx, divers, ctx["c"], {"bob_amp": 0.45, "bob_speed": 0.6})


## 14. Hotel: torre de habitaciones con ventanas redondas en el tejado, recepción y botones.
static func _hotel(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var glow: LowPoly = ctx["g"]
	var a: Color = ctx["a"]
	var roof := _dome_at(ctx, 0, 2.2, 0)
	for floor_i in 2:
		var y := floor_i * 0.55
		lp.cylinder(roof + Vector3(0, y, 0), roof + Vector3(0, y + 0.5, 0), 0.75 - floor_i * 0.12, 0.72 - floor_i * 0.12, WHITE.darkened(0.1), 10)
		lp.cylinder(roof + Vector3(0, y + 0.5, 0), roof + Vector3(0, y + 0.55, 0), 0.8 - floor_i * 0.12, 0.8 - floor_i * 0.12, a, 10)
		for k in 6:
			var ang := TAU * k / 6.0 + floor_i * 0.5
			var r := 0.74 - floor_i * 0.12
			glow.sphere(roof + Vector3(cos(ang) * r, y + 0.25, sin(ang) * r), Vector3(0.09, 0.09, 0.09), Color("#FFD9A0"), 6, 2)
	lp.sphere(roof + Vector3(0, 1.15, 0), Vector3(0.5, 0.25, 0.5), a, 8, 3)
	# Recepción con mostrador y una cama de muestra
	lp.box(_at(ctx, -1.1, -1.82, 0.2), Vector3(0.9, 0.4, 0.3), WOOD, Station.basis())
	lp.box(_at(ctx, -1.1, -1.82, 0.42), Vector3(1.0, 0.04, 0.36), a, Station.basis())
	lp.box(_at(ctx, 0.8, -1.8, 0.12), Vector3(0.8, 0.18, 0.5), WHITE, Station.basis())
	lp.box(_at(ctx, 0.8, -1.8, 0.24), Vector3(0.6, 0.06, 0.46), Color("#3FA9FF"), Station.basis())
	lp.box(_at(ctx, 0.48, -1.8, 0.27), Vector3(0.14, 0.08, 0.36), WHITE.lightened(0.1), Station.basis())
	_person(lp, _at(ctx, -0.4, -1.65), Color("#B5503C"), 1.0, Color("#B5503C"))  # botones


## 15. Santuario: cúpula enorme y una ballena que pasa despacio por fuera.
static func _whales(ctx: Dictionary) -> void:
	var lp: LowPoly = ctx["p"]
	var whale := LowPoly.new()
	var body := Color("#4D6B8A")
	var r := 5.2
	# La ballena está a `r` del centro, mirando en la dirección de su órbita (tangente)
	whale.sphere(Vector3(r, 0, 0), Vector3(0.55, 0.5, 1.5), body, 8, 4)
	whale.sphere(Vector3(r, -0.18, 0.1), Vector3(0.48, 0.3, 1.3), Color("#D8E2EA"), 8, 3)
	whale.tri_double(Vector3(r, 0, -1.4), Vector3(r - 0.8, 0.1, -2.0), Vector3(r + 0.8, 0.1, -2.0), body)
	for side in [-1.0, 1.0]:
		whale.tri_double(Vector3(r + side * 0.45, -0.15, 0.3), Vector3(r + side * 1.1, -0.35, -0.1), Vector3(r + side * 0.45, -0.15, -0.2), body.darkened(0.1))
	_anim(ctx, whale, _dome_at(ctx, 0, 4.2, 0), {"spin_speed": -0.09})
	# Plataforma de observación con bancos y prismáticos
	for x in [-0.9, 0.4]:
		lp.box(_at(ctx, x, -1.85, 0.12), Vector3(0.7, 0.06, 0.18), WOOD, Station.basis())
	lp.cylinder(_at(ctx, 1.4, -1.8), _at(ctx, 1.4, -1.8, 0.45), 0.03, 0.03, Palette.METAL, 4)
	lp.box(_at(ctx, 1.4, -1.8, 0.5), Vector3(0.2, 0.1, 0.12), DARK, Station.basis())
	_person(lp, _at(ctx, -0.6, -1.65), Color("#5FA8FF"))
	_person(lp, _at(ctx, 0.0, -1.7), Color("#FFD23F"), 0.8, Color("#FFD23F"))
