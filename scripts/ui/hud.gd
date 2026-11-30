extends Control
## HUD básico: fila de recursos superior (se ampliará en la Fase 1).

@onready var money_label: Label = %MoneyLabel
@onready var science_label: Label = %ScienceLabel
@onready var popularity_label: Label = %PopularityLabel


func _ready() -> void:
	Events.money_changed.connect(func(v: float) -> void: money_label.text = "$ " + format_number(v))
	Events.science_changed.connect(func(v: float) -> void: science_label.text = "PC " + format_number(v))
	Events.popularity_changed.connect(func(v: float) -> void: popularity_label.text = "★ " + format_number(v))
	money_label.text = "$ " + format_number(GameState.money)
	science_label.text = "PC " + format_number(GameState.science)
	popularity_label.text = "★ " + format_number(GameState.popularity)


## 1234 -> "1.2K", 2500000 -> "2.5M"...
static func format_number(v: float) -> String:
	var suffixes := ["", "K", "M", "B", "T"]
	var i := 0
	var x := absf(v)
	while x >= 1000.0 and i < suffixes.size() - 1:
		x /= 1000.0
		i += 1
	var prefix := "-" if v < 0 else ""
	if i == 0:
		return prefix + str(int(x))
	return prefix + ("%.1f" % x) + suffixes[i]
