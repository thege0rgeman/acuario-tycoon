extends VBoxContainer
## Pestaña CONSTRUIR: lista de corales. Al pulsar "Colocar" se emite `coral_selected`.

signal coral_selected(coral_id: String)

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")
const Thumbnails = preload("res://scripts/ui/thumbnails.gd")

var _buttons: Dictionary = {}  # coral_id -> Button
var _locks: Dictionary = {}  # coral_id -> Label "Requiere sala N"
var _reef_box: VBoxContainer
var _reef_rows: Array = []  # [{reef, label, button}]


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	add_child(UI.label("Corales", &"TitleLabel", UI.COLOR_ACCENT))
	for coral_id: String in DataLoader.corals():
		add_child(_make_card(coral_id, DataLoader.corals()[coral_id]))
	add_child(UI.label("Arrecifes", &"TitleLabel", UI.COLOR_ACCENT))
	add_child(UI.label("Mejorar un arrecife añade ranuras: nivel 1 = 4, nivel 2 = 6, nivel 3 = 8, nivel 4 = 10. El precio sube con la etapa.", &"DimLabel", UI.COLOR_DIM, true))
	_reef_box = VBoxContainer.new()
	_reef_box.add_theme_constant_override("separation", 12)
	add_child(_reef_box)
	Events.money_changed.connect(func(_v: float) -> void: _refresh())
	Events.room_opened.connect(func(_n: int) -> void: _rebuild_reefs())
	Events.reef_changed.connect(func(_r: int) -> void: _rebuild_reefs())
	Events.game_loaded.connect(_rebuild_reefs)
	_rebuild_reefs()


func _rebuild_reefs() -> void:
	for child in _reef_box.get_children():
		child.queue_free()
	_reef_rows.clear()
	for r in GameState.reefs.size():
		var card := UI.card()
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 20)
		card.add_child(row)
		var label := UI.label("", &"", UI.COLOR_TEXT, true)
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(label)
		var button := UI.fixed_button("Mejorar", 300.0)
		button.pressed.connect(func() -> void: GameState.upgrade_reef(r))
		row.add_child(button)
		_reef_box.add_child(card)
		_reef_rows.append({"reef": r, "label": label, "button": button})
	_refresh()


func _make_card(coral_id: String, coral: Dictionary) -> Control:
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	card.add_child(row)

	row.add_child(Thumbnails.rect(self, "coral", coral_id, 120.0))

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
	for item: Dictionary in _reef_rows:
		var r := int(item["reef"])
		if r >= GameState.reefs.size():
			continue
		var level := GameState.reef_level(r)
		var price := GameState.reef_upgrade_price(r)
		var reason := GameState.reef_upgrade_lock_reason(r)
		var text := "Sala %d: %s · nivel %d (%d ranuras)" % [r + 1, GameState.room_data(r + 1).get("name", ""), level, (GameState.reefs[r]["slots"] as Array).size()]
		if price >= 0.0:
			text += "\nNivel %d: $ %s" % [level + 1, UI.fmt(price)]
		if reason != "" and reason != "Falta dinero":
			text += " · " + reason
		(item["label"] as Label).text = text
		var b: Button = item["button"]
		b.disabled = reason != ""
		b.text = "Máximo" if price < 0.0 else "Mejorar"
