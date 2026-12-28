-- KL_ExtractionBridge.lua
-- Soft-dependency extraction mod bridge with silent fallback and simulation
-- mode. Self-contained so alphabetical load before KL_Core.lua is safe.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.ExtractionBridge = KnoxLegacy.ExtractionBridge or {}

local KL = KnoxLegacy
local EB = KL.ExtractionBridge

EB.DEFAULT_SECTOR_ID = "KL_Sector_Muldraugh"
EB.DEFAULT_X = 10618
EB.DEFAULT_Y = 9312

EB.EXTERNAL_MOD_PATTERNS = {
    "wolfextraction",
    "knoxendgame",
    "extractionquest",
    "extractionmod",
    "zomboidextraction",
    "helicopterextraction",
}

EB.EXTERNAL_GLOBALS = {
    "WolfExtractionQuest",
    "KnoxEndgame",
    "ExtractionMod",
}

EB.EXTERNAL_MODDATA_KEYS = {
    "WolfExtractionQuest",
    "KnoxEndgame",
    "ExtractionMod",
    "WEQ_State",
}

-- Runtime-only diagnostics cache (never persisted to ModData)
local _runtime = {
    lastAvailable = false,
    lastExternalMod = nil,
    lastWarnHour = -999,
    lastRadioHour = -999,
}

-------------------------------------------------------------------------------
-- Self-Contained Helpers (safe before KL_Core.lua loads)
-------------------------------------------------------------------------------
local function getNowHour()
    if KL.Util and type(KL.Util.getGameHours) == "function" then
        local ok, hrs = pcall(KL.Util.getGameHours)
        if ok and type(hrs) == "number" then
            return hrs
        end
    end
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, hrs = pcall(function() return gt:getWorldAgeHours() end)
            if okH and type(hrs) == "number" then
                return hrs
            end
        end
    end
    return 0
end

local function clampVal(val, lo, hi)
    local n = tonumber(val) or 0
    if n < lo then
        return lo
    end
    if n > hi then
        return hi
    end
    return n
end

local function roundVal(val, decimals)
    local mult = 10 ^ (decimals or 0)
    return math.floor((tonumber(val) or 0) * mult + 0.5) / mult
end

local function logInfo(msg)
    if KL.Log and type(KL.Log.info) == "function" then
        pcall(KL.Log.info, "EXTRACT", msg)
    end
end

local function logWarn(msg)
    if KL.Log and type(KL.Log.warn) == "function" then
        pcall(KL.Log.warn, "EXTRACT", msg)
    end
end

local function broadcastRadio(category, message, sectorId, coords)
    if KL.Radio and type(KL.Radio.broadcast) == "function" then
        pcall(KL.Radio.broadcast, category, message, sectorId, coords)
    end
end

local function transmitState()
    if KL.State and type(KL.State.transmit) == "function" then
        pcall(KL.State.transmit)
    end
end

local function getPlayerCoords(playerObj)
    if not playerObj or type(playerObj.getX) ~= "function" or type(playerObj.getY) ~= "function" then
        return nil, nil
    end
    local okX, px = pcall(function() return playerObj:getX() end)
    local okY, py = pcall(function() return playerObj:getY() end)
    if okX and okY and type(px) == "number" and type(py) == "number" then
        return px, py
    end
    return nil, nil
end

local function getPlayerId(playerObj)
    if KL.Util and type(KL.Util.getPlayerId) == "function" then
        local ok, pid = pcall(KL.Util.getPlayerId, playerObj)
        if ok and type(pid) == "string" and pid ~= "" then
            return pid
        end
    end
    return "local_player"
end

local function getRootSafe()
    if KL.State and type(KL.State.getRoot) == "function" then
        local ok, root = pcall(KL.State.getRoot)
        if ok and type(root) == "table" then
            return root
        end
    end
    if type(KL._fallbackExtractionBridgeRoot) ~= "table" then
        KL._fallbackExtractionBridgeRoot = {}
    end
    return KL._fallbackExtractionBridgeRoot
end

local function ensureState()
    local root = getRootSafe()
    local st = root.extractionBridge
    if type(st) ~= "table" then
        st = {
            simulated = false,
            active = false,
            mode = "ABSENT",
            externalMod = nil,
            sectorId = EB.DEFAULT_SECTOR_ID,
            x = EB.DEFAULT_X,
            y = EB.DEFAULT_Y,
            powerBoost = false,
            alliedSupportCount = 0,
            heatSpikesSent = 0,
            lastPulseHour = -1,
            readinessPct = 0,
        }
        root.extractionBridge = st
    else
        st.simulated = (st.simulated == true)
        st.active = (st.active == true)
        if type(st.mode) ~= "string" or st.mode == "" then
            st.mode = st.simulated and "SIMULATED" or "ABSENT"
        end
        if type(st.sectorId) ~= "string" or st.sectorId == "" then
            st.sectorId = EB.DEFAULT_SECTOR_ID
        end
        st.x = tonumber(st.x) or EB.DEFAULT_X
        st.y = tonumber(st.y) or EB.DEFAULT_Y
        st.powerBoost = (st.powerBoost == true)
        st.alliedSupportCount = math.max(0, math.floor(tonumber(st.alliedSupportCount) or 0))
        st.heatSpikesSent = math.max(0, math.floor(tonumber(st.heatSpikesSent) or 0))
        st.lastPulseHour = tonumber(st.lastPulseHour) or -1
        st.readinessPct = clampVal(st.readinessPct or 0, 0, 100)
    end
    return st
end

local function getSectorInfo(sectorId)
    local sid = sectorId or EB.DEFAULT_SECTOR_ID
    local sec = nil
    if KL.Infrastructure and type(KL.Infrastructure.getSector) == "function" then
        local ok, found = pcall(KL.Infrastructure.getSector, sid)
        if ok and type(found) == "table" then
            sec = found
        end
    end
    local secName = (sec and type(sec.name) == "string" and sec.name ~= "") and sec.name or tostring(sid)
    local pwr = (sec and type(sec.power) == "table") and sec.power or nil
    local status = (pwr and type(pwr.status) == "string") and pwr.status or "OFFLINE"
    local tripped = (pwr and pwr.breakerTripped == true) or false
    local brownout = (pwr and pwr.brownoutActive == true) or false
    local powerOnline = (pwr ~= nil and status == "ONLINE" and not tripped)
    return sec, secName, powerOnline, status, brownout, tripped
end

local function resolveSectorAndCoords(sectorId, coords, st)
    local rx = st.x
    local ry = st.y
    local hasCoords = false
    if type(coords) == "table" then
        local cx = tonumber(coords.x)
        local cy = tonumber(coords.y)
        if cx ~= nil and cy ~= nil then
            rx = cx
            ry = cy
            hasCoords = true
        end
    end

    local rsid = nil
    if type(sectorId) == "string" and sectorId ~= "" then
        rsid = sectorId
    elseif hasCoords and KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function" then
        local ok, foundId = pcall(KL.Infrastructure.getSectorIdForCoords, rx, ry)
        if ok and type(foundId) == "string" and foundId ~= "" then
            rsid = foundId
        end
    end
    if not rsid then
        rsid = st.sectorId or EB.DEFAULT_SECTOR_ID
    end

    if (not hasCoords) and type(sectorId) == "string" and sectorId ~= "" then
        local sec = getSectorInfo(rsid)
        if sec then
            if type(sec.power) == "table" and tonumber(sec.power.x) and tonumber(sec.power.y) then
                rx = tonumber(sec.power.x)
                ry = tonumber(sec.power.y)
            elseif type(sec.water) == "table" and tonumber(sec.water.x) and tonumber(sec.water.y) then
                rx = tonumber(sec.water.x)
                ry = tonumber(sec.water.y)
            end
        end
    end

    return rsid, rx, ry
end

local function findAlliedEnclaves(preferredPlayerId)
    local enclaves = nil
    if KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function" then
        local ok, list = pcall(KL.NPCBrain.getEnclaves)
        if ok and type(list) == "table" then
            enclaves = list
        end
    end
    if type(enclaves) ~= "table" then
        local root = getRootSafe()
        enclaves = type(root.enclaves) == "table" and root.enclaves or {}
    end

    local keys = {}
    for k in pairs(enclaves) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)

    local count = 0
    local leadName = nil
    for i = 1, #keys do
        local enc = enclaves[keys[i]]
        if type(enc) == "table" then
            local tier = "NEUTRAL"
            if KL.Util and type(KL.Util.getBestEnclaveRelationTier) == "function" then
                local okT, best = pcall(KL.Util.getBestEnclaveRelationTier, enc, nil)
                if okT and type(best) == "string" then
                    tier = best
                end
            elseif KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function" then
                local okT, t = pcall(KL.NPCBrain.getRelationTier, enc, preferredPlayerId or "local_player")
                if okT and type(t) == "string" then
                    tier = t
                end
            elseif type(enc.relationships) == "table" then
                for _, score in pairs(enc.relationships) do
                    if (tonumber(score) or 0) >= 60 then
                        tier = "ALLIED"
                        break
                    end
                end
            end
            if tier == "ALLIED" then
                count = count + 1
                if not leadName then
                    leadName = tostring(enc.name or enc.id or "Allied Enclave")
                end
            end
        end
    end
    return count, leadName
end

local function matchExternalModId(rawId)
    if type(rawId) ~= "string" or rawId == "" then
        return nil
    end
    local cleaned = string.gsub(rawId, "^\\+", "")
    local lower = string.lower(cleaned)
    for i = 1, #EB.EXTERNAL_MOD_PATTERNS do
        if string.find(lower, EB.EXTERNAL_MOD_PATTERNS[i], 1, true) ~= nil then
            return cleaned
        end
    end
    return nil
end

local function checkExternalActive(modName)
    if type(modName) ~= "string" or modName == "" then
        return false
    end
    local candidate = _G and _G[modName] or nil
    if type(candidate) ~= "table" then
        for i = 1, #EB.EXTERNAL_GLOBALS do
            local g = _G and _G[EB.EXTERNAL_GLOBALS[i]] or nil
            if type(g) == "table" then
                candidate = g
                break
            end
        end
    end
    if type(candidate) == "table" then
        if candidate.active == true or candidate.extractionActive == true then
            return true
        end
        if type(candidate.isActive) == "function" then
            local ok, res = pcall(candidate.isActive)
            if ok and res == true then
                return true
            end
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Public API
-------------------------------------------------------------------------------
function EB.detectExternalMod()
    local available = false
    local modName = nil

    -- 1. Check activated PZ mods list if available
    if type(getActivatedMods) == "function" then
        local ok, mods = pcall(getActivatedMods)
        if ok and mods ~= nil then
            if type(mods.size) == "function" and type(mods.get) == "function" then
                local okSz, sz = pcall(function() return mods:size() end)
                if okSz and type(sz) == "number" then
                    for i = 0, sz - 1 do
                        local okGet, item = pcall(function() return mods:get(i) end)
                        if okGet then
                            local matched = matchExternalModId(item)
                            if matched then
                                available = true
                                modName = matched
                                break
                            end
                        end
                    end
                end
            elseif type(mods) == "table" then
                for i = 1, #mods do
                    local matched = matchExternalModId(mods[i])
                    if matched then
                        available = true
                        modName = matched
                        break
                    end
                end
            end
        end
    end

    -- 2. Check known global extraction mod namespaces
    if not available and type(_G) == "table" then
        for i = 1, #EB.EXTERNAL_GLOBALS do
            local key = EB.EXTERNAL_GLOBALS[i]
            local okG, tbl = pcall(function() return _G[key] end)
            if okG and type(tbl) == "table" then
                available = true
                modName = key
                break
            end
        end
    end

    -- 3. Check ModData keys without creating new entries
    if not available and type(ModData) == "table" then
        for i = 1, #EB.EXTERNAL_MODDATA_KEYS do
            local key = EB.EXTERNAL_MODDATA_KEYS[i]
            if type(ModData.exists) == "function" then
                local okEx, exists = pcall(ModData.exists, key)
                if okEx and exists == true then
                    available = true
                    modName = key
                    break
                end
            elseif type(ModData.get) == "function" then
                local okGet, val = pcall(ModData.get, key)
                if okGet and type(val) == "table" then
                    available = true
                    modName = key
                    break
                end
            end
        end
    end

    _runtime.lastAvailable = available
    _runtime.lastExternalMod = modName
    return available, modName
end

function EB.getStatus()
    local st = ensureState()
    local extAvail, extName = EB.detectExternalMod()
    st.externalMod = extName

    local extActive = extAvail and checkExternalActive(extName) or false
    if st.simulated then
        st.mode = "SIMULATED"
        st.active = true
    elseif extAvail then
        st.mode = "EXTERNAL"
        st.active = extActive
    else
        st.mode = "ABSENT"
        st.active = false
    end

    local _, secName, powerOnline = getSectorInfo(st.sectorId)
    st.powerBoost = powerOnline

    return {
        available = extAvail,
        active = st.active,
        simulated = st.simulated,
        mode = st.mode,
        externalMod = extName,
        sectorId = st.sectorId,
        sectorName = secName,
        x = st.x,
        y = st.y,
        powerBoost = st.powerBoost,
        alliedSupportCount = st.alliedSupportCount,
        heatSpikesSent = st.heatSpikesSent,
        lastPulseHour = st.lastPulseHour,
        readinessPct = st.readinessPct,
    }
end

function EB.setSimulationState(active, sectorId, coords)
    local st = ensureState()
    local extAvail, extName = EB.detectExternalMod()
    local isSim = (active == true)

    local rsid, rx, ry = resolveSectorAndCoords(sectorId, coords, st)
    st.sectorId = rsid
    st.x = rx
    st.y = ry
    st.simulated = isSim
    st.externalMod = extName

    local _, secName, powerOnline = getSectorInfo(st.sectorId)
    st.powerBoost = powerOnline

    if isSim then
        st.active = true
        st.mode = "SIMULATED"
        if st.readinessPct <= 0 then
            st.readinessPct = powerOnline and 25 or 10
        end
        logInfo(string.format("Extraction simulation ACTIVE in %s (%.0f, %.0f) [powerBoost=%s]",
            secName, st.x, st.y, tostring(st.powerBoost)))
    else
        st.mode = extAvail and "EXTERNAL" or "ABSENT"
        st.active = extAvail and checkExternalActive(extName) or false
        logInfo("Extraction simulation STOPPED (mode=" .. tostring(st.mode) .. ")")
    end

    transmitState()
    return EB.getStatus()
end

function EB.toggleSimulation(sectorId, coords)
    local st = ensureState()
    local nextActive = not (st.simulated == true and st.active == true)
    return EB.setSimulationState(nextActive, sectorId, coords)
end

local function runSynergyPulse(nowHour, ctx)
    local st = ensureState()
    local c = type(ctx) == "table" and ctx or {}
    local hour = tonumber(nowHour)
    if hour == nil then
        hour = getNowHour()
    end

    -- 1. Substation power evaluation
    local _, secName, powerOnline, powerStatus, brownoutActive, breakerTripped = getSectorInfo(st.sectorId)
    st.powerBoost = powerOnline

    if powerOnline then
        local gain = brownoutActive and 6 or 12
        st.readinessPct = clampVal(st.readinessPct + gain, 0, 100)
        if brownoutActive then
            local msg = string.format("EXTRACTION BROWNOUT WARNING: %s substation unstable - beacon charging slowed (%d%%).",
                secName, math.floor(st.readinessPct))
            logWarn(msg)
            broadcastRadio("EXTRACTION", msg, st.sectorId, { x = st.x, y = st.y })
            _runtime.lastWarnHour = hour
        end
    else
        st.readinessPct = clampVal(st.readinessPct - 5, 0, 100)
        local reason = breakerTripped and "TRIPPED" or tostring(powerStatus)
        local msg = string.format("EXTRACTION POWER ALERT: %s substation %s - relay running on backup battery (%d%%).",
            secName, reason, math.floor(st.readinessPct))
        logWarn(msg)
        broadcastRadio("EXTRACTION", msg, st.sectorId, { x = st.x, y = st.y })
        _runtime.lastWarnHour = hour
    end

    -- 2. Allied enclave radio cover chatter & support counter
    local playerId = c.playerId or (c.playerObj and getPlayerId(c.playerObj)) or "local_player"
    local alliedCount, leadName = findAlliedEnclaves(playerId)
    if alliedCount > 0 then
        st.alliedSupportCount = st.alliedSupportCount + 1
        local bonus = math.min(6, alliedCount * 2)
        st.readinessPct = clampVal(st.readinessPct + bonus, 0, 100)
        local coverMsg = string.format("ALLIED COVER (%d): %s holding flanking watch for extraction zone in %s (readiness %d%%).",
            alliedCount, tostring(leadName or "Allied Enclave"), secName, math.floor(st.readinessPct))
        broadcastRadio("EXTRACTION", coverMsg, st.sectorId, { x = st.x, y = st.y })
        _runtime.lastRadioHour = hour
    end

    -- 3. Horde heat spike & drift vector injection
    local heatAmt = st.powerBoost and 24 or 16
    if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
        pcall(KL.HordeDirector.addHeat, st.x, st.y, heatAmt, "extraction_beacon", 1)
        if type(KL.HordeDirector.computeMigrationVectors) == "function" then
            pcall(KL.HordeDirector.computeMigrationVectors)
        end
    end
    st.heatSpikesSent = st.heatSpikesSent + 1
    st.lastPulseHour = roundVal(hour, 2)

    transmitState()
    return EB.getStatus()
end

function EB.tick(gameHours, ctx)
    local st = ensureState()
    local status = EB.getStatus()
    if not status.active then
        return false, nil
    end
    local hour = tonumber(gameHours)
    if hour == nil then
        hour = getNowHour()
    end
    return runSynergyPulse(hour, ctx)
end

function EB.triggerPulse(playerObj)
    local st = ensureState()
    local px, py = getPlayerCoords(playerObj)
    if px ~= nil and py ~= nil and not st.active then
        local rsid, rx, ry = resolveSectorAndCoords(nil, { x = px, y = py }, st)
        st.sectorId = rsid
        st.x = rx
        st.y = ry
    end
    return runSynergyPulse(getNowHour(), {
        playerObj = playerObj,
        playerId = getPlayerId(playerObj),
        manualPulse = true,
    })
end

function EB.snapshotRuntimeState()
    return {
        lastAvailable = _runtime.lastAvailable,
        lastExternalMod = _runtime.lastExternalMod,
        lastWarnHour = _runtime.lastWarnHour,
        lastRadioHour = _runtime.lastRadioHour,
        fallbackRoot = KL._fallbackExtractionBridgeRoot,
    }
end

function EB.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    _runtime.lastAvailable = (snap.lastAvailable == true)
    _runtime.lastExternalMod = snap.lastExternalMod
    _runtime.lastWarnHour = tonumber(snap.lastWarnHour) or -999
    _runtime.lastRadioHour = tonumber(snap.lastRadioHour) or -999
    KL._fallbackExtractionBridgeRoot = snap.fallbackRoot
end

function EB.clearCache()
    _runtime.lastAvailable = false
    _runtime.lastExternalMod = nil
    _runtime.lastWarnHour = -999
    _runtime.lastRadioHour = -999
    KL._fallbackExtractionBridgeRoot = nil
end

return EB
