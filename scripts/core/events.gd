extends Node
## Bus de señales globales. Cualquier sistema puede emitir o escuchar aquí
## sin conocer a los demás.

signal sim_tick(dt: float)
signal money_changed(value: float)
signal science_changed(value: float)
signal popularity_changed(value: float)
signal game_loaded
signal game_saved
