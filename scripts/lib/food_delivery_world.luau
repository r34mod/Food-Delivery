--!strict
-- ============================================================================
-- Food Delivery Mod — World, Environment, Double Routes & Work Vehicle Module
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_world.luau
--
-- Binary-verified GTA VI 1.0.2.1 natives used (all guarded with resolve+pcall):
--   Clock / Weather:
--     - CLOCK::GET_CLOCK_HOURS ("->i32")
--     - MISC::GET_RAIN_LEVEL ("->f32")
--     - MISC::GET_PREV_WEATHER_TYPE_HASH_NAME ("->u32")
--     - MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME ("->u32")
--   Roadside Parking:
--     - PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING ("v3,buf,buf,i32->b")
--     - PATH::GET_POSITION_BY_SIDE_OF_ROAD ("v3,i32,buf->b")
--   Work Vehicle & Blip:
--     - ViseHelpers.spawn_vehicle_tracked (VISE::_CREATE_VEHICLE_TRACKED)
--     - ViseHelpers.set_vehicle_on_ground_properly / set_vehicle_doors_locked / set_vehicle_lights
--     - VEHICLE::SET_VEHICLE_ENGINE_ON ("h,b,b,b->")
--     - ENTITY::SET_ENTITY_AS_MISSION_ENTITY ("h,b,b->")
--     - VEHICLE::DELETE_VEHICLE ("buf->")
--     - ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED ("buf->")
--     - PLAYER::GET_PLAYERS_LAST_VEHICLE ("->h"), PED::_GET_LAST_VEHICLE_PED_WAS_USING ("h->h")
--     - GameUI.blip (MAP::BLIP_ADD_FOR_ENTITY + BLIP_STYLE_PERSONAL_VEHICLE 0xD5287ECC +
--       blip_car 0x682549AA / blip_motorcycle 0xAC87DCA2 + COLOR_GREY 0x87110F7A)
-- ============================================================================

local WorldNav = require("world_nav")
local ViseHelpers = require("vise_helpers")
local WorldHelpers = require("world_helpers")
local GameUI = require("game_ui")

local M = {}

-- Weather preset JOAAT32 hashes verified from `scripts/lib/world_helpers.luau`
local RAIN_WEATHER_HASHES: { [number]: boolean } = {}
local STORM_WEATHER_HASHES: { [number]: boolean } = {}
local weather_hashes_ready = false

local function ensure_weather_hashes()
    if weather_hashes_ready or type(vise) ~= "table" or type(vise.joaat) ~= "function" then
        return
    end
    weather_hashes_ready = true
    for _, name in ipairs({ "rain", "drizzle", "clearing" }) do
        RAIN_WEATHER_HASHES[vise.joaat(name)] = true
    end
    for _, name in ipairs({ "thunder", "thunderstorm", "hurricane", "hail" }) do
        STORM_WEATHER_HASHES[vise.joaat(name)] = true
    end
end

-- Live-observed GTA VI 1.0.2.1 native gray personal vehicle blip constants (`game_ui_icons.luau`)
M.BLIP_STYLE_PERSONAL_VEHICLE = 0xD5287ECC -- joaat("BLIP_STYLE_PERSONAL_VEHICLE")
M.SPRITE_VEHICLE_CAR = 0x682549AA -- joaat("blip_car")
M.SPRITE_VEHICLE_BIKE = 0xAC87DCA2 -- joaat("blip_motorcycle")
M.COLOR_GREY = 0x87110F7A -- joaat("COLOR_GREY")

-- ============================================================================
-- 1) Multiplicadores ambientales (Noche 21:00-05:59 y Clima: lluvia / tormenta)
-- ============================================================================
export type EnvSnapshot = {
    hour: number,
    rain_level: number,
    weather_hash: number,
    is_night: boolean,
    weather_kind: "clear" | "rain" | "storm",
    bonus_pct: number,
    bonus_key: string,
}

function M.poll_environment(cfg: any): EnvSnapshot
    ensure_weather_hashes()
    local snap: EnvSnapshot = {
        hour = 12,
        rain_level = 0.0,
        weather_hash = 0,
        is_night = false,
        weather_kind = "clear",
        bonus_pct = 0.0,
        bonus_key = "none",
    }
    if not cfg.ENABLE_ENV_BONUS or not vise.native.available() then
        return snap
    end

    -- 1. Reloj del juego (`CLOCK::GET_CLOCK_HOURS`)
    if vise.native.resolve("CLOCK::GET_CLOCK_HOURS") ~= nil then
        local ok_h, h = pcall(vise.native.call, "CLOCK::GET_CLOCK_HOURS", "->i32")
        if ok_h and type(h) == "number" then
            snap.hour = math.floor(h) % 24
            snap.is_night = (snap.hour >= 21) or (snap.hour <= 5)
        end
    end

    -- 2. Nivel de lluvia (`MISC::GET_RAIN_LEVEL`)
    if vise.native.resolve("MISC::GET_RAIN_LEVEL") ~= nil then
        local ok_r, r = pcall(vise.native.call, "MISC::GET_RAIN_LEVEL", "->f32")
        if ok_r and type(r) == "number" and r == r then
            snap.rain_level = math.clamp(r, 0.0, 1.0)
        end
    end

    -- 3. Hash de clima actual / siguiente (`MISC::GET_PREV_WEATHER_TYPE_HASH_NAME` / `GET_NEXT_WEATHER_TYPE_HASH_NAME`)
    local prev_h = 0
    local next_h = 0
    if vise.native.resolve("MISC::GET_PREV_WEATHER_TYPE_HASH_NAME") ~= nil then
        local ok_p, ph = pcall(vise.native.call, "MISC::GET_PREV_WEATHER_TYPE_HASH_NAME", "->u32")
        if ok_p and type(ph) == "number" then
            prev_h = ph
        end
    end
    if vise.native.resolve("MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME") ~= nil then
        local ok_n, nh = pcall(vise.native.call, "MISC::GET_NEXT_WEATHER_TYPE_HASH_NAME", "->u32")
        if ok_n and type(nh) == "number" then
            next_h = nh
        end
    end
    snap.weather_hash = if prev_h ~= 0 then prev_h else next_h

    if STORM_WEATHER_HASHES[prev_h] or STORM_WEATHER_HASHES[next_h] or snap.rain_level >= 0.72 then
        snap.weather_kind = "storm"
    elseif RAIN_WEATHER_HASHES[prev_h] or RAIN_WEATHER_HASHES[next_h] or snap.rain_level >= 0.15 then
        snap.weather_kind = "rain"
    end

    local pct = 0.0
    local key = "none"
    if snap.weather_kind == "storm" then
        pct = cfg.ENV_BONUS_STORM_PCT
        key = if snap.is_night then "night_storm" else "storm"
        if snap.is_night then
            pct = math.min(cfg.ENV_BONUS_MAX_PCT, pct + cfg.ENV_BONUS_NIGHT_PCT)
        end
    elseif snap.weather_kind == "rain" then
        pct = cfg.ENV_BONUS_RAIN_PCT
        key = if snap.is_night then "night_rain" else "rain"
        if snap.is_night then
            pct = math.min(cfg.ENV_BONUS_MAX_PCT, pct + cfg.ENV_BONUS_NIGHT_PCT)
        end
    elseif snap.is_night then
        pct = cfg.ENV_BONUS_NIGHT_PCT
        key = "night"
    end

    snap.bonus_pct = math.min(cfg.ENV_BONUS_MAX_PCT, pct)
    snap.bonus_key = key
    return snap
end

function M.format_env_badge(T: any, bonus_key: string, bonus_pct: number): string?
    if bonus_pct <= 0.0 or bonus_key == "none" then
        return nil
    end
    local pct_int = math.floor(bonus_pct * 100.0 + 0.5)
    if bonus_key == "night" then
        return T("hud_env_night", pct_int)
    elseif bonus_key == "rain" then
        return T("hud_env_rain", pct_int)
    elseif bonus_key == "storm" then
        return T("hud_env_storm", pct_int)
    elseif bonus_key == "night_rain" then
        return T("hud_env_night_rain", pct_int)
    elseif bonus_key == "night_storm" then
        return T("hud_env_night_storm", pct_int)
    end
    return nil
end

-- ============================================================================
-- 2) Selección de segunda parada cercana (Pedidos Dobles Express / VIP)
-- ============================================================================
function M.pick_second_stop(
    dest1: any,
    origin_id: string?,
    dropoffs: { any },
    pickups: { any },
    is_recent_fn: (string) -> boolean,
    cfg: any
): (any?, number)
    local min_d: number = cfg.DOUBLE_SECOND_STOP_MIN_M or 120.0
    local max_d: number = cfg.DOUBLE_SECOND_STOP_MAX_M or 650.0
    local wide_max: number = 1100.0

    local same_zone_tight: { any } = {}
    local any_zone_tight: { any } = {}
    local same_zone_wide: { any } = {}
    local any_zone_wide: { any } = {}

    local function consider(cand: any)
        if cand == nil or cand.id == dest1.id or (origin_id ~= nil and cand.id == origin_id) then
            return
        end
        if is_recent_fn(cand.id) then
            return
        end
        local d = WorldNav.dist2d(dest1.x, dest1.y, cand.x, cand.y)
        if d < min_d or d > wide_max then
            return
        end
        local same_z = (dest1.zone ~= nil and cand.zone ~= nil and dest1.zone == cand.zone)
        if d <= max_d then
            if same_z then
                table.insert(same_zone_tight, cand)
            else
                table.insert(any_zone_tight, cand)
            end
        else
            if same_z then
                table.insert(same_zone_wide, cand)
            else
                table.insert(any_zone_wide, cand)
            end
        end
    end

    for _, d in ipairs(dropoffs) do
        consider(d)
    end
    if #same_zone_tight == 0 and #any_zone_tight == 0 then
        for _, pt in ipairs(pickups) do
            consider({
                id = "store_" .. pt.id,
                name = pt.name,
                zone = pt.zone or "Leonida",
                x = pt.x,
                y = pt.y,
                z = pt.z,
                vip_only = false,
            })
        end
    end

    local chosen: any = nil
    if #same_zone_tight > 0 then
        chosen = same_zone_tight[math.random(1, #same_zone_tight)]
    elseif #any_zone_tight > 0 then
        chosen = any_zone_tight[math.random(1, #any_zone_tight)]
    elseif #same_zone_wide > 0 then
        chosen = same_zone_wide[math.random(1, #same_zone_wide)]
    elseif #any_zone_wide > 0 then
        chosen = any_zone_wide[math.random(1, #any_zone_wide)]
    end

    if chosen == nil then
        return nil, 0.0
    end
    return chosen, WorldNav.dist2d(dest1.x, dest1.y, chosen.x, chosen.y)
end

-- ============================================================================
-- 3) Modificadores aleatorios de entrega ("silent" | "urgent" | "curbside" | nil)
-- ============================================================================
function M.roll_order_modifier(cfg: any, item: any, is_double: boolean): string?
    if not cfg.ENABLE_ORDER_MODIFIERS then
        return nil
    end
    if math.random() > (cfg.MODIFIER_TRIGGER_CHANCE or 0.20) then
        return nil
    end
    local is_hot = item ~= nil and (item.kind == "burger" or item.carryStyle == "box")
    -- Pesos: prioriza "urgent" en comida caliente; en rutas dobles evita volver inalcanzable el tiempo
    local w_silent = 34
    local w_curbside = 36
    local w_urgent = if is_double then 15 else (if is_hot then 50 else 30)
    local r = math.random(1, w_silent + w_curbside + w_urgent)
    if r <= w_silent then
        return "silent"
    elseif r <= w_silent + w_curbside then
        return "curbside"
    end
    return "urgent"
end

-- ============================================================================
-- 4) Cálculo completo de pago por parada (integridad, rango, racha, modificador y clima/noche)
-- ============================================================================
function M.compute_stop_payout(params: {
    cfg: any,
    raw_base_pay: number,
    route_elapsed_s: number,
    time_limit_s: number,
    cargo_integrity: number,
    modifier: string?,
    env_bonus_pct: number,
    is_vip: boolean,
    cur_rank: any,
    next_streak: number,
    streak_pct: number,
})
    local cfg = params.cfg
    local limit_s = math.max(1, params.time_limit_s)
    local remaining_s = math.max(0, math.ceil(limit_s - params.route_elapsed_s))
    local tip_cutoff = limit_s * cfg.TIP_TIME_RATIO
    local raw_tip = 0
    if params.route_elapsed_s <= tip_cutoff then
        local speed_ratio = math.clamp((tip_cutoff - params.route_elapsed_s) / math.max(1.0, tip_cutoff), 0.0, 1.0)
        raw_tip = math.floor(25 + speed_ratio * (cfg.MAX_SPEED_TIP - 25))
    end

    local integrity = if cfg.ENABLE_CARGO_DAMAGE then math.clamp(params.cargo_integrity, 0.0, 100.0) else 100.0
    local base_pay = params.raw_base_pay
    local tip = raw_tip
    if cfg.ENABLE_CARGO_DAMAGE then
        if integrity < 50.0 then
            tip = 0
            local base_scale = 0.70 + 0.30 * (integrity / 50.0)
            base_pay = math.max(1, math.floor(params.raw_base_pay * base_scale + 0.5))
        elseif integrity < 85.0 then
            local tip_scale = math.clamp((integrity - 40.0) / 45.0, 0.22, 1.0)
            tip = math.floor(raw_tip * tip_scale + 0.5)
        end
    end

    -- Modificadores de parada
    local modifier_bonus = 0
    local mod_xp = 0
    if params.modifier == "silent" then
        modifier_bonus = math.floor(base_pay * (cfg.MODIFIER_SILENT_BONUS_PCT or 0.15) + 0.5)
        mod_xp = cfg.XP_SILENT_BONUS or 10
    elseif params.modifier == "urgent" and tip > 0 then
        local boosted_tip = math.floor(tip * (cfg.MODIFIER_URGENT_TIP_MULT or 1.60) + 0.5)
        modifier_bonus = math.max(0, boosted_tip - tip)
        tip = boosted_tip
        mod_xp = cfg.XP_URGENT_BONUS or 15
    end

    -- Multiplicador ambiental (noche / lluvia / tormenta sobre base + propina)
    local env_bonus = 0
    if cfg.ENABLE_ENV_BONUS and params.env_bonus_pct > 0.0 then
        env_bonus = math.floor((base_pay + tip) * params.env_bonus_pct + 0.5)
    end

    local rank_bonus = 0
    local streak_bonus = 0
    local xp_gain = 0
    if cfg.ENABLE_PROGRESSION then
        local tip_ref = if tip > 0 then tip else cfg.PROGRESSION_BASE_TIP_REF
        rank_bonus = math.floor(tip_ref * params.cur_rank.tipBonusPct + 0.5)
        streak_bonus = math.floor(tip_ref * params.streak_pct + 0.5)
        xp_gain = cfg.XP_BASE_PER_DELIVERY
            + (if tip > 0 then cfg.XP_FAST_BONUS else 0)
            + (if params.is_vip then cfg.XP_VIP_BONUS else 0)
            + mod_xp
    end

    local delivery_tier = "normal"
    if remaining_s < 30 then
        delivery_tier = "barely"
    elseif tip >= 50 or (params.route_elapsed_s <= (limit_s * 0.45) and integrity >= 70.0) then
        delivery_tier = "fast"
    end

    -- Nota: en "urgent", `modifier_bonus` ya se incorporó en `tip`; en "silent", se suma aparte al total.
    local extra_mod_cash = if params.modifier == "silent" then modifier_bonus else 0
    return {
        base_pay = base_pay,
        tip = tip,
        modifier_bonus = modifier_bonus,
        env_bonus = env_bonus,
        rank_bonus = rank_bonus,
        streak_bonus = streak_bonus,
        xp_gain = xp_gain,
        integrity = integrity,
        total = base_pay + tip + extra_mod_cash + env_bonus + rank_bonus + streak_bonus,
        delivery_tier = delivery_tier,
    }
end

-- ============================================================================
-- 5) Vehículo de trabajo opcional (aparcado realista + blip gris nativo + limpieza segura)
-- ============================================================================
local function handle_to_buf(ent: string): buffer
    local hbuf = buffer.create(16)
    buffer.writestring(hbuf, 0, ent, math.min(16, #ent))
    return hbuf
end

local function is_valid_ent(ent: any): boolean
    return type(ent) == "string" and #ent == 16 and vise.native.handle_valid(ent) and ViseHelpers.entity_exists(ent)
end

-- Comprueba si un hash 64-bit corresponde a bicicleta, moto, quad o vehículo no terrestre (nunca apto para reparto)
local function is_disallowed_model_hash64(h64: string): boolean
    if not vise.native.available() or #h64 <= 2 then
        return false
    end
    for _, native_name in ipairs({
        "VEHICLE::IS_THIS_MODEL_A_BICYCLE",
        "VEHICLE::IS_THIS_MODEL_A_BIKE",
        "VEHICLE::IS_THIS_MODEL_A_QUADBIKE",
        "VEHICLE::IS_THIS_MODEL_A_BOAT",
        "VEHICLE::IS_THIS_MODEL_A_HELI",
        "VEHICLE::IS_THIS_MODEL_A_PLANE",
        "VEHICLE::IS_THIS_MODEL_A_TRAIN",
    }) do
        if vise.native.resolve(native_name) ~= nil then
            local ok, res = pcall(vise.native.call, native_name, "u64->b", h64)
            if ok and res == true then
                return true
            end
        end
    end
    return false
end

-- Valida si una entidad vehículo existente es conducible y apta (descarta muertos, inutilizables y bicicletas)
function M.is_vehicle_usable_for_delivery(veh: any): (boolean, string)
    if not is_valid_ent(veh) then
        return false, "invalid"
    end
    if not vise.native.available() then
        return true, "ok"
    end
    local v = veh :: string
    if vise.native.resolve("ENTITY::IS_ENTITY_DEAD") ~= nil then
        local ok_d, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h->b", v)
        if ok_d and dead == true then
            return false, "dead"
        end
    end
    if vise.native.resolve("VEHICLE::IS_VEHICLE_DRIVEABLE") ~= nil then
        local ok_dr, driveable = pcall(vise.native.call, "VEHICLE::IS_VEHICLE_DRIVEABLE", "h,b->b", v, false)
        if ok_dr and driveable == false then
            return false, "undriveable"
        end
    end
    if vise.native.resolve("VEHICLE::GET_VEHICLE_CLASS") ~= nil then
        local ok_cls, vclass = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_CLASS", "h->i32", v)
        if ok_cls and type(vclass) == "number" and vclass == 13 then
            return false, "bicycle_class"
        end
    end
    local ok_m, model_hex = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", v)
    if ok_m and type(model_hex) == "string" and #model_hex > 2 then
        if vise.native.resolve("VEHICLE::IS_THIS_MODEL_A_BICYCLE") ~= nil then
            local ok_b, is_bic = pcall(vise.native.call, "VEHICLE::IS_THIS_MODEL_A_BICYCLE", "u64->b", model_hex)
            if ok_b and is_bic == true then
                return false, "bicycle_model"
            end
        end
    end
    return true, "ok"
end

-- Comprueba si el jugador ya trajo su propio vehículo apto cerca del local (<= WORK_VEHICLE_MAX_PLAYER_DIST_M).
-- Por defecto (`WORK_VEHICLE_CHECK_MODE = "last_only"`) solo mira el último vehículo real usado por el jugador;
-- los coches/bicis aparcados de NPCs NUNCA bloquean el spawn del vehículo de reparto.
function M.has_player_vehicle_nearby(ped: string, ox: number, oy: number, cfg: any): (boolean, string?)
    if not vise.native.available() then
        return false, nil
    end
    local max_d: number = cfg.WORK_VEHICLE_MAX_PLAYER_DIST_M or 35.0
    local candidates: { string } = {}

    local ok_cur, cur_v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, true)
    if ok_cur and is_valid_ent(cur_v) then
        table.insert(candidates, cur_v)
    end
    if vise.native.resolve("PED::_GET_LAST_VEHICLE_PED_WAS_USING") ~= nil then
        local ok_pv, pv = pcall(vise.native.call, "PED::_GET_LAST_VEHICLE_PED_WAS_USING", "h->h", ped)
        if ok_pv and is_valid_ent(pv) then
            table.insert(candidates, pv)
        end
    end
    if #candidates == 0 and vise.native.resolve("PLAYER::GET_PLAYERS_LAST_VEHICLE") ~= nil then
        local ok_lv, lv = pcall(vise.native.call, "PLAYER::GET_PLAYERS_LAST_VEHICLE", "->h")
        if ok_lv and is_valid_ent(lv) then
            table.insert(candidates, lv)
        end
    end

    for _, veh in ipairs(candidates) do
        local ok_c, vx, vy = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, false)
        if ok_c and type(vx) == "number" and type(vy) == "number" then
            local d = WorldNav.dist2d(ox, oy, vx, vy)
            if d <= max_d then
                local usable, reason = M.is_vehicle_usable_for_delivery(veh)
                if usable then
                    return true, veh
                end
                vise.log(string.format(
                    "[food_delivery] Vehículo trabajo: último vehículo del jugador a %.1f m descartado (%s); se spawneará furgoneta/coche.",
                    d,
                    reason
                ))
            end
        end
    end

    return false, nil
end

-- Elige SIEMPRE un vehículo de 4 ruedas con maletero/zona de carga real (furgonetas primero, sedanes 4p de respaldo).
-- Valida `STREAMING::IS_MODEL_VALID` y descarta cualquier bicicleta, moto o quad.
function M.choose_work_vehicle_model(_cfg: any, data: any, _is_double: boolean, _is_vip: boolean): (string?, boolean)
    local van_pool: { string } = (data.WORK_VEHICLE_MODELS and data.WORK_VEHICLE_MODELS.van) or {}
    local sedan_pool: { string } = (data.WORK_VEHICLE_MODELS and data.WORK_VEHICLE_MODELS.sedan) or {}

    local has_valid_native = vise.native.available() and vise.native.resolve("STREAMING::IS_MODEL_VALID") ~= nil
    local valid_vans: { string } = {}
    local valid_sedans: { string } = {}

    local function filter_pool(pool: { string }, out: { string })
        for _, name in ipairs(pool) do
            if not has_valid_native then
                table.insert(out, name)
            else
                local h64 = ViseHelpers.model_hash64(name)
                if h64 ~= nil and #h64 > 2 then
                    local ok_v, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", h64)
                    if ok_v and valid == true and not is_disallowed_model_hash64(h64) then
                        table.insert(out, name)
                    end
                end
            end
        end
    end

    filter_pool(van_pool, valid_vans)
    filter_pool(sedan_pool, valid_sedans)

    local chosen: string? = nil
    if #valid_vans > 0 then
        chosen = valid_vans[1]
    elseif #valid_sedans > 0 then
        chosen = valid_sedans[1]
    end

    local all_valid_str = table.concat(valid_vans, ", ")
    if #valid_sedans > 0 then
        if #all_valid_str > 0 then
            all_valid_str ..= " | respaldo: " .. table.concat(valid_sedans, ", ")
        else
            all_valid_str = "respaldo: " .. table.concat(valid_sedans, ", ")
        end
    end
    vise.log(string.format(
        "[food_delivery] Vehículo trabajo — modelos 4 ruedas validados (%d van, %d sedan): [%s] | elegido: %s",
        #valid_vans,
        #valid_sedans,
        all_valid_str,
        tostring(chosen or "ninguno")
    ))
    return chosen, false
end

-- Busca un punto despejado junto al arcén/parking entre 8 m y 45 m del local (con respaldo garantizado en calle/acera).
function M.find_parking_spot(origin: any, custom_parking: any, px: number, py: number, pz: number): (boolean, number, number, number, number, string)
    if origin ~= nil and custom_parking ~= nil then
        local manual = custom_parking[origin.id]
        if type(manual) == "table" and type(manual[1]) == "number" and type(manual[2]) == "number" and type(manual[3]) == "number" then
            return true, manual[1], manual[2], manual[3], (manual[4] or 0.0), "custom_parking"
        end
    end

    local ox = if origin ~= nil then origin.x else px
    local oy = if origin ~= nil then origin.y else py
    local oz = if origin ~= nil then origin.z else pz

    local has_node = vise.native.available() and vise.native.resolve("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING") ~= nil
    local has_side = vise.native.available() and vise.native.resolve("PATH::GET_POSITION_BY_SIDE_OF_ROAD") ~= nil
    local has_safe_ped = vise.native.available() and vise.native.resolve("PATH::GET_SAFE_COORD_FOR_PED") ~= nil

    local pos_buf = buffer.create(16)
    local hdg_buf = buffer.create(8)
    local side_buf = buffer.create(16)
    local safe_buf = buffer.create(16)

    -- Pasada 1 y 2: nodos de carretera + borde de calzada en 3 radios (14 m, 24 m, 36 m) x 6 ángulos
    local radii = { 14.0, 24.0, 36.0 }
    local best_strict: { x: number, y: number, z: number, h: number, d: number, src: string }? = nil
    local best_relaxed: { x: number, y: number, z: number, h: number, d: number, src: string }? = nil

    if has_node or has_side then
        for _, radius in ipairs(radii) do
            for k = 0, 5 do
                local ang = (k * (math.pi / 3.0)) + (radius * 0.11)
                local sx = ox + math.cos(ang) * radius
                local sy = oy + math.sin(ang) * radius
                local sz = oz

                local cx: number? = nil
                local cy: number? = nil
                local cz: number? = nil
                local heading_rad = ang
                local src = "road_node"

                if has_node then
                    local ok_n, found = pcall(
                        vise.native.call,
                        "PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING",
                        "v3,buf,buf,i32->b",
                        sx, sy, sz,
                        pos_buf, hdg_buf, 1
                    )
                    if ok_n and found == true then
                        local nx = buffer.readf32(pos_buf, 0)
                        local ny = buffer.readf32(pos_buf, 4)
                        local nz = buffer.readf32(pos_buf, 8)
                        local nh = buffer.readf32(hdg_buf, 0)
                        if nx == nx and ny == ny and nz == nz and (math.abs(nx) > 0.1 or math.abs(ny) > 0.1) then
                            heading_rad = if math.abs(nh) > 6.5 then math.rad(nh) else nh
                            -- Desplazar 2.2 m hacia el arcén derecho para no quedar en medio del carril
                            local rx = math.cos(heading_rad)
                            local ry = math.sin(heading_rad)
                            cx = nx + rx * 2.2
                            cy = ny + ry * 2.2
                            cz = nz
                        end
                    end
                end

                if has_side and cx ~= nil and cy ~= nil and cz ~= nil then
                    local ok_s, s_ok = pcall(
                        vise.native.call,
                        "PATH::GET_POSITION_BY_SIDE_OF_ROAD",
                        "v3,i32,buf->b",
                        cx, cy, cz,
                        0, side_buf
                    )
                    if ok_s and s_ok == true then
                        local rx = buffer.readf32(side_buf, 0)
                        local ry = buffer.readf32(side_buf, 4)
                        local rz = buffer.readf32(side_buf, 8)
                        if rx == rx and ry == ry and rz == rz and (math.abs(rx) > 0.1 or math.abs(ry) > 0.1) then
                            cx, cy, cz = rx, ry, rz
                            src = "side_of_road"
                        end
                    end
                end

                if cx ~= nil and cy ~= nil and cz ~= nil then
                    local d_store = WorldNav.dist2d(ox, oy, cx, cy)
                    if d_store >= 8.0 and d_store <= 45.0 then
                        local gz = WorldNav.resolve_ground_z(cx, cy, cz, cz, {
                            probe_offsets = { 1.5, 5.0 },
                            fallback_heights = {},
                            use_approx_fallback = false,
                        })
                        local dz = math.abs(gz - oz)
                        if dz <= 4.5 then
                            local blocker = WorldHelpers.get_nearest_vehicle({ cx, cy, gz }, 7.0)
                            if blocker == nil then
                                if best_strict == nil or d_store < best_strict.d then
                                    best_strict = { x = cx, y = cy, z = gz, h = heading_rad, d = d_store, src = src }
                                end
                            end
                        elseif dz <= 8.5 then
                            local blocker = WorldHelpers.get_nearest_vehicle({ cx, cy, gz }, 6.5)
                            if blocker == nil then
                                if best_relaxed == nil or d_store < best_relaxed.d then
                                    best_relaxed = { x = cx, y = cy, z = gz, h = heading_rad, d = d_store, src = src .. "_relaxed" }
                                end
                            end
                        end
                    end
                end
            end
            if best_strict ~= nil then
                break
            end
        end
    end

    if best_strict ~= nil then
        vise.log(string.format(
            "[food_delivery] Parking hallado (%s): (%.2f, %.2f, %.2f) dist=%.1f m hdg=%.2f",
            best_strict.src, best_strict.x, best_strict.y, best_strict.z, best_strict.d, best_strict.h
        ))
        return true, best_strict.x, best_strict.y, best_strict.z, best_strict.h, best_strict.src
    end
    if best_relaxed ~= nil then
        vise.log(string.format(
            "[food_delivery] Parking hallado (%s): (%.2f, %.2f, %.2f) dist=%.1f m hdg=%.2f",
            best_relaxed.src, best_relaxed.x, best_relaxed.y, best_relaxed.z, best_relaxed.d, best_relaxed.h
        ))
        return true, best_relaxed.x, best_relaxed.y, best_relaxed.z, best_relaxed.h, best_relaxed.src
    end

    -- Pasada 3 (respaldo fiable): buscar punto despejado a 12 m – 22 m vía GET_SAFE_COORD_FOR_PED o suelo real
    for _, radius in ipairs({ 13.0, 20.0 }) do
        for k = 0, 7 do
            local ang = k * (math.pi * 0.25)
            local sx = ox + math.cos(ang) * radius
            local sy = oy + math.sin(ang) * radius
            local sz = oz
            local fx, fy, fz = sx, sy, sz
            local src = "radial_ground_fallback"

            if has_safe_ped then
                local ok_sp, sp_ok = pcall(
                    vise.native.call,
                    "PATH::GET_SAFE_COORD_FOR_PED",
                    "v3,b,buf,i32->b",
                    sx, sy, sz,
                    false, safe_buf, 0
                )
                if ok_sp and sp_ok == true then
                    local rx = buffer.readf32(safe_buf, 0)
                    local ry = buffer.readf32(safe_buf, 4)
                    local rz = buffer.readf32(safe_buf, 8)
                    if rx == rx and ry == ry and rz == rz and (math.abs(rx) > 0.1 or math.abs(ry) > 0.1) then
                        fx, fy, fz = rx, ry, rz
                        src = "safe_coord_fallback"
                    end
                end
            end

            local d_store = WorldNav.dist2d(ox, oy, fx, fy)
            if d_store >= 7.0 and d_store <= 45.0 then
                local gz = WorldNav.resolve_ground_z(fx, fy, fz, oz, {
                    probe_offsets = { 2.0, 6.0 },
                    fallback_heights = { oz },
                    use_approx_fallback = true,
                })
                if math.abs(gz - oz) <= 6.0 then
                    local blocker = WorldHelpers.get_nearest_vehicle({ fx, fy, gz }, 6.5)
                    if blocker == nil then
                        vise.log(string.format(
                            "[food_delivery] Parking respaldo hallado (%s): (%.2f, %.2f, %.2f) dist=%.1f m",
                            src, fx, fy, gz, d_store
                        ))
                        return true, fx, fy, gz, ang, src
                    end
                end
            end
        end
    end

    vise.log(string.format(
        "[food_delivery] Parking fallido cerca de (%.2f, %.2f, %.2f): no_clear_spot (has_node=%s, has_side=%s, has_safe=%s)",
        ox, oy, oz, tostring(has_node), tostring(has_side), tostring(has_safe_ped)
    ))
    return false, 0, 0, 0, 0, "no_clear_spot"
end

function M.configure_spawned_work_vehicle(veh: string)
    if not is_valid_ent(veh) then
        return
    end
    ViseHelpers.set_vehicle_on_ground_properly(veh, true, 0, false)
    ViseHelpers.set_vehicle_doors_locked(veh, 1) -- desbloqueado (1 = unlocked)
    ViseHelpers.set_vehicle_lights(veh, 1) -- luces apagadas
    if vise.native.resolve("VEHICLE::SET_VEHICLE_ENGINE_ON") ~= nil then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, false, true, false)
    end
    if vise.native.resolve("ENTITY::SET_ENTITY_AS_MISSION_ENTITY") ~= nil then
        pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
    end
end

-- Adjunta el blip gris nativo de vehículo al vehículo de trabajo.
-- Nota: `GameUI.blip` con `text` falla si no está activo el bridge de texto libre -> reintentar sin `text`
-- y con fallback directo a `MAP::BLIP_ADD_FOR_ENTITY` para garantizar que el icono SIEMPRE aparezca en el minimapa.
function M.attach_work_vehicle_blip(veh: string, _is_scooter: boolean, label: string): number?
    if not is_valid_ent(veh) or not vise.native.available() then
        return nil
    end
    local sprite = M.SPRITE_VEHICLE_CAR

    -- 1) Intentar con GameUI.blip + etiqueta de texto libre (si el bridge de texto está cargado)
    local id1, err1 = GameUI.blip({
        entity = veh,
        style = M.BLIP_STYLE_PERSONAL_VEHICLE,
        sprite = sprite,
        color = M.COLOR_GREY,
        scale = 0.85,
        text = label,
    })
    if type(id1) == "number" and id1 ~= 0 then
        return id1
    end

    -- 2) Reintentar con GameUI.blip SIN `text` (evita el fallo `free-text blip labels require the native bridge`)
    local id2, err2 = GameUI.blip({
        entity = veh,
        style = M.BLIP_STYLE_PERSONAL_VEHICLE,
        sprite = sprite,
        color = M.COLOR_GREY,
        scale = 0.85,
    })
    if type(id2) == "number" and id2 ~= 0 then
        return id2
    end

    -- 3) Fallback nativo directo: MAP::BLIP_ADD_FOR_ENTITY + sprite coche + color gris
    local ok_raw, raw_id = pcall(
        vise.native.call,
        "MAP::BLIP_ADD_FOR_ENTITY",
        "u32,h,u32,i32,v3,b->i32",
        M.BLIP_STYLE_PERSONAL_VEHICLE,
        veh,
        0,
        0,
        0.0,
        0.0,
        0.0,
        false
    )
    if ok_raw and type(raw_id) == "number" and raw_id ~= 0 then
        pcall(vise.native.call, "MAP::SET_BLIP_SPRITE", "i32,u32,b->", raw_id, sprite, true)
        pcall(vise.native.call, "MAP::_BLIP_OVERRIDE_COLOUR", "i32,b,u32->b", raw_id, true, M.COLOR_GREY)
        pcall(vise.native.call, "HUD::SET_BLIP_SCALE", "i32,f32->b", raw_id, 0.85)
        return raw_id
    end

    vise.log(string.format(
        "[food_delivery] Aviso: no se pudo crear blip del vehículo trabajo (err1=%s, err2=%s, raw=%s)",
        tostring(err1),
        tostring(err2),
        tostring(raw_id)
    ))
    return nil
end

function M.delete_or_release_vehicle(veh: any, force_release_only: boolean)
    if not is_valid_ent(veh) then
        return
    end
    local hbuf = handle_to_buf(veh :: string)
    if not force_release_only and vise.native.resolve("VEHICLE::DELETE_VEHICLE") ~= nil then
        local ok = pcall(vise.native.call, "VEHICLE::DELETE_VEHICLE", "buf->", hbuf)
        if ok then
            return
        end
    end
    if vise.native.resolve("ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED") ~= nil then
        pcall(vise.native.call, "ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED", "buf->", hbuf)
    end
end

-- Catálogo oficial de pedidos (`carryStyle`: "box" | "beer" | "bag")
function M.build_order_catalog(cfg: any): { any }
    return {
        { label_key = "item_hot_food_box", kind = "burger", carryStyle = "box", model = "prop_am_ld_box_csc_mlm_dlvr1", trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_meal_box", kind = "burger", carryStyle = "box", model = "prop_am_box_cardboard_sahara_02a_carry", trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_thermal_bag", kind = "burger", carryStyle = "box", model = "prop_am_food_bag_hotbox_01a", trunk_pos = { 0.0, -1.65, 0.18 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_fastfood_bag", kind = "burger", carryStyle = "box", model = "prop_am_food_bag_l_01a", trunk_pos = { -0.15, -1.65, 0.18 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_ecola_pack", kind = "grocery", carryStyle = "box", model = "prop_am_soda_ecola_pack_01b", trunk_pos = { -0.16, -1.65, 0.16 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_sprunk_pack", kind = "grocery", carryStyle = "box", model = "prop_am_soda_sprunk_pack_01a", trunk_pos = { -0.16, -1.65, 0.16 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_azteca_pack", kind = "grocery", carryStyle = "box", model = "prop_am_soda_aztecagold_pack_01a", trunk_pos = { -0.16, -1.65, 0.16 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_piswasser_pack", kind = "grocery", carryStyle = "beer", model = "prop_am_beer_piswasser_pack_01a", carriable_config = cfg.CARRIABLE_CONFIG_BEER_PACK, carriable_slot = 0, carriable_flags = 512, trunk_pos = { 0.16, -1.65, 0.16 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_barracho_pack", kind = "grocery", carryStyle = "beer", model = "prop_am_beer_barracho_pack_01a", carriable_config = cfg.CARRIABLE_CONFIG_BEER_PACK, carriable_slot = 0, carriable_flags = 512, trunk_pos = { 0.16, -1.65, 0.16 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_piswasser_crate", kind = "grocery", carryStyle = "beer", model = "prop_am_crate_beer_pisswasser_01b_carry", carriable_config = cfg.CARRIABLE_CONFIG_BEER_CRATE, carriable_slot = cfg.CARRIABLE_SLOT_BEER_CRATE, carriable_flags = 256, trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_pizza_box", kind = "grocery", carryStyle = "box", model = "prop_am_pizza_box_barrenland_01a", trunk_pos = { -0.10, -1.65, 0.18 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_247_bag", kind = "grocery", carryStyle = "box", model = "prop_am_food_bag_m_01a", trunk_pos = { -0.15, -1.65, 0.18 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_pantry_box", kind = "grocery", carryStyle = "box", model = "prop_am_box_cardboard_sahara_02a_carry", trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_vip_catering", kind = "burger", carryStyle = "box", model = "prop_am_ld_box_csc_mlm_dlvr1", vip_only = true, extra_pay = 110, extra_time_s = 45, trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_vip_beer", kind = "grocery", carryStyle = "beer", model = "prop_am_crate_beer_pisswasser_01b_carry", carriable_config = cfg.CARRIABLE_CONFIG_BEER_CRATE, carriable_slot = cfg.CARRIABLE_SLOT_BEER_CRATE, carriable_flags = 256, vip_only = true, extra_pay = 125, extra_time_s = 45, trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_vip_cans", kind = "grocery", carryStyle = "box", model = "prop_am_soda_ecola_pack_01b", vip_only = true, extra_pay = 100, extra_time_s = 40, trunk_pos = { -0.16, -1.65, 0.16 }, trunk_rot = { 0.0, 0.0, 0.0 } },
    }
end

return M
