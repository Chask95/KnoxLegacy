-- KL_Infrastructure.lua
-- Sector-based power substation and water pumping station restoration,
-- staged skill/item repair logic, weather wear, and localized grid sync.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.Infrastructure = KnoxLegacy.Infrastructure or {}

local KL = KnoxLegacy
local Infra = KL.Infrastructure

-------------------------------------------------------------------------------
-- Sector Definitions (Knox Country coordinates)
-------------------------------------------------------------------------------
Infra.SECTOR_DEFS = {
    {
        id = "KL_Sector_Muldraugh",
        name = "Muldraugh",
        bounds = { x1 = 9900, y1 = 8700, x2 = 11500, y2 = 11200 },
        power = { name = "Muldraugh North Substation", x = 10618, y = 9312 },
        water = { name = "Muldraugh Water Works",    x = 10845, y = 10042 },
    },
    {
        id = "KL_Sector_Rosewood",
        name = "Rosewood",
        bounds = { x1 = 7600, y1 = 10900, x2 = 8800, y2 = 12300 },
        power = { name = "Rosewood Relay Substation", x = 8165, y = 11548 },
        water = { name = "Rosewood Pump Station",     x = 8018, y = 11732 },
    },
    {
        id = "KL_Sector_Riverside",
        name = "Riverside",
        bounds = { x1 = 5600, y1 = 4800, x2 = 7400, y2 = 6200 },
        power = { name = "Riverside West Substation", x = 6112, y = 5390 },
        water = { name = "Riverside Riverfront Pump", x = 6480, y = 5248 },
    },
    {
        id = "KL_Sector_WestPoint",
        name = "West Point",
        bounds = { x1 = 10700, y1 = 6300, x2 = 12700, y2 = 7600 },
        power = { name = "West Point East Substation", x = 11912, y = 6822 },
        water = { name = "West Point Pump House",      x = 11542, y = 6685 },
    },
    {
        id = "KL_Sector_MarchRidge",
        name = "March Ridge",
        bounds = { x1 = 9500, y1 = 12200, x2 = 10800, y2 = 13500 },
        power = { name = "March Ridge Feeder Station", x = 10055, y = 12650 },
        water = { name = "March Ridge Booster Pump",   x = 10190, y = 12810 },
    },
    {
        id = "KL_Sector_LouisvilleSouth",
        name = "Louisville South",
        bounds = { x1 = 11800, y1 = 2200, x2 = 14200, y2 = 4200 },
        power = { name = "LV South Grid Substation", x = 12610, y = 3190 },
        water = { name = "LV South Intake Station",  x = 12385, y = 2850 },
    },
    {
        id = "KL_Sector_EchoCreek",
        name = "Echo Creek",
        bounds = { x1 = 2900, y1 = 10200, x2 = 4300, y2 = 11600 },
        power = { name = "Echo Creek Relay Station", x = 3580, y = 10890 },
        water = { name = "Echo Creek River Pump",    x = 3645, y = 10940 },
    },
    {
        id = "KL_Sector_Ekron",
        name = "Ekron",
        bounds = { x1 = 6600, y1 = 7700, x2 = 7900, y2 = 9000 },
        power = { name = "Ekron Junction Substation", x = 7245, y = 8340 },
        water = { name = "Ekron Water Tower Pump",    x = 7310, y = 8395 },
    },
}

-------------------------------------------------------------------------------
-- 3-Stage Repair Requirements
-------------------------------------------------------------------------------
Infra.POWER_STAGES = {
    {
        stage = 1,
        label = "Structural Clearing & Conduit Mounting",
        skills = { MetalWelding = 2, Electricity = 1 },
        items = {
            { type = "KnoxLegacy.KL_ReinforcedConduit", count = 2 },
            { type = "Base.SheetMetal",                 count = 2 },
            { type = "Base.ScrapMetal",                 count = 4 },
        },
        xp = { MetalWelding = 45, Electricity = 25 },
        integrityGain = 34,
    },
    {
        stage = 2,
        label = "Relay Bank & Voltage Regulation",
        skills = { Electricity = 3, Mechanics = 1 },
        items = {
            { type = "KnoxLegacy.KL_GridControlRelay", count = 2 },
            { type = "KnoxLegacy.KL_VoltageRegulator", count = 1 },
            { type = "Base.ElectricWire",              count = 4 },
        },
        xp = { Electricity = 65, Mechanics = 25 },
        integrityGain = 33,
    },
    {
        stage = 3,
        label = "Primary Transformer Coupling & Load Test",
        skills = { Electricity = 5, MetalWelding = 2, Mechanics = 2 },
        items = {
            { type = "KnoxLegacy.KL_HeavyDutyTransformer", count = 1 },
            { type = "KnoxLegacy.KL_GridControlRelay",     count = 1 },
            { type = "Base.ElectronicsScrap",              count = 5 },
        },
        xp = { Electricity = 110, MetalWelding = 40, Mechanics = 40 },
        integrityGain = 33,
    },
}

Infra.WATER_STAGES = {
    {
        stage = 1,
        label = "Intake Clamping & Housing Seal",
        skills = { Mechanics = 2, MetalWelding = 1 },
        items = {
            { type = "KnoxLegacy.KL_IndustrialPumpSeal",  count = 2 },
            { type = "KnoxLegacy.KL_IndustrialPipeClamp", count = 2 },
            { type = "Base.DuctTape",                     count = 2 },
        },
        xp = { Mechanics = 45, MetalWelding = 25 },
        integrityGain = 34,
    },
    {
        stage = 2,
        label = "Impeller Rebuild & Pressure Calibration",
        skills = { Mechanics = 3, MetalWelding = 2 },
        items = {
            { type = "KnoxLegacy.KL_HighPressureImpeller",  count = 1 },
            { type = "KnoxLegacy.KL_PressureGaugeAssembly", count = 1 },
            { type = "Base.Screws",                         count = 4 },
        },
        xp = { Mechanics = 70, MetalWelding = 35 },
        integrityGain = 33,
    },
    {
        stage = 3,
        label = "Filtration Core & Mainline Pressurization",
        skills = { Mechanics = 4, Electricity = 2 },
        items = {
            { type = "KnoxLegacy.KL_WaterFiltrationCore", count = 2 },
            { type = "KnoxLegacy.KL_ReinforcedConduit",   count = 1 },
            { type = "KnoxLegacy.KL_GridControlRelay",    count = 1 },
        },
        xp = { Mechanics = 95, Electricity = 50 },
        integrityGain = 33,
    },
}

Infra.MAX_STAGE = 3
Infra.DEGRADED_THRESHOLD = 45
Infra.OFFLINE_THRESHOLD = 15
Infra.OVERRIDE_DURATION_HOURS = 36
Infra.OVERRIDE_MAX_HOURS = 48
Infra.OVERRIDE_SCAN_RADIUS = 8
Infra.BREAKER_STORM_PRECIP = 0.70
Infra.BREAKER_STORM_WIND = 0.75
Infra.SABOTAGE_COOLDOWN_HOURS = 6
Infra.SABOTAGE_HEAT_SPIKE = 165
Infra.REGIONAL_EVENT_INTERVAL_HOURS = 36.0
Infra.TRANSITION_CUE_RADIUS = 40

Infra.TRANSITION_SOUNDS = {
    ONLINE   = { primary = "GeneratorStarting", fallback = "LightSwitch" },
    DEGRADED = { primary = "RadioStatic",       fallback = "LightSwitch" },
    BROWNOUT = { primary = "RadioStatic",       fallback = "LightSwitch" },
    TRIPPED  = { primary = "GeneratorStopping", fallback = "LightSwitch" },
}

Infra.REGIONAL_EVENTS = {
    ICE_STORM_SURGE = {
        kind = "ICE_STORM_SURGE",
        label = "Ice Storm Surge",
        durationHours = 4.0,
        wearMult = 2.0,
        brownoutBoost = true,
        description = "Heavy ice loading accelerating wear and brownouts across online power grids.",
    },
    TRANSFORMER_ARC_FIRE = {
        kind = "TRANSFORMER_ARC_FIRE",
        label = "Transformer Arc Fire",
        durationHours = 2.5,
        arcHeat = 85,
        description = "High-voltage fault tripping a station breaker and spiking local arc noise.",
    },
    SUPPLY_CONVOY_DROP = {
        kind = "SUPPLY_CONVOY_DROP",
        label = "Supply Convoy Drop",
        durationHours = 6.0,
        trustBonus = 8,
        description = "Marked emergency drop zone broadcast on 94.6 MHz, lifting camp morale and trust.",
    },
}

local REGIONAL_EVENT_ORDER = {
    "ICE_STORM_SURGE",
    "TRANSFORMER_ARC_FIRE",
    "SUPPLY_CONVOY_DROP",
}

Infra.SECTOR_ADJACENCY = {
    KL_Sector_Muldraugh       = { "KL_Sector_Rosewood", "KL_Sector_WestPoint", "KL_Sector_MarchRidge", "KL_Sector_Ekron" },
    KL_Sector_Rosewood        = { "KL_Sector_Muldraugh", "KL_Sector_MarchRidge", "KL_Sector_Riverside", "KL_Sector_EchoCreek", "KL_Sector_Ekron" },
    KL_Sector_Riverside       = { "KL_Sector_Rosewood", "KL_Sector_WestPoint", "KL_Sector_Ekron" },
    KL_Sector_WestPoint       = { "KL_Sector_Muldraugh", "KL_Sector_Riverside", "KL_Sector_LouisvilleSouth" },
    KL_Sector_MarchRidge      = { "KL_Sector_Muldraugh", "KL_Sector_Rosewood" },
    KL_Sector_LouisvilleSouth = { "KL_Sector_WestPoint" },
    KL_Sector_EchoCreek       = { "KL_Sector_Rosewood" },
    KL_Sector_Ekron           = { "KL_Sector_Riverside", "KL_Sector_Rosewood", "KL_Sector_Muldraugh" },
}

-------------------------------------------------------------------------------
-- Internal helpers
-------------------------------------------------------------------------------
local function newUtilityState(def)
    return {
        name = def.name,
        x = def.x,
        y = def.y,
        stage = 0,
        integrity = 0,
        status = "OFFLINE",
        totalRepairs = 0,
        lastUpdatedHour = 0,
        capacityKw = 0,
        loadKw = 0,
        loadRatio = 0,
        tieLineAssistKw = 0,
        brownoutActive = false,
        fuelOverrideHours = 0,
        overrideBoosted = false,
        breakerTripped = false,
        sabotageCooldownUntil = 0,
    }
end

local function ensureUtilityFields(util)
    if type(util) ~= "table" then
        return
    end
    util.capacityKw = tonumber(util.capacityKw) or 0
    util.loadKw = tonumber(util.loadKw) or 0
    util.loadRatio = tonumber(util.loadRatio) or 0
    util.tieLineAssistKw = tonumber(util.tieLineAssistKw) or 0
    util.brownoutActive = (util.brownoutActive == true)
    util.fuelOverrideHours = tonumber(util.fuelOverrideHours) or 0
    util.overrideBoosted = (util.overrideBoosted == true)
    util.breakerTripped = (util.breakerTripped == true)
    util.sabotageCooldownUntil = tonumber(util.sabotageCooldownUntil) or 0
end

local function newSectorState(def)
    return {
        id = def.id,
        name = def.name,
        bounds = KL.Util.deepCopy(def.bounds),
        power = newUtilityState(def.power),
        water = newUtilityState(def.water),
    }
end

local function refreshUtilityStatus(util)
    ensureUtilityFields(util)
    if util.breakerTripped then
        util.status = "TRIPPED"
        return util.status
    end
    if util.fuelOverrideHours > 0 then
        util.status = "OVERRIDE"
        return util.status
    end
    if util.stage < Infra.MAX_STAGE or util.integrity <= Infra.OFFLINE_THRESHOLD then
        if util.integrity <= 0 then
            util.integrity = 0
        end
        util.status = "OFFLINE"
    elseif util.integrity <= Infra.DEGRADED_THRESHOLD then
        util.status = "DEGRADED"
    else
        util.status = "ONLINE"
    end
    return util.status
end

local function getPerkLevel(playerObj, perkName)
    if playerObj == nil or Perks == nil then
        return 0
    end
    local okPerk, perk = KL.Util.safeField(Perks, perkName)
    if not okPerk or perk == nil then
        return 0
    end
    local ok, lvl = KL.Util.safeCall(playerObj, "getPerkLevel", perk)
    if ok and type(lvl) == "number" then
        return lvl
    end
    return 0
end

local function countInventoryItem(playerObj, fullType)
    if not playerObj or type(playerObj.getInventory) ~= "function" then
        return 0
    end
    local ok, inv = pcall(function() return playerObj:getInventory() end)
    if not ok or not inv then
        return 0
    end
    if type(inv.getCountTypeRecurse) == "function" then
        local ok2, cnt = pcall(function() return inv:getCountTypeRecurse(fullType) end)
        if ok2 and type(cnt) == "number" then
            return cnt
        end
    end
    if type(inv.getItemCount) == "function" then
        local ok2, cnt = pcall(function() return inv:getItemCount(fullType) end)
        if ok2 and type(cnt) == "number" then
            return cnt
        end
    end
    return 0
end

local function consumeInventoryItem(playerObj, fullType, count)
    if not playerObj or count <= 0 or type(playerObj.getInventory) ~= "function" then
        return false
    end
    local ok, inv = pcall(function() return playerObj:getInventory() end)
    if not ok or not inv then
        return false
    end
    local removed = 0
    for _ = 1, count do
        local item = nil
        if type(inv.getFirstTypeRecurse) == "function" then
            local ok2, found = pcall(function() return inv:getFirstTypeRecurse(fullType) end)
            if ok2 then
                item = found
            end
        end
        if item ~= nil then
            local okC, c = KL.Util.safeCall(item, "getContainer")
            if okC and c ~= nil and KL.Util.hasMethod(c, "Remove") then
                local okRm = KL.Util.safeCall(c, "Remove", item)
                if okRm then
                    if KL.Util and type(KL.Util.syncRemoveItem) == "function" then
                        KL.Util.syncRemoveItem(c, item)
                    end
                    removed = removed + 1
                end
            elseif KL.Util.hasMethod(inv, "RemoveOneOf") then
                local ok3 = KL.Util.safeCall(inv, "RemoveOneOf", fullType)
                if ok3 then
                    removed = removed + 1
                end
            end
        elseif KL.Util.hasMethod(inv, "RemoveOneOf") then
            local ok3 = KL.Util.safeCall(inv, "RemoveOneOf", fullType)
            if ok3 then
                removed = removed + 1
            end
        end
    end
    return removed >= count
end

local function grantXp(playerObj, perkName, amount)
    if playerObj == nil or not amount or amount <= 0 or Perks == nil then
        return
    end
    local okPerk, perk = KL.Util.safeField(Perks, perkName)
    if not okPerk or perk == nil then
        return
    end
    local ok, xpObj = KL.Util.safeCall(playerObj, "getXp")
    if ok and xpObj ~= nil then
        KL.Util.safeCall(xpObj, "AddXP", perk, amount)
    end
end

local function getWeatherSnapshot()
    local factor = 1.0
    local precip = 0
    local wind = 0
    local temp = 20
    if type(getClimateManager) == "function" then
        local ok, cm = pcall(getClimateManager)
        if ok and cm then
            if type(cm.getPrecipitationIntensity) == "function" then
                local ok2, v = pcall(function() return cm:getPrecipitationIntensity() end)
                if ok2 and type(v) == "number" then
                    precip = v
                    factor = factor + precip * 0.65
                end
            end
            if type(cm.getWindIntensity) == "function" then
                local ok2, v = pcall(function() return cm:getWindIntensity() end)
                if ok2 and type(v) == "number" then
                    wind = v
                    factor = factor + wind * 0.45
                end
            end
            if type(cm.getTemperature) == "function" then
                local ok2, v = pcall(function() return cm:getTemperature() end)
                if ok2 and type(v) == "number" then
                    temp = v
                    if temp < 0 then
                        factor = factor + 0.25
                    end
                end
            end
        end
    end
    return {
        factor = factor,
        precip = precip,
        wind = wind,
        temp = temp,
    }
end

local function isFuelSupportObject(obj)
    if not obj then
        return false
    end
    if type(instanceof) == "function" then
        local okG, isGen = pcall(instanceof, obj, "IsoGenerator")
        if okG and isGen then
            return true
        end
    end
    if type(obj.getSprite) == "function" then
        local okSp, sp = pcall(function() return obj:getSprite() end)
        if okSp and sp and type(sp.getName) == "function" then
            local okN, sname = pcall(function() return sp:getName() end)
            if okN and type(sname) == "string" then
                local low = string.lower(sname)
                if string.find(low, "generator", 1, true)
                    or string.find(low, "fuel", 1, true)
                    or string.find(low, "petrol", 1, true)
                    or string.find(low, "gasoline", 1, true)
                    or string.find(low, "metaldrum", 1, true) then
                    return true
                end
            end
        end
    end
    if type(obj.getObjectName) == "function" then
        local okON, oname = pcall(function() return obj:getObjectName() end)
        if okON and type(oname) == "string" then
            local low = string.lower(oname)
            if string.find(low, "generator", 1, true)
                or string.find(low, "fuel", 1, true)
                or string.find(low, "petrol", 1, true) then
                return true
            end
        end
    end
    if type(obj.getName) == "function" then
        local okNm, nm = pcall(function() return obj:getName() end)
        if okNm and type(nm) == "string" then
            local low = string.lower(nm)
            if (string.find(low, "generator", 1, true)
                or string.find(low, "fuel", 1, true)
                or (string.find(low, "barrel", 1, true) and not string.find(low, "rain", 1, true))) then
                return true
            end
        end
    end
    return false
end

local function hasNearbyFuelSupport(x, y, radius)
    if type(getCell) ~= "function" then
        return false
    end
    local okCell, cell = pcall(getCell)
    if not okCell or not cell or type(cell.getGridSquare) ~= "function" then
        return false
    end
    local cx = math.floor(tonumber(x) or 0)
    local cy = math.floor(tonumber(y) or 0)
    local r = math.max(1, math.floor(tonumber(radius) or Infra.OVERRIDE_SCAN_RADIUS or 8))
    for dx = -r, r do
        for dy = -r, r do
            local okSq, sq = KL.Util.safeCall(cell, "getGridSquare", cx + dx, cy + dy, 0)
            if okSq and sq ~= nil then
                local okO, objs = KL.Util.safeCall(sq, "getObjects")
                if okO and objs ~= nil then
                    local okSz, n = KL.Util.safeCall(objs, "size")
                    if okSz and type(n) == "number" and n > 0 then
                        for i = 0, n - 1 do
                            local okG, obj = KL.Util.safeCall(objs, "get", i)
                            if okG and isFuelSupportObject(obj) then
                                return true
                            end
                        end
                    end
                end
            end
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Public API
-------------------------------------------------------------------------------
function Infra.init()
    local root = KL.State.getRoot()
    local sectors = root.infrastructure.sectors
    local created = 0
    for i = 1, #Infra.SECTOR_DEFS do
        local def = Infra.SECTOR_DEFS[i]
        if not sectors[def.id] then
            sectors[def.id] = newSectorState(def)
            created = created + 1
        else
            ensureUtilityFields(sectors[def.id].power)
            ensureUtilityFields(sectors[def.id].water)
        end
    end
    Infra.recalculateGridLoads()
    if created > 0 then
        KL.Log.info("INFRA", "Initialized " .. tostring(created) .. " utility sectors.")
    end
    local anyPowerOnline = false
    local anyWaterOnline = false
    for _, sec in pairs(sectors) do
        if sec.power and (sec.power.status == "ONLINE" or sec.power.status == "DEGRADED" or sec.power.status == "OVERRIDE") then
            anyPowerOnline = true
        end
        if sec.water and (sec.water.status == "ONLINE" or sec.water.status == "DEGRADED" or sec.water.status == "OVERRIDE") then
            anyWaterOnline = true
        end
    end
    if root.infrastructure.powerControlActive == nil then
        root.infrastructure.powerControlActive = anyPowerOnline
    end
    if root.infrastructure.waterControlActive == nil then
        root.infrastructure.waterControlActive = anyWaterOnline
    end
    if root.infrastructure.worldControlActive == nil then
        root.infrastructure.worldControlActive = (root.infrastructure.powerControlActive == true)
            or (root.infrastructure.waterControlActive == true)
    end
    return sectors
end

function Infra.getSectors()
    local root = KL.State.getRoot()
    if KL.Util.tableCount(root.infrastructure.sectors) == 0 then
        Infra.init()
    end
    return root.infrastructure.sectors
end

function Infra.getSector(sectorId)
    local sectors = Infra.getSectors()
    return sectors[sectorId]
end

function Infra.getSectorIdForCoords(x, y)
    local sectors = Infra.getSectors()
    local px = tonumber(x) or 0
    local py = tonumber(y) or 0
    local bestId = nil
    local bestDist = math.huge
    for id, sec in pairs(sectors) do
        local b = sec.bounds
        if b and px >= b.x1 and px <= b.x2 and py >= b.y1 and py <= b.y2 then
            return id
        end
        if b then
            local cx = (b.x1 + b.x2) * 0.5
            local cy = (b.y1 + b.y2) * 0.5
            local d = KL.Util.dist2D(px, py, cx, cy)
            if d < bestDist then
                bestDist = d
                bestId = id
            end
        end
    end
    return bestId
end

function Infra.isPowerOnline(sectorId)
    local sec = Infra.getSector(sectorId)
    if not sec or not sec.power or sec.power.breakerTripped then
        return false
    end
    local st = sec.power.status
    return st == "ONLINE" or st == "DEGRADED" or st == "OVERRIDE"
end

function Infra.isWaterOnline(sectorId)
    local sec = Infra.getSector(sectorId)
    if not sec or not sec.water or sec.water.breakerTripped then
        return false
    end
    local st = sec.water.status
    return st == "ONLINE" or st == "DEGRADED" or st == "OVERRIDE"
end

local function triggerNearbyUtilitySound(util, soundSpec)
    if type(util) ~= "table" or type(soundSpec) ~= "table" then
        return false, nil
    end
    local lp = (KL.Util and type(KL.Util.getLocalPlayer) == "function")
        and KL.Util.getLocalPlayer() or nil
    if lp == nil then
        return false, nil
    end
    local okX, px = KL.Util.safeCall(lp, "getX")
    local okY, py = KL.Util.safeCall(lp, "getY")
    if not okX or not okY or type(px) ~= "number" or type(py) ~= "number" then
        return false, nil
    end
    local ux = tonumber(util.x) or 0
    local uy = tonumber(util.y) or 0
    local dist = KL.Util.dist2D(px, py, ux, uy)
    if dist > (Infra.TRANSITION_CUE_RADIUS or 40) then
        return false, nil
    end

    local sq = nil
    if type(getCell) == "function" then
        local okCell, cell = pcall(getCell)
        if okCell and cell ~= nil then
            local okSq, foundSq = KL.Util.safeCall(cell, "getGridSquare", math.floor(ux), math.floor(uy), 0)
            if okSq and foundSq ~= nil then
                sq = foundSq
            end
        end
    end

    local played = nil
    local isolated = (KL.State ~= nil and KL.State._overrideRoot ~= nil)
    if type(getSoundManager) == "function" then
        local okSM, sm = pcall(getSoundManager)
        if okSM and sm ~= nil and (not isolated or type(sm) == "table") then
            if sq ~= nil and (type(sm) == "table" or type(sq) ~= "table") and KL.Util.hasMethod(sm, "PlayWorldSound") then
                local okP = KL.Util.safeCall(sm, "PlayWorldSound", soundSpec.primary, sq, 0, Infra.TRANSITION_CUE_RADIUS, 0.85, false)
                if okP then
                    played = soundSpec.primary
                end
            elseif KL.Util.hasMethod(sm, "playSound") then
                local okP = KL.Util.safeCall(sm, "playSound", soundSpec.primary)
                if okP then
                    played = soundSpec.primary
                end
            elseif KL.Util.hasMethod(sm, "PlaySound") then
                local okP = KL.Util.safeCall(sm, "PlaySound", soundSpec.primary, false, 0.8)
                if okP then
                    played = soundSpec.primary
                end
            end
        end
    end

    if not played and sq ~= nil and (not isolated or type(sq) == "table") and KL.Util.hasMethod(sq, "playSound") then
        local okSqS = KL.Util.safeCall(sq, "playSound", soundSpec.primary)
        if okSqS then
            played = soundSpec.primary
        end
    end
    if not played and (not isolated or type(lp) == "table") and KL.Util.hasMethod(lp, "playSound") then
        local okLpS = KL.Util.safeCall(lp, "playSound", soundSpec.fallback)
        if okLpS then
            played = soundSpec.fallback
        end
    end

    return true, played
end

function Infra.playUtilityTransitionCue(sector, utilityType, prevStatus, nextStatus)
    if type(nextStatus) ~= "string" or nextStatus == "" or prevStatus == nextStatus then
        return false, "no_transition"
    end
    local soundSpec = Infra.TRANSITION_SOUNDS[nextStatus]
    if not soundSpec then
        return false, "unsupported_status"
    end

    local sec = sector
    if type(sec) == "string" then
        sec = Infra.getSector(sec)
    end
    if type(sec) ~= "table" then
        return false, "unknown_sector"
    end
    local util = sec[utilityType]
    if type(util) ~= "table" then
        return false, "invalid_utility"
    end

    local secName = tostring(sec.name or sec.id or "Sector")
    local msg = string.format("Utility transition [%s -> %s] at %s %s (cue=%s)",
        tostring(prevStatus or "NONE"), nextStatus, secName, tostring(utilityType), soundSpec.primary)
    if nextStatus == "ONLINE" then
        KL.Log.info("INFRA", msg)
    else
        KL.Log.warn("INFRA", msg)
    end

    if KL.WorldProps and type(KL.WorldProps.onUtilityTransition) == "function" then
        pcall(KL.WorldProps.onUtilityTransition, sec.id, utilityType, nextStatus)
    end

    local isNearby, playedSound = triggerNearbyUtilitySound(util, soundSpec)
    return true, {
        sectorId = sec.id,
        utilityType = utilityType,
        prevStatus = prevStatus,
        nextStatus = nextStatus,
        nearby = isNearby,
        soundPlayed = playedSound,
        expectedSound = soundSpec.primary,
    }
end

-------------------------------------------------------------------------------
-- Cascading Grid Load, Tie-Line Assist & Brownouts
-------------------------------------------------------------------------------
function Infra.recalculateGridLoads()
    local root = KL.State.getRoot()
    local sectors = root.infrastructure.sectors
    local allowBrownouts = KL.Config.get("EnableBrownouts") == true
    local prevBrownout = {}

    -- Pass 1: base capacity & local demand per sector
    for sid, sec in pairs(sectors) do
        local p = sec.power
        local w = sec.water
        ensureUtilityFields(p)
        ensureUtilityFields(w)
        prevBrownout[sid] = (p.brownoutActive == true)

        local cap = 0
        if p.status == "ONLINE" then
            cap = 100
        elseif p.status == "DEGRADED" then
            cap = 70
        elseif p.status == "OVERRIDE" then
            cap = 65
        end
        p.capacityKw = cap
        p.tieLineAssistKw = 0
        p.baseGridLoadKw = 0

        local load = 0
        if cap > 0 then
            load = 35
            if w.status == "ONLINE" or w.status == "DEGRADED" or w.status == "OVERRIDE" then
                load = load + 25
            end
            if root.enclaves then
                for _, enc in pairs(root.enclaves) do
                    if enc.sectorId == sid then
                        local tier = KL.Util.getBestEnclaveRelationTier(enc, nil)
                        if tier == "FRIENDLY" or tier == "ALLIED" then
                            load = load + 12
                        end
                    end
                end
            end
            -- Player compound nodes (junction boxes, floodlights, alarms, beacons)
            local BG = KL.BaseGrid
            if type(BG) == "table" and type(BG.getTotalLoadKwForSector) == "function" then
                local okBg, bgKw = pcall(BG.getTotalLoadKwForSector, sid)
                bgKw = okBg and tonumber(bgKw) or 0
                if bgKw and bgKw > 0 then
                    p.baseGridLoadKw = bgKw
                    load = load + bgKw
                end
            end
        end
        p.loadKw = load
        p.loadRatio = (cap > 0) and KL.Util.round(load / cap, 2) or 0
        p.brownoutActive = false
    end

    -- Pass 2: tie-line assist from adjacent ONLINE sectors with spare capacity
    local ids = KL.Util.sortedKeys(sectors)
    for i = 1, #ids do
        local sid = ids[i]
        local sec = sectors[sid]
        local p = sec.power
        if p.capacityKw > 0 and (p.status == "DEGRADED" or p.status == "OVERRIDE" or p.loadRatio > 0.85) then
            local neighbors = Infra.SECTOR_ADJACENCY[sid] or {}
            for j = 1, #neighbors do
                local donor = sectors[neighbors[j]]
                if donor and donor.power and donor.power.status == "ONLINE" and donor.power.loadRatio < 0.70 then
                    p.tieLineAssistKw = p.tieLineAssistKw + 20
                    p.capacityKw = p.capacityKw + 20
                    donor.power.loadKw = donor.power.loadKw + 12
                    donor.power.loadRatio = KL.Util.round(donor.power.loadKw / donor.power.capacityKw, 2)
                    p.loadRatio = KL.Util.round(p.loadKw / p.capacityKw, 2)
                    break
                end
            end
        end
    end

    -- Pass 3: flag brownouts & emit transition cues
    local activeEvt = Infra.getActiveRegionalEvent()
    local iceSurge = (activeEvt ~= nil and activeEvt.kind == "ICE_STORM_SURGE")
    for i = 1, #ids do
        local sid = ids[i]
        local sec = sectors[sid]
        local p = sec.power
        local highLoad = (p.loadRatio > (iceSurge and 0.65 or 0.92))
        if allowBrownouts and p.capacityKw > 0 and (p.status == "DEGRADED" or highLoad or iceSurge) then
            p.brownoutActive = true
        else
            p.brownoutActive = false
        end
        local wasB = (prevBrownout[sid] == true)
        if p.brownoutActive and not wasB then
            Infra.playUtilityTransitionCue(sec, "power", p.status, "BROWNOUT")
        elseif (not p.brownoutActive) and wasB and p.status == "ONLINE" then
            Infra.playUtilityTransitionCue(sec, "power", "BROWNOUT", "ONLINE")
        end
    end

    -- Pass 4: update base-grid priority load shedding to match updated capacity & brownouts
    if KL.BaseGrid and type(KL.BaseGrid.evaluateBrownoutShedding) == "function" then
        pcall(KL.BaseGrid.evaluateBrownoutShedding)
    end
end

function Infra.isBrownoutFlickerOff(sectorId, tickSeed)
    local sec = Infra.getSector(sectorId)
    if not sec or not sec.power or not sec.power.brownoutActive then
        return false
    end
    local seed = math.floor(tonumber(tickSeed) or 0)
    -- Deterministic ~30% flicker window
    return ((seed * 7 + string.len(tostring(sectorId))) % 10) < 3
end

function Infra.findNearestFacility(x, y, maxDist)
    local limit = tonumber(maxDist) or 45
    local sectors = Infra.getSectors()
    local best = nil
    local bestDist = limit
    for id, sec in pairs(sectors) do
        local dp = KL.Util.dist2D(x, y, sec.power.x, sec.power.y)
        if dp <= bestDist then
            bestDist = dp
            best = {
                sectorId = id,
                sectorName = sec.name,
                utilityType = "power",
                facilityName = sec.power.name,
                x = sec.power.x,
                y = sec.power.y,
                distance = dp,
                data = sec.power,
            }
        end
        local dw = KL.Util.dist2D(x, y, sec.water.x, sec.water.y)
        if dw <= bestDist then
            bestDist = dw
            best = {
                sectorId = id,
                sectorName = sec.name,
                utilityType = "water",
                facilityName = sec.water.name,
                x = sec.water.x,
                y = sec.water.y,
                distance = dw,
                data = sec.water,
            }
        end
    end
    return best
end

function Infra.getStageSpec(utilityType, nextStage)
    local list = (utilityType == "water") and Infra.WATER_STAGES or Infra.POWER_STAGES
    return list[nextStage]
end

function Infra.getScaledRequirements(stageSpec)
    if not stageSpec then
        return nil
    end
    local mult = KL.Config.getDifficultyMultiplier()
    local scaled = {
        stage = stageSpec.stage,
        label = stageSpec.label,
        skills = {},
        items = {},
        xp = KL.Util.deepCopy(stageSpec.xp),
        integrityGain = stageSpec.integrityGain,
    }
    for perk, lvl in pairs(stageSpec.skills) do
        if mult < 0.8 then
            scaled.skills[perk] = math.max(1, lvl - 1)
        elseif mult > 1.2 then
            scaled.skills[perk] = math.min(10, lvl + 1)
        else
            scaled.skills[perk] = lvl
        end
    end
    for i = 1, #stageSpec.items do
        local req = stageSpec.items[i]
        local cnt = math.max(1, math.floor(req.count * mult + 0.5))
        scaled.items[#scaled.items + 1] = {
            type = req.type,
            count = cnt,
        }
    end
    return scaled
end

function Infra.canPerformRepair(playerObj, sectorId, utilityType)
    local sec = Infra.getSector(sectorId)
    if not sec then
        return false, "unknown_sector", nil
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility", nil
    end
    local util = sec[utilityType]
    local isMaintenance = (util.stage >= Infra.MAX_STAGE)
    local targetStage = isMaintenance and Infra.MAX_STAGE or (util.stage + 1)
    if isMaintenance and util.integrity >= 95 then
        return false, "already_optimal", nil
    end

    local rawSpec = Infra.getStageSpec(utilityType, isMaintenance and 1 or targetStage)
    local req = Infra.getScaledRequirements(rawSpec)
    if not req then
        return false, "missing_spec", nil
    end

    if isMaintenance then
        -- Routine maintenance uses fewer materials
        req.items = { req.items[1] }
        req.integrityGain = 35
    end

    if not playerObj then
        return false, "no_player", req
    end

    local missing = {}
    for perk, needLvl in pairs(req.skills) do
        local have = getPerkLevel(playerObj, perk)
        if have < needLvl then
            missing[#missing + 1] = perk .. " " .. tostring(have) .. "/" .. tostring(needLvl)
        end
    end
    for i = 1, #req.items do
        local it = req.items[i]
        local have = countInventoryItem(playerObj, it.type)
        if have < it.count then
            missing[#missing + 1] = it.type .. " " .. tostring(have) .. "/" .. tostring(it.count)
        end
    end

    if #missing > 0 then
        return false, "missing_requirements:" .. table.concat(missing, ", "), req
    end
    return true, isMaintenance and "maintenance" or "upgrade", req
end

function Infra.performRepair(playerObj, sectorId, utilityType, bypassChecks)
    local sec = Infra.getSector(sectorId)
    if not sec then
        return false, "unknown_sector"
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility"
    end
    local util = sec[utilityType]
    local isMaintenance = (util.stage >= Infra.MAX_STAGE)
    local req = nil

    if not bypassChecks then
        local ok, reason, spec = Infra.canPerformRepair(playerObj, sectorId, utilityType)
        if not ok then
            return false, reason
        end
        req = spec
        for i = 1, #req.items do
            local it = req.items[i]
            consumeInventoryItem(playerObj, it.type, it.count)
        end
        for perk, xpVal in pairs(req.xp) do
            grantXp(playerObj, perk, xpVal)
        end
    else
        local rawSpec = Infra.getStageSpec(utilityType, isMaintenance and 1 or (util.stage + 1))
        req = Infra.getScaledRequirements(rawSpec)
    end

    local prevStatus = util.status
    if not isMaintenance then
        util.stage = math.min(Infra.MAX_STAGE, util.stage + 1)
    end
    local gain = (req and req.integrityGain) or 34
    util.integrity = KL.Util.clamp(util.integrity + gain, 0, 100)
    util.totalRepairs = (util.totalRepairs or 0) + 1
    util.lastUpdatedHour = KL.Util.getGameHours()

    if util.stage >= Infra.MAX_STAGE and util.integrity < 60 then
        util.integrity = 60
    end
    local newStatus = refreshUtilityStatus(util)
    if newStatus ~= prevStatus then
        Infra.playUtilityTransitionCue(sec, utilityType, prevStatus, newStatus)
    end
    local root = KL.State.getRoot()
    if newStatus == "ONLINE" or newStatus == "OVERRIDE" then
        if utilityType == "power" then
            root.infrastructure.powerControlActive = true
        elseif utilityType == "water" then
            root.infrastructure.waterControlActive = true
        end
        root.infrastructure.worldControlActive = true
    end
    if newStatus == "ONLINE" and KL.Milestones then
        KL.Milestones.increment("stationsRestored", 1)
    end
    if KL.Radio then
        KL.Radio.broadcast("GRID", string.format("%s %s repaired to stage %d/3 (%s).",
            sec.name, utilityType, util.stage, newStatus), sectorId, { x = util.x, y = util.y })
    end

    -- Loud work generates minor heat
    if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
        KL.HordeDirector.addHeat(util.x, util.y, 18, "utility_repair", 1)
    end

    -- Notify nearby enclaves positively when restoring infrastructure
    if newStatus == "ONLINE" and KL.NPCBrain and type(KL.NPCBrain.onUtilityRestored) == "function" then
        KL.NPCBrain.onUtilityRestored(sectorId, utilityType, util.x, util.y)
    end

    Infra.recalculateGridLoads()
    local lp = playerObj or (KL.Util and type(KL.Util.getLocalPlayer) == "function" and KL.Util.getLocalPlayer() or nil)
    if lp then
        Infra.applySectorGridToWorld(lp, true)
    end
    KL.Log.info("INFRA", string.format("%s %s -> stage %d/3, integrity %.0f%% (%s)",
        sec.name, utilityType, util.stage, util.integrity, newStatus))
    KL.State.transmit()
    return true, newStatus
end

-------------------------------------------------------------------------------
-- Storm Breaker Trips & Resets
-------------------------------------------------------------------------------
function Infra.tripBreaker(sectorId, utilityType, reason)
    local sec = Infra.getSector(sectorId)
    if not sec then
        return false, "unknown_sector"
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility"
    end
    local util = sec[utilityType]
    ensureUtilityFields(util)
    if util.breakerTripped then
        return false, "already_tripped"
    end

    local prevStatus = util.status
    util.breakerTripped = true
    util.status = "TRIPPED"
    util.lastUpdatedHour = KL.Util.getGameHours()
    Infra.playUtilityTransitionCue(sec, utilityType, prevStatus, "TRIPPED")

    if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
        KL.HordeDirector.addHeat(util.x, util.y, 16, "breaker_arc", 1)
    end
    if KL.Radio then
        local why = (reason == "storm") and "heavy storm surge" or tostring(reason or "fault")
        KL.Radio.broadcast("GRID", string.format("%s %s breaker tripped (%s). Manual reset required.",
            sec.name, utilityType, why), sectorId, { x = util.x, y = util.y })
    end
    Infra.recalculateGridLoads()
    local lp = (KL.Util and type(KL.Util.getLocalPlayer) == "function") and KL.Util.getLocalPlayer() or nil
    if lp then
        Infra.applySectorGridToWorld(lp, true)
    end
    KL.Log.warn("INFRA", string.format("Breaker tripped: %s %s (%s)", sec.name, utilityType, tostring(reason or "fault")))
    KL.State.transmit()
    return true, "TRIPPED"
end

function Infra.resetBreaker(playerObj, sectorId, utilityType, bypassChecks)
    local sec = Infra.getSector(sectorId)
    if not sec then
        return false, "unknown_sector"
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility"
    end
    local util = sec[utilityType]
    ensureUtilityFields(util)
    if not util.breakerTripped then
        return false, "not_tripped"
    end

    if not bypassChecks then
        local elecLvl = getPerkLevel(playerObj, "Electricity")
        if elecLvl < 1 then
            local usedFuse = consumeInventoryItem(playerObj, "KnoxLegacy.KL_BreakerFusePack", 1)
            if not usedFuse then
                return false, "requires_electrical_1_or_fuse_pack"
            end
        end
    end

    local prevStatus = util.status
    util.breakerTripped = false
    util.lastUpdatedHour = KL.Util.getGameHours()
    local newStatus = refreshUtilityStatus(util)
    if newStatus ~= prevStatus then
        Infra.playUtilityTransitionCue(sec, utilityType, prevStatus, newStatus)
    end

    if KL.Radio then
        KL.Radio.broadcast("GRID", string.format("%s %s breaker reset -> %s.",
            sec.name, utilityType, newStatus), sectorId, { x = util.x, y = util.y })
    end
    Infra.recalculateGridLoads()
    local lp = playerObj or (KL.Util and type(KL.Util.getLocalPlayer) == "function" and KL.Util.getLocalPlayer() or nil)
    if lp then
        Infra.applySectorGridToWorld(lp, true)
    end
    KL.Log.info("INFRA", string.format("Breaker reset: %s %s -> %s", sec.name, utilityType, newStatus))
    KL.State.transmit()
    return true, newStatus
end

-------------------------------------------------------------------------------
-- Emergency Fuel Override (Bridge State) & Sabotage / Siren Triggers
-------------------------------------------------------------------------------
function Infra.activateFuelOverride(playerObj, sectorId, utilityType, bypassChecks, overrideOpts)
    local sec = Infra.getSector(sectorId)
    if not sec then
        return false, "unknown_sector"
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility"
    end
    local util = sec[utilityType]
    ensureUtilityFields(util)
    local opts = (type(overrideOpts) == "table") and overrideOpts or {}
    if util.stage < 1 and not bypassChecks then
        return false, "requires_stage_1"
    end
    if not bypassChecks and opts.skipItemConsume ~= true then
        local usedBypass = consumeInventoryItem(playerObj, "KnoxLegacy.KL_FuelBypassKit", 1)
        if not usedBypass then
            local usedFuel = consumeInventoryItem(playerObj, "Base.PetrolCan", 1)
            if not usedFuel then
                return false, "missing_bypass_or_fuel"
            end
        end
    end

    local boosted = (opts.boosted ~= nil) and (opts.boosted == true)
        or hasNearbyFuelSupport(util.x, util.y, Infra.OVERRIDE_SCAN_RADIUS or 8)
    local duration = tonumber(opts.durationHours)
        or (boosted and Infra.OVERRIDE_MAX_HOURS or Infra.OVERRIDE_DURATION_HOURS)
    util.fuelOverrideHours = duration
    util.overrideBoosted = boosted
    util.breakerTripped = false
    util.status = "OVERRIDE"
    util.lastUpdatedHour = KL.Util.getGameHours()
    local root = KL.State.getRoot()
    if utilityType == "power" then
        root.infrastructure.powerControlActive = true
    elseif utilityType == "water" then
        root.infrastructure.waterControlActive = true
    end
    root.infrastructure.worldControlActive = true

    if KL.HordeDirector then
        KL.HordeDirector.addHeat(util.x, util.y, 45, "fuel_override", 2)
    end
    if KL.Radio then
        local boostNote = ""
        if type(opts.boostLabel) == "string" and opts.boostLabel ~= "" then
            boostNote = " [" .. opts.boostLabel .. "]"
        elseif boosted then
            boostNote = " [nearby fuel boost]"
        end
        KL.Radio.broadcast("GRID", string.format("Emergency fuel override active at %s (%dh bridge%s). Expect heavy noise.",
            util.name, duration, boostNote), sectorId, { x = util.x, y = util.y })
    end
    Infra.recalculateGridLoads()
    local lp = playerObj or (KL.Util and type(KL.Util.getLocalPlayer) == "function" and KL.Util.getLocalPlayer() or nil)
    if lp then
        Infra.applySectorGridToWorld(lp, true)
    end
    KL.Log.warn("INFRA", string.format("Fuel override activated: %s %s (%dh, boosted=%s)",
        sec.name, utilityType, duration, tostring(boosted)))
    KL.State.transmit()
    return true, "OVERRIDE"
end

function Infra.triggerSabotagePulse(playerObj, sectorId, utilityType, targetCoords, bypassChecks)
    local sec = Infra.getSector(sectorId)
    if not sec then
        return false, "unknown_sector"
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility"
    end
    local util = sec[utilityType]
    ensureUtilityFields(util)
    local nowHour = KL.Util.getGameHours()
    if not bypassChecks and nowHour < (util.sabotageCooldownUntil or 0) then
        local rem = KL.Util.round(util.sabotageCooldownUntil - nowHour, 1)
        return false, "cooldown:" .. tostring(rem) .. "h"
    end

    util.sabotageCooldownUntil = nowHour + Infra.SABOTAGE_COOLDOWN_HOURS
    if util.integrity > 0 then
        util.integrity = KL.Util.clamp(util.integrity - 12, 0, 100)
        refreshUtilityStatus(util)
    end

    local tx = (targetCoords and tonumber(targetCoords.x)) or util.x
    local ty = (targetCoords and tonumber(targetCoords.y)) or util.y

    if KL.HordeDirector then
        KL.HordeDirector.addHeat(tx, ty, Infra.SABOTAGE_HEAT_SPIKE, "sabotage_siren", 2)
        KL.HordeDirector.computeMigrationVectors()
        KL.HordeDirector.executeMigrationStep()
    end
    if KL.HordeDirector and type(KL.HordeDirector.emitSafeWorldSound) == "function" then
        KL.HordeDirector.emitSafeWorldSound(playerObj, tx, ty, 0, 220, 140)
    elseif type(addSound) == "function" then
        pcall(addSound, playerObj, math.floor(tx), math.floor(ty), 0, 220, 140)
    end
    if KL.Milestones then
        KL.Milestones.increment("sabotagesTriggered", 1)
    end
    if KL.Radio then
        local label = (utilityType == "power") and "Substation overload alarm" or "Pump station purge siren"
        KL.Radio.broadcast("ALERT", string.format("%s triggered in %s! Massive horde draw detected.",
            label, sec.name), sectorId, { x = tx, y = ty })
    end
    Infra.recalculateGridLoads()
    KL.Log.warn("INFRA", string.format("Sabotage siren triggered at %s -> (%.0f, %.0f)", util.name, tx, ty))
    KL.State.transmit()
    return true, { x = tx, y = ty, cooldownHours = Infra.SABOTAGE_COOLDOWN_HOURS }
end

-------------------------------------------------------------------------------
-- Live world power/water control (SandboxOptions, light switches, plumbing)
-------------------------------------------------------------------------------
local function getSandboxModifier(key)
    if type(getSandboxOptions) == "function" then
        local okSO, so = pcall(getSandboxOptions)
        if okSO and so ~= nil then
            local okOpt, opt = KL.Util.safeCall(so, "getOptionByName", key)
            if okOpt and opt ~= nil then
                local okV, val = KL.Util.safeCall(opt, "getValue")
                if okV and type(val) == "number" then
                    return val
                end
            end
        end
    end
    if type(SandboxVars) == "table" and type(SandboxVars[key]) == "number" then
        return SandboxVars[key]
    end
    return nil
end

local function setSandboxModifier(key, value)
    if type(getSandboxOptions) == "function" then
        local okSO, so = pcall(getSandboxOptions)
        if okSO and so ~= nil then
            local okOpt, opt = KL.Util.safeCall(so, "getOptionByName", key)
            if okOpt and opt ~= nil then
                KL.Util.safeCall(opt, "setValue", value)
            end
            KL.Util.safeCall(so, "set", key, value)
            KL.Util.safeCall(so, "applySettings")
        end
    end
    if type(SandboxVars) == "table" then
        SandboxVars[key] = value
    end
end

local function getNightsSurvivedSafe()
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getNightsSurvived) == "function" then
            local okN, nights = pcall(function() return gt:getNightsSurvived() end)
            if okN and type(nights) == "number" then
                return nights
            end
        end
    end
    return nil
end

local function isOutdoorWaterCollector(obj)
    if not obj then
        return true
    end
    if type(instanceof) == "function" then
        local okT, isThump = pcall(instanceof, obj, "IsoThumpable")
        if okT and isThump then
            return true
        end
    end
    if type(obj.getSprite) == "function" then
        local okSp, sp = pcall(function() return obj:getSprite() end)
        if okSp and sp and type(sp.getName) == "function" then
            local okN, sname = pcall(function() return sp:getName() end)
            if okN and type(sname) == "string" then
                local low = string.lower(sname)
                if string.find(low, "barrel", 1, true) or string.find(low, "rain", 1, true) or string.find(low, "trough", 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

local function isIndoorWaterFixture(sq, obj)
    if not sq or not obj or isOutdoorWaterCollector(obj) then
        return false, nil
    end
    if type(sq.getRoom) == "function" then
        local okR, room = pcall(function() return sq:getRoom() end)
        if not okR or room == nil then
            return false, nil
        end
    end
    local fc = nil
    if type(obj.getFluidContainer) == "function" then
        local okFC, c = pcall(function() return obj:getFluidContainer() end)
        if okFC and c ~= nil then
            fc = c
            return true, fc
        end
    end
    if type(obj.hasFluid) == "function" then
        local okHF, hf = pcall(function() return obj:hasFluid() end)
        if okHF and hf == true then
            return true, fc
        end
    end
    if type(obj.getUsesExternalWaterSource) == "function" then
        local okE, usesExt = pcall(function() return obj:getUsesExternalWaterSource() end)
        if okE and usesExt == true then
            return true, fc
        end
    end
    return false, nil
end

function Infra.applySectorGridToWorld(playerObj, forceNow)
    if KL.State and KL.State._overrideRoot ~= nil then
        return 0
    end
    local root = KL.State.getRoot()
    local infra = root.infrastructure
    local powerControlled = (infra.powerControlActive == true)
    local waterControlled = (infra.waterControlActive == true)
    if not forceNow and not powerControlled and not waterControlled and not infra.worldControlActive then
        return 0
    end
    if playerObj == nil then
        return 0
    end
    local okX, px = KL.Util.safeCall(playerObj, "getX")
    local okY, py = KL.Util.safeCall(playerObj, "getY")
    if not okX or not okY or type(px) ~= "number" or type(py) ~= "number" then
        return 0
    end
    local sectorId = Infra.getSectorIdForCoords(px, py)
    if not sectorId then
        return 0
    end

    -- Capture original vanilla sandbox shutoff days before ever mutating them
    if infra.origElecShutModifier == nil then
        local curElec = getSandboxModifier("ElecShutModifier")
        if curElec ~= nil and curElec ~= 2147483647 and curElec ~= -1 then
            infra.origElecShutModifier = curElec
        end
    end
    if infra.origWaterShutModifier == nil then
        local curWater = getSandboxModifier("WaterShutModifier")
        if curWater ~= nil and curWater ~= 2147483647 and curWater ~= -1 then
            infra.origWaterShutModifier = curWater
        end
    end

    local nights = getNightsSurvivedSafe()
    local vanillaPowerStillOn = (nights ~= nil and type(infra.origElecShutModifier) == "number"
        and infra.origElecShutModifier >= 0 and nights < infra.origElecShutModifier)
    local vanillaWaterStillOn = (nights ~= nil and type(infra.origWaterShutModifier) == "number"
        and infra.origWaterShutModifier >= 0 and nights < infra.origWaterShutModifier)

    local powerOn = Infra.isPowerOnline(sectorId)
    local waterOn = Infra.isWaterOnline(sectorId)
    local flickerOff = Infra.isBrownoutFlickerOff(sectorId, math.floor(KL.Util.getGameHours() * 60))
    local effectivePower = (powerOn and (not flickerOff)) or ((not powerOn) and vanillaPowerStillOn)
    local effectiveWater = waterOn or ((not waterOn) and vanillaWaterStillOn)

    -- In SP only, update global shutoff modifiers independently for power vs water.
    -- In MP, avoid thrashing global SandboxOptions across players in different sectors;
    -- rely on per-square electricity & indoor fixture synchronization below.
    if not KL.Util.isServerSide() then
        if powerControlled or forceNow then
            setSandboxModifier("ElecShutModifier", effectivePower and 2147483647 or -1)
            if type(getWorld) == "function" then
                local okW, world = pcall(getWorld)
                if okW and world and type(world.setHydroPowerOn) == "function" then
                    pcall(function() world:setHydroPowerOn(effectivePower) end)
                end
            end
        end
        if waterControlled or forceNow then
            setSandboxModifier("WaterShutModifier", effectiveWater and 2147483647 or -1)
        end
    end

    if type(getCell) ~= "function" then
        return 0
    end
    local okCell, cell = pcall(getCell)
    if not okCell or not cell then
        return 0
    end

    local touched = 0
    local cx = math.floor(px)
    local cy = math.floor(py)
    local baseZ = 0
    if type(playerObj.getZ) == "function" then
        local okZ, zv = pcall(function() return playerObj:getZ() end)
        if okZ and type(zv) == "number" then
            baseZ = math.floor(zv)
        end
    end
    local minZ = math.max(0, baseZ - 1)
    local maxZ = math.min(2, baseZ + 1)

    for z = minZ, maxZ do
        for dx = -16, 16 do
            for dy = -16, 16 do
                local okSq, sq = pcall(function() return cell:getGridSquare(cx + dx, cy + dy, z) end)
                if okSq and sq then
                    if (powerControlled or forceNow) and type(sq.setHaveElectricity) == "function" then
                        pcall(function() sq:setHaveElectricity(effectivePower) end)
                    end
                    local okO, objs = KL.Util.safeCall(sq, "getObjects")
                    if okO and objs ~= nil then
                        local okSz, n = KL.Util.safeCall(objs, "size")
                        if okSz and type(n) == "number" and n > 0 then
                            local okFW, fluidWater = KL.Util.safeField(FluidType, "Water")
                            for i = 0, n - 1 do
                                local okObj, obj = KL.Util.safeCall(objs, "get", i)
                                if okObj and obj ~= nil then
                                    -- Flip indoor light switches and streetlamps
                                    if (powerControlled or forceNow) and type(instanceof) == "function" then
                                        local okLS, isLS = pcall(instanceof, obj, "IsoLightSwitch")
                                        if okLS and isLS then
                                            KL.Util.safeCall(obj, "setActive", effectivePower)
                                            KL.Util.safeCall(obj, "switchLight", effectivePower)
                                            touched = touched + 1
                                        end
                                    end
                                    -- Sync indoor plumbed water fixtures strictly (skip walls/furniture/rain barrels)
                                    if (waterControlled or forceNow) and math.abs(dx) <= 14 and math.abs(dy) <= 14 then
                                        local isFixture, fc = isIndoorWaterFixture(sq, obj)
                                        if isFixture then
                                            if effectiveWater then
                                                KL.Util.safeCall(obj, "setUsesExternalWaterSource", true)
                                                if fc ~= nil and okFW and fluidWater ~= nil
                                                    and KL.Util.hasMethod(fc, "getAmount")
                                                    and KL.Util.hasMethod(fc, "addFluid") then
                                                    local okA, amt = KL.Util.safeCall(fc, "getAmount")
                                                    if okA and type(amt) == "number" and amt < 20 then
                                                        KL.Util.safeCall(fc, "addFluid", fluidWater, 25 - amt)
                                                    end
                                                elseif okFW and fluidWater ~= nil
                                                    and KL.Util.hasMethod(obj, "getFluidAmount")
                                                    and KL.Util.hasMethod(obj, "addFluid") then
                                                    local okA, amt = KL.Util.safeCall(obj, "getFluidAmount")
                                                    if okA and type(amt) == "number" and amt < 20 then
                                                        KL.Util.safeCall(obj, "addFluid", fluidWater, 25 - amt)
                                                    end
                                                elseif FluidType == nil
                                                    and KL.Util.hasMethod(obj, "getWaterAmount")
                                                    and KL.Util.hasMethod(obj, "setWaterAmount") then
                                                    local okA, amt = KL.Util.safeCall(obj, "getWaterAmount")
                                                    if okA and type(amt) == "number" and amt < 20 then
                                                        KL.Util.safeCall(obj, "setWaterAmount", 25)
                                                    end
                                                end
                                            else
                                                -- Never unplumb player-plumbed sinks connected to rooftop rain barrels
                                                local hasExternalBarrel = false
                                                local okExt, extSrc = KL.Util.safeCall(obj, "FindExternalWaterSource")
                                                if okExt and extSrc ~= nil then
                                                    hasExternalBarrel = true
                                                end
                                                if not hasExternalBarrel then
                                                    KL.Util.safeCall(obj, "setUsesExternalWaterSource", false)
                                                end
                                            end
                                            touched = touched + 1
                                        end
                                    end
                                end
                            end
                        end
                    end
                    if math.abs(dx) <= 4 and math.abs(dy) <= 4 then
                        local okMd, md = KL.Util.safeCall(sq, "getModData")
                        if okMd and type(md) == "table" then
                            md.KL_SectorPower = effectivePower
                            md.KL_SectorWater = effectiveWater
                            touched = touched + 1
                        end
                    end
                end
            end
        end
    end
    return touched
end

function Infra.syncLoadedChunkForPlayer(playerObj)
    return Infra.applySectorGridToWorld(playerObj, false)
end

-------------------------------------------------------------------------------
-- Periodic simulation tick
-------------------------------------------------------------------------------
function Infra.tickInfrastructure(deltaHours)
    local dt = tonumber(deltaHours) or 0
    if dt <= 0 then
        return 0
    end
    local wearMult = tonumber(KL.Config.get("GridWearMultiplier")) or 1.0
    local weather = getWeatherSnapshot()
    local weatherFactor = weather.factor
    local activeEvt = Infra.getActiveRegionalEvent()
    local iceSurgeWear = (activeEvt and activeEvt.kind == "ICE_STORM_SURGE")
        and ((Infra.REGIONAL_EVENTS.ICE_STORM_SURGE and Infra.REGIONAL_EVENTS.ICE_STORM_SURGE.wearMult) or 2.0)
        or 1.0
    local stormHeavy = (weather.precip >= Infra.BREAKER_STORM_PRECIP) or (weather.wind >= Infra.BREAKER_STORM_WIND)
        or (activeEvt ~= nil and activeEvt.kind == "ICE_STORM_SURGE")
    local hourSeed = math.floor(KL.Util.getGameHours() * 10)
    local sectors = Infra.getSectors()
    local changed = 0
    local onlinePowerCount = 0

    local function shouldTripInStorm(secId, util)
        if not stormHeavy or not util or util.breakerTripped or util.status ~= "DEGRADED" then
            return false
        end
        local peak = math.max(weather.precip, weather.wind)
        local chance = KL.Util.clamp(dt * (0.08 + peak * 0.08), 0.02, 0.45)
        local roll = ((hourSeed * 31 + string.len(tostring(secId)) * 17 + math.floor(util.integrity * 10) * 13) % 100) / 100.0
        return roll < chance
    end

    for id, sec in pairs(sectors) do
        local power = sec.power
        ensureUtilityFields(power)
        if power.breakerTripped then
            refreshUtilityStatus(power)
        elseif power.fuelOverrideHours > 0 then
            local prev = power.status
            power.fuelOverrideHours = math.max(0, power.fuelOverrideHours - dt)
            if power.fuelOverrideHours <= 0 then
                power.overrideBoosted = false
            end
            if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                KL.HordeDirector.addHeat(power.x, power.y, 26.0 * dt, "fuel_override", 2)
            end
            local now = refreshUtilityStatus(power)
            if now ~= prev then
                changed = changed + 1
                Infra.playUtilityTransitionCue(sec, "power", prev, now)
                if KL.Radio then
                    KL.Radio.broadcast("GRID", sec.name .. " power fuel override expired -> " .. now .. ".", id, { x = power.x, y = power.y })
                end
            end
        elseif power.stage >= Infra.MAX_STAGE and power.integrity > 0 then
            local prev = power.status
            local overloadMult = (power.loadRatio > 0.92) and 1.45 or 1.0
            local wear = dt * 0.42 * wearMult * weatherFactor * overloadMult * iceSurgeWear
            power.integrity = KL.Util.clamp(power.integrity - wear, 0, 100)
            local now = refreshUtilityStatus(power)
            if now ~= prev then
                changed = changed + 1
                Infra.playUtilityTransitionCue(sec, "power", prev, now)
                KL.Log.warn("INFRA", sec.name .. " power transitioned " .. prev .. " -> " .. now)
                if KL.Radio then
                    KL.Radio.broadcast("GRID", sec.name .. " power grid shifted " .. prev .. " -> " .. now .. ".", id, { x = power.x, y = power.y })
                end
            end
            if shouldTripInStorm(id, power) then
                if Infra.tripBreaker(id, "power", "storm") then
                    changed = changed + 1
                end
            elseif now == "ONLINE" or now == "DEGRADED" then
                if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                    KL.HordeDirector.addHeat(power.x, power.y, 6.5 * dt, "power_grid", 1)
                end
            end
        end
        if Infra.isPowerOnline(id) then
            onlinePowerCount = onlinePowerCount + 1
        end

        local water = sec.water
        ensureUtilityFields(water)
        if water.breakerTripped then
            refreshUtilityStatus(water)
        elseif water.fuelOverrideHours > 0 then
            local prev = water.status
            water.fuelOverrideHours = math.max(0, water.fuelOverrideHours - dt)
            if water.fuelOverrideHours <= 0 then
                water.overrideBoosted = false
            end
            if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                KL.HordeDirector.addHeat(water.x, water.y, 20.0 * dt, "fuel_override", 2)
            end
            local now = refreshUtilityStatus(water)
            if now ~= prev then
                changed = changed + 1
                Infra.playUtilityTransitionCue(sec, "water", prev, now)
                if KL.Radio then
                    KL.Radio.broadcast("GRID", sec.name .. " water fuel override expired -> " .. now .. ".", id, { x = water.x, y = water.y })
                end
            end
        elseif water.stage >= Infra.MAX_STAGE and water.integrity > 0 then
            local prev = water.status
            local wear = dt * 0.34 * wearMult * weatherFactor
            water.integrity = KL.Util.clamp(water.integrity - wear, 0, 100)
            local now = refreshUtilityStatus(water)
            if now ~= prev then
                changed = changed + 1
                Infra.playUtilityTransitionCue(sec, "water", prev, now)
                KL.Log.warn("INFRA", sec.name .. " water transitioned " .. prev .. " -> " .. now)
                if KL.Radio then
                    KL.Radio.broadcast("GRID", sec.name .. " pumping station shifted " .. prev .. " -> " .. now .. ".", id, { x = water.x, y = water.y })
                end
            end
            if shouldTripInStorm(id, water) then
                if Infra.tripBreaker(id, "water", "storm") then
                    changed = changed + 1
                end
            elseif now == "ONLINE" or now == "DEGRADED" then
                if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                    KL.HordeDirector.addHeat(water.x, water.y, 4.0 * dt, "water_pump", 1)
                end
            end
        end
    end

    Infra.recalculateGridLoads()
    if KL.Milestones then
        KL.Milestones.recordUptime(dt, onlinePowerCount)
    end
    if changed > 0 then
        KL.State.transmit()
    end
    return changed
end

-------------------------------------------------------------------------------
-- Regional Grid Cascade Events
-------------------------------------------------------------------------------
function Infra.getActiveRegionalEvent()
    local root = KL.State.getRoot()
    local evt = root.regionalEvent
    if type(evt) == "table" and (tonumber(evt.remainingHours) or 0) > 0 then
        return evt
    end
    return nil
end

local function pickArcTargetSector(sectors)
    local ids = KL.Util.sortedKeys(sectors)
    local fallbackId = ids[1]
    for i = 1, #ids do
        local sec = sectors[ids[i]]
        if sec and sec.power and (sec.power.status == "ONLINE" or sec.power.status == "DEGRADED") and not sec.power.breakerTripped then
            return ids[i], "power"
        end
    end
    for i = 1, #ids do
        local sec = sectors[ids[i]]
        if sec and sec.water and (sec.water.status == "ONLINE" or sec.water.status == "DEGRADED") and not sec.water.breakerTripped then
            return ids[i], "water"
        end
    end
    return fallbackId, "power"
end

function Infra.tickRegionalEvents(deltaHours, forceKind)
    local root = KL.State.getRoot()
    local nowHour = KL.Util.getGameHours()
    if root.lastRegionalEventHour == nil then
        root.lastRegionalEventHour = nowHour
    end
    local dt = math.max(0, tonumber(deltaHours) or 0)

    local active = root.regionalEvent
    if type(active) == "table" then
        if dt > 0 then
            active.remainingHours = KL.Util.round((tonumber(active.remainingHours) or 0) - dt, 2)
        end
        if (tonumber(active.remainingHours) or 0) <= 0 then
            local endedLabel = tostring(active.label or active.kind or "Regional event")
            local endedSec = active.sectorId
            root.regionalEvent = nil
            Infra.recalculateGridLoads()
            if KL.Radio then
                KL.Radio.broadcast("EVENT", endedLabel .. " has cleared. Grid monitoring returning to nominal.",
                    endedSec, (active.x and active.y) and { x = active.x, y = active.y } or nil)
            end
            KL.Log.info("INFRA", "Regional event cleared: " .. endedLabel)
            KL.State.transmit()
            active = nil
        end
    end

    local chosenKind = nil
    if forceKind ~= nil then
        if not Infra.REGIONAL_EVENTS[forceKind] then
            return nil, "unknown_event_kind"
        end
        chosenKind = forceKind
    elseif not active and dt > 0 then
        local elapsed = nowHour - (tonumber(root.lastRegionalEventHour) or 0)
        if elapsed >= Infra.REGIONAL_EVENT_INTERVAL_HOURS then
            local idx = KL.Util.randInt(1, #REGIONAL_EVENT_ORDER)
            chosenKind = REGIONAL_EVENT_ORDER[idx]
        end
    end

    if not chosenKind then
        return root.regionalEvent
    end

    local spec = Infra.REGIONAL_EVENTS[chosenKind]
    local sectors = Infra.getSectors()
    local event = {
        kind = spec.kind,
        label = spec.label,
        description = spec.description,
        durationHours = spec.durationHours,
        remainingHours = spec.durationHours,
        startedHour = nowHour,
        sectorId = nil,
        sectorName = nil,
        x = nil,
        y = nil,
    }
    root.regionalEvent = event
    root.lastRegionalEventHour = nowHour

    if chosenKind == "ICE_STORM_SURGE" then
        Infra.recalculateGridLoads()
        if KL.Radio then
            KL.Radio.broadcast("EVENT", string.format("ICE STORM SURGE: Heavy ice loading online power grids for %.1fh. Expect accelerated wear and brownouts.",
                spec.durationHours), nil, nil)
        end
        KL.Log.warn("INFRA", "Regional event started: ICE_STORM_SURGE")
    elseif chosenKind == "TRANSFORMER_ARC_FIRE" then
        local targetId, utilType = pickArcTargetSector(sectors)
        local sec = targetId and sectors[targetId] or nil
        if sec and sec[utilType] then
            local util = sec[utilType]
            event.sectorId = targetId
            event.sectorName = sec.name
            event.utilityType = utilType
            event.x = util.x
            event.y = util.y
            if not util.breakerTripped then
                Infra.tripBreaker(targetId, utilType, "transformer_arc_fire")
            end
            if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                KL.HordeDirector.addHeat(util.x, util.y, spec.arcHeat or 85, "breaker_arc", 1)
            end
            if KL.Radio then
                KL.Radio.broadcast("EVENT", string.format("TRANSFORMER ARC FIRE at %s (%s): Breaker tripped and heavy arc noise detected (%.1fh).",
                    sec.name, utilType, spec.durationHours), targetId, { x = util.x, y = util.y })
            end
            KL.Log.warn("INFRA", string.format("Regional event started: TRANSFORMER_ARC_FIRE at %s %s", sec.name, utilType))
        end
    elseif chosenKind == "SUPPLY_CONVOY_DROP" then
        local ids = KL.Util.sortedKeys(sectors)
        if #ids > 0 then
            local pickIdx = KL.Util.randInt(1, #ids)
            local sec = sectors[ids[pickIdx]]
            if sec then
                local dx = sec.power and sec.power.x or 0
                local dy = sec.power and sec.power.y or 0
                if sec.bounds then
                    dx = math.floor((sec.bounds.x1 + sec.bounds.x2) * 0.5)
                    dy = math.floor((sec.bounds.y1 + sec.bounds.y2) * 0.5)
                end
                event.sectorId = sec.id
                event.sectorName = sec.name
                event.x = dx
                event.y = dy
                if root.enclaves then
                    local knownPids = KL.Util.collectKnownPlayerIds(nil)
                    for encId, enc in pairs(root.enclaves) do
                        if type(enc) == "table" then
                            local anyNonHostile = false
                            for pIdx = 1, #knownPids do
                                local pid = knownPids[pIdx]
                                local tier = (KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function")
                                    and KL.NPCBrain.getRelationTier(enc, pid)
                                    or "NEUTRAL"
                                if tier ~= "HOSTILE" then
                                    anyNonHostile = true
                                    if KL.NPCBrain and type(KL.NPCBrain.adjustRelationship) == "function" then
                                        KL.NPCBrain.adjustRelationship(encId, pid, spec.trustBonus or 8, "supply_convoy_drop")
                                    end
                                end
                            end
                            if anyNonHostile and enc.morale ~= nil then
                                enc.morale = KL.Util.clamp((tonumber(enc.morale) or 0.5) + 0.08, 0, 1)
                            end
                        end
                    end
                end
                if KL.Radio then
                    KL.Radio.broadcast("EVENT", string.format("SUPPLY CONVOY DROP marked in %s near (%d, %d). Drop window %.1fh; camp morale lifted.",
                        sec.name, dx, dy, spec.durationHours), sec.id, { x = dx, y = dy })
                end
                KL.Log.info("INFRA", string.format("Regional event started: SUPPLY_CONVOY_DROP in %s (%d, %d)", sec.name, dx, dy))
            end
        end
    end

    KL.State.transmit()
    return event
end

-------------------------------------------------------------------------------
-- Debug Controls
-------------------------------------------------------------------------------
function Infra.forceUtilityState(sectorId, utilityType, isOnline)
    local sec = Infra.getSector(sectorId)
    if not sec then
        return false, "unknown_sector"
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility"
    end
    local util = sec[utilityType]
    local prevStatus = util.status
    if isOnline then
        util.stage = Infra.MAX_STAGE
        util.integrity = 100
        util.status = "ONLINE"
        util.fuelOverrideHours = 0
        util.overrideBoosted = false
        util.breakerTripped = false
        util.brownoutFlicker = false
    else
        util.stage = 0
        util.integrity = 0
        util.status = "OFFLINE"
        util.fuelOverrideHours = 0
        util.overrideBoosted = false
        util.breakerTripped = false
        util.brownoutFlicker = false
    end
    util.lastUpdatedHour = KL.Util.getGameHours()
    if util.status ~= prevStatus then
        Infra.playUtilityTransitionCue(sec, utilityType, prevStatus, util.status)
    end
    local root = KL.State.getRoot()
    if utilityType == "power" then
        root.infrastructure.powerControlActive = true
    elseif utilityType == "water" then
        root.infrastructure.waterControlActive = true
    end
    root.infrastructure.worldControlActive = true
    Infra.recalculateGridLoads()
    local lp = (KL.Util and type(KL.Util.getLocalPlayer) == "function") and KL.Util.getLocalPlayer() or nil
    if lp then
        Infra.applySectorGridToWorld(lp, true)
    end
    KL.Log.info("INFRA", "[DEBUG] Forced " .. sec.name .. " " .. utilityType .. " -> " .. util.status)
    KL.State.transmit()
    return true, util.status
end

function Infra.forceAllUtilities(utilityType, isOnline)
    local sectors = Infra.getSectors()
    local count = 0
    for id in pairs(sectors) do
        if utilityType == "all" or utilityType == "power" then
            Infra.forceUtilityState(id, "power", isOnline)
            count = count + 1
        end
        if utilityType == "all" or utilityType == "water" then
            Infra.forceUtilityState(id, "water", isOnline)
            count = count + 1
        end
    end
    return count
end

function Infra.getSummaryLines()
    local sectors = Infra.getSectors()
    local ids = KL.Util.sortedKeys(sectors)
    local lines = {}
    for i = 1, #ids do
        local sec = sectors[ids[i]]
        local p = sec.power
        local w = sec.water
        ensureUtilityFields(p)
        ensureUtilityFields(w)
        local extra = ""
        if p.brownoutActive then extra = extra .. " [BROWNOUT]" end
        if p.breakerTripped then extra = extra .. " [TRIPPED]" end
        if p.tieLineAssistKw > 0 then extra = extra .. " [+" .. tostring(p.tieLineAssistKw) .. "kW TIE]" end
        if p.fuelOverrideHours > 0 then
            local boostTag = p.overrideBoosted and "+" or ""
            extra = extra .. string.format(" [OVR %.0fh%s]", p.fuelOverrideHours, boostTag)
        end
        lines[#lines + 1] = string.format("%s | PWR:%s %.0f%% (%d/%dkW)%s | WTR:%s %.0f%%",
            sec.name,
            p.status, p.integrity, p.loadKw, p.capacityKw, extra,
            w.status, w.integrity)
    end
    return lines
end

return Infra
