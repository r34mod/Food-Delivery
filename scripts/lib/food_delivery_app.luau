--!strict
-- ============================================================================
-- Food Delivery Mod — VICE EATS Phone App Module
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_app.luau
--
-- Architecture (VISE 1.1 / GTA VI 1.0.2.1 — BrowserMod + PhoneApp pattern):
--   - Native phone home tile: `vise.gameui.picture_rgba` +
--     `vise.gameui.phone.app_add("vice_eats", "Vice Eats", icon_key)` +
--     `app_poll(app_id)` + `app_remove(app_id)` on unload.
--   - Custom phone-screen HUD drawn via ONE `vise.ui.on_hud` callback reading
--     strictly a pure-Lua `render_snap` updated inside `tick(dt)` (ZERO native
--     calls in `on_hud`), clipped to `vise.gameui.phone.screen_rect()` with
--     fallback `{ x = 0.775, y = 0.445, w = 0.175, h = 0.485 }`.
--   - Home retention via `vise.gameui.phone.overlay_set(app_id, true/false)`.
--   - Full control blocking (22 nav/phone hashes + 10 combat/action/camera)
--     while open and across a 0.30 s close grace window (`block_until`,
--     extended while Back/B/RMB remain held).
--   - Clean sequential `phone_away` via `PAD::SET_CONTROL_VALUE_NEXT_FRAME`
--     (`INPUT_GAME_MENU_CANCEL` -> `INPUT_FRONTEND_CANCEL` -> `INPUT_PHONE`)
--     ONLY when accepting an offer or going online from the phone (NEVER
--     `CLEAR_PED_TASKS`). Pressing Back from Home cleanly returns to phone home.
-- ============================================================================

local WorldNav = require("world_nav")

local App = {}

local PHONE_SOUND_CUE = 0x175D347A
local APP_TILE_ID = "vice_eats"
local APP_TILE_LABEL = "Vice Eats"
local MOUNT_RETRY_SECONDS = 2.5
local OPEN_APP_COOLDOWN_S = 0.35
local CLOSE_GRACE_SECONDS = 0.30
local PHONE_AWAY_STEP_S = 0.10

-- Zona útil interior del cristal del móvil en mano en GTA VI (16:9),
-- respetando el bisel metálico derecho, la barra superior del reloj/temperatura y el borde inferior.
-- (Ajustable libremente si usas otra relación de aspecto o FOV.)
local PHONE_IN_HAND_RECT = {
    x = 0.342,
    y = 0.235,
    w = 0.172,
    h = 0.565,
}

-- Respaldo compacto abajo a la derecha ÚNICAMENTE para F11 / LB+DPAD_DOWN con el móvil guardado
local COMPACT_F11_RECT = {
    x = 0.775,
    y = 0.445,
    w = 0.175,
    h = 0.485,
}

-- Keyboard / Mouse virtual key codes
local VK_RBUTTON = 0x02
local VK_BACK = 0x08
local VK_RETURN = 0x0D
local VK_SPACE = 0x20
local VK_UP = 0x26
local VK_DOWN = 0x28
local VK_W = 0x57
local VK_S = 0x53

-- 22 GTA VI 1.0.2.1 navigation/phone control hashes + 10 combat/action/camera hashes
local BLOCK_CONTROL_HASHES: { number } = {
    -- Navigation & Phone (22 verified hashes)
    0x911CB09E, 0x0DC15ADD, 0x6319DB71,
    0x4403F97F, 0xB1DA5574, 0x05CA7C52,
    0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4,
    0x65F9EC5B, 0x82A9B758, 0xDEB34313,
    0x43DBF61F, 0x37933367, 0xC7B5340A,
    0x308588E6, 0x22A3B800, 0x156F7119,
    0xD596CFB0, 0x771D6E13, 0x7C0162C0,
    0x4CF871D0,
    -- Combat / Action / Camera (10 hashes)
    vise.joaat("INPUT_JUMP"),
    vise.joaat("INPUT_RELOAD"),
    vise.joaat("INPUT_ATTACK"),
    vise.joaat("INPUT_ATTACK2"),
    vise.joaat("INPUT_AIM"),
    vise.joaat("INPUT_COVER"),
    vise.joaat("INPUT_OPEN_WHEEL_MENU"),
    vise.joaat("INPUT_SELECT_WEAPON"),
    vise.joaat("INPUT_VEH_HANDBRAKE"),
    vise.joaat("INPUT_LOOK_BEHIND"),
}

-- Unbound gamepad read hashes (DualSense / Xbox fallback alongside vise.input.pad_is_down)
local PAD_HASH_UP = { 0x911CB09E, 0x0DC15ADD, 0x6319DB71 }
local PAD_HASH_DOWN = { 0x4403F97F, 0xB1DA5574, 0x05CA7C52 }
local PAD_HASH_ACCEPT = { 0x43DBF61F, 0x37933367, 0xC7B5340A }
local PAD_HASH_BACK = { 0x308588E6, 0x22A3B800, 0x156F7119 }

local PHONE_AWAY_ACTIONS: { number } = {
    vise.joaat("INPUT_GAME_MENU_CANCEL"),
    vise.joaat("INPUT_FRONTEND_CANCEL"),
    vise.joaat("INPUT_PHONE"),
}

export type AppOffer = {
    store: any,
    dest1: any,
    dest2: any?,
    item1: any,
    item2: any?,
    mod1: string?,
    mod2: string?,
    is_double: boolean,
    is_vip: boolean,
    env_pct: number,
    env_key: string,
    store_dist_km: number,
    route_dist_km: number,
    est_pay: number,
}

type UiRow = {
    kind: "info" | "action" | "toggle" | "danger",
    label: string,
    sub: string?,
    right: string?,
    value: boolean?,
    selectable: boolean,
    action: (() -> ())?,
}

-- ============================================================================
-- 1) Procedural 32x32 RGBA Icon for GTA VI's Native Phone Home Grid
-- ============================================================================
local function build_vice_eats_icon_rgba(): buffer
    local w, h = 32, 32
    local buf = buffer.create(w * h * 4)
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local off = (y * w + x) * 4
            local dx = math.max(0, math.max(6 - x, x - 25))
            local dy = math.max(0, math.max(6 - y, y - 25))
            local inside = (dx * dx + dy * dy) <= 36
            if not inside then
                buffer.writeu8(buf, off, 0)
                buffer.writeu8(buf, off + 1, 0)
                buffer.writeu8(buf, off + 2, 0)
                buffer.writeu8(buf, off + 3, 0)
            else
                local t = y / 31.0
                local r = math.floor(18 + t * 10)
                local g = math.floor(168 - t * 38)
                local b = math.floor(96 - t * 22)

                local is_handle = (y >= 7 and y <= 11) and (x == 12 or x == 13 or x == 18 or x == 19)
                    or (y >= 6 and y <= 7 and x >= 12 and x <= 19)
                local is_bag = (y >= 11 and y <= 24) and (x >= 9 and x <= 22)
                local is_stripe = is_bag and ((y == 16 or y == 17) or (y == 15 and x >= 14 and x <= 19) or (y == 18 and x >= 12 and x <= 17))

                if is_stripe then
                    r, g, b = 250, 198, 42
                elseif is_bag then
                    r, g, b = 244, 248, 245
                elseif is_handle then
                    r, g, b = 250, 204, 52
                end

                buffer.writeu8(buf, off, r)
                buffer.writeu8(buf, off + 1, g)
                buffer.writeu8(buf, off + 2, b)
                buffer.writeu8(buf, off + 3, 255)
            end
        end
    end
    return buf
end

local function reason_is_unavailable(why: any): boolean
    if type(why) ~= "string" then
        return false
    end
    local lo = string.lower(why)
    return string.find(lo, "unavailable", 1, true) ~= nil
        or string.find(lo, "not ready", 1, true) ~= nil
        or string.find(lo, "closed", 1, true) ~= nil
end

function App.play_phone_sound()
    if vise.native.available() and vise.native.resolve("VISE::_PHONE_PLAY_SOUND") ~= nil then
        pcall(vise.native.call, "VISE::_PHONE_PLAY_SOUND", "u32->b", PHONE_SOUND_CUE)
    end
end

-- ============================================================================
-- Pure-Lua HUD helpers (used ONLY inside `vise.ui.on_hud` — ZERO natives)
-- ============================================================================
local function finite(v: any): boolean
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function draw_grad(
    ui: any,
    x: number, y: number, w: number, h: number,
    r0: number, g0: number, b0: number, a0: number,
    r1: number, g1: number, b1: number, a1: number,
    vertical: boolean
)
    if w <= 0 or h <= 0 then
        return
    end
    if type(ui.draw_rect_gradient) == "function" then
        local ok, drawn = pcall(ui.draw_rect_gradient, x, y, w, h, r0, g0, b0, a0, r1, g1, b1, a1, if vertical then 1 else 0)
        if ok and drawn ~= false then
            return
        end
    end
    if type(ui.draw_rect) ~= "function" then
        return
    end
    local bands = 4
    local span = if vertical then h else w
    local step = span / bands
    for i = 0, bands - 1 do
        local t = i / (bands - 1)
        local r = r0 + (r1 - r0) * t
        local g = g0 + (g1 - g0) * t
        local b = b0 + (b1 - b0) * t
        local a = a0 + (a1 - a0) * t
        if vertical then
            ui.draw_rect(x, y + i * step, w, step + 0.6, r, g, b, a, 0)
        else
            ui.draw_rect(x + i * step, y, step + 0.6, h, r, g, b, a, 0)
        end
    end
end

local function measure_px(ui: any, text: string, size: number, weight: number): number
    if type(ui.measure_text_px) == "function" then
        local ok, w = pcall(ui.measure_text_px, text, size, weight)
        if ok and finite(w) and w > 0 then
            return w
        end
    end
    if type(ui.measure_text) == "function" then
        local ok, w = pcall(ui.measure_text, text)
        if ok and finite(w) and w > 0 then
            return w
        end
    end
    return #text * size * 0.50
end

local function paint_text(ui: any, x: number, y: number, text: string, size: number, r: number, g: number, b: number, a: number, weight: number)
    if type(ui.draw_text_px) == "function" then
        local ok, drawn = pcall(ui.draw_text_px, x, y, text, size, r, g, b, a, weight, 0)
        if ok and drawn ~= false then
            return
        end
    end
    if type(ui.draw_text) == "function" then
        ui.draw_text(x, y, text, r, g, b, a)
    end
end

local function fit_text(ui: any, text: string, max_w: number, size: number, weight: number): string
    if max_w <= 12 then
        return ""
    end
    if measure_px(ui, text, size, weight) <= max_w or #text <= 4 then
        return text
    end
    local cut = text
    while #cut > 4 do
        cut = string.sub(cut, 1, #cut - 1)
        if measure_px(ui, cut .. "...", size, weight) <= max_w then
            return cut .. "..."
        end
    end
    return cut .. "..."
end

-- ============================================================================
-- 2) Runtime Instance (Phone HUD UI + BrowserMod Lifecycle + Delivery Logic)
-- ============================================================================
function App.create(deps: any)
    local CFG = deps.CFG
    local L10n = deps.L10n
    local Data = deps.Data
    local State = deps.State
    local Hud = deps.Hud
    local Entity = deps.Entity
    local Uniform = deps.Uniform
    local Prog = deps.Prog
    local Blips = deps.Blips
    local Job = deps.Job
    local T = deps.T
    local get_job = deps.get_job

    local self: any = {
        mode = "option_b_hud", -- upgraded to "option_a_native_phone" when native tile mounts
        phone_app_id = nil :: number?,
        phone_icon_key = nil :: string?,
        phone_mount_state = "pending", -- "pending" | "ready" | "fallback"
        phone_mount_timer = 0.0,
        phone_status_logged = false,
        phone_overlay_on = false,
        opened_from_phone = false,
        saw_phone_open = false,

        -- Timers & BrowserMod grace/dismissal state
        clock = 0.0,
        open_cooldown = 0.0,
        block_until = 0.0,
        wait_accept_release = false,
        phone_away = {
            active = false,
            step = 1,
            timer = 0.0,
        },

        -- Navigation & screen state
        current_screen = nil :: string?, -- nil | "home" | "board" | "active" | "stats" | "settings"
        rows = {} :: { UiRow },
        selected = 1,
        scroll = 0,
        snap_refresh_timer = 0.0,
        offers = {} :: { AppOffer },
        unloaded = false,

        -- Edge-triggered input states
        prev_pad_combo = false,
        prev_accept = false,
        prev_back = false,
        nav_dir = 0,
        nav_repeat_timer = 0.0,

        -- Pure-Lua render snapshot read ONLY by `vise.ui.on_hud` (ZERO natives)
        render_snap = {
            visible = false,
            in_hand = false,
            screen = "",
            title = "VICE EATS",
            subtitle = "",
            online = false,
            status_text = "",
            rect_nx = COMPACT_F11_RECT.x,
            rect_ny = COMPACT_F11_RECT.y,
            rect_nw = COMPACT_F11_RECT.w,
            rect_nh = COMPACT_F11_RECT.h,
            rows = {} :: { any },
            selected = 1,
            scroll = 0,
            footer_hint = "ENTER / A  ·  BKSP / B",
        },
        last_rect_diag_key = "",
        last_overlay_ok = false,
    }

    local function get_active_job(): any
        return get_job()
    end

    local function get_job_state(): string
        local j = get_active_job()
        if j == nil or not j:is_running() then
            return "IDLE"
        end
        return tostring(j:current_state() or "running")
    end

    -- ------------------------------------------------------------------------
    -- Native Phone State Detection (`is_phone_out` + camera detection)
    -- ------------------------------------------------------------------------
    local function get_mobile_phone_state(): number?
        if not vise.native.available() or vise.native.resolve("MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED") == nil then
            return nil
        end
        local ped = Entity.get_player_ped()
        if ped == nil then
            return nil
        end
        local ok, st = pcall(vise.native.call, "MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED", "h->i32", ped)
        if ok and type(st) == "number" then
            return st
        end
        return nil
    end

    local function is_bridge_phone_open(): boolean
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        if type(g) == "table" and type(g.phone) == "table" and type(g.phone.is_open) == "function" then
            local ok_o, is_o = pcall(g.phone.is_open)
            return ok_o and is_o == true
        end
        return false
    end

    -- Devuelve `(phone_out, in_camera_mode)`
    local function is_phone_out(): (boolean, boolean)
        local pstate = get_mobile_phone_state()
        if pstate == 13 or pstate == 14 then
            return false, true
        end
        if is_bridge_phone_open() then
            return true, false
        end
        if pstate ~= nil and pstate ~= -1 and pstate ~= 5 then
            return true, false
        end
        return false, false
    end

    local function get_viewport_dims(): (number, number)
        local ui: any = if type(vise) == "table" then (vise :: any).ui else nil
        if type(ui) == "table" and type(ui.viewport_size) == "function" then
            local ok, vw, vh = pcall(ui.viewport_size)
            if ok and finite(vw) and finite(vh) and vw >= 320 and vh >= 240 then
                return vw, vh
            end
        end
        return 1920, 1080
    end

    -- Lee `vise.gameui.phone.screen_rect()` soportando:
    --   1) 4 números (x, y, w, h) normalizados 0..1 o en píxeles
    --   2) tabla { x, y, w, h }
    --   3) tabla { left, top, right, bottom }
    -- Si `phone_out == true` y `screen_rect()` no está disponible o devuelve el stub por defecto
    -- de esquina inferior derecha (0.775, 0.445), usa `PHONE_IN_HAND_RECT` centrado sobre el móvil real.
    local function resolve_phone_rect(phone_out: boolean): (number, number, number, number, boolean)
        local vw, vh = get_viewport_dims()
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        local raw_type = "unavailable"
        local raw_desc = "nil"
        local units = "none"
        local parsed_x: number? = nil
        local parsed_y: number? = nil
        local parsed_w: number? = nil
        local parsed_h: number? = nil

        if type(g) == "table" and type(g.phone) == "table" and type(g.phone.screen_rect) == "function" then
            local ok, a, b, c, d = pcall(g.phone.screen_rect)
            raw_type = if ok then type(a) else ("err:" .. tostring(a))
            if ok and type(a) == "table" then
                local tbl: any = a
                local tx: number?, ty: number?, tw: number?, th: number? = nil, nil, nil, nil
                if finite(tbl.x) and finite(tbl.y) and finite(tbl.w) and finite(tbl.h) then
                    tx, ty, tw, th = tbl.x, tbl.y, tbl.w, tbl.h
                elseif finite(tbl.left) and finite(tbl.top) and finite(tbl.right) and finite(tbl.bottom) then
                    tx, ty = tbl.left, tbl.top
                    tw, th = tbl.right - tbl.left, tbl.bottom - tbl.top
                elseif finite(tbl[1]) and finite(tbl[2]) and finite(tbl[3]) and finite(tbl[4]) then
                    tx, ty, tw, th = tbl[1], tbl[2], tbl[3], tbl[4]
                end
                if tx ~= nil and ty ~= nil and tw ~= nil and th ~= nil then
                    raw_desc = string.format("tbl(%.3f, %.3f, %.3f, %.3f)", tx, ty, tw, th)
                    parsed_x, parsed_y, parsed_w, parsed_h = tx, ty, tw, th
                else
                    raw_desc = "tbl(empty/unknown_keys)"
                end
            elseif ok and finite(a) and finite(b) and finite(c) and finite(d) then
                raw_desc = string.format("%.3f, %.3f, %.3f, %.3f", a, b, c, d)
                parsed_x, parsed_y, parsed_w, parsed_h = a, b, c, d
            elseif ok then
                raw_desc = string.format("%s, %s, %s, %s", tostring(a), tostring(b), tostring(c), tostring(d))
            end
        end

        -- Normalizar a 0..1 si viniera en píxeles de pantalla
        if parsed_x ~= nil and parsed_y ~= nil and parsed_w ~= nil and parsed_h ~= nil then
            if parsed_w > 1.5 or parsed_h > 1.5 or parsed_x > 1.5 or parsed_y > 1.5 then
                units = "pixels"
                parsed_x /= vw
                parsed_y /= vh
                parsed_w /= vw
                parsed_h /= vh
            else
                units = "norm_0_1"
            end
        end

        local fx: number, fy: number, fw: number, fh: number = COMPACT_F11_RECT.x, COMPACT_F11_RECT.y, COMPACT_F11_RECT.w, COMPACT_F11_RECT.h
        local src = "compact_f11"
        local in_hand = phone_out

        if phone_out then
            -- Detectar el stub sin calibrar de esquina inferior derecha de VISE (0.775, 0.445, 0.175, 0.485)
            local is_uncalibrated_corner_stub = parsed_x ~= nil and parsed_y ~= nil and parsed_w ~= nil and parsed_h ~= nil
                and math.abs((parsed_x :: number) - 0.775) < 0.015
                and math.abs((parsed_y :: number) - 0.445) < 0.015
                and math.abs((parsed_w :: number) - 0.175) < 0.020

            if parsed_x ~= nil and parsed_y ~= nil and parsed_w ~= nil and parsed_h ~= nil
                and (parsed_w :: number) > 0.05 and (parsed_h :: number) > 0.05
                and not is_uncalibrated_corner_stub
            then
                -- Margen interior para respetar el bisel metálico y la barra superior del reloj/temperatura
                local inset_x = (parsed_w :: number) * 0.055
                local inset_top = (parsed_h :: number) * 0.130
                local inset_bot = (parsed_h :: number) * 0.055
                fx = (parsed_x :: number) + inset_x
                fy = (parsed_y :: number) + inset_top
                fw = math.max(0.08, (parsed_w :: number) - inset_x * 2.0)
                fh = math.max(0.12, (parsed_h :: number) - inset_top - inset_bot)
                src = "screen_rect"
            else
                fx, fy, fw, fh = PHONE_IN_HAND_RECT.x, PHONE_IN_HAND_RECT.y, PHONE_IN_HAND_RECT.w, PHONE_IN_HAND_RECT.h
                src = if is_uncalibrated_corner_stub then "in_hand_override_default_corner" else "in_hand_fallback"
            end
        else
            fx, fy, fw, fh = COMPACT_F11_RECT.x, COMPACT_F11_RECT.y, COMPACT_F11_RECT.w, COMPACT_F11_RECT.h
            src = "compact_f11"
        end

        -- Clamp seguro dentro del viewport
        fx = math.clamp(fx, 0.01, 0.90)
        fy = math.clamp(fy, 0.01, 0.90)
        fw = math.clamp(fw, 0.10, 0.98 - fx)
        fh = math.clamp(fh, 0.18, 0.98 - fy)

        local diag_key = string.format("%s|%s|%s|%s|%s", tostring(phone_out), tostring(is_bridge_phone_open()), raw_type, raw_desc, src)
        if diag_key ~= self.last_rect_diag_key then
            self.last_rect_diag_key = diag_key
            vise.log(string.format(
                "[food_delivery] Vice Eats screen_rect diag: phone.is_open=%s phone_out=%s | raw=(%s) [%s/%s] | viewport=%dx%d | final_norm=(%.3f, %.3f, %.3f, %.3f) final_px=(%d, %d, %d, %d) src=%s | overlay_set_ok=%s",
                tostring(is_bridge_phone_open()),
                tostring(phone_out),
                raw_desc,
                raw_type,
                units,
                math.floor(vw),
                math.floor(vh),
                fx, fy, fw, fh,
                math.floor(fx * vw + 0.5),
                math.floor(fy * vh + 0.5),
                math.floor(fw * vw + 0.5),
                math.floor(fh * vh + 0.5),
                src,
                tostring(self.last_overlay_ok)
            ))
        end

        return fx, fy, fw, fh, in_hand
    end

    local function sync_phone_overlay(active: boolean)
        if active == self.phone_overlay_on then
            return
        end
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        local token = self.phone_app_id
        if token ~= nil and type(g) == "table" and type(g.phone) == "table" and type(g.phone.overlay_set) == "function" then
            if active then
                local ok = pcall(g.phone.overlay_set, token, true, APP_TILE_LABEL)
                self.last_overlay_ok = ok == true
            else
                pcall(g.phone.overlay_set, token, false)
            end
        end
        self.phone_overlay_on = active
    end

    -- ------------------------------------------------------------------------
    -- Option A: Native GTA VI Phone Home-Screen Tile lifecycle
    -- ------------------------------------------------------------------------
    local function try_mount_native_phone_tile(dt: number)
        if self.phone_mount_state ~= "pending" then
            return
        end
        self.phone_mount_timer -= dt
        if self.phone_mount_timer > 0.0 then
            return
        end
        self.phone_mount_timer = MOUNT_RETRY_SECONDS

        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        if type(g) ~= "table" or type(g.phone) ~= "table" or type(g.phone.app_add) ~= "function" then
            self.phone_mount_state = "fallback"
            self.mode = "option_b_hud"
            if not self.phone_status_logged then
                self.phone_status_logged = true
                vise.log("[food_delivery] Vice Eats: puente móvil nativo no presente -> HUD en pantalla (F11).")
            end
            return
        end

        local ok_av, avail = pcall(g.available)
        if not (ok_av and avail == true) then
            return
        end

        local icon_key = self.phone_icon_key
        if icon_key == nil and type(g.picture_rgba) == "function" then
            local ok_p, pic, why = pcall(g.picture_rgba, "vice_eats_icon", 32, 32, build_vice_eats_icon_rgba())
            if ok_p and type(pic) == "string" and #pic > 0 then
                icon_key = pic
                self.phone_icon_key = pic
            elseif ok_p and not reason_is_unavailable(why) then
                self.phone_mount_state = "fallback"
                self.mode = "option_b_hud"
                if not self.phone_status_logged then
                    self.phone_status_logged = true
                    vise.log("[food_delivery] Vice Eats: picture_rgba rechazado (" .. tostring(why) .. ") -> HUD respaldo (F11).")
                end
                return
            else
                return
            end
        end

        if icon_key == nil then
            return
        end

        local ok_add, id, why = pcall(g.phone.app_add, APP_TILE_ID, APP_TILE_LABEL, icon_key)
        if ok_add and type(id) == "number" and id > 0 then
            self.phone_app_id = id
            self.phone_mount_state = "ready"
            self.mode = "option_a_native_phone"
            if not self.phone_status_logged then
                self.phone_status_logged = true
                vise.log(string.format(
                    "[food_delivery] Vice Eats: icono nativo registrado en móvil GTA VI (app_id=%d, HUD pantalla móvil + atajo F11).",
                    id
                ))
            end
            return
        end
        if ok_add and reason_is_unavailable(why) then
            return
        end

        self.phone_mount_state = "fallback"
        self.mode = "option_b_hud"
        if not self.phone_status_logged then
            self.phone_status_logged = true
            vise.log("[food_delivery] Vice Eats: app_add rechazado (" .. tostring(why) .. ") -> HUD respaldo (F11).")
        end
    end

    local function matches_our_tile(val: any): boolean
        if val == nil or val == false then
            return false
        end
        if val == self.phone_app_id or val == APP_TILE_ID or val == APP_TILE_LABEL then
            return true
        end
        if type(val) == "string" then
            local lo = string.lower(val)
            return lo == APP_TILE_ID or lo == "vice eats"
        end
        if type(val) == "table" then
            local t: any = val
            return matches_our_tile(t.id) or matches_our_tile(t.name) or matches_our_tile(t.label)
        end
        return false
    end

    -- ------------------------------------------------------------------------
    -- BrowserMod Input & Control Lock Helpers
    -- ------------------------------------------------------------------------
    local function disable_phone_and_gameplay_controls()
        if not vise.native.available() or vise.native.resolve("PAD::DISABLE_CONTROL_ACTION") == nil then
            return
        end
        for _, h in ipairs(BLOCK_CONTROL_HASHES) do
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, h, false)
        end
    end

    local function is_vk_down(vk: number): boolean
        local inp: any = if type(vise) == "table" then (vise :: any).input else nil
        if type(inp) ~= "table" or type(inp.is_key_down) ~= "function" then
            return false
        end
        local ok, down = pcall(inp.is_key_down, vk)
        if ok and down == true then
            State.last_input_device = "kb"
            return true
        end
        return false
    end

    local function is_pad_down(raw_btn: string, hashes: { number }): boolean
        local inp: any = if type(vise) == "table" then (vise :: any).input else nil
        if type(inp) == "table" and type(inp.pad_is_down) == "function" then
            local ok_r, dr = pcall(inp.pad_is_down, raw_btn)
            if ok_r and dr == true then
                State.last_input_device = "pad"
                return true
            end
        end
        if vise.native.available() and vise.native.resolve("PAD::GET_CONTROL_UNBOUND_NORMAL") ~= nil then
            for _, h in ipairs(hashes) do
                local ok_u, v = pcall(vise.native.call, "PAD::GET_CONTROL_UNBOUND_NORMAL", "i32,u32->f32", 0, h)
                if ok_u and type(v) == "number" and v > 0.5 then
                    State.last_input_device = "pad"
                    return true
                end
            end
        end
        return false
    end

    local function is_accept_down(): boolean
        return is_vk_down(VK_RETURN) or is_vk_down(VK_SPACE) or is_pad_down("A", PAD_HASH_ACCEPT)
    end

    local function is_back_down(): boolean
        return is_vk_down(VK_BACK) or is_vk_down(VK_RBUTTON) or is_pad_down("B", PAD_HASH_BACK)
    end

    local function is_up_down(): boolean
        return is_vk_down(VK_UP) or is_vk_down(VK_W) or is_pad_down("DPAD_UP", PAD_HASH_UP)
    end

    local function is_down_down(): boolean
        return is_vk_down(VK_DOWN) or is_vk_down(VK_S) or is_pad_down("DPAD_DOWN", PAD_HASH_DOWN)
    end

    local function start_phone_away()
        if not self.opened_from_phone then
            return
        end
        local phone_open = is_phone_out()
        if not phone_open then
            return
        end
        self.phone_away.active = true
        self.phone_away.step = 1
        self.phone_away.timer = 0.0
    end

    local function tick_phone_away(dt: number)
        if not self.phone_away.active then
            return
        end
        if self.clock < self.block_until then
            return
        end
        local phone_open = is_phone_out()
        if not phone_open then
            self.phone_away.active = false
            return
        end
        if self.phone_away.step > #PHONE_AWAY_ACTIONS then
            self.phone_away.active = false
            return
        end

        local action_hash = PHONE_AWAY_ACTIONS[self.phone_away.step]
        if vise.native.available() and vise.native.resolve("PAD::SET_CONTROL_VALUE_NEXT_FRAME") ~= nil then
            for pad_no = 0, 2 do
                pcall(vise.native.call, "PAD::SET_CONTROL_VALUE_NEXT_FRAME", "i32,u32,f32->b", pad_no, action_hash, 1.0)
            end
        end

        self.phone_away.timer += dt
        if self.phone_away.timer >= PHONE_AWAY_STEP_S then
            self.phone_away.timer = 0.0
            self.phone_away.step += 1
        end
    end

    -- ------------------------------------------------------------------------
    -- Logic Layer: Generate 3 Real Nearby Offers
    -- ------------------------------------------------------------------------
    function self.generate_offers(): { AppOffer }
        local ok_p, px, py = WorldNav.player_coords()
        if not ok_p then
            px, py = 0.0, 0.0
        end

        local ranked: { { pt: any, d: number } } = {}
        for _, pt in ipairs(Data.PICKUP_POINTS) do
            table.insert(ranked, { pt = pt, d = WorldNav.dist2d(px, py, pt.x, pt.y) })
        end
        table.sort(ranked, function(a, b)
            return a.d < b.d
        end)

        local pool_n = math.min(#ranked, 10)
        local chosen_stores: { any } = {}
        local used_ids: { [string]: boolean } = {}
        if pool_n > 0 then
            table.insert(chosen_stores, ranked[1])
            used_ids[ranked[1].pt.id] = true
            local tries = 0
            while #chosen_stores < 3 and #chosen_stores < pool_n and tries < 24 do
                tries += 1
                local pick = ranked[math.random(1, pool_n)]
                if not used_ids[pick.pt.id] then
                    used_ids[pick.pt.id] = true
                    table.insert(chosen_stores, pick)
                end
            end
        end

        local cur_rank = Prog.get_current_rank()
        local env_snap = State.world_mod.poll_environment(CFG)
        local built: { AppOffer } = {}

        for _, entry in ipairs(chosen_stores) do
            local store = entry.pt
            local item1 = Prog.pick_random_order(store.kind, cur_rank)
            local is_vip_order = CFG.ENABLE_PROGRESSION and item1.vip_only == true
            local dest1 = Prog.pick_delivery_destination(store.x, store.y, store.id, cur_rank, is_vip_order)
            local is_vip = is_vip_order or (CFG.ENABLE_PROGRESSION and dest1.vip_only == true)

            local is_double = false
            local dest2: any = nil
            local item2: any = nil
            local leg2 = 0.0
            if CFG.ENABLE_DOUBLE_DELIVERIES and CFG.ENABLE_PROGRESSION then
                local dbl_chance = if cur_rank.id == "vip"
                    then CFG.DOUBLE_CHANCE_VIP
                    elseif cur_rank.id == "express" then CFG.DOUBLE_CHANCE_EXPRESS
                    else 0.0
                if dbl_chance > 0.0 and math.random() <= dbl_chance then
                    dest2, leg2 = State.world_mod.pick_second_stop(
                        dest1,
                        store.id,
                        Data.DROP_OFF_POINTS,
                        Data.PICKUP_POINTS,
                        Prog.is_recent_delivery_id,
                        CFG
                    )
                    if dest2 ~= nil then
                        is_double = true
                        item2 = Prog.pick_random_order(store.kind, cur_rank)
                    end
                end
            end

            local leg1 = WorldNav.dist2d(store.x, store.y, dest1.x, dest1.y)
            local raw1 = CFG.BASE_PAY_MIN + math.floor((leg1 / 100.0) * CFG.PAY_PER_100M)
            local bp1 = if CFG.ENABLE_PROGRESSION then math.floor(raw1 * cur_rank.basePayMult + 0.5) + (item1.extra_pay or 0) else raw1
            local est = bp1
            if is_double and item2 ~= nil then
                local raw2 = CFG.BASE_PAY_MIN + math.floor((leg2 / 100.0) * CFG.PAY_PER_100M)
                local bp2 = if CFG.ENABLE_PROGRESSION then math.floor(raw2 * cur_rank.basePayMult + 0.5) + (item2.extra_pay or 0) else raw2
                est = math.floor((bp1 + bp2) * (1.0 + CFG.DOUBLE_ROUTE_BONUS_PCT) + 0.5)
            end
            if CFG.ENABLE_ENV_BONUS and env_snap.bonus_pct > 0.0 then
                est = math.floor(est * (1.0 + env_snap.bonus_pct) + 0.5)
            end

            local mod1 = State.world_mod.roll_order_modifier(CFG, item1, is_double)
            local mod2 = if is_double and mod1 == nil and item2 ~= nil
                then State.world_mod.roll_order_modifier(CFG, item2, true)
                else nil

            table.insert(built, {
                store = store,
                dest1 = dest1,
                dest2 = dest2,
                item1 = item1,
                item2 = item2,
                mod1 = mod1,
                mod2 = mod2,
                is_double = is_double,
                is_vip = is_vip,
                env_pct = env_snap.bonus_pct,
                env_key = env_snap.bonus_key,
                store_dist_km = entry.d / 1000.0,
                route_dist_km = (leg1 + leg2) / 1000.0,
                est_pay = est,
            })
        end

        self.offers = built
        return built
    end

    local function format_offer_tags(offer: AppOffer): string
        local tags: { string } = {}
        if offer.is_double then
            table.insert(tags, T("app_tag_double"))
        end
        if offer.is_vip then
            table.insert(tags, T("hud_badge_vip"))
        end
        local m = offer.mod1 or offer.mod2
        if m == "silent" then
            table.insert(tags, T("hud_badge_silent"))
        elseif m == "urgent" then
            table.insert(tags, T("hud_badge_urgent"))
        elseif m == "curbside" then
            table.insert(tags, T("hud_badge_curbside"))
        end
        local env_b = State.world_mod.format_env_badge(T, offer.env_key, offer.env_pct)
        if type(env_b) == "string" and #env_b > 0 then
            table.insert(tags, env_b)
        end
        return table.concat(tags, " · ")
    end

    -- ------------------------------------------------------------------------
    -- Logic Layer: Actions (Accept Offer, Go Online/Offline, Cancel, GPS, Van)
    -- ------------------------------------------------------------------------
    function self.accept_offer(offer: AppOffer)
        local j = get_active_job()
        if j == nil then
            return
        end
        local st = get_job_state()
        if st ~= "IDLE" and st ~= "go_to_next_pickup" then
            return
        end

        App.play_phone_sound()
        State.pending_app_offer = offer
        State.pending_pickup_point = offer.store

        local ok_p, px, py = WorldNav.player_coords()
        local dist_store = if ok_p then WorldNav.dist2d(px, py, offer.store.x, offer.store.y) else 999.0
        local at_store = dist_store <= (CFG.PICKUP_RADIUS_M + 3.0)

        if st == "IDLE" then
            State.shift_deliveries = 0
            State.shift_earnings = 0
            State.shift_fresh_from_idle = true
            Uniform.begin_shift_work_uniform()
            if at_store then
                j:start("PICKUP_PACKAGE")
            else
                j:start("go_to_next_pickup")
            end
        elseif st == "go_to_next_pickup" then
            if at_store then
                j:transition("PICKUP_PACKAGE")
            else
                local ctx = if type(j.context) == "function" then j:context() else nil
                if ctx ~= nil then
                    ctx.data.next_pickup_point = offer.store
                    ctx.data.next_pickup_elapsed = 0.0
                    ctx.data.next_pickup_toast_shown = true
                    Blips.set_next_pickup_blip(offer.store)
                    Hud.update_state_objective(ctx, "go_to_next_pickup")
                else
                    j:transition("go_to_next_pickup")
                end
            end
        end

        Hud.show_native_toast(
            T("app_title"),
            T("app_toast_offer_accepted", offer.store.name, offer.store_dist_km),
            4.5
        )
        vise.log(string.format(
            "[food_delivery] Vice Eats oferta aceptada: '%s' (%.2f km, ~$%d, double=%s, vip=%s)",
            offer.store.name,
            offer.store_dist_km,
            offer.est_pay,
            tostring(offer.is_double),
            tostring(offer.is_vip)
        ))
    end

    function self.go_online()
        if get_job_state() ~= "IDLE" then
            return
        end
        local offers = if #self.offers > 0 then self.offers else self.generate_offers()
        if #offers > 0 then
            self.accept_offer(offers[1])
            return
        end
        local ok_p, px, py = WorldNav.player_coords()
        if not ok_p then
            return
        end
        local near_pt = Prog.find_nearest_pickup(px, py)
        if near_pt == nil then
            return
        end
        App.play_phone_sound()
        State.pending_app_offer = nil
        State.pending_pickup_point = near_pt
        State.shift_deliveries = 0
        State.shift_earnings = 0
        State.shift_fresh_from_idle = true
        Uniform.begin_shift_work_uniform()
        local d = WorldNav.dist2d(px, py, near_pt.x, near_pt.y)
        local j = get_active_job()
        if d <= (CFG.PICKUP_RADIUS_M + 3.0) then
            j:start("PICKUP_PACKAGE")
        else
            j:start("go_to_next_pickup")
        end
    end

    function self.go_offline()
        local j = get_active_job()
        if j ~= nil and get_job_state() == "go_to_next_pickup" then
            App.play_phone_sound()
            State.pending_app_offer = nil
            j:complete({ ended_cleanly = true })
        end
    end

    function self.cancel_active_order()
        local j = get_active_job()
        if j ~= nil and j:is_running() then
            App.play_phone_sound()
            State.pending_app_offer = nil
            j:abort("app_cancel")
        end
    end

    function self.remark_gps()
        local st = get_job_state()
        if st == "go_to_next_pickup" then
            local j = get_active_job()
            local ctx = if j ~= nil and type(j.context) == "function" then j:context() else nil
            if ctx ~= nil and ctx.data.next_pickup_point ~= nil then
                Blips.set_next_pickup_blip(ctx.data.next_pickup_point)
                App.play_phone_sound()
                Hud.show_native_toast(T("app_title"), T("app_toast_gps_remarked"), 3.0)
            end
        elseif State.active_dest_ref ~= nil then
            Blips.set_delivery_blip(State.active_dest_ref)
            App.play_phone_sound()
            Hud.show_native_toast(T("app_title"), T("app_toast_gps_remarked"), 3.0)
        end
    end

    function self.request_van_replacement()
        if not CFG.ENABLE_WORK_VEHICLE then
            return
        end
        local ped = Entity.get_player_ped()
        if ped == nil or Entity.is_player_in_any_vehicle(ped) then
            Hud.show_native_toast(T("app_title"), T("app_toast_van_on_foot_only"), 3.5)
            return
        end
        App.play_phone_sound()
        Job.force_spawn_work_vehicle_here()
    end

    local function refresh_live_objective()
        local j = get_active_job()
        if j ~= nil and j:is_running() then
            local st_name = j:current_state()
            local ctx = if type(j.context) == "function" then j:context() else nil
            if type(st_name) == "string" and ctx ~= nil then
                Hud.objective_last_text = ""
                Hud.update_state_objective(ctx, st_name)
            end
        end
    end

    function self.toggle_gameplay_mode()
        CFG.GAMEPLAY_MODE = if CFG.GAMEPLAY_MODE == "chill" then "realistic" else "chill"
        App.play_phone_sound()
        Hud.show_native_toast(
            T("toast_mode_switched_title"),
            T(if CFG.GAMEPLAY_MODE == "chill" then "toast_mode_chill_body" else "toast_mode_realistic_body"),
            3.5
        )
        refresh_live_objective()
    end

    function self.toggle_cfg_bool(key: string)
        if key == "ENABLE_CARGO_DAMAGE" or key == "ENABLE_DELIVERY_TIMER" then
            local is_active = if key == "ENABLE_CARGO_DAMAGE" then CFG.is_cargo_damage_active() else CFG.is_timer_active()
            if not is_active and CFG.GAMEPLAY_MODE == "chill" then
                CFG.GAMEPLAY_MODE = "realistic"
                CFG[key] = true
            else
                CFG[key] = not is_active
            end
        else
            CFG[key] = not (CFG[key] == true)
        end
        App.play_phone_sound()
        vise.log(string.format("[food_delivery] Vice Eats Ajuste cambiado: CFG.%s = %s (mode=%s)", key, tostring(CFG[key]), tostring(CFG.GAMEPLAY_MODE)))
        if key == "ENABLE_CARGO_DAMAGE" or key == "ENABLE_DELIVERY_TIMER" then
            refresh_live_objective()
        end
    end

    -- ------------------------------------------------------------------------
    -- Screen Builder & Pure-Lua Render Snapshot (`home`, `board`, `active`, `stats`, `settings`)
    -- ------------------------------------------------------------------------
    local function find_first_selectable(rows: { UiRow }): number
        for i, r in ipairs(rows) do
            if r.selectable then
                return i
            end
        end
        return 1
    end

    local function sync_render_snap()
        local snap = self.render_snap
        if self.current_screen == nil then
            snap.visible = false
            snap.rows = {}
            return
        end

        local phone_out = is_phone_out()
        local rx, ry, rw, rh, in_hand = resolve_phone_rect(phone_out or self.opened_from_phone)
        local st = get_job_state()
        local is_idle = st == "IDLE"
        local mode_lbl = T(if CFG.GAMEPLAY_MODE == "chill" then "mode_chill_name" else "mode_realistic_name")
        local status_str = if is_idle then T("app_status_offline") else T("app_status_online")
        local is_pad = State.last_input_device == "pad"

        snap.visible = true
        snap.in_hand = in_hand
        snap.screen = self.current_screen
        snap.online = not is_idle
        snap.status_text = status_str
        snap.rect_nx, snap.rect_ny, snap.rect_nw, snap.rect_nh = rx, ry, rw, rh

        if self.current_screen == "home" then
            snap.title = T("app_title")
            snap.subtitle = string.format("%s · %s", status_str, mode_lbl)
        elseif self.current_screen == "board" then
            snap.title = T("app_btn_job_board")
            snap.subtitle = T("app_title")
        elseif self.current_screen == "active" then
            snap.title = T("app_btn_active_order")
            snap.subtitle = status_str
        elseif self.current_screen == "stats" then
            snap.title = T("app_btn_stats")
            snap.subtitle = L10n.get_rank_name(Prog.get_current_rank())
        else
            snap.title = T("app_btn_settings")
            snap.subtitle = mode_lbl
        end

        local pure_rows: { any } = {}
        for _, r in ipairs(self.rows) do
            table.insert(pure_rows, {
                kind = r.kind,
                label = r.label,
                sub = r.sub,
                right = r.right,
                value = r.value,
                selectable = r.selectable,
            })
        end
        snap.rows = pure_rows
        snap.selected = self.selected
        snap.scroll = self.scroll
        snap.footer_hint = if is_pad then "A Select  ·  B Back" else "ENTER Select  ·  BKSP Back"
    end

    local function close_internal(dismiss_phone: boolean)
        local was_from_phone = self.opened_from_phone
        local was_open = self.current_screen ~= nil
        self.current_screen = nil
        self.rows = {}
        self.selected = 1
        self.scroll = 0
        self.wait_accept_release = false
        self.nav_dir = 0
        self.nav_repeat_timer = 0.0
        Hud.stats_panel_open = false
        Hud.stats_close_guard_pad = true
        sync_phone_overlay(false)
        sync_render_snap()

        if was_open then
            self.block_until = math.max(self.block_until, self.clock + (if dismiss_phone then 0.10 else CLOSE_GRACE_SECONDS))
            if dismiss_phone and was_from_phone then
                start_phone_away()
            end
        end
        self.opened_from_phone = false
        self.saw_phone_open = false
    end

    function self.close()
        close_internal(false)
    end

    function self.build_screen(screen_name: string, keep_selection: boolean?)
        self.current_screen = screen_name
        local st = get_job_state()
        local is_idle = st == "IDLE"
        local is_between = st == "go_to_next_pickup"
        local is_delivering = (not is_idle) and (not is_between)

        local rows: { UiRow } = {}
        local function add_info(label: string, sub: string?, right: string?)
            table.insert(rows, {
                kind = "info",
                label = label,
                sub = sub,
                right = right,
                selectable = false,
            })
        end
        local function add_action(label: string, sub: string?, right: string?, fn: () -> (), is_danger: boolean?)
            table.insert(rows, {
                kind = if is_danger then "danger" else "action",
                label = label,
                sub = sub,
                right = right,
                selectable = true,
                action = fn,
            })
        end
        local function add_toggle(label: string, val: boolean, right_txt: string, fn: () -> ())
            table.insert(rows, {
                kind = "toggle",
                label = label,
                right = right_txt,
                value = val,
                selectable = true,
                action = fn,
            })
        end

        if screen_name == "home" then
            local cur_rank = Prog.get_current_rank()
            add_info(
                L10n.get_rank_name(cur_rank),
                T("app_home_summary", L10n.get_rank_name(cur_rank), Prog.progression.reputation, Prog.progression.totalEarnings, Prog.progression.completedDeliveries),
                string.format("%d XP", Prog.progression.reputation)
            )

            if is_idle or is_between then
                add_action(T("app_btn_job_board"), nil, ">", function()
                    self.generate_offers()
                    self.build_screen("board", false)
                end)
                if is_idle then
                    add_action(T("app_btn_go_online"), nil, "ON", function()
                        close_internal(true)
                        self.go_online()
                    end)
                else
                    add_action(T("app_btn_go_offline"), nil, "OFF", function()
                        close_internal(false)
                        self.go_offline()
                    end)
                end
            else
                add_action(T("app_btn_active_order"), nil, ">", function()
                    self.build_screen("active", false)
                end)
            end

            add_action(T("app_btn_stats"), nil, ">", function()
                self.build_screen("stats", false)
            end)
            add_action(T("app_btn_settings"), nil, ">", function()
                self.build_screen("settings", false)
            end)

            if is_delivering then
                add_action(T("app_btn_cancel_order"), nil, "X", function()
                    close_internal(false)
                    self.cancel_active_order()
                end, true)
            end

        elseif screen_name == "board" then
            local offers = if #self.offers > 0 then self.offers else self.generate_offers()
            for _, offer in ipairs(offers) do
                local tags = format_offer_tags(offer)
                local sub = if #tags > 0
                    then string.format("%.1f km · %s", offer.store_dist_km, tags)
                    else string.format("%.1f km · %.1f km", offer.store_dist_km, offer.route_dist_km)
                add_action(offer.store.name, sub, string.format("~$%d", offer.est_pay), function()
                    close_internal(true)
                    self.accept_offer(offer)
                end)
            end
            add_action(T("app_btn_refresh_offers"), nil, nil, function()
                App.play_phone_sound()
                self.generate_offers()
                self.build_screen("board", false)
            end)
            add_action(T("app_btn_back"), nil, "<", function()
                self.build_screen("home", false)
            end)

        elseif screen_name == "active" then
            local j = get_active_job()
            local ctx = if j ~= nil and type(j.context) == "function" then j:context() else nil
            local ri = State.active_route_info
            local s_idx = if ri ~= nil then (ri.stop_index or 1) else 1
            local s_tot = if ri ~= nil then (ri.total_stops or 1) else 1
            local dest_name = if State.active_dest_ref ~= nil then State.active_dest_ref.name else "-"
            add_info(T("app_active_stop", s_idx, s_tot, dest_name), nil, nil)

            if CFG.is_cargo_damage_active() then
                local pct = math.clamp(math.floor(((if ctx ~= nil then ctx.data.cargo_integrity else Hud.cargo_hud_integrity) or 100.0) + 0.5), 0, 100)
                add_info(T("hud_cargo"), nil, string.format("%d%%", pct))
            end
            if CFG.is_timer_active() then
                add_info(T("hud_time"), nil, Hud.format_mmss(Hud.timer_hud_remaining_s or 0))
            end
            local mod_name = if ri ~= nil and ri.modifier ~= nil then tostring(ri.modifier) else "none"
            if mod_name == "silent" then
                add_info(T("toast_mod_silent_title"), nil, nil)
            elseif mod_name == "urgent" then
                add_info(T("toast_mod_urgent_title"), nil, nil)
            elseif mod_name == "curbside" then
                add_info(T("toast_mod_curbside_title"), nil, nil)
            end

            add_action(T("app_btn_remark_gps"), nil, "GPS", function()
                close_internal(true)
                self.remark_gps()
            end)
            add_action(T("app_btn_back"), nil, "<", function()
                self.build_screen("home", false)
            end)

        elseif screen_name == "stats" then
            local cur_rank = Prog.get_current_rank()
            local next_rank = if cur_rank ~= nil then Prog.get_next_rank(cur_rank) else nil
            local next_str = if next_rank ~= nil
                then T("stats_next_rank", L10n.get_rank_name(next_rank), Prog.progression.completedDeliveries, next_rank.minDeliveries)
                else T("stats_max_rank")
            add_info(T("stats_rank"), next_str, L10n.get_rank_name(cur_rank))
            local perks = State.world_mod.get_rank_perks(cur_rank.id)
            add_info(T(perks.perk_key), nil, nil)
            add_info(T("stats_xp"), nil, string.format("%d XP", Prog.progression.reputation))
            add_info(T("app_stats_deliveries_row", Prog.progression.completedDeliveries, Prog.progression.perfectDeliveries), nil, nil)
            add_info(T("stats_streak"), nil, string.format("%d / %d", Prog.progression.streak, Prog.progression.bestStreak))
            add_info(T("app_stats_earnings_row", State.shift_earnings, Prog.progression.totalEarnings), nil, nil)
            add_action(T("app_btn_back"), nil, "<", function()
                self.build_screen("home", false)
            end)

        else -- "settings"
            local function yn(v: boolean): string
                return T(if v then "app_yes" else "app_no")
            end
            local mode_lbl = T(if CFG.GAMEPLAY_MODE == "chill" then "mode_chill_name" else "mode_realistic_name")
            add_action(T("app_mode_row", mode_lbl), nil, mode_lbl, function()
                self.toggle_gameplay_mode()
                self.build_screen("settings", true)
            end)
            add_toggle(T("app_set_cargo_dmg", yn(CFG.is_cargo_damage_active())), CFG.is_cargo_damage_active(), yn(CFG.is_cargo_damage_active()), function()
                self.toggle_cfg_bool("ENABLE_CARGO_DAMAGE")
                self.build_screen("settings", true)
            end)
            add_toggle(T("app_set_timer", yn(CFG.is_timer_active())), CFG.is_timer_active(), yn(CFG.is_timer_active()), function()
                self.toggle_cfg_bool("ENABLE_DELIVERY_TIMER")
                self.build_screen("settings", true)
            end)
            add_toggle(T("app_set_uniform", yn(CFG.ENABLE_WORK_UNIFORM == true)), CFG.ENABLE_WORK_UNIFORM == true, yn(CFG.ENABLE_WORK_UNIFORM == true), function()
                self.toggle_cfg_bool("ENABLE_WORK_UNIFORM")
                self.build_screen("settings", true)
            end)
            add_toggle(T("app_set_work_veh", yn(CFG.ENABLE_WORK_VEHICLE == true)), CFG.ENABLE_WORK_VEHICLE == true, yn(CFG.ENABLE_WORK_VEHICLE == true), function()
                self.toggle_cfg_bool("ENABLE_WORK_VEHICLE")
                self.build_screen("settings", true)
            end)
            add_toggle(T("app_set_customer_npc", yn(CFG.ENABLE_CUSTOMER_NPC == true)), CFG.ENABLE_CUSTOMER_NPC == true, yn(CFG.ENABLE_CUSTOMER_NPC == true), function()
                self.toggle_cfg_bool("ENABLE_CUSTOMER_NPC")
                self.build_screen("settings", true)
            end)
            local ped = Entity.get_player_ped()
            if CFG.ENABLE_WORK_VEHICLE and ped ~= nil and not Entity.is_player_in_any_vehicle(ped) then
                add_action(T("app_btn_replace_van"), nil, "VAN", function()
                    close_internal(true)
                    self.request_van_replacement()
                end)
            end
            add_action(T("app_btn_back"), nil, "<", function()
                self.build_screen("home", false)
            end)
        end

        self.rows = rows
        if keep_selection and self.selected >= 1 and self.selected <= #rows and rows[self.selected].selectable then
            -- mantener selección actual
        else
            self.selected = find_first_selectable(rows)
            self.scroll = 0
        end
        Hud.stats_panel_open = true
        sync_render_snap()
    end

    function self.go_back()
        if self.current_screen ~= nil and self.current_screen ~= "home" then
            App.play_phone_sound()
            self.build_screen("home", false)
        else
            self.close()
        end
    end

    function self.open_app(source: string)
        if self.current_screen ~= nil or self.open_cooldown > 0.0 then
            return
        end
        if Hud.warehouses ~= nil and Hud.warehouses.is_open() then
            Hud.warehouses.close()
        end
        self.open_cooldown = OPEN_APP_COOLDOWN_S
        self.phone_away.active = false
        local phone_open = is_phone_out()
        self.opened_from_phone = (source ~= "hotkey" and source ~= "gamepad") or phone_open
        self.saw_phone_open = phone_open
        self.wait_accept_release = true
        self.prev_accept = true
        self.prev_back = is_back_down()
        self.nav_dir = 0
        self.nav_repeat_timer = 0.0
        self.last_rect_diag_key = ""

        if self.opened_from_phone then
            sync_phone_overlay(true)
        else
            sync_phone_overlay(false)
        end
        App.play_phone_sound()
        self.build_screen("home", false)
        vise.log(string.format(
            "[food_delivery] Vice Eats HUD abierto (source=%s, from_phone=%s, phone_open=%s, state=%s)",
            source,
            tostring(self.opened_from_phone),
            tostring(phone_open),
            get_job_state()
        ))
    end

    function self.toggle(source: string?)
        if self.current_screen ~= nil then
            self.close()
        else
            self.open_app(source or "hotkey")
        end
    end

    local function move_selection(delta: number)
        local n = #self.rows
        if n == 0 then
            return
        end
        local idx = self.selected
        for _ = 1, n do
            idx = ((idx - 1 + delta) % n) + 1
            if self.rows[idx] ~= nil and self.rows[idx].selectable then
                self.selected = idx
                App.play_phone_sound()
                sync_render_snap()
                return
            end
        end
    end

    local function poll_app_input(dt: number)
        -- Guard de liberación de Enter/Space/A al abrir: jamás activar fila por inercia del toque al icono
        local acc_down = is_accept_down()
        local back_down = is_back_down()
        if self.wait_accept_release then
            if not acc_down then
                self.wait_accept_release = false
                self.prev_accept = false
            else
                self.prev_accept = true
            end
            self.prev_back = back_down
            return
        end

        -- Navegación vertical (UP/DOWN/W/S/DPAD con auto-repetición suave)
        local up_now = is_up_down()
        local down_now = is_down_down()
        local dir = if up_now and not down_now then -1 elseif down_now and not up_now then 1 else 0
        if dir ~= 0 then
            if dir ~= self.nav_dir then
                self.nav_dir = dir
                self.nav_repeat_timer = 0.28
                move_selection(dir)
            else
                self.nav_repeat_timer -= dt
                if self.nav_repeat_timer <= 0.0 then
                    self.nav_repeat_timer = 0.09
                    move_selection(dir)
                end
            end
        else
            self.nav_dir = 0
            self.nav_repeat_timer = 0.0
        end

        -- Aceptar (Enter / Space / A)
        local acc_just = acc_down and not self.prev_accept
        self.prev_accept = acc_down
        if acc_just then
            local row = self.rows[self.selected]
            if row ~= nil and row.selectable and row.action ~= nil then
                row.action()
                return
            end
        end

        -- Volver / Cerrar (Backspace / RMB / B)
        local back_just = back_down and not self.prev_back
        self.prev_back = back_down
        if back_just then
            Hud.stats_close_guard_pad = true
            self.go_back()
        end
    end

    local function poll_native_phone_tile(dt: number)
        if self.open_cooldown > 0.0 then
            self.open_cooldown = math.max(0.0, self.open_cooldown - dt)
        end
        if self.phone_mount_state ~= "ready" or self.phone_app_id == nil then
            return
        end
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        if type(g) ~= "table" or type(g.phone) ~= "table" or type(g.phone.app_poll) ~= "function" then
            return
        end
        local ok_p, opened = pcall(g.phone.app_poll, self.phone_app_id)
        if ok_p and opened ~= nil and opened ~= false and opened ~= 0 then
            if opened == true or matches_our_tile(opened) or (type(opened) == "number" and opened > 0) then
                self.open_app("phone_app_poll")
            end
        end
    end

    -- Atajo opcional en mando: LB + DPAD_DOWN (si está habilitado en config)
    function self.poll_gamepad_shortcut(): boolean
        if not CFG.ENABLE_APP_GAMEPAD_SHORTCUT or not CFG.ENABLE_STATS_PANEL then
            self.prev_pad_combo = false
            return false
        end
        if type(vise) ~= "table" or type(vise.input) ~= "table" or type(vise.input.pad_is_down) ~= "function" then
            self.prev_pad_combo = false
            return false
        end
        local ok1, lb = pcall(vise.input.pad_is_down, "LB")
        local ok2, dd = pcall(vise.input.pad_is_down, "DPAD_DOWN")
        local down = (ok1 and lb == true) and (ok2 and dd == true)
        local fired = down and not self.prev_pad_combo
        self.prev_pad_combo = down
        if fired then
            self.toggle("gamepad")
            return true
        end
        return false
    end

    -- ------------------------------------------------------------------------
    -- Pure-Lua Phone Screen Renderer (`vise.ui.on_hud` — ZERO natives)
    -- ------------------------------------------------------------------------
    local function render_phone_hud()
        if self.unloaded then
            return
        end
        local snap = self.render_snap
        if not snap.visible then
            return
        end
        local ui: any = if type(vise) == "table" then (vise :: any).ui else nil
        if type(ui) ~= "table" or type(ui.draw_rect) ~= "function" then
            return
        end

        local vw, vh = 1920, 1080
        if type(ui.viewport_size) == "function" then
            local ok_vp, rw, rh = pcall(ui.viewport_size)
            if ok_vp and finite(rw) and finite(rh) and rw >= 320 and rh >= 240 then
                vw, vh = rw, rh
            end
        end

        local x = math.floor(snap.rect_nx * vw + 0.5)
        local y = math.floor(snap.rect_ny * vh + 0.5)
        local w = math.max(200, math.floor(snap.rect_nw * vw + 0.5))
        local h = math.max(280, math.floor(snap.rect_nh * vh + 0.5))
        local sc = math.clamp(h / 540.0, 0.72, 1.55)
        local corner_r = math.floor((if snap.in_hand then 18 else 14) * sc)
        local inner_pad = math.floor(8 * sc)

        local has_clip = type(ui.push_clip_rect) == "function" and type(ui.pop_clip_rect) == "function"
        if has_clip then
            ui.push_clip_rect(x, y, w, h)
        end

        -- 1) Fondo redondeado del cristal interior (ningún rectángulo de esquina viva toca los bordes externos)
        ui.draw_rect(x, y, w, h, 0.04, 0.07, 0.08, 0.96, corner_r)
        -- Viñeta / marco interior sutil simulando cristal integrado
        if type(ui.draw_rect_outline) == "function" then
            ui.draw_rect_outline(x + 1, y + 1, w - 2, h - 2, 0.02, 0.03, 0.04, 0.85, corner_r, 3.0)
            ui.draw_rect_outline(x + 2, y + 2, w - 4, h - 4, 0.16, 0.68, 0.44, 0.52, math.max(4, corner_r - 2), 1.2)
        end

        local cur_y = y + inner_pad

        -- 2) Barra compacta de estado SOLO en modo F11 (en mano el móvil nativo ya muestra reloj y temperatura arriba)
        if not snap.in_hand then
            local status_h = math.floor(20 * sc)
            local st_sz = math.floor(11 * sc)
            paint_text(ui, x + math.floor(12 * sc), cur_y + math.floor(3 * sc), "VICE EATS", st_sz, 0.56, 0.74, 0.64, 0.92, 700)
            local sig_txt = "5G"
            local sig_w = measure_px(ui, sig_txt, st_sz, 700)
            paint_text(ui, x + w - math.floor(12 * sc) - sig_w, cur_y + math.floor(3 * sc), sig_txt, st_sz, 0.18, 0.84, 0.50, 0.95, 700)
            local dot_sz = math.max(5, math.floor(6 * sc))
            local dot_y = cur_y + math.floor((status_h - dot_sz) * 0.5)
            if snap.online then
                ui.draw_rect(x + w - math.floor(19 * sc) - sig_w - dot_sz, dot_y, dot_sz, dot_sz, 0.18, 0.90, 0.50, 1.0, dot_sz * 0.5)
            else
                ui.draw_rect(x + w - math.floor(19 * sc) - sig_w - dot_sz, dot_y, dot_sz, dot_sz, 0.55, 0.60, 0.64, 0.80, dot_sz * 0.5)
            end
            cur_y += status_h + math.floor(4 * sc)
        end

        -- 3) Cabecera redondeada esmeralda/dorado dentro del cristal (respeta esquinas curvas)
        local hdr_x = x + inner_pad
        local hdr_w = w - inner_pad * 2
        local hdr_y = cur_y
        local hdr_h = math.floor(52 * sc)
        local hdr_r = math.floor(10 * sc)
        ui.draw_rect(hdr_x, hdr_y, hdr_w, hdr_h, 0.06, 0.34, 0.21, 0.96, hdr_r)
        ui.draw_rect(hdr_x + math.floor(10 * sc), hdr_y + hdr_h - 3, hdr_w - math.floor(20 * sc), 2, 0.98, 0.78, 0.18, 0.95, 1)

        local title_sz = math.floor(17 * sc)
        local sub_sz = math.floor(11 * sc)
        local pad = math.floor(12 * sc)
        -- Indicador online en esquina derecha de la cabecera en modo en mano
        if snap.in_hand then
            local dot_sz = math.max(6, math.floor(7 * sc))
            if snap.online then
                ui.draw_rect(hdr_x + hdr_w - pad - dot_sz, hdr_y + math.floor(12 * sc), dot_sz, dot_sz, 0.20, 0.92, 0.52, 1.0, dot_sz * 0.5)
            else
                ui.draw_rect(hdr_x + hdr_w - pad - dot_sz, hdr_y + math.floor(12 * sc), dot_sz, dot_sz, 0.62, 0.68, 0.70, 0.85, dot_sz * 0.5)
            end
        end
        paint_text(ui, hdr_x + pad, hdr_y + math.floor(8 * sc), fit_text(ui, tostring(snap.title or ""), hdr_w - pad * 2 - math.floor(14 * sc), title_sz, 700), title_sz, 0.97, 0.99, 0.98, 1.0, 700)
        paint_text(ui, hdr_x + pad, hdr_y + math.floor(29 * sc), fit_text(ui, tostring(snap.subtitle or ""), hdr_w - pad * 2, sub_sz, 600), sub_sz, 0.98, 0.84, 0.38, 0.95, 600)

        -- 4) Lista desplazable recortada dentro del área útil del cristal
        local footer_h = math.floor(26 * sc)
        local footer_y = y + h - footer_h - math.floor(4 * sc)
        local body_y = hdr_y + hdr_h + math.floor(8 * sc)
        local body_h = math.max(32, footer_y - body_y - math.floor(6 * sc))

        local rows = snap.rows
        local n_rows = #rows
        local row_h = math.floor(42 * sc)
        local row_gap = math.floor(6 * sc)
        local step = row_h + row_gap
        local vis_rows = math.max(1, math.floor((body_h + row_gap) / step))

        local scroll = snap.scroll or 0
        if snap.selected <= scroll then
            scroll = math.max(0, snap.selected - 1)
        elseif snap.selected > scroll + vis_rows then
            scroll = snap.selected - vis_rows
        end
        scroll = math.clamp(scroll, 0, math.max(0, n_rows - vis_rows))
        snap.scroll = scroll
        self.scroll = scroll

        if has_clip then
            ui.push_clip_rect(x + 4, body_y, math.max(1, w - 8), body_h)
        end

        local row_w = w - math.floor(20 * sc)
        local row_x = x + math.floor(10 * sc)
        local lbl_sz = math.floor(13 * sc)
        local sub_r_sz = math.floor(10.5 * sc)
        local right_sz = math.floor(12 * sc)

        local first_i = scroll + 1
        local last_i = math.min(n_rows, scroll + vis_rows)
        local draw_y = body_y
        for i = first_i, last_i do
            local r = rows[i]
            if r ~= nil then
                local is_sel = (i == snap.selected) and r.selectable == true
                local has_sub = type(r.sub) == "string" and #r.sub > 0

                if r.kind == "info" then
                    ui.draw_rect(row_x, draw_y, row_w, row_h, 0.06, 0.13, 0.10, 0.78, math.floor(6 * sc))
                    if type(ui.draw_rect_outline) == "function" then
                        ui.draw_rect_outline(row_x, draw_y, row_w, row_h, 0.16, 0.52, 0.34, 0.35, math.floor(6 * sc), 1.0)
                    end
                elseif is_sel then
                    if r.kind == "danger" then
                        ui.draw_rect(row_x, draw_y, row_w, row_h, 0.52, 0.14, 0.16, 0.96, math.floor(7 * sc))
                        ui.draw_rect(row_x, draw_y + 4, 3, row_h - 8, 1.0, 0.44, 0.44, 1.0, 1.5)
                    else
                        ui.draw_rect(row_x, draw_y, row_w, row_h, 0.10, 0.44, 0.28, 0.96, math.floor(7 * sc))
                        ui.draw_rect(row_x, draw_y + 4, 3, row_h - 8, 0.98, 0.80, 0.22, 1.0, 1.5)
                    end
                else
                    ui.draw_rect(row_x, draw_y, row_w, row_h, 0.08, 0.11, 0.13, 0.88, math.floor(7 * sc))
                end

                -- Right value / pill
                local right_w = 0
                if type(r.right) == "string" and #r.right > 0 then
                    local rtxt = tostring(r.right)
                    local tw = measure_px(ui, rtxt, right_sz, 700)
                    right_w = tw + math.floor(14 * sc)
                    local rr, rg, rb = 0.78, 0.86, 0.82
                    if r.kind == "toggle" then
                        if r.value == true then
                            rr, rg, rb = 0.24, 0.92, 0.56
                        else
                            rr, rg, rb = 0.62, 0.66, 0.70
                        end
                    elseif r.kind == "danger" then
                        rr, rg, rb = 1.0, 0.52, 0.52
                    elseif is_sel or string.sub(rtxt, 1, 2) == "~$" then
                        rr, rg, rb = 0.98, 0.84, 0.34
                    end
                    paint_text(ui, row_x + row_w - math.floor(10 * sc) - tw, draw_y + math.floor((row_h - right_sz) * 0.46), rtxt, right_sz, rr, rg, rb, 0.98, 700)
                end

                -- Left label (+ optional subtitle)
                local tx = row_x + math.floor(11 * sc)
                local max_lw = row_w - math.floor(18 * sc) - right_w
                local lr, lg, lb = 0.94, 0.97, 0.96
                if r.kind == "info" then
                    lr, lg, lb = 0.84, 0.92, 0.88
                elseif r.kind == "danger" and not is_sel then
                    lr, lg, lb = 0.96, 0.54, 0.54
                end

                if has_sub then
                    paint_text(ui, tx, draw_y + math.floor(6 * sc), fit_text(ui, tostring(r.label or ""), max_lw, lbl_sz, 600), lbl_sz, lr, lg, lb, 0.98, 600)
                    paint_text(ui, tx, draw_y + math.floor(23 * sc), fit_text(ui, tostring(r.sub or ""), max_lw, sub_r_sz, 500), sub_r_sz, 0.70, 0.80, 0.76, 0.90, 500)
                else
                    paint_text(ui, tx, draw_y + math.floor((row_h - lbl_sz) * 0.46), fit_text(ui, tostring(r.label or ""), max_lw, lbl_sz, 600), lbl_sz, lr, lg, lb, 0.98, 600)
                end
            end
            draw_y += step
        end

        if has_clip then
            ui.pop_clip_rect()
        end

        -- Thin scrollbar when rows overflow
        if n_rows > vis_rows then
            local sb_x = x + w - math.floor(5 * sc)
            local sb_w = math.max(2, math.floor(3 * sc))
            ui.draw_rect(sb_x, body_y, sb_w, body_h, 1.0, 1.0, 1.0, 0.14, 1)
            local thumb_h = math.max(math.floor(18 * sc), math.floor(body_h * (vis_rows / n_rows)))
            local frac = scroll / math.max(1, n_rows - vis_rows)
            ui.draw_rect(sb_x, body_y + math.floor((body_h - thumb_h) * frac), sb_w, thumb_h, 0.98, 0.80, 0.24, 0.88, 1)
        end

        -- 5) Pie redondeado interior (sin tapar las esquinas curvas inferiores del cristal)
        local ft_x = x + inner_pad
        local ft_w = w - inner_pad * 2
        ui.draw_rect(ft_x, footer_y, ft_w, footer_h - math.floor(4 * sc), 0.02, 0.05, 0.06, 0.92, math.floor(8 * sc))
        local ft_sz = math.floor(10.5 * sc)
        local ft = tostring(snap.footer_hint or "")
        local ftw = measure_px(ui, ft, ft_sz, 600)
        paint_text(ui, ft_x + (ft_w - ftw) * 0.5, footer_y + math.floor(4 * sc), ft, ft_sz, 0.68, 0.78, 0.74, 0.92, 600)

        if has_clip then
            ui.pop_clip_rect()
        end
    end

    if type(vise) == "table" and type((vise :: any).ui) == "table" and type((vise :: any).ui.on_hud) == "function" then
        pcall((vise :: any).ui.on_hud, render_phone_hud)
    end

    -- ------------------------------------------------------------------------
    -- Tick & Unload
    -- ------------------------------------------------------------------------
    function self.tick(dt: number)
        self.clock += dt
        try_mount_native_phone_tile(dt)
        poll_native_phone_tile(dt)
        tick_phone_away(dt)

        if self.current_screen ~= nil then
            -- Mantener `Hud.stats_panel_open` sincronizado antes de que `food_delivery.luau` evalúe Esc/cancelación
            Hud.stats_panel_open = true

            -- Detectar si el jugador guardó el móvil o abrió la cámara (estados 13/14)
            local phone_open, in_camera = is_phone_out()
            if in_camera then
                close_internal(false)
                return
            end
            if self.opened_from_phone then
                if phone_open then
                    self.saw_phone_open = true
                elseif self.saw_phone_open then
                    close_internal(false)
                    return
                end
            end

            disable_phone_and_gameplay_controls()
            poll_app_input(dt)

            if self.current_screen ~= nil then
                self.snap_refresh_timer += dt
                if self.snap_refresh_timer >= 0.30 then
                    self.snap_refresh_timer = 0.0
                    self.build_screen(self.current_screen, true)
                end
            end
        else
            Hud.stats_panel_open = false
            -- Ventana de gracia tras cerrar: bloquear controles 0.30 s (extendida mientras Back/B/RMB sigan pulsados)
            if self.clock < self.block_until then
                if is_back_down() then
                    self.block_until = math.max(self.block_until, self.clock + 0.12)
                end
                disable_phone_and_gameplay_controls()
            end
        end
    end

    function self.unload()
        self.unloaded = true
        self.phone_away.active = false
        close_internal(false)
        sync_phone_overlay(false)
        if self.phone_app_id ~= nil then
            local id = self.phone_app_id
            self.phone_app_id = nil
            local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
            if type(g) == "table" and type(g.phone) == "table" and type(g.phone.app_remove) == "function" then
                pcall(g.phone.app_remove, id)
            end
        end
    end

    return self
end

return App
