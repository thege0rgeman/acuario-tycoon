extends Camera3D
## Cámara isométrica ortográfica con ángulo fijo.
## - Un dedo (o arrastrar con el ratón): desplazar.
## - Pellizco con dos dedos (o rueda del ratón): zoom hacia el punto señalado.
## - Toque corto sin arrastrar: emite `tapped` (para colocar objetos).

signal tapped(screen_pos: Vector2)

const TAP_MAX_MOVE := 30.0  # píxeles que se puede mover el dedo y seguir siendo un toque

var focus: Vector3 = Vector3.ZERO
var bounds: Rect2 = Rect2(-20, -20, 40, 40)  # límites del foco en el plano XZ
var zoom_min: float = 8.0
var zoom_max: float = 60.0
var wheel_step: float = 1.1
var distance: float = 80.0

var _touches: Dictionary = {}  # índice del dedo -> posición en pantalla
var _pinch_start_dist: float = 0.0
var _pinch_start_size: float = 0.0
var _tap_start: Vector2 = Vector2.ZERO
var _tap_candidate: bool = false


func setup(cfg: Dictionary, focus_bounds: Rect2) -> void:
	projection = PROJECTION_ORTHOGONAL
	rotation_degrees = Vector3(float(cfg.get("pitch_degrees", -35.264)), float(cfg.get("yaw_degrees", 45.0)), 0.0)
	distance = float(cfg.get("distance", 80.0))
	zoom_min = float(cfg.get("zoom_min", 8.0))
	zoom_max = float(cfg.get("zoom_max", 60.0))
	wheel_step = float(cfg.get("wheel_step", 1.1))
	size = clampf(float(cfg.get("zoom_start", 28.0)), zoom_min, zoom_max)
	near = 0.1
	far = distance * 3.0
	bounds = focus_bounds
	focus = Vector3(bounds.get_center().x, 0.0, bounds.get_center().y)
	_apply()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed:
			_touches[event.index] = event.position
			_tap_candidate = _touches.size() == 1
			_tap_start = event.position
		else:
			_touches.erase(event.index)
			if _tap_candidate and _touches.is_empty():
				_tap_candidate = false
				tapped.emit(event.position)
		if _touches.size() == 2:
			_begin_pinch()
	elif event is InputEventScreenDrag:
		var prev: Vector2 = _touches.get(event.index, event.position - event.relative)
		_touches[event.index] = event.position
		if event.position.distance_to(_tap_start) > TAP_MAX_MOVE or _touches.size() > 1:
			_tap_candidate = false
		if _touches.size() == 1:
			_pan(prev, event.position)
		elif _touches.size() >= 2:
			_update_pinch()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			zoom_at(size / wheel_step, event.position)
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			zoom_at(size * wheel_step, event.position)


## Cambia el zoom manteniendo fijo el punto del suelo bajo `screen_pos`.
func zoom_at(new_size: float, screen_pos: Vector2) -> void:
	var before := _ground_point(screen_pos)
	size = clampf(new_size, zoom_min, zoom_max)
	_apply()
	var after := _ground_point(screen_pos)
	focus += before - after
	_apply()


func _pan(from: Vector2, to: Vector2) -> void:
	focus += _ground_point(from) - _ground_point(to)
	_apply()


func _begin_pinch() -> void:
	var pts := _touches.values()
	_pinch_start_dist = maxf(1.0, (pts[0] as Vector2).distance_to(pts[1]))
	_pinch_start_size = size


func _update_pinch() -> void:
	var pts := _touches.values()
	var a: Vector2 = pts[0]
	var b: Vector2 = pts[1]
	var dist := maxf(1.0, a.distance_to(b))
	zoom_at(_pinch_start_size * _pinch_start_dist / dist, (a + b) / 2.0)


## Punto del suelo (y = 0) que se ve en una posición de pantalla.
func _ground_point(screen_pos: Vector2) -> Vector3:
	var hit: Variant = Plane(Vector3.UP, 0.0).intersects_ray(project_ray_origin(screen_pos), project_ray_normal(screen_pos))
	return hit if hit != null else focus


func _apply() -> void:
	focus.x = clampf(focus.x, bounds.position.x, bounds.end.x)
	focus.z = clampf(focus.z, bounds.position.y, bounds.end.y)
	focus.y = 0.0
	global_position = focus + global_transform.basis.z * distance


## Centra la cámara en un punto del suelo.
func center_on(point: Vector3) -> void:
	# Un punto en alto se ve donde su línea de vista corta el suelo (el foco vive en y = 0)
	var back := global_transform.basis.z
	if absf(back.y) > 0.01:
		point -= back * (point.y / back.y)
	focus = point
	_apply()
