extends Node
## Bus de señales globales. Cualquier sistema puede emitir o escuchar aquí
## sin conocer a los demás.

signal sim_tick(dt: float)
signal money_changed(value: float)
signal science_changed(value: float)
signal popularity_changed(value: float)
signal coral_placed(reef_index: int, slot_index: int)
signal coral_built(reef_index: int, slot_index: int)
signal equipment_changed
signal staff_changed
signal workshop_changed
signal workshop_unlocked
signal room_opened(room_number: int)
signal stage_changed(old_stage: int, new_stage: int)
signal offers_changed
signal reef_changed(reef_index: int)
signal maintenance_done
signal group_started(group_id: String)
signal group_finished(group_id: String, payment: float)
signal game_loaded
signal game_saved
