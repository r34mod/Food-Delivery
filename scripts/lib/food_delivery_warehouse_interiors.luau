--!strict
-- ============================================================================
-- Food Delivery Mod — Vice Eats Logistics: Warehouse Interiors Module
-- Module: scripts/lib/food_delivery_warehouse_interiors.luau
--
-- Features:
--   - 100% pure Luau for VISE 1.1 / GTA VI 1.0.2.1 (ZERO external dependencies)
--   - 3 verified real GTA VI physical garage/warehouse interiors (Tier 1/2/3)
--   - Safe fade-out / stream-wait / fade-in transition using HUD `draw_rect`
--     (never leaves a stuck camera black screen on script reload/unload)
--   - Real collision & interior readiness checks (`HAS_COLLISION_LOADED_AROUND_ENTITY`
--     + `INTERIOR::IS_INTERIOR_READY`) + `PIN_INTERIOR_IN_MEMORY` / `UNPIN_INTERIOR`
--   - Post-landing anti-fall watchdog (2.5 s, up to 2 rescues, then safe exterior
--     recovery) inspired by Kerosene's MIT landing pattern
--   - Optional lightweight interior logistics props (verified models only,
--     non-blocking tracked spawn, strict cleanup on exit/abort/unload)
--   - Localized native context prompts (ES/EN/FR/PT/DE): Enter, Exit,
--     Logistics Terminal (F9), and direct Start Logistics Route (5/5)
-- ============================================================================

local WorldNav = require("world_nav")
local ViseHelpers = require("vise_helpers")

local WarehouseInteriors = {}

local IS_INTERIOR_READY_HASH = "0x2BA240376BEA9F2D" -- INTERIOR::IS_INTERIOR_READY (i32->b)
local CAM_CUT_RELATIVE_HASH = "0x19A22EB794602C16" -- CAM::_CUT_GAMEPLAY_CAM_TO_RELATIVE_HEADING_AND_PITCH (f32,f32->)

local FADE_OUT_S = 0.25
local STREAM_MIN_S = 0.30
local STREAM_MAX_S = 3.50
local FADE_IN_S = 0.30
local WATCHDOG_DURATION_S = 2.50
local WATCHDOG_RESCUE_HOLD_S = 0.70
local WATCHDOG_FALL_TOLERANCE_M = 0.65
local WATCHDOG_MAX_RESCUES = 2
local PROP_SPAWN_TIMEOUT_S = 1.00
local EXTERIOR_ENTER_RADIUS_M = 3.50

export type InteriorPropSpec = {
    model: string,
    x: number,
    y: number,
    z: number,
    hdg: number,
}

export type WarehouseInteriorSpec = {
    name: string,
    spawn_x: number,
    spawn_y: number,
    spawn_z: number,
    spawn_hdg: number,
    exit_x: number,
    exit_y: number,
    exit_z: number,
    exit_radius: number,
    desk_x: number,
    desk_y: number,
    desk_z: number,
    desk_radius: number,
    dispatch_x: number,
    dispatch_y: number,
    dispatch_z: number,
    dispatch_radius: number,
    max_radius_m: number,
    props: { InteriorPropSpec },
}

-- 3 interiores físicos reales de garajes/naves industriales verificados en GTA VI 1.0.2.1:
--   Tier 1: Canal Yard Garage  | Tier 2: Foundry Garage  | Tier 3: Tandem Garage (doble bahía)
WarehouseInteriors.INTERIORS_BY_TIER = {
    [1] = {
        name = "Canal Yard Depot Interior",
        spawn_x = -1366.79,
        spawn_y = -378.48,
        spawn_z = 4.05,
        spawn_hdg = 2.40,
        exit_x = -1364.80,
        exit_y = -376.60,
        exit_z = 4.05,
        exit_radius = 2.4,
        desk_x = -1369.25,
        desk_y = -379.58,
        desk_z = 4.05,
        desk_radius = 2.4,
        dispatch_x = -1366.40,
        dispatch_y = -380.60,
        dispatch_z = 4.05,
        dispatch_radius = 2.2,
        max_radius_m = 45.0,
        props = {
            { model = "prop_am_box_cardboard_sahara_02a_carry", x = -1366.95, y = -381.10, z = 4.05, hdg = 0.40 },
            { model = "prop_am_ld_box_csc_mlm_dlvr1", x = -1365.95, y = -381.15, z = 4.05, hdg = 1.90 },
        },
    },
    [2] = {
        name = "Foundry Logistics Interior",
        spawn_x = -347.11,
        spawn_y = 1709.13,
        spawn_z = 3.84,
        spawn_hdg = 1.05,
        exit_x = -344.20,
        exit_y = 1708.10,
        exit_z = 3.84,
        exit_radius = 2.5,
        desk_x = -348.79,
        desk_y = 1708.18,
        desk_z = 3.84,
        desk_radius = 2.5,
        dispatch_x = -346.60,
        dispatch_y = 1711.60,
        dispatch_z = 3.84,
        dispatch_radius = 2.4,
        max_radius_m = 45.0,
        props = {
            { model = "prop_am_box_cardboard_sahara_02a_carry", x = -347.15, y = 1712.15, z = 3.84, hdg = 0.25 },
            { model = "prop_am_ld_box_csc_mlm_dlvr1", x = -346.20, y = 1712.10, z = 3.84, hdg = 1.35 },
            { model = "prop_am_crate_beer_pisswasser_01b_carry", x = -349.30, y = 1708.65, z = 3.84, hdg = 0.90 },
        },
    },
    [3] = {
        name = "Tandem Flagship Hub Interior",
        spawn_x = 1661.24,
        spawn_y = 447.45,
        spawn_z = 3.02,
        spawn_hdg = 1.35,
        exit_x = 1657.20,
        exit_y = 446.10,
        exit_z = 3.02,
        exit_radius = 2.6,
        desk_x = 1659.90,
        desk_y = 446.06,
        desk_z = 3.02,
        desk_radius = 2.5,
        dispatch_x = 1662.90,
        dispatch_y = 449.20,
        dispatch_z = 3.02,
        dispatch_radius = 2.6,
        max_radius_m = 45.0,
        props = {
            { model = "prop_am_box_cardboard_sahara_02a_carry", x = 1663.45, y = 449.70, z = 3.02, hdg = 0.50 },
            { model = "prop_am_ld_box_csc_mlm_dlvr1", x = 1662.45, y = 449.85, z = 3.02, hdg = 1.85 },
            { model = "prop_am_crate_beer_pisswasser_01b_carry", x = 1663.60, y = 448.75, z = 3.02, hdg = 1.15 },
            { model = "prop_am_food_bag_hotbox_01a", x = 1660.35, y = 445.55, z = 3.02, hdg = 2.40 },
        },
    },
} :: { [number]: WarehouseInteriorSpec }

local function finite(v: any): boolean
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function safe_list(t: any): { any }
    if type(t) == "table" then
        return t
    end
    return {}
end

local function is_model_valid_safe(model_name: string): boolean
    if not vise.native.available() or vise.native.resolve("STREAMING::IS_MODEL_VALID") == nil then
        return false
    end
    local h64 = ViseHelpers.model_hash64(model_name)
    if h64 == nil or #h64 <= 2 then
        return false
    end
    local ok, valid = pcall(vise.native.call, "STREAMING::IS_MODEL_VALID", "u64->b", h64)
    return ok and valid == true
end

local function get_interior_at_coords_safe(x: number, y: number, z: number): number
    if not vise.native.available() or vise.native.resolve("INTERIOR::GET_INTERIOR_AT_COORDS") == nil then
        return 0
    end
    local ok, iid = pcall(vise.native.call, "INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
    if ok and type(iid) == "number" and iid ~= 0 then
        return iid
    end
    return 0
end

local function is_interior_ready_safe(iid: number): boolean
    if iid == 0 or not vise.native.available() then
        return true
    end
    local target = if vise.native.resolve("INTERIOR::IS_INTERIOR_READY") ~= nil
        then "INTERIOR::IS_INTERIOR_READY"
        else IS_INTERIOR_READY_HASH
    local ok, ready = pcall(vise.native.call, target, "i32->b", iid)
    if ok and type(ready) == "boolean" then
        return ready
    end
    -- Si la native no responde en este runner, no bloquear la transición hasta timeout
    return true
end

local function has_collision_loaded_safe(ped: any): boolean?
    if not vise.native.available() or vise.native.resolve("ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY") == nil then
        return nil
    end
    local ok, loaded = pcall(vise.native.call, "ENTITY::HAS_COLLISION_LOADED_AROUND_ENTITY", "h->b", ped)
    if ok and type(loaded) == "boolean" then
        return loaded
    end
    return nil
end

local function zero_entity_velocity_safe(ped: any)
    if not vise.native.available() or vise.native.resolve("ENTITY::SET_ENTITY_VELOCITY") == nil then
        return
    end
    pcall(vise.native.call, "ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ped, 0.0, 0.0, 0.0)
end

local function get_entity_heading_safe(ped: any): number
    if not vise.native.available() or vise.native.resolve("ENTITY::GET_ENTITY_HEADING") == nil then
        return 0.0
    end
    local ok, hdg = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    if ok and finite(hdg) then
        return hdg
    end
    return 0.0
end

local function cut_camera_forward_safe()
    if not vise.native.available() then
        return
    end
    pcall(vise.native.call, CAM_CUT_RELATIVE_HASH, "f32,f32->", 0.0, -0.08)
end

local function prompt_label(lang: string, kind: string): string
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
    elseif kind == "dispatch" then
        if lang == "es" then return "INICIAR RUTA LOGÍSTICA (5/5)"
        elseif lang == "fr" then return "DÉMARRER ROUTE LOGISTIQUE (5/5)"
        elseif lang == "pt" then return "INICIAR ROTA LOGÍSTICA (5/5)"
        elseif lang == "de" then return "LOGISTIK-ROUTE STARTEN (5/5)"
        else return "START LOGISTICS ROUTE (5/5)" end
    else -- "desk"
        if lang == "es" then return "TERMINAL LOGÍSTICO (F9)"
        elseif lang == "fr" then return "TERMINAL LOGISTIQUE (F9)"
        elseif lang == "pt" then return "TERMINAL LOGÍSTICO (F9)"
        elseif lang == "de" then return "LOGISTIK-TERMINAL (F9)"
        else return "LOGISTICS TERMINAL (F9)" end
    end
end

local function recovery_notice(lang: string): (string, string)
    if lang == "es" then
        return "Vice Eats Logistics", "El suelo del interior tardó en cargar; te devolvimos a la entrada."
    elseif lang == "fr" then
        return "Vice Eats Logistics", "Le sol intérieur n'a pas chargé à temps ; retour à l'entrée."
    elseif lang == "pt" then
        return "Vice Eats Logistics", "O piso interior demorou a carregar; retornamos você à entrada."
    elseif lang == "de" then
        return "Vice Eats Logistics", "Der Innenboden lud nicht rechtzeitig; zurück zum Eingang."
    else
        return "Vice Eats Logistics", "Interior floor failed to stabilize; returned safely outside."
    end
end

-- ============================================================================
-- Constructor
-- ============================================================================
function WarehouseInteriors.new(deps: {
    catalog: { any },
    owned: { [string]: boolean },
    find_wh_by_id: (string) -> any,
    Hud: any,
    Entity: any,
    L10n: any,
    get_job: () -> any,
    is_dashboard_open: () -> boolean,
    on_open_terminal: () -> (),
    on_start_logistics_route: (any) -> (),
    play_ui_chime: () -> (),
    disable_gameplay_controls: () -> (),
})
    local catalog = deps.catalog
    local owned = deps.owned
    local find_wh_by_id = deps.find_wh_by_id
    local Hud = deps.Hud
    local Entity = deps.Entity
    local L10n = deps.L10n
    local get_job = deps.get_job
    local is_dashboard_open = deps.is_dashboard_open
    local on_open_terminal = deps.on_open_terminal
    local on_start_logistics_route = deps.on_start_logistics_route
    local play_ui_chime = deps.play_ui_chime
    local disable_gameplay_controls = deps.disable_gameplay_controls

    local self: any = {
        unloaded = false,
        inside_wh_id = nil :: string?,
        inside_tier = 1,
        prompt_owned = false,
        fade_alpha = 0.0,
        pinned_interior_id = nil :: number?,
        focus_set = false,
        ped_frozen = false,

        -- Active transition state machine (`fade_out` -> `stream_wait` -> `fade_in`)
        fade_tx = nil :: {
            phase: "fade_out" | "stream_wait" | "fade_in",
            timer: number,
            stream_started: boolean,
            probe_stable_s: number,
            tx: number,
            ty: number,
            tz: number,
            hdg: number,
            origin_x: number,
            origin_y: number,
            origin_z: number,
            origin_hdg: number,
            entering_wh_id: string?,
            entering_tier: number?,
            target_interior_id: number,
            on_complete: (() -> ())?,
        }?,

        -- Post-landing anti-fall watchdog (2.5 s, max 2 rescues)
        watchdog = nil :: {
            timer: number,
            was_entering: boolean,
            safe_x: number,
            safe_y: number,
            safe_z: number, -- ped root Z (floor + 1.0 when exact ground known)
            floor_z: number, -- floor surface Z for fall threshold
            safe_hdg: number,
            origin_x: number,
            origin_y: number,
            origin_z: number,
            origin_hdg: number,
            rescues: number,
            rescue_hold_s: number,
        }?,

        -- Interior decorative props (only spawned while inside, always cleaned up)
        spawned_props = {} :: { string },
        pending_prop_tasks = {} :: { { task: any, spec: InteriorPropSpec } },
        stale_prop_tasks = {} :: { any },
    }

    local function hide_owned_prompt()
        if self.prompt_owned then
            Hud.hide_context_prompt()
            self.prompt_owned = false
        end
    end

    local function clear_focus_safe()
        if self.focus_set then
            self.focus_set = false
            if vise.native.available() and vise.native.resolve("STREAMING::CLEAR_FOCUS") ~= nil then
                pcall(vise.native.call, "STREAMING::CLEAR_FOCUS", "->")
            end
        end
    end

    local function set_ped_frozen_safe(frozen: boolean)
        local ped = Entity.get_player_ped()
        if ped ~= nil and vise.native.available() and vise.native.resolve("ENTITY::FREEZE_ENTITY_POSITION") ~= nil then
            pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ped, frozen)
            self.ped_frozen = frozen
        elseif not frozen then
            self.ped_frozen = false
        end
    end

    local function unpin_interior_safe()
        local iid = self.pinned_interior_id
        self.pinned_interior_id = nil
        if iid ~= nil and iid ~= 0 and vise.native.available() and vise.native.resolve("INTERIOR::UNPIN_INTERIOR") ~= nil then
            pcall(vise.native.call, "INTERIOR::UNPIN_INTERIOR", "i32->", iid)
        end
    end

    local function pin_interior_safe(iid: number)
        if iid == 0 or not vise.native.available() then
            return
        end
        if self.pinned_interior_id ~= nil and self.pinned_interior_id ~= iid then
            unpin_interior_safe()
        end
        if vise.native.resolve("INTERIOR::PIN_INTERIOR_IN_MEMORY") ~= nil then
            pcall(vise.native.call, "INTERIOR::PIN_INTERIOR_IN_MEMORY", "i32->", iid)
            self.pinned_interior_id = iid
        end
    end

    local function delete_prop_entity_safe(ent: any)
        if ent == nil then
            return
        end
        if type(Entity.delete_object_safe) == "function" then
            pcall(Entity.delete_object_safe, ent)
            return
        end
        if not vise.native.available() or type(ent) ~= "string" then
            return
        end
        if vise.native.resolve("OBJECT::DELETE_OBJECT") ~= nil then
            local buf = buffer.create(16)
            buffer.writestring(buf, 0, ent, 16)
            pcall(vise.native.call, "OBJECT::DELETE_OBJECT", "buf->", buf)
        elseif vise.native.resolve("ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED") ~= nil then
            local buf = buffer.create(16)
            buffer.writestring(buf, 0, ent, 16)
            pcall(vise.native.call, "ENTITY::SET_ENTITY_AS_NO_LONGER_NEEDED", "buf->", buf)
        end
    end

    local function clear_interior_props()
        -- Mover tareas de spawn en vuelo a `stale_prop_tasks` para borrar cualquier prop tardío al completarse
        for _, entry in ipairs(self.pending_prop_tasks) do
            if entry ~= nil and entry.task ~= nil then
                table.insert(self.stale_prop_tasks, entry.task)
            end
        end
        table.clear(self.pending_prop_tasks)
        for i = #self.spawned_props, 1, -1 do
            local ent = self.spawned_props[i]
            self.spawned_props[i] = nil
            delete_prop_entity_safe(ent)
        end
    end

    local function drain_stale_props(dt: number)
        for i = #self.stale_prop_tasks, 1, -1 do
            local task = self.stale_prop_tasks[i]
            local ok_p, status, ent = pcall(task.poll, task, dt)
            if not ok_p or status ~= "pending" then
                table.remove(self.stale_prop_tasks, i)
                if ok_p and status == "ready" and type(ent) == "string" then
                    delete_prop_entity_safe(ent)
                end
            end
        end
    end

    local function spawn_interior_props(tier: number)
        clear_interior_props()
        if not vise.native.available() then
            return
        end
        if type(ViseHelpers.create_object_tracked) ~= "function" or type(ViseHelpers.new_tracked_spawn) ~= "function" then
            return
        end
        local interior = WarehouseInteriors.INTERIORS_BY_TIER[tier] or WarehouseInteriors.INTERIORS_BY_TIER[1]
        for _, p in ipairs(safe_list(interior.props)) do
            if is_model_valid_safe(p.model) then
                local ok_req, req_id = pcall(ViseHelpers.create_object_tracked, p.model, p.x, p.y, p.z + 0.04, true)
                if ok_req and type(req_id) == "number" and req_id > 0 then
                    local ok_task, task = pcall(ViseHelpers.new_tracked_spawn, req_id, PROP_SPAWN_TIMEOUT_S)
                    if ok_task and task ~= nil then
                        table.insert(self.pending_prop_tasks, { task = task, spec = p })
                    end
                end
            end
        end
    end

    local function tick_pending_props(dt: number)
        if #self.pending_prop_tasks == 0 then
            return
        end
        for i = #self.pending_prop_tasks, 1, -1 do
            local entry = self.pending_prop_tasks[i]
            local ok_p, status, ent = pcall(entry.task.poll, entry.task, dt)
            if not ok_p or status ~= "pending" then
                table.remove(self.pending_prop_tasks, i)
                if ok_p and status == "ready" and type(ent) == "string" and Entity.is_entity_valid(ent) then
                    if self.inside_wh_id == nil or self.unloaded then
                        delete_prop_entity_safe(ent)
                    else
                        pcall(vise.native.call, "ENTITY::SET_ENTITY_HEADING", "h,f32->", ent, entry.spec.hdg)
                        pcall(vise.native.call, "ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ent, true)
                        table.insert(self.spawned_props, ent)
                    end
                end
            end
        end
    end

    local function begin_transition(
        tx: number,
        ty: number,
        tz: number,
        hdg: number,
        entering_wh_id: string?,
        entering_tier: number?,
        on_complete: (() -> ())?
    ): boolean
        if self.unloaded or self.fade_tx ~= nil or not vise.native.available() then
            return false
        end
        local ped = Entity.get_player_ped()
        if ped == nil or Entity.is_player_in_any_vehicle(ped) then
            return false
        end

        hide_owned_prompt()
        self.watchdog = nil
        play_ui_chime()

        local ok_o, ox, oy, oz = WorldNav.player_coords()
        if not ok_o then
            ox, oy, oz = tx, ty, tz
        end
        local ohdg = get_entity_heading_safe(ped)

        set_ped_frozen_safe(true)
        self.fade_tx = {
            phase = "fade_out",
            timer = 0.0,
            stream_started = false,
            probe_stable_s = 0.0,
            tx = tx,
            ty = ty,
            tz = tz,
            hdg = hdg,
            origin_x = ox,
            origin_y = oy,
            origin_z = oz,
            origin_hdg = ohdg,
            entering_wh_id = entering_wh_id,
            entering_tier = entering_tier,
            target_interior_id = 0,
            on_complete = on_complete,
        }
        return true
    end

    local function abort_transition_safe()
        self.fade_tx = nil
        self.watchdog = nil
        self.fade_alpha = 0.0
        clear_focus_safe()
        if self.ped_frozen then
            set_ped_frozen_safe(false)
        end
    end

    local function tick_transition(dt: number): boolean
        local tx = self.fade_tx
        if tx == nil then
            return false
        end

        disable_gameplay_controls()
        tx.timer += dt

        if tx.phase == "fade_out" then
            self.fade_alpha = math.clamp(tx.timer / FADE_OUT_S, 0.0, 1.0)
            if tx.timer >= FADE_OUT_S then
                tx.phase = "stream_wait"
                tx.timer = 0.0
                tx.stream_started = false
                tx.probe_stable_s = 0.0
                self.fade_alpha = 1.0
            end
            return true
        end

        if tx.phase == "stream_wait" then
            self.fade_alpha = 1.0
            local ped = Entity.get_player_ped()

            if not tx.stream_started then
                tx.stream_started = true
                if vise.native.available() then
                    if vise.native.resolve("STREAMING::SET_FOCUS_POS_AND_VEL") ~= nil then
                        pcall(vise.native.call, "STREAMING::SET_FOCUS_POS_AND_VEL", "v3,v3->", tx.tx, tx.ty, tx.tz, 0.0, 0.0, 0.0)
                        self.focus_set = true
                    end
                    if vise.native.resolve("STREAMING::REQUEST_COLLISION_AT_COORD") ~= nil then
                        pcall(vise.native.call, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", tx.tx, tx.ty, tx.tz)
                    end
                    if tx.entering_wh_id ~= nil then
                        local iid = get_interior_at_coords_safe(tx.tx, tx.ty, tx.tz)
                        tx.target_interior_id = iid
                        if iid ~= 0 then
                            pin_interior_safe(iid)
                        end
                    else
                        clear_interior_props()
                        unpin_interior_safe()
                    end
                    if ped ~= nil then
                        pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, tx.tx, tx.ty, tx.tz + 0.50, false, false, false, tx.hdg)
                        pcall(vise.native.call, "ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, tx.hdg)
                    end
                end
            else
                -- Mantener solicitud de colisión y posición fija cada frame para evitar empujes del motor
                if vise.native.available() then
                    if vise.native.resolve("STREAMING::REQUEST_COLLISION_AT_COORD") ~= nil then
                        pcall(vise.native.call, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", tx.tx, tx.ty, tx.tz)
                    end
                    if ped ~= nil then
                        pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, tx.tx, tx.ty, tx.tz + 0.50, false, false, false, tx.hdg)
                    end
                    if tx.entering_wh_id ~= nil and tx.target_interior_id == 0 then
                        local iid = get_interior_at_coords_safe(tx.tx, tx.ty, tx.tz)
                        if iid ~= 0 then
                            tx.target_interior_id = iid
                            pin_interior_safe(iid)
                        end
                    end
                end
            end

            -- Confirmación real de colisión + interior listo (solo cuenta sondeo exacto de geometría)
            local gz, exact_gz = WorldNav.resolve_ground_z(tx.tx, tx.ty, tx.tz + 1.5, -9999.0)
            if exact_gz == true and math.abs(gz - tx.tz) <= 2.5 then
                tx.probe_stable_s += dt
            else
                tx.probe_stable_s = 0.0
            end

            local native_coll = if ped ~= nil then has_collision_loaded_safe(ped) else nil
            local coll_loaded = (native_coll == true) or (tx.probe_stable_s >= 0.60)
            local int_ready = if tx.entering_wh_id ~= nil and tx.target_interior_id ~= 0
                then is_interior_ready_safe(tx.target_interior_id)
                else true

            local ready_now = (tx.timer >= STREAM_MIN_S and coll_loaded and int_ready) or (tx.timer >= STREAM_MAX_S)
            if ready_now then
                local final_gz, final_exact = WorldNav.resolve_ground_z(tx.tx, tx.ty, tx.tz + 1.5, tx.tz)
                -- En GTA VI `SET_ENTITY_COORDS_NO_OFFSET` posiciona la raíz del ped (~1.0 m sobre los pies)
                local floor_z: number
                local safe_root_z: number
                if final_exact == true and math.abs(final_gz - tx.tz) <= 2.5 then
                    floor_z = final_gz
                    safe_root_z = final_gz + 1.00
                else
                    floor_z = tx.tz - 0.85
                    safe_root_z = tx.tz + 0.35
                end

                if ped ~= nil and vise.native.available() then
                    pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, tx.tx, tx.ty, safe_root_z, false, false, false, tx.hdg)
                    pcall(vise.native.call, "ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, tx.hdg)
                    zero_entity_velocity_safe(ped)
                    cut_camera_forward_safe()
                end

                local was_entering = tx.entering_wh_id ~= nil
                if was_entering then
                    local tier = math.clamp(tx.entering_tier or 1, 1, 3)
                    self.inside_wh_id = tx.entering_wh_id
                    self.inside_tier = tier
                    spawn_interior_props(tier)
                else
                    self.inside_wh_id = nil
                    clear_interior_props()
                    unpin_interior_safe()
                end

                clear_focus_safe()
                set_ped_frozen_safe(false)

                self.watchdog = {
                    timer = WATCHDOG_DURATION_S,
                    was_entering = was_entering,
                    safe_x = tx.tx,
                    safe_y = tx.ty,
                    safe_z = safe_root_z,
                    floor_z = floor_z,
                    safe_hdg = tx.hdg,
                    origin_x = tx.origin_x,
                    origin_y = tx.origin_y,
                    origin_z = tx.origin_z,
                    origin_hdg = tx.origin_hdg,
                    rescues = 0,
                    rescue_hold_s = 0.0,
                }

                tx.phase = "fade_in"
                tx.timer = 0.0
                vise.log(string.format(
                    "[food_delivery] Almacén interior transición lista: inside_wh=%s tier=%d en (%.2f, %.2f, root=%.2f floor=%.2f exact=%s) | coll=%s int_id=%d",
                    tostring(self.inside_wh_id),
                    self.inside_tier,
                    tx.tx,
                    tx.ty,
                    safe_root_z,
                    floor_z,
                    tostring(final_exact == true),
                    tostring(coll_loaded),
                    tx.target_interior_id
                ))
            end
            return true
        end

        -- "fade_in"
        self.fade_alpha = math.clamp(1.0 - (tx.timer / FADE_IN_S), 0.0, 1.0)
        if tx.timer >= FADE_IN_S then
            local cb = tx.on_complete
            self.fade_alpha = 0.0
            self.fade_tx = nil
            if cb ~= nil and not self.unloaded then
                cb()
            end
        end
        return true
    end

    local function tick_watchdog(dt: number): boolean
        local w = self.watchdog
        if w == nil or self.fade_tx ~= nil then
            return false
        end
        local ped = Entity.get_player_ped()
        if ped == nil or not vise.native.available() or Entity.is_player_in_any_vehicle(ped) then
            self.watchdog = nil
            if self.ped_frozen then
                set_ped_frozen_safe(false)
            end
            return false
        end

        -- Rescate en curso: mantener congelado 0.7 s mientras termina de entrar la colisión del suelo
        if w.rescue_hold_s > 0.0 then
            disable_gameplay_controls()
            w.rescue_hold_s -= dt
            if vise.native.resolve("STREAMING::REQUEST_COLLISION_AT_COORD") ~= nil then
                pcall(vise.native.call, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", w.safe_x, w.safe_y, w.floor_z)
            end
            pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, w.safe_x, w.safe_y, w.safe_z + 0.15, false, false, false, w.safe_hdg)
            if w.rescue_hold_s <= 0.0 then
                zero_entity_velocity_safe(ped)
                set_ped_frozen_safe(false)
                w.timer = WATCHDOG_DURATION_S
            end
            return true
        end

        w.timer -= dt
        if w.timer <= 0.0 then
            self.watchdog = nil
            return false
        end

        local ok_p, px, py, pz = WorldNav.player_coords()
        if not ok_p then
            return false
        end
        if WorldNav.dist2d(px, py, w.safe_x, w.safe_y) > 8.0 then
            return false
        end

        if pz < (w.floor_z - WATCHDOG_FALL_TOLERANCE_M) then
            if w.rescues < WATCHDOG_MAX_RESCUES then
                w.rescues += 1
                w.rescue_hold_s = WATCHDOG_RESCUE_HOLD_S
                set_ped_frozen_safe(true)
                if vise.native.resolve("STREAMING::REQUEST_COLLISION_AT_COORD") ~= nil then
                    pcall(vise.native.call, "STREAMING::REQUEST_COLLISION_AT_COORD", "v3->", w.safe_x, w.safe_y, w.floor_z)
                end
                pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, w.safe_x, w.safe_y, w.safe_z + 0.15, false, false, false, w.safe_hdg)
                zero_entity_velocity_safe(ped)
                vise.log(string.format(
                    "[food_delivery] Watchdog almacén: caída detectada (z=%.2f < floor=%.2f), rescate #%d/%d.",
                    pz,
                    w.floor_z,
                    w.rescues,
                    WATCHDOG_MAX_RESCUES
                ))
                return true
            elseif w.was_entering then
                -- Tercer fallo al entrar al interior: devolver sano y salvo al exterior de origen
                local ox, oy, oz, ohdg = w.origin_x, w.origin_y, w.origin_z, w.origin_hdg
                self.watchdog = nil
                self.inside_wh_id = nil
                clear_interior_props()
                unpin_interior_safe()
                local title, body = recovery_notice(L10n.active_lang)
                if type(Hud.show_help_hint) == "function" then
                    Hud.show_help_hint(title, body, 4.0)
                end
                vise.log("[food_delivery] Watchdog almacén: suelo interior inestable tras 2 rescates -> devolviendo al exterior.")
                begin_transition(ox, oy, oz, ohdg, nil, nil, nil)
                return true
            else
                -- Ya estamos en el exterior: recolocar sobre el terreno exterior sin volver al interior
                local ext_gz = WorldNav.resolve_ground_z(w.safe_x, w.safe_y, w.floor_z + 4.0, w.floor_z)
                pcall(vise.native.call, "ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ped, w.safe_x, w.safe_y, ext_gz + 1.0, false, false, false, w.safe_hdg)
                zero_entity_velocity_safe(ped)
                self.watchdog = nil
                vise.log("[food_delivery] Watchdog almacén: recolocado en terreno exterior estable.")
                return true
            end
        end

        return false
    end

    -- ------------------------------------------------------------------------
    -- Public API
    -- ------------------------------------------------------------------------
    function self.is_inside(): boolean
        return self.inside_wh_id ~= nil
    end

    function self.current_warehouse_id(): string?
        return self.inside_wh_id
    end

    function self.is_transitioning(): boolean
        return self.fade_tx ~= nil or (self.watchdog ~= nil and self.watchdog.rescue_hold_s > 0.0)
    end

    function self.hide_prompt()
        hide_owned_prompt()
    end

    function self.exit_for_logistics(wh: any, on_outside: () -> ())
        if self.inside_wh_id == nil then
            on_outside()
            return
        end
        if self.fade_tx ~= nil then
            return
        end
        local ret_wh = wh or find_wh_by_id(self.inside_wh_id) or catalog[1]
        if ret_wh == nil then
            self.inside_wh_id = nil
            clear_interior_props()
            unpin_interior_safe()
            on_outside()
            return
        end
        local started = begin_transition(ret_wh.x, ret_wh.y, ret_wh.z, 0.0, nil, nil, on_outside)
        if not started then
            self.inside_wh_id = nil
            clear_interior_props()
            unpin_interior_safe()
            on_outside()
        end
    end

    function self.tick(dt: number)
        if self.unloaded then
            return
        end

        -- 0) Drenar y borrar cualquier prop tardío de un interior ya cerrado
        drain_stale_props(dt)

        -- 1) Procesar transición activa (fade_out -> stream_wait -> fade_in)
        if tick_transition(dt) then
            return
        end

        -- 2) Procesar watchdog post-aterrizaje (rescates anti-caída)
        if tick_watchdog(dt) then
            return
        end

        -- 3) Completar spawn asíncrono de props decorativos del interior
        tick_pending_props(dt)

        -- 4) Prompts nativos (Exterior: Entrar | Interior: Salir / Terminal F9 / Ruta 5/5)
        local j = get_job()
        local job_st = if j ~= nil and j:is_running() then tostring(j:current_state() or "running") else "IDLE"
        local can_prompt = (not is_dashboard_open())
            and (not Hud.stats_panel_open)
            and (job_st == "IDLE" or job_st == "go_to_next_pickup")

        local ped = Entity.get_player_ped()
        local ok_p, px, py, pz = WorldNav.player_coords()

        if not can_prompt or ped == nil or not ok_p or Entity.is_player_in_any_vehicle(ped) then
            hide_owned_prompt()
            return
        end

        -- Dentro de un almacén en propiedad
        if self.inside_wh_id ~= nil then
            local interior = WarehouseInteriors.INTERIORS_BY_TIER[self.inside_tier] or WarehouseInteriors.INTERIORS_BY_TIER[1]
            local dist_center = WorldNav.dist2d(px, py, interior.spawn_x, interior.spawn_y)
            if dist_center > interior.max_radius_m then
                -- El jugador salió por otro medio (teletransporte externo, etc.)
                self.inside_wh_id = nil
                clear_interior_props()
                unpin_interior_safe()
                hide_owned_prompt()
                return
            end

            -- Priorizar el punto interactivo más cercano dentro de su radio
            local d_exit = WorldNav.dist2d(px, py, interior.exit_x, interior.exit_y)
            local d_desk = WorldNav.dist2d(px, py, interior.desk_x, interior.desk_y)
            local d_disp = WorldNav.dist2d(px, py, interior.dispatch_x, interior.dispatch_y)

            local best_kind: string? = nil
            local best_d = math.huge
            local bx, by, bz = 0.0, 0.0, 0.0

            if d_exit <= interior.exit_radius and d_exit < best_d then
                best_kind, best_d, bx, by, bz = "exit", d_exit, interior.exit_x, interior.exit_y, interior.exit_z
            end
            if d_desk <= interior.desk_radius and d_desk < best_d then
                best_kind, best_d, bx, by, bz = "desk", d_desk, interior.desk_x, interior.desk_y, interior.desk_z
            end
            if d_disp <= interior.dispatch_radius and d_disp < best_d then
                best_kind, best_d, bx, by, bz = "dispatch", d_disp, interior.dispatch_x, interior.dispatch_y, interior.dispatch_z
            end

            if best_kind ~= nil then
                self.prompt_owned = true
                local lbl = prompt_label(L10n.active_lang, best_kind)
                if Hud.update_context_prompt(lbl, bx, by, bz) then
                    self.prompt_owned = false
                    local active_wh = find_wh_by_id(self.inside_wh_id) or catalog[1]
                    if best_kind == "exit" then
                        if active_wh ~= nil then
                            begin_transition(active_wh.x, active_wh.y, active_wh.z, 0.0, nil, nil, nil)
                        end
                    elseif best_kind == "desk" then
                        hide_owned_prompt()
                        on_open_terminal()
                    elseif best_kind == "dispatch" then
                        if active_wh ~= nil then
                            self.exit_for_logistics(active_wh, function()
                                on_start_logistics_route(active_wh)
                            end)
                        end
                    end
                end
                return
            end

            hide_owned_prompt()
            return
        end

        -- Exterior: comprobar proximidad a cualquier almacén EN PROPIEDAD (<= 3.5 m)
        local near_wh: any = nil
        local best_ext_d = EXTERIOR_ENTER_RADIUS_M + 0.001
        for _, wh in ipairs(safe_list(catalog)) do
            if owned[wh.id] == true then
                local d2 = WorldNav.dist2d(px, py, wh.x, wh.y)
                if d2 < best_ext_d and math.abs(pz - wh.z) <= EXTERIOR_ENTER_RADIUS_M then
                    best_ext_d = d2
                    near_wh = wh
                end
            end
        end

        if near_wh ~= nil then
            self.prompt_owned = true
            local lbl = prompt_label(L10n.active_lang, "enter")
            if Hud.update_context_prompt(lbl, near_wh.x, near_wh.y, near_wh.z) then
                self.prompt_owned = false
                local tier = math.clamp(near_wh.tier or 1, 1, 3)
                local interior = WarehouseInteriors.INTERIORS_BY_TIER[tier] or WarehouseInteriors.INTERIORS_BY_TIER[1]
                begin_transition(interior.spawn_x, interior.spawn_y, interior.spawn_z, interior.spawn_hdg, near_wh.id, tier, nil)
            end
        else
            hide_owned_prompt()
        end
    end

    -- Pure-Lua HUD fade curtain (ZERO natives; safe on reload/unload)
    function self.render_fade(ui: any)
        if self.unloaded or self.fade_alpha <= 0.01 then
            return
        end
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
        ui.draw_rect(0, 0, vw, vh, 0.0, 0.0, 0.0, math.clamp(self.fade_alpha, 0.0, 1.0), 0)
    end

    function self.unload()
        self.unloaded = true
        hide_owned_prompt()
        abort_transition_safe()
        unpin_interior_safe()
        clear_interior_props()
        table.clear(self.stale_prop_tasks)
        self.inside_wh_id = nil
    end

    return self
end

return WarehouseInteriors
