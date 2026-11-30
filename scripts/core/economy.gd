extends Node
## Tick fijo de simulación (producción/consumo), independiente de los FPS.

const DataLoader = preload("res://scripts/core/data_loader.gd")
const MAX_FRAME_DELTA := 1.0  # evita una avalancha de ticks tras un tirón

var tick_interval: float = 0.25
var tick_count: int = 0
var paused: bool = false
var _accumulator: float = 0.0


func _ready() -> void:
	var sim: Dictionary = DataLoader.config().get("simulation", {})
	tick_interval = 1.0 / maxf(1.0, float(sim.get("ticks_per_second", 4)))


func _process(delta: float) -> void:
	if paused:
		return
	advance(minf(delta, MAX_FRAME_DELTA))


## Acumula tiempo y ejecuta tantos ticks fijos como quepan. Devuelve cuántos.
func advance(seconds: float) -> int:
	_accumulator += seconds
	var ticks := 0
	while _accumulator >= tick_interval:
		_accumulator -= tick_interval
		_simulate_tick(tick_interval)
		ticks += 1
	return ticks


func _simulate_tick(dt: float) -> void:
	tick_count += 1
	# Fase 1+: aquí se calculará Atractivo, ingresos y gastos.
	Events.sim_tick.emit(dt)
