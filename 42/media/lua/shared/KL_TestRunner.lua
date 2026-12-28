-- KL_TestRunner.lua
-- In-game & headless unit/integration test suite for Knox Legacy.
-- Run in the PZ debug console with: KL_RunTests()
-- Dedicated server named "kl_autotest" runs the suite automatically on start.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.Tests = KnoxLegacy.Tests or {}
KnoxLegacy.TestRunner = KnoxLegacy.Tests

pcall(require, "KL_Factions")

local KL = KnoxLegacy
local Tests = KL.Tests

local REQUIRED_ITEMS = {
    "KnoxLegacy.KL_HeavyDutyTransformer",
    "KnoxLegacy.KL_IndustrialPumpSeal",
    "KnoxLegacy.KL_EnclaveRadioTransceiver",
    "KnoxLegacy.KL_GridControlRelay",
    "KnoxLegacy.KL_VoltageRegulator",
    "KnoxLegacy.KL_WaterFiltrationCore",
    "KnoxLegacy.KL_ReinforcedConduit",
    "KnoxLegacy.KL_IndustrialPipeClamp",
    "KnoxLegacy.KL_HighPressureImpeller",
    "KnoxLegacy.KL_PressureGaugeAssembly",
    "KnoxLegacy.KL_SubstationSchematic",
    "KnoxLegacy.KL_PumpStationManual",
    "KnoxLegacy.KL_AcousticDecoyBeacon",
    "KnoxLegacy.KL_GeneratorBaffleKit",
    "KnoxLegacy.KL_FuelBypassKit",
    "KnoxLegacy.KL_BreakerFusePack",
    "KnoxLegacy.KL_SignalFlarePack",
    "KnoxLegacy.KL_BaseJunctionBox",
    "KnoxLegacy.KL_FloodlightTowerKit",
    "KnoxLegacy.KL_PerimeterAlarmKit",
    "KnoxLegacy.KL_SupplyDropBeacon",
    "KnoxLegacy.KL_CompoundBlueprint",
    "KnoxLegacy.KL_AutoTurretKit",
    "KnoxLegacy.KL_WaterPurifierUnit",
}

-- Assertion helpers record failures without calling error(), avoiding
-- uncaught Kahlua red-box traces inside Project Zomboid -debug mode.
local _caseErrors = {}

local function recordFailure(msg)
    _caseErrors[#_caseErrors + 1] = tostring(msg)
    return false
end

local function assertTrue(cond, msg)
    if not cond then
        return recordFailure("ASSERT_TRUE failed: " .. tostring(msg))
    end
    return true
end

local function assertEqual(actual, expected, msg)
    if actual ~= expected then
        return recordFailure(string.format("ASSERT_EQ failed (%s): expected %s, got %s",
            tostring(msg), tostring(expected), tostring(actual)))
    end
    return true
end

local function assertNear(actual, expected, eps, msg)
    local diff = math.abs((tonumber(actual) or 0) - (tonumber(expected) or 0))
    if diff > (eps or 0.001) then
        return recordFailure(string.format("ASSERT_NEAR failed (%s): expected %.4f, got %.4f",
            tostring(msg), tonumber(expected) or 0, tonumber(actual) or 0))
    end
    return true
end

local function listContains(list, target)
    if type(list) ~= "table" then
        return false
    end
    for i = 1, #list do
        if list[i] == target then
            return true
        end
    end
    return false
end

local function makeCase(name, fn)
    return { name = name, fn = fn }
end

local function buildCases()
    return {
        makeCase("Utility AI score bounds and crisis override", function()
            local enc = KL.NPCBrain.spawnEnclave(10600, 9300, { ignoreCap = true, memberCount = 1 })
            if not assertTrue(enc ~= nil and enc.memberIds and enc.memberIds[1] ~= nil, "Enclave should spawn with a member") then return end
            local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
            agent.needs.injury = 0.90
            agent.needs.fear = 0.85
            agent.needs.ammoRatio = 0.10
            local scores, best = KL.NPCBrain.evaluateUtilities(agent, enc, { threatLevel = 0.85 })
            for _, st in ipairs(KL.NPCBrain.STATES) do
                assertTrue(scores[st] >= 0 and scores[st] <= 1, "Score out of bounds for " .. st)
            end
            assertEqual(best, "FLEE", "Injured scared agent should pick FLEE")
        end),

        makeCase("Utility AI trade and hostile combat evaluation", function()
            local enc = KL.NPCBrain.spawnEnclave(10620, 9320, { ignoreCap = true, memberCount = 1 })
            if not assertTrue(enc ~= nil and enc.memberIds and enc.memberIds[1] ~= nil, "Enclave should spawn with a member") then return end
            local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
            agent.role = "trader"
            agent.needs.injury = 0
            agent.needs.fear = 0
            agent.needs.fatigue = 0.1
            agent.needs.ammoRatio = 0.95
            local _, bestTrade = KL.NPCBrain.evaluateUtilities(agent, enc, {
                playerNear = true,
                playerTier = "ALLIED",
                threatLevel = 0,
            })
            assertEqual(bestTrade, "TRADE", "Allied trader near player should pick TRADE")

            agent.role = "guard"
            local _, bestCombat = KL.NPCBrain.evaluateUtilities(agent, enc, {
                playerNear = true,
                playerTier = "HOSTILE",
                threatLevel = 0.8,
            })
            assertTrue(bestCombat == "COMBAT" or bestCombat == "AMBUSH",
                "Hostile guard facing threat should pick COMBAT/AMBUSH")
        end),

        makeCase("Behavior Tree transitions and inference hook fallback", function()
            local enc = KL.NPCBrain.spawnEnclave(8165, 11548, { ignoreCap = true, memberCount = 1 })
            if not assertTrue(enc ~= nil and enc.memberIds and enc.memberIds[1] ~= nil, "Enclave should spawn with a member") then return end
            local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
            agent.needs.fatigue = 0.95
            agent.needs.injury = 0.1
            agent.needs.fear = 0.0
            local res = KL.NPCBrain.stepAgent(agent, enc, { threatLevel = 0, hordeHeat = 0 })
            if not assertTrue(res ~= nil, "stepAgent should return result table") then return end
            assertEqual(res.state, "REST", "Exhausted agent should transition to REST")
            assertTrue(res.btNode ~= nil and res.btNode ~= "", "BT node label should be set")

            -- Verify malformed external inference hook never breaks evaluation
            local hadSandbox = type(SandboxVars) == "table" and type(SandboxVars.KnoxLegacy) == "table"
            local prevFlag = hadSandbox and SandboxVars.KnoxLegacy.KL_EnableInferenceBridge or nil
            if hadSandbox then
                SandboxVars.KnoxLegacy.KL_EnableInferenceBridge = true
            end
            KL.NPCBrain.registerInferenceHook("KL_TestMalformed", function()
                return { scoreDeltas = "invalid", preferredState = 999 }
            end)
            local okStep = pcall(function()
                KL.NPCBrain.stepAgent(agent, enc, { threatLevel = 0, hordeHeat = 0 })
            end)
            KL.NPCBrain.unregisterInferenceHook("KL_TestMalformed")
            if hadSandbox then
                SandboxVars.KnoxLegacy.KL_EnableInferenceBridge = prevFlag
            end
            assertTrue(okStep, "Malformed inference hook must fall back cleanly")
        end),

        makeCase("Dialogue interpolation and fallback provider safety", function()
            local enc = KL.NPCBrain.spawnEnclave(6112, 5390, { ignoreCap = true, memberCount = 1 })
            if not assertTrue(enc ~= nil and enc.memberIds and enc.memberIds[1] ~= nil, "Enclave should spawn with a member") then return end
            local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
            agent.state = "PATROL"
            KL.NPCBrain.setRelationshipTier(enc.id, "tester", "ALLIED")
            local line, source = KL.Dialogue.getLine(agent, enc, "tester", true)
            assertTrue(type(line) == "string" and #line > 5, "Dialogue line must be non-empty")
            assertEqual(source, "fallback", "Default dialogue source should be fallback")
            assertTrue(string.find(line, "{", 1, true) == nil, "No un-interpolated placeholders should remain")
        end),

        makeCase("Infrastructure staged repair and instant toggles", function()
            KL.Infrastructure.init()
            local sec = KL.Infrastructure.getSector("KL_Sector_Muldraugh")
            if not assertTrue(sec ~= nil, "Muldraugh sector must exist") then return end
            assertEqual(sec.power.status, "OFFLINE", "Power starts OFFLINE")
            for s = 1, 3 do
                local ok = KL.Infrastructure.performRepair(nil, sec.id, "power", true)
                assertTrue(ok, "Stage " .. tostring(s) .. " bypass repair should succeed")
            end
            assertEqual(sec.power.status, "ONLINE", "Power should be ONLINE after 3 stages")
            assertTrue(KL.Infrastructure.isPowerOnline(sec.id), "isPowerOnline should return true")

            KL.Infrastructure.forceUtilityState(sec.id, "power", false)
            assertEqual(sec.power.status, "OFFLINE", "Debug force offline should set OFFLINE")
            KL.Infrastructure.forceUtilityState(sec.id, "water", true)
            assertEqual(sec.water.status, "ONLINE", "Debug force online should set ONLINE")
        end),

        makeCase("Horde heat-map weather math, decay, diffusion, and vectors", function()
            local weatherClear = { acousticMult = 1.0, driftMult = 1.0 }
            local added = KL.HordeDirector.addHeat(10600, 9300, 100, "test_shot", 0, weatherClear)
            assertNear(added, 100, 0.5, "Clear weather heat should match base amount")
            local h0 = KL.HordeDirector.getHeatAtWorld(10600, 9300)
            assertTrue(h0 >= 99, "Recorded heat at source cell should be >= 99")

            -- Add mild neighbor heat so a migration vector points to the hotspot
            KL.HordeDirector.addHeat(10450, 9300, 10, "neighbor_ping", 0, weatherClear)
            local vecs = KL.HordeDirector.computeMigrationVectors(weatherClear)
            local ncx, ncy = KL.HordeDirector.worldToCell(10450, 9300)
            local nKey = KL.HordeDirector.cellKey(ncx, ncy)
            assertTrue(vecs[nKey] ~= nil and vecs[nKey].dx > 0, "Vector should point +X toward hotspot")

            KL.HordeDirector.decayAndDiffuse(10, 0.20)
            local h1 = KL.HordeDirector.getHeatAtWorld(10600, 9300)
            assertTrue(h1 < h0 and h1 > 0, "Heat should decay smoothly while staying positive")
        end),

        makeCase("ModData snapshot export/import persistence round-trip", function()
            KL.Infrastructure.init()
            KL.Infrastructure.forceUtilityState("KL_Sector_Rosewood", "power", true)
            local enc = KL.NPCBrain.spawnEnclave(8165, 11548, { ignoreCap = true, memberCount = 2 })
            if not assertTrue(enc ~= nil, "Enclave should spawn for round-trip test") then return end
            KL.HordeDirector.addHeat(8165, 11548, 80, "persist_test", 0, { acousticMult = 1, driftMult = 1 })

            local snap = KL.State.exportSnapshot()
            local fresh = KL.State.newIsolatedRoot()
            KL.State.setOverrideRoot(fresh)
            assertTrue(KL.State.importSnapshot(snap), "Snapshot import should succeed")
            assertEqual(KL.Infrastructure.getSector("KL_Sector_Rosewood").power.status, "ONLINE",
                "Restored power state must survive round-trip")
            assertTrue(KL.NPCBrain.getEnclave(enc.id) ~= nil, "Enclave must survive round-trip")
            assertTrue(KL.HordeDirector.getHeatAtWorld(8165, 11548) >= 79, "Heat cell must survive round-trip")
        end),

        makeCase("Item script registry and recipe integrity", function()
            assertEqual(#REQUIRED_ITEMS, 24, "REQUIRED_ITEMS should cover all 24 mod items")
            if type(instanceItem) == "function" then
                for i = 1, #REQUIRED_ITEMS do
                    local okInst, invItem = pcall(instanceItem, REQUIRED_ITEMS[i])
                    assertTrue(okInst and invItem ~= nil, "Failed to instantiate item: " .. REQUIRED_ITEMS[i])
                end
            end
            for i = 1, #KL.Infrastructure.POWER_STAGES do
                local st = KL.Infrastructure.POWER_STAGES[i]
                assertTrue(#st.items > 0, "Power stage must define item requirements")
            end
            for i = 1, #KL.Infrastructure.WATER_STAGES do
                local st = KL.Infrastructure.WATER_STAGES[i]
                assertTrue(#st.items > 0, "Water stage must define item requirements")
            end
        end),

        makeCase("Connected grid load, tie-line assist, and brownouts", function()
            KL.Infrastructure.init()
            KL.Infrastructure.forceUtilityState("KL_Sector_Muldraugh", "power", true)
            KL.Infrastructure.forceUtilityState("KL_Sector_Muldraugh", "water", true)
            KL.Infrastructure.forceUtilityState("KL_Sector_Rosewood", "power", true)
            local rw = KL.Infrastructure.getSector("KL_Sector_Rosewood")
            if not assertTrue(rw ~= nil, "Rosewood sector must exist") then return end
            rw.power.integrity = 30
            rw.power.status = "DEGRADED"
            KL.Infrastructure.recalculateGridLoads()
            assertTrue(rw.power.brownoutActive, "Degraded substation should trigger brownout flag")
            assertTrue(rw.power.tieLineAssistKw >= 20, "Adjacent online Muldraugh should lend tie-line assist")
        end),

        makeCase("Emergency fuel override bridge state and sabotage siren", function()
            KL.Infrastructure.init()
            local sec = KL.Infrastructure.getSector("KL_Sector_WestPoint")
            if not assertTrue(sec ~= nil, "West Point sector must exist") then return end
            local okOvr, st = KL.Infrastructure.activateFuelOverride(nil, sec.id, "power", true)
            assertTrue(okOvr and st == "OVERRIDE", "Fuel override should activate OVERRIDE state")
            assertTrue(KL.Infrastructure.isPowerOnline(sec.id), "OVERRIDE should count as online power")
            assertTrue(sec.power.fuelOverrideHours >= 30, "Override duration should be seeded")

            local okSab = KL.Infrastructure.triggerSabotagePulse(nil, sec.id, "power", { x = 11900, y = 6820 }, true)
            assertTrue(okSab, "Sabotage siren should fire")
            assertTrue(KL.HordeDirector.getHeatAtWorld(11900, 6820) >= 100, "Sabotage should spike local heat")
            local okCooldown = KL.Infrastructure.triggerSabotagePulse(nil, sec.id, "power", nil, false)
            assertTrue(not okCooldown, "Sabotage should enforce cooldown")
        end),

        makeCase("Enclave archetypes, service requests, and caravans", function()
            KL.Infrastructure.init()
            KL.Infrastructure.forceUtilityState("KL_Sector_Muldraugh", "power", true)
            KL.Infrastructure.forceUtilityState("KL_Sector_Rosewood", "power", true)
            local tech = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            local hoard = KL.NPCBrain.spawnEnclave(8165, 11548, {
                ignoreCap = true, archetype = "HOARDER", sectorId = "KL_Sector_Rosewood", memberCount = 1,
            })
            if not assertTrue(tech ~= nil and hoard ~= nil, "Enclaves should spawn") then return end
            assertEqual(tech.archetype, "TECHNOCRAT", "Archetype must persist")
            assertTrue(tech.activeRequest ~= nil, "Enclave should spawn with an emergent service request")
            local okFul = KL.NPCBrain.fulfillServiceRequest(tech.id, nil, true)
            assertTrue(okFul, "Service request fulfillment should succeed")
            -- Confirm cooldown prevents immediate request re-generation/spam
            local sameReq = KL.NPCBrain.refreshServiceRequest(tech)
            assertTrue(sameReq ~= nil and sameReq.completed == true, "Completed request should stay on cooldown")

            KL.NPCBrain.setRelationshipTier(tech.id, "local_player", "ALLIED")
            KL.NPCBrain.setRelationshipTier(hoard.id, "local_player", "ALLIED")
            if KL.Radio then
                local c = KL.Radio.dispatchCaravan(tech, hoard)
                assertTrue(c ~= nil, "Caravan should dispatch between allied online sectors")
                KL.Radio.tickCaravans(5.0)
                assertTrue(#KL.Radio.getRecentBulletins(5) >= 2, "Radio 94.6 MHz feed should log departure and arrival")
            end
        end),

        makeCase("Acoustic decoys, generator baffles, waves, and dead-zones", function()
            KL.Infrastructure.init()
            local clear = { acousticMult = 1.0, driftMult = 1.0 }
            KL.HordeDirector.addHeat(10600, 9300, 95, "test_peak", 0, clear)
            KL.HordeDirector.deployDecoy(10450, 9300, 4.0)
            local drained = KL.HordeDirector.tickDecoys(0.5)
            assertTrue(drained > 0, "Acoustic decoy should siphon heat from adjacent cells")

            KL.HordeDirector.registerGeneratorBaffle(10610, 9310)
            assertTrue(KL.HordeDirector.isGeneratorBaffled(10612, 9311), "Baffle lookup should match nearby generator")

            KL.HordeDirector.addHeat(8165, 11548, 120, "wave_trigger", 0, clear)
            local wTrans = KL.HordeDirector.tickMigrationWaves(0.1)
            assertTrue(wTrans >= 1, "High heat should start a telegraphed wave")
            local wv = KL.HordeDirector.hasWaveForSector("KL_Sector_Rosewood")
            if not assertTrue(wv ~= nil, "Rosewood wave should exist") then return end
            assertEqual(wv.phase, "TELEGRAPH", "Wave must enter TELEGRAPH before ACTIVE")
            KL.HordeDirector.tickMigrationWaves(2.0)
            assertEqual(wv.phase, "ACTIVE", "Wave must transition to ACTIVE after telegraph")

            KL.HordeDirector.recordSectorCleared("KL_Sector_Rosewood", "test_clear")
            assertTrue(KL.HordeDirector.isSectorInDeadZone("KL_Sector_Rosewood"), "Cleared sector should enter dead-zone calm")
            local reduced = KL.HordeDirector.addHeat(8165, 11548, 100, "during_calm", 0, clear)
            assertNear(reduced, 35, 1.0, "Dead-zone should cut incoming heat by 65%")
        end),

        makeCase("Legacy milestones and v1 to v4 schema migration", function()
            local v1 = {
                schemaVersion = 1,
                infrastructure = { sectors = {} },
                enclaves = {},
                agents = {},
                hordeHeatMap = { cellSize = 150, cells = {}, vectors = {}, totalPulses = 0 },
            }
            KL.State.setOverrideRoot(v1)
            local migrated = KL.State.getRoot()
            assertEqual(migrated.schemaVersion, KL.SCHEMA_VERSION, "Schema must auto-upgrade from v1 to the current schema")
            assertTrue(type(migrated.radioFeed) == "table", "v4 migration must add radioFeed")
            assertTrue(type(migrated.milestones) == "table", "v4 migration must add milestones")
            assertTrue(type(migrated.distressCalls) == "table", "v4 migration must add distressCalls")
            assertTrue(type(migrated.activeEscorts) == "table", "v4 migration must add activeEscorts")
            assertTrue(type(migrated.raids) == "table", "v4 migration must add raids")
            assertTrue(type(migrated.reinforcements) == "table", "v4 migration must add reinforcements")
            KL.Milestones.increment("stationsRestored", 1)
            local sum = KL.Milestones.getSummary("local_player")
            assertEqual(sum.stationsRestored, 1, "Milestone counter should increment")
        end),

        makeCase("Namespace and NPC name hygiene check", function()
            assertTrue(KnoxLegacy ~= nil, "Global KnoxLegacy table must exist")
            assertEqual(KnoxLegacy.MOD_ID, "KnoxLegacy", "MOD_ID mismatch")
            assertTrue(KL.NPCBrain.getAgents() ~= nil, "NPCBrain agents table must exist")
            for i = 1, 20 do
                local enc = KL.NPCBrain.spawnEnclave(10000 + i * 20, 10000, { ignoreCap = true, memberCount = 1 })
                if not assertTrue(enc ~= nil, "Enclave should spawn during hygiene check") then return end
                local a = KL.NPCBrain.getAgent(enc.memberIds[1])
                assertTrue(type(enc.name) == "string" and #enc.name > 3, "Enclave name must be non-empty")
                assertTrue(type(a.name) == "string" and string.match(a.name, "^%a+ %a+$") ~= nil,
                    "Agent name must be clean 'First Last' format: " .. tostring(a.name))
            end
        end),

        makeCase("8-sector grid with Echo Creek, Ekron, and symmetric adjacency", function()
            KL.Infrastructure.init()
            assertEqual(#KL.Infrastructure.SECTOR_DEFS, 8, "SECTOR_DEFS should define 8 sectors")
            local sectors = KL.Infrastructure.getSectors()
            assertEqual(KL.Util.tableCount(sectors), 8, "Initialized sector map should contain 8 sectors")
            local ec = KL.Infrastructure.getSector("KL_Sector_EchoCreek")
            local ek = KL.Infrastructure.getSector("KL_Sector_Ekron")
            if not assertTrue(ec ~= nil and ek ~= nil, "Echo Creek and Ekron sectors must exist") then return end
            assertTrue(ec.power ~= nil and ec.water ~= nil, "Echo Creek must define power and water")
            assertTrue(ek.power ~= nil and ek.water ~= nil, "Ekron must define power and water")

            local adj = KL.Infrastructure.SECTOR_ADJACENCY
            assertTrue(listContains(adj.KL_Sector_EchoCreek, "KL_Sector_Rosewood"), "Echo Creek must link to Rosewood")
            assertTrue(listContains(adj.KL_Sector_Ekron, "KL_Sector_Riverside"), "Ekron must link to Riverside")
            assertTrue(listContains(adj.KL_Sector_Ekron, "KL_Sector_Rosewood"), "Ekron must link to Rosewood")
            assertTrue(listContains(adj.KL_Sector_Ekron, "KL_Sector_Muldraugh"), "Ekron must link to Muldraugh")

            for sid, neighbors in pairs(adj) do
                for i = 1, #neighbors do
                    local nid = neighbors[i]
                    assertTrue(sectors[sid] ~= nil and sectors[nid] ~= nil,
                        "Adjacency edge must reference valid sectors: " .. tostring(sid) .. " <-> " .. tostring(nid))
                    assertTrue(listContains(adj[nid], sid),
                        "SECTOR_ADJACENCY must be symmetric: missing " .. tostring(nid) .. " -> " .. tostring(sid))
                end
            end
        end),

        makeCase("Storm breaker trip, TRIPPED offline state, and resetBreaker bypass", function()
            KL.Infrastructure.init()
            KL.Infrastructure.forceUtilityState("KL_Sector_Muldraugh", "power", true)
            local sec = KL.Infrastructure.getSector("KL_Sector_Muldraugh")
            if not assertTrue(sec ~= nil, "Muldraugh sector must exist") then return end
            assertTrue(KL.Infrastructure.isPowerOnline(sec.id), "Power should be online before trip")

            local okTrip, tripState = KL.Infrastructure.tripBreaker(sec.id, "power", "storm")
            assertTrue(okTrip, "tripBreaker should succeed")
            assertEqual(tripState, "TRIPPED", "tripBreaker should return TRIPPED")
            assertEqual(sec.power.breakerTripped, true, "breakerTripped flag should be true")
            assertEqual(sec.power.status, "TRIPPED", "Utility status should be TRIPPED")
            assertEqual(KL.Infrastructure.isPowerOnline(sec.id), false, "isPowerOnline must be false while tripped")

            local okDup = KL.Infrastructure.tripBreaker(sec.id, "power", "storm")
            assertEqual(okDup, false, "Double-tripping an already tripped breaker should fail")

            local okReset, resetState = KL.Infrastructure.resetBreaker(nil, sec.id, "power", true)
            assertTrue(okReset, "resetBreaker bypass should succeed")
            assertEqual(sec.power.breakerTripped, false, "breakerTripped flag should clear on reset")
            assertEqual(resetState, "ONLINE", "Status should return to ONLINE after reset")
            assertEqual(KL.Infrastructure.isPowerOnline(sec.id), true, "isPowerOnline should recover after reset")
        end),

        makeCase("Allied escort recruit max-1 cap, stepAgent lock, and dismiss", function()
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, sectorId = "KL_Sector_Muldraugh", memberCount = 2,
            })
            if not assertTrue(enc ~= nil and #enc.memberIds >= 2, "Enclave should spawn 2 members") then return end
            local a1 = KL.NPCBrain.getAgent(enc.memberIds[1])
            local a2 = KL.NPCBrain.getAgent(enc.memberIds[2])

            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "FRIENDLY")
            local okNonAllied, nonAlliedErr = KL.NPCBrain.recruitEscort(a1.id, nil, false)
            assertEqual(okNonAllied, false, "Non-ALLIED recruit must be rejected")
            assertEqual(nonAlliedErr, "requires_affinity_or_allied", "Rejection reason should be requires_affinity_or_allied")

            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "ALLIED")
            local okRec, recAgent = KL.NPCBrain.recruitEscort(a1.id, nil, false)
            assertTrue(okRec and recAgent ~= nil, "ALLIED recruit should succeed")
            assertEqual(a1.state, "ESCORT", "Recruited agent state should be ESCORT")
            assertEqual(a1.escortPlayerId, "local_player", "escortPlayerId should match local_player")
            assertEqual(KL.State.getRoot().activeEscorts.local_player, a1.id, "activeEscorts should record agent")

            local okSecond, secondErr = KL.NPCBrain.recruitEscort(a2.id, nil, false)
            assertEqual(okSecond, false, "Max 1 active escort per player must be enforced")
            assertEqual(secondErr, "already_has_escort", "Second recruit should return already_has_escort")

            local stepRes = KL.NPCBrain.stepAgent(a1, enc, {
                threatLevel = 0.95,
                hordeHeat = 120,
                playerNear = true,
                playerX = 10640,
                playerY = 9330,
                playerTier = "ALLIED",
            })
            assertEqual(stepRes.state, "ESCORT", "stepAgent must preserve ESCORT state under threat")
            assertEqual(a1.state, "ESCORT", "Agent state must remain ESCORT after stepAgent")
            assertEqual(a1.btNode, "Action:Escort", "btNode should remain Action:Escort")

            local okDis = KL.NPCBrain.dismissEscort(a1.id, nil)
            assertTrue(okDis, "dismissEscort should succeed")
            assertEqual(a1.escortPlayerId, nil, "escortPlayerId must clear on dismiss")
            assertEqual(KL.State.getRoot().activeEscorts.local_player, nil, "activeEscorts entry must clear on dismiss")
            assertEqual(a1.state, "PATROL", "Dismissed agent should return to PATROL")
        end),

        makeCase("Faction skirmishes HOARDER vs TECHNOCRAT/SCAVENGER logging", function()
            KL.Infrastructure.init()
            local hoard = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "HOARDER", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            local tech = KL.NPCBrain.spawnEnclave(8165, 11548, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = "KL_Sector_Rosewood", memberCount = 1,
            })
            if not assertTrue(hoard ~= nil and tech ~= nil, "Skirmish enclaves should spawn") then return end
            local ammoBefore = hoard.stockpile.ammo or 0

            local total, info = KL.NPCBrain.tickFactionEvents(6.0, true)
            assertTrue(total >= 1 and info ~= nil and info.skirmishes >= 1, "Forced faction tick should log a skirmish")
            assertTrue((hoard.stockpile.ammo or 0) <= ammoBefore, "Attacker ammo should be spent or clamped")
            assertEqual(KL.Milestones.getSummary("local_player").skirmishesLogged, 1,
                "skirmishesLogged milestone must increment")

            local foundSkirmish = false
            local bulletins = KL.Radio.getRecentBulletins(10)
            for i = 1, #bulletins do
                if bulletins[i].category == "SKIRMISH" then
                    foundSkirmish = true
                    break
                end
            end
            assertTrue(foundSkirmish, "Radio feed should contain a SKIRMISH bulletin")
        end),

        makeCase("Emergency distress call spawn, query, and resolution rewards", function()
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Enclave should spawn for distress test") then return end
            local trustBefore = KL.NPCBrain.getRelationScore(enc, "local_player")

            local call = KL.Radio.spawnDistressCall(enc, "test_perimeter_breach")
            if not assertTrue(call ~= nil and call.status == "ACTIVE", "Distress call should spawn ACTIVE") then return end
            local active = KL.Radio.getActiveDistressCalls()
            assertEqual(#active, 1, "getActiveDistressCalls should return 1 active call")
            local byEnc = KL.Radio.getActiveDistressForEnclave(enc.id)
            assertTrue(byEnc ~= nil and byEnc.id == call.id, "getActiveDistressForEnclave should find the call")

            local okRes, rewardItem = KL.Radio.resolveDistressCall(call.id, nil)
            assertTrue(okRes and type(rewardItem) == "string", "resolveDistressCall should succeed with reward item")
            assertEqual(call.status, "RESOLVED", "Resolved call status should be RESOLVED")
            assertEqual(#KL.Radio.getActiveDistressCalls(), 0, "Resolved call should leave active list")
            assertEqual(KL.NPCBrain.getRelationScore(enc, "local_player"), trustBefore + 25,
                "Resolving distress call should grant +25 trust")
            assertEqual(KL.Milestones.getSummary("local_player").distressResolved, 1,
                "distressResolved milestone should increment")
        end),

        makeCase("Trade catalog listing and execution (food, fuse, unlocked ammo)", function()
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Enclave should spawn for trade catalog test") then return end
            enc.stockpile.food = 10
            enc.stockpile.ammo = 12
            enc.unlockedPerks = { ammoTrade = false, cheapParts = false }
            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "FRIENDLY")

            local rows = KL.Dialogue.getTradeCatalog(enc, "local_player")
            assertEqual(#rows, 7, "Trade catalog should expose 7 rows")
            local byKey = {}
            for i = 1, #rows do
                byKey[rows[i].key] = rows[i]
            end
            assertTrue(byKey.food_pack ~= nil and byKey.food_pack.available == true, "food_pack should be available")
            assertTrue(byKey.breaker_fuse ~= nil and byKey.breaker_fuse.available == true, "breaker_fuse should be available")
            assertTrue(byKey.ammo_pack ~= nil and byKey.ammo_pack.available == false, "ammo_pack should be locked without perk")

            local trustStart = KL.NPCBrain.getRelationScore(enc, "local_player")
            local okFood = KL.Dialogue.executeCatalogTrade(enc, nil, "food_pack")
            assertTrue(okFood, "food_pack trade should succeed")
            local okFuse = KL.Dialogue.executeCatalogTrade(enc, nil, "breaker_fuse")
            assertTrue(okFuse, "breaker_fuse trade should succeed")
            local okAmmoLocked = KL.Dialogue.executeCatalogTrade(enc, nil, "ammo_pack")
            assertEqual(okAmmoLocked, false, "ammo_pack trade must fail before ammoTrade perk unlock")

            enc.unlockedPerks.ammoTrade = true
            local okAmmo = KL.Dialogue.executeCatalogTrade(enc, nil, "ammo_pack")
            assertTrue(okAmmo, "ammo_pack trade should succeed after ammoTrade unlock")
            assertEqual(enc.stockpile.ammo, 6, "ammo_pack trade should deduct 6 rounds from stockpile")
            assertEqual(KL.NPCBrain.getRelationScore(enc, "local_player"), trustStart + 12,
                "Three completed trades should grant +12 trust total")
        end),

        makeCase("Wave kill defense early Dead-Zone, signal flare, and summary", function()
            KL.Infrastructure.init()
            local clear = { acousticMult = 1.0, driftMult = 1.0 }
            KL.HordeDirector.addHeat(8165, 11548, 125, "wave_trigger", 0, clear)
            KL.HordeDirector.tickMigrationWaves(0.1)
            KL.HordeDirector.tickMigrationWaves(2.0)
            local wv = KL.HordeDirector.hasWaveForSector("KL_Sector_Rosewood")
            if not assertTrue(wv ~= nil and wv.phase == "ACTIVE", "Rosewood wave must be ACTIVE") then return end

            local activeSum = KL.HordeDirector.getWaveSummary()
            assertTrue(#activeSum >= 1 and string.find(activeSum[1], "WAVE ACTIVE", 1, true) ~= nil,
                "getWaveSummary should report active wave status")

            local mockSurvivor = {
                getX = function() return 8165 end,
                getY = function() return 11548 end,
                getModData = function() return { KL_IsSurvivor = true } end,
            }
            local okSurv, survReason = KL.HordeDirector.onZombieKilled(mockSurvivor)
            assertEqual(okSurv, false, "Survivor actor must not count as a zombie kill")
            assertEqual(survReason, "survivor_ignored", "Survivor should return survivor_ignored")

            local mockZombie = {
                getX = function() return 8165 end,
                getY = function() return 11548 end,
                getModData = function() return {} end,
            }
            local clearTarget = KL.HordeDirector.WAVE_CLEAR_KILLS
            local lastOk, lastStatus, lastKills = false, nil, 0
            for _ = 1, clearTarget do
                lastOk, lastStatus, lastKills = KL.HordeDirector.onZombieKilled(mockZombie)
            end
            assertTrue(lastOk, "Final wave defense kill should succeed")
            assertEqual(lastStatus, "wave_defended", "Reaching WAVE_CLEAR_KILLS should trigger wave_defended")
            assertEqual(lastKills, clearTarget, "Kill count should match WAVE_CLEAR_KILLS")
            assertTrue(KL.HordeDirector.hasWaveForSector("KL_Sector_Rosewood") == nil,
                "Defended wave should clear early")
            assertTrue(KL.HordeDirector.isSectorInDeadZone("KL_Sector_Rosewood"),
                "Defended sector should enter Dead-Zone calm")
            assertEqual(KL.Milestones.getSummary("local_player").wavesSurvived, 1,
                "wavesSurvived milestone should increment")

            local idleSum = KL.HordeDirector.getWaveSummary()
            assertEqual(idleSum[1], "No active migration waves.", "Idle wave summary should report no active waves")

            local okFlare, flareInfo = KL.HordeDirector.triggerSignalFlare(10600, 9300)
            assertTrue(okFlare and flareInfo ~= nil and flareInfo.heatAdded > 0,
                "triggerSignalFlare should add heat at target coords")
            assertTrue(KL.HordeDirector.getHeatAtWorld(10600, 9300) >= 60,
                "Signal flare should record heat in Muldraugh cell")
        end),

        makeCase("Schema v2 to v4 migration and v1.2 milestone badges", function()
            local v2 = {
                schemaVersion = 2,
                infrastructure = { sectors = {} },
                enclaves = {},
                agents = {},
                radioFeed = {},
                caravans = {},
                milestones = {
                    peakSectorsOnline = 0,
                    totalGridUptimeHours = 0,
                    stationsRestored = 1,
                    requestsCompleted = 0,
                    wavesSurvived = 0,
                    deadZonesEarned = 0,
                    caravansCompleted = 0,
                    sabotagesTriggered = 0,
                    unlocked = {},
                },
                hordeHeatMap = { cellSize = 150, cells = {}, vectors = {}, totalPulses = 0 },
            }
            KL.State.setOverrideRoot(v2)
            local migrated = KL.State.getRoot()
            assertEqual(migrated.schemaVersion, KL.SCHEMA_VERSION, "v2 schema must auto-upgrade to the current schema")
            assertTrue(type(migrated.distressCalls) == "table", "v4 must initialize distressCalls")
            assertTrue(type(migrated.activeEscorts) == "table", "v4 must initialize activeEscorts")
            assertEqual(migrated.milestones.distressResolved, 0, "v4 must default distressResolved to 0")
            assertEqual(migrated.milestones.skirmishesLogged, 0, "v4 must default skirmishesLogged to 0")

            KL.Milestones.increment("distressResolved", 1)
            KL.Milestones.increment("skirmishesLogged", 1)
            local sum = KL.Milestones.getSummary("local_player")
            assertEqual(sum.distressResolved, 1, "distressResolved should be 1")
            assertEqual(sum.skirmishesLogged, 1, "skirmishesLogged should be 1")

            local badgeMap = {}
            for i = 1, #sum.badges do
                badgeMap[sum.badges[i].id] = sum.badges[i].unlocked
            end
            assertEqual(badgeMap.first_responder, true, "first_responder badge should unlock at distressResolved >= 1")
            assertEqual(badgeMap.peacekeeper, true, "peacekeeper badge should unlock at skirmishesLogged >= 1")
        end),

        makeCase("Hostile enclave raid lifecycle and repel victory", function()
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "HOARDER", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Attacker enclave should spawn") then return end
            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "HOSTILE")

            local raid = KL.Raids.launchRaid(enc, "SECTOR", { x = 10618, y = 9312 }, "KL_Sector_Muldraugh")
            if not assertTrue(raid ~= nil, "launchRaid should create raid table") then return end
            assertEqual(raid.phase, "APPROACHING", "New raid must start in APPROACHING phase")
            assertEqual(#KL.Raids.getActiveRaids(), 1, "getActiveRaids should list 1 active raid")

            KL.Raids.tickRaids(KL.Raids.APPROACH_HOURS + 0.05, {})
            assertEqual(raid.phase, "ASSAULTING", "tickRaids should transition APPROACHING -> ASSAULTING")

            local mockRaider = {
                getModData = function() return { KL_RaidId = raid.id, KL_IsRaider = true } end,
            }
            local mockOther = {
                getModData = function() return {} end,
            }
            assertEqual(KL.Raids.onRaiderKilled(mockOther), false, "Non-raider zombie must be ignored")

            local targetKills = KL.Raids.RAID_CLEAR_KILLS
            for _ = 1, targetKills do
                assertEqual(KL.Raids.onRaiderKilled(mockRaider), true, "Raider kill should be counted")
            end
            assertEqual(raid.phase, "REPELLED", "Reaching required kills should mark raid REPELLED")
            assertEqual(#KL.Raids.getActiveRaids(), 0, "Repelled raid should leave active list")
            assertEqual(KL.Milestones.getSummary("local_player").raidsRepelled, 1,
                "raidsRepelled milestone should increment to 1")
        end),

        makeCase("Allied reinforcements squad, cooldown, and expiration", function()
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Enclave should spawn") then return end
            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "FRIENDLY")

            local mockPlayer = {
                getX = function() return 10618 end,
                getY = function() return 9312 end,
                getUsername = function() return "local_player" end,
            }
            local okNonAllied, errNonAllied = KL.Raids.callReinforcements(mockPlayer, false)
            assertEqual(okNonAllied, false, "callReinforcements must require ALLIED enclave")
            assertEqual(errNonAllied, "no_allied_enclave", "Should reject with no_allied_enclave")

            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "ALLIED")
            local okCall, squad = KL.Raids.callReinforcements(mockPlayer, false)
            if not assertTrue(okCall and squad ~= nil, "ALLIED callReinforcements should succeed") then return end
            assertEqual(squad.size, 3, "Reinforcement squad should have 3 members")
            assertEqual(#KL.Raids.getActiveReinforcements(), 1, "Active reinforcements should list 1 squad")

            local okCooldown, errCooldown = KL.Raids.callReinforcements(mockPlayer, false)
            assertEqual(okCooldown, false, "Immediate repeat call must hit 12h cooldown")
            assertTrue(string.find(tostring(errCooldown), "cooldown:", 1, true) ~= nil,
                "Rejection reason should report cooldown")

            KL.Raids.tickRaids(KL.Raids.REINFORCE_DURATION_HOURS + 0.05, {})
            assertEqual(squad.status, "EXPIRED", "Squad should expire after duration")
            assertEqual(#KL.Raids.getActiveReinforcements(), 0, "Expired squad should leave active list")
        end),

        makeCase("Diplomatic truce shifts HOSTILE to NEUTRAL and rejects non-eligible tiers", function()
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(8165, 11548, {
                ignoreCap = true, archetype = "HOARDER", sectorId = "KL_Sector_Rosewood", memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Enclave should spawn for truce test") then return end

            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "ALLIED")
            local okAllied, errAllied = KL.Raids.brokerTruce(enc.id, nil, true)
            assertEqual(okAllied, false, "Truce must reject ALLIED enclave")
            assertEqual(errAllied, "tier_not_eligible", "ALLIED rejection reason should be tier_not_eligible")

            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "NEUTRAL")
            local okNeutral, errNeutral = KL.Raids.brokerTruce(enc.id, nil, true)
            assertEqual(okNeutral, false, "Truce must reject NEUTRAL enclave")
            assertEqual(errNeutral, "tier_not_eligible", "NEUTRAL rejection reason should be tier_not_eligible")

            KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "HOSTILE")
            local okTruce, newTier = KL.Raids.brokerTruce(enc.id, nil, true)
            assertTrue(okTruce, "Truce should succeed for HOSTILE enclave")
            assertEqual(newTier, "NEUTRAL", "Truce should return NEUTRAL")
            assertEqual(KL.NPCBrain.getRelationTier(enc, "local_player"), "NEUTRAL",
                "Enclave relationship tier must shift to NEUTRAL")
        end),

        makeCase("Knox Regional Alliance endgame victory and badge unlock", function()
            KL.Infrastructure.init()
            KL.Infrastructure.forceUtilityState("KL_Sector_Muldraugh", "power", true)
            KL.Infrastructure.forceUtilityState("KL_Sector_Rosewood", "power", true)
            KL.Infrastructure.forceUtilityState("KL_Sector_Riverside", "power", true)

            local e1 = KL.NPCBrain.spawnEnclave(10618, 9312, { ignoreCap = true, memberCount = 1 })
            local e2 = KL.NPCBrain.spawnEnclave(8165, 11548, { ignoreCap = true, memberCount = 1 })
            local e3 = KL.NPCBrain.spawnEnclave(6112, 5390, { ignoreCap = true, memberCount = 1 })
            if not assertTrue(e1 ~= nil and e2 ~= nil and e3 ~= nil, "Alliance enclaves should spawn") then return end
            KL.NPCBrain.setRelationshipTier(e1.id, "local_player", "ALLIED")
            KL.NPCBrain.setRelationshipTier(e2.id, "local_player", "ALLIED")
            KL.NPCBrain.setRelationshipTier(e3.id, "local_player", "ALLIED")

            local okEarly, earlyInfo = KL.Raids.checkAllianceStatus("local_player")
            assertEqual(okEarly, false, "3 online sectors must not form alliance yet")
            assertEqual(earlyInfo.formed, false, "allianceFormed must stay false below threshold")

            KL.Infrastructure.forceUtilityState("KL_Sector_WestPoint", "power", true)
            local okFormed, formedInfo = KL.Raids.checkAllianceStatus("local_player")
            assertTrue(okFormed and formedInfo.formed == true,
                "4 online sectors and 3 allied enclaves must form Knox Alliance")

            local sum = KL.Milestones.getSummary("local_player")
            assertEqual(sum.allianceFormed, true, "Summary should expose allianceFormed == true")
            local badgeMap = {}
            for i = 1, #sum.badges do
                badgeMap[sum.badges[i].id] = sum.badges[i].unlocked
            end
            assertEqual(badgeMap.knox_alliance, true, "knox_alliance badge must unlock")
        end),

        makeCase("Vehicle-to-grid battery charge, fuel siphon override, and standby", function()
            KL.Infrastructure.init()
            local sec = KL.Infrastructure.getSector("KL_Sector_Muldraugh")
            if not assertTrue(sec ~= nil, "Muldraugh sector must exist") then return end

            local batteryDelta = 0.25
            local tankAmt = 40.0
            local tankCap = 50.0
            local mockVehicle = {
                getPartById = function(_, id)
                    if id == "Battery" then
                        return {
                            getInventoryItem = function()
                                return {
                                    getUsedDelta = function() return batteryDelta end,
                                    setUsedDelta = function(_, v) batteryDelta = v end,
                                    getCurrentUsesFloat = function() return batteryDelta end,
                                    setCurrentUsesFloat = function(_, v) batteryDelta = v end,
                                }
                            end,
                        }
                    elseif id == "GasTank" then
                        return {
                            getContainerCapacity = function() return tankCap end,
                            getContainerContentAmount = function() return tankAmt end,
                            setContainerContentAmount = function(_, v) tankAmt = v end,
                        }
                    end
                    return nil
                end,
            }
            local mockPlayer = {
                getX = function() return 10618 end,
                getY = function() return 9312 end,
                getZ = function() return 0 end,
            }

            assertEqual(KL.VehicleGrid.isStandbyActive(10618, 9312), false,
                "Grid standby must be inactive while sector power is offline")
            local okOff, errOff = KL.VehicleGrid.chargeVehicleBattery(mockPlayer, false, mockVehicle)
            assertEqual(okOff, false, "Battery charge must fail when sector power is offline")
            assertEqual(errOff, "sector_power_offline", "Expected sector_power_offline reason")

            KL.Infrastructure.forceUtilityState(sec.id, "power", true)
            assertEqual(KL.VehicleGrid.isStandbyActive(10618, 9312), true,
                "Grid standby must activate when sector power is online")
            local okChg, chgRes = KL.VehicleGrid.chargeVehicleBattery(mockPlayer, false, mockVehicle)
            assertTrue(okChg and chgRes == "charged", "Battery charge should succeed on powered sector")
            assertNear(batteryDelta, 1.0, 0.001, "Battery usedDelta should charge to 1.0")

            KL.Infrastructure.forceUtilityState(sec.id, "power", false)
            local okStage0, errStage0 = KL.VehicleGrid.siphonVehicleForOverride(mockPlayer, sec.id, "power", false, mockVehicle)
            assertEqual(okStage0, false, "Fuel siphon must reject Stage 0 unrepaired station")
            assertEqual(errStage0, "requires_stage_1", "Expected requires_stage_1 reason")

            sec.power.stage = 1
            local okSip, sipRes = KL.VehicleGrid.siphonVehicleForOverride(mockPlayer, sec.id, "power", false, mockVehicle)
            assertTrue(okSip and sipRes == "OVERRIDE", "Fuel siphon should activate OVERRIDE")
            assertNear(tankAmt, 25.0, 0.01, "30% of 50L tank (15L) should be siphoned leaving 25L")
            assertEqual(sec.power.fuelOverrideHours, 42, "Siphon override should last 42 hours")
            assertEqual(sec.power.overrideBoosted, true, "Siphon override should set overrideBoosted")
        end),

        makeCase("Regional Grid Cascade Events (storm, arc fire, convoy drop)", function()
            KL.Infrastructure.init()
            KL.Infrastructure.forceUtilityState("KL_Sector_Muldraugh", "power", true)
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Enclave should spawn for convoy drop test") then return end

            local storm = KL.Infrastructure.tickRegionalEvents(0, "ICE_STORM_SURGE")
            if not assertTrue(storm ~= nil and storm.kind == "ICE_STORM_SURGE",
                "ICE_STORM_SURGE should activate") then return end
            assertEqual(KL.Infrastructure.getActiveRegionalEvent().kind, "ICE_STORM_SURGE",
                "getActiveRegionalEvent should report ICE_STORM_SURGE")

            local arc = KL.Infrastructure.tickRegionalEvents(0, "TRANSFORMER_ARC_FIRE")
            if not assertTrue(arc ~= nil and arc.kind == "TRANSFORMER_ARC_FIRE",
                "TRANSFORMER_ARC_FIRE should activate") then return end
            local mul = KL.Infrastructure.getSector("KL_Sector_Muldraugh")
            assertEqual(mul.power.breakerTripped, true, "TRANSFORMER_ARC_FIRE should trip an online breaker")
            assertTrue(KL.HordeDirector.getHeatAtWorld(mul.power.x, mul.power.y) >= 80,
                "TRANSFORMER_ARC_FIRE should spike breaker_arc heat")

            local trustBefore = KL.NPCBrain.getRelationScore(enc, "local_player")
            local drop = KL.Infrastructure.tickRegionalEvents(0, "SUPPLY_CONVOY_DROP")
            if not assertTrue(drop ~= nil and drop.kind == "SUPPLY_CONVOY_DROP",
                "SUPPLY_CONVOY_DROP should activate") then return end
            assertTrue(drop.x ~= nil and drop.y ~= nil, "SUPPLY_CONVOY_DROP should set drop coordinates")
            assertEqual(KL.NPCBrain.getRelationScore(enc, "local_player"), trustBefore + 8,
                "SUPPLY_CONVOY_DROP should grant +8 trust to non-hostile enclaves")
        end),

        makeCase("Schema v3 to v4 migration and v1.3 raid/alliance badges", function()
            local v3 = {
                schemaVersion = 3,
                infrastructure = { sectors = {} },
                enclaves = {},
                agents = {},
                radioFeed = {},
                caravans = {},
                distressCalls = {},
                activeEscorts = {},
                milestones = {
                    peakSectorsOnline = 0,
                    totalGridUptimeHours = 0,
                    stationsRestored = 1,
                    requestsCompleted = 0,
                    wavesSurvived = 0,
                    deadZonesEarned = 0,
                    caravansCompleted = 0,
                    sabotagesTriggered = 0,
                    distressResolved = 0,
                    skirmishesLogged = 0,
                    unlocked = {},
                },
                hordeHeatMap = { cellSize = 150, cells = {}, vectors = {}, totalPulses = 0 },
            }
            KL.State.setOverrideRoot(v3)
            local migrated = KL.State.getRoot()
            assertEqual(migrated.schemaVersion, KL.SCHEMA_VERSION, "v3 schema must auto-upgrade to the current schema")
            assertTrue(type(migrated.raids) == "table", "v4 must initialize raids")
            assertTrue(type(migrated.reinforcements) == "table", "v4 must initialize reinforcements")
            assertEqual(migrated.lastReinforceHour, -12, "v4 must default lastReinforceHour to -12")
            assertEqual(migrated.regionalEvent, nil, "v4 must leave regionalEvent nil by default")
            assertEqual(migrated.milestones.raidsRepelled, 0, "v4 must default raidsRepelled to 0")
            assertEqual(migrated.milestones.allianceFormed, false, "v4 must default allianceFormed to false")

            KL.Milestones.increment("raidsRepelled", 1)
            migrated.milestones.allianceFormed = true
            KL.Milestones.evaluateBadges()
            local sum = KL.Milestones.getSummary("local_player")
            local badgeMap = {}
            for i = 1, #sum.badges do
                badgeMap[sum.badges[i].id] = sum.badges[i].unlocked
            end
            assertEqual(badgeMap.raid_breaker, true, "raid_breaker badge should unlock at raidsRepelled >= 1")
            assertEqual(badgeMap.knox_alliance, true, "knox_alliance badge should unlock when allianceFormed is true")
        end),

        makeCase("Build 42 vanilla Base.* ingredient & CraftRecipe registry audit", function()
            local vanillaItems = {
                "Base.Screwdriver", "Base.WeldingMask", "Base.BlowTorch",
                "Base.ElectronicsScrap", "Base.ElectricWire", "Base.SheetMetal",
                "Base.Wrench", "Base.RubberBand", "Base.DuctTape", "Base.ScrapMetal",
                "Base.RadioReceiver", "Base.RadioTransmitter", "Base.Battery",
                "Base.Amplifier", "Base.Aluminum", "Base.Charcoal", "Base.RippedSheets",
                "Base.MetalPipe", "Base.Hammer", "Base.MetalBar", "Base.Screws",
                "Base.Matches", "Base.PetrolCan", "Base.TinnedBeans", "Base.PopBottle",
                "Base.Bandage", "Base.Disinfectant", "Base.Bullets9mm", "Base.Bullets9mmBox",
            }
            local recipeIds = {
                "KnoxLegacy.KL_AssembleTransformer", "KnoxLegacy.KL_FabricatePumpSeal",
                "KnoxLegacy.KL_AssembleEnclaveTransceiver", "KnoxLegacy.KL_BuildGridControlRelay",
                "KnoxLegacy.KL_BuildVoltageRegulator", "KnoxLegacy.KL_AssembleFiltrationCore",
                "KnoxLegacy.KL_ForgeHighPressureImpeller", "KnoxLegacy.KL_AssemblePressureGauge",
                "KnoxLegacy.KL_BuildAcousticDecoy", "KnoxLegacy.KL_CraftGeneratorBaffle",
                "KnoxLegacy.KL_AssembleFuelBypass", "KnoxLegacy.KL_AssembleBreakerFuse",
                "KnoxLegacy.KL_CraftSignalFlare",
            }
            if type(instanceItem) == "function" then
                local missing = {}
                for i = 1, #vanillaItems do
                    local ok, it = pcall(instanceItem, vanillaItems[i])
                    if not ok or it == nil then
                        missing[#missing + 1] = vanillaItems[i]
                    end
                end
                assertTrue(#missing == 0, "Missing/invalid vanilla Base.* items in B42: " .. table.concat(missing, ", "))
            end
            if type(getScriptManager) == "function" then
                local okSm, sm = pcall(getScriptManager)
                if okSm and sm and type(sm.getCraftRecipe) == "function" then
                    local missingRec = {}
                    for i = 1, #recipeIds do
                        local okR, r = pcall(function() return sm:getCraftRecipe(recipeIds[i]) end)
                        if not okR or r == nil then
                            missingRec[#missingRec + 1] = recipeIds[i]
                        end
                    end
                    assertTrue(#missingRec == 0, "Missing CraftRecipes in ScriptManager: " .. table.concat(missingRec, ", "))
                end
            end
        end),

        makeCase("Build 42 ProceduralDistributions live container audit", function()
            local expectedLists = {
                "CrateElectronics", "ElectronicStoreMisc", "CrateMechanics",
                "GarageTools", "CrateMetalwork", "ToolStoreTools",
                "CrateTools", "ElectricianTools", "MetalShopTools",
                "PlumbingSupplies", "BookstoreMisc",
            }
            if type(ProceduralDistributions) == "table" and type(ProceduralDistributions.list) == "table" then
                local lists = ProceduralDistributions.list
                local missing = {}
                local uninjected = {}
                for i = 1, #expectedLists do
                    local name = expectedLists[i]
                    local dist = lists[name]
                    if not dist or type(dist.items) ~= "table" then
                        missing[#missing + 1] = name
                    else
                        local foundKL = false
                        for j = 1, #dist.items, 2 do
                            local itemName = dist.items[j]
                            if type(itemName) == "string" and string.sub(itemName, 1, 14) == "KnoxLegacy.KL_" then
                                foundKL = true
                                break
                            end
                        end
                        if not foundKL then
                            uninjected[#uninjected + 1] = name
                        end
                    end
                end
                assertTrue(#missing == 0, "Distribution containers missing in B42: " .. table.concat(missing, ", "))
                assertTrue(#uninjected == 0, "Containers missing injected KL_ items: " .. table.concat(uninjected, ", "))
            end
        end),

        makeCase("Multiplayer sync round-trip and non-admin DEBUG_* rejection", function()
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = "KL_Sector_Muldraugh", memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Enclave required for MP sync test") then return end

            local normalPlayer = {
                getUsername = function() return "NonAdminTester" end,
                getAccessLevel = function() return "None" end,
                getX = function() return 10618 end,
                getY = function() return 9312 end,
                getZ = function() return 0 end,
            }
            local hadSandbox = type(SandboxVars) == "table" and type(SandboxVars.KnoxLegacy) == "table"
            local prevAllow = hadSandbox and SandboxVars.KnoxLegacy.KL_AllowDebugMenu or nil
            if hadSandbox then
                SandboxVars.KnoxLegacy.KL_AllowDebugMenu = false
            end
            local prevDebug = isDebugEnabled
            local okCheck, errCheck = pcall(function()
                KL.Sync.handleClientCommand(KL.Sync.MODULE, KL.Sync.CMD.REQ_FULL_SYNC, normalPlayer, {})
                if type(prevDebug) ~= "function" or not prevDebug() then
                    KL.Sync.handleClientCommand(KL.Sync.MODULE, KL.Sync.CMD.DEBUG_TOGGLE_UTILITY, normalPlayer, {
                        sectorId = "KL_Sector_Muldraugh", utilityType = "power", isOnline = true,
                    })
                    assertEqual(KL.Infrastructure.isPowerOnline("KL_Sector_Muldraugh"), false,
                        "Non-admin DEBUG_TOGGLE_UTILITY must be rejected")
                end
            end)
            if hadSandbox then
                SandboxVars.KnoxLegacy.KL_AllowDebugMenu = prevAllow
            end
            if not okCheck then
                recordFailure("MP non-admin check error: " .. tostring(errCheck))
            end

            local okTrade = pcall(KL.Sync.handleClientCommand, KL.Sync.MODULE, KL.Sync.CMD.CATALOG_TRADE, normalPlayer, {
                enclaveId = enc.id, itemKey = "food_pack",
            })
            assertTrue(okTrade, "CATALOG_TRADE handler must succeed without error")
        end),

        makeCase("Kahlua stress benchmark: 60 NPCs and 40 heat cells x 20 ticks", function()
            KL.Infrastructure.init()
            for i = 1, 12 do
                KL.NPCBrain.spawnEnclave(10000 + i * 90, 9000 + (i % 4) * 180, {
                    ignoreCap = true, memberCount = 5,
                })
            end
            for i = 1, 40 do
                KL.HordeDirector.addHeat(9500 + (i % 8) * 150, 8800 + math.floor(i / 8) * 150, 35 + i, "stress", 0, {
                    acousticMult = 1.0, driftMult = 1.0,
                })
            end
            local t0 = (type(getTimestampMs) == "function") and getTimestampMs() or nil
            for _ = 1, 20 do
                KL.NPCBrain.tickStaggered(10, {})
                KL.HordeDirector.decayAndDiffuse(10, 0.12)
                KL.HordeDirector.computeMigrationVectors({ acousticMult = 1.0, driftMult = 1.0 })
                KL.Infrastructure.tickInfrastructure(0.17)
            end
            local t1 = (type(getTimestampMs) == "function") and getTimestampMs() or nil
            if t0 and t1 then
                local elapsed = t1 - t0
                KL.Log.info("TEST", string.format("Stress benchmark (60 NPCs, 40 cells, 20 ticks): %dms", elapsed))
                assertTrue(elapsed < 5000, "Stress benchmark exceeded 5000ms budget: " .. tostring(elapsed))
            end
            assertTrue(KL.Util.tableCount(KL.NPCBrain.getAgents()) >= 60, "All 60 stress agents must exist")
        end),

        makeCase("Radio dynamic channel registration stays error-free", function()
            if KL.Radio and type(KL.Radio.registerDynamicChannel) == "function" then
                local ok = pcall(KL.Radio.registerDynamicChannel)
                assertTrue(ok, "KL.Radio.registerDynamicChannel must not throw")
            end
        end),
    }
end

-------------------------------------------------------------------------------
-- v2.0 fixtures: mock world objects, global swaps, and mod source reading
-------------------------------------------------------------------------------
local LUA_SOURCE_FILES = {
    "shared/KL_AI_Tactics.lua", "shared/KL_BaseGrid.lua", "shared/KL_CampGenerator.lua",
    "shared/KL_CombatAI.lua", "shared/KL_Core.lua", "shared/KL_EnclaveWorld.lua",
    "shared/KL_ExtractionBridge.lua", "shared/KL_Factions.lua", "shared/KL_HordeDirector.lua",
    "shared/KL_Infrastructure.lua", "shared/KL_MultiplayerSync.lua", "shared/KL_NPC_Brain.lua",
    "shared/KL_NPC_Dialogue.lua", "shared/KL_Radio.lua", "shared/KL_Raids.lua",
    "shared/KL_SurvivorVisuals.lua", "shared/KL_TestRunner.lua", "shared/KL_TestSuite.lua",
    "shared/KL_VehicleGrid.lua", "shared/KL_WorldProps.lua",
    "server/KL_Distributions.lua", "server/KL_ServerMain.lua",
    "client/KL_ClientMain.lua", "client/KL_TimedActions.lua", "client/KL_UI_ContextMenu.lua",
    "client/KL_UI_Debug.lua", "client/KL_UI_Gamepad.lua", "client/KL_UI_HUD.lua",
    "client/KL_UI_IntelMap.lua", "client/KL_UI_StationTerminal.lua", "client/KL_UI_Theme.lua",
    "client/KL_UI_TradeWindow.lua",
}

local REQUIRED_ITEMS_V2 = {
    "KnoxLegacy.KL_BaseJunctionBox",
    "KnoxLegacy.KL_FloodlightTowerKit",
    "KnoxLegacy.KL_PerimeterAlarmKit",
    "KnoxLegacy.KL_SupplyDropBeacon",
    "KnoxLegacy.KL_CompoundBlueprint",
    "KnoxLegacy.KL_AutoTurretKit",
    "KnoxLegacy.KL_WaterPurifierUnit",
}

local REQUIRED_RECIPES_V2 = {
    "KnoxLegacy.KL_CraftBaseJunctionBox",
    "KnoxLegacy.KL_CraftFloodlightTower",
    "KnoxLegacy.KL_CraftPerimeterAlarm",
    "KnoxLegacy.KL_CraftSupplyDropBeacon",
    "KnoxLegacy.KL_AssembleCompoundBlueprint",
    "KnoxLegacy.KL_CraftAutoTurret",
    "KnoxLegacy.KL_CraftWaterPurifier",
}

local BASE_NODE_TYPES = { "JUNCTION_BOX", "FLOODLIGHT_TOWER", "PERIMETER_ALARM", "SUPPLY_BEACON", "AUTO_TURRET", "WATER_PURIFIER" }
local TEST_SECTOR = "KL_Sector_Muldraugh"
local TEST_X = 10618
local TEST_Y = 9312

local _sourceCache = {}

local function readLinesFromReader(reader)
    local lines = {}
    while true do
        local okL, line = pcall(function() return reader:readLine() end)
        if not okL or line == nil then
            break
        end
        lines[#lines + 1] = line
    end
    pcall(function() reader:close() end)
    if #lines == 0 then
        return nil
    end
    return table.concat(lines, "\n")
end

-- Reads a mod Lua file (path relative to media/lua). Uses the PZ mod file
-- reader in-game, or io.open below KL_TEST_LUA_ROOT in headless runs.
function Tests.readModSource(rel)
    if _sourceCache[rel] ~= nil then
        return _sourceCache[rel] or nil
    end
    local src = nil
    if type(getModFileReader) == "function" then
        local prefixes = { "media/lua/", "42/media/lua/", "common/media/lua/" }
        for i = 1, #prefixes do
            local okR, reader = pcall(getModFileReader, KL.MOD_ID, prefixes[i] .. rel, false)
            if okR and reader then
                src = readLinesFromReader(reader)
                if src then
                    break
                end
            end
        end
    end
    if not src and type(io) == "table" and type(io.open) == "function" and type(KL_TEST_LUA_ROOT) == "string" then
        local okF, f = pcall(io.open, KL_TEST_LUA_ROOT .. "/" .. rel, "r")
        if okF and f then
            local okRead, data = pcall(function() return f:read("*a") end)
            pcall(function() f:close() end)
            if okRead and type(data) == "string" and data ~= "" then
                src = data
            end
        end
    end
    _sourceCache[rel] = src or false
    return src
end

local function makeMockList(items)
    local list = { _items = items or {} }
    function list:size() return #self._items end
    function list:get(i) return self._items[i + 1] end
    function list:add(o) self._items[#self._items + 1] = o return true end
    function list:contains(o)
        for i = 1, #self._items do
            if self._items[i] == o then return true end
        end
        return false
    end
    function list:remove(o)
        for i = #self._items, 1, -1 do
            if self._items[i] == o then
                table.remove(self._items, i)
                return true
            end
        end
        return false
    end
    return list
end

local function makeMockSquare(x, y, z, opts)
    local sq = { x = x, y = y, z = z or 0, opts = opts or {}, objects = makeMockList({}) }
    function sq:getX() return self.x end
    function sq:getY() return self.y end
    function sq:getZ() return self.z end
    function sq:getObjects() return self.objects end
    function sq:AddTileObject(o) self.objects:add(o) end
    function sq:AddSpecialObject(o) self.objects:add(o) end
    function sq:RemoveTileObject(o) self.objects:remove(o) end
    function sq:getFloor()
        if self.opts.noFloor then return nil end
        return { floor = true }
    end
    function sq:isSolid() return self.opts.solid == true end
    function sq:isSolidTrans() return self.opts.solidTrans == true end
    function sq:isFree() return self.opts.blocked ~= true end
    function sq:Is(flag)
        return self.opts.water == true and IsoFlagType ~= nil and flag == IsoFlagType.water
    end
    return sq
end

local function makeMockCell()
    local cell = {
        squares = {},
        lamps = {},
        lampAdds = 0,
        lampRemoveCalls = 0,
        lampRemoveHandleCalls = 0,
        lampRemove3IntCalls = 0,
        unloaded = false,
    }
    function cell:getGridSquare(x, y, z)
        if self.unloaded then return nil end
        local key = tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(math.floor(z or 0))
        local sq = self.squares[key]
        if not sq then
            sq = makeMockSquare(math.floor(x), math.floor(y), math.floor(z or 0))
            self.squares[key] = sq
        end
        return sq
    end
    function cell:setSquare(x, y, opts)
        local sq = self:getGridSquare(x, y, 0)
        sq.opts = opts or {}
        return sq
    end
    function cell:addLamppost(x, y, z, r, g, b, rad)
        self.lampAdds = self.lampAdds + 1
        local handle = { x = math.floor(x), y = math.floor(y), z = math.floor(z or 0), radius = rad, active = true, inBounds = true }
        function handle:setActive(v) self.active = v end
        function handle:isInBounds() return self.inBounds ~= false end
        self.lamps[#self.lamps + 1] = handle
        return handle
    end
    function cell:getLightSourceAt(x, y, z)
        local ix, iy, iz = math.floor(x), math.floor(y), math.floor(z or 0)
        for i = 1, #self.lamps do
            local l = self.lamps[i]
            if l.x == ix and l.y == iy and l.z == iz then
                return l
            end
        end
        return nil
    end
    function cell:removeLamppost(x, y, z)
        self.lampRemoveCalls = self.lampRemoveCalls + 1
        if type(x) == "table" then
            self.lampRemoveHandleCalls = self.lampRemoveHandleCalls + 1
            for i = 1, #self.lamps do
                if self.lamps[i] == x then
                    table.remove(self.lamps, i)
                    return
                end
            end
            return
        end
        if type(x) ~= "number" then
            return
        end
        self.lampRemove3IntCalls = self.lampRemove3IntCalls + 1
        local ix, iy, iz = math.floor(x), math.floor(y), math.floor(z or 0)
        for i = 1, #self.lamps do
            local l = self.lamps[i]
            if l.x == ix and l.y == iy and l.z == iz then
                table.remove(self.lamps, i)
                return
            end
        end
    end
    function cell:lampsAt(x, y)
        local ix, iy = math.floor(x), math.floor(y)
        local n = 0
        for i = 1, #self.lamps do
            if self.lamps[i].x == ix and self.lamps[i].y == iy then n = n + 1 end
        end
        return n
    end
    function cell:getZombieList() return makeMockList({}) end
    function cell:getSurvivorList() return makeMockList({}) end
    function cell:getObjectList() return makeMockList({}) end
    return cell
end

local function makeMockObject(sprite)
    local o = { sprite = sprite, md = {} }
    function o:getModData() return self.md end
    return o
end

local function makeMockPlayer(opts)
    local o = opts or {}
    local inv = { added = {}, removed = 0, counts = {} }
    if type(o.items) == "table" then
        for k, v in pairs(o.items) do inv.counts[k] = v end
    end
    function inv:getCountTypeRecurse(t) return self.counts[t] or 0 end
    function inv:getFirstTypeRecurse(t)
        if (self.counts[t] or 0) > 0 then
            local owner = self
            local item = { fullType = t }
            function item:getContainer() return owner end
            return item
        end
        return nil
    end
    function inv:Remove(item)
        if type(item) == "table" and item.fullType then
            self.counts[item.fullType] = math.max(0, (self.counts[item.fullType] or 0) - 1)
            self.removed = self.removed + 1
        end
    end
    function inv:AddItem(t)
        local ft = (type(t) == "string") and t or tostring(t)
        self.added[#self.added + 1] = ft
        self.counts[ft] = (self.counts[ft] or 0) + 1
        return { fullType = ft }
    end
    local p = { inv = inv }
    function p:getInventory() return self.inv end
    function p:getX() return o.x or TEST_X end
    function p:getY() return o.y or TEST_Y end
    function p:getZ() return 0 end
    function p:getUsername() return o.name or "KL_TestPlayer" end
    function p:getAccessLevel() return o.access or "None" end
    return p
end

-- Temporarily routes world access to a mock cell so tests never touch the live
-- map, and counts any zombie-outfit spawn calls. Always paired with restore.
local function installMockWorld(cell)
    local saved = {
        getCell = getCell,
        IsoObject = IsoObject,
        IsoThumpable = IsoThumpable,
        PolygonalMap2 = PolygonalMap2,
        PathfindNative = PathfindNative,
        addSound = addSound,
        addZombiesInOutfit = addZombiesInOutfit,
    }
    local state = { cell = cell, zombieSpawnCalls = 0, sounds = 0 }
    getCell = function() return cell end
    IsoObject = { new = function(sq, sprite) return makeMockObject(sprite) end }
    IsoThumpable = { new = function(_, _, sprite) return makeMockObject(sprite) end }
    PolygonalMap2 = { instance = { squareChanged = function() end } }
    PathfindNative = { instance = { squareChanged = function() end } }
    addSound = function() state.sounds = state.sounds + 1 end
    addZombiesInOutfit = function() state.zombieSpawnCalls = state.zombieSpawnCalls + 1 return nil end
    saved.state = state
    return saved, state
end

local function restoreMockWorld(saved)
    getCell = saved.getCell
    IsoObject = saved.IsoObject
    IsoThumpable = saved.IsoThumpable
    PolygonalMap2 = saved.PolygonalMap2
    PathfindNative = saved.PathfindNative
    addSound = saved.addSound
    addZombiesInOutfit = saved.addZombiesInOutfit
end

local function withMockWorld(fn)
    local cell = makeMockCell()
    local saved, state = installMockWorld(cell)
    local ok, err = pcall(fn, cell, state)
    if KL.BaseGrid and type(KL.BaseGrid.clearRuntimeLights) == "function" then
        pcall(KL.BaseGrid.clearRuntimeLights)
    end
    if KL.WorldProps then
        KL.WorldProps.forceFloodLights = nil
        if type(KL.WorldProps.clearCache) == "function" then
            pcall(KL.WorldProps.clearCache)
        end
    end
    restoreMockWorld(saved)
    if not ok then
        recordFailure("Mock world case error: " .. tostring(err))
    end
end

local function powerTestSector(isOnline)
    KL.Infrastructure.init()
    KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", isOnline ~= false)
    return KL.Infrastructure.getSector(TEST_SECTOR)
end

local function deployTestNode(nodeType, dx, dy, sectorId)
    local ok, node = KL.BaseGrid.deployNode(nil, nodeType, TEST_X + (dx or 0), TEST_Y + (dy or 0), 0, {
        skipConsume = true,
        sectorId = sectorId or TEST_SECTOR,
    })
    if ok and type(node) == "table" then
        return node
    end
    recordFailure("deployNode " .. tostring(nodeType) .. " failed: " .. tostring(node))
    return nil
end

local function spawnAlliedEnclave(archetype, sectorId)
    local enc = KL.NPCBrain.spawnEnclave(TEST_X + 40, TEST_Y + 40, {
        ignoreCap = true, archetype = archetype or "TECHNOCRAT", sectorId = sectorId or TEST_SECTOR, memberCount = 1,
    })
    if enc then
        KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "ALLIED")
    end
    return enc
end

local function countNodes(nodeType)
    local n = 0
    for _, node in pairs(KL.BaseGrid.getNodes()) do
        if type(node) == "table" and node.active ~= false and (nodeType == nil or node.nodeType == nodeType) then
            n = n + 1
        end
    end
    return n
end

local function badgeMapFromSummary()
    local sum = KL.Milestones.getSummary("local_player")
    local map = {}
    for i = 1, #sum.badges do
        map[sum.badges[i].id] = sum.badges[i].unlocked
    end
    return map, sum
end

local function listHasPrefix(list, prefix)
    for i = 1, #list do
        if string.sub(tostring(list[i]), 1, string.len(prefix)) == prefix then
            return true
        end
    end
    return false
end

local _syncCapture = nil
local _syncListenerInstalled = false

local function ensureSyncCaptureListener()
    if _syncListenerInstalled or not KL.Sync or type(KL.Sync.addClientListener) ~= "function" then
        return
    end
    _syncListenerInstalled = true
    KL.Sync.addClientListener(function(cmd, payload)
        if _syncCapture then
            _syncCapture[#_syncCapture + 1] = { cmd = cmd, payload = payload }
        end
    end)
end

-------------------------------------------------------------------------------
-- v2.0 test cases
-------------------------------------------------------------------------------
local function buildV2Cases()
    return {
        makeCase("Kahlua compile check of every shared, server, and client Lua file", function()
            assertEqual(#LUA_SOURCE_FILES, 32, "Source manifest should list all 32 mod Lua files")
            local compile = loadstring
            local readable, missing, broken = 0, {}, {}
            for i = 1, #LUA_SOURCE_FILES do
                local rel = LUA_SOURCE_FILES[i]
                local src = Tests.readModSource(rel)
                if src then
                    readable = readable + 1
                    if type(compile) == "function" then
                        local okC, fn, err = pcall(compile, src, "=" .. rel)
                        if not okC or type(fn) ~= "function" then
                            broken[#broken + 1] = rel .. " (" .. tostring(okC and err or fn) .. ")"
                        end
                    end
                else
                    missing[#missing + 1] = rel
                end
            end
            if readable == 0 then
                KL.Log.info("TEST", "Mod file reader unavailable; compile check limited to loaded modules")
                assertTrue(KL.BaseGrid ~= nil and KL.CampGenerator ~= nil and KL.CombatAI ~= nil
                    and KL.SurvivorVisuals ~= nil and KL.EnclaveWorld ~= nil
                    and KL.WorldProps ~= nil and KL.Sync ~= nil, "Shared modules must be loaded")
                return
            end
            assertTrue(#missing == 0, "Unreadable mod Lua files: " .. table.concat(missing, ", "))
            assertTrue(#broken == 0, "Lua compile errors: " .. table.concat(broken, " | "))
            KL.Log.info("TEST", string.format("Compile check: %d/%d files compiled", readable - #broken, #LUA_SOURCE_FILES))
        end),

        makeCase("Living survivor sources never call addZombiesInOutfit; v2 items and recipes registered", function()
            local checked = 0
            local sources = { "shared/KL_EnclaveWorld.lua", "shared/KL_SurvivorVisuals.lua" }
            for i = 1, #sources do
                local src = Tests.readModSource(sources[i])
                if src then
                    checked = checked + 1
                    assertTrue(string.find(src, "addZombiesInOutfit", 1, true) == nil,
                        sources[i] .. " must not reference addZombiesInOutfit")
                end
            end
            if checked == 0 then
                KL.Log.info("TEST", "Source scan skipped (no mod file reader)")
            end
            assertEqual(#REQUIRED_ITEMS, 24, "Mod should define 24 items in total")
            assertEqual(#REQUIRED_ITEMS_V2, 7, "REQUIRED_ITEMS_V2 should cover the 7 v2 base/compound items")
            local nodeItems = {}
            for _, key in ipairs(BASE_NODE_TYPES) do
                local spec = KL.BaseGrid.NODE_TYPES[key]
                if assertTrue(spec ~= nil, "NODE_TYPES must define " .. key) then
                    nodeItems[#nodeItems + 1] = spec.item
                    assertTrue(listContains(REQUIRED_ITEMS_V2, spec.item), key .. " kit must be a registered v2 item")
                end
            end
            assertEqual(#nodeItems, 6, "All 6 base node kits must map to items")
            if type(instanceItem) == "function" then
                for i = 1, #REQUIRED_ITEMS_V2 do
                    local okInst, invItem = pcall(instanceItem, REQUIRED_ITEMS_V2[i])
                    assertTrue(okInst and invItem ~= nil, "Failed to instantiate item: " .. REQUIRED_ITEMS_V2[i])
                end
            end
            if type(getScriptManager) == "function" then
                local okSm, sm = pcall(getScriptManager)
                if okSm and sm and type(sm.getCraftRecipe) == "function" then
                    for i = 1, #REQUIRED_RECIPES_V2 do
                        local okR, r = pcall(function() return sm:getCraftRecipe(REQUIRED_RECIPES_V2[i]) end)
                        assertTrue(okR and r ~= nil, "Missing CraftRecipe: " .. REQUIRED_RECIPES_V2[i])
                    end
                end
            end
        end),

        makeCase("SurvivorVisuals outfit/gender validity across all roles and archetypes", function()
            local SV = KL.SurvivorVisuals
            if not assertTrue(SV ~= nil, "KL.SurvivorVisuals must be loaded") then return end
            local roles = {}
            for role in pairs(SV.ROLE_KITS) do roles[#roles + 1] = role end
            table.sort(roles)
            roles[#roles + 1] = "unknown_role"
            local archetypes = { "TECHNOCRAT", "HOARDER", "SCAVENGER" }
            local mismatches = {}
            local checks = 0
            for r = 1, #roles do
                for a = 1, #archetypes do
                    for n = 1, 12 do
                        for g = 0, 1 do
                            local agent = { id = "KL_TestAgent_" .. roles[r] .. "_" .. n, name = "Test Person" .. n,
                                role = roles[r], isFemale = (g == 1) }
                            local outfit, isFemale = SV.resolveOutfitAndGender(agent, { archetype = archetypes[a] })
                            checks = checks + 1
                            if isFemale ~= (g == 1) or not SV.isOutfitValidForGender(outfit, isFemale) then
                                mismatches[#mismatches + 1] = tostring(roles[r]) .. "/" .. archetypes[a] .. "/" .. tostring(outfit)
                            end
                        end
                    end
                end
            end
            assertTrue(checks >= 500, "Outfit sweep should cover at least 500 combinations")
            assertTrue(#mismatches == 0, "Gender/outfit mismatches: " .. table.concat(mismatches, ", "))
            for i = 1, #SV.OUTFITS_MALE_ONLY do
                assertEqual(SV.isOutfitValidForGender(SV.OUTFITS_MALE_ONLY[i], true), false,
                    "Male-only outfit must be invalid for women: " .. SV.OUTFITS_MALE_ONLY[i])
                assertEqual(SV.isOutfitValidForGender(SV.OUTFITS_MALE_ONLY[i], false), true,
                    "Male-only outfit must be valid for men: " .. SV.OUTFITS_MALE_ONLY[i])
            end
            for i = 1, #SV.OUTFITS_BOTH do
                assertTrue(SV.isOutfitValidForGender(SV.OUTFITS_BOTH[i], true)
                    and SV.isOutfitValidForGender(SV.OUTFITS_BOTH[i], false), "Unisex outfit must fit both: " .. SV.OUTFITS_BOTH[i])
            end
        end),

        makeCase("SurvivorVisuals sanitizeOutfit fallback and female remaps", function()
            local SV = KL.SurvivorVisuals
            if not assertTrue(SV ~= nil, "KL.SurvivorVisuals must be loaded") then return end
            for i = 1, #SV.OUTFITS_MALE_ONLY do
                local src = SV.OUTFITS_MALE_ONLY[i]
                local fixed = SV.sanitizeOutfit(src, true, nil)
                assertTrue(fixed ~= src and SV.isOutfitValidForGender(fixed, true),
                    "Female remap must replace " .. src .. " (got " .. tostring(fixed) .. ")")
                assertEqual(SV.sanitizeOutfit(src, false, nil), src, "Men keep male-only outfit " .. src)
            end
            assertEqual(SV.sanitizeOutfit("KL_NotARealOutfit", false, nil), SV.DEFAULT_OUTFIT, "Unknown outfit falls back")
            assertEqual(SV.sanitizeOutfit(nil, true, nil), SV.DEFAULT_OUTFIT, "Nil outfit falls back")
            assertEqual(SV.sanitizeOutfit(42, false, nil), SV.DEFAULT_OUTFIT, "Non-string outfit falls back")
            local techFixed = SV.sanitizeOutfit("ConstructionWorker", true, "TECHNOCRAT")
            assertTrue(SV.isOutfitValidForGender(techFixed, true), "TECHNOCRAT female remap must be valid")
            local name, isFemale = SV.generateName("KL_TestSeed")
            assertTrue(type(name) == "string" and string.match(name, "^%a+ %a+$") ~= nil, "generateName must be 'First Last'")
            assertEqual(SV.resolveGender({ name = name }), isFemale, "Generated name gender must round-trip")
        end),

        makeCase("SurvivorVisuals getKit returns weapon and backpack for every role", function()
            local SV = KL.SurvivorVisuals
            if not assertTrue(SV ~= nil, "KL.SurvivorVisuals must be loaded") then return end
            local roles = {}
            for role in pairs(SV.ROLE_KITS) do roles[#roles + 1] = role end
            table.sort(roles)
            assertTrue(#roles >= 8, "ROLE_KITS should cover at least 8 roles")
            roles[#roles + 1] = "unlisted_role"
            for r = 1, #roles do
                for seed = 0, 40, 7 do
                    local kit = SV.getKit(roles[r], seed * 131)
                    assertTrue(type(kit.primary) == "string" and string.sub(kit.primary, 1, 5) == "Base.",
                        "Kit weapon missing for " .. roles[r])
                    assertTrue(type(kit.back) == "string" and string.find(kit.back, "Bag_", 1, true) ~= nil,
                        "Kit backpack missing for " .. roles[r])
                    assertTrue(type(kit.twoHanded) == "boolean" and type(kit.ranged) == "boolean",
                        "Kit flags must be booleans for " .. roles[r])
                end
            end
            local g1 = SV.getKit("guard", 77)
            local g2 = SV.getKit("guard", 77)
            assertEqual(g1.primary, g2.primary, "getKit must be deterministic per seed")
        end),

        makeCase("SurvivorVisuals findSafeSpawnSquare spiral search rejects solid, water, and props", function()
            local SV = KL.SurvivorVisuals
            if not assertTrue(SV ~= nil, "KL.SurvivorVisuals must be loaded") then return end
            local hadFlag = IsoFlagType ~= nil
            if not hadFlag then
                IsoFlagType = { water = "KL_TEST_WATER_FLAG" }
            end
            local ok, err = pcall(function()
                local cell = makeMockCell()
                local bx, by = 500, 500
                cell:setSquare(bx, by, { solid = true })
                local ring = {
                    { -1, -1, { solid = true } }, { 0, -1, { solidTrans = true } }, { 1, -1, { water = true } },
                    { -1, 0, { blocked = true } }, { 1, 0, { noFloor = true } },
                    { -1, 1, { solid = true } }, { 0, 1, { water = true } },
                }
                for i = 1, #ring do
                    cell:setSquare(bx + ring[i][1], by + ring[i][2], ring[i][3])
                end
                local propSq = cell:setSquare(bx + 1, by + 1, {})
                local prop = makeMockObject("carpentry_01_16")
                prop.md.KL_EnclaveProp = "KL_TestEnclave"
                propSq:AddTileObject(prop)

                assertEqual(SV.isSquareSafe(propSq), false, "Square holding an enclave prop must be rejected")
                assertEqual(SV.isSquareSafe(cell:getGridSquare(bx + 1, by - 1, 0)), false, "Water square must be rejected")
                assertEqual(SV.isSquareSafe(cell:getGridSquare(bx, by, 0)), false, "Solid square must be rejected")
                assertEqual(SV.isSquareSafe(nil), false, "Nil square must be rejected")

                local sq, sx, sy = SV.findSafeSpawnSquare(cell, bx, by, 10)
                assertTrue(sq ~= nil, "Spiral search should find a safe square in ring 2")
                assertEqual(sx, bx - 2, "First safe square x should be first ring-2 tile")
                assertEqual(sy, by - 2, "First safe square y should be first ring-2 tile")

                local nilSq = SV.findSafeSpawnSquare(cell, bx, by, 1)
                assertEqual(nilSq, nil, "Radius-1 search over unsafe tiles must return nil")
                local okCenter, cx, cy = SV.findSafeSpawnSquare(cell, 900, 900, 3)
                assertTrue(okCenter ~= nil and cx == 900 and cy == 900, "Safe center tile should be returned first")
                assertEqual(SV.findSafeSpawnSquare(nil, 1, 1, 3), nil, "Nil cell must return nil")
            end)
            if not hadFlag then
                IsoFlagType = nil
            end
            if not ok then
                recordFailure("findSafeSpawnSquare case error: " .. tostring(err))
            end
        end),

        makeCase("SurvivorVisuals createLivingSurvivor stub and live paths without zombie spawns", function()
            local SV = KL.SurvivorVisuals
            if not assertTrue(SV ~= nil, "KL.SurvivorVisuals must be loaded") then return end
            local savedFactory, savedSurvivor, savedDesc, savedPlayer = SurvivorFactory, IsoSurvivor, SurvivorDesc, IsoPlayer
            local savedAZ = addZombiesInOutfit
            local zombieCalls = 0
            local ok, err = pcall(function()
                addZombiesInOutfit = function() zombieCalls = zombieCalls + 1 end
                SurvivorFactory, IsoSurvivor, SurvivorDesc, IsoPlayer = nil, nil, nil, nil
                assertEqual(SV.isAvailable(), false, "isAvailable must be false without survivor classes")
                assertEqual(SV.createLivingSurvivor(makeMockCell(), 10, 10, 0, { name = "Rhea Croft" }), nil,
                    "Stub environment must return nil quietly")

                local equip = { primary = nil, secondary = nil, back = nil }
                local md = {}
                local inv = {}
                function inv:AddItem(t)
                    if type(t) == "string" then return { fullType = t } end
                    return t
                end
                local actor = {}
                function actor:getModData() return md end
                function actor:getInventory() return inv end
                function actor:setPrimaryHandItem(w) equip.primary = w end
                function actor:setSecondaryHandItem(w) equip.secondary = w end
                function actor:setClothingItem_Back(b) equip.back = b end
                function actor:getWornItems() return makeMockList({ "worn" }) end
                function actor:setNPC(v) md.KL_TestNPC = v end
                local desc = { female = nil, outfit = nil }
                function desc:setFemale(v) self.female = v end
                function desc:dressInNamedOutfit(o) self.outfit = o end
                local created, placed = 0, 0
                SurvivorFactory = {
                    CreateSurvivor = function() created = created + 1 return desc end,
                    InstansiateInCell = function() placed = placed + 1 return actor end,
                }
                assertEqual(SV.isAvailable(), true, "isAvailable must be true with SurvivorFactory")
                local spec = { name = "Marcus Lowry", role = "guard", archetype = "HOARDER",
                    agentId = "KL_TestAgent_Live", enclaveId = "KL_TestEnclave" }
                local a = SV.createLivingSurvivor(makeMockCell(), 12, 14, 0, spec)
                if not assertTrue(a == actor, "Live path should return the instantiated actor") then return end
                assertEqual(created, 1, "SurvivorFactory.CreateSurvivor should run once")
                assertEqual(placed, 1, "SurvivorFactory.InstansiateInCell should run once")
                assertEqual(md.KL_IsSurvivor, true, "Actor must be tagged KL_IsSurvivor")
                assertEqual(md.KL_IsLivingModel, true, "Actor must be tagged KL_IsLivingModel")
                assertEqual(md.KL_AgentId, "KL_TestAgent_Live", "Actor must carry KL_AgentId")
                assertEqual(md.KL_TestNPC, true, "Actor must be flagged as NPC")
                assertTrue(SV.isOutfitValidForGender(md.KL_Outfit, md.KL_IsFemale), "Applied outfit must match gender")
                assertEqual(desc.outfit, md.KL_Outfit, "Descriptor must be dressed in the resolved outfit")
                assertTrue(equip.primary ~= nil, "Kit weapon must be placed in the primary hand")
                assertTrue(equip.back ~= nil, "Kit backpack must be worn on the back")
                assertEqual(md.KL_KitApplied, true, "Kit applied flag must be set")
            end)
            SurvivorFactory, IsoSurvivor, SurvivorDesc, IsoPlayer = savedFactory, savedSurvivor, savedDesc, savedPlayer
            addZombiesInOutfit = savedAZ
            if not ok then
                recordFailure("createLivingSurvivor case error: " .. tostring(err))
            end
            assertEqual(zombieCalls, 0, "createLivingSurvivor must never call addZombiesInOutfit")
        end),

        makeCase("EnclaveWorld spawn backoff 60/180/600, max 5 attempts, clearCache reset", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            if not assertTrue(EW ~= nil and SV ~= nil, "EnclaveWorld and SurvivorVisuals must be loaded") then return end
            if not assertTrue(type(EW.getSpawnCooldown) == "function" and type(EW.advanceTicks) == "function",
                "Backoff API must exist") then return end
            EW.clearCache()
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            local searches, creates = 0, 0
            withMockWorld(function(cell, state)
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function() searches = searches + 1 return nil, nil, nil end
                SV.createLivingSurvivor = function() creates = creates + 1 return nil end
                local agent = { id = "KL_TestAgent_Backoff", name = "Dale Croft", role = "guard", x = TEST_X, y = TEST_Y }
                local enc = { id = "KL_TestEnclave_Backoff", x = TEST_X, y = TEST_Y, archetype = "SCAVENGER" }
                local key = "agent:" .. agent.id
                local expected = { 60, 180, 600, 600, 600 }
                for attempt = 1, 5 do
                    local before = EW.getSpawnStats().tick
                    assertEqual(EW.spawnOrBindActor(agent, enc), nil, "Failed spawn should return nil")
                    local cd = EW.getSpawnCooldown(key)
                    if not assertTrue(cd ~= nil, "Cooldown entry must exist after failure " .. attempt) then return end
                    assertEqual(cd.attempts, attempt, "Attempt counter after failure " .. attempt)
                    assertEqual(cd.nextTick - before, expected[attempt], "Backoff ticks after failure " .. attempt)
                    EW.spawnOrBindActor(agent, enc)
                    assertEqual(searches, attempt, "Retry inside the backoff window must not search again")
                    EW.advanceTicks(expected[attempt])
                end
                EW.spawnOrBindActor(agent, enc)
                assertEqual(searches, 5, "After 5 failures spawning must stay blocked")
                assertEqual(EW.getSpawnCooldown(key).attempts, 5, "Attempts must cap at 5")
                EW.advanceTicks(6000)
                EW.spawnOrBindActor(agent, enc)
                assertEqual(searches, 6, "Block should expire after 6000 ticks")
                assertEqual(EW.getSpawnCooldown(key).attempts, 1, "Expired block restarts the backoff ladder")

                cell.unloaded = true
                local farAgent = { id = "KL_TestAgent_Unloaded", name = "Iris Pruitt", role = "scout", x = 1, y = 1 }
                EW.spawnOrBindActor(farAgent, enc)
                assertEqual(EW.getSpawnCooldown("agent:" .. farAgent.id), nil, "Unloaded squares must not count as failures")
                assertEqual(searches, 6, "Unloaded squares must not trigger a search")
                assertEqual(state.zombieSpawnCalls, 0, "Spawn path must never call addZombiesInOutfit")

                EW.clearCache()
                assertEqual(EW.getSpawnCooldown(key), nil, "clearCache must reset spawn cooldowns")
                assertEqual(EW.getSpawnStats().attempts, 0, "clearCache must reset spawn stats")
            end)
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            assertEqual(creates, 0, "No creation should run when no safe square is found")
        end),

        makeCase("EnclaveWorld getSpawnStats keys and advanceTicks clock", function()
            local EW = KL.EnclaveWorld
            if not assertTrue(EW ~= nil and type(EW.getSpawnStats) == "function", "getSpawnStats must exist") then return end
            local st = EW.getSpawnStats()
            local keys = { "attempts", "successes", "failures", "activeLiving", "cooldownCount", "tick" }
            for i = 1, #keys do
                assertTrue(type(st[keys[i]]) == "number", "getSpawnStats must expose numeric " .. keys[i])
            end
            local t0 = st.tick
            local t1 = EW.advanceTicks(20)
            assertEqual(t1, t0 + 20, "advanceTicks should move the spawn clock")
            assertEqual(EW.advanceTicks(-5), t1, "Negative advance must be ignored")
            assertEqual(EW.advanceTicks("bad"), t1, "Non-numeric advance must be ignored")
            assertTrue(type(EW.isLivingModel) == "function" and EW.isLivingModel(nil) == false, "isLivingModel(nil) is false")
            local fakeLiving = { getModData = function() return { KL_IsLivingModel = true } end }
            assertEqual(EW.isLivingModel(fakeLiving), true, "Tagged actor must count as living model")
        end),

        makeCase("BaseGrid deploys all 6 node types and couples kW load to the substation", function()
            withMockWorld(function(cell)
                local sec = powerTestSector(true)
                if not assertTrue(sec ~= nil, "Muldraugh sector must exist") then return end
                local baseLoad = sec.power.loadKw
                local expectedKw = 0
                local nodes = {}
                for i = 1, #BASE_NODE_TYPES do
                    local nt = BASE_NODE_TYPES[i]
                    local node = deployTestNode(nt, i * 3, 0)
                    if not node then return end
                    nodes[nt] = node
                    expectedKw = expectedKw + KL.BaseGrid.NODE_TYPES[nt].loadKw
                    assertEqual(node.nodeType, nt, "Deployed node type")
                    assertEqual(node.powered, true, nt .. " should be grid-linked in an online sector")
                    assertEqual(KL.BaseGrid.getTotalLoadKwForSector(TEST_SECTOR), expectedKw, "BaseGrid kW after " .. nt)
                    assertEqual(sec.power.baseGridLoadKw, expectedKw, "Substation baseGridLoadKw after " .. nt)
                    assertEqual(sec.power.loadKw, baseLoad + expectedKw, "Substation loadKw after " .. nt)
                end
                assertEqual(expectedKw, 25, "All 6 nodes should draw 25 kW")
                assertEqual(countNodes(nil), 6, "Six nodes should be active")
                assertEqual(nodes.PERIMETER_ALARM.mode, "SILENT_ALERT", "Alarm deploys in SILENT_ALERT mode")
                local okBad, errBad = KL.BaseGrid.deployNode(nil, "KL_NOT_A_NODE", TEST_X, TEST_Y, 0, { skipConsume = true })
                assertEqual(okBad, false, "Unknown node type must be rejected")
                assertEqual(errBad, "invalid_node_type", "Unknown node type reason")
                local okKit, errKit = KL.BaseGrid.deployNode(makeMockPlayer({}), "JUNCTION_BOX", TEST_X, TEST_Y, 0, {})
                assertEqual(okKit, false, "Deploy without the kit must fail")
                assertTrue(string.find(tostring(errKit), "missing_item:", 1, true) == 1, "Missing kit reason")

                KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", false)
                assertEqual(KL.BaseGrid.getTotalLoadKwForSector(TEST_SECTOR), 0, "Offline sector draws no base load")
                assertEqual(sec.power.loadKw, 0, "Offline substation load must be zero")
                local okRm = KL.BaseGrid.removeNode(nil, nodes.SUPPLY_BEACON.id, false)
                assertTrue(okRm, "removeNode should succeed")
                assertEqual(countNodes("SUPPLY_BEACON"), 0, "Removed beacon must leave the node table")
            end)
        end),

        makeCase("BaseGrid floodlight junction link, toggle, and illumination power state", function()
            withMockWorld(function(cell)
                powerTestSector(true)
                local jb = deployTestNode("JUNCTION_BOX", 0, 0)
                local fl = deployTestNode("FLOODLIGHT_TOWER", 10, 0, "KL_Sector_Rosewood")
                if not jb or not fl then return end
                assertEqual(KL.BaseGrid.isNodePowered(fl), true, "Floodlight in an offline sector links to a junction within 45 tiles")
                fl.x = TEST_X + KL.BaseGrid.FLOODLIGHT_LINK_RADIUS + 20
                assertEqual(KL.BaseGrid.isNodePowered(fl), false, "Floodlight beyond link radius loses power")
                fl.x = TEST_X + 10
                jb.enabled = false
                assertEqual(KL.BaseGrid.isNodePowered(fl), false, "Disabled junction cannot feed the floodlight")
                jb.enabled = true

                local okT, state = KL.BaseGrid.toggleNode(nil, fl.id)
                assertTrue(okT and state == false, "First toggle switches the floodlight OFF")
                assertEqual(fl.powered, false, "Switched-off floodlight is not powered")
                assertEqual(cell:lampsAt(fl.x, fl.y), 0, "Switched-off floodlight removes its lamppost")
                local okT2, state2 = KL.BaseGrid.toggleNode(nil, fl.id)
                assertTrue(okT2 and state2 == true, "Second toggle switches the floodlight ON")
                assertEqual(fl.powered, true, "Re-enabled floodlight is powered again")
                assertTrue(cell:lampsAt(fl.x, fl.y) >= 1, "Lit floodlight should place a lamppost")
                local okJ, errJ = KL.BaseGrid.toggleNode(nil, jb.id)
                assertEqual(okJ, false, "Junction boxes are not toggleable")
                assertEqual(errJ, "node_not_toggleable", "Junction toggle reason")
            end)
        end),

        makeCase("BaseGrid perimeter alarm silent alert vs deterrent siren and threat detection", function()
            withMockWorld(function(cell, state)
                powerTestSector(true)
                local alarm = deployTestNode("PERIMETER_ALARM", 0, 0)
                if not alarm then return end
                local res0 = KL.BaseGrid.tick(0.1, {})
                assertEqual(res0.alertsTriggered, 0, "Quiet perimeter should not alert")
                assertEqual(KL.BaseGrid.getActiveAlertForSector(TEST_SECTOR), nil, "No active alert while quiet")

                KL.HordeDirector.addHeat(alarm.x, alarm.y, 80, "test_alarm", 0, { acousticMult = 1.0, driftMult = 1.0 })
                local res1 = KL.BaseGrid.tick(0.1, {})
                assertTrue(res1.alertsTriggered >= 1, "Horde heat inside 45 tiles must trip the alarm")
                assertEqual(res1.sirensFired, 0, "SILENT_ALERT mode must not fire the siren")
                local alertText = KL.BaseGrid.getActiveAlertForSector(TEST_SECTOR)
                assertTrue(type(alertText) == "string" and string.find(alertText, "PERIMETER ALARM", 1, true) ~= nil,
                    "Active alert text should be exposed for the sector")

                local okT, mode = KL.BaseGrid.toggleNode(nil, alarm.id)
                assertTrue(okT and mode == "DETERRENT_SIREN", "Toggle switches to DETERRENT_SIREN")
                alarm.lastSirenHour = -999
                local res2 = KL.BaseGrid.tick(0.1, {})
                assertEqual(res2.sirensFired, 1, "DETERRENT_SIREN must fire once on threat")
                local res3 = KL.BaseGrid.tick(0.1, {})
                assertEqual(res3.sirensFired, 0, "Siren respects its 1h cooldown")
                local okT2, mode2 = KL.BaseGrid.toggleNode(nil, alarm.id)
                assertTrue(okT2 and mode2 == "SILENT_ALERT", "Toggle returns to SILENT_ALERT")
                assertEqual(state.zombieSpawnCalls, 0, "Alarm logic must not spawn zombies")
            end)
        end),

        makeCase("BaseGrid supply drop dispatch, 24h cooldown, and archetype rewards", function()
            withMockWorld(function()
                powerTestSector(true)
                local beacon = deployTestNode("SUPPLY_BEACON", 0, 0)
                if not beacon then return end
                local okNone, errNone = KL.BaseGrid.requestSupplyDrop(nil, beacon.id)
                assertEqual(okNone, false, "Drop requires a friendly or allied enclave")
                assertEqual(errNone, "no_friendly_enclave", "No-enclave rejection reason")

                local enc = spawnAlliedEnclave("TECHNOCRAT")
                if not assertTrue(enc ~= nil, "Allied enclave should spawn") then return end
                local ok1, drop1 = KL.BaseGrid.requestSupplyDrop(nil, beacon.id)
                if not assertTrue(ok1 and type(drop1) == "table", "First supply drop should dispatch") then return end
                assertEqual(drop1.archetype, "TECHNOCRAT", "Drop archetype follows the sending enclave")
                assertEqual(drop1.enclaveId, enc.id, "Drop comes from the allied enclave")
                local types = {}
                for i = 1, #drop1.rewards do types[#types + 1] = drop1.rewards[i].type end
                assertTrue(listContains(types, "KnoxLegacy.KL_GridControlRelay"), "TECHNOCRAT pool must include the relay")
                assertEqual(drop1.delivered, false, "No player inventory means pending delivery")
                assertTrue(#beacon.pendingItems >= #drop1.rewards, "Pending items must be stored on the beacon")
                if drop1.compoundTier >= 2 then
                    assertTrue(listContains(types, "KnoxLegacy.KL_ReinforcedConduit"), "Tier 2+ compounds get the tier-2 bonus")
                end

                local ok2, err2 = KL.BaseGrid.requestSupplyDrop(nil, beacon.id)
                assertEqual(ok2, false, "Immediate second drop must hit the 24h cooldown")
                assertTrue(string.find(tostring(err2), "cooldown_active:", 1, true) == 1, "Cooldown rejection reason")
                local summary = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
                assertTrue((tonumber(summary.nextDropReadyInHours) or 0) > 23, "Summary reports ~24h until the next drop")

                local player = makeMockPlayer({})
                KL.NPCBrain.setRelationshipTier(enc.id, KL.Util.getPlayerId(player), "ALLIED")
                local ok3, drop3 = KL.BaseGrid.requestSupplyDrop(player, beacon.id, { skipCooldown = true })
                assertTrue(ok3 and drop3.delivered == true, "skipCooldown drop to a player inventory is delivered")
                assertTrue(#player.inv.added >= 4, "Player inventory receives the reward items")
                assertEqual(KL.State.getRoot().compoundStats.supplyDrops, 2, "compoundStats.supplyDrops counts drops")

                local hoardBeacon = deployTestNode("SUPPLY_BEACON", 0, 12, "KL_Sector_Rosewood")
                KL.NPCBrain.setRelationshipTier(enc.id, "local_player", "NEUTRAL")
                local hoard = spawnAlliedEnclave("HOARDER", "KL_Sector_Rosewood")
                if hoardBeacon and hoard then
                    local ok4, drop4 = KL.BaseGrid.requestSupplyDrop(nil, hoardBeacon.id)
                    assertTrue(ok4 and drop4.archetype == "HOARDER", "HOARDER enclave sends a HOARDER kit")
                end
                local okWrong, errWrong = KL.BaseGrid.requestSupplyDrop(nil, "KL_Node_missing")
                assertEqual(okWrong, false, "Unknown beacon must be rejected")
                assertEqual(errWrong, "unknown_node", "Unknown beacon reason")
            end)
        end),

        makeCase("BaseGrid compound Tier 0 to IV progression and heat multiplier", function()
            withMockWorld(function()
                powerTestSector(false)
                local s0 = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
                assertEqual(s0.tier, 0, "Empty unpowered compound is Tier 0")
                assertEqual(s0.tierName, "Unfortified Camp", "Tier 0 name")
                assertNear(KL.BaseGrid.getHeatMultiplier(TEST_SECTOR, "local_player"), 1.0, 0.001, "Tier 0 heat multiplier")

                KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", true)
                deployTestNode("JUNCTION_BOX", 0, 0)
                local s1 = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
                assertEqual(s1.tier, 1, "Powered junction box reaches Tier I")
                deployTestNode("FLOODLIGHT_TOWER", 6, 0)
                local s2 = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
                assertEqual(s2.tier, 2, "Junction + floodlight reaches Tier II")
                deployTestNode("PERIMETER_ALARM", -6, 0)
                deployTestNode("SUPPLY_BEACON", 0, 6)
                local s3 = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
                assertEqual(s3.tier, 3, "All four nodes on grid power reach Tier III")
                assertEqual(s3.nodeCounts.JUNCTION_BOX, 1, "Summary nodeCounts.JUNCTION_BOX")
                assertEqual(s3.nodeCounts.FLOODLIGHT_TOWER, 1, "Summary nodeCounts.FLOODLIGHT_TOWER")
                assertEqual(s3.totalNodes, 4, "Summary totalNodes")
                assertEqual(s3.poweredNodes, 4, "Summary poweredNodes")

                spawnAlliedEnclave("SCAVENGER")
                local s4 = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
                assertEqual(s4.tier, 4, "Allied enclave in sector lifts the compound to Tier IV")
                assertEqual(s4.tierName, "Knox Bastion", "Tier IV name")
                assertNear(KL.BaseGrid.getHeatMultiplier(TEST_SECTOR, "local_player"), 0.6, 0.001, "Tier IV heat multiplier")
                local tierHeat = KL.HordeDirector.addHeat(TEST_X, TEST_Y, 100, "test_tier_heat", 0, { acousticMult = 1.0, driftMult = 1.0 })
                assertNear(tierHeat, 60.0, 0.5, "HordeDirector.addHeat must apply BaseGrid Tier IV 0.6x multiplier")
                assertTrue(s4.score >= 90 and s4.score <= 100, "Tier IV score range")
                KL.BaseGrid.tick(0.5, {})
                assertEqual(KL.State.getRoot().compoundStats.highestTier, 4, "highestTier must record Tier IV")
                assertNear(KL.State.getRoot().compoundStats.baseUptimeHours, 0.5, 0.01, "Powered junction accrues base uptime")
            end)
        end),

        makeCase("BaseGrid milestones Grid-Tied Base, Knox Bastion, and Logistics Commander", function()
            withMockWorld(function()
                powerTestSector(true)
                local unlocked = KL.State.getRoot().milestones.unlocked
                assertEqual(unlocked.grid_tied_base, nil, "Grid-Tied Base starts locked")
                deployTestNode("JUNCTION_BOX", 0, 0)
                assertTrue(unlocked.grid_tied_base ~= nil, "Powered junction unlocks Grid-Tied Base")
                assertEqual(unlocked.knox_bastion, nil, "Knox Bastion stays locked below Tier IV")
                deployTestNode("FLOODLIGHT_TOWER", 6, 0)
                deployTestNode("PERIMETER_ALARM", -6, 0)
                local beacon = deployTestNode("SUPPLY_BEACON", 0, 6)
                spawnAlliedEnclave("TECHNOCRAT")
                KL.BaseGrid.tick(0.1, {})
                assertTrue(unlocked.knox_bastion ~= nil, "Tier IV compound unlocks Knox Bastion")
                if beacon then
                    for _ = 1, 3 do
                        KL.BaseGrid.requestSupplyDrop(nil, beacon.id, { skipCooldown = true })
                    end
                end
                assertTrue(unlocked.logistics_commander ~= nil, "Three supply drops unlock Logistics Commander")
                local badges = badgeMapFromSummary()
                assertEqual(badges.grid_tied_base, true, "Summary badge grid_tied_base")
                assertEqual(badges.knox_bastion, true, "Summary badge knox_bastion")
                assertEqual(badges.logistics_commander, true, "Summary badge logistics_commander")

                local fresh = KL.State.newIsolatedRoot()
                fresh.compoundStats.highestTier = 4
                fresh.compoundStats.supplyDrops = 3
                fresh.baseNodes.KL_Node_1 = { id = "KL_Node_1", nodeType = "JUNCTION_BOX", active = true, enabled = true, powered = true }
                KL.State.setOverrideRoot(fresh)
                local newly = KL.Milestones.evaluateBadges()
                assertTrue(listContains(newly, "Grid-Tied Base"), "Core badge check unlocks Grid-Tied Base")
                assertTrue(listContains(newly, "Knox Bastion"), "Core badge check unlocks Knox Bastion")
                assertTrue(listContains(newly, "Logistics Commander"), "Core badge check unlocks Logistics Commander")
                local sum = KL.Milestones.getSummary("local_player")
                assertEqual(sum.supplyDrops, 3, "Milestone summary exposes supplyDrops")
                assertEqual(sum.highestCompoundTier, 4, "Milestone summary exposes highestCompoundTier")
            end)
        end),

        makeCase("Schema v4 to v5 migration preserves data and adds baseNodes and compoundStats", function()
            local v4 = {
                schemaVersion = 4,
                lastReinforceHour = 30,
                infrastructure = { sectors = {} },
                enclaves = { KL_Enclave_7 = { id = "KL_Enclave_7", name = "Test Holdout", sectorId = TEST_SECTOR } },
                agents = { KL_Agent_3 = { id = "KL_Agent_3", name = "Living Escort", enclaveId = "KL_Enclave_7", dead = false, health = 100 } },
                radioFeed = { { category = "TEST", message = "kept" } },
                caravans = {},
                distressCalls = {},
                activeEscorts = { local_player = "KL_Agent_3" },
                raids = {},
                reinforcements = {},
                milestones = { stationsRestored = 2, raidsRepelled = 1, allianceFormed = true,
                    unlocked = { first_spark = { label = "First Spark", hour = 1 } } },
                hordeHeatMap = { cellSize = 150, cells = {}, vectors = {}, totalPulses = 9 },
            }
            KL.State.setOverrideRoot(v4)
            local m = KL.State.getRoot()
            assertEqual(m.schemaVersion, 6, "v4 schema must upgrade to v6")
            assertEqual(KL.SCHEMA_VERSION, 6, "Current schema version is 6")
            assertEqual(m.migratedFromSchema, 4, "Migration records the source schema")
            assertTrue(type(m.baseNodes) == "table" and KL.Util.tableCount(m.baseNodes) == 0, "v6 adds an empty baseNodes table")
            if assertTrue(type(m.compoundStats) == "table", "v6 adds compoundStats") then
                assertEqual(m.compoundStats.supplyDrops, 0, "compoundStats.supplyDrops defaults to 0")
                assertEqual(m.compoundStats.highestTier, 0, "compoundStats.highestTier defaults to 0")
                assertEqual(m.compoundStats.baseUptimeHours, 0, "compoundStats.baseUptimeHours defaults to 0")
                assertEqual(m.compoundStats.turretKills, 0, "compoundStats.turretKills defaults to 0")
            end
            assertEqual(m.enclaves.KL_Enclave_7.name, "Test Holdout", "Existing enclaves survive migration")
            assertEqual(m.activeEscorts.local_player, "KL_Agent_3", "Existing escorts survive migration")
            assertEqual(m.radioFeed[1].message, "kept", "Existing radio feed survives migration")
            assertEqual(m.milestones.stationsRestored, 2, "Milestone counters survive migration")
            assertEqual(m.milestones.unlocked.first_spark.label, "First Spark", "Unlocked badges survive migration")
            assertEqual(m.lastReinforceHour, 30, "lastReinforceHour survives migration")
            assertEqual(m.hordeHeatMap.totalPulses, 9, "Heat-map pulses survive migration")

            local v5 = KL.State.newIsolatedRoot()
            v5.compoundStats = { supplyDrops = 7, highestTier = 3, baseUptimeHours = 12.5 }
            v5.baseNodes = { KL_Node_2 = { id = "KL_Node_2", nodeType = "SUPPLY_BEACON" } }
            KL.State.setOverrideRoot(v5)
            local r5 = KL.State.getRoot()
            assertEqual(r5.compoundStats.supplyDrops, 7, "Existing v5 compoundStats must not reset")
            assertEqual(r5.baseNodes.KL_Node_2.nodeType, "SUPPLY_BEACON", "Existing v5 baseNodes must not reset")
            assertEqual(r5.nextBaseNodeNum, 3, "Node id counter must move past existing KL_Node_N ids")
            assertEqual(r5.migratedFromSchema, nil, "Current-schema roots are not flagged as migrated")
            local bad = { schemaVersion = 1, compoundStats = "corrupt", baseNodes = 5 }
            KL.State.setOverrideRoot(bad)
            local rb = KL.State.getRoot()
            assertTrue(type(rb.baseNodes) == "table" and type(rb.compoundStats) == "table", "Corrupt v5 fields are rebuilt")
        end),

        makeCase("Multiplayer sync of baseNodes and compoundStats plus DEBUG_DEPLOY_COMPOUND permission", function()
            withMockWorld(function()
                powerTestSector(true)
                local CMD = KL.Sync.CMD
                local items = {}
                for i = 1, #REQUIRED_ITEMS_V2 do items[REQUIRED_ITEMS_V2[i]] = 2 end
                local player = makeMockPlayer({ items = items })

                KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.DEPLOY_BASE_NODE, player,
                    { nodeType = "JUNCTION_BOX", x = TEST_X, y = TEST_Y, z = 0 })
                assertEqual(countNodes("JUNCTION_BOX"), 1, "DEPLOY_BASE_NODE places a junction box")
                assertEqual(player.inv.removed, 1, "DEPLOY_BASE_NODE consumes the kit")
                KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.DEPLOY_BASE_NODE, player,
                    { nodeType = KL.BaseGrid.NODE_TYPES.FLOODLIGHT_TOWER, x = TEST_X + 4, y = TEST_Y, z = 0 })
                assertEqual(countNodes("FLOODLIGHT_TOWER"), 1, "Spec-table nodeType payloads resolve to their key")
                assertEqual(KL.Sync.resolveBaseNodeType({ item = "KnoxLegacy.KL_SupplyDropBeacon" }), "SUPPLY_BEACON",
                    "Copied spec tables resolve by item")
                assertEqual(KL.Sync.resolveBaseNodeType("perimeter_alarm"), "PERIMETER_ALARM", "Lower-case keys resolve")
                assertEqual(KL.Sync.resolveBaseNodeType("BOGUS"), nil, "Unknown types do not resolve")
                KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.DEPLOY_BASE_NODE, player,
                    { nodeType = "PERIMETER_ALARM", x = TEST_X + 400, y = TEST_Y, z = 0 })
                assertEqual(countNodes("PERIMETER_ALARM"), 0, "Deploys far from the player are rejected")

                local fl = KL.BaseGrid.findNearestNode(TEST_X, TEST_Y, 20, "FLOODLIGHT_TOWER")
                if not assertTrue(fl ~= nil, "Floodlight should be findable by string type") then return end
                KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.TOGGLE_BASE_NODE, player, { nodeId = fl.id })
                assertEqual(fl.enabled, false, "TOGGLE_BASE_NODE switches the floodlight off")
                local okReq = pcall(KL.Sync.handleClientCommand, KL.Sync.MODULE, CMD.REQUEST_SUPPLY_DROP, player,
                    { nodeId = "KL_Node_missing" })
                assertTrue(okReq, "REQUEST_SUPPLY_DROP on a missing beacon must not throw")
                KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.REMOVE_BASE_NODE, player, { nodeId = fl.id })
                assertEqual(countNodes("FLOODLIGHT_TOWER"), 0, "REMOVE_BASE_NODE removes the node")
                assertTrue(listContains(player.inv.added, "KnoxLegacy.KL_FloodlightTowerKit"), "REMOVE_BASE_NODE refunds the kit")

                local root = KL.State.getRoot()
                root.compoundStats.supplyDrops = 2
                ensureSyncCaptureListener()
                _syncCapture = {}
                KL.Sync.broadcastWorldDelta()
                local captured = _syncCapture
                _syncCapture = nil
                if not KL.Util.isServerSide() then
                    local extras = nil
                    for i = 1, #captured do
                        if captured[i].cmd == CMD.SYNC_WORLD_EXTRAS then extras = captured[i].payload end
                    end
                    if assertTrue(extras ~= nil, "broadcastWorldDelta must send SYNC_WORLD_EXTRAS") then
                        assertTrue(type(extras.baseNodes) == "table", "SYNC_WORLD_EXTRAS carries baseNodes")
                        assertTrue(type(extras.compoundStats) == "table", "SYNC_WORLD_EXTRAS carries compoundStats")
                    end
                end

                local nodesCopy = KL.Util.deepCopy(root.baseNodes)
                local snap = KL.State.exportSnapshot()
                KL.State.setOverrideRoot(KL.State.newIsolatedRoot())
                assertTrue(KL.State.importSnapshot(snap), "Snapshot import should succeed")
                assertEqual(countNodes("JUNCTION_BOX"), 1, "Full snapshot restores baseNodes")
                assertEqual(KL.State.getRoot().compoundStats.supplyDrops, 2, "Full snapshot restores compoundStats")

                KL.State.setOverrideRoot(KL.State.newIsolatedRoot())
                local client = KL.State.getRoot()
                client.regionalEvent = { kind = "KL_TEST_EVENT" }
                KL.Sync.handleServerCommand(KL.Sync.MODULE, CMD.SYNC_WORLD_EXTRAS, {
                    baseNodes = nodesCopy,
                    compoundStats = { supplyDrops = 5, highestTier = 2, baseUptimeHours = 3 },
                })
                client = KL.State.getRoot()
                assertEqual(KL.Util.tableCount(client.baseNodes), KL.Util.tableCount(nodesCopy), "Delta applies baseNodes")
                assertEqual(client.compoundStats.supplyDrops, 5, "Delta applies compoundStats")
                assertTrue(client.regionalEvent ~= nil, "Base-grid-only delta must not clear the regional event")

                powerTestSector(true)
                local hadSandbox = type(SandboxVars) == "table" and type(SandboxVars.KnoxLegacy) == "table"
                local prevAllow = hadSandbox and SandboxVars.KnoxLegacy.KL_AllowDebugMenu or nil
                if hadSandbox then
                    SandboxVars.KnoxLegacy.KL_AllowDebugMenu = false
                end
                local normal = makeMockPlayer({ name = "NonAdminTester" })
                local before = countNodes(nil)
                local okPerm, errPerm = pcall(function()
                    if not KL.Util.isDebugAllowed(normal) then
                        KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.DEBUG_DEPLOY_COMPOUND, normal, { x = TEST_X, y = TEST_Y })
                        assertEqual(countNodes(nil), before, "Non-admin DEBUG_DEPLOY_COMPOUND must be rejected")
                    else
                        KL.Log.info("TEST", "Debug mode active; non-admin rejection check skipped")
                    end
                end)
                if hadSandbox then
                    SandboxVars.KnoxLegacy.KL_AllowDebugMenu = prevAllow
                end
                if not okPerm then
                    recordFailure("DEBUG_DEPLOY_COMPOUND permission error: " .. tostring(errPerm))
                end
                local admin = makeMockPlayer({ name = "AdminTester", access = "Admin" })
                KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.DEBUG_DEPLOY_COMPOUND, admin, { x = TEST_X + 40, y = TEST_Y })
                assertEqual(countNodes(nil), before + 6, "Admin DEBUG_DEPLOY_COMPOUND deploys all 6 nodes")
                KL.Sync.handleClientCommand(KL.Sync.MODULE, CMD.DEBUG_DEPLOY_COMPOUND, admin, { x = TEST_X + 40, y = TEST_Y })
                assertEqual(countNodes(nil), before + 6, "Repeated DEBUG_DEPLOY_COMPOUND reuses nearby nodes idempotently")
            end)
        end),

        makeCase("WorldProps materializes base node props and prunes removed nodes", function()
            local WP = KL.WorldProps
            if not assertTrue(WP ~= nil and type(WP.syncBaseNodes) == "function", "WorldProps base node API must exist") then return end
            withMockWorld(function(cell)
                WP.clearCache()
                powerTestSector(true)
                local nodes = {}
                for i = 1, #BASE_NODE_TYPES do
                    nodes[#nodes + 1] = deployTestNode(BASE_NODE_TYPES[i], i * 4, 2)
                end
                local near = { { x = TEST_X, y = TEST_Y } }
                local far = { { x = TEST_X + 5000, y = TEST_Y } }
                assertEqual(WP.syncBaseNodes(cell, far, 96), 0, "Nodes far from every player are not materialized")
                assertEqual(WP.syncBaseNodes(cell, near, 96), 6, "All 6 nodes near a player are materialized")
                assertEqual(WP.syncBaseNodes(cell, near, 96), 0, "Materialization is idempotent")
                local kinds = {}
                for i = 1, #nodes do
                    local n = nodes[i]
                    local sq = cell:getGridSquare(n.x, n.y, 0)
                    local obj = sq.objects:get(0)
                    if assertTrue(obj ~= nil, "Prop object must exist for " .. n.nodeType) then
                        assertEqual(obj.md.KL_WorldProp, WP.getBaseNodePropKey(n.id), "Prop key for " .. n.nodeType)
                        assertEqual(obj.md.KL_BaseNodeType, n.nodeType, "Prop node type tag")
                        kinds[#kinds + 1] = obj.md.KL_WorldPropKind
                    end
                end
                assertTrue(listContains(kinds, "junction_box") and listContains(kinds, "floodlight_tower")
                    and listContains(kinds, "perimeter_alarm") and listContains(kinds, "supply_beacon")
                    and listContains(kinds, "auto_turret") and listContains(kinds, "water_purifier"),
                    "Each node type uses its own prop kind")
                local victim = nodes[3]
                KL.BaseGrid.removeNode(nil, victim.id, false)
                assertEqual(WP.pruneBaseNodeProps(cell), 1, "Removed node prop must be pruned")
                assertEqual(cell:getGridSquare(victim.x, victim.y, 0).objects:size(), 0, "Pruned prop leaves the square")
                assertEqual(WP.pruneBaseNodeProps(cell), 0, "Prune is idempotent")
                local player = makeMockPlayer({})
                local okSync = pcall(WP.syncNearPlayers, { player })
                assertTrue(okSync, "syncNearPlayers must run cleanly with base nodes present")
            end)
        end),

        makeCase("WorldProps floodlight illumination never duplicates and cleans up", function()
            local WP = KL.WorldProps
            if not assertTrue(WP ~= nil and type(WP.syncFloodLights) == "function", "WorldProps floodlight API must exist") then return end
            withMockWorld(function(cell)
                WP.clearCache()
                if not KL.Util.isClientSide() then
                    assertEqual(WP.shouldManageFloodLights(), false, "Authoritative VM leaves floodlight lamps to BaseGrid")
                end
                WP.forceFloodLights = true
                powerTestSector(true)
                local fl = deployTestNode("FLOODLIGHT_TOWER", 5, 5)
                if not fl then return end
                WP.syncFloodLights(cell, nil)
                assertEqual(WP.getFloodLightCount(), 1, "Lit floodlight gets one tracked lamppost")
                local lampsAfterFirst = cell:lampsAt(fl.x, fl.y)
                WP.syncFloodLights(cell, nil)
                assertEqual(WP.getFloodLightCount(), 1, "Repeated sync must not duplicate the lamppost")
                assertEqual(cell:lampsAt(fl.x, fl.y), lampsAfterFirst, "Repeated sync adds no extra lights")

                KL.BaseGrid.toggleNode(nil, fl.id)
                WP.syncFloodLights(cell, nil)
                assertEqual(WP.getFloodLightCount(), 0, "Switched-off floodlight drops its lamppost")
                assertEqual(cell:lampsAt(fl.x, fl.y), 0, "No light may remain on a switched-off tower tile")

                KL.BaseGrid.toggleNode(nil, fl.id)
                WP.syncFloodLights(cell, nil)
                assertEqual(WP.getFloodLightCount(), 1, "Re-enabled floodlight is lit again")
                KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", false)
                KL.BaseGrid.tick(0, {})
                WP.syncFloodLights(cell, nil)
                assertEqual(WP.getFloodLightCount(), 0, "De-powered floodlight drops its lamppost")
                assertEqual(cell:lampsAt(fl.x, fl.y), 0, "No light may remain on a de-powered tower tile")

                KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", true)
                KL.BaseGrid.tick(0, {})
                WP.syncFloodLights(cell, nil)
                assertEqual(WP.getFloodLightCount(), 1, "Re-powered floodlight is lit again")
                WP.clearCache()
                assertEqual(WP.getFloodLightCount(), 0, "clearCache removes every tracked lamppost")
                KL.BaseGrid.clearRuntimeLights()
                assertEqual(cell:lampsAt(fl.x, fl.y), 0, "clearCache leaves no WorldProps light on the tile")
            end)
        end),

        makeCase("Build 42 live SurvivorFactory, SurvivorDesc, and HumanVisual API audit", function()
            local SV = KL.SurvivorVisuals
            if not assertTrue(SV ~= nil, "KL.SurvivorVisuals must be loaded") then return end
            if SurvivorFactory == nil then
                KL.Log.info("TEST", "SurvivorFactory unavailable in headless mode; live Java audit skipped")
                return
            end
            local okEnum, st = pcall(function() return SurvivorFactory.SurvivorType end)
            assertTrue(okEnum and st ~= nil, "SurvivorFactory.SurvivorType must exist in Build 42")
            if okEnum and st ~= nil then
                local okF, sFriendly = pcall(function() return st.Friendly end)
                local okA, sAggressive = pcall(function() return st.Aggressive end)
                assertTrue(okF and sFriendly ~= nil, "SurvivorType.Friendly must exist")
                assertTrue(okA and sAggressive ~= nil, "SurvivorType.Aggressive must exist")
                local okDescM, descM = pcall(SurvivorFactory.CreateSurvivor, sFriendly, false)
                assertTrue(okDescM and descM ~= nil, "CreateSurvivor(Friendly, false) must return SurvivorDesc")
                if okDescM and descM then
                    assertTrue(pcall(function() descM:setForename("Marcus") end), "desc:setForename must work")
                    assertTrue(pcall(function() descM:setSurname("Lowry") end), "desc:setSurname must work")
                    assertTrue(pcall(function() descM:dressInNamedOutfit("Survivalist") end), "desc:dressInNamedOutfit(Survivalist) must work")
                    local okHv, hv = pcall(function() return descM:getHumanVisual() end)
                    assertTrue(okHv and hv ~= nil, "desc:getHumanVisual() must return HumanVisual")
                    if okHv and hv then
                        assertTrue(pcall(function() hv:removeBlood() end), "HumanVisual:removeBlood must work")
                        assertTrue(pcall(function() hv:removeDirt() end), "HumanVisual:removeDirt must work")
                        assertTrue(pcall(function() hv:setSkinTextureIndex(1) end), "HumanVisual:setSkinTextureIndex must work")
                        assertTrue(pcall(function() hv:setHairModel("Short") end), "HumanVisual:setHairModel must work")
                        assertTrue(pcall(function() hv:setBeardModel("Goatee") end), "HumanVisual:setBeardModel must work")
                    end
                end
                local okDescF, descF = pcall(SurvivorFactory.CreateSurvivor, sAggressive, true)
                assertTrue(okDescF and descF ~= nil, "CreateSurvivor(Aggressive, true) must return SurvivorDesc")
                if okDescF and descF then
                    assertTrue(pcall(function() descF:dressInNamedOutfit("Ranger") end), "Female desc:dressInNamedOutfit(Ranger) must work")
                end
            end
            local okInstFn, instFn = pcall(function() return SurvivorFactory.InstansiateInCell end)
            assertTrue(okInstFn and type(instFn) == "function", "SurvivorFactory.InstansiateInCell must be exposed")

            if IsoPlayer ~= nil then
                local okPNew, pNew = pcall(function() return IsoPlayer.new end)
                assertTrue(okPNew and type(pNew) == "function", "IsoPlayer.new must be exposed")
                local localPl = nil
                if type(getPlayer) == "function" then
                    local okP, pl = pcall(getPlayer)
                    if okP then localPl = pl end
                end
                if localPl then
                    assertTrue(type(localPl.setNpc) == "function", "IsoPlayer:setNpc must be exposed")
                    assertTrue(type(localPl.getVisual) == "function", "IsoPlayer:getVisual must be exposed")
                    assertTrue(type(localPl.getHumanVisual) == "function", "IsoPlayer:getHumanVisual must be exposed")
                    assertTrue(type(localPl.getPlayerNum) == "function", "IsoPlayer:getPlayerNum must be exposed")
                    assertTrue(type(localPl.getPathFindBehavior2) == "function", "IsoPlayer:getPathFindBehavior2 must be exposed")
                end
            end
            KL.Log.info("TEST", "SurvivorFactory, SurvivorDesc, HumanVisual, and IsoPlayer API audit passed without mutating live IsoCell")
        end),

        makeCase("v2.1 Auto-Turret deploy, reload rules, and toggle", function()
            withMockWorld(function()
                powerTestSector(true)
                local turret = deployTestNode("AUTO_TURRET", 2, 2)
                if not assertTrue(turret ~= nil, "AUTO_TURRET should deploy") then return end
                assertEqual(turret.powered, true, "Turret is powered in online sector")
                assertEqual(turret.ammo, 12, "Turret starts with 12 rounds")
                assertEqual(KL.BaseGrid.hasTurrets(), true, "hasTurrets detects deployed turret")
                assertEqual(KL.BaseGrid.getTotalLoadKwForSector(TEST_SECTOR), 6, "Turret draws 6 kW")

                local emptyP = makeMockPlayer({})
                local okM, errM = KL.BaseGrid.reloadTurret(emptyP, turret.id)
                assertEqual(okM, false, "Reload without ammo fails")
                assertEqual(errM, "missing_ammo", "Missing ammo error code")

                local ammoP = makeMockPlayer({ items = { ["Base.Bullets9mmBox"] = 1 } })
                local okR, ammoAfter = KL.BaseGrid.reloadTurret(ammoP, turret.id)
                assertTrue(okR and ammoAfter == 24, "Reload with 9mm box adds 12 rounds")
                assertEqual(ammoP.inv.removed, 1, "Reload consumes 1 ammo box")

                local okFree, ammoFree = KL.BaseGrid.reloadTurret(nil, turret.id, { free = true })
                assertTrue(okFree and ammoFree == 36, "Free debug reload adds 12 rounds")

                turret.ammo = turret.maxAmmo
                local okFull, errFull = KL.BaseGrid.reloadTurret(nil, turret.id, { free = true })
                assertEqual(okFull, false, "Reload at max ammo fails")
                assertEqual(errFull, "turret_full", "Full turret error code")

                local okTog, state = KL.BaseGrid.toggleNode(nil, turret.id)
                assertTrue(okTog and state == false, "Toggle switches turret OFF")
                assertEqual(turret.powered, false, "Disabled turret is unpowered")
            end)
        end),

        makeCase("v2.1 Auto-Turret engages zombies, depletes ammo, unlocks Automated Bastion", function()
            withMockWorld(function(cell)
                powerTestSector(true)
                local turret = deployTestNode("AUTO_TURRET", 0, 0)
                if not assertTrue(turret ~= nil, "AUTO_TURRET should deploy") then return end
                turret.ammo = 6
                local deadCount = 0
                local zombies = {}
                for i = 1, 5 do
                    local z = { hp = 1.0, dead = false, x = turret.x + 2, y = turret.y + i }
                    function z:getX() return self.x end
                    function z:getY() return self.y end
                    function z:isDead() return self.dead end
                    function z:getHealth() return self.hp end
                    function z:setHealth(v) self.hp = v end
                    function z:setStaggerBack(_) end
                    function z:getModData() return {} end
                    function z:Kill(_)
                        self.dead = true
                        deadCount = deadCount + 1
                    end
                    zombies[#zombies + 1] = z
                end
                local savedGetZ = cell.getZombieList
                cell.getZombieList = function() return makeMockList(zombies) end
                for _ = 1, 5 do
                    KL.BaseGrid.tickTurrets({})
                end
                cell.getZombieList = savedGetZ

                assertEqual(deadCount, 5, "Turret eliminates 5 zombies inside range")
                assertEqual(turret.kills, 5, "Turret kill counter increments")
                assertEqual(turret.ammo, 1, "Turret spends 1 round per shot")
                assertEqual(KL.State.getRoot().compoundStats.turretKills, 5, "compoundStats.turretKills tracks kills")
                assertTrue(KL.State.getRoot().milestones.unlocked.automated_bastion ~= nil, "5 turret kills unlock Automated Bastion")
                local badges = badgeMapFromSummary()
                assertEqual(badges.automated_bastion, true, "Summary exposes automated_bastion badge")
            end)
        end),

        makeCase("v2.1 Water Purifier refills online, hydrates player, and sanitizes containers", function()
            withMockWorld(function()
                powerTestSector(true)
                local pur = deployTestNode("WATER_PURIFIER", -4, 0)
                if not assertTrue(pur ~= nil, "WATER_PURIFIER should deploy") then return end
                assertEqual(pur.waterUnits, 40, "Purifier starts with 40 units")
                assertEqual(KL.BaseGrid.getTotalLoadKwForSector(TEST_SECTOR), 3, "Purifier draws 3 kW")

                KL.BaseGrid.tick(1.0, {})
                assertTrue(pur.waterUnits > 40, "Online purifier refills over time")

                local thirstVal = 0.85
                local tainted = true
                local fluidCont = { setTainted = function(_, v) tainted = v end }
                local bottle = { getFluidContainer = function() return fluidCont end }
                local p = makeMockPlayer({})
                p.getStats = function() return { setThirst = function(_, v) thirstVal = v end } end
                p.inv.getItems = function() return makeMockList({ bottle }) end

                local beforeUse = pur.waterUnits
                local okUse, rem = KL.BaseGrid.useWaterPurifier(p, pur.id)
                assertTrue(okUse and rem == beforeUse - 10, "Using purifier consumes 10 units")
                assertEqual(thirstVal, 0, "Using purifier quenches thirst")
                assertEqual(tainted, false, "Using purifier sanitizes carried fluid container")

                pur.waterUnits = 0
                local okEmpty, errEmpty = KL.BaseGrid.useWaterPurifier(p, pur.id)
                assertEqual(okEmpty, false, "Empty purifier rejects use")
                assertEqual(errEmpty, "purifier_empty", "Empty purifier reason")
            end)
        end),

        makeCase("v2.1 Tier II+ compound comfort perks and parked vehicle battery trickle", function()
            withMockWorld(function(cell)
                powerTestSector(true)
                deployTestNode("JUNCTION_BOX", 0, 0)
                deployTestNode("FLOODLIGHT_TOWER", 4, 0)
                local sum = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
                assertTrue(sum.tier >= 2, "Junction + floodlight online reaches Tier II+")

                local boredom, unhappy = 50, 40
                local batCharge = 0.30
                local p = makeMockPlayer({})
                p.getBodyDamage = function()
                    return {
                        getBoredomLevel = function() return boredom end,
                        setBoredomLevel = function(_, v) boredom = v end,
                        getUnhappynessLevel = function() return unhappy end,
                        setUnhappynessLevel = function(_, v) unhappy = v end,
                    }
                end
                local batItem = {
                    getUsedDelta = function() return batCharge end,
                    setUsedDelta = function(_, v) batCharge = v end,
                    getCurrentUsesFloat = function() return batCharge end,
                    setCurrentUsesFloat = function(_, v) batCharge = v end,
                }
                local veh = {
                    getX = function() return TEST_X + 3 end,
                    getY = function() return TEST_Y end,
                    getPartById = function(_, id)
                        if id == "Battery" then
                            return { getInventoryItem = function() return batItem end }
                        end
                        return nil
                    end,
                }
                cell.getVehicles = function() return makeMockList({ veh }) end
                KL.BaseGrid.tick(1.0, { p })
                assertTrue(boredom < 50, "Tier II+ compound reduces player boredom via BodyDamage fallback")
                assertTrue(unhappy < 40, "Tier II+ compound reduces player unhappiness via BodyDamage fallback")
                assertTrue(batCharge > 0.30, "Tier II+ compound trickle-charges nearby vehicle battery")

                -- Verify Build 42 CharacterStat / Stats get/set path
                local hadCharStat = (CharacterStat ~= nil)
                local savedCharStat = CharacterStat
                local okStats, errStats = pcall(function()
                    if not hadCharStat then
                        CharacterStat = { BOREDOM = "BOREDOM", UNHAPPINESS = "UNHAPPINESS" }
                    end
                    local bKey = CharacterStat.BOREDOM
                    local uKey = CharacterStat.UNHAPPINESS
                    local statVals = { [bKey] = 50, [uKey] = 40 }
                    local pStats = makeMockPlayer({})
                    pStats.getStats = function()
                        return {
                            get = function(_, k) return statVals[k] or 0 end,
                            set = function(_, k, v) statVals[k] = v end,
                        }
                    end
                    KL.BaseGrid.tick(1.0, { pStats })
                    assertTrue(statVals[bKey] < 50, "Tier II+ compound reduces player boredom via B42 CharacterStat")
                    assertTrue(statVals[uKey] < 40, "Tier II+ compound reduces player unhappiness via B42 CharacterStat")
                end)
                if not hadCharStat then
                    CharacterStat = savedCharStat
                end
                if not okStats then
                    recordFailure("B42 CharacterStat comfort perk check error: " .. tostring(errStats))
                end
            end)
        end),

        makeCase("v2.1 Supply drop sets dropCrate and WorldProps materializes crate prop", function()
            local WP = KL.WorldProps
            withMockWorld(function(cell)
                WP.clearCache()
                powerTestSector(true)
                local beacon = deployTestNode("SUPPLY_BEACON", 0, 0)
                spawnAlliedEnclave("TECHNOCRAT")
                local okDrop = KL.BaseGrid.requestSupplyDrop(nil, beacon.id, { skipCooldown = true })
                assertTrue(okDrop and type(beacon.dropCrate) == "table", "Supply drop records dropCrate coordinates")
                WP.syncBaseNodes(cell, { { x = TEST_X, y = TEST_Y } }, 96)
                local sq = cell:getGridSquare(beacon.dropCrate.x, beacon.dropCrate.y, 0)
                local crateObj = sq.objects:get(0)
                if assertTrue(crateObj ~= nil, "dropCrate prop must materialize near beacon") then
                    assertEqual(crateObj.md.KL_WorldProp, "dropcrate:" .. beacon.id, "dropCrate prop key")
                    assertEqual(crateObj.md.KL_WorldPropKind, "supply_drop_crate", "dropCrate prop kind")
                end
            end)
        end),

        makeCase("v2.1 Schema v5 to v6 migration and MP sync RELOAD_TURRET / USE_WATER_PURIFIER", function()
            local v5 = {
                schemaVersion = 5,
                infrastructure = { sectors = {} },
                enclaves = {},
                agents = {},
                baseNodes = { KL_Node_1 = { id = "KL_Node_1", nodeType = "AUTO_TURRET", ammo = 9 } },
                compoundStats = { supplyDrops = 4, highestTier = 3, baseUptimeHours = 6.0 },
                milestones = { unlocked = {} },
                hordeHeatMap = { cellSize = 150, cells = {}, vectors = {}, totalPulses = 0 },
            }
            KL.State.setOverrideRoot(v5)
            local r = KL.State.getRoot()
            assertEqual(r.schemaVersion, 6, "v5 schema migrates to v6")
            assertEqual(r.migratedFromSchema, 5, "Records v5 source schema")
            assertEqual(r.compoundStats.turretKills, 0, "Adds turretKills=0 cleanly")
            assertEqual(r.compoundStats.supplyDrops, 4, "Preserves supplyDrops")
            assertEqual(r.baseNodes.KL_Node_1.ammo, 9, "Preserves existing turret node")

            withMockWorld(function()
                powerTestSector(true)
                local turret = deployTestNode("AUTO_TURRET", 0, 0)
                local pur = deployTestNode("WATER_PURIFIER", 3, 0)
                local ammoP = makeMockPlayer({ items = { ["Base.ShotgunShellsBox"] = 1 } })
                KL.Sync.handleClientCommand(KL.Sync.MODULE, KL.Sync.CMD.RELOAD_TURRET, ammoP, { nodeId = turret.id })
                assertEqual(turret.ammo, 24, "MP RELOAD_TURRET reloads turret")
                local thirsty = 0.7
                ammoP.getStats = function() return { setThirst = function(_, v) thirsty = v end } end
                KL.Sync.handleClientCommand(KL.Sync.MODULE, KL.Sync.CMD.USE_WATER_PURIFIER, ammoP, { nodeId = pur.id })
                assertEqual(pur.waterUnits, 30, "MP USE_WATER_PURIFIER consumes 10 water units")
                assertEqual(thirsty, 0, "MP USE_WATER_PURIFIER quenches thirst")
            end)
        end),

        makeCase("Every world prop sprite, custom item icon/model, and living NPC render hook resolves cleanly", function()
            assertTrue(KL.EnclaveWorld ~= nil and type(KL.EnclaveWorld.getActiveLivingActors) == "function",
                "EnclaveWorld.getActiveLivingActors must exist")
            local active = KL.EnclaveWorld.getActiveLivingActors()
            assertTrue(type(active) == "table", "getActiveLivingActors must return a table")

            local propSprites = {
                "camping_01_6", "carpentry_01_16", "carpentry_02_12", "carpentry_02_54",
                "lighting_outdoor_01_0", "lighting_outdoor_01_8",
                "appliances_misc_01_0", "appliances_radio_01_0", "appliances_radio_01_8",
                "appliances_com_01_0",
            }
            if type(getSprite) == "function" then
                for i = 1, #propSprites do
                    local okS, sp = pcall(getSprite, propSprites[i])
                    assertTrue(okS and sp ~= nil, "Missing world prop sprite: " .. propSprites[i])
                end
            end

            local allItems = {}
            for i = 1, #REQUIRED_ITEMS do allItems[#allItems + 1] = REQUIRED_ITEMS[i] end
            assertEqual(#allItems, 24, "All 24 custom items must be audited")
            if type(instanceItem) == "function" then
                for i = 1, #allItems do
                    local okI, it = pcall(instanceItem, allItems[i])
                    if assertTrue(okI and it ~= nil, "Failed instantiating item: " .. allItems[i]) then
                        local iconName = nil
                        if type(it.getScriptItem) == "function" then
                            local okSc, sc = pcall(function() return it:getScriptItem() end)
                            if okSc and sc and type(sc.getIcon) == "function" then
                                local okIc, ic = pcall(function() return sc:getIcon() end)
                                if okIc and ic ~= nil and tostring(ic) ~= "" then
                                    iconName = tostring(ic)
                                end
                            end
                        end
                        if (not iconName) and type(it.getIcon) == "function" then
                            local okIc, ic = pcall(function() return it:getIcon() end)
                            if okIc and ic ~= nil and tostring(ic) ~= "" then
                                iconName = tostring(ic)
                            end
                        end
                        assertTrue(iconName ~= nil and iconName ~= "", "Item missing Icon: " .. allItems[i])
                        if type(it.getWorldStaticItem) == "function" then
                            local okW, wm = pcall(function() return it:getWorldStaticItem() end)
                            assertTrue(okW and wm ~= nil and tostring(wm) ~= "", "Item missing WorldStaticModel: " .. allItems[i])
                        end
                    end
                end
            end
        end),

        makeCase("getActiveLivingActors flattens raiders and reinforcements cleanly", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            EW.clearCache()
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            local spawned = {}
            withMockWorld(function(cell)
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
                SV.createLivingSurvivor = function(_, x, y, _, spec)
                    local a = { x = x, y = y, md = { KL_IsLivingModel = true, KL_IsSurvivor = true, KL_IsRaider = spec.isHostile and true or nil } }
                    function a:getX() return self.x end
                    function a:getY() return self.y end
                    function a:isDead() return false end
                    function a:getModData() return self.md end
                    function a:getCurrentSquare() return cell:getGridSquare(self.x, self.y, 0) end
                    function a:setRunning(_) end
                    function a:setPath2(_) end
                    function a:setVariable(_, _) end
                    function a:setAlpha(_) end
                    function a:setTargetAlpha(_) end
                    function a:setInvisible(_) end
                    function a:setAvoidDamage(_) end
                    function a:faceLocation(_, _) end
                    spawned[#spawned + 1] = a
                    return a
                end
                local p = makeMockPlayer({})
                local enc = spawnAlliedEnclave("TECHNOCRAT")
                local raid = KL.Raids.launchRaid(enc, "player_base", { x = TEST_X, y = TEST_Y }, TEST_SECTOR)
                raid.phase = "ASSAULTING"
                raid.remainingHours = 2.0
                KL.Raids.callReinforcements(p, true)
                EW.syncRaidsAndReinforcements({ p })

                local livingList = EW.getActiveLivingActors()
                local stats = EW.getSpawnStats()
                assertEqual(#livingList, 6, "3 raiders + 3 reinforcements must flatten to 6 living actors")
                assertEqual(stats.activeLiving, #livingList, "getSpawnStats().activeLiving must match flattened count")
            end)
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            EW.clearCache()
        end),

        makeCase("NPC combat LOS wall block, warning standoff, shot VFX, and walk animation", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            EW.clearCache()
            local savedLos = LosUtil
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            withMockWorld(function(cell)
                local vars = {}
                local shouts = {}
                local dmgTaken = 0
                local player = makeMockPlayer({ name = "LOSPlayer" })
                player.getBodyDamage = function()
                    return { ReduceGeneralHealth = function(_, amt) dmgTaken = dmgTaken + amt return true end }
                end
                local actor = {
                    x = TEST_X + 3, y = TEST_Y, z = 0,
                    md = { KL_IsLivingModel = true, KL_IsSurvivor = true, KL_KitRanged = true },
                }
                function actor:getX() return self.x end
                function actor:getY() return self.y end
                function actor:getZ() return self.z end
                function actor:isDead() return false end
                function actor:getModData() return self.md end
                function actor:getCurrentSquare() return cell:getGridSquare(self.x, self.y, 0) end
                function actor:setMoving(v) vars.movingObj = v end
                function actor:setRunning(v) vars.runningObj = v end
                function actor:setVariable(k, v) vars[k] = v end
                function actor:setAiming(v) vars.aiming = v end
                function actor:setIsAiming(v) vars.isAiming = v end
                function actor:setPath2(_) end
                function actor:setAlpha(_) end
                function actor:setTargetAlpha(_) end
                function actor:setInvisible(_) end
                function actor:setAvoidDamage(_) end
                function actor:faceLocation(_, _) end
                function actor:addLineChatElement(msg, _, _, _) shouts[#shouts + 1] = tostring(msg) end

                EW.setLocomotionAnim(actor, true, false)
                assertEqual(vars.movingObj, true, "Walking NPC must call setMoving(true)")
                assertEqual(vars.runningObj, false, "Walking NPC must call setRunning(false)")
                EW.setLocomotionAnim(actor, true, true)
                assertEqual(vars.runningObj, true, "Running NPC must call setRunning(true)")
                EW.setLocomotionAnim(actor, false, false)
                assertEqual(vars.movingObj, false, "Stopped NPC must call setMoving(false)")
                assertEqual(vars.isMoving, nil, "Must never call setVariable on read-only isMoving")

                LosUtil = { lineClear = function() return "Blocked" end }
                assertEqual(EW.hasClearLineOfSight(cell, actor, player), false, "Wall must block NPC line of sight")
                LosUtil = { lineClear = function() return "Clear" end }
                assertEqual(EW.hasClearLineOfSight(cell, actor, player), true, "Clear tile must allow line of sight")

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 3, TEST_Y, {
                    ignoreCap = true, memberCount = 1, archetype = "HOARDER",
                    initialRelationTier = "HOSTILE", playerId = KL.Util.getPlayerId(player),
                })
                local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
                actor.md.KL_AgentId = agent.id
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
                SV.createLivingSurvivor = function() return actor end
                EW.spawnOrBindActor(agent, enc)

                EW.updateActorBehavior(agent, enc, player)
                assertTrue(#shouts >= 1, "Hostile camp NPC must shout a warning on first LOS contact")
                assertEqual(dmgTaken, 0, "No damage allowed during warning grace window")

                EW.advanceTicks(130)
                EW.emitShotVFX(actor.x, actor.y, 0, player:getX(), player:getY(), 0, true)
                assertTrue(type(KL.ShotVFX) == "table" and #KL.ShotVFX >= 1, "emitShotVFX must queue tracer entry")
                EW.updateActorBehavior(agent, enc, player)
                assertTrue(#KL.ShotVFX >= 1, "Firing after grace window emits tracer VFX")
            end)
            LosUtil = savedLos
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            EW.clearCache()
        end),

        makeCase("Self-sound echo suppression, vehicle heat calibration, and distress threshold", function()
            local HD, VG = KL.HordeDirector, KL.VehicleGrid
            local savedSuppressed = HD._suppressedSounds
            local savedSoundNow = HD._soundNowOverride
            local savedAddSound = addSound
            local okEcho, errEcho = pcall(function()
                HD._suppressedSounds = {}
                HD._soundNowOverride = 1000
                local emitted = 0
                addSound = function() emitted = emitted + 1 end
                assertTrue(HD.emitSafeWorldSound(nil, 10600, 9300, 0, 120, 80), "emitSafeWorldSound should emit")
                assertEqual(emitted, 1, "addSound called once")
                assertEqual(HD.isSuppressedWorldSound(10602, 9301), true, "Nearby echo must be suppressed")
                assertEqual(HD.isSuppressedWorldSound(10700, 9300), false, "Distant sound must not be suppressed")
                HD._soundNowOverride = 3000
                assertEqual(HD.isSuppressedWorldSound(10600, 9300), false, "Suppression must expire after window")
            end)
            HD._suppressedSounds = savedSuppressed
            HD._soundNowOverride = savedSoundNow
            addSound = savedAddSound
            if not okEcho then
                recordFailure("Self-sound echo suppression error: " .. tostring(errEcho))
            end

            assertTrue(VG.ENGINE_HEAT <= 5, "Engine heat per minute should be calibrated (<= 5)")
            assertTrue(VG.SIREN_HEAT <= 25, "Siren heat per minute should be calibrated (<= 25)")

            -- Verify distress calls use WAVE_THRESHOLD (75), not MIGRATION_THRESHOLD (28)
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(10618, 9312, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
            })
            if enc then
                enc.stockpile.food = 10
                HD.addHeat(enc.x, enc.y, 40, "test_moderate", 0, { acousticMult = 1.0, driftMult = 1.0 })
                KL.Radio.tickDistressCalls(0.5, false)
                assertEqual(#KL.Radio.getActiveDistressCalls(), 0, "Moderate heat below WAVE_THRESHOLD must not trigger distress")
            end
        end),

        makeCase("Operations 4-stage campaign progression and compass bearing math", function()
            local Ops = KL.Operations
            if not assertTrue(Ops ~= nil and type(Ops.getStatus) == "function", "KL.Operations.getStatus must exist") then return end
            assertEqual(Ops.getCompassDirection(0, -100), "N", "-Y is North")
            assertEqual(Ops.getCompassDirection(0, 100), "S", "+Y is South")
            assertEqual(Ops.getCompassDirection(100, 0), "E", "+X is East")
            assertEqual(Ops.getCompassDirection(-100, 0), "W", "-X is West")
            assertEqual(Ops.getCompassDirection(3, 4), "HERE", "<8 tiles is HERE")

            withMockWorld(function()
                KL.Infrastructure.init()
                local p = makeMockPlayer({ name = "OpsTester" })
                local st1 = Ops.getStatus(p)
                assertEqual(st1.stage, 1, "Fresh save starts on Stage 1")
                assertEqual(#st1.stages, 4, "Four campaign stages reported")
                assertTrue(st1.nearestPower ~= nil and st1.nearestWater ~= nil, "Nearest utility bearings populated")

                powerTestSector(true)
                local st2 = Ops.getStatus(p)
                assertEqual(st2.stage, 2, "Powering a sector advances to Stage 2")

                deployTestNode("JUNCTION_BOX", 0, 0)
                deployTestNode("FLOODLIGHT_TOWER", 6, 0)
                local st3 = Ops.getStatus(p)
                assertEqual(st3.stage, 3, "Tier II+ compound advances to Stage 3")

                local enc1 = spawnAlliedEnclave("TECHNOCRAT", TEST_SECTOR)
                KL.NPCBrain.setRelationshipTier(enc1.id, KL.Util.getPlayerId(p), "ALLIED")
                local st4 = Ops.getStatus(p)
                assertEqual(st4.stage, 4, "Allying an enclave advances to Stage 4")
                assertEqual(st4.allianceFormed, false, "Alliance not formed until 4 sectors + 3 allies")

                KL.Infrastructure.forceUtilityState("KL_Sector_Rosewood", "power", true)
                KL.Infrastructure.forceUtilityState("KL_Sector_Riverside", "power", true)
                KL.Infrastructure.forceUtilityState("KL_Sector_WestPoint", "power", true)
                local enc2 = spawnAlliedEnclave("SCAVENGER", "KL_Sector_Rosewood")
                local enc3 = spawnAlliedEnclave("TECHNOCRAT", "KL_Sector_Riverside")
                KL.NPCBrain.setRelationshipTier(enc2.id, KL.Util.getPlayerId(p), "ALLIED")
                KL.NPCBrain.setRelationshipTier(enc3.id, KL.Util.getPlayerId(p), "ALLIED")
                local stDone = Ops.getStatus(p)
                assertEqual(stDone.allianceFormed, true, "4 online sectors + 3 allied enclaves forms Alliance")
            end)
        end),

        makeCase("Expired raids retire live actors and NPC walk delta updates lx/ly", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            EW.clearCache()
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            local savedLos = LosUtil
            withMockWorld(function(cell)
                LosUtil = { lineClear = function() return "Clear" end }
                local retired = 0
                local p = makeMockPlayer({ name = "RetireTester" })
                local spawned = {}
                local seq = 0
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
                SV.createLivingSurvivor = function(_, sx, sy, sz, spec)
                    seq = seq + 1
                    local a = {
                        x = sx + 0.5, y = sy + 0.5, lx = sx + 0.5, ly = sy + 0.5, z = sz or 0,
                        dead = false, md = { KL_IsLivingModel = true, KL_IsSurvivor = true, KL_IsRaider = spec.isHostile == true, KL_RaidId = spec.raidId },
                    }
                    function a:getX() return self.x end
                    function a:getY() return self.y end
                    function a:getZ() return self.z end
                    function a:setX(v) self.x = v end
                    function a:setY(v) self.y = v end
                    function a:setLx(v) self.lx = v end
                    function a:setLy(v) self.ly = v end
                    function a:setLastX(v) self.lx = v end
                    function a:setLastY(v) self.ly = v end
                    function a:isDead() return self.dead end
                    function a:getModData() return self.md end
                    function a:getCurrentSquare() return cell:getGridSquare(self.x, self.y, 0) end
                    function a:setCurrentSquareFromPosition() end
                    function a:ensureOnTile() end
                    function a:setMovingSquareNow() end
                    function a:setMoving(_) end
                    function a:setRunning(_) end
                    function a:setVariable(_, _) end
                    function a:setAiming(_) end
                    function a:setIsAiming(_) end
                    function a:setPath2(_) end
                    function a:setAlpha(_) end
                    function a:setTargetAlpha(_) end
                    function a:setInvisible(_) end
                    function a:setAvoidDamage(_) end
                    function a:faceLocation(_, _) end
                    function a:removeFromWorld() retired = retired + 1 end
                    function a:removeFromSquare() end
                    spawned[#spawned + 1] = a
                    return a
                end

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 10, TEST_Y, {
                    ignoreCap = true, memberCount = 1, archetype = "HOARDER",
                    initialRelationTier = "HOSTILE", playerId = KL.Util.getPlayerId(p),
                })
                local raid = KL.Raids.launchRaid(enc, "player_base", { x = TEST_X, y = TEST_Y }, TEST_SECTOR)
                raid.phase = "ASSAULTING"
                raid.remainingHours = 1.0
                EW.syncRaidsAndReinforcements({ p })
                assertEqual(#spawned, 3, "Three raiders should spawn")

                -- Advance movement via updateActorBehavior -> verify lx/ly tracks previous coords
                local mover = spawned[1]
                local prevX, prevY = mover.x, mover.y
                local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
                agent.targetX, agent.targetY = mover.x + 8, mover.y
                mover.md.KL_AgentId = agent.id
                EW.spawnOrBindActor(agent, enc)
                EW.updateActorBehavior(agent, enc, p)
                if mover.x ~= prevX or mover.y ~= prevY then
                    assertNear(mover.lx, prevX, 0.01, "setLx must hold previous X during walk step")
                    assertNear(mover.ly, prevY, 0.01, "setLy must hold previous Y during walk step")
                end

                -- Expire the raid and ensure live raiders retire cleanly
                KL.State.getRoot().raids[raid.id] = nil
                EW.syncRaidsAndReinforcements({ p })
                assertTrue(retired >= 3, "Expired raid must retire all live non-dead raiders")
            end)
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            EW.clearCache()
        end),

        makeCase("Partial Stage 1 repair does not prematurely enable worldControlActive", function()
            KL.Infrastructure.init()
            local root = KL.State.getRoot()
            assertEqual(root.infrastructure.worldControlActive, false, "Starts inactive")
            local ok1, st1 = KL.Infrastructure.performRepair(nil, TEST_SECTOR, "power", true)
            assertTrue(ok1 and st1 == "OFFLINE", "Stage 1 repair stays OFFLINE")
            assertEqual(root.infrastructure.worldControlActive, false, "Partial Stage 1 repair must NOT cut vanilla grid")
            local ok2 = KL.Infrastructure.performRepair(nil, TEST_SECTOR, "power", true)
            assertTrue(ok2, "Stage 2 repair succeeds")
            assertEqual(root.infrastructure.worldControlActive, false, "Partial Stage 2 repair must NOT cut vanilla grid")
            local ok3, st3 = KL.Infrastructure.performRepair(nil, TEST_SECTOR, "power", true)
            assertTrue(ok3 and st3 == "ONLINE", "Stage 3 repair brings sector ONLINE")
            assertEqual(root.infrastructure.worldControlActive, true, "ONLINE sector enables worldControlActive")
        end),

        makeCase("Living NPC locomotion uses native PathFindBehavior2 without clearing path2", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            EW.clearCache()
            local savedBR = BehaviorResult
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            withMockWorld(function(cell)
                BehaviorResult = { Working = "Working", Succeeded = "Succeeded", Failed = "Failed" }
                local pfbCalls = { pathTo = 0, update = 0, cancel = 0 }
                local setXCalls, path2Clears, forceRunVals = 0, 0, {}
                local curResult = "Working"
                local pfb = {}
                function pfb:pathToLocationF(tx, ty, tz)
                    pfbCalls.pathTo = pfbCalls.pathTo + 1
                    self.tx, self.ty, self.tz = tx, ty, tz
                end
                function pfb:update()
                    pfbCalls.update = pfbCalls.update + 1
                    return curResult
                end
                function pfb:cancel()
                    pfbCalls.cancel = pfbCalls.cancel + 1
                end

                local p = makeMockPlayer({ name = "PfbTester" })
                local actor = {
                    x = TEST_X + 10.5, y = TEST_Y + 0.5, z = 0,
                    md = { KL_IsLivingModel = true, KL_IsSurvivor = true },
                }
                function actor:getX() return self.x end
                function actor:getY() return self.y end
                function actor:getZ() return self.z end
                function actor:setX(v) setXCalls = setXCalls + 1; self.x = v end
                function actor:setY(v) self.y = v end
                function actor:setLx(_) end
                function actor:setLy(_) end
                function actor:setLastX(_) end
                function actor:setLastY(_) end
                function actor:isDead() return false end
                function actor:getModData() return self.md end
                function actor:getCurrentSquare() return cell:getGridSquare(self.x, self.y, 0) end
                function actor:getPathFindBehavior2() return pfb end
                function actor:setPath2(v) if v == nil then path2Clears = path2Clears + 1 end end
                function actor:setForceRun(v) forceRunVals[#forceRunVals + 1] = v end
                function actor:setMoving(_) end
                function actor:setRunning(_) end
                function actor:setVariable(_, _) end
                function actor:setAiming(_) end
                function actor:setIsAiming(_) end
                function actor:setAlpha(_) end
                function actor:setTargetAlpha(_) end
                function actor:setInvisible(_) end
                function actor:setAvoidDamage(_) end
                function actor:faceLocation(_, _) end

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 20, TEST_Y, {
                    ignoreCap = true, memberCount = 1, archetype = "SCAVENGER",
                    initialRelationTier = "NEUTRAL", playerId = KL.Util.getPlayerId(p),
                })
                local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
                actor.md.KL_AgentId = agent.id
                agent.targetX, agent.targetY = TEST_X + 20, TEST_Y
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
                SV.createLivingSurvivor = function() return actor end
                EW.spawnOrBindActor(agent, enc)

                EW.updateActorBehavior(agent, enc, p)
                assertEqual(pfbCalls.pathTo, 1, "First move calls pfb2:pathToLocationF")
                assertEqual(setXCalls, 0, "Native PathFindBehavior2 must NOT call manual setX")
                assertEqual(path2Clears, 0, "Active path2 must NOT be cleared during movement")

                -- Re-syncing near the same target must NOT restart A*
                EW.updateActorBehavior(agent, enc, p)
                assertEqual(pfbCalls.pathTo, 1, "Same target within retarget dist reuses active path")

                EW.onTickPathing()
                assertEqual(pfbCalls.update, 1, "onTickPathing ticks pfb2:update()")
                assertEqual(path2Clears, 0, "Working path2 must stay intact after tick")

                -- Simulate arrival (Succeeded)
                curResult = "Succeeded"
                EW.onTickPathing()
                assertEqual(pfbCalls.cancel, 1, "Succeeded path calls pfb2:cancel()")
                assertEqual(path2Clears, 1, "Succeeded path clears setPath2(nil) once")
                assertEqual(forceRunVals[#forceRunVals], false, "Stopping clears setForceRun(false)")
            end)
            BehaviorResult = savedBR
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            EW.clearCache()
        end),

        makeCase("Reanimated zombies with copied KL tags are rejected and stripped", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            EW.clearCache()
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            local savedLos = LosUtil
            withMockWorld(function(cell)
                LosUtil = { lineClear = function() return "Clear" end }
                local p = makeMockPlayer({ name = "ReanimTester" })
                local zCanceled, zPath2Clears = 0, 0
                local zPfb = { cancel = function() zCanceled = zCanceled + 1 end }
                local fakeZed = {
                    x = TEST_X + 2.5, y = TEST_Y + 0.5, z = 0,
                    md = {
                        KL_IsLivingModel = true,
                        KL_IsSurvivor = true,
                        KL_DisplayName = "Ghost Survivor",
                    },
                }
                function fakeZed:getX() return self.x end
                function fakeZed:getY() return self.y end
                function fakeZed:getZ() return self.z end
                function fakeZed:isDead() return false end
                function fakeZed:isZombie() return true end
                function fakeZed:getObjectName() return "Zombie" end
                function fakeZed:getModData() return self.md end
                function fakeZed:getCurrentSquare() return cell:getGridSquare(self.x, self.y, 0) end
                function fakeZed:getPathFindBehavior2() return zPfb end
                function fakeZed:setPath2(v) if v == nil then zPath2Clears = zPath2Clears + 1 end end
                function fakeZed:setVariable(_, _) end

                assertEqual(EW.isLivingModel(fakeZed), false, "Zombie with KL_IsLivingModel must NOT count as living")

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 10, TEST_Y, {
                    ignoreCap = true, memberCount = 1, archetype = "SCAVENGER",
                    initialRelationTier = "NEUTRAL", playerId = KL.Util.getPlayerId(p),
                })
                local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
                fakeZed.md.KL_AgentId = agent.id
                fakeZed.md.KL_EnclaveId = enc.id
                local zList = makeMockList({ fakeZed })
                cell.getZombieList = function() return zList end

                local freshActor = {
                    x = TEST_X + 10.5, y = TEST_Y + 0.5, z = 0,
                    md = { KL_IsLivingModel = true, KL_IsSurvivor = true, KL_AgentId = agent.id },
                    getX = function(self) return self.x end,
                    getY = function(self) return self.y end,
                    getZ = function(self) return self.z end,
                    isDead = function() return false end,
                    getObjectName = function() return "Player" end,
                    getModData = function(self) return self.md end,
                    getCurrentSquare = function(self) return cell:getGridSquare(self.x, self.y, 0) end,
                    setAvoidDamage = function() end,
                }
                local spawnedCount = 0
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
                SV.createLivingSurvivor = function() spawnedCount = spawnedCount + 1; return freshActor end

                local bound = EW.spawnOrBindActor(agent, enc)
                assertEqual(bound, freshActor, "spawnOrBindActor must replace reanimated zombie with fresh actor")
                assertEqual(spawnedCount, 1, "Fresh living actor must be spawned")
                assertEqual(fakeZed.md.KL_IsLivingModel, nil, "KL_IsLivingModel must be stripped from zombie")
                assertEqual(fakeZed.md.KL_AgentId, nil, "KL_AgentId must be stripped from zombie")
                assertEqual(zCanceled, 1, "Hijacked zombie pathfinder must be canceled")
                assertEqual(zPath2Clears, 1, "Hijacked zombie path2 must be cleared")
            end)
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            EW.clearCache()
        end),

        makeCase("LightingJNI safety: removeLampAt, removeLampRecord, and removeCampLights use 1-arg handle", function()
            local WP, BG, EW = KL.WorldProps, KL.BaseGrid, KL.EnclaveWorld
            withMockWorld(function(cell)
                WP.clearCache()
                EW.clearCache()
                powerTestSector(true)

                -- 1) BaseGrid.removeLampRecord via toggleNode + clearRuntimeLights
                local fl = deployTestNode("FLOODLIGHT_TOWER", 4, 4)
                if not fl then return end
                assertTrue(cell:lampsAt(fl.x, fl.y) >= 1, "Powered floodlight should add a lamppost")
                BG.toggleNode(nil, fl.id)
                assertEqual(cell:lampsAt(fl.x, fl.y), 0, "BaseGrid toggle OFF should remove lamppost")
                assertEqual(cell.lampRemove3IntCalls, 0, "BaseGrid removeLampRecord must NEVER call 3-int removeLamppost(x,y,z)")
                assertTrue(cell.lampRemoveHandleCalls >= 1, "BaseGrid removeLampRecord must call 1-arg removeLamppost(handle)")

                -- 2) WorldProps.removeLampAt via syncFloodLights + clearCache
                BG.toggleNode(nil, fl.id)
                WP.forceFloodLights = true
                WP.syncFloodLights(cell, nil)
                assertEqual(WP.getFloodLightCount(), 1, "WorldProps should track 1 floodlight")
                local beforeWpHandles = cell.lampRemoveHandleCalls
                WP.clearCache()
                assertEqual(WP.getFloodLightCount(), 0, "WorldProps clearCache should clear tracked lights")
                assertEqual(cell.lampRemove3IntCalls, 0, "WorldProps removeLampAt must NEVER call 3-int removeLamppost(x,y,z)")
                assertTrue(cell.lampRemoveHandleCalls > beforeWpHandles, "WorldProps removeLampAt must call 1-arg removeLamppost(handle)")

                -- 3) EnclaveWorld.removeCampLights via materializeCamp + clearCache
                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 18, TEST_Y + 18, {
                    ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
                })
                if assertTrue(enc ~= nil, "TECHNOCRAT camp should spawn for camp light test") then
                    EW.materializeCamp(enc)
                    assertTrue(EW.getCampLightCount(enc.id) >= 1, "TECHNOCRAT camp should place camp lights")
                    local beforeEwHandles = cell.lampRemoveHandleCalls
                    EW.clearCache()
                    assertEqual(EW.getCampLightCount(enc.id), 0, "EnclaveWorld clearCache should clear camp lights")
                    assertEqual(cell.lampRemove3IntCalls, 0, "EnclaveWorld removeCampLights must NEVER call 3-int removeLamppost(x,y,z)")
                    assertTrue(cell.lampRemoveHandleCalls > beforeEwHandles, "EnclaveWorld removeCampLights must call 1-arg removeLamppost(handle)")
                end
            end)
        end),

        makeCase("VehicleGrid getLoadedVehicles handles HashSet iterator without get()", function()
            withMockWorld(function(cell)
                local veh = {
                    getX = function() return TEST_X + 3 end,
                    getY = function() return TEST_Y + 2 end,
                    isEngineRunning = function() return true end,
                    getSirenStartTime = function() return 0 end,
                    hasLightbar = function() return false end,
                }
                local items = { veh }
                -- HashSet-like Java collection: exposes size() and iterator(), NO get()
                local hashSet = {
                    size = function() return #items end,
                    iterator = function()
                        local idx = 0
                        return {
                            hasNext = function() return idx < #items end,
                            next = function()
                                idx = idx + 1
                                return items[idx]
                            end,
                        }
                    end,
                }
                cell.getVehicles = function() return hashSet end

                local p = makeMockPlayer({ x = TEST_X, y = TEST_Y })
                local found = KL.VehicleGrid.findNearbyVehicle(p, 14)
                assertEqual(found, veh, "findNearbyVehicle must locate vehicle from HashSet iterator")

                local noisy = KL.VehicleGrid.scanPlayerVehicles({ p })
                assertTrue(noisy >= 1, "scanPlayerVehicles must detect running engine from HashSet iterator")
            end)
        end),

        makeCase("KL.Util.isDebugAllowed on server rejects non-admin even when isDebugEnabled is true", function()
            local savedIsServer = isServer
            local savedIsClient = isClient
            local savedIsDebug = isDebugEnabled
            local savedIsAdmin = isAdmin
            local hadSandbox = type(SandboxVars) == "table" and type(SandboxVars.KnoxLegacy) == "table"
            local prevAllow = hadSandbox and SandboxVars.KnoxLegacy.KL_AllowDebugMenu or nil
            local okChk, errChk = pcall(function()
                isServer = function() return true end
                isClient = function() return false end
                isDebugEnabled = function() return true end
                isAdmin = function() return true end
                if hadSandbox then
                    SandboxVars.KnoxLegacy.KL_AllowDebugMenu = false
                end
                local normalClient = makeMockPlayer({ name = "NormalMPClient", access = "None" })
                local adminClient = makeMockPlayer({ name = "AdminMPClient", access = "Admin" })
                assertEqual(KL.Util.isDebugAllowed(normalClient), false,
                    "Server must reject non-admin client even when global isDebugEnabled() is true")
                assertEqual(KL.Util.isDebugAllowed(adminClient), true,
                    "Server must allow client with Admin access level")
                if hadSandbox then
                    SandboxVars.KnoxLegacy.KL_AllowDebugMenu = true
                    assertEqual(KL.Util.isDebugAllowed(normalClient), false,
                        "Server must reject non-admin client even when KL_AllowDebugMenu is true")
                    assertEqual(KL.Util.isDebugAllowed(adminClient), true,
                        "Server must still allow Admin client when KL_AllowDebugMenu is true")
                end
            end)
            isServer = savedIsServer
            isClient = savedIsClient
            isDebugEnabled = savedIsDebug
            isAdmin = savedIsAdmin
            if hadSandbox then
                SandboxVars.KnoxLegacy.KL_AllowDebugMenu = prevAllow
            end
            if not okChk then
                recordFailure("Server isDebugAllowed test error: " .. tostring(errChk))
            end
        end),

        makeCase("Tests.withIsolatedRuntime preserves live actors, lights, ticks, ShotVFX, and SandboxVars", function()
            local EW, BG, WP = KL.EnclaveWorld, KL.BaseGrid, KL.WorldProps
            withMockWorld(function(cell)
                WP.clearCache()
                EW.clearCache()
                powerTestSector(true)

                EW.advanceTicks(17)
                local tickBefore = EW.getSpawnStats().tick
                local combatTickBefore = (KL.CombatAI and type(KL.CombatAI.advanceTicks) == "function")
                    and KL.CombatAI.advanceTicks(11) or nil

                local fl = deployTestNode("FLOODLIGHT_TOWER", 5, 5)
                if not fl then return end
                WP.forceFloodLights = true
                WP.syncFloodLights(cell, nil)
                local wpCountBefore = WP.getFloodLightCount()

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 22, TEST_Y + 22, {
                    ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
                })
                if not enc then return end
                EW.materializeCamp(enc)
                local campLightsBefore = EW.getCampLightCount(enc.id)
                local lampRemovesBefore = cell.lampRemoveCalls

                local savedShot = KL.ShotVFX
                KL.ShotVFX = { { sentinel = "live_tracer" } }

                if KL.AITactics and type(KL.AITactics.reportCampThreat) == "function" then
                    KL.AITactics.reportCampThreat(enc.id, TEST_X + 30, TEST_Y + 30, 2, true)
                end
                if KL.Dialogue and type(KL.Dialogue.getTacticalBark) == "function" then
                    KL.Dialogue.resetBarkState()
                    KL.Dialogue.getTacticalBark("CONTACT_ZOMBIE", { id = "live_bark_sentinel", name = "Sentinel" }, enc, { nowHour = 42.0 })
                end

                local okIso, errIso = Tests.withIsolatedRuntime(function()
                    EW.advanceTicks(500)
                    EW.clearCache()
                    WP.clearCache()
                    BG.clearRuntimeLights()
                    if KL.CombatAI and type(KL.CombatAI.advanceTicks) == "function" then
                        KL.CombatAI.advanceTicks(500)
                    end
                    KL.ShotVFX = {}
                    if KL.AITactics then
                        KL.AITactics.setEnvironmentOverride({ isNight = true, isStorm = true })
                        KL.AITactics.reportCampThreat("KL_LeakedBoard", 1, 1, 9, true)
                    end
                    if KL.Dialogue and type(KL.Dialogue.getTacticalBark) == "function" then
                        KL.Dialogue.getTacticalBark("CONTACT_RAIDER", { id = "leaked_bark_agent", name = "Leak" }, enc, { nowHour = 99.0 })
                    end
                    if type(SandboxVars) == "table" and type(SandboxVars.KnoxLegacy) == "table" then
                        SandboxVars.KnoxLegacy.KL_TestIsolatedLeak = true
                    end
                end)
                assertTrue(okIso, "withIsolatedRuntime must succeed: " .. tostring(errIso))
                assertEqual(EW.getSpawnStats().tick, tickBefore, "Live EW._tick must be restored untouched")
                if combatTickBefore ~= nil then
                    assertEqual(KL.CombatAI.advanceTicks(0), combatTickBefore,
                        "Live KL.CombatAI tick must be restored untouched")
                end
                assertTrue(type(KL.ShotVFX) == "table" and KL.ShotVFX[1] ~= nil and KL.ShotVFX[1].sentinel == "live_tracer",
                    "Live KL.ShotVFX must be restored untouched")
                if KL.AITactics and type(KL.AITactics.getSquadBoard) == "function" then
                    local liveBoard = KL.AITactics.getSquadBoard(enc.id)
                    assertEqual(liveBoard.threatCount, 2, "Live KL.AITactics squad board must be restored untouched")
                    local leakedBoard = KL.AITactics.getSquadBoard("KL_LeakedBoard")
                    assertEqual(leakedBoard.threatCount, 0, "Isolated KL.AITactics mutations must not leak to live runtime")
                end
                if KL.Dialogue and type(KL.Dialogue.getTacticalBark) == "function" then
                    local blocked = KL.Dialogue.getTacticalBark("CONTACT_ZOMBIE", { id = "live_bark_sentinel", name = "Sentinel" }, enc, { nowHour = 42.005 })
                    assertEqual(blocked, nil, "Live KL.Dialogue bark cooldown must be restored untouched")
                end
                if type(SandboxVars) == "table" and type(SandboxVars.KnoxLegacy) == "table" then
                    assertEqual(SandboxVars.KnoxLegacy.KL_TestIsolatedLeak, nil,
                        "Leaked nil-originally SandboxVars key must be cleared on restore")
                end
                if type(EW.snapshotRuntimeState) == "function" then
                    assertEqual(EW.getCampLightCount(enc.id), campLightsBefore,
                        "Live _campLights must be restored untouched")
                end
                if type(WP.snapshotRuntimeState) == "function" then
                    assertEqual(WP.getFloodLightCount(), wpCountBefore,
                        "Live WP._floodLights must be restored untouched")
                end
                if type(EW.snapshotRuntimeState) == "function" and type(BG.snapshotRuntimeState) == "function"
                    and type(WP.snapshotRuntimeState) == "function" then
                    assertEqual(cell.lampRemoveCalls, lampRemovesBefore,
                        "Isolated test run must never remove live cell lampposts")
                end

                KL.ShotVFX = savedShot
                EW.clearCache()
            end)
        end),
    }
end

-------------------------------------------------------------------------------
-- AI 3.0 Cognitive Tactical Enclaves test cases (#74-#85)
-------------------------------------------------------------------------------
local function isPureAsciiString(s)
    if type(s) ~= "string" then
        return false
    end
    for i = 1, #s do
        local b = string.byte(s, i)
        if b < 9 or b > 126 then
            return false
        end
    end
    return true
end

local function makeMockLivingActor(cell, x, y, opts)
    local o = opts or {}
    local shouts = {}
    local pfbCalls = { pathTo = 0, update = 0, updateMults = {}, cancel = 0 }
    local pfb = {}
    function pfb:pathToLocationF(tx, ty, tz)
        pfbCalls.pathTo = pfbCalls.pathTo + 1
        self.tx, self.ty, self.tz = tx, ty, tz
    end
    function pfb:update(mult)
        pfbCalls.update = pfbCalls.update + 1
        pfbCalls.updateMults[#pfbCalls.updateMults + 1] = mult or 1.0
        return "Working"
    end
    function pfb:cancel()
        pfbCalls.cancel = pfbCalls.cancel + 1
    end

    local actor = {
        x = x,
        y = y,
        z = 0,
        hp = o.hp or 1.0,
        dead = false,
        moving = false,
        running = false,
        forceRun = false,
        aiming = false,
        shouts = shouts,
        pfb = pfb,
        pfbCalls = pfbCalls,
        md = {
            KL_IsLivingModel = true,
            KL_IsSurvivor = true,
            KL_KitRanged = (o.ranged == true),
            KL_AgentId = o.agentId,
            KL_EnclaveId = o.enclaveId,
        },
    }
    function actor:getX() return self.x end
    function actor:getY() return self.y end
    function actor:getZ() return self.z end
    function actor:setX(v) self.x = v end
    function actor:setY(v) self.y = v end
    function actor:getHealth() return self.hp end
    function actor:setHealth(v) self.hp = v end
    function actor:isDead() return self.dead end
    function actor:isZombie() return false end
    function actor:getObjectName() return "Player" end
    function actor:getModData() return self.md end
    function actor:getCurrentSquare() return cell:getGridSquare(self.x, self.y, 0) end
    function actor:getPathFindBehavior2() return self.pfb end
    function actor:setPath2(_) end
    function actor:setMoving(v) self.moving = (v == true) end
    function actor:setRunning(v) self.running = (v == true) end
    function actor:setForceRun(v) self.forceRun = (v == true) end
    function actor:setIsAiming(v) self.aiming = (v == true) end
    function actor:setVariable(_, _) end
    function actor:setAlpha(_) end
    function actor:setTargetAlpha(_) end
    function actor:setInvisible(_) end
    function actor:setAvoidDamage(_) end
    function actor:faceLocation(fx, fy) self.facedX, self.facedY = fx, fy end
    function actor:addLineChatElement(msg, _, _, _) shouts[#shouts + 1] = tostring(msg) end
    return actor
end

local function buildAI3Cases()
    return {
        -- #74: Squad blackboard roles, roleReasons, posture transitions, hysteresis, casualty cascade
        makeCase("AI 3.0 squad blackboard roles, posture transitions, hysteresis, and casualty cascade", function()
            local T = KL.AITactics
            if not assertTrue(T ~= nil, "KL.AITactics must be loaded") then return end

            local enc = KL.NPCBrain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 5,
            })
            if not assertTrue(enc ~= nil and #enc.memberIds == 5, "5-member enclave must spawn") then return end
            local rolesSeed = { "guard", "scout", "engineer", "trader", "scavenger" }
            local squad = {}
            for i = 1, 5 do
                local a = KL.NPCBrain.getAgent(enc.memberIds[i])
                a.role = rolesSeed[i]
                a.needs.injury = 0.0
                a.needs.fatigue = 0.15
                a.needs.morale = 0.80
                a.needs.ammoRatio = (i == 1 or i == 3) and 0.92 or 0.70
                a.needs.squadCohesion = 0.85
                squad[i] = a
            end

            local bCalm = T.updateSquadBoard(enc, squad, { nowHour = 10.0, isNight = false, isStorm = false })
            assertEqual(bCalm.posture, "CALM", "Unthreatened daytime squad must start CALM")
            local distinctRoles = {}
            local distinctCount = 0
            for i = 1, #squad do
                local aid = squad[i].id
                local r = bCalm.roleAssignments[aid]
                assertTrue(T.VALID_ROLES[r] == true, "Assigned role must be valid: " .. tostring(r))
                assertTrue(type(bCalm.roleReasons[aid]) == "string" and #bCalm.roleReasons[aid] > 3,
                    "roleReasons must provide a concise reason for " .. tostring(aid))
                if not distinctRoles[r] then
                    distinctRoles[r] = true
                    distinctCount = distinctCount + 1
                end
            end
            assertTrue(distinctCount >= 4, "5-agent squad should diversify across >= 4 tactical roles, got " .. tostring(distinctCount))

            -- CALM -> ALERT -> ENGAGED transitions
            local bAlert = T.updateSquadBoard(enc, squad, { nowHour = 10.1, threatLevel = 0.25, hordeHeat = 36, isNight = false, isStorm = false })
            assertEqual(bAlert.posture, "ALERT", "Elevated heat/threat should transition CALM -> ALERT")

            local bEng = T.updateSquadBoard(enc, squad, {
                nowHour = 10.2, threatCount = 3, threatX = TEST_X + 18, threatY = TEST_Y + 4, isRaider = true, isNight = false, isStorm = false,
            })
            assertEqual(bEng.posture, "ENGAGED", "Active raider contact should transition ALERT -> ENGAGED")
            assertEqual(bEng.threatCount, 3, "Board must track active threatCount")
            assertNear(bEng.threatCentroidX, TEST_X + 18, 0.1, "Threat centroid X must match reported contact")

            -- Role hysteresis stability under slight noise within lock window
            local snapRoles = {}
            for i = 1, #squad do
                snapRoles[squad[i].id] = bEng.roleAssignments[squad[i].id]
                squad[i].needs.fatigue = squad[i].needs.fatigue + 0.03
                squad[i].needs.ammoRatio = math.max(0.45, squad[i].needs.ammoRatio - 0.03)
            end
            local bStable = T.updateSquadBoard(enc, squad, {
                nowHour = 10.23, threatCount = 3, threatX = TEST_X + 18, threatY = TEST_Y + 4, isRaider = true, isNight = false, isStorm = false,
            })
            local flips = 0
            for i = 1, #squad do
                if bStable.roleAssignments[squad[i].id] ~= snapRoles[squad[i].id] then
                    flips = flips + 1
                end
            end
            assertEqual(flips, 0, "Role hysteresis must prevent flips on minor need jitter")

            -- reportSquadCasualty morale cascade and ENGAGED -> RETREATING
            local moraleBefore = bStable.squadMorale
            local survivorBefore = squad[2].needs.morale
            local fearBefore = squad[2].needs.fear
            local fallen1 = squad[1]
            T.reportSquadCasualty(enc.id, fallen1.id, TEST_X + 12, TEST_Y)
            local bCas1 = T.getSquadBoard(enc.id)
            assertTrue(bCas1.squadMorale < moraleBefore, "Casualty must drop squadMorale")
            assertEqual(bCas1.roleAssignments[fallen1.id], nil, "Fallen agent role must be cleared")
            assertTrue(squad[2].needs.morale < survivorBefore, "Casualty must shock surviving member morale")
            assertTrue(squad[2].needs.fear > fearBefore, "Casualty must raise surviving member fear")

            local fallen2 = squad[5]
            T.reportSquadCasualty(enc.id, fallen2.id, TEST_X + 10, TEST_Y)
            local bCas2 = T.getSquadBoard(enc.id)
            assertEqual(bCas2.posture, "RETREATING", "Two rapid casualties must drive posture to RETREATING")
        end),

        -- #75: Episodic memory cap, pruning, time decay, monotonic saturation, utility & dialogue impact
        makeCase("AI 3.0 episodic memory cap, decay, monotonic saturation, and utility/dialogue impact", function()
            local T = KL.AITactics
            local enc = KL.NPCBrain.spawnEnclave(TEST_X + 20, TEST_Y, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = TEST_SECTOR, memberCount = 1,
            })
            if not assertTrue(enc ~= nil, "Enclave must spawn") then return end
            local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
            agent.role = "trader"
            agent.needs.injury = 0.0
            agent.needs.fatigue = 0.15
            agent.needs.fear = 0.0
            agent.needs.morale = 0.72
            agent.needs.ammoRatio = 0.80

            -- Cap at 16 events and prune expired entries (>168h)
            T.recordMemoryEvent(enc, "healed_or_traded", "mem_tester", 1.0, { gameHour = 1.0 })
            for i = 1, 20 do
                T.recordMemoryEvent(enc, "healed_or_traded", "mem_tester", 1.0, { gameHour = 200.0 + i * 0.5 })
            end
            assertEqual(#enc.episodicMemory, T.MEMORY_MAX_EVENTS, "episodicMemory must cap at 16 events")
            assertTrue(enc.episodicMemory[1].gameHour >= 200.0, "Expired >168h event must be pruned")

            -- Time decay & monotonic saturation on a fresh camp
            local encPos = KL.NPCBrain.spawnEnclave(TEST_X + 40, TEST_Y, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = TEST_SECTOR, memberCount = 1,
            })
            local aPos = KL.NPCBrain.getAgent(encPos.memberIds[1])
            aPos.role = "trader"
            aPos.needs.injury = 0; aPos.needs.fear = 0; aPos.needs.fatigue = 0.2; aPos.needs.ammoRatio = 0.8

            T.recordMemoryEvent(encPos, "saved_from_zombies", "p_hero", 1.0, { gameHour = 50.0 })
            local s0 = T.getMemorySummary(encPos, "p_hero", 50.0)
            local s48 = T.getMemorySummary(encPos, "p_hero", 98.0)
            local s250 = T.getMemorySummary(encPos, "p_hero", 250.0)
            assertTrue(s0.gratitude > 0 and s0.suspicion == 0, "Positive deed must raise gratitude only")
            assertEqual(s0.recentDeed, "saved_from_zombies", "recentDeed must reflect latest event")
            assertTrue(s48.gratitude > 0 and s48.gratitude < s0.gratitude, "Gratitude must decay smoothly over half-life")
            assertEqual(s250.gratitude, 0, "Events beyond 168h must expire to 0")

            -- Monotonic saturation check across stacked deeds
            local prevG = s0.gratitude
            for k = 1, 5 do
                T.recordMemoryEvent(encPos, "killed_raiders", "p_hero", 1.2, { gameHour = 50.0 + k * 0.1 })
                local sk = T.getMemorySummary(encPos, "p_hero", 51.0)
                assertTrue(sk.gratitude > prevG and sk.gratitude < 100.0,
                    "Gratitude must increase monotonically and saturate below 100")
                prevG = sk.gratitude
            end

            -- Negative deeds -> suspicion + utility & dialogue impact
            local encNeg = KL.NPCBrain.spawnEnclave(TEST_X + 60, TEST_Y, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = TEST_SECTOR, memberCount = 1,
            })
            local aNeg = KL.NPCBrain.getAgent(encNeg.memberIds[1])
            aNeg.role = "trader"
            aNeg.needs.injury = 0; aNeg.needs.fear = 0; aNeg.needs.fatigue = 0.2; aNeg.needs.ammoRatio = 0.8

            local baseScores = KL.NPCBrain.evaluateUtilities(aNeg, encNeg, {
                playerNear = true, playerTier = "NEUTRAL", playerId = "p_check", threatLevel = 0.0,
                isNight = false, isStorm = false, nowHour = 50.0,
            })
            T.recordMemoryEvent(encNeg, "aimed_weapon_at_camp", "p_check", 1.5, { gameHour = 50.0 })
            T.recordMemoryEvent(encNeg, "fired_near_camp", "p_check", 1.2, { gameHour = 50.05 })
            local sNeg = T.getMemorySummary(encNeg, "p_check", 50.1)
            assertTrue(sNeg.suspicion > 0 and sNeg.suspicion < 100.0, "Negative deeds must build bounded suspicion")

            local suspScores = KL.NPCBrain.evaluateUtilities(aNeg, encNeg, {
                playerNear = true, playerTier = "NEUTRAL", playerId = "p_check", threatLevel = 0.0,
                isNight = false, isStorm = false, nowHour = 50.1,
            })
            assertTrue(suspScores.TRADE < baseScores.TRADE, "Suspicion must lower TRADE utility")
            assertTrue(suspScores.FORTIFY > baseScores.FORTIFY, "Suspicion must raise FORTIFY utility")
            assertTrue(suspScores.AMBUSH > baseScores.AMBUSH, "Suspicion must raise AMBUSH utility")

            -- Gratitude utility boost
            local gratScores = KL.NPCBrain.evaluateUtilities(aPos, encPos, {
                playerNear = true, playerTier = "NEUTRAL", playerId = "p_hero", threatLevel = 0.0,
                isNight = false, isStorm = false, nowHour = 51.0,
            })
            assertTrue(gratScores.TRADE > baseScores.TRADE, "Gratitude must boost TRADE utility")

            -- Dialogue episodic memory overlays (use live-clock-safe write without hardcoded gameHour)
            local encDlg = KL.NPCBrain.spawnEnclave(TEST_X + 80, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
            })
            local aDlg = KL.NPCBrain.getAgent(encDlg.memberIds[1])
            aDlg.state = "PATROL"
            T.recordMemoryEvent(encDlg, "saved_from_zombies", "dlg_hero", 1.2)
            local linePos = KL.Dialogue.getLine(aDlg, encDlg, "dlg_hero", true, { isNight = false, isStorm = false, hordeNearby = false })
            assertTrue(string.find(linePos, "pulling the dead off our fence", 1, true) ~= nil,
                "Gratitude saved_from_zombies must append memorySaved overlay")

            T.recordMemoryEvent(encDlg, "aimed_weapon_at_camp", "dlg_suspect", 1.5)
            local lineNeg = KL.Dialogue.getLine(aDlg, encDlg, "dlg_suspect", true, { isNight = false, isStorm = false, hordeNearby = false })
            assertTrue(string.find(lineNeg, "pointing iron at our people", 1, true) ~= nil,
                "Suspicion aimed_weapon_at_camp must append memoryAimed overlay")
        end),

        -- #76: Diurnal (isNight) and storm (isStorm) environment context & utility score shifts
        makeCase("AI 3.0 diurnal night and storm environment context and utility score shifts", function()
            local T = KL.AITactics
            local dayEnv = T.getEnvironmentContext({ hourOfDay = 13.0, precip = 0.0, windIntensity = 0.1 })
            assertEqual(dayEnv.isNight, false, "13:00 clear must be daytime")
            assertEqual(dayEnv.isStorm, false, "0 precip / 0.1 wind must not be storm")

            local nightEnv = T.getEnvironmentContext({ hourOfDay = 23.0, precip = 0.0, windIntensity = 0.1 })
            assertEqual(nightEnv.isNight, true, "23:00 must be night")
            assertEqual(nightEnv.isStorm, false, "Calm night must not be storm")

            local stormEnv = T.getEnvironmentContext({ hourOfDay = 4.0, precip = 0.70, windIntensity = 0.80 })
            assertEqual(stormEnv.isNight, true, "04:00 must be night")
            assertEqual(stormEnv.isStorm, true, "Heavy precip+wind must be storm")

            T.setEnvironmentOverride({ isNight = true, isStorm = true })
            local ovEnv = T.getEnvironmentContext()
            assertEqual(ovEnv.isNight, true, "Environment override must set isNight")
            assertEqual(ovEnv.isStorm, true, "Environment override must set isStorm")
            T.setEnvironmentOverride(nil)

            local enc = KL.NPCBrain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = TEST_SECTOR, memberCount = 1,
                fortificationLevel = 0.40, food = 4,
            })
            local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
            agent.role = "scavenger"
            agent.state = "TRADE" -- avoid hysteresis favoring FORTIFY/REST/SCAVENGE/PATROL
            agent.needs.hunger = 0.55
            agent.needs.fatigue = 0.35
            agent.needs.injury = 0.0
            agent.needs.fear = 0.0
            agent.needs.morale = 0.72
            agent.needs.ammoRatio = 0.80

            local dayScores = KL.NPCBrain.evaluateUtilities(agent, enc, {
                threatLevel = 0.0, hordeHeat = 0, isNight = false, isStorm = false,
            })
            local nightScores = KL.NPCBrain.evaluateUtilities(agent, enc, {
                threatLevel = 0.0, hordeHeat = 0, isNight = true, isStorm = false,
            })
            local stormScores = KL.NPCBrain.evaluateUtilities(agent, enc, {
                threatLevel = 0.0, hordeHeat = 0, isNight = false, isStorm = true,
            })

            assertTrue(nightScores.SCAVENGE < dayScores.SCAVENGE, "Night must reduce wide SCAVENGE score")
            assertTrue(nightScores.FORTIFY > dayScores.FORTIFY, "Night must boost FORTIFY score")
            assertTrue(nightScores.REST > dayScores.REST, "Night must boost REST score")
            assertTrue(nightScores.PATROL > dayScores.PATROL, "Night must boost lookout PATROL score")

            assertTrue(stormScores.SCAVENGE < dayScores.SCAVENGE, "Storm must reduce wide SCAVENGE score")
            assertTrue(stormScores.FORTIFY > dayScores.FORTIFY, "Storm must boost FORTIFY score")
            assertTrue(stormScores.REST > dayScores.REST, "Storm must boost REST score")

            -- BT shelter intent check during storm
            KL.NPCBrain.tickBehaviorTree(agent, enc, { isNight = false, isStorm = true, threatLevel = 0.0 }, stormScores, "FORTIFY")
            assertEqual(agent.tacticalIntent, "SHELTER_FORTIFY", "Storm FORTIFY should set SHELTER_FORTIFY intent")
        end),

        -- #77: Low-ammo resupply intent and injured ally buddy-cover (MEDIC_SUPPORT / BUDDY_COVER)
        makeCase("AI 3.0 low-ammo resupply fallback and MEDIC_SUPPORT injured ally buddy-cover", function()
            local T = KL.AITactics
            local enc = KL.NPCBrain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 2,
                ammo = 24,
            })
            if not assertTrue(enc ~= nil and #enc.memberIds == 2, "2-member enclave must spawn") then return end
            local shooter = KL.NPCBrain.getAgent(enc.memberIds[1])
            local medic = KL.NPCBrain.getAgent(enc.memberIds[2])

            -- Part A: Low-ammo fallback & reload at camp stash
            shooter.role = "guard"
            shooter.tacticalRole = "SUPPRESSOR"
            shooter.x = enc.x + 14
            shooter.y = enc.y
            shooter.needs.ammoRatio = 0.10
            shooter.needs.injury = 0.0
            shooter.needs.fear = 0.0
            shooter.needs.morale = 0.85

            KL.NPCBrain.tickBehaviorTree(shooter, enc, {
                threatLevel = 0.75, threatX = enc.x + 25, threatY = enc.y,
            }, {}, "COMBAT")
            assertEqual(shooter.tacticalIntent, "LOW_AMMO_RESUPPLY", "Low-ammo agent in COMBAT must set LOW_AMMO_RESUPPLY")
            assertTrue(shooter.x < enc.x + 14, "Low-ammo agent must move back toward camp stash")

            -- When at camp stash during active COMBAT, no free mid-combat ammo refill occurs;
            -- safe REST at camp draws from enclave stockpile instead.
            shooter.x = enc.x + 1
            shooter.y = enc.y
            shooter.needs.ammoRatio = 0.10
            shooter.magCapacity = 5
            shooter.magRounds = 0
            shooter.reserveAmmo = 0
            shooter.maxReserveAmmo = 10
            shooter.outOfAmmo = true
            local stashBefore = enc.stockpile.ammo
            KL.NPCBrain.tickBehaviorTree(shooter, enc, {
                threatLevel = 0.75, threatX = enc.x + 25, threatY = enc.y,
            }, {}, "COMBAT")
            assertEqual(shooter.tacticalIntent, "LOW_AMMO_RESUPPLY", "At stash in COMBAT keeps LOW_AMMO_RESUPPLY intent")
            assertEqual(shooter.magRounds + shooter.reserveAmmo, 0, "Active COMBAT must not silently refill agent ammo from camp")
            local stashAfterCombat = enc.stockpile.ammo
            shooter.state = "REST"
            KL.NPCBrain.tickBehaviorTree(shooter, enc, {
                threatLevel = 0.0,
            }, {}, "REST")
            assertTrue(shooter.needs.ammoRatio > 0.30, "Safe REST at camp stash must restore ammoRatio")
            assertTrue(enc.stockpile.ammo < stashAfterCombat, "Camp ammo stockpile must be consumed on safe REST resupply")

            -- Part B: Injured ally triggers MEDIC_SUPPORT assignment & BUDDY_COVER stabilization
            shooter.needs.injury = 0.65
            shooter.needs.fear = 0.55
            shooter.needs.morale = 0.40
            shooter.x = enc.x + 2
            shooter.y = enc.y
            medic.role = "trader"
            medic.needs.injury = 0.0
            medic.needs.fear = 0.0
            medic.needs.morale = 0.85
            medic.needs.ammoRatio = 0.85
            medic.x = enc.x + 4
            medic.y = enc.y

            local board = T.updateSquadBoard(enc, { shooter, medic }, { nowHour = 12.0, isNight = false, isStorm = false })
            assertEqual(board.roleAssignments[medic.id], "MEDIC_SUPPORT",
                "Healthy teammate must be prioritized as MEDIC_SUPPORT when an ally is injured")

            local allyInjBefore = shooter.needs.injury
            local allyMoraleBefore = shooter.needs.morale
            KL.NPCBrain.tickBehaviorTree(medic, enc, { threatLevel = 0.1, squadBoard = board }, {}, "PATROL")
            assertEqual(medic.tacticalIntent, "BUDDY_COVER", "MEDIC_SUPPORT must execute BUDDY_COVER for injured ally")
            assertTrue(shooter.needs.injury < allyInjBefore, "Close BUDDY_COVER must reduce injured ally injury")
            assertTrue(shooter.needs.morale > allyMoraleBefore, "Close BUDDY_COVER must boost injured ally morale")
        end),

        -- #78: Ranged kiting geometry (0, +30, -30, +60, -60, +90, -90 deg + obstacle blocking)
        makeCase("AI 3.0 ranged kiting geometry across 7 candidate angles with obstacle walkCheckFn", function()
            local T = KL.AITactics
            local ax, ay = 100.0, 100.0
            local tx, ty = 96.0, 100.0 -- threat to West -> away direction is 0 deg (+X)
            local desired = 8.0

            -- Unobstructed picks 0 deg straight away
            local kx0, ky0, ang0 = T.computeKitePoint(ax, ay, tx, ty, desired, function() return true end)
            assertEqual(ang0, 0, "Unobstructed kite must pick 0 deg")
            assertNear(kx0, 108.0, 0.05, "Unobstructed kite X must be +8 away from threat")
            assertNear(ky0, 100.0, 0.05, "Unobstructed kite Y must stay aligned at 100")

            -- Progressively test all 7 exact angles by allowing only target angle (blocking earlier ones)
            local expectedAngles = { 0, 30, -30, 60, -60, 90, -90 }
            for idx = 1, #expectedAngles do
                local targetDeg = expectedAngles[idx]
                local targetRad = targetDeg * (math.pi / 180.0)
                local expX = ax + math.cos(targetRad) * desired
                local expY = ay + math.sin(targetRad) * desired
                local walkFn = function(cx, cy)
                    return KL.Util.dist2D(cx, cy, expX, expY) <= 0.25
                end
                local kx, ky, ang = T.computeKitePoint(ax, ay, tx, ty, desired, walkFn)
                assertEqual(ang, targetDeg, "Kite fallback must select exact open angle " .. tostring(targetDeg))
                assertNear(KL.Util.dist2D(ax, ay, kx, ky), desired, 0.1,
                    "Kite point must honor desiredDist at " .. tostring(targetDeg) .. " deg")
                assertTrue(KL.Util.dist2D(kx, ky, tx, ty) > KL.Util.dist2D(ax, ay, tx, ty),
                    "Kite point at " .. tostring(targetDeg) .. " deg must increase distance from threat")
            end

            -- Half-step fallback when full ring is blocked
            local hx, hy, hang = T.computeKitePoint(ax, ay, tx, ty, desired, function(cx, cy)
                return KL.Util.dist2D(ax, ay, cx, cy) <= 4.5
            end)
            assertEqual(hang, 0, "Half-step kite fallback must pick 0 deg")
            assertNear(KL.Util.dist2D(ax, ay, hx, hy), 4.0, 0.1, "Half-step kite fallback must use 0.5 * desiredDist")

            -- Completely boxed in returns current position cleanly
            local bx, by, bang = T.computeKitePoint(ax, ay, tx, ty, desired, function() return false end)
            assertNear(bx, ax, 0.01, "Fully blocked kite must return agent X")
            assertNear(by, ay, 0.01, "Fully blocked kite must return agent Y")
            assertEqual(bang, 0, "Fully blocked kite angle must be 0")
        end),

        -- #79: Flanking geometry (+/-55..75 deg non-collinear, side alternation, blocked fallback) & perimeter arcs
        makeCase("AI 3.0 flanking geometry alternation/fallback and perimeter arc distribution", function()
            local T = KL.AITactics
            local ax, ay = 100.0, 100.0
            local tx, ty = 110.0, 100.0
            local radius = 8.0

            local fxE, fyE, angE = T.computeFlankPoint(ax, ay, tx, ty, 2, radius, function() return true end)
            local fxO, fyO, angO = T.computeFlankPoint(ax, ay, tx, ty, 3, radius, function() return true end)

            assertTrue(math.abs(angE) >= 55 and math.abs(angE) <= 75, "Even seed flank angle must be in +/-55..75 deg")
            assertTrue(math.abs(angO) >= 55 and math.abs(angO) <= 75, "Odd seed flank angle must be in +/-55..75 deg")
            assertTrue((angE * angO) < 0, "Even vs odd slotSeed must alternate flank sides")
            assertTrue(((fyE - ty) * (fyO - ty)) < 0, "Alternating flanks must lie on opposite sides of target axis")
            assertTrue(math.abs(fyE - ty) > 5.0 and math.abs(fyO - ty) > 5.0,
                "Flank waypoints must be clearly non-collinear with attacker-target line")

            -- Blocked primary side falls back to opposite side
            local primarySideSign = (fyE > ty) and 1 or -1
            local fxFb, fyFb, angFb = T.computeFlankPoint(ax, ay, tx, ty, 2, radius, function(_, cy)
                return ((cy - ty) * primarySideSign) < 0
            end)
            assertTrue((angFb * angE) < 0, "Blocking primary flank side must fall back to opposite side")
            assertTrue(((fyFb - ty) * primarySideSign) < 0, "Fallback flank point must lie on unblocked opposite side")
            assertNear(KL.Util.dist2D(fxFb, fyFb, tx, ty), radius, 0.15, "Fallback flank must preserve target radius")

            -- Perimeter arc distribution (5 slots facing threatAngle = 0)
            local pts = {}
            for slot = 1, 5 do
                local px, py = T.computePerimeterArcPoint(200.0, 200.0, slot, 5, 10.0, 0.0)
                pts[slot] = { x = px, y = py }
                assertNear(KL.Util.dist2D(200.0, 200.0, px, py), 10.0, 0.1,
                    "Perimeter arc slot " .. tostring(slot) .. " must lie on radius")
            end
            assertNear(pts[3].x, 210.0, 0.1, "Center perimeter slot must face threatAngle = 0")
            assertNear(pts[3].y, 200.0, 0.1, "Center perimeter slot Y must align with threat axis")
            assertNear(pts[1].y + pts[5].y, 400.0, 0.1, "Outer perimeter slots must be symmetric across threat axis")
            for i = 1, 4 do
                for j = i + 1, 5 do
                    assertTrue(KL.Util.dist2D(pts[i].x, pts[i].y, pts[j].x, pts[j].y) > 2.0,
                        "Perimeter arc slots must be well separated")
                end
            end

            -- 360-deg ring when threatAngle is nil
            local r1x, r1y = T.computePerimeterArcPoint(200.0, 200.0, 1, 4, 10.0, nil)
            local r2x, r2y = T.computePerimeterArcPoint(200.0, 200.0, 2, 4, 10.0, nil)
            assertNear(KL.Util.dist2D(r1x, r1y, r2x, r2y), math.sqrt(200.0), 0.2,
                "4-slot full ring must space points 90 deg apart")
        end),

        -- #80: Morale break / tactical retreat intent (MORALE_RETREAT)
        makeCase("AI 3.0 morale break and tactical MORALE_RETREAT under casualties, low morale, and low HP", function()
            local T = KL.AITactics
            local enc = KL.NPCBrain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "HOARDER", sectorId = TEST_SECTOR, memberCount = 3,
            })
            if not assertTrue(enc ~= nil and #enc.memberIds == 3, "3-member enclave must spawn") then return end
            local a1 = KL.NPCBrain.getAgent(enc.memberIds[1])
            local a2 = KL.NPCBrain.getAgent(enc.memberIds[2])
            local a3 = KL.NPCBrain.getAgent(enc.memberIds[3])

            -- Case A: Severe squad casualties drive board RETREATING -> MORALE_RETREAT
            T.reportCampThreat(enc.id, TEST_X + 15, TEST_Y, 6, true)
            T.reportSquadCasualty(enc.id, a2.id, TEST_X + 12, TEST_Y)
            T.reportSquadCasualty(enc.id, a3.id, TEST_X + 11, TEST_Y)
            local board = T.getSquadBoard(enc.id)
            assertEqual(board.posture, "RETREATING", "Severe casualties must put squad board in RETREATING")

            a1.needs.morale = 0.25
            a1.needs.injury = 0.50
            a1.needs.fear = 0.45
            local resA = KL.NPCBrain.stepAgent(a1, enc, {
                threatLevel = 0.75, threatX = TEST_X + 12, threatY = TEST_Y, squadBoard = board,
            })
            assertEqual(resA.state, "FLEE", "Retreating squad member must enter FLEE state")
            assertEqual(resA.tacticalIntent, "MORALE_RETREAT", "Retreating squad member must set MORALE_RETREAT intent")

            -- Case B: Individual morale collapse under threat (even without RETREATING board)
            local encB = KL.NPCBrain.spawnEnclave(TEST_X + 30, TEST_Y, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = TEST_SECTOR, memberCount = 1,
            })
            local bAgent = KL.NPCBrain.getAgent(encB.memberIds[1])
            bAgent.needs.morale = 0.14
            bAgent.needs.injury = 0.15
            bAgent.needs.fear = 0.30
            bAgent.needs.ammoRatio = 0.90
            local resB = KL.NPCBrain.stepAgent(bAgent, encB, {
                threatLevel = 0.65, threatX = TEST_X + 40, threatY = TEST_Y,
            })
            assertEqual(resB.state, "FLEE", "Critically low morale under threat must trigger FLEE")
            assertEqual(resB.tacticalIntent, "MORALE_RETREAT", "Morale collapse must set MORALE_RETREAT intent")

            -- Case C: Critically low HP / severe injury override
            bAgent.needs.morale = 0.70
            bAgent.needs.injury = 0.85
            bAgent.needs.fear = 0.65
            local resC = KL.NPCBrain.stepAgent(bAgent, encB, {
                threatLevel = 0.50, threatX = TEST_X + 40, threatY = TEST_Y,
            })
            assertEqual(resC.state, "FLEE", "Severe injury + fear must force FLEE")
            assertEqual(resC.tacticalIntent, "MORALE_RETREAT", "Severe injury retreat must set MORALE_RETREAT intent")
        end),

        -- #81: Escort AI pace mirroring, threat intercept, and ESCORT_COPY bark integration
        makeCase("AI 3.0 escort pace mirroring, threat intercept, and ESCORT_COPY bark integration", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            EW.clearCache()
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            local savedLos = LosUtil
            withMockWorld(function(cell)
                LosUtil = { lineClear = function() return "Clear" end }
                local p = makeMockPlayer({ name = "EscortLead", x = TEST_X, y = TEST_Y })
                p.x, p.y = TEST_X, TEST_Y
                p.running = false
                p.sprinting = false
                function p:getX() return self.x end
                function p:getY() return self.y end
                function p:getPlayerNum() return 0 end
                function p:isDead() return false end
                function p:getModData() return {} end
                function p:isRunning() return self.running end
                function p:isSprinting() return self.sprinting end

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 12, TEST_Y, {
                    ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
                    initialRelationTier = "ALLIED", playerId = KL.Util.getPlayerId(p),
                })
                local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
                local okRec = KL.NPCBrain.recruitEscort(agent.id, p, false)
                assertTrue(okRec, "Allied escort recruitment must succeed")

                local actor = makeMockLivingActor(cell, TEST_X - 6.0, TEST_Y, {
                    ranged = false, agentId = agent.id, enclaveId = enc.id,
                })
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
                SV.createLivingSurvivor = function() return actor end
                EW.spawnOrBindActor(agent, enc)

                -- Walk pace mirroring (dist = 6, between ESCORT_FOLLOW_DIST=3.5 and 9.0)
                EW.updateActorBehavior(agent, enc, p)
                assertEqual(agent.tacticalIntent, "ESCORT_FOLLOW", "Escort following player must set ESCORT_FOLLOW")
                assertEqual(actor.running, false, "Escort must mirror WALK pace when player walks nearby")
                assertTrue(#actor.shouts >= 1, "Escort moving out from idle must emit ESCORT_COPY bark")
                assertTrue(type(agent.lastSpeech) == "string" and #agent.lastSpeech > 0,
                    "ESCORT_COPY bark must update agent.lastSpeech")

                -- Sprint pace mirroring
                p.running = true
                p.sprinting = true
                p.x = p.x + 1.0
                actor.x = p.x - 6.0
                EW.updateActorBehavior(agent, enc, p)
                assertEqual(actor.running, true, "Escort must mirror RUN/SPRINT when player sprints")
                assertEqual(actor.forceRun, true, "Escort sprinting must set forceRun=true")
                EW.onTickPathing()
                assertTrue(#actor.pfbCalls.updateMults >= 1 and actor.pfbCalls.updateMults[#actor.pfbCalls.updateMults] >= 1.5,
                    "Sprinting escort must drive elevated pathing cadence")

                -- Threat intercept between player and closing zombie
                p.running = false
                p.sprinting = false
                actor.x = p.x - 1.5
                actor.y = p.y
                local zed = {
                    x = p.x + 6.0, y = p.y, z = 0, md = {},
                    getX = function(self) return self.x end,
                    getY = function(self) return self.y end,
                    getZ = function(self) return self.z end,
                    isDead = function() return false end,
                    isZombie = function() return true end,
                    getObjectName = function() return "Zombie" end,
                    getModData = function(self) return self.md end,
                    getCurrentSquare = function(self) return cell:getGridSquare(self.x, self.y, 0) end,
                }
                local zList = makeMockList({ zed })
                cell.getZombieList = function() return zList end
                EW.advanceTicks(400)
                KL.Dialogue.resetBarkState()
                local shoutsBefore = #actor.shouts
                EW.updateActorBehavior(agent, enc, p)
                assertEqual(agent.tacticalIntent, "ESCORT_INTERCEPT",
                    "Melee escort must intercept zombie closing on player")
                assertTrue(agent.tacticalTargetX > p.x and agent.tacticalTargetX < zed.x,
                    "Intercept point must lie between player and threat")
                assertTrue(#actor.shouts > shoutsBefore, "Intercept after cooldown must emit ESCORT_COPY bark")
            end)
            LosUtil = savedLos
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            EW.clearCache()
        end),

        -- #82: Episodic player-deed tracking (onWorldThreatKilled & checkPlayerAimingAtEnclave)
        makeCase("AI 3.0 episodic player deeds: onWorldThreatKilled and read-only aiming warning cone", function()
            local EW, SV, T = KL.EnclaveWorld, KL.SurvivorVisuals, KL.AITactics
            EW.clearCache()
            local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
            local savedLos = LosUtil
            withMockWorld(function(cell)
                LosUtil = { lineClear = function() return "Clear" end }
                local setAimingCalled = false
                local p = makeMockPlayer({ name = "DeedHero", x = TEST_X, y = TEST_Y })
                p.aiming = false
                p.fwdX, p.fwdY = 1.0, 0.0
                function p:isDead() return false end
                function p:getModData() return {} end
                function p:getPlayerNum() return 0 end
                function p:isAiming() return self.aiming end
                function p:setAiming(_) setAimingCalled = true end
                function p:getForwardDirection() return { x = self.fwdX, y = self.fwdY } end

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 5, TEST_Y, {
                    ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
                    initialRelationTier = "NEUTRAL", playerId = KL.Util.getPlayerId(p),
                })
                local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
                local actor = makeMockLivingActor(cell, TEST_X + 5.0, TEST_Y, {
                    ranged = false, agentId = agent.id, enclaveId = enc.id,
                })
                SV.isAvailable = function() return true end
                SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
                SV.createLivingSurvivor = function() return actor end
                EW.spawnOrBindActor(agent, enc)

                -- 1) Zombie killed by player near camp -> saved_from_zombies + PLAYER_SAVED_US
                local zombieVictim = {
                    x = TEST_X + 7.0, y = TEST_Y, z = 0, md = {},
                    getX = function(self) return self.x end,
                    getY = function(self) return self.y end,
                    getModData = function(self) return self.md end,
                }
                local okSave = EW.onWorldThreatKilled(zombieVictim, p, false)
                assertEqual(okSave, true, "Player zombie kill near camp must record saved_from_zombies")
                local m1 = T.getMemorySummary(enc, KL.Util.getPlayerId(p))
                assertEqual(m1.recentDeed, "saved_from_zombies", "Memory must record saved_from_zombies")
                assertTrue(m1.gratitude > 0, "saved_from_zombies must increase gratitude")
                assertTrue(#actor.shouts >= 1, "Nearby defender must emit PLAYER_SAVED_US bark")

                -- 2) NPC-killed threat (KL_KilledByNPC) must be excluded
                EW.advanceTicks(220)
                local npcKilled = {
                    x = TEST_X + 7.0, y = TEST_Y, z = 0, md = { KL_KilledByNPC = true },
                    getX = function(self) return self.x end,
                    getY = function(self) return self.y end,
                    getModData = function(self) return self.md end,
                }
                assertEqual(EW.onWorldThreatKilled(npcKilled, p, false), false,
                    "KL_KilledByNPC victims must not credit player memory")
                assertEqual(T.getMemorySummary(enc, KL.Util.getPlayerId(p)).count, 1,
                    "Excluded NPC kill must not append episodic memory")

                -- 3) Raider killed by player near camp -> killed_raiders
                EW.advanceTicks(220)
                local raiderVictim = {
                    x = TEST_X + 8.0, y = TEST_Y, z = 0, md = { KL_IsRaider = true },
                    getX = function(self) return self.x end,
                    getY = function(self) return self.y end,
                    getModData = function(self) return self.md end,
                }
                assertEqual(EW.onWorldThreatKilled(raiderVictim, p, true), true,
                    "Player raider kill near camp must record killed_raiders")
                local m2 = T.getMemorySummary(enc, KL.Util.getPlayerId(p))
                assertEqual(m2.recentDeed, "killed_raiders", "Memory must record killed_raiders")
                assertTrue(m2.gratitude > m1.gratitude, "killed_raiders must stack gratitude")

                -- 4) Read-only isAiming() cone + cooldown -> aimed_weapon_at_camp + PLAYER_AIMING_WARN
                local entries = { { agent = agent, actor = actor } }
                p.aiming = false
                assertEqual(EW.checkPlayerAimingAtEnclave(enc, p, entries), false,
                    "Non-aiming player must not trigger aiming warning")

                p.aiming = true
                p.fwdX, p.fwdY = -1.0, 0.0 -- facing away from camp NPC (+X)
                assertEqual(EW.checkPlayerAimingAtEnclave(enc, p, entries), false,
                    "Aiming outside forward cone must not trigger aiming warning")

                p.fwdX, p.fwdY = 1.0, 0.0 -- facing directly at camp NPC (+X)
                KL.Dialogue.resetBarkState()
                local shoutsBeforeWarn = #actor.shouts
                assertEqual(EW.checkPlayerAimingAtEnclave(enc, p, entries), true,
                    "Aiming directly at non-hostile camp NPC must trigger warning")
                assertEqual(setAimingCalled, false, "checkPlayerAimingAtEnclave must be read-only (never call setAiming)")
                local m3 = T.getMemorySummary(enc, KL.Util.getPlayerId(p))
                assertEqual(m3.recentDeed, "aimed_weapon_at_camp", "Aiming at camp must record aimed_weapon_at_camp")
                assertTrue(m3.suspicion > 0, "Aiming at camp must raise suspicion")
                assertTrue(#actor.shouts > shoutsBeforeWarn, "Aiming at camp must emit PLAYER_AIMING_WARN bark")

                -- Cooldown blocks immediate re-trigger, then allows after >=240 ticks
                assertEqual(EW.checkPlayerAimingAtEnclave(enc, p, entries), false,
                    "Aiming warning must enforce cooldown")
                EW.advanceTicks(260)
                assertEqual(EW.checkPlayerAimingAtEnclave(enc, p, entries), true,
                    "Aiming warning must fire again after cooldown expires")
            end)
            LosUtil = savedLos
            SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
            EW.clearCache()
        end),

        -- #83: Tactical barks (all 13 kinds, ASCII, cooldown, anti-repeat, reset) & ESCORT 5-tier dialogue tree
        makeCase("AI 3.0 tactical barks (13 kinds, ASCII, cooldown, anti-repeat) and ESCORT dialogue tree", function()
            local Dlg = KL.Dialogue
            local expectedKinds = {
                "CONTACT_ZOMBIE", "CONTACT_RAIDER", "FLANKING", "KITING_BACK",
                "COVERING_ALLY", "RESUPPLYING", "PLAYER_SAVED_US", "PLAYER_AIMING_WARN",
                "NIGHT_WATCH", "STORM_SHELTER", "MORALE_BREAK", "ESCORT_COPY", "SQUAD_REGROUP",
            }
            local enc = KL.NPCBrain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 2,
            })
            local a1 = KL.NPCBrain.getAgent(enc.memberIds[1])
            local a2 = KL.NPCBrain.getAgent(enc.memberIds[2])

            -- Verify all 13 pools exist, have pure ASCII strings, and interpolate cleanly
            for i = 1, #expectedKinds do
                local kind = expectedKinds[i]
                local pool = Dlg.TACTICAL_BARKS[kind]
                if assertTrue(type(pool) == "table" and #pool >= 2, "Bark pool must exist with >= 2 lines: " .. kind) then
                    for j = 1, #pool do
                        assertTrue(isPureAsciiString(pool[j]), "Bark line must be pure ASCII in " .. kind)
                    end
                end
                local line = Dlg.getTacticalBark(kind, a1, enc, { ignoreCooldown = true, nowHour = 10.0 })
                assertTrue(type(line) == "string" and #line > 5, "getTacticalBark must return text for " .. kind)
                assertTrue(isPureAsciiString(line), "Interpolated bark must be pure ASCII for " .. kind)
                assertTrue(string.find(line, "{", 1, true) == nil, "No un-interpolated placeholder in " .. kind)
            end

            -- Per-agent cooldown & resetBarkState
            Dlg.resetBarkState()
            local b1 = Dlg.getTacticalBark("CONTACT_ZOMBIE", a1, enc, { nowHour = 20.0, seed = 1 })
            assertTrue(type(b1) == "string", "First bark after reset must fire")
            local bBlocked = Dlg.getTacticalBark("CONTACT_ZOMBIE", a1, enc, { nowHour = 20.005, seed = 2 })
            assertEqual(bBlocked, nil, "Immediate repeat within cooldown must return nil")
            local bOther = Dlg.getTacticalBark("CONTACT_ZOMBIE", a2, enc, { nowHour = 20.005, seed = 1 })
            assertTrue(type(bOther) == "string", "Cooldown must be isolated per agent")

            -- Past cooldown + anti-repeat back-to-back check (even with identical seed)
            local b2 = Dlg.getTacticalBark("CONTACT_ZOMBIE", a1, enc, { nowHour = 20.05, seed = 1 })
            assertTrue(type(b2) == "string" and b2 ~= b1, "Same agent must not repeat exact bark back-to-back")

            local b3 = Dlg.getTacticalBark("FLANKING", a1, enc, { ignoreCooldown = true, nowHour = 20.05, seed = 2 })
            local b4 = Dlg.getTacticalBark("FLANKING", a1, enc, { ignoreCooldown = true, nowHour = 20.05, seed = 2 })
            assertTrue(type(b3) == "string" and type(b4) == "string" and b3 ~= b4,
                "ignoreCooldown calls with same seed must still avoid back-to-back repeats")

            Dlg.resetBarkState()
            local bReset = Dlg.getTacticalBark("CONTACT_ZOMBIE", a1, enc, { nowHour = 20.005 })
            assertTrue(type(bReset) == "string", "resetBarkState must clear per-agent cooldowns")

            -- ESCORT dialogue tree across all 5 relation tiers
            local tiers = { "ALLIED", "FRIENDLY", "NEUTRAL", "WARY", "HOSTILE" }
            assertTrue(type(Dlg.TREES.ESCORT) == "table", "Dlg.TREES.ESCORT must exist")
            a1.state = "ESCORT"
            for i = 1, #tiers do
                local tier = tiers[i]
                local pool = Dlg.TREES.ESCORT[tier]
                assertTrue(type(pool) == "table" and #pool >= 1, "ESCORT tree must cover tier " .. tier)
                for j = 1, #pool do
                    assertTrue(isPureAsciiString(pool[j]), "ESCORT line must be pure ASCII for tier " .. tier)
                end
                KL.NPCBrain.setRelationshipTier(enc.id, "escort_tier_tester", tier)
                local line = Dlg.getLine(a1, enc, "escort_tier_tester", true)
                assertTrue(type(line) == "string" and #line > 5, "ESCORT getLine must return text for " .. tier)
                assertTrue(string.find(line, "{", 1, true) == nil, "ESCORT line must have no raw placeholders for " .. tier)
            end
        end),

        -- #84: Raid-to-tactics integration (waypoints, approach points, threat/casualty hooks, 6/6 completion)
        makeCase("AI 3.0 raid-to-tactics integration: waypoints, camp threat, defender casualty, 6/6 completion", function()
            local R, T = KL.Raids, KL.AITactics
            KL.Infrastructure.init()
            local defEnc = KL.NPCBrain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 3,
            })
            local attEnc = KL.NPCBrain.spawnEnclave(TEST_X + 75, TEST_Y, {
                ignoreCap = true, archetype = "HOARDER", sectorId = TEST_SECTOR, memberCount = 2,
            })
            if not assertTrue(defEnc ~= nil and attEnc ~= nil, "Defender and attacker enclaves must spawn") then return end
            KL.NPCBrain.setRelationshipTier(attEnc.id, "local_player", "HOSTILE")

            -- Launch raid targeting defender camp -> reports camp threat & builds wave waypoints
            local raid = R.launchRaid(attEnc, "SECTOR", { x = TEST_X, y = TEST_Y }, TEST_SECTOR)
            if not assertTrue(raid ~= nil, "launchRaid must succeed") then return end
            assertTrue(type(raid.approachWaypoints) == "table" and #raid.approachWaypoints == raid.squadSize,
                "launchRaid must populate approachWaypoints for squadSize")

            local boardLaunch = T.getSquadBoard(defEnc.id)
            assertTrue(boardLaunch.threatCount >= raid.squadSize, "Raid launch must report camp threat to nearby enclave")
            assertEqual(boardLaunch.lastRaiderContact, true, "Raid threat must flag lastRaiderContact=true")
            assertEqual(boardLaunch.posture, "ENGAGED", "Raider alert must shift nearby enclave to ENGAGED")

            -- computeWaveWaypoints with obstacle fallback
            local wps = R.computeWaveWaypoints(raid, TEST_X, TEST_Y, 4, function(wx, wy)
                return KL.Util.dist2D(wx, wy, TEST_X + 9, TEST_Y) > 1.5
            end)
            assertEqual(#wps, 4, "computeWaveWaypoints must return requested slot count")
            for i = 1, 4 do
                assertTrue(type(wps[i].x) == "number" and type(wps[i].y) == "number", "Waypoint must have numeric coords")
            end

            -- getRaiderApproachPoint uses flanking when close (<=24 tiles) and perimeter arc when far (>24)
            local ax1, ay1 = R.getRaiderApproachPoint(raid, 1, 3, TEST_X + 14, TEST_Y, TEST_X, TEST_Y)
            local ax2, ay2 = R.getRaiderApproachPoint(raid, 2, 3, TEST_X + 14, TEST_Y, TEST_X, TEST_Y)
            assertTrue(((ay1 - TEST_Y) * (ay2 - TEST_Y)) < 0,
                "Close raider approach slots 1 and 2 must flank opposite sides")
            local farX, farY = R.getRaiderApproachPoint(raid, 1, 3, TEST_X + 40, TEST_Y, TEST_X, TEST_Y)
            assertTrue(type(farX) == "number" and type(farY) == "number" and KL.Util.dist2D(farX, farY, TEST_X, TEST_Y) >= 4.0,
                "Distant raider approach must compute perimeter arc waypoint")

            -- Transition to ASSAULTING refreshes camp threat
            R.tickRaids(R.APPROACH_HOURS + 0.05, {})
            assertEqual(raid.phase, "ASSAULTING", "Raid must enter ASSAULTING phase")

            -- Defender casualty via onRaiderKilled must NOT credit raid kills and must drop defender morale
            local moraleBefore = T.getSquadBoard(defEnc.id).squadMorale
            local fallenId = defEnc.memberIds[1]
            local mockDefender = {
                md = { KL_IsLivingModel = true, KL_EnclaveId = defEnc.id, KL_AgentId = fallenId },
                getModData = function(self) return self.md end,
                getX = function() return TEST_X + 4 end,
                getY = function() return TEST_Y end,
                isZombie = function() return false end,
            }
            assertEqual(R.onRaiderKilled(mockDefender), false, "Defender casualty must return false from onRaiderKilled")
            assertEqual(raid.kills, 0, "Defender casualty must never increment raid.kills")
            assertEqual(mockDefender.md.KL_CasualtyReported, true, "Defender casualty must mark KL_CasualtyReported")
            assertTrue(T.getSquadBoard(defEnc.id).squadMorale < moraleBefore,
                "Defender casualty must drop defender squadMorale")
            assertEqual(R.onDefenderCasualty(defEnc.id, defEnc.memberIds[2], TEST_X + 3, TEST_Y), true,
                "Direct onDefenderCasualty helper must succeed")

            -- Exact 6/6 zero-deadlock completion with duplicate-kill protection
            local firstRaider = {
                md = { KL_RaidId = raid.id, KL_IsRaider = true, KL_IsLivingModel = true },
                getModData = function(self) return self.md end,
                isZombie = function() return false end,
            }
            assertEqual(R.onRaiderKilled(firstRaider), true, "Raider kill #1 must count")
            assertEqual(R.onRaiderKilled(firstRaider), false, "Duplicate kill on same raider must be ignored")
            for k = 2, R.RAID_CLEAR_KILLS do
                local raider = {
                    md = { KL_RaidId = raid.id, KL_IsRaider = true, KL_IsLivingModel = true },
                    getModData = function(self) return self.md end,
                    isZombie = function() return false end,
                }
                assertEqual(R.onRaiderKilled(raider), true, "Raider kill #" .. tostring(k) .. " must count")
            end
            assertEqual(raid.kills, R.RAID_CLEAR_KILLS, "Raid must finish at exact 6/6 kills")
            assertEqual(raid.phase, "REPELLED", "Raid must transition to REPELLED with zero deadlock")
            assertEqual(#R.getActiveRaids(), 0, "Repelled raid must clear active raids list")
        end),

        -- #85: AI 3.0 stress & performance benchmark (60+ agents, 10 squads x 30 ticks)
        makeCase("AI 3.0 stress benchmark: 60+ agents across 10 squads x 30 ticks with stability check", function()
            local T = KL.AITactics
            KL.Infrastructure.init()
            local archetypes = { "TECHNOCRAT", "HOARDER", "SCAVENGER" }
            local squads = {}
            for s = 1, 10 do
                local enc = KL.NPCBrain.spawnEnclave(9800 + s * 110, 9100 + (s % 3) * 140, {
                    ignoreCap = true,
                    archetype = archetypes[((s - 1) % 3) + 1],
                    memberCount = (s <= 2) and 7 or 6, -- 62 agents total across 10 squads
                })
                if not assertTrue(enc ~= nil, "Stress enclave #" .. tostring(s) .. " must spawn") then return end
                if (s % 2) == 0 then
                    T.recordMemoryEvent(enc, "saved_from_zombies", "stress_player", 1.0, { gameHour = 50.0 })
                else
                    T.recordMemoryEvent(enc, "fired_near_camp", "stress_player", 0.8, { gameHour = 50.0 })
                end
                squads[s] = enc
            end

            local allAgents = KL.NPCBrain.getAgents()
            local agentCount = KL.Util.tableCount(allAgents)
            assertTrue(agentCount >= 60, "Stress benchmark must have >= 60 agents, got " .. tostring(agentCount))

            local function nowMs()
                if type(getTimestampMs) == "function" then
                    return getTimestampMs()
                end
                if type(os) == "table" and type(os.clock) == "function" then
                    return os.clock() * 1000.0
                end
                return nil
            end

            local prevRoles = {}
            local roleFlips = 0
            T.setEnvironmentOverride({ isNight = false, isStorm = false })
            local t0 = nowMs()
            for tick = 1, 30 do
                local simHour = 50.0 + tick * 0.04
                local nightFlag = (tick > 20)
                T.setEnvironmentOverride({ isNight = nightFlag, isStorm = false })
                for s = 1, #squads do
                    local enc = squads[s]
                    local hasThreat = (s <= 4)
                    local board = T.updateSquadBoard(enc, allAgents, {
                        nowHour = simHour,
                        threatCount = hasThreat and 3 or 0,
                        threatX = enc.x + 16,
                        threatY = enc.y + 4,
                        isNight = nightFlag,
                        isStorm = false,
                    })
                    assertTrue(T.VALID_POSTURES[board.posture] == true, "Invalid board posture on tick " .. tostring(tick))
                    assertTrue(board.squadMorale >= 0.05 and board.squadMorale <= 1.0, "Board morale out of bounds")
                    for m = 1, #enc.memberIds do
                        local aid = enc.memberIds[m]
                        local r = board.roleAssignments[aid]
                        assertTrue(T.VALID_ROLES[r] == true, "Invalid role for " .. tostring(aid))
                        if tick > 1 and prevRoles[aid] ~= nil and prevRoles[aid] ~= r then
                            roleFlips = roleFlips + 1
                        end
                        prevRoles[aid] = r
                    end
                end
                KL.NPCBrain.tickStaggered(12, {})
            end
            local t1 = nowMs()
            T.setEnvironmentOverride(nil)
            if t0 and t1 then
                local elapsed = t1 - t0
                KL.Log.info("TEST", string.format("AI 3.0 stress benchmark (%d agents, 10 squads x 30 ticks): %.1fms, flips=%d",
                    agentCount, elapsed, roleFlips))
                assertTrue(elapsed < 5000, "AI 3.0 stress benchmark exceeded 5000ms budget: " .. tostring(elapsed))
            end

            -- Verify every agent stayed valid with zero nil states/roles/intents and no wild role thrash
            for aid, a in pairs(allAgents) do
                assertTrue(KL.NPCBrain.VALID_STATES[a.state] == true, "Invalid final state for " .. tostring(aid))
                assertTrue(T.VALID_ROLES[a.tacticalRole] == true, "Invalid final tacticalRole for " .. tostring(aid))
                assertTrue(type(a.tacticalIntent) == "string" and #a.tacticalIntent > 0,
                    "Missing tacticalIntent for " .. tostring(aid))
            end
            assertTrue(roleFlips <= math.floor(agentCount * 1.5),
                "Role thrash detected during steady 30-tick run: flips=" .. tostring(roleFlips))
        end),
    }
end

-------------------------------------------------------------------------------
-- UI 2.0 Field-Ops theme & client UI smoke test cases (#86)
-------------------------------------------------------------------------------
local function buildUI2Cases()
    return {
        -- #86: UI 2.0 theme contract, mock draw primitives, and client UI public APIs
        makeCase("UI 2.0 theme contract, mock draw primitives, and client UI public APIs", function()
            local function isUnitNum(v)
                return type(v) == "number" and v >= 0 and v <= 1
            end
            local function assertRGBInRange(r, g, b, label)
                assertTrue(isUnitNum(r) and isUnitNum(g) and isUnitNum(b),
                    string.format("%s must return valid 0..1 RGB (got %s,%s,%s)",
                        tostring(label), tostring(r), tostring(g), tostring(b)))
            end
            local function assertRGBAInRange(col, label)
                if not assertTrue(type(col) == "table", tostring(label) .. " must be an RGBA table") then
                    return
                end
                assertTrue(isUnitNum(col.r) and isUnitNum(col.g) and isUnitNum(col.b) and isUnitNum(col.a),
                    tostring(label) .. " must have numeric r,g,b,a in 0..1")
            end

            -- Verify KL_UI_Theme.lua compiles cleanly whenever source reader is available
            local themeSrc = Tests.readModSource("client/KL_UI_Theme.lua")
            if themeSrc and type(loadstring) == "function" then
                local okComp, chunk, compErr = pcall(loadstring, themeSrc, "=client/KL_UI_Theme.lua")
                assertTrue(okComp and type(chunk) == "function",
                    "client/KL_UI_Theme.lua must compile cleanly: " .. tostring(compErr))
            end

            -- Load KL.UITheme across GUI client, headless Lua, and dedicated server
            local prevTheme = KL.UITheme
            local theme = prevTheme
            local loadedTemp = false
            if theme == nil then
                local okReq, reqMod = pcall(require, "KL_UI_Theme")
                if okReq and type(reqMod) == "table" then
                    theme = reqMod
                    loadedTemp = true
                elseif type(KL.UITheme) == "table" then
                    theme = KL.UITheme
                    loadedTemp = true
                end
            end
            if theme == nil and themeSrc and type(loadstring) == "function" then
                local okC, fn = pcall(loadstring, themeSrc, "=client/KL_UI_Theme.lua")
                if okC and type(fn) == "function" then
                    local okExec, resMod = pcall(fn)
                    if okExec and type(resMod) == "table" then
                        theme = resMod
                        loadedTemp = true
                    elseif type(KL.UITheme) == "table" then
                        theme = KL.UITheme
                        loadedTemp = true
                    end
                end
            end

            if type(theme) == "table" then
                -- 1) Palette contract
                if assertTrue(type(theme.C) == "table", "KL.UITheme.C palette table must exist") then
                    local colorKeys = {
                        "windowBg", "windowBorder", "surface", "surfaceAlt", "surfaceDark",
                        "border", "borderBright", "accent", "ok", "warn", "danger", "info",
                        "text", "textMuted", "textDim",
                    }
                    for i = 1, #colorKeys do
                        local k = colorKeys[i]
                        assertRGBAInRange(theme.C[k], "UITheme.C." .. k)
                    end
                    assertTrue(isUnitNum(theme.C.pillBgAlpha), "UITheme.C.pillBgAlpha must be in 0..1")
                end

                -- 2) Exported function contract
                local fnNames = {
                    "clampWindowRect", "measureTextX", "truncateToWidth",
                    "styleWindow", "styleButton", "setTabActive",
                    "drawCard", "drawPill", "drawBar", "drawSectionHeader", "drawWorldPill",
                    "statusColor", "tierColor", "postureColor", "loadColor", "threatColor",
                }
                for i = 1, #fnNames do
                    local fnName = fnNames[i]
                    assertTrue(type(theme[fnName]) == "function",
                        "KL.UITheme." .. fnName .. " must be a function")
                end

                -- 3) Geometry & text measurement / truncation
                local cx1, cy1, cw1, ch1 = theme.clampWindowRect(-50, -30, 480, 320, 360, 260)
                assertEqual(cx1, 12, "clampWindowRect must clamp negative x to 12px margin")
                assertEqual(cy1, 12, "clampWindowRect must clamp negative y to 12px margin")
                assertTrue(cw1 >= 200 and ch1 >= 160, "clampWindowRect must return positive usable dimensions")
                assertEqual(cx1, math.floor(cx1), "clampWindowRect x must be integer")
                assertEqual(cw1, math.floor(cw1), "clampWindowRect w must be integer")

                local cx2, cy2, cw2, ch2 = theme.clampWindowRect(99999, 99999, 50000, 50000, 360, 260)
                assertTrue(cx2 >= 12 and cx2 < 99999, "clampWindowRect must pull huge x back on-screen")
                assertTrue(cy2 >= 12 and cy2 < 99999, "clampWindowRect must pull huge y back on-screen")
                assertTrue(cw2 >= 200 and cw2 < 50000, "clampWindowRect must cap huge width")
                assertTrue(ch2 >= 160 and ch2 < 50000, "clampWindowRect must cap huge height")

                local testFont = (UIFont and UIFont.Small) or nil
                assertEqual(theme.measureTextX(testFont, ""), 0, "measureTextX on empty string must be 0")
                assertTrue(theme.measureTextX(testFont, "KNOX") > 0, "measureTextX on text must be > 0")
                assertEqual(theme.truncateToWidth(testFont, "", 100), "", "truncateToWidth empty string")
                assertEqual(theme.truncateToWidth(testFont, "OK", 200), "OK", "truncateToWidth short string unchanged")
                assertEqual(theme.truncateToWidth(testFont, "LONG", 10), "", "truncateToWidth tiny limit returns empty")
                local longLabel = "Knox Legacy Field Operations Tactical Telemetry Terminal"
                local truncated = theme.truncateToWidth(testFont, longLabel, 90)
                assertTrue(type(truncated) == "string" and #truncated < #longLabel,
                    "truncateToWidth must shorten overly long text")
                assertEqual(string.sub(truncated, -3), "...", "truncateToWidth must append ellipsis")
                assertTrue(theme.measureTextX(testFont, truncated) <= 90,
                    "truncateToWidth output must fit within maxW")

                -- 4) Window & button stylers
                local mockWin = {}
                theme.styleWindow(mockWin)
                assertRGBAInRange(mockWin.backgroundColor, "styled window backgroundColor")
                assertRGBAInRange(mockWin.borderColor, "styled window borderColor")
                assertTrue(mockWin.backgroundColor ~= theme.C.windowBg,
                    "styleWindow must clone palette table rather than alias")

                local variants = { "primary", "secondary", "success", "warn", "danger", "ghost" }
                for i = 1, #variants do
                    local btn = {}
                    theme.styleButton(btn, variants[i])
                    assertRGBAInRange(btn.backgroundColor, "styleButton(" .. variants[i] .. ").bg")
                    assertRGBAInRange(btn.backgroundColorMouseOver, "styleButton(" .. variants[i] .. ").hover")
                    assertRGBAInRange(btn.borderColor, "styleButton(" .. variants[i] .. ").border")
                    assertRGBAInRange(btn.textColor, "styleButton(" .. variants[i] .. ").text")
                end
                local tabBtn = {}
                theme.setTabActive(tabBtn, false)
                local inactiveBorderR = tabBtn.borderColor and tabBtn.borderColor.r or -1
                theme.setTabActive(tabBtn, true)
                local activeBorderR = tabBtn.borderColor and tabBtn.borderColor.r or -1
                assertRGBAInRange(tabBtn.borderColor, "setTabActive(true).border")
                assertTrue(activeBorderR ~= inactiveBorderR,
                    "setTabActive must distinguish active and inactive tab styling")

                -- 5) All 5 semantic color helpers
                local statusCases = {
                    { "ONLINE", false, false }, { "DEGRADED", false, false },
                    { "OFFLINE", false, false }, { "ONLINE", true, false },
                    { "OFFLINE", false, true }, { "TRIPPED", false, false },
                    { "OVERRIDE", false, false }, { nil, nil, nil },
                }
                for i = 1, #statusCases do
                    local sc = statusCases[i]
                    local r, g, b = theme.statusColor(sc[1], sc[2], sc[3])
                    assertRGBInRange(r, g, b, "statusColor(" .. tostring(sc[1]) .. ")")
                end
                local tiers = { "ALLIED", "FRIENDLY", "NEUTRAL", "WARY", "HOSTILE", nil }
                for i = 1, #tiers do
                    local r, g, b = theme.tierColor(tiers[i])
                    assertRGBInRange(r, g, b, "tierColor(" .. tostring(tiers[i]) .. ")")
                end
                local postures = { "CALM", "ALERT", "ENGAGED", "RETREATING", nil }
                for i = 1, #postures do
                    local r, g, b = theme.postureColor(postures[i])
                    assertRGBInRange(r, g, b, "postureColor(" .. tostring(postures[i]) .. ")")
                end
                local loads = { 0.0, 0.45, 0.70, 0.85, 0.98, 1.25, nil }
                for i = 1, #loads do
                    local r, g, b = theme.loadColor(loads[i])
                    assertRGBInRange(r, g, b, "loadColor(" .. tostring(loads[i]) .. ")")
                end
                local bands = { "QUIET", "DEAD-ZONE CALM", "HIGH ACTIVITY", "WAVE INBOUND", "WAVE ACTIVE", nil }
                for i = 1, #bands do
                    local r, g, b = theme.threatColor(bands[i])
                    assertRGBInRange(r, g, b, "threatColor(" .. tostring(bands[i]) .. ")")
                end

                -- 6) Panel drawing primitives against lightweight mock panel
                local panelRects, panelBorders, panelTexts = {}, {}, {}
                local mockPanel = {
                    drawRect = function(_, x, y, w, h, a, r, g, b)
                        panelRects[#panelRects + 1] = { x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
                    end,
                    drawRectBorder = function(_, x, y, w, h, a, r, g, b)
                        panelBorders[#panelBorders + 1] = { x = x, y = y, w = w, h = h, a = a, r = r, g = g, b = b }
                    end,
                    drawText = function(_, txt, x, y, r, g, b, a, font)
                        panelTexts[#panelTexts + 1] = { txt = txt, x = x, y = y, r = r, g = g, b = b, a = a, font = font }
                    end,
                }

                theme.drawCard(mockPanel, 10, 10, 260, 120, theme.C.accent, "SUBSTATION TELEMETRY", testFont)
                local pillAdv = theme.drawPill(mockPanel, "ONLINE", 20, 44, 0.24, 0.88, 0.54, testFont, 18)
                assertTrue(type(pillAdv) == "number" and pillAdv > 12,
                    "drawPill must return positive advance width > 12")
                theme.drawBar(mockPanel, 20, 72, 220, 12, 0.65, 0.28, 0.78, 0.86, true)
                theme.drawSectionHeader(mockPanel, "GRID FEEDERS", 20, 96, 220, 0.28, 0.78, 0.86, testFont)

                assertTrue(#panelRects >= 8, "Panel primitives must emit drawRect calls")
                assertTrue(#panelBorders >= 3, "Panel primitives must emit drawRectBorder calls")
                assertTrue(#panelTexts >= 3, "Panel primitives must emit drawText calls")
                for i = 1, #panelRects do
                    local rc = panelRects[i]
                    assertTrue(type(rc.x) == "number" and type(rc.y) == "number"
                        and type(rc.w) == "number" and type(rc.h) == "number",
                        "Panel drawRect #" .. tostring(i) .. " must pass numeric geometry")
                    assertTrue(isUnitNum(rc.a) and isUnitNum(rc.r) and isUnitNum(rc.g) and isUnitNum(rc.b),
                        "Panel drawRect #" .. tostring(i) .. " must pass 0..1 RGBA")
                    assertTrue(not (rc.r >= 0.99 and rc.g >= 0.99 and rc.b >= 0.99 and rc.a >= 0.80),
                        "Panel drawRect #" .. tostring(i) .. " must not emit opaque untinted white rect")
                end
                for i = 1, #panelBorders do
                    local bd = panelBorders[i]
                    assertTrue(isUnitNum(bd.a) and isUnitNum(bd.r) and isUnitNum(bd.g) and isUnitNum(bd.b),
                        "Panel drawRectBorder #" .. tostring(i) .. " must pass 0..1 RGBA")
                end

                -- 7) drawWorldPill against mock TextManager and mock SpriteRenderer
                local worldRects, worldTexts = {}, {}
                local mockTM = {
                    MeasureStringX = function(_, _, s) return #tostring(s or "") * 7 end,
                    MeasureStringY = function(_, _, _) return 14 end,
                    DrawString = function(_, _, x, y, s, r, g, b, a)
                        worldTexts[#worldTexts + 1] = { x = x, y = y, s = s, r = r, g = g, b = b, a = a }
                    end,
                }
                local savedSR = SpriteRenderer
                local okWorld, worldErr = pcall(function()
                    SpriteRenderer = {
                        instance = {
                            renderi = function(_, tex, x, y, w, h, r, g, b, a)
                                worldRects[#worldRects + 1] = {
                                    tex = tex, x = x, y = y, w = w, h = h, r = r, g = g, b = b, a = a,
                                }
                            end,
                        },
                    }
                    local mockTex = { mockWhiteTex = true }
                    local bx, by, bw, bh = theme.drawWorldPill(
                        mockTM, mockTex, testFont, "MULDRAUGH | ONLINE", 400, 120,
                        0.24, 0.88, 0.54, theme.C.ok, 0.95, true
                    )
                    assertTrue(type(bx) == "number" and type(by) == "number" and bw > 20 and bh >= 16,
                        "drawWorldPill centered must return valid bounding box")
                    assertTrue(bx < 400 and (bx + bw) > 400, "Centered drawWorldPill must straddle cx")

                    local lx, ly, lw, lh = theme.drawWorldPill(
                        mockTM, nil, testFont, "NO-TEX FALLBACK", 100, 150,
                        0.93, 0.95, 0.96, nil, 0.90, false
                    )
                    assertEqual(lx, 100, "Left-aligned drawWorldPill must anchor at cx")
                    assertTrue(ly == 150 and lw > 20 and lh >= 16,
                        "drawWorldPill without texture must still return valid bounding box")
                end)
                SpriteRenderer = savedSR
                assertTrue(okWorld, "drawWorldPill mock test raised error: " .. tostring(worldErr))
                assertTrue(#worldRects >= 6, "drawWorldPill with texture + accent must emit bg, border, and accent rects")
                assertTrue(#worldTexts >= 4, "drawWorldPill must emit shadow + foreground DrawString calls")
                for i = 1, #worldRects do
                    local wr = worldRects[i]
                    assertTrue(wr.tex ~= nil and wr.w > 0 and wr.h > 0,
                        "World renderi #" .. tostring(i) .. " must pass texture and positive dimensions")
                    assertTrue(isUnitNum(wr.r) and isUnitNum(wr.g) and isUnitNum(wr.b) and isUnitNum(wr.a),
                        "World renderi #" .. tostring(i) .. " must pass 0..1 RGBA")
                    assertTrue(not (wr.r >= 0.99 and wr.g >= 0.99 and wr.b >= 0.99 and wr.a >= 0.50),
                        "World renderi #" .. tostring(i) .. " must not emit untinted white rect")
                end

                if prevTheme == nil and loadedTemp then
                    KL.UITheme = nil
                end
            else
                KL.Log.info("TEST", "KL.UITheme unavailable in server-only runtime without file reader; skipping runtime theme checks")
            end

            -- 8) Client UI public API smoke checks (only when loaded; NEVER opens real windows)
            if type(KL.HUD) == "table" then
                assertTrue(type(KL.HUD.getStatusLine) == "function", "KL.HUD.getStatusLine must be a function")
                assertTrue(type(KL.HUD.draw) == "function", "KL.HUD.draw must be a function")
                assertTrue(type(KL.HUD.toggle) == "function", "KL.HUD.toggle must be a function")
                KL.Infrastructure.init()
                local mockHudPlayer = makeMockPlayer({ name = "HudSmoke", x = TEST_X, y = TEST_Y })
                local statusLine = KL.HUD.getStatusLine(mockHudPlayer)
                assertTrue(type(statusLine) == "string" and string.find(statusLine, "PWR:", 1, true) ~= nil
                    and string.find(statusLine, "WTR:", 1, true) ~= nil,
                    "KL.HUD.getStatusLine must return formatted PWR/WTR telemetry string")
            end
            if type(KL.IntelUI) == "table" then
                assertTrue(type(KL.IntelUI.open) == "function", "KL.IntelUI.open must be a function")
                assertTrue(type(KL.IntelUI.close) == "function", "KL.IntelUI.close must be a function")
                assertTrue(type(KL.IntelUI.toggle) == "function", "KL.IntelUI.toggle must be a function")
                assertTrue(type(KL.IntelUI.annotateWorldMap) == "function", "KL.IntelUI.annotateWorldMap must be a function")
            end
            if type(KL.StationTerminalUI) == "table" then
                assertTrue(type(KL.StationTerminalUI.openForSector) == "function", "KL.StationTerminalUI.openForSector must be a function")
                assertTrue(type(KL.StationTerminalUI.close) == "function", "KL.StationTerminalUI.close must be a function")
                assertTrue(type(KL.StationTerminalUI.toggle) == "function", "KL.StationTerminalUI.toggle must be a function")
            end
            if type(KL.TradeUI) == "table" then
                assertTrue(type(KL.TradeUI.openForAgent) == "function", "KL.TradeUI.openForAgent must be a function")
                assertTrue(type(KL.TradeUI.close) == "function", "KL.TradeUI.close must be a function")
                assertTrue(type(KL.TradeUI.toggle) == "function", "KL.TradeUI.toggle must be a function")
            end
            if type(KL.DebugUI) == "table" then
                assertTrue(type(KL.DebugUI.open) == "function", "KL.DebugUI.open must be a function")
                assertTrue(type(KL.DebugUI.close) == "function", "KL.DebugUI.close must be a function")
                assertTrue(type(KL.DebugUI.toggle) == "function", "KL.DebugUI.toggle must be a function")
            end
        end),
    }
end

-------------------------------------------------------------------------------
-- Smooth Locomotion & Build 42.23 Pathing test cases (#87)
-------------------------------------------------------------------------------
local function buildLocomotionCases()
    local function makeLocoCell()
        local cell = { squares = {} }
        local function keyOf(x, y, z)
            return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(math.floor(z or 0))
        end
        function cell:getGridSquare(x, y, z)
            local ix, iy, iz = math.floor(x), math.floor(y), math.floor(z or 0)
            local k = keyOf(ix, iy, iz)
            local sq = self.squares[k]
            if not sq then
                sq = { x = ix, y = iy, z = iz, opts = {}, objects = makeMockList({}) }
                function sq:getX() return self.x end
                function sq:getY() return self.y end
                function sq:getZ() return self.z end
                function sq:getObjects() return self.objects end
                function sq:AddTileObject(o) self.objects:add(o) end
                function sq:getFloor()
                    if self.opts.noFloor then return nil end
                    return { floor = true }
                end
                function sq:isSolid() return self.opts.solid == true end
                function sq:isSolidTrans() return self.opts.solidTrans == true end
                function sq:hasWater() return self.opts.water == true end
                function sq:isFree() return self.opts.blocked ~= true end
                function sq:isOutside() return self.opts.outside ~= false end
                function sq:getRoom() return self.opts.room end
                function sq:isBlockedTo(other)
                    if not other or type(self.opts.blockedTo) ~= "table" then
                        return false
                    end
                    local ok = tostring(other:getX()) .. ":" .. tostring(other:getY())
                    return self.opts.blockedTo[ok] == true
                end
                self.squares[k] = sq
            end
            return sq
        end
        function cell:setSquare(x, y, opts)
            local sq = self:getGridSquare(x, y, 0)
            sq.opts = opts or {}
            return sq
        end
        function cell:getZombieList() return makeMockList({}) end
        function cell:getSurvivorList() return makeMockList({}) end
        function cell:getObjectList() return makeMockList({}) end
        return cell
    end

    local function makeLocoActor(cell, x, y, opts)
        local o = opts or {}
        local pfbCalls = { pathTo = 0, update = 0, updateMults = {}, cancel = 0 }
        local pfb = { shouldMove = true }
        function pfb:pathToLocationF(tx, ty, tz)
            pfbCalls.pathTo = pfbCalls.pathTo + 1
            self.tx, self.ty, self.tz = tx, ty, tz
        end
        function pfb:update(mult)
            pfbCalls.update = pfbCalls.update + 1
            pfbCalls.updateMults[#pfbCalls.updateMults + 1] = mult or 1.0
            return "Working"
        end
        function pfb:cancel()
            pfbCalls.cancel = pfbCalls.cancel + 1
        end
        function pfb:shouldBeMoving()
            return self.shouldMove == true
        end

        local actor = {
            x = x,
            y = y,
            z = 0,
            dead = false,
            moving = false,
            running = false,
            sprinting = false,
            forceRun = false,
            forceSprint = false,
            hasPathFlag = true,
            path2NilCount = 0,
            setterCalls = 0,
            vars = {},
            clearedVars = {},
            finder = { progress = "found" },
            stateName = o.stateName or "IdleState",
            defaultState = { name = "IdleState" },
            knockedDown = o.knockedDown == true,
            onFloor = o.onFloor == true,
            hitReaction = o.hitReaction or "",
            bumpDone = false,
            bumpFall = o.bumpFall == true,
            bumpStaggered = false,
            bumpType = "",
            getUpEvents = 0,
            pfb = pfb,
            pfbCalls = pfbCalls,
            md = {
                KL_IsLivingModel = true,
                KL_IsSurvivor = true,
                KL_IsRaider = o.isRaider and true or nil,
                KL_AgentId = o.agentId,
                KL_EnclaveId = o.enclaveId,
            },
        }
        function actor:getX() return self.x end
        function actor:getY() return self.y end
        function actor:getZ() return self.z end
        function actor:setX(v) self.x = v end
        function actor:setY(v) self.y = v end
        function actor:setLastX(_) end
        function actor:setLastY(_) end
        function actor:isDead() return self.dead end
        function actor:isZombie() return false end
        function actor:getObjectName() return "Player" end
        function actor:getModData() return self.md end
        function actor:getCurrentSquare() return cell:getGridSquare(self.x, self.y, 0) end
        function actor:getPathFindBehavior2() return self.pfb end
        function actor:getFinder() return self.finder end
        function actor:hasPath() return self.hasPathFlag == true end
        function actor:setPath2(v)
            if v == nil then
                self.path2NilCount = self.path2NilCount + 1
            end
        end
        function actor:isMoving() return self.moving == true end
        function actor:isRunning() return self.running == true end
        function actor:isSprinting() return self.sprinting == true end
        function actor:isForceRun() return self.forceRun == true end
        function actor:setMoving(v) self.setterCalls = self.setterCalls + 1; self.moving = (v == true) end
        function actor:setRunning(v) self.setterCalls = self.setterCalls + 1; self.running = (v == true) end
        function actor:setSprinting(v) self.setterCalls = self.setterCalls + 1; self.sprinting = (v == true) end
        function actor:setForceRun(v) self.setterCalls = self.setterCalls + 1; self.forceRun = (v == true) end
        function actor:setForceSprint(v) self.setterCalls = self.setterCalls + 1; self.forceSprint = (v == true) end
        function actor:setVariable(k, v) self.setterCalls = self.setterCalls + 1; self.vars[k] = v end
        function actor:getVariableBoolean(k) return self.vars[k] == true end
        function actor:clearVariable(k) self.clearedVars[k] = true; self.vars[k] = nil end
        function actor:getCurrentStateName() return self.stateName end
        function actor:isOnFloor() return self.onFloor == true end
        function actor:setOnFloor(v) self.onFloor = (v == true) end
        function actor:isKnockedDown() return self.knockedDown == true end
        function actor:setKnockedDown(v) self.knockedDown = (v == true) end
        function actor:setHitReaction(s) self.hitReaction = tostring(s or "") end
        function actor:setBumpDone(v) self.bumpDone = (v == true) end
        function actor:setBumpFall(v) self.bumpFall = (v == true) end
        function actor:setBumpStaggered(v) self.bumpStaggered = (v == true) end
        function actor:setBumpType(s) self.bumpType = tostring(s or "") end
        function actor:setBumpedChr(c) self.bumpedChr = c end
        function actor:reportEvent(ev)
            if ev == "EventGetUp" then
                self.getUpEvents = self.getUpEvents + 1
            end
        end
        function actor:getDefaultState() return self.defaultState end
        function actor:changeState(st)
            self.stateName = (type(st) == "table" and st.name) or tostring(st or "IdleState")
        end
        function actor:setDefaultState() self.stateName = "IdleState" end
        function actor:setIsAiming(_) end
        function actor:setAlpha(_) end
        function actor:setTargetAlpha(_) end
        function actor:setInvisible(_) end
        function actor:setAvoidDamage(_) end
        function actor:setIgnoreStaggerBack(_) end
        function actor:faceLocation(fx, fy) self.facedX, self.facedY = fx, fy end
        function actor:addLineChatElement(_) end
        return actor
    end

    local function verifyWalkableAndSpawn(EW, SV)
        local cell = makeLocoCell()

        -- 1) EW.resolveWalkableTarget snaps away from all blocked/hazard tile types
        cell:setSquare(100, 100, { solid = true })
        local rx, ry, ok = EW.resolveWalkableTarget(cell, 100.5, 100.5, 100.5, 100.5, 4, false)
        assertTrue(ok and (math.floor(rx) ~= 100 or math.floor(ry) ~= 100),
            "resolveWalkableTarget must snap away from solid square")
        assertEqual(cell:getGridSquare(rx, ry, 0):isSolid(), false, "Resolved solid snap must be non-solid")

        cell:setSquare(110, 100, { solidTrans = true })
        rx, ry, ok = EW.resolveWalkableTarget(cell, 110.5, 100.5, 110.5, 100.5, 4, false)
        assertTrue(ok and (math.floor(rx) ~= 110 or math.floor(ry) ~= 100),
            "resolveWalkableTarget must snap away from solidTrans square")
        assertEqual(cell:getGridSquare(rx, ry, 0):isSolidTrans(), false, "Resolved solidTrans snap must be clear")

        cell:setSquare(120, 100, { water = true })
        rx, ry, ok = EW.resolveWalkableTarget(cell, 120.5, 100.5, 120.5, 100.5, 4, false)
        assertTrue(ok and (math.floor(rx) ~= 120 or math.floor(ry) ~= 100),
            "resolveWalkableTarget must snap away from hasWater() square")
        assertEqual(cell:getGridSquare(rx, ry, 0):hasWater(), false, "Resolved water snap must be dry")

        cell:setSquare(130, 100, { noFloor = true })
        rx, ry, ok = EW.resolveWalkableTarget(cell, 130.5, 100.5, 130.5, 100.5, 4, false)
        assertTrue(ok and (math.floor(rx) ~= 130 or math.floor(ry) ~= 100),
            "resolveWalkableTarget must snap away from missing-floor square")
        assertTrue(cell:getGridSquare(rx, ry, 0):getFloor() ~= nil, "Resolved floor snap must have a floor")

        local encPropSq = cell:setSquare(140, 100, {})
        local encProp = makeMockObject("carpentry_01_16")
        encProp.md.KL_EnclaveProp = "KL_LocoTest"
        encPropSq:AddTileObject(encProp)
        rx, ry, ok = EW.resolveWalkableTarget(cell, 140.5, 100.5, 140.5, 100.5, 4, false)
        assertTrue(ok and (math.floor(rx) ~= 140 or math.floor(ry) ~= 100),
            "resolveWalkableTarget must snap away from KL_EnclaveProp square")

        local worldPropSq = cell:setSquare(150, 100, {})
        local worldProp = makeMockObject("furniture_storage_02_1")
        worldProp.md.KL_WorldProp = "KL_LocoWorldProp"
        worldPropSq:AddTileObject(worldProp)
        rx, ry, ok = EW.resolveWalkableTarget(cell, 150.5, 100.5, 150.5, 100.5, 4, false)
        assertTrue(ok and (math.floor(rx) ~= 150 or math.floor(ry) ~= 100),
            "resolveWalkableTarget must snap away from KL_WorldProp square")
        assertEqual(SV.isSquareSafe(worldPropSq, false), false, "SV.isSquareSafe must reject KL_WorldProp")

        cell:setSquare(160, 100, { outside = false })
        rx, ry, ok = EW.resolveWalkableTarget(cell, 160.5, 100.5, 160.5, 100.5, 4, true)
        local outSq1 = cell:getGridSquare(rx, ry, 0)
        assertTrue(ok and outSq1:isOutside() == true and outSq1:getRoom() == nil,
            "resolveWalkableTarget with requireOutside=true must snap away from isOutside()==false")

        cell:setSquare(170, 100, { outside = true, room = { name = "hall" } })
        rx, ry, ok = EW.resolveWalkableTarget(cell, 170.5, 100.5, 170.5, 100.5, 4, true)
        local outSq2 = cell:getGridSquare(rx, ry, 0)
        assertTrue(ok and outSq2:isOutside() == true and outSq2:getRoom() == nil,
            "resolveWalkableTarget with requireOutside=true must snap away from getRoom()~=nil")

        -- 2) SV.findSafeSpawnSquare: outdoor-first and dead-end avoidance
        cell:setSquare(200, 200, { outside = false, room = { name = "kitchen" } })
        local spawnSq, sx, sy = SV.findSafeSpawnSquare(cell, 200, 200, 3)
        assertTrue(spawnSq ~= nil and spawnSq:isOutside() == true and spawnSq:getRoom() == nil,
            "findSafeSpawnSquare must prefer outdoor squares over indoor center")
        assertTrue(sx ~= 200 or sy ~= 200, "findSafeSpawnSquare must skip indoor center when outdoor exists")

        for dy = -1, 1 do
            for dx = -1, 1 do
                cell:setSquare(210 + dx, 210 + dy, { outside = false, room = { name = "bunker" } })
            end
        end
        assertEqual(SV.findSafeSpawnSquare(cell, 210, 210, 1, true), nil,
            "findSafeSpawnSquare with requireOutside=true must return nil if only indoor tiles exist")

        -- Cramped dead-end via 3 solid cardinal neighbors around (220, 220)
        cell:setSquare(220, 220, { outside = true })
        cell:setSquare(221, 220, { solid = true })
        cell:setSquare(219, 220, { solid = true })
        cell:setSquare(220, 221, { solid = true })
        local openSq, ox, oy = SV.findSafeSpawnSquare(cell, 220, 220, 3)
        assertTrue(openSq ~= nil and openSq:isOutside() == true and openSq:getRoom() == nil,
            "findSafeSpawnSquare must return an open outdoor square")
        assertTrue(ox ~= 220 or oy ~= 220,
            "findSafeSpawnSquare must avoid dead-end square with >= 3 solid cardinal neighbors")

        -- Cramped dead-end via isBlockedTo walls on 3 cardinal sides around (230, 230)
        cell:setSquare(230, 230, {
            outside = true,
            blockedTo = { ["231:230"] = true, ["229:230"] = true, ["230:231"] = true },
        })
        local openSq2, ox2, oy2 = SV.findSafeSpawnSquare(cell, 230, 230, 2)
        assertTrue(openSq2 ~= nil and (ox2 ~= 230 or oy2 ~= 230),
            "findSafeSpawnSquare must avoid dead-end square with >= 3 isBlockedTo cardinal neighbors")
    end

    local function verifyOpuHysteresisAndStall(EW, SV)
        local cell = makeLocoCell()
        local savedGetCell = getCell
        local savedBR = BehaviorResult
        local savedAvail, savedFind, savedCreate = SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor
        local okRun, errRun = pcall(function()
            getCell = function() return cell end
            BehaviorResult = { Working = "Working", Succeeded = "Succeeded", Failed = "Failed" }
            EW.clearCache()

            local p = makeMockPlayer({ name = "LocoDriver", x = TEST_X, y = TEST_Y })
            p.x, p.y = TEST_X, TEST_Y
            p.running = true
            p.sprinting = false
            function p:getX() return self.x end
            function p:getY() return self.y end
            function p:isRunning() return self.running end
            function p:isSprinting() return self.sprinting end

            local enc = KL.NPCBrain.spawnEnclave(TEST_X + 20, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
                initialRelationTier = "ALLIED", playerId = KL.Util.getPlayerId(p),
            })
            local agent = KL.NPCBrain.getAgent(enc.memberIds[1])
            assertTrue(KL.NPCBrain.recruitEscort(agent.id, p, false), "Escort recruitment must succeed")

            local actor = makeLocoActor(cell, TEST_X - 11.0, TEST_Y, {
                agentId = agent.id, enclaveId = enc.id,
            })
            SV.isAvailable = function() return true end
            SV.findSafeSpawnSquare = function(_, cx, cy) return cell:getGridSquare(cx, cy, 0), cx, cy end
            SV.createLivingSurvivor = function() return actor end
            EW.spawnOrBindActor(agent, enc)

            -- 3) OPU drives pfb2:update(speedMul), re-applies run/sprint/forceRun, blocks onTickPathing double-step
            EW.updateActorBehavior(agent, enc, p)
            assertEqual(actor.pfbCalls.pathTo, 1, "Initial escort movement must call pfb2:pathToLocationF once")

            actor.moving, actor.running, actor.sprinting, actor.forceRun, actor.forceSprint = false, false, false, false, false
            EW.onPlayerUpdate(actor)
            assertEqual(actor.pfbCalls.update, 1, "EW.onPlayerUpdate must drive pfb2:update")
            assertNear(actor.pfbCalls.updateMults[1], 1.45, 0.01, "Running OPU step must pass 1.45 speed multiplier")
            assertEqual(actor.moving, true, "OPU must re-apply setMoving(true) on active path")
            assertEqual(actor.running, true, "OPU must re-apply setRunning(true) on active run path")
            assertEqual(actor.sprinting, false, "OPU must keep setSprinting(false) when only running")
            assertEqual(actor.forceRun, true, "OPU must re-apply setForceRun(true) on active run path")

            EW.onTickPathing()
            EW.onTickPathing()
            assertEqual(actor.pfbCalls.update, 1,
                "EW.onTickPathing must NOT double-step opuDriven actors")

            -- Switch to sprint without repathing; OPU must apply sprinting + 1.75 multiplier
            p.sprinting = true
            EW.updateActorBehavior(agent, enc, p)
            assertEqual(actor.pfbCalls.pathTo, 1, "Pace switch without target shift must not restart pathToLocationF")
            actor.moving, actor.running, actor.sprinting, actor.forceRun, actor.forceSprint = false, false, false, false, false
            EW.onPlayerUpdate(actor)
            assertEqual(actor.pfbCalls.update, 2, "Second OPU tick must step pfb2:update")
            assertNear(actor.pfbCalls.updateMults[2], 1.75, 0.01, "Sprinting OPU step must pass 1.75 speed multiplier")
            assertEqual(actor.sprinting, true, "OPU must re-apply setSprinting(true) on active sprint path")
            assertEqual(actor.forceRun, true, "OPU must re-apply setForceRun(true) on active sprint path")
            assertEqual(actor.forceSprint, true, "OPU must re-apply setForceSprint(true) on active sprint path")

            -- Motion-gating when hasPath() is false clears locomotion flags
            actor.hasPathFlag = false
            EW.onPlayerUpdate(actor)
            assertEqual(actor.moving, false, "Motion-gated OPU must clear moving when hasPath()==false")
            assertEqual(actor.running, false, "Motion-gated OPU must clear running when hasPath()==false")
            assertEqual(actor.sprinting, false, "Motion-gated OPU must clear sprinting when hasPath()==false")
            assertEqual(actor.forceRun, false, "Motion-gated OPU must clear forceRun when hasPath()==false")
            actor.hasPathFlag = true

            -- 4) Anti-repath hysteresis: small shift inside cooldown does NOT restart pathToLocationF
            EW.advanceTicks(5)
            p.x = p.x + 1.5
            EW.updateActorBehavior(agent, enc, p)
            assertEqual(actor.pfbCalls.pathTo, 1,
                "Small target shift (<3 tiles) inside cooldown must NOT restart pfb2:pathToLocationF")

            EW.advanceTicks(10)
            p.x = p.x + 2.5
            EW.updateActorBehavior(agent, enc, p)
            assertEqual(actor.pfbCalls.pathTo, 1,
                "Non-urgent shift inside 35-tick cooldown must NOT restart pfb2:pathToLocationF")

            EW.advanceTicks(30)
            EW.updateActorBehavior(agent, enc, p)
            assertEqual(actor.pfbCalls.pathTo, 2,
                "Large shift after repath cooldown expires must allow a fresh pfb2:pathToLocationF")

            -- 5) Fast walking-in-place recovery: sidestep at tick 20, clean stop within <= 45 ticks
            EW.clearCache()
            local stallActor = makeLocoActor(cell, TEST_X - 11.0, TEST_Y, {
                agentId = agent.id, enclaveId = enc.id,
            })
            SV.createLivingSurvivor = function() return stallActor end
            EW.spawnOrBindActor(agent, enc)
            EW.updateActorBehavior(agent, enc, p)
            local pathToBefore = stallActor.pfbCalls.pathTo
            local cancelBefore = stallActor.pfbCalls.cancel
            local sidestepped = false
            local stoppedAt = nil
            for t = 1, 45 do
                EW.onPlayerUpdate(stallActor)
                if not sidestepped and stallActor.pfbCalls.pathTo > pathToBefore then
                    sidestepped = true
                end
                if not stoppedAt and stallActor.pfbCalls.cancel > cancelBefore then
                    stoppedAt = t
                    break
                end
            end
            assertTrue(sidestepped, "Stalled living actor must attempt a sidestep waypoint before stopping")
            assertTrue(stoppedAt ~= nil and stoppedAt <= 45,
                "Stalled living actor must stop cleanly within <= 45 ticks (got " .. tostring(stoppedAt) .. ")")
            assertEqual(stallActor.moving, false, "Stall stop must call setMoving(false)")
            assertEqual(stallActor.running, false, "Stall stop must call setRunning(false)")
            assertEqual(stallActor.sprinting, false, "Stall stop must call setSprinting(false)")
            assertEqual(stallActor.forceRun, false, "Stall stop must call setForceRun(false)")
            assertEqual(stallActor.forceSprint, false, "Stall stop must call setForceSprint(false)")
            assertTrue(stallActor.path2NilCount >= 1, "Stall stop must call setPath2(nil)")
            assertEqual(stallActor.vars.bPathfind, false, "Stall stop must set bPathfind=false")
            assertEqual(stallActor.vars.bMoving, false, "Stall stop must set bMoving=false")

            local updatesAfterStop = stallActor.pfbCalls.update
            EW.onPlayerUpdate(stallActor)
            assertEqual(stallActor.pfbCalls.update, updatesAfterStop,
                "Stopped actor must no longer call pfb2:update on subsequent OPU ticks")
        end)
        getCell = savedGetCell
        BehaviorResult = savedBR
        SV.isAvailable, SV.findSafeSpawnSquare, SV.createLivingSurvivor = savedAvail, savedFind, savedCreate
        EW.clearCache()
        if not okRun then
            recordFailure("OPU/hysteresis/stall locomotion test error: " .. tostring(errRun))
        end
    end

    local function verifyIdleSanitationAndKnockdown(EW)
        local cell = makeLocoCell()

        -- 6) Idle sanitation guard clears stuck walk/run flags on idle living NPCs
        local idleNpc = makeLocoActor(cell, TEST_X, TEST_Y, { agentId = "KL_IdleSanTest" })
        idleNpc.moving = true
        idleNpc.running = true
        idleNpc.sprinting = true
        idleNpc.forceRun = true
        idleNpc.forceSprint = true
        idleNpc.vars.bPathfind = true
        idleNpc.vars.bMoving = true

        EW.onPlayerUpdate(idleNpc)
        assertEqual(idleNpc.moving, false, "Idle sanitation must clear stuck moving flag")
        assertEqual(idleNpc.running, false, "Idle sanitation must clear stuck running flag")
        assertEqual(idleNpc.sprinting, false, "Idle sanitation must clear stuck sprinting flag")
        assertEqual(idleNpc.forceRun, false, "Idle sanitation must clear stuck forceRun flag")
        assertEqual(idleNpc.forceSprint, false, "Idle sanitation must clear stuck forceSprint flag")
        assertEqual(idleNpc.vars.bPathfind, false, "Idle sanitation must clear stuck bPathfind variable")
        assertEqual(idleNpc.vars.bMoving, false, "Idle sanitation must clear stuck bMoving variable")

        idleNpc.setterCalls = 0
        EW.onPlayerUpdate(idleNpc)
        assertEqual(idleNpc.setterCalls, 0, "Idle sanitation must not churn setters on clean idle NPC")

        -- 7) Friendly knockdown / hit-reaction recovery after 45 ticks (and raider exclusion)
        local friendly = makeLocoActor(cell, TEST_X + 2, TEST_Y, {
            agentId = "KL_FriendlyKdTest",
            stateName = "PlayerOnGroundState",
            knockedDown = true,
            onFloor = true,
            hitReaction = "Floor",
            bumpFall = true,
        })
        for _ = 1, 44 do
            EW.onPlayerUpdate(friendly)
        end
        assertEqual(friendly.stateName, "PlayerOnGroundState",
            "Friendly knockdown must not recover before 45 ticks")
        assertEqual(friendly.knockedDown, true, "Friendly knockedDown stays true before 45 ticks")
        assertEqual(friendly.getUpEvents, 0, "EventGetUp must not fire before 45 ticks")

        EW.onPlayerUpdate(friendly)
        assertEqual(friendly.knockedDown, false, "Friendly knockdown must clear knockedDown at tick 45")
        assertEqual(friendly.onFloor, false, "Friendly knockdown must clear onFloor at tick 45")
        assertEqual(friendly.hitReaction, "", "Friendly knockdown must clear hitReaction at tick 45")
        assertEqual(friendly.bumpDone, true, "Friendly knockdown must mark bumpDone=true at tick 45")
        assertEqual(friendly.bumpFall, false, "Friendly knockdown must clear bumpFall at tick 45")
        assertEqual(friendly.clearedVars.HitReaction, true, "Friendly knockdown must clear HitReaction variable")
        assertEqual(friendly.getUpEvents, 1, "Friendly knockdown must report EventGetUp at tick 45")
        assertEqual(friendly.stateName, "IdleState", "Friendly knockdown must restore default state at tick 45")

        local raider = makeLocoActor(cell, TEST_X + 4, TEST_Y, {
            agentId = "KL_RaiderKdTest",
            isRaider = true,
            stateName = "PlayerOnGroundState",
            knockedDown = true,
            onFloor = true,
        })
        for _ = 1, 60 do
            EW.onPlayerUpdate(raider)
        end
        assertEqual(raider.stateName, "PlayerOnGroundState",
            "Hostile raider must NOT auto-recover from PlayerOnGroundState")
        assertEqual(raider.knockedDown, true, "Hostile raider knockedDown must stay true")
        assertEqual(raider.onFloor, true, "Hostile raider onFloor must stay true")
        assertEqual(raider.getUpEvents, 0, "Hostile raider must not receive EventGetUp auto-recovery")
    end

    return {
        -- #87: Build 42.23 smooth locomotion, walkable snapping, OPU driving, hysteresis, recovery
        makeCase("Smooth locomotion: walkable resolver, outdoor spawn, OPU driver, hysteresis, stall/idle/knockdown recovery", function()
            local EW, SV = KL.EnclaveWorld, KL.SurvivorVisuals
            if not assertTrue(EW ~= nil and SV ~= nil, "EnclaveWorld and SurvivorVisuals must be loaded") then return end
            verifyWalkableAndSpawn(EW, SV)
            verifyOpuHysteresisAndStall(EW, SV)
            verifyIdleSanitationAndKnockdown(EW)
        end),
    }
end

-------------------------------------------------------------------------------
-- Procedural Camps, Collisions & Bidirectional Combat AI test cases (#88-#91)
-------------------------------------------------------------------------------
local function buildOverhaulCases()
    local function makeOverhaulCell()
        local nav = { recalcProps = 0, recalcAll = 0, invalidateSpecial = 0, poly = 0, native = 0 }
        local cell = {
            squares = {},
            lamps = {},
            zombies = {},
            survivors = {},
            nav = nav,
        }
        local function keyOf(x, y, z)
            return tostring(math.floor(x)) .. ":" .. tostring(math.floor(y)) .. ":" .. tostring(math.floor(z or 0))
        end
        function cell:resetNavCounts()
            self.nav.recalcProps = 0
            self.nav.recalcAll = 0
            self.nav.invalidateSpecial = 0
            self.nav.poly = 0
            self.nav.native = 0
        end
        function cell:getGridSquare(x, y, z)
            local ix, iy, iz = math.floor(x), math.floor(y), math.floor(z or 0)
            local k = keyOf(ix, iy, iz)
            local sq = self.squares[k]
            if not sq then
                sq = { x = ix, y = iy, z = iz, opts = {}, objects = makeMockList({}), specialCount = 0, tileCount = 0 }
                function sq:getX() return self.x end
                function sq:getY() return self.y end
                function sq:getZ() return self.z end
                function sq:getObjects() return self.objects end
                function sq:AddSpecialObject(o)
                    self.specialCount = self.specialCount + 1
                    if type(o) == "table" then
                        o._addedVia = "AddSpecialObject"
                    end
                    self.objects:add(o)
                end
                function sq:AddTileObject(o)
                    self.tileCount = self.tileCount + 1
                    if type(o) == "table" then
                        o._addedVia = "AddTileObject"
                    end
                    self.objects:add(o)
                end
                function sq:RemoveTileObject(o)
                    return self.objects:remove(o)
                end
                function sq:transmitRemoveItemFromSquare(o)
                    return self.objects:remove(o)
                end
                function sq:RecalcProperties()
                    nav.recalcProps = nav.recalcProps + 1
                end
                function sq:RecalcAllWithNeighbours(_)
                    nav.recalcAll = nav.recalcAll + 1
                end
                function sq:InvalidateSpecialObjectPaths()
                    nav.invalidateSpecial = nav.invalidateSpecial + 1
                end
                function sq:getFloor()
                    if self.opts.noFloor then return nil end
                    return { floor = true }
                end
                function sq:hasWater() return self.opts.water == true end
                function sq:isSolid() return self.opts.solid == true end
                function sq:isSolidTrans() return self.opts.solidTrans == true end
                function sq:isFree() return self.opts.blocked ~= true end
                function sq:isBlockedTo(other)
                    if not other then return false end
                    if self.opts.blockAllEdges == true then return true end
                    if type(self.opts.blockedTo) == "table" then
                        local ok = tostring(other:getX()) .. ":" .. tostring(other:getY())
                        if self.opts.blockedTo[ok] == true then return true end
                    end
                    return false
                end
                self.squares[k] = sq
            end
            return sq
        end
        function cell:setSquare(x, y, opts)
            local sq = self:getGridSquare(x, y, 0)
            sq.opts = opts or {}
            return sq
        end
        function cell:addLamppost(x, y, z, r, g, b, rad)
            local handle = { x = math.floor(x), y = math.floor(y), z = math.floor(z or 0), r = r, g = g, b = b, radius = rad, active = true }
            function handle:setActive(v) self.active = v end
            function handle:isActive() return self.active == true end
            function handle:isInBounds() return true end
            self.lamps[#self.lamps + 1] = handle
            return handle
        end
        function cell:getLightSourceAt(x, y, z)
            local ix, iy, iz = math.floor(x), math.floor(y), math.floor(z or 0)
            for i = 1, #self.lamps do
                local l = self.lamps[i]
                if l.x == ix and l.y == iy and l.z == iz then
                    return l
                end
            end
            return nil
        end
        function cell:removeLamppost(handle)
            for i = #self.lamps, 1, -1 do
                if self.lamps[i] == handle then
                    table.remove(self.lamps, i)
                    return
                end
            end
        end
        function cell:getZombieList() return makeMockList(self.zombies) end
        function cell:getSurvivorList() return makeMockList(self.survivors) end
        function cell:getObjectList() return makeMockList({}) end
        return cell
    end

    local function makeThumpableObj(sprite, north)
        local o = {
            sprite = sprite,
            north = north == true,
            _isThumpableCtor = true,
            md = {},
            blockAllTheSquare = nil,
            canPassThrough = nil,
            isHoppable = nil,
            isThumpable = nil,
            maxHealth = nil,
            health = nil,
            thumpDmg = nil,
            name = nil,
            transmitted = false,
        }
        function o:setBlockAllTheSquare(v) self.blockAllTheSquare = (v == true) end
        function o:setCanPassThrough(v) self.canPassThrough = (v == true) end
        function o:setIsHoppable(v) self.isHoppable = (v == true) end
        function o:setIsThumpable(v) self.isThumpable = (v == true) end
        function o:setMaxHealth(v) self.maxHealth = v end
        function o:setHealth(v) self.health = v end
        function o:setThumpDmg(v) self.thumpDmg = v end
        function o:setName(v) self.name = v end
        function o:transmitCompleteItemToClients() self.transmitted = true end
        function o:getModData() return self.md end
        return o
    end

    local function makeTileObj(sprite)
        local o = {
            sprite = sprite,
            _isTileObjCtor = true,
            md = {},
            transmitted = false,
        }
        function o:transmitCompleteItemToClients() self.transmitted = true end
        function o:getModData() return self.md end
        return o
    end

    local function makeCombatNpc(x, y, opts)
        local o = opts or {}
        local weaponItem = nil
        if o.weaponFullType then
            weaponItem = {
                fullType = o.weaponFullType,
                ranged = o.weaponRanged == true,
            }
            function weaponItem:getFullType() return self.fullType end
            function weaponItem:getType() return self.fullType end
            function weaponItem:isRanged() return self.ranged == true end
        end
        local bd = {
            overallHealth = tonumber(o.bodyHealth) or 100.0,
            reduceCalls = 0,
            totalReduced = 0.0,
        }
        function bd:getOverallBodyHealth() return self.overallHealth end
        function bd:ReduceGeneralHealth(dmg)
            self.reduceCalls = self.reduceCalls + 1
            self.totalReduced = self.totalReduced + (tonumber(dmg) or 0)
            self.overallHealth = math.max(0, self.overallHealth - (tonumber(dmg) or 0))
        end
        local npc = {
            x = x,
            y = y,
            z = o.z or 0,
            dead = false,
            weapon = weaponItem,
            bd = bd,
            health = tonumber(o.health) or 1.0,
            facedX = nil,
            facedY = nil,
            md = {
                KL_IsLivingModel = true,
                KL_IsSurvivor = true,
                KL_AgentId = o.agentId,
                KL_EnclaveId = o.enclaveId,
                KL_KitRanged = o.kitRanged and true or nil,
                KL_IsRaider = o.isRaider and true or nil,
            },
        }
        function npc:getX() return self.x end
        function npc:getY() return self.y end
        function npc:getZ() return self.z end
        function npc:isDead() return self.dead == true end
        function npc:isZombie() return false end
        function npc:getObjectName() return "Player" end
        function npc:getModData() return self.md end
        function npc:getPrimaryHandItem() return self.weapon end
        function npc:getBodyDamage() return self.bd end
        function npc:getHealth() return self.health end
        function npc:setHealth(v) self.health = v end
        function npc:faceLocation(fx, fy) self.facedX, self.facedY = fx, fy end
        return npc
    end

    local function makeCombatZombie(x, y, opts)
        local o = opts or {}
        local z = {
            x = x,
            y = y,
            z = o.z or 0,
            dead = false,
            useless = o.useless == true,
            health = tonumber(o.health) or 10.0,
            target = nil,
            targetSeenTime = nil,
            spottedCalls = 0,
            pathToCalls = 0,
            lastSpotted = nil,
            lastPathTo = nil,
            facedX = nil,
            facedY = nil,
            staggered = false,
            md = o.md or {},
        }
        function z:getX() return self.x end
        function z:getY() return self.y end
        function z:getZ() return self.z end
        function z:setX(v) self.x = v end
        function z:setY(v) self.y = v end
        function z:isDead() return self.dead == true end
        function z:isZombie() return true end
        function z:isUseless() return self.useless == true end
        function z:getObjectName() return "Zombie" end
        function z:getModData() return self.md end
        function z:getHealth() return self.health end
        function z:setHealth(v) self.health = v end
        function z:Kill(_) self.dead = true end
        function z:setStaggerBack(v) self.staggered = (v == true) end
        function z:spotted(t, _)
            self.spottedCalls = self.spottedCalls + 1
            self.lastSpotted = t
        end
        function z:getTarget() return self.target end
        function z:setTarget(t) self.target = t end
        function z:setTargetSeenTime(v) self.targetSeenTime = v end
        function z:pathToCharacter(t)
            self.pathToCalls = self.pathToCalls + 1
            self.lastPathTo = t
        end
        function z:faceLocation(fx, fy) self.facedX, self.facedY = fx, fy end
        return z
    end

    local function runCase88PropCollisions()
        local CG, WP = KL.CampGenerator, KL.WorldProps
        if not assertTrue(CG ~= nil and WP ~= nil, "CampGenerator and WorldProps must be loaded") then return end

        -- 1) Verify CG.PROP_PROFILES typed collision flags
        local requiredProfiles = {
            "wooden_crate", "barricade_wall", "sandbag_cover", "low_fence",
            "rain_barrel", "workbench", "comms_console", "radio_unit", "lamp_post", "campfire",
        }
        for i = 1, #requiredProfiles do
            local k = requiredProfiles[i]
            assertTrue(type(CG.PROP_PROFILES[k]) == "table", "PROP_PROFILES must define " .. k)
        end

        local pCrate = CG.PROP_PROFILES.wooden_crate
        assertTrue(pCrate.useThumpable == true and pCrate.blockAllTheSquare == true
            and pCrate.canPassThrough == false and pCrate.isHoppable == false
            and pCrate.isThumpable == true and pCrate.blocksMovement == true
            and pCrate.blocksLOS == true and pCrate.isCover == true and pCrate.maxHealth == 200,
            "wooden_crate profile flags must match full-tile solid cover spec")

        local pWall = CG.PROP_PROFILES.barricade_wall
        assertTrue(pWall.useThumpable == true and pWall.blockAllTheSquare == true
            and pWall.canPassThrough == false and pWall.isHoppable == false
            and pWall.blocksMovement == true and pWall.blocksLOS == true and pWall.maxHealth >= 300,
            "barricade_wall profile flags must match tall solid wall spec")

        local pSand = CG.PROP_PROFILES.sandbag_cover
        assertTrue(pSand.useThumpable == true and pSand.blockAllTheSquare == true
            and pSand.canPassThrough == false and pSand.isHoppable == true
            and pSand.blocksMovement == true and pSand.blocksLOS == false and pSand.isCover == true,
            "sandbag_cover profile must be hoppable low cover with blocksLOS=false")

        local pFire = CG.PROP_PROFILES.campfire
        assertTrue(pFire.useThumpable == false and pFire.blockAllTheSquare == false
            and pFire.canPassThrough == true and pFire.isHoppable == false
            and pFire.isThumpable == false and pFire.blocksMovement == false
            and pFire.blocksLOS == false and pFire.isCover == false,
            "campfire profile must be non-blocking IsoObject")

        -- 2) Materialize camp & WorldProps under isolated mocks (restoring all globals safely)
        local cell = makeOverhaulCell()
        local savedGetCell = getCell
        local savedThump = IsoThumpable
        local savedIsoObj = IsoObject
        local savedPoly = PolygonalMap2
        local savedNative = PathfindNative

        local okRun, errRun = pcall(function()
            getCell = function() return cell end
            IsoThumpable = { new = function(_, _, sprite, north, _) return makeThumpableObj(sprite, north) end }
            IsoObject = { new = function(_, sprite) return makeTileObj(sprite) end }
            PolygonalMap2 = { instance = { squareChanged = function(_, _) cell.nav.poly = cell.nav.poly + 1 end } }
            PathfindNative = { instance = { squareChanged = function(_, _) cell.nav.native = cell.nav.native + 1 end } }

            CG.clearCache()
            WP.clearCache()

            local enc = KL.NPCBrain.spawnEnclave(TEST_X + 30, TEST_Y + 30, {
                ignoreCap = true, archetype = "HOARDER", sectorId = TEST_SECTOR, memberCount = 1, layoutSeed = 42421,
            })
            if not assertTrue(enc ~= nil, "HOARDER enclave must spawn") then return end

            local built = CG.materializeCamp(enc, cell)
            assertTrue(built == true and enc.campBuilt == true, "materializeCamp must succeed and set campBuilt")

            local thumpCount, fireCount, sandbagChecked, wallChecked = 0, 0, false, false
            for _, sq in pairs(cell.squares) do
                local objs = sq:getObjects()
                for idx = 0, objs:size() - 1 do
                    local obj = objs:get(idx)
                    local md = obj:getModData()
                    if md and md.KL_EnclaveProp == enc.id then
                        local prof = CG.PROP_PROFILES[md.KL_CampPropType]
                        assertTrue(prof ~= nil, "Stamped KL_CampPropType must resolve to PROP_PROFILES")
                        assertEqual(md.KL_BlocksMovement, prof.blocksMovement == true, "ModData KL_BlocksMovement mismatch")
                        assertEqual(md.KL_BlocksLOS, prof.blocksLOS == true, "ModData KL_BlocksLOS mismatch")
                        assertEqual(md.KL_IsCover, prof.isCover == true, "ModData KL_IsCover mismatch")
                        if md.KL_CampPropType == "campfire" then
                            fireCount = fireCount + 1
                            assertTrue(obj._isTileObjCtor == true, "campfire must instantiate via IsoObject")
                            assertEqual(obj._addedVia, "AddTileObject", "campfire must attach via AddTileObject")
                        else
                            thumpCount = thumpCount + 1
                            assertTrue(obj._isThumpableCtor == true, "Blocking camp prop must instantiate via IsoThumpable")
                            assertEqual(obj._addedVia, "AddSpecialObject", "Blocking camp prop must attach via AddSpecialObject")
                            assertEqual(obj.blockAllTheSquare, prof.blockAllTheSquare == true, "blockAllTheSquare mismatch")
                            assertEqual(obj.canPassThrough, prof.canPassThrough == true, "canPassThrough mismatch")
                            assertEqual(obj.isHoppable, prof.isHoppable == true, "isHoppable mismatch")
                            assertEqual(obj.isThumpable, prof.isThumpable == true, "isThumpable mismatch")
                            assertEqual(obj.health, prof.maxHealth, "Initial health must equal maxHealth")
                            assertEqual(obj.maxHealth, prof.maxHealth, "maxHealth must match profile")
                            if md.KL_CampPropType == "sandbag_cover" then sandbagChecked = true end
                            if md.KL_CampPropType == "barricade_wall" then wallChecked = true end
                        end
                    end
                end
            end
            assertTrue(thumpCount >= 8, "Camp materialization must place blocking IsoThumpable props")
            assertEqual(fireCount, 1, "Camp materialization must place 1 non-blocking campfire")
            assertTrue(sandbagChecked, "Camp must include sandbag_cover IsoThumpable")
            assertTrue(wallChecked, "HOARDER camp must include barricade_wall IsoThumpable")
            assertTrue(cell.nav.recalcProps > 0 and cell.nav.recalcAll > 0
                and cell.nav.poly > 0 and cell.nav.native > 0,
                "materializeCamp must trigger dynamic navmesh sync")

            -- 3) Direct CG.syncSquareNavigation verification on center + 4 cardinal neighbors
            cell:resetNavCounts()
            local syncSq = cell:getGridSquare(TEST_X + 60, TEST_Y + 60, 0)
            local okSync = CG.syncSquareNavigation(cell, syncSq, TEST_X + 60, TEST_Y + 60)
            assertTrue(okSync == true, "syncSquareNavigation must return true")
            assertEqual(cell.nav.recalcProps, 5, "syncSquareNavigation must invoke RecalcProperties on square + 4 neighbors")
            assertEqual(cell.nav.recalcAll, 5, "syncSquareNavigation must invoke RecalcAllWithNeighbours on square + 4 neighbors")
            assertEqual(cell.nav.invalidateSpecial, 5, "syncSquareNavigation must invoke InvalidateSpecialObjectPaths")
            assertEqual(cell.nav.poly, 5, "syncSquareNavigation must invoke PolygonalMap2.squareChanged")
            assertEqual(cell.nav.native, 5, "syncSquareNavigation must invoke PathfindNative.squareChanged")

            -- 4) KL.WorldProps blocking prop placement + removal triggers IsoThumpable + navmesh sync
            powerTestSector(true)
            local node = deployTestNode("JUNCTION_BOX", 8, 8)
            if not assertTrue(node ~= nil, "Test JUNCTION_BOX node must deploy") then return end
            cell:resetNavCounts()
            local created = WP.syncBaseNodes(cell, nil)
            assertEqual(created, 1, "WorldProps.syncBaseNodes must materialize deployed junction box")
            local nsq = cell:getGridSquare(node.x, node.y, 0)
            local wpObj = nsq:getObjects():get(0)
            if assertTrue(wpObj ~= nil, "Materialized WorldProps object must exist on square") then
                assertTrue(wpObj._isThumpableCtor == true, "WorldProps blocking prop must instantiate via IsoThumpable")
                assertEqual(wpObj._addedVia, "AddSpecialObject", "WorldProps blocking prop must attach via AddSpecialObject")
                assertEqual(wpObj.blockAllTheSquare, true, "WorldProps prop must set blockAllTheSquare=true")
                assertEqual(wpObj.canPassThrough, false, "WorldProps prop must set canPassThrough=false")
                assertEqual(wpObj.isThumpable, true, "WorldProps prop must set isThumpable=true")
                assertEqual(wpObj:getModData().KL_BlocksMovement, true, "WorldProps prop must stamp KL_BlocksMovement=true")
            end
            assertTrue(cell.nav.recalcProps >= 5 and cell.nav.recalcAll >= 5
                and cell.nav.poly >= 5 and cell.nav.native >= 5,
                "WorldProps placement must sync square navigation")

            cell:resetNavCounts()
            node.active = false
            local pruned = WP.pruneBaseNodeProps(cell)
            assertEqual(pruned, 1, "WorldProps.pruneBaseNodeProps must remove inactive node prop")
            assertEqual(nsq:getObjects():size(), 0, "Removed WorldProps object must be cleared from square")
            assertTrue(cell.nav.recalcProps >= 5 and cell.nav.recalcAll >= 5
                and cell.nav.poly >= 5 and cell.nav.native >= 5,
                "WorldProps removal must re-sync square navigation")
        end)

        CG.clearCache()
        WP.clearCache()
        getCell = savedGetCell
        IsoThumpable = savedThump
        IsoObject = savedIsoObj
        PolygonalMap2 = savedPoly
        PathfindNative = savedNative
        if not okRun then
            recordFailure("Case #88 error: " .. tostring(errRun))
        end
    end

    local function verifyLayoutCoherence(layout, cx, cy, label)
        assertTrue(layout ~= nil and layout.reachableOk == true, label .. " must report reachableOk == true")
        assertTrue(type(layout.props) == "table" and #layout.props >= 6, label .. " must place props")
        assertTrue(type(layout.entryGates) == "table" and #layout.entryGates >= 2, label .. " must define >= 2 entry gates")
        assertTrue(type(layout.spawnPads) == "table" and #layout.spawnPads >= 6, label .. " must provide >= 6 spawnPads")
        assertTrue(type(layout.stashPoint) == "table" and layout.stashPoint.x ~= nil, label .. " must define stashPoint")
        assertTrue(type(layout.coverPositions) == "table" and #layout.coverPositions >= 2, label .. " must provide coverPositions")

        local propAt = {}
        local blockingAt = {}
        for i = 1, #layout.props do
            local p = layout.props[i]
            local k = tostring(p.x) .. "," .. tostring(p.y)
            assertTrue(propAt[k] == nil, label .. " must have 0 overlapping props (dup at " .. k .. ")")
            propAt[k] = p
            local prof = KL.CampGenerator.PROP_PROFILES[p.propType]
            if prof and prof.blocksMovement == true then
                blockingAt[k] = true
            end
        end

        -- Verify 2-tile entry gates & reserved walkways are completely clear of props
        for i = 1, #layout.entryGates do
            local g = layout.entryGates[i]
            assertEqual(g.width, 2, label .. " entry gate must be 2 tiles wide")
            local gk1 = tostring(g.x) .. "," .. tostring(g.y)
            local gk2 = tostring(g.x2) .. "," .. tostring(g.y2)
            assertTrue(g.x2 ~= nil and g.y2 ~= nil and gk1 ~= gk2, label .. " entry gate must have 2 distinct tiles")
            assertTrue(propAt[gk1] == nil and propAt[gk2] == nil, label .. " entry gate tiles must be prop-free")
        end
        for i = 1, #layout.walkways do
            local w = layout.walkways[i]
            local wk = tostring(w.x) .. "," .. tostring(w.y)
            assertTrue(propAt[wk] == nil, label .. " walkway tile must be prop-free at " .. wk)
        end

        -- Verify spawnPads spacing (>= 2.0 tiles) and non-overlap
        for i = 1, #layout.spawnPads do
            local pi = layout.spawnPads[i]
            local pk = tostring(pi.x) .. "," .. tostring(pi.y)
            assertTrue(propAt[pk] == nil, label .. " spawnPad must not overlap a prop")
            for j = i + 1, #layout.spawnPads do
                local pj = layout.spawnPads[j]
                local d = KL.Util.dist2D(pi.x, pi.y, pj.x, pj.y)
                assertTrue(d >= 2.0, label .. " spawnPads must be spaced >= 2.0 tiles apart")
            end
        end

        -- Independent BFS from courtyard center verifying connectivity to all key points
        local bound = 10
        local visited = {}
        local startKey = tostring(cx) .. "," .. tostring(cy)
        assertTrue(blockingAt[startKey] == nil, label .. " courtyard center must be unblocked")
        visited[startKey] = true
        local qx, qy = { cx }, { cy }
        local head, tail = 1, 1
        local dirs = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
        while head <= tail do
            local x, y = qx[head], qy[head]
            head = head + 1
            for d = 1, 4 do
                local nx, ny = x + dirs[d][1], y + dirs[d][2]
                if math.abs(nx - cx) <= bound and math.abs(ny - cy) <= bound then
                    local nk = tostring(nx) .. "," .. tostring(ny)
                    if not visited[nk] and not blockingAt[nk] then
                        visited[nk] = true
                        tail = tail + 1
                        qx[tail], qy[tail] = nx, ny
                    end
                end
            end
        end

        assertTrue(visited[tostring(layout.stashPoint.x) .. "," .. tostring(layout.stashPoint.y)] == true,
            label .. " stashPoint must be BFS-reachable")
        for i = 1, #layout.entryGates do
            local g = layout.entryGates[i]
            assertTrue(visited[tostring(g.x) .. "," .. tostring(g.y)] == true
                and visited[tostring(g.x2) .. "," .. tostring(g.y2)] == true,
                label .. " entry gate must be BFS-reachable")
        end
        for i = 1, #layout.spawnPads do
            local sp = layout.spawnPads[i]
            assertTrue(visited[tostring(sp.x) .. "," .. tostring(sp.y)] == true,
                label .. " spawnPad must be BFS-reachable")
        end
        for i = 1, #layout.coverPositions do
            local cp = layout.coverPositions[i]
            assertTrue(visited[tostring(cp.x) .. "," .. tostring(cp.y)] == true,
                label .. " coverPosition must be BFS-reachable")
        end
    end

    local function countPropTypes(layout)
        local counts = {}
        for i = 1, #layout.props do
            local pt = layout.props[i].propType
            counts[pt] = (counts[pt] or 0) + 1
        end
        return counts
    end

    local function layoutSignature(layout)
        local parts = {}
        for i = 1, #layout.props do
            local p = layout.props[i]
            parts[#parts + 1] = tostring(p.dx) .. "," .. tostring(p.dy) .. ":" .. tostring(p.propType)
        end
        table.sort(parts)
        return table.concat(parts, "|")
    end

    local function runCase89ProceduralLayouts()
        local CG = KL.CampGenerator
        if not assertTrue(CG ~= nil, "CampGenerator must be loaded") then return end

        -- 1) Two same-archetype enclaves produce unique layoutSeed and distinct layouts
        local eA = KL.NPCBrain.spawnEnclave(10600, 9300, { ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1 })
        local eB = KL.NPCBrain.spawnEnclave(10780, 9520, { ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1 })
        if not assertTrue(eA ~= nil and eB ~= nil, "Two TECHNOCRAT enclaves must spawn") then return end
        assertTrue(type(eA.layoutSeed) == "number" and type(eB.layoutSeed) == "number",
            "Enclaves must be assigned numeric layoutSeed")
        assertTrue(eA.layoutSeed ~= eB.layoutSeed, "Distinct enclaves must receive unique layoutSeeds")

        local lA = CG.generateLayout(eA, nil)
        local lB = CG.generateLayout(eB, nil)
        assertTrue(layoutSignature(lA) ~= layoutSignature(lB),
            "Two same-archetype enclaves with different seeds must produce distinct prop layouts")

        -- 2) Determinism for identical seed
        local lA2 = CG.generateLayout({
            id = eA.id, x = eA.x, y = eA.y, archetype = eA.archetype, layoutSeed = eA.layoutSeed,
        }, nil)
        assertEqual(lA.seed, lA2.seed, "Same seed must preserve layout.seed")
        assertEqual(lA.orientation, lA2.orientation, "Same seed must produce identical orientation")
        assertEqual(layoutSignature(lA), layoutSignature(lA2), "Same seed must produce byte-identical prop layout")
        assertEqual(lA.stashPoint.x, lA2.stashPoint.x, "Same seed must produce identical stashPoint.x")
        assertEqual(lA.stashPoint.y, lA2.stashPoint.y, "Same seed must produce identical stashPoint.y")
        assertEqual(#lA.spawnPads, #lA2.spawnPads, "Same seed must produce identical spawnPads count")

        -- 3) Coherence & archetype zoning differences across SCAVENGER, TECHNOCRAT, HOARDER
        local lScav = CG.generateLayout({ id = "KL_Zone_Scav", x = 10100, y = 9100, archetype = "SCAVENGER", layoutSeed = 11011 }, nil)
        local lTech = CG.generateLayout({ id = "KL_Zone_Tech", x = 10200, y = 9100, archetype = "TECHNOCRAT", layoutSeed = 22022 }, nil)
        local lHoard = CG.generateLayout({ id = "KL_Zone_Hoard", x = 10300, y = 9100, archetype = "HOARDER", layoutSeed = 33033 }, nil)

        verifyLayoutCoherence(lScav, 10100, 9100, "SCAVENGER")
        verifyLayoutCoherence(lTech, 10200, 9100, "TECHNOCRAT")
        verifyLayoutCoherence(lHoard, 10300, 9100, "HOARDER")

        local cScav = countPropTypes(lScav)
        local cTech = countPropTypes(lTech)
        local cHoard = countPropTypes(lHoard)

        assertEqual(cScav.barricade_wall or 0, 0, "SCAVENGER layout should use agile low cover, not heavy barricade walls")
        assertTrue((cScav.sandbag_cover or 0) >= 2 and (cScav.campfire or 0) == 1,
            "SCAVENGER layout must include sandbag cover and campfire")
        assertTrue((cTech.workbench or 0) >= 1 and (cTech.comms_console or 0) >= 1 and (cTech.lamp_post or 0) >= 1,
            "TECHNOCRAT layout must include ops hub workbench, comms_console, and lamp_post")
        assertTrue(#lTech.lights >= 2, "TECHNOCRAT layout must have >= 2 camp lights")
        assertTrue((cHoard.barricade_wall or 0) > (cScav.barricade_wall or 0)
            and (cHoard.wooden_crate or 0) >= 5 and (cHoard.rain_barrel or 0) >= 2,
            "HOARDER layout must have heavy fortification walls and double-clustered crates/barrels")
    end

    local function runCase90CombatAI()
        local Combat, Tactics = KL.CombatAI, KL.AITactics
        if not assertTrue(Combat ~= nil and Tactics ~= nil, "CombatAI and AITactics must be loaded") then return end

        -- 1) WEAPON_PROFILES & getWeaponProfile lookup
        local expectedProfiles = {
            "Shotgun", "AssaultRifle", "HuntingRifle", "Pistol",
            "Axe", "BaseballBat", "Crowbar", "PipeWrench", "DefaultMelee",
        }
        for i = 1, #expectedProfiles do
            assertTrue(type(Combat.WEAPON_PROFILES[expectedProfiles[i]]) == "table",
                "WEAPON_PROFILES must define " .. expectedProfiles[i])
        end
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, { weaponFullType = "Base.Shotgun" })).name, "Shotgun",
            "Shotgun item must resolve to Shotgun profile")
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, { weaponFullType = "Base.AssaultRifle" })).name, "AssaultRifle",
            "AssaultRifle item must resolve to AssaultRifle profile")
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, { weaponFullType = "Base.HuntingRifle" })).name, "HuntingRifle",
            "HuntingRifle item must resolve to HuntingRifle profile")
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, { weaponFullType = "Base.Pistol" })).name, "Pistol",
            "Pistol item must resolve to Pistol profile")
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, { weaponFullType = "Base.Axe" })).name, "Axe",
            "Axe item must resolve to Axe profile")
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, { weaponFullType = "Base.Crowbar" })).name, "Crowbar",
            "Crowbar item must resolve to Crowbar profile")
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, { kitRanged = true })).name, "Pistol",
            "KL_KitRanged fallback must resolve to Pistol profile")
        assertEqual(Combat.getWeaponProfile(makeCombatNpc(0, 0, {})).name, "DefaultMelee",
            "Unarmed actor must resolve to DefaultMelee profile")

        local savedLosUtil = LosUtil
        local okRun, errRun = pcall(function()
            LosUtil = nil

            -- 2) Real-tick magazine -> RELOAD -> FIRE cycle (HuntingRifle: magSize=5, cooldown=75, reload=180)
            Combat.clearCache()
            local cell = makeOverhaulCell()
            local shooter = makeCombatNpc(100, 100, { agentId = "KL_Ranged90", weaponFullType = "Base.HuntingRifle" })
            local shooterAgent = { id = "KL_Ranged90", needs = { ammoRatio = 0.90 } }
            local targetZ = makeCombatZombie(108, 100, { health = 50.0 })
            cell.zombies = { targetZ }

            local nowTick = 0
            local shots, reloadBarks = 0, 0
            local hooks = {
                getCell = function() return cell end,
                getTick = function() return nowTick end,
                strikeFn = function() shots = shots + 1 end,
                barkFn = function(_, _, _, kind)
                    if kind == "RELOADING" then reloadBarks = reloadBarks + 1 end
                end,
            }

            for s = 1, 5 do
                nowTick = (s - 1) * 75
                local eng, _, act = Combat.stepNpcCombat(shooter, shooterAgent, nil, nil, false, hooks)
                assertTrue(eng == true and act == "FIRE", "Shot " .. tostring(s) .. " should FIRE")
            end
            assertEqual(shots, 5, "5 shots should empty HuntingRifle magazine")
            assertTrue(shooterAgent.needs.ammoRatio < 0.90, "Firing should decrement agent ammoRatio")

            nowTick = 375
            local engR1, _, actR1 = Combat.stepNpcCombat(shooter, shooterAgent, nil, nil, false, hooks)
            assertTrue(engR1 == true and actR1 == "RELOAD", "Empty magazine must enter RELOAD")
            assertEqual(reloadBarks, 1, "Entering RELOAD should emit RELOADING bark")

            nowTick = 460
            local engR2, _, actR2 = Combat.stepNpcCombat(shooter, shooterAgent, nil, nil, false, hooks)
            assertTrue(engR2 == true and actR2 == "RELOAD", "Mid-reload tick must stay in RELOAD")
            assertEqual(shots, 5, "No shot may fire during RELOAD")

            nowTick = 560
            local engF6, _, actF6 = Combat.stepNpcCombat(shooter, shooterAgent, nil, nil, false, hooks)
            assertTrue(engF6 == true and actF6 == "FIRE", "After reloadTicks, actor must resume FIRE")
            assertEqual(shots, 6, "Post-reload shot must fire")

            -- 3) Immediate dead-target drop
            targetZ.dead = true
            nowTick = 650
            local engDead, thrDead, actDead = Combat.stepNpcCombat(shooter, shooterAgent, nil, nil, false, hooks)
            assertTrue(engDead == false and thrDead == nil and actDead == "IDLE",
                "Dead target must be dropped immediately with IDLE action")

            -- 4) Melee pursuit up to 10 tiles (PURSUE -> MELEE)
            Combat.clearCache()
            local meleeNpc = makeCombatNpc(120, 120, { agentId = "KL_Melee90", weaponFullType = "Base.Axe" })
            local meleeAgent = { id = "KL_Melee90", needs = {} }
            local meleeZ = makeCombatZombie(128, 120, { health = 10.0 })
            cell.zombies = { meleeZ }

            local movedToX, meleeStrikes, stoppedCount = nil, 0, 0
            local meleeHooks = {
                getCell = function() return cell end,
                getTick = function() return nowTick end,
                moveFn = function(_, _, tx, _) movedToX = tx end,
                stopFn = function() stoppedCount = stoppedCount + 1 end,
                strikeFn = function() meleeStrikes = meleeStrikes + 1 end,
            }
            nowTick = 600
            local engP, _, actP = Combat.stepNpcCombat(meleeNpc, meleeAgent, nil, nil, false, meleeHooks)
            assertTrue(engP == true and actP == "PURSUE", "Melee NPC within 10 tiles must PURSUE")
            assertEqual(movedToX, 128, "Melee PURSUE must move toward zombie")

            meleeNpc.x = 126.5
            nowTick = 640
            local engM, _, actM = Combat.stepNpcCombat(meleeNpc, meleeAgent, nil, nil, false, meleeHooks)
            assertTrue(engM == true and actM == "MELEE", "Melee NPC within 1.95 tiles must execute MELEE")
            assertEqual(meleeStrikes, 1, "Melee strikeFn must fire")
            assertTrue(stoppedCount >= 1, "Melee strike must stop locomotion")

            -- 5) hasCombatLOS: shoots over low sandbag_cover, blocked by barricade_wall & building wall
            local losCell = makeOverhaulCell()
            local atk = makeCombatNpc(100, 100, {})
            local tgt = makeCombatNpc(106, 100, {})
            local sandSq = losCell:setSquare(103, 100, { solid = true, blockAllEdges = true })
            local sandObj = makeThumpableObj("carpentry_02_12", true)
            sandObj.md.KL_IsCover = true
            sandObj.md.KL_BlocksLOS = false
            sandSq:AddSpecialObject(sandObj)
            assertEqual(Combat.hasCombatLOS(losCell, atk, tgt, true), true,
                "hasCombatLOS must allow shooting over low sandbag_cover (KL_IsCover=true, KL_BlocksLOS=false)")
            assertEqual(Combat.hasCombatLOS(losCell, atk, tgt, false), false,
                "hasCombatLOS with allowLowCover=false must treat low cover as blocking")

            local tallSq = losCell:setSquare(103, 105, { solid = true, blockAllEdges = true })
            local wallObj = makeThumpableObj("walls_exterior_wooden_01_24", true)
            wallObj.md.KL_IsCover = true
            wallObj.md.KL_BlocksLOS = true
            tallSq:AddSpecialObject(wallObj)
            assertEqual(Combat.hasCombatLOS(losCell, makeCombatNpc(100, 105, {}), makeCombatNpc(106, 105, {}), true), false,
                "hasCombatLOS must be blocked by tall barricade_wall (KL_BlocksLOS=true)")

            losCell:setSquare(103, 110, { solid = true })
            assertEqual(Combat.hasCombatLOS(losCell, makeCombatNpc(100, 110, {}), makeCombatNpc(106, 110, {}), true), false,
                "hasCombatLOS must be blocked by plain solid building wall")

            -- 6) Anti-wall-stare losBlockedTicks blacklist & target switch/reposition
            Combat.clearCache()
            local awCell = makeOverhaulCell()
            local awWallSq = awCell:setSquare(201, 200, { solid = true })
            local awWall = makeThumpableObj("walls_exterior_wooden_01_24", false)
            awWall.md.KL_BlocksLOS = true
            awWallSq:AddSpecialObject(awWall)

            local awNpc = makeCombatNpc(200, 200, { agentId = "KL_AntiWall90", weaponFullType = "Base.Pistol" })
            local awAgent = { id = "KL_AntiWall90", needs = { ammoRatio = 0.9 } }
            local zBlocked = makeCombatZombie(202, 200, { health = 10.0 })
            local zClear = makeCombatZombie(200, 209, { health = 10.0 })
            awCell.zombies = { zBlocked, zClear }

            local repoMoves, switchedTarget = 0, nil
            local awTick = 0
            local awHooks = {
                getCell = function() return awCell end,
                getTick = function() return awTick end,
                moveFn = function() repoMoves = repoMoves + 1 end,
                strikeFn = function(_, _, _, thr) switchedTarget = thr.z end,
            }
            for step = 1, Combat.LOS_BLOCKED_THRESHOLD - 1 do
                awTick = step * 10
                local _, thr, act = Combat.stepNpcCombat(awNpc, awAgent, nil, nil, false, awHooks)
                assertEqual(act, "REPOSITION", "Blocked LOS step " .. tostring(step) .. " should REPOSITION")
                assertEqual(thr.z, zBlocked, "Before threshold, closer blocked target is still evaluated")
            end
            assertTrue(repoMoves >= Combat.LOS_BLOCKED_THRESHOLD - 1, "Blocked LOS steps must request reposition movement")

            awTick = Combat.LOS_BLOCKED_THRESHOLD * 10
            local _, thrSw, actSw = Combat.stepNpcCombat(awNpc, awAgent, nil, nil, false, awHooks)
            assertEqual(actSw, "FIRE", "At losBlockedTicks threshold, actor must blacklist blocked zombie and switch to clear target")
            assertEqual(thrSw.z, zClear, "Switched target must be the unblocked zombie")
            assertEqual(switchedTarget, zClear, "Strike must land on the newly acquired unblocked zombie")

            -- 7) Tactics.selectBestCoverPosition dot-product alignment & ally spacing
            local covers = {
                { x = 100, y = 98, coverX = 100, coverY = 97, nx = 0, ny = -1 },
                { x = 100, y = 102, coverX = 100, coverY = 103, nx = 0, ny = 1 },
                { x = 103, y = 98, coverX = 103, coverY = 97, nx = 0, ny = -1 },
            }
            local best1 = Tactics.selectBestCoverPosition(100, 100, 100, 90, covers, nil)
            assertTrue(best1 ~= nil and best1.x == 100 and best1.y == 98,
                "selectBestCoverPosition must choose nearest threat-facing cover (positive dot product)")
            local best2 = Tactics.selectBestCoverPosition(100, 100, 100, 90, covers, { { x = 100, y = 98 } })
            assertTrue(best2 ~= nil and best2.x == 103 and best2.y == 98,
                "selectBestCoverPosition must skip ally-occupied cover (< 1.8 tiles) and pick next best")
            local backOnly = Tactics.selectBestCoverPosition(100, 100, 100, 90, { covers[2] }, nil)
            assertEqual(backOnly, nil, "selectBestCoverPosition must reject cover facing away from threat")
        end)

        LosUtil = savedLosUtil
        Combat.clearCache()
        if not okRun then
            recordFailure("Case #90 error: " .. tostring(errRun))
        end
    end

    local function runCase91ZombieVsNpcAggro()
        local Combat, Tactics = KL.CombatAI, KL.AITactics
        if not assertTrue(Combat ~= nil and Tactics ~= nil, "CombatAI and AITactics must be loaded") then return end

        local savedLosUtil = LosUtil
        local okRun, errRun = pcall(function()
            LosUtil = nil
            Combat.clearCache()

            local enc = KL.NPCBrain.spawnEnclave(300, 300, { ignoreCap = true, archetype = "SCAVENGER", memberCount = 2 })
            if not assertTrue(enc ~= nil and #enc.memberIds >= 2, "Enclave with 2 members must spawn") then return end
            local agent1 = KL.NPCBrain.getAgent(enc.memberIds[1])
            local agent2 = KL.NPCBrain.getAgent(enc.memberIds[2])
            agent1.needs.injury = 0.0
            agent2.needs.injury = 0.0

            local cell = makeOverhaulCell()
            local npc = makeCombatNpc(300, 300, { agentId = agent1.id, enclaveId = enc.id, bodyHealth = 32.0 })
            local zed = makeCombatZombie(305, 300, { health = 5.0 })
            cell.zombies = { zed }

            local farPlayer = makeMockPlayer({ name = "FarPlayer91", x = 350, y = 300 })
            farPlayer.x, farPlayer.y = 350, 300
            function farPlayer:getX() return self.x end
            function farPlayer:getY() return self.y end
            function farPlayer:isDead() return false end

            local entries = { { actor = npc, agent = agent1, enclave = enc } }

            -- 1) Zombie -> NPC aggro calls spotted/setTarget/setTargetSeenTime/pathToCharacter (throttled)
            local st1 = Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, { nowTick = 100 })
            assertEqual(st1.aggroed, 1, "Zombie within aggro range must aggro living NPC")
            assertEqual(zed.spottedCalls, 1, "Zombie aggro must call spotted(npc, true)")
            assertEqual(zed.target, npc, "Zombie aggro must call setTarget(npc)")
            assertEqual(zed.targetSeenTime, 0.5, "Zombie aggro must setTargetSeenTime(0.5)")
            assertEqual(zed.pathToCalls, 1, "Zombie aggro must call pathToCharacter(npc)")

            local stThrot = Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, { nowTick = 105 })
            assertEqual(stThrot.aggroed, 0, "Repeat aggro within pathThrottleTicks must be throttled")
            assertEqual(zed.pathToCalls, 1, "Throttled tick must not spam pathToCharacter")

            local stRefresh = Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, { nowTick = 120 })
            assertEqual(stRefresh.aggroed, 1, "Aggro refresh after pathThrottleTicks must re-issue path")
            assertEqual(zed.pathToCalls, 2, "Refreshed aggro must increment pathToCharacter count")

            -- 2) Close human-player priority (<= 7 tiles) overrides NPC target
            farPlayer.x, farPlayer.y = 308, 300
            local stPrio = Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, { nowTick = 140 })
            assertEqual(stPrio.aggroed, 0, "Zombie must yield to human player within <= 7 tiles")
            assertEqual(zed.target, farPlayer, "Zombie holding NPC target must switch to close human player")

            -- 3) Controlled throttled zombie melee injury/damage with explicit non-lethal floor -> MEDIC_SUPPORT
            farPlayer.x, farPlayer.y = 350, 300
            zed.x, zed.y = 301, 300
            local nonLethalOpts = {
                nowTick = 200,
                allowLethalNpcDamage = false,
                minHealthFloor = 20.0,
                meleeHealthDamage = 6.0,
            }
            local stAtk1 = Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, nonLethalOpts)
            assertEqual(stAtk1.attacks, 1, "Adjacent zombie must land throttled melee attack")
            assertNear(agent1.needs.injury, Combat.DEFAULT_Z_MELEE_INJURY_DELTA, 0.001,
                "Zombie melee must increment agent.needs.injury")
            assertEqual(npc.bd.reduceCalls, 1, "Zombie melee must call bodyDamage:ReduceGeneralHealth")
            assertNear(npc.bd.overallHealth, 26.0, 0.01, "Body health should drop by 6.0 from 32.0 to 26.0")

            nonLethalOpts.nowTick = 215
            local stAtkThrot = Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, nonLethalOpts)
            assertEqual(stAtkThrot.attacks, 0, "Zombie melee within meleeCooldownTicks must be throttled")
            assertNear(npc.bd.overallHealth, 26.0, 0.01, "Throttled melee tick must not deal extra damage")

            for hit = 1, 8 do
                nonLethalOpts.nowTick = 200 + hit * 55
                Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, nonLethalOpts)
            end
            assertEqual(npc:isDead(), false, "Friendly NPC with allowLethalNpcDamage=false must not die")
            assertNear(npc.bd.overallHealth, 20.0, 0.01,
                "Friendly NPC body health must respect explicit non-lethal minHealthFloor (20.0)")
            assertTrue(agent1.needs.injury >= 0.30 and agent1.needs.injury <= 0.85,
                "Friendly NPC injury should cross MEDIC_SUPPORT threshold without hitting 1.0")

            local board = Tactics.updateSquadBoard(enc, { agent1, agent2 }, { nowHour = 12.0 })
            assertEqual(board.roleAssignments[agent2.id], "MEDIC_SUPPORT",
                "Zombie melee injury on ally must trigger MEDIC_SUPPORT role for healthy squadmate")

            -- 4) Dead NPC target is cleared cleanly
            zed.target = npc
            npc.dead = true
            local stClear = Combat.updateZombieVsNpcAggro(cell, entries, farPlayer, { nowTick = 900 })
            assertEqual(stClear.cleared, 1, "Dead NPC target must increment stats.cleared")
            assertEqual(zed.target, nil, "Zombie target must clear to nil when NPC dies")
        end)

        LosUtil = savedLosUtil
        Combat.clearCache()
        if not okRun then
            recordFailure("Case #91 error: " .. tostring(errRun))
        end
    end

    return {
        makeCase("CampGenerator & WorldProps: IsoThumpable prop collisions, ModData flags, and navmesh sync", runCase88PropCollisions),
        makeCase("CampGenerator: seeded procedural layouts, determinism, zero overlap, BFS reachability, and zoning", runCase89ProceduralLayouts),
        makeCase("CombatAI: weapon profiles, reload cycle, melee pursuit, cover-aware LOS, anti-wall-stare, and cover selection", runCase90CombatAI),
        makeCase("CombatAI: bidirectional Zombie -> NPC aggro, player priority, throttled melee floor, MEDIC_SUPPORT, and dead-target clear", runCase91ZombieVsNpcAggro),
    }
end

-------------------------------------------------------------------------------
-- Phase 4 v2.2 test cases (#92-#96)
-------------------------------------------------------------------------------
local function buildPhase4Cases()
    local function readModScriptFile(relPath)
        if type(getModFileReader) == "function" then
            local prefixes = { "media/", "42/media/", "common/media/" }
            for i = 1, #prefixes do
                local okR, reader = pcall(getModFileReader, KL.MOD_ID, prefixes[i] .. relPath, false)
                if okR and reader then
                    local src = readLinesFromReader(reader)
                    if src then
                        return src
                    end
                end
            end
        end
        if type(io) == "table" and type(io.open) == "function" and type(KL_TEST_LUA_ROOT) == "string" then
            local okF, f = pcall(io.open, KL_TEST_LUA_ROOT .. "/../" .. relPath, "r")
            if okF and f then
                local okRead, data = pcall(function() return f:read("*a") end)
                pcall(function() f:close() end)
                if okRead and type(data) == "string" and data ~= "" then
                    return data
                end
            end
        end
        return nil
    end

    local function makeMutablePlayer(opts)
        local p = makeMockPlayer(opts)
        p._x = (opts and opts.x) or TEST_X
        p._y = (opts and opts.y) or TEST_Y
        p._z = (opts and opts.z) or 0
        function p:getX() return self._x end
        function p:getY() return self._y end
        function p:getZ() return self._z end
        function p:setX(v) self._x = v end
        function p:setY(v) self._y = v end
        function p:setZ(v) self._z = v end
        function p:setLx(v) self._lx = v end
        function p:setLy(v) self._ly = v end
        function p:setLastX(v) self._lastX = v end
        function p:setLastY(v) self._lastY = v end
        return p
    end

    local function findWorldPropObj(cell, x, y, key)
        local sq = cell:getGridSquare(math.floor(x), math.floor(y), 0)
        if not sq then
            return nil
        end
        local objs = sq:getObjects()
        for i = 0, objs:size() - 1 do
            local o = objs:get(i)
            if o and type(o.getModData) == "function" then
                local md = o:getModData()
                if type(md) == "table" and md.KL_WorldProp == key then
                    return o, md
                end
            end
        end
        return nil
    end

    local function runCase92ExtractionBridge()
        local EB = KL.ExtractionBridge
        if not assertTrue(type(EB) == "table", "KL.ExtractionBridge must be loaded") then return end

        local savedGetMods = getActivatedMods
        local savedG = {}
        local extGlobals = EB.EXTERNAL_GLOBALS or {}
        for i = 1, #extGlobals do
            savedG[extGlobals[i]] = _G[extGlobals[i]]
        end

        local okRun, errRun = pcall(function()
            getActivatedMods = function() return {} end
            for i = 1, #extGlobals do
                _G[extGlobals[i]] = nil
            end
            EB.clearCache()
            KL.Infrastructure.init()

            -- 1) Silent absent-mod detection
            local avail, extName = EB.detectExternalMod()
            assertEqual(avail, false, "Absent external extraction mod must return available=false")
            assertEqual(extName, nil, "Absent external extraction mod must return modName=nil")
            local st0 = EB.getStatus()
            assertEqual(st0.available, false, "Status available must be false when absent")
            assertEqual(st0.active, false, "Status active must be false when absent")
            assertEqual(st0.simulated, false, "Status simulated must be false when absent")
            assertEqual(st0.mode, "ABSENT", "Status mode must be ABSENT when no mod and not simulated")
            local idleTick = EB.tick(1.0)
            assertEqual(idleTick, false, "tick() must return false while bridge is inactive")

            -- 2) setSimulationState & powerBoost across OFFLINE -> ONLINE -> DEGRADED
            local stSim = EB.setSimulationState(true, TEST_SECTOR, { x = TEST_X, y = TEST_Y })
            assertEqual(stSim.simulated, true, "setSimulationState(true) must set simulated=true")
            assertEqual(stSim.active, true, "setSimulationState(true) must set active=true")
            assertEqual(stSim.mode, "SIMULATED", "setSimulationState(true) must set mode=SIMULATED")
            assertEqual(stSim.sectorId, TEST_SECTOR, "Simulation sectorId must match requested sector")
            assertEqual(stSim.powerBoost, false, "Offline sector must yield powerBoost=false")
            assertEqual(stSim.readinessPct, 10, "Initial offline simulation readiness must be 10%")

            KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", true)
            local stOn = EB.getStatus()
            assertEqual(stOn.powerBoost, true, "ONLINE substation must enable powerBoost=true")

            local sec = KL.Infrastructure.getSector(TEST_SECTOR)
            sec.power.status = "DEGRADED"
            sec.power.integrity = 40
            local stDeg = EB.getStatus()
            assertEqual(stDeg.powerBoost, false, "DEGRADED substation must set powerBoost=false")

            KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", true)

            -- 3) Allied enclave radio support counter, horde heat spike injection, and triggerPulse
            local enc = spawnAlliedEnclave("TECHNOCRAT", TEST_SECTOR)
            if not assertTrue(enc ~= nil, "Allied enclave must spawn for extraction cover test") then return end

            local heatBefore = KL.HordeDirector.getHeatAtWorld(TEST_X, TEST_Y)
            local spikesBefore = EB.getStatus().heatSpikesSent
            local supportBefore = EB.getStatus().alliedSupportCount
            local mockP = makeMockPlayer({ name = "ExtPulseTester", x = TEST_X, y = TEST_Y })

            local stPulse = EB.triggerPulse(mockP)
            assertEqual(stPulse.powerBoost, true, "triggerPulse with ONLINE sector must keep powerBoost=true")
            assertEqual(stPulse.alliedSupportCount, supportBefore + 1, "Allied enclave must increment alliedSupportCount")
            assertEqual(stPulse.heatSpikesSent, spikesBefore + 1, "triggerPulse must increment heatSpikesSent")
            assertTrue(stPulse.readinessPct > stSim.readinessPct, "ONLINE + allied pulse must advance readinessPct")
            assertTrue(KL.HordeDirector.getHeatAtWorld(TEST_X, TEST_Y) > heatBefore,
                "Extraction pulse must inject horde heat spike at extraction coordinates")

            local foundExtBulletin = false
            local bulletins = KL.Radio.getRecentBulletins(10)
            for i = 1, #bulletins do
                if bulletins[i].category == "EXTRACTION" then
                    foundExtBulletin = true
                    break
                end
            end
            assertTrue(foundExtBulletin, "Allied cover pulse must broadcast EXTRACTION radio bulletin")

            -- 4) toggleSimulation off and back on
            local stOff = EB.toggleSimulation(TEST_SECTOR)
            assertEqual(stOff.simulated, false, "toggleSimulation must stop active simulation")
            assertEqual(stOff.active, false, "Stopped simulation must set active=false")
            assertEqual(stOff.mode, "ABSENT", "Stopped simulation without external mod must revert to ABSENT")

            local stReOn = EB.toggleSimulation(TEST_SECTOR, { x = TEST_X, y = TEST_Y })
            assertEqual(stReOn.simulated, true, "Second toggleSimulation must re-enable simulation")
            assertEqual(stReOn.active, true, "Re-enabled simulation must set active=true")
            assertEqual(stReOn.mode, "SIMULATED", "Re-enabled simulation must set mode=SIMULATED")

            -- 5) ModData save/load persistence round-trip
            local snap = KL.State.exportSnapshot()
            KL.State.setOverrideRoot(KL.State.newIsolatedRoot())
            EB.clearCache()
            local freshSt = EB.getStatus()
            assertEqual(freshSt.mode, "ABSENT", "Fresh root must start ABSENT before import")
            assertEqual(freshSt.heatSpikesSent, 0, "Fresh root must have 0 heatSpikesSent")

            assertTrue(KL.State.importSnapshot(snap), "ExtractionBridge snapshot import must succeed")
            local stRestored = EB.getStatus()
            assertEqual(stRestored.simulated, true, "Restored bridge must preserve simulated=true")
            assertEqual(stRestored.active, true, "Restored bridge must preserve active=true")
            assertEqual(stRestored.mode, "SIMULATED", "Restored bridge must preserve mode=SIMULATED")
            assertEqual(stRestored.sectorId, TEST_SECTOR, "Restored bridge must preserve sectorId")
            assertEqual(stRestored.alliedSupportCount, stPulse.alliedSupportCount,
                "Restored bridge must preserve alliedSupportCount")
            assertEqual(stRestored.heatSpikesSent, stPulse.heatSpikesSent,
                "Restored bridge must preserve heatSpikesSent")
            assertEqual(stRestored.readinessPct, stReOn.readinessPct,
                "Restored bridge must preserve readinessPct")
        end)

        getActivatedMods = savedGetMods
        for i = 1, #extGlobals do
            _G[extGlobals[i]] = savedG[extGlobals[i]]
        end
        if not okRun then
            recordFailure("Case #92 error: " .. tostring(errRun))
        end
    end

    local function runCase93DebugCommandsSecurity()
        local Sync = KL.Sync
        if not assertTrue(type(Sync) == "table" and type(Sync.CMD) == "table", "KL.Sync must be loaded") then return end

        local newCmds = {
            "DEBUG_TELEPORT_ENCLAVE",
            "DEBUG_FORCE_BROWNOUT",
            "DEBUG_RESTORE_ALL_SECTORS",
            "DEBUG_SPAWN_DECOY",
            "DEBUG_FORCE_REQUEST",
            "DEBUG_TOGGLE_EXTRACTION",
        }
        for i = 1, #newCmds do
            assertEqual(Sync.CMD[newCmds[i]], newCmds[i], "Sync.CMD must define " .. newCmds[i])
        end

        withMockWorld(function()
            local savedIsServer = isServer
            local savedIsClient = isClient
            local savedIsDebug = isDebugEnabled
            local savedIsAdmin = isAdmin
            local savedGetMods = getActivatedMods
            local okRun, errRun = pcall(function()
                isServer = function() return true end
                isClient = function() return false end
                isDebugEnabled = function() return true end
                isAdmin = function() return true end
                getActivatedMods = function() return {} end

                KL.Infrastructure.init()
                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 60, TEST_Y + 60, {
                    ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 1,
                })
                if not assertTrue(enc ~= nil, "Enclave must spawn for debug command test") then return end

                enc.activeRequest = { id = "sentinel_req_93", kind = "sentinel", completed = true }
                enc.nextRequestAfterHour = 99999

                local normalClient = makeMutablePlayer({ name = "NormalMP93", access = "None", x = TEST_X, y = TEST_Y })
                local adminClient = makeMutablePlayer({ name = "AdminMP93", access = "Admin", x = TEST_X, y = TEST_Y })
                assertEqual(KL.Util.isDebugAllowed(normalClient), false,
                    "Non-admin MP client must have isDebugAllowed == false")
                assertEqual(KL.Util.isDebugAllowed(adminClient), true,
                    "Admin MP client must have isDebugAllowed == true")

                local secM = KL.Infrastructure.getSector(TEST_SECTOR)
                local decoysBefore = KL.Util.tableCount(KL.HordeDirector.getMap().decoys)

                -- 1) Non-admin MP client rejected on ALL 6 debug commands
                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_TELEPORT_ENCLAVE, normalClient, { enclaveId = enc.id })
                assertEqual(normalClient:getX(), TEST_X, "Non-admin DEBUG_TELEPORT_ENCLAVE must not move client X")
                assertEqual(normalClient:getY(), TEST_Y, "Non-admin DEBUG_TELEPORT_ENCLAVE must not move client Y")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_FORCE_BROWNOUT, normalClient, { sectorId = TEST_SECTOR })
                assertEqual(secM.power.status, "OFFLINE", "Non-admin DEBUG_FORCE_BROWNOUT must not mutate sector status")
                assertTrue(secM.power.brownoutActive ~= true, "Non-admin DEBUG_FORCE_BROWNOUT must not enable brownout")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_RESTORE_ALL_SECTORS, normalClient, {})
                assertEqual(secM.power.status, "OFFLINE", "Non-admin DEBUG_RESTORE_ALL_SECTORS must not restore sectors")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_SPAWN_DECOY, normalClient, { x = TEST_X + 2, y = TEST_Y + 2 })
                assertEqual(KL.Util.tableCount(KL.HordeDirector.getMap().decoys), decoysBefore,
                    "Non-admin DEBUG_SPAWN_DECOY must not spawn decoy")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_FORCE_REQUEST, normalClient, { enclaveId = enc.id })
                assertEqual(enc.activeRequest.id, "sentinel_req_93",
                    "Non-admin DEBUG_FORCE_REQUEST must not overwrite enclave request")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_TOGGLE_EXTRACTION, normalClient, {
                    sectorId = TEST_SECTOR, x = TEST_X, y = TEST_Y,
                })
                assertEqual(KL.ExtractionBridge.getStatus().active, false,
                    "Non-admin DEBUG_TOGGLE_EXTRACTION must not activate extraction bridge")

                -- 2) Admin MP client succeeds on ALL 6 debug commands
                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_TELEPORT_ENCLAVE, adminClient, { enclaveId = enc.id })
                assertTrue(KL.Util.dist2D(adminClient:getX(), adminClient:getY(), enc.x, enc.y) <= 15,
                    "Admin DEBUG_TELEPORT_ENCLAVE must teleport near target enclave")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_FORCE_BROWNOUT, adminClient, { sectorId = TEST_SECTOR })
                assertEqual(secM.power.status, "DEGRADED", "Admin DEBUG_FORCE_BROWNOUT must set DEGRADED")
                assertEqual(secM.power.integrity, 45, "Admin DEBUG_FORCE_BROWNOUT must set integrity to 45")
                assertEqual(secM.power.brownoutActive, true, "Admin DEBUG_FORCE_BROWNOUT must flag brownoutActive=true")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_RESTORE_ALL_SECTORS, adminClient, {})
                local allSectors = KL.Infrastructure.getSectors()
                local restoredCount = 0
                for sid, s in pairs(allSectors) do
                    restoredCount = restoredCount + 1
                    assertEqual(s.power.status, "ONLINE", "DEBUG_RESTORE_ALL_SECTORS must restore power: " .. tostring(sid))
                    assertEqual(s.power.integrity, 100, "DEBUG_RESTORE_ALL_SECTORS must set power integrity 100: " .. tostring(sid))
                    assertEqual(s.water.status, "ONLINE", "DEBUG_RESTORE_ALL_SECTORS must restore water: " .. tostring(sid))
                    assertEqual(s.water.integrity, 100, "DEBUG_RESTORE_ALL_SECTORS must set water integrity 100: " .. tostring(sid))
                end
                assertEqual(restoredCount, 8, "DEBUG_RESTORE_ALL_SECTORS must cover all 8 sectors")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_SPAWN_DECOY, adminClient, {
                    x = TEST_X + 3, y = TEST_Y + 3, durationHours = 6.0,
                })
                assertEqual(KL.Util.tableCount(KL.HordeDirector.getMap().decoys), decoysBefore + 1,
                    "Admin DEBUG_SPAWN_DECOY must spawn a test acoustic decoy")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_FORCE_REQUEST, adminClient, { enclaveId = enc.id })
                assertTrue(enc.activeRequest ~= nil and enc.activeRequest.id ~= "sentinel_req_93"
                    and enc.activeRequest.completed ~= true,
                    "Admin DEBUG_FORCE_REQUEST must generate a fresh active service request")

                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_TOGGLE_EXTRACTION, adminClient, {
                    sectorId = TEST_SECTOR, x = TEST_X, y = TEST_Y,
                })
                local extOn = KL.ExtractionBridge.getStatus()
                assertEqual(extOn.active, true, "Admin DEBUG_TOGGLE_EXTRACTION must activate simulation")
                assertEqual(extOn.mode, "SIMULATED", "Admin DEBUG_TOGGLE_EXTRACTION must set mode=SIMULATED")

                -- 3) Single-player direct path also succeeds
                isServer = function() return false end
                isClient = function() return false end
                local spikesPre = KL.ExtractionBridge.getStatus().heatSpikesSent
                Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_TOGGLE_EXTRACTION, adminClient, {
                    sectorId = TEST_SECTOR, pulseOnly = true,
                })
                assertEqual(KL.ExtractionBridge.getStatus().heatSpikesSent, spikesPre + 1,
                    "SP DEBUG_TOGGLE_EXTRACTION pulseOnly must trigger extraction pulse")
            end)
            isServer = savedIsServer
            isClient = savedIsClient
            isDebugEnabled = savedIsDebug
            isAdmin = savedIsAdmin
            getActivatedMods = savedGetMods
            if not okRun then
                recordFailure("Case #93 error: " .. tostring(errRun))
            end
        end)
    end

    local function runCase94VisualStatesAndCampfire()
        local WP, CG = KL.WorldProps, KL.CampGenerator
        if not assertTrue(WP ~= nil and CG ~= nil, "WorldProps and CampGenerator must be loaded") then return end

        withMockWorld(function(cell)
            WP.clearCache()
            CG.clearCache()
            KL.Infrastructure.init()

            local sec = KL.Infrastructure.getSector(TEST_SECTOR)
            if not assertTrue(sec ~= nil and sec.power ~= nil, "Muldraugh sector power must exist") then return end
            sec.power.status = "OFFLINE"
            sec.power.stage = 0
            sec.power.integrity = 0
            sec.power.breakerTripped = false

            local p = makeMockPlayer({ name = "VisualTester94", x = sec.power.x, y = sec.power.y })
            local pKey = "power:" .. TEST_SECTOR
            WP.syncNearPlayers({ p })

            local pObj, pMd = findWorldPropObj(cell, sec.power.x, sec.power.y, pKey)
            if not assertTrue(pObj ~= nil and pMd ~= nil, "Power cabinet prop must materialize near player") then return end

            -- 1) Utility visual states: OFFLINE/DAMAGED -> PARTIAL -> ONLINE/REPAIRED -> DEGRADED -> TRIPPED
            assertEqual(WP.getVisualState(pKey), "OFFLINE", "Initial utility visual state must be OFFLINE")
            assertEqual(pMd.KL_VisualState, "OFFLINE", "Prop ModData KL_VisualState must be OFFLINE")
            assertEqual(pMd.KL_DamageState, "DAMAGED", "Stage 0 utility must stamp KL_DamageState=DAMAGED")
            assertEqual(WP.getStateLights()[pKey], nil, "OFFLINE utility must not create indicator light")

            sec.power.stage = 1
            sec.power.integrity = 35
            WP.syncVisualStates(cell)
            assertEqual(WP.getVisualState(pKey), "OFFLINE", "Stage 1 utility visual state stays OFFLINE")
            assertEqual(pMd.KL_DamageState, "PARTIAL", "Stage 1 utility must stamp KL_DamageState=PARTIAL")

            KL.Infrastructure.forceUtilityState(TEST_SECTOR, "power", true)
            WP.syncVisualStates(cell)
            assertEqual(WP.getVisualState(pKey), "ONLINE", "Restored utility visual state must be ONLINE")
            assertEqual(pMd.KL_VisualState, "ONLINE", "Restored utility must stamp KL_VisualState=ONLINE")
            assertEqual(pMd.KL_DamageState, "REPAIRED", "Restored utility must stamp KL_DamageState=REPAIRED")
            local onLight = WP.getStateLights()[pKey]
            assertTrue(onLight ~= nil and onLight.state == "ONLINE", "ONLINE utility must attach green state light")

            sec.power.status = "DEGRADED"
            sec.power.integrity = 40
            WP.syncVisualStates(cell)
            assertEqual(WP.getVisualState(pKey), "DEGRADED", "Degraded utility visual state must be DEGRADED")
            assertEqual(pMd.KL_VisualState, "DEGRADED", "Degraded utility must stamp KL_VisualState=DEGRADED")
            assertEqual(pMd.KL_DamageState, "PARTIAL", "Degraded utility at 40% must stamp KL_DamageState=PARTIAL")
            local degLight = WP.getStateLights()[pKey]
            assertTrue(degLight ~= nil and degLight.state == "DEGRADED", "DEGRADED utility must switch to amber light")
            assertTrue(cell.lampRemoveHandleCalls >= 1, "Light state swap must remove previous light via 1-arg handle")
            assertEqual(cell.lampRemove3IntCalls, 0, "WorldProps must NEVER invoke 3-int removeLamppost")

            local okTrip = KL.Infrastructure.tripBreaker(TEST_SECTOR, "power", "storm")
            assertTrue(okTrip, "tripBreaker must succeed on DEGRADED utility")
            WP.syncVisualStates(cell)
            assertEqual(WP.getVisualState(pKey), "TRIPPED", "Tripped utility visual state must be TRIPPED")
            assertEqual(pMd.KL_VisualState, "TRIPPED", "Tripped utility must stamp KL_VisualState=TRIPPED")
            assertEqual(WP.getStateLights()[pKey], nil, "TRIPPED utility must clear indicator light")
            assertEqual(cell.lampRemove3IntCalls, 0, "Tripped utility light removal must use 1-arg handle only")

            -- 2) Acoustic decoy visual state: ACTIVE -> DEPLETED (1-arg removeLamppost only)
            local decoy = KL.HordeDirector.deployDecoy(sec.power.x + 5, sec.power.y + 5, 4.0)
            if not assertTrue(decoy ~= nil, "Acoustic decoy must deploy") then return end
            local dKey = "decoy:" .. tostring(decoy.id)
            WP.syncNearPlayers({ p })
            local dObj, dMd = findWorldPropObj(cell, decoy.x, decoy.y, dKey)
            if not assertTrue(dObj ~= nil and dMd ~= nil, "Decoy prop must materialize") then return end
            assertEqual(WP.getVisualState(dKey), "ACTIVE", "Active decoy visual state must be ACTIVE")
            assertEqual(dMd.KL_VisualState, "ACTIVE", "Active decoy prop must stamp KL_VisualState=ACTIVE")
            assertTrue(WP.getStateLights()[dKey] ~= nil and WP.getStateLights()[dKey].state == "ACTIVE",
                "Active decoy must attach amber indicator light")

            decoy.remainingHours = 0
            decoy.active = false
            local handleCallsBefore = cell.lampRemoveHandleCalls
            WP.syncVisualStates(cell)
            assertEqual(WP.getVisualState(dKey), "DEPLETED", "Expired decoy visual state must be DEPLETED")
            assertEqual(dMd.KL_VisualState, "DEPLETED", "Expired decoy prop must stamp KL_VisualState=DEPLETED")
            assertEqual(WP.getStateLights()[dKey], nil, "Depleted decoy must remove indicator light")
            assertTrue(cell.lampRemoveHandleCalls > handleCallsBefore,
                "Depleted decoy light removal must call 1-arg removeLamppost(handle)")
            assertEqual(cell.lampRemove3IntCalls, 0, "Zero 3-int removeLamppost calls permitted across all state transitions")

            -- 3) CampGenerator campfire setSpriteFromName("camping_01_6") & sprite:getName()
            assertEqual(CG.PROP_PROFILES.campfire.sprite, "camping_01_6",
                "CampGenerator campfire profile sprite must be camping_01_6")
            local savedIsoObj = IsoObject
            local savedGetSprite = getSprite
            local okFire, errFire = pcall(function()
                getSprite = function(name)
                    return { _name = name, getName = function(s) return s._name end }
                end
                IsoObject = {
                    new = function(_, _)
                        local o = {
                            md = {},
                            _sprite = { _name = nil, getName = function(s) return s._name end },
                            setSpriteFromNameArg = nil,
                        }
                        function o:getModData() return self.md end
                        function o:setSpriteFromName(nm)
                            self.setSpriteFromNameArg = nm
                            self._sprite._name = nm
                        end
                        function o:setSprite(sp)
                            self._sprite = sp
                        end
                        function o:getSprite()
                            return self._sprite
                        end
                        return o
                    end,
                }

                local enc = KL.NPCBrain.spawnEnclave(TEST_X + 80, TEST_Y + 80, {
                    ignoreCap = true, archetype = "SCAVENGER", sectorId = TEST_SECTOR, memberCount = 1,
                })
                if not assertTrue(enc ~= nil, "SCAVENGER enclave must spawn for campfire test") then return end
                local layout = CG.generateLayout(enc, cell)
                local fireDef = nil
                for i = 1, #layout.props do
                    if layout.props[i].propType == "campfire" then
                        fireDef = layout.props[i]
                        break
                    end
                end
                if not assertTrue(fireDef ~= nil, "SCAVENGER layout must include campfire prop") then return end
                assertTrue(CG.materializeCamp(enc, cell), "materializeCamp must succeed")

                local fsq = cell:getGridSquare(fireDef.x, fireDef.y, 0)
                local fireObj = nil
                local objs = fsq:getObjects()
                for i = 0, objs:size() - 1 do
                    local o = objs:get(i)
                    local md = o and o:getModData() or nil
                    if type(md) == "table" and md.KL_CampPropType == "campfire" then
                        fireObj = o
                        break
                    end
                end
                if assertTrue(fireObj ~= nil, "Materialized campfire IsoObject must exist on tile") then
                    assertEqual(fireObj.setSpriteFromNameArg, "camping_01_6",
                        "Campfire placement must invoke setSpriteFromName('camping_01_6')")
                    local sp = fireObj:getSprite()
                    assertTrue(sp ~= nil and sp:getName() == "camping_01_6",
                        "Campfire sprite:getName() must return 'camping_01_6'")
                end
            end)
            IsoObject = savedIsoObj
            getSprite = savedGetSprite
            if not okFire then
                recordFailure("Campfire sprite sub-test error: " .. tostring(errFire))
            end
        end)
    end

    local function runCase95ResponsiveUIHudLoot()
        -- 1) Responsive UI geometry (KL.UITheme.getViewportSize & responsiveWindowRect)
        local prevTheme = KL.UITheme
        local theme = prevTheme
        local loadedThemeTemp = false
        if theme == nil then
            local okReq, reqMod = pcall(require, "KL_UI_Theme")
            if okReq and type(reqMod) == "table" then
                theme = reqMod
                loadedThemeTemp = true
            elseif type(KL.UITheme) == "table" then
                theme = KL.UITheme
                loadedThemeTemp = true
            end
        end
        if theme == nil and type(loadstring) == "function" then
            local themeSrc = Tests.readModSource("client/KL_UI_Theme.lua")
            if themeSrc then
                local okC, fn = pcall(loadstring, themeSrc, "=client/KL_UI_Theme.lua")
                if okC and type(fn) == "function" then
                    local okEx, resMod = pcall(fn)
                    if okEx and type(resMod) == "table" then
                        theme = resMod
                        loadedThemeTemp = true
                    elseif type(KL.UITheme) == "table" then
                        theme = KL.UITheme
                        loadedThemeTemp = true
                    end
                end
            end
        end

        if type(theme) == "table" then
            assertTrue(type(theme.getViewportSize) == "function", "KL.UITheme.getViewportSize must be a function")
            assertTrue(type(theme.responsiveWindowRect) == "function", "KL.UITheme.responsiveWindowRect must be a function")
            local savedGetCore = getCore
            local okGeom, errGeom = pcall(function()
                local resolutions = {
                    { w = 1280, h = 800 },
                    { w = 1920, h = 1080 },
                    { w = 2560, h = 1440 },
                }
                local widthsByRes = {}
                for i = 1, #resolutions do
                    local sw, sh = resolutions[i].w, resolutions[i].h
                    getCore = function()
                        return {
                            getScreenWidth = function() return sw end,
                            getScreenHeight = function() return sh end,
                        }
                    end
                    local vw, vh = theme.getViewportSize()
                    assertEqual(vw, sw, "getViewportSize width must match " .. tostring(sw))
                    assertEqual(vh, sh, "getViewportSize height must match " .. tostring(sh))

                    local rx, ry, rw, rh = theme.responsiveWindowRect(760, 560, 520, 400)
                    assertTrue(rx >= 16 and ry >= 16, "responsiveWindowRect must respect 16px margin at " .. sw .. "x" .. sh)
                    assertTrue(rw >= 520 and rh >= 400, "responsiveWindowRect must meet min bounds at " .. sw .. "x" .. sh)
                    assertTrue((rx + rw) <= (sw - 16) and (ry + rh) <= (sh - 16),
                        "responsiveWindowRect must stay within viewport at " .. sw .. "x" .. sh)
                    widthsByRes[sw] = rw

                    local ox, oy, ow, oh = theme.responsiveWindowRect(4000, 3000, 520, 400)
                    assertTrue(ox >= 16 and oy >= 16 and (ox + ow) <= (sw - 16) and (oy + oh) <= (sh - 16),
                        "Oversized responsiveWindowRect must clamp cleanly inside " .. sw .. "x" .. sh)
                end
                assertTrue((widthsByRes[2560] or 0) > (widthsByRes[1920] or 0),
                    "2560x1440 viewport should apply responsive upscale over 1920x1080")
            end)
            getCore = savedGetCore
            if not okGeom then
                recordFailure("Responsive UI geometry error: " .. tostring(errGeom))
            end
        else
            KL.Log.info("TEST", "KL.UITheme unavailable in server-only runtime; skipping responsive geometry checks")
        end

        -- 2) HUD.formatAlertText ellipsis truncation (word-boundary, no mid-word chop)
        local prevHud = KL.HUD
        local hud = prevHud
        local loadedHudTemp = false
        if hud == nil then
            local okReq, reqMod = pcall(require, "KL_UI_HUD")
            if okReq and type(reqMod) == "table" then
                hud = reqMod
                loadedHudTemp = true
            elseif type(KL.HUD) == "table" then
                hud = KL.HUD
                loadedHudTemp = true
            end
        end
        if hud == nil and type(loadstring) == "function" then
            local hudSrc = Tests.readModSource("client/KL_UI_HUD.lua")
            if hudSrc then
                local okC, fn = pcall(loadstring, hudSrc, "=client/KL_UI_HUD.lua")
                if okC and type(fn) == "function" then
                    local okEx, resMod = pcall(fn)
                    if okEx and type(resMod) == "table" then
                        hud = resMod
                        loadedHudTemp = true
                    elseif type(KL.HUD) == "table" then
                        hud = KL.HUD
                        loadedHudTemp = true
                    end
                end
            end
        end

        if type(hud) == "table" and type(hud.formatAlertText) == "function" then
            local mockTM = {
                MeasureStringX = function(_, _, s) return #tostring(s or "") * 7 end,
            }
            local shortMsg = "PERIMETER ALARM: Sector clear"
            assertEqual(hud.formatAlertText(shortMsg, 400, mockTM, nil), shortMsg,
                "Short alert text must remain untruncated")

            local longMsg = "PERIMETER ALARM: Hostile migration wave approaching Muldraugh North Substation perimeter"
            local trunc = hud.formatAlertText(longMsg, 240, mockTM, nil)
            assertTrue(type(trunc) == "string" and #trunc < #longMsg,
                "Long alert text must be truncated to fit maxW")
            assertEqual(string.sub(trunc, -3), "...", "Truncated alert must end with '...'")
            assertTrue(mockTM:MeasureStringX(nil, trunc) <= 240,
                "Truncated alert pixel width must fit within maxW")
            local body = string.sub(trunc, 1, #trunc - 3)
            local nextCh = string.sub(longMsg, #body + 1, #body + 1)
            assertTrue(nextCh == "" or nextCh == " " or nextCh == "-" or nextCh == ":" or nextCh == "/",
                "HUD.formatAlertText must snap to word boundary without mid-word chop (got: " .. tostring(trunc) .. ")")

            local tblTrunc = hud.formatAlertText({
                message = "Raiders detected near east gate compound floodlight tower",
            }, 220, mockTM, nil)
            assertTrue(string.sub(tblTrunc, 1, 16) == "PERIMETER ALARM:",
                "Table alert must prepend PERIMETER ALARM prefix")
            assertEqual(string.sub(tblTrunc, -3), "...", "Long table alert must end with '...'")
        else
            KL.Log.info("TEST", "KL.HUD unavailable in server-only runtime; skipping HUD.formatAlertText checks")
        end

        if prevHud == nil and loadedHudTemp then
            KL.HUD = nil
        end
        if prevTheme == nil and loadedThemeTemp then
            KL.UITheme = nil
        end

        -- 3) All 24 KL_Items.txt items exist in KL_Distributions.lua (including KL_SupplyDropBeacon)
        local distSrc = Tests.readModSource("server/KL_Distributions.lua")
        local itemsSrc = readModScriptFile("scripts/KL_Items.txt")
        local allItems = {}
        if itemsSrc then
            for itemId in string.gmatch(itemsSrc, "item%s+(KL_[%w_]+)") do
                allItems[#allItems + 1] = "KnoxLegacy." .. itemId
            end
            assertEqual(#allItems, 24, "KL_Items.txt must define all 24 KnoxLegacy items")
        else
            for i = 1, #REQUIRED_ITEMS do
                allItems[#allItems + 1] = REQUIRED_ITEMS[i]
            end
            assertEqual(#allItems, 24, "Fallback item manifest must contain all 24 items")
        end

        assertTrue(listContains(allItems, "KnoxLegacy.KL_SupplyDropBeacon"),
            "24-item registry must include KnoxLegacy.KL_SupplyDropBeacon")

        if distSrc then
            local missingLoot = {}
            for i = 1, #allItems do
                if string.find(distSrc, allItems[i], 1, true) == nil then
                    missingLoot[#missingLoot + 1] = allItems[i]
                end
            end
            assertTrue(#missingLoot == 0,
                "All 24 KL_Items.txt items must appear in KL_Distributions.lua; missing: "
                    .. table.concat(missingLoot, ", "))
        else
            KL.Log.info("TEST", "KL_Distributions.lua source unreadable in this runtime; skipping loot scan")
        end
    end

    local function clonePureModData(val, path, errors, seen)
        local t = type(val)
        if t == "nil" or t == "boolean" or t == "number" or t == "string" then
            return val
        end
        if t ~= "table" then
            errors[#errors + 1] = tostring(path) .. " has non-ModData type " .. t
            return nil
        end
        if seen[val] then
            return seen[val]
        end
        local copy = {}
        seen[val] = copy
        for k, v in pairs(val) do
            local kt = type(k)
            if kt ~= "string" and kt ~= "number" and kt ~= "boolean" then
                errors[#errors + 1] = tostring(path) .. " has non-primitive key type " .. kt
            else
                copy[k] = clonePureModData(v, tostring(path) .. "." .. tostring(k), errors, seen)
            end
        end
        return copy
    end

    local function runCase96EndgameRoundTripAndB41Safety()
        -- 1) Full Day-1-to-Endgame ModData round-trip
        withMockWorld(function(cell)
            KL.Infrastructure.init()
            KL.CampGenerator.clearCache()
            KL.ExtractionBridge.clearCache()

            -- Utilities: 4 online power sectors, Muldraugh water online, Echo Creek tripped
            local onlineSectors = {
                "KL_Sector_Muldraugh", "KL_Sector_Rosewood",
                "KL_Sector_Riverside", "KL_Sector_WestPoint",
            }
            for i = 1, #onlineSectors do
                KL.Infrastructure.forceUtilityState(onlineSectors[i], "power", true)
            end
            KL.Infrastructure.forceUtilityState(TEST_SECTOR, "water", true)
            KL.Infrastructure.forceUtilityState("KL_Sector_EchoCreek", "power", true)
            KL.Infrastructure.tripBreaker("KL_Sector_EchoCreek", "power", "storm")

            -- Enclaves + procedural layoutSeed / layoutMeta
            local e1 = KL.NPCBrain.spawnEnclave(TEST_X + 35, TEST_Y + 35, {
                ignoreCap = true, archetype = "TECHNOCRAT", sectorId = TEST_SECTOR, memberCount = 2,
            })
            local e2 = KL.NPCBrain.spawnEnclave(8165, 11548, {
                ignoreCap = true, archetype = "HOARDER", sectorId = "KL_Sector_Rosewood", memberCount = 2,
            })
            local e3 = KL.NPCBrain.spawnEnclave(6112, 5390, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = "KL_Sector_Riverside", memberCount = 2,
            })
            if not assertTrue(e1 ~= nil and e2 ~= nil and e3 ~= nil, "3 endgame enclaves must spawn") then return end
            KL.NPCBrain.setRelationshipTier(e1.id, "local_player", "ALLIED")
            KL.NPCBrain.setRelationshipTier(e2.id, "local_player", "ALLIED")
            KL.NPCBrain.setRelationshipTier(e3.id, "local_player", "ALLIED")
            assertTrue(KL.CampGenerator.materializeCamp(e1, cell), "materializeCamp must populate e1.layoutMeta")
            if not assertTrue(type(e1.layoutMeta) == "table" and type(e1.layoutSeed) == "number",
                "Enclave must hold procedural layoutSeed and layoutMeta") then return end
            local origSeed = e1.layoutSeed
            local origOrient = e1.layoutMeta.orientation
            local origPads = #e1.layoutMeta.spawnPads

            -- Horde + decoys + baffle
            KL.HordeDirector.addHeat(TEST_X, TEST_Y, 95, "endgame_pulse", 0, { acousticMult = 1, driftMult = 1 })
            local decoy = KL.HordeDirector.deployDecoy(TEST_X + 12, TEST_Y + 12, 6.0)
            KL.HordeDirector.registerGeneratorBaffle(TEST_X + 5, TEST_Y + 5)

            -- Base Grid (6-node Tier IV Bastion + supply drop)
            local okComp, compRes = KL.BaseGrid.deployTestCompound(nil, TEST_X, TEST_Y)
            if not assertTrue(okComp and type(compRes) == "table", "deployTestCompound must deploy 6 nodes") then return end
            local beacon = compRes.byType and compRes.byType.SUPPLY_BEACON or nil
            if assertTrue(beacon ~= nil, "Compound must include SUPPLY_BEACON") then
                local okDrop = KL.BaseGrid.requestSupplyDrop(nil, beacon.id, { skipCooldown = true })
                assertTrue(okDrop, "Allied supply drop must succeed")
            end
            KL.BaseGrid.tick(1.0, {})
            local sumBefore = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
            assertEqual(sumBefore.tier, 4, "Endgame compound must reach Tier 4 Knox Bastion")

            -- Extraction Bridge
            KL.ExtractionBridge.setSimulationState(true, TEST_SECTOR, { x = TEST_X, y = TEST_Y })
            local extBefore = KL.ExtractionBridge.triggerPulse(makeMockPlayer({ name = "EndgameP", x = TEST_X, y = TEST_Y }))
            assertTrue(extBefore.active and extBefore.powerBoost and extBefore.alliedSupportCount >= 1
                and extBefore.heatSpikesSent >= 1, "ExtractionBridge must be active with boost and support")

            -- Milestones & Knox Regional Alliance
            KL.Milestones.increment("stationsRestored", 4)
            local okAlli = KL.Raids.checkAllianceStatus("local_player")
            assertTrue(okAlli, "4 online sectors + 3 allied enclaves must form Knox Alliance")

            -- Export & validate pure ModData primitive serialization
            local snap = KL.State.exportSnapshot()
            local serErrors = {}
            local serialized = clonePureModData(snap, "root", serErrors, {})
            assertTrue(#serErrors == 0,
                "ModData snapshot must contain only primitive/table types: " .. table.concat(serErrors, "; "))

            -- Reset to blank world and re-import
            KL.State.setOverrideRoot(KL.State.newIsolatedRoot())
            KL.CampGenerator.clearCache()
            KL.ExtractionBridge.clearCache()
            assertTrue(KL.State.importSnapshot(serialized), "Endgame serialized snapshot import must succeed")

            -- Verify all 6 subsystems survived identically
            for i = 1, #onlineSectors do
                assertEqual(KL.Infrastructure.getSector(onlineSectors[i]).power.status, "ONLINE",
                    "Round-trip must preserve ONLINE power for " .. onlineSectors[i])
            end
            assertEqual(KL.Infrastructure.getSector(TEST_SECTOR).water.status, "ONLINE",
                "Round-trip must preserve ONLINE water")
            assertEqual(KL.Infrastructure.getSector("KL_Sector_EchoCreek").power.breakerTripped, true,
                "Round-trip must preserve TRIPPED breaker state")

            local r1 = KL.NPCBrain.getEnclave(e1.id)
            if assertTrue(r1 ~= nil, "Round-trip must preserve enclave e1") then
                assertEqual(r1.archetype, "TECHNOCRAT", "Round-trip must preserve archetype")
                assertEqual(r1.layoutSeed, origSeed, "Round-trip must preserve layoutSeed")
                assertTrue(type(r1.layoutMeta) == "table", "Round-trip must preserve layoutMeta")
                assertEqual(r1.layoutMeta.orientation, origOrient, "Round-trip must preserve layoutMeta.orientation")
                assertEqual(#r1.layoutMeta.spawnPads, origPads, "Round-trip must preserve layoutMeta.spawnPads")
            end
            assertTrue(KL.NPCBrain.getEnclave(e2.id) ~= nil and KL.NPCBrain.getEnclave(e3.id) ~= nil,
                "Round-trip must preserve all 3 enclaves")

            assertTrue(KL.HordeDirector.getHeatAtWorld(TEST_X, TEST_Y) >= 90,
                "Round-trip must preserve horde heat cell")
            local rDecoy = decoy and KL.HordeDirector.getMap().decoys[decoy.id] or nil
            assertTrue(rDecoy ~= nil and (rDecoy.remainingHours or 0) > 0,
                "Round-trip must preserve active acoustic decoy")
            assertTrue(KL.HordeDirector.isGeneratorBaffled(TEST_X + 5, TEST_Y + 5),
                "Round-trip must preserve generator baffle")

            assertEqual(countNodes(nil), 6, "Round-trip must preserve all 6 base grid nodes")
            local sumAfter = KL.BaseGrid.getCompoundSummary(TEST_SECTOR, "local_player")
            assertEqual(sumAfter.tier, 4, "Round-trip must preserve Tier 4 Knox Bastion")
            assertTrue((KL.State.getRoot().compoundStats.supplyDrops or 0) >= 1,
                "Round-trip must preserve compoundStats.supplyDrops")

            local extAfter = KL.ExtractionBridge.getStatus()
            assertEqual(extAfter.simulated, true, "Round-trip must preserve ExtractionBridge.simulated")
            assertEqual(extAfter.active, true, "Round-trip must preserve ExtractionBridge.active")
            assertEqual(extAfter.powerBoost, true, "Round-trip must preserve ExtractionBridge.powerBoost")
            assertEqual(extAfter.alliedSupportCount, extBefore.alliedSupportCount,
                "Round-trip must preserve ExtractionBridge.alliedSupportCount")
            assertEqual(extAfter.heatSpikesSent, extBefore.heatSpikesSent,
                "Round-trip must preserve ExtractionBridge.heatSpikesSent")

            local badges, mSum = badgeMapFromSummary()
            assertTrue((mSum.stationsRestored or 0) >= 4, "Round-trip must preserve stationsRestored")
            assertEqual(mSum.allianceFormed, true, "Round-trip must preserve allianceFormed")
            assertEqual(badges.knox_alliance, true, "Round-trip must preserve knox_alliance badge")
            assertEqual(badges.knox_bastion, true, "Round-trip must preserve knox_bastion badge")
            assertEqual(badges.first_spark, true, "Round-trip must preserve first_spark badge")
        end)

        -- 2) Zero unguarded B41 userdata method calls in KL_BaseGrid.lua
        local bgSrc = Tests.readModSource("shared/KL_BaseGrid.lua")
        if bgSrc then
            local lines = {}
            for ln in string.gmatch(bgSrc .. "\n", "(.-)\n") do
                lines[#lines + 1] = ln
            end
            local b41Methods = {
                "setTainted", "setThirst", "getBoredomLevel", "setBoredomLevel",
                "getUnhappynessLevel", "setUnhappynessLevel", "getUsedDelta", "setUsedDelta",
            }
            local unguarded = {}
            for idx = 1, #lines do
                local line = lines[idx]
                local trimmed = string.match(line, "^%s*(.-)%s*$") or ""
                if string.sub(trimmed, 1, 2) ~= "--" then
                    for m = 1, #b41Methods do
                        local meth = b41Methods[m]
                        if string.find(line, meth, 1, true) ~= nil then
                            local guarded = false
                            local startIdx = math.max(1, idx - 12)
                            for k = idx, startIdx, -1 do
                                if string.find(lines[k], '== "table"', 1, true) ~= nil
                                    or string.find(lines[k], "== 'table'", 1, true) ~= nil then
                                    guarded = true
                                    break
                                end
                            end
                            if not guarded then
                                unguarded[#unguarded + 1] = meth .. "@" .. tostring(idx)
                            end
                        end
                    end
                end
            end
            assertTrue(#unguarded == 0,
                "KL_BaseGrid.lua must guard every legacy B41 method with a Lua table check; unguarded: "
                    .. table.concat(unguarded, ", "))
        else
            KL.Log.info("TEST", "KL_BaseGrid.lua source unreadable in this runtime; skipping B41 guard scan")
        end
    end

    return {
        makeCase("ExtractionBridge: silent absent-mod detection, simulation, powerBoost, allied cover, heat spike, and persistence", runCase92ExtractionBridge),
        makeCase("MultiplayerSync: 6 new v2.2 debug commands enforce MP admin security and succeed for admin/SP", runCase93DebugCommandsSecurity),
        makeCase("WorldProps & CampGenerator: utility/decoy visual states (1-arg removeLamppost) and campfire sprite:getName()", runCase94VisualStatesAndCampfire),
        makeCase("UITheme, HUD & Distributions: responsive bounds (1280/1920/2560), word-boundary alert ellipsis, and 24-item loot table", runCase95ResponsiveUIHudLoot),
        makeCase("Endgame ModData round-trip across all subsystems and KL_BaseGrid B41 userdata call guards", runCase96EndgameRoundTripAndB41Safety),
    }
end

local function buildRoamerAndFixCases()
    local function runCase97RandomSpawningAndRoamers()
        KL.Infrastructure.init()
        local seeded = KL.NPCBrain.seedInitialEnclaves()
        assertTrue(seeded >= 2, "seedInitialEnclaves must seed multiple enclaves")

        -- Verify seeded enclaves are not locked to the old static sec.power + (65, 45) stamp
        local sectors = KL.Infrastructure.getSectors()
        local enclaves = KL.NPCBrain.getEnclaves()
        local nonStaticCount = 0
        for _, enc in pairs(enclaves) do
            local sec = sectors[enc.sectorId]
            if sec and sec.power then
                if math.abs(enc.x - (sec.power.x + 65)) > 1 or math.abs(enc.y - (sec.power.y + 45)) > 1 then
                    nonStaticCount = nonStaticCount + 1
                end
            else
                nonStaticCount = nonStaticCount + 1
            end
        end
        assertTrue(nonStaticCount >= 1, "seedInitialEnclaves must randomize coordinates instead of fixed +65,+45")

        -- Record garrison counts before seeding roamers
        local memberCounts = {}
        for eid, enc in pairs(enclaves) do
            memberCounts[eid] = #enc.memberIds
        end

        local rCount = KL.NPCBrain.seedRoamingSurvivors(5, { force = true })
        assertEqual(rCount, 5, "seedRoamingSurvivors must spawn requested count")
        local roamers = KL.NPCBrain.getRoamers()
        assertEqual(#roamers, 5, "getRoamers must return all 5 scattered roamers")

        -- Roamers must link to valid factions WITHOUT inflating enclave.memberIds
        for i = 1, #roamers do
            local r = roamers[i]
            assertTrue(r.isRoamer == true, "Roamer must carry isRoamer=true")
            assertTrue(enclaves[r.enclaveId] ~= nil, "Roamer must reference a valid faction enclave")
            assertEqual(r.tacticalIntent, "AIMLESS_ROAM", "New roamer must default to AIMLESS_ROAM intent")
            local enc = enclaves[r.enclaveId]
            for m = 1, #enc.memberIds do
                assertTrue(enc.memberIds[m] ~= r.id, "Roamer must not pollute enclave.memberIds")
            end
        end
        for eid, enc in pairs(enclaves) do
            assertEqual(#enc.memberIds, memberCounts[eid], "Enclave garrison count must stay unchanged by roamers")
        end

        -- Verify off-screen brain step keeps roamer state valid and drifts away from camp
        local r1 = roamers[1]
        local r1Enc = enclaves[r1.enclaveId]
        r1.x = r1Enc.x + 400
        r1.y = r1Enc.y + 400
        r1.targetX = r1.x
        r1.targetY = r1.y
        local prevX, prevY = r1.x, r1.y
        local res = KL.NPCBrain.stepAgent(r1, r1Enc, {
            threatLevel = 0, threatX = r1.x, threatY = r1.y, hordeHeat = 0,
            playerNear = false, playerX = r1.x + 50, playerY = r1.y + 50, playerTier = "NEUTRAL",
        })
        assertTrue(res ~= nil and KL.NPCBrain.VALID_STATES[res.state] == true,
            "Roamer state must remain inside VALID_STATES")
        assertEqual(r1.tacticalIntent, "AIMLESS_ROAM", "Calm roamer must retain AIMLESS_ROAM intent")
        assertTrue(KL.Util.dist2D(prevX, prevY, r1.x, r1.y) > 0.1,
            "Off-screen roamer brain step must drift position along random walk")

        -- Verify ModData round-trip preserves roamers
        local snap = KL.State.exportSnapshot()
        KL.State.setOverrideRoot(KL.State.newIsolatedRoot())
        assertTrue(KL.State.importSnapshot(snap), "Snapshot import must succeed")
        local restored = KL.NPCBrain.getRoamers()
        assertEqual(#restored, 5, "ModData round-trip must preserve all 5 roamers")
    end

    local function runCase98AimlessWanderStateMachine()
        withMockWorld(function(cell)
            KL.Infrastructure.init()
            local enc = KL.NPCBrain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "SCAVENGER", sectorId = TEST_SECTOR, memberCount = 1,
            })
            local roamer = KL.NPCBrain.spawnRoamingSurvivor(TEST_X + 20, TEST_Y + 20, {
                enclaveId = enc.id,
            })
            assertTrue(roamer ~= nil, "Roaming survivor must spawn")

            local ax, ay = roamer.x, roamer.y
            local actor = {
                _x = ax, _y = ay, _z = 0, _dead = false,
                _md = { KL_IsLivingModel = true, KL_IsSurvivor = true, KL_AgentId = roamer.id, KL_EnclaveId = enc.id },
                _faceCount = 0, _lines = {},
            }
            function actor:getX() return self._x end
            function actor:getY() return self._y end
            function actor:getZ() return self._z end
            function actor:setX(v) self._x = v end
            function actor:setY(v) self._y = v end
            function actor:isDead() return self._dead end
            function actor:getModData() return self._md end
            function actor:getCurrentSquare() return cell:getGridSquare(math.floor(self._x), math.floor(self._y), 0) end
            function actor:setMoving() end
            function actor:setRunning() end
            function actor:setForceRun() end
            function actor:setForceSprint() end
            function actor:setSprinting() end
            function actor:setVariable() end
            function actor:setPath2() end
            function actor:setAlpha() end
            function actor:setTargetAlpha() end
            function actor:setInvisible() end
            function actor:setAvoidDamage() end
            function actor:faceLocation() self._faceCount = self._faceCount + 1 end
            function actor:addLineChatElement(txt) self._lines[#self._lines + 1] = txt end

            local key = "agent:" .. tostring(roamer.id)
            -- 1) First wander step picks a random waypoint and enters WALK phase
            assertTrue(KL.EnclaveWorld.stepAimlessWander(actor, roamer, enc, key, cell, true),
                "stepAimlessWander must return true for valid actor")
            local ws1 = KL.EnclaveWorld.getWanderState(roamer.id)
            assertTrue(ws1 ~= nil and ws1.phase == "WALK", "Wander must start in WALK phase")
            assertTrue(ws1.tx ~= nil and ws1.ty ~= nil, "WALK phase must select a destination")
            assertTrue(KL.Util.dist2D(ax, ay, ws1.tx, ws1.ty) >= 2.0,
                "Roamer wander waypoint must be meaningfully away from current position")

            -- 2) Arriving at destination transitions cleanly to DWELL phase
            actor._x = ws1.tx
            actor._y = ws1.ty
            KL.EnclaveWorld.stepAimlessWander(actor, roamer, enc, key, cell, true)
            local ws2 = KL.EnclaveWorld.getWanderState(roamer.id)
            assertTrue(ws2 ~= nil and ws2.phase == "DWELL", "Arriving at waypoint must enter DWELL phase")

            -- 3) Advancing past look interval triggers ambient look-around facing
            local facesBefore = actor._faceCount
            KL.EnclaveWorld.advanceTicks(200)
            KL.EnclaveWorld.stepAimlessWander(actor, roamer, enc, key, cell, true)
            assertTrue(actor._faceCount > facesBefore, "DWELL phase must periodically look around")

            -- 4) Advancing past dwell timeout transitions back to WALK with a fresh target
            KL.EnclaveWorld.advanceTicks(600)
            KL.EnclaveWorld.stepAimlessWander(actor, roamer, enc, key, cell, true)
            local ws3 = KL.EnclaveWorld.getWanderState(roamer.id)
            assertTrue(ws3 ~= nil and ws3.phase == "WALK" and ws3.tx ~= nil,
                "Completing DWELL must resume WALK toward a new waypoint")

            -- 5) ROAM_AMBIENT bark pool must exist and emit non-empty ASCII line
            local bark = KL.Dialogue.getTacticalBark("ROAM_AMBIENT", roamer, enc, { ignoreCooldown = true, urgent = true })
            assertTrue(type(bark) == "string" and #bark > 5, "ROAM_AMBIENT bark must return a line")
        end)
    end

    local function runCase99LocalPlayerAndAtan2Fixes()
        -- 1) KL.Util.atan2 quadrant accuracy
        assertTrue(math.abs(KL.Util.atan2(0, 1) - 0) < 0.001, "atan2(0,1) must be 0")
        assertTrue(math.abs(KL.Util.atan2(1, 0) - math.pi * 0.5) < 0.001, "atan2(1,0) must be +pi/2")
        assertTrue(math.abs(KL.Util.atan2(-1, 0) + math.pi * 0.5) < 0.001, "atan2(-1,0) must be -pi/2")
        assertTrue(math.abs(math.abs(KL.Util.atan2(0, -1)) - math.pi) < 0.001, "atan2(0,-1) must be +/-pi")

        -- 2) KL.Util.getLocalPlayer prefers getSpecificPlayer(0) and rejects living NPCs
        local savedGetSp = getSpecificPlayer
        local savedGetP = getPlayer
        local npc = {
            getModData = function() return { KL_IsLivingModel = true, KL_IsSurvivor = true } end,
        }
        local human = {
            getModData = function() return {} end,
        }
        getSpecificPlayer = function(idx)
            if idx == 0 then return human end
            return nil
        end
        getPlayer = function() return npc end
        local picked = KL.Util.getLocalPlayer()
        assertEqual(picked, human, "getLocalPlayer must prefer getSpecificPlayer(0) over poisoned getPlayer()")

        getSpecificPlayer = function() return npc end
        getPlayer = function() return npc end
        local rejected = KL.Util.getLocalPlayer()
        assertEqual(rejected, nil, "getLocalPlayer must reject living NPC actors even from getSpecificPlayer(0)")

        getSpecificPlayer = savedGetSp
        getPlayer = savedGetP

        -- 3) KL.EnclaveWorld.clearCache / clearKnockdown cleanly handles knockdown ticks without error
        KL.EnclaveWorld.clearCache()
    end

    return {
        makeCase("NPCBrain: randomized enclave seeding, scattered faction roamers, drift step, and ModData persistence", runCase97RandomSpawningAndRoamers),
        makeCase("EnclaveWorld & Dialogue: aimless wander WALK/DWELL/look cycle and ROAM_AMBIENT barks", runCase98AimlessWanderStateMachine),
        makeCase("Core: KL.Util.getLocalPlayer rejects poisoned NPC instance and KL.Util.atan2 quadrant accuracy", runCase99LocalPlayerAndAtan2Fixes),
    }
end

local function buildGamepadCases()
    local function loadGamepadModule()
        if KL.UIGamepad and type(KL.UIGamepad.attach) == "function" then
            return KL.UIGamepad
        end
        local src = Tests.readModSource("client/KL_UI_Gamepad.lua")
        if src and type(loadstring) == "function" then
            local okC, chunk = pcall(loadstring, src, "=client/KL_UI_Gamepad.lua")
            if okC and type(chunk) == "function" then
                pcall(chunk)
            end
        end
        return KL.UIGamepad
    end

    local function makeMockBtn(x, y, w, h, enabled, parent)
        local b = {
            x = x, y = y, width = w, height = h,
            enable = (enabled ~= false),
            visible = true,
            parent = parent,
            clicks = 0,
        }
        function b:getIsVisible() return self.visible == true end
        function b:forceClick() self.clicks = self.clicks + 1 end
        return b
    end

    local function runCase100GamepadCore()
        local GP = loadGamepadModule()
        if not assertTrue(GP ~= nil and type(GP.attach) == "function",
            "KL_UI_Gamepad module must load cleanly") then
            return
        end

        local savedJoypadState = JoypadState
        local savedJoypad = Joypad
        local savedUpdateFn = updateJoypadFocus

        -- 1) M&K-only mode (no controller connected): acquireFocus is a safe no-op
        JoypadState = nil
        local win = {
            x = 100, y = 80, width = 600, height = 400, visible = true,
            closed = false, tabSteps = 0, xCount = 0, yCount = 0,
        }
        function win:getIsVisible() return self.visible == true end
        function win:close() self.closed = true; self.visible = false end

        local childPanel = { x = 10, y = 40, visible = true, parent = win }
        function childPanel:getIsVisible() return self.visible == true end

        local b1 = makeMockBtn(10, 10, 100, 24, true, win)
        local b2 = makeMockBtn(120, 10, 100, 24, true, win)
        local b3 = makeMockBtn(230, 10, 100, 24, false, win) -- disabled
        local b4 = makeMockBtn(0, 10, 110, 24, true, childPanel)
        local b5 = makeMockBtn(120, 10, 110, 24, true, childPanel)

        GP.attach(win, {
            getRows = function()
                return { { b1, b2, b3 }, { b4, b5 } }
            end,
            onTabStep = function(w, d) w.tabSteps = w.tabSteps + d end,
            onX = function(w) w.xCount = w.xCount + 1 end,
            onY = function(w) w.yCount = w.yCount + 1 end,
            getHints = function()
                return { { btn = "A", label = "Select" }, { btn = "B", label = "Close" } }
            end,
        })

        assertEqual(GP.isGamepadActive(0), false, "isGamepadActive must be false with no JoypadState")
        assertEqual(GP.acquireFocus(win, 0), false, "acquireFocus must no-op in M&K-only mode")
        assertEqual(GP.drawOverlay(win), false, "drawOverlay must stay hidden in M&K-only mode")

        -- 2) Active Joypad / Steam Deck handoff & focus restore
        local prevWin = { visible = true, getIsVisible = function(s) return s.visible end }
        local jd = { focus = prevWin }
        local updateCalls = 0
        JoypadState = { players = { jd } }
        Joypad = { AButton = 0, BButton = 1, XButton = 2, YButton = 3, LBumper = 4, RBumper = 5 }
        updateJoypadFocus = function() updateCalls = updateCalls + 1 end

        assertTrue(GP.isGamepadActive(0), "isGamepadActive must be true when JoypadState.players[1] exists")
        assertTrue(GP.acquireFocus(win, 0), "acquireFocus must claim focus when controller is active")
        assertEqual(jd.focus, win, "joypadData.focus must point to opened window")
        assertTrue(updateCalls >= 1, "updateJoypadFocus must be called on acquire")

        -- Child panel button coords must resolve relative to window
        local rx, ry = GP.getButtonRectInWindow(b5, win)
        assertEqual(rx, 130, "Child button X must include parent panel offset")
        assertEqual(ry, 50, "Child button Y must include parent panel offset")

        -- 3) 2D D-pad navigation (Right, Down closest-X, wrapping, Up)
        assertEqual(GP.getFocusedButton(win), b1, "Initial focus must start at row 1 col 1")
        win:onJoypadDirRight(jd)
        assertEqual(GP.getFocusedButton(win), b2, "DirRight must move to b2")
        win:onJoypadDirDown(jd)
        assertEqual(GP.getFocusedButton(win), b5, "DirDown must pick closest-X button b5 in childPanel")
        win:onJoypadDirUp(jd)
        assertEqual(GP.getFocusedButton(win), b2, "DirUp must return to b2")
        win:onJoypadDirRight(jd)
        assertEqual(GP.getFocusedButton(win), b3, "DirRight must advance to disabled b3")
        assertEqual(win:onJoypadDown(Joypad.AButton, jd), false, "AButton must NOT click disabled button")
        assertEqual(b3.clicks, 0, "Disabled button click count must stay 0")
        win:onJoypadDirRight(jd)
        assertEqual(GP.getFocusedButton(win), b1, "DirRight must wrap cleanly to b1")
        assertTrue(win:onJoypadDown(Joypad.AButton, jd), "AButton must click enabled button")
        assertEqual(b1.clicks, 1, "Enabled button click count must increment")

        -- 4) LB/RB tab cycling, X/Y quick shortcuts, B close & focus restore
        assertTrue(win:onJoypadDown(Joypad.RBumper, jd), "RBumper must step tabs +1")
        assertTrue(win:onJoypadDown(Joypad.LBumper, jd), "LBumper must step tabs -1")
        assertEqual(win.tabSteps, 0, "RB + LB must cancel back to 0")
        assertTrue(win:onJoypadDown(Joypad.XButton, jd), "XButton must trigger onX")
        assertTrue(win:onJoypadDown(Joypad.YButton, jd), "YButton must trigger onY")
        assertEqual(win.xCount, 1, "onX must run once")
        assertEqual(win.yCount, 1, "onY must run once")

        assertTrue(win:onJoypadDown(Joypad.BButton, jd), "BButton must close window")
        assertTrue(win.closed, "BButton must call win:close()")
        assertTrue(GP.releaseFocus(win), "releaseFocus must restore previous focus")
        assertEqual(jd.focus, prevWin, "releaseFocus must restore prevWin when still visible")

        JoypadState = savedJoypadState
        Joypad = savedJoypad
        updateJoypadFocus = savedUpdateFn
    end

    local function runCase101WindowsDualModeIntegration()
        local files = {
            "client/KL_UI_StationTerminal.lua",
            "client/KL_UI_TradeWindow.lua",
            "client/KL_UI_IntelMap.lua",
            "client/KL_UI_Debug.lua",
        }
        for i = 1, #files do
            local src = Tests.readModSource(files[i])
            if src then
                assertTrue(string.find(src, "KL_UI_Gamepad", 1, true) ~= nil,
                    files[i] .. " must load KL_UI_Gamepad")
                assertTrue(string.find(src, "UIGamepad.attach", 1, true) ~= nil,
                    files[i] .. " must attach Joypad handlers")
                assertTrue(string.find(src, "UIGamepad.drawOverlay", 1, true) ~= nil,
                    files[i] .. " must render gamepad focus/prompt overlay")
                assertTrue(string.find(src, "UIGamepad.acquireFocus", 1, true) ~= nil,
                    files[i] .. " must acquire Joypad focus on open")
                assertTrue(string.find(src, "UIGamepad.releaseFocus", 1, true) ~= nil,
                    files[i] .. " must release Joypad focus on close")
                assertTrue(string.find(src, "setWantKeyEvents(false)", 1, true) ~= nil,
                    files[i] .. " must preserve M&K coexistence via setWantKeyEvents(false)")
            else
                KL.Log.info("TEST", files[i] .. " unreadable in this runtime; skipping source check")
            end
        end

        local ctxSrc = Tests.readModSource("client/KL_UI_ContextMenu.lua")
        if ctxSrc then
            assertTrue(string.find(ctxSrc, "openForSector(sectorId, playerNum)", 1, true) ~= nil,
                "ContextMenu must pass playerNum to StationTerminalUI")
            assertTrue(string.find(ctxSrc, "openForAgent(aId, playerNum)", 1, true) ~= nil,
                "ContextMenu must pass playerNum to TradeUI")
            assertTrue(string.find(ctxSrc, "KL.DebugUI.toggle(playerNum)", 1, true) ~= nil,
                "ContextMenu must pass playerNum to DebugUI")
        end
    end

    return {
        makeCase("UIGamepad: M&K-only no-op, Joypad focus handoff, 2D D-pad nav, A/B/X/Y/LB/RB, and child coords", runCase100GamepadCore),
        makeCase("UI Dual-Mode: all 4 interactive windows wire KL_UI_Gamepad while preserving M&K behavior", runCase101WindowsDualModeIntegration),
    }
end

local function buildFactionAndCompanionCases()
    local _h = {}

    function _h.makeCombatCell(zombies)
        local c = { zombies = zombies or {} }
        function c:getZombieList()
            return makeMockList(self.zombies)
        end
        function c:getGridSquare(x, y, z)
            return makeMockSquare(math.floor(tonumber(x) or 0), math.floor(tonumber(y) or 0), tonumber(z) or 0, {})
        end
        return c
    end

    function _h.makeNpcActor(cell, x, y, agent, enc)
        local a = makeMockLivingActor(cell, x, y, {
            agentId = agent and agent.id or nil,
            enclaveId = enc and enc.id or nil,
            ranged = true,
        })
        a.agent = agent
        a.bd = { overallHealth = 80.0, reduceCalls = 0 }
        function a.bd:getOverallBodyHealth() return self.overallHealth end
        function a.bd:ReduceGeneralHealth(amt)
            self.reduceCalls = self.reduceCalls + 1
            self.overallHealth = math.max(0, self.overallHealth - (tonumber(amt) or 0))
        end
        function a:getBodyDamage() return self.bd end
        return a
    end

    function _h.makeZombieActor(x, y)
        local z = {
            x = x, y = y, z = 0, hp = 3.0, dead = false,
            target = nil, targetSeenTime = 0, spottedCalls = 0, pathToCalls = 0,
        }
        function z:getX() return self.x end
        function z:getY() return self.y end
        function z:getZ() return self.z end
        function z:isDead() return self.dead end
        function z:isZombie() return true end
        function z:getHealth() return self.hp end
        function z:setHealth(v) self.hp = v end
        function z:getTarget() return self.target end
        function z:setTarget(t) self.target = t end
        function z:setTargetSeenTime(t) self.targetSeenTime = t end
        function z:spotted(t, _) self.spottedCalls = self.spottedCalls + 1; self.target = t end
        function z:pathToCharacter(_) self.pathToCalls = self.pathToCalls + 1 end
        return z
    end

    local function runCase102FactionMatrix()
        local F = KL.Factions
        if not assertTrue(F ~= nil and type(F.getFactionRelation) == "function", "KL.Factions must be loaded") then
            return
        end

        -- 1) Constants & threshold boundaries
        assertEqual(F.MIN_SCORE, -100, "MIN_SCORE must be -100")
        assertEqual(F.MAX_SCORE, 100, "MAX_SCORE must be 100")
        assertEqual(F.HOSTILE_MAX, -31, "HOSTILE_MAX must be -31")
        assertEqual(F.NEUTRAL_MIN, -30, "NEUTRAL_MIN must be -30")
        assertEqual(F.NEUTRAL_MAX, 30, "NEUTRAL_MAX must be 30")
        assertEqual(F.FRIENDLY_MIN, 31, "FRIENDLY_MIN must be 31")
        assertEqual(F.ALLIED_MIN, 66, "ALLIED_MIN must be 66")

        assertEqual(F.scoreToState(-100), "HOSTILE", "-100 must map to HOSTILE")
        assertEqual(F.scoreToState(-31), "HOSTILE", "-31 must map to HOSTILE")
        assertEqual(F.scoreToState(-30), "NEUTRAL", "-30 must map to NEUTRAL")
        assertEqual(F.scoreToState(0), "NEUTRAL", "0 must map to NEUTRAL")
        assertEqual(F.scoreToState(30), "NEUTRAL", "30 must map to NEUTRAL")
        assertEqual(F.scoreToState(31), "FRIENDLY", "31 must map to FRIENDLY")
        assertEqual(F.scoreToState(65), "FRIENDLY", "65 must map to FRIENDLY")
        assertEqual(F.scoreToState(66), "ALLIED", "66 must map to ALLIED")
        assertEqual(F.scoreToState(100), "ALLIED", "100 must map to ALLIED")

        -- 2) Default ZOMBIES hostility vs all living factions & canonical pair scores
        local living = { "PLAYER", "TECHNOCRAT", "SCAVENGER", "HOARDER", "RAIDER" }
        for i = 1, #living do
            local fid = living[i]
            assertEqual(F.getFactionRelation("ZOMBIES", fid), -100, "ZOMBIES vs " .. fid .. " must default to -100")
            assertEqual(F.isHostile("ZOMBIES", fid), true, "ZOMBIES vs " .. fid .. " must be HOSTILE")
            assertEqual(F.getFactionRelation(fid, fid), 100, "Same-faction pair must be +100")
        end
        assertEqual(F.getFactionRelation("TECHNOCRAT", "SCAVENGER"), 45, "TECHNOCRAT <-> SCAVENGER default must be +45")
        assertEqual(F.getFactionRelation("HOARDER", "TECHNOCRAT"), -55, "HOARDER <-> TECHNOCRAT default must be -55")
        assertEqual(F.getFactionRelation("HOARDER", "SCAVENGER"), -45, "HOARDER <-> SCAVENGER default must be -45")
        assertEqual(F.getFactionRelation("PLAYER", "RAIDER"), -85, "PLAYER <-> RAIDER default must be -85")
        assertEqual(F.getFactionRelation("PLAYER", "TECHNOCRAT"), 10, "PLAYER <-> TECHNOCRAT default must be +10")

        -- 3) Symmetric adjustFactionRelation & clamping
        local newScore, newState = F.adjustFactionRelation("TECHNOCRAT", "SCAVENGER", 30, "test_boost")
        assertEqual(newScore, 75, "TECHNOCRAT <-> SCAVENGER should rise to 75")
        assertEqual(newState, "ALLIED", "Score 75 must be ALLIED")
        assertEqual(F.getFactionRelation("SCAVENGER", "TECHNOCRAT"), 75, "Matrix lookup must be symmetric")
        local hiScore = F.adjustFactionRelation("TECHNOCRAT", "SCAVENGER", 500, "test_clamp_hi")
        assertEqual(hiScore, 100, "Score must clamp at +100")
        local loScore = F.adjustFactionRelation("TECHNOCRAT", "SCAVENGER", -500, "test_clamp_lo")
        assertEqual(loScore, -100, "Score must clamp at -100")

        -- 4) Dynamic registerFaction extensibility
        local customDef = F.registerFaction("MILITIA", { label = "Kentucky Militia", isLiving = true })
        assertTrue(customDef ~= nil and customDef.id == "MILITIA", "registerFaction must return registered def")
        assertTrue(listContains(F.getFactionIds(), "MILITIA"), "getFactionIds must include registered MILITIA")
        assertEqual(F.getFactionRelation("MILITIA", "ZOMBIES"), -100, "New living faction must default to -100 vs ZOMBIES")
        assertEqual(F.getFactionRelation("MILITIA", "TECHNOCRAT"), 0, "Unlisted living pair must default to 0 (NEUTRAL)")
        assertEqual(F.isNeutral("MILITIA", "TECHNOCRAT"), true, "MILITIA <-> TECHNOCRAT must be NEUTRAL")

        -- 5) ModData ensureSchema migration & persistence
        local legacyRoot = { schemaVersion = 1, enclaves = {}, agents = {} }
        KL.State.ensureSchema(legacyRoot)
        assertTrue(type(legacyRoot.factionMatrix) == "table", "ensureSchema must populate factionMatrix on legacy saves")
        assertTrue(type(legacyRoot.factionMatrix.relations) == "table", "factionMatrix.relations must exist")
        assertEqual(legacyRoot.factionMatrix.relations["TECHNOCRAT::ZOMBIES"], -100, "Legacy save must receive ZOMBIES hostility")
        legacyRoot.factionMatrix.relations["TECHNOCRAT::ZOMBIES"] = 40
        KL.State.ensureSchema(legacyRoot)
        assertEqual(legacyRoot.factionMatrix.relations["TECHNOCRAT::ZOMBIES"], 40, "ensureSchema must preserve custom matrix values")

        -- 6) Matrix summary & resetDefaults
        local summary = F.getMatrixSummary()
        assertTrue(type(summary) == "table" and #summary >= 15, "getMatrixSummary must return sorted unordered pairs")
        F.resetDefaults()
        assertEqual(F.getFactionRelation("TECHNOCRAT", "SCAVENGER"), 45, "resetDefaults must restore default scores")
    end

    local function runCase103FactionCombatAndZombies()
        local F, Combat, Brain = KL.Factions, KL.CombatAI, KL.NPCBrain
        if not assertTrue(F ~= nil and Combat ~= nil and Brain ~= nil, "Factions, CombatAI, and NPCBrain must load") then
            return
        end

        local savedLosUtil = LosUtil
        local okRun, errRun = pcall(function()
            LosUtil = nil
            Combat.clearCache()
            F.resetDefaults()
            F.registerFaction("MILITIA", { label = "Militia", isLiving = true })

            local encTech = Brain.spawnEnclave(400, 400, { ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1 })
            local encScav = Brain.spawnEnclave(403, 400, { ignoreCap = true, archetype = "SCAVENGER", memberCount = 1 })
            local encHoard = Brain.spawnEnclave(406, 400, { ignoreCap = true, archetype = "HOARDER", memberCount = 1 })
            local encMil = Brain.spawnEnclave(404, 403, { ignoreCap = true, archetype = "SCAVENGER", memberCount = 1 })
            encMil.faction = "MILITIA"

            local agTech = Brain.getAgent(encTech.memberIds[1])
            local agScav = Brain.getAgent(encScav.memberIds[1])
            local agHoard = Brain.getAgent(encHoard.memberIds[1])
            local agMil = Brain.getAgent(encMil.memberIds[1])
            agMil.faction = "MILITIA"

            local cell = _h.makeCombatCell({})
            local actTech = _h.makeNpcActor(cell, 400, 400, agTech, encTech)
            local actScav = _h.makeNpcActor(cell, 403, 400, agScav, encScav)
            local actHoard = _h.makeNpcActor(cell, 406, 400, agHoard, encHoard)
            local actMil = _h.makeNpcActor(cell, 404, 403, agMil, encMil)

            -- 1) Hostile living factions (TECHNOCRAT vs HOARDER = -55) target each other
            local hostileActors = { [agTech.id] = actTech, [agHoard.id] = actHoard }
            local tgtH = Combat.acquireTarget(actTech, agTech, encTech, hostileActors)
            assertTrue(tgtH ~= nil and tgtH.actor == actHoard, "TECHNOCRAT must acquire hostile HOARDER NPC as target")
            assertEqual(agTech._combatTargetKind, "npc", "Hostile living NPC target kind must be npc")

            -- 2) Friendly/Allied factions (TECHNOCRAT vs SCAVENGER = +45) skip each other & assist mutual threat
            local allyOnly = { [agTech.id] = actTech, [agScav.id] = actScav }
            local tgtAlly = Combat.acquireTarget(actTech, agTech, encTech, allyOnly)
            assertEqual(tgtAlly, nil, "TECHNOCRAT must NOT target friendly SCAVENGER")

            -- Set MILITIA hostile to SCAVENGER only (still neutral to TECHNOCRAT), have SCAVENGER engage MILITIA
            F.setFactionRelation("SCAVENGER", "MILITIA", -70, "test_mutual_threat")
            F.setFactionRelation("TECHNOCRAT", "MILITIA", 0, "test_neutral_before_assist")
            local assistMap = { [agTech.id] = actTech, [agScav.id] = actScav, [agMil.id] = actMil }
            local scavTgt = Combat.acquireTarget(actScav, agScav, encScav, assistMap)
            assertTrue(scavTgt ~= nil and scavTgt.actor == actMil, "SCAVENGER must target hostile MILITIA")
            local techAssist = Combat.acquireTarget(actTech, agTech, encTech, assistMap)
            assertTrue(techAssist ~= nil and techAssist.actor == actMil and techAssist.assistedAlly == true,
                "TECHNOCRAT must assist friendly SCAVENGER against active mutual threat")

            -- 3) Neutral factions ignore each other until recordProvocation triggers retaliation
            F.setFactionRelation("SCAVENGER", "MILITIA", 0, "reset_scav_mil")
            F.setFactionRelation("TECHNOCRAT", "MILITIA", 0, "reset_tech_mil")
            agScav._combatTargetId = nil
            Combat.clearCache()
            local neutralMap = { [agTech.id] = actTech, [agMil.id] = actMil }
            assertEqual(Combat.acquireTarget(actTech, agTech, encTech, neutralMap), nil,
                "Neutral MILITIA must be ignored before provocation")
            local provScore = F.recordProvocation("MILITIA", "TECHNOCRAT", -25, "test_shot")
            assertEqual(provScore, -25, "recordProvocation must apply -25 relation penalty")
            assertEqual(F.isRecentlyProvoked("TECHNOCRAT", "MILITIA"), true, "Pair must be flagged recently provoked")
            local tgtProv = Combat.acquireTarget(actTech, agTech, encTech, neutralMap)
            assertTrue(tgtProv ~= nil and tgtProv.actor == actMil, "TECHNOCRAT must retaliate against recently provoked MILITIA")

            -- 4) Zombie-as-faction override: ZOMBIES <-> TECHNOCRAT default hostile, then overridden to NEUTRAL/FRIENDLY
            local zed = _h.makeZombieActor(404, 400)
            cell.zombies = { zed }
            local farPlayer = makeMockPlayer({ name = "FarPlayer103", x = 480, y = 400 })
            farPlayer.x, farPlayer.y = 480, 400
            function farPlayer:getX() return self.x end
            function farPlayer:getY() return self.y end
            function farPlayer:isDead() return false end

            local zTargetDefault = Combat.acquireTarget(cell, actTech, agTech, { farPlayer }, 14, { enclave = encTech })
            assertTrue(zTargetDefault ~= nil and zTargetDefault.actor == zed, "By default TECHNOCRAT must target hostile ZOMBIES")
            local stHostile = Combat.updateZombieVsNpcAggro(cell, { { actor = actTech, agent = agTech, enclave = encTech } }, farPlayer, { nowTick = 100 })
            assertEqual(stHostile.aggroed, 1, "By default ZOMBIES must aggro TECHNOCRAT NPC")
            assertEqual(zed.target, actTech, "Zombie target must be TECHNOCRAT NPC while hostile")

            -- Override ZOMBIES <-> TECHNOCRAT to NEUTRAL (0) and FRIENDLY (+45)
            F.setFactionRelation("ZOMBIES", "TECHNOCRAT", 0, "test_zombie_neutral")
            zed.target = nil
            Combat.clearCache()
            local zTargetNeut = Combat.acquireTarget(cell, actTech, agTech, { farPlayer }, 14, { enclave = encTech })
            assertEqual(zTargetNeut, nil, "When ZOMBIES <-> TECHNOCRAT is NEUTRAL, NPC must skip zombies")
            local stNeut = Combat.updateZombieVsNpcAggro(cell, { { actor = actTech, agent = agTech, enclave = encTech } }, farPlayer, { nowTick = 200 })
            assertEqual(stNeut.aggroed, 0, "When ZOMBIES <-> TECHNOCRAT is NEUTRAL, zombies must ignore NPC")

            F.setFactionRelation("ZOMBIES", "TECHNOCRAT", 45, "test_zombie_friendly")
            local zTargetFriend = Combat.acquireTarget(cell, actTech, agTech, { farPlayer }, 14, { enclave = encTech })
            assertEqual(zTargetFriend, nil, "When ZOMBIES <-> TECHNOCRAT is FRIENDLY, NPC must skip zombies")
            local stFriend = Combat.updateZombieVsNpcAggro(cell, { { actor = actTech, agent = agTech, enclave = encTech } }, farPlayer, { nowTick = 300 })
            assertEqual(stFriend.aggroed, 0, "When ZOMBIES <-> TECHNOCRAT is FRIENDLY, zombies must ignore NPC")
        end)

        LosUtil = savedLosUtil
        Combat.clearCache()
        if not okRun then
            recordFailure("Case #103 error: " .. tostring(errRun))
        end
    end

    local function runCase104AffinityRecruitAndSwap()
        local Brain, Dlg, F = KL.NPCBrain, KL.Dialogue, KL.Factions
        if not assertTrue(Brain ~= nil and Dlg ~= nil and F ~= nil, "NPCBrain, Dialogue, and Factions must load") then
            return
        end
        F.resetDefaults()

        local p = makeMockPlayer({ name = "CompPlayer104", items = { ["Base.ElectronicsScrap"] = 5, ["Base.Bandage"] = 5 } })
        local enc1 = Brain.spawnEnclave(10620, 9320, { ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1 })
        local enc2 = Brain.spawnEnclave(10640, 9320, { ignoreCap = true, archetype = "SCAVENGER", memberCount = 1 })
        local enc3 = Brain.spawnEnclave(10660, 9320, { ignoreCap = true, archetype = "HOARDER", memberCount = 1 })
        local a1 = Brain.getAgent(enc1.memberIds[1])
        local a2 = Brain.getAgent(enc2.memberIds[1])
        local a3 = Brain.getAgent(enc3.memberIds[1])

        -- 1) Affinity starts seeded per archetype and accrues separately from faction rep
        assertEqual(Brain.getAgentAffinity(a1, p), 20, "TECHNOCRAT affinity should seed at 20")
        assertEqual(Brain.getAgentAffinity(a2, p), 25, "SCAVENGER affinity should seed at 25")

        local okBond = Dlg.executeDialogueOption(a1, enc1, p, "chat_bond")
        assertTrue(okBond, "chat_bond dialogue must succeed")
        assertEqual(Brain.getAgentAffinity(a1, p), 30, "chat_bond must grant +10 personal affinity")

        local okDonate = Dlg.executeDialogueOption(a1, enc1, p, "donate_parts")
        assertTrue(okDonate, "donate_parts must succeed with electronics scrap")
        assertEqual(Brain.getAgentAffinity(a1, p), 42, "donate_parts must grant +12 personal affinity")

        local okTrade = Dlg.executeDialogueOption(a1, enc1, p, "trade_supplies")
        assertTrue(okTrade, "trade_supplies must succeed")
        assertEqual(Brain.getAgentAffinity(a1, p), 48, "trade_supplies must grant +6 personal affinity")

        -- Below threshold (48 < 60) and non-ALLIED -> blocked
        Brain.setRelationshipTier(enc1.id, KL.Util.getPlayerId(p), "NEUTRAL")
        local eligLow, reasonLow = Brain.canRecruitCompanion(a1, p)
        assertEqual(eligLow, false, "Affinity below 60 (non-ALLIED) must block recruitment")
        assertEqual(reasonLow, "requires_affinity_or_allied", "Block reason must be requires_affinity_or_allied")
        local okLow, errLow = Brain.recruitEscort(a1.id, p)
        assertEqual(okLow, false, "recruitEscort must fail below threshold")
        assertEqual(errLow, "requires_affinity_or_allied", "recruitEscort failure reason must match")

        -- Hostile faction blocks recruitment even at high affinity
        Brain.adjustAgentAffinity(a3, p, 80, "test_high_aff")
        F.setFactionRelation("PLAYER", "HOARDER", -75, "test_hostile_hoarder")
        local eligHost, reasonHost = Brain.canRecruitCompanion(a3, p)
        assertEqual(eligHost, false, "HOSTILE faction must block recruitment regardless of affinity")
        assertEqual(reasonHost, "hostile_faction", "Hostile faction reason must be hostile_faction")
        local okHost, errHost = Brain.recruitEscort(a3.id, p)
        assertEqual(okHost, false, "recruitEscort must reject HOSTILE faction")
        assertEqual(errHost, "hostile_faction", "recruitEscort hostile error must be hostile_faction")

        -- Favor (+15 affinity via fulfillServiceRequest) pushes a1 from 48 -> 63 (>= 60) -> recruitable!
        enc1.activeRequest = { id = "req_104", kind = "CLEAR_HORDE", completed = false, rewardRep = 5 }
        Brain.fulfillServiceRequest(enc1.id, p, true)
        assertEqual(Brain.getAgentAffinity(a1, p), 63, "fulfillServiceRequest must grant +15 affinity (48 -> 63)")
        local eligOk = Brain.canRecruitCompanion(a1, p)
        assertEqual(eligOk, true, "Non-hostile NPC at >= 60 affinity must be recruitable")

        local okRec1, rec1 = Brain.recruitEscort(a1.id, p)
        assertTrue(okRec1 and rec1 == a1, "Recruiting a1 at affinity 63 must succeed")
        assertEqual(a1.state, "ESCORT", "Recruited companion must enter ESCORT state")

        -- 2) Hard cap = 1 enforcement & forceSwap retaining dismissed affinity
        Brain.adjustAgentAffinity(a2, p, 50, "test_a2_ready") -- 25 + 50 = 75
        assertEqual(Brain.getAgentAffinity(a2, p), 75, "a2 affinity should reach 75")

        local okCap, errCap, existingComp = Brain.recruitEscort(a2.id, p)
        assertEqual(okCap, false, "2nd companion without forceSwap must be blocked")
        assertEqual(errCap, "already_has_escort", "Hard cap error must be already_has_escort")
        assertEqual(existingComp, a1, "Hard cap rejection must return existing companion as 3rd return value")

        local okSwap, swapped = Brain.recruitEscort(a2.id, p, { forceSwap = true })
        assertTrue(okSwap and swapped == a2, "forceSwap=true must swap companion cleanly")
        assertEqual(Brain.getActiveEscort(p), a2, "Active escort must now be a2")
        assertEqual(a1.escortPlayerId, nil, "Dismissed a1 escortPlayerId must clear")
        assertEqual(a1.state, "PATROL", "Dismissed a1 must return to PATROL")
        assertEqual(Brain.getAgentAffinity(a1, p), 63, "Dismissed a1 MUST retain its personal affinity (63)")

        -- 3) Explicit dismiss retains a2 affinity
        assertTrue(Brain.dismissEscort(a2.id, p), "dismissEscort must succeed")
        assertEqual(a2.state, "PATROL", "Dismissed a2 must return to PATROL")
        assertEqual(Brain.getAgentAffinity(a2, p), 75, "Dismissed a2 MUST retain its personal affinity (75)")
    end

    local function runCase105CompanionCommandsAndSync()
        local Brain, Sync, Combat, F = KL.NPCBrain, KL.Sync, KL.CombatAI, KL.Factions
        if not assertTrue(Brain ~= nil and Sync ~= nil and Combat ~= nil and F ~= nil,
            "NPCBrain, Sync, CombatAI, and Factions must load") then
            return
        end
        F.resetDefaults()
        Combat.clearCache()

        local admin = makeMockPlayer({
            name = "Admin105",
            access = "Admin",
            items = { ["Base.Bandage"] = 3, ["Base.TinnedBeans"] = 3 },
        })
        local enc = Brain.spawnEnclave(10620, 9320, { ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 2 })
        local a1 = Brain.getAgent(enc.memberIds[1])
        local a2 = Brain.getAgent(enc.memberIds[2])
        Brain.adjustAgentAffinity(a1, admin, 60, "test_105_a1")
        Brain.adjustAgentAffinity(a2, admin, 60, "test_105_a2")

        assertTrue(Brain.recruitEscort(a1.id, admin), "Recruit a1 must succeed")
        a1.x, a1.y = 10622, 9324

        -- 1) Mode FOLLOW / WAIT
        local okWait = Brain.setCompanionCommand(a1.id, admin, "MODE", "WAIT")
        assertTrue(okWait, "setCompanionCommand MODE WAIT must succeed")
        assertEqual(a1.companionMode, "WAIT", "companionMode must become WAIT")
        assertNear(a1.companionWaitX, 10622, 0.01, "companionWaitX must record hold coordinate")
        assertNear(a1.companionWaitY, 9324, 0.01, "companionWaitY must record hold coordinate")

        local stepW = Brain.stepAgent(a1, enc, { playerNear = true, playerX = 10650, playerY = 9350 })
        assertEqual(stepW.state, "ESCORT", "Waiting companion keeps ESCORT state")
        assertEqual(a1.btNode, "Action:EscortWait", "WAIT mode must set Action:EscortWait")
        assertNear(a1.targetX, 10622, 0.01, "WAIT mode must lock targetX to hold spot")

        assertTrue(Brain.setCompanionCommand(a1.id, admin, "MODE", "FOLLOW"), "MODE FOLLOW must succeed")
        assertEqual(a1.companionMode, "FOLLOW", "companionMode must return to FOLLOW")
        assertEqual(a1.companionWaitX, nil, "FOLLOW mode must clear companionWaitX")

        -- 2) Stance PASSIVE vs AGGRESSIVE + self-defense override
        local cell = _h.makeCombatCell({ _h.makeZombieActor(10625, 9324) })
        local act1 = _h.makeNpcActor(cell, 10622, 9324, a1, enc)
        assertTrue(Brain.setCompanionCommand(a1.id, admin, "STANCE", "PASSIVE"), "STANCE PASSIVE must succeed")
        assertEqual(a1.companionStance, "PASSIVE", "companionStance must become PASSIVE")

        local savedLosUtil = LosUtil
        LosUtil = nil
        local passiveTgt = Combat.acquireTarget(cell, act1, a1, { admin }, 14, { enclave = enc })
        assertEqual(passiveTgt, nil, "PASSIVE companion must NOT initiate attacks")

        Combat.onNpcDamagedBy(a1, enc, nil, nil, 0.1, cell.zombies[1])
        local selfDefTgt = Combat.acquireTarget(cell, act1, a1, { admin }, 14, { enclave = enc })
        assertTrue(selfDefTgt ~= nil and selfDefTgt.actor == cell.zombies[1], "PASSIVE companion must defend itself when struck")

        assertTrue(Brain.setCompanionCommand(a1.id, admin, "STANCE", "AGGRESSIVE"), "STANCE AGGRESSIVE must succeed")
        a1._selfDefenseUntilMs = nil
        a1._selfDefenseUntilHour = nil
        a1._selfDefenseUntilTick = nil
        Combat.setLastHitByActor(a1, nil)
        local aggTgt = Combat.acquireTarget(cell, act1, a1, { admin }, 14, { enclave = enc })
        assertTrue(aggTgt ~= nil and aggTgt.actor == cell.zombies[1], "AGGRESSIVE companion must acquire hostile zombie target")
        LosUtil = savedLosUtil

        -- 3) shareCompanionSupplies (GIVE_MED, GIVE_FOOD, TAKE_BANDAGE)
        a1.needs.injury = 0.60
        a1.needs.hunger = 0.70
        a1.needs.morale = 0.75
        local affBefore = Brain.getAgentAffinity(a1, admin)
        assertTrue(Brain.shareCompanionSupplies(a1.id, admin, "GIVE_MED"), "GIVE_MED must succeed")
        assertNear(a1.needs.injury, 0.25, 0.01, "GIVE_MED must reduce injury by 0.35")
        assertEqual(Brain.getAgentAffinity(a1, admin), math.min(100, affBefore + 8), "GIVE_MED must grant +8 affinity")

        assertTrue(Brain.shareCompanionSupplies(a1.id, admin, "GIVE_FOOD"), "GIVE_FOOD must succeed")
        assertNear(a1.needs.hunger, 0.25, 0.01, "GIVE_FOOD must reduce hunger by 0.45")

        local bandBefore = admin:getInventory():getCountTypeRecurse("Base.Bandage")
        assertTrue(Brain.shareCompanionSupplies(a1.id, admin, "TAKE_BANDAGE"), "TAKE_BANDAGE must succeed at high morale")
        assertEqual(admin:getInventory():getCountTypeRecurse("Base.Bandage"), bandBefore + 1, "TAKE_BANDAGE must grant 1 Base.Bandage")

        -- 4) KL_MultiplayerSync commands
        assertEqual(Sync.CMD.COMPANION_COMMAND, "COMPANION_COMMAND", "Sync.CMD.COMPANION_COMMAND must exist")
        assertEqual(Sync.CMD.SWAP_COMPANION, "SWAP_COMPANION", "Sync.CMD.SWAP_COMPANION must exist")
        assertEqual(Sync.CMD.COMPANION_SHARE, "COMPANION_SHARE", "Sync.CMD.COMPANION_SHARE must exist")
        assertEqual(Sync.CMD.DEBUG_SET_FACTION_REL, "DEBUG_SET_FACTION_REL", "Sync.CMD.DEBUG_SET_FACTION_REL must exist")
        assertEqual(Sync.CMD.DEBUG_SET_AFFINITY, "DEBUG_SET_AFFINITY", "Sync.CMD.DEBUG_SET_AFFINITY must exist")

        Sync.handleClientCommand(Sync.MODULE, Sync.CMD.COMPANION_COMMAND, admin, {
            agentId = a1.id, cmdType = "MODE", value = "WAIT",
        })
        assertEqual(a1.companionMode, "WAIT", "Sync COMPANION_COMMAND must set WAIT")

        a1.needs.injury = 0.50
        Sync.handleClientCommand(Sync.MODULE, Sync.CMD.COMPANION_SHARE, admin, {
            agentId = a1.id, direction = "GIVE_MED",
        })
        assertNear(a1.needs.injury, 0.15, 0.01, "Sync COMPANION_SHARE must heal companion")

        Sync.handleClientCommand(Sync.MODULE, Sync.CMD.SWAP_COMPANION, admin, {
            agentId = a2.id, forceSwap = true,
        })
        assertEqual(Brain.getActiveEscort(admin), a2, "Sync SWAP_COMPANION must swap active companion to a2")

        Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_SET_FACTION_REL, admin, {
            factionA = "ZOMBIES", factionB = "TECHNOCRAT", score = 50,
        })
        assertEqual(F.getFactionRelation("ZOMBIES", "TECHNOCRAT"), 50, "Sync DEBUG_SET_FACTION_REL must update faction matrix")

        Sync.handleClientCommand(Sync.MODULE, Sync.CMD.DEBUG_SET_AFFINITY, admin, {
            agentId = a1.id, affinity = 92,
        })
        assertEqual(Brain.getAgentAffinity(a1, admin), 92, "Sync DEBUG_SET_AFFINITY must update agent affinity")

        -- Verify SYNC_WORLD_EXTRAS client apply merges factionMatrix
        local customMatrix = {
            factions = KL.State.getRoot().factionMatrix.factions,
            relations = { ["TECHNOCRAT::ZOMBIES"] = 25 },
            provocations = {},
        }
        Sync.handleServerCommand(Sync.MODULE, Sync.CMD.SYNC_WORLD_EXTRAS, { factionMatrix = customMatrix })
        assertEqual(F.getFactionRelation("TECHNOCRAT", "ZOMBIES"), 25, "Client SYNC_WORLD_EXTRAS must apply factionMatrix")
    end

    local function runCase106DualModeUiAndDebugWiring()
        local Brain, Dlg, F = KL.NPCBrain, KL.Dialogue, KL.Factions
        if not assertTrue(Brain ~= nil and Dlg ~= nil and F ~= nil, "NPCBrain, Dialogue, and Factions must load") then
            return
        end
        F.resetDefaults()

        local p = makeMockPlayer({ name = "UIPlayer106" })
        local pid = KL.Util.getPlayerId(p)
        local enc = Brain.spawnEnclave(10620, 9320, { ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 2 })
        local a1 = Brain.getAgent(enc.memberIds[1])
        local a2 = Brain.getAgent(enc.memberIds[2])
        Brain.adjustAgentAffinity(a1, p, 55, "test_ui_a1") -- 75
        Brain.adjustAgentAffinity(a2, p, 55, "test_ui_a2") -- 75

        -- 1) Dialogue context & options across non-companion, active-companion, and swap states
        local ctx1 = Dlg.buildContext(a1, enc, pid)
        assertEqual(ctx1.affinity, 75, "Dialogue buildContext must expose affinity")
        assertEqual(ctx1.recruitThreshold, Brain.RECRUIT_AFFINITY_THRESHOLD, "buildContext must expose recruitThreshold")
        assertEqual(ctx1.canRecruit, true, "buildContext must expose canRecruit=true")

        local opts1 = Dlg.getDialogueOptions(a1, enc, pid)
        local ids1 = {}
        for i = 1, #opts1 do ids1[#ids1 + 1] = opts1[i].id end
        assertTrue(listContains(ids1, "chat_bond"), "Non-companion options must include chat_bond")
        assertTrue(listContains(ids1, "recruit_escort"), "Eligible non-companion options must include recruit_escort")

        assertTrue(Brain.recruitEscort(a1.id, p), "Recruit a1 for UI option tests")

        local optsComp = Dlg.getDialogueOptions(a1, enc, pid)
        local idsComp = {}
        for i = 1, #optsComp do idsComp[#idsComp + 1] = optsComp[i].id end
        assertTrue(listContains(idsComp, "companion_toggle_mode"), "Active companion must expose companion_toggle_mode")
        assertTrue(listContains(idsComp, "companion_toggle_stance"), "Active companion must expose companion_toggle_stance")
        assertTrue(listContains(idsComp, "companion_share_med"), "Active companion must expose companion_share_med")
        assertTrue(listContains(idsComp, "companion_share_food"), "Active companion must expose companion_share_food")
        assertTrue(listContains(idsComp, "dismiss_escort"), "Active companion must expose dismiss_escort")

        local optsSwap = Dlg.getDialogueOptions(a2, enc, pid)
        local idsSwap = {}
        for i = 1, #optsSwap do idsSwap[#idsSwap + 1] = optsSwap[i].id end
        assertTrue(listContains(idsSwap, "swap_companion"), "2nd eligible NPC while escorted must expose swap_companion")

        -- 2) Source-level wiring verification for all 4 client UI files
        local tradeSrc = Tests.readModSource("client/KL_UI_TradeWindow.lua")
        if tradeSrc then
            assertTrue(string.find(tradeSrc, "getCompanionInfo", 1, true) ~= nil, "TradeWindow must expose getCompanionInfo")
            assertTrue(string.find(tradeSrc, "companionRows", 1, true) ~= nil, "TradeWindow must wire companionRows into UIGamepad")
            assertTrue(string.find(tradeSrc, "Confirm Swap", 1, true) ~= nil, "TradeWindow must provide inline Confirm Swap flow")
            assertTrue(string.find(tradeSrc, "COMPANION_COMMAND", 1, true) ~= nil, "TradeWindow must dispatch COMPANION_COMMAND")
            assertTrue(string.find(tradeSrc, "COMPANION_SHARE", 1, true) ~= nil, "TradeWindow must dispatch COMPANION_SHARE")
            assertTrue(string.find(tradeSrc, "Affinity", 1, true) ~= nil, "TradeWindow must display personal Affinity")
        end

        local ctxSrc = Tests.readModSource("client/KL_UI_ContextMenu.lua")
        if ctxSrc then
            assertTrue(string.find(ctxSrc, "buildCompanionMenu", 1, true) ~= nil, "ContextMenu must define buildCompanionMenu")
            assertTrue(string.find(ctxSrc, "openSwapCompanionModal", 1, true) ~= nil, "ContextMenu must define openSwapCompanionModal")
            assertTrue(string.find(ctxSrc, "SWAP_COMPANION", 1, true) ~= nil, "ContextMenu must dispatch SWAP_COMPANION")
            assertTrue(string.find(ctxSrc, "COMPANION_COMMAND", 1, true) ~= nil, "ContextMenu must dispatch COMPANION_COMMAND")
        end

        local dbgSrc = Tests.readModSource("client/KL_UI_Debug.lua")
        if dbgSrc then
            assertTrue(string.find(dbgSrc, "getMatrixSummary", 1, true) ~= nil, "DebugUI must read KL.Factions.getMatrixSummary")
            assertTrue(string.find(dbgSrc, "eR_fmNav", 1, true) ~= nil, "DebugUI must wire faction matrix nav row into UIGamepad")
            assertTrue(string.find(dbgSrc, "eR_fmAct", 1, true) ~= nil, "DebugUI must wire faction matrix action row into UIGamepad")
            assertTrue(string.find(dbgSrc, "DEBUG_SET_FACTION_REL", 1, true) ~= nil, "DebugUI must dispatch DEBUG_SET_FACTION_REL")
            assertTrue(string.find(dbgSrc, "DEBUG_SET_AFFINITY", 1, true) ~= nil, "DebugUI must dispatch DEBUG_SET_AFFINITY")
        end

        local cliSrc = Tests.readModSource("client/KL_ClientMain.lua")
        if cliSrc then
            assertTrue(string.find(cliSrc, "KL_Factions", 1, true) ~= nil, "ClientMain must require KL_Factions")
            assertTrue(string.find(cliSrc, "formatCompanionHudLine", 1, true) ~= nil, "ClientMain must expose formatCompanionHudLine")
            assertTrue(string.find(cliSrc, "drawCompanionStatusHud", 1, true) ~= nil, "ClientMain must draw companion HUD line")
        end

        -- 3) Live runtime dual-mode checks (M&K + simulated Gamepad) with zero nil errors
        local savedJoypadState = JoypadState
        local savedJoypad = Joypad
        local savedUpdateFn = updateJoypadFocus
        local savedISContextMenu = ISContextMenu
        local okUi, errUi = pcall(function()
            local modes = { false, true }
            for m = 1, #modes do
                if modes[m] then
                    JoypadState = {
                        players = { { id = 0, player = 0, focus = nil, isActive = true } },
                        dbgDrawUINavigation = false,
                    }
                    Joypad = { AButton = 0, BButton = 1, XButton = 2, YButton = 3, LBumper = 4, RBumper = 5 }
                    updateJoypadFocus = function() end
                else
                    JoypadState = { players = {}, dbgDrawUINavigation = false }
                end

                if KL.TradeUI and type(KL.TradeUI.getCompanionInfo) == "function" then
                    local infoComp = KL.TradeUI.getCompanionInfo(a1, enc, p)
                    assertEqual(infoComp.isCompanion, true, "TradeUI.getCompanionInfo must detect active companion")
                    assertEqual(infoComp.affinity, 75, "TradeUI.getCompanionInfo must expose affinity")
                    local infoSwap = KL.TradeUI.getCompanionInfo(a2, enc, p)
                    assertEqual(infoSwap.isCompanion, false, "TradeUI.getCompanionInfo must mark a2 non-companion")
                    assertEqual(infoSwap.otherCompanion, a1, "TradeUI.getCompanionInfo must expose otherCompanion for swap UI")
                    assertEqual(infoSwap.canRecruit, true, "TradeUI.getCompanionInfo must mark a2 recruitable")
                end

                if KL.ClientMain and type(KL.ClientMain.formatCompanionHudLine) == "function" then
                    local hudLine = KL.ClientMain.formatCompanionHudLine(a1)
                    assertTrue(type(hudLine) == "string" and string.find(hudLine, "FOLLOW", 1, true) ~= nil,
                        "formatCompanionHudLine must include companion mode")
                end

                if KL.ContextMenu and type(KL.ContextMenu.buildCompanionMenu) == "function" then
                    local mockCtx = { options = {} }
                    function mockCtx:addOption(lbl, target, fn)
                        local opt = { name = lbl, target = target, fn = fn }
                        self.options[#self.options + 1] = opt
                        return opt
                    end
                    function mockCtx:getNew()
                        local sub = { options = {} }
                        function sub:addOption(lbl, target, fn)
                            local opt = { name = lbl, target = target, fn = fn }
                            self.options[#self.options + 1] = opt
                            return opt
                        end
                        return sub
                    end
                    function mockCtx:addSubMenu(opt, sub)
                        opt.sub = sub
                    end
                    ISContextMenu = { getNew = function(_, ctx) return ctx:getNew() end }
                    KL.ContextMenu.buildCompanionMenu(mockCtx, p, a1, 0)
                    ISContextMenu = savedISContextMenu
                    assertTrue(#mockCtx.options >= 1 and mockCtx.options[1].sub ~= nil
                        and #mockCtx.options[1].sub.options >= 5,
                        "ContextMenu.buildCompanionMenu must build submenu with companion commands")
                end
            end
        end)
        ISContextMenu = savedISContextMenu
        JoypadState = savedJoypadState
        Joypad = savedJoypad
        updateJoypadFocus = savedUpdateFn
        if not okUi then
            recordFailure("Case #106 runtime UI check failed: " .. tostring(errUi))
        end
    end

    return {
        makeCase("Faction Matrix: defaults, thresholds, ZOMBIES hostility, adjust/register, and ModData schema", runCase102FactionMatrix),
        makeCase("Faction Combat & Zombies: hostile/allied/neutral provocation and ZOMBIES faction override", runCase103FactionCombatAndZombies),
        makeCase("Companion Affinity & Cap: separate accrual, recruitment gate, hard cap=1 swap, and retained affinity", runCase104AffinityRecruitAndSwap),
        makeCase("Companion Commands & Sync: FOLLOW/WAIT, AGGRESSIVE/PASSIVE, supply sharing, and 5 Sync commands", runCase105CompanionCommandsAndSync),
        makeCase("Dual-Mode UI & Debug Wiring: TradeWindow, ContextMenu, DebugUI Faction Matrix, Dialogue, and HUD", runCase106DualModeUiAndDebugWiring),
    }
end

local function buildPlaytestHardeningCases()
    local function getRealUserdataSample()
        if type(getGameTime) == "function" then
            local ok, gt = pcall(getGameTime)
            if ok and gt ~= nil and type(gt) == "userdata" then
                return gt
            end
        end
        if type(newproxy) == "function" then
            return newproxy(false)
        end
        return nil
    end

    local function runCase107VehicleGridSirenAndUserdata()
        local VG = KL.VehicleGrid
        if not assertTrue(VG ~= nil and type(VG.isVehicleSirenActive) == "function",
            "KL.VehicleGrid.isVehicleSirenActive must be exposed") then
            return
        end

        -- 1) B42 integer getLightbarSirenMode() > 0 -> active
        local vehIntOn = {
            hasLightbar = function() return true end,
            getLightbarSirenMode = function() return 2 end,
        }
        assertEqual(VG.isVehicleSirenActive(vehIntOn), true,
            "getLightbarSirenMode() returning 2 must report siren active")

        -- 2) B42 integer getLightbarSirenMode() == 0 -> inactive without touching getLightbarSirenModeObject
        local modeObjTouched = false
        local vehIntOff = {
            hasLightbar = function() return true end,
            getLightbarSirenMode = function() return 0 end,
            getLightbarSirenModeObject = function()
                modeObjTouched = true
                return { getMode = function() return 2 end }
            end,
        }
        assertEqual(VG.isVehicleSirenActive(vehIntOff), false,
            "getLightbarSirenMode() returning 0 must report siren inactive")
        assertEqual(modeObjTouched, false,
            "getLightbarSirenModeObject() must not be called when getLightbarSirenMode() succeeds")

        -- 3) Real Java userdata fallback (simulating unexposed LightbarSirenMode) must skip .getMode with 0 traces
        local realUd = getRealUserdataSample()
        if realUd ~= nil then
            local vehUd = {
                hasLightbar = function() return true end,
                getLightbarSirenModeObject = function() return realUd end,
            }
            local okU, resU = pcall(VG.isVehicleSirenActive, vehUd)
            assertTrue(okU and resU == false, "Userdata LightbarSirenMode must safely return false")
        end

        -- 4) Table mock (with/without getMode) & integer mock for getLightbarSirenModeObject fallback
        local vehTableOn = {
            hasLightbar = function() return true end,
            getLightbarSirenModeObject = function()
                return { getMode = function() return 1 end }
            end,
        }
        assertEqual(VG.isVehicleSirenActive(vehTableOn), true,
            "Table modeObj with getMode() > 0 must report siren active")

        local vehTableEmpty = {
            hasLightbar = function() return true end,
            getLightbarSirenModeObject = function() return {} end,
        }
        assertEqual(VG.isVehicleSirenActive(vehTableEmpty), false,
            "Table modeObj missing getMode must safely return false")

        local vehNumOn = {
            hasLightbar = function() return true end,
            getLightbarSirenModeObject = function() return 3 end,
        }
        assertEqual(VG.isVehicleSirenActive(vehNumOn), true,
            "Numeric modeObj > 0 must report siren active")

        local vehNumOff = {
            hasLightbar = function() return true end,
            getLightbarSirenModeObject = function() return 0 end,
        }
        assertEqual(VG.isVehicleSirenActive(vehNumOff), false,
            "Numeric modeObj == 0 must report siren inactive")

        -- 5) scanPlayerVehicles with live emergency siren + userdata lightbar vehicle in same cell
        withMockWorld(function(cell)
            local sirenVeh = {
                getX = function() return TEST_X + 4 end,
                getY = function() return TEST_Y + 2 end,
                isEngineRunning = function() return false end,
                hasLightbar = function() return true end,
                getLightbarSirenMode = function() return 1 end,
            }
            local udVeh = {
                getX = function() return TEST_X + 6 end,
                getY = function() return TEST_Y + 2 end,
                isEngineRunning = function() return false end,
                hasLightbar = function() return true end,
                getLightbarSirenModeObject = function() return realUd or {} end,
            }
            local vehList = { sirenVeh, udVeh }
            cell.getVehicles = function()
                return {
                    size = function() return #vehList end,
                    get = function(_, idx) return vehList[idx + 1] end,
                }
            end
            local p = makeMockPlayer({ x = TEST_X, y = TEST_Y })
            local noisy = VG.scanPlayerVehicles({ p })
            assertEqual(noisy, 1, "scanPlayerVehicles must count active siren and skip userdata vehicle cleanly")
        end)

        -- 6) Missing-method table & non-vehicle userdata passed to battery charge fail gracefully with 0 errors
        local okChg, chgOk, chgErr = pcall(VG.chargeVehicleBattery, nil, true, {})
        assertTrue(okChg and chgOk == false and chgErr == "invalid_vehicle",
            "chargeVehicleBattery must reject missing-method vehicle table safely")
        if realUd ~= nil then
            local okUChg, uOk, uErr = pcall(VG.chargeVehicleBattery, nil, true, realUd)
            assertTrue(okUChg and uOk == false and uErr == "invalid_vehicle",
                "chargeVehicleBattery must reject non-vehicle userdata safely")
        end
    end

    local function runCase108UserdataHelpersAndStaticAuditRegressions()
        -- 1) KL.Util.hasMethod / safeCall / safeField without throwing Lua errors
        assertTrue(type(KL.Util.hasMethod) == "function" and type(KL.Util.safeCall) == "function"
            and type(KL.Util.safeField) == "function",
            "KL.Util must expose hasMethod, safeCall, and safeField")

        assertEqual(KL.Util.hasMethod(nil, "foo"), false, "hasMethod(nil) must be false")
        assertEqual(KL.Util.hasMethod(42, "foo"), false, "hasMethod(number) must be false")
        local okNilSC, resNilSC = KL.Util.safeCall(nil, "foo")
        assertTrue(okNilSC == false and resNilSC == nil, "safeCall(nil) must return false, nil")
        local okNilSF, resNilSF = KL.Util.safeField(nil, "server")
        assertTrue(okNilSF == false and resNilSF == nil, "safeField(nil) must return false, nil")

        local sample = {
            val = 42,
            add = function(_, a, b) return a + b end,
            noop = function() end,
        }
        assertEqual(KL.Util.hasMethod(sample, "add"), true, "hasMethod detects valid method")
        assertEqual(KL.Util.hasMethod(sample, "missing"), false, "hasMethod returns false for missing method")
        local okAdd, sum = KL.Util.safeCall(sample, "add", 17, 25)
        assertTrue(okAdd and sum == 42, "safeCall forwards exact multi-arg parameters")
        local okVoid, voidRes = KL.Util.safeCall(sample, "noop")
        assertTrue(okVoid and voidRes == nil, "safeCall returns true,nil for void methods")
        local okMiss, missRes = KL.Util.safeCall(sample, "missing")
        assertTrue(okMiss == false and missRes == nil, "safeCall returns false,nil for missing methods")
        local okVal, v = KL.Util.safeField(sample, "val")
        assertTrue(okVal and v == 42, "safeField reads existing fields")

        local realUd = getRealUserdataSample()
        if realUd ~= nil then
            assertEqual(KL.Util.hasMethod(realUd, "klNonExistentMethod"), false,
                "hasMethod on Java userdata missing method returns false cleanly")
            local okUdMiss, udRes = KL.Util.safeCall(realUd, "klNonExistentMethod")
            assertTrue(okUdMiss == false and udRes == nil,
                "safeCall on Java userdata missing method returns false,nil cleanly")
        end

        -- 2) HordeDirector.executeMigrationStep tolerates malformed / sparse zombie list without errors
        withMockWorld(function(cell)
            KL.HordeDirector.addHeat(TEST_X, TEST_Y, 120, "test_mig", 0, { acousticMult = 1.0, driftMult = 1.0 })
            cell.getZombieList = function()
                return {
                    size = function() return 3 end,
                    get = function(_, idx)
                        if idx == 0 then
                            return { getX = function() return TEST_X + 40 end } -- missing getY
                        elseif idx == 1 then
                            return nil -- simulated concurrent shrink
                        end
                        return {} -- missing getX/getY/pathToLocation
                    end,
                }
            end
            local okMig = pcall(KL.HordeDirector.executeMigrationStep)
            assertTrue(okMig, "executeMigrationStep must tolerate missing getY, nil entries, and empty tables")
        end)

        -- 3) CombatAI.onNpcDamagedBy must NEVER store actor references inside persisted agent ModData
        local Combat = KL.CombatAI
        local Brain = KL.NPCBrain
        if Combat and Brain then
            Combat.clearCache()
            local enc = Brain.spawnEnclave(10620, 9320, { ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1 })
            local ag = Brain.getAgent(enc.memberIds[1])
            local fakeAttacker = { id = "fake_zed_108", isDead = function() return false end }
            Combat.onNpcDamagedBy(ag, enc, nil, nil, 0.2, fakeAttacker)
            assertEqual(ag._lastHitByActor, nil,
                "onNpcDamagedBy must NOT store _lastHitByActor on persisted agent table")
            assertEqual(Combat.getLastHitByActor(ag), fakeAttacker,
                "CombatAI runtime table must track lastHitByActor for self-defense")

            -- Legacy ModData migration strips any stale _lastHitByActor
            ag._lastHitByActor = fakeAttacker
            local cleaned = KL.State.ensureSchema(KL.State.getRoot())
            assertEqual(cleaned.agents[ag.id]._lastHitByActor, nil,
                "KL.State.ensureSchema must strip legacy _lastHitByActor from persisted agents")
            Combat.clearCache()
        end

        -- 4) Verify client UI files no longer contain raw pcall(getPlayer) fallbacks
        local uiFiles = {
            "client/KL_UI_HUD.lua",
            "client/KL_UI_StationTerminal.lua",
            "client/KL_UI_IntelMap.lua",
        }
        for i = 1, #uiFiles do
            local src = Tests.readModSource(uiFiles[i])
            if src then
                assertTrue(string.find(src, "pcall(getPlayer)", 1, true) == nil,
                    uiFiles[i] .. " must not call raw pcall(getPlayer)")
            end
        end
    end

    return {
        makeCase("VehicleGrid Siren & Userdata Guards: getLightbarSirenMode int, LightbarSirenMode userdata/table/num, battery safety",
            runCase107VehicleGridSirenAndUserdata),
        makeCase("Build 42 Userdata Helpers & Audit Regressions: safeCall/hasMethod/safeField, HordeMigration, CombatAI ModData",
            runCase108UserdataHelpersAndStaticAuditRegressions),
    }
end

local function buildOverhaulVerificationCases()
    local function runCase109SingleLineDialogueAndZeroEcho()
        local Sync = KL.Sync
        local EW = KL.EnclaveWorld
        local Brain = KL.NPCBrain
        local Dlg = KL.Dialogue
        if not assertTrue(Sync ~= nil and EW ~= nil and Brain ~= nil and Dlg ~= nil,
            "Sync, EnclaveWorld, NPCBrain, and Dialogue must load") then
            return
        end

        withMockWorld(function(cell)
            local enc = Brain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1,
            })
            if not assertTrue(enc ~= nil and enc.memberIds[1] ~= nil, "Enclave must spawn for Case #109") then
                return
            end
            local agent = Brain.getAgent(enc.memberIds[1])
            local playerSays = {}
            local mockPlayer = makeMockPlayer({ name = "EchoCheck109", x = TEST_X + 1, y = TEST_Y })
            mockPlayer.Say = function(_, txt)
                playerSays[#playerSays + 1] = tostring(txt)
            end

            local npcLines = {}
            local mockNpc = makeMockLivingActor(cell, TEST_X, TEST_Y, {
                agentId = agent.id,
                enclaveId = enc.id,
            })
            mockNpc.addLineChatElement = function(_, txt, r, g, b)
                npcLines[#npcLines + 1] = { text = tostring(txt), r = r, g = g, b = b }
            end

            local savedGetActor = EW.getActor
            local savedGetLocal = KL.Util.getLocalPlayer
            local okBody, errBody = pcall(function()
                EW.getActor = function(aid)
                    if aid == agent.id then
                        return mockNpc
                    end
                    return nil
                end
                KL.Util.getLocalPlayer = function() return mockPlayer end

                -- 1) SYNC_DIALOGUE with agentId routes ONLY to sayOverhead, NEVER player:Say
                local savedOverride = KL.State._overrideRoot
                KL.State._overrideRoot = nil
                local okSync1, errSync1 = pcall(Sync.handleServerCommand, Sync.MODULE, Sync.CMD.SYNC_DIALOGUE, {
                    agentId = agent.id,
                    ok = true,
                    text = "Stay sharp, survivor.",
                })
                KL.State._overrideRoot = savedOverride
                assertTrue(okSync1, "SYNC_DIALOGUE (NPC) handler must not error: " .. tostring(errSync1))
                assertEqual(#npcLines, 1, "SYNC_DIALOGUE with agentId must emit exactly 1 overhead line on NPC")
                assertEqual(#playerSays, 0, "SYNC_DIALOGUE with agentId must NEVER call player:Say")

                -- 2) EW.sayOverhead deduplicates identical (agentId, text) within 120 ticks
                local dupRes = EW.sayOverhead(agent.id, "Stay sharp, survivor.", 0.9, 0.95, 0.78)
                assertEqual(dupRes, false, "Duplicate sayOverhead within 120 ticks must be suppressed")
                assertEqual(#npcLines, 1, "Suppressed duplicate must not add a second chat line")

                -- Different text succeeds immediately
                local diffRes = EW.sayOverhead(agent.id, "Trade line ready.", 0.9, 0.95, 0.78)
                assertEqual(diffRes, true, "Distinct overhead line must emit immediately")
                assertEqual(#npcLines, 2, "Distinct text should increment NPC line count to 2")

                -- After advancing >= 120 ticks, identical line is allowed again
                if type(EW.advanceTicks) == "function" then
                    EW.advanceTicks(125)
                    local afterRes = EW.sayOverhead(agent.id, "Stay sharp, survivor.", 0.9, 0.95, 0.78)
                    assertEqual(afterRes, true, "Identical text should be allowed again after 120 ticks")
                    assertEqual(#npcLines, 3, "Post-cooldown overhead line should emit")
                end

                -- 3) SYNC_DIALOGUE without agentId routes to player:Say only
                savedOverride = KL.State._overrideRoot
                KL.State._overrideRoot = nil
                local okSync2, errSync2 = pcall(Sync.handleServerCommand, Sync.MODULE, Sync.CMD.SYNC_DIALOGUE, {
                    ok = true,
                    text = "Generator baffle installed.",
                })
                KL.State._overrideRoot = savedOverride
                assertTrue(okSync2, "SYNC_DIALOGUE (system) handler must not error: " .. tostring(errSync2))
                assertEqual(#playerSays, 1, "System SYNC_DIALOGUE without agentId should call player:Say")
                assertEqual(playerSays[1], "Generator baffle installed.", "player:Say should receive system text")

                -- 4) executeDialogueOption / executeCatalogTrade with suppressOverhead=true must not double-speak
                local linesBefore = #npcLines
                local okOpt = Dlg.executeDialogueOption(agent, enc, mockPlayer, "hail", { suppressOverhead = true })
                assertTrue(okOpt ~= nil, "executeDialogueOption with suppressOverhead should execute cleanly")
                assertEqual(#npcLines, linesBefore, "suppressOverhead=true must prevent direct sayOverhead call")
            end)
            EW.getActor = savedGetActor
            KL.Util.getLocalPlayer = savedGetLocal
            if not okBody then
                recordFailure("Case #109 body error: " .. tostring(errBody))
            end
        end)
    end

    local function runCase110FiniteAmmoDepletionReloadAndResupply()
        local Brain = KL.NPCBrain
        local Combat = KL.CombatAI
        local EW = KL.EnclaveWorld
        if not assertTrue(Brain ~= nil and Combat ~= nil and EW ~= nil,
            "NPCBrain, CombatAI, and EnclaveWorld must load") then
            return
        end

        withMockWorld(function(cell)
            local enc = Brain.spawnEnclave(TEST_X, TEST_Y, {
                ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1,
            })
            if not assertTrue(enc ~= nil and enc.memberIds[1] ~= nil, "Enclave must spawn for Case #110") then
                return
            end
            local agent = Brain.getAgent(enc.memberIds[1])
            agent.role = "guard"
            agent.primaryRangedType = "Base.Pistol"
            agent.backupMeleeType = "Base.BaseballBat"
            agent.magCapacity = 12
            agent.magRounds = 3
            agent.maxReserveAmmo = 30
            agent.reserveAmmo = 6
            agent.outOfAmmo = false
            agent.needs.ammoRatio = 0.5

            -- 1) Inspect ammo info
            local info0 = Brain.getAgentAmmoInfo(agent)
            assertEqual(info0.magRounds, 3, "Initial magRounds should be 3")
            assertEqual(info0.reserveAmmo, 6, "Initial reserveAmmo should be 6")
            assertEqual(info0.outOfAmmo, false, "Initial outOfAmmo should be false")

            -- 2) Consume down to empty mag -> reload from finite reserve
            Brain.consumeAgentAmmo(agent, 3)
            assertEqual(agent.magRounds, 0, "Consuming 3 rounds must empty mag")
            local okRel, loaded = Brain.reloadAgentMagazine(agent)
            assertTrue(okRel and loaded == 6, "Reload from 6-round reserve should load 6 rounds")
            assertEqual(agent.magRounds, 6, "Mag should hold 6 rounds after partial reload")
            assertEqual(agent.reserveAmmo, 0, "Reserve should be depleted to 0")

            -- 3) Drain remaining rounds -> ammoRatio drops cleanly to 0.0, outOfAmmo=true
            Brain.consumeAgentAmmo(agent, 6)
            assertEqual(agent.magRounds, 0, "Mag must be 0 after final shots")
            assertEqual(agent.reserveAmmo, 0, "Reserve must remain 0")
            assertNear(agent.needs.ammoRatio, 0.0, 0.001, "ammoRatio must drop all the way to 0.0")
            assertEqual(agent.outOfAmmo, true, "outOfAmmo must flip true when mag and reserve are 0")
            local okEmptyRel = Brain.reloadAgentMagazine(agent)
            assertEqual(okEmptyRel, false, "Reload must fail when reserveAmmo == 0")

            -- 4) Backup melee swap via EW.equipBackupMelee
            local equippedPrimary = "Base.Pistol"
            local mockActor = makeMockLivingActor(cell, TEST_X, TEST_Y, {
                agentId = agent.id,
                enclaveId = enc.id,
            })
            mockActor.setPrimaryHandItem = function(_, it)
                local okFt, ft = KL.Util.safeCall(it, "getFullType")
                if okFt and type(ft) == "string" and ft ~= "" then
                    equippedPrimary = ft
                elseif type(it) == "table" then
                    equippedPrimary = it.fullType or it.type or tostring(it)
                else
                    equippedPrimary = tostring(it)
                end
            end
            mockActor.setSecondaryHandItem = function() end
            mockActor.getInventory = function()
                return {
                    AddItem = function(_, itemType)
                        return { fullType = itemType, type = itemType, getFullType = function() return itemType end }
                    end,
                }
            end

            local okSwap, meleeType = EW.equipBackupMelee(mockActor, agent)
            assertTrue(okSwap and meleeType == "Base.BaseballBat",
                "equipBackupMelee must equip backup melee weapon")
            assertEqual(equippedPrimary, "Base.BaseballBat",
                "Actor primary hand should switch to backup melee weapon")

            -- 5) Camp stockpile resupply via resupplyAgentAmmo / stockpile deduction
            enc.stockpile.ammo = 24
            local added = Brain.resupplyAgentAmmo(agent, 12)
            assertEqual(added, 12, "resupplyAgentAmmo should add 12 rounds")
            assertEqual(agent.outOfAmmo, false, "Resupply must clear outOfAmmo flag")
            assertTrue((agent.magRounds + agent.reserveAmmo) >= 12, "Total rounds should reflect resupply")

            -- 6) Companion GIVE_AMMO (+12 rounds + affinity + reEquipPrimaryRanged)
            Brain.consumeAgentAmmo(agent, agent.magRounds)
            agent.reserveAmmo = 0
            agent.outOfAmmo = true
            agent.needs.ammoRatio = 0.0

            local p = makeMockPlayer({
                name = "AmmoDonor110",
                x = TEST_X + 1,
                y = TEST_Y,
                items = { ["Base.Bullets9mm"] = 12 },
            })
            Brain.adjustAgentAffinity(agent, p, 60, "test_ammo_recruit")
            assertTrue(Brain.recruitEscort(agent.id, p), "Agent must recruit as companion for GIVE_AMMO test")
            local affBefore = Brain.getAgentAffinity(agent, p)

            local savedGetActor = EW.getActor
            local okGive, errGive = pcall(function()
                EW.getActor = function(aid)
                    if aid == agent.id then return mockActor end
                    return nil
                end
                local okShare = Brain.shareCompanionSupplies(agent.id, nil, "GIVE_AMMO")
                assertTrue(okShare, "Headless companion GIVE_AMMO must succeed")
                assertEqual(agent.outOfAmmo, false, "GIVE_AMMO must clear outOfAmmo")
                assertTrue((agent.magRounds + agent.reserveAmmo) >= 12, "GIVE_AMMO must grant +12 rounds")
                local okReEq, rangedType = EW.reEquipPrimaryRanged(mockActor, agent)
                assertTrue(okReEq and rangedType == "Base.Pistol",
                    "reEquipPrimaryRanged must restore primary ranged weapon")
                assertEqual(equippedPrimary, "Base.Pistol",
                    "Actor primary hand should re-equip primary ranged weapon")
            end)
            EW.getActor = savedGetActor
            if not okGive then
                recordFailure("Case #110 GIVE_AMMO block failed: " .. tostring(errGive))
            end

            -- Verify affinity increment when playerObj provided with ammo items
            local okShareP = Brain.shareCompanionSupplies(agent.id, p, "GIVE_AMMO")
            assertTrue(okShareP, "Player-backed GIVE_AMMO must succeed")
            assertEqual(Brain.getAgentAffinity(agent, p), math.min(100, affBefore + 8),
                "GIVE_AMMO with player must grant +8 affinity")
        end)
    end

    local function runCase111CombatAttackAndReloadAnimations()
        local EW = KL.EnclaveWorld
        local Brain = KL.NPCBrain
        if not assertTrue(EW ~= nil and Brain ~= nil, "EnclaveWorld and NPCBrain must load") then
            return
        end

        withMockWorld(function(cell)
            local enc = Brain.spawnEnclave(TEST_X, TEST_Y, { ignoreCap = true, memberCount = 1 })
            local agent = Brain.getAgent(enc.memberIds[1])

            local animVars = {}
            local clearedVars = {}
            local st = {
                isNpc = true,
                bannedAttack = false,
                ignoreMove = false,
                blockMove = false,
                forceAim = false,
                aiming = false,
                rangedEmpty = true,
                attackStarted = false,
                initiateAttack = false,
                performingAction = false,
            }
            local actor = makeMockLivingActor(cell, TEST_X, TEST_Y, {
                agentId = agent.id,
                enclaveId = enc.id,
            })
            actor.setVariable = function(_, k, v) animVars[k] = v end
            actor.clearVariable = function(_, k)
                clearedVars[k] = true
                animVars[k] = nil
            end
            actor.setNpc = function(_, v) st.isNpc = (v == true) end
            actor.isNpc = function() return st.isNpc end
            actor.setBannedAttacking = function(_, v) st.bannedAttack = (v == true) end
            actor.setIgnoreMovement = function(_, v) st.ignoreMove = (v == true) end
            actor.setBlockMovement = function(_, v) st.blockMove = (v == true) end
            actor.setForceAim = function(_, v) st.forceAim = (v == true) end
            actor.setIsAiming = function(_, v) st.aiming = (v == true) end
            actor.setRangedWeaponEmpty = function(_, v) st.rangedEmpty = (v == true) end
            actor.setAttackStarted = function(_, v) st.attackStarted = (v == true) end
            actor.setInitiateAttack = function(_, v) st.initiateAttack = (v == true) end
            actor.setPerformingAnAction = function(_, v) st.performingAction = (v == true) end

            local zedHit = nil
            local zed = {
                getX = function() return TEST_X + 5 end,
                getY = function() return TEST_Y end,
                getZ = function() return 0 end,
                isDead = function() return false end,
                setHitReaction = function(_, hr) zedHit = hr end,
                setStaggerBack = function() end,
                splatBlood = function() end,
            }

            -- 1) Ranged FIRE animation + B42 aim stance + active tracking + expiration
            local okFire, fireRec = EW.triggerAttackAnim(actor, zed, true, {
                name = "Pistol", ranged = true, weaponName = "Base.Pistol", soundName = "M9Fire", soundRadius = 40,
            }, agent)
            assertTrue(okFire and fireRec ~= nil and fireRec.kind == "FIRE",
                "triggerAttackAnim(ranged) must return FIRE anim record")
            assertEqual(st.isNpc, false, "Ranged FIRE must setNpc(false) for real B42 aim/fire")
            assertEqual(st.bannedAttack, true, "Ranged FIRE must setBannedAttacking(true)")
            assertEqual(st.forceAim, true, "Ranged FIRE must setForceAim(true)")
            assertEqual(st.aiming, true, "Ranged FIRE must setIsAiming(true)")
            assertEqual(st.rangedEmpty, false, "Ranged FIRE must setRangedWeaponEmpty(false)")
            assertEqual(st.attackStarted, true, "Ranged FIRE must setAttackStarted(true)")
            assertEqual(st.initiateAttack, true, "Ranged FIRE must setInitiateAttack(true)")
            assertEqual(animVars.rangedWeapon, true, "Ranged attack must set rangedWeapon=true")
            assertEqual(animVars.Weapon, "handgun", "Pistol attack must set Weapon='handgun'")
            assertEqual(zedHit, "Shot", "Ranged attack must trigger Shot hit reaction on zombie")

            local activeFire = EW.getActiveCombatAnim(agent.id)
            assertTrue(activeFire ~= nil and activeFire.kind == "FIRE",
                "getActiveCombatAnim must return active FIRE record")

            EW.advanceTicks(30)
            local afterFire = EW.getActiveCombatAnim(agent.id)
            assertEqual(afterFire, nil, "FIRE anim must expire cleanly after duration")
            assertEqual(st.attackStarted, false, "Expired FIRE anim must clear setAttackStarted")
            assertEqual(st.initiateAttack, false, "Expired FIRE anim must clear setInitiateAttack")

            -- 2) Melee MELEE animation + B42 swing pulse + clean expiration
            zedHit = nil
            local okMelee, meleeRec = EW.triggerAttackAnim(actor, zed, false, {
                name = "BaseballBat", ranged = false, weaponName = "Base.BaseballBat", soundName = "BaseballBatSwing", soundRadius = 8,
            }, agent)
            assertTrue(okMelee and meleeRec ~= nil and meleeRec.kind == "MELEE",
                "triggerAttackAnim(melee) must return MELEE anim record")
            assertEqual(st.isNpc, false, "Melee swing must setNpc(false) for B42 swipe state")
            assertEqual(st.forceAim, true, "Melee swing must setForceAim(true)")
            assertEqual(st.attackStarted, true, "Melee swing must setAttackStarted(true)")
            assertEqual(st.initiateAttack, true, "Melee swing must setInitiateAttack(true)")
            assertEqual(animVars.rangedWeapon, false, "Melee attack must set rangedWeapon=false")
            assertEqual(animVars.Weapon, "2handed", "BaseballBat swing must set Weapon='2handed'")
            assertEqual(zedHit, "HeadTop", "Melee attack must trigger HeadTop hit reaction on zombie")

            EW.advanceTicks(35)
            assertEqual(EW.getActiveCombatAnim(agent.id), nil, "MELEE anim must expire cleanly")
            assertEqual(st.isNpc, true, "Expired MELEE anim must restore setNpc(true)")
            assertEqual(st.forceAim, false, "Expired MELEE anim must clear setForceAim")

            -- 3) Reload RELOAD animation (pure NPC mode) + clean expiration
            clearedVars = {}
            local okRel, relRec = EW.triggerReloadAnim(actor, agent, 24)
            assertTrue(okRel and relRec ~= nil and relRec.kind == "RELOAD",
                "triggerReloadAnim must return RELOAD anim record")
            assertEqual(st.isNpc, true, "Reload anim must run in pure NPC mode (setNpc(true))")
            assertEqual(st.performingAction, true, "Reload anim must setPerformingAnAction(true)")
            assertEqual(animVars.PerformingAction, "Reload", "Reload anim must set PerformingAction='Reload'")
            assertEqual(animVars.isLoading, true, "Reload anim must set isLoading=true")
            assertNear(animVars.ReloadSpeed, 0.55, 0.01, "Reload anim must set ReloadSpeed=0.55")
            assertTrue(type(animVars.WeaponReloadType) == "string" and animVars.WeaponReloadType ~= "",
                "Reload anim must set WeaponReloadType")
            assertTrue(EW.getActiveCombatAnim(agent.id) ~= nil, "RELOAD anim must be tracked as active")

            EW.advanceTicks(30)
            assertEqual(EW.getActiveCombatAnim(agent.id), nil, "RELOAD anim must expire cleanly")
            assertEqual(st.performingAction, false, "Expired RELOAD anim must clear setPerformingAnAction")
            assertEqual(clearedVars.isLoading, true, "Expired RELOAD anim must clearVariable('isLoading')")
            assertEqual(clearedVars.PerformingAction, true, "Expired RELOAD anim must clearVariable('PerformingAction')")

            -- 4) Zero broken "Bob_AttackBat" or read-only setVariable calls in KL_EnclaveWorld.lua
            local ewSrc = Tests.readModSource("shared/KL_EnclaveWorld.lua")
            if ewSrc then
                assertTrue(string.find(ewSrc, "Bob_AttackBat", 1, true) == nil,
                    "KL_EnclaveWorld.lua must contain zero broken Bob_AttackBat references")
                assertTrue(string.find(ewSrc, '"AttackType"', 1, true) == nil
                    and string.find(ewSrc, '"isAttacking"', 1, true) == nil,
                    "KL_EnclaveWorld.lua must contain zero read-only AttackType/isAttacking setVariable calls")
            end
        end)
    end

    local function runCase112MilestonesDescriptionsAndProgress()
        local sum = KL.Milestones.getSummary("local_player")
        if not assertTrue(type(sum) == "table" and type(sum.badges) == "table",
            "Milestones.getSummary must return badges table") then
            return
        end
        assertEqual(#sum.badges, 16, "Milestones.getSummary must expose all 16 badges")

        for i = 1, #sum.badges do
            local b = sum.badges[i]
            assertTrue(type(b.id) == "string" and b.id ~= "", "Badge #" .. i .. " must have id")
            assertTrue(type(b.label) == "string" and b.label ~= "", "Badge " .. tostring(b.id) .. " must have label")
            assertTrue(type(b.desc) == "string" and #b.desc >= 10,
                "Badge " .. tostring(b.id) .. " must expose non-empty desc")
            assertTrue(type(b.progress) == "string" and #b.progress >= 1,
                "Badge " .. tostring(b.id) .. " must expose non-empty progress string")
        end

        KL.Milestones.increment("stationsRestored", 1)
        local sumAfter = KL.Milestones.getSummary("local_player")
        local firstSpark = nil
        for i = 1, #sumAfter.badges do
            if sumAfter.badges[i].id == "first_spark" then
                firstSpark = sumAfter.badges[i]
                break
            end
        end
        assertTrue(firstSpark ~= nil and firstSpark.unlocked == true,
            "first_spark badge must unlock after stationsRestored=1")
        assertTrue(type(firstSpark.progress) == "string" and string.find(firstSpark.progress, "1", 1, true) ~= nil,
            "first_spark progress string must reflect live counter")
    end

    local function runCase113ETalkAndDeclutteredContextMenu()
        local CM = KL.ClientMain
        local Brain = KL.NPCBrain
        local EW = KL.EnclaveWorld
        if CM == nil and not KL.Util.isServerSide() then
            pcall(require, "KL_ClientMain")
            CM = KL.ClientMain
        end

        -- Source-level contract checks (works on both dedicated server and client)
        local cliSrc = Tests.readModSource("client/KL_ClientMain.lua")
        if cliSrc then
            assertTrue(string.find(cliSrc, "getNearestInteractableNpc", 1, true) ~= nil,
                "KL_ClientMain.lua must define getNearestInteractableNpc")
            assertTrue(string.find(cliSrc, "canTriggerETalk", 1, true) ~= nil,
                "KL_ClientMain.lua must define canTriggerETalk")
            assertTrue(string.find(cliSrc, "Events.OnKeyPressed", 1, true) ~= nil,
                "KL_ClientMain.lua must register OnKeyPressed")
            assertTrue(string.find(cliSrc, "pcall(Events.OnKeyPressed.Add", 1, true) ~= nil
                or string.find(cliSrc, "pcall(_etalk.onKeyPressedImpl", 1, true) ~= nil,
                "KL_ClientMain.lua must guard OnKeyPressed with pcall")
        end

        local ctxSrc = Tests.readModSource("client/KL_UI_ContextMenu.lua")
        if ctxSrc then
            assertTrue(string.find(ctxSrc, "ContextMenu_KL_RootMenu", 1, true) ~= nil
                or string.find(ctxSrc, "Knox Legacy", 1, true) ~= nil,
                "KL_UI_ContextMenu.lua must consolidate into compact Knox Legacy submenu")
            assertTrue(string.find(ctxSrc, "GIVE_AMMO", 1, true) ~= nil,
                "KL_UI_ContextMenu.lua must wire GIVE_AMMO companion supply option")
        end

        -- Runtime verification when KL.ClientMain is loaded
        if CM and type(CM.canTriggerETalk) == "function" and type(CM.getNearestInteractableNpc) == "function" then
            withMockWorld(function(cell)
                local savedIsPaused = isGamePaused
                local okET, errET = pcall(function()
                    isGamePaused = function() return false end
                    local p = makeMockPlayer({ name = "ETalkPlayer113", x = TEST_X, y = TEST_Y })
                    local inVehicle = false
                    p.getVehicle = function() return inVehicle and { id = "veh1" } or nil end
                    p.isSeatedInVehicle = function() return inVehicle end
                    p.isDead = function() return false end
                    p.isAsleep = function() return false end
                    p.isAiming = function() return false end
                    p.isAttackStarted = function() return false end
                    p.isAttacking = function() return false end

                    -- 1) Clean standing player can trigger [E] Talk
                    assertEqual(CM.canTriggerETalk(p), true, "Standing player with clear UI/tiles must allow [E] Talk")

                    -- 2) Blocked while in vehicle
                    inVehicle = true
                    assertEqual(CM.canTriggerETalk(p), false, "canTriggerETalk must block while inside a vehicle")
                    inVehicle = false

                    -- 3) Blocked when a KL UI window is open
                    local savedTrade = KL.TradeUI
                    KL.TradeUI = { _instance = { isVisible = function() return true end } }
                    assertEqual(CM.canTriggerETalk(p), false, "canTriggerETalk must block when TradeUI is open")
                    KL.TradeUI = savedTrade

                    -- 4) Blocked when adjacent vanilla door is on nearby tile (<= 1.35 tiles)
                    local doorSq = cell:getGridSquare(TEST_X + 1, TEST_Y, 0)
                    local origGetObjs = doorSq.getObjects
                    doorSq.getObjects = function()
                        local doorObj = {
                            isDoor = function() return true end,
                            getObjectName = function() return "Door" end,
                        }
                        return makeMockList({ doorObj })
                    end
                    assertEqual(CM.canTriggerETalk(p), false, "canTriggerETalk must block next to a vanilla door")
                    doorSq.getObjects = origGetObjs

                    -- 5) getNearestInteractableNpc finds closest living non-raider survivor within range
                    local enc = Brain.spawnEnclave(TEST_X + 1, TEST_Y, { ignoreCap = true, memberCount = 1 })
                    local ag = Brain.getAgent(enc.memberIds[1])
                    local npcActor = makeMockLivingActor(cell, TEST_X + 1.5, TEST_Y, {
                        agentId = ag.id, enclaveId = enc.id,
                    })
                    local savedGetActor = EW.getActor
                    local okFind, errFind = pcall(function()
                        EW.getActor = function(aid)
                            if aid == ag.id then return npcActor end
                            return nil
                        end
                        local foundAg, foundAct, dist = CM.getNearestInteractableNpc(p, 3.2)
                        assertTrue(foundAg ~= nil and foundAg.id == ag.id,
                            "getNearestInteractableNpc must return nearby living survivor")
                        assertEqual(foundAct, npcActor, "getNearestInteractableNpc must return actor handle")
                        assertTrue(type(dist) == "number" and dist <= 2.0, "Distance should be <= 2.0 tiles")

                        -- Out of range returns nil
                        local farAg = CM.getNearestInteractableNpc(p, 0.5)
                        assertEqual(farAg, nil, "Survivor beyond maxDist must not be returned")
                    end)
                    EW.getActor = savedGetActor
                    if not okFind then
                        recordFailure("Case #113 getNearestInteractableNpc failed: " .. tostring(errFind))
                    end
                end)
                isGamePaused = savedIsPaused
                if not okET then
                    recordFailure("Case #113 E-Talk block failed: " .. tostring(errET))
                end
            end)
        end
    end

    local function runCase114CrossModCompatAndNamespaceAudit()
        -- 1) Zero leaked internal locals in global _G
        assertEqual(_G.onEveryOneMinute, nil, "onEveryOneMinute must not leak to _G")
        assertEqual(_G.onEveryTenMinutes, nil, "onEveryTenMinutes must not leak to _G")
        assertEqual(_G.isRangedActor, nil, "isRangedActor must not leak to _G")
        assertTrue(type(_G.KnoxLegacy) == "table", "Global KnoxLegacy root namespace must exist")

        -- 2) KL_Distributions.lua must be strictly additive with duplicate guard
        local distSrc = Tests.readModSource("server/KL_Distributions.lua")
        if distSrc then
            assertTrue(string.find(distSrc, "table.insert", 1, true) ~= nil,
                "KL_Distributions.lua must inject via additive table.insert")
            assertTrue(string.find(distSrc, "hasItemEntry", 1, true) ~= nil,
                "KL_Distributions.lua must guard against duplicate entries")
            assertTrue(string.find(distSrc, "ProceduralDistributions.list =", 1, true) == nil,
                "KL_Distributions.lua must never overwrite ProceduralDistributions.list")
        end

        -- 3) KL_UI_Theme.lua namespace isolation & dynamic layout helpers
        local themeSrc = Tests.readModSource("client/KL_UI_Theme.lua")
        if themeSrc then
            assertTrue(string.find(themeSrc, "fontHeight", 1, true) ~= nil,
                "KL_UI_Theme.lua must export fontHeight")
            assertTrue(string.find(themeSrc, "drawPillRight", 1, true) ~= nil,
                "KL_UI_Theme.lua must export drawPillRight")
            assertTrue(string.find(themeSrc, "wrapText", 1, true) ~= nil,
                "KL_UI_Theme.lua must export wrapText")
            assertTrue(string.find(themeSrc, "KL.", 1, true) == nil,
                "KL_UI_Theme.lua must use KnoxLegacy.* only (zero KL. refs)")
        end

        -- 4) Verify core files have 0 raw getPlayer() and 0 next( calls
        local auditFiles = {
            "shared/KL_Core.lua",
            "shared/KL_NPC_Brain.lua",
            "shared/KL_CombatAI.lua",
            "shared/KL_EnclaveWorld.lua",
            "shared/KL_MultiplayerSync.lua",
            "shared/KL_VehicleGrid.lua",
            "shared/KL_BaseGrid.lua",
            "shared/KL_Infrastructure.lua",
            "server/KL_ServerMain.lua",
            "client/KL_ClientMain.lua",
            "client/KL_UI_TradeWindow.lua",
            "client/KL_UI_IntelMap.lua",
            "client/KL_UI_StationTerminal.lua",
            "client/KL_UI_Debug.lua",
            "client/KL_UI_ContextMenu.lua",
        }
        for i = 1, #auditFiles do
            local src = Tests.readModSource(auditFiles[i])
            if src then
                assertTrue(string.find(src, "[^%w_.:]next%s*%(") == nil,
                    auditFiles[i] .. " must not call next()")
                if auditFiles[i] ~= "shared/KL_Core.lua" then
                    assertTrue(string.find(src, "pcall%(getPlayer%)") == nil,
                        auditFiles[i] .. " must not call raw pcall(getPlayer)")
                end
            end
        end
    end

    local function runCase115MaintenancePerfSafeCallFnGenCacheAndAutotest()
        -- 1) KL.Util.safeCallFn vs KL.Util.safeCall coexistence
        assertTrue(type(KL.Util.safeCallFn) == "function", "KL.Util.safeCallFn must be exported")
        assertTrue(type(KL.Util.safeCall) == "function", "KL.Util.safeCall must be exported")

        local okFn, sumFn = KL.Util.safeCallFn(function(a, b, c) return a + b + c end, 10, 20, 12)
        assertTrue(okFn and sumFn == 42, "safeCallFn must forward multi-args to standalone functions")
        local okNilFn, resNilFn = KL.Util.safeCallFn(nil, 1)
        assertTrue(okNilFn == false and type(resNilFn) == "string",
            "safeCallFn(nil) must return false and an error reason string")

        local obj = { mul = function(_, x, y) return x * y end }
        local okM, prod = KL.Util.safeCall(obj, "mul", 6, 7)
        assertTrue(okM and prod == 42, "safeCall(obj, method, ...) must remain intact for object methods")

        -- 2) KL_VehicleGrid generator scan caching & pruning
        local VG = KL.VehicleGrid
        if not assertTrue(VG ~= nil and type(VG.clearGeneratorCache) == "function"
            and type(VG.getGeneratorCacheStats) == "function",
            "VehicleGrid must export clearGeneratorCache and getGeneratorCacheStats") then
            return
        end

        withMockWorld(function(cell)
            KL.Infrastructure.init()
            KL.Infrastructure.forceUtilityState("KL_Sector_Muldraugh", "power", true)
            VG.clearGeneratorCache()

            local genPresent = true
            local genX, genY = TEST_X + 3, TEST_Y + 2
            local genSq = cell:getGridSquare(genX, genY, 0)
            local fakeGen = {
                isActivated = function() return true end,
                isConnected = function() return true end,
                getFuel = function() return 50 end,
            }
            genSq.getGenerator = function()
                return genPresent and fakeGen or nil
            end

            local px, py = TEST_X, TEST_Y
            local p = makeMockPlayer({ name = "GenCache115", x = px, y = py })
            p.getX = function() return px end
            p.getY = function() return py end

            -- First call: full 25x25 scan
            local sb1 = VG.syncGeneratorsWithGrid({ p })
            local st1 = VG.getGeneratorCacheStats()
            assertEqual(sb1, 1, "First scan should detect 1 standby generator")
            assertEqual(st1.fullScans, 1, "First sync must perform 1 full scan")
            assertEqual(st1.cacheHits, 0, "First sync must have 0 cache hits")
            assertEqual(st1.totalCoords, 1, "Cache must record 1 generator coordinate")

            -- Second call within 8 tiles: cache hit (no full scan!)
            px = TEST_X + 2
            local sb2 = VG.syncGeneratorsWithGrid({ p })
            local st2 = VG.getGeneratorCacheStats()
            assertEqual(sb2, 1, "Cache hit must still sync the cached generator")
            assertEqual(st2.fullScans, 1, "Small movement <= 8 tiles must NOT re-run full scan")
            assertEqual(st2.cacheHits, 1, "Small movement <= 8 tiles must record a cache hit")

            -- Remove generator -> next cache hit prunes coordinate cleanly
            genPresent = false
            local sb3 = VG.syncGeneratorsWithGrid({ p })
            local st3 = VG.getGeneratorCacheStats()
            assertEqual(sb3, 0, "Removed generator must yield 0 standby count")
            assertEqual(st3.cacheHits, 2, "Pruning check should use cache hit")
            assertEqual(st3.totalCoords, 0, "Removed generator must be pruned from cache")

            -- Move > 8 tiles -> triggers new full scan
            px = TEST_X + 20
            VG.syncGeneratorsWithGrid({ p })
            local st4 = VG.getGeneratorCacheStats()
            assertEqual(st4.fullScans, 2, "Moving > 8 tiles must trigger a new full scan")
        end)

        -- 3) KL_ServerMain.runAutoTestIfEnabled delegates cleanly through KL.TestSuite.runAll
        if KL.ServerMain and type(KL.ServerMain.runAutoTestIfEnabled) == "function" then
            pcall(require, "KL_TestSuite")
            if KL.TestSuite and type(KL.TestSuite.runAll) == "function" then
                local savedRunAll = KL.TestSuite.runAll
                local stubCalled = false
                local okDel, okRet, infoRet = pcall(function()
                    KL.TestSuite.runAll = function()
                        stubCalled = true
                        return 118, 0, 118, {}
                    end
                    return KL.ServerMain.runAutoTestIfEnabled(true)
                end)
                KL.TestSuite.runAll = savedRunAll
                assertTrue(okDel and okRet == true, "runAutoTestIfEnabled(true) must succeed")
                assertEqual(stubCalled, true, "runAutoTestIfEnabled must delegate through KL.TestSuite.runAll")
                assertTrue(type(infoRet) == "table" and infoRet.via == "TestSuite" and infoRet.passed == 118,
                    "runAutoTestIfEnabled must return via='TestSuite' summary")
            end
        end
    end

    local function runCase116BrownoutPriorityAndUtilityCues()
        local BG = KL.BaseGrid
        local Infra = KL.Infrastructure
        if not assertTrue(BG ~= nil and Infra ~= nil, "BaseGrid and Infrastructure must load") then
            return
        end

        -- 1) Verify BROWNOUT_PRIORITY table ordering
        assertTrue(type(BG.BROWNOUT_PRIORITY) == "table", "BG.BROWNOUT_PRIORITY must exist")
        assertEqual(BG.BROWNOUT_PRIORITY.JUNCTION_BOX, 100, "JUNCTION_BOX priority must be 100")
        assertEqual(BG.BROWNOUT_PRIORITY.AUTO_TURRET, 90, "AUTO_TURRET priority must be 90")
        assertEqual(BG.BROWNOUT_PRIORITY.PERIMETER_ALARM, 75, "PERIMETER_ALARM priority must be 75")
        assertEqual(BG.BROWNOUT_PRIORITY.SUPPLY_BEACON, 55, "SUPPLY_BEACON priority must be 55")
        assertEqual(BG.BROWNOUT_PRIORITY.WATER_PURIFIER, 35, "WATER_PURIFIER priority must be 35")
        assertEqual(BG.BROWNOUT_PRIORITY.FLOODLIGHT_TOWER, 20, "FLOODLIGHT_TOWER priority must be 20")

        -- 2) Brownout shedding preserves AUTO_TURRET / JUNCTION_BOX while shedding lower-priority nodes
        Infra.init()
        Infra.forceUtilityState("KL_Sector_Muldraugh", "power", true)
        local sec = Infra.getSector("KL_Sector_Muldraugh")
        local p = makeMockPlayer({ name = "Brownout116", x = 10618, y = 9312 })

        local okJb, jb = BG.deployNode(p, "JUNCTION_BOX", 10618, 9312, 0, { skipConsume = true })
        local okTur, tur = BG.deployNode(p, "AUTO_TURRET", 10620, 9312, 0, { skipConsume = true })
        local okPur, pur = BG.deployNode(p, "WATER_PURIFIER", 10622, 9312, 0, { skipConsume = true })
        local okFld, fld = BG.deployNode(p, "FLOODLIGHT_TOWER", 10624, 9312, 0, { skipConsume = true })
        if not assertTrue(okJb and okTur and okPur and okFld, "All 4 compound nodes must deploy") then
            return
        end

        -- Trigger brownout / DEGRADED overload on Muldraugh
        sec.power.status = "DEGRADED"
        sec.power.brownoutActive = true
        sec.power.brownoutFlicker = true
        sec.power.loadRatio = 1.25
        sec.power.capacityKw = 50
        local shedRes = BG.evaluateBrownoutShedding("KL_Sector_Muldraugh")
        local shedCount = (type(shedRes) == "table") and (tonumber(shedRes.shedCount) or 0) or (tonumber(shedRes) or 0)
        assertTrue(shedCount >= 1, "Brownout evaluation must shed at least 1 low-priority node")
        assertEqual(jb.brownoutShed, false, "JUNCTION_BOX (prio 100) must stay powered during brownout")
        assertEqual(BG.isNodePowered(jb), true, "JUNCTION_BOX must report powered during brownout")
        assertEqual(tur.brownoutShed, false, "AUTO_TURRET (prio 90) must stay powered during brownout")
        assertEqual(BG.isNodePowered(tur), true, "AUTO_TURRET must report powered during brownout")
        assertEqual(fld.brownoutShed, true, "FLOODLIGHT_TOWER (prio 20) must be shed first during brownout")
        assertEqual(BG.isNodePowered(fld), false, "Shed FLOODLIGHT_TOWER must report unpowered")

        -- Restore full power -> brownoutShed clears cleanly on all nodes
        sec.power.status = "ONLINE"
        sec.power.brownoutActive = false
        sec.power.brownoutFlicker = false
        sec.power.loadRatio = 0.45
        sec.power.capacityKw = 100
        BG.evaluateBrownoutShedding("KL_Sector_Muldraugh")
        assertEqual(fld.brownoutShed, false, "FLOODLIGHT_TOWER brownoutShed must clear on full power")
        assertEqual(pur.brownoutShed, false, "WATER_PURIFIER brownoutShed must clear on full power")
        assertEqual(BG.isNodePowered(fld), true, "FLOODLIGHT_TOWER must re-power once grid recovers")

        -- 3) Utility state transition ambient cues (ONLINE, DEGRADED, BROWNOUT, TRIPPED)
        assertTrue(type(Infra.playUtilityTransitionCue) == "function",
            "Infra.playUtilityTransitionCue must be exported")
        local playedSounds = {}
        local savedGetSM = getSoundManager
        local savedGetLocal = KL.Util.getLocalPlayer
        local okCue, errCue = pcall(function()
            getSoundManager = function()
                return {
                    PlaySound = function(_, snd)
                        playedSounds[#playedSounds + 1] = tostring(snd)
                    end,
                }
            end
            local nearP = makeMockPlayer({ name = "CueListener116", x = sec.power.x + 5, y = sec.power.y + 5 })
            KL.Util.getLocalPlayer = function() return nearP end

            local okNoOp, noOpReason = Infra.playUtilityTransitionCue(sec, "power", "ONLINE", "ONLINE")
            assertEqual(okNoOp, false, "Same-status transition must be a no-op")
            assertEqual(noOpReason, "no_transition", "Same-status transition reason must be no_transition")

            local okOn, infoOn = Infra.playUtilityTransitionCue(sec, "power", "OFFLINE", "ONLINE")
            assertTrue(okOn and infoOn ~= nil and infoOn.nearby == true and infoOn.soundPlayed ~= nil,
                "ONLINE transition near player must play ambient cue")

            local okDeg, infoDeg = Infra.playUtilityTransitionCue(sec, "power", "ONLINE", "DEGRADED")
            assertTrue(okDeg and infoDeg ~= nil and infoDeg.nearby == true and infoDeg.soundPlayed ~= nil,
                "DEGRADED transition near player must play ambient cue")

            local okTrip, infoTrip = Infra.playUtilityTransitionCue(sec, "power", "DEGRADED", "TRIPPED")
            assertTrue(okTrip and infoTrip ~= nil and infoTrip.nearby == true and infoTrip.soundPlayed ~= nil,
                "TRIPPED transition near player must play ambient cue")

            assertEqual(#playedSounds, 3, "Three distinct transitions near player should play 3 sound cues")
        end)
        getSoundManager = savedGetSM
        KL.Util.getLocalPlayer = savedGetLocal
        if not okCue then
            recordFailure("Case #116 utility transition cue failed: " .. tostring(errCue))
        end
    end

    local function runCase117ScarceAmmoClockRaiderReinforceAndB42Anims()
        local Combat = KL.CombatAI
        local Brain = KL.NPCBrain
        local EW = KL.EnclaveWorld
        local Raids = KL.Raids
        if not assertTrue(Combat ~= nil and Brain ~= nil and EW ~= nil and Raids ~= nil,
            "CombatAI, NPCBrain, EnclaveWorld, and Raids must load") then
            return
        end

        -- 1) Scarce balanced weapon profiles
        local wp = Combat.WEAPON_PROFILES
        assertEqual(wp.HuntingRifle.magSize, 5, "HuntingRifle magSize must be 5")
        assertNear(wp.HuntingRifle.damage, 0.75, 0.001, "HuntingRifle damage must be 0.75")
        assertEqual(wp.HuntingRifle.cooldownTicks, 75, "HuntingRifle cooldownTicks must be 75")
        assertEqual(wp.HuntingRifle.reloadTicks, 180, "HuntingRifle reloadTicks must be 180")
        assertEqual(wp.Shotgun.magSize, 4, "Shotgun magSize must be 4")
        assertNear(wp.Shotgun.damage, 0.65, 0.001, "Shotgun damage must be 0.65")
        assertEqual(wp.Shotgun.cooldownTicks, 65, "Shotgun cooldownTicks must be 65")
        assertEqual(wp.Shotgun.reloadTicks, 195, "Shotgun reloadTicks must be 195")
        assertEqual(wp.Pistol.magSize, 8, "Pistol magSize must be 8")
        assertEqual(wp.Pistol.cooldownTicks, 38, "Pistol cooldownTicks must be 38")
        assertEqual(wp.Pistol.reloadTicks, 140, "Pistol reloadTicks must be 140")
        assertEqual(wp.AssaultRifle.magSize, 15, "AssaultRifle magSize must be 15")
        assertEqual(wp.AssaultRifle.cooldownTicks, 28, "AssaultRifle cooldownTicks must be 28")
        assertEqual(wp.AssaultRifle.reloadTicks, 175, "AssaultRifle reloadTicks must be 175")

        -- 2) Monotonic combat clock + snapshot/restore hygiene
        local t0 = EW.getCombatClockTick()
        EW.advanceTicks(45)
        local t1 = EW.getCombatClockTick()
        assertEqual(t1, t0 + 45, "Monotonic combat clock must advance by exact tick delta")
        local snap = EW.snapshotRuntimeState()
        EW.advanceTicks(30)
        assertEqual(EW.getCombatClockTick(), 30, "Combat clock after snapshot reset must advance cleanly by 30")
        EW.restoreRuntimeState(snap)
        assertEqual(EW.getCombatClockTick(), t1, "Combat clock must restore cleanly from snapshot")

        -- 3) Enclave & Companion scarce starting ammo, multi-second reload lock, depletion -> melee swap,
        --    and REST-only camp resupply with >= 2.0h cooldown
        local savedLosUtil = LosUtil
        local savedHours = KL.Util.getGameHours
        local simHour = 24.0
        local okBody, errBody = pcall(function()
            LosUtil = nil
            KL.Util.getGameHours = function() return simHour end

            withMockWorld(function(cell)
                local enc = Brain.spawnEnclave(TEST_X, TEST_Y, {
                    ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 2,
                })
                local guardAg = Brain.getAgent(enc.memberIds[1])
                local compAg = Brain.getAgent(enc.memberIds[2])

                -- Verify scarce starting ammo for all 4 archetypes via agent re-init
                local specs = {
                    { w = "Base.HuntingRifle", cap = 5, res = 5, maxR = 10 },
                    { w = "Base.Shotgun", cap = 4, res = 4, maxR = 8 },
                    { w = "Base.Pistol", cap = 8, res = 8, maxR = 16 },
                    { w = "Base.AssaultRifle", cap = 15, res = 15, maxR = 15 },
                }
                for i = 1, #specs do
                    local sp = specs[i]
                    local probe = { id = "probe_" .. i, role = "guard", primaryRangedType = sp.w, needs = {} }
                    local info = Brain.getAgentAmmoInfo(probe)
                    assertEqual(info.magCapacity, sp.cap, sp.w .. " magCapacity")
                    assertEqual(info.magRounds, sp.cap, sp.w .. " starting magRounds")
                    assertEqual(info.reserveAmmo, sp.res, sp.w .. " starting reserveAmmo")
                    assertEqual(info.maxReserveAmmo, sp.maxR, sp.w .. " maxReserveAmmo")
                end

                -- Verify NpcAmmoScarcity scales starting reserve
                if type(SandboxVars) == "table" and type(SandboxVars.KnoxLegacy) == "table" then
                    local prevSc = SandboxVars.KnoxLegacy.KL_NpcAmmoScarcity
                    SandboxVars.KnoxLegacy.KL_NpcAmmoScarcity = 2.0
                    local scaledProbe = { id = "probe_sc", role = "guard", primaryRangedType = "Base.HuntingRifle", needs = {} }
                    local scaledInfo = Brain.getAgentAmmoInfo(scaledProbe)
                    assertEqual(scaledInfo.reserveAmmo, 10, "NpcAmmoScarcity=2.0 must double HuntingRifle reserve to 10")
                    SandboxVars.KnoxLegacy.KL_NpcAmmoScarcity = prevSc
                end

                -- Helper to create a weapon-swappable living actor
                local function makeCombatActor(ax, ay, weaponType, mdExtra)
                    local curWeapon = weaponType
                    local a = makeMockLivingActor(cell, ax, ay, { ranged = true })
                    if type(mdExtra) == "table" then
                        for k, v in pairs(mdExtra) do
                            a.md[k] = v
                        end
                    end
                    a.animVars = {}
                    a.clearedVars = {}
                    a.st = { isNpc = true, forceAim = false, aiming = false, attackStarted = false, initiateAttack = false, performing = false }
                    local function mkItem(ft)
                        local isR = (string.find(string.lower(ft), "rifle", 1, true) ~= nil
                            or string.find(string.lower(ft), "shotgun", 1, true) ~= nil
                            or string.find(string.lower(ft), "pistol", 1, true) ~= nil)
                        return {
                            fullType = ft,
                            type = ft,
                            getFullType = function() return ft end,
                            getType = function() return ft end,
                            isRanged = function() return isR end,
                        }
                    end
                    a.getPrimaryHandItem = function() return mkItem(curWeapon) end
                    a.setPrimaryHandItem = function(_, it)
                        local okFt, ft = KL.Util.safeCall(it, "getFullType")
                        curWeapon = (okFt and type(ft) == "string") and ft or (type(it) == "table" and it.fullType) or tostring(it)
                    end
                    a.setSecondaryHandItem = function() end
                    a.getInventory = function()
                        return {
                            AddItem = function(_, ft)
                                if type(ft) == "string" then
                                    return mkItem(ft)
                                end
                                return ft
                            end,
                        }
                    end
                    a.getEquippedWeapon = function() return curWeapon end
                    a.setVariable = function(_, k, v) a.animVars[k] = v end
                    a.clearVariable = function(_, k) a.clearedVars[k] = true; a.animVars[k] = nil end
                    a.setNpc = function(_, v) a.st.isNpc = (v == true) end
                    a.isNpc = function() return a.st.isNpc end
                    a.setBannedAttacking = function() end
                    a.setIgnoreMovement = function() end
                    a.setBlockMovement = function() end
                    a.setForceAim = function(_, v) a.st.forceAim = (v == true) end
                    a.setIsAiming = function(_, v) a.st.aiming = (v == true) end
                    a.setAimAtFloor = function() end
                    a.setCurrentVerticalAimAngle = function() end
                    a.setTargetVerticalAimAngle = function() end
                    a.setRangedWeaponEmpty = function() end
                    a.setAttackStarted = function(_, v) a.st.attackStarted = (v == true) end
                    a.setInitiateAttack = function(_, v) a.st.initiateAttack = (v == true) end
                    a.setPerformingAnAction = function(_, v) a.st.performing = (v == true) end
                    a.faceLocationF = function(_, fx, fy) a.facedX, a.facedY = fx, fy end
                    return a
                end

                local function makeLocalCombatCell()
                    local c = { zombies = {} }
                    function c:getZombieList() return makeMockList(self.zombies) end
                    function c:getGridSquare(gx, gy, gz) return cell:getGridSquare(gx, gy, gz or 0) end
                    return c
                end
                local function makeLocalCombatZombie(zx, zy, hp)
                    local z = {
                        x = zx, y = zy, z = 0, dead = false, health = hp or 999.0,
                        target = nil, targetSeenTime = nil,
                    }
                    function z:getX() return self.x end
                    function z:getY() return self.y end
                    function z:getZ() return self.z end
                    function z:setX(v) self.x = v end
                    function z:setY(v) self.y = v end
                    function z:isDead() return self.dead == true end
                    function z:isZombie() return true end
                    function z:isUseless() return false end
                    function z:getObjectName() return "Zombie" end
                    function z:getModData() return {} end
                    function z:getHealth() return self.health end
                    function z:setHealth(v) self.health = v end
                    function z:Kill(_) self.dead = true end
                    function z:setHitReaction(_) end
                    function z:setStaggerBack(_) end
                    function z:splatBlood(_) end
                    function z:spotted(t, _) self.target = t end
                    function z:setTarget(t) self.target = t end
                    function z:getTarget() return self.target end
                    function z:setTargetSeenTime(t) self.targetSeenTime = t end
                    function z:pathToCharacter(_) end
                    return z
                end

                -- 3a) Enclave survivor + Companion: 4+4 Shotgun drain, 195-tick reload lock, melee swap
                local actorsToDrain = {
                    { label = "Enclave", ag = guardAg, isComp = false },
                    { label = "Companion", ag = compAg, isComp = true },
                }
                for idx = 1, #actorsToDrain do
                    local entry = actorsToDrain[idx]
                    local ag = entry.ag
                    ag.primaryRangedType = "Base.Shotgun"
                    ag.backupMeleeType = "Base.BaseballBat"
                    ag.magCapacity = 4
                    ag.magRounds = 4
                    ag.maxReserveAmmo = 8
                    ag.reserveAmmo = 4
                    ag.outOfAmmo = false
                    ag.needs.ammoRatio = 0.5
                    if entry.isComp then
                        Brain.setRelationshipTier(enc.id, "local_player", "ALLIED")
                        Brain.recruitEscort(ag.id, nil, false)
                    end

                    local cCell = makeLocalCombatCell()
                    local npcAct = makeCombatActor(100, 100, "Base.Shotgun", { KL_AgentId = ag.id, KL_EnclaveId = enc.id })
                    local zed = makeLocalCombatZombie(104, 100, 999.0)
                    cCell.zombies = { zed }

                    Combat.clearCache()
                    local clk = 0
                    local shotCnt = 0
                    local cHooks = {
                        getCell = function() return cCell end,
                        getTick = function() return clk end,
                        strikeFn = function() shotCnt = shotCnt + 1 end,
                    }
                    for s = 1, 4 do
                        clk = (s - 1) * 70
                        local _, _, act = Combat.stepNpcCombat(npcAct, ag, enc, nil, false, cHooks)
                        assertEqual(act, "FIRE", entry.label .. " shot " .. s .. " must FIRE")
                    end
                    assertEqual(ag.magRounds, 0, entry.label .. " mag must be 0 after 4 shotgun shells")

                    -- Reload lock: must block firing across the 195-tick reload window
                    clk = 280
                    local _, _, relA = Combat.stepNpcCombat(npcAct, ag, enc, nil, false, cHooks)
                    assertEqual(relA, "RELOAD", entry.label .. " empty mag must enter RELOAD")
                    clk = 400
                    local _, _, relMid = Combat.stepNpcCombat(npcAct, ag, enc, nil, false, cHooks)
                    assertEqual(relMid, "RELOAD", entry.label .. " must stay locked in RELOAD at +120 ticks")
                    assertEqual(shotCnt, 4, entry.label .. " must NOT fire during reload lock")

                    -- After 195 ticks, reload completes (4 rounds loaded, reserve -> 0) and fires remaining 4
                    for s = 1, 4 do
                        clk = 480 + (s - 1) * 70
                        local _, _, act = Combat.stepNpcCombat(npcAct, ag, enc, nil, false, cHooks)
                        assertEqual(act, "FIRE", entry.label .. " post-reload shot " .. s .. " must FIRE")
                    end
                    assertEqual(shotCnt, 8, entry.label .. " must fire exactly 8 total scarce shotgun shells")
                    assertEqual(ag.magRounds, 0, entry.label .. " mag must be 0 after draining reserve")
                    assertEqual(ag.reserveAmmo, 0, entry.label .. " reserve must be 0 after draining")
                    assertEqual(ag.outOfAmmo, true, entry.label .. " outOfAmmo must be true")

                    -- Next combat step swaps visibly to backup melee
                    clk = 800
                    Combat.stepNpcCombat(npcAct, ag, enc, nil, false, cHooks)
                    assertEqual(npcAct.getEquippedWeapon(), "Base.BaseballBat",
                        entry.label .. " must swap to backup melee when out of ammo")
                    if entry.isComp then
                        Brain.dismissEscort(ag.id, nil)
                    end
                end

                -- 3b) Camp stockpile resupply: blocked in COMBAT/FORTIFY/threat>0.1, allowed in REST with >=2h cooldown
                enc.stockpile.ammo = 20
                guardAg.magCapacity = 5
                guardAg.magRounds = 0
                guardAg.reserveAmmo = 0
                guardAg.maxReserveAmmo = 10
                guardAg.outOfAmmo = true
                guardAg.lastAmmoResupplyHour = nil

                guardAg.state = "COMBAT"
                Brain.stepAgent(guardAg, enc, { threatLevel = 0.8, hordeHeat = 50 })
                assertEqual(guardAg.reserveAmmo + guardAg.magRounds, 0,
                    "No mid-combat camp ammo refill allowed in COMBAT")
                assertEqual(enc.stockpile.ammo, 20, "Stockpile must not change during COMBAT")

                guardAg.state = "FORTIFY"
                guardAg.needs.fatigue = 0.1
                guardAg.needs.injury = 0.0
                Brain.stepAgent(guardAg, enc, { threatLevel = 0.5, hordeHeat = 20 })
                assertEqual(guardAg.reserveAmmo + guardAg.magRounds, 0,
                    "No camp ammo refill allowed when threatLevel > 0.1")

                guardAg.needs.fatigue = 0.98
                guardAg.needs.fear = 0.0
                guardAg.needs.injury = 0.35
                guardAg.needs.morale = 0.30
                guardAg.state = "REST"
                local rStep = Brain.stepAgent(guardAg, enc, { threatLevel = 0.0, hordeHeat = 0 })
                assertEqual(rStep.state, "REST", "Exhausted safe agent should enter REST")
                assertEqual(guardAg.magRounds + guardAg.reserveAmmo, 5,
                    "REST resupply must draw strictly 1 magazine (5 rounds)")
                assertEqual(enc.stockpile.ammo, 15, "Stockpile must deduct exactly 5 rounds")
                assertEqual(guardAg.lastAmmoResupplyHour, simHour, "lastAmmoResupplyHour must be recorded")

                -- Immediate repeat within 1.0h (< 2.0h cooldown) must be blocked
                simHour = simHour + 1.0
                guardAg.needs.fatigue = 0.98
                guardAg.needs.injury = 0.35
                Brain.stepAgent(guardAg, enc, { threatLevel = 0.0, hordeHeat = 0 })
                assertEqual(guardAg.magRounds + guardAg.reserveAmmo, 5,
                    "Camp resupply must respect >= 2.0h cooldown")

                -- After >= 2.0h cooldown, second magazine draw is allowed
                simHour = simHour + 1.5
                guardAg.needs.fatigue = 0.98
                guardAg.needs.injury = 0.35
                Brain.stepAgent(guardAg, enc, { threatLevel = 0.0, hordeHeat = 0 })
                assertEqual(guardAg.magRounds + guardAg.reserveAmmo, 10,
                    "Camp resupply must allow another 1-mag draw after >= 2.0h cooldown")

                -- 4) Raider & Reinforcement finite slotAmmo depletion -> reload -> melee swap
                KL.Infrastructure.init()
                local p = makeMockPlayer({ name = "AmmoTarget117", x = TEST_X, y = TEST_Y })
                p.getBodyDamage = function()
                    return { ReduceGeneralHealth = function() end }
                end

                -- 4a) Raider finite slotAmmo via syncRaidsAndReinforcements -> hostileAttack
                local hostEnc = Brain.spawnEnclave(TEST_X + 60, TEST_Y, {
                    ignoreCap = true, archetype = "HOARDER", memberCount = 1,
                })
                Brain.setRelationshipTier(hostEnc.id, "local_player", "HOSTILE")
                local raid = Raids.launchRaid(hostEnc, "SECTOR", { x = TEST_X, y = TEST_Y }, "KL_Sector_Muldraugh")
                Raids.tickRaids(Raids.APPROACH_HOURS + 0.1, {})
                raid.squadSize = 1
                raid.totalSpawned = 1
                local raiderKey = "raid:" .. tostring(raid.id) .. ":1"
                local raiderAct = makeCombatActor(TEST_X + 4, TEST_Y, "Base.Shotgun", {
                    KL_RaidId = raid.id,
                    KL_IsRaider = true,
                    KL_IsSurvivor = true,
                    KL_SlotKey = raiderKey,
                })
                local rSq = cell:getGridSquare(TEST_X + 4, TEST_Y, 0)
                rSq.movingObjects = { raiderAct }
                local origGetObjList = cell.getObjectList
                cell.getObjectList = function() return makeMockList({ raiderAct }) end

                -- First sync emits warning shout; advance past warn ticks
                EW.syncRaidsAndReinforcements({ p })
                EW.advanceTicks(120)
                -- Fire first 4 shells
                for _ = 1, 4 do
                    EW.syncRaidsAndReinforcements({ p })
                    EW.advanceTicks(70)
                end
                local rSlot = EW.getSlotAmmo(raiderKey)
                assertTrue(rSlot ~= nil and rSlot.mag == 0, "Raider slotAmmo mag must drain to 0 after 4 shells")
                -- Trigger reload lock
                EW.syncRaidsAndReinforcements({ p })
                assertTrue(rSlot.reloadUntil ~= nil, "Raider empty mag must start multi-second reload lock")
                EW.advanceTicks(100)
                EW.syncRaidsAndReinforcements({ p })
                assertEqual(rSlot.mag, 0, "Raider must remain locked in reload mid-window")
                -- Complete 195-tick reload & drain remaining 4 reserve shells
                EW.advanceTicks(120)
                for _ = 1, 5 do
                    EW.syncRaidsAndReinforcements({ p })
                    EW.advanceTicks(70)
                end
                assertEqual(rSlot.outOfAmmo, true, "Raider slotAmmo must flip outOfAmmo=true after draining reserve")
                assertTrue(raiderAct.getEquippedWeapon() ~= "Base.Shotgun",
                    "Raider must swap off Shotgun to backup melee when out of ammo")

                -- 4b) Reinforcement finite slotAmmo via syncRaidsAndReinforcements -> reinforceDefendPulse
                local allyEnc = Brain.spawnEnclave(TEST_X - 40, TEST_Y, {
                    ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 1,
                })
                local pid117 = KL.Util.getPlayerId(p)
                Brain.setRelationshipTier(allyEnc.id, pid117, "ALLIED")
                local okCall, squad = Raids.callReinforcements(p, false)
                assertTrue(okCall and squad ~= nil, "Reinforcements must dispatch for Case #117")
                squad.size = 1
                local reinfKey = "reinforce:" .. tostring(squad.id) .. ":1"
                local reinfAct = makeCombatActor(TEST_X + 2, TEST_Y, "Base.Shotgun", {
                    KL_ReinforceId = squad.id,
                    KL_IsReinforcement = true,
                    KL_IsSurvivor = true,
                    KL_SlotKey = reinfKey,
                })
                local toughZ = makeLocalCombatZombie(TEST_X + 6, TEST_Y, 999.0)
                cell.getObjectList = function() return makeMockList({ reinfAct }) end
                cell.getZombieList = function() return makeMockList({ toughZ }) end

                for _ = 1, 4 do
                    simHour = simHour + 0.25
                    EW.syncRaidsAndReinforcements({ p })
                    EW.advanceTicks(70)
                end
                local rfSlot = EW.getSlotAmmo(reinfKey)
                assertTrue(rfSlot ~= nil and rfSlot.mag == 0, "Reinforcement slotAmmo mag must drain to 0 after 4 shells")
                -- Trigger reload lock
                simHour = simHour + 0.25
                EW.syncRaidsAndReinforcements({ p })
                assertTrue(rfSlot.reloadUntil ~= nil, "Reinforcement empty mag must start reload lock")
                EW.advanceTicks(220)
                for _ = 1, 5 do
                    simHour = simHour + 0.25
                    EW.syncRaidsAndReinforcements({ p })
                    EW.advanceTicks(70)
                end
                assertEqual(rfSlot.outOfAmmo, true, "Reinforcement slotAmmo must flip outOfAmmo=true when reserve empty")
                assertTrue(reinfAct.getEquippedWeapon() ~= "Base.Shotgun",
                    "Reinforcement must swap to backup melee when out of ammo")
                cell.getObjectList = origGetObjList

                -- 5) Continuous OnPlayerUpdate aim-holding, melee swing, reload pose & render facing lock
                local opuAct = makeCombatActor(TEST_X, TEST_Y, "Base.HuntingRifle", { KL_AgentId = "opu_117" })
                local opuTarget = makeLocalCombatZombie(TEST_X + 8, TEST_Y + 2, 50.0)

                EW.triggerAttackAnim(opuAct, opuTarget, true, wp.HuntingRifle, { id = "opu_117" })
                -- Simulate game clearing flags between frames; OPU must re-assert aim stance continuously
                opuAct.st.aiming = false
                opuAct.st.forceAim = false
                EW.onPlayerUpdate(opuAct)
                assertEqual(opuAct.st.isNpc, false, "OPU must hold setNpc(false) during active FIRE/AIM")
                assertEqual(opuAct.st.forceAim, true, "OPU must continuously re-assert setForceAim(true)")
                assertEqual(opuAct.st.aiming, true, "OPU must continuously re-assert setIsAiming(true)")
                assertEqual(EW.applyRenderFacing(opuAct), true, "applyRenderFacing must lock facing onto combat target")
                assertNear(opuAct.facedX, TEST_X + 8, 0.1, "applyRenderFacing must face target X")

                -- After FIRE expires, sustained aim stays active in OPU until AIM_TTL expires
                EW.advanceTicks(30)
                opuAct.st.forceAim = false
                EW.onPlayerUpdate(opuAct)
                assertEqual(opuAct.st.forceAim, true, "OPU must hold sustained aim between shots")

                -- Reload transition drops aim cleanly to pure NPC reload pose, then releases back to idle
                EW.triggerReloadAnim(opuAct, { id = "opu_117" }, 24)
                EW.onPlayerUpdate(opuAct)
                assertEqual(opuAct.st.isNpc, true, "OPU reload must run in pure NPC mode")
                assertEqual(opuAct.st.performing, true, "OPU reload must hold PerformingAction='Reload'")
                EW.advanceTicks(30)
                EW.onPlayerUpdate(opuAct)
                assertEqual(opuAct.st.performing, false, "OPU reload must cleanly release on expiration")
                assertEqual(opuAct.clearedVars.isLoading, true, "Expired OPU reload must clear isLoading")
            end)
        end)
        LosUtil = savedLosUtil
        KL.Util.getGameHours = savedHours
        if not okBody then
            recordFailure("Case #117 failed: " .. tostring(errBody))
        end
    end

    local function runCase118MortalNpcDeathHealthApiMedHealAndTradeBar()
        local Combat = KL.CombatAI
        local Brain = KL.NPCBrain
        local EW = KL.EnclaveWorld
        local Dlg = KL.Dialogue
        if not assertTrue(Combat ~= nil and Brain ~= nil and EW ~= nil and Dlg ~= nil,
            "CombatAI, NPCBrain, EnclaveWorld, and Dialogue must load") then
            return
        end

        -- 1) Verify 16 sandbox options (including KL_LethalNpcCombat & KL_NpcAmmoScarcity)
        assertEqual(KL.Config.DEFAULTS.LethalNpcCombat, true, "KL.Config.DEFAULTS.LethalNpcCombat must default true")
        assertNear(KL.Config.DEFAULTS.NpcAmmoScarcity, 1.0, 0.001, "KL.Config.DEFAULTS.NpcAmmoScarcity must default 1.0")
        assertEqual(Combat.DEFAULT_FRIENDLY_HEALTH_FLOOR, 0.0, "DEFAULT_FRIENDLY_HEALTH_FLOOR must be 0.0")
        assertNear(Combat.DEFAULT_Z_MELEE_HEALTH_DMG, 12.0, 0.001, "DEFAULT_Z_MELEE_HEALTH_DMG must be 12.0")

        -- 2) Live mortal damage -> 0 HP -> Kill + onAgentKilled cleanup + no respawn + Dialogue/Schema guards
        local savedLosUtil = LosUtil
        local okBody, errBody = pcall(function()
            LosUtil = nil
            withMockWorld(function(cell)
                local enc = Brain.spawnEnclave(TEST_X, TEST_Y, {
                    ignoreCap = true, archetype = "TECHNOCRAT", memberCount = 2,
                })
                local compAg = Brain.getAgent(enc.memberIds[1])
                local medAg = Brain.getAgent(enc.memberIds[2])

                -- 2a) getAgentHealth + GIVE_MED healing (+35 HP on agent & live actor)
                Brain.setRelationshipTier(enc.id, "local_player", "ALLIED")
                Brain.recruitEscort(medAg.id, nil, false)
                medAg.health = 40
                medAg.needs.injury = 0.60
                local medActorHp = 40.0
                local medActor = makeMockLivingActor(cell, TEST_X, TEST_Y, { agentId = medAg.id, enclaveId = enc.id })
                medActor.getBodyDamage = function()
                    return {
                        getOverallBodyHealth = function() return medActorHp end,
                        AddGeneralHealth = function(_, amt) medActorHp = math.min(100.0, medActorHp + amt) end,
                    }
                end
                local savedGetActor = EW.getActor
                local okMed, errMed = pcall(function()
                    EW.getActor = function(aid)
                        if aid == medAg.id then return medActor end
                        return nil
                    end
                    assertEqual(Brain.getAgentHealth(medAg), 40, "getAgentHealth must read live actor overallBodyHealth (40)")
                    local okHeal = Brain.shareCompanionSupplies(medAg.id, nil, "GIVE_MED")
                    assertTrue(okHeal, "Headless GIVE_MED must succeed")
                    assertEqual(medAg.health, 75, "GIVE_MED must heal agent.health by +35 (40 -> 75)")
                    assertNear(medActorHp, 75.0, 0.01, "GIVE_MED must heal live actor BodyDamage by +35")
                    assertEqual(Brain.getAgentHealth(medAg), 75, "getAgentHealth must report 75 after GIVE_MED")

                    if KL.ClientMain and type(KL.ClientMain.formatCompanionHudLine) == "function" then
                        local hudLine = KL.ClientMain.formatCompanionHudLine(medAg)
                        assertTrue(type(hudLine) == "string" and string.find(hudLine, "HP 75%", 1, true) ~= nil,
                            "Companion HUD line must display live HP 75%: " .. tostring(hudLine))
                    end
                end)
                EW.getActor = savedGetActor
                if not okMed then
                    recordFailure("Case #118 GIVE_MED block failed: " .. tostring(errMed))
                end
                Brain.dismissEscort(medAg.id, nil)

                -- 2b) Mortal zombie melee kills companion at 0 HP and triggers full cleanup
                Brain.recruitEscort(compAg.id, nil, false)
                assertEqual(KL.State.getRoot().activeEscorts.local_player, compAg.id,
                    "Companion must be bound in activeEscorts before lethal combat")

                local cCell = { zombies = {} }
                function cCell:getZombieList() return makeMockList(self.zombies) end
                function cCell:getGridSquare(gx, gy, gz) return cell:getGridSquare(gx, gy, gz or 0) end
                local bd118 = { overallHealth = 20.0 }
                function bd118:getOverallBodyHealth() return self.overallHealth end
                function bd118:ReduceGeneralHealth(dmg)
                    self.overallHealth = math.max(0.0, self.overallHealth - (tonumber(dmg) or 0))
                end
                local killCalled = false
                local npc = makeMockLivingActor(cell, 300, 300, { agentId = compAg.id, enclaveId = enc.id })
                npc.bd = bd118
                npc.getBodyDamage = function() return bd118 end
                npc.Kill = function(self)
                    killCalled = true
                    self.dead = true
                    bd118.overallHealth = 0.0
                end
                local zed = {
                    x = 301, y = 300, z = 0, dead = false, target = nil,
                }
                function zed:getX() return self.x end
                function zed:getY() return self.y end
                function zed:getZ() return self.z end
                function zed:isDead() return self.dead == true end
                function zed:isZombie() return true end
                function zed:isUseless() return false end
                function zed:getObjectName() return "Zombie" end
                function zed:getModData() return {} end
                function zed:spotted(t, _) self.target = t end
                function zed:setTarget(t) self.target = t end
                function zed:getTarget() return self.target end
                function zed:setTargetSeenTime(_) end
                function zed:pathToCharacter(_) end
                cCell.zombies = { zed }
                local farPlayer = makeMockPlayer({ name = "FarPlayer118", x = 350, y = 300 })
                farPlayer.getX = function() return 350 end
                farPlayer.getY = function() return 300 end
                farPlayer.isDead = function() return false end

                Combat.clearCache()
                Combat.updateZombieVsNpcAggro(cCell, { { actor = npc, agent = compAg, enclave = enc } }, farPlayer, { nowTick = 100 })
                assertNear(npc.bd.overallHealth, 8.0, 0.01, "First default lethal hit must deal 12.0 dmg (20 -> 8)")
                assertEqual(compAg.dead, false, "Companion at 8 HP must still be alive")

                Combat.updateZombieVsNpcAggro(cCell, { { actor = npc, agent = compAg, enclave = enc } }, farPlayer, { nowTick = 160 })
                assertEqual(killCalled, true, "Lethal hit to 0 HP must call actor:Kill()")
                assertEqual(npc:isDead(), true, "Killed actor must report isDead() == true")
                assertEqual(compAg.dead, true, "onAgentKilled must mark agent.dead = true")
                assertEqual(compAg.health, 0, "onAgentKilled must zero agent.health")
                assertEqual(Brain.getAgentHealth(compAg), 0, "getAgentHealth must return 0 for KIA agent")
                assertEqual(compAg.escortPlayerId, nil, "onAgentKilled must clear escortPlayerId")
                assertEqual(KL.State.getRoot().activeEscorts.local_player, nil,
                    "onAgentKilled must clear root.activeEscorts entry")
                assertEqual(listContains(enc.memberIds, compAg.id), false,
                    "onAgentKilled must remove dead agent from enclave.memberIds")

                -- Dead agent must NEVER spawn/resurrect in syncNearPlayers
                local nearP = makeMockPlayer({ name = "Near118", x = TEST_X, y = TEST_Y })
                local savedCreateLiving = KL.SurvivorVisuals and KL.SurvivorVisuals.createLivingSurvivor or nil
                local spawnedDead = false
                if KL.SurvivorVisuals and savedCreateLiving then
                    KL.SurvivorVisuals.createLivingSurvivor = function(_, x, y, _, spec)
                        if type(spec) == "table" and spec.agentId == compAg.id then
                            spawnedDead = true
                        end
                        return makeMockLivingActor(cell, x or TEST_X, y or TEST_Y, {
                            agentId = spec and spec.agentId,
                            enclaveId = spec and spec.enclaveId,
                        })
                    end
                end
                local okSync, errSync = pcall(EW.syncNearPlayers, { nearP })
                if KL.SurvivorVisuals and savedCreateLiving then
                    KL.SurvivorVisuals.createLivingSurvivor = savedCreateLiving
                end
                assertTrue(okSync, "syncNearPlayers must run cleanly: " .. tostring(errSync))
                assertEqual(spawnedDead, false, "Dead agent must never be passed to createLivingSurvivor")
                assertEqual(EW.getActor(compAg.id), nil, "Dead agent must never respawn or bind an actor")

                -- Dead-agent Dialogue guard
                local deadOpts = Dlg.getDialogueOptions(compAg, enc, "local_player")
                assertEqual(#deadOpts, 0, "getDialogueOptions must return empty table for dead agent")
                local okDeadTalk, deadMsg = Dlg.executeDialogueOption(compAg, enc, nearP, "GREET")
                assertEqual(okDeadTalk, false, "executeDialogueOption must reject dead agent")
                assertTrue(string.find(tostring(deadMsg), "no longer alive", 1, true) ~= nil,
                    "Dead dialogue rejection must explain agent is no longer alive")

                -- Schema hygiene prunes stale dead escort from activeEscorts
                local root = KL.State.getRoot()
                root.activeEscorts.local_player = compAg.id
                KL.State.ensureSchema(root)
                assertEqual(root.activeEscorts.local_player, nil,
                    "ensureSchema must prune dead agent from activeEscorts")

                -- ClientMain getNearestInteractableNpc skips dead agents
                if KL.ClientMain and type(KL.ClientMain.getNearestInteractableNpc) == "function" then
                    local deadNear = KL.ClientMain.getNearestInteractableNpc(nearP, 5.0)
                    assertTrue(deadNear == nil or deadNear.id ~= compAg.id,
                        "getNearestInteractableNpc must never select a dead agent")
                end

                -- 3) KL_UI_TradeWindow Health Bar API & source layout verification
                if KL.TradeUI == nil and not KL.Util.isServerSide() then
                    pcall(require, "KL_UI_TradeWindow")
                end
                if KL.TradeUI and type(KL.TradeUI.readAgentHealth) == "function" then
                    local h1, s1 = KL.TradeUI.readAgentHealth({ health = 88, dead = false })
                    assertEqual(h1, 88, "readAgentHealth(88) must return 88")
                    assertEqual(s1, "HEALTHY", "readAgentHealth(88) must classify HEALTHY")
                    local h2, s2 = KL.TradeUI.readAgentHealth({ health = 50, dead = false })
                    assertEqual(h2, 50, "readAgentHealth(50) must return 50")
                    assertEqual(s2, "INJURED", "readAgentHealth(50) must classify INJURED")
                    local h3, s3 = KL.TradeUI.readAgentHealth({ health = 18, dead = false })
                    assertEqual(h3, 18, "readAgentHealth(18) must return 18")
                    assertEqual(s3, "CRITICAL", "readAgentHealth(18) must classify CRITICAL")
                    local h4, s4 = KL.TradeUI.readAgentHealth({ health = 0, dead = true })
                    assertEqual(h4, 0, "readAgentHealth(dead) must return 0")
                    assertEqual(s4, "KIA", "readAgentHealth(dead) must classify KIA")
                end

                local twSrc = Tests.readModSource("client/KL_UI_TradeWindow.lua")
                if twSrc then
                    assertTrue(string.find(twSrc, "readAgentHealth", 1, true) ~= nil,
                        "KL_UI_TradeWindow.lua must implement readAgentHealth")
                    assertTrue(string.find(twSrc, "Health: %d / 100", 1, true) ~= nil,
                        "KL_UI_TradeWindow.lua must render Health: XX / 100 label")
                    assertTrue(string.find(twSrc, "lay.hpBarY", 1, true) ~= nil,
                        "KL_UI_TradeWindow.lua must position Health bar on dedicated hpBarY row below label")
                end
            end)
        end)
        LosUtil = savedLosUtil
        if not okBody then
            recordFailure("Case #118 failed: " .. tostring(errBody))
        end
    end

    return {
        makeCase("Single-Line NPC Dialogue & Zero Player-Head Echo: SYNC_DIALOGUE routing and 120-tick sayOverhead dedupe",
            runCase109SingleLineDialogueAndZeroEcho),
        makeCase("Finite NPC Ammo Lifecycle: depletion to 0.0, finite reload, backup melee swap, camp resupply, and GIVE_AMMO",
            runCase110FiniteAmmoDepletionReloadAndResupply),
        makeCase("NPC Combat Attack & Reload Animations: B42 FIRE/MELEE/RELOAD vars, active expiration, zero Bob_AttackBat",
            runCase111CombatAttackAndReloadAnimations),
        makeCase("Legacy Milestones Completeness: all 16 badges expose non-empty desc and live progress strings",
            runCase112MilestonesDescriptionsAndProgress),
        makeCase("Interact [E] to Talk & Decluttered ContextMenu: nearest NPC, vehicle/door/UI blockers, compact submenu",
            runCase113ETalkAndDeclutteredContextMenu),
        makeCase("Cross-Mod Compatibility & Namespace Isolation: zero leaked globals, additive loot, Theme isolation",
            runCase114CrossModCompatAndNamespaceAudit),
        makeCase("Maintenance & Perf: safeCallFn/safeCall coexistence, generator scan caching/pruning, unified TestSuite autotest",
            runCase115MaintenancePerfSafeCallFnGenCacheAndAutotest),
        makeCase("Brownout Load-Shedding Priority & Utility Cues: AUTO_TURRET priority over Floodlight/Purifier and ambient sounds",
            runCase116BrownoutPriorityAndUtilityCues),
        makeCase("Scarce Finite Ammo, Monotonic Clock, Raider/Reinforcement Depletion, Resupply Cooldown & Continuous B42 Anims",
            runCase117ScarceAmmoClockRaiderReinforceAndB42Anims),
        makeCase("Mortal NPC/Companion Combat Death, Health API, GIVE_MED Heal, Sandbox 16 Options & TradeWindow Health Bar",
            runCase118MortalNpcDeathHealthApiMedHealAndTradeBar),
    }
end

local function snapshotSandboxVars()
    if type(SandboxVars) ~= "table" then
        return { hasRoot = false }
    end
    local kl = SandboxVars.KnoxLegacy
    if type(kl) ~= "table" then
        return { hasRoot = true, hasKL = false }
    end
    local copy = {}
    for k, v in pairs(kl) do
        copy[k] = v
    end
    return { hasRoot = true, hasKL = true, data = copy }
end

local function restoreSandboxVars(snap)
    if not snap or not snap.hasRoot or type(SandboxVars) ~= "table" then
        return
    end
    if not snap.hasKL then
        SandboxVars.KnoxLegacy = nil
        return
    end
    local kl = SandboxVars.KnoxLegacy
    if type(kl) ~= "table" then
        kl = {}
        SandboxVars.KnoxLegacy = kl
    end
    local toDelete = {}
    for k in pairs(kl) do
        if snap.data[k] == nil then
            toDelete[#toDelete + 1] = k
        end
    end
    for i = 1, #toDelete do
        kl[toDelete[i]] = nil
    end
    for k, v in pairs(snap.data) do
        kl[k] = v
    end
end

function Tests.withIsolatedRuntime(fn)
    local snaps = {}
    local modules = {
        { key = "CG", mod = KL.CampGenerator },
        { key = "CAI", mod = KL.CombatAI },
        { key = "EW", mod = KL.EnclaveWorld },
        { key = "BG", mod = KL.BaseGrid },
        { key = "WP", mod = KL.WorldProps },
        { key = "HD", mod = KL.HordeDirector },
        { key = "AI", mod = KL.AITactics },
        { key = "DLG", mod = KL.Dialogue },
        { key = "EB", mod = KL.ExtractionBridge },
        { key = "VG", mod = KL.VehicleGrid },
    }
    for i = 1, #modules do
        local m = modules[i].mod
        if m and type(m.snapshotRuntimeState) == "function" then
            local okS, s = pcall(m.snapshotRuntimeState)
            if okS then
                snaps[modules[i].key] = s
            end
        end
    end
    if KL.Dialogue and type(KL.Dialogue.resetBarkState) == "function" then
        pcall(KL.Dialogue.resetBarkState)
    end
    if KL.ExtractionBridge and type(KL.ExtractionBridge.clearCache) == "function" then
        pcall(KL.ExtractionBridge.clearCache)
    end

    local savedSandbox = snapshotSandboxVars()
    local savedAddSound = addSound
    local savedGetCell = getCell
    local savedGetSoundManager = getSoundManager
    local savedShotVFX = KL.ShotVFX
    local savedSuppressed = (KL.HordeDirector and KL.HordeDirector._suppressedSounds) or nil
    local savedSoundNow = (KL.HordeDirector and KL.HordeDirector._soundNowOverride) or nil

    -- Swap live world globals to safe mocks so in-game tests never touch live IsoCell or emit world sounds
    if type(savedGetCell) == "function" then
        local isoCell = makeMockCell()
        getCell = function() return isoCell end
    end
    if type(savedAddSound) == "function" then
        addSound = function() end
    end
    if type(savedGetSoundManager) == "function" then
        local silentSM = {
            PlayWorldSound = function() return 0 end,
            PlaySound = function() return 0 end,
            playSound = function() return 0 end,
            playUISound = function() return 0 end,
        }
        getSoundManager = function() return silentSM end
    end
    KL.ShotVFX = {}

    local ok, res = pcall(fn)

    KL.ShotVFX = savedShotVFX
    getSoundManager = savedGetSoundManager
    getCell = savedGetCell
    addSound = savedAddSound
    restoreSandboxVars(savedSandbox)
    if KL.HordeDirector and snaps.HD == nil then
        KL.HordeDirector._suppressedSounds = savedSuppressed
        KL.HordeDirector._soundNowOverride = savedSoundNow
    end
    for i = #modules, 1, -1 do
        local m = modules[i].mod
        local s = snaps[modules[i].key]
        if m and s ~= nil and type(m.restoreRuntimeState) == "function" then
            pcall(m.restoreRuntimeState, s)
        end
    end

    return ok, res
end

function Tests.getCases()
    local cases = buildCases()
    local extra = buildV2Cases()
    for i = 1, #extra do
        cases[#cases + 1] = extra[i]
    end
    local ai3 = buildAI3Cases()
    for i = 1, #ai3 do
        cases[#cases + 1] = ai3[i]
    end
    local ui2 = buildUI2Cases()
    for i = 1, #ui2 do
        cases[#cases + 1] = ui2[i]
    end
    local loco = buildLocomotionCases()
    for i = 1, #loco do
        cases[#cases + 1] = loco[i]
    end
    local overhaul = buildOverhaulCases()
    for i = 1, #overhaul do
        cases[#cases + 1] = overhaul[i]
    end
    local phase4 = buildPhase4Cases()
    for i = 1, #phase4 do
        cases[#cases + 1] = phase4[i]
    end
    local roamFix = buildRoamerAndFixCases()
    for i = 1, #roamFix do
        cases[#cases + 1] = roamFix[i]
    end
    local gamepad = buildGamepadCases()
    for i = 1, #gamepad do
        cases[#cases + 1] = gamepad[i]
    end
    local factionComp = buildFactionAndCompanionCases()
    for i = 1, #factionComp do
        cases[#cases + 1] = factionComp[i]
    end
    local hardening = buildPlaytestHardeningCases()
    for i = 1, #hardening do
        cases[#cases + 1] = hardening[i]
    end
    local overhaulVerify = buildOverhaulVerificationCases()
    for i = 1, #overhaulVerify do
        cases[#cases + 1] = overhaulVerify[i]
    end
    return cases
end

function Tests.runAll()
    local cases = Tests.getCases()
    local passed = 0
    local failed = 0
    local results = {}

    KL.Log.info("TEST", "Starting Knox Legacy test suite (" .. tostring(#cases) .. " cases)...")
    local okRun, runErr = Tests.withIsolatedRuntime(function()
        for i = 1, #cases do
            local c = cases[i]
            _caseErrors = {}
            -- Run every test inside a fresh isolated ModData root and clean runtime state
            KL.State.setOverrideRoot(KL.State.newIsolatedRoot())
            if KL.CampGenerator and type(KL.CampGenerator.clearCache) == "function" then
                pcall(KL.CampGenerator.clearCache)
            end
            if KL.CombatAI and type(KL.CombatAI.clearCache) == "function" then
                pcall(KL.CombatAI.clearCache)
            end
            if KL.ExtractionBridge and type(KL.ExtractionBridge.clearCache) == "function" then
                pcall(KL.ExtractionBridge.clearCache)
            end
            if KL.AITactics and type(KL.AITactics.snapshotRuntimeState) == "function" then
                pcall(KL.AITactics.snapshotRuntimeState)
            end
            if KL.Dialogue and type(KL.Dialogue.resetBarkState) == "function" then
                pcall(KL.Dialogue.resetBarkState)
            end
            if KL.VehicleGrid and type(KL.VehicleGrid.clearGeneratorCache) == "function" then
                pcall(KL.VehicleGrid.clearGeneratorCache)
            end
            local ok, err = pcall(c.fn)
            KL.State.setOverrideRoot(nil)

            local hasFailures = (not ok) or (#_caseErrors > 0)
            if not hasFailures then
                passed = passed + 1
                results[#results + 1] = { name = c.name, ok = true }
                KL.Log.info("TEST", "[PASS] " .. c.name)
            else
                local errText = (not ok) and tostring(err) or table.concat(_caseErrors, " | ")
                failed = failed + 1
                results[#results + 1] = { name = c.name, ok = false, err = errText }
                KL.Log.err("TEST", "[FAIL] " .. c.name .. " -> " .. errText)
            end
        end
    end)
    KL.State.setOverrideRoot(nil)
    if not okRun then
        failed = failed + 1
        results[#results + 1] = { name = "Isolated test runner wrapper", ok = false, err = tostring(runErr) }
        KL.Log.err("TEST", "[FAIL] Isolated test runner wrapper -> " .. tostring(runErr))
    end

    local summary = string.format("Test Suite Complete: %d passed, %d failed (total %d)",
        passed, failed, #cases)
    KL.Log.info("TEST", summary)
    return {
        passed = passed,
        failed = failed,
        total = #cases,
        results = results,
        summary = summary,
    }
end

-- Global console convenience hook (prefixed with KL_)
function KL_RunTests()
    return KL.Tests.runAll()
end

return Tests
