-- KL_EnclaveWorld.lua
-- Materializes Knox Legacy enclaves into physical Build 42 world entities:
-- living human survivors (IsoSurvivor via KL_SurvivorVisuals) with peaceful /
-- hostile behavior gating, pathfinding movement, defensive combat, overhead
-- speech bubbles, fortified campsite props and warm camp lighting.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.EnclaveWorld = KnoxLegacy.EnclaveWorld or {}

local KL = KnoxLegacy
local EW = KL.EnclaveWorld

if not KL.SurvivorVisuals and type(require) == "function" then
    pcall(require, "KL_SurvivorVisuals")
end
if not KL.AITactics and type(require) == "function" then
    pcall(require, "KL_AI_Tactics")
end
if not KL.CampGenerator and type(require) == "function" then
    pcall(require, "KL_CampGenerator")
end
if not KL.CombatAI and type(require) == "function" then
    pcall(require, "KL_CombatAI")
end
if not KL.Factions and type(require) == "function" then
    pcall(require, "KL_Factions")
end

local function getSV()
    return KL.SurvivorVisuals
end

local function getTactics()
    return KL.AITactics
end

local function getDialogue()
    return KL.Dialogue
end

-- Runtime-only caches (never persisted in ModData)
local _actors = {}
local _caravanActors = {}
local _raidActors = {}
local _reinforceActors = {}
local _campLights = {}
local _pathing = {}
local _tick = 0
local _stats = { attempts = 0, successes = 0, failures = 0 }
local _cd = {
    lastDefenseHour = {},
    lastReinforcePulseHour = {},
    spawnCooldown = {},
    sessionSpawned = {},
    pathFailures = {},
    pathBackoff = {},
    lastAttackTick = {},
    hostileWarnTick = {},
    aiming = {},
    barkCooldown = {},
    aimWarnTick = {},
    deedCooldownTick = {},
    escortBarkTick = {},
    lastEnvBarkTick = {},
    lastBoardPosture = {},
    lastThreatPos = {},
    lastPlayerPos = {},
    wander = {},
    lastRoamerCheckTick = -9999,
    combatTickAccum = 0,
    combatTick = 0,
}
KL.ShotVFX = KL.ShotVFX or {}

local CFG = {
    DEFENSE_COOLDOWN_HOURS = 0.01,
    DEFENSE_SCAN_LIMIT = 150,
    DEFENSE_RANGE_PRIORITY = 12.0,
    DEFENSE_RANGE_DEFAULT = 10.0,
    ESCORT_FOLLOW_DIST = 3.5,
    ESCORT_FOLLOW_MIN = 2.2,
    ESCORT_FOLLOW_MAX = 3.8,
    ESCORT_WAIT_DRIFT = 2.5,
    ESCORT_TELEPORT_DIST = 45.0,
    CARAVAN_SYNC_RADIUS = 110.0,
    RAID_SYNC_RADIUS = 90.0,
    REINFORCE_FOLLOW_MIN = 4.0,
    REINFORCE_FOLLOW_MAX = 8.0,
    REINFORCE_PULSE_COOLDOWN_HOURS = 0.01,
    REINFORCE_DEFENSE_RANGE = 14.0,
    ENCLAVE_SYNC_RADIUS = 130,
    SYNC_TICK_STEP = 20,
    SPAWN_BACKOFF_TICKS = { 60, 180, 600 },
    SPAWN_MAX_ATTEMPTS = 5,
    SPAWN_BLOCK_EXPIRE_TICKS = 6000,
    SPAWN_RESET_DIST = 20.0,
    SPAWN_SEARCH_RADIUS = 10,
    DEATH_RESPAWN_TICKS = 3600,
    HOSTILE_ATTACK_COOLDOWN_TICKS = 105,
    HOSTILE_WARN_CAMP_TICKS = 120,
    HOSTILE_WARN_RAIDER_TICKS = 45,
    HOSTILE_MELEE_RANGE = 1.9,
    HOSTILE_RANGED_RANGE = 9.0,
    RAIDER_MIN_STANDOFF = 12.0,
    RAIDER_PREFERRED_STANDOFF = 15.0,
    FRIENDLY_REGEN = 0.005,
    BARK_COOLDOWN_TICKS = 180,
    AIM_WARN_COOLDOWN_TICKS = 240,
    DEED_COOLDOWN_TICKS = 180,
    LURE_COOLDOWN_TICKS = 900,
    ENV_BARK_COOLDOWN_TICKS = 900,
    ESCORT_BARK_COOLDOWN_TICKS = 360,
    RANGED_KITE_TRIGGER_DIST = 5.0,
    RANGED_KITE_DESIRED_DIST = 7.5,
    LOW_AMMO_THRESHOLD = 0.22,
    AMMO_SHOT_COST = 0.04,
    INJURED_ALLY_THRESHOLD = 0.35,
    MORALE_RETREAT_THRESHOLD = 0.22,
    CAMP_THREAT_SCAN_RANGE = 28.0,
    PLAYER_SAVE_RANGE = 24.0,
    AIM_WARN_RANGE_RANGED = 14.0,
    AIM_WARN_RANGE_MELEE = 8.0,
    COMBAT_TICK_STRIDE = 6,
    ROAMER_SYNC_RADIUS = 115.0,
    ROAMER_MAX_NEARBY = 3,
    ROAMER_WORLD_CAP = 16,
    ROAMER_SPAWN_MIN_DIST = 32.0,
    ROAMER_SPAWN_MAX_DIST = 82.0,
    ROAMER_SPAWN_CHECK_TICKS = 180,
    WANDER_DWELL_MIN_TICKS = 200,
    WANDER_DWELL_MAX_TICKS = 520,
    WANDER_LOOK_INTERVAL_TICKS = 140,
    WANDER_BARK_COOLDOWN_TICKS = 1200,
    WANDER_MAX_WALK_TICKS = 700,
}

local _loco = {
    byActor = {},
    lastRepathTick = {},
    knockdownTicks = {},
    RETARGET_DIST = 3.0,
    COMBAT_RETARGET_DIST = 2.0,
    REPATH_COOLDOWN = 35,
    URGENT_SHIFT_DIST = 4.0,
    STUCK_CHECK_TICKS = 20,
    STUCK_GRACE_TICKS = 30,
    STUCK_MIN_MOVE = 0.08,
    STUCK_LIMIT = 2,
    FAIL_COOLDOWN = 240,
    KNOCKDOWN_RECOVER_TICKS = 45,
    SQUAD_MIN_SEP = 2.1,
}

local _combat = {
    anim = {},
    aimTarget = {},
    flashes = {},
    lastSay = {},
    slotAmmo = {},
    clockTick = 0,
    lastClockMs = nil,
    clockMsAccum = 0,
    FIRE_ANIM_TICKS = 18,
    MELEE_ANIM_TICKS = 26,
    DEFAULT_RELOAD_TICKS = 140,
    AIM_TTL_TICKS = 180,
    SAY_DEDUPE_TICKS = 120,
    FLASH_TTL_MS = 140,
}

-------------------------------------------------------------------------------
-- Generic helpers
-------------------------------------------------------------------------------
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

local function getCellSafe()
    if type(getCell) ~= "function" then
        return nil
    end
    local ok, cell = pcall(getCell)
    if ok and cell then
        return cell
    end
    return nil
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

local function getMd(actor)
    local ok, md = callIf(actor, "getModData")
    if ok and type(md) == "table" then
        return md
    end
    return nil
end

local function isDeadActor(actor)
    local ok, dead = callIf(actor, "isDead")
    return ok and dead == true
end

local function isActorValid(actor)
    if not actor then
        return false
    end
    if isDeadActor(actor) then
        return false
    end
    if safeIndex(actor, "getCurrentSquare") then
        local ok, sq = callIf(actor, "getCurrentSquare")
        if not ok or not sq then
            return false
        end
    end
    return true
end

local KL_IDENTITY_KEYS = {
    "KL_IsLivingModel", "KL_IsSurvivor", "KL_AgentId", "KL_EnclaveId",
    "KL_CaravanId", "KL_RaidId", "KL_ReinforceId", "KL_DisplayName",
    "KL_Role", "KL_IsRaider", "KL_KitApplied", "KL_KitRanged",
    "KL_Outfit", "KL_IsFemale", "KL_KillCounted", "KL_SlotKey",
}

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

function EW.isLivingModel(actor)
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
local isLivingModel = EW.isLivingModel

local function retireActor(actor)
    if not actor then
        return
    end
    if type(_combat.releaseCombatPose) == "function" then
        _combat.releaseCombatPose(actor, false)
    end
    callIf(actor, "removeFromWorld")
    callIf(actor, "removeFromSquare")
end

local function getSquare(cell, x, y)
    if not cell then
        return nil
    end
    local ok, sq = callIf(cell, "getGridSquare", math.floor(x), math.floor(y), 0)
    if ok and sq then
        return sq
    end
    return nil
end

-------------------------------------------------------------------------------
-- Spawn retry backoff
-------------------------------------------------------------------------------
local function cooldownAllows(key, x, y)
    local entry = _cd.spawnCooldown[key]
    if not entry then
        return true
    end
    if x and y and entry.x and entry.y and KL.Util.dist2D(entry.x, entry.y, x, y) > CFG.SPAWN_RESET_DIST then
        _cd.spawnCooldown[key] = nil
        return true
    end
    if entry.attempts >= CFG.SPAWN_MAX_ATTEMPTS then
        if _tick - (entry.lastTick or 0) >= CFG.SPAWN_BLOCK_EXPIRE_TICKS then
            _cd.spawnCooldown[key] = nil
            return true
        end
        return false
    end
    return _tick >= (entry.nextTick or 0)
end

local function recordSpawnFailure(key, x, y)
    local entry = _cd.spawnCooldown[key]
    if not entry then
        entry = { nextTick = 0, attempts = 0 }
        _cd.spawnCooldown[key] = entry
    end
    entry.attempts = entry.attempts + 1
    local idx = math.min(entry.attempts, #CFG.SPAWN_BACKOFF_TICKS)
    entry.nextTick = _tick + CFG.SPAWN_BACKOFF_TICKS[idx]
    entry.lastTick = _tick
    entry.x = x
    entry.y = y
    _stats.failures = _stats.failures + 1
end

local function recordDeathCooldown(key, x, y)
    _cd.spawnCooldown[key] = { nextTick = _tick + CFG.DEATH_RESPAWN_TICKS, attempts = 0, lastTick = _tick, x = x, y = y }
end

-- Attempts one living survivor spawn near (cx, cy). Unloaded areas and active
-- cooldowns return nil without touching any Java spawn path.
local function trySpawnLiving(key, cell, cx, cy, radius, spec)
    local SV = getSV()
    if not SV or type(SV.createLivingSurvivor) ~= "function" then
        return nil
    end
    if type(SV.isAvailable) == "function" and not SV.isAvailable() then
        return nil
    end
    if not cell or tonumber(cx) == nil or tonumber(cy) == nil then
        return nil
    end
    if not cooldownAllows(key, cx, cy) then
        return nil
    end
    if not getSquare(cell, cx, cy) then
        return nil
    end

    _stats.attempts = _stats.attempts + 1
    local sq, sx, sy = SV.findSafeSpawnSquare(cell, cx, cy, radius or CFG.SPAWN_SEARCH_RADIUS)
    local actor = nil
    if sq and sx and sy then
        local ok, a = pcall(SV.createLivingSurvivor, cell, sx, sy, 0, spec)
        if ok and a then
            actor = a
        end
    end
    if not actor then
        recordSpawnFailure(key, cx, cy)
        return nil
    end
    _cd.spawnCooldown[key] = nil
    _stats.successes = _stats.successes + 1
    return actor
end

-------------------------------------------------------------------------------
-- Cell scanning (survivor list first, zombie list as legacy fallback)
-------------------------------------------------------------------------------
local function forEachInList(list, fn)
    if not list then
        return nil
    end
    local okS, total = callIf(list, "size")
    if not okS or type(total) ~= "number" or total <= 0 then
        return nil
    end
    local hasGet = false
    local okGCheck, gFn = pcall(function() return list.get end)
    if okGCheck and type(gFn) == "function" then
        hasGet = true
    end
    if not hasGet then
        return nil
    end
    for i = 0, total - 1 do
        local okG, obj = pcall(function() return list:get(i) end)
        if okG and obj then
            local res = fn(obj)
            if res ~= nil then
                return res
            end
        end
    end
    return nil
end

local function getCellList(cell, getter)
    local ok, list = callIf(cell, getter)
    if ok and list then
        return list
    end
    return nil
end

local function getLocalPlayerSafe()
    if KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        local ok, p = pcall(KL.Util.getLocalPlayer)
        if ok and p then
            return p
        end
    end
    if type(getSpecificPlayer) == "function" then
        local okS, sp = pcall(getSpecificPlayer, 0)
        if okS and sp and not isLivingModel(sp) then
            return sp
        end
    end
    return nil
end

local function findTaggedInCell(cell, mdKey, mdVal)
    if not cell or mdVal == nil then
        return nil, false
    end
    local localPlayer = getLocalPlayerSafe()
    local function matchObj(obj)
        if obj == localPlayer then
            return nil
        end
        local md = getMd(obj)
        if md and md[mdKey] == mdVal and isActorValid(obj) then
            if isZombieActor(obj) and md.KL_IsLivingModel == true then
                stripKLIdentityTags(obj)
                return nil
            end
            return obj
        end
        return nil
    end
    local livingObj = forEachInList(getCellList(cell, "getObjectListForLua") or getCellList(cell, "getObjectList"), matchObj)
    if livingObj then
        return livingObj, not isLivingModel(livingObj)
    end
    local living = forEachInList(getCellList(cell, "getSurvivorList"), matchObj)
    if living and not isZombieActor(living) then
        return living, false
    end
    local legacy = forEachInList(getCellList(cell, "getZombieList"), matchObj)
    if legacy then
        return legacy, true
    end
    return nil, false
end

local function findAllTagged(cell, mdKey, mdVal)
    local living, legacy = {}, {}
    local seen = {}
    if not cell or mdVal == nil then
        return living, legacy
    end
    local localPlayer = getLocalPlayerSafe()
    forEachInList(getCellList(cell, "getObjectListForLua") or getCellList(cell, "getObjectList"), function(obj)
        if obj ~= localPlayer and not seen[obj] then
            local md = getMd(obj)
            if md and md[mdKey] == mdVal and isActorValid(obj) then
                seen[obj] = true
                if isZombieActor(obj) and md.KL_IsLivingModel == true then
                    stripKLIdentityTags(obj)
                elseif isLivingModel(obj) then
                    living[#living + 1] = obj
                else
                    legacy[#legacy + 1] = obj
                end
            end
        end
        return nil
    end)
    forEachInList(getCellList(cell, "getSurvivorList"), function(obj)
        if obj ~= localPlayer and not seen[obj] then
            local md = getMd(obj)
            if md and md[mdKey] == mdVal and isActorValid(obj) then
                seen[obj] = true
                if isZombieActor(obj) then
                    if md.KL_IsLivingModel == true then
                        stripKLIdentityTags(obj)
                    else
                        legacy[#legacy + 1] = obj
                    end
                else
                    living[#living + 1] = obj
                end
            end
        end
        return nil
    end)
    forEachInList(getCellList(cell, "getZombieList"), function(obj)
        if obj ~= localPlayer and not seen[obj] then
            local md = getMd(obj)
            if md and md[mdKey] == mdVal and isActorValid(obj) then
                seen[obj] = true
                if md.KL_IsLivingModel == true then
                    stripKLIdentityTags(obj)
                else
                    legacy[#legacy + 1] = obj
                end
            end
        end
        return nil
    end)
    return living, legacy
end

local function purgeReanimatedZombies(cell)
    if not cell then
        return 0
    end
    local purged = 0
    forEachInList(getCellList(cell, "getZombieList"), function(z)
        local md = getMd(z)
        if md and md.KL_IsLivingModel == true then
            stripKLIdentityTags(z)
            purged = purged + 1
        end
        return nil
    end)
    return purged
end

local function livingAvailable()
    local SV = getSV()
    return SV ~= nil and type(SV.isAvailable) == "function" and SV.isAvailable()
end

-- Legacy zombie-backed actors from older saves: kept calm when no living
-- replacement can be created in this environment.
local function calmLegacyActor(actor, tags)
    local amd = getMd(actor)
    if amd and type(tags) == "table" then
        for k, v in pairs(tags) do
            amd[k] = v
        end
    end
    callIf(actor, "setDressInRandomOutfit", false)
    callIf(actor, "setCanWalk", true)
    callIf(actor, "setBecomeCrawler", false)
end

-------------------------------------------------------------------------------
-- Living actor state helpers
-------------------------------------------------------------------------------
-------------------------------------------------------------------------------
-- Weapon Audio, Shot VFX & Strict Line-of-Sight Helpers
-------------------------------------------------------------------------------
local function nowTimeMs()
    if type(getTimestampMs) == "function" then
        local ok, ms = pcall(getTimestampMs)
        if ok and type(ms) == "number" then
            return ms
        end
    end
    return _tick * 16
end

function EW.emitShotVFX(x1, y1, z1, x2, y2, z2, isHostile)
    KL.ShotVFX = KL.ShotVFX or {}
    local list = KL.ShotVFX
    local entry = {
        x1 = tonumber(x1) or 0,
        y1 = tonumber(y1) or 0,
        z1 = tonumber(z1) or 0,
        x2 = tonumber(x2) or 0,
        y2 = tonumber(y2) or 0,
        z2 = tonumber(z2) or 0,
        isHostile = isHostile and true or false,
        bornMs = nowTimeMs(),
        ttlMs = 190,
    }
    list[#list + 1] = entry
    while #list > 24 do
        table.remove(list, 1)
    end
    return entry
end

local function getWeaponSound(actor, ranged)
    local okIt, item = callIf(actor, "getPrimaryHandItem")
    local name = ""
    if okIt and item then
        local okT, ft = callIf(item, "getFullType")
        if okT and type(ft) == "string" then
            name = ft
        else
            local okTp, tp = callIf(item, "getType")
            if okTp and type(tp) == "string" then
                name = tp
            end
        end
    end
    if string.find(name, "Shotgun", 1, true) then
        return "JS2000ShotgunShoot"
    elseif string.find(name, "AssaultRifle", 1, true) then
        return "M16Shoot"
    elseif string.find(name, "HuntingRifle", 1, true) then
        return "MSR788Shoot"
    elseif string.find(name, "Axe", 1, true) then
        return "AxeSwing"
    elseif string.find(name, "BaseballBat", 1, true) then
        return "BaseballBatSwing"
    elseif string.find(name, "Crowbar", 1, true) then
        return "CrowbarSwing"
    elseif string.find(name, "PipeWrench", 1, true) then
        return "PipeWrenchSwing"
    end
    if ranged then
        return "MSR788Shoot"
    end
    return "CrowbarSwing"
end

local function playActorSound(actor, soundName, worldRadius)
    if not soundName or soundName == "" then
        return false
    end
    local played = false
    if actor then
        local okE, emitter = callIf(actor, "getEmitter")
        if okE and emitter and safeIndex(emitter, "playSound") then
            played = callIf(emitter, "playSound", soundName)
        end
    end
    if not played and type(getSoundManager) == "function" then
        local okSM, sm = pcall(getSoundManager)
        if okSM and sm and safeIndex(sm, "PlaySound") then
            played = pcall(function() sm:PlaySound(soundName, false, 0.55) end)
        end
    end
    if worldRadius and worldRadius > 0 and actor and type(addSound) == "function" then
        local ax, ay = actorXY(actor)
        if ax and ay then
            pcall(addSound, actor, math.floor(ax), math.floor(ay), 0, worldRadius, worldRadius)
        end
    end
    return played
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

function EW.hasClearLineOfSight(cell, actor, target, allowLowCover)
    if not actor or not target then
        return false
    end
    if allowLowCover == true and KL.CombatAI and type(KL.CombatAI.hasCombatLOS) == "function" then
        local okC, clear = pcall(KL.CombatAI.hasCombatLOS, cell, actor, target, true)
        if okC and type(clear) == "boolean" then
            return clear
        end
    end
    local ax, ay = actorXY(actor)
    local tx, ty = actorXY(target)
    if not ax or not tx then
        return false
    end
    local az = readActorZ(actor)
    local tz = readActorZ(target)

    if cell and LosUtil ~= nil and type(LosUtil.lineClear) == "function" then
        local okL, res = pcall(LosUtil.lineClear, cell, math.floor(ax), math.floor(ay), az, math.floor(tx), math.floor(ty), tz, false)
        if okL and res ~= nil then
            local s = tostring(res)
            if res == false or s == "Blocked" or s == "ClearThroughClosedDoor" then
                return false
            end
        end
    end

    local localPlayer = getLocalPlayerSafe()
    if localPlayer and target == localPlayer then
        local pIdx = 0
        local okN, n = callIf(localPlayer, "getPlayerNum")
        if okN and type(n) == "number" and n >= 0 then
            pIdx = n
        end
        local okSq, sq = callIf(actor, "getCurrentSquare")
        if okSq and sq and safeIndex(sq, "isCanSee") then
            local okSee, canSee = callIf(sq, "isCanSee", pIdx)
            if okSee and canSee == false then
                return false
            end
        end
    end
    return true
end

function EW.setLocomotionAnim(actor, moving, running, sprinting)
    if not actor then
        return
    end
    local isMove = moving and true or false
    local isRun = (isMove and (running or sprinting)) and true or false
    local isSprint = (isRun and sprinting) and true or false
    callIf(actor, "setMoving", isMove)
    callIf(actor, "setRunning", isRun)
    callIf(actor, "setSprinting", isSprint)
    callIf(actor, "setForceRun", isRun)
end

local isRangedActor
local stopPathing

local function setAimingState(key, actor, on, tx, ty, targetObj)
    if not isLivingModel(actor) then
        return
    end
    local flag = on and true or false
    if flag then
        local activeRec = key ~= nil and _combat.anim[key] or nil
        if activeRec and activeRec.kind == "RELOAD" then
            return
        end
        local ranged = isRangedActor(actor)
        local wname = _combat.weaponName(actor, nil)
        local wtag = _combat.getWeaponTag(actor, wname, ranged)
        local prev = key ~= nil and _combat.aimTarget[key] or nil
        local useTx = tonumber(tx) or (prev and prev.tx) or nil
        local useTy = tonumber(ty) or (prev and prev.ty) or nil
        local useObj = (targetObj ~= nil) and targetObj or (prev and prev.targetObj) or nil
        if useObj ~= nil and not isDeadActor(useObj) then
            local ox, oy = actorXY(useObj)
            if ox ~= nil and oy ~= nil then
                useTx, useTy = ox, oy
            end
        end
        if key ~= nil then
            _cd.aiming[key] = true
            _combat.aimTarget[key] = {
                actor = actor,
                targetObj = useObj,
                tx = useTx,
                ty = useTy,
                isRanged = ranged,
                wtag = wtag,
                expiresAt = _combat.getClockTick() + _combat.AIM_TTL_TICKS,
            }
        end
        _combat.applyAimStance(actor, ranged, wtag, useTx, useTy)
    else
        local wasAiming = (key ~= nil) and (_cd.aiming[key] == true or _combat.aimTarget[key] ~= nil)
        if key ~= nil then
            _cd.aiming[key] = nil
            _combat.aimTarget[key] = nil
        end
        if wasAiming then
            local activeRec = key ~= nil and _combat.anim[key] or nil
            if activeRec and activeRec.kind == "RELOAD" then
                _combat.releaseAimFlagsOnly(actor)
            elseif not (activeRec and (activeRec.kind == "MELEE" or activeRec.kind == "FIRE")) then
                _combat.releaseCombatPose(actor, false)
            end
        end
    end
end

local function setResilient(actor, resilient)
    if not isLivingModel(actor) then
        return
    end
    local flag = resilient and true or false
    local avoidDmg = flag
    if flag and KL.CombatAI ~= nil then
        avoidDmg = false
    end
    callIf(actor, "setAvoidDamage", avoidDmg)
    callIf(actor, "setIgnoreStaggerBack", flag)
end

local function regenFriendly(actor)
    if not isLivingModel(actor) then
        return
    end
    local okB, bd = callIf(actor, "getBodyDamage")
    if okB and bd and safeIndex(bd, "AddGeneralHealth") then
        local okOBH, obh = callIf(bd, "getOverallBodyHealth")
        if okOBH and type(obh) == "number" then
            if obh > 0 and obh < 100 then
                callIf(bd, "AddGeneralHealth", CFG.FRIENDLY_REGEN * 100)
            end
            return
        end
        local okH, hp = callIf(actor, "getHealth")
        if okH and type(hp) == "number" and hp < 1.0 and hp > 0 then
            callIf(bd, "AddGeneralHealth", CFG.FRIENDLY_REGEN * 100)
        end
        return
    end
    local okH, hp = callIf(actor, "getHealth")
    if okH and type(hp) == "number" and hp < 1.0 and hp > 0 then
        callIf(actor, "setHealth", math.min(1.0, hp + CFG.FRIENDLY_REGEN))
    end
end

isRangedActor = function(actor)
    local md = getMd(actor)
    if md and md.KL_KitRanged ~= nil then
        return md.KL_KitRanged == true
    end
    local ok, item = callIf(actor, "getPrimaryHandItem")
    if ok and item then
        if type(item) ~= "table" and type(instanceof) == "function" then
            local okHW, isHW = pcall(instanceof, item, "HandWeapon")
            if not (okHW and isHW == true) then
                return false
            end
        end
        local okR, ranged = callIf(item, "isRanged")
        return okR and ranged == true
    end
    return false
end

local function getActorWeaponProfile(actor)
    local Combat = KL.CombatAI
    if Combat and type(Combat.getWeaponProfile) == "function" then
        local ok, prof = pcall(Combat.getWeaponProfile, actor)
        if ok and type(prof) == "table" then
            return prof
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Combat Animations, Muzzle Flash VFX & Backup Weapon Swaps (Build 42.23)
-------------------------------------------------------------------------------
function _combat.getClockTick()
    return _combat.clockTick or 0
end

function _combat.stepClockTick()
    if type(getTimestampMs) == "function" then
        local okMs, nowMs = pcall(getTimestampMs)
        if okMs and type(nowMs) == "number" then
            if _combat.lastClockMs == nil then
                _combat.lastClockMs = nowMs
                _combat.clockTick = (_combat.clockTick or 0) + 1
                return _combat.clockTick
            end
            local dt = nowMs - _combat.lastClockMs
            _combat.lastClockMs = nowMs
            if dt <= 0 then
                _combat.clockTick = (_combat.clockTick or 0) + 1
                return _combat.clockTick
            end
            if dt > 250 then
                dt = 250
            end
            _combat.clockMsAccum = (_combat.clockMsAccum or 0) + dt
            local step = math.floor(_combat.clockMsAccum / 16.6667)
            if step >= 1 then
                _combat.clockMsAccum = _combat.clockMsAccum - (step * 16.6667)
                _combat.clockTick = (_combat.clockTick or 0) + step
            end
            return _combat.clockTick
        end
    end
    _combat.clockTick = (_combat.clockTick or 0) + 1
    return _combat.clockTick
end

function _combat.getAmmoScarcityMult()
    local mult = 1.0
    if KL.Config and type(KL.Config.get) == "function" then
        local ok, v = pcall(KL.Config.get, "NpcAmmoScarcity")
        if ok and tonumber(v) ~= nil then
            mult = tonumber(v)
        end
    end
    return KL.Util.clamp(mult, 0.25, 3.0)
end

function _combat.playDryClick(actor)
    if not actor then
        return false
    end
    local played = playActorSound(actor, "Stormy9mmClick", 10)
    if not played then
        played = playActorSound(actor, "M9Jam", 10)
    end
    return played
end

EW.getCombatClockTick = _combat.getClockTick
EW.playDryClick = _combat.playDryClick

function EW.getSlotAmmo(key)
    if key == nil then
        return nil
    end
    return _combat.slotAmmo[key]
end

function _combat.resolveAnimKey(actor, agent)
    if type(agent) == "table" and agent.id ~= nil then
        return "agent:" .. tostring(agent.id)
    end
    if actor ~= nil then
        local md = getMd(actor)
        if md then
            if md.KL_AgentId ~= nil then
                return "agent:" .. tostring(md.KL_AgentId)
            end
            if md.KL_SlotKey ~= nil then
                return tostring(md.KL_SlotKey)
            end
        end
        if _loco.byActor[actor] ~= nil then
            return _loco.byActor[actor]
        end
        return tostring(actor)
    end
    return nil
end

function _combat.weaponName(actor, profile)
    if actor ~= nil then
        local okIt, item = callIf(actor, "getPrimaryHandItem")
        if okIt and item then
            local okFT, ft = callIf(item, "getFullType")
            if okFT and type(ft) == "string" and ft ~= "" then
                return ft
            end
            local okTp, tp = callIf(item, "getType")
            if okTp and type(tp) == "string" and tp ~= "" then
                return tp
            end
        end
    end
    if type(profile) == "table" and type(profile.name) == "string" then
        return profile.name
    end
    return ""
end

function _combat.isPistolWeapon(wname)
    local lower = string.lower(tostring(wname or ""))
    return string.find(lower, "pistol", 1, true) ~= nil
        or string.find(lower, "revolver", 1, true) ~= nil
        or string.find(lower, "magnum", 1, true) ~= nil
        or string.find(lower, "handgun", 1, true) ~= nil
end

function _combat.isShotgunWeapon(wname)
    local lower = string.lower(tostring(wname or ""))
    return string.find(lower, "shotgun", 1, true) ~= nil
        or string.find(lower, "doublebarrel", 1, true) ~= nil
end

function _combat.isTwoHandedWeapon(actor, wname, isRanged)
    if actor ~= nil then
        local okIt, item = callIf(actor, "getPrimaryHandItem")
        if okIt and item then
            local okTH, th = callIf(item, "isTwoHandWeapon")
            if okTH and type(th) == "boolean" then
                return th
            end
        end
    end
    local lower = string.lower(tostring(wname or ""))
    if isRanged then
        return not _combat.isPistolWeapon(lower)
    end
    if string.find(lower, "knife", 1, true) or string.find(lower, "wrench", 1, true)
        or string.find(lower, "hammer", 1, true) or string.find(lower, "machete", 1, true) then
        return false
    end
    if string.find(lower, "bat", 1, true) or string.find(lower, "axe", 1, true)
        or string.find(lower, "crowbar", 1, true) or string.find(lower, "shovel", 1, true)
        or string.find(lower, "spear", 1, true) then
        return true
    end
    return false
end

function _combat.getMeleeHitSound(wname)
    local lower = string.lower(tostring(wname or ""))
    if string.find(lower, "bat", 1, true) then
        return "BaseballBatHit"
    elseif string.find(lower, "axe", 1, true) then
        return "AxeHit"
    elseif string.find(lower, "knife", 1, true) or string.find(lower, "blade", 1, true) then
        return "BladeHit"
    elseif string.find(lower, "crowbar", 1, true) or string.find(lower, "wrench", 1, true) then
        return "BaseballBatHit"
    end
    return "BaseballBatHit"
end

function _combat.spawnMuzzleFlash(x, y, z, tx, ty, tz, isHostile, isShotgun)
    if tonumber(x) == nil or tonumber(y) == nil then
        return nil
    end
    local list = _combat.flashes
    local entry = {
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = tonumber(z) or 0,
        tx = tonumber(tx),
        ty = tonumber(ty),
        tz = tonumber(tz) or tonumber(z) or 0,
        isHostile = isHostile and true or false,
        radius = isShotgun and 11 or 8,
        bornMs = nowTimeMs(),
        ttlMs = _combat.FLASH_TTL_MS,
    }
    list[#list + 1] = entry
    while #list > 24 do
        table.remove(list, 1)
    end
    return entry
end

function _combat.spawnBloodSplat(targetObj, tx, ty, tz)
    if targetObj ~= nil and safeIndex(targetObj, "splatBloodFloor") then
        callIf(targetObj, "splatBloodFloor")
    end
    if tonumber(tx) ~= nil and tonumber(ty) ~= nil then
        local cell = getCellSafe()
        local sq = cell and getSquare(cell, tx, ty) or nil
        if sq and safeIndex(sq, "getChunk") then
            local okCh, chunk = callIf(sq, "getChunk")
            if okCh and chunk and safeIndex(chunk, "addBloodSplat") then
                callIf(chunk, "addBloodSplat", tonumber(tx), tonumber(ty), tonumber(tz) or 0, 2)
            end
        end
    end
end

function _combat.applyHitReaction(targetObj, isRanged, tx, ty, tz)
    if targetObj == nil or isDeadActor(targetObj) then
        return
    end
    local reaction = isRanged and "Shot" or "HeadTop"
    callIf(targetObj, "setHitReaction", reaction)
    callIf(targetObj, "setStaggerBack", true)
    _combat.spawnBloodSplat(targetObj, tx, ty, tz)
end

function _combat.getWeaponTag(actor, wname, isRanged)
    local lower = string.lower(tostring(wname or ""))
    if isRanged then
        return _combat.isPistolWeapon(lower) and "handgun" or "firearm"
    end
    if string.find(lower, "knife", 1, true) or string.find(lower, "blade", 1, true)
        or string.find(lower, "dagger", 1, true) or string.find(lower, "shiv", 1, true) then
        return "knife"
    end
    if _combat.isTwoHandedWeapon(actor, lower, false) then
        return "2handed"
    end
    return "1handed"
end

function _combat.getReloadType(actor, wname)
    if actor ~= nil then
        local okIt, item = callIf(actor, "getPrimaryHandItem")
        if okIt and item ~= nil then
            local okRT, rt = callIf(item, "getWeaponReloadType")
            if okRT and type(rt) == "string" and rt ~= "" then
                return rt
            end
        end
    end
    local lower = string.lower(tostring(wname or ""))
    if string.find(lower, "shotgun", 1, true) or string.find(lower, "doublebarrel", 1, true) then
        return "shotgun"
    elseif string.find(lower, "revolver", 1, true) or string.find(lower, "magnum", 1, true) then
        return "revolver"
    elseif string.find(lower, "pistol", 1, true) or string.find(lower, "handgun", 1, true) then
        return "handgun"
    elseif string.find(lower, "assaultrifle", 1, true) or string.find(lower, "m16", 1, true) then
        return "boltaction"
    elseif string.find(lower, "huntingrifle", 1, true) or string.find(lower, "varmintrifle", 1, true)
        or string.find(lower, "rifle", 1, true) then
        return "boltactionnomag"
    end
    return "handgun"
end

function _combat.faceTargetCoords(actor, tx, ty)
    if not actor or tonumber(tx) == nil or tonumber(ty) == nil then
        return
    end
    local fx = tonumber(tx)
    local fy = tonumber(ty)
    if safeIndex(actor, "faceLocationF") then
        callIf(actor, "faceLocationF", fx, fy)
    end
    callIf(actor, "faceLocation", fx, fy)
end

function _combat.applyAimStance(actor, isRanged, wtag, tx, ty)
    if not actor or isDeadActor(actor) then
        return
    end
    callIf(actor, "setNpc", false)
    callIf(actor, "setBannedAttacking", true)
    callIf(actor, "setIgnoreMovement", true)
    callIf(actor, "setBlockMovement", true)
    callIf(actor, "setForceAim", true)
    callIf(actor, "setIsAiming", true)
    callIf(actor, "setAimAtFloor", false)
    callIf(actor, "setCurrentVerticalAimAngle", 0.0)
    callIf(actor, "setTargetVerticalAimAngle", 0.0)
    callIf(actor, "setVariable", "rangedWeapon", isRanged and true or false)
    if type(wtag) == "string" and wtag ~= "" then
        callIf(actor, "setVariable", "Weapon", wtag)
    end
    _combat.faceTargetCoords(actor, tx, ty)
end

function _combat.releaseAimFlagsOnly(actor)
    if not actor then
        return
    end
    callIf(actor, "setNpc", true)
    callIf(actor, "setBannedAttacking", false)
    callIf(actor, "setIgnoreMovement", false)
    callIf(actor, "setBlockMovement", false)
    callIf(actor, "setForceAim", false)
    callIf(actor, "setIsAiming", false)
    callIf(actor, "setAttackStarted", false)
    callIf(actor, "setInitiateAttack", false)
    callIf(actor, "setAttackAnim", false)
end

function _combat.applyReloadPose(actor, reloadType)
    if not actor or isDeadActor(actor) then
        return
    end
    _combat.releaseAimFlagsOnly(actor)
    callIf(actor, "setPerformingAnAction", true)
    callIf(actor, "setVariable", "PerformingAction", "Reload")
    callIf(actor, "setVariable", "WeaponReloadType", reloadType or "handgun")
    callIf(actor, "setVariable", "isLoading", true)
    callIf(actor, "setVariable", "ReloadSpeed", 0.55)
end

function _combat.releaseCombatPose(actor, keepAiming)
    if not actor then
        return
    end
    if keepAiming == true then
        callIf(actor, "setAttackStarted", false)
        callIf(actor, "setInitiateAttack", false)
        callIf(actor, "setAttackAnim", false)
        return
    end
    _combat.releaseAimFlagsOnly(actor)
    callIf(actor, "setPerformingAnAction", false)
    callIf(actor, "clearVariable", "isLoading")
    callIf(actor, "clearVariable", "WeaponReloadType")
    callIf(actor, "clearVariable", "PerformingAction")
end

function _combat.resolveTargetCoords(rec)
    if type(rec) ~= "table" then
        return nil, nil
    end
    if rec.targetObj ~= nil and not isDeadActor(rec.targetObj) then
        local ox, oy = actorXY(rec.targetObj)
        if ox ~= nil and oy ~= nil then
            rec.tx = ox
            rec.ty = oy
            return ox, oy
        end
    end
    return tonumber(rec.tx), tonumber(rec.ty)
end

function _combat.refreshAimFacing()
    local nowClock = _combat.getClockTick()
    local staleAim = nil
    for key, aim in pairs(_combat.aimTarget) do
        local actor = aim and aim.actor or nil
        local targetDead = (aim and aim.targetObj ~= nil and isDeadActor(aim.targetObj))
        local expired = (not aim) or (not actor) or isDeadActor(actor)
            or (_cd.aiming[key] ~= true)
            or (nowClock >= (aim.expiresAt or 0))
            or targetDead
        if expired then
            if not staleAim then
                staleAim = {}
            end
            staleAim[#staleAim + 1] = key
        else
            local tx, ty = _combat.resolveTargetCoords(aim)
            _combat.faceTargetCoords(actor, tx, ty)
        end
    end
    if staleAim then
        for i = 1, #staleAim do
            local k = staleAim[i]
            local aim = _combat.aimTarget[k]
            _cd.aiming[k] = nil
            _combat.aimTarget[k] = nil
            if aim and aim.actor and not (_combat.anim[k] ~= nil) then
                _combat.releaseCombatPose(aim.actor, false)
            end
        end
    end
    for _, rec in pairs(_combat.anim) do
        if rec and rec.actor and not isDeadActor(rec.actor)
            and (rec.kind == "FIRE" or rec.kind == "MELEE") then
            local tx, ty = _combat.resolveTargetCoords(rec)
            _combat.faceTargetCoords(rec.actor, tx, ty)
        end
    end
end

function EW.applyRenderFacing(actor)
    if not actor or isDeadActor(actor) then
        return false
    end
    local key = _combat.resolveAnimKey(actor, nil)
    if key == nil then
        return false
    end
    local rec = _combat.anim[key]
    if rec and (rec.kind == "FIRE" or rec.kind == "MELEE") then
        local tx, ty = _combat.resolveTargetCoords(rec)
        if tx ~= nil and ty ~= nil then
            _combat.faceTargetCoords(actor, tx, ty)
            return true
        end
    end
    if _cd.aiming[key] == true then
        local aim = _combat.aimTarget[key]
        if aim then
            local tx, ty = _combat.resolveTargetCoords(aim)
            if tx ~= nil and ty ~= nil then
                _combat.faceTargetCoords(actor, tx, ty)
                return true
            end
        end
    end
    return false
end

function _combat.releaseAnim(key, rec)
    if key ~= nil then
        _combat.anim[key] = nil
    end
    local actor = rec and rec.actor or nil
    if not actor then
        return
    end
    local kind = rec and rec.kind or nil
    if kind == "RELOAD" then
        _combat.releaseCombatPose(actor, false)
    elseif kind == "FIRE" and key ~= nil and _cd.aiming[key] == true and not isDeadActor(actor) then
        _combat.releaseCombatPose(actor, true)
    else
        if kind == "MELEE" and key ~= nil then
            _cd.aiming[key] = nil
            _combat.aimTarget[key] = nil
        end
        _combat.releaseCombatPose(actor, false)
    end
end

function _combat.stepAnimForActor(actor, keyOpt, isWalking)
    local key = keyOpt or _combat.resolveAnimKey(actor, nil)
    if key == nil then
        return nil
    end
    local rec = _combat.anim[key]
    if rec then
        if rec.actor == nil then
            rec.actor = actor
        end
        if isDeadActor(actor) then
            _combat.releaseAnim(key, rec)
            return nil
        end
        rec.opuTicks = (rec.opuTicks or 0) + 1
        local nowClock = _combat.getClockTick()
        if nowClock >= (rec.endTick or 0) then
            _combat.releaseAnim(key, rec)
            rec = nil
        else
            if rec.kind == "RELOAD" then
                _combat.applyReloadPose(actor, rec.reloadType)
                return rec
            elseif rec.kind == "FIRE" or rec.kind == "MELEE" then
                local tx, ty = _combat.resolveTargetCoords(rec)
                _combat.applyAimStance(actor, rec.kind == "FIRE", rec.wtag, tx, ty)
                if rec.pulsePending == true then
                    rec.pulsePending = false
                    if rec.kind == "FIRE" then
                        callIf(actor, "setRangedWeaponEmpty", false)
                    end
                    callIf(actor, "setAttackStarted", true)
                    callIf(actor, "setInitiateAttack", true)
                end
                return rec
            end
        end
    end

    if _cd.aiming[key] == true and isWalking ~= true and not isDeadActor(actor) and isLivingModel(actor) then
        local aim = _combat.aimTarget[key]
        local nowClock = _combat.getClockTick()
        if aim and ((aim.targetObj ~= nil and isDeadActor(aim.targetObj)) or (nowClock >= (aim.expiresAt or 0))) then
            _cd.aiming[key] = nil
            _combat.aimTarget[key] = nil
            _combat.releaseCombatPose(actor, false)
            return nil
        end
        local ranged = (aim and aim.isRanged ~= nil) and aim.isRanged or isRangedActor(actor)
        local wtag = (aim and aim.wtag) or _combat.getWeaponTag(actor, _combat.weaponName(actor, nil), ranged)
        local tx, ty = _combat.resolveTargetCoords(aim)
        _combat.applyAimStance(actor, ranged, wtag, tx, ty)
        return "AIM"
    end

    return nil
end

function _combat.sweepExpiredAnims()
    local nowClock = _combat.getClockTick()
    local expired = nil
    for key, rec in pairs(_combat.anim) do
        local done = (not rec)
            or (rec.actor ~= nil and isDeadActor(rec.actor))
            or (nowClock >= (rec.endTick or 0))
        if done then
            if not expired then
                expired = {}
            end
            expired[#expired + 1] = key
        end
    end
    if expired then
        for i = 1, #expired do
            local k = expired[i]
            _combat.releaseAnim(k, _combat.anim[k])
        end
    end
end

function _combat.defaultBackupMeleeForRole(role)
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

function _combat.ammoProfileForWeapon(wname)
    local lower = string.lower(tostring(wname or ""))
    if string.find(lower, "assaultrifle", 1, true) or string.find(lower, "m16", 1, true) then
        return { cap = 15, maxReserve = 15, startReserve = 15, reloadTicks = 175, cooldownTicks = 28 }
    elseif string.find(lower, "pistol", 1, true) or string.find(lower, "revolver", 1, true)
        or string.find(lower, "magnum", 1, true) or string.find(lower, "handgun", 1, true) then
        return { cap = 8, maxReserve = 16, startReserve = 8, reloadTicks = 140, cooldownTicks = 38 }
    elseif string.find(lower, "shotgun", 1, true) or string.find(lower, "doublebarrel", 1, true) then
        return { cap = 4, maxReserve = 8, startReserve = 4, reloadTicks = 195, cooldownTicks = 65 }
    elseif string.find(lower, "huntingrifle", 1, true) or string.find(lower, "varmintrifle", 1, true)
        or string.find(lower, "rifle", 1, true) then
        return { cap = 5, maxReserve = 10, startReserve = 5, reloadTicks = 180, cooldownTicks = 75 }
    end
    return nil
end

function _combat.magCapacityForWeapon(wname)
    local ap = _combat.ammoProfileForWeapon(wname)
    return ap and ap.cap or 0
end

function _combat.ensureSlotAmmo(key, actor)
    if key == nil or not actor then
        return nil
    end
    local existing = _combat.slotAmmo[key]
    if existing ~= nil then
        return existing
    end
    if not isRangedActor(actor) then
        return nil
    end
    local wname = _combat.weaponName(actor, nil)
    local ap = _combat.ammoProfileForWeapon(wname)
        or { cap = 8, maxReserve = 16, startReserve = 8, reloadTicks = 140, cooldownTicks = 38 }
    local scaledRes = math.max(0, math.floor((ap.startReserve * _combat.getAmmoScarcityMult()) + 0.5))
    local slot = {
        mag = ap.cap,
        cap = ap.cap,
        reserve = scaledRes,
        maxReserve = math.max(ap.maxReserve, scaledRes),
        reloadUntil = nil,
        reloadTicks = ap.reloadTicks,
        cooldownTicks = ap.cooldownTicks,
        outOfAmmo = false,
    }
    _combat.slotAmmo[key] = slot
    return slot
end

function _combat.stepSlotRangedAmmo(key, actor, agentOpt)
    if key == nil or not actor then
        return "MELEE", nil
    end
    local nowClock = _combat.getClockTick()
    if type(agentOpt) == "table" and (tonumber(agentOpt.magCapacity) or 0) > 0
        and KL.NPCBrain and type(KL.NPCBrain.getAgentAmmoInfo) == "function" then
        local info = KL.NPCBrain.getAgentAmmoInfo(agentOpt)
        local slot = _combat.slotAmmo[key]
        if not slot then
            local ap = _combat.ammoProfileForWeapon(_combat.weaponName(actor, nil))
            slot = {
                mag = info.magRounds,
                cap = info.magCapacity,
                reserve = info.reserveAmmo,
                reloadUntil = nil,
                reloadTicks = (ap and ap.reloadTicks) or _combat.DEFAULT_RELOAD_TICKS,
                cooldownTicks = (ap and ap.cooldownTicks) or CFG.HOSTILE_ATTACK_COOLDOWN_TICKS,
                outOfAmmo = info.outOfAmmo,
            }
            _combat.slotAmmo[key] = slot
        end
        slot.mag = info.magRounds
        slot.cap = info.magCapacity
        slot.reserve = info.reserveAmmo
        slot.outOfAmmo = info.outOfAmmo
        if slot.outOfAmmo then
            if isRangedActor(actor) then
                EW.equipBackupMelee(actor, agentOpt)
            end
            return "MELEE", slot
        end
        if slot.reloadUntil ~= nil then
            if nowClock < slot.reloadUntil then
                setAimingState(key, actor, false)
                return "RELOADING", slot
            end
            slot.reloadUntil = nil
            local okRel, _, magR, resR = KL.NPCBrain.reloadAgentMagazine(agentOpt)
            slot.mag = magR
            slot.reserve = resR
            slot.outOfAmmo = (magR <= 0 and resR <= 0)
            if not okRel and magR <= 0 then
                setAimingState(key, actor, false)
                _combat.playDryClick(actor)
                if agentOpt.id ~= nil then
                    EW.sayOverhead(agentOpt.id, "Out of ammo! Switching to melee!", 1.0, 0.65, 0.30)
                end
                EW.equipBackupMelee(actor, agentOpt)
                return "MELEE", slot
            end
        end
        if slot.mag <= 0 then
            if slot.reserve > 0 then
                local relTicks = slot.reloadTicks or _combat.DEFAULT_RELOAD_TICKS
                slot.reloadUntil = nowClock + relTicks
                setAimingState(key, actor, false)
                _combat.playDryClick(actor)
                EW.triggerReloadAnim(actor, agentOpt, relTicks)
                return "RELOADING", slot
            end
            slot.outOfAmmo = true
            agentOpt.outOfAmmo = true
            setAimingState(key, actor, false)
            _combat.playDryClick(actor)
            if agentOpt.id ~= nil then
                EW.sayOverhead(agentOpt.id, "Out of ammo! Switching to melee!", 1.0, 0.65, 0.30)
            end
            EW.equipBackupMelee(actor, agentOpt)
            return "MELEE", slot
        end
        return "FIRE_READY", slot
    end

    local slot = _combat.ensureSlotAmmo(key, actor)
    if not slot then
        return "MELEE", nil
    end
    if slot.outOfAmmo then
        if isRangedActor(actor) then
            EW.equipBackupMelee(actor, agentOpt)
        end
        return "MELEE", slot
    end
    if slot.reloadUntil ~= nil then
        if nowClock < slot.reloadUntil then
            setAimingState(key, actor, false)
            return "RELOADING", slot
        end
        slot.reloadUntil = nil
        local take = math.min(math.max(0, (slot.cap or 0) - (slot.mag or 0)), slot.reserve or 0)
        slot.mag = (slot.mag or 0) + take
        slot.reserve = math.max(0, (slot.reserve or 0) - take)
        if slot.mag <= 0 then
            slot.outOfAmmo = true
            setAimingState(key, actor, false)
            _combat.playDryClick(actor)
            if safeIndex(actor, "addLineChatElement") then
                callIf(actor, "addLineChatElement", "Out of ammo! Switching to melee!", 1.0, 0.65, 0.30)
            end
            EW.equipBackupMelee(actor, agentOpt)
            return "MELEE", slot
        end
    end
    if (slot.mag or 0) <= 0 then
        if (slot.reserve or 0) > 0 then
            local relTicks = slot.reloadTicks or _combat.DEFAULT_RELOAD_TICKS
            slot.reloadUntil = nowClock + relTicks
            setAimingState(key, actor, false)
            _combat.playDryClick(actor)
            EW.triggerReloadAnim(actor, agentOpt, relTicks)
            return "RELOADING", slot
        end
        slot.outOfAmmo = true
        setAimingState(key, actor, false)
        _combat.playDryClick(actor)
        if safeIndex(actor, "addLineChatElement") then
            callIf(actor, "addLineChatElement", "Out of ammo! Switching to melee!", 1.0, 0.65, 0.30)
        end
        EW.equipBackupMelee(actor, agentOpt)
        return "MELEE", slot
    end
    return "FIRE_READY", slot
end

function _combat.consumeSlotRound(key, actor, agentOpt)
    if type(agentOpt) == "table" and (tonumber(agentOpt.magCapacity) or 0) > 0
        and KL.NPCBrain and type(KL.NPCBrain.consumeAgentAmmo) == "function" then
        local remMag, remRes, outNow = KL.NPCBrain.consumeAgentAmmo(agentOpt, 1)
        local slot = _combat.slotAmmo[key]
        if slot then
            slot.mag = remMag
            slot.reserve = remRes
            slot.outOfAmmo = outNow
        end
        return remMag, remRes, outNow
    end
    local slot = _combat.slotAmmo[key]
    if not slot then
        return 0, 0, false
    end
    slot.mag = math.max(0, (slot.mag or 0) - 1)
    local outNow = (slot.mag <= 0 and (slot.reserve or 0) <= 0)
    if outNow then
        slot.outOfAmmo = true
        setAimingState(key, actor, false)
        _combat.playDryClick(actor)
        if safeIndex(actor, "addLineChatElement") then
            callIf(actor, "addLineChatElement", "Out of ammo! Switching to melee!", 1.0, 0.65, 0.30)
        end
        EW.equipBackupMelee(actor, agentOpt)
    end
    return slot.mag, slot.reserve or 0, outNow
end

function _combat.equipItemByType(actor, fullType, isRanged)
    if not actor or type(fullType) ~= "string" or fullType == "" then
        return false
    end
    local weapon = nil
    local okInv, inv = callIf(actor, "getInventory")
    if okInv and inv then
        if safeIndex(inv, "getFirstTypeRecurse") then
            local okF, existing = callIf(inv, "getFirstTypeRecurse", fullType)
            if okF and existing then
                weapon = existing
            end
        end
        if not weapon and safeIndex(inv, "FindAndReturn") then
            local okF, existing = callIf(inv, "FindAndReturn", fullType)
            if okF and existing then
                weapon = existing
            end
        end
        if not weapon then
            if type(instanceItem) == "function" then
                local okI, it = pcall(instanceItem, fullType)
                if okI and it then
                    if callIf(inv, "AddItem", it) then
                        weapon = it
                    end
                end
            end
            if not weapon then
                local okA, it = callIf(inv, "AddItem", fullType)
                if okA and it then
                    weapon = it
                end
            end
        end
    end

    if not weapon and type(actor) == "table" then
        local twoH = _combat.isTwoHandedWeapon(nil, fullType, isRanged)
        weapon = {
            fullType = fullType,
            getFullType = function() return fullType end,
            getType = function() return fullType end,
            isRanged = function() return isRanged == true end,
            isTwoHandWeapon = function() return twoH end,
        }
    end

    if weapon then
        local twoHanded = _combat.isTwoHandedWeapon(nil, fullType, isRanged)
        local okTH, th = callIf(weapon, "isTwoHandWeapon")
        if okTH and type(th) == "boolean" then
            twoHanded = th
        end
        callIf(actor, "setPrimaryHandItem", weapon)
        if twoHanded then
            callIf(actor, "setSecondaryHandItem", weapon)
        else
            callIf(actor, "setSecondaryHandItem", nil)
        end
    end

    local md = getMd(actor)
    if md then
        md.KL_KitApplied = true
        md.KL_KitRanged = (isRanged == true)
    end
    callIf(actor, "setVariable", "rangedWeapon", isRanged == true)
    if not isRanged then
        callIf(actor, "setIsAiming", false)
    end
    local SV = getSV()
    if SV and type(SV.refreshModel) == "function" then
        pcall(SV.refreshModel, actor)
    end
    return true
end

function _combat.syncAgentWeaponsFromActor(actor, agent)
    if not actor or type(agent) ~= "table" then
        return
    end
    local wname = _combat.weaponName(actor, nil)
    local ranged = isRangedActor(actor)
    if type(agent.backupMeleeType) ~= "string" or agent.backupMeleeType == "" then
        agent.backupMeleeType = _combat.defaultBackupMeleeForRole(agent.role)
    end
    if ranged and wname ~= "" then
        local prevPrimary = agent.primaryRangedType
        agent.primaryRangedType = wname
        local ap = _combat.ammoProfileForWeapon(wname)
        local cap = ap and ap.cap or 0
        if cap > 0 then
            local alreadyInit = (tonumber(agent.magRounds) ~= nil) or (tonumber(agent.reserveAmmo) ~= nil)
            local oldCap = tonumber(agent.magCapacity) or 0
            if oldCap <= 0 or (prevPrimary ~= wname and oldCap ~= cap) then
                agent.magCapacity = cap
            end
            if not alreadyInit then
                local scaledRes = math.max(0, math.floor((ap.startReserve * _combat.getAmmoScarcityMult()) + 0.5))
                agent.magCapacity = cap
                agent.magRounds = cap
                agent.maxReserveAmmo = math.max(ap.maxReserve, scaledRes)
                agent.reserveAmmo = scaledRes
                agent.outOfAmmo = (cap <= 0 and scaledRes <= 0)
            else
                -- Never silently refill spent ammo on rebind/rematerialization
                local curCap = math.max(0, math.floor(tonumber(agent.magCapacity) or cap))
                local curMaxRes = math.floor(tonumber(agent.maxReserveAmmo) or ap.maxReserve)
                if curMaxRes <= 0 then
                    curMaxRes = ap.maxReserve
                    agent.maxReserveAmmo = curMaxRes
                end
                local curMag = KL.Util.clamp(math.floor(tonumber(agent.magRounds) or 0), 0, curCap)
                local curRes = KL.Util.clamp(math.floor(tonumber(agent.reserveAmmo) or 0), 0, curMaxRes)
                agent.magRounds = curMag
                agent.reserveAmmo = curRes
                if curMag <= 0 and curRes <= 0 then
                    agent.outOfAmmo = true
                end
            end
        end
    end
    if agent.outOfAmmo == true and type(agent.primaryRangedType) == "string" and agent.primaryRangedType ~= "" then
        EW.equipBackupMelee(actor, agent)
    end
end

function EW.equipBackupMelee(actor, agent)
    local meleeType = "Base.BaseballBat"
    if type(agent) == "table" then
        if (type(agent.primaryRangedType) ~= "string" or agent.primaryRangedType == "") and actor ~= nil then
            local curW = _combat.weaponName(actor, nil)
            if curW ~= "" and isRangedActor(actor) then
                agent.primaryRangedType = curW
            end
        end
        if type(agent.backupMeleeType) ~= "string" or agent.backupMeleeType == "" then
            agent.backupMeleeType = _combat.defaultBackupMeleeForRole(agent.role)
        end
        meleeType = agent.backupMeleeType
    end
    if actor ~= nil then
        local key = _combat.resolveAnimKey(actor, agent)
        if key ~= nil then
            _cd.aiming[key] = nil
            _combat.aimTarget[key] = nil
            if _combat.anim[key] ~= nil then
                _combat.releaseAnim(key, _combat.anim[key])
            end
        end
        _combat.releaseCombatPose(actor, false)
        _combat.equipItemByType(actor, meleeType, false)
    end
    return true, meleeType
end

function EW.reEquipPrimaryRanged(actor, agent)
    if type(agent) ~= "table" then
        return false, "invalid_agent"
    end
    local rangedType = agent.primaryRangedType
    if type(rangedType) ~= "string" or rangedType == "" then
        return false, "no_primary_ranged"
    end
    if actor ~= nil then
        _combat.equipItemByType(actor, rangedType, true)
    end
    if (tonumber(agent.magRounds) or 0) > 0 or (tonumber(agent.reserveAmmo) or 0) > 0 then
        agent.outOfAmmo = false
    end
    return true, rangedType
end

function EW.triggerAttackAnim(actor, target, ranged, profile, agent)
    if not actor or isDeadActor(actor) or isZombieActor(actor) then
        return false, nil
    end
    local key = _combat.resolveAnimKey(actor, agent)
    local prof = profile or getActorWeaponProfile(actor)
    local isRanged = ranged
    if isRanged == nil then
        if prof and prof.ranged ~= nil then
            isRanged = (prof.ranged == true)
        else
            isRanged = isRangedActor(actor)
        end
    end

    local targetObj = nil
    local tx, ty, tz = nil, nil, nil
    if type(target) == "table" and target.z ~= nil then
        targetObj = target.z
        tx = tonumber(target.x)
        ty = tonumber(target.y)
        tz = readActorZ(targetObj)
    elseif target ~= nil then
        targetObj = target
        tx, ty = actorXY(targetObj)
        tz = readActorZ(targetObj)
    end
    if key ~= nil and type(stopPathing) == "function" then
        stopPathing(key)
    end
    _combat.faceTargetCoords(actor, tx, ty)

    local wname = _combat.weaponName(actor, prof)
    local snd = (prof and type(prof.soundName) == "string" and prof.soundName ~= "")
        and prof.soundName or getWeaponSound(actor, isRanged)
    local sndRadius = (prof and tonumber(prof.soundRadius)) or (isRanged and 75 or 8)
    local md = getMd(actor)
    local isHostile = (md and md.KL_IsRaider == true) or (type(agent) == "table" and agent.isRaider == true)

    if isRanged then
        local wtag = _combat.getWeaponTag(actor, wname, true)
        local isShotgun = _combat.isShotgunWeapon(wname)
        local nowClock = _combat.getClockTick()
        if key ~= nil then
            _cd.aiming[key] = true
            _combat.aimTarget[key] = {
                actor = actor,
                targetObj = targetObj,
                tx = tx,
                ty = ty,
                isRanged = true,
                wtag = wtag,
                expiresAt = nowClock + _combat.AIM_TTL_TICKS,
            }
        end
        _combat.applyAimStance(actor, true, wtag, tx, ty)
        callIf(actor, "setRangedWeaponEmpty", false)
        callIf(actor, "setAttackStarted", true)
        callIf(actor, "setInitiateAttack", true)
        playActorSound(actor, snd, sndRadius)

        local ax, ay = actorXY(actor)
        local az = readActorZ(actor)
        if ax ~= nil and ay ~= nil then
            _combat.spawnMuzzleFlash(ax, ay, az, tx, ty, tz or az, isHostile, isShotgun)
            if tx ~= nil and ty ~= nil then
                EW.emitShotVFX(ax, ay, az, tx, ty, tz or az, isHostile)
            end
        end
        if targetObj ~= nil then
            _combat.applyHitReaction(targetObj, true, tx, ty, tz or az)
        end
        local rec = {
            kind = "FIRE",
            actor = actor,
            targetObj = targetObj,
            tx = tx,
            ty = ty,
            isRanged = true,
            wtag = wtag,
            pulsePending = true,
            startTick = nowClock,
            endTick = nowClock + _combat.FIRE_ANIM_TICKS,
            duration = _combat.FIRE_ANIM_TICKS,
            opuTicks = 0,
        }
        if key ~= nil then
            _combat.anim[key] = rec
        end
        return true, rec
    end

    local wtag = _combat.getWeaponTag(actor, wname, false)
    local nowClock = _combat.getClockTick()
    _combat.applyAimStance(actor, false, wtag, tx, ty)
    callIf(actor, "setAttackStarted", true)
    callIf(actor, "setInitiateAttack", true)
    playActorSound(actor, snd, sndRadius)
    if targetObj ~= nil then
        local hitSnd = _combat.getMeleeHitSound(wname)
        playActorSound(targetObj, hitSnd, 6)
        _combat.applyHitReaction(targetObj, false, tx, ty, tz or readActorZ(actor))
    end
    local rec = {
        kind = "MELEE",
        actor = actor,
        targetObj = targetObj,
        tx = tx,
        ty = ty,
        isRanged = false,
        wtag = wtag,
        pulsePending = true,
        startTick = nowClock,
        endTick = nowClock + _combat.MELEE_ANIM_TICKS,
        duration = _combat.MELEE_ANIM_TICKS,
        opuTicks = 0,
    }
    if key ~= nil then
        _combat.anim[key] = rec
    end
    return true, rec
end

function EW.triggerReloadAnim(actor, agent, reloadTicks)
    if not actor or isDeadActor(actor) or isZombieActor(actor) then
        return false, nil
    end
    local key = _combat.resolveAnimKey(actor, agent)
    local dur = math.max(12, math.floor(tonumber(reloadTicks) or _combat.DEFAULT_RELOAD_TICKS))
    if key ~= nil then
        _cd.aiming[key] = nil
        _combat.aimTarget[key] = nil
    end
    local wname = _combat.weaponName(actor, nil)
    local reloadType = _combat.getReloadType(actor, wname)
    _combat.applyReloadPose(actor, reloadType)
    local relSnd = _combat.isPistolWeapon(wname) and "Stormy9mmClipLoad" or "Rack"
    playActorSound(actor, relSnd, 8)
    local nowClock = _combat.getClockTick()
    local rec = {
        kind = "RELOAD",
        actor = actor,
        reloadType = reloadType,
        startTick = nowClock,
        endTick = nowClock + dur,
        duration = dur,
        opuTicks = 0,
    }
    if key ~= nil then
        _combat.anim[key] = rec
    end
    return true, rec
end

function EW.getActiveCombatAnim(key)
    if key == nil then
        return nil
    end
    local resolvedKey = key
    local rec = _combat.anim[resolvedKey]
    if not rec and type(key) == "string" then
        local prefixed = "agent:" .. key
        if _combat.anim[prefixed] then
            resolvedKey = prefixed
            rec = _combat.anim[prefixed]
        end
    elseif not rec and type(key) ~= "string" then
        local ak = _combat.resolveAnimKey(key, nil)
        if ak and _combat.anim[ak] then
            resolvedKey = ak
            rec = _combat.anim[ak]
        end
    end
    if not rec then
        return nil
    end
    if _combat.getClockTick() >= (rec.endTick or 0) or (rec.actor ~= nil and isDeadActor(rec.actor)) then
        _combat.releaseAnim(resolvedKey, rec)
        return nil
    end
    return rec
end

function EW.renderCombatVFX()
    local list = _combat.flashes
    if type(list) ~= "table" or #list == 0 then
        return 0
    end
    if Texture == nil or SpriteRenderer == nil
        or type(isoToScreenX) ~= "function" or type(isoToScreenY) ~= "function" then
        return 0
    end
    local okTex, tex = pcall(function()
        if type(Texture.getWhite) == "function" then
            return Texture.getWhite()
        end
        return nil
    end)
    if not okTex or not tex then
        return 0
    end
    local sr = SpriteRenderer.instance
    if not sr then
        return 0
    end
    local nowMs = nowTimeMs()
    local rendered = 0
    for i = #list, 1, -1 do
        local f = list[i]
        local age = nowMs - (tonumber(f.bornMs) or nowMs)
        local ttl = tonumber(f.ttlMs) or _combat.FLASH_TTL_MS
        if age >= ttl or age < 0 then
            table.remove(list, i)
        else
            local okX, sx = pcall(isoToScreenX, 0, f.x, f.y, f.z or 0)
            local okY, sy = pcall(isoToScreenY, 0, f.x, f.y, f.z or 0)
            if okX and okY and type(sx) == "number" and type(sy) == "number" then
                local alpha = 1.0 - (age / ttl)
                local mx = sx
                local my = sy - 42
                if f.tx ~= nil and f.ty ~= nil then
                    local okTX, tsx = pcall(isoToScreenX, 0, f.tx, f.ty, f.tz or f.z or 0)
                    local okTY, tsy = pcall(isoToScreenY, 0, f.tx, f.ty, f.tz or f.z or 0)
                    if okTX and okTY and type(tsx) == "number" and type(tsy) == "number" then
                        local dx = tsx - sx
                        local dy = (tsy - 38) - my
                        local d = math.sqrt(dx * dx + dy * dy)
                        if d > 1 then
                            mx = mx + (dx / d) * 10
                            my = my + (dy / d) * 10
                        end
                    end
                end
                local r = tonumber(f.radius) or 8
                local outer = math.max(4, math.floor(r * 2.2))
                local mid = math.max(3, math.floor(r * 1.4))
                local core = math.max(2, math.floor(r * 0.7))
                if type(sr.renderi) == "function" then
                    pcall(function()
                        sr:renderi(tex, math.floor(mx - outer * 0.5), math.floor(my - outer * 0.5),
                            outer, outer, 1.0, 0.58, 0.14, alpha * 0.65, nil)
                        sr:renderi(tex, math.floor(mx - mid * 0.5), math.floor(my - mid * 0.5),
                            mid, mid, 1.0, 0.90, 0.35, alpha * 0.90, nil)
                        sr:renderi(tex, math.floor(mx - core * 0.5), math.floor(my - core * 0.5),
                            core, core, 1.0, 1.0, 0.85, alpha, nil)
                    end)
                end
                if type(sr.renderline) == "function" then
                    local sp = math.floor(r * 1.6)
                    pcall(function()
                        sr:renderline(tex, math.floor(mx - sp), math.floor(my), math.floor(mx + sp), math.floor(my),
                            1.0, 0.88, 0.40, alpha * 0.85)
                        sr:renderline(tex, math.floor(mx), math.floor(my - sp), math.floor(mx), math.floor(my + sp),
                            1.0, 0.88, 0.40, alpha * 0.85)
                    end)
                end
                rendered = rendered + 1
            end
        end
    end
    return rendered
end

local function performAttackAnim(actor, ranged, profile, target, agent)
    return EW.triggerAttackAnim(actor, target, ranged, profile, agent)
end

-------------------------------------------------------------------------------
-- Movement (pathfinding with smooth manual fallback)
-------------------------------------------------------------------------------
function _loco.isSquareOutside(sq)
    if not sq then
        return false
    end
    if safeIndex(sq, "isOutside") then
        local okOut, isOut = callIf(sq, "isOutside")
        if okOut and isOut ~= true then
            return false
        end
    end
    if safeIndex(sq, "getRoom") then
        local okRm, rm = callIf(sq, "getRoom")
        if okRm and rm ~= nil then
            return false
        end
    end
    return true
end

function _loco.isPosOutsideIfKnown(cell, x, y)
    if not cell or tonumber(x) == nil or tonumber(y) == nil then
        return false
    end
    local sq = getSquare(cell, x, y)
    if not sq or not safeIndex(sq, "isOutside") then
        return false
    end
    return _loco.isSquareOutside(sq)
end

function _loco.isCampOutside(cell, enclave)
    if not cell or not enclave then
        return false
    end
    return _loco.isPosOutsideIfKnown(cell, tonumber(enclave.x), tonumber(enclave.y))
end

local function isWalkableSquare(cell, x, y, requireOutside)
    if not cell or not safeIndex(cell, "getGridSquare") then
        return true
    end
    local sq = getSquare(cell, x, y)
    if not sq then
        return false
    end
    if safeIndex(sq, "getFloor") then
        local okFl, floor = callIf(sq, "getFloor")
        if not okFl or floor == nil then
            return false
        end
    end
    local okSol, solid = callIf(sq, "isSolid")
    if okSol and solid then
        return false
    end
    local okST, solidTrans = callIf(sq, "isSolidTrans")
    if okST and solidTrans then
        return false
    end
    if safeIndex(sq, "hasWater") then
        local okW, isWater = callIf(sq, "hasWater")
        if okW and isWater then
            return false
        end
    elseif type(sq) == "table" and IsoFlagType ~= nil then
        local okFlag, waterFlag = pcall(function() return IsoFlagType.water end)
        if okFlag and waterFlag ~= nil and safeIndex(sq, "Is") then
            local okW, isWater = callIf(sq, "Is", waterFlag)
            if okW and isWater then
                return false
            end
        end
    end
    if requireOutside == true and not _loco.isSquareOutside(sq) then
        return false
    end
    if safeIndex(sq, "isFree") then
        local okFr, free = callIf(sq, "isFree", true)
        if okFr and free == false then
            return false
        end
    end
    local okObjs, objs = callIf(sq, "getObjects")
    if okObjs and objs then
        local blocked = forEachInList(objs, function(o)
            local md = getMd(o)
            if md and (md.KL_BlocksMovement == true or md.KL_EnclaveProp ~= nil or md.KL_WorldProp ~= nil) then
                return true
            end
            return nil
        end)
        if blocked then
            return false
        end
    end
    return true
end

function EW.resolveWalkableTarget(cell, tx, ty, fallbackX, fallbackY, maxRadius, requireOutside)
    local ntx = tonumber(tx)
    local nty = tonumber(ty)
    if not ntx or not nty then
        return tonumber(fallbackX) or 0, tonumber(fallbackY) or 0, false
    end
    if not cell or not safeIndex(cell, "getGridSquare") then
        return ntx, nty, true
    end
    local wantOut = (requireOutside == true)
    if isWalkableSquare(cell, ntx, nty, wantOut) then
        return ntx, nty, true
    end
    local bx = math.floor(ntx)
    local by = math.floor(nty)
    local maxR = math.max(1, math.floor(tonumber(maxRadius) or 6))

    local function searchSpiral(reqOut)
        for r = 1, maxR do
            local bestX, bestY, bestD = nil, nil, math.huge
            for dy = -r, r do
                for dx = -r, r do
                    if math.max(math.abs(dx), math.abs(dy)) == r then
                        local cx = bx + dx + 0.5
                        local cy = by + dy + 0.5
                        if isWalkableSquare(cell, cx, cy, reqOut) then
                            local d = KL.Util.dist2D(ntx, nty, cx, cy)
                            if d < bestD then
                                bestD = d
                                bestX = cx
                                bestY = cy
                            end
                        end
                    end
                end
            end
            if bestX ~= nil then
                return bestX, bestY
            end
        end
        return nil, nil
    end

    local rx, ry = searchSpiral(wantOut)
    if rx ~= nil then
        return rx, ry, true
    end
    local fx = tonumber(fallbackX)
    local fy = tonumber(fallbackY)
    if wantOut then
        if fx and fy and isWalkableSquare(cell, fx, fy, true) then
            return fx, fy, true
        end
        rx, ry = searchSpiral(false)
        if rx ~= nil then
            return rx, ry, true
        end
    end
    if fx and fy and isWalkableSquare(cell, fx, fy, false) then
        return fx, fy, true
    end
    return fx or ntx, fy or nty, false
end

local function makeWalkCheck(cell, requireOutside)
    if not cell then
        return nil
    end
    local reqOut = (requireOutside == true)
    return function(cx, cy)
        return isWalkableSquare(cell, cx, cy, reqOut)
    end
end

local function hashSlot(key)
    local s = tostring(key or "npc")
    local h = 0
    for i = 1, #s do
        h = (h * 31 + string.byte(s, i)) % 997
    end
    return h
end

local function formationOffset(key, radius)
    local s = tostring(key or "npc")
    local h = 0
    for i = 1, #s do
        h = (h * 31 + string.byte(s, i)) % 360
    end
    local rad = (h * math.pi) / 180.0
    local r = radius or 2.8
    return math.cos(rad) * r, math.sin(rad) * r
end

local function getPathBehavior(actor)
    if not actor then
        return nil
    end
    local ok, pfb = callIf(actor, "getPathFindBehavior2")
    if not ok or not pfb then
        return nil
    end
    if safeIndex(pfb, "pathToLocationF") and safeIndex(pfb, "update") and safeIndex(pfb, "cancel") then
        return pfb
    end
    return nil
end

local function isBehaviorResult(res, targetName)
    if res == nil then
        return false
    end
    if BehaviorResult ~= nil then
        local ok, val = pcall(function() return BehaviorResult[targetName] end)
        if ok and val ~= nil and res == val then
            return true
        end
    end
    return tostring(res) == targetName
end

local function keepActorVisibleAndGrounded(actor)
    if not actor then
        return
    end
    callIf(actor, "setAlpha", 1.0)
    callIf(actor, "setTargetAlpha", 1.0)
    callIf(actor, "setAlpha", 0, 1.0)
    callIf(actor, "setTargetAlpha", 0, 1.0)
    callIf(actor, "setInvisible", false)
end

local function setActorLastPos(actor, lx, ly)
    if not actor then
        return
    end
    if not callIf(actor, "setLastX", lx) and type(actor) == "table" then
        callIf(actor, "setLx", lx)
    end
    if not callIf(actor, "setLastY", ly) and type(actor) == "table" then
        callIf(actor, "setLy", ly)
    end
end

local function syncActorSquare(actor, nx, ny, snapLast)
    if snapLast then
        setActorLastPos(actor, nx, ny)
    else
        local ax, ay = actorXY(actor)
        setActorLastPos(actor, ax or nx, ay or ny)
    end
    callIf(actor, "setX", nx)
    callIf(actor, "setY", ny)
    callIf(actor, "setCurrentSquareFromPosition")
    callIf(actor, "ensureOnTile")
    callIf(actor, "setMovingSquareNow")
end

local function stepActorToward(actor, targetX, targetY, maxStep)
    local ax, ay = actorXY(actor)
    if not ax then
        return false
    end
    local dist = KL.Util.dist2D(ax, ay, targetX, targetY)
    if dist <= 0.1 then
        return false
    end
    local step = math.min(maxStep or 0.45, dist)
    if step <= 0 then
        return false
    end
    local nx = ax + ((targetX - ax) / dist) * step
    local ny = ay + ((targetY - ay) / dist) * step
    local cell = getCellSafe()
    local canStep = true
    if cell then
        canStep = isWalkableSquare(cell, nx, ny)
    end
    if canStep and safeIndex(actor, "setX") and safeIndex(actor, "setY") then
        syncActorSquare(actor, nx, ny, false)
        EW.setLocomotionAnim(actor, true, (maxStep or 0.04) >= 0.07)
    end
    keepActorVisibleAndGrounded(actor)
    callIf(actor, "faceLocation", targetX, targetY)
    return canStep
end

function _loco.setRecord(key, rec)
    local prev = _pathing[key]
    if prev and prev.actor and _loco.byActor[prev.actor] == key then
        _loco.byActor[prev.actor] = nil
    end
    _pathing[key] = rec
    if rec and rec.actor then
        _loco.byActor[rec.actor] = key
    end
end

function _loco.clearRecord(key)
    local prev = _pathing[key]
    if prev and prev.actor and _loco.byActor[prev.actor] == key then
        _loco.byActor[prev.actor] = nil
    end
    _pathing[key] = nil
    return prev
end

function _loco.isLocalHumanPlayer(actor)
    if not actor then
        return false
    end
    local md = getMd(actor)
    if md and md.KL_IsLivingModel == true then
        return false
    end
    if safeIndex(actor, "isLocalPlayer") then
        local okLP, isLP = callIf(actor, "isLocalPlayer")
        if okLP and isLP == true then
            return true
        end
    end
    local lp = getLocalPlayerSafe()
    return lp ~= nil and actor == lp
end

function _loco.actorKey(actor)
    if not actor then
        return nil
    end
    local md = getMd(actor)
    if md then
        if md.KL_AgentId ~= nil then
            return "agent:" .. tostring(md.KL_AgentId)
        end
        if md.KL_CaravanId ~= nil then
            return "caravan:" .. tostring(md.KL_CaravanId)
        end
        if type(md.KL_SlotKey) == "string" and md.KL_SlotKey ~= "" then
            return md.KL_SlotKey
        end
    end
    return _loco.byActor[actor] or actor
end

function _loco.resolvePathKey(actor)
    if not actor then
        return nil
    end
    local md = getMd(actor)
    if md then
        if md.KL_AgentId ~= nil then
            local k = "agent:" .. tostring(md.KL_AgentId)
            if _pathing[k] then
                return k
            end
        end
        if md.KL_CaravanId ~= nil then
            local k = "caravan:" .. tostring(md.KL_CaravanId)
            if _pathing[k] then
                return k
            end
        end
        if type(md.KL_SlotKey) == "string" and md.KL_SlotKey ~= "" then
            if _pathing[md.KL_SlotKey] then
                return md.KL_SlotKey
            end
        end
    end
    return _loco.byActor[actor]
end

function _loco.isFinderProgress(actor, wanted)
    if not actor or not safeIndex(actor, "getFinder") then
        return false
    end
    local okF, finder = callIf(actor, "getFinder")
    if not okF or type(finder) ~= "table" then
        return false
    end
    local prog = finder.progress
    if prog ~= nil then
        return tostring(prog) == wanted
    end
    return false
end

function _loco.isPathComputing(actor, rec)
    if _loco.isFinderProgress(actor, "notyetfound") then
        return true
    end
    if rec and (rec.ticks or 0) < _loco.STUCK_GRACE_TICKS and safeIndex(actor, "hasPath") then
        local okHP, hasP = callIf(actor, "hasPath")
        if okHP and hasP == false then
            return true
        end
    end
    return false
end

function _loco.applyPfb2AnimGated(actor, rec)
    if not actor or not rec then
        return
    end
    local pathReady = true
    if safeIndex(actor, "hasPath") then
        local okHP, hasP = callIf(actor, "hasPath")
        pathReady = (okHP and hasP == true)
        if pathReady and rec.pfb2 and safeIndex(rec.pfb2, "shouldBeMoving") then
            local okSM, sm = callIf(rec.pfb2, "shouldBeMoving")
            if okSM and sm == false then
                pathReady = false
            end
        end
    end
    if pathReady then
        local wantRun = (rec.run == true or rec.sprint == true)
        local wantSprint = (wantRun and rec.sprint == true)
        EW.setLocomotionAnim(actor, true, wantRun, wantSprint)
        callIf(actor, "setForceSprint", wantSprint)
    else
        EW.setLocomotionAnim(actor, false, false, false)
        callIf(actor, "setForceSprint", false)
        callIf(actor, "setVariable", "bMoving", false)
    end
end

function _loco.applySquadSpacing(cell, tx, ty, selfKey, selfActor, requireOutside)
    local ntx = tonumber(tx)
    local nty = tonumber(ty)
    if not ntx or not nty then
        return tx, ty
    end
    local minSep = _loco.SQUAD_MIN_SEP
    local blockers = {}
    local function addBlocker(bx, by)
        if bx and by then
            blockers[#blockers + 1] = { bx, by }
        end
    end
    for k, rec in pairs(_pathing) do
        if k ~= selfKey and rec and rec.active and rec.actor ~= selfActor and rec.tx and rec.ty then
            if KL.Util.dist2D(ntx, nty, rec.tx, rec.ty) <= (minSep * 2.5) then
                addBlocker(rec.tx, rec.ty)
            end
        end
    end
    for _, act in pairs(_actors) do
        if act ~= selfActor and isActorValid(act) and isLivingModel(act) then
            local ax, ay = actorXY(act)
            if ax and KL.Util.dist2D(ntx, nty, ax, ay) <= (minSep * 2.5) then
                addBlocker(ax, ay)
            end
        end
    end
    for _, list in pairs(_reinforceActors) do
        if type(list) == "table" then
            for i = 1, #list do
                local act = list[i]
                if act ~= selfActor and isActorValid(act) and isLivingModel(act) then
                    local ax, ay = actorXY(act)
                    if ax and KL.Util.dist2D(ntx, nty, ax, ay) <= (minSep * 2.5) then
                        addBlocker(ax, ay)
                    end
                end
            end
        end
    end
    if #blockers == 0 then
        return ntx, nty
    end
    local function minClearance(cx, cy)
        local worst = math.huge
        for i = 1, #blockers do
            local d = KL.Util.dist2D(cx, cy, blockers[i][1], blockers[i][2])
            if d < worst then
                worst = d
            end
        end
        return worst
    end
    if minClearance(ntx, nty) >= minSep then
        return ntx, nty
    end
    local reqOut = (requireOutside == true)
    local baseAngle = ((hashSlot(selfKey) % 8) * math.pi) * 0.25
    local bestX, bestY, bestClear = ntx, nty, minClearance(ntx, nty)
    for i = 0, 7 do
        local ang = baseAngle + i * (math.pi * 0.25)
        local cx = ntx + math.cos(ang) * (minSep + 0.25)
        local cy = nty + math.sin(ang) * (minSep + 0.25)
        if not cell or isWalkableSquare(cell, cx, cy, reqOut) then
            local clr = minClearance(cx, cy)
            if clr >= minSep then
                return cx, cy
            end
            if clr > bestClear then
                bestClear = clr
                bestX = cx
                bestY = cy
            end
        end
    end
    return bestX, bestY
end

function _loco.pickSidestepPoint(cell, ax, ay, tx, ty, requireOutside, seedKey)
    local dx = (tx or ax) - ax
    local dy = (ty or ay) - ay
    local d = math.sqrt(dx * dx + dy * dy)
    local px, py = 0, 1
    if d > 0.05 then
        px, py = -dy / d, dx / d
    end
    local sign = ((hashSlot(seedKey) % 2) == 0) and 1 or -1
    local reqOut = (requireOutside == true)
    local candidates = {
        { ax + px * 2.5 * sign, ay + py * 2.5 * sign },
        { ax - px * 2.5 * sign, ay - py * 2.5 * sign },
        { ax + (d > 0.05 and (-dx / d) * 2.2 or 2.2), ay + (d > 0.05 and (-dy / d) * 2.2 or 0) },
    }
    for i = 1, #candidates do
        local rx, ry, ok = EW.resolveWalkableTarget(cell, candidates[i][1], candidates[i][2], ax, ay, 4, reqOut)
        if ok and KL.Util.dist2D(ax, ay, rx, ry) >= 1.2 then
            return rx, ry
        end
    end
    return nil, nil
end

stopPathing = function(key)
    local rec = _loco.clearRecord(key)
    if not rec then
        return
    end
    local actor = rec.actor
    if not actor then
        return
    end
    local pfb = rec.pfb2 or getPathBehavior(actor)
    if pfb then
        callIf(pfb, "cancel")
    end
    local ax, ay = actorXY(actor)
    if ax and ay then
        setActorLastPos(actor, ax, ay)
    end
    callIf(actor, "setPath2", nil)
    callIf(actor, "setVariable", "bPathfind", false)
    callIf(actor, "setVariable", "bMoving", false)
    callIf(actor, "setForceRun", false)
    callIf(actor, "setForceSprint", false)
    callIf(actor, "setSprinting", false)
    EW.setLocomotionAnim(actor, false, false, false)
    keepActorVisibleAndGrounded(actor)
end

function _loco.clearKnockdown(key, actor)
    if key ~= nil then
        _loco.knockdownTicks[key] = nil
    end
    if actor ~= nil then
        _loco.knockdownTicks[actor] = nil
        local ak = _loco.actorKey(actor)
        if ak ~= nil then
            _loco.knockdownTicks[ak] = nil
        end
        local md = getMd(actor)
        if md and md.KL_AgentId ~= nil then
            _loco.knockdownTicks[md.KL_AgentId] = nil
        end
    end
end

local function clearActorCombatState(key)
    if not key then
        return
    end
    local rec = _pathing[key]
    local aimRec = _combat.aimTarget[key]
    local combatActor = (rec and rec.actor) or (aimRec and aimRec.actor) or (_combat.anim[key] and _combat.anim[key].actor) or nil
    _loco.clearKnockdown(key, rec and rec.actor or nil)
    stopPathing(key)
    _cd.hostileWarnTick[key] = nil
    _cd.lastAttackTick[key] = nil
    _cd.aiming[key] = nil
    _combat.aimTarget[key] = nil
    _cd.pathFailures[key] = nil
    _cd.pathBackoff[key] = nil
    _loco.lastRepathTick[key] = nil
    if _combat.anim[key] ~= nil then
        _combat.releaseAnim(key, _combat.anim[key])
    elseif combatActor ~= nil then
        _combat.releaseCombatPose(combatActor, false)
    end
    _combat.slotAmmo[key] = nil
    if type(_cd.wander) == "table" then
        _cd.wander[key] = nil
    end
end

function _loco.isInSoftLockState(actor)
    local okSt, stName = callIf(actor, "getCurrentStateName")
    if okSt and type(stName) == "string" then
        if stName == "PlayerOnGroundState" or stName == "PlayerHitReactionState" or stName == "BumpedState" then
            return true
        end
    end
    local okFl, onFl = callIf(actor, "isOnFloor")
    if okFl and onFl == true then
        return true
    end
    local okKd, kd = callIf(actor, "isKnockedDown")
    if okKd and kd == true then
        return true
    end
    return false
end

function _loco.checkFriendlyKnockdown(actor)
    if not actor or _loco.isLocalHumanPlayer(actor) then
        return false
    end
    local md = getMd(actor)
    if not md or md.KL_IsLivingModel ~= true or md.KL_IsSurvivor ~= true or md.KL_IsRaider == true then
        return false
    end
    local kdKey = _loco.actorKey(actor)
    if kdKey == nil then
        return false
    end
    if not _loco.isInSoftLockState(actor) then
        _loco.knockdownTicks[kdKey] = nil
        return false
    end
    local ticks = (_loco.knockdownTicks[kdKey] or 0) + 1
    _loco.knockdownTicks[kdKey] = ticks
    if ticks < _loco.KNOCKDOWN_RECOVER_TICKS then
        return false
    end
    _loco.knockdownTicks[kdKey] = 0
    callIf(actor, "setKnockedDown", false)
    callIf(actor, "setOnFloor", false)
    callIf(actor, "setHitReaction", "")
    callIf(actor, "setBumpDone", true)
    callIf(actor, "setBumpFall", false)
    callIf(actor, "setBumpStaggered", false)
    callIf(actor, "setBumpType", "")
    callIf(actor, "setBumpedChr", nil)
    callIf(actor, "clearVariable", "HitReaction")
    callIf(actor, "clearVariable", "BumpFall")
    callIf(actor, "clearVariable", "BumpType")
    callIf(actor, "reportEvent", "EventGetUp")
    local okDef, defState = callIf(actor, "getDefaultState")
    if okDef and defState ~= nil then
        callIf(actor, "changeState", defState)
    else
        callIf(actor, "setDefaultState")
    end
    return true
end

function _loco.sanitizeIdleActor(actor)
    if not actor then
        return
    end
    local dirty = false
    local okM, mv = callIf(actor, "isMoving")
    if okM and mv == true then
        dirty = true
    end
    if not dirty then
        local okR, rn = callIf(actor, "isRunning")
        if okR and rn == true then
            dirty = true
        end
    end
    if not dirty then
        local okS, sp = callIf(actor, "isSprinting")
        if okS and sp == true then
            dirty = true
        end
    end
    if not dirty and safeIndex(actor, "isForceRun") then
        local okF, fr = callIf(actor, "isForceRun")
        if okF and fr == true then
            dirty = true
        end
    end
    if not dirty and safeIndex(actor, "getVariableBoolean") then
        local okP, bp = callIf(actor, "getVariableBoolean", "bPathfind")
        local okBM, bm = callIf(actor, "getVariableBoolean", "bMoving")
        if (okP and bp == true) or (okBM and bm == true) then
            dirty = true
        end
    end
    if dirty then
        EW.setLocomotionAnim(actor, false, false, false)
        callIf(actor, "setForceSprint", false)
        callIf(actor, "setVariable", "bPathfind", false)
        callIf(actor, "setVariable", "bMoving", false)
    end
end

function _loco.isPassiveHold(agent)
    if type(agent) ~= "table" or agent.escortPlayerId == nil then
        return false
    end
    if agent.companionStance ~= "PASSIVE" then
        return false
    end
    if KL.CombatAI and type(KL.CombatAI.isSelfDefenseActive) == "function" then
        local okSD, active = pcall(KL.CombatAI.isSelfDefenseActive, agent)
        if okSD and active == true then
            return false
        end
    end
    return true
end

function _loco.isSquareDoorwayOrNarrow(cell, x, y)
    if not cell or tonumber(x) == nil or tonumber(y) == nil then
        return false
    end
    local gx, gy = math.floor(x), math.floor(y)
    local sq = getSquare(cell, gx, gy)
    if not sq then
        return false
    end
    local okDoor, door = callIf(sq, "getDoor", true)
    if okDoor and door ~= nil then
        return true
    end
    local okDoor2, door2 = callIf(sq, "getDoor", false)
    if okDoor2 and door2 ~= nil then
        return true
    end
    local okObjs, objs = callIf(sq, "getObjects")
    if okObjs and objs then
        local foundDoor = forEachInList(objs, function(obj)
            if type(instanceof) == "function" then
                local okD, isD = pcall(instanceof, obj, "IsoDoor")
                if okD and isD == true then
                    return true
                end
            end
            local okNM, nm = callIf(obj, "getObjectName")
            if okNM and nm == "Door" then
                return true
            end
            return nil
        end)
        if foundDoor then
            return true
        end
    end
    local nWalk = isWalkableSquare(cell, gx, gy - 1, false)
    local sWalk = isWalkableSquare(cell, gx, gy + 1, false)
    local eWalk = isWalkableSquare(cell, gx + 1, gy, false)
    local wWalk = isWalkableSquare(cell, gx - 1, gy, false)
    if (not nWalk and not sWalk) or (not eWalk and not wWalk) then
        return true
    end
    return false
end

function _loco.computeCompanionFollowPoint(cell, actor, playerObj, key, px, py, playerOut)
    local ax, ay = actorXY(actor)
    local pid = playerObj and KL.Util.getPlayerId(playerObj) or "local_player"
    local prev = _cd.lastPlayerPos[pid]
    local bx, by = 0, 0
    if prev and prev.x ~= nil and prev.y ~= nil then
        local mdx = px - prev.x
        local mdy = py - prev.y
        local md = math.sqrt(mdx * mdx + mdy * mdy)
        if md > 0.15 then
            bx = -mdx / md
            by = -mdy / md
        end
    end
    if bx == 0 and by == 0 and ax and ay then
        local adx = ax - px
        local ady = ay - py
        local ad = math.sqrt(adx * adx + ady * ady)
        if ad > 0.15 then
            bx = adx / ad
            by = ady / ad
        end
    end
    if bx == 0 and by == 0 then
        local ox, oy = formationOffset(key, 1.0)
        local od = math.sqrt(ox * ox + oy * oy)
        if od > 0.01 then
            bx, by = ox / od, oy / od
        else
            bx, by = -1, 0
        end
    end

    local latX, latY = -by, bx
    local side = ((hashSlot(key) % 2) == 0) and 1 or -1
    local trailDist = 2.8
    local candidates = {
        { px + bx * trailDist + latX * 0.75 * side, py + by * trailDist + latY * 0.75 * side },
        { px + bx * 2.5 - latX * 1.4 * side, py + by * 2.5 - latY * 1.4 * side },
        { px + latX * 2.6 * side, py + latY * 2.6 * side },
        { px - latX * 2.6 * side, py - latY * 2.6 * side },
        { px + bx * 3.4, py + by * 3.4 },
    }

    local bestX, bestY = nil, nil
    for i = 1, #candidates do
        local cx, cy = candidates[i][1], candidates[i][2]
        local rx, ry, ok = EW.resolveWalkableTarget(cell, cx, cy, px, py, 4, playerOut)
        local dPlayer = KL.Util.dist2D(px, py, rx, ry)
        if ok and dPlayer >= (CFG.ESCORT_FOLLOW_MIN - 0.15) and dPlayer <= (CFG.ESCORT_FOLLOW_MAX + 0.4) then
            if not _loco.isSquareDoorwayOrNarrow(cell, rx, ry) then
                bestX, bestY = rx, ry
                break
            elseif bestX == nil then
                bestX, bestY = rx, ry
            end
        end
    end

    if bestX == nil then
        local ox, oy = formationOffset(key, 2.8)
        bestX, bestY = EW.resolveWalkableTarget(cell, px + ox, py + oy, px, py, 6, playerOut)
    end
    return _loco.applySquadSpacing(cell, bestX, bestY, key, actor, playerOut)
end

function _loco.syncCompanionWaitInOpu(actor, key, rec)
    local md = getMd(actor)
    if not md or md.KL_AgentId == nil then
        return false
    end
    if not (KL.NPCBrain and type(KL.NPCBrain.getAgent) == "function") then
        return false
    end
    local okA, ag = pcall(KL.NPCBrain.getAgent, md.KL_AgentId)
    if not okA or type(ag) ~= "table" or ag.escortPlayerId == nil or ag.companionMode ~= "WAIT" then
        return false
    end
    local wx, wy = tonumber(ag.companionWaitX), tonumber(ag.companionWaitY)
    local ax, ay = actorXY(actor)
    if not wx or not wy or not ax or not ay then
        return false
    end
    local drift = KL.Util.dist2D(ax, ay, wx, wy)
    if drift <= CFG.ESCORT_WAIT_DRIFT then
        if rec and rec.tx ~= nil and rec.ty ~= nil and KL.Util.dist2D(rec.tx, rec.ty, wx, wy) > CFG.ESCORT_WAIT_DRIFT then
            stopPathing(key)
            _loco.sanitizeIdleActor(actor)
            return true
        end
    end
    return false
end

-- Drive living IsoPlayer NPCs through Build 42's native PathFindBehavior2 so
-- Events.OnPlayerUpdate steps PathFindBehavior2:update() between preupdate()
-- and postupdate() with smooth root-motion walking/running animations.
local function moveActorToward(actor, key, tx, ty, maxStep, run, sprint, moveOpts)
    if not actor or tx == nil or ty == nil then
        return false
    end
    local ax, ay = actorXY(actor)
    if not ax then
        return false
    end
    local opts = (type(moveOpts) == "table") and moveOpts or nil
    local isCombat = (opts and opts.combat == true) or false
    local isUrgent = (opts and opts.urgent == true) or false
    local reqOut = (opts and opts.requireOutside == true) or false
    local fbX = (opts and opts.fallbackX) or ax
    local fbY = (opts and opts.fallbackY) or ay

    local cell = getCellSafe()
    if cell then
        local rx, ry = EW.resolveWalkableTarget(cell, tx, ty, fbX, fbY, 6, reqOut)
        tx, ty = rx, ry
    end

    local backoff = _cd.pathBackoff[key]
    if backoff then
        if _tick < (backoff.untilTick or 0)
            and KL.Util.dist2D(backoff.tx or tx, backoff.ty or ty, tx, ty) <= 3.5 then
            return false
        end
        _cd.pathBackoff[key] = nil
    end
    local wantRun = (run or sprint) and true or false
    local wantSprint = (wantRun and sprint) and true or false
    if isLivingModel(actor) then
        -- Always release combat aim / restore setNpc(true) before PathFindBehavior2 movement
        if key ~= nil then
            local activeAnim = _combat.anim[key]
            if activeAnim and (activeAnim.kind == "FIRE" or activeAnim.kind == "MELEE") then
                _combat.releaseAnim(key, activeAnim)
            end
            if _cd.aiming[key] == true or _combat.aimTarget[key] ~= nil then
                setAimingState(key, actor, false)
            end
        end
        callIf(actor, "setNpc", true)
        callIf(actor, "setBannedAttacking", false)
        callIf(actor, "setIgnoreMovement", false)
        callIf(actor, "setBlockMovement", false)
        callIf(actor, "setForceAim", false)
        local pfb = getPathBehavior(actor)
        if pfb then
            local existing = _pathing[key]
            local retargetDist = isCombat and _loco.COMBAT_RETARGET_DIST or _loco.RETARGET_DIST
            if existing and existing.active and existing.mode == "pfb2" and existing.actor == actor then
                local shift = KL.Util.dist2D(existing.tx, existing.ty, tx, ty)
                local sinceRepath = _tick - (existing.repathTick or _loco.lastRepathTick[key] or -1000)
                local computing = _loco.isPathComputing(actor, existing)
                local keepCurrent = (shift < retargetDist)
                    or (computing and shift < _loco.URGENT_SHIFT_DIST)
                    or (sinceRepath < _loco.REPATH_COOLDOWN and not (isUrgent and shift >= _loco.URGENT_SHIFT_DIST))
                if keepCurrent then
                    existing.run = wantRun
                    existing.sprint = wantSprint
                    _loco.applyPfb2AnimGated(actor, existing)
                    keepActorVisibleAndGrounded(actor)
                    return true
                end
            end
            local tz = readActorZ(actor)
            callIf(actor, "setVariable", "bPathfind", false)
            callIf(pfb, "pathToLocationF", tx, ty, tz)
            _loco.lastRepathTick[key] = _tick
            local rec = {
                actor = actor,
                pfb2 = pfb,
                mode = "pfb2",
                tx = tx,
                ty = ty,
                origTx = tx,
                origTy = ty,
                tz = tz,
                run = wantRun,
                sprint = wantSprint,
                active = true,
                ticks = 0,
                opuTicks = 0,
                opuDriven = false,
                lastOpuTick = -1,
                repathTick = _tick,
                lastCheckTick = 0,
                lastX = ax,
                lastY = ay,
                stuckChecks = 0,
                sidestepped = false,
                requireOutside = reqOut,
                fallbackX = fbX,
                fallbackY = fbY,
            }
            _loco.setRecord(key, rec)
            _loco.applyPfb2AnimGated(actor, rec)
            keepActorVisibleAndGrounded(actor)
            return true
        end
    end
    EW.setLocomotionAnim(actor, true, wantRun, wantSprint)
    keepActorVisibleAndGrounded(actor)
    if not isLivingModel(actor) then
        return stepActorToward(actor, tx, ty, maxStep)
    end
    _loco.setRecord(key, {
        actor = actor,
        mode = "manual",
        tx = tx,
        ty = ty,
        speed = wantSprint and 0.11 or (wantRun and 0.08 or 0.04),
        run = wantRun,
        sprint = wantSprint,
        active = true,
        ticks = 0,
        lastCheckTick = 0,
        lastX = ax,
        lastY = ay,
        stuckChecks = 0,
    })
    return stepActorToward(actor, tx, ty, maxStep)
end

function _loco.stepPfb2Record(key, rec, actor, isOpu)
    local ax, ay = actorXY(actor)
    if not ax then
        rec.active = false
        return
    end
    rec.ticks = (rec.ticks or 0) + 1
    if isOpu then
        _loco.applyPfb2AnimGated(actor, rec)
    else
        callIf(actor, "setForceRun", rec.run == true)
        callIf(actor, "setSprinting", rec.sprint == true)
    end
    keepActorVisibleAndGrounded(actor)

    local okU, res
    if rec.sprint == true then
        okU, res = callIf(rec.pfb2, "update", 1.75)
        if not okU then
            okU, res = callIf(rec.pfb2, "update")
        end
    elseif rec.run == true then
        okU, res = callIf(rec.pfb2, "update", 1.45)
        if not okU then
            okU, res = callIf(rec.pfb2, "update")
        end
    else
        okU, res = callIf(rec.pfb2, "update")
    end

    local computing = _loco.isPathComputing(actor, rec)
    if (not computing or rec.ticks >= _loco.STUCK_GRACE_TICKS)
        and (rec.ticks - (rec.lastCheckTick or 0)) >= _loco.STUCK_CHECK_TICKS then
        local moved = KL.Util.dist2D(ax, ay, rec.lastX or ax, rec.lastY or ay)
        if moved < _loco.STUCK_MIN_MOVE then
            rec.stuckChecks = (rec.stuckChecks or 0) + 1
            if rec.stuckChecks == 1 and not rec.sidestepped then
                local cell = getCellSafe()
                local sx, sy = _loco.pickSidestepPoint(cell, ax, ay, rec.tx, rec.ty, rec.requireOutside, key)
                if sx and sy then
                    rec.sidestepped = true
                    rec.origTx = rec.origTx or rec.tx
                    rec.origTy = rec.origTy or rec.ty
                    rec.tx = sx
                    rec.ty = sy
                    callIf(rec.pfb2, "pathToLocationF", sx, sy, rec.tz or readActorZ(actor))
                end
            end
        else
            rec.stuckChecks = 0
        end
        rec.lastCheckTick = rec.ticks
        rec.lastX = ax
        rec.lastY = ay
    end

    local arrived = isBehaviorResult(res, "Succeeded")
        or KL.Util.dist2D(ax, ay, rec.tx, rec.ty) <= 0.65
    local finderFailed = _loco.isFinderProgress(actor, "failed")
    local failed = (not okU)
        or isBehaviorResult(res, "Failed")
        or finderFailed
        or (rec.stuckChecks or 0) >= _loco.STUCK_LIMIT
        or rec.ticks >= 900
    if arrived then
        _cd.pathFailures[key] = nil
        _cd.pathBackoff[key] = nil
        stopPathing(key)
    elseif failed then
        local faceX = rec.origTx or rec.tx
        local faceY = rec.origTy or rec.ty
        local fails = (_cd.pathFailures[key] or 0) + 1
        _cd.pathFailures[key] = fails
        if finderFailed or (rec.stuckChecks or 0) >= _loco.STUCK_LIMIT or fails >= _loco.STUCK_LIMIT then
            _cd.pathBackoff[key] = {
                untilTick = _tick + _loco.FAIL_COOLDOWN,
                tx = faceX,
                ty = faceY,
            }
            _cd.pathFailures[key] = 0
        end
        stopPathing(key)
        if faceX and faceY then
            callIf(actor, "faceLocation", faceX, faceY)
        end
    elseif isOpu then
        _loco.applyPfb2AnimGated(actor, rec)
    end
end

-- Per-actor Build 42 OnPlayerUpdate driver: executes inside IsoPlayer.updateInternal2()
-- between preupdate() and postupdate() so PathFindBehavior2 nx/ny deltas and
-- Build 42 combat aim / attack / reload animations commit cleanly every frame.
function EW.onPlayerUpdate(actor)
    if not actor or _loco.isLocalHumanPlayer(actor) then
        return
    end
    local key = _loco.resolvePathKey(actor)
    local pathRec = (key ~= nil) and _pathing[key] or nil
    local isWalking = (pathRec ~= nil and pathRec.active == true and (type(actor) ~= "table" or pathRec.actor == actor))
    local animKey = _combat.resolveAnimKey(actor, nil)
    local activeCombat = _combat.stepAnimForActor(actor, animKey, isWalking)

    if key == nil then
        if not isLivingModel(actor) then
            return
        end
        _loco.checkFriendlyKnockdown(actor)
        if activeCombat == nil then
            _loco.sanitizeIdleActor(actor)
        end
        return
    end
    local rec = _pathing[key]
    if not rec or not rec.active or (type(actor) == "table" and rec.actor ~= actor) then
        if _loco.byActor[actor] == key then
            _loco.byActor[actor] = nil
        end
        return
    end
    if rec.actor ~= actor then
        rec.actor = actor
        _loco.byActor[actor] = key
    end
    if not isActorValid(actor) then
        _loco.clearRecord(key)
        _cd.pathFailures[key] = nil
        _cd.pathBackoff[key] = nil
        _loco.clearKnockdown(key, actor)
        return
    end
    if isZombieActor(actor) then
        local md = getMd(actor)
        if md and md.KL_IsLivingModel == true then
            stripKLIdentityTags(actor)
        end
        clearActorCombatState(key)
        return
    end
    _loco.checkFriendlyKnockdown(actor)
    if type(activeCombat) == "table" and (activeCombat.kind == "FIRE" or activeCombat.kind == "MELEE") then
        return
    end
    if _loco.syncCompanionWaitInOpu(actor, key, rec) then
        return
    end
    if rec.mode == "pfb2" and rec.pfb2 then
        rec.opuDriven = true
        rec.lastOpuTick = _tick
        rec.opuTicks = (rec.opuTicks or 0) + 1
        _loco.stepPfb2Record(key, rec, actor, true)
    end
end

-- Per-tick movement driver: prunes invalid/zombie records, drives non-OPU
-- (headless/unit-test) pfb2 records, and keeps manual fallback for mocks/legacy actors.
function EW.onTickPathing()
    _combat.sweepExpiredAnims()
    _combat.refreshAimFacing()
    for key, rec in pairs(_pathing) do
        if rec.active then
            local actor = rec.actor
            if not isActorValid(actor) then
                _loco.clearRecord(key)
                _cd.pathFailures[key] = nil
                _cd.pathBackoff[key] = nil
                _loco.clearKnockdown(key, actor)
            elseif isZombieActor(actor) then
                local md = getMd(actor)
                if md and md.KL_IsLivingModel == true then
                    stripKLIdentityTags(actor)
                end
                clearActorCombatState(key)
            else
                if rec.mode == "pfb2" and rec.pfb2 then
                    if rec.opuDriven ~= true then
                        _loco.stepPfb2Record(key, rec, actor, false)
                    end
                else
                    local ax, ay = actorXY(actor)
                    if not ax then
                        rec.active = false
                    else
                        rec.ticks = (rec.ticks or 0) + 1
                        local dist = KL.Util.dist2D(ax, ay, rec.tx, rec.ty)
                        if dist <= 0.35 then
                            rec.active = false
                            _loco.clearRecord(key)
                            _cd.pathFailures[key] = nil
                            _cd.pathBackoff[key] = nil
                            EW.setLocomotionAnim(actor, false, false)
                            keepActorVisibleAndGrounded(actor)
                        else
                            local stepped = stepActorToward(actor, rec.tx, rec.ty, rec.speed or 0.04)
                            if not stepped then
                                rec.stuckChecks = (rec.stuckChecks or 0) + 1
                                if rec.stuckChecks >= _loco.STUCK_LIMIT then
                                    _cd.pathBackoff[key] = {
                                        untilTick = _tick + _loco.FAIL_COOLDOWN,
                                        tx = rec.tx,
                                        ty = rec.ty,
                                    }
                                    stopPathing(key)
                                end
                            else
                                rec.stuckChecks = 0
                            end
                        end
                    end
                end
            end
        end
    end
end

local function hasAnyEntries(tbl)
    if type(tbl) ~= "table" then
        return false
    end
    for _ in pairs(tbl) do
        return true
    end
    return false
end

local function onTickPathingGuarded()
    if KL.Util and type(KL.Util.isAuthoritative) == "function" then
        local okA, auth = pcall(KL.Util.isAuthoritative)
        if okA and not auth then
            return
        end
    end
    _combat.stepClockTick()
    if hasAnyEntries(_pathing) then
        pcall(EW.onTickPathing)
    elseif hasAnyEntries(_combat.anim) or hasAnyEntries(_combat.aimTarget) then
        pcall(_combat.sweepExpiredAnims)
        pcall(_combat.refreshAimFacing)
    end
    if hasAnyEntries(_actors) or hasAnyEntries(_caravanActors)
        or hasAnyEntries(_raidActors) or hasAnyEntries(_reinforceActors) then
        local Combat = KL.CombatAI
        if Combat and type(Combat.tickCombat) == "function" then
            _cd.combatTickAccum = (_cd.combatTickAccum or 0) + 1
            if _cd.combatTickAccum >= CFG.COMBAT_TICK_STRIDE then
                _cd.combatTickAccum = 0
                _cd.combatTick = (_cd.combatTick or 0) + CFG.COMBAT_TICK_STRIDE
                local livingNpcs = EW.getActiveLivingActors()
                if #livingNpcs > 0 then
                    local cell = getCellSafe()
                    local lp = getLocalPlayerSafe()
                    pcall(Combat.tickCombat, {
                        cell = cell,
                        livingNpcs = livingNpcs,
                        playerObj = lp,
                        getCell = getCellSafe,
                        getLivingNpcs = function() return livingNpcs end,
                        getPlayer = getLocalPlayerSafe,
                        getAgent = function(agentId)
                            return KL.NPCBrain and KL.NPCBrain.getAgent and KL.NPCBrain.getAgent(agentId) or nil
                        end,
                        getTick = _combat.getClockTick,
                        isDead = isDeadActor,
                        getActorXY = actorXY,
                    })
                end
            end
        end
    end
end

function _loco.onPlayerUpdateGuarded(actor)
    if not actor then
        return
    end
    if KL.Util and type(KL.Util.isAuthoritative) == "function" then
        local okA, auth = pcall(KL.Util.isAuthoritative)
        if okA and not auth then
            return
        end
    end
    pcall(EW.onPlayerUpdate, actor)
end

if type(Events) == "table" and Events.OnTick and type(Events.OnTick.Add) == "function"
    and not KL._EnclaveWorldTickHooked then
    KL._EnclaveWorldTickHooked = true
    pcall(function() Events.OnTick.Add(onTickPathingGuarded) end)
end

function _loco.ensureOpuHook()
    if KL._EnclaveWorldOpuHooked then
        return true
    end
    if type(Events) == "table" and Events.OnPlayerUpdate and type(Events.OnPlayerUpdate.Add) == "function" then
        KL._EnclaveWorldOpuHooked = true
        pcall(function() Events.OnPlayerUpdate.Add(_loco.onPlayerUpdateGuarded) end)
        return true
    end
    return false
end

_loco.ensureOpuHook()
if not KL._EnclaveWorldOpuHooked and type(Events) == "table" then
    if Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        pcall(function() Events.OnGameStart.Add(_loco.ensureOpuHook) end)
    end
    if Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
        pcall(function() Events.OnCreatePlayer.Add(_loco.ensureOpuHook) end)
    end
end

local function stripCorpseTags(body)
    if not body then
        return
    end
    local md = getMd(body)
    if md then
        for i = 1, #KL_IDENTITY_KEYS do
            md[KL_IDENTITY_KEYS[i]] = nil
        end
    end
    callIf(body, "setReanimateTime", -1)
end

local function reportEnclaveCasualty(enclaveId, agentId, cx, cy)
    local T = getTactics()
    if not enclaveId or not T or type(T.reportSquadCasualty) ~= "function" then
        return false
    end
    pcall(T.reportSquadCasualty, enclaveId, agentId, cx, cy)
    if KL.NPCBrain and type(KL.NPCBrain.getEnclave) == "function" then
        local enc = KL.NPCBrain.getEnclave(enclaveId)
        if enc and type(enc.memberIds) == "table" then
            for i = 1, #enc.memberIds do
                local mid = enc.memberIds[i]
                if mid ~= agentId then
                    local mate = EW.getActor(mid)
                    local mateAgent = KL.NPCBrain.getAgent and KL.NPCBrain.getAgent(mid) or nil
                    if mate and mateAgent then
                        EW.emitTacticalBark(mate, mateAgent, enc, "SQUAD_REGROUP", { casualtyId = agentId })
                        break
                    end
                end
            end
        end
    end
    return true
end

local function onCharacterDeathGuarded(character)
    if not character or character == getLocalPlayerSafe() then
        return
    end
    local md = getMd(character)
    if not md or md.KL_IsLivingModel ~= true then
        return
    end
    local wasZombie = isZombieActor(character)
    local wasRaider = (md.KL_IsRaider == true)
    local encId = md.KL_EnclaveId
    local agId = md.KL_AgentId
    local alreadyReported = (md.KL_CasualtyReported == true)
    local cx, cy = actorXY(character)

    if md.KL_RaidId and not md.KL_KillCounted and not wasZombie
        and KL.Raids and type(KL.Raids.onRaiderKilled) == "function" then
        pcall(KL.Raids.onRaiderKilled, character)
    end
    if wasRaider and not wasZombie then
        pcall(EW.onWorldThreatKilled, character, nil, true)
    elseif encId and agId and not wasRaider and not wasZombie and not alreadyReported then
        md.KL_CasualtyReported = true
        pcall(reportEnclaveCasualty, encId, agId, cx, cy)
    end
    if agId ~= nil and not wasZombie and KL.NPCBrain and type(KL.NPCBrain.onAgentKilled) == "function" then
        pcall(KL.NPCBrain.onAgentKilled, agId, "world_death")
    end
    local dkey = _combat.resolveAnimKey(character, nil)
    if dkey ~= nil then
        _cd.aiming[dkey] = nil
        _combat.aimTarget[dkey] = nil
        if _combat.anim[dkey] ~= nil then
            _combat.releaseAnim(dkey, _combat.anim[dkey])
        end
    end
    _combat.releaseCombatPose(character, false)
    stripKLIdentityTags(character)
    local okSq, sq = callIf(character, "getCurrentSquare")
    if okSq and sq and safeIndex(sq, "getDeadBodys") then
        local okBodies, bodies = callIf(sq, "getDeadBodys")
        if okBodies and bodies then
            forEachInList(bodies, function(body)
                local bmd = getMd(body)
                if bmd and bmd.KL_IsLivingModel == true then
                    stripCorpseTags(body)
                end
                return nil
            end)
        end
    end
end

local function onDeadBodySpawnGuarded(body)
    if not body then
        return
    end
    local md = getMd(body)
    if md and md.KL_IsLivingModel == true then
        stripCorpseTags(body)
    end
end

if type(Events) == "table" and Events.OnCharacterDeath and type(Events.OnCharacterDeath.Add) == "function"
    and not KL._EnclaveWorldDeathHooked then
    KL._EnclaveWorldDeathHooked = true
    pcall(function() Events.OnCharacterDeath.Add(onCharacterDeathGuarded) end)
end

if type(Events) == "table" and Events.OnDeadBodySpawn and type(Events.OnDeadBodySpawn.Add) == "function"
    and not KL._EnclaveWorldCorpseHooked then
    KL._EnclaveWorldCorpseHooked = true
    pcall(function() Events.OnDeadBodySpawn.Add(onDeadBodySpawnGuarded) end)
end

-------------------------------------------------------------------------------
-- Camp Prop Materialization (delegated to KL_CampGenerator with safe fallback)
-------------------------------------------------------------------------------
local function removeFallbackCampLights(enclaveId)
    local entries = _campLights[enclaveId]
    if type(entries) ~= "table" then
        _campLights[enclaveId] = nil
        return
    end
    local cell = getCellSafe()
    for i = 1, #entries do
        local e = entries[i]
        local light = e and e.light or nil
        if light == nil and cell and e and safeIndex(cell, "getLightSourceAt") then
            local okL, found = callIf(cell, "getLightSourceAt", e.x, e.y, e.z)
            if okL and found then
                light = found
            end
        end
        if light ~= nil then
            callIf(light, "setActive", false)
            if cell then
                callIf(cell, "removeLamppost", light)
            end
        end
    end
    _campLights[enclaveId] = nil
end

function EW.removeCampLights(enclaveId)
    local CG = KL.CampGenerator
    if CG and type(CG.removeCampLights) == "function" then
        pcall(CG.removeCampLights, enclaveId)
    end
    removeFallbackCampLights(enclaveId)
end

function EW.materializeCamp(enclave)
    if not enclave then
        return false
    end
    local cell = getCellSafe()
    if not cell then
        return false
    end
    local cx = math.floor(tonumber(enclave.x) or 0)
    local cy = math.floor(tonumber(enclave.y) or 0)
    if not getSquare(cell, cx, cy) then
        return false
    end

    local CG = KL.CampGenerator
    if CG and type(CG.materializeCamp) == "function" then
        local ok, res = pcall(CG.materializeCamp, enclave, cell)
        if ok then
            return res == true
        end
    end

    -- Minimal safe fallback if KL_CampGenerator is not loaded
    if enclave.id ~= nil and safeIndex(cell, "addLamppost") then
        local existing = _campLights[enclave.id]
        if type(existing) ~= "table" or #existing == 0 then
            local lx, ly = cx, cy + 2
            if getSquare(cell, lx, ly) then
                local okL, light = callIf(cell, "addLamppost", lx, ly, 0, 1.0, 0.62, 0.30, 9)
                if okL then
                    _campLights[enclave.id] = { { x = lx, y = ly, z = 0, light = light } }
                end
            end
        end
    end
    if enclave.campBuilt then
        return false
    end
    local fireSq = getSquare(cell, cx, cy + 2)
    if fireSq and IsoObject ~= nil and safeIndex(IsoObject, "new") then
        local okNew, obj = pcall(IsoObject.new, fireSq, "camping_01_6")
        if okNew and obj then
            local md = getMd(obj)
            if md then
                md.KL_EnclaveProp = enclave.id
                md.KL_EnclavePropKey = "fallback_fire"
                md.KL_BlocksMovement = false
            end
            callIf(fireSq, "AddTileObject", obj)
        end
    end
    enclave.campBuilt = true
    return true
end

function EW.getCampLightCount(enclaveId)
    local CG = KL.CampGenerator
    if CG and type(CG.getCampLightCount) == "function" then
        local ok, cnt = pcall(CG.getCampLightCount, enclaveId)
        if ok and type(cnt) == "number" then
            return cnt
        end
    end
    local entries = _campLights[enclaveId]
    return type(entries) == "table" and #entries or 0
end

-------------------------------------------------------------------------------
-- Survivor Actor Spawning & Behavior Sync
-------------------------------------------------------------------------------
local function agentSpec(agent, enclave)
    return {
        name = agent.name,
        role = agent.role,
        archetype = enclave.archetype,
        enclaveId = enclave.id,
        agentId = agent.id,
        isHostile = false,
        isFemale = agent.isFemale,
        outfit = agent.outfit,
    }
end

local function pickUnusedSpawnPad(cell, agent, enclave)
    if not enclave or type(enclave.layoutMeta) ~= "table" then
        return nil, nil
    end
    local pads = enclave.layoutMeta.spawnPads
    if type(pads) ~= "table" or #pads == 0 then
        return nil, nil
    end
    local campOut = _loco.isCampOutside(cell, enclave)
    local startIdx = 1
    if type(enclave.memberIds) == "table" then
        for i = 1, #enclave.memberIds do
            if enclave.memberIds[i] == agent.id then
                startIdx = i
                break
            end
        end
    end
    local count = #pads
    for offset = 0, count - 1 do
        local pad = pads[((startIdx + offset - 1) % count) + 1]
        local px = type(pad) == "table" and tonumber(pad.x) or nil
        local py = type(pad) == "table" and tonumber(pad.y) or nil
        if px and py and (not cell or isWalkableSquare(cell, px, py, campOut)) then
            local occupied = false
            for otherId, otherAct in pairs(_actors) do
                if otherId ~= agent.id and isActorValid(otherAct) then
                    local ox, oy = actorXY(otherAct)
                    if ox and KL.Util.dist2D(px, py, ox, oy) < 1.8 then
                        occupied = true
                        break
                    end
                end
            end
            if not occupied then
                return px, py
            end
        end
    end
    return nil, nil
end

function EW.spawnOrBindActor(agent, enclave)
    if not agent or not enclave then
        return nil
    end
    local key = "agent:" .. tostring(agent.id)
    if agent.dead == true then
        local deadCached = _actors[agent.id]
        if deadCached then
            clearActorCombatState(key)
            _actors[agent.id] = nil
        end
        return nil
    end
    local cached = _actors[agent.id]
    if isActorValid(cached) then
        local cmd = getMd(cached)
        if not (isZombieActor(cached) and cmd and cmd.KL_IsLivingModel == true) then
            return cached
        end
        stripKLIdentityTags(cached)
        clearActorCombatState(key)
        _actors[agent.id] = nil
        cached = nil
    end
    if cached then
        local cx, cy = actorXY(cached)
        if isDeadActor(cached) then
            local cmd = getMd(cached)
            if cmd and cmd.KL_IsLivingModel == true and not cmd.KL_IsRaider
                and not cmd.KL_CasualtyReported and not isZombieActor(cached) then
                cmd.KL_CasualtyReported = true
                pcall(reportEnclaveCasualty, enclave.id, agent.id, cx, cy)
            end
            if KL.NPCBrain and type(KL.NPCBrain.onAgentKilled) == "function" then
                pcall(KL.NPCBrain.onAgentKilled, agent.id, "world_death")
            end
            recordDeathCooldown(key, cx, cy)
            clearActorCombatState(key)
            _actors[agent.id] = nil
            return nil
        else
            retireActor(cached)
        end
        clearActorCombatState(key)
        _actors[agent.id] = nil
    end

    local cell = getCellSafe()
    if not cell then
        return nil
    end

    local ax = tonumber(agent.x) or tonumber(enclave.x)
    local ay = tonumber(agent.y) or tonumber(enclave.y)
    if agent.escortPlayerId ~= nil and agent.companionMode == "WAIT"
        and tonumber(agent.companionWaitX) ~= nil and tonumber(agent.companionWaitY) ~= nil then
        ax = tonumber(agent.companionWaitX)
        ay = tonumber(agent.companionWaitY)
    end

    local found, isLegacy = findTaggedInCell(cell, "KL_AgentId", agent.id)
    if found then
        if isLegacy and livingAvailable() then
            local lx, ly = actorXY(found)
            if lx then
                ax, ay = lx, ly
            end
            retireActor(found)
        else
            if isLegacy then
                calmLegacyActor(found, { KL_AgentId = agent.id, KL_EnclaveId = enclave.id, KL_IsSurvivor = true })
            else
                _combat.syncAgentWeaponsFromActor(found, agent)
            end
            _actors[agent.id] = found
            return found
        end
    end

    if ax == nil or ay == nil then
        return nil
    end
    if not agent.escortPlayerId and not agent.isRoamer and enclave.x and enclave.y then
        local campRad = math.max(24, tonumber(enclave.radius) or 26)
        if KL.Util.dist2D(ax, ay, tonumber(enclave.x), tonumber(enclave.y)) <= campRad then
            local padX, padY = pickUnusedSpawnPad(cell, agent, enclave)
            if padX and padY then
                ax, ay = padX, padY
            end
        end
    end
    local actor = trySpawnLiving(key, cell, ax, ay, CFG.SPAWN_SEARCH_RADIUS, agentSpec(agent, enclave))
    if not actor then
        return nil
    end
    _actors[agent.id] = actor
    setResilient(actor, true)
    _combat.syncAgentWeaponsFromActor(actor, agent)
    local md = getMd(actor)
    KL.Log.info("NPC", string.format("Materialized survivor %s [%s] at (%d,%d)",
        tostring(agent.name), tostring(md and md.KL_Outfit or "?"), math.floor(ax), math.floor(ay)))
    return actor
end

function EW.getActor(agentId)
    local actor = _actors[agentId]
    if isActorValid(actor) then
        return actor
    end
    return nil
end

function EW.sayOverhead(agentId, text, r, g, b)
    local actor = EW.getActor(agentId)
    if not actor or type(text) ~= "string" or text == "" then
        return false
    end
    local prev = _combat.lastSay[agentId]
    if prev and prev.text == text and (_tick - (prev.tick or -9999)) < _combat.SAY_DEDUPE_TICKS then
        return false
    end
    if safeIndex(actor, "addLineChatElement") then
        local cr = tonumber(r) or 0.92
        local cg = tonumber(g) or 0.95
        local cb = tonumber(b) or 0.78
        local ok = callIf(actor, "addLineChatElement", text, cr, cg, cb)
        if ok then
            _combat.lastSay[agentId] = { text = text, tick = _tick }
        end
        return ok
    end
    return false
end

local function barkColorFor(eventKind)
    if eventKind == "CONTACT_ZOMBIE" or eventKind == "CONTACT_RAIDER"
        or eventKind == "PLAYER_AIMING_WARN" or eventKind == "MORALE_BREAK" then
        return 1.0, 0.55, 0.35
    elseif eventKind == "PLAYER_SAVED_US" or eventKind == "NIGHT_WATCH"
        or eventKind == "STORM_SHELTER" then
        return 0.82, 0.96, 0.80
    end
    return 0.95, 0.92, 0.65
end

local URGENT_BARK_KINDS = {
    PLAYER_AIMING_WARN = true,
    MORALE_BREAK = true,
    CONTACT_RAIDER = true,
}

function EW.emitTacticalBark(actor, agent, enclave, eventKind, ctx, r, g, b)
    if type(eventKind) ~= "string" or eventKind == "" then
        return nil
    end
    local Dlg = getDialogue()
    if not Dlg or type(Dlg.getTacticalBark) ~= "function" then
        return nil
    end
    local agentId = (type(agent) == "table" and agent.id) or nil
    local barkKey = tostring(agentId or actor or "npc") .. ":" .. eventKind
    local isUrgent = (URGENT_BARK_KINDS[eventKind] == true)
    local ignoreCd = type(ctx) == "table" and ctx.ignoreCooldown == true
    local cdTicks = (type(ctx) == "table" and tonumber(ctx.cooldownTicks)) or CFG.BARK_COOLDOWN_TICKS
    if not ignoreCd then
        local last = _cd.barkCooldown[barkKey]
        if last ~= nil and (_tick - last) < cdTicks then
            return nil
        end
    end
    local barkCtx = ctx
    if isUrgent then
        barkCtx = {}
        if type(ctx) == "table" then
            for k, v in pairs(ctx) do
                barkCtx[k] = v
            end
        end
        barkCtx.urgent = true
    end
    local ok, line = pcall(Dlg.getTacticalBark, eventKind, agent, enclave, barkCtx)
    if not ok or type(line) ~= "string" or line == "" then
        return nil
    end
    _cd.barkCooldown[barkKey] = _tick
    if type(agent) == "table" then
        agent.lastSpeech = line
    end
    local cr, cg, cb = r, g, b
    if not cr or not cg or not cb then
        cr, cg, cb = barkColorFor(eventKind)
    end
    local targetActor = actor or (agentId and EW.getActor(agentId) or nil)
    if targetActor and safeIndex(targetActor, "addLineChatElement") then
        local okSay = callIf(targetActor, "addLineChatElement", line, cr, cg, cb)
        if okSay and agentId ~= nil then
            _combat.lastSay[agentId] = { text = line, tick = _tick }
        end
    end
    return line
end

-------------------------------------------------------------------------------
-- Episodic Player Deeds & Tactical Blackboard Helpers
-------------------------------------------------------------------------------
local function recordEnclaveMemory(enclave, kind, playerId, severity, meta, cooldownTicks)
    local T = getTactics()
    if not enclave or not T or type(T.recordMemoryEvent) ~= "function" then
        return false
    end
    local pid = playerId or "local_player"
    local key = tostring(enclave.id) .. ":" .. tostring(pid) .. ":" .. tostring(kind)
    local ignoreCd = type(meta) == "table" and meta.ignoreCooldown == true
    local cd = tonumber(cooldownTicks) or CFG.DEED_COOLDOWN_TICKS
    if not ignoreCd then
        local last = _cd.deedCooldownTick[key]
        if last ~= nil and (_tick - last) < cd then
            return false
        end
    end
    local payload = type(meta) == "table" and meta or {}
    if payload.gameHour == nil and KL.Util and type(KL.Util.getGameHours) == "function" then
        payload.gameHour = KL.Util.getGameHours()
    end
    local ok = pcall(T.recordMemoryEvent, enclave, kind, pid, severity, payload)
    if ok then
        _cd.deedCooldownTick[key] = _tick
        return true
    end
    return false
end

local function isPlayerEntity(obj)
    if not obj or isZombieActor(obj) then
        return false
    end
    local md = getMd(obj)
    if md and (md.KL_IsSurvivor == true or md.KL_IsLivingModel == true or md.KL_IsRaider == true) then
        return false
    end
    local localPlayer = getLocalPlayerSafe()
    if localPlayer and obj == localPlayer then
        return true
    end
    if type(instanceof) == "function" then
        local ok, res = pcall(instanceof, obj, "IsoPlayer")
        if ok and res == true then
            return true
        end
    end
    return type(obj) == "table" and (safeIndex(obj, "getUsername") ~= nil or safeIndex(obj, "isAiming") ~= nil)
end

function EW.onWorldThreatKilled(victim, attacker, forceIsRaider)
    if not victim then
        return false
    end
    local vx, vy = actorXY(victim)
    if not vx then
        return false
    end
    local vmd = getMd(victim)
    if vmd and vmd.KL_KilledByNPC == true then
        return false
    end
    local isRaider = (forceIsRaider == true) or (vmd ~= nil and vmd.KL_IsRaider == true)
    if not isRaider and vmd and vmd.KL_IsSurvivor == true then
        return false
    end

    local playerObj = nil
    if attacker and isPlayerEntity(attacker) then
        playerObj = attacker
    else
        local lp = getLocalPlayerSafe()
        if lp and not isDeadActor(lp) then
            local px, py = actorXY(lp)
            if px and KL.Util.dist2D(px, py, vx, vy) <= CFG.PLAYER_SAVE_RANGE then
                playerObj = lp
            end
        end
    end
    if not playerObj then
        return false
    end
    if not KL.NPCBrain or type(KL.NPCBrain.getEnclaves) ~= "function" then
        return false
    end

    local pid = KL.Util.getPlayerId(playerObj)
    local enclaves = KL.NPCBrain.getEnclaves()
    local agents = KL.NPCBrain.getAgents and KL.NPCBrain.getAgents() or {}
    local recorded = false

    local encIds = KL.Util.sortedKeys(enclaves)
    for i = 1, #encIds do
        local enc = enclaves[encIds[i]]
        if enc then
            local tier = KL.NPCBrain.getRelationTier(enc, pid)
            if tier ~= "HOSTILE" then
                local encDist = KL.Util.dist2D(tonumber(enc.x) or 0, tonumber(enc.y) or 0, vx, vy)
                local nearMember, nearActor, nearAgent = false, nil, nil
                local bestMemberDist = 22.0
                local members = enc.memberIds or {}
                for m = 1, #members do
                    local a = agents[members[m]]
                    local act = a and EW.getActor(a.id) or nil
                    if a and act then
                        local ax, ay = actorXY(act)
                        if ax then
                            local d = KL.Util.dist2D(ax, ay, vx, vy)
                            if d <= bestMemberDist then
                                bestMemberDist = d
                                nearMember = true
                                nearActor = act
                                nearAgent = a
                            end
                        end
                    end
                end
                if encDist <= 36.0 or nearMember then
                    local kind = isRaider and "killed_raiders" or "saved_from_zombies"
                    local sev = isRaider and 1.2 or 0.85
                    if recordEnclaveMemory(enc, kind, pid, sev, { x = vx, y = vy, isRaider = isRaider }, CFG.DEED_COOLDOWN_TICKS) then
                        recorded = true
                    end
                    if nearActor and nearAgent then
                        EW.emitTacticalBark(nearActor, nearAgent, enc, "PLAYER_SAVED_US", {
                            playerId = pid,
                            isRaider = isRaider,
                        })
                        if KL.CombatAI and type(KL.CombatAI.recordCombatAssist) == "function" then
                            pcall(KL.CombatAI.recordCombatAssist, nearAgent, playerObj, 4)
                        end
                    end
                end
            end
        end
    end
    if KL.CombatAI and type(KL.CombatAI.recordCombatAssist) == "function"
        and KL.NPCBrain and type(KL.NPCBrain.getActiveEscort) == "function" then
        local okE, escort = pcall(KL.NPCBrain.getActiveEscort, playerObj)
        if okE and type(escort) == "table" then
            local eAct = EW.getActor(escort.id)
            local ex, ey = actorXY(eAct)
            if ex and KL.Util.dist2D(ex, ey, vx, vy) <= CFG.PLAYER_SAVE_RANGE then
                pcall(KL.CombatAI.recordCombatAssist, escort, playerObj, 4)
            end
        end
    end
    return recorded
end

function EW.checkPlayerAimingAtEnclave(enclave, playerObj, livingEntries)
    if not enclave or not playerObj or isDeadActor(playerObj) then
        return false
    end
    local pid = KL.Util.getPlayerId(playerObj)
    local tier = KL.NPCBrain and KL.NPCBrain.getRelationTier(enclave, pid) or "NEUTRAL"
    if tier == "HOSTILE" then
        return false
    end
    local okAim, aiming = callIf(playerObj, "isAiming")
    if not (okAim and aiming == true) then
        return false
    end
    local warnKey = tostring(enclave.id) .. ":" .. tostring(pid)
    local lastWarn = _cd.aimWarnTick[warnKey]
    if lastWarn ~= nil and (_tick - lastWarn) < CFG.AIM_WARN_COOLDOWN_TICKS then
        return false
    end

    local px, py = actorXY(playerObj)
    if not px then
        return false
    end
    local ranged = isRangedActor(playerObj)
    local maxRange = ranged and CFG.AIM_WARN_RANGE_RANGED or CFG.AIM_WARN_RANGE_MELEE

    local fx, fy = nil, nil
    if safeIndex(playerObj, "getForwardDirection") then
        local okFwd, vec = callIf(playerObj, "getForwardDirection")
        if okFwd and vec ~= nil then
            if type(vec) == "table" then
                fx = tonumber(vec.x)
                fy = tonumber(vec.y)
            end
            if fx == nil or fy == nil then
                local okVx, vx = callIf(vec, "getX")
                local okVy, vy = callIf(vec, "getY")
                if okVx and okVy and type(vx) == "number" and type(vy) == "number" then
                    fx, fy = vx, vy
                end
            end
            if fx and fy then
                local flen = math.sqrt(fx * fx + fy * fy)
                if flen > 0.001 then
                    fx, fy = fx / flen, fy / flen
                else
                    fx, fy = nil, nil
                end
            end
        end
    end

    local entries = livingEntries
    if type(entries) ~= "table" then
        entries = {}
        local agents = KL.NPCBrain and KL.NPCBrain.getAgents() or {}
        local members = enclave.memberIds or {}
        for i = 1, #members do
            local a = agents[members[i]]
            local act = a and EW.getActor(a.id) or nil
            if a and act then
                entries[#entries + 1] = { agent = a, actor = act }
            end
        end
    end

    local cell = getCellSafe()
    local targetEntry = nil
    local bestDist = maxRange
    for i = 1, #entries do
        local e = entries[i]
        local a = e and e.agent or nil
        local act = e and e.actor or nil
        if a and act and a.escortPlayerId ~= pid and isActorValid(act) then
            local ax, ay = actorXY(act)
            if ax then
                local d = KL.Util.dist2D(px, py, ax, ay)
                if d > 0.1 and d <= bestDist then
                    local aligned = true
                    if fx and fy then
                        local dot = ((ax - px) / d) * fx + ((ay - py) / d) * fy
                        aligned = (dot >= 0.72)
                    end
                    if aligned and EW.hasClearLineOfSight(cell, playerObj, act) then
                        bestDist = d
                        targetEntry = e
                    end
                end
            end
        end
    end

    if not targetEntry then
        return false
    end

    _cd.aimWarnTick[warnKey] = _tick
    local sev = ranged and 1.1 or 0.7
    recordEnclaveMemory(enclave, "aimed_weapon_at_camp", pid, sev, {
        agentId = targetEntry.agent.id,
        dist = KL.Util.round(bestDist, 1),
        ranged = ranged,
    }, CFG.AIM_WARN_COOLDOWN_TICKS)
    callIf(targetEntry.actor, "faceLocation", px, py)
    EW.emitTacticalBark(targetEntry.actor, targetEntry.agent, enclave, "PLAYER_AIMING_WARN", {
        playerId = pid,
        ranged = ranged,
        cooldownTicks = CFG.AIM_WARN_COOLDOWN_TICKS,
    })
    return true
end

function EW.onCampWorldSound(x, y, radius, volume, source)
    local r = tonumber(radius) or 0
    local v = tonumber(volume) or 0
    if r < 70 or v < 35 then
        return false
    end
    if KL.HordeDirector and type(KL.HordeDirector.isSuppressedWorldSound) == "function"
        and KL.HordeDirector.isSuppressedWorldSound(x, y) then
        return false
    end
    if source ~= nil and type(instanceof) == "function" then
        local okW, isWave = pcall(instanceof, source, "IsoWaveSignal")
        if okW and isWave == true then
            return false
        end
    end

    local playerObj = nil
    if source ~= nil then
        if isPlayerEntity(source) then
            playerObj = source
        else
            return false
        end
    else
        local lp = getLocalPlayerSafe()
        if lp then
            local px, py = actorXY(lp)
            if px and KL.Util.dist2D(px, py, x, y) <= 6.0 then
                playerObj = lp
            end
        end
    end
    if not playerObj or not KL.NPCBrain or type(KL.NPCBrain.getEnclaves) ~= "function" then
        return false
    end

    local pid = KL.Util.getPlayerId(playerObj)
    local T = getTactics()
    local enclaves = KL.NPCBrain.getEnclaves()
    local ids = KL.Util.sortedKeys(enclaves)
    local recorded = false
    for i = 1, #ids do
        local enc = enclaves[ids[i]]
        if enc then
            local tier = KL.NPCBrain.getRelationTier(enc, pid)
            if tier ~= "HOSTILE" and KL.Util.dist2D(tonumber(enc.x) or 0, tonumber(enc.y) or 0, x, y) <= 40.0 then
                local board = (T and type(T.getSquadBoard) == "function") and T.getSquadBoard(enc.id) or nil
                local inFight = (board ~= nil and board.posture == "ENGAGED" and (tonumber(board.threatCount) or 0) > 0)
                if not inFight then
                    if recordEnclaveMemory(enc, "fired_near_camp", pid, 0.7, {
                        x = x, y = y, radius = r,
                    }, 300) then
                        recorded = true
                    end
                end
            end
        end
    end
    return recorded
end

function EW.checkLuredHordeToCamp(enclave, playerObj, threatInfo)
    if not enclave or not playerObj or type(threatInfo) ~= "table" then
        return false
    end
    if (tonumber(threatInfo.zombieCount) or 0) < 5 then
        return false
    end
    local pid = KL.Util.getPlayerId(playerObj)
    local tier = KL.NPCBrain and KL.NPCBrain.getRelationTier(enclave, pid) or "NEUTRAL"
    if tier == "HOSTILE" then
        return false
    end
    local px, py = actorXY(playerObj)
    if not px then
        return false
    end
    if KL.Util.dist2D(px, py, tonumber(enclave.x) or 0, tonumber(enclave.y) or 0) > 36.0 then
        return false
    end
    if (tonumber(threatInfo.nearPlayerZombies) or 0) < 3 then
        return false
    end
    return recordEnclaveMemory(enclave, "lured_horde_to_camp", pid, 1.0, {
        threatCount = threatInfo.zombieCount,
        nearPlayerZombies = threatInfo.nearPlayerZombies,
    }, CFG.LURE_COOLDOWN_TICKS)
end

local function onZombieDeadGuarded(zombie)
    if KL.Util and type(KL.Util.isAuthoritative) == "function" then
        local okA, auth = pcall(KL.Util.isAuthoritative)
        if okA and not auth then
            return
        end
    end
    pcall(EW.onWorldThreatKilled, zombie, nil, false)
end

local function onWorldSoundGuarded(x, y, z, radius, volume, source)
    if KL.Util and type(KL.Util.isAuthoritative) == "function" then
        local okA, auth = pcall(KL.Util.isAuthoritative)
        if okA and not auth then
            return
        end
    end
    local _ = z
    pcall(EW.onCampWorldSound, x, y, radius, volume, source)
end

if type(Events) == "table" and Events.OnZombieDead and type(Events.OnZombieDead.Add) == "function"
    and not KL._EnclaveWorldZombieDeadHooked then
    KL._EnclaveWorldZombieDeadHooked = true
    pcall(function() Events.OnZombieDead.Add(onZombieDeadGuarded) end)
end

if type(Events) == "table" and Events.OnWorldSound and type(Events.OnWorldSound.Add) == "function"
    and not KL._EnclaveWorldSoundHooked then
    KL._EnclaveWorldSoundHooked = true
    pcall(function() Events.OnWorldSound.Add(onWorldSoundGuarded) end)
end

-------------------------------------------------------------------------------
-- Combat
-------------------------------------------------------------------------------
-- Scans zombies (and hostile living NPCs/raiders when includeRaiders) near reference points
local function scanThreat(cell, refs, maxRange, exclude, includeRaiders, losOrigin, agentOpt, enclaveOpt)
    local threat = nil
    local bestDist = maxRange
    local refAx, refAy = nil, nil
    local scanned = 0
    local losActor = exclude or losOrigin
    local myFaction = nil
    local hostileToZombies = true
    local F = KL.Factions
    if KL.CombatAI and type(KL.CombatAI.getFaction) == "function" then
        myFaction = KL.CombatAI.getFaction(agentOpt, enclaveOpt)
    elseif F and type(F.getFactionForAgent) == "function" then
        myFaction = F.getFactionForAgent(agentOpt, enclaveOpt)
    end
    if myFaction and F and type(F.isHostile) == "function" then
        local okZH, zHost = pcall(F.isHostile, myFaction, "ZOMBIES")
        if okZH then
            hostileToZombies = (zHost == true)
        end
    end

    local function consider(z, living)
        if scanned >= CFG.DEFENSE_SCAN_LIMIT then
            return true
        end
        scanned = scanned + 1
        if z == exclude or isDeadActor(z) then
            return nil
        end
        local md = getMd(z)
        if living then
            local isHostileLiving = (md and md.KL_IsRaider == true) or false
            if not isHostileLiving and myFaction and F and type(F.isHostile) == "function" then
                local candAgent, candEnc = nil, nil
                if md and md.KL_AgentId ~= nil and KL.NPCBrain and type(KL.NPCBrain.getAgent) == "function" then
                    candAgent = KL.NPCBrain.getAgent(md.KL_AgentId)
                    if candAgent and candAgent.enclaveId and type(KL.NPCBrain.getEnclave) == "function" then
                        candEnc = KL.NPCBrain.getEnclave(candAgent.enclaveId)
                    end
                end
                local candFaction = (KL.CombatAI and type(KL.CombatAI.getFaction) == "function")
                    and KL.CombatAI.getFaction(candAgent, candEnc)
                    or (F.getFactionForAgent and F.getFactionForAgent(candAgent, candEnc))
                if candFaction and candFaction ~= myFaction then
                    local okH, hRes = pcall(F.isHostile, myFaction, candFaction)
                    local isP = false
                    if type(F.isRecentlyProvoked) == "function" then
                        local okP, pRes = pcall(F.isRecentlyProvoked, myFaction, candFaction)
                        isP = (okP and pRes == true)
                    end
                    isHostileLiving = (okH and hRes == true) or isP
                end
            end
            if not isHostileLiving then
                return nil
            end
        else
            if not hostileToZombies then
                return nil
            end
            if md and md.KL_IsSurvivor and not md.KL_IsRaider then
                return nil
            end
        end
        local zx, zy = actorXY(z)
        if not zx then
            return nil
        end
        for i = 1, #refs do
            local r = refs[i]
            local d = KL.Util.dist2D(r[1], r[2], zx, zy)
            if d <= bestDist then
                if losActor and LosUtil ~= nil and not EW.hasClearLineOfSight(cell, losActor, z) then
                    break
                end
                bestDist = d
                threat = { z = z, x = zx, y = zy, living = living and true or false }
                refAx, refAy = r[1], r[2]
            end
        end
        return nil
    end

    if hostileToZombies then
        forEachInList(getCellList(cell, "getZombieList"), function(z) return consider(z, false) end)
    end
    if includeRaiders then
        forEachInList(getCellList(cell, "getSurvivorList"), function(z) return consider(z, true) end)
        for _, list in pairs(_raidActors) do
            if type(list) == "table" then
                for i = 1, #list do
                    local raider = list[i]
                    if raider and isActorValid(raider) then
                        local res = consider(raider, true)
                        if res ~= nil then
                            break
                        end
                    end
                end
            end
        end
    end
    return threat, refAx, refAy
end

local function damageThreat(threat, dmg, attacker, attackerAgent, attackerEnclave)
    local z = threat.z
    if threat.living then
        if KL.CombatAI and type(KL.CombatAI.onNpcDamagedBy) == "function" then
            local vAgent = threat.agent
            local vEnc = threat.enclave
            if vAgent == nil then
                local vmd = getMd(z)
                if vmd and vmd.KL_AgentId ~= nil and KL.NPCBrain and type(KL.NPCBrain.getAgent) == "function" then
                    vAgent = KL.NPCBrain.getAgent(vmd.KL_AgentId)
                    if vAgent and vAgent.enclaveId and type(KL.NPCBrain.getEnclave) == "function" then
                        vEnc = KL.NPCBrain.getEnclave(vAgent.enclaveId)
                    end
                end
            end
            if vAgent ~= nil then
                pcall(KL.CombatAI.onNpcDamagedBy, vAgent, vEnc, attackerAgent, attackerEnclave, dmg, attacker)
            end
        end
        local okB, bd = callIf(z, "getBodyDamage")
        if okB and bd and safeIndex(bd, "ReduceGeneralHealth") then
            callIf(bd, "ReduceGeneralHealth", dmg * 60)
            local deadNow = false
            local okOBH, obh = callIf(bd, "getOverallBodyHealth")
            if okOBH and type(obh) == "number" then
                deadNow = (obh <= 0)
            else
                local okH, hp = callIf(z, "getHealth")
                if okH and type(hp) == "number" and hp <= 0 then
                    deadNow = true
                end
            end
            if deadNow and not isDeadActor(z) then
                local zmd = getMd(z)
                if zmd then
                    zmd.KL_KilledByNPC = true
                end
                local okK = callIf(z, "Kill", attacker)
                if not okK then
                    callIf(z, "Kill", nil)
                end
            end
            return
        end
    end
    local okH, hp = callIf(z, "getHealth")
    if okH and type(hp) == "number" then
        local nextHp = hp - dmg
        callIf(z, "setHealth", math.max(0, nextHp))
        if nextHp <= 0 and not isDeadActor(z) then
            local zmd = getMd(z)
            if zmd then
                zmd.KL_KilledByNPC = true
            end
            local okK = callIf(z, "Kill", attacker)
            if not okK then
                callIf(z, "Kill", nil)
            end
        end
    end
end

local function knockBack(cell, threat, fromX, fromY, pushDist)
    local z = threat.z
    local dx = threat.x - fromX
    local dy = threat.y - fromY
    local d = math.sqrt(dx * dx + dy * dy)
    if d < 0.01 then
        dx, dy, d = 1, 0, 1
    end
    local push = threat.living and (pushDist * 0.4) or pushDist
    local tx = threat.x + (dx / d) * push
    local ty = threat.y + (dy / d) * push
    if isWalkableSquare(cell, tx, ty) and safeIndex(z, "setX") and safeIndex(z, "setY") then
        callIf(z, "setX", tx)
        callIf(z, "setY", ty)
    end
    if not threat.living then
        callIf(z, "setStaggerBack", true)
    end
end

local function strikeThreat(actor, key, cell, threat, fromX, fromY, pushDist, dmg, profile, agent, enclave)
    callIf(actor, "faceLocation", threat.x, threat.y)
    local prof = profile or getActorWeaponProfile(actor)
    local ranged = (prof and prof.ranged ~= nil) and (prof.ranged == true) or isRangedActor(actor)
    local effPush = (prof and tonumber(prof.knockback)) or pushDist or 0.85
    local effDmg = (prof and tonumber(prof.damage)) or dmg or 0.30
    if ranged then
        setAimingState(key, actor, true, threat.x, threat.y, threat.z)
    end
    EW.triggerAttackAnim(actor, threat, ranged, prof, agent)
    knockBack(cell, threat, fromX, fromY, effPush)
    damageThreat(threat, effDmg, actor, agent, enclave)
end

local function defendAgainstNearbyZombies(actor, agent, playerObj, isEscort, enclave)
    if not actor or not agent then
        return false, nil, nil
    end
    local key = "agent:" .. tostring(agent.id)
    if _loco.isPassiveHold(agent) then
        setAimingState(key, actor, false)
        _cd.lastThreatPos[agent.id] = nil
        agent._combatTargetId = nil
        agent._combatTargetKind = nil
        return false, nil, nil
    end
    local cell = getCellSafe()
    local ax, ay = actorXY(actor)
    if not cell or not ax or not safeIndex(cell, "getZombieList") then
        return false, nil, nil
    end

    local isPriority = isEscort or (agent.role == "guard")
    local Combat = KL.CombatAI
    if Combat and type(Combat.stepNpcCombat) == "function" then
        local campOut = enclave and _loco.isCampOutside(cell, enclave) or false
        local coverPos = (enclave and type(enclave.layoutMeta) == "table") and enclave.layoutMeta.coverPositions or nil
        local occupiedPos = nil
        if type(coverPos) == "table" and #coverPos > 0 then
            occupiedPos = {}
            for otherId, otherAct in pairs(_actors) do
                if otherId ~= agent.id and isActorValid(otherAct) then
                    local ox, oy = actorXY(otherAct)
                    if ox then
                        occupiedPos[#occupiedPos + 1] = { x = ox, y = oy }
                    end
                end
            end
        end
        local hooks = {
            moveFn = function(mActor, mKey, tx, ty, run, opts)
                local mOpts = (type(opts) == "table") and opts or { combat = true }
                if mOpts.combat == nil then
                    mOpts.combat = true
                end
                if mOpts.requireOutside == nil then
                    mOpts.requireOutside = campOut
                end
                return moveActorToward(mActor, mKey, tx, ty, run and 0.75 or 0.55, run == true, false, mOpts)
            end,
            stopFn = stopPathing,
            strikeFn = function(aAct, aKey, aCell, aThreat, profile, aAgent, aEnc)
                local sx, sy = actorXY(aAct)
                local pushD = isPriority and 1.15 or 0.75
                local baseD = isPriority and 0.35 or 0.20
                strikeThreat(aAct, aKey, aCell or cell, aThreat, sx or ax, sy or ay, pushD, baseD, profile, aAgent or agent, aEnc or enclave)
            end,
            setAimFn = setAimingState,
            barkFn = EW.emitTacticalBark,
            getActorXY = actorXY,
            isDead = isDeadActor,
            getCell = getCellSafe,
            getTick = _combat.getClockTick,
            walkCheckFn = makeWalkCheck(cell, campOut),
            raidActors = _raidActors,
            actorsByAgentId = _actors,
            coverPositions = coverPos,
            occupiedPositions = occupiedPos,
        }
        local okC, engaged, threat, actionTag = pcall(Combat.stepNpcCombat, actor, agent, enclave, playerObj, isEscort, hooks)
        if okC then
            if threat then
                _cd.lastThreatPos[agent.id] = { x = threat.x, y = threat.y, living = threat.living, tick = _tick }
            else
                _cd.lastThreatPos[agent.id] = nil
            end
            return engaged == true, threat, actionTag
        end
    end

    -- Fallback path when KL_CombatAI is unavailable
    local refs = { { ax, ay } }
    if isEscort and playerObj then
        local px, py = actorXY(playerObj)
        if px then
            refs[#refs + 1] = { px, py }
        end
    end
    local ranged = isRangedActor(actor)
    local maxRange = ranged and (isPriority and CFG.DEFENSE_RANGE_PRIORITY or CFG.DEFENSE_RANGE_DEFAULT) or CFG.HOSTILE_MELEE_RANGE
    local threat = scanThreat(cell, refs, maxRange, actor, true, actor, agent, enclave)
    if not threat then
        setAimingState(key, actor, false)
        _cd.lastThreatPos[agent.id] = nil
        return false, nil, nil
    end
    _cd.lastThreatPos[agent.id] = { x = threat.x, y = threat.y, living = threat.living, tick = _tick }

    local nowHour = KL.Util.getGameHours()
    local lastHour = _cd.lastDefenseHour[agent.id]
    if lastHour ~= nil and nowHour >= lastHour and (nowHour - lastHour) < CFG.DEFENSE_COOLDOWN_HOURS then
        return _cd.aiming[key] == true, threat, "COOLDOWN"
    end

    _cd.lastDefenseHour[agent.id] = nowHour
    local pushDist = isPriority and 1.15 or 0.75
    local dmg = isPriority and 0.35 or 0.20
    strikeThreat(actor, key, cell, threat, ax, ay, pushDist, dmg, nil, agent, enclave)

    if ranged then
        if KL.NPCBrain and type(KL.NPCBrain.consumeAgentAmmo) == "function"
            and (tonumber(agent.magCapacity) or 0) > 0 then
            local _, _, outNow = KL.NPCBrain.consumeAgentAmmo(agent, 1)
            if outNow then
                EW.equipBackupMelee(actor, agent)
            end
        elseif type(agent.needs) == "table" and agent.needs.ammoRatio ~= nil then
            agent.needs.ammoRatio = KL.Util.clamp((tonumber(agent.needs.ammoRatio) or 0.85) - CFG.AMMO_SHOT_COST, 0.0, 1.0)
        end
    end
    if enclave then
        local T = getTactics()
        if T and type(T.reportCampThreat) == "function" then
            pcall(T.reportCampThreat, enclave.id, threat.x, threat.y, 1, threat.living)
        end
        local barkKind = threat.living and "CONTACT_RAIDER" or "CONTACT_ZOMBIE"
        EW.emitTacticalBark(actor, agent, enclave, barkKind, {
            threatX = threat.x,
            threatY = threat.y,
            isRaider = threat.living,
        })
    end
    return true, threat, ranged and "FIRE" or "MELEE"
end

local function damagePlayer(target, amount)
    if not target or isDeadActor(target) then
        return false
    end
    local okB, bd = callIf(target, "getBodyDamage")
    if okB and bd and safeIndex(bd, "ReduceGeneralHealth") then
        local ok = callIf(bd, "ReduceGeneralHealth", amount)
        return ok
    end
    return false
end

-- Living hostile behavior: strict LOS, warning standoff, audible shots & tracers
local function hostileAttack(actor, key, target, approachOpts)
    local tx, ty = actorXY(target)
    local ax, ay = actorXY(actor)
    if not tx or not ax then
        return false
    end
    local d = KL.Util.dist2D(ax, ay, tx, ty)
    if d > 26 then
        _cd.hostileWarnTick[key] = nil
    end
    local ranged = isRangedActor(actor)
    local cell = getCellSafe()
    local clearLOS = EW.hasClearLineOfSight(cell, actor, target)
    local inRange = (ranged and d <= CFG.HOSTILE_RANGED_RANGE) or d <= CFG.HOSTILE_MELEE_RANGE
    if not inRange or not clearLOS then
        setAimingState(key, actor, false)
        local walkCheck = makeWalkCheck(cell)
        local destX, destY = nil, nil
        if type(approachOpts) == "table" and approachOpts.raid
            and KL.Raids and type(KL.Raids.getRaiderApproachPoint) == "function" and d > 4.0 then
            local okA, rx, ry = pcall(
                KL.Raids.getRaiderApproachPoint,
                approachOpts.raid,
                approachOpts.slotIndex or 1,
                approachOpts.totalSlots or 3,
                ax, ay, tx, ty, walkCheck
            )
            if okA and type(rx) == "number" and type(ry) == "number" then
                destX, destY = rx, ry
            end
        elseif d > 4.0 then
            local T = getTactics()
            if T and type(T.computeFlankPoint) == "function" then
                local desired = ranged and 6.0 or 2.4
                local seed = (type(approachOpts) == "table" and approachOpts.slotSeed) or hashSlot(key)
                local okF, fx, fy = pcall(T.computeFlankPoint, ax, ay, tx, ty, seed, desired, walkCheck)
                if okF and type(fx) == "number" and type(fy) == "number" then
                    destX, destY = fx, fy
                end
            end
        end
        if destX and destY then
            moveActorToward(actor, key, destX, destY, 0.65, d > 8, false, { combat = true, fallbackX = tx, fallbackY = ty })
        elseif ranged then
            local ox, oy = formationOffset(key, 3.8)
            moveActorToward(actor, key, tx + ox, ty + oy, 0.55, d > 8, false, { combat = true, fallbackX = tx, fallbackY = ty })
        elseif d > 3.0 then
            local ox, oy = formationOffset(key, 0.6)
            moveActorToward(actor, key, tx + ox, ty + oy, 0.55, d > 8, false, { combat = true, fallbackX = tx, fallbackY = ty })
        else
            moveActorToward(actor, key, tx, ty, 0.55, false, false, { combat = true, fallbackX = tx, fallbackY = ty })
        end
        return false
    end
    stopPathing(key)
    _combat.faceTargetCoords(actor, tx, ty)
    if ranged then
        setAimingState(key, actor, true, tx, ty, target)
    end

    local md = getMd(actor)
    local isRaider = (md and md.KL_IsRaider == true) or false
    local warnTicks = isRaider and CFG.HOSTILE_WARN_RAIDER_TICKS or CFG.HOSTILE_WARN_CAMP_TICKS
    if _cd.hostileWarnTick[key] == nil then
        _cd.hostileWarnTick[key] = _tick
        local shout = isRaider and "There they are - open fire!" or "Back off! You're on our turf!"
        if safeIndex(actor, "addLineChatElement") then
            callIf(actor, "addLineChatElement", shout, 1.0, 0.35, 0.30)
        end
        return true
    end
    if (_tick - _cd.hostileWarnTick[key]) < warnTicks then
        return true
    end

    local last = _cd.lastAttackTick[key]
    local nowClock = _combat.getClockTick()
    local agentOpt = (type(approachOpts) == "table") and approachOpts.agent or nil
    local ammoState = "MELEE"
    local ammoSlot = nil
    if ranged then
        ammoState, ammoSlot = _combat.stepSlotRangedAmmo(key, actor, agentOpt)
        if ammoState == "RELOADING" then
            return true
        end
        if ammoState == "MELEE" then
            ranged = false
            if d > CFG.HOSTILE_MELEE_RANGE then
                moveActorToward(actor, key, tx, ty, 0.65, d > 4, false, { combat = true, fallbackX = tx, fallbackY = ty })
                return false
            end
        end
    end
    local atkCd = (ammoSlot and tonumber(ammoSlot.cooldownTicks)) or CFG.HOSTILE_ATTACK_COOLDOWN_TICKS
    if last ~= nil and (nowClock - last) < atkCd then
        return true
    end
    _cd.lastAttackTick[key] = nowClock
    if ranged then
        _combat.consumeSlotRound(key, actor, agentOpt)
    end
    EW.triggerAttackAnim(actor, target, ranged, nil, agentOpt)
    if ranged then
        local hitChance = KL.Util.clamp(0.45 - d * 0.025, 0.12, 0.42)
        if KL.Util.randFloat(0, 1) <= hitChance then
            damagePlayer(target, 4)
            playActorSound(target, "BulletHitBody", 0)
        end
    else
        damagePlayer(target, 4)
        playActorSound(target, "BulletHitBody", 0)
    end
    return true
end

local function setLegacyPeaceful(actor, peaceful, target)
    if peaceful then
        callIf(actor, "setUseless", true)
        callIf(actor, "setTarget", nil)
        callIf(actor, "setNoTeeth", true)
    else
        callIf(actor, "setUseless", false)
        callIf(actor, "setTarget", target)
        callIf(actor, "setNoTeeth", false)
    end
end

local function getPlayerMovementPace(playerObj, px, py)
    local sprint = false
    local run = false
    if playerObj then
        local okSp, isSp = callIf(playerObj, "isSprinting")
        if okSp and isSp == true then
            sprint = true
            run = true
        end
        if not run then
            local okRn, isRn = callIf(playerObj, "isRunning")
            if okRn and isRn == true then
                run = true
            end
        end
        local pid = KL.Util.getPlayerId(playerObj)
        local prev = _cd.lastPlayerPos[pid]
        if prev and px and py then
            local dt = math.max(1, _tick - (prev.tick or _tick))
            local moved = KL.Util.dist2D(prev.x or px, prev.y or py, px, py)
            local speedPerSync = moved * (CFG.SYNC_TICK_STEP / dt)
            if speedPerSync >= 3.2 then
                sprint = true
                run = true
            elseif speedPerSync >= 1.7 then
                run = true
            end
        end
        if px and py then
            _cd.lastPlayerPos[pid] = { x = px, y = py, tick = _tick }
        end
    end
    if sprint then
        return "SPRINT", true, true, 1.35
    elseif run then
        return "RUN", true, false, 0.95
    end
    return "WALK", false, false, 0.55
end

local function findCampStashPoint(cell, enclave)
    if type(enclave) == "table" and type(enclave.layoutMeta) == "table" then
        local sp = enclave.layoutMeta.stashPoint
        if type(sp) == "table" and tonumber(sp.x) ~= nil and tonumber(sp.y) ~= nil then
            local sx, sy = tonumber(sp.x), tonumber(sp.y)
            if not cell or isWalkableSquare(cell, sx, sy) then
                return sx, sy
            end
        end
    end
    local cx = tonumber(enclave and enclave.x) or 0
    local cy = tonumber(enclave and enclave.y) or 0
    local candidates = {
        { cx - 2, cy - 1 },
        { cx + 2, cy - 1 },
        { cx - 1, cy - 2 },
        { cx, cy },
    }
    for i = 1, #candidates do
        local tx, ty = candidates[i][1], candidates[i][2]
        if isWalkableSquare(cell, tx, ty) then
            return tx, ty
        end
    end
    return cx, cy
end

local function findInjuredEnclaveAlly(enclave, selfAgentId)
    if not enclave or not KL.NPCBrain or type(enclave.memberIds) ~= "table" then
        return nil, nil
    end
    local agents = KL.NPCBrain.getAgents()
    local bestAgent, bestActor = nil, nil
    local worstInjury = CFG.INJURED_ALLY_THRESHOLD
    for i = 1, #enclave.memberIds do
        local mid = enclave.memberIds[i]
        if mid ~= selfAgentId then
            local a = agents[mid]
            local act = a and EW.getActor(mid) or nil
            if a and act and isActorValid(act) then
                local inj = (type(a.needs) == "table" and tonumber(a.needs.injury)) or 0
                local okH, hp = callIf(act, "getHealth")
                if okH and type(hp) == "number" and hp < 0.65 then
                    inj = math.max(inj, 1.0 - hp)
                end
                if inj >= worstInjury then
                    worstInjury = inj
                    bestAgent = a
                    bestActor = act
                end
            end
        end
    end
    return bestAgent, bestActor
end

local function getMemberSlotIndex(enclave, agentId)
    local members = (enclave and enclave.memberIds) or {}
    local total = math.max(1, #members)
    for i = 1, #members do
        if members[i] == agentId then
            return i, total
        end
    end
    return 1, total
end

local function executeTacticalMovement(actor, agent, enclave, key, cell, board, activeThreat, threatInfo, defended, combatAction)
    local ax, ay = actorXY(actor)
    if not ax or not enclave then
        return false
    end
    local T = getTactics()
    local campOut = _loco.isCampOutside(cell, enclave)
    local walkCheck = makeWalkCheck(cell, campOut)
    local ranged = isRangedActor(actor)
    local ecx = tonumber(enclave.x) or ax
    local ecy = tonumber(enclave.y) or ay

    local role = agent.tacticalRole
    if T and type(T.getAgentTacticalRole) == "function" then
        local okR, rVal, bVal = pcall(T.getAgentTacticalRole, agent, enclave)
        if okR then
            if type(rVal) == "string" and rVal ~= "" then
                role = rVal
            end
            if not board and type(bVal) == "table" then
                board = bVal
            end
        end
    end
    if not board and T and type(T.getSquadBoard) == "function" then
        local okB, bVal = pcall(T.getSquadBoard, enclave.id)
        if okB and type(bVal) == "table" then
            board = bVal
        end
    end

    local posture = (board and board.posture) or "CALM"
    local needs = type(agent.needs) == "table" and agent.needs or {}
    local ammoRatio = tonumber(needs.ammoRatio)
    local morale = tonumber(needs.morale) or 0.7
    local injury = tonumber(needs.injury) or 0.0
    local campAmmo = (type(enclave.stockpile) == "table" and tonumber(enclave.stockpile.ammo)) or 0

    -- 1. Low-ammo resupply movement toward camp crate/stash
    local wantsRangedResupply = ranged or (agent.outOfAmmo == true)
        or (type(agent.primaryRangedType) == "string" and agent.primaryRangedType ~= "")
    if wantsRangedResupply and ((ammoRatio ~= nil and ammoRatio <= CFG.LOW_AMMO_THRESHOLD)
        or agent.outOfAmmo == true or agent.tacticalIntent == "RESUPPLY")
        and campAmmo > 0 then
        local sx, sy = findCampStashPoint(cell, enclave)
        sx, sy = EW.resolveWalkableTarget(cell, sx, sy, ecx, ecy, 6, campOut)
        sx, sy = _loco.applySquadSpacing(cell, sx, sy, key, actor, campOut)
        local distStash = KL.Util.dist2D(ax, ay, sx, sy)
        agent.tacticalIntent = "RESUPPLY"
        agent.tacticalTargetX = KL.Util.round(sx, 1)
        agent.tacticalTargetY = KL.Util.round(sy, 1)
        if distStash <= 2.2 then
            local cap = math.floor(tonumber(agent.magCapacity) or 0)
            if cap > 0 and KL.NPCBrain and type(KL.NPCBrain.resupplyAgentAmmo) == "function" then
                local draw = math.min(cap, campAmmo)
                local added = KL.NPCBrain.resupplyAgentAmmo(agent, draw)
                if type(enclave.stockpile) == "table" then
                    enclave.stockpile.ammo = math.max(0, campAmmo - (added > 0 and added or draw))
                end
                EW.reEquipPrimaryRanged(actor, agent)
            else
                if type(agent.needs) == "table" then
                    agent.needs.ammoRatio = 0.90
                end
                if type(enclave.stockpile) == "table" then
                    enclave.stockpile.ammo = math.max(0, campAmmo - 2)
                end
            end
            agent.tacticalIntent = nil
            stopPathing(key)
        else
            setAimingState(key, actor, false)
            moveActorToward(actor, key, sx, sy, 0.60, true, false, {
                requireOutside = campOut, fallbackX = ecx, fallbackY = ecy,
            })
            EW.emitTacticalBark(actor, agent, enclave, "RESUPPLYING", { ammoRatio = ammoRatio })
        end
        return true
    end

    -- 2. Morale break / retreat to camp rally point (or kite away if threat is at camp)
    if posture == "RETREATING" or agent.state == "FLEE" or agent.tacticalIntent == "RETREAT"
        or morale <= CFG.MORALE_RETREAT_THRESHOLD or injury >= 0.75 then
        local rallyX = ecx
        local rallyY = ecy
        if activeThreat and KL.Util.dist2D(activeThreat.x, activeThreat.y, rallyX, rallyY) <= 6.0
            and T and type(T.computeKitePoint) == "function" then
            local okK, kx, ky = pcall(T.computeKitePoint, ax, ay, activeThreat.x, activeThreat.y, 9.0, walkCheck)
            if okK and type(kx) == "number" and type(ky) == "number" then
                rallyX, rallyY = kx, ky
            end
        end
        rallyX, rallyY = EW.resolveWalkableTarget(cell, rallyX, rallyY, ecx, ecy, 6, campOut)
        rallyX, rallyY = _loco.applySquadSpacing(cell, rallyX, rallyY, key, actor, campOut)
        agent.tacticalIntent = "RETREAT"
        agent.tacticalTargetX = KL.Util.round(rallyX, 1)
        agent.tacticalTargetY = KL.Util.round(rallyY, 1)
        if KL.Util.dist2D(ax, ay, rallyX, rallyY) > 1.5 then
            setAimingState(key, actor, false)
            moveActorToward(actor, key, rallyX, rallyY, 0.75, true, false, {
                combat = true, urgent = true, requireOutside = campOut, fallbackX = ecx, fallbackY = ecy,
            })
        else
            stopPathing(key)
        end
        EW.emitTacticalBark(actor, agent, enclave, "MORALE_BREAK", { morale = morale, posture = posture })
        return true
    end

    -- 3. Ranged kiting when a threat closes inside preferred standoff distance
    local kiteThreat = activeThreat
    if not kiteThreat and type(threatInfo) == "table" and threatInfo.nearest then
        local nd = KL.Util.dist2D(ax, ay, threatInfo.nearest.x, threatInfo.nearest.y)
        if nd < CFG.RANGED_KITE_TRIGGER_DIST then
            kiteThreat = threatInfo.nearest
        end
    end
    if ranged and kiteThreat and T and type(T.computeKitePoint) == "function" then
        local td = KL.Util.dist2D(ax, ay, kiteThreat.x, kiteThreat.y)
        if td < CFG.RANGED_KITE_TRIGGER_DIST then
            local okK, kx, ky = pcall(T.computeKitePoint, ax, ay, kiteThreat.x, kiteThreat.y, CFG.RANGED_KITE_DESIRED_DIST, walkCheck)
            if okK and type(kx) == "number" and type(ky) == "number" and KL.Util.dist2D(ax, ay, kx, ky) > 0.8 then
                kx, ky = EW.resolveWalkableTarget(cell, kx, ky, ax, ay, 6, campOut)
                kx, ky = _loco.applySquadSpacing(cell, kx, ky, key, actor, campOut)
                agent.tacticalIntent = "KITE"
                agent.tacticalTargetX = KL.Util.round(kx, 1)
                agent.tacticalTargetY = KL.Util.round(ky, 1)
                setAimingState(key, actor, false)
                moveActorToward(actor, key, kx, ky, 0.70, true, false, {
                    combat = true, urgent = true, requireOutside = campOut, fallbackX = ax, fallbackY = ay,
                })
                EW.emitTacticalBark(actor, agent, enclave, "KITING_BACK", { threatDist = td })
                return true
            end
        end
    end

    -- 4. Buddy-cover / regroup toward injured ally (MEDIC_SUPPORT)
    if role == "MEDIC_SUPPORT" or agent.tacticalIntent == "COVER_ALLY" then
        local allyAgent, allyActor = findInjuredEnclaveAlly(enclave, agent.id)
        if allyAgent and allyActor then
            local alx, aly = actorXY(allyActor)
            if alx then
                local rx, ry = EW.resolveWalkableTarget(cell, alx, aly, ecx, ecy, 6, campOut)
                rx, ry = _loco.applySquadSpacing(cell, rx, ry, key, actor, campOut)
                local distAlly = KL.Util.dist2D(ax, ay, alx, aly)
                agent.tacticalIntent = "COVER_ALLY"
                agent.tacticalTargetX = KL.Util.round(rx, 1)
                agent.tacticalTargetY = KL.Util.round(ry, 1)
                if distAlly > 2.4 then
                    setAimingState(key, actor, false)
                    moveActorToward(actor, key, rx, ry, 0.65, true, false, {
                        combat = true, requireOutside = campOut, fallbackX = ecx, fallbackY = ecy,
                    })
                    EW.emitTacticalBark(actor, agent, enclave, "COVERING_ALLY", { allyId = allyAgent.id })
                else
                    stopPathing(key)
                    if type(allyAgent.needs) == "table" then
                        allyAgent.needs.injury = math.max(0, (tonumber(allyAgent.needs.injury) or 0) - 0.08)
                        allyAgent.needs.morale = math.min(1, (tonumber(allyAgent.needs.morale) or 0.7) + 0.05)
                    end
                    regenFriendly(allyActor)
                    EW.emitTacticalBark(actor, agent, enclave, "SQUAD_REGROUP", { allyId = allyAgent.id })
                end
                return true
            end
        end
    end

    -- Let active CombatAI pursuit/reposition/melee finish without overriding it
    if combatAction == "PURSUE" or combatAction == "MELEE" or combatAction == "REPOSITION" then
        return true
    end

    -- 5. Off-axis flanking for FLANKER role against active threat / focus target
    if (role == "FLANKER" or agent.tacticalIntent == "FLANK") and T and type(T.computeFlankPoint) == "function" then
        local ftx, fty = nil, nil
        if activeThreat then
            ftx, fty = activeThreat.x, activeThreat.y
        elseif board and (posture == "ENGAGED" or posture == "ALERT")
            and tonumber(board.focusTargetX) and tonumber(board.focusTargetY) then
            ftx, fty = tonumber(board.focusTargetX), tonumber(board.focusTargetY)
        elseif type(threatInfo) == "table" and threatInfo.nearest then
            ftx, fty = threatInfo.nearest.x, threatInfo.nearest.y
        end
        if ftx and fty and KL.Util.dist2D(ax, ay, ftx, fty) <= 24.0 then
            local desired = ranged and 6.5 or 2.5
            local okF, fx, fy = pcall(T.computeFlankPoint, ax, ay, ftx, fty, hashSlot(agent.id), desired, walkCheck)
            if okF and type(fx) == "number" and type(fy) == "number" and KL.Util.dist2D(ax, ay, fx, fy) > 1.4 then
                fx, fy = EW.resolveWalkableTarget(cell, fx, fy, ecx, ecy, 6, campOut)
                fx, fy = _loco.applySquadSpacing(cell, fx, fy, key, actor, campOut)
                agent.tacticalIntent = "FLANK"
                agent.tacticalTargetX = KL.Util.round(fx, 1)
                agent.tacticalTargetY = KL.Util.round(fy, 1)
                setAimingState(key, actor, false)
                moveActorToward(actor, key, fx, fy, 0.70, true, false, {
                    combat = true, requireOutside = campOut, fallbackX = ecx, fallbackY = ecy,
                })
                EW.emitTacticalBark(actor, agent, enclave, "FLANKING", { targetX = ftx, targetY = fty })
                return true
            end
        end
    end

    -- 5b. Procedural camp cover selection for ranged/holding defenders under threat
    if (ranged or role == "SUPPRESSOR" or role == "POINT" or role == "LOOKOUT" or agent.role == "guard")
        and T and type(T.selectBestCoverPosition) == "function"
        and type(enclave.layoutMeta) == "table"
        and type(enclave.layoutMeta.coverPositions) == "table"
        and #enclave.layoutMeta.coverPositions > 0 then
        local covTx, covTy = nil, nil
        if activeThreat then
            covTx, covTy = activeThreat.x, activeThreat.y
        elseif board and (posture == "ENGAGED" or posture == "ALERT")
            and tonumber(board.focusTargetX) and tonumber(board.focusTargetY) then
            covTx, covTy = tonumber(board.focusTargetX), tonumber(board.focusTargetY)
        elseif type(threatInfo) == "table" and threatInfo.nearest then
            covTx, covTy = threatInfo.nearest.x, threatInfo.nearest.y
        end
        if covTx and covTy then
            local occupied = {}
            for otherId, otherAct in pairs(_actors) do
                if otherId ~= agent.id and isActorValid(otherAct) then
                    local ox, oy = actorXY(otherAct)
                    if ox then
                        occupied[#occupied + 1] = { x = ox, y = oy }
                    end
                end
            end
            local okCov, bestCov = pcall(T.selectBestCoverPosition, ax, ay, covTx, covTy, enclave.layoutMeta.coverPositions, occupied)
            if okCov and type(bestCov) == "table" and tonumber(bestCov.x) and tonumber(bestCov.y) then
                local rcx, rcy, okW = EW.resolveWalkableTarget(cell, bestCov.x, bestCov.y, ecx, ecy, 3, campOut)
                if okW then
                    agent.tacticalIntent = "COVER_HOLD"
                    agent.tacticalTargetX = KL.Util.round(rcx, 1)
                    agent.tacticalTargetY = KL.Util.round(rcy, 1)
                    if KL.Util.dist2D(ax, ay, rcx, rcy) > 1.2 then
                        setAimingState(key, actor, false)
                        moveActorToward(actor, key, rcx, rcy, 0.65, posture == "ENGAGED", false, {
                            combat = true, requireOutside = campOut, fallbackX = ecx, fallbackY = ecy,
                        })
                    else
                        stopPathing(key)
                        callIf(actor, "faceLocation", covTx, covTy)
                    end
                    return true
                end
            end
        end
    end

    -- 6. Perimeter arc defense facing threat angle or night/storm watch
    if not defended and T and type(T.computePerimeterArcPoint) == "function" then
        local isAlert = (posture == "ALERT" or posture == "ENGAGED")
        local isNightWatch = (board and (board.isNight == true or board.isStorm == true))
            and (role == "LOOKOUT" or agent.role == "guard")
        if isAlert or isNightWatch then
            local slotIdx, totalSlots = getMemberSlotIndex(enclave, agent.id)
            local threatAngle = 0
            if board and tonumber(board.threatCentroidX) and tonumber(board.threatCentroidY) then
                local dy = tonumber(board.threatCentroidY) - ecy
                local dx = tonumber(board.threatCentroidX) - ecx
                threatAngle = (KL.Util and type(KL.Util.atan2) == "function")
                    and KL.Util.atan2(dy, dx)
                    or (type(math.atan2) == "function" and math.atan2(dy, dx) or 0)
            elseif type(threatInfo) == "table" and threatInfo.centroidX and threatInfo.centroidY then
                local dy = threatInfo.centroidY - ecy
                local dx = threatInfo.centroidX - ecx
                threatAngle = (KL.Util and type(KL.Util.atan2) == "function")
                    and KL.Util.atan2(dy, dx)
                    or (type(math.atan2) == "function" and math.atan2(dy, dx) or 0)
            end
            local baseRad = tonumber(enclave.radius) or 26
            local arcRadius = (board and board.isStorm) and math.min(6.0, baseRad * 0.25) or math.min(8.5, baseRad * 0.35)
            local okP, pxArc, pyArc = pcall(T.computePerimeterArcPoint, ecx, ecy, slotIdx, totalSlots, arcRadius, threatAngle)
            if okP and type(pxArc) == "number" and type(pyArc) == "number" then
                local rpx, rpy, okArc = EW.resolveWalkableTarget(cell, pxArc, pyArc, ecx, ecy, 6, campOut)
                if okArc then
                    rpx, rpy = _loco.applySquadSpacing(cell, rpx, rpy, key, actor, campOut)
                    agent.tacticalIntent = (board and board.isStorm) and "STORM_WATCH"
                        or ((board and board.isNight) and "NIGHT_WATCH" or "PERIMETER")
                    agent.tacticalTargetX = KL.Util.round(rpx, 1)
                    agent.tacticalTargetY = KL.Util.round(rpy, 1)
                    if KL.Util.dist2D(ax, ay, rpx, rpy) > 1.4 then
                        moveActorToward(actor, key, rpx, rpy, 0.50, posture == "ENGAGED", false, {
                            requireOutside = campOut, fallbackX = ecx, fallbackY = ecy,
                        })
                    else
                        stopPathing(key)
                        if board and tonumber(board.threatCentroidX) and tonumber(board.threatCentroidY) then
                            callIf(actor, "faceLocation", tonumber(board.threatCentroidX), tonumber(board.threatCentroidY))
                        end
                    end
                    return true
                end
            end
        end
    end

    return false
end

function EW.stepAimlessWander(actor, agent, enclave, key, cell, isRoamer)
    if not actor or not agent or not key then
        return false
    end
    local ax, ay = actorXY(actor)
    if not ax or not ay then
        return false
    end
    if type(_cd.wander) ~= "table" then
        _cd.wander = {}
    end
    local w = _cd.wander[key]
    if type(w) ~= "table" then
        w = {
            phase = "WALK",
            tx = nil,
            ty = nil,
            heading = tonumber(agent.roamHeading) or KL.Util.randFloat(0, math.pi * 2),
            walkStartTick = _tick,
            dwellUntilTick = 0,
            lastLookTick = 0,
            lastBarkTick = -CFG.WANDER_BARK_COOLDOWN_TICKS,
        }
        _cd.wander[key] = w
    end

    if w.phase == "DWELL" then
        if _tick >= (w.dwellUntilTick or 0) then
            w.phase = "WALK"
            w.tx = nil
            w.ty = nil
        else
            stopPathing(key)
            if (_tick - (w.lastLookTick or 0)) >= CFG.WANDER_LOOK_INTERVAL_TICKS then
                w.lastLookTick = _tick
                local lookAng = KL.Util.randFloat(0, math.pi * 2)
                callIf(actor, "faceLocation", ax + math.cos(lookAng) * 6.0, ay + math.sin(lookAng) * 6.0)
            end
            if (_tick - (w.lastBarkTick or -CFG.WANDER_BARK_COOLDOWN_TICKS)) >= CFG.WANDER_BARK_COOLDOWN_TICKS then
                if KL.Util.randFloat(0, 1) <= 0.25 then
                    w.lastBarkTick = _tick
                    EW.emitTacticalBark(actor, agent, enclave, "ROAM_AMBIENT", {
                        isRoamer = isRoamer == true,
                        cooldownTicks = CFG.WANDER_BARK_COOLDOWN_TICKS,
                    })
                end
            end
            agent.tacticalIntent = isRoamer and "AIMLESS_ROAM" or "CAMP_WANDER"
            agent.tacticalReason = isRoamer and "pausing to survey area" or "taking a breather"
            return true
        end
    end

    -- WALK phase: pick a fresh random outdoor waypoint when needed
    local needTarget = (w.tx == nil or w.ty == nil)
    if not needTarget then
        local distToTarget = KL.Util.dist2D(ax, ay, w.tx, w.ty)
        local timedOut = ((_tick - (w.walkStartTick or _tick)) >= CFG.WANDER_MAX_WALK_TICKS)
        local bo = _cd.pathBackoff[key]
        local backedOff = (bo ~= nil and _tick < (bo.untilTick or 0))
        if distToTarget <= 1.35 or timedOut or backedOff then
            stopPathing(key)
            w.phase = "DWELL"
            w.tx = nil
            w.ty = nil
            w.dwellUntilTick = _tick + KL.Util.randInt(CFG.WANDER_DWELL_MIN_TICKS, CFG.WANDER_DWELL_MAX_TICKS)
            w.lastLookTick = _tick
            agent.tacticalIntent = isRoamer and "AIMLESS_ROAM" or "CAMP_WANDER"
            agent.tacticalReason = isRoamer and "pausing to survey area" or "taking a breather"
            return true
        end
    end

    if needTarget then
        local destX, destY
        if isRoamer then
            if KL.Util.randFloat(0, 1) <= 0.20 then
                w.heading = KL.Util.randFloat(0, math.pi * 2)
            else
                w.heading = (w.heading or KL.Util.randFloat(0, math.pi * 2)) + KL.Util.randFloat(-1.25, 1.25)
            end
            agent.roamHeading = w.heading
            local step = KL.Util.randFloat(8.0, 20.0)
            local rawX = ax + math.cos(w.heading) * step
            local rawY = ay + math.sin(w.heading) * step
            destX, destY = EW.resolveWalkableTarget(cell, rawX, rawY, ax, ay, 8, true)
            destX, destY = _loco.applySquadSpacing(cell, destX, destY, key, actor, true)
            agent.roamAnchorX = KL.Util.round(destX, 1)
            agent.roamAnchorY = KL.Util.round(destY, 1)
        else
            local campOut = enclave and _loco.isCampOutside(cell, enclave) or false
            local ecx = tonumber(enclave and enclave.x) or ax
            local ecy = tonumber(enclave and enclave.y) or ay
            local maxR = math.min(12.0, ((enclave and tonumber(enclave.radius)) or 24) * 0.5)
            local ang = KL.Util.randFloat(0, math.pi * 2)
            local r = KL.Util.randFloat(3.5, math.max(4.0, maxR))
            local rawX = ecx + math.cos(ang) * r
            local rawY = ecy + math.sin(ang) * r
            destX, destY = EW.resolveWalkableTarget(cell, rawX, rawY, ecx, ecy, 6, campOut)
            destX, destY = _loco.applySquadSpacing(cell, destX, destY, key, actor, campOut)
        end
        w.tx = destX
        w.ty = destY
        w.walkStartTick = _tick
    end

    local requireOut = isRoamer and true or (enclave and _loco.isCampOutside(cell, enclave) or false)
    local fbX = isRoamer and ax or (tonumber(enclave and enclave.x) or ax)
    local fbY = isRoamer and ay or (tonumber(enclave and enclave.y) or ay)
    agent.targetX = KL.Util.round(w.tx, 1)
    agent.targetY = KL.Util.round(w.ty, 1)
    agent.tacticalIntent = isRoamer and "AIMLESS_ROAM" or "CAMP_WANDER"
    agent.tacticalReason = isRoamer and "wandering the region" or "drifting around camp"
    moveActorToward(actor, key, w.tx, w.ty, 0.45, false, false, {
        requireOutside = requireOut,
        fallbackX = fbX,
        fallbackY = fbY,
    })
    return true
end

function EW.getWanderState(agentId)
    if type(_cd.wander) ~= "table" then
        return nil
    end
    local w = _cd.wander["agent:" .. tostring(agentId)]
    if not w then
        return nil
    end
    return {
        phase = w.phase,
        tx = w.tx,
        ty = w.ty,
        heading = w.heading,
        walkStartTick = w.walkStartTick,
        dwellUntilTick = w.dwellUntilTick,
    }
end

function EW.updateActorBehavior(agent, enclave, playerObj, boardOpt, threatInfoOpt)
    if type(agent) ~= "table" then
        return false
    end
    local key = "agent:" .. tostring(agent.id)
    if agent.dead == true then
        clearActorCombatState(key)
        _actors[agent.id] = nil
        return false
    end
    local rawActor = _actors[agent.id]
    if rawActor ~= nil and isDeadActor(rawActor) then
        if KL.NPCBrain and type(KL.NPCBrain.onAgentKilled) == "function" then
            pcall(KL.NPCBrain.onAgentKilled, agent.id, "world_death")
        end
        clearActorCombatState(key)
        _actors[agent.id] = nil
        return false
    end
    local actor = EW.getActor(agent.id)
    if not actor then
        return false
    end
    local living = isLivingModel(actor)
    local cell = getCellSafe()

    local playerId = KL.Util.getPlayerId(playerObj)
    local isEscort = (agent.escortPlayerId ~= nil and agent.escortPlayerId == playerId)
    local tier = KL.NPCBrain and KL.NPCBrain.getRelationTier(enclave, playerId) or "NEUTRAL"
    local pDist = math.huge
    local px, py = nil, nil
    if playerObj then
        local rx, ry = actorXY(playerObj)
        local ax, ay = actorXY(actor)
        if rx and ax then
            px, py = rx, ry
            pDist = KL.Util.dist2D(ax, ay, rx, ry)
        end
    end

    -- Escorts never turn hostile toward their player
    local factionHostileToPlayer = false
    if not isEscort and tier ~= "ALLIED" and tier ~= "FRIENDLY"
        and KL.Factions and type(KL.Factions.isHostile) == "function" then
        local npcFac = (KL.CombatAI and type(KL.CombatAI.getFaction) == "function")
            and KL.CombatAI.getFaction(agent, enclave)
            or (KL.Factions.getFactionForAgent and KL.Factions.getFactionForAgent(agent, enclave))
        if npcFac then
            local okFH, fHost = pcall(KL.Factions.isHostile, "PLAYER", npcFac)
            factionHostileToPlayer = (okFH and fHost == true)
        end
    end
    local hostileEngage = (not isEscort) and (tier == "HOSTILE" or factionHostileToPlayer) and (
        agent.state == "COMBAT" or agent.state == "AMBUSH" or pDist <= 22
    )

    if hostileEngage and playerObj then
        if living then
            setResilient(actor, false)
            hostileAttack(actor, key, playerObj, { slotSeed = hashSlot(agent.id), agent = agent })
        else
            setLegacyPeaceful(actor, false, playerObj)
        end
    else
        if living then
            setResilient(actor, true)
        else
            setLegacyPeaceful(actor, true, nil)
        end

        local passiveHold = _loco.isPassiveHold(agent)
        local defended, activeThreat, combatAction = false, nil, nil
        if not passiveHold then
            defended, activeThreat, combatAction = defendAgainstNearbyZombies(actor, agent, playerObj, isEscort, enclave)
        else
            setAimingState(key, actor, false)
            _cd.lastThreatPos[agent.id] = nil
            agent._combatTargetId = nil
            agent._combatTargetKind = nil
        end
        if not defended and living and agent.state ~= "COMBAT"
            and _cd.lastThreatPos[agent.id] == nil
            and (tonumber(agent.needs and agent.needs.injury) or 0) < 0.75 then
            regenFriendly(actor)
        end

        if isEscort and agent.companionMode == "WAIT" then
            local ax, ay = actorXY(actor)
            local wx = tonumber(agent.companionWaitX) or ax or tonumber(agent.x)
            local wy = tonumber(agent.companionWaitY) or ay or tonumber(agent.y)
            if wx and wy then
                agent.companionWaitX = wx
                agent.companionWaitY = wy
                agent.targetX = KL.Util.round(wx, 1)
                agent.targetY = KL.Util.round(wy, 1)
                agent.tacticalIntent = "ESCORT_WAIT"
                local waitDist = (ax and ay) and KL.Util.dist2D(ax, ay, wx, wy) or 0
                if waitDist > CFG.ESCORT_WAIT_DRIFT then
                    local waitOut = _loco.isPosOutsideIfKnown(cell, wx, wy)
                    local rx, ry = EW.resolveWalkableTarget(cell, wx, wy, wx, wy, 4, waitOut)
                    moveActorToward(actor, key, rx, ry, 0.45, false, false, {
                        requireOutside = waitOut, fallbackX = wx, fallbackY = wy,
                    })
                else
                    stopPathing(key)
                    _loco.sanitizeIdleActor(actor)
                    keepActorVisibleAndGrounded(actor)
                    if not defended and px and py and pDist <= 10.0 then
                        callIf(actor, "faceLocation", px, py)
                    end
                end
            end
        elseif isEscort and px and py then
            local pace, wantRun, wantSprint, paceStep = getPlayerMovementPace(playerObj, px, py)
            local playerOut = _loco.isPosOutsideIfKnown(cell, px, py)
            if pDist > CFG.ESCORT_TELEPORT_DIST and living then
                local SV = getSV()
                if SV and cell then
                    local sq, sx, sy = SV.findSafeSpawnSquare(cell, px, py, 6, playerOut)
                    if sq then
                        stopPathing(key)
                        syncActorSquare(actor, sx + 0.5, sy + 0.5, true)
                        keepActorVisibleAndGrounded(actor)
                        EW.emitTacticalBark(actor, agent, enclave, "ESCORT_COPY", {
                            pace = pace,
                            cooldownTicks = CFG.ESCORT_BARK_COOLDOWN_TICKS,
                        })
                    end
                end
            else
                -- Intercept threats closing between player and zombies/hostiles (never when PASSIVE)
                local intercepted = false
                if not passiveHold then
                    local interceptThreat = activeThreat
                    if not interceptThreat and cell and safeIndex(cell, "getZombieList") then
                        interceptThreat = scanThreat(cell, { { px, py } }, 10.0, actor, true, actor, agent, enclave)
                    end
                    if interceptThreat and KL.Util.dist2D(px, py, interceptThreat.x, interceptThreat.y) <= 10.0 then
                        local ax, ay = actorXY(actor)
                        local ranged = isRangedActor(actor)
                        local T = getTactics()
                        if ranged and ax and KL.Util.dist2D(ax, ay, interceptThreat.x, interceptThreat.y) < CFG.RANGED_KITE_TRIGGER_DIST
                            and T and type(T.computeKitePoint) == "function" then
                            local okK, kx, ky = pcall(T.computeKitePoint, ax, ay, interceptThreat.x, interceptThreat.y, CFG.RANGED_KITE_DESIRED_DIST, makeWalkCheck(cell, playerOut))
                            if okK and type(kx) == "number" and type(ky) == "number" then
                                kx, ky = EW.resolveWalkableTarget(cell, kx, ky, ax, ay, 6, playerOut)
                                moveActorToward(actor, key, kx, ky, 0.85, true, false, {
                                    combat = true, urgent = true, requireOutside = playerOut, fallbackX = ax, fallbackY = ay,
                                })
                                agent.tacticalIntent = "KITE"
                                EW.emitTacticalBark(actor, agent, enclave, "KITING_BACK", { escort = true })
                                intercepted = true
                            end
                        elseif not ranged and ax then
                            local dx = interceptThreat.x - px
                            local dy = interceptThreat.y - py
                            local td = math.sqrt(dx * dx + dy * dy)
                            if td > 0.2 then
                                local offset = math.min(2.5, td * 0.55)
                                local ix = px + (dx / td) * offset
                                local iy = py + (dy / td) * offset
                                local rix, riy, okI = EW.resolveWalkableTarget(cell, ix, iy, px, py, 4, playerOut)
                                if okI and KL.Util.dist2D(ax, ay, rix, riy) > 1.0 then
                                    moveActorToward(actor, key, rix, riy, 0.95, true, wantSprint, {
                                        combat = true, urgent = true, requireOutside = playerOut, fallbackX = px, fallbackY = py,
                                    })
                                    agent.tacticalIntent = "ESCORT_INTERCEPT"
                                    agent.tacticalTargetX = KL.Util.round(rix, 1)
                                    agent.tacticalTargetY = KL.Util.round(riy, 1)
                                    EW.emitTacticalBark(actor, agent, enclave, "ESCORT_COPY", {
                                        intercept = true,
                                        cooldownTicks = CFG.ESCORT_BARK_COOLDOWN_TICKS,
                                    })
                                    intercepted = true
                                end
                            end
                        end
                    end
                end

                if not intercepted then
                    if pDist > CFG.ESCORT_FOLLOW_DIST then
                        local destX, destY = _loco.computeCompanionFollowPoint(cell, actor, playerObj, key, px, py, playerOut)
                        local followRun = wantRun or (pDist > 9.0)
                        local followSprint = wantSprint or (pDist > 16.0)
                        local maxStep = followSprint and 1.35 or (followRun and math.max(0.95, paceStep) or paceStep)
                        local wasIdle = (_pathing[key] == nil)
                        moveActorToward(actor, key, destX, destY, math.min(maxStep, math.max(0.45, pDist - 1.8)), followRun, followSprint, {
                            requireOutside = playerOut, fallbackX = px, fallbackY = py,
                        })
                        agent.targetX = KL.Util.round(px, 1)
                        agent.targetY = KL.Util.round(py, 1)
                        agent.tacticalIntent = "ESCORT_FOLLOW"
                        if wasIdle and (_cd.escortBarkTick[agent.id] == nil or (_tick - _cd.escortBarkTick[agent.id]) >= CFG.ESCORT_BARK_COOLDOWN_TICKS) then
                            _cd.escortBarkTick[agent.id] = _tick
                            EW.emitTacticalBark(actor, agent, enclave, "ESCORT_COPY", {
                                pace = pace,
                                cooldownTicks = CFG.ESCORT_BARK_COOLDOWN_TICKS,
                            })
                        end
                    elseif pDist < 1.15 and not defended then
                        local destX, destY = _loco.computeCompanionFollowPoint(cell, actor, playerObj, key, px, py, playerOut)
                        if destX and destY and KL.Util.dist2D(px, py, destX, destY) >= (CFG.ESCORT_FOLLOW_MIN - 0.2) then
                            moveActorToward(actor, key, destX, destY, 0.45, false, false, {
                                requireOutside = playerOut, fallbackX = px, fallbackY = py,
                            })
                            agent.tacticalIntent = "ESCORT_FOLLOW"
                        else
                            stopPathing(key)
                            _loco.sanitizeIdleActor(actor)
                        end
                    else
                        stopPathing(key)
                        _loco.sanitizeIdleActor(actor)
                        if not defended then
                            callIf(actor, "faceLocation", px, py)
                        end
                    end
                end
            end
        else
            local isRoamer = (agent.isRoamer == true)
            local movedTactically = false
            if living and not isRoamer then
                movedTactically = executeTacticalMovement(actor, agent, enclave, key, cell, boardOpt, activeThreat, threatInfoOpt, defended, combatAction)
            elseif living and isRoamer and activeThreat then
                local ax, ay = actorXY(actor)
                local T = getTactics()
                if isRangedActor(actor) and ax and KL.Util.dist2D(ax, ay, activeThreat.x, activeThreat.y) < CFG.RANGED_KITE_TRIGGER_DIST
                    and T and type(T.computeKitePoint) == "function" then
                    local okK, kx, ky = pcall(T.computeKitePoint, ax, ay, activeThreat.x, activeThreat.y, CFG.RANGED_KITE_DESIRED_DIST, makeWalkCheck(cell, true))
                    if okK and type(kx) == "number" and type(ky) == "number" then
                        kx, ky = EW.resolveWalkableTarget(cell, kx, ky, ax, ay, 6, true)
                        moveActorToward(actor, key, kx, ky, 0.70, true, false, {
                            combat = true, urgent = true, requireOutside = true, fallbackX = ax, fallbackY = ay,
                        })
                        agent.tacticalIntent = "KITE"
                        movedTactically = true
                    end
                elseif combatAction == "PURSUE" or combatAction == "MELEE" or combatAction == "REPOSITION" then
                    movedTactically = true
                end
            end
            if not movedTactically and not defended then
                keepActorVisibleAndGrounded(actor)
                if pDist <= 6 and px and py then
                    stopPathing(key)
                    callIf(actor, "faceLocation", px, py)
                elseif isRoamer then
                    EW.stepAimlessWander(actor, agent, enclave, key, cell, true)
                elseif (boardOpt == nil or boardOpt.posture == nil or boardOpt.posture == "CALM")
                    and (agent.state == "PATROL" or agent.state == "SCAVENGE" or agent.state == "FORTIFY") then
                    EW.stepAimlessWander(actor, agent, enclave, key, cell, false)
                elseif agent.targetX and agent.targetY then
                    local ax, ay = actorXY(actor)
                    if ax then
                        local campOut = _loco.isCampOutside(cell, enclave)
                        local ecx = tonumber(enclave.x) or ax
                        local ecy = tonumber(enclave.y) or ay
                        local ox, oy = formationOffset(key, 2.8)
                        local destX, destY = EW.resolveWalkableTarget(cell, agent.targetX + ox, agent.targetY + oy, ecx, ecy, 6, campOut)
                        destX, destY = _loco.applySquadSpacing(cell, destX, destY, key, actor, campOut)
                        local dist = KL.Util.dist2D(ax, ay, destX, destY)
                        if dist > 1.2 then
                            moveActorToward(actor, key, destX, destY, 0.45, false, false, {
                                requireOutside = campOut, fallbackX = ecx, fallbackY = ecy,
                            })
                        else
                            stopPathing(key)
                        end
                    end
                end
            elseif defended and type(_cd.wander) == "table" and _cd.wander[key] then
                _cd.wander[key] = nil
            end
        end
    end

    -- Keep logical coordinates aligned with physical actor
    local rx, ry = actorXY(actor)
    if rx then
        agent.x = KL.Util.round(rx, 2)
        agent.y = KL.Util.round(ry, 2)
    end
    return true
end

local function scanEnclaveThreats(cell, enclave, maxRange, playerObj)
    local info = {
        totalCount = 0,
        zombieCount = 0,
        raiderCount = 0,
        nearPlayerZombies = 0,
        centroidX = nil,
        centroidY = nil,
        nearest = nil,
    }
    if not cell or not enclave then
        return info
    end
    local cx = tonumber(enclave.x) or 0
    local cy = tonumber(enclave.y) or 0
    local range = tonumber(maxRange) or CFG.CAMP_THREAT_SCAN_RANGE
    local px, py = actorXY(playerObj)
    local sumX, sumY = 0, 0
    local bestDist = range + 1
    local scanned = 0

    local function consider(obj, isRaider)
        if scanned >= CFG.DEFENSE_SCAN_LIMIT then
            return true
        end
        scanned = scanned + 1
        if not obj or isDeadActor(obj) then
            return nil
        end
        local md = getMd(obj)
        if isRaider then
            if not (md and md.KL_IsRaider == true) then
                return nil
            end
        elseif md and md.KL_IsSurvivor and not md.KL_IsRaider then
            return nil
        end
        local ox, oy = actorXY(obj)
        if not ox then
            return nil
        end
        local d = KL.Util.dist2D(cx, cy, ox, oy)
        if d <= range then
            info.totalCount = info.totalCount + 1
            if isRaider then
                info.raiderCount = info.raiderCount + 1
            else
                info.zombieCount = info.zombieCount + 1
                if px and KL.Util.dist2D(px, py, ox, oy) <= 16.0 then
                    info.nearPlayerZombies = info.nearPlayerZombies + 1
                end
            end
            sumX = sumX + ox
            sumY = sumY + oy
            if d < bestDist then
                bestDist = d
                info.nearest = { z = obj, x = ox, y = oy, living = isRaider }
            end
        end
        return nil
    end

    forEachInList(getCellList(cell, "getZombieList"), function(z) return consider(z, false) end)
    forEachInList(getCellList(cell, "getSurvivorList"), function(s) return consider(s, true) end)
    for _, list in pairs(_raidActors) do
        if type(list) == "table" then
            for i = 1, #list do
                local raider = list[i]
                if raider and isActorValid(raider) then
                    if consider(raider, true) ~= nil then
                        break
                    end
                end
            end
        end
    end

    if info.totalCount > 0 then
        info.centroidX = sumX / info.totalCount
        info.centroidY = sumY / info.totalCount
    end
    return info
end

function EW.materializeEnclave(enclave, playerObj)
    if not enclave or not KL.NPCBrain then
        return 0
    end
    EW.materializeCamp(enclave)
    local cell = getCellSafe()
    local agents = KL.NPCBrain.getAgents()
    local members = enclave.memberIds or {}
    local livingEntries = {}
    local livingAgents = {}

    for i = 1, #members do
        local a = agents[members[i]]
        if a and a.dead ~= true then
            local actor = EW.spawnOrBindActor(a, enclave)
            if actor then
                livingEntries[#livingEntries + 1] = { agent = a, actor = actor }
                livingAgents[#livingAgents + 1] = a
            end
        end
    end

    local threatRange = math.max(CFG.CAMP_THREAT_SCAN_RANGE, tonumber(enclave.radius) or CFG.CAMP_THREAT_SCAN_RANGE)
    local threatInfo = scanEnclaveThreats(cell, enclave, threatRange, playerObj)
    local T = getTactics()
    local board = nil
    local env = nil
    if T then
        if threatInfo.totalCount > 0 and type(T.reportCampThreat) == "function" then
            pcall(T.reportCampThreat, enclave.id, threatInfo.centroidX, threatInfo.centroidY,
                threatInfo.totalCount, threatInfo.raiderCount > 0)
        end
        if type(T.getEnvironmentContext) == "function" then
            local okE, eVal = pcall(T.getEnvironmentContext)
            if okE and type(eVal) == "table" then
                env = eVal
            end
        end
        if type(T.updateSquadBoard) == "function" then
            local px, py = actorXY(playerObj)
            local boardCtx = {
                isRaider = threatInfo.raiderCount > 0,
                isNight = env and env.isNight or false,
                isStorm = env and env.isStorm or false,
                playerId = playerObj and KL.Util.getPlayerId(playerObj) or nil,
                playerX = px,
                playerY = py,
                gameHour = KL.Util.getGameHours(),
            }
            if threatInfo.totalCount > 0 then
                boardCtx.threatCount = threatInfo.totalCount
                boardCtx.threatCentroidX = threatInfo.centroidX
                boardCtx.threatCentroidY = threatInfo.centroidY
                boardCtx.threatX = threatInfo.nearest and threatInfo.nearest.x or threatInfo.centroidX
                boardCtx.threatY = threatInfo.nearest and threatInfo.nearest.y or threatInfo.centroidY
            else
                local prevB = type(T.getSquadBoard) == "function" and T.getSquadBoard(enclave.id) or nil
                if not prevB or prevB.threatCentroidX == nil
                    or KL.Util.dist2D(tonumber(enclave.x) or 0, tonumber(enclave.y) or 0,
                        tonumber(prevB.threatCentroidX) or 0, tonumber(prevB.threatCentroidY) or 0) <= threatRange then
                    boardCtx.threatCount = 0
                end
            end
            local okB, bVal = pcall(T.updateSquadBoard, enclave, livingAgents, boardCtx)
            if okB and type(bVal) == "table" then
                board = bVal
            end
        end
    end

    if board and #livingEntries > 0 then
        local prevPosture = _cd.lastBoardPosture[enclave.id]
        _cd.lastBoardPosture[enclave.id] = board.posture
        if board.posture == "RETREATING" and prevPosture ~= "RETREATING" then
            EW.emitTacticalBark(livingEntries[1].actor, livingEntries[1].agent, enclave, "MORALE_BREAK", {
                posture = board.posture,
                morale = board.squadMorale,
            })
        elseif threatInfo.totalCount == 0 and (board.isStorm or board.isNight) then
            local lastEnv = _cd.lastEnvBarkTick[enclave.id]
            if lastEnv == nil or (_tick - lastEnv) >= CFG.ENV_BARK_COOLDOWN_TICKS then
                _cd.lastEnvBarkTick[enclave.id] = _tick
                local envKind = board.isStorm and "STORM_SHELTER" or "NIGHT_WATCH"
                EW.emitTacticalBark(livingEntries[1].actor, livingEntries[1].agent, enclave, envKind, {
                    isStorm = board.isStorm,
                    isNight = board.isNight,
                    cooldownTicks = CFG.ENV_BARK_COOLDOWN_TICKS,
                })
            end
        end
    end

    if playerObj then
        EW.checkPlayerAimingAtEnclave(enclave, playerObj, livingEntries)
        EW.checkLuredHordeToCamp(enclave, playerObj, threatInfo)
    end

    for i = 1, #livingEntries do
        EW.updateActorBehavior(livingEntries[i].agent, enclave, playerObj, board, threatInfo)
    end
    return #livingEntries
end

-------------------------------------------------------------------------------
-- Caravan runners
-------------------------------------------------------------------------------
local function caravanSpec(caravan)
    local SV = getSV()
    local name, isFemale = nil, nil
    if type(caravan.runnerName) == "string" and caravan.runnerName ~= "" then
        name = caravan.runnerName
    elseif SV and type(SV.generateName) == "function" then
        name, isFemale = SV.generateName("caravan:" .. tostring(caravan.id))
    else
        name = "Caravan Runner"
    end
    return {
        name = name,
        role = "caravan",
        enclaveId = caravan.fromEnclaveId,
        caravanId = caravan.id,
        isHostile = false,
        isFemale = isFemale,
    }
end

local function spawnOrBindCaravanActor(caravan)
    if not caravan then
        return nil
    end
    local key = "caravan:" .. tostring(caravan.id)
    local cached = _caravanActors[caravan.id]
    if isActorValid(cached) then
        local cmd = getMd(cached)
        if not (isZombieActor(cached) and cmd and cmd.KL_IsLivingModel == true) then
            return cached
        end
        stripKLIdentityTags(cached)
        clearActorCombatState(key)
        _caravanActors[caravan.id] = nil
        cached = nil
    end
    if cached then
        if not isDeadActor(cached) then
            retireActor(cached)
        end
        clearActorCombatState(key)
        _caravanActors[caravan.id] = nil
    end
    local cell = getCellSafe()
    if not cell then
        return nil
    end
    local cx = tonumber(caravan.x) or tonumber(caravan.startX) or 0
    local cy = tonumber(caravan.y) or tonumber(caravan.startY) or 0

    local found, isLegacy = findTaggedInCell(cell, "KL_CaravanId", caravan.id)
    if found then
        if isLegacy and livingAvailable() then
            retireActor(found)
        else
            if isLegacy then
                calmLegacyActor(found, { KL_CaravanId = caravan.id, KL_EnclaveId = caravan.fromEnclaveId, KL_IsSurvivor = true })
                setLegacyPeaceful(found, true, nil)
            end
            _caravanActors[caravan.id] = found
            return found
        end
    end

    local actor = trySpawnLiving(key, cell, cx, cy, CFG.SPAWN_SEARCH_RADIUS, caravanSpec(caravan))
    if not actor then
        return nil
    end
    setResilient(actor, true)
    _caravanActors[caravan.id] = actor
    KL.Log.info("NPC", string.format("Materialized caravan runner %s at (%d,%d)",
        tostring(caravan.id), math.floor(cx), math.floor(cy)))
    return actor
end

function EW.syncCaravansNearPlayers(players)
    if not KL.State or type(players) ~= "table" or #players == 0 then
        return 0
    end
    local root = KL.State.getRoot()
    local caravans = root and root.caravans or nil
    if type(caravans) ~= "table" then
        return 0
    end

    -- Prune stale cached caravan runners that are no longer en route
    for cid, actor in pairs(_caravanActors) do
        local c = caravans[cid]
        if not c or c.status ~= "EN_ROUTE" then
            clearActorCombatState("caravan:" .. tostring(cid))
            if actor and not isDeadActor(actor) then
                retireActor(actor)
            end
            _caravanActors[cid] = nil
        end
    end

    local touched = 0
    for _, caravan in pairs(caravans) do
        if caravan and caravan.status == "EN_ROUTE" then
            local cx = tonumber(caravan.x) or tonumber(caravan.startX)
            local cy = tonumber(caravan.y) or tonumber(caravan.startY)
            if cx and cy then
                local nearPlayer = false
                for i = 1, #players do
                    local px, py = actorXY(players[i])
                    if px and KL.Util.dist2D(px, py, cx, cy) <= CFG.CARAVAN_SYNC_RADIUS then
                        nearPlayer = true
                        break
                    end
                end
                if nearPlayer then
                    local actor = spawnOrBindCaravanActor(caravan)
                    if actor then
                        local key = "caravan:" .. tostring(caravan.id)
                        local ax, ay = actorXY(actor)
                        local gap = ax and KL.Util.dist2D(ax, ay, cx, cy) or 0
                        if isLivingModel(actor) and gap <= 12 then
                            if gap > 1.0 then
                                moveActorToward(actor, key, cx, cy, 0.8, gap > 6, false, { fallbackX = cx, fallbackY = cy })
                            end
                        else
                            local cell = getCellSafe()
                            if not cell or isWalkableSquare(cell, cx, cy) then
                                stopPathing(key)
                                syncActorSquare(actor, cx, cy, true)
                                keepActorVisibleAndGrounded(actor)
                            end
                        end
                        if caravan.endX and caravan.endY and gap <= 1.0 then
                            callIf(actor, "faceLocation", caravan.endX, caravan.endY)
                        end
                        touched = touched + 1
                    end
                end
            end
        end
    end
    return touched
end

function EW.ensureNearbyRoamers(players, forceCheck)
    if not KL.NPCBrain or type(KL.NPCBrain.getRoamers) ~= "function"
        or type(KL.NPCBrain.spawnRoamingSurvivor) ~= "function" then
        return 0
    end
    if type(players) ~= "table" or #players == 0 then
        return 0
    end
    if not forceCheck and (_tick - (_cd.lastRoamerCheckTick or -9999)) < CFG.ROAMER_SPAWN_CHECK_TICKS then
        return 0
    end
    _cd.lastRoamerCheckTick = _tick

    local cell = getCellSafe()
    if not cell then
        return 0
    end
    local enclaves = KL.NPCBrain.getEnclaves and KL.NPCBrain.getEnclaves() or {}
    if not hasAnyEntries(enclaves) then
        return 0
    end
    local roamers = KL.NPCBrain.getRoamers()
    local spawned = 0

    for i = 1, #players do
        local px, py = actorXY(players[i])
        if px and py then
            local nearCount = 0
            for r = 1, #roamers do
                local ra = roamers[r]
                if ra and KL.Util.dist2D(px, py, tonumber(ra.x) or 0, tonumber(ra.y) or 0) <= CFG.ROAMER_SYNC_RADIUS then
                    nearCount = nearCount + 1
                end
            end
            if nearCount < CFG.ROAMER_MAX_NEARBY then
                local SV = getSV()
                local sx, sy = nil, nil
                for _ = 1, 8 do
                    local ang = KL.Util.randFloat(0, math.pi * 2)
                    local dist = KL.Util.randFloat(CFG.ROAMER_SPAWN_MIN_DIST, CFG.ROAMER_SPAWN_MAX_DIST)
                    local rawX = px + math.cos(ang) * dist
                    local rawY = py + math.sin(ang) * dist
                    if getSquare(cell, rawX, rawY) then
                        if SV and type(SV.findSafeSpawnSquare) == "function" then
                            local okS, sq, fx, fy = pcall(SV.findSafeSpawnSquare, cell, rawX, rawY, 6, true)
                            if okS and sq and fx and fy then
                                sx, sy = fx + 0.5, fy + 0.5
                                break
                            end
                        else
                            local rx, ry, okW = EW.resolveWalkableTarget(cell, rawX, rawY, rawX, rawY, 6, true)
                            if okW then
                                sx, sy = rx, ry
                                break
                            end
                        end
                    end
                end
                if sx and sy then
                    if #roamers >= CFG.ROAMER_WORLD_CAP then
                        local farthest, farDist = nil, 500
                        for r = 1, #roamers do
                            local cand = roamers[r]
                            if cand and not _actors[cand.id] then
                                local d = KL.Util.dist2D(px, py, tonumber(cand.x) or 0, tonumber(cand.y) or 0)
                                if d > farDist then
                                    farDist = d
                                    farthest = cand
                                end
                            end
                        end
                        if farthest then
                            farthest.x = KL.Util.round(sx, 1)
                            farthest.y = KL.Util.round(sy, 1)
                            farthest.targetX = farthest.x
                            farthest.targetY = farthest.y
                            farthest.roamAnchorX = farthest.x
                            farthest.roamAnchorY = farthest.y
                            farthest.roamHeading = KL.Util.randFloat(0, math.pi * 2)
                            if type(_cd.wander) == "table" then
                                _cd.wander["agent:" .. tostring(farthest.id)] = nil
                            end
                            spawned = spawned + 1
                        end
                    else
                        local created = KL.NPCBrain.spawnRoamingSurvivor(sx, sy, { silent = true })
                        if created then
                            roamers[#roamers + 1] = created
                            spawned = spawned + 1
                        end
                    end
                end
            end
        end
    end
    if spawned > 0 and KL.State and type(KL.State.transmit) == "function" then
        KL.State.transmit()
    end
    return spawned
end

function EW.syncNearPlayers(players)
    _tick = _tick + CFG.SYNC_TICK_STEP
    purgeReanimatedZombies(getCellSafe())
    if not KL.NPCBrain or type(players) ~= "table" or #players == 0 then
        return 0
    end
    local deadAgentIds = nil
    for agId, act in pairs(_actors) do
        if act ~= nil and isDeadActor(act) then
            if not deadAgentIds then
                deadAgentIds = {}
            end
            deadAgentIds[#deadAgentIds + 1] = agId
        end
    end
    if deadAgentIds then
        for dIdx = 1, #deadAgentIds do
            local dId = deadAgentIds[dIdx]
            if type(KL.NPCBrain.onAgentKilled) == "function" then
                pcall(KL.NPCBrain.onAgentKilled, dId, "world_death")
            end
            clearActorCombatState("agent:" .. tostring(dId))
            _actors[dId] = nil
        end
    end
    local enclaves = KL.NPCBrain.getEnclaves()
    local touched = 0
    local updatedAgents = {}
    EW.ensureNearbyRoamers(players, false)
    local roamers = (type(KL.NPCBrain.getRoamers) == "function") and KL.NPCBrain.getRoamers() or {}
    for i = 1, #players do
        local p = players[i]
        local px, py = actorXY(p)
        if px then
            for _, enc in pairs(enclaves) do
                if KL.Util.dist2D(px, py, enc.x, enc.y) <= CFG.ENCLAVE_SYNC_RADIUS then
                    touched = touched + EW.materializeEnclave(enc, p)
                    local members = enc.memberIds or {}
                    for m = 1, #members do
                        updatedAgents[members[m]] = true
                    end
                end
            end

            -- Sync scattered faction roamers near the player regardless of camp distance
            for r = 1, #roamers do
                local roamer = roamers[r]
                if roamer and roamer.dead ~= true and not updatedAgents[roamer.id]
                    and KL.Util.dist2D(px, py, tonumber(roamer.x) or 0, tonumber(roamer.y) or 0) <= CFG.ROAMER_SYNC_RADIUS then
                    local roamerEnc = enclaves[roamer.enclaveId]
                    if roamerEnc then
                        local actor = EW.spawnOrBindActor(roamer, roamerEnc)
                        if actor then
                            EW.updateActorBehavior(roamer, roamerEnc, p)
                            touched = touched + 1
                            updatedAgents[roamer.id] = true
                        end
                    end
                end
            end

            -- Keep an active escort synced even when far from its home enclave
            if KL.State then
                local root = KL.State.getRoot()
                local pid = KL.Util.getPlayerId(p)
                local escortId = root and type(root.activeEscorts) == "table" and root.activeEscorts[pid] or nil
                if escortId and not updatedAgents[escortId] then
                    local escortAgent = KL.NPCBrain.getAgent(escortId)
                    local escortEnc = escortAgent and enclaves[escortAgent.enclaveId] or nil
                    if escortAgent and escortAgent.dead ~= true and escortEnc then
                        local actor = EW.spawnOrBindActor(escortAgent, escortEnc)
                        if actor then
                            EW.updateActorBehavior(escortAgent, escortEnc, p)
                            touched = touched + 1
                            updatedAgents[escortId] = true
                        end
                    end
                end
            end
        end
    end

    touched = touched + EW.syncCaravansNearPlayers(players)
    touched = touched + EW.syncRaidsAndReinforcements(players)
    return touched
end

-------------------------------------------------------------------------------
-- Hostile Raid & Allied Reinforcement Actor Materialization
-------------------------------------------------------------------------------
local function raiderSpec(raid, slot)
    local SV = getSV()
    local name, isFemale = "Raider", nil
    if SV and type(SV.generateName) == "function" then
        name, isFemale = SV.generateName("raid:" .. tostring(raid.id) .. ":" .. tostring(slot))
    end
    return {
        name = name,
        role = "raider",
        enclaveId = raid.attackerId or raid.fromEnclaveId,
        raidId = raid.id,
        isHostile = true,
        isFemale = isFemale,
        survivorType = "Aggressive",
    }
end

local function reinforceSpec(squad, slot)
    local SV = getSV()
    local name, isFemale = "Reinforcement", nil
    if SV and type(SV.generateName) == "function" then
        name, isFemale = SV.generateName("reinforce:" .. tostring(squad.id) .. ":" .. tostring(slot))
    end
    return {
        name = name,
        role = "reinforce",
        enclaveId = squad.enclaveId or squad.fromEnclaveId,
        reinforceId = squad.id,
        isHostile = false,
        isFemale = isFemale,
        survivorType = "Friendly",
    }
end

local function getActorSlotKey(prefix, groupId, actor, fallbackSlot)
    local md = getMd(actor)
    if md then
        if type(md.KL_SlotKey) == "string" and md.KL_SlotKey ~= "" then
            return md.KL_SlotKey
        end
        local k = prefix .. ":" .. tostring(groupId) .. ":" .. tostring(fallbackSlot or tostring(actor))
        md.KL_SlotKey = k
        return k
    end
    return prefix .. ":" .. tostring(groupId) .. ":" .. tostring(fallbackSlot or tostring(actor))
end

local function isFarFromPlayers(x, y, players, minDist)
    if type(players) ~= "table" then
        return true
    end
    for i = 1, #players do
        local px, py = actorXY(players[i])
        if px and KL.Util.dist2D(px, py, x, y) < minDist then
            return false
        end
    end
    return true
end

local function pickRaiderSpawnOrigin(cell, rx, ry, slot, players)
    local baseAngle = ((slot - 1) * 1.15) % (math.pi * 2)
    for attempt = 0, 7 do
        local angle = baseAngle + attempt * (math.pi * 0.25)
        local ox = math.floor(rx + math.cos(angle) * CFG.RAIDER_PREFERRED_STANDOFF)
        local oy = math.floor(ry + math.sin(angle) * CFG.RAIDER_PREFERRED_STANDOFF)
        if getSquare(cell, ox, oy) and isFarFromPlayers(ox, oy, players, CFG.RAIDER_MIN_STANDOFF) then
            return ox, oy
        end
    end
    local fallbackX = math.floor(rx) + (((slot - 1) % 3 - 1) * 2)
    local fallbackY = math.floor(ry) + ((slot % 2 == 0) and 2 or -2)
    return fallbackX, fallbackY
end

local function collectValid(list)
    local valid = {}
    if type(list) == "table" then
        for a = 1, #list do
            local actor = list[a]
            if isActorValid(actor) then
                local md = getMd(actor)
                if isZombieActor(actor) and md and md.KL_IsLivingModel == true then
                    if md.KL_SlotKey then
                        clearActorCombatState(md.KL_SlotKey)
                    end
                    stripKLIdentityTags(actor)
                else
                    valid[#valid + 1] = actor
                end
            elseif actor then
                local md = getMd(actor)
                if md and md.KL_SlotKey then
                    clearActorCombatState(md.KL_SlotKey)
                end
            end
        end
    end
    return valid
end

-- Living raiders do not raise OnZombieDead, so their deaths are credited here
local function creditRaiderDeaths(list)
    if type(list) ~= "table" or not KL.Raids or type(KL.Raids.onRaiderKilled) ~= "function" then
        return
    end
    for a = 1, #list do
        local actor = list[a]
        if actor and isDeadActor(actor) and isLivingModel(actor) then
            local md = getMd(actor)
            if md and not md.KL_KillCounted then
                pcall(KL.Raids.onRaiderKilled, actor)
                md.KL_KillCounted = true
            end
        end
    end
end

local function bindTaggedGroup(cell, mdKey, id, valid, owner)
    if #valid > 0 or not cell then
        return valid
    end
    local living, legacy = findAllTagged(cell, mdKey, id)
    for a = 1, #living do
        valid[#valid + 1] = living[a]
    end
    if #legacy > 0 then
        if livingAvailable() then
            for a = 1, #legacy do
                retireActor(legacy[a])
            end
            _cd.sessionSpawned[mdKey .. ":" .. tostring(id)] = nil
            if owner then
                owner.spawned = nil
            end
        else
            for a = 1, #legacy do
                valid[#valid + 1] = legacy[a]
            end
        end
    end
    return valid
end

local function reinforceDefendPulse(squad, actors, playerObj)
    if not squad or type(actors) ~= "table" or #actors == 0 then
        return false
    end
    local nowHour = KL.Util.getGameHours()
    local lastHour = _cd.lastReinforcePulseHour[squad.id]
    if lastHour ~= nil and nowHour >= lastHour and (nowHour - lastHour) < CFG.REINFORCE_PULSE_COOLDOWN_HOURS then
        return false
    end

    local cell = getCellSafe()
    if not cell or not safeIndex(cell, "getZombieList") then
        return false
    end

    local refs = {}
    local px, py = actorXY(playerObj)
    if px then
        refs[#refs + 1] = { px, py }
    end
    for a = 1, #actors do
        local ax, ay = actorXY(actors[a])
        if ax then
            refs[#refs + 1] = { ax, ay }
        end
    end
    if #refs == 0 then
        return false
    end

    local threat, refAx, refAy = scanThreat(cell, refs, CFG.REINFORCE_DEFENSE_RANGE, nil, true, nil)
    if not threat then
        for a = 1, #actors do
            local akey = getActorSlotKey("reinforce", squad.id, actors[a], a)
            setAimingState(akey, actors[a], false)
        end
        return false
    end

    local anyEngaged = false
    local primaryAttacker = nil
    local primaryX, primaryY = refAx, refAy
    local targetZ = readActorZ(threat.z)

    for a = 1, #actors do
        local act = actors[a]
        local akey = getActorSlotKey("reinforce", squad.id, act, a)
        local ax, ay = actorXY(act)
        local ranged = isRangedActor(act)
        local canStrike = true
        if ranged then
            local ammoState = _combat.stepSlotRangedAmmo(akey, act, nil)
            if ammoState == "RELOADING" then
                canStrike = false
            elseif ammoState == "MELEE" then
                ranged = false
            end
        end
        local actRange = ranged and CFG.REINFORCE_DEFENSE_RANGE or CFG.HOSTILE_MELEE_RANGE
        local inRange = ax ~= nil and KL.Util.dist2D(ax, ay, threat.x, threat.y) <= actRange
        local hasLOS = canStrike and inRange and EW.hasClearLineOfSight(cell, act, threat.z, true)
        if hasLOS then
            anyEngaged = true
            if not primaryAttacker then
                primaryAttacker = act
                primaryX, primaryY = ax, ay
            end
            _combat.faceTargetCoords(act, threat.x, threat.y)
            if ranged then
                setAimingState(akey, act, true, threat.x, threat.y, threat.z)
                _combat.consumeSlotRound(akey, act, nil)
            end
            EW.triggerAttackAnim(act, threat, ranged)
        elseif canStrike then
            setAimingState(akey, act, false)
        end
    end

    if not anyEngaged then
        return false
    end

    _cd.lastReinforcePulseHour[squad.id] = nowHour
    local prof = getActorWeaponProfile(primaryAttacker or actors[1])
    local kb = (prof and tonumber(prof.knockback)) or 1.25
    local dmg = (prof and tonumber(prof.damage)) or 0.40
    knockBack(cell, threat, primaryX or threat.x, primaryY or threat.y, kb)
    damageThreat(threat, dmg, primaryAttacker or actors[1])
    return true
end

function EW.syncRaidsAndReinforcements(players)
    if not KL.Raids or type(players) ~= "table" or #players == 0 then
        return 0
    end

    local cell = getCellSafe()

    local touched = 0
    local activeRaidMap = {}
    local raids = KL.Raids.getActiveRaids and KL.Raids.getActiveRaids() or {}
    for i = 1, #raids do
        local r = raids[i]
        if r and r.phase == "ASSAULTING" then
            activeRaidMap[r.id] = r
        end
    end

    for _, list in pairs(_raidActors) do
        creditRaiderDeaths(list)
    end
    for rid, list in pairs(_raidActors) do
        if not activeRaidMap[rid] then
            if type(list) == "table" then
                for a = 1, #list do
                    local actor = list[a]
                    local akey = getActorSlotKey("raid", rid, actor, a)
                    clearActorCombatState(akey)
                    if actor and not isDeadActor(actor) then
                        retireActor(actor)
                    end
                end
            end
            _raidActors[rid] = nil
            _cd.sessionSpawned["KL_RaidId:" .. tostring(rid)] = nil
        end
    end

    for _, raid in pairs(activeRaidMap) do
        local rx = tonumber(raid.x) or 0
        local ry = tonumber(raid.y) or 0
        local targetPlayer = nil
        local bestDist = CFG.RAID_SYNC_RADIUS

        for i = 1, #players do
            local px, py = actorXY(players[i])
            if px then
                local d = KL.Util.dist2D(px, py, rx, ry)
                if d <= bestDist then
                    bestDist = d
                    targetPlayer = players[i]
                end
            end
        end

        if targetPlayer then
            local valid = collectValid(_raidActors[raid.id])
            valid = bindTaggedGroup(cell, "KL_RaidId", raid.id, valid, raid)

            local targetCount = tonumber(raid.squadSize) or 3
            local requiredKills = tonumber(raid.requiredKills) or (KL.Raids.RAID_CLEAR_KILLS or 6)
            local kills = tonumber(raid.kills) or 0
            local totalSpawned = tonumber(raid.totalSpawned) or 0
            if totalSpawned < kills + #valid then
                totalSpawned = kills + #valid
                raid.totalSpawned = totalSpawned
            end
            local remainingToSpawn = math.max(0, requiredKills - totalSpawned)
            local needNow = math.min(math.max(0, targetCount - #valid), remainingToSpawn)

            if needNow > 0 and cell then
                for _ = 1, needNow do
                    local slotNum = totalSpawned + 1
                    local ox, oy = pickRaiderSpawnOrigin(cell, rx, ry, slotNum, players)
                    local key = "raid:" .. tostring(raid.id) .. ":" .. tostring(slotNum)
                    local actor = trySpawnLiving(key, cell, ox, oy, 6, raiderSpec(raid, slotNum))
                    if actor then
                        totalSpawned = slotNum
                        raid.totalSpawned = totalSpawned
                        local amd = getMd(actor)
                        if amd then
                            amd.KL_SlotKey = key
                        end
                        setResilient(actor, false)
                        valid[#valid + 1] = actor
                    end
                end
                if #valid > 0 then
                    raid.spawned = true
                end
            end

            _raidActors[raid.id] = valid
            if #valid > 0 then
                local T = getTactics()
                if T and type(T.reportCampThreat) == "function"
                    and KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function" then
                    local enclaves = KL.NPCBrain.getEnclaves()
                    for encId, enc in pairs(enclaves) do
                        if enc and encId ~= raid.attackerId
                            and KL.Util.dist2D(tonumber(enc.x) or 0, tonumber(enc.y) or 0, rx, ry) <= 65.0 then
                            pcall(T.reportCampThreat, encId, rx, ry, #valid, true)
                        end
                    end
                end
            end
            for a = 1, #valid do
                local actor = valid[a]
                local akey = getActorSlotKey("raid", raid.id, actor, a)
                if isLivingModel(actor) then
                    local md = getMd(actor)
                    if md then
                        md.KL_RaidId = raid.id
                        md.KL_IsRaider = true
                        md.KL_IsSurvivor = true
                        md.KL_SlotKey = akey
                    end
                    setResilient(actor, false)
                    hostileAttack(actor, akey, targetPlayer, {
                        raid = raid,
                        slotIndex = a,
                        totalSlots = #valid,
                        slotSeed = a,
                    })
                else
                    calmLegacyActor(actor, { KL_RaidId = raid.id, KL_IsRaider = true, KL_IsSurvivor = true, KL_SlotKey = akey })
                    setLegacyPeaceful(actor, false, targetPlayer)
                end
                touched = touched + 1
            end
        end
    end

    -- Sync allied reinforcement squads
    local activeSquadMap = {}
    local squads = KL.Raids.getActiveReinforcements and KL.Raids.getActiveReinforcements() or {}
    for i = 1, #squads do
        local sq = squads[i]
        if sq and sq.id then
            activeSquadMap[sq.id] = sq
        end
    end

    for sid, list in pairs(_reinforceActors) do
        if not activeSquadMap[sid] then
            if type(list) == "table" then
                for a = 1, #list do
                    local actor = list[a]
                    local akey = getActorSlotKey("reinforce", sid, actor, a)
                    clearActorCombatState(akey)
                    if actor and not isDeadActor(actor) then
                        retireActor(actor)
                    end
                end
            end
            _reinforceActors[sid] = nil
            _cd.lastReinforcePulseHour[sid] = nil
            _cd.sessionSpawned["KL_ReinforceId:" .. tostring(sid)] = nil
        end
    end

    for _, squad in pairs(activeSquadMap) do
        local ownerPlayer = players[1]
        for i = 1, #players do
            if KL.Util.getPlayerId(players[i]) == squad.ownerPlayerId then
                ownerPlayer = players[i]
                break
            end
        end

        local px, py = tonumber(squad.x) or 0, tonumber(squad.y) or 0
        local opx, opy = actorXY(ownerPlayer)
        if opx then
            px, py = opx, opy
            squad.x = KL.Util.round(px, 1)
            squad.y = KL.Util.round(py, 1)
        end

        local valid = collectValid(_reinforceActors[squad.id])
        valid = bindTaggedGroup(cell, "KL_ReinforceId", squad.id, valid, squad)

        local sessKey = "KL_ReinforceId:" .. tostring(squad.id)
        local targetCount = tonumber(squad.size) or 3
        if #valid < targetCount and not _cd.sessionSpawned[sessKey] and cell then
            for s = #valid + 1, targetCount do
                local angle = ((s - 1) / targetCount) * math.pi * 2
                local ox = math.floor(px + math.cos(angle) * 5.0)
                local oy = math.floor(py + math.sin(angle) * 5.0)
                local key = "reinforce:" .. tostring(squad.id) .. ":" .. tostring(s)
                local actor = trySpawnLiving(key, cell, ox, oy, 6, reinforceSpec(squad, s))
                if actor then
                    local amd = getMd(actor)
                    if amd then
                        amd.KL_SlotKey = key
                    end
                    setResilient(actor, true)
                    valid[#valid + 1] = actor
                end
            end
            if #valid >= targetCount then
                _cd.sessionSpawned[sessKey] = true
            end
            if #valid > 0 then
                squad.spawned = true
            end
        end

        _reinforceActors[squad.id] = valid
        local defended = reinforceDefendPulse(squad, valid, ownerPlayer)

        for a = 1, #valid do
            local actor = valid[a]
            local akey = getActorSlotKey("reinforce", squad.id, actor, a)
            if isLivingModel(actor) then
                setResilient(actor, true)
                if not defended then
                    regenFriendly(actor)
                end
            else
                calmLegacyActor(actor, { KL_ReinforceId = squad.id, KL_IsSurvivor = true, KL_SlotKey = akey })
                setLegacyPeaceful(actor, true, nil)
            end
            local ax, ay = actorXY(actor)
            if ax then
                local dist = KL.Util.dist2D(ax, ay, px, py)
                if dist > CFG.REINFORCE_FOLLOW_MAX then
                    local ownerOut = _loco.isPosOutsideIfKnown(cell, px, py)
                    local angle = ((a - 1) / math.max(1, #valid)) * math.pi * 2
                    local tx = px + math.cos(angle) * CFG.REINFORCE_FOLLOW_MIN
                    local ty = py + math.sin(angle) * CFG.REINFORCE_FOLLOW_MIN
                    tx, ty = EW.resolveWalkableTarget(cell, tx, ty, px, py, 6, ownerOut)
                    tx, ty = _loco.applySquadSpacing(cell, tx, ty, akey, actor, ownerOut)
                    local maxStep = (dist > 16) and 1.2 or 0.65
                    moveActorToward(actor, akey, tx, ty, math.min(maxStep, dist - CFG.REINFORCE_FOLLOW_MIN), dist > 12, false, {
                        requireOutside = ownerOut, fallbackX = px, fallbackY = py,
                    })
                elseif dist <= CFG.REINFORCE_FOLLOW_MIN then
                    stopPathing(akey)
                elseif not defended then
                    callIf(actor, "faceLocation", px, py)
                end
            end
            touched = touched + 1
        end
    end

    return touched
end

-------------------------------------------------------------------------------
-- Diagnostics & cache control
-------------------------------------------------------------------------------
local function countLiving(map, nested)
    local n = 0
    for _, v in pairs(map) do
        if nested then
            if type(v) == "table" then
                for i = 1, #v do
                    if isActorValid(v[i]) and isLivingModel(v[i]) then
                        n = n + 1
                    end
                end
            end
        elseif isActorValid(v) and isLivingModel(v) then
            n = n + 1
        end
    end
    return n
end

function EW.getSpawnStats()
    local cooldownCount = 0
    for _ in pairs(_cd.spawnCooldown) do
        cooldownCount = cooldownCount + 1
    end
    local activeLiving = countLiving(_actors, false) + countLiving(_caravanActors, false)
        + countLiving(_raidActors, true) + countLiving(_reinforceActors, true)
    return {
        attempts = _stats.attempts,
        successes = _stats.successes,
        failures = _stats.failures,
        activeLiving = activeLiving,
        cooldownCount = cooldownCount,
        tick = _tick,
    }
end

function EW.getSpawnCooldown(key)
    local e = _cd.spawnCooldown[key]
    if not e then
        return nil
    end
    return { nextTick = e.nextTick, attempts = e.attempts }
end

function EW.advanceTicks(n)
    local delta = math.max(0, math.floor(tonumber(n) or 0))
    _tick = _tick + delta
    _combat.clockTick = (_combat.clockTick or 0) + delta
    _combat.sweepExpiredAnims()
    return _tick
end

local function makeFreshCd()
    return {
        lastDefenseHour = {},
        lastReinforcePulseHour = {},
        spawnCooldown = {},
        sessionSpawned = {},
        pathFailures = {},
        pathBackoff = {},
        lastAttackTick = {},
        hostileWarnTick = {},
        aiming = {},
        barkCooldown = {},
        aimWarnTick = {},
        deedCooldownTick = {},
        escortBarkTick = {},
        lastEnvBarkTick = {},
        lastBoardPosture = {},
        lastThreatPos = {},
        lastPlayerPos = {},
        wander = {},
        lastRoamerCheckTick = -9999,
        combatTickAccum = 0,
        combatTick = 0,
    }
end

function EW.snapshotRuntimeState()
    local campGenSnap = nil
    local CG = KL.CampGenerator
    if CG and type(CG.snapshotRuntimeState) == "function" then
        local ok, s = pcall(CG.snapshotRuntimeState)
        if ok then
            campGenSnap = s
        end
    end
    local combatSnap = nil
    local Combat = KL.CombatAI
    if Combat and type(Combat.snapshotRuntimeState) == "function" then
        local ok, s = pcall(Combat.snapshotRuntimeState)
        if ok then
            combatSnap = s
        end
    end
    local snap = {
        actors = _actors,
        caravanActors = _caravanActors,
        raidActors = _raidActors,
        reinforceActors = _reinforceActors,
        campLights = _campLights,
        pathing = _pathing,
        pathingByActor = _loco.byActor,
        lastRepathTick = _loco.lastRepathTick,
        knockdownTicks = _loco.knockdownTicks,
        cd = _cd,
        tick = _tick,
        stats = _stats,
        shotVFX = KL.ShotVFX,
        combatAnim = _combat.anim,
        combatAimTarget = _combat.aimTarget,
        combatFlashes = _combat.flashes,
        lastSay = _combat.lastSay,
        slotAmmo = _combat.slotAmmo,
        clockTick = _combat.clockTick,
        lastClockMs = _combat.lastClockMs,
        clockMsAccum = _combat.clockMsAccum,
        campGen = campGenSnap,
        combatAI = combatSnap,
    }
    _actors = {}
    _caravanActors = {}
    _raidActors = {}
    _reinforceActors = {}
    _campLights = {}
    _pathing = {}
    _loco.byActor = {}
    _loco.lastRepathTick = {}
    _loco.knockdownTicks = {}
    _cd = makeFreshCd()
    _tick = 0
    _stats = { attempts = 0, successes = 0, failures = 0 }
    KL.ShotVFX = {}
    _combat.anim = {}
    _combat.aimTarget = {}
    _combat.flashes = {}
    _combat.lastSay = {}
    _combat.slotAmmo = {}
    _combat.clockTick = 0
    _combat.lastClockMs = nil
    _combat.clockMsAccum = 0
    return snap
end

function EW.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return false
    end
    _actors = snap.actors or {}
    _caravanActors = snap.caravanActors or {}
    _raidActors = snap.raidActors or {}
    _reinforceActors = snap.reinforceActors or {}
    _campLights = snap.campLights or {}
    _pathing = snap.pathing or {}
    _loco.byActor = snap.pathingByActor or {}
    if not hasAnyEntries(_loco.byActor) and hasAnyEntries(_pathing) then
        for k, rec in pairs(_pathing) do
            if rec and rec.actor then
                _loco.byActor[rec.actor] = k
            end
        end
    end
    _loco.lastRepathTick = snap.lastRepathTick or {}
    _loco.knockdownTicks = snap.knockdownTicks or {}
    _cd = (type(snap.cd) == "table") and snap.cd or makeFreshCd()
    _tick = tonumber(snap.tick) or 0
    _stats = snap.stats or { attempts = 0, successes = 0, failures = 0 }
    KL.ShotVFX = snap.shotVFX or {}
    _combat.anim = snap.combatAnim or {}
    _combat.aimTarget = snap.combatAimTarget or {}
    _combat.flashes = snap.combatFlashes or {}
    _combat.lastSay = snap.lastSay or {}
    _combat.slotAmmo = snap.slotAmmo or {}
    _combat.clockTick = tonumber(snap.clockTick) or 0
    _combat.lastClockMs = snap.lastClockMs
    _combat.clockMsAccum = tonumber(snap.clockMsAccum) or 0
    local CG = KL.CampGenerator
    if CG and type(CG.restoreRuntimeState) == "function" and snap.campGen ~= nil then
        pcall(CG.restoreRuntimeState, snap.campGen)
    end
    local Combat = KL.CombatAI
    if Combat and type(Combat.restoreRuntimeState) == "function" and snap.combatAI ~= nil then
        pcall(Combat.restoreRuntimeState, snap.combatAI)
    end
    return true
end

function EW.clearCache()
    for _, rec in pairs(_pathing) do
        if rec then
            if rec.pfb2 then
                callIf(rec.pfb2, "cancel")
            end
            if rec.actor then
                callIf(rec.actor, "setPath2", nil)
                callIf(rec.actor, "setForceRun", false)
                callIf(rec.actor, "setForceSprint", false)
                callIf(rec.actor, "setVariable", "bPathfind", false)
                callIf(rec.actor, "setVariable", "bMoving", false)
                EW.setLocomotionAnim(rec.actor, false, false, false)
            end
        end
    end
    local CG = KL.CampGenerator
    if CG and type(CG.clearCache) == "function" then
        pcall(CG.clearCache)
    end
    local Combat = KL.CombatAI
    if Combat and type(Combat.clearCache) == "function" then
        pcall(Combat.clearCache)
    end
    local lightIds = {}
    for id in pairs(_campLights) do
        lightIds[#lightIds + 1] = id
    end
    for i = 1, #lightIds do
        removeFallbackCampLights(lightIds[i])
    end
    _actors = {}
    _caravanActors = {}
    _raidActors = {}
    _reinforceActors = {}
    _campLights = {}
    _pathing = {}
    _loco.byActor = {}
    _loco.lastRepathTick = {}
    _loco.knockdownTicks = {}
    _cd = makeFreshCd()
    _stats = { attempts = 0, successes = 0, failures = 0 }
    KL.ShotVFX = {}
    _combat.anim = {}
    _combat.aimTarget = {}
    _combat.flashes = {}
    _combat.lastSay = {}
    _combat.slotAmmo = {}
    _combat.clockTick = 0
    _combat.lastClockMs = nil
    _combat.clockMsAccum = 0
end

function EW.getActiveLivingActors()
    local out = {}
    local seen = {}
    local function addActor(actor)
        if actor and not seen[actor] and isActorValid(actor) and isLivingModel(actor) then
            seen[actor] = true
            out[#out + 1] = actor
        end
    end
    local function collect(tbl, nested)
        if type(tbl) ~= "table" then
            return
        end
        for _, v in pairs(tbl) do
            if nested then
                if type(v) == "table" then
                    for i = 1, #v do
                        addActor(v[i])
                    end
                end
            else
                addActor(v)
            end
        end
    end
    collect(_actors, false)
    collect(_caravanActors, false)
    collect(_raidActors, true)
    collect(_reinforceActors, true)
    return out
end

function EW.inspectActiveActors()
    local lines = {}
    local cell = getCellSafe()
    local objSet = cell and getCellList(cell, "getObjectList") or nil
    local rStats = (KL.ClientRenderStats and type(KL.ClientRenderStats) == "table") and KL.ClientRenderStats or nil
    if rStats then
        lines[#lines + 1] = string.format("RENDER last=%d total=%d frames=%d",
            tonumber(rStats.lastRendered) or 0,
            tonumber(rStats.totalRendered) or 0,
            tonumber(rStats.frames) or 0)
    end
    local count = 0
    for agentId, actor in pairs(_actors) do
        if count >= 6 then
            break
        end
        if isActorValid(actor) then
            count = count + 1
            local md = getMd(actor) or {}
            local ax, ay = actorXY(actor)
            local okSq, sq = callIf(actor, "getCurrentSquare")
            local hasSq = (okSq and sq ~= nil)
            local inObj = false
            if objSet then
                local okC, c = callIf(objSet, "contains", actor)
                inObj = (okC and c == true)
            end
            local inMo = false
            if hasSq then
                local okMo, mo = callIf(sq, "getMovingObjects")
                if okMo and mo then
                    local okH, h = callIf(mo, "contains", actor)
                    inMo = (okH and h == true)
                end
            end
            local okA, a = callIf(actor, "getAlpha", 0)
            local okTA, ta = callIf(actor, "getTargetAlpha", 0)
            local okInv, inv = callIf(actor, "isInvisible")
            local okGh, gh = callIf(actor, "isGhostMode")
            local okM, mdl = callIf(actor, "hasActiveModel")
            local okCul, cul = callIf(actor, "isSceneCulled")
            local see = false
            if hasSq then
                local okS, s = callIf(sq, "isCanSee", 0)
                see = (okS and s == true)
            end
            lines[#lines + 1] = string.format(
                "%s (%.1f,%.1f) sq=%s obj=%s mo=%s a=%.2f/%.2f inv=%s ghost=%s model=%s culled=%s see=%s",
                tostring(md.KL_DisplayName or agentId),
                ax or 0, ay or 0,
                tostring(hasSq), tostring(inObj), tostring(inMo),
                okA and tonumber(a) or -1, okTA and tonumber(ta) or -1,
                tostring(okInv and inv or nil), tostring(okGh and gh or nil),
                tostring(okM and mdl or nil), tostring(okCul and cul or nil),
                tostring(see)
            )
        end
    end
    return lines
end

return EW
