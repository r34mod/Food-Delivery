--!strict
-- ============================================================================
-- Food Delivery Mod — Localization Strings (ES/EN) & Native GTA VI UI Helpers (Objective, F7 Menu & Diagnostics)
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_ui.luau
-- 100% native UI (VISE::_SHOW_OBJECTIVE + GameUI.menu); zero custom `vise.ui.draw_rect`.
-- ============================================================================

local UI = {}

export type LangCode = "es" | "en"

UI.STRINGS = {
    es = {
        -- Prompts nativos (sin letras de tecla/botón fijas para adaptarse al dispositivo activo)
        prompt_start = "EMPEZAR REPARTO (%s)",
        prompt_pickup = "RECOGER PEDIDO",
        prompt_trunk_stow = "GUARDAR PEDIDO EN EL MALETERO",
        prompt_trunk_open_stow = "ABRIR MALETERO Y GUARDAR PEDIDO",
        prompt_bike_stow = "GUARDAR PEDIDO EN LA MOTO",
        prompt_trunk_unload = "SACAR PEDIDO DEL MALETERO",
        prompt_trunk_open_unload = "ABRIR MALETERO Y SACAR PEDIDO",
        prompt_bike_unload = "SACAR PEDIDO DE LA MOTO",
        prompt_deliver = "ENTREGAR PEDIDO",
        prompt_curbside_deliver = "ENTREGAR EN ACERA",
        -- Blips y HUD
        blip_order = "Pedido",
        blip_delivery = "Entrega",
        blip_next_delivery = "2.ª Entrega",
        blip_work_vehicle = "Vehículo de reparto",
        hud_time = "TIEMPO",
        hud_cargo = "PEDIDO",
        hud_badge_vip = "VIP",
        hud_badge_streak = "RACHA x%d",
        hud_badge_silent = "SILENCIOSA",
        hud_badge_urgent = "URGENTE",
        hud_badge_curbside = "EN ACERA",
        hud_env_night = "NOCHE +%d%%",
        hud_env_rain = "LLUVIA +%d%%",
        hud_env_storm = "TORMENTA +%d%%",
        hud_env_night_rain = "NOCHE/LLUVIA +%d%%",
        hud_env_night_storm = "NOCHE/TORMENTA +%d%%",
        hud_end_shift = "TERMINAR TURNO",
        hud_end_shift_pad = "Mantener ○ / B",
        hud_end_shift_kb = "Backspace",
        hud_next_stop = "%s · %.1f km",
        -- Panel de estadísticas (F7)
        stats_title = "REPARTIDOR · ESTADÍSTICAS",
        stats_rank = "Rango",
        stats_bonuses = "Pago x%.2f · Propina +%.0f%%",
        stats_next_rank = "Siguiente: %s (%d/%d)",
        stats_max_rank = "NIVEL MÁXIMO",
        stats_total_deliveries = "Entregas totales",
        stats_perfect_deliveries = "Entregas perfectas (100%%)",
        stats_streak = "Racha actual / máx.",
        stats_xp = "XP acumulada",
        stats_shift = "Turno actual",
        stats_shift_val = "%d · $%d",
        stats_total_earnings = "Ganancias totales",
        stats_close_kb = "[F7 / Backspace / Esc] Cerrar",
        stats_close_pad = "[○ / B] Cerrar",
        -- Objetivos nativos del juego (`VISE::_SHOW_OBJECTIVE`)
        obj_pickup_single = "Recoge el pedido del mostrador y guárdalo en el vehículo.",
        obj_pickup_double_1 = "Recoge el paquete 1/2 y guárdalo en el vehículo.",
        obj_pickup_double_2 = "Vuelve al mostrador y recoge el paquete 2/2.",
        obj_load_single = "Guarda el pedido en el maletero de tu vehículo.",
        obj_load_double = "Guarda el paquete %d/%d en el maletero de tu vehículo.",
        obj_drive_single = "Entrega el pedido en %s (%s · %d%%)",
        obj_drive_double = "Entrega el paquete %d/%d en %s (%s · %d%%)",
        obj_unload_single = "Saca el pedido del maletero y entrégalo en la puerta.",
        obj_unload_double = "Saca el paquete %d/%d del maletero y entrégalo en la puerta.",
        obj_deliver_single = "Entrega el pedido en la puerta de %s (%s)",
        obj_deliver_double = "Entrega el paquete %d/%d en la puerta de %s (%s)",
        obj_next_pickup = "Dirígete a %s para el siguiente pedido. Mantén ○ / B / Backspace para terminar turno.",
        -- Toasts / Notificaciones
        toast_new_order = "Nuevo pedido",
        toast_new_order_vip = "Nuevo pedido VIP",
        toast_new_order_body = "Entrega en %.1f km — Tiempo: %s | %s (%s).",
        toast_double_order_title = "Pedido doble (2 paquetes)",
        toast_double_order_body = "Recoge y carga ambos paquetes antes de salir. 1/2: %s · 2/2: %s — Tiempo: %s.",
        toast_double_pickup_next_title = "Paquete 1/2 cargado",
        toast_double_pickup_next_body = "Falta 1 paquete por recoger en la tienda.",
        toast_double_all_loaded_title = "2/2 paquetes cargados",
        toast_double_all_loaded_body = "Conduce hacia la primera entrega marcada en el GPS.",
        toast_double_stop_done_title = "Parada 1/2 entregada",
        toast_double_stop_done_body = "Siguiente parada (2/2): %s.",
        toast_double_bonus_title = "Ruta doble completada",
        toast_double_bonus_body = "Bonus de ruta doble: +$%d (+%d XP).",
        toast_mod_silent_title = "Entrega silenciosa",
        toast_mod_silent_body = "Deja el pedido en la puerta sin llamar para cobrar +15%% de discreción.",
        toast_mod_urgent_title = "Pedido urgente",
        toast_mod_urgent_body = "Comida caliente: tiempo ajustado, pero propina rápida x1.6.",
        toast_mod_curbside_title = "Entrega en acera",
        toast_mod_curbside_body = "Reduce velocidad al llegar: el cliente saldrá al vehículo.",
        toast_curbside_fallback_title = "Cliente ocupado",
        toast_curbside_fallback_body = "Baja del vehículo y entrega el pedido en la puerta.",
        toast_work_veh_title = "Vehículo de reparto listo",
        toast_work_veh_body = "Aparcado cerca y marcado con icono gris en el minimapa.",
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
        -- Native prompts (no hardcoded button letters so active controller/KB icon stays accurate)
        prompt_start = "START DELIVERY (%s)",
        prompt_pickup = "PICK UP ORDER",
        prompt_trunk_stow = "STOW ORDER IN TRUNK",
        prompt_trunk_open_stow = "OPEN TRUNK & STOW ORDER",
        prompt_bike_stow = "STOW ORDER ON BIKE",
        prompt_trunk_unload = "TAKE ORDER FROM TRUNK",
        prompt_trunk_open_unload = "OPEN TRUNK & TAKE ORDER",
        prompt_bike_unload = "TAKE ORDER FROM BIKE",
        prompt_deliver = "DELIVER ORDER",
        prompt_curbside_deliver = "HAND TO CUSTOMER",
        -- Blips & HUD
        blip_order = "Order",
        blip_delivery = "Delivery",
        blip_next_delivery = "2nd Stop",
        blip_work_vehicle = "Delivery Vehicle",
        hud_time = "TIME",
        hud_cargo = "ORDER",
        hud_badge_vip = "VIP",
        hud_badge_streak = "STREAK x%d",
        hud_badge_silent = "SILENT",
        hud_badge_urgent = "URGENT",
        hud_badge_curbside = "CURBSIDE",
        hud_env_night = "NIGHT +%d%%",
        hud_env_rain = "RAIN +%d%%",
        hud_env_storm = "STORM +%d%%",
        hud_env_night_rain = "NIGHT/RAIN +%d%%",
        hud_env_night_storm = "NIGHT/STORM +%d%%",
        hud_end_shift = "END SHIFT",
        hud_end_shift_pad = "Hold ○ / B",
        hud_end_shift_kb = "Backspace",
        hud_next_stop = "%s · %.1f km",
        -- Stats panel (F7)
        stats_title = "DELIVERY · STATS",
        stats_rank = "Rank",
        stats_bonuses = "Pay x%.2f · Tip +%.0f%%",
        stats_next_rank = "Next: %s (%d/%d)",
        stats_max_rank = "MAX RANK",
        stats_total_deliveries = "Total Deliveries",
        stats_perfect_deliveries = "Perfect Deliveries (100%%)",
        stats_streak = "Streak / Best",
        stats_xp = "Total XP",
        stats_shift = "Current Shift",
        stats_shift_val = "%d · $%d",
        stats_total_earnings = "Total Earnings",
        stats_close_kb = "[F7 / Backspace / Esc] Close",
        stats_close_pad = "[○ / B] Close",
        -- Native game objective lines (`VISE::_SHOW_OBJECTIVE`)
        obj_pickup_single = "Pick up the order from the counter and load it into your vehicle.",
        obj_pickup_double_1 = "Pick up package 1/2 and load it into your vehicle.",
        obj_pickup_double_2 = "Return to the counter and pick up package 2/2.",
        obj_load_single = "Load the order into your vehicle's trunk.",
        obj_load_double = "Load package %d/%d into your vehicle's trunk.",
        obj_drive_single = "Deliver the order to %s (%s · %d%%)",
        obj_drive_double = "Deliver package %d/%d to %s (%s · %d%%)",
        obj_unload_single = "Take the order from the trunk and deliver it to the door.",
        obj_unload_double = "Take package %d/%d from the trunk and deliver it to the door.",
        obj_deliver_single = "Deliver the order to the door at %s (%s)",
        obj_deliver_double = "Deliver package %d/%d to the door at %s (%s)",
        obj_next_pickup = "Head to %s for the next order. Hold ○ / B / Backspace to end shift.",
        -- Toasts / Notifications
        toast_new_order = "New Delivery",
        toast_new_order_vip = "New VIP Delivery",
        toast_new_order_body = "Deliver in %.1f km — Time: %s | %s (%s).",
        toast_double_order_title = "Double Order (2 Packages)",
        toast_double_order_body = "Load both packages into your vehicle before heading out. 1/2: %s · 2/2: %s — Time: %s.",
        toast_double_pickup_next_title = "Package 1/2 Loaded",
        toast_double_pickup_next_body = "1 more package to pick up inside the store.",
        toast_double_all_loaded_title = "2/2 Packages Loaded",
        toast_double_all_loaded_body = "Drive to the first drop-off marked on your GPS.",
        toast_double_stop_done_title = "Stop 1/2 Delivered",
        toast_double_stop_done_body = "Next stop (2/2): %s.",
        toast_double_bonus_title = "Double Route Bonus",
        toast_double_bonus_body = "Completed 2/2 stops: +$%d (+%d XP).",
        toast_mod_silent_title = "Silent Drop-off",
        toast_mod_silent_body = "Leave it at the door without knocking for a +15%% discretion bonus.",
        toast_mod_urgent_title = "Urgent Hot Order",
        toast_mod_urgent_body = "Tighter timer, but fast delivery tip is boosted x1.6.",
        toast_mod_curbside_title = "Curbside Handoff",
        toast_mod_curbside_body = "Slow down on arrival — the customer will walk up to your vehicle.",
        toast_curbside_fallback_title = "Curbside Unavailable",
        toast_curbside_fallback_body = "Step out and deliver the order to the door.",
        toast_work_veh_title = "Delivery Vehicle Ready",
        toast_work_veh_body = "Parked nearby and marked with a gray vehicle icon on your minimap.",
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
} :: { [LangCode]: { [string]: string } }

function UI.format_mmss(total_sec: number): string
    local s = math.max(0, math.floor(total_sec))
    local m = math.floor(s / 60)
    local r = s % 60
    return string.format("%02d:%02d", m, r)
end

-- ============================================================================
-- UI 100 % nativa de GTA VI (`VISE::_SHOW_OBJECTIVE` + `GameUI.menu` para F7)
-- Sin recuadros custom `vise.ui.draw_rect`.
-- ============================================================================
function UI.set_native_objective(hud: any, text: string)
    if text == hud.objective_last_text and (hud.objective_id or 0) > 0 then
        return
    end
    if not (vise.native.available() and vise.native.resolve("VISE::_SHOW_OBJECTIVE") ~= nil) then
        return
    end
    local buf = buffer.create(#text + 1)
    buffer.writestring(buf, 0, text)
    local ok, id = pcall(vise.native.call, "VISE::_SHOW_OBJECTIVE", "buf,i32->u32", buf, 0)
    if ok and type(id) == "number" and id > 0 then
        hud.objective_id = id
        hud.objective_last_text = text
    end
end

function UI.clear_native_objective(hud: any)
    local old_id: number = hud.objective_id or 0
    hud.objective_id = 0
    hud.objective_last_text = ""
    if old_id == 0 then
        return
    end
    if vise.native.available() and vise.native.resolve("VISE::_CLEAR_OBJECTIVE") ~= nil then
        pcall(vise.native.call, "VISE::_CLEAR_OBJECTIVE", "u32->b", old_id)
    end
end

function UI.update_state_objective(hud: any, T: any, ctx: any, state_name: string)
    local total_stops: number = if ctx.data.stops ~= nil then #ctx.data.stops else 1
    local is_double = total_stops >= 2
    if state_name == "PICKUP_PACKAGE" then
        local p_idx: number = ctx.data.pickup_idx or 1
        if not is_double then
            UI.set_native_objective(hud, T("obj_pickup_single"))
        elseif p_idx <= 1 then
            UI.set_native_objective(hud, T("obj_pickup_double_1"))
        else
            UI.set_native_objective(hud, T("obj_pickup_double_2"))
        end
    elseif state_name == "load_trunk" then
        local p_idx: number = ctx.data.pickup_idx or 1
        if is_double then
            UI.set_native_objective(hud, T("obj_load_double", p_idx, total_stops))
        else
            UI.set_native_objective(hud, T("obj_load_single"))
        end
    elseif state_name == "drive_to_drop" then
        local s_idx: number = ctx.data.stop_index or 1
        local dest_name = if ctx.data.dest ~= nil then ctx.data.dest.name else ""
        local time_str = UI.format_mmss(hud.timer_hud_remaining_s or 0)
        local pct = math.clamp(math.floor((ctx.data.cargo_integrity or 100.0) + 0.5), 0, 100)
        if is_double then
            UI.set_native_objective(hud, T("obj_drive_double", s_idx, total_stops, dest_name, time_str, pct))
        else
            UI.set_native_objective(hud, T("obj_drive_single", dest_name, time_str, pct))
        end
    elseif state_name == "unload_trunk" then
        local s_idx: number = ctx.data.stop_index or 1
        if is_double then
            UI.set_native_objective(hud, T("obj_unload_double", s_idx, total_stops))
        else
            UI.set_native_objective(hud, T("obj_unload_single"))
        end
    elseif state_name == "deliver_door" then
        local s_idx: number = ctx.data.stop_index or 1
        local dest_name = if ctx.data.dest ~= nil then ctx.data.dest.name else ""
        local time_str = UI.format_mmss(hud.timer_hud_remaining_s or 0)
        if is_double then
            UI.set_native_objective(hud, T("obj_deliver_double", s_idx, total_stops, dest_name, time_str))
        else
            UI.set_native_objective(hud, T("obj_deliver_single", dest_name, time_str))
        end
    elseif state_name == "go_to_next_pickup" then
        local store_name = if ctx.data.next_pickup_point ~= nil then ctx.data.next_pickup_point.name else ""
        UI.set_native_objective(hud, T("obj_next_pickup", store_name))
    end
end

function UI.toggle_native_stats_menu(hud: any, GameUI: any, T: any, L10n: any, Prog: any, State: any)
    if hud.stats_panel_open or GameUI.is_menu_open() then
        GameUI.close_menu()
        hud.stats_panel_open = false
        return
    end
    local cur_rank = Prog.get_current_rank()
    local next_rank = Prog.get_next_rank(cur_rank)
    local next_str = if next_rank ~= nil
        then T("stats_next_rank", L10n.get_rank_name(next_rank), Prog.progression.completedDeliveries, next_rank.minDeliveries)
        else T("stats_max_rank")
    local rows = {
        string.format("%s: %s", T("stats_rank"), L10n.get_rank_name(cur_rank)),
        T("stats_bonuses", cur_rank.basePayMult, cur_rank.tipBonusPct * 100.0),
        next_str,
        string.format("%s: %d", T("stats_total_deliveries"), Prog.progression.completedDeliveries),
        string.format("%s: %d", T("stats_perfect_deliveries"), Prog.progression.perfectDeliveries),
        string.format("%s: %d / %d", T("stats_streak"), Prog.progression.streak, Prog.progression.bestStreak),
        string.format("%s: %d XP", T("stats_xp"), Prog.progression.reputation),
        string.format("%s: %s", T("stats_shift"), T("stats_shift_val", State.shift_deliveries, State.shift_earnings)),
        string.format("%s: $%d", T("stats_total_earnings"), Prog.progression.totalEarnings),
    }
    local ok = GameUI.menu(rows, {
        on_select = function()
            GameUI.close_menu()
            hud.stats_panel_open = false
        end,
        on_cancel = function()
            hud.stats_panel_open = false
            hud.stats_close_guard_pad = true
        end,
    })
    hud.stats_panel_open = ok == true
end

-- Volcado completo de depuración al pulsar [Home]
function UI.dump_debug_diagnostics(d: any)
    local CFG, L10n, Data, State, Controls, Hud, Entity, Uniform, Cargo, Prog, Blips =
        d.CFG, d.L10n, d.Data, d.State, d.Controls, d.Hud, d.Entity, d.Uniform, d.Cargo, d.Prog, d.Blips
    local WorldNav, ViseHelpers, T, job = d.WorldNav, d.ViseHelpers, d.T, d.job

    local synced = Blips.scan_dynamic_map_blips()
    local st_name = if job:is_running() then tostring(job:current_state() or "running") else "IDLE"
    local m_cnt, r_cnt = Data.count_pickup_categories()
    local cur_rank = Prog.get_current_rank()
    local streak_pct = math.floor(Prog.get_streak_bonus_pct(Prog.progression.streak) * 100.0 + 0.5)
    vise.log("================ [food_delivery] DEPURACIÓN ================")
    vise.log(string.format(
        "Estado: %s (status=%s) | Tiendas cesta: %d | Restaurantes tenedor/cuchillo: %d | Total: %d | Blips mundo sincronizados: %d",
        st_name, tostring(job:status()), m_cnt, r_cnt, #Data.PICKUP_POINTS, synced
    ))
    Uniform.dump_current_player_outfit_to_log()
    local cur_min_d, cur_max_d = Prog.get_rank_distance_range(cur_rank)
    vise.log(string.format(
        "Progresión (enabled=%s, storage=%s, lang=%s, debug_logs=%s): completedDeliveries=%d | perfectDeliveries=%d | rank=%s (dist=[%.0f, %.0f] m, pago x%.2f, propina +%.0f%%) | streak=%d (best=%d, +%d%%) | reputation=%d XP | totalEarnings=$%d",
        tostring(CFG.ENABLE_PROGRESSION), Prog.progression_storage_mode, L10n.active_lang, tostring(CFG.DEBUG_LOGS),
        Prog.progression.completedDeliveries, Prog.progression.perfectDeliveries, L10n.get_rank_name(cur_rank),
        cur_min_d, cur_max_d, cur_rank.basePayMult, cur_rank.tipBonusPct * 100.0,
        Prog.progression.streak, Prog.progression.bestStreak, streak_pct,
        Prog.progression.reputation, Prog.progression.totalEarnings
    ))
    vise.log(string.format(
        "UI nativa: last_input_device=%s | objective_id=%d | stats_menu_open=%s (F7=0x%02X)",
        tostring(State.last_input_device), Hud.objective_id or 0, tostring(Hud.stats_panel_open), CFG.STATS_PANEL_KEY_PC
    ))
    local ri = State.active_route_info
    local es = State.env_snapshot
    vise.log(string.format(
        "Fase 2: parada=%s | mod=%s | env=%s (+%.0f%%, hora=%02d:00, rain=%.2f, weather=0x%08X) | work_veh=%s (model=%s, blip=%s, pending_cleanup=%s)",
        if ri ~= nil then string.format("%d/%d", ri.stop_index or 1, ri.total_stops or 1) else "ninguna",
        if ri ~= nil then tostring(ri.modifier or "none") else "none",
        tostring(es.bonus_key), (es.bonus_pct or 0.0) * 100.0, es.hour or 12, es.rain_level or 0.0, es.weather_hash or 0,
        if State.work_vehicle ~= nil then Entity.format_handle_hex(State.work_vehicle) else "nil",
        tostring(State.work_vehicle_model or "ninguno"), tostring(Blips.work_vehicle_blip_id), tostring(State.work_vehicle_pending_cleanup)
    ))
    if Prog.last_dest_gen_info ~= nil then
        local di = Prog.last_dest_gen_info
        vise.log(string.format(
            "Último destino edificio: rango=%s | [%.0f m, %.0f m] | dist_real=%.0f m (%.2f km) | candidatos=%d | origen=%s | id=%s | zona=%s | coords=(%.2f, %.2f, %.2f) | '%s' | historial_recientes=%d",
            di.rank_name, di.min_dist, di.max_dist, di.real_dist, di.real_dist / 1000.0, di.candidates, di.source,
            di.id, di.zone, di.x, di.y, di.z, di.name, #Prog.recentDeliveryIds
        ))
    end
    vise.log(string.format(
        "Prompt inicio nativo: activo=%s (modo=%s) | teclas_PC=%s/%s | hold=%.1fs | radio=%.1f m",
        tostring(Hud.active_start_prompt_id ~= nil), tostring(Hud.active_start_prompt_mode or "ninguno"),
        Controls.get_pc_key_label(CFG.START_JOB_KEY_PC), Controls.get_pc_key_label(CFG.START_JOB_KEY_PC_ALT),
        CFG.START_JOB_HOLD_TIME, CFG.PICKUP_RADIUS_M
    ))

    local ok_p, px, py, pz = WorldNav.player_coords()
    if ok_p then
        local near_pt, near_d = Prog.find_nearest_pickup(px, py)
        if near_pt ~= nil then
            local d3 = WorldNav.dist3d(px, py, pz, near_pt.x, near_pt.y, near_pt.z)
            local has_counter = near_pt.pickupCoords ~= nil or Data.CUSTOM_PICKUP_COORDS[near_pt.id] ~= nil
            vise.log(string.format(
                "Jugador: (%.2f, %.2f, %.2f) | Más cercano: %s [%s, id=%s, sprite=0x%08X] | dist2D=%.2f m, dist3D=%.2f m (radio=%.1f m, dentro=%s, pickupCoords=%s)",
                px, py, pz, near_pt.name, near_pt.kind, near_pt.id, near_pt.sprite, near_d, d3,
                CFG.PICKUP_RADIUS_M, tostring(near_d <= CFG.PICKUP_RADIUS_M), if has_counter then "definidas" else "respaldo_interior"
            ))
            vise.log(string.format('Mostrador (CUSTOM_PICKUP_COORDS): ["%s"] = { %.2f, %.2f, %.2f }, -- %s', near_pt.id, px, py, pz, near_pt.name))
            local p_hdg = 0.0
            local ped_d = Entity.get_player_ped()
            if ped_d ~= nil then
                local ok_h, h_val = ViseHelpers.entity_heading(ped_d)
                if ok_h and type(h_val) == "number" then p_hdg = h_val end
            end
            vise.log(string.format('Parking (CUSTOM_PARKING_COORDS): ["%s"] = { %.2f, %.2f, %.2f, %.3f }, -- %s', near_pt.id, px, py, pz, p_hdg, near_pt.name))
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
                "DESTINO ACTIVO: id=%s | '%s' | estado=%s | dist2D=%.2f m (radio=%.1f m, dentro=%s) | en_mano=%s | en_veh=%s | prop=%s | dest=(%.2f, %.2f, %.2f)",
                tostring(State.active_dest_ref.id), State.active_dest_ref.name, st_name, d2, CFG.DOOR_HANDOFF_RADIUS_M,
                tostring(d2 <= CFG.DOOR_HANDOFF_RADIUS_M), tostring(carrying), tostring(in_veh), prop_model,
                State.active_dest_ref.x, State.active_dest_ref.y, State.active_dest_ref.z
            ))
        end
    else
        vise.log("Jugador: coordenadas no disponibles.")
    end
    vise.log(string.format("Blips detectados/activos (%d):", #Blips.detected_runtime_blips))
    for i, b in ipairs(Blips.detected_runtime_blips) do
        vise.log(string.format("  #%02d [%s] id=%d sprite=0x%08X (%s) '%s' coords=(%.2f, %.2f, %.2f)", i, b.source, b.id, b.sprite, b.kind, b.label, b.x, b.y, b.z))
    end
    vise.log("============================================================")
    Hud.show_help_hint(T("hint_debug_title"), T("hint_debug_body"), 3.5)
end

return UI
