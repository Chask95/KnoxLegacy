-- KL_BaseGrid.lua
-- Endgame player base-grid overhaul linking compounds directly to regional
-- power substations, perimeter defenses, and allied enclave supply logistics.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.BaseGrid = KnoxLegacy.BaseGrid or {}

local KL = KnoxLegacy
local BG = KL.BaseGrid

-------------------------------------------------------------------------------
-- Constants & Node Definitions
-------------------------------------------------------------------------------
BG.SUPPLY_DROP_COOLDOWN_HOURS = 24
BG.FLOODLIGHT_LINK_RADIUS = 45
BG.FLOODLIGHT_LIGHT_RADIUS = 18
BG.FLOODLIGHT_DETER_RADIUS = 24
BG.FLOODLIGHT_MAX_ZOMBIES_PER_TICK = 30
BG.ALARM_RADIUS = 45
BG.ALARM_SIREN_COOLDOWN_HOURS = 1.0
BG.ALARM_ALERT_DURATION_HOURS = 1.5
BG.ALARM_HOTSPOT_THRESHOLD = 28.0
BG.ALARM_SIREN_LURE_DIST = 160.0
BG.ALARM_SIREN_HEAT = 55.0
BG.TURRET_RANGE = 16
BG.TURRET_MAX_AMMO = 60
BG.TURRET_RELOAD_AMOUNT = 12
BG.TURRET_SCAN_LIMIT = 120
BG.PURIFIER_MAX_WATER = 100
BG.PURIFIER_USE_AMOUNT = 10
BG.PURIFIER_REFILL_PER_HOUR = 15
BG.COMFORT_RADIUS = 25
BG.BATTERY_MAINTAIN_RADIUS = 18

-- Higher priority nodes stay powered longest and are shed last during brownouts
BG.BROWNOUT_PRIORITY = {
    JUNCTION_BOX     = 100,
    AUTO_TURRET      = 90,
    PERIMETER_ALARM  = 75,
    SUPPLY_BEACON    = 55,
    WATER_PURIFIER   = 35,
    FLOODLIGHT_TOWER = 20,
}

BG.TURRET_AMMO_ITEMS = {
    { item = "Base.Bullets9mm",        count = 12, rounds = 12 },
    { item = "Base.ShotgunShells",     count = 12, rounds = 12 },
    { item = "Base.556Bullets",        count = 12, rounds = 12 },
    { item = "Base.Bullets9mmBox",     count = 1,  rounds = 12 },
    { item = "Base.ShotgunShellsBox",  count = 1,  rounds = 12 },
    { item = "Base.556Box",            count = 1,  rounds = 12 },
}

BG.NODE_TYPES = {
    JUNCTION_BOX = {
        item = "KnoxLegacy.KL_BaseJunctionBox",
        label = "Base Grid Junction Box",
        loadKw = 8,
        score = 25,
        maxCountForScore = 1,
    },
    FLOODLIGHT_TOWER = {
        item = "KnoxLegacy.KL_FloodlightTowerKit",
        label = "Perimeter Floodlight Tower",
        loadKw = 4,
        score = 18,
        maxCountForScore = 2,
    },
    PERIMETER_ALARM = {
        item = "KnoxLegacy.KL_PerimeterAlarmKit",
        label = "Perimeter Alarm Sensor",
        loadKw = 2,
        score = 15,
        maxCountForScore = 1,
    },
    SUPPLY_BEACON = {
        item = "KnoxLegacy.KL_SupplyDropBeacon",
        label = "Enclave Supply Drop Beacon",
        loadKw = 2,
        score = 14,
        maxCountForScore = 1,
    },
    AUTO_TURRET = {
        item = "KnoxLegacy.KL_AutoTurretKit",
        label = "Automated Perimeter Turret",
        loadKw = 6,
        score = 22,
        maxCountForScore = 2,
    },
    WATER_PURIFIER = {
        item = "KnoxLegacy.KL_WaterPurifierUnit",
        label = "Grid Water Purifier",
        loadKw = 3,
        score = 14,
        maxCountForScore = 1,
    },
}

BG.TIERS = {
    { tier = 0, name = "Unfortified Camp",    minScore = 0,  maxScore = 19,  heatMult = 1.0 },
    { tier = 1, name = "Outpost",             minScore = 20, maxScore = 44,  heatMult = 0.9 },
    { tier = 2, name = "Grid-Tied Safehouse", minScore = 45, maxScore = 69,  heatMult = 0.8 },
    { tier = 3, name = "Regional Stronghold", minScore = 70, maxScore = 89,  heatMult = 0.7 },
    { tier = 4, name = "Knox Bastion",        minScore = 90, maxScore = 100, heatMult = 0.6 },
}

-- Verified Build 42 supply drop loot pools keyed by enclave archetype
BG.SUPPLY_POOLS = {
    TECHNOCRAT = {
        base = {
            { type = "KnoxLegacy.KL_GridControlRelay", count = 1 },
            { type = "KnoxLegacy.KL_BreakerFusePack",  count = 1 },
            { type = "Base.ElectronicsScrap",          count = 3 },
            { type = "Base.ElectricWire",              count = 2 },
        },
        tier2 = { type = "KnoxLegacy.KL_ReinforcedConduit",     count = 1 },
        tier3 = { type = "KnoxLegacy.KL_VoltageRegulator",      count = 1 },
        tier4 = { type = "KnoxLegacy.KL_HeavyDutyTransformer",  count = 1 },
    },
    HOARDER = {
        base = {
            { type = "Base.Bullets9mmBox",             count = 1 },
            { type = "KnoxLegacy.KL_SignalFlarePack",  count = 1 },
            { type = "Base.ScrapMetal",                count = 3 },
        },
        tier2 = { type = "Base.Bullets9mmBox",             count = 1 },
        tier3 = { type = "KnoxLegacy.KL_AcousticDecoyBeacon", count = 1 },
        tier4 = { type = "KnoxLegacy.KL_FuelBypassKit",    count = 1 },
    },
    SCAVENGER = {
        base = {
            { type = "Base.TinnedBeans",               count = 2 },
            { type = "Base.Bandage",                   count = 2 },
            { type = "Base.Disinfectant",              count = 1 },
            { type = "KnoxLegacy.KL_IndustrialPumpSeal", count = 1 },
        },
        tier2 = { type = "Base.PopBottle",                 count = 2 },
        tier3 = { type = "KnoxLegacy.KL_WaterFiltrationCore", count = 1 },
        tier4 = { type = "KnoxLegacy.KL_GeneratorBaffleKit",  count = 1 },
    },
}

-- Runtime-only cache of active floodlight IsoLightSource handles (never persisted)
local _floodLights = {}

-------------------------------------------------------------------------------
-- Internal Helpers
-------------------------------------------------------------------------------
local function getNowHour()
    if KL.Util and type(KL.Util.getGameHours) == "function" then
        return tonumber(KL.Util.getGameHours()) or 0
    end
    return 0
end

local function roundVal(val, decimals)
    if KL.Util and type(KL.Util.round) == "function" then
        return KL.Util.round(val, decimals)
    end
    local mult = 10 ^ (decimals or 0)
    return math.floor((tonumber(val) or 0) * mult + 0.5) / mult
end

local function clampVal(val, lo, hi)
    if KL.Util and type(KL.Util.clamp) == "function" then
        return KL.Util.clamp(val, lo, hi)
    end
    local n = tonumber(val) or 0
    if n < lo then return lo end
    if n > hi then return hi end
    return n
end

local function dist2D(x1, y1, x2, y2)
    if KL.Util and type(KL.Util.dist2D) == "function" then
        return KL.Util.dist2D(x1, y1, x2, y2)
    end
    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
    return math.sqrt(dx * dx + dy * dy)
end

local function sortedKeys(tbl)
    if KL.Util and type(KL.Util.sortedKeys) == "function" then
        return KL.Util.sortedKeys(tbl)
    end
    local keys = {}
    if type(tbl) ~= "table" then
        return keys
    end
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    return keys
end

local function getPlayerId(playerObj)
    if KL.Util and type(KL.Util.getPlayerId) == "function" then
        return KL.Util.getPlayerId(playerObj)
    end
    return "local_player"
end

local function getPlayerCoords(playerObj)
    if not playerObj then
        return nil, nil, 0
    end
    if type(playerObj.getX) ~= "function" or type(playerObj.getY) ~= "function" then
        return nil, nil, 0
    end
    local okX, px = pcall(function() return playerObj:getX() end)
    local okY, py = pcall(function() return playerObj:getY() end)
    if not okX or not okY or type(px) ~= "number" or type(py) ~= "number" then
        return nil, nil, 0
    end
    local pz = 0
    if type(playerObj.getZ) == "function" then
        local okZ, z = pcall(function() return playerObj:getZ() end)
        if okZ and type(z) == "number" then
            pz = math.floor(z)
        end
    end
    return px, py, pz
end

local function getInventory(playerObj)
    if not playerObj or type(playerObj.getInventory) ~= "function" then
        return nil
    end
    local ok, inv = pcall(function() return playerObj:getInventory() end)
    if ok and inv then
        return inv
    end
    return nil
end

local function countInventoryItem(playerObj, fullType)
    local inv = getInventory(playerObj)
    if not inv then
        return 0
    end
    if type(inv.getCountTypeRecurse) == "function" then
        local ok, cnt = pcall(function() return inv:getCountTypeRecurse(fullType) end)
        if ok and type(cnt) == "number" then
            return cnt
        end
    end
    if type(inv.getItemCount) == "function" then
        local ok, cnt = pcall(function() return inv:getItemCount(fullType) end)
        if ok and type(cnt) == "number" then
            return cnt
        end
    end
    return 0
end

local function consumeInventoryItem(playerObj, fullType)
    local inv = getInventory(playerObj)
    if not inv then
        return false
    end
    if type(inv.getFirstTypeRecurse) == "function" then
        local okF, item = pcall(function() return inv:getFirstTypeRecurse(fullType) end)
        if okF and item and type(item.getContainer) == "function" then
            local okC, cont = pcall(function() return item:getContainer() end)
            if okC and cont and type(cont.Remove) == "function" then
                local okR = pcall(function() cont:Remove(item) end)
                if okR then
                    if KL.Util and type(KL.Util.syncRemoveItem) == "function" then
                        KL.Util.syncRemoveItem(cont, item)
                    end
                    return true
                end
            end
        end
    end
    if type(inv.RemoveOneOf) == "function" then
        local okR, res = pcall(function() return inv:RemoveOneOf(fullType) end)
        if okR and res ~= false then
            return true
        end
    end
    return false
end

local function addInventoryItem(playerObj, fullType, count)
    local inv = getInventory(playerObj)
    if not inv or type(inv.AddItem) ~= "function" then
        return 0
    end
    local qty = math.max(1, math.floor(tonumber(count) or 1))
    local added = 0
    for _ = 1, qty do
        local ok, addedItem = pcall(function() return inv:AddItem(fullType) end)
        if ok then
            added = added + 1
            if addedItem and KL.Util and type(KL.Util.syncAddItem) == "function" then
                KL.Util.syncAddItem(inv, addedItem)
            end
        end
    end
    return added
end

local function broadcastRadio(category, message, sectorId, coords)
    if KL.Radio and type(KL.Radio.broadcast) == "function" then
        pcall(KL.Radio.broadcast, category, message, sectorId, coords)
    end
end

local function logInfo(msg)
    if KL.Log and type(KL.Log.info) == "function" then
        KL.Log.info("BASEGRID", msg)
    end
end

local function logWarn(msg)
    if KL.Log and type(KL.Log.warn) == "function" then
        KL.Log.warn("BASEGRID", msg)
    end
end

local function transmitState()
    if KL.State and type(KL.State.transmit) == "function" then
        pcall(KL.State.transmit)
    end
end

local function recalculateInfraLoads()
    if KL.Infrastructure and type(KL.Infrastructure.recalculateGridLoads) == "function" then
        pcall(KL.Infrastructure.recalculateGridLoads)
    end
end

local function isSectorPowerOnline(sectorId)
    if not sectorId or not KL.Infrastructure then
        return false
    end
    if type(KL.Infrastructure.isPowerOnline) == "function" then
        local ok, on = pcall(KL.Infrastructure.isPowerOnline, sectorId)
        if ok then
            return on == true
        end
    end
    if type(KL.Infrastructure.getSector) == "function" then
        local ok, sec = pcall(KL.Infrastructure.getSector, sectorId)
        if ok and sec and sec.power then
            if sec.power.breakerTripped then
                return false
            end
            local st = sec.power.status
            return st == "ONLINE" or st == "DEGRADED" or st == "OVERRIDE"
        end
    end
    return false
end

local function getSectorName(sectorId)
    if sectorId and KL.Infrastructure and type(KL.Infrastructure.getSector) == "function" then
        local ok, sec = pcall(KL.Infrastructure.getSector, sectorId)
        if ok and sec and sec.name then
            return sec.name
        end
    end
    return tostring(sectorId or "Unknown Sector")
end

local function resolveSectorId(x, y, overrideSectorId)
    if type(overrideSectorId) == "string" and overrideSectorId ~= "" then
        return overrideSectorId
    end
    if KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function" then
        local ok, sid = pcall(KL.Infrastructure.getSectorIdForCoords, x, y)
        if ok and sid then
            return sid
        end
    end
    if KL.Util and type(KL.Util.getSectorForCoords) == "function" then
        local ok, sid = pcall(KL.Util.getSectorForCoords, x, y)
        if ok and sid then
            return sid
        end
    end
    return "KL_Sector_Muldraugh"
end

local function getEnclavesTable()
    if KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function" then
        local ok, encs = pcall(KL.NPCBrain.getEnclaves)
        if ok and type(encs) == "table" then
            return encs
        end
    end
    local root = BG.ensureState()
    if type(root.enclaves) == "table" then
        return root.enclaves
    end
    return {}
end

local function getEnclaveRelation(enc, playerId)
    if not enc then
        return "NEUTRAL", 0
    end
    local pid = playerId or "local_player"
    if KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function" then
        local okT, tier = pcall(KL.NPCBrain.getRelationTier, enc, pid)
        local score = 0
        if type(KL.NPCBrain.getRelationScore) == "function" then
            local okS, s = pcall(KL.NPCBrain.getRelationScore, enc, pid)
            if okS and type(s) == "number" then
                score = s
            end
        end
        if okT and type(tier) == "string" then
            return tier, score
        end
    end
    local score = tonumber(enc.baseTrust) or 0
    if type(enc.relationships) == "table" and enc.relationships[pid] ~= nil then
        score = tonumber(enc.relationships[pid]) or score
    end
    if score >= 60 then
        return "ALLIED", score
    elseif score >= 25 then
        return "FRIENDLY", score
    elseif score <= -35 then
        return "HOSTILE", score
    elseif score <= -10 then
        return "WARY", score
    end
    return "NEUTRAL", score
end

local function hasAlliedEnclaveInSector(sectorId, playerId)
    if not sectorId then
        return false
    end
    local enclaves = getEnclavesTable()
    for _, enc in pairs(enclaves) do
        if type(enc) == "table" and enc.sectorId == sectorId then
            local tier
            if playerId == nil and KL.Util and type(KL.Util.getBestEnclaveRelationTier) == "function" then
                tier = KL.Util.getBestEnclaveRelationTier(enc, nil)
            else
                tier = getEnclaveRelation(enc, playerId)
            end
            if tier == "ALLIED" then
                return true
            end
        end
    end
    return false
end

local function unlockMilestone(badgeId, label)
    local root = BG.ensureState()
    if type(root.milestones) ~= "table" then
        root.milestones = { unlocked = {} }
    end
    if type(root.milestones.unlocked) ~= "table" then
        root.milestones.unlocked = {}
    end
    if not root.milestones.unlocked[badgeId] then
        root.milestones.unlocked[badgeId] = {
            label = label,
            hour = roundVal(getNowHour(), 2),
        }
        if KL.Log and type(KL.Log.info) == "function" then
            KL.Log.info("LEGACY", "Milestone unlocked: " .. tostring(label))
        end
        if KL.Milestones and type(KL.Milestones.evaluateBadges) == "function" then
            pcall(KL.Milestones.evaluateBadges)
        end
        return true
    end
    return false
end

local function removeLampRecord(cell, rec)
    if type(rec) ~= "table" then
        return
    end
    local lightObj = rec.handle
    if lightObj == nil and cell and type(cell.getLightSourceAt) == "function" then
        local okGet, found = pcall(function()
            return cell:getLightSourceAt(rec.x, rec.y, rec.z)
        end)
        if okGet and found ~= nil then
            lightObj = found
        end
    end
    if lightObj ~= nil then
        if type(lightObj.setActive) == "function" then
            pcall(function() lightObj:setActive(false) end)
        end
        if cell and type(cell.removeLamppost) == "function" then
            pcall(function() cell:removeLamppost(lightObj) end)
        end
    end
end

local function syncFloodlightLamp(node)
    if not node or node.nodeType ~= "FLOODLIGHT_TOWER" then
        return
    end
    if type(getCell) ~= "function" then
        return
    end
    local okCell, cell = pcall(getCell)
    if not okCell or not cell then
        return
    end

    local shouldLight = (node.active ~= false and node.enabled ~= false and node.powered == true)
    local existing = _floodLights[node.id]

    if shouldLight and not existing then
        if type(cell.addLamppost) == "function" then
            local nx = math.floor(tonumber(node.x) or 0)
            local ny = math.floor(tonumber(node.y) or 0)
            local nz = math.floor(tonumber(node.z) or 0)
            local okAdd, handle = pcall(function()
                return cell:addLamppost(
                    nx, ny, nz,
                    0.95, 0.96, 0.88,
                    BG.FLOODLIGHT_LIGHT_RADIUS
                )
            end)
            if okAdd then
                _floodLights[node.id] = { x = nx, y = ny, z = nz, handle = handle }
            end
        end
    elseif (not shouldLight) and existing then
        removeLampRecord(cell, existing)
        _floodLights[node.id] = nil
    end
end

local function removeFloodlightLamp(nodeId)
    local existing = _floodLights[nodeId]
    if not existing then
        return
    end
    local cell = nil
    if type(getCell) == "function" then
        local okCell, c = pcall(getCell)
        if okCell and c then
            cell = c
        end
    end
    removeLampRecord(cell, existing)
    _floodLights[nodeId] = nil
end

local function getCompoundCenter(sectorId, fallbackX, fallbackY)
    local nodes = BG.getNodes()
    local sumX, sumY, count = 0, 0, 0
    for _, n in pairs(nodes) do
        if type(n) == "table" and n.active ~= false and n.sectorId == sectorId then
            sumX = sumX + (tonumber(n.x) or 0)
            sumY = sumY + (tonumber(n.y) or 0)
            count = count + 1
        end
    end
    if count > 0 then
        return sumX / count, sumY / count
    end
    return tonumber(fallbackX) or 0, tonumber(fallbackY) or 0
end

local function getSectorPowerState(sectorId)
    if not sectorId or not KL.Infrastructure or type(KL.Infrastructure.getSector) ~= "function" then
        return nil, nil
    end
    local ok, sec = pcall(KL.Infrastructure.getSector, sectorId)
    if ok and type(sec) == "table" and type(sec.power) == "table" then
        return sec, sec.power
    end
    return nil, nil
end

local function isIceStormSurgeActive()
    if KL.Infrastructure and type(KL.Infrastructure.getActiveRegionalEvent) == "function" then
        local ok, evt = pcall(KL.Infrastructure.getActiveRegionalEvent)
        if ok and type(evt) == "table" and evt.kind == "ICE_STORM_SURGE" then
            return true
        end
    end
    return false
end

local function isSectorInBrownout(sectorId)
    if not isSectorPowerOnline(sectorId) then
        return false, false, nil
    end
    local _, p = getSectorPowerState(sectorId)
    if not p then
        return false, false, nil
    end
    local iceSurge = isIceStormSurgeActive()
    local loadRatio = tonumber(p.loadRatio) or 0
    local inBrownout = (p.status == "DEGRADED")
        or (p.brownoutActive == true)
        or (p.brownoutFlicker == true)
        or (loadRatio > 1.0)
        or iceSurge
    return inBrownout, iceSurge, p
end

local function computeBrownoutBudgetKw(p, sectorNodes, iceSurge)
    local cap = tonumber(p and p.capacityKw) or 0
    if cap <= 0 then
        local st = p and p.status or "ONLINE"
        cap = (st == "ONLINE") and 100 or ((st == "DEGRADED") and 70 or 65)
    end
    local loadRatio = tonumber(p and p.loadRatio) or 0

    local effCap = math.min(cap, 75)
    if iceSurge then
        effCap = math.min(effCap, cap * 0.70)
    end
    if loadRatio > 1.0 then
        effCap = effCap / math.min(loadRatio, 1.5)
    end

    local feederBudget = math.floor(effCap * 0.24 + 0.5)
    if cap >= 50 then
        feederBudget = math.max(14, feederBudget)
    else
        feederBudget = math.max(6, feederBudget)
    end

    local totalDemand = 0
    local essentialDemand = 0
    local topNodeKw = 0
    for i = 1, #sectorNodes do
        local n = sectorNodes[i]
        local spec = BG.NODE_TYPES[n.nodeType]
        local kw = (spec and tonumber(spec.loadKw)) or 0
        totalDemand = totalDemand + kw
        if BG.getBrownoutPriority(n.nodeType) >= 75 then
            essentialDemand = essentialDemand + kw
        end
        if i == 1 then
            topNodeKw = kw
        end
    end

    local budgetKw = feederBudget
    if totalDemand > essentialDemand then
        local scaledCap = math.max(essentialDemand, math.floor(totalDemand * 0.65))
        if scaledCap < topNodeKw then
            scaledCap = topNodeKw
        end
        if scaledCap < budgetKw then
            budgetKw = scaledCap
        end
    end
    return budgetKw
end

function BG.getBrownoutPriority(nodeType)
    return tonumber(BG.BROWNOUT_PRIORITY[nodeType]) or 0
end

function BG.evaluateBrownoutShedding(optionalSectorId)
    local nodes = BG.getNodes()
    local keys = sortedKeys(nodes)
    local bySector = {}
    local shedCount = 0
    local poweredCount = 0

    for i = 1, #keys do
        local n = nodes[keys[i]]
        if type(n) == "table" then
            if not optionalSectorId or n.sectorId == optionalSectorId then
                if n.active == false or n.enabled == false then
                    n.brownoutShed = false
                    n.powered = false
                else
                    local sid = n.sectorId or "unknown"
                    if not bySector[sid] then
                        bySector[sid] = {}
                    end
                    local list = bySector[sid]
                    list[#list + 1] = n
                end
            end
        end
    end

    local sectorKeys = sortedKeys(bySector)
    for sIdx = 1, #sectorKeys do
        local sid = sectorKeys[sIdx]
        local list = bySector[sid]
        local online = isSectorPowerOnline(sid)
        if not online then
            for i = 1, #list do
                local n = list[i]
                n.brownoutShed = false
                n.powered = false
            end
        else
            local inBrownout, iceSurge, p = isSectorInBrownout(sid)
            if not inBrownout then
                for i = 1, #list do
                    local n = list[i]
                    n.brownoutShed = false
                    n.powered = true
                    poweredCount = poweredCount + 1
                end
            else
                table.sort(list, function(a, b)
                    local pa = BG.getBrownoutPriority(a.nodeType)
                    local pb = BG.getBrownoutPriority(b.nodeType)
                    if pa ~= pb then
                        return pa > pb
                    end
                    return tostring(a.id) < tostring(b.id)
                end)
                local budgetKw = computeBrownoutBudgetKw(p, list, iceSurge)
                local usedKw = 0
                for i = 1, #list do
                    local n = list[i]
                    local spec = BG.NODE_TYPES[n.nodeType]
                    local kw = (spec and tonumber(spec.loadKw)) or 0
                    if (usedKw + kw) <= budgetKw then
                        usedKw = usedKw + kw
                        n.brownoutShed = false
                        n.powered = true
                        poweredCount = poweredCount + 1
                    else
                        n.brownoutShed = true
                        n.powered = false
                        shedCount = shedCount + 1
                    end
                end
            end
        end
    end

    -- Re-evaluate cross-sector floodlight links (only for floodlights not shed)
    for i = 1, #keys do
        local n = nodes[keys[i]]
        if type(n) == "table" and n.nodeType == "FLOODLIGHT_TOWER" then
            if not optionalSectorId or n.sectorId == optionalSectorId then
                if n.active ~= false and n.enabled ~= false and n.brownoutShed ~= true and n.powered ~= true then
                    n.powered = BG.isNodePowered(n)
                    if n.powered then
                        poweredCount = poweredCount + 1
                    end
                end
                syncFloodlightLamp(n)
            end
        end
    end

    return {
        shedCount = shedCount,
        poweredCount = poweredCount,
    }
end

local function refreshSectorPowerCache(sectorId)
    BG.evaluateBrownoutShedding(sectorId)
end

local function evaluateCompoundMilestones(sectorId, playerId)
    local root = BG.ensureState()
    local summary = BG.getCompoundSummary(sectorId, playerId)
    if summary.tier > (tonumber(root.compoundStats.highestTier) or 0) then
        root.compoundStats.highestTier = summary.tier
    end
    if summary.tier >= 4 then
        unlockMilestone("knox_bastion", "Knox Bastion")
    end
    return summary
end

-------------------------------------------------------------------------------
-- State Initialization & Inspection API
-------------------------------------------------------------------------------
function BG.ensureState()
    local root
    if KL.State and type(KL.State.getRoot) == "function" then
        root = KL.State.getRoot()
    else
        KL._fallbackRoot = KL._fallbackRoot or {}
        root = KL._fallbackRoot
    end
    if type(root.baseNodes) ~= "table" then
        root.baseNodes = {}
    end
    if type(root.compoundStats) ~= "table" then
        root.compoundStats = {
            supplyDrops = 0,
            highestTier = 0,
            baseUptimeHours = 0,
        }
    else
        root.compoundStats.supplyDrops = tonumber(root.compoundStats.supplyDrops) or 0
        root.compoundStats.highestTier = tonumber(root.compoundStats.highestTier) or 0
        root.compoundStats.baseUptimeHours = tonumber(root.compoundStats.baseUptimeHours) or 0
    end
    root.nextBaseNodeNum = tonumber(root.nextBaseNodeNum) or 1
    return root
end

function BG.getTierForScore(score)
    local s = clampVal(score, 0, 100)
    local matched = BG.TIERS[1]
    for i = 1, #BG.TIERS do
        local entry = BG.TIERS[i]
        if s >= entry.minScore then
            matched = entry
        end
    end
    return matched
end

function BG.getNodes()
    local root = BG.ensureState()
    return root.baseNodes
end

function BG.getNode(nodeId)
    if not nodeId then
        return nil
    end
    local nodes = BG.getNodes()
    return nodes[nodeId]
end

function BG.findNearestNode(x, y, maxDist, optionalType)
    local limit = tonumber(maxDist) or 45
    local px = tonumber(x) or 0
    local py = tonumber(y) or 0
    local nodes = BG.getNodes()
    local keys = sortedKeys(nodes)
    local bestNode = nil
    local bestDist = limit

    for i = 1, #keys do
        local n = nodes[keys[i]]
        if type(n) == "table" and n.active ~= false then
            if not optionalType or optionalType == "" or n.nodeType == optionalType then
                local d = dist2D(px, py, n.x, n.y)
                if d <= bestDist then
                    bestDist = d
                    bestNode = n
                end
            end
        end
    end
    return bestNode, bestNode and bestDist or nil
end

function BG.isNodePowered(node)
    if type(node) ~= "table" or node.active == false or node.enabled == false then
        return false
    end
    if node.brownoutShed == true then
        return false
    end
    if node.nodeType == "FLOODLIGHT_TOWER" then
        if isSectorPowerOnline(node.sectorId) then
            return true
        end
        local nodes = BG.getNodes()
        for _, other in pairs(nodes) do
            if type(other) == "table"
                and other.id ~= node.id
                and other.nodeType == "JUNCTION_BOX"
                and other.active ~= false
                and other.enabled ~= false
                and other.brownoutShed ~= true
                and isSectorPowerOnline(other.sectorId) then
                if dist2D(node.x, node.y, other.x, other.y) <= BG.FLOODLIGHT_LINK_RADIUS then
                    return true
                end
            end
        end
        return false
    end
    return isSectorPowerOnline(node.sectorId)
end

function BG.getActiveAlertForSector(sectorId)
    if not sectorId then
        return nil
    end
    local nowHour = getNowHour()
    local nodes = BG.getNodes()
    local keys = sortedKeys(nodes)
    for i = 1, #keys do
        local n = nodes[keys[i]]
        if type(n) == "table"
            and n.active ~= false
            and n.nodeType == "PERIMETER_ALARM"
            and n.sectorId == sectorId
            and type(n.activeAlertText) == "string"
            and n.activeAlertText ~= ""
            and (tonumber(n.alertExpiresHour) or 0) > nowHour then
            return n.activeAlertText
        end
    end
    return nil
end

function BG.getCompoundSummary(sectorId, playerId)
    BG.ensureState()
    local sid = sectorId
    local pid = playerId
    local nodes = BG.getNodes()
    local nowHour = getNowHour()

    local nodeCounts = {
        JUNCTION_BOX = 0,
        FLOODLIGHT_TOWER = 0,
        PERIMETER_ALARM = 0,
        SUPPLY_BEACON = 0,
        AUTO_TURRET = 0,
        WATER_PURIFIER = 0,
    }
    local activeCounts = {
        JUNCTION_BOX = 0,
        FLOODLIGHT_TOWER = 0,
        PERIMETER_ALARM = 0,
        SUPPLY_BEACON = 0,
        AUTO_TURRET = 0,
        WATER_PURIFIER = 0,
    }

    local totalNodes = 0
    local poweredNodes = 0
    local shedNodes = 0
    local uptimeHours = 0
    local nextDropReadyInHours = nil
    local turretAmmo = 0
    local turretKills = 0
    local purifierWater = 0

    for _, n in pairs(nodes) do
        if type(n) == "table" and n.active ~= false and n.sectorId == sid then
            totalNodes = totalNodes + 1
            local nt = n.nodeType
            if nodeCounts[nt] ~= nil then
                nodeCounts[nt] = nodeCounts[nt] + 1
            end
            local isEnabled = (n.enabled ~= false)
            if isEnabled and activeCounts[nt] ~= nil then
                activeCounts[nt] = activeCounts[nt] + 1
            end
            if BG.isNodePowered(n) then
                poweredNodes = poweredNodes + 1
            elseif n.brownoutShed == true then
                shedNodes = shedNodes + 1
            end
            if nt == "JUNCTION_BOX" then
                local up = tonumber(n.uptimeHours) or 0
                if up > uptimeHours then
                    uptimeHours = up
                end
            elseif nt == "AUTO_TURRET" then
                turretAmmo = turretAmmo + (tonumber(n.ammo) or 0)
                turretKills = turretKills + (tonumber(n.kills) or 0)
            elseif nt == "WATER_PURIFIER" then
                purifierWater = purifierWater + (tonumber(n.waterUnits) or 0)
            elseif nt == "SUPPLY_BEACON" then
                local lastDrop = tonumber(n.lastDropHour)
                if lastDrop == nil then
                    lastDrop = -BG.SUPPLY_DROP_COOLDOWN_HOURS
                end
                local rem = math.max(0, BG.SUPPLY_DROP_COOLDOWN_HOURS - (nowHour - lastDrop))
                rem = roundVal(rem, 1)
                if nextDropReadyInHours == nil or rem < nextDropReadyInHours then
                    nextDropReadyInHours = rem
                end
            end
        end
    end

    local powerOnline = isSectorPowerOnline(sid)
    local alliedLocal = hasAlliedEnclaveInSector(sid, pid)

    local score = 0
    for nt, spec in pairs(BG.NODE_TYPES) do
        local cnt = activeCounts[nt] or 0
        local capped = math.min(cnt, spec.maxCountForScore or 1)
        score = score + (capped * (spec.score or 0))
    end
    if powerOnline then
        score = score + 10
    end
    if alliedLocal then
        score = score + 10
    end
    score = clampVal(score, 0, 100)

    local tierObj = BG.getTierForScore(score)
    local activeAlert = BG.getActiveAlertForSector(sid)

    return {
        sectorId = sid,
        score = score,
        tier = tierObj.tier,
        tierName = tierObj.name,
        heatMultiplier = tierObj.heatMult,
        nodeCounts = nodeCounts,
        totalNodes = totalNodes,
        poweredNodes = poweredNodes,
        shedNodes = shedNodes,
        uptimeHours = roundVal(uptimeHours, 2),
        nextDropReadyInHours = nextDropReadyInHours,
        activeAlert = activeAlert,
        powerOnline = powerOnline,
        alliedLocal = alliedLocal,
        turretAmmo = math.floor(turretAmmo),
        turretKills = math.floor(turretKills),
        purifierWater = math.floor(purifierWater),
    }
end

function BG.getHeatMultiplier(sectorId, playerId)
    if not sectorId then
        return 1.0
    end
    local summary = BG.getCompoundSummary(sectorId, playerId)
    return summary and summary.heatMultiplier or 1.0
end

function BG.getTotalLoadKwForSector(sectorId)
    if not sectorId or not isSectorPowerOnline(sectorId) then
        return 0
    end
    local nodes = BG.getNodes()
    local totalKw = 0
    for _, n in pairs(nodes) do
        if type(n) == "table"
            and n.active ~= false
            and n.enabled ~= false
            and n.sectorId == sectorId then
            local spec = BG.NODE_TYPES[n.nodeType]
            if spec and spec.loadKw then
                totalKw = totalKw + tonumber(spec.loadKw)
            end
        end
    end
    return math.floor(totalKw)
end

-------------------------------------------------------------------------------
-- Deployment, Removal & Toggling
-------------------------------------------------------------------------------
function BG.deployNode(playerObj, nodeType, x, y, z, options)
    local spec = BG.NODE_TYPES[nodeType]
    if not spec then
        return false, "invalid_node_type"
    end

    local opts = (type(options) == "table") and options or {}
    local skipConsume = (opts.skipConsume == true)

    if not skipConsume then
        if not playerObj then
            return false, "no_player"
        end
        local have = countInventoryItem(playerObj, spec.item)
        if have < 1 then
            return false, "missing_item:" .. spec.item
        end
        if not consumeInventoryItem(playerObj, spec.item) then
            return false, "consume_failed:" .. spec.item
        end
    end

    local px, py, pz = getPlayerCoords(playerObj)
    local nx = math.floor(tonumber(x) or px or 0)
    local ny = math.floor(tonumber(y) or py or 0)
    local nz = math.floor(tonumber(z) or pz or 0)
    local sectorId = resolveSectorId(nx, ny, opts.sectorId)

    local root = BG.ensureState()
    local num = root.nextBaseNodeNum or 1
    root.nextBaseNodeNum = num + 1
    local nodeId = "KL_Node_" .. tostring(num)
    local nowHour = getNowHour()
    local ownerId = getPlayerId(playerObj)

    local node = {
        id = nodeId,
        nodeType = nodeType,
        label = spec.label,
        item = spec.item,
        x = nx,
        y = ny,
        z = nz,
        sectorId = sectorId,
        ownerId = ownerId,
        active = true,
        enabled = true,
        powered = false,
        brownoutShed = false,
        deployedHour = roundVal(nowHour, 2),
        uptimeHours = 0,
        mode = (nodeType == "PERIMETER_ALARM") and "SILENT_ALERT" or nil,
        lastAlertHour = -999,
        lastSirenHour = -BG.ALARM_SIREN_COOLDOWN_HOURS,
        activeAlertText = nil,
        alertExpiresHour = 0,
        lastDropHour = -BG.SUPPLY_DROP_COOLDOWN_HOURS,
        dropsRequested = 0,
        pendingItems = {},
        ammo = (nodeType == "AUTO_TURRET") and BG.TURRET_RELOAD_AMOUNT or nil,
        maxAmmo = (nodeType == "AUTO_TURRET") and BG.TURRET_MAX_AMMO or nil,
        kills = (nodeType == "AUTO_TURRET") and 0 or nil,
        lastTurretWarnHour = -999,
        waterUnits = (nodeType == "WATER_PURIFIER") and 40 or nil,
        maxWaterUnits = (nodeType == "WATER_PURIFIER") and BG.PURIFIER_MAX_WATER or nil,
        dropCrate = nil,
    }

    root.baseNodes[nodeId] = node
    refreshSectorPowerCache(nil)
    recalculateInfraLoads()

    local secName = getSectorName(sectorId)
    logInfo(string.format("Deployed %s (%s) at (%d,%d,%d) in %s [powered=%s]",
        spec.label, nodeId, nx, ny, nz, secName, tostring(node.powered)))

    broadcastRadio("BASEGRID", string.format(
        "%s deployed in %s (%s).",
        spec.label, secName, node.powered and "GRID LINKED" or "STANDBY"
    ), sectorId, { x = nx, y = ny })

    if nodeType == "JUNCTION_BOX" and isSectorPowerOnline(sectorId) then
        unlockMilestone("grid_tied_base", "Grid-Tied Base")
    end

    evaluateCompoundMilestones(sectorId, ownerId)
    transmitState()
    return true, node
end

function BG.removeNode(playerObj, nodeId, refundItem)
    local root = BG.ensureState()
    local node = nodeId and root.baseNodes[nodeId] or nil
    if not node then
        return false, "unknown_node"
    end

    removeFloodlightLamp(nodeId)
    root.baseNodes[nodeId] = nil

    if refundItem == true and playerObj and node.item then
        addInventoryItem(playerObj, node.item, 1)
    end

    refreshSectorPowerCache(nil)
    recalculateInfraLoads()

    logInfo(string.format("Removed %s (%s) from %s",
        tostring(node.label or node.nodeType), tostring(nodeId), getSectorName(node.sectorId)))
    transmitState()
    return true, node
end

function BG.toggleNode(playerObj, nodeId)
    local node = BG.getNode(nodeId)
    if not node or node.active == false then
        return false, "unknown_node"
    end

    if node.nodeType == "FLOODLIGHT_TOWER" then
        node.enabled = not (node.enabled == true)
        node.powered = BG.isNodePowered(node)
        syncFloodlightLamp(node)
        recalculateInfraLoads()
        logInfo(string.format("Floodlight %s toggled %s", nodeId, node.enabled and "ON" or "OFF"))
        transmitState()
        return true, node.enabled
    elseif node.nodeType == "PERIMETER_ALARM" then
        if node.mode == "DETERRENT_SIREN" then
            node.mode = "SILENT_ALERT"
        else
            node.mode = "DETERRENT_SIREN"
        end
        logInfo(string.format("Perimeter Alarm %s switched to %s", nodeId, node.mode))
        transmitState()
        return true, node.mode
    elseif node.nodeType == "AUTO_TURRET" then
        node.enabled = not (node.enabled == true)
        node.powered = BG.isNodePowered(node)
        recalculateInfraLoads()
        logInfo(string.format("Auto-Turret %s toggled %s", nodeId, node.enabled and "ON" or "OFF"))
        transmitState()
        return true, node.enabled
    elseif node.nodeType == "WATER_PURIFIER" then
        node.enabled = not (node.enabled == true)
        node.powered = BG.isNodePowered(node)
        recalculateInfraLoads()
        logInfo(string.format("Water Purifier %s toggled %s", nodeId, node.enabled and "ON" or "OFF"))
        transmitState()
        return true, node.enabled
    end

    return false, "node_not_toggleable"
end

-------------------------------------------------------------------------------
-- Automated Turrets & Water Purifiers
-------------------------------------------------------------------------------
function BG.hasTurrets()
    local nodes = BG.getNodes()
    for _, n in pairs(nodes) do
        if type(n) == "table" and n.active ~= false and n.nodeType == "AUTO_TURRET" then
            return true
        end
    end
    return false
end

function BG.reloadTurret(playerObj, nodeId, options)
    local node = BG.getNode(nodeId)
    if not node or node.active == false then
        return false, "unknown_node"
    end
    if node.nodeType ~= "AUTO_TURRET" then
        return false, "not_turret"
    end
    local cur = tonumber(node.ammo) or 0
    local maxAmmo = tonumber(node.maxAmmo) or BG.TURRET_MAX_AMMO
    if cur >= maxAmmo then
        return false, "turret_full"
    end

    local opts = (type(options) == "table") and options or {}
    local added = BG.TURRET_RELOAD_AMOUNT
    if opts.free ~= true then
        if not playerObj then
            return false, "no_player"
        end
        local usedEntry = nil
        for i = 1, #BG.TURRET_AMMO_ITEMS do
            local entry = BG.TURRET_AMMO_ITEMS[i]
            if countInventoryItem(playerObj, entry.item) >= entry.count then
                usedEntry = entry
                break
            end
        end
        if not usedEntry then
            return false, "missing_ammo"
        end
        for c = 1, usedEntry.count do
            consumeInventoryItem(playerObj, usedEntry.item)
        end
        added = usedEntry.rounds
    end

    node.ammo = math.min(maxAmmo, cur + added)
    logInfo(string.format("Auto-Turret %s reloaded (+%d -> %d/%d)", nodeId, added, node.ammo, maxAmmo))
    transmitState()
    return true, node.ammo
end

local function isHostileTarget(obj)
    if not obj then
        return false
    end
    if type(obj.isDead) == "function" then
        local okD, d = pcall(function() return obj:isDead() end)
        if okD and d == true then
            return false
        end
    end
    if type(obj.getModData) == "function" then
        local okM, md = pcall(function() return obj:getModData() end)
        if okM and type(md) == "table" then
            if md.KL_IsRaider == true then
                return true
            end
            if md.KL_IsSurvivor == true then
                return false
            end
        end
    end
    return true
end

local function readTargetZ(obj)
    if obj and type(obj.getZ) == "function" then
        local okZ, oz = pcall(function() return obj:getZ() end)
        if okZ and type(oz) == "number" then
            return math.floor(oz)
        end
    end
    return 0
end

local function scanTurretTarget(cell, tx, ty, tz)
    local best, bestDist = nil, BG.TURRET_RANGE
    local range = BG.TURRET_RANGE
    local nodeZ = math.floor(tonumber(tz) or 0)
    local losChecks = 0

    local function consider(obj)
        if not isHostileTarget(obj) then
            return
        end
        if type(obj.getX) ~= "function" or type(obj.getY) ~= "function" then
            return
        end
        local okX, ox = pcall(function() return obj:getX() end)
        local okY, oy = pcall(function() return obj:getY() end)
        if not (okX and okY and type(ox) == "number" and type(oy) == "number") then
            return
        end
        if math.abs(ox - tx) > range or math.abs(oy - ty) > range then
            return
        end
        local oz = readTargetZ(obj)
        if oz ~= nodeZ then
            return
        end
        local d = dist2D(tx, ty, ox, oy)
        if d <= bestDist then
            if LosUtil ~= nil and type(LosUtil.lineClear) == "function" then
                if losChecks >= BG.TURRET_SCAN_LIMIT then
                    return
                end
                losChecks = losChecks + 1
                local okL, res = pcall(LosUtil.lineClear, cell, math.floor(tx), math.floor(ty), nodeZ, math.floor(ox), math.floor(oy), oz, false)
                if okL and res ~= nil then
                    local resStr = tostring(res)
                    if resStr == "Blocked" or resStr == "ClearThroughClosedDoor" then
                        return
                    end
                end
            end
            bestDist = d
            best = obj
        end
    end

    if type(cell.getZombieList) == "function" then
        local okL, zList = pcall(function() return cell:getZombieList() end)
        if okL and zList and type(zList.size) == "function" and type(zList.get) == "function" then
            local okSz, total = pcall(function() return zList:size() end)
            if okSz and type(total) == "number" then
                for i = 0, total - 1 do
                    local okG, z = pcall(function() return zList:get(i) end)
                    if okG and z then
                        consider(z)
                    end
                end
            end
        end
    end
    if not best then
        local listFn = (type(cell.getObjectListForLua) == "function") and "getObjectListForLua" or nil
        if listFn then
            local okL, oList = pcall(function() return cell:getObjectListForLua() end)
            if okL and oList and type(oList.size) == "function" and type(oList.get) == "function" then
                local okSz, total = pcall(function() return oList:size() end)
                if okSz and type(total) == "number" then
                    for i = 0, total - 1 do
                        local okG, o = pcall(function() return oList:get(i) end)
                        if okG and o and type(o.getModData) == "function" then
                            local okM, md = pcall(function() return o:getModData() end)
                            if okM and type(md) == "table" and md.KL_IsRaider == true then
                                consider(o)
                            end
                        end
                    end
                end
            end
        end
    end
    if not best and KL.EnclaveWorld and type(KL.EnclaveWorld.getActiveLivingActors) == "function" then
        local okA, actors = pcall(KL.EnclaveWorld.getActiveLivingActors)
        if okA and type(actors) == "table" then
            for i = 1, #actors do
                local a = actors[i]
                if a and type(a.getModData) == "function" then
                    local okM, md = pcall(function() return a:getModData() end)
                    if okM and type(md) == "table" and md.KL_IsRaider == true then
                        consider(a)
                    end
                end
            end
        end
    end
    return best
end

function BG.tickTurrets(players)
    if type(getCell) ~= "function" then
        return 0
    end
    local okCell, cell = pcall(getCell)
    if not okCell or not cell then
        return 0
    end
    local root = BG.ensureState()
    local nodes = root.baseNodes
    local keys = sortedKeys(nodes)
    local nowHour = getNowHour()
    local shotsFired = 0

    for i = 1, #keys do
        local node = nodes[keys[i]]
        if type(node) == "table" and node.active ~= false and node.enabled ~= false
            and node.nodeType == "AUTO_TURRET" and BG.isNodePowered(node) then
            local ammo = tonumber(node.ammo) or 0
            if ammo <= 0 then
                local lastW = tonumber(node.lastTurretWarnHour) or -999
                if (nowHour - lastW) >= 1.0 then
                    node.lastTurretWarnHour = roundVal(nowHour, 2)
                    broadcastRadio("ALARM", "Auto-Turret in " .. getSectorName(node.sectorId) .. " is OUT OF AMMO.", node.sectorId, { x = node.x, y = node.y })
                end
            else
                local nx = tonumber(node.x) or 0
                local ny = tonumber(node.y) or 0
                local nz = math.floor(tonumber(node.z) or 0)
                local target = scanTurretTarget(cell, nx, ny, nz)
                if target then
                    node.ammo = math.max(0, ammo - 1)
                    shotsFired = shotsFired + 1
                    local killed = false
                    local isRaider = false
                    local isZombie = false
                    if type(target.getModData) == "function" then
                        local okMd, md = pcall(function() return target:getModData() end)
                        if okMd and type(md) == "table" and (md.KL_IsRaider == true or md.KL_RaidId ~= nil) then
                            isRaider = true
                        end
                    end
                    if type(target.isZombie) == "function" then
                        local okZ, zFlag = pcall(function() return target:isZombie() end)
                        if okZ and zFlag == true then
                            isZombie = true
                        end
                    end
                    if not isRaider and type(target.setStaggerBack) == "function" then
                        pcall(function() target:setStaggerBack(true) end)
                    end
                    if type(target.getHealth) == "function" and type(target.setHealth) == "function" then
                        local okH, hp = pcall(function() return target:getHealth() end)
                        if okH and type(hp) == "number" then
                            local nhp = hp - 1.5
                            pcall(function() target:setHealth(math.max(0, nhp)) end)
                            if nhp <= 0 then
                                killed = true
                                if type(target.Kill) == "function" then
                                    pcall(function() target:Kill(nil) end)
                                end
                            end
                        end
                    end
                    if killed then
                        node.kills = (tonumber(node.kills) or 0) + 1
                        root.compoundStats.turretKills = (tonumber(root.compoundStats.turretKills) or 0) + 1
                        if root.compoundStats.turretKills >= 5 then
                            unlockMilestone("automated_bastion", "Automated Bastion")
                        end
                        if isRaider and not isZombie and KL.Raids and type(KL.Raids.onRaiderKilled) == "function" then
                            pcall(KL.Raids.onRaiderKilled, target)
                        end
                    end
                    if KL.HordeDirector and type(KL.HordeDirector.emitSafeWorldSound) == "function" then
                        KL.HordeDirector.emitSafeWorldSound(nil, nx, ny, nz, 40, 35)
                    elseif type(addSound) == "function" and (not KL.State or KL.State._overrideRoot == nil) then
                        pcall(addSound, nil, math.floor(nx), math.floor(ny), nz, 40, 35)
                    end
                    if KL.EnclaveWorld and type(KL.EnclaveWorld.emitShotVFX) == "function"
                        and type(target.getX) == "function" and type(target.getY) == "function" then
                        local okX, zx = pcall(function() return target:getX() end)
                        local okY, zy = pcall(function() return target:getY() end)
                        if okX and okY and type(zx) == "number" and type(zy) == "number" then
                            local oz = readTargetZ(target)
                            pcall(KL.EnclaveWorld.emitShotVFX, nx + 0.5, ny + 0.5, nz, zx, zy, oz, false)
                        end
                    end
                    if type(getSoundManager) == "function" and (not KL.State or KL.State._overrideRoot == nil) then
                        local okSM, sm = pcall(getSoundManager)
                        if okSM and sm and type(sm.PlayWorldSound) == "function" and type(cell.getGridSquare) == "function" then
                            local okSq, sq = pcall(function() return cell:getGridSquare(math.floor(nx), math.floor(ny), nz) end)
                            if okSq and sq then
                                pcall(function() sm:PlayWorldSound("M16Shoot", sq, 0, 40, 0.7, false) end)
                            end
                        end
                    end
                    if node.ammo == 3 or node.ammo == 0 then
                        broadcastRadio("ALARM", string.format("Auto-Turret in %s low ammo (%d rds).", getSectorName(node.sectorId), node.ammo), node.sectorId, { x = node.x, y = node.y })
                    end
                end
            end
        end
    end
    return shotsFired
end

local function sanitizeFluidContainer(fc)
    if fc == nil then
        return
    end
    if KL.Util.hasMethod(fc, "isTainted") then
        local okT, isTainted = KL.Util.safeCall(fc, "isTainted")
        if okT and isTainted == true then
            local amt = 0
            local okA, a = KL.Util.safeCall(fc, "getAmount")
            if okA and type(a) == "number" then
                amt = a
            end
            if KL.Util.hasMethod(fc, "Empty") then
                KL.Util.safeCall(fc, "Empty")
            elseif KL.Util.hasMethod(fc, "removeFluid") then
                KL.Util.safeCall(fc, "removeFluid")
            end
            if amt > 0 and FluidType ~= nil and KL.Util.hasMethod(fc, "addFluid") then
                local okFW, fluidWater = KL.Util.safeField(FluidType, "Water")
                if okFW and fluidWater ~= nil then
                    KL.Util.safeCall(fc, "addFluid", fluidWater, amt)
                end
            end
        end
    elseif type(fc) == "table" and KL.Util.hasMethod(fc, "setTainted") then
        KL.Util.safeCall(fc, "setTainted", false)
    end
end

local function sanitizeContainerRecursive(container, visited, depth)
    if not container or visited[container] or depth > 4 then
        return
    end
    visited[container] = true
    if type(container.getItems) ~= "function" then
        return
    end
    local okItems, items = pcall(function() return container:getItems() end)
    if not okItems or not items or type(items.size) ~= "function" or type(items.get) ~= "function" then
        return
    end
    local okSz, total = pcall(function() return items:size() end)
    if not okSz or type(total) ~= "number" then
        return
    end
    for i = 0, total - 1 do
        local okG, it = pcall(function() return items:get(i) end)
        if okG and it then
            if type(it.getFluidContainer) == "function" then
                local okF, fc = pcall(function() return it:getFluidContainer() end)
                if okF and fc then
                    sanitizeFluidContainer(fc)
                end
            end
            if type(it.getInventory) == "function" then
                local okSub, subInv = pcall(function() return it:getInventory() end)
                if okSub and subInv and subInv ~= container then
                    sanitizeContainerRecursive(subInv, visited, depth + 1)
                end
            end
        end
    end
end

function BG.useWaterPurifier(playerObj, nodeId)
    local node = BG.getNode(nodeId)
    if not node or node.active == false then
        return false, "unknown_node"
    end
    if node.nodeType ~= "WATER_PURIFIER" then
        return false, "not_water_purifier"
    end
    local cur = tonumber(node.waterUnits) or 0
    if cur < BG.PURIFIER_USE_AMOUNT then
        return false, "purifier_empty"
    end
    node.waterUnits = math.max(0, cur - BG.PURIFIER_USE_AMOUNT)

    if playerObj and type(playerObj.getStats) == "function" then
        local okS, stats = pcall(function() return playerObj:getStats() end)
        if okS and stats then
            if CharacterStat ~= nil and CharacterStat.THIRST ~= nil and type(stats.set) == "function" then
                pcall(function() stats:set(CharacterStat.THIRST, 0) end)
            elseif CharacterStat ~= nil and CharacterStat.THIRST ~= nil and type(stats.reset) == "function" then
                pcall(function() stats:reset(CharacterStat.THIRST) end)
            elseif type(stats) == "table" and type(stats.setThirst) == "function" then
                pcall(function() stats:setThirst(0) end)
            end
        end
    end
    local inv = getInventory(playerObj)
    if inv then
        sanitizeContainerRecursive(inv, {}, 0)
    end
    logInfo(string.format("Used Water Purifier %s (remaining=%d)", nodeId, node.waterUnits))
    transmitState()
    return true, node.waterUnits
end

-------------------------------------------------------------------------------
-- Enclave Supply Drop Logistics
-------------------------------------------------------------------------------
local function findBestSupplyEnclave(sectorId, playerId)
    local enclaves = getEnclavesTable()
    local keys = sortedKeys(enclaves)
    local bestEnc = nil
    local bestRank = -999999

    for i = 1, #keys do
        local enc = enclaves[keys[i]]
        if type(enc) == "table" then
            local tier, score = getEnclaveRelation(enc, playerId)
            if tier == "FRIENDLY" or tier == "ALLIED" then
                local rank = score
                if tier == "ALLIED" then
                    rank = rank + 200
                end
                if enc.sectorId == sectorId then
                    rank = rank + 100
                end
                if rank > bestRank then
                    bestRank = rank
                    bestEnc = enc
                end
            end
        end
    end
    return bestEnc
end

local function buildSupplyRewardList(archetype, compoundTier)
    local key = string.upper(tostring(archetype or "SCAVENGER"))
    local pool = BG.SUPPLY_POOLS[key] or BG.SUPPLY_POOLS.SCAVENGER
    local rewards = {}

    for i = 1, #pool.base do
        local entry = pool.base[i]
        rewards[#rewards + 1] = { type = entry.type, count = entry.count }
    end

    local tier = tonumber(compoundTier) or 0
    if tier >= 2 and pool.tier2 then
        rewards[#rewards + 1] = { type = pool.tier2.type, count = pool.tier2.count }
    end
    if tier >= 3 and pool.tier3 then
        rewards[#rewards + 1] = { type = pool.tier3.type, count = pool.tier3.count }
    end
    if tier >= 4 and pool.tier4 then
        rewards[#rewards + 1] = { type = pool.tier4.type, count = pool.tier4.count }
    end
    return rewards
end

function BG.requestSupplyDrop(playerObj, nodeId, options)
    local node = BG.getNode(nodeId)
    if not node or node.active == false then
        return false, "unknown_node"
    end
    if node.nodeType ~= "SUPPLY_BEACON" then
        return false, "not_supply_beacon"
    end

    local opts = (type(options) == "table") and options or {}
    local skipCooldown = (opts.skipCooldown == true)
    local nowHour = getNowHour()
    local lastDrop = tonumber(node.lastDropHour)
    if lastDrop == nil then
        lastDrop = -BG.SUPPLY_DROP_COOLDOWN_HOURS
    end
    local elapsed = nowHour - lastDrop
    if not skipCooldown and elapsed < BG.SUPPLY_DROP_COOLDOWN_HOURS then
        local rem = roundVal(BG.SUPPLY_DROP_COOLDOWN_HOURS - elapsed, 1)
        return false, "cooldown_active:" .. tostring(rem) .. "h"
    end

    local pid = getPlayerId(playerObj)
    local enc = findBestSupplyEnclave(node.sectorId, pid)
    if not enc then
        return false, "no_friendly_enclave"
    end

    local summary = BG.getCompoundSummary(node.sectorId, pid)
    local arch = tostring(enc.archetype or "SCAVENGER")
    local rewards = buildSupplyRewardList(arch, summary.tier)

    local inv = getInventory(playerObj)
    local delivered = false
    local deliveredCount = 0
    if inv and type(inv.AddItem) == "function" then
        for i = 1, #rewards do
            deliveredCount = deliveredCount + addInventoryItem(playerObj, rewards[i].type, rewards[i].count)
        end
        delivered = (deliveredCount > 0)
    else
        if type(node.pendingItems) ~= "table" then
            node.pendingItems = {}
        end
        for i = 1, #rewards do
            node.pendingItems[#node.pendingItems + 1] = {
                type = rewards[i].type,
                count = rewards[i].count,
                hour = roundVal(nowHour, 2),
            }
        end
    end

    local root = BG.ensureState()
    node.lastDropHour = roundVal(nowHour, 2)
    node.dropsRequested = (tonumber(node.dropsRequested) or 0) + 1
    node.dropCrate = { x = (tonumber(node.x) or 0) + 1, y = tonumber(node.y) or 0, z = tonumber(node.z) or 0, hour = roundVal(nowHour, 2) }
    root.compoundStats.supplyDrops = (tonumber(root.compoundStats.supplyDrops) or 0) + 1

    if root.compoundStats.supplyDrops >= 3 then
        unlockMilestone("logistics_commander", "Logistics Commander")
    end

    local secName = getSectorName(node.sectorId)
    local encName = tostring(enc.name or enc.id or "Allied Enclave")
    broadcastRadio("SUPPLY_DROP", string.format(
        "%s dispatched Tier %d supply drop (%s kit, %d packages) to %s beacon.",
        encName, summary.tier, arch, #rewards, secName
    ), node.sectorId, { x = node.x, y = node.y })

    logInfo(string.format("Supply drop #%d delivered by %s [%s] at %s (Tier %d)",
        root.compoundStats.supplyDrops, encName, arch, nodeId, summary.tier))

    transmitState()

    return true, {
        nodeId = node.id,
        sectorId = node.sectorId,
        enclaveId = enc.id,
        enclaveName = encName,
        archetype = arch,
        compoundTier = summary.tier,
        rewards = rewards,
        delivered = delivered,
        deliveredCount = deliveredCount,
        totalDrops = root.compoundStats.supplyDrops,
        hour = roundVal(nowHour, 2),
    }
end

-------------------------------------------------------------------------------
-- Test / Debug Helper
-------------------------------------------------------------------------------
function BG.deployTestCompound(playerObj, x, y)
    local px, py, pz = getPlayerCoords(playerObj)
    local bx = math.floor(tonumber(x) or px or 10618)
    local by = math.floor(tonumber(y) or py or 9312)
    local bz = math.floor(tonumber(pz) or 0)

    local layout = {
        { nodeType = "JUNCTION_BOX",     dx = 0,  dy = 0 },
        { nodeType = "FLOODLIGHT_TOWER", dx = 6,  dy = 0 },
        { nodeType = "PERIMETER_ALARM",  dx = -6, dy = 0 },
        { nodeType = "SUPPLY_BEACON",    dx = 0,  dy = 6 },
        { nodeType = "AUTO_TURRET",      dx = 6,  dy = 6 },
        { nodeType = "WATER_PURIFIER",   dx = -6, dy = 6 },
    }

    local deployedList = {}
    local byType = {}
    local sectorId = nil

    for i = 1, #layout do
        local entry = layout[i]
        local existing = BG.findNearestNode(bx + entry.dx, by + entry.dy, 15, entry.nodeType)
        local nodeOrErr = existing
        local ok = (existing ~= nil)
        if not ok then
            ok, nodeOrErr = BG.deployNode(
                playerObj,
                entry.nodeType,
                bx + entry.dx,
                by + entry.dy,
                bz,
                { skipConsume = true }
            )
            if not ok then
                return false, nodeOrErr
            end
        end
        deployedList[#deployedList + 1] = nodeOrErr
        byType[entry.nodeType] = nodeOrErr
        if not sectorId then
            sectorId = nodeOrErr.sectorId
        end
    end

    local summary = BG.getCompoundSummary(sectorId, getPlayerId(playerObj))
    logInfo(string.format("Test compound deployed at (%d,%d) in %s (Tier %d, Score %d)",
        bx, by, getSectorName(sectorId), summary.tier, summary.score))

    return true, {
        sectorId = sectorId,
        nodes = deployedList,
        byType = byType,
        count = #deployedList,
        summary = summary,
    }
end

-------------------------------------------------------------------------------
-- Simulation Tick: Uptime, Perimeter Sensors & Floodlight Deterrence
-------------------------------------------------------------------------------
local function detectAlarmThreat(node)
    local ax = tonumber(node.x) or 0
    local ay = tonumber(node.y) or 0

    -- 1. Check active hostile enclave raids within alarm radius
    if KL.Raids and type(KL.Raids.getActiveRaids) == "function" then
        local okR, raids = pcall(KL.Raids.getActiveRaids)
        if okR and type(raids) == "table" then
            for i = 1, #raids do
                local raid = raids[i]
                if type(raid) == "table" then
                    local rx = tonumber(raid.x) or 0
                    local ry = tonumber(raid.y) or 0
                    if dist2D(ax, ay, rx, ry) <= BG.ALARM_RADIUS then
                        local attacker = tostring(raid.attackerName or "Hostile Party")
                        return "RAID", string.format("PERIMETER ALARM: %s raid (%s) within sensor range!",
                            attacker, tostring(raid.phase or "ACTIVE")), rx, ry
                    end
                end
            end
        end
    end

    -- 2. Check active horde migration waves within alarm radius
    if KL.HordeDirector and type(KL.HordeDirector.getActiveWaves) == "function" then
        local okW, waves = pcall(KL.HordeDirector.getActiveWaves)
        if okW and type(waves) == "table" then
            for i = 1, #waves do
                local w = waves[i]
                if type(w) == "table" then
                    local wx = tonumber(w.x) or 0
                    local wy = tonumber(w.y) or 0
                    if dist2D(ax, ay, wx, wy) <= BG.ALARM_RADIUS then
                        return "WAVE", string.format("PERIMETER ALARM: Migration wave (%s) approaching compound!",
                            tostring(w.phase or "ACTIVE")), wx, wy
                    end
                end
            end
        end
    end

    -- 3. Check horde hotspots within alarm radius or local heat cell (ignore own acoustic decoy lures)
    if KL.HordeDirector then
        if type(KL.HordeDirector.getTopHotspots) == "function" then
            local okH, hotspots = pcall(KL.HordeDirector.getTopHotspots, 20)
            if okH and type(hotspots) == "table" then
                for i = 1, #hotspots do
                    local hs = hotspots[i]
                    if type(hs) == "table" and hs.lastSource ~= "acoustic_decoy"
                        and (tonumber(hs.heat) or 0) >= BG.ALARM_HOTSPOT_THRESHOLD then
                        local hx = tonumber(hs.wx) or 0
                        local hy = tonumber(hs.wy) or 0
                        if dist2D(ax, ay, hx, hy) <= BG.ALARM_RADIUS then
                            return "HOTSPOT", string.format("PERIMETER ALARM: Horde surge detected (heat %.0f)!",
                                tonumber(hs.heat) or 0), hx, hy
                        end
                    end
                end
            end
        end
        if type(KL.HordeDirector.getHeatAtWorld) == "function" then
            local isDecoyCell = false
            if type(KL.HordeDirector.getMap) == "function"
                and type(KL.HordeDirector.worldToCell) == "function"
                and type(KL.HordeDirector.cellKey) == "function" then
                local okM, hmap = pcall(KL.HordeDirector.getMap)
                local okC, cx, cy = pcall(KL.HordeDirector.worldToCell, ax, ay)
                if okM and okC and type(hmap) == "table" and type(hmap.cells) == "table" and cx and cy then
                    local cell = hmap.cells[KL.HordeDirector.cellKey(cx, cy)]
                    if cell and cell.lastSource == "acoustic_decoy" then
                        isDecoyCell = true
                    end
                end
            end
            if not isDecoyCell then
                local okL, localHeat = pcall(KL.HordeDirector.getHeatAtWorld, ax, ay)
                if okL and type(localHeat) == "number" and localHeat >= BG.ALARM_HOTSPOT_THRESHOLD then
                    return "HOTSPOT", string.format("PERIMETER ALARM: Local horde activity spiking (heat %.0f)!",
                        localHeat), ax, ay
                end
            end
        end
    end

    return nil, nil, nil, nil
end

local function fireDeterrentSiren(node, threatX, threatY, nowHour)
    local cx, cy = getCompoundCenter(node.sectorId, node.x, node.y)
    local dx = (tonumber(threatX) or (cx + 1)) - cx
    local dy = (tonumber(threatY) or cy) - cy
    local mag = math.sqrt(dx * dx + dy * dy)
    if mag < 1.0 then
        dx, dy, mag = 1.0, 0.0, 1.0
    end
    local lureDist = math.max(tonumber(BG.ALARM_SIREN_LURE_DIST) or 160.0, 160.0)
    local lureX = roundVal(cx + (dx / mag) * lureDist, 1)
    local lureY = roundVal(cy + (dy / mag) * lureDist, 1)

    if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
        pcall(KL.HordeDirector.addHeat, lureX, lureY, BG.ALARM_SIREN_HEAT, "acoustic_decoy", 0)
    end
    if KL.HordeDirector and type(KL.HordeDirector.emitSafeWorldSound) == "function" then
        KL.HordeDirector.emitSafeWorldSound(nil, lureX, lureY, 0, 95, 80)
    elseif type(addSound) == "function" and (not KL.State or KL.State._overrideRoot == nil) then
        pcall(addSound, nil, math.floor(lureX), math.floor(lureY), 0, 95, 80)
    end

    node.lastSirenHour = roundVal(nowHour, 2)
    logInfo(string.format("Deterrent siren %s pulsed lure heat at (%.0f, %.0f)", node.id, lureX, lureY))
    broadcastRadio("ALARM", string.format(
        "Deterrent siren fired in %s - drawing horde off inner perimeter.",
        getSectorName(node.sectorId)
    ), node.sectorId, { x = lureX, y = lureY })
    return true
end

local function processFloodlightDeterrence(poweredTowers, deltaHours)
    if #poweredTowers == 0 then
        return 0
    end

    -- Gentle local heat bleed around each active floodlight
    if KL.HordeDirector and type(KL.HordeDirector.getMap) == "function"
        and type(KL.HordeDirector.worldToCell) == "function"
        and type(KL.HordeDirector.cellKey) == "function" then
        local okM, map = pcall(KL.HordeDirector.getMap)
        if okM and type(map) == "table" and type(map.cells) == "table" then
            local bleed = math.max(0.25, (tonumber(deltaHours) or 0.1) * 2.0)
            for i = 1, #poweredTowers do
                local tower = poweredTowers[i]
                local okC, cx, cy = pcall(KL.HordeDirector.worldToCell, tower.x, tower.y)
                if okC and cx and cy then
                    local key = KL.HordeDirector.cellKey(cx, cy)
                    local cell = map.cells[key]
                    if cell and (tonumber(cell.heat) or 0) > 0 then
                        cell.heat = math.max(0, (tonumber(cell.heat) or 0) - bleed)
                    end
                end
            end
        end
    end

    -- Steer wandering zombies gently outside the 24-tile perimeter when cell is loaded
    if type(getCell) ~= "function" then
        return 0
    end
    local okCell, cell = pcall(getCell)
    if not okCell or not cell or type(cell.getZombieList) ~= "function" then
        return 0
    end
    local okL, zList = pcall(function() return cell:getZombieList() end)
    if not okL or not zList or type(zList.size) ~= "function" or type(zList.get) ~= "function" then
        return 0
    end
    local okSz, total = pcall(function() return zList:size() end)
    if not okSz or type(total) ~= "number" or total <= 0 then
        return 0
    end

    local deterred = 0
    for tIdx = 1, #poweredTowers do
        local tower = poweredTowers[tIdx]
        local tx = tonumber(tower.x) or 0
        local ty = tonumber(tower.y) or 0
        local handled = 0
        for i = 0, total - 1 do
            if handled >= BG.FLOODLIGHT_MAX_ZOMBIES_PER_TICK then
                break
            end
            local okZ, z = pcall(function() return zList:get(i) end)
            if okZ and z and type(z.getX) == "function" and type(z.getY) == "function" then
                local isSurvivor = false
                if type(z.getModData) == "function" then
                    local okMd, md = pcall(function() return z:getModData() end)
                    if okMd and type(md) == "table" and md.KL_IsSurvivor == true then
                        isSurvivor = true
                    end
                end
                if not isSurvivor then
                    local okX, zx = pcall(function() return z:getX() end)
                    local okY, zy = pcall(function() return z:getY() end)
                    if okX and okY and type(zx) == "number" and type(zy) == "number" then
                        local d = dist2D(tx, ty, zx, zy)
                        if d <= BG.FLOODLIGHT_DETER_RADIUS then
                            local hasTarget = false
                            if type(z.getTarget) == "function" then
                                local okT, tgt = pcall(function() return z:getTarget() end)
                                if okT and tgt ~= nil then
                                    hasTarget = true
                                end
                            end
                            if not hasTarget and type(z.pathToLocation) == "function" then
                                local dx = zx - tx
                                local dy = zy - ty
                                local mag = math.sqrt(dx * dx + dy * dy)
                                if mag < 0.5 then
                                    dx, dy, mag = 1.0, 0.0, 1.0
                                end
                                local pushX = math.floor(tx + (dx / mag) * (BG.FLOODLIGHT_DETER_RADIUS + 10))
                                local pushY = math.floor(ty + (dy / mag) * (BG.FLOODLIGHT_DETER_RADIUS + 10))
                                local okP = pcall(function() z:pathToLocation(pushX, pushY, 0) end)
                                if okP then
                                    deterred = deterred + 1
                                end
                                handled = handled + 1
                            end
                        end
                    end
                end
            end
        end
    end

    return deterred
end

function BG.tick(deltaHours, players)
    local dt = math.max(0, tonumber(deltaHours) or 0)
    local root = BG.ensureState()
    local nodes = root.baseNodes
    local nowHour = getNowHour()

    refreshSectorPowerCache(nil)

    local keys = sortedKeys(nodes)
    local poweredCount = 0
    local anyJunctionPowered = false
    local poweredFloodlights = {}
    local activeSectors = {}
    local alertsTriggered = 0
    local sirensFired = 0

    for i = 1, #keys do
        local node = nodes[keys[i]]
        if type(node) == "table" and node.active ~= false then
            if node.sectorId then
                activeSectors[node.sectorId] = true
            end
            if node.powered == true then
                poweredCount = poweredCount + 1
            end

            if node.nodeType == "JUNCTION_BOX" and node.powered == true then
                anyJunctionPowered = true
                if dt > 0 then
                    node.uptimeHours = roundVal((tonumber(node.uptimeHours) or 0) + dt, 2)
                end
                if isSectorPowerOnline(node.sectorId) then
                    unlockMilestone("grid_tied_base", "Grid-Tied Base")
                end
            elseif node.nodeType == "WATER_PURIFIER" then
                local waterOn = false
                if KL.Infrastructure and type(KL.Infrastructure.isWaterOnline) == "function" then
                    local okW, wo = pcall(KL.Infrastructure.isWaterOnline, node.sectorId)
                    waterOn = (okW and wo == true)
                end
                if dt > 0 and (node.powered == true or waterOn) and node.enabled ~= false then
                    local maxW = tonumber(node.maxWaterUnits) or BG.PURIFIER_MAX_WATER
                    node.waterUnits = math.min(maxW, roundVal((tonumber(node.waterUnits) or 0) + BG.PURIFIER_REFILL_PER_HOUR * dt, 1))
                end
            elseif node.nodeType == "FLOODLIGHT_TOWER" then
                if node.powered == true and node.enabled ~= false then
                    poweredFloodlights[#poweredFloodlights + 1] = node
                end
            elseif node.nodeType == "PERIMETER_ALARM" then
                if node.activeAlertText and (tonumber(node.alertExpiresHour) or 0) <= nowHour then
                    node.activeAlertText = nil
                end
                if node.powered == true then
                    local kind, alertText, tx, ty = detectAlarmThreat(node)
                    if kind and alertText then
                        node.activeAlertText = alertText
                        node.alertExpiresHour = roundVal(nowHour + BG.ALARM_ALERT_DURATION_HOURS, 2)
                        alertsTriggered = alertsTriggered + 1

                        local lastAlert = tonumber(node.lastAlertHour) or -999
                        if (nowHour - lastAlert) >= 0.5 then
                            node.lastAlertHour = roundVal(nowHour, 2)
                            logWarn(alertText)
                            broadcastRadio("ALARM", alertText, node.sectorId, { x = node.x, y = node.y })
                        end

                        if node.mode == "DETERRENT_SIREN" then
                            local lastSiren = tonumber(node.lastSirenHour) or -BG.ALARM_SIREN_COOLDOWN_HOURS
                            if (nowHour - lastSiren) >= BG.ALARM_SIREN_COOLDOWN_HOURS then
                                if fireDeterrentSiren(node, tx, ty, nowHour) then
                                    sirensFired = sirensFired + 1
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if anyJunctionPowered and dt > 0 then
        root.compoundStats.baseUptimeHours = roundVal((tonumber(root.compoundStats.baseUptimeHours) or 0) + dt, 2)
    end

    local deterredZombies = processFloodlightDeterrence(poweredFloodlights, dt)
    local turretShots = BG.tickTurrets(players)

    -- Tier II+ powered compound comfort perks + parked vehicle battery care
    if type(players) == "table" and #players > 0 then
        for i = 1, #players do
            local p = players[i]
            local px, py = getPlayerCoords(p)
            if px and py then
                local junc = BG.findNearestNode(px, py, BG.COMFORT_RADIUS, "JUNCTION_BOX")
                if junc and junc.powered == true then
                    local sum = BG.getCompoundSummary(junc.sectorId, getPlayerId(p))
                    if sum and sum.tier >= 2 then
                        local usedStats = false
                        if CharacterStat ~= nil and type(p.getStats) == "function" then
                            local okS, stats = pcall(function() return p:getStats() end)
                            if okS and stats and type(stats.get) == "function" and type(stats.set) == "function" then
                                usedStats = true
                                if CharacterStat.BOREDOM ~= nil then
                                    local okB, bv = pcall(function() return stats:get(CharacterStat.BOREDOM) end)
                                    if okB and type(bv) == "number" and bv > 0 then
                                        pcall(function() stats:set(CharacterStat.BOREDOM, math.max(0, bv - 3.0 * dt)) end)
                                    end
                                end
                                if CharacterStat.UNHAPPINESS ~= nil then
                                    local okU, uv = pcall(function() return stats:get(CharacterStat.UNHAPPINESS) end)
                                    if okU and type(uv) == "number" and uv > 0 then
                                        pcall(function() stats:set(CharacterStat.UNHAPPINESS, math.max(0, uv - 2.0 * dt)) end)
                                    end
                                end
                            end
                        end
                        if not usedStats and type(p.getBodyDamage) == "function" then
                            local okBd, bd = pcall(function() return p:getBodyDamage() end)
                            if okBd and type(bd) == "table" then
                                if type(bd.getBoredomLevel) == "function" and type(bd.setBoredomLevel) == "function" then
                                    local okB, bv = pcall(function() return bd:getBoredomLevel() end)
                                    if okB and type(bv) == "number" and bv > 0 then
                                        pcall(function() bd:setBoredomLevel(math.max(0, bv - 3.0 * dt)) end)
                                    end
                                end
                                if type(bd.getUnhappynessLevel) == "function" and type(bd.setUnhappynessLevel) == "function" then
                                    local okU, uv = pcall(function() return bd:getUnhappynessLevel() end)
                                    if okU and type(uv) == "number" and uv > 0 then
                                        pcall(function() bd:setUnhappynessLevel(math.max(0, uv - 2.0 * dt)) end)
                                    end
                                end
                            end
                        end
                    end
                    if sum and sum.tier >= 2 and KL.VehicleGrid and type(KL.VehicleGrid.findNearbyVehicle) == "function" then
                        local okV, veh = pcall(KL.VehicleGrid.findNearbyVehicle, p, BG.BATTERY_MAINTAIN_RADIUS)
                        if okV and veh ~= nil then
                            local okPart, part = KL.Util.safeCall(veh, "getPartById", "Battery")
                            if okPart and part ~= nil then
                                local okIt, item = KL.Util.safeCall(part, "getInventoryItem")
                                if okIt and item ~= nil then
                                    local delta = 0.08 * math.max(0.25, dt)
                                    if KL.Util.hasMethod(item, "getCurrentUsesFloat") then
                                        local okD, cur = KL.Util.safeCall(item, "getCurrentUsesFloat")
                                        if okD and type(cur) == "number" and cur < 1.0 then
                                            local nextVal = math.min(1.0, cur + delta)
                                            if KL.Util.hasMethod(item, "setCurrentUsesFloat") then
                                                KL.Util.safeCall(item, "setCurrentUsesFloat", nextVal)
                                            elseif type(item) == "table" and KL.Util.hasMethod(item, "setUsedDelta") then
                                                KL.Util.safeCall(item, "setUsedDelta", nextVal)
                                            end
                                            if KL.Util and KL.Util.isServerSide() then
                                                KL.Util.safeCall(veh, "transmitPartItem", part)
                                            end
                                        end
                                    elseif type(item) == "table" and KL.Util.hasMethod(item, "getUsedDelta")
                                        and KL.Util.hasMethod(item, "setUsedDelta") then
                                        local okD, cur = KL.Util.safeCall(item, "getUsedDelta")
                                        if okD and type(cur) == "number" and cur < 1.0 then
                                            KL.Util.safeCall(item, "setUsedDelta", math.min(1.0, cur + delta))
                                        end
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    -- Evaluate compound tiers & milestones for all active sectors
    local playerIds = { "local_player" }
    if type(players) == "table" then
        for i = 1, #players do
            local pid = getPlayerId(players[i])
            if pid and pid ~= "local_player" then
                playerIds[#playerIds + 1] = pid
            end
        end
    end
    local secKeys = sortedKeys(activeSectors)
    for sIdx = 1, #secKeys do
        local sid = secKeys[sIdx]
        for pIdx = 1, #playerIds do
            evaluateCompoundMilestones(sid, playerIds[pIdx])
        end
    end

    return {
        poweredNodes = poweredCount,
        alertsTriggered = alertsTriggered,
        sirensFired = sirensFired,
        deterredZombies = deterredZombies,
        turretShots = turretShots,
    }
end

function BG.snapshotRuntimeState()
    local snap = {
        floodLights = _floodLights,
    }
    _floodLights = {}
    return snap
end

function BG.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    _floodLights = (type(snap.floodLights) == "table") and snap.floodLights or {}
end

function BG.clearRuntimeLights()
    local ids = sortedKeys(_floodLights)
    for i = 1, #ids do
        removeFloodlightLamp(ids[i])
    end
    _floodLights = {}
end

return BG
