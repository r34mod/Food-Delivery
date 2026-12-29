--!strict
-- ============================================================================
-- Food Delivery Mod — Customer NPC, Ambient Speech & Store Staff Module
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_customer.luau
-- ============================================================================

local WorldNav = require("world_nav")
local MissionFlow = require("mission_flow")
local NpcDirector = require("npc_director")
local ViseHelpers = require("vise_helpers")
local WorldHelpers = require("world_helpers")

local M = {}

function M.attach(Customer: any, deps: any)
    local CFG = deps.CFG
    local Data = deps.Data
    local State = deps.State
    local Entity = deps.Entity
    local Cargo = deps.Cargo
    local get_job = deps.get_job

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
        -- Entrega silenciosa: no spawnea NPC esperando en la puerta
        if ctx.data.modifier == "silent" then
            return
        end
        if Entity.is_entity_valid(ctx.data.customerPed) then
            return
        end

        local dest: any = ctx.data.dest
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

            local active_job = get_job()
            if active_job == nil or not active_job:is_running() or st.gen ~= State.order_generation then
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
    function Customer.snap_destination_ground_z(dest: any, ref_z: number)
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
    function Customer.log_dest_proximity_debug(state_name: string, ped: string, px: number, py: number, pz: number, dest: any, prop: any, dt_s: number)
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

    -- Helpers de interior (GTA VI 1.0.2.1: INTERIOR::GET_INTERIOR_FROM_ENTITY / GET_INTERIOR_AT_COORDS)
    function Customer.get_entity_interior(ent: string): number
        if not vise.native.available() or vise.native.resolve("INTERIOR::GET_INTERIOR_FROM_ENTITY") == nil then
            return 0
        end
        local ok, id = pcall(vise.native.call, "INTERIOR::GET_INTERIOR_FROM_ENTITY", "h->i32", ent)
        if ok and type(id) == "number" and id ~= 0 then
            return id
        end
        return 0
    end

    function Customer.get_coords_interior(x: number, y: number, z: number): number
        if not vise.native.available() or vise.native.resolve("INTERIOR::GET_INTERIOR_AT_COORDS") == nil then
            return 0
        end
        local ok, id = pcall(vise.native.call, "INTERIOR::GET_INTERIOR_AT_COORDS", "v3->i32", x, y, z)
        if ok and type(id) == "number" and id ~= 0 then
            return id
        end
        return 0
    end

    function Customer.coords_match_player_interior(player_int: number, x: number, y: number, z: number, player_z: number): boolean
        if math.abs(z - player_z) > 1.8 then
            return false
        end
        if player_int ~= 0 and vise.native.available() and vise.native.resolve("INTERIOR::GET_INTERIOR_AT_COORDS") ~= nil then
            local c_int = Customer.get_coords_interior(x, y, z)
            if c_int ~= player_int then
                return false
            end
        end
        return true
    end

    -- Busca el NPC del Staff / dependiente más cercano dentro del mismo local (radio 6.0 m alrededor del jugador).
    -- Descarta peatones caminando fuera por la acera (velocidad >= 0.35 m/s) y cualquier NPC en otro interior.
    function Customer.find_nearest_store_staff(player_ped: string, px: number, py: number, pz: number, _origin: any?): string?
        if not vise.native.available() then
            return nil
        end
        local player_int = Customer.get_entity_interior(player_ped)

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
            if Entity.is_player_in_any_vehicle(h) then
                return false
            end
            -- Exigir que el dependiente esté quieto (< 0.35 m/s) para no capturar transeúntes en la acera
            local ok_sp, spd = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", h)
            if ok_sp and type(spd) == "number" and spd >= 0.35 then
                return false
            end
            local ok_c, sx, sy, sz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, false)
            if not ok_c or type(sx) ~= "number" or type(sy) ~= "number" or type(sz) ~= "number" then
                return false
            end
            if math.abs(sz - pz) > 1.8 then
                return false
            end
            -- Si el jugador está dentro de un interior, exigir que el dependiente esté en el MISMO interior
            if player_int ~= 0 then
                local staff_int = Customer.get_entity_interior(h)
                if staff_int ~= player_int then
                    return false
                end
            end
            return true
        end

        -- Buscar únicamente alrededor del jugador (6.0 m), nunca en origin.x/y fuera en la calle
        local near_p = WorldHelpers.get_nearest_ped({ px, py, pz }, 6.0, player_ped)
        if valid_staff(near_p) then
            return near_p
        end
        return nil
    end

    -- Resuelve las coordenadas donde spawnear el paquete físico SIEMPRE dentro de la tienda:
    --   1. Si la tienda tiene `pickupCoords` manuales válidas (en el mismo interior si el jugador está dentro), las usa.
    --   2. Si no, busca un Staff member quieto en el mismo interior (radio 6 m) y coloca el paquete 0.85 m delante de él
    --      solo si ese punto sigue en el mismo interior y a <= 1.8 m en Z.
    --   3. Respaldo seguro: 1.15 m delante del jugador usando su suelo interior (NUNCA hacia origin.x/y en la calle).
    function Customer.resolve_package_spawn_coords(
        origin: any?,
        ped: string,
        px: number,
        py: number,
        pz: number
    ): (number, number, number, string)
        local player_int = Customer.get_entity_interior(ped)

        -- Prioridad 1: pickupCoords manuales si están cerca y dentro del mismo interior que el jugador
        if origin ~= nil then
            local pc = origin.pickupCoords or Data.CUSTOM_PICKUP_COORDS[origin.id]
            if type(pc) == "table" and type(pc[1]) == "number" and type(pc[2]) == "number" and type(pc[3]) == "number" then
                if WorldNav.dist2d(px, py, pc[1], pc[2]) <= 14.0
                    and Customer.coords_match_player_interior(player_int, pc[1], pc[2], pc[3], pz)
                then
                    return pc[1], pc[2], pc[3], "pickupCoords"
                end
                vise.log(string.format(
                    "[food_delivery] pickupCoords de '%s' descartadas (fuera de interior=%d o lejos); buscando mostrador interior.",
                    tostring(origin.id),
                    player_int
                ))
            end
        end

        -- Prioridad 2: mostrador justo delante del Staff member quieto en el mismo interior (~0.85 m al frente)
        local staff = Customer.find_nearest_store_staff(ped, px, py, pz, origin)
        if staff ~= nil then
            local ok_sc, sx, sy, sz = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", staff, false)
            local ok_off, ox, oy, oz = pcall(
                vise.native.call,
                "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
                "h,v3->v3",
                staff,
                0.0,
                0.85,
                0.05
            )
            if ok_off and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" then
                if Customer.coords_match_player_interior(player_int, ox, oy, oz, pz) then
                    vise.log(string.format(
                        "[food_delivery] Staff member interior=%d en (%.2f, %.2f, %.2f) -> paquete en mostrador (%.2f, %.2f, %.2f)",
                        player_int,
                        if ok_sc and type(sx) == "number" then sx else ox,
                        if ok_sc and type(sy) == "number" then sy else oy,
                        if ok_sc and type(sz) == "number" then sz else oz,
                        ox,
                        oy,
                        oz
                    ))
                    return ox, oy, oz, "mostrador_staff"
                end
                vise.log("[food_delivery] Offset 0.85 m frente al Staff cayó fuera del interior del jugador; usando respaldo interior.")
            end
        end

        -- Prioridad 3: respaldo seguro SIEMPRE delante del jugador dentro del local (nunca en la calle)
        local fx, fy, fz = px, py, pz - 0.35
        local chosen_src = "respaldo_interior_jugador"
        for _, fwd in ipairs({ 1.15, 0.70 }) do
            local ok_off, ox, oy, oz = pcall(
                vise.native.call,
                "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS",
                "h,v3->v3",
                ped,
                0.0,
                fwd,
                -0.35
            )
            if ok_off and type(ox) == "number" and type(oy) == "number" and type(oz) == "number" then
                if Customer.coords_match_player_interior(player_int, ox, oy, oz, pz) then
                    fx, fy, fz = ox, oy, oz
                    break
                end
            end
        end

        -- Sondeo de suelo interior estricto cerca de `pz` (nunca sondea al tejado ni a la calle exterior)
        local floor_fallback = pz - 0.85
        local gz = WorldNav.resolve_ground_z(fx, fy, pz, floor_fallback, {
            probe_offsets = { 0.4, 0.9 },
            fallback_heights = {},
            use_approx_fallback = false,
        })
        if gz > pz + 0.5 or gz < pz - 1.5 then
            gz = floor_fallback
        end
        if fz > gz then
            gz = math.min(fz, pz - 0.25)
        end
        vise.log(string.format(
            "[food_delivery] Paquete en respaldo interior=%d frente al jugador: (%.2f, %.2f, %.2f) [src=%s]",
            player_int, fx, fy, gz, chosen_src
        ))
        return fx, fy, gz, chosen_src
    end

    -- Calcula la posición del 2.º paquete en pedidos dobles usando un offset lateral relativo al jugador (0.38 m)
    -- verificando que sigue en el MISMO interior que el paquete 1/2 (nunca `+0.50` fijo en X mundial).
    function Customer.resolve_second_package_coords(
        ped: string,
        pkg1_x: number,
        pkg1_y: number,
        pkg1_z: number,
        player_z: number
    ): (number, number, number)
        local ref_int = Customer.get_entity_interior(ped)
        if ref_int == 0 then
            ref_int = Customer.get_coords_interior(pkg1_x, pkg1_y, pkg1_z)
        end
        local hdg = 0.0
        local ok_h, h_val = ViseHelpers.entity_heading(ped)
        if ok_h and type(h_val) == "number" then
            hdg = h_val
        end
        -- Vector lateral derecho del jugador en plano XY
        local rx = math.cos(hdg)
        local ry = math.sin(hdg)
        local fx = -math.sin(hdg)
        local fy = math.cos(hdg)

        local candidates = {
            { pkg1_x + rx * 0.38, pkg1_y + ry * 0.38 },
            { pkg1_x - rx * 0.38, pkg1_y - ry * 0.38 },
            { pkg1_x - fx * 0.34, pkg1_y - fy * 0.34 },
            { pkg1_x + rx * 0.22, pkg1_y + ry * 0.22 },
        }
        for _, c in ipairs(candidates) do
            if Customer.coords_match_player_interior(ref_int, c[1], c[2], pkg1_z, player_z) then
                return c[1], c[2], pkg1_z
            end
        end
        return pkg1_x, pkg1_y, pkg1_z
    end
end

return M
