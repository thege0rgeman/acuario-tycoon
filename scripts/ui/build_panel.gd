extends VBoxContainer
## Pestaña CONSTRUIR: lista de corales. Al pulsar "Colocar" se emite `coral_selected`.

signal coral_selected(coral_id: String)

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")

var _buttons: Dictionary = {}  # coral_id -> Button
var _locks: Dictionary = {}  # coral_id -> Label "Requiere sala N"


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	for coral_id: String in DataLoader.corals():
		add_child(_make_card(coral_id, DataLoader.corals()[coral_id]))
	Events.money_changed.connect(func(_v: float) -> void: _refresh())
	Events.room_opened.connect(func(_n: int) -> void: _refresh())
	Events.game_loaded.connect(_refresh)
	_refresh()


func _make_card(coral_id: String, coral: Dictionary) -> Control:
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	card.add_child(row)

	row.add_child(UI.swatch(Color.from_string(str(coral["color"]), Color.WHITE)))

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label(str(coral["name"]), &"TitleLabel", UI.COLOR_TEXT, true))
	info.add_child(UI.label("Tier %d · +%s Atractivo/s" % [int(coral["tier"]), UI.fmt(float(coral["attraction_per_second"]))], &"", UI.COLOR_ACCENT, true))
	var ticket := float(coral["attraction_per_second"]) * GameState.econ("R") * GameState.econ("ticket_ratio")
	info.add_child(UI.label("Taquilla hasta +$ %s/min" % UI.fmt(ticket), &"", UI.COLOR_MONEY, true))
	info.add_child(UI.label("Construcción %s · Mant. %s/min" % [UI.fmt_time(float(coral["build_seconds"])), UI.fmt(GameState.coral_upkeep_per_minute(coral_id))], &"DimLabel", UI.COLOR_DIM, true))
	var lock := UI.label(UI.room_lock_text(int(coral.get("unlock_room", 1))), &"DimLabel", UI.COLOR_WARN, true)
	info.add_child(lock)
	_locks[coral_id] = lock
	row.add_child(info)

	var buy := VBoxContainer.new()
	buy.alignment = BoxContainer.ALIGNMENT_CENTER
	var price := UI.label("$ " + UI.fmt(float(coral["price"])), &"TitleLabel", UI.COLOR_MONEY)
	price.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	buy.add_child(price)
	var button := UI.fixed_button("Colocar", 240.0)
	button.pressed.connect(func() -> void: coral_selected.emit(coral_id))
	buy.add_child(button)
	row.add_child(buy)
	_buttons[coral_id] = button
	return card


func _refresh() -> void:
	for coral_id: String in _buttons:
		var coral: Dictionary = DataLoader.corals()[coral_id]
		var unlocked := GameState.is_unlocked(coral)
		(_buttons[coral_id] as Button).disabled = not unlocked or not GameState.can_afford(float(coral["price"]))
		(_locks[coral_id] as Label).visible = not unlocked
