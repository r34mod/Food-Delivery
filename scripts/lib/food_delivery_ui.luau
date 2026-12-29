--!strict
-- ============================================================================
-- Food Delivery Mod — Localization (ES / EN / FR / PT / DE) & Native GTA VI UI
-- Module: K:\Juegos\VODKA\scripts\lib\food_delivery_ui.luau
-- 100% native UI (VISE::_SHOW_OBJECTIVE + GameUI.menu); zero custom draw_rect.
-- ============================================================================

local UI = {}

export type LangCode = "es" | "en" | "fr" | "pt" | "de"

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
        -- Blips y etiquetas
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
        hud_end_shift_pad = "Mantener B / Circulo",
        hud_end_shift_kb = "Backspace",
        hud_next_stop = "%s · %.1f km",
        -- Modos de juego (Realista vs Solo entrega)
        mode_realistic_name = "Realista",
        mode_chill_name = "Solo entrega",
        stats_gameplay_mode = "Modo (pulsa p/ cambiar)",
        toast_mode_switched_title = "Modo de juego",
        toast_mode_realistic_body = "Modo Realista activo: daño a la carga y temporizador habilitados.",
        toast_mode_chill_body = "Modo Solo Entrega activo: sin daño a la carga ni cuenta atrás.",
        -- App móvil VICE EATS
        app_title = "VICE EATS",
        app_status_online = "En línea",
        app_status_offline = "Fuera de línea",
        app_btn_go_online = "Conectarse (Iniciar turno)",
        app_btn_go_offline = "Desconectarse (Terminar turno)",
        app_btn_cancel_order = "Cancelar pedido",
        app_btn_active_order = "Pedido actual",
        app_btn_job_board = "Pedidos disponibles",
        app_btn_stats = "Perfil y estadísticas",
        app_btn_settings = "Ajustes",
        app_btn_profile = "Perfil y estadísticas",
        app_btn_remark_gps = "Re-marcar GPS",
        app_btn_replace_van = "Pedir reemplazo de furgoneta",
        app_btn_refresh_offers = "Actualizar ofertas",
        app_btn_back = "Volver",
        app_btn_close = "Cerrar Vice Eats",
        app_mode_row = "Modo: %s",
        app_yes = "Sí",
        app_no = "No",
        app_home_summary = "%s · %d XP · $%d · %d entregas",
        app_set_cargo_dmg = "Daño a la carga: %s",
        app_set_timer = "Temporizador: %s",
        app_set_uniform = "Uniforme de trabajo: %s",
        app_set_work_veh = "Furgoneta de reparto: %s",
        app_set_customer_npc = "NPC cliente en puerta: %s",
        app_tag_double = "DOBLE",
        app_active_stop = "Parada %d/%d · %s",
        app_stats_deliveries_row = "Entregas: %d · Perfectas (100%%): %d",
        app_stats_earnings_row = "Turno: $%d · Total: $%d",
        app_toast_offer_accepted = "Pedido aceptado en %s (%.1f km). Ruta marcada en el GPS.",
        app_toast_gps_remarked = "Ruta GPS actualizada en el mapa.",
        app_toast_van_on_foot_only = "Baja del vehículo para pedir una furgoneta de reemplazo.",
        toast_reroute_title = "Cambio de dirección",
        toast_reroute_body = "El cliente se ha movido a %s (+$%d).",
        toast_catering_order_title = "Catering VIP (3 paradas)",
        toast_catering_order_body = "1) %s · 2) %s · 3) %s | %s",
        toast_catering_order_body_chill = "1) %s · 2) %s · 3) %s",
        toast_catering_bonus_title = "Catering VIP completado (3/3)",
        toast_catering_bonus_body = "Bonus catering: +$%d (+%d XP).",
        rank_perk_novato = "Ventaja: Estándar (sube a Express para ventajas)",
        rank_perk_express = "Ventaja: -20% daño frágiles · +15s Urgente",
        rank_perk_vip = "Ventaja: -35% frágiles · -15% daño · +30s Urg. · +20% prop. 100% · Catering 3x",
        -- Almacenes logísticos (F9 — Vice Eats Logistics)
        wh_title = "VICE EATS LOGISTICS — F9",
        wh_row_rank_xp = "Rango: %s (%d XP) · Banco: %s",
        wh_row_earnings = "Ganancias: %s · Turno: %s",
        wh_row_summary = "Entregas: %d · Racha: %d · Almacenes: %d/%d (+%d%%)",
        wh_row_bank_wallet = "Banco BuckMe: %s · Efectivo: %s",
        wh_row_detail_zone = "Zona: %s · Bonus pasivo: +%d%%",
        wh_row_detail_price = "Precio: %s · Estado: %s",
        wh_row_detail_bank = "Saldo BuckMe: %s",
        wh_row_fleet_van = "Flota: %s",
        wh_row_fleet_deliv = "Entregas: %d · Perfectas: %d · Mejor racha: %d",
        wh_row_fleet_money = "Total: %s · Banco: %s · Efectivo: %s",
        wh_row_empty_owned = "Sin almacenes en propiedad (0/%d)",
        wh_hub_body = "Rango: %s (%d XP) | Banco: %s\nGanancias totales: %s (Turno: %s)\nEntregas: %d | Perfectas: %d | Racha: %d\nAlmacenes: %d/%d (+%d%% pasivo)\nFlota activa: %s",
        wh_detail_body = "Zona: %s | Categoría: %s\nPrecio: %s | Bonus reparto: +%d%%\nEstado: %s\nSaldo BuckMe actual: %s",
        wh_btn_owned_routes = "Mis almacenes y rutas (5 envíos)",
        wh_btn_buy_section = "Comprar almacenes",
        wh_btn_owned_section = "Mis almacenes",
        wh_btn_fleet_stats = "Flota y estadísticas",
        wh_btn_close = "Cerrar",
        wh_btn_back = "Volver",
        wh_btn_mark_gps = "Marcar GPS al almacén",
        wh_btn_start_here = "Iniciar reparto desde aquí",
        wh_btn_start_logistics = "Iniciar ruta logística (5 envíos)",
        wh_btn_buy_now = "Comprar (%s)",
        wh_fleet_title = "Vice Eats Logistics — Flota y Estadísticas",
        wh_fleet_body = "Furgoneta de empresa: %s\nRango actual: %s (%d XP)\n%s\nEntregas: %d | Perfectas (100%%): %d | Mejor racha: %d\nGanancias: %s | Banco: %s | Efectivo: %s",
        wh_fleet_ready = "Disponible en almacén (%s)",
        wh_toast_logistics_started = "Ruta logística (5 envíos) lista en %s. Sube a la furgoneta para iniciar 1/5.",
        obj_board_logistics_van = "Sube a la furgoneta de empresa en %s (ruta 1/5 – 5/5).",
        toast_logistics_bonus_title = "Ruta logística completada (5/5)",
        toast_logistics_bonus_body = "Prima logística (+40%%): +$%d (+%d XP).",
        wh_status_owned = "En propiedad",
        wh_status_available = "Disponible",
        wh_tier_small = "Almacén pequeño",
        wh_tier_medium = "Nave logística",
        wh_tier_large = "Centro logístico",
        wh_empty_owned_body = "Aún no tienes almacenes en propiedad.\nVisita 'Comprar almacenes' para adquirir tu primera base logística.",
        wh_owned_summary_row = "Almacenes: %d · Bonus pasivo total: +%d%%",
        wh_toast_gps_set = "GPS marcado hacia %s.",
        wh_toast_finish_current = "Termina o cancela el pedido actual antes de iniciar otro.",
        wh_toast_shift_started = "Turno iniciado desde %s -> %s.",
        wh_toast_no_funds = "Saldo insuficiente: necesitas %s (disponible: %s).",
        wh_toast_bought = "%s adquirido (+%d%%). Bonus total: +%d%%.",
        wh_sec_warehouses = "ALMACENES",
        wh_sec_vehicles = "VEHÍCULOS",
        wh_sec_stats = "ESTADÍSTICAS",
        wh_tab_owned = "EN PROPIEDAD",
        wh_tab_for_sale = "EN VENTA",
        wh_tab_garage = "GARAJE",
        wh_tab_vans = "FURGONETAS",
        wh_tab_trucks = "CAMIONES",
        wh_tab_career = "CARRERA",
        wh_tab_perks = "VENTAJAS",
        wh_act_start_route = "RUTA 5 ENVÍOS",
        wh_act_buy = "COMPRAR",
        wh_act_equip = "EQUIPAR",
        wh_act_call_veh = "PEDIR VEHÍCULO",
        wh_act_waypoint = "MARCAR GPS",
        wh_act_sort_near = "ORDEN: CERCANO",
        wh_act_sort_price = "ORDEN: PRECIO",
        wh_act_close = "CERRAR",
        wh_lbl_passive_bonus = "BONUS PASIVO",
        wh_lbl_price_status = "PRECIO / ESTADO",
        wh_lbl_distance = "DISTANCIA",
        wh_lbl_logistics = "RUTA LOGÍSTICA",
        wh_lbl_cargo_armor = "PROTECCIÓN CARGA",
        wh_lbl_fleet_bonus = "BONUS FLOTA",
        wh_lbl_active_badge = "ACTIVO",
        wh_lbl_included = "INCLUIDA",
        wh_veh_class_van = "Furgoneta de reparto",
        wh_veh_class_truck = "Camión de reparto",
        wh_veh_class_armored = "Camión blindado VIP",
        wh_toast_veh_bought = "%s adquirido (+%d%% flota, -%d%% daño) y equipado.",
        wh_toast_veh_equipped = "Vehículo activo de flota: %s.",
        wh_toast_veh_called = "%s enviado a la calzada exterior más cercana.",
        wh_stat_card_rank = "Rango y Progresión",
        wh_stat_card_deliveries = "Historial de Entregas",
        wh_stat_card_economy = "Economía y Ganancias",
        wh_stat_card_empire = "Imperio Logístico",
        -- Menú nativo de estadísticas (F11)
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
        stats_close_kb = "[F11 / Backspace / Esc] Cerrar",
        stats_close_pad = "[B / Circulo] Cerrar",
        -- Objetivos nativos del juego (`VISE::_SHOW_OBJECTIVE`)
        obj_pickup_single = "Recoge el pedido del mostrador y guárdalo en el vehículo.",
        obj_pickup_double_1 = "Recoge el paquete 1/2 y guárdalo en el vehículo.",
        obj_pickup_double_2 = "Vuelve al mostrador y recoge el paquete 2/2.",
        obj_load_single = "Guarda el pedido en el maletero de tu vehículo.",
        obj_load_double = "Guarda el paquete %d/%d en el maletero de tu vehículo.",
        obj_drive_single = "Entrega el pedido en %s (%s · %d%%)",
        obj_drive_double = "Entrega el paquete %d/%d en %s (%s · %d%%)",
        obj_drive_single_chill = "Entrega el pedido en %s",
        obj_drive_double_chill = "Entrega el paquete %d/%d en %s",
        obj_drive_single_time = "Entrega el pedido en %s (%s)",
        obj_drive_double_time = "Entrega el paquete %d/%d en %s (%s)",
        obj_drive_single_dmg = "Entrega el pedido en %s (%d%%)",
        obj_drive_double_dmg = "Entrega el paquete %d/%d en %s (%d%%)",
        obj_unload_single = "Saca el pedido del maletero y entrégalo en la puerta.",
        obj_unload_double = "Saca el paquete %d/%d del maletero y entrégalo en la puerta.",
        obj_deliver_single = "Entrega el pedido en la puerta de %s (%s)",
        obj_deliver_double = "Entrega el paquete %d/%d en la puerta de %s (%s)",
        obj_deliver_single_chill = "Entrega el pedido en la puerta de %s",
        obj_deliver_double_chill = "Entrega el paquete %d/%d en la puerta de %s",
        obj_next_pickup = "Dirígete a %s para el siguiente pedido.",
        -- Toasts / Notificaciones
        toast_new_order = "Nuevo pedido",
        toast_new_order_vip = "Nuevo pedido VIP",
        toast_new_order_body = "Entrega en %.1f km — Tiempo: %s | %s (%s).",
        toast_new_order_body_chill = "Entrega en %.1f km | %s (%s).",
        toast_double_order_title = "Pedido doble (2 paquetes)",
        toast_double_order_body = "Recoge y carga ambos paquetes antes de salir. 1/2: %s · 2/2: %s — Tiempo: %s.",
        toast_double_order_body_chill = "Recoge y carga ambos paquetes antes de salir. 1/2: %s · 2/2: %s.",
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
        toast_next_pickup_body = "Ve a %s (%.1f km) · Terminar turno (%s).",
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
        -- Blips & labels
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
        hud_end_shift_pad = "Hold B / Circle",
        hud_end_shift_kb = "Backspace",
        hud_next_stop = "%s · %.1f km",
        -- Gameplay modes (Realistic vs Chill)
        mode_realistic_name = "Realistic",
        mode_chill_name = "Chill (Delivery Only)",
        stats_gameplay_mode = "Mode (select to switch)",
        toast_mode_switched_title = "Gameplay Mode",
        toast_mode_realistic_body = "Realistic Mode active: cargo damage and timer enabled.",
        toast_mode_chill_body = "Chill Mode active: no cargo damage and no countdown timer.",
        -- VICE EATS Phone App
        app_title = "VICE EATS",
        app_status_online = "Online",
        app_status_offline = "Offline",
        app_btn_go_online = "Go Online (Start Shift)",
        app_btn_go_offline = "Go Offline (End Shift)",
        app_btn_cancel_order = "Cancel Order",
        app_btn_active_order = "Current Order",
        app_btn_job_board = "Available Orders",
        app_btn_stats = "Profile & Stats",
        app_btn_settings = "Settings",
        app_btn_profile = "Profile & Stats",
        app_btn_remark_gps = "Re-mark GPS",
        app_btn_replace_van = "Request Replacement Van",
        app_btn_refresh_offers = "Refresh Offers",
        app_btn_back = "Back",
        app_btn_close = "Close Vice Eats",
        app_mode_row = "Mode: %s",
        app_yes = "Yes",
        app_no = "No",
        app_home_summary = "%s · %d XP · $%d · %d deliveries",
        app_set_cargo_dmg = "Cargo Damage: %s",
        app_set_timer = "Delivery Timer: %s",
        app_set_uniform = "Work Uniform: %s",
        app_set_work_veh = "Delivery Van: %s",
        app_set_customer_npc = "Door Customer NPC: %s",
        app_tag_double = "DOUBLE",
        app_active_stop = "Stop %d/%d · %s",
        app_stats_deliveries_row = "Deliveries: %d · Perfect (100%%): %d",
        app_stats_earnings_row = "Shift: $%d · Total: $%d",
        app_toast_offer_accepted = "Accepted order at %s (%.1f km). GPS route set.",
        app_toast_gps_remarked = "GPS route refreshed on your map.",
        app_toast_van_on_foot_only = "Step out of your vehicle to request a replacement van.",
        toast_reroute_title = "Address Change",
        toast_reroute_body = "Customer moved to %s (+$%d).",
        toast_catering_order_title = "VIP Catering (3 stops)",
        toast_catering_order_body = "1) %s · 2) %s · 3) %s | %s",
        toast_catering_order_body_chill = "1) %s · 2) %s · 3) %s",
        toast_catering_bonus_title = "VIP Catering Complete (3/3)",
        toast_catering_bonus_body = "Catering bonus: +$%d (+%d XP).",
        rank_perk_novato = "Perk: Standard (reach Express to unlock perks)",
        rank_perk_express = "Perk: -20% fragile dmg · +15s Urgent",
        rank_perk_vip = "Perk: -35% fragile · -15% dmg · +30s Urg. · +20% 100% tip · 3x Catering",
        -- Logistics Warehouses (F9 — Vice Eats Logistics)
        wh_title = "VICE EATS LOGISTICS — F9",
        wh_row_rank_xp = "Rank: %s (%d XP) · Bank: %s",
        wh_row_earnings = "Earnings: %s · Shift: %s",
        wh_row_summary = "Deliveries: %d · Streak: %d · Depots: %d/%d (+%d%%)",
        wh_row_bank_wallet = "BuckMe Bank: %s · Cash: %s",
        wh_row_detail_zone = "Zone: %s · Passive Bonus: +%d%%",
        wh_row_detail_price = "Price: %s · Status: %s",
        wh_row_detail_bank = "BuckMe Balance: %s",
        wh_row_fleet_van = "Fleet: %s",
        wh_row_fleet_deliv = "Deliveries: %d · Perfect: %d · Best Streak: %d",
        wh_row_fleet_money = "Total: %s · Bank: %s · Cash: %s",
        wh_row_empty_owned = "No owned warehouses yet (0/%d)",
        wh_hub_body = "Rank: %s (%d XP) | Bank: %s\nTotal Earnings: %s (Shift: %s)\nDeliveries: %d | Perfect: %d | Streak: %d\nWarehouses: %d/%d (+%d%% passive)\nActive Fleet: %s",
        wh_detail_body = "Zone: %s | Tier: %s\nPrice: %s | Delivery Bonus: +%d%%\nStatus: %s\nCurrent BuckMe Balance: %s",
        wh_btn_owned_routes = "My Warehouses & Routes (5 stops)",
        wh_btn_buy_section = "Buy Warehouses",
        wh_btn_owned_section = "My Warehouses",
        wh_btn_fleet_stats = "Fleet & Statistics",
        wh_btn_close = "Close",
        wh_btn_back = "Back",
        wh_btn_mark_gps = "Set GPS to Warehouse",
        wh_btn_start_here = "Start Delivery From Here",
        wh_btn_start_logistics = "Start Logistics Route (5 stops)",
        wh_btn_buy_now = "Buy (%s)",
        wh_fleet_title = "Vice Eats Logistics — Fleet & Stats",
        wh_fleet_body = "Company Van: %s\nCurrent Rank: %s (%d XP)\n%s\nDeliveries: %d | Perfect (100%%): %d | Best Streak: %d\nEarnings: %s | Bank: %s | Cash: %s",
        wh_fleet_ready = "Ready at Depot (%s)",
        wh_toast_logistics_started = "Logistics route (5 stops) ready at %s. Board the van to start 1/5.",
        obj_board_logistics_van = "Board the company van at %s (5-stop route).",
        toast_logistics_bonus_title = "Logistics Route Complete (5/5)",
        toast_logistics_bonus_body = "Logistics bonus (+40%%): +$%d (+%d XP).",
        wh_status_owned = "Owned",
        wh_status_available = "Available",
        wh_tier_small = "Small Depot",
        wh_tier_medium = "Logistics Bay",
        wh_tier_large = "Logistics Hub",
        wh_empty_owned_body = "You don't own any warehouses yet.\nOpen 'Buy Warehouses' to purchase your first logistics depot.",
        wh_owned_summary_row = "Owned: %d · Total Passive Bonus: +%d%%",
        wh_toast_gps_set = "GPS set to %s.",
        wh_toast_finish_current = "Finish or cancel your active order first.",
        wh_toast_shift_started = "Shift started from %s -> %s.",
        wh_toast_no_funds = "Insufficient funds: need %s (available: %s).",
        wh_toast_bought = "Purchased %s (+%d%%). Total bonus: +%d%%.",
        wh_sec_warehouses = "WAREHOUSES",
        wh_sec_vehicles = "VEHICLES",
        wh_sec_stats = "STATISTICS",
        wh_tab_owned = "OWNED",
        wh_tab_for_sale = "FOR SALE",
        wh_tab_garage = "GARAGE",
        wh_tab_vans = "VANS",
        wh_tab_trucks = "TRUCKS",
        wh_tab_career = "CAREER",
        wh_tab_perks = "PERKS",
        wh_act_start_route = "5-STOP ROUTE",
        wh_act_buy = "BUY",
        wh_act_equip = "SET ACTIVE",
        wh_act_call_veh = "CALL VEHICLE",
        wh_act_waypoint = "WAYPOINT",
        wh_act_sort_near = "SORT: NEAREST",
        wh_act_sort_price = "SORT: PRICE",
        wh_act_close = "CLOSE",
        wh_lbl_passive_bonus = "PASSIVE BONUS",
        wh_lbl_price_status = "PRICE / STATUS",
        wh_lbl_distance = "DISTANCE",
        wh_lbl_logistics = "LOGISTICS ROUTE",
        wh_lbl_cargo_armor = "CARGO ARMOR",
        wh_lbl_fleet_bonus = "FLEET BONUS",
        wh_lbl_active_badge = "ACTIVE",
        wh_lbl_included = "INCLUDED",
        wh_veh_class_van = "Delivery Van",
        wh_veh_class_truck = "Box Delivery Truck",
        wh_veh_class_armored = "Armored VIP Truck",
        wh_toast_veh_bought = "Purchased %s (+%d%% fleet, -%d%% dmg) and set active.",
        wh_toast_veh_equipped = "Active fleet vehicle: %s.",
        wh_toast_veh_called = "%s delivered to the nearest exterior road.",
        wh_stat_card_rank = "Rank & Progression",
        wh_stat_card_deliveries = "Delivery Record",
        wh_stat_card_economy = "Economy & Earnings",
        wh_stat_card_empire = "Logistics Empire",
        -- Native stats menu (F11)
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
        stats_close_kb = "[F11 / Backspace / Esc] Close",
        stats_close_pad = "[B / Circle] Close",
        -- Native game objective lines (`VISE::_SHOW_OBJECTIVE`)
        obj_pickup_single = "Pick up the order from the counter and load it into your vehicle.",
        obj_pickup_double_1 = "Pick up package 1/2 and load it into your vehicle.",
        obj_pickup_double_2 = "Return to the counter and pick up package 2/2.",
        obj_load_single = "Load the order into your vehicle's trunk.",
        obj_load_double = "Load package %d/%d into your vehicle's trunk.",
        obj_drive_single = "Deliver the order to %s (%s · %d%%)",
        obj_drive_double = "Deliver package %d/%d to %s (%s · %d%%)",
        obj_drive_single_chill = "Deliver the order to %s",
        obj_drive_double_chill = "Deliver package %d/%d to %s",
        obj_drive_single_time = "Deliver the order to %s (%s)",
        obj_drive_double_time = "Deliver package %d/%d to %s (%s)",
        obj_drive_single_dmg = "Deliver the order to %s (%d%%)",
        obj_drive_double_dmg = "Deliver package %d/%d to %s (%d%%)",
        obj_unload_single = "Take the order from the trunk and deliver it to the door.",
        obj_unload_double = "Take package %d/%d from the trunk and deliver it to the door.",
        obj_deliver_single = "Deliver the order to the door at %s (%s)",
        obj_deliver_double = "Deliver package %d/%d to the door at %s (%s)",
        obj_deliver_single_chill = "Deliver the order to the door at %s",
        obj_deliver_double_chill = "Deliver package %d/%d to the door at %s",
        obj_next_pickup = "Head to %s for the next order.",
        -- Toasts / Notifications
        toast_new_order = "New Delivery",
        toast_new_order_vip = "New VIP Delivery",
        toast_new_order_body = "Deliver in %.1f km — Time: %s | %s (%s).",
        toast_new_order_body_chill = "Deliver in %.1f km | %s (%s).",
        toast_double_order_title = "Double Order (2 Packages)",
        toast_double_order_body = "Load both packages into your vehicle before heading out. 1/2: %s · 2/2: %s — Time: %s.",
        toast_double_order_body_chill = "Load both packages into your vehicle before heading out. 1/2: %s · 2/2: %s.",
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
        toast_next_pickup_body = "Head to %s (%.1f km) · End shift (%s).",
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

    fr = {
        -- Prompts natifs (sans lettre fixe pour s'adapter au clavier et à la manette)
        prompt_start = "LANCER LIVRAISON (%s)",
        prompt_pickup = "PRENDRE LA COMMANDE",
        prompt_trunk_stow = "RANGER DANS LE COFFRE",
        prompt_trunk_open_stow = "OUVRIR LE COFFRE ET RANGER",
        prompt_bike_stow = "FIXER SUR LA MOTO",
        prompt_trunk_unload = "PRENDRE DU COFFRE",
        prompt_trunk_open_unload = "OUVRIR LE COFFRE ET PRENDRE",
        prompt_bike_unload = "PRENDRE DE LA MOTO",
        prompt_deliver = "LIVRER LA COMMANDE",
        prompt_curbside_deliver = "REMETTRE AU CLIENT",
        -- Blips et libellés
        blip_order = "Commande",
        blip_delivery = "Livraison",
        blip_next_delivery = "2e Livraison",
        blip_work_vehicle = "Véhicule de livraison",
        hud_time = "TEMPS",
        hud_cargo = "COLIS",
        hud_badge_vip = "VIP",
        hud_badge_streak = "SÉRIE x%d",
        hud_badge_silent = "SILENCIEUSE",
        hud_badge_urgent = "URGENT",
        hud_badge_curbside = "TROTTOIR",
        hud_env_night = "NUIT +%d%%",
        hud_env_rain = "PLUIE +%d%%",
        hud_env_storm = "ORAGE +%d%%",
        hud_env_night_rain = "NUIT/PLUIE +%d%%",
        hud_env_night_storm = "NUIT/ORAGE +%d%%",
        hud_end_shift = "FIN DE SERVICE",
        hud_end_shift_pad = "Maintenir B / Rond",
        hud_end_shift_kb = "Retour arrière",
        hud_next_stop = "%s · %.1f km",
        -- Modes de jeu (Réaliste vs Détente)
        mode_realistic_name = "Réaliste",
        mode_chill_name = "Détente (Livraison)",
        stats_gameplay_mode = "Mode (cliquer p/ changer)",
        toast_mode_switched_title = "Mode de jeu",
        toast_mode_realistic_body = "Mode Réaliste activé : dégâts du colis et chrono actifs.",
        toast_mode_chill_body = "Mode Détente activé : sans dégâts du colis ni compte à rebours.",
        -- Application mobile VICE EATS
        app_title = "VICE EATS",
        app_status_online = "En ligne",
        app_status_offline = "Hors ligne",
        app_btn_go_online = "Passer en ligne (Débuter)",
        app_btn_go_offline = "Passer hors ligne (Terminer)",
        app_btn_cancel_order = "Annuler la commande",
        app_btn_active_order = "Commande en cours",
        app_btn_job_board = "Commandes disponibles",
        app_btn_stats = "Profil et statistiques",
        app_btn_settings = "Paramètres",
        app_btn_profile = "Profil et statistiques",
        app_btn_remark_gps = "Réafficher le GPS",
        app_btn_replace_van = "Demander un autre fourgon",
        app_btn_refresh_offers = "Actualiser les offres",
        app_btn_back = "Retour",
        app_btn_close = "Fermer Vice Eats",
        app_mode_row = "Mode : %s",
        app_yes = "Oui",
        app_no = "Non",
        app_home_summary = "%s · %d XP · $%d · %d livraisons",
        app_set_cargo_dmg = "Dégâts du colis : %s",
        app_set_timer = "Chronomètre : %s",
        app_set_uniform = "Uniforme : %s",
        app_set_work_veh = "Fourgon de livraison : %s",
        app_set_customer_npc = "Client PNJ à la porte : %s",
        app_tag_double = "DOUBLE",
        app_active_stop = "Arrêt %d/%d · %s",
        app_stats_deliveries_row = "Livraisons : %d · Parfaites (100%%) : %d",
        app_stats_earnings_row = "Service : $%d · Total : $%d",
        app_toast_offer_accepted = "Commande acceptée chez %s (%.1f km). GPS activé.",
        app_toast_gps_remarked = "Itinéraire GPS réactualisé sur la carte.",
        app_toast_van_on_foot_only = "Descendez de votre véhicule pour demander un fourgon.",
        toast_reroute_title = "Changement d'adresse",
        toast_reroute_body = "Le client s'est déplacé à %s (+$%d).",
        toast_catering_order_title = "Traiteur VIP (3 arrêts)",
        toast_catering_order_body = "1) %s · 2) %s · 3) %s | %s",
        toast_catering_order_body_chill = "1) %s · 2) %s · 3) %s",
        toast_catering_bonus_title = "Traiteur VIP terminé (3/3)",
        toast_catering_bonus_body = "Bonus traiteur : +$%d (+%d XP).",
        rank_perk_novato = "Atout : Standard (passez Express pour débloquer)",
        rank_perk_express = "Atout : -20% dégâts fragiles · +15s Urgent",
        rank_perk_vip = "Atout : -35% fragiles · -15% dégâts · +30s Urg. · +20% pourb. 100% · Traiteur 3x",
        -- Entrepôts logistiques (F9 — Vice Eats Logistics)
        wh_title = "VICE EATS LOGISTICS — F9",
        wh_row_rank_xp = "Rang : %s (%d XP) · Banque : %s",
        wh_row_earnings = "Gains : %s · Service : %s",
        wh_row_summary = "Livraisons : %d · Série : %d · Dépôts : %d/%d (+%d%%)",
        wh_row_bank_wallet = "Banque BuckMe : %s · Espèces : %s",
        wh_row_detail_zone = "Zone : %s · Bonus passif : +%d%%",
        wh_row_detail_price = "Prix : %s · Statut : %s",
        wh_row_detail_bank = "Solde BuckMe : %s",
        wh_row_fleet_van = "Flotte : %s",
        wh_row_fleet_deliv = "Livraisons : %d · Parfaites : %d · Record : %d",
        wh_row_fleet_money = "Total : %s · Banque : %s · Espèces : %s",
        wh_row_empty_owned = "Aucun entrepôt possédé (0/%d)",
        wh_hub_body = "Rang : %s (%d XP) | Banque : %s\nGains totaux : %s (Service : %s)\nLivraisons : %d | Parfaites : %d | Série : %d\nEntrepôts : %d/%d (+%d%% passif)\nFlotte active : %s",
        wh_detail_body = "Zone : %s | Catégorie : %s\nPrix : %s | Bonus livraison : +%d%%\nStatut : %s\nSolde BuckMe actuel : %s",
        wh_btn_owned_routes = "Mes entrepôts et tournées (5 arrêts)",
        wh_btn_buy_section = "Acheter des entrepôts",
        wh_btn_owned_section = "Mes entrepôts",
        wh_btn_fleet_stats = "Flotte et statistiques",
        wh_btn_close = "Fermer",
        wh_btn_back = "Retour",
        wh_btn_mark_gps = "GPS vers l'entrepôt",
        wh_btn_start_here = "Démarrer la livraison ici",
        wh_btn_start_logistics = "Lancer tournée logistique (5 arrêts)",
        wh_btn_buy_now = "Acheter (%s)",
        wh_fleet_title = "Vice Eats Logistics — Flotte et Stats",
        wh_fleet_body = "Fourgon d'entreprise : %s\nRang actuel : %s (%d XP)\n%s\nLivraisons : %d | Parfaites (100%%) : %d | Record série : %d\nGains : %s | Banque : %s | Espèces : %s",
        wh_fleet_ready = "Disponible au dépôt (%s)",
        wh_toast_logistics_started = "Tournée logistique (5 arrêts) prête à %s. Montez dans le fourgon pour 1/5.",
        obj_board_logistics_van = "Montez dans le fourgon d'entreprise à %s (tournée 5 arrêts).",
        toast_logistics_bonus_title = "Tournée logistique terminée (5/5)",
        toast_logistics_bonus_body = "Prime logistique (+40%%) : +$%d (+%d XP).",
        wh_status_owned = "Possédé",
        wh_status_available = "Disponible",
        wh_tier_small = "Petit dépôt",
        wh_tier_medium = "Hangar logistique",
        wh_tier_large = "Centre logistique",
        wh_empty_owned_body = "Vous ne possédez aucun entrepôt pour le moment.\nOuvrez 'Acheter des entrepôts' pour acquérir votre première base.",
        wh_owned_summary_row = "Possédés : %d · Bonus passif total : +%d%%",
        wh_toast_gps_set = "GPS défini vers %s.",
        wh_toast_finish_current = "Terminez ou annulez d'abord la commande en cours.",
        wh_toast_shift_started = "Service démarré depuis %s -> %s.",
        wh_toast_no_funds = "Fonds insuffisants : %s requis (disponible : %s).",
        wh_toast_bought = "%s acheté (+%d%%). Bonus total : +%d%%.",
        wh_sec_warehouses = "ENTREPÔTS",
        wh_sec_vehicles = "VÉHICULES",
        wh_sec_stats = "STATISTIQUES",
        wh_tab_owned = "POSSÉDÉS",
        wh_tab_for_sale = "À VENDRE",
        wh_tab_garage = "GARAGE",
        wh_tab_vans = "FOURGONS",
        wh_tab_trucks = "CAMIONS",
        wh_tab_career = "CARRIÈRE",
        wh_tab_perks = "ATOUTS",
        wh_act_start_route = "TOURNÉE 5x",
        wh_act_buy = "ACHETER",
        wh_act_equip = "ÉQUIPER",
        wh_act_call_veh = "APPELER",
        wh_act_waypoint = "GPS",
        wh_act_sort_near = "TRI : PROCHE",
        wh_act_sort_price = "TRI : PRIX",
        wh_act_close = "FERMER",
        wh_lbl_passive_bonus = "BONUS PASSIF",
        wh_lbl_price_status = "PRIX / STATUT",
        wh_lbl_distance = "DISTANCE",
        wh_lbl_logistics = "TOURNÉE LOGISTIQUE",
        wh_lbl_cargo_armor = "PROTECTION COLIS",
        wh_lbl_fleet_bonus = "BONUS FLOTTE",
        wh_lbl_active_badge = "ACTIF",
        wh_lbl_included = "INCLUS",
        wh_veh_class_van = "Fourgon de livraison",
        wh_veh_class_truck = "Camion de livraison",
        wh_veh_class_armored = "Camion blindé VIP",
        wh_toast_veh_bought = "%s acheté (+%d%% flotte, -%d%% dégâts) et équipé.",
        wh_toast_veh_equipped = "Véhicule de flotte actif : %s.",
        wh_toast_veh_called = "%s livré sur la route extérieure la plus proche.",
        wh_stat_card_rank = "Rang et progression",
        wh_stat_card_deliveries = "Historique livraisons",
        wh_stat_card_economy = "Économie et gains",
        wh_stat_card_empire = "Empire logistique",
        -- Menu natif statistiques (F11)
        stats_title = "LIVREUR · STATISTIQUES",
        stats_rank = "Rang",
        stats_bonuses = "Paie x%.2f · Pourboire +%.0f%%",
        stats_next_rank = "Suivant : %s (%d/%d)",
        stats_max_rank = "RANG MAXIMUM",
        stats_total_deliveries = "Livraisons totales",
        stats_perfect_deliveries = "Livraisons parfaites (100%%)",
        stats_streak = "Série / Record",
        stats_xp = "XP cumulée",
        stats_shift = "Service en cours",
        stats_shift_val = "%d · $%d",
        stats_total_earnings = "Gains totaux",
        stats_close_kb = "[F11 / Retour / Échap] Fermer",
        stats_close_pad = "[B / Rond] Fermer",
        -- Objectifs natifs (`VISE::_SHOW_OBJECTIVE`)
        obj_pickup_single = "Récupérez la commande au comptoir et chargez-la dans le véhicule.",
        obj_pickup_double_1 = "Récupérez le colis 1/2 et chargez-le dans le véhicule.",
        obj_pickup_double_2 = "Retournez au comptoir récupérer le colis 2/2.",
        obj_load_single = "Rangez la commande dans le coffre de votre véhicule.",
        obj_load_double = "Rangez le colis %d/%d dans le coffre de votre véhicule.",
        obj_drive_single = "Livrez la commande à %s (%s · %d%%)",
        obj_drive_double = "Livrez le colis %d/%d à %s (%s · %d%%)",
        obj_drive_single_chill = "Livrez la commande à %s",
        obj_drive_double_chill = "Livrez le colis %d/%d à %s",
        obj_drive_single_time = "Livrez la commande à %s (%s)",
        obj_drive_double_time = "Livrez le colis %d/%d à %s (%s)",
        obj_drive_single_dmg = "Livrez la commande à %s (%d%%)",
        obj_drive_double_dmg = "Livrez le colis %d/%d à %s (%d%%)",
        obj_unload_single = "Sortez la commande du coffre et livrez-la à la porte.",
        obj_unload_double = "Sortez le colis %d/%d du coffre et livrez-le à la porte.",
        obj_deliver_single = "Livrez la commande à la porte de %s (%s)",
        obj_deliver_double = "Livrez le colis %d/%d à la porte de %s (%s)",
        obj_deliver_single_chill = "Livrez la commande à la porte de %s",
        obj_deliver_double_chill = "Livrez le colis %d/%d à la porte de %s",
        obj_next_pickup = "Rendez-vous à %s pour la prochaine commande.",
        -- Toasts / Notifications
        toast_new_order = "Nouvelle livraison",
        toast_new_order_vip = "Nouvelle livraison VIP",
        toast_new_order_body = "Livraison à %.1f km — Temps : %s | %s (%s).",
        toast_new_order_body_chill = "Livraison à %.1f km | %s (%s).",
        toast_double_order_title = "Double commande (2 colis)",
        toast_double_order_body = "Chargez les deux colis avant de partir. 1/2 : %s · 2/2 : %s — Temps : %s.",
        toast_double_order_body_chill = "Chargez les deux colis avant de partir. 1/2 : %s · 2/2 : %s.",
        toast_double_pickup_next_title = "Colis 1/2 chargé",
        toast_double_pickup_next_body = "Il reste 1 colis à récupérer dans le magasin.",
        toast_double_all_loaded_title = "2/2 colis chargés",
        toast_double_all_loaded_body = "Conduisez jusqu'à la première livraison sur le GPS.",
        toast_double_stop_done_title = "Arrêt 1/2 livré",
        toast_double_stop_done_body = "Prochain arrêt (2/2) : %s.",
        toast_double_bonus_title = "Double tournée terminée",
        toast_double_bonus_body = "Bonus double livraison : +$%d (+%d XP).",
        toast_mod_silent_title = "Livraison silencieuse",
        toast_mod_silent_body = "Déposez devant la porte sans frapper pour +15%% de discrétion.",
        toast_mod_urgent_title = "Commande urgente",
        toast_mod_urgent_body = "Plat chaud : délai réduit, mais pourboire rapide x1.6.",
        toast_mod_curbside_title = "Remise au trottoir",
        toast_mod_curbside_body = "Ralentissez à l'arrivée : le client viendra au véhicule.",
        toast_curbside_fallback_title = "Client occupé",
        toast_curbside_fallback_body = "Descendez du véhicule et livrez à la porte.",
        toast_work_veh_title = "Véhicule de livraison prêt",
        toast_work_veh_body = "Garé à proximité et marqué d'une icône grise sur la minicarte.",
        toast_trunk_loaded_title = "Coffre chargé",
        toast_trunk_loaded_body = "Conduisez jusqu'au point de livraison sur le GPS.",
        toast_bike_loaded_title = "Commande sécurisée",
        toast_bike_loaded_body = "Rejoignez le point de livraison sur le GPS.",
        toast_veh_required_title = "Véhicule requis",
        toast_veh_required_body = "Approchez-vous d'un véhicule pour charger la commande.",
        toast_cargo_title = "État du colis",
        toast_cargo_damaged_light = "Attention ! Le choc a secoué la commande (%d%%).",
        toast_cargo_damaged_heavy = "Commande très abîmée (%d%%). Conduisez prudemment.",
        toast_cargo_damaged_beer = "Les bouteilles prennent des chocs ! État : %d%%.",
        toast_cargo_critical = "Colis presque détruit (%d%%) ! Un choc de plus sera fatal.",
        toast_cargo_critical_beer = "Bouteilles presque cassées (%d%%) ! Un choc de plus et c'est fini.",
        toast_cargo_ruined_title = "Commande détruite",
        toast_cargo_ruined_reason = "La commande a été détruite par les chocs.",
        toast_time_1min_title = "Temps limité",
        toast_time_1min_body = "Il reste 1 minute pour effectuer la livraison.",
        toast_time_20s_title = "Dépêchez-vous !",
        toast_time_20s_body = "Plus que 20 secondes avant l'expiration.",
        toast_order_expired_title = "Commande expirée",
        toast_order_expired_reason = "Commande expirée / temps écoulé.",
        toast_order_expired_streak = "%s Série réinitialisée à 0 (avant : %d).",
        toast_order_cancelled_title = "Livraison annulée",
        toast_order_cancelled_body = "Commande annulée. Livraisons effectuées : %d ($%d).",
        toast_order_cancelled_streak = "Commande annulée. Série à 0. Livraisons : %d ($%d).",
        toast_next_pickup_title = "Prochaine commande",
        toast_next_pickup_body = "Allez à %s (%.1f km) · Fin de service (%s).",
        toast_shift_ended_title = "Service terminé",
        toast_shift_ended_body = "%d livraisons · $%d gagnés.",
        toast_shift_ended_streak = "%d livraisons · $%d gagnés · Série conservée : %d.",
        toast_delivery_done_title = "Livraison terminée",
        toast_delivery_rank_streak = "%s · Série : %d",
        toast_delivery_tip_rank_streak = "Pourboire rapide inclus · %s · Série : %d",
        toast_delivery_vip_rank_streak = "Commande VIP · %s · Série : %d",
        toast_delivery_vip_tip_rank_streak = "Commande VIP · Pourboire rapide · %s · Série : %d",
        toast_delivery_simple_tip = "Pourboire rapide inclus.",
        toast_delivery_simple_base = "Tarif standard versé.",
        toast_delivery_fallback_cash = "+$%d · %s",
        toast_rank_up_title = "Nouveau rang : %s !",
        toast_incapacitated = "Vous êtes hors d'état",
        toast_coords_err = "Impossible de lire les coordonnées du joueur",
        hint_debug_title = "Débogage Livraison",
        hint_debug_body = "État, coordonnées et blips enregistrés dans vise.log.",
        hint_coords_title = "Coordonnées du comptoir",
        hint_coords_body = "pickupCoords enregistrées dans vise.log.",
        -- Rangs et déblocages
        rank_novato_name = "Débutant",
        rank_novato_hint = "Livraisons locales standard (0,4 – 1,2 km) débloquées.",
        rank_express_name = "Livreur Express",
        rank_express_hint = "Trajets plus longs (1,2 – 2,8 km), meilleure paie (+15%) et +15% de pourboire débloqués.",
        rank_vip_name = "Livreur VIP",
        rank_vip_hint = "Grosses commandes VIP (2,8 – 5,5 km), délai étendu et +30% de pourboire débloqués.",
        -- Catalogue des commandes
        item_hot_food_box = "Boîte de repas chaud",
        item_meal_box = "Boîte de menu à emporter",
        item_thermal_bag = "Sac isotherme de livraison",
        item_fastfood_bag = "Sac scellé de fast-food",
        item_ecola_pack = "Pack de canettes eCola",
        item_sprunk_pack = "Pack de canettes Sprunk",
        item_azteca_pack = "Pack de canettes Azteca Gold",
        item_piswasser_pack = "Pack de bières Pißwasser",
        item_barracho_pack = "Pack de bières Barracho",
        item_piswasser_crate = "Caisse de bières Pißwasser",
        item_pizza_box = "Boîte à pizza 24/7",
        item_247_bag = "Sac scellé d'épicerie 24/7",
        item_pantry_box = "Carton de courses 24/7",
        item_vip_catering = "Lot VIP traiteur soirée",
        item_vip_beer = "Caisse VIP de bières Pißwasser",
        item_vip_cans = "Pack VIP de canettes soirée",
    },

    pt = {
        -- Prompts nativos (sem letra fixa para adaptar ao teclado e controle)
        prompt_start = "INICIAR ENTREGA (%s)",
        prompt_pickup = "PEGAR PEDIDO",
        prompt_trunk_stow = "GUARDAR NO PORTA-MALAS",
        prompt_trunk_open_stow = "ABRIR PORTA-MALAS E GUARDAR",
        prompt_bike_stow = "GUARDAR NA MOTO",
        prompt_trunk_unload = "TIRAR DO PORTA-MALAS",
        prompt_trunk_open_unload = "ABRIR PORTA-MALAS E TIRAR",
        prompt_bike_unload = "TIRAR DA MOTO",
        prompt_deliver = "ENTREGAR PEDIDO",
        prompt_curbside_deliver = "ENTREGAR NA CALÇADA",
        -- Blips e rótulos
        blip_order = "Pedido",
        blip_delivery = "Entrega",
        blip_next_delivery = "2ª Entrega",
        blip_work_vehicle = "Veículo de entrega",
        hud_time = "TEMPO",
        hud_cargo = "PEDIDO",
        hud_badge_vip = "VIP",
        hud_badge_streak = "SEQUÊNCIA x%d",
        hud_badge_silent = "SILENCIOSA",
        hud_badge_urgent = "URGENTE",
        hud_badge_curbside = "NA CALÇADA",
        hud_env_night = "NOITE +%d%%",
        hud_env_rain = "CHUVA +%d%%",
        hud_env_storm = "TEMPESTADE +%d%%",
        hud_env_night_rain = "NOITE/CHUVA +%d%%",
        hud_env_night_storm = "NOITE/TEMPESTADE +%d%%",
        hud_end_shift = "ENCERRAR TURNO",
        hud_end_shift_pad = "Segurar B / Bola",
        hud_end_shift_kb = "Backspace",
        hud_next_stop = "%s · %.1f km",
        -- Modos de jogo (Realista vs Relaxado)
        mode_realistic_name = "Realista",
        mode_chill_name = "Relaxado (Só entrega)",
        stats_gameplay_mode = "Modo (selecione p/ trocar)",
        toast_mode_switched_title = "Modo de jogo",
        toast_mode_realistic_body = "Modo Realista ativo: dano à carga e cronômetro ligados.",
        toast_mode_chill_body = "Modo Relaxado ativo: sem dano à carga e sem cronômetro.",
        -- App móvel VICE EATS
        app_title = "VICE EATS",
        app_status_online = "Online",
        app_status_offline = "Offline",
        app_btn_go_online = "Ficar online (Iniciar turno)",
        app_btn_go_offline = "Ficar offline (Encerrar turno)",
        app_btn_cancel_order = "Cancelar pedido",
        app_btn_active_order = "Pedido atual",
        app_btn_job_board = "Pedidos disponíveis",
        app_btn_stats = "Perfil e estatísticas",
        app_btn_settings = "Ajustes",
        app_btn_profile = "Perfil e estatísticas",
        app_btn_remark_gps = "Remarcar GPS",
        app_btn_replace_van = "Pedir van substituta",
        app_btn_refresh_offers = "Atualizar ofertas",
        app_btn_back = "Voltar",
        app_btn_close = "Fechar Vice Eats",
        app_mode_row = "Modo: %s",
        app_yes = "Sim",
        app_no = "Não",
        app_home_summary = "%s · %d XP · $%d · %d entregas",
        app_set_cargo_dmg = "Dano à carga: %s",
        app_set_timer = "Cronômetro: %s",
        app_set_uniform = "Uniforme de trabalho: %s",
        app_set_work_veh = "Van de entrega: %s",
        app_set_customer_npc = "Cliente NPC na porta: %s",
        app_tag_double = "DUPLO",
        app_active_stop = "Parada %d/%d · %s",
        app_stats_deliveries_row = "Entregas: %d · Perfeitas (100%%): %d",
        app_stats_earnings_row = "Turno: $%d · Total: $%d",
        app_toast_offer_accepted = "Pedido aceito em %s (%.1f km). Rota marcada no GPS.",
        app_toast_gps_remarked = "Rota do GPS atualizada no mapa.",
        app_toast_van_on_foot_only = "Saia do veículo para pedir uma van substituta.",
        toast_reroute_title = "Mudança de endereço",
        toast_reroute_body = "O cliente foi para %s (+$%d).",
        toast_catering_order_title = "Catering VIP (3 paradas)",
        toast_catering_order_body = "1) %s · 2) %s · 3) %s | %s",
        toast_catering_order_body_chill = "1) %s · 2) %s · 3) %s",
        toast_catering_bonus_title = "Catering VIP concluído (3/3)",
        toast_catering_bonus_body = "Bônus catering: +$%d (+%d XP).",
        rank_perk_novato = "Bônus: Padrão (alcance Express para vantagens)",
        rank_perk_express = "Bônus: -20% dano frágeis · +15s Urgente",
        rank_perk_vip = "Bônus: -35% frágeis · -15% dano · +30s Urg. · +20% gorj. 100% · Catering 3x",
        -- Galpões logísticos (F9 — Vice Eats Logistics)
        wh_title = "VICE EATS LOGISTICS — F9",
        wh_row_rank_xp = "Ranque: %s (%d XP) · Banco: %s",
        wh_row_earnings = "Ganhos: %s · Turno: %s",
        wh_row_summary = "Entregas: %d · Seq.: %d · Galpões: %d/%d (+%d%%)",
        wh_row_bank_wallet = "Banco BuckMe: %s · Dinheiro: %s",
        wh_row_detail_zone = "Zona: %s · Bônus passivo: +%d%%",
        wh_row_detail_price = "Preço: %s · Status: %s",
        wh_row_detail_bank = "Saldo BuckMe: %s",
        wh_row_fleet_van = "Frota: %s",
        wh_row_fleet_deliv = "Entregas: %d · Perfeitas: %d · Melhor seq.: %d",
        wh_row_fleet_money = "Total: %s · Banco: %s · Dinheiro: %s",
        wh_row_empty_owned = "Nenhum galpão adquirido (0/%d)",
        wh_hub_body = "Ranque: %s (%d XP) | Banco: %s\nGanhos totais: %s (Turno: %s)\nEntregas: %d | Perfeitas: %d | Sequência: %d\nGalpões: %d/%d (+%d%% passivo)\nFrota ativa: %s",
        wh_detail_body = "Zona: %s | Nível: %s\nPreço: %s | Bônus entrega: +%d%%\nStatus: %s\nSaldo BuckMe atual: %s",
        wh_btn_owned_routes = "Meus galpões e rotas (5 entregas)",
        wh_btn_buy_section = "Comprar galpões",
        wh_btn_owned_section = "Meus galpões",
        wh_btn_fleet_stats = "Frota e estatísticas",
        wh_btn_close = "Fechar",
        wh_btn_back = "Voltar",
        wh_btn_mark_gps = "Marcar GPS para o galpão",
        wh_btn_start_here = "Iniciar entrega daqui",
        wh_btn_start_logistics = "Iniciar rota logística (5 entregas)",
        wh_btn_buy_now = "Comprar (%s)",
        wh_fleet_title = "Vice Eats Logistics — Frota e Stats",
        wh_fleet_body = "Van da empresa: %s\nRanque atual: %s (%d XP)\n%s\nEntregas: %d | Perfeitas (100%%): %d | Melhor seq.: %d\nGanhos: %s | Banco: %s | Dinheiro: %s",
        wh_fleet_ready = "Disponível no galpão (%s)",
        wh_toast_logistics_started = "Rota logística (5 entregas) pronta em %s. Entre na van para sair a 1/5.",
        obj_board_logistics_van = "Entre na van da empresa em %s (rota de 5 entregas).",
        toast_logistics_bonus_title = "Rota logística concluída (5/5)",
        toast_logistics_bonus_body = "Bônus logístico (+40%%): +$%d (+%d XP).",
        wh_status_owned = "Adquirido",
        wh_status_available = "Disponível",
        wh_tier_small = "Depósito pequeno",
        wh_tier_medium = "Galpão logístico",
        wh_tier_large = "Centro logístico",
        wh_empty_owned_body = "Você ainda não possui galpões.\nAbra 'Comprar galpões' para adquirir sua primeira base logística.",
        wh_owned_summary_row = "Galpões: %d · Bônus passivo total: +%d%%",
        wh_toast_gps_set = "GPS marcado para %s.",
        wh_toast_finish_current = "Conclua ou cancele o pedido atual primeiro.",
        wh_toast_shift_started = "Turno iniciado em %s -> %s.",
        wh_toast_no_funds = "Saldo insuficiente: precisa de %s (disponível: %s).",
        wh_toast_bought = "%s comprado (+%d%%). Bônus total: +%d%%.",
        wh_sec_warehouses = "GALPÕES",
        wh_sec_vehicles = "VEÍCULOS",
        wh_sec_stats = "ESTATÍSTICAS",
        wh_tab_owned = "ADQUIRIDOS",
        wh_tab_for_sale = "À VENDA",
        wh_tab_garage = "GARAGEM",
        wh_tab_vans = "VANS",
        wh_tab_trucks = "CAMINHÕES",
        wh_tab_career = "CARREIRA",
        wh_tab_perks = "VANTAGENS",
        wh_act_start_route = "ROTA 5 ENTREGAS",
        wh_act_buy = "COMPRAR",
        wh_act_equip = "ATIVAR",
        wh_act_call_veh = "CHAMAR VEÍCULO",
        wh_act_waypoint = "MARCAR GPS",
        wh_act_sort_near = "ORDEM: PERTO",
        wh_act_sort_price = "ORDEM: PREÇO",
        wh_act_close = "FECHAR",
        wh_lbl_passive_bonus = "BÔNUS PASSIVO",
        wh_lbl_price_status = "PREÇO / STATUS",
        wh_lbl_distance = "DISTÂNCIA",
        wh_lbl_logistics = "ROTA LOGÍSTICA",
        wh_lbl_cargo_armor = "PROTEÇÃO CARGA",
        wh_lbl_fleet_bonus = "BÔNUS FROTA",
        wh_lbl_active_badge = "ATIVO",
        wh_lbl_included = "INCLUÍDA",
        wh_veh_class_van = "Van de entrega",
        wh_veh_class_truck = "Caminhão de entrega",
        wh_veh_class_armored = "Caminhão blindado VIP",
        wh_toast_veh_bought = "%s comprado (+%d%% frota, -%d%% dano) e ativado.",
        wh_toast_veh_equipped = "Veículo ativo da frota: %s.",
        wh_toast_veh_called = "%s enviado para a rua externa mais próxima.",
        wh_stat_card_rank = "Ranque e Progresso",
        wh_stat_card_deliveries = "Histórico de Entregas",
        wh_stat_card_economy = "Economia e Ganhos",
        wh_stat_card_empire = "Império Logístico",
        -- Menu nativo de estatísticas (F11)
        stats_title = "ENTREGADOR · ESTATÍSTICAS",
        stats_rank = "Ranque",
        stats_bonuses = "Base x%.2f · Gorjeta +%.0f%%",
        stats_next_rank = "Próximo: %s (%d/%d)",
        stats_max_rank = "RANQUE MÁXIMO",
        stats_total_deliveries = "Entregas totais",
        stats_perfect_deliveries = "Entregas perfeitas (100%%)",
        stats_streak = "Sequência / Recorde",
        stats_xp = "XP acumulada",
        stats_shift = "Turno atual",
        stats_shift_val = "%d · $%d",
        stats_total_earnings = "Ganhos totais",
        stats_close_kb = "[F11 / Backspace / Esc] Fechar",
        stats_close_pad = "[B / Bola] Fechar",
        -- Objetivos nativos (`VISE::_SHOW_OBJECTIVE`)
        obj_pickup_single = "Pegue o pedido no balcão e coloque-o no veículo.",
        obj_pickup_double_1 = "Pegue o pacote 1/2 e coloque-o no veículo.",
        obj_pickup_double_2 = "Volte ao balcão e pegue o pacote 2/2.",
        obj_load_single = "Guarde o pedido no porta-malas do seu veículo.",
        obj_load_double = "Guarde o pacote %d/%d no porta-malas do seu veículo.",
        obj_drive_single = "Entregue o pedido em %s (%s · %d%%)",
        obj_drive_double = "Entregue o pacote %d/%d em %s (%s · %d%%)",
        obj_drive_single_chill = "Entregue o pedido em %s",
        obj_drive_double_chill = "Entregue o pacote %d/%d em %s",
        obj_drive_single_time = "Entregue o pedido em %s (%s)",
        obj_drive_double_time = "Entregue o pacote %d/%d em %s (%s)",
        obj_drive_single_dmg = "Entregue o pedido em %s (%d%%)",
        obj_drive_double_dmg = "Entregue o pacote %d/%d em %s (%d%%)",
        obj_unload_single = "Tire o pedido do porta-malas e entregue na porta.",
        obj_unload_double = "Tire o pacote %d/%d do porta-malas e entregue na porta.",
        obj_deliver_single = "Entregue o pedido na porta de %s (%s)",
        obj_deliver_double = "Entregue o pacote %d/%d na porta de %s (%s)",
        obj_deliver_single_chill = "Entregue o pedido na porta de %s",
        obj_deliver_double_chill = "Entregue o pacote %d/%d na porta de %s",
        obj_next_pickup = "Vá até %s para o próximo pedido.",
        -- Toasts / Notificações
        toast_new_order = "Novo pedido",
        toast_new_order_vip = "Novo pedido VIP",
        toast_new_order_body = "Entrega em %.1f km — Tempo: %s | %s (%s).",
        toast_new_order_body_chill = "Entrega em %.1f km | %s (%s).",
        toast_double_order_title = "Pedido duplo (2 pacotes)",
        toast_double_order_body = "Carregue os dois pacotes antes de sair. 1/2: %s · 2/2: %s — Tempo: %s.",
        toast_double_order_body_chill = "Carregue os dois pacotes antes de sair. 1/2: %s · 2/2: %s.",
        toast_double_pickup_next_title = "Pacote 1/2 carregado",
        toast_double_pickup_next_body = "Falta 1 pacote para pegar na loja.",
        toast_double_all_loaded_title = "2/2 pacotes carregados",
        toast_double_all_loaded_body = "Dirija até a primeira entrega marcada no GPS.",
        toast_double_stop_done_title = "Parada 1/2 entregue",
        toast_double_stop_done_body = "Próxima parada (2/2): %s.",
        toast_double_bonus_title = "Rota dupla concluída",
        toast_double_bonus_body = "Bônus de rota dupla: +$%d (+%d XP).",
        toast_mod_silent_title = "Entrega silenciosa",
        toast_mod_silent_body = "Deixe na porta sem bater para ganhar +15%% de discrição.",
        toast_mod_urgent_title = "Pedido urgente",
        toast_mod_urgent_body = "Comida quente: prazo curto, mas gorjeta rápida x1.6.",
        toast_mod_curbside_title = "Entrega na calçada",
        toast_mod_curbside_body = "Reduza ao chegar: o cliente virá até o veículo.",
        toast_curbside_fallback_title = "Cliente ocupado",
        toast_curbside_fallback_body = "Desça do veículo e entregue o pedido na porta.",
        toast_work_veh_title = "Veículo de entrega pronto",
        toast_work_veh_body = "Estacionado por perto e marcado em cinza no minimapa.",
        toast_trunk_loaded_title = "Porta-malas carregado",
        toast_trunk_loaded_body = "Dirija até o ponto de entrega marcado no GPS.",
        toast_bike_loaded_title = "Pedido preso",
        toast_bike_loaded_body = "Vá até o ponto de entrega marcado no GPS.",
        toast_veh_required_title = "Veículo necessário",
        toast_veh_required_body = "Aproxime-se de um veículo para guardar o pedido.",
        toast_cargo_title = "Estado do pedido",
        toast_cargo_damaged_light = "Cuidado! A batida sacudiu o pedido (%d%%).",
        toast_cargo_damaged_heavy = "Pedido bem danificado (%d%%). Dirija com cuidado.",
        toast_cargo_damaged_beer = "As garrafas estão batendo! Integridade: %d%%.",
        toast_cargo_critical = "Pedido quase destruído (%d%%)! Mais uma batida e já era.",
        toast_cargo_critical_beer = "Garrafas quase quebradas (%d%%)! Outra batida estraga o pedido.",
        toast_cargo_ruined_title = "Pedido destruído",
        toast_cargo_ruined_reason = "O pedido foi destruído pelas batidas.",
        toast_time_1min_title = "Tempo limite",
        toast_time_1min_body = "Falta 1 minuto para concluir a entrega.",
        toast_time_20s_title = "Corra!",
        toast_time_20s_body = "Faltam 20 segundos antes do pedido expirar.",
        toast_order_expired_title = "Pedido expirado",
        toast_order_expired_reason = "Pedido expirado / tempo esgotado.",
        toast_order_expired_streak = "%s Sequência zerada (antes: %d).",
        toast_order_cancelled_title = "Entrega cancelada",
        toast_order_cancelled_body = "Pedido cancelado. Entregas feitas: %d ($%d).",
        toast_order_cancelled_streak = "Pedido cancelado. Sequência zerada. Entregas: %d ($%d).",
        toast_next_pickup_title = "Próximo pedido",
        toast_next_pickup_body = "Vá a %s (%.1f km) · Encerrar turno (%s).",
        toast_shift_ended_title = "Turno encerrado",
        toast_shift_ended_body = "%d entregas · $%d ganhos.",
        toast_shift_ended_streak = "%d entregas · $%d ganhos · Sequência mantida: %d.",
        toast_delivery_done_title = "Entrega concluída",
        toast_delivery_rank_streak = "%s · Sequência: %d",
        toast_delivery_tip_rank_streak = "Gorjeta rápida incluída · %s · Sequência: %d",
        toast_delivery_vip_rank_streak = "Pedido VIP · %s · Sequência: %d",
        toast_delivery_vip_tip_rank_streak = "Pedido VIP · Gorjeta rápida · %s · Sequência: %d",
        toast_delivery_simple_tip = "Gorjeta rápida incluída.",
        toast_delivery_simple_base = "Tarifa padrão paga.",
        toast_delivery_fallback_cash = "+$%d · %s",
        toast_rank_up_title = "Novo ranque: %s!",
        toast_incapacitated = "Você ficou incapacitado",
        toast_coords_err = "Não foi possível ler as coordenadas do jogador",
        hint_debug_title = "Depuração Entrega",
        hint_debug_body = "Estado, coordenadas e blips salvos em vise.log.",
        hint_coords_title = "Coordenadas do balcão",
        hint_coords_body = "pickupCoords salvas em vise.log.",
        -- Ranques e desbloqueios
        rank_novato_name = "Novato",
        rank_novato_hint = "Entregas padrão próximas (0,4 – 1,2 km) desbloqueadas.",
        rank_express_name = "Entregador Express",
        rank_express_hint = "Rotas maiores (1,2 – 2,8 km), pagamento base (+15%) e +15% de gorjeta desbloqueados.",
        rank_vip_name = "Entregador VIP",
        rank_vip_hint = "Pedidos VIP grandes (2,8 – 5,5 km), prazo maior e +30% de gorjeta desbloqueados.",
        -- Catálogo de pedidos
        item_hot_food_box = "Caixa de comida quente",
        item_meal_box = "Caixa de refeição pronta",
        item_thermal_bag = "Bolsa térmica de entrega",
        item_fastfood_bag = "Sacola fechada de fast-food",
        item_ecola_pack = "Pack de latas eCola",
        item_sprunk_pack = "Pack de latas Sprunk",
        item_azteca_pack = "Pack de latas Azteca Gold",
        item_piswasser_pack = "Pack de cervejas Pißwasser",
        item_barracho_pack = "Pack de cervejas Barracho",
        item_piswasser_crate = "Engradado de Pißwasser",
        item_pizza_box = "Caixa de pizza 24/7",
        item_247_bag = "Sacola fechada do 24/7",
        item_pantry_box = "Caixa de compras 24/7",
        item_vip_catering = "Lote VIP de festa",
        item_vip_beer = "Engradado VIP Pißwasser",
        item_vip_cans = "Pack VIP de latas",
    },

    de = {
        -- Native Prompts (ohne feste Tastensymbole für Tastatur & Controller)
        prompt_start = "LIEFERUNG STARTEN (%s)",
        prompt_pickup = "BESTELLUNG NEHMEN",
        prompt_trunk_stow = "IN KOFFERRAUM LEGEN",
        prompt_trunk_open_stow = "KOFFERRAUM ÖFFNEN & VERSTAUEN",
        prompt_bike_stow = "AM MOTORRAD VERSTAUEN",
        prompt_trunk_unload = "AUS KOFFERRAUM NEHMEN",
        prompt_trunk_open_unload = "KOFFERRAUM ÖFFNEN & NEHMEN",
        prompt_bike_unload = "VOM MOTORRAD NEHMEN",
        prompt_deliver = "BESTELLUNG ABGEBEN",
        prompt_curbside_deliver = "AM BORDSTEIN ÜBERGEBEN",
        -- Blips & Bezeichnungen
        blip_order = "Bestellung",
        blip_delivery = "Lieferung",
        blip_next_delivery = "2. Stopp",
        blip_work_vehicle = "Lieferfahrzeug",
        hud_time = "ZEIT",
        hud_cargo = "PAKET",
        hud_badge_vip = "VIP",
        hud_badge_streak = "SERIE x%d",
        hud_badge_silent = "LEISE",
        hud_badge_urgent = "EILIG",
        hud_badge_curbside = "BORDSTEIN",
        hud_env_night = "NACHT +%d%%",
        hud_env_rain = "REGEN +%d%%",
        hud_env_storm = "STURM +%d%%",
        hud_env_night_rain = "NACHT/REGEN +%d%%",
        hud_env_night_storm = "NACHT/STURM +%d%%",
        hud_end_shift = "SCHICHT BEENDEN",
        hud_end_shift_pad = "B / Kreis halten",
        hud_end_shift_kb = "Rücktaste",
        hud_next_stop = "%s · %.1f km",
        -- Spielmodi (Realistisch vs Entspannt)
        mode_realistic_name = "Realistisch",
        mode_chill_name = "Entspannt (Nur Lieferung)",
        stats_gameplay_mode = "Modus (zum Wechseln wählen)",
        toast_mode_switched_title = "Spielmodus",
        toast_mode_realistic_body = "Realistisch aktiv: Ladungsschaden und Timer eingeschaltet.",
        toast_mode_chill_body = "Entspannt aktiv: kein Ladungsschaden und kein Countdown.",
        -- Handy-App VICE EATS
        app_title = "VICE EATS",
        app_status_online = "Online",
        app_status_offline = "Offline",
        app_btn_go_online = "Online gehen (Schicht starten)",
        app_btn_go_offline = "Offline gehen (Schicht beenden)",
        app_btn_cancel_order = "Bestellung abbrechen",
        app_btn_active_order = "Aktuelle Bestellung",
        app_btn_job_board = "Verfügbare Aufträge",
        app_btn_stats = "Profil & Statistik",
        app_btn_settings = "Einstellungen",
        app_btn_profile = "Profil & Statistik",
        app_btn_remark_gps = "Navi neu setzen",
        app_btn_replace_van = "Ersatz-Lieferwagen anfordern",
        app_btn_refresh_offers = "Angebote aktualisieren",
        app_btn_back = "Zurück",
        app_btn_close = "Vice Eats schließen",
        app_mode_row = "Modus: %s",
        app_yes = "Ja",
        app_no = "Nein",
        app_home_summary = "%s · %d EP · $%d · %d Lieferungen",
        app_set_cargo_dmg = "Ladungsschaden: %s",
        app_set_timer = "Timer: %s",
        app_set_uniform = "Arbeitsuniform: %s",
        app_set_work_veh = "Lieferwagen: %s",
        app_set_customer_npc = "Kunden-NPC an der Tür: %s",
        app_tag_double = "DOPPEL",
        app_active_stop = "Stopp %d/%d · %s",
        app_stats_deliveries_row = "Lieferungen: %d · Perfekt (100%%): %d",
        app_stats_earnings_row = "Schicht: $%d · Gesamt: $%d",
        app_toast_offer_accepted = "Auftrag bei %s (%.1f km) angenommen. Route gesetzt.",
        app_toast_gps_remarked = "Navi-Route auf der Karte aktualisiert.",
        app_toast_van_on_foot_only = "Steig aus, um einen Ersatz-Lieferwagen anzufordern.",
        toast_reroute_title = "Adressänderung",
        toast_reroute_body = "Kunde ist jetzt bei %s (+$%d).",
        toast_catering_order_title = "VIP-Catering (3 Stopps)",
        toast_catering_order_body = "1) %s · 2) %s · 3) %s | %s",
        toast_catering_order_body_chill = "1) %s · 2) %s · 3) %s",
        toast_catering_bonus_title = "VIP-Catering abgeschlossen (3/3)",
        toast_catering_bonus_body = "Catering-Bonus: +$%d (+%d XP).",
        rank_perk_novato = "Vorteil: Standard (Express schaltet Vorteile frei)",
        rank_perk_express = "Vorteil: -20% Fragil-Schaden · +15s Eilig",
        rank_perk_vip = "Vorteil: -35% Fragil · -15% Schaden · +30s Eilig · +20% 100%-Trinkg. · 3x Catering",
        -- Logistik-Lagerhäuser (F9 — Vice Eats Logistics)
        wh_title = "VICE EATS LOGISTICS — F9",
        wh_row_rank_xp = "Rang: %s (%d XP) · Bank: %s",
        wh_row_earnings = "Verdienst: %s · Schicht: %s",
        wh_row_summary = "Lieferungen: %d · Serie: %d · Lager: %d/%d (+%d%%)",
        wh_row_bank_wallet = "BuckMe-Bank: %s · Bargeld: %s",
        wh_row_detail_zone = "Gebiet: %s · Passivbonus: +%d%%",
        wh_row_detail_price = "Preis: %s · Status: %s",
        wh_row_detail_bank = "BuckMe-Guthaben: %s",
        wh_row_fleet_van = "Flotte: %s",
        wh_row_fleet_deliv = "Lieferungen: %d · Perfekt: %d · Beste Serie: %d",
        wh_row_fleet_money = "Gesamt: %s · Bank: %s · Bargeld: %s",
        wh_row_empty_owned = "Noch keine Lagerhäuser (0/%d)",
        wh_hub_body = "Rang: %s (%d XP) | Bank: %s\nGesamtverdienst: %s (Schicht: %s)\nLieferungen: %d | Perfekt: %d | Serie: %d\nLagerhäuser: %d/%d (+%d%% passiv)\nAktive Flotte: %s",
        wh_detail_body = "Gebiet: %s | Klasse: %s\nPreis: %s | Lieferbonus: +%d%%\nStatus: %s\nAktuelles BuckMe-Guthaben: %s",
        wh_btn_owned_routes = "Meine Lager & Routen (5 Stopps)",
        wh_btn_buy_section = "Lagerhäuser kaufen",
        wh_btn_owned_section = "Meine Lagerhäuser",
        wh_btn_fleet_stats = "Flotte & Statistiken",
        wh_btn_close = "Schließen",
        wh_btn_back = "Zurück",
        wh_btn_mark_gps = "GPS zum Lager setzen",
        wh_btn_start_here = "Lieferung von hier starten",
        wh_btn_start_logistics = "Logistikroute starten (5 Stopps)",
        wh_btn_buy_now = "Kaufen (%s)",
        wh_fleet_title = "Vice Eats Logistics — Flotte & Stats",
        wh_fleet_body = "Firmenwagen: %s\nAktueller Rang: %s (%d XP)\n%s\nLieferungen: %d | Perfekt (100%%): %d | Beste Serie: %d\nVerdienst: %s | Bank: %s | Bargeld: %s",
        wh_fleet_ready = "Bereit am Lager (%s)",
        wh_toast_logistics_started = "Logistikroute (5 Stopps) bereit bei %s. Steig in den Lieferwagen für 1/5.",
        obj_board_logistics_van = "Steig in den Firmenwagen bei %s (5-Stopp-Route).",
        toast_logistics_bonus_title = "Logistikroute abgeschlossen (5/5)",
        toast_logistics_bonus_body = "Logistik-Bonus (+40%%): +$%d (+%d XP).",
        wh_status_owned = "Im Besitz",
        wh_status_available = "Verfügbar",
        wh_tier_small = "Kleines Depot",
        wh_tier_medium = "Logistikhalle",
        wh_tier_large = "Logistikzentrum",
        wh_empty_owned_body = "Du besitzt noch keine Lagerhäuser.\nÖffne 'Lagerhäuser kaufen', um deinen ersten Standort zu erwerben.",
        wh_owned_summary_row = "Lagerhäuser: %d · Passiver Gesamtbonus: +%d%%",
        wh_toast_gps_set = "GPS auf %s gesetzt.",
        wh_toast_finish_current = "Schließe erst den aktiven Auftrag ab oder brich ihn ab.",
        wh_toast_shift_started = "Schicht gestartet ab %s -> %s.",
        wh_toast_no_funds = "Nicht genug Guthaben: %s benötigt (verfügbar: %s).",
        wh_toast_bought = "%s gekauft (+%d%%). Gesamtbonus: +%d%%.",
        wh_sec_warehouses = "LAGERHÄUSER",
        wh_sec_vehicles = "FAHRZEUGE",
        wh_sec_stats = "STATISTIKEN",
        wh_tab_owned = "IM BESITZ",
        wh_tab_for_sale = "ZU KAUFEN",
        wh_tab_garage = "GARAGE",
        wh_tab_vans = "LIEFERWAGEN",
        wh_tab_trucks = "LKWS",
        wh_tab_career = "KARRIERE",
        wh_tab_perks = "VORTEILE",
        wh_act_start_route = "5-STOPP-ROUTE",
        wh_act_buy = "KAUFEN",
        wh_act_equip = "AUSRÜSTEN",
        wh_act_call_veh = "RUFEN",
        wh_act_waypoint = "WEGPUNKT",
        wh_act_sort_near = "SORT: NÄHE",
        wh_act_sort_price = "SORT: PREIS",
        wh_act_close = "SCHLIESSEN",
        wh_lbl_passive_bonus = "PASSIVBONUS",
        wh_lbl_price_status = "PREIS / STATUS",
        wh_lbl_distance = "ENTFERNUNG",
        wh_lbl_logistics = "LOGISTIKROUTE",
        wh_lbl_cargo_armor = "LADUNGSSCHUTZ",
        wh_lbl_fleet_bonus = "FLOTTENBONUS",
        wh_lbl_active_badge = "AKTIV",
        wh_lbl_included = "INKLUSIVE",
        wh_veh_class_van = "Lieferwagen",
        wh_veh_class_truck = "Kasten-LKW",
        wh_veh_class_armored = "Gepanzerter VIP-LKW",
        wh_toast_veh_bought = "%s gekauft (+%d%% Flotte, -%d%% Schaden) und ausgerüstet.",
        wh_toast_veh_equipped = "Aktives Flottenfahrzeug: %s.",
        wh_toast_veh_called = "%s auf die nächste Außenstraße geliefert.",
        wh_stat_card_rank = "Rang & Fortschritt",
        wh_stat_card_deliveries = "Lieferverlauf",
        wh_stat_card_economy = "Finanzen & Verdienst",
        wh_stat_card_empire = "Logistik-Imperium",
        -- Natives Statistikmenü (F11)
        stats_title = "LIEFERANT · STATISTIK",
        stats_rank = "Rang",
        stats_bonuses = "Lohn x%.2f · Trinkgeld +%.0f%%",
        stats_next_rank = "Nächster: %s (%d/%d)",
        stats_max_rank = "MAXIMALRANG",
        stats_total_deliveries = "Lieferungen gesamt",
        stats_perfect_deliveries = "Perfekte Lieferungen (100%%)",
        stats_streak = "Serie / Rekord",
        stats_xp = "Gesamt-EP",
        stats_shift = "Aktuelle Schicht",
        stats_shift_val = "%d · $%d",
        stats_total_earnings = "Gesamteinnahmen",
        stats_close_kb = "[F11 / Rücktaste / Esc] Schließen",
        stats_close_pad = "[B / Kreis] Schließen",
        -- Native Missionsziele (`VISE::_SHOW_OBJECTIVE`)
        obj_pickup_single = "Hole die Bestellung am Tresen ab und lade sie ins Fahrzeug.",
        obj_pickup_double_1 = "Hole Paket 1/2 ab und lade es ins Fahrzeug.",
        obj_pickup_double_2 = "Geh zurück zum Tresen und hole Paket 2/2.",
        obj_load_single = "Verstaue die Bestellung im Kofferraum deines Fahrzeugs.",
        obj_load_double = "Verstaue Paket %d/%d im Kofferraum deines Fahrzeugs.",
        obj_drive_single = "Liefere die Bestellung an %s (%s · %d%%)",
        obj_drive_double = "Liefere Paket %d/%d an %s (%s · %d%%)",
        obj_drive_single_chill = "Liefere die Bestellung an %s",
        obj_drive_double_chill = "Liefere Paket %d/%d an %s",
        obj_drive_single_time = "Liefere die Bestellung an %s (%s)",
        obj_drive_double_time = "Liefere Paket %d/%d an %s (%s)",
        obj_drive_single_dmg = "Liefere die Bestellung an %s (%d%%)",
        obj_drive_double_dmg = "Liefere Paket %d/%d an %s (%d%%)",
        obj_unload_single = "Nimm die Bestellung aus dem Kofferraum und liefere sie ab.",
        obj_unload_double = "Nimm Paket %d/%d aus dem Kofferraum und liefere es ab.",
        obj_deliver_single = "Liefere die Bestellung an der Tür von %s ab (%s)",
        obj_deliver_double = "Liefere Paket %d/%d an der Tür von %s ab (%s)",
        obj_deliver_single_chill = "Liefere die Bestellung an der Tür von %s ab",
        obj_deliver_double_chill = "Liefere Paket %d/%d an der Tür von %s ab",
        obj_next_pickup = "Fahre zu %s für den nächsten Auftrag.",
        -- Toasts / Benachrichtigungen
        toast_new_order = "Neue Lieferung",
        toast_new_order_vip = "Neue VIP-Lieferung",
        toast_new_order_body = "Lieferung in %.1f km — Zeit: %s | %s (%s).",
        toast_new_order_body_chill = "Lieferung in %.1f km | %s (%s).",
        toast_double_order_title = "Doppelbestellung (2 Pakete)",
        toast_double_order_body = "Lade beide Pakete vor der Abfahrt ein. 1/2: %s · 2/2: %s — Zeit: %s.",
        toast_double_order_body_chill = "Lade beide Pakete vor der Abfahrt ein. 1/2: %s · 2/2: %s.",
        toast_double_pickup_next_title = "Paket 1/2 geladen",
        toast_double_pickup_next_body = "Noch 1 Paket im Laden abzuholen.",
        toast_double_all_loaded_title = "2/2 Pakete geladen",
        toast_double_all_loaded_body = "Fahre zum ersten Lieferziel auf dem Navi.",
        toast_double_stop_done_title = "Stopp 1/2 geliefert",
        toast_double_stop_done_body = "Nächster Stopp (2/2): %s.",
        toast_double_bonus_title = "Doppeltour abgeschlossen",
        toast_double_bonus_body = "Doppeltour-Bonus: +$%d (+%d EP).",
        toast_mod_silent_title = "Leise Lieferung",
        toast_mod_silent_body = "Ohne Klopfen vor der Tür abstellen für +15%% Diskretionsbonus.",
        toast_mod_urgent_title = "Eilbestellung",
        toast_mod_urgent_body = "Warmes Essen: weniger Zeit, aber 1,6x Schnell-Trinkgeld.",
        toast_mod_curbside_title = "Bordstein-Übergabe",
        toast_mod_curbside_body = "Bei Ankunft abbremsen – der Kunde kommt zum Fahrzeug.",
        toast_curbside_fallback_title = "Kunde beschäftigt",
        toast_curbside_fallback_body = "Steig aus und liefere an der Haustür ab.",
        toast_work_veh_title = "Lieferfahrzeug bereit",
        toast_work_veh_body = "In der Nähe geparkt und grau auf der Minikarte markiert.",
        toast_trunk_loaded_title = "Kofferraum beladen",
        toast_trunk_loaded_body = "Fahre zum markierten Ziel auf dem Navi.",
        toast_bike_loaded_title = "Bestellung gesichert",
        toast_bike_loaded_body = "Fahre zum markierten Ziel auf dem Navi.",
        toast_veh_required_title = "Fahrzeug benötigt",
        toast_veh_required_body = "Gehe zu einem Fahrzeug, um die Bestellung zu verstauen.",
        toast_cargo_title = "Zustand der Ladung",
        toast_cargo_damaged_light = "Vorsicht! Der Aufprall hat das Paket erschüttert (%d%%).",
        toast_cargo_damaged_heavy = "Bestellung stark beschädigt (%d%%). Fahr vorsichtig.",
        toast_cargo_damaged_beer = "Die Flaschen bekommen Stöße ab! Zustand: %d%%.",
        toast_cargo_critical = "Paket fast ruiniert (%d%%)! Ein weiterer Aufprall zerstört es.",
        toast_cargo_critical_beer = "Flaschen fast zerbrochen (%d%%)! Noch ein Crash ruiniert alles.",
        toast_cargo_ruined_title = "Bestellung ruiniert",
        toast_cargo_ruined_reason = "Die Bestellung wurde durch Stöße zerstört.",
        toast_time_1min_title = "Zeitlimit",
        toast_time_1min_body = "Noch 1 Minute für die Lieferung.",
        toast_time_20s_title = "Beeil dich!",
        toast_time_20s_body = "Noch 20 Sekunden, bevor die Bestellung abläuft.",
        toast_order_expired_title = "Bestellung abgelaufen",
        toast_order_expired_reason = "Bestellung abgelaufen / Zeit um.",
        toast_order_expired_streak = "%s Serie auf 0 zurückgesetzt (vorher: %d).",
        toast_order_cancelled_title = "Lieferung abgebrochen",
        toast_order_cancelled_body = "Abgebrochen. Lieferungen: %d ($%d).",
        toast_order_cancelled_streak = "Abgebrochen. Serie auf 0. Lieferungen: %d ($%d).",
        toast_next_pickup_title = "Nächste Bestellung",
        toast_next_pickup_body = "Fahre zu %s (%.1f km) · Schicht beenden (%s).",
        toast_shift_ended_title = "Schicht beendet",
        toast_shift_ended_body = "%d Lieferungen · $%d verdient.",
        toast_shift_ended_streak = "%d Lieferungen · $%d verdient · Serie behalten: %d.",
        toast_delivery_done_title = "Lieferung abgeschlossen",
        toast_delivery_rank_streak = "%s · Serie: %d",
        toast_delivery_tip_rank_streak = "Schnell-Trinkgeld inkl. · %s · Serie: %d",
        toast_delivery_vip_rank_streak = "VIP-Auftrag · %s · Serie: %d",
        toast_delivery_vip_tip_rank_streak = "VIP-Auftrag · Schnell-Trinkgeld · %s · Serie: %d",
        toast_delivery_simple_tip = "Schnell-Trinkgeld enthalten.",
        toast_delivery_simple_base = "Grundtarif ausgezahlt.",
        toast_delivery_fallback_cash = "+$%d · %s",
        toast_rank_up_title = "Rangaufstieg: %s!",
        toast_incapacitated = "Du wurdest außer Gefecht gesetzt",
        toast_coords_err = "Spielerkoordinaten konnten nicht gelesen werden",
        hint_debug_title = "Liefer-Debug",
        hint_debug_body = "Status, Koordinaten und Blips in vise.log geschrieben.",
        hint_coords_title = "Tresen-Koordinaten",
        hint_coords_body = "pickupCoords in vise.log gespeichert.",
        -- Ränge & Freischaltungen
        rank_novato_name = "Neuling",
        rank_novato_hint = "Standard-Lieferungen in der Nähe (0,4 – 1,2 km) freigeschaltet.",
        rank_express_name = "Express-Kurier",
        rank_express_hint = "Längere Routen (1,2 – 2,8 km), höherer Grundlohn (+15%) und +15% Trinkgeld frei.",
        rank_vip_name = "VIP-Kurier",
        rank_vip_hint = "Große VIP-Aufträge (2,8 – 5,5 km), mehr Zeit und +30% Trinkgeld freigeschaltet.",
        -- Bestellkatalog
        item_hot_food_box = "Warme Essensbox",
        item_meal_box = "Menü-Lieferbox",
        item_thermal_bag = "Thermotasche",
        item_fastfood_bag = "Versiegelte Fast-Food-Tüte",
        item_ecola_pack = "eCola-Dosenpack",
        item_sprunk_pack = "Sprunk-Dosenpack",
        item_azteca_pack = "Azteca-Gold-Dosenpack",
        item_piswasser_pack = "Pißwasser-Bierpack",
        item_barracho_pack = "Barracho-Bierpack",
        item_piswasser_crate = "Pißwasser-Bierkiste",
        item_pizza_box = "24/7-Pizzakarton",
        item_247_bag = "Versiegelte 24/7-Tüte",
        item_pantry_box = "24/7-Einkaufskarton",
        item_vip_catering = "VIP-Party-Cateringbox",
        item_vip_beer = "VIP-Pißwasser-Bierkiste",
        item_vip_cans = "VIP-Event-Dosenpack",
    },
} :: { [LangCode]: { [string]: string } }

function UI.format_mmss(total_sec: number): string
    local s = math.max(0, math.floor(total_sec))
    local m = math.floor(s / 60)
    local r = s % 60
    return string.format("%02d:%02d", m, r)
end

-- ============================================================================
-- UI 100 % nativa de GTA VI (`VISE::_SHOW_OBJECTIVE` + `GameUI.menu` para F11)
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

-- Prompt nativo de fin de turno en `go_to_next_pickup` (GTA VI dibuja el icono real de PS5 / Xbox / Teclado)
function UI.hide_end_shift_prompt(hud: any)
    local pid = hud.end_shift_prompt_id
    hud.end_shift_prompt_id = nil
    hud.end_shift_prompt_text = ""
    if pid ~= nil then
        local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
        if type(g) == "table" and type(g.prompt_hide) == "function" then
            pcall(g.prompt_hide, pid)
        end
    end
end

function UI.update_end_shift_prompt(hud: any, T: any, GameUI: any): boolean
    -- Mostrar únicamente si no hay otro prompt contextual ni menú abierto
    if hud.active_ctx_prompt ~= nil or hud.active_start_prompt_id ~= nil or hud.stats_panel_open or GameUI.is_menu_open() then
        UI.hide_end_shift_prompt(hud)
        return false
    end
    local g: any = if type(vise) == "table" then (vise :: any).gameui else nil
    if type(g) ~= "table" or type(g.prompt) ~= "function" or type(g.prompt_pressed) ~= "function" then
        return false
    end
    local ok_av, avail = pcall(g.available)
    if not (ok_av and avail == true) then
        return false
    end
    local label = T("hud_end_shift")
    if hud.end_shift_prompt_id ~= nil and hud.end_shift_prompt_text ~= label then
        UI.hide_end_shift_prompt(hud)
    end
    if hud.end_shift_prompt_id == nil then
        local ok, pid = pcall(g.prompt, label)
        if ok and type(pid) == "number" and pid > 0 then
            hud.end_shift_prompt_id = pid
            hud.end_shift_prompt_text = label
        end
    end
    if hud.end_shift_prompt_id ~= nil then
        local ok_p, pressed, err = pcall(g.prompt_pressed, hud.end_shift_prompt_id)
        if ok_p and pressed == true then
            UI.hide_end_shift_prompt(hud)
            return true
        elseif ok_p and pressed == false and err ~= nil then
            UI.hide_end_shift_prompt(hud)
        end
    end
    return false
end

function UI.update_state_objective(hud: any, cfg: any, T: any, ctx: any, state_name: string)
    local total_stops: number = if ctx.data.stops ~= nil then #ctx.data.stops else 1
    local is_double = total_stops >= 2
    local chill = cfg.GAMEPLAY_MODE == "chill"
    local timer_on = (not chill) and (cfg.ENABLE_DELIVERY_TIMER ~= false)
    local dmg_on = (not chill) and (cfg.ENABLE_CARGO_DAMAGE == true)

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
        if timer_on and dmg_on then
            if is_double then
                UI.set_native_objective(hud, T("obj_drive_double", s_idx, total_stops, dest_name, time_str, pct))
            else
                UI.set_native_objective(hud, T("obj_drive_single", dest_name, time_str, pct))
            end
        elseif timer_on then
            if is_double then
                UI.set_native_objective(hud, T("obj_drive_double_time", s_idx, total_stops, dest_name, time_str))
            else
                UI.set_native_objective(hud, T("obj_drive_single_time", dest_name, time_str))
            end
        elseif dmg_on then
            if is_double then
                UI.set_native_objective(hud, T("obj_drive_double_dmg", s_idx, total_stops, dest_name, pct))
            else
                UI.set_native_objective(hud, T("obj_drive_single_dmg", dest_name, pct))
            end
        else
            if is_double then
                UI.set_native_objective(hud, T("obj_drive_double_chill", s_idx, total_stops, dest_name))
            else
                UI.set_native_objective(hud, T("obj_drive_single_chill", dest_name))
            end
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
        if timer_on then
            local time_str = UI.format_mmss(hud.timer_hud_remaining_s or 0)
            if is_double then
                UI.set_native_objective(hud, T("obj_deliver_double", s_idx, total_stops, dest_name, time_str))
            else
                UI.set_native_objective(hud, T("obj_deliver_single", dest_name, time_str))
            end
        else
            if is_double then
                UI.set_native_objective(hud, T("obj_deliver_double_chill", s_idx, total_stops, dest_name))
            else
                UI.set_native_objective(hud, T("obj_deliver_single_chill", dest_name))
            end
        end
    elseif state_name == "go_to_next_pickup" then
        local store_name = if ctx.data.next_pickup_point ~= nil then ctx.data.next_pickup_point.name else ""
        UI.set_native_objective(hud, T("obj_next_pickup", store_name))
    end
end

function UI.toggle_native_stats_menu(hud: any, cfg: any, GameUI: any, T: any, L10n: any, Prog: any, State: any, job: any)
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
    local mode_label = T(if cfg.GAMEPLAY_MODE == "chill" then "mode_chill_name" else "mode_realistic_name")
    local rows = {
        string.format("%s: %s", T("stats_gameplay_mode"), mode_label),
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
        on_select = function(row_idx: number)
            if row_idx == 1 then
                cfg.GAMEPLAY_MODE = if cfg.GAMEPLAY_MODE == "chill" then "realistic" else "chill"
                hud.show_native_toast(
                    T("toast_mode_switched_title"),
                    T(if cfg.GAMEPLAY_MODE == "chill" then "toast_mode_chill_body" else "toast_mode_realistic_body"),
                    3.5
                )
                vise.log(string.format(
                    "[food_delivery] Modo de juego cambiado en vivo vía F11 -> GAMEPLAY_MODE=%s (timer=%s, cargo_damage=%s)",
                    tostring(cfg.GAMEPLAY_MODE),
                    tostring(cfg.is_timer_active()),
                    tostring(cfg.is_cargo_damage_active())
                ))
                if job ~= nil and job:is_running() then
                    local st_name = job:current_state()
                    local ctx = if type(job.context) == "function" then job:context() else nil
                    if type(st_name) == "string" and ctx ~= nil then
                        hud.objective_last_text = ""
                        UI.update_state_objective(hud, cfg, T, ctx, st_name)
                    end
                end
            end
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
    vise.log(string.format(
        "Config externa (loaded=%s): GAMEPLAY_MODE=%s | ENABLE_DELIVERY_TIMER=%s (activo=%s) | ENABLE_CARGO_DAMAGE=%s (activo=%s) | LANGUAGE_OVERRIDE=%s (activo=%s)",
        tostring(State.external_config_loaded == true),
        tostring(CFG.GAMEPLAY_MODE),
        tostring(CFG.ENABLE_DELIVERY_TIMER),
        tostring(CFG.is_timer_active()),
        tostring(CFG.ENABLE_CARGO_DAMAGE),
        tostring(CFG.is_cargo_damage_active()),
        tostring(CFG.LANGUAGE_OVERRIDE),
        tostring(L10n.active_lang)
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
        "UI nativa / Vice Eats: last_input_device=%s | objective_id=%d | app_open=%s (F11=0x%02X) | app_mode=%s (phone_app_id=%s)",
        tostring(State.last_input_device),
        Hud.objective_id or 0,
        tostring(Hud.stats_panel_open),
        CFG.STATS_PANEL_KEY_PC,
        if Hud.app ~= nil then tostring(Hud.app.mode) else "none",
        if Hud.app ~= nil then tostring(Hud.app.phone_app_id) else "nil"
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
