extends Node
## Pruebas de la lógica core. Ejecutar:
##   godot --headless --path . res://tests/run_tests.tscn
## Sale con código 0 si todo pasa, 1 si algo falla.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const Hud = preload("res://scripts/ui/hud.gd")

var _failures := 0
var _checks := 0


func _ready() -> void:
	SaveSystem.enabled = false
	SaveSystem.save_path = "user://test_save.json"

	_test_config()
	_test_money()
	_test_ticks()
	_test_save_load()
	_test_format()

	print("Tests: %d comprobaciones, %d fallos" % [_checks, _failures])
	get_tree().quit(1 if _failures > 0 else 0)


func check(cond: bool, msg: String) -> void:
	_checks += 1
	if not cond:
		_failures += 1
		printerr("FALLO: " + msg)


func _test_config() -> void:
	var cfg := DataLoader.config()
	check(cfg.has("simulation") and cfg.has("camera") and cfg.has("world"), "config.json tiene secciones básicas")


func _test_money() -> void:
	GameState.reset()
	var start := GameState.money
	GameState.add_money(100)
	check(is_equal_approx(GameState.money, start + 100), "add_money suma")
	check(not GameState.spend_money(start + 1000), "no se puede gastar más de lo que hay")
	check(GameState.spend_money(100), "spend_money con fondos")
	check(is_equal_approx(GameState.money, start), "spend_money resta")


func _test_ticks() -> void:
	Economy.paused = true
	var before := Economy.tick_count
	var n := Economy.advance(1.0)
	check(n == int(round(1.0 / Economy.tick_interval)), "1 segundo = ticks_per_second ticks")
	check(Economy.tick_count == before + n, "tick_count avanza")
	Economy.paused = false


func _test_save_load() -> void:
	GameState.reset()
	GameState.add_money(1234)
	GameState.add_science(5)
	check(SaveSystem.save_game(), "save_game escribe")
	GameState.reset()
	check(SaveSystem.load_game(), "load_game lee")
	check(is_equal_approx(GameState.science, 5.0), "la ciencia se restaura")
	var migrated := SaveSystem.migrate({"state": {}})
	check(int(migrated["version"]) == SaveSystem.SAVE_VERSION, "migrate sube la versión")
	SaveSystem.delete_save()
	GameState.reset()


func _test_format() -> void:
	check(Hud.format_number(999) == "999", "formato < 1000")
	check(Hud.format_number(1500) == "1.5K", "formato K")
	check(Hud.format_number(2500000) == "2.5M", "formato M")
