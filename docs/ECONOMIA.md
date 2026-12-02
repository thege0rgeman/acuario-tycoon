# Economía y progresión — Abyssal Tycoon (v1)

Este documento define TODOS los números del juego y de dónde salen. Los valores van a `data/*.json`.
Las cifras están calibradas con la simulación `tools/sim_economia.py` (jugador simulado que compra corales,
acepta grupos y ahorra para salas). Si se cambia una constante, volver a ejecutar la simulación.

## 1. Objetivo de ritmo (calendario)

El juego debe durar **unos 3 meses de calendario**: fácil al principio y cada vez más lento. Se mide en días reales con un
"jugador realista" (`tests/sim_calendar.tscn`): **4 sesiones al día de 10 min activos** (8, 14, 19 y 23 h) y, entre sesiones,
solo progreso offline con el límite de 30 min (taquilla + grupos ya activos). La noche es el hueco más largo.

| Momento | Objetivo de calendario |
|---|---|
| Sala 2 | primera sesión (~15 min) |
| Sala 5 | día 1 |
| Sala 8 | día 4-5 |
| Sala 10 | día 12-14 |
| Sala 12 | día 21-28 |
| Sala 15 (final) | día 49-56 (semana 7-8) |

- **Ninguna espera entre dos salas puede superar los 5 días reales.** Los "muros" al cambiar de tier están bien si no pasan de ese límite.
- Después de la sala 15, el prestigio (§16) alarga el juego hasta los 3 meses y más.
- Siempre hay algo que comprar entre sala y sala (corales, equipos, mejoras), así que se nota el progreso.
- La investigación (Fase 4b) añadirá ingresos; habrá que volver a medir.
- Los anuncios con recompensa acortan ~15-20 %; un jugador que paga ~10 € acorta ~30 %. Nadie se salta salas enteras gratis.

Referencia anterior (sustituida, en horas de juego activo de un buen jugador): sala 2 15 min · sala 5 2,5 h · sala 10 13,5 h ·
sala 15 39 h. Se sigue midiendo con `tests/sim_long.tscn` como dato orientativo.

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
- Degradación: cada coral pierde salud con el tiempo; de 100 % a 0 % tardaría **40 · 50 · 65 · 80 · 100 · 120 min** (tiers 1-6). La salud **nunca baja del 40 %** (suelo permanente, también con empleados). Por debajo del 50 % su Atractivo baja proporcionalmente (al 40 % rinde el 80 %). Mantenimiento lo devuelve al 100 %.
- Los equipos se degradan al doble de lento que el coral de su tier (80 · 100 · 130 · 160 · 200 · 240 min) y con el mismo suelo del 40 %.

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
| ~~Degradación del Cuerno de ciervo~~ | — | — | Decidido por Jordi: ver §3 (50 min) |
| ~~Degradación de los equipos~~ | — | — | Decidido por Jordi: 2× su coral del mismo tier, ver §3 |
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
| La salud de corales y equipos nunca baja de este valor (permanente, también con empleados) | `economy.json` `health_floor` | 0,4 (rinde al 80 %) |
| Degradación de corales (antes ~20-60 min, §3) | `corals.json` `decay_minutes` | 40 · 50 · 65 · 80 · 100 · 120 min (T1-T6) |
| Degradación de equipos | `equipment.json` `decay_minutes` | 2× su coral del mismo tier |
| El Atractivo reservado por un grupo da esta parte de la taquilla normal (los visitantes del grupo también compran entrada) | `economy.json` `group_ticket_share` | 0,75 (antes 0,5) |

Test permanente: en los escenarios (a), (b) y (c) el dinero a los 30 min debe ser mayor que al empezar (`tests/run_tests.gd`, `_test_scenarios`).

Decisiones posteriores (Jordi): `group_ticket_share` 0,5 → **0,75** (con 0,5 el dinero bajaba 5,3 $/min durante una visita
de Escolares con 2 corales blandos; con 0,75 sube +10,5 $/min); degradación por tier 40/50/65/80/100/120 min; equipos al doble;
suelo del 40 % permanente. Resultados de la simulación tras estas decisiones: ver `tests/sim_scenarios.tscn`.

## 14. Empleados y taller — valores de la Fase 3 (provisionales, aceptados por Jordi)

Base: §7 (sueldo por etapa 25 · 120 · 600 · 3.000 · 18.000 · 110.000 $/min; contratar = 30 × sueldo; rango ×1,25 sueldo y +15 % velocidad por rango).
Mientras no haya salas (Fase 4) la etapa es la 1. Datos en `data/staff.json` y `data/workshop.json`.

| Valor | Propuesta aceptada |
|---|---|
| Roles iniciales | Buzo de mantenimiento (corales), Técnico (equipos), Guía (grupos) |
| Sueldo del Guía | 80 % del de los otros roles (20 $/min en la etapa 1) |
| Guía | +15 % al pago de los grupos mientras no está descansando |
| Mantenimiento hecho por empleados | gratis (solo cuesta el sueldo) |
| Cuándo actúan buzos y técnicos | salud < 70 % |
| Velocidad al caminar | 2 casillas/s (rango 1) |
| Tiempo de mantenimiento | 8 s por tarea (rango 1) |
| Cola de tareas | hasta 3 tareas por empleado |
| Oxígeno | se gasta en 10 min trabajando; van a descansar al 20 % |
| Descanso | 2 min en la Cámara de descompresión, 6 min sin ella (donde estén) |
| Cámara de descompresión | 300 $, 1 casilla, no se degrada |
| Rangos al contratar | 1-5 con probabilidad 50 / 25 / 15 / 7 / 3 % |
| Candidatos | 3 por rol; renovar la lista es gratis |
| Mejoras del taller | 5 rangos; el rango siguiente cuesta 400 × 1,8^(rango actual) |
| Formación | −10 % tiempo de trabajo por rango |
| Equipo de buceo de precisión | +10 % velocidad al caminar por rango |
| Mantenimiento preventivo | −8 % degradación por rango |
| Kits de despliegue | −10 % tiempo de construcción de corales por rango |
| Cámara de descompresión mejorada | +20 % velocidad de descanso en la Cámara por rango |

Rasgos (1 por empleado; peso relativo de aparición entre paréntesis):

| Rasgo | Efecto |
|---|---|
| Pulmones de acero (10) | +20 % velocidad (caminar y trabajar) |
| Manitas (10) | −25 % tiempo de mantenimiento |
| Ahorrador (10) | −15 % sueldo |
| Carismático (10) | +5 % pago de los grupos |
| Resistente (10) | el oxígeno dura un 30 % más |
| Siestas exprés (10) | descansa un 40 % más rápido |
| Polivalente (10) | atiende corales y equipos |
| Perfeccionista (10) | actúa al 80 % de salud en vez del 70 % |
| Despistado (3, poco frecuente) | −10 % velocidad, −30 % sueldo |

Criterio de rentabilidad (escenario d): se parte del minuto 30 del escenario (c) (corales en el suelo del 40 %), se contrata
1 buzo y 1 técnico (rango 1, sin rasgo) y se comparan 20 min de (d) con 20 min más de (c). Contratar debe salir rentable
(el dinero de (d) supera al de (c)) antes de 20 min. Test permanente en `tests/run_tests.gd`.

## 15. Fase 4a — salas, tiers 3-6, ofertas de grupos y escalado por etapa (decisiones de Jordi)

| Decisión | Valor |
|---|---|
| Etapa | tier de coral más alto desbloqueado (1-6); sube al abrir las salas 2, 4, 6, 9 y 12 |
| Reciclar un coral | devuelve el 25 % de su precio (`recycle_refund`) |
| Vender un equipo | devuelve el 50 % de su precio (`equipment_sell_refund`) |
| Ofertas de grupos | 4 ofertas aleatorias entre los grupos desbloqueados por ★; al aceptar una, se repone al momento |
| Renovar ofertas | gratis, cambia las 4; después espera 2 min |
| Sueldos | se recalculan con la etapa actual (no quedan fijos al contratar); contratar = 30 × sueldo actual. Aviso en pantalla cuando suben por cambio de etapa |
| Mejoras del taller (D1) | precio = 400 × 1,8^rango × factor de etapa (sueldo de la etapa / 25: ×1 · ×4,8 · ×24 · ×120 · ×720 · ×4.400); rango máximo = 2 × etapa (máx. 10); efecto por rango a la mitad (Formación −5 %, Equipo de buceo +5 %, Preventivo −4 %, Kits −5 %, Cámara mejorada +10 %) |
| Cuadrícula | 30 × 30. Las casillas de los arrecifes de las salas futuras están reservadas (no se puede construir encima) |
| Taller | oculto hasta tener 4 corales o la primera alerta de cuidados; entonces aviso "¡Nuevo: Taller!" |
| Mejoras de sala (4 niveles, §5) e investigación | Fase 4b |
| Progreso offline +20 % (sala 14) | se guarda el bonus; se aplica en la Fase 6 |

## 16. Fase futura: prestigio ("nueva expedición")

Objetivo: que el juego dure 3 meses y más después de abrir las 15 salas. (Diseño pendiente de detallar; no implementado.)

- **Nueva expedición:** al terminar las 15 salas, el jugador puede empezar de cero en otro océano (**ártico**, **tropical**, **abisal**…),
  cada uno con su aspecto, especies de peces propias y algún matiz de reglas (p. ej. en el ártico la Luz cuesta más; en el abisal,
  la bioluminiscencia da Atractivo extra).
- **Bonus permanentes:** cada expedición terminada da bonus que se conservan (más ingresos, empleados más rápidos, salas más baratas…),
  para que cada vuelta sea más rápida que la anterior pero siga teniendo retos.
- **Objetivos diarios:** pequeñas metas cada día (p. ej. "atiende 5 grupos de Familias", "mantén la salud media por encima del 80 %")
  con recompensas modestas; dan un motivo para entrar cada día.
- **Peces raros:** especies poco frecuentes para la enciclopedia, que aparecen según los corales, la sala y el océano.
- **Eventos temporales:** temporadas con grupos especiales, decoración y premios (p. ej. migración de ballenas, festival de corales).
- Monetización igual que el resto: todo alcanzable jugando; pagar o ver anuncios solo acelera.

## 17. PROPUESTA (pendiente del visto bueno de Jordi): plataformas de equipos, arrecifes con niveles y calendario

Rama `propuesta-calendario`. Nada de esta sección es definitivo hasta que Jordi lo apruebe.

**Problema detectado:** los equipos de tier alto cuestan mucho más por unidad de capacidad (T1 10 $/unidad … T6 2.177 $/unidad),
así que lo más barato era poner T1 a montones; solo lo frenaba el tamaño de la cuadrícula.

| Cambio | Dónde | Valor propuesto |
|---|---|---|
| Plataformas de equipos por sala (la Cámara no ocupa) | `rooms.json` `equipment_platforms` | 6 por sala (las mejoras de sala, Fase 4b, añadirán más) |
| Al llenar las plataformas | — | para crecer hay que vender (50 %) y poner equipos de tier superior |
| Precio por unidad de capacidad de los equipos | `equipment.json` | ×2 por tier: 10 · 20 · 40 · 80 · 160 · 320 $/unidad (capacidades de §4 sin cambios) |
| Niveles de arrecife | `reefs.json` `levels` | nivel 1 = 4 ranuras · 2 = 6 · 3 = 8 · 4 = 10 |
| Precio de mejorar un arrecife | `reefs.json` `price_best_coral` | nivel 2 = 2× · nivel 3 = 4× · nivel 4 = 8× el precio del mejor coral desbloqueado (escala con la etapa) |
| Niveles 3 y 4 | `research.json` | requieren la investigación "Densidad de arrecife"; hasta la Fase 4b se considera desbloqueada al abrir la sala 4 |
| Despedir empleados | código | gratis; necesario porque los sueldos suben al cambiar de etapa |

Consecuencia del ×2: con las capacidades de §4, la infraestructura de un coral de tier alto pasa a costar mucho menos en
proporción (p. ej. la Luz de un coral T6 cuesta ~2,9 M frente a 140 M del coral). El límite de plataformas es lo que obliga a
subir de tier.

Bot de la simulación (`tests/bot_player.gd`): llena ranuras con el coral que mejor se amortiza; equipos con la opción más
barata de ≤ 3 unidades que quepa en las plataformas libres (si no caben, vende el más débil y pone uno mejor); mejora el
arrecife de menor nivel si las 2 ranuras nuevas se amortizan en < 45 min, salvo si está ahorrando para la siguiente sala
(Atractivo cubierto y la puede pagar en < 30 min de ingreso); despide al empleado más caro si los sueldos pasan del 20 % del
ingreso bruto.

**Reglas anti-atasco (PROPUESTA).** En la simulación, un coral caro comprado sin poder pagar sus equipos dejaba la partida
atascada para siempre: producción al 1 % por exceso, pero mantenimiento y factura enteros → dinero en 0 y flujo negativo.
A un jugador le podría pasar igual. Propuesta, siguiendo la regla ya aprobada para la salud ("paga lo que rinde"):
- El mantenimiento de los corales también se escala con la penalización por exceso de Luz/Agua.
- La factura solo cobra lo que se sirve: mín(consumo, capacidad instalada) de cada recurso.
Con esto, quedarse sin equipos nunca da flujo negativo (test permanente).

**Sueldos al cambiar de etapa (problema detectado).** Al abrir la sala que sube la etapa, cada empleado pasa a cobrar el sueldo
de la etapa nueva (×4,8 por etapa) cuando el ingreso aún no ha crecido: en la etapa 4 un empleado cobra 3.000 $/min con un
ingreso bruto de ~24.000 $/min, y solo cabe 1 empleado en el 10 % de §7. Despedir está disponible; el ajuste de los sueldos
por etapa se propone con los resultados de la simulación.

**Conflicto entre objetivos de §1.** Sala 10 como tarde el día 14 y sala 15 como pronto el día 49 son 35 días en 5 esperas
(7 días de media), más que el máximo de 5 días. Se calibran dos calendarios:
- **A**: cumple los días de §1 (esperas finales de ~7 días).
- **B**: cumple el máximo de 5 días por espera (la sala 15 llega hacia el día 38-39).
Calibración: `tests/sim_calendar.tscn -- --calibrate=A|B --out=...` abre cada sala el día objetivo y mide el ingreso y el
Atractivo del bot; precio = 50 % del ingreso entre salas; Atractivo mínimo = 80 % del Atractivo del día objetivo.

### Resultados de la simulación (con plataformas, niveles de arrecife y precios de equipos ×2)

Salas calibradas en `tests/proposals/rooms_A.json` y `rooms_B.json` (no están en `data/` hasta que Jordi decida).

| Sala | Precio actual | Precio A | Precio B | Atractivo actual | Atr. A | Atr. B | Día (A) | Día (B) | Objetivo |
|---|---|---|---|---|---|---|---|---|---|
| 2 | 880 | 810 | 810 | 4,5 | 14 | 14 | 1 (9 min) | 1 (9 min) | 1ª sesión |
| 5 | 170 K | 7,4 K | 7,4 K | 480 | 81 | 81 | 1 | 1 | día 1 |
| 8 | 5,4 M | 450 K | 680 K | 9,4 K | 2,5 K | 2,6 K | 5 | 5 | día 4-5 |
| 10 | 37 M | 53 M | 45 M | 38 K | 71 K | 67 K | 14 | 15 | día 12-14 |
| 12 | 180 M | 930 M | 640 M | 92 K | 250 K | 250 K | 23 | 23 | día 21-28 |
| 13 | 560 M | 4,1 B | 1,8 B | 320 K | 1,7 M | 1,1 M | 34 | 31 | — |
| 15 | 2,7 B | 9,3 B | 5,9 B | 760 K | 2,0 M | 2,0 M | 38 | 37 | día 49-56 |

Espera más larga: A 11,6 días (sala 13); B 8 días (sala 13). Buen jugador en horas activas: A 40,8 h, B 38,5 h.

**Hallazgo principal:** hacia el día 33-35 el bot ya tiene todo lo comprable (corales T6 en arrecifes casi al máximo): el
Atractivo se estanca en ~2 M/s y el ingreso en 60-110 M/min (10-17 B por día de juego realista). A partir de ahí solo se
puede alargar con precios (esperar sin nada que comprar) o con contenido nuevo que absorba dinero.

## 18. PROPUESTA (2ª ronda, pendiente del visto bueno de Jordi): decisiones sobre §17

Rama `propuesta-calendario`. Decisiones de Jordi sobre la propuesta §17, metidas en la simulación (la UI completa de
niveles de sala y marketing es de la Fase 4b; el prestigio, de una fase propia después de la 4b).

| Cambio | Dónde | Valor |
|---|---|---|
| Esperas entre salas | `tests/sim_calendar.gd` | máximo 5 días hasta la sala 10; **7 días desde la sala 10** (calendario A) |
| Niveles de sala | `rooms.json` `room_levels` | 4 niveles por sala (el 1 al abrirla). Cada nivel: **+10 % Atractivo de los corales de esa sala** y **+2 plataformas de equipos**. El bonus de Atractivo no paga mantenimiento |
| Precio de un nivel de sala | `rooms.json` `room_levels` | 500 $ × 3,2^(sala − 1) × [1 · 2,5 · 6] para los niveles 2 · 3 · 4 (sala 1: 500 / 1.250 / 3.000; sala 15: 5,9 B / 15 B / 35 B) |
| Coral T6 | `corals.json` | se desbloquea en la **sala 13** (antes 12). Los equipos T6 siguen en la 12 |
| Campaña de marketing | `economy.json` `marketing_*` | mejora infinita: **+2 % visitantes** (taquilla y pago de grupos) por nivel; precio 1.000 $ × **1,5^nivel** |
| Sueldos | `staff.json` | sueldo base (rango 1) = **1,5 % del ingreso bruto medio de la última hora** (media móvil, se ajusta poco a poco; mínimo 25 $/min). Sin saltos de etapa. Roles, rangos y rasgos multiplican igual que antes. Contratar = 30 × sueldo actual. `stage_salaries` solo escala ya los precios del taller |
| Equipos | `equipment.json` | precio por unidad de capacidad **×2,5 por tier**: 10 · 25 · 62,5 · 156 · 391 · 977 $/unidad (T1 de Luz) |
| Límite offline (supuesto) | `tests/sim_calendar.gd` | ~~30 min; 1 h desde la sala 6 y 2 h desde la sala 10~~ → sustituido en §19 (máx. gratuito 1 h; 3 h con el Generador de reserva) |

Bot: sube un nivel de sala si el +10 % de Atractivo de esa sala se amortiza en < 45 min (o si tiene las plataformas llenas
y el nivel cuesta < 10 % de su dinero); compra marketing si el +2 % de ingreso bruto se amortiza en < 45 min; nada de esto
mientras ahorra para la siguiente sala.

### Prestigio "Nueva expedición" (diseño propuesto; amplía §16)

- **Desbloqueo:** al abrir la **sala 12** (opcional; se puede seguir hasta la 15).
- **Perlas negras** al reiniciar = ⌊ escala × √(dinero total ganado en la partida / 10⁹) ⌋ (crecimiento lento: ganar 4× más da 2× perlas).
  Las perlas sobrantes se guardan para la siguiente expedición.
- **Se reinicia:** salas, corales, equipos, empleados, dinero, marketing. **Se conserva:** el árbol, la enciclopedia y los logros.
- **Cada expedición, en un océano distinto** (ártico, tropical, abisal…; ver §16).
- **Árbol** (`data/prestige.json`, propuesta): 5 ramas × 6 nodos; coste de los nodos de una rama 2 · 4 · 7 · 11 · 16 · 22 perlas (62 por rama, 310 en total).

| Rama | Nodos (en orden) |
|---|---|
| Marea | +15 min offline · empezar con 2.000 $ · empezar con la sala 2 abierta · +15 min offline · empezar con 50.000 $ · +15 min offline (§19: antes +1 h cada uno) |
| Visitantes | +5 % pago de grupos · +5 % taquilla · +1 ranura de grupo · +5 % pago de grupos · +5 % taquilla · Autoaceptar desde el inicio (§19: pasa al último nodo) |
| Corales | +5 % Atractivo (× 6) |
| Infraestructura | +5 % capacidad de equipos · +10 % capacidad · +5 % capacidad · +10 % capacidad · +5 % capacidad · +5 % capacidad (§19: las "+1 plataforma por sala" pasan a +10 %) |
| Personal | −5 % sueldos (× 6) |

- **Objetivo de duración:** 1.ª partida ~7 semanas, 2.ª ~4, 3.ª ~3.
- En la simulación (`-- --expeditions=2`) el bot gasta las perlas comprando siempre el nodo más barato disponible.

## 19. PROPUESTA (3ª ronda, pendiente del visto bueno de Jordi): sumideros que compiten con ahorrar

Rama `propuesta-calendario`. Decisiones de Jordi tras ver que, desde la sala 10, el bot acumulaba miles de millones sin
nada que comprar. Sustituye a las filas de §18 donde se contradicen.

| Cambio | Dónde | Valor |
|---|---|---|
| Marketing | `economy.json` | se queda en **×1,5 por nivel** (se descarta ×1,25) |
| Estrellas de coral | `corals.json` `stars` | cada coral sube de 0 a **5 estrellas**; **+20 % de Atractivo por estrella** (5 = ×2). La estrella k cuesta **0,5 · 1 · 2 · 4 · 8 ×** el precio del coral (las 5: 15,5 × el coral). El mantenimiento sigue al Atractivo (un coral con estrellas paga su parte). La Luz y el Agua que consume no cambian |
| Reciclar | `economy.json` `recycle_refund` | devuelve el **25 % de todo lo invertido** en el coral (precio + estrellas) |
| Niveles de sala | `rooms.json` `room_levels.price_next_room` | el nivel 2 · 3 · 4 cuesta el **10 % · 25 % · 50 % del precio de la SIGUIENTE sala** (la sala 15 usa su propio precio). Efectos como en §18 (+10 % Atractivo de la sala, +2 plataformas) |
| Niveles de arrecife | `reefs.json` `price_next_room` | igual: **10 % · 25 % · 50 %** de la sala siguiente a la del arrecife (antes 2 · 4 · 8 × el mejor coral) |
| Plataformas obligatorias | `rooms.json` `annex_offsets` | cada equipo va en una **plataforma libre del anexo de una sala abierta**: 6 por sala, +2 por nivel de sala; máximo **12 por sala** (las casillas del anexo, fijas en el mapa). La Cámara de descompresión va en arena libre. Al abrir una sala o subirla de nivel, lo que estuviera encima de una plataforma nueva se aparta |
| Guardados (v6) | `save_system.gd` | al cargar, cada equipo que no esté en una plataforma pasa a la libre más cercana; si no queda ninguna, se devuelve su precio entero. Los corales sin estrellas cargan con 0 |
| Calendario A | `tests/sim_calendar.gd` | la **sala 14 pasa al día 42** (antes 41), para que la última espera (hasta la 15, día 49) sea de 7 días |
| Objetivos desde la sala 10 | `tests/sim_calendar.gd` | **compra importante** = gasto del día ≥ **5 %** del dinero ahorrado al final del día; al menos **3 de cada 7 días** (Jordi aceptó bajarlo de 5 a 3: los otros días los cubren la investigación y los objetivos diarios) (se mira la peor semana seguida). **Dinero parado** (por encima del precio de la siguiente sala, al final del día) ≤ **2 días de ingresos** |

Notas:
- **Ventaja de prestigio:** los dos nodos "+1 plataforma por sala" (rama Infraestructura) pasan a ser
  **"+10 % de capacidad de todos los equipos"** cada uno (decisión de Jordi; con 12 plataformas como máximo por sala no cabían).
- **Calendario A corregido** (decisión de Jordi): sala 9 el día 9, **sala 10 el día 14** y después cada 7 días
  (11 → día 21, 12 → 28, 13 → 35, 14 → 42, 15 → 49). Con la 10 el día 13 no caben cinco esperas de 7 días hasta el 49.
- **Bot:** sube estrellas con la misma regla de paciencia que el resto (se amortiza en menos de la mitad del tiempo que
  falta para la siguiente sala, mínimo 45 min); pone cada equipo en la plataforma libre que toque.
- **Calibración:** como el precio de los niveles depende del de la sala siguiente, se calibra con los precios de la ronda
  anterior como referencia (`tests/proposals/rooms_A3_ref.json` = `rooms.json` + precios de `rooms_A2.json`) y se valida
  con los precios nuevos.

### Resultados de la 3.ª ronda
- **Calibración A4** (`tests/proposals/rooms_A4.json`): sala 10 el día 14,8 y sala 15 el día 49,8; espera más larga 7 días; peor semana 3 de 7 días con compra importante (días 25-31); dinero parado máx. 0,05 días de ingresos. Precios clave: sala 10 3,4 B · 13 18 B · 14 100 B · 15 160 B.
- **Validación de A3 con 2.ª expedición**: 1.ª partida, sala 15 el día 56,6 (espera más larga 10,8 días, sala 13→14); 73 perlas. **2.ª partida: sala 15 el día 11,3** (objetivo ~28). Demasiado rápida; ajuste propuesto pendiente del visto bueno de Jordi.
- Validación de A4 con 2.ª expedición: se lanza con `tools\simular.bat`; resumen con `tools\resultados.bat`.

### Ajustes tras la 2.ª partida demasiado rápida y nuevo límite offline (decisiones de Jordi)
La 2.ª partida de A3 llegó a la sala 15 el día 11,3; el objetivo es **~28 días**. Causas: Autoaceptar desde el inicio
(en la 1.ª partida la simulación no lo daba nunca, así que sin jugar solo entraba la taquilla) y +1 h de offline por nodo.

| Cambio | Dónde | Valor |
|---|---|---|
| Objetivo de compras importantes | `tests/sim_calendar.gd` | **3 de cada 7 días** (antes 5); los otros días los cubren la investigación y los objetivos diarios |
| Autoaceptar en la 1.ª partida | `tests/sim_calendar.gd` `AUTOACCEPT_ROOM` | la simulación lo da **desde la sala 5** (llegará por investigación, §8: ~150 PC); también acepta grupos sin jugar |
| Autoaceptar en el árbol | `prestige.json` | pasa al **último nodo de Visitantes** (22 perlas): solo adelanta las salas 1-4 |
| Offline en el árbol | `prestige.json` | **+15 min por nodo** (antes +1 h) |
| Perlas | `prestige.json` `pearl_scale` | **2,5** (antes 3,5): ~52 perlas en lugar de 73 con el mismo dinero |
| Límite offline gratuito | `tests/sim_calendar.gd` | **30 min** al inicio y **1 h desde la sala 6** (investigación). Máximo gratuito: **1 h** (desaparece el paso a 2 h de la sala 10) |
| Generador de reserva | compra única **4,99 €** (Fase 7) · simulación `--paid` | offline **3 h desde el inicio** |
| Ventajas de prestigio de offline | — | los +15 min por nodo se suman tanto al límite gratuito como al de pago |
| Objetivo del jugador que paga | — | terminar la 1.ª partida un **25-35 % antes** que el gratuito |

Simulaciones (las lanza Jordi con `tools\simular.bat`, una detrás de otra, con punto de guardado; resumen con `toolsesultados.bat`):
1. Recalibración del calendario A con el jugador gratuito (precios de referencia de niveles: rooms_A4) → `tests/proposals/rooms_A5.json`.
2. Validación de rooms_A5 con 2.ª expedición (jugador gratuito).
3. Validación de rooms_A5 con jugador que paga, solo la 1.ª partida.
