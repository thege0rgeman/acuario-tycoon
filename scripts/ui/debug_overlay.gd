extends Label
## Contador de FPS de depuración (esquina inferior izquierda, encima de la barra de pestañas).
## Visible en las versiones de depuración; F3 lo muestra u oculta. En la versión de tienda
## no aparece salvo que se active el ajuste del proyecto "debug/fps_overlay".

var _timer := 0.0


func _ready() -> void:
	visible = OS.is_debug_build() or bool(ProjectSettings.get_setting("debug/fps_overlay", false))
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_font_size_override("font_size", 30)
	add_theme_color_override("font_color", Color(0.75, 1.0, 0.85))
	add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	add_theme_constant_override("outline_size", 8)
	set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	position = Vector2(24, get_viewport_rect().size.y - 420)
	z_index = 100


func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_F3:
		visible = not visible


func _process(delta: float) -> void:
	_timer += delta
	if not visible or _timer < 0.5:
		return
	_timer = 0.0
	text = "%d FPS · %d draw · %d k tri" % [
		Engine.get_frames_per_second(),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME) / 1000]
