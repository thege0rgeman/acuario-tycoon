extends Control
## HUD: recursos arriba (dinero/PC/★ y Atractivo/Electricidad/Agua/Luz), alertas,
## panel de pestañas abajo, barra de grupos, popup de información y avisos.

signal coral_selected(coral_id: String)
signal equipment_selected(type_id: String)
signal move_requested(equipment_index: int)
signal placement_cancelled

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const COLOR_WARN := UI.COLOR_WARN
const COLOR_GOOD := UI.COLOR_ACCENT
const TAB_TITLES := ["Construir", "Visitantes", "Mejoras", "Instalaciones"]
## Celdas de la segunda fila: [clave, título]. "attraction" es el Atractivo/s.
const INFRA_CELLS := [["attraction", "ATRACTIVO/s"], ["electricity", "ELECTRICIDAD"], ["water", "AGUA"], ["light", "LUZ"]]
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


func _ready() -> void:
	_build_infra_row()
	Events.money_changed.connect(_on_money_changed)
	Events.science_changed.connect(func(v: float) -> void: science_label.text = "PC " + UI.fmt(v))
	Events.popularity_changed.connect(func(v: float) -> void: popularity_label.text = "★ " + UI.fmt(v))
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
	science_label.text = "PC " + UI.fmt(GameState.science)
	popularity_label.text = "★ " + UI.fmt(GameState.popularity)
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
	panel.visible = true


func close_panel() -> void:
	current_tab = -1
	panel.visible = false
	for t in tabs:
		t.set_pressed_no_signal(false)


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
	money_label.text = "$ " + UI.fmt(v)


func _build_infra_row() -> void:
	for cell: Array in INFRA_CELLS:
		var box := VBoxContainer.new()
		box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		box.add_theme_constant_override("separation", 0)
		var caption := UI.label(str(cell[1]), &"DimLabel", UI.COLOR_DIM)
		caption.add_theme_font_size_override("font_size", 24)
		var value := UI.label("", &"")
		value.add_theme_font_size_override("font_size", 36)
		box.add_child(caption)
		box.add_child(value)
		infra_row.add_child(box)
		_infra_values[cell[0]] = value


func _refresh_infra() -> void:
	# Atractivo: reservado por grupos / total
	var cap := GameState.attraction_capacity()
	var used := GameState.attraction_used()
	_set_infra("attraction", used, cap)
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
	next_room_card.visible = n > 0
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


## Banner de alertas: cuidados pendientes y recursos por encima de su capacidad.
func _refresh_alerts() -> void:
	var lines: Array[String] = []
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
	for res: String in RESOURCE_NAMES:
		var ratio := GameState.resource_ratio(res)
		if ratio > 1.0:
			var loss := 1.0 - GameState.overload_multiplier(res)
			var pct := "sin capacidad" if is_inf(ratio) else "al %d %%" % int(round(ratio * 100.0))
			lines.append("%s %s · rinde -%d %%" % [RESOURCE_NAMES[res], pct, int(round(loss * 100.0))])
	alert_label.text = "\n".join(lines)
	alert_label.visible = not lines.is_empty()


## El panel ocupa el hueco entre la barra superior y la zona inferior.
func _fit_panel() -> void:
	panel.offset_top = top_bar.size.y + 12.0
	next_room_card.offset_top = top_bar.size.y + 16.0
	next_room_card.offset_bottom = next_room_card.offset_top + 90.0
	panel.offset_bottom = -bottom.size.y
	toast_label.offset_top = top_bar.size.y + 130.0
	toast_label.offset_bottom = toast_label.offset_top + 70.0
