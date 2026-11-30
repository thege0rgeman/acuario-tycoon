extends Control
## HUD: recursos arriba, panel de pestañas abajo, barra de grupos y avisos.

signal coral_selected(coral_id: String)
signal placement_cancelled

const UI = preload("res://scripts/ui/ui_kit.gd")
const COLOR_WARN := UI.COLOR_WARN
const COLOR_GOOD := UI.COLOR_ACCENT
const TAB_TITLES := ["Construir", "Visitantes", "Mejoras", "Instalaciones"]

@onready var money_label: Label = %MoneyLabel
@onready var science_label: Label = %ScienceLabel
@onready var popularity_label: Label = %PopularityLabel
@onready var attraction_label: Label = %AttractionLabel
@onready var net_label: Label = %NetLabel
@onready var top_bar: Control = %TopBar
@onready var panel: Control = %Panel
@onready var panel_title: Label = %PanelTitle
@onready var pages: Array[Control] = [%BuildPage, %VisitorsPage, %UpgradesPage, %FacilitiesPage]
@onready var tabs: Array[Button] = [%BuildTab, %VisitorsTab, %UpgradesTab, %FacilitiesTab]
@onready var bottom: Control = %Bottom
@onready var placement_banner: Control = %PlacementBanner
@onready var placement_label: Label = %PlacementLabel
@onready var toast_label: Label = %Toast

var current_tab: int = -1
var _toast_tween: Tween


func _ready() -> void:
	Events.money_changed.connect(_on_money_changed)
	Events.science_changed.connect(func(v: float) -> void: science_label.text = "PC " + UI.fmt(v))
	Events.popularity_changed.connect(func(v: float) -> void: popularity_label.text = "★ " + UI.fmt(v))
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh_infra())
	Events.group_finished.connect(func(_id: String, payment: float) -> void: toast("Visita terminada: +$ " + UI.fmt(payment), COLOR_GOOD))
	_on_money_changed(GameState.money)
	science_label.text = "PC " + UI.fmt(GameState.science)
	popularity_label.text = "★ " + UI.fmt(GameState.popularity)
	_refresh_infra()

	for i in tabs.size():
		tabs[i].pressed.connect(_on_tab_pressed.bind(i))
	%BuildPage.coral_selected.connect(_on_coral_selected)
	%CancelButton.pressed.connect(func() -> void: placement_cancelled.emit())
	top_bar.resized.connect(_fit_panel)
	bottom.resized.connect(_fit_panel)
	close_panel()
	hide_placement()
	_fit_panel.call_deferred()


func open_tab(index: int) -> void:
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
	placement_label.text = text
	placement_banner.visible = true


func hide_placement() -> void:
	placement_banner.visible = false


## Mensaje breve en pantalla que se desvanece solo.
func toast(text: String, color: Color = UI.COLOR_TEXT) -> void:
	toast_label.text = text
	toast_label.add_theme_color_override("font_color", color)
	toast_label.modulate.a = 1.0
	toast_label.visible = true
	if _toast_tween:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(toast_label, "modulate:a", 0.0, 0.6)


func _on_tab_pressed(index: int) -> void:
	if placement_banner.visible:
		placement_cancelled.emit()  # abrir una pestaña sale del modo colocar
	if current_tab == index:
		close_panel()
	else:
		open_tab(index)


func _on_coral_selected(coral_id: String) -> void:
	close_panel()
	coral_selected.emit(coral_id)


func _on_money_changed(v: float) -> void:
	money_label.text = "$ " + UI.fmt(v)
	money_label.add_theme_color_override("font_color", UI.COLOR_WARN if v < 0.0 else UI.COLOR_MONEY)


func _refresh_infra() -> void:
	var cap := GameState.attraction_capacity()
	var used := GameState.attraction_used()
	attraction_label.text = "Atractivo %s / %s /s" % [UI.fmt(used), UI.fmt(cap)]
	attraction_label.add_theme_color_override("font_color", UI.COLOR_WARN if used > cap else UI.COLOR_ACCENT)
	var net := GameState.net_per_minute()
	net_label.text = "%s%s/min" % ["+" if net >= 0.0 else "-", UI.fmt(absf(net))]
	net_label.add_theme_color_override("font_color", UI.COLOR_POSITIVE if net >= 0.0 else UI.COLOR_WARN)


## El panel ocupa el hueco entre la barra superior y la zona inferior.
func _fit_panel() -> void:
	panel.offset_top = top_bar.size.y + 12.0
	panel.offset_bottom = -bottom.size.y
