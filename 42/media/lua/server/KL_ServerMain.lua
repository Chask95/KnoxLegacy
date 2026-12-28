-- KL_ServerMain.lua
-- Authoritative lifecycle hooks for infrastructure ticking, staggered NPC
-- evaluation, horde heat-map updates, and world-sound ingestion.

require "KL_Core"
require "KL_Factions"
require "KL_Radio"
require "KL_Infrastructure"
require "KL_SurvivorVisuals"
require "KL_BaseGrid"
require "KL_WorldProps"
require "KL_HordeDirector"
require "KL_NPC_Dialogue"
require "KL_NPC_Brain"
require "KL_Raids"
require "KL_VehicleGrid"
require "KL_EnclaveWorld"
require "KL_ExtractionBridge"
require "KL_MultiplayerSync"

local KL = KnoxLegacy
KL.ServerMain = KL.ServerMain or {}
local _tickAccum = 0
local _npcTickAccum = 0
local _turretTickAccum = 0
local _initialized = false
local _autoTestRan = false
local _worldSoundThrottle = {}
-- Hours stamp of the last OnTick-driven EnclaveWorld sync (nil until OnTick runs)
local _lastTickSyncHour = nil

-- Forward declarations so the autotest hook can drive the periodic handlers
local onEveryOneMinute
local onEveryTenMinutes

local function collectOnlinePlayers()
    local list = {}
    if type(getOnlinePlayers) == "function" and KL.Util.isServerSide() then
        local ok, online = pcall(getOnlinePlayers)
        if ok and online ~= nil then
            local okSz, count = KL.Util.safeCall(online, "size")
            if okSz and type(count) == "number" then
                for i = 0, count - 1 do
                    local okP, pl = KL.Util.safeCall(online, "get", i)
                    if okP and pl ~= nil then
                        list[#list + 1] = pl
                    end
                end
                return list
            end
        end
    end
    local lp = (KL.Util and type(KL.Util.getLocalPlayer) == "function")
        and KL.Util.getLocalPlayer() or nil
    if lp then
        list[1] = lp
    end
    return list
end

local function bootstrapWorldImpl()
    if not KL or not KL.Util or type(KL.Util.isAuthoritative) ~= "function" or not KL.Util.isAuthoritative() then
        return
    end
    if KL.Infrastructure and type(KL.Infrastructure.init) == "function" then
        KL.Infrastructure.init()
    end
    if KL.Radio and type(KL.Radio.registerDynamicChannel) == "function" then
        pcall(KL.Radio.registerDynamicChannel)
    end
    local spawned = 0
    if KL.NPCBrain and type(KL.NPCBrain.seedInitialEnclaves) == "function" then
        spawned = KL.NPCBrain.seedInitialEnclaves() or 0
    end
    if spawned > 0 then
        KL.Log.info("SERVER", "Seeded " .. tostring(spawned) .. " initial survivor enclaves.")
    end
    local roamersSpawned = 0
    if KL.NPCBrain and type(KL.NPCBrain.seedRoamingSurvivors) == "function" then
        roamersSpawned = KL.NPCBrain.seedRoamingSurvivors() or 0
    end
    if roamersSpawned > 0 then
        KL.Log.info("SERVER", "Seeded " .. tostring(roamersSpawned) .. " scattered roaming faction survivors.")
    end
    if KL.State and type(KL.State.getRoot) == "function" then
        local root = KL.State.getRoot()
        if (tonumber(root.lastInfraHour) or 0) <= 0 then
            root.lastInfraHour = KL.Util.getGameHours()
        end
    end
    _initialized = true
    KL.Log.info("SERVER", "Knox Legacy server runtime ready (v" .. tostring(KL.VERSION or "2.2.0") .. ").")
end

local function bootstrapWorld()
    local ok, err = pcall(bootstrapWorldImpl)
    if not ok and KL and KL.Log and type(KL.Log.err) == "function" then
        KL.Log.err("SERVER", "bootstrapWorld failed: " .. tostring(err))
    end
end

local function runAutoTestIfEnabled(forceRun)
    if forceRun ~= true then
        if _autoTestRan or not KL.Util.isServerSide() then
            return false, "not_server_or_already_ran"
        end
        if type(getServerName) ~= "function" then
            return false, "no_server_name"
        end
        local okName, sName = pcall(getServerName)
        if not okName or sName ~= "kl_autotest" then
            return false, "server_name_mismatch"
        end
        _autoTestRan = true
    end
    if not _initialized then
        bootstrapWorld()
    end

    local runPostTicks = not (KL.State and KL.State._overrideRoot ~= nil)
    pcall(require, "KL_TestSuite")
    if KL.TestSuite and type(KL.TestSuite.runAll) == "function" then
        local okRun, passed, failed, total = pcall(KL.TestSuite.runAll)
        if okRun and type(passed) == "table" then
            local resTbl = passed
            passed = tonumber(resTbl.passed) or 0
            failed = tonumber(resTbl.failed) or 0
            total = tonumber(resTbl.total) or 0
        end
        if not okRun or type(passed) ~= "number" then
            print("=== KL_AUTOTEST_SUMMARY passed=0 failed=1 total=0 ERROR=" .. tostring(passed) .. " ===")
            return false, passed
        end
        if runPostTicks then
            pcall(onEveryOneMinute)
            pcall(onEveryTenMinutes)
        end
        print("=== KL_AUTOTEST_SUMMARY passed=" .. tostring(passed)
            .. " failed=" .. tostring(failed)
            .. " total=" .. tostring(total) .. " ===")
        return true, { passed = passed, failed = failed, total = total, via = "TestSuite" }
    end

    pcall(require, "KL_TestRunner")
    if KL.Tests and type(KL.Tests.runAll) == "function" then
        local okRun, res = pcall(KL.Tests.runAll)
        if not okRun or type(res) ~= "table" then
            print("=== KL_AUTOTEST_SUMMARY passed=0 failed=1 total=0 ERROR=" .. tostring(res) .. " ===")
            return false, res
        end
        if runPostTicks then
            pcall(onEveryOneMinute)
            pcall(onEveryTenMinutes)
        end
        print("=== KL_AUTOTEST_SUMMARY passed=" .. tostring(res.passed)
            .. " failed=" .. tostring(res.failed)
            .. " total=" .. tostring(res.total) .. " ===")
        return true, { passed = res.passed, failed = res.failed, total = res.total, via = "Tests" }
    end

    print("=== KL_AUTOTEST_SUMMARY passed=0 failed=1 total=0 ERROR=KL_TestSuite_and_Runner_missing ===")
    return false, "missing_test_runner"
end

KL.ServerMain.runAutoTestIfEnabled = runAutoTestIfEnabled

local function onEveryOneMinuteImpl()
    if not KL.Util.isAuthoritative() or not _initialized then
        return
    end
    local players = collectOnlinePlayers()
    -- Staggered enclave evaluation keeps frame pacing steady even with 50+ NPCs
    KL.NPCBrain.tickStaggered(10, players)
    -- OnTick already syncs EnclaveWorld every 20 ticks (advancing its spawn
    -- backoff clock by 20 per call); only fall back here if OnTick is idle.
    local nowHour = KL.Util.getGameHours()
    local tickIdle = (_lastTickSyncHour == nil) or ((nowHour - _lastTickSyncHour) > 0.1)
    if KL.EnclaveWorld and tickIdle then
        KL.EnclaveWorld.syncNearPlayers(players)
    end
    if KL.WorldProps and type(KL.WorldProps.syncNearPlayers) == "function" then
        pcall(KL.WorldProps.syncNearPlayers, players)
    end
    if KL.BaseGrid and type(KL.BaseGrid.hasTurrets) == "function" and KL.BaseGrid.hasTurrets()
        and type(KL.BaseGrid.tickTurrets) == "function" then
        pcall(KL.BaseGrid.tickTurrets, players)
    end
    if KL.VehicleGrid and #players > 0 then
        if type(KL.VehicleGrid.scanPlayerVehicles) == "function" then
            pcall(KL.VehicleGrid.scanPlayerVehicles, players)
        end
        if type(KL.VehicleGrid.syncGeneratorsWithGrid) == "function" then
            pcall(KL.VehicleGrid.syncGeneratorsWithGrid, players)
        end
    end
    for i = 1, #players do
        KL.Infrastructure.syncLoadedChunkForPlayer(players[i])
    end
end

local function onEveryTenMinutesImpl()
    if not KL.Util.isAuthoritative() or not _initialized then
        return
    end
    local root = KL.State.getRoot()
    local nowHour = KL.Util.getGameHours()
    local deltaHours = math.max(0.01, nowHour - (root.lastInfraHour or nowHour))
    if deltaHours > 4.0 then
        deltaHours = 0.17 -- clamp sudden time jumps on first tick
    end
    root.lastInfraHour = nowHour

    local players = collectOnlinePlayers()
    KL.Infrastructure.tickInfrastructure(deltaHours)
    KL.HordeDirector.tick(10, players)
    KL.Radio.tickCaravans(deltaHours)
    if KL.Radio and type(KL.Radio.tickDistressCalls) == "function" then
        pcall(KL.Radio.tickDistressCalls, deltaHours)
    end
    if KL.NPCBrain and type(KL.NPCBrain.tickFactionEvents) == "function" then
        pcall(KL.NPCBrain.tickFactionEvents, deltaHours)
    end
    if KL.Raids and type(KL.Raids.tickRaids) == "function" then
        pcall(KL.Raids.tickRaids, deltaHours, players)
    end
    if KL.Infrastructure and type(KL.Infrastructure.tickRegionalEvents) == "function" then
        pcall(KL.Infrastructure.tickRegionalEvents, deltaHours)
    end
    if KL.Raids and type(KL.Raids.checkAllianceStatus) == "function" then
        local pids = (KL.Util and type(KL.Util.collectKnownPlayerIds) == "function")
            and KL.Util.collectKnownPlayerIds(players)
            or { "local_player" }
        for i = 1, #pids do
            pcall(KL.Raids.checkAllianceStatus, pids[i])
        end
    end
    -- Base grid: uptime, perimeter alarms, floodlight deterrence, compound tiers
    if KL.BaseGrid and type(KL.BaseGrid.tick) == "function" then
        local okBg, errBg = pcall(KL.BaseGrid.tick, deltaHours, players)
        if not okBg then
            KL.Log.warn("SERVER", "BaseGrid tick failed: " .. tostring(errBg))
        elseif KL.Infrastructure and type(KL.Infrastructure.recalculateGridLoads) == "function" then
            pcall(KL.Infrastructure.recalculateGridLoads)
        end
    end
    -- Extraction mod synergy bridge (silent no-op when inactive)
    if KL.ExtractionBridge and type(KL.ExtractionBridge.tick) == "function" then
        local okEb, errEb = pcall(KL.ExtractionBridge.tick, nowHour, { deltaHours = deltaHours, players = players })
        if not okEb then
            KL.Log.warn("SERVER", "ExtractionBridge tick failed: " .. tostring(errEb))
        end
    end
    KL.NPCBrain.refreshAllRequests()

    if KL.Util.isServerSide() then
        KL.Sync.broadcastWorldDelta()
    end
end

onEveryOneMinute = function()
    local ok, err = pcall(onEveryOneMinuteImpl)
    if not ok then
        KL.Log.err("SERVER", "EveryOneMinute handler failed: " .. tostring(err))
    end
end

onEveryTenMinutes = function()
    local ok, err = pcall(onEveryTenMinutesImpl)
    if not ok then
        KL.Log.err("SERVER", "EveryTenMinutes handler failed: " .. tostring(err))
    end
end

local function onTick()
    if not KL.Util.isAuthoritative() or not _initialized then
        return
    end
    _npcTickAccum = _npcTickAccum + 1
    if _npcTickAccum >= 20 then
        _npcTickAccum = 0
        -- syncNearPlayers advances the EnclaveWorld spawn clock by 20 ticks per
        -- call, matching this 20-tick cadence, so no extra advanceTicks is needed.
        if KL.EnclaveWorld and type(KL.EnclaveWorld.syncNearPlayers) == "function" then
            local okSync, errSync = pcall(KL.EnclaveWorld.syncNearPlayers, collectOnlinePlayers())
            if not okSync then
                KL.Log.debug("SERVER", "EnclaveWorld sync failed: " .. tostring(errSync))
            end
            _lastTickSyncHour = KL.Util.getGameHours()
        end
    end
    _turretTickAccum = _turretTickAccum + 1
    if _turretTickAccum >= 40 then
        _turretTickAccum = 0
        if KL.BaseGrid and type(KL.BaseGrid.hasTurrets) == "function" and KL.BaseGrid.hasTurrets()
            and type(KL.BaseGrid.tickTurrets) == "function" then
            pcall(KL.BaseGrid.tickTurrets, collectOnlinePlayers())
        end
    end
    _tickAccum = _tickAccum + 1
    -- Coarse throttle: process a small zombie steering slice every 120 ticks
    if _tickAccum >= 120 then
        _tickAccum = 0
        if KL.HordeDirector and type(KL.HordeDirector.executeMigrationStep) == "function" then
            pcall(KL.HordeDirector.executeMigrationStep)
        end
    end
end

local function onWorldSound(x, y, z, radius, volume, source)
    if not KL.Util.isAuthoritative() or not _initialized then
        return
    end
    if KL.HordeDirector and type(KL.HordeDirector.isSuppressedWorldSound) == "function"
        and KL.HordeDirector.isSuppressedWorldSound(x, y) then
        return
    end
    if source ~= nil and type(instanceof) == "function" then
        local okZ, isZed = pcall(instanceof, source, "IsoZombie")
        if okZ and isZed == true then
            return
        end
        local okW, isWave = pcall(instanceof, source, "IsoWaveSignal")
        if okW and isWave == true then
            return
        end
    end
    local r = tonumber(radius) or 0
    local v = tonumber(volume) or 0
    if r < 65 or v < 40 then
        return
    end
    if KL.HordeDirector and type(KL.HordeDirector.worldToCell) == "function"
        and type(getTimestampMs) == "function" then
        local okT, nowMs = pcall(getTimestampMs)
        if okT and type(nowMs) == "number" then
            local cx, cy = KL.HordeDirector.worldToCell(x, y)
            local cKey = KL.HordeDirector.cellKey(cx, cy)
            local lastMs = _worldSoundThrottle[cKey]
            if lastMs ~= nil and (nowMs - lastMs) < 12000 then
                return
            end
            _worldSoundThrottle[cKey] = nowMs
        end
    end
    local heat = KL.Util.clamp((r + v) * 0.04, 1, 14)
    KL.HordeDirector.addHeat(x, y, heat, "world_sound", r >= 110 and 1 or 0)
    if r >= 100 then
        KL.NPCBrain.onGunshotHeard(x, y, r, nil)
    end
end

local function onZombieDead(zombie)
    if not KL.Util.isAuthoritative() or not _initialized then
        return
    end
    if KL.HordeDirector and type(KL.HordeDirector.onZombieKilled) == "function" then
        pcall(KL.HordeDirector.onZombieKilled, zombie)
    end
    if KL.Raids and type(KL.Raids.onRaiderKilled) == "function" then
        pcall(KL.Raids.onRaiderKilled, zombie)
    end
end

local function onSave()
    if not KL or not KL.Util or type(KL.Util.isAuthoritative) ~= "function" then
        return
    end
    local okAuth, isAuth = pcall(KL.Util.isAuthoritative)
    if okAuth and isAuth and KL.State and type(KL.State.transmit) == "function" then
        pcall(KL.State.transmit)
    end
end

if type(Events) == "table" then
    if Events.OnInitGlobalModData and type(Events.OnInitGlobalModData.Add) == "function" then
        Events.OnInitGlobalModData.Add(bootstrapWorld)
    end
    if Events.OnServerStarted and type(Events.OnServerStarted.Add) == "function" then
        Events.OnServerStarted.Add(bootstrapWorld)
        Events.OnServerStarted.Add(runAutoTestIfEnabled)
    end
    if Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(bootstrapWorld)
    end
    if Events.EveryOneMinute and type(Events.EveryOneMinute.Add) == "function" then
        Events.EveryOneMinute.Add(onEveryOneMinute)
    end
    if Events.EveryTenMinutes and type(Events.EveryTenMinutes.Add) == "function" then
        Events.EveryTenMinutes.Add(onEveryTenMinutes)
    end
    if Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(onTick)
    end
    if Events.OnWorldSound and type(Events.OnWorldSound.Add) == "function" then
        Events.OnWorldSound.Add(onWorldSound)
    end
    if Events.OnZombieDead and type(Events.OnZombieDead.Add) == "function" then
        Events.OnZombieDead.Add(onZombieDead)
    end
    if Events.OnSave and type(Events.OnSave.Add) == "function" then
        Events.OnSave.Add(onSave)
    end
end
