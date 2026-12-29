================================================================================
  VICE EATS — FOOD DELIVERY & LOGISTICS MOD v1.1 (GTA VI PC / VISE 1.1+)
  Author: r34mod
================================================================================

DESCRIPTION
-----------
Become a food & drink courier across Leonida and grow your own delivery empire.
Start casual shifts on foot at any grocery store or restaurant with your own
vehicle, manage orders from the Vice Eats app, or open the Vice Eats Logistics
dashboard (F9) to buy warehouses, upgrade your fleet of vans & trucks, and run
5-stop logistics routes.

MAIN FEATURES
-------------
* 194 Pickup Locations: 70 minimarkets (green basket blip) + 124 restaurants
  (amber food blip) across Leonida.
* 224 Civilian Drop-Offs: houses, apartments, hotels, bars, offices & VIP venues
  (hostile zones excluded).
* Two Playstyles:
  - Free Delivery: walk up to any Grocery or Restaurant and hold [X] (PS5) /
    [A] (Xbox) or [X]/[E] (PC) to clock in, equip your work uniform (Jason &
    Lucia), and deliver with your own car or a company van.
  - Logistics Empire (F9): buy up to 8 warehouses for passive payout bonuses,
    purchase & equip 9 fleet vehicles (6 vans + 3 trucks with cargo armor and
    payout bonuses), track your career stats/perks, and launch 5-stop logistics
    routes (1/5 -> 5/5) directly from your warehouse (+40% route bonus, +75 XP).
* Vice Eats Mobile App: accessible from the in-game phone or via [F11] /
  [LB + D-Pad Down].
* Physical Cargo & Realism:
  - Two-handed native carrying (boxes, grocery bags, beverage packs) and trunk
    loading/unloading.
  - Real-time cargo integrity & impact physics (can be disabled in Chill mode).
  - Door-knocking animation + voiced customer NPCs with native reactions.
* Dynamic Gameplay & Progression:
  - 3 Ranks (Novice, Express, VIP) with persistent XP, streaks & earnings saved
    via vise.storage.
  - Double deliveries (2/2), VIP Catering (3/3), Order Modifiers (Silent,
    Urgent, Curbside), Night/Rain/Storm bonuses, and random reroute events.
* Real Native Economy: payouts and purchases use your real BuckMe bank account
  and wallet.
* 5 Languages (auto-synced with game): Spanish, English, French, Portuguese,
  and German.

REQUIREMENTS
------------
* GTA VI PC (Story Mode)
* VISE 1.1+ with Luau scripting enabled

INSTALLATION
------------
1. Extract the contents of the .zip archive into your GTA VI / VODKA root folder
   so that the files match this structure:

   scripts/
   ├── food_delivery.luau
   ├── assets/
   │   └── food_delivery/              (optional .jpg/.png card thumbnails)
   └── lib/
       ├── food_delivery_config.luau
       ├── food_delivery_app.luau
       ├── food_delivery_warehouses.luau
       ├── food_delivery_ui.luau
       ├── food_delivery_world.luau
       ├── food_delivery_customer.luau
       ├── food_delivery_locations.luau
       └── food_delivery_dropoffs.luau

2. Launch Story Mode. Nearby grocery stores and restaurants will automatically
   appear on your map and minimap.

CONTROLS
--------
* Start Shift (at store)  : Hold [X] (PS5) / [A] (Xbox)  |  Hold [X] or [E] (PC)
* Interact / Trunk / Drop : [X] (PS5) / [A] (Xbox)       |  [E] (PC)
* Vice Eats App           : Phone App / [LB + D-Pad Down]|  [F11] (PC)
* Logistics Panel         : [F9] (PC)
* End Shift / Cancel Order: Hold [O] (PS5) / [B] (Xbox)  |  [Backspace] / [PgDn]

CONFIGURATION
-------------
Edit `scripts/lib/food_delivery_config.luau` to customize:
* GAMEPLAY_MODE ("realistic" or "chill" — disables timer & cargo damage)
* LANGUAGE_OVERRIDE ("auto", "es", "en", "fr", "pt", "de")
* Work uniform, work vehicle, customer NPC, double/VIP routes, and hotkeys.

CREDITS
-------
Created by r34mod.
Built for VISE 1.1+ (Luau). Do not re-upload without credit.