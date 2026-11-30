extends Node
## Estado de la partida y recursos del jugador.

const DataLoader = preload("res://scripts/core/data_loader.gd")

var money: float = 0.0
var science: float = 0.0
var popularity: float = 0.0


func _ready() -> void:
	reset()


## Vuelve a los valores iniciales definidos en data/config.json.
func reset() -> void:
	var start: Dictionary = DataLoader.config().get("start", {})
	money = float(start.get("money", 0))
	science = float(start.get("science", 0))
	popularity = float(start.get("popularity", 0))
	_emit_all()


func add_money(amount: float) -> void:
	money += amount
	Events.money_changed.emit(money)


func can_afford(amount: float) -> bool:
	return money >= amount


func spend_money(amount: float) -> bool:
	if not can_afford(amount):
		return false
	add_money(-amount)
	return true


func add_science(amount: float) -> void:
	science += amount
	Events.science_changed.emit(science)


func add_popularity(amount: float) -> void:
	popularity = maxf(0.0, popularity + amount)
	Events.popularity_changed.emit(popularity)


func to_dict() -> Dictionary:
	return {
		"money": money,
		"science": science,
		"popularity": popularity,
	}


func from_dict(d: Dictionary) -> void:
	money = float(d.get("money", money))
	science = float(d.get("science", science))
	popularity = float(d.get("popularity", popularity))
	_emit_all()


func _emit_all() -> void:
	Events.money_changed.emit(money)
	Events.science_changed.emit(science)
	Events.popularity_changed.emit(popularity)
