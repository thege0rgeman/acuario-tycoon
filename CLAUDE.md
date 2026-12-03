# Proyecto: Tycoon de acuario submarino (nombre provisional: "Abyssal Tycoon")

Juego móvil (iOS + Android) de gestión/idle en vertical. El jugador construye y gestiona un complejo
acuario en el fondo del mar: cultiva corales que atraen peces, los peces generan Atractivo, y el
Atractivo atrae grupos de visitantes que pagan. Inspirado en la estructura de "Compute Tycoon"
(no copiar nombres, textos ni arte; solo la estructura de sistemas).

El responsable del proyecto es Jordi. Habla en español con él. Él no es programador profesional:
explica brevemente qué has hecho y cómo probarlo al terminar cada tarea.

## Tecnología
- Motor: Godot 4 (versión estable más reciente), GDScript. Nada de C#.
- Orientación vertical (portrait), resolución base 1080x2340, UI con anchors/containers (sin posiciones fijas).
- Vista 3D isométrica: Camera3D ortográfica, ángulo fijo, pan con un dedo, zoom con pellizco.
- Estilo low-poly, flat shading, sin texturas (colores por material).
- Todo el balance (precios, producciones, tiempos) en archivos de datos (`data/*.json` o Resources `.tres`),
  nunca hardcodeado en scripts. Jordi debe poder ajustar números sin tocar código.
- Los números de balance salen de `docs/ECONOMIA.md`, que manda sobre cualquier otro valor; `data/*.json` debe coincidir con él.
- Lógica de juego separada de la presentación: `scripts/core/` no depende de nodos de escena.
- Autoloads: `GameState` (estado y recursos), `Economy` (tick de producción/consumo), `SaveSystem`, `Events` (señales globales).
- Tick de simulación fijo (p. ej. 4 por segundo) independiente de los FPS.
- Guardado local en `user://save.json`, con versión de formato para migraciones.
- Rendimiento: móviles de gama media. Usar MultiMeshInstance3D para peces/corales repetidos.

## Estructura de carpetas
```
data/          # JSON de balance: corales, equipos, salas, visitantes, empleados, investigación
scenes/        # .tscn
scripts/core/  # lógica pura (economía, empleados, visitantes, investigación)
scripts/ui/    # pantallas y paneles
scripts/world/ # cuadrícula, cámara, colocación de objetos, animación de peces
assets/models/ assets/ui/ assets/audio/
tests/         # pruebas de la lógica core (GUT o scripts headless)
```

## Diseño del juego (resumen)

### Recursos del HUD
- Fila 1: Dinero, Puntos de Ciencia (PC), Popularidad (estrellas/REP). Botón "+" junto a Dinero y PC (abre tienda/anuncio opcional).
- Fila 2 (usado / capacidad): Atractivo/s, Electricidad, Calidad del agua, Luz.
- Banner de alertas (p. ej. "12 corales necesitan cuidados").

### Tres recursos de infraestructura (estrategia: hay que equilibrarlos)
- **Electricidad**: la producen generadores, turbinas de corriente, mareomotriz, geotermia. La consumen bombas, filtros, focos y salas.
- **Calidad del agua**: la aportan filtros, skimmers, biofiltros, depuradoras, praderas de algas. La consumen corales y peces (más vida = más carga).
- **Luz**: la aportan focos (consumen electricidad). La necesitan los corales para crecer; cada tier de coral pide más luz.
Si un recurso supera su capacidad, la producción baja progresivamente (no se detiene de golpe) y aparecen alertas.

### Arrecifes y corales (equivalente a racks y GPU)
- Arrecife = plataforma con ranuras. Mejoras de sala/investigación añaden ranuras.
- 6 tiers de coral (blando → cuerno de ciervo → cerebro → abanico → fuego → luminiscente abisal).
  Cada tier produce ~6-10x más Atractivo que el anterior y desbloquea especies de peces nuevas que se ven nadando.
- Los corales se degradan (blanqueamiento) y necesitan cuidados del personal. Se pueden reciclar (esquejes) para liberar ranuras y recuperar parte del coste.
- Mover objetos es gratis.

### Visitantes (equivalente a contratos)
- Grupos: escolares, cruceristas, buceadores, fotógrafos, científicos, influencers, bodas submarinas, VIP.
- Cada grupo: Atractivo requerido, duración, pago al finalizar, +PC, +Popularidad. Algunos bloqueados por Popularidad o salas.
- Ranuras de grupos simultáneos (comparten el Atractivo). Botón Renovar lista. Autoaceptar (desbloqueable).
- Pagan al terminar; los gastos (salarios, electricidad, mantenimiento) son continuos → el flujo de caja puede ser negativo.

### Empleados (sistema estrella)
- Roles: Buzo de mantenimiento (cuida corales y repara), Electricista, Técnico de aguas, Bióloga (genera PC, cura blanqueamiento),
  Guía (aumenta pago de visitantes), Cuidador (alimenta peces, sube Atractivo).
- Cada empleado individual tiene nombre, rango (1-5), salario y 1-2 rasgos aleatorios (p. ej. "Pulmones de acero: +20 % velocidad",
  "Carismática: +10 % propinas", "Manitas: reparaciones -25 % tiempo").
- Los empleados se mueven físicamente por el complejo y tienen cola de tareas visible.
- Oxígeno/energía: se cansan y descansan en la Cámara de descompresión.
- Taller (mejoras globales con rangos): Formación, Equipo de buceo de precisión, Certificación (manejar corales de tier alto),
  Mantenimiento preventivo, Kits de despliegue, Banco de reparación, Cámara de descompresión.

### Investigación (Puntos de Ciencia)
Ramas: Corales, Energía, Agua, Luz, Operaciones, Automatización. Incluye Autoaceptar permanente.

### Departamentos (15, cada uno con 4 niveles que cambian su aspecto)
Cúpula de entrada, Arrecife somero, Túnel de cristal, Criadero de corales, Planta depuradora, Central mareomotriz,
Laboratorio de biología, Sala de medusas, Cueva de pulpos, Restaurante submarino, Tienda de recuerdos,
Centro de buceo, Hotel submarino, Fosa abisal (bioluminiscencia), Santuario de ballenas.

### Extras
- Enciclopedia de peces coleccionables.
- Desafíos (objetivos con recompensa).
- Popup "Mientras no estabas" (progreso offline limitado a 30 min).
- Llegada de suministros en submarino al muelle.

### Monetización (regla de oro)
NUNCA anuncios intersticiales ni obligatorios. Solo anuncios con recompensa que el jugador elige ver
y compras opcionales (packs de dinero/PC, Pack de apoyo de pago único). Todo el contenido alcanzable jugando.
Implementar la monetización detrás de una interfaz (`Monetization`) con versión simulada para desarrollo.

### Estilo visual
- **`docs/ARTE.md` manda sobre todo lo visual** (paleta, luz, formas, salas, juice). Leerlo antes de tocar algo visual; si algo de esta sección lo contradice, gana ARTE.md.
- Mundo: cúpulas de cristal sobre arena, cáusticas de luz en el suelo, burbujas, niebla azul de profundidad, peces animados.
- UI: modo oscuro azul profundo (fondo ~#0B1E2D, tarjetas ~#12304A), acento turquesa (#3FE0C5) para botones primarios,
  coral (#FF7A6B) para avisos/negativos, oro (#FFC857) para dinero, azul claro para Ciencia.
- Tarjetas redondeadas con icono, números grandes, paneles inferiores que ocupan ~80 % de la pantalla y dejan ver el HUD.
- Barra inferior con 4 pestañas: CONSTRUIR / VISITANTES / MEJORAS / INSTALACIONES.

## Plan de fases
0. Configuración del proyecto (estructura, autoloads, cámara isométrica, ventana vertical).
1. Prototipo gris: cuadrícula, un arrecife, colocar corales, Atractivo/s, un tipo de visitante, HUD básico.
2. Infraestructura: Electricidad, Agua, Luz, degradación y alertas.
3. Empleados y taller.
4. Investigación, departamentos y niveles.
5. Arte low-poly, peces animados, enciclopedia.
6. Guardado, progreso offline, ajustes, idiomas (es, ca, en).
7. Monetización (AdMob con recompensa + compras).
8. Builds de tienda (Android local; iOS en Mac en la nube).

## Reglas de trabajo
- Trabaja por fases; no empieces una nueva sin que Jordi lo confirme.
- Antes de un cambio grande, explica el plan en pocas líneas.
- Tras cada tarea: comprueba que el proyecto abre sin errores (`godot --headless --quit` o equivalente) y di a Jordi cómo probarlo.
- Haz commits de git pequeños con mensajes en español.
- Haz push solo cuando Jordi lo pida, y solo a la rama de trabajo actual, nunca a main.

## Ahorro de uso
- Informes breves: solo resultados y decisiones pendientes.
- Capturas solo si Jordi las pide, máximo 3. No revisar capturas en bucle.
- Una simulación cada vez.
- Las simulaciones largas se lanzan en segundo plano y no se vigilan: termina el turno y Jordi pedirá el resultado.
- No reescribir archivos enteros si basta un cambio pequeño.
