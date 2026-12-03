extends VBoxContainer
## Sub-pestaña "Departamentos": las 15 salas con su estado.
##   Abierta · Siguiente (requisitos con barras de dinero y Atractivo + botón Abrir) · Bloqueada.

const UI = preload("res://scripts/ui/ui_kit.gd")

var _next_widgets: Dictionary = {}  # piezas de la tarjeta "siguiente" que se actualizan en cada tick


func _ready() -> void:
	add_theme_constant_override("separation", 16)
	Events.room_opened.connect(func(_n: int) -> void: _rebuild())
	Events.game_loaded.connect(_rebuild)
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh_next())
	Events.money_changed.connect(func(_v: float) -> void: _refresh_next())
	visibility_changed.connect(_refresh_next)
	_rebuild()


func _rebuild() -> void:
	for child in get_children():
		child.queue_free()
	_next_widgets.clear()
	add_child(UI.label("Abre salas para conseguir arrecifes nuevos, tiers de coral y bonus. Hace falta dinero y Atractivo mínimo.", &"DimLabel", UI.COLOR_DIM, true))
	for n in range(1, GameState.room_count() + 1):
		add_child(_room_card(n))
	_refresh_next()


func _room_card(n: int) -> Control:
	var room := GameState.room_data(n)
	var is_open := n <= GameState.rooms_open
	var is_next := n == GameState.next_room()
	var card := UI.card()
	if not is_open and not is_next:
		card.modulate = Color(1, 1, 1, 0.55)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	card.add_child(box)

	var head := HBoxContainer.new()
	var title := UI.label("%d. %s" % [n, room["name"]], &"TitleLabel", UI.COLOR_TEXT, true)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(title)
	var status := UI.label("Abierta" if is_open else ("Siguiente" if is_next else "Bloqueada"), &"", UI.COLOR_ACCENT if is_open else (UI.COLOR_MONEY if is_next else UI.COLOR_DIM))
	head.add_child(status)
	box.add_child(head)
	box.add_child(UI.label("Desbloquea: %s" % UI.player_text(str(room.get("unlocks_text", ""))), &"DimLabel", UI.COLOR_DIM, true))
	if n == 1 or is_open:
		return card

	box.add_child(UI.label("Precio $ %s · Atractivo mínimo %s/s" % [UI.fmt(float(room["price"])), UI.fmt(float(room["min_attraction"]))], &"", UI.COLOR_MONEY, true))
	if is_next:
		var money_bar := _bar()
		var att_bar := _bar()
		var money_label := UI.label("", &"DimLabel", UI.COLOR_DIM)
		var att_label := UI.label("", &"DimLabel", UI.COLOR_DIM)
		box.add_child(money_label)
		box.add_child(money_bar)
		box.add_child(att_label)
		box.add_child(att_bar)
		var button := Button.new()
		button.text = "Abrir sala"
		button.custom_minimum_size = Vector2(0, 110)
		button.pressed.connect(func() -> void: GameState.open_room())
		box.add_child(button)
		_next_widgets = {"room": n, "money_bar": money_bar, "att_bar": att_bar, "money_label": money_label, "att_label": att_label, "button": button}
	return card


func _bar() -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.max_value = 1.0
	bar.step = 0.0
	bar.custom_minimum_size = Vector2(0, 22)
	return bar


func _refresh_next() -> void:
	if _next_widgets.is_empty() or not is_visible_in_tree():
		return
	var room := GameState.room_data(int(_next_widgets["room"]))
	var price := float(room["price"])
	var need := float(room["min_attraction"])
	var att := GameState.attraction_capacity()
	(_next_widgets["money_label"] as Label).text = "Dinero: $ %s / %s" % [UI.fmt(GameState.money), UI.fmt(price)]
	(_next_widgets["money_bar"] as ProgressBar).value = clampf(GameState.money / price, 0.0, 1.0) if price > 0.0 else 1.0
	(_next_widgets["att_label"] as Label).text = "Atractivo: %s / %s /s" % [UI.fmt(att), UI.fmt(need)]
	(_next_widgets["att_bar"] as ProgressBar).value = clampf(att / need, 0.0, 1.0) if need > 0.0 else 1.0
	var reason := GameState.room_lock_reason()
	var button: Button = _next_widgets["button"]
	button.disabled = reason != ""
	button.text = "Abrir sala" if reason == "" else reason
