-- KL_NPC_Brain.lua
-- Autonomous enclave & survivor NPC simulation driven by a hybrid Utility AI
-- scorer and Behavior Tree runner, with memory/grudge tracking, staggered
-- batch ticking, and optional external inference hooks.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.NPCBrain = KnoxLegacy.NPCBrain or {}

pcall(require, "KL_Factions")

local KL = KnoxLegacy
local Brain = KL.NPCBrain

Brain.AFFINITY_MIN = 0
Brain.AFFINITY_MAX = 100
Brain.RECRUIT_AFFINITY_THRESHOLD = 60
Brain.COMPANION_MODES = { FOLLOW = "FOLLOW", WAIT = "WAIT" }
Brain.COMPANION_STANCES = { AGGRESSIVE = "AGGRESSIVE", PASSIVE = "PASSIVE" }

local _comp = {}

_comp.ARCHETYPE_AFFINITY = {
    TECHNOCRAT = 20,
    SCAVENGER = 25,
    HOARDER = 10,
}

function _comp.getLocalPlayerId()
    if KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        local okP, lp = pcall(KL.Util.getLocalPlayer)
        if okP and lp ~= nil and type(KL.Util.getPlayerId) == "function" then
            return KL.Util.getPlayerId(lp)
        end
    end
    return "local_player"
end

function _comp.resolvePlayerId(playerObjOrId)
    if type(playerObjOrId) == "string" and playerObjOrId ~= "" then
        return playerObjOrId
    end
    if playerObjOrId ~= nil and KL.Util and type(KL.Util.getPlayerId) == "function" then
        return KL.Util.getPlayerId(playerObjOrId)
    end
    return "local_player"
end

function _comp.resolveAgent(agentOrId)
    if type(agentOrId) == "table" then
        return agentOrId
    end
    if type(agentOrId) == "string" and agentOrId ~= "" then
        return Brain.getAgent(agentOrId)
    end
    return nil
end

function _comp.defaultAffinityForArchetype(archetype)
    local key = string.upper(tostring(archetype or ""))
    return _comp.ARCHETYPE_AFFINITY[key] or 20
end

function _comp.resolveAgentFaction(agent, enclave)
    if KL.Factions and type(KL.Factions.getFactionForAgent) == "function" then
        local okF, fac = pcall(KL.Factions.getFactionForAgent, agent, enclave)
        if okF and type(fac) == "string" and fac ~= "" then
            return string.upper(fac)
        end
    end
    if agent and agent.isRaider == true then
        return "RAIDER"
    end
    if agent and type(agent.faction) == "string" and agent.faction ~= "" then
        return string.upper(agent.faction)
    end
    if enclave and type(enclave.faction) == "string" and enclave.faction ~= "" then
        return string.upper(enclave.faction)
    end
    if enclave and type(enclave.archetype) == "string" and enclave.archetype ~= "" then
        return string.upper(enclave.archetype)
    end
    return "SCAVENGER"
end

function _comp.resolveEnclaveFaction(enclave)
    if not enclave then
        return "SCAVENGER"
    end
    if type(enclave.faction) == "string" and enclave.faction ~= "" then
        return string.upper(enclave.faction)
    end
    if type(enclave.archetype) == "string" and enclave.archetype ~= "" then
        return string.upper(enclave.archetype)
    end
    return "SCAVENGER"
end

function _comp.getPlayerInventory(playerObj)
    if not playerObj or type(playerObj.getInventory) ~= "function" then
        return nil
    end
    local okInv, inv = pcall(function() return playerObj:getInventory() end)
    if okInv and inv ~= nil then
        return inv
    end
    return nil
end

function _comp.consumeOneItem(playerObj, itemList)
    local inv = _comp.getPlayerInventory(playerObj)
    if not inv then
        return true, nil
    end
    for i = 1, #itemList do
        local ft = itemList[i]
        if type(inv.getFirstTypeRecurse) == "function" then
            local okIt, item = pcall(function() return inv:getFirstTypeRecurse(ft) end)
            if okIt and item and type(item.getContainer) == "function" then
                local okC, cont = pcall(function() return item:getContainer() end)
                if okC and cont and type(cont.Remove) == "function" then
                    local okR = pcall(function() cont:Remove(item) end)
                    if okR then
                        if KL.Util and type(KL.Util.syncRemoveItem) == "function" then
                            KL.Util.syncRemoveItem(cont, item)
                        end
                        return true, ft
                    end
                end
            end
        end
    end
    return false, nil
end

function _comp.giveItemToPlayer(playerObj, fullType)
    local inv = _comp.getPlayerInventory(playerObj)
    if not inv or type(inv.AddItem) ~= "function" then
        return false
    end
    local okAdd, item = pcall(function() return inv:AddItem(fullType) end)
    if okAdd and item and KL.Util and type(KL.Util.syncAddItem) == "function" then
        KL.Util.syncAddItem(inv, item)
    end
    return okAdd == true
end

function _comp.getLiveAgentCoords(agent)
    local wx = tonumber(agent and agent.x) or 0
    local wy = tonumber(agent and agent.y) or 0
    if agent and agent.id and KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function" then
        local okA, actor = pcall(KL.EnclaveWorld.getActor, agent.id)
        if okA and actor and type(actor.getX) == "function" and type(actor.getY) == "function" then
            local okX, ax = pcall(function() return actor:getX() end)
            local okY, ay = pcall(function() return actor:getY() end)
            if okX and okY and type(ax) == "number" and type(ay) == "number" then
                wx, wy = ax, ay
            end
        end
    end
    return wx, wy
end

_comp.AMMO_ITEM_TYPES = {
    "Base.Bullets9mm",
    "Base.ShotgunShells",
    "Base.308Bullets",
    "Base.223Bullets",
    "Base.556Bullets",
    "Base.Bullets45",
    "Base.Bullets38",
}

function _comp.magCapacityForWeapon(weaponType)
    if type(weaponType) ~= "string" or weaponType == "" then
        return 0
    end
    local w = string.lower(weaponType)
    if string.find(w, "assaultrifle", 1, true) or string.find(w, "m16", 1, true) then
        return 15
    elseif string.find(w, "pistol", 1, true) or string.find(w, "revolver", 1, true)
        or string.find(w, "magnum", 1, true) or string.find(w, "handgun", 1, true) then
        return 8
    elseif string.find(w, "shotgun", 1, true) or string.find(w, "doublebarrel", 1, true) then
        return 4
    elseif string.find(w, "huntingrifle", 1, true) or string.find(w, "varmintrifle", 1, true)
        or string.find(w, "rifle", 1, true) then
        return 5
    end
    return 0
end

function _comp.getAmmoScarcityMult()
    local mult = 1.0
    if KL.Config and type(KL.Config.get) == "function" then
        local ok, v = pcall(KL.Config.get, "NpcAmmoScarcity")
        if ok and tonumber(v) ~= nil then
            mult = tonumber(v)
        end
    end
    return KL.Util.clamp(mult, 0.25, 3.0)
end

function _comp.defaultMaxReserve(weaponType, role, isRanged, magCap)
    if not isRanged then
        return 0
    end
    if type(weaponType) == "string" and weaponType ~= "" then
        local w = string.lower(weaponType)
        if string.find(w, "assaultrifle", 1, true) or string.find(w, "m16", 1, true) then
            return 15
        elseif string.find(w, "pistol", 1, true) or string.find(w, "revolver", 1, true)
            or string.find(w, "magnum", 1, true) or string.find(w, "handgun", 1, true) then
            return 16
        elseif string.find(w, "shotgun", 1, true) or string.find(w, "doublebarrel", 1, true) then
            return 8
        elseif string.find(w, "huntingrifle", 1, true) or string.find(w, "varmintrifle", 1, true)
            or string.find(w, "rifle", 1, true) then
            return 10
        end
    end
    local cap = math.floor(tonumber(magCap) or 0)
    if cap > 0 then
        return cap * 2
    end
    local r = string.lower(tostring(role or ""))
    if r == "trader" or r == "medic" then
        return 8
    end
    return 10
end

function _comp.maxReserveForRole(role, isRanged)
    return _comp.defaultMaxReserve(nil, role, isRanged, 0)
end

function _comp.defaultBackupMeleeForRole(role)
    local r = string.lower(tostring(role or ""))
    if r == "engineer" then
        return "Base.PipeWrench"
    elseif r == "scout" or r == "medic" then
        return "Base.HuntingKnife"
    elseif r == "scavenger" or r == "trader" or r == "caravan" then
        return "Base.Crowbar"
    end
    return "Base.BaseballBat"
end

function _comp.defaultPrimaryRangedForAgent(agent)
    if type(agent) ~= "table" then
        return nil
    end
    if type(agent.primaryRangedType) == "string" and agent.primaryRangedType ~= "" then
        return agent.primaryRangedType
    end
    local SV = KL.SurvivorVisuals
    if SV and type(SV.getKit) == "function" and type(SV.seedFor) == "function" then
        local okK, kit = pcall(SV.getKit, agent.role, SV.seedFor(agent))
        if okK and type(kit) == "table" then
            if kit.ranged == true and type(kit.primary) == "string" and kit.primary ~= "" then
                return kit.primary
            end
            return nil
        end
    end
    local r = string.lower(tostring(agent.role or ""))
    if r == "guard" or r == "leader" or r == "reinforce" or r == "raider" then
        return "Base.Shotgun"
    elseif r == "scout" then
        return "Base.HuntingRifle"
    end
    return nil
end

function _comp.syncAgentAmmoNeeds(agent, updateRatio)
    if type(agent) ~= "table" then
        return
    end
    local cap = math.max(0, math.floor(tonumber(agent.magCapacity) or 0))
    local maxRes = math.max(0, math.floor(tonumber(agent.maxReserveAmmo) or 0))
    local mag = KL.Util.clamp(math.floor(tonumber(agent.magRounds) or 0), 0, cap)
    local res = KL.Util.clamp(math.floor(tonumber(agent.reserveAmmo) or 0), 0, maxRes)
    agent.magCapacity = cap
    agent.maxReserveAmmo = maxRes
    agent.magRounds = mag
    agent.reserveAmmo = res
    local isRanged = (cap > 0) or (type(agent.primaryRangedType) == "string" and agent.primaryRangedType ~= "")
    if isRanged and cap > 0 then
        agent.outOfAmmo = (mag <= 0 and res <= 0)
        if updateRatio ~= false then
            if type(agent.needs) ~= "table" then
                agent.needs = {}
            end
            local denom = math.max(1, cap + maxRes)
            agent.needs.ammoRatio = KL.Util.clamp((mag + res) / denom, 0.0, 1.0)
        end
    else
        agent.outOfAmmo = false
    end
end

function _comp.initAgentAmmoFields(agent, opts, syncRatio)
    if type(agent) ~= "table" then
        return
    end
    local o = (type(opts) == "table") and opts or nil
    if o and o.primaryRangedType ~= nil then
        agent.primaryRangedType = (type(o.primaryRangedType) == "string" and o.primaryRangedType ~= "")
            and o.primaryRangedType or nil
    elseif agent.primaryRangedType == nil and agent.magCapacity == nil then
        agent.primaryRangedType = _comp.defaultPrimaryRangedForAgent(agent)
    end

    if o and type(o.backupMeleeType) == "string" and o.backupMeleeType ~= "" then
        agent.backupMeleeType = o.backupMeleeType
    elseif type(agent.backupMeleeType) ~= "string" or agent.backupMeleeType == "" then
        agent.backupMeleeType = _comp.defaultBackupMeleeForRole(agent.role)
    end

    local hasPrimary = (type(agent.primaryRangedType) == "string" and agent.primaryRangedType ~= "")
    if o and tonumber(o.magCapacity) ~= nil then
        agent.magCapacity = math.max(0, math.floor(tonumber(o.magCapacity)))
    elseif agent.magCapacity == nil then
        agent.magCapacity = hasPrimary and _comp.magCapacityForWeapon(agent.primaryRangedType) or 0
    end

    local isRanged = (agent.magCapacity > 0) or hasPrimary
    if isRanged and agent.magCapacity <= 0 then
        agent.magCapacity = 5
    end

    if o and tonumber(o.maxReserveAmmo) ~= nil then
        agent.maxReserveAmmo = math.max(0, math.floor(tonumber(o.maxReserveAmmo)))
    elseif agent.maxReserveAmmo == nil then
        agent.maxReserveAmmo = _comp.defaultMaxReserve(agent.primaryRangedType, agent.role, isRanged, agent.magCapacity)
    end

    if o and tonumber(o.magRounds) ~= nil then
        agent.magRounds = KL.Util.clamp(math.floor(tonumber(o.magRounds)), 0, agent.magCapacity)
    elseif agent.magRounds == nil then
        agent.magRounds = agent.magCapacity
    end

    if o and tonumber(o.reserveAmmo) ~= nil then
        agent.reserveAmmo = KL.Util.clamp(math.floor(tonumber(o.reserveAmmo)), 0, agent.maxReserveAmmo)
    elseif agent.reserveAmmo == nil then
        if isRanged and agent.magCapacity > 0 then
            local baseStart = math.min(agent.magCapacity, agent.maxReserveAmmo)
            local scaled = math.max(0, math.floor((baseStart * _comp.getAmmoScarcityMult()) + 0.5))
            if scaled > agent.maxReserveAmmo then
                agent.maxReserveAmmo = scaled
            end
            agent.reserveAmmo = scaled
        else
            agent.reserveAmmo = 0
        end
    end

    local shouldUpdateRatio = (syncRatio == true) and (not o or o.ammoRatio == nil)
    _comp.syncAgentAmmoNeeds(agent, shouldUpdateRatio)
end

function _comp.consumeAmmoRounds(playerObj, maxRounds)
    local inv = _comp.getPlayerInventory(playerObj)
    local want = math.max(1, math.floor(tonumber(maxRounds) or 12))
    if not inv then
        return true, want
    end
    local consumed = 0
    for i = 1, #_comp.AMMO_ITEM_TYPES do
        local ft = _comp.AMMO_ITEM_TYPES[i]
        while consumed < want do
            if type(inv.getFirstTypeRecurse) ~= "function" then
                break
            end
            local okIt, item = pcall(function() return inv:getFirstTypeRecurse(ft) end)
            if not okIt or not item or type(item.getContainer) ~= "function" then
                break
            end
            local okC, cont = pcall(function() return item:getContainer() end)
            if not okC or not cont or type(cont.Remove) ~= "function" then
                break
            end
            local okR = pcall(function() cont:Remove(item) end)
            if not okR then
                break
            end
            if KL.Util and type(KL.Util.syncRemoveItem) == "function" then
                KL.Util.syncRemoveItem(cont, item)
            end
            consumed = consumed + 1
        end
        if consumed >= want then
            break
        end
    end
    return consumed > 0, consumed
end

function _comp.tryCampAmmoResupply(agent, enclave, ctx)
    if type(agent) ~= "table" or type(enclave) ~= "table" or type(enclave.stockpile) ~= "table" then
        return 0
    end
    if agent.dead == true or agent.state ~= "REST" then
        return 0
    end
    local threatLevel = (type(ctx) == "table" and tonumber(ctx.threatLevel)) or 0
    if threatLevel > 0.1 then
        return 0
    end
    local nowHour = KL.Util.getGameHours()
    local lastHour = tonumber(agent.lastAmmoResupplyHour)
    if lastHour ~= nil and nowHour >= lastHour and (nowHour - lastHour) < 2.0 then
        return 0
    end
    local campAmmo = math.floor(tonumber(enclave.stockpile.ammo) or 0)
    local cap = math.floor(tonumber(agent.magCapacity) or 0)
    if campAmmo <= 0 or cap <= 0 then
        return 0
    end
    local res = math.floor(tonumber(agent.reserveAmmo) or 0)
    local maxRes = math.floor(tonumber(agent.maxReserveAmmo) or 0)
    local mag = math.floor(tonumber(agent.magRounds) or 0)
    if res >= maxRes and mag > 0 then
        return 0
    end
    local wasOut = (agent.outOfAmmo == true)
    local draw = math.min(cap, campAmmo)
    local added = Brain.resupplyAgentAmmo(agent, draw)
    if added > 0 then
        agent.lastAmmoResupplyHour = nowHour
        enclave.stockpile.ammo = math.max(0, campAmmo - added)
        if wasOut and not agent.outOfAmmo and KL.EnclaveWorld
            and type(KL.EnclaveWorld.getActor) == "function"
            and type(KL.EnclaveWorld.reEquipPrimaryRanged) == "function" then
            local okA, actor = pcall(KL.EnclaveWorld.getActor, agent.id)
            if okA and actor then
                pcall(KL.EnclaveWorld.reEquipPrimaryRanged, actor, agent)
            end
        end
    end
    return added
end

Brain.STATES = {
    "PATROL",
    "SCAVENGE",
    "FORTIFY",
    "TRADE",
    "AMBUSH",
    "COMBAT",
    "FLEE",
    "REST",
}

Brain.VALID_STATES = {}
for i = 1, #Brain.STATES do
    Brain.VALID_STATES[Brain.STATES[i]] = true
end

-------------------------------------------------------------------------------
-- Scrubbed Name Pools & Enclave Templates
-------------------------------------------------------------------------------
local FIRST_NAMES = {
    "Elena", "Marcus", "Hannah", "Devon", "Tessa", "Owen", "Nadia", "Caleb",
    "Priya", "Grant", "Miriam", "Isaac", "Jodie", "Victor", "Sonia", "Ben",
    "Keiko", "Trevor", "Lydia", "Rafael", "Gwen", "Arthur", "Maya", "Dennis",
    "Ruth", "Hector", "Claire", "Warren", "Naomi", "Simon", "Tara", "Leon",
}

local LAST_NAMES = {
    "Vance", "Okafor", "Bennett", "Kowalski", "Morales", "Halstead", "Sato",
    "Mercer", "Delgado", "Bramwell", "Nguyen", "Pryor", "Caldwell", "Hollis",
    "Kerr", "Navarro", "Whitaker", "Dunn", "Bauer", "Alvarez", "Fletcher",
    "Sutton", "Chen", "Park", "Reese", "Foster", "Holloway", "Larson",
}

Brain.ARCHETYPES = {
    TECHNOCRAT = {
        label = "Technocrats",
        baseTrust = 15,
        weights = { FORTIFY = 0.10, TRADE = 0.14, SCAVENGE = 0.04 },
        utilityPartDiscount = true,
        repairRepBonus = 22,
    },
    HOARDER = {
        label = "Hoarders",
        baseTrust = -45,
        weights = { FORTIFY = 0.22, AMBUSH = 0.24, COMBAT = 0.12, TRADE = -0.18 },
        substationHostile = true,
    },
    SCAVENGER = {
        label = "Scavengers",
        baseTrust = 5,
        weights = { SCAVENGE = 0.26, PATROL = 0.08, FORTIFY = -0.06 },
        warehouseRunner = true,
    },
}

local ENCLAVE_TEMPLATES = {
    { prefix = "Redbird Watch",      ethos = "defensive",   archetype = "TECHNOCRAT", baseTrust = 15  },
    { prefix = "Bluegrass Traders",  ethos = "mercantile",  archetype = "SCAVENGER",  baseTrust = 15  },
    { prefix = "Iron Line Crew",     ethos = "industrial",  archetype = "TECHNOCRAT", baseTrust = 15  },
    { prefix = "Hickory Ridge",      ethos = "survivalist", archetype = "HOARDER",    baseTrust = -45 },
    { prefix = "Riverbend Outpost",  ethos = "cooperative", archetype = "SCAVENGER",  baseTrust = 20  },
    { prefix = "Copperhead Raiders", ethos = "opportunist", archetype = "HOARDER",    baseTrust = -45 },
}

local ROLES = { "guard", "scavenger", "engineer", "trader", "scout" }

local _inferenceHooks = {}
local _inferenceOrder = {}
local _tickCursor = 1
local _HYSTERESIS_BONUS = 0.08

-------------------------------------------------------------------------------
-- External Inference Bridge (optional, isolated via pcall)
-------------------------------------------------------------------------------
function Brain.registerInferenceHook(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false
    end
    if not _inferenceHooks[id] then
        _inferenceOrder[#_inferenceOrder + 1] = id
    end
    _inferenceHooks[id] = fn
    KL.Log.info("NPC", "Registered inference hook: " .. id)
    return true
end

function Brain.unregisterInferenceHook(id)
    if not _inferenceHooks[id] then
        return false
    end
    _inferenceHooks[id] = nil
    for i = #_inferenceOrder, 1, -1 do
        if _inferenceOrder[i] == id then
            table.remove(_inferenceOrder, i)
        end
    end
    return true
end

function Brain.clearInferenceHooks()
    _inferenceHooks = {}
    _inferenceOrder = {}
end

-------------------------------------------------------------------------------
-- Relationships (-100 .. +100)
-------------------------------------------------------------------------------
function Brain.scoreToTier(score)
    local s = tonumber(score) or 0
    if s <= -35 then
        return "HOSTILE"
    elseif s <= -10 then
        return "WARY"
    elseif s < 25 then
        return "NEUTRAL"
    elseif s < 60 then
        return "FRIENDLY"
    end
    return "ALLIED"
end

function Brain.tierToScore(tier)
    local t = string.upper(tostring(tier or "NEUTRAL"))
    if t == "HOSTILE" then
        return -75
    elseif t == "WARY" then
        return -25
    elseif t == "FRIENDLY" then
        return 45
    elseif t == "ALLIED" then
        return 85
    end
    return 0
end

function Brain.getRelationScore(enclave, playerId)
    if not enclave then
        return 0
    end
    if type(enclave.relationships) ~= "table" then
        enclave.relationships = {}
    end
    local pid = playerId or "local_player"
    if enclave.relationships[pid] == nil then
        enclave.relationships[pid] = enclave.baseTrust or 0
    end
    return enclave.relationships[pid]
end

function Brain.getRelationTier(enclave, playerId)
    return Brain.scoreToTier(Brain.getRelationScore(enclave, playerId))
end

function Brain.setRelationshipTier(enclaveId, playerId, tier)
    local root = KL.State.getRoot()
    local enc = root.enclaves[enclaveId]
    if not enc then
        return false, "unknown_enclave"
    end
    local pid = playerId or "local_player"
    local score = Brain.tierToScore(tier)
    enc.relationships[pid] = score
    local normTier = Brain.scoreToTier(score)
    KL.Log.info("NPC", string.format("%s relationship with %s -> %s (%d)", enc.name, pid, normTier, score))
    KL.State.transmit()
    return true, normTier
end

function Brain.adjustRelationship(enclaveId, playerId, delta, reason)
    local root = KL.State.getRoot()
    local enc = root.enclaves[enclaveId]
    if not enc then
        return false, 0
    end
    local pid = playerId or "local_player"
    local cur = Brain.getRelationScore(enc, pid)
    local updated = KL.Util.clamp(cur + (tonumber(delta) or 0), -100, 100)
    enc.relationships[pid] = updated
    KL.Log.debug("NPC", string.format("%s trust %+d (%s) -> %d", enc.name, delta or 0, tostring(reason), updated))
    return true, updated
end

-------------------------------------------------------------------------------
-- Enclave & Agent Creation
-------------------------------------------------------------------------------
local function pickName(seedOffset)
    local fnIdx = KL.Util.randInt(1, #FIRST_NAMES)
    local lnIdx = KL.Util.randInt(1, #LAST_NAMES)
    if seedOffset then
        fnIdx = ((seedOffset - 1) % #FIRST_NAMES) + 1
        lnIdx = ((seedOffset * 3 - 1) % #LAST_NAMES) + 1
    end
    return FIRST_NAMES[fnIdx] .. " " .. LAST_NAMES[lnIdx]
end

function Brain.createAgent(enclave, opts)
    local root = KL.State.getRoot()
    local num = root.nextAgentNum or 1
    root.nextAgentNum = num + 1
    local o = opts or {}
    local agentId = "KL_Agent_" .. tostring(num)
    local role = o.role or ROLES[((num - 1) % #ROLES) + 1]
    local ox = (enclave.x or 10600) + KL.Util.randFloat(-8, 8)
    local oy = (enclave.y or 9300) + KL.Util.randFloat(-8, 8)

    local isRoamer = (o.isRoamer == true)
    local isRaider = (o.isRaider == true)
    local startX = o.x or ox
    local startY = o.y or oy
    local agentFaction = isRaider and "RAIDER"
        or string.upper(tostring(o.faction or (enclave and (enclave.faction or enclave.archetype)) or "SCAVENGER"))
    local baseAffinity = (type(o.affinity) == "number")
        and KL.Util.clamp(o.affinity, Brain.AFFINITY_MIN, Brain.AFFINITY_MAX)
        or _comp.defaultAffinityForArchetype((enclave and enclave.archetype) or agentFaction)

    local agent = {
        id = agentId,
        name = o.name or pickName(num),
        enclaveId = enclave.id,
        role = role,
        faction = agentFaction,
        isRaider = isRaider and true or nil,
        recruitable = (o.recruitable ~= nil) and (o.recruitable == true) or (not isRaider),
        affinity = baseAffinity,
        affinityByPlayer = {},
        companionMode = Brain.COMPANION_MODES.FOLLOW,
        companionStance = Brain.COMPANION_STANCES.AGGRESSIVE,
        companionWaitX = nil,
        companionWaitY = nil,
        lastChatBondHour = -100,
        x = startX,
        y = startY,
        targetX = startX,
        targetY = startY,
        state = "PATROL",
        btNode = "Root:Init",
        lastScores = {},
        lastSpeech = "",
        isRoamer = isRoamer and true or nil,
        roamAnchorX = isRoamer and startX or nil,
        roamAnchorY = isRoamer and startY or nil,
        roamRadius = isRoamer and (tonumber(o.roamRadius) or 48) or nil,
        roamHeading = isRoamer and KL.Util.randFloat(0, math.pi * 2) or nil,
        tacticalRole = o.tacticalRole or nil,
        tacticalIntent = isRoamer and "AIMLESS_ROAM" or "PERIMETER_WATCH",
        tacticalTargetX = startX,
        tacticalTargetY = startY,
        tacticalReason = isRoamer and "roaming the wasteland" or "initializing watch",
        health = KL.Util.clamp(tonumber(o.health) or 100, 0, 100),
        dead = (o.dead == true),
        needs = {
            hunger = KL.Util.clamp(o.hunger or KL.Util.randFloat(0.1, 0.35), 0, 1),
            fatigue = KL.Util.clamp(o.fatigue or KL.Util.randFloat(0.1, 0.30), 0, 1),
            injury = KL.Util.clamp(o.injury or 0.0, 0, 1),
            fear = KL.Util.clamp(o.fear or 0.05, 0, 1),
            morale = KL.Util.clamp(o.morale or 0.72, 0, 1),
            ammoRatio = KL.Util.clamp(o.ammoRatio or 0.85, 0, 1),
            squadCohesion = KL.Util.clamp(o.squadCohesion or 0.80, 0, 1),
        },
        memory = {
            grudges = {},
            lastGunshot = nil,
            lastThreatHour = -10,
            lastDecisionHour = 0,
        },
    }

    _comp.initAgentAmmoFields(agent, o, true)

    root.agents[agentId] = agent
    -- Roamers stay linked to their faction via enclaveId without inflating camp
    -- garrison counts, camp growth checks, or camp spawn pads.
    if not isRoamer then
        enclave.memberIds[#enclave.memberIds + 1] = agentId
    end
    return agent
end

local function computeLayoutSeed(enclaveId, num, wx, wy)
    local h = (tonumber(num) or 0) * 7919
    local s = tostring(enclaveId or "")
    for i = 1, #s do
        h = (h * 31 + string.byte(s, i)) % 2147483647
    end
    h = (h + math.floor(math.abs(tonumber(wx) or 0)) * 37 + math.floor(math.abs(tonumber(wy) or 0)) * 17) % 2147483647
    if h <= 0 then
        h = 1337
    end
    return h
end

function Brain.spawnEnclave(x, y, opts)
    local root = KL.State.getRoot()
    local maxEnc = tonumber(KL.Config.get("MaxActiveEnclaves")) or 8
    local o = opts or {}
    if not o.ignoreCap and KL.Util.tableCount(root.enclaves) >= maxEnc then
        return nil, "max_enclaves_reached"
    end

    local num = root.nextEnclaveNum or 1
    root.nextEnclaveNum = num + 1
    local tpl = ENCLAVE_TEMPLATES[((num - 1) % #ENCLAVE_TEMPLATES) + 1]
    local encId = "KL_Enclave_" .. tostring(num)
    local wx = tonumber(x) or 10618
    local wy = tonumber(y) or 9312
    local secId = o.sectorId or KL.Util.getSectorForCoords(wx, wy) or "KL_Sector_Muldraugh"

    local archKey = o.archetype or tpl.archetype or "SCAVENGER"
    if not Brain.ARCHETYPES[archKey] then
        archKey = "SCAVENGER"
    end
    local arch = Brain.ARCHETYPES[archKey]

    local enc = {
        id = encId,
        name = o.name or (tpl.prefix .. " #" .. tostring(num)),
        ethos = o.ethos or tpl.ethos,
        archetype = archKey,
        sectorId = secId,
        x = wx,
        y = wy,
        radius = o.radius or 26,
        baseTrust = o.baseTrust or arch.baseTrust or tpl.baseTrust,
        relationships = {},
        memberIds = {},
        stockpile = {
            food = o.food or 8,
            parts = o.parts or 4,
            ammo = o.ammo or 24,
        },
        fortificationLevel = KL.Util.clamp(o.fortificationLevel or 0.45, 0, 1),
        activeRequest = nil,
        nextRequestAfterHour = 0,
        campBuilt = false,
        layoutSeed = tonumber(o.layoutSeed) or computeLayoutSeed(encId, num, wx, wy),
        unlockedPerks = {
            ammoTrade = false,
            cheapParts = (arch.utilityPartDiscount == true),
        },
        episodicMemory = {},
        createdHour = KL.Util.getGameHours(),
    }

    if o.initialRelationTier and o.playerId then
        enc.relationships[o.playerId] = Brain.tierToScore(o.initialRelationTier)
    end

    root.enclaves[encId] = enc
    local count = math.max(1, math.min(12, tonumber(o.memberCount) or KL.Util.randInt(3, 5)))
    for _ = 1, count do
        Brain.createAgent(enc)
    end
    Brain.refreshServiceRequest(enc)

    KL.Log.info("NPC", string.format("Spawned %s enclave %s (%d members) at (%.0f, %.0f) [%s]",
        arch.label, enc.name, count, wx, wy, enc.sectorId))
    KL.State.transmit()
    return enc
end

function Brain.getEnclaves()
    return KL.State.getRoot().enclaves
end

function Brain.getEnclave(enclaveId)
    return KL.State.getRoot().enclaves[enclaveId]
end

function Brain.getAgents()
    return KL.State.getRoot().agents
end

function Brain.getAgent(agentId)
    return KL.State.getRoot().agents[agentId]
end

function Brain.findNearestAgent(x, y, maxDist)
    local limit = tonumber(maxDist) or 20
    local agents = Brain.getAgents()
    local best = nil
    local bestDist = limit
    for _, agent in pairs(agents) do
        local d = KL.Util.dist2D(x, y, agent.x, agent.y)
        if d <= bestDist then
            bestDist = d
            best = agent
        end
    end
    return best, bestDist
end

-------------------------------------------------------------------------------
-- Cognitive AI 3.0 Lazy State Helpers (backward-compatible with v1-v6 saves)
-------------------------------------------------------------------------------
local function ensureAgentTacticalFields(agent)
    if type(agent) ~= "table" then
        return
    end
    if type(agent.needs) ~= "table" then
        agent.needs = {
            hunger = 0.2,
            fatigue = 0.2,
            injury = 0.0,
            fear = 0.05,
            morale = 0.72,
            ammoRatio = 0.85,
            squadCohesion = 0.80,
        }
    end
    if type(agent.memory) ~= "table" then
        agent.memory = {
            grudges = {},
            lastGunshot = nil,
            lastThreatHour = -10,
            lastDecisionHour = 0,
        }
    end
    if type(agent.memory.grudges) ~= "table" then
        agent.memory.grudges = {}
    end
    if agent.tacticalIntent == nil then
        agent.tacticalIntent = "PERIMETER_WATCH"
    end
    if agent.tacticalTargetX == nil then
        agent.tacticalTargetX = agent.targetX or agent.x or 0
    end
    if agent.tacticalTargetY == nil then
        agent.tacticalTargetY = agent.targetY or agent.y or 0
    end
    if agent.tacticalReason == nil then
        agent.tacticalReason = ""
    end
    local enc = agent.enclaveId and Brain.getEnclave(agent.enclaveId) or nil
    if type(agent.faction) ~= "string" or agent.faction == "" then
        agent.faction = _comp.resolveAgentFaction(agent, enc)
    end
    if agent.recruitable == nil then
        agent.recruitable = (agent.isRaider ~= true)
    end
    if type(agent.affinityByPlayer) ~= "table" then
        agent.affinityByPlayer = {}
    end
    if type(agent.affinity) ~= "number" then
        agent.affinity = _comp.defaultAffinityForArchetype((enc and enc.archetype) or agent.faction)
    end
    if agent.companionMode ~= Brain.COMPANION_MODES.FOLLOW and agent.companionMode ~= Brain.COMPANION_MODES.WAIT then
        agent.companionMode = Brain.COMPANION_MODES.FOLLOW
    end
    if agent.companionStance ~= Brain.COMPANION_STANCES.AGGRESSIVE and agent.companionStance ~= Brain.COMPANION_STANCES.PASSIVE then
        agent.companionStance = Brain.COMPANION_STANCES.AGGRESSIVE
    end
    if agent.lastChatBondHour == nil then
        agent.lastChatBondHour = -100
    end
    if agent.dead == nil then
        agent.dead = false
    end
    if agent.dead == true then
        agent.health = 0
    elseif type(agent.health) ~= "number" then
        local inj = (type(agent.needs) == "table" and tonumber(agent.needs.injury)) or 0
        agent.health = KL.Util.clamp(math.floor((1.0 - inj) * 100 + 0.5), 0, 100)
    else
        agent.health = KL.Util.clamp(agent.health, 0, 100)
    end
    _comp.initAgentAmmoFields(agent, nil, false)
end

-------------------------------------------------------------------------------
-- Mortal Agent Health & Casualty Public API
-------------------------------------------------------------------------------
function Brain.getAgentHealth(agentOrId)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return 0
    end
    ensureAgentTacticalFields(agent)
    if agent.dead == true then
        agent.health = 0
        return 0
    end
    if KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function" and agent.id ~= nil then
        local okA, actor = pcall(KL.EnclaveWorld.getActor, agent.id)
        if okA and actor ~= nil then
            local okD, dead = KL.Util.safeCall(actor, "isDead")
            if okD and dead == true then
                agent.health = 0
                return 0
            end
            local okB, bd = KL.Util.safeCall(actor, "getBodyDamage")
            if okB and bd ~= nil then
                local okOBH, obh = KL.Util.safeCall(bd, "getOverallBodyHealth")
                if okOBH and type(obh) == "number" then
                    local hp = KL.Util.clamp(math.floor(obh + 0.5), 0, 100)
                    agent.health = hp
                    return hp
                end
            end
            local okH, rawHp = KL.Util.safeCall(actor, "getHealth")
            if okH and type(rawHp) == "number" then
                local hp = KL.Util.clamp(math.floor((rawHp * 100.0) + 0.5), 0, 100)
                agent.health = hp
                return hp
            end
        end
    end
    if type(agent.health) == "number" then
        return KL.Util.clamp(math.floor(agent.health + 0.5), 0, 100)
    end
    local inj = (type(agent.needs) == "table" and tonumber(agent.needs.injury)) or 0
    local hp = KL.Util.clamp(math.floor((1.0 - inj) * 100 + 0.5), 0, 100)
    agent.health = hp
    return hp
end

function Brain.onAgentKilled(agentOrId, cause)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return false, "unknown_agent"
    end
    local alreadyDead = (agent.dead == true)
    agent.dead = true
    agent.alive = false
    agent.health = 0
    agent.state = "DEAD"
    if type(agent.needs) ~= "table" then
        agent.needs = {}
    end
    agent.needs.injury = 1.0

    local root = KL.State.getRoot()
    local wasCompanion = (agent.escortPlayerId ~= nil)
    if type(root.activeEscorts) == "table" then
        if agent.escortPlayerId ~= nil and root.activeEscorts[agent.escortPlayerId] == agent.id then
            root.activeEscorts[agent.escortPlayerId] = nil
        end
        for pid, aid in pairs(root.activeEscorts) do
            if aid == agent.id then
                root.activeEscorts[pid] = nil
                wasCompanion = true
            end
        end
    end
    agent.escortPlayerId = nil

    local enc = agent.enclaveId and Brain.getEnclave(agent.enclaveId) or nil
    if enc and type(enc.memberIds) == "table" then
        for i = #enc.memberIds, 1, -1 do
            if enc.memberIds[i] == agent.id then
                table.remove(enc.memberIds, i)
            end
        end
    end

    if not alreadyDead then
        local reason = tostring(cause or "combat")
        local msg = tostring(agent.name or agent.id) .. " was killed in action!"
        if wasCompanion then
            KL.Log.warn("NPC", msg .. " (" .. reason .. ")")
            if KL.Radio and type(KL.Radio.broadcast) == "function" then
                pcall(KL.Radio.broadcast, "COMPANION", msg, enc and enc.sectorId or nil, { x = agent.x, y = agent.y })
            end
            if KL.Util and type(KL.Util.getLocalPlayer) == "function" then
                local okLP, lp = pcall(KL.Util.getLocalPlayer)
                if okLP and lp ~= nil then
                    KL.Util.safeCall(lp, "Say", msg)
                end
            end
        else
            KL.Log.info("NPC", msg .. " (" .. reason .. ")")
        end

        if KL.AITactics and agent.enclaveId ~= nil then
            if type(KL.AITactics.recordCampCasualty) == "function" then
                pcall(KL.AITactics.recordCampCasualty, agent.enclaveId, agent.id, agent.x, agent.y)
            elseif type(KL.AITactics.reportSquadCasualty) == "function" then
                pcall(KL.AITactics.reportSquadCasualty, agent.enclaveId, agent.id, agent.x, agent.y)
            end
        end
    end

    KL.State.transmit()
    return true, agent
end

-------------------------------------------------------------------------------
-- Finite Ammo & Resupply Public API
-------------------------------------------------------------------------------
function Brain.getAgentAmmoInfo(agentOrId)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return {
            magRounds = 0,
            magCapacity = 0,
            reserveAmmo = 0,
            maxReserveAmmo = 0,
            total = 0,
            outOfAmmo = false,
            isRanged = false,
        }
    end
    ensureAgentTacticalFields(agent)
    local cap = math.max(0, math.floor(tonumber(agent.magCapacity) or 0))
    local maxRes = math.max(0, math.floor(tonumber(agent.maxReserveAmmo) or 0))
    local mag = KL.Util.clamp(math.floor(tonumber(agent.magRounds) or 0), 0, cap)
    local res = KL.Util.clamp(math.floor(tonumber(agent.reserveAmmo) or 0), 0, maxRes)
    local isRanged = (cap > 0) or (type(agent.primaryRangedType) == "string" and agent.primaryRangedType ~= "")
    local outOfAmmo = isRanged and (mag <= 0 and res <= 0)
    return {
        magRounds = mag,
        magCapacity = cap,
        reserveAmmo = res,
        maxReserveAmmo = maxRes,
        total = mag + res,
        outOfAmmo = outOfAmmo,
        isRanged = isRanged,
    }
end

function Brain.consumeAgentAmmo(agentOrId, count)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return 0, 0, false
    end
    ensureAgentTacticalFields(agent)
    local n = math.max(0, math.floor(tonumber(count) or 1))
    local cap = math.max(0, math.floor(tonumber(agent.magCapacity) or 0))
    if cap <= 0 then
        return 0, 0, false
    end
    agent.magRounds = math.max(0, math.floor(tonumber(agent.magRounds) or 0) - n)
    _comp.syncAgentAmmoNeeds(agent, true)
    return agent.magRounds, agent.reserveAmmo, agent.outOfAmmo
end

function Brain.reloadAgentMagazine(agentOrId)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return false, 0, 0, 0
    end
    ensureAgentTacticalFields(agent)
    local cap = math.max(0, math.floor(tonumber(agent.magCapacity) or 0))
    local mag = math.max(0, math.floor(tonumber(agent.magRounds) or 0))
    local res = math.max(0, math.floor(tonumber(agent.reserveAmmo) or 0))
    if cap <= 0 then
        return false, 0, 0, 0
    end
    local need = math.max(0, cap - mag)
    local taken = math.min(need, res)
    if taken > 0 then
        agent.magRounds = mag + taken
        agent.reserveAmmo = res - taken
    end
    _comp.syncAgentAmmoNeeds(agent, true)
    return taken > 0, taken, agent.magRounds, agent.reserveAmmo
end

function Brain.resupplyAgentAmmo(agentOrId, rounds)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return 0
    end
    ensureAgentTacticalFields(agent)
    local qty = math.max(0, math.floor(tonumber(rounds) or 0))
    local cap = math.max(0, math.floor(tonumber(agent.magCapacity) or 0))
    local maxRes = math.max(0, math.floor(tonumber(agent.maxReserveAmmo) or 0))
    if qty <= 0 or cap <= 0 then
        return 0
    end
    local mag = KL.Util.clamp(math.floor(tonumber(agent.magRounds) or 0), 0, cap)
    local res = KL.Util.clamp(math.floor(tonumber(agent.reserveAmmo) or 0), 0, maxRes)
    local added = 0
    local rem = qty
    if mag <= 0 and rem > 0 then
        local toMag = math.min(cap, rem)
        mag = toMag
        rem = rem - toMag
        added = added + toMag
    end
    if rem > 0 and res < maxRes then
        local toRes = math.min(maxRes - res, rem)
        res = res + toRes
        added = added + toRes
    end
    agent.magRounds = mag
    agent.reserveAmmo = res
    _comp.syncAgentAmmoNeeds(agent, true)
    return added
end

local function ensureEnclaveTacticalFields(enclave)
    if type(enclave) ~= "table" then
        return
    end
    if type(enclave.episodicMemory) ~= "table" then
        enclave.episodicMemory = {}
    end
    if type(enclave.stockpile) ~= "table" then
        enclave.stockpile = { food = 6, parts = 2, ammo = 18 }
    end
    if enclave.layoutSeed == nil then
        enclave.layoutSeed = computeLayoutSeed(enclave.id, 0, enclave.x, enclave.y)
    end
end

local function findNearestInjuredAlly(agent, enclave)
    if not agent or not enclave or type(enclave.memberIds) ~= "table" then
        return nil
    end
    local agents = Brain.getAgents()
    if type(agents) ~= "table" then
        return nil
    end
    local best = nil
    local bestScore = -1
    for i = 1, #enclave.memberIds do
        local aid = enclave.memberIds[i]
        if aid ~= agent.id then
            local other = agents[aid]
            if other and type(other.needs) == "table" then
                local inj = tonumber(other.needs.injury) or 0
                if inj >= 0.30 then
                    local d = KL.Util.dist2D(agent.x or 0, agent.y or 0, other.x or 0, other.y or 0)
                    local prio = inj - (d * 0.005)
                    if prio > bestScore then
                        bestScore = prio
                        best = other
                    end
                end
            end
        end
    end
    return best
end

local function findAgentSlotInEnclave(agent, enclave)
    if not agent or not enclave or type(enclave.memberIds) ~= "table" then
        return 1, 1
    end
    local total = #enclave.memberIds
    if total <= 0 then
        return 1, 1
    end
    for i = 1, total do
        if enclave.memberIds[i] == agent.id then
            return i, total
        end
    end
    return 1, total
end

local function safeAtan2(y, x)
    if type(math.atan2) == "function" then
        return math.atan2(y, x)
    end
    if x > 0 then
        return math.atan(y / x)
    elseif x < 0 and y >= 0 then
        return math.atan(y / x) + math.pi
    elseif x < 0 and y < 0 then
        return math.atan(y / x) - math.pi
    elseif x == 0 and y > 0 then
        return math.pi * 0.5
    elseif x == 0 and y < 0 then
        return -math.pi * 0.5
    end
    return 0
end

local function setTacticalIntent(agent, intent, tx, ty, reason)
    agent.tacticalIntent = intent or "PERIMETER_WATCH"
    agent.tacticalTargetX = KL.Util.round(tonumber(tx) or agent.targetX or agent.x or 0, 2)
    agent.tacticalTargetY = KL.Util.round(tonumber(ty) or agent.targetY or agent.y or 0, 2)
    agent.tacticalReason = tostring(reason or "")
end

-------------------------------------------------------------------------------
-- Utility AI Scorer (returns normalized 0..1 scores for all 8 states)
-------------------------------------------------------------------------------
function Brain.evaluateUtilities(agent, enclave, ctx)
    ensureAgentTacticalFields(agent)
    ensureEnclaveTacticalFields(enclave)

    local n = agent.needs or {}
    local c = ctx or {}
    local agg = tonumber(KL.Config.get("AIAggressiveness")) or 1.0
    local hunger = KL.Util.clamp(n.hunger or 0.2, 0, 1)
    local fatigue = KL.Util.clamp(n.fatigue or 0.2, 0, 1)
    local injury = KL.Util.clamp(n.injury or 0.0, 0, 1)
    local fear = KL.Util.clamp(n.fear or 0.0, 0, 1)
    local morale = KL.Util.clamp(n.morale or 0.7, 0, 1)
    local ammo = KL.Util.clamp(n.ammoRatio or 0.8, 0, 1)
    local cohesion = KL.Util.clamp(n.squadCohesion or 0.8, 0, 1)

    local threat = KL.Util.clamp(c.threatLevel or 0, 0, 1)
    local hordeHeat = KL.Util.clamp((c.hordeHeat or 0) / 100.0, 0, 1)
    local playerNear = c.playerNear == true
    local playerTier = c.playerTier or "NEUTRAL"
    local playerId = c.playerId or "local_player"
    local fort = KL.Util.clamp((enclave and enclave.fortificationLevel) or 0.5, 0, 1)
    local food = (enclave and enclave.stockpile and enclave.stockpile.food) or 4
    local scarcity = KL.Util.clamp(1.0 - (food / 10.0), 0, 1)
    local isHostile = (playerTier == "HOSTILE")
    local isTrader = (agent.role == "trader")
    local isGuard = (agent.role == "guard")
    local isScav = (agent.role == "scavenger")
    local isEng = (agent.role == "engineer")

    local scores = {
        FLEE = (fear * 0.50) + (injury * 0.35) + ((1.0 - ammo) * 0.20) + (threat * 0.25) - (cohesion * 0.12),
        COMBAT = (threat * 0.55 + (isHostile and playerNear and 0.35 or 0)) * (0.55 + 0.45 * ammo) * (0.65 + 0.35 * agg) - (injury * 0.25) - (fear * 0.20),
        AMBUSH = ((isHostile and playerNear and ammo > 0.25) and (0.48 + 0.20 * cohesion + 0.12 * agg) or (0.08 * agg)) - (injury * 0.20),
        REST = (fatigue * 0.55) + (injury * 0.38) + ((1.0 - morale) * 0.20) - (threat * 0.35),
        TRADE = (playerNear and not isHostile) and (0.42 + (isTrader and 0.25 or 0) + ((playerTier == "ALLIED" or playerTier == "FRIENDLY") and 0.16 or 0) - (threat * 0.45)) or 0.04,
        SCAVENGE = (scarcity * 0.45) + (hunger * 0.35) + (isScav and 0.18 or 0) - (threat * 0.35) - (fatigue * 0.20),
        FORTIFY = ((1.0 - fort) * 0.48) + (hordeHeat * 0.32) + (isEng and 0.18 or 0) - (fatigue * 0.22),
        PATROL = 0.28 + (cohesion * 0.18) + (morale * 0.12) + (isGuard and 0.16 or 0) + (hordeHeat * 0.12) - (fatigue * 0.25) - (injury * 0.20),
    }

    -- Apply enclave archetype personality weights
    local archKey = enclave and enclave.archetype or nil
    local arch = archKey and Brain.ARCHETYPES[archKey] or nil
    if arch and type(arch.weights) == "table" then
        for stName, delta in pairs(arch.weights) do
            if scores[stName] ~= nil then
                scores[stName] = scores[stName] + delta
            end
        end
        if arch.substationHostile and playerNear and c.nearSubstation then
            scores.AMBUSH = scores.AMBUSH + 0.20
            scores.COMBAT = scores.COMBAT + 0.15
        end
    end

    -- Cognitive AI 3.0 modifiers: environment, episodic memory, squad posture, and tactical role
    local tactics = KL.AITactics
    local env = nil
    if tactics and type(tactics.getEnvironmentContext) == "function" then
        env = tactics.getEnvironmentContext(c)
    end
    local isNight = (c.isNight ~= nil) and (c.isNight == true) or (env and env.isNight == true) or false
    local isStorm = (c.isStorm ~= nil) and (c.isStorm == true) or (env and env.isStorm == true) or false

    if isNight then
        scores.SCAVENGE = scores.SCAVENGE - 0.18
        scores.FORTIFY = scores.FORTIFY + 0.12
        scores.REST = scores.REST + 0.10
        scores.PATROL = scores.PATROL + 0.08
    end
    if isStorm then
        scores.SCAVENGE = scores.SCAVENGE - 0.22
        scores.FORTIFY = scores.FORTIFY + 0.14
        scores.REST = scores.REST + 0.12
        scores.PATROL = scores.PATROL + 0.04
        if playerNear then
            scores.TRADE = scores.TRADE - 0.06
        end
    end
    if isNight and isStorm and threat >= 0.35 then
        scores.FLEE = scores.FLEE + 0.06
    end

    if enclave and tactics and type(tactics.getMemorySummary) == "function" then
        local mem = tactics.getMemorySummary(enclave, playerId, c.nowHour or c.gameHour)
        if type(mem) == "table" then
            local gNorm = KL.Util.clamp((tonumber(mem.gratitude) or 0) / 50.0, 0, 1)
            local sNorm = KL.Util.clamp((tonumber(mem.suspicion) or 0) / 50.0, 0, 1)
            if gNorm > 0 then
                scores.AMBUSH = scores.AMBUSH - (0.22 * gNorm)
                if playerNear then
                    scores.COMBAT = scores.COMBAT - (0.14 * gNorm)
                    if not isHostile then
                        scores.TRADE = scores.TRADE + (0.20 * gNorm)
                    end
                end
                scores.PATROL = scores.PATROL + (0.04 * gNorm)
            end
            if sNorm > 0 then
                scores.FORTIFY = scores.FORTIFY + (0.16 * sNorm)
                scores.PATROL = scores.PATROL + (0.10 * sNorm)
                scores.AMBUSH = scores.AMBUSH + ((playerNear and ammo > 0.20) and (0.22 * sNorm) or (0.08 * sNorm))
                if playerNear then
                    scores.TRADE = scores.TRADE - (0.24 * sNorm)
                    if (tonumber(mem.suspicion) or 0) >= 35 then
                        scores.COMBAT = scores.COMBAT + (0.12 * sNorm)
                    end
                end
            end
        end
    end

    local tacRole = agent.tacticalRole
    local squadBoard = c.squadBoard
    if tactics and type(tactics.getAgentTacticalRole) == "function" then
        local r, b = tactics.getAgentTacticalRole(agent, enclave)
        if r then
            tacRole = r
            agent.tacticalRole = r
        end
        if not squadBoard and b then
            squadBoard = b
        end
    end

    local posture = (squadBoard and squadBoard.posture) or "CALM"
    local squadMorale = (squadBoard and tonumber(squadBoard.squadMorale)) or morale

    if posture == "RETREATING" or squadMorale <= 0.26 or (morale <= 0.22 and threat >= 0.30) then
        scores.FLEE = scores.FLEE + 0.32
        scores.COMBAT = scores.COMBAT - 0.18
        scores.SCAVENGE = scores.SCAVENGE - 0.25
    elseif posture == "ENGAGED" then
        scores.COMBAT = scores.COMBAT + 0.10
        scores.SCAVENGE = scores.SCAVENGE - 0.20
        scores.TRADE = scores.TRADE - 0.15
    elseif posture == "ALERT" then
        scores.FORTIFY = scores.FORTIFY + 0.08
        scores.PATROL = scores.PATROL + 0.08
        scores.SCAVENGE = scores.SCAVENGE - 0.10
    end

    if tacRole == "SUPPRESSOR" then
        if ammo >= 0.30 and threat >= 0.25 then
            scores.COMBAT = scores.COMBAT + 0.10
        elseif ammo < 0.22 then
            scores.REST = scores.REST + 0.10
            scores.FLEE = scores.FLEE + 0.08
        end
    elseif tacRole == "FLANKER" then
        if threat >= 0.25 and injury < 0.45 then
            scores.AMBUSH = scores.AMBUSH + 0.10
            scores.COMBAT = scores.COMBAT + 0.08
        end
    elseif tacRole == "POINT" then
        if threat >= 0.25 then
            scores.COMBAT = scores.COMBAT + 0.10
        else
            scores.PATROL = scores.PATROL + 0.08
            scores.FORTIFY = scores.FORTIFY + 0.06
        end
    elseif tacRole == "MEDIC_SUPPORT" then
        scores.REST = scores.REST + 0.06
        scores.FORTIFY = scores.FORTIFY + 0.06
        scores.COMBAT = scores.COMBAT - 0.06
        if c.injuredAlly ~= nil then
            scores.PATROL = scores.PATROL + 0.10
            scores.AMBUSH = scores.AMBUSH - 0.12
        end
    elseif tacRole == "LOOKOUT" then
        scores.PATROL = scores.PATROL + 0.12
        scores.SCAVENGE = scores.SCAVENGE - 0.08
        if isNight or isStorm then
            scores.FORTIFY = scores.FORTIFY + 0.06
        end
    end

    -- Apply optional external inference modifier hook (isolated + clamped)
    if KL.Config.get("EnableInferenceBridge") and #_inferenceOrder > 0 then
        local payload = {
            agentId = agent.id,
            role = agent.role,
            tacticalRole = tacRole,
            posture = posture,
            state = agent.state,
            needs = n,
            context = c,
            scores = KL.Util.deepCopy(scores),
        }
        for i = 1, #_inferenceOrder do
            local fn = _inferenceHooks[_inferenceOrder[i]]
            if type(fn) == "function" then
                local ok, adj = pcall(fn, payload)
                if ok and type(adj) == "table" then
                    if type(adj.scoreDeltas) == "table" then
                        for stateName, delta in pairs(adj.scoreDeltas) do
                            if scores[stateName] ~= nil and type(delta) == "number" then
                                scores[stateName] = scores[stateName] + KL.Util.clamp(delta, -0.35, 0.35)
                            end
                        end
                    end
                    if type(adj.preferredState) == "string" and scores[adj.preferredState] ~= nil then
                        scores[adj.preferredState] = scores[adj.preferredState] + 0.18
                    end
                end
            end
        end
    end

    -- Normalize to [0, 1] and apply small hysteresis bonus to avoid state flicker
    local bestState = "PATROL"
    local bestScore = -1
    for i = 1, #Brain.STATES do
        local st = Brain.STATES[i]
        local val = KL.Util.clamp(scores[st] or 0, 0, 1)
        if st == agent.state then
            val = KL.Util.clamp(val + _HYSTERESIS_BONUS, 0, 1)
        end
        val = KL.Util.round(val, 3)
        scores[st] = val
        if val > bestScore then
            bestScore = val
            bestState = st
        end
    end

    return scores, bestState, bestScore
end

Brain.evaluateUtility = Brain.evaluateUtilities

-------------------------------------------------------------------------------
-- Behavior Tree Primitives
-------------------------------------------------------------------------------
Brain.BT = Brain.BT or {}
local BT = Brain.BT

function BT.condition(name, checkFn)
    return { kind = "condition", name = name, fn = checkFn }
end

function BT.action(name, execFn)
    return { kind = "action", name = name, fn = execFn }
end

function BT.sequence(name, children)
    return { kind = "sequence", name = name, children = children or {} }
end

function BT.selector(name, children)
    return { kind = "selector", name = name, children = children or {} }
end

function BT.run(node, bb)
    if not node then
        return "FAILURE", "None"
    end
    if node.kind == "condition" then
        local ok = node.fn(bb)
        return ok and "SUCCESS" or "FAILURE", node.name
    elseif node.kind == "action" then
        local status = node.fn(bb)
        return status or "SUCCESS", node.name
    elseif node.kind == "sequence" then
        local lastLabel = node.name
        for i = 1, #node.children do
            local st, lbl = BT.run(node.children[i], bb)
            lastLabel = lbl
            if st ~= "SUCCESS" then
                return st, lbl
            end
        end
        return "SUCCESS", lastLabel
    elseif node.kind == "selector" then
        for i = 1, #node.children do
            local st, lbl = BT.run(node.children[i], bb)
            if st == "SUCCESS" or st == "RUNNING" then
                return st, lbl
            end
        end
        return "FAILURE", node.name
    end
    return "FAILURE", node.name
end

local function stepToward(agent, tx, ty, speed)
    local dx = tx - agent.x
    local dy = ty - agent.y
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 0.5 then
        return true
    end
    local step = math.min(speed or 2.5, dist)
    agent.x = KL.Util.round(agent.x + (dx / dist) * step, 2)
    agent.y = KL.Util.round(agent.y + (dy / dist) * step, 2)
    return false
end

local function makeStateBranch(stateName, actionFn, customCond)
    return BT.sequence("Seq:" .. stateName, {
        BT.condition("Cond:" .. stateName, customCond or function(bb)
            return bb.bestState == stateName
        end),
        BT.action("Action:" .. stateName, function(bb)
            bb.agent.state = stateName
            return actionFn(bb)
        end),
    })
end

local function executeLowAmmoResupply(a, e, ctx)
    local sx, sy = e.x, e.y
    if type(e.layoutMeta) == "table" and type(e.layoutMeta.stashPoint) == "table" then
        local spx = tonumber(e.layoutMeta.stashPoint.x)
        local spy = tonumber(e.layoutMeta.stashPoint.y)
        if spx and spy then
            sx, sy = spx, spy
        end
    end
    a.targetX = KL.Util.round(sx, 1)
    a.targetY = KL.Util.round(sy, 1)
    stepToward(a, a.targetX, a.targetY, 3.0)
    local threatLevel = (type(ctx) == "table" and tonumber(ctx.threatLevel)) or 0
    if a.state == "REST" and threatLevel <= 0.1
        and KL.Util.dist2D(a.x, a.y, sx, sy) <= 4.0 and e.stockpile and (e.stockpile.ammo or 0) > 0 then
        local added = _comp.tryCampAmmoResupply(a, e, ctx)
        if added > 0 then
            setTacticalIntent(a, "LOW_AMMO_RESUPPLY", sx, sy, "reloaded from camp ammo stash")
            return
        end
    end
    setTacticalIntent(a, "LOW_AMMO_RESUPPLY", sx, sy, "falling back to camp stash for ammo")
end

local function pickLayoutWaypoint(enclave, mode, slotIndex, curX, curY, targetX, targetY)
    if type(enclave) ~= "table" or type(enclave.layoutMeta) ~= "table" then
        return nil, nil
    end
    local meta = enclave.layoutMeta
    local idx = math.max(1, math.floor(tonumber(slotIndex) or 1))
    local pool = {}

    local function appendValid(list)
        if type(list) ~= "table" then
            return
        end
        for i = 1, #list do
            local entry = list[i]
            if type(entry) == "table" and tonumber(entry.x) ~= nil and tonumber(entry.y) ~= nil then
                pool[#pool + 1] = { x = tonumber(entry.x), y = tonumber(entry.y) }
            end
        end
    end

    if mode == "FORTIFY" then
        appendValid(meta.coverPositions)
        if #pool == 0 then
            appendValid(meta.entryGates)
        end
        if #pool == 0 then
            appendValid(meta.spawnPads)
        end
        if #pool == 0 then
            return nil, nil
        end
        local chosen = pool[((idx - 1) % #pool) + 1]
        return chosen.x, chosen.y
    end

    appendValid(meta.entryGates)
    appendValid(meta.coverPositions)
    if #pool == 0 then
        appendValid(meta.spawnPads)
    end
    if #pool == 0 then
        return nil, nil
    end

    local matchedIdx = nil
    if tonumber(targetX) ~= nil and tonumber(targetY) ~= nil then
        for i = 1, #pool do
            if KL.Util.dist2D(pool[i].x, pool[i].y, targetX, targetY) <= 1.2 then
                matchedIdx = i
                break
            end
        end
    end
    if matchedIdx ~= nil then
        if KL.Util.dist2D(curX, curY, pool[matchedIdx].x, pool[matchedIdx].y) >= 2.0 then
            return pool[matchedIdx].x, pool[matchedIdx].y
        end
        local nextPt = pool[(matchedIdx % #pool) + 1]
        return nextPt.x, nextPt.y
    end
    local initPt = pool[((idx - 1) % #pool) + 1]
    return initPt.x, initPt.y
end

local function resolveOutdoorCampTarget(enclave, tx, ty, maxRadius)
    if not enclave or type(getCell) ~= "function" then
        return tx, ty, false
    end
    local okC, cell = pcall(getCell)
    if not okC or not cell then
        return tx, ty, false
    end
    local ecx = tonumber(enclave.x) or tx
    local ecy = tonumber(enclave.y) or ty
    local loaded = false
    local campOutside = false
    local okSq, campSq = pcall(function() return cell:getGridSquare(math.floor(ecx), math.floor(ecy), 0) end)
    if okSq and campSq ~= nil then
        loaded = true
        local okOutFn, outFn = pcall(function() return campSq.isOutside end)
        if okOutFn and type(outFn) == "function" then
            local okOut, isOut = pcall(outFn, campSq)
            if okOut and isOut == true then
                campOutside = true
                local okRmFn, rmFn = pcall(function() return campSq.getRoom end)
                if okRmFn and type(rmFn) == "function" then
                    local okRm, rm = pcall(rmFn, campSq)
                    if okRm and rm ~= nil then
                        campOutside = false
                    end
                end
            end
        end
    end
    if not loaded then
        return tx, ty, false
    end
    local ew = KL.EnclaveWorld
    if ew and type(ew.resolveWalkableTarget) == "function" then
        local okR, rx, ry = pcall(ew.resolveWalkableTarget, cell, tx, ty, ecx, ecy, maxRadius or 8, campOutside)
        if okR and type(rx) == "number" and type(ry) == "number" then
            return KL.Util.round(rx, 1), KL.Util.round(ry, 1), true
        end
    end
    return tx, ty, true
end

local function isEnclaveLoadedInCell(enclave)
    if not enclave or type(getCell) ~= "function" then
        return false
    end
    local okC, cell = pcall(getCell)
    if not okC or not cell then
        return false
    end
    local ecx = math.floor(tonumber(enclave.x) or 0)
    local ecy = math.floor(tonumber(enclave.y) or 0)
    local okSq, sq = pcall(function() return cell:getGridSquare(ecx, ecy, 0) end)
    return okSq and sq ~= nil
end

local function executeBuddyCover(a, ally, e)
    local ax = ally.x or e.x
    local ay = ally.y or e.y
    a.targetX = KL.Util.round(ax, 1)
    a.targetY = KL.Util.round(ay, 1)
    stepToward(a, a.targetX, a.targetY, 3.2)
    if KL.Util.dist2D(a.x, a.y, ax, ay) <= 3.5 and type(ally.needs) == "table" then
        ally.needs.injury = KL.Util.clamp((ally.needs.injury or 0) - 0.04, 0, 1)
        ally.needs.fear = KL.Util.clamp((ally.needs.fear or 0) - 0.05, 0, 1)
        ally.needs.morale = KL.Util.clamp((ally.needs.morale or 0.7) + 0.03, 0, 1)
        setTacticalIntent(a, "BUDDY_COVER", ax, ay, "stabilizing injured ally " .. tostring(ally.name or ally.id))
    else
        setTacticalIntent(a, "BUDDY_COVER", ax, ay, "moving to cover injured ally " .. tostring(ally.name or ally.id))
    end
end

function Brain.buildRootTree()
    return BT.selector("Root:UtilitySelector", {
        -- Critical survival & morale-break retreat override
        makeStateBranch("FLEE", function(bb)
            local a, e = bb.agent, bb.enclave
            local tx = bb.context.threatX or (bb.squadBoard and bb.squadBoard.threatCentroidX) or e.x
            local ty = bb.context.threatY or (bb.squadBoard and bb.squadBoard.threatCentroidY) or e.y
            local tactics = KL.AITactics
            local kx, ky, kAng
            if tactics and type(tactics.computeKitePoint) == "function" then
                kx, ky, kAng = tactics.computeKitePoint(a.x, a.y, tx, ty, 12.0, bb.walkCheckFn)
                a.targetX = KL.Util.round((kx + e.x) * 0.5, 1)
                a.targetY = KL.Util.round((ky + e.y) * 0.5, 1)
            else
                local awayX = a.x + (a.x - tx)
                local awayY = a.y + (a.y - ty)
                a.targetX = KL.Util.round((awayX + e.x) * 0.5, 1)
                a.targetY = KL.Util.round((awayY + e.y) * 0.5, 1)
                kAng = 0
            end
            stepToward(a, a.targetX, a.targetY, 4.2)
            a.needs.fear = KL.Util.clamp(a.needs.fear - 0.04, 0, 1)
            a.needs.fatigue = KL.Util.clamp(a.needs.fatigue + 0.03, 0, 1)
            local reason = (bb.squadBoard and bb.squadBoard.posture == "RETREATING")
                and string.format("squad morale retreat (%+d deg)", math.floor(kAng or 0))
                or string.format("critical injury/morale retreat (%+d deg)", math.floor(kAng or 0))
            setTacticalIntent(a, "MORALE_RETREAT", a.targetX, a.targetY, reason)
            return "RUNNING"
        end, function(bb)
            local n = bb.agent.needs
            local postureRetreat = (bb.squadBoard and bb.squadBoard.posture == "RETREATING"
                and ((n.morale or 0.7) <= 0.42 or (n.injury or 0) >= 0.45))
            local moraleBreak = ((n.morale or 0.7) <= 0.18 and (bb.context.threatLevel or 0) >= 0.45)
            return bb.bestState == "FLEE"
                or (n.injury >= 0.78 and n.fear >= 0.55)
                or postureRetreat
                or moraleBreak
        end),

        makeStateBranch("COMBAT", function(bb)
            local a, e = bb.agent, bb.enclave
            local n = a.needs
            local tx = bb.context.threatX or (bb.squadBoard and bb.squadBoard.focusTargetX) or e.x
            local ty = bb.context.threatY or (bb.squadBoard and bb.squadBoard.focusTargetY) or e.y
            local tactics = KL.AITactics
            local role = bb.tacticalRole or a.tacticalRole or "POINT"

            if (n.ammoRatio or 0) < 0.22 and e.stockpile and (e.stockpile.ammo or 0) > 0 then
                executeLowAmmoResupply(a, e, bb.context)
            elseif role == "MEDIC_SUPPORT" and bb.injuredAlly ~= nil then
                executeBuddyCover(a, bb.injuredAlly, e)
            elseif tactics and type(tactics.computeKitePoint) == "function"
                and (role == "SUPPRESSOR" or role == "LOOKOUT" or a.role == "scout" or a.role == "trader")
                and KL.Util.dist2D(a.x, a.y, tx, ty) < 8.5
                and (n.ammoRatio or 0) >= 0.22 then
                local kx, ky, kAng = tactics.computeKitePoint(a.x, a.y, tx, ty, 9.0, bb.walkCheckFn)
                a.targetX = kx
                a.targetY = ky
                stepToward(a, kx, ky, 3.0)
                setTacticalIntent(a, "RANGED_KITE", kx, ky,
                    string.format("kiting close threat (%+d deg)", math.floor(kAng or 0)))
            elseif tactics and type(tactics.computeFlankPoint) == "function" and role == "FLANKER" then
                local fx, fy, fAng = tactics.computeFlankPoint(a.x, a.y, tx, ty, a.id, 7.5, bb.walkCheckFn)
                a.targetX = fx
                a.targetY = fy
                stepToward(a, fx, fy, 3.2)
                setTacticalIntent(a, "FLANK_TARGET", fx, fy,
                    string.format("flanking threat (%+d deg)", math.floor(fAng or 0)))
            else
                a.targetX = tx
                a.targetY = ty
                local intent = (role == "SUPPRESSOR") and "SUPPRESS_TARGET" or "ENGAGE_POINT"
                local reason = (role == "SUPPRESSOR") and "holding suppression lane" or "holding frontline contact"
                setTacticalIntent(a, intent, tx, ty, reason)
            end

            n.ammoRatio = KL.Util.clamp(n.ammoRatio - 0.02, 0, 1)
            n.fatigue = KL.Util.clamp(n.fatigue + 0.02, 0, 1)
            if e.stockpile.ammo > 0 then
                e.stockpile.ammo = e.stockpile.ammo - 1
            end
            return "RUNNING"
        end),

        makeStateBranch("AMBUSH", function(bb)
            local a, e = bb.agent, bb.enclave
            local n = a.needs
            local tx = bb.context.playerX or bb.context.threatX or (e.x + 12)
            local ty = bb.context.playerY or bb.context.threatY or (e.y + 12)
            local tactics = KL.AITactics

            if (n.ammoRatio or 0) < 0.22 and e.stockpile and (e.stockpile.ammo or 0) > 0 then
                executeLowAmmoResupply(a, e, bb.context)
            elseif tactics and type(tactics.computeFlankPoint) == "function" then
                local fx, fy, fAng = tactics.computeFlankPoint(a.x, a.y, tx, ty, a.id, 8.5, bb.walkCheckFn)
                a.targetX = fx
                a.targetY = fy
                stepToward(a, fx, fy, 2.6)
                setTacticalIntent(a, "FLANK_TARGET", fx, fy,
                    string.format("setting ambush flank (%+d deg)", math.floor(fAng or 0)))
            else
                a.targetX = tx
                a.targetY = ty
                setTacticalIntent(a, "FLANK_TARGET", tx, ty, "holding ambush angle")
            end
            return "RUNNING"
        end),

        makeStateBranch("REST", function(bb)
            local a, e = bb.agent, bb.enclave
            a.targetX = e.x
            a.targetY = e.y
            stepToward(a, e.x, e.y, 2.0)
            a.needs.fatigue = KL.Util.clamp(a.needs.fatigue - 0.08, 0, 1)
            a.needs.injury = KL.Util.clamp(a.needs.injury - 0.03, 0, 1)
            a.needs.morale = KL.Util.clamp(a.needs.morale + 0.03, 0, 1)
            if e.stockpile.food > 0 and a.needs.hunger > 0.35 then
                e.stockpile.food = e.stockpile.food - 1
                a.needs.hunger = KL.Util.clamp(a.needs.hunger - 0.25, 0, 1)
            end
            _comp.tryCampAmmoResupply(a, e, bb.context)
            local env = bb.env
            local isShelter = env and (env.isNight or env.isStorm)
            local reason = (env and env.isStorm) and "sheltering from storm"
                or ((env and env.isNight) and "night watch recovery" or "recovering at camp")
            setTacticalIntent(a, isShelter and "SHELTER_REST" or "REST_RECOVER", e.x, e.y, reason)
            return "SUCCESS"
        end),

        makeStateBranch("TRADE", function(bb)
            local a, e = bb.agent, bb.enclave
            a.targetX = bb.context.playerX or e.x
            a.targetY = bb.context.playerY or e.y
            stepToward(a, a.targetX, a.targetY, 1.8)
            setTacticalIntent(a, "TRADE_MEET", a.targetX, a.targetY, "meeting survivor for trade")
            return "SUCCESS"
        end),

        makeStateBranch("SCAVENGE", function(bb)
            local a, e = bb.agent, bb.enclave
            if a.isRoamer == true then
                local heading = (tonumber(a.roamHeading) or KL.Util.randFloat(0, math.pi * 2))
                    + KL.Util.randFloat(-0.9, 0.9)
                a.roamHeading = heading
                local step = KL.Util.randFloat(4.0, 12.0)
                local nx = KL.Util.round((tonumber(a.x) or 0) + math.cos(heading) * step, 1)
                local ny = KL.Util.round((tonumber(a.y) or 0) + math.sin(heading) * step, 1)
                a.targetX = nx
                a.targetY = ny
                a.roamAnchorX = nx
                a.roamAnchorY = ny
                stepToward(a, nx, ny, 2.2)
                a.needs.hunger = KL.Util.clamp(a.needs.hunger - 0.02, 0, 1)
                a.needs.fatigue = KL.Util.clamp(a.needs.fatigue + 0.01, 0, 1)
                setTacticalIntent(a, "AIMLESS_ROAM", nx, ny, "wandering the region")
                return "RUNNING"
            end
            local arch = e.archetype and Brain.ARCHETYPES[e.archetype] or nil
            local range = (arch and arch.warehouseRunner) and 110 or 45
            local loaded = isEnclaveLoadedInCell(e)
            if loaded then
                range = (arch and arch.warehouseRunner) and 18 or 14
            end
            if bb.env and (bb.env.isNight or bb.env.isStorm) then
                range = math.max(8, math.floor(range * 0.5))
            end
            if KL.Util.dist2D(a.x, a.y, a.targetX, a.targetY) < 2.5
                or (loaded and KL.Util.dist2D(e.x, e.y, a.targetX, a.targetY) > (range + 4)) then
                local rawX = KL.Util.round(e.x + KL.Util.randFloat(-range, range), 1)
                local rawY = KL.Util.round(e.y + KL.Util.randFloat(-range, range), 1)
                local rx, ry = resolveOutdoorCampTarget(e, rawX, rawY, 8)
                a.targetX = rx
                a.targetY = ry
                e.stockpile.food = e.stockpile.food + KL.Util.randInt(0, 2)
                e.stockpile.parts = e.stockpile.parts + KL.Util.randInt(0, 1)
                a.needs.hunger = KL.Util.clamp(a.needs.hunger - 0.05, 0, 1)
            else
                stepToward(a, a.targetX, a.targetY, 2.8)
            end
            a.needs.fatigue = KL.Util.clamp(a.needs.fatigue + 0.02, 0, 1)
            setTacticalIntent(a, "SCAVENGE_RUN", a.targetX, a.targetY, "scavenging sector supplies")
            return "RUNNING"
        end),

        makeStateBranch("FORTIFY", function(bb)
            local a, e = bb.agent, bb.enclave
            if (bb.tacticalRole == "MEDIC_SUPPORT") and bb.injuredAlly ~= nil then
                executeBuddyCover(a, bb.injuredAlly, e)
            else
                local lx, ly = pickLayoutWaypoint(e, "FORTIFY", bb.slotIndex, a.x, a.y, a.targetX, a.targetY)
                if lx and ly then
                    local rx, ry = resolveOutdoorCampTarget(e, lx, ly, 4)
                    a.targetX = rx
                    a.targetY = ry
                else
                    local fRange = isEnclaveLoadedInCell(e) and 7 or 10
                    local rawX = KL.Util.round(e.x + KL.Util.randFloat(-fRange, fRange), 1)
                    local rawY = KL.Util.round(e.y + KL.Util.randFloat(-fRange, fRange), 1)
                    local rx, ry = resolveOutdoorCampTarget(e, rawX, rawY, 6)
                    a.targetX = rx
                    a.targetY = ry
                end
                stepToward(a, a.targetX, a.targetY, 1.8)
                local env = bb.env
                local isShelter = env and (env.isNight or env.isStorm)
                local reason = (env and env.isStorm) and "securing camp against storm"
                    or ((env and env.isNight) and "fortifying night perimeter" or "reinforcing camp perimeter")
                setTacticalIntent(a, isShelter and "SHELTER_FORTIFY" or "FORTIFY_CAMP", a.targetX, a.targetY, reason)
            end
            e.fortificationLevel = KL.Util.clamp(e.fortificationLevel + 0.03, 0, 1)
            a.needs.morale = KL.Util.clamp(a.needs.morale + 0.02, 0, 1)
            return "SUCCESS"
        end),

        BT.action("Action:Patrol", function(bb)
            local a, e = bb.agent, bb.enclave
            a.state = "PATROL"
            if a.isRoamer == true then
                local heading = (tonumber(a.roamHeading) or KL.Util.randFloat(0, math.pi * 2))
                    + KL.Util.randFloat(-0.9, 0.9)
                a.roamHeading = heading
                local step = KL.Util.randFloat(4.0, 12.0)
                local nx = KL.Util.round((tonumber(a.x) or 0) + math.cos(heading) * step, 1)
                local ny = KL.Util.round((tonumber(a.y) or 0) + math.sin(heading) * step, 1)
                a.targetX = nx
                a.targetY = ny
                a.roamAnchorX = nx
                a.roamAnchorY = ny
                stepToward(a, nx, ny, 2.2)
                a.needs.fatigue = KL.Util.clamp(a.needs.fatigue + 0.01, 0, 1)
                setTacticalIntent(a, "AIMLESS_ROAM", nx, ny, "wandering the region")
                return "RUNNING"
            end
            local role = bb.tacticalRole or a.tacticalRole or "LOOKOUT"
            local tactics = KL.AITactics
            local loaded = isEnclaveLoadedInCell(e)

            if role == "MEDIC_SUPPORT" and bb.injuredAlly ~= nil then
                executeBuddyCover(a, bb.injuredAlly, e)
            else
                local layoutX, layoutY = nil, nil
                local tx = (bb.squadBoard and bb.squadBoard.threatCentroidX) or bb.context.threatX
                local ty = (bb.squadBoard and bb.squadBoard.threatCentroidY) or bb.context.threatY
                local hasThreat = tx and ty and (tx ~= e.x or ty ~= e.y)
                    and ((bb.context.threatLevel or 0) > 0.15 or (bb.squadBoard and (bb.squadBoard.threatCount or 0) > 0))

                if type(e.layoutMeta) == "table" then
                    if hasThreat and tactics and type(tactics.selectBestCoverPosition) == "function"
                        and type(e.layoutMeta.coverPositions) == "table" and #e.layoutMeta.coverPositions > 0 then
                        local okCov, cov = pcall(tactics.selectBestCoverPosition, a.x, a.y, tx, ty, e.layoutMeta.coverPositions, nil)
                        if okCov and type(cov) == "table" and tonumber(cov.x) and tonumber(cov.y) then
                            layoutX, layoutY = tonumber(cov.x), tonumber(cov.y)
                        end
                    end
                    if not layoutX then
                        layoutX, layoutY = pickLayoutWaypoint(e, "PATROL", bb.slotIndex, a.x, a.y, a.targetX, a.targetY)
                    end
                end

                if layoutX and layoutY then
                    local px, py = resolveOutdoorCampTarget(e, layoutX, layoutY, 4)
                    a.targetX = px
                    a.targetY = py
                    stepToward(a, px, py, 2.4)
                    local reason = (bb.env and bb.env.isStorm) and "storm perimeter watch"
                        or ((bb.env and bb.env.isNight) and "night perimeter watch" or "patrolling compound perimeter")
                    setTacticalIntent(a, "PERIMETER_WATCH", px, py, reason)
                elseif tactics and type(tactics.computePerimeterArcPoint) == "function" then
                    local r = e.radius or 24
                    if loaded then
                        r = math.min(r, 11)
                    end
                    if bb.env and (bb.env.isNight or bb.env.isStorm) then
                        r = math.min(r, loaded and 8 or 14)
                    end
                    local threatAngle = hasThreat and safeAtan2(ty - e.y, tx - e.x) or nil
                    local px, py = tactics.computePerimeterArcPoint(
                        e.x, e.y, bb.slotIndex or 1, bb.totalSlots or 1, r, threatAngle
                    )
                    px, py = resolveOutdoorCampTarget(e, px, py, 6)
                    a.targetX = px
                    a.targetY = py
                    stepToward(a, px, py, 2.4)
                    local reason = (bb.env and bb.env.isStorm) and "storm perimeter watch"
                        or ((bb.env and bb.env.isNight) and "night perimeter watch" or "holding perimeter arc")
                    setTacticalIntent(a, "PERIMETER_WATCH", px, py, reason)
                else
                    local r = e.radius or 24
                    if loaded then
                        r = math.min(r, 11)
                    end
                    if KL.Util.dist2D(a.x, a.y, a.targetX, a.targetY) < 2.0 then
                        local rawX = KL.Util.round(e.x + KL.Util.randFloat(-r, r), 1)
                        local rawY = KL.Util.round(e.y + KL.Util.randFloat(-r, r), 1)
                        local rx, ry = resolveOutdoorCampTarget(e, rawX, rawY, 6)
                        a.targetX = rx
                        a.targetY = ry
                    else
                        stepToward(a, a.targetX, a.targetY, 2.4)
                    end
                    setTacticalIntent(a, "PERIMETER_WATCH", a.targetX, a.targetY, "patrolling camp perimeter")
                end
            end
            a.needs.fatigue = KL.Util.clamp(a.needs.fatigue + 0.01, 0, 1)
            return "RUNNING"
        end),
    })
end

Brain._rootTree = Brain.buildRootTree()

function Brain.tickBehaviorTree(agent, enclave, ctx, scores, bestState)
    ensureAgentTacticalFields(agent)
    ensureEnclaveTacticalFields(enclave)

    local c = ctx or {}
    local tactics = KL.AITactics
    local tacRole = agent.tacticalRole or "LOOKOUT"
    local squadBoard = c.squadBoard
    local env = nil

    if tactics then
        if type(tactics.getAgentTacticalRole) == "function" then
            local r, b = tactics.getAgentTacticalRole(agent, enclave)
            if r then
                tacRole = r
            end
            if not squadBoard and b then
                squadBoard = b
            end
        end
        if type(tactics.getEnvironmentContext) == "function" then
            env = tactics.getEnvironmentContext(c)
        end
    end
    agent.tacticalRole = tacRole

    local injuredAlly = c.injuredAlly
    if injuredAlly == nil then
        injuredAlly = findNearestInjuredAlly(agent, enclave)
    end
    local slotIndex, totalSlots = findAgentSlotInEnclave(agent, enclave)

    local bb = {
        agent = agent,
        enclave = enclave,
        context = c,
        scores = scores or {},
        bestState = bestState or agent.state or "PATROL",
        tacticalRole = tacRole,
        squadBoard = squadBoard,
        env = env,
        injuredAlly = injuredAlly,
        slotIndex = slotIndex,
        totalSlots = totalSlots,
        walkCheckFn = c.walkCheckFn,
    }
    local btStatus, btNode = BT.run(Brain._rootTree, bb)
    agent.btNode = btNode
    return btStatus, btNode, bb
end

-------------------------------------------------------------------------------
-- Single-Agent Evaluation & World Events
-------------------------------------------------------------------------------
local function buildAgentContext(agent, enclave, players)
    local nowHour = KL.Util.getGameHours()
    local threatLevel = 0
    local threatX, threatY = enclave.x, enclave.y
    if agent.memory and (nowHour - (agent.memory.lastThreatHour or -10)) < 0.75 then
        threatLevel = 0.65
        if agent.memory.lastGunshot then
            threatX = agent.memory.lastGunshot.x or threatX
            threatY = agent.memory.lastGunshot.y or threatY
        end
    end

    local hordeHeat = 0
    if KL.HordeDirector then
        hordeHeat = KL.HordeDirector.getHeatAtWorld(agent.x, agent.y)
        if hordeHeat >= KL.HordeDirector.MIGRATION_THRESHOLD then
            threatLevel = math.max(threatLevel, KL.Util.clamp(hordeHeat / 120.0, 0.2, 0.9))
        end
    end

    local playerNear = false
    local playerX, playerY = enclave.x, enclave.y
    local playerTier = "NEUTRAL"
    local playerId = "local_player"
    local nearSubstation = false
    if KL.Infrastructure and enclave.sectorId then
        local sec = KL.Infrastructure.getSector(enclave.sectorId)
        if sec and sec.power then
            nearSubstation = KL.Util.dist2D(agent.x, agent.y, sec.power.x, sec.power.y) <= 95
        end
    end
    if type(players) == "table" then
        for i = 1, #players do
            local p = players[i]
            if p and type(p.getX) == "function" and type(p.getY) == "function" then
                local pid = KL.Util.getPlayerId(p)
                local okX, px = pcall(function() return p:getX() end)
                local okY, py = pcall(function() return p:getY() end)
                if okX and okY and type(px) == "number" and type(py) == "number" then
                    if agent.escortPlayerId == pid or KL.Util.dist2D(agent.x, agent.y, px, py) <= 45 then
                        playerNear = true
                        playerX = px
                        playerY = py
                        playerId = pid
                        playerTier = Brain.getRelationTier(enclave, pid)
                        if agent.escortPlayerId == pid then
                            break
                        end
                    end
                end
            end
        end
    end

    return {
        threatLevel = threatLevel,
        threatX = threatX,
        threatY = threatY,
        hordeHeat = hordeHeat,
        playerNear = playerNear,
        playerX = playerX,
        playerY = playerY,
        playerId = playerId,
        playerTier = playerTier,
        nearSubstation = nearSubstation,
        injuredAlly = findNearestInjuredAlly(agent, enclave),
    }
end

-------------------------------------------------------------------------------
-- Personal Affinity & Companion Recruitment / Commands (max 1 active escort)
-------------------------------------------------------------------------------
local function ensureActiveEscorts(root)
    if type(root.activeEscorts) ~= "table" then
        root.activeEscorts = {}
    end
    return root.activeEscorts
end

function Brain.getAgentAffinity(agentOrId, playerObjOrId)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return 0
    end
    ensureAgentTacticalFields(agent)
    local pid = _comp.resolvePlayerId(playerObjOrId)
    if type(agent.affinityByPlayer[pid]) == "number" then
        return KL.Util.clamp(agent.affinityByPlayer[pid], Brain.AFFINITY_MIN, Brain.AFFINITY_MAX)
    end
    local localPid = _comp.getLocalPlayerId()
    if pid == "local_player" or pid == localPid or KL.Util.tableCount(agent.affinityByPlayer) == 0 then
        return KL.Util.clamp(tonumber(agent.affinity) or 20, Brain.AFFINITY_MIN, Brain.AFFINITY_MAX)
    end
    local enc = agent.enclaveId and Brain.getEnclave(agent.enclaveId) or nil
    return KL.Util.clamp(_comp.defaultAffinityForArchetype((enc and enc.archetype) or agent.faction),
        Brain.AFFINITY_MIN, Brain.AFFINITY_MAX)
end

function Brain.adjustAgentAffinity(agentOrId, playerObjOrId, delta, reason)
    local agent = _comp.resolveAgent(agentOrId)
    if not agent then
        return 0
    end
    ensureAgentTacticalFields(agent)
    local pid = _comp.resolvePlayerId(playerObjOrId)
    local cur = Brain.getAgentAffinity(agent, pid)
    local updated = KL.Util.clamp(cur + (tonumber(delta) or 0), Brain.AFFINITY_MIN, Brain.AFFINITY_MAX)
    agent.affinityByPlayer[pid] = updated
    local localPid = _comp.getLocalPlayerId()
    if pid == "local_player" or pid == localPid or agent.affinityByPlayer[localPid] == nil then
        agent.affinity = updated
    end
    KL.Log.debug("NPC", string.format("%s affinity with %s %+d (%s) -> %.0f",
        tostring(agent.name or agent.id), pid, tonumber(delta) or 0, tostring(reason or ""), updated))
    KL.State.transmit()
    return updated
end

function Brain.getActiveEscort(playerObj)
    local root = KL.State.getRoot()
    local escorts = ensureActiveEscorts(root)
    local pid = _comp.resolvePlayerId(playerObj)
    local agentId = escorts[pid]
    if not agentId then
        return nil
    end
    local agent = root.agents[agentId]
    if not agent or agent.dead == true or agent.escortPlayerId ~= pid then
        escorts[pid] = nil
        return nil
    end
    return agent
end

function Brain.canRecruitCompanion(agentOrId, playerObj)
    local agent = _comp.resolveAgent(agentOrId)
    local threshold = Brain.RECRUIT_AFFINITY_THRESHOLD
    if not agent then
        return false, "unknown_agent", {
            affinity = 0,
            threshold = threshold,
            tier = "NEUTRAL",
            factionHostile = false,
            existingCompanion = nil,
        }
    end
    ensureAgentTacticalFields(agent)
    local enc = agent.enclaveId and Brain.getEnclave(agent.enclaveId) or nil
    local pid = _comp.resolvePlayerId(playerObj)
    local tier = enc and Brain.getRelationTier(enc, pid) or "NEUTRAL"
    local affinity = Brain.getAgentAffinity(agent, pid)
    local agentFaction = _comp.resolveAgentFaction(agent, enc)
    local factionHostile = false
    if KL.Factions and type(KL.Factions.isHostile) == "function" then
        local okH, isH = pcall(KL.Factions.isHostile, "PLAYER", agentFaction)
        if okH and isH == true then
            factionHostile = true
        end
    end
    local existing = Brain.getActiveEscort(playerObj)
    local info = {
        affinity = affinity,
        threshold = threshold,
        tier = tier,
        factionHostile = factionHostile,
        existingCompanion = existing,
        faction = agentFaction,
    }
    if agent.recruitable == false or agent.isRaider == true then
        return false, "not_recruitable", info
    end
    if tier == "HOSTILE" or factionHostile then
        return false, "hostile_faction", info
    end
    if tier == "ALLIED" or affinity >= threshold then
        return true, "eligible", info
    end
    return false, "requires_affinity_or_allied", info
end

function Brain.recruitEscort(agentId, playerObj, opts)
    local root = KL.State.getRoot()
    local agent = root.agents[agentId]
    if not agent then
        return false, "unknown_agent"
    end
    local enc = root.enclaves[agent.enclaveId]
    if not enc then
        return false, "unknown_enclave"
    end
    ensureAgentTacticalFields(agent)

    local bypassTier = false
    local forceSwap = false
    if type(opts) == "boolean" then
        bypassTier = opts
    elseif type(opts) == "table" then
        bypassTier = (opts.bypassTier == true)
        forceSwap = (opts.forceSwap == true)
    end

    local playerId = _comp.resolvePlayerId(playerObj)
    if not bypassTier then
        local eligible, reason = Brain.canRecruitCompanion(agent, playerObj)
        if not eligible then
            if reason == "hostile_faction" then
                return false, "hostile_faction"
            elseif reason == "not_recruitable" then
                return false, "not_recruitable"
            end
            return false, "requires_affinity_or_allied"
        end
    end

    local escorts = ensureActiveEscorts(root)
    local existingId = escorts[playerId]
    if existingId and existingId ~= agentId then
        local existing = root.agents[existingId]
        if existing and existing.escortPlayerId == playerId then
            if not forceSwap then
                return false, "already_has_escort", existing
            end
            Brain.dismissEscort(existing.id, playerObj)
        else
            escorts[playerId] = nil
        end
    end

    escorts[playerId] = agentId
    agent.escortPlayerId = playerId
    agent.companionMode = Brain.COMPANION_MODES.FOLLOW
    agent.companionStance = (agent.companionStance == Brain.COMPANION_STANCES.PASSIVE)
        and Brain.COMPANION_STANCES.PASSIVE or Brain.COMPANION_STANCES.AGGRESSIVE
    agent.companionWaitX = nil
    agent.companionWaitY = nil
    agent.state = "ESCORT"
    agent.btNode = "Action:Escort"
    KL.Log.info("NPC", string.format("%s joined %s as an active escort.", agent.name, playerId))
    KL.State.transmit()
    return true, agent
end

function Brain.dismissEscort(agentId, playerObj)
    local root = KL.State.getRoot()
    local agent = root.agents[agentId]
    if not agent then
        return false, "unknown_agent"
    end
    ensureAgentTacticalFields(agent)

    local escorts = ensureActiveEscorts(root)
    local playerId = _comp.resolvePlayerId(playerObj)
    if playerObj ~= nil and agent.escortPlayerId and agent.escortPlayerId ~= playerId then
        return false, "not_your_escort"
    end

    local ownerId = agent.escortPlayerId or playerId
    agent.escortPlayerId = nil
    if ownerId and escorts[ownerId] == agentId then
        escorts[ownerId] = nil
    end
    if escorts[playerId] == agentId then
        escorts[playerId] = nil
    end

    agent.companionMode = Brain.COMPANION_MODES.FOLLOW
    agent.companionWaitX = nil
    agent.companionWaitY = nil
    agent.state = "PATROL"
    agent.btNode = "Action:Patrol"
    if agent.isRoamer == true and tonumber(agent.roamAnchorX) and tonumber(agent.roamAnchorY) then
        agent.targetX = tonumber(agent.roamAnchorX)
        agent.targetY = tonumber(agent.roamAnchorY)
    else
        local enc = agent.enclaveId and root.enclaves[agent.enclaveId] or nil
        if enc and tonumber(enc.x) and tonumber(enc.y) then
            agent.targetX = tonumber(enc.x)
            agent.targetY = tonumber(enc.y)
        end
    end
    KL.Log.info("NPC", string.format("%s was dismissed from escort duty.", agent.name))
    KL.State.transmit()
    return true, agent
end

function Brain.setCompanionCommand(agentId, playerObj, cmdType, value)
    local agent = _comp.resolveAgent(agentId)
    if not agent then
        return false, "unknown_agent"
    end
    ensureAgentTacticalFields(agent)
    local playerId = _comp.resolvePlayerId(playerObj)
    if not agent.escortPlayerId then
        return false, "not_an_escort"
    end
    if playerObj ~= nil and agent.escortPlayerId ~= playerId then
        return false, "not_your_escort"
    end

    local ct = string.upper(tostring(cmdType or ""))
    local val = string.upper(tostring(value or ""))
    if ct == "MODE" then
        if val == Brain.COMPANION_MODES.FOLLOW then
            agent.companionMode = Brain.COMPANION_MODES.FOLLOW
            agent.companionWaitX = nil
            agent.companionWaitY = nil
            agent.btNode = "Action:Escort"
            setTacticalIntent(agent, "ESCORT_GUARD", agent.targetX, agent.targetY, "following survivor")
        elseif val == Brain.COMPANION_MODES.WAIT then
            local wx, wy = _comp.getLiveAgentCoords(agent)
            agent.companionMode = Brain.COMPANION_MODES.WAIT
            agent.companionWaitX = KL.Util.round(wx, 1)
            agent.companionWaitY = KL.Util.round(wy, 1)
            agent.targetX = agent.companionWaitX
            agent.targetY = agent.companionWaitY
            agent.btNode = "Action:EscortWait"
            setTacticalIntent(agent, "ESCORT_WAIT", agent.companionWaitX, agent.companionWaitY, "holding position on orders")
        else
            return false, "invalid_mode"
        end
    elseif ct == "STANCE" then
        if val == Brain.COMPANION_STANCES.AGGRESSIVE or val == Brain.COMPANION_STANCES.PASSIVE then
            agent.companionStance = val
        else
            return false, "invalid_stance"
        end
    else
        return false, "invalid_command"
    end

    KL.State.transmit()
    return true, agent
end

function Brain.shareCompanionSupplies(agentId, playerObj, direction)
    local agent = _comp.resolveAgent(agentId)
    if not agent then
        return false, "unknown_agent"
    end
    ensureAgentTacticalFields(agent)
    local playerId = _comp.resolvePlayerId(playerObj)
    if playerObj ~= nil and agent.escortPlayerId and agent.escortPlayerId ~= playerId then
        return false, "not_your_escort"
    end

    local dir = string.upper(tostring(direction or ""))
    if dir == "GIVE_MED" then
        if agent.dead == true then
            return false, "agent_dead"
        end
        local okItem = _comp.consumeOneItem(playerObj, { "Base.Bandage", "Base.RippedSheets", "Base.Disinfectant" })
        if not okItem then
            return false, "missing_med_item"
        end
        local curHp = Brain.getAgentHealth(agent)
        agent.health = KL.Util.clamp(curHp + 35, 0, 100)
        agent.needs.injury = KL.Util.clamp((agent.needs.injury or 0) - 0.35, 0, 1)
        agent.needs.morale = KL.Util.clamp((agent.needs.morale or 0.7) + 0.12, 0, 1)
        if KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function" then
            local okA, actor = pcall(KL.EnclaveWorld.getActor, agent.id)
            if okA and actor ~= nil then
                local healedActor = false
                local okB, bd = KL.Util.safeCall(actor, "getBodyDamage")
                if okB and bd ~= nil and KL.Util.hasMethod(bd, "AddGeneralHealth") then
                    KL.Util.safeCall(bd, "AddGeneralHealth", 35)
                    healedActor = true
                end
                if not healedActor and KL.Util.hasMethod(actor, "getHealth") and KL.Util.hasMethod(actor, "setHealth") then
                    local okH, rawHp = KL.Util.safeCall(actor, "getHealth")
                    if okH and type(rawHp) == "number" then
                        KL.Util.safeCall(actor, "setHealth", math.min(1.0, rawHp + 0.35))
                    end
                end
            end
        end
        local newAff = Brain.adjustAgentAffinity(agent, playerId, 8, "companion_give_med")
        return true, { direction = dir, affinity = newAff, health = agent.health, injury = agent.needs.injury, morale = agent.needs.morale }
    elseif dir == "GIVE_FOOD" then
        local okItem = _comp.consumeOneItem(playerObj, {
            "Base.TinnedBeans", "Base.PopBottle", "Base.WaterBottle", "Base.TinnedSoup", "Base.Apple",
        })
        if not okItem then
            return false, "missing_food_item"
        end
        agent.needs.hunger = KL.Util.clamp((agent.needs.hunger or 0.2) - 0.45, 0, 1)
        agent.needs.morale = KL.Util.clamp((agent.needs.morale or 0.7) + 0.08, 0, 1)
        local newAff = Brain.adjustAgentAffinity(agent, playerId, 6, "companion_give_food")
        return true, { direction = dir, affinity = newAff, hunger = agent.needs.hunger, morale = agent.needs.morale }
    elseif dir == "GIVE_AMMO" then
        local okAmmo, consumed = _comp.consumeAmmoRounds(playerObj, 12)
        if not okAmmo then
            return false, "missing_ammo_item"
        end
        local added = Brain.resupplyAgentAmmo(agent, 12)
        if KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function"
            and type(KL.EnclaveWorld.reEquipPrimaryRanged) == "function" then
            local okA, actor = pcall(KL.EnclaveWorld.getActor, agent.id)
            if okA and actor then
                pcall(KL.EnclaveWorld.reEquipPrimaryRanged, actor, agent)
            end
        end
        local newAff = Brain.adjustAgentAffinity(agent, playerId, 8, "companion_give_ammo")
        return true, {
            direction = dir,
            consumed = consumed,
            added = added,
            affinity = newAff,
            ammo = Brain.getAgentAmmoInfo(agent),
        }
    elseif dir == "TAKE_BANDAGE" then
        if (tonumber(agent.needs.morale) or 0) < 0.4 then
            return false, "low_morale"
        end
        local nowHour = KL.Util.getGameHours()
        local lastHour = tonumber(agent.lastGiveBandageHour) or -100
        if (nowHour - lastHour) >= 0 and (nowHour - lastHour) < 2.0 then
            return false, "cooldown_active"
        end
        _comp.giveItemToPlayer(playerObj, "Base.Bandage")
        agent.lastGiveBandageHour = nowHour
        KL.State.transmit()
        return true, { direction = dir, item = "Base.Bandage", affinity = Brain.getAgentAffinity(agent, playerId) }
    end
    return false, "invalid_direction"
end

function Brain.stepAgent(agent, enclave, contextOverride)
    if not agent or not enclave then
        return nil
    end
    ensureAgentTacticalFields(agent)
    ensureEnclaveTacticalFields(enclave)

    local ctx = contextOverride or buildAgentContext(agent, enclave, nil)

    -- Active escorts stay locked in ESCORT so Utility AI never overrides them
    if agent.escortPlayerId then
        agent.state = "ESCORT"
        agent.tacticalRole = agent.tacticalRole or "POINT"
        if agent.companionMode == Brain.COMPANION_MODES.WAIT then
            local wx = tonumber(agent.companionWaitX) or tonumber(agent.x) or 0
            local wy = tonumber(agent.companionWaitY) or tonumber(agent.y) or 0
            agent.companionWaitX = wx
            agent.companionWaitY = wy
            agent.targetX = KL.Util.round(wx, 1)
            agent.targetY = KL.Util.round(wy, 1)
            agent.btNode = "Action:EscortWait"
            setTacticalIntent(agent, "ESCORT_WAIT", agent.targetX, agent.targetY, "holding position on orders")
        else
            agent.btNode = "Action:Escort"
            if ctx.playerNear and ctx.playerX and ctx.playerY then
                agent.targetX = KL.Util.round(ctx.playerX, 1)
                agent.targetY = KL.Util.round(ctx.playerY, 1)
            end
            setTacticalIntent(agent, "ESCORT_GUARD", agent.targetX, agent.targetY, "escorting allied survivor")
        end
        agent.needs.morale = KL.Util.clamp((agent.needs.morale or 0.7) + 0.002, 0, 1)
        agent.memory.lastDecisionHour = KL.Util.getGameHours()
        return {
            state = "ESCORT",
            btNode = agent.btNode,
            btStatus = "RUNNING",
            scores = agent.lastScores or {},
            tacticalRole = agent.tacticalRole,
            tacticalIntent = agent.tacticalIntent,
        }
    end

    -- Gradual physiological drift
    agent.needs.hunger = KL.Util.clamp((agent.needs.hunger or 0.2) + 0.015, 0, 1)
    agent.needs.fear = KL.Util.clamp((agent.needs.fear or 0.05) * 0.92 + (ctx.threatLevel or 0) * 0.14, 0, 1)
    if KL.Infrastructure and enclave.sectorId then
        if KL.Infrastructure.isPowerOnline(enclave.sectorId) then
            agent.needs.morale = KL.Util.clamp((agent.needs.morale or 0.7) + 0.005, 0, 1)
        end
    end

    local scores, bestState = Brain.evaluateUtilities(agent, enclave, ctx)
    agent.lastScores = scores

    local btStatus, btNode = Brain.tickBehaviorTree(agent, enclave, ctx, scores, bestState)
    agent.memory.lastDecisionHour = KL.Util.getGameHours()

    if agent.isRoamer == true and (agent.state == "PATROL" or agent.state == "SCAVENGE") then
        agent.tacticalIntent = "AIMLESS_ROAM"
        agent.tacticalReason = "wandering the region"
    end

    if KL.Dialogue and type(KL.Dialogue.getLine) == "function" then
        local line = KL.Dialogue.getLine(agent, enclave, ctx.playerId or "local_player", false)
        agent.lastSpeech = line
    end

    return {
        state = agent.state,
        btNode = btNode,
        btStatus = btStatus,
        scores = scores,
        tacticalRole = agent.tacticalRole,
        tacticalIntent = agent.tacticalIntent,
        tacticalTargetX = agent.tacticalTargetX,
        tacticalTargetY = agent.tacticalTargetY,
        tacticalReason = agent.tacticalReason,
    }
end

function Brain.tickStaggered(batchSize, players)
    local root = KL.State.getRoot()
    local ids = KL.Util.sortedKeys(root.agents)
    local total = #ids
    if total == 0 then
        return 0
    end

    local maxBatch = math.max(1, tonumber(batchSize) or 10)
    local startIdx = _tickCursor
    if startIdx > total then
        startIdx = 1
    end

    local updatedBoards = {}
    local stepped = 0
    while stepped < maxBatch and stepped < total do
        local idx = ((startIdx + stepped - 1) % total) + 1
        local agent = root.agents[ids[idx]]
        if agent then
            local enc = root.enclaves[agent.enclaveId]
            if enc then
                local ctx = buildAgentContext(agent, enc, players)
                if KL.AITactics and type(KL.AITactics.updateSquadBoard) == "function" and not updatedBoards[enc.id] then
                    ctx.squadBoard = KL.AITactics.updateSquadBoard(enc, root.agents, {
                        threatLevel = ctx.threatLevel,
                        threatX = ctx.threatX,
                        threatY = ctx.threatY,
                        hordeHeat = ctx.hordeHeat,
                        hostilePlayerNear = (ctx.playerNear and ctx.playerTier == "HOSTILE"),
                    })
                    updatedBoards[enc.id] = ctx.squadBoard
                elseif updatedBoards[enc.id] then
                    ctx.squadBoard = updatedBoards[enc.id]
                end
                Brain.stepAgent(agent, enc, ctx)
            end
        end
        stepped = stepped + 1
    end
    _tickCursor = ((startIdx + stepped - 1) % total) + 1
    return stepped
end

function Brain.onGunshotHeard(x, y, radius, shooterId)
    local r = tonumber(radius) or 180
    local nowHour = KL.Util.getGameHours()
    local agents = Brain.getAgents()
    local enclaves = Brain.getEnclaves()
    local alerted = 0
    local reportedEncs = {}
    local memoryEncs = {}
    for _, agent in pairs(agents) do
        local d = KL.Util.dist2D(agent.x, agent.y, x, y)
        if d <= r then
            ensureAgentTacticalFields(agent)
            agent.memory.lastGunshot = { x = x, y = y, hour = nowHour }
            agent.memory.lastThreatHour = nowHour
            agent.needs.fear = KL.Util.clamp(agent.needs.fear + 0.18, 0, 1)
            if KL.AITactics and type(KL.AITactics.reportCampThreat) == "function"
                and agent.enclaveId and not reportedEncs[agent.enclaveId] then
                reportedEncs[agent.enclaveId] = true
                KL.AITactics.reportCampThreat(agent.enclaveId, x, y, 1, shooterId ~= nil)
            end
            if shooterId and d <= 35 then
                agent.memory.grudges[shooterId] = (agent.memory.grudges[shooterId] or 0) + 1
                Brain.adjustRelationship(agent.enclaveId, shooterId, -6, "gunfire_near_camp")
                if KL.AITactics and type(KL.AITactics.recordMemoryEvent) == "function"
                    and agent.enclaveId and enclaves[agent.enclaveId] and not memoryEncs[agent.enclaveId] then
                    memoryEncs[agent.enclaveId] = true
                    KL.AITactics.recordMemoryEvent(enclaves[agent.enclaveId], "fired_near_camp", shooterId, 1.0, {
                        x = x,
                        y = y,
                    })
                end
            end
            alerted = alerted + 1
        end
    end
    if alerted > 0 then
        KL.Log.debug("NPC", string.format("Gunshot alerted %d enclave agents.", alerted))
    end
    return alerted
end

function Brain.onHordeAlert(sectorId, heatScore, hx, hy)
    local enclaves = Brain.getEnclaves()
    local agents = Brain.getAgents()
    local nowHour = KL.Util.getGameHours()
    for _, enc in pairs(enclaves) do
        if enc.sectorId == sectorId or KL.Util.dist2D(enc.x, enc.y, hx, hy) <= 220 then
            if KL.AITactics and type(KL.AITactics.reportCampThreat) == "function" and (tonumber(heatScore) or 0) >= 28 then
                local estCount = math.max(1, math.floor((tonumber(heatScore) or 28) / 25))
                KL.AITactics.reportCampThreat(enc.id, hx, hy, estCount, false)
            end
            for i = 1, #enc.memberIds do
                local a = agents[enc.memberIds[i]]
                if a then
                    a.needs.fear = KL.Util.clamp(a.needs.fear + KL.Util.clamp(heatScore / 500, 0.05, 0.2), 0, 1)
                    a.memory.lastThreatHour = nowHour
                end
            end
        end
    end
end

function Brain.onUtilityRestored(sectorId, utilityType, x, y)
    local enclaves = Brain.getEnclaves()
    local agents = Brain.getAgents()
    for encId, enc in pairs(enclaves) do
        if enc.sectorId == sectorId then
            local arch = enc.archetype and Brain.ARCHETYPES[enc.archetype] or nil
            local bonus = (arch and arch.repairRepBonus) or 12
            Brain.adjustRelationship(encId, "local_player", bonus, "restored_" .. utilityType)
            if KL.AITactics and type(KL.AITactics.recordMemoryEvent) == "function" then
                KL.AITactics.recordMemoryEvent(enc, "restored_grid", "local_player", 1.0, {
                    x = x,
                    y = y,
                    note = tostring(utilityType),
                })
            end
            for i = 1, #enc.memberIds do
                local a = agents[enc.memberIds[i]]
                if a then
                    a.needs.morale = KL.Util.clamp(a.needs.morale + 0.15, 0, 1)
                end
            end
            if enc.activeRequest and enc.activeRequest.kind == "REPAIR_UTILITY" and enc.activeRequest.utilityType == utilityType then
                Brain.fulfillServiceRequest(encId, nil, true)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Physical Service Requests (Emergent Camp Needs)
-------------------------------------------------------------------------------
function Brain.getArchetypeLabel(enclave)
    local key = enclave and enclave.archetype or "SCAVENGER"
    local arch = Brain.ARCHETYPES[key]
    return arch and arch.label or "Survivors"
end

function Brain.refreshServiceRequest(enclave)
    if not enclave then
        return nil
    end
    if type(enclave.unlockedPerks) ~= "table" then
        enclave.unlockedPerks = { ammoTrade = false, cheapParts = false }
    end
    if enclave.activeRequest and enclave.activeRequest.completed then
        if KL.Util.getGameHours() < (tonumber(enclave.nextRequestAfterHour) or 0) then
            return enclave.activeRequest
        end
    end

    if enclave.activeRequest and not enclave.activeRequest.completed then
        -- Auto-check physical world completion
        local req = enclave.activeRequest
        if req.kind == "REPAIR_UTILITY" and KL.Infrastructure then
            local on = (req.utilityType == "water")
                and KL.Infrastructure.isWaterOnline(enclave.sectorId)
                or KL.Infrastructure.isPowerOnline(enclave.sectorId)
            if on then
                Brain.fulfillServiceRequest(enclave.id, nil, true)
                return enclave.activeRequest
            end
        elseif req.kind == "CLEAR_HORDE" and KL.HordeDirector then
            local h = KL.HordeDirector.getHeatAtWorld(enclave.x, enclave.y)
            if h < 20 then
                Brain.fulfillServiceRequest(enclave.id, nil, true)
                return enclave.activeRequest
            end
        end
        return enclave.activeRequest
    end

    local sec = KL.Infrastructure and KL.Infrastructure.getSector(enclave.sectorId) or nil
    local secName = sec and sec.name or enclave.sectorId or "this sector"
    local campHeat = KL.HordeDirector and KL.HordeDirector.getHeatAtWorld(enclave.x, enclave.y) or 0

    if campHeat >= (KL.HordeDirector and KL.HordeDirector.MIGRATION_THRESHOLD or 28) then
        enclave.activeRequest = {
            kind = "CLEAR_HORDE",
            summary = string.format("Horde heat is peaking near %s - lure or clear it below 20.", enclave.name),
            reward = "ammo_and_trust",
            trustBonus = 25,
            completed = false,
        }
    elseif sec and (sec.water.status == "OFFLINE" or sec.water.status == "DEGRADED") and enclave.archetype == "TECHNOCRAT" then
        enclave.activeRequest = {
            kind = "REPAIR_UTILITY",
            utilityType = "water",
            itemType = "KnoxLegacy.KL_IndustrialPumpSeal",
            itemCount = 2,
            summary = string.format("Water Pump in %s is at %.0f%% - fix it or bring 2 Pump Seals to unlock ammo trade.",
                secName, sec.water.integrity or 0),
            reward = "ammo_trade",
            trustBonus = 25,
            completed = false,
        }
    elseif sec and (sec.power.status == "OFFLINE" or sec.power.status == "DEGRADED") then
        enclave.activeRequest = {
            kind = "REPAIR_UTILITY",
            utilityType = "power",
            itemType = "KnoxLegacy.KL_GridControlRelay",
            itemCount = 2,
            summary = string.format("Substation in %s is at %.0f%% - restore power or bring 2 Control Relays to unlock ammo trade.",
                secName, sec.power.integrity or 0),
            reward = "ammo_trade",
            trustBonus = 25,
            completed = false,
        }
    elseif (enclave.stockpile.food or 0) <= 5 or (enclave.stockpile.parts or 0) <= 2 then
        enclave.activeRequest = {
            kind = "RESUPPLY_CAMP",
            itemType = "Base.TinnedBeans",
            itemCount = 2,
            summary = string.format("%s is running low on supplies - bring 2 canned goods or parts for discounted trade.",
                enclave.name),
            reward = "cheap_parts",
            trustBonus = 18,
            completed = false,
        }
    else
        enclave.activeRequest = {
            kind = "RESUPPLY_CAMP",
            itemType = "KnoxLegacy.KL_IndustrialPipeClamp",
            itemCount = 1,
            summary = string.format("%s needs a spare Pipe Clamp to reinforce camp plumbing.", enclave.name),
            reward = "cheap_parts",
            trustBonus = 15,
            completed = false,
        }
    end
    return enclave.activeRequest
end

function Brain.refreshAllRequests()
    local enclaves = Brain.getEnclaves()
    for _, enc in pairs(enclaves) do
        Brain.refreshServiceRequest(enc)
    end
end

function Brain.fulfillServiceRequest(enclaveId, playerObj, bypassItems)
    local enc = Brain.getEnclave(enclaveId)
    if not enc or not enc.activeRequest or enc.activeRequest.completed then
        return false, "no_active_request"
    end
    local req = enc.activeRequest
    local playerId = KL.Util.getPlayerId(playerObj)

    if not bypassItems and req.kind == "CLEAR_HORDE" and KL.HordeDirector then
        local h = KL.HordeDirector.getHeatAtWorld(enc.x, enc.y)
        if h >= 20 then
            return false, string.format("heat_still_high:%.0f/20", h)
        end
    end

    if not bypassItems and req.itemType and playerObj and type(playerObj.getInventory) == "function" then
        local okInv, inv = pcall(function() return playerObj:getInventory() end)
        if okInv and inv then
            local have = 0
            if type(inv.getCountTypeRecurse) == "function" then
                local okC, c = pcall(function() return inv:getCountTypeRecurse(req.itemType) end)
                if okC and type(c) == "number" then have = c end
            end
            if have < (req.itemCount or 1) then
                return false, "missing_items:" .. tostring(req.itemType)
            end
            for _ = 1, (req.itemCount or 1) do
                if type(inv.getFirstTypeRecurse) == "function" then
                    local okIt, it = pcall(function() return inv:getFirstTypeRecurse(req.itemType) end)
                    if okIt and it and type(it.getContainer) == "function" then
                        local okCont, cont = pcall(function() return it:getContainer() end)
                        if okCont and cont and type(cont.Remove) == "function" then
                            pcall(function() cont:Remove(it) end)
                        end
                    end
                end
            end
        end
    end

    req.completed = true
    enc.nextRequestAfterHour = KL.Util.getGameHours() + 4.0
    if type(enc.unlockedPerks) ~= "table" then
        enc.unlockedPerks = { ammoTrade = false, cheapParts = false }
    end
    local invReward = nil
    if req.reward == "ammo_trade" then
        enc.unlockedPerks.ammoTrade = true
        invReward = "Base.Bullets9mmBox"
    elseif req.reward == "cheap_parts" then
        enc.unlockedPerks.cheapParts = true
        invReward = "KnoxLegacy.KL_GridControlRelay"
    elseif req.reward == "ammo_and_trust" then
        enc.unlockedPerks.ammoTrade = true
        enc.stockpile.ammo = (enc.stockpile.ammo or 0) + 12
        invReward = "Base.Bullets9mmBox"
    end
    if invReward and playerObj and type(playerObj.getInventory) == "function" then
        local okInv, inv = pcall(function() return playerObj:getInventory() end)
        if okInv and inv and type(inv.AddItem) == "function" then
            pcall(function() inv:AddItem(invReward) end)
        end
    end
    enc.stockpile.parts = (enc.stockpile.parts or 0) + 2
    Brain.adjustRelationship(enclaveId, playerId, req.trustBonus or 20, "fulfilled_request")
    if type(enc.memberIds) == "table" then
        for i = 1, #enc.memberIds do
            Brain.adjustAgentAffinity(enc.memberIds[i], playerId, 15, "fulfilled_request")
        end
    end
    if KL.AITactics and type(KL.AITactics.recordMemoryEvent) == "function" then
        KL.AITactics.recordMemoryEvent(enc, "healed_or_traded", playerId, 1.0, {
            note = tostring(req.kind),
        })
    end
    if KL.Milestones then
        KL.Milestones.increment("requestsCompleted", 1)
    end
    if KL.Radio then
        KL.Radio.broadcast("ENCLAVE", string.format("%s thanks survivors for fulfilling their request (%s).",
            enc.name, tostring(req.kind)), enc.sectorId, { x = enc.x, y = enc.y })
    end
    KL.Log.info("NPC", string.format("Service request completed for %s (%s)", enc.name, tostring(req.kind)))
    KL.State.transmit()
    return true, req.reward
end

-------------------------------------------------------------------------------
-- Inter-Enclave Faction Skirmishes & Thriving-Camp Growth
-------------------------------------------------------------------------------
local function areSectorsNear(secA, secB)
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
    local neighbors = adj[secA]
    if type(neighbors) == "table" then
        for i = 1, #neighbors do
            if neighbors[i] == secB then
                return true
            end
        end
    end
    local neighborsB = adj[secB]
    if type(neighborsB) == "table" then
        for i = 1, #neighborsB do
            if neighborsB[i] == secA then
                return true
            end
        end
    end
    return false
end

local function averageEnclaveMorale(enc, agents)
    if not enc or type(enc.memberIds) ~= "table" or #enc.memberIds == 0 then
        return 0
    end
    local sum = 0
    local cnt = 0
    for i = 1, #enc.memberIds do
        local a = agents[enc.memberIds[i]]
        if a and a.needs then
            sum = sum + (tonumber(a.needs.morale) or 0.7)
            cnt = cnt + 1
        end
    end
    if cnt == 0 then
        return 0
    end
    return sum / cnt
end

function Brain.tickFactionEvents(deltaHours, forceEvent)
    local root = KL.State.getRoot()
    local enclaves = root.enclaves or {}
    local agents = root.agents or {}
    local nowHour = KL.Util.getGameHours()
    local _ = math.max(0, tonumber(deltaHours) or 0)

    local skirmishes = 0
    local growth = 0
    local changed = false

    -- 1. Periodic inter-enclave faction skirmishes (driven by KL.Factions matrix)
    local lastSkirmish = tonumber(root.lastSkirmishHour) or -100
    local canSkirmish = (forceEvent == true) or ((nowHour - lastSkirmish) >= 6.0 and KL.Util.randFloat(0, 1) <= 0.35)
    if canSkirmish then
        local ids = KL.Util.sortedKeys(enclaves)
        local hasFactionMatrix = (KL.Factions ~= nil and type(KL.Factions.isHostile) == "function")
        local attacker, target = nil, nil
        for i = 1, #ids do
            local e1 = enclaves[ids[i]]
            if e1 then
                local f1 = _comp.resolveEnclaveFaction(e1)
                for j = 1, #ids do
                    if i ~= j then
                        local e2 = enclaves[ids[j]]
                        if e2 and areSectorsNear(e1.sectorId, e2.sectorId) then
                            local f2 = _comp.resolveEnclaveFaction(e2)
                            local pairHostile = false
                            if hasFactionMatrix then
                                if f1 ~= f2 then
                                    local okH, isH = pcall(KL.Factions.isHostile, f1, f2)
                                    pairHostile = (okH and isH == true)
                                end
                            else
                                pairHostile = (e1.archetype == "HOARDER"
                                    and (e2.archetype == "SCAVENGER" or e2.archetype == "TECHNOCRAT"))
                            end
                            if pairHostile then
                                attacker = e1
                                target = e2
                                break
                            end
                        end
                    end
                end
            end
            if attacker and target then
                break
            end
        end

        if attacker and target then
            attacker.stockpile = attacker.stockpile or { food = 0, parts = 0, ammo = 0 }
            target.stockpile = target.stockpile or { food = 0, parts = 0, ammo = 0 }
            attacker.stockpile.ammo = math.max(0, (attacker.stockpile.ammo or 0) - 3)
            target.stockpile.ammo = math.max(0, (target.stockpile.ammo or 0) - 2)
            target.fortificationLevel = KL.Util.clamp((target.fortificationLevel or 0.45) - 0.05, 0, 1)

            if KL.HordeDirector and type(KL.HordeDirector.addHeat) == "function" then
                KL.HordeDirector.addHeat(target.x, target.y, 24, "faction_skirmish", 0)
            end
            if KL.Radio and type(KL.Radio.broadcast) == "function" then
                KL.Radio.broadcast("SKIRMISH",
                    string.format("Skirmish reported: %s raiders hit %s perimeter.", attacker.name, target.name),
                    target.sectorId, { x = target.x, y = target.y })
            end
            if KL.Milestones and type(KL.Milestones.increment) == "function" then
                KL.Milestones.increment("skirmishesLogged", 1)
            end
            root.lastSkirmishHour = nowHour
            skirmishes = skirmishes + 1
            changed = true
            KL.Log.info("NPC", string.format("Faction skirmish: %s vs %s", attacker.name, target.name))
        end
    end

    -- 2. Thriving-camp growth for FRIENDLY/ALLIED camps in ONLINE powered sectors
    local encIds = KL.Util.sortedKeys(enclaves)
    for i = 1, #encIds do
        local enc = enclaves[encIds[i]]
        if enc and type(enc.memberIds) == "table" then
            local tier = Brain.getRelationTier(enc, "local_player")
            local isTrusted = (tier == "FRIENDLY" or tier == "ALLIED")
            local powerOn = KL.Infrastructure and KL.Infrastructure.isPowerOnline(enc.sectorId)
            local food = (enc.stockpile and tonumber(enc.stockpile.food)) or 0
            local morale = averageEnclaveMorale(enc, agents)
            local lastGrowth = tonumber(enc.lastGrowthHour) or -100
            local ready = (forceEvent == true) or ((nowHour - lastGrowth) >= 8.0)

            if isTrusted and powerOn and morale >= 0.70 and food >= 6 and ready then
                enc.fortificationLevel = KL.Util.clamp((enc.fortificationLevel or 0.45) + 0.02, 0, 1)
                local recruited = nil
                if #enc.memberIds < 6 then
                    recruited = Brain.createAgent(enc)
                    if recruited and KL.Radio and type(KL.Radio.broadcast) == "function" then
                        KL.Radio.broadcast("ENCLAVE",
                            string.format("%s welcomed newcomer %s as camp morale stays high.", enc.name, recruited.name),
                            enc.sectorId, { x = enc.x, y = enc.y })
                    end
                end
                enc.lastGrowthHour = nowHour
                growth = growth + 1
                changed = true
            end
        end
    end

    if changed then
        KL.State.transmit()
    end
    return skirmishes + growth, { skirmishes = skirmishes, growth = growth }
end

local function shuffleArray(arr)
    for i = #arr, 2, -1 do
        local j = KL.Util.randInt(1, i)
        arr[i], arr[j] = arr[j], arr[i]
    end
    return arr
end

local function pickRandomSectorCoords(sec, usedPoints, minSep, inset, minUtilDist)
    local pad = tonumber(inset) or 120
    local sep = tonumber(minSep) or 220
    local utilSep = tonumber(minUtilDist) or 45
    local b = sec and sec.bounds or nil
    if type(b) == "table" and tonumber(b.x1) and tonumber(b.x2) and tonumber(b.y1) and tonumber(b.y2) then
        local x1 = math.min(tonumber(b.x1), tonumber(b.x2)) + pad
        local x2 = math.max(tonumber(b.x1), tonumber(b.x2)) - pad
        local y1 = math.min(tonumber(b.y1), tonumber(b.y2)) + pad
        local y2 = math.max(tonumber(b.y1), tonumber(b.y2)) - pad
        if x2 <= x1 then
            x1, x2 = tonumber(b.x1), tonumber(b.x2)
        end
        if y2 <= y1 then
            y1, y2 = tonumber(b.y1), tonumber(b.y2)
        end
        for _ = 1, 12 do
            local cx = math.floor(KL.Util.randFloat(x1, x2))
            local cy = math.floor(KL.Util.randFloat(y1, y2))
            local ok = true
            if sec.power and utilSep > 0 and KL.Util.dist2D(cx, cy, sec.power.x, sec.power.y) < utilSep then
                ok = false
            end
            if ok and sec.water and utilSep > 0 and KL.Util.dist2D(cx, cy, sec.water.x, sec.water.y) < utilSep then
                ok = false
            end
            if ok and type(usedPoints) == "table" then
                for i = 1, #usedPoints do
                    local pt = usedPoints[i]
                    if KL.Util.dist2D(cx, cy, pt.x, pt.y) < sep then
                        ok = false
                        break
                    end
                end
            end
            if ok then
                return cx, cy
            end
        end
    end
    local baseX = (sec and sec.power and tonumber(sec.power.x)) or 10618
    local baseY = (sec and sec.power and tonumber(sec.power.y)) or 9312
    local ang = KL.Util.randFloat(0, math.pi * 2)
    local dist = KL.Util.randFloat(60, 140)
    return math.floor(baseX + math.cos(ang) * dist), math.floor(baseY + math.sin(ang) * dist)
end

function Brain.getRoamers()
    local root = KL.State.getRoot()
    local agents = root and root.agents or {}
    local out = {}
    local ids = KL.Util.sortedKeys(agents)
    for i = 1, #ids do
        local a = agents[ids[i]]
        if a and a.isRoamer == true then
            out[#out + 1] = a
        end
    end
    return out
end

function Brain.spawnRoamingSurvivor(x, y, opts)
    local o = opts or {}
    local root = KL.State.getRoot()
    local enclaves = root.enclaves or {}
    local enc = nil
    if o.enclaveId then
        enc = enclaves[o.enclaveId]
    end
    if not enc then
        local encIds = KL.Util.sortedKeys(enclaves)
        if #encIds == 0 then
            return nil, "no_enclaves"
        end
        if o.preferArchetype then
            local matching = {}
            for i = 1, #encIds do
                local cand = enclaves[encIds[i]]
                if cand and cand.archetype == o.preferArchetype then
                    matching[#matching + 1] = cand
                end
            end
            if #matching > 0 then
                enc = matching[KL.Util.randInt(1, #matching)]
            end
        end
        if not enc then
            enc = enclaves[encIds[KL.Util.randInt(1, #encIds)]]
        end
    end
    if not enc then
        return nil, "no_enclaves"
    end

    local wx, wy = tonumber(x), tonumber(y)
    if not wx or not wy then
        local sectors = KL.Infrastructure and KL.Infrastructure.getSectors() or {}
        local secIds = KL.Util.sortedKeys(sectors)
        local sec = nil
        if o.sectorId and sectors[o.sectorId] then
            sec = sectors[o.sectorId]
        elseif #secIds > 0 then
            sec = sectors[secIds[KL.Util.randInt(1, #secIds)]]
        end
        wx, wy = pickRandomSectorCoords(sec, nil, 0, 120, 40)
    end

    local role = o.role
    if not role then
        local roamerRoles = { "scout", "scavenger", "guard", "trader" }
        role = roamerRoles[KL.Util.randInt(1, #roamerRoles)]
    end

    local agent = Brain.createAgent(enc, {
        x = wx,
        y = wy,
        name = o.name,
        role = role,
        isRoamer = true,
        roamRadius = o.roamRadius or 48,
        tacticalRole = o.tacticalRole or "SCOUT",
    })
    KL.Log.info("NPC", string.format("Spawned roaming %s survivor %s (%s) at (%.0f, %.0f)",
        tostring(enc.archetype or "SCAVENGER"), agent.name, agent.role, wx, wy))
    if not o.silent then
        KL.State.transmit()
    end
    return agent
end

function Brain.seedRoamingSurvivors(count, opts)
    local o = opts or {}
    local existing = Brain.getRoamers()
    if #existing > 0 and not o.force then
        return 0
    end
    local enclaves = Brain.getEnclaves()
    local encIds = KL.Util.sortedKeys(enclaves)
    if #encIds == 0 then
        return 0
    end

    local freq = tonumber(KL.Config.get("EnclaveFrequency")) or 3
    local target = tonumber(count) or math.max(4, math.min(10, freq * 2))
    if target <= 0 then
        return 0
    end

    local sectors = KL.Infrastructure and KL.Infrastructure.getSectors() or {}
    local secIds = shuffleArray(KL.Util.sortedKeys(sectors))
    local usedPoints = {}
    for _, enc in pairs(enclaves) do
        usedPoints[#usedPoints + 1] = { x = enc.x, y = enc.y }
    end

    local spawned = 0
    for i = 1, target do
        local sec = (#secIds > 0) and sectors[secIds[((i - 1) % #secIds) + 1]] or nil
        local wx, wy = pickRandomSectorCoords(sec, usedPoints, 180, 120, 40)
        local encId = encIds[((i - 1) % #encIds) + 1]
        local agent = Brain.spawnRoamingSurvivor(wx, wy, {
            enclaveId = encId,
            silent = true,
        })
        if agent then
            usedPoints[#usedPoints + 1] = { x = wx, y = wy }
            spawned = spawned + 1
        end
    end
    if spawned > 0 then
        KL.State.transmit()
    end
    return spawned
end

function Brain.seedInitialEnclaves()
    local root = KL.State.getRoot()
    if KL.Util.tableCount(root.enclaves) > 0 then
        return 0
    end
    local freq = tonumber(KL.Config.get("EnclaveFrequency")) or 3
    local maxEnc = tonumber(KL.Config.get("MaxActiveEnclaves")) or 8
    local target = math.min(maxEnc, freq + 1)
    if target <= 0 then
        return 0
    end

    local sectors = KL.Infrastructure and KL.Infrastructure.getSectors() or {}
    local secIds = shuffleArray(KL.Util.sortedKeys(sectors))
    local usedPoints = {}
    local spawned = 0
    for i = 1, math.min(target, #secIds) do
        local sec = sectors[secIds[i]]
        if sec then
            local wx, wy = pickRandomSectorCoords(sec, usedPoints, 220, 120, 45)
            local enc = Brain.spawnEnclave(wx, wy, {
                sectorId = sec.id,
            })
            if enc then
                usedPoints[#usedPoints + 1] = { x = wx, y = wy }
                spawned = spawned + 1
            end
        end
    end
    return spawned
end

return Brain
