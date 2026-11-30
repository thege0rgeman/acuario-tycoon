# Economía y progresión — Abyssal Tycoon (v1)

Este documento define TODOS los números del juego y de dónde salen. Los valores van a `data/*.json`.
Las cifras están calibradas con la simulación `tools/sim_economia.py` (jugador simulado que compra corales,
acepta grupos y ahorra para salas). Si se cambia una constante, volver a ejecutar la simulación.

## 1. Objetivo de ritmo

| Momento | Juego activo (buen jugador) | Juego activo (casual) |
|---|---|---|
| Sala 2 | 15 min | 20 min |
| Sala 5 | 2,5 h | 4 h |
| Sala 10 | 13,5 h | 22 h |
| Sala 15 (final) | ~39 h | ~64 h |

- La espera entre salas crece de forma suave: ~15 min al principio → 1 h → 3-5 h → 7-10 h al final.
- Siempre hay algo que comprar entre sala y sala (corales, equipos, mejoras), así que se nota el progreso.
- La investigación y los empleados (Fases 3-4) añaden ~+40-60 % de ingresos al final → recortan el total ~25 %.
- Los anuncios con recompensa acortan ~15-20 %; un jugador que paga ~10 € acorta ~30 %. Nadie se salta salas enteras gratis.

## 2. Constantes globales (`data/economy.json`)

| Constante | Valor | Significado |
|---|---|---|
| `R` | 30 | $/min que rinde 1 Atractivo/s reservado por un grupo (grupo tier 1) |
| `ticket_ratio` | 0,35 | La **taquilla**: el Atractivo NO reservado por grupos rinde 0,35·R $/min (ingreso pasivo) |
| `coral_upkeep_ratio` | 0,12 | Mantenimiento de corales = 0,12·R $/min por Atractivo (3,6 $/min por punto) |
| `resource_bill` | 1 | Factura: 1 $/min por cada unidad de Luz, Agua o Electricidad **consumida** (no por capacidad instalada) |
| `staff_target_ratio` | 0,10 | Los sueldos deberían rondar el 10 % del ingreso bruto (Fase 3) |
| `recycle_refund` | 0,25 | Reciclar un coral devuelve el 25 % de su precio |
| `start_money` | 500 | Dinero inicial |
| `money_floor` | 0 | El dinero no baja de 0 por gastos |

**Consecuencia clave:** con 1 coral blando y sin grupos el balance ya es positivo (+13 $/min). Los grupos lo multiplican (~+54 $/min por coral blando con buen uso). Así el juego nunca castiga estar fuera, pero premia gestionar.

Fórmulas:
```
Atractivo_libre    = Atractivo_total - Atractivo_reservado_por_grupos
taquilla/min       = Atractivo_libre * R * ticket_ratio * multiplicadores
gastos/min         = Σ(coral.att) * R * coral_upkeep_ratio + (luz_usada + agua_usada + elec_usada) * resource_bill + sueldos
pago_grupo         = att_requerido * duración_min * R * bonus_tier_grupo
```

## 3. Corales (`data/corals.json`)

Cada tier rinde ~5-6× más que el anterior, pero tarda más en amortizarse (2,5 min → 4 h). Eso es lo que hace que "cueste llegar".

| Tier | Coral | Atractivo/s | Precio | Construcción | Luz | Agua | Mant./min | Se desbloquea |
|---|---|---|---|---|---|---|---|---|
| 1 | Coral blando | 3 | 220 | 8 s | 3 | 2,4 | 11 | inicio |
| 2 | Cuerno de ciervo | 15 | 3.200 | 30 s | 13,5 | 10,8 | 54 | sala 2 |
| 3 | Coral cerebro | 80 | 43.000 | 2 min | 64 | 51 | 288 | sala 4 |
| 4 | Gorgonia abanico | 450 | 610.000 | 5 min | 315 | 252 | 1.620 | sala 6 |
| 5 | Coral de fuego | 2.800 | 9,2 M | 10 min | 1.680 | 1.340 | 10.080 | sala 9 |
| 6 | Coral luminiscente | 18.000 | 140 M | 20 min | 9.000 | 7.200 | 64.800 | sala 12 |

- Luz = Atractivo × eficiencia; Agua = Atractivo × 0,8 × eficiencia. Eficiencia por tier: 1; 0,9; 0,8; 0,7; 0,6; 0,5 → los corales caros "contaminan" menos por punto de Atractivo (premio a mejorar).
- Cada tier desbloquea 2-3 especies de peces nuevas para la enciclopedia.
- Degradación (Fase 2): cada coral pierde salud con el tiempo (100 % → 0 % en ~20 min de juego para tier 1, ~60 min para tier 6). Por debajo del 50 % su Atractivo baja proporcionalmente. Mantenimiento lo devuelve al 100 %.

## 4. Infraestructura (`data/equipment.json`)

Un equipo de tier N cubre ~5 corales del mismo tier. La infraestructura cuesta ~35 % de lo que cuestan los corales que sostiene (60 % en la que da Luz y Agua, el resto en Electricidad). Los equipos consumen electricidad: Luz 0,5 por unidad, Agua 0,3 por unidad.

| Tier | Luz (cap / precio) | Agua (cap / precio) | Electricidad (cap / precio) |
|---|---|---|---|
| 1 | Foco LED 15 / 150 | Filtro básico 12 / 130 | Generador pequeño 11 / 95 |
| 2 | Panel de luz 68 / 2.300 | Skimmer 54 / 2.000 | Turbina de corriente 50 / 1.400 |
| 3 | Proyector solar 320 / 30.000 | Biofiltro 260 / 27.000 | Central diésel marina 240 / 19.000 |
| 4 | Matriz lumínica 1.600 / 430.000 | Depuradora UV 1.300 / 390.000 | Turbina mareomotriz 1.200 / 270.000 |
| 5 | Sol artificial 8.400 / 6,4 M | Planta de ósmosis 6.700 / 5,6 M | Planta geotérmica 6.200 / 4 M |
| 6 | Aurora abisal 45.000 / 98 M | Pradera de posidonia 36.000 / 86 M | Reactor de fusión compacto 33.000 / 61 M |

- El tier de equipo se desbloquea a la vez que el tier de coral equivalente.
- La partida empieza con 1 Foco LED, 1 Filtro básico y 1 Generador pequeño ya colocados (regalo), para que el primer dinero vaya a corales.
- Exceso sobre capacidad: si un recurso está al 110 % de su capacidad, la producción cae un 10 %; al 150 %, un 50 %. Nunca se para del todo. Alerta en el banner.

## 5. Departamentos (`data/rooms.json`)

Cada departamento añade un arrecife/exposición de 4 ranuras + su función especial. Para abrir la sala hace falta **dinero y Atractivo mínimo** (como los requisitos del original): así no se puede saltar salas sin invertir.

| # | Departamento | Precio | Atractivo mínimo | Desbloquea |
|---|---|---|---|---|
| 1 | Cúpula de entrada | — | — | Coral T1, equipos T1, Escolares |
| 2 | Arrecife somero | 880 | 4,5 | Coral T2, equipos T2 |
| 3 | Túnel de cristal | 13.000 | 45 | +1 ranura de grupo |
| 4 | Laboratorio de biología | 28.000 | 140 | Coral T3, pestaña MEJORAS (investigación) |
| 5 | Planta depuradora | 170.000 | 480 | +10 % capacidad de Agua |
| 6 | Criadero de corales | 380.000 | 1.200 | Coral T4, construcción -20 % tiempo |
| 7 | Sala de medusas | 2,4 M | 4.000 | +1 ranura de grupo |
| 8 | Central mareomotriz | 5,4 M | 9.400 | +10 % capacidad de Electricidad |
| 9 | Cueva de pulpos | 12 M | 11.000 | Coral T5 |
| 10 | Restaurante submarino | 37 M | 38.000 | +15 % taquilla |
| 11 | Tienda de recuerdos | 81 M | 84.000 | +1 ranura de grupo |
| 12 | Fosa abisal | 180 M | 92.000 | Coral T6 (bioluminiscencia) |
| 13 | Centro de buceo | 560 M | 320.000 | +10 % pago de grupos |
| 14 | Hotel submarino | 1.200 M | 700.000 | +20 % progreso offline |
| 15 | Santuario de ballenas | 2.700 M | 760.000 | Final: ballenas, insignia, modo prestigio (futuro) |

Mejoras de sala (4 niveles): nivel N+1 cuesta 0,5 × precio de la sala × 2^(N-1). Efecto por nivel: +10 % Atractivo de los corales de esa sala, -10 % consumo de Luz/Agua.

## 6. Grupos de visitantes (`data/visitors.json`)

`pago = att_requerido × duración_min × 30 × bonus`. Los grupos de más nivel pagan más por punto (bonus 1,0 → 1,5), así que compensa mejorar.

| Grupo | Atractivo | Duración | Pago | PC | ★ | Requisito |
|---|---|---|---|---|---|---|
| Escolares | 6 | 1 min | 180 | 2 | 1 | — |
| Familias | 12 | 1,5 min | 540 | 3 | 2 | 3 ★ |
| Cruceristas | 40 | 2 min | 2.640 | 5 | 3 | 10 ★ |
| Buceadores | 120 | 3 min | 11.900 | 10 | 5 | 25 ★ |
| Fotógrafos | 400 | 4 min | 57.600 | 18 | 7 | 60 ★ |
| Científicos | 1.200 | 5 min | 216.000 | 60 | 8 | 120 ★ |
| Influencers | 4.000 | 5 min | 780.000 | 40 | 20 | 250 ★ |
| Grupo VIP | 12.000 | 6 min | 2,8 M | 70 | 15 | 500 ★ |
| Boda submarina | 40.000 | 8 min | 13,4 M | 100 | 30 | 900 ★ |
| Congreso internacional | 120.000 | 10 min | 50 M | 250 | 40 | 1.500 ★ |
| Documental de TV | 400.000 | 12 min | 216 M | 400 | 80 | 2.500 ★ |
| Expedición oceanográfica | 800.000 | 15 min | 540 M | 900 | 100 | 4.000 ★ |

- La lista ofrece 4 grupos aleatorios entre los desbloqueados; "Renovar" cada 2 min gratis (o al instante con anuncio).
- Ranuras de grupo: 1 al empezar, +1 en salas 3, 7 y 11, +1 con el Pack de apoyo.

## 7. Empleados (Fase 3, `data/staff.json`)

Sueldo base por etapa (tier de coral más alto desbloqueado): 25 · 120 · 600 · 3.000 · 18.000 · 110.000 $/min. Contratar cuesta 30 × sueldo. Rango (1-5) sube el sueldo ×1,25 por rango y la velocidad +15 % por rango. Objetivo: la plantilla cuesta ~10 % del ingreso bruto y sin ella los corales se degradan y la producción cae ~20-30 %.

## 8. Investigación (Fase 4)

Coste en PC por nivel: `base × 1,8^nivel`. Efectos pequeños y acumulables (+5-10 % por nivel). Techo total al final: ~+60 % de ingresos. Autoaceptar permanente ≈ 150 PC (alcanzable hacia la sala 5).

## 9. Progreso sin conexión

- Base 30 min (como el original), ampliable a 2 h con investigación.
- Sin conexión solo corre la taquilla y los grupos que ya estaban activos (o los autoaceptados).
- Al volver: "Mientras no estabas: +X". Botón "Recoger" y botón "Recoger ×2 (anuncio)".

## 10. Monetización (sin anuncios obligatorios)

Regla: todo se puede conseguir jugando. Pagar o ver anuncios **acelera**, no salta requisitos (el Atractivo mínimo de las salas sigue aplicando).

**Los packs escalan con tu ingreso actual** (a diferencia del original, cuyos packs de cantidad fija dejan de servir a mitad de partida):

| Anuncio con recompensa (máx. 12/día) | Recompensa |
|---|---|
| Marea de visitantes | Ingresos ×2 durante 30 min (acumulable hasta 4 h) |
| Inversión rápida | Dinero = 15 min de ingreso neto actual |
| Recoger ×2 | Duplica lo ganado sin conexión |
| Renovar grupos | Lista nueva al instante |
| Acelerar obra | Termina una construcción ya |
| Muestra científica | PC = 20 % del coste de la siguiente investigación |

| Compra | Precio | Contenido |
|---|---|---|
| Oferta de bienvenida (una vez, 48 h) | 0,99 € | 3 h de ingreso + 50 PC |
| Bolsa de perlas | 1,99 € | 2 h de ingreso |
| Cofre de perlas | 4,99 € | 6 h de ingreso |
| Tesoro hundido | 9,99 € | 14 h de ingreso |
| Galeón del tesoro | 19,99 € | 32 h de ingreso |
| Packs de Ciencia | 1,99 / 4,99 / 9,99 € | 40 % / 120 % / 300 % del coste de la siguiente investigación |
| Pack de apoyo (una vez) | 2,99 € | +1 ranura de grupo permanente + insignia + aspecto de cúpula dorada |

Por qué incentiva sin agobiar: al final de la partida la espera entre salas es de 7-10 h; 4,99 € quita la mitad de una espera y 9,99 € casi una entera. Al principio, un anuncio de 15 min de ingreso acorta claramente la espera hasta la siguiente sala, que es lo que engancha a verlos voluntariamente.

## 11. Cómo reajustar

Todo el ritmo depende de 4 números en `tools/sim_economia.py`: payback de cada coral (`TIERS`), `ROOM_PRICE_MULT`, `ROOM_GROWTH` y `ATT_REQ_FILL`. Para un juego más corto, bajar paybacks; más largo, subirlos. Después de cambiar, ejecutar `python tools/sim_economia.py 0.7` (buen jugador) y `0.4` (casual) y copiar los valores a `data/`.

## 12. Valores provisionales (Fase 2, pendientes de validar por Jordi)

Números que el resto del documento no fija y que se han elegido al implementar la Fase 2. Están en `data/` y se pueden cambiar sin tocar código.

| Valor | Dónde | Provisional | Motivo |
|---|---|---|---|
| Degradación del Cuerno de ciervo | `corals.json` `decay_minutes` | 28 min | Interpolado entre tier 1 (20 min) y tier 6 (60 min): 20 + 8·(tier-1) |
| Degradación de los equipos | `equipment.json` `decay_minutes` | 2× la del coral de su tier (40 / 56 min) | El §3 solo fija corales; así hay menos mantenimiento manual antes de tener empleados |
| Coste del mantenimiento manual | `economy.json` `maintenance_cost_ratio` | 5 % del precio | Petición de Jordi; en la Fase 3 lo harán los empleados |
| Alerta "necesitan cuidados" | `economy.json` `care_alert_health` | salud < 50 % | Coincide con el punto en que el coral empieza a rendir menos (§3) |
| Exceso por encima del 150 % | `economy.json` `overload_linear_until`, `overload_min_output` | x0,5 · 1,5 / ratio, mínimo x0,1 | El §4 fija 110 % → -10 % y 150 % → -50 % y "nunca se para del todo" |
| Exceso de Luz y Agua a la vez | código (`production_multiplier`) | se multiplican | Faltar ambos castiga más que faltar uno |
| Exceso de Electricidad | código (`resource_capacity`) | reduce la capacidad de focos y filtros | La electricidad alimenta los equipos que dan Luz y Agua |
| Mantenimiento de un coral degradado | código (`expenses_per_minute`) | se paga sobre el Atractivo nominal | Se paga aunque el coral rinda menos |

## 13. Correcciones de balance tras la Fase 2 (pedidas por Jordi)

Motivo: jugando normal se perdía dinero. Simulación de 30 min con 2 corales blandos y los equipos iniciales
(`tests/sim_scenarios.tscn`), partiendo de 60 $:

| Escenario | Antes | Después |
|---|---|---|
| (a) sin hacer nada | 60 → **0** (máx. 376 en el min 14) | 60 → **803** |
| (b) Escolares sin parar + mantenimiento al saltar la alerta | 60 → 4.121 | 60 → 5.083 |
| (c) Escolares sin parar, sin mantenimiento | 60 → 1.072 (máx. 1.548 en el min 14) | 60 → 3.775 |

Cambios (prevalecen sobre §2-3 y §12 mientras no se diga lo contrario):

| Cambio | Dónde | Valor |
|---|---|---|
| El mantenimiento del coral y la factura de Luz/Agua/Electricidad se escalan con lo que rinde por salud: un coral al 30 % paga el 30 %. Así un coral degradado nunca da balance negativo. | código (`upkeep_attraction`, `resource_used`) | — |
| Hasta que haya empleados (Fase 3), la salud de corales y equipos no baja de este valor | `economy.json` `health_floor_until_staff` | 0,4 (rinde al 80 %) |
| Degradación del coral blando hasta la Fase 3 (antes 20 min, §3) | `corals.json` `decay_minutes` | 40 min |
| El Atractivo reservado por un grupo da esta parte de la taquilla normal (los visitantes del grupo también compran entrada) | `economy.json` `group_ticket_share` | 0,5 |

Test permanente: en los escenarios (a), (b) y (c) el dinero a los 30 min debe ser mayor que al empezar (`tests/run_tests.gd`, `_test_scenarios`).

Pendiente de decidir:
- Con `group_ticket_share` = 0,5, durante una visita de Escolares con 2 corales blandos el flujo continuo sigue siendo **-5,3 $/min** (taquilla 31,5 − mantenimiento 21,6 − factura 15,2); el pago de 180 $ al terminar lo compensa de sobra. Para que no baje nada durante la visita hace falta `group_ticket_share` ≥ 0,59 (con 0,6 → +1,0 $/min; con 0,75 → +10,5 $/min).
- El Cuerno de ciervo sigue en 28 min (§12): ahora se degrada más rápido que el coral blando (40 min). Si se quiere mantener la progresión 1 → 6, debería subir (p. ej. 48 min).
- Los equipos de tier 1 (40 min) se degradan ahora igual de rápido que el coral blando, no al doble.
