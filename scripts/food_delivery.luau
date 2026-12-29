--!strict
-- ============================================================================
-- GTA VI PC (1.0.2.1 / VODKA + VISE 1.1) — Repartidor de Comida y Bebida
-- Script: K:\Juegos\VODKA\scripts\food_delivery.luau
-- Config: K:\Juegos\VODKA\scripts\lib\food_delivery_config.luau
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
-- Configuración general (sobreescribible en `scripts/lib/food_delivery_config.luau`)
-- ----------------------------------------------------------------------------
CFG.LANGUAGE_OVERRIDE = "auto" -- "auto" | "es" | "en" | "fr" | "pt" | "de"
CFG.GAMEPLAY_MODE = "realistic" -- "realistic" (daño + timer + propina rápida) | "chill" (solo entrega)
CFG.ENABLE_DELIVERY_TIMER = true -- activo en "realistic"; forzado off en "chill"
CFG.DEBUG_LOGS = false -- false = consola limpia en uso normal ([Home] y [End] siguen activos siempre)

function CFG.is_chill_mode(): boolean
    return CFG.GAMEPLAY_MODE == "chill"
end

function CFG.is_cargo_damage_active(): boolean
    return CFG.GAMEPLAY_MODE ~= "chill" and CFG.ENABLE_CARGO_DAMAGE == true
end

function CFG.is_timer_active(): boolean
    return CFG.GAMEPLAY_MODE ~= "chill" and CFG.ENABLE_DELIVERY_TIMER ~= false
end

-- ----------------------------------------------------------------------------
-- Sistema de localización ES / EN / FR / PT / DE sincronizado con LOCALIZATION::GET_CURRENT_LANGUAGE
-- Las tablas de cadenas y los helpers nativos residen en `scripts/lib/food_delivery_ui.luau`.
-- ----------------------------------------------------------------------------
type LangCode = "es" | "en" | "fr" | "pt" | "de"

Hud.ui_mod = require("food_delivery_ui")
State.world_mod = require("food_delivery_world")
L10n.STRINGS = Hud.ui_mod.STRINGS
L10n.VALID_LANGS = { es = true, en = true, fr = true, pt = true, de = true }

L10n.active_lang = if L10n.VALID_LANGS[CFG.LANGUAGE_OVERRIDE] then CFG.LANGUAGE_OVERRIDE else "en"
L10n.language_synced = CFG.LANGUAGE_OVERRIDE ~= "auto"

function L10n.detect_game_language(): LangCode
    if L10n.VALID_LANGS[CFG.LANGUAGE_OVERRIDE] then
        L10n.active_lang = CFG.LANGUAGE_OVERRIDE
        L10n.language_synced = true
        return L10n.active_lang
    end
    if vise.native.available() and vise.native.resolve("LOCALIZATION::GET_CURRENT_LANGUAGE") ~= nil then
        local ok, lang_val = pcall(vise.native.call, "LOCALIZATION::GET_CURRENT_LANGUAGE", "->u32")
        if ok and type(lang_val) == "number" then
            -- En GTA VI 1.0.2.1 LOCALIZATION::GET_CURRENT_LANGUAGE devuelve hashes JOAAT32 de códigos ISO;
            -- aceptamos también los IDs clásicos RAGE (2=FR, 3=DE, 4/11=ES, 10=PT).
            local function match_any(ids: { number }, names: { string }): boolean
                for _, id in ipairs(ids) do
                    if lang_val == id then
                        return true
                    end
                end
                for _, nm in ipairs(names) do
                    if lang_val == vise.joaat(nm) then
                        return true
                    end
                end
                return false
            end

            local detected: LangCode = "en"
            if match_any({ 4, 11 }, { "es", "es-es", "es_es", "es-mx", "es_mx", "spanish" }) then
                detected = "es"
            elseif match_any({ 2 }, { "fr", "fr-fr", "fr_fr", "fr-ca", "fr_ca", "french" }) then
                detected = "fr"
            elseif match_any({ 3 }, { "de", "de-de", "de_de", "german" }) then
                detected = "de"
            elseif match_any({ 10 }, { "pt", "pt-br", "pt_br", "pt-pt", "pt_pt", "portuguese", "brazilian" }) then
                detected = "pt"
            end

            L10n.active_lang = detected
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

-- ----------------------------------------------------------------------------
-- Constantes nativas y ajustes rápidos (GTA VI 1.0.2.1)
-- ----------------------------------------------------------------------------
CFG.PAD_PLAYER_CONTROL = 0
CFG.INPUT_CONTEXT = 0xB73BCA77 -- joaat("INPUT_CONTEXT") — acción contextual (recoger paquete / maletero / entregar)
CFG.INPUT_SPRINT = 0x8FFC75D6 -- sprint (se bloquea en tienda al mantener X para no correr contra el mostrador)

-- Inicio de turno / interacción por pulsación mantenida en X (PS5 Cruz / Xbox A) o teclado PC (X / E)
CFG.START_JOB_HOLD_TIME = 0.6 -- segundos manteniendo pulsado como alternativa al botón nativo del prompt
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
CFG.VK_BACK = 0x08 -- Backspace: cancelar pedido activo / cerrar panel en teclado
CFG.VK_ESC = 0x1B -- Escape: cerrar panel de estadísticas sin cancelar pedido
CFG.VK_PGDN = 0x22 -- PgDn: alternativa para cancelar pedido activo en teclado
CFG.VK_END = 0x23 -- Guardar coordenadas actuales en vise.log
CFG.VK_HOME = 0x24 -- Volcado de depuración en vise.log

-- App VICE EATS / estadísticas (F11) y Almacenes Logísticos (F9)
CFG.ENABLE_STATS_PANEL = true
CFG.STATS_PANEL_KEY_PC = 0x7A -- F11 (Vice Eats)
CFG.WAREHOUSE_KEY_PC = 0x78 -- F9 (Vice Eats Logistics — Almacenes)
CFG.ENABLE_APP_GAMEPAD_SHORTCUT = true -- LB + Cruceta Abajo en mando (configurable en food_delivery_config.luau)
CFG.CARGO_FLASH_DURATION_S = 0.90 -- duración del destello ámbar/rojo + delta -XX% al recibir golpe
CFG.HUD_LIFT_BASE = 68.0 -- nivel 0: margen base inferior derecho (conduciendo sin prompts)
CFG.HUD_LIFT_MED = 124.0 -- nivel 1: 1 prompt nativo o a pie cargando paquete
CFG.HUD_LIFT_HIGH = 176.0 -- nivel 2: pila de 2 prompts nativos (cerca de maletero o puerta)
CFG.HUD_LIFT_SMOOTH_SPEED = 10.0 -- suavizado vertical del desplazamiento (1/s)

-- ============================================================================
-- Fase 2 v1.1: Pedidos dobles, Modificadores, Clima/Noche y Vehículo de trabajo
-- ============================================================================
CFG.ENABLE_DOUBLE_DELIVERIES = true
CFG.DOUBLE_CHANCE_EXPRESS = 0.30
CFG.DOUBLE_CHANCE_VIP = 0.45
CFG.DOUBLE_SECOND_STOP_MIN_M = 120.0
CFG.DOUBLE_SECOND_STOP_MAX_M = 650.0
CFG.DOUBLE_EXTRA_TIME_S = 75
CFG.DOUBLE_ROUTE_BONUS_PCT = 0.25 -- +25% sobre la suma base de ambas paradas al completar 2/2
CFG.XP_DOUBLE_BONUS = 25
CFG.ENABLE_VIP_CATERING = true
CFG.VIP_CATERING_CHANCE = 0.20
CFG.CATERING_ROUTE_BONUS_PCT = 0.35 -- +35% sobre la suma base de las 3 paradas al completar 3/3
CFG.XP_CATERING_BONUS = 45
CFG.LOGISTICS_ROUTE_BONUS_PCT = 0.40 -- +40% sobre la suma base de las 5 paradas al completar 5/5
CFG.XP_LOGISTICS_BONUS = 75
CFG.ENABLE_RANDOM_EVENTS = true
CFG.REROUTE_EVENT_CHANCE = 0.12

CFG.ENABLE_ORDER_MODIFIERS = true
CFG.MODIFIER_TRIGGER_CHANCE = 0.20 -- probabilidad total de 1 modificador por parada
CFG.MODIFIER_SILENT_BONUS_PCT = 0.15
CFG.XP_SILENT_BONUS = 10
CFG.MODIFIER_URGENT_TIME_MULT = 0.72 -- mínimo 120 s
CFG.MODIFIER_URGENT_TIP_MULT = 1.60
CFG.XP_URGENT_BONUS = 15
CFG.MODIFIER_CURBSIDE_WAIT_S = 14.0
CFG.MODIFIER_CURBSIDE_RADIUS_M = 4.8

-- Multiplicadores ambientales (natives verificadas en GTA VI 1.0.2.1: CLOCK::GET_CLOCK_HOURS,
-- MISC::GET_RAIN_LEVEL, MISC::GET_PREV_WEATHER_TYPE_HASH_NAME, MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME)
CFG.ENABLE_ENV_BONUS = true
CFG.ENV_BONUS_NIGHT_PCT = 0.15 -- 21:00 - 05:59
CFG.ENV_BONUS_RAIN_PCT = 0.20 -- lluvia / drizzle
CFG.ENV_BONUS_STORM_PCT = 0.25 -- tormenta / thunder / hurricane / hail
CFG.ENV_BONUS_MAX_PCT = 0.25 -- tope máximo combinado
CFG.ENV_POLL_INTERVAL_S = 3.0

-- Vehículo de reparto opcional (solo 4 ruedas con maletero/carga real; modelos verificados en GTA VI 1.0.2.1)
CFG.ENABLE_WORK_VEHICLE = true
CFG.WORK_VEHICLE_MODE = "van" -- siempre furgoneta/coche de 4 ruedas con carga real (nunca bicis ni scooters)
CFG.WORK_VEHICLE_MAX_PLAYER_DIST_M = 35.0
CFG.WORK_VEHICLE_CHECK_MODE = "last_only" -- solo último vehículo real del jugador; NPCs aparcados nunca bloquean el spawn
CFG.WORK_VEHICLE_SEARCH_RADIUS_M = 90.0 -- cubre furgonetas aparcadas en la calle exterior de mercados/centros comerciales
CFG.WORK_VEHICLE_ABANDON_DIST_M = 95.0 -- si quedó a > 95 m o destruido, se reemplaza al iniciar turno

Data.WORK_VEHICLE_MODELS = {
    van = { "rumpo", "speedo", "burrito", "minivan", "boxville", "youga2", "yougaxl" },
    sedan = { "stanierg2", "stanier", "primo", "emperor", "intruder", "asterope2", "feroci", "sultan" },
}
Data.CUSTOM_PARKING_COORDS = {} -- [store_id] = { x, y, z, heading_rad }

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

-- Daño a la carga (`drive_to_drop`) y animación de llamar a la puerta (natives GTA VI 1.0.2.1)
CFG.ENABLE_CARGO_DAMAGE = true
CFG.CARGO_IMPACT_COOLDOWN_S = 0.70 -- cooldown breve entre golpes para registrar impactos seguidos sin vaciar de golpe
CFG.CARGO_DELTA_SPEED_MIN_MPS = 0.9 -- caída escalar mínima con colisión confirmada por el motor
CFG.CARGO_DELTA_VEL_COLLIDED_MIN = 1.1 -- cambio vectorial |Δv| mínimo con colisión confirmada (cualquier dirección)
CFG.CARGO_DELTA_VEL_NO_COLL_MIN = 3.2 -- |Δv| mínimo sin flag de colisión (solo impacto seco, nunca frenazo)
CFG.CARGO_DECEL_NO_COLL_MIN = 42.0 -- desaceleración mínima (m/s² > 4.2G) para evitar falsos positivos al frenar
CFG.CARGO_BODY_HEALTH_DROP_MIN = 0.8 -- pérdida mínima de carrocería (escala 0..1000; GTA VI 0..1 se multiplica x1000)
CFG.CARGO_ENGINE_HEALTH_DROP_MIN = 1.5 -- pérdida mínima de motor (escala 0..1000; GTA VI 0..1 se multiplica x1000)
CFG.CARGO_DAMAGE_MIN_PCT = 2.0 -- roce leve: 2% – 6%
CFG.CARGO_DAMAGE_MAX_PCT = 28.0 -- choque grave: 16% – 28%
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
CFG.PROGRESSION_KEY_BEST_STREAK = "food_delivery_best_streak"
CFG.PROGRESSION_KEY_PERFECT = "food_delivery_perfect_deliveries"
CFG.PROGRESSION_KEY_TOTAL_EARNINGS = "food_delivery_total_earnings"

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

Data.ORDER_CATALOG = State.world_mod.build_order_catalog(CFG)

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

-- ----------------------------------------------------------------------------
-- Carga segura de configuración externa (`scripts/lib/food_delivery_config.luau`)
-- Si el archivo no existe o tiene errores, mantiene los valores por defecto sin crashear.
-- ----------------------------------------------------------------------------
State.external_config_loaded = false
State.user_cfg = nil

function CFG.load_external_config()
    local allowed_types: { [string]: string } = {
        LANGUAGE_OVERRIDE = "string",
        GAMEPLAY_MODE = "string",
        ENABLE_CARGO_DAMAGE = "boolean",
        ENABLE_DELIVERY_TIMER = "boolean",
        DELIVERY_MIN_LIMIT_S = "number",
        DELIVERY_MAX_LIMIT_S = "number",
        DELIVERY_BASE_TIME_S = "number",
        DELIVERY_SEC_PER_100M = "number",
        TIP_TIME_RATIO = "number",
        ENABLE_WORK_UNIFORM = "boolean",
        ENABLE_WORK_VEHICLE = "boolean",
        WORK_VEHICLE_MODE = "string",
        ENABLE_CUSTOMER_NPC = "boolean",
        ENABLE_DOOR_KNOCK_ANIM = "boolean",
        ENABLE_DOUBLE_DELIVERIES = "boolean",
        ENABLE_VIP_CATERING = "boolean",
        VIP_CATERING_CHANCE = "number",
        ENABLE_RANDOM_EVENTS = "boolean",
        REROUTE_EVENT_CHANCE = "number",
        ENABLE_ORDER_MODIFIERS = "boolean",
        ENABLE_ENV_BONUS = "boolean",
        ENABLE_PROGRESSION = "boolean",
        ENABLE_STATS_PANEL = "boolean",
        STATS_PANEL_KEY_PC = "number",
        WAREHOUSE_KEY_PC = "number",
        ENABLE_APP_GAMEPAD_SHORTCUT = "boolean",
        DEBUG_LOGS = "boolean",
    }

    local ok_cfg, user_cfg = pcall(require, "food_delivery_config")
    if ok_cfg and type(user_cfg) == "table" then
        State.user_cfg = user_cfg
        State.external_config_loaded = true
        for k, expected_type in pairs(allowed_types) do
            local v = (user_cfg :: any)[k]
            if v ~= nil and type(v) == expected_type then
                CFG[k] = v
            end
        end
    else
        State.user_cfg = nil
        State.external_config_loaded = false
    end

    -- Validar enumeraciones para evitar estados inválidos
    local lang_ov = string.lower(tostring(CFG.LANGUAGE_OVERRIDE or "auto"))
    if lang_ov == "auto" or L10n.VALID_LANGS[lang_ov] then
        CFG.LANGUAGE_OVERRIDE = lang_ov
    else
        CFG.LANGUAGE_OVERRIDE = "auto"
    end

    local gmode = string.lower(tostring(CFG.GAMEPLAY_MODE or "realistic"))
    if gmode == "realistic" or gmode == "chill" then
        CFG.GAMEPLAY_MODE = gmode
    else
        CFG.GAMEPLAY_MODE = "realistic"
    end

    -- Garantizar siempre vehículo de 4 ruedas con maletero/carga real
    CFG.WORK_VEHICLE_MODE = "van"

    -- Clamps de seguridad para ajustes numéricos de tiempo y propina rápida
    local function clamp_num(v: any, lo: number, hi: number, def: number): number
        if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
            return math.clamp(def, lo, hi)
        end
        return math.clamp(v, lo, hi)
    end
    CFG.DELIVERY_MIN_LIMIT_S = clamp_num(CFG.DELIVERY_MIN_LIMIT_S, 30, 1800, 180)
    CFG.DELIVERY_MAX_LIMIT_S = clamp_num(CFG.DELIVERY_MAX_LIMIT_S, CFG.DELIVERY_MIN_LIMIT_S, 3600, 600)
    CFG.DELIVERY_BASE_TIME_S = clamp_num(CFG.DELIVERY_BASE_TIME_S, 0, 600, 105)
    CFG.DELIVERY_SEC_PER_100M = clamp_num(CFG.DELIVERY_SEC_PER_100M, 1.0, 30.0, 6.5)
    CFG.TIP_TIME_RATIO = clamp_num(CFG.TIP_TIME_RATIO, 0.10, 1.00, 0.60)
    CFG.VIP_CATERING_CHANCE = clamp_num(CFG.VIP_CATERING_CHANCE, 0.0, 1.0, 0.20)
    CFG.REROUTE_EVENT_CHANCE = clamp_num(CFG.REROUTE_EVENT_CHANCE, 0.0, 1.0, 0.12)

    L10n.active_lang = if L10n.VALID_LANGS[CFG.LANGUAGE_OVERRIDE] then CFG.LANGUAGE_OVERRIDE else "en"
    L10n.language_synced = CFG.LANGUAGE_OVERRIDE ~= "auto"
    L10n.detect_game_language()

    vise.log(string.format(
        "[food_delivery] Config externa (%s) | GAMEPLAY_MODE=%s (timer=%s, cargo_damage=%s) | LANGUAGE_OVERRIDE=%s (active=%s)",
        if State.external_config_loaded then "food_delivery_config.luau cargada" else "usando valores por defecto",
        tostring(CFG.GAMEPLAY_MODE),
        tostring(CFG.is_timer_active()),
        tostring(CFG.is_cargo_damage_active()),
        tostring(CFG.LANGUAGE_OVERRIDE),
        tostring(L10n.active_lang)
    ))
end

CFG.load_external_config()

function L10n.get_dropoff_display_name(loc: MapPoint): string
    if L10n.active_lang ~= "es" and type(loc.name_en) == "string" and #(loc.name_en :: string) > 0 then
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

-- Lista rápida de exclusión por ID de destino: si encuentras un edificio conflictivo en juego,
-- pulsa [Home] para leer `id=...` en `DESTINO ACTIVO` (vise.log) y añade aquí `["ese_id"] = true`.
Data.EXCLUDED_DROPOFF_IDS = {
    -- Ejemplo: ["bar_bk_02_sg96382"] = true,
}

-- Catálogo completo de 224 edificios y viviendas civiles reales cargado desde `lib/food_delivery_dropoffs.luau`
-- (casas, apartamentos, hoteles, bares, oficinas, boutiques, talleres y locales VIP; purgados 21 recintos hostiles).
Data.DROP_OFF_POINTS = {}
for _, loc in ipairs(DropoffLocations) do
    if not Data.EXCLUDED_DROPOFF_IDS[loc.id] then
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
end

-- Controles nativos (mando PS5 DualSense / Xbox / teclado; pad 0/2 + vise.input.pad_is_down)
Controls.prev_control = {}
Controls.prev_key = {}
Controls.prev_pad_x = false
Controls.prev_pad_cancel = false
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
    if ok and down == true then
        State.last_input_device = "pad"
        return true
    end
    return false
end

-- Actualiza `State.last_input_device` ("pad" | "kb") según la actividad reciente de mando o teclado
function Controls.update_last_input_device()
    if type(vise) ~= "table" or type(vise.input) ~= "table" then
        return
    end
    local inp: any = vise.input
    if type(inp.pad_is_down) == "function" then
        for _, btn in ipairs({ "A", "B", "X", "Y", "LB", "RB", "DPAD_UP", "DPAD_DOWN", "DPAD_LEFT", "DPAD_RIGHT" }) do
            local ok, down = pcall(inp.pad_is_down, btn)
            if ok and down == true then
                State.last_input_device = "pad"
                return
            end
        end
    end
    if type(inp.is_key_down) == "function" then
        for _, vk in ipairs({ 0x57, 0x41, 0x53, 0x44, 0x20, CFG.VK_E, CFG.START_JOB_KEY_PC, CFG.VK_BACK, CFG.VK_ESC, CFG.VK_PGDN, CFG.STATS_PANEL_KEY_PC, CFG.WAREHOUSE_KEY_PC }) do
            local ok, down = pcall(inp.is_key_down, vk)
            if ok and down == true then
                State.last_input_device = "kb"
                return
            end
        end
    end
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

function Controls.pad_cancel_just_pressed(): boolean
    local down = Controls.is_pad_cancel_down()
    local edge = down and not Controls.prev_pad_cancel
    Controls.prev_pad_cancel = down
    return edge
end

function Controls.key_just_pressed(vk: number): boolean
    if type(vise) ~= "table" or type(vise.input) ~= "table" or type(vise.input.is_key_down) ~= "function" then
        return false
    end
    local down = vise.input.is_key_down(vk)
    if down then
        State.last_input_device = "kb"
    end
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
-- Aviso discreto vía `VISE::_SHOW_HINT` (si falla o no está disponible, NUNCA cae en `GameUI.notice` ni banner inferior)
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
    -- Al conducir, usar siempre `VISE::_SHOW_HINT` (cuadro discreto superior izquierdo) para jamás interrumpir el mando
    local ped = if type(Entity.get_player_ped) == "function" then Entity.get_player_ped() else nil
    if ped ~= nil and type(Entity.is_player_in_any_vehicle) == "function" and Entity.is_player_in_any_vehicle(ped) then
        Hud.show_help_hint(title, body, dur)
        return
    end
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

-- Inicio de reparto por pulsación mantenida en [X] (prompt nativo interactivo de GTA VI)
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

    -- Alimentar el anillo nativo de progreso y aceptar directamente si el usuario confirma el prompt nativo
    if Hud.active_start_prompt_id ~= nil then
        if Hud.active_start_prompt_mode == "world_prompt" and vise.native.available() then
            if vise.native.resolve("PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS") ~= nil then
                pcall(vise.native.call, "PLAYER::_SET_PLAYER_ACTION_PROMPT_PROGRESS", "i32,f32->", Hud.active_start_prompt_id, progress)
            end
            if Prompt.pressed(Hud.active_start_prompt_id) then
                Hud.hide_start_job_hold_prompt()
                Hud.in_start_zone_store_id = nil
                return true
            end
        elseif Hud.active_start_prompt_mode == "native_hud" then
            local g = (vise :: any).gameui
            local ok, p, err = pcall(g.prompt_pressed, Hud.active_start_prompt_id)
            if ok and p == true then
                Hud.hide_start_job_hold_prompt()
                Hud.in_start_zone_store_id = nil
                return true
            elseif ok and err ~= nil then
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
    Hud.ui_mod.hide_end_shift_prompt(Hud)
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
-- HUD unificado estilo Rockstar (esquina inferior derecha escalada por altura)
-- + Píldora persistente de fin de turno (`go_to_next_pickup`)
-- + Panel de estadísticas del repartidor (`F7`)
-- (Ocultación automática global `Hud.ui_suppressed` en pausa/mapa, fundidos y cinemáticas)
-- ----------------------------------------------------------------------------
Hud.ui_suppressed = false
Hud.timer_hud_visible = false
Hud.timer_hud_remaining_s = 0
Hud.timer_hud_total_s = 1
Hud.timer_hud_tip_active = true
Hud.cargo_hud_visible = false
Hud.cargo_hud_integrity = 100.0
Hud.order_is_vip = false
Hud.route_step_label = nil -- "1/2" / "2/2" en pedidos dobles
Hud.order_modifier = nil -- "silent" | "urgent" | "curbside" | nil
Hud.env_bonus_label = nil -- poblado automáticamente por Job.tick_environment (noche/lluvia/tormenta)
Hud.cargo_hit_flash_timer = 0.0
Hud.cargo_hit_last_delta = 0
Hud.cargo_hit_is_heavy = false
Hud.hud_lift_offset = CFG.HUD_LIFT_BASE
Hud.hud_lift_target = CFG.HUD_LIFT_BASE
Hud.shift_hint_visible = false
Hud.shift_hint_store_name = ""
Hud.shift_hint_dist_km = 0.0
Hud.stats_panel_open = false
Hud.stats_close_guard_pad = false
Hud.objective_id = 0
Hud.objective_last_text = ""

-- UI 100 % nativa del juego: línea de objetivo oficial (`VISE::_SHOW_OBJECTIVE`) y menú nativo F7 (`GameUI.menu`)
function Hud.set_native_objective(text: string)
    Hud.ui_mod.set_native_objective(Hud, text)
end

function Hud.clear_native_objective()
    Hud.ui_mod.clear_native_objective(Hud)
end

function Hud.clear_timer_hud()
    Hud.timer_hud_visible = false
    Hud.timer_hud_remaining_s = 0
    Hud.timer_hud_total_s = 1
    Hud.timer_hud_tip_active = true
    Hud.cargo_hud_visible = false
    Hud.cargo_hud_integrity = 100.0
    Hud.order_is_vip = false
    Hud.route_step_label = nil
    Hud.order_modifier = nil
    Hud.cargo_hit_flash_timer = 0.0
    Hud.cargo_hit_last_delta = 0
    Hud.cargo_hit_is_heavy = false
    Hud.clear_native_objective()
end

function Hud.clear_shift_hint()
    Hud.shift_hint_visible = false
    Hud.shift_hint_store_name = ""
    Hud.shift_hint_dist_km = 0.0
end

function Hud.tick_hud_state(dt: number)
    if Hud.cargo_hit_flash_timer > 0.0 then
        Hud.cargo_hit_flash_timer = math.max(0.0, Hud.cargo_hit_flash_timer - dt)
    end
    if Hud.stats_panel_open and not GameUI.is_menu_open() then
        Hud.stats_panel_open = false
    end
end

function Hud.format_mmss(total_sec: number): string
    return Hud.ui_mod.format_mmss(total_sec)
end

function Hud.update_state_objective(ctx: MissionFlow.FlowContext, state_name: string)
    Hud.ui_mod.update_state_objective(Hud, CFG, T, ctx, state_name)
end

function Hud.toggle_native_stats_menu()
    if Hud.app ~= nil then
        Hud.app.toggle()
    else
        Hud.ui_mod.toggle_native_stats_menu(Hud, CFG, GameUI, T, L10n, Prog, State, job)
    end
end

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
    -- Prioridad 1: vehículo en el que el jugador está sentado actualmente
    local ok_cur, cur_veh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if ok_cur and Entity.is_entity_valid(cur_veh) then
        local usable = State.world_mod.is_vehicle_usable_for_delivery(cur_veh)
        if usable then
            return cur_veh :: string
        end
    end
    -- Prioridad 2: cualquier vehículo utilizable a <= 6.0 m (gana el coche al que se acerca el jugador)
    local close_veh = WorldHelpers.get_nearest_vehicle({ px, py, pz }, 6.0)
    if Entity.is_entity_valid(close_veh) then
        local usable = State.world_mod.is_vehicle_usable_for_delivery(close_veh)
        if usable then
            return close_veh
        end
    end
    -- Prioridad 3: vehículo de trabajo spawneado si sigue vivo/apto y a <= 55 m
    if Entity.is_entity_valid(State.work_vehicle) then
        local wv = State.work_vehicle :: string
        local usable = State.world_mod.is_vehicle_usable_for_delivery(wv)
        if usable then
            local ok_wc, wx, wy = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", wv, false)
            if ok_wc and type(wx) == "number" and type(wy) == "number" then
                if WorldNav.dist2d(px, py, wx, wy) <= CFG.WORK_VEHICLE_SEARCH_RADIUS_M then
                    return wv
                end
            end
        end
    end
    -- Prioridad 4: último vehículo usado y vehículo más cercano dentro de 24 m
    if vise.native.resolve("PED::_GET_LAST_VEHICLE_PED_WAS_USING") ~= nil then
        local ok_last, last_veh = pcall(vise.native.call, "PED::_GET_LAST_VEHICLE_PED_WAS_USING", "h->h", ped)
        if ok_last and Entity.is_entity_valid(last_veh) then
            local usable = State.world_mod.is_vehicle_usable_for_delivery(last_veh)
            if usable then
                local ok_c, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", last_veh, false)
                if ok_c and type(vx) == "number" and WorldNav.dist3d(px, py, pz, vx, vy, vz) <= CFG.VEHICLE_SEARCH_RADIUS_M then
                    return last_veh :: string
                end
            end
        end
    end
    local nearest = WorldHelpers.get_nearest_vehicle({ px, py, pz }, CFG.VEHICLE_SEARCH_RADIUS_M)
    if Entity.is_entity_valid(nearest) then
        local usable = State.world_mod.is_vehicle_usable_for_delivery(nearest)
        if usable then
            return nearest
        end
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

-- Detecta ÚNICAMENTE motos, bicicletas y quads (nunca furgonetas con puertas traseras dobles sin hueso boot/trunk)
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
    return false
end

function Cargo.uses_rear_cargo_doors(veh: string): boolean
    if not Entity.is_entity_valid(veh) or Cargo.is_compact_open_vehicle(veh) then
        return false
    end
    local ok_cls, vclass = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_CLASS", "h->i32", veh)
    if ok_cls and type(vclass) == "number" and (vclass == 12 or vclass == 20) then
        return true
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
    -- Offset trasero real (2.45 m detrás del centro): garantiza que el prompt quede detrás del portón/puertas
    local ok_off, ox, oy, oz = pcall(
        vise.native.call,
        "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
        "h,v3->v3",
        veh,
        0.0,
        -2.45,
        0.25
    )
    -- Para furgonetas con puertas traseras dobles (sin hueso boot/trunk), comprobar también door_dside_r / door_pside_r
    -- siempre que su punto medio esté realmente en la zaga del vehículo (cerca del offset trasero -2.45 m).
    if ok_off and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" and Cargo.uses_rear_cargo_doors(veh) then
        local dl = Entity.get_bone_index(veh, "door_dside_r")
        local dr = Entity.get_bone_index(veh, "door_pside_r")
        if dl >= 0 and dr >= 0 then
            local ok1, lx, ly, lz = pcall(vise.native.call, "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", veh, dl)
            local ok2, rx, ry, rz = pcall(vise.native.call, "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", veh, dr)
            if ok1 and ok2 and type(lx) == "number" and type(rx) == "number" then
                local mx, my, mz = (lx + rx) * 0.5, (ly + ry) * 0.5, (lz + rz) * 0.5
                if (mx ~= 0.0 or my ~= 0.0) and WorldNav.dist2d(mx, my, ox, oy) <= 1.35 then
                    return true, mx, my, mz
                end
            end
        end
    end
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
    if ok and type(ratio) == "number" and ratio > 0.25 then
        return true
    end
    if Cargo.uses_rear_cargo_doors(veh) then
        local ok2, r2 = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", veh, 2)
        local ok3, r3 = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_DOOR_ANGLE_RATIO", "h,i32->f32", veh, 3)
        if (ok2 and type(r2) == "number" and r2 > 0.25) or (ok3 and type(r3) == "number" and r3 > 0.25) then
            return true
        end
    end
    return false
end

function Cargo.open_vehicle_trunk(veh: string)
    if not Entity.is_entity_valid(veh) or Cargo.is_compact_open_vehicle(veh) then
        return
    end
    if vise.native.resolve("VEHICLE::_SET_CARGO_COMPARTMENT_LOCKED") ~= nil then
        pcall(vise.native.call, "VEHICLE::_SET_CARGO_COMPARTMENT_LOCKED", "h,b,i32->", veh, false, -1)
    end
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", veh, CFG.TRUNK_DOOR_INDEX, false, false)
    if Cargo.uses_rear_cargo_doors(veh) then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", veh, 2, false, false)
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_OPEN", "h,i32,b,b->", veh, 3, false, false)
    end
    if vise.native.resolve("VEHICLE::_SET_CARGO_COMPARTMENT_OPEN") ~= nil then
        pcall(vise.native.call, "VEHICLE::_SET_CARGO_COMPARTMENT_OPEN", "h,b,b,i32->", veh, true, false, -1)
    end
end

function Cargo.close_vehicle_trunk(veh: string)
    if not Entity.is_entity_valid(veh) or Cargo.is_compact_open_vehicle(veh) then
        return
    end
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", veh, CFG.TRUNK_DOOR_INDEX, false)
    if Cargo.uses_rear_cargo_doors(veh) then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", veh, 2, false)
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DOOR_SHUT", "h,i32,b->", veh, 3, false)
    end
    if vise.native.resolve("VEHICLE::_SET_CARGO_COMPARTMENT_OPEN") ~= nil then
        pcall(vise.native.call, "VEHICLE::_SET_CARGO_COMPARTMENT_OPEN", "h,b,b,i32->", veh, false, false, -1)
    end
end

-- Sistema de transporte a DOS MANOS (TASK_CARRIABLE de mlm1.c/mlm2.c + fallback al torso)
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

function Cargo.stow_prop_in_trunk(prop: string, veh: string, item: OrderItem, ped: string?, slot_offset_x: number?): boolean
    if not Entity.is_entity_valid(prop) or not Entity.is_entity_valid(veh) then
        return false
    end
    Cargo.release_two_handed_carry(prop, ped)
    pcall(vise.native.call, "TASK::_REMOVE_TASK_CARRIABLE", "h->", prop)
    pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", prop, false, false)
    pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", prop, false)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", prop, true, true)
    pcall(vise.native.call, "ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", prop, false, false, false)

    local compact = Cargo.is_compact_open_vehicle(veh)
    local off_x = slot_offset_x or 0.0
    local px = (if compact then 0.0 else item.trunk_pos[1]) + (if compact then off_x * 0.45 else off_x)
    local py = if compact then -0.55 else item.trunk_pos[2]
    local pz = if compact then 0.35 else item.trunk_pos[3]

    local function do_attach(): boolean
        local ok = pcall(
            vise.native.call,
            "ENTITY::ATTACH_ENTITY_TO_ENTITY",
            "h,h,i32,v3,v3,b,b,b,b,i32->",
            prop, veh, 0, px, py, pz,
            item.trunk_rot[1], item.trunk_rot[2], item.trunk_rot[3],
            false, false, false, false, 2
        )
        local ok_a, is_att = pcall(vise.native.call, "ENTITY::IS_ENTITY_ATTACHED_TO_ENTITY", "h,h->b", prop, veh)
        return ok and ok_a and is_att == true
    end

    if do_attach() then
        return true
    end
    pcall(vise.native.call, "TASK::_REMOVE_TASK_CARRIABLE", "h->", prop)
    pcall(vise.native.call, "ENTITY::DETACH_ENTITY", "h,b,b->", prop, false, false)
    pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", prop, false)
    if do_attach() then
        return true
    end
    vise.log("[food_delivery] stow_prop_in_trunk: attach bloqueado tras reintento (" .. tostring(item.model) .. "); eliminando prop suelto.")
    Entity.delete_object_safe(prop)
    return false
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
    bestStreak: number,
    perfectDeliveries: number,
    totalEarnings: number,
}

Prog.progression = {
    completedDeliveries = 0,
    reputation = 0,
    streak = 0,
    bestStreak = 0,
    perfectDeliveries = 0,
    totalEarnings = 0,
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
            local loaded_best = Prog.load_stored_nonneg_int(CFG.PROGRESSION_KEY_BEST_STREAK)
            Prog.progression.bestStreak = math.max(loaded_best, Prog.progression.streak)
            Prog.progression.perfectDeliveries = Prog.load_stored_nonneg_int(CFG.PROGRESSION_KEY_PERFECT)
            Prog.progression.totalEarnings = Prog.load_stored_nonneg_int(CFG.PROGRESSION_KEY_TOTAL_EARNINGS)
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
        vise.storage.set(CFG.PROGRESSION_KEY_BEST_STREAK, Prog.progression.bestStreak)
        vise.storage.set(CFG.PROGRESSION_KEY_PERFECT, Prog.progression.perfectDeliveries)
        vise.storage.set(CFG.PROGRESSION_KEY_TOTAL_EARNINGS, Prog.progression.totalEarnings)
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

function Prog.get_next_rank(cur_rank: DeliveryRank): DeliveryRank?
    local next_best: DeliveryRank? = nil
    for _, rank in ipairs(Data.DELIVERY_RANKS) do
        if rank.minDeliveries > cur_rank.minDeliveries then
            if next_best == nil or rank.minDeliveries < next_best.minDeliveries then
                next_best = rank
            end
        end
    end
    return next_best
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

-- Escáner dinámico de blips de tiendas en runtime (MISC::_FIND_BLIP_LOCATION + _GET_LOCATION_BLIP_COORDS)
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

    -- 5. Vehículo de reparto (icono gris/blanco nativo siempre visible en minimapa cuando el jugador va a pie)
    local ok_w, st_w = pcall(GameUI.map.style, "food_delivery_work_veh", {
        parent = CFG.BLIP_STYLE_STORE,
        sprite = State.world_mod.SPRITE_VEHICLE_CAR,
        sprite_color = 0xD8DCE2,
        frame_color = 0x3A404A,
        size = 0.90,
    })
    if ok_w and type(st_w) == "number" and st_w ~= 0 then
        Blips.work_veh_style_hash = st_w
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

function Blips.clear_secondary_delivery_blip()
    if Blips.secondary_delivery_blip_id ~= nil then
        local old_id = Blips.secondary_delivery_blip_id
        Blips.secondary_delivery_blip_id = nil
        GameUI.remove_blip(old_id)
        Blips.blips:remove_blip(old_id)
    end
end

function Blips.set_secondary_delivery_blip(dest: MapPoint)
    Blips.clear_secondary_delivery_blip()
    Blips.ensure_custom_blip_styles()
    local id = Blips.create_map_blip(
        dest.x,
        dest.y,
        dest.z,
        Blips.dropoff_style_hash,
        CFG.BLIP_STYLE_STORE,
        CFG.SPRITE_HOUSE,
        CFG.COLOR_YELLOW,
        0.78,
        T("blip_next_delivery")
    )
    if id ~= nil then
        Blips.secondary_delivery_blip_id = id
    end
end

Blips.work_veh_blip_pos = nil
Blips.work_veh_sync_timer = 0.0

function Blips.clear_work_vehicle_blip()
    Blips.work_veh_blip_pos = nil
    if Blips.work_vehicle_blip_id ~= nil then
        local old_id = Blips.work_vehicle_blip_id
        Blips.work_vehicle_blip_id = nil
        -- Nunca registrar ni borrar en `Blips.blips` para que clear_delivery/package/next_pickup jamás lo borren
        GameUI.remove_blip(old_id)
        if vise.native.available() then
            local b = buffer.create(4)
            buffer.writei32(b, 0, old_id)
            pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
        end
    end
end

function Blips.set_work_vehicle_blip(veh: string, _is_scooter: boolean)
    Blips.clear_work_vehicle_blip()
    if not Entity.is_entity_valid(veh) or not vise.native.available() then
        return
    end
    local ok_c, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, false)
    if not ok_c or type(vx) ~= "number" or type(vy) ~= "number" or type(vz) ~= "number" then
        return
    end
    Blips.ensure_custom_blip_styles()
    -- Usa el mismo pipeline `create_map_blip` 100 % verificado en 1.0.2.1 (estilo `food_delivery_work_veh` + BLIP_STYLE_STORE)
    local id = Blips.create_map_blip(
        vx,
        vy,
        vz,
        Blips.work_veh_style_hash,
        CFG.BLIP_STYLE_STORE,
        State.world_mod.SPRITE_VEHICLE_CAR,
        State.world_mod.COLOR_GREY,
        0.90,
        T("blip_work_vehicle")
    )
    if id ~= nil then
        Blips.work_vehicle_blip_id = id
        Blips.work_veh_blip_pos = { vx, vy, vz }
    end
end

-- Mantiene el blip gris del vehículo de trabajo SIEMPRE visible en el minimapa cuando el jugador va a pie,
-- y lo oculta mientras conduce dentro de la propia furgoneta.
function Blips.sync_work_vehicle_blip(veh: any, dt: number)
    if not Entity.is_entity_valid(veh) then
        Blips.clear_work_vehicle_blip()
        return
    end
    local v = veh :: string
    local ped = Entity.get_player_ped()
    local in_work_veh = false
    if ped ~= nil then
        local ok_v, cur_v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
        in_work_veh = ok_v and cur_v == v
    end
    if in_work_veh then
        if Blips.work_vehicle_blip_id ~= nil then
            Blips.clear_work_vehicle_blip()
        end
        return
    end

    Blips.work_veh_sync_timer += dt
    if Blips.work_vehicle_blip_id ~= nil and Blips.work_veh_sync_timer < 0.35 then
        return
    end
    Blips.work_veh_sync_timer = 0.0

    if Blips.work_vehicle_blip_id == nil or not Blips.is_blip_alive(Blips.work_vehicle_blip_id) then
        Blips.set_work_vehicle_blip(v, false)
        return
    end
    local ok_c, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", v, false)
    if ok_c and type(vx) == "number" and type(vy) == "number" and type(vz) == "number" then
        local prev = Blips.work_veh_blip_pos
        if prev == nil or WorldNav.dist2d(prev[1], prev[2], vx, vy) >= 0.5 or math.abs(prev[3] - vz) >= 0.5 then
            pcall(vise.native.call, "MAP::SET_BLIP_COORDS", "i32,v3->b", Blips.work_vehicle_blip_id, vx, vy, vz)
            Blips.work_veh_blip_pos = { vx, vy, vz }
        end
    end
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
    local gx, gy, gz = State.world_mod.resolve_gps_road_point(dest.x, dest.y, dest.z)
    Blips.blips:stop_gps_route(CFG.GPS_SLOT)
    Blips.blips:start_gps_route(CFG.GPS_SLOT, gx, gy, gz, { color = WorldNav.COLORS.YELLOW })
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
    local gx, gy, gz = State.world_mod.resolve_gps_road_point(pt.x, pt.y, pt.z)
    Blips.blips:stop_gps_route(CFG.GPS_SLOT)
    Blips.blips:start_gps_route(CFG.GPS_SLOT, gx, gy, gz, { color = gps_color })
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
State.last_input_device = "pad" -- "pad" | "kb" (detectado automáticamente al usar mando o teclado)
State.pending_pickup_point = nil
State.pending_close_veh = nil
State.pending_close_timer = 0.0
State.pickup_debug_log_timer = 0.0
State.dest_debug_log_timer = 0.0
State.active_dest_ref = nil
State.active_prop_ref = nil
State.active_item_ref = nil
State.active_customer_ped = nil
State.active_route_info = nil -- { stop_index, total_stops, modifier, env_pct, env_key }
State.env_poll_timer = 999.0 -- forzar lectura inmediata al arrancar
State.env_snapshot = { hour = 12, rain_level = 0.0, weather_hash = 0, is_night = false, weather_kind = "clear", bonus_pct = 0.0, bonus_key = "none" }
State.work_vehicle = nil
State.work_vehicle_is_scooter = false
State.work_vehicle_spawn_task = nil
State.work_vehicle_pending_cleanup = false
State.work_vehicle_model = nil
State.shift_fresh_from_idle = false

function Job.tick_environment(dt: number)
    if not CFG.ENABLE_ENV_BONUS then
        Hud.env_bonus_label = nil
        return
    end
    State.env_poll_timer += dt
    if State.env_poll_timer < CFG.ENV_POLL_INTERVAL_S then
        return
    end
    State.env_poll_timer = 0.0
    local snap = State.world_mod.poll_environment(CFG)
    State.env_snapshot = snap
    -- Mantener el mayor bonus ambiental visto durante el pedido activo
    local eff_pct = snap.bonus_pct
    local eff_key = snap.bonus_key
    if State.active_route_info ~= nil and (State.active_route_info.env_pct or 0.0) > eff_pct then
        eff_pct = State.active_route_info.env_pct
        eff_key = State.active_route_info.env_key or eff_key
    elseif State.active_route_info ~= nil and eff_pct > (State.active_route_info.env_pct or 0.0) then
        State.active_route_info.env_pct = eff_pct
        State.active_route_info.env_key = eff_key
    end
    Hud.env_bonus_label = State.world_mod.format_env_badge(T, eff_key, eff_pct)
end

function Job.cleanup_work_vehicle(force_unload: boolean)
    Blips.clear_work_vehicle_blip()
    if State.work_vehicle_spawn_task ~= nil then
        pcall(function()
            State.work_vehicle_spawn_task:release()
        end)
        State.work_vehicle_spawn_task = nil
    end
    local veh = State.work_vehicle
    if veh == nil or not Entity.is_entity_valid(veh) then
        State.work_vehicle = nil
        State.work_vehicle_pending_cleanup = false
        State.work_vehicle_model = nil
        return
    end
    if force_unload then
        State.world_mod.delete_or_release_vehicle(veh, true)
        State.work_vehicle = nil
        State.work_vehicle_pending_cleanup = false
        State.work_vehicle_model = nil
        return
    end
    -- No borrar nunca el vehículo si el jugador está sentado dentro: diferir hasta que baje y se aleje > 12 m
    local ped = Entity.get_player_ped()
    if ped ~= nil then
        local ok_v, cur_v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
        if ok_v and cur_v == veh then
            State.work_vehicle_pending_cleanup = true
            return
        end
    end
    State.world_mod.delete_or_release_vehicle(veh, false)
    State.work_vehicle = nil
    State.work_vehicle_pending_cleanup = false
    State.work_vehicle_model = nil
end

function Job.maybe_spawn_work_vehicle(origin: any, is_double: boolean, is_vip: boolean)
    if not CFG.ENABLE_WORK_VEHICLE or State.work_vehicle_spawn_task ~= nil then
        return
    end
    local ped = Entity.get_player_ped()
    local ok_p, px, py, pz = WorldNav.player_coords()
    if ped == nil or not ok_p or Entity.is_player_in_any_vehicle(ped) then
        return
    end

    -- Si ya existía un vehículo de trabajo previo, comprobar si sigue conducible y cerca (<= 50 m);
    -- si fue destruido o abandonado lejos (> 50 m), limpiarlo y permitir spawnear uno nuevo.
    if State.work_vehicle ~= nil then
        local usable, reason = State.world_mod.is_vehicle_usable_for_delivery(State.work_vehicle)
        local too_far = false
        if usable then
            local ok_wc, wx, wy = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", State.work_vehicle, false)
            if ok_wc and type(wx) == "number" and type(wy) == "number" then
                too_far = WorldNav.dist2d(px, py, wx, wy) > CFG.WORK_VEHICLE_ABANDON_DIST_M
            else
                too_far = true
            end
        end
        if usable and not too_far then
            if Blips.work_vehicle_blip_id == nil then
                Blips.set_work_vehicle_blip(State.work_vehicle, false)
            end
            return
        end
        vise.log(string.format(
            "[food_delivery] Vehículo trabajo previo descartado (usable=%s, reason=%s, too_far=%s); limpiando para spawnear uno nuevo.",
            tostring(usable),
            tostring(reason),
            tostring(too_far)
        ))
        Job.cleanup_work_vehicle(false)
    end

    local ox = if origin ~= nil then origin.x else px
    local oy = if origin ~= nil then origin.y else py
    local has_own, own_v = State.world_mod.has_player_vehicle_nearby(ped, ox, oy, CFG)
    if has_own then
        vise.log(string.format("[food_delivery] Vehículo trabajo omitido: último vehículo apto del jugador ya cerca (%s).", tostring(own_v ~= nil)))
        return
    end
    local model_name, is_scooter = State.world_mod.choose_work_vehicle_model(CFG, Data, is_double, is_vip)
    if Hud.warehouses ~= nil then
        model_name = Hud.warehouses.get_active_vehicle_model() or model_name
    end
    if model_name == nil then
        vise.log("[food_delivery] Vehículo trabajo omitido: ningún modelo de 4 ruedas validado por STREAMING::IS_MODEL_VALID.")
        return
    end
    local ok_spot, sx, sy, sz, hdg, src = State.world_mod.find_parking_spot(origin, Data.CUSTOM_PARKING_COORDS, px, py, pz)
    if not ok_spot then
        vise.log("[food_delivery] Vehículo trabajo omitido: no se halló sitio despejado junto al local (" .. src .. ").")
        return
    end
    local task = ViseHelpers.spawn_vehicle_tracked(model_name, sx, sy, sz + 0.15, hdg, 7.0)
    if task ~= nil then
        State.work_vehicle_spawn_task = task
        State.work_vehicle_is_scooter = is_scooter
        State.work_vehicle_model = model_name
        State.work_vehicle_pending_cleanup = false
        vise.log(string.format(
            "[food_delivery] Vehículo trabajo en cola: model=%s (4_ruedas) en (%.2f, %.2f, %.2f) hdg=%.2f src=%s",
            model_name,
            sx, sy, sz, hdg, src
        ))
    else
        vise.log("[food_delivery] Aviso: ViseHelpers.spawn_vehicle_tracked devolvió nil para model=" .. tostring(model_name))
    end
end

-- Reemplazo manual de furgoneta pedido desde la app Vice Eats (solo a pie si ENABLE_WORK_VEHICLE == true)
function Job.force_spawn_work_vehicle_here()
    if not CFG.ENABLE_WORK_VEHICLE or State.work_vehicle_spawn_task ~= nil then
        return
    end
    local ped = Entity.get_player_ped()
    local ok_p, px, py, pz = WorldNav.player_coords()
    if ped == nil or not ok_p or Entity.is_player_in_any_vehicle(ped) then
        return
    end
    Job.cleanup_work_vehicle(false)
    local model_name = (if Hud.warehouses ~= nil then Hud.warehouses.get_active_vehicle_model() else nil) or State.world_mod.choose_work_vehicle_model(CFG, Data, false, false)
    if model_name == nil then
        return
    end
    local ok_spot, sx, sy, sz, hdg, src = State.world_mod.find_parking_spot(nil, nil, px, py, pz)
    if not ok_spot then
        return
    end
    local task = ViseHelpers.spawn_vehicle_tracked(model_name, sx, sy, sz + 0.15, hdg, 7.0)
    if task ~= nil then
        State.work_vehicle_spawn_task = task
        State.work_vehicle_is_scooter = false
        State.work_vehicle_model = model_name
        State.work_vehicle_pending_cleanup = false
        vise.log(string.format(
            "[food_delivery] Reemplazo furgoneta (Vice Eats): model=%s en (%.2f, %.2f, %.2f) src=%s",
            model_name, sx, sy, sz, src
        ))
    end
end

function Job.tick_work_vehicle(dt: number)
    -- Completar spawn asíncrono del vehículo de reparto
    if State.work_vehicle_spawn_task ~= nil then
        local status, ent = State.work_vehicle_spawn_task:poll(dt)
        if status ~= "pending" then
            State.work_vehicle_spawn_task = nil
            if status == "ready" and ent ~= nil and Entity.is_entity_valid(ent) then
                if State.world_mod.configure_spawned_work_vehicle(ent) then
                    State.work_vehicle = ent
                    Blips.set_work_vehicle_blip(ent, State.work_vehicle_is_scooter)
                    Hud.show_native_toast(T("toast_work_veh_title"), T("toast_work_veh_body"), 4.5)
                    vise.log(string.format("[food_delivery] Vehículo trabajo listo: model=%s blip=%s", tostring(State.work_vehicle_model), tostring(Blips.work_vehicle_blip_id)))
                else
                    State.world_mod.delete_or_release_vehicle(ent, false)
                    State.work_vehicle = nil
                    Blips.clear_work_vehicle_blip()
                end
            else
                vise.log("[food_delivery] Vehículo trabajo terminó con estado: " .. tostring(status))
            end
        end
    end

    -- Mantener/refrescar el blip gris del vehículo de trabajo siempre que el jugador vaya a pie
    if State.work_vehicle ~= nil and not State.work_vehicle_pending_cleanup then
        Blips.sync_work_vehicle_blip(State.work_vehicle, dt)
    end

    -- Limpieza diferida si el jugador seguía sentado dentro al terminar el turno
    if State.work_vehicle_pending_cleanup and State.work_vehicle ~= nil then
        local veh = State.work_vehicle
        if not Entity.is_entity_valid(veh) then
            State.work_vehicle = nil
            State.work_vehicle_pending_cleanup = false
            return
        end
        local ped = Entity.get_player_ped()
        local inside = false
        if ped ~= nil then
            local ok_v, cur_v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
            inside = ok_v and cur_v == veh
        end
        if not inside then
            local ok_p, px, py = WorldNav.player_coords()
            local ok_vc, vx, vy = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, false)
            if not ok_p or not ok_vc or Entity.dist_2d_xy(px, py, vx, vy) > 12.0 then
                State.world_mod.delete_or_release_vehicle(veh, false)
                State.work_vehicle = nil
                State.work_vehicle_pending_cleanup = false
                State.work_vehicle_model = nil
            end
        end
    end
end

function Job.cleanup_all_stop_props(ctx: MissionFlow.FlowContext)
    if ctx.data.stops ~= nil then
        for _, st in ipairs(ctx.data.stops) do
            if st.spawn_task ~= nil then
                pcall(function() st.spawn_task:release() end)
                st.spawn_task = nil
            end
            if st.prop ~= nil then
                Entity.delete_object_safe(st.prop)
                st.prop = nil
            end
        end
    end
    if ctx.data.spawn_task ~= nil then
        pcall(function() ctx.data.spawn_task:release() end)
        ctx.data.spawn_task = nil
    end
    if ctx.data.prop ~= nil then
        Entity.delete_object_safe(ctx.data.prop)
        ctx.data.prop = nil
    end
end


-- ============================================================================
-- Gestión del NPC cliente (`customerPed`): spawn a <= 60 m con RequestModel +
-- HasModelLoaded + VISE::_CREATE_PED_TRACKED, altura Z segura sobre el suelo,
-- espera pacífica mirando al jugador, reacción al entregar y borrado seguro.
-- ============================================================================
-- Declaración adelantada de `job` para que `maybe_spawn_customer_npc` nunca lea `job == nil`
local job: any = nil

require("food_delivery_customer").attach(Customer, {
    CFG = CFG,
    Data = Data,
    State = State,
    Entity = Entity,
    Cargo = Cargo,
    get_job = function() return job end,
})

-- App móvil VICE EATS (Opción A nativa en teléfono de GTA VI + Opción B GameUI.menu / F11)
Hud.app = require("food_delivery_app").create({
    CFG = CFG,
    L10n = L10n,
    Data = Data,
    State = State,
    Hud = Hud,
    Entity = Entity,
    Uniform = Uniform,
    Prog = Prog,
    Blips = Blips,
    Job = Job,
    T = T,
    get_job = function() return job end,
})

Hud.warehouses = require("food_delivery_warehouses").new({
    CFG = CFG,
    L10n = L10n,
    Data = Data,
    State = State,
    Hud = Hud,
    Blips = Blips,
    Prog = Prog,
    Uniform = Uniform,
    Entity = Entity,
    Job = Job,
    T = T,
    get_job = function() return job end,
})

function Cargo.schedule_trunk_close(veh: string)
    State.pending_close_veh = veh
    State.pending_close_timer = CFG.TRUNK_CLOSE_DELAY_S
end

-- Helper de temporizador máximo de entrega: en modo "chill" (o ENABLE_DELIVERY_TIMER = false)
-- no cuenta hacia atrás, no lanza avisos de 60 s / 20 s y nunca expira el pedido.
function Job.tick_delivery_timer(ctx: MissionFlow.FlowContext, dt_s: number): (boolean, number)
    local limit_s: number = ctx.data.time_limit_s or CFG.DELIVERY_MIN_LIMIT_S
    local cur_integrity = if CFG.is_cargo_damage_active()
        then math.clamp(ctx.data.cargo_integrity or 100.0, 0.0, 100.0)
        else 100.0

    if not CFG.is_timer_active() then
        Hud.timer_hud_visible = false
        Hud.timer_hud_total_s = math.max(1, limit_s)
        Hud.timer_hud_remaining_s = limit_s
        Hud.cargo_hud_visible = CFG.is_cargo_damage_active()
        Hud.cargo_hud_integrity = cur_integrity
        Hud.timer_hud_tip_active = false
        return false, limit_s
    end

    ctx.data.route_elapsed_s = (ctx.data.route_elapsed_s or 0.0) + dt_s
    local rem = math.max(0, math.ceil(limit_s - ctx.data.route_elapsed_s))

    Hud.timer_hud_visible = true
    Hud.timer_hud_total_s = math.max(1, limit_s)
    Hud.timer_hud_remaining_s = rem
    Hud.cargo_hud_visible = CFG.is_cargo_damage_active()
    Hud.cargo_hud_integrity = cur_integrity
    Hud.timer_hud_tip_active = (ctx.data.route_elapsed_s <= (limit_s * CFG.TIP_TIME_RATIO))
        and (not CFG.is_cargo_damage_active() or cur_integrity >= 50.0)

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

-- Detección de impactos reales del vehículo (solo durante `drive_to_drop`, mientras la carga va en el vehículo).
-- Combina:
--   1) Daño real en carrocería o motor (GTA VI 1.0.2.1 devuelve salud normalizada 0..1 -> convertida a 0..1000)
--   2) Colisión confirmada por el motor (`HAS_ENTITY_COLLIDED_WITH_ANYTHING`) + variación vectorial/velocidad
--   3) Impulso vectorial brusco |Δv| >= 3.2 m/s con desaceleración >= 42 m/s² (>4.2 G; descarta frenadas fuertes)
function Cargo.tick_cargo_damage(ctx: MissionFlow.FlowContext, dt_s: number): boolean
    if not CFG.is_cargo_damage_active() then
        return false
    end

    local t_cd: number = ctx.data.cargo_toast_cooldown or 0.0
    if t_cd > 0.0 then
        ctx.data.cargo_toast_cooldown = math.max(0.0, t_cd - dt_s)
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
        ctx.data.cargo_last_veh = nil
        ctx.data.cargo_last_vel = nil
        ctx.data.cargo_last_speed = nil
        ctx.data.cargo_last_body_hp = nil
        ctx.data.cargo_last_engine_hp = nil
        return false
    end

    -- Si cambió el handle del vehículo (p. ej. al subir al coche), reiniciar línea base sin disparar falso golpe
    if ctx.data.cargo_last_veh ~= veh then
        ctx.data.cargo_last_veh = veh
        ctx.data.cargo_last_vel = nil
        ctx.data.cargo_last_speed = nil
        ctx.data.cargo_last_body_hp = nil
        ctx.data.cargo_last_engine_hp = nil
    end

    local ok_vel, vx, vy, vz = ViseHelpers.entity_velocity(veh)
    local ok_s, speed_val = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
    local ok_b, body_hp_raw = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_BODY_HEALTH", "h->f32", veh)
    local ok_e, eng_hp_raw = ViseHelpers.get_vehicle_engine_health(veh)
    local ok_c, collided_val = pcall(vise.native.call, "ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", "h->b", veh)

    local cur_vel: { number }? = if ok_vel then { vx, vy, vz } else nil
    local cur_speed: number? = if ok_s and type(speed_val) == "number" then speed_val else nil
    -- GTA VI 1.0.2.1 devuelve salud de carrocería y motor normalizada en [0.0 .. 1.0];
    -- escalamos a [0 .. 1000] para que los umbrales (0.8, 1.5, 5, 22) funcionen con precisión de milésimas.
    local cur_body_hp: number? = nil
    if ok_b and type(body_hp_raw) == "number" then
        cur_body_hp = if body_hp_raw <= 1.5 then body_hp_raw * 1000.0 else body_hp_raw
    end
    local cur_engine_hp: number? = nil
    if ok_e and type(eng_hp_raw) == "number" then
        cur_engine_hp = if eng_hp_raw <= 1.5 then eng_hp_raw * 1000.0 else eng_hp_raw
    end
    local collided = ok_c and collided_val == true

    if cur_vel == nil and cur_speed == nil and cur_body_hp == nil and cur_engine_hp == nil then
        return false
    end

    local prev_vel: { number }? = ctx.data.cargo_last_vel
    local prev_speed: number? = ctx.data.cargo_last_speed
    local prev_body_hp: number? = ctx.data.cargo_last_body_hp
    local prev_engine_hp: number? = ctx.data.cargo_last_engine_hp

    ctx.data.cargo_last_vel = cur_vel
    ctx.data.cargo_last_speed = cur_speed
    ctx.data.cargo_last_body_hp = cur_body_hp
    ctx.data.cargo_last_engine_hp = cur_engine_hp

    -- Primer muestreo: establecer línea base sin restar integridad
    if prev_vel == nil and prev_speed == nil and prev_body_hp == nil and prev_engine_hp == nil then
        return false
    end
    if (ctx.data.cargo_impact_cooldown or 0.0) > 0.0 then
        return false
    end

    local speed_drop = if prev_speed ~= nil and cur_speed ~= nil then math.max(0.0, prev_speed - cur_speed) else 0.0
    local delta_v = speed_drop
    if prev_vel ~= nil and cur_vel ~= nil then
        local dvx = cur_vel[1] - prev_vel[1]
        local dvy = cur_vel[2] - prev_vel[2]
        local dvz = cur_vel[3] - prev_vel[3]
        delta_v = math.sqrt(dvx * dvx + dvy * dvy + dvz * dvz)
    end
    local decel_mps2 = delta_v / math.max(dt_s, 0.016)

    local body_drop = if prev_body_hp ~= nil and cur_body_hp ~= nil then math.max(0.0, prev_body_hp - cur_body_hp) else 0.0
    local engine_drop = if prev_engine_hp ~= nil and cur_engine_hp ~= nil then math.max(0.0, prev_engine_hp - cur_engine_hp) else 0.0

    -- 3 disparadores reales sin falsos positivos al frenar:
    --   1) Daño real en carrocería (>= 0.8 / 1000) o motor (>= 1.5 / 1000)
    --   2) Colisión confirmada por el motor + cambio de movimiento o roce (incluye golpes laterales o parado)
    --   3) Cambio vectorial seco >= 3.2 m/s con desaceleración >= 42 m/s² (>4.2G; frenar fuerte solo da ~9–12 m/s²)
    local trigger_damage = (body_drop >= CFG.CARGO_BODY_HEALTH_DROP_MIN)
        or (engine_drop >= CFG.CARGO_ENGINE_HEALTH_DROP_MIN)
    local trigger_collided = collided and (
        delta_v >= CFG.CARGO_DELTA_VEL_COLLIDED_MIN
        or speed_drop >= CFG.CARGO_DELTA_SPEED_MIN_MPS
        or body_drop >= 0.25
        or ((prev_speed or 0.0) <= 0.8 and delta_v >= 1.5)
    )
    local trigger_harsh_impulse = (delta_v >= CFG.CARGO_DELTA_VEL_NO_COLL_MIN)
        and (decel_mps2 >= CFG.CARGO_DECEL_NO_COLL_MIN)

    if not trigger_damage and not trigger_collided and not trigger_harsh_impulse then
        return false
    end

    -- Curva de daño escalonada por severidad real:
    --   Roce / golpe leve (body_drop < 5 y delta_v < 2.8)    -> 2% – 6%
    --   Golpe medio (body_drop 5..22 o delta_v 2.8..7.0)     -> 7% – 15%
    --   Choque grave (body_drop > 22 o delta_v > 7.0)        -> 16% – 28%
    local max_hp_drop = math.max(body_drop, engine_drop)
    local damage: number
    if max_hp_drop > 22.0 or delta_v > 7.0 then
        local t = math.clamp(math.max((max_hp_drop - 22.0) / 80.0, (delta_v - 7.0) / 9.0), 0.0, 1.0)
        damage = 16.0 + t * (CFG.CARGO_DAMAGE_MAX_PCT - 16.0)
    elseif max_hp_drop >= 5.0 or delta_v >= 2.8 then
        local t = math.clamp(math.max((max_hp_drop - 5.0) / 17.0, (delta_v - 2.8) / 4.2), 0.0, 1.0)
        damage = 7.0 + t * (15.0 - 7.0)
    else
        local t = math.clamp(math.max(max_hp_drop / 5.0, delta_v / 2.8), 0.0, 1.0)
        damage = CFG.CARGO_DAMAGE_MIN_PCT + t * (6.0 - CFG.CARGO_DAMAGE_MIN_PCT)
    end

    local item: OrderItem? = ctx.data.item
    local is_beer = item ~= nil and item.carryStyle == "beer"
    damage = State.world_mod.apply_rank_damage_perks(damage, is_beer, CFG, Prog.get_current_rank().id, if Hud.warehouses ~= nil then Hud.warehouses.get_active_vehicle_armor_mult() else 1.0)

    local old_integrity: number = ctx.data.cargo_integrity or 100.0
    local new_integrity = math.clamp(old_integrity - damage, 0.0, 100.0)
    ctx.data.cargo_integrity = new_integrity
    Hud.cargo_hud_integrity = new_integrity
    ctx.data.cargo_impact_cooldown = CFG.CARGO_IMPACT_COOLDOWN_S

    -- Destello ámbar/rojo + delta inline `-XX%` en la barra ORDER del HUD
    Hud.cargo_hit_flash_timer = CFG.CARGO_FLASH_DURATION_S
    Hud.cargo_hit_last_delta = -math.max(1, math.floor(damage + 0.5))
    Hud.cargo_hit_is_heavy = (damage >= 14.0) or (new_integrity < 35.0)

    vise.log(string.format(
        "[food_delivery] Impacto en carga: -%.1f%% (%.1f%% -> %.1f%%) | dv=%.2f m/s (%.1f m/s²) | speed_drop=%.2f | body_drop=%.2f | eng_drop=%.2f | collided=%s | fragile_beer=%s",
        damage,
        old_integrity,
        new_integrity,
        delta_v,
        decel_mps2,
        speed_drop,
        body_drop,
        engine_drop,
        tostring(collided),
        tostring(is_beer)
    ))

    if new_integrity <= 0.0 then
        Hud.clear_timer_hud()
        ctx:fail(T("toast_cargo_ruined_reason"))
        return true
    end

    -- Actualización silenciosa del % de integridad en `Hud.cargo_hud_integrity` y el subtítulo nativo `VISE::_SHOW_OBJECTIVE`
    -- (sin banners inferiores ni `GameUI.notice` / `VISE::_SHOW_HINT` que tapen la pantalla al conducir).
    Hud.update_state_objective(ctx, "drive_to_drop")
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
    modifier_bonus: number?,
    env_bonus: number?,
    modifier: string?,
    rank_bonus: number,
    streak_bonus: number,
    xp_gain: number,
    cargo_integrity: number,
    is_vip: boolean,
    paid_ok: boolean,
    bank_paid: number,
    wallet_paid: number,
    keep_route_hud: boolean?,
})
    local total = summary.total
    local base_pay = summary.base_pay
    local tip = summary.tip
    local mod_bonus = summary.modifier_bonus or 0
    local env_bonus = summary.env_bonus or 0
    local mod_name = summary.modifier or "none"
    local rank_bonus = summary.rank_bonus
    local streak_bonus = summary.streak_bonus
    local xp_gain = summary.xp_gain
    local is_vip = summary.is_vip
    local paid_ok = summary.paid_ok
    local bank_paid = summary.bank_paid
    local wallet_paid = summary.wallet_paid

    State.shift_deliveries += 1
    State.shift_earnings += total
    if not summary.keep_route_hud then
        Hud.clear_timer_hud()
    end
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
        Prog.progression.bestStreak = math.max(Prog.progression.bestStreak, Prog.progression.streak)
        if summary.cargo_integrity >= 99.9 then
            Prog.progression.perfectDeliveries += 1
        end
        Prog.progression.totalEarnings += total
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
            "[food_delivery] Entrega #%d completada (total=%d): +$%d [base=$%d, propina=$%d, mod=%s/$%d, env=$%d, rango=$%d, racha=$%d | integridad=%.0f%% | bank=$%d, wallet=$%d] | +%d XP (rep=%d) | rango=%s | racha=%d (%s)",
            State.shift_deliveries,
            Prog.progression.completedDeliveries,
            total,
            base_pay,
            tip,
            mod_name,
            mod_bonus,
            env_bonus,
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
        if summary.cargo_integrity >= 99.9 then
            Prog.progression.perfectDeliveries += 1
        end
        Prog.progression.totalEarnings += total
        Prog.save_progression()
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
        Hud.clear_shift_hint()
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_secondary_delivery_blip()
        Blips.clear_next_pickup_blip()
        State.active_route_info = nil
        Customer.delete_customer_ped_safe(State.active_customer_ped)
        Customer.cast:cleanup("release")
        Job.cleanup_work_vehicle(false)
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
        Hud.clear_shift_hint()
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_secondary_delivery_blip()
        Blips.clear_next_pickup_blip()
        State.active_route_info = nil
        Customer.delete_customer_ped_safe(State.active_customer_ped)
        Customer.cast:cleanup("delete")
        Job.cleanup_work_vehicle(false)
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
        Hud.clear_shift_hint()
        Hud.clear_all_prompts()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_secondary_delivery_blip()
        Blips.clear_next_pickup_blip()
        State.active_route_info = nil
        Customer.delete_customer_ped_safe(State.active_customer_ped)
        Customer.cast:cleanup("delete")
        Job.cleanup_work_vehicle(false)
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

-- Estado 1 (PICKUP_PACKAGE): Spawnear 1 o 2 paquetes físicos en mostrador y recoger de uno en uno
job:state("PICKUP_PACKAGE", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        Hud.clear_shift_hint()
        Blips.hide_pickup_blips()
        Blips.clear_package_blip()
        Blips.clear_next_pickup_blip()

        -- Modo reentrada (recoger paquete 2/2 de una ruta doble sin reiniciar temporizador ni destinos)
        if ctx.data.pickup_reentry == true and ctx.data.stops ~= nil then
            ctx.data.pickup_reentry = false
            local p_idx: number = ctx.data.pickup_idx or 2
            local st = ctx.data.stops[p_idx]
            if st ~= nil then
                ctx.data.item = st.item
                ctx.data.prop = st.prop
                ctx.data.pkg_x = st.pkg_x
                ctx.data.pkg_y = st.pkg_y
                ctx.data.pkg_z = st.pkg_z
                State.active_item_ref = st.item
                State.active_prop_ref = st.prop
                Hud.route_step_label = string.format("%d/%d", p_idx, #ctx.data.stops)
                Blips.set_package_blip(st.pkg_x, st.pkg_y, st.pkg_z, ctx.data.is_restaurant == true)
                Hud.update_state_objective(ctx, "PICKUP_PACKAGE")
                return
            end
        end

        State.order_generation += 1
        Blips.clear_delivery_blip()
        Blips.clear_secondary_delivery_blip()
        Hud.clear_timer_hud()
        Cargo.request_box_carriable_config()

        if not ctx.data.cleanup_registered then
            ctx.data.cleanup_registered = true
            ctx:track_cleanup(function()
                State.order_generation += 1
                Hud.clear_timer_hud()
                Hud.clear_shift_hint()
                Hud.clear_all_prompts()
                Blips.clear_package_blip()
                Blips.clear_delivery_blip()
                Blips.clear_secondary_delivery_blip()
                Blips.clear_next_pickup_blip()
                State.active_dest_ref = nil
                State.active_prop_ref = nil
                State.active_item_ref = nil
                State.active_route_info = nil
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
                Job.cleanup_all_stop_props(ctx)
            end)
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            ctx:fail(T("toast_coords_err"))
            return
        end

        local app_offer = State.pending_app_offer
        State.pending_app_offer = nil
        local origin = (if app_offer ~= nil then app_offer.store else nil) or State.pending_pickup_point
        State.pending_pickup_point = nil
        local origin_kind = if origin ~= nil then origin.kind else nil
        local is_restaurant = origin_kind == "burger" or origin_kind == "restaurant"
        local cur_rank = Prog.get_current_rank()

        local item1 = if app_offer ~= nil and app_offer.item1 ~= nil then app_offer.item1 else Prog.pick_random_order(origin_kind, cur_rank)
        local is_vip_order = CFG.ENABLE_PROGRESSION and item1.vip_only == true
        local origin_x = if origin ~= nil then origin.x else px
        local origin_y = if origin ~= nil then origin.y else py
        local origin_id = if origin ~= nil then origin.id else nil
        local dest1: any
        local dest_info: any = nil
        if app_offer ~= nil and app_offer.dest1 ~= nil then
            dest1 = app_offer.dest1
            Prog.record_recent_delivery_id(dest1.id)
        else
            dest1, dest_info = Prog.pick_delivery_destination(origin_x, origin_y, origin_id, cur_rank, is_vip_order)
        end
        local dest1_name = L10n.get_dropoff_display_name(dest1)
        local is_vip = is_vip_order or (CFG.ENABLE_PROGRESSION and dest1.vip_only == true)

        -- Comprobar si toca pedido doble (solo rangos express y vip; respeta oferta aceptada desde Vice Eats)
        local is_double = false
        local pkg_x, pkg_y, pkg_z, pkg_spawn_source, staff_ped, target_int = Customer.resolve_package_spawn_coords(origin, ped, px, py, pz)
        ctx.data.origin_store = origin
        ctx.data.staff_ped = staff_ped
        ctx.data.pickup_interior_id = if target_int ~= 0 then target_int else Customer.get_entity_interior(ped)
        ctx.data.pickup_player_z = pz

        -- Capturar bonus ambiental actual (noche/clima) y construir paradas (1 normal, 2 doble o 3 catering VIP)
        local env_snap = State.world_mod.poll_environment(CFG)
        State.env_snapshot = env_snap
        State.env_poll_timer = 0.0

        local stops, time_limit_s, is_double, is_catering = State.world_mod.build_route_stops({
            cfg = CFG,
            data = Data,
            l10n = L10n,
            prog = Prog,
            customer = Customer,
            ped = ped,
            pz = pz,
            origin_id = origin_id,
            origin_kind = origin_kind,
            origin_x = origin_x,
            origin_y = origin_y,
            dest1 = dest1,
            item1 = item1,
            is_vip = is_vip,
            cur_rank = cur_rank,
            app_offer = app_offer,
            env_snap = env_snap,
            pkg_x = pkg_x,
            pkg_y = pkg_y,
            pkg_z = pkg_z,
        })
        local first_stop = stops[1]
        local dist_m = WorldNav.dist2d(origin_x, origin_y, first_stop.dest.x, first_stop.dest.y)
        local dist_km = dist_m / 1000.0

        ctx.data.origin = origin
        ctx.data.is_restaurant = is_restaurant
        ctx.data.is_vip = first_stop.is_vip == true
        ctx.data.is_catering = is_catering
        ctx.data.reroute_triggered = false
        ctx.data.reroute_checked = false
        ctx.data.order_rank_name = L10n.get_rank_name(cur_rank)
        ctx.data.stops = stops
        ctx.data.pickup_idx = 1
        ctx.data.stop_index = 1
        ctx.data.pickup_reentry = false
        ctx.data.route_base_pay_sum = 0
        ctx.data.item = first_stop.item
        ctx.data.dest = first_stop.dest
        ctx.data.modifier = first_stop.modifier
        ctx.data.base_pay = first_stop.base_pay
        ctx.data.dest_ground_snapped = false
        ctx.data.customer_spawn_started = false
        ctx.data.customer_spawn = nil
        ctx.data.customerPed = nil
        ctx.data.customer_speech_played = false
        ctx.data.curbside_wait_elapsed = 0.0
        ctx.data.curbside_fallback_done = false
        ctx.data.curbside_reissue_timer = 0.0
        ctx.data.delivery_tier = "normal"
        ctx.data.time_limit_s = time_limit_s
        ctx.data.route_elapsed_s = 0.0
        ctx.data.warned_60s = false
        ctx.data.warned_20s = false
        ctx.data.no_veh_hinted = false
        ctx.data.cargo_integrity = 100.0
        ctx.data.cargo_impact_cooldown = 0.0
        ctx.data.cargo_last_veh = nil
        ctx.data.cargo_last_vel = nil
        ctx.data.cargo_last_speed = nil
        ctx.data.cargo_last_body_hp = nil
        ctx.data.cargo_last_engine_hp = nil
        ctx.data.cargo_warned_70 = false
        ctx.data.cargo_warned_35 = false
        ctx.data.cargo_warned_10 = false
        ctx.data.prop = nil
        ctx.data.vehicle = nil
        ctx.data.pkg_x = first_stop.pkg_x
        ctx.data.pkg_y = first_stop.pkg_y
        ctx.data.pkg_z = first_stop.pkg_z
        ctx.data.pkg_spawn_source = pkg_spawn_source

        State.active_dest_ref = first_stop.dest
        State.active_item_ref = first_stop.item
        State.active_prop_ref = nil
        State.active_route_info = {
            stop_index = 1,
            total_stops = #stops,
            modifier = first_stop.modifier,
            env_pct = env_snap.bonus_pct,
            env_key = env_snap.bonus_key,
        }

        Hud.timer_hud_visible = true
        Hud.timer_hud_total_s = math.max(1, time_limit_s)
        Hud.timer_hud_remaining_s = time_limit_s
        Hud.timer_hud_tip_active = true
        Hud.cargo_hud_visible = CFG.ENABLE_CARGO_DAMAGE
        Hud.cargo_hud_integrity = 100.0
        Hud.order_is_vip = is_vip
        Hud.route_step_label = if #stops > 1 then string.format("1/%d", #stops) else nil
        Hud.order_modifier = first_stop.modifier
        Hud.env_bonus_label = State.world_mod.format_env_badge(T, env_snap.bonus_key, env_snap.bonus_pct)

        -- Spawnear ambos props físicos sobre el mostrador (el 2.º desplazado 0.50 m lateralmente)
        for idx, st in ipairs(stops) do
            local req_id = ViseHelpers.create_object_tracked(st.item.model, st.pkg_x, st.pkg_y, st.pkg_z + 0.05, true)
            if req_id > 0 then
                st.spawn_task = ViseHelpers.new_tracked_spawn(req_id, 6.0)
            else
                vise.log(string.format("[food_delivery] Aviso: no se pudo encolar prop #%d '%s'", idx, st.item.model))
            end
        end

        -- Vehículo de reparto de 4 ruedas al iniciar turno o al llegar a pie sin coche apto cerca
        State.shift_fresh_from_idle = false
        Job.maybe_spawn_work_vehicle(origin, is_double, is_vip)

        Blips.set_package_blip(first_stop.pkg_x, first_stop.pkg_y, first_stop.pkg_z, is_restaurant)
        Hud.update_state_objective(ctx, "PICKUP_PACKAGE")
        ctx:guard_player_death(true, T("toast_incapacitated"), 1500)

        local store_title = if origin ~= nil then origin.name else "la tienda"
        vise.log(string.format(
            "[food_delivery] PICKUP_PACKAGE en %s | rango=%s | stops=%d | mod=%s | env=%s(+%.0f%%) | vip=%s | prop1=%s | dest1='%s' | origen_paquete=%s",
            store_title,
            L10n.get_rank_name(cur_rank),
            #stops,
            tostring(first_stop.modifier or "none"),
            env_snap.bonus_key,
            env_snap.bonus_pct * 100.0,
            tostring(is_vip),
            first_stop.item.model,
            first_stop.dest.name,
            pkg_spawn_source
        ))
        if dest_info ~= nil then
            vise.log(string.format(
                "[food_delivery] DESTINO EDIFICIO | rango=%s | dist_real=%.0f m (%.2f km) | zona=%s | '%s'",
                dest_info.rank_name,
                dest_info.real_dist,
                dest_info.real_dist / 1000.0,
                dest_info.zone,
                dest1_name
            ))
        end

        if is_catering and #stops >= 3 then
            local body_cat = if CFG.is_timer_active()
                then T("toast_catering_order_body", stops[1].dest.name, stops[2].dest.name, stops[3].dest.name, Hud.format_mmss(time_limit_s))
                else T("toast_catering_order_body_chill", stops[1].dest.name, stops[2].dest.name, stops[3].dest.name)
            Hud.show_native_toast(T("toast_catering_order_title"), body_cat, 6.5)
        elseif is_double then
            local body_dbl = if CFG.is_timer_active()
                then T("toast_double_order_body", stops[1].dest.name, stops[2].dest.name, Hud.format_mmss(time_limit_s))
                else T("toast_double_order_body_chill", stops[1].dest.name, stops[2].dest.name)
            Hud.show_native_toast(T("toast_double_order_title"), body_dbl, 6.0)
        else
            local body_sgl = if CFG.is_timer_active()
                then T("toast_new_order_body", dist_km, Hud.format_mmss(time_limit_s), L10n.get_order_label(first_stop.item), first_stop.dest.name)
                else T("toast_new_order_body_chill", dist_km, L10n.get_order_label(first_stop.item), first_stop.dest.name)
            Hud.show_native_toast(if is_vip then T("toast_new_order_vip") else T("toast_new_order"), body_sgl, 5.5)
        end

        if first_stop.modifier == "silent" then
            Hud.show_help_hint(T("toast_mod_silent_title"), T("toast_mod_silent_body"), 5.0)
        elseif first_stop.modifier == "urgent" then
            Hud.show_help_hint(T("toast_mod_urgent_title"), T("toast_mod_urgent_body"), 5.0)
        elseif first_stop.modifier == "curbside" then
            Hud.show_help_hint(T("toast_mod_curbside_title"), T("toast_mod_curbside_body"), 5.0)
        end
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local expired = Job.tick_delivery_timer(ctx, dt_s)
        if expired then
            return
        end

        -- Completar spawn asíncrono de todos los props en mostrador (1 o 2)
        local p_idx: number = ctx.data.pickup_idx or 1
        if ctx.data.stops ~= nil then
            for idx, st in ipairs(ctx.data.stops) do
                if st.spawn_task ~= nil then
                    local status, ent = st.spawn_task:poll(dt_s)
                    if status ~= "pending" then
                        st.spawn_task = nil
                        if status == "ready" and ent ~= nil and Entity.is_entity_valid(ent) then
                            st.prop = ent
                            st.pkg_x, st.pkg_y, st.pkg_z = Customer.anchor_counter_prop(
                                ent,
                                st.pkg_x,
                                st.pkg_y,
                                st.pkg_z,
                                ctx.data.pickup_interior_id or 0,
                                ctx.data.pickup_player_z or st.pkg_z
                            )
                            if idx == p_idx then
                                ctx.data.prop = ent
                                State.active_prop_ref = ent
                                ctx.data.pkg_x, ctx.data.pkg_y, ctx.data.pkg_z = st.pkg_x, st.pkg_y, st.pkg_z
                                Blips.set_package_blip(st.pkg_x, st.pkg_y, st.pkg_z, ctx.data.is_restaurant == true)
                            end
                        else
                            vise.log(string.format("[food_delivery] Prop #%d en mostrador terminó con estado: %s", idx, tostring(status)))
                        end
                    end
                end
            end
        end
        if ctx.data.stops ~= nil and ctx.data.stops[p_idx] ~= nil and ctx.data.stops[p_idx].spawn_task ~= nil then
            return
        end

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            Hud.hide_context_prompt()
            return
        end

        -- Si PICKUP_PACKAGE arrancó fuera (`pickup_interior_id == 0`), reubicar prop y blip al entrar al local
        Customer.maybe_relocate_packages_on_interior_enter(ctx, ped, px, py, pz, Blips)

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

        local near_pkg, ptx, pty, ptz = Customer.is_near_package_or_staff(
            px,
            py,
            pkg_x,
            pkg_y,
            pkg_z,
            ctx.data.staff_ped,
            CFG.PACKAGE_PICKUP_RADIUS_M
        )
        if near_pkg and not Entity.is_player_in_any_vehicle(ped) then
            if Hud.update_context_prompt(T("prompt_pickup"), ptx, pty, ptz + 0.55) then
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

-- Función única al guardar un paquete en el maletero (usada tanto por el guardado nativo carriable como por el prompt).
-- Garantiza que en pedidos dobles NUNCA se salte el paquete 2/2 antes de pasar a `drive_to_drop`.
function Job.on_package_stowed(ctx: MissionFlow.FlowContext, veh: string?, compact: boolean)
    if veh ~= nil and Entity.is_entity_valid(veh) then
        ctx.data.vehicle = veh
    end
    local p_idx: number = ctx.data.pickup_idx or 1
    local total_stops: number = if ctx.data.stops ~= nil then #ctx.data.stops else 1
    if ctx.data.stops ~= nil and ctx.data.stops[p_idx] ~= nil then
        ctx.data.stops[p_idx].stowed = true
        ctx.data.stops[p_idx].prop = ctx.data.prop
    end

    -- En rutas dobles: mientras falte algún paquete por cargar, volver SIEMPRE a PICKUP_PACKAGE
    if ctx.data.stops ~= nil and p_idx < total_stops then
        vise.log(string.format("[food_delivery] on_package_stowed: %d/%d guardado en veh=%s (compact=%s) -> PICKUP_PACKAGE", p_idx, total_stops, Entity.format_handle_hex(ctx.data.vehicle), tostring(compact)))
        ctx.data.pickup_idx = p_idx + 1
        ctx.data.pickup_reentry = true
        Hud.show_native_toast(T("toast_double_pickup_next_title"), T("toast_double_pickup_next_body"), 4.5)
        ctx:transition("PICKUP_PACKAGE")
        return
    end

    -- Todos los paquetes cargados (1/1 o 2/2): activar parada 1 y salir hacia la entrega
    vise.log(string.format("[food_delivery] on_package_stowed: %d/%d guardado en veh=%s (compact=%s) -> drive_to_drop", p_idx, total_stops, Entity.format_handle_hex(ctx.data.vehicle), tostring(compact)))
    if ctx.data.stops ~= nil and ctx.data.stops[1] ~= nil then
        local st1 = ctx.data.stops[1]
        ctx.data.stop_index = 1
        ctx.data.dest = st1.dest
        ctx.data.item = st1.item
        ctx.data.prop = st1.prop
        ctx.data.base_pay = st1.base_pay
        ctx.data.modifier = st1.modifier
        ctx.data.is_vip = st1.is_vip == true
        ctx.data.cargo_integrity = st1.integrity or 100.0
        State.active_dest_ref = st1.dest
        State.active_item_ref = st1.item
        State.active_prop_ref = st1.prop
        Hud.route_step_label = if total_stops > 1 then string.format("1/%d", total_stops) else nil
        Hud.order_modifier = st1.modifier
    end
    if total_stops > 1 then
        Hud.show_native_toast(T("toast_double_all_loaded_title"), T("toast_double_all_loaded_body"), 4.5)
    elseif not compact then
        Hud.show_native_toast(T("toast_trunk_loaded_title"), T("toast_trunk_loaded_body"), 4.5)
    else
        Hud.show_native_toast(T("toast_bike_loaded_title"), T("toast_bike_loaded_body"), 4.5)
    end
    ctx:transition("drive_to_drop")
end

-- Estado 2: Acercarse al maletero del vehículo cargando a dos manos y guardar el paquete
job:state("load_trunk", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        ctx.data.carry_verify_timer = 0.0
        ctx.data.carry_fallback_done = false
        ctx.data.load_trunk_diag_logged = false
        ctx.data.load_trunk_diag_timer = 0.0
        vise.log(string.format("[food_delivery] Entrando en load_trunk (paquete %d/%d)", ctx.data.pickup_idx or 1, if ctx.data.stops ~= nil then #ctx.data.stops else 1))
        Hud.update_state_objective(ctx, "load_trunk")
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

        local in_veh_now = Entity.is_player_in_any_vehicle(ped)

        -- Respaldo automático de seguridad: si el jugador sube directamente al vehículo con el paquete en mano,
        -- guardarlo automáticamente en el vehículo y arrancar el GPS para no quedarse atascado jamás.
        if in_veh_now then
            local ok_cv, cur_v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, true)
            local stow_v: string? = if ok_cv and Entity.is_entity_valid(cur_v) then (cur_v :: string) else ctx.data.vehicle
            if stow_v ~= nil and Entity.is_entity_valid(stow_v) then
                Hud.hide_context_prompt()
                local p_idx: number = ctx.data.pickup_idx or 1
                local total_stops: number = if ctx.data.stops ~= nil then #ctx.data.stops else 1
                local slot_off = if total_stops >= 3 then (p_idx - 2) * 0.22 elseif total_stops == 2 then (if p_idx == 1 then -0.22 else 0.22) else 0.0
                if ctx.data.prop ~= nil then
                    Cargo.stow_prop_in_trunk(ctx.data.prop, stow_v, ctx.data.item, ped, slot_off)
                else
                    Cargo.set_carrying_ped_restrictions(ped, false)
                end
                local compact = Cargo.is_compact_open_vehicle(stow_v)
                vise.log(string.format("[food_delivery] load_trunk: respaldo auto-stow al subir al vehículo %s (compact=%s)", Entity.format_handle_hex(stow_v), tostring(compact)))
                Job.on_package_stowed(ctx, stow_v, compact)
                return
            end
        else
            -- Restringir armas y sprint mientras lleva el paquete a dos manos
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

        -- Si el prop se guardó de forma nativa en un vehículo (sistema carriable): pasar por la MISMA lógica 1/2 -> 2/2
        if ctx.data.prop ~= nil and Cargo.is_prop_stowed_in_vehicle(ctx.data.prop) then
            Hud.hide_context_prompt()
            Cargo.set_carrying_ped_restrictions(ped, false)
            local stowed_veh: string? = ctx.data.vehicle
            local ok_att, attached_veh = pcall(vise.native.call, "ENTITY::GET_ENTITY_ATTACHED_TO", "h->h", ctx.data.prop)
            if ok_att and Entity.is_entity_valid(attached_veh) then
                stowed_veh = attached_veh
            end
            local is_comp = stowed_veh ~= nil and Cargo.is_compact_open_vehicle(stowed_veh)
            Job.on_package_stowed(ctx, stowed_veh, is_comp)
            return
        end

        ctx.data.load_trunk_diag_timer = (ctx.data.load_trunk_diag_timer or 0.0) + dt_s
        local want_diag = (not ctx.data.load_trunk_diag_logged) or (CFG.DEBUG_LOGS and ctx.data.load_trunk_diag_timer >= 2.0)

        local veh = Cargo.find_delivery_vehicle(ped, px, py, pz)
        if veh == nil then
            Hud.hide_context_prompt()
            if want_diag then
                ctx.data.load_trunk_diag_logged = true
                ctx.data.load_trunk_diag_timer = 0.0
                vise.log(string.format("[food_delivery] load_trunk diag: veh=nil (work_veh_valid=%s, sin vehículo apto en radio)", tostring(Entity.is_entity_valid(State.work_vehicle))))
            end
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
            if want_diag then
                ctx.data.load_trunk_diag_logged = true
                ctx.data.load_trunk_diag_timer = 0.0
                vise.log(string.format("[food_delivery] load_trunk diag: veh=%s get_trunk_world_pos fallo", Entity.format_handle_hex(veh)))
            end
            return
        end

        local dist_trunk_2d = WorldNav.dist2d(px, py, tx, ty)
        local dz_trunk = math.abs(pz - tz)
        local in_range = (dist_trunk_2d <= 3.5) and (dz_trunk <= 2.5)
        if want_diag then
            ctx.data.load_trunk_diag_logged = true
            ctx.data.load_trunk_diag_timer = 0.0
            vise.log(string.format(
                "[food_delivery] load_trunk diag: veh=%s dist2D=%.2f m (<=3.5) dz=%.2f m (<=2.5) prompt=%s",
                Entity.format_handle_hex(veh),
                dist_trunk_2d,
                dz_trunk,
                tostring(in_range)
            ))
        end

        if in_range and not in_veh_now then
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
                local p_idx: number = ctx.data.pickup_idx or 1
                local total_stops: number = if ctx.data.stops ~= nil then #ctx.data.stops else 1
                local slot_off = if total_stops >= 3 then (p_idx - 2) * 0.22 elseif total_stops == 2 then (if p_idx == 1 then -0.22 else 0.22) else 0.0
                if ctx.data.prop ~= nil then
                    Cargo.stow_prop_in_trunk(ctx.data.prop, veh, ctx.data.item, ped, slot_off)
                else
                    Cargo.set_carrying_ped_restrictions(ped, false)
                end
                if not compact then
                    Cargo.schedule_trunk_close(veh)
                end
                Job.on_package_stowed(ctx, veh, compact)
            end
        else
            Hud.hide_context_prompt()
        end
    end,
    on_exit = function(_ctx)
        Hud.clear_all_prompts()
    end,
})

-- Estado especial de empresa: recoger la furgoneta cargada en el almacén para ruta logística (5 envíos)
job:state("logistics_board_van", {
    on_enter = function(ctx)
        if Hud.warehouses ~= nil then
            Hud.warehouses.enter_board_van(ctx)
        end
    end,
    on_tick = function(ctx, dt_ms)
        if Hud.warehouses ~= nil then
            Hud.warehouses.tick_board_van(ctx, dt_ms / 1000.0)
        end
    end,
    on_exit = function(ctx)
        if Hud.warehouses ~= nil then
            Hud.warehouses.exit_board_van(ctx)
        end
    end,
})

-- Estado 3: Conducir hasta la vivienda marcada con blip amarillo + ruta GPS
job:state("drive_to_drop", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        ctx.data.cargo_last_veh = nil
        ctx.data.cargo_last_vel = nil
        ctx.data.cargo_last_speed = nil
        ctx.data.cargo_last_body_hp = nil
        ctx.data.cargo_last_engine_hp = nil
        ctx.data.cargo_impact_cooldown = 0.0
        ctx.data.curbside_wait_elapsed = 0.0
        ctx.data.curbside_fallback_done = false
        ctx.data.curbside_reissue_timer = 0.0
        local dest: MapPoint = ctx.data.dest
        Blips.set_delivery_blip(dest)

        -- En pedidos dobles (1/2), mostrar un segundo blip más pequeño/discreto en la parada 2/2
        local s_idx: number = ctx.data.stop_index or 1
        if ctx.data.stops ~= nil and s_idx < #ctx.data.stops then
            Blips.set_secondary_delivery_blip(ctx.data.stops[s_idx + 1].dest)
        else
            Blips.clear_secondary_delivery_blip()
        end

        -- Detección 2D pura (sin restricción de altura Z) para llegar a la vivienda
        ctx.data.drop_zone = WorldNav.ZoneWatch.new(dest.x, dest.y, dest.z, CFG.DROP_ARRIVE_RADIUS_M, CFG.DROP_ARRIVE_RADIUS_M + 8.0, {
            use_2d = true,
        })
        Hud.update_state_objective(ctx, "drive_to_drop")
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
        Hud.update_state_objective(ctx, "drive_to_drop")

        local ped = Entity.get_player_ped()
        local ok_pos, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_pos then
            return
        end

        -- Evento aleatorio en ruta: cambio de dirección del cliente a mitad de camino (máx 1 vez por pedido)
        State.world_mod.maybe_trigger_reroute({
            ctx = ctx,
            cfg = CFG,
            data = Data,
            l10n = L10n,
            state = State,
            hud = Hud,
            blips = Blips,
            customer = Customer,
            T = T,
            px = px,
            py = py,
        })

        local dest: MapPoint = ctx.data.dest
        local d2 = Entity.dist_2d_xy(px, py, dest.x, dest.y)
        -- Al acercarse (<90 m) con la calle ya cargada, ajustar Z del destino al suelo real y actualizar el blip
        if not ctx.data.dest_ground_snapped and d2 <= CFG.DEST_GROUND_SNAP_RADIUS_M then
            ctx.data.dest_ground_snapped = true
            Customer.snap_destination_ground_z(dest, pz)
            Blips.set_delivery_blip(dest)
            vise.log(string.format("[food_delivery] Altura Z de '%s' nivelada al suelo real: z=%.2f", dest.name, dest.z))
        end

        -- Spawnear NPC cliente pacífico esperando en el destino al entrar en <= 60.0 m (2D; omitido en "silent")
        Customer.maybe_spawn_customer_npc(ctx, px, py, pz, dt_s)
        Customer.keep_customer_facing_player(ctx, px, py, pz, dt_s)

        Customer.log_dest_proximity_debug("drive_to_drop", ped, px, py, pz, dest, ctx.data.prop, dt_s)

        -- Modificador "curbside": al frenar cerca (<= 22 m, <= 3.0 m/s), el cliente camina al vehículo para entrega directa
        local zone: WorldNav.ZoneWatchObject = ctx.data.drop_zone
        local zstate = zone:update(px, py, pz)
        if ctx.data.modifier == "curbside" and not ctx.data.curbside_fallback_done and (zstate == "entered" or zstate == "inside") then
            local in_veh = Entity.is_player_in_any_vehicle(ped)
            local speed_mps = 0.0
            local target_ent: string = ped
            if in_veh then
                local ok_v, cur_v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
                if ok_v and Entity.is_entity_valid(cur_v) then
                    target_ent = cur_v
                end
            end
            local ok_sp, sp = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", target_ent)
            if ok_sp and type(sp) == "number" then
                speed_mps = sp
            end

            if speed_mps <= 3.0 then
                ctx.data.curbside_wait_elapsed = (ctx.data.curbside_wait_elapsed or 0.0) + dt_s
                if Entity.is_entity_valid(ctx.data.customerPed) then
                    local cped = ctx.data.customerPed :: string
                    ctx.data.curbside_reissue_timer = (ctx.data.curbside_reissue_timer or 0.0) - dt_s
                    if ctx.data.curbside_reissue_timer <= 0.0 then
                        ctx.data.curbside_reissue_timer = 2.5
                        pcall(vise.native.call, "TASK::TASK_GO_TO_ENTITY", "h,h,i32,f32,f32->", cped, target_ent, 8000, 2.2, 1.5)
                    end

                    local ok_cc, cx, cy, cz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", cped, false)
                    if ok_cc and type(cx) == "number" and type(cy) == "number" and type(cz) == "number" then
                        local d_npc = Entity.dist_2d_xy(px, py, cx, cy)
                        if d_npc <= CFG.MODIFIER_CURBSIDE_RADIUS_M then
                            if Hud.update_context_prompt(T("prompt_curbside_deliver"), cx, cy, cz + 0.85) then
                                local env_pct = if State.active_route_info ~= nil then (State.active_route_info.env_pct or 0.0) else 0.0
                                local cur_rank = Prog.get_current_rank()
                                local pay = State.world_mod.compute_stop_payout({
                                    cfg = CFG,
                                    raw_base_pay = ctx.data.base_pay,
                                    route_elapsed_s = ctx.data.route_elapsed_s,
                                    time_limit_s = ctx.data.time_limit_s or CFG.DELIVERY_MIN_LIMIT_S,
                                    cargo_integrity = ctx.data.cargo_integrity or 100.0,
                                    modifier = ctx.data.modifier,
                                    env_bonus_pct = env_pct,
                                    is_vip = ctx.data.is_vip == true,
                                    cur_rank = cur_rank,
                                    next_streak = Prog.progression.streak + 1,
                                    streak_pct = Prog.get_streak_bonus_pct(Prog.progression.streak + 1),
                                })
                                ctx.data.final_base_pay = pay.base_pay
                                ctx.data.final_tip = pay.tip
                                ctx.data.final_modifier_bonus = pay.modifier_bonus
                                ctx.data.final_env_bonus = pay.env_bonus
                                ctx.data.final_rank_bonus = pay.rank_bonus
                                ctx.data.final_streak_bonus = pay.streak_bonus
                                ctx.data.final_xp = pay.xp_gain
                                ctx.data.final_cargo_integrity = pay.integrity
                                ctx.data.final_total = pay.total
                                ctx.data.delivery_tier = pay.delivery_tier
                                -- Retirar prop del maletero y entregar en mano al cliente (sin knock_door)
                                if ctx.data.prop ~= nil then
                                    Entity.delete_object_safe(ctx.data.prop)
                                    ctx.data.prop = nil
                                    State.active_prop_ref = nil
                                end
                                Hud.hide_context_prompt()
                                ctx:transition("drop_settle")
                                return
                            end
                        else
                            Hud.hide_context_prompt()
                        end
                    end
                end

                -- Fallback de seguridad si el cliente no llega tras MODIFIER_CURBSIDE_WAIT_S
                if ctx.data.curbside_wait_elapsed >= CFG.MODIFIER_CURBSIDE_WAIT_S then
                    ctx.data.curbside_fallback_done = true
                    Hud.hide_context_prompt()
                    Hud.show_native_toast(T("toast_curbside_fallback_title"), T("toast_curbside_fallback_body"), 4.0)
                end
            else
                Hud.hide_context_prompt()
            end
        end

        if (zstate == "entered" or zstate == "inside") and not Entity.is_player_in_any_vehicle(ped) then
            Hud.hide_context_prompt()
            ctx:transition("unload_trunk")
        end
    end,
    on_exit = function(_ctx)
        Hud.clear_all_prompts()
    end,
})

-- Estado 4: Abrir maletero y sacar el pedido al llegar al domicilio
job:state("unload_trunk", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        ctx.data.prop_respawn_task = nil
        ctx.data.prop_respawn_attach_ped = false
        Hud.update_state_objective(ctx, "unload_trunk")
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

        -- Si el prop 2/2 se perdió por streaming/distancia, re-spawnearlo automáticamente para entrega física real
        if ctx.data.prop_respawn_task ~= nil then
            local status, ent = ctx.data.prop_respawn_task:poll(dt_s)
            if status ~= "pending" then
                ctx.data.prop_respawn_task = nil
                if status == "ready" and ent ~= nil and Entity.is_entity_valid(ent) then
                    ctx.data.prop = ent
                    State.active_prop_ref = ent
                    local s_idx: number = ctx.data.stop_index or 1
                    if ctx.data.stops ~= nil and ctx.data.stops[s_idx] ~= nil then
                        ctx.data.stops[s_idx].prop = ent
                    end
                    if ctx.data.prop_respawn_attach_ped then
                        ctx.data.prop_respawn_attach_ped = false
                        ctx.data.carry_verify_timer = 0.0
                        ctx.data.carry_fallback_done = false
                        Cargo.start_two_handed_carry(ent, ped, ctx.data.item)
                        ctx:transition("deliver_door")
                        return
                    elseif ctx.data.vehicle ~= nil and Entity.is_entity_valid(ctx.data.vehicle) then
                        Cargo.stow_prop_in_trunk(ent, ctx.data.vehicle, ctx.data.item, nil, 0.0)
                    end
                elseif ctx.data.prop_respawn_attach_ped then
                    ctx.data.prop_respawn_attach_ped = false
                    ctx:transition("deliver_door")
                    return
                end
            end
            return
        end

        local dest: MapPoint = ctx.data.dest
        Customer.maybe_spawn_customer_npc(ctx, px, py, pz, dt_s)
        Customer.keep_customer_facing_player(ctx, px, py, pz, dt_s)
        Customer.log_dest_proximity_debug("unload_trunk", ped, px, py, pz, dest, ctx.data.prop, dt_s)

        if ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) and Cargo.is_player_carrying_prop(ctx.data.prop, ped) then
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

        -- Asegurar que el prop de esta parada sigue vivo en el maletero; si desapareció por streaming, recrearlo
        if (ctx.data.prop == nil or not Entity.is_entity_valid(ctx.data.prop)) and ctx.data.item ~= nil then
            local ok_t0, rx, ry, rz = Cargo.get_trunk_world_pos(veh)
            local req_id = ViseHelpers.create_object_tracked(
                ctx.data.item.model,
                if ok_t0 then rx else px,
                if ok_t0 then ry else py,
                (if ok_t0 then rz else pz) + 0.2,
                true
            )
            if req_id > 0 then
                ctx.data.prop_respawn_task = ViseHelpers.new_tracked_spawn(req_id, 4.0)
                ctx.data.prop_respawn_attach_ped = false
                vise.log("[food_delivery] Re-spawneando prop perdido en maletero para parada actual: " .. tostring(ctx.data.item.model))
                return
            end
        end

        local ok_t, tx, ty, tz = Cargo.get_trunk_world_pos(veh)
        if not ok_t then
            Hud.hide_context_prompt()
            return
        end

        local dist_trunk_2d = WorldNav.dist2d(px, py, tx, ty)
        local dz_trunk = math.abs(pz - tz)
        if dist_trunk_2d <= 3.5 and dz_trunk <= 2.5 and not Entity.is_player_in_any_vehicle(ped) then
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
                if not compact then
                    Cargo.schedule_trunk_close(veh)
                end
                if ctx.data.prop ~= nil and Entity.is_entity_valid(ctx.data.prop) then
                    ctx.data.carry_verify_timer = 0.0
                    ctx.data.carry_fallback_done = false
                    Cargo.start_two_handed_carry(ctx.data.prop, ped, ctx.data.item)
                    ctx:transition("deliver_door")
                elseif ctx.data.item ~= nil then
                    local req_id = ViseHelpers.create_object_tracked(ctx.data.item.model, tx, ty, tz + 0.2, true)
                    if req_id > 0 then
                        ctx.data.prop_respawn_task = ViseHelpers.new_tracked_spawn(req_id, 4.0)
                        ctx.data.prop_respawn_attach_ped = true
                    else
                        ctx:transition("deliver_door")
                    end
                else
                    ctx:transition("deliver_door")
                end
            end
        else
            Hud.hide_context_prompt()
        end
    end,
    on_exit = function(ctx)
        if ctx.data.prop_respawn_task ~= nil then
            pcall(function() ctx.data.prop_respawn_task:release() end)
            ctx.data.prop_respawn_task = nil
        end
        Hud.clear_all_prompts()
    end,
})

-- Estado 5: Acercarse a la puerta (distancia 2D X/Y) con el paquete y dejarlo con aviso nativo
job:state("deliver_door", {
    on_enter = function(ctx)
        Hud.clear_all_prompts()
        ctx.data.carry_verify_timer = 0.0
        ctx.data.carry_fallback_done = false
        Hud.update_state_objective(ctx, "deliver_door")
    end,
    on_tick = function(ctx, dt_ms)
        local dt_s = dt_ms / 1000.0
        local expired = Job.tick_delivery_timer(ctx, dt_s)
        if expired then
            return
        end
        Hud.update_state_objective(ctx, "deliver_door")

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
                local env_pct = if State.active_route_info ~= nil then (State.active_route_info.env_pct or 0.0) else 0.0
                local cur_rank = Prog.get_current_rank()
                local pay = State.world_mod.compute_stop_payout({
                    cfg = CFG,
                    raw_base_pay = ctx.data.base_pay,
                    route_elapsed_s = ctx.data.route_elapsed_s,
                    time_limit_s = ctx.data.time_limit_s or CFG.DELIVERY_MIN_LIMIT_S,
                    cargo_integrity = ctx.data.cargo_integrity or 100.0,
                    modifier = ctx.data.modifier,
                    env_bonus_pct = env_pct,
                    is_vip = ctx.data.is_vip == true,
                    cur_rank = cur_rank,
                    next_streak = Prog.progression.streak + 1,
                    streak_pct = Prog.get_streak_bonus_pct(Prog.progression.streak + 1),
                })

                ctx.data.final_base_pay = pay.base_pay
                ctx.data.final_tip = pay.tip
                ctx.data.final_modifier_bonus = pay.modifier_bonus
                ctx.data.final_env_bonus = pay.env_bonus
                ctx.data.final_rank_bonus = pay.rank_bonus
                ctx.data.final_streak_bonus = pay.streak_bonus
                ctx.data.final_xp = pay.xp_gain
                ctx.data.final_cargo_integrity = pay.integrity
                ctx.data.final_total = pay.total
                ctx.data.delivery_tier = pay.delivery_tier

                -- Entrega silenciosa salta knock_door y deja el paquete directamente en la puerta
                if CFG.ENABLE_DOOR_KNOCK_ANIM and ctx.data.modifier ~= "silent" then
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
        local has_more_stops = ctx.data.stops ~= nil and (ctx.data.stop_index or 1) < #ctx.data.stops
        if not has_more_stops then
            Hud.clear_timer_hud()
        end
        Hud.clear_all_prompts()
        ctx.data.settle_elapsed = 0.0
        ctx.data.customer_gesture_done = false

        local is_silent = ctx.data.modifier == "silent"
        local has_customer = (not is_silent) and CFG.ENABLE_CUSTOMER_NPC and Entity.is_entity_valid(ctx.data.customerPed)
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
            local mod_bonus: number = ctx.data.final_modifier_bonus or 0
            local env_bonus: number = ctx.data.final_env_bonus or 0
            local rank_bonus: number = ctx.data.final_rank_bonus or 0
            local streak_bonus: number = ctx.data.final_streak_bonus or 0
            local xp_gain: number = ctx.data.final_xp or 0
            local wh_pct = if Hud.warehouses ~= nil then Hud.warehouses.get_total_bonus_pct() else 0.0
            if wh_pct > 0.0 then
                local wh_bonus = math.floor(base_pay * wh_pct + 0.5)
                total += wh_bonus
                vise.log(string.format("[food_delivery] Bonus almacenes (+%.0f%%): +$%d (total=$%d)", wh_pct * 100.0, wh_bonus, total))
            end
            local paid_ok, bank_paid, wallet_paid = Entity.award_cash(total)

            local s_idx: number = ctx.data.stop_index or 1
            local total_stops: number = if ctx.data.stops ~= nil then #ctx.data.stops else 1
            local has_next_stop = ctx.data.stops ~= nil and s_idx < total_stops
            ctx.data.route_base_pay_sum = (ctx.data.route_base_pay_sum or 0) + base_pay
            if ctx.data.stops ~= nil and ctx.data.stops[s_idx] ~= nil then
                ctx.data.stops[s_idx].prop = nil
            end

            -- Cobro + progresión + toast de entrega sin terminar el turno
            Job.finalize_delivered_order({
                total = total,
                base_pay = base_pay,
                tip = tip,
                modifier_bonus = mod_bonus,
                env_bonus = env_bonus,
                modifier = ctx.data.modifier,
                rank_bonus = rank_bonus,
                streak_bonus = streak_bonus,
                xp_gain = xp_gain,
                cargo_integrity = ctx.data.final_cargo_integrity or 100.0,
                is_vip = ctx.data.is_vip == true,
                paid_ok = paid_ok,
                bank_paid = bank_paid,
                wallet_paid = wallet_paid,
                keep_route_hud = has_next_stop,
            })

            Customer.cleanup_customer_spawn_state(ctx)

            -- Encadenamiento 1/2 -> 2/2 en pedidos dobles: refresco completo de datos, integridad y clima real
            if has_next_stop then
                local next_idx = s_idx + 1
                local st_next = ctx.data.stops[next_idx]
                local fresh_env = State.world_mod.poll_environment(CFG)
                State.env_snapshot = fresh_env
                State.env_poll_timer = 0.0
                st_next.env_pct = fresh_env.bonus_pct
                st_next.env_key = fresh_env.bonus_key

                ctx.data.stop_index = next_idx
                ctx.data.dest = st_next.dest
                ctx.data.item = st_next.item
                ctx.data.prop = st_next.prop
                ctx.data.base_pay = st_next.base_pay
                ctx.data.modifier = st_next.modifier
                ctx.data.is_vip = st_next.is_vip == true
                ctx.data.cargo_integrity = st_next.integrity or 100.0
                ctx.data.cargo_impact_cooldown = 0.0
                ctx.data.cargo_toast_cooldown = 0.0
                ctx.data.cargo_warned_70 = false
                ctx.data.cargo_warned_35 = false
                ctx.data.cargo_warned_10 = false
                ctx.data.cargo_last_veh = nil
                ctx.data.cargo_last_vel = nil
                ctx.data.cargo_last_speed = nil
                ctx.data.cargo_last_body_hp = nil
                ctx.data.cargo_last_engine_hp = nil
                ctx.data.dest_ground_snapped = false
                ctx.data.customer_spawn_started = false
                ctx.data.customer_spawn = nil
                ctx.data.customerPed = nil
                ctx.data.customer_speech_played = false
                ctx.data.curbside_wait_elapsed = 0.0
                ctx.data.curbside_fallback_done = false
                ctx.data.curbside_reissue_timer = 0.0

                State.active_dest_ref = st_next.dest
                State.active_item_ref = st_next.item
                State.active_prop_ref = st_next.prop
                State.active_route_info = {
                    stop_index = next_idx,
                    total_stops = total_stops,
                    modifier = st_next.modifier,
                    env_pct = fresh_env.bonus_pct,
                    env_key = fresh_env.bonus_key,
                }
                Hud.timer_hud_visible = true
                Hud.cargo_hud_visible = CFG.ENABLE_CARGO_DAMAGE
                Hud.cargo_hud_integrity = ctx.data.cargo_integrity
                Hud.order_is_vip = ctx.data.is_vip
                Hud.route_step_label = string.format("%d/%d", next_idx, total_stops)
                Hud.order_modifier = st_next.modifier
                Hud.env_bonus_label = State.world_mod.format_env_badge(T, fresh_env.bonus_key, fresh_env.bonus_pct)
                Blips.clear_secondary_delivery_blip()
                Hud.show_native_toast(T("toast_double_stop_done_title"), T("toast_double_stop_done_body", st_next.dest.name), 4.5)
                ctx:transition("drive_to_drop")
                return
            end

            -- Al terminar 2/2 (o 1/1): limpiar por completo objetivos, contadores y timers antes del siguiente local
            Hud.clear_timer_hud()
            Hud.clear_native_objective()

            -- Bonus de ruta múltiple: doble (2/2: +25%, +25 XP), catering VIP (3/3: +35%, +45 XP) o logística (5/5: +40%, +75 XP)
            if total_stops >= 2 then
                local route_sum: number = ctx.data.route_base_pay_sum or base_pay
                local is_log = ctx.data.is_logistics_route == true or total_stops >= 5
                local is_cat = (not is_log) and total_stops >= 3
                local bonus_pct = if is_log then CFG.LOGISTICS_ROUTE_BONUS_PCT elseif is_cat then CFG.CATERING_ROUTE_BONUS_PCT else CFG.DOUBLE_ROUTE_BONUS_PCT
                local route_bonus = math.floor(route_sum * bonus_pct + 0.5)
                local route_xp = if CFG.ENABLE_PROGRESSION then (if is_log then CFG.XP_LOGISTICS_BONUS elseif is_cat then CFG.XP_CATERING_BONUS else CFG.XP_DOUBLE_BONUS) else 0
                if route_bonus > 0 then
                    Entity.award_cash(route_bonus)
                    State.shift_earnings += route_bonus
                    Prog.progression.totalEarnings += route_bonus
                end
                if route_xp > 0 then
                    Prog.progression.reputation += route_xp
                end
                Prog.save_progression()
                local b_title = T(if is_log then "toast_logistics_bonus_title" elseif is_cat then "toast_catering_bonus_title" else "toast_double_bonus_title")
                local b_body = T(if is_log then "toast_logistics_bonus_body" elseif is_cat then "toast_catering_bonus_body" else "toast_double_bonus_body", route_bonus, route_xp)
                Hud.show_native_toast(b_title, b_body, 5.5)
                vise.log(string.format("[food_delivery] Bonus ruta %d/%d (log=%s): +$%d (+%d XP)", total_stops, total_stops, tostring(is_log), route_bonus, route_xp))
            end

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
            State.active_route_info = nil
            Blips.clear_secondary_delivery_blip()
            Job.cleanup_all_stop_props(ctx)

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

        local next_pt: PickupPoint? = ctx.data.next_pickup_point or State.pending_pickup_point
        if next_pt == nil then
            ctx:complete({ ended_cleanly = true })
            return
        end
        ctx.data.next_pickup_point = next_pt
        State.pending_pickup_point = nil

        ctx.data.next_pickup_elapsed = 0.0
        ctx.data.next_pickup_toast_shown = false
        Blips.set_next_pickup_blip(next_pt)

        local ok_p, px, py = WorldNav.player_coords()
        local dist_km = if ok_p then (Entity.dist_2d_xy(px, py, next_pt.x, next_pt.y) / 1000.0) else 0.0
        Hud.shift_hint_visible = true
        Hud.shift_hint_store_name = next_pt.name
        Hud.shift_hint_dist_km = dist_km
        Hud.update_state_objective(ctx, "go_to_next_pickup")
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

        local next_pt: PickupPoint? = ctx.data.next_pickup_point or State.pending_pickup_point
        if next_pt == nil then
            ctx:complete({ ended_cleanly = true })
            return
        end
        ctx.data.next_pickup_point = next_pt
        State.pending_pickup_point = nil

        local ped = Entity.get_player_ped()
        local ok_p, px, py = WorldNav.player_coords()
        if not ok_p then
            return
        end

        local dist_store = Entity.dist_2d_xy(px, py, next_pt.x, next_pt.y)
        Hud.shift_hint_visible = true
        Hud.shift_hint_store_name = next_pt.name
        Hud.shift_hint_dist_km = dist_store / 1000.0
        if not ctx.data.next_pickup_toast_shown and ctx.data.next_pickup_elapsed >= CFG.NEXT_PICKUP_TOAST_DELAY_S then
            ctx.data.next_pickup_toast_shown = true
            local hint_key = if State.last_input_device == "pad" then "hud_end_shift_pad" else "hud_end_shift_kb"
            Hud.show_native_toast(
                T("toast_next_pickup_title"),
                T("toast_next_pickup_body", next_pt.name, dist_store / 1000.0, T(hint_key)),
                5.5
            )
        end

        -- Prompt nativo de fin de turno (`TERMINAR TURNO` / `END SHIFT`): GTA VI dibuja el icono real del dispositivo
        if Hud.ui_mod.update_end_shift_prompt(Hud, T, GameUI) then
            ctx:complete({ ended_cleanly = true })
            return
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
                Hud.clear_shift_hint()
                Blips.clear_next_pickup_blip()
                State.pending_pickup_point = next_pt
                ctx.data.next_pickup_point = nil
                ctx:transition("PICKUP_PACKAGE")
            end
        end
    end,
    on_exit = function(_ctx)
        Hud.clear_shift_hint()
        Hud.ui_mod.hide_end_shift_prompt(Hud)
        Blips.clear_next_pickup_blip()
    end,
})

-- ----------------------------------------------------------------------------
-- Bucle principal (vise.on_tick) y limpieza al descargar script
-- ----------------------------------------------------------------------------
vise.on_unload(function(_reason: string)
    State.order_generation += 1
    Hud.clear_timer_hud()
    Hud.clear_shift_hint()
    Hud.stats_panel_open = false
    Hud.stats_close_guard_pad = false
    Hud.ui_suppressed = false
    Hud.clear_all_prompts()
    Blips.hide_pickup_blips()
    Blips.clear_package_blip()
    Blips.clear_delivery_blip()
    Blips.clear_secondary_delivery_blip()
    Blips.clear_next_pickup_blip()
    State.active_route_info = nil
    Customer.delete_customer_ped_safe(State.active_customer_ped)
    Customer.cast:cleanup("delete")
    Job.cleanup_work_vehicle(true)
    Uniform.restore_saved_work_uniform(true)
    local ped = Entity.get_player_ped()
    if ped ~= nil then
        Cargo.set_carrying_ped_restrictions(ped, false)
    end
    if Hud.app ~= nil then
        Hud.app.unload()
    end
    if Hud.warehouses ~= nil then
        Hud.warehouses.unload()
    end
    GameUI.close_all()
end)

-- Volcado completo de depuración al pulsar [Home] (delegado a `food_delivery_ui.luau`)
function Job.dump_debug_diagnostics()
    Hud.ui_mod.dump_debug_diagnostics({
        CFG = CFG,
        L10n = L10n,
        Data = Data,
        State = State,
        Controls = Controls,
        Hud = Hud,
        Entity = Entity,
        Uniform = Uniform,
        Cargo = Cargo,
        Prog = Prog,
        Blips = Blips,
        WorldNav = WorldNav,
        ViseHelpers = ViseHelpers,
        T = T,
        job = job,
    })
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
    Controls.update_last_input_device()
    if not L10n.language_synced and vise.native.available() then
        L10n.detect_game_language()
    end
    if not State.rng_seeded_from_game and vise.native.available() then
        State.seed_rng_from_game_timer()
    end
    Cargo.request_box_carriable_config()
    Customer.harvest_nearby_human_ped_model(dt)
    if Hud.app ~= nil then
        Hud.app.tick(dt)
    end
    if Hud.warehouses ~= nil then
        Hud.warehouses.tick(dt)
    end

    -- Almacenes Logísticos (F9) y App VICE EATS (icono móvil + F11 + LB+Cruceta Abajo) con cierre seguro
    local block_cancel_this_tick = false
    if Hud.warehouses ~= nil and Controls.key_just_pressed(CFG.WAREHOUSE_KEY_PC) then
        Hud.warehouses.toggle()
        block_cancel_this_tick = true
    elseif CFG.ENABLE_STATS_PANEL and Controls.key_just_pressed(CFG.STATS_PANEL_KEY_PC) then
        Hud.toggle_native_stats_menu()
        block_cancel_this_tick = true
    elseif Hud.app ~= nil and Hud.app.poll_gamepad_shortcut() then
        block_cancel_this_tick = true
    end
    if Hud.stats_panel_open or (Hud.warehouses ~= nil and Hud.warehouses.is_open()) or GameUI.is_menu_open() then
        block_cancel_this_tick = true
        Controls.cancel_hold_elapsed = 0.0
        if Controls.key_just_pressed(CFG.VK_ESC) then
            if Hud.warehouses ~= nil and Hud.warehouses.is_open() then
                Hud.warehouses.go_back()
            elseif Hud.app ~= nil then
                Hud.app.go_back()
            else
                GameUI.close_menu()
                Hud.stats_panel_open = false
            end
        elseif Controls.pad_cancel_just_pressed() then
            Hud.stats_close_guard_pad = true
            if Hud.warehouses ~= nil and Hud.warehouses.is_open() then
                Hud.warehouses.go_back()
            end
        end
    else
        -- Mantener actualizado el flanco de `pad_cancel` y esperar a que se suelte ○/B tras cerrar el panel
        Controls.pad_cancel_just_pressed()
        if Hud.stats_close_guard_pad then
            block_cancel_this_tick = true
            Controls.cancel_hold_elapsed = 0.0
            if not Controls.is_pad_cancel_down() then
                Hud.stats_close_guard_pad = false
            end
        end
    end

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

                local cur_int = Customer.get_entity_interior(ped)
                local effective_radius = if cur_int ~= 0 then 18.0 else CFG.PICKUP_RADIUS_M

                if effective_d <= effective_radius then
                    -- Prompt interactivo 100 % nativo del juego + hold de X/E (5.0 m fuera, 18.0 m dentro de interior)
                    local started = Hud.update_start_job_hold_prompt(dt, px, py, pz, near_pt.blip_label)

                    -- Imprimir una vez en consola al entrar en el radio de la tienda
                    if Hud.in_start_zone_store_id ~= near_pt.id then
                        Hud.in_start_zone_store_id = near_pt.id
                        vise.log(string.format(
                            "[food_delivery] EN ZONA DE TIENDA: '%s' (dist2D=%.2f m <= %.1f m, int=%d) | prompt_nativo_activo=%s (modo=%s) | teclas_PC=%s/%s | hold=%.1fs",
                            near_pt.name,
                            effective_d,
                            effective_radius,
                            cur_int,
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
                        State.shift_fresh_from_idle = true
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
        -- Bloqueado si el panel de estadísticas (F7) está abierto o se acaba de cerrar este frame.
        if block_cancel_this_tick then
            Controls.cancel_hold_elapsed = 0.0
        else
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
    end

    job:tick(dt)
    Uniform.tick_work_uniform(dt)
    Job.tick_environment(dt)
    Job.tick_work_vehicle(dt)
    Hud.tick_hud_state(dt)
end)
