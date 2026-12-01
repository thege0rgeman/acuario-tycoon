extends PanelContainer
## Barra de grupos encima de las pestañas. Plegada es una sola línea compacta:
##   "2/4 grupos · Escolares 0:45 · $ 1,2K  ▾"  (el grupo que antes termina) con una barra fina.
## Al tocarla se despliega con el progreso de cada ranura. Una ranura libre lleva a VISITANTES.

signal visitors_requested

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")

var expanded := false
var _summary: Label
var _summary_bar: ProgressBar
var _chevron: Label
var _list: VBoxContainer
var _rows: Array = []  # [{row, name, time, pay, bar}]


func _ready() -> void:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	add_child(box)
	# Línea compacta (se toca para desplegar)
	var head := VBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_STOP
	head.add_theme_constant_override("separation", 6)
	head.gui_input.connect(_on_head_input)
	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_summary = UI.label("", &"")
	_summary.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_summary.clip_text = true
	_summary.add_theme_font_size_override("font_size", 34)
	_summary.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_chevron = UI.label("▾", &"", UI.COLOR_ACCENT)
	_chevron.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(_summary)
	line.add_child(_chevron)
	_summary_bar = _bar(10.0)
	_summary_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(line)
	head.add_child(_summary_bar)
	box.add_child(head)
	# Lista desplegable
	_list = VBoxContainer.new()
	_list.add_theme_constant_override("separation", 14)
	_list.visible = false
	box.add_child(_list)
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh())
	Events.group_started.connect(func(_id: String) -> void: _refresh())
	Events.room_opened.connect(func(_n: int) -> void: _refresh())
	Events.game_loaded.connect(_refresh)
	_refresh()


func set_expanded(value: bool) -> void:
	expanded = value
	_list.visible = expanded
	_chevron.text = "▴" if expanded else "▾"
	_refresh()


func _on_head_input(ev: InputEvent) -> void:
	if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT:
		set_expanded(not expanded)
		accept_event()


func _bar(height: float) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, height)
	bar.max_value = 1.0
	bar.step = 0.0
	return bar


## Crea o quita filas si cambian las ranuras de grupo (al abrir salas).
func _sync_rows() -> void:
	var slots := GameState.group_slots()
	while _rows.size() < slots:
		var row := VBoxContainer.new()
		row.mouse_filter = Control.MOUSE_FILTER_STOP
		var top := HBoxContainer.new()
		top.mouse_filter = Control.MOUSE_FILTER_IGNORE
		top.add_theme_constant_override("separation", 24)
		var name_label := UI.label("", &"")
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.clip_text = true
		var time_label := UI.label("", &"DimLabel")
		var pay_label := UI.label("", &"NumberLabel", UI.COLOR_MONEY)
		top.add_child(name_label)
		top.add_child(time_label)
		top.add_child(pay_label)
		var bar := _bar(18.0)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(top)
		row.add_child(bar)
		var index := _rows.size()
		row.gui_input.connect(func(ev: InputEvent) -> void:
			if ev is InputEventMouseButton and ev.pressed and index >= GameState.active_groups.size():
				visitors_requested.emit())
		_list.add_child(row)
		_rows.append({"row": row, "name": name_label, "time": time_label, "pay": pay_label, "bar": bar})
	while _rows.size() > slots:
		(_rows.pop_back()["row"] as Node).queue_free()


func _refresh() -> void:
	_sync_rows()
	var factor := GameState.group_speed_factor()
	var active := GameState.active_groups.size()
	# Línea compacta: el grupo que antes termina
	var soonest := -1
	var soonest_left := INF
	for i in active:
		var g: Dictionary = GameState.active_groups[i]
		var left := float(DataLoader.visitor_groups()[g["type"]]["duration_seconds"]) - float(g["elapsed"])
		if left < soonest_left:
			soonest_left = left
			soonest = i
	if soonest < 0:
		_summary.text = "0/%d grupos · toca para ver ranuras" % GameState.group_slots()
		_summary.add_theme_color_override("font_color", UI.COLOR_DIM)
		_summary_bar.value = 0.0
	else:
		var g: Dictionary = GameState.active_groups[soonest]
		var data: Dictionary = DataLoader.visitor_groups()[g["type"]]
		var time_text := UI.fmt_time(maxf(0.0, soonest_left) / maxf(factor, 0.001)) if factor > 0.0 else "∞"
		_summary.text = "%d/%d grupos · %s %s%s" % [active, GameState.group_slots(), data["name"], time_text,
			" · lento" if factor < 1.0 else ""]
		_summary.add_theme_color_override("font_color", UI.COLOR_WARN if factor < 1.0 else UI.COLOR_TEXT)
		_summary_bar.value = float(g["elapsed"]) / float(data["duration_seconds"])
	if not expanded:
		return
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		var name_label: Label = row["name"]
		var time_label: Label = row["time"]
		var pay_label: Label = row["pay"]
		var bar: ProgressBar = row["bar"]
		if i >= active:
			name_label.text = "Ranura de grupo libre"
			name_label.add_theme_color_override("font_color", UI.COLOR_DIM)
			time_label.text = "→ VISITANTES"
			pay_label.text = ""
			bar.value = 0.0
			continue
		var g: Dictionary = GameState.active_groups[i]
		var data: Dictionary = DataLoader.visitor_groups()[g["type"]]
		var duration := float(data["duration_seconds"])
		var left := maxf(0.0, duration - float(g["elapsed"]))
		name_label.text = str(data["name"])
		name_label.add_theme_color_override("font_color", UI.COLOR_TEXT)
		if factor < 1.0:
			time_label.text = "Lento (falta Atractivo) %s" % ("∞" if factor <= 0.0 else UI.fmt_time(left / factor))
			time_label.add_theme_color_override("font_color", UI.COLOR_WARN)
		else:
			time_label.text = UI.fmt_time(left)
			time_label.remove_theme_color_override("font_color")
		pay_label.text = "$ " + UI.fmt(GameState.group_payment(str(g["type"])))
		bar.value = float(g["elapsed"]) / duration
