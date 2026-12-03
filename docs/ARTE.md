# Dirección de arte — Abyssal Tycoon

Este documento manda sobre todo lo visual. Antes de tocar algo visual, leerlo. Objetivo: que cada captura parezca
de un juego premium de la App Store, no de un prototipo. Referencia de sensación: Compute Tycoon (dioramas
limpios en miniatura), Pocket City, Mini Motorways, Townscaper: maquetas pequeñas, ordenadas, vivas y "tocables".

## 1. Los 5 pilares
1. **Diorama en miniatura.** Todo parece una maqueta de juguete vista desde arriba: escala pequeña, bordes
   definidos, desenfoque suave arriba y abajo de la pantalla (tilt-shift).
2. **Los corales y los peces son las joyas.** Lo más saturado y luminoso de la pantalla. Todo lo demás
   (roca, metal, arena, equipos) es neutro y apagado, para que ellos brillen.
3. **Siempre hay vida.** En cualquier momento algo se mueve: peces, burbujas, visitantes, buzos, un submarino,
   una tortuga que pasa. Nunca una pantalla quieta.
4. **Cada sala tiene identidad.** Se reconoce cada departamento por su silueta y su color sin leer nada.
5. **Todo responde.** Cada toque y cada compra tienen respuesta visual (rebote, partículas, número flotante).

## 2. Paleta
- **Agua/fondo:** degradado vertical de azul profundo `#06202E` (bordes y lejos) a turquesa apagado `#2D6E73`
  (centro). Nunca verde turbio.
- **Arena:** beige frío y apagado `#B9B29A` en el centro, oscureciéndose a `#4A5A5E` en los bordes.
- **Roca:** gris pizarra cálido `#6B6560` con musgo `#5E7A55`.
- **Metal y estructuras:** gris azulado `#8A99A6`; detalles en latón `#C9A253`.
- **Cristal:** casi invisible, con borde (fresnel) turquesa claro `#9FF3EA`.
- **Corales y peces:** colores puros y saturados (rosa `#FF6FA8`, violeta `#B07CFF`, verde menta `#4FE3B0`,
  naranja `#FF9A3C`, rojo fuego `#FF4A3D`, cian luminiscente `#3FF0FF`).
- **Recursos (solo como acento):** Luz naranja cálido `#FF9A3C`, Agua `#3FA9FF`, Electricidad amarillo `#FFD23F`
  (los mismos que los iconos del HUD; decisión de Jordi).
- **UI:** fondo `#0B1E2D`, tarjetas `#12304A`, acento `#3FE0C5`, dinero `#FFC857`, aviso `#FF7A6B`.

## 3. Luz y cámara
- Luz principal cálida suave desde arriba-izquierda; luz de relleno fría; **rim light** turquesa que recorta las
  siluetas contra el fondo.
- **Oclusión falsa:** cada objeto oscurece su base (color por vértice más oscuro abajo) y proyecta una "sombra
  de contacto" suave (decal circular oscuro) en la arena. Imprescindible para que nada parezca flotar.
- **Degradado por objeto:** en el low-poly premium cada pieza es más clara arriba y más oscura abajo
  (vértices). Aplicar a todo: roca, equipos, corales, cúpulas, peces.
- **Tilt-shift:** desenfoque suave en la franja superior e inferior de la pantalla (shader de pantalla barato;
  desactivable en calidad baja).
- **Gradación de color final:** ligero contraste y saturación en tonos medios; viñeta suave.
- Cámara isométrica actual; al abrir una sala, la cámara viaja hasta ella (0,8 s, con easing).

## 4. Formas y escala
- Low-poly facetado pero con **bordes biselados** (chaflán pequeño) en roca, equipos y estructuras: da
  aspecto de juguete y atrapa la luz.
- Proporciones "chibi": buzos y visitantes cabezones; peces algo más grandes que reales.
- Nada de cajas lisas: cada objeto tiene al menos 2-3 piezas (base, cuerpo, detalle).

## 5. Identidad de cada sala (interior y silueta)
| # | Sala | Identidad visual |
|---|---|---|
| 1 | Cúpula de entrada | Arco de bienvenida, taquilla, bancos, cartel luminoso |
| 2 | Arrecife somero | Arena clara, conchas, estrellas de mar, luz más cálida |
| 3 | Túnel de cristal | Túnel largo transitable con visitantes paseando por dentro |
| 4 | Laboratorio de biología | Mesas con microscopios, tanques pequeños, pizarras, bata blanca |
| 5 | Planta depuradora | Tuberías grandes, tanques burbujeantes, válvulas giratorias |
| 6 | Criadero de corales | Bandejas con esquejes en hileras, luces violetas de cultivo |
| 7 | Sala de medusas | Columnas-tanque altas con medusas luminosas que suben y bajan; luz tenue azul-violeta |
| 8 | Central mareomotriz | Turbinas grandes girando, cables, rayos eléctricos sutiles |
| 9 | Cueva de pulpos | Roca en forma de cueva, pulpo que asoma y cambia de color |
| 10 | Restaurante submarino | Mesas con manteles, chef, ventanales, luces cálidas colgantes |
| 11 | Tienda de recuerdos | Estanterías con peluches, globos con forma de pez, cartel |
| 12 | Fosa abisal | Casi a oscuras; corales y peces bioluminiscentes; rapé de anglerfish |
| 13 | Centro de buceo | Muelle, trajes colgados, botellas, buzos entrando y saliendo |
| 14 | Hotel submarino | Habitaciones con cama y ventana redonda, recepción, botones |
| 15 | Santuario de ballenas | Cúpula enorme; una ballena pasa lenta por fuera cada cierto tiempo |

**Módulo de sala (decisión de Jordi):** todas las salas usan el mismo módulo: una base cilíndrica de metal
(pared baja con ojos de buey y una franja de luz del color de acento) y encima una cúpula de cristal
semiesférica perfecta, más baja, con armazón fino y remate (escotilla y foco). Nada de cúpulas estiradas,
hexagonales ni altas. La identidad de cada sala está en el color de acento, el interior, el atrezo del tejado
y el tamaño. Excepciones: el **Túnel de cristal** (3) es un tubo de cristal rectangular con arcos metálicos, y
el **Santuario** (15) es el mismo módulo, pero grande. El holograma de la sala siguiente usa esta misma forma.
Retoques (decisión de Jordi): cristal limpio turquesa claro igual en todas (solo Medusas y Fosa tienen cristal
propio; el acento va solo en la franja de la base); nervios girados medio paso para que ninguno quede en el centro,
delante de la cámara; base de unos 0,6 m sobre el suelo de la sala y ojos de buey grandes.
Salas reconocibles de lejos: el remate lleva un foco y una **baliza** (farol con jaula sobre un mástil) que
brillan del color de acento, y el atrezo del tejado es grande (antena, tuberías, turbinas, toldo, torre del
hotel). El cartel de la entrada va a un lado de la base, nunca delante de los corales.

## 5b. Corales (vivos y bajo el agua)
Siluetas que se distinguen por tier: **T1** matas blandas con pólipos · **T2** ramificado con puntas claras ·
**T3** cerebro con crestas sinuosas con volumen (geometría) y surcos hondos casi negros · **T4** abanico de celosía fina · **T5** púas con las puntas encendidas ·
**T6** bioluminiscente. En todos:
- degradado de base oscura a puntas brillantes y contraluz suave, como si la luz los atravesara;
- cáusticas de luz que se mueven por encima, vaivén con la corriente y pólipos que se abren y se cierran;
- motas en suspensión y alguna burbuja alrededor de cada sala;
- cada estrella se nota: más ramas (lóbulos, púas, abanicos) y más brillo.

Nivel de detalle (LOD): de cerca, los corales de las salas próximas al centro de la cámara van con todo detalle;
desde la vista general, versión simple con la misma silueta.

## 5d. Peces (una especie por tier)
Como los corales: pequeños (no tapan los corales), con aletas, ojo, dibujo y colores propios, y siluetas que se
distinguen: **T1** pez payaso (naranja con tres bandas blancas de borde negro) · **T2** cirujano (azul con la
"paleta" negra y cola amarilla) · **T3** pez ángel (disco alto amarillo con rayas azules y aletas largas) ·
**T4** pez globo (bola con motas, vientre claro y púas) · **T5** pez león (franjas rojas y blancas, púas y
pectorales en abanico) · **T6** luminoso de profundidad (oscuro, con hileras de fotóforos y ojo que brillan).
Nadan en bancos a la altura de los corales, entre ellos, no por encima. LOD como los corales: el detalle
solo con la cámara de cerca (una sala), no en la vista intermedia.

## 5c. Equipos (se reconocen por la silueta y el color del recurso)
- **Electricidad** (amarillo): turbina mareomotriz con las aspas girando dentro de una jaula entre dos pilonos,
  cables y un anillo amarillo encendido.
- **Agua** (azul): depuradora con un tanque transparente donde el agua gira, bomba, tuberías y burbujas.
- **Luz** (naranja cálido): brazo articulado con foco y un cono de luz hasta el suelo.

En los tres: piloto de estado (verde bien, ámbar necesita cuidados, rojo roto); la animación va más rápida cuanto
más producen (aspas, remolino del agua, destellos del haz); el tier se nota: T1 sencillo y algo oxidado, T6 de alta
tecnología con brillos y piezas extra.

## 6. Vida y ambiente
- **Visitantes:** personitas que entran por la cúpula de entrada y recorren túneles y salas según los grupos
  activos (escolares con gorras amarillas, cruceristas con sombrero, buceadores con traje…).
- **Submarino de suministros** que atraca en el muelle cuando llega una compra.
- **Fauna exterior ocasional:** tortuga, manta raya, tiburón ballena lejano, banco grande de sardinas.
- **Fondo:** bosques de kelp en los bordes, rocas, un barco hundido lejano, partículas de plancton, rayos de sol.
- Las algas y los corales se mecen con la corriente.

Hecho (V3, `scripts/world/sea_life.gd`; solo lee GameState, todo en pocas MultiMesh y animado en la GPU):
- **Visitantes:** 8 personitas chibi (cabeza grande, se distinguen en la vista intermedia) por grupo activo
  (máx. 70), con camiseta y gorra del color de su grupo (`color` de data/visitors.json); dan vueltas dentro de
  las salas abiertas, pasean por el paseo y las bahías de delante de cada sala y van y vienen por los pasillos.
- **Submarino de suministros** (naranja): cada 48 s llega al muelle del Centro de buceo (o a la torre si aún no
  está abierto), descarga una caja y se va.
- **Fauna por fuera:** 12 tortugas y 6 mantas que cruzan despacio por todo el macizo (por delante de las
  terrazas, a poca altura, y algunas en diagonal por encima), con las salidas escalonadas: en cada zona pasa una
  cada 20-30 s. Tres bancos salvajes rodean el macizo; la ballena del Santuario.
- **Pecio** escorado al pie del macizo, a la derecha de la fosa (zona iluminada, visible en la vista general),
  con mástil roto y un farol tenue, ojos de buey encendidos, un halo de luz en la arena, algas que se mecen,
  corales pequeños y un banco de peces luminosos.
- **Partículas:** nieve marina que cae sobre todo el macizo y burbujas que suben de las grietas del acantilado.
- Siempre hay al menos 5 cosas moviéndose en pantalla (peces, nieve, burbujas, fauna, visitantes, submarino).

## 7. Respuesta (juice)
- Comprar/colocar: el objeto cae y rebota (escala 0 → 1,15 → 1), anillo de burbujas y destello.
- Ganar dinero: "+$180" flotante dorado que sube desde el grupo/sala y se desvanece; la cifra del HUD rebota.
- Subir estrella: destello de estrellitas y el coral late una vez.
- Abrir sala: la obra ya está construida; al abrirla, ¡pum!: luces, caen los andamios, destello, burbujas, ventanas en cadena y la cámara viaja (§10b).
- Botones: se hunden al pulsar; los paneles entran deslizando con easing (0,25 s).
- Mantenimiento hecho: chispa verde sobre el objeto.
- Equipo roto: humo gris y chispas amarillas encima, y su piloto rojo parpadea.

Hecho (V4, `scripts/world/juice_view.gd`; solo escucha Events y lee GameState): la caída con rebote y el latido
los dibujan reef_view y equipment_view; los "+$" de los pagos que llegan juntos (0,6 s) salen en uno solo por
sala y nunca hay más de 4 a la vez; humo y chispas de los equipos rotos, un sistema de partículas para todos.
Visitantes (§6): chibi grandes con colores vivos y sombra de contacto; cada grupo va junto por 3 salas
(el primero, desde la Cúpula de entrada), 8 personitas por grupo.

## 8. UI
- Tarjetas con degradado vertical sutil, esquinas 24 px, sombra suave; separaciones generosas.
- Iconos con el mismo trazo y estilo (redondeados, dos tonos).
- Cada pestaña con una cabecera ilustrada pequeña.
- Retratos de empleados: cara de buzo low-poly renderizada (como las miniaturas).
- Tipografía: Fredoka (títulos y números), Nunito (texto). Números siempre con formato español.

- Hecho (V5): el HUD tapa como mucho el 25 % (unos 9 % arriba y 9 % abajo). Arriba, una fila con dinero (y neto/min),
  Atractivo/s y los 3 recursos ("usado/capacidad" corto y una barrita del color del recurso, roja solo si falta);
  debajo, una línea fina con PC, ★, la pastilla "Siguiente sala · 63 %", los avisos plegados en un icono con
  contador (al tocarlo se despliegan) y la rueda de Ajustes. Barra de grupos y pestañas más finas. Retratos chibi
  del buzo de cada rol en el panel de personal. Textos de datos sin notas técnicas (`UI.player_text`).

## 9. Rendimiento
- Objetivo: 60 fps en móvil de gama media. Tres niveles de calidad (bajo/medio/alto) que ajustan tilt-shift,
  partículas, sombras, cantidad de peces y visitantes. Por defecto: medio.
- MultiMesh para todo lo repetido; agrupar por sala para conservar el descarte fuera de cámara.
- Hecho (V5): `scripts/world/graphics.gd` con bajo/medio/alto (tilt-shift, sombras del sol, parte de partículas,
  parte de peces y umbral del LOD 9/13/16). La primera vez mide los FPS 4 s y elige (≥50 alto, ≥30 medio, si no
  bajo); luego se cambia en Ajustes. "Alto" es el que cumple el presupuesto: 197.000 triángulos y 240 llamadas.

## 10. Criterio de aceptación
Una captura de la vista general debe cumplir: se distingue cada sala sin leer; los corales son lo más vistoso;
hay al menos 5 cosas en movimiento; nada flota sin sombra de contacto; el fondo se funde en azul profundo sin
bordes visibles; el HUD no tapa más del 25 % de la pantalla; se ve un único edificio coherente, con las salas
dormidas visibles.

## 10b. La Estación Abisal
Manda sobre la colocación de salas (decisión de Jordi).

Nada de cúpulas sueltas sobre la arena. Hay un único edificio predeterminado, excavado en un gran macizo de roca
submarino que ocupa el centro del mapa. Tiene 4-5 terrazas que bajan hacia la cámara hasta una fosa oscura, y una
torre-ascensor de cristal y metal en el centro que sube hacia la superficie, con rayos de luz y un ascensor que sube
y baja. Cuanto más abajo, más azul y oscuro. En el macizo la roca es gris azulada (`#5F6870`, la pizarra enfriada hacia el metal) y el
musgo va solo en manchas y matas con volumen (decisión de Jordi).

Reparto orientativo (se ajusta para que quede bonito en vertical):

| Lugar | Salas |
|---|---|
| Cima, junto a la torre | 1, 2 y 3 |
| Terraza 2 | 4, 5 y 6 |
| Terraza 3 | 7, 8 y 9 (la 9 excavada en la pared) |
| Terraza 4 | 10 (con ventanal al vacío) y 11 |
| Fondo de la fosa | 12 |
| Pared exterior | 13 (muelle con submarino), 14 (torre adosada) y 15 (gran cúpula en un saliente hacia mar abierto) |

Estados de cada sala:
- **Dormida:** hueco ya excavado, compuertas cerradas, cristal opaco con algas, sin luz.
- **Siguiente:** plano holográfico turquesa con la forma del módulo (§5), andamios, una grúa pequeña y barra de
  progreso. La sala se construye por fases según el progreso (decisión de Jordi):
  - 0-25 %: hueco, andamios y grúa.
  - 25-50 %: base y suelo (placas metálicas en anillos).
  - 50-75 %: los nervios se levantan uno a uno.
  - 75-99 %: paneles de cristal uno a uno e interior apagado.
  - 100 %: todo construido pero apagado, con un pulso de "lista".
  - La obra nunca retrocede: guarda el máximo progreso alcanzado aunque baje el dinero (solo bajan las barras).
    Va con la partida: con partida nueva o prestigio empieza de cero.

  Sin reconstruir mallas: cada pieza lleva su orden de construcción en el vértice y el shader la muestra al
  pasar el umbral (como las ventanas). El holograma solo dibuja lo que aún falta.
- **Abriendo (2-3 s):** ¡pum!: se encienden las luces de la sala, caen los andamios, destello y burbujas, y las
  luces se encienden en cadena por los pasillos y ventanas desde la sala anterior; la cámara se acerca.
- **Abierta:** con la identidad del §5 (V2).

Ventanas pequeñas de luz cálida (dorada, nunca blanco puro); algunas quedan apagadas y otras parpadean al azar.
Pasillos excavados con franjas de ventanas, y tuberías y cables por la pared: se encienden tramo a tramo. Las
plataformas de equipos pasan a ser **bahías técnicas** en la roca junto a su sala (balcón con barandilla), no losas
sobre la arena. Con todo abierto: faro en la torre, todas las ventanas encendidas y submarinos yendo y viniendo.
