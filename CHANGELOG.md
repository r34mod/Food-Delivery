# Changelog — Vice Eats: Food Delivery & Logistics

## [1.1] - 2026-12-29
### Added
- **Vice Eats Logistics Dashboard (`F9`):** new fullscreen management panel (`food_delivery_warehouses.luau`) with 3 sections: **Warehouses**, **Vehicles**, and **Statistics (Career & Perks)**.
- **8 Purchasable Warehouses:** real industrial/commercial locations across Leonida using real bank/wallet economy (`VISE::_GET_BANK_BALANCE` / `VISE::_BANK_DEBIT`), persistent ownership in `vise.storage`, dedicated map blips, GPS waypoint, and passive delivery payout bonuses.
- **9 Fleet Vehicles (6 Vans + 3 Trucks):** purchase, equip, and call your active delivery vehicle (`Rumpo`, `Speedo`, `Burrito`, `Youga Classic`, `Youga XL`, `Boxville`, `Mule`, `Benson`, `Stockade VIP`) with cargo armor and payout bonuses.
- **5-Stop Logistics Routes (`1/5` -> `5/5`):** launch multi-stop van routes directly from any owned warehouse with a **+40% route bonus** and **+75 XP** upon completion.
- **Vice Eats Mobile App (`F11` / Phone / `LB + D-Pad Down`):** native phone icon registration and clean menu navigation (`food_delivery_app.luau`).
- **Disk Thumbnail Support:** automatic loading of `.png`/`.jpg` thumbnails from `scripts/assets/food_delivery/` via `vise.ui.draw_image` for warehouses and fleet cards.
- **Full 5-Language Localization:** synchronized 282/282 keys across `es`, `en`, `fr`, `pt`, and `de`.

### Improved
- **Smarter GPS Routing (`resolve_gps_road_point`):** GPS routes now snap to the nearest exterior vehicle road node (`<= 90 m`) while keeping the visual blip on the exact building/store entrance, preventing bad highway/bridge waypoints.
- **Non-Blocking Driving HUD:** removed modal bottom banners when taking cargo damage while driving; integrity updates silently in the native objective line.
- **Safe Exterior Vehicle Spawning:** work vehicles now spawn strictly on clear exterior road nodes (never inside markets or buildings).
- **Modular Architecture:** split into 9 clean Luau modules under `scripts/` and `scripts/lib/` with strict VISE 1.1 validation (`0 errors, 0 warnings`).

### Fixed
- Fixed Pißwasser beer crate prop freezing/floating in pickup truck beds when stowing cargo (`TASK::_REMOVE_TASK_CARRIABLE` + detach/unfreeze + verified attach).
- Fixed `drive_to_drop.on_enter` crash caused by an unqualified `dist2d` call in `food_delivery_world.luau`.
- Fixed `F9` dashboard crashes when switching to `STATISTICS -> CAREER / PERKS` (`Data.DELIVERY_RANKS` & `Prog.get_next_rank(cur_rank)`).
- Fixed warehouse blip creation signature and removed hardcoded local disk paths from asset lookup.

## [1.0] - Initial Release
- Core food & drink delivery loop with 194 stores, 224 civilian drop-offs, two-handed physical carrying, trunk interaction, work uniforms for Jason & Lucia, voiced customer NPCs, progression ranks, streaks, double deliveries, VIP catering, modifiers, and weather/night bonuses.