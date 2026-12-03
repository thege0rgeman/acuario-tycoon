extends Control
## HUD: recursos arriba (dinero/PC/★ y Atractivo/Electricidad/Agua/Luz), alertas,
## panel de pestañas abajo, barra de grupos, popup de información y avisos.

signal coral_selected(coral_id: String)
signal equipment_selected(type_id: String)
signal move_requested(equipment_index: int)
signal placement_cancelled

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const Icon = preload("res://scripts/ui/icon.gd")
## Icono y color de cada celda de recursos.
const INFRA_ICONS := {"attraction": ["attraction", Color("#3fe0c5")], "electricity": ["electricity", Color("#ffd23f")],
	"water": ["water", Color("#4fa8ff")], "light": ["light", Color("#ffc857")]}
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
var _infra_values: Dictionary = {}  # clave -> Label con "usado / total"
var _attraction_groups: Label       # "18 en grupos", pequeño bajo el Atractivo/s
var _shown: Dictionary = {}         # Label -> valor que se está mostrando (números que suben)
var _number_tweens: Dictionary = {} # Label -> Tween
var _alert_bar: HBoxContainer       # aviso de una línea; al tocarlo se despliega AlertLabel
var _alert_summary: Label
var _alert_chevron: Label
var alerts_expanded := false


func _ready() -> void:
	_build_infra_row()
	_build_alert_bar()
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
	Events.group_finished.connect(func(_id: String, payment: float) -> void: toast("Visita terminada: +$ " + UI.fmt(payment), COLOR_GOOD))
	Events.room_opened.connect(func(n: int) -> void:
		var room := GameState.room_data(n)
		toast("¡Sala abierta: %s!
%s" % [room["name"], room.get("unlocks_text", "")], COLOR_GOOD, 3.5))
	Events.stage_changed.connect(func(_old: int, new_stage: int) -> void:
		if not GameState.staff.is_empty() and not DataLoader.staff_settings().has("salary_income_share"):
			toast("Etapa %d: los sueldos suben a %s $/min" % [new_stage, UI.fmt(GameState.salaries_per_minute())], UI.COLOR_MONEY, 4.0))
	Events.workshop_unlocked.connect(func() -> void: toast("¡Nuevo: Taller! (INSTALACIONES)", COLOR_GOOD, 3.5))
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
	next_room_card.visible = false  # no se transparenta detrás del panel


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
	_add_icon(money_label, "money", UI.COLOR_MONEY, 56.0)
	_add_icon(science_label, "science", UI.COLOR_SCIENCE, 52.0)
	_add_icon(popularity_label, "popularity", UI.COLOR_ACCENT, 52.0)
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


func _build_infra_row() -> void:
	for cell: Array in INFRA_CELLS:
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 0)
		var caption := UI.label(str(cell[1]), &"DimLabel", UI.COLOR_DIM)
		caption.add_theme_font_size_override("font_size", 24)
		var value := UI.label("", &"NumberLabel")
		value.add_theme_font_size_override("font_size", 36)
		var head := HBoxContainer.new()
		head.mouse_filter = Control.MOUSE_FILTER_IGNORE
		head.add_theme_constant_override("separation", 6)
		var ic: Array = INFRA_ICONS[cell[0]]
		head.add_child(Icon.make(str(ic[0]), ic[1], 28.0))
		head.add_child(caption)
		box.add_child(head)
		box.add_child(value)
		if cell[0] == "attraction":
			value.add_theme_font_size_override("font_size", 40)
			_attraction_groups = UI.label("", &"DimLabel", UI.COLOR_DIM)
			_attraction_groups.add_theme_font_size_override("font_size", 22)
			box.add_child(_attraction_groups)
		else:
			value.add_theme_font_size_override("font_size", 32)
		infra_row.add_child(box)
		_infra_values[cell[0]] = value


func _refresh_infra() -> void:
	# Atractivo: total grande ("2,3 K/s") y lo reservado por grupos pequeño debajo
	var cap := GameState.attraction_capacity()
	var used := GameState.attraction_used()
	var att_label: Label = _infra_values["attraction"]
	att_label.text = "%s/s" % UI.fmt(cap)
	att_label.add_theme_color_override("font_color", UI.COLOR_WARN if used > cap + 0.001 else UI.COLOR_ACCENT)
	_attraction_groups.text = "%s en grupos" % UI.fmt(used)
	for res: String in RESOURCE_NAMES:
		_set_infra(res, GameState.resource_used(res), GameState.resource_capacity(res))

	var net := GameState.net_per_minute()
	net_label.text = "%s%s/min" % ["+" if net >= 0.0 else "-", UI.fmt(absf(net))]
	net_label.add_theme_color_override("font_color", UI.COLOR_POSITIVE if net >= 0.0 else UI.COLOR_WARN)
	_refresh_alerts()
	_refresh_next_room()


## Tarjeta "Siguiente sala: X · 63 %" (arriba a la izquierda).
func _refresh_next_room() -> void:
	var n := GameState.next_room()
	next_room_card.visible = n > 0 and not panel.visible
	if n < 0:
		return
	var p := GameState.next_room_progress()
	next_room_label.text = "Siguiente sala: %s · %d %%" % [GameState.room_data(n)["name"], int(floor(p * 100.0))]
	next_room_bar.value = p


func _set_infra(key: String, used: float, cap: float) -> void:
	var label: Label = _infra_values[key]
	label.text = "%s/%s" % [UI.fmt(used), UI.fmt(cap)]
	var color := UI.COLOR_ACCENT
	if used > cap + 0.001:
		color = UI.COLOR_WARN
	elif cap > 0.0 and used / cap >= 0.9:
		color = UI.COLOR_MONEY
	label.add_theme_color_override("font_color", color)


## Aviso de una línea con icono: "13 necesitan cuidados · 2 recursos al límite   Revisar ▾".
## Al tocarlo se despliega el detalle (AlertLabel).
func _build_alert_bar() -> void:
	_alert_bar = HBoxContainer.new()
	_alert_bar.mouse_filter = Control.MOUSE_FILTER_STOP
	_alert_bar.add_theme_constant_override("separation", 12)
	_alert_bar.add_child(Icon.make("warning", UI.COLOR_WARN, 38.0))
	_alert_summary = UI.label("", &"", UI.COLOR_WARN)
	_alert_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_alert_summary.clip_text = true
	_alert_summary.add_theme_font_size_override("font_size", 32)
	_alert_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_chevron = UI.label("Revisar ▾", &"", UI.COLOR_ACCENT)
	_alert_chevron.add_theme_font_size_override("font_size", 30)
	_alert_chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_alert_bar.add_child(_alert_summary)
	_alert_bar.add_child(_alert_chevron)
	_alert_bar.visible = false
	var parent := alert_label.get_parent()
	parent.add_child(_alert_bar)
	parent.move_child(_alert_bar, alert_label.get_index())
	_alert_bar.gui_input.connect(func(ev: InputEvent) -> void:
		if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
			set_alerts_expanded(not alerts_expanded))


func set_alerts_expanded(value: bool) -> void:
	alerts_expanded = value
	_alert_chevron.text = "Cerrar ▴" if value else "Revisar ▾"
	_refresh_alerts()


## Alertas: cuidados pendientes y recursos por encima de su capacidad (resumen + detalle).
func _refresh_alerts() -> void:
	var lines: Array[String] = []
	var short: Array[String] = []
	var over := 0
	var care := GameState.care_needed()
	var corals := int(care["corals"])
	var equip := int(care["equipment"])
	if corals + equip > 0:
		var parts: Array[String] = []
		if corals > 0:
			parts.append("%d %s" % [corals, "coral" if corals == 1 else "corales"])
		if equip > 0:
			parts.append("%d %s" % [equip, "equipo" if equip == 1 else "equipos"])
		lines.append("%s %s cuidados (tócalos)" % [" y ".join(parts), "necesita" if corals + equip == 1 else "necesitan"])
		short.append("%d %s cuidados" % [corals + equip, "necesita" if corals + equip == 1 else "necesitan"])
	for res: String in RESOURCE_NAMES:
		var ratio := GameState.resource_ratio(res)
		if ratio > 1.0:
			var loss := 1.0 - GameState.overload_multiplier(res)
			var pct := "sin capacidad" if is_inf(ratio) else "al %d %%" % int(round(ratio * 100.0))
			lines.append("%s %s · rinde -%d %%" % [RESOURCE_NAMES[res], pct, int(round(loss * 100.0))])
			over += 1
	if over == 1:
		short.append("1 recurso al límite")
	elif over > 1:
		short.append("%d recursos al límite" % over)
	alert_label.text = "\n".join(lines)
	_alert_summary.text = " · ".join(short)
	_alert_bar.visible = not lines.is_empty()
	alert_label.visible = alerts_expanded and not lines.is_empty()


## El panel ocupa el hueco entre la barra superior y la zona inferior.
func _fit_panel() -> void:
	panel.offset_top = top_bar.size.y + 12.0
	next_room_card.offset_top = top_bar.size.y + 16.0
	next_room_card.offset_bottom = next_room_card.offset_top + 90.0
	panel.offset_bottom = -bottom.size.y
	toast_label.offset_top = top_bar.size.y + 130.0
	toast_label.offset_bottom = toast_label.offset_top + 70.0
