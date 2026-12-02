extends RefCounted
## Paleta exacta de docs/ARTE.md §2 (manda sobre todo lo visual). Colores en sRGB.
## Los corales y peces son lo único saturado; roca, metal y arena son neutros y apagados.

# Agua / fondo: azul profundo en bordes y lejos, turquesa apagado en el centro
const WATER_DEEP := Color("#06202E")
const WATER_CENTER := Color("#2D6E73")
# Arena: beige frío en el centro, oscureciéndose hacia los bordes
const SAND_CENTER := Color("#B9B29A")
const SAND_EDGE := Color("#4A5A5E")
# Roca y musgo
const ROCK := Color("#6B6560")
const MOSS := Color("#5E7A55")
# Metal y estructuras, con detalles de latón
const METAL := Color("#8A99A6")
const BRASS := Color("#C9A253")
# Cristal: borde (fresnel) turquesa claro
const GLASS_RIM := Color("#9FF3EA")
# Corales y peces, por tier (1 rosa · 2 violeta · 3 menta · 4 naranja · 5 rojo fuego · 6 cian luminiscente)
const CORAL_TIERS := [Color("#FF6FA8"), Color("#B07CFF"), Color("#4FE3B0"), Color("#FF9A3C"), Color("#FF4A3D"), Color("#3FF0FF")]
# Recursos (solo como acento)
const LIGHT := Color("#FFD23F")
const WATER := Color("#3FA9FF")
const ELECTRICITY := Color("#FF8A2A")
const REST := Color("#3FE0C5")
# Rim light turquesa
const RIM := Color("#3FE0C5")


## Color de un coral según su tier (ARTE.md §2). El "color" de data/corals.json queda solo
## como reserva para tiers fuera de la paleta.
static func coral(tier: int, fallback: Color = Color.WHITE) -> Color:
	if tier >= 1 and tier <= CORAL_TIERS.size():
		return CORAL_TIERS[tier - 1]
	return fallback
