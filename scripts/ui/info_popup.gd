extends PanelContainer
## Ventana con el estado de un coral o un equipo: salud, producción, consumo
## y botones Mantenimiento / Mover / Reciclar o Vender / Cerrar. Se actualiza en cada tick.

signal move_requested(equipment_index: int)

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const StaffLogic = preload("res://scripts/core/staff_logic.gd")
const WorkshopPanel = preload("res://scripts/ui/workshop_panel.gd")
const RESOURCE_NAMES := {"light": "Luz", "water": "Agua", "electricity": "Electricidad"}

var _kind: String = ""  # "coral" | "equipment" | "employee" | ""
var _reef: int = -1
var _slot: int = -1
var _index: int = -1

var _title: Label
var _health_label: Label
var _health_bar: ProgressBar
var _details: Label
var _maintain: Button
var _move: Button
var _remove: Button  # Reciclar (coral) o Vender (equipo)
var _star: Button    # Mejorar estrella (coral, PROPUESTA §19)


func _ready() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 18)
	add_child(box)
	_title = UI.label("", &"TitleLabel")
	box.add_child(_title)
	_health_label = UI.label("", &"")
	box.add_child(_health_label)
	_health_bar = ProgressBar.new()
	_health_bar.show_percentage = false
	_health_bar.custom_minimum_size = Vector2(0, 30)
	_health_bar.max_value = 1.0
	_health_bar.step = 0.0
	box.add_child(_health_bar)
	_details = UI.label("", &"DimLabel", UI.COLOR_DIM, true)
	box.add_child(_details)

	_maintain = Button.new()
	_maintain.custom_minimum_size = Vector2(0, 110)
	_maintain.pressed.connect(_on_maintain)
	box.add_child(_maintain)
	_star = Button.new()
	_star.custom_minimum_size = Vector2(0, 110)
	_star.pressed.connect(func() -> void:
		if GameState.upgrade_coral_star(_reef, _slot):
			_refresh())
	box.add_child(_star)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 16)
	_move = _secondary("Mover")
	_move.pressed.connect(func() -> void:
		var i := _index
		close()
		move_requested.emit(i))
	_remove = _secondary("")
	_remove.pressed.connect(_on_remove)
	var close_button := _secondary("Cerrar")
	close_button.pressed.connect(close)
	buttons.add_child(_move)
	buttons.add_child(_remove)
	buttons.add_child(close_button)
	box.add_child(buttons)

	Events.sim_tick.connect(func(_dt: float) -> void: _refresh())
	Events.maintenance_done.connect(_refresh)
	Events.equipment_changed.connect(_refresh)
	visible = false


func show_coral(reef_index: int, slot_index: int) -> void:
	_kind = "coral"
	_reef = reef_index
	_slot = slot_index
	_slide_in()
	_refresh()


func show_equipment(index: int) -> void:
	_kind = "equipment"
	_index = index
	_slide_in()
	_refresh()


func show_employee(employee_id: int) -> void:
	_kind = "employee"
	_index = employee_id
	_slide_in()
	_refresh()


## Entra deslizando desde abajo (0,25 s, ARTE.md §7) si estaba cerrado.
func _slide_in() -> void:
	if visible:
		return
	visible = true
	var y := position.y
	position.y = y + 90.0
	modulate.a = 0.0
	var tw := create_tween().set_parallel(true)
	tw.tween_property(self, "position:y", y, 0.25).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(self, "modulate:a", 1.0, 0.2)


func close() -> void:
	_kind = ""
	visible = false


func _secondary(text: String) -> Button:
	var b := Button.new()
	b.text = text
	b.theme_type_variation = &"SecondaryButton"
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.custom_minimum_size = Vector2(0, 110)
	b.clip_text = true
	return b


func _on_remove() -> void:
	if _kind == "coral":
		GameState.recycle_coral(_reef, _slot)
	elif _kind == "equipment":
		GameState.sell_equipment(_index)
	close()


func _on_maintain() -> void:
	var ok := GameState.maintain_coral(_reef, _slot) if _kind == "coral" else GameState.maintain_equipment(_index)
	if ok:
		_refresh()


func _refresh() -> void:
	if not visible:
		return
	if _kind == "coral":
		_refresh_coral()
	elif _kind == "equipment":
		_refresh_equipment()
	elif _kind == "employee":
		_refresh_employee()


func _refresh_employee() -> void:
	var e := {}
	for x: Dictionary in GameState.staff:
		if int(x["id"]) == _index:
			e = x
	if e.is_empty():
		close()
		return
	var role: Dictionary = DataLoader.staff_roles()[e["role"]]
	_title.text = str(e["name"])
	_move.visible = false
	_maintain.visible = false
	_remove.visible = false
	_star.visible = false
	var oxygen := float(e["oxygen"])
	_set_health(maxf(oxygen, 0.0), "Oxígeno %d %% · %s" % [int(round(oxygen * 100.0)), StaffLogic.STATE_NAMES.get(e["state"], e["state"])])
	_details.text = "%s · %s · %s $/min
%s
%s" % [
		role["name"], WorkshopPanel._stars(int(e["rank"])), UI.fmt(StaffLogic.employee_salary(e)),
		WorkshopPanel._trait_text(str(e["trait"])), WorkshopPanel.queue_text(e),
	]


func _refresh_coral() -> void:
	var slot := GameState.get_slot(_reef, _slot)
	if slot.is_empty():
		close()
		return
	var coral: Dictionary = DataLoader.corals()[slot["coral"]]
	var stars := GameState.coral_stars(slot)
	_title.text = "%s %s" % [coral["name"], "★".repeat(stars) + "☆".repeat(GameState.max_coral_stars() - stars)]
	_refresh_star()
	_move.visible = false
	_maintain.visible = true
	_remove.visible = true
	_remove.text = "Reciclar +$ %s" % UI.fmt(GameState.coral_recycle_refund(_reef, _slot))
	if not GameState.is_built(slot):
		_set_health(1.0, "En construcción: faltan %s" % UI.fmt_time(float(slot["build_left"])))
		_details.text = "Cuando termine dará %s Atractivo/s." % UI.fmt(float(coral["attraction_per_second"]))
		_set_maintain(0.0, false)
		return
	var health := float(slot["health"])
	_set_health(health, "Salud %d %%" % int(round(health * 100.0)))
	var base := float(coral["attraction_per_second"]) * GameState.star_multiplier(slot)
	var real := GameState.coral_attraction(slot)
	_details.text = "Atractivo %s/s de %s (%d %%)\nConsume Luz %s · Agua %s\nMantenimiento %s/min" % [
		UI.fmt(real), UI.fmt(base), int(round(real / base * 100.0)) if base > 0.0 else 0,
		UI.fmt(float(coral.get("light", 0)) * GameState.health_output(health)), UI.fmt(float(coral.get("water", 0)) * GameState.health_output(health)),
		UI.fmt(GameState.slot_upkeep_per_minute(slot)),
	]
	_set_maintain(GameState.coral_maintenance_cost(_reef, _slot), health < 1.0)


## Botón de estrella: +20 % de Atractivo por estrella (hasta 5).
func _refresh_star() -> void:
	var slot := GameState.get_slot(_reef, _slot)
	var price := GameState.coral_star_price(_reef, _slot)
	_star.visible = true
	if price < 0.0:
		_star.text = "Estrellas al máximo"
		_star.disabled = true
		return
	var bonus := float(DataLoader.coral_stars().get("attraction_bonus", 0.0))
	_star.text = "★%d: +%d %% Atractivo · $ %s" % [GameState.coral_stars(slot) + 1, int(round(bonus * 100.0)), UI.fmt(price)]
	_star.disabled = not GameState.can_afford(price)


func _refresh_equipment() -> void:
	if _index < 0 or _index >= GameState.equipment.size():
		close()
		return
	var e: Dictionary = GameState.equipment[_index]
	var data := GameState.equipment_data(_index)
	_title.text = str(data["name"])
	_star.visible = false
	_move.visible = true
	_maintain.visible = true
	_remove.visible = true
	_remove.text = "Vender +$ %s" % UI.fmt(GameState.equipment_sell_refund(_index))
	if data["resource"] == "rest":
		_set_health(1.0, "No se degrada")
		_details.text = "Aquí descansan los empleados para recuperar el oxígeno.
Mover es gratis."
		_set_maintain(0.0, false)
		return
	var health := float(e["health"])
	_set_health(health, "Salud %d %%" % int(round(health * 100.0)))
	var resource := str(data["resource"])
	var output := GameState.health_output(health)
	var text := "Aporta %s %s (rinde %d %%)" % [RESOURCE_NAMES.get(resource, resource), UI.fmt(float(data["capacity"]) * output), int(round(output * 100.0))]
	var settings := DataLoader.equipment_settings()
	if resource == "light":
		text += "\nConsume %s de Electricidad por unidad de Luz usada" % UI.fmt(float(settings.get("electricity_per_light", 0)))
	elif resource == "water":
		text += "\nConsume %s de Electricidad por unidad de Agua usada" % UI.fmt(float(settings.get("electricity_per_water", 0)))
	text += "\nMover es gratis."
	_details.text = text
	_set_maintain(GameState.equipment_maintenance_cost(_index), health < 1.0)


func _set_health(health: float, text: String) -> void:
	_health_label.text = text
	_health_bar.value = health
	var color := UI.COLOR_ACCENT if not GameState.needs_care(health) else UI.COLOR_WARN
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(12)
	_health_bar.add_theme_stylebox_override("fill", fill)
	_health_label.add_theme_color_override("font_color", color)


func _set_maintain(cost: float, needed: bool) -> void:
	_maintain.text = "Mantenimiento $ %s" % UI.fmt(cost) if needed else "Sano"
	_maintain.disabled = not needed or not GameState.can_afford(cost)
