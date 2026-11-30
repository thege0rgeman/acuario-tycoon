extends VBoxContainer
## Pestaña VISITANTES: 4 ofertas aleatorias entre los grupos desbloqueados (ECONOMIA.md §15).
## Al aceptar una se repone al momento. "Renovar" cambia las 4 y luego espera 2 min.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")

var _slots_label: Label
var _renew: Button
var _list: VBoxContainer
var _cards: Array = []  # [{button, reason, pay}] por oferta


func _ready() -> void:
	add_theme_constant_override("separation", 20)
	add_child(UI.label("Los grupos pagan al terminar la visita. Si falta Atractivo, la visita va más lenta. Más grupos se desbloquean con ★.", &"DimLabel", UI.COLOR_DIM, true))
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 16)
	_slots_label = UI.label("", &"", UI.COLOR_ACCENT, true)
	_slots_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_slots_label)
	_renew = UI.fixed_button("Renovar", 300.0)
	_renew.theme_type_variation = &"SecondaryButton"
	_renew.pressed.connect(func() -> void: GameState.renew_offers())
	head.add_child(_renew)
	add_child(head)
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 20)
	add_child(_list)
	Events.offers_changed.connect(_rebuild)
	Events.game_loaded.connect(_rebuild)
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh())
	Events.group_started.connect(func(_id: String) -> void: _refresh())
	visibility_changed.connect(_refresh)
	_rebuild()


func _rebuild() -> void:
	for child in _list.get_children():
		child.queue_free()
	_cards.clear()
	for i in GameState.offers.size():
		_list.add_child(_make_card(i, str(GameState.offers[i])))
	_refresh()


func _make_card(index: int, group_id: String) -> Control:
	var g: Dictionary = DataLoader.visitor_groups()[group_id]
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
	var pay := UI.label("", &"", UI.COLOR_MONEY)
	info.add_child(pay)
	info.add_child(UI.label("+%s PC · +%s ★" % [UI.fmt(float(g.get("science", 0))), UI.fmt(float(g.get("popularity", 0)))], &"DimLabel", UI.COLOR_DIM, true))
	var reason := UI.label("", &"DimLabel", UI.COLOR_WARN, true)
	info.add_child(reason)
	row.add_child(info)

	var button := UI.fixed_button("Aceptar")
	button.pressed.connect(func() -> void: GameState.accept_offer(index))
	row.add_child(button)
	_cards.append({"button": button, "reason": reason, "pay": pay, "group": group_id})
	return card


func _refresh() -> void:
	if not is_visible_in_tree():
		return
	_slots_label.text = "Grupos en curso: %d / %d" % [GameState.active_groups.size(), GameState.group_slots()]
	if GameState.renew_cooldown > 0.0:
		_renew.disabled = true
		_renew.text = "Renovar en %s" % UI.fmt_time(GameState.renew_cooldown)
	else:
		_renew.disabled = false
		_renew.text = "Renovar"
	for c: Dictionary in _cards:
		var reason := GameState.group_lock_reason(str(c["group"]))
		(c["button"] as Button).disabled = reason != ""
		(c["reason"] as Label).text = reason
		(c["reason"] as Label).visible = reason != ""
		(c["pay"] as Label).text = "$ %s" % UI.fmt(GameState.group_payment(str(c["group"])))
