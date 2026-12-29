--!strict
-- ============================================================================
-- GTA VI PC (1.0.2.1 / VODKA + VISE 1.1) — Repartidor de Comida y Bebida
-- Script: K:\Juegos\VODKA\scripts\food_delivery.luau
-- ============================================================================
-- Mod de reparto a domicilio integrado con la interfaz, blips, maletero físico
-- y controles nativos de GTA VI (teclado + mando PS5 DualSense / Xbox).
--
-- Flujo del trabajo:
--   1. Fuera de turno: los locales de recogida aparecen marcados en verde en el
--      mapa de pausa y en el minimapa por proximidad ("Grocery Job" / "Delivery Job").
--   2. Solo al entrar físicamente en el radio de una zona de recogida aparece
--      el aviso contextual nativo para iniciar el pedido (mando o teclado).
--   3. Estado PICKUP_PACKAGE: el paquete físico aparece en el mostrador/interior
--      de la tienda (`pickupCoords` o respaldo seguro a ~1.5 m) y el jugador
--      debe acercarse y recogerlo físicamente a dos manos.
--   4. Al acercarse a la parte trasera del vehículo aparece el prompt contextual
--      nativo del maletero; al pulsarlo, el maletero se abre físicamente, guarda
--      la bolsa dentro y se cierra.
--   5. Se crea el blip amarillo de vivienda + ruta GPS nativa hacia el cliente
--      y arranca el tiempo límite para conseguir propina rápida.
--   6. Al llegar y bajar del vehículo, el prompt del maletero permite abrirlo y
--      sacar la bolsa para entregarla en la puerta y cobrar tarifa base + propina.
--   7. Tras cobrar, se limpia el blip de entrega y vuelven a mostrarse las zonas
--      verdes en el mapa para encadenar otro pedido acudiendo a cualquier tienda.
--
-- Controles nativos (PS5 DualSense / Xbox / Teclado):
--   Acción contextual (INPUT_CONTEXT / botón del prompt nativo) :
--       Iniciar pedido en tienda | Recoger paquete del mostrador | Maletero | Entregar
--   Mantener Cruceta Izquierda / acción secundaria (1.2 s) o [Backspace]/[PgDn] :
--       Cancelar el pedido activo de forma limpia
--   [Home] : Depuración completa + coordenadas listas para pegar en pickupCoords
--   [End]  : Guardar coordenadas actuales de mostrador/tienda en vise.log
-- ============================================================================

local WorldNav = require("world_nav")
local MissionFlow = require("mission_flow")
local NpcDirector = require("npc_director")
local ViseHelpers = require("vise_helpers")
local WorldHelpers = require("world_helpers")
local Prompt = require("prompt_helpers")
local GameUI = require("game_ui")
local StoreLocations = require("food_delivery_locations")
local DropoffLocations = require("food_delivery_dropoffs")

-- ----------------------------------------------------------------------------
-- Tablas de subsistemas (mantiene las variables locales raíz muy por debajo
-- del límite de 200 registros de Luau y reduce los upvalues por cierre)
-- ----------------------------------------------------------------------------
local CFG: any = {}
local L10n: any = {}
local Data: any = {}
local State: any = {}
local Controls: any = {}
local Hud: any = {}
local Entity: any = {}
local Uniform: any = {}
local Cargo: any = {}
local Prog: any = {}
local Blips: any = {}
local Customer: any = {}
local Job: any = {}

-- Distancia horizontal 2D pura (ignora completamente el eje Z)
function Entity.dist_2d_xy(ax: number, ay: number, bx: number, by: number): number
    local dx = ax - bx
    local dy = ay - by
    return math.sqrt(dx * dx + dy * dy)
end

-- Semilla aleatoria segura en el sandbox de VISE Luau (`os` no está expuesto en el sandbox):
--   1. Al cargar: entropía única de puntero de tabla vía `vise.joaat(tostring({}))`.
--   2. En el primer tick con natives activas: mezcla con `MISC::GET_GAME_TIMER`.
State.rng_seeded_from_game = false
function State.seed_rng_initial()
    local entropy = 0
    if type(vise) == "table" and type(vise.joaat) == "function" then
        entropy = vise.joaat(tostring({}) .. tostring(StoreLocations))
    end
    if entropy == 0 then
        entropy = 1337901
    end
    pcall(math.randomseed, entropy)
end

function State.seed_rng_from_game_timer()
    if State.rng_seeded_from_game or not vise.native.available() then
        return
    end
    State.rng_seeded_from_game = true
    local ok, ms = pcall(vise.native.call, "MISC::GET_GAME_TIMER", "->i32")
    local salt = if type(vise.joaat) == "function" then vise.joaat(tostring({})) else 0
    if ok and type(ms) == "number" then
        pcall(math.randomseed, math.abs(ms) + (salt % 100000))
    end
end

State.seed_rng_initial()

-- ----------------------------------------------------------------------------
-- Configuración general (idioma automático ES/EN y logs de depuración)
-- ----------------------------------------------------------------------------
CFG.LANGUAGE_OVERRIDE = "auto" -- "auto" = idioma real de GTA VI | "es" | "en"
CFG.DEBUG_LOGS = false -- false = consola limpia en uso normal ([Home] y [End] siguen activos siempre)

-- ----------------------------------------------------------------------------
-- Sistema de localización ES / EN sincronizado con LOCALIZATION::GET_CURRENT_LANGUAGE
-- Códigos de idioma RAGE: 4 = Español (España), 11 = Español (Latinoamérica), resto = Inglés
-- ----------------------------------------------------------------------------
type LangCode = "es" | "en"

L10n.STRINGS = {
    es = {
        -- Prompts nativos
        prompt_start = "EMPEZAR REPARTO — MANTENER X (%s)",
        prompt_pickup = "RECOGER PEDIDO",
        prompt_trunk_stow = "GUARDAR PEDIDO EN EL MALETERO",
        prompt_trunk_open_stow = "ABRIR MALETERO Y GUARDAR PEDIDO",
        prompt_bike_stow = "GUARDAR PEDIDO EN LA MOTO",
        prompt_trunk_unload = "SACAR PEDIDO DEL MALETERO",
        prompt_trunk_open_unload = "ABRIR MALETERO Y SACAR PEDIDO",
        prompt_bike_unload = "SACAR PEDIDO DE LA MOTO",
        prompt_deliver = "ENTREGAR PEDIDO (MANTENER X)",
        -- Blips y HUD
        blip_order = "Pedido",
        blip_delivery = "Entrega",
        hud_time = "TIEMPO",
        hud_cargo = "PEDIDO",
        -- Toasts / Notificaciones
        toast_new_order = "Nuevo pedido",
        toast_new_order_vip = "Nuevo pedido VIP",
        toast_new_order_body = "Entrega en %.1f km — Tiempo: %s | %s (%s).",
        toast_trunk_loaded_title = "Maletero cargado",
        toast_trunk_loaded_body = "Conduce hasta el punto de entrega marcado en el GPS.",
        toast_bike_loaded_title = "Pedido asegurado",
        toast_bike_loaded_body = "Conduce hasta el punto de entrega marcado en el GPS.",
        toast_veh_required_title = "Vehículo requerido",
        toast_veh_required_body = "Acércate a un coche o moto para guardar el pedido.",
        toast_cargo_title = "Estado del pedido",
        toast_cargo_damaged_light = "¡Cuidado! El golpe ha sacudido el pedido (%d%%).",
        toast_cargo_damaged_heavy = "Pedido muy dañado (%d%%). Conduce con cuidado.",
        toast_cargo_damaged_beer = "¡Las botellas están recibiendo golpes! Integridad: %d%%.",
        toast_cargo_critical = "¡Pedido al límite (%d%%)! Un golpe más lo arruinará.",
        toast_cargo_critical_beer = "¡Botellas casi rotas (%d%%)! Un choque más arruinará el pedido.",
        toast_cargo_ruined_title = "Pedido arruinado",
        toast_cargo_ruined_reason = "El pedido quedó destrozado por los golpes.",
        toast_time_1min_title = "Tiempo límite",
        toast_time_1min_body = "Queda 1 minuto para completar la entrega.",
        toast_time_20s_title = "¡Date prisa!",
        toast_time_20s_body = "Quedan 20 segundos antes de que caduque el pedido.",
        toast_order_expired_title = "Pedido caducado",
        toast_order_expired_reason = "Pedido caducado / fuera de tiempo.",
        toast_order_expired_streak = "%s Racha reiniciada a 0 (antes: %d).",
        toast_order_cancelled_title = "Reparto cancelado",
        toast_order_cancelled_body = "Pedido cancelado. Entregas completadas: %d ($%d).",
        toast_order_cancelled_streak = "Pedido cancelado. Racha reiniciada a 0. Entregas: %d ($%d).",
        toast_next_pickup_title = "Siguiente pedido",
        toast_next_pickup_body = "Ve a %s (%.1f km) · Mantén ○ / B / Backspace para terminar turno.",
        toast_shift_ended_title = "Turno finalizado",
        toast_shift_ended_body = "%d entregas · $%d ganados.",
        toast_shift_ended_streak = "%d entregas · $%d ganados · Racha conservada: %d.",
        toast_delivery_done_title = "Entrega completada",
        toast_delivery_rank_streak = "%s · Racha: %d",
        toast_delivery_tip_rank_streak = "Propina rápida incluida · %s · Racha: %d",
        toast_delivery_vip_rank_streak = "Pedido VIP · %s · Racha: %d",
        toast_delivery_vip_tip_rank_streak = "Pedido VIP · Propina rápida · %s · Racha: %d",
        toast_delivery_simple_tip = "Propina rápida incluida.",
        toast_delivery_simple_base = "Tarifa estándar abonada.",
        toast_delivery_fallback_cash = "+$%d · %s",
        toast_rank_up_title = "¡Subiste de rango: %s!",
        toast_incapacitated = "Has quedado incapacitado",
        toast_coords_err = "No se pudieron leer las coordenadas del jugador",
        hint_debug_title = "Depuración Reparto",
        hint_debug_body = "Estado, coordenadas y blips volcados en vise.log.",
        hint_coords_title = "Coordenadas de mostrador",
        hint_coords_body = "pickupCoords guardadas en vise.log.",
        -- Rangos y desbloqueos
        rank_novato_name = "Novato",
        rank_novato_hint = "Pedidos estándar cercanos (0.4 – 1.2 km) desbloqueados.",
        rank_express_name = "Repartidor Express",
        rank_express_hint = "Rutas medias/largas (1.2 – 2.8 km), mejor pago base (+15%) y +15% de propina desbloqueados.",
        rank_vip_name = "Repartidor VIP",
        rank_vip_hint = "Pedidos grandes VIP (2.8 – 5.5 km), más tiempo límite y +30% de propina desbloqueados.",
        -- Catálogo de pedidos
        item_hot_food_box = "Caja de comida caliente",
        item_meal_box = "Caja de menú a domicilio",
        item_thermal_bag = "Bolsa térmica de pedido",
        item_fastfood_bag = "Bolsa cerrada de comida rápida",
        item_ecola_pack = "Pack de latas eCola",
        item_sprunk_pack = "Pack de latas Sprunk",
        item_azteca_pack = "Pack de latas Azteca Gold",
        item_piswasser_pack = "Pack de cervezas Pißwasser",
        item_barracho_pack = "Pack de cervezas Barracho",
        item_piswasser_crate = "Caja de botellas Pißwasser",
        item_pizza_box = "Caja de pizza 24/7",
        item_247_bag = "Bolsa cerrada de comida 24/7",
        item_pantry_box = "Caja de despensa 24/7",
        item_vip_catering = "Lote VIP de catering para fiesta",
        item_vip_beer = "Lote VIP de cervezas Pißwasser",
        item_vip_cans = "Lote VIP de latas para evento",
    },
    en = {
        -- Native prompts
        prompt_start = "START DELIVERY — HOLD X (%s)",
        prompt_pickup = "PICK UP ORDER",
        prompt_trunk_stow = "STOW ORDER IN TRUNK",
        prompt_trunk_open_stow = "OPEN TRUNK & STOW ORDER",
        prompt_bike_stow = "STOW ORDER ON BIKE",
        prompt_trunk_unload = "TAKE ORDER FROM TRUNK",
        prompt_trunk_open_unload = "OPEN TRUNK & TAKE ORDER",
        prompt_bike_unload = "TAKE ORDER FROM BIKE",
        prompt_deliver = "DELIVER ORDER (HOLD X)",
        -- Blips & HUD
        blip_order = "Order",
        blip_delivery = "Delivery",
        hud_time = "TIME",
        hud_cargo = "ORDER",
        -- Toasts / Notifications
        toast_new_order = "New Delivery",
        toast_new_order_vip = "New VIP Delivery",
        toast_new_order_body = "Deliver in %.1f km — Time: %s | %s (%s).",
        toast_trunk_loaded_title = "Trunk Loaded",
        toast_trunk_loaded_body = "Drive to the delivery drop-off marked on your GPS.",
        toast_bike_loaded_title = "Order Secured",
        toast_bike_loaded_body = "Ride to the delivery drop-off marked on your GPS.",
        toast_veh_required_title = "Vehicle Required",
        toast_veh_required_body = "Walk up to a car or bike to stow the order.",
        toast_cargo_title = "Order Condition",
        toast_cargo_damaged_light = "Watch out! That hit jostled the order (%d%%).",
        toast_cargo_damaged_heavy = "Order badly damaged (%d%%). Drive carefully.",
        toast_cargo_damaged_beer = "The bottles are taking hits! Integrity: %d%%.",
        toast_cargo_critical = "Order nearly ruined (%d%%)! One more hit will destroy it.",
        toast_cargo_critical_beer = "Bottles nearly shattered (%d%%)! One more crash will ruin the order.",
        toast_cargo_ruined_title = "Order Ruined",
        toast_cargo_ruined_reason = "The order was ruined from impacts.",
        toast_time_1min_title = "Time Limit",
        toast_time_1min_body = "1 minute left to complete the delivery.",
        toast_time_20s_title = "Hurry Up!",
        toast_time_20s_body = "20 seconds left before the order expires.",
        toast_order_expired_title = "Order Expired",
        toast_order_expired_reason = "Order expired / out of time.",
        toast_order_expired_streak = "%s Streak reset to 0 (was: %d).",
        toast_order_cancelled_title = "Delivery Cancelled",
        toast_order_cancelled_body = "Order cancelled. Completed deliveries: %d ($%d).",
        toast_order_cancelled_streak = "Order cancelled. Streak reset to 0. Deliveries: %d ($%d).",
        toast_next_pickup_title = "Next Order",
        toast_next_pickup_body = "Head to %s (%.1f km) · Hold ○ / B / Backspace to end shift.",
        toast_shift_ended_title = "Shift Ended",
        toast_shift_ended_body = "%d deliveries · $%d earned.",
        toast_shift_ended_streak = "%d deliveries · $%d earned · Streak kept: %d.",
        toast_delivery_done_title = "Delivery Complete",
        toast_delivery_rank_streak = "%s · Streak: %d",
        toast_delivery_tip_rank_streak = "Fast tip included · %s · Streak: %d",
        toast_delivery_vip_rank_streak = "VIP Order · %s · Streak: %d",
        toast_delivery_vip_tip_rank_streak = "VIP Order · Fast tip · %s · Streak: %d",
        toast_delivery_simple_tip = "Fast tip included.",
        toast_delivery_simple_base = "Standard fare paid.",
        toast_delivery_fallback_cash = "+$%d · %s",
        toast_rank_up_title = "Rank Up: %s!",
        toast_incapacitated = "You were incapacitated",
        toast_coords_err = "Could not read player coordinates",
        hint_debug_title = "Delivery Debug",
        hint_debug_body = "State, coordinates, and blips dumped to vise.log.",
        hint_coords_title = "Counter Coordinates",
        hint_coords_body = "pickupCoords saved to vise.log.",
        -- Ranks & unlocks
        rank_novato_name = "Rookie",
        rank_novato_hint = "Standard nearby deliveries (0.4 – 1.2 km) unlocked.",
        rank_express_name = "Express Courier",
        rank_express_hint = "Longer routes (1.2 – 2.8 km), higher base pay (+15%), and +15% tip bonus unlocked.",
        rank_vip_name = "VIP Courier",
        rank_vip_hint = "Large VIP orders (2.8 – 5.5 km), extra time limit, and +30% tip bonus unlocked.",
        -- Order catalog
        item_hot_food_box = "Hot Food Delivery Box",
        item_meal_box = "Takeout Meal Box",
        item_thermal_bag = "Thermal Delivery Bag",
        item_fastfood_bag = "Sealed Fast-Food Bag",
        item_ecola_pack = "eCola Can Pack",
        item_sprunk_pack = "Sprunk Can Pack",
        item_azteca_pack = "Azteca Gold Can Pack",
        item_piswasser_pack = "Pißwasser Beer Pack",
        item_barracho_pack = "Barracho Beer Pack",
        item_piswasser_crate = "Pißwasser Beer Crate",
        item_pizza_box = "24/7 Pizza Box",
        item_247_bag = "Sealed 24/7 Food Bag",
        item_pantry_box = "24/7 Grocery Box",
        item_vip_catering = "VIP Party Catering Box",
        item_vip_beer = "VIP Pißwasser Beer Crate",
        item_vip_cans = "VIP Event Can Pack",
    },
}

L10n.active_lang = if CFG.LANGUAGE_OVERRIDE == "es" or CFG.LANGUAGE_OVERRIDE == "en" then CFG.LANGUAGE_OVERRIDE else "en"
L10n.language_synced = CFG.LANGUAGE_OVERRIDE ~= "auto"

function L10n.detect_game_language(): LangCode
    if CFG.LANGUAGE_OVERRIDE == "es" or CFG.LANGUAGE_OVERRIDE == "en" then
        L10n.active_lang = CFG.LANGUAGE_OVERRIDE
        L10n.language_synced = true
        return L10n.active_lang
    end
    if vise.native.available() and vise.native.resolve("LOCALIZATION::GET_CURRENT_LANGUAGE") ~= nil then
        local ok, lang_val = pcall(vise.native.call, "LOCALIZATION::GET_CURRENT_LANGUAGE", "->u32")
        if ok and type(lang_val) == "number" then
            -- En GTA VI 1.0.2.1 LOCALIZATION::GET_CURRENT_LANGUAGE devuelve el hash JOAAT32 del código ISO
            -- (p. ej. joaat("en") = 0x08659ED8, joaat("es") = 0xC15B10C4); aceptamos también IDs clásicos 4 y 11.
            local is_es = lang_val == 4
                or lang_val == 11
                or lang_val == vise.joaat("es")
                or lang_val == vise.joaat("es-es")
                or lang_val == vise.joaat("es_es")
                or lang_val == vise.joaat("es-mx")
                or lang_val == vise.joaat("es_mx")
                or lang_val == vise.joaat("spanish")
            L10n.active_lang = if is_es then "es" else "en"
            L10n.language_synced = true
            vise.log(string.format(
                "[food_delivery] Idioma sincronizado / Active language: %s (native_lang=0x%08X, override=%s)",
                L10n.active_lang,
                lang_val,
                CFG.LANGUAGE_OVERRIDE
            ))
            return L10n.active_lang
        end
    end
    return L10n.active_lang
end

local function T(key: string, ...: any): string
    local tbl = L10n.STRINGS[L10n.active_lang] or L10n.STRINGS.en
    local tmpl = tbl[key] or L10n.STRINGS.en[key] or key
    if select("#", ...) > 0 then
        local ok, formatted = pcall(string.format, tmpl, ...)
        if ok and type(formatted) == "string" then
            return formatted
        end
    end
    return tmpl
end

L10n.detect_game_language()

-- ----------------------------------------------------------------------------
-- Constantes nativas y ajustes rápidos (GTA VI 1.0.2.1)
-- ----------------------------------------------------------------------------
CFG.PAD_PLAYER_CONTROL = 0
CFG.INPUT_CONTEXT = 0xB73BCA77 -- joaat("INPUT_CONTEXT") — acción contextual (recoger paquete / maletero / entregar)
CFG.INPUT_SPRINT = 0x8FFC75D6 -- sprint (se bloquea en tienda al mantener X para no correr contra el mostrador)

-- Inicio de turno / interacción por pulsación mantenida en X (PS5 Cruz / Xbox A) o teclado PC (X / E)
CFG.START_JOB_HOLD_TIME = 0.8 -- segundos manteniendo pulsado para iniciar el reparto
CFG.START_JOB_KEY_PC = 0x58 -- Tecla principal en PC: 0x58 = 'X'
CFG.START_JOB_KEY_PC_ALT = 0x45 -- Tecla alternativa en PC: 0x45 = 'E'
type PadControlEntry = {
    name: string,
    hash: number,
}
Data.START_JOB_PAD_CONTROLS = {
    { name = "INPUT_SPRINT", hash = 0x8FFC75D6 }, -- X (Cruz PS5) / A (Xbox) en gameplay a pie
    { name = "INPUT_TALK", hash = 0x7DCA9C75 }, -- X (Cruz PS5) / A (Xbox) cerca de NPCs / GREET
    { name = "INPUT_SCRIPT_RDOWN", hash = 0x37933367 }, -- X (Cruz PS5) / A (Xbox) en scripts
    { name = "GAME_MENU_ACCEPT", hash = 0x43DBF61F }, -- X (Cruz PS5) / A (Xbox) en menús
    { name = "INPUT_FRONTEND_ACCEPT", hash = 0xC7B5340A }, -- X (Cruz PS5) / A (Xbox) frontend
}
-- Finalizar turno / cancelar pedido en mando: mantener ○ (PS5) / B (Xbox)
Data.CANCEL_PAD_CONTROLS = {
    { name = "INPUT_FRONTEND_CANCEL", hash = 0x156F7119 }, -- ○ (PS5) / B (Xbox) cancelar frontend
    { name = "INPUT_GAME_MENU_CANCEL", hash = 0x308588E6 }, -- ○ (PS5) / B (Xbox) volver menú (ui_kit_game.luau)
    { name = "INPUT_SCRIPT_RRIGHT", hash = 0x22A3B800 }, -- ○ (PS5) / B (Xbox) botón este en scripts
    { name = "INPUT_MELEE_ATTACK_LIGHT", hash = 0xA1ABB953 }, -- ○ (PS5) / B (Xbox) a pie
}
-- Controles extra monitoreados en el log temporal de depuración dentro de tienda
Data.DEBUG_STORE_PAD_WATCH = {
    { name = "INPUT_SPRINT(X/A)", hash = 0x8FFC75D6 },
    { name = "INPUT_TALK(X/A)", hash = 0x7DCA9C75 },
    { name = "INPUT_SCRIPT_RDOWN(X/A)", hash = 0x37933367 },
    { name = "GAME_MENU_ACCEPT(X/A)", hash = 0x43DBF61F },
    { name = "INPUT_FRONTEND_ACCEPT(X/A)", hash = 0xC7B5340A },
    { name = "INPUT_CONTEXT", hash = 0xB73BCA77 },
    { name = "INPUT_JUMP(Square/X)", hash = 0xD9D0E1C0 },
    { name = "INPUT_SCRIPT_RLEFT(Square/X)", hash = 0xA4DB0458 },
    { name = "INPUT_ENTER(Triangle/Y)", hash = 0xCEFD9220 },
}

-- Teclas de teclado
CFG.VK_E = 0x45 -- Interactuar (recoger paquete / maletero / entregar)
CFG.VK_BACK = 0x08 -- Backspace: cancelar pedido activo en teclado
CFG.VK_PGDN = 0x22 -- PgDn: alternativa para cancelar pedido activo en teclado
CFG.VK_END = 0x23 -- Guardar coordenadas actuales en vise.log
CFG.VK_HOME = 0x24 -- Volcado de depuración en vise.log

-- ============================================================================
-- Ajuste rápido de agarre por tipo de pedido (guardar en caliente para afinar)
--   bone_tag = 0     -> raíz del ped (ejes rectos: X=der, Y=delante, Z=arriba)
--   bone_tag = 24818 -> SKEL_Spine3 (pecho) | 11816 -> SKEL_Pelvis
--   bone_tag = 57005 -> SKEL_R_Hand (mano der.) | 18905 -> SKEL_L_Hand (mano izq.)
-- ============================================================================
-- 1) CAJA (mlm1.c / saharadelivery.c -> config nativo 0xDB25C84A = -618280886)
CFG.CARRY_BONE_TAG = 0
CFG.CARRY_OFFSET_X = 0.00 -- centrado entre ambas manos
CFG.CARRY_OFFSET_Y = 0.42 -- delante del pecho/abdomen
CFG.CARRY_OFFSET_Z = 0.12 -- altura pecho/abdomen
CFG.CARRY_ROT_X = 0.00 -- pitch (rad)
CFG.CARRY_ROT_Y = 0.00 -- roll (rad)
CFG.CARRY_ROT_Z = 0.00 -- yaw (rad; 1.5708 gira 90°)

-- 2) BOLSA (carrydata.zmt -> prop_am_con_bag_player_grocery_01a, config nativo 0x1747DD87 = 390585735)
CFG.BAG_BONE_TAG = 57005 -- SKEL_R_Hand (mano derecha; 0 para raíz del ped)
CFG.BAG_OFFSET_X = 0.14
CFG.BAG_OFFSET_Y = 0.02
CFG.BAG_OFFSET_Z = -0.22
CFG.BAG_ROT_X = 0.00
CFG.BAG_ROT_Y = 0.00
CFG.BAG_ROT_Z = 0.00

-- 3) PACK DE CERVEZAS (carrydata.zmt -> 6-packs 0x54715E90 = 1416715920 | vanloadrobbery.c -> crate 0x0D46CA60 = 222743136)
CFG.BEER_BONE_TAG = 0 -- 0 = raíz del ped (ejes rectos) | 57005 = SKEL_R_Hand
CFG.BEER_OFFSET_X = 0.24 -- junto a la mano/cadera derecha sin atravesar el cuerpo
CFG.BEER_OFFSET_Y = 0.28
CFG.BEER_OFFSET_Z = -0.10
CFG.BEER_ROT_X = 0.00
CFG.BEER_ROT_Y = 0.00
CFG.BEER_ROT_Z = 1.5708 -- 90° alineado con el cuerpo

-- NPC cliente en el punto de entrega (cambia a false para desactivarlo rápido en pruebas)
CFG.ENABLE_CUSTOMER_NPC = true
CFG.CUSTOMER_SPAWN_RADIUS_M = 60.0 -- Spawn del cliente al acercarse a <= 60.0 m (2D) para que ya esté visible al llegar
CFG.CUSTOMER_MODEL_LOAD_TIMEOUT_S = 5.0 -- Tiempo máximo de espera a STREAMING::HAS_MODEL_LOADED antes de reintentar
CFG.CUSTOMER_REACT_DURATION_S = 3.8 -- Segundos para ver la reacción y escuchar el diálogo nativo antes de despedirse
CFG.CUSTOMER_SCENARIO_WAIT = 0xA98783F1 -- Escenario de espera de pie verificado en mlm1.c / mlm2.c
CFG.CUSTOMER_SCENARIO_THANKS = 0x240964F6 -- Escenario de saludo/recepción verificado en mlm2.c L5187
-- Diálogo ambiental nativo del NPC cliente (Opción A: voz real del ped + subtítulos nativos del motor)
-- Struct T2540 (96 bytes) y contextos registrados verificados en GTA VI 1.0.2.1 (`smuggler.c` + `audio.rpf/core.metadata.rpf`).
CFG.SPEECH_PARAMS_FORCE_HASH = vise.joaat("SPEECH_PARAMS_FORCE")
CFG.SPEECH_PARAMS_STANDARD_HASH = vise.joaat("SPEECH_PARAMS_STANDARD")
Data.CUSTOMER_SPEECH_CONTEXTS_FAST = {
    "GENERIC_CHEER",
    "GENERIC_THANKS",
    "CHEERS",
    "GENERIC_YES",
    "GENERIC_HOWS_IT_GOING",
}
Data.CUSTOMER_SPEECH_CONTEXTS_NORMAL = {
    "GENERIC_THANKS",
    "CHEERS",
    "GENERIC_HOWS_IT_GOING",
    "GENERIC_YES",
}
Data.CUSTOMER_SPEECH_CONTEXTS_BARELY = {
    "GENERIC_THANKS",
    "APOLOGY_NO_TROUBLE",
    "GENERIC_YES",
    "GENERIC_WHATEVER",
}
-- Pool inicial de hashes 64-bit de civiles reales de GTA VI 1.0.2.1 (0x69BE63292F881387 verificado en vivo en 0.05 s);
-- además el script recolecta automáticamente más hashes de peatones humanos vivos de Leonida en tiempo de ejecución.
CFG.CUSTOMER_FALLBACK_HASH = "0x69BE63292F881387" -- vise-validate: model-hash
Data.VERIFIED_GTA6_CUSTOMER_HASHES = {
    "0x69BE63292F881387", -- vise-validate: model-hash
}

-- ============================================================================
-- Uniforme de repartidor opcional (sistema nativo Outfit Collection de GTA VI 1.0.2.1)
-- GTA VI ya no usa los índices `SET_PED_COMPONENT_VARIATION` / `SET_PED_PROP_INDEX` de GTA V;
-- en su lugar usa colecciones de prendas MetaPed (`MISC::_COPY_PED_OUTFIT_TO_COLLECTION`,
-- `MISC::_COPY_PED_BASE_OUTFIT_TO_COLLECTION`, `MISC::_INSERT_OUTFIT_COLLECTION_ITEM`,
-- `VISE::_LOAD_OUTFIT_COLLECTION` e `INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED`).
--
-- Prendas verificadas en GTA VI 1.0.2.1 (extraídas de `WorldOutfits_places.txt` / `WardrobeStudio`):
--   Jason — "Delivery Driver (Food 1)" (Pizza Pete) por defecto.
--     Alternativas listas para pegar en `UNIFORM_OUTFITS.jason`:
--       * Delivery Driver (Food 2): { 0x842CA470, 0xA7B60A15, 0xAD6FC079, 0xADEC6969, 0xF972E5ED, 0xFB268BFD }
--       * Pizza Staff (Homeslice):  { 0x2FCFF3D3, 0x342DFD94, 0xAC2B4A2C, 0xB13BA79C, 0xBCE0019A, 0xC6044FE3, 0xCAD8B7F8, 0xEF465CC8, 0xF8B2FF05 }
--       * Burger Shot Staff (2):    { 0x46F4C1E6, 0x4FBDA035, 0xC6044FE3, 0xEF465CC8 }
--   Lucia — "Pizza Staff (Homeslice 1)" por defecto.
--     Alternativas listas para pegar en `UNIFORM_OUTFITS.lucia`:
--       * Burger Shot Staff (2):         { 0x132CD034, 0x1CF02F44, 0xA3134C5F, 0xB5230E51 }
--       * Fast Food Staff (Milk King 1): { 0x2CDDFCE1, 0x3CC36FBF, 0x744E0943, 0x9A149CA4, 0xBAA5E93E, 0xDCAAC134, 0xE6C0349B }
--       * Convenience Store Clerk (2):   { 0x2DD1A925, 0x4DCB2313, 0x9603BA70, 0xA3134C5F, 0xBECE6734, 0xC63E1353, 0xDCB7DA30, 0xD34DCC8B, 0xF7DBF36F }
--       * Hi-Vis Vest & Polo:            { 0x01BC03A5, 0x41242BBF, 0x48B8A71D, 0x608A61D2, 0x8E3CC931, 0x8F60C264, 0x9E317E0F }
-- Pulsa [Home] con cualquier conjunto puesto para volcar sus hashes listos en `vise.log`.
-- ============================================================================
CFG.ENABLE_WORK_UNIFORM = true
CFG.CHAR_HASH_JASON = 0x072B3FF4 -- verificado en wardrobe_shop.luau
CFG.CHAR_HASH_LUCIA = 0xD058819F -- verificado en wardrobe_shop.luau
CFG.BODY_MALE_HASH = 0x28B9713F -- cuerpo/brazos base Jason (wardrobe_shop.luau:1287)
CFG.BODY_FEMALE_HASH = 0xF31883A7 -- cuerpo/brazos base Lucia (wardrobe_shop.luau:1288)
CFG.DEFAULT_OUTFIT_VARIANT = 0x44E21C90 -- verificado en wardrobe_shop.luau y WorldOutfits.asi
CFG.UNIFORM_LOAD_TIMEOUT_S = 5.0

Data.UNIFORM_OUTFITS = {
    jason = {
        name = "Delivery Driver (Food 1)",
        pieces = { 0x12CD39F1, 0x1428BF38, 0x1BCE3541, 0x89F03361, 0xAEFE633D, 0xC4576C9E },
    },
    lucia = {
        name = "Pizza Staff (Homeslice 1)",
        pieces = { 0x07CCA3DD, 0x2ABA46FD, 0x57051E59, 0x64DD8788, 0x7B61B77C, 0x83A11ECB, 0xA3134C5F, 0xCE9C15E8, 0xDDD353A7 },
    },
}

-- ============================================================================
-- Daño a la carga (solo durante `drive_to_drop`) y animación de llamar a la puerta
-- Natives verificadas en GTA VI 1.0.2.1:
--   - Impactos: `ENTITY::GET_ENTITY_SPEED` ("h->f32"), `VEHICLE::GET_VEHICLE_BODY_HEALTH` ("h->f32"),
--               `ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING` ("h->b")
--   - Llamar a la puerta: `STREAMING::REQUEST_ANIM_DICT` ("u32->"), `STREAMING::HAS_ANIM_DICT_LOADED` ("u32->b"),
--               reproducción upper-body vía `vise.anim.play` / `vise.anim.stop` con clip real de `anim.rpf`:
--               dict `"gameplay@interaction_prop@ambient@door_knocking@rh@var_01"`, clip `"rf_enter"`
--   - Sonido sutil de timbre/aviso: `VISE::_PHONE_PLAY_SOUND` ("u32->b", 0x175D347A)
-- ============================================================================
CFG.ENABLE_CARGO_DAMAGE = true
CFG.CARGO_IMPACT_COOLDOWN_S = 1.2
CFG.CARGO_DELTA_SPEED_MIN_MPS = 5.5 -- caída brusca de velocidad en un tick (~20 km/h)
CFG.CARGO_BODY_HEALTH_DROP_MIN = 18.0 -- pérdida súbita de salud de carrocería
CFG.CARGO_DAMAGE_MIN_PCT = 8.0
CFG.CARGO_DAMAGE_MAX_PCT = 28.0
CFG.CARGO_FRAGILE_BEER_MULT = 1.35 -- multiplicador extra para packs de cervezas/botellas

CFG.ENABLE_DOOR_KNOCK_ANIM = true
CFG.DOOR_KNOCK_DURATION_S = 1.65
CFG.DOOR_KNOCK_LOAD_TIMEOUT_S = 0.55
CFG.DOOR_KNOCK_SOUND_DELAY_S = 0.35
CFG.DOOR_KNOCK_ANIM_DICT = "gameplay@interaction_prop@ambient@door_knocking@rh@var_01"
CFG.DOOR_KNOCK_ANIM_CLIP = "rf_enter"
CFG.DOOR_KNOCK_SOUND_CUE = 0x175D347A

-- ============================================================================
-- Sistema de progresión, rangos de repartidor y rachas (configurable)
-- Cambia ENABLE_PROGRESSION a false para desactivar todo el sistema rápido.
-- ============================================================================
CFG.ENABLE_PROGRESSION = true
CFG.STREAK_BONUS_PER_STEP = 0.05 -- +5% de bonus a la propina base por cada entrega seguida
CFG.STREAK_BONUS_MAX = 0.30 -- Tope máximo del bonus de racha (+30%)
CFG.PROGRESSION_BASE_TIP_REF = 30 -- Base de referencia para calcular bonus de rango/racha incluso sin propina rápida
CFG.XP_BASE_PER_DELIVERY = 25 -- Reputación/XP base por entrega completada
CFG.XP_FAST_BONUS = 15 -- Reputación/XP extra por entregar rápido
CFG.XP_VIP_BONUS = 20 -- Reputación/XP extra por pedidos VIP

CFG.PROGRESSION_KEY_COMPLETED = "food_delivery_completed"
CFG.PROGRESSION_KEY_REPUTATION = "food_delivery_reputation"
CFG.PROGRESSION_KEY_STREAK = "food_delivery_streak"

type DeliveryRank = {
    id: string,
    name_key: string,
    minDeliveries: number,
    basePayMult: number,
    tipBonusPct: number,
    minRouteDistM: number,
    maxRouteDistM: number,
    extraTimeS: number,
    unlocksVip: boolean,
    unlock_key: string,
}

-- Rangos de distancia de entrega en metros (1 km = 1000 m) según el rango actual
type RankDistanceRange = {
    minDist: number,
    maxDist: number,
}

Data.RANK_DISTANCE_RANGES = {
    novato = { minDist = 400.0, maxDist = 1200.0 },   -- 0.4 km – 1.2 km
    express = { minDist = 1200.0, maxDist = 2800.0 }, -- 1.2 km – 2.8 km
    vip = { minDist = 2800.0, maxDist = 5500.0 },     -- 2.8 km – 5.5 km
}

-- Historial de los últimos destinos entregados para evitar repeticiones consecutivas
CFG.RECENT_DELIVERY_HISTORY_SIZE = 5

Data.DELIVERY_RANKS = {
    {
        id = "novato",
        name_key = "rank_novato_name",
        minDeliveries = 0,
        basePayMult = 1.00,
        tipBonusPct = 0.00,
        minRouteDistM = Data.RANK_DISTANCE_RANGES.novato.minDist,
        maxRouteDistM = Data.RANK_DISTANCE_RANGES.novato.maxDist,
        extraTimeS = 0,
        unlocksVip = false,
        unlock_key = "rank_novato_hint",
    },
    {
        id = "express",
        name_key = "rank_express_name",
        minDeliveries = 5,
        basePayMult = 1.15,
        tipBonusPct = 0.15,
        minRouteDistM = Data.RANK_DISTANCE_RANGES.express.minDist,
        maxRouteDistM = Data.RANK_DISTANCE_RANGES.express.maxDist,
        extraTimeS = 20,
        unlocksVip = false,
        unlock_key = "rank_express_hint",
    },
    {
        id = "vip",
        name_key = "rank_vip_name",
        minDeliveries = 15,
        basePayMult = 1.35,
        tipBonusPct = 0.30,
        minRouteDistM = Data.RANK_DISTANCE_RANGES.vip.minDist,
        maxRouteDistM = Data.RANK_DISTANCE_RANGES.vip.maxDist,
        extraTimeS = 45,
        unlocksVip = true,
        unlock_key = "rank_vip_hint",
    },
}

function L10n.get_rank_name(rank: DeliveryRank): string
    return T(rank.name_key)
end

function L10n.get_rank_unlock_hint(rank: DeliveryRank): string
    return T(rank.unlock_key)
end

-- Tiempo máximo de entrega proporcional a la distancia real generada (al llegar a 0 caduca)
CFG.DELIVERY_MIN_LIMIT_S = 180 -- 03:00 mínimo
CFG.DELIVERY_MAX_LIMIT_S = 600 -- 10:00 máximo (rutas VIP de hasta 5.5 km)
CFG.DELIVERY_BASE_TIME_S = 105 -- margen base para recoger en tienda, maletero y entrega a pie
CFG.DELIVERY_SEC_PER_100M = 6.5 -- ~65 s por km (p. ej. 1.8 km ≈ 03:42, 4.0 km ≈ 06:05, 5.5 km ≈ 07:43+)
CFG.TIP_TIME_RATIO = 0.60 -- entregar antes del 60 % del tiempo límite da propina rápida

-- Cancelación / fin de turno en mando (mantener ○ PS5 / B Xbox) y turno continuo
CFG.CANCEL_HOLD_SECONDS = 1.2
CFG.NEXT_PICKUP_MIN_DIST_M = 250.0 -- Distancia mínima preferida al siguiente local tras completar entrega
CFG.NEXT_PICKUP_MAX_DIST_M = 1600.0 -- Distancia máxima preferida al siguiente local tras completar entrega
CFG.NEXT_PICKUP_TOAST_DELAY_S = 1.6 -- Breve pausa tras el toast de entrega antes de avisar del siguiente local

CFG.GPS_SLOT = 3
CFG.TRUNK_DOOR_INDEX = 5 -- VEH_DOOR_BOOT
CFG.WALLET_PATHSET = 0x96F2DE61 -- PATHSET_PLAYER_CURRENCY (VISE::_ADD_CASH)
-- Método de pago nativo al completar entregas:
--   "bank_then_wallet": abona mediante `VISE::_BANK_CREDIT` (pipeline real de transacciones de GTA VI ->
--                       dispara la animación nativa `+$X` con icono arriba a la derecha en `PAN_CashBankedCounter`)
--                       y pasa cualquier excedente a la cartera vía `VISE::_ADD_CASH` si BuckMe alcanza el tope.
--   "wallet":           abona directo a efectivo en cartera vía `VISE::_ADD_CASH` (refresca `PAN_CashPocketCounter`).
CFG.PAYOUT_METHOD = "bank_then_wallet"
CFG.ZERO_HANDLE = string.rep("\0", 16)

-- Configs nativos de TASK_CARRIABLE extraídos de data.rpf/data/ai/carrydata.zmt, mlm1.c y vanloadrobbery.c
CFG.CARRIABLE_CONFIG_BOX = -618280886 -- 0xDB25C84A: caja de reparto a dos manos (mlm1.c / saharadelivery.c)
CFG.CARRIABLE_CONFIG_BAG = 390585735 -- 0x1747DD87: bolsa de compra del jugador (prop_am_con_bag_player_grocery_01a)
CFG.CARRIABLE_CONFIG_BEER_PACK = 1416715920 -- 0x54715E90: packs de 6 cervezas/refrescos (carrydata.zmt)
CFG.CARRIABLE_CONFIG_BEER_CRATE = 222743136 -- 0x0D46CA60: caja de cervezas Pißwasser (vanloadrobbery.c L12556)
CFG.CARRIABLE_SLOT_BEER_CRATE = 481203412 -- slot exacto de vanloadrobbery.c L12556
CFG.CARRIABLE_STATE_CARRIED = 5
CFG.PED_CONFIG_FLAG_CARRYING = 772
CFG.CARRIABLE_FALLBACK_TIMEOUT_S = 0.65

-- Definición nativa de prompt mantenido (hold) y temporización de entrega
CFG.DROP_HOLD_DURATION_S = 0.80
CFG.DROP_SETTLE_DURATION_S = 0.40

-- Controles deshabilitados mientras el jugador carga la caja a dos manos (ui_kit_game.luau)
Data.CARRY_BLOCKED_CONTROLS = {
    0x8FFC75D6, -- sprint a tope
    0xD9D0E1C0, -- salto
    0x06052D11, -- lanzarse / dive
    0x07CE1E61, -- ataque / disparo
    0xF84FA74F, -- apuntar
    0xB2F377E8, -- cuerpo a cuerpo
    0xE30CD707, -- recargar
    0x9469BE68, -- sacar arma
    0xAC4BD4F1, -- rueda de armas
    0xD0842EDF, -- siguiente arma
    0xF78D7337, -- arma anterior
}

-- Blips nativos verificados (blip_data.zmt + blips.ztd + game_ui_icons.luau)
CFG.BLIP_STYLE_STORE = 0xFF09764C -- joaat("BLIP_STYLE_STORE"): mapa de pausa + minimapa por proximidad
CFG.SPRITE_GROCERY_STORE = 0x48B01986 -- joaat("blip_store_convenience"): icono cesta
CFG.SPRITE_BURGER_FOOD = 0x881D1193 -- joaat("blip_store_food"): icono tenedor y cuchillo
CFG.SPRITE_HOUSE = 0x9386A142 -- joaat("blip_house"): icono casa de entrega
CFG.COLOR_GREEN = 0x30A77F66 -- joaat("COLOR_GREEN")
CFG.COLOR_YELLOW = 0x96085F9C -- joaat("COLOR_YELLOW")

-- Parámetros de gameplay y economía
CFG.PICKUP_RADIUS_M = 5.0 -- Radio 2D de tienda/mostrador para mostrar el prompt independiente de inicio
CFG.PACKAGE_PICKUP_RADIUS_M = 2.8 -- Radio 2D para recoger el paquete físico en el mostrador/interior
CFG.PACKAGE_FALLBACK_OFFSET_M = 1.5 -- Respaldo automático: 1.5 m del punto de la tienda si no hay pickupCoords
CFG.PICKUP_DEBUG_LOG_INTERVAL_S = 5.0
CFG.BLIP_SYNC_INTERVAL_S = 2.5
CFG.MAX_VISIBLE_PICKUP_BLIPS = 28
CFG.TRUNK_INTERACT_RADIUS_M = 2.9
CFG.VEHICLE_SEARCH_RADIUS_M = 24.0
CFG.DROP_ARRIVE_RADIUS_M = 22.0
CFG.DOOR_HANDOFF_RADIUS_M = 5.0 -- Distancia horizontal 2D pura (ignora Z por completo; radio amplio 5.0 m)
CFG.DEST_GROUND_SNAP_RADIUS_M = 90.0 -- Al acercarse (<90 m) ajusta Z del destino al suelo real de la calle
CFG.DEST_DEBUG_LOG_INTERVAL_S = 2.0
CFG.TRUNK_CLOSE_DELAY_S = 1.15

CFG.BASE_PAY_MIN = 95
CFG.PAY_PER_100M = 18
CFG.MAX_SPEED_TIP = 75

-- ----------------------------------------------------------------------------
-- Catálogo de pedidos con props oficiales de carrydata.zmt y scripts del juego
-- Categoría de agarre (`carryStyle`):
--   - "box"  : cajas de reparto y packs de latas (agarre a dos manos de mlm1.c + CARRY_OFFSET/ROT)
--   - "beer" : solo cervezas / botellas (config de cervezas + BEER_OFFSET/ROT)
--   - "bag"  : bolsas de compra/comida (config de bolsa + BAG_OFFSET/ROT)
-- ----------------------------------------------------------------------------
type CarryStyle = "box" | "beer" | "bag"

type OrderItem = {
    label_key: string,
    kind: "grocery" | "burger",
    carryStyle: CarryStyle,
    model: string,
    carriable_config: number?, -- opcional para overrides dentro de "beer" (p. ej. crate vs 6-pack)
    carriable_slot: number?,
    carriable_flags: number?,
    vip_only: boolean?, -- solo disponible al alcanzar Repartidor VIP (15+ entregas)
    extra_pay: number?, -- prima fija adicional en pedidos grandes VIP
    extra_time_s: number?, -- tiempo límite adicional para pedidos grandes VIP
    trunk_pos: { number },
    trunk_rot: { number },
}

function L10n.get_order_label(item: OrderItem): string
    return T(item.label_key)
end

Data.ORDER_CATALOG = {
    -- Restaurantes / Comida rápida
    {
        label_key = "item_hot_food_box",
        kind = "burger",
        carryStyle = "box",
        model = "prop_am_ld_box_csc_mlm_dlvr1",
        trunk_pos = { 0.0, -1.65, 0.20 },
        trunk_rot = { 0.0, 0.0, 1.5708 },
    },
    {
        label_key = "item_meal_box",
        kind = "burger",
        carryStyle = "box",
        model = "prop_am_box_cardboard_sahara_02a_carry",
        trunk_pos = { 0.0, -1.65, 0.20 },
        trunk_rot = { 0.0, 0.0, 1.5708 },
    },
    {
        label_key = "item_thermal_bag",
        kind = "burger",
        carryStyle = "box",
        model = "prop_am_food_bag_hotbox_01a",
        trunk_pos = { 0.0, -1.65, 0.18 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    {
        label_key = "item_fastfood_bag",
        kind = "burger",
        carryStyle = "box",
        model = "prop_am_food_bag_l_01a",
        trunk_pos = { -0.15, -1.65, 0.18 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    -- Minimarkets / Tiendas 24/7 — Packs de latas (carryStyle = "box": igual que caja a dos manos)
    {
        label_key = "item_ecola_pack",
        kind = "grocery",
        carryStyle = "box",
        model = "prop_am_soda_ecola_pack_01b",
        trunk_pos = { -0.16, -1.65, 0.16 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    {
        label_key = "item_sprunk_pack",
        kind = "grocery",
        carryStyle = "box",
        model = "prop_am_soda_sprunk_pack_01a",
        trunk_pos = { -0.16, -1.65, 0.16 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    {
        label_key = "item_azteca_pack",
        kind = "grocery",
        carryStyle = "box",
        model = "prop_am_soda_aztecagold_pack_01a",
        trunk_pos = { -0.16, -1.65, 0.16 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    -- Minimarkets / Tiendas 24/7 — Cervezas / botellas (carryStyle = "beer")
    {
        label_key = "item_piswasser_pack",
        kind = "grocery",
        carryStyle = "beer",
        model = "prop_am_beer_piswasser_pack_01a",
        carriable_config = CFG.CARRIABLE_CONFIG_BEER_PACK,
        carriable_slot = 0,
        carriable_flags = 512,
        trunk_pos = { 0.16, -1.65, 0.16 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    {
        label_key = "item_barracho_pack",
        kind = "grocery",
        carryStyle = "beer",
        model = "prop_am_beer_barracho_pack_01a",
        carriable_config = CFG.CARRIABLE_CONFIG_BEER_PACK,
        carriable_slot = 0,
        carriable_flags = 512,
        trunk_pos = { 0.16, -1.65, 0.16 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    {
        label_key = "item_piswasser_crate",
        kind = "grocery",
        carryStyle = "beer",
        model = "prop_am_crate_beer_pisswasser_01b_carry",
        carriable_config = CFG.CARRIABLE_CONFIG_BEER_CRATE,
        carriable_slot = CFG.CARRIABLE_SLOT_BEER_CRATE,
        carriable_flags = 256,
        trunk_pos = { 0.0, -1.65, 0.20 },
        trunk_rot = { 0.0, 0.0, 1.5708 },
    },
    -- Minimarkets / Tiendas 24/7 — Comida cerrada y caja de despensa (sin bolsa abierta vacía)
    {
        label_key = "item_pizza_box",
        kind = "grocery",
        carryStyle = "box",
        model = "prop_am_pizza_box_barrenland_01a",
        trunk_pos = { -0.10, -1.65, 0.18 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    {
        label_key = "item_247_bag",
        kind = "grocery",
        carryStyle = "box",
        model = "prop_am_food_bag_m_01a",
        trunk_pos = { -0.15, -1.65, 0.18 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
    {
        label_key = "item_pantry_box",
        kind = "grocery",
        carryStyle = "box",
        model = "prop_am_box_cardboard_sahara_02a_carry",
        trunk_pos = { 0.0, -1.65, 0.20 },
        trunk_rot = { 0.0, 0.0, 1.5708 },
    },
    -- Pedidos grandes VIP (desbloqueados a partir de Repartidor VIP: 15+ entregas)
    {
        label_key = "item_vip_catering",
        kind = "burger",
        carryStyle = "box",
        model = "prop_am_ld_box_csc_mlm_dlvr1",
        vip_only = true,
        extra_pay = 110,
        extra_time_s = 45,
        trunk_pos = { 0.0, -1.65, 0.20 },
        trunk_rot = { 0.0, 0.0, 1.5708 },
    },
    {
        label_key = "item_vip_beer",
        kind = "grocery",
        carryStyle = "beer",
        model = "prop_am_crate_beer_pisswasser_01b_carry",
        carriable_config = CFG.CARRIABLE_CONFIG_BEER_CRATE,
        carriable_slot = CFG.CARRIABLE_SLOT_BEER_CRATE,
        carriable_flags = 256,
        vip_only = true,
        extra_pay = 125,
        extra_time_s = 45,
        trunk_pos = { 0.0, -1.65, 0.20 },
        trunk_rot = { 0.0, 0.0, 1.5708 },
    },
    {
        label_key = "item_vip_cans",
        kind = "grocery",
        carryStyle = "box",
        model = "prop_am_soda_ecola_pack_01b",
        vip_only = true,
        extra_pay = 100,
        extra_time_s = 40,
        trunk_pos = { -0.16, -1.65, 0.16 },
        trunk_rot = { 0.0, 0.0, 0.0 },
    },
}

-- ----------------------------------------------------------------------------
-- Zonas de recogida (únicos lugares donde iniciar/encadenar repartos) y casas
-- Usa [End] en el juego para imprimir tus coordenadas exactas en vise.log.
-- ----------------------------------------------------------------------------
type MapPoint = {
    id: string,
    name: string,
    name_en: string?,
    zone: string?,
    x: number,
    y: number,
    z: number,
    vip_only: boolean?,
}

type PickupPoint = StoreLocations.StoreLocation

function L10n.get_dropoff_display_name(loc: MapPoint): string
    if L10n.active_lang == "en" and type(loc.name_en) == "string" and #(loc.name_en :: string) > 0 then
        return loc.name_en :: string
    end
    return loc.name
end

-- Coordenadas exactas de mostrador por ID de tienda (opcional; sobreescribe el respaldo automático).
-- Ponte delante del mostrador en el juego y pulsa [Home] o [End] para copiar la línea lista desde vise.log:
--   ["convenience_dn_11_sg10842"] = { -896.50, 102.10, 11.99 },
Data.CUSTOM_PICKUP_COORDS = {}

-- Catálogo completo de 194 ubicaciones reales (70 minimarkets + 124 restaurantes)
-- extraído de worldblips.rpf/discovery.zmt (y ampliable dinámicamente en runtime).
Data.PICKUP_POINTS = {}
for _, loc in ipairs(StoreLocations) do
    table.insert(Data.PICKUP_POINTS, {
        id = loc.id,
        name = loc.name,
        kind = loc.kind,
        blip_label = loc.blip_label,
        sprite = loc.sprite,
        x = loc.x,
        y = loc.y,
        z = loc.z,
        pickupCoords = loc.pickupCoords or Data.CUSTOM_PICKUP_COORDS[loc.id],
    })
end

function Data.count_pickup_categories(): (number, number)
    local minimarkets = 0
    local restaurants = 0
    for _, pt in ipairs(Data.PICKUP_POINTS) do
        if pt.kind == "burger" or pt.kind == "restaurant" then
            restaurants += 1
        else
            minimarkets += 1
        end
    end
    return minimarkets, restaurants
end

-- Catálogo completo de 245 edificios y viviendas reales cargado desde `lib/food_delivery_dropoffs.luau`
-- (casas, apartamentos, moteles, hoteles, bares, oficinas, boutiques, talleres y locales VIP).
Data.DROP_OFF_POINTS = {}
for _, loc in ipairs(DropoffLocations) do
    table.insert(Data.DROP_OFF_POINTS, {
        id = loc.id,
        name = loc.name,
        name_en = loc.name_en,
        zone = loc.zone,
        x = loc.x,
        y = loc.y,
        z = loc.z,
        vip_only = loc.vip_only,
    })
end

-- ----------------------------------------------------------------------------
-- Controles nativos (mando PS5 DualSense / Xbox / teclado)
-- Nota GTA VI 1.0.2.1: PAD::IS_DISABLED_CONTROL_PRESSED no existe en el perfil;
-- para leer botones incluso cuando el juego los deshabilita dentro de tiendas o
-- cerca de NPCs combinamos:
--   1. PAD::IS_CONTROL_PRESSED (pad 0 y pad 2)
--   2. PAD::GET_CONTROL_NORMAL / PAD::GET_CONTROL_UNBOUND_NORMAL (pad 0 y pad 2)
--   3. vise.input.pad_is_down (lectura directa de hardware gamepad vía VISE)
-- ----------------------------------------------------------------------------
Controls.prev_control = {}
Controls.prev_key = {}
Controls.prev_pad_x = false
Controls.cancel_hold_elapsed = 0.0
Controls.pad_debug_log_cooldown = 0.0

function Controls.is_gamepad_button_down(btn: string): boolean
    if type(vise) ~= "table" or type(vise.input) ~= "table" then
        return false
    end
    local inp: any = vise.input
    if type(inp.pad_is_down) ~= "function" then
        return false
    end
    local ok, down = pcall(inp.pad_is_down, btn)
    return ok and down == true
end

function Controls.is_control_physically_down(action_hash: number): (boolean, string?)
    if not vise.native.available() then
        return false, nil
    end
    local ok0, d0 = pcall(vise.native.call, "PAD::IS_CONTROL_PRESSED", "i32,u32->b", CFG.PAD_PLAYER_CONTROL, action_hash)
    if ok0 and d0 == true then
        return true, "IS_CONTROL_PRESSED(0)"
    end
    local ok2, d2 = pcall(vise.native.call, "PAD::IS_CONTROL_PRESSED", "i32,u32->b", 2, action_hash)
    if ok2 and d2 == true then
        return true, "IS_CONTROL_PRESSED(2)"
    end
    local okn, n0 = pcall(vise.native.call, "PAD::GET_CONTROL_NORMAL", "i32,u32->f32", CFG.PAD_PLAYER_CONTROL, action_hash)
    if okn and type(n0) == "number" and n0 > 0.5 then
        return true, "GET_CONTROL_NORMAL(0)"
    end
    -- Lectura incluso cuando el juego deshabilita el control dentro de una tienda o junto a un NPC
    local oku0, u0 = pcall(vise.native.call, "PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", CFG.PAD_PLAYER_CONTROL, action_hash)
    if oku0 and type(u0) == "number" and u0 > 0.5 then
        return true, "GET_CONTROL_UNBOUND_NORMAL(0)"
    end
    local oku2, u2 = pcall(vise.native.call, "PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", 2, action_hash)
    if oku2 and type(u2) == "number" and u2 > 0.5 then
        return true, "GET_CONTROL_UNBOUND_NORMAL(2)"
    end
    return false, nil
end

function Controls.is_control_down(action_hash: number): boolean
    local down = Controls.is_control_physically_down(action_hash)
    return down
end

function Controls.control_just_pressed(action_hash: number): boolean
    local down = Controls.is_control_down(action_hash)
    local was_down = Controls.prev_control[action_hash] == true
    Controls.prev_control[action_hash] = down
    return down and not was_down
end

function Controls.is_pad_x_down(): (boolean, string?, number?)
    -- 1. Lectura directa del botón sur del mando (X en PS5 DualSense / A en Xbox) vía VISE
    if Controls.is_gamepad_button_down("A") then
        return true, "vise.input.pad_is_down(A)", 0
    end
    -- 2. Lectura nativa GTA VI (incluye GET_CONTROL_UNBOUND_NORMAL para controles deshabilitados en tienda)
    for _, entry in ipairs(Data.START_JOB_PAD_CONTROLS) do
        local down, via = Controls.is_control_physically_down(entry.hash)
        if down then
            return true, entry.name .. " via " .. tostring(via), entry.hash
        end
    end
    return false, nil, nil
end

function Controls.is_pad_cancel_down(): boolean
    -- 1. Lectura directa del botón este del mando (○ en PS5 DualSense / B en Xbox) vía VISE
    if Controls.is_gamepad_button_down("B") then
        return true
    end
    -- 2. Lectura nativa GTA VI (incluye controles en vehículo y a pie)
    for _, entry in ipairs(Data.CANCEL_PAD_CONTROLS) do
        local down = Controls.is_control_physically_down(entry.hash)
        if down then
            return true
        end
    end
    return false
end

function Controls.pad_x_just_pressed(): boolean
    local down = Controls.is_pad_x_down()
    local edge = down and not Controls.prev_pad_x
    Controls.prev_pad_x = down
    return edge
end

function Controls.key_just_pressed(vk: number): boolean
    if type(vise) ~= "table" or type(vise.input) ~= "table" or type(vise.input.is_key_down) ~= "function" then
        return false
    end
    local down = vise.input.is_key_down(vk)
    local was_down = Controls.prev_key[vk] == true
    Controls.prev_key[vk] = down
    return down and not was_down
end

-- Diagnóstico opcional en consola dentro de tienda (solo activo si DEBUG_LOGS = true)
function Controls.log_store_pad_debug(dt: number, hold_elapsed: number)
    if not CFG.DEBUG_LOGS then
        return
    end
    Controls.pad_debug_log_cooldown = math.max(0.0, Controls.pad_debug_log_cooldown - dt)
    if Controls.pad_debug_log_cooldown > 0.0 then
        return
    end
    local hits: { string } = {}
    for _, btn in ipairs({ "A", "B", "X", "Y" }) do
        if Controls.is_gamepad_button_down(btn) then
            table.insert(hits, "pad_is_down(" .. btn .. ")")
        end
    end
    for _, entry in ipairs(Data.DEBUG_STORE_PAD_WATCH) do
        local down, via = Controls.is_control_physically_down(entry.hash)
        if down then
            table.insert(hits, string.format("%s[0x%08X]<%s>", entry.name, entry.hash, tostring(via)))
        end
    end
    if #hits > 0 then
        Controls.pad_debug_log_cooldown = 0.45
        vise.log(string.format(
            "[food_delivery] PAD DEBUG (en tienda): detectado=%s | hold_X=%.2f/%.2fs",
            table.concat(hits, ", "),
            hold_elapsed,
            CFG.START_JOB_HOLD_TIME
        ))
    end
end

-- ----------------------------------------------------------------------------
-- Interfaz 100 % nativa de GTA VI (Toasts/Feed, Ayuda y Prompt HUD)
-- Sin recuadros manuales opacos ni etiquetas en inglés.
-- ----------------------------------------------------------------------------

-- Texto de ayuda nativo de GTA VI (cuadro superior izquierdo del juego)
function Hud.show_help_hint(title: string, body: string, seconds: number?)
    local dur = seconds or 4.5
    if vise.native.available() and vise.native.resolve("VISE::_SHOW_HINT") ~= nil then
        local hbuf = buffer.create(#title + 1)
        buffer.writestring(hbuf, 0, title)
        local tbuf = buffer.create(#body + 1)
        buffer.writestring(tbuf, 0, body)
        pcall(vise.native.call, "VISE::_SHOW_HINT", "buf,buf,f32,u32,u32,u32,u32->i32", hbuf, tbuf, dur, 0, 0, 0, 0)
    end
end

-- Notificación feed/toast nativa de GTA VI (vía puente GameUI nativo, con fallback a hint)
function Hud.show_native_toast(title: string, body: string, seconds: number?)
    local dur = seconds or 5.0
    local id = GameUI.notice("toast", title, body, { seconds = dur })
    if type(id) == "number" and id > 0 then
        return
    end
    Hud.show_help_hint(title, body, dur)
end

-- Prompt contextual nativo (igual que mochilas/maletero del juego: muestra icono
-- automático de PS5 DualSense, Xbox o teclado y se oculta en cuanto te alejas).
type ContextPromptState = {
    mode: "native_hud" | "world_prompt",
    id: number,
    text: string,
}

Hud.active_ctx_prompt = nil

function Hud.gameui_prompt_bridge_ready(): boolean
    local g = (vise :: any).gameui
    return type(g) == "table"
        and type(g.available) == "function"
        and g.available() == true
        and type(g.prompt) == "function"
        and type(g.prompt_pressed) == "function"
        and type(g.prompt_hide) == "function"
end

function Hud.hide_context_prompt()
    local cur = Hud.active_ctx_prompt
    if cur == nil then
        return
    end
    Hud.active_ctx_prompt = nil
    if cur.mode == "native_hud" then
        local g = (vise :: any).gameui
        if type(g) == "table" and type(g.prompt_hide) == "function" then
            pcall(g.prompt_hide, cur.id)
        end
    else
        Prompt.remove(cur.id)
    end
end

-- Muestra (o mantiene) el prompt contextual nativo y devuelve true si el jugador lo pulsó
function Hud.update_context_prompt(text: string, fallback_x: number, fallback_y: number, fallback_z: number): boolean
    -- Si cambió el texto, ocultar y reemplazar el prompt limpiamente
    if Hud.active_ctx_prompt ~= nil and Hud.active_ctx_prompt.text ~= text then
        Hud.hide_context_prompt()
    end

    -- Crear el prompt si no existe o si el juego lo retiró
    if Hud.active_ctx_prompt == nil then
        if Hud.gameui_prompt_bridge_ready() then
            local g = (vise :: any).gameui
            local ok, pid = pcall(g.prompt, text)
            if ok and type(pid) == "number" and pid > 0 then
                Hud.active_ctx_prompt = { mode = "native_hud", id = pid, text = text }
            end
        end
        -- Fallback al prompt de mundo nativo (PLAYER::_REGISTER_STANDALONE_INTERACTION)
        if Hud.active_ctx_prompt == nil then
            local wid = Prompt.at(fallback_x, fallback_y, fallback_z, text)
            if wid ~= nil then
                Hud.active_ctx_prompt = { mode = "world_prompt", id = wid, text = text }
            end
        end
    elseif Hud.active_ctx_prompt.mode == "world_prompt" and not Prompt.exists(Hud.active_ctx_prompt.id) then
        Hud.hide_context_prompt()
        local wid = Prompt.at(fallback_x, fallback_y, fallback_z, text)
        if wid ~= nil then
            Hud.active_ctx_prompt = { mode = "world_prompt", id = wid, text = text }
        end
    end

    -- Comprobar activación tanto por el prompt nativo como por INPUT_CONTEXT (PS5 / Xbox / Teclado)
    local pressed = false
    if Hud.active_ctx_prompt ~= nil then
        if Hud.active_ctx_prompt.mode == "native_hud" then
            local g = (vise :: any).gameui
            local ok, p, err = pcall(g.prompt_pressed, Hud.active_ctx_prompt.id)
            if ok and p == true then
                pressed = true
            elseif ok and p == false and err ~= nil then
                Hud.hide_context_prompt()
            end
        else
            if Prompt.pressed(Hud.active_ctx_prompt.id) then
                pressed = true
            end
        end
    end

    if Controls.control_just_pressed(CFG.INPUT_CONTEXT) or Controls.pad_x_just_pressed() or Controls.key_just_pressed(CFG.VK_E) then
        pressed = true
    end

    if pressed then
        Hud.hide_context_prompt()
        return true
    end
    return false
end

-- ============================================================================
-- Inicio de reparto por pulsación mantenida en [X] (100 % prompt nativo del juego):
--   - Sin subtítulos (`VISE::_SHOW_OBJECTIVE`), sin `DrawRect`, sin `DrawText`.
--   - Usa directamente el prompt nativo interactivo de GTA VI:
--       `vise.gameui.prompt` / `vise.gameui.prompt_hide` (con fallback a
--       `PLAYER::_REGISTER_STANDALONE_INTERACTION(0x86466347)` +
--       `PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS` verificado en trunkopenpython.c).
--   - Al soltar X antes de START_JOB_HOLD_TIME, el contador vuelve a 0.0.
--   - Al salir de la tienda o pasar a PICKUP_PACKAGE, limpia el prompt al instante.
-- ============================================================================
Hud.active_start_prompt_mode = nil
Hud.active_start_prompt_id = nil
Hud.active_start_prompt_text = ""
Hud.start_job_hold_elapsed = 0.0
Hud.in_start_zone_store_id = nil

function Controls.get_pc_key_label(vk: number): string
    if vk >= 0x41 and vk <= 0x5A then
        return string.char(vk)
    end
    if vk >= 0x30 and vk <= 0x39 then
        return string.char(vk)
    end
    return string.format("0x%02X", vk)
end

function Hud.hide_start_job_hold_prompt()
    Hud.start_job_hold_elapsed = 0.0
    local pid = Hud.active_start_prompt_id
    local mode = Hud.active_start_prompt_mode
    Hud.active_start_prompt_id = nil
    Hud.active_start_prompt_mode = nil
    Hud.active_start_prompt_text = ""
    if pid ~= nil then
        if mode == "native_hud" then
            local g = (vise :: any).gameui
            if type(g) == "table" and type(g.prompt_hide) == "function" then
                pcall(g.prompt_hide, pid)
            end
        else
            if vise.native.available() then
                pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS", "i32,f32->", pid, 0.0)
            end
            Prompt.remove(pid)
        end
    end
end

function Hud.is_start_job_input_held(): (boolean, string?)
    local pad_down, pad_src = Controls.is_pad_x_down()
    if pad_down then
        return true, pad_src
    end
    if type(vise) == "table" and type(vise.input) == "table" and type(vise.input.is_key_down) == "function" then
        if vise.input.is_key_down(CFG.START_JOB_KEY_PC) then
            return true, "PC_KEY(" .. Controls.get_pc_key_label(CFG.START_JOB_KEY_PC) .. ")"
        end
        if vise.input.is_key_down(CFG.START_JOB_KEY_PC_ALT) then
            return true, "PC_KEY(" .. Controls.get_pc_key_label(CFG.START_JOB_KEY_PC_ALT) .. ")"
        end
    end
    return false, nil
end

function Hud.update_start_job_hold_prompt(
    dt: number,
    px: number,
    py: number,
    pz: number,
    store_label: string
): boolean
    -- 1. Leer pulsación de X ANTES de deshabilitar sprint para no cegar IS_CONTROL_PRESSED
    local holding = Hud.is_start_job_input_held()
    Controls.log_store_pad_debug(dt, Hud.start_job_hold_elapsed)

    -- Evitar que mantener X haga esprintar dentro de la tienda
    if vise.native.available() then
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", CFG.PAD_PLAYER_CONTROL, CFG.INPUT_SPRINT, false)
    end

    -- 2. Mostrar/mantener únicamente el prompt interactivo nativo del juego (sin subtítulos ni DrawRect)
    local prompt_text = T("prompt_start", string.upper(store_label))
    if Hud.active_start_prompt_id ~= nil and Hud.active_start_prompt_text ~= prompt_text then
        Hud.hide_start_job_hold_prompt()
    end

    if Hud.active_start_prompt_id == nil then
        if Hud.gameui_prompt_bridge_ready() then
            local g = (vise :: any).gameui
            local ok, pid = pcall(g.prompt, prompt_text)
            if ok and type(pid) == "number" and pid > 0 then
                Hud.active_start_prompt_mode = "native_hud"
                Hud.active_start_prompt_id = pid
                Hud.active_start_prompt_text = prompt_text
            end
        end
        if Hud.active_start_prompt_id == nil then
            local wid = Prompt.at(px, py, pz + 0.65, prompt_text)
            if wid ~= nil then
                Hud.active_start_prompt_mode = "world_prompt"
                Hud.active_start_prompt_id = wid
                Hud.active_start_prompt_text = prompt_text
            end
        end
    elseif Hud.active_start_prompt_mode == "world_prompt" and not Prompt.exists(Hud.active_start_prompt_id) then
        Hud.hide_start_job_hold_prompt()
        local wid = Prompt.at(px, py, pz + 0.65, prompt_text)
        if wid ~= nil then
            Hud.active_start_prompt_mode = "world_prompt"
            Hud.active_start_prompt_id = wid
            Hud.active_start_prompt_text = prompt_text
        end
    end

    -- 3. Contador de hold en X (soltar antes de tiempo reinicia a 0.0 y NO arranca)
    if holding then
        Hud.start_job_hold_elapsed += dt
    else
        Hud.start_job_hold_elapsed = 0.0
    end
    local progress = math.max(0.0, math.min(1.0, Hud.start_job_hold_elapsed / math.max(0.05, CFG.START_JOB_HOLD_TIME)))

    -- Alimentar el anillo nativo de progreso (trunkopenpython.c: native_45079b0) si es world_prompt
    if Hud.active_start_prompt_id ~= nil then
        if Hud.active_start_prompt_mode == "world_prompt" and vise.native.available() then
            if vise.native.resolve("PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS") ~= nil then
                pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS", "i32,f32->", Hud.active_start_prompt_id, progress)
            end
            -- Descartar toques rápidos sobre el prompt nativo sin iniciar antes de completar el hold
            if Prompt.pressed(Hud.active_start_prompt_id) and Hud.start_job_hold_elapsed < CFG.START_JOB_HOLD_TIME then
                local saved = Hud.start_job_hold_elapsed
                Hud.hide_start_job_hold_prompt()
                Hud.start_job_hold_elapsed = saved
            end
        elseif Hud.active_start_prompt_mode == "native_hud" then
            local g = (vise :: any).gameui
            local ok, p, err = pcall(g.prompt_pressed, Hud.active_start_prompt_id)
            if ok and (p == true or err ~= nil) and Hud.start_job_hold_elapsed < CFG.START_JOB_HOLD_TIME then
                local saved = Hud.start_job_hold_elapsed
                Hud.hide_start_job_hold_prompt()
                Hud.start_job_hold_elapsed = saved
            end
        end
    end

    if Hud.start_job_hold_elapsed >= CFG.START_JOB_HOLD_TIME then
        Hud.hide_start_job_hold_prompt()
        Hud.in_start_zone_store_id = nil
        return true
    end
    return false
end

-- Prompt nativo de entrega en puerta (sin DrawRect, sin DrawText, sin subtítulos):
--   - Usa exclusivamente el prompt interactivo nativo del juego (`vise.gameui.prompt` / `Prompt.at`).
--   - Se completa manteniendo [X] (mando) / [E] / [INPUT_CONTEXT] durante 0.8 s O confirmando el prompt nativo.
Hud.active_hold_elapsed = 0.0

function Hud.hide_hold_prompt()
    Hud.active_hold_elapsed = 0.0
    if Hud.active_ctx_prompt ~= nil and Hud.active_ctx_prompt.mode == "world_prompt" and vise.native.available() then
        pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS", "i32,f32->", Hud.active_ctx_prompt.id, 0.0)
    end
    Hud.hide_context_prompt()
end

-- Limpieza total de TODOS los prompts del script (usar en cada transición de estado y al salir de zona)
function Hud.clear_all_prompts()
    Hud.hide_start_job_hold_prompt()
    Hud.hide_hold_prompt()
    Hud.hide_context_prompt()
    Prompt.remove_all()
end

function Hud.update_hold_drop_prompt(dt: number, x: number, y: number, z: number, _dest_name: string): boolean
    local prompt_text = T("prompt_deliver")
    if Hud.active_ctx_prompt ~= nil and Hud.active_ctx_prompt.text ~= prompt_text then
        Hud.hide_context_prompt()
    end

    if Hud.active_ctx_prompt == nil then
        if Hud.gameui_prompt_bridge_ready() then
            local g = (vise :: any).gameui
            local ok, pid = pcall(g.prompt, prompt_text)
            if ok and type(pid) == "number" and pid > 0 then
                Hud.active_ctx_prompt = { mode = "native_hud", id = pid, text = prompt_text }
            end
        end
        if Hud.active_ctx_prompt == nil then
            local wid = Prompt.at(x, y, z, prompt_text)
            if wid ~= nil then
                Hud.active_ctx_prompt = { mode = "world_prompt", id = wid, text = prompt_text }
            end
        end
    elseif Hud.active_ctx_prompt.mode == "world_prompt" and not Prompt.exists(Hud.active_ctx_prompt.id) then
        Hud.active_ctx_prompt = nil
        local wid = Prompt.at(x, y, z, prompt_text)
        if wid ~= nil then
            Hud.active_ctx_prompt = { mode = "world_prompt", id = wid, text = prompt_text }
        end
    end

    -- 1. Si el jugador confirma el prompt nativo del HUD (mando PS5/Xbox o teclado)
    if Hud.active_ctx_prompt ~= nil then
        if Hud.active_ctx_prompt.mode == "native_hud" then
            local g = (vise :: any).gameui
            local ok, p, err = pcall(g.prompt_pressed, Hud.active_ctx_prompt.id)
            if ok and p == true then
                Hud.hide_hold_prompt()
                return true
            elseif ok and p == false and err ~= nil then
                Hud.hide_context_prompt()
            end
        elseif Prompt.pressed(Hud.active_ctx_prompt.id) then
            Hud.hide_hold_prompt()
            return true
        end
    end

    -- 2. Seguimiento de pulsación mantenida en mando (X / INPUT_CONTEXT) y teclado (X / E)
    local pad_x_held = Controls.is_pad_x_down()
    local key_down = type(vise) == "table"
        and type(vise.input) == "table"
        and type(vise.input.is_key_down) == "function"
        and (vise.input.is_key_down(CFG.VK_E) or vise.input.is_key_down(CFG.START_JOB_KEY_PC))
    local holding = pad_x_held or Controls.is_control_down(CFG.INPUT_CONTEXT) or key_down
    if holding then
        Hud.active_hold_elapsed += dt
        local prog = math.min(1.0, Hud.active_hold_elapsed / CFG.DROP_HOLD_DURATION_S)
        if Hud.active_ctx_prompt ~= nil and Hud.active_ctx_prompt.mode == "world_prompt" and vise.native.available() then
            if vise.native.resolve("PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS") ~= nil then
                pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS", "i32,f32->", Hud.active_ctx_prompt.id, prog)
            end
        end
        if Hud.active_hold_elapsed >= CFG.DROP_HOLD_DURATION_S then
            Hud.hide_hold_prompt()
            return true
        end
    else
        Hud.active_hold_elapsed = 0.0
        if Hud.active_ctx_prompt ~= nil and Hud.active_ctx_prompt.mode == "world_prompt" and vise.native.available() then
            if vise.native.resolve("PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS") ~= nil then
                pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS", "i32,f32->", Hud.active_ctx_prompt.id, 0.0)
            end
        end
    end

    return false
end

-- ----------------------------------------------------------------------------
-- Temporizador + barra de integridad del pedido estilo Rockstar (esquina inferior derecha)
-- (Ocultación automática en pausa/mapa, fundidos y cinemáticas; sin recuadro * BONUS)
-- ----------------------------------------------------------------------------
Hud.timer_hud_visible = false
Hud.timer_hud_suppressed = false
Hud.timer_hud_remaining_s = 0
Hud.timer_hud_total_s = 1
Hud.timer_hud_tip_active = true
Hud.cargo_hud_visible = false
Hud.cargo_hud_integrity = 100.0

function Hud.clear_timer_hud()
    Hud.timer_hud_visible = false
    Hud.timer_hud_suppressed = false
    Hud.timer_hud_remaining_s = 0
    Hud.timer_hud_total_s = 1
    Hud.cargo_hud_visible = false
    Hud.cargo_hud_integrity = 100.0
end

-- Comprueba en el hilo de script (`vise.on_tick`) si el menú de pausa/mapa, un fundido o una cinemática están activos
function Hud.refresh_timer_hud_visibility()
    if not Hud.timer_hud_visible then
        Hud.timer_hud_suppressed = false
        return
    end
    if not vise.native.available() then
        Hud.timer_hud_suppressed = true
        return
    end
    local ok_p, paused = pcall(vise.native.call, "MISC::_GET_PAUSE_STATE_FLAGS", "->b")
    if ok_p and paused == true then
        Hud.timer_hud_suppressed = true
        return
    end
    local ok_f, faded = pcall(vise.native.call, "CAMERA::IS_SCREEN_FADED_OUT", "->b")
    if ok_f and faded == true then
        Hud.timer_hud_suppressed = true
        return
    end
    local ok_c, cutscene = pcall(vise.native.call, "ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b")
    if ok_c and cutscene == true then
        Hud.timer_hud_suppressed = true
        return
    end
    Hud.timer_hud_suppressed = false
end

function Hud.format_mmss(total_sec: number): string
    local s = math.max(0, math.floor(total_sec))
    local m = math.floor(s / 60)
    local r = s % 60
    return string.format("%02d:%02d", m, r)
end

vise.ui.on_hud(function()
    if not Hud.timer_hud_visible or Hud.timer_hud_suppressed then
        return
    end
    local w, h = vise.ui.viewport_size()
    if w <= 0 or h <= 0 then
        return
    end

    -- Módulo discreto en esquina inferior derecha (encima de los prompts contextuales nativos)
    local tw = 176
    local th = 36
    local tx = math.floor(w - tw - 32)
    local ty = math.floor(h - th - 96)
    local bar_h = 3
    local bar_y = ty + th - bar_h

    -- Barra de integridad del pedido estilo GTA VI (salud/resistencia) justo encima del temporizador
    if Hud.cargo_hud_visible and CFG.ENABLE_CARGO_DAMAGE then
        local ch = 30
        local cy = ty - ch - 6
        local pct_int = math.clamp(math.floor(Hud.cargo_hud_integrity + 0.5), 0, 100)
        local pct_str = string.format("%d%%", pct_int)
        local ok_pm, pm_w = pcall(vise.ui.measure_text, pct_str)
        local pct_w = if ok_pm and type(pm_w) == "number" and pm_w > 0 then pm_w else (#pct_str * 8)

        local cr, cg, cb = 0.24, 0.86, 0.72 -- verde/cian (>= 70%)
        if Hud.cargo_hud_integrity < 35.0 then
            cr, cg, cb = 0.98, 0.28, 0.28 -- rojo (< 35%)
        elseif Hud.cargo_hud_integrity < 70.0 then
            cr, cg, cb = 0.98, 0.74, 0.20 -- ámbar (35% - 69%)
        end

        vise.ui.draw_rect(tx, cy, tw, ch, 0.05, 0.06, 0.09, 0.72, 3.0)
        vise.ui.draw_text(tx + 12, cy + 5, T("hud_cargo"), 0.76, 0.78, 0.82, 0.92)
        vise.ui.draw_text(math.floor(tx + tw - 12 - pct_w), cy + 5, pct_str, cr, cg, cb, 0.98)

        local inner_x = tx + 10
        local inner_w = tw - 20
        local c_bar_y = cy + ch - 7
        local c_bar_h = 4
        local c_frac = math.clamp(Hud.cargo_hud_integrity / 100.0, 0.0, 1.0)
        local c_fill_w = math.floor(inner_w * c_frac + 0.5)
        vise.ui.draw_rect(inner_x, c_bar_y, inner_w, c_bar_h, 1.0, 1.0, 1.0, 0.14, 1.0)
        if c_fill_w > 0 then
            vise.ui.draw_rect(inner_x, c_bar_y, c_fill_w, c_bar_h, cr, cg, cb, 0.96, 1.0)
        end
    end

    local time_str = Hud.format_mmss(Hud.timer_hud_remaining_s)
    local ok_m, measured_w = pcall(vise.ui.measure_text, time_str)
    local time_w = if ok_m and type(measured_w) == "number" and measured_w > 0 then measured_w else (#time_str * 8)

    local tr, tg, tb = 0.96, 0.97, 0.99
    if Hud.timer_hud_remaining_s <= 25 then
        tr, tg, tb = 1.0, 0.30, 0.30
    elseif Hud.timer_hud_remaining_s <= 60 then
        tr, tg, tb = 1.0, 0.78, 0.22
    end

    -- Fondo translúcido fino + etiqueta izquierda + reloj MM:SS alineado a la derecha
    vise.ui.draw_rect(tx, ty, tw, th, 0.05, 0.06, 0.09, 0.72, 3.0)
    vise.ui.draw_text(tx + 12, ty + 9, T("hud_time"), 0.76, 0.78, 0.82, 0.92)
    vise.ui.draw_text(math.floor(tx + tw - 12 - time_w), ty + 9, time_str, tr, tg, tb, 1.0)

    -- Barra de progreso fina (3 px) en la base: dorado (propina activa) -> blanco -> ámbar -> rojo
    local frac = math.clamp(Hud.timer_hud_remaining_s / math.max(1, Hud.timer_hud_total_s), 0.0, 1.0)
    local fill_w = math.floor(tw * frac + 0.5)
    local br, bg, bb, ba = 0.90, 0.92, 0.96, 0.88
    if Hud.timer_hud_remaining_s <= 25 then
        br, bg, bb, ba = 0.98, 0.28, 0.28, 0.96
    elseif Hud.timer_hud_remaining_s <= 60 then
        br, bg, bb, ba = 0.98, 0.74, 0.20, 0.96
    elseif Hud.timer_hud_tip_active then
        br, bg, bb, ba = 0.96, 0.80, 0.26, 0.96
    end
    vise.ui.draw_rect(tx, bar_y, tw, bar_h, 1.0, 1.0, 1.0, 0.14, 0.0)
    if fill_w > 0 then
        vise.ui.draw_rect(tx, bar_y, fill_w, bar_h, br, bg, bb, ba, 0.0)
    end
end)

-- ----------------------------------------------------------------------------
-- Helpers de economía y entidades
-- ----------------------------------------------------------------------------
-- Abona la recompensa usando el pipeline económico nativo de GTA VI 1.0.2.1 + VISE 1.1:
-- En modo "bank_then_wallet", `VISE::_BANK_CREDIT` ejecuta una transacción real del motor que
-- dispara automáticamente el indicador oficial `+$X` con icono arriba a la derecha; cualquier resto
-- (si la cuenta BuckMe alcanzó su tope de historia) se ingresa en cartera con `VISE::_ADD_CASH`.
-- Devuelve `(ok, bank_paid, wallet_paid, new_wallet_balance)`.
function Entity.award_cash(amount: number): (boolean, number, number, number?)
    local total = math.floor(amount)
    if total <= 0 or not vise.native.available() then
        return false, 0, 0, nil
    end

    local remaining = total
    local bank_paid = 0
    local wallet_paid = 0
    local wallet_balance: number? = nil

    if CFG.PAYOUT_METHOD == "bank_then_wallet" and vise.native.resolve("VISE::_BANK_CREDIT") ~= nil then
        local ok_bank, credited = ViseHelpers.credit_bank_account(remaining)
        if ok_bank and type(credited) == "number" and credited > 0 then
            bank_paid = math.min(remaining, credited)
            remaining -= bank_paid
        end
    end

    if remaining > 0 and vise.native.resolve("VISE::_ADD_CASH") ~= nil then
        local ok_w, balance = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", CFG.WALLET_PATHSET, remaining)
        if ok_w and type(balance) == "number" and balance >= 0 then
            wallet_paid = remaining
            wallet_balance = balance
            remaining = 0
        end
    end

    local paid_ok = (bank_paid + wallet_paid) > 0
    vise.log(string.format(
        "[food_delivery] Pago nativo ($%d): bank=$%d (VISE::_BANK_CREDIT) | wallet=$%d (VISE::_ADD_CASH) | method=%s | ok=%s",
        total,
        bank_paid,
        wallet_paid,
        CFG.PAYOUT_METHOD,
        tostring(paid_ok)
    ))
    return paid_ok, bank_paid, wallet_paid, wallet_balance
end

function Entity.get_player_ped(): string?
    if not vise.native.available() then
        return nil
    end
    local ok, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if ok and vise.native.handle_valid(ped) then
        return ped :: string
    end
    return nil
end

function Entity.is_entity_valid(ent: any): boolean
    if type(ent) ~= "string" or not vise.native.handle_valid(ent) then
        return false
    end
    local ok, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", ent)
    return ok and exists == true
end

-- ============================================================================
-- Sistema de uniforme de repartidor (guardar -> aplicar -> restaurar)
-- ============================================================================
type SavedOutfitState = {
    collection: number,
    model_hash: string,
    char_hash: number,
    char_key: string,
    items: { string },
}

type PendingOutfitJob = {
    kind: "apply_uniform" | "restore_original",
    collection: number,
    ped: string,
    elapsed: number,
    release_on_done: boolean,
    label: string,
}

Uniform.saved_outfit = nil
Uniform.pending_outfit_job = nil

function Uniform.outfit_natives_ready(): boolean
    return vise.native.available()
        and vise.native.resolve("MISC::_REQUEST_OUTFIT_COLLECTION") ~= nil
        and vise.native.resolve("MISC::_COPY_PED_OUTFIT_TO_COLLECTION") ~= nil
        and vise.native.resolve("MISC::_INSERT_OUTFIT_COLLECTION_ITEM") ~= nil
        and vise.native.resolve("MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION") ~= nil
        and vise.native.resolve("MISC::_HAS_OUTFIT_REQUEST_LOADED") ~= nil
        and vise.native.resolve("MISC::_RELEASE_OUTFIT_COLLECTION") ~= nil
        and vise.native.resolve("INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED") ~= nil
        and vise.native.resolve("VISE::_LOAD_OUTFIT_COLLECTION") ~= nil
end

function Uniform.is_valid_collection(c: any): boolean
    return type(c) == "number" and c >= 0 and (c % 65536) ~= 65535
end

function Uniform.release_outfit_collection_safe(c: number?)
    if c ~= nil and Uniform.is_valid_collection(c) and vise.native.available() then
        pcall(vise.native.call, "MISC::_RELEASE_OUTFIT_COLLECTION", "u32->", c)
    end
end

function Uniform.get_player_character_info(ped: string): (string, number, string)
    local ok_m, raw_model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", ped)
    local model_hash = if ok_m and type(raw_model) == "string" then raw_model else ""
    local ok_ch, raw_ch = pcall(vise.native.call, "PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0)
    local char_hash = if ok_ch and type(raw_ch) == "number" then raw_ch else 0
    local char_key = if char_hash == CFG.CHAR_HASH_LUCIA then "lucia" else "jason"
    return model_hash, char_hash, char_key
end

function Uniform.snapshot_collection_items(col: number): { string }
    local out: { string } = {}
    if vise.native.resolve("VISE::_GET_OUTFIT_COLLECTION_ITEM") == nil then
        return out
    end
    for idx = 0, 63 do
        local ok, packed = pcall(vise.native.call, "VISE::_GET_OUTFIT_COLLECTION_ITEM", "i32,i32->u64", col, idx)
        if not ok or type(packed) ~= "string" then
            break
        end
        local norm = string.upper(packed)
        if norm == "0X0" or norm == "0X0000000000000000" or #norm < 10 then
            break
        end
        table.insert(out, packed)
    end
    return out
end

function Uniform.parse_packed_outfit_item(packed: string): (string, string)
    local hex = string.gsub(string.upper(packed), "^0X", "")
    if #hex < 16 then
        hex = string.rep("0", 16 - #hex) .. hex
    end
    local variant_hex = "0x" .. string.sub(hex, 1, 8)
    local kit_hex = "0x" .. string.sub(hex, 9, 16)
    return variant_hex, kit_hex
end

function Uniform.format_items_for_log(items: { string }): string
    if #items == 0 then
        return "(vacío)"
    end
    local parts: { string } = {}
    for _, packed in ipairs(items) do
        local var_hex, kit_hex = Uniform.parse_packed_outfit_item(packed)
        table.insert(parts, var_hex .. ":" .. kit_hex)
    end
    return table.concat(parts, ", ")
end

function Uniform.cancel_pending_outfit_job()
    local cur = Uniform.pending_outfit_job
    Uniform.pending_outfit_job = nil
    if cur ~= nil and cur.release_on_done then
        Uniform.release_outfit_collection_safe(cur.collection)
    end
end

-- Secuencia exacta verificada en `wardrobe_shop.luau` (líneas 1392-1402):
--   1) INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED("h,h,b->b", ped, req, false)
--   2) PERSCHAR::_SET_PERSCHAR_OUTFIT("u32,u32->", ch, 0)
--   3) PED::_SET_PRESET_OUTFIT_FOR_PED("h,u32->b", ped, 0)
function Uniform.apply_loaded_outfit_collection_now(ped: string, col: number): boolean
    local ok_app, req = pcall(vise.native.call, "MISC::_GET_APPEARANCE_OF_OUTFIT_COLLECTION", "u32->h", col)
    if not ok_app or not vise.native.handle_valid(req) then
        return false
    end
    local ok_has, loaded = pcall(vise.native.call, "MISC::_HAS_OUTFIT_REQUEST_LOADED", "h->b", req)
    if not ok_has or loaded ~= true then
        return false
    end
    local ok_apply, applied = pcall(vise.native.call, "INVENTORY::_APPLY_INVENTORY_ITEM_TO_PED", "h,h,b->b", ped, req, false)
    if not ok_apply or applied ~= true then
        return false
    end
    local ok_ch, ch = pcall(vise.native.call, "PLAYER::_GET_PLAYER_CHARACTER_HASH", "i32->u32", 0)
    if ok_ch and type(ch) == "number" and ch ~= 0 then
        pcall(vise.native.call, "PERSCHAR::_SET_PERSCHAR_OUTFIT", "u32,u32->", ch, 0)
    end
    pcall(vise.native.call, "PED::_SET_PRESET_OUTFIT_FOR_PED", "h,u32->b", ped, 0)
    return true
end

-- Guarda la ropa exacta del jugador y equipa el uniforme de repartidor (solo al iniciar turno desde IDLE)
function Uniform.begin_shift_work_uniform()
    if not CFG.ENABLE_WORK_UNIFORM or Uniform.saved_outfit ~= nil then
        return
    end
    if not Uniform.outfit_natives_ready() then
        vise.log("[food_delivery] Uniforme omitido: natives de Outfit Collection no disponibles en este host.")
        return
    end

    local ped = Entity.get_player_ped()
    if ped == nil or not Entity.is_entity_valid(ped) then
        return
    end

    local model_hash, char_hash, char_key = Uniform.get_player_character_info(ped)
    local preset = Data.UNIFORM_OUTFITS[char_key]
    if preset == nil or #preset.pieces == 0 then
        return
    end

    -- 1) Guardar la ropa original completa del jugador en `saved_col`
    local ok_req_s, saved_col = pcall(vise.native.call, "MISC::_REQUEST_OUTFIT_COLLECTION", "->u32")
    if not ok_req_s or not Uniform.is_valid_collection(saved_col) then
        vise.log("[food_delivery] Uniforme: no se pudo reservar colección para guardar la ropa original.")
        return
    end
    local ok_cp, copied = pcall(vise.native.call, "MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,u32->b", ped, saved_col)
    local orig_items = if ok_cp and copied == true then Uniform.snapshot_collection_items(saved_col) else {}
    if CFG.DEBUG_LOGS then
        vise.log(string.format(
            "[food_delivery] Uniforme DIAG saved_col=%d | _COPY_PED_OUTFIT_TO_COLLECTION ok=%s ret=%s | items=%d: [%s]",
            saved_col,
            tostring(ok_cp),
            tostring(copied),
            #orig_items,
            Uniform.format_items_for_log(orig_items)
        ))
    end
    if not ok_cp or copied ~= true then
        Uniform.release_outfit_collection_safe(saved_col)
        vise.log("[food_delivery] Uniforme: falló _COPY_PED_OUTFIT_TO_COLLECTION; se conserva la ropa actual.")
        return
    end

    -- Localizar par exacto del cuerpo base (BODY_FEMALE_HASH / BODY_MALE_HASH) por seguridad anatómica
    local body_kit_hex = string.format(
        "0x%08X",
        if char_key == "lucia" then CFG.BODY_FEMALE_HASH else CFG.BODY_MALE_HASH
    )
    local saved_body_pair: string? = nil
    for _, packed in ipairs(orig_items) do
        local _, kit_hex = Uniform.parse_packed_outfit_item(packed)
        if kit_hex == body_kit_hex then
            saved_body_pair = packed
            break
        end
    end

    -- 2) Construir `work_col` partiendo del outfit completo actual del jugador (igual que `wardrobe_shop.luau:1340`).
    --    `_COPY_PED_OUTFIT_TO_COLLECTION` conserva cabeza, cuello, pelo, rostro, ojos y brazos/cuerpo de Lucia/Jason
    --    (a diferencia de `_COPY_PED_BASE_OUTFIT_TO_COLLECTION`, que dejaba sin cabeza/pelo/brazos a Lucia).
    local ok_req_w, work_col = pcall(vise.native.call, "MISC::_REQUEST_OUTFIT_COLLECTION", "->u32")
    if not ok_req_w or not Uniform.is_valid_collection(work_col) then
        Uniform.release_outfit_collection_safe(saved_col)
        vise.log("[food_delivery] Uniforme: no se pudo reservar colección para el uniforme.")
        return
    end
    local ok_wcp, work_copied = pcall(vise.native.call, "MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,u32->b", ped, work_col)
    if CFG.DEBUG_LOGS then
        local pre_items = if ok_wcp and work_copied == true then Uniform.snapshot_collection_items(work_col) else {}
        vise.log(string.format(
            "[food_delivery] Uniforme DIAG work_col=%d (ANTES de insertar) | _COPY_PED_OUTFIT_TO_COLLECTION ok=%s ret=%s | items=%d: [%s]",
            work_col,
            tostring(ok_wcp),
            tostring(work_copied),
            #pre_items,
            Uniform.format_items_for_log(pre_items)
        ))
    end
    if not ok_wcp or work_copied ~= true then
        Uniform.release_outfit_collection_safe(work_col)
        Uniform.release_outfit_collection_safe(saved_col)
        vise.log("[food_delivery] Uniforme: falló _COPY_PED_OUTFIT_TO_COLLECTION sobre work_col; abortando cambio.")
        return
    end

    -- Insertar únicamente las piezas del uniforme sobre el outfit completo del jugador
    -- (mismo flujo seguro y verificado en ejecución que `wardrobe_shop.luau:1340-1353`,
    -- sin llamadas a `_REMOVE_CONFLICTING_OUTFIT_COLLECTION_ITEMS`).
    local inserted_count = 0
    for idx, kit_hash in ipairs(preset.pieces) do
        local packed_pair = string.format("0x%08X%08X", CFG.DEFAULT_OUTFIT_VARIANT, kit_hash)
        local ok_ins, ins_ok = pcall(vise.native.call, "MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "u32,u64->b", work_col, packed_pair)
        local ok_bool = ok_ins and ins_ok == true
        if ok_bool then
            inserted_count += 1
        end
        if CFG.DEBUG_LOGS then
            vise.log(string.format(
                "[food_delivery] Uniforme DIAG pieza #%02d kit=0x%08X pair=%s | insert_ok=%s (pcall=%s)",
                idx,
                kit_hash,
                packed_pair,
                tostring(ins_ok),
                tostring(ok_ins)
            ))
        end
    end
    if inserted_count == 0 then
        Uniform.release_outfit_collection_safe(work_col)
        Uniform.release_outfit_collection_safe(saved_col)
        vise.log("[food_delivery] Uniforme: no se pudo insertar ninguna prenda en la colección.")
        return
    end

    -- Guardia anatómica: si el cuerpo base (BODY_FEMALE_HASH / BODY_MALE_HASH) estaba en `orig_items` y faltara, reinsertarlo
    local post_items = Uniform.snapshot_collection_items(work_col)
    if saved_body_pair ~= nil then
        local body_still_present = false
        for _, packed in ipairs(post_items) do
            local _, kit_hex = Uniform.parse_packed_outfit_item(packed)
            if kit_hex == body_kit_hex then
                body_still_present = true
                break
            end
        end
        if not body_still_present then
            local ok_rb, rb_ret = pcall(vise.native.call, "MISC::_INSERT_OUTFIT_COLLECTION_ITEM", "u32,u64->b", work_col, saved_body_pair)
            if CFG.DEBUG_LOGS then
                vise.log(string.format(
                    "[food_delivery] Uniforme DIAG guardia anatómica reinsertó body=%s | ok=%s ret=%s",
                    saved_body_pair,
                    tostring(ok_rb),
                    tostring(rb_ret)
                ))
            end
            post_items = Uniform.snapshot_collection_items(work_col)
        end
    end

    if CFG.DEBUG_LOGS then
        vise.log(string.format(
            "[food_delivery] Uniforme DIAG work_col=%d (DESPUÉS de insertar, antes de _LOAD) | items=%d: [%s]",
            work_col,
            #post_items,
            Uniform.format_items_for_log(post_items)
        ))
    end

    local ok_ld, loaded = pcall(vise.native.call, "VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", work_col)
    if not ok_ld or loaded ~= true then
        Uniform.release_outfit_collection_safe(work_col)
        Uniform.release_outfit_collection_safe(saved_col)
        vise.log("[food_delivery] Uniforme: falló VISE::_LOAD_OUTFIT_COLLECTION; se conserva la ropa actual.")
        return
    end

    Uniform.saved_outfit = {
        collection = saved_col,
        model_hash = model_hash,
        char_hash = char_hash,
        char_key = char_key,
        items = orig_items,
    }
    Uniform.cancel_pending_outfit_job()
    Uniform.pending_outfit_job = {
        kind = "apply_uniform",
        collection = work_col,
        ped = ped,
        elapsed = 0.0,
        release_on_done = true,
        label = preset.name,
    }
    vise.log(string.format(
        "[food_delivery] Uniforme en cola: '%s' (%s, %d/%d prendas) | ropa original guardada (%d items, model=%s, char=0x%08X)",
        preset.name,
        char_key,
        inserted_count,
        #preset.pieces,
        #orig_items,
        model_hash,
        char_hash
    ))
end

-- Restaura exactamente la ropa original guardada al finalizar/cancelar/fallar el turno o descargar el script
function Uniform.restore_saved_work_uniform(immediate: boolean?)
    local snap = Uniform.saved_outfit
    Uniform.saved_outfit = nil
    Uniform.cancel_pending_outfit_job()
    if snap == nil then
        return
    end
    if not vise.native.available() then
        return
    end

    local ped = Entity.get_player_ped()
    if ped == nil or not Entity.is_entity_valid(ped) then
        Uniform.release_outfit_collection_safe(snap.collection)
        return
    end

    -- Seguridad: comprobar que el jugador sigue siendo el mismo personaje/modelo antes de restaurar
    local cur_model, cur_char, cur_key = Uniform.get_player_character_info(ped)
    if (snap.char_hash ~= 0 and cur_char ~= 0 and cur_char ~= snap.char_hash)
        or (snap.model_hash ~= "" and cur_model ~= "" and cur_model ~= snap.model_hash) then
        Uniform.release_outfit_collection_safe(snap.collection)
        vise.log(string.format(
            "[food_delivery] Uniforme: personaje cambiado (%s/0x%08X -> %s/0x%08X); restauración omitida para evitar conflicto.",
            snap.char_key,
            snap.char_hash,
            cur_key,
            cur_char
        ))
        return
    end

    local ok_ld, ld_ok = pcall(vise.native.call, "VISE::_LOAD_OUTFIT_COLLECTION", "i32->b", snap.collection)
    if not ok_ld or ld_ok ~= true then
        Uniform.release_outfit_collection_safe(snap.collection)
        vise.log("[food_delivery] Uniforme: no se pudo recargar la colección de ropa original.")
        return
    end

    if immediate == true then
        local ok_now = Uniform.apply_loaded_outfit_collection_now(ped, snap.collection)
        Uniform.release_outfit_collection_safe(snap.collection)
        vise.log(string.format(
            "[food_delivery] Uniforme: restauración inmediata (unload)=%s (%s, %d items).",
            tostring(ok_now),
            snap.char_key,
            #snap.items
        ))
        return
    end

    Uniform.pending_outfit_job = {
        kind = "restore_original",
        collection = snap.collection,
        ped = ped,
        elapsed = 0.0,
        release_on_done = true,
        label = "ropa original (" .. snap.char_key .. ")",
    }
end

function Uniform.tick_work_uniform(dt: number)
    local cur = Uniform.pending_outfit_job
    if cur == nil then
        return
    end
    cur.elapsed += dt

    local ped = Entity.get_player_ped()
    if ped ~= nil and Entity.is_entity_valid(ped) then
        if Uniform.apply_loaded_outfit_collection_now(ped, cur.collection) then
            local kind = cur.kind
            local label = cur.label
            local elapsed = cur.elapsed
            Uniform.pending_outfit_job = nil
            if cur.release_on_done then
                Uniform.release_outfit_collection_safe(cur.collection)
            end
            vise.log(string.format(
                "[food_delivery] Uniforme aplicado (%s: '%s') en %.2f s.",
                kind,
                label,
                elapsed
            ))
            return
        end
    end

    if cur.elapsed >= CFG.UNIFORM_LOAD_TIMEOUT_S then
        local kind = cur.kind
        local label = cur.label
        Uniform.pending_outfit_job = nil
        if cur.release_on_done then
            Uniform.release_outfit_collection_safe(cur.collection)
        end
        vise.log(string.format(
            "[food_delivery] Uniforme: tiempo agotado (%.1f s) esperando carga de '%s' (%s).",
            CFG.UNIFORM_LOAD_TIMEOUT_S,
            label,
            kind
        ))
    end
end

-- Utilidad [Home]: vuelca en vise.log el model_hash, personaje y todas las prendas equipadas del jugador
function Uniform.dump_current_player_outfit_to_log()
    local ped = Entity.get_player_ped()
    if ped == nil or not Entity.is_entity_valid(ped) then
        vise.log("Outfit jugador: ped no disponible.")
        return
    end
    local model_hash, char_hash, char_key = Uniform.get_player_character_info(ped)
    vise.log(string.format(
        "Outfit jugador: char=%s (0x%08X) | model_hash=%s | ENABLE_WORK_UNIFORM=%s | uniforme_activo=%s",
        char_key,
        char_hash,
        model_hash,
        tostring(CFG.ENABLE_WORK_UNIFORM),
        tostring(Uniform.saved_outfit ~= nil)
    ))
    if not Uniform.outfit_natives_ready() then
        vise.log("Outfit jugador: natives de Outfit Collection no disponibles.")
        return
    end
    local ok_req, tmp_col = pcall(vise.native.call, "MISC::_REQUEST_OUTFIT_COLLECTION", "->u32")
    if not ok_req or not Uniform.is_valid_collection(tmp_col) then
        return
    end
    local ok_cp, copied = pcall(vise.native.call, "MISC::_COPY_PED_OUTFIT_TO_COLLECTION", "h,u32->b", ped, tmp_col)
    if ok_cp and copied == true then
        local items = Uniform.snapshot_collection_items(tmp_col)
        local kits: { string } = {}
        for i, packed in ipairs(items) do
            local var_hex, kit_hex = Uniform.parse_packed_outfit_item(packed)
            table.insert(kits, kit_hex)
            vise.log(string.format("  [Prenda %02d] variant=%s | kit=%s | raw=%s", i, var_hex, kit_hex, packed))
        end
        if #kits > 0 then
            vise.log(string.format(
                "Uniforme actual (pegar en UNIFORM_OUTFITS.%s.pieces): { %s }",
                char_key,
                table.concat(kits, ", ")
            ))
        else
            vise.log("Outfit jugador: 0 prendas devueltas por VISE::_GET_OUTFIT_COLLECTION_ITEM.")
        end
    end
    Uniform.release_outfit_collection_safe(tmp_col)
end

function Entity.is_player_in_any_vehicle(ped: string): boolean
    local ok, in_veh = pcall(vise.native.call, "PED::IS_PED_IN_ANY_VEHICLE", "h,b->b", ped, false)
    return ok and in_veh == true
end

function Entity.delete_object_safe(obj: any)
    if not Entity.is_entity_valid(obj) then
        return
    end
    pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", obj, false, false)
    local buf = buffer.create(16)
    buffer.writestring(buf, 0, obj :: string, 16)
    pcall(vise.native.call, "OBJECT::DELETE_OBJECT", "buf->", buf)
end

-- ----------------------------------------------------------------------------
-- Helpers de maletero físico, huesos y props
-- ----------------------------------------------------------------------------
function Cargo.find_delivery_vehicle(ped: string, px: number, py: number, pz: number): string?
    local ok_cur, cur_veh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if ok_cur and Entity.is_entity_valid(cur_veh) then
        return cur_veh :: string
    end
    if vise.native.resolve("PED::_GET_LAST_VEHICLE_PED_WAS_USING") ~= nil then
        local ok_last, last_veh = pcall(vise.native.call, "PED::_GET_LAST_VEHICLE_PED_WAS_USING", "h->h", ped)
        if ok_last and Entity.is_entity_valid(last_veh) then
            local ok_c, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", last_veh, false)
            if ok_c and type(vx) == "number" and WorldNav.dist3d(px, py, pz, vx, vy, vz) <= CFG.VEHICLE_SEARCH_RADIUS_M then
                return last_veh :: string
            end
        end
    end
    local nearest = WorldHelpers.get_nearest_vehicle({ px, py, pz }, CFG.VEHICLE_SEARCH_RADIUS_M)
    if Entity.is_entity_valid(nearest) then
        return nearest
    end
    return nil
end

function Entity.get_bone_index(entity: string, bone_name: string): number
    local ok, idx = pcall(vise.native.call, "ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", entity, vise.joaat(bone_name))
    if ok and type(idx) == "number" and idx >= 0 then
        return idx
    end
    return -1
end

-- Detecta si el vehículo es moto, scooter, bicicleta, quad o carece de maletero (`boot`/`trunk`)
function Cargo.is_compact_open_vehicle(veh: string): boolean
    if not Entity.is_entity_valid(veh) or not vise.native.available() then
        return false
    end
    local ok_cls, vclass = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_CLASS", "h->i32", veh)
    if ok_cls and type(vclass) == "number" and (vclass == 8 or vclass == 13) then
        return true
    end
    local ok_m, model_hex = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    if ok_m and type(model_hex) == "string" and #model_hex > 2 then
        local ok_b1, is_bike = pcall(vise.native.call, "VEHICLE::IS_THIS_MODEL_A_BIKE", "u64->b", model_hex)
        if ok_b1 and is_bike == true then
            return true
        end
        local ok_b2, is_bicycle = pcall(vise.native.call, "VEHICLE::IS_THIS_MODEL_A_BICYCLE", "u64->b", model_hex)
        if ok_b2 and is_bicycle == true then
            return true
        end
        local ok_b3, is_quad = pcall(vise.native.call, "VEHICLE::IS_THIS_MODEL_A_QUADBIKE", "u64->b", model_hex)
        if ok_b3 and is_quad == true then
            return true
        end
    end
    return Entity.get_bone_index(veh, "boot") < 0 and Entity.get_bone_index(veh, "trunk") < 0
end

function Cargo.get_trunk_world_pos(veh: string): (boolean, number, number, number)
    if not Entity.is_entity_valid(veh) then
        return false, 0, 0, 0
    end
    if Cargo.is_compact_open_vehicle(veh) then
        local ok_c, ox, oy, oz = pcall(
            vise.native.call,
            "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3",
            veh,
            0.0,
            -0.85,
            0.25
        )
        if ok_c and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" then
            return true, ox, oy, oz
        end
        return false, 0, 0, 0
    end
    local boot_bone = Entity.get_bone_index(veh, "boot")
    if boot_bone == -1 then
        boot_bone = Entity.get_bone_index(veh, "trunk")
    end
    if boot_bone >= 0 then
        local ok, bx, by, bz = pcall(vise.native.call, "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", veh, boot_bone)
        if ok and type(bx) == "number" and type(by) == "number" and type(bz) == "number" then
            if bx ~= 0.0 or by ~= 0.0 or bz ~= 0.0 then
                return true, bx, by, bz
            end
        end
    end
    local ok_off, ox, oy, oz = pcall(
        vise.native.call,
        "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
        "h,v3->v3",
        veh,
        0.0,
        -2.25,
        0.25
    )
    if ok_off and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" then
        return true, ox, oy, oz
    end
    return false, 0, 0, 0
end

function Cargo.is_trunk_open(veh: string): boolean
    if not Entity.is_entity_valid(veh) or Cargo.is_compact_open_vehicle(veh) then
        return false
    end
    local ok, ratio = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", veh, CFG.TRUNK_DOOR_INDEX)
    return ok and type(ratio) == "number" and ratio > 0.25
end

function Cargo.open_vehicle_trunk(veh: string)
    if not Entity.is_entity_valid(veh) or Cargo.is_compact_open_vehicle(veh) then
        return
    end
    if vise.native.resolve("VEHICLE::_SET_CARGO_COMPARTMENT_LOCKED") ~= nil then
        pcall(vise.native.call, "VEHICLE::_SET_CARGO_COMPARTMENT_LOCKED", "h,b,i32->", veh, false, -1)
    end
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", veh, CFG.TRUNK_DOOR_INDEX, false, false)
    if vise.native.resolve("VEHICLE::_SET_CARGO_COMPARTMENT_OPEN") ~= nil then
        pcall(vise.native.call, "VEHICLE::_SET_CARGO_COMPARTMENT_OPEN", "h,b,b,i32->", veh, true, false, -1)
    end
end

function Cargo.close_vehicle_trunk(veh: string)
    if not Entity.is_entity_valid(veh) or Cargo.is_compact_open_vehicle(veh) then
        return
    end
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", veh, CFG.TRUNK_DOOR_INDEX, false)
    if vise.native.resolve("VEHICLE::_SET_CARGO_COMPARTMENT_OPEN") ~= nil then
        pcall(vise.native.call, "VEHICLE::_SET_CARGO_COMPARTMENT_OPEN", "h,b,b,i32->", veh, false, false, -1)
    end
end

-- ----------------------------------------------------------------------------
-- Sistema de transporte a DOS MANOS (extraído de mlm1.c y mlm2.c)
--   1. Solicita config carriable -618280886 (0xDB25C84A) de "Avanzando por la Cellericadena".
--   2. Ejecuta TASK::TASK_CARRIABLE(prop, -618280886, ped, 0, 512) + flags de mlm1.c f_3e0c.
--   3. Restringe armas, combate y sprint a tope mientras lleva la caja.
--   4. Fallback limpio al torso (SKEL_Spine3) si algún prop concreto no acepta TASK_CARRIABLE.
-- ----------------------------------------------------------------------------
Cargo.carriable_config_requested = false

Data.ALL_CARRIABLE_CONFIGS = {
    CFG.CARRIABLE_CONFIG_BOX,
    CFG.CARRIABLE_CONFIG_BAG,
    CFG.CARRIABLE_CONFIG_BEER_PACK,
    CFG.CARRIABLE_CONFIG_BEER_CRATE,
}

function Cargo.request_box_carriable_config()
    if Cargo.carriable_config_requested or not vise.native.available() then
        return
    end
    if vise.native.resolve("TASK::_REQUEST_CARRIABLE_CONFIG") ~= nil then
        for _, cfg in ipairs(Data.ALL_CARRIABLE_CONFIGS) do
            pcall(vise.native.call, "TASK::_REQUEST_CARRIABLE_CONFIG", "i32,h->", cfg, CFG.ZERO_HANDLE)
        end
        Cargo.carriable_config_requested = true
    end
end

-- Resuelve config de TASK_CARRIABLE (animación/IK nativa) estrictamente desde `item.carryStyle`:
--   "box"  -> siempre CARRIABLE_CONFIG_BOX (-618280886 de mlm1.c, slot 0, flags 512) — cajas y packs de latas
--   "bag"  -> siempre CARRIABLE_CONFIG_BAG (390585735 de carrydata.zmt, slot 0, flags 512)
--   "beer" -> solo cervezas/botellas (CARRIABLE_CONFIG_BEER_PACK o CARRIABLE_CONFIG_BEER_CRATE)
function Cargo.resolve_carriable_task_params(item: OrderItem): (number, number, number)
    if item.carryStyle == "beer" then
        return item.carriable_config or CFG.CARRIABLE_CONFIG_BEER_PACK,
            item.carriable_slot or 0,
            item.carriable_flags or 512
    elseif item.carryStyle == "bag" then
        return CFG.CARRIABLE_CONFIG_BAG, 0, 512
    end
    return CFG.CARRIABLE_CONFIG_BOX, 0, 512
end

function Cargo.get_fallback_attach_params(carry_style: CarryStyle): (number, number, number, number, number, number, number)
    if carry_style == "beer" then
        return CFG.BEER_BONE_TAG, CFG.BEER_OFFSET_X, CFG.BEER_OFFSET_Y, CFG.BEER_OFFSET_Z, CFG.BEER_ROT_X, CFG.BEER_ROT_Y, CFG.BEER_ROT_Z
    elseif carry_style == "bag" then
        return CFG.BAG_BONE_TAG, CFG.BAG_OFFSET_X, CFG.BAG_OFFSET_Y, CFG.BAG_OFFSET_Z, CFG.BAG_ROT_X, CFG.BAG_ROT_Y, CFG.BAG_ROT_Z
    end
    return CFG.CARRY_BONE_TAG, CFG.CARRY_OFFSET_X, CFG.CARRY_OFFSET_Y, CFG.CARRY_OFFSET_Z, CFG.CARRY_ROT_X, CFG.CARRY_ROT_Y, CFG.CARRY_ROT_Z
end

function Cargo.apply_mlm_carrying_flags(prop: string)
    if not Entity.is_entity_valid(prop) then
        return
    end
    -- Flags exactas de mlm1.c (f_3e0c / f_3ef6) y mlm2.c con firma x64 verificada h,u64,b->
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 281474976710656, false)
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 2, true)
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 8, true)
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 32768, true)
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 67108864, true)
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 134217728, true)
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 4294967296, true)
    pcall(vise.native.call, "ENTITY::_SET_ENTITY_CARRYING_FLAG", "h,u64,b->", prop, 8589934592, false)
end

function Cargo.set_carrying_ped_restrictions(ped: string, enabled: boolean)
    if not Entity.is_entity_valid(ped) then
        return
    end
    pcall(vise.native.call, "PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, CFG.PED_CONFIG_FLAG_CARRYING, enabled)
    if enabled then
        pcall(
            vise.native.call,
            "WEAPON::SET_CURRENT_PED_WEAPON",
            "h,u32,b,i32,b,b,i32->",
            ped,
            vise.joaat("WEAPON_UNARMED"),
            true,
            0,
            false,
            false,
            0
        )
    end
end

function Cargo.enforce_carrying_controls_this_tick()
    if not vise.native.available() then
        return
    end
    for _, ctrl in ipairs(Data.CARRY_BLOCKED_CONTROLS) do
        pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", CFG.PAD_PLAYER_CONTROL, ctrl, false)
    end
end

-- Acoplamiento fallback leyendo estrictamente `item.carryStyle` ("box", "beer" o "bag").
function Cargo.attach_prop_to_chest_fallback(prop: string, ped: string, item: OrderItem): boolean
    if not Entity.is_entity_valid(prop) or not Entity.is_entity_valid(ped) then
        return false
    end
    pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", prop, false, false)
    pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", prop, false)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", prop, false, false, false)

    local bone_tag, ox, oy, oz, rx, ry, rz = Cargo.get_fallback_attach_params(item.carryStyle)
    local bone_idx = 0
    if bone_tag > 0 then
        local ok_b, resolved = pcall(vise.native.call, "PED::GET_PED_BONE_INDEX", "h,i32->i32", ped, bone_tag)
        if ok_b and type(resolved) == "number" and resolved >= 0 then
            bone_idx = resolved
        end
    end

    local ok = pcall(
        vise.native.call,
        "ENTITY::ATTACH_ENTITY_TO_ENTITY",
        "h,h,i32,v3,v3,b,b,b,b,i32->",
        prop,
        ped,
        bone_idx,
        ox,
        oy,
        oz,
        rx,
        ry,
        rz,
        false,
        false,
        false,
        false,
        2
    )
    return ok
end

-- Inicia el agarre nativo eligiendo config, slot y flags leyendo estrictamente `item.carryStyle`
function Cargo.start_two_handed_carry(prop: string, ped: string, item: OrderItem): boolean
    if not Entity.is_entity_valid(prop) or not Entity.is_entity_valid(ped) then
        return false
    end
    local cfg, slot, flags = Cargo.resolve_carriable_task_params(item)
    Cargo.request_box_carriable_config()
    if vise.native.resolve("TASK::_REQUEST_CARRIABLE_CONFIG") ~= nil then
        pcall(vise.native.call, "TASK::_REQUEST_CARRIABLE_CONFIG", "i32,h->", cfg, CFG.ZERO_HANDLE)
    end
    Cargo.set_carrying_ped_restrictions(ped, true)

    pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", prop, false, false)
    pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", prop, false)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", prop, true, true, false)

    Cargo.apply_mlm_carrying_flags(prop)

    -- Llamada nativa según `item.carryStyle`:
    --   "box"  -> -618280886 (0xDB25C84A, mlm1.c: cajas y packs de latas)
    --   "bag"  ->  390585735 (0x1747DD87, carrydata.zmt: bolsas)
    --   "beer" -> 1416715920 (0x54715E90) / 222743136 (0x0D46CA60, solo cervezas/botellas)
    local ok = pcall(
        vise.native.call,
        "TASK::TASK_CARRIABLE",
        "h,i32,h,i32,i32->",
        prop,
        cfg,
        ped,
        slot,
        flags
    )
    if not ok then
        Cargo.attach_prop_to_chest_fallback(prop, ped, item)
        return false
    end
    return true
end

function Cargo.release_two_handed_carry(prop: any, ped: string?)
    if ped ~= nil then
        Cargo.set_carrying_ped_restrictions(ped, false)
    end
    if Entity.is_entity_valid(prop) then
        pcall(vise.native.call, "TASK::_REMOVE_TASK_CARRIABLE", "h->", prop)
        pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", prop, false, false)
    end
end

function Cargo.stow_prop_in_trunk(prop: string, veh: string, item: OrderItem, ped: string?): boolean
    if not Entity.is_entity_valid(prop) or not Entity.is_entity_valid(veh) then
        return false
    end
    Cargo.release_two_handed_carry(prop, ped)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", prop, false, false, false)

    local compact = Cargo.is_compact_open_vehicle(veh)
    local px = if compact then 0.0 else item.trunk_pos[1]
    local py = if compact then -0.55 else item.trunk_pos[2]
    local pz = if compact then 0.35 else item.trunk_pos[3]

    local ok = pcall(
        vise.native.call,
        "ENTITY::ATTACH_ENTITY_TO_ENTITY",
        "h,h,i32,v3,v3,b,b,b,b,i32->",
        prop,
        veh,
        0,
        px,
        py,
        pz,
        item.trunk_rot[1],
        item.trunk_rot[2],
        item.trunk_rot[3],
        false,
        false,
        false,
        false,
        2
    )
    return ok
end

function Cargo.is_prop_stowed_in_vehicle(prop: string): boolean
    if not Entity.is_entity_valid(prop) then
        return false
    end
    local ok, attached = pcall(vise.native.call, "ENTITY::IS_ENTITY_ATTACHED_TO_ANY_VEHICLE", "h->b", prop)
    return ok and attached == true
end

function Cargo.is_player_carrying_prop(prop: string, ped: string): boolean
    if not Entity.is_entity_valid(prop) or not Entity.is_entity_valid(ped) then
        return false
    end
    local ok_att, att = pcall(vise.native.call, "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", prop, ped)
    if ok_att and att == true then
        return true
    end
    local ok_st, st = pcall(vise.native.call, "ENTITY::GET_CARRIABLE_ENTITY_STATE", "h->i32", prop)
    return ok_st and st == CFG.CARRIABLE_STATE_CARRIED
end

-- ----------------------------------------------------------------------------
-- Progresión persistente (vise.storage con respaldo seguro en memoria de sesión)
-- ----------------------------------------------------------------------------
type ProgressionState = {
    completedDeliveries: number,
    reputation: number,
    streak: number,
}

Prog.progression = {
    completedDeliveries = 0,
    reputation = 0,
    streak = 0,
}

Prog.progression_storage_mode = "session_memory"

function Prog.is_vise_storage_available(): boolean
    local v: any = vise
    return type(v) == "table"
        and type(v.storage) == "table"
        and type(v.storage.get) == "function"
        and type(v.storage.set) == "function"
end

function Prog.load_stored_nonneg_int(key: string): number
    local ok, val = pcall(function()
        return vise.storage.get(key)
    end)
    if ok and type(val) == "number" and val >= 0 then
        return math.floor(val)
    end
    return 0
end

function Prog.load_progression()
    if Prog.is_vise_storage_available() then
        local ok = pcall(function()
            Prog.progression.completedDeliveries = Prog.load_stored_nonneg_int(CFG.PROGRESSION_KEY_COMPLETED)
            Prog.progression.reputation = Prog.load_stored_nonneg_int(CFG.PROGRESSION_KEY_REPUTATION)
            Prog.progression.streak = Prog.load_stored_nonneg_int(CFG.PROGRESSION_KEY_STREAK)
        end)
        if ok then
            Prog.progression_storage_mode = "vise.storage"
            return
        end
    end
    Prog.progression_storage_mode = "session_memory"
end

function Prog.save_progression()
    if not Prog.is_vise_storage_available() then
        Prog.progression_storage_mode = "session_memory"
        return
    end
    local ok = pcall(function()
        vise.storage.set(CFG.PROGRESSION_KEY_COMPLETED, Prog.progression.completedDeliveries)
        vise.storage.set(CFG.PROGRESSION_KEY_REPUTATION, Prog.progression.reputation)
        vise.storage.set(CFG.PROGRESSION_KEY_STREAK, Prog.progression.streak)
    end)
    Prog.progression_storage_mode = if ok then "vise.storage" else "session_memory"
end

function Prog.get_rank_for_deliveries(count: number): DeliveryRank
    local best: DeliveryRank = Data.DELIVERY_RANKS[1]
    for _, rank in ipairs(Data.DELIVERY_RANKS) do
        if count >= rank.minDeliveries and rank.minDeliveries >= best.minDeliveries then
            best = rank
        end
    end
    return best
end

function Prog.get_current_rank(): DeliveryRank
    if not CFG.ENABLE_PROGRESSION then
        return Data.DELIVERY_RANKS[1]
    end
    return Prog.get_rank_for_deliveries(Prog.progression.completedDeliveries)
end

function Prog.get_streak_bonus_pct(streak_val: number): number
    if not CFG.ENABLE_PROGRESSION or streak_val <= 0 then
        return 0.0
    end
    return math.min(CFG.STREAK_BONUS_MAX, streak_val * CFG.STREAK_BONUS_PER_STEP)
end

function Prog.reset_progression_streak(): number
    if not CFG.ENABLE_PROGRESSION then
        return 0
    end
    local prev = Prog.progression.streak
    if prev > 0 then
        Prog.progression.streak = 0
        Prog.save_progression()
    end
    return prev
end

Prog.load_progression()

-- ----------------------------------------------------------------------------
-- Selección de pedido, destino y punto de recogida
-- ----------------------------------------------------------------------------
function Prog.pick_random_order(
    kind: ("minimarket" | "grocery" | "burger" | "restaurant")?,
    rank: DeliveryRank?
): OrderItem
    local allow_vip = CFG.ENABLE_PROGRESSION and rank ~= nil and rank.unlocksVip
    local target_kind: ("grocery" | "burger")? = nil
    if kind ~= nil then
        target_kind = if kind == "burger" or kind == "restaurant" then "burger" else "grocery"
    end

    local standard_pool: { OrderItem } = {}
    local vip_pool: { OrderItem } = {}
    for _, item in ipairs(Data.ORDER_CATALOG) do
        local kind_ok = target_kind == nil or item.kind == target_kind
        if kind_ok then
            if item.vip_only then
                if allow_vip then
                    table.insert(vip_pool, item)
                end
            else
                table.insert(standard_pool, item)
            end
        end
    end

    -- En rango VIP, ~45% de los pedidos serán pedidos grandes VIP de mayor pago
    if allow_vip and #vip_pool > 0 and (#standard_pool == 0 or math.random() < 0.45) then
        return vip_pool[math.random(1, #vip_pool)]
    end
    if #standard_pool > 0 then
        return standard_pool[math.random(1, #standard_pool)]
    end
    return Data.ORDER_CATALOG[1]
end

-- ----------------------------------------------------------------------------
-- Selector de edificios y viviendas reales por rango de distancia en km
-- Usa exclusivamente edificios reales de `food_delivery_dropoffs.luau` (245
-- edificios urbanos y viviendas) + otros locales de `PICKUP_POINTS` distintos
-- al de origen como refuerzo, excluyendo los últimos 5 destinos entregados
-- (`recentDeliveryIds`) para no repetir y sin generar nunca puntos en autovías.
-- ----------------------------------------------------------------------------
type DestGenInfo = {
    rank_name: string,
    min_dist: number,
    max_dist: number,
    real_dist: number,
    candidates: number,
    source: string,
    id: string,
    zone: string,
    x: number,
    y: number,
    z: number,
    name: string,
}

Prog.last_dest_gen_info = nil
Prog.recentDeliveryIds = {}

function Prog.is_recent_delivery_id(id: string): boolean
    for _, rid in ipairs(Prog.recentDeliveryIds) do
        if rid == id then
            return true
        end
    end
    return false
end

function Prog.record_recent_delivery_id(id: string)
    if #id == 0 then
        return
    end
    for i = #Prog.recentDeliveryIds, 1, -1 do
        if Prog.recentDeliveryIds[i] == id then
            table.remove(Prog.recentDeliveryIds, i)
        end
    end
    table.insert(Prog.recentDeliveryIds, id)
    while #Prog.recentDeliveryIds > CFG.RECENT_DELIVERY_HISTORY_SIZE do
        table.remove(Prog.recentDeliveryIds, 1)
    end
end

function Prog.get_rank_distance_range(rank: DeliveryRank): (number, number)
    local r = Data.RANK_DISTANCE_RANGES[rank.id]
    if r ~= nil then
        return r.minDist, r.maxDist
    end
    return rank.minRouteDistM, rank.maxRouteDistM
end

function Prog.build_pickup_as_dropoff(pt: PickupPoint): MapPoint
    return {
        id = "store_" .. pt.id,
        name = pt.name,
        name_en = pt.name,
        zone = pt.blip_label,
        x = pt.x,
        y = pt.y,
        z = pt.z,
        vip_only = false,
    }
end

function Prog.collect_real_building_candidates(
    origin_x: number,
    origin_y: number,
    origin_id: string?,
    min_d: number,
    max_d: number,
    allow_vip: boolean,
    ignore_recent: boolean,
    include_other_stores: boolean
): ({ MapPoint }, { MapPoint })
    local standard: { MapPoint } = {}
    local vip: { MapPoint } = {}

    for _, pt in ipairs(Data.DROP_OFF_POINTS) do
        local allowed = (not pt.vip_only) or allow_vip
        if allowed and pt.id ~= origin_id and (ignore_recent or not Prog.is_recent_delivery_id(pt.id)) then
            local d = WorldNav.dist2d(origin_x, origin_y, pt.x, pt.y)
            if d >= min_d and d <= max_d then
                if pt.vip_only then
                    table.insert(vip, pt)
                else
                    table.insert(standard, pt)
                end
            end
        end
    end

    if include_other_stores then
        for _, st in ipairs(Data.PICKUP_POINTS) do
            local sid = "store_" .. st.id
            if st.id ~= origin_id and (ignore_recent or not Prog.is_recent_delivery_id(sid)) then
                local d = WorldNav.dist2d(origin_x, origin_y, st.x, st.y)
                if d >= min_d and d <= max_d then
                    table.insert(standard, Prog.build_pickup_as_dropoff(st))
                end
            end
        end
    end

    return standard, vip
end

function Prog.pick_delivery_destination(
    origin_x: number,
    origin_y: number,
    origin_id: string?,
    rank: DeliveryRank?,
    prefer_vip: boolean?
): (MapPoint, DestGenInfo)
    local active_rank = rank or Prog.get_current_rank()
    local allow_vip = CFG.ENABLE_PROGRESSION and active_rank.unlocksVip
    local min_d, max_d = Prog.get_rank_distance_range(active_rank)
    local is_vip_pref = allow_vip and prefer_vip == true

    local chosen: MapPoint? = nil
    local chosen_source = "dropoffs_catalog"
    local total_candidates = 0

    local function pick_from_pools(std: { MapPoint }, vip: { MapPoint }): MapPoint?
        total_candidates = #std + #vip
        if is_vip_pref and #vip > 0 and (#std == 0 or math.random() < 0.70) then
            return vip[math.random(1, #vip)]
        end
        local merged: { MapPoint } = {}
        for _, p in ipairs(std) do
            table.insert(merged, p)
        end
        if allow_vip then
            for _, p in ipairs(vip) do
                table.insert(merged, p)
            end
        end
        if #merged > 0 then
            return merged[math.random(1, #merged)]
        end
        return nil
    end

    -- 1. Edificios reales del catálogo exactos dentro de [minDist, maxDist] sin repetir últimos 5
    local std1, vip1 = Prog.collect_real_building_candidates(origin_x, origin_y, origin_id, min_d, max_d, allow_vip, false, false)
    chosen = pick_from_pools(std1, vip1)

    -- 2. Si hay pocos o ninguno en esa zona, añadir otros locales urbanos de PICKUP_POINTS dentro del rango exacto
    if chosen == nil then
        local std2, vip2 = Prog.collect_real_building_candidates(origin_x, origin_y, origin_id, min_d, max_d, allow_vip, false, true)
        chosen = pick_from_pools(std2, vip2)
        if chosen ~= nil then
            chosen_source = "dropoffs+stores_in_range"
        end
    end

    -- 3. Ampliar ligeramente el margen de distancia ([0.65*min, 1.45*max], mínimo 250 m) sin repetir últimos 5
    if chosen == nil then
        local wide_min = math.max(250.0, min_d * 0.65)
        local wide_max = max_d * 1.45
        local std3, vip3 = Prog.collect_real_building_candidates(origin_x, origin_y, origin_id, wide_min, wide_max, allow_vip, false, true)
        chosen = pick_from_pools(std3, vip3)
        if chosen ~= nil then
            chosen_source = "dropoffs_widened_range"
        end
    end

    -- 4. Permitir repetir recientes si la zona rural solo tiene pocos edificios en ese radio
    if chosen == nil then
        local wide_min = math.max(200.0, min_d * 0.50)
        local wide_max = max_d * 1.75
        local std4, vip4 = Prog.collect_real_building_candidates(origin_x, origin_y, origin_id, wide_min, wide_max, allow_vip, true, true)
        chosen = pick_from_pools(std4, vip4)
        if chosen ~= nil then
            chosen_source = "dropoffs_widened_any"
        end
    end

    -- 5. Respaldo final absoluto: edificio real más cercano al punto medio del rango del nivel (>= 200 m)
    if chosen == nil then
        local target_mid = (min_d + max_d) * 0.5
        local best = Data.DROP_OFF_POINTS[1]
        local best_score = math.huge
        for _, pt in ipairs(Data.DROP_OFF_POINTS) do
            if ((not pt.vip_only) or allow_vip) and pt.id ~= origin_id then
                local d = WorldNav.dist2d(origin_x, origin_y, pt.x, pt.y)
                local penalty = if d < 200.0 then 10000.0 else 0.0
                local score = math.abs(d - target_mid) + penalty
                if score < best_score then
                    best_score = score
                    best = pt
                end
            end
        end
        chosen = best
        total_candidates = 1
        chosen_source = "dropoffs_nearest_fallback"
    end

    local dest = chosen :: MapPoint
    Prog.record_recent_delivery_id(dest.id)

    local real_dist = WorldNav.dist2d(origin_x, origin_y, dest.x, dest.y)
    local display_name = L10n.get_dropoff_display_name(dest)
    local info: DestGenInfo = {
        rank_name = L10n.get_rank_name(active_rank),
        min_dist = min_d,
        max_dist = max_d,
        real_dist = real_dist,
        candidates = total_candidates,
        source = chosen_source,
        id = dest.id,
        zone = dest.zone or "Leonida",
        x = dest.x,
        y = dest.y,
        z = dest.z,
        name = display_name,
    }
    Prog.last_dest_gen_info = info
    return dest, info
end

function Prog.find_nearest_pickup(px: number, py: number): (PickupPoint?, number)
    local best: PickupPoint? = nil
    local best_d = math.huge
    for _, pt in ipairs(Data.PICKUP_POINTS) do
        local d = WorldNav.dist2d(px, py, pt.x, pt.y)
        if d < best_d then
            best_d = d
            best = pt
        end
    end
    return best, best_d
end

-- ----------------------------------------------------------------------------
-- Gestor de blips de recogida y entrega en mapa de pausa + minimapa
-- ----------------------------------------------------------------------------
Blips.blips = WorldNav.BlipTracker.new()
Customer.cast = NpcDirector.Director.new({ default_cleanup_mode = "delete" })

Blips.pickup_blip_ids = {}
Blips.pickup_blips_visible = false
Blips.pickup_blip_sync_timer = 0.0
Blips.package_blip_id = nil
Blips.delivery_blip_id = nil
Blips.next_pickup_blip_id = nil
Blips.dynamic_blip_scan_done = false

type DetectedBlipInfo = {
    source: string,
    id: number,
    sprite: number,
    label: string,
    kind: string,
    x: number,
    y: number,
    z: number,
}
Blips.detected_runtime_blips = {}

-- Escáner dinámico de blips de tiendas en runtime usando las natives nativas de GTA VI 1.0.2.1:
--   MISC::_FIND_BLIP_LOCATION(joaat(id))      -> slot de ubicación del mundo
--   MISC::_GET_LOCATION_BLIP_COORDS(slot, 0)  -> coordenadas reales en vivo (x, y, z)
-- Nota: GET_FIRST_BLIP_INFO_ID / GET_NEXT_BLIP_INFO_ID / GET_BLIP_SPRITE no existen en GTA VI 1.0.2.1
-- y MAP::_GET_RADAR_BLIPS_BY_CATEGORY tiene un desajuste ABI AVX2 (high_abi_mismatch), por lo que
-- este escáner consulta los blips de ubicación de forma 100 % segura.
function Blips.scan_dynamic_map_blips(): number
    if not vise.native.available() then
        return 0
    end
    local has_find = vise.native.resolve("MISC::_FIND_BLIP_LOCATION") ~= nil
    local has_coords = vise.native.resolve("MISC::_GET_LOCATION_BLIP_COORDS") ~= nil
    table.clear(Blips.detected_runtime_blips)

    local synced = 0
    if has_find and has_coords then
        for _, pt in ipairs(Data.PICKUP_POINTS) do
            if pt.id ~= nil and #pt.id > 0 then
                local ok_f, slot = pcall(vise.native.call, "MISC::_FIND_BLIP_LOCATION", "u32->i32", vise.joaat(pt.id))
                if ok_f and type(slot) == "number" and slot >= 0 then
                    local ok_c, lx, ly, lz = pcall(vise.native.call, "MISC::_GET_LOCATION_BLIP_COORDS", "i32,i32->v3", slot, 0)
                    if ok_c and type(lx) == "number" and type(ly) == "number" and type(lz) == "number" then
                        if lx ~= 0.0 or ly ~= 0.0 or lz ~= 0.0 then
                            -- Sincroniza las coordenadas exactas del motor si el blip vivo está registrado
                            pt.x = lx
                            pt.y = ly
                            pt.z = lz
                            synced += 1
                            table.insert(Blips.detected_runtime_blips, {
                                source = "world_location",
                                id = slot,
                                sprite = pt.sprite,
                                label = pt.name,
                                kind = pt.kind,
                                x = lx,
                                y = ly,
                                z = lz,
                            })
                        end
                    end
                end
            end
        end
    end

    -- Registrar también los blips de script creados actualmente (con sus coordenadas reales vía MAP::GET_BLIP_COORDS)
    for idx, bid in pairs(Blips.pickup_blip_ids) do
        local pt = Data.PICKUP_POINTS[idx]
        if pt ~= nil and type(bid) == "number" and bid ~= 0 then
            local ok_c, bx, by, bz = pcall(vise.native.call, "MAP::GET_BLIP_COORDS", "i32->v3", bid)
            if ok_c and (bx ~= 0.0 or by ~= 0.0 or bz ~= 0.0) then
                table.insert(Blips.detected_runtime_blips, {
                    source = "script_pickup",
                    id = bid,
                    sprite = pt.sprite,
                    label = pt.blip_label .. " (" .. pt.name .. ")",
                    kind = pt.kind,
                    x = bx,
                    y = by,
                    z = bz,
                })
            end
        end
    end

    if Blips.package_blip_id ~= nil then
        local ok_c, px_b, py_b, pz_b = pcall(vise.native.call, "MAP::GET_BLIP_COORDS", "i32->v3", Blips.package_blip_id)
        if ok_c and (px_b ~= 0.0 or py_b ~= 0.0 or pz_b ~= 0.0) then
            table.insert(Blips.detected_runtime_blips, {
                source = "script_package",
                id = Blips.package_blip_id,
                sprite = CFG.SPRITE_GROCERY_STORE,
                label = "Pedido (mostrador)",
                kind = "package",
                x = px_b,
                y = py_b,
                z = pz_b,
            })
        end
    end

    if Blips.delivery_blip_id ~= nil then
        local ok_c, dx, dy, dz = pcall(vise.native.call, "MAP::GET_BLIP_COORDS", "i32->v3", Blips.delivery_blip_id)
        if ok_c and (dx ~= 0.0 or dy ~= 0.0 or dz ~= 0.0) then
            table.insert(Blips.detected_runtime_blips, {
                source = "script_delivery",
                id = Blips.delivery_blip_id,
                sprite = CFG.SPRITE_HOUSE,
                label = "Entrega",
                kind = "delivery",
                x = dx,
                y = dy,
                z = dz,
            })
        end
    end

    Blips.dynamic_blip_scan_done = true
    return synced
end

-- Cuatro estilos nativos diferenciados vía GameUI.map.style (Grocery, Burger, Paquete y Casa de entrega)
Blips.grocery_style_hash = nil
Blips.burger_style_hash = nil
Blips.package_style_hash = nil
Blips.dropoff_style_hash = nil
Blips.styles_initialized = false

function Blips.is_world_ready_for_blips(): boolean
    if not vise.native.available() then
        return false
    end
    local ok_p = WorldNav.player_coords()
    return ok_p
end

function Blips.is_blip_alive(id: number): boolean
    if not vise.native.available() or id == 0 then
        return false
    end
    local ok_c, bx, by, bz = pcall(vise.native.call, "MAP::GET_BLIP_COORDS", "i32->v3", id)
    if ok_c and (bx ~= 0.0 or by ~= 0.0 or bz ~= 0.0) then
        return true
    end
    local ok_e, exists = pcall(vise.native.call, "MAP::DOES_BLIP_EXIST", "i32->b", id)
    return ok_e and exists == true
end

function Blips.ensure_custom_blip_styles()
    if Blips.styles_initialized then
        return
    end
    Blips.styles_initialized = true
    if GameUI.map == nil or type(GameUI.map.style) ~= "function" then
        return
    end

    -- 1. Tienda Grocery (icono tienda/bolsa en verde)
    local ok_g, st_g = pcall(GameUI.map.style, "food_delivery_grocery", {
        parent = CFG.BLIP_STYLE_STORE,
        sprite = CFG.SPRITE_GROCERY_STORE,
        sprite_color = 0x4CE670,
        frame_color = 0x144D23,
        size = 1.0,
    })
    if ok_g and type(st_g) == "number" and st_g ~= 0 then
        Blips.grocery_style_hash = st_g
    end

    -- 2. Restaurante Burger (icono comida/restaurante en ámbar/amarillo)
    local ok_b, st_b = pcall(GameUI.map.style, "food_delivery_burger", {
        parent = CFG.BLIP_STYLE_STORE,
        sprite = CFG.SPRITE_BURGER_FOOD,
        sprite_color = 0xFFB833,
        frame_color = 0x6B3D0A,
        size = 1.0,
    })
    if ok_b and type(st_b) == "number" and st_b ~= 0 then
        Blips.burger_style_hash = st_b
    end

    -- 3. Paquete en mostrador/interior (icono discreto verde en minimapa durante PICKUP_PACKAGE)
    local ok_p, st_p = pcall(GameUI.map.style, "food_delivery_package", {
        parent = CFG.BLIP_STYLE_STORE,
        sprite = CFG.SPRITE_GROCERY_STORE,
        sprite_color = 0x4CE670,
        frame_color = 0x144D23,
        size = 0.85,
    })
    if ok_p and type(st_p) == "number" and st_p ~= 0 then
        Blips.package_style_hash = st_p
    end

    -- 4. Vivienda de entrega: parent BLIP_STYLE_STORE (solo minimapa/mapa, NUNCA icono 3D flotando en marquesinas)
    local ok_d, st_d = pcall(GameUI.map.style, "food_delivery_dropoff", {
        parent = CFG.BLIP_STYLE_STORE,
        sprite = CFG.SPRITE_HOUSE,
        sprite_color = 0xFFD93D,
        frame_color = 0x7A5C00,
        size = 1.25,
    })
    if ok_d and type(st_d) == "number" and st_d ~= 0 then
        Blips.dropoff_style_hash = st_d
    end
end

function Blips.create_map_blip(
    x: number,
    y: number,
    z: number,
    custom_style: number?,
    fallback_style: number,
    sprite: number,
    color: number,
    scale: number,
    label_text: string
): number?
    if not vise.native.available() then
        return nil
    end

    -- Si tenemos estilo personalizado registrado, dejar que dibuje su sprite + paleta RGB propios
    if custom_style ~= nil then
        local id = GameUI.blip({
            coords = { x = x, y = y, z = z },
            style = custom_style,
            scale = scale,
            text = label_text,
        })
        if type(id) == "number" and id ~= 0 then
            return id
        end
        id = GameUI.blip({
            coords = { x = x, y = y, z = z },
            style = custom_style,
            scale = scale,
        })
        if type(id) == "number" and id ~= 0 then
            return id
        end
    end

    -- Fallback al estilo base nativo (BLIP_STYLE_STORE o BLIP_STYLE_SAFEHOUSE) + sprite + color
    local id = GameUI.blip({
        coords = { x = x, y = y, z = z },
        style = fallback_style,
        sprite = sprite,
        color = color,
        scale = scale,
        text = label_text,
    })
    if type(id) == "number" and id ~= 0 then
        return id
    end

    local ok, raw_id = pcall(vise.native.call, "MAP::BLIP_ADD_FOR_COORDS", "u32,v3->i32", fallback_style, x, y, z)
    if ok and type(raw_id) == "number" and raw_id ~= 0 then
        pcall(vise.native.call, "MAP::SET_BLIP_SPRITE", "i32,u32,b->", raw_id, sprite, true)
        pcall(vise.native.call, "MAP::_BLIP_OVERRIDE_COLOUR", "i32,b,u32->b", raw_id, true, color)
        pcall(vise.native.call, "HUD::SET_BLIP_SCALE", "i32,f32->b", raw_id, scale)
        return raw_id
    end
    return nil
end

function Blips.hide_pickup_blips()
    Blips.pickup_blips_visible = false
    for idx, id in pairs(Blips.pickup_blip_ids) do
        if type(id) == "number" and id ~= 0 then
            GameUI.remove_blip(id)
            Blips.blips:remove_blip(id)
        end
        Blips.pickup_blip_ids[idx] = nil
    end
end

-- Muestra los MAX_VISIBLE_PICKUP_BLIPS locales más cercanos al jugador para no saturar
-- el pool de blips del juego, mientras los 194 puntos siguen activos para detección de radio.
function Blips.show_pickup_blips()
    if not Blips.is_world_ready_for_blips() then
        return
    end
    Blips.ensure_custom_blip_styles()

    local ok_p, px, py = WorldNav.player_coords()
    if not ok_p then
        return
    end

    -- Ordenar índices por distancia al jugador y elegir los MAX_VISIBLE_PICKUP_BLIPS más cercanos
    local ranked: { { idx: number, d2: number } } = {}
    for i, pt in ipairs(Data.PICKUP_POINTS) do
        local dx = pt.x - px
        local dy = pt.y - py
        table.insert(ranked, { idx = i, d2 = dx * dx + dy * dy })
    end
    table.sort(ranked, function(a, b)
        return a.d2 < b.d2
    end)

    local desired: { [number]: boolean } = {}
    local limit = math.min(#ranked, CFG.MAX_VISIBLE_PICKUP_BLIPS)
    for k = 1, limit do
        desired[ranked[k].idx] = true
    end

    -- Retirar los blips que hayan quedado demasiado lejos
    for idx, id in pairs(Blips.pickup_blip_ids) do
        if not desired[idx] then
            if type(id) == "number" and id ~= 0 then
                GameUI.remove_blip(id)
                Blips.blips:remove_blip(id)
            end
            Blips.pickup_blip_ids[idx] = nil
        end
    end

    -- Crear o mantener los blips deseados
    local created = 0
    for idx in pairs(desired) do
        local pt = Data.PICKUP_POINTS[idx]
        local existing = Blips.pickup_blip_ids[idx]
        if existing == nil or not Blips.is_blip_alive(existing) then
            if existing ~= nil then
                GameUI.remove_blip(existing)
                Blips.pickup_blip_ids[idx] = nil
            end
            local is_restaurant = pt.kind == "burger" or pt.kind == "restaurant"
            local cstyle = if is_restaurant then Blips.burger_style_hash else Blips.grocery_style_hash
            local sprite = if is_restaurant then CFG.SPRITE_BURGER_FOOD else CFG.SPRITE_GROCERY_STORE
            local color = if is_restaurant then CFG.COLOR_YELLOW else CFG.COLOR_GREEN
            local id = Blips.create_map_blip(pt.x, pt.y, pt.z, cstyle, CFG.BLIP_STYLE_STORE, sprite, color, 1.0, pt.blip_label)
            if id ~= nil then
                Blips.pickup_blip_ids[idx] = id
                created += 1
            end
        end
    end
    Blips.pickup_blips_visible = true
    if created > 0 then
        vise.log(string.format("[food_delivery] Blips cercanos en mapa: +%d creados (máx %d visibles de %d totales)", created, limit, #Data.PICKUP_POINTS))
    end
end

function Blips.clear_package_blip()
    if Blips.package_blip_id ~= nil then
        local old_id = Blips.package_blip_id
        Blips.package_blip_id = nil
        GameUI.remove_blip(old_id)
        Blips.blips:remove_blip(old_id)
    end
end

function Blips.set_package_blip(x: number, y: number, z: number, is_restaurant: boolean)
    Blips.clear_package_blip()
    Blips.ensure_custom_blip_styles()
    local sprite = if is_restaurant then CFG.SPRITE_BURGER_FOOD else CFG.SPRITE_GROCERY_STORE
    local id = Blips.create_map_blip(
        x,
        y,
        z,
        Blips.package_style_hash,
        CFG.BLIP_STYLE_STORE,
        sprite,
        CFG.COLOR_GREEN,
        0.85,
        T("blip_order")
    )
    if id ~= nil then
        Blips.package_blip_id = id
    end
end

function Blips.clear_delivery_blip()
    if Blips.delivery_blip_id ~= nil then
        local old_id = Blips.delivery_blip_id
        Blips.delivery_blip_id = nil
        GameUI.remove_blip(old_id)
        Blips.blips:remove_blip(old_id)
    end
    Blips.blips:stop_gps_route(CFG.GPS_SLOT)
    Blips.blips:cleanup()
end

function Blips.set_delivery_blip(dest: MapPoint)
    Blips.clear_delivery_blip()
    Blips.ensure_custom_blip_styles()
    local id = Blips.create_map_blip(
        dest.x,
        dest.y,
        dest.z,
        Blips.dropoff_style_hash,
        CFG.BLIP_STYLE_STORE,
        CFG.SPRITE_HOUSE,
        CFG.COLOR_YELLOW,
        1.25,
        T("blip_delivery")
    )
    if id ~= nil then
        Blips.delivery_blip_id = id
    end
    -- Ruta GPS amarilla estilo misión en slot 3 (NO usa slot 0 del jugador, evita el cuadrado azul)
    Blips.blips:start_gps_route(CFG.GPS_SLOT, dest.x, dest.y, dest.z, {
        color = WorldNav.COLORS.YELLOW,
    })
end

function Blips.clear_next_pickup_blip()
    if Blips.next_pickup_blip_id ~= nil then
        local old_id = Blips.next_pickup_blip_id
        Blips.next_pickup_blip_id = nil
        GameUI.remove_blip(old_id)
        Blips.blips:remove_blip(old_id)
    end
    Blips.blips:stop_gps_route(CFG.GPS_SLOT)
    Blips.blips:cleanup()
end

function Blips.set_next_pickup_blip(pt: PickupPoint)
    Blips.clear_next_pickup_blip()
    Blips.ensure_custom_blip_styles()
    local is_restaurant = pt.kind == "burger" or pt.kind == "restaurant"
    local cstyle = if is_restaurant then Blips.burger_style_hash else Blips.grocery_style_hash
    local sprite = if is_restaurant then CFG.SPRITE_BURGER_FOOD else CFG.SPRITE_GROCERY_STORE
    local color = if is_restaurant then CFG.COLOR_YELLOW else CFG.COLOR_GREEN
    -- `WorldNav.COLORS` solo define WHITE/YELLOW/RED/OBJECTIVE (hashes JOAAT32 `COLOR_*`);
    -- `start_gps_route` acepta ese mismo formato JOAAT32 (`CFG.COLOR_GREEN` = joaat("COLOR_GREEN") = 0x30A77F66).
    local gps_color = if is_restaurant then WorldNav.COLORS.YELLOW else CFG.COLOR_GREEN
    local id = Blips.create_map_blip(
        pt.x,
        pt.y,
        pt.z,
        cstyle,
        CFG.BLIP_STYLE_STORE,
        sprite,
        color,
        1.15,
        pt.blip_label
    )
    if id ~= nil then
        Blips.next_pickup_blip_id = id
    end
    Blips.blips:start_gps_route(CFG.GPS_SLOT, pt.x, pt.y, pt.z, {
        color = gps_color,
    })
end

-- Elige el siguiente local de recogida (evitando repetir el último usado y priorizando 250–1600 m)
function Prog.pick_next_pickup_store(last_store_id: string?, ref_x: number, ref_y: number): PickupPoint?
    if #Data.PICKUP_POINTS == 0 then
        return nil
    end

    local preferred: { PickupPoint } = {}
    local widened: { PickupPoint } = {}
    local closest_alt: PickupPoint? = nil
    local closest_alt_d = math.huge

    for _, pt in ipairs(Data.PICKUP_POINTS) do
        if last_store_id == nil or pt.id ~= last_store_id then
            local d = WorldNav.dist2d(ref_x, ref_y, pt.x, pt.y)
            if d >= CFG.NEXT_PICKUP_MIN_DIST_M and d <= CFG.NEXT_PICKUP_MAX_DIST_M then
                table.insert(preferred, pt)
            elseif d >= 120.0 and d <= 3500.0 then
                table.insert(widened, pt)
            end
            if d < closest_alt_d then
                closest_alt_d = d
                closest_alt = pt
            end
        end
    end

    if #preferred > 0 then
        return preferred[math.random(1, #preferred)]
    end
    if #widened > 0 then
        return widened[math.random(1, #widened)]
    end
    return closest_alt or Data.PICKUP_POINTS[math.random(1, #Data.PICKUP_POINTS)]
end

-- ----------------------------------------------------------------------------
-- Estado del turno, cálculo de mostrador y cierre diferido del maletero
-- ----------------------------------------------------------------------------
State.shift_deliveries = 0
State.shift_earnings = 0
State.order_generation = 0
State.pending_pickup_point = nil
State.pending_close_veh = nil
State.pending_close_timer = 0.0
State.pickup_debug_log_timer = 0.0
State.dest_debug_log_timer = 0.0
State.active_dest_ref = nil
State.active_prop_ref = nil
State.active_item_ref = nil
State.active_customer_ped = nil


-- ============================================================================
-- Gestión del NPC cliente (`customerPed`): spawn a <= 60 m con RequestModel +
-- HasModelLoaded + VISE::_CREATE_PED_TRACKED, altura Z segura sobre el suelo,
-- espera pacífica mirando al jugador, reacción al entregar y borrado seguro.
-- ============================================================================
-- Declaración adelantada de `job` para que `maybe_spawn_customer_npc` nunca lea `job == nil`
local job: any = nil

type CustomerSpawnState = {
    stage: "request_model" | "spawning" | "done",
    model_label: string,
    hash64: string,
    retry_index: number,
    sx: number,
    sy: number,
    sz: number,
    heading: number,
    elapsed_s: number,
    gen: number,
    req_id: number,
    task: any,
}

Customer.observed_customer_hashes = {}
Customer.observed_customer_set = {}
Customer.ped_harvest_timer = 0.0

function Customer.register_verified_customer_hash(hash64: string)
    if #hash64 <= 2 or Customer.observed_customer_set[hash64] then
        return
    end
    if #Customer.observed_customer_hashes >= 24 then
        return
    end
    Customer.observed_customer_set[hash64] = true
    table.insert(Customer.observed_customer_hashes, hash64)
end

for _, h in ipairs(Data.VERIFIED_GTA6_CUSTOMER_HASHES) do
    Customer.register_verified_customer_hash(h)
end

function Customer.release_model_hash_safe(hash64: string?)
    if type(hash64) ~= "string" or #hash64 == 0 or not vise.native.available() then
        return
    end
    pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", hash64)
end

function Customer.is_model_hash_valid(hash64: string?): boolean
    if type(hash64) ~= "string" or #hash64 == 0 or not vise.native.available() then
        return false
    end
    local ok, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", hash64)
    return ok and valid == true
end

-- Recolecta pasivamente hashes 64-bit reales de civiles humanos de Leonida mientras juegas
function Customer.harvest_nearby_human_ped_model(dt: number)
    Customer.ped_harvest_timer += dt
    if Customer.ped_harvest_timer < 2.0 or not vise.native.available() then
        return
    end
    Customer.ped_harvest_timer = 0.0
    local player_ped = Entity.get_player_ped()
    local ok_p, px, py, pz = WorldNav.player_coords()
    if player_ped == nil or not ok_p then
        return
    end
    local near_ped = WorldHelpers.get_nearest_ped({ px, py, pz }, 65.0, player_ped)
    if near_ped ~= nil and Entity.is_entity_valid(near_ped) then
        local ok_h, is_human = pcall(vise.native.call, "PED::IS_PED_HUMAN", "h->b", near_ped)
        local ok_d, is_dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h,b->b", near_ped, false)
        if ok_h and is_human == true and not (ok_d and is_dead == true) then
            local ok_m, model_hex = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", near_ped)
            if ok_m and type(model_hex) == "string" and #model_hex > 2 and Customer.is_model_hash_valid(model_hex) then
                Customer.register_verified_customer_hash(model_hex)
            end
        end
    end
end

function Entity.format_handle_hex(handle: any): string
    if type(handle) ~= "string" or #handle == 0 then
        return "nil/0"
    end
    local len = math.min(8, #handle)
    local out = "0x"
    for i = 1, len do
        out ..= string.format("%02X", string.byte(handle, i))
    end
    return out
end

function Customer.choose_valid_customer_model(px: number, py: number, pz: number): (string, string)
    local player_ped = Entity.get_player_ped()

    -- 1. Prioridad: modelo de un civil humano vivo ya cargado cerca (carga en ~0.05 s, 100 % GTA VI)
    if player_ped ~= nil and vise.native.available() then
        local near_ped = WorldHelpers.get_nearest_ped({ px, py, pz }, 95.0, player_ped)
        if near_ped ~= nil and Entity.is_entity_valid(near_ped) then
            local ok_h, is_human = pcall(vise.native.call, "PED::IS_PED_HUMAN", "h->b", near_ped)
            local ok_d, is_dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h,b->b", near_ped, false)
            if ok_h and is_human == true and not (ok_d and is_dead == true) then
                local ok_m, model_hex = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", near_ped)
                if ok_m and type(model_hex) == "string" and #model_hex > 2 and Customer.is_model_hash_valid(model_hex) then
                    Customer.register_verified_customer_hash(model_hex)
                    return "civil_zona(" .. model_hex .. ")", model_hex
                end
            end
        end
    end

    -- 2. Pool de hashes 100 % reales de civiles de GTA VI observados en Leonida (incluye 0x69BE63292F881387)
    local valid_pool: { string } = {}
    for _, h in ipairs(Customer.observed_customer_hashes) do
        if Customer.is_model_hash_valid(h) then
            table.insert(valid_pool, h)
        end
    end
    if #valid_pool > 0 then
        local chosen = valid_pool[math.random(1, #valid_pool)]
        return "civil_gta6(" .. chosen .. ")", chosen
    end

    -- 3. Respaldo fijo verificado en GTA VI 1.0.2.1 (`0x69BE63292F881387`)
    return "civil_fallback(" .. CFG.CUSTOMER_FALLBACK_HASH .. ")", CFG.CUSTOMER_FALLBACK_HASH
end

function Customer.cleanup_customer_spawn_state(ctx: MissionFlow.FlowContext)
    local st: CustomerSpawnState? = ctx.data.customer_spawn
    if st == nil then
        return
    end
    if st.task ~= nil then
        pcall(function()
            st.task:release()
        end)
        st.task = nil
    end
    if st.stage ~= "done" then
        Customer.release_model_hash_safe(st.hash64)
    end
    st.stage = "done"
    ctx.data.customer_spawn = nil
end

function Customer.delete_customer_ped_safe(cped: any)
    if cped == State.active_customer_ped then
        State.active_customer_ped = nil
    end
    if not Entity.is_entity_valid(cped) then
        return
    end
    local h = cped :: string
    NpcDirector.clear_tasks(h, true)
    local buf = buffer.create(16)
    buffer.writestring(buf, 0, h, 16)
    local ok_del = pcall(vise.native.call, "PED::DELETE_PED", "buf->", buf)
    if not ok_del or Entity.is_entity_valid(h) then
        local b2 = buffer.create(16)
        buffer.writestring(b2, 0, h, 16)
        pcall(vise.native.call, "ENTITY::SET_PED_AS_NO_LONGER_NEEDED", "buf->", b2)
        local b3 = buffer.create(16)
        buffer.writestring(b3, 0, h, 16)
        pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", b3)
    end
end

function Customer.configure_customer_waiting(cped: string, look_x: number, look_y: number, look_z: number)
    if not Entity.is_entity_valid(cped) then
        return
    end
    -- Visibilidad, entidad de misión y comportamiento pacífico/no hostil
    pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b,b->", cped, true, false)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", cped, true, true)
    pcall(vise.native.call, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", cped, true)
    pcall(vise.native.call, "PED::SET_PED_FLEE_ATTRIBUTES", "h,i32,b->", cped, 0, false)
    pcall(vise.native.call, "PED::SET_PED_COMBAT_ATTRIBUTES", "h,i32,b->", cped, 17, true)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", cped, true)
    pcall(vise.native.call, "TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", cped, look_x, look_y, look_z, 2500)
    NpcDirector.set_scenario(cped, CFG.CUSTOMER_SCENARIO_WAIT, {
        duration_ms = -1,
        play_enter_anim = false,
        keep_blocking = true,
    })
end

-- Construye el struct T2540 (`audSpeechParams`, 96 bytes) verificado en GTA VI 1.0.2.1
-- para `AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE` ("h,buf->b"):
--   +0x00..0x07: cabecera de objeto (0)
--   +0x08..0x0F: f_0 puntero de string (0 al usar hash en f_8)
--   +0x10 (u32): f_8 speechContextHash
--   +0x14 (u32): f_c voiceNameHash (0 = voz ambiental propia del modelo del NPC)
--   +0x18 (i32): f_10 variationNumber (0 = variación aleatoria)
--   +0x1C (u32): f_14 speechParamsHash (`SPEECH_PARAMS_FORCE` / `SPEECH_PARAMS_STANDARD`)
--   +0x20 (u32): f_18 = 1 | +0x24 (u32): f_1c = 0 | +0x28 (u32): f_20 = 2 (valores de `smuggler.c`)
--   +0x2C..0x3B: f_24 handle de 16 bytes del ped oyente (jugador)
--   +0x44 (u8):  f_3c = 0 | +0x45 (u8): f_3d = 1 (audible y subtítulos nativos del motor)
function Customer.build_ambient_speech_params_buf(
    context_hash: number,
    speech_params_hash: number,
    listener_ped: any
): buffer
    local buf = buffer.create(0x60)
    buffer.writeu32(buf, 0x10, context_hash)
    buffer.writeu32(buf, 0x14, 0)
    buffer.writei32(buf, 0x18, 0)
    buffer.writeu32(buf, 0x1C, speech_params_hash)
    buffer.writeu32(buf, 0x20, 1)
    buffer.writeu32(buf, 0x24, 0)
    buffer.writeu32(buf, 0x28, 2)
    if type(listener_ped) == "string" and #listener_ped == 16 then
        buffer.writestring(buf, 0x2C, listener_ped, 16)
    end
    buffer.writeu8(buf, 0x44, 0)
    buffer.writeu8(buf, 0x45, 1)
    return buf
end

-- Reproduce una línea de diálogo ambiental nativa en la voz real del NPC cliente.
-- Prioriza el primer contexto que `AUDIO::DOES_CONTEXT_EXIST_FOR_THIS_PED` confirme para ese ped,
-- y cae a los contextos registrados del nivel de entrega si ninguno reporta coincidencia previa.
function Customer.play_customer_ambient_speech(cped: any, delivery_tier: string): (boolean, string, boolean, boolean, number, boolean)
    if not Entity.is_entity_valid(cped) then
        return false, "none", false, false, 0, false
    end

    local h = cped :: string
    local ok_v, raw_voice = pcall(vise.native.call, "AUDIO::GET_AMBIENT_VOICE_NAME_HASH", "h->u32", h)
    local voice_hash = if ok_v and type(raw_voice) == "number" then raw_voice else 0

    local ok_p, player_ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    local listener = if ok_p and Entity.is_entity_valid(player_ped) then player_ped else nil

    local base_list = Data.CUSTOMER_SPEECH_CONTEXTS_NORMAL
    if delivery_tier == "fast" then
        base_list = Data.CUSTOMER_SPEECH_CONTEXTS_FAST
    elseif delivery_tier == "barely" then
        base_list = Data.CUSTOMER_SPEECH_CONTEXTS_BARELY
    end

    -- Ordenar: primero los contextos confirmados para este ped concreto, luego el resto como respaldo
    local ordered: { { name: string, hash: number, ped_match: boolean } } = {}
    local fallback: { { name: string, hash: number, ped_match: boolean } } = {}
    for _, ctx_name in ipairs(base_list) do
        local ctx_hash = vise.joaat(ctx_name)
        local ok_ex, exists = pcall(vise.native.call, "AUDIO::DOES_CONTEXT_EXIST_FOR_THIS_PED", "h,u32,b->b", h, ctx_hash, false)
        if ok_ex and exists == true then
            table.insert(ordered, { name = ctx_name, hash = ctx_hash, ped_match = true })
        else
            table.insert(fallback, { name = ctx_name, hash = ctx_hash, ped_match = false })
        end
    end
    for _, entry in ipairs(fallback) do
        table.insert(ordered, entry)
    end

    local last_ctx = if #ordered > 0 then ordered[1].name else "GENERIC_THANKS"
    local last_ok = false
    local last_match = false
    for idx, entry in ipairs(ordered) do
        last_ctx = entry.name
        last_match = entry.ped_match
        local params_buf = Customer.build_ambient_speech_params_buf(entry.hash, CFG.SPEECH_PARAMS_FORCE_HASH, listener)
        local ok_play, played = pcall(vise.native.call, "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,buf->b", h, params_buf)
        last_ok = ok_play
        if ok_play and played == true then
            return true, entry.name, true, true, voice_hash, entry.ped_match
        end
        if idx == 1 then
            local std_buf = Customer.build_ambient_speech_params_buf(entry.hash, CFG.SPEECH_PARAMS_STANDARD_HASH, listener)
            local ok_std, played_std = pcall(vise.native.call, "AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE", "h,buf->b", h, std_buf)
            last_ok = last_ok or ok_std
            if ok_std and played_std == true then
                return true, entry.name, true, true, voice_hash, entry.ped_match
            end
        end
    end

    return true, last_ctx, last_ok, false, voice_hash, last_match
end

function Customer.release_customer_walk_away(cped: any)
    if cped == State.active_customer_ped then
        State.active_customer_ped = nil
    end
    if Entity.is_entity_valid(cped) then
        local h = cped :: string
        pcall(vise.native.call, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h, false)
        pcall(vise.native.call, "PED::SET_BLOCKING_OF_NON_TEMPORARY_EVENTS", "h,b->", h, false)
        NpcDirector.clear_tasks(h, false)
        NpcDirector.set_ambient_wander(h, { radius = 12.0, keep_blocking = false })
        local b1 = buffer.create(16)
        buffer.writestring(b1, 0, h, 16)
        pcall(vise.native.call, "ENTITY::SET_PED_AS_NO_LONGER_NEEDED", "buf->", b1)
        local b2 = buffer.create(16)
        buffer.writestring(b2, 0, h, 16)
        pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", b2)
    end
    -- Liberar en NpcDirector para que el cliente pueda alejarse caminando en vez de borrarse de golpe
    Customer.cast:cleanup("release")
end

-- Spawnea y actualiza la carga del NPC cliente al entrar en <= 60.0 m (2D) del destino:
--   1. Elige un modelo humano válido (civil cercano ya cargado o `a_m_y_skater_01`).
--   2. Pide `STREAMING::REQUEST_MODEL` y espera a `STREAMING::HAS_MODEL_LOADED`.
--   3. Calcula altura Z segura (suelo exacto + 0.15 m, o max(dest.z, pz) + 0.20 m si falla).
--   4. Crea el ped con `ViseHelpers.create_ped_tracked` y lo orienta mirando al jugador.
function Customer.maybe_spawn_customer_npc(ctx: MissionFlow.FlowContext, px: number, py: number, pz: number, dt_s: number)
    if not CFG.ENABLE_CUSTOMER_NPC or not vise.native.available() then
        return
    end
    if Entity.is_entity_valid(ctx.data.customerPed) then
        return
    end

    local dest: MapPoint = ctx.data.dest
    local dist_to_dest = Entity.dist_2d_xy(px, py, dest.x, dest.y)

    -- Paso 1: iniciar petición de modelo al entrar en <= 60.0 m (2D)
    if ctx.data.customer_spawn == nil then
        if ctx.data.customer_spawn_started or dist_to_dest > CFG.CUSTOMER_SPAWN_RADIUS_M then
            return
        end
        ctx.data.customer_spawn_started = true

        -- Posición junto al punto de entrega (ligeramente a un lado hacia el jugador para ser bien visible)
        local vx = px - dest.x
        local vy = py - dest.y
        local d = math.sqrt(vx * vx + vy * vy)
        local sx = dest.x + (if d > 0.5 then (vx / d) * 1.1 else 0.8)
        local sy = dest.y + (if d > 0.5 then (vy / d) * 1.1 else 0.0)

        -- Altura Z segura: si GetGroundZ falla, usar max(dest.z, pz) + 0.20 para no nacer bajo el mapa
        local ref_z = math.max(dest.z, pz)
        local gz, exact_ground = WorldNav.resolve_ground_z(sx, sy, ref_z + 2.0, ref_z, {
            request_collision = true,
            probe_offsets = { 1.5, 4.0, 8.0 },
            fallback_heights = {},
            use_approx_fallback = false,
        })
        local sz: number
        if exact_ground and gz >= ref_z - 4.0 and gz <= ref_z + 4.0 then
            sz = gz + 0.15
        else
            sz = ref_z + 0.20
        end

        local heading = WorldNav.heading_between(sx, sy, px, py)
        local model_label, hash64 = Customer.choose_valid_customer_model(px, py, pz)

        pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", hash64)
        local st: CustomerSpawnState = {
            stage = "request_model",
            model_label = model_label,
            hash64 = hash64,
            retry_index = 1,
            sx = sx,
            sy = sy,
            sz = sz,
            heading = heading,
            elapsed_s = 0.0,
            gen = State.order_generation,
            req_id = 0,
            task = nil,
        }
        ctx.data.customer_spawn = st
        vise.log(string.format(
            "[food_delivery] Intentando spawn NPC cliente... modelo=%s | hash=%s | coords=(%.2f, %.2f, %.2f) | ground_exact=%s | dist2D=%.1f m",
            model_label,
            hash64,
            sx,
            sy,
            sz,
            tostring(exact_ground),
            dist_to_dest
        ))
        return
    end

    local st: CustomerSpawnState = ctx.data.customer_spawn
    if st.stage == "done" then
        return
    end

    -- Paso 2: esperar a que el modelo cargue (`STREAMING::HAS_MODEL_LOADED`)
    if st.stage == "request_model" then
        st.elapsed_s += dt_s
        local ok_l, loaded = pcall(vise.native.call, "STREAMING::HAS_MODEL_LOADED", "u64->b", st.hash64)
        if ok_l and loaded == true then
            -- Re-nivelar Z justo antes de crear el ped ahora que el jugador está aún más cerca
            local ref_z = math.max(dest.z, pz)
            local gz2, exact2 = WorldNav.resolve_ground_z(st.sx, st.sy, ref_z + 2.0, ref_z, {
                request_collision = false,
                probe_offsets = { 1.5, 4.0 },
                fallback_heights = {},
                use_approx_fallback = false,
            })
            if exact2 and gz2 >= ref_z - 4.0 and gz2 <= ref_z + 4.0 then
                st.sz = gz2 + 0.15
            else
                st.sz = ref_z + 0.20
            end
            st.heading = WorldNav.heading_between(st.sx, st.sy, px, py)

            local req_id = ViseHelpers.create_ped_tracked(st.hash64, st.sx, st.sy, st.sz, st.heading)
            st.req_id = req_id
            vise.log(string.format(
                "[food_delivery] NPC DEBUG: hash=%s | HasModelLoaded=true (%.2f s) | create_ped_req=%d | coords=(%.2f, %.2f, %.2f)",
                st.hash64,
                st.elapsed_s,
                req_id,
                st.sx,
                st.sy,
                st.sz
            ))
            if req_id > 0 then
                st.task = ViseHelpers.new_tracked_spawn(req_id, 6.0)
                st.stage = "spawning"
                st.elapsed_s = 0.0
            else
                vise.log("[food_delivery] NPC DEBUG: CreatePed devolvió req=0 / handle=nil para hash=" .. st.hash64)
                Customer.release_model_hash_safe(st.hash64)
                st.stage = "done"
            end
            return
        end

        if st.elapsed_s >= CFG.CUSTOMER_MODEL_LOAD_TIMEOUT_S then
            vise.log(string.format(
                "[food_delivery] NPC DEBUG: hash=%s | HasModelLoaded=false (timeout %.1f s)",
                st.hash64,
                st.elapsed_s
            ))
            Customer.release_model_hash_safe(st.hash64)
            -- Probar con el siguiente hash verificado del pool de Leonida (p. ej. 0x69BE63292F881387)
            local next_hash: string? = nil
            while st.retry_index <= #Customer.observed_customer_hashes do
                local cand = Customer.observed_customer_hashes[st.retry_index]
                st.retry_index += 1
                if cand ~= st.hash64 and Customer.is_model_hash_valid(cand) then
                    next_hash = cand
                    break
                end
            end
            if next_hash ~= nil then
                st.model_label = "civil_reintento(" .. next_hash .. ")"
                st.hash64 = next_hash
                st.elapsed_s = 0.0
                pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", next_hash)
                vise.log("[food_delivery] NPC DEBUG: reintentando RequestModel con hash=" .. next_hash)
            else
                st.stage = "done"
            end
        end
        return
    end

    -- Paso 3: recoger el handle exacto de `customerPed` desde `ViseHelpers.new_tracked_spawn`
    if st.stage == "spawning" and st.task ~= nil then
        local status, npc = st.task:poll(dt_s)
        if status == "pending" then
            return
        end
        st.task = nil
        Customer.release_model_hash_safe(st.hash64)
        st.stage = "done"

        if status ~= "ready" or npc == nil or not Entity.is_entity_valid(npc) then
            vise.log(string.format(
                "[food_delivery] NPC DEBUG: CreatePed falló | hash=%s | estado=%s | handle=%s",
                st.hash64,
                tostring(status),
                Entity.format_handle_hex(npc)
            ))
            return
        end

        if job == nil or not job:is_running() or st.gen ~= State.order_generation then
            Customer.delete_customer_ped_safe(npc)
            return
        end

        ctx.data.customerPed = npc
        State.active_customer_ped = npc
        Customer.cast:track(npc, "customer")
        pcall(
            vise.native.call,
            "ENTITY::SET_ENTITY_COORDS_NO_OFFSET",
            "h,v3,b,b,b,f32->",
            npc,
            st.sx,
            st.sy,
            st.sz,
            false,
            false,
            false,
            st.heading
        )
        Customer.configure_customer_waiting(npc, px, py, pz)
        local ok_c, rx, ry, rz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", npc, false)
        local fx = if ok_c and type(rx) == "number" then rx else st.sx
        local fy = if ok_c and type(ry) == "number" then ry else st.sy
        local fz = if ok_c and type(rz) == "number" then rz else st.sz
        vise.log(string.format(
            "[food_delivery] NPC DEBUG: customerPed CREADO CON ÉXITO | hash=%s | handle=%s | coords=(%.2f, %.2f, %.2f) | destino='%s'",
            st.hash64,
            Entity.format_handle_hex(npc),
            fx,
            fy,
            fz,
            dest.name
        ))
    end
end

-- Gira al cliente suavemente hacia el jugador mientras espera en la puerta
function Customer.keep_customer_facing_player(ctx: MissionFlow.FlowContext, px: number, py: number, pz: number, dt_s: number)
    local cped = ctx.data.customerPed
    if not Entity.is_entity_valid(cped) then
        return
    end
    ctx.data.customer_face_timer = (ctx.data.customer_face_timer or 0.0) + dt_s
    if ctx.data.customer_face_timer >= 2.2 then
        ctx.data.customer_face_timer = 0.0
        pcall(vise.native.call, "TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", cped :: string, px, py, pz, 1800)
    end
end

-- Nivela únicamente la altura Z del edificio destino al suelo real al acercarse (< 90 m),
-- sin desplazar jamás las coordenadas horizontales (x, y) hacia ninguna carretera.
function Customer.snap_destination_ground_z(dest: MapPoint, ref_z: number)
    local gz, exact = WorldNav.resolve_ground_z(dest.x, dest.y, ref_z + 2.0, ref_z, {
        probe_offsets = { 1.5, 4.0, 8.0 },
        fallback_heights = {},
        use_approx_fallback = false,
    })
    -- Evitar tejados/marquesinas: aceptar solo si está a +/- 4 m de la altura de calle del jugador
    if exact and gz >= ref_z - 4.0 and gz <= ref_z + 4.0 then
        dest.z = gz
    else
        dest.z = ref_z
    end
end

-- Volcado periódico discreto en vise.log cuando el jugador se acerca al destino (solo si DEBUG_LOGS = true)
function Customer.log_dest_proximity_debug(state_name: string, ped: string, px: number, py: number, pz: number, dest: MapPoint, prop: any, dt_s: number)
    if not CFG.DEBUG_LOGS then
        return
    end
    local d2 = Entity.dist_2d_xy(px, py, dest.x, dest.y)
    if d2 > 25.0 then
        State.dest_debug_log_timer = 0.0
        return
    end
    State.dest_debug_log_timer += dt_s
    if State.dest_debug_log_timer < CFG.DEST_DEBUG_LOG_INTERVAL_S then
        return
    end
    State.dest_debug_log_timer = 0.0
    local carrying = prop ~= nil and Cargo.is_player_carrying_prop(prop, ped)
    local in_veh = Entity.is_player_in_any_vehicle(ped)
    vise.log(string.format(
        "[food_delivery] DESTINO DEBUG | estado=%s | dist2D=%.2f m (radio=%.1f m) | en_mano=%s | en_veh=%s | jugador=(%.2f,%.2f,%.2f) | dest=(%.2f,%.2f,%.2f)",
        state_name,
        d2,
        CFG.DOOR_HANDOFF_RADIUS_M,
        tostring(carrying),
        tostring(in_veh),
        px,
        py,
        pz,
        dest.x,
        dest.y,
        dest.z
    ))
end

-- Busca el NPC del Staff / dependiente más cercano dentro de la tienda (radio ~10 m, excluyendo al jugador)
function Customer.find_nearest_store_staff(player_ped: string, px: number, py: number, pz: number, origin: PickupPoint?): string?
    if not vise.native.available() then
        return nil
    end
    local search_x = if origin ~= nil then origin.x else px
    local search_y = if origin ~= nil then origin.y else py
    local search_z = if origin ~= nil then origin.z else pz

    local function valid_staff(cand: any): boolean
        if cand == nil or cand == player_ped or not Entity.is_entity_valid(cand) then
            return false
        end
        local h = cand :: string
        local ok_h, is_human = pcall(vise.native.call, "PED::IS_PED_HUMAN", "h->b", h)
        local ok_d, is_dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h,b->b", h, false)
        if not (ok_h and is_human == true) or (ok_d and is_dead == true) then
            return false
        end
        return not Entity.is_player_in_any_vehicle(h)
    end

    -- 1. Primero alrededor del jugador (radio 10 m) para capturar al dependiente con el que estás hablando
    local near_p = WorldHelpers.get_nearest_ped({ px, py, pz }, 10.0, player_ped)
    if valid_staff(near_p) then
        return near_p
    end

    -- 2. Respaldo alrededor del centro de la tienda (radio 10 m)
    if origin ~= nil then
        local near_s = WorldHelpers.get_nearest_ped({ search_x, search_y, search_z }, 10.0, player_ped)
        if valid_staff(near_s) then
            return near_s
        end
    end
    return nil
end

-- Resuelve las coordenadas donde spawnear el paquete físico dentro de la tienda:
--   1. Si la tienda tiene `pickupCoords` manuales (food_delivery_locations.luau o CUSTOM_PICKUP_COORDS), las usa.
--   2. Si no, busca el NPC del Staff más cercano (radio 10 m) y coloca el paquete justo delante de él
--      (~0.90 m al frente a altura de mostrador) usando su orientación real.
--   3. Solo si no hay ningún NPC cerca, usa el respaldo seguro cerca del jugador/tienda.
function Customer.resolve_package_spawn_coords(
    origin: PickupPoint?,
    ped: string,
    px: number,
    py: number,
    pz: number
): (number, number, number, string)
    if origin ~= nil then
        local pc = origin.pickupCoords or Data.CUSTOM_PICKUP_COORDS[origin.id]
        if type(pc) == "table" and type(pc[1]) == "number" and type(pc[2]) == "number" and type(pc[3]) == "number" then
            return pc[1], pc[2], pc[3], "pickupCoords"
        end
    end

    -- Prioridad 2: mostrador justo delante del Staff member más cercano (~0.90 m al frente, altura de mostrador)
    local staff = Customer.find_nearest_store_staff(ped, px, py, pz, origin)
    if staff ~= nil then
        local ok_sc, sx, sy, sz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", staff, false)
        local ok_off, ox, oy, oz = pcall(
            vise.native.call,
            "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3",
            staff,
            0.0,
            0.90, -- 0.90 m al frente del dependiente (sobre el mostrador)
            0.05 -- origen del ped ≈ altura de cintura/mostrador; PLACE_ENTITY_ON_GROUND_PROPERLY apoya sobre el mostrador
        )
        if ok_off and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" then
            vise.log(string.format(
                "[food_delivery] Staff member localizado en (%.2f, %.2f, %.2f) -> paquete en mostrador (%.2f, %.2f, %.2f)",
                if ok_sc and type(sx) == "number" then sx else ox,
                if ok_sc and type(sy) == "number" then sy else oy,
                if ok_sc and type(sz) == "number" then sz else oz,
                ox,
                oy,
                oz
            ))
            return ox, oy, oz, "mostrador_staff"
        end
    end

    -- Prioridad 3: respaldo seguro cerca del jugador/tienda si no se detectó ningún NPC
    local fx = px
    local fy = py
    if origin ~= nil then
        local vx = px - origin.x
        local vy = py - origin.y
        local d = math.sqrt(vx * vx + vy * vy)
        if d >= 1.8 then
            fx = origin.x + (vx / d) * CFG.PACKAGE_FALLBACK_OFFSET_M
            fy = origin.y + (vy / d) * CFG.PACKAGE_FALLBACK_OFFSET_M
        else
            local ok_off, ox, oy = pcall(
                vise.native.call,
                "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
                "h,v3->v3",
                ped,
                0.0,
                CFG.PACKAGE_FALLBACK_OFFSET_M,
                0.0
            )
            if ok_off and type(ox) == "number" and type(oy) == "number" then
                fx = ox
                fy = oy
            else
                fx = origin.x + CFG.PACKAGE_FALLBACK_OFFSET_M
                fy = origin.y
            end
        end
    else
        local ok_off, ox, oy = pcall(
            vise.native.call,
            "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3",
            ped,
            0.0,
            CFG.PACKAGE_FALLBACK_OFFSET_M,
            0.0
        )
        if ok_off and type(ox) == "number" and type(oy) == "number" then
            fx = ox
            fy = oy
        end
    end

    -- Sondeo de suelo interior estricto cerca de `pz` (nunca sondea a +50 m para no dar en el tejado)
    local floor_fallback = pz - 0.95
    local gz = WorldNav.resolve_ground_z(fx, fy, pz, floor_fallback, {
        probe_offsets = { 0.8, 1.4 },
        fallback_heights = {},
        use_approx_fallback = false,
    })
    if gz > pz + 1.2 or gz < pz - 2.2 then
        gz = floor_fallback
    end
    return fx, fy, gz, "respaldo_1.5m"
end

function Cargo.schedule_trunk_close(veh: string)
    State.pending_close_veh = veh
    State.pending_close_timer = CFG.TRUNK_CLOSE_DELAY_S
end

-- Helper de temporizador máximo de entrega: actualiza el contador y expira el pedido al llegar a 0
function Job.tick_delivery_timer(ctx: MissionFlow.FlowContext, dt_s: number): (boolean, number)
    ctx.data.route_elapsed_s = (ctx.data.route_elapsed_s or 0.0) + dt_s
    local limit_s: number = ctx.data.time_limit_s or CFG.DELIVERY_MIN_LIMIT_S
    local rem = math.max(0, math.ceil(limit_s - ctx.data.route_elapsed_s))

    local cur_integrity = math.clamp(ctx.data.cargo_integrity or 100.0, 0.0, 100.0)
    Hud.timer_hud_visible = true
    Hud.timer_hud_total_s = math.max(1, limit_s)
    Hud.timer_hud_remaining_s = rem
    Hud.cargo_hud_visible = CFG.ENABLE_CARGO_DAMAGE
    Hud.cargo_hud_integrity = cur_integrity
    Hud.timer_hud_tip_active = (ctx.data.route_elapsed_s <= (limit_s * CFG.TIP_TIME_RATIO))
        and (not CFG.ENABLE_CARGO_DAMAGE or cur_integrity >= 50.0)

    if not ctx.data.warned_60s and rem <= 60 and rem > 20 then
        ctx.data.warned_60s = true
        Hud.show_native_toast(T("toast_time_1min_title"), T("toast_time_1min_body"), 4.0)
    elseif not ctx.data.warned_20s and rem <= 20 and rem > 0 then
        ctx.data.warned_20s = true
        Hud.show_native_toast(T("toast_time_20s_title"), T("toast_time_20s_body"), 4.0)
    end

    if rem <= 0 then
        Hud.clear_timer_hud()
        ctx:fail(T("toast_order_expired_reason"))
        return true, 0
    end
    return false, rem
end

-- Detección de impactos del vehículo (solo durante `drive_to_drop`, mientras la carga va en el vehículo)
function Cargo.tick_cargo_damage(ctx: MissionFlow.FlowContext, dt_s: number): boolean
    if not CFG.ENABLE_CARGO_DAMAGE then
        return false
    end

    local cd: number = ctx.data.cargo_impact_cooldown or 0.0
    if cd > 0.0 then
        ctx.data.cargo_impact_cooldown = math.max(0.0, cd - dt_s)
    end

    local veh: string? = ctx.data.vehicle
    if not Entity.is_entity_valid(veh) then
        local ped = Entity.get_player_ped()
        if ped ~= nil then
            local ok_v, cur_veh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
            if ok_v and Entity.is_entity_valid(cur_veh) then
                veh = cur_veh
                ctx.data.vehicle = cur_veh
            end
        end
    end
    if veh == nil or not Entity.is_entity_valid(veh) then
        ctx.data.cargo_last_speed = nil
        ctx.data.cargo_last_body_hp = nil
        return false
    end

    local ok_s, speed_val = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
    local ok_b, body_hp_val = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", veh)
    local ok_c, collided_val = pcall(vise.native.call, "ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", "h->b", veh)

    local cur_speed = if ok_s and type(speed_val) == "number" then speed_val else nil
    local cur_body_hp = if ok_b and type(body_hp_val) == "number" then body_hp_val else nil
    local collided = ok_c and collided_val == true

    if cur_speed == nil and cur_body_hp == nil then
        return false
    end

    local prev_speed: number? = ctx.data.cargo_last_speed
    local prev_body_hp: number? = ctx.data.cargo_last_body_hp
    ctx.data.cargo_last_speed = cur_speed
    ctx.data.cargo_last_body_hp = cur_body_hp

    -- Primer muestreo: establecer línea base sin restar integridad
    if prev_speed == nil and prev_body_hp == nil then
        return false
    end
    if (ctx.data.cargo_impact_cooldown or 0.0) > 0.0 then
        return false
    end

    local speed_drop = if prev_speed ~= nil and cur_speed ~= nil then math.max(0.0, prev_speed - cur_speed) else 0.0
    local body_drop = if prev_body_hp ~= nil and cur_body_hp ~= nil then math.max(0.0, prev_body_hp - cur_body_hp) else 0.0

    local strong_body_hit = body_drop >= CFG.CARGO_BODY_HEALTH_DROP_MIN
    local strong_collision_decel = collided and speed_drop >= CFG.CARGO_DELTA_SPEED_MIN_MPS
    local extreme_decel = speed_drop >= (CFG.CARGO_DELTA_SPEED_MIN_MPS * 1.6)
    if not strong_body_hit and not strong_collision_decel and not extreme_decel then
        return false
    end

    local sev_speed = math.clamp((speed_drop - CFG.CARGO_DELTA_SPEED_MIN_MPS) / 14.0, 0.0, 1.0)
    local sev_body = math.clamp((body_drop - CFG.CARGO_BODY_HEALTH_DROP_MIN) / 120.0, 0.0, 1.0)
    local severity = math.max(sev_speed, sev_body)
    local damage = CFG.CARGO_DAMAGE_MIN_PCT + severity * (CFG.CARGO_DAMAGE_MAX_PCT - CFG.CARGO_DAMAGE_MIN_PCT)

    local item: OrderItem? = ctx.data.item
    local is_beer = item ~= nil and item.carryStyle == "beer"
    if is_beer then
        damage *= CFG.CARGO_FRAGILE_BEER_MULT
    end

    local old_integrity: number = ctx.data.cargo_integrity or 100.0
    local new_integrity = math.clamp(old_integrity - damage, 0.0, 100.0)
    ctx.data.cargo_integrity = new_integrity
    Hud.cargo_hud_integrity = new_integrity
    ctx.data.cargo_impact_cooldown = CFG.CARGO_IMPACT_COOLDOWN_S

    vise.log(string.format(
        "[food_delivery] Impacto en carga: -%.1f%% (%.1f%% -> %.1f%%) | speed_drop=%.2f m/s | body_drop=%.1f | collided=%s | fragile_beer=%s",
        damage,
        old_integrity,
        new_integrity,
        speed_drop,
        body_drop,
        tostring(collided),
        tostring(is_beer)
    ))

    if new_integrity <= 0.0 then
        Hud.clear_timer_hud()
        ctx:fail(T("toast_cargo_ruined_reason"))
        return true
    end

    local pct_display = math.max(1, math.floor(new_integrity + 0.5))
    if new_integrity <= 10.0 and not ctx.data.cargo_warned_10 then
        ctx.data.cargo_warned_10 = true
        ctx.data.cargo_warned_35 = true
        ctx.data.cargo_warned_70 = true
        Hud.show_native_toast(
            T("toast_cargo_title"),
            T(if is_beer then "toast_cargo_critical_beer" else "toast_cargo_critical", pct_display),
            4.5
        )
    elseif new_integrity < 35.0 and not ctx.data.cargo_warned_35 then
        ctx.data.cargo_warned_35 = true
        ctx.data.cargo_warned_70 = true
        Hud.show_native_toast(
            T("toast_cargo_title"),
            T(if is_beer then "toast_cargo_damaged_beer" else "toast_cargo_damaged_heavy", pct_display),
            4.2
        )
    elseif new_integrity <= 70.0 and not ctx.data.cargo_warned_70 then
        ctx.data.cargo_warned_70 = true
        Hud.show_native_toast(
            T("toast_cargo_title"),
            T("toast_cargo_damaged_light", pct_display),
            3.8
        )
    end

    return false
end

-- Posa el paquete físicamente delante del jugador (0.65 m al frente) y libera el agarre a dos manos
function Cargo.drop_package_in_front_of_player(ctx: MissionFlow.FlowContext, ped: string)
    Cargo.release_two_handed_carry(ctx.data.prop, ped)
    if ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) then
        local ok_p, px, py, pz = WorldNav.player_coords()
        local drop_x, drop_y, drop_z = if ok_p then px else 0.0, if ok_p then py else 0.0, if ok_p then pz else 0.0
        local ok_doff, ox, oy, oz = pcall(
            vise.native.call,
            "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
            "h,v3->v3",
            ped,
            0.0,
            0.65,
            0.0
        )
        if ok_doff and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" then
            drop_x, drop_y, drop_z = ox, oy, oz
        end
        pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ctx.data.prop, drop_x, drop_y, drop_z, false, false, false, 0.0)
        pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ctx.data.prop, true, true, false)
        pcall(vise.native.call, "ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY", "h,b->b", ctx.data.prop, false)
    end
end

-- Aplica el cobro, actualiza estadísticas/progresión/racha y muestra el toast de entrega
-- (se ejecuta al cerrar cada pedido en `drop_settle` manteniendo el turno continuo activo).
function Job.finalize_delivered_order(summary: {
    total: number,
    base_pay: number,
    tip: number,
    rank_bonus: number,
    streak_bonus: number,
    xp_gain: number,
    cargo_integrity: number,
    is_vip: boolean,
    paid_ok: boolean,
    bank_paid: number,
    wallet_paid: number,
})
    local total = summary.total
    local base_pay = summary.base_pay
    local tip = summary.tip
    local rank_bonus = summary.rank_bonus
    local streak_bonus = summary.streak_bonus
    local xp_gain = summary.xp_gain
    local is_vip = summary.is_vip
    local paid_ok = summary.paid_ok
    local bank_paid = summary.bank_paid
    local wallet_paid = summary.wallet_paid

    State.shift_deliveries += 1
    State.shift_earnings += total
    Hud.clear_timer_hud()
    Hud.clear_all_prompts()
    Blips.clear_package_blip()
    Blips.clear_delivery_blip()
    local ped = Entity.get_player_ped()
    if ped ~= nil then
        Cargo.set_carrying_ped_restrictions(ped, false)
    end

    if CFG.ENABLE_PROGRESSION then
        local old_rank = Prog.get_current_rank()
        Prog.progression.completedDeliveries += 1
        Prog.progression.streak += 1
        Prog.progression.reputation += xp_gain
        Prog.save_progression()
        local new_rank = Prog.get_current_rank()
        local old_rank_name = L10n.get_rank_name(old_rank)
        local new_rank_name = L10n.get_rank_name(new_rank)

        -- Toast limpio y nativo sin duplicar `+$X` cuando el HUD oficial del juego ya lo muestra
        local body: string
        if is_vip and tip > 0 then
            body = T("toast_delivery_vip_tip_rank_streak", new_rank_name, Prog.progression.streak)
        elseif is_vip then
            body = T("toast_delivery_vip_rank_streak", new_rank_name, Prog.progression.streak)
        elseif tip > 0 then
            body = T("toast_delivery_tip_rank_streak", new_rank_name, Prog.progression.streak)
        else
            body = T("toast_delivery_rank_streak", new_rank_name, Prog.progression.streak)
        end
        if not paid_ok and total > 0 then
            body = T("toast_delivery_fallback_cash", total, body)
        end

        Hud.show_native_toast(T("toast_delivery_done_title"), body, 4.5)

        if new_rank.minDeliveries > old_rank.minDeliveries then
            Hud.show_help_hint(
                T("toast_rank_up_title", new_rank_name),
                L10n.get_rank_unlock_hint(new_rank),
                6.5
            )
            vise.log(string.format(
                "[food_delivery] SUBIDA DE RANGO: %s -> %s (%d entregas, %d XP)",
                old_rank_name,
                new_rank_name,
                Prog.progression.completedDeliveries,
                Prog.progression.reputation
            ))
        end

        vise.log(string.format(
            "[food_delivery] Entrega #%d completada (total=%d): +$%d [base=$%d, propina=$%d, rango=$%d, racha=$%d | integridad=%.0f%% | bank=$%d, wallet=$%d] | +%d XP (rep=%d) | rango=%s | racha=%d (%s)",
            State.shift_deliveries,
            Prog.progression.completedDeliveries,
            total,
            base_pay,
            tip,
            rank_bonus,
            streak_bonus,
            summary.cargo_integrity,
            bank_paid,
            wallet_paid,
            xp_gain,
            Prog.progression.reputation,
            new_rank_name,
            Prog.progression.streak,
            Prog.progression_storage_mode
        ))
    else
        local body = if tip > 0 then T("toast_delivery_simple_tip") else T("toast_delivery_simple_base")
        if not paid_ok and total > 0 then
            body = T("toast_delivery_fallback_cash", total, body)
        end
        Hud.show_native_toast(T("toast_delivery_done_title"), body, 4.5)
        vise.log(string.format("[food_delivery] Entrega #%d completada: +$%d (propina $%d | integridad=%.0f%% | bank=$%d, wallet=$%d)", State.shift_deliveries, total, tip, summary.cargo_integrity, bank_paid, wallet_paid))
    end
end

-- ----------------------------------------------------------------------------
-- Máquina de estados del reparto (MissionFlow — turno continuo)
-- ----------------------------------------------------------------------------
job = MissionFlow.new("food_delivery_job", {
    -- Fin de turno limpio (desde `go_to_next_pickup` manteniendo ○ / B / Backspace): conserva la racha
    on_complete = function(_summary: any)
        Hud.clear_timer_hud()
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_next_pickup_blip()
        Customer.delete_customer_ped_safe(State.active_customer_ped)
        Customer.cast:cleanup("release")
        Uniform.restore_saved_work_uniform(false)
        Blips.show_pickup_blips()
        local ped = Entity.get_player_ped()
        if ped ~= nil then
            Cargo.set_carrying_ped_restrictions(ped, false)
        end

        local body = if CFG.ENABLE_PROGRESSION
            then T("toast_shift_ended_streak", State.shift_deliveries, State.shift_earnings, Prog.progression.streak)
            else T("toast_shift_ended_body", State.shift_deliveries, State.shift_earnings)
        Hud.show_native_toast(T("toast_shift_ended_title"), body, 5.0)
        vise.log(string.format(
            "[food_delivery] Turno finalizado limpiamente: %d entregas | $%d ganados | racha conservada=%d",
            State.shift_deliveries,
            State.shift_earnings,
            Prog.progression.streak
        ))
    end,
    on_fail = function(reason: string)
        local lost_streak = Prog.reset_progression_streak()
        Hud.clear_timer_hud()
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_next_pickup_blip()
        Customer.delete_customer_ped_safe(State.active_customer_ped)
        Customer.cast:cleanup("delete")
        Uniform.restore_saved_work_uniform(false)
        Blips.show_pickup_blips()
        local ped = Entity.get_player_ped()
        if ped ~= nil then
            Cargo.set_carrying_ped_restrictions(ped, false)
        end
        local msg = if CFG.ENABLE_PROGRESSION and lost_streak > 0
            then T("toast_order_expired_streak", reason, lost_streak)
            else reason
        local fail_title = if reason == T("toast_cargo_ruined_reason")
            then T("toast_cargo_ruined_title")
            else T("toast_order_expired_title")
        Hud.show_native_toast(fail_title, msg, 5.5)
        vise.log(string.format("[food_delivery] Fallido/Caducado: %s (racha perdida=%d)", reason, lost_streak))
    end,
    on_abort = function(reason: string)
        local lost_streak = Prog.reset_progression_streak()
        Hud.clear_timer_hud()
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_next_pickup_blip()
        Customer.delete_customer_ped_safe(State.active_customer_ped)
        Customer.cast:cleanup("delete")
        Uniform.restore_saved_work_uniform(false)
        Blips.show_pickup_blips()
        local ped = Entity.get_player_ped()
        if ped ~= nil then
            Cargo.set_carrying_ped_restrictions(ped, false)
        end
        local msg = if CFG.ENABLE_PROGRESSION and lost_streak > 0
            then T("toast_order_cancelled_streak", State.shift_deliveries, State.shift_earnings)
            else T("toast_order_cancelled_body", State.shift_deliveries, State.shift_earnings)
        Hud.show_native_toast(T("toast_order_cancelled_title"), msg, 4.5)
        vise.log(string.format("[food_delivery] Cancelado: %s (racha perdida=%d)", reason, lost_streak))
    end,
})

-- Estado 1 (PICKUP_PACKAGE): Spawnear el paquete físico dentro de la tienda y recogerlo
job:state("PICKUP_PACKAGE", {
    on_enter = function(ctx)
        State.order_generation += 1
        Blips.hide_pickup_blips()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_next_pickup_blip()
        Hud.clear_all_prompts()
        Hud.clear_timer_hud()
        Cargo.request_box_carriable_config()

        if not ctx.data.cleanup_registered then
            ctx.data.cleanup_registered = true
            ctx:track_cleanup(function()
                State.order_generation += 1
                Hud.clear_timer_hud()
                Hud.clear_all_prompts()
                Blips.clear_package_blip()
                Blips.clear_delivery_blip()
                Blips.clear_next_pickup_blip()
                State.active_dest_ref = nil
                State.active_prop_ref = nil
                State.active_item_ref = nil
                Customer.cleanup_customer_spawn_state(ctx)
                if ctx.data.customerPed ~= nil then
                    Customer.delete_customer_ped_safe(ctx.data.customerPed)
                    ctx.data.customerPed = nil
                end
                Customer.delete_customer_ped_safe(State.active_customer_ped)
                Customer.cast:cleanup("delete")
                local ped = Entity.get_player_ped()
                if ped ~= nil then
                    Cargo.set_carrying_ped_restrictions(ped, false)
                end
                if ctx.data.spawn_task ~= nil then
                    ctx.data.spawn_task:release()
                    ctx.data.spawn_task = nil
                end
                if ctx.data.prop ~= nil then
                    Entity.delete_object_safe(ctx.data.prop)
                    ctx.data.prop = nil
                end
            end)
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            ctx:fail(T("toast_coords_err"))
            return
        end

        local origin = State.pending_pickup_point
        State.pending_pickup_point = nil
        local origin_kind = if origin ~= nil then origin.kind else nil
        local is_restaurant = origin_kind == "burger" or origin_kind == "restaurant"
        local cur_rank = Prog.get_current_rank()

        local item = Prog.pick_random_order(origin_kind, cur_rank)
        local is_vip_order = CFG.ENABLE_PROGRESSION and item.vip_only == true
        local origin_x = if origin ~= nil then origin.x else px
        local origin_y = if origin ~= nil then origin.y else py
        local origin_id = if origin ~= nil then origin.id else nil
        local dest, dest_info = Prog.pick_delivery_destination(origin_x, origin_y, origin_id, cur_rank, is_vip_order)
        local dest_display_name = L10n.get_dropoff_display_name(dest)
        local is_vip = is_vip_order or (CFG.ENABLE_PROGRESSION and dest.vip_only == true)

        local dist_m = WorldNav.dist2d(origin_x, origin_y, dest.x, dest.y)
        local dist_km = dist_m / 1000.0
        local raw_base_pay = CFG.BASE_PAY_MIN + math.floor((dist_m / 100.0) * CFG.PAY_PER_100M)
        local base_pay = if CFG.ENABLE_PROGRESSION
            then math.floor(raw_base_pay * cur_rank.basePayMult + 0.5) + (item.extra_pay or 0)
            else raw_base_pay
        local extra_time_s = if CFG.ENABLE_PROGRESSION
            then cur_rank.extraTimeS + (item.extra_time_s or 0)
            else 0
        local max_limit_s = CFG.DELIVERY_MAX_LIMIT_S + extra_time_s
        local time_limit_s = math.floor(math.max(
            CFG.DELIVERY_MIN_LIMIT_S,
            math.min(max_limit_s, CFG.DELIVERY_BASE_TIME_S + (dist_m / 100.0) * CFG.DELIVERY_SEC_PER_100M + extra_time_s)
        ))

        local pkg_x, pkg_y, pkg_z, pkg_spawn_source = Customer.resolve_package_spawn_coords(origin, ped, px, py, pz)

        ctx.data.origin = origin
        ctx.data.is_restaurant = is_restaurant
        ctx.data.is_vip = is_vip
        ctx.data.order_rank_name = L10n.get_rank_name(cur_rank)
        ctx.data.item = item
        ctx.data.dest = {
            id = dest.id,
            name = dest_display_name,
            name_en = dest.name_en,
            zone = dest.zone,
            x = dest.x,
            y = dest.y,
            z = dest.z,
            vip_only = dest.vip_only,
        }
        ctx.data.dest_ground_snapped = false
        ctx.data.customer_spawn_started = false
        ctx.data.customer_spawn = nil
        ctx.data.customerPed = nil
        ctx.data.customer_speech_played = false
        ctx.data.delivery_tier = "normal"
        ctx.data.base_pay = base_pay
        ctx.data.time_limit_s = time_limit_s
        ctx.data.route_elapsed_s = 0.0
        ctx.data.warned_60s = false
        ctx.data.warned_20s = false
        ctx.data.no_veh_hinted = false
        ctx.data.cargo_integrity = 100.0
        ctx.data.cargo_impact_cooldown = 0.0
        ctx.data.cargo_last_speed = nil
        ctx.data.cargo_last_body_hp = nil
        ctx.data.cargo_warned_70 = false
        ctx.data.cargo_warned_35 = false
        ctx.data.cargo_warned_10 = false
        ctx.data.prop = nil
        ctx.data.vehicle = nil
        ctx.data.pkg_x = pkg_x
        ctx.data.pkg_y = pkg_y
        ctx.data.pkg_z = pkg_z
        ctx.data.pkg_spawn_source = pkg_spawn_source
        State.active_dest_ref = ctx.data.dest
        State.active_item_ref = item
        State.active_prop_ref = nil

        Hud.timer_hud_visible = true
        Hud.timer_hud_total_s = math.max(1, time_limit_s)
        Hud.timer_hud_remaining_s = time_limit_s
        Hud.timer_hud_tip_active = true
        Hud.cargo_hud_visible = CFG.ENABLE_CARGO_DAMAGE
        Hud.cargo_hud_integrity = 100.0

        -- Crear el prop físico sobre el mostrador/punto interior (sin acoplarlo aún al jugador)
        local req_id = ViseHelpers.create_object_tracked(item.model, pkg_x, pkg_y, pkg_z + 0.05, true)
        if req_id > 0 then
            ctx.data.spawn_task = ViseHelpers.new_tracked_spawn(req_id, 6.0)
        else
            vise.log("[food_delivery] Aviso: no se pudo encolar prop '" .. item.model .. "', continuando en modo lógico")
            ctx.data.spawn_task = nil
        end

        Blips.set_package_blip(pkg_x, pkg_y, pkg_z, is_restaurant)
        ctx:guard_player_death(true, T("toast_incapacitated"), 1500)

        local store_title = if origin ~= nil then origin.name else "la tienda"
        local cfg_used = Cargo.resolve_carriable_task_params(item)
        vise.log(string.format(
            "[food_delivery] DESTINO EDIFICIO | rango=%s | rango_dist=[%.0f m, %.0f m] (%.1f-%.1f km) | dist_real=%.0f m (%.2f km) | candidatos=%d | origen=%s | id=%s | zona=%s | coords=(%.2f, %.2f, %.2f) | '%s'",
            dest_info.rank_name,
            dest_info.min_dist,
            dest_info.max_dist,
            dest_info.min_dist / 1000.0,
            dest_info.max_dist / 1000.0,
            dest_info.real_dist,
            dest_info.real_dist / 1000.0,
            dest_info.candidates,
            dest_info.source,
            dest_info.id,
            dest_info.zone,
            dest_info.x,
            dest_info.y,
            dest_info.z,
            dest_display_name
        ))
        vise.log(string.format(
            "[food_delivery] PICKUP_PACKAGE en %s | rango=%s | vip=%s | carryStyle=%s | prop=%s | carriable_cfg=%d | coords=(%.2f, %.2f, %.2f) | origen_paquete=%s",
            store_title,
            L10n.get_rank_name(cur_rank),
            tostring(is_vip),
            item.carryStyle,
            item.model,
            cfg_used,
            pkg_x,
            pkg_y,
            pkg_z,
            pkg_spawn_source
        ))

        Hud.show_native_toast(
            if is_vip then T("toast_new_order_vip") else T("toast_new_order"),
            T("toast_new_order_body", dist_km, Hud.format_mmss(time_limit_s), L10n.get_order_label(item), dest_display_name),
            5.5
        )
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local expired = Job.tick_delivery_timer(ctx, dt_s)
        if expired then
            return
        end

        -- Completar spawn asíncrono del prop en el mostrador/suelo interior
        local task = ctx.data.spawn_task
        if task ~= nil then
            local status, ent = task:poll(dt_s)
            if status == "pending" then
                return
            end
            ctx.data.spawn_task = nil
            if status == "ready" and ent ~= nil and Entity.is_entity_valid(ent) then
                ctx.data.prop = ent
                State.active_prop_ref = ent
                pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ent, true, true, false)
                pcall(
                    vise.native.call,
                    "ENTITY::SET_ENTITY_COORDS_NO_OFFSET",
                    "h,v3,b,b,b,f32->",
                    ent,
                    ctx.data.pkg_x,
                    ctx.data.pkg_y,
                    ctx.data.pkg_z + 0.05,
                    false,
                    false,
                    false,
                    0.0
                )
                pcall(vise.native.call, "ENTITY::PLACE_ENTITY_ON_GROUND_PROPERLY", "h,b->b", ent, false)
                pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, true)

                local ok_c, rx, ry, rz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ent, false)
                if ok_c and type(rx) == "number" and type(ry) == "number" and type(rz) == "number" then
                    ctx.data.pkg_x = rx
                    ctx.data.pkg_y = ry
                    ctx.data.pkg_z = rz
                    Blips.set_package_blip(rx, ry, rz, ctx.data.is_restaurant == true)
                end
            else
                vise.log("[food_delivery] Prop en mostrador terminó con estado: " .. tostring(status))
            end
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, _pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            Hud.hide_context_prompt()
            return
        end

        -- Leer posición real del paquete (por si el prop se movió) y comprobar proximidad 2D (2.8 m)
        local pkg_x: number = ctx.data.pkg_x
        local pkg_y: number = ctx.data.pkg_y
        local pkg_z: number = ctx.data.pkg_z
        if ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) then
            local ok_e, ex, ey, ez = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ctx.data.prop, false)
            if ok_e and type(ex) == "number" and type(ey) == "number" and type(ez) == "number" then
                pkg_x, pkg_y, pkg_z = ex, ey, ez
                ctx.data.pkg_x, ctx.data.pkg_y, ctx.data.pkg_z = ex, ey, ez
            end
        end

        local dist2d = WorldNav.dist2d(px, py, pkg_x, pkg_y)
        if dist2d <= CFG.PACKAGE_PICKUP_RADIUS_M and not Entity.is_player_in_any_vehicle(ped) then
            if Hud.update_context_prompt(T("prompt_pickup"), pkg_x, pkg_y, pkg_z + 0.55) then
                Blips.clear_package_blip()
                if ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) then
                    Cargo.start_two_handed_carry(ctx.data.prop, ped, ctx.data.item)
                end
                ctx:transition("load_trunk")
            end
        else
            Hud.hide_context_prompt()
        end
    end,
    on_exit = function(_ctx)
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
    end,
})

-- Estado 2: Acercarse al maletero del vehículo cargando a dos manos y guardar el paquete
job:state("load_trunk", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        ctx.data.carry_verify_timer = 0.0
        ctx.data.carry_fallback_done = false
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local expired = Job.tick_delivery_timer(ctx, dt_s)
        if expired then
            return
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            Hud.hide_context_prompt()
            return
        end

        -- Restringir armas y sprint mientras lleva el paquete a dos manos
        if not Entity.is_player_in_any_vehicle(ped) then
            Cargo.enforce_carrying_controls_this_tick()
        end

        -- Verificar que TASK_CARRIABLE enganchó la caja; si el prop no lo soporta, usar fallback centrado al torso
        if ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) and not ctx.data.carry_fallback_done then
            if Cargo.is_player_carrying_prop(ctx.data.prop, ped) then
                ctx.data.carry_fallback_done = true
            else
                ctx.data.carry_verify_timer = (ctx.data.carry_verify_timer or 0.0) + dt_s
                if ctx.data.carry_verify_timer >= CFG.CARRIABLE_FALLBACK_TIMEOUT_S then
                    ctx.data.carry_fallback_done = true
                    Cargo.attach_prop_to_chest_fallback(ctx.data.prop, ped, ctx.data.item)
                end
            end
        end

        -- Si el prop se guardó de forma nativa en un vehículo (sistema carriable)
        if ctx.data.prop ~= nil and Cargo.is_prop_stowed_in_vehicle(ctx.data.prop) then
            Hud.hide_context_prompt()
            Cargo.set_carrying_ped_restrictions(ped, false)
            local ok_att, attached_veh = pcall(vise.native.call, "ENTITY::GET_ENTITY_ATTACHED_TO", "h->h", ctx.data.prop)
            if ok_att and Entity.is_entity_valid(attached_veh) then
                ctx.data.vehicle = attached_veh
            end
            ctx:transition("drive_to_drop")
            return
        end

        local veh = Cargo.find_delivery_vehicle(ped, px, py, pz)
        if veh == nil then
            Hud.hide_context_prompt()
            if not ctx.data.no_veh_hinted then
                ctx.data.no_veh_hinted = true
                Hud.show_help_hint(T("toast_veh_required_title"), T("toast_veh_required_body"), 5.0)
            end
            return
        end

        ctx.data.vehicle = veh
        local ok_t, tx, ty, tz = Cargo.get_trunk_world_pos(veh)
        if not ok_t then
            Hud.hide_context_prompt()
            return
        end

        local dist_trunk = WorldNav.dist3d(px, py, pz, tx, ty, tz)
        if dist_trunk <= CFG.TRUNK_INTERACT_RADIUS_M and not Entity.is_player_in_any_vehicle(ped) then
            local compact = Cargo.is_compact_open_vehicle(veh)
            local prompt_label: string
            if compact then
                prompt_label = T("prompt_bike_stow")
            elseif Cargo.is_trunk_open(veh) then
                prompt_label = T("prompt_trunk_stow")
            else
                prompt_label = T("prompt_trunk_open_stow")
            end

            if Hud.update_context_prompt(prompt_label, tx, ty, tz + 0.55) then
                Cargo.open_vehicle_trunk(veh)
                if ctx.data.prop ~= nil then
                    Cargo.stow_prop_in_trunk(ctx.data.prop, veh, ctx.data.item, ped)
                else
                    Cargo.set_carrying_ped_restrictions(ped, false)
                end
                if not compact then
                    Cargo.schedule_trunk_close(veh)
                    Hud.show_native_toast(T("toast_trunk_loaded_title"), T("toast_trunk_loaded_body"), 4.5)
                else
                    Hud.show_native_toast(T("toast_bike_loaded_title"), T("toast_bike_loaded_body"), 4.5)
                end
                ctx:transition("drive_to_drop")
            end
        else
            Hud.hide_context_prompt()
        end
    end,
    on_exit = function(_ctx)
        Hud.clear_all_prompts()
    end,
})

-- Estado 3: Conducir hasta la vivienda marcada con blip amarillo + ruta GPS
job:state("drive_to_drop", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        ctx.data.cargo_last_speed = nil
        ctx.data.cargo_last_body_hp = nil
        ctx.data.cargo_impact_cooldown = 0.0
        local dest: MapPoint = ctx.data.dest
        Blips.set_delivery_blip(dest)

        -- Detección 2D pura (sin restricción de altura Z) para llegar a la vivienda
        ctx.data.drop_zone = WorldNav.ZoneWatch.new(dest.x, dest.y, dest.z, CFG.DROP_ARRIVE_RADIUS_M, CFG.DROP_ARRIVE_RADIUS_M + 8.0, {
            use_2d = true,
        })
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local expired = Job.tick_delivery_timer(ctx, dt_s)
        if expired then
            return
        end

        -- Detección de golpes fuertes del vehículo mientras el pedido va en el maletero/moto
        if Cargo.tick_cargo_damage(ctx, dt_s) then
            return
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            return
        end

        local dest: MapPoint = ctx.data.dest
        local d2 = Entity.dist_2d_xy(px, py, dest.x, dest.y)
        -- Al acercarse (<90 m) con la calle ya cargada, ajustar Z del destino al suelo real y actualizar el blip
        if not ctx.data.dest_ground_snapped and d2 <= CFG.DEST_GROUND_SNAP_RADIUS_M then
            ctx.data.dest_ground_snapped = true
            Customer.snap_destination_ground_z(dest, pz)
            Blips.set_delivery_blip(dest)
            vise.log(string.format("[food_delivery] Altura Z de '%s' nivelada al suelo real: z=%.2f", dest.name, dest.z))
        end

        -- Spawnear NPC cliente pacífico esperando en el destino al entrar en <= 60.0 m (2D)
        Customer.maybe_spawn_customer_npc(ctx, px, py, pz, dt_s)
        Customer.keep_customer_facing_player(ctx, px, py, pz, dt_s)

        Customer.log_dest_proximity_debug("drive_to_drop", ped, px, py, pz, dest, ctx.data.prop, dt_s)

        local zone: WorldNav.ZoneWatchObject = ctx.data.drop_zone
        local zstate = zone:update(px, py, pz)
        if (zstate == "entered" or zstate == "inside") and not Entity.is_player_in_any_vehicle(ped) then
            ctx:transition("unload_trunk")
        end
    end,
})

-- Estado 4: Abrir maletero y sacar el pedido al llegar al domicilio
job:state("unload_trunk", {
    on_enter = function(_ctx)
        Hud.clear_all_prompts()
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local expired = Job.tick_delivery_timer(ctx, dt_s)
        if expired then
            return
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            Hud.hide_context_prompt()
            return
        end

        local dest: MapPoint = ctx.data.dest
        Customer.maybe_spawn_customer_npc(ctx, px, py, pz, dt_s)
        Customer.keep_customer_facing_player(ctx, px, py, pz, dt_s)
        Customer.log_dest_proximity_debug("unload_trunk", ped, px, py, pz, dest, ctx.data.prop, dt_s)

        if ctx.data.prop ~= nil and Cargo.is_player_carrying_prop(ctx.data.prop, ped) then
            Hud.hide_context_prompt()
            ctx:transition("deliver_door")
            return
        end

        local veh = ctx.data.vehicle
        if not Entity.is_entity_valid(veh) then
            veh = Cargo.find_delivery_vehicle(ped, px, py, pz)
            ctx.data.vehicle = veh
        end
        if veh == nil then
            Hud.hide_context_prompt()
            ctx:transition("deliver_door")
            return
        end

        local ok_t, tx, ty, tz = Cargo.get_trunk_world_pos(veh)
        if not ok_t then
            Hud.hide_context_prompt()
            return
        end

        local dist_trunk = WorldNav.dist3d(px, py, pz, tx, ty, tz)
        if dist_trunk <= CFG.TRUNK_INTERACT_RADIUS_M and not Entity.is_player_in_any_vehicle(ped) then
            local compact = Cargo.is_compact_open_vehicle(veh)
            local prompt_label: string
            if compact then
                prompt_label = T("prompt_bike_unload")
            elseif Cargo.is_trunk_open(veh) then
                prompt_label = T("prompt_trunk_unload")
            else
                prompt_label = T("prompt_trunk_open_unload")
            end

            if Hud.update_context_prompt(prompt_label, tx, ty, tz + 0.55) then
                Cargo.open_vehicle_trunk(veh)
                if ctx.data.prop ~= nil then
                    ctx.data.carry_verify_timer = 0.0
                    ctx.data.carry_fallback_done = false
                    Cargo.start_two_handed_carry(ctx.data.prop, ped, ctx.data.item)
                end
                if not compact then
                    Cargo.schedule_trunk_close(veh)
                end
                ctx:transition("deliver_door")
            end
        else
            Hud.hide_context_prompt()
        end
    end,
    on_exit = function(_ctx)
        Hud.clear_all_prompts()
    end,
})

-- Estado 5: Acercarse a la puerta (distancia 2D X/Y) con el paquete y dejarlo con aviso nativo
job:state("deliver_door", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        ctx.data.carry_verify_timer = 0.0
        ctx.data.carry_fallback_done = false
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local expired = Job.tick_delivery_timer(ctx, dt_s)
        if expired then
            return
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            Hud.hide_hold_prompt()
            return
        end

        -- Restringir armas y sprint mientras lleva el paquete hacia la puerta
        if not Entity.is_player_in_any_vehicle(ped) then
            Cargo.enforce_carrying_controls_this_tick()
        end

        -- Verificar enganche nativo TASK_CARRIABLE o aplicar acoplamiento centrado al pecho/abdomen
        if ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) and not ctx.data.carry_fallback_done then
            if Cargo.is_player_carrying_prop(ctx.data.prop, ped) then
                ctx.data.carry_fallback_done = true
            else
                ctx.data.carry_verify_timer = (ctx.data.carry_verify_timer or 0.0) + dt_s
                if ctx.data.carry_verify_timer >= CFG.CARRIABLE_FALLBACK_TIMEOUT_S then
                    ctx.data.carry_fallback_done = true
                    Cargo.attach_prop_to_chest_fallback(ctx.data.prop, ped, ctx.data.item)
                end
            end
        end

        local dest: MapPoint = ctx.data.dest
        Customer.maybe_spawn_customer_npc(ctx, px, py, pz, dt_s)
        Customer.keep_customer_facing_player(ctx, px, py, pz, dt_s)
        Customer.log_dest_proximity_debug("deliver_door", ped, px, py, pz, dest, ctx.data.prop, dt_s)

        -- Distancia horizontal 2D pura al punto de destino O al NPC cliente (ignora Z por completo)
        local dist_dest = Entity.dist_2d_xy(px, py, dest.x, dest.y)
        local dist_npc = math.huge
        if Entity.is_entity_valid(ctx.data.customerPed) then
            local ok_c, cx, cy = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ctx.data.customerPed :: string, false)
            if ok_c and type(cx) == "number" and type(cy) == "number" then
                dist_npc = Entity.dist_2d_xy(px, py, cx, cy)
            end
        end
        local dist2d = math.min(dist_dest, dist_npc)

        if dist2d <= CFG.DOOR_HANDOFF_RADIUS_M and not Entity.is_player_in_any_vehicle(ped) then
            -- Aviso nativo + barra de progreso garantizados en teclado y mando PS5/Xbox
            if Hud.update_hold_drop_prompt(dt_s, px, py, pz + 0.85, dest.name) then
                local raw_base_pay: number = ctx.data.base_pay
                local limit_s: number = ctx.data.time_limit_s or CFG.DELIVERY_MIN_LIMIT_S
                local remaining_s = math.max(0, math.ceil(limit_s - ctx.data.route_elapsed_s))
                local tip_cutoff = limit_s * CFG.TIP_TIME_RATIO
                local raw_tip = 0
                if ctx.data.route_elapsed_s <= tip_cutoff then
                    local speed_ratio = math.max(0.0, math.min(1.0, (tip_cutoff - ctx.data.route_elapsed_s) / math.max(1.0, tip_cutoff)))
                    raw_tip = math.floor(25 + speed_ratio * (CFG.MAX_SPEED_TIP - 25))
                end

                -- Escala de pago y propina según la integridad de la carga (0-100%)
                local integrity: number = if CFG.ENABLE_CARGO_DAMAGE
                    then math.clamp(ctx.data.cargo_integrity or 100.0, 0.0, 100.0)
                    else 100.0
                local base_pay = raw_base_pay
                local tip = raw_tip
                if CFG.ENABLE_CARGO_DAMAGE then
                    if integrity < 50.0 then
                        tip = 0
                        local base_scale = 0.70 + 0.30 * (integrity / 50.0)
                        base_pay = math.max(1, math.floor(raw_base_pay * base_scale + 0.5))
                    elseif integrity < 85.0 then
                        local tip_scale = math.clamp((integrity - 40.0) / 45.0, 0.22, 1.0)
                        tip = math.floor(raw_tip * tip_scale + 0.5)
                    end
                end

                local rank_bonus = 0
                local streak_bonus = 0
                local xp_gain = 0
                if CFG.ENABLE_PROGRESSION then
                    local cur_rank = Prog.get_current_rank()
                    local tip_ref = if tip > 0 then tip else CFG.PROGRESSION_BASE_TIP_REF
                    local next_streak = Prog.progression.streak + 1
                    local streak_pct = Prog.get_streak_bonus_pct(next_streak)
                    rank_bonus = math.floor(tip_ref * cur_rank.tipBonusPct + 0.5)
                    streak_bonus = math.floor(tip_ref * streak_pct + 0.5)
                    xp_gain = CFG.XP_BASE_PER_DELIVERY
                        + (if tip > 0 then CFG.XP_FAST_BONUS else 0)
                        + (if ctx.data.is_vip then CFG.XP_VIP_BONUS else 0)
                end

                local delivery_tier = "normal"
                if remaining_s < 30 then
                    delivery_tier = "barely"
                elseif tip >= 50 or (ctx.data.route_elapsed_s <= (limit_s * 0.45) and integrity >= 70.0) then
                    delivery_tier = "fast"
                end

                ctx.data.final_base_pay = base_pay
                ctx.data.final_tip = tip
                ctx.data.final_rank_bonus = rank_bonus
                ctx.data.final_streak_bonus = streak_bonus
                ctx.data.final_xp = xp_gain
                ctx.data.final_cargo_integrity = integrity
                ctx.data.final_total = base_pay + tip + rank_bonus + streak_bonus
                ctx.data.delivery_tier = delivery_tier

                if CFG.ENABLE_DOOR_KNOCK_ANIM then
                    ctx:transition("knock_door")
                else
                    Cargo.drop_package_in_front_of_player(ctx, ped)
                    ctx:transition("drop_settle")
                end
            end
        else
            Hud.hide_hold_prompt()
        end
    end,
    on_exit = function(_ctx)
        Hud.clear_all_prompts()
    end,
})

-- Estado 5b: Llamar a la puerta / tocar el timbre antes de posar el pedido y avisar al cliente
job:state("knock_door", {
    on_enter = function(ctx)
        Hud.clear_timer_hud()
        Hud.clear_all_prompts()
        ctx.data.knock_load_elapsed = 0.0
        ctx.data.knock_play_elapsed = 0.0
        ctx.data.knock_anim_started = false
        ctx.data.knock_sound_played = false
        ctx.data.knock_dropped = false

        local ped = Entity.get_player_ped()
        if ped == nil then
            ctx:transition("drop_settle")
            return
        end

        -- Girar al jugador hacia el NPC cliente o hacia la fachada del edificio
        local dest: MapPoint = ctx.data.dest
        local face_x, face_y, face_z = dest.x, dest.y, dest.z
        if CFG.ENABLE_CUSTOMER_NPC and Entity.is_entity_valid(ctx.data.customerPed) then
            local ok_c, cx, cy, cz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ctx.data.customerPed :: string, false)
            if ok_c and type(cx) == "number" and type(cy) == "number" and type(cz) == "number" then
                face_x, face_y, face_z = cx, cy, cz
            end
        end
        pcall(vise.native.call, "TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", ped, face_x, face_y, face_z, 1200)

        -- Solicitar diccionario real de llamada a puerta en GTA VI 1.0.2.1 (JOAAT32)
        local dict_hash = vise.joaat(CFG.DOOR_KNOCK_ANIM_DICT)
        ctx.data.knock_dict_hash = dict_hash
        if vise.native.available() and vise.native.resolve("STREAMING::REQUEST_ANIM_DICT") ~= nil then
            pcall(vise.native.call, "STREAMING::REQUEST_ANIM_DICT", "u32->", dict_hash)
        end
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local ped = Entity.get_player_ped()
        if ped == nil then
            ctx:transition("drop_settle")
            return
        end

        local anim_api: any = if type(vise) == "table" then (vise :: any).anim else nil
        if type(anim_api) ~= "table" or type(anim_api.play) ~= "function" then
            if not ctx.data.knock_dropped then
                ctx.data.knock_dropped = true
                Cargo.drop_package_in_front_of_player(ctx, ped)
            end
            ctx:transition("drop_settle")
            return
        end

        if not ctx.data.knock_anim_started then
            ctx.data.knock_load_elapsed = (ctx.data.knock_load_elapsed or 0.0) + dt_s
            local loaded = false
            if vise.native.available() and vise.native.resolve("STREAMING::HAS_ANIM_DICT_LOADED") ~= nil then
                local ok_l, res = pcall(vise.native.call, "STREAMING::HAS_ANIM_DICT_LOADED", "u32->b", ctx.data.knock_dict_hash)
                loaded = ok_l and res == true
            end

            if loaded then
                local ok_play, play_res = pcall(anim_api.play, ped, CFG.DOOR_KNOCK_ANIM_DICT, CFG.DOOR_KNOCK_ANIM_CLIP, {
                    loop = false,
                    rate = 1.0,
                    blend_in = 0.20,
                    blend_out = 0.25,
                    upper_body = true,
                    secondary = true,
                    timeout = 1.0,
                })
                local status = if type(play_res) == "table" then (play_res :: any).status else nil
                if ok_play and status ~= "unavailable" then
                    ctx.data.knock_anim_started = true
                    ctx.data.knock_play_elapsed = 0.0
                    vise.log(string.format(
                        "[food_delivery] knock_door anim iniciada: %s / %s (status=%s)",
                        CFG.DOOR_KNOCK_ANIM_DICT,
                        CFG.DOOR_KNOCK_ANIM_CLIP,
                        tostring(status)
                    ))
                    return
                else
                    -- Fallback limpio sin bloquear el juego si el clip no está disponible
                    vise.log(string.format(
                        "[food_delivery] knock_door anim no disponible (ok=%s, status=%s), pasando a drop_settle",
                        tostring(ok_play),
                        tostring(status)
                    ))
                    ctx.data.knock_dropped = true
                    Cargo.drop_package_in_front_of_player(ctx, ped)
                    ctx:transition("drop_settle")
                    return
                end
            elseif ctx.data.knock_load_elapsed >= CFG.DOOR_KNOCK_LOAD_TIMEOUT_S then
                vise.log(string.format(
                    "[food_delivery] knock_door timeout cargando dict '%s' (%.2fs), pasando a drop_settle",
                    CFG.DOOR_KNOCK_ANIM_DICT,
                    ctx.data.knock_load_elapsed
                ))
                ctx.data.knock_dropped = true
                Cargo.drop_package_in_front_of_player(ctx, ped)
                ctx:transition("drop_settle")
                return
            end
            return
        end

        ctx.data.knock_play_elapsed = (ctx.data.knock_play_elapsed or 0.0) + dt_s

        -- Sonido sutil de timbre/aviso verificado en GTA VI 1.0.2.1
        if not ctx.data.knock_sound_played and ctx.data.knock_play_elapsed >= CFG.DOOR_KNOCK_SOUND_DELAY_S then
            ctx.data.knock_sound_played = true
            if vise.native.available() and vise.native.resolve("VISE::_PHONE_PLAY_SOUND") ~= nil then
                pcall(vise.native.call, "VISE::_PHONE_PLAY_SOUND", "u32->b", CFG.DOOR_KNOCK_SOUND_CUE)
            end
        end

        if ctx.data.knock_play_elapsed >= CFG.DOOR_KNOCK_DURATION_S then
            if type(anim_api.stop) == "function" then
                pcall(anim_api.stop, ped, CFG.DOOR_KNOCK_ANIM_DICT, CFG.DOOR_KNOCK_ANIM_CLIP, 4.0)
            end
            ctx.data.knock_dropped = true
            Cargo.drop_package_in_front_of_player(ctx, ped)
            ctx:transition("drop_settle")
        end
    end,
    on_exit = function(ctx)
        if ctx.data.knock_anim_started then
            local ped = Entity.get_player_ped()
            local anim_api: any = if type(vise) == "table" then (vise :: any).anim else nil
            if ped ~= nil and type(anim_api) == "table" and type(anim_api.stop) == "function" then
                pcall(anim_api.stop, ped, CFG.DOOR_KNOCK_ANIM_DICT, CFG.DOOR_KNOCK_ANIM_CLIP, 4.0)
            end
        end
    end,
})

-- Estado 6: Reacción y voz ambiental nativa del NPC cliente al recibir el pedido, despedida y cobro
job:state("drop_settle", {
    on_enter = function(ctx)
        Hud.clear_timer_hud()
        Hud.clear_all_prompts()
        ctx.data.settle_elapsed = 0.0
        ctx.data.customer_gesture_done = false

        local has_customer = CFG.ENABLE_CUSTOMER_NPC and Entity.is_entity_valid(ctx.data.customerPed)
        local ok_p, px, py, pz = WorldNav.player_coords()
        local dist_to_drop = math.huge
        if has_customer then
            local cped = ctx.data.customerPed :: string
            local ok_c, cx, cy = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", cped, false)
            if ok_p and ok_c and type(cx) == "number" and type(cy) == "number" then
                dist_to_drop = Entity.dist_2d_xy(cx, cy, px, py)
            else
                dist_to_drop = 0.0
            end
        end
        local delivered_near_customer = has_customer and dist_to_drop <= 8.0
        ctx.data.settle_duration = if delivered_near_customer then CFG.CUSTOMER_REACT_DURATION_S else CFG.DROP_SETTLE_DURATION_S

        -- Diálogo ambiental nativo (voz real del modelo del NPC + subtítulos gestionados por GTA VI)
        if delivered_near_customer and not ctx.data.customer_speech_played then
            ctx.data.customer_speech_played = true
            local tier: string = ctx.data.delivery_tier or "normal"
            local attempted, chosen_ctx, pcall_ok, played, voice_hash, ped_match =
                Customer.play_customer_ambient_speech(ctx.data.customerPed, tier)
            vise.log(string.format(
                "[food_delivery] drop_settle speech: attempted=%s | tier=%s | context=%s | pcall_ok=%s | played=%s | ped_match=%s | voice=0x%08X | dist=%.2fm",
                tostring(attempted),
                tier,
                chosen_ctx,
                tostring(pcall_ok),
                tostring(played),
                tostring(ped_match),
                voice_hash,
                dist_to_drop
            ))
        else
            vise.log(string.format(
                "[food_delivery] drop_settle speech: attempted=false | has_customer=%s | already_played=%s | dist=%.2fm",
                tostring(has_customer),
                tostring(ctx.data.customer_speech_played == true),
                if dist_to_drop < 9999 then dist_to_drop else -1.0
            ))
        end

        if has_customer then
            local cped = ctx.data.customerPed :: string
            NpcDirector.clear_tasks(cped, false)

            -- Si está a más de 1.6 m de la caja, camina un par de pasos hacia ella; si ya está al lado, saluda directo
            if dist_to_drop > 1.6 and ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) then
                pcall(vise.native.call, "TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", cped, ctx.data.prop, 2500, 1.0, 1.0)
            else
                if ok_p then
                    pcall(vise.native.call, "TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", cped, px, py, pz, 1800)
                end
                NpcDirector.set_scenario(cped, CFG.CUSTOMER_SCENARIO_THANKS, {
                    duration_ms = 2500,
                    play_enter_anim = true,
                    keep_blocking = true,
                })
                ctx.data.customer_gesture_done = true
            end
        end
    end,
    on_tick = function(ctx, dt_ms)
        ctx.data.settle_elapsed += dt_ms / 1000.0

        -- Tras acercarse 1.3 s a la caja, girarse hacia el jugador y hacer el gesto de agradecimiento
        if not ctx.data.customer_gesture_done and ctx.data.settle_elapsed >= 1.3 then
            ctx.data.customer_gesture_done = true
            if CFG.ENABLE_CUSTOMER_NPC and Entity.is_entity_valid(ctx.data.customerPed) then
                local cped = ctx.data.customerPed :: string
                local ok_p, px, py, pz = WorldNav.player_coords()
                if ok_p then
                    pcall(vise.native.call, "TASK::TASK_TURN_PED_TO_FACE_COORD", "h,v3,i32->", cped, px, py, pz, 1800)
                end
                NpcDirector.set_scenario(cped, CFG.CUSTOMER_SCENARIO_THANKS, {
                    duration_ms = 2200,
                    play_enter_anim = true,
                    keep_blocking = true,
                })
            end
        end

        local target_dur: number = ctx.data.settle_duration or CFG.DROP_SETTLE_DURATION_S
        if ctx.data.settle_elapsed >= target_dur then
            -- Hacer que el cliente se aleje caminando de forma natural y limpiar el prop del suelo
            if ctx.data.customerPed ~= nil then
                local cped = ctx.data.customerPed
                ctx.data.customerPed = nil
                Customer.release_customer_walk_away(cped)
            end
            if ctx.data.prop ~= nil then
                Entity.delete_object_safe(ctx.data.prop)
                ctx.data.prop = nil
                State.active_prop_ref = nil
            end

            local total: number = ctx.data.final_total or 0
            local base_pay: number = ctx.data.final_base_pay or total
            local tip: number = ctx.data.final_tip or 0
            local rank_bonus: number = ctx.data.final_rank_bonus or 0
            local streak_bonus: number = ctx.data.final_streak_bonus or 0
            local xp_gain: number = ctx.data.final_xp or 0
            local paid_ok, bank_paid, wallet_paid = Entity.award_cash(total)

            -- Cobro + progresión + toast de entrega sin terminar el turno
            Job.finalize_delivered_order({
                total = total,
                base_pay = base_pay,
                tip = tip,
                rank_bonus = rank_bonus,
                streak_bonus = streak_bonus,
                xp_gain = xp_gain,
                cargo_integrity = ctx.data.final_cargo_integrity or 100.0,
                is_vip = ctx.data.is_vip == true,
                paid_ok = paid_ok,
                bank_paid = bank_paid,
                wallet_paid = wallet_paid,
            })

            -- Encadenar automáticamente el siguiente local de recogida (evitando repetir el último)
            local last_origin: PickupPoint? = ctx.data.origin
            local last_store_id: string? = if last_origin ~= nil then last_origin.id else nil
            local ok_p, ref_x, ref_y = WorldNav.player_coords()
            if not ok_p then
                local d: MapPoint? = ctx.data.dest
                ref_x = if d ~= nil then d.x else 0.0
                ref_y = if d ~= nil then d.y else 0.0
            end
            State.active_dest_ref = nil
            State.active_item_ref = nil
            Customer.cleanup_customer_spawn_state(ctx)
            if ctx.data.spawn_task ~= nil then
                ctx.data.spawn_task:release()
                ctx.data.spawn_task = nil
            end

            local next_pt = Prog.pick_next_pickup_store(last_store_id, ref_x, ref_y)
            if next_pt ~= nil then
                ctx.data.next_pickup_point = next_pt
                ctx:transition("go_to_next_pickup")
            else
                ctx:complete({ ended_cleanly = true })
            end
        end
    end,
})

-- Estado 7 (go_to_next_pickup): Tránsito libre entre pedidos en turno continuo (sin temporizador)
job:state("go_to_next_pickup", {
    on_enter = function(ctx)
        Hud.clear_timer_hud()
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.hide_pickup_blips()
        local ped = Entity.get_player_ped()
        if ped ~= nil then
            Cargo.set_carrying_ped_restrictions(ped, false)
        end

        local next_pt: PickupPoint? = ctx.data.next_pickup_point
        if next_pt == nil then
            ctx:complete({ ended_cleanly = true })
            return
        end

        ctx.data.next_pickup_elapsed = 0.0
        ctx.data.next_pickup_toast_shown = false
        Blips.set_next_pickup_blip(next_pt)

        local ok_p, px, py = WorldNav.player_coords()
        local dist_km = if ok_p then (Entity.dist_2d_xy(px, py, next_pt.x, next_pt.y) / 1000.0) else 0.0
        vise.log(string.format(
            "[food_delivery] Turno continuo -> go_to_next_pickup: '%s' (%s, id=%s) a %.2f km (%.2f, %.2f, %.2f)",
            next_pt.name,
            next_pt.kind,
            next_pt.id,
            dist_km,
            next_pt.x,
            next_pt.y,
            next_pt.z
        ))
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        ctx.data.next_pickup_elapsed = (ctx.data.next_pickup_elapsed or 0.0) + dt_s

        local next_pt: PickupPoint? = ctx.data.next_pickup_point
        if next_pt == nil then
            ctx:complete({ ended_cleanly = true })
            return
        end

        local ped = Entity.get_player_ped()
        local ok_p, px, py = WorldNav.player_coords()
        if not ok_p then
            return
        end

        local dist_store = Entity.dist_2d_xy(px, py, next_pt.x, next_pt.y)
        if not ctx.data.next_pickup_toast_shown and ctx.data.next_pickup_elapsed >= CFG.NEXT_PICKUP_TOAST_DELAY_S then
            ctx.data.next_pickup_toast_shown = true
            Hud.show_native_toast(
                T("toast_next_pickup_title"),
                T("toast_next_pickup_body", next_pt.name, dist_store / 1000.0),
                5.5
            )
        end

        -- Al llegar a pie al radio del local asignado, iniciar directamente PICKUP_PACKAGE sin mantener X
        if ped ~= nil and not Entity.is_player_in_any_vehicle(ped) then
            local effective_d = dist_store
            local counter = next_pt.pickupCoords or Data.CUSTOM_PICKUP_COORDS[next_pt.id]
            if type(counter) == "table" and type(counter[1]) == "number" and type(counter[2]) == "number" then
                local counter_d = Entity.dist_2d_xy(px, py, counter[1], counter[2])
                if counter_d < effective_d then
                    effective_d = counter_d
                end
            end

            if effective_d <= CFG.PICKUP_RADIUS_M then
                Blips.clear_next_pickup_blip()
                State.pending_pickup_point = next_pt
                ctx.data.next_pickup_point = nil
                ctx:transition("PICKUP_PACKAGE")
            end
        end
    end,
    on_exit = function(_ctx)
        Blips.clear_next_pickup_blip()
    end,
})

-- ----------------------------------------------------------------------------
-- Bucle principal (vise.on_tick) y limpieza al descargar script
-- ----------------------------------------------------------------------------
vise.on_unload(function(_reason: string)
    State.order_generation += 1
    Hud.clear_timer_hud()
    Hud.clear_all_prompts()
    Blips.hide_pickup_blips()
    Blips.clear_package_blip()
    Blips.clear_delivery_blip()
    Blips.clear_next_pickup_blip()
    Customer.delete_customer_ped_safe(State.active_customer_ped)
    Customer.cast:cleanup("delete")
    Uniform.restore_saved_work_uniform(true)
    local ped = Entity.get_player_ped()
    if ped ~= nil then
        Cargo.set_carrying_ped_restrictions(ped, false)
    end
    GameUI.close_all()
end)

-- Volcado completo de depuración al pulsar [Home]
function Job.dump_debug_diagnostics()
    local synced = Blips.scan_dynamic_map_blips()
    local st_name = if job:is_running() then tostring(job:current_state() or "running") else "IDLE"
    local m_cnt, r_cnt = Data.count_pickup_categories()
    local cur_rank = Prog.get_current_rank()
    local streak_pct = math.floor(Prog.get_streak_bonus_pct(Prog.progression.streak) * 100.0 + 0.5)
    vise.log("================ [food_delivery] DEPURACIÓN ================")
    vise.log(string.format(
        "Estado: %s (status=%s) | Tiendas cesta: %d | Restaurantes tenedor/cuchillo: %d | Total: %d | Blips mundo sincronizados: %d",
        st_name,
        tostring(job:status()),
        m_cnt,
        r_cnt,
        #Data.PICKUP_POINTS,
        synced
    ))
    Uniform.dump_current_player_outfit_to_log()
    local cur_min_d, cur_max_d = Prog.get_rank_distance_range(cur_rank)
    vise.log(string.format(
        "Progresión (enabled=%s, storage=%s, lang=%s, debug_logs=%s): completedDeliveries=%d | rank=%s (dist=[%.0f, %.0f] m, pago x%.2f, propina +%.0f%%) | streak=%d (+%d%%) | reputation=%d XP",
        tostring(CFG.ENABLE_PROGRESSION),
        Prog.progression_storage_mode,
        L10n.active_lang,
        tostring(CFG.DEBUG_LOGS),
        Prog.progression.completedDeliveries,
        L10n.get_rank_name(cur_rank),
        cur_min_d,
        cur_max_d,
        cur_rank.basePayMult,
        cur_rank.tipBonusPct * 100.0,
        Prog.progression.streak,
        streak_pct,
        Prog.progression.reputation
    ))
    if Prog.last_dest_gen_info ~= nil then
        local di = Prog.last_dest_gen_info
        vise.log(string.format(
            "Último destino edificio: rango=%s | [%.0f m, %.0f m] | dist_real=%.0f m (%.2f km) | candidatos=%d | origen=%s | id=%s | zona=%s | coords=(%.2f, %.2f, %.2f) | '%s' | historial_recientes=%d",
            di.rank_name,
            di.min_dist,
            di.max_dist,
            di.real_dist,
            di.real_dist / 1000.0,
            di.candidates,
            di.source,
            di.id,
            di.zone,
            di.x,
            di.y,
            di.z,
            di.name,
            #Prog.recentDeliveryIds
        ))
    end
    vise.log(string.format(
        "Prompt inicio nativo: activo=%s (modo=%s) | X mando=pad_is_down(A) + [0x8FFC75D6, 0x7DCA9C75, 0x37933367, 0x43DBF61F, 0xC7B5340A] | teclas_PC=%s/%s | hold=%.1fs | radio=%.1f m",
        tostring(Hud.active_start_prompt_id ~= nil),
        tostring(Hud.active_start_prompt_mode or "ninguno"),
        Controls.get_pc_key_label(CFG.START_JOB_KEY_PC),
        Controls.get_pc_key_label(CFG.START_JOB_KEY_PC_ALT),
        CFG.START_JOB_HOLD_TIME,
        CFG.PICKUP_RADIUS_M
    ))

    local ok_p, px, py, pz = WorldNav.player_coords()
    if ok_p then
        local near_pt, near_d = Prog.find_nearest_pickup(px, py)
        if near_pt ~= nil then
            local d3 = WorldNav.dist3d(px, py, pz, near_pt.x, near_pt.y, near_pt.z)
            local has_counter = near_pt.pickupCoords ~= nil or Data.CUSTOM_PICKUP_COORDS[near_pt.id] ~= nil
            vise.log(string.format(
                "Jugador: (%.2f, %.2f, %.2f) | Más cercano: %s [%s, id=%s, sprite=0x%08X] | dist2D=%.2f m, dist3D=%.2f m (radio=%.1f m, dentro=%s, pickupCoords=%s)",
                px,
                py,
                pz,
                near_pt.name,
                near_pt.kind,
                near_pt.id,
                near_pt.sprite,
                near_d,
                d3,
                CFG.PICKUP_RADIUS_M,
                tostring(near_d <= CFG.PICKUP_RADIUS_M),
                if has_counter then "definidas" else "respaldo_1.5m"
            ))
            -- Líneas listas para copiar cuando te pones delante del mostrador de esta tienda
            vise.log(string.format(
                'Mostrador (pegar en CUSTOM_PICKUP_COORDS de food_delivery.luau): ["%s"] = { %.2f, %.2f, %.2f }, -- %s',
                near_pt.id,
                px,
                py,
                pz,
                near_pt.name
            ))
            vise.log(string.format(
                "Mostrador (campo pickupCoords en food_delivery_locations.luau): pickupCoords = { %.2f, %.2f, %.2f },",
                px,
                py,
                pz
            ))
        else
            vise.log(string.format("Jugador: (%.2f, %.2f, %.2f) | Sin puntos de recogida.", px, py, pz))
        end

        if job:is_running() and State.active_dest_ref ~= nil then
            local ped = Entity.get_player_ped()
            local d2 = Entity.dist_2d_xy(px, py, State.active_dest_ref.x, State.active_dest_ref.y)
            local carrying = ped ~= nil and State.active_prop_ref ~= nil and Cargo.is_player_carrying_prop(State.active_prop_ref, ped)
            local in_veh = ped ~= nil and Entity.is_player_in_any_vehicle(ped)
            local prop_model = if State.active_item_ref ~= nil then State.active_item_ref.model else "ninguno"
            vise.log(string.format(
                "DESTINO ACTIVO: '%s' | estado=%s | dist2D=%.2f m (radio=%.1f m, dentro=%s) | en_mano=%s | en_veh=%s | prop=%s | dest=(%.2f, %.2f, %.2f)",
                State.active_dest_ref.name,
                st_name,
                d2,
                CFG.DOOR_HANDOFF_RADIUS_M,
                tostring(d2 <= CFG.DOOR_HANDOFF_RADIUS_M),
                tostring(carrying),
                tostring(in_veh),
                prop_model,
                State.active_dest_ref.x,
                State.active_dest_ref.y,
                State.active_dest_ref.z
            ))
        end
    else
        vise.log("Jugador: coordenadas no disponibles.")
    end

    vise.log(string.format("Blips detectados/activos (%d):", #Blips.detected_runtime_blips))
    for i, b in ipairs(Blips.detected_runtime_blips) do
        vise.log(string.format(
            "  #%02d [%s] id=%d sprite=0x%08X (%s) '%s' coords=(%.2f, %.2f, %.2f)",
            i,
            b.source,
            b.id,
            b.sprite,
            b.kind,
            b.label,
            b.x,
            b.y,
            b.z
        ))
    end
    vise.log("============================================================")
    Hud.show_help_hint(T("hint_debug_title"), T("hint_debug_body"), 3.5)
end

do
    local m_cnt, r_cnt = Data.count_pickup_categories()
    local cur_rank = Prog.get_current_rank()
    vise.log(string.format(
        "[food_delivery] Estado inicial=%s | lang=%s (override=%s) | DEBUG_LOGS=%s | Tiendas (cesta): %d | Restaurantes (tenedor/cuchillo): %d | Destinos edificios: %d | [Home]=Depurar | [End]=Coords",
        string.upper(job:status()),
        L10n.active_lang,
        CFG.LANGUAGE_OVERRIDE,
        tostring(CFG.DEBUG_LOGS),
        m_cnt,
        r_cnt,
        #Data.DROP_OFF_POINTS
    ))
    vise.log(string.format(
        "[food_delivery] Progresión (enabled=%s, storage=%s): completedDeliveries=%d | rank=%s | streak=%d | reputation=%d XP",
        tostring(CFG.ENABLE_PROGRESSION),
        Prog.progression_storage_mode,
        Prog.progression.completedDeliveries,
        L10n.get_rank_name(cur_rank),
        Prog.progression.streak,
        Prog.progression.reputation
    ))
end

vise.on_tick(function(dt: number)
    WorldNav.tick()
    GameUI.update()
    Customer.cast:tick(dt)
    if not L10n.language_synced and vise.native.available() then
        L10n.detect_game_language()
    end
    if not State.rng_seeded_from_game and vise.native.available() then
        State.seed_rng_from_game_timer()
    end
    Cargo.request_box_carriable_config()
    Customer.harvest_nearby_human_ped_model(dt)

    -- Escaneo dinámico inicial una sola vez cuando el mundo está listo
    if not Blips.dynamic_blip_scan_done and Blips.is_world_ready_for_blips() then
        local synced = Blips.scan_dynamic_map_blips()
        vise.log(string.format("[food_delivery] Escaneo dinámico inicial completado: %d blips de mundo sincronizados.", synced))
    end

    -- Cierre diferido del maletero tras cargar o descargar
    if State.pending_close_veh ~= nil then
        State.pending_close_timer -= dt
        if State.pending_close_timer <= 0.0 then
            Cargo.close_vehicle_trunk(State.pending_close_veh)
            State.pending_close_veh = nil
        end
    end

    -- Tecla de depuración [Home]: imprime estado, posición del jugador, distancia y todos los blips detectados
    if Controls.key_just_pressed(CFG.VK_HOME) then
        Job.dump_debug_diagnostics()
    end

    -- Utilidad de desarrollo: guardar coordenadas actuales de mostrador (pickupCoords) o nuevo local con [End]
    if Controls.key_just_pressed(CFG.VK_END) then
        local ok_p, px, py, pz = WorldNav.player_coords()
        if ok_p then
            local near_pt = Prog.find_nearest_pickup(px, py)
            if near_pt ~= nil then
                vise.log(string.format(
                    '[food_delivery] MOSTRADOR (CUSTOM_PICKUP_COORDS): ["%s"] = { %.2f, %.2f, %.2f }, -- %s',
                    near_pt.id,
                    px,
                    py,
                    pz,
                    near_pt.name
                ))
            end
            local line = string.format(
                '{ id = "custom_local", name = "Nuevo Local", kind = "minimarket", blip_label = "Grocery", sprite = 0x48B01986, x = %.2f, y = %.2f, z = %.2f, pickupCoords = { %.2f, %.2f, %.2f } },',
                px,
                py,
                pz,
                px,
                py,
                pz
            )
            vise.log("[food_delivery] COORDS: " .. line)
            Hud.show_help_hint(T("hint_coords_title"), T("hint_coords_body"), 3.0)
        end
    end

    -- Estado IDLE (sin pedido activo): comprobar distancia a todas las tiendas cada frame
    if not job:is_running() then
        Controls.cancel_hold_elapsed = 0.0

        -- Mantener visibles los blips de tiendas en el mapa cuando no hay reparto activo
        if not Blips.pickup_blips_visible then
            Blips.show_pickup_blips()
            Blips.pickup_blip_sync_timer = 0.0
        else
            Blips.pickup_blip_sync_timer += dt
            if Blips.pickup_blip_sync_timer >= CFG.BLIP_SYNC_INTERVAL_S then
                Blips.pickup_blip_sync_timer = 0.0
                Blips.show_pickup_blips()
            end
        end

        local ped = Entity.get_player_ped()
        local ok_p, px, py, pz = WorldNav.player_coords()
        if ped ~= nil and ok_p then
            local near_pt, near_d = Prog.find_nearest_pickup(px, py)

            -- Diagnóstico periódico en vise.log (solo si DEBUG_LOGS = true)
            if CFG.DEBUG_LOGS then
                State.pickup_debug_log_timer += dt
                if State.pickup_debug_log_timer >= CFG.PICKUP_DEBUG_LOG_INTERVAL_S then
                    State.pickup_debug_log_timer = 0.0
                    if near_pt ~= nil then
                        vise.log(string.format(
                            "[food_delivery] IDLE pos=(%.2f, %.2f, %.2f) | más cercano: %s (%s) a %.1f m (radio %.1f m)",
                            px,
                            py,
                            pz,
                            near_pt.name,
                            near_pt.kind,
                            near_d,
                            CFG.PICKUP_RADIUS_M
                        ))
                    end
                end
            else
                State.pickup_debug_log_timer = 0.0
            end

            if near_pt ~= nil and not Entity.is_player_in_any_vehicle(ped) then
                -- Distancia horizontal 2D a la tienda (y al mostrador `pickupCoords` si está definido)
                local effective_d = near_d
                local counter = near_pt.pickupCoords or Data.CUSTOM_PICKUP_COORDS[near_pt.id]
                if type(counter) == "table" and type(counter[1]) == "number" and type(counter[2]) == "number" then
                    local counter_d = Entity.dist_2d_xy(px, py, counter[1], counter[2])
                    if counter_d < effective_d then
                        effective_d = counter_d
                    end
                end

                if effective_d <= CFG.PICKUP_RADIUS_M then
                    -- Prompt interactivo 100 % nativo del juego + hold de X (mando / PC) en IDLE <= 5.0 m
                    local started = Hud.update_start_job_hold_prompt(dt, px, py, pz, near_pt.blip_label)

                    -- Imprimir una vez en consola al entrar en el radio de la tienda
                    if Hud.in_start_zone_store_id ~= near_pt.id then
                        Hud.in_start_zone_store_id = near_pt.id
                        vise.log(string.format(
                            "[food_delivery] EN ZONA DE TIENDA: '%s' (dist2D=%.2f m <= %.1f m) | prompt_nativo_activo=%s (modo=%s) | esperando X mando=pad_is_down(A)+[0x8FFC75D6,0x7DCA9C75,0x37933367,0x43DBF61F,0xC7B5340A] | teclas_PC=%s/%s | hold=%.1fs",
                            near_pt.name,
                            effective_d,
                            CFG.PICKUP_RADIUS_M,
                            tostring(Hud.active_start_prompt_id ~= nil),
                            tostring(Hud.active_start_prompt_mode or "ninguno"),
                            Controls.get_pc_key_label(CFG.START_JOB_KEY_PC),
                            Controls.get_pc_key_label(CFG.START_JOB_KEY_PC_ALT),
                            CFG.START_JOB_HOLD_TIME
                        ))
                    end

                    if started then
                        Hud.clear_all_prompts()
                        Hud.in_start_zone_store_id = nil
                        State.shift_deliveries = 0
                        State.shift_earnings = 0
                        State.pending_pickup_point = near_pt
                        Uniform.begin_shift_work_uniform()
                        job:start("PICKUP_PACKAGE")
                    end
                else
                    if Hud.in_start_zone_store_id ~= nil then
                        Hud.in_start_zone_store_id = nil
                        vise.log("[food_delivery] Saliste del radio de tienda — aviso nativo limpiado.")
                    end
                    Hud.hide_start_job_hold_prompt()
                    Hud.hide_context_prompt()
                end
            else
                if Hud.in_start_zone_store_id ~= nil then
                    Hud.in_start_zone_store_id = nil
                    vise.log("[food_delivery] Aviso nativo limpiado (en vehículo o fuera de tienda).")
                end
                Hud.hide_start_job_hold_prompt()
                Hud.hide_context_prompt()
            end
        else
            Hud.in_start_zone_store_id = nil
            Hud.hide_start_job_hold_prompt()
            Hud.hide_context_prompt()
        end
    else
        -- Garantía cada frame: fuera de IDLE el prompt de inicio NUNCA puede existir
        Hud.in_start_zone_store_id = nil
        Hud.hide_start_job_hold_prompt()

        -- Finalizar turno / cancelar pedido activo:
        --   Mando PS5/Xbox : mantener ○ (PS5) / B (Xbox) durante 1.2 s
        --   Teclado        : pulsar Backspace o PgDn
        -- En `go_to_next_pickup` termina el turno limpiamente sin perder la racha;
        -- durante un pedido activo lo cancela y reinicia la racha a 0.
        local trigger_end_or_cancel = false
        local cancel_source = ""
        if Controls.is_pad_cancel_down() then
            Controls.cancel_hold_elapsed += dt
            if Controls.cancel_hold_elapsed >= CFG.CANCEL_HOLD_SECONDS then
                Controls.cancel_hold_elapsed = 0.0
                trigger_end_or_cancel = true
                cancel_source = "mando (○/B)"
            end
        else
            Controls.cancel_hold_elapsed = 0.0
        end

        if not trigger_end_or_cancel and (Controls.key_just_pressed(CFG.VK_BACK) or Controls.key_just_pressed(CFG.VK_PGDN)) then
            trigger_end_or_cancel = true
            cancel_source = "teclado"
        end

        if trigger_end_or_cancel and job:is_running() then
            if job:current_state() == "go_to_next_pickup" then
                job:complete({ ended_cleanly = true, source = cancel_source })
            else
                job:abort("cancelado desde " .. cancel_source)
            end
        end
    end

    job:tick(dt)
    Uniform.tick_work_uniform(dt)
    Hud.refresh_timer_hud_visibility()
end)
