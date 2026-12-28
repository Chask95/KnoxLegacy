-- KL_WorldProps.lua
-- Materializes physical, idempotent IsoThumpable / IsoObject props for utility
-- stations, acoustic decoy beacons, generator baffle enclosures, and deployed
-- base grid nodes on loaded squares, with dynamic navmesh sync and floodlight
-- tower illumination.
-- Author: KnoxLegacyDev

require "KL_Core"
require "KL_Infrastructure"

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.WorldProps = KnoxLegacy.WorldProps or {}

local KL = KnoxLegacy
local WP = KL.WorldProps

WP.SYNC_RADIUS = 96
WP.FLOODLIGHT_RADIUS = 18
WP.FLOODLIGHT_COLOR = { 0.95, 0.96, 0.88 }
WP.STATE_LIGHT_RADIUS = 5
WP.DECOY_LIGHT_RADIUS = 6
WP.STATE_LIGHT_COLORS = {
    ONLINE   = { 0.28, 0.92, 0.45 },
    DEGRADED = { 0.96, 0.72, 0.22 },
    BROWNOUT = { 0.96, 0.65, 0.16 },
    ACTIVE   = { 0.98, 0.62, 0.18 },
}
WP.BASE_NODE_PREFIX = "basenode:"

-- nil = automatic (see WP.shouldManageFloodLights), true/false = forced
WP.forceFloodLights = nil

-- Runtime-only cache mapping prop key -> metadata (never persisted in ModData)
local _materialized = {}

-- Runtime-only floodlight lamppost records keyed by base node id
local _floodLights = {}

-- Runtime-only status indicator lamppost records keyed by prop key
local _stateLights = {}

-- Runtime-only cached visual state strings keyed by prop key
local _visualStates = {}

-- Floodlight node ids whose tile has already been swept dark this session
local _darkSwept = {}

-- The last candidate of each list is a sprite already proven elsewhere in the mod
local SPRITES = {
    power_cabinet    = { "appliances_misc_01_0", "carpentry_01_16" },
    water_console    = { "carpentry_02_54",      "carpentry_01_16" },
    decoy_beacon     = { "appliances_radio_01_0", "appliances_com_01_0" },
    generator_baffle = { "carpentry_02_12",      "carpentry_01_16" },
    junction_box     = { "appliances_misc_01_0", "carpentry_01_16" },
    floodlight_tower = { "lighting_outdoor_01_0", "lighting_outdoor_01_8", "carpentry_02_80" },
    perimeter_alarm  = { "appliances_com_01_0",  "appliances_radio_01_0" },
    supply_beacon     = { "appliances_radio_01_8", "appliances_radio_01_0" },
    auto_turret       = { "appliances_com_01_0",  "lighting_outdoor_01_8" },
    water_purifier    = { "carpentry_02_54",      "carpentry_01_16" },
    supply_drop_crate = { "carpentry_01_16" },
}

local BLOCKING_PROP_HEALTH = {
    power_cabinet     = 300,
    water_console     = 300,
    decoy_beacon      = 120,
    generator_baffle  = 260,
    junction_box      = 220,
    floodlight_tower  = 220,
    perimeter_alarm   = 160,
    supply_beacon     = 200,
    auto_turret       = 320,
    water_purifier    = 240,
    supply_drop_crate = 200,
}

local CARDINAL_OFFSETS = {
    { 0, -1 },
    { 1, 0 },
    { 0, 1 },
    { -1, 0 },
}

local NODE_PROP_KINDS = {
    JUNCTION_BOX     = "junction_box",
    FLOODLIGHT_TOWER = "floodlight_tower",
    PERIMETER_ALARM  = "perimeter_alarm",
    SUPPLY_BEACON    = "supply_beacon",
    AUTO_TURRET      = "auto_turret",
    WATER_PURIFIER   = "water_purifier",
}

local NODE_PROP_LABELS = {
    JUNCTION_BOX     = "Base Grid Junction Box",
    FLOODLIGHT_TOWER = "Perimeter Floodlight Tower",
    PERIMETER_ALARM  = "Perimeter Alarm Sensor",
    SUPPLY_BEACON    = "Enclave Supply Drop Beacon",
    AUTO_TURRET      = "Automated Perimeter Turret",
    WATER_PURIFIER   = "Grid Water Purifier",
}

-------------------------------------------------------------------------------
-- Internal helpers
-------------------------------------------------------------------------------
local function resolveSprite(kind)
    local candidates = SPRITES[kind] or { "carpentry_02_80" }
    if type(getSprite) == "function" then
        for i = 1, #candidates do
            local name = candidates[i]
            local ok, sp = pcall(getSprite, name)
            if ok and sp ~= nil then
                return name
            end
        end
        return candidates[#candidates]
    end
    return candidates[1]
end

local function normalizePlayers(players)
    local list = {}
    if type(players) == "table" and players[1] ~= nil then
        for i = 1, #players do
            if players[i] then
                list[#list + 1] = players[i]
            end
        end
        return list
    end
    if type(players) == "userdata" or (type(players) == "table" and type(players.getX) == "function") then
        list[#list + 1] = players
        return list
    end
    if KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        local p = KL.Util.getLocalPlayer()
        if p then
            list[#list + 1] = p
        end
    end
    return list
end

local function getPlayerCoords(players)
    local coords = {}
    for i = 1, #players do
        local p = players[i]
        if p and type(p.getX) == "function" and type(p.getY) == "function" then
            local okX, px = pcall(function() return p:getX() end)
            local okY, py = pcall(function() return p:getY() end)
            if okX and okY and type(px) == "number" and type(py) == "number" then
                coords[#coords + 1] = { x = px, y = py }
            end
        end
    end
    return coords
end

local function isNearAnyPlayer(x, y, playerCoords, radius)
    if #playerCoords == 0 then
        return false
    end
    local r = tonumber(radius) or WP.SYNC_RADIUS
    for i = 1, #playerCoords do
        local pc = playerCoords[i]
        if KL.Util.dist2D(x, y, pc.x, pc.y) <= r then
            return true
        end
    end
    return false
end

local function getActiveCell()
    if type(getCell) ~= "function" then
        return nil
    end
    local okCell, cell = pcall(getCell)
    if okCell and cell then
        return cell
    end
    return nil
end

local function findPropObject(sq, key)
    if not sq or type(sq.getObjects) ~= "function" then
        return nil
    end
    local okO, objs = pcall(function() return sq:getObjects() end)
    if not okO or not objs or type(objs.size) ~= "function" then
        return nil
    end
    local okS, total = pcall(function() return objs:size() end)
    if not okS or type(total) ~= "number" then
        return nil
    end
    for i = 0, total - 1 do
        local okG, o = pcall(function() return objs:get(i) end)
        if okG and o and type(o.getModData) == "function" then
            local okM, md = pcall(function() return o:getModData() end)
            if okM and type(md) == "table" and md.KL_WorldProp == key then
                return o
            end
        end
    end
    return nil
end

local function squareHasPropKey(sq, key)
    return findPropObject(sq, key) ~= nil
end

local function safeIndex(obj, name)
    if obj == nil then
        return nil
    end
    local ok, fn = pcall(function() return obj[name] end)
    if ok and type(fn) == "function" then
        return fn
    end
    return nil
end

local function callIf(obj, name, ...)
    local fn = safeIndex(obj, name)
    if not fn then
        return false, nil
    end
    return pcall(fn, obj, ...)
end

local function syncSingleSquareFallback(sq)
    if not sq then
        return
    end
    callIf(sq, "RecalcProperties")
    callIf(sq, "RecalcAllWithNeighbours", true)
    callIf(sq, "InvalidateSpecialObjectPaths")
    if PolygonalMap2 ~= nil and (type(PolygonalMap2) == "table" or type(sq) ~= "table") then
        local okP, pm = pcall(function() return PolygonalMap2.instance end)
        if okP and pm ~= nil and safeIndex(pm, "squareChanged") then
            pcall(pm.squareChanged, pm, sq)
        end
    end
    if PathfindNative ~= nil and (type(PathfindNative) == "table" or type(sq) ~= "table") then
        local okN, pn = pcall(function() return PathfindNative.instance end)
        if okN and pn ~= nil and safeIndex(pn, "squareChanged") then
            pcall(pn.squareChanged, pn, sq)
        end
    end
end

local function syncSquareNav(cell, sq, x, y)
    if KL.CampGenerator and type(KL.CampGenerator.syncSquareNavigation) == "function" then
        pcall(KL.CampGenerator.syncSquareNavigation, cell, sq, x, y)
        return
    end
    if not sq then
        return
    end
    syncSingleSquareFallback(sq)
    if cell and x ~= nil and y ~= nil then
        local ix = math.floor(tonumber(x) or 0)
        local iy = math.floor(tonumber(y) or 0)
        for i = 1, 4 do
            local d = CARDINAL_OFFSETS[i]
            local okN, nsq = callIf(cell, "getGridSquare", ix + d[1], iy + d[2], 0)
            if okN and nsq then
                syncSingleSquareFallback(nsq)
            end
        end
    end
end

local function stampPropMeta(obj, key, kind, extra, isBlocking)
    if type(obj.getModData) ~= "function" then
        return
    end
    local okM, md = pcall(function() return obj:getModData() end)
    if not okM or not md then
        return
    end
    md.KL_WorldProp = key
    md.KL_WorldPropKind = kind
    if isBlocking then
        md.KL_BlocksMovement = true
        md.KL_BlocksLOS = (kind == "supply_drop_crate")
        md.KL_IsCover = (kind == "generator_baffle" or kind == "supply_drop_crate")
    end
    if type(extra) == "table" then
        for k, v in pairs(extra) do
            md[k] = v
        end
    end
end

local function materializeProp(cell, key, kind, x, y, z, extra)
    if not cell or not key then
        return false
    end
    local ix = math.floor(tonumber(x) or 0)
    local iy = math.floor(tonumber(y) or 0)
    local iz = math.floor(tonumber(z) or 0)

    local okSq, sq = pcall(function() return cell:getGridSquare(ix, iy, iz) end)
    if not okSq or not sq then
        return false
    end

    if squareHasPropKey(sq, key) then
        if not _materialized[key] then
            _materialized[key] = { key = key, kind = kind, x = ix, y = iy, z = iz }
        end
        return false
    end

    local spriteName = resolveSprite(kind)
    local maxHp = BLOCKING_PROP_HEALTH[kind]
    local isBlocking = (maxHp ~= nil)
    local obj = nil
    local usedThumpable = false

    if isBlocking and IsoThumpable ~= nil and safeIndex(IsoThumpable, "new")
        and (type(IsoThumpable) == "table" or (type(cell) ~= "table" and type(sq) ~= "table")) then
        local okNew, thump = pcall(IsoThumpable.new, cell, sq, spriteName, false, {})
        if okNew and thump then
            obj = thump
            usedThumpable = true
            callIf(obj, "setBlockAllTheSquare", true)
            callIf(obj, "setCanPassThrough", false)
            callIf(obj, "setIsThumpable", true)
            callIf(obj, "setIsHoppable", kind == "generator_baffle")
            callIf(obj, "setMaxHealth", maxHp)
            callIf(obj, "setHealth", maxHp)
            callIf(obj, "setThumpDmg", 2)
            local label = (type(extra) == "table" and extra.KL_PropLabel) or kind
            callIf(obj, "setName", tostring(label))
        end
    end

    if not obj then
        if IsoObject == nil or not safeIndex(IsoObject, "new") then
            return false
        end
        local okNew, tileObj = pcall(IsoObject.new, sq, spriteName)
        if not okNew or not tileObj then
            return false
        end
        obj = tileObj
    end

    stampPropMeta(obj, key, kind, extra, isBlocking)

    local added = false
    if usedThumpable and safeIndex(sq, "AddSpecialObject") then
        added = callIf(sq, "AddSpecialObject", obj)
    elseif safeIndex(sq, "AddTileObject") then
        added = callIf(sq, "AddTileObject", obj)
    end
    if added then
        if KL.Util.isServerSide() and safeIndex(obj, "transmitCompleteItemToClients") then
            callIf(obj, "transmitCompleteItemToClients")
        end
        if isBlocking then
            syncSquareNav(cell, sq, ix, iy)
        end
        _materialized[key] = { key = key, kind = kind, x = ix, y = iy, z = iz }
        KL.Log.debug("PROPS", string.format("Placed %s [%s] at (%d,%d,%d)", kind, key, ix, iy, iz))
        return true
    end
    return false
end

local function removePropObject(cell, rec)
    if not cell or type(rec) ~= "table" then
        return false
    end
    local okSq, sq = pcall(function() return cell:getGridSquare(rec.x, rec.y, rec.z or 0) end)
    if not okSq or not sq then
        return false
    end
    local obj = findPropObject(sq, rec.key)
    if not obj then
        return false
    end
    local removed = false
    if KL.Util.isServerSide() and type(sq.transmitRemoveItemFromSquare) == "function" then
        removed = pcall(function() sq:transmitRemoveItemFromSquare(obj) end)
    end
    if not removed and type(sq.RemoveTileObject) == "function" then
        removed = pcall(function() sq:RemoveTileObject(obj) end)
    end
    if removed then
        syncSquareNav(cell, sq, rec.x, rec.y)
    end
    return removed
end

-------------------------------------------------------------------------------
-- Floodlight illumination
-------------------------------------------------------------------------------
local function getBaseNodes()
    local BG = KL.BaseGrid
    if type(BG) == "table" and type(BG.getNodes) == "function" then
        local ok, nodes = pcall(BG.getNodes)
        if ok and type(nodes) == "table" then
            return nodes
        end
    end
    local root = KL.State and KL.State.getRoot() or nil
    if root and type(root.baseNodes) == "table" then
        return root.baseNodes
    end
    return {}
end

local function isFloodlightLit(node)
    if type(node) ~= "table" or node.nodeType ~= "FLOODLIGHT_TOWER" then
        return false
    end
    if node.active == false or node.enabled == false then
        return false
    end
    return node.powered == true
end

-- Build 42.23 safe lamppost removal: NEVER call the 3-int cell:removeLamppost(x,y,z)
-- overload (which calls IsoLightSource.clearInfluence -> LightingJNI.lampostTotalR
-- and throws IllegalStateException). Always deactivate and pass the IsoLightSource
-- object handle to 1-arg cell:removeLamppost(lightObj).
local function removeLampAt(cell, x, y, z, handle)
    local lightObj = handle
    if lightObj == nil and cell ~= nil and KL.Util.hasMethod(cell, "getLightSourceAt") then
        local ix = math.floor(tonumber(x) or 0)
        local iy = math.floor(tonumber(y) or 0)
        local iz = math.floor(tonumber(z) or 0)
        local okGet, found = KL.Util.safeCall(cell, "getLightSourceAt", ix, iy, iz)
        if okGet and found ~= nil then
            lightObj = found
        end
    end
    if lightObj == nil then
        return false
    end
    if KL.Util.hasMethod(lightObj, "setActive") then
        KL.Util.safeCall(lightObj, "setActive", false)
    end
    if cell == nil or not KL.Util.hasMethod(cell, "removeLamppost") then
        return false
    end
    local ok = KL.Util.safeCall(cell, "removeLamppost", lightObj)
    return ok == true
end

-- Lampposts are local to each Lua VM. KL_BaseGrid lights towers in the
-- authoritative VM (SP / host), so this module only adds lights where that
-- code is not running: multiplayer clients, or when BaseGrid lacks its own.
function WP.shouldManageFloodLights()
    if WP.forceFloodLights ~= nil then
        return WP.forceFloodLights == true
    end
    if KL.Util.isClientSide() then
        return true
    end
    local BG = KL.BaseGrid
    if type(BG) ~= "table" or type(BG.clearRuntimeLights) ~= "function" then
        return true
    end
    return false
end

function WP.syncFloodLights(cell, playerCoords, radius)
    local c = cell or getActiveCell()
    if not c then
        return 0
    end
    local nodes = getBaseNodes()
    local manage = WP.shouldManageFloodLights()
    local lim = tonumber(radius) or WP.SYNC_RADIUS
    local changed = 0

    -- Drop lights whose tower was removed, switched off, or lost power
    local trackedIds = KL.Util.sortedKeys(_floodLights)
    for i = 1, #trackedIds do
        local id = trackedIds[i]
        local rec = _floodLights[id]
        if (not manage) or (not isFloodlightLit(nodes[id])) then
            removeLampAt(c, rec.x, rec.y, rec.z, rec.handle)
            _floodLights[id] = nil
            changed = changed + 1
        end
    end

    local ids = KL.Util.sortedKeys(nodes)
    for i = 1, #ids do
        local id = ids[i]
        local node = nodes[id]
        if type(node) == "table" and node.nodeType == "FLOODLIGHT_TOWER" then
            local nx = math.floor(tonumber(node.x) or 0)
            local ny = math.floor(tonumber(node.y) or 0)
            local nz = math.floor(tonumber(node.z) or 0)
            if isFloodlightLit(node) then
                _darkSwept[id] = nil
                local near = (playerCoords == nil) or isNearAnyPlayer(nx, ny, playerCoords, lim)
                if manage and near and not _floodLights[id] and type(c.addLamppost) == "function" then
                    local col = WP.FLOODLIGHT_COLOR
                    local okAdd, handle = pcall(function()
                        return c:addLamppost(nx, ny, nz, col[1], col[2], col[3], WP.FLOODLIGHT_RADIUS)
                    end)
                    if okAdd then
                        _floodLights[id] = { id = id, x = nx, y = ny, z = nz, handle = handle }
                        changed = changed + 1
                    end
                end
            elseif not _darkSwept[id] then
                -- One position sweep per dark transition clears any light left on the tile
                removeLampAt(c, nx, ny, nz, nil)
                _darkSwept[id] = true
            end
        end
    end
    return changed
end

function WP.getFloodLightCount()
    return KL.Util.tableCount(_floodLights)
end

function WP.getFloodLights()
    return _floodLights
end

-------------------------------------------------------------------------------
-- Dynamic World Visual States (Utility Stations & Acoustic Decoy Beacons)
-------------------------------------------------------------------------------
local function removeStateLight(cell, key)
    local rec = _stateLights[key]
    if not rec then
        return false
    end
    local c = cell or getActiveCell()
    if c then
        removeLampAt(c, rec.x, rec.y, rec.z, rec.handle)
    end
    _stateLights[key] = nil
    return true
end

local function ensureStateLight(cell, key, state, x, y, z, radius)
    local col = WP.STATE_LIGHT_COLORS[state]
    if not col then
        removeStateLight(cell, key)
        return false
    end
    local existing = _stateLights[key]
    if existing and existing.state == state and existing.x == x and existing.y == y and existing.z == z then
        return false
    end
    if existing then
        removeStateLight(cell, key)
    end
    if not cell or type(cell.addLamppost) ~= "function" then
        return false
    end
    local rad = tonumber(radius) or WP.STATE_LIGHT_RADIUS
    local okAdd, handle = pcall(function()
        return cell:addLamppost(x, y, z, col[1], col[2], col[3], rad)
    end)
    if okAdd then
        _stateLights[key] = {
            key = key,
            state = state,
            x = x,
            y = y,
            z = z,
            handle = handle,
        }
        return true
    end
    return false
end

local function resolveUtilityVisualState(sectorId, utilType)
    if not sectorId or not utilType or not KL.Infrastructure then
        return nil, nil
    end
    local sec = nil
    if type(KL.Infrastructure.getSector) == "function" then
        local okS, s = pcall(KL.Infrastructure.getSector, sectorId)
        if okS then
            sec = s
        end
    elseif type(KL.Infrastructure.getSectors) == "function" then
        local okS, all = pcall(KL.Infrastructure.getSectors)
        if okS and type(all) == "table" then
            sec = all[sectorId]
        end
    end
    if type(sec) ~= "table" then
        return nil, nil
    end
    local util = sec[utilType]
    if type(util) ~= "table" then
        return nil, nil
    end

    local status = tostring(util.status or "OFFLINE")
    local vState = "OFFLINE"
    if util.breakerTripped == true or status == "TRIPPED" then
        vState = "TRIPPED"
    elseif status == "DEGRADED" then
        vState = "DEGRADED"
    elseif status == "ONLINE" or status == "OVERRIDE" then
        if util.brownoutActive == true then
            vState = "BROWNOUT"
        else
            vState = "ONLINE"
        end
    else
        vState = "OFFLINE"
    end

    local integ = tonumber(util.integrity) or 0
    local stage = tonumber(util.stage) or 0
    local dState = "DAMAGED"
    if integ >= 75 then
        dState = "REPAIRED"
    elseif integ >= 25 or (stage >= 1 and integ > 15) then
        dState = "PARTIAL"
    else
        dState = "DAMAGED"
    end

    return vState, dState
end

local function getActiveDecoysTable()
    if KL.HordeDirector and type(KL.HordeDirector.getMap) == "function" then
        local okM, map = pcall(KL.HordeDirector.getMap)
        if okM and type(map) == "table" and type(map.decoys) == "table" then
            return map.decoys
        end
    end
    local root = KL.State and KL.State.getRoot() or nil
    local hmap = root and root.hordeHeatMap or nil
    if type(hmap) == "table" and type(hmap.decoys) == "table" then
        return hmap.decoys
    end
    return {}
end

local function resolveDecoyVisualState(decoyId)
    local decoys = getActiveDecoysTable()
    local decoy = decoys[decoyId]
    if type(decoy) == "table" and decoy.active ~= false
        and (decoy.remainingHours == nil or decoy.remainingHours > 0) then
        return "ACTIVE"
    end
    return "DEPLETED"
end

function WP.getVisualState(key)
    if type(key) ~= "string" or key == "" then
        return nil
    end
    if _visualStates[key] ~= nil then
        return _visualStates[key]
    end
    if string.sub(key, 1, 6) == "power:" then
        local vState = resolveUtilityVisualState(string.sub(key, 7), "power")
        return vState
    elseif string.sub(key, 1, 6) == "water:" then
        local vState = resolveUtilityVisualState(string.sub(key, 7), "water")
        return vState
    elseif string.sub(key, 1, 6) == "decoy:" then
        local decoyId = string.sub(key, 7)
        local decoys = getActiveDecoysTable()
        if decoys[decoyId] ~= nil or _materialized[key] ~= nil then
            return resolveDecoyVisualState(decoyId)
        end
    end
    return nil
end

function WP.syncVisualStates(cell)
    local c = cell or getActiveCell()
    local updated = 0

    -- Drop any state lights whose prop is no longer tracked
    local trackedLightKeys = KL.Util.sortedKeys(_stateLights)
    for i = 1, #trackedLightKeys do
        local lKey = trackedLightKeys[i]
        if not _materialized[lKey] then
            removeStateLight(c, lKey)
            updated = updated + 1
        end
    end

    local keys = KL.Util.sortedKeys(_materialized)
    for i = 1, #keys do
        local key = keys[i]
        local rec = _materialized[key]
        if type(rec) == "table" then
            local vState = nil
            local dState = nil
            local lightRad = WP.STATE_LIGHT_RADIUS

            if rec.kind == "power_cabinet" then
                vState, dState = resolveUtilityVisualState(string.sub(key, 7), "power")
            elseif rec.kind == "water_console" then
                vState, dState = resolveUtilityVisualState(string.sub(key, 7), "water")
            elseif rec.kind == "decoy_beacon" then
                vState = resolveDecoyVisualState(string.sub(key, 7))
                lightRad = WP.DECOY_LIGHT_RADIUS
            end

            if vState ~= nil then
                _visualStates[key] = vState
                updated = updated + 1

                if c then
                    local okSq, sq = pcall(function()
                        return c:getGridSquare(rec.x, rec.y, rec.z or 0)
                    end)
                    if okSq and sq then
                        local obj = findPropObject(sq, key)
                        if obj and type(obj.getModData) == "function" then
                            local okM, md = pcall(function() return obj:getModData() end)
                            if okM and type(md) == "table" then
                                md.KL_VisualState = vState
                                if dState ~= nil then
                                    md.KL_DamageState = dState
                                end
                            end
                        end
                    end

                    if WP.STATE_LIGHT_COLORS[vState] ~= nil then
                        ensureStateLight(c, key, vState, rec.x, rec.y, rec.z or 0, lightRad)
                    else
                        removeStateLight(c, key)
                    end
                end
            end
        end
    end

    return updated
end

function WP.onUtilityTransition(sectorId, utilityType, nextStatus, cell)
    if not sectorId or (utilityType ~= "power" and utilityType ~= "water") then
        return false
    end
    local key = tostring(utilityType) .. ":" .. tostring(sectorId)
    if not _materialized[key] then
        if type(nextStatus) == "string" and nextStatus ~= "" then
            _visualStates[key] = nextStatus
        end
        return false
    end
    WP.syncVisualStates(cell)
    return true
end

function WP.getStateLightCount()
    return KL.Util.tableCount(_stateLights)
end

function WP.getStateLights()
    return _stateLights
end

-------------------------------------------------------------------------------
-- Base grid node props
-------------------------------------------------------------------------------
function WP.getBaseNodePropKey(nodeId)
    return WP.BASE_NODE_PREFIX .. tostring(nodeId)
end

function WP.syncBaseNodes(cell, playerCoords, radius)
    local c = cell or getActiveCell()
    if not c then
        return 0
    end
    local nodes = getBaseNodes()
    local lim = tonumber(radius) or WP.SYNC_RADIUS
    local created = 0
    local ids = KL.Util.sortedKeys(nodes)
    for i = 1, #ids do
        local id = ids[i]
        local node = nodes[id]
        local kind = type(node) == "table" and NODE_PROP_KINDS[node.nodeType] or nil
        if kind and node.active ~= false then
            local nx = math.floor(tonumber(node.x) or 0)
            local ny = math.floor(tonumber(node.y) or 0)
            local nz = math.floor(tonumber(node.z) or 0)
            if playerCoords == nil or isNearAnyPlayer(nx, ny, playerCoords, lim) then
                if materializeProp(c, WP.getBaseNodePropKey(node.id or id), kind, nx, ny, nz, {
                    KL_BaseNodeId = tostring(node.id or id),
                    KL_BaseNodeType = node.nodeType,
                    KL_SectorId = node.sectorId,
                    KL_PropLabel = tostring(node.label or NODE_PROP_LABELS[node.nodeType] or "Base Grid Node"),
                }) then
                    created = created + 1
                end
                if node.nodeType == "SUPPLY_BEACON" and type(node.dropCrate) == "table" then
                    local dx = math.floor(tonumber(node.dropCrate.x) or (nx + 1))
                    local dy = math.floor(tonumber(node.dropCrate.y) or ny)
                    local dz = math.floor(tonumber(node.dropCrate.z) or nz)
                    if materializeProp(c, "dropcrate:" .. tostring(node.id or id), "supply_drop_crate", dx, dy, dz, {
                        KL_BaseNodeId = tostring(node.id or id),
                        KL_PropLabel = "Supply Drop Crate",
                    }) then
                        created = created + 1
                    end
                end
            end
        end
    end
    return created
end

-- Removes physical props whose base node, drop crate, decoy, or baffle no longer exists
function WP.pruneBaseNodeProps(cell)
    local c = cell or getActiveCell()
    local nodes = getBaseNodes()
    local prefix = WP.BASE_NODE_PREFIX
    local plen = string.len(prefix)
    local dropPrefix = "dropcrate:"
    local dlen = string.len(dropPrefix)
    local removed = 0
    local keys = KL.Util.sortedKeys(_materialized)
    for i = 1, #keys do
        local key = keys[i]
        if string.sub(key, 1, plen) == prefix then
            local nodeId = string.sub(key, plen + 1)
            local node = nodes[nodeId]
            if type(node) ~= "table" or node.active == false then
                local rec = _materialized[key]
                if c then
                    removePropObject(c, rec)
                    if rec and rec.kind == "floodlight_tower" then
                        local flRec = _floodLights[nodeId]
                        removeLampAt(c, rec.x, rec.y, rec.z, flRec and flRec.handle or nil)
                        _floodLights[nodeId] = nil
                    end
                end
                _materialized[key] = nil
                _darkSwept[nodeId] = nil
                removed = removed + 1
            end
        elseif string.sub(key, 1, dlen) == dropPrefix then
            local nodeId = string.sub(key, dlen + 1)
            local node = nodes[nodeId]
            if type(node) ~= "table" or node.active == false or type(node.dropCrate) ~= "table" then
                local rec = _materialized[key]
                if c then
                    removePropObject(c, rec)
                end
                _materialized[key] = nil
                removed = removed + 1
            end
        end
    end
    return removed
end

function WP.pruneOrphanProps(cell)
    local c = cell or getActiveCell()
    local root = KL.State and KL.State.getRoot() or nil
    local hmap = root and root.hordeHeatMap or nil
    local decoys = (type(hmap) == "table" and type(hmap.decoys) == "table") and hmap.decoys or {}
    local baffles = (type(hmap) == "table" and type(hmap.baffles) == "table") and hmap.baffles or {}
    local removed = WP.pruneBaseNodeProps(c)
    local keys = KL.Util.sortedKeys(_materialized)
    for i = 1, #keys do
        local key = keys[i]
        if string.sub(key, 1, 6) == "decoy:" then
            local decoyId = string.sub(key, 7)
            local decoy = decoys[decoyId]
            if type(decoy) ~= "table" or decoy.active == false
                or (decoy.remainingHours ~= nil and decoy.remainingHours <= 0) then
                if c then
                    removeStateLight(c, key)
                    removePropObject(c, _materialized[key])
                else
                    _stateLights[key] = nil
                end
                _visualStates[key] = "DEPLETED"
                _materialized[key] = nil
                removed = removed + 1
            end
        elseif string.sub(key, 1, 7) == "baffle:" then
            local baffleKey = string.sub(key, 8)
            local baffle = baffles[baffleKey]
            if type(baffle) ~= "table" or baffle.gridStandby == true then
                if c then
                    removePropObject(c, _materialized[key])
                end
                _materialized[key] = nil
                removed = removed + 1
            end
        end
    end
    return removed
end

-------------------------------------------------------------------------------
-- Public API
-------------------------------------------------------------------------------
function WP.syncNearPlayers(players, radius)
    local cell = getActiveCell()
    if not cell then
        return 0
    end

    local playerList = normalizePlayers(players)
    local playerCoords = getPlayerCoords(playerList)
    if #playerCoords == 0 then
        return 0
    end

    local lim = tonumber(radius) or WP.SYNC_RADIUS
    local created = 0

    -- 1. Substation control cabinets & water pump consoles
    if KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function" then
        local sectors = KL.Infrastructure.getSectors()
        for sid, sec in pairs(sectors) do
            if sec.power and sec.power.x and sec.power.y then
                local px = math.floor(sec.power.x)
                local py = math.floor(sec.power.y)
                if isNearAnyPlayer(px, py, playerCoords, lim) then
                    local pKey = "power:" .. tostring(sid)
                    if materializeProp(cell, pKey, "power_cabinet", px, py, 0, {
                        KL_SectorId = sid,
                        KL_UtilityType = "power",
                        KL_PropLabel = tostring(sec.power.name or "Substation Control Cabinet"),
                    }) then
                        created = created + 1
                    end
                end
            end
            if sec.water and sec.water.x and sec.water.y then
                local wx = math.floor(sec.water.x)
                local wy = math.floor(sec.water.y)
                if isNearAnyPlayer(wx, wy, playerCoords, lim) then
                    local wKey = "water:" .. tostring(sid)
                    if materializeProp(cell, wKey, "water_console", wx, wy, 0, {
                        KL_SectorId = sid,
                        KL_UtilityType = "water",
                        KL_PropLabel = tostring(sec.water.name or "Water Pump Console"),
                    }) then
                        created = created + 1
                    end
                end
            end
        end
    end

    -- 2. Acoustic decoy beacons & generator baffle enclosures from hordeHeatMap
    local root = KL.State and KL.State.getRoot() or nil
    local hmap = root and root.hordeHeatMap or nil
    if type(hmap) == "table" then
        if type(hmap.decoys) == "table" then
            for id, decoy in pairs(hmap.decoys) do
                if type(decoy) == "table" and decoy.active ~= false and (decoy.remainingHours == nil or decoy.remainingHours > 0) then
                    local dx = math.floor(tonumber(decoy.x) or 0)
                    local dy = math.floor(tonumber(decoy.y) or 0)
                    if isNearAnyPlayer(dx, dy, playerCoords, lim) then
                        local dKey = "decoy:" .. tostring(decoy.id or id)
                        if materializeProp(cell, dKey, "decoy_beacon", dx, dy, 0, {
                            KL_DecoyId = tostring(decoy.id or id),
                            KL_PropLabel = "Acoustic Decoy Beacon",
                        }) then
                            created = created + 1
                        end
                    end
                end
            end
        end
        if type(hmap.baffles) == "table" then
            for key, baffle in pairs(hmap.baffles) do
                if type(baffle) == "table" and baffle.gridStandby ~= true then
                    local bx = math.floor(tonumber(baffle.x) or 0)
                    local by = math.floor(tonumber(baffle.y) or 0)
                    if isNearAnyPlayer(bx, by, playerCoords, lim) then
                        local bKey = "baffle:" .. tostring(key)
                        if materializeProp(cell, bKey, "generator_baffle", bx, by, 0, {
                            KL_BaffleKey = tostring(key),
                            KL_PropLabel = "Generator Baffle Enclosure",
                        }) then
                            created = created + 1
                        end
                    end
                end
            end
        end
    end

    -- 3. Deployed base grid nodes (junction boxes, floodlights, alarms, beacons) & orphan cleanup
    local okPrune = pcall(WP.pruneOrphanProps, cell)
    if not okPrune then
        KL.Log.debug("PROPS", "World prop orphan prune skipped")
    end
    local okNodes, nodeCount = pcall(WP.syncBaseNodes, cell, playerCoords, lim)
    if okNodes and type(nodeCount) == "number" then
        created = created + nodeCount
    end

    -- 4. Floodlight tower illumination
    pcall(WP.syncFloodLights, cell, playerCoords, lim)

    -- 5. Dynamic world visual states & indicator lights
    pcall(WP.syncVisualStates, cell)

    return created
end

function WP.countMaterialized()
    return KL.Util.tableCount(_materialized)
end

function WP.getMaterialized()
    return _materialized
end

function WP.snapshotRuntimeState()
    local snap = {
        materialized = _materialized,
        floodLights = _floodLights,
        stateLights = _stateLights,
        visualStates = _visualStates,
        darkSwept = _darkSwept,
        forceFloodLights = WP.forceFloodLights,
    }
    _materialized = {}
    _floodLights = {}
    _stateLights = {}
    _visualStates = {}
    _darkSwept = {}
    WP.forceFloodLights = nil
    return snap
end

function WP.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    _materialized = (type(snap.materialized) == "table") and snap.materialized or {}
    _floodLights = (type(snap.floodLights) == "table") and snap.floodLights or {}
    _stateLights = (type(snap.stateLights) == "table") and snap.stateLights or {}
    _visualStates = (type(snap.visualStates) == "table") and snap.visualStates or {}
    _darkSwept = (type(snap.darkSwept) == "table") and snap.darkSwept or {}
    WP.forceFloodLights = snap.forceFloodLights
end

function WP.clearCache()
    local cell = getActiveCell()
    local ids = KL.Util.sortedKeys(_floodLights)
    for i = 1, #ids do
        local rec = _floodLights[ids[i]]
        if cell and rec then
            removeLampAt(cell, rec.x, rec.y, rec.z, rec.handle)
        end
    end
    local sids = KL.Util.sortedKeys(_stateLights)
    for i = 1, #sids do
        local rec = _stateLights[sids[i]]
        if cell and rec then
            removeLampAt(cell, rec.x, rec.y, rec.z, rec.handle)
        end
    end
    _floodLights = {}
    _stateLights = {}
    _visualStates = {}
    _darkSwept = {}
    _materialized = {}
end

-------------------------------------------------------------------------------
-- Multiplayer client hook: lampposts only exist in the VM that adds them, so
-- remote clients light synced floodlight towers locally.
-------------------------------------------------------------------------------
local function onClientMinute()
    if not KL.Util.isClientSide() then
        return
    end
    local players = normalizePlayers(nil)
    local coords = getPlayerCoords(players)
    if #coords == 0 then
        return
    end
    pcall(WP.syncFloodLights, nil, coords, WP.SYNC_RADIUS)
end

if type(Events) == "table" and Events.EveryOneMinute and type(Events.EveryOneMinute.Add) == "function"
    and not KL._WorldPropsClientHooked then
    KL._WorldPropsClientHooked = true
    pcall(function() Events.EveryOneMinute.Add(onClientMinute) end)
end

return WP
