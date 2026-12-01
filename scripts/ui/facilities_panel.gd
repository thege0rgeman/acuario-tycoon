extends VBoxContainer
## Pestaña INSTALACIONES, con dos sub-pestañas:
##   Equipos: Luz, Agua y Electricidad. "Colocar" emite `equipment_selected`.
##   Taller: empleados, contratar, Cámara de descompresión y mejoras (workshop_panel.gd).
##     Oculto hasta GameState.workshop_unlocked; muestra "¡Nuevo!" hasta que se abre.
##   Departamentos: las 15 salas (rooms_panel.gd).

signal equipment_selected(type_id: String)

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const Thumbnails = preload("res://scripts/ui/thumbnails.gd")
const WorkshopPanel = preload("res://scripts/ui/workshop_panel.gd")
const RoomsPanel = preload("res://scripts/ui/rooms_panel.gd")
const SUB_TABS := ["Equipos", "Taller", "Departamentos"]
const SECTIONS := [["light", "Luz"], ["water", "Calidad del agua"], ["electricity", "Electricidad"]]

var _buttons: Dictionary = {}  # type_id -> Button
var _locks: Dictionary = {}  # type_id -> Label
var _rooms: VBoxContainer
var _platforms_label: Label
var _equip_box: VBoxContainer
var _workshop: VBoxContainer
var _sub_tabs: Array[Button] = []


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 12)
	for i in SUB_TABS.size():
		var b := Button.new()
		b.text = SUB_TABS[i]
		b.toggle_mode = true
		b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		# Ancho según el texto: "Departamentos" cabe entero
		b.size_flags_stretch_ratio = maxf(1.0, str(SUB_TABS[i]).length() / 8.0)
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
	_rooms = RoomsPanel.new()
	add_child(_rooms)
	_build_equipment()
	show_sub_tab(0)
	Events.money_changed.connect(func(_v: float) -> void: _refresh())
	Events.room_opened.connect(func(_n: int) -> void: _refresh())
	Events.equipment_changed.connect(_refresh)
	Events.workshop_unlocked.connect(_refresh_tabs)
	Events.game_loaded.connect(_refresh_tabs)
	_refresh()
	_refresh_tabs()


func show_sub_tab(index: int) -> void:
	_equip_box.visible = index == 0
	_workshop.visible = index == 1
	_rooms.visible = index == 2
	if index == 1:
		GameState.workshop_seen = true
	for i in _sub_tabs.size():
		_sub_tabs[i].set_pressed_no_signal(i == index)
		_sub_tabs[i].theme_type_variation = &"" if i == index else &"SecondaryButton"
	_refresh_tabs()


## El Taller no aparece hasta que se desbloquea; mientras no se ha visto, lleva "¡Nuevo!".
func _refresh_tabs() -> void:
	_sub_tabs[1].visible = GameState.workshop_unlocked
	_sub_tabs[1].text = "Taller" if GameState.workshop_seen else "¡Nuevo! Taller"
	if not GameState.workshop_unlocked and _workshop.visible:
		show_sub_tab(0)


func _build_equipment() -> void:
	var hint := UI.label("Los corales consumen Luz y Agua; focos y filtros consumen Electricidad. Si un recurso pasa de su capacidad, la producción baja.", &"DimLabel", UI.COLOR_DIM, true)
	_equip_box.add_child(hint)
	_platforms_label = UI.label("", &"", UI.COLOR_ACCENT, true)
	_equip_box.add_child(_platforms_label)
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
	row.add_child(Thumbnails.rect(self, "equipment", type_id, 120.0))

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
	var lock := UI.label(UI.room_lock_text(int(data.get("unlock_room", 1))), &"DimLabel", UI.COLOR_WARN, true)
	info.add_child(lock)
	_locks[type_id] = lock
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
		var data: Dictionary = DataLoader.equipment_types()[type_id]
		var unlocked := GameState.is_unlocked(data)
		var reason := GameState.equipment_lock_reason(type_id)
		(_buttons[type_id] as Button).disabled = reason != ""
		var lock: Label = _locks[type_id]
		lock.visible = not unlocked or reason == "Sin plataformas libres"
		lock.text = UI.room_lock_text(int(data.get("unlock_room", 1))) if not unlocked else "Sin plataformas libres: vende un equipo para poner uno mejor"
	var full := GameState.platforms_used() >= GameState.equipment_platforms()
	_platforms_label.text = "Plataformas de equipos: %d / %d%s" % [GameState.platforms_used(), GameState.equipment_platforms(), " · llenas: vende (50 %) y pon equipos de tier superior" if full else ""]
	_platforms_label.add_theme_color_override("font_color", UI.COLOR_WARN if full else UI.COLOR_ACCENT)
