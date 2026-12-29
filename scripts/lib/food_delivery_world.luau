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
-- 2) Ventajas tangibles por rango (Novato / Express / VIP) y rutas multiparada
-- ============================================================================
function M.get_rank_perks(rank_id: string?): {
    fragile_dmg_mult: number,
    general_dmg_mult: number,
    urgent_extra_s: number,
    perfect_tip_bonus_pct: number,
    unlocks_catering: boolean,
    perk_key: string,
}
    if rank_id == "vip" then
        return {
            fragile_dmg_mult = 0.65, -- -35% daño en frágiles / cervezas
            general_dmg_mult = 0.85, -- -15% daño general por impactos
            urgent_extra_s = 30,     -- +30 s extra en pedidos urgent
            perfect_tip_bonus_pct = 0.20, -- +20% propina en entrega perfecta (100% integridad, modo realista)
            unlocks_catering = true,
            perk_key = "rank_perk_vip",
        }
    elseif rank_id == "express" then
        return {
            fragile_dmg_mult = 0.80, -- -20% daño en frágiles / cervezas
            general_dmg_mult = 1.00,
            urgent_extra_s = 15,     -- +15 s extra en pedidos urgent
            perfect_tip_bonus_pct = 0.00,
            unlocks_catering = false,
            perk_key = "rank_perk_express",
        }
    end
    return {
        fragile_dmg_mult = 1.00,
        general_dmg_mult = 1.00,
        urgent_extra_s = 0,
        perfect_tip_bonus_pct = 0.00,
        unlocks_catering = false,
        perk_key = "rank_perk_novato",
    }
end

function M.apply_rank_damage_perks(damage: number, is_beer: boolean, cfg: any, rank_id: string?, fleet_armor_mult: number?): number
    local perks = if cfg.ENABLE_PROGRESSION then M.get_rank_perks(rank_id) else M.get_rank_perks("novato")
    local armor = if type(fleet_armor_mult) == "number" and fleet_armor_mult > 0.1 and fleet_armor_mult <= 1.0 then fleet_armor_mult else 1.0
    local out = damage * perks.general_dmg_mult * armor
    if is_beer then
        out *= (cfg.CARGO_FRAGILE_BEER_MULT or 1.35) * perks.fragile_dmg_mult
    end
    return out
end

-- Selecciona siguiente parada cercana (2.ª en dobles o 3.ª en catering VIP), excluyendo `excluded_ids`.
function M.pick_next_stop(
    anchor: any,
    excluded_ids: { [string]: boolean },
    dropoffs: { any },
    pickups: { any },
    is_recent_fn: (string) -> boolean,
    cfg: any,
    min_override: number?,
    max_override: number?
): (any?, number)
    local min_d: number = min_override or cfg.DOUBLE_SECOND_STOP_MIN_M or 120.0
    local max_d: number = max_override or cfg.DOUBLE_SECOND_STOP_MAX_M or 650.0
    local wide_max: number = math.max(max_d, 1100.0)

    local same_zone_tight: { any } = {}
    local any_zone_tight: { any } = {}
    local same_zone_wide: { any } = {}
    local any_zone_wide: { any } = {}

    local function consider(cand: any)
        if cand == nil or excluded_ids[cand.id] then
            return
        end
        if is_recent_fn(cand.id) then
            return
        end
        local d = WorldNav.dist2d(anchor.x, anchor.y, cand.x, cand.y)
        if d < min_d or d > wide_max then
            return
        end
        local same_z = (anchor.zone ~= nil and cand.zone ~= nil and anchor.zone == cand.zone)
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
    return chosen, WorldNav.dist2d(anchor.x, anchor.y, chosen.x, chosen.y)
end

function M.pick_second_stop(
    dest1: any,
    origin_id: string?,
    dropoffs: { any },
    pickups: { any },
    is_recent_fn: (string) -> boolean,
    cfg: any
): (any?, number)
    local excl: { [string]: boolean } = { [dest1.id] = true }
    if origin_id ~= nil then
        excl[origin_id] = true
    end
    return M.pick_next_stop(dest1, excl, dropoffs, pickups, is_recent_fn, cfg)
end

-- Construye la lista completa de paradas (1 normal, 2 doble Express/VIP o 3 catering VIP) + tiempo límite.
function M.build_route_stops(params: {
    cfg: any,
    data: any,
    l10n: any,
    prog: any,
    customer: any,
    ped: string,
    pz: number,
    origin_id: string?,
    origin_kind: string,
    origin_x: number,
    origin_y: number,
    dest1: any,
    item1: any,
    is_vip: boolean,
    cur_rank: any,
    app_offer: any?,
    env_snap: any,
    pkg_x: number,
    pkg_y: number,
    pkg_z: number,
}): ({ any }, number, boolean, boolean)
    local cfg = params.cfg
    local cur_rank = params.cur_rank
    local perks = if cfg.ENABLE_PROGRESSION then M.get_rank_perks(cur_rank.id) else M.get_rank_perks("novato")

    local function make_stop_dest(d: any): any
        return {
            id = d.id,
            name = params.l10n.get_dropoff_display_name(d),
            name_en = d.name_en,
            zone = d.zone,
            x = d.x,
            y = d.y,
            z = d.z,
            vip_only = d.vip_only,
        }
    end

    local raw_dests: { any } = { params.dest1 }
    local excl: { [string]: boolean } = { [params.dest1.id] = true }
    if params.origin_id ~= nil then
        excl[params.origin_id] = true
    end

    local is_catering = false
    if params.app_offer ~= nil then
        if params.app_offer.is_double and params.app_offer.dest2 ~= nil then
            table.insert(raw_dests, params.app_offer.dest2)
            excl[params.app_offer.dest2.id] = true
            params.prog.record_recent_delivery_id(params.app_offer.dest2.id)
        end
    elseif cfg.ENABLE_DOUBLE_DELIVERIES and cfg.ENABLE_PROGRESSION then
        -- Comprobar primero Catering VIP de 3 paradas (1/3 -> 2/3 -> 3/3)
        local want_catering = perks.unlocks_catering
            and cfg.ENABLE_VIP_CATERING == true
            and (cfg.VIP_CATERING_CHANCE or 0.20) > 0.0
            and math.random() <= (cfg.VIP_CATERING_CHANCE or 0.20)
        if want_catering then
            local d2 = M.pick_next_stop(params.dest1, excl, params.data.DROP_OFF_POINTS, params.data.PICKUP_POINTS, params.prog.is_recent_delivery_id, cfg)
            if d2 ~= nil then
                excl[d2.id] = true
                local d3 = M.pick_next_stop(d2, excl, params.data.DROP_OFF_POINTS, params.data.PICKUP_POINTS, params.prog.is_recent_delivery_id, cfg)
                if d3 ~= nil then
                    table.insert(raw_dests, d2)
                    table.insert(raw_dests, d3)
                    params.prog.record_recent_delivery_id(d2.id)
                    params.prog.record_recent_delivery_id(d3.id)
                    is_catering = true
                else
                    table.insert(raw_dests, d2)
                    params.prog.record_recent_delivery_id(d2.id)
                end
            end
        else
            local dbl_chance = if cur_rank.id == "vip"
                then cfg.DOUBLE_CHANCE_VIP
                elseif cur_rank.id == "express" then cfg.DOUBLE_CHANCE_EXPRESS
                else 0.0
            if dbl_chance > 0.0 and math.random() <= dbl_chance then
                local d2 = M.pick_next_stop(params.dest1, excl, params.data.DROP_OFF_POINTS, params.data.PICKUP_POINTS, params.prog.is_recent_delivery_id, cfg)
                if d2 ~= nil then
                    table.insert(raw_dests, d2)
                    params.prog.record_recent_delivery_id(d2.id)
                end
            end
        end
    end

    -- Ordenar paradas por cercanía progresiva desde el origen
    local dest_objs: { any } = {}
    for _, rd in ipairs(raw_dests) do
        table.insert(dest_objs, make_stop_dest(rd))
    end
    table.sort(dest_objs, function(a: any, b: any): boolean
        return WorldNav.dist2d(params.origin_x, params.origin_y, a.x, a.y) < WorldNav.dist2d(params.origin_x, params.origin_y, b.x, b.y)
    end)

    local is_multi = #dest_objs > 1
    local stops: { any } = {}
    local prev_x, prev_y = params.origin_x, params.origin_y
    local extra_legs_m = 0.0
    local assigned_mod = false
    for idx, d_obj in ipairs(dest_objs) do
        local item = if idx == 1 then params.item1 else params.prog.pick_random_order(params.origin_kind, cur_rank)
        local leg = WorldNav.dist2d(prev_x, prev_y, d_obj.x, d_obj.y)
        if idx > 1 then
            extra_legs_m += leg
        end
        prev_x, prev_y = d_obj.x, d_obj.y
        local raw_bp = cfg.BASE_PAY_MIN + math.floor((leg / 100.0) * cfg.PAY_PER_100M)
        local bp = if cfg.ENABLE_PROGRESSION then math.floor(raw_bp * cur_rank.basePayMult + 0.5) + (item.extra_pay or 0) else raw_bp
        local mod: string? = nil
        if not assigned_mod and not is_catering then
            mod = M.roll_order_modifier(cfg, item, is_multi)
            if mod ~= nil then
                assigned_mod = true
            end
        end
        local sx, sy, sz = params.pkg_x, params.pkg_y, params.pkg_z
        if idx >= 2 then
            sx, sy, sz = params.customer.resolve_second_package_coords(params.ped, params.pkg_x, params.pkg_y, params.pkg_z, params.pz, idx)
        end
        local stop_vip = is_catering or (cfg.ENABLE_PROGRESSION and (item.vip_only == true or d_obj.vip_only == true or (idx == 1 and params.is_vip)))
        table.insert(stops, {
            dest = d_obj,
            item = item,
            base_pay = bp,
            modifier = mod,
            is_vip = stop_vip,
            integrity = 100.0,
            env_pct = params.env_snap.bonus_pct,
            env_key = params.env_snap.bonus_key,
            pkg_x = sx,
            pkg_y = sy,
            pkg_z = sz,
            prop = nil,
            spawn_task = nil,
            stowed = false,
        })
    end

    local first_stop = stops[1]
    local dist_m = WorldNav.dist2d(params.origin_x, params.origin_y, first_stop.dest.x, first_stop.dest.y)
    local extra_time_s = if cfg.ENABLE_PROGRESSION then cur_rank.extraTimeS + (first_stop.item.extra_time_s or 0) else 0
    if #stops >= 2 then
        extra_time_s += (#stops - 1) * (cfg.DOUBLE_EXTRA_TIME_S or 75) + math.floor((extra_legs_m / 100.0) * cfg.DELIVERY_SEC_PER_100M)
    end
    local max_limit_s = cfg.DELIVERY_MAX_LIMIT_S + extra_time_s
    local time_limit_s = math.floor(math.max(
        cfg.DELIVERY_MIN_LIMIT_S,
        math.min(max_limit_s, cfg.DELIVERY_BASE_TIME_S + (dist_m / 100.0) * cfg.DELIVERY_SEC_PER_100M + extra_time_s)
    ))

    local any_urgent = false
    for _, st in ipairs(stops) do
        if st.modifier == "urgent" then
            any_urgent = true
            break
        end
    end
    if any_urgent then
        time_limit_s = math.max(120, math.floor(time_limit_s * cfg.MODIFIER_URGENT_TIME_MULT + 0.5)) + perks.urgent_extra_s
    end

    return stops, time_limit_s, (#stops == 2), is_catering
end

-- Elige una furgoneta de empresa real (4 ruedas) verificada por STREAMING::IS_MODEL_VALID para rutas logísticas
function M.choose_logistics_van_model(data: any): string
    local van_pool: { string } = (data.WORK_VEHICLE_MODELS and data.WORK_VEHICLE_MODELS.van) or { "rumpo", "speedo", "burrito", "boxville" }
    local has_valid = vise.native.available() and vise.native.resolve("STREAMING::IS_MODEL_VALID") ~= nil
    local valid: { string } = {}
    for _, name in ipairs(van_pool) do
        if not has_valid then
            table.insert(valid, name)
        else
            local h64 = ViseHelpers.model_hash64(name)
            if h64 ~= nil and #h64 > 2 then
                local ok_v, ok_m = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", h64)
                if ok_v and ok_m == true then
                    table.insert(valid, name)
                end
            end
        end
    end
    if #valid > 0 then
        return valid[math.random(1, #valid)]
    end
    return "rumpo"
end

-- Construye una ruta logística fluida de 5 paradas (1/5 -> 5/5) desde un almacén usando nearest-neighbor
-- para evitar rodeos absurdos por todo el mapa, sin repetir destinos ni incluir zonas hostiles.
function M.build_logistics_5_stops(params: {
    cfg: any,
    data: any,
    l10n: any,
    prog: any,
    warehouse: any,
    cur_rank: any,
    env_snap: any,
}): ({ any }, number, number)
    local cfg = params.cfg
    local wh = params.warehouse
    local cur_rank = params.cur_rank
    local dropoffs: { any } = params.data.DROP_OFF_POINTS or {}

    local function make_stop_dest(d: any): any
        return {
            id = d.id,
            name = params.l10n.get_dropoff_display_name(d),
            name_en = d.name_en,
            zone = d.zone,
            x = d.x,
            y = d.y,
            z = d.z,
            vip_only = d.vip_only,
        }
    end

    local used_ids: { [string]: boolean } = {}
    local cur_x, cur_y = wh.x, wh.y
    local picked_dests: { any } = {}
    local total_dist_m = 0.0

    for step = 1, 5 do
        local min_d = if step == 1 then 320.0 else 180.0
        local max_d = if step == 1 then 1900.0 else 1350.0
        local tight: { { loc: any, dist: number } } = {}
        local wide: { { loc: any, dist: number } } = {}

        for _, loc in ipairs(dropoffs) do
            if not used_ids[loc.id] then
                local d = WorldNav.dist2d(cur_x, cur_y, loc.x, loc.y)
                if d >= min_d and d <= max_d then
                    table.insert(tight, { loc = loc, dist = d })
                elseif d >= 100.0 then
                    table.insert(wide, { loc = loc, dist = d })
                end
            end
        end

        local pool = if #tight > 0 then tight else wide
        if #pool == 0 then
            break
        end
        table.sort(pool, function(a, b)
            return a.dist < b.dist
        end)
        -- Elegir entre los 3 vecinos más cercanos (variedad sin romper la cadena nearest-neighbor)
        local top_k = math.min(3, #pool)
        local chosen = pool[math.random(1, top_k)]
        used_ids[chosen.loc.id] = true
        params.prog.record_recent_delivery_id(chosen.loc.id)
        table.insert(picked_dests, { dest = make_stop_dest(chosen.loc), leg_m = chosen.dist })
        total_dist_m += chosen.dist
        cur_x, cur_y = chosen.loc.x, chosen.loc.y
    end

    local stops: { any } = {}
    for _, entry in ipairs(picked_dests) do
        local kind = if math.random() < 0.65 then "grocery" else "burger"
        local item = params.prog.pick_random_order(kind, cur_rank)
        local raw_bp = cfg.BASE_PAY_MIN + math.floor((entry.leg_m / 100.0) * cfg.PAY_PER_100M)
        local bp = if cfg.ENABLE_PROGRESSION then math.floor(raw_bp * cur_rank.basePayMult + 0.5) + (item.extra_pay or 0) else raw_bp
        table.insert(stops, {
            dest = entry.dest,
            item = item,
            base_pay = bp,
            modifier = nil,
            is_vip = false,
            integrity = 100.0,
            env_pct = params.env_snap.bonus_pct,
            env_key = params.env_snap.bonus_key,
            pkg_x = wh.x,
            pkg_y = wh.y,
            pkg_z = wh.z,
            prop = nil,
            spawn_task = nil,
            stowed = true,
        })
    end

    -- Tiempo límite generoso proporcional a la distancia total de las 5 paradas (desactivado en modo chill)
    local sec_per_100 = (cfg.DELIVERY_SEC_PER_100M or 6.5) * 1.15
    local raw_limit = 180.0 + (total_dist_m / 100.0) * sec_per_100 + (#stops * 55.0)
    local time_limit_s = math.floor(math.clamp(raw_limit, 480.0, 1500.0) + 0.5)
    return stops, time_limit_s, total_dist_m
end

-- Evento aleatorio en ruta: cambio de dirección del cliente a mitad de camino (`drive_to_drop`).
-- Se evalúa UNA sola vez cuando el jugador entra en [180 m, 600 m] del destino tras recorrer parte del trayecto.
function M.maybe_trigger_reroute(params: {
    ctx: any,
    cfg: any,
    data: any,
    l10n: any,
    state: any,
    hud: any,
    blips: any,
    customer: any,
    T: any,
    px: number,
    py: number,
}): boolean
    local ctx = params.ctx
    local cfg = params.cfg
    if not cfg.ENABLE_RANDOM_EVENTS or ctx.data.reroute_triggered or ctx.data.reroute_checked then
        return false
    end
    local total_stops = if ctx.data.stops ~= nil then #ctx.data.stops else 1
    if total_stops >= 3 or ctx.data.modifier == "curbside" then
        ctx.data.reroute_checked = true
        return false
    end
    local dest = ctx.data.dest
    if dest == nil then
        return false
    end
    local d2 = WorldNav.dist2d(params.px, params.py, dest.x, dest.y)
    -- Esperar a que haya avanzado algo del trayecto (>= 8 s o >= 100 m desde origen) y esté entre 180 m y 600 m
    local origin = ctx.data.origin
    local from_origin = if origin ~= nil then WorldNav.dist2d(params.px, params.py, origin.x, origin.y) else 200.0
    if (ctx.data.route_elapsed_s or 0.0) < 8.0 and from_origin < 100.0 then
        return false
    end
    if d2 < 180.0 or d2 > 600.0 then
        return false
    end

    ctx.data.reroute_checked = true
    local chance = cfg.REROUTE_EVENT_CHANCE or 0.12
    if chance <= 0.0 or math.random() > chance then
        return false
    end

    local excl: { [string]: boolean } = { [dest.id] = true }
    if origin ~= nil and origin.id ~= nil then
        excl[origin.id] = true
    end
    if ctx.data.stops ~= nil then
        for _, st in ipairs(ctx.data.stops) do
            if st.dest ~= nil and st.dest.id ~= nil then
                excl[st.dest.id] = true
            end
        end
    end

    local cands: { { loc: any, dist: number } } = {}
    for _, loc in ipairs(params.data.DROP_OFF_POINTS) do
        if not excl[loc.id] then
            local alt_d = WorldNav.dist2d(dest.x, dest.y, loc.x, loc.y)
            if alt_d >= 150.0 and alt_d <= 550.0 then
                table.insert(cands, { loc = loc, dist = alt_d })
            end
        end
    end
    if #cands == 0 then
        return false
    end

    local pick = cands[math.random(1, #cands)]
    local alt = pick.loc
    local new_dest = {
        id = alt.id,
        name = params.l10n.get_dropoff_display_name(alt),
        name_en = alt.name_en,
        zone = alt.zone,
        x = alt.x,
        y = alt.y,
        z = alt.z,
        vip_only = alt.vip_only,
    }

    ctx.data.reroute_triggered = true
    local extra_pay = math.floor(45.0 + math.clamp((pick.dist - 150.0) / 400.0, 0.0, 1.0) * 30.0 + 0.5)
    ctx.data.dest = new_dest
    ctx.data.base_pay = (ctx.data.base_pay or 0) + extra_pay
    local s_idx: number = ctx.data.stop_index or 1
    if ctx.data.stops ~= nil and ctx.data.stops[s_idx] ~= nil then
        ctx.data.stops[s_idx].dest = new_dest
        ctx.data.stops[s_idx].base_pay = ctx.data.base_pay
    end
    params.state.active_dest_ref = new_dest

    if cfg.is_timer_active() then
        ctx.data.time_limit_s = (ctx.data.time_limit_s or 180) + 45
        params.hud.timer_hud_total_s = math.max(1, ctx.data.time_limit_s)
    end

    -- Limpiar spawn anterior, reiniciar zona y actualizar blip + ruta GPS nativa
    params.customer.cleanup_customer_spawn_state(ctx)
    if ctx.data.customerPed ~= nil then
        params.customer.delete_customer_ped_safe(ctx.data.customerPed)
        ctx.data.customerPed = nil
    end
    ctx.data.dest_ground_snapped = false
    ctx.data.customer_spawn_started = false
    ctx.data.drop_zone = WorldNav.ZoneWatch.new(new_dest.x, new_dest.y, new_dest.z, cfg.DROP_ARRIVE_RADIUS_M, cfg.DROP_ARRIVE_RADIUS_M + 8.0, {
        use_2d = true,
    })
    params.blips.set_delivery_blip(new_dest)
    params.hud.objective_last_text = ""
    params.hud.update_state_objective(ctx, "drive_to_drop")

    if vise.native.available() and vise.native.resolve("VISE::_PHONE_PLAY_SOUND") ~= nil then
        pcall(vise.native.call, "VISE::_PHONE_PLAY_SOUND", "u32->b", 0x175D347A)
    end
    params.hud.show_native_toast(
        params.T("toast_reroute_title"),
        params.T("toast_reroute_body", new_dest.name, extra_pay),
        5.5
    )
    vise.log(string.format(
        "[food_delivery] Evento REROUTE activado: '%s' -> '%s' (+%.0f m, +$%d, +45s=%s)",
        dest.name,
        new_dest.name,
        pick.dist,
        extra_pay,
        tostring(cfg.is_timer_active())
    ))
    return true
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
    local chill = cfg.GAMEPLAY_MODE == "chill"
    local timer_on = (not chill) and (cfg.ENABLE_DELIVERY_TIMER ~= false)
    -- Pesos: prioriza "urgent" en comida caliente (solo si el temporizador está activo)
    local w_silent = 34
    local w_curbside = 36
    local w_urgent = if not timer_on then 0 elseif is_double then 15 elseif is_hot then 50 else 30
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
    local chill = cfg.GAMEPLAY_MODE == "chill"
    local damage_on = (not chill) and (cfg.ENABLE_CARGO_DAMAGE == true)
    local timer_on = (not chill) and (cfg.ENABLE_DELIVERY_TIMER ~= false)

    local limit_s = math.max(1, params.time_limit_s)
    local remaining_s = if timer_on then math.max(0, math.ceil(limit_s - params.route_elapsed_s)) else limit_s
    local tip_cutoff = limit_s * cfg.TIP_TIME_RATIO
    local raw_tip = 0
    if timer_on and params.route_elapsed_s <= tip_cutoff then
        local speed_ratio = math.clamp((tip_cutoff - params.route_elapsed_s) / math.max(1.0, tip_cutoff), 0.0, 1.0)
        raw_tip = math.floor(25 + speed_ratio * (cfg.MAX_SPEED_TIP - 25))
    end

    local integrity = if damage_on then math.clamp(params.cargo_integrity, 0.0, 100.0) else 100.0
    local base_pay = params.raw_base_pay
    local tip = raw_tip
    if damage_on then
        if integrity < 50.0 then
            tip = 0
            local base_scale = 0.70 + 0.30 * (integrity / 50.0)
            base_pay = math.max(1, math.floor(params.raw_base_pay * base_scale + 0.5))
        elseif integrity < 85.0 then
            local tip_scale = math.clamp((integrity - 40.0) / 45.0, 0.22, 1.0)
            tip = math.floor(raw_tip * tip_scale + 0.5)
        elseif integrity >= 99.5 and tip > 0 and cfg.ENABLE_PROGRESSION and params.cur_rank ~= nil then
            -- Ventaja VIP: +20% adicional en propina por entrega perfecta (100% integridad en modo realista)
            local perks = M.get_rank_perks(params.cur_rank.id)
            if perks.perfect_tip_bonus_pct > 0.0 then
                tip += math.floor(tip * perks.perfect_tip_bonus_pct + 0.5)
            end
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
    if timer_on and remaining_s < 30 then
        delivery_tier = "barely"
    elseif tip >= 50 or (timer_on and params.route_elapsed_s <= (limit_s * 0.45) and integrity >= 70.0) then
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

-- Valida si una entidad vehículo existente es apta para reparto.
-- Solo rechaza si es inválida, está destruida (`IS_ENTITY_DEAD == true`) o es una bicicleta (`IS_THIS_MODEL_A_BICYCLE == true`).
-- Ante cualquier duda o fallo de `pcall`, devuelve siempre `true` para nunca bloquear al jugador.
function M.is_vehicle_usable_for_delivery(veh: any): (boolean, string)
    if not is_valid_ent(veh) then
        return false, "invalid"
    end
    if not vise.native.available() then
        return true, "ok"
    end
    local v = veh :: string
    if vise.native.resolve("ENTITY::IS_ENTITY_DEAD") ~= nil then
        local ok_d, dead = pcall(vise.native.call, "ENTITY::IS_ENTITY_DEAD", "h,b->b", v, false)
        if ok_d and dead == true then
            return false, "dead"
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

-- Comprueba si unas coordenadas (y el volumen alrededor del vehículo) caen dentro de algún interior (`~= 0`).
local function is_coord_inside_interior(x: number, y: number, z: number): boolean
    if not vise.native.available() or vise.native.resolve("INTERIOR::GET_INTERIOR_AT_COORDS") == nil then
        return false
    end
    local probes = {
        { x, y, z + 0.35 },
        { x, y, z + 1.45 },
        { x + 1.5, y, z + 0.8 },
        { x - 1.5, y, z + 0.8 },
        { x, y + 1.5, z + 0.8 },
        { x, y - 1.5, z + 0.8 },
    }
    for _, pt in ipairs(probes) do
        local ok, int_id = pcall(vise.native.call, "INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", pt[1], pt[2], pt[3])
        if ok and type(int_id) == "number" and int_id ~= 0 then
            return true
        end
    end
    return false
end

-- Resuelve el nodo de carretera exterior más cercano (<= 90 m 2D) para enrutar el GPS
-- sin mandar al jugador a callejones sin salida, patios interiores o puntos fuera de calzada.
-- Blindado con `pcall` y validaciones estrictas: nunca lanza excepción y siempre devuelve (x, y, z) como respaldo.
function M.resolve_gps_road_point(x: number, y: number, z: number): (number, number, number)
    if type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" or x ~= x or y ~= y or z ~= z then
        return x, y, z
    end
    local ok_all, rx, ry, rz = pcall(function(): (number, number, number)
        if not vise.native.available() or vise.native.resolve("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING") == nil then
            return x, y, z
        end
        local pos_buf = buffer.create(16)
        local hdg_buf = buffer.create(8)

        local best_x: number? = nil
        local best_y: number? = nil
        local best_z: number? = nil
        local best_d = 90.0001

        local probes = {
            { x, y },
            { x + 22.0, y },
            { x - 22.0, y },
            { x, y + 22.0 },
            { x, y - 22.0 },
        }
        for i, pr in ipairs(probes) do
            local ok_n, found = pcall(
                vise.native.call,
                "PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING",
                "v3,buf,buf,i32->b",
                pr[1], pr[2], z,
                pos_buf, hdg_buf, 1
            )
            if ok_n and found == true then
                local nx = buffer.readf32(pos_buf, 0)
                local ny = buffer.readf32(pos_buf, 4)
                local nz = buffer.readf32(pos_buf, 8)
                local finite_ok = nx == nx and ny == ny and nz == nz
                    and nx ~= math.huge and nx ~= -math.huge
                    and ny ~= math.huge and ny ~= -math.huge
                    and nz ~= math.huge and nz ~= -math.huge
                if finite_ok and (math.abs(nx) > 0.1 or math.abs(ny) > 0.1) then
                    local d2 = WorldNav.dist2d(x, y, nx, ny)
                    if d2 <= 90.0 and d2 < best_d and not is_coord_inside_interior(nx, ny, nz) then
                        best_d = d2
                        best_x, best_y, best_z = nx, ny, nz
                        if i == 1 and d2 <= 28.0 then
                            break
                        end
                    end
                end
            end
        end

        if best_x ~= nil and best_y ~= nil and best_z ~= nil then
            return best_x, best_y, best_z
        end
        return x, y, z
    end)

    if ok_all and type(rx) == "number" and type(ry) == "number" and type(rz) == "number"
        and rx == rx and ry == ry and rz == rz then
        return rx, ry, rz
    end
    return x, y, z
end

-- Busca ÚNICAMENTE un nodo real de calzada exterior libre (hasta 85 m para mercados cubiertos / centros comerciales).
-- Descarta cualquier coordenada en interiores (`GET_INTERIOR_AT_COORDS ~= 0`) y NO usa offsets ciegos alrededor del edificio.
function M.find_parking_spot(origin: any, custom_parking: any, px: number, py: number, pz: number): (boolean, number, number, number, number, string)
    if origin ~= nil and custom_parking ~= nil then
        local manual = custom_parking[origin.id]
        if type(manual) == "table" and type(manual[1]) == "number" and type(manual[2]) == "number" and type(manual[3]) == "number" then
            if not is_coord_inside_interior(manual[1], manual[2], manual[3]) then
                return true, manual[1], manual[2], manual[3], (manual[4] or 0.0), "custom_parking"
            end
        end
    end

    local ox = if origin ~= nil then origin.x else px
    local oy = if origin ~= nil then origin.y else py
    local oz = if origin ~= nil then origin.z else pz

    local has_node = vise.native.available() and vise.native.resolve("PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING") ~= nil
    local has_side = vise.native.available() and vise.native.resolve("PATH::GET_POSITION_BY_SIDE_OF_ROAD") ~= nil
    if not has_node then
        vise.log("[food_delivery] Parking omitido: PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING no disponible.")
        return false, 0, 0, 0, 0, "no_path_native"
    end

    local pos_buf = buffer.create(16)
    local hdg_buf = buffer.create(8)
    local side_buf = buffer.create(16)

    -- Probar anillos progresivos hasta 85 m (8 ángulos por anillo) para salir de mercados cubiertos y centros comerciales
    local radii = { 16.0, 28.0, 42.0, 58.0, 74.0 }
    local seen_nodes: { [string]: boolean } = {}
    local best_strict: { x: number, y: number, z: number, h: number, d: number, src: string }? = nil
    local best_relaxed: { x: number, y: number, z: number, h: number, d: number, src: string }? = nil

    local function evaluate_candidate(cx: number, cy: number, cz: number, heading_rad: number, src: string)
        local d_store = WorldNav.dist2d(ox, oy, cx, cy)
        local d_player = WorldNav.dist2d(px, py, cx, cy)
        if d_store < 9.0 or d_store > 85.0 or d_player < 7.0 then
            return
        end
        local gz, exact_ground = WorldNav.resolve_ground_z(cx, cy, cz + 1.5, cz, {
            probe_offsets = { 1.5, 4.0 },
            fallback_heights = {},
            use_approx_fallback = false,
        })
        if not exact_ground or math.abs(gz - cz) > 4.5 then
            return
        end
        local dz = math.abs(gz - oz)
        if dz > 12.0 then
            return
        end
        -- Prohibir estrictamente cualquier coordenada dentro de un interior o pegada a un techo/puesto interior
        if is_coord_inside_interior(cx, cy, gz) then
            return
        end
        -- Espacio libre real: sin vehículos a <= 6.5 m ni peatones a <= 3.2 m
        if WorldHelpers.get_nearest_vehicle({ cx, cy, gz }, 6.5) ~= nil then
            return
        end
        if WorldHelpers.get_nearest_ped({ cx, cy, gz }, 3.2) ~= nil then
            return
        end

        if dz <= 5.5 then
            if best_strict == nil or d_store < best_strict.d then
                best_strict = { x = cx, y = cy, z = gz, h = heading_rad, d = d_store, src = src }
            end
        else
            if best_relaxed == nil or d_store < best_relaxed.d then
                best_relaxed = { x = cx, y = cy, z = gz, h = heading_rad, d = d_store, src = src .. "_elev" }
            end
        end
    end

    for _, radius in ipairs(radii) do
        for k = 0, 7 do
            local ang = (k * (math.pi * 0.25)) + (radius * 0.07)
            local sx = ox + math.cos(ang) * radius
            local sy = oy + math.sin(ang) * radius

            local ok_n, found = pcall(
                vise.native.call,
                "PATH::GET_CLOSEST_VEHICLE_NODE_WITH_HEADING",
                "v3,buf,buf,i32->b",
                sx, sy, oz,
                pos_buf, hdg_buf, 1
            )
            if ok_n and found == true then
                local nx = buffer.readf32(pos_buf, 0)
                local ny = buffer.readf32(pos_buf, 4)
                local nz = buffer.readf32(pos_buf, 8)
                local nh = buffer.readf32(hdg_buf, 0)
                if nx == nx and ny == ny and nz == nz and (math.abs(nx) > 0.1 or math.abs(ny) > 0.1) then
                    local nkey = string.format("%d_%d", math.floor(nx * 0.5), math.floor(ny * 0.5))
                    if not seen_nodes[nkey] then
                        seen_nodes[nkey] = true
                        local heading_rad = if math.abs(nh) > 6.5 then math.rad(nh) else nh

                        -- Candidato A: borde real de esa misma calzada (solo si queda a <= 4.5 m del nodo de carretera)
                        if has_side then
                            local ok_s, s_ok = pcall(
                                vise.native.call,
                                "PATH::GET_POSITION_BY_SIDE_OF_ROAD",
                                "v3,i32,buf->b",
                                nx, ny, nz,
                                0, side_buf
                            )
                            if ok_s and s_ok == true then
                                local rx = buffer.readf32(side_buf, 0)
                                local ry = buffer.readf32(side_buf, 4)
                                local rz = buffer.readf32(side_buf, 8)
                                if rx == rx and ry == ry and rz == rz
                                    and (math.abs(rx) > 0.1 or math.abs(ry) > 0.1)
                                    and WorldNav.dist2d(nx, ny, rx, ry) <= 4.5
                                then
                                    evaluate_candidate(rx, ry, rz, heading_rad, "side_of_road")
                                end
                            end
                        end

                        -- Candidato B: el propio nodo real de carretera exterior
                        evaluate_candidate(nx, ny, nz, heading_rad, "road_node")
                    end
                end
            end
        end
        if best_strict ~= nil and best_strict.d <= 45.0 then
            break
        end
    end

    local chosen = best_strict or best_relaxed
    if chosen ~= nil then
        vise.log(string.format(
            "[food_delivery] Parking exterior hallado (%s): (%.2f, %.2f, %.2f) dist=%.1f m hdg=%.2f",
            chosen.src, chosen.x, chosen.y, chosen.z, chosen.d, chosen.h
        ))
        return true, chosen.x, chosen.y, chosen.z, chosen.h, chosen.src
    end

    vise.log(string.format(
        "[food_delivery] Parking omitido cerca de (%.2f, %.2f, %.2f): sin calzada exterior libre en <= 85 m (no se spawnea en edificio).",
        ox, oy, oz
    ))
    return false, 0, 0, 0, 0, "no_exterior_road_spot"
end

-- Configura el vehículo recién spawneado y valida que NO quedó en un interior ni colisionando atascado.
-- Devuelve `false` (y borra limpiamente el vehículo) si quedó dentro de un interior o incrustado en una pared.
function M.configure_spawned_work_vehicle(veh: string): boolean
    if not is_valid_ent(veh) then
        return false
    end
    ViseHelpers.set_vehicle_on_ground_properly(veh, true, 0, false)

    -- Comprobación post-spawn 1: `INTERIOR::GET_INTERIOR_FROM_ENTITY`
    if vise.native.available() and vise.native.resolve("INTERIOR::GET_INTERIOR_FROM_ENTITY") ~= nil then
        local ok_int, ent_int = pcall(vise.native.call, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", veh)
        if ok_int and type(ent_int) == "number" and ent_int ~= 0 then
            vise.log(string.format("[food_delivery] Vehículo trabajo quedó dentro de interior=%d -> eliminado limpiamente.", ent_int))
            M.delete_or_release_vehicle(veh, false)
            return false
        end
    end

    -- Comprobación post-spawn 2: coordenadas reales tras asentar en el suelo + colisión atascada
    if vise.native.available() then
        local ok_c, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, false)
        if ok_c and type(vx) == "number" and type(vy) == "number" and type(vz) == "number" then
            if is_coord_inside_interior(vx, vy, vz) then
                vise.log(string.format("[food_delivery] Vehículo trabajo asentó en interior en (%.2f, %.2f, %.2f) -> eliminado limpiamente.", vx, vy, vz))
                M.delete_or_release_vehicle(veh, false)
                return false
            end
        end
        if vise.native.resolve("ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING") ~= nil then
            local ok_col, collided = pcall(vise.native.call, "ENTITY::HAS_ENTITY_COLLIDED_WITH_ANYTHING", "h->b", veh)
            if ok_col and collided == true then
                vise.log("[food_delivery] Vehículo trabajo nació colisionando/atascado -> eliminado limpiamente.")
                M.delete_or_release_vehicle(veh, false)
                return false
            end
        end
    end

    ViseHelpers.set_vehicle_doors_locked(veh, 1) -- desbloqueado (1 = unlocked)
    ViseHelpers.set_vehicle_lights(veh, 1) -- luces apagadas
    if vise.native.resolve("VEHICLE::SET_VEHICLE_ENGINE_ON") ~= nil then
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", veh, false, true, false)
    end
    if vise.native.resolve("ENTITY::SET_ENTITY_AS_MISSION_ENTITY") ~= nil then
        pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", veh, true, true)
    end
    return true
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

-- Calcula (px, py, pz, rx, ry, rz, dbg_info) en espacio local del vehículo (bone_idx = 0)
-- adaptando el hueco del maletero por clase (`VEHICLE::GET_VEHICLE_CLASS`) y dimensiones reales
-- (`ENTITY::GET_ENTITY_MODEL` + `MISC::GET_MODEL_DIMENSIONS`), evitando atravesar lunetas o flotar.
function M.get_trunk_stow_offset(
    veh: string,
    item: any,
    slot_offset_x: number?,
    is_compact: boolean
): (number, number, number, number, number, number, any)
    local base_pos = if item ~= nil and type(item.trunk_pos) == "table" then item.trunk_pos else { 0.0, -1.65, 0.16 }
    local base_rot = if item ~= nil and type(item.trunk_rot) == "table" then item.trunk_rot else { 0.0, 0.0, 0.0 }
    local bx = base_pos[1] or 0.0
    local by = base_pos[2] or -1.65
    local bz = base_pos[3] or 0.16
    local rx = base_rot[1] or 0.0
    local ry = base_rot[2] or 0.0
    local rz = base_rot[3] or 0.0
    local off_x = slot_offset_x or 0.0

    local model_hex = "0x0"
    local vclass = -1
    local has_dims = false
    local min_x, min_y, min_z = 0.0, 0.0, 0.0
    local max_x, max_y, max_z = 0.0, 0.0, 0.0
    local boot_y_local: number? = nil

    if vise.native.available() and is_valid_ent(veh) then
        local ok_cls, vc = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_CLASS", "h->i32", veh)
        if ok_cls and type(vc) == "number" then
            vclass = vc
        end
        local ok_m, mh = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
        if ok_m and type(mh) == "string" and #mh > 2 then
            model_hex = mh
            if vise.native.resolve("MISC::GET_MODEL_DIMENSIONS") ~= nil then
                local min_b = buffer.create(16)
                local max_b = buffer.create(16)
                local ok_d = pcall(vise.native.call, "MISC::GET_MODEL_DIMENSIONS", "u64,buf,buf->", mh, min_b, max_b)
                if ok_d then
                    local dx0 = buffer.readf32(min_b, 0)
                    local dy0 = buffer.readf32(min_b, 4)
                    local dz0 = buffer.readf32(min_b, 8)
                    local dx1 = buffer.readf32(max_b, 0)
                    local dy1 = buffer.readf32(max_b, 4)
                    local dz1 = buffer.readf32(max_b, 8)
                    local fin = dx0 == dx0 and dy0 == dy0 and dz0 == dz0 and dx1 == dx1 and dy1 == dy1 and dz1 == dz1
                    if fin and dy0 <= -1.20 and dy0 >= -6.50 and dy1 >= 1.00 and (dz1 - dz0) >= 0.65 and (dz1 - dz0) <= 4.50 then
                        has_dims = true
                        min_x, min_y, min_z = dx0, dy0, dz0
                        max_x, max_y, max_z = dx1, dy1, dz1
                    end
                end
            end
        end
        -- Referencia opcional del hueso `boot` / `trunk` en espacio local del vehículo
        if not is_compact and vise.native.resolve("ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME") ~= nil
            and vise.native.resolve("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE") ~= nil
            and vise.native.resolve("ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS") ~= nil
        then
            local bidx = -1
            for _, bname in ipairs({ "boot", "trunk" }) do
                local ok_bi, idx = pcall(vise.native.call, "ENTITY::GET_ENTITY_BONE_INDEX_BY_NAME", "h,u32->i32", veh, vise.joaat(bname))
                if ok_bi and type(idx) == "number" and idx >= 0 then
                    bidx = idx
                    break
                end
            end
            if bidx >= 0 then
                local ok_wp, wx, wy, wz = pcall(vise.native.call, "ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", veh, bidx)
                if ok_wp and type(wx) == "number" and type(wy) == "number" and type(wz) == "number" and (wx ~= 0.0 or wy ~= 0.0 or wz ~= 0.0) then
                    local ok_lo, _lx, ly, _lz = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_GIVEN_WORLD_COORDS", "h,v3->v3", veh, wx, wy, wz)
                    if ok_lo and type(ly) == "number" and ly == ly and ly <= -1.10 and ly >= -3.40 then
                        boot_y_local = ly
                    end
                end
            end
        end
    end

    local item_model = tostring(if item ~= nil then item.model else "")
    local is_bag = string.find(item_model, "food_bag", 1, true) ~= nil
    local is_crate = string.find(item_model, "crate", 1, true) ~= nil

    local px, py, pz = bx + off_x, by, bz
    local profile = "default"

    if is_compact then
        -- 1) Motos / bicicletas / quads
        profile = "compact"
        px = off_x * 0.45
        py = -0.55
        pz = 0.35
    elseif vclass == 0 or vclass == 1 or vclass == 3 or vclass == 4 or vclass == 5 or vclass == 6 or vclass == 7 then
        -- 2) Sedanes, compactos, coupés, muscle, deportivos y superdeportivos
        profile = "sedan_coupe"
        local max_lat = if has_dims then math.clamp(max_x * 0.38, 0.24, 0.44) else 0.36
        px = math.clamp((bx * 0.65) + (off_x * 0.70), -max_lat, max_lat)

        if has_dims then
            -- Centro interior del hueco del maletero (~62 cm por delante del paragolpes trasero)
            py = math.clamp(min_y + 0.62, -2.18, -1.74)
            local floor_z = min_z + (max_z - min_z) * 0.36
            local prop_adj = if is_bag then 0.03 elseif is_crate then -0.04 else -0.02
            pz = math.clamp(floor_z + prop_adj, -0.08, 0.06)
        else
            py = if vclass == 0 then -1.78 else -1.94
            pz = if is_bag then 0.04 elseif is_crate then -0.05 else -0.02
        end
        if boot_y_local ~= nil and boot_y_local < py - 0.12 then
            -- Si el pivote del portón está aún más atrás, desplazar suavemente hacia el interior del hueco
            py = math.clamp(boot_y_local - 0.18, -2.15, -1.76)
        end
    elseif vclass == 2 or vclass == 9 then
        -- 3) SUVs, todoterrenos y pickups (asentado en el suelo de la caja/maletero, sin flotar)
        profile = "suv_pickup"
        local max_lat = if has_dims then math.clamp(max_x * 0.44, 0.28, 0.52) else 0.46
        px = math.clamp(bx + (off_x * 0.85), -max_lat, max_lat)

        if has_dims then
            py = math.clamp(min_y + 0.78, -2.42, -1.62)
            local bed_z = min_z + (max_z - min_z) * 0.35
            local prop_adj = if is_bag then 0.04 elseif is_crate then -0.03 else 0.0
            pz = math.clamp(bed_z + prop_adj, -0.06, 0.09)
        else
            py = -1.80
            pz = if is_crate then 0.02 elseif is_bag then 0.08 else 0.04
        end
    elseif vclass == 10 or vclass == 12 or vclass == 17 or vclass == 20 then
        -- 4) Furgonetas, industriales, servicios y comerciales
        profile = "van_truck"
        px = bx + off_x
        if has_dims and min_y < -2.85 then
            py = math.clamp(min_y + 1.15, -3.10, by)
        else
            py = by
        end
        pz = bz
    else
        -- Respaldo seguro para clases no contempladas
        profile = "fallback"
        px = math.clamp(bx + (off_x * 0.80), -0.44, 0.44)
        if has_dims then
            py = math.clamp(min_y + 0.68, -2.18, -1.70)
            pz = math.clamp(min_z + (max_z - min_z) * 0.37, -0.06, 0.08)
        else
            py = -1.85
            pz = 0.02
        end
    end

    local dbg_info = {
        model_veh = model_hex,
        vclass = vclass,
        profile = profile,
        has_dims = has_dims,
        min_y = min_y,
        max_y = max_y,
        item_model = item_model,
        px = px,
        py = py,
        pz = pz,
    }
    return px, py, pz, rx, ry, rz, dbg_info
end

function M.log_trunk_stow(cfg: any, dbg: any, attached_ok: boolean)
    if cfg == nil or cfg.DEBUG_LOGS ~= true or dbg == nil then
        return
    end
    vise.log(string.format(
        "[food_delivery] stow_trunk: veh=%s class=%d (%s, dims=%s) item=%s off=(%.2f, %.2f, %.2f) attached=%s",
        tostring(dbg.model_veh),
        tonumber(dbg.vclass) or -1,
        tostring(dbg.profile),
        tostring(dbg.has_dims),
        tostring(dbg.item_model),
        tonumber(dbg.px) or 0.0,
        tonumber(dbg.py) or 0.0,
        tonumber(dbg.pz) or 0.0,
        tostring(attached_ok)
    ))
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
        { label_key = "item_piswasser_crate", kind = "grocery", carryStyle = "beer", model = "prop_am_crate_beer_pisswasser_01b_carry", carriable_config = cfg.CARRIABLE_CONFIG_BEER_CRATE, carriable_slot = 0, carriable_flags = 512, trunk_pos = { 0.0, -1.65, 0.06 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_pizza_box", kind = "grocery", carryStyle = "box", model = "prop_am_pizza_box_barrenland_01a", trunk_pos = { -0.10, -1.65, 0.18 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_247_bag", kind = "grocery", carryStyle = "box", model = "prop_am_food_bag_m_01a", trunk_pos = { -0.15, -1.65, 0.18 }, trunk_rot = { 0.0, 0.0, 0.0 } },
        { label_key = "item_pantry_box", kind = "grocery", carryStyle = "box", model = "prop_am_box_cardboard_sahara_02a_carry", trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_vip_catering", kind = "burger", carryStyle = "box", model = "prop_am_ld_box_csc_mlm_dlvr1", vip_only = true, extra_pay = 110, extra_time_s = 45, trunk_pos = { 0.0, -1.65, 0.20 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_vip_beer", kind = "grocery", carryStyle = "beer", model = "prop_am_crate_beer_pisswasser_01b_carry", carriable_config = cfg.CARRIABLE_CONFIG_BEER_CRATE, carriable_slot = 0, carriable_flags = 512, vip_only = true, extra_pay = 125, extra_time_s = 45, trunk_pos = { 0.0, -1.65, 0.06 }, trunk_rot = { 0.0, 0.0, 1.5708 } },
        { label_key = "item_vip_cans", kind = "grocery", carryStyle = "box", model = "prop_am_soda_ecola_pack_01b", vip_only = true, extra_pay = 100, extra_time_s = 40, trunk_pos = { -0.16, -1.65, 0.16 }, trunk_rot = { 0.0, 0.0, 0.0 } },
    }
end

return M
