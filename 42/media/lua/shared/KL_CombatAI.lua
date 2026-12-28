-- KL_CombatAI.lua
-- Bidirectional Zombie vs. NPC combat AI, weapon profiles, low-cover-aware
-- line of sight, priority target acquisition, anti-wall-stare recovery, and
-- staggered zombie aggro/melee engagement for Knox Legacy.
-- Author: KnoxLegacyDev

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.CombatAI = KnoxLegacy.CombatAI or {}

local KL = KnoxLegacy
local Combat = KL.CombatAI

if not KL.Factions and type(require) == "function" then
    pcall(require, "KL_Factions")
end

-------------------------------------------------------------------------------
-- Public Constants & Weapon Profiles
-------------------------------------------------------------------------------
Combat.LOS_BLOCKED_THRESHOLD = 6
Combat.BLACKLIST_DURATION_TICKS = 180
Combat.DEFAULT_TICK_INTERVAL = 6
Combat.DEFAULT_AGGRO_RANGE = 22.0
Combat.DEFAULT_PLAYER_PRIORITY_RANGE = 7.0
Combat.DEFAULT_PLAYER_CLOSER_MARGIN = 3.0
Combat.DEFAULT_Z_PATH_THROTTLE_TICKS = 18
Combat.DEFAULT_Z_MELEE_RANGE = 1.45
Combat.DEFAULT_Z_MELEE_COOLDOWN_TICKS = 48
Combat.DEFAULT_Z_MELEE_HEALTH_DMG = 12.0
Combat.DEFAULT_Z_MELEE_INJURY_DELTA = 0.06
Combat.DEFAULT_FRIENDLY_HEALTH_FLOOR = 0.0
Combat.RANGED_KITE_TRIGGER_DIST = 3.2
Combat.RANGED_KITE_DESIRED_DIST = 7.0
Combat.AMMO_SHOT_COST = 0.015
Combat.SELF_DEFENSE_WINDOW_MS = 6000
Combat.SELF_DEFENSE_WINDOW_HOURS = 0.25
Combat.SELF_DEFENSE_WINDOW_TICKS = 360
Combat.COMBAT_ASSIST_AFFINITY_DELTA = 4
Combat.COMBAT_ASSIST_COOLDOWN_HOURS = 0.15
Combat.COMBAT_ASSIST_COOLDOWN_MS = 15000
Combat._lastTargetMeta = Combat._lastTargetMeta or {}

Combat.WEAPON_PROFILES = {
    Shotgun = {
        name = "Shotgun",
        ranged = true,
        damage = 0.65,
        cooldownTicks = 65,
        range = 9.0,
        chaseRange = 14.0,
        magSize = 4,
        reloadTicks = 195,
        knockback = 1.35,
        soundRadius = 90,
        soundName = "JS2000ShotgunShoot",
    },
    AssaultRifle = {
        name = "AssaultRifle",
        ranged = true,
        damage = 0.42,
        cooldownTicks = 28,
        range = 14.0,
        chaseRange = 18.0,
        magSize = 15,
        reloadTicks = 175,
        knockback = 0.65,
        soundRadius = 85,
        soundName = "M16Shoot",
    },
    HuntingRifle = {
        name = "HuntingRifle",
        ranged = true,
        damage = 0.75,
        cooldownTicks = 75,
        range = 16.0,
        chaseRange = 20.0,
        magSize = 5,
        reloadTicks = 180,
        knockback = 0.95,
        soundRadius = 95,
        soundName = "MSR788Shoot",
    },
    Pistol = {
        name = "Pistol",
        ranged = true,
        damage = 0.38,
        cooldownTicks = 38,
        range = 12.0,
        chaseRange = 16.0,
        magSize = 8,
        reloadTicks = 140,
        knockback = 0.55,
        soundRadius = 65,
        soundName = "M9Shoot",
    },
    Axe = {
        name = "Axe",
        ranged = false,
        damage = 0.55,
        cooldownTicks = 30,
        range = 1.95,
        chaseRange = 10.0,
        magSize = 0,
        reloadTicks = 0,
        knockback = 0.90,
        soundRadius = 8,
        soundName = "AxeSwing",
    },
    BaseballBat = {
        name = "BaseballBat",
        ranged = false,
        damage = 0.42,
        cooldownTicks = 26,
        range = 1.95,
        chaseRange = 10.0,
        magSize = 0,
        reloadTicks = 0,
        knockback = 1.05,
        soundRadius = 8,
        soundName = "BaseballBatSwing",
    },
    Crowbar = {
        name = "Crowbar",
        ranged = false,
        damage = 0.40,
        cooldownTicks = 25,
        range = 1.85,
        chaseRange = 10.0,
        magSize = 0,
        reloadTicks = 0,
        knockback = 0.85,
        soundRadius = 8,
        soundName = "CrowbarSwing",
    },
    PipeWrench = {
        name = "PipeWrench",
        ranged = false,
        damage = 0.40,
        cooldownTicks = 25,
        range = 1.85,
        chaseRange = 10.0,
        magSize = 0,
        reloadTicks = 0,
        knockback = 0.85,
        soundRadius = 8,
        soundName = "PipeWrenchSwing",
    },
    DefaultMelee = {
        name = "DefaultMelee",
        ranged = false,
        damage = 0.30,
        cooldownTicks = 28,
        range = 1.80,
        chaseRange = 10.0,
        magSize = 0,
        reloadTicks = 0,
        knockback = 0.70,
        soundRadius = 6,
        soundName = "CrowbarSwing",
    },
}

-------------------------------------------------------------------------------
-- Local Runtime State (isolated via snapshotRuntimeState / restoreRuntimeState)
-------------------------------------------------------------------------------
local _ammoState = {}
local _reserveAmmo = {}
local _reloadUntil = {}
local _lastShotTick = {}
local _currentTarget = {}
local _losBlockedTicks = {}
local _blacklist = {}
local _zAggroTick = {}
local _zAttackTick = {}
local _assistCooldown = {}
local _lastHitByActor = {}
local _tick = 0
local _lastTickCombatRun = nil
local _f = {}

local function getLastHitByActor(agent)
    if type(agent) ~= "table" then
        return nil
    end
    if agent.id ~= nil then
        return _lastHitByActor[agent.id]
    end
    return _lastHitByActor[agent]
end

local function setLastHitByActor(agent, hitActor)
    if type(agent) ~= "table" then
        return
    end
    local k = (agent.id ~= nil) and agent.id or agent
    _lastHitByActor[k] = hitActor
end

Combat.getLastHitByActor = getLastHitByActor
Combat.setLastHitByActor = setLastHitByActor

local KL_IDENTITY_KEYS = {
    "KL_IsLivingModel", "KL_IsSurvivor", "KL_AgentId", "KL_EnclaveId",
    "KL_CaravanId", "KL_RaidId", "KL_ReinforceId", "KL_DisplayName",
    "KL_Role", "KL_IsRaider", "KL_KitApplied", "KL_KitRanged",
    "KL_Outfit", "KL_IsFemale", "KL_KillCounted", "KL_SlotKey",
}

-------------------------------------------------------------------------------
-- Self-Contained Helpers (safe before KL_Core.lua loads)
-------------------------------------------------------------------------------
local function clamp(val, lo, hi)
    local n = tonumber(val) or 0
    if n < lo then
        return lo
    end
    if n > hi then
        return hi
    end
    return n
end

local function dist2D(x1, y1, x2, y2)
    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
    return math.sqrt(dx * dx + dy * dy)
end

local function safeIndex(obj, name)
    if obj == nil then
        return nil
    end
    local ok, val = pcall(function() return obj[name] end)
    if ok then
        return val
    end
    return nil
end

local function callIf(obj, method, ...)
    if obj == nil then
        return false, nil
    end
    local fn = safeIndex(obj, method)
    if type(fn) ~= "function" then
        return false, nil
    end
    return pcall(fn, obj, ...)
end

local function getMd(obj)
    local ok, md = callIf(obj, "getModData")
    if ok and type(md) == "table" then
        return md
    end
    return nil
end

local function isDeadActor(actor)
    if actor == nil then
        return true
    end
    local ok, dead = callIf(actor, "isDead")
    return ok and dead == true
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
    local okZ, iz = callIf(actor, "isZombie")
    if okZ and iz == true then
        return true
    end
    local okN, nm = callIf(actor, "getObjectName")
    if okN and nm == "Zombie" then
        return true
    end
    return false
end

local function stripKLIdentityTags(actor)
    if not actor then
        return
    end
    local md = getMd(actor)
    if md then
        for i = 1, #KL_IDENTITY_KEYS do
            md[KL_IDENTITY_KEYS[i]] = nil
        end
    end
    local okP, pfb = callIf(actor, "getPathFindBehavior2")
    if okP and pfb then
        callIf(pfb, "cancel")
    end
    callIf(actor, "setPath2", nil)
    callIf(actor, "setVariable", "bPathfind", false)
end

local function isLivingModel(actor)
    if not actor or isZombieActor(actor) then
        return false
    end
    local md = getMd(actor)
    if md and md.KL_IsLivingModel == true then
        return true
    end
    if type(instanceof) == "function" then
        local ok, res = pcall(instanceof, actor, "IsoSurvivor")
        if ok and res == true then
            return true
        end
    end
    return false
end

local function actorXY(actor)
    if not actor then
        return nil, nil
    end
    local okX, x = callIf(actor, "getX")
    local okY, y = callIf(actor, "getY")
    if okX and okY and type(x) == "number" and type(y) == "number" then
        return x, y
    end
    return nil, nil
end

local function readActorZ(actor)
    if actor then
        local okZ, z = callIf(actor, "getZ")
        if okZ and type(z) == "number" then
            return math.floor(z)
        end
    end
    return 0
end

local function getCellSafe()
    if type(getCell) == "function" then
        local ok, c = pcall(getCell)
        if ok and c then
            return c
        end
    end
    return nil
end

local function getCellList(cell, method)
    if not cell then
        return nil
    end
    local ok, list = callIf(cell, method)
    if ok and list then
        return list
    end
    return nil
end

local function forEachInList(list, fn)
    if not list then
        return
    end
    if safeIndex(list, "size") and safeIndex(list, "get") then
        local okS, sz = callIf(list, "size")
        if okS and type(sz) == "number" then
            for i = 0, sz - 1 do
                local okG, item = callIf(list, "get", i)
                if okG and item ~= nil then
                    if fn(item) ~= nil then
                        return
                    end
                end
            end
        end
        return
    end
    if type(list) == "table" then
        for i = 1, #list do
            if list[i] ~= nil then
                if fn(list[i]) ~= nil then
                    return
                end
            end
        end
    end
end

local function getActorKey(agent, actor)
    if type(agent) == "table" and agent.id ~= nil then
        return "agent:" .. tostring(agent.id)
    end
    local md = getMd(actor)
    if md and md.KL_AgentId ~= nil then
        return "agent:" .. tostring(md.KL_AgentId)
    end
    return tostring(actor)
end

local function isBlacklisted(key, targetObj, nowTick)
    local bl = _blacklist[key]
    if type(bl) ~= "table" then
        return false
    end
    local untilTick = bl[targetObj]
    if untilTick == nil then
        return false
    end
    if nowTick >= untilTick then
        bl[targetObj] = nil
        return false
    end
    return true
end

local function blacklistTarget(key, targetObj, nowTick, duration)
    if not key or targetObj == nil then
        return
    end
    local bl = _blacklist[key]
    if type(bl) ~= "table" then
        bl = {}
        _blacklist[key] = bl
    end
    bl[targetObj] = nowTick + (tonumber(duration) or Combat.BLACKLIST_DURATION_TICKS)
end

-------------------------------------------------------------------------------
-- Runtime State Snapshot / Restore / Cache Reset
-------------------------------------------------------------------------------
function Combat.advanceTicks(n)
    _tick = _tick + (tonumber(n) or 1)
    return _tick
end

function Combat.snapshotRuntimeState()
    local snap = {
        ammoState = _ammoState,
        reserveAmmo = _reserveAmmo,
        reloadUntil = _reloadUntil,
        lastShotTick = _lastShotTick,
        currentTarget = _currentTarget,
        losBlockedTicks = _losBlockedTicks,
        blacklist = _blacklist,
        zAggroTick = _zAggroTick,
        zAttackTick = _zAttackTick,
        assistCooldown = _assistCooldown,
        lastHitByActor = _lastHitByActor,
        lastTargetMeta = Combat._lastTargetMeta,
        tick = _tick,
        lastTickCombatRun = _lastTickCombatRun,
    }
    _ammoState = {}
    _reserveAmmo = {}
    _reloadUntil = {}
    _lastShotTick = {}
    _currentTarget = {}
    _losBlockedTicks = {}
    _blacklist = {}
    _zAggroTick = {}
    _zAttackTick = {}
    _assistCooldown = {}
    _lastHitByActor = {}
    Combat._lastTargetMeta = {}
    _tick = 0
    _lastTickCombatRun = nil
    return snap
end

function Combat.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    _ammoState = (type(snap.ammoState) == "table") and snap.ammoState or {}
    _reserveAmmo = (type(snap.reserveAmmo) == "table") and snap.reserveAmmo or {}
    _reloadUntil = (type(snap.reloadUntil) == "table") and snap.reloadUntil or {}
    _lastShotTick = (type(snap.lastShotTick) == "table") and snap.lastShotTick or {}
    _currentTarget = (type(snap.currentTarget) == "table") and snap.currentTarget or {}
    _losBlockedTicks = (type(snap.losBlockedTicks) == "table") and snap.losBlockedTicks or {}
    _blacklist = (type(snap.blacklist) == "table") and snap.blacklist or {}
    _zAggroTick = (type(snap.zAggroTick) == "table") and snap.zAggroTick or {}
    _zAttackTick = (type(snap.zAttackTick) == "table") and snap.zAttackTick or {}
    _assistCooldown = (type(snap.assistCooldown) == "table") and snap.assistCooldown or {}
    _lastHitByActor = (type(snap.lastHitByActor) == "table") and snap.lastHitByActor or {}
    Combat._lastTargetMeta = (type(snap.lastTargetMeta) == "table") and snap.lastTargetMeta or {}
    _tick = tonumber(snap.tick) or 0
    _lastTickCombatRun = snap.lastTickCombatRun
end

function Combat.clearCache()
    _ammoState = {}
    _reserveAmmo = {}
    _reloadUntil = {}
    _lastShotTick = {}
    _currentTarget = {}
    _losBlockedTicks = {}
    _blacklist = {}
    _zAggroTick = {}
    _zAttackTick = {}
    _assistCooldown = {}
    _lastHitByActor = {}
    Combat._lastTargetMeta = {}
    _tick = 0
    _lastTickCombatRun = nil
end

-------------------------------------------------------------------------------
-- Weapon Profile Lookup
-------------------------------------------------------------------------------
function Combat.getWeaponProfile(actor)
    if not actor then
        return Combat.WEAPON_PROFILES.DefaultMelee
    end

    local okItem, item = callIf(actor, "getPrimaryHandItem")
    if okItem and item then
        local rawName = ""
        local okFT, ft = callIf(item, "getFullType")
        if okFT and type(ft) == "string" and ft ~= "" then
            rawName = ft
        else
            local okTp, tp = callIf(item, "getType")
            if okTp and type(tp) == "string" then
                rawName = tp
            end
        end

        local lower = string.lower(rawName)
        if string.find(lower, "shotgun", 1, true) or string.find(lower, "doublebarrel", 1, true) then
            return Combat.WEAPON_PROFILES.Shotgun
        elseif string.find(lower, "assaultrifle", 1, true) or string.find(lower, "m16", 1, true) then
            return Combat.WEAPON_PROFILES.AssaultRifle
        elseif string.find(lower, "huntingrifle", 1, true) or string.find(lower, "varmintrifle", 1, true)
            or string.find(lower, "rifle", 1, true) then
            return Combat.WEAPON_PROFILES.HuntingRifle
        elseif string.find(lower, "pistol", 1, true) or string.find(lower, "revolver", 1, true)
            or string.find(lower, "magnum", 1, true) then
            return Combat.WEAPON_PROFILES.Pistol
        elseif string.find(lower, "axe", 1, true) then
            return Combat.WEAPON_PROFILES.Axe
        elseif string.find(lower, "baseballbat", 1, true) or string.find(lower, "bat", 1, true) then
            return Combat.WEAPON_PROFILES.BaseballBat
        elseif string.find(lower, "crowbar", 1, true) then
            return Combat.WEAPON_PROFILES.Crowbar
        elseif string.find(lower, "pipewrench", 1, true) or string.find(lower, "wrench", 1, true) then
            return Combat.WEAPON_PROFILES.PipeWrench
        end

        local canCheckRanged = true
        if type(item) ~= "table" and type(instanceof) == "function" then
            local okHW, isHW = pcall(instanceof, item, "HandWeapon")
            canCheckRanged = (okHW and isHW == true)
        end
        if canCheckRanged then
            local okR, ranged = callIf(item, "isRanged")
            if okR and ranged == true then
                return Combat.WEAPON_PROFILES.Pistol
            end
        end
    end

    local md = getMd(actor)
    if md and md.KL_KitRanged == true then
        return Combat.WEAPON_PROFILES.Pistol
    end

    return Combat.WEAPON_PROFILES.DefaultMelee
end

-------------------------------------------------------------------------------
-- Low-Cover-Aware Combat Line of Sight
-------------------------------------------------------------------------------
local function classifySquareLOS(sq)
    local hasTallBlocker = false
    local hasLowCover = false
    if not sq then
        return false, false
    end

    local okObjs, objs = callIf(sq, "getObjects")
    if okObjs and objs then
        forEachInList(objs, function(obj)
            local md = getMd(obj)
            if md then
                if md.KL_BlocksLOS == true then
                    hasTallBlocker = true
                elseif (md.KL_IsCover == true or md.KL_EnclaveProp == true) and md.KL_BlocksLOS == false then
                    hasLowCover = true
                end
            end
            return nil
        end)
    end

    if hasTallBlocker then
        return true, false
    end
    return false, hasLowCover
end

local function checkLosUtil(cell, x0, y0, az, x1, y1, tz)
    if cell and LosUtil ~= nil and type(LosUtil.lineClear) == "function" then
        local okL, res = pcall(LosUtil.lineClear, cell, x0, y0, az, x1, y1, tz, false)
        if okL and res ~= nil then
            local s = tostring(res)
            if res == false or s == "Blocked" or s == "ClearThroughClosedDoor" then
                return false
            end
        end
    end
    return true
end

function Combat.hasCombatLOS(cell, attacker, target, allowLowCover)
    if not attacker or not target then
        return false
    end
    local ax, ay = actorXY(attacker)
    local tx, ty = actorXY(target)
    if not ax or not tx then
        return false
    end

    local az = readActorZ(attacker)
    local tz = readActorZ(target)
    if az ~= tz then
        return false
    end

    local lowCoverOk = (allowLowCover ~= false)
    local x0, y0 = math.floor(ax), math.floor(ay)
    local x1, y1 = math.floor(tx), math.floor(ty)

    if x0 == x1 and y0 == y1 then
        return true
    end
    if not cell then
        return true
    end

    if not lowCoverOk then
        if not checkLosUtil(cell, x0, y0, az, x1, y1, tz) then
            return false
        end
    end

    local hasGetSq = (type(safeIndex(cell, "getGridSquare")) == "function")
    if not hasGetSq then
        return checkLosUtil(cell, x0, y0, az, x1, y1, tz)
    end

    local dx = math.abs(x1 - x0)
    local dy = math.abs(y1 - y0)
    local sx = (x0 < x1) and 1 or -1
    local sy = (y0 < y1) and 1 or -1
    local err = dx - dy

    local cx, cy = x0, y0
    local okPrev, prevSq = callIf(cell, "getGridSquare", cx, cy, az)
    if not okPrev then
        prevSq = nil
    end
    local _, prevLowCover = classifySquareLOS(prevSq)
    local sawLowCover = prevLowCover

    local steps = 0
    while (cx ~= x1 or cy ~= y1) and steps < 64 do
        steps = steps + 1
        local e2 = 2 * err
        if e2 > -dy then
            err = err - dy
            cx = cx + sx
        end
        if e2 < dx then
            err = err + dx
            cy = cy + sy
        end

        local okCur, curSq = callIf(cell, "getGridSquare", cx, cy, az)
        if not okCur then
            curSq = nil
        end

        if curSq then
            local curTall, curLowCover = classifySquareLOS(curSq)
            if curLowCover then
                sawLowCover = true
            end
            if curTall then
                return false
            end

            local isEndpoint = (cx == x1 and cy == y1)
            if not isEndpoint then
                if not lowCoverOk and curLowCover then
                    return false
                end
                local okSol, isSol = callIf(curSq, "isSolid")
                if okSol and isSol == true then
                    if not (lowCoverOk and curLowCover) then
                        return false
                    end
                end
                if not lowCoverOk then
                    local okST, isST = callIf(curSq, "isSolidTrans")
                    if okST and isST == true then
                        return false
                    end
                end
            end

            if prevSq then
                local okBlk, blocked = callIf(prevSq, "isBlockedTo", curSq)
                if okBlk and blocked == true then
                    if not (lowCoverOk and (curLowCover or prevLowCover)) then
                        return false
                    end
                end
            end

            prevSq = curSq
            prevLowCover = curLowCover
        else
            prevSq = nil
            prevLowCover = false
        end
    end

    if not sawLowCover then
        return checkLosUtil(cell, x0, y0, az, x1, y1, tz)
    end
    return true
end

-------------------------------------------------------------------------------
-- Faction Resolution, Self-Defense & Provocation Helpers
-------------------------------------------------------------------------------
function _f.nowMs()
    if type(getTimestampMs) == "function" then
        local ok, ms = pcall(getTimestampMs)
        if ok and type(ms) == "number" then
            return ms
        end
    end
    return _tick * 16
end

function _f.nowHours()
    if KL.Util and type(KL.Util.getGameHours) == "function" then
        local ok, hr = pcall(KL.Util.getGameHours)
        if ok and type(hr) == "number" then
            return hr
        end
    end
    return nil
end

function _f.lookupAgent(agentId)
    if agentId == nil then
        return nil, nil
    end
    if KL.NPCBrain and type(KL.NPCBrain.getAgent) == "function" then
        local okA, ag = pcall(KL.NPCBrain.getAgent, agentId)
        if okA and type(ag) == "table" then
            local enc = nil
            if ag.enclaveId and type(KL.NPCBrain.getEnclave) == "function" then
                local okE, e = pcall(KL.NPCBrain.getEnclave, ag.enclaveId)
                if okE and type(e) == "table" then
                    enc = e
                end
            end
            if not enc and ag.enclaveId and KL.State and type(KL.State.getRoot) == "function" then
                local okR, root = pcall(KL.State.getRoot)
                if okR and type(root) == "table" and type(root.enclaves) == "table" then
                    enc = root.enclaves[ag.enclaveId]
                end
            end
            return ag, enc
        end
    end
    if KL.State and type(KL.State.getRoot) == "function" then
        local ok, root = pcall(KL.State.getRoot)
        if ok and type(root) == "table" and type(root.agents) == "table" then
            local ag = root.agents[agentId]
            local enc = nil
            if ag and ag.enclaveId and type(root.enclaves) == "table" then
                enc = root.enclaves[ag.enclaveId]
            end
            return ag, enc
        end
    end
    return nil, nil
end

local function getFaction(agent, enclave)
    if KL.Factions and type(KL.Factions.getFactionForAgent) == "function" then
        local ok, res = pcall(KL.Factions.getFactionForAgent, agent, enclave)
        if ok and type(res) == "string" and res ~= "" then
            return string.upper(res)
        end
    end
    if type(agent) == "table" then
        if agent.isRaider == true then
            return "RAIDER"
        end
        if type(agent.faction) == "string" and agent.faction ~= "" then
            return string.upper(agent.faction)
        end
    end
    if type(enclave) == "table" then
        if type(enclave.faction) == "string" and enclave.faction ~= "" then
            return string.upper(enclave.faction)
        end
        if type(enclave.archetype) == "string" and enclave.archetype ~= "" then
            return string.upper(enclave.archetype)
        end
    end
    if type(agent) == "table" and type(agent.archetype) == "string" and agent.archetype ~= "" then
        return string.upper(agent.archetype)
    end
    return "SCAVENGER"
end

Combat.getFaction = getFaction

function _f.getFactionForActor(actor, agentOpt, enclaveOpt)
    local ag = agentOpt
    local enc = enclaveOpt
    local md = getMd(actor)
    if md and md.KL_IsRaider == true then
        return "RAIDER", ag, enc
    end
    if ag == nil and type(actor) == "table" and type(actor.agent) == "table" then
        ag = actor.agent
    end
    if ag == nil and md and md.KL_AgentId ~= nil then
        ag, enc = _f.lookupAgent(md.KL_AgentId)
    elseif ag ~= nil and enc == nil and ag.enclaveId ~= nil then
        local _, foundEnc = _f.lookupAgent(ag.id)
        enc = foundEnc
    end
    if ag == nil and enc == nil then
        if md and type(md.KL_Faction) == "string" and md.KL_Faction ~= "" then
            return string.upper(md.KL_Faction), nil, nil
        end
        if type(actor) == "table" and type(actor.faction) == "string" and actor.faction ~= "" then
            return string.upper(actor.faction), nil, nil
        end
    end
    return getFaction(ag, enc), ag, enc
end

function _f.isSelfDefenseActive(agent, nowTick, nowHour, nowMs)
    if type(agent) ~= "table" then
        return false
    end
    local ms = nowMs or _f.nowMs()
    local hr = (nowHour ~= nil) and nowHour or _f.nowHours()
    local tk = (nowTick ~= nil) and nowTick or _tick
    local hasExplicitTimer = false

    if type(agent._selfDefenseUntilMs) == "number" then
        hasExplicitTimer = true
        if ms <= agent._selfDefenseUntilMs then
            return true
        end
    end
    if type(agent._selfDefenseUntilHour) == "number" and type(hr) == "number" then
        hasExplicitTimer = true
        if agent._selfDefenseSetHour ~= nil and hr < agent._selfDefenseSetHour then
            agent._selfDefenseUntilHour = nil
        elseif hr <= agent._selfDefenseUntilHour then
            return true
        end
    end
    if type(agent._selfDefenseUntilTick) == "number" then
        hasExplicitTimer = true
        if tk <= agent._selfDefenseUntilTick then
            return true
        end
    end
    local lastHit = getLastHitByActor(agent)
    if not hasExplicitTimer and lastHit ~= nil and not isDeadActor(lastHit) then
        return true
    end
    return false
end

Combat.isSelfDefenseActive = _f.isSelfDefenseActive

function _f.isThreatInMemory(agent, otherAgentId, nowHour, nowTick)
    if type(agent) ~= "table" or otherAgentId == nil then
        return false
    end
    if agent._selfDefenseAttackerId ~= nil and agent._selfDefenseAttackerId == otherAgentId then
        if _f.isSelfDefenseActive(agent, nowTick, nowHour) then
            return true
        end
    end
    local mem = agent._threatMemory
    if type(mem) ~= "table" then
        return false
    end
    local rec = mem[otherAgentId]
    if type(rec) ~= "table" then
        return false
    end
    if type(nowHour) == "number" and type(rec.hour) == "number" then
        if nowHour >= rec.hour and (nowHour - rec.hour) <= 0.5 then
            return true
        end
        if nowHour < rec.hour then
            mem[otherAgentId] = nil
            return false
        end
    end
    if type(rec.tick) == "number" and ((nowTick or _tick) - rec.tick) <= Combat.SELF_DEFENSE_WINDOW_TICKS then
        return true
    end
    return false
end

function _f.isHostileToZombies(myFaction)
    local F = KL.Factions
    if F and type(F.isHostile) == "function" then
        local ok, res = pcall(F.isHostile, myFaction, "ZOMBIES")
        if ok then
            return res == true
        end
    end
    return true
end

function _f.areZombiesHostileTo(npcFaction)
    local F = KL.Factions
    if F and type(F.isHostile) == "function" then
        local ok, res = pcall(F.isHostile, "ZOMBIES", npcFaction)
        if ok then
            return res == true
        end
    end
    return true
end

function _f.classifyNpcRelation(myFaction, candFaction, agent, candidate, candAgent, candMd, nowHour, nowTick)
    if type(agent) == "table" and type(candAgent) == "table" then
        if agent.escortPlayerId ~= nil and candAgent.escortPlayerId ~= nil
            and agent.escortPlayerId == candAgent.escortPlayerId then
            return "ALLY"
        end
    end

    if myFaction == candFaction then
        return "ALLY"
    end

    local directAttacker = false
    if type(agent) == "table" then
        local lastHit = getLastHitByActor(agent)
        if lastHit ~= nil and lastHit == candidate
            and _f.isSelfDefenseActive(agent, nowTick, nowHour) then
            directAttacker = true
        elseif candAgent ~= nil and _f.isThreatInMemory(agent, candAgent.id, nowHour, nowTick) then
            directAttacker = true
        end
    end

    local F = KL.Factions
    if F and type(F.isHostile) == "function" then
        local okH, isHost = pcall(F.isHostile, myFaction, candFaction)
        local isProv = false
        if type(F.isRecentlyProvoked) == "function" then
            local okP, pRes = pcall(F.isRecentlyProvoked, myFaction, candFaction)
            if okP and pRes == true then
                isProv = true
            end
        end
        if (okH and isHost == true) or isProv or directAttacker then
            return "HOSTILE"
        end
        if type(F.isFriendlyOrAllied) == "function" then
            local okA, isAlly = pcall(F.isFriendlyOrAllied, myFaction, candFaction)
            if okA and isAlly == true then
                return "ALLY"
            end
        end
        return "NEUTRAL"
    end

    if directAttacker or candFaction == "RAIDER" or (candMd and candMd.KL_IsRaider == true) then
        return "HOSTILE"
    end
    if candMd and candMd.KL_IsSurvivor == true then
        return "ALLY"
    end
    return "NEUTRAL"
end

function _f.looksLikeCell(obj)
    if obj == nil then
        return false
    end
    if type(obj) == "table" then
        if obj.zombies ~= nil or obj.squares ~= nil or obj.survivors ~= nil then
            return true
        end
    end
    return safeIndex(obj, "getZombieList") ~= nil
        or safeIndex(obj, "getGridSquare") ~= nil
        or safeIndex(obj, "getSurvivorList") ~= nil
end

function _f.looksLikeActor(obj)
    if obj == nil then
        return false
    end
    local x, y = actorXY(obj)
    return x ~= nil and y ~= nil
end

function _f.resolveTargetId(candidate, candAgent)
    if type(candAgent) == "table" and candAgent.id ~= nil then
        return candAgent.id
    end
    local md = getMd(candidate)
    if md and md.KL_AgentId ~= nil then
        return md.KL_AgentId
    end
    if type(candidate) == "table" and candidate.id ~= nil then
        return candidate.id
    end
    return tostring(candidate)
end

function _f.resolveAllyMutualThreat(allyActor, allyAgent, actorsByAgentId)
    local targetActor = nil
    local targetAgent = nil
    local targetEnclave = nil

    if type(allyAgent) == "table" then
        local allyLastHit = getLastHitByActor(allyAgent)
        if allyLastHit ~= nil and not isDeadActor(allyLastHit) then
            targetActor = allyLastHit
        end
        if not targetActor and allyAgent._combatTargetId ~= nil then
            local tid = allyAgent._combatTargetId
            if type(actorsByAgentId) == "table" and actorsByAgentId[tid] ~= nil then
                local entry = actorsByAgentId[tid]
                if type(entry) == "table" and entry.actor ~= nil then
                    targetActor = entry.actor
                    targetAgent = entry.agent
                    targetEnclave = entry.enclave
                else
                    targetActor = entry
                end
            end
            if not targetActor and KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function" then
                local okE, act = pcall(KL.EnclaveWorld.getActor, tid)
                if okE and act then
                    targetActor = act
                end
            end
            if not targetActor and type(Combat._lastTargetMeta) == "table" then
                local meta = Combat._lastTargetMeta[allyAgent.id]
                    or Combat._lastTargetMeta["agent:" .. tostring(allyAgent.id)]
                if type(meta) == "table" and meta.actor ~= nil and not isDeadActor(meta.actor) then
                    targetActor = meta.actor
                end
            end
        end
        if not targetActor and allyAgent.id ~= nil then
            local allyKey = "agent:" .. tostring(allyAgent.id)
            local cur = _currentTarget[allyKey]
            if cur ~= nil and not isDeadActor(cur) then
                targetActor = cur
            end
        end
    end

    if not targetActor and allyActor ~= nil then
        local allyKey = getActorKey(allyAgent, allyActor)
        local cur = _currentTarget[allyKey]
        if cur ~= nil and not isDeadActor(cur) then
            targetActor = cur
        end
        if not targetActor then
            local okT, tgt = callIf(allyActor, "getTarget")
            if okT and tgt ~= nil and not isDeadActor(tgt) then
                targetActor = tgt
            end
        end
    end

    if targetActor and isDeadActor(targetActor) then
        return nil, nil, nil
    end
    return targetActor, targetAgent, targetEnclave
end

function Combat.onNpcDamagedBy(victimAgent, victimEnclave, attackerAgent, attackerEnclave, damage, attackerActor)
    if type(victimAgent) ~= "table" then
        return false, "invalid_victim"
    end
    local nowMs = _f.nowMs()
    local nowHour = _f.nowHours()

    victimAgent._selfDefenseUntilMs = nowMs + Combat.SELF_DEFENSE_WINDOW_MS
    victimAgent._selfDefenseUntilTick = _tick + Combat.SELF_DEFENSE_WINDOW_TICKS
    if type(nowHour) == "number" then
        victimAgent._selfDefenseSetHour = nowHour
        victimAgent._selfDefenseUntilHour = nowHour + Combat.SELF_DEFENSE_WINDOW_HOURS
    end
    victimAgent._lastDamageTaken = tonumber(damage) or 0

    local hitActor = attackerActor
    if hitActor == nil and type(attackerAgent) == "table" and attackerAgent.id ~= nil
        and KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function" then
        local okA, act = pcall(KL.EnclaveWorld.getActor, attackerAgent.id)
        if okA and act then
            hitActor = act
        end
    end
    if hitActor ~= nil then
        setLastHitByActor(victimAgent, hitActor)
    end

    local victimFaction = getFaction(victimAgent, victimEnclave)
    local attackerFaction = nil
    if type(attackerAgent) == "table" or type(attackerEnclave) == "table" then
        attackerFaction = getFaction(attackerAgent, attackerEnclave)
    end

    if type(attackerAgent) == "table" and attackerAgent.id ~= nil then
        victimAgent._selfDefenseAttackerId = attackerAgent.id
        victimAgent._threatMemory = (type(victimAgent._threatMemory) == "table") and victimAgent._threatMemory or {}
        victimAgent._threatMemory[attackerAgent.id] = {
            hour = nowHour,
            tick = _tick,
            ms = nowMs,
            damage = tonumber(damage) or 0,
            faction = attackerFaction,
        }
    end

    local provoked = false
    if attackerFaction ~= nil and victimFaction ~= nil and attackerFaction ~= victimFaction then
        victimAgent._selfDefenseAttackerFaction = attackerFaction
        local F = KL.Factions
        if F and type(F.recordProvocation) == "function" then
            local alreadyHostile = false
            if type(F.isHostile) == "function" then
                local okH, isH = pcall(F.isHostile, attackerFaction, victimFaction)
                if okH and isH == true then
                    alreadyHostile = true
                end
            end
            if not alreadyHostile then
                pcall(F.recordProvocation, attackerFaction, victimFaction, -25, "npc_attacked")
                provoked = true
            end
        end
    end

    return true, {
        victimFaction = victimFaction,
        attackerFaction = attackerFaction,
        provoked = provoked,
    }
end

function Combat.recordCombatAssist(agentOrId, playerObj, delta)
    local agent = agentOrId
    if type(agent) ~= "table" then
        agent = _f.lookupAgent(agentOrId)
    end
    if type(agent) ~= "table" then
        return false, "invalid_agent"
    end

    local pid = "local_player"
    if KL.Util and type(KL.Util.getPlayerId) == "function" then
        local okP, p = pcall(KL.Util.getPlayerId, playerObj)
        if okP and type(p) == "string" and p ~= "" then
            pid = p
        end
    end

    local ck = tostring(agent.id or agent) .. "::" .. pid
    local nowHour = _f.nowHours()
    local nowMs = _f.nowMs()
    local last = _assistCooldown[ck]
    if type(last) == "table" then
        local ready = false
        if type(nowHour) == "number" and type(last.hour) == "number" then
            if nowHour < last.hour or (nowHour - last.hour) >= Combat.COMBAT_ASSIST_COOLDOWN_HOURS then
                ready = true
            end
        end
        if not ready and type(nowMs) == "number" and type(last.ms) == "number" then
            if nowMs < last.ms or (nowMs - last.ms) >= Combat.COMBAT_ASSIST_COOLDOWN_MS then
                ready = true
            end
        end
        if not ready then
            return false, "cooldown"
        end
    end

    _assistCooldown[ck] = { hour = nowHour, ms = nowMs }
    local amt = tonumber(delta) or Combat.COMBAT_ASSIST_AFFINITY_DELTA
    if KL.NPCBrain and type(KL.NPCBrain.adjustAgentAffinity) == "function" then
        local okAdj, newAff = pcall(KL.NPCBrain.adjustAgentAffinity, agent, playerObj, amt, "combat_assist")
        if okAdj then
            return true, newAff
        end
    end

    local cur = tonumber(agent.affinity) or 20
    local nextAff = clamp(cur + amt, 0, 100)
    agent.affinity = nextAff
    return true, nextAff
end

-------------------------------------------------------------------------------
-- Priority Target Acquisition (supports legacy 6-arg & 4-arg faction calls)
-------------------------------------------------------------------------------
function Combat.acquireTarget(arg1, arg2, arg3, arg4, arg5, arg6)
    local cell, actor, agent, enclave, actorsByAgentId, refs, range, opts
    if _f.looksLikeCell(arg1) or (arg1 == nil and _f.looksLikeActor(arg2)) then
        cell = arg1
        actor = arg2
        agent = arg3
        refs = arg4
        range = arg5
        opts = (type(arg6) == "table") and arg6 or {}
        enclave = opts.enclave
        actorsByAgentId = opts.actorsByAgentId
    elseif _f.looksLikeActor(arg1) then
        actor = arg1
        agent = arg2
        enclave = arg3
        actorsByAgentId = arg4
        if type(arg5) == "table" then
            opts = arg5
            range = opts.range
        else
            range = arg5
            opts = (type(arg6) == "table") and arg6 or {}
        end
        cell = opts.cell or getCellSafe()
        refs = opts.refs
    else
        return nil, 0
    end

    if not actor then
        return nil, 0
    end
    local ax, ay = actorXY(actor)
    if not ax or not ay then
        return nil, 0
    end

    local o = opts
    local includeRaiders = (o.includeRaiders ~= false)
    local allowLowCover = (o.allowLowCover ~= false)
    local requireLOS = (o.requireLOS == true)
    local isCompanion = (type(agent) == "table" and agent.escortPlayerId ~= nil)
    local isEscort = (o.isEscort == true) or isCompanion
    local playerObj = o.playerObj
    local nowTick = tonumber(o.nowTick) or _tick
    local nowHour = (o.nowHour ~= nil) and tonumber(o.nowHour) or _f.nowHours()
    local nowMs = (o.nowMs ~= nil) and tonumber(o.nowMs) or _f.nowMs()
    local scanLimit = tonumber(o.scanLimit) or 120
    local maxRange = tonumber(range) or tonumber(o.range) or 14.0

    if not playerObj and isCompanion and KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        local okLP, lp = pcall(KL.Util.getLocalPlayer)
        if okLP and lp and type(KL.Util.getPlayerId) == "function" then
            local okId, pid = pcall(KL.Util.getPlayerId, lp)
            if okId and pid == agent.escortPlayerId then
                playerObj = lp
            end
        end
    end

    if type(agent) == "table" and enclave == nil and agent.enclaveId ~= nil then
        local _, foundEnc = _f.lookupAgent(agent.id)
        enclave = foundEnc
    end

    local key = getActorKey(agent, actor)
    local function clearCombatMeta()
        if type(agent) == "table" then
            agent._combatTargetId = nil
            agent._combatTargetKind = nil
        end
    end

    -- Companion stance check: PASSIVE never initiates offense unless self-defense is active
    local passiveSelfDefenseOnly = false
    if isCompanion and agent.companionStance == "PASSIVE" then
        if not _f.isSelfDefenseActive(agent, nowTick, nowHour, nowMs) then
            clearCombatMeta()
            return nil, 0
        end
        passiveSelfDefenseOnly = true
    end

    local lastHitActor = getLastHitByActor(agent)
    if not cell and type(actorsByAgentId) ~= "table" and type(o.raidActors) ~= "table"
        and not (passiveSelfDefenseOnly and lastHitActor ~= nil) then
        clearCombatMeta()
        return nil, 0
    end

    local myFaction = _f.getFactionForActor(actor, agent, enclave)
    local hostileToZombies = _f.isHostileToZombies(myFaction)

    local refList = refs
    if type(refList) ~= "table" or #refList == 0 then
        refList = { { ax, ay } }
    end

    local px, py = nil, nil
    if playerObj and not isDeadActor(playerObj) then
        px, py = actorXY(playerObj)
    end

    local curTarget = _currentTarget[key]
    if curTarget ~= nil and isDeadActor(curTarget) then
        _currentTarget[key] = nil
        curTarget = nil
    end

    local bestThreat = nil
    local bestScore = -1e9
    local scanned = 0
    local seen = {}
    local alliesFound = {}

    local function consider(candidate, living, candAgentOpt, candEnclaveOpt, assistBonus)
        if scanned >= scanLimit then
            return true
        end
        if candidate == nil or seen[candidate] then
            return nil
        end
        seen[candidate] = true
        scanned = scanned + 1

        if candidate == actor or candidate == playerObj or isDeadActor(candidate) then
            return nil
        end
        if isBlacklisted(key, candidate, nowTick) then
            return nil
        end

        local md = getMd(candidate)
        local candIsZombie = isZombieActor(candidate)
        if candIsZombie and md and md.KL_IsLivingModel == true then
            stripKLIdentityTags(candidate)
            md = getMd(candidate)
        end

        local treatLiving = living and (not candIsZombie)
        if not treatLiving and not candIsZombie then
            if isLivingModel(candidate) or (md and (md.KL_IsSurvivor == true or md.KL_IsRaider == true)) then
                treatLiving = true
            end
        end

        local candAgent = candAgentOpt
        local candEnclave = candEnclaveOpt
        local candFaction = nil
        local targetKind = "zombie"

        if treatLiving then
            candFaction, candAgent, candEnclave = _f.getFactionForActor(candidate, candAgent, candEnclave)
            if passiveSelfDefenseOnly then
                local matchesAttacker = (lastHitActor == candidate)
                    or (candAgent ~= nil and agent._selfDefenseAttackerId ~= nil and candAgent.id == agent._selfDefenseAttackerId)
                local hasSpecific = (lastHitActor ~= nil) or (agent._selfDefenseAttackerId ~= nil)
                if hasSpecific and not matchesAttacker then
                    return nil
                end
            end

            local rel = _f.classifyNpcRelation(myFaction, candFaction, agent, candidate, candAgent, md, nowHour, nowTick)
            if rel == "ALLY" then
                alliesFound[#alliesFound + 1] = { actor = candidate, agent = candAgent, enclave = candEnclave }
                return nil
            elseif rel ~= "HOSTILE" then
                if not assistBonus then
                    return nil
                end
            end

            if candFaction == "RAIDER" or (md and md.KL_IsRaider == true) then
                targetKind = "raider"
            else
                targetKind = "npc"
            end
        else
            if not hostileToZombies then
                return nil
            end
            if passiveSelfDefenseOnly then
                local hasSpecific = (lastHitActor ~= nil) or (agent._selfDefenseAttackerId ~= nil)
                if hasSpecific and lastHitActor ~= candidate then
                    return nil
                end
            end
            candFaction = "ZOMBIES"
            targetKind = "zombie"
        end

        local zx, zy = actorXY(candidate)
        if not zx or not zy then
            return nil
        end

        local actorDist = dist2D(ax, ay, zx, zy)
        local minRefDist = actorDist
        for i = 1, #refList do
            local r = refList[i]
            if type(r) == "table" and r[1] ~= nil and r[2] ~= nil then
                local rd = dist2D(r[1], r[2], zx, zy)
                if rd < minRefDist then
                    minRefDist = rd
                end
            end
        end
        if minRefDist > maxRange then
            return nil
        end

        local hasLOS = true
        if cell then
            hasLOS = Combat.hasCombatLOS(cell, actor, candidate, allowLowCover)
        end
        if requireLOS and not hasLOS then
            return nil
        end

        local score = (maxRange - math.min(actorDist, maxRange)) * 2.0
        if actorDist < 4.0 then
            score = score + (4.0 - actorDist) * 14.0
        end
        if actorDist < 2.2 then
            score = score + 10.0
        end
        if px and py then
            local pDist = dist2D(px, py, zx, zy)
            if pDist < 8.0 then
                score = score + (8.0 - pDist) * (isEscort and 8.0 or 3.5)
            end
            if pDist < 3.5 then
                score = score + 25.0
            end
            local okPT, candTgt = callIf(candidate, "getTarget")
            if okPT and candTgt == playerObj then
                score = score + (isEscort and 30.0 or 12.0)
            end
        end
        if treatLiving then
            score = score + 18.0
        end
        if hasLOS then
            score = score + 22.0
        else
            score = score - 12.0
        end
        if curTarget == candidate then
            score = score + 14.0
        end
        if type(assistBonus) == "number" then
            score = score + assistBonus
        end
        if passiveSelfDefenseOnly and lastHitActor == candidate then
            score = score + 40.0
        end

        if score > bestScore then
            bestScore = score
            bestThreat = {
                z = candidate,
                actor = candidate,
                x = zx,
                y = zy,
                living = treatLiving and true or false,
                kind = targetKind,
                agent = candAgent,
                enclave = candEnclave,
                faction = candFaction,
                targetId = _f.resolveTargetId(candidate, candAgent),
                dist = actorDist,
                hasLOS = hasLOS,
                score = score,
                assistedAlly = (assistBonus ~= nil) and true or false,
            }
        end
        return nil
    end

    if hostileToZombies and cell then
        forEachInList(getCellList(cell, "getZombieList"), function(z)
            return consider(z, false)
        end)
    end

    if includeRaiders then
        if type(actorsByAgentId) == "table" then
            for otherId, entry in pairs(actorsByAgentId) do
                local otherActor, otherAgent, otherEnc = nil, nil, nil
                if type(entry) == "table" and entry.actor ~= nil then
                    otherActor = entry.actor
                    otherAgent = entry.agent
                    otherEnc = entry.enclave
                else
                    otherActor = entry
                end
                if otherActor ~= nil and otherActor ~= actor then
                    if otherAgent == nil and type(otherId) == "string" then
                        otherAgent, otherEnc = _f.lookupAgent(otherId)
                    end
                    if consider(otherActor, true, otherAgent, otherEnc) ~= nil then
                        break
                    end
                end
            end
        end

        if cell then
            forEachInList(getCellList(cell, "getSurvivorList"), function(s)
                return consider(s, true)
            end)
        end

        if type(o.raidActors) == "table" then
            for _, entry in pairs(o.raidActors) do
                if type(entry) == "table" and #entry > 0 then
                    for i = 1, #entry do
                        if consider(entry[i], true) ~= nil then
                            break
                        end
                    end
                elseif entry ~= nil then
                    consider(entry, true)
                end
            end
        end
    end

    if passiveSelfDefenseOnly and lastHitActor ~= nil and not seen[lastHitActor] then
        consider(lastHitActor, not isZombieActor(lastHitActor))
    end

    -- Allied mutual-threat assist: if an allied/friendly NPC is actively fighting a threat in range, assist!
    if not passiveSelfDefenseOnly and #alliesFound > 0 then
        for i = 1, #alliesFound do
            local ally = alliesFound[i]
            local mActor, mAgent, mEnc = _f.resolveAllyMutualThreat(ally.actor, ally.agent, actorsByAgentId)
            if mActor ~= nil and mActor ~= actor and mActor ~= playerObj then
                local mLiving = not isZombieActor(mActor)
                seen[mActor] = nil
                consider(mActor, mLiving, mAgent, mEnc, 18.0)
            end
        end
    end

    if not bestThreat then
        clearCombatMeta()
        return nil, 0
    end

    if type(agent) == "table" then
        agent._combatTargetId = bestThreat.targetId
        agent._combatTargetKind = bestThreat.kind
    end
    local metaEntry = {
        actor = bestThreat.z,
        targetId = bestThreat.targetId,
        kind = bestThreat.kind,
        x = bestThreat.x,
        y = bestThreat.y,
        faction = bestThreat.faction,
        tick = nowTick,
    }
    Combat._lastTargetMeta[key] = metaEntry
    if type(agent) == "table" and agent.id ~= nil then
        Combat._lastTargetMeta[agent.id] = metaEntry
    end
    return bestThreat, bestScore
end

-------------------------------------------------------------------------------
-- Public NPC Attack Execution & Built-in Strike
-------------------------------------------------------------------------------
function Combat.executeNpcAttack(arg1, arg2, arg3, arg4, arg5, arg6)
    local actor, agent, enclave, target, profile, opts
    if _f.looksLikeActor(arg1) and (type(arg2) == "table" and arg2.z ~= nil or _f.looksLikeActor(arg2))
        and (arg3 == nil or (type(arg3) == "table" and arg4 == nil)) then
        actor = arg1
        target = arg2
        opts = (type(arg3) == "table") and arg3 or {}
        agent = opts.agent
        enclave = opts.enclave
        profile = opts.profile
    else
        actor = arg1
        agent = arg2
        enclave = arg3
        target = arg4
        profile = arg5
        opts = (type(arg6) == "table") and arg6 or {}
    end

    if not actor or not target or isDeadActor(actor) then
        return false, "invalid_actor"
    end

    local threat = nil
    local targetActor = nil
    if type(target) == "table" and target.z ~= nil then
        threat = target
        targetActor = target.z
    else
        targetActor = target
        local tx, ty = actorXY(targetActor)
        threat = {
            z = targetActor,
            actor = targetActor,
            x = tx,
            y = ty,
            living = (not isZombieActor(targetActor)) and isLivingModel(targetActor),
        }
    end

    if not targetActor or isDeadActor(targetActor) then
        return false, "invalid_target"
    end

    local prof = profile or Combat.getWeaponProfile(actor)
    local key = getActorKey(agent, actor)
    local nowTick = tonumber(opts.nowTick) or _tick
    local cooldown = (prof and tonumber(prof.cooldownTicks)) or 28
    if opts.skipCooldown ~= true then
        local lastShot = _lastShotTick[key]
        if lastShot ~= nil and (nowTick - lastShot) < cooldown then
            return false, "cooldown"
        end
        _lastShotTick[key] = nowTick
    end

    local cell = opts.cell or getCellSafe()
    local tx = threat.x
    local ty = threat.y
    if tx == nil or ty == nil then
        tx, ty = actorXY(targetActor)
    end
    local dmg = tonumber(opts.damage) or (prof and tonumber(prof.damage)) or 0.30
    local push = (prof and tonumber(prof.knockback)) or 0.70

    if tx and ty then
        callIf(actor, "faceLocation", tx, ty)
    end

    local ax, ay = actorXY(actor)
    if ax and ay and tx and ty and cell then
        local dx = tx - ax
        local dy = ty - ay
        local d = math.sqrt(dx * dx + dy * dy)
        if d < 0.01 then
            dx, dy, d = 1, 0, 1
        end
        local mult = threat.living and 0.4 or 1.0
        local nx = tx + (dx / d) * push * mult
        local ny = ty + (dy / d) * push * mult
        if safeIndex(targetActor, "setX") and safeIndex(targetActor, "setY") then
            local okSq, sq = callIf(cell, "getGridSquare", math.floor(nx), math.floor(ny), readActorZ(targetActor))
            if okSq and sq then
                local okSol, sol = callIf(sq, "isSolid")
                if not (okSol and sol == true) then
                    callIf(targetActor, "setX", nx)
                    callIf(targetActor, "setY", ny)
                end
            end
        end
    end

    -- Trigger combat animation & sound via EnclaveWorld when available
    local animTriggered = false
    if opts.skipAnim ~= true and KL.EnclaveWorld and type(KL.EnclaveWorld.triggerAttackAnim) == "function" then
        local okAnim, resAnim = pcall(KL.EnclaveWorld.triggerAttackAnim, actor, threat, prof and prof.ranged, prof, agent)
        if okAnim and resAnim == true then
            animTriggered = true
        end
    end
    if not animTriggered then
        local snd = (prof and prof.soundName) or nil
        if snd and snd ~= "" then
            local okE, emitter = callIf(actor, "getEmitter")
            if okE and emitter and safeIndex(emitter, "playSound") then
                callIf(emitter, "playSound", snd)
            end
        end
    end

    local killed = false
    local isLivingTarget = (threat.living == true) or ((not isZombieActor(targetActor)) and isLivingModel(targetActor))

    if isLivingTarget then
        local _, victimAgent, victimEnc = _f.getFactionForActor(targetActor, threat.agent, threat.enclave)
        local healthScale = tonumber(opts.livingHealthScale) or 60.0
        local applied = false

        local okB, bd = callIf(targetActor, "getBodyDamage")
        if okB and bd and safeIndex(bd, "ReduceGeneralHealth") then
            callIf(bd, "ReduceGeneralHealth", dmg * healthScale)
            applied = true
            local okOBH, obh = callIf(bd, "getOverallBodyHealth")
            if okOBH and type(obh) == "number" then
                if type(victimAgent) == "table" then
                    victimAgent.health = clamp(math.floor(obh + 0.5), 0, 100)
                end
                killed = (obh <= 0)
            else
                local okH, hp = callIf(targetActor, "getHealth")
                if okH and type(hp) == "number" then
                    if type(victimAgent) == "table" then
                        victimAgent.health = clamp(math.floor(hp * 100 + 0.5), 0, 100)
                    end
                    if hp <= 0 then
                        killed = true
                    end
                end
            end
        end
        if not applied then
            local okH, hp = callIf(targetActor, "getHealth")
            if okH and type(hp) == "number" then
                local nextHp = math.max(0, hp - dmg)
                callIf(targetActor, "setHealth", nextHp)
                if type(victimAgent) == "table" then
                    victimAgent.health = clamp(math.floor(nextHp * 100 + 0.5), 0, 100)
                end
                killed = (nextHp <= 0)
            end
        end

        if type(victimAgent) == "table" then
            victimAgent.needs = (type(victimAgent.needs) == "table") and victimAgent.needs or {}
            victimAgent.needs.injury = clamp((tonumber(victimAgent.needs.injury) or 0) + dmg * 0.25, 0, 1.0)
            Combat.onNpcDamagedBy(victimAgent, victimEnc, agent, enclave, dmg, actor)
        end

        if killed then
            if not isDeadActor(targetActor) then
                local zmd = getMd(targetActor)
                if zmd then
                    zmd.KL_KilledByNPC = true
                end
                if not callIf(targetActor, "Kill", actor) then
                    callIf(targetActor, "Kill", nil)
                end
            end
            if type(victimAgent) == "table" then
                victimAgent.health = 0
                if KL.NPCBrain and type(KL.NPCBrain.onAgentKilled) == "function" and victimAgent.id ~= nil then
                    pcall(KL.NPCBrain.onAgentKilled, victimAgent.id, "combat")
                end
            end
        end

        return true, { damage = dmg, living = true, killed = killed, target = targetActor }
    end

    callIf(targetActor, "setHitReaction", (prof and prof.ranged) and "Shot" or "HeadTop")
    callIf(targetActor, "setStaggerBack", true)
    local okH, hp = callIf(targetActor, "getHealth")
    if okH and type(hp) == "number" then
        local nextHp = math.max(0, hp - dmg)
        callIf(targetActor, "setHealth", nextHp)
        if nextHp <= 0 and not isDeadActor(targetActor) then
            killed = true
            local zmd = getMd(targetActor)
            if zmd then
                zmd.KL_KilledByNPC = true
            end
            if not callIf(targetActor, "Kill", actor) then
                callIf(targetActor, "Kill", nil)
            end
        end
    end

    return true, { damage = dmg, living = false, killed = killed, target = targetActor }
end

local function defaultStrikeThreat(actor, _, cell, threat, profile, agent, enclave)
    Combat.executeNpcAttack(actor, agent, enclave, threat, profile, {
        cell = cell,
        skipCooldown = true,
    })
end

-------------------------------------------------------------------------------
-- Helper: Compute Flank/Cover Reposition Target
-------------------------------------------------------------------------------
local function pickRepositionTarget(ax, ay, threat, coverPositions, occupiedPositions, walkCheckFn, key, desiredDist)
    local T = KL.AITactics
    if type(coverPositions) == "table" and #coverPositions > 0
        and T and type(T.selectBestCoverPosition) == "function" then
        local cov = T.selectBestCoverPosition(ax, ay, threat.x, threat.y, coverPositions, occupiedPositions)
        if cov and type(cov.x) == "number" and type(cov.y) == "number" then
            return cov.x, cov.y, true
        end
    end
    if T and type(T.computeFlankPoint) == "function" then
        local okF, fx, fy = pcall(T.computeFlankPoint, ax, ay, threat.x, threat.y, key, desiredDist or 6.0, walkCheckFn)
        if okF and type(fx) == "number" and type(fy) == "number" then
            return fx, fy, false
        end
    end
    return threat.x, threat.y, false
end

-------------------------------------------------------------------------------
-- Finite Ammo & Backup Melee Helpers
-------------------------------------------------------------------------------
function _f.usesBrainAmmo(agent)
    if type(agent) ~= "table" then
        return false
    end
    if (tonumber(agent.magCapacity) or 0) <= 0 then
        return false
    end
    local B = KL.NPCBrain
    return B ~= nil
        and type(B.getAgentAmmoInfo) == "function"
        and type(B.consumeAgentAmmo) == "function"
        and type(B.reloadAgentMagazine) == "function"
end

function _f.getMagAndReserve(key, agent, profile)
    if _f.usesBrainAmmo(agent) then
        local info = KL.NPCBrain.getAgentAmmoInfo(agent)
        _ammoState[key] = info.magRounds
        _reserveAmmo[key] = info.reserveAmmo
        return info.magRounds, info.magCapacity, info.reserveAmmo, true
    end
    local cap = math.max(0, math.floor(tonumber(profile and profile.magSize) or 0))
    if _ammoState[key] == nil then
        _ammoState[key] = cap
    elseif _ammoState[key] > cap then
        _ammoState[key] = cap
    end
    if _reserveAmmo[key] == nil then
        if type(agent) == "table" and tonumber(agent.reserveAmmo) ~= nil then
            _reserveAmmo[key] = math.max(0, math.floor(tonumber(agent.reserveAmmo)))
        else
            _reserveAmmo[key] = cap
        end
    end
    return _ammoState[key], cap, _reserveAmmo[key], false
end

function _f.consumeOneRound(key, agent, profile)
    if _f.usesBrainAmmo(agent) then
        local remMag, remRes, outNow = KL.NPCBrain.consumeAgentAmmo(agent, 1)
        _ammoState[key] = remMag
        _reserveAmmo[key] = remRes
        return remMag, remRes, outNow
    end
    local cap = math.max(0, math.floor(tonumber(profile and profile.magSize) or 0))
    local curMag = math.max(0, (_ammoState[key] or cap) - 1)
    _ammoState[key] = curMag
    local curRes = math.max(0, tonumber(_reserveAmmo[key]) or 0)
    local outNow = (cap > 0 and curMag <= 0 and curRes <= 0)
    if type(agent) == "table" then
        agent.outOfAmmo = outNow
        if type(agent.needs) == "table" and agent.needs.ammoRatio ~= nil then
            if outNow then
                agent.needs.ammoRatio = 0.0
            else
                agent.needs.ammoRatio = clamp((tonumber(agent.needs.ammoRatio) or 0.85) - Combat.AMMO_SHOT_COST, 0.0, 1.0)
            end
        end
    end
    return curMag, curRes, outNow
end

function _f.finishReload(key, agent, profile)
    if _f.usesBrainAmmo(agent) then
        local okRel, taken, magR, resR = KL.NPCBrain.reloadAgentMagazine(agent)
        _ammoState[key] = magR
        _reserveAmmo[key] = resR
        return okRel, taken, magR, resR
    end
    local cap = math.max(0, math.floor(tonumber(profile and profile.magSize) or 0))
    local curMag = math.max(0, tonumber(_ammoState[key]) or 0)
    local curRes = math.max(0, tonumber(_reserveAmmo[key]) or 0)
    local taken = math.min(math.max(0, cap - curMag), curRes)
    _ammoState[key] = curMag + taken
    _reserveAmmo[key] = curRes - taken
    local outNow = (cap > 0 and _ammoState[key] <= 0 and _reserveAmmo[key] <= 0)
    if type(agent) == "table" then
        agent.outOfAmmo = outNow
        if outNow and type(agent.needs) == "table" then
            agent.needs.ammoRatio = 0.0
        end
    end
    return taken > 0, taken, _ammoState[key], _reserveAmmo[key]
end

function _f.switchToBackupMelee(key, actor, agent, enclave, threat, barkFn, setAimFn)
    _reloadUntil[key] = nil
    if type(agent) == "table" then
        agent.outOfAmmo = true
        if type(agent.needs) == "table" then
            agent.needs.ammoRatio = 0.0
        end
    end
    if setAimFn then
        setAimFn(key, actor, false)
    end
    if KL.EnclaveWorld and type(KL.EnclaveWorld.playDryClick) == "function" then
        pcall(KL.EnclaveWorld.playDryClick, actor)
    else
        local okE, emitter = callIf(actor, "getEmitter")
        if okE and emitter and safeIndex(emitter, "playSound") then
            callIf(emitter, "playSound", "Stormy9mmClick")
        end
    end
    local barked = nil
    if barkFn then
        local okB, resB = pcall(barkFn, actor, agent, enclave, "OUT_OF_AMMO", {
            threatX = threat and threat.x,
            threatY = threat and threat.y,
            isRaider = threat and threat.living,
        })
        if okB and type(resB) == "string" and resB ~= "" then
            barked = resB
        end
    end
    if not barked and KL.EnclaveWorld and type(KL.EnclaveWorld.sayOverhead) == "function"
        and type(agent) == "table" and agent.id ~= nil then
        pcall(KL.EnclaveWorld.sayOverhead, agent.id, "Out of ammo! Switching to melee!", 1.0, 0.65, 0.30)
    end
    if KL.EnclaveWorld and type(KL.EnclaveWorld.equipBackupMelee) == "function" then
        pcall(KL.EnclaveWorld.equipBackupMelee, actor, agent)
    end
    local swapped = Combat.getWeaponProfile(actor)
    if swapped and not swapped.ranged then
        return swapped
    end
    return Combat.WEAPON_PROFILES.BaseballBat
end

-------------------------------------------------------------------------------
-- Main Per-NPC Combat Step
-------------------------------------------------------------------------------
function Combat.stepNpcCombat(actor, agent, enclave, playerObj, isEscort, hooks)
    local h = (type(hooks) == "table") and hooks or {}
    local isDeadFn = (type(h.isDead) == "function") and h.isDead or isDeadActor
    local getXYFn = (type(h.getActorXY) == "function") and h.getActorXY or actorXY
    local getCellFn = (type(h.getCell) == "function") and h.getCell or getCellSafe
    local nowTick = (type(h.getTick) == "function") and (tonumber(h.getTick()) or _tick) or _tick

    if not actor or not agent or isDeadFn(actor) then
        return false, nil, "IDLE"
    end

    local key = getActorKey(agent, actor)
    local cell = getCellFn()
    local ax, ay = getXYFn(actor)
    if not cell or not ax or not ay then
        return false, nil, "IDLE"
    end

    if agent.escortPlayerId ~= nil and agent.companionStance == "PASSIVE"
        and not _f.isSelfDefenseActive(agent, nowTick) then
        _currentTarget[key] = nil
        _losBlockedTicks[key] = 0
        agent._combatTargetId = nil
        agent._combatTargetKind = nil
        if type(h.setAimFn) == "function" then
            h.setAimFn(key, actor, false)
        end
        return false, nil, "IDLE"
    end

    local profile = Combat.getWeaponProfile(actor)
    local acquireRange = tonumber(h.range)
    if not acquireRange then
        if profile.ranged then
            acquireRange = math.max(profile.range or 12.0, profile.chaseRange or 16.0)
        else
            acquireRange = profile.chaseRange or 10.0
        end
    end

    -- Drop dead current target immediately
    local prevTarget = _currentTarget[key]
    if prevTarget ~= nil and isDeadFn(prevTarget) then
        _currentTarget[key] = nil
        _losBlockedTicks[key] = 0
    end

    local refs = { { ax, ay } }
    if isEscort and playerObj and not isDeadFn(playerObj) then
        local px, py = getXYFn(playerObj)
        if px and py then
            refs[#refs + 1] = { px, py }
        end
    end

    local acqOpts = {
        includeRaiders = (h.includeRaiders ~= false),
        raidActors = h.raidActors,
        actorsByAgentId = h.actorsByAgentId,
        enclave = enclave,
        playerObj = playerObj,
        isEscort = isEscort and true or false,
        nowTick = nowTick,
        allowLowCover = true,
    }

    local threat = Combat.acquireTarget(cell, actor, agent, refs, acquireRange, acqOpts)
    if not threat then
        _currentTarget[key] = nil
        _losBlockedTicks[key] = 0
        if type(h.setAimFn) == "function" then
            h.setAimFn(key, actor, false)
        end
        return false, nil, "IDLE"
    end

    if _currentTarget[key] ~= threat.z then
        _currentTarget[key] = threat.z
        _losBlockedTicks[key] = 0
    end

    local coverPositions = h.coverPositions
    if type(coverPositions) ~= "table" and type(enclave) == "table"
        and type(enclave.layoutMeta) == "table" then
        coverPositions = enclave.layoutMeta.coverPositions
    end

    local dist = threat.dist or dist2D(ax, ay, threat.x, threat.y)
    local hasLOS = (threat.hasLOS == true)
    local moveFn = (type(h.moveFn) == "function") and h.moveFn or nil
    local stopFn = (type(h.stopFn) == "function") and h.stopFn or nil
    local strikeFn = (type(h.strikeFn) == "function") and h.strikeFn or defaultStrikeThreat
    local setAimFn = (type(h.setAimFn) == "function") and h.setAimFn or nil
    local barkFn = (type(h.barkFn) == "function") and h.barkFn or nil

    -- Finite magazine, reserve reload, and out-of-ammo melee swap for ranged weapons
    if profile.ranged and (profile.magSize or 0) > 0 then
        local magRounds, _, reserveAmmo = _f.getMagAndReserve(key, agent, profile)

        if _reloadUntil[key] ~= nil then
            if nowTick < _reloadUntil[key] then
                if setAimFn then
                    setAimFn(key, actor, false)
                end
                if dist < Combat.RANGED_KITE_TRIGGER_DIST and moveFn then
                    local T = KL.AITactics
                    if T and type(T.computeKitePoint) == "function" then
                        local okK, kx, ky = pcall(T.computeKitePoint, ax, ay, threat.x, threat.y, Combat.RANGED_KITE_DESIRED_DIST, h.walkCheckFn)
                        if okK and type(kx) == "number" and type(ky) == "number" then
                            moveFn(actor, key, kx, ky, true, { combat = true, kite = true })
                        end
                    end
                end
                return true, threat, "RELOAD"
            else
                _reloadUntil[key] = nil
                local reloaded = _f.finishReload(key, agent, profile)
                magRounds, _, reserveAmmo = _f.getMagAndReserve(key, agent, profile)
                if not reloaded and magRounds <= 0 then
                    profile = _f.switchToBackupMelee(key, actor, agent, enclave, threat, barkFn, setAimFn)
                end
            end
        end

        if profile.ranged and magRounds <= 0 then
            if reserveAmmo > 0 then
                local relTicks = profile.reloadTicks or 90
                _reloadUntil[key] = nowTick + relTicks
                if setAimFn then
                    setAimFn(key, actor, false)
                end
                if KL.EnclaveWorld and type(KL.EnclaveWorld.triggerReloadAnim) == "function" then
                    pcall(KL.EnclaveWorld.triggerReloadAnim, actor, agent, relTicks)
                end
                if barkFn then
                    barkFn(actor, agent, enclave, "RELOADING", {
                        threatX = threat.x,
                        threatY = threat.y,
                        isRaider = threat.living,
                    })
                end
                return true, threat, "RELOAD"
            else
                profile = _f.switchToBackupMelee(key, actor, agent, enclave, threat, barkFn, setAimFn)
            end
        end
    end

    -- Anti-wall-stare safeguard when LOS is blocked
    if not hasLOS then
        local blockedCount = (_losBlockedTicks[key] or 0) + 1
        _losBlockedTicks[key] = blockedCount
        local limit = tonumber(h.losBlockedLimit) or Combat.LOS_BLOCKED_THRESHOLD

        if blockedCount >= limit then
            blacklistTarget(key, threat.z, nowTick, h.blacklistTicks or Combat.BLACKLIST_DURATION_TICKS)
            _currentTarget[key] = nil
            _losBlockedTicks[key] = 0

            -- Immediately attempt to switch to an unblocked target
            local altThreat = Combat.acquireTarget(cell, actor, agent, refs, acquireRange, acqOpts)
            if altThreat and altThreat.hasLOS then
                threat = altThreat
                _currentTarget[key] = threat.z
                dist = threat.dist or dist2D(ax, ay, threat.x, threat.y)
                hasLOS = true
            else
                if setAimFn then
                    setAimFn(key, actor, false)
                end
                if moveFn then
                    local rx, ry = pickRepositionTarget(ax, ay, threat, coverPositions, h.occupiedPositions, h.walkCheckFn, key, profile.ranged and 6.5 or 2.5)
                    moveFn(actor, key, rx, ry, true, { combat = true, reposition = true })
                end
                return true, threat, "REPOSITION"
            end
        else
            if not profile.ranged and dist <= (profile.chaseRange or 10.0) then
                if moveFn then
                    moveFn(actor, key, threat.x, threat.y, dist > 3.2, { combat = true, melee = true })
                end
                return true, threat, "PURSUE"
            end
            if setAimFn then
                setAimFn(key, actor, false)
            end
            if moveFn then
                local rx, ry = pickRepositionTarget(ax, ay, threat, coverPositions, h.occupiedPositions, h.walkCheckFn, key, 6.0)
                moveFn(actor, key, rx, ry, true, { combat = true, reposition = true })
            end
            return true, threat, "REPOSITION"
        end
    else
        _losBlockedTicks[key] = 0
    end

    local lastShot = _lastShotTick[key]
    local cooldown = profile.cooldownTicks or 28
    local readyToStrike = (lastShot == nil) or ((nowTick - lastShot) >= cooldown)

    -- Ranged combat flow
    if profile.ranged then
        if dist <= (profile.range or 12.0) then
            callIf(actor, "faceLocation", threat.x, threat.y)
            if readyToStrike then
                if stopFn then
                    stopFn(key)
                end
                if setAimFn then
                    setAimFn(key, actor, true, threat.x, threat.y, threat.z)
                end
                _lastShotTick[key] = nowTick
                if (profile.magSize or 0) > 0 then
                    _f.consumeOneRound(key, agent, profile)
                elseif type(agent.needs) == "table" and agent.needs.ammoRatio ~= nil then
                    agent.needs.ammoRatio = clamp((tonumber(agent.needs.ammoRatio) or 0.85) - Combat.AMMO_SHOT_COST, 0.0, 1.0)
                end

                strikeFn(actor, key, cell, threat, profile, agent, enclave)

                if enclave and KL.AITactics and type(KL.AITactics.reportCampThreat) == "function" then
                    pcall(KL.AITactics.reportCampThreat, enclave.id, threat.x, threat.y, 1, threat.living)
                end
                if barkFn then
                    barkFn(actor, agent, enclave, threat.living and "CONTACT_RAIDER" or "CONTACT_ZOMBIE", {
                        threatX = threat.x,
                        threatY = threat.y,
                        isRaider = threat.living,
                    })
                end
                if isDeadFn(threat.z) then
                    _currentTarget[key] = nil
                end
                return true, threat, "FIRE"
            end

            -- On cooldown: kite if threat is dangerously close
            if dist < Combat.RANGED_KITE_TRIGGER_DIST and moveFn then
                if setAimFn then
                    setAimFn(key, actor, false)
                end
                local kx, ky = nil, nil
                local T = KL.AITactics
                if T and type(T.computeKitePoint) == "function" then
                    local okK, tx, ty = pcall(T.computeKitePoint, ax, ay, threat.x, threat.y, Combat.RANGED_KITE_DESIRED_DIST, h.walkCheckFn)
                    if okK and type(tx) == "number" and type(ty) == "number" then
                        kx, ky = tx, ty
                    end
                end
                if not kx or not ky then
                    local dx = ax - threat.x
                    local dy = ay - threat.y
                    local d = math.sqrt(dx * dx + dy * dy)
                    if d < 0.01 then
                        dx, dy, d = 1, 0, 1
                    end
                    kx = ax + (dx / d) * Combat.RANGED_KITE_DESIRED_DIST
                    ky = ay + (dy / d) * Combat.RANGED_KITE_DESIRED_DIST
                end
                moveFn(actor, key, kx, ky, true, { combat = true, kite = true })
                return true, threat, "KITE"
            end

            -- On cooldown: hold or step into nearby tactical cover
            local T = KL.AITactics
            if type(coverPositions) == "table" and #coverPositions > 0
                and T and type(T.selectBestCoverPosition) == "function" then
                local cov = T.selectBestCoverPosition(ax, ay, threat.x, threat.y, coverPositions, h.occupiedPositions)
                if cov and type(cov.x) == "number" and type(cov.y) == "number" then
                    local cDist = dist2D(ax, ay, cov.x, cov.y)
                    if cDist <= 1.25 then
                        if stopFn then
                            stopFn(key)
                        end
                        if setAimFn then
                            setAimFn(key, actor, true, threat.x, threat.y, threat.z)
                        end
                        return true, threat, "COVER_HOLD"
                    elseif cDist <= 8.0 and moveFn then
                        moveFn(actor, key, cov.x, cov.y, true, { combat = true, cover = true })
                        return true, threat, "COVER_HOLD"
                    end
                end
            end

            if setAimFn then
                setAimFn(key, actor, true, threat.x, threat.y, threat.z)
            end
            return true, threat, "COOLDOWN"
        end

        -- Out of firing range, within chase/acquisition range: advance or take forward cover
        if moveFn then
            local rx, ry, isCov = pickRepositionTarget(ax, ay, threat, coverPositions, h.occupiedPositions, h.walkCheckFn, key, (profile.range or 12.0) * 0.75)
            if isCov and dist2D(rx, ry, threat.x, threat.y) <= (profile.range or 12.0) then
                moveFn(actor, key, rx, ry, true, { combat = true, cover = true })
                return true, threat, "REPOSITION"
            end
            moveFn(actor, key, threat.x, threat.y, dist > 6.0, { combat = true })
        end
        return true, threat, "PURSUE"
    end

    -- Melee combat flow (pursuit up to chaseRange = 10 tiles)
    if dist <= (profile.range or 1.95) then
        callIf(actor, "faceLocation", threat.x, threat.y)
        if stopFn then
            stopFn(key)
        end
        if readyToStrike then
            _lastShotTick[key] = nowTick
            strikeFn(actor, key, cell, threat, profile, agent, enclave)
            if enclave and KL.AITactics and type(KL.AITactics.reportCampThreat) == "function" then
                pcall(KL.AITactics.reportCampThreat, enclave.id, threat.x, threat.y, 1, threat.living)
            end
            if barkFn then
                barkFn(actor, agent, enclave, threat.living and "CONTACT_RAIDER" or "CONTACT_ZOMBIE", {
                    threatX = threat.x,
                    threatY = threat.y,
                    isRaider = threat.living,
                })
            end
            if isDeadFn(threat.z) then
                _currentTarget[key] = nil
            end
            return true, threat, "MELEE"
        end
        return true, threat, "COOLDOWN"
    end

    if dist <= (profile.chaseRange or 10.0) then
        if moveFn then
            moveFn(actor, key, threat.x, threat.y, dist > 3.2, { combat = true, melee = true })
        end
        return true, threat, "PURSUE"
    end

    return false, nil, "IDLE"
end

-------------------------------------------------------------------------------
-- Bidirectional Zombie -> NPC Aggro & Melee Engagement
-------------------------------------------------------------------------------
local function applyZombieMeleeDamage(npcEntry, healthDmg, injuryDelta, minHealthFloor, allowLethal, killerZombie)
    local actor = npcEntry.actor
    local agent = npcEntry.agent
    local isRaider = npcEntry.isRaider
    local lethal = allowLethal or isRaider

    if type(agent) == "table" then
        if type(agent.needs) ~= "table" then
            agent.needs = {}
        end
        local maxInj = lethal and 1.0 or 0.85
        agent.needs.injury = clamp((tonumber(agent.needs.injury) or 0) + injuryDelta, 0, maxInj)
    end

    local killed = false
    local okB, bd = callIf(actor, "getBodyDamage")
    if okB and bd and safeIndex(bd, "ReduceGeneralHealth") then
        local okOBH, obh = callIf(bd, "getOverallBodyHealth")
        if okOBH and type(obh) == "number" then
            local effDmg = healthDmg
            if not lethal then
                effDmg = math.min(healthDmg, math.max(0, obh - minHealthFloor))
            end
            if effDmg > 0 then
                callIf(bd, "ReduceGeneralHealth", effDmg)
            end
            local okAfter, afterObh = callIf(bd, "getOverallBodyHealth")
            local finalObh = (okAfter and type(afterObh) == "number") and afterObh or (obh - effDmg)
            if type(agent) == "table" then
                agent.health = clamp(math.floor(finalObh + 0.5), 0, 100)
            end
            if lethal and finalObh <= 0 then
                killed = true
            end
        else
            callIf(bd, "ReduceGeneralHealth", healthDmg)
            local okH, hp = callIf(actor, "getHealth")
            if okH and type(hp) == "number" then
                if type(agent) == "table" then
                    agent.health = clamp(math.floor(hp * 100 + 0.5), 0, 100)
                end
                if lethal and hp <= 0 then
                    killed = true
                end
            end
        end
    else
        local okH, hp = callIf(actor, "getHealth")
        if okH and type(hp) == "number" then
            local normFloor = lethal and 0.0 or clamp(minHealthFloor / 100.0, 0.05, 0.50)
            local normDmg = healthDmg / 100.0
            local nextHp = math.max(normFloor, hp - normDmg)
            callIf(actor, "setHealth", nextHp)
            if type(agent) == "table" then
                agent.health = clamp(math.floor(nextHp * 100 + 0.5), 0, 100)
            end
            if lethal and nextHp <= 0 then
                killed = true
            end
        end
    end

    if killed then
        if not isDeadActor(actor) then
            if not callIf(actor, "Kill", killerZombie) then
                callIf(actor, "Kill", nil)
            end
        end
        if type(agent) == "table" then
            agent.health = 0
            if KL.NPCBrain and type(KL.NPCBrain.onAgentKilled) == "function" and agent.id ~= nil then
                pcall(KL.NPCBrain.onAgentKilled, agent.id, "combat")
            end
        end
    end
end

function Combat.updateZombieVsNpcAggro(cell, livingNpcs, playerObj, opts)
    local stats = { scanned = 0, aggroed = 0, attacks = 0, cleared = 0 }
    if not cell or type(livingNpcs) ~= "table" then
        return stats
    end

    local o = (type(opts) == "table") and opts or {}
    local aggroRange = tonumber(o.aggroRange) or Combat.DEFAULT_AGGRO_RANGE
    local playerPriorityRange = tonumber(o.playerPriorityRange) or Combat.DEFAULT_PLAYER_PRIORITY_RANGE
    local playerCloserMargin = tonumber(o.playerCloserMargin) or Combat.DEFAULT_PLAYER_CLOSER_MARGIN
    local pathThrottle = tonumber(o.pathThrottleTicks) or Combat.DEFAULT_Z_PATH_THROTTLE_TICKS
    local meleeRange = tonumber(o.meleeRange) or Combat.DEFAULT_Z_MELEE_RANGE
    local meleeCooldown = tonumber(o.meleeCooldownTicks) or Combat.DEFAULT_Z_MELEE_COOLDOWN_TICKS
    local meleeHealthDmg = tonumber(o.meleeHealthDamage) or Combat.DEFAULT_Z_MELEE_HEALTH_DMG
    local meleeInjuryDelta = tonumber(o.meleeInjuryDelta) or Combat.DEFAULT_Z_MELEE_INJURY_DELTA
    local minHealthFloor = tonumber(o.minHealthFloor) or Combat.DEFAULT_FRIENDLY_HEALTH_FLOOR
    local defaultLethal = true
    if KL.Config and type(KL.Config.get) == "function" then
        local okCfg, cfgVal = pcall(KL.Config.get, "LethalNpcCombat")
        if okCfg and type(cfgVal) == "boolean" then
            defaultLethal = cfgVal
        end
    end
    local allowLethal = defaultLethal
    if o.allowLethalNpcDamage ~= nil then
        allowLethal = (o.allowLethalNpcDamage == true)
    end
    local nowTick = tonumber(o.nowTick) or _tick
    local scanLimit = tonumber(o.scanLimit) or 160

    -- Collect valid living NPCs (strictly excluding zombies, dead actors, and non-hostile factions)
    local validNpcs = {}
    local npcSet = {}
    local ignoredNpcSet = {}
    for i = 1, #livingNpcs do
        local raw = livingNpcs[i]
        local actor, agent, enclave = nil, nil, nil
        if type(raw) == "table" and raw.actor ~= nil then
            actor = raw.actor
            agent = raw.agent
            enclave = raw.enclave
        else
            actor = raw
        end
        if actor and not isDeadActor(actor) and isLivingModel(actor) then
            local nx, ny = actorXY(actor)
            if nx and ny then
                local md = getMd(actor)
                if agent == nil and md and md.KL_AgentId ~= nil then
                    agent, enclave = _f.lookupAgent(md.KL_AgentId)
                elseif agent ~= nil and enclave == nil and agent.enclaveId ~= nil then
                    local _, foundEnc = _f.lookupAgent(agent.id)
                    enclave = foundEnc
                end
                local npcFaction = _f.getFactionForActor(actor, agent, enclave)
                if _f.areZombiesHostileTo(npcFaction) then
                    local entry = {
                        actor = actor,
                        agent = agent,
                        enclave = enclave,
                        faction = npcFaction,
                        x = nx,
                        y = ny,
                        z = readActorZ(actor),
                        isRaider = (md and md.KL_IsRaider == true) or (npcFaction == "RAIDER"),
                    }
                    validNpcs[#validNpcs + 1] = entry
                    npcSet[actor] = true
                else
                    ignoredNpcSet[actor] = true
                end
            end
        end
    end

    local px, py, pz = nil, nil, 0
    if playerObj and not isDeadActor(playerObj) then
        px, py = actorXY(playerObj)
        pz = readActorZ(playerObj)
    end

    -- Bound per-zombie throttle caches so long sessions stay lean
    local zCacheCount = 0
    for _ in pairs(_zAggroTick) do
        zCacheCount = zCacheCount + 1
        if zCacheCount > 512 then
            _zAggroTick = {}
            _zAttackTick = {}
            break
        end
    end

    local zList = getCellList(cell, "getZombieList")
    if not zList then
        return stats
    end

    forEachInList(zList, function(z)
        if stats.scanned >= scanLimit then
            return true
        end
        if not z or isDeadActor(z) then
            return nil
        end
        stats.scanned = stats.scanned + 1

        -- Strip stale KL identity tags if a living NPC reanimated as a zombie
        local zmd = getMd(z)
        if zmd and zmd.KL_IsLivingModel == true then
            stripKLIdentityTags(z)
        end

        local okCur, curTarget = callIf(z, "getTarget")
        if okCur and curTarget ~= nil and (isDeadActor(curTarget) or ignoredNpcSet[curTarget] == true) then
            callIf(z, "setTarget", nil)
            curTarget = nil
            stats.cleared = stats.cleared + 1
        end

        local okU, useless = callIf(z, "isUseless")
        if okU and useless == true then
            return nil
        end

        if #validNpcs == 0 then
            return nil
        end

        local zx, zy = actorXY(z)
        if not zx or not zy then
            return nil
        end
        local zz = readActorZ(z)

        -- Locate nearest visible/audible living NPC on same Z within aggroRange
        local bestNpc = nil
        local bestDist = aggroRange + 0.001
        for i = 1, #validNpcs do
            local npc = validNpcs[i]
            if npc.z == zz then
                local d = dist2D(zx, zy, npc.x, npc.y)
                if d <= aggroRange and d < bestDist then
                    if d <= 8.0 or Combat.hasCombatLOS(cell, z, npc.actor, true) then
                        bestDist = d
                        bestNpc = npc
                    end
                end
            end
        end

        if not bestNpc then
            return nil
        end

        -- Preserve close human-player priority
        if px and py and zz == pz then
            local pDist = dist2D(zx, zy, px, py)
            local playerHasPriority = (pDist <= playerPriorityRange)
                or ((pDist + playerCloserMargin) < bestDist and Combat.hasCombatLOS(cell, z, playerObj, true))
            if playerHasPriority then
                if curTarget ~= nil and npcSet[curTarget] then
                    callIf(z, "setTarget", playerObj)
                end
                return nil
            end
        end

        -- Drive Zombie -> NPC aggro (throttled per zombie)
        local lastAggro = _zAggroTick[z]
        local targetChanged = (curTarget ~= bestNpc.actor)
        if targetChanged or lastAggro == nil or (nowTick - lastAggro) >= pathThrottle then
            _zAggroTick[z] = nowTick
            callIf(z, "spotted", bestNpc.actor, true)
            callIf(z, "setTarget", bestNpc.actor)
            callIf(z, "setTargetSeenTime", 0.5)
            callIf(z, "pathToCharacter", bestNpc.actor)
            stats.aggroed = stats.aggroed + 1
        end

        -- Zombie melee engagement against NPC
        if bestDist <= meleeRange and Combat.hasCombatLOS(cell, z, bestNpc.actor, true) then
            local lastAtk = _zAttackTick[z]
            if lastAtk == nil or (nowTick - lastAtk) >= meleeCooldown then
                _zAttackTick[z] = nowTick
                callIf(z, "faceLocation", bestNpc.x, bestNpc.y)
                applyZombieMeleeDamage(bestNpc, meleeHealthDmg, meleeInjuryDelta, minHealthFloor, allowLethal, z)
                if bestNpc.agent then
                    Combat.onNpcDamagedBy(bestNpc.agent, bestNpc.enclave, nil, nil, meleeHealthDmg, z)
                end
                if bestNpc.enclave and KL.AITactics and type(KL.AITactics.reportCampThreat) == "function" then
                    pcall(KL.AITactics.reportCampThreat, bestNpc.enclave.id, zx, zy, 1, false)
                end
                stats.attacks = stats.attacks + 1
            end
        end

        return nil
    end)

    return stats
end

-------------------------------------------------------------------------------
-- Staggered 6-Tick Combat Runner
-------------------------------------------------------------------------------
function Combat.tickCombat(hooks)
    local h = (type(hooks) == "table") and hooks or {}
    local interval = tonumber(h.interval) or Combat.DEFAULT_TICK_INTERVAL
    local nowTick
    if type(h.getTick) == "function" then
        nowTick = tonumber(h.getTick()) or _tick
    else
        _tick = _tick + 1
        nowTick = _tick
    end

    if _lastTickCombatRun ~= nil and (nowTick - _lastTickCombatRun) < interval then
        return false, nil
    end
    _lastTickCombatRun = nowTick

    local cell = (type(h.getCell) == "function") and h.getCell() or h.cell or getCellSafe()
    if not cell then
        return false, nil
    end

    local livingNpcs = nil
    if type(h.getLivingNpcs) == "function" then
        livingNpcs = h.getLivingNpcs()
    elseif type(h.livingNpcs) == "table" then
        livingNpcs = h.livingNpcs
    end
    if type(livingNpcs) ~= "table" or #livingNpcs == 0 then
        return false, nil
    end

    local playerObj = nil
    if type(h.getPlayer) == "function" then
        playerObj = h.getPlayer()
    else
        playerObj = h.playerObj
    end

    local aggroOpts = {}
    if type(h.opts) == "table" then
        for k, v in pairs(h.opts) do
            aggroOpts[k] = v
        end
    end
    if aggroOpts.nowTick == nil then
        aggroOpts.nowTick = nowTick
    end

    local stats = Combat.updateZombieVsNpcAggro(cell, livingNpcs, playerObj, aggroOpts)
    return true, stats
end

return Combat
