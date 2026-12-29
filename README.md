================================================================================
                    FOOD DELIVERY JOB — GTA VI PC MOD (v1.0)
               Trabajo de Repartidor de Comida y Bebida (ES / EN)
                              Autor / By: r34mod
================================================================================
                        [ ESPAÑOL ]  |  [ ENGLISH BELOW ]
================================================================================

[ ESPAÑOL ]
-----------

### Descripción
Añade un trabajo secundario completo de reparto a domicilio a GTA VI (Modo Historia),
totalmente integrado con la interfaz nativa, blips, maletero físico, voces ambientales
y controles de teclado y mando (PS5 DualSense / Xbox).

### Características principales
- 194 locales de recogida reales (70 minimarkets y 124 restaurantes) marcados en el mapa.
- 245 edificios y viviendas reales repartidos por toda Leonida como puntos de entrega.
- Turno continuo: al entregar un pedido, se asigna automáticamente el siguiente local
  sin límite de tiempo hasta que decidas terminar el turno.
- Uniforme de trabajo opcional para Jason y Lucia (guarda y restaura tu ropa original
  automáticamente al empezar/terminar turno).
- Física de carga y vehículos: agarre a dos manos, carga/descarga en el maletero de
  coches y soporte para motos/scooters.
- Daño a la carga con barra de integridad en el HUD: los choques fuertes dañan el pedido
  (especialmente packs de botellas/cervezas) y afectan al pago final.
- Inmersión nativa: animación de llamar a la puerta, clientes NPC con voz ambiental
  nativa del juego, pago bancario oficial y sincronización automática de idioma (ES/EN).
- Progresión persistente con rangos (Novato -> Repartidor Express -> Repartidor VIP),
  rachas de entregas, propinas rápidas y pedidos VIP de mayor distancia y recompensa.

### Requisitos
- GTA VI PC (1.0.2.1) — SOLO Modo Historia / Offline.
- VISE (VI Script Extender 1.1 o superior) instalado y funcionando con soporte Luau
  (`plugins/vise-luau.asi`).

### Instalación (VODKA, Tequila, LarpCity, VIctory, Aura y otros runners con VISE)
1. Asegúrate de tener **VISE** instalado en tu runner (ejecutando `Install-VISE.cmd`
   del paquete oficial de VISE).
2. Extrae el archivo `.zip` de este mod.
3. Copia la carpeta `scripts/` dentro de la carpeta de tu runner, **junto al ejecutable
   del launcher** (NO dentro de la carpeta de archivos del juego):
   - **VODKA / VODKA RDNA:** junto a `vodka.exe` (ej. `...\VODKA\scripts\`)
   - **Tequila:** junto al ejecutable de Tequila (ej. `...\Tequila\scripts\`)
   - **LarpCity / CNF-Larp:** dentro de `Larp\bin\` (ej. `...\Larp\bin\scripts\`)
   - **VIctory / Aura / otros runners compatibles:** en la carpeta donde esté el `.exe`
     del runner y la carpeta `scripts\` creada por VISE.
4. Acepta combinar carpetas si Windows lo solicita. Verifica que queden colocados:
   - `scripts/food_delivery.luau`
   - `scripts/lib/food_delivery_locations.luau` (o en `scripts/` según el archivo zip)
   - `scripts/lib/food_delivery_dropoffs.luau` (o en `scripts/` según el archivo zip)
5. Inicia el juego. VISE carga el script automáticamente (incluso en caliente sin reiniciar).
   Si no aparece nada, revisa `vise.log` y comprueba que `plugins/vise-luau.asi` está activo.

### Controles
- Iniciar turno (a pie dentro de una tienda/restaurante):
  Mantener [X] (PS5) / [A] (Xbox) o mantener [X] / [E] (Teclado) durante 0.8 s.
- Recoger pedido / Abrir maletero / Guardar o sacar pedido:
  Prompt contextual nativo ([X]/[A] en mando o [E] en teclado).
- Entregar pedido en la puerta del cliente:
  Mantener [X] (PS5) / [A] (Xbox) o [X] / [E] (Teclado) durante 0.8 s.
- Finalizar turno limpiamente (entre entregas, conserva tu racha) o cancelar pedido activo:
  Mantener [○] (PS5) / [B] (Xbox) durante 1.2 s, o pulsar [Backspace] / [PgDn] (Teclado).
- [Home]: Volcar información de depuración en `vise.log`.
- [End]: Guardar coordenadas actuales de mostrador en `vise.log`.

### Desactivar o desinstalar
- Para desactivarlo sin borrarlo: mueve `food_delivery.luau` a `scripts/disabled/`.
- Para desinstalarlo: borra `food_delivery.luau`, `food_delivery_locations.luau` y
  `food_delivery_dropoffs.luau`.

### Créditos
Mod creado por r34mod.
No resubir sin permiso ni atribuirse la autoría del script.

================================================================================

[ ENGLISH ]
-----------

### Description
Adds a full Food & Drink Delivery side-job to GTA VI (Story Mode), seamlessly integrated
with native HUD prompts, map blips, physical vehicle trunks, ambient NPC speech, and
full controller (PS5 DualSense / Xbox) + keyboard support.

### Key Features
- 194 real pickup venues (70 convenience stores & 124 restaurants) marked on the map.
- 245 real urban buildings & residences across Leonida as delivery drop-offs.
- Continuous shift loop: after completing a delivery, the next nearby venue is assigned
  automatically with no countdown timer until you choose to end your shift.
- Optional work uniform for Jason & Lucia (automatically saves and restores your
  original outfit when starting/ending a shift).
- Physical cargo handling: two-handed carrying, opening/closing car trunks, plus full
  motorcycle/scooter support.
- Cargo integrity & HUD bar: hard vehicle impacts damage the order (beer/bottle packs
  are extra fragile) and affect your final payout.
- Native immersion: door-knocking animation, NPC customers with native ambient speech
  & game-controlled subtitles, native bank payouts, and automatic ES/EN language sync.
- Persistent progression with ranks (Rookie -> Express Courier -> VIP Courier), delivery
  streaks, fast-delivery tips, and high-paying VIP orders.

### Requirements
- GTA VI PC (1.0.2.1) — Single-Player / Story Mode ONLY.
- VISE (VI Script Extender 1.1 or newer) installed with Luau scripting enabled
  (`plugins/vise-luau.asi`).

### Installation (VODKA, Tequila, LarpCity, VIctory, Aura & other VISE runners)
1. Make sure **VISE** is installed on your runner (using the official `Install-VISE.cmd`).
2. Extract this mod's `.zip` archive.
3. Copy the `scripts/` folder into your runner directory, **next to the runner executable**
   (DO NOT place it inside the base game files folder):
   - **VODKA / VODKA RDNA:** next to `vodka.exe` (e.g. `...\VODKA\scripts\`)
   - **Tequila:** next to the Tequila executable (e.g. `...\Tequila\scripts\`)
   - **LarpCity / CNF-Larp:** inside `Larp\bin\` (e.g. `...\Larp\bin\scripts\`)
   - **VIctory / Aura / other VISE runners:** inside the folder containing the runner
     `.exe` and VISE's `scripts\` folder.
4. Merge folders if prompted. Make sure the following files are in place:
   - `scripts/food_delivery.luau`
   - `scripts/lib/food_delivery_locations.luau` (or directly in `scripts/` per archive)
   - `scripts/lib/food_delivery_dropoffs.luau` (or directly in `scripts/` per archive)
5. Launch the game. VISE loads `.luau` scripts automatically (with live hot-reload).
   If the mod does not appear, check `vise.log` and ensure `plugins/vise-luau.asi` is active.

### Controls
- Start shift (on foot inside any convenience store or restaurant):
  Hold [X] (PS5) / [A] (Xbox) or hold [X] / [E] (Keyboard) for 0.8 s.
- Pick up order / Open trunk / Stow or unload order:
  Native context prompt ([X]/[A] on gamepad or [E] on keyboard).
- Deliver order at customer's door:
  Hold [X] (PS5) / [A] (Xbox) or [X] / [E] (Keyboard) for 0.8 s.
- End shift cleanly (between orders — keeps your streak) or cancel active order:
  Hold [○] (PS5) / [B] (Xbox) for 1.2 s, or press [Backspace] / [PgDn] (Keyboard).
- [Home]: Dump debug diagnostics to `vise.log`.
- [End]: Save current counter coordinates to `vise.log`.

### Disable or Uninstall
- To disable temporarily: move `food_delivery.luau` into `scripts/disabled/`.
- To uninstall completely: delete `food_delivery.luau`, `food_delivery_locations.luau`,
  and `food_delivery_dropoffs.luau`.

### Credits
Mod created by r34mod.
Please do not re-upload without permission or claim credit for this script.