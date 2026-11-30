extends PanelContainer
## Barra fija encima de las pestañas con el progreso de cada ranura de grupo.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const UI = preload("res://scripts/ui/ui_kit.gd")

var _rows: Array = []  # [{name, time, pay, bar}]


func _ready() -> void:
	var list := VBoxContainer.new()
	list.add_theme_constant_override("separation", 16)
	add_child(list)
	for i in GameState.group_slots():
		var row := VBoxContainer.new()
		var top := HBoxContainer.new()
		var name_label := UI.label("", &"")
		name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		name_label.clip_text = true
		var time_label := UI.label("", &"DimLabel")
		var pay_label := UI.label("", &"", UI.COLOR_MONEY)
		top.add_child(name_label)
		top.add_child(time_label)
		top.add_child(pay_label)
		top.add_theme_constant_override("separation", 24)
		var bar := ProgressBar.new()
		bar.show_percentage = false
		bar.custom_minimum_size = Vector2(0, 26)
		bar.max_value = 1.0
		bar.step = 0.0
		row.add_child(top)
		row.add_child(bar)
		list.add_child(row)
		_rows.append({"name": name_label, "time": time_label, "pay": pay_label, "bar": bar})
	Events.sim_tick.connect(func(_dt: float) -> void: _refresh())
	Events.group_started.connect(func(_id: String) -> void: _refresh())
	Events.game_loaded.connect(_refresh)
	_refresh()


func _refresh() -> void:
	var factor := GameState.group_speed_factor()
	for i in _rows.size():
		var row: Dictionary = _rows[i]
		var name_label: Label = row["name"]
		var time_label: Label = row["time"]
		var pay_label: Label = row["pay"]
		var bar: ProgressBar = row["bar"]
		if i >= GameState.active_groups.size():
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
