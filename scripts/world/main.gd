extends Node3D
## Escena principal: monta el suelo y configura la cámara a partir de data/config.json.

const DataLoader = preload("res://scripts/core/data_loader.gd")

@onready var sand_grid: Node3D = $SandGrid
@onready var camera: Camera3D = $IsoCamera


func _ready() -> void:
	var cfg := DataLoader.config()
	sand_grid.build(cfg.get("world", {}))
	var half: Vector2 = sand_grid.world_size() / 2.0
	camera.setup(cfg.get("camera", {}), Rect2(-half, half * 2.0))
