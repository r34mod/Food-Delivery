--!strict
-- ============================================================================
-- Food Delivery Mod — Vice Eats Logistics: Homestead-Style Dashboard (F9)
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_warehouses.luau
--
-- Features:
--   - Fullscreen translucent Homestead-style HUD (`vise.ui.on_hud`, ZERO natives)
--   - Live 3D Scripted Camera ONLY for WAREHOUSES (`CAMERA::*` + `STREAMING::*`)
--   - VEHICLES & STATISTICS keep the normal gameplay camera (ZERO 3D vehicle spawn,
--     ZERO streaming hitch) and display static real images via `vise.ui.draw_image`
--     both in the left card list and in a large preview banner on the right card:
--       `scripts/assets/food_delivery/<id>.png` or `.jpg`
--   - Persistent ownership in `vise.storage`:
--       `food_delivery_owned_warehouses`, `food_delivery_owned_vehicles`,
--       `food_delivery_active_vehicle`
-- ============================================================================

local WorldNav = require("world_nav")
local GameUI = require("game_ui")
local ViseHelpers = require("vise_helpers")

local Warehouses = {}

local STORAGE_KEY_WH = "food_delivery_owned_warehouses"
local STORAGE_KEY_VEH = "food_delivery_owned_vehicles"
local STORAGE_KEY_ACTIVE_VEH = "food_delivery_active_vehicle"

local BANK_PATHSET = 0x545AA73A -- ViseHelpers.CURRENCY_HASHES.PATHSET_PLAYER_CURRENCY_BANK
local WALLET_PATHSET = 0x96F2DE61 -- ViseHelpers.CURRENCY_HASHES.PATHSET_PLAYER_CURRENCY
local BLIP_STYLE_STORE = 0xFF09764C
local SPRITE_WAREHOUSE = 0x9386A142 -- joaat("blip_house") verified in 1.0.2.1
local COLOR_WAREHOUSE = vise.joaat("COLOR_BLUE")
local COLOR_WAREHOUSE_FORSALE = vise.joaat("COLOR_WHITE")
local PHONE_SOUND_CUE = 0x175D347A

local DEFAULT_CAM_HASH = vise.joaat("DEFAULT_SCRIPTED_CAMERA")
local ROT_ORDER_ZYX = 2

local FONT_CONDENSED_PATH = "C:\\Windows\\Fonts\\bahnschrift.ttf"
local FONT_BODY_PATH = "C:\\Windows\\Fonts\\segoeui.ttf"
-- VISE 1.1 `vise.ui.draw_image` resuelve rutas relativas a `scripts/` (p. ej. "assets/food_delivery/veh_mule.jpg")
local ASSET_DIRS: { string } = {
    "assets/food_delivery/",
    "scripts/assets/food_delivery/",
}

-- Verified GTA VI 1.0.2.1 control hashes (from VISE `ui_kit_game.luau`)
local PAD_READ: { [string]: { number } } = {
    up = { 0x911CB09E, 0x0DC15ADD, 0x6319DB71 },
    down = { 0x4403F97F, 0xB1DA5574, 0x05CA7C52 },
    accept = { 0x43DBF61F, 0x37933367, 0xC7B5340A },
    alt = { 0xFBD7B3E6, 0xA4DB0458, 0x6DB8C62F },
    extra = { 0xD596CFB0, 0x771D6E13, 0x7C0162C0 },
    tab_left = { 0xCBD5B26E, 0xE624C062, 0xE885EF16 },
    tab_right = { 0x110AD1D2, 0x91E9231C, 0x17BEC168 },
}

local GAMEPLAY_BLOCK: { number } = {
    0x4CF871D0, -- phone
    0x0F39B3D4, -- radar mode
    0x972F8D1E, -- character wheel
    0xE8342FF2, -- multiplayer info
    0x580C4473, -- HUD special
    0xF1301666, -- vehicle headlight
    0xAC4BD4F1, -- wheel menu
    0xD9D0E1C0, -- jump
    0x8FFC75D6, -- sprint
    0xCEFD9220, -- enter vehicle
    0x07CE1E61, -- attack
    0xF84FA74F, -- aim
    0xB2F377E8, -- melee
    0xE30CD707, -- reload
    0xDE794E3E, -- cover
    0xDB096B85, -- duck
    0x06052D11, -- dive
    0x7DCA9C75, -- talk
    0xB73BCA77, -- context
    0xF19BE385, -- context secondary
    0x9469BE68, -- draw weapon
    0xCEE12B50, -- special ability
    0xD0842EDF, -- next weapon
    0xF78D7337, -- previous weapon
    0x7F8D09B8, -- next camera
    0x9959A6F0, -- look behind
    0xF8982F00, -- lock-on
    0xF63A17F9,
    0x26A18F47,
    0x09A92B8B,
    0xF6BB7378,
    0x424BD2D2, -- interact
    0xFEFAB9B4, -- vehicle exit
    0x63A0D258, -- horn
    0x65D24C98, -- handbrake
    0x22E0F7E7,
    0x9785CE13, -- radio
    0x889A626F, -- vehicle weapon
    0x4D8FB4C1,
    0xFDA83190, -- move
}

-- Keyboard virtual key codes
local VK_TAB = 0x09
local VK_RETURN = 0x0D
local VK_SPACE = 0x20
local VK_BACK = 0x08
local VK_UP = 0x26
local VK_DOWN = 0x28
local VK_1 = 0x31
local VK_2 = 0x32
local VK_3 = 0x33
local VK_W = 0x57
local VK_S = 0x53
local VK_Q = 0x51
local VK_E = 0x45
local VK_F = 0x46
local VK_G = 0x47

export type WarehouseSpec = {
    id: string,
    name_es: string,
    name_en: string,
    zone: string,
    x: number,
    y: number,
    z: number,
    price: number,
    bonus_pct: number,
    tier: number,
    cam_angle: number, -- initial azimuth around building (radians)
    cam_dist: number, -- camera distance from building (18..22 m)
    cam_height: number, -- camera height above z (6..8 m)
    accent: { number },
}

export type FleetVehicleSpec = {
    id: string,
    model: string,
    name: string,
    category: "van" | "truck",
    class_key: string,
    price: number,
    bonus_pct: number,
    armor_mult: number,
    free_default: boolean,
    cam_dist: number,
    cam_height: number,
    accent: { number },
}

-- 15 almacenes reales repartidos por todo Leonida (coordenadas exteriores verificadas no hostiles)
Warehouses.CATALOG = {
    {
        id = "wh_industrial_south",
        name_es = "Almacén Sur — Industrial",
        name_en = "South Depot — Industrial",
        zone = "Distrito Industrial",
        x = -2247.96,
        y = 296.70,
        z = 5.00,
        price = 25000,
        bonus_pct = 0.05,
        tier = 1,
        cam_angle = 0.75,
        cam_dist = 20.0,
        cam_height = 7.0,
        accent = { 0.88, 0.68, 0.38 },
    },
    {
        id = "wh_suburbs_south",
        name_es = "Depósito — Suburbios Sur",
        name_en = "South Suburbs Depot",
        zone = "Suburbios Sur",
        x = -1157.93,
        y = -134.54,
        z = 2.50,
        price = 35000,
        bonus_pct = 0.05,
        tier = 1,
        cam_angle = 1.25,
        cam_dist = 19.5,
        cam_height = 6.8,
        accent = { 0.72, 0.78, 0.86 },
    },
    {
        id = "wh_marsh_bend",
        name_es = "Depósito — Marsh Bend",
        name_en = "Marsh Bend Depot",
        zone = "Keys Norte",
        x = -2356.60,
        y = -3427.60,
        z = 8.60,
        price = 42000,
        bonus_pct = 0.06,
        tier = 1,
        cam_angle = 1.55,
        cam_dist = 19.5,
        cam_height = 6.8,
        accent = { 0.56, 0.78, 0.68 },
    },
    {
        id = "wh_crosstown",
        name_es = "Nave Urbana — Crosstown",
        name_en = "Crosstown Urban Depot",
        zone = "Downtown Sur",
        x = -1407.90,
        y = -702.20,
        z = 3.20,
        price = 48000,
        bonus_pct = 0.06,
        tier = 1,
        cam_angle = 2.20,
        cam_dist = 19.5,
        cam_height = 6.8,
        accent = { 0.76, 0.76, 0.86 },
    },
    {
        id = "wh_tidepool_keys",
        name_es = "Base Costera — Tidepool Keys",
        name_en = "Tidepool Keys Depot",
        zone = "Leonida Keys",
        x = -2327.90,
        y = -5696.80,
        z = 3.60,
        price = 55000,
        bonus_pct = 0.07,
        tier = 1,
        cam_angle = 0.50,
        cam_dist = 20.0,
        cam_height = 7.0,
        accent = { 0.42, 0.84, 0.86 },
    },
    {
        id = "wh_vice_north",
        name_es = "Nave Logística — Vice Norte",
        name_en = "North Vice Logistics Bay",
        zone = "Vice Norte",
        x = -252.93,
        y = 1947.69,
        z = 4.00,
        price = 65000,
        bonus_pct = 0.08,
        tier = 2,
        cam_angle = 2.10,
        cam_dist = 20.5,
        cam_height = 7.2,
        accent = { 0.90, 0.54, 0.66 },
    },
    {
        id = "wh_cutwater",
        name_es = "Muelle Logístico — Cutwater",
        name_en = "Cutwater Logistics Bay",
        zone = "Vice Oeste",
        x = -981.10,
        y = 1390.60,
        z = 4.40,
        price = 72000,
        bonus_pct = 0.09,
        tier = 2,
        cam_angle = 1.90,
        cam_dist = 20.5,
        cam_height = 7.2,
        accent = { 0.52, 0.76, 0.90 },
    },
    {
        id = "wh_lowlands_depot",
        name_es = "Base Logística — Lowlands",
        name_en = "Lowlands Logistics Base",
        zone = "Lowlands",
        x = -3971.04,
        y = 5010.38,
        z = 19.24,
        price = 80000,
        bonus_pct = 0.10,
        tier = 2,
        cam_angle = 0.40,
        cam_dist = 21.0,
        cam_height = 7.5,
        accent = { 0.86, 0.74, 0.42 },
    },
    {
        id = "wh_hillcrest_rural",
        name_es = "Almacén Rural — Hillcrest",
        name_en = "Hillcrest Rural Depot",
        zone = "Periferia Norte",
        x = -5458.20,
        y = 3596.50,
        z = 68.40,
        price = 88000,
        bonus_pct = 0.10,
        tier = 2,
        cam_angle = 2.85,
        cam_dist = 20.5,
        cam_height = 7.2,
        accent = { 0.64, 0.80, 0.52 },
    },
    {
        id = "wh_marina_north",
        name_es = "Terminal Carga — Marina Norte",
        name_en = "North Marina Cargo Terminal",
        zone = "Marina Norte",
        x = -4204.60,
        y = -262.64,
        z = 13.00,
        price = 95000,
        bonus_pct = 0.10,
        tier = 2,
        cam_angle = 1.65,
        cam_dist = 21.0,
        cam_height = 7.5,
        accent = { 0.48, 0.82, 0.78 },
    },
    {
        id = "wh_west_cape",
        name_es = "Terminal Oeste — West Cape",
        name_en = "West Cape Freight Bay",
        zone = "Costa Oeste",
        x = -6826.30,
        y = 18.80,
        z = 8.40,
        price = 105000,
        bonus_pct = 0.11,
        tier = 2,
        cam_angle = 0.90,
        cam_dist = 21.0,
        cam_height = 7.4,
        accent = { 0.84, 0.66, 0.46 },
    },
    {
        id = "wh_grassrivers_hub",
        name_es = "Centro Ruta — Grassrivers",
        name_en = "Grassrivers Freight Hub",
        zone = "Grassrivers",
        x = -6305.43,
        y = 4225.57,
        z = 24.60,
        price = 115000,
        bonus_pct = 0.12,
        tier = 2,
        cam_angle = 2.60,
        cam_dist = 21.0,
        cam_height = 7.2,
        accent = { 0.50, 0.80, 0.58 },
    },
    {
        id = "wh_north_surf",
        name_es = "Centro Norte — North Surf",
        name_en = "North Surf Distribution Hub",
        zone = "Vice Beach Norte",
        x = 1511.30,
        y = 2052.30,
        z = 5.60,
        price = 128000,
        bonus_pct = 0.14,
        tier = 3,
        cam_angle = 3.15,
        cam_dist = 21.5,
        cam_height = 7.6,
        accent = { 0.94, 0.58, 0.72 },
    },
    {
        id = "wh_vice_beach_south",
        name_es = "Distribución — Vice Beach Sur",
        name_en = "South Beach Distribution",
        zone = "Vice Beach Sur",
        x = 1826.66,
        y = 917.05,
        z = 4.77,
        price = 145000,
        bonus_pct = 0.15,
        tier = 3,
        cam_angle = 3.40,
        cam_dist = 21.5,
        cam_height = 7.8,
        accent = { 0.94, 0.64, 0.40 },
    },
    {
        id = "wh_industrial_hq",
        name_es = "Sede Central — Leonida HQ",
        name_en = "Leonida Central Logistics HQ",
        zone = "Distrito Industrial",
        x = -1828.33,
        y = 358.36,
        z = 4.01,
        price = 180000,
        bonus_pct = 0.15,
        tier = 3,
        cam_angle = 0.95,
        cam_dist = 22.0,
        cam_height = 8.0,
        accent = { 0.96, 0.82, 0.38 },
    },
} :: { WarehouseSpec }

-- 3 interiores físicos reales de garajes/naves industriales existentes en GTA VI 1.0.2.1 (colisión sólida verificada):
--   Tier 1: Canal Yard Garage  | Tier 2: Foundry Garage  | Tier 3: Tandem Garage (doble bahía)
local WAREHOUSE_INTERIORS: { [number]: {
    name: string,
    spawn_x: number, spawn_y: number, spawn_z: number, spawn_hdg: number,
    exit_x: number, exit_y: number, exit_z: number,
    desk_x: number, desk_y: number, desk_z: number,
} } = {
    [1] = {
        name = "Canal Yard Depot Interior",
        spawn_x = -1366.79, spawn_y = -378.48, spawn_z = 4.05, spawn_hdg = 2.40,
        exit_x = -1364.80, exit_y = -376.60, exit_z = 4.05,
        desk_x = -1369.25, desk_y = -379.58, desk_z = 4.05,
    },
    [2] = {
        name = "Foundry Logistics Interior",
        spawn_x = -347.11, spawn_y = 1709.13, spawn_z = 3.84, spawn_hdg = 1.05,
        exit_x = -344.20, exit_y = 1708.10, exit_z = 3.84,
        desk_x = -348.79, desk_y = 1708.18, desk_z = 3.84,
    },
    [3] = {
        name = "Tandem Flagship Hub Interior",
        spawn_x = 1661.24, spawn_y = 447.45, spawn_z = 3.02, spawn_hdg = 1.35,
        exit_x = 1657.20, exit_y = 446.10, exit_z = 3.02,
        desk_x = 1659.90, desk_y = 446.06, desk_z = 3.02,
    },
}

-- 9 vehículos reales de reparto verificados en GTA VI 1.0.2.1 (6 furgonetas + 3 camiones)
Warehouses.VEHICLE_CATALOG = {
    {
        id = "veh_rumpo",
        model = "rumpo",
        name = "Rumpo",
        category = "van",
        class_key = "wh_veh_class_van",
        price = 0,
        bonus_pct = 0.00,
        armor_mult = 1.00,
        free_default = true,
        cam_dist = 6.6,
        cam_height = 2.0,
        accent = { 0.78, 0.82, 0.88 },
    },
    {
        id = "veh_speedo",
        model = "speedo",
        name = "Speedo",
        category = "van",
        class_key = "wh_veh_class_van",
        price = 18000,
        bonus_pct = 0.03,
        armor_mult = 0.90,
        free_default = false,
        cam_dist = 6.6,
        cam_height = 2.0,
        accent = { 0.68, 0.82, 0.90 },
    },
    {
        id = "veh_burrito",
        model = "burrito",
        name = "Burrito",
        category = "van",
        class_key = "wh_veh_class_van",
        price = 28000,
        bonus_pct = 0.05,
        armor_mult = 0.85,
        free_default = false,
        cam_dist = 6.8,
        cam_height = 2.0,
        accent = { 0.56, 0.84, 0.70 },
    },
    {
        id = "veh_youga2",
        model = "youga2",
        name = "Youga Classic",
        category = "van",
        class_key = "wh_veh_class_van",
        price = 38000,
        bonus_pct = 0.06,
        armor_mult = 0.82,
        free_default = false,
        cam_dist = 6.8,
        cam_height = 2.0,
        accent = { 0.90, 0.64, 0.54 },
    },
    {
        id = "veh_yougaxl",
        model = "yougaxl",
        name = "Youga XL",
        category = "van",
        class_key = "wh_veh_class_van",
        price = 52000,
        bonus_pct = 0.08,
        armor_mult = 0.78,
        free_default = false,
        cam_dist = 7.1,
        cam_height = 2.0,
        accent = { 0.90, 0.48, 0.56 },
    },
    {
        id = "veh_boxville",
        model = "boxville",
        name = "Boxville",
        category = "van",
        class_key = "wh_veh_class_van",
        price = 68000,
        bonus_pct = 0.10,
        armor_mult = 0.74,
        free_default = false,
        cam_dist = 7.4,
        cam_height = 2.1,
        accent = { 0.84, 0.84, 0.76 },
    },
    {
        id = "veh_mule",
        model = "mule",
        name = "Mule",
        category = "truck",
        class_key = "wh_veh_class_truck",
        price = 95000,
        bonus_pct = 0.12,
        armor_mult = 0.68,
        free_default = false,
        cam_dist = 8.0,
        cam_height = 2.2,
        accent = { 0.76, 0.82, 0.92 },
    },
    {
        id = "veh_benson",
        model = "benson",
        name = "Benson",
        category = "truck",
        class_key = "wh_veh_class_truck",
        price = 130000,
        bonus_pct = 0.15,
        armor_mult = 0.62,
        free_default = false,
        cam_dist = 8.5,
        cam_height = 2.4,
        accent = { 0.94, 0.78, 0.42 },
    },
    {
        id = "veh_stockade",
        model = "stockade",
        name = "Stockade VIP",
        category = "truck",
        class_key = "wh_veh_class_armored",
        price = 175000,
        bonus_pct = 0.18,
        armor_mult = 0.55,
        free_default = false,
        cam_dist = 8.2,
        cam_height = 2.2,
        accent = { 0.54, 0.86, 0.88 },
    },
} :: { FleetVehicleSpec }

local function safe_list(t: any): { any }
    if type(t) == "table" then
        return t
    end
    return {}
end

local function format_money(n: number): string
    local rounded = math.max(0, math.floor((n or 0) + 0.5))
    local s = tostring(rounded)
    local out = s
    while true do
        local next_s, k = string.gsub(out, "^(%d+)(%d%d%d)", "%1,%2")
        out = next_s
        if k == 0 then
            break
        end
    end
    return "$" .. out
end

local function format_dist(meters: number): string
    local m = meters or 0
    if m >= 1000.0 then
        return string.format("%.1f km", m / 1000.0)
    end
    return string.format("%d m", math.max(0, math.floor(m + 0.5)))
end

local function play_ui_chime()
    if vise.native.available() and vise.native.resolve("VISE::_PHONE_PLAY_SOUND") ~= nil then
        pcall(vise.native.call, "VISE::_PHONE_PLAY_SOUND", "u32->b", PHONE_SOUND_CUE)
    end
end

local function read_cash_bucket(pathset: number): number?
    if not vise.native.available() then
        return nil
    end
    if pathset == BANK_PATHSET and vise.native.resolve("VISE::_GET_BANK_BALANCE") ~= nil then
        local ok_b, bal = pcall(vise.native.call, "VISE::_GET_BANK_BALANCE", "u32->i64", BANK_PATHSET)
        if ok_b and type(bal) == "number" and bal >= 0 then
            return bal
        end
    end
    if vise.native.resolve("VISE::_ADD_CASH") ~= nil then
        local ok, bal = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", pathset, 0)
        if ok and type(bal) == "number" and bal >= 0 then
            return bal
        end
    end
    return nil
end

local function debit_player_money(price: number): (boolean, string, number)
    if not vise.native.available() or price <= 0 then
        return false, "unavailable", 0
    end
    if vise.native.resolve("VISE::_BANK_DEBIT") ~= nil then
        local ok_d, taken = pcall(vise.native.call, "VISE::_BANK_DEBIT", "i64->i64", math.floor(price))
        if ok_d and type(taken) == "number" and taken >= price then
            return true, "bank", taken
        end
    end
    local wallet_bal = read_cash_bucket(WALLET_PATHSET)
    if wallet_bal ~= nil and wallet_bal >= price and vise.native.resolve("VISE::_ADD_CASH") ~= nil then
        local ok_w, after = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", WALLET_PATHSET, -math.floor(price))
        if ok_w and type(after) == "number" and after >= 0 then
            local paid = wallet_bal - after
            if paid >= price then
                return true, "wallet", paid
            elseif paid > 0 then
                pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", WALLET_PATHSET, math.floor(paid))
            end
        end
    end
    local b_bal = read_cash_bucket(BANK_PATHSET) or 0
    local w_bal = wallet_bal or 0
    return false, "insufficient", math.max(b_bal, w_bal)
end

local function is_model_valid_safe(model_name: string): boolean
    if not vise.native.available() or vise.native.resolve("STREAMING::IS_MODEL_VALID") == nil then
        return true
    end
    local h64 = ViseHelpers.model_hash64(model_name)
    if h64 == nil or #h64 <= 2 then
        return false
    end
    local ok, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", h64)
    return ok and valid == true
end

-- Computes RAGE Euler pitch/yaw (RADIANS, ZYX order, +Y north) looking from (cx,cy,cz) toward (tx,ty,tz)
local function look_at_radians(cx: number, cy: number, cz: number, tx: number, ty: number, tz: number): (number, number)
    local dx = tx - cx
    local dy = ty - cy
    local dz = tz - cz
    local horiz = math.max(0.001, math.sqrt(dx * dx + dy * dy))
    local pitch_rad = math.clamp(math.atan2(dz, horiz), -1.35, 1.35)
    local yaw_rad = math.atan2(-dx, dy)
    return pitch_rad, yaw_rad
end

-- ============================================================================
-- Pure-Lua DX12/ImGui drawing helpers (`vise.ui.on_hud` — ZERO natives)
-- ============================================================================
local function finite(v: any): boolean
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function draw_grad(
    ui: any,
    x: number,
    y: number,
    w: number,
    h: number,
    r0: number, g0: number, b0: number, a0: number,
    r1: number, g1: number, b1: number, a1: number,
    vertical: boolean
)
    if w <= 0 or h <= 0 then
        return
    end
    local fn = ui.draw_rect_gradient
    if type(fn) == "function" then
        local ok, drawn = pcall(fn, x, y, w, h, r0, g0, b0, a0, r1, g1, b1, a1, if vertical then 1 else 0)
        if ok and drawn ~= false then
            return
        end
    end
    if type(ui.draw_rect) ~= "function" then
        return
    end
    local bands = 6
    local span = if vertical then h else w
    local step = span / bands
    for i = 0, bands - 1 do
        local t = i / (bands - 1)
        local r = r0 + (r1 - r0) * t
        local g = g0 + (g1 - g0) * t
        local b = b0 + (b1 - b0) * t
        local a = a0 + (a1 - a0) * t
        if vertical then
            ui.draw_rect(x, y + i * step, w, step + 0.7, r, g, b, a, 0)
        else
            ui.draw_rect(x + i * step, y, step + 0.7, h, r, g, b, a, 0)
        end
    end
end

local function draw_rect(ui: any, x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number, rad: number?)
    if w <= 0 or h <= 0 or type(ui.draw_rect) ~= "function" then
        return
    end
    ui.draw_rect(x, y, w, h, r, g, b, a, rad or 0)
end

local function draw_outline(ui: any, x: number, y: number, w: number, h: number, r: number, g: number, b: number, a: number, rad: number?, thick: number?)
    if w <= 0 or h <= 0 or type(ui.draw_rect_outline) ~= "function" then
        return
    end
    ui.draw_rect_outline(x, y, w, h, r, g, b, a, rad or 0, thick or 1.0)
end

local function draw_line(ui: any, x1: number, y1: number, x2: number, y2: number, r: number, g: number, b: number, a: number, thick: number?)
    if type(ui.draw_line) ~= "function" then
        return
    end
    ui.draw_line(x1, y1, x2, y2, r, g, b, a, thick or 1.5)
end

local function measure_px(ui: any, text: string, size: number, weight: number, font_id: number?): (number, number)
    local fn = ui.measure_text_px
    if type(fn) == "function" then
        local ok, w, h = pcall(fn, text, size, weight)
        if ok and finite(w) and w > 0 then
            return w, if finite(h) and h > 0 then h else size
        end
    end
    local pushed = false
    if font_id ~= nil and type(ui.push_font) == "function" then
        local ok_p, res_p = pcall(ui.push_font, font_id)
        pushed = ok_p and res_p == true
    end
    local w_out = #text * size * 0.50
    local h_out = size
    if type(ui.measure_text) == "function" then
        local ok, w, h = pcall(ui.measure_text, text)
        if ok and finite(w) and w > 0 then
            w_out = w
            if finite(h) and h > 0 then
                h_out = h
            end
        end
    end
    if pushed and type(ui.pop_font) == "function" then
        pcall(ui.pop_font)
    end
    return w_out, h_out
end

local function draw_text_styled(
    ui: any,
    x: number,
    y: number,
    text: string,
    size: number,
    r: number, g: number, b: number, a: number,
    weight: number,
    font_id: number?,
    shadow: boolean?
)
    local fn = ui.draw_text_px
    if type(fn) == "function" then
        if shadow then
            pcall(fn, x + 1.5, y + 1.5, text, size, 0.0, 0.0, 0.0, a * 0.65, weight, 0)
        end
        local ok, drawn = pcall(fn, x, y, text, size, r, g, b, a, weight, 0)
        if ok and drawn ~= false then
            return
        end
    end
    local pushed = false
    if font_id ~= nil and type(ui.push_font) == "function" then
        local ok_p, res_p = pcall(ui.push_font, font_id)
        pushed = ok_p and res_p == true
    end
    if type(ui.draw_text) == "function" then
        if shadow then
            ui.draw_text(x + 1.5, y + 1.5, text, 0.0, 0.0, 0.0, a * 0.65)
        end
        ui.draw_text(x, y, text, r, g, b, a)
    end
    if pushed and type(ui.pop_font) == "function" then
        pcall(ui.pop_font)
    end
end

local function fit_text_px(ui: any, text: string, max_w: number, size: number, weight: number, font_id: number?): string
    local tw = measure_px(ui, text, size, weight, font_id)
    if tw <= max_w or #text <= 4 then
        return text
    end
    local cut = text
    while #cut > 4 do
        cut = string.sub(cut, 1, #cut - 1)
        if measure_px(ui, cut .. "...", size, weight, font_id) <= max_w then
            return cut .. "..."
        end
    end
    return cut .. "..."
end

-- Left rail crisp icons (Warehouses, Vehicles, Statistics)
local function draw_rail_icon_warehouse(ui: any, cx: number, cy: number, s: number, r: number, g: number, b: number, a: number)
    local hw = s * 0.44
    local hh = s * 0.36
    draw_line(ui, cx - hw - s * 0.06, cy - s * 0.02, cx, cy - hh - s * 0.06, r, g, b, a, 2.4)
    draw_line(ui, cx, cy - hh - s * 0.06, cx + hw + s * 0.06, cy - s * 0.02, r, g, b, a, 2.4)
    draw_rect(ui, cx - hw * 0.86, cy - s * 0.02, hw * 1.72, hh + s * 0.08, r, g, b, a, 1)
    draw_rect(ui, cx - hw * 0.36, cy + s * 0.09, hw * 0.72, hh * 0.72, 0.09, 0.11, 0.15, 0.95, 0)
end

local function draw_rail_icon_vehicle(ui: any, cx: number, cy: number, s: number, r: number, g: number, b: number, a: number)
    local w = s * 0.92
    local h = s * 0.36
    draw_rect(ui, cx - w * 0.46, cy - h * 0.65, w * 0.72, h * 0.75, r, g, b, a, 2)
    draw_rect(ui, cx - w * 0.50, cy - h * 0.08, w, h * 0.72, r, g, b, a, 2)
    draw_rect(ui, cx + w * 0.08, cy - h * 0.50, w * 0.22, h * 0.40, 0.10, 0.12, 0.17, 0.92, 1)
    local wr = s * 0.14
    draw_rect(ui, cx - w * 0.36, cy + h * 0.44, wr * 1.5, wr * 1.2, 0.08, 0.10, 0.14, 1.0, wr * 0.6)
    draw_rect(ui, cx + w * 0.16, cy + h * 0.44, wr * 1.5, wr * 1.2, 0.08, 0.10, 0.14, 1.0, wr * 0.6)
    draw_outline(ui, cx - w * 0.36, cy + h * 0.44, wr * 1.5, wr * 1.2, r, g, b, a, wr * 0.6, 1.6)
    draw_outline(ui, cx + w * 0.16, cy + h * 0.44, wr * 1.5, wr * 1.2, r, g, b, a, wr * 0.6, 1.6)
end

local function draw_rail_icon_stats(ui: any, cx: number, cy: number, s: number, r: number, g: number, b: number, a: number)
    local bw = s * 0.20
    local gap = s * 0.10
    local base_y = cy + s * 0.36
    local x0 = cx - (bw * 1.5 + gap)
    draw_rect(ui, x0, base_y - s * 0.34, bw, s * 0.34, r, g, b, a, 1)
    draw_rect(ui, x0 + bw + gap, base_y - s * 0.66, bw, s * 0.66, r, g, b, a, 1)
    draw_rect(ui, x0 + (bw + gap) * 2, base_y - s * 0.50, bw, s * 0.50, r, g, b, a, 1)
    draw_line(ui, x0 - s * 0.06, base_y + 2, x0 + (bw + gap) * 2 + bw + s * 0.06, base_y + 2, r, g, b, a * 0.8, 1.6)
end

-- ============================================================================
-- Constructor
-- ============================================================================
function Warehouses.new(deps: {
    CFG: any,
    L10n: any,
    Data: any,
    State: any,
    Hud: any,
    Blips: any,
    Prog: any,
    Uniform: any,
    Entity: any,
    Job: any,
    T: any,
    get_job: () -> any,
})
    local CFG = deps.CFG
    local L10n = deps.L10n
    local Data = deps.Data
    local State = deps.State
    local Hud = deps.Hud
    local Blips = deps.Blips
    local Prog = deps.Prog
    local Uniform = deps.Uniform
    local Entity = deps.Entity
    local Job = deps.Job
    local T = deps.T
    local get_job = deps.get_job

    local self: any = {
        owned = {} :: { [string]: boolean },
        owned_vehicles = { veh_rumpo = true } :: { [string]: boolean },
        active_vehicle_id = "veh_rumpo",
        blips = {} :: { [string]: number },
        blip_states = {} :: { [string]: string }, -- [wh.id] = "owned" | "for_sale"
        wh_styles_initialized = false,
        wh_forsale_style_hash = nil :: number?,
        wh_owned_style_hash = nil :: number?,
        wh_blips_initial_done = false,
        gps_blip_id = nil :: number?,
        active_page_id = nil :: number?,
        hud_open = false,
        unloaded = false,

        -- Dashboard navigation state
        section = 1, -- 1 = Warehouses, 2 = Vehicles, 3 = Statistics
        subtab = { 1, 1, 1 },
        sel_idx = 1,
        scroll_top = 1,
        sort_mode = "nearest", -- "nearest" | "price"
        close_block_timer = 0.0,
        open_guard_timer = 0.0,

        -- Live 3D camera preview state (ONLY for WAREHOUSES; VEHICLES uses static images)
        preview_cam = nil :: number?,
        preview_mode = "none", -- "none" | "warehouse"
        preview_target_id = nil :: string?,
        preview_target_x = 0.0,
        preview_target_y = 0.0,
        preview_target_z = 0.0,
        preview_cam_dist = 20.0,
        preview_cam_height = 7.0,
        preview_orbit_angle = 0.8,
        preview_focus_active = false,

        -- Disk thumbnail cache: path string when loaded; missing images are retried periodically (never cached permanently as false)
        thumb_cache = {} :: { [string]: string },
        thumb_miss_tick = {} :: { [string]: number },
        thumb_logged = {} :: { [string]: boolean },
        pending_thumb_logs = {} :: { string },
        hud_clock = 0.0,

        -- Edge-triggered input states
        prev_keys = {} :: { [number]: boolean },
        prev_pad = {} :: { [string]: boolean },
        nav_repeat_dir = 0,
        nav_repeat_timer = 0.0,

        -- Periodic refresh timers
        blips_sync_timer = 0.0,
        snap_refresh_timer = 0.0,
        loaded_from_storage = false,

        -- Lazy HUD fonts (loaded once on render thread if supported)
        fonts_init = false,
        font_hdr = nil :: number?,
        font_body = nil :: number?,

        -- Estado de interior de almacén en propiedad (entrada/salida con fundido seguro)
        inside_wh_id = nil :: string?,
        inside_tier = 1,
        wh_prompt_owned = false,
        fade_alpha = 0.0,
        fade_tx = nil :: {
            phase: "fade_out" | "stream" | "fade_in",
            timer: number,
            tx: number, ty: number, tz: number, hdg: number,
            entering_wh_id: string?,
            entering_tier: number?,
            ped_frozen: boolean,
            focus_set: boolean,
        }?,

        -- Pure-Lua snapshot read by `vise.ui.on_hud` (ZERO native calls on HUD thread)
        render_snap = {
            section = 1,
            section_title = "WAREHOUSES",
            tabs = { "OWNED", "FOR SALE" },
            active_tab = 1,
            cards = {} :: { any },
            sel_idx = 1,
            scroll_top = 1,
            bank_str = "$0",
            wallet_str = "",
            detail_title = "",
            detail_subtitle = "",
            detail_image_id = "" :: string,
            detail_image_badge = "" :: string,
            detail_image_tag = "" :: string,
            detail_image_accent = { 0.82, 0.86, 0.92 } :: { number },
            detail_rows = {} :: { any },
            detail_xp_ratio = nil :: number?,
            detail_xp_text = nil :: string?,
            hints = {} :: { any },
            rail_tab_key = "Tab",
            sub_left_key = "Q",
            sub_right_key = "E",
            empty_msg = "",
            live_preview_active = false,
        },
    }

    local function get_wh_name(wh: WarehouseSpec): string
        if L10n.active_lang == "es" then
            return wh.name_es
        end
        return wh.name_en
    end

    local function get_wh_tier_label(tier: number): string
        if tier >= 3 then
            return T("wh_tier_large")
        elseif tier == 2 then
            return T("wh_tier_medium")
        end
        return T("wh_tier_small")
    end

    local function find_wh_by_id(id: string?): WarehouseSpec?
        if id == nil then
            return nil
        end
        for _, wh in ipairs(safe_list(Warehouses.CATALOG)) do
            if wh.id == id then
                return wh
            end
        end
        return nil
    end

    local function find_veh_by_id(id: string?): FleetVehicleSpec?
        if id == nil then
            return nil
        end
        for _, v in ipairs(safe_list(Warehouses.VEHICLE_CATALOG)) do
            if v.id == id then
                return v
            end
        end
        return nil
    end

    -- ------------------------------------------------------------------------
    -- Live 3D Camera Preview (SOLO WAREHOUSES; VEHICLES y STATISTICS usan cámara normal)
    -- ------------------------------------------------------------------------
    local function stop_preview_camera(ease: boolean)
        if not vise.native.available() then
            self.preview_cam = nil
            self.preview_mode = "none"
            self.preview_target_id = nil
            self.preview_focus_active = false
            return
        end
        if self.preview_cam ~= nil then
            local cam = self.preview_cam
            self.preview_cam = nil
            pcall(vise.native.call, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, ease, if ease then 220 else 0, true, false, 0)
            local ok_ex, exists = pcall(vise.native.call, "CAMERA::DOES_CAM_EXIST", "i32->b", cam)
            if ok_ex and exists == true then
                pcall(vise.native.call, "CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, false)
                pcall(vise.native.call, "CAMERA::DESTROY_CAM", "i32,b->", cam, false)
            end
        end
        if self.preview_focus_active then
            self.preview_focus_active = false
            pcall(vise.native.call, "STREAMING::CLEAR_FOCUS", "->")
        end
        self.preview_mode = "none"
        self.preview_target_id = nil
        self.render_snap.live_preview_active = false
    end

    local function teardown_preview(ease: boolean)
        stop_preview_camera(ease)
    end

    local function ensure_preview_camera(cx: number, cy: number, cz: number, pitch_rad: number, yaw_rad: number, fov: number): boolean
        if not vise.native.available() then
            return false
        end
        if self.preview_cam ~= nil then
            local ok_ex, exists = pcall(vise.native.call, "CAMERA::DOES_CAM_EXIST", "i32->b", self.preview_cam)
            if not (ok_ex and exists == true) then
                self.preview_cam = nil
            end
        end
        if self.preview_cam == nil then
            local ok_c, cam = pcall(
                vise.native.call,
                "CAMERA::CREATE_CAMERA_WITH_PARAMS",
                "u32,v3,v3,f32,b,i32->i32",
                DEFAULT_CAM_HASH,
                cx, cy, cz,
                pitch_rad, 0.0, yaw_rad,
                fov,
                true,
                ROT_ORDER_ZYX
            )
            if not ok_c or type(cam) ~= "number" or cam == 0 then
                return false
            end
            self.preview_cam = cam
            pcall(vise.native.call, "CAMERA::SET_CAM_ACTIVE", "i32,b->", cam, true)
            pcall(vise.native.call, "CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 260, true, false, 0)
            return true
        end
        pcall(vise.native.call, "CAMERA::SET_CAM_COORD", "i32,v3,b->", self.preview_cam, cx, cy, cz, false)
        pcall(vise.native.call, "CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", self.preview_cam, pitch_rad, 0.0, yaw_rad, ROT_ORDER_ZYX, false)
        pcall(vise.native.call, "CAMERA::SET_CAM_FOV", "i32,f32->", self.preview_cam, fov)
        return true
    end

    local function apply_orbit_camera(tx: number, ty: number, tz: number, dist: number, height: number, angle: number, fov: number, shift_left_m: number)
        local cx = tx + math.cos(angle) * dist
        local cy = ty + math.sin(angle) * dist
        local cz = tz + height

        local dx = tx - cx
        local dy = ty - cy
        local horiz = math.max(0.001, math.sqrt(dx * dx + dy * dy))
        local left_x = -dy / horiz
        local left_y = dx / horiz
        local lx = tx + left_x * shift_left_m
        local ly = ty + left_y * shift_left_m
        local lz = tz + 2.8

        local pitch_rad, yaw_rad = look_at_radians(cx, cy, cz, lx, ly, lz)
        local ok = ensure_preview_camera(cx, cy, cz, pitch_rad, yaw_rad, fov)
        self.render_snap.live_preview_active = ok
    end

    local function sync_live_preview_for_selection()
        if not self.hud_open or not vise.native.available() then
            return
        end
        local snap = self.render_snap
        local cards = safe_list(snap.cards)
        local sel = cards[self.sel_idx]

        -- VEHICLES (section 2) y STATISTICS (section 3) usan la cámara normal del jugador (sin spawn 3D ni streaming extra)
        if self.section ~= 1 or sel == nil or sel.kind ~= "warehouse" or sel.wh == nil then
            teardown_preview(true)
            return
        end

        local wh: WarehouseSpec = sel.wh
        if self.preview_mode ~= "warehouse" or self.preview_target_id ~= wh.id then
            self.preview_mode = "warehouse"
            self.preview_target_id = wh.id
            self.preview_target_x = wh.x
            self.preview_target_y = wh.y
            self.preview_target_z = wh.z
            self.preview_cam_dist = wh.cam_dist or 20.0
            self.preview_cam_height = wh.cam_height or 7.0
            self.preview_orbit_angle = wh.cam_angle or 0.85

            pcall(vise.native.call, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", wh.x, wh.y, wh.z, 0.0, 0.0, 0.0)
            self.preview_focus_active = true
            apply_orbit_camera(
                self.preview_target_x,
                self.preview_target_y,
                self.preview_target_z,
                self.preview_cam_dist,
                self.preview_cam_height,
                self.preview_orbit_angle,
                50.0,
                -2.4
            )
        end
    end

    local function tick_live_preview(dt: number)
        if not self.hud_open then
            if self.preview_cam ~= nil or self.preview_focus_active then
                teardown_preview(false)
            end
            return
        end

        if self.section ~= 1 then
            if self.preview_cam ~= nil or self.preview_focus_active then
                teardown_preview(true)
            end
            return
        end

        -- Órbita cinematográfica suave alrededor del almacén seleccionado
        if self.preview_cam ~= nil and self.preview_mode == "warehouse" then
            self.preview_orbit_angle += dt * 0.06
            if self.preview_orbit_angle > math.pi * 2.0 then
                self.preview_orbit_angle -= math.pi * 2.0
            end
            apply_orbit_camera(
                self.preview_target_x,
                self.preview_target_y,
                self.preview_target_z,
                self.preview_cam_dist,
                self.preview_cam_height,
                self.preview_orbit_angle,
                50.0,
                -2.4
            )
        end
    end

    -- ------------------------------------------------------------------------
    -- Persistencia en `vise.storage` (almacenes + flota de furgonetas/camiones)
    -- ------------------------------------------------------------------------
    function self.load_storage()
        self.owned = {}
        self.owned_vehicles = { veh_rumpo = true }
        self.active_vehicle_id = "veh_rumpo"
        local st: any = if type(vise) == "table" then (vise :: any).storage else nil
        if type(st) ~= "table" or type(st.get) ~= "function" then
            return
        end

        local ok_wh, raw_wh = pcall(st.get, STORAGE_KEY_WH)
        if ok_wh and type(raw_wh) == "string" and #raw_wh > 0 then
            for token in string.gmatch(raw_wh, "[^,]+") do
                if find_wh_by_id(token) ~= nil then
                    self.owned[token] = true
                end
            end
            self.loaded_from_storage = true
        end

        local ok_v, raw_v = pcall(st.get, STORAGE_KEY_VEH)
        if ok_v and type(raw_v) == "string" and #raw_v > 0 then
            for token in string.gmatch(raw_v, "[^,]+") do
                if find_veh_by_id(token) ~= nil then
                    self.owned_vehicles[token] = true
                end
            end
        end

        local ok_av, raw_av = pcall(st.get, STORAGE_KEY_ACTIVE_VEH)
        if ok_av and type(raw_av) == "string" and find_veh_by_id(raw_av) ~= nil and self.owned_vehicles[raw_av] then
            self.active_vehicle_id = raw_av
        end
    end

    function self.save_storage()
        local st: any = if type(vise) == "table" then (vise :: any).storage else nil
        if type(st) ~= "table" or type(st.set) ~= "function" then
            return
        end
        local wh_ids: { string } = {}
        for _, wh in ipairs(safe_list(Warehouses.CATALOG)) do
            if self.owned[wh.id] then
                table.insert(wh_ids, wh.id)
            end
        end
        pcall(st.set, STORAGE_KEY_WH, table.concat(wh_ids, ","))

        local veh_ids: { string } = {}
        for _, v in ipairs(safe_list(Warehouses.VEHICLE_CATALOG)) do
            if self.owned_vehicles[v.id] then
                table.insert(veh_ids, v.id)
            end
        end
        pcall(st.set, STORAGE_KEY_VEH, table.concat(veh_ids, ","))
        pcall(st.set, STORAGE_KEY_ACTIVE_VEH, tostring(self.active_vehicle_id or "veh_rumpo"))
    end

    function self.get_owned_count(): number
        local n = 0
        for _, wh in ipairs(safe_list(Warehouses.CATALOG)) do
            if self.owned[wh.id] then
                n += 1
            end
        end
        return n
    end

    function self.get_owned_vehicle_count(): number
        local n = 0
        for _, v in ipairs(safe_list(Warehouses.VEHICLE_CATALOG)) do
            if self.owned_vehicles[v.id] then
                n += 1
            end
        end
        return n
    end

    function self.get_active_vehicle(): FleetVehicleSpec
        local v = find_veh_by_id(self.active_vehicle_id)
        if v ~= nil and self.owned_vehicles[v.id] then
            return v
        end
        return Warehouses.VEHICLE_CATALOG[1]
    end

    function self.get_active_vehicle_model(): string?
        local v = self.get_active_vehicle()
        if v ~= nil and is_model_valid_safe(v.model) then
            return v.model
        end
        return nil
    end

    function self.get_active_vehicle_armor_mult(): number
        local v = self.get_active_vehicle()
        if v ~= nil and type(v.armor_mult) == "number" then
            return math.clamp(v.armor_mult, 0.50, 1.00)
        end
        return 1.00
    end

    function self.get_warehouse_bonus_pct(): number
        local total = 0.0
        for _, wh in ipairs(safe_list(Warehouses.CATALOG)) do
            if self.owned[wh.id] then
                total += wh.bonus_pct
            end
        end
        return total
    end

    function self.get_fleet_bonus_pct(): number
        local v = self.get_active_vehicle()
        if v ~= nil and type(v.bonus_pct) == "number" then
            return v.bonus_pct
        end
        return 0.0
    end

    -- Bonus pasivo total aplicado a entregas (almacenes + vehículo de flota equipado)
    function self.get_total_bonus_pct(): number
        return self.get_warehouse_bonus_pct() + self.get_fleet_bonus_pct()
    end

    -- ------------------------------------------------------------------------
    -- Blips dedicados en mapa/minimapa para TODOS los almacenes (8/8: en venta + en propiedad)
    -- ------------------------------------------------------------------------
    local function ensure_warehouse_blip_styles()
        if self.wh_styles_initialized then
            return
        end
        if GameUI.map == nil or type(GameUI.map.style) ~= "function" then
            return
        end
        self.wh_styles_initialized = true

        -- 1) Almacén en venta: casa blanca sobre fondo negro
        local ok_fs, st_fs = pcall(GameUI.map.style, "food_delivery_wh_forsale", {
            parent = BLIP_STYLE_STORE,
            sprite = SPRITE_WAREHOUSE,
            sprite_color = 0xFFFFFF,
            frame_color = 0x111111,
            size = 1.0,
        })
        if ok_fs and type(st_fs) == "number" and st_fs ~= 0 then
            self.wh_forsale_style_hash = st_fs
        end

        -- 2) Almacén en propiedad: casa azul Vice Eats sobre fondo marino
        local ok_ow, st_ow = pcall(GameUI.map.style, "food_delivery_wh_owned", {
            parent = BLIP_STYLE_STORE,
            sprite = SPRITE_WAREHOUSE,
            sprite_color = 0x4C9EFF,
            frame_color = 0x0F2B46,
            size = 1.15,
        })
        if ok_ow and type(st_ow) == "number" and st_ow ~= 0 then
            self.wh_owned_style_hash = st_ow
        end
    end

    local function remove_blip_safe(bid: number?)
        if type(bid) ~= "number" or bid == 0 then
            return
        end
        pcall(GameUI.remove_blip, bid)
        if vise.native.available() and vise.native.resolve("MAP::REMOVE_BLIP") ~= nil then
            local b = buffer.create(4)
            buffer.writei32(b, 0, bid)
            pcall(vise.native.call, "MAP::REMOVE_BLIP", "buf->", b)
        end
    end

    function self.clear_gps_blip()
        if self.gps_blip_id ~= nil then
            remove_blip_safe(self.gps_blip_id)
            self.gps_blip_id = nil
        end
    end

    function self.clear_all_blips()
        for id, bid in pairs(self.blips) do
            remove_blip_safe(bid)
            self.blips[id] = nil
            self.blip_states[id] = nil
        end
        self.wh_blips_initial_done = false
        self.clear_gps_blip()
    end

    function self.sync_owned_blips()
        if not vise.native.available() or not Blips.is_world_ready_for_blips() then
            return
        end
        ensure_warehouse_blip_styles()

        local changed = 0
        local total_active = 0
        local owned_blips = 0
        local forsale_blips = 0

        for _, wh in ipairs(safe_list(Warehouses.CATALOG)) do
            local is_owned = self.owned[wh.id] == true
            local want_state = if is_owned then "owned" else "for_sale"
            local existing = self.blips[wh.id]
            local cur_state = self.blip_states[wh.id]
            local alive = existing ~= nil and (type(Blips.is_blip_alive) ~= "function" or Blips.is_blip_alive(existing))

            if (not alive) or cur_state ~= want_state then
                if existing ~= nil then
                    remove_blip_safe(existing)
                    self.blips[wh.id] = nil
                    self.blip_states[wh.id] = nil
                end
                local cstyle = if is_owned then self.wh_owned_style_hash else self.wh_forsale_style_hash
                local fcolor = if is_owned then COLOR_WAREHOUSE else COLOR_WAREHOUSE_FORSALE
                local scale = if is_owned then 1.15 else 1.0
                local bid = Blips.create_map_blip(wh.x, wh.y, wh.z, cstyle, BLIP_STYLE_STORE, SPRITE_WAREHOUSE, fcolor, scale, get_wh_name(wh))
                if type(bid) == "number" and bid ~= 0 then
                    self.blips[wh.id] = bid
                    self.blip_states[wh.id] = want_state
                    changed += 1
                end
            end

            if self.blips[wh.id] ~= nil then
                total_active += 1
                if self.blip_states[wh.id] == "owned" then
                    owned_blips += 1
                else
                    forsale_blips += 1
                end
            end
        end

        if total_active > 0 then
            self.wh_blips_initial_done = true
        end
        if changed > 0 then
            vise.log(string.format(
                "[food_delivery] Blips almacenes sincronizados: %d/%d activos (owned=%d, for_sale=%d, actualizados=%d | styles: for_sale=%s owned=%s)",
                total_active,
                #Warehouses.CATALOG,
                owned_blips,
                forsale_blips,
                changed,
                tostring(self.wh_forsale_style_hash ~= nil),
                tostring(self.wh_owned_style_hash ~= nil)
            ))
        end
    end

    function self.set_gps_to_warehouse(wh: WarehouseSpec)
        self.clear_gps_blip()
        if not vise.native.available() then
            return
        end
        ensure_warehouse_blip_styles()
        local is_owned = self.owned[wh.id] == true
        local cstyle = if is_owned then self.wh_owned_style_hash else self.wh_forsale_style_hash
        local fcolor = if is_owned then COLOR_WAREHOUSE else COLOR_WAREHOUSE_FORSALE
        local scale = if is_owned then 1.15 else 1.0
        local bid = Blips.create_map_blip(wh.x, wh.y, wh.z, cstyle, BLIP_STYLE_STORE, SPRITE_WAREHOUSE, fcolor, scale, get_wh_name(wh))
        if type(bid) == "number" and bid ~= 0 then
            self.gps_blip_id = bid
        end
        if Blips.blips ~= nil then
            local gx, gy, gz = State.world_mod.resolve_gps_road_point(wh.x, wh.y, wh.z)
            pcall(function()
                Blips.blips:stop_gps_route(CFG.GPS_SLOT)
                Blips.blips:start_gps_route(CFG.GPS_SLOT, gx, gy, gz, { color = COLOR_WAREHOUSE })
            end)
        end
        play_ui_chime()
        Hud.show_help_hint(T("wh_title"), T("wh_toast_gps_set", get_wh_name(wh)), 4.0)
        vise.log(string.format("[food_delivery] GPS marcado al almacén '%s' (%.2f, %.2f, %.2f)", wh.id, wh.x, wh.y, wh.z))
    end

    local function spawn_company_van_at_warehouse(wh: WarehouseSpec, model_name: string): boolean
        if State.work_vehicle_spawn_task ~= nil then
            return true
        end
        Job.cleanup_work_vehicle(false)
        local ok_spot, sx, sy, sz, hdg, src = State.world_mod.find_parking_spot(wh, nil, wh.x, wh.y, wh.z)
        if not ok_spot then
            vise.log(string.format("[food_delivery] Vehículo logístico omitido cerca de '%s': %s", wh.id, tostring(src)))
            return false
        end
        local task = ViseHelpers.spawn_vehicle_tracked(model_name, sx, sy, sz + 0.15, hdg, 7.0)
        if task ~= nil then
            State.work_vehicle_spawn_task = task
            State.work_vehicle_is_scooter = false
            State.work_vehicle_model = model_name
            State.work_vehicle_pending_cleanup = false
            vise.log(string.format(
                "[food_delivery] Vehículo logístico en cola: model=%s en (%.2f, %.2f, %.2f) hdg=%.2f src=%s (almacén=%s)",
                model_name, sx, sy, sz, hdg, src, wh.id
            ))
            return true
        end
        return false
    end

    -- Invoca el vehículo de flota propiedad del jugador en la calzada exterior más cercana
    function self.call_vehicle_here(v: FleetVehicleSpec): boolean
        if not self.owned_vehicles[v.id] then
            return false
        end
        local ped = Entity.get_player_ped()
        local ok_p, px, py, pz = WorldNav.player_coords()
        if ped == nil or not ok_p then
            return false
        end
        if Entity.is_player_in_any_vehicle(ped) then
            Hud.show_help_hint(T("wh_title"), T("app_toast_van_on_foot_only"), 3.5)
            return false
        end
        local model_name = if is_model_valid_safe(v.model) then v.model else State.world_mod.choose_logistics_van_model(Data)
        local ok_spot, sx, sy, sz, hdg, src = State.world_mod.find_parking_spot(nil, nil, px, py, pz)
        if not ok_spot then
            vise.log("[food_delivery] Llamar vehículo flota omitido: sin nodo exterior válido (" .. tostring(src) .. ")")
            return false
        end
        Job.cleanup_work_vehicle(false)
        local task = ViseHelpers.spawn_vehicle_tracked(model_name, sx, sy, sz + 0.15, hdg, 7.0)
        if task ~= nil then
            State.work_vehicle_spawn_task = task
            State.work_vehicle_is_scooter = false
            State.work_vehicle_model = model_name
            State.work_vehicle_pending_cleanup = false
            self.active_vehicle_id = v.id
            self.save_storage()
            play_ui_chime()
            Hud.show_help_hint(T("wh_title"), T("wh_toast_veh_called", v.name), 4.0)
            vise.log(string.format(
                "[food_delivery] Vehículo flota invocado: %s (model=%s) en (%.2f, %.2f, %.2f) src=%s",
                v.id, model_name, sx, sy, sz, src
            ))
            return true
        end
        return false
    end

    -- Compra de almacén
    function self.buy_warehouse(wh: WarehouseSpec): boolean
        if self.owned[wh.id] then
            return true
        end
        local ok_pay, source, amount = debit_player_money(wh.price)
        if not ok_pay then
            Hud.show_help_hint(
                T("wh_title"),
                T("wh_toast_no_funds", format_money(wh.price), format_money(amount)),
                4.5
            )
            vise.log(string.format(
                "[food_delivery] Compra almacén '%s' rechazada: precio=%d, saldo=%d (%s)",
                wh.id, wh.price, amount, source
            ))
            return false
        end

        self.owned[wh.id] = true
        self.save_storage()
        self.sync_owned_blips()
        play_ui_chime()
        local pct_int = math.floor(wh.bonus_pct * 100.0 + 0.5)
        local tot_int = math.floor(self.get_total_bonus_pct() * 100.0 + 0.5)
        Hud.show_help_hint(
            T("wh_title"),
            T("wh_toast_bought", get_wh_name(wh), pct_int, tot_int),
            5.0
        )
        vise.log(string.format(
            "[food_delivery] Almacén comprado: '%s' por $%d (%s) | bonus=+%d%% | bonus_total=+%d%% (%d/%d)",
            wh.id, wh.price, source, pct_int, tot_int, self.get_owned_count(), #Warehouses.CATALOG
        ))
        return true
    end

    -- Compra o equipamiento de vehículo de flota (furgoneta / camión)
    function self.buy_or_equip_vehicle(v: FleetVehicleSpec): boolean
        if self.owned_vehicles[v.id] then
            self.active_vehicle_id = v.id
            self.save_storage()
            play_ui_chime()
            Hud.show_help_hint(T("wh_title"), T("wh_toast_veh_equipped", v.name), 3.5)
            vise.log(string.format("[food_delivery] Vehículo flota equipado: %s (%s)", v.id, v.model))
            return true
        end

        local ok_pay, source, amount = debit_player_money(v.price)
        if not ok_pay then
            Hud.show_help_hint(
                T("wh_title"),
                T("wh_toast_no_funds", format_money(v.price), format_money(amount)),
                4.5
            )
            vise.log(string.format(
                "[food_delivery] Compra vehículo '%s' rechazada: precio=%d, saldo=%d (%s)",
                v.id, v.price, amount, source
            ))
            return false
        end

        self.owned_vehicles[v.id] = true
        self.active_vehicle_id = v.id
        self.save_storage()
        play_ui_chime()
        local b_pct = math.floor(v.bonus_pct * 100.0 + 0.5)
        local dmg_red = math.floor((1.0 - v.armor_mult) * 100.0 + 0.5)
        Hud.show_help_hint(
            T("wh_title"),
            T("wh_toast_veh_bought", v.name, b_pct, dmg_red),
            5.0
        )
        vise.log(string.format(
            "[food_delivery] Vehículo flota comprado y equipado: '%s' (%s) por $%d (%s) | +%d%% | -%d%% dmg",
            v.id, v.model, v.price, source, b_pct, dmg_red
        ))
        return true
    end

    -- Inicia una ruta logística completa de 5 envíos (1/5 -> 5/5) usando el vehículo activo de flota
    function self.start_logistics_route(wh: WarehouseSpec)
        local j = get_job()
        if j == nil then
            return
        end
        local st = if j:is_running() then tostring(j:current_state() or "running") else "IDLE"
        if st ~= "IDLE" and st ~= "go_to_next_pickup" then
            Hud.show_help_hint(T("wh_title"), T("wh_toast_finish_current"), 3.5)
            return
        end

        local cur_rank = Prog.get_current_rank()
        local env_snap = State.world_mod.poll_environment(CFG)
        State.env_snapshot = env_snap
        State.env_poll_timer = 0.0

        local stops, time_limit_s, total_dist_m = State.world_mod.build_logistics_5_stops({
            cfg = CFG,
            data = Data,
            l10n = L10n,
            prog = Prog,
            warehouse = wh,
            cur_rank = cur_rank,
            env_snap = env_snap,
        })
        if #stops == 0 then
            return
        end

        -- Si el jugador arranca ruta logística estando dentro del almacén, salir primero a la fachada exterior
        if self.inside_wh_id ~= nil then
            local ped = Entity.get_player_ped()
            self.inside_wh_id = nil
            if ped ~= nil and vise.native.available() then
                pcall(vise.native.call, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", wh.x, wh.y, wh.z)
                local gz = WorldNav.resolve_ground_z(wh.x, wh.y, wh.z + 2.0, wh.z)
                pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, wh.x, wh.y, gz + 0.1, false, false, false, 0.0)
            end
        end

        local van_model = self.get_active_vehicle_model() or State.world_mod.choose_logistics_van_model(Data)
        play_ui_chime()
        State.pending_app_offer = nil
        State.pending_logistics_route = {
            wh = wh,
            stops = stops,
            time_limit_s = time_limit_s,
            total_dist_m = total_dist_m,
            van_model = van_model,
            env_snap = env_snap,
            cur_rank = cur_rank,
        }

        if st == "IDLE" then
            State.shift_deliveries = 0
            State.shift_earnings = 0
            State.shift_fresh_from_idle = true
            Uniform.begin_shift_work_uniform()
            j:start("logistics_board_van")
        else
            j:transition("logistics_board_van")
        end
    end

    -- Hooks del estado `logistics_board_van` (delegados desde `food_delivery.luau`)
    function self.enter_board_van(ctx: any)
        Hud.clear_all_prompts()
        Hud.clear_timer_hud()
        Blips.hide_pickup_blips()
        Blips.clear_package_blip()
        Blips.clear_delivery_blip()
        Blips.clear_secondary_delivery_blip()

        local req = State.pending_logistics_route
        State.pending_logistics_route = nil
        if req == nil or req.stops == nil or #req.stops == 0 then
            ctx:complete({ ended_cleanly = true })
            return
        end

        local wh: WarehouseSpec = req.wh
        local stops: { any } = req.stops
        local first_stop = stops[1]

        ctx.data.origin = {
            id = wh.id,
            name = get_wh_name(wh),
            kind = "grocery",
            blip_label = "Logistics",
            sprite = SPRITE_WAREHOUSE,
            x = wh.x,
            y = wh.y,
            z = wh.z,
        }
        ctx.data.origin_store = ctx.data.origin
        ctx.data.is_restaurant = false
        ctx.data.is_vip = false
        ctx.data.is_catering = false
        ctx.data.is_logistics_route = true
        ctx.data.order_rank_name = L10n.get_rank_name(req.cur_rank)
        ctx.data.logistics_warehouse = wh
        ctx.data.logistics_van_model = req.van_model
        ctx.data.logistics_van_spawned = false
        ctx.data.logistics_spawn_retry = 0.0
        ctx.data.reroute_triggered = false
        ctx.data.reroute_checked = true
        ctx.data.stops = stops
        ctx.data.pickup_idx = #stops
        ctx.data.stop_index = 1
        ctx.data.pickup_reentry = false
        ctx.data.route_base_pay_sum = 0
        ctx.data.item = first_stop.item
        ctx.data.dest = first_stop.dest
        ctx.data.modifier = nil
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
        ctx.data.time_limit_s = req.time_limit_s
        ctx.data.route_elapsed_s = 0.0
        ctx.data.warned_60s = false
        ctx.data.warned_20s = false
        ctx.data.no_veh_hinted = false
        ctx.data.cargo_integrity = 100.0
        ctx.data.cargo_impact_cooldown = 0.0
        ctx.data.cargo_toast_cooldown = 0.0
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

        State.active_dest_ref = first_stop.dest
        State.active_item_ref = first_stop.item
        State.active_prop_ref = nil
        State.active_route_info = {
            stop_index = 1,
            total_stops = #stops,
            modifier = nil,
            env_pct = req.env_snap.bonus_pct,
            env_key = req.env_snap.bonus_key,
        }
        Hud.order_is_vip = false
        Hud.route_step_label = string.format("1/%d", #stops)
        Hud.order_modifier = nil
        Hud.env_bonus_label = State.world_mod.format_env_badge(T, req.env_snap.bonus_key, req.env_snap.bonus_pct)

        Blips.set_next_pickup_blip(ctx.data.origin)
        Hud.ui_mod.set_native_objective(Hud, T("obj_board_logistics_van", get_wh_name(wh)))
        ctx:guard_player_death(true, T("toast_incapacitated"), 1500)

        local ok_p, px, py = WorldNav.player_coords()
        local dist_wh = if ok_p then WorldNav.dist2d(px, py, wh.x, wh.y) else 999.0
        if dist_wh <= 140.0 then
            ctx.data.logistics_van_spawned = spawn_company_van_at_warehouse(wh, req.van_model)
        end

        Hud.show_help_hint(T("wh_title"), T("wh_toast_logistics_started", get_wh_name(wh)), 5.0)
        vise.log(string.format(
            "[food_delivery] Ruta logística 5 envíos iniciada en '%s' | dist_total=%.2f km | limite=%ds | veh=%s | dist_jugador=%.1f m",
            wh.id, req.total_dist_m / 1000.0, req.time_limit_s, tostring(req.van_model), dist_wh
        ))
    end

    function self.tick_board_van(ctx: any, dt_s: number)
        local wh: WarehouseSpec? = ctx.data.logistics_warehouse
        if wh == nil then
            ctx:complete({ ended_cleanly = true })
            return
        end
        local ped = Entity.get_player_ped()
        local ok_p, px, py = WorldNav.player_coords()
        if ped == nil or not ok_p then
            return
        end

        local dist_wh = WorldNav.dist2d(px, py, wh.x, wh.y)
        if not ctx.data.logistics_van_spawned and dist_wh <= 140.0 then
            ctx.data.logistics_spawn_retry = (ctx.data.logistics_spawn_retry or 0.0) - dt_s
            if ctx.data.logistics_spawn_retry <= 0.0 then
                ctx.data.logistics_spawn_retry = 3.0
                local model_name = tostring(ctx.data.logistics_van_model or "rumpo")
                ctx.data.logistics_van_spawned = spawn_company_van_at_warehouse(wh, model_name)
            end
        end

        if Entity.is_player_in_any_vehicle(ped) then
            local ok_v, cur_v = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
            if ok_v and Entity.is_entity_valid(cur_v) then
                local is_company_van = (State.work_vehicle ~= nil and cur_v == State.work_vehicle)
                local usable = State.world_mod.is_vehicle_usable_for_delivery(cur_v)
                if usable and (is_company_van or dist_wh <= 65.0) then
                    ctx.data.vehicle = cur_v :: string
                    Blips.clear_next_pickup_blip()
                    local limit_s: number = ctx.data.time_limit_s or 600
                    Hud.timer_hud_visible = true
                    Hud.timer_hud_total_s = math.max(1, limit_s)
                    Hud.timer_hud_remaining_s = limit_s
                    Hud.timer_hud_tip_active = true
                    Hud.cargo_hud_visible = CFG.ENABLE_CARGO_DAMAGE
                    Hud.cargo_hud_integrity = 100.0
                    Hud.objective_last_text = ""
                    vise.log(string.format(
                        "[food_delivery] Vehículo logístico abordado (company=%s, dist_wh=%.1f m) -> drive_to_drop (1/5)",
                        tostring(is_company_van), dist_wh
                    ))
                    ctx:transition("drive_to_drop")
                    return
                end
            end
        end
    end

    function self.exit_board_van(_ctx: any)
        Blips.clear_next_pickup_blip()
        Hud.clear_all_prompts()
    end

    -- ------------------------------------------------------------------------
    -- Construcción blindada de tarjetas por sección (NUNCA `ipairs(nil)`)
    -- ------------------------------------------------------------------------
    local function build_filtered_cards(px: number, py: number, has_pos: boolean): { any }
        local cards: { any } = {}
        local sec = self.section
        local tab = self.subtab[sec] or 1

        if sec == 1 then
            -- WAREHOUSES: tab 1 = OWNED, tab 2 = FOR SALE
            local list: { { wh: WarehouseSpec, dist: number } } = {}
            for _, wh in ipairs(safe_list(Warehouses.CATALOG)) do
                local is_owned = self.owned[wh.id] == true
                if (tab == 1 and is_owned) or (tab == 2 and not is_owned) then
                    local d = if has_pos then WorldNav.dist2d(px, py, wh.x, wh.y) else 0.0
                    table.insert(list, { wh = wh, dist = d })
                end
            end
            table.sort(list, function(a, b)
                if self.sort_mode == "price" then
                    if a.wh.price ~= b.wh.price then
                        return a.wh.price < b.wh.price
                    end
                    return a.dist < b.dist
                end
                return a.dist < b.dist
            end)
            for _, entry in ipairs(list) do
                local wh = entry.wh
                local is_owned = self.owned[wh.id] == true
                local pct = math.floor((wh.bonus_pct or 0.0) * 100.0 + 0.5)
                local sub = if is_owned
                    then string.format("%s · +%d%%", format_dist(entry.dist), pct)
                    else string.format("%s · %s", format_money(wh.price), format_dist(entry.dist))
                table.insert(cards, {
                    kind = "warehouse",
                    id = wh.id,
                    title = get_wh_name(wh),
                    subtitle = sub,
                    badge = string.format("T%d", wh.tier or 1),
                    tag = wh.zone,
                    owned = is_owned,
                    accent = wh.accent,
                    wh = wh,
                    dist = entry.dist,
                })
            end
        elseif sec == 2 then
            -- VEHICLES: tab 1 = GARAGE (owned), tab 2 = VANS, tab 3 = TRUCKS
            local list: { FleetVehicleSpec } = {}
            for _, v in ipairs(safe_list(Warehouses.VEHICLE_CATALOG)) do
                local is_owned = self.owned_vehicles[v.id] == true
                if (tab == 1 and is_owned)
                    or (tab == 2 and v.category == "van")
                    or (tab == 3 and v.category == "truck")
                then
                    table.insert(list, v)
                end
            end
            if self.sort_mode == "price" then
                table.sort(list, function(a, b)
                    return a.price < b.price
                end)
            end
            for _, v in ipairs(list) do
                local is_owned = self.owned_vehicles[v.id] == true
                local is_active = self.active_vehicle_id == v.id
                local dmg_red = math.floor((1.0 - (v.armor_mult or 1.0)) * 100.0 + 0.5)
                local b_pct = math.floor((v.bonus_pct or 0.0) * 100.0 + 0.5)
                local sub: string
                if is_active then
                    sub = string.format("%s · +%d%% · -%d%%", T("wh_lbl_active_badge"), b_pct, dmg_red)
                elseif is_owned then
                    sub = string.format("%s · +%d%% · -%d%%", T("wh_status_owned"), b_pct, dmg_red)
                else
                    sub = string.format("%s · +%d%% · -%d%%", format_money(v.price), b_pct, dmg_red)
                end
                table.insert(cards, {
                    kind = "vehicle",
                    id = v.id,
                    title = v.name,
                    subtitle = sub,
                    badge = if v.category == "truck" then "TRUCK" else "VAN",
                    tag = string.upper(v.model),
                    owned = is_owned,
                    active = is_active,
                    accent = v.accent,
                    veh = v,
                })
            end
        else
            -- STATISTICS: tab 1 = CAREER (métricas reales), tab 2 = PERKS (rangos + almacenes + flota)
            local p = if type(Prog) == "table" and type(Prog.progression) == "table"
                then Prog.progression
                else { completedDeliveries = 0, perfectDeliveries = 0, reputation = 0, streak = 0, bestStreak = 0, totalEarnings = 0 }
            local cur_rank = Prog.get_current_rank()
            local active_v = self.get_active_vehicle()
            local total_bonus_pct = math.floor(self.get_total_bonus_pct() * 100.0 + 0.5)

            if tab == 1 then
                table.insert(cards, {
                    kind = "stat",
                    id = "stat_rank",
                    badge = "XP",
                    tag = tostring(p.reputation or 0),
                    accent = { 0.96, 0.78, 0.30 },
                    title = T("wh_stat_card_rank"),
                    subtitle = string.format("%s · %d XP", L10n.get_rank_name(cur_rank), p.reputation or 0),
                })
                table.insert(cards, {
                    kind = "stat",
                    id = "stat_deliveries",
                    badge = "100%",
                    tag = tostring(p.completedDeliveries or 0),
                    accent = { 0.36, 0.84, 0.62 },
                    title = T("wh_stat_card_deliveries"),
                    subtitle = string.format("%d · %d (100%%)", p.completedDeliveries or 0, p.perfectDeliveries or 0),
                })
                table.insert(cards, {
                    kind = "stat",
                    id = "stat_economy",
                    badge = "$$$",
                    tag = format_money(State.shift_earnings or 0),
                    accent = { 0.42, 0.78, 0.94 },
                    title = T("wh_stat_card_economy"),
                    subtitle = format_money(p.totalEarnings or 0),
                })
                table.insert(cards, {
                    kind = "stat",
                    id = "stat_empire",
                    badge = string.format("%d/%d", self.get_owned_count(), #Warehouses.CATALOG),
                    tag = string.format("+%d%%", total_bonus_pct),
                    accent = { 0.86, 0.58, 0.92 },
                    title = T("wh_stat_card_empire"),
                    subtitle = string.format("%d/%d · %s · +%d%%", self.get_owned_count(), #Warehouses.CATALOG, active_v.name, total_bonus_pct),
                })
            else
                -- Rangos reales desde `Data.DELIVERY_RANKS` (blindado con `safe_list`)
                local ranks_list = safe_list(if type(Data) == "table" then (Data.DELIVERY_RANKS or Data.RANKS) else nil)
                for idx_r, rk in ipairs(ranks_list) do
                    local min_del = rk.minDeliveries or 0
                    local unlocked = (p.completedDeliveries or 0) >= min_del
                    table.insert(cards, {
                        kind = "perk",
                        id = "perk_" .. tostring(rk.id or idx_r),
                        badge = string.format("R%d", idx_r),
                        tag = if unlocked then "ON" else tostring(min_del) .. "+",
                        accent = if unlocked then { 0.34, 0.88, 0.56 } else { 0.55, 0.60, 0.70 },
                        title = L10n.get_rank_name(rk),
                        subtitle = if unlocked then T("wh_status_owned") else string.format("%d+ %s", min_del, T("stats_total_deliveries")),
                        rank = rk,
                        unlocked = unlocked,
                    })
                end

                -- Tarjeta adicional de bonificaciones activas de almacenes + flota
                local armor_red = math.floor((1.0 - self.get_active_vehicle_armor_mult()) * 100.0 + 0.5)
                table.insert(cards, {
                    kind = "perk_empire",
                    id = "perk_active_empire",
                    badge = string.format("+%d%%", total_bonus_pct),
                    tag = string.format("-%d%%", armor_red),
                    accent = { 0.44, 0.88, 0.96 },
                    title = T("wh_stat_card_empire"),
                    subtitle = string.format("%d/%d · %s · -%d%%", self.get_owned_count(), #Warehouses.CATALOG, active_v.name, armor_red),
                })
            end
        end

        return cards
    end

    local function refresh_render_snap()
        local snap = self.render_snap
        local sec = math.clamp(self.section or 1, 1, 3)
        self.section = sec
        local tab_counts = { 2, 3, 2 }
        local max_tab = tab_counts[sec] or 2
        local tab = math.clamp(self.subtab[sec] or 1, 1, max_tab)
        self.subtab[sec] = tab
        local is_pad = State.last_input_device == "pad"

        -- Limpiar SIEMPRE primero para evitar tarjetas o fichas obsoletas de otra pestaña
        snap.section = sec
        snap.active_tab = tab
        snap.cards = {}
        snap.detail_title = ""
        snap.detail_subtitle = ""
        snap.detail_image_id = ""
        snap.detail_image_badge = ""
        snap.detail_image_tag = ""
        snap.detail_image_accent = { 0.82, 0.86, 0.92 }
        snap.detail_rows = {}
        snap.detail_xp_ratio = nil
        snap.detail_xp_text = nil
        snap.hints = {}
        snap.empty_msg = ""

        local ok_p, px, py = WorldNav.player_coords()
        local bank_bal = read_cash_bucket(BANK_PATHSET) or 0
        local wallet_bal = read_cash_bucket(WALLET_PATHSET) or 0

        snap.bank_str = format_money(bank_bal)
        snap.wallet_str = ""
        if wallet_bal > 0 then
            if L10n.active_lang == "es" then
                snap.wallet_str = "Efectivo: " .. format_money(wallet_bal)
            elseif L10n.active_lang == "fr" then
                snap.wallet_str = "Espèces : " .. format_money(wallet_bal)
            elseif L10n.active_lang == "pt" then
                snap.wallet_str = "Dinheiro: " .. format_money(wallet_bal)
            elseif L10n.active_lang == "de" then
                snap.wallet_str = "Bargeld: " .. format_money(wallet_bal)
            else
                snap.wallet_str = "Cash: " .. format_money(wallet_bal)
            end
        end

        snap.rail_tab_key = if is_pad then "LT/RT" else "Tab"
        snap.sub_left_key = if is_pad then "LB" else "Q"
        snap.sub_right_key = if is_pad then "RB" else "E"

        if sec == 1 then
            snap.section_title = T("wh_sec_warehouses")
            snap.tabs = { T("wh_tab_owned"), T("wh_tab_for_sale") }
        elseif sec == 2 then
            snap.section_title = T("wh_sec_vehicles")
            snap.tabs = { T("wh_tab_garage"), T("wh_tab_vans"), T("wh_tab_trucks") }
        else
            snap.section_title = T("wh_sec_stats")
            snap.tabs = { T("wh_tab_career"), T("wh_tab_perks") }
        end

        local ok_cards, cards_or_err = pcall(build_filtered_cards, px, py, ok_p)
        local cards: { any } = if ok_cards and type(cards_or_err) == "table" then cards_or_err else {}
        if not ok_cards then
            vise.log("[food_delivery] Aviso build_filtered_cards capturado: " .. tostring(cards_or_err))
        end

        snap.cards = cards
        if #cards == 0 then
            self.sel_idx = 1
            self.scroll_top = 1
        else
            self.sel_idx = math.clamp(self.sel_idx, 1, #cards)
            local visible_max = 6
            if self.sel_idx < self.scroll_top then
                self.scroll_top = self.sel_idx
            elseif self.sel_idx > self.scroll_top + visible_max - 1 then
                self.scroll_top = self.sel_idx - visible_max + 1
            end
            self.scroll_top = math.clamp(self.scroll_top, 1, math.max(1, #cards - visible_max + 1))
        end
        snap.sel_idx = self.sel_idx
        snap.scroll_top = self.scroll_top
        snap.empty_msg = if #cards == 0 and sec == 1 and tab == 1 then T("wh_row_empty_owned", #Warehouses.CATALOG) else ""

        local sel = cards[self.sel_idx]
        local k_enter = if is_pad then "A" else "Enter"
        local k_g = if is_pad then "X" else "G"
        local k_f = if is_pad then "Y" else "F"
        local k_close = if is_pad then "B" else "F9"
        local sort_lbl = if self.sort_mode == "price" then T("wh_act_sort_price") else T("wh_act_sort_near")

        if sel ~= nil then
            if sel.kind == "warehouse" and sel.wh ~= nil then
                local wh: WarehouseSpec = sel.wh
                local pct = math.floor((wh.bonus_pct or 0.0) * 100.0 + 0.5)
                local tot_wh_pct = math.floor(self.get_warehouse_bonus_pct() * 100.0 + 0.5)
                snap.detail_title = string.upper(get_wh_name(wh))
                snap.detail_subtitle = string.format("%s · %s", get_wh_tier_label(wh.tier), wh.zone)
                snap.detail_image_id = wh.id
                snap.detail_image_badge = string.format("T%d", wh.tier or 1)
                snap.detail_image_tag = wh.zone
                snap.detail_image_accent = wh.accent or { 0.82, 0.86, 0.92 }
                snap.detail_rows = {
                    {
                        label = T("wh_lbl_passive_bonus"),
                        value = string.format("+%d%%", pct),
                        col = { 0.42, 0.92, 0.58 },
                    },
                    {
                        label = T("wh_lbl_price_status"),
                        value = if sel.owned then T("wh_status_owned") else format_money(wh.price),
                        col = if sel.owned then { 0.42, 0.92, 0.58 } else { 0.98, 0.84, 0.40 },
                    },
                    {
                        label = T("wh_lbl_distance"),
                        value = format_dist(sel.dist),
                    },
                    {
                        label = T("wh_lbl_logistics"),
                        value = "5/5 (+40% · +75 XP)",
                        col = { 0.62, 0.86, 1.00 },
                    },
                    {
                        label = T("wh_sec_warehouses"),
                        value = string.format("%d / %d (+%d%%)", self.get_owned_count(), #Warehouses.CATALOG, tot_wh_pct),
                    },
                }
                if sel.owned then
                    table.insert(snap.hints, { label = T("wh_act_start_route"), key = k_enter })
                else
                    table.insert(snap.hints, { label = T("wh_act_buy"), key = k_enter })
                end
                table.insert(snap.hints, { label = T("wh_act_waypoint"), key = k_g })
                table.insert(snap.hints, { label = sort_lbl, key = k_f })
            elseif sel.kind == "vehicle" and sel.veh ~= nil then
                local v: FleetVehicleSpec = sel.veh
                local b_pct = math.floor((v.bonus_pct or 0.0) * 100.0 + 0.5)
                local dmg_red = math.floor((1.0 - (v.armor_mult or 1.0)) * 100.0 + 0.5)
                local status_txt = if sel.active
                    then T("wh_lbl_active_badge")
                    elseif sel.owned then T("wh_status_owned")
                    elseif v.free_default then T("wh_lbl_included")
                    else format_money(v.price)
                local status_col = if sel.active
                    then { 0.36, 0.92, 0.58 }
                    elseif sel.owned then { 0.56, 0.82, 0.98 }
                    else { 0.98, 0.84, 0.40 }

                snap.detail_title = string.upper(v.name)
                snap.detail_subtitle = T(v.class_key)
                snap.detail_image_id = v.id
                snap.detail_image_badge = string.upper(v.name)
                snap.detail_image_tag = string.upper(v.model)
                snap.detail_image_accent = v.accent or { 0.82, 0.86, 0.92 }
                snap.detail_rows = {
                    {
                        label = T("wh_lbl_price_status"),
                        value = status_txt,
                        col = status_col,
                    },
                    {
                        label = T("wh_lbl_cargo_armor"),
                        value = if dmg_red > 0 then string.format("-%d%%", dmg_red) else "0%",
                        col = if dmg_red > 0 then { 0.44, 0.88, 0.96 } else { 0.82, 0.85, 0.90 },
                    },
                    {
                        label = T("wh_lbl_fleet_bonus"),
                        value = string.format("+%d%%", b_pct),
                        col = if b_pct > 0 then { 0.42, 0.92, 0.58 } else { 0.82, 0.85, 0.90 },
                    },
                    {
                        label = T("wh_lbl_logistics"),
                        value = "5/5",
                    },
                    {
                        label = T("wh_tab_garage"),
                        value = string.format("%d / %d", self.get_owned_vehicle_count(), #Warehouses.VEHICLE_CATALOG),
                    },
                }
                if not sel.owned then
                    table.insert(snap.hints, { label = T("wh_act_buy"), key = k_enter })
                elseif not sel.active then
                    table.insert(snap.hints, { label = T("wh_act_equip"), key = k_enter })
                end
                if sel.owned then
                    table.insert(snap.hints, { label = T("wh_act_call_veh"), key = k_g })
                end
                if tab ~= 1 then
                    table.insert(snap.hints, { label = sort_lbl, key = k_f })
                end
            elseif sel.kind == "stat" then
                local p = if type(Prog) == "table" and type(Prog.progression) == "table"
                    then Prog.progression
                    else { completedDeliveries = 0, perfectDeliveries = 0, reputation = 0, streak = 0, bestStreak = 0, totalEarnings = 0 }
                local cur_rank = Prog.get_current_rank()
                local next_rank = if cur_rank ~= nil then Prog.get_next_rank(cur_rank) else nil
                local active_v = self.get_active_vehicle()
                local cur_pay_mult = cur_rank.basePayMult or 1.0
                local cur_tip_pct = (cur_rank.tipBonusPct or 0.0) * 100.0
                snap.detail_title = string.upper(tostring(sel.title or ""))
                if sel.id == "stat_rank" then
                    snap.detail_subtitle = L10n.get_rank_name(cur_rank)
                    snap.detail_rows = {
                        { label = string.upper(T("stats_rank")), value = L10n.get_rank_name(cur_rank), col = { 0.98, 0.84, 0.40 } },
                        { label = string.upper(T("stats_xp")), value = tostring(p.reputation or 0) },
                        {
                            label = string.upper(T("wh_lbl_passive_bonus")),
                            value = string.format("x%.2f · +%.0f%%", cur_pay_mult, cur_tip_pct),
                            col = { 0.42, 0.92, 0.58 },
                        },
                        {
                            label = "NEXT",
                            value = if next_rank ~= nil
                                then string.format("%s (%d/%d)", L10n.get_rank_name(next_rank), p.completedDeliveries or 0, next_rank.minDeliveries or 0)
                                else T("stats_max_rank"),
                        },
                    }
                    if next_rank ~= nil then
                        local cur_min = cur_rank.minDeliveries or 0
                        local nxt_min = next_rank.minDeliveries or (cur_min + 1)
                        local span = math.max(1, nxt_min - cur_min)
                        snap.detail_xp_ratio = math.clamp(((p.completedDeliveries or 0) - cur_min) / span, 0.0, 1.0)
                        snap.detail_xp_text = string.format("%d / %d", p.completedDeliveries or 0, nxt_min)
                    else
                        snap.detail_xp_ratio = 1.0
                        snap.detail_xp_text = T("stats_max_rank")
                    end
                elseif sel.id == "stat_deliveries" then
                    local comp = p.completedDeliveries or 0
                    local perf = p.perfectDeliveries or 0
                    local perf_pct = if comp > 0 then math.floor((perf / comp) * 100.0 + 0.5) else 0
                    snap.detail_subtitle = L10n.get_rank_name(cur_rank)
                    snap.detail_rows = {
                        { label = string.upper(T("stats_total_deliveries")), value = tostring(comp) },
                        {
                            label = string.upper(T("stats_perfect_deliveries")),
                            value = string.format("%d (%d%%)", perf, perf_pct),
                            col = { 0.42, 0.92, 0.58 },
                        },
                        { label = string.upper(T("stats_streak")), value = string.format("%d / %d", p.streak or 0, p.bestStreak or 0) },
                        { label = string.upper(T("stats_shift")), value = string.format("%d · %s", State.shift_deliveries or 0, format_money(State.shift_earnings or 0)) },
                    }
                elseif sel.id == "stat_economy" then
                    snap.detail_subtitle = "BuckMe · Vice Eats"
                    snap.detail_rows = {
                        { label = string.upper(T("stats_total_earnings")), value = format_money(p.totalEarnings or 0), col = { 0.42, 0.92, 0.58 } },
                        { label = string.upper(T("stats_shift")), value = format_money(State.shift_earnings or 0) },
                        { label = "BUCKME BANK", value = format_money(bank_bal), col = { 0.98, 0.84, 0.40 } },
                        { label = "WALLET", value = format_money(wallet_bal) },
                    }
                else
                    local wh_pct = math.floor(self.get_warehouse_bonus_pct() * 100.0 + 0.5)
                    local fl_pct = math.floor(self.get_fleet_bonus_pct() * 100.0 + 0.5)
                    local tot_pct = wh_pct + fl_pct
                    local armor_red = math.floor((1.0 - self.get_active_vehicle_armor_mult()) * 100.0 + 0.5)
                    snap.detail_subtitle = active_v.name
                    snap.detail_rows = {
                        { label = T("wh_sec_warehouses"), value = string.format("%d / %d (+%d%%)", self.get_owned_count(), #Warehouses.CATALOG, wh_pct) },
                        { label = T("wh_sec_vehicles"), value = string.format("%d / %d (+%d%%)", self.get_owned_vehicle_count(), #Warehouses.VEHICLE_CATALOG, fl_pct) },
                        { label = T("wh_lbl_cargo_armor"), value = string.format("-%d%% (%s)", armor_red, active_v.name), col = { 0.44, 0.88, 0.96 } },
                        { label = T("wh_lbl_passive_bonus"), value = string.format("+%d%%", tot_pct), col = { 0.42, 0.92, 0.58 } },
                    }
                end
            elseif sel.kind == "perk" and sel.rank ~= nil then
                local rk = sel.rank
                local pay_mult = rk.basePayMult or 1.0
                local tip_pct = (rk.tipBonusPct or 0.0) * 100.0
                local min_d = (rk.minRouteDistM or 400) / 1000.0
                local max_d = (rk.maxRouteDistM or 1200) / 1000.0
                snap.detail_title = string.upper(L10n.get_rank_name(rk))
                snap.detail_subtitle = if sel.unlocked
                    then T("wh_status_owned")
                    else string.format("%d+ %s", rk.minDeliveries or 0, T("stats_total_deliveries"))
                local perk_desc = if rk.id == "vip"
                    then T("rank_perk_vip")
                    elseif rk.id == "express" then T("rank_perk_express")
                    else T("rank_perk_novato")
                snap.detail_rows = {
                    { label = "PAYOUT MULT", value = string.format("x%.2f", pay_mult), col = { 0.42, 0.92, 0.58 } },
                    { label = "TIP BONUS", value = string.format("+%.0f%%", tip_pct), col = { 0.98, 0.84, 0.40 } },
                    { label = "RANGE", value = string.format("%.1f – %.1f km", min_d, max_d) },
                    { label = "PERKS", value = perk_desc },
                }
            elseif sel.kind == "perk_empire" then
                local active_v = self.get_active_vehicle()
                local wh_pct = math.floor(self.get_warehouse_bonus_pct() * 100.0 + 0.5)
                local fl_pct = math.floor(self.get_fleet_bonus_pct() * 100.0 + 0.5)
                local tot_pct = wh_pct + fl_pct
                local armor_red = math.floor((1.0 - self.get_active_vehicle_armor_mult()) * 100.0 + 0.5)
                snap.detail_title = string.upper(T("wh_stat_card_empire"))
                snap.detail_subtitle = active_v.name
                snap.detail_rows = {
                    { label = T("wh_sec_warehouses"), value = string.format("%d / %d (+%d%%)", self.get_owned_count(), #Warehouses.CATALOG, wh_pct), col = { 0.42, 0.92, 0.58 } },
                    { label = T("wh_lbl_fleet_bonus"), value = string.format("+%d%% (%s)", fl_pct, active_v.name), col = { 0.42, 0.92, 0.58 } },
                    { label = T("wh_lbl_cargo_armor"), value = string.format("-%d%%", armor_red), col = { 0.44, 0.88, 0.96 } },
                    { label = T("wh_lbl_passive_bonus"), value = string.format("+%d%%", tot_pct), col = { 0.98, 0.84, 0.40 } },
                }
            end
        end

        table.insert(snap.hints, { label = T("wh_act_close"), key = k_close })
        sync_live_preview_for_selection()
    end

    -- ------------------------------------------------------------------------
    -- Apertura / cierre y control de entrada (teclado + DualSense / Xbox)
    -- ------------------------------------------------------------------------
    function self.is_open(): boolean
        return self.hud_open
    end

    function self.open()
        if self.hud_open then
            return
        end
        if Hud.app ~= nil and Hud.stats_panel_open then
            Hud.app.close()
        end
        if GameUI.is_menu_open() then
            GameUI.close_menu()
        end
        self.hud_open = true
        self.open_guard_timer = 0.16
        -- Limpiar caché de miniaturas al abrir para detectar nuevas imágenes añadidas en `scripts/assets/food_delivery/`
        table.clear(self.thumb_cache)
        table.clear(self.thumb_miss_tick)
        if self.section == 1 and self.get_owned_count() == 0 then
            self.subtab[1] = 2
        end
        local inp: any = if type(vise) == "table" then (vise :: any).input else nil
        if type(inp) == "table" and type(inp.is_key_down) == "function" then
            for _, vk in ipairs({ VK_TAB, VK_RETURN, VK_SPACE, VK_BACK, VK_UP, VK_DOWN, VK_W, VK_S, VK_Q, VK_E, VK_F, VK_G, VK_1, VK_2, VK_3 }) do
                local ok, d = pcall(inp.is_key_down, vk)
                self.prev_keys[vk] = ok and d == true
            end
        end
        self.sync_owned_blips()
        play_ui_chime()
        refresh_render_snap()
        vise.log("[food_delivery] Vice Eats Logistics (Homestead HUD F9 + Live 3D Preview) abierto.")
    end

    function self.close()
        if not self.hud_open then
            if self.preview_cam ~= nil or self.preview_focus_active then
                teardown_preview(false)
            end
            return
        end
        self.hud_open = false
        self.close_block_timer = 0.28
        Hud.stats_close_guard_pad = true
        teardown_preview(true)
        vise.log("[food_delivery] Vice Eats Logistics (Homestead HUD F9) cerrado.")
    end

    function self.go_back()
        self.close()
    end

    function self.toggle()
        if self.hud_open then
            self.close()
        else
            self.open()
        end
    end

    local function key_down(vk: number): boolean
        local inp: any = if type(vise) == "table" then (vise :: any).input else nil
        if type(inp) ~= "table" or type(inp.is_key_down) ~= "function" then
            return false
        end
        local ok, d = pcall(inp.is_key_down, vk)
        if ok and d == true then
            State.last_input_device = "kb"
            return true
        end
        return false
    end

    local function key_just(vk: number): boolean
        local d = key_down(vk)
        local prev = self.prev_keys[vk] == true
        self.prev_keys[vk] = d
        return d and not prev
    end

    local function pad_action_down(action: string, raw_btn: string?): boolean
        local inp: any = if type(vise) == "table" then (vise :: any).input else nil
        if raw_btn ~= nil and type(inp) == "table" and type(inp.pad_is_down) == "function" then
            local ok_r, dr = pcall(inp.pad_is_down, raw_btn)
            if ok_r and dr == true then
                State.last_input_device = "pad"
                return true
            end
        end
        local hashes = PAD_READ[action]
        if hashes ~= nil and vise.native.available() then
            for _, h in ipairs(hashes) do
                local ok, r = pcall(vise.native.call, "PAD::IS_CONTROL_PRESSED", "i32,u32->b", 0, h)
                if ok and r == true then
                    State.last_input_device = "pad"
                    return true
                end
            end
        end
        return false
    end

    local function pad_action_just(action: string, raw_btn: string?): boolean
        local d = pad_action_down(action, raw_btn)
        local prev = self.prev_pad[action] == true
        self.prev_pad[action] = d
        return d and not prev
    end

    local function disable_gameplay_controls()
        if not vise.native.available() or vise.native.resolve("PAD::DISABLE_CONTROL_ACTION") == nil then
            return
        end
        for _, h in ipairs(GAMEPLAY_BLOCK) do
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
        end
    end

    local function handle_primary_action()
        local cards = safe_list(self.render_snap.cards)
        local sel = cards[self.sel_idx]
        if sel == nil then
            return
        end
        if sel.kind == "warehouse" and sel.wh ~= nil then
            local wh: WarehouseSpec = sel.wh
            if sel.owned then
                self.close()
                self.start_logistics_route(wh)
            else
                if self.buy_warehouse(wh) then
                    self.subtab[1] = 1
                    self.sel_idx = 1
                    refresh_render_snap()
                end
            end
        elseif sel.kind == "vehicle" and sel.veh ~= nil then
            local v: FleetVehicleSpec = sel.veh
            if self.buy_or_equip_vehicle(v) then
                refresh_render_snap()
            end
        end
    end

    local function handle_secondary_action()
        local cards = safe_list(self.render_snap.cards)
        local sel = cards[self.sel_idx]
        if sel == nil then
            return
        end
        if sel.kind == "warehouse" and sel.wh ~= nil then
            self.set_gps_to_warehouse(sel.wh)
        elseif sel.kind == "vehicle" and sel.owned and sel.veh ~= nil then
            if self.call_vehicle_here(sel.veh) then
                self.close()
            end
        end
    end

    local function poll_dashboard_input(dt: number)
        if self.open_guard_timer > 0.0 then
            self.open_guard_timer -= dt
            return
        end

        local changed = false
        local sec_count = 3
        local tab_counts = { 2, 3, 2 }

        -- Switch vertical section: Tab / LT / RT / 1 / 2 / 3
        if key_just(VK_TAB) or pad_action_just("sec_next", "RT") then
            self.section = (self.section % sec_count) + 1
            self.sel_idx = 1
            self.scroll_top = 1
            changed = true
        elseif pad_action_just("sec_prev", "LT") then
            self.section = ((self.section - 2) % sec_count) + 1
            self.sel_idx = 1
            self.scroll_top = 1
            changed = true
        elseif key_just(VK_1) then
            self.section = 1
            self.sel_idx = 1
            self.scroll_top = 1
            changed = true
        elseif key_just(VK_2) then
            self.section = 2
            self.sel_idx = 1
            self.scroll_top = 1
            changed = true
        elseif key_just(VK_3) then
            self.section = 3
            self.sel_idx = 1
            self.scroll_top = 1
            changed = true
        end

        -- Switch horizontal sub-tab: Q / E / LB / RB
        local max_tabs = tab_counts[self.section] or 2
        if key_just(VK_Q) or pad_action_just("tab_left", "LB") then
            local cur = self.subtab[self.section] or 1
            self.subtab[self.section] = ((cur - 2) % max_tabs) + 1
            self.sel_idx = 1
            self.scroll_top = 1
            changed = true
        elseif key_just(VK_E) or pad_action_just("tab_right", "RB") then
            local cur = self.subtab[self.section] or 1
            self.subtab[self.section] = (cur % max_tabs) + 1
            self.sel_idx = 1
            self.scroll_top = 1
            changed = true
        end

        -- Navigate card list: Up/Down/W/S/D-Pad with smooth hold-repeat
        local up_now = key_down(VK_UP) or key_down(VK_W) or pad_action_down("up", "DPAD_UP")
        local down_now = key_down(VK_DOWN) or key_down(VK_S) or pad_action_down("down", "DPAD_DOWN")
        local dir = if up_now and not down_now then -1 elseif down_now and not up_now then 1 else 0
        local cards = safe_list(self.render_snap.cards)
        if dir ~= 0 then
            if dir ~= self.nav_repeat_dir then
                self.nav_repeat_dir = dir
                self.nav_repeat_timer = 0.28
                if #cards > 0 then
                    self.sel_idx = ((self.sel_idx - 1 + dir) % #cards) + 1
                    changed = true
                end
            else
                self.nav_repeat_timer -= dt
                if self.nav_repeat_timer <= 0.0 then
                    self.nav_repeat_timer = 0.09
                    if #cards > 0 then
                        self.sel_idx = ((self.sel_idx - 1 + dir) % #cards) + 1
                        changed = true
                    end
                end
            end
        else
            self.nav_repeat_dir = 0
            self.nav_repeat_timer = 0.0
        end

        -- Actions: Enter/Space/A (primary), G/X (waypoint / call vehicle), F/Y (sort), Backspace (close)
        if key_just(VK_RETURN) or key_just(VK_SPACE) or pad_action_just("accept", "A") then
            handle_primary_action()
            return
        elseif key_just(VK_G) or pad_action_just("alt", "X") then
            handle_secondary_action()
            return
        elseif key_just(VK_F) or pad_action_just("extra", "Y") then
            if self.section == 1 or (self.section == 2 and (self.subtab[2] or 1) ~= 1) then
                self.sort_mode = if self.sort_mode == "nearest" then "price" else "nearest"
                self.sel_idx = 1
                self.scroll_top = 1
                changed = true
            end
        elseif key_just(VK_BACK) then
            self.close()
            return
        end

        if changed then
            play_ui_chime()
            refresh_render_snap()
        end
    end

    -- ------------------------------------------------------------------------
    -- Renderizador fullscreen estilo Homestead (`vise.ui.on_hud`, ZERO natives)
    -- ------------------------------------------------------------------------
    local function ensure_fonts(ui: any)
        if self.fonts_init then
            return
        end
        self.fonts_init = true
        if type(ui.load_font) ~= "function" then
            return
        end
        local ok_h, fh = pcall(ui.load_font, FONT_CONDENSED_PATH, 26)
        if ok_h and type(fh) == "number" then
            self.font_hdr = fh
        end
        local ok_b, fb = pcall(ui.load_font, FONT_BODY_PATH, 18)
        if ok_b and type(fb) == "number" then
            self.font_body = fb
        end
    end

    -- Intenta dibujar una miniatura real desde disco (`scripts/assets/food_delivery/<id>.png|.jpg`) vía `vise.ui.draw_image`.
    -- Nunca cachea `false` permanentemente: si falta una imagen, reintenta cada 3 s (y al reabrir F9).
    local function try_draw_disk_thumb(ui: any, id: string, x: number, y: number, w: number, h: number): boolean
        if type(ui.draw_image) ~= "function" or #id == 0 then
            return false
        end
        local cached = self.thumb_cache[id]
        if type(cached) == "string" then
            local ok, res = pcall(ui.draw_image, cached, x, y, w, h, 1.0, 1.0, 1.0, 1.0)
            if ok and res == true then
                return true
            end
            self.thumb_cache[id] = nil
        end
        local last_miss = self.thumb_miss_tick[id]
        if last_miss ~= nil and (self.hud_clock - last_miss) < 3.0 then
            return false
        end
        for _, dir in ipairs(ASSET_DIRS) do
            for _, ext in ipairs({ ".png", ".jpg" }) do
                local path = dir .. id .. ext
                local ok, res = pcall(ui.draw_image, path, x, y, w, h, 1.0, 1.0, 1.0, 1.0)
                if ok and res == true then
                    self.thumb_cache[id] = path
                    self.thumb_miss_tick[id] = nil
                    if not self.thumb_logged[id] then
                        self.thumb_logged[id] = true
                        table.insert(self.pending_thumb_logs, string.format(
                            "[food_delivery] vise.ui.draw_image OK (%s): '%s'",
                            id, path
                        ))
                    end
                    return true
                end
            end
        end
        self.thumb_miss_tick[id] = self.hud_clock
        return false
    end

    -- Miniatura minimalista sobria cuando no hay imagen local en disco (el edificio/vehículo real 3D se ve en vivo detrás)
    local function draw_card_thumbnail(ui: any, x: number, y: number, w: number, h: number, item: any, is_sel: boolean, sc: number)
        local id = tostring(item.id or "")
        local drew_img = try_draw_disk_thumb(ui, id, x, y, w, h)
        if drew_img then
            if item.active then
                draw_rect(ui, x + 5, y + 5, 8, 8, 0.26, 0.90, 0.56, 0.98, 4)
            elseif item.owned then
                draw_rect(ui, x + 5, y + 5, 8, 8, 0.42, 0.84, 0.62, 0.95, 4)
            end
            draw_outline(ui, x, y, w, h, 1.0, 1.0, 1.0, 0.22, 1, 1.0)
            return
        end

        local ac = item.accent or { 0.82, 0.86, 0.92 }
        if is_sel then
            draw_grad(ui, x, y, w, h, 0.13, 0.15, 0.21, 0.96, 0.08, 0.10, 0.15, 0.98, true)
        else
            draw_grad(ui, x, y, w, h, 0.10, 0.12, 0.17, 0.92, 0.07, 0.08, 0.12, 0.95, true)
        end
        -- Barra de acento inferior discreta
        draw_rect(ui, x, y + h - 3, w, 3, ac[1], ac[2], ac[3], 0.90, 0)

        -- Monograma / etiqueta sobria (sin dibujos azules caricaturescos)
        local badge = tostring(item.badge or "")
        local tag = tostring(item.tag or "")
        local b_sz = math.floor(19 * sc)
        local t_sz = math.floor(11 * sc)
        local bw = measure_px(ui, badge, b_sz, 700, self.font_hdr)
        draw_text_styled(ui, x + (w - bw) * 0.5, y + math.floor(h * 0.22), badge, b_sz, 0.96, 0.97, 1.0, 0.96, 700, self.font_hdr, false)
        if #tag > 0 then
            local fit_tag = fit_text_px(ui, tag, w - 10, t_sz, 600, self.font_body)
            local tw = measure_px(ui, fit_tag, t_sz, 600, self.font_body)
            draw_text_styled(ui, x + (w - tw) * 0.5, y + math.floor(h * 0.62), fit_tag, t_sz, 0.68, 0.73, 0.82, 0.90, 600, self.font_body, false)
        end

        if item.active then
            draw_rect(ui, x + 5, y + 5, 7, 7, 0.26, 0.90, 0.56, 0.98, 3.5)
        elseif item.owned then
            draw_rect(ui, x + 5, y + 5, 7, 7, 0.42, 0.84, 0.62, 0.92, 3.5)
        elseif is_sel and (item.kind == "warehouse" or item.kind == "vehicle") then
            -- Punto indicador sutil de vista previa 3D en vivo
            draw_rect(ui, x + 5, y + 5, 7, 7, 0.96, 0.78, 0.30, 0.95, 3.5)
        end
        draw_outline(ui, x, y, w, h, 1.0, 1.0, 1.0, 0.14, 1, 1.0)
    end

    local function wh_prompt_label(kind: string): string
        local lang = L10n.active_lang
        if kind == "enter" then
            if lang == "es" then return "ENTRAR AL ALMACÉN"
            elseif lang == "fr" then return "ENTRER DANS L'ENTREPÔT"
            elseif lang == "pt" then return "ENTRAR NO ARMAZÉM"
            elseif lang == "de" then return "LAGER BETRETEN"
            else return "ENTER WAREHOUSE" end
        elseif kind == "exit" then
            if lang == "es" then return "SALIR DEL ALMACÉN"
            elseif lang == "fr" then return "SORTIR DE L'ENTREPÔT"
            elseif lang == "pt" then return "SAIR DO ARMAZÉM"
            elseif lang == "de" then return "LAGER VERLASSEN"
            else return "EXIT WAREHOUSE" end
        else
            if lang == "es" then return "TERMINAL LOGÍSTICO (F9)"
            elseif lang == "fr" then return "TERMINAL LOGISTIQUE (F9)"
            elseif lang == "pt" then return "TERMINAL LOGÍSTICO (F9)"
            elseif lang == "de" then return "LOGISTIK-TERMINAL (F9)"
            else return "LOGISTICS TERMINAL (F9)" end
        end
    end

    local function begin_warehouse_teleport(tx: number, ty: number, tz: number, hdg: number, entering_wh_id: string?, entering_tier: number?)
        if self.fade_tx ~= nil or not vise.native.available() then
            return
        end
        if self.wh_prompt_owned then
            Hud.hide_context_prompt()
            self.wh_prompt_owned = false
        end
        play_ui_chime()
        local ped = Entity.get_player_ped()
        local frozen = false
        if ped ~= nil then
            pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, true)
            frozen = true
        end
        self.fade_tx = {
            phase = "fade_out",
            timer = 0.0,
            tx = tx,
            ty = ty,
            tz = tz,
            hdg = hdg,
            entering_wh_id = entering_wh_id,
            entering_tier = entering_tier,
            ped_frozen = frozen,
            focus_set = false,
        }
    end

    local function abort_warehouse_teleport_safe()
        local tx = self.fade_tx
        self.fade_tx = nil
        self.fade_alpha = 0.0
        if tx ~= nil and vise.native.available() then
            if tx.focus_set then
                pcall(vise.native.call, "STREAMING::CLEAR_FOCUS", "->")
            end
            if tx.ped_frozen then
                local ped = Entity.get_player_ped()
                if ped ~= nil then
                    pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
                end
            end
        end
    end

    local function tick_warehouse_interior(dt: number)
        -- 1) Procesar transición con fundido suave + precarga de colisiones/interior
        local tx = self.fade_tx
        if tx ~= nil then
            disable_gameplay_controls()
            tx.timer += dt
            if tx.phase == "fade_out" then
                self.fade_alpha = math.clamp(tx.timer / 0.28, 0.0, 1.0)
                if tx.timer >= 0.28 then
                    tx.phase = "stream"
                    tx.timer = 0.0
                    self.fade_alpha = 1.0
                    if vise.native.available() then
                        pcall(vise.native.call, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", tx.tx, tx.ty, tx.tz, 0.0, 0.0, 0.0)
                        pcall(vise.native.call, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", tx.tx, tx.ty, tx.tz)
                        tx.focus_set = true
                        if vise.native.resolve("INTERIOR::GET_INTERIOR_AT_COORDS") ~= nil
                            and vise.native.resolve("INTERIOR::PIN_INTERIOR_IN_MEMORY") ~= nil
                        then
                            local ok_i, iid = pcall(vise.native.call, "INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", tx.tx, tx.ty, tx.tz)
                            if ok_i and type(iid) == "number" and iid ~= 0 then
                                pcall(vise.native.call, "INTERIOR::PIN_INTERIOR_IN_MEMORY", "i32->", iid)
                            end
                        end
                    end
                end
            elseif tx.phase == "stream" then
                self.fade_alpha = 1.0
                if tx.timer >= 0.42 then
                    local ped = Entity.get_player_ped()
                    if ped ~= nil and vise.native.available() then
                        local gz = WorldNav.resolve_ground_z(tx.tx, tx.ty, tx.tz + 1.5, tx.tz)
                        local safe_z = if math.abs(gz - tx.tz) <= 2.5 then gz else tx.tz
                        pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, tx.tx, tx.ty, safe_z + 0.08, false, false, false, 0.0)
                        pcall(vise.native.call, "ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, tx.hdg)
                    end
                    self.inside_wh_id = tx.entering_wh_id
                    if tx.entering_tier ~= nil then
                        self.inside_tier = tx.entering_tier
                    end
                    if tx.focus_set and vise.native.available() then
                        pcall(vise.native.call, "STREAMING::CLEAR_FOCUS", "->")
                        tx.focus_set = false
                    end
                    if tx.ped_frozen and vise.native.available() then
                        if ped ~= nil then
                            pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, false)
                        end
                        tx.ped_frozen = false
                    end
                    tx.phase = "fade_in"
                    tx.timer = 0.0
                    vise.log(string.format(
                        "[food_delivery] Almacén interior transición completada: inside_wh=%s tier=%d en (%.2f, %.2f, %.2f)",
                        tostring(self.inside_wh_id),
                        self.inside_tier,
                        tx.tx, tx.ty, tx.tz
                    ))
                end
            else -- "fade_in"
                self.fade_alpha = math.clamp(1.0 - (tx.timer / 0.32), 0.0, 1.0)
                if tx.timer >= 0.32 then
                    self.fade_alpha = 0.0
                    self.fade_tx = nil
                end
            end
            return
        end

        -- 2) Prompts de entrada (exterior de almacén en propiedad) / salida + oficina (interior)
        local j = get_job()
        local job_st = if j ~= nil and j:is_running() then tostring(j:current_state() or "running") else "IDLE"
        local can_prompt = (not self.hud_open)
            and (not Hud.stats_panel_open)
            and (job_st == "IDLE" or job_st == "go_to_next_pickup")
        local ped = Entity.get_player_ped()
        local ok_p, px, py, pz = WorldNav.player_coords()

        if not can_prompt or ped == nil or not ok_p or Entity.is_player_in_any_vehicle(ped) then
            if self.wh_prompt_owned then
                Hud.hide_context_prompt()
                self.wh_prompt_owned = false
            end
            return
        end

        -- Dentro de un almacén en propiedad: salida en puerta + terminal logístico F9 en oficina
        if self.inside_wh_id ~= nil then
            local interior = WAREHOUSE_INTERIORS[self.inside_tier] or WAREHOUSE_INTERIORS[1]
            local dist_center = WorldNav.dist2d(px, py, interior.spawn_x, interior.spawn_y)
            if dist_center > 45.0 then
                -- El jugador salió por otro medio (p. ej. teletransporte externo)
                self.inside_wh_id = nil
                if self.wh_prompt_owned then
                    Hud.hide_context_prompt()
                    self.wh_prompt_owned = false
                end
                return
            end

            local d_exit = WorldNav.dist2d(px, py, interior.exit_x, interior.exit_y)
            local d_desk = WorldNav.dist2d(px, py, interior.desk_x, interior.desk_y)
            if d_exit <= 2.6 and d_exit <= d_desk then
                self.wh_prompt_owned = true
                if Hud.update_context_prompt(wh_prompt_label("exit"), interior.exit_x, interior.exit_y, interior.exit_z) then
                    local ret_wh = find_wh_by_id(self.inside_wh_id) or Warehouses.CATALOG[1]
                    begin_warehouse_teleport(ret_wh.x, ret_wh.y, ret_wh.z, 0.0, nil, nil)
                end
                return
            elseif d_desk <= 2.8 then
                self.wh_prompt_owned = true
                if Hud.update_context_prompt(wh_prompt_label("desk"), interior.desk_x, interior.desk_y, interior.desk_z) then
                    Hud.hide_context_prompt()
                    self.wh_prompt_owned = false
                    self.section = 1
                    self.subtab[1] = 1
                    self.open()
                end
                return
            end

            if self.wh_prompt_owned then
                Hud.hide_context_prompt()
                self.wh_prompt_owned = false
            end
            return
        end

        -- Exterior: comprobar proximidad a la puerta de cualquier almacén EN PROPIEDAD (<= 3.5 m)
        local near_wh: WarehouseSpec? = nil
        local best_d = 3.501
        for _, wh in ipairs(safe_list(Warehouses.CATALOG)) do
            if self.owned[wh.id] == true then
                local d2 = WorldNav.dist2d(px, py, wh.x, wh.y)
                if d2 < best_d and math.abs(pz - wh.z) <= 3.5 then
                    best_d = d2
                    near_wh = wh
                end
            end
        end

        if near_wh ~= nil then
            self.wh_prompt_owned = true
            if Hud.update_context_prompt(wh_prompt_label("enter"), near_wh.x, near_wh.y, near_wh.z) then
                local tier = math.clamp(near_wh.tier or 1, 1, 3)
                local interior = WAREHOUSE_INTERIORS[tier] or WAREHOUSE_INTERIORS[1]
                begin_warehouse_teleport(interior.spawn_x, interior.spawn_y, interior.spawn_z, interior.spawn_hdg, near_wh.id, tier)
            end
        elseif self.wh_prompt_owned then
            Hud.hide_context_prompt()
            self.wh_prompt_owned = false
        end
    end

    local function render_hud()
        if self.unloaded then
            return
        end
        local ui: any = if type(vise) == "table" then (vise :: any).ui else nil
        if type(ui) ~= "table" or type(ui.draw_rect) ~= "function" then
            return
        end

        -- Cortina de fundido suave al entrar/salir de un interior de almacén (cero riesgo de pantalla negra al descargar)
        if self.fade_alpha > 0.01 then
            local fvw, fvh = 1920, 1080
            if type(ui.viewport_size) == "function" then
                local ok_vp, rw, rh = pcall(ui.viewport_size)
                if ok_vp and finite(rw) and finite(rh) and rw >= 320 and rh >= 240 then
                    fvw, fvh = rw, rh
                end
            end
            ui.draw_rect(0, 0, fvw, fvh, 0.0, 0.0, 0.0, math.clamp(self.fade_alpha, 0.0, 1.0), 0)
        end

        if not self.hud_open then
            return
        end

        ensure_fonts(ui)

        local vw, vh = 1920, 1080
        if type(ui.viewport_size) == "function" then
            local ok_vp, rw, rh = pcall(ui.viewport_size)
            if ok_vp and finite(rw) and finite(rh) and rw >= 320 and rh >= 240 then
                vw, vh = rw, rh
            end
        end

        local sc = math.clamp(vh / 1080.0, 0.70, 1.85)
        local snap = self.render_snap

        -- 1. Left atmospheric vignette & sidebar backdrop (fades cleanly into live 3D world)
        local rail_w = math.floor(64 * sc)
        local panel_w = math.floor(396 * sc)
        local feather_w = math.floor(130 * sc)
        draw_rect(ui, 0, 0, rail_w, vh, 0.05, 0.06, 0.09, 0.94, 0)
        draw_rect(ui, rail_w, 0, panel_w, vh, 0.08, 0.09, 0.14, 0.84, 0)
        draw_grad(ui, rail_w + panel_w, 0, feather_w, vh, 0.08, 0.09, 0.14, 0.84, 0.08, 0.09, 0.14, 0.0, false)
        draw_line(ui, rail_w, 0, rail_w, vh, 1.0, 1.0, 1.0, 0.10, 1.0)

        -- 2. Left Vertical Icon Rail (`VE` monogram + 3 icons + Tab keycap)
        local logo_sz = math.floor(30 * sc)
        local logo_w = measure_px(ui, "VE", logo_sz, 700, self.font_hdr)
        draw_text_styled(ui, (rail_w - logo_w) * 0.5, math.floor(24 * sc), "VE", logo_sz, 0.98, 0.98, 1.0, 0.98, 700, self.font_hdr, true)
        draw_rect(ui, math.floor(16 * sc), math.floor(62 * sc), rail_w - math.floor(32 * sc), 2, 0.88, 0.92, 0.98, 0.65, 1)

        local icon_start_y = math.floor(104 * sc)
        local icon_step = math.floor(64 * sc)
        local tile_h = math.floor(54 * sc)
        local icon_s = math.floor(28 * sc)

        for idx = 1, 3 do
            local iy = icon_start_y + (idx - 1) * icon_step
            local active = snap.section == idx
            if active then
                draw_rect(ui, 0, iy, rail_w, tile_h, 0.44, 0.52, 0.62, 0.42, 0)
                draw_rect(ui, 0, iy, math.max(3, math.floor(3.5 * sc)), tile_h, 0.88, 0.94, 1.0, 0.98, 0)
            end
            local cr, cg, cb, ca = 0.74, 0.78, 0.86, 0.80
            if active then
                cr, cg, cb, ca = 0.98, 0.99, 1.0, 1.0
            end
            local icx = rail_w * 0.5
            local icy = iy + tile_h * 0.5
            if idx == 1 then
                draw_rail_icon_warehouse(ui, icx, icy, icon_s, cr, cg, cb, ca)
            elseif idx == 2 then
                draw_rail_icon_vehicle(ui, icx, icy, icon_s, cr, cg, cb, ca)
            else
                draw_rail_icon_stats(ui, icx, icy, icon_s, cr, cg, cb, ca)
            end
        end

        -- `Tab` keycap below icons
        local tab_pill_y = icon_start_y + 3 * icon_step + math.floor(16 * sc)
        local tab_lbl = snap.rail_tab_key or "Tab"
        local tab_ksz = math.floor(13 * sc)
        local tab_tw = measure_px(ui, tab_lbl, tab_ksz, 700, self.font_body)
        local pill_w = math.max(math.floor(34 * sc), tab_tw + math.floor(14 * sc))
        local pill_h = math.floor(24 * sc)
        local pill_x = (rail_w - pill_w) * 0.5
        draw_rect(ui, pill_x, tab_pill_y, pill_w, pill_h, 0.94, 0.96, 0.99, 0.96, 4)
        draw_text_styled(ui, pill_x + (pill_w - tab_tw) * 0.5, tab_pill_y + math.floor(4 * sc), tab_lbl, tab_ksz, 0.08, 0.10, 0.14, 1.0, 700, self.font_body, false)

        -- 3. Left Panel Header (`WAREHOUSES` / `VEHICLES` / `STATISTICS`)
        local pad_x = rail_w + math.floor(26 * sc)
        local content_w = panel_w - math.floor(44 * sc)
        local hdr_y = math.floor(26 * sc)
        local hdr_sz = math.floor(34 * sc)
        draw_text_styled(ui, pad_x, hdr_y, tostring(snap.section_title or ""), hdr_sz, 0.97, 0.98, 1.0, 1.0, 700, self.font_hdr, true)

        -- 4. Sub-tabs bar (`[Q]`  TAB1  |  TAB2  |  TAB3  `[E]`)
        local tabs_y = math.floor(82 * sc)
        local tab_h = math.floor(28 * sc)
        local key_sz = math.floor(13 * sc)
        local q_w = math.floor(26 * sc)
        local q_lbl = snap.sub_left_key or "Q"
        local e_lbl = snap.sub_right_key or "E"
        local q_tw = measure_px(ui, q_lbl, key_sz, 700, self.font_body)
        local e_tw = measure_px(ui, e_lbl, key_sz, 700, self.font_body)

        draw_rect(ui, pad_x, tabs_y + math.floor(2 * sc), q_w, tab_h - math.floor(4 * sc), 0.94, 0.96, 0.99, 0.96, 4)
        draw_text_styled(ui, pad_x + (q_w - q_tw) * 0.5, tabs_y + math.floor(5 * sc), q_lbl, key_sz, 0.08, 0.10, 0.14, 1.0, 700, self.font_body, false)

        local e_x = pad_x + content_w - q_w
        draw_rect(ui, e_x, tabs_y + math.floor(2 * sc), q_w, tab_h - math.floor(4 * sc), 0.94, 0.96, 0.99, 0.96, 4)
        draw_text_styled(ui, e_x + (q_w - e_tw) * 0.5, tabs_y + math.floor(5 * sc), e_lbl, key_sz, 0.08, 0.10, 0.14, 1.0, 700, self.font_body, false)

        local tab_area_x = pad_x + q_w + math.floor(10 * sc)
        local tab_area_w = (e_x - math.floor(10 * sc)) - tab_area_x
        local tabs_list = safe_list(snap.tabs)
        local n_tabs = math.max(1, #tabs_list)
        local single_tw = tab_area_w / n_tabs
        local tab_fsz = math.floor(14 * sc)
        for ti = 1, n_tabs do
            local tx = tab_area_x + (ti - 1) * single_tw
            local is_act = snap.active_tab == ti
            local lbl = tostring(tabs_list[ti] or "")
            if is_act then
                draw_rect(ui, tx + 2, tabs_y, single_tw - 4, tab_h, 0.95, 0.96, 0.99, 0.98, 2)
                local lw = measure_px(ui, lbl, tab_fsz, 700, self.font_body)
                draw_text_styled(ui, tx + (single_tw - lw) * 0.5, tabs_y + math.floor(6 * sc), lbl, tab_fsz, 0.08, 0.10, 0.14, 1.0, 700, self.font_body, false)
            else
                draw_rect(ui, tx + 2, tabs_y, single_tw - 4, tab_h, 0.14, 0.16, 0.22, 0.50, 2)
                local lw = measure_px(ui, lbl, tab_fsz, 600, self.font_body)
                draw_text_styled(ui, tx + (single_tw - lw) * 0.5, tabs_y + math.floor(6 * sc), lbl, tab_fsz, 0.78, 0.82, 0.89, 0.92, 600, self.font_body, false)
            end
        end
        draw_line(ui, pad_x, tabs_y + tab_h + math.floor(6 * sc), pad_x + content_w, tabs_y + tab_h + math.floor(6 * sc), 1.0, 1.0, 1.0, 0.18, 1.0)

        -- 5. Scrollable Card List (up to 6 visible cards)
        local list_y = tabs_y + tab_h + math.floor(20 * sc)
        local card_h = math.floor(78 * sc)
        local card_gap = math.floor(9 * sc)
        local sb_w = math.floor(5 * sc)
        local card_w = content_w - sb_w - math.floor(10 * sc)
        local visible_max = 6
        local cards = safe_list(snap.cards)

        if #cards == 0 then
            draw_rect(ui, pad_x, list_y, card_w, math.floor(86 * sc), 0.12, 0.14, 0.20, 0.80, 3)
            draw_outline(ui, pad_x, list_y, card_w, math.floor(86 * sc), 1.0, 1.0, 1.0, 0.14, 3, 1.0)
            local empty_txt = if type(snap.empty_msg) == "string" and #snap.empty_msg > 0 then snap.empty_msg else "—"
            draw_text_styled(ui, pad_x + math.floor(14 * sc), list_y + math.floor(30 * sc), fit_text_px(ui, empty_txt, card_w - 28, math.floor(15 * sc), 500, self.font_body), math.floor(15 * sc), 0.82, 0.86, 0.92, 0.90, 500, self.font_body, false)
        else
            local last_idx = math.min(#cards, (snap.scroll_top or 1) + visible_max - 1)
            local thumb_pad = math.floor(7 * sc)
            local thumb_w = math.floor(108 * sc)
            local thumb_h = card_h - thumb_pad * 2
            local title_sz = math.floor(18 * sc)
            local sub_sz = math.floor(14 * sc)

            for ci = (snap.scroll_top or 1), last_idx do
                local item = cards[ci]
                if item ~= nil then
                    local row_i = ci - (snap.scroll_top or 1)
                    local cy = list_y + row_i * (card_h + card_gap)
                    local is_sel = ci == snap.sel_idx

                    if is_sel then
                        draw_grad(ui, pad_x, cy, card_w, card_h, 0.95, 0.96, 0.98, 0.97, 0.80, 0.83, 0.88, 0.96, false)
                        draw_outline(ui, pad_x, cy, card_w, card_h, 1.0, 1.0, 1.0, 0.92, 2, 1.2)
                    else
                        draw_rect(ui, pad_x, cy, card_w, card_h, 0.10, 0.12, 0.18, 0.78, 2)
                        draw_outline(ui, pad_x, cy, card_w, card_h, 1.0, 1.0, 1.0, 0.10, 2, 1.0)
                    end

                    -- Left thumbnail (real disk image if available, else crisp minimalist badge)
                    local tx = pad_x + thumb_pad
                    local ty = cy + thumb_pad
                    draw_card_thumbnail(ui, tx, ty, thumb_w, thumb_h, item, is_sel, sc)

                    -- Right text stack
                    local text_x = tx + thumb_w + math.floor(13 * sc)
                    local max_tw = (pad_x + card_w) - text_x - math.floor(10 * sc)
                    local fit_title = fit_text_px(ui, tostring(item.title or ""), max_tw, title_sz, 600, self.font_body)
                    local fit_sub = fit_text_px(ui, tostring(item.subtitle or ""), max_tw, sub_sz, 500, self.font_body)

                    if is_sel then
                        draw_text_styled(ui, text_x, cy + math.floor(16 * sc), fit_title, title_sz, 0.08, 0.10, 0.15, 1.0, 700, self.font_body, false)
                        draw_text_styled(ui, text_x, cy + math.floor(42 * sc), fit_sub, sub_sz, 0.24, 0.28, 0.36, 0.96, 500, self.font_body, false)
                    else
                        draw_text_styled(ui, text_x, cy + math.floor(16 * sc), fit_title, title_sz, 0.94, 0.96, 0.99, 0.96, 600, self.font_body, false)
                        draw_text_styled(ui, text_x, cy + math.floor(42 * sc), fit_sub, sub_sz, 0.66, 0.71, 0.80, 0.90, 500, self.font_body, false)
                    end
                end
            end

            -- Thin right-edge scrollbar
            local total_list_h = visible_max * card_h + (visible_max - 1) * card_gap
            local sb_x = pad_x + content_w - sb_w
            draw_rect(ui, sb_x, list_y, sb_w, total_list_h, 1.0, 1.0, 1.0, 0.16, 2)
            local ratio = math.min(1.0, visible_max / math.max(1, #cards))
            local thumb_sb_h = math.max(math.floor(36 * sc), math.floor(total_list_h * ratio))
            local max_scroll = math.max(1, #cards - visible_max)
            local frac = if #cards > visible_max then ((snap.scroll_top or 1) - 1) / max_scroll else 0.0
            local thumb_sb_y = list_y + math.floor((total_list_h - thumb_sb_h) * frac)
            draw_rect(ui, sb_x, thumb_sb_y, sb_w, thumb_sb_h, 0.94, 0.96, 1.0, 0.92, 2)
        end

        -- 6. Top-Right Balance Readout (`$XX,XXX`)
        local right_margin = math.floor(42 * sc)
        local bal_sz = math.floor(34 * sc)
        local bal_txt = tostring(snap.bank_str or "$0")
        local bal_w = measure_px(ui, bal_txt, bal_sz, 700, self.font_hdr)
        draw_text_styled(ui, vw - right_margin - bal_w, math.floor(24 * sc), bal_txt, bal_sz, 0.98, 0.99, 1.0, 1.0, 700, self.font_hdr, true)
        if type(snap.wallet_str) == "string" and #snap.wallet_str > 0 then
            local w_sz = math.floor(14 * sc)
            local ww = measure_px(ui, snap.wallet_str, w_sz, 600, self.font_body)
            draw_text_styled(ui, vw - right_margin - ww, math.floor(62 * sc), snap.wallet_str, w_sz, 0.78, 0.84, 0.90, 0.90, 600, self.font_body, true)
        end

        -- 7. Right Floating Detail Info Card (con vista previa grande de imagen para vehículos y almacenes)
        if type(snap.detail_title) == "string" and #snap.detail_title > 0 then
            local d_rows = safe_list(snap.detail_rows)
            local dc_w = math.floor(408 * sc)
            local dc_x = vw - right_margin - dc_w
            local dc_y = math.floor(118 * sc)
            local inner_x = dc_x + math.floor(20 * sc)
            local inner_w = dc_w - math.floor(40 * sc)

            local has_preview_banner = type(snap.detail_image_id) == "string" and #snap.detail_image_id > 0
            local banner_h = if has_preview_banner then math.floor(194 * sc) else 0
            local banner_gap = if has_preview_banner then math.floor(12 * sc) else 0

            local row_h = math.floor(30 * sc)
            local extra_xp_h = if snap.detail_xp_ratio ~= nil then math.floor(34 * sc) else 0
            local dc_h = banner_h + banner_gap + math.floor(88 * sc) + #d_rows * row_h + extra_xp_h

            draw_rect(ui, dc_x, dc_y, dc_w, dc_h, 0.08, 0.09, 0.14, 0.90, 3)
            draw_outline(ui, dc_x, dc_y, dc_w, dc_h, 1.0, 1.0, 1.0, 0.16, 3, 1.0)

            -- Vista previa grande en la parte superior del panel derecho (imagen real de disco o respaldo sobrio)
            if has_preview_banner then
                local bx = dc_x + math.floor(10 * sc)
                local by = dc_y + math.floor(10 * sc)
                local bw = dc_w - math.floor(20 * sc)
                local bh = banner_h - math.floor(10 * sc)
                local drew_big = try_draw_disk_thumb(ui, snap.detail_image_id, bx, by, bw, bh)
                if not drew_big then
                    local ac = snap.detail_image_accent or { 0.82, 0.86, 0.92 }
                    draw_grad(ui, bx, by, bw, bh, 0.12, 0.14, 0.20, 0.96, 0.07, 0.08, 0.12, 0.98, true)
                    draw_rect(ui, bx, by + bh - 3, bw, 3, ac[1], ac[2], ac[3], 0.88, 0)
                    local b_txt = tostring(snap.detail_image_badge or snap.detail_title)
                    local b_sz = math.floor(26 * sc)
                    local btw = measure_px(ui, b_txt, b_sz, 700, self.font_hdr)
                    draw_text_styled(ui, bx + (bw - btw) * 0.5, by + math.floor(bh * 0.34), b_txt, b_sz, 0.94, 0.96, 0.99, 0.94, 700, self.font_hdr, false)
                    local t_txt = tostring(snap.detail_image_tag or "")
                    if #t_txt > 0 then
                        local t_sz = math.floor(13 * sc)
                        local ttw = measure_px(ui, t_txt, t_sz, 600, self.font_body)
                        draw_text_styled(ui, bx + (bw - ttw) * 0.5, by + math.floor(bh * 0.58), t_txt, t_sz, 0.66, 0.72, 0.82, 0.90, 600, self.font_body, false)
                    end
                end
                draw_outline(ui, bx, by, bw, bh, 1.0, 1.0, 1.0, 0.18, 2, 1.0)
            end

            local text_top = dc_y + banner_h + banner_gap
            local dt_sz = math.floor(24 * sc)
            local ds_sz = math.floor(14 * sc)

            draw_text_styled(
                ui,
                inner_x,
                text_top + math.floor(12 * sc),
                fit_text_px(ui, snap.detail_title, inner_w, dt_sz, 700, self.font_hdr),
                dt_sz,
                0.97, 0.98, 1.0, 1.0,
                700,
                self.font_hdr,
                false
            )
            draw_text_styled(
                ui,
                inner_x,
                text_top + math.floor(42 * sc),
                fit_text_px(ui, tostring(snap.detail_subtitle or ""), inner_w, ds_sz, 500, self.font_body),
                ds_sz,
                0.68, 0.74, 0.84, 0.92,
                500,
                self.font_body,
                false
            )
            draw_line(ui, inner_x, text_top + math.floor(68 * sc), inner_x + inner_w, text_top + math.floor(68 * sc), 1.0, 1.0, 1.0, 0.16, 1.0)

            local ry = text_top + math.floor(78 * sc)
            local lbl_sz = math.floor(13 * sc)
            local val_sz = math.floor(15 * sc)
            for _, row in ipairs(d_rows) do
                local lbl = tostring(row.label or "")
                local val = tostring(row.value or "")
                local vc = row.col or { 0.95, 0.97, 1.0 }
                draw_text_styled(ui, inner_x, ry + math.floor(2 * sc), lbl, lbl_sz, 0.70, 0.74, 0.82, 0.92, 600, self.font_body, false)
                local max_vw = inner_w * 0.62
                local fit_val = fit_text_px(ui, val, max_vw, val_sz, 600, self.font_body)
                local vw_txt = measure_px(ui, fit_val, val_sz, 600, self.font_body)
                draw_text_styled(ui, inner_x + inner_w - vw_txt, ry, fit_val, val_sz, vc[1], vc[2], vc[3], 0.98, 600, self.font_body, false)
                ry += row_h
            end

            if snap.detail_xp_ratio ~= nil then
                local bar_y = ry + math.floor(8 * sc)
                local bar_h = math.floor(7 * sc)
                draw_rect(ui, inner_x, bar_y, inner_w, bar_h, 1.0, 1.0, 1.0, 0.14, 3)
                draw_rect(ui, inner_x, bar_y, inner_w * math.clamp(snap.detail_xp_ratio, 0.0, 1.0), bar_h, 0.96, 0.80, 0.30, 0.98, 3)
            end
        end

        -- 8. Bottom-Right Action Keycap Hints
        local hints_list = safe_list(snap.hints)
        local hint_count = #hints_list
        if hint_count > 0 then
            local h_step = math.floor(34 * sc)
            local h_lbl_sz = math.floor(15 * sc)
            local h_key_sz = math.floor(13 * sc)
            local key_h = math.floor(24 * sc)
            local base_bottom = vh - math.floor(34 * sc)

            for hi = 1, hint_count do
                local h = hints_list[hi]
                local row_from_bottom = hint_count - hi
                local hy = base_bottom - row_from_bottom * h_step - key_h
                local key_txt = tostring(h.key or "")
                local lbl_txt = tostring(h.label or "")

                local ktw = measure_px(ui, key_txt, h_key_sz, 700, self.font_body)
                local kw = math.max(math.floor(28 * sc), ktw + math.floor(14 * sc))
                local kx = vw - right_margin - kw

                draw_rect(ui, kx, hy, kw, key_h, 0.95, 0.96, 0.99, 0.97, 4)
                draw_text_styled(ui, kx + (kw - ktw) * 0.5, hy + math.floor(4 * sc), key_txt, h_key_sz, 0.08, 0.10, 0.15, 1.0, 700, self.font_body, false)

                local ltw = measure_px(ui, lbl_txt, h_lbl_sz, 700, self.font_body)
                draw_text_styled(ui, kx - math.floor(10 * sc) - ltw, hy + math.floor(3 * sc), lbl_txt, h_lbl_sz, 0.97, 0.98, 1.0, 0.98, 700, self.font_body, true)
            end
        end
    end

    -- Registrar callback HUD una sola vez (devuelve inmediato si `not self.hud_open`)
    if type(vise) == "table" and type((vise :: any).ui) == "table" and type((vise :: any).ui.on_hud) == "function" then
        pcall((vise :: any).ui.on_hud, render_hud)
    end

    -- Restauración segura global si VISE emite `vise.mods.restore_all`
    if type(vise) == "table" and type((vise :: any).events) == "table" and type((vise :: any).events.on) == "function" then
        pcall((vise :: any).events.on, "vise.mods.restore_all", function()
            if self.hud_open or self.preview_cam ~= nil then
                self.close()
            end
        end)
    end

    -- ------------------------------------------------------------------------
    -- Ciclo `tick(dt)` y `unload()`
    -- ------------------------------------------------------------------------
    function self.tick(dt: number)
        self.hud_clock += dt
        if #self.pending_thumb_logs > 0 then
            for _, msg in ipairs(self.pending_thumb_logs) do
                vise.log(msg)
            end
            table.clear(self.pending_thumb_logs)
        end
        self.blips_sync_timer += dt
        if (not self.wh_blips_initial_done) or self.blips_sync_timer >= 3.0 then
            self.blips_sync_timer = 0.0
            self.sync_owned_blips()
        end

        if self.hud_open then
            disable_gameplay_controls()
            poll_dashboard_input(dt)
            tick_live_preview(dt)
            self.snap_refresh_timer += dt
            if self.snap_refresh_timer >= 0.45 then
                self.snap_refresh_timer = 0.0
                refresh_render_snap()
            end
        else
            if self.preview_cam ~= nil or self.preview_focus_active then
                teardown_preview(false)
            end
            if self.close_block_timer > 0.0 then
                self.close_block_timer -= dt
                disable_gameplay_controls()
            end
            tick_warehouse_interior(dt)
        end
    end

    function self.unload()
        self.unloaded = true
        self.hud_open = false
        if self.wh_prompt_owned then
            Hud.hide_context_prompt()
            self.wh_prompt_owned = false
        end
        abort_warehouse_teleport_safe()
        teardown_preview(false)
        self.clear_all_blips()
    end

    self.load_storage()
    return self
end

return Warehouses
