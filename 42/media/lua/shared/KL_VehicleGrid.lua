-- KL_VehicleGrid.lua
-- Vehicle-to-grid integration: engine/siren acoustic heat tracking, battery
-- charging on powered sectors, fuel siphoning for emergency station overrides,
-- and generator grid-standby baffle registration.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.VehicleGrid = KnoxLegacy.VehicleGrid or {}

local KL = KnoxLegacy
local VG = KL.VehicleGrid

VG.SIREN_HEAT = 18.0
VG.ENGINE_HEAT = 3.0
VG.SIPHON_FRACTION = 0.30
VG.SIPHON_OVERRIDE_HOURS = 42
VG.STANDBY_HEAT_MULT = 0.50
VG.DEFAULT_MAX_DIST = 14
VG.VEHICLE_SCAN_DIST = 28
VG.GENERATOR_SCAN_RADIUS = 12
VG.GENERATOR_RESCAN_DIST = 8
VG.GENERATOR_RESCAN_MINUTES = 5

-- Per-player cached generator coordinates to avoid full 25x25 area scans every minute
local _genCache = {}
local _genCacheStats = {
    fullScans = 0,
    cacheHits = 0,
}

-------------------------------------------------------------------------------
-- Internal helpers
-------------------------------------------------------------------------------
local function checkMethod(obj, methodName)
    return type(obj[methodName]) == "function"
end

local function hasMethod(obj, methodName)
    if obj == nil then
        return false
    end
    local ok, res = pcall(checkMethod, obj, methodName)
    return ok and res == true
end

local function invokeMethod(obj, methodName, ...)
    local fn = obj[methodName]
    if type(fn) ~= "function" then
        return false, nil
    end
    return true, fn(obj, ...)
end

local function safeCall(obj, methodName, ...)
    if obj == nil then
        return false, nil
    end
    local ok, found, res = pcall(invokeMethod, obj, methodName, ...)
    if not ok or not found then
        return false, nil
    end
    return true, res
end

local function getPlayerCoords(playerObj)
    if playerObj == nil then
        return nil, nil, 0
    end
    local okX, px = safeCall(playerObj, "getX")
    local okY, py = safeCall(playerObj, "getY")
    if not okX or not okY or type(px) ~= "number" or type(py) ~= "number" then
        return nil, nil, 0
    end
    local pz = 0
    local okZ, z = safeCall(playerObj, "getZ")
    if okZ and type(z) == "number" then
        pz = math.floor(z)
    end
    return px, py, pz
end

local function getLoadedVehicles()
    if type(getCell) ~= "function" then
        return nil, 0
    end
    local okCell, cell = pcall(getCell)
    if not okCell or cell == nil then
        return nil, 0
    end
    local okList, vehicles = safeCall(cell, "getVehicles")
    if not okList or vehicles == nil then
        return nil, 0
    end
    local list = {}
    local okIt, it = safeCall(vehicles, "iterator")
    if okIt and it ~= nil then
        local okH, hasNext = safeCall(it, "hasNext")
        if okH then
            while okH and hasNext do
                local okN, veh = safeCall(it, "next")
                if okN and veh ~= nil then
                    list[#list + 1] = veh
                end
                okH, hasNext = safeCall(it, "hasNext")
            end
            return list, #list
        end
    end
    local okSz, count = safeCall(vehicles, "size")
    if okSz and type(count) == "number" and count > 0 then
        for i = 0, count - 1 do
            local okV, veh = safeCall(vehicles, "get", i)
            if okV and veh ~= nil then
                list[#list + 1] = veh
            end
        end
        return list, #list
    end
    return nil, 0
end

VG.getLoadedVehicles = getLoadedVehicles

local function getVehicleCoords(veh)
    if veh == nil then
        return nil, nil
    end
    local okX, vx = safeCall(veh, "getX")
    local okY, vy = safeCall(veh, "getY")
    if not okX or not okY or type(vx) ~= "number" or type(vy) ~= "number" then
        return nil, nil
    end
    return vx, vy
end

local function isVehicleSirenActive(veh)
    if veh == nil then
        return false
    end
    local okAct, active = safeCall(veh, "isSirenActive")
    if okAct and active == true then
        return true
    end
    local okSnd, sounding = safeCall(veh, "isSirenSounding")
    if okSnd and sounding == true then
        return true
    end
    local okStart, startTime = safeCall(veh, "getSirenStartTime")
    if okStart and type(startTime) == "number" and startTime > 0 then
        return true
    end
    local okHas, hasBar = safeCall(veh, "hasLightbar")
    if okHas and hasBar then
        local okMode, mode = safeCall(veh, "getLightbarSirenMode")
        if okMode and type(mode) == "number" then
            return mode > 0
        end
        local okObj, modeObj = safeCall(veh, "getLightbarSirenModeObject")
        if okObj and modeObj ~= nil then
            if type(modeObj) == "number" then
                return modeObj > 0
            end
            if type(modeObj) == "table" then
                local okM, m = safeCall(modeObj, "getMode")
                if okM and type(m) == "number" and m > 0 then
                    return true
                end
            end
        end
    end
    return false
end

VG.isVehicleSirenActive = isVehicleSirenActive

local function isVehicleEngineOn(veh)
    if veh == nil then
        return false
    end
    local ok, running = safeCall(veh, "isEngineRunning")
    return ok and running == true
end

-------------------------------------------------------------------------------
-- Public API
-------------------------------------------------------------------------------
function VG.findNearbyVehicle(playerObj, maxDist)
    local px, py = getPlayerCoords(playerObj)
    if not px or not py then
        return nil
    end
    local limit = tonumber(maxDist) or VG.DEFAULT_MAX_DIST
    local vehicles, count = getLoadedVehicles()
    if not vehicles or count <= 0 then
        return nil
    end

    local bestVeh = nil
    local bestDist = limit
    for i = 1, count do
        local veh = vehicles[i]
        if veh then
            local vx, vy = getVehicleCoords(veh)
            if vx and vy then
                local d = KL.Util.dist2D(px, py, vx, vy)
                if d <= bestDist then
                    bestDist = d
                    bestVeh = veh
                end
            end
        end
    end
    return bestVeh
end

function VG.scanPlayerVehicles(players)
    if type(players) ~= "table" or #players == 0 then
        return 0
    end
    local vehicles, count = getLoadedVehicles()
    if not vehicles or count <= 0 then
        return 0
    end

    local noisyCount = 0
    local seen = {}
    for pIdx = 1, #players do
        local px, py = getPlayerCoords(players[pIdx])
        if px and py then
            for i = 1, count do
                local veh = vehicles[i]
                if veh and not seen[veh] then
                    local vx, vy = getVehicleCoords(veh)
                    if vx and vy and KL.Util.dist2D(px, py, vx, vy) <= VG.VEHICLE_SCAN_DIST then
                        local engineOn = isVehicleEngineOn(veh)
                        local sirenOn = isVehicleSirenActive(veh)
                        if engineOn or sirenOn then
                            seen[veh] = true
                            noisyCount = noisyCount + 1
                            if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                                if engineOn then
                                    KL.HordeDirector.addHeat(vx, vy, VG.ENGINE_HEAT, "world_sound", 1)
                                end
                                if sirenOn then
                                    KL.HordeDirector.addHeat(vx, vy, VG.SIREN_HEAT, "vehicle_horn", 2)
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    return noisyCount
end

function VG.chargeVehicleBattery(playerObj, bypassChecks, vehicleOverride)
    if not bypassChecks then
        local px, py = getPlayerCoords(playerObj)
        if not px or not py then
            return false, "no_player"
        end
        if not KL.Infrastructure or type(KL.Infrastructure.getSectorIdForCoords) ~= "function" then
            return false, "infrastructure_unavailable"
        end
        local sectorId = KL.Infrastructure.getSectorIdForCoords(px, py)
        if not sectorId or not KL.Infrastructure.isPowerOnline(sectorId) then
            return false, "sector_power_offline"
        end
    end

    local vehicle = vehicleOverride or VG.findNearbyVehicle(playerObj, VG.DEFAULT_MAX_DIST)
    if not vehicle then
        return false, "no_vehicle"
    end
    if not hasMethod(vehicle, "getPartById") then
        return false, "invalid_vehicle"
    end

    local okPart, part = safeCall(vehicle, "getPartById", "Battery")
    if not okPart or not part then
        return false, "no_battery_part"
    end
    if not hasMethod(part, "getInventoryItem") then
        return false, "no_battery_item"
    end

    local okItem, item = safeCall(part, "getInventoryItem")
    if not okItem or not item then
        return false, "no_battery_item"
    end
    local okSet = false
    if hasMethod(item, "setCurrentUsesFloat") then
        okSet = safeCall(item, "setCurrentUsesFloat", 1.0)
    elseif hasMethod(item, "setUsedDelta") then
        okSet = safeCall(item, "setUsedDelta", 1.0)
    else
        return false, "battery_not_chargeable"
    end
    if not okSet then
        return false, "charge_failed"
    end
    if KL.Util.isServerSide() and hasMethod(vehicle, "transmitPartItem") then
        safeCall(vehicle, "transmitPartItem", part)
    end

    KL.Log.info("VEHICLE_GRID", "Vehicle battery recharged from sector power grid.")
    return true, "charged"
end

local function drainVehicleTank(vehicle, tank, newAmt)
    local okDrain = safeCall(tank, "setContainerContentAmount", newAmt, true, true)
    if not okDrain then
        okDrain = safeCall(tank, "setContainerContentAmount", newAmt)
    end
    if okDrain and vehicle then
        if hasMethod(vehicle, "transmitPartItem") then
            safeCall(vehicle, "transmitPartItem", tank)
        end
        if hasMethod(vehicle, "transmitPartModData") then
            safeCall(vehicle, "transmitPartModData", tank)
        end
    end
    return okDrain
end

function VG.siphonVehicleForOverride(playerObj, sectorId, utilityType, bypassChecks, vehicleOverride)
    if not KL.Infrastructure or type(KL.Infrastructure.getSector) ~= "function" then
        return false, "infrastructure_unavailable"
    end
    local sec = KL.Infrastructure.getSector(sectorId)
    if not sec then
        return false, "unknown_sector"
    end
    if utilityType ~= "power" and utilityType ~= "water" then
        return false, "invalid_utility"
    end
    local util = sec[utilityType]
    if not bypassChecks and (tonumber(util and util.stage) or 0) < 1 then
        return false, "requires_stage_1"
    end

    local vehicle = vehicleOverride or VG.findNearbyVehicle(playerObj, VG.DEFAULT_MAX_DIST)
    if not bypassChecks then
        if not vehicle then
            return false, "no_vehicle"
        end
        if not hasMethod(vehicle, "getPartById") then
            return false, "invalid_vehicle"
        end
        local okTank, tank = safeCall(vehicle, "getPartById", "GasTank")
        if not okTank or not tank then
            return false, "no_gas_tank"
        end
        local okCap, cap = safeCall(tank, "getContainerCapacity")
        local okAmt, amt = safeCall(tank, "getContainerContentAmount")
        if not okCap or not okAmt or type(cap) ~= "number" or type(amt) ~= "number" or cap <= 0 then
            return false, "invalid_gas_tank"
        end
        local needed = cap * VG.SIPHON_FRACTION
        if amt < needed then
            return false, "insufficient_fuel"
        end
        local newAmt = math.max(0, amt - needed)
        if not drainVehicleTank(vehicle, tank, newAmt) then
            return false, "drain_failed"
        end
    elseif vehicle and hasMethod(vehicle, "getPartById") then
        local okTank, tank = safeCall(vehicle, "getPartById", "GasTank")
        if okTank and tank and hasMethod(tank, "getContainerCapacity")
            and hasMethod(tank, "getContainerContentAmount")
            and hasMethod(tank, "setContainerContentAmount") then
            local okCap, cap = safeCall(tank, "getContainerCapacity")
            local okAmt, amt = safeCall(tank, "getContainerContentAmount")
            if okCap and okAmt and type(cap) == "number" and type(amt) == "number" and cap > 0 then
                local drain = math.min(amt, cap * VG.SIPHON_FRACTION)
                drainVehicleTank(vehicle, tank, math.max(0, amt - drain))
            end
        end
    end

    local okOvr, res = KL.Infrastructure.activateFuelOverride(playerObj, sectorId, utilityType, bypassChecks, {
        skipItemConsume = true,
        durationHours = VG.SIPHON_OVERRIDE_HOURS,
        boosted = true,
        boostLabel = "vehicle fuel siphon",
    })
    if not okOvr then
        return false, res
    end

    KL.Log.info("VEHICLE_GRID", string.format("Siphoned vehicle fuel for %s %s override (%dh).",
        sec.name, utilityType, VG.SIPHON_OVERRIDE_HOURS))
    return true, "OVERRIDE"
end

function VG.isStandbyActive(x, y)
    if not KL.Infrastructure or type(KL.Infrastructure.getSectorIdForCoords) ~= "function" then
        return false
    end
    local sectorId = KL.Infrastructure.getSectorIdForCoords(x, y)
    if not sectorId then
        return false
    end
    return KL.Infrastructure.isPowerOnline(sectorId) == true
end

local function getPlayerCacheId(playerObj, fallbackIdx)
    if KL.Util and type(KL.Util.getPlayerId) == "function" then
        local ok, pid = pcall(KL.Util.getPlayerId, playerObj)
        if ok and type(pid) == "string" and pid ~= "" then
            return pid
        end
    end
    return "player_" .. tostring(fallbackIdx or 1)
end

local function getNowMinutes()
    if KL.Util and type(KL.Util.getGameHours) == "function" then
        local ok, hrs = pcall(KL.Util.getGameHours)
        if ok and type(hrs) == "number" then
            return hrs * 60.0
        end
    end
    return 0
end

local function syncGeneratorSquare(cell, map, seenGen, gx, gy, gz)
    local key = tostring(gx) .. "_" .. tostring(gy)
    if seenGen[key] ~= nil then
        return seenGen[key], false
    end

    local okSq, sq = safeCall(cell, "getGridSquare", gx, gy, gz)
    if not okSq or sq == nil then
        seenGen[key] = false
        return false, false
    end
    local okG, gen = safeCall(sq, "getGenerator")
    if not okG or gen == nil then
        seenGen[key] = false
        if map and type(map.baffles) == "table" and map.baffles[key] and map.baffles[key].gridStandby then
            map.baffles[key] = nil
        end
        return false, false
    end

    seenGen[key] = true
    local isStandby = false
    local okOn, isOn = safeCall(gen, "isActivated")
    if okOn and isOn then
        local standby = VG.isStandbyActive(gx, gy)
        local okMd, md = safeCall(gen, "getModData")
        if okMd and type(md) == "table" then
            md.KL_GridStandby = standby
        end
        if standby then
            isStandby = true
            if map and type(map.baffles) == "table" then
                local existing = map.baffles[key]
                if not existing then
                    if type(KL.HordeDirector.registerGeneratorBaffle) == "function" then
                        existing = KL.HordeDirector.registerGeneratorBaffle(gx, gy)
                    else
                        existing = { x = gx, y = gy, mult = VG.STANDBY_HEAT_MULT }
                        map.baffles[key] = existing
                    end
                    if existing then
                        existing.mult = VG.STANDBY_HEAT_MULT
                        existing.gridStandby = true
                    end
                elseif existing.gridStandby then
                    existing.mult = VG.STANDBY_HEAT_MULT
                end
            end
        elseif map and type(map.baffles) == "table" and map.baffles[key] and map.baffles[key].gridStandby then
            map.baffles[key] = nil
        end
    elseif map and type(map.baffles) == "table" and map.baffles[key] and map.baffles[key].gridStandby then
        map.baffles[key] = nil
    end

    return true, isStandby
end

function VG.clearGeneratorCache()
    _genCache = {}
    _genCacheStats.fullScans = 0
    _genCacheStats.cacheHits = 0
end

function VG.getGeneratorCacheStats()
    local playersCached = 0
    local totalCoords = 0
    for _, entry in pairs(_genCache) do
        if type(entry) == "table" then
            playersCached = playersCached + 1
            if type(entry.coords) == "table" then
                totalCoords = totalCoords + #entry.coords
            end
        end
    end
    return {
        playersCached = playersCached,
        fullScans = _genCacheStats.fullScans,
        cacheHits = _genCacheStats.cacheHits,
        totalCoords = totalCoords,
    }
end

function VG.snapshotRuntimeState()
    local snap = {
        genCache = _genCache,
        fullScans = _genCacheStats.fullScans,
        cacheHits = _genCacheStats.cacheHits,
    }
    _genCache = {}
    _genCacheStats.fullScans = 0
    _genCacheStats.cacheHits = 0
    return snap
end

function VG.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    _genCache = (type(snap.genCache) == "table") and snap.genCache or {}
    _genCacheStats.fullScans = tonumber(snap.fullScans) or 0
    _genCacheStats.cacheHits = tonumber(snap.cacheHits) or 0
end

function VG.syncGeneratorsWithGrid(players)
    if type(players) ~= "table" or #players == 0 or type(getCell) ~= "function" then
        return 0
    end
    local okCell, cell = pcall(getCell)
    if not okCell or cell == nil or not hasMethod(cell, "getGridSquare") then
        return 0
    end

    local map = (KL.HordeDirector and type(KL.HordeDirector.getMap) == "function")
        and KL.HordeDirector.getMap()
        or nil
    local standbyCount = 0
    local seenGen = {}
    local nowMin = getNowMinutes()

    for i = 1, #players do
        local playerObj = players[i]
        local px, py, pz = getPlayerCoords(playerObj)
        if px and py then
            local pid = getPlayerCacheId(playerObj, i)
            local entry = _genCache[pid]
            local needsFullScan = (entry == nil)
            if not needsFullScan then
                local distMoved = KL.Util.dist2D(px, py, entry.lastX, entry.lastY)
                local elapsedMin = nowMin - (tonumber(entry.lastScanMin) or 0)
                if distMoved > VG.GENERATOR_RESCAN_DIST
                    or elapsedMin >= VG.GENERATOR_RESCAN_MINUTES
                    or elapsedMin < 0
                    or (entry.lastZ ~= nil and entry.lastZ ~= pz) then
                    needsFullScan = true
                end
            end

            if needsFullScan then
                _genCacheStats.fullScans = _genCacheStats.fullScans + 1
                local foundCoords = {}
                local ix = math.floor(px)
                local iy = math.floor(py)
                for dx = -VG.GENERATOR_SCAN_RADIUS, VG.GENERATOR_SCAN_RADIUS do
                    for dy = -VG.GENERATOR_SCAN_RADIUS, VG.GENERATOR_SCAN_RADIUS do
                        local gx = ix + dx
                        local gy = iy + dy
                        local hasGen, isStandby = syncGeneratorSquare(cell, map, seenGen, gx, gy, pz)
                        if hasGen then
                            foundCoords[#foundCoords + 1] = { x = gx, y = gy, z = pz }
                        end
                        if isStandby then
                            standbyCount = standbyCount + 1
                        end
                    end
                end
                _genCache[pid] = {
                    lastScanMin = nowMin,
                    lastX = px,
                    lastY = py,
                    lastZ = pz,
                    coords = foundCoords,
                }
            else
                _genCacheStats.cacheHits = _genCacheStats.cacheHits + 1
                local kept = {}
                local coords = (type(entry.coords) == "table") and entry.coords or {}
                for cIdx = 1, #coords do
                    local c = coords[cIdx]
                    if type(c) == "table" and type(c.x) == "number" and type(c.y) == "number" then
                        local hasGen, isStandby = syncGeneratorSquare(cell, map, seenGen, c.x, c.y, c.z or pz)
                        if hasGen then
                            kept[#kept + 1] = c
                        end
                        if isStandby then
                            standbyCount = standbyCount + 1
                        end
                    end
                end
                entry.coords = kept
            end
        end
    end

    return standbyCount
end

return VG
