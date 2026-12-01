extends Node3D
## Ambiente submarino: rayos de luz desde la superficie, plancton flotando y burbujas que suben.
## Todo con partículas en GPU y shaders (sin lógica por frame en GDScript).

const RAY_COUNT := 9
const PLANKTON := 260
const BUBBLES := 50

var area := Vector2(60, 60)  # zona de juego en metros (X, Z)


func setup(world_size: Vector2) -> void:
	area = world_size
	for child in get_children():
		child.queue_free()
	_build_rays()
	add_child(_plankton())
	add_child(_bubbles())


func _build_rays() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	var shader := preload("res://assets/shaders/light_ray.gdshader")
	for i in RAY_COUNT:
		var quad := QuadMesh.new()
		var w := rng.randf_range(2.5, 6.0)
		var h := rng.randf_range(26.0, 34.0)
		quad.size = Vector2(w, h)
		var mi := MeshInstance3D.new()
		mi.mesh = quad
		var mat := ShaderMaterial.new()
		mat.shader = shader
		mat.set_shader_parameter("phase", rng.randf() * TAU)
		mat.set_shader_parameter("intensity", rng.randf_range(0.07, 0.14))
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Repartidos por la zona de juego, inclinados como la luz del sol
		mi.position = Vector3(rng.randf_range(-area.x * 0.45, area.x * 0.45), h * 0.42, rng.randf_range(-area.y * 0.45, area.y * 0.45))
		mi.rotation = Vector3(0.0, 0.0, deg_to_rad(rng.randf_range(12.0, 20.0)))
		add_child(mi)


func _plankton() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Plankton"
	p.amount = PLANKTON
	p.lifetime = 14.0
	p.preprocess = 14.0
	p.visibility_aabb = AABB(Vector3(-area.x, -2, -area.y), Vector3(area.x * 2, 20, area.y * 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(area.x * 0.6, 5.0, area.y * 0.6)
	pm.direction = Vector3(1, 0.2, 0.3)
	pm.spread = 180.0
	pm.initial_velocity_min = 0.05
	pm.initial_velocity_max = 0.25
	pm.gravity = Vector3.ZERO
	pm.scale_min = 0.5
	pm.scale_max = 1.4
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0))
	fade.add_point(0.15, Color(1, 1, 1, 1))
	fade.add_point(0.85, Color(1, 1, 1, 1))
	fade.set_color(fade.get_point_count() - 1, Color(1, 1, 1, 0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	pm.color_ramp = ramp
	p.process_material = pm
	p.position = Vector3(0, 5.5, 0)
	var quad := QuadMesh.new()
	quad.size = Vector2(0.09, 0.09)
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.albedo_color = Color(0.85, 1.0, 0.95, 0.55)
	quad.material = mat
	p.draw_pass_1 = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


func _bubbles() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = "Bubbles"
	p.amount = BUBBLES
	p.lifetime = 7.0
	p.preprocess = 7.0
	p.visibility_aabb = AABB(Vector3(-area.x, -1, -area.y), Vector3(area.x * 2, 24, area.y * 2))
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(area.x * 0.5, 0.1, area.y * 0.5)
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 2.2
	pm.gravity = Vector3(0, 0.3, 0)
	pm.scale_min = 0.6
	pm.scale_max = 1.6
	pm.turbulence_enabled = false
	p.process_material = pm
	p.draw_pass_1 = bubble_mesh(0.09)
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return p


## Burbuja low-poly translúcida (la comparten equipos y buzos).
static func bubble_mesh(radius: float) -> SphereMesh:
	var sphere := SphereMesh.new()
	sphere.radius = radius
	sphere.height = radius * 2.0
	sphere.radial_segments = 6
	sphere.rings = 3
	var mat := StandardMaterial3D.new()
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color = Color(0.8, 0.97, 1.0, 0.35)
	mat.emission_enabled = true
	mat.emission = Color(0.5, 0.8, 0.9)
	mat.emission_energy_multiplier = 0.3
	mat.rim_enabled = true
	mat.rim = 1.0
	mat.roughness = 0.1
	sphere.material = mat
	return sphere
