--!strict
-- ============================================================================
-- Food Delivery Mod — VICE EATS Phone App Module
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_app.luau
--
-- Phone Integration Investigation (VISE 1.1 / GTA VI 1.0.2.1):
--   OPTION A (Native GTA VI Phone Home-Screen Tile) IS SUPPORTED in VISE 1.1!
--   Verified live in `vise.log` & `scripts/lib/phone_comms.luau`:
--     - `vise.gameui.picture_rgba("vice_eats_icon", 32, 32, rgba_buf)`
--     - `vise.gameui.phone.app_add("vice_eats", "Vice Eats", icon_key)`
--     - `vise.gameui.phone.app_poll(app_id)` (fires when player taps the tile)
--     - `vise.gameui.phone.app_remove(app_id)` (clean unmount on script unload)
--     - `VISE::_PHONE_PLAY_SOUND("u32->b", 0x175D347A)` (native notification chime)
--   Interactive screens use 100% native `GameUI.menu` + `GameUI.hint` (ZERO
--   custom `vise.ui.draw_rect` overlays; works with keyboard & PS5/Xbox pads).
--   Automatic OPTION B fallback: if `vise.gameui.phone` is unavailable on a host,
--   the exact same app opens cleanly via F11 (`STATS_PANEL_KEY_PC`) or optional
--   gamepad shortcut (`LB + DPAD_DOWN`).
-- ============================================================================

local WorldNav = require("world_nav")
local GameUI = require("game_ui")

local App = {}

local PHONE_SOUND_CUE = 0x175D347A
local OVERLAY_TOKEN = 91042
local APP_TILE_ID = "vice_eats"
local APP_TILE_LABEL = "Vice Eats"
local MOUNT_RETRY_SECONDS = 2.5
local OPEN_APP_COOLDOWN_S = 0.45 -- debounce estricto para impedir cualquier doble apertura seguida
local MENU_INPUT_GUARD_S = 0.25 -- cooldown de seguridad al abrir cada pantalla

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

-- ============================================================================
-- 1) Procedural 32x32 RGBA Icon for GTA VI's Native Phone Home Grid
--    (Emerald green rounded tile with golden delivery bag + white highlight)
-- ============================================================================
local function build_vice_eats_icon_rgba(): buffer
    local w, h = 32, 32
    local buf = buffer.create(w * h * 4)
    for y = 0, h - 1 do
        for x = 0, w - 1 do
            local off = (y * w + x) * 4
            -- Rounded square mask (radius 6 px)
            local dx = math.max(0, math.max(6 - x, x - 25))
            local dy = math.max(0, math.max(6 - y, y - 25))
            local inside = (dx * dx + dy * dy) <= 36
            if not inside then
                buffer.writeu8(buf, off, 0)
                buffer.writeu8(buf, off + 1, 0)
                buffer.writeu8(buf, off + 2, 0)
                buffer.writeu8(buf, off + 3, 0)
            else
                -- Vertical emerald gradient background
                local t = y / 31.0
                local r = math.floor(18 + t * 10)
                local g = math.floor(168 - t * 38)
                local b = math.floor(96 - t * 22)

                -- Bag handle (gold arch at top)
                local is_handle = (y >= 7 and y <= 11) and (x == 12 or x == 13 or x == 18 or x == 19)
                    or (y >= 6 and y <= 7 and x >= 12 and x <= 19)
                -- Bag body (warm white / cream rectangle)
                local is_bag = (y >= 11 and y <= 24) and (x >= 9 and x <= 22)
                -- Gold accent stripe / lightning chevron across bag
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
-- 2) Runtime Instance (decoupled Logic + Native Phone Bridge + GameUI.menu UI)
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
        mode = "option_b_menu", -- upgraded to "option_a_native_phone" when home tile mounts
        phone_app_id = nil,
        phone_icon_key = nil,
        phone_mount_state = "pending", -- "pending" | "ready" | "fallback"
        phone_mount_timer = 0.0,
        phone_status_logged = false,
        phone_overlay_on = false,
        opened_from_phone = false,
        saw_phone_open = false,
        open_cooldown = 0.0,
        menu_guard_timer = 0.0,
        current_screen = nil, -- nil | "home" | "board" | "active" | "stats" | "settings"
        offers = {},
        prev_pad_combo = false,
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
            self.mode = "option_b_menu"
            if not self.phone_status_logged then
                self.phone_status_logged = true
                vise.log("[food_delivery] Vice Eats: puente móvil nativo no presente -> usando Opción B (GameUI.menu + F11).")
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
                self.mode = "option_b_menu"
                if not self.phone_status_logged then
                    self.phone_status_logged = true
                    vise.log("[food_delivery] Vice Eats: picture_rgba rechazado (" .. tostring(why) .. ") -> Opción B activa.")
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
                    "[food_delivery] Vice Eats: Opción A activa — icono nativo registrado en el móvil de GTA VI (app_id=%d, atajo respaldo F11).",
                    id
                ))
            end
            return
        end
        if ok_add and reason_is_unavailable(why) then
            return
        end

        self.phone_mount_state = "fallback"
        self.mode = "option_b_menu"
        if not self.phone_status_logged then
            self.phone_status_logged = true
            vise.log("[food_delivery] Vice Eats: app_add rechazado (" .. tostring(why) .. ") -> usando Opción B (GameUI.menu + F11).")
        end
    end

    local function sync_phone_overlay(active: boolean)
        if active == self.phone_overlay_on then
            return
        end
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        if type(g) == "table" and type(g.phone) == "table" and type(g.phone.overlay_set) == "function" then
            if active then
                pcall(g.phone.overlay_set, OVERLAY_TOKEN, true, APP_TILE_LABEL)
            else
                pcall(g.phone.overlay_set, OVERLAY_TOKEN, false)
            end
        end
        self.phone_overlay_on = active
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

    local function is_native_phone_open(): boolean
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        if type(g) == "table" and type(g.phone) == "table" and type(g.phone.is_open) == "function" then
            local ok_o, is_o = pcall(g.phone.is_open)
            return ok_o and is_o == true
        end
        return false
    end

    -- Abre SIEMPRE el menú principal de Vice Eats directamente en este tick (sin CLEAR_PED_TASKS ni esperas a phone_open==false)
    function self.open_home_menu()
        self.open_screen("home")
    end

    function self.open_app(source: string)
        if self.current_screen ~= nil or self.open_cooldown > 0.0 then
            return
        end
        self.open_cooldown = OPEN_APP_COOLDOWN_S
        vise.log(string.format(
            "[food_delivery] Vice Eats open_app(source=%s, state=%s, phone_app_id=%s, phone_open=%s)",
            source,
            get_job_state(),
            tostring(self.phone_app_id),
            tostring(is_native_phone_open())
        ))
        App.play_phone_sound()
        self.opened_from_phone = source ~= "hotkey" and source ~= "gamepad"
        self.saw_phone_open = false
        sync_phone_overlay(false)
        self.open_home_menu()
    end

    local function poll_native_phone_tile(dt: number)
        if self.menu_guard_timer > 0.0 then
            self.menu_guard_timer = math.max(0.0, self.menu_guard_timer - dt)
        end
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

        -- Disparador único verificado: `vise.gameui.phone.app_poll(app_id)` (sin duplicar con selected_app)
        local ok_p, opened, err_p = pcall(g.phone.app_poll, self.phone_app_id)
        if ok_p and opened ~= nil and opened ~= false and opened ~= 0 then
            vise.log(string.format(
                "[food_delivery] Vice Eats app_poll(%s) -> type=%s val=%s err=%s",
                tostring(self.phone_app_id),
                type(opened),
                tostring(opened),
                tostring(err_p)
            ))
            if opened == true or matches_our_tile(opened) or (type(opened) == "number" and opened > 0) then
                self.open_app("phone_app_poll")
            end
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

        -- Ordenar tiendas por distancia 2D y elegir 3 distintas del entorno más cercano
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
            -- Siempre incluir la tienda más cercana como oferta #1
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
            table.insert(tags, "[" .. T("app_tag_double") .. "]")
        end
        if offer.is_vip then
            table.insert(tags, "[" .. T("hud_badge_vip") .. "]")
        end
        local m = offer.mod1 or offer.mod2
        if m == "silent" then
            table.insert(tags, "[" .. T("hud_badge_silent") .. "]")
        elseif m == "urgent" then
            table.insert(tags, "[" .. T("hud_badge_urgent") .. "]")
        elseif m == "curbside" then
            table.insert(tags, "[" .. T("hud_badge_curbside") .. "]")
        end
        local env_b = State.world_mod.format_env_badge(T, offer.env_key, offer.env_pct)
        if type(env_b) == "string" and #env_b > 0 then
            table.insert(tags, "[" .. env_b .. "]")
        end
        return if #tags > 0 then (" " .. table.concat(tags, " ")) else ""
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
    -- Native UI Layer (`GameUI.menu` — App completa Vice Eats, sin auto-inicio)
    --   home     -> Resumen (Estado/Modo + Rango/XP/$) + Pedidos / Turno / Perfil / Ajustes / Cancelar
    --   board    -> 3 ofertas reales cercanas + Actualizar + Volver
    --   active   -> Parada, destino, integridad, tiempo, modificador + Re-marcar GPS + Volver
    --   stats    -> Rango y progreso, XP, entregas, perfectas, racha, turno/total + Volver
    --   settings -> Modo + 5 interruptores en vivo (daño, timer, uniforme, furgoneta, NPC) + Reemplazo + Volver
    -- ------------------------------------------------------------------------
    function self.close()
        self.current_screen = nil
        self.menu_guard_timer = 0.0
        self.opened_from_phone = false
        self.saw_phone_open = false
        Hud.stats_panel_open = false
        GameUI.close_menu()
        sync_phone_overlay(false)
    end

    function self.go_back()
        if self.current_screen ~= nil and self.current_screen ~= "home" then
            self.open_screen("home")
        else
            self.close()
        end
    end

    function self.open_screen(screen_name: string)
        self.current_screen = screen_name
        self.menu_guard_timer = MENU_INPUT_GUARD_S
        local st = get_job_state()
        local is_idle = st == "IDLE"
        local is_between = st == "go_to_next_pickup"
        local is_delivering = (not is_idle) and (not is_between)

        local rows: { string } = {}
        local actions: { [number]: () -> () } = {}

        local function add_row(label: string, fn: (() -> ())?)
            table.insert(rows, label)
            if fn ~= nil then
                actions[#rows] = fn
            end
        end

        if screen_name == "home" then
            local status_str = if is_idle then T("app_status_offline") else T("app_status_online")
            local mode_lbl = T(if CFG.GAMEPLAY_MODE == "chill" then "mode_chill_name" else "mode_realistic_name")
            local cur_rank = Prog.get_current_rank()

            -- Filas 1 y 2: cabecera / resumen informativo (nunca inician misión al pulsar por inercia)
            add_row(string.format("%s · %s · %s", T("app_title"), status_str, mode_lbl), function()
                self.open_screen("stats")
            end)
            add_row(
                T("app_home_summary", L10n.get_rank_name(cur_rank), Prog.progression.reputation, Prog.progression.totalEarnings, Prog.progression.completedDeliveries),
                function()
                    self.open_screen("stats")
                end
            )

            if is_idle or is_between then
                add_row(T("app_btn_job_board"), function()
                    self.generate_offers()
                    self.open_screen("board")
                end)
                if is_idle then
                    add_row(T("app_btn_go_online"), function()
                        self.close()
                        self.go_online()
                    end)
                else
                    add_row(T("app_btn_go_offline"), function()
                        self.close()
                        self.go_offline()
                    end)
                end
            else
                add_row(T("app_btn_active_order"), function()
                    self.open_screen("active")
                end)
            end

            add_row(T("app_btn_stats"), function()
                self.open_screen("stats")
            end)
            add_row(T("app_btn_settings"), function()
                self.open_screen("settings")
            end)

            if is_delivering then
                add_row(T("app_btn_cancel_order"), function()
                    self.close()
                    self.cancel_active_order()
                end)
            end

        elseif screen_name == "board" then
            local offers = if #self.offers > 0 then self.offers else self.generate_offers()
            for _, offer in ipairs(offers) do
                local line = string.format(
                    "%s · %.1f km · ~$%d%s",
                    offer.store.name,
                    offer.store_dist_km,
                    offer.est_pay,
                    format_offer_tags(offer)
                )
                add_row(line, function()
                    self.close()
                    self.accept_offer(offer)
                end)
            end
            add_row(T("app_btn_refresh_offers"), function()
                App.play_phone_sound()
                self.generate_offers()
                self.open_screen("board")
            end)
            add_row(T("app_btn_back"), function()
                self.open_screen("home")
            end)

        elseif screen_name == "active" then
            local j = get_active_job()
            local ctx = if j ~= nil and type(j.context) == "function" then j:context() else nil
            local ri = State.active_route_info
            local s_idx = if ri ~= nil then (ri.stop_index or 1) else 1
            local s_tot = if ri ~= nil then (ri.total_stops or 1) else 1
            local dest_name = if State.active_dest_ref ~= nil then State.active_dest_ref.name else "-"
            add_row(T("app_active_stop", s_idx, s_tot, dest_name), nil)

            if CFG.is_cargo_damage_active() then
                local pct = math.clamp(math.floor(((if ctx ~= nil then ctx.data.cargo_integrity else Hud.cargo_hud_integrity) or 100.0) + 0.5), 0, 100)
                add_row(string.format("%s: %d%%", T("hud_cargo"), pct), nil)
            end
            if CFG.is_timer_active() then
                add_row(string.format("%s: %s", T("hud_time"), Hud.format_mmss(Hud.timer_hud_remaining_s or 0)), nil)
            end
            local mod_name = if ri ~= nil and ri.modifier ~= nil then tostring(ri.modifier) else "none"
            if mod_name == "silent" then
                add_row(T("toast_mod_silent_title"), nil)
            elseif mod_name == "urgent" then
                add_row(T("toast_mod_urgent_title"), nil)
            elseif mod_name == "curbside" then
                add_row(T("toast_mod_curbside_title"), nil)
            end

            add_row(T("app_btn_remark_gps"), function()
                self.close()
                self.remark_gps()
            end)
            add_row(T("app_btn_back"), function()
                self.open_screen("home")
            end)

        elseif screen_name == "stats" then
            local cur_rank = Prog.get_current_rank()
            local next_rank = Prog.get_next_rank(cur_rank)
            local next_str = if next_rank ~= nil
                then T("stats_next_rank", L10n.get_rank_name(next_rank), Prog.progression.completedDeliveries, next_rank.minDeliveries)
                else T("stats_max_rank")
            add_row(string.format("%s: %s · %s", T("stats_rank"), L10n.get_rank_name(cur_rank), next_str), nil)
            local perks = State.world_mod.get_rank_perks(cur_rank.id)
            add_row(T(perks.perk_key), nil)
            add_row(string.format("%s: %d XP", T("stats_xp"), Prog.progression.reputation), nil)
            add_row(T("app_stats_deliveries_row", Prog.progression.completedDeliveries, Prog.progression.perfectDeliveries), nil)
            add_row(string.format("%s: %d / %d", T("stats_streak"), Prog.progression.streak, Prog.progression.bestStreak), nil)
            add_row(T("app_stats_earnings_row", State.shift_earnings, Prog.progression.totalEarnings), nil)
            add_row(T("app_btn_back"), function()
                self.open_screen("home")
            end)

        else -- "settings"
            local function yn(v: boolean): string
                return T(if v then "app_yes" else "app_no")
            end
            local mode_lbl = T(if CFG.GAMEPLAY_MODE == "chill" then "mode_chill_name" else "mode_realistic_name")
            add_row(T("app_mode_row", mode_lbl), function()
                self.toggle_gameplay_mode()
                self.open_screen("settings")
            end)
            add_row(T("app_set_cargo_dmg", yn(CFG.is_cargo_damage_active())), function()
                self.toggle_cfg_bool("ENABLE_CARGO_DAMAGE")
                self.open_screen("settings")
            end)
            add_row(T("app_set_timer", yn(CFG.is_timer_active())), function()
                self.toggle_cfg_bool("ENABLE_DELIVERY_TIMER")
                self.open_screen("settings")
            end)
            add_row(T("app_set_uniform", yn(CFG.ENABLE_WORK_UNIFORM == true)), function()
                self.toggle_cfg_bool("ENABLE_WORK_UNIFORM")
                self.open_screen("settings")
            end)
            add_row(T("app_set_work_veh", yn(CFG.ENABLE_WORK_VEHICLE == true)), function()
                self.toggle_cfg_bool("ENABLE_WORK_VEHICLE")
                self.open_screen("settings")
            end)
            add_row(T("app_set_customer_npc", yn(CFG.ENABLE_CUSTOMER_NPC == true)), function()
                self.toggle_cfg_bool("ENABLE_CUSTOMER_NPC")
                self.open_screen("settings")
            end)
            local ped = Entity.get_player_ped()
            if CFG.ENABLE_WORK_VEHICLE and ped ~= nil and not Entity.is_player_in_any_vehicle(ped) then
                add_row(T("app_btn_replace_van"), function()
                    self.close()
                    self.request_van_replacement()
                end)
            end
            add_row(T("app_btn_back"), function()
                self.open_screen("home")
            end)
        end

        GameUI.close_menu()
        local ok, menu_err = GameUI.menu(rows, {
            on_select = function(row_idx: number)
                -- Guard de 0.25 s para que el toque que abrió el icono en el móvil jamás active una fila por inercia
                if self.menu_guard_timer > 0.0 then
                    self.open_screen(screen_name)
                    return
                end
                local fn = actions[row_idx]
                if fn ~= nil then
                    fn()
                elseif screen_name ~= "home" then
                    self.open_screen("home")
                else
                    self.open_screen("home")
                end
            end,
            on_cancel = function()
                Hud.stats_close_guard_pad = true
                if screen_name ~= "home" then
                    self.open_screen("home")
                else
                    self.close()
                end
            end,
        })
        Hud.stats_panel_open = ok == true
        vise.log(string.format(
            "[food_delivery] Vice Eats GameUI.menu screen=%s ok=%s rows=%d phone_open=%s err=%s",
            screen_name,
            tostring(ok),
            #rows,
            tostring(is_native_phone_open()),
            tostring(menu_err)
        ))
        if not ok then
            self.current_screen = nil
            sync_phone_overlay(false)
        end
    end

    function self.toggle(source: string?)
        if Hud.stats_panel_open or GameUI.is_menu_open() then
            self.close()
        else
            self.open_app(source or "hotkey")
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

    function self.tick(dt: number)
        try_mount_native_phone_tile(dt)
        poll_native_phone_tile(dt)
        if not Hud.stats_panel_open and self.current_screen ~= nil and not GameUI.is_menu_open() then
            self.current_screen = nil
            sync_phone_overlay(false)
        end
    end

    function self.unload()
        self.close()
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
