extends VBoxContainer
## Pestaña INSTALACIONES, con dos sub-pestañas:
##   Equipos: Luz, Agua y Electricidad. "Colocar" emite `equipment_selected`.
##   Taller: empleados, contratar, Cámara de descompresión y mejoras (workshop_panel.gd).

signal equipment_selected(type_id: String)

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const WorkshopPanel = preload("res://scripts/ui/workshop_panel.gd")
const SECTIONS := [["light", "Luz"], ["water", "Calidad del agua"], ["electricity", "Electricidad"]]

var _buttons: Dictionary = {}  # type_id -> Button
var _equip_box: VBoxContainer
var _workshop: VBoxContainer
var _sub_tabs: Array[Button] = []


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 12)
	for i in 2:
		var b := Button.new()
		b.text = ["Equipos", "Taller"][i]
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		b.custom_minimum_size = Vector2(0, 100)
		b.pressed.connect(show_sub_tab.bind(i))
		tabs.add_child(b)
		_sub_tabs.append(b)
	add_child(tabs)
	_equip_box = VBoxContainer.new()
	_equip_box.add_theme_constant_override("separation", 20)
	add_child(_equip_box)
	_workshop = WorkshopPanel.new()
	_workshop.chamber_selected.connect(func() -> void: equipment_selected.emit("camara_descompresion"))
	add_child(_workshop)
	_build_equipment()
	show_sub_tab(0)
	Events.money_changed.connect(func(_v: float) -> void: _refresh())
	_refresh()


func show_sub_tab(index: int) -> void:
	_equip_box.visible = index == 0
	_workshop.visible = index == 1
	for i in _sub_tabs.size():
		_sub_tabs[i].set_pressed_no_signal(i == index)
		_sub_tabs[i].theme_type_variation = &"" if i == index else &"SecondaryButton"


func _build_equipment() -> void:
	var hint := UI.label("Los corales consumen Luz y Agua; focos y filtros consumen Electricidad. Si un recurso pasa de su capacidad, la producción baja.", &"DimLabel", UI.COLOR_DIM, true)
	_equip_box.add_child(hint)
	var settings := DataLoader.equipment_settings()
	for section: Array in SECTIONS:
		_equip_box.add_child(UI.label(str(section[1]), &"TitleLabel", UI.COLOR_ACCENT))
		for type_id: String in DataLoader.equipment_types():
			var data: Dictionary = DataLoader.equipment_types()[type_id]
			if data["resource"] == section[0]:
				_equip_box.add_child(_make_card(type_id, data, settings))


func _make_card(type_id: String, data: Dictionary, settings: Dictionary) -> Control:
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	card.add_child(row)
	row.add_child(UI.swatch(Color.from_string(str(data["color"]), Color.WHITE)))

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label(str(data["name"]), &"TitleLabel", UI.COLOR_TEXT, true))
	info.add_child(UI.label("Tier %d · capacidad +%s" % [int(data["tier"]), UI.fmt(float(data["capacity"]))], &"", UI.COLOR_ACCENT, true))
	var usage := ""
	match str(data["resource"]):
		"light":
			usage = "Gasta %s Elec. por unidad de Luz usada" % UI.fmt(float(settings.get("electricity_per_light", 0)))
		"water":
			usage = "Gasta %s Elec. por unidad de Agua usada" % UI.fmt(float(settings.get("electricity_per_water", 0)))
		_:
			usage = "Alimenta focos y filtros"
	info.add_child(UI.label(usage, &"DimLabel", UI.COLOR_DIM, true))
	row.add_child(info)

	var buy := VBoxContainer.new()
	buy.alignment = BoxContainer.ALIGNMENT_CENTER
	var price := UI.label("$ " + UI.fmt(float(data["price"])), &"TitleLabel", UI.COLOR_MONEY)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	buy.add_child(price)
	var button := UI.fixed_button("Colocar", 240.0)
	button.pressed.connect(func() -> void: equipment_selected.emit(type_id))
	buy.add_child(button)
	row.add_child(buy)
	_buttons[type_id] = button
	return card


func _refresh() -> void:
	for type_id: String in _buttons:
		var price := float(DataLoader.equipment_types()[type_id]["price"])
		(_buttons[type_id] as Button).disabled = not GameState.can_afford(price)
