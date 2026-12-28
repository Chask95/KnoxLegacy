# Knox Legacy — Manual QA Test Plan

**Version:** 2.2.0  
**Scope:** Project Zomboid Build 42 (`42.0+`), Single-Player, Co-op/Multiplayer, Save Compatibility, Stress Testing

---

## 1. Pre-Flight & Static Checks

- [ ] Mod appears cleanly in **Mods** list as *Knox Legacy: Living Infrastructure & Enclaves* (`id=KnoxLegacy`, author `KnoxLegacyDev`, version `2.2.0`) with custom `256x256` `poster.png`.
- [ ] Starting a fresh sandbox world shows the **Knox Legacy** page with all 14 options translated (no raw `Sandbox_KL_*` keys).
- [ ] Game loads into Knox Country with zero red-box Lua errors in `console.txt`.
- [ ] Run `KL_RunTestSuite()` or `KL_RunTests()` in the `-debug` Lua console (or via **Debug Suite → Log & Tests → Run Test Suite**). Confirm **96 passed, 0 failed** across all **30 Lua files** and zero uncaught Kahlua red-box traces. Dedicated server check: start a server named `kl_autotest` and look for `KL_AUTOTEST_SUMMARY passed=96 failed=0 total=96` in `server-console.txt`.

---

## 2. Single-Player End-to-End Verification

### 2.1 Dynamic Utility Restoration
- [ ] Teleport near Muldraugh North Substation (`10618, 9312`) and right-click ground. Confirm **Knox Legacy: Utility Station (Muldraugh)** appears.
- [ ] Without required skills/items, confirm **Perform Utility Repair** is greyed out with a tooltip listing missing requirements.
- [ ] Grant required parts (`KnoxLegacy.KL_ReinforcedConduit`, `KL_GridControlRelay`, `KL_VoltageRegulator`, `KL_HeavyDutyTransformer`, etc.) and Electricity/MetalWelding/Mechanics levels. Complete stages 1 → 2 → 3 and verify status flips `OFFLINE` → `ONLINE`.
- [ ] Verify crafting all custom recipes from `KL_Recipes.txt` (all 20, including `KL_AssembleBreakerFuse`, `KL_CraftSignalFlare`, the v2.0 base kit recipes, `KL_CraftAutoTurret`, and `KL_CraftWaterPurifier`) yields valid items with proper display names and icons.
- [ ] Open **Debug Suite → Grid**, click **All Power OFF**, then **All Water ON**, and confirm sector readouts update immediately.

### 2.2 Survivor Enclaves & Dialogue
- [ ] Open **Debug Suite → Enclaves**, click **Spawn Enclave Here**. Confirm 4 enclave agents spawn in the world list.
- [ ] Click **Toggle AI Visualizer** and confirm overhead labels display agent name, current state, tactical role (`SUPPRESSOR`/`FLANKER`/`POINT`/`MEDIC_SUPPORT`/`LOOKOUT`), enclave posture & morale %, active tactical intent, episodic memory tags (`GRAT+`/`SUSP+`), relationship tier, active BT node, and top Utility AI scores without overlapping text.
- [ ] Right-click near a spawned agent and test **Ask for local status**, **Donate repair parts (+Trust)**, **Trade scrap for food & water**, and **Request horde & grid intel**.
- [ ] Click **Set HOSTILE**, verify relationship tier updates to `HOSTILE` and hostile dialogue/combat-ambush scoring activates. Switch back to **ALLIED** and verify trade/patrol options return.
- [ ] Fire a ranged weapon near an enclave and verify console/log shows agents alerted and fear rising.

### 2.3 Adaptive Horde & Migration Heat-Map
- [ ] Open **Debug Suite → Horde** and click **Toggle Heat-Map Overlay**.
- [ ] Click **Trigger Horde Drift** and confirm a hotspot badge appears near your coordinates with source `debug_drift`.
- [ ] Fire several gunshots or run a generator nearby; confirm cell heat increases and `totalPulses` increments.
- [ ] Wait 10–20 in-game minutes and confirm heat decays smoothly and neighbor cells show diffusion vectors.

---

## 3. Co-op & Multiplayer Sync Verification

- [ ] Launch a dedicated or hosted co-op Build 42 server with `KnoxLegacy` enabled and two connected clients (1 Admin, 1 standard Player).
- [ ] Confirm standard Player receives full snapshot on join (`SYNC_FULL_STATE`) and sees the same sector Power/Water states as Admin.
- [ ] Have Admin restore Muldraugh Power via Debug Suite; verify standard Player's Grid readout updates without relogging.
- [ ] Verify standard Player attempting a `DEBUG_*` command via script console (including `DEBUG_SPAWN_DISTRESS`, `DEBUG_TRIP_BREAKER`, `DEBUG_TELEPORT_ENCLAVE`, `DEBUG_FORCE_BROWNOUT`, `DEBUG_RESTORE_ALL_SECTORS`, `DEBUG_SPAWN_DECOY`, `DEBUG_FORCE_REQUEST`, and `DEBUG_TOGGLE_EXTRACTION`) is rejected by server authorization (`Rejected unauthorized DEBUG_*`).
- [ ] Have standard Player complete a legitimate utility repair stage, reset a tripped breaker, execute a catalog trade, and recruit an allied escort; confirm Admin sees updated state via `SYNC_WORLD_EXTRAS`.
- [ ] Have standard Player fire a gun; confirm server logs `REPORT_NOISE` heat pulse and broadcasts updated heat-map on the next 10-minute sync.

---

## 4. Save-Game & Multi-Mod Compatibility

- [ ] Save and exit after restoring at least one sector, spawning an enclave, recruiting an escort, triggering a distress call, and creating heat hotspots. Reload save and confirm all states persist identically in `KL_WorldState` (`schemaVersion = 6`).
- [ ] Load an older v1/v2/v3/v4/v5 save snapshot and confirm automatic migration populates `distressCalls`, `activeEscorts`, `distressResolved`, `skirmishesLogged`, `raids`, `reinforcements`, `lastReinforceHour = -12`, `regionalEvent`, `raidsRepelled`, `allianceFormed`, `baseNodes`, and `compoundStats` (including `turretKills = 0`) without losing existing sector/enclave data.
- [ ] Enable `KnoxLegacy` alongside other installed Build 42 mods (e.g., vehicle mods, armor mods, scenario mods). Confirm:
  - No missing vanilla loot tables or crashes during `OnPostDistributionMerge`.
  - No overwritten context-menu entries from other mods.
  - No global variable collisions (`KL_` / `KnoxLegacy` prefix isolation intact).
- [ ] Run `KL_RunTestSuite()` / `KL_RunTests()` mid-save and confirm active enclaves, utility states, escorts, distress calls, heat cells, camp lights (`CampGenerator`), combat state (`CombatAI`), extraction bridge runtime (`ExtractionBridge`), squad blackboards, environment overrides, and bark cooldowns are completely unchanged afterward (isolated test root & runtime snapshot).

---

## 5. Performance Stress Tests

### 5.1 50+ Active Enclave NPCs
- [ ] In `-debug` mode, spawn 13 enclaves (52+ agents) across Muldraugh/West Point.
- [ ] Enable the **AI Visualizer** and advance game speed to 2x–3x.
- [ ] Confirm smooth frame pacing with staggered batch ticking (`10` agents per in-game minute) and zero Lua errors or memory spikes over 1 in-game day.

### 5.2 1,000+ Zombies in a Migrating Cell
- [ ] Populate a test cell with 1,000+ zombies around a town perimeter using the native zombie brush/spawner.
- [ ] Activate a generator and trigger **Trigger Horde Drift** at the base location.
- [ ] Verify zombie movement steers smoothly in bounded slices (`MAX_ZOMBIES_PER_TICK = 80` every 120 ticks) without freezing the main thread or causing red-box errors.
- [ ] Toggle **Heat-Map Overlay** off and confirm zero persistent UI overhead.

---

## 6. v1.1 Connected Systems & Counterplay Verification

- [ ] **Grid Load & Brownouts:** Restore Muldraugh and Rosewood power, drop Rosewood integrity to ~30% (`DEGRADED`), and confirm tie-line assist (`+20kW TIE`) and `[BROWNOUT]` flickering indicators appear in both the Debug Suite and Intel Map.
- [ ] **Emergency Fuel Override:** On a partially repaired station (`stage >= 1`) with a `KL_FuelBypassKit` or `Base.PetrolCan`, engage **Engage Emergency Fuel Override** and confirm status reads `OVERRIDE`, local power/water works, and elevated horde heat rises. Place a generator or fuel barrel within 8 tiles and confirm duration boosts from 36h to 48h.
- [ ] **Sabotage Siren & Redirect:** Fire **Trigger Overload / Purge Siren** at a station (and test redirecting onto a `HOSTILE` enclave perimeter in the same sector); confirm massive heat spike, `94.6 MHz` bulletin, and 6-hour cooldown enforcement.
- [ ] **Archetypes & Service Requests:** Inspect spawned camps for `[Technocrats]`, `[Hoarders]`, and `[Scavengers]` labels. Ask about a camp's active request, fulfill it (or fix the referenced station/clear heat), and confirm ammo trade or discounted parts unlock.
- [ ] **Caravans & 94.6 MHz Radio:** Ally two enclaves in adjacent powered sectors and confirm a caravan dispatches, broadcasts on `94.6 MHz`, and tops up supplies on arrival.
- [ ] **Acoustic Decoys & Generator Baffles:** Deploy a `KL_AcousticDecoyBeacon` near a hot cell and verify heat siphons onto the decoy cell; install a `KL_GeneratorBaffleKit` near a running generator and confirm heat output drops by 40%.
- [ ] **Telegraphed Waves & Dead-Zone Burnout:** Push a sector above wave threshold and confirm `WAVE INBOUND` (`TELEGRAPH`) precedes `WAVE ACTIVE`. Clear heat after sustained peak activity and confirm `DEAD-ZONE CALM` suppresses incoming heat for `KL_DeadZoneDays`.
- [ ] **Intel Map & Milestones:** Open **Regional Intel & Milestones** from Field Gear or a Utility Station; verify all 3 tabs (`Grid Schematic`, `Radio 94.6 & Requests`, `Legacy Milestones`) update cleanly and **Annotate World Map** runs without errors.

---

## 7. v1.2.0 Field Systems & End-to-End Verification

- [ ] **Echo Creek & Ekron Sectors:** Teleport to Echo Creek (`3580, 10890`) and Ekron (`7245, 8340`). Verify both sectors appear in the **Grid Schematic** tab (all 8 sectors fit inside the resized Intel Map window), expose substation/pump context menus, and share tie-line assist with adjacent sectors (Echo Creek <-> Rosewood; Ekron <-> Riverside, Rosewood, Muldraugh).
- [ ] **Storm Breaker Trips & Manual Resets:** Use **Debug Suite → Grid → Trip Nearest Breaker** (or trigger heavy storm weather on a `DEGRADED` station). Confirm status reads `TRIPPED`, power/water drops offline, and the diegetic message notifies the player. Reset via **Reset Tripped Breaker** with Electrical >= 1 or by consuming a `KnoxLegacy.KL_BreakerFusePack` and verify power/water returns.
- [ ] **Build 42 Timed Actions:** Trigger utility repair, fuel override, sabotage siren, breaker reset, acoustic decoy deployment, and generator baffle installation from context menus. Verify each runs cleanly through `KL.TimedActions.queueOrRun(...)` with animations/progress bars and cancels safely if interrupted.
- [ ] **Physical Utility & Counterplay Props:** Walk near restored/offline substations, water pumps, active acoustic decoys, and installed generator baffles. Verify tagged `IsoThumpable` blocking props (`md.KL_WorldProp`, `md.KL_BlocksMovement=true`) materialize cleanly once with solid collision + navmesh sync and do not duplicate after re-entering the chunk or reloading.
- [ ] **Trade & Request Terminal (`KL_UI_TradeWindow`):** Right-click an enclave survivor and choose **Open Trade & Request Terminal**. Confirm camp name, archetype label, trust score (`-100..+100`) & tier bar, active Service Request + **Fulfill Request**, **Recruit / Dismiss Escort**, **Answer Distress**, and all 7 catalog trade buttons (`food_pack`, `med_kit`, `ammo_pack`, `relay_part`, `pump_seal`, `schematic`, `breaker_fuse`). Verify locked items reject cleanly until trust/perk requirements are met.
- [ ] **Recruitable Allied Escorts:** Reach `ALLIED` trust with an enclave and recruit 1 survivor as an escort. Verify a second recruit is blocked (max 1 active escort per player), the escort follows smoothly when > 3.5 tiles away, keeps `ESCORT` state across ticks, never attacks the player, and returns to `PATROL` when dismissed.
- [ ] **Procedural Archetype-Distinct Camps & Perimeter Defense:** Inspect spawned `TECHNOCRAT`, `HOARDER`, and `SCAVENGER` camps for seeded procedural layouts with 2-tile entry gates, clear walkways, and distinct functional zones (workbench/console/lamps vs. heavy walls/double crate clusters vs. compact sandbag ring/campfire). Lure real zombies within 12 tiles of a guard or escort and verify bidirectional Zombie vs. NPC combat (weapon reload cycles, cover-aware LOS, melee pursuit, and throttled zombie aggro/melee) without harming friendly players.
- [ ] **Inter-Enclave Faction Skirmishes & Growth:** Place a `HOARDER` camp in the same or adjacent sector as a `SCAVENGER`/`TECHNOCRAT` camp. Advance time (or force via tick) and confirm `SKIRMISH` bulletins appear on `94.6 MHz`, ammo/fortification adjust, target heat rises, and the `Peacekeeper` badge unlocks (`skirmishesLogged >= 1`). Keep an `ALLIED` camp powered with high morale/food and confirm it grows up to 6 members.
- [ ] **Emergency Distress Calls:** Trigger **Debug Suite → Enclaves → Spawn Distress Call** (or raise enclave heat / starve camp rations). Confirm active calls appear in the **Radio 94.6 & Requests** tab and on the Sector Status HUD (`SOS`). Answer the call from the survivor menu or Trade Terminal and verify `+25` trust, part reward delivery, `distressResolved` increment, and `First Responder` badge unlock.
- [ ] **Signal Flares:** Carry or craft a `KnoxLegacy.KL_SignalFlarePack`, right-click ground under **Field Gear → Fire Signal Flare Here**, and confirm the flare consumes 1 pack, spikes local heat (`+65`, `signal_flare`), broadcasts on `94.6 MHz`, and bypasses station sabotage cooldown.
- [ ] **Active Wave Zombie-Kill Defense:** During an `ACTIVE` migration wave, kill zombies inside the wave sector and confirm `KL.HordeDirector.getWaveSummary()` in **Debug Suite → Horde** advances toward `18` kills. Reaching 18 kills clears the wave early, increments `wavesSurvived`, and awards **Dead-Zone calm**. Verify killing a survivor actor (`KL_IsSurvivor`) is ignored.
- [ ] **Sector Status HUD (`KL_UI_HUD`):** Confirm the compact HUD pill displays sector name, `PWR` (`TRIPPED`/`BROWNOUT`/`OVR`), `WTR`, threat band, active escort name, and distress count. Toggle off/on via **Field Gear → Toggle Sector HUD** and **Debug Suite → Log & Tests → Toggle Sector HUD** with zero frame hitching or overlap.

---

## 8. v1.3.0 Complete Edition Verification

- [ ] **Custom Icons & Poster:** Confirm all 24 mod items display crisp `64x64` pixel-art icons from `42/media/textures/Item_KL_*.png` in inventory/crafting menus, and both `poster.png` and `42/poster.png` render cleanly in the Mods manager (`256x256`).
- [ ] **Hostile Enclave Raids & Reinforcements:** Use **Debug Suite → Enclaves → Launch Raid** against a `HOSTILE` enclave. Confirm `APPROACHING` -> `ASSAULTING` transitions, red `[RAIDER]` overhead labels on spawned raiders, `94.6 MHz` `RAID` bulletins, and clearing 6 raiders sets `REPELLED`, increments `raidsRepelled`, and unlocks **Raid Breaker**. Call **Call Allied Reinforcements** from an `ALLIED` enclave (context menu, Trade Terminal, or Debug Suite); confirm 3 green `[ALLY]` responders spawn, push back zombies/raiders, enforce the 12-hour cooldown, and expire after 2 hours.
- [ ] **Diplomatic Truce & Knox Regional Alliance:** Open a `HOSTILE`/`WARY` enclave survivor menu or Trade Terminal and select **Broker Truce (2 Supplies)**. Verify 2 supplies are consumed and tier shifts to `NEUTRAL` (and rejects `ALLIED`/`NEUTRAL`). Bring `>= 4` power sectors online while `ALLIED` with `>= 3` enclaves; confirm `ALLIANCE` broadcast on `94.6 MHz`, `allianceFormed == true`, and **Knox Alliance** badge unlock.
- [ ] **Vehicle-to-Grid Battery, Siphon & Standby:** Park a vehicle with a drained battery inside an online sector and run **Field Gear → Charge Vehicle Battery**; confirm battery charges to `100%` (and rejects on offline sectors). Park near a damaged station (`stage >= 1`) and use **Siphon Vehicle Fuel for Override (42h)**; confirm `30%` tank capacity drains and `OVERRIDE` runs for `42h`. Activate a generator inside a powered sector and verify `KL_GridStandby` and `0.50x` baffle multiplier apply automatically.
- [ ] **Regional Grid Cascade Events:** Use **Debug Suite → Grid → Trigger Event** to rotate through `ICE_STORM_SURGE` (extra wear & brownout pressure), `TRANSFORMER_ARC_FIRE` (trips an online/degraded breaker and spikes `+85` `breaker_arc` heat), and `SUPPLY_CONVOY_DROP` (marks sector drop coords and grants `+8` trust / morale boost to non-hostile enclaves). Confirm events appear on the HUD second line, `Radio 94.6 & Requests` tab, and **Regional Map**.
- [ ] **2D Tactical Regional Map & UI Polish:** Open **Regional Intel & Milestones → Regional Map** (`620x420`). Confirm dark blueprint canvas renders all 8 sector nodes, symmetric tie-lines, enclave markers, caravan lines/runners, pulsing SOS distress markers, active raid markers, player crosshair, and legend without errors. Inspect **Trade & Request Terminal** (`540x410`) for the tier-colored `-100..+100` trust bar, alternating row shading, and **Broker Truce** / **Call Reinforcements** buttons.

---

## 9. v2.0.0 Living Enclaves & Base Grid Verification

### 9.1 Living Survivors
- [ ] Spawn an enclave (**Debug Suite → Enclaves → Spawn Enclave Here**). Members should appear as human survivors (not shambling zombies). Each should have a weapon in hand, a backpack on, and a role badge (`[GUARD]`, `[ENGINEER]`, `[SCOUT]`, ...).
- [ ] Inspect a dozen survivors with **Inspect Survivor Models**. Women should never be wearing a male-only outfit (Mechanic, Hunter, ConstructionWorker, MetalWorker, PrivateMilitia, Raider, Security).
- [ ] Stand at the edge of a loaded area, then run away and come back. `console.txt` must not fill up with spawn retries. The retry counts reported by `getSpawnStats()` should level off, not climb every tick.
- [ ] Launch a raid and call in reinforcements. Raiders and allies should both be living humans, and killing raiders should still count toward **Raid Breaker**.
- [ ] Load a v1.3 save that had zombie-backed survivors. Once the area loads, those survivors should be replaced by living humans.

### 9.2 Base Grid Nodes
- [ ] Craft or spawn the four kits. Open **Base Grid & Defenses** in the context menu, deploy each node, and check that one kit is used per node and a physical prop appears.
- [ ] Deploy a Junction Box in a powered sector. The **Grid-Tied Base** badge should unlock, and the Station Terminal should show the substation load going up by 8 kW. Each node type adds its own load: 4 / 2 / 2 kW.
- [ ] Floodlight: toggle it off and on from the context menu. The light should disappear and come back with no doubled-up brightness. Kill sector power: the tower goes dark unless an enabled Junction Box within 45 tiles has power.
- [ ] Perimeter Alarm: with a horde or raid in range, silent mode only shows the HUD and terminal banner. Switch it to deterrent siren: a lure pulse fires (at most once per hour) and the horde moves away from the compound.
- [ ] Supply Beacon: with a friendly or allied enclave, **Request Supply Drop** hands over the archetype kit and starts a 24h cooldown (the terminal shows hours remaining). Three drops unlock **Logistics Commander**.
- [ ] Remove a node. Its kit comes back to your inventory and its prop and light are cleaned up.

### 9.3 Compound Tiers & Terminal
- [ ] Watch the terminal compound card while deploying nodes: Tier 0 → I (junction) → II (+floodlight) → III (all four on power) → IV *Knox Bastion* (allied enclave in sector). Reaching Tier IV unlocks **Knox Bastion**, and the HUD should show `BASTION`.
- [ ] **Debug Suite → Deploy Full Bastion (6 Nodes)** places all 6 nodes for admins. In multiplayer, a regular player sending `DEBUG_DEPLOY_COMPOUND` must be rejected (look for a `Rejected unauthorized` line in the log).

### 9.4 Multiplayer & Saves
- [ ] On a dedicated server, client A deploys and toggles nodes. Client B should see the props and the floodlight light change within a minute, and both terminals should show the same tier and counts.
- [ ] A different player can't toggle or remove someone else's node unless they're an admin.
- [ ] Save and reload with a full compound. `baseNodes`, `compoundStats` and unlocked badges should persist, and the floodlights should light up again after the reload.

---

## 10. AI 3.0 Cognitive Tactical Enclaves Verification

### 10.1 Squad Blackboard, Roles & Postures
- [ ] Spawn a 5-member enclave and open **Debug Suite → Enclaves** (using **Cycle Enclave**). Verify the Squad Blackboard card displays live posture (`CALM` → `ALERT` → `ENGAGED` → `RETREATING`), squad morale %, threat count, environment (`DAY`/`NIGHT`/`STORM`), active role distribution (`SUP`/`FLK`/`PNT`/`MED`/`LKT`), and member intents without UI clipping.
- [ ] Trigger threats near the camp and verify roles stay steady across ticks (hysteresis prevents constant flipping). If a living defender falls, verify squad morale drops, posture escalates toward `RETREATING`, and nearby teammates emit `SQUAD_REGROUP` / `MORALE_BREAK` barks.
- [ ] Injure one camp member and confirm a healthy teammate shifts to `MEDIC_SUPPORT` / `BUDDY_COVER` and moves to stabilize them. Drain a ranged guard's ammo below threshold and confirm fallback to the camp stash (`LOW_AMMO_RESUPPLY` / `RESUPPLYING`).

### 10.2 Tactical Movement, Diurnal/Storm Shifts & Raid Tactics
- [ ] Pull zombies close to a ranged camp defender and verify obstacle-aware kiting (`KITING_BACK`) away from the threat; observe `FLANKER` units taking off-axis angles (`FLANKING`) and lookouts holding threat-oriented perimeter arcs.
- [ ] Advance to night (`>= 20:00`) or trigger storm weather and verify camps tighten patrol/scavenge radii, favor `FORTIFY`/`REST`/lookout, and emit `NIGHT_WATCH` or `STORM_SHELTER` barks on cooldown.
- [ ] Launch a hostile raid near a friendly camp and confirm the targeted camp shifts to `ENGAGED`, raiders fan out along coordinated waypoints/flank approaches, and eliminating 6 raiders still completes cleanly at 6/6 (`REPELLED`) with zero deadlock.

### 10.3 Episodic Memory, Escort AI & Tactical Barks
- [ ] Kill zombies or hostile raiders right outside a non-hostile enclave; verify `saved_from_zombies` / `killed_raiders` records in episodic memory, a defender emits `PLAYER_SAVED_US`, dialogue reflects gratitude, and `GRAT+` appears on the AI Visualizer and Regional Intel Map.
- [ ] Aim a weapon directly at a non-hostile camp member; verify `PLAYER_AIMING_WARN` fires on cooldown, `aimed_weapon_at_camp` raises suspicion (`SUSP+`), and dialogue warns you off without mutating player aiming state.
- [ ] Recruit an allied escort and test walking, jogging, and sprinting; confirm the escort mirrors your pace, intercepts zombies closing in on you, emits `ESCORT_COPY` barks without spamming, and speaks appropriate `ESCORT` dialogue lines.

---

## 11. Procedural Camps, Prop Collisions & Bidirectional Combat AI Verification

### 11.1 Procedural Enclave Layouts & Archetype Zoning (`KL_CampGenerator.lua`)
- [ ] Spawn two enclaves of the same archetype (e.g., two `TECHNOCRAT` camps) at different locations and verify each gets a distinct `layoutSeed` and distinct prop orientation/arrangement, while reloading the same seed reproduces the exact layout deterministically.
- [ ] Walk through each camp (`SCAVENGER`, `TECHNOCRAT`, `HOARDER`) and verify 0 overlapping props, at least 2 open **2-tile-wide entry gates** and clear **2-tile-wide walkways** connecting gates to a clear central courtyard, >= 6 well-spaced spawn pads, and unobstructed access to the stash crate cluster and cover positions.
- [ ] Confirm archetype zoning differences: `SCAVENGER` uses agile low sandbags/fences + campfire; `TECHNOCRAT` features a workbench/comms ops hub + dual corner lamp posts; `HOARDER` builds heavy `barricade_wall` perimeters, fallback sandbag firing lines, and double-clustered crates/rain barrels.

### 11.2 `IsoThumpable` Prop Collisions & Dynamic Navmesh Rebuild (`KL_CampGenerator.lua`, `KL_WorldProps.lua`)
- [ ] Attempt to walk through camp crates, barricade walls, sandbag cover, workbenches, and deployed `KL_WorldProps` nodes (Junction Box, Turret, Purifier, Supply Crate). Confirm solid collision blocks walking through them, low `sandbag_cover`/`low_fence`/`generator_baffle` remain hoppable, and the central `campfire` remains passable.
- [ ] Watch living NPCs and zombies path around newly materialized camp props and deployed/removed `KL_WorldProps` structures; confirm dynamic navmesh sync (`RecalcProperties`, `RecalcAllWithNeighbours`, `PolygonalMap2`, `PathfindNative`) prevents walking through solid props or stalling on removed prop tiles.

### 11.3 Bidirectional Zombie vs. NPC Combat AI (`KL_CombatAI.lua`)
- [ ] Engage zombies alongside ranged and melee enclave defenders; verify ranged defenders cycle through their weapon profile magazine into `RELOAD` (emitting `RELOADING` barks) and resume `FIRE`, while melee defenders pursue threats up to 10 tiles (`PURSUE` -> `MELEE`).
- [ ] Position a defender behind low `sandbag_cover` (`KL_IsCover=true, KL_BlocksLOS=false`) vs. behind a tall `barricade_wall` or building wall; confirm defenders shoot over low sandbags, hold fire when blocked by tall walls, and blacklist/reposition after `losBlockedTicks` instead of staring at walls indefinitely.
- [ ] Stand > 10 tiles away while zombies approach a camp; confirm zombies spot, target, path to, and melee living NPCs (raising `agent.needs.injury` / triggering `MEDIC_SUPPORT` without instant friendly deletion). Step within `<= 7` tiles of an aggroed zombie and confirm human-player priority pulls the zombie back onto you.

---

## 12. v2.2.0 Extraction Bridge, World Visual States, Responsive UI & Debug Tools Verification

### 12.1 Soft-Dependency Extraction Bridge (`KL_ExtractionBridge.lua`)
- [ ] Launch without any external extraction mod installed; confirm `KL.ExtractionBridge.detectExternalMod()` returns `false, nil`, `getStatus().mode == "ABSENT"`, and zero warnings or errors appear in `console.txt`.
- [ ] Toggle extraction simulation from **Debug Suite** (`DEBUG_TOGGLE_EXTRACTION`) or `KL.ExtractionBridge.toggleSimulation(...)`; verify HUD displays `EXTRACT XX%` (and `+PWR` when the active sector substation is `ONLINE`, dropping `powerBoost` when `DEGRADED`/`OFFLINE`/`TRIPPED`).
- [ ] Trigger an extraction pulse with an `ALLIED` enclave active; confirm `alliedSupportCount` increments, a `94.6 MHz` `EXTRACTION` cover bulletin broadcasts, and a horde heat spike lands at the extraction coordinates.
- [ ] Save and reload with an active extraction bridge; verify `simulated`, `mode`, `sectorId`, `powerBoost`, `alliedSupportCount`, `heatSpikesSent`, and `readinessPct` survive round-trip in `KL_WorldState`.

### 12.2 World Visual States, 64x64 Icons & Campfire Sprite (`KL_WorldProps.lua`, `KL_CampGenerator.lua`)
- [ ] Inspect a utility substation cabinet and water pump console through `OFFLINE/DAMAGED` → `PARTIAL` (Stage 1) → `ONLINE/REPAIRED` (green indicator light) → `DEGRADED` (amber indicator light) → `TRIPPED` (light cleared). Confirm `KL_VisualState` / `KL_DamageState` update cleanly and zero LightingJNI exceptions occur on light removal (1-arg `removeLamppost(handle)` only).
- [ ] Deploy an acoustic decoy beacon and verify `ACTIVE` amber indicator lighting transitions cleanly to `DEPLETED` with light cleanup when expired.
- [ ] Inspect materialized enclave campfires and verify `sprite:getName()` reports `"camping_01_6"` with crisp ground rendering.
- [ ] Verify all **24/24** `Item_KL_*.png` icons render sharply at `64x64` RGBA in inventory, crafting, and world tooltips, and both root & `42/` `poster.png` banners show the v2.2 graphic.

### 12.3 Responsive UI Scaling, HUD Ellipsis & 24-Item Loot Completeness (`KL_UI_Theme.lua`, `KL_UI_HUD.lua`, `KL_Distributions.lua`)
- [ ] Open Operations/Intel Map, Station Terminal, Trade Terminal, and Debug Suite across `1280x800` (Steam Deck), `1920x1080`, and `2560x1440` resolutions; confirm every window stays centered within viewport margins (`responsiveWindowRect`) with no clipped headers or off-screen buttons.
- [ ] Trigger a long Perimeter Alarm or Raid alert on the Sector HUD and confirm `HUD.formatAlertText` truncates cleanly with `"..."` at a word boundary without mid-word chopping.
- [ ] Confirm all **24/24** items defined in `KL_Items.txt` (including `KnoxLegacy.KL_SupplyDropBeacon`) are registered in `KL_Distributions.lua` loot tables.

### 12.4 New Admin-Gated Debug Tools & `KL_RunTestSuite()` (`KL_TestSuite.lua`, `KL_MultiplayerSync.lua`)
- [ ] As Admin or Single-Player, verify all 6 new debug commands succeed: **Teleport to Enclave** (`DEBUG_TELEPORT_ENCLAVE`), **Force Brownout** (`DEBUG_FORCE_BROWNOUT`), **Restore All Sectors** (`DEBUG_RESTORE_ALL_SECTORS`), **Spawn Test Decoy** (`DEBUG_SPAWN_DECOY`), **Force Enclave Request** (`DEBUG_FORCE_REQUEST`), and **Toggle Extraction Simulation** (`DEBUG_TOGGLE_EXTRACTION`).
- [ ] As a non-admin MP client, confirm all 6 commands are strictly rejected by server authorization with zero state mutation.
- [ ] Run `KL_RunTestSuite()` in the debug console; confirm structured `[PASS/FAIL]` lines and `KL_TESTSUITE_SUMMARY passed=96 failed=0 total=96` print to `console.txt` without altering live save state.


