extends VBoxContainer
## Pestaña VISITANTES: grupos disponibles con requisitos, duración y recompensas.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")

var _buttons: Dictionary = {}  # group_id -> Button
var _reasons: Dictionary = {}  # group_id -> Label con el motivo de bloqueo


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	var hint := UI.label("Los grupos pagan al terminar la visita. Si falta Atractivo, la visita va más lenta.", &"DimLabel")
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)
	for group_id: String in DataLoader.visitor_groups():
		add_child(_make_card(group_id, DataLoader.visitor_groups()[group_id]))
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh())
	Events.group_started.connect(func(_id: String) -> void: _refresh())
	visibility_changed.connect(_refresh)
	_refresh()


func _make_card(group_id: String, g: Dictionary) -> Control:
	var card := UI.card()
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	card.add_child(row)

	row.add_child(UI.swatch(Color.from_string(str(g.get("color", "#ffffff")), Color.WHITE)))

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.add_child(UI.label(str(g["name"]), &"TitleLabel", UI.COLOR_TEXT, true))
	info.add_child(UI.label("Requiere %s Atractivo/s" % UI.fmt(float(g["required_attraction"])), &"", UI.COLOR_ACCENT, true))
	info.add_child(UI.label("Duración %s" % UI.fmt_time(float(g["duration_seconds"])), &"DimLabel", UI.COLOR_DIM, true))
	var rewards := UI.label("$ %s" % UI.fmt(GameState.group_payment(group_id)), &"", UI.COLOR_MONEY)
	info.add_child(rewards)
	info.add_child(UI.label("+%s PC · +%s ★" % [UI.fmt(float(g.get("science", 0))), UI.fmt(float(g.get("popularity", 0)))], &"DimLabel", UI.COLOR_DIM, true))
	var reason := UI.label("", &"DimLabel", UI.COLOR_WARN, true)
	info.add_child(reason)
	_reasons[group_id] = reason
	row.add_child(info)

	var button := UI.fixed_button("Aceptar")
	button.pressed.connect(func() -> void: GameState.start_group(group_id))
	row.add_child(button)
	_buttons[group_id] = button
	return card


func _refresh() -> void:
	if not is_visible_in_tree():
		return
	for group_id: String in _buttons:
		var button: Button = _buttons[group_id]
		var reason := GameState.group_lock_reason(group_id)
		button.disabled = reason != ""
		var reason_label: Label = _reasons[group_id]
		reason_label.text = reason
		reason_label.visible = reason != ""
