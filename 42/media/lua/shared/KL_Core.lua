-- KL_Core.lua
-- Shared namespace, sandbox config accessor, ring-buffer logger, Kahlua-safe
-- helpers, and ModData world-state manager for Knox Legacy.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.VERSION = "2.2.0"
KnoxLegacy.MOD_ID = "KnoxLegacy"
KnoxLegacy.MODDATA_KEY = "KL_WorldState"
KnoxLegacy.SCHEMA_VERSION = 6
KnoxLegacy.NET_MODULE = "KL_Net"

local KL = KnoxLegacy

-------------------------------------------------------------------------------
-- Config (safe SandboxVars reader with defaults matching sandbox-options.txt)
-------------------------------------------------------------------------------
KL.Config = KL.Config or {}

KL.Config.DEFAULTS = {
    EnclaveFrequency       = 3,     -- 1=Rare, 2=Low, 3=Normal, 4=High
    MaxActiveEnclaves      = 8,
    AIAggressiveness       = 1.0,
    EnableInferenceBridge  = false,
    RepairDifficulty       = 2,     -- 1=Forgiving, 2=Standard, 3=Hardcore
    GridWearMultiplier     = 1.0,
    HordeIntensity         = 1.0,
    HordeDecayRate         = 0.12,
    WeatherHordeFactor     = 1.0,
    AllowDebugMenu         = false,
    VerboseLogging         = false,
    EnableBrownouts        = true,
    EnableCaravans         = true,
    DeadZoneDays           = 3,
    LethalNpcCombat        = true,
    NpcAmmoScarcity        = 1.0,
}

function KL.Config.get(key)
    local sv = SandboxVars
    if type(sv) == "table" and type(sv.KnoxLegacy) == "table" then
        local prefixed = "KL_" .. tostring(key)
        if sv.KnoxLegacy[prefixed] ~= nil then
            return sv.KnoxLegacy[prefixed]
        end
        if sv.KnoxLegacy[key] ~= nil then
            return sv.KnoxLegacy[key]
        end
    end
    return KL.Config.DEFAULTS[key]
end

function KL.Config.getDifficultyMultiplier()
    local diff = KL.Config.get("RepairDifficulty")
    if diff == 1 then
        return 0.65
    elseif diff == 3 then
        return 1.5
    end
    return 1.0
end

-------------------------------------------------------------------------------
-- Logger (ring buffer + optional listener callback for live UI log panel)
-------------------------------------------------------------------------------
KL.Log = KL.Log or {}
KL.Log._entries = KL.Log._entries or {}
KL.Log._maxEntries = 200
KL.Log._listeners = KL.Log._listeners or {}

local function pushLog(level, category, message)
    local hours = 0
    if KL.Util and KL.Util.getGameHours then
        hours = KL.Util.getGameHours()
    end
    local entry = {
        time = math.floor(hours * 100) / 100,
        level = level,
        category = tostring(category or "CORE"),
        message = tostring(message or ""),
    }
    local buf = KL.Log._entries
    buf[#buf + 1] = entry
    if #buf > KL.Log._maxEntries then
        table.remove(buf, 1)
    end

    if level ~= "DEBUG" or KL.Config.get("VerboseLogging") then
        local line = "[KnoxLegacy][" .. level .. "][" .. entry.category .. "] " .. entry.message
        if print then
            print(line)
        end
    end

    for i = 1, #KL.Log._listeners do
        local fn = KL.Log._listeners[i]
        if type(fn) == "function" then
            pcall(fn, entry)
        end
    end
end

function KL.Log.info(category, message)
    pushLog("INFO", category, message)
end

function KL.Log.warn(category, message)
    pushLog("WARN", category, message)
end

function KL.Log.err(category, message)
    pushLog("ERROR", category, message)
end

function KL.Log.debug(category, message)
    if KL.Config.get("VerboseLogging") then
        pushLog("DEBUG", category, message)
    end
end

function KL.Log.getEntries()
    return KL.Log._entries
end

function KL.Log.clear()
    KL.Log._entries = {}
end

function KL.Log.addListener(fn)
    if type(fn) ~= "function" then
        return
    end
    for i = 1, #KL.Log._listeners do
        if KL.Log._listeners[i] == fn then
            return
        end
    end
    KL.Log._listeners[#KL.Log._listeners + 1] = fn
end

function KL.Log.removeListener(fn)
    for i = #KL.Log._listeners, 1, -1 do
        if KL.Log._listeners[i] == fn then
            table.remove(KL.Log._listeners, i)
        end
    end
end

-------------------------------------------------------------------------------
-- Utilities (Kahlua / Lua 5.1 safe)
-------------------------------------------------------------------------------
KL.Util = KL.Util or {}

local function kahluaUnpack(tbl, i, j)
    local up = unpack or table.unpack
    return up(tbl, i, j)
end

function KL.Util.clamp(val, lo, hi)
    local n = tonumber(val) or 0
    if n < lo then
        return lo
    end
    if n > hi then
        return hi
    end
    return n
end

function KL.Util.round(val, decimals)
    local mult = 10 ^ (decimals or 0)
    return math.floor((tonumber(val) or 0) * mult + 0.5) / mult
end

function KL.Util.dist2D(x1, y1, x2, y2)
    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
    return math.sqrt(dx * dx + dy * dy)
end

function KL.Util.deepCopy(orig, seen)
    if type(orig) ~= "table" then
        return orig
    end
    if seen and seen[orig] then
        return seen[orig]
    end
    local s = seen or {}
    local copy = {}
    s[orig] = copy
    for k, v in pairs(orig) do
        local ck = (type(k) == "table") and KL.Util.deepCopy(k, s) or k
        local cv = (type(v) == "table") and KL.Util.deepCopy(v, s) or v
        copy[ck] = cv
    end
    return copy
end

function KL.Util.safeCallFn(fn, ...)
    if type(fn) ~= "function" then
        return false, "not a function"
    end
    local args = { ... }
    return pcall(function()
        return fn(kahluaUnpack(args, 1, #args))
    end)
end

function KL.Util.atan2(y, x)
    local ny = tonumber(y) or 0
    local nx = tonumber(x) or 0
    if type(math.atan2) == "function" then
        return math.atan2(ny, nx)
    end
    if nx > 0 then
        return math.atan(ny / nx)
    elseif nx < 0 and ny >= 0 then
        return math.atan(ny / nx) + math.pi
    elseif nx < 0 and ny < 0 then
        return math.atan(ny / nx) - math.pi
    elseif nx == 0 and ny > 0 then
        return math.pi * 0.5
    elseif nx == 0 and ny < 0 then
        return -math.pi * 0.5
    end
    return 0
end

local function isLivingNpcEntity(obj)
    if not obj or type(obj.getModData) ~= "function" then
        return false
    end
    local ok, md = pcall(function() return obj:getModData() end)
    if ok and type(md) == "table" then
        if md.KL_IsLivingModel == true or md.KL_IsSurvivor == true then
            return true
        end
    end
    return false
end

-- Build 42.23 IsoPlayer.updateInternal2() overwrites IsoPlayer.instance = this
-- for living NPCs, so raw getPlayer() can return an NPC instead of the human.
-- Always check getSpecificPlayer(0) first and reject KL living NPC actors.
function KL.Util.getLocalPlayer()
    if type(getSpecificPlayer) == "function" then
        local okS, sp = pcall(getSpecificPlayer, 0)
        if okS and sp and not isLivingNpcEntity(sp) then
            return sp
        end
    end
    if type(getPlayer) == "function" then
        local okP, p = pcall(getPlayer)
        if okP and p and not isLivingNpcEntity(p) then
            return p
        end
    end
    return nil
end

function KL.Util.tableCount(tbl)
    if type(tbl) ~= "table" then
        return 0
    end
    local count = 0
    for _ in pairs(tbl) do
        count = count + 1
    end
    return count
end

function KL.Util.sortedKeys(tbl)
    local keys = {}
    if type(tbl) ~= "table" then
        return keys
    end
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return keys
end

function KL.Util.isServerSide()
    if type(isServer) == "function" then
        local ok, res = pcall(isServer)
        return ok and res == true
    end
    return false
end

function KL.Util.isClientSide()
    if type(isClient) == "function" then
        local ok, res = pcall(isClient)
        return ok and res == true
    end
    return false
end

function KL.Util.isAuthoritative()
    if KL.Util.isClientSide() then
        return false
    end
    return true
end

function KL.Util.isDebugAllowed(playerObj)
    local serverSide = KL.Util.isServerSide()
    if not serverSide then
        if type(isDebugEnabled) == "function" then
            local okD, resD = pcall(isDebugEnabled)
            if okD and resD == true then
                return true
            end
        end
        if type(isAdmin) == "function" then
            local okA, resA = pcall(isAdmin)
            if okA and resA == true then
                return true
            end
        end
    end
    if playerObj and type(playerObj.getAccessLevel) == "function" then
        local ok, level = pcall(function() return playerObj:getAccessLevel() end)
        if ok and type(level) == "string" and level ~= "" and string.lower(level) ~= "none" then
            return true
        end
    end
    if not serverSide and KL.Config.get("AllowDebugMenu") then
        return true
    end
    return false
end

local function checkMethodImpl(obj, methodName)
    return type(obj[methodName]) == "function"
end

local function invokeMethodImpl(obj, methodName, ...)
    local fn = obj[methodName]
    if type(fn) ~= "function" then
        return false, nil
    end
    return true, fn(obj, ...)
end

local function getFieldImpl(obj, fieldName)
    return obj[fieldName]
end

function KL.Util.hasMethod(obj, methodName)
    if obj == nil then
        return false
    end
    local ok, res = pcall(checkMethodImpl, obj, methodName)
    return ok and res == true
end

function KL.Util.safeCall(obj, methodName, ...)
    if obj == nil then
        return false, nil
    end
    local ok, found, res = pcall(invokeMethodImpl, obj, methodName, ...)
    if not ok or not found then
        return false, nil
    end
    return true, res
end

function KL.Util.safeField(obj, fieldName)
    if obj == nil then
        return false, nil
    end
    local ok, val = pcall(getFieldImpl, obj, fieldName)
    if not ok then
        return false, nil
    end
    return true, val
end

local function isGameServerFlag()
    if GameServer == nil then
        return false
    end
    local ok, flag = KL.Util.safeField(GameServer, "server")
    return ok and flag == true
end

function KL.Util.syncRemoveItem(container, item)
    if not container or not item then
        return false
    end
    if KL.State and KL.State._overrideRoot ~= nil then
        return false
    end
    local isMpServer = KL.Util.isServerSide() or isGameServerFlag()
    if isMpServer and type(sendRemoveItemFromContainer) == "function" then
        local ok = pcall(sendRemoveItemFromContainer, container, item)
        return ok
    end
    return false
end

function KL.Util.syncAddItem(container, item)
    if not container or not item then
        return false
    end
    if KL.State and KL.State._overrideRoot ~= nil then
        return false
    end
    local isMpServer = KL.Util.isServerSide() or isGameServerFlag()
    if isMpServer and type(sendAddItemToContainer) == "function" then
        local ok = pcall(sendAddItemToContainer, container, item)
        return ok
    end
    return false
end

local TIER_RANK = {
    HOSTILE  = 1,
    WARY     = 2,
    NEUTRAL  = 3,
    FRIENDLY = 4,
    ALLIED   = 5,
}

function KL.Util.getBestEnclaveRelationTier(enc, preferredPlayerId)
    if type(enc) ~= "table" then
        return "NEUTRAL", 0
    end
    local brain = KL.NPCBrain
    if preferredPlayerId ~= nil and preferredPlayerId ~= "" then
        if brain and type(brain.getRelationTier) == "function" then
            local tier = brain.getRelationTier(enc, preferredPlayerId)
            local score = (type(brain.getRelationScore) == "function")
                and brain.getRelationScore(enc, preferredPlayerId) or 0
            return tier, score
        end
    end

    local scoreToTier = (brain and type(brain.scoreToTier) == "function") and brain.scoreToTier or function(s)
        local n = tonumber(s) or 0
        if n <= -35 then return "HOSTILE"
        elseif n <= -10 then return "WARY"
        elseif n < 25 then return "NEUTRAL"
        elseif n < 60 then return "FRIENDLY"
        end
        return "ALLIED"
    end

    local bestTier = nil
    local bestRank = -1
    local bestScore = -1000
    if type(enc.relationships) == "table" then
        for _, rawScore in pairs(enc.relationships) do
            local s = tonumber(rawScore)
            if s ~= nil then
                local t = scoreToTier(s)
                local r = TIER_RANK[t] or 0
                if r > bestRank or (r == bestRank and s > bestScore) then
                    bestRank = r
                    bestTier = t
                    bestScore = s
                end
            end
        end
    end

    if bestTier == nil then
        local baseScore = tonumber(enc.baseTrust) or 0
        return scoreToTier(baseScore), baseScore
    end
    return bestTier, bestScore
end

function KL.Util.collectKnownPlayerIds(players)
    local seen = {}
    local list = {}
    local function addId(pid)
        if type(pid) == "string" and pid ~= "" and not seen[pid] then
            seen[pid] = true
            list[#list + 1] = pid
        end
    end

    if type(players) == "table" then
        for i = 1, #players do
            addId(KL.Util.getPlayerId(players[i]))
        end
    elseif KL.Util.isServerSide() and type(getOnlinePlayers) == "function" then
        local ok, online = pcall(getOnlinePlayers)
        if ok and online ~= nil then
            local okSz, count = KL.Util.safeCall(online, "size")
            if okSz and type(count) == "number" and count > 0 then
                for i = 0, count - 1 do
                    local okP, pl = KL.Util.safeCall(online, "get", i)
                    if okP and pl ~= nil then
                        addId(KL.Util.getPlayerId(pl))
                    end
                end
            end
        end
    end

    local root = KL.State and KL.State.getRoot and KL.State.getRoot() or nil
    if type(root) == "table" and type(root.enclaves) == "table" then
        for _, enc in pairs(root.enclaves) do
            if type(enc) == "table" and type(enc.relationships) == "table" then
                for pid in pairs(enc.relationships) do
                    addId(pid)
                end
            end
        end
    end

    if #list == 0 then
        addId("local_player")
    end
    return list
end

function KL.Util.getGameHours()
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getWorldAgeHours) == "function" then
            local ok2, hrs = pcall(function() return gt:getWorldAgeHours() end)
            if ok2 and type(hrs) == "number" then
                return hrs
            end
        end
    end
    return 0
end

function KL.Util.getPlayerId(playerObj)
    if not playerObj then
        return "local_player"
    end
    if type(playerObj.getUsername) == "function" then
        local ok, uname = pcall(function() return playerObj:getUsername() end)
        if ok and type(uname) == "string" and uname ~= "" then
            return uname
        end
    end
    if type(playerObj.getPlayerNum) == "function" then
        local ok, num = pcall(function() return playerObj:getPlayerNum() end)
        if ok and num ~= nil then
            return "player_" .. tostring(num)
        end
    end
    return "local_player"
end

function KL.Util.safeText(key, fallback)
    if type(getTextOrNull) == "function" then
        local ok, text = pcall(getTextOrNull, key)
        if ok and text and text ~= "" then
            return text
        end
    elseif type(getText) == "function" then
        local ok, text = pcall(getText, key)
        if ok and text and text ~= "" and text ~= key then
            return text
        end
    end
    return fallback or tostring(key)
end

-- Coarse random helper using ZombRand in-game or math.random in headless tests
function KL.Util.randInt(lo, hi)
    if hi <= lo then
        return lo
    end
    if type(ZombRand) == "function" then
        local ok, rv = pcall(ZombRand, hi - lo + 1)
        if ok and type(rv) == "number" then
            return lo + rv
        end
    end
    return math.random(lo, hi)
end

function KL.Util.randFloat(lo, hi)
    if hi <= lo then
        return lo
    end
    local r = nil
    if type(ZombRand) == "function" then
        local ok, rv = pcall(ZombRand, 10001)
        if ok and type(rv) == "number" then
            r = rv / 10000.0
        end
    end
    if r == nil then
        r = math.random()
    end
    return lo + r * (hi - lo)
end

-- Safe lookup of sector ID for world coordinates
function KL.Util.getSectorForCoords(x, y)
    if KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function" then
        return KL.Infrastructure.getSectorIdForCoords(x, y)
    end
    return nil
end

-------------------------------------------------------------------------------
-- Persistent World State (ModData-backed with in-memory fallback for tests)
-------------------------------------------------------------------------------
KL.State = KL.State or {}
KL.State._overrideRoot = nil

local function buildDefaultMilestones()
    return {
        totalGridUptimeHours = 0,
        peakSectorsOnline = 0,
        stationsRestored = 0,
        requestsCompleted = 0,
        wavesSurvived = 0,
        deadZonesEarned = 0,
        caravansCompleted = 0,
        sabotagesTriggered = 0,
        distressResolved = 0,
        skirmishesLogged = 0,
        raidsRepelled = 0,
        allianceFormed = false,
        unlocked = {},
    }
end

local function buildDefaultCompoundStats()
    return {
        supplyDrops = 0,
        highestTier = 0,
        baseUptimeHours = 0,
        turretKills = 0,
    }
end

local function buildDefaultRoot()
    return {
        schemaVersion = KL.SCHEMA_VERSION,
        onboardingShown = false,
        nextBaseNodeNum = 1,
        baseNodes = {},
        compoundStats = buildDefaultCompoundStats(),
        lastInfraHour = 0,
        lastHordeMinute = 0,
        lastEnclaveTick = 0,
        lastCaravanHour = 0,
        lastSkirmishHour = 0,
        lastRaidHour = 0,
        lastReinforceHour = -12,
        lastRegionalEventHour = 0,
        nextEnclaveNum = 1,
        nextAgentNum = 1,
        nextCaravanNum = 1,
        nextWaveNum = 1,
        nextDecoyNum = 1,
        nextDistressNum = 1,
        nextRaidNum = 1,
        nextReinforceNum = 1,
        infrastructure = {
            sectors = {},
        },
        enclaves = {},
        agents = {},
        radioFeed = {},
        caravans = {},
        distressCalls = {},
        activeEscorts = {},
        raids = {},
        reinforcements = {},
        regionalEvent = nil,
        factionMatrix = nil,
        milestones = buildDefaultMilestones(),
        hordeHeatMap = {
            cellSize = 150,
            cells = {},
            vectors = {},
            decoys = {},
            baffles = {},
            waves = {},
            sectorBurnout = {},
            lastDrift = nil,
            totalPulses = 0,
        },
    }
end

local _validatedRoot = nil

local function reconcileCounter(root, field, tbl, pattern)
    local nextNum = tonumber(root[field]) or 1
    if type(tbl) == "table" then
        for id in pairs(tbl) do
            local num = tonumber(string.match(tostring(id), pattern))
            if num and num >= nextNum then
                nextNum = num + 1
            end
        end
    end
    root[field] = nextNum
end

local function reconcileAllCounters(root)
    reconcileCounter(root, "nextBaseNodeNum", root.baseNodes, "^KL_Node_(%d+)$")
    reconcileCounter(root, "nextEnclaveNum", root.enclaves, "^KL_Enclave_(%d+)$")
    reconcileCounter(root, "nextAgentNum", root.agents, "^KL_Agent_(%d+)$")
    reconcileCounter(root, "nextCaravanNum", root.caravans, "^KL_Caravan_(%d+)$")
    reconcileCounter(root, "nextDistressNum", root.distressCalls, "^KL_Distress_(%d+)$")
    reconcileCounter(root, "nextRaidNum", root.raids, "^KL_Raid_(%d+)$")
    reconcileCounter(root, "nextReinforceNum", root.reinforcements, "(%d+)$")
    if type(root.hordeHeatMap) == "table" then
        reconcileCounter(root, "nextWaveNum", root.hordeHeatMap.waves, "^KL_Wave_(%d+)$")
        reconcileCounter(root, "nextDecoyNum", root.hordeHeatMap.decoys, "^KL_Decoy_(%d+)$")
    end
end

function KL.State.reconcileCounters(root)
    local target = root or KL.State.getRoot()
    if type(target) == "table" then
        reconcileAllCounters(target)
    end
end

-- v1-v4 -> v5: endgame base grid nodes and compound statistics. Existing
-- fields are left untouched; only missing v5 containers are created.
local function migrateToV5(root)
    if type(root.baseNodes) ~= "table" then
        root.baseNodes = {}
    end
    local cs = root.compoundStats
    if type(cs) ~= "table" then
        root.compoundStats = buildDefaultCompoundStats()
    else
        cs.supplyDrops = tonumber(cs.supplyDrops) or 0
        cs.highestTier = tonumber(cs.highestTier) or 0
        cs.baseUptimeHours = tonumber(cs.baseUptimeHours) or 0
        cs.turretKills = tonumber(cs.turretKills) or 0
    end
    -- Keep the node id counter ahead of any synced/imported node ids so a
    -- client or restored save never reuses an existing KL_Node_N id.
    reconcileCounter(root, "nextBaseNodeNum", root.baseNodes, "^KL_Node_(%d+)$")
end

function KL.State.ensureSchema(root)
    if type(root) ~= "table" then
        return buildDefaultRoot()
    end
    local prevVersion = tonumber(root.schemaVersion) or 1
    migrateToV5(root)
    if prevVersion < KL.SCHEMA_VERSION then
        root.migratedFromSchema = prevVersion
        if KL.Log and type(KL.Log.info) == "function" then
            KL.Log.info("STATE", "World state migrated from schema v" .. tostring(prevVersion)
                .. " to v" .. tostring(KL.SCHEMA_VERSION))
        end
    end
    root.schemaVersion = KL.SCHEMA_VERSION
    root.onboardingShown = (root.onboardingShown == true)
    root.lastInfraHour = tonumber(root.lastInfraHour) or 0
    root.lastHordeMinute = tonumber(root.lastHordeMinute) or 0
    root.lastEnclaveTick = tonumber(root.lastEnclaveTick) or 0
    root.lastCaravanHour = tonumber(root.lastCaravanHour) or 0
    root.lastSkirmishHour = tonumber(root.lastSkirmishHour) or 0
    root.lastRaidHour = tonumber(root.lastRaidHour) or 0
    if root.lastReinforceHour == nil then
        root.lastReinforceHour = -12
    else
        root.lastReinforceHour = tonumber(root.lastReinforceHour) or -12
    end
    root.lastRegionalEventHour = tonumber(root.lastRegionalEventHour) or 0
    root.nextEnclaveNum = tonumber(root.nextEnclaveNum) or 1
    root.nextAgentNum = tonumber(root.nextAgentNum) or 1
    root.nextCaravanNum = tonumber(root.nextCaravanNum) or 1
    root.nextWaveNum = tonumber(root.nextWaveNum) or 1
    root.nextDecoyNum = tonumber(root.nextDecoyNum) or 1
    root.nextDistressNum = tonumber(root.nextDistressNum) or 1
    root.nextRaidNum = tonumber(root.nextRaidNum) or 1
    root.nextReinforceNum = tonumber(root.nextReinforceNum) or 1
    if type(root.infrastructure) ~= "table" then
        root.infrastructure = { sectors = {} }
    end
    if type(root.infrastructure.sectors) ~= "table" then
        root.infrastructure.sectors = {}
    end
    if type(root.enclaves) ~= "table" then
        root.enclaves = {}
    end
    if type(root.agents) ~= "table" then
        root.agents = {}
    else
        for _, ag in pairs(root.agents) do
            if type(ag) == "table" and ag._lastHitByActor ~= nil then
                ag._lastHitByActor = nil
            end
        end
    end
    if type(root.radioFeed) ~= "table" then
        root.radioFeed = {}
    end
    if type(root.caravans) ~= "table" then
        root.caravans = {}
    end
    if type(root.distressCalls) ~= "table" then
        root.distressCalls = {}
    end
    if type(root.activeEscorts) ~= "table" then
        root.activeEscorts = {}
    else
        local staleEscortPids = {}
        for pid, agentId in pairs(root.activeEscorts) do
            local ag = (agentId ~= nil) and root.agents[agentId] or nil
            if type(ag) ~= "table" or ag.dead == true then
                staleEscortPids[#staleEscortPids + 1] = pid
                if type(ag) == "table" and ag.dead == true then
                    ag.escortPlayerId = nil
                end
            end
        end
        for i = 1, #staleEscortPids do
            root.activeEscorts[staleEscortPids[i]] = nil
        end
    end
    if type(root.raids) ~= "table" then
        root.raids = {}
    end
    if type(root.reinforcements) ~= "table" then
        root.reinforcements = {}
    end
    if root.regionalEvent ~= nil and type(root.regionalEvent) ~= "table" then
        root.regionalEvent = nil
    end
    if type(root.milestones) ~= "table" then
        root.milestones = buildDefaultMilestones()
    else
        local dm = buildDefaultMilestones()
        for k, v in pairs(dm) do
            if root.milestones[k] == nil then
                root.milestones[k] = v
            end
        end
        if type(root.milestones.unlocked) ~= "table" then
            root.milestones.unlocked = {}
        end
    end
    if type(root.hordeHeatMap) ~= "table" then
        root.hordeHeatMap = {
            cellSize = 150,
            cells = {},
            vectors = {},
            decoys = {},
            baffles = {},
            waves = {},
            sectorBurnout = {},
            lastDrift = nil,
            totalPulses = 0,
        }
    end
    if type(root.hordeHeatMap.cells) ~= "table" then
        root.hordeHeatMap.cells = {}
    end
    if type(root.hordeHeatMap.vectors) ~= "table" then
        root.hordeHeatMap.vectors = {}
    end
    if type(root.hordeHeatMap.decoys) ~= "table" then
        root.hordeHeatMap.decoys = {}
    end
    if type(root.hordeHeatMap.baffles) ~= "table" then
        root.hordeHeatMap.baffles = {}
    end
    if type(root.hordeHeatMap.waves) ~= "table" then
        root.hordeHeatMap.waves = {}
    end
    if type(root.hordeHeatMap.sectorBurnout) ~= "table" then
        root.hordeHeatMap.sectorBurnout = {}
    end
    root.hordeHeatMap.cellSize = tonumber(root.hordeHeatMap.cellSize) or 150
    root.hordeHeatMap.totalPulses = tonumber(root.hordeHeatMap.totalPulses) or 0
    if KL.Factions and type(KL.Factions.ensureMatrix) == "function" then
        KL.Factions.ensureMatrix(root)
    end
    reconcileAllCounters(root)
    return root
end

local function isRootValidated(tbl)
    if _validatedRoot ~= tbl or tbl.schemaVersion ~= KL.SCHEMA_VERSION then
        return false
    end
    if KL.Factions and type(KL.Factions.ensureMatrix) == "function" and type(tbl.factionMatrix) ~= "table" then
        return false
    end
    return true
end

function KL.State.getRoot()
    if KL.State._overrideRoot then
        if isRootValidated(KL.State._overrideRoot) then
            return KL.State._overrideRoot
        end
        local checked = KL.State.ensureSchema(KL.State._overrideRoot)
        KL.State._overrideRoot = checked
        _validatedRoot = checked
        return checked
    end
    if type(ModData) == "table" and type(ModData.getOrCreate) == "function" then
        local ok, data = pcall(ModData.getOrCreate, KL.MODDATA_KEY)
        if ok and type(data) == "table" then
            if isRootValidated(data) then
                return data
            end
            local checked = KL.State.ensureSchema(data)
            _validatedRoot = checked
            return checked
        end
    end
    if not KL.State._memRoot then
        KL.State._memRoot = buildDefaultRoot()
    end
    if isRootValidated(KL.State._memRoot) then
        return KL.State._memRoot
    end
    local checked = KL.State.ensureSchema(KL.State._memRoot)
    KL.State._memRoot = checked
    _validatedRoot = checked
    return checked
end

-- Used by the automated test runner to avoid mutating live saves.
function KL.State.setOverrideRoot(tbl)
    if tbl == nil then
        KL.State._overrideRoot = nil
        _validatedRoot = nil
    else
        local checked = KL.State.ensureSchema(tbl)
        KL.State._overrideRoot = checked
        _validatedRoot = checked
    end
end

function KL.State.newIsolatedRoot()
    return buildDefaultRoot()
end

function KL.State.exportSnapshot()
    local root = KL.State.getRoot()
    return KL.Util.deepCopy(root)
end

function KL.State.importSnapshot(snapshot)
    if type(snapshot) ~= "table" then
        return false, "invalid snapshot"
    end
    local clean = KL.State.ensureSchema(KL.Util.deepCopy(snapshot))
    local dest = KL.State.getRoot()
    for k in pairs(dest) do
        dest[k] = nil
    end
    for k, v in pairs(clean) do
        dest[k] = v
    end
    reconcileAllCounters(dest)
    _validatedRoot = dest
    return true
end

function KL.State.transmit()
    if KL.State._overrideRoot ~= nil then
        return
    end
    if KL.Util.isServerSide() and type(ModData) == "table" and type(ModData.transmit) == "function" then
        pcall(ModData.transmit, KL.MODDATA_KEY)
    end
end

-------------------------------------------------------------------------------
-- Persistent Legacy Milestones
-------------------------------------------------------------------------------
KL.Milestones = KL.Milestones or {}

KL.Milestones.BADGES = {
    {
        id = "first_spark",
        label = "First Spark",
        desc = "Restore any sector power substation or water pump to Stage 3/3.",
        check = function(m) return (m.stationsRestored or 0) >= 1 end,
        progress = function(m)
            return string.format("%d/1 stations", math.min(1, math.floor(tonumber(m.stationsRestored) or 0)))
        end,
    },
    {
        id = "regional_lineman",
        label = "Regional Lineman",
        desc = "Have 3 or more sectors powered online at the same time.",
        check = function(m) return (m.peakSectorsOnline or 0) >= 3 end,
        progress = function(m)
            return string.format("%d/3 sectors", math.min(3, math.floor(tonumber(m.peakSectorsOnline) or 0)))
        end,
    },
    {
        id = "knox_restored",
        label = "Knox Restored",
        desc = "Have all 6 Knox Country sectors powered online at the same time.",
        check = function(m) return (m.peakSectorsOnline or 0) >= 6 end,
        progress = function(m)
            return string.format("%d/6 sectors", math.min(6, math.floor(tonumber(m.peakSectorsOnline) or 0)))
        end,
    },
    {
        id = "trusted_envoy",
        label = "Trusted Envoy",
        desc = "Complete 3 enclave camp service requests to earn regional trust.",
        check = function(m) return (m.requestsCompleted or 0) >= 3 end,
        progress = function(m)
            return string.format("%d/3 requests", math.min(3, math.floor(tonumber(m.requestsCompleted) or 0)))
        end,
    },
    {
        id = "storm_breaker",
        label = "Storm Breaker",
        desc = "Survive 2 active horde migration waves triggered by grid heat or storms.",
        check = function(m) return (m.wavesSurvived or 0) >= 2 end,
        progress = function(m)
            return string.format("%d/2 waves", math.min(2, math.floor(tonumber(m.wavesSurvived) or 0)))
        end,
    },
    {
        id = "quiet_streets",
        label = "Quiet Streets",
        desc = "Keep a sector quiet long enough to earn a Dead Zone bonus.",
        check = function(m) return (m.deadZonesEarned or 0) >= 1 end,
        progress = function(m)
            return string.format("%d/1 dead zones", math.min(1, math.floor(tonumber(m.deadZonesEarned) or 0)))
        end,
    },
    {
        id = "trade_corridor",
        label = "Trade Corridor",
        desc = "Let 2 enclave supply caravans finish routes along powered sectors.",
        check = function(m) return (m.caravansCompleted or 0) >= 2 end,
        progress = function(m)
            return string.format("%d/2 caravans", math.min(2, math.floor(tonumber(m.caravansCompleted) or 0)))
        end,
    },
    {
        id = "long_watch",
        label = "7-Day Grid Uptime",
        desc = "Maintain active regional sector power for 168 cumulative in-game hours (7 days).",
        check = function(m) return (m.totalGridUptimeHours or 0) >= 168 end,
        progress = function(m)
            return string.format("%d/168h", math.min(168, math.floor(tonumber(m.totalGridUptimeHours) or 0)))
        end,
    },
    {
        id = "first_responder",
        label = "First Responder",
        desc = "Answer and resolve an enclave 94.6 MHz radio distress call.",
        check = function(m) return (m.distressResolved or 0) >= 1 end,
        progress = function(m)
            return string.format("%d/1 SOS calls", math.min(1, math.floor(tonumber(m.distressResolved) or 0)))
        end,
    },
    {
        id = "peacekeeper",
        label = "Peacekeeper",
        desc = "Witness or resolve an inter-enclave border skirmish in Knox Country.",
        check = function(m) return (m.skirmishesLogged or 0) >= 1 end,
        progress = function(m)
            return string.format("%d/1 skirmishes", math.min(1, math.floor(tonumber(m.skirmishesLogged) or 0)))
        end,
    },
    {
        id = "raid_breaker",
        label = "Raid Breaker",
        desc = "Repel a hostile raider assault on your base or an allied sector.",
        check = function(m) return (m.raidsRepelled or 0) >= 1 end,
        progress = function(m)
            return string.format("%d/1 raids", math.min(1, math.floor(tonumber(m.raidsRepelled) or 0)))
        end,
    },
    {
        id = "knox_alliance",
        label = "Knox Alliance",
        desc = "Power 4+ sectors online and ally with 3+ enclaves to form the Knox Alliance.",
        check = function(m) return m.allianceFormed == true end,
        progress = function(m)
            if m.allianceFormed == true then
                return "Formed"
            end
            local onSec = 0
            if KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function" then
                for sid in pairs(KL.Infrastructure.getSectors()) do
                    if KL.Infrastructure.isPowerOnline(sid) then
                        onSec = onSec + 1
                    end
                end
            end
            local allEnc = 0
            if KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function" then
                for _, enc in pairs(KL.NPCBrain.getEnclaves()) do
                    local bestTier = KL.Util.getBestEnclaveRelationTier(enc)
                    if bestTier == "ALLIED" then
                        allEnc = allEnc + 1
                    end
                end
            end
            return string.format("%d/4 sec, %d/3 ally", math.min(4, onSec), math.min(3, allEnc))
        end,
    },
    -- v2.0 compound badges (ids match KL_BaseGrid unlockMilestone calls)
    {
        id = "grid_tied_base",
        label = "Grid-Tied Base",
        desc = "Deploy a Base Grid Junction Box in a powered sector and bring it online.",
        check = function(m, root) return KL.Milestones.hasPoweredJunction(root) end,
        progress = function(m, root)
            local online = KL.Milestones.hasPoweredJunction(root)
                or (type(m.unlocked) == "table" and m.unlocked.grid_tied_base ~= nil)
            return online and "1/1 online" or "0/1 online"
        end,
    },
    {
        id = "knox_bastion",
        label = "Knox Bastion",
        desc = "Build a Base Grid compound to Tier 4 (Knox Bastion).",
        check = function(m, root) return KL.Milestones.getCompoundStat(root, "highestTier") >= 4 end,
        progress = function(m, root)
            return string.format("Tier %d/4", math.min(4, math.floor(KL.Milestones.getCompoundStat(root, "highestTier"))))
        end,
    },
    {
        id = "logistics_commander",
        label = "Logistics Commander",
        desc = "Call in 3 allied supply drops using a powered Supply Drop Beacon.",
        check = function(m, root) return KL.Milestones.getCompoundStat(root, "supplyDrops") >= 3 end,
        progress = function(m, root)
            return string.format("%d/3 drops", math.min(3, math.floor(KL.Milestones.getCompoundStat(root, "supplyDrops"))))
        end,
    },
    {
        id = "automated_bastion",
        label = "Automated Bastion",
        desc = "Score 5 zombie kills using powered Base Grid Auto-Turrets.",
        check = function(m, root) return KL.Milestones.getCompoundStat(root, "turretKills") >= 5 end,
        progress = function(m, root)
            return string.format("%d/5 turret kills", math.min(5, math.floor(KL.Milestones.getCompoundStat(root, "turretKills"))))
        end,
    },
}

function KL.Milestones.getCompoundStat(root, key)
    if type(root) ~= "table" or type(root.compoundStats) ~= "table" then
        return 0
    end
    return tonumber(root.compoundStats[key]) or 0
end

function KL.Milestones.hasPoweredJunction(root)
    if type(root) ~= "table" or type(root.baseNodes) ~= "table" then
        return false
    end
    for _, node in pairs(root.baseNodes) do
        if type(node) == "table" and node.nodeType == "JUNCTION_BOX"
            and node.active ~= false and node.enabled ~= false and node.powered == true then
            return true
        end
    end
    return false
end

function KL.Milestones.increment(metric, amount)
    local root = KL.State.getRoot()
    local m = root.milestones
    local delta = tonumber(amount) or 1
    m[metric] = (tonumber(m[metric]) or 0) + delta
    KL.Milestones.evaluateBadges()
    return m[metric]
end

function KL.Milestones.recordUptime(deltaHours, onlineSectors)
    local root = KL.State.getRoot()
    local m = root.milestones
    local dt = tonumber(deltaHours) or 0
    local cnt = tonumber(onlineSectors) or 0
    if cnt > 0 and dt > 0 then
        m.totalGridUptimeHours = KL.Util.round((tonumber(m.totalGridUptimeHours) or 0) + dt, 2)
    end
    if cnt > (tonumber(m.peakSectorsOnline) or 0) then
        m.peakSectorsOnline = cnt
    end
    KL.Milestones.evaluateBadges()
end

function KL.Milestones.evaluateBadges()
    local root = KL.State.getRoot()
    local m = root.milestones
    local newly = {}
    for i = 1, #KL.Milestones.BADGES do
        local b = KL.Milestones.BADGES[i]
        local okCheck, passed = pcall(b.check, m, root)
        if not m.unlocked[b.id] and okCheck and passed == true then
            m.unlocked[b.id] = {
                label = b.label,
                hour = KL.Util.getGameHours(),
            }
            newly[#newly + 1] = b.label
            KL.Log.info("LEGACY", "Milestone unlocked: " .. b.label)
        end
    end
    return newly
end

function KL.Milestones.getSummary(playerId)
    local root = KL.State.getRoot()
    local m = root.milestones
    local onlineSectors = 0
    if KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function" then
        for sid in pairs(KL.Infrastructure.getSectors()) do
            if KL.Infrastructure.isPowerOnline(sid) then
                onlineSectors = onlineSectors + 1
            end
        end
    end
    local alliedCount = 0
    local pid = playerId or "local_player"
    if KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function" then
        for _, enc in pairs(KL.NPCBrain.getEnclaves()) do
            if KL.NPCBrain.getRelationTier(enc, pid) == "ALLIED" then
                alliedCount = alliedCount + 1
            end
        end
    end
    local badges = {}
    for i = 1, #KL.Milestones.BADGES do
        local b = KL.Milestones.BADGES[i]
        local progStr = ""
        if type(b.progress) == "function" then
            local okP, resP = pcall(b.progress, m, root)
            if okP and type(resP) == "string" then
                progStr = resP
            end
        end
        badges[#badges + 1] = {
            id = b.id,
            label = b.label,
            desc = b.desc or "",
            progress = progStr,
            unlocked = (m.unlocked[b.id] ~= nil),
        }
    end
    return {
        onlineSectors = onlineSectors,
        totalSectors = KL.Util.tableCount(root.infrastructure.sectors),
        uptimeDays = KL.Util.round((m.totalGridUptimeHours or 0) / 24.0, 2),
        alliedEnclaves = alliedCount,
        stationsRestored = m.stationsRestored or 0,
        requestsCompleted = m.requestsCompleted or 0,
        wavesSurvived = m.wavesSurvived or 0,
        deadZonesEarned = m.deadZonesEarned or 0,
        caravansCompleted = m.caravansCompleted or 0,
        sabotagesTriggered = m.sabotagesTriggered or 0,
        distressResolved = m.distressResolved or 0,
        skirmishesLogged = m.skirmishesLogged or 0,
        raidsRepelled = m.raidsRepelled or 0,
        allianceFormed = m.allianceFormed == true,
        supplyDrops = KL.Milestones.getCompoundStat(root, "supplyDrops"),
        highestCompoundTier = KL.Milestones.getCompoundStat(root, "highestTier"),
        baseUptimeHours = KL.Milestones.getCompoundStat(root, "baseUptimeHours"),
        turretKills = KL.Milestones.getCompoundStat(root, "turretKills"),
        badges = badges,
    }
end

-------------------------------------------------------------------------------
-- Operations & 4-Stage Campaign Loop Status
-------------------------------------------------------------------------------
KL.Operations = KL.Operations or {}

function KL.Operations.getCompassDirection(dx, dy)
    local x = tonumber(dx) or 0
    local y = tonumber(dy) or 0
    local dist = math.sqrt(x * x + y * y)
    if dist < 8 then
        return "HERE"
    end
    local ns = ""
    local ew = ""
    if y < -dist * 0.38 then
        ns = "N"
    elseif y > dist * 0.38 then
        ns = "S"
    end
    if x > dist * 0.38 then
        ew = "E"
    elseif x < -dist * 0.38 then
        ew = "W"
    end
    local dir = ns .. ew
    if dir == "" then
        return (math.abs(x) >= math.abs(y)) and ((x >= 0) and "E" or "W") or ((y >= 0) and "S" or "N")
    end
    return dir
end

local function readOpsPlayerPos(playerObj)
    local p = playerObj
    if not p and KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        p = KL.Util.getLocalPlayer()
    end
    if p and type(p.getX) == "function" and type(p.getY) == "function" then
        local okX, px = pcall(function() return p:getX() end)
        local okY, py = pcall(function() return p:getY() end)
        if okX and okY and type(px) == "number" and type(py) == "number" then
            return p, px, py
        end
    end
    return p, nil, nil
end

function KL.Operations.getStatus(playerObj)
    local p, px, py = readOpsPlayerPos(playerObj)
    local playerId = KL.Util.getPlayerId(p)
    local root = KL.State.getRoot()
    local curSectorId = (px and py and KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function")
        and KL.Infrastructure.getSectorIdForCoords(px, py) or nil
    local sectors = (KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function")
        and KL.Infrastructure.getSectors() or {}
    local curSector = curSectorId and sectors[curSectorId] or nil
    local curSectorName = (curSector and curSector.name) or "Outskirts"

    local onlineSectors = 0
    local totalSectors = 0
    local nearestPower = nil
    local nearestWater = nil

    local function considerFacility(kind, sec, util)
        if not sec or not util or not util.x or not util.y then
            return
        end
        local fx, fy = tonumber(util.x) or 0, tonumber(util.y) or 0
        local dx = px and (fx - px) or 0
        local dy = py and (fy - py) or 0
        local dist = px and KL.Util.dist2D(px, py, fx, fy) or 0
        local isCurrent = (curSectorId ~= nil and sec.id == curSectorId)
        local status = util.breakerTripped and "TRIPPED" or tostring(util.status or "OFFLINE")
        local isOffline = (status == "OFFLINE" or status == "DEGRADED" or status == "TRIPPED")
        local rank = dist
        if isCurrent then
            rank = rank - 50000
        end
        if isOffline then
            rank = rank - 20000
        end
        local entry = {
            name = tostring(util.name or (sec.name .. " " .. kind)),
            sectorId = sec.id,
            sectorName = tostring(sec.name or sec.id),
            status = status,
            stage = tonumber(util.stage) or 0,
            integrity = tonumber(util.integrity) or 0,
            dist = math.floor(dist + 0.5),
            dir = px and KL.Operations.getCompassDirection(dx, dy) or "?",
            x = fx,
            y = fy,
            _rank = rank,
        }
        if kind == "power" then
            if not nearestPower or entry._rank < nearestPower._rank then
                nearestPower = entry
            end
        else
            if not nearestWater or entry._rank < nearestWater._rank then
                nearestWater = entry
            end
        end
    end

    local secIds = KL.Util.sortedKeys(sectors)
    for i = 1, #secIds do
        local sid = secIds[i]
        local sec = sectors[sid]
        if sec then
            totalSectors = totalSectors + 1
            if KL.Infrastructure and type(KL.Infrastructure.isPowerOnline) == "function"
                and KL.Infrastructure.isPowerOnline(sid) then
                onlineSectors = onlineSectors + 1
            end
            considerFacility("power", sec, sec.power)
            considerFacility("water", sec, sec.water)
        end
    end
    if nearestPower then nearestPower._rank = nil end
    if nearestWater then nearestWater._rank = nil end

    local enclaves = (KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function")
        and KL.NPCBrain.getEnclaves() or {}
    local totalEnclaves = 0
    local alliedEnclaves = 0
    local nearestEnclave = nil
    local encIds = KL.Util.sortedKeys(enclaves)
    for i = 1, #encIds do
        local enc = enclaves[encIds[i]]
        if enc then
            totalEnclaves = totalEnclaves + 1
            local tier = "NEUTRAL"
            if KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function" then
                tier = KL.NPCBrain.getRelationTier(enc, playerId)
            end
            if tier == "ALLIED" then
                alliedEnclaves = alliedEnclaves + 1
            end
            local ex = tonumber(enc.x) or 0
            local ey = tonumber(enc.y) or 0
            local dist = px and KL.Util.dist2D(px, py, ex, ey) or 0
            if not nearestEnclave or dist < nearestEnclave.dist then
                local archLabel = (KL.NPCBrain and type(KL.NPCBrain.getArchetypeLabel) == "function")
                    and KL.NPCBrain.getArchetypeLabel(enc) or tostring(enc.archetype or "Survivors")
                local reqSum = (enc.activeRequest and not enc.activeRequest.completed)
                    and tostring(enc.activeRequest.summary or "") or ""
                nearestEnclave = {
                    id = enc.id,
                    name = tostring(enc.name or enc.id),
                    archetype = archLabel,
                    tier = tier,
                    dist = math.floor(dist + 0.5),
                    dir = px and KL.Operations.getCompassDirection(ex - px, ey - py) or "?",
                    x = ex,
                    y = ey,
                    requestSummary = reqSum,
                }
            end
        end
    end

    local compound = {
        tier = 0,
        tierName = "Unfortified Camp",
        score = 0,
        totalNodes = 0,
        nextHint = "Craft & deploy a Base Grid Junction Box (+8 kW).",
    }
    if KL.BaseGrid and type(KL.BaseGrid.getCompoundSummary) == "function" and curSectorId then
        local okBg, sum = pcall(KL.BaseGrid.getCompoundSummary, curSectorId, playerId)
        if okBg and type(sum) == "table" then
            compound.tier = tonumber(sum.tier) or 0
            compound.tierName = tostring(sum.tierName or "Unfortified Camp")
            compound.score = tonumber(sum.score) or 0
            compound.totalNodes = tonumber(sum.totalNodes) or 0
            if compound.tier >= 4 then
                compound.nextHint = "Knox Bastion achieved! Keep turrets armed & grid online."
            elseif compound.tier >= 2 then
                compound.nextHint = "Add Alarms, Beacons, Turrets & Purifiers toward Tier IV."
            elseif compound.totalNodes > 0 then
                compound.nextHint = "Add a Floodlight Tower or Junction Box to hit Tier II."
            end
        end
    end

    local allianceTargetSectors = (KL.Raids and tonumber(KL.Raids.ALLIANCE_SECTORS)) or 4
    local allianceTargetEnclaves = (KL.Raids and tonumber(KL.Raids.ALLIANCE_ENCLAVES)) or 3
    local allianceFormed = (root.milestones and root.milestones.allianceFormed == true)
        or (onlineSectors >= allianceTargetSectors and alliedEnclaves >= allianceTargetEnclaves)

    local s1Done = (onlineSectors >= 1)
    local s2Done = (compound.tier >= 2)
    local s3Done = (alliedEnclaves >= 1)
    local s4Done = allianceFormed

    local pwrDetail = nearestPower
        and string.format("Nearest substation: %s (%s, %dt, %s, Stage %d/3)",
            nearestPower.name, nearestPower.dir, nearestPower.dist, nearestPower.status, nearestPower.stage)
        or "No utility substations initialized."
    local wtrDetail = nearestWater
        and string.format("Water pump: %s (%s, %dt, %s, Stage %d/3)",
            nearestWater.name, nearestWater.dir, nearestWater.dist, nearestWater.status, nearestWater.stage)
        or ""
    local encDetail = nearestEnclave
        and string.format("Nearest camp: %s [%s | %s] (%s, %dt)",
            nearestEnclave.name, nearestEnclave.archetype, nearestEnclave.tier, nearestEnclave.dir, nearestEnclave.dist)
        or "No survivor enclaves detected yet."

    local stages = {
        {
            num = 1,
            title = "Reclaim Sector Utilities",
            done = s1Done,
            progressText = string.format("%d/%d sectors online", onlineSectors, totalSectors),
            detailText = pwrDetail,
            subDetailText = wtrDetail,
        },
        {
            num = 2,
            title = "Fortify Base Grid Compound",
            done = s2Done,
            progressText = string.format("Tier %d/4 (%s, %d/100)", compound.tier, compound.tierName, math.floor(compound.score)),
            detailText = string.format("Nodes in %s: %d  |  %s", curSectorName, compound.totalNodes, compound.nextHint),
        },
        {
            num = 3,
            title = "Unite Survivor Enclaves",
            done = s3Done,
            progressText = string.format("%d/%d enclaves allied (%d total)", alliedEnclaves, allianceTargetEnclaves, totalEnclaves),
            detailText = encDetail,
        },
        {
            num = 4,
            title = "Knox Regional Alliance",
            done = s4Done,
            progressText = string.format("PWR %d/%d  |  ALLIED %d/%d",
                onlineSectors, allianceTargetSectors, alliedEnclaves, allianceTargetEnclaves),
            detailText = s4Done
                and "Victory milestone achieved! Hold sectors & defend against raids."
                or "Bring 4 power sectors online and ally with 3 enclaves to unite Knox Country.",
        },
    }

    local stage = 4
    local stageTitle = stages[4].title
    local nextStep = "Alliance Formed! Maintain the regional grid and defend Knox Country."
    if not s1Done then
        stage = 1
        stageTitle = stages[1].title
        if nearestPower then
            nextStep = string.format("Head %s (%d tiles) to %s and repair it to Stage 3/3 (or engage Fuel Override).",
                nearestPower.dir, nearestPower.dist, nearestPower.name)
        else
            nextStep = "Locate a sector substation and restore it to bring power online."
        end
    elseif not s2Done then
        stage = 2
        stageTitle = stages[2].title
        nextStep = compound.nextHint
    elseif not s3Done then
        stage = 3
        stageTitle = stages[3].title
        if nearestEnclave then
            nextStep = string.format("Visit %s (%s, %d tiles) - fulfill requests, trade, or answer 94.6 MHz SOS calls.",
                nearestEnclave.name, nearestEnclave.dir, nearestEnclave.dist)
        else
            nextStep = "Locate an enclave camp, trade supplies, and complete requests to earn ALLIED status."
        end
    elseif not s4Done then
        stage = 4
        stageTitle = stages[4].title
        nextStep = string.format("Expand the Alliance: power %d more sector(s) & ally %d more enclave(s).",
            math.max(0, allianceTargetSectors - onlineSectors),
            math.max(0, allianceTargetEnclaves - alliedEnclaves))
    end

    return {
        stage = stage,
        stageTitle = stageTitle,
        nextStep = nextStep,
        premise = "Rebuild Knox Country's power/water grid, fortify a Base Grid bastion, and unite enclaves into the Knox Regional Alliance.",
        currentSectorId = curSectorId,
        currentSectorName = curSectorName,
        onlineSectors = onlineSectors,
        totalSectors = totalSectors,
        alliedEnclaves = alliedEnclaves,
        totalEnclaves = totalEnclaves,
        allianceFormed = allianceFormed,
        allianceTargetSectors = allianceTargetSectors,
        allianceTargetEnclaves = allianceTargetEnclaves,
        nearestPower = nearestPower,
        nearestWater = nearestWater,
        nearestEnclave = nearestEnclave,
        compound = compound,
        stage1WaterDetail = wtrDetail,
        stages = stages,
    }
end

-- Live UI visualizer flags (client-local, never saved to ModData)
KL.DebugFlags = KL.DebugFlags or {
    showEnclaveOverlay = false,
    showHordeOverlay   = false,
    showSectorHUD      = true,
    lastOverlayRefresh = 0,
}

return KL
