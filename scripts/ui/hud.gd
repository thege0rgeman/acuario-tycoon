extends Control
## HUD (ARTE.md §8): barra superior compacta (dinero, Atractivo y los 3 recursos con su barrita de
## uso/capacidad en una fila; debajo, una línea fina con PC, ★, la pastilla "Siguiente sala", los avisos
## plegados en un icono con contador y los ajustes), panel de pestañas abajo, barra de grupos, popup
## de información y mensajes. Entre arriba y abajo tapa como mucho el 25 % de la pantalla.

signal coral_selected(coral_id: String)
signal quality_changed  # se cambió la calidad gráfica en Ajustes
signal equipment_selected(type_id: String)
signal move_requested(equipment_index: int)
signal placement_cancelled

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const Icon = preload("res://scripts/ui/icon.gd")
## Icono y color de cada celda de recursos.
const INFRA_ICONS := {"attraction": ["attraction", Color("#3fe0c5")], "electricity": ["electricity", Color("#ffd23f")],
	"water": ["water", Color("#3fa9ff")], "light": ["light", Color("#ff9a3c")]}
const Graphics = preload("res://scripts/world/graphics.gd")
const COLOR_WARN := UI.COLOR_WARN
const COLOR_GOOD := UI.COLOR_ACCENT
const TAB_TITLES := ["Construir", "Visitantes", "Mejoras", "Instalaciones"]
## Celdas de la segunda fila: [clave, título]. "attraction" es el Atractivo/s.
const INFRA_CELLS := [["attraction", "ATRACTIVO"], ["electricity", "ELECTRICIDAD"], ["water", "AGUA"], ["light", "LUZ"]]
const RESOURCE_NAMES := {"light": "Luz", "water": "Agua", "electricity": "Electricidad"}

@onready var money_label: Label = %MoneyLabel
@onready var net_label: Label = %NetLabel
@onready var science_label: Label = %ScienceLabel
@onready var popularity_label: Label = %PopularityLabel
@onready var infra_row: HBoxContainer = %InfraRow
@onready var alert_label: Label = %AlertLabel
@onready var top_bar: Control = %TopBar
@onready var panel: Control = %Panel
@onready var panel_title: Label = %PanelTitle
@onready var pages: Array[Control] = [%BuildPage, %VisitorsPage, %UpgradesPage, %FacilitiesPage]
@onready var tabs: Array[Button] = [%BuildTab, %VisitorsTab, %UpgradesTab, %FacilitiesTab]
@onready var bottom: Control = %Bottom
@onready var placement_banner: Control = %PlacementBanner
@onready var placement_label: Label = %PlacementLabel
@onready var toast_label: Label = %Toast
@onready var info_popup: PanelContainer = %InfoPopup
@onready var next_room_card: PanelContainer = %NextRoomCard
@onready var next_room_label: Label = %NextRoomLabel
@onready var next_room_bar: ProgressBar = %NextRoomBar

var current_tab: int = -1
var _toast_tween: Tween
var _infra_values: Dictionary = {}  # clave -> Label con "usado/total"
var _infra_bars: Dictionary = {}    # clave -> [ProgressBar, StyleBoxFlat del relleno]
var _shown: Dictionary = {}         # Label -> valor que se está mostrando (números que suben)
var _number_tweens: Dictionary = {} # Label -> Tween
var _alert_bar: Control             # icono de aviso con contador; al tocarlo se despliega AlertLabel
var _alert_count: Label
var _settings: PanelContainer       # ajustes (calidad gráfica)
var alerts_expanded := false


func _ready() -> void:
	_build_infra_row()
	_build_alert_bar()
	_build_settings()
	_style_next_room()
	_decorate_top_row()
	_hook_buttons()
	Events.money_changed.connect(_on_money_changed)
	Events.science_changed.connect(func(v: float) -> void: _animate_number(science_label, v))
	Events.popularity_changed.connect(func(v: float) -> void: _animate_number(popularity_label, v))
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh_infra())
	Events.maintenance_done.connect(_refresh_infra)
	Events.equipment_changed.connect(_refresh_infra)
	Events.money_changed.connect(func(_v: float) -> void: _refresh_next_room())
	Events.room_opened.connect(func(_n: int) -> void: _refresh_infra())
	Events.group_finished.connect(func(_id: String, payment: float) -> void: toast("¡Visita redonda! +$ " + UI.fmt(payment), COLOR_GOOD))
	Events.room_opened.connect(func(n: int) -> void:
		var room := GameState.room_data(n)
		var unlocks := UI.player_text(str(room.get("unlocks_text", "")))
		toast("¡Sala abierta: %s!%s" % [room["name"], ("\n" + unlocks) if unlocks != "" else ""], COLOR_GOOD, 3.5))
	Events.stage_changed.connect(func(_old: int, new_stage: int) -> void:
		if not GameState.staff.is_empty() and not DataLoader.staff_settings().has("salary_income_share"):
			toast("Etapa %d: los sueldos suben a %s $/min" % [new_stage, UI.fmt(GameState.salaries_per_minute())], UI.COLOR_MONEY, 4.0))
	Events.workshop_unlocked.connect(func() -> void: toast("¡Ya tienes Taller! Míralo en INSTALACIONES", COLOR_GOOD, 3.5))
	next_room_card.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed:
			open_tab(3)
			%FacilitiesPage.show_sub_tab(2))
	_on_money_changed(GameState.money)
	_animate_number(science_label, GameState.science)
	_animate_number(popularity_label, GameState.popularity)
	_refresh_infra()

	for i in tabs.size():
		tabs[i].pressed.connect(_on_tab_pressed.bind(i))
	%BuildPage.coral_selected.connect(func(id: String) -> void:
		close_panel()
		coral_selected.emit(id))
	%FacilitiesPage.equipment_selected.connect(func(id: String) -> void:
		close_panel()
		equipment_selected.emit(id))
	info_popup.move_requested.connect(func(i: int) -> void: move_requested.emit(i))
	%ActiveGroupsBar.visitors_requested.connect(func() -> void: open_tab(1))
	%CancelButton.pressed.connect(func() -> void: placement_cancelled.emit())
	top_bar.resized.connect(_fit_panel)
	bottom.resized.connect(_fit_panel)
	close_panel()
	hide_placement()
	_fit_panel.call_deferred()


func open_tab(index: int) -> void:
	info_popup.close()
	current_tab = index
	panel_title.text = TAB_TITLES[index]
	for i in pages.size():
		pages[i].visible = i == index
		tabs[i].set_pressed_no_signal(i == index)
	if not panel.visible:
		# Entra deslizando desde abajo (0,25 s, ARTE.md §7)
		panel.visible = true
		var y := panel.position.y
		panel.position.y = y + 160.0
		panel.modulate.a = 0.0
		var tw := panel.create_tween().set_parallel(true)
		tw.tween_property(panel, "position:y", y, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tw.tween_property(panel, "modulate:a", 1.0, 0.18)
	panel.visible = true


func close_panel() -> void:
	current_tab = -1
	panel.visible = false
	for t in tabs:
		t.set_pressed_no_signal(false)
	_refresh_next_room()


func show_placement(text: String) -> void:
	info_popup.close()
	placement_label.text = text
	placement_banner.visible = true


func hide_placement() -> void:
	placement_banner.visible = false


func show_coral_info(reef_index: int, slot_index: int) -> void:
	close_panel()
	info_popup.show_coral(reef_index, slot_index)


func show_equipment_info(index: int) -> void:
	close_panel()
	info_popup.show_equipment(index)


func show_employee_info(employee_id: int) -> void:
	close_panel()
	info_popup.show_employee(employee_id)


func hide_info() -> void:
	info_popup.close()


## Mensaje breve en pantalla que se desvanece solo.
func toast(text: String, color: Color = UI.COLOR_TEXT, seconds: float = 1.6) -> void:
	toast_label.text = text
	toast_label.add_theme_color_override("font_color", color)
	toast_label.modulate.a = 1.0
	toast_label.visible = true
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(seconds)
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.6)


func _on_tab_pressed(index: int) -> void:
	if placement_banner.visible:
		placement_cancelled.emit()  # abrir una pestaña sale del modo colocar
	if current_tab == index:
		close_panel()
	else:
		open_tab(index)


func _on_money_changed(v: float) -> void:
	_animate_number(money_label, v)


# --- Iconos, números animados y botones que se hunden -----------------------------

## Pone un icono delante de dinero, ciencia y popularidad (y usa la fuente de números).
func _decorate_top_row() -> void:
	_add_icon(money_label, "money", UI.COLOR_MONEY, 44.0)
	_add_icon(science_label, "science", UI.COLOR_SCIENCE, 30.0)
	_add_icon(popularity_label, "popularity", UI.COLOR_ACCENT, 30.0)
	for l: Label in [money_label, science_label, popularity_label]:
		l.theme_type_variation = &"NumberLabel"


func _add_icon(label: Label, kind: String, color: Color, side: float) -> void:
	var parent := label.get_parent()
	var index := label.get_index()
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 12)
	box.size_flags_horizontal = label.size_flags_horizontal
	match label.horizontal_alignment:
		HORIZONTAL_ALIGNMENT_CENTER:
			box.alignment = BoxContainer.ALIGNMENT_CENTER
		HORIZONTAL_ALIGNMENT_RIGHT:
			box.alignment = BoxContainer.ALIGNMENT_END
	parent.add_child(box)
	parent.move_child(box, index)
	label.reparent(box, false)
	label.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(Icon.make(kind, color, side))
	box.move_child(box.get_child(box.get_child_count() - 1), 0)


## El número sube (o baja) poco a poco hasta el valor nuevo; si sube mucho, da un saltito.
func _animate_number(label: Label, target: float) -> void:
	var from := float(_shown.get(label, target))
	if _number_tweens.has(label):
		(_number_tweens[label] as Tween).kill()
	if is_equal_approx(from, target) or not is_inside_tree():
		_shown[label] = target
		label.text = UI.fmt(target)
		return
	var tw := create_tween()
	tw.tween_method(func(v: float) -> void:
		_shown[label] = v
		label.text = UI.fmt(v), from, target, 0.45).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_number_tweens[label] = tw
	if target > from * 1.02 + 1.0:
		label.pivot_offset = label.size / 2.0
		var pop := create_tween()
		pop.tween_property(label, "scale", Vector2.ONE * 1.15, 0.08)
		pop.tween_property(label, "scale", Vector2.ONE, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Todos los botones (también los que se crean después) se hunden un poco al pulsarlos.
func _hook_buttons() -> void:
	for b in find_children("*", "Button", true, false):
		_hook_button(b)
	get_tree().node_added.connect(func(n: Node) -> void:
		if n is Button:
			_hook_button(n))


func _hook_button(b: Button) -> void:
	if b.has_meta("press_anim"):
		return
	b.set_meta("press_anim", true)
	b.button_down.connect(func() -> void: _press(b, 0.92))
	b.button_up.connect(func() -> void: _press(b, 1.0))


func _press(b: Button, to: float) -> void:
	if not is_instance_valid(b):
		return
	b.pivot_offset = b.size / 2.0
	var tw := b.create_tween()
	tw.tween_property(b, "scale", Vector2.ONE * to, 0.07 if to < 1.0 else 0.28) 		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Celdas de Atractivo y los 3 recursos: icono + "usado/capacidad" y una barrita debajo.
func _build_infra_row() -> void:
	for cell: Array in INFRA_CELLS:
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 6)
		var ic: Array = INFRA_ICONS[cell[0]]
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_theme_constant_override("separation", 4)
		head.add_child(Icon.make(str(ic[0]), ic[1], 26.0))
		var value := UI.label("", &"NumberLabel")
		value.add_theme_font_size_override("font_size", 24)
		value.clip_text = true
		value.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		head.add_child(value)
		box.add_child(head)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.max_value = 1.0
		bar.step = 0.0
		bar.custom_minimum_size = Vector2(0, 8)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.03, 0.09, 0.14, 1.0)
		bg.set_corner_radius_all(4)
		var fill := StyleBoxFlat.new()
		fill.bg_color = ic[1]
		fill.set_corner_radius_all(4)
		bar.add_theme_stylebox_override("background", bg)
		bar.add_theme_stylebox_override("fill", fill)
		box.add_child(bar)
		infra_row.add_child(box)
		_infra_values[cell[0]] = value
		_infra_bars[cell[0]] = [bar, fill, ic[1]]


func _refresh_infra() -> void:
	# Atractivo: lo que hay (por segundo) y, en la barrita, lo que ya ocupan los grupos
	var cap := GameState.attraction_capacity()
	var used := GameState.attraction_used()
	_set_infra("attraction", used, cap, "%s/s" % UI.fmt_short(cap))
	for res: String in RESOURCE_NAMES:
		var u := GameState.resource_used(res)
		var c := GameState.resource_capacity(res)
		_set_infra(res, u, c, "%s/%s" % [UI.fmt_short(u), UI.fmt_short(c)])
	var net := GameState.net_per_minute()
	net_label.text = "%s%s/min" % ["+" if net >= 0.0 else "-", UI.fmt(absf(net))]
	net_label.add_theme_color_override("font_color", UI.COLOR_POSITIVE if net >= 0.0 else UI.COLOR_WARN)
	_refresh_alerts()
	_refresh_next_room()


## Pastilla "Siguiente sala · 63 %" (la barra 3D sobre la obra ya lo enseña en grande).
func _refresh_next_room() -> void:
	var n := GameState.next_room()
	next_room_card.visible = n > 0
	if n < 0:
		return
	var p := GameState.next_room_progress()
	next_room_label.text = "%s · %d %%" % [GameState.room_data(n)["name"], int(floor(p * 100.0))]
	next_room_bar.value = p


## El rojo solo cuando falta (se usa más de lo que hay); si no, el color del recurso.
func _set_infra(key: String, used: float, cap: float, text: String) -> void:
	var label: Label = _infra_values[key]
	label.text = text
	var short := used > cap + 0.001
	label.add_theme_color_override("font_color", UI.COLOR_WARN if short else UI.COLOR_TEXT)
	var b: Array = _infra_bars[key]
	(b[0] as ProgressBar).value = 1.0 if short or cap <= 0.0 else used / cap
	(b[1] as StyleBoxFlat).bg_color = UI.COLOR_WARN if short else (b[2] as Color)


func _style_next_room() -> void:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.03, 0.09, 0.14, 0.9)
	sb.set_corner_radius_all(22)
	sb.content_margin_left = 18
	sb.content_margin_right = 18
	sb.content_margin_top = 4
	sb.content_margin_bottom = 6
	next_room_card.add_theme_stylebox_override("panel", sb)
	next_room_card.mouse_filter = Control.MOUSE_FILTER_STOP


## Avisos plegados en un icono con contador (en la línea fina de arriba). Al tocarlo se
## despliega el detalle (AlertLabel), con mensajes cortos.
func _build_alert_bar() -> void:
	var row: HBoxContainer = %Row2
	var btn := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.2, 0.07, 0.07, 0.85)
	sb.set_corner_radius_all(22)
	sb.content_margin_left = 12
	sb.content_margin_right = 14
	btn.add_theme_stylebox_override("panel", sb)
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var box := HBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	box.add_child(Icon.make("warning", UI.COLOR_WARN, 32.0))
	_alert_count = UI.label("", &"NumberLabel", UI.COLOR_WARN)
	_alert_count.add_theme_font_size_override("font_size", 26)
	_alert_count.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(_alert_count)
	btn.add_child(box)
	row.add_child(btn)
	_alert_bar = btn
	btn.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			set_alerts_expanded(not alerts_expanded))


func set_alerts_expanded(value: bool) -> void:
	alerts_expanded = value
	_refresh_alerts()


## Avisos: cuidados pendientes y recursos que faltan. El contador suma todo lo que pide atención.
func _refresh_alerts() -> void:
	var lines: Array[String] = []
	var count := 0
	var care := GameState.care_needed()
	var corals := int(care["corals"])
	var equip := int(care["equipment"])
	if corals > 0:
		lines.append("%d %s mimos. Tócalos y tu equipo se pone a ello." % [corals, "coral pide" if corals == 1 else "corales piden"])
	if equip > 0:
		lines.append("%d %s. Una visita del técnico y como nuevos." % [equip, "equipo chirría" if equip == 1 else "equipos chirrían"])
	count += corals + equip
	for res: String in RESOURCE_NAMES:
		var ratio := GameState.resource_ratio(res)
		if ratio > 1.0:
			var loss := int(round((1.0 - GameState.overload_multiplier(res)) * 100.0))
			if is_inf(ratio):
				lines.append("¡Sin %s! Pon algún equipo que la dé." % RESOURCE_NAMES[res].to_lower())
			else:
				lines.append("¡%s a tope! Todo rinde un %d %% menos." % [RESOURCE_NAMES[res], loss])
			count += 1
	alert_label.text = "\n".join(lines)
	_alert_count.text = str(count)
	_alert_bar.visible = not lines.is_empty()
	alert_label.visible = alerts_expanded and not lines.is_empty()


# --- Ajustes: calidad gráfica (ARTE.md §9) -----------------------------------------

## Marca el botón de la calidad actual (el resto, en secundario).
func _mark_quality(row: HBoxContainer) -> void:
	for i in row.get_child_count():
		var b := row.get_child(i) as Button
		var on: bool = Graphics.LEVELS[i] == Graphics.level()
		b.set_pressed_no_signal(on)
		b.theme_type_variation = &"" if on else &"SecondaryButton"


func _build_settings() -> void:
	var gear := Button.new()
	gear.flat = true
	gear.custom_minimum_size = Vector2(56, 56)
	gear.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var ic := Icon.make("gear", UI.COLOR_DIM, 40.0)
	ic.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	gear.add_child(ic)
	(%Row2 as HBoxContainer).add_child(gear)
	_settings = UI.card()
	_settings.visible = false
	_settings.set_anchors_preset(Control.PRESET_CENTER)
	_settings.anchor_left = 0.08
	_settings.anchor_right = 0.92
	_settings.anchor_top = 0.3
	_settings.anchor_bottom = 0.3
	_settings.grow_vertical = Control.GROW_DIRECTION_BOTH
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 20)
	_settings.add_child(box)
	box.add_child(UI.label("Ajustes", &"TitleLabel"))
	box.add_child(UI.label("Calidad gráfica", &"", UI.COLOR_ACCENT))
	box.add_child(UI.label("Más calidad: más peces, partículas, sombras y detalle de cerca. Si el móvil va justo, baja un punto.", &"DimLabel", UI.COLOR_DIM, true))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	for lvl: String in Graphics.LEVELS:
		var b := Button.new()
		b.text = str(Graphics.LABELS[lvl])
		b.toggle_mode = true
		b.button_pressed = Graphics.level() == lvl
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 96)
		if Graphics.level() != lvl:
			b.theme_type_variation = &"SecondaryButton"
		b.pressed.connect(func() -> void:
			Graphics.set_level(lvl)
			_mark_quality(row)
			quality_changed.emit())  # main.gd la aplica en vivo
		row.add_child(b)
	box.add_child(row)
	var close := UI.fixed_button("Cerrar", 260.0)
	close.theme_type_variation = &"SecondaryButton"
	close.pressed.connect(func() -> void: _settings.visible = false)
	box.add_child(close)
	add_child(_settings)
	gear.pressed.connect(func() -> void: _settings.visible = not _settings.visible)


## El panel ocupa el hueco entre la barra superior y la zona inferior.
func _fit_panel() -> void:
	panel.offset_top = top_bar.size.y + 12.0
	panel.offset_bottom = -bottom.size.y
	toast_label.offset_top = top_bar.size.y + 130.0
	toast_label.offset_bottom = toast_label.offset_top + 70.0
