--!strict
-- ============================================================================
-- Food Delivery Mod — VICE EATS Phone App Module
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_app.luau
--
-- Architecture (VISE 1.1 / GTA VI 1.0.2.1 — Native 3D Handset Render Target):
--   - Native phone home tile: `vise.gameui.picture_rgba` +
--     `vise.gameui.phone.app_add("vice_eats", "Vice Eats", icon_key)` +
--     `app_poll(app_id)` + `app_remove(app_id)` on unload + auto re-mount on
--     protagonist switch (Jason <-> Lucia).
--   - When opened from the in-game phone, renders directly onto the 3D phone
--     handset's own Render Target (690x1206, format 28) via
--     `GRAPHICS::_ALLOCATE_RENDER_TARGET` + `HUD::SET_TEXT_RENDER_ID` +
--     `GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY` + `ui_kit_draw` ("game"
--     backend), matching the phone-kit / vice_living_phone pattern (MIT/Apache-2.0)
--     with pause-aware `MISC::GET_FRAME_COUNT` gating and 0.5 s settle restore.
--   - Compact 2D HUD fallback (`vise.ui.on_hud`, ZERO natives) ONLY when opened
--     via F11 / LB+DPAD_DOWN with the phone put away (or if RT is unavailable).
--   - Home retention via `vise.gameui.phone.overlay_set(app_id, true/false)`.
--   - Full control blocking (25 nav/phone/reminder hashes + 10 combat/action)
--     while open and across a bounded 0.30 s close grace window (`block_until`).
--   - Clean sequential `phone_away` via `PAD::SET_CONTROL_VALUE_NEXT_FRAME`
--     (`INPUT_GAME_MENU_CANCEL` -> `INPUT_FRONTEND_CANCEL` -> `INPUT_PHONE`)
--     ONLY when accepting an offer or going online from the phone (NEVER
--     `CLEAR_PED_TASKS`). Pressing Back from Home cleanly returns to phone home.
-- ============================================================================

local WorldNav = require("world_nav")
local ok_draw_kit, DrawKit_mod = pcall(require, "ui_kit_draw")
local DrawKit: any = if ok_draw_kit and type(DrawKit_mod) == "table" then DrawKit_mod else nil

local App = {}

local PHONE_SOUND_CUE = 0x175D347A
local APP_TILE_ID = "vice_eats"
local APP_TILE_LABEL = "Vice Eats"
local MOUNT_RETRY_SECONDS = 2.5
local OPEN_APP_COOLDOWN_S = 0.35
local CLOSE_GRACE_SECONDS = 0.30
local PHONE_AWAY_STEP_S = 0.10

-- 3D Handset Render Target constants (verified on GTA VI 1.0.2.1 / VISE 0.9-1.2+)
local RT_W = 690
local RT_H = 1206
local RT_FORMAT = 28
local FRAME_COUNT_HASH = "0x030EFF3E882056A7" -- MISC::GET_FRAME_COUNT (stands still while paused)
local WARM_DRAWS = 3 -- draws into a new RT before attaching it to the 3D handset
local HAND_WAIT_S = 4.0 -- max seconds to wait for the handset entity to appear in hand
local RT_SETTLE_S = 0.50 -- game-time seconds after restoring original RT before deallocating ours
local PAUSED_GAP_S = 0.25 -- frame gap threshold indicating the pause menu was open
local LEAD_SETTLE_S = 2.0 -- seconds after Jason/Lucia model swap before re-registering tile

-- Respaldo compacto abajo a la derecha ÚNICAMENTE para F11 / LB+DPAD_DOWN con el móvil guardado
-- (o fallback de emergencia si el Render Target 3D no estuviera disponible)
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
local VK_CONTROL = 0x11
local VK_SPACE = 0x20
local VK_UP = 0x26
local VK_DOWN = 0x28
local VK_R = 0x52
local VK_W = 0x57
local VK_S = 0x53

-- 25 GTA VI 1.0.2.1 navigation/phone/reminder control hashes + 10 combat/action/camera hashes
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
    -- Extra X / Space / Duck hashes that can trigger Reminders or crouch behind the phone app
    0xFBD7B3E6, 0x6DB8C62F, 0xA4DB0458, 0xDB096B85,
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
        opened_at = 0.0,
        open_cooldown = 0.0,
        block_until = 0.0,
        wait_accept_release = false,
        phone_away = {
            active = false,
            step = 1,
            timer = 0.0,
        },

        -- 3D Handset Render Target state (zero 2D overlay when drawn on the handset)
        rt = {
            id = nil :: number?,
            entity = nil :: any,
            original = nil :: number?,
            attached = false,
            draws = 0,
            restoring = false,
            settle = nil :: number?,
        },
        old_rts = {} :: { { id: number, free_at: number } },
        rt_closing = false,
        rt_failed = false,
        rt_err_logged = false,
        draw_kit_inited = false,
        game_time = {
            count = nil :: number?,
            at = 0.0,
            ticks = 0,
            time = 0.0,
        },
        lead = {
            model = nil :: number?,
            pending = nil :: number?,
            at = 0.0,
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

        -- Pure-Lua render snapshot read by `vise.ui.on_hud` (2D fallback) & RT renderer
        render_snap = {
            visible = false,
            use_rt = false,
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
            footer_hint = "ENTER / A  ·  R / B",
        },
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

    -- ------------------------------------------------------------------------
    -- 3D Phone Handset Render Target Helpers (pause-safe, settle-safe)
    -- ------------------------------------------------------------------------
    local function new_rt_state(): any
        return {
            id = nil :: number?,
            entity = nil :: any,
            original = nil :: number?,
            attached = false,
            draws = 0,
            restoring = false,
            settle = nil :: number?,
        }
    end

    local function is_handle_valid(h: any): boolean
        return type(h) == "string" and vise.native.available() and vise.native.handle_valid(h) == true
    end

    -- True only on ticks where the game advanced at least one render frame.
    -- Prevents drawing or freeing render targets while the pause menu is open.
    local function game_moved(): boolean
        if not vise.native.available() then
            return false
        end
        local ok_f, n = pcall(vise.native.call, FRAME_COUNT_HASH, "->i32")
        if ok_f and type(n) == "number" then
            if n == self.game_time.count then
                return false
            end
            self.game_time.count = n
        end
        local now = self.clock
        local gap = if self.game_time.at > 0.0 then (now - self.game_time.at) else 0.0
        self.game_time.at = now
        self.game_time.ticks += 1
        self.game_time.time += math.clamp(gap, 0.0, 0.1)
        if gap > PAUSED_GAP_S then
            for _, old in ipairs(self.old_rts) do
                old.free_at = self.game_time.time + RT_SETTLE_S
            end
            if self.rt.settle ~= nil then
                self.rt.settle = self.game_time.time + RT_SETTLE_S
            end
        end
        return true
    end

    local function find_handset(): any
        if not vise.native.available() then
            return nil
        end
        local ok_p, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
        if not (ok_p and is_handle_valid(ped)) then
            return nil
        end
        local ok_m, model = pcall(vise.native.call, "MOBILE::_GET_MOBILE_PHONE_MODEL_FOR_PED", "h->u32", ped)
        if not (ok_m and type(model) == "number" and model ~= 0) then
            return nil
        end
        for _, nat in ipairs({
            "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_RIGHT_HAND",
            "ENTITY::_GET_ENTITY_ATTACHED_TO_PED_LEFT_HAND",
        }) do
            local ok_e, e = pcall(vise.native.call, nat, "h->h", ped)
            if ok_e and is_handle_valid(e) then
                local ok_em, em = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u32", e)
                if ok_em and em == model then
                    return e
                end
            end
        end
        return nil
    end

    local function get_entity_screen_rt(e: any): number?
        local ok, id = pcall(vise.native.call, "HUD::_GET_ENTITY_RENDER_TARGET_ID", "h,i32->i32", e, 0)
        if ok and type(id) == "number" then
            return id
        end
        return nil
    end

    local function set_entity_screen_rt(e: any, rt_id: number): boolean
        local ok = pcall(vise.native.call, "GRAPHICS::_UPDATE_RENDER_TARGET_ON_ENTITY", "h,i32,i32->i32", e, 0, rt_id)
        return ok == true
    end

    local function free_rt(rt_id: number)
        if vise.native.available() then
            pcall(vise.native.call, "GRAPHICS::_DEALLOCATE_RENDER_TARGET", "i32->", rt_id)
        end
    end

    -- Restores GTA VI's original handset screen first, waits RT_SETTLE_S of active game time,
    -- then deallocates our RT (avoids the lockscreen/passcode keypad glitch).
    local function give_back_rt(): boolean
        local rt = self.rt
        if rt.id == nil then
            return true
        end
        if not rt.restoring then
            rt.restoring = true
            if rt.attached and is_handle_valid(rt.entity) and type(rt.original) == "number" then
                local ok_set = set_entity_screen_rt(rt.entity, rt.original)
                if not ok_set then
                    vise.log("[food_delivery] Vice Eats RT: no se pudo restaurar pantalla original; dejando RT sin liberar.")
                    self.rt = new_rt_state()
                    return true
                end
            end
            rt.settle = self.game_time.time + RT_SETTLE_S
            return false
        end
        if rt.settle ~= nil and self.game_time.time < rt.settle then
            return false
        end
        free_rt(rt.id)
        self.rt = new_rt_state()
        return true
    end

    local function free_old_rts()
        for i = #self.old_rts, 1, -1 do
            if self.game_time.time >= self.old_rts[i].free_at then
                local old = table.remove(self.old_rts, i)
                if old ~= nil then
                    free_rt(old.id)
                end
            end
        end
    end

    local function register_rt_glyphs(snap: any)
        if DrawKit == nil or type(DrawKit.need_text) ~= "function" then
            return
        end
        pcall(DrawKit.need_text, tostring(snap.title or ""))
        pcall(DrawKit.need_text, tostring(snap.subtitle or ""))
        pcall(DrawKit.need_text, tostring(snap.footer_hint or ""))
        for _, r in ipairs(snap.rows) do
            if type(r.label) == "string" and #r.label > 0 then
                pcall(DrawKit.need_text, r.label)
            end
            if type(r.sub) == "string" and #r.sub > 0 then
                pcall(DrawKit.need_text, r.sub)
            end
            if type(r.right) == "string" and #r.right > 0 then
                pcall(DrawKit.need_text, r.right)
            end
        end
    end

    -- Draws the Vice Eats app natively inside the 3D phone handset's 690x1206 Render Target
    -- using VISE's `ui_kit_draw` ("game" backend -> native GTA VI font & sprite pipeline).
    -- Uses deep rich colors (GTA VI's 3D phone shader lifts luminance) and stays well under
    -- VISE's 360-sprite per-frame budget (~140-240 sprites total).
    local function draw_phone_rt_page()
        local D = DrawKit
        local snap = self.render_snap
        local W = D.width() -- ~617.9 UI units for 690x1206 aspect
        local H = D.height() -- 1080 UI units
        local pad_x = 26
        local inner_w = W - pad_x * 2

        -- 1) Deep slate-emerald glass backdrop (covers 100% of the handset screen)
        D.rect(0, 0, W, H, { 7, 13, 15, 1.0 })

        -- 2) Top status strip inside glass safe area
        local top_y = 34
        D.text("VICE EATS", pad_x, top_y, {
            size = 21,
            face = "condensed",
            color = { 62, 218, 136, 0.96 },
        })
        D.text("5G", W - pad_x, top_y, {
            size = 20,
            face = "bold",
            align = "right",
            color = { 212, 226, 220, 0.92 },
        })
        local dot_c = if snap.online then { 40, 236, 128, 1.0 } else { 116, 128, 134, 0.92 }
        D.rect(W - pad_x - 46, top_y + 5, 12, 12, dot_c)

        -- 3) Emerald Hero Header card with gold bottom accent bar
        local hdr_y = 76
        local hdr_h = 128
        D.rect(pad_x, hdr_y, inner_w, hdr_h, { 9, 54, 33, 1.0 })
        D.rect(pad_x, hdr_y + hdr_h - 4, inner_w, 4, { 248, 198, 42, 1.0 })

        D.text(tostring(snap.title or "VICE EATS"), pad_x + 18, hdr_y + 18, {
            size = 38,
            face = "condensed",
            color = { 246, 252, 249, 1.0 },
            max_width = inner_w - 36,
        })
        D.text(tostring(snap.subtitle or ""), pad_x + 18, hdr_y + 72, {
            size = 23,
            face = "plain",
            color = { 252, 214, 88, 0.98 },
            max_width = inner_w - 36,
        })

        -- 4) Scrollable List Body (5 visible rows, comfortably under sprite budget)
        local body_y = 224
        local footer_h = 56
        local footer_y = H - footer_h - 36
        local body_h = footer_y - body_y - 16

        local rows = snap.rows
        local n_rows = #rows
        local vis_rows = 5
        local row_gap = 14
        local row_h = math.floor((body_h - row_gap * (vis_rows - 1)) / vis_rows)
        local step = row_h + row_gap

        local sel_count = 0
        for _, r in ipairs(rows) do
            if r ~= nil and r.selectable == true then
                sel_count += 1
            end
        end

        local scroll = snap.scroll or 0
        if sel_count >= 2 then
            if snap.selected <= scroll then
                scroll = math.max(0, snap.selected - 1)
            elseif snap.selected > scroll + vis_rows then
                scroll = snap.selected - vis_rows
            end
        end
        scroll = math.clamp(scroll, 0, math.max(0, n_rows - vis_rows))
        snap.scroll = scroll
        self.scroll = scroll

        local has_sb = n_rows > vis_rows
        local row_x = pad_x
        local row_w = if has_sb then (inner_w - 14) else inner_w

        local first_i = scroll + 1
        local last_i = math.min(n_rows, scroll + vis_rows)
        local draw_y = body_y

        for i = first_i, last_i do
            if type(D.full) == "function" and D.full() then
                break
            end
            local r = rows[i]
            if r ~= nil then
                local is_sel = (i == snap.selected) and r.selectable == true
                local has_sub = type(r.sub) == "string" and #r.sub > 0

                if r.kind == "info" then
                    D.rect(row_x, draw_y, row_w, row_h, { 11, 27, 22, 1.0 })
                    D.rect(row_x, draw_y, 5, row_h, { 42, 160, 98, 0.92 })
                elseif is_sel then
                    if r.kind == "danger" then
                        D.rect(row_x, draw_y, row_w, row_h, { 110, 18, 22, 1.0 })
                        D.rect(row_x, draw_y, 8, row_h, { 255, 96, 96, 1.0 })
                    else
                        D.rect(row_x, draw_y, row_w, row_h, { 15, 86, 52, 1.0 })
                        D.rect(row_x, draw_y, 8, row_h, { 250, 202, 46, 1.0 })
                    end
                else
                    D.rect(row_x, draw_y, row_w, row_h, { 16, 23, 27, 1.0 })
                end

                local right_w = 0
                if type(r.right) == "string" and #r.right > 0 then
                    local rtxt = tostring(r.right)
                    local rc = { 188, 214, 202, 0.95 }
                    if r.kind == "toggle" then
                        rc = if r.value == true then { 54, 236, 138, 1.0 } else { 142, 152, 160, 0.95 }
                    elseif r.kind == "danger" then
                        rc = { 255, 118, 118, 1.0 }
                    elseif is_sel or string.sub(rtxt, 1, 2) == "~$" then
                        rc = { 252, 214, 78, 1.0 }
                    end
                    local max_rw = math.floor(row_w * 0.36)
                    local mw = if type(D.measure) == "function" then D.measure(rtxt, 25, "bold") else (#rtxt * 14)
                    right_w = math.min(mw, max_rw) + 26
                    D.text(rtxt, row_x + row_w - 18, draw_y + math.floor((row_h - 26) * 0.5), {
                        size = 25,
                        face = "bold",
                        align = "right",
                        color = rc,
                        max_width = max_rw,
                    })
                end

                local tx = row_x + 22
                local max_lw = math.max(80, row_w - 38 - right_w)
                local lc = { 242, 248, 245, 1.0 }
                if r.kind == "info" then
                    lc = { 212, 234, 224, 0.98 }
                elseif r.kind == "danger" and not is_sel then
                    lc = { 248, 136, 136, 0.98 }
                end

                if has_sub then
                    D.text(tostring(r.label or ""), tx, draw_y + 20, {
                        size = 27,
                        face = if is_sel then "bold" else "plain",
                        color = lc,
                        max_width = max_lw,
                    })
                    D.text(tostring(r.sub or ""), tx, draw_y + 68, {
                        size = 21,
                        face = "plain",
                        color = { 166, 198, 184, 0.92 },
                        max_width = max_lw,
                    })
                else
                    D.text(tostring(r.label or ""), tx, draw_y + math.floor((row_h - 29) * 0.5), {
                        size = 28,
                        face = if is_sel then "bold" else "plain",
                        color = lc,
                        max_width = max_lw,
                    })
                end
            end
            draw_y += step
        end

        -- Thin gold scrollbar when rows overflow
        if has_sb then
            local sb_x = W - pad_x - 6
            D.rect(sb_x, body_y, 6, body_h, { 255, 255, 255, 0.14 })
            local thumb_h = math.max(44, math.floor(body_h * (vis_rows / n_rows)))
            local frac = scroll / math.max(1, n_rows - vis_rows)
            D.rect(sb_x, body_y + math.floor((body_h - thumb_h) * frac), 6, thumb_h, { 250, 202, 46, 0.92 })
        end

        -- 5) Footer hint bar
        if not (type(D.full) == "function" and D.full()) then
            D.rect(pad_x, footer_y, inner_w, footer_h, { 11, 19, 22, 1.0 })
            D.text(tostring(snap.footer_hint or ""), W * 0.5, footer_y + 15, {
                size = 22,
                face = "condensed",
                align = "center",
                color = { 172, 200, 188, 0.95 },
                max_width = inner_w - 24,
            })
        end
    end

    local function fail_rt_to_2d(why: string)
        self.rt_failed = true
        self.render_snap.use_rt = false
        if self.rt.id ~= nil then
            self.rt_closing = true
        end
        if not self.rt_err_logged then
            self.rt_err_logged = true
            vise.log("[food_delivery] Vice Eats RT 3D no disponible (" .. why .. ") -> fallback HUD 2D compacto.")
        end
    end

    local function render_phone_rt(dt: number)
        if DrawKit == nil then
            fail_rt_to_2d("ui_kit_draw no cargado")
            return
        end
        if not self.draw_kit_inited then
            self.draw_kit_inited = true
            if type(DrawKit.phone_mode) == "function" then
                pcall(DrawKit.phone_mode, false)
            end
        end

        local e = find_handset()
        if e == nil then
            if not self.rt.attached and (self.clock - self.opened_at) < HAND_WAIT_S then
                return
            end
            if not is_phone_out() then
                return
            end
            fail_rt_to_2d("entidad del móvil no encontrada en mano")
            return
        end

        local rt = self.rt
        if rt.id ~= nil and rt.entity ~= e then
            if rt.attached and is_handle_valid(rt.entity) and type(rt.original) == "number" then
                set_entity_screen_rt(rt.entity, rt.original)
            end
            table.insert(self.old_rts, { id = rt.id, free_at = self.game_time.time + RT_SETTLE_S })
            rt = new_rt_state()
            self.rt = rt
        end

        if rt.id == nil then
            local ok_alloc, new_id = pcall(vise.native.call, "GRAPHICS::_ALLOCATE_RENDER_TARGET", "i32,i32,i32,b->i32", RT_W, RT_H, RT_FORMAT, false)
            if not (ok_alloc and type(new_id) == "number" and new_id > 0) then
                fail_rt_to_2d("ALLOCATE_RENDER_TARGET fallo: " .. tostring(new_id))
                return
            end
            rt.id = new_id
            rt.entity = e
        end

        if rt.draws >= WARM_DRAWS and not rt.attached then
            local orig = get_entity_screen_rt(e)
            if type(orig) ~= "number" or orig <= 0 or orig == rt.id then
                fail_rt_to_2d("pantalla original no valida: " .. tostring(orig))
                return
            end
            if not set_entity_screen_rt(e, rt.id) then
                fail_rt_to_2d("UPDATE_RENDER_TARGET_ON_ENTITY fallo")
                return
            end
            rt.original = orig
            rt.attached = true
        end

        local ok_def, default_rt = pcall(vise.native.call, "HUD::GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID", "->i32")
        if not (ok_def and type(default_rt) == "number") then
            fail_rt_to_2d("GET_DEFAULT_SCRIPT_RENDERTARGET_RENDER_ID fallo")
            return
        end

        DrawKit.begin_frame(dt)
        if DrawKit.backend() ~= "game" then
            DrawKit.end_frame()
            fail_rt_to_2d("backend ui_kit_draw=" .. tostring(DrawKit.backend()))
            return
        end

        local ow, oh = DrawKit.width(), DrawKit.height()
        DrawKit.set_screen(RT_W, RT_H)
        pcall(vise.native.call, "HUD::SET_TEXT_RENDER_ID", "i32->", rt.id)
        local ok_draw, err_draw = pcall(draw_phone_rt_page)
        pcall(vise.native.call, "HUD::SET_TEXT_RENDER_ID", "i32->", default_rt)
        DrawKit.set_screen(ow, oh)
        DrawKit.end_frame()

        rt.draws += 1
        if not ok_draw then
            fail_rt_to_2d("draw error: " .. tostring(err_draw))
        end
    end

    -- Re-mounts the Vice Eats home tile after switching between Jason and Lucia
    -- (prevents the native tile from vanishing on protagonist swap).
    local function watch_lead_switch()
        if self.phone_mount_state ~= "ready" or self.phone_app_id == nil or not vise.native.available() then
            return
        end
        local ok_p, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
        if not (ok_p and is_handle_valid(ped)) then
            return
        end
        local ok_m, model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u32", ped)
        if not (ok_m and type(model) == "number" and model ~= 0) then
            return
        end
        if self.lead.model == nil then
            self.lead.model = model
            return
        end
        if model == self.lead.model then
            self.lead.pending = nil
            return
        end
        if model ~= self.lead.pending then
            self.lead.pending = model
            self.lead.at = self.clock
            return
        end
        if (self.clock - self.lead.at) < LEAD_SETTLE_S or self.current_screen ~= nil or self.rt_closing or is_phone_out() then
            return
        end
        self.lead.model = model
        self.lead.pending = nil
        local old_id = self.phone_app_id
        self.phone_app_id = nil
        self.phone_mount_state = "pending"
        self.phone_mount_timer = 0.0
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        if type(g) == "table" and type(g.phone) == "table" and type(g.phone.app_remove) == "function" then
            pcall(g.phone.app_remove, old_id)
        end
        vise.log("[food_delivery] Vice Eats: cambio de protagonista detectado -> re-registrando icono en móvil.")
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
        return is_vk_down(VK_BACK) or is_vk_down(VK_R) or is_vk_down(VK_CONTROL) or is_vk_down(VK_RBUTTON) or is_pad_down("B", PAD_HASH_BACK)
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
            snap.use_rt = false
            snap.rows = {}
            return
        end

        local use_rt = (self.opened_from_phone == true) and (not self.rt_failed) and (DrawKit ~= nil)
        local st = get_job_state()
        local is_idle = st == "IDLE"
        local mode_lbl = T(if CFG.GAMEPLAY_MODE == "chill" then "mode_chill_name" else "mode_realistic_name")
        local status_str = if is_idle then T("app_status_offline") else T("app_status_online")
        local is_pad = State.last_input_device == "pad"

        snap.visible = true
        snap.use_rt = use_rt
        snap.in_hand = false
        snap.screen = self.current_screen
        snap.online = not is_idle
        snap.status_text = status_str
        snap.rect_nx, snap.rect_ny, snap.rect_nw, snap.rect_nh =
            COMPACT_F11_RECT.x, COMPACT_F11_RECT.y, COMPACT_F11_RECT.w, COMPACT_F11_RECT.h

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
        snap.footer_hint = if is_pad then "A Select  ·  B Back" else "ENTER Select  ·  R / BKSP Back"

        if use_rt then
            register_rt_glyphs(snap)
        end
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
        if self.rt.id ~= nil then
            self.rt_closing = true
        end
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
        self.opened_at = self.clock
        self.phone_away.active = false
        local phone_open = is_phone_out()
        self.opened_from_phone = (source ~= "hotkey" and source ~= "gamepad") or phone_open
        self.saw_phone_open = phone_open
        self.rt_failed = false
        self.wait_accept_release = true
        self.prev_accept = true
        self.prev_back = is_back_down()
        self.nav_dir = 0
        self.nav_repeat_timer = 0.0

        -- Reopened while the previous handset screen was still settling back: reuse our RT cleanly
        if self.opened_from_phone and self.rt_closing and self.rt.id ~= nil then
            self.rt_closing = false
            if self.rt.restoring then
                self.rt.attached = false
            end
            self.rt.restoring = false
            self.rt.settle = nil
        end

        if self.opened_from_phone then
            sync_phone_overlay(true)
        else
            sync_phone_overlay(false)
        end
        App.play_phone_sound()
        self.build_screen("home", false)
        vise.log(string.format(
            "[food_delivery] Vice Eats abierto (source=%s, from_phone=%s, use_rt=%s, phone_open=%s, state=%s)",
            source,
            tostring(self.opened_from_phone),
            tostring(self.render_snap.use_rt),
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
        local sel_count = 0
        for _, r in ipairs(self.rows) do
            if r ~= nil and r.selectable then
                sel_count += 1
            end
        end
        -- En pantallas informativas con 0 o 1 fila seleccionable (p. ej. Estadísticas),
        -- Arriba/Abajo desplaza la lista para poder leer todas las filas sin quedar bloqueado abajo.
        if sel_count < 2 then
            local vis_rows = if self.render_snap.use_rt then 5 else 7
            local max_scroll = math.max(0, n - vis_rows)
            local next_scroll = math.clamp((self.scroll or 0) + delta, 0, max_scroll)
            if next_scroll ~= self.scroll then
                self.scroll = next_scroll
                App.play_phone_sound()
                sync_render_snap()
            end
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
            if is_phone_out() and (opened == true or matches_our_tile(opened) or (type(opened) == "number" and opened > 0)) then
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
    -- Pure-Lua 2D HUD Fallback Renderer (`vise.ui.on_hud` — ZERO natives)
    -- Only draws when opened via F11 / gamepad shortcut (phone put away) or RT fallback.
    -- When opened from the in-game phone, 100% of rendering goes onto the 3D handset RT.
    -- ------------------------------------------------------------------------
    local function render_phone_hud()
        if self.unloaded then
            return
        end
        local snap = self.render_snap
        if not snap.visible or snap.use_rt then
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

        local sel_count_2d = 0
        for _, r in ipairs(rows) do
            if r ~= nil and r.selectable == true then
                sel_count_2d += 1
            end
        end

        local scroll = snap.scroll or 0
        if sel_count_2d >= 2 then
            if snap.selected <= scroll then
                scroll = math.max(0, snap.selected - 1)
            elseif snap.selected > scroll + vis_rows then
                scroll = snap.selected - vis_rows
            end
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

        local moved = game_moved()
        if moved then
            watch_lead_switch()
            if self.rt_closing and give_back_rt() then
                self.rt_closing = false
            end
            free_old_rts()
        end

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
                if moved and self.opened_from_phone and not self.rt_failed then
                    render_phone_rt(dt)
                end
            end
        else
            Hud.stats_panel_open = false
            -- Ventana acotada tras cerrar (máx 0.30 s, nunca bloqueada indefinidamente)
            if self.clock < self.block_until then
                disable_phone_and_gameplay_controls()
            end
        end
    end

    function self.unload()
        self.unloaded = true
        self.phone_away.active = false
        close_internal(false)
        sync_phone_overlay(false)
        -- Restaurar de inmediato el Render Target original del teléfono al descargar el script
        if self.rt.id ~= nil then
            local was_attached = self.rt.attached
            if was_attached and is_handle_valid(self.rt.entity) and type(self.rt.original) == "number" then
                set_entity_screen_rt(self.rt.entity, self.rt.original)
            end
            if not was_attached or not is_handle_valid(self.rt.entity) then
                free_rt(self.rt.id)
            end
            self.rt = new_rt_state()
        end
        for _, old in ipairs(self.old_rts) do
            free_rt(old.id)
        end
        table.clear(self.old_rts)
        self.rt_closing = false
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
