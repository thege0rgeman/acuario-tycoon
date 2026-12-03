extends VBoxContainer
## Sección "Taller" de INSTALACIONES: plantilla (con estado, oxígeno y cola de tareas),
## contratar, Cámara de descompresión y mejoras del taller.

signal chamber_selected

const DataLoader = preload("res://scripts/core/data_loader.gd")
const StaffLogic = preload("res://scripts/core/staff_logic.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const Thumbnails = preload("res://scripts/ui/thumbnails.gd")
const CHAMBER_ID := "camara_descompresion"

var _staff_box: VBoxContainer
var _staff_title: Label
var _hire_box: VBoxContainer
var _upgrades_box: VBoxContainer
var _chamber_button: Button
var _live: Array = []  # [{id, state, oxygen, queue}] etiquetas que se actualizan en cada tick
var _money_buttons: Array = []  # [{button, price}] se activan según el dinero


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	_staff_title = UI.label("", &"TitleLabel", UI.COLOR_ACCENT)
	add_child(_staff_title)
	_staff_box = VBoxContainer.new()
	_staff_box.add_theme_constant_override("separation", 16)
	add_child(_staff_box)

	add_child(UI.label("Contratar", &"TitleLabel", UI.COLOR_ACCENT))
	add_child(UI.label("Contratar cuesta 30 veces el sueldo por minuto. Buzos y técnicos hacen el mantenimiento gratis cuando la salud baja del 70 %.", &"DimLabel", UI.COLOR_DIM, true))
	_hire_box = VBoxContainer.new()
	_hire_box.add_theme_constant_override("separation", 16)
	add_child(_hire_box)

	add_child(UI.label("Cámara de descompresión", &"TitleLabel", UI.COLOR_ACCENT))
	add_child(_chamber_card())

	add_child(UI.label("Mejoras del taller", &"TitleLabel", UI.COLOR_ACCENT))
	_upgrades_box = VBoxContainer.new()
	_upgrades_box.add_theme_constant_override("separation", 16)
	add_child(_upgrades_box)

	Events.staff_changed.connect(_rebuild)
	Events.workshop_changed.connect(_rebuild)
	Events.game_loaded.connect(_rebuild)
	Events.money_changed.connect(func(_v: float) -> void: _refresh_money())
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh_live())
	visibility_changed.connect(_refresh_live)
	_rebuild()


func _rebuild() -> void:
	_live.clear()
	_money_buttons.clear()
	for box in [_staff_box, _hire_box, _upgrades_box]:
		for child in (box as Node).get_children():
			child.queue_free()

	_staff_title.text = "Plantilla (%d) · sueldos %s $/min" % [GameState.staff.size(), UI.fmt(GameState.salaries_per_minute())]
	if GameState.staff.is_empty():
		_staff_box.add_child(UI.label("Aún no hay empleados.", &"DimLabel", UI.COLOR_DIM))
	for e: Dictionary in GameState.staff:
		_staff_box.add_child(_employee_card(e))

	for role_id: String in DataLoader.staff_roles():
		_hire_box.add_child(_role_section(role_id))

	for upgrade_id: String in DataLoader.workshop_upgrades():
		_upgrades_box.add_child(_upgrade_card(upgrade_id))
	_refresh_money()
	_refresh_live()


# --- Plantilla ------------------------------------------------------------------

## Retrato chibi del buzo de ese rol, sobre un círculo del color del rol.
func _portrait(role_id: String, side: float = 120.0) -> Control:
	var role: Dictionary = DataLoader.staff_roles()[role_id]
	var col := Color.from_string(str(role["color"]), Color.WHITE)
	var frame := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = col.darkened(0.55)
	sb.border_color = col
	sb.set_border_width_all(3)
	sb.set_corner_radius_all(int(side / 2.0))
	frame.add_theme_stylebox_override("panel", sb)
	frame.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(Thumbnails.rect(self, "staff", role_id, side))
	return frame


func _employee_card(e: Dictionary) -> Control:
	var role: Dictionary = DataLoader.staff_roles()[e["role"]]
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	card.add_child(row)
	row.add_child(_portrait(str(e["role"])))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label(str(e["name"]), &"TitleLabel", UI.COLOR_TEXT, true))
	info.add_child(UI.label("%s · %s · %s $/min" % [role["name"], _stars(int(e["rank"])), UI.fmt(StaffLogic.employee_salary(e))], &"", UI.COLOR_ACCENT, true))
	info.add_child(UI.label(_trait_text(str(e["trait"])), &"DimLabel", UI.COLOR_DIM, true))
	var state := UI.label("", &"")
	info.add_child(state)
	var oxygen := ProgressBar.new()
	oxygen.show_percentage = false
	oxygen.max_value = 1.0
	oxygen.step = 0.0
	oxygen.custom_minimum_size = Vector2(0, 20)
	info.add_child(oxygen)
	var queue := UI.label("", &"DimLabel", UI.COLOR_DIM, true)
	info.add_child(queue)
	row.add_child(info)
	var fire := UI.fixed_button("Despedir", 220.0)
	fire.theme_type_variation = &"SecondaryButton"
	fire.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	var id := int(e["id"])
	fire.pressed.connect(func() -> void: StaffLogic.fire(id))
	row.add_child(fire)
	_live.append({"id": e["id"], "state": state, "oxygen": oxygen, "queue": queue})
	return card


func _refresh_live() -> void:
	if not is_visible_in_tree():
		return
	for item: Dictionary in _live:
		var e := _employee(int(item["id"]))
		if e.is_empty():
			continue
		(item["state"] as Label).text = "%s · oxígeno %d %%" % [StaffLogic.STATE_NAMES.get(e["state"], e["state"]), int(round(float(e["oxygen"]) * 100.0))]
		(item["oxygen"] as ProgressBar).value = float(e["oxygen"])
		(item["queue"] as Label).text = queue_text(e)


## "Cola: Coral blando (ranura 1) → Foco LED" o lo que corresponda al rol.
static func queue_text(e: Dictionary) -> String:
	if "groups" in StaffLogic.targets(e):
		return "Da +%d %% al pago de los grupos mientras no descansa." % int(round(float(DataLoader.staff_roles()[e["role"]].get("group_payment_bonus", 0)) * 100.0))
	var queue: Array = e["queue"]
	if queue.is_empty():
		return "Cola de tareas: vacía"
	var names: Array[String] = []
	for t: Dictionary in queue:
		names.append(StaffLogic.task_name(t))
	return "Cola de tareas: " + " → ".join(names)


func _employee(id: int) -> Dictionary:
	for e: Dictionary in GameState.staff:
		if int(e["id"]) == id:
			return e
	return {}


# --- Contratar ------------------------------------------------------------------

func _role_section(role_id: String) -> Control:
	var role: Dictionary = DataLoader.staff_roles()[role_id]
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	var head := HBoxContainer.new()
	var title := UI.label(str(role["name"]), &"", Color.from_string(str(role["color"]), Color.WHITE), true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var refresh := UI.fixed_button("Renovar", 250.0)
	refresh.theme_type_variation = &"SecondaryButton"
	refresh.pressed.connect(func() -> void: StaffLogic.refresh_candidates(role_id))
	head.add_child(refresh)
	box.add_child(head)
	box.add_child(UI.label(str(role["description"]), &"DimLabel", UI.COLOR_DIM, true))
	for c: Dictionary in StaffLogic.get_candidates(role_id):
		box.add_child(_candidate_card(c))
	return box


func _candidate_card(c: Dictionary) -> Control:
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	card.add_child(row)
	row.add_child(_portrait(str(c["role"]), 96.0))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label("%s · %s" % [c["name"], _stars(int(c["rank"]))], &"", UI.COLOR_TEXT, true))
	info.add_child(UI.label(_trait_text(str(c["trait"])), &"DimLabel", UI.COLOR_DIM, true))
	info.add_child(UI.label("Sueldo %s $/min" % UI.fmt(StaffLogic.salary_for(str(c["role"]), int(c["rank"]), str(c["trait"]))), &"DimLabel", UI.COLOR_MONEY, true))
	row.add_child(info)
	var cost := StaffLogic.hire_cost(c)
	var buy := VBoxContainer.new()
	buy.alignment = BoxContainer.ALIGNMENT_CENTER
	var price := UI.label("$ " + UI.fmt(cost), &"", UI.COLOR_MONEY)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	buy.add_child(price)
	var button := UI.fixed_button("Contratar", 250.0)
	button.pressed.connect(func() -> void: StaffLogic.hire(c))
	buy.add_child(button)
	row.add_child(buy)
	_money_buttons.append({"button": button, "price": cost})
	return card


# --- Cámara y mejoras -----------------------------------------------------------

func _chamber_card() -> Control:
	var data: Dictionary = DataLoader.equipment_types()[CHAMBER_ID]
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 24)
	card.add_child(row)
	row.add_child(UI.swatch(Color.from_string(str(data["color"]), Color.WHITE), 90.0))
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var settings := DataLoader.staff_settings()
	info.add_child(UI.label(str(data["name"]), &"", UI.COLOR_TEXT, true))
	info.add_child(UI.label("Los empleados recuperan el oxígeno en %s min (sin Cámara, %s min donde estén)." % [UI.fmt(float(settings.get("rest_minutes_chamber", 2))), UI.fmt(float(settings.get("rest_minutes_no_chamber", 6)))], &"DimLabel", UI.COLOR_DIM, true))
	row.add_child(info)
	var buy := VBoxContainer.new()
	buy.alignment = BoxContainer.ALIGNMENT_CENTER
	var price := UI.label("$ " + UI.fmt(float(data["price"])), &"", UI.COLOR_MONEY)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	buy.add_child(price)
	_chamber_button = UI.fixed_button("Colocar", 250.0)
	_chamber_button.pressed.connect(func() -> void: chamber_selected.emit())
	buy.add_child(_chamber_button)
	row.add_child(buy)
	return card


func _upgrade_card(upgrade_id: String) -> Control:
	var u: Dictionary = DataLoader.workshop_upgrades()[upgrade_id]
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	card.add_child(row)
	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label(str(u["name"]), &"", UI.COLOR_TEXT, true))
	info.add_child(UI.label(str(u["description"]), &"DimLabel", UI.COLOR_DIM, true))
	info.add_child(UI.label("Rango %d / %d" % [GameState.workshop_rank(upgrade_id), int(u["max_rank"])], &"", UI.COLOR_ACCENT))
	row.add_child(info)
	var price := GameState.upgrade_price(upgrade_id)
	var buy := VBoxContainer.new()
	buy.alignment = BoxContainer.ALIGNMENT_CENTER
	if price >= 0.0:
		var price_label := UI.label("$ " + UI.fmt(price), &"", UI.COLOR_MONEY)
		price_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		buy.add_child(price_label)
	var button := UI.fixed_button("Máximo" if price < 0.0 else "Mejorar", 250.0)
	button.pressed.connect(func() -> void: GameState.buy_upgrade(upgrade_id))
	buy.add_child(button)
	row.add_child(buy)
	if price < 0.0:
		button.disabled = true
	else:
		_money_buttons.append({"button": button, "price": price})
	return card


func _refresh_money() -> void:
	for item: Dictionary in _money_buttons:
		var b: Button = item["button"]
		if is_instance_valid(b):
			b.disabled = not GameState.can_afford(float(item["price"]))
	if _chamber_button:
		_chamber_button.disabled = not GameState.can_afford(float(DataLoader.equipment_types()[CHAMBER_ID]["price"]))


static func _stars(rank: int) -> String:
	return "★".repeat(rank) + "☆".repeat(5 - rank)


static func _trait_text(trait_id: String) -> String:
	var tr: Dictionary = DataLoader.staff_traits().get(trait_id, {})
	if tr.is_empty():
		return "Sin rasgo"
	return "%s: %s" % [tr["name"], tr["description"]]
