-- KL_MultiplayerSync.lua
-- Client/server command bus ("KL_Net") keeping infrastructure, enclaves,
-- dialogue actions, and horde heat-maps synchronized across SP and MP.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.Sync = KnoxLegacy.Sync or {}

pcall(require, "KL_Factions")

local KL = KnoxLegacy
local Sync = KL.Sync

Sync.MODULE = KL.NET_MODULE or "KL_Net"

Sync.CMD = {
    REQ_FULL_SYNC        = "REQ_FULL_SYNC",
    REPAIR_UTILITY         = "REPAIR_UTILITY",
    RESET_BREAKER          = "RESET_BREAKER",
    ACTIVATE_FUEL_OVERRIDE = "ACTIVATE_FUEL_OVERRIDE",
    TRIGGER_SABOTAGE       = "TRIGGER_SABOTAGE",
    TRIGGER_FLARE          = "TRIGGER_FLARE",
    DEPLOY_DECOY           = "DEPLOY_DECOY",
    INSTALL_BAFFLE         = "INSTALL_BAFFLE",
    NPC_INTERACT           = "NPC_INTERACT",
    RECRUIT_ESCORT         = "RECRUIT_ESCORT",
    DISMISS_ESCORT         = "DISMISS_ESCORT",
    SWAP_COMPANION         = "SWAP_COMPANION",
    COMPANION_COMMAND      = "COMPANION_COMMAND",
    COMPANION_SHARE        = "COMPANION_SHARE",
    CATALOG_TRADE          = "CATALOG_TRADE",
    CALL_REINFORCEMENTS    = "CALL_REINFORCEMENTS",
    BROKER_TRUCE           = "BROKER_TRUCE",
    CHARGE_VEHICLE_BATTERY = "CHARGE_VEHICLE_BATTERY",
    SIPHON_VEHICLE_OVERRIDE = "SIPHON_VEHICLE_OVERRIDE",
    REPORT_NOISE           = "REPORT_NOISE",
    DEPLOY_BASE_NODE       = "DEPLOY_BASE_NODE",
    TOGGLE_BASE_NODE       = "TOGGLE_BASE_NODE",
    REMOVE_BASE_NODE       = "REMOVE_BASE_NODE",
    REQUEST_SUPPLY_DROP    = "REQUEST_SUPPLY_DROP",
    RELOAD_TURRET          = "RELOAD_TURRET",
    USE_WATER_PURIFIER     = "USE_WATER_PURIFIER",
    DEBUG_TOGGLE_UTILITY   = "DEBUG_TOGGLE_UTILITY",
    DEBUG_TRIP_BREAKER     = "DEBUG_TRIP_BREAKER",
    DEBUG_SPAWN_ENCLAVE    = "DEBUG_SPAWN_ENCLAVE",
    DEBUG_SPAWN_DISTRESS   = "DEBUG_SPAWN_DISTRESS",
    DEBUG_SET_RELATION     = "DEBUG_SET_RELATION",
    DEBUG_TRIGGER_HORDE    = "DEBUG_TRIGGER_HORDE",
    DEBUG_LAUNCH_RAID      = "DEBUG_LAUNCH_RAID",
    DEBUG_TRIGGER_EVENT    = "DEBUG_TRIGGER_EVENT",
    DEBUG_DEPLOY_COMPOUND  = "DEBUG_DEPLOY_COMPOUND",
    DEBUG_TELEPORT_ENCLAVE = "DEBUG_TELEPORT_ENCLAVE",
    DEBUG_FORCE_BROWNOUT   = "DEBUG_FORCE_BROWNOUT",
    DEBUG_RESTORE_ALL_SECTORS = "DEBUG_RESTORE_ALL_SECTORS",
    DEBUG_SPAWN_DECOY      = "DEBUG_SPAWN_DECOY",
    DEBUG_FORCE_REQUEST    = "DEBUG_FORCE_REQUEST",
    DEBUG_TOGGLE_EXTRACTION = "DEBUG_TOGGLE_EXTRACTION",
    DEBUG_SET_FACTION_REL  = "DEBUG_SET_FACTION_REL",
    DEBUG_SET_AFFINITY     = "DEBUG_SET_AFFINITY",

    SYNC_FULL_STATE        = "SYNC_FULL_STATE",
    SYNC_INFRASTRUCTURE    = "SYNC_INFRASTRUCTURE",
    SYNC_ENCLAVE_DELTA     = "SYNC_ENCLAVE_DELTA",
    SYNC_HEATMAP           = "SYNC_HEATMAP",
    SYNC_RADIO_MILESTONES  = "SYNC_RADIO_MILESTONES",
    SYNC_WORLD_EXTRAS      = "SYNC_WORLD_EXTRAS",
    SYNC_DIALOGUE          = "SYNC_DIALOGUE",
}

local _clientListeners = {}

function Sync.addClientListener(fn)
    if type(fn) == "function" then
        _clientListeners[#_clientListeners + 1] = fn
    end
end

local function notifyListeners(cmd, payload)
    for i = 1, #_clientListeners do
        pcall(_clientListeners[i], cmd, payload)
    end
end

-------------------------------------------------------------------------------
-- Transport Helpers (seamless SP direct dispatch)
-------------------------------------------------------------------------------
function Sync.sendToServer(cmd, args)
    local payload = args or {}
    if KL.Util.isClientSide() and type(sendClientCommand) == "function" then
        pcall(sendClientCommand, Sync.MODULE, cmd, payload)
        return true
    end
    -- Single-player or listen-server host: process directly
    local playerObj = (KL.Util and type(KL.Util.getLocalPlayer) == "function")
        and KL.Util.getLocalPlayer() or nil
    Sync.handleClientCommand(Sync.MODULE, cmd, playerObj, payload)
    return true
end

function Sync.sendToClient(playerObj, cmd, args)
    local payload = args or {}
    if KL.Util.isServerSide() and type(sendServerCommand) == "function" and playerObj then
        if KL.State and KL.State._overrideRoot ~= nil then
            return false
        end
        pcall(sendServerCommand, playerObj, Sync.MODULE, cmd, payload)
        return true
    end
    Sync.handleServerCommand(Sync.MODULE, cmd, payload)
    return true
end

function Sync.broadcast(cmd, args)
    local payload = args or {}
    if KL.Util.isServerSide() and type(sendServerCommand) == "function" then
        if KL.State and KL.State._overrideRoot ~= nil then
            return false
        end
        pcall(sendServerCommand, Sync.MODULE, cmd, payload)
        return true
    end
    Sync.handleServerCommand(Sync.MODULE, cmd, payload)
    return true
end

-------------------------------------------------------------------------------
-- Payload Builders
-------------------------------------------------------------------------------
function Sync.buildHeatSummary()
    local map = KL.HordeDirector and KL.HordeDirector.getMap() or { cells = {}, vectors = {} }
    return {
        cellSize = map.cellSize,
        cells = map.cells,
        vectors = map.vectors,
        decoys = map.decoys or {},
        baffles = map.baffles or {},
        waves = map.waves or {},
        sectorBurnout = map.sectorBurnout or {},
        lastDrift = map.lastDrift,
        totalPulses = map.totalPulses,
    }
end

function Sync.broadcastWorldDelta()
    local root = KL.State.getRoot()
    Sync.broadcast(Sync.CMD.SYNC_INFRASTRUCTURE, {
        sectors = root.infrastructure.sectors,
    })
    Sync.broadcast(Sync.CMD.SYNC_ENCLAVE_DELTA, {
        enclaves = root.enclaves,
        agents = root.agents,
    })
    Sync.broadcast(Sync.CMD.SYNC_HEATMAP, Sync.buildHeatSummary())
    Sync.broadcast(Sync.CMD.SYNC_RADIO_MILESTONES, {
        radioFeed = root.radioFeed,
        caravans = root.caravans,
        milestones = root.milestones,
    })
    Sync.broadcast(Sync.CMD.SYNC_WORLD_EXTRAS, {
        distressCalls = root.distressCalls or {},
        activeEscorts = root.activeEscorts or {},
        raids = root.raids or {},
        reinforcements = root.reinforcements or {},
        regionalEvent = root.regionalEvent,
        baseNodes = root.baseNodes or {},
        compoundStats = root.compoundStats or {},
        extractionBridge = root.extractionBridge,
        factionMatrix = root.factionMatrix,
    })
end

-------------------------------------------------------------------------------
-- Base Grid helpers
-------------------------------------------------------------------------------
Sync.BASE_DEPLOY_MAX_DIST = 20
Sync.STATION_MAX_DIST = 45
Sync.NODE_INTERACT_MAX_DIST = 25
Sync.FIELD_ACTION_MAX_DIST = 30
Sync.NOISE_REPORT_MAX_DIST = 45
Sync.NOISE_RATE_LIMIT_MS = 1000

local _noiseRateLimit = {}

local ALLOWED_CLIENT_NOISE_SOURCES = {
    gunshot = true,
    vehicle_horn = true,
    world_sound = true,
    signal_flare = true,
}

local BASE_NODE_KEYS = { "JUNCTION_BOX", "FLOODLIGHT_TOWER", "PERIMETER_ALARM", "SUPPLY_BEACON", "AUTO_TURRET", "WATER_PURIFIER" }

-- Accepts a node type key string, or a NODE_TYPES spec table (matched by
-- identity, then by item / label after a network round-trip copy).
function Sync.resolveBaseNodeType(value)
    local BG = KL.BaseGrid
    local NT = (type(BG) == "table" and type(BG.NODE_TYPES) == "table") and BG.NODE_TYPES or {}
    if type(value) == "string" then
        local key = string.upper(value)
        if NT[key] ~= nil then
            return key
        end
        for i = 1, #BASE_NODE_KEYS do
            if BASE_NODE_KEYS[i] == key then
                return key
            end
        end
        return nil
    end
    if type(value) == "table" then
        for i = 1, #BASE_NODE_KEYS do
            local key = BASE_NODE_KEYS[i]
            local spec = NT[key]
            if spec ~= nil then
                if spec == value then
                    return key
                end
                if value.item ~= nil and spec.item == value.item then
                    return key
                end
                if value.label ~= nil and spec.label == value.label then
                    return key
                end
            end
        end
    end
    return nil
end

local function baseGridFn(name)
    return type(KL.BaseGrid) == "table" and type(KL.BaseGrid[name]) == "function"
end

local function playerXY(playerObj)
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

local function isPlayerWithinRange(playerObj, tx, ty, maxDist)
    if not KL.Util.isServerSide() then
        return true
    end
    local px, py = playerXY(playerObj)
    local x, y = tonumber(tx), tonumber(ty)
    if not px or not py or not x or not y then
        return true
    end
    return KL.Util.dist2D(px, py, x, y) <= (tonumber(maxDist) or 30)
end

local function isPlayerNearStation(playerObj, sectorId, utilityType)
    if not KL.Util.isServerSide() or not KL.Infrastructure then
        return true
    end
    local sec = sectorId and KL.Infrastructure.getSector(sectorId) or nil
    local util = sec and (utilityType == "power" and sec.power or (utilityType == "water" and sec.water or nil)) or nil
    if not util or not util.x or not util.y then
        return true
    end
    return isPlayerWithinRange(playerObj, util.x, util.y, Sync.STATION_MAX_DIST)
end

local function consumePlayerItemSafe(playerObj, fullType)
    if not playerObj or type(playerObj.getInventory) ~= "function" then
        return true
    end
    local okInv, inv = pcall(function() return playerObj:getInventory() end)
    if not okInv or not inv or type(inv.getFirstTypeRecurse) ~= "function" then
        return true
    end
    local okIt, it = pcall(function() return inv:getFirstTypeRecurse(fullType) end)
    if not okIt or not it or type(it.getContainer) ~= "function" then
        return false
    end
    local okCont, cont = pcall(function() return it:getContainer() end)
    if not okCont or not cont or type(cont.Remove) ~= "function" then
        return false
    end
    local okRem = pcall(function() cont:Remove(it) end)
    if okRem then
        if KL.Util and type(KL.Util.syncRemoveItem) == "function" then
            KL.Util.syncRemoveItem(cont, it)
        end
        return true
    end
    return false
end

local function canManageBaseNode(playerObj, playerId, node)
    if type(node) ~= "table" then
        return false
    end
    if not KL.Util.isServerSide() then
        return true
    end
    if node.ownerId == nil or node.ownerId == playerId then
        return true
    end
    return KL.Util.isDebugAllowed(playerObj)
end

local function describeBaseError(err)
    local e = tostring(err or "unknown")
    if string.sub(e, 1, 13) == "missing_item:" then
        return "missing kit (" .. string.sub(e, 14) .. ")"
    elseif string.sub(e, 1, 16) == "cooldown_active:" then
        return "beacon recharging (" .. string.sub(e, 17) .. " left)"
    elseif e == "no_friendly_enclave" then
        return "no friendly or allied enclave answers the beacon"
    elseif e == "unknown_node" then
        return "node not found"
    elseif e == "missing_ammo" then
        return "no compatible ammo in inventory (9mm / Shells / 5.56)"
    elseif e == "turret_full" then
        return "turret magazine is already full"
    elseif e == "purifier_empty" then
        return "water purifier reservoir is empty"
    end
    return e
end

function Sync.broadcastBaseGrid()
    local root = KL.State.getRoot()
    Sync.broadcast(Sync.CMD.SYNC_INFRASTRUCTURE, {
        sectors = root.infrastructure.sectors,
    })
    Sync.broadcast(Sync.CMD.SYNC_WORLD_EXTRAS, {
        baseNodes = root.baseNodes or {},
        compoundStats = root.compoundStats or {},
    })
    Sync.broadcast(Sync.CMD.SYNC_RADIO_MILESTONES, {
        radioFeed = root.radioFeed,
        milestones = root.milestones,
    })
end

local function refreshClientBaseLights()
    if not KL.Util.isClientSide() then
        return
    end
    local WP = KL.WorldProps
    if type(WP) ~= "table" or type(WP.syncFloodLights) ~= "function" then
        return
    end
    local px, py = nil, nil
    local p = (KL.Util and type(KL.Util.getLocalPlayer) == "function")
        and KL.Util.getLocalPlayer() or nil
    if p then
        px, py = playerXY(p)
    end
    if px and py then
        pcall(WP.syncFloodLights, nil, { { x = px, y = py } }, nil)
    end
end

-------------------------------------------------------------------------------
-- Authoritative Debug Command Helpers (admin-gated)
-------------------------------------------------------------------------------
local function safeCallMethod(obj, methodName, a1, a2)
    if obj == nil then
        return false, nil
    end
    if a2 ~= nil then
        return KL.Util.safeCall(obj, methodName, a1, a2)
    elseif a1 ~= nil then
        return KL.Util.safeCall(obj, methodName, a1)
    end
    return KL.Util.safeCall(obj, methodName)
end

local function findTargetEnclave(enclaveId, playerObj)
    if not KL.NPCBrain or type(KL.NPCBrain.getEnclaves) ~= "function" then
        return nil
    end
    if enclaveId and type(KL.NPCBrain.getEnclave) == "function" then
        local exact = KL.NPCBrain.getEnclave(enclaveId)
        if exact then
            return exact
        end
    end
    local enclaves = KL.NPCBrain.getEnclaves()
    local ids = KL.Util.sortedKeys(enclaves)
    local px, py = playerXY(playerObj)
    local bestEnc = nil
    local bestDist = math.huge
    for i = 1, #ids do
        local e = enclaves[ids[i]]
        if type(e) == "table" then
            if px and py then
                local d = KL.Util.dist2D(px, py, e.x, e.y)
                if d < bestDist then
                    bestDist = d
                    bestEnc = e
                end
            elseif not bestEnc then
                bestEnc = e
            end
        end
    end
    return bestEnc
end

local function resolveTeleportPad(enc)
    local tx = (tonumber(enc.x) or 0) + 0.5
    local ty = (tonumber(enc.y) or 0) + 0.5
    local tz = 0
    local cell = nil
    if type(getCell) == "function" then
        local okC, c = pcall(getCell)
        if okC and c then
            cell = c
        end
    end
    local SV = KL.SurvivorVisuals
    local hasPad = false
    if type(enc.layoutMeta) == "table" and type(enc.layoutMeta.spawnPads) == "table" then
        local pads = enc.layoutMeta.spawnPads
        for i = 1, #pads do
            local p = pads[i]
            if type(p) == "table" and tonumber(p.x) and tonumber(p.y) then
                local px = math.floor(tonumber(p.x))
                local py = math.floor(tonumber(p.y))
                local pz = math.floor(tonumber(p.z) or 0)
                if cell and type(cell.getGridSquare) == "function"
                    and type(SV) == "table" and type(SV.isSquareSafe) == "function" then
                    local okSq, sq = pcall(function() return cell:getGridSquare(px, py, pz) end)
                    if okSq and sq and SV.isSquareSafe(sq, true) then
                        tx, ty, tz = px + 0.5, py + 0.5, pz
                        hasPad = true
                        break
                    end
                else
                    tx, ty, tz = px + 0.5, py + 0.5, pz
                    hasPad = true
                    break
                end
            end
        end
    end
    if (not hasPad) and cell and type(SV) == "table" and type(SV.findSafeSpawnSquare) == "function" then
        local okSq, sq = pcall(SV.findSafeSpawnSquare, cell, enc.x, enc.y, 12, true)
        if okSq and sq and type(sq.getX) == "function" and type(sq.getY) == "function" then
            local okX, sx = pcall(function() return sq:getX() end)
            local okY, sy = pcall(function() return sq:getY() end)
            if okX and okY and type(sx) == "number" and type(sy) == "number" then
                tx = sx + 0.5
                ty = sy + 0.5
                if type(sq.getZ) == "function" then
                    local okZ, sz = pcall(function() return sq:getZ() end)
                    if okZ and type(sz) == "number" then
                        tz = sz
                    end
                end
            end
        end
    end
    return tx, ty, tz
end

local function syncWorldPropsForDebug(playerObj, fallbackCoords)
    if not KL.WorldProps then
        return
    end
    local targets = playerObj and { playerObj } or (fallbackCoords and { fallbackCoords } or nil)
    if targets and type(KL.WorldProps.syncNearPlayers) == "function" then
        pcall(KL.WorldProps.syncNearPlayers, targets)
    end
    if type(KL.WorldProps.syncVisualStates) == "function" then
        pcall(KL.WorldProps.syncVisualStates)
    end
end

local function handleDebugCommandEx(command, playerObj, playerId, data)
    if not KL.Util.isDebugAllowed(playerObj, true) then
        KL.Log.warn("NET", "Rejected unauthorized " .. tostring(command) .. " from " .. tostring(playerId))
        return true
    end

    if command == Sync.CMD.DEBUG_TELEPORT_ENCLAVE then
        local enc = findTargetEnclave(data.enclaveId, playerObj)
        if not enc then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Teleport failed: enclave not found.",
            })
            return true
        end
        local tx, ty, tz = resolveTeleportPad(enc)
        if playerObj then
            safeCallMethod(playerObj, "setX", tx)
            safeCallMethod(playerObj, "setY", ty)
            safeCallMethod(playerObj, "setZ", tz)
            if not safeCallMethod(playerObj, "setLastX", tx) and type(playerObj) == "table" then
                safeCallMethod(playerObj, "setLx", tx)
            end
            if not safeCallMethod(playerObj, "setLastY", ty) and type(playerObj) == "table" then
                safeCallMethod(playerObj, "setLy", ty)
            end
            safeCallMethod(playerObj, "setCurrentSquareFromPosition")
            safeCallMethod(playerObj, "ensureOnTile")
        end
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = true,
            enclaveId = enc.id,
            x = tx,
            y = ty,
            z = tz,
            text = string.format("Teleported to %s (%.0f, %.0f).", tostring(enc.name or enc.id), tx, ty),
        })
        return true
    elseif command == Sync.CMD.DEBUG_FORCE_BROWNOUT then
        if not KL.Infrastructure then
            return true
        end
        local sid = data.sectorId
        if not sid or sid == "" then
            local px, py = playerXY(playerObj)
            if px and py and type(KL.Infrastructure.getSectorIdForCoords) == "function" then
                sid = KL.Infrastructure.getSectorIdForCoords(px, py)
            end
            if not sid then
                local ids = KL.Util.sortedKeys(KL.Infrastructure.getSectors())
                sid = ids[1]
            end
        end
        local sec = sid and KL.Infrastructure.getSector(sid) or nil
        if not sec or not sec.power then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Force brownout failed: unknown sector.",
            })
            return true
        end
        local p = sec.power
        p.stage = 2
        p.integrity = 45
        p.status = "DEGRADED"
        p.breakerTripped = false
        p.fuelOverrideHours = 0
        p.overrideBoosted = false
        p.lastUpdatedHour = KL.Util.getGameHours()
        local root = KL.State.getRoot()
        root.infrastructure.powerControlActive = true
        root.infrastructure.worldControlActive = true
        if type(KL.Infrastructure.recalculateGridLoads) == "function" then
            pcall(KL.Infrastructure.recalculateGridLoads)
        end
        p.brownoutActive = true
        if playerObj and type(KL.Infrastructure.applySectorGridToWorld) == "function" then
            pcall(KL.Infrastructure.applySectorGridToWorld, playerObj, true)
        end
        syncWorldPropsForDebug(playerObj, { x = p.x, y = p.y })
        if KL.Radio and type(KL.Radio.broadcast) == "function" then
            pcall(KL.Radio.broadcast, "GRID",
                string.format("BROWNOUT ALERT: %s power grid degraded to 45%% capacity.", tostring(sec.name or sid)),
                sid, { x = p.x, y = p.y })
        end
        KL.State.transmit()
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = true,
            sectorId = sid,
            text = "Forced brownout in " .. tostring(sec.name or sid) .. " (DEGRADED).",
        })
        return true
    elseif command == Sync.CMD.DEBUG_RESTORE_ALL_SECTORS then
        if not KL.Infrastructure then
            return true
        end
        local sectors = KL.Infrastructure.getSectors()
        local nowHour = KL.Util.getGameHours()
        local maxStage = tonumber(KL.Infrastructure.MAX_STAGE) or 3
        local count = 0
        for _, sec in pairs(sectors) do
            if type(sec) == "table" then
                count = count + 1
                local utils = { sec.power, sec.water }
                for i = 1, 2 do
                    local u = utils[i]
                    if type(u) == "table" then
                        u.stage = maxStage
                        u.integrity = 100
                        u.status = "ONLINE"
                        u.brownoutActive = false
                        u.breakerTripped = false
                        u.fuelOverrideHours = 0
                        u.overrideBoosted = false
                        u.lastUpdatedHour = nowHour
                    end
                end
            end
        end
        local root = KL.State.getRoot()
        root.infrastructure.powerControlActive = true
        root.infrastructure.waterControlActive = true
        root.infrastructure.worldControlActive = true
        if type(KL.Infrastructure.recalculateGridLoads) == "function" then
            pcall(KL.Infrastructure.recalculateGridLoads)
        end
        for _, sec in pairs(sectors) do
            if type(sec) == "table" then
                if type(sec.power) == "table" then sec.power.brownoutActive = false end
                if type(sec.water) == "table" then sec.water.brownoutActive = false end
            end
        end
        if playerObj and type(KL.Infrastructure.applySectorGridToWorld) == "function" then
            pcall(KL.Infrastructure.applySectorGridToWorld, playerObj, true)
        end
        syncWorldPropsForDebug(playerObj, nil)
        KL.State.transmit()
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = true,
            count = count,
            text = string.format("Restored all %d utility sectors to ONLINE (100%%).", count),
        })
        return true
    elseif command == Sync.CMD.DEBUG_SPAWN_DECOY then
        if not KL.HordeDirector then
            return true
        end
        local px, py = playerXY(playerObj)
        local dx = tonumber(data.x) or (px and (px + 1)) or 10618
        local dy = tonumber(data.y) or (py and (py + 1)) or 9312
        local dur = tonumber(data.durationHours) or 6.0
        local decoy = KL.HordeDirector.deployDecoy(dx, dy, dur)
        syncWorldPropsForDebug(playerObj, { x = dx, y = dy })
        KL.State.transmit()
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = decoy ~= nil,
            decoyId = decoy and decoy.id or nil,
            text = decoy
                and string.format("Test acoustic decoy spawned at (%.0f, %.0f).", decoy.x, decoy.y)
                or "Could not spawn acoustic decoy.",
        })
        return true
    elseif command == Sync.CMD.DEBUG_FORCE_REQUEST then
        local enc = findTargetEnclave(data.enclaveId, playerObj)
        if not enc or not KL.NPCBrain or type(KL.NPCBrain.refreshServiceRequest) ~= "function" then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Force request failed: enclave not found.",
            })
            return true
        end
        enc.activeRequest = nil
        enc.nextRequestAfterHour = 0
        local req = KL.NPCBrain.refreshServiceRequest(enc)
        KL.State.transmit()
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = req ~= nil,
            enclaveId = enc.id,
            text = req
                and string.format("Refreshed request for %s: %s", tostring(enc.name or enc.id), tostring(req.summary or req.kind))
                or "Could not refresh enclave request.",
        })
        return true
    elseif command == Sync.CMD.DEBUG_TOGGLE_EXTRACTION then
        if not KL.ExtractionBridge then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "ExtractionBridge module not loaded.",
            })
            return true
        end
        local px, py = playerXY(playerObj)
        local tx = tonumber(data.x) or px
        local ty = tonumber(data.y) or py
        local coords = (tx and ty) and { x = tx, y = ty } or nil
        local sid = data.sectorId
        if (not sid or sid == "") and tx and ty and KL.Infrastructure
            and type(KL.Infrastructure.getSectorIdForCoords) == "function" then
            sid = KL.Infrastructure.getSectorIdForCoords(tx, ty)
        end
        local status
        if data.pulseOnly == true then
            status = KL.ExtractionBridge.triggerPulse(playerObj)
        else
            status = KL.ExtractionBridge.toggleSimulation(sid, coords)
        end
        Sync.broadcastWorldDelta()
        local msg
        if data.pulseOnly == true then
            msg = string.format("Extraction pulse sent (%s, readiness %d%%, spikes %d).",
                tostring(status and status.sectorName or sid or "sector"),
                tonumber(status and status.readinessPct) or 0,
                tonumber(status and status.heatSpikesSent) or 0)
        elseif status and status.active then
            msg = string.format("Extraction bridge ACTIVE (%s) in %s (readiness %d%%).",
                tostring(status.mode), tostring(status.sectorName), tonumber(status.readinessPct) or 0)
        else
            msg = string.format("Extraction bridge IDLE (%s).", tostring(status and status.mode or "ABSENT"))
        end
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = type(status) == "table",
            extraction = status,
            text = msg,
        })
        return true
    elseif command == Sync.CMD.DEBUG_SET_FACTION_REL then
        if not KL.Factions or type(KL.Factions.setFactionRelation) ~= "function" then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Factions module not loaded.",
            })
            return true
        end
        local fa = data.factionA or data.a
        local fb = data.factionB or data.b
        if type(fa) ~= "string" or fa == "" or type(fb) ~= "string" or fb == "" then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Invalid faction pair.",
            })
            return true
        end
        local newScore, newState
        if data.delta ~= nil and type(KL.Factions.adjustFactionRelation) == "function" then
            newScore, newState = KL.Factions.adjustFactionRelation(fa, fb, tonumber(data.delta) or 0, data.reason or "debug_adjust")
        else
            newScore, newState = KL.Factions.setFactionRelation(fa, fb, tonumber(data.score) or 0, data.reason or "debug_set")
        end
        KL.State.transmit()
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = true,
            factionA = fa,
            factionB = fb,
            score = newScore,
            state = newState,
            text = string.format("Faction relation %s <-> %s -> %d [%s].",
                tostring(fa), tostring(fb), tonumber(newScore) or 0, tostring(newState or "NEUTRAL")),
        })
        return true
    elseif command == Sync.CMD.DEBUG_SET_AFFINITY then
        if not KL.NPCBrain or type(KL.NPCBrain.adjustAgentAffinity) ~= "function" then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "NPCBrain affinity API unavailable.",
            })
            return true
        end
        local agent = data.agentId and KL.NPCBrain.getAgent(data.agentId) or nil
        if not agent then
            local px, py = playerXY(playerObj)
            if px and py and type(KL.NPCBrain.findNearestAgent) == "function" then
                agent = KL.NPCBrain.findNearestAgent(px, py, 60)
            end
        end
        if not agent then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "No target survivor found for affinity adjustment.",
            })
            return true
        end
        local targetPid = data.playerId or playerId
        local delta = tonumber(data.delta)
        if delta == nil then
            local targetVal = tonumber(data.affinity) or tonumber(data.value) or 0
            local curVal = (type(KL.NPCBrain.getAgentAffinity) == "function")
                and KL.NPCBrain.getAgentAffinity(agent, targetPid) or 0
            delta = targetVal - curVal
        end
        local newAff = KL.NPCBrain.adjustAgentAffinity(agent, targetPid, delta, data.reason or "debug_affinity")
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = true,
            agentId = agent.id,
            affinity = newAff,
            text = string.format("%s affinity -> %.0f/100.", tostring(agent.name or agent.id), tonumber(newAff) or 0),
        })
        return true
    end

    return false
end

local function handleDebugCommand(command, playerObj, playerId, data)
    if not KL.Util.isDebugAllowed(playerObj, true) then
        KL.Log.warn("NET", "Rejected unauthorized " .. tostring(command) .. " from " .. tostring(playerId))
        return
    end

    if handleDebugCommandEx(command, playerObj, playerId, data) then
        return
    end

    if command == Sync.CMD.DEBUG_TOGGLE_UTILITY then
        if KL.Infrastructure then
            if data.sectorId == "ALL" then
                KL.Infrastructure.forceAllUtilities(data.utilityType or "all", data.isOnline == true)
            else
                KL.Infrastructure.forceUtilityState(data.sectorId, data.utilityType, data.isOnline == true)
            end
            Sync.broadcast(Sync.CMD.SYNC_INFRASTRUCTURE, {
                sectors = KL.State.getRoot().infrastructure.sectors,
            })
        end
    elseif command == Sync.CMD.DEBUG_SPAWN_ENCLAVE then
        if KL.NPCBrain then
            local enc = KL.NPCBrain.spawnEnclave(data.x, data.y, {
                ignoreCap = true,
                memberCount = data.memberCount or 4,
                playerId = playerId,
            })
            if enc then
                if KL.EnclaveWorld and type(KL.EnclaveWorld.materializeEnclave) == "function" then
                    pcall(KL.EnclaveWorld.materializeEnclave, enc, playerObj)
                end
                Sync.broadcast(Sync.CMD.SYNC_ENCLAVE_DELTA, {
                    enclaves = KL.State.getRoot().enclaves,
                    agents = KL.State.getRoot().agents,
                })
            end
        end
    elseif command == Sync.CMD.DEBUG_SET_RELATION then
        if KL.NPCBrain then
            KL.NPCBrain.setRelationshipTier(data.enclaveId, playerId, data.tier or "NEUTRAL")
            local enc = KL.NPCBrain.getEnclave(data.enclaveId)
            if enc and KL.EnclaveWorld and type(KL.EnclaveWorld.materializeEnclave) == "function" then
                pcall(KL.EnclaveWorld.materializeEnclave, enc, playerObj)
            end
            Sync.broadcast(Sync.CMD.SYNC_ENCLAVE_DELTA, {
                enclaves = KL.State.getRoot().enclaves,
                agents = KL.State.getRoot().agents,
            })
        end
    elseif command == Sync.CMD.DEBUG_TRIGGER_HORDE then
        if KL.HordeDirector then
            KL.HordeDirector.triggerHordeDrift(data.x, data.y, data.intensity or 140)
            Sync.broadcast(Sync.CMD.SYNC_HEATMAP, Sync.buildHeatSummary())
        end
    elseif command == Sync.CMD.DEBUG_TRIP_BREAKER then
        if KL.Infrastructure then
            local sid = data.sectorId
            local uType = data.utilityType or "power"
            local ok, res = KL.Infrastructure.tripBreaker(sid, uType, "debug_trip")
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and ("Breaker tripped: " .. tostring(sid) .. " " .. tostring(uType)) or ("Trip breaker failed: " .. tostring(res)),
            })
        end
    elseif command == Sync.CMD.DEBUG_SPAWN_DISTRESS then
        if KL.Radio and KL.NPCBrain then
            local enc = findTargetEnclave(data.enclaveId, playerObj)
            if enc then
                local call = KL.Radio.spawnDistressCall(enc, "debug_distress")
                Sync.broadcastWorldDelta()
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                    ok = call ~= nil,
                    text = call and ("Distress call spawned for " .. tostring(enc.name) .. ".") or "Could not spawn distress call.",
                })
            end
        end
    elseif command == Sync.CMD.DEBUG_LAUNCH_RAID then
        if KL.Raids and type(KL.Raids.launchRaid) == "function" and KL.NPCBrain then
            local px, py = data.x, data.y
            if not px or not py then
                local vx, vy = playerXY(playerObj)
                px, py = px or vx, py or vy
            end
            px = tonumber(px) or 10618
            py = tonumber(py) or 9312
            local bestHostile, bestHostileDist = nil, math.huge
            local bestAny, bestAnyDist = nil, math.huge
            for _, e in pairs(KL.NPCBrain.getEnclaves()) do
                local d = KL.Util.dist2D(px, py, e.x, e.y)
                if d < bestAnyDist then
                    bestAnyDist = d
                    bestAny = e
                end
                if KL.NPCBrain.getRelationTier(e, playerId) == "HOSTILE" and d < bestHostileDist then
                    bestHostileDist = d
                    bestHostile = e
                end
            end
            local enc = bestHostile or bestAny
            if enc then
                local sid = data.sectorId
                    or (KL.Infrastructure and KL.Infrastructure.getSectorIdForCoords(px, py))
                    or enc.sectorId
                local raid = KL.Raids.launchRaid(enc, "player_base", { x = px, y = py }, sid)
                if raid then
                    raid.phase = "ASSAULTING"
                    raid.remainingHours = KL.Raids.ASSAULT_HOURS
                    if playerObj and KL.EnclaveWorld and type(KL.EnclaveWorld.syncRaidsAndReinforcements) == "function" then
                        pcall(KL.EnclaveWorld.syncRaidsAndReinforcements, { playerObj })
                    end
                end
                Sync.broadcastWorldDelta()
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                    ok = raid ~= nil,
                    text = raid and ("Hostile raid launched from " .. tostring(enc.name) .. ".") or "Could not launch raid.",
                })
            else
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                    ok = false,
                    text = "No enclaves available to launch a raid.",
                })
            end
        end
    elseif command == Sync.CMD.DEBUG_TRIGGER_EVENT then
        if KL.Infrastructure and type(KL.Infrastructure.tickRegionalEvents) == "function" then
            local ev = KL.Infrastructure.tickRegionalEvents(0, data.eventKind)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ev ~= nil,
                text = ev and ("Regional event triggered: " .. tostring(ev.label or ev.kind)) or "Could not trigger regional event.",
            })
        end
    elseif command == Sync.CMD.DEBUG_DEPLOY_COMPOUND then
        if baseGridFn("deployTestCompound") then
            local okCall, ok, res = pcall(KL.BaseGrid.deployTestCompound, playerObj, tonumber(data.x), tonumber(data.y))
            if okCall and ok then
                Sync.broadcastBaseGrid()
            end
            local summary = (okCall and ok and type(res) == "table") and res.summary or nil
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = okCall and ok == true,
                text = (okCall and ok)
                    and string.format("Bastion compound deployed (%d nodes, Tier %d).",
                        tonumber(res.count) or 0, summary and tonumber(summary.tier) or 0)
                    or ("Bastion compound failed: " .. describeBaseError(okCall and res or "internal_error")),
            })
        end
    end
end

local function handleCompanionCommand(command, playerObj, data)
    if not KL.NPCBrain then
        return
    end
    if command == Sync.CMD.SWAP_COMPANION then
        if type(KL.NPCBrain.recruitEscort) ~= "function" then
            return
        end
        local ok, res = KL.NPCBrain.recruitEscort(data.agentId, playerObj, { forceSwap = true })
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = ok,
            agentId = data.agentId,
            text = ok and "Companion swapped successfully." or ("Cannot swap companion: " .. tostring(res)),
        })
    elseif command == Sync.CMD.COMPANION_COMMAND then
        if type(KL.NPCBrain.setCompanionCommand) ~= "function" then
            return
        end
        local cmdType = data.cmdType or data.command
        local ok, res = KL.NPCBrain.setCompanionCommand(data.agentId, playerObj, cmdType, data.value)
        Sync.broadcastWorldDelta()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = ok,
            agentId = data.agentId,
            text = ok
                and ("Companion " .. tostring(cmdType) .. " set to " .. tostring(data.value) .. ".")
                or ("Companion command failed: " .. tostring(res)),
        })
    elseif command == Sync.CMD.COMPANION_SHARE then
        if type(KL.NPCBrain.shareCompanionSupplies) ~= "function" then
            return
        end
        local direction = data.direction or data.action
        local dirKey = string.upper(tostring(direction or ""))
        local ok, res = KL.NPCBrain.shareCompanionSupplies(data.agentId, playerObj, direction)
        Sync.broadcastWorldDelta()
        local okMsg = (dirKey == "GIVE_AMMO")
            and "Ammo resupplied (+12 rds)."
            or ("Companion supply exchange complete (" .. tostring(direction) .. ").")
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
            ok = ok,
            agentId = data.agentId,
            text = ok
                and okMsg
                or ("Supply exchange failed: " .. tostring(res)),
        })
    end
end

-------------------------------------------------------------------------------
-- Authoritative Server Command Handler
-------------------------------------------------------------------------------
function Sync.handleClientCommand(moduleName, command, playerObj, args)
    if moduleName ~= Sync.MODULE then
        return
    end
    local data = args or {}
    local playerId = KL.Util.getPlayerId(playerObj)

    if command == Sync.CMD.REQ_FULL_SYNC then
        local root = KL.State.getRoot()
        Sync.sendToClient(playerObj, Sync.CMD.SYNC_FULL_STATE, {
            snapshot = KL.State.exportSnapshot(),
            factionMatrix = root.factionMatrix,
        })
        return
    elseif command == Sync.CMD.REPAIR_UTILITY then
        if KL.Infrastructure then
            if not isPlayerNearStation(playerObj, data.sectorId, data.utilityType) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Repair blocked: too far from station." })
                return
            end
            local ok, status = KL.Infrastructure.performRepair(
                playerObj, data.sectorId, data.utilityType, false)
            if ok then
                Sync.broadcast(Sync.CMD.SYNC_INFRASTRUCTURE, {
                    sectors = KL.State.getRoot().infrastructure.sectors,
                })
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                    ok = true,
                    text = "Utility repair complete: " .. tostring(data.utilityType) .. " is now " .. tostring(status) .. ".",
                })
            else
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                    ok = false,
                    text = "Repair blocked: " .. tostring(status),
                })
            end
        end
        return
    elseif command == Sync.CMD.RESET_BREAKER then
        if KL.Infrastructure then
            if not isPlayerNearStation(playerObj, data.sectorId, data.utilityType) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Breaker reset blocked: too far from station." })
                return
            end
            local ok, res = KL.Infrastructure.resetBreaker(playerObj, data.sectorId, data.utilityType, false)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and ("Breaker reset complete: " .. tostring(data.utilityType) .. " restored.") or ("Breaker reset blocked: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.TRIGGER_FLARE then
        if KL.HordeDirector then
            local px, py = playerXY(playerObj)
            local fx = tonumber(data.x) or px
            local fy = tonumber(data.y) or py
            if not isPlayerWithinRange(playerObj, fx, fy, Sync.FIELD_ACTION_MAX_DIST) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "Signal flare blocked: target out of range." })
                return
            end
            if not consumePlayerItemSafe(playerObj, "KnoxLegacy.KL_SignalFlarePack") then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "No Signal Flare Pack in inventory." })
                return
            end
            KL.HordeDirector.triggerSignalFlare(fx, fy)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "Signal flare fired - brief horde pull active." })
        end
        return
    elseif command == Sync.CMD.RECRUIT_ESCORT then
        if KL.NPCBrain and type(KL.NPCBrain.recruitEscort) == "function" then
            local ok, res = KL.NPCBrain.recruitEscort(data.agentId, playerObj, false)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                agentId = data.agentId,
                text = ok and "Survivor joined as escort." or ("Cannot recruit escort: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.DISMISS_ESCORT then
        if KL.NPCBrain and type(KL.NPCBrain.dismissEscort) == "function" then
            local ok, res = KL.NPCBrain.dismissEscort(data.agentId, playerObj)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                agentId = data.agentId,
                text = ok and "Escort dismissed back to patrol." or ("Cannot dismiss escort: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.SWAP_COMPANION
        or command == Sync.CMD.COMPANION_COMMAND
        or command == Sync.CMD.COMPANION_SHARE then
        handleCompanionCommand(command, playerObj, data)
        return
    elseif command == Sync.CMD.CATALOG_TRADE then
        if KL.Dialogue and KL.NPCBrain then
            local enc = data.enclaveId and KL.NPCBrain.getEnclave(data.enclaveId) or nil
            if not enc and data.agentId then
                local agent = KL.NPCBrain.getAgent(data.agentId)
                enc = agent and KL.NPCBrain.getEnclave(agent.enclaveId) or nil
            end
            if enc then
                local speakerId = data.agentId or (enc.memberIds and enc.memberIds[1]) or nil
                local ok, res = KL.Dialogue.executeCatalogTrade(enc, playerObj, data.itemKey, { suppressOverhead = true })
                Sync.broadcastWorldDelta()
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                    ok = ok,
                    agentId = speakerId,
                    text = tostring(res or (ok and "Trade completed." or "Trade unavailable.")),
                })
            end
        end
        return
    elseif command == Sync.CMD.CALL_REINFORCEMENTS then
        if KL.Raids and type(KL.Raids.callReinforcements) == "function" then
            local ok, res = KL.Raids.callReinforcements(playerObj, false)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and "Allied reinforcements dispatched (2h patrol)." or ("Reinforcements unavailable: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.BROKER_TRUCE then
        if KL.Raids and type(KL.Raids.brokerTruce) == "function" then
            local ok, res = KL.Raids.brokerTruce(data.enclaveId, playerObj, false)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and "Truce brokered - enclave standing shifted to NEUTRAL." or ("Truce failed: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.CHARGE_VEHICLE_BATTERY then
        if KL.VehicleGrid and type(KL.VehicleGrid.chargeVehicleBattery) == "function" then
            local ok, res = KL.VehicleGrid.chargeVehicleBattery(playerObj, false)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and "Vehicle battery fully charged from sector grid." or ("Cannot charge battery: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.SIPHON_VEHICLE_OVERRIDE then
        if KL.VehicleGrid and type(KL.VehicleGrid.siphonVehicleForOverride) == "function" then
            if not isPlayerNearStation(playerObj, data.sectorId, data.utilityType) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Siphon failed: too far from station." })
                return
            end
            local ok, res = KL.VehicleGrid.siphonVehicleForOverride(playerObj, data.sectorId, data.utilityType, false)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and "Siphoned vehicle fuel - emergency override boosted to 42h." or ("Siphon failed: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.ACTIVATE_FUEL_OVERRIDE then
        if KL.Infrastructure then
            if not isPlayerNearStation(playerObj, data.sectorId, data.utilityType) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Fuel override blocked: too far from station." })
                return
            end
            local ok, res = KL.Infrastructure.activateFuelOverride(playerObj, data.sectorId, data.utilityType, false)
            local hrs = 36
            local sec = data.sectorId and KL.Infrastructure.getSector(data.sectorId) or nil
            if sec and sec[data.utilityType] and sec[data.utilityType].fuelOverrideHours then
                hrs = math.floor(tonumber(sec[data.utilityType].fuelOverrideHours) or 36)
            end
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and ("Emergency fuel override engaged (" .. tostring(hrs) .. "h bridge).") or ("Fuel override blocked: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.TRIGGER_SABOTAGE then
        if KL.Infrastructure then
            if not isPlayerNearStation(playerObj, data.sectorId, data.utilityType) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Sabotage unavailable: too far from station." })
                return
            end
            local target = nil
            if data.targetX and data.targetY then
                target = { x = tonumber(data.targetX), y = tonumber(data.targetY) }
            end
            local ok, res = KL.Infrastructure.triggerSabotagePulse(playerObj, data.sectorId, data.utilityType, target, false)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                text = ok and "Sabotage siren triggered! Heavy horde draw incoming." or ("Sabotage unavailable: " .. tostring(res)),
            })
        end
        return
    elseif command == Sync.CMD.DEPLOY_DECOY then
        if KL.HordeDirector then
            local px, py = playerXY(playerObj)
            local dx = tonumber(data.x) or px
            local dy = tonumber(data.y) or py
            if not isPlayerWithinRange(playerObj, dx, dy, Sync.FIELD_ACTION_MAX_DIST) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "Decoy blocked: target out of range." })
                return
            end
            if not consumePlayerItemSafe(playerObj, "KnoxLegacy.KL_AcousticDecoyBeacon") then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "No Acoustic Decoy Beacon in inventory." })
                return
            end
            KL.HordeDirector.deployDecoy(dx, dy, 6.0)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "Acoustic Decoy Beacon activated (6h heat siphon)." })
        end
        return
    elseif command == Sync.CMD.INSTALL_BAFFLE then
        if KL.HordeDirector then
            local px, py = playerXY(playerObj)
            local bx = tonumber(data.x) or px
            local by = tonumber(data.y) or py
            if not isPlayerWithinRange(playerObj, bx, by, Sync.FIELD_ACTION_MAX_DIST) then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "Baffle blocked: target out of range." })
                return
            end
            if not consumePlayerItemSafe(playerObj, "KnoxLegacy.KL_GeneratorBaffleKit") then
                Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "No Generator Sound Baffle Kit in inventory." })
                return
            end
            KL.HordeDirector.registerGeneratorBaffle(bx, by)
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { text = "Generator baffle installed (-40% heat output)." })
        end
        return
    elseif command == Sync.CMD.NPC_INTERACT then
        local agent = KL.NPCBrain and KL.NPCBrain.getAgent(data.agentId)
        local enc = agent and KL.NPCBrain.getEnclave(agent.enclaveId)
        if agent and enc and KL.Dialogue then
            local ok, text = KL.Dialogue.executeDialogueOption(agent, enc, playerObj, data.optionId or "hail", { suppressOverhead = true })
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = ok,
                agentId = agent.id,
                text = text,
            })
            Sync.broadcast(Sync.CMD.SYNC_ENCLAVE_DELTA, {
                enclaves = KL.State.getRoot().enclaves,
                agents = KL.State.getRoot().agents,
            })
        end
        return
    elseif command == Sync.CMD.REPORT_NOISE then
        if type(getTimestampMs) == "function" then
            local okT, nowMs = pcall(getTimestampMs)
            if okT and type(nowMs) == "number" then
                local lastMs = _noiseRateLimit[playerId]
                if lastMs ~= nil and (nowMs - lastMs) < Sync.NOISE_RATE_LIMIT_MS then
                    return
                end
                _noiseRateLimit[playerId] = nowMs
            end
        end
        local px, py = playerXY(playerObj)
        local x = tonumber(data.x) or px or 0
        local y = tonumber(data.y) or py or 0
        if not isPlayerWithinRange(playerObj, x, y, Sync.NOISE_REPORT_MAX_DIST) then
            KL.Log.warn("NET", "Rejected out-of-range REPORT_NOISE from " .. playerId)
            return
        end
        local src = tostring(data.source or "gunshot")
        if src == "sabotage_siren" or not ALLOWED_CLIENT_NOISE_SOURCES[src] then
            if src == "sabotage_siren" then
                KL.Log.warn("NET", "Rejected spoofed sabotage_siren REPORT_NOISE from " .. playerId)
                return
            end
            src = "world_sound"
        end
        local amt = KL.Util.clamp(data.amount or 22, 1, 60)
        local rad = KL.Util.clamp(tonumber(data.radius) or 140, 1, 180)
        if KL.HordeDirector then
            KL.HordeDirector.addHeat(x, y, amt, src, 1)
        end
        if KL.NPCBrain then
            KL.NPCBrain.onGunshotHeard(x, y, rad, playerId)
        end
        return
    elseif command == Sync.CMD.DEPLOY_BASE_NODE then
        if not baseGridFn("deployNode") then
            return
        end
        local nodeKey = Sync.resolveBaseNodeType(data.nodeType)
        if not nodeKey then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Deploy failed: unknown node type." })
            return
        end
        local tx, ty = tonumber(data.x), tonumber(data.y)
        local px, py = playerXY(playerObj)
        if tx and ty and px and py and KL.Util.dist2D(px, py, tx, ty) > Sync.BASE_DEPLOY_MAX_DIST then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Deploy failed: too far from the target spot." })
            return
        end
        local okCall, ok, res = pcall(KL.BaseGrid.deployNode, playerObj, nodeKey, tx, ty, tonumber(data.z))
        if okCall and ok then
            Sync.broadcastBaseGrid()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = true,
                nodeId = type(res) == "table" and res.id or nil,
                text = tostring(type(res) == "table" and res.label or nodeKey) .. " deployed"
                    .. ((type(res) == "table" and res.powered) and " and grid-linked." or " on standby (no sector power)."),
            })
        else
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Deploy failed: " .. describeBaseError(okCall and res or "internal_error"),
            })
        end
        return
    elseif command == Sync.CMD.TOGGLE_BASE_NODE then
        if not baseGridFn("toggleNode") then
            return
        end
        local node = baseGridFn("getNode") and KL.BaseGrid.getNode(data.nodeId) or nil
        if node and not canManageBaseNode(playerObj, playerId, node) then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "That node belongs to another survivor." })
            return
        end
        if node and not isPlayerWithinRange(playerObj, node.x, node.y, Sync.NODE_INTERACT_MAX_DIST) then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Toggle failed: too far from node." })
            return
        end
        local okCall, ok, res = pcall(KL.BaseGrid.toggleNode, playerObj, data.nodeId)
        if okCall and ok then
            Sync.broadcastBaseGrid()
            local text
            if type(res) == "string" then
                text = "Perimeter alarm mode: " .. (res == "DETERRENT_SIREN" and "deterrent siren." or "silent alert.")
            else
                local label = (node and type(node.label) == "string") and node.label or "Base node"
                text = label .. " switched " .. (res and "ON." or "OFF.")
            end
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = true, nodeId = data.nodeId, text = text })
        else
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Toggle failed: " .. describeBaseError(okCall and res or "internal_error"),
            })
        end
        return
    elseif command == Sync.CMD.REMOVE_BASE_NODE then
        if not baseGridFn("removeNode") then
            return
        end
        local node = baseGridFn("getNode") and KL.BaseGrid.getNode(data.nodeId) or nil
        if node and not canManageBaseNode(playerObj, playerId, node) then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "That node belongs to another survivor." })
            return
        end
        if node and not isPlayerWithinRange(playerObj, node.x, node.y, Sync.NODE_INTERACT_MAX_DIST) then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Remove failed: too far from node." })
            return
        end
        local okCall, ok, res = pcall(KL.BaseGrid.removeNode, playerObj, data.nodeId, true)
        if okCall and ok then
            if KL.WorldProps and type(KL.WorldProps.pruneBaseNodeProps) == "function" then
                pcall(KL.WorldProps.pruneBaseNodeProps)
            end
            Sync.broadcastBaseGrid()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = true,
                nodeId = data.nodeId,
                text = tostring(type(res) == "table" and res.label or "Base node") .. " dismantled and kit recovered.",
            })
        else
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Remove failed: " .. describeBaseError(okCall and res or "internal_error"),
            })
        end
        return
    elseif command == Sync.CMD.REQUEST_SUPPLY_DROP then
        if not baseGridFn("requestSupplyDrop") then
            return
        end
        local node = baseGridFn("getNode") and KL.BaseGrid.getNode(data.nodeId) or nil
        if node and not isPlayerWithinRange(playerObj, node.x, node.y, Sync.NODE_INTERACT_MAX_DIST) then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Supply drop unavailable: too far from beacon." })
            return
        end
        local okCall, ok, res = pcall(KL.BaseGrid.requestSupplyDrop, playerObj, data.nodeId)
        if okCall and ok and type(res) == "table" then
            Sync.broadcastWorldDelta()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = true,
                nodeId = data.nodeId,
                text = string.format("%s dropped a Tier %d %s kit (%d packages).",
                    tostring(res.enclaveName or "An allied enclave"), tonumber(res.compoundTier) or 0,
                    tostring(res.archetype or "supply"), type(res.rewards) == "table" and #res.rewards or 0),
            })
        else
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Supply drop unavailable: " .. describeBaseError(okCall and res or "internal_error"),
            })
        end
        return
    elseif command == Sync.CMD.RELOAD_TURRET then
        if not baseGridFn("reloadTurret") then
            return
        end
        local node = baseGridFn("getNode") and KL.BaseGrid.getNode(data.nodeId) or nil
        if node and not isPlayerWithinRange(playerObj, node.x, node.y, Sync.NODE_INTERACT_MAX_DIST) then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Reload blocked: too far from turret." })
            return
        end
        local opts = nil
        if data.free == true and KL.Util.isDebugAllowed(playerObj) then
            opts = { free = true }
        end
        local okCall, ok, res = pcall(KL.BaseGrid.reloadTurret, playerObj, data.nodeId, opts)
        if okCall and ok then
            Sync.broadcastBaseGrid()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = true,
                nodeId = data.nodeId,
                text = "Auto-Turret reloaded (" .. tostring(res) .. " rds ready).",
            })
        else
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Reload blocked: " .. describeBaseError(okCall and res or "internal_error"),
            })
        end
        return
    elseif command == Sync.CMD.USE_WATER_PURIFIER then
        if not baseGridFn("useWaterPurifier") then
            return
        end
        local node = baseGridFn("getNode") and KL.BaseGrid.getNode(data.nodeId) or nil
        if node and not isPlayerWithinRange(playerObj, node.x, node.y, Sync.NODE_INTERACT_MAX_DIST) then
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, { ok = false, text = "Purifier unavailable: too far from unit." })
            return
        end
        local okCall, ok, res = pcall(KL.BaseGrid.useWaterPurifier, playerObj, data.nodeId)
        if okCall and ok then
            Sync.broadcastBaseGrid()
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = true,
                nodeId = data.nodeId,
                text = "Drank purified water & sanitized containers (" .. tostring(res) .. " units left).",
            })
        else
            Sync.sendToClient(playerObj, Sync.CMD.SYNC_DIALOGUE, {
                ok = false,
                text = "Purifier unavailable: " .. describeBaseError(okCall and res or "internal_error"),
            })
        end
        return
    end

    -- All DEBUG_* commands require debug/admin permission
    if string.sub(tostring(command), 1, 6) == "DEBUG_" then
        handleDebugCommand(command, playerObj, playerId, data)
        return
    end
end

-------------------------------------------------------------------------------
-- Client Command Handler (applies authoritative server deltas)
-------------------------------------------------------------------------------
function Sync.handleServerCommand(moduleName, command, args)
    if moduleName ~= Sync.MODULE then
        return
    end
    local data = args or {}
    local root = KL.State.getRoot()

    if command == Sync.CMD.SYNC_FULL_STATE and type(data.snapshot) == "table" then
        KL.State.importSnapshot(data.snapshot)
        if type(data.factionMatrix) == "table" then
            KL.State.getRoot().factionMatrix = KL.Util.deepCopy(data.factionMatrix)
        end
        KL.Log.info("NET", "Applied full world state snapshot.")
    elseif command == Sync.CMD.SYNC_INFRASTRUCTURE and type(data.sectors) == "table" then
        root.infrastructure.sectors = data.sectors
    elseif command == Sync.CMD.SYNC_ENCLAVE_DELTA then
        if type(data.enclaves) == "table" then
            root.enclaves = data.enclaves
        end
        if type(data.agents) == "table" then
            root.agents = data.agents
        end
        if KL.State and type(KL.State.reconcileCounters) == "function" then
            KL.State.reconcileCounters(root)
        end
    elseif command == Sync.CMD.SYNC_HEATMAP and type(data.cells) == "table" then
        root.hordeHeatMap.cells = data.cells
        root.hordeHeatMap.vectors = data.vectors or {}
        if type(data.decoys) == "table" then root.hordeHeatMap.decoys = data.decoys end
        if type(data.baffles) == "table" then root.hordeHeatMap.baffles = data.baffles end
        if type(data.waves) == "table" then root.hordeHeatMap.waves = data.waves end
        if type(data.sectorBurnout) == "table" then root.hordeHeatMap.sectorBurnout = data.sectorBurnout end
        root.hordeHeatMap.lastDrift = data.lastDrift
        root.hordeHeatMap.totalPulses = data.totalPulses or root.hordeHeatMap.totalPulses
        if KL.State and type(KL.State.reconcileCounters) == "function" then
            KL.State.reconcileCounters(root)
        end
    elseif command == Sync.CMD.SYNC_RADIO_MILESTONES then
        if type(data.radioFeed) == "table" then root.radioFeed = data.radioFeed end
        if type(data.caravans) == "table" then root.caravans = data.caravans end
        if type(data.milestones) == "table" then root.milestones = data.milestones end
        if KL.State and type(KL.State.reconcileCounters) == "function" then
            KL.State.reconcileCounters(root)
        end
    elseif command == Sync.CMD.SYNC_WORLD_EXTRAS then
        if type(data.distressCalls) == "table" then root.distressCalls = data.distressCalls end
        if type(data.activeEscorts) == "table" then root.activeEscorts = data.activeEscorts end
        if type(data.raids) == "table" then root.raids = data.raids end
        if type(data.reinforcements) == "table" then root.reinforcements = data.reinforcements end
        if type(data.regionalEvent) == "table" then
            root.regionalEvent = data.regionalEvent
        elseif data.distressCalls ~= nil or data.raids ~= nil or data.regionalEvent == false then
            root.regionalEvent = nil
        end
        if type(data.baseNodes) == "table" then
            root.baseNodes = data.baseNodes
        end
        if type(data.compoundStats) == "table" then
            root.compoundStats = data.compoundStats
        end
        if type(data.extractionBridge) == "table" then
            root.extractionBridge = data.extractionBridge
        end
        if type(data.factionMatrix) == "table" then
            root.factionMatrix = data.factionMatrix
        end
        if KL.State and type(KL.State.reconcileCounters) == "function" then
            KL.State.reconcileCounters(root)
        end
        if data.baseNodes ~= nil and (not KL.State or KL.State._overrideRoot == nil) then
            refreshClientBaseLights()
        end
    elseif command == Sync.CMD.SYNC_DIALOGUE and type(data.text) == "string" then
        KL.Log.info("NPC", data.text)
        if not KL.State or KL.State._overrideRoot == nil then
            if data.agentId ~= nil then
                if KL.EnclaveWorld and type(KL.EnclaveWorld.sayOverhead) == "function" then
                    if data.ok == false then
                        pcall(KL.EnclaveWorld.sayOverhead, data.agentId, data.text, 1.0, 0.55, 0.45)
                    else
                        pcall(KL.EnclaveWorld.sayOverhead, data.agentId, data.text, 0.90, 0.96, 0.78)
                    end
                end
            else
                local p = (KL.Util and type(KL.Util.getLocalPlayer) == "function")
                    and KL.Util.getLocalPlayer() or nil
                if p and type(p.Say) == "function" then
                    pcall(function() p:Say(data.text) end)
                end
            end
        end
    end

    notifyListeners(command, data)
end

-------------------------------------------------------------------------------
-- Event Hook Registration (guarded for headless tests)
-------------------------------------------------------------------------------
if type(Events) == "table" then
    if Events.OnClientCommand and type(Events.OnClientCommand.Add) == "function" then
        Events.OnClientCommand.Add(function(moduleName, command, playerObj, args)
            if moduleName == Sync.MODULE and KL.Util.isAuthoritative() then
                Sync.handleClientCommand(moduleName, command, playerObj, args)
            end
        end)
    end
    if Events.OnServerCommand and type(Events.OnServerCommand.Add) == "function" then
        Events.OnServerCommand.Add(function(moduleName, command, args)
            if moduleName == Sync.MODULE then
                Sync.handleServerCommand(moduleName, command, args)
            end
        end)
    end
end

return Sync
