-- KL_Raids.lua
-- Hostile enclave raids, allied reinforcement call-ins, diplomatic truces,
-- and the Knox Regional Alliance endgame state for Knox Legacy.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.Raids = KnoxLegacy.Raids or {}

local KL = KnoxLegacy
local Raids = KL.Raids

Raids.APPROACH_HOURS = 1.0
Raids.ASSAULT_HOURS = 2.0
Raids.REINFORCE_COOLDOWN_HOURS = 12.0
Raids.REINFORCE_DURATION_HOURS = 2.0
Raids.RAID_CLEAR_KILLS = 6
Raids.ALLIANCE_SECTORS = 4
Raids.ALLIANCE_ENCLAVES = 3

Raids.AUTO_RAID_COOLDOWN_HOURS = 24.0
Raids.AUTO_RAID_CHANCE = 0.08
Raids.AUTO_RAID_PLAYER_DIST = 450.0
Raids.RAID_ASSAULT_HEAT = 30.0
Raids.TRUCE_COST = 2
Raids.TRUCE_ITEMS = {
    "Base.TinnedBeans",
    "Base.ScrapMetal",
    "Base.ElectronicsScrap",
}

local function ensureStore(root)
    local r = root or (KL.State and KL.State.getRoot()) or {}
    if type(r.raids) ~= "table" then
        r.raids = {}
    end
    r.nextRaidNum = tonumber(r.nextRaidNum) or 1
    if type(r.reinforcements) ~= "table" then
        r.reinforcements = {}
    end
    r.nextReinforceNum = tonumber(r.nextReinforceNum) or 1
    if r.lastReinforceHour == nil then
        r.lastReinforceHour = -Raids.REINFORCE_COOLDOWN_HOURS
    else
        r.lastReinforceHour = tonumber(r.lastReinforceHour) or -Raids.REINFORCE_COOLDOWN_HOURS
    end
    r.lastRaidHour = tonumber(r.lastRaidHour) or 0
    if type(r.milestones) ~= "table" then
        r.milestones = {}
    end
    return r
end

local function getTactics()
    return KL.AITactics
end

local function getActorCoords(actor)
    if not actor or type(actor.getX) ~= "function" or type(actor.getY) ~= "function" then
        return nil, nil
    end
    local okX, ax = pcall(function() return actor:getX() end)
    local okY, ay = pcall(function() return actor:getY() end)
    if okX and okY and type(ax) == "number" and type(ay) == "number" then
        return ax, ay
    end
    return nil, nil
end

local function notifyThreatenedEnclaves(raid, isAssaulting)
    local T = getTactics()
    if not raid or not T or type(T.reportCampThreat) ~= "function" then
        return 0
    end
    if not KL.NPCBrain or type(KL.NPCBrain.getEnclaves) ~= "function" then
        return 0
    end
    local enclaves = KL.NPCBrain.getEnclaves()
    if type(enclaves) ~= "table" then
        return 0
    end
    local rx = tonumber(raid.x) or 0
    local ry = tonumber(raid.y) or 0
    local threatCount = math.max(1, tonumber(raid.squadSize) or 3)
    local notifyRange = isAssaulting and 110.0 or 85.0
    local notified = 0
    local ids = KL.Util.sortedKeys(enclaves)
    for i = 1, #ids do
        local enc = enclaves[ids[i]]
        if enc and enc.id ~= raid.attackerId then
            local dist = KL.Util.dist2D(tonumber(enc.x) or 0, tonumber(enc.y) or 0, rx, ry)
            if raid.targetEnclaveId == enc.id or dist <= notifyRange then
                pcall(T.reportCampThreat, enc.id, rx, ry, threatCount, true)
                notified = notified + 1
            end
        end
    end
    return notified
end

function Raids.onDefenderCasualty(enclaveId, fallenAgentId, tx, ty)
    local T = getTactics()
    if not enclaveId or not T or type(T.reportSquadCasualty) ~= "function" then
        return false
    end
    local ok = pcall(T.reportSquadCasualty, enclaveId, fallenAgentId, tx, ty)
    return ok and true or false
end

function Raids.computeWaveWaypoints(raid, targetX, targetY, count, walkCheckFn)
    local tx = tonumber(targetX) or (raid and tonumber(raid.x)) or 0
    local ty = tonumber(targetY) or (raid and tonumber(raid.y)) or 0
    local n = math.max(1, math.floor(tonumber(count) or (raid and tonumber(raid.squadSize)) or 3))
    local ox = (raid and tonumber(raid.originX)) or (raid and tonumber(raid.x)) or (tx + 12)
    local oy = (raid and tonumber(raid.originY)) or (raid and tonumber(raid.y)) or ty
    local approachAngle = (KL.Util and type(KL.Util.atan2) == "function")
        and KL.Util.atan2(oy - ty, ox - tx)
        or (type(math.atan2) == "function" and math.atan2(oy - ty, ox - tx) or 0)
    local radius = 9.0
    local T = getTactics()
    local waypoints = {}

    for slot = 1, n do
        local wx, wy = nil, nil
        if T and type(T.computePerimeterArcPoint) == "function" then
            local ok, px, py = pcall(T.computePerimeterArcPoint, tx, ty, slot, n, radius, approachAngle)
            if ok and type(px) == "number" and type(py) == "number" then
                wx, wy = px, py
            end
        end
        if not wx or not wy then
            local spread = (n > 1) and (((slot - 1) / (n - 1)) - 0.5) * 1.4 or 0
            local a = approachAngle + spread
            wx = tx + math.cos(a) * radius
            wy = ty + math.sin(a) * radius
        end
        if type(walkCheckFn) == "function" then
            local okW, walkable = pcall(walkCheckFn, wx, wy)
            if okW and walkable == false and T and type(T.computeFlankPoint) == "function" then
                local okF, fx, fy = pcall(T.computeFlankPoint, ox, oy, tx, ty, slot, 6.5, walkCheckFn)
                if okF and type(fx) == "number" and type(fy) == "number" then
                    wx, wy = fx, fy
                end
            end
        end
        waypoints[slot] = { x = KL.Util.round(wx, 1), y = KL.Util.round(wy, 1) }
    end
    return waypoints
end

function Raids.getRaiderApproachPoint(raid, slotIndex, totalSlots, attackerX, attackerY, targetX, targetY, walkCheckFn)
    local tx = tonumber(targetX) or (raid and tonumber(raid.x)) or 0
    local ty = tonumber(targetY) or (raid and tonumber(raid.y)) or 0
    local slot = math.max(1, math.floor(tonumber(slotIndex) or 1))
    local total = math.max(1, math.floor(tonumber(totalSlots) or (raid and tonumber(raid.squadSize)) or 3))
    local ax = tonumber(attackerX)
    local ay = tonumber(attackerY)
    local T = getTactics()

    if ax and ay and T and type(T.computeFlankPoint) == "function" then
        local d = KL.Util.dist2D(ax, ay, tx, ty)
        if d <= 24.0 then
            local desired = (d > 10.0) and 7.5 or 5.5
            local okF, fx, fy = pcall(T.computeFlankPoint, ax, ay, tx, ty, slot, desired, walkCheckFn)
            if okF and type(fx) == "number" and type(fy) == "number" then
                return fx, fy
            end
        end
    end

    if T and type(T.computePerimeterArcPoint) == "function" then
        local ox = ax or (raid and tonumber(raid.originX)) or (tx + 12)
        local oy = ay or (raid and tonumber(raid.originY)) or ty
        local threatAngle = (KL.Util and type(KL.Util.atan2) == "function")
            and KL.Util.atan2(oy - ty, ox - tx)
            or (type(math.atan2) == "function" and math.atan2(oy - ty, ox - tx) or 0)
        local okA, px, py = pcall(T.computePerimeterArcPoint, tx, ty, slot, total, 8.5, threatAngle)
        if okA and type(px) == "number" and type(py) == "number" then
            if type(walkCheckFn) ~= "function" then
                return px, py
            end
            local okW, walkable = pcall(walkCheckFn, px, py)
            if okW and walkable ~= false then
                return px, py
            end
        end
    end

    local spread = (total > 1) and (((slot - 1) / (total - 1)) - 0.5) * 1.4 or 0
    local angle = ((KL.Util and type(KL.Util.atan2) == "function")
        and KL.Util.atan2((ay or ty) - ty, (ax or (tx + 1)) - tx)
        or (type(math.atan2) == "function" and math.atan2((ay or ty) - ty, (ax or (tx + 1)) - tx) or 0)) + spread
    return tx + math.cos(angle) * 6.0, ty + math.sin(angle) * 6.0
end

local function broadcastRadio(category, message, sectorId, coords)
    if KL.Radio and type(KL.Radio.broadcast) == "function" then
        pcall(KL.Radio.broadcast, category, message, sectorId, coords)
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

local function resolveEnclave(encOrId)
    if type(encOrId) == "table" then
        return encOrId
    end
    if type(encOrId) == "string" and encOrId ~= "" then
        if KL.NPCBrain and type(KL.NPCBrain.getEnclave) == "function" then
            return KL.NPCBrain.getEnclave(encOrId)
        end
        local root = ensureStore()
        if type(root.enclaves) == "table" then
            return root.enclaves[encOrId]
        end
    end
    return nil
end

local function areSectorsRelated(secA, secB)
    if not secA or not secB then
        return false
    end
    if secA == secB then
        return true
    end
    local adj = KL.Infrastructure and KL.Infrastructure.SECTOR_ADJACENCY or nil
    if type(adj) ~= "table" then
        return false
    end
    local nA = adj[secA]
    if type(nA) == "table" then
        for i = 1, #nA do
            if nA[i] == secB then
                return true
            end
        end
    end
    local nB = adj[secB]
    if type(nB) == "table" then
        for i = 1, #nB do
            if nB[i] == secA then
                return true
            end
        end
    end
    return false
end

local function getSectorCenter(sectorId)
    if not sectorId or not KL.Infrastructure or type(KL.Infrastructure.getSector) ~= "function" then
        return nil, nil
    end
    local sec = KL.Infrastructure.getSector(sectorId)
    if not sec then
        return nil, nil
    end
    if sec.centerX and sec.centerY then
        return tonumber(sec.centerX), tonumber(sec.centerY)
    end
    if sec.bounds then
        local b = sec.bounds
        local cx = ((tonumber(b.x1) or 0) + (tonumber(b.x2) or 0)) * 0.5
        local cy = ((tonumber(b.y1) or 0) + (tonumber(b.y2) or 0)) * 0.5
        return cx, cy
    end
    if sec.power and sec.power.x and sec.power.y then
        return tonumber(sec.power.x), tonumber(sec.power.y)
    end
    return nil, nil
end

local function countItemType(inv, itemType)
    if not inv then
        return 0
    end
    if type(inv.getCountTypeRecurse) == "function" then
        local ok, c = pcall(function() return inv:getCountTypeRecurse(itemType) end)
        if ok and type(c) == "number" then
            return c
        end
    elseif type(inv.getItemCount) == "function" then
        local ok, c = pcall(function() return inv:getItemCount(itemType) end)
        if ok and type(c) == "number" then
            return c
        end
    end
    return 0
end

local function removeOneItemType(inv, itemType)
    if not inv then
        return false
    end
    if type(inv.getFirstTypeRecurse) == "function" then
        local ok, item = pcall(function() return inv:getFirstTypeRecurse(itemType) end)
        if ok and item then
            local okCont, cont = pcall(function() return item:getContainer() end)
            if okCont and cont and type(cont.Remove) == "function" then
                local okRem = pcall(function() cont:Remove(item) end)
                if okRem then
                    return true
                end
            end
        end
    end
    if type(inv.RemoveOneOf) == "function" then
        local okRem = pcall(function() inv:RemoveOneOf(itemType) end)
        if okRem then
            return true
        end
    end
    return false
end

-------------------------------------------------------------------------------
-- Hostile Enclave Raids
-------------------------------------------------------------------------------
function Raids.launchRaid(attackerEnc, targetType, targetCoords, sectorId)
    local enc = resolveEnclave(attackerEnc)
    if not enc then
        return nil, "invalid_attacker"
    end

    local root = ensureStore()
    local num = root.nextRaidNum
    root.nextRaidNum = num + 1
    local rid = "KL_Raid_" .. tostring(num)

    local tx, ty = nil, nil
    if type(targetCoords) == "table" then
        tx = tonumber(targetCoords.x)
        ty = tonumber(targetCoords.y)
    end
    if (not tx or not ty) and sectorId then
        tx, ty = getSectorCenter(sectorId)
    end
    if not tx or not ty then
        tx = tonumber(enc.x) or 0
        ty = tonumber(enc.y) or 0
    end

    local sid = sectorId or KL.Util.getSectorForCoords(tx, ty) or enc.sectorId
    local nowHour = KL.Util.getGameHours()

    local raid = {
        id = rid,
        attackerId = enc.id,
        attackerName = enc.name or "Hostile Enclave",
        targetType = tostring(targetType or "PLAYER"),
        sectorId = sid,
        originX = KL.Util.round(tonumber(enc.x) or tx, 1),
        originY = KL.Util.round(tonumber(enc.y) or ty, 1),
        x = KL.Util.round(tx, 1),
        y = KL.Util.round(ty, 1),
        phase = "APPROACHING",
        remainingHours = Raids.APPROACH_HOURS,
        kills = 0,
        requiredKills = Raids.RAID_CLEAR_KILLS,
        squadSize = 3,
        totalSpawned = 0,
        spawned = false,
        startedHour = nowHour,
    }
    raid.approachWaypoints = Raids.computeWaveWaypoints(raid, raid.x, raid.y, raid.squadSize)

    root.raids[rid] = raid
    root.lastRaidHour = nowHour
    notifyThreatenedEnclaves(raid, false)

    local label = sid and tostring(sid) or string.format("%d,%d", math.floor(raid.x), math.floor(raid.y))
    broadcastRadio("RAID", string.format(
        "WARNING: Hostile party from %s spotted approaching %s (ETA %.1fh).",
        raid.attackerName, label, raid.remainingHours
    ), raid.sectorId, { x = raid.x, y = raid.y })

    KL.Log.info("RAID", string.format("Raid %s launched by %s toward %s (%d,%d)",
        rid, raid.attackerName, tostring(raid.targetType), math.floor(raid.x), math.floor(raid.y)))
    KL.State.transmit()
    return raid
end

function Raids.getActiveRaids()
    local root = ensureStore()
    local keys = KL.Util.sortedKeys(root.raids)
    local out = {}
    for i = 1, #keys do
        local raid = root.raids[keys[i]]
        if raid and (raid.phase == "APPROACHING" or raid.phase == "ASSAULTING") then
            out[#out + 1] = raid
        end
    end
    return out
end

function Raids.getActiveReinforcements()
    local root = ensureStore()
    local keys = KL.Util.sortedKeys(root.reinforcements)
    local out = {}
    for i = 1, #keys do
        local squad = root.reinforcements[keys[i]]
        if squad and (tonumber(squad.remainingHours) or 0) > 0 and squad.status ~= "EXPIRED" then
            out[#out + 1] = squad
        end
    end
    return out
end

local function findAutoRaidCandidate(players)
    if not KL.NPCBrain or type(KL.NPCBrain.getEnclaves) ~= "function" then
        return nil, nil, nil, nil
    end
    local enclaves = KL.NPCBrain.getEnclaves()
    local encIds = KL.Util.sortedKeys(enclaves)

    for i = 1, #encIds do
        local enc = enclaves[encIds[i]]
        if enc then
            -- Prefer raiding a nearby player if hostile to them
            if type(players) == "table" then
                for p = 1, #players do
                    local playerObj = players[p]
                    local pid = KL.Util.getPlayerId(playerObj)
                    local tier = KL.NPCBrain.getRelationTier(enc, pid)
                    if tier == "HOSTILE" then
                        local px, py = getPlayerCoords(playerObj)
                        if px and py then
                            local dist = KL.Util.dist2D(enc.x or 0, enc.y or 0, px, py)
                            if dist <= Raids.AUTO_RAID_PLAYER_DIST then
                                local pSec = KL.Util.getSectorForCoords(px, py)
                                return enc, "PLAYER", { x = px, y = py }, pSec
                            end
                        end
                    end
                end
            end

            -- Otherwise check online powered sectors nearby
            if KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function" then
                local tier = KL.NPCBrain.getRelationTier(enc, "local_player")
                if tier == "HOSTILE" then
                    local sectors = KL.Infrastructure.getSectors()
                    local secIds = KL.Util.sortedKeys(sectors)
                    for s = 1, #secIds do
                        local sid = secIds[s]
                        if KL.Infrastructure.isPowerOnline(sid) and areSectorsRelated(enc.sectorId, sid) then
                            local cx, cy = getSectorCenter(sid)
                            if cx and cy then
                                return enc, "SECTOR", { x = cx, y = cy }, sid
                            end
                        end
                    end
                end
            end
        end
    end

    return nil, nil, nil, nil
end

function Raids.tickRaids(deltaHours, players)
    local root = ensureStore()
    local dt = math.max(0, tonumber(deltaHours) or 0)
    if dt <= 0 then
        return 0
    end

    local nowHour = KL.Util.getGameHours()
    local transitions = 0
    local activeCount = 0
    local dirty = false

    local raidKeys = KL.Util.sortedKeys(root.raids)
    for i = 1, #raidKeys do
        local rid = raidKeys[i]
        local raid = root.raids[rid]
        if raid then
            if raid.phase == "APPROACHING" then
                raid.remainingHours = KL.Util.round((tonumber(raid.remainingHours) or 0) - dt, 3)
                if raid.remainingHours <= 0 then
                    raid.phase = "ASSAULTING"
                    raid.remainingHours = Raids.ASSAULT_HOURS
                    raid.assaultStartedHour = nowHour
                    raid.approachWaypoints = Raids.computeWaveWaypoints(raid, raid.x, raid.y, raid.squadSize)
                    transitions = transitions + 1
                    dirty = true
                    activeCount = activeCount + 1
                    notifyThreatenedEnclaves(raid, true)

                    if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                        pcall(KL.HordeDirector.addHeat, raid.x, raid.y, Raids.RAID_ASSAULT_HEAT, "raid_assault", 1)
                    end
                    broadcastRadio("RAID", string.format(
                        "ALERT: %s raiders are now ASSAULTING %s! Eliminate %d to repel.",
                        raid.attackerName,
                        raid.sectorId and tostring(raid.sectorId) or raid.targetType,
                        raid.requiredKills or Raids.RAID_CLEAR_KILLS
                    ), raid.sectorId, { x = raid.x, y = raid.y })
                    KL.Log.info("RAID", string.format("Raid %s entered ASSAULTING phase.", rid))
                else
                    activeCount = activeCount + 1
                end
            elseif raid.phase == "ASSAULTING" then
                raid.remainingHours = KL.Util.round((tonumber(raid.remainingHours) or 0) - dt, 3)
                if raid.remainingHours <= 0 then
                    raid.remainingHours = 0
                    raid.phase = "CONCLUDED"
                    raid.concludedHour = nowHour
                    root.raids[rid] = nil
                    transitions = transitions + 1
                    dirty = true

                    broadcastRadio("RAID", string.format(
                        "UPDATE: %s raid force pulled back from %s.",
                        raid.attackerName,
                        raid.sectorId and tostring(raid.sectorId) or raid.targetType
                    ), raid.sectorId, { x = raid.x, y = raid.y })
                    KL.Log.info("RAID", string.format("Raid %s concluded (timer expired).", rid))
                else
                    activeCount = activeCount + 1
                    notifyThreatenedEnclaves(raid, true)
                end
            else
                root.raids[rid] = nil
                dirty = true
            end
        end
    end

    -- Periodic raid launch when no raids are active
    if activeCount == 0 and (nowHour - (root.lastRaidHour or 0)) >= Raids.AUTO_RAID_COOLDOWN_HOURS then
        if KL.Util.randFloat(0, 1) <= Raids.AUTO_RAID_CHANCE then
            local enc, targetType, coords, sid = findAutoRaidCandidate(players)
            if enc then
                Raids.launchRaid(enc, targetType, coords, sid)
                transitions = transitions + 1
            end
        end
    end

    -- Tick allied reinforcement squads
    local refKeys = KL.Util.sortedKeys(root.reinforcements)
    for i = 1, #refKeys do
        local sid = refKeys[i]
        local squad = root.reinforcements[sid]
        if squad then
            squad.remainingHours = KL.Util.round((tonumber(squad.remainingHours) or 0) - dt, 3)
            if squad.remainingHours <= 0 then
                squad.remainingHours = 0
                squad.status = "EXPIRED"
                squad.expiredHour = nowHour
                root.reinforcements[sid] = nil
                transitions = transitions + 1
                dirty = true

                broadcastRadio("REINFORCE", string.format(
                    "Allied patrol from %s completed sweep and is standing down.",
                    squad.enclaveName or "Knox Alliance"
                ), nil, { x = squad.x, y = squad.y })
                KL.Log.info("RAID", string.format("Reinforcement squad %s expired.", sid))
            end
        end
    end

    if dirty then
        KL.State.transmit()
    end
    return transitions
end

local function isZombieActor(actor)
    if not actor then
        return false
    end
    if type(instanceof) == "function" then
        local ok, res = pcall(instanceof, actor, "IsoZombie")
        if ok and res == true then
            return true
        end
    end
    if type(actor.isZombie) == "function" then
        local ok, res = pcall(function() return actor:isZombie() end)
        if ok and res == true then
            return true
        end
    end
    if type(actor.getObjectName) == "function" then
        local ok, nm = pcall(function() return actor:getObjectName() end)
        if ok and nm == "Zombie" then
            return true
        end
    end
    return false
end

function Raids.onRaiderKilled(zombie)
    if not zombie or type(zombie.getModData) ~= "function" then
        return false
    end
    local okMd, md = pcall(function() return zombie:getModData() end)
    if not okMd or type(md) ~= "table" then
        return false
    end
    if not md.KL_RaidId then
        if md.KL_IsLivingModel == true and md.KL_EnclaveId and md.KL_AgentId
            and not md.KL_IsRaider and not isZombieActor(zombie) and not md.KL_CasualtyReported then
            md.KL_CasualtyReported = true
            local dx, dy = getActorCoords(zombie)
            Raids.onDefenderCasualty(md.KL_EnclaveId, md.KL_AgentId, dx, dy)
        end
        return false
    end
    if md.KL_KillCounted == true then
        return false
    end
    if md.KL_IsLivingModel == true and isZombieActor(zombie) then
        md.KL_RaidId = nil
        md.KL_IsRaider = nil
        md.KL_IsLivingModel = nil
        md.KL_KillCounted = true
        return false
    end

    local root = ensureStore()
    local raid = root.raids[md.KL_RaidId]
    if not raid or (raid.phase ~= "APPROACHING" and raid.phase ~= "ASSAULTING") then
        return false
    end

    md.KL_KillCounted = true
    raid.kills = (tonumber(raid.kills) or 0) + 1

    if raid.kills >= (tonumber(raid.requiredKills) or Raids.RAID_CLEAR_KILLS) then
        raid.phase = "REPELLED"
        raid.remainingHours = 0
        raid.repelledHour = KL.Util.getGameHours()
        root.raids[raid.id] = nil

        if KL.Milestones and type(KL.Milestones.increment) == "function" then
            KL.Milestones.increment("raidsRepelled", 1)
        end
        broadcastRadio("RAID", string.format(
            "VICTORY: %s raid force repelled (%d eliminated)!",
            raid.attackerName, raid.kills
        ), raid.sectorId, { x = raid.x, y = raid.y })
        KL.Log.info("RAID", string.format("Raid %s repelled (%d kills).", raid.id, raid.kills))
        KL.State.transmit()
    end
    return true
end

-------------------------------------------------------------------------------
-- Allied Reinforcements & Diplomatic Truces
-------------------------------------------------------------------------------
local function findAlliedEnclave(playerId, px, py)
    if not KL.NPCBrain or type(KL.NPCBrain.getEnclaves) ~= "function" then
        return nil
    end
    local enclaves = KL.NPCBrain.getEnclaves()
    local keys = KL.Util.sortedKeys(enclaves)
    local bestEnc = nil
    local bestDist = math.huge

    for i = 1, #keys do
        local enc = enclaves[keys[i]]
        if enc and KL.NPCBrain.getRelationTier(enc, playerId) == "ALLIED" then
            if px and py then
                local d = KL.Util.dist2D(px, py, enc.x or 0, enc.y or 0)
                if d < bestDist then
                    bestDist = d
                    bestEnc = enc
                end
            else
                return enc
            end
        end
    end
    return bestEnc
end

function Raids.callReinforcements(playerObj, bypassCooldown)
    local root = ensureStore()
    local playerId = KL.Util.getPlayerId(playerObj)
    local px, py = getPlayerCoords(playerObj)
    local alliedEnc = findAlliedEnclave(playerId, px, py)

    if not alliedEnc and not bypassCooldown then
        return false, "no_allied_enclave"
    end

    local nowHour = KL.Util.getGameHours()
    local lastHour = tonumber(root.lastReinforceHour)
    if not bypassCooldown and lastHour ~= nil then
        local elapsed = nowHour - lastHour
        if elapsed < Raids.REINFORCE_COOLDOWN_HOURS then
            return false, string.format("cooldown:%.1fh", Raids.REINFORCE_COOLDOWN_HOURS - elapsed)
        end
    end

    local sx = px or (alliedEnc and tonumber(alliedEnc.x)) or 10600
    local sy = py or (alliedEnc and tonumber(alliedEnc.y)) or 9300

    local num = root.nextReinforceNum
    root.nextReinforceNum = num + 1
    local sid = "KL_Reinforce_" .. tostring(num)

    local squad = {
        id = sid,
        enclaveId = alliedEnc and alliedEnc.id or nil,
        enclaveName = alliedEnc and alliedEnc.name or "Knox Alliance Patrol",
        ownerPlayerId = playerId,
        x = KL.Util.round(sx, 1),
        y = KL.Util.round(sy, 1),
        size = 3,
        remainingHours = Raids.REINFORCE_DURATION_HOURS,
        startedHour = nowHour,
        status = "ACTIVE",
        spawned = false,
    }

    root.reinforcements[sid] = squad
    root.lastReinforceHour = nowHour

    local secId = KL.Util.getSectorForCoords(sx, sy)
    broadcastRadio("REINFORCE", string.format(
        "%s dispatched a 3-person support squad to (%d,%d) for %.1fh.",
        squad.enclaveName, math.floor(sx), math.floor(sy), squad.remainingHours
    ), secId, { x = sx, y = sy })

    KL.Log.info("RAID", string.format("Reinforcement squad %s deployed by %s", sid, squad.enclaveName))
    KL.State.transmit()
    return true, squad
end

function Raids.brokerTruce(enclaveId, playerObj, bypassItems)
    local enc = resolveEnclave(enclaveId)
    if not enc then
        return false, "unknown_enclave"
    end
    if not KL.NPCBrain or type(KL.NPCBrain.getRelationTier) ~= "function" then
        return false, "npc_brain_unavailable"
    end

    local playerId = KL.Util.getPlayerId(playerObj)
    local tier = KL.NPCBrain.getRelationTier(enc, playerId)
    if tier ~= "HOSTILE" and tier ~= "WARY" then
        return false, "tier_not_eligible"
    end

    if not bypassItems and playerObj and type(playerObj.getInventory) == "function" then
        local okInv, inv = pcall(function() return playerObj:getInventory() end)
        if okInv and inv then
            local totalHave = 0
            local counts = {}
            for i = 1, #Raids.TRUCE_ITEMS do
                local ft = Raids.TRUCE_ITEMS[i]
                local c = countItemType(inv, ft)
                counts[ft] = c
                totalHave = totalHave + c
            end
            if totalHave < Raids.TRUCE_COST then
                return false, "missing_truce_items"
            end
            local remaining = Raids.TRUCE_COST
            for i = 1, #Raids.TRUCE_ITEMS do
                local ft = Raids.TRUCE_ITEMS[i]
                local have = counts[ft] or 0
                while remaining > 0 and have > 0 do
                    if removeOneItemType(inv, ft) then
                        remaining = remaining - 1
                        have = have - 1
                    else
                        break
                    end
                end
                if remaining <= 0 then
                    break
                end
            end
        end
    end

    KL.NPCBrain.setRelationshipTier(enc.id, playerId, "NEUTRAL")
    broadcastRadio("DIPLOMACY", string.format(
        "Ceasefire agreement brokered with %s. Relations shifted to NEUTRAL.",
        enc.name or enc.id
    ), enc.sectorId, { x = enc.x, y = enc.y })

    KL.Log.info("RAID", string.format("Truce brokered with %s (%s -> NEUTRAL)", tostring(enc.name), tostring(tier)))
    KL.State.transmit()
    return true, "NEUTRAL"
end

-------------------------------------------------------------------------------
-- Knox Regional Alliance Victory State
-------------------------------------------------------------------------------
function Raids.checkAllianceStatus(playerId)
    local root = ensureStore()
    local pid = playerId or "local_player"

    local online = 0
    if KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function"
        and type(KL.Infrastructure.isPowerOnline) == "function" then
        local sectors = KL.Infrastructure.getSectors()
        for sid in pairs(sectors) do
            if KL.Infrastructure.isPowerOnline(sid) then
                online = online + 1
            end
        end
    end

    local allied = 0
    if KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function"
        and type(KL.NPCBrain.getRelationTier) == "function" then
        local enclaves = KL.NPCBrain.getEnclaves()
        for _, enc in pairs(enclaves) do
            if KL.NPCBrain.getRelationTier(enc, pid) == "ALLIED" then
                allied = allied + 1
            end
        end
    end

    local qualifies = (online >= Raids.ALLIANCE_SECTORS and allied >= Raids.ALLIANCE_ENCLAVES)
    if qualifies then
        if root.milestones.allianceFormed ~= true then
            root.milestones.allianceFormed = true
            root.milestones.allianceFormedHour = KL.Util.getGameHours()
            if KL.Milestones and type(KL.Milestones.evaluateBadges) == "function" then
                KL.Milestones.evaluateBadges()
            end
            broadcastRadio("ALLIANCE", string.format(
                "HISTORIC BROADCAST: Knox Regional Alliance FORMED! %d power sectors online and %d enclaves united.",
                online, allied
            ), nil, nil)
            KL.Log.info("LEGACY", string.format("Knox Regional Alliance formed (%d online, %d allied).", online, allied))
            KL.State.transmit()
        end
        return true, { online = online, allied = allied, formed = true }
    end

    return false, {
        online = online,
        allied = allied,
        formed = (root.milestones.allianceFormed == true),
    }
end

return Raids
