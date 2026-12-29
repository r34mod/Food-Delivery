--!strict
-- ============================================================================
-- Food Delivery Job (GTA VI PC + VISE 1.1) — User Configuration / Configuración
-- File / Archivo: K:\Juegos\VODKA\scripts\lib\food_delivery_config.luau
--
-- EN: Edit this file to customize the mod without losing changes on updates.
--     If this file is missing, `food_delivery.luau` falls back safely to defaults.
-- ES: Edita este archivo para personalizar el mod sin perder cambios al actualizar.
--     Si falta este archivo, `food_delivery.luau` usará los valores por defecto.
-- ============================================================================

return {
    -- Language / Idioma:
    --   "auto" = automatically syncs with GTA VI's game language / idioma del juego
    --   Manual options / Opciones manuales: "es" | "en" | "fr" | "pt" | "de"
    LANGUAGE_OVERRIDE = "auto",

    -- Gameplay preset / Modo de juego:
    --   "realistic" = cargo damage + delivery timer + speed tips (default / por defecto)
    --   "chill"     = relaxed delivery-only mode (no cargo damage, no countdown timer)
    --                 modo relajado solo entrega (sin daño a la carga ni cuenta atrás)
    GAMEPLAY_MODE = "realistic",

    -- Granular overrides (applied in "realistic" mode; forced off in "chill" mode)
    -- Ajustes granulares (activos en modo "realistic"; desactivados en modo "chill")
    ENABLE_CARGO_DAMAGE = true,
    ENABLE_DELIVERY_TIMER = true,

    -- Delivery timer & speed tip tuning (applied when timer is enabled)
    -- Ajustes de tiempo límite y propina rápida (activos cuando el temporizador está activado)
    DELIVERY_MIN_LIMIT_S = 180,  -- Minimum time limit in seconds (default 03:00; range 30–1800) / Mínimo en segundos (03:00; 30–1800)
    DELIVERY_MAX_LIMIT_S = 600,  -- Maximum time limit in seconds (default 10:00; range min–3600) / Máximo en segundos (10:00; min–3600)
    DELIVERY_BASE_TIME_S = 105,  -- Base buffer in seconds for pickup & exit vehicle (0–600) / Margen base para recoger y bajar (0–600)
    DELIVERY_SEC_PER_100M = 6.5, -- Extra seconds added per 100 m of route (1.0–30.0) / Segundos añadidos por cada 100 m (1.0–30.0)
    TIP_TIME_RATIO = 0.60,       -- Fraction of limit to earn speed tip (0.10–1.00) / Porcentaje del tiempo para propina rápida (0.10–1.00)

    -- Immersion & features / Inmersión y funciones
    ENABLE_WORK_UNIFORM = true,      -- Equip delivery uniform during shift / Uniforme de repartidor
    ENABLE_WORK_VEHICLE = true,      -- Spawn 4-wheel work van if on foot / Vehículo de reparto si vas a pie
    WORK_VEHICLE_MODE = "van",       -- "van" (4-wheel van/sedan with real trunk / furgoneta o coche con maletero)
    ENABLE_CUSTOMER_NPC = true,      -- Spawn customer NPC with native voice / Cliente NPC con voz nativa
    ENABLE_DOOR_KNOCK_ANIM = true,   -- Knock on door before handoff / Llamar a la puerta al entregar
    ENABLE_DOUBLE_DELIVERIES = true, -- 2-stop routes for Express & VIP / Pedidos dobles en Express y VIP
    ENABLE_VIP_CATERING = true,      -- 3-stop VIP catering routes (1/3 -> 2/3 -> 3/3) / Catering VIP de 3 paradas
    VIP_CATERING_CHANCE = 0.20,      -- Chance (0.0–1.0) of 3-stop catering at VIP rank / Probabilidad de catering VIP
    ENABLE_RANDOM_EVENTS = true,     -- Mid-route events (client reroute + bonus) / Eventos aleatorios en ruta (cambio de dirección)
    REROUTE_EVENT_CHANCE = 0.12,     -- Chance (0.0–1.0) of mid-route reroute / Probabilidad de cambio de dirección en ruta
    ENABLE_ORDER_MODIFIERS = true,   -- Silent, Urgent & Curbside orders / Modificadores aleatorios
    ENABLE_ENV_BONUS = true,         -- Night, rain & storm payout bonus / Bonus por noche y clima
    ENABLE_PROGRESSION = true,       -- Ranks, streaks & XP progression / Rangos, rachas y XP
    ENABLE_STATS_PANEL = true,       -- Vice Eats app & native stats menu (F11) / App Vice Eats y estadísticas (F11)

    -- Keybinds (Windows Virtual-Key codes) / Teclas (códigos Virtual-Key de Windows)
    -- 0x7A = F11 | 0x79 = F10 | 0x78 = F9 | 0x77 = F8 | 0x76 = F7 | 0x58 = X | 0x45 = E
    STATS_PANEL_KEY_PC = 0x7A,          -- Opens/closes Vice Eats app (F11) / Abre o cierra Vice Eats (F11)
    WAREHOUSE_KEY_PC = 0x78,            -- Opens/closes Logistics Warehouses menu (F9) / Menú de Almacenes (F9)
    ENABLE_APP_GAMEPAD_SHORTCUT = true, -- Optional gamepad combo LB + D-Pad Down / Atajo opcional LB + Cruceta Abajo

    -- Debug / Depuración (false = clean console during normal play / consola limpia al jugar)
    DEBUG_LOGS = false,
}
