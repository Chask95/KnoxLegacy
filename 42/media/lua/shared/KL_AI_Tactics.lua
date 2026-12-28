-- KL_AI_Tactics.lua
-- Shared cognitive tactical blackboard, squad role assignment, episodic camp
-- memory, environment sensing, and movement geometry for Knox Legacy AI 3.0.
-- Author: KnoxLegacyDev

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.AITactics = KnoxLegacy.AITactics or {}

local KL = KnoxLegacy
local Tactics = KL.AITactics

-------------------------------------------------------------------------------
-- Public Constants & Interface Tables
-------------------------------------------------------------------------------
Tactics.ROLES = {
    "SUPPRESSOR",
    "FLANKER",
    "POINT",
    "MEDIC_SUPPORT",
    "LOOKOUT",
}

Tactics.POSTURES = {
    "CALM",
    "ALERT",
    "ENGAGED",
    "RETREATING",
}

Tactics.VALID_ROLES = {}
for i = 1, #Tactics.ROLES do
    Tactics.VALID_ROLES[Tactics.ROLES[i]] = true
end

Tactics.VALID_POSTURES = {}
for i = 1, #Tactics.POSTURES do
    Tactics.VALID_POSTURES[Tactics.POSTURES[i]] = true
end

Tactics.MEMORY_MAX_EVENTS = 16
Tactics.MEMORY_MAX_AGE_HOURS = 168.0
Tactics.MEMORY_DEFAULT_HALF_LIFE_HOURS = 36.0

Tactics.MEMORY_PROFILES = {
    saved_from_zombies = {
        polarity = "gratitude",
        baseWeight = 28.0,
        halfLifeHours = 48.0,
        label = "saved camp from zombies",
    },
    killed_raiders = {
        polarity = "gratitude",
        baseWeight = 34.0,
        halfLifeHours = 72.0,
        label = "eliminated raiders",
    },
    healed_or_traded = {
        polarity = "gratitude",
        baseWeight = 16.0,
        halfLifeHours = 36.0,
        label = "aided or traded with camp",
    },
    restored_grid = {
        polarity = "gratitude",
        baseWeight = 32.0,
        halfLifeHours = 72.0,
        label = "restored local grid",
    },
    aimed_weapon_at_camp = {
        polarity = "suspicion",
        baseWeight = 22.0,
        halfLifeHours = 24.0,
        label = "aimed weapon at camp",
    },
    fired_near_camp = {
        polarity = "suspicion",
        baseWeight = 26.0,
        halfLifeHours = 30.0,
        label = "fired shots near camp",
    },
    lured_horde_to_camp = {
        polarity = "suspicion",
        baseWeight = 32.0,
        halfLifeHours = 48.0,
        label = "lured horde to camp",
    },
    trespassed_hostile = {
        polarity = "suspicion",
        baseWeight = 30.0,
        halfLifeHours = 48.0,
        label = "hostile camp trespass",
    },
}

-------------------------------------------------------------------------------
-- Local Runtime State (isolated via snapshotRuntimeState / restoreRuntimeState)
-------------------------------------------------------------------------------
local _boards = {}
local _monotonicHour = 0.0
local _envOverride = nil

local DEG_TO_RAD = math.pi / 180.0
local ROLE_HYSTERESIS_BONUS = 0.18
local ROLE_RECENT_LOCK_BONUS = 0.12
local ROLE_RECENT_LOCK_HOURS = 0.15

-------------------------------------------------------------------------------
-- Self-Contained Helpers (safe even if loaded before KL_Core.lua)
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

local function round(val, decimals)
    local mult = 10 ^ (decimals or 0)
    return math.floor((tonumber(val) or 0) * mult + 0.5) / mult
end

local function dist2D(x1, y1, x2, y2)
    local dx = (tonumber(x2) or 0) - (tonumber(x1) or 0)
    local dy = (tonumber(y2) or 0) - (tonumber(y1) or 0)
    return math.sqrt(dx * dx + dy * dy)
end

local function sortedKeys(tbl)
    local keys = {}
    if type(tbl) ~= "table" then
        return keys
    end
    for k in pairs(tbl) do
        keys[#keys + 1] = k
    end
    table.sort(keys, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return keys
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

local function queryLiveWorldAgeHours()
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getWorldAgeHours) == "function" then
            local ok2, hrs = pcall(function() return gt:getWorldAgeHours() end)
            if ok2 and type(hrs) == "number" then
                return hrs
            end
        end
    end
    return nil
end

local function getWriteHour(overrideHour)
    if type(overrideHour) == "number" then
        if queryLiveWorldAgeHours() == nil and overrideHour > _monotonicHour then
            _monotonicHour = overrideHour
        end
        return overrideHour
    end
    local live = queryLiveWorldAgeHours()
    if live ~= nil then
        return live
    end
    _monotonicHour = _monotonicHour + 0.01
    return _monotonicHour
end

local function getReadHour(overrideHour, memList)
    if type(overrideHour) == "number" then
        return overrideHour
    end
    if type(overrideHour) == "table" then
        local h = tonumber(overrideHour.nowHour) or tonumber(overrideHour.gameHour)
        if h ~= nil then
            return h
        end
    end
    local live = queryLiveWorldAgeHours()
    if live ~= nil then
        return live
    end
    local best = _monotonicHour
    if type(memList) == "table" then
        for i = 1, #memList do
            local ev = memList[i]
            if type(ev) == "table" then
                local eh = tonumber(ev.gameHour) or tonumber(ev.createdHour) or 0
                if eh > best then
                    best = eh
                end
            end
        end
    end
    return best
end

local function seedToInt(seed)
    if type(seed) == "number" then
        return math.floor(math.abs(seed))
    end
    if type(seed) == "string" then
        local sum = 0
        for i = 1, #seed do
            sum = sum + string.byte(seed, i)
        end
        return sum
    end
    return 0
end

local function isWalkable(walkCheckFn, cx, cy)
    if type(walkCheckFn) ~= "function" then
        return true
    end
    local ok, res = pcall(walkCheckFn, cx, cy)
    if not ok then
        return false
    end
    return res == true
end

-------------------------------------------------------------------------------
-- Runtime State Snapshot & Restore (for KL_TestRunner isolation)
-------------------------------------------------------------------------------
function Tactics.snapshotRuntimeState()
    local snap = {
        boards = _boards,
        monotonicHour = _monotonicHour,
        envOverride = _envOverride,
    }
    _boards = {}
    _monotonicHour = 0.0
    _envOverride = nil
    return snap
end

function Tactics.restoreRuntimeState(snap)
    if type(snap) ~= "table" then
        return
    end
    _boards = (type(snap.boards) == "table") and snap.boards or {}
    _monotonicHour = tonumber(snap.monotonicHour) or 0.0
    _envOverride = snap.envOverride
end

function Tactics.setEnvironmentOverride(overrideTbl)
    if type(overrideTbl) == "table" then
        _envOverride = overrideTbl
    else
        _envOverride = nil
    end
end

-------------------------------------------------------------------------------
-- Environment Context (diurnal & storm sensing, pcall-guarded, headless-safe)
-------------------------------------------------------------------------------
function Tactics.getEnvironmentContext(ctxOverride)
    local hourOfDay = 12.0
    local windIntensity = 0.0
    local precip = 0.0

    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt then
            if type(gt.getTimeOfDay) == "function" then
                local okH, h = pcall(function() return gt:getTimeOfDay() end)
                if okH and type(h) == "number" then
                    hourOfDay = h % 24
                end
            elseif type(gt.getHour) == "function" then
                local okH, h = pcall(function() return gt:getHour() end)
                if okH and type(h) == "number" then
                    hourOfDay = h % 24
                end
            end
        end
    end

    if type(getClimateManager) == "function" then
        local ok, cm = pcall(getClimateManager)
        if ok and cm then
            if type(cm.getPrecipitationIntensity) == "function" then
                local okP, p = pcall(function() return cm:getPrecipitationIntensity() end)
                if okP and type(p) == "number" then
                    precip = clamp(p, 0, 1)
                end
            end
            if type(cm.getWindIntensity) == "function" then
                local okW, w = pcall(function() return cm:getWindIntensity() end)
                if okW and type(w) == "number" then
                    windIntensity = clamp(w, 0, 1)
                end
            end
        end
    end

    local ov = _envOverride
    if type(ov) == "table" then
        if type(ov.hourOfDay) == "number" then
            hourOfDay = ov.hourOfDay % 24
        end
        if type(ov.windIntensity) == "number" then
            windIntensity = clamp(ov.windIntensity, 0, 1)
        end
        if type(ov.precip) == "number" then
            precip = clamp(ov.precip, 0, 1)
        end
    end

    local c = (type(ctxOverride) == "table") and ctxOverride or nil
    if c then
        if type(c.hourOfDay) == "number" then
            hourOfDay = c.hourOfDay % 24
        end
        if type(c.windIntensity) == "number" then
            windIntensity = clamp(c.windIntensity, 0, 1)
        end
        if type(c.precip) == "number" then
            precip = clamp(c.precip, 0, 1)
        end
    end

    local isNight = (hourOfDay >= 20.0 or hourOfDay < 6.0)
    local isStorm = (precip >= 0.45 or windIntensity >= 0.65 or (precip >= 0.25 and windIntensity >= 0.40))

    if type(ov) == "table" then
        if type(ov.isNight) == "boolean" then
            isNight = ov.isNight
        end
        if type(ov.isStorm) == "boolean" then
            isStorm = ov.isStorm
        end
    end
    if c then
        if type(c.isNight) == "boolean" then
            isNight = c.isNight
        end
        if type(c.isStorm) == "boolean" then
            isStorm = c.isStorm
        end
    end

    return {
        isNight = isNight,
        isStorm = isStorm,
        hourOfDay = round(hourOfDay, 2),
        windIntensity = round(windIntensity, 3),
        precip = round(precip, 3),
    }
end

-------------------------------------------------------------------------------
-- Squad Blackboard Creation & Lookup
-------------------------------------------------------------------------------
local function makeEmptyBoard(enclaveId)
    return {
        enclaveId = enclaveId,
        posture = "CALM",
        squadMorale = 0.75,
        threatCount = 0,
        threatCentroidX = nil,
        threatCentroidY = nil,
        focusTargetX = nil,
        focusTargetY = nil,
        lastContactHour = -100,
        isNight = false,
        isStorm = false,
        roleAssignments = {},
        roleReasons = {},
        recentCasualties = 0,
        lastCasualtyHour = -100,
        lastFallenAgentId = nil,
        lastRaiderContact = false,
        lastUpdateHour = -100,
        roleAssignedHour = {},
    }
end

function Tactics.getSquadBoard(enclaveId)
    if type(enclaveId) ~= "string" or enclaveId == "" then
        return makeEmptyBoard("")
    end
    local board = _boards[enclaveId]
    if not board then
        board = makeEmptyBoard(enclaveId)
        _boards[enclaveId] = board
    end
    return board
end

-------------------------------------------------------------------------------
-- Squad Threat & Casualty Reporting
-------------------------------------------------------------------------------
function Tactics.reportCampThreat(enclaveId, tx, ty, threatCount, isRaider)
    if type(enclaveId) ~= "string" or enclaveId == "" then
        return nil
    end
    local board = Tactics.getSquadBoard(enclaveId)
    local nowHour = getWriteHour()
    local rawCount = tonumber(threatCount)
    local count = (rawCount ~= nil) and math.max(0, math.floor(rawCount)) or 1

    if count == 0 then
        board.threatCount = 0
        board.lastRaiderContact = false
        return board
    end

    local recent = (nowHour - (board.lastContactHour or -100)) <= 0.08
    if type(tx) == "number" and type(ty) == "number" then
        if recent and type(board.threatCentroidX) == "number" and type(board.threatCentroidY) == "number"
            and (board.threatCount or 0) > 0 then
            board.threatCentroidX = round(board.threatCentroidX * 0.35 + tx * 0.65, 2)
            board.threatCentroidY = round(board.threatCentroidY * 0.35 + ty * 0.65, 2)
        else
            board.threatCentroidX = round(tx, 2)
            board.threatCentroidY = round(ty, 2)
        end
        board.focusTargetX = board.threatCentroidX
        board.focusTargetY = board.threatCentroidY
    end

    if recent then
        board.threatCount = math.max(board.threatCount or 0, count)
    else
        board.threatCount = count
    end
    board.lastContactHour = nowHour
    board.lastRaiderContact = (isRaider == true)

    if board.posture ~= "RETREATING" then
        if count >= 2 or isRaider == true then
            board.posture = "ENGAGED"
        elseif board.posture == "CALM" then
            board.posture = "ALERT"
        end
    end

    return board
end

function Tactics.reportSquadCasualty(enclaveId, fallenAgentId, tx, ty)
    if type(enclaveId) ~= "string" or enclaveId == "" then
        return nil
    end
    local board = Tactics.getSquadBoard(enclaveId)
    local nowHour = getWriteHour()

    if (nowHour - (board.lastCasualtyHour or -100)) > 2.0 then
        board.recentCasualties = 0
    end
    board.recentCasualties = (board.recentCasualties or 0) + 1
    board.lastCasualtyHour = nowHour
    board.lastFallenAgentId = fallenAgentId
    board.squadMorale = round(clamp((board.squadMorale or 0.75) - 0.22, 0.05, 1.0), 3)

    if fallenAgentId ~= nil then
        board.roleAssignments[fallenAgentId] = nil
        board.roleReasons[fallenAgentId] = nil
        board.roleAssignedHour[fallenAgentId] = nil
    end

    if type(tx) == "number" and type(ty) == "number" then
        board.threatCentroidX = round(tx, 2)
        board.threatCentroidY = round(ty, 2)
        board.focusTargetX = board.threatCentroidX
        board.focusTargetY = board.threatCentroidY
        board.lastContactHour = nowHour
        board.threatCount = math.max(board.threatCount or 0, 1)
    end

    if board.squadMorale <= 0.28 or board.recentCasualties >= 2 then
        board.posture = "RETREATING"
    elseif board.posture == "CALM" then
        board.posture = "ALERT"
    elseif board.posture == "ALERT" then
        board.posture = "ENGAGED"
    end

    -- Propagate shock to surviving enclave agents when world state is available
    if KL.State and type(KL.State.getRoot) == "function" then
        local okR, root = pcall(KL.State.getRoot)
        if okR and type(root) == "table" and type(root.enclaves) == "table" and type(root.agents) == "table" then
            local enc = root.enclaves[enclaveId]
            if enc and type(enc.memberIds) == "table" then
                for i = 1, #enc.memberIds do
                    local aid = enc.memberIds[i]
                    if aid ~= fallenAgentId then
                        local a = root.agents[aid]
                        if a and type(a.needs) == "table" then
                            a.needs.morale = round(clamp((tonumber(a.needs.morale) or 0.7) - 0.12, 0.05, 1.0), 3)
                            a.needs.fear = round(clamp((tonumber(a.needs.fear) or 0.05) + 0.14, 0.0, 1.0), 3)
                        end
                    end
                end
            end
        end
    end

    return board
end

-------------------------------------------------------------------------------
-- Role Scoring & Hysteresis-Stabilized Squad Role Assignment
-------------------------------------------------------------------------------
local function collectEnclaveAgents(enclave, agents)
    local list = {}
    local seen = {}
    local encId = enclave and enclave.id or nil

    local function pushAgent(a)
        if type(a) ~= "table" then
            return
        end
        local aid = a.id
        if type(aid) ~= "string" or aid == "" or seen[aid] then
            return
        end
        if encId and a.enclaveId and a.enclaveId ~= encId then
            return
        end
        seen[aid] = true
        list[#list + 1] = a
    end

    if type(agents) == "table" then
        if #agents > 0 then
            for i = 1, #agents do
                pushAgent(agents[i])
            end
        else
            if enclave and type(enclave.memberIds) == "table" and #enclave.memberIds > 0 then
                for i = 1, #enclave.memberIds do
                    pushAgent(agents[enclave.memberIds[i]])
                end
            end
            if #list == 0 then
                local keys = sortedKeys(agents)
                for i = 1, #keys do
                    pushAgent(agents[keys[i]])
                end
            end
        end
    elseif KL.State and type(KL.State.getRoot) == "function" then
        local okR, root = pcall(KL.State.getRoot)
        if okR and type(root) == "table" and type(root.agents) == "table" then
            if enclave and type(enclave.memberIds) == "table" then
                for i = 1, #enclave.memberIds do
                    pushAgent(root.agents[enclave.memberIds[i]])
                end
            end
        end
    end

    table.sort(list, function(a, b)
        return tostring(a.id or "") < tostring(b.id or "")
    end)
    return list
end

local function scoreAgentForRole(agent, role, posture, anyAllyInjured, env, board, nowHour)
    local n = (type(agent.needs) == "table") and agent.needs or {}
    local ammo = clamp(n.ammoRatio ~= nil and n.ammoRatio or 0.8, 0, 1)
    local injury = clamp(n.injury or 0, 0, 1)
    local fatigue = clamp(n.fatigue or 0.2, 0, 1)
    local morale = clamp(n.morale ~= nil and n.morale or 0.72, 0, 1)
    local cohesion = clamp(n.squadCohesion ~= nil and n.squadCohesion or 0.8, 0, 1)
    local baseRole = tostring(agent.role or "guard")
    local hasRanged = (agent.hasRanged == true) or (agent.weaponClass == "ranged") or (ammo >= 0.45)

    local s = 0.20
    local reason = "assigned squad role"

    if role == "SUPPRESSOR" then
        s = 0.25 + (ammo * 0.42) + (hasRanged and 0.14 or -0.10) - (injury * 0.25) - (fatigue * 0.12)
        if baseRole == "guard" or baseRole == "engineer" then
            s = s + 0.10
        end
        if posture == "ENGAGED" or posture == "RETREATING" then
            s = s + 0.12
        end
        if ammo < 0.22 then
            s = s - 0.35
        end
        reason = (posture == "RETREATING") and "rearguard covering fire" or "high ammo fire support"
    elseif role == "FLANKER" then
        s = 0.24 + ((1.0 - fatigue) * 0.28) + ((1.0 - injury) * 0.24) + (morale * 0.14)
        if baseRole == "scout" or baseRole == "scavenger" then
            s = s + 0.16
        end
        if posture == "ENGAGED" then
            s = s + 0.14
        elseif posture == "RETREATING" or posture == "CALM" then
            s = s - 0.08
        end
        if injury >= 0.45 then
            s = s - 0.30
        end
        reason = "mobile off-axis flank"
    elseif role == "POINT" then
        s = 0.26 + (morale * 0.24) + (cohesion * 0.20) + ((1.0 - injury) * 0.22) + (ammo * 0.10)
        if baseRole == "guard" then
            s = s + 0.18
        end
        if posture == "ENGAGED" or posture == "ALERT" then
            s = s + 0.10
        end
        if injury >= 0.50 then
            s = s - 0.30
        end
        reason = (posture == "ENGAGED") and "frontline anchor" or "perimeter lead"
    elseif role == "MEDIC_SUPPORT" then
        s = 0.30 + (cohesion * 0.22) + ((1.0 - injury) * 0.16)
        if baseRole == "trader" or baseRole == "engineer" then
            s = s + 0.18
        end
        if anyAllyInjured then
            s = s + 0.36
            reason = "covering injured ally"
        elseif posture == "RETREATING" then
            s = s + 0.24
            reason = "rally and casualty cover"
        else
            reason = "camp support and aid"
        end
        if ammo < 0.25 then
            s = s + 0.12
        end
    elseif role == "LOOKOUT" then
        s = 0.34 + ((1.0 - injury) * 0.12) + (fatigue * 0.12) + (morale * 0.08)
        if baseRole == "scout" or baseRole == "trader" then
            s = s + 0.16
        end
        if posture == "CALM" or posture == "ALERT" then
            s = s + 0.16
        elseif posture == "ENGAGED" then
            s = s + 0.06
        end
        if env and (env.isNight or env.isStorm) then
            s = s + 0.18
            reason = env.isStorm and "storm perimeter watch" or "night perimeter watch"
        else
            reason = (posture == "ENGAGED") and "rear security watch" or "perimeter overwatch"
        end
    end

    -- Hysteresis / stability bonus so roles do not thrash every tick
    local prevRole = board and board.roleAssignments and board.roleAssignments[agent.id] or nil
    if prevRole == role then
        s = s + ROLE_HYSTERESIS_BONUS
        local lastAssigned = board.roleAssignedHour and board.roleAssignedHour[agent.id] or -100
        if (nowHour - lastAssigned) < ROLE_RECENT_LOCK_HOURS then
            s = s + ROLE_RECENT_LOCK_BONUS
        end
    end

    return s, reason
end

-------------------------------------------------------------------------------
-- Squad Blackboard Update
-------------------------------------------------------------------------------
function Tactics.updateSquadBoard(enclave, agents, ctx)
    if type(enclave) ~= "table" then
        return makeEmptyBoard("")
    end
    local encId = tostring(enclave.id or "")
    local board = Tactics.getSquadBoard(encId)
    local c = (type(ctx) == "table") and ctx or {}
    local nowHour = getWriteHour(c.nowHour or c.gameHour)

    local env = Tactics.getEnvironmentContext(c)
    board.isNight = env.isNight
    board.isStorm = env.isStorm

    local squad = collectEnclaveAgents(enclave, agents)
    local squadSize = math.max(1, #squad)

    -- 1. Threat count & centroid aggregation
    local threatCount = nil
    local centroidX, centroidY = nil, nil
    local raiderSeen = (c.isRaider == true)

    if type(c.threats) == "table" and #c.threats > 0 then
        local sumX, sumY, valid = 0, 0, 0
        for i = 1, #c.threats do
            local t = c.threats[i]
            if type(t) == "table" then
                local tx = tonumber(t.x)
                local ty = tonumber(t.y)
                if tx and ty then
                    sumX = sumX + tx
                    sumY = sumY + ty
                    valid = valid + 1
                end
                if t.isRaider == true then
                    raiderSeen = true
                end
            end
        end
        threatCount = #c.threats
        if valid > 0 then
            centroidX = sumX / valid
            centroidY = sumY / valid
        end
    elseif type(c.threatCount) == "number" then
        threatCount = math.max(0, math.floor(c.threatCount))
        centroidX = tonumber(c.threatX) or tonumber(c.threatCentroidX)
        centroidY = tonumber(c.threatY) or tonumber(c.threatCentroidY)
    elseif (tonumber(c.threatLevel) or 0) >= 0.35 then
        threatCount = math.max(1, math.floor((tonumber(c.threatLevel) or 0) * 4))
        centroidX = tonumber(c.threatX)
        centroidY = tonumber(c.threatY)
    end

    if threatCount ~= nil and threatCount > 0 then
        board.threatCount = threatCount
        board.threatCentroidX = round(centroidX or enclave.x or 0, 2)
        board.threatCentroidY = round(centroidY or enclave.y or 0, 2)
        board.focusTargetX = board.threatCentroidX
        board.focusTargetY = board.threatCentroidY
        board.lastContactHour = nowHour
        board.lastRaiderContact = raiderSeen
    elseif threatCount == 0 or (nowHour - (board.lastContactHour or -100)) > 0.50 then
        board.threatCount = 0
        board.threatCentroidX = nil
        board.threatCentroidY = nil
        board.focusTargetX = round(enclave.x or 0, 2)
        board.focusTargetY = round(enclave.y or 0, 2)
        board.lastRaiderContact = false
    end

    -- 2. Squad morale calculation (injuries, ammo, casualties, night/storm, threat ratio)
    local sumMorale, sumInjury, sumAmmo, sumFear = 0, 0, 0, 0
    local injuredCount = 0
    for i = 1, #squad do
        local n = (type(squad[i].needs) == "table") and squad[i].needs or {}
        local m = clamp(n.morale ~= nil and n.morale or 0.72, 0, 1)
        local inj = clamp(n.injury or 0, 0, 1)
        local am = clamp(n.ammoRatio ~= nil and n.ammoRatio or 0.8, 0, 1)
        local fr = clamp(n.fear or 0.05, 0, 1)
        sumMorale = sumMorale + m
        sumInjury = sumInjury + inj
        sumAmmo = sumAmmo + am
        sumFear = sumFear + fr
        if inj >= 0.30 then
            injuredCount = injuredCount + 1
        end
    end

    local avgMorale = (#squad > 0) and (sumMorale / #squad) or 0.72
    local avgInjury = (#squad > 0) and (sumInjury / #squad) or 0.0
    local avgAmmo = (#squad > 0) and (sumAmmo / #squad) or 0.80
    local avgFear = (#squad > 0) and (sumFear / #squad) or 0.05

    local casualtyPenalty = 0.0
    if (nowHour - (board.lastCasualtyHour or -100)) <= 2.0 then
        casualtyPenalty = math.min(0.45, (board.recentCasualties or 0) * 0.18)
    else
        board.recentCasualties = 0
    end

    local threatRatio = (board.threatCount or 0) / squadSize
    local threatPressure = clamp(threatRatio * 0.12, 0, 0.30)
    local envPenalty = (env.isNight and 0.06 or 0) + (env.isStorm and 0.08 or 0)
    local ammoPenalty = clamp((0.50 - avgAmmo) * 0.25, 0, 0.15)
    local injuryPenalty = avgInjury * 0.32
    local fortBonus = clamp((tonumber(enclave.fortificationLevel) or 0.45) * 0.10, 0, 0.10)

    local computedMorale = clamp(
        avgMorale + fortBonus - injuryPenalty - ammoPenalty - casualtyPenalty
            - envPenalty - threatPressure - (avgFear * 0.12),
        0.05,
        1.0
    )
    if (nowHour - (board.lastCasualtyHour or -100)) <= 0.15 and type(board.squadMorale) == "number" then
        computedMorale = math.min(computedMorale, board.squadMorale)
    end
    board.squadMorale = round(computedMorale, 3)

    -- 3. Live posture computation with hysteresis
    local hordeHeat = tonumber(c.hordeHeat) or 0
    local threatLevel = tonumber(c.threatLevel) or 0
    local hostileNear = (c.hostilePlayerNear == true)
    local hasActiveThreat = (board.threatCount or 0) > 0 or threatLevel >= 0.40 or hostileNear
    local recentContact = (nowHour - (board.lastContactHour or -100)) <= 0.50
    local severeThreatRatio = (threatRatio >= 2.5)

    local prevPosture = board.posture or "CALM"
    local newPosture = "CALM"

    if board.squadMorale <= 0.26
        or (avgInjury >= 0.65 and hasActiveThreat)
        or (board.squadMorale <= 0.34 and severeThreatRatio)
        or (prevPosture == "RETREATING" and board.squadMorale < 0.36 and (hasActiveThreat or recentContact)) then
        newPosture = "RETREATING"
    elseif ((board.threatCount or 0) >= 1 and (hasActiveThreat or (nowHour - (board.lastContactHour or -100)) <= 0.20))
        or threatLevel >= 0.55
        or hostileNear then
        newPosture = "ENGAGED"
    elseif recentContact
        or hordeHeat >= 24
        or threatLevel >= 0.20
        or (env.isNight and env.isStorm)
        or (board.recentCasualties or 0) > 0
        or (prevPosture == "ENGAGED" and (nowHour - (board.lastContactHour or -100)) <= 0.65) then
        newPosture = "ALERT"
    else
        newPosture = "CALM"
    end
    board.posture = newPosture

    -- 4. Balanced role assignment with hysteresis
    local roleCounts = {}
    for i = 1, #Tactics.ROLES do
        roleCounts[Tactics.ROLES[i]] = 0
    end

    local assigned = {}
    local assignedReasons = {}
    local activeIds = {}

    -- Priority pass: if an ally is injured and squad >= 2, pick best MEDIC_SUPPORT first
    if injuredCount > 0 and #squad >= 2 then
        local bestMedic = nil
        local bestScore = -999
        local bestReason = "covering injured ally"
        for i = 1, #squad do
            local a = squad[i]
            local inj = (type(a.needs) == "table" and tonumber(a.needs.injury)) or 0
            -- Prefer an agent who is not the only severely injured person
            if inj < 0.65 then
                local sc, rs = scoreAgentForRole(a, "MEDIC_SUPPORT", newPosture, true, env, board, nowHour)
                if sc > bestScore then
                    bestScore = sc
                    bestMedic = a
                    bestReason = rs
                end
            end
        end
        if bestMedic then
            assigned[bestMedic.id] = "MEDIC_SUPPORT"
            assignedReasons[bestMedic.id] = bestReason
            roleCounts["MEDIC_SUPPORT"] = 1
        end
    end

    for i = 1, #squad do
        local a = squad[i]
        activeIds[a.id] = true
        if not assigned[a.id] then
            local anyOtherInjured = (injuredCount > 1)
                or (injuredCount == 1 and (((type(a.needs) == "table" and tonumber(a.needs.injury)) or 0) < 0.30))
            local bestRole = "LOOKOUT"
            local bestScore = -999
            local bestReason = "perimeter overwatch"

            for rIdx = 1, #Tactics.ROLES do
                local rName = Tactics.ROLES[rIdx]
                local sc, rs = scoreAgentForRole(a, rName, newPosture, anyOtherInjured, env, board, nowHour)
                -- Encourage diverse squad roles across larger squads
                local dupPenalty = (roleCounts[rName] or 0) * 0.38
                sc = sc - dupPenalty
                if sc > bestScore then
                    bestScore = sc
                    bestRole = rName
                    bestReason = rs
                end
            end

            assigned[a.id] = bestRole
            assignedReasons[a.id] = bestReason
            roleCounts[bestRole] = (roleCounts[bestRole] or 0) + 1
        end
    end

    -- Commit assignments & track timestamp only on actual role transitions
    if #squad > 0 then
        local prevAssign = board.roleAssignments or {}
        local newAssign = {}
        local newReasons = {}
        local newHours = {}
        for i = 1, #squad do
            local a = squad[i]
            local aid = a.id
            local chosen = assigned[aid] or "LOOKOUT"
            local reason = assignedReasons[aid] or "perimeter overwatch"
            newAssign[aid] = chosen
            newReasons[aid] = reason
            if prevAssign[aid] == chosen and board.roleAssignedHour and board.roleAssignedHour[aid] ~= nil then
                newHours[aid] = board.roleAssignedHour[aid]
            else
                newHours[aid] = nowHour
            end
            a.tacticalRole = chosen
            if not a.tacticalReason or a.tacticalReason == "" then
                a.tacticalReason = reason
            end
        end
        board.roleAssignments = newAssign
        board.roleReasons = newReasons
        board.roleAssignedHour = newHours
    end

    board.lastUpdateHour = nowHour
    return board
end

function Tactics.getAgentTacticalRole(agent, enclave)
    if type(agent) ~= "table" then
        return "LOOKOUT", nil
    end
    local encId = (type(enclave) == "table" and enclave.id) or agent.enclaveId or ""
    local board = Tactics.getSquadBoard(encId)
    local aid = agent.id

    if aid and board.roleAssignments[aid] and Tactics.VALID_ROLES[board.roleAssignments[aid]] then
        return board.roleAssignments[aid], board
    end

    -- Lazily initialize squad board if enclave is available and board is empty
    if type(enclave) == "table" and board.lastUpdateHour < 0 then
        Tactics.updateSquadBoard(enclave, nil, nil)
        if aid and board.roleAssignments[aid] then
            return board.roleAssignments[aid], board
        end
    end

    -- Fallback single-agent role inference
    local baseRole = tostring(agent.role or "guard")
    local n = (type(agent.needs) == "table") and agent.needs or {}
    local ammo = clamp(n.ammoRatio ~= nil and n.ammoRatio or 0.8, 0, 1)
    local fallback = "LOOKOUT"
    local reason = "perimeter overwatch"
    if baseRole == "guard" then
        fallback = (ammo >= 0.45) and "POINT" or "LOOKOUT"
        reason = (fallback == "POINT") and "perimeter lead" or "low ammo overwatch"
    elseif baseRole == "scout" or baseRole == "scavenger" then
        fallback = "FLANKER"
        reason = "mobile off-axis flank"
    elseif baseRole == "engineer" then
        fallback = (ammo >= 0.45) and "SUPPRESSOR" or "MEDIC_SUPPORT"
        reason = (fallback == "SUPPRESSOR") and "high ammo fire support" or "camp support and aid"
    elseif baseRole == "trader" then
        fallback = "MEDIC_SUPPORT"
        reason = "camp support and aid"
    end

    if aid then
        board.roleAssignments[aid] = fallback
        board.roleReasons[aid] = reason
        board.roleAssignedHour[aid] = getReadHour(nil, nil)
    end
    agent.tacticalRole = fallback
    return fallback, board
end

-------------------------------------------------------------------------------
-- Episodic Camp Memory (bounded to 16 events, time-decayed summaries)
-------------------------------------------------------------------------------
function Tactics.recordMemoryEvent(enclave, kind, actorId, severity, meta)
    if type(enclave) ~= "table" or type(kind) ~= "string" or kind == "" then
        return false, nil
    end
    if type(enclave.episodicMemory) ~= "table" then
        enclave.episodicMemory = {}
    end

    local m = (type(meta) == "table") and meta or {}
    local nowHour = getWriteHour(m.gameHour or m.createdHour or m.nowHour)
    local actor = (type(actorId) == "string" and actorId ~= "") and actorId or "local_player"

    local profile = Tactics.MEMORY_PROFILES[kind]
    local rawSev = tonumber(severity)
    local sev = clamp((rawSev ~= nil) and math.abs(rawSev) or 1.0, 0.1, 5.0)

    local polarity = "gratitude"
    local baseWeight = 15.0
    local label = kind
    if profile then
        polarity = profile.polarity
        baseWeight = profile.baseWeight
        label = profile.label
    elseif rawSev ~= nil and rawSev < 0 then
        polarity = "suspicion"
    end

    -- Prune expired events by game hours
    local mem = enclave.episodicMemory
    for i = #mem, 1, -1 do
        local ev = mem[i]
        if type(ev) ~= "table" then
            table.remove(mem, i)
        else
            local evHour = tonumber(ev.gameHour) or tonumber(ev.createdHour) or 0
            if (nowHour - evHour) > Tactics.MEMORY_MAX_AGE_HOURS then
                table.remove(mem, i)
            end
        end
    end

    local record = {
        kind = kind,
        actorId = actor,
        polarity = polarity,
        severity = round(sev, 3),
        weight = round(baseWeight * sev, 2),
        createdHour = round(nowHour, 4),
        gameHour = round(nowHour, 4),
        label = label,
        x = tonumber(m.x),
        y = tonumber(m.y),
        note = (type(m.note) == "string") and m.note or nil,
    }

    mem[#mem + 1] = record
    while #mem > Tactics.MEMORY_MAX_EVENTS do
        table.remove(mem, 1)
    end

    return true, record
end

function Tactics.getMemorySummary(enclave, playerId, nowHourOpt)
    local empty = {
        gratitude = 0,
        suspicion = 0,
        recentDeed = nil,
        recentDeedAgeHours = nil,
        count = 0,
    }
    if type(enclave) ~= "table" or type(enclave.episodicMemory) ~= "table" then
        return empty
    end

    local mem = enclave.episodicMemory
    if #mem == 0 then
        return empty
    end

    local pid = (type(playerId) == "string" and playerId ~= "") and playerId or "local_player"
    local nowHour = getReadHour(nowHourOpt, mem)

    local gratitude = 0.0
    local suspicion = 0.0
    local count = 0
    local recentDeed = nil
    local recentAge = nil

    for i = 1, #mem do
        local ev = mem[i]
        if type(ev) == "table" and (ev.actorId == pid or ev.actorId == "*") then
            local evHour = tonumber(ev.gameHour) or tonumber(ev.createdHour) or 0
            local age = math.max(0.0, nowHour - evHour)
            if age <= Tactics.MEMORY_MAX_AGE_HOURS then
                local profile = Tactics.MEMORY_PROFILES[ev.kind]
                local halfLife = (profile and profile.halfLifeHours) or Tactics.MEMORY_DEFAULT_HALF_LIFE_HOURS
                local decay = 0.5 ^ (age / halfLife)
                local w = tonumber(ev.weight) or ((profile and profile.baseWeight or 15.0) * (tonumber(ev.severity) or 1.0))
                local contrib = w * decay

                local pol = ev.polarity or (profile and profile.polarity) or "gratitude"
                if pol == "gratitude" then
                    gratitude = gratitude + contrib
                else
                    suspicion = suspicion + contrib
                end

                count = count + 1
                if recentAge == nil or age <= recentAge then
                    recentAge = age
                    recentDeed = ev.kind
                end
            end
        end
    end

    local normGrat = (gratitude > 0) and (100.0 * gratitude / (gratitude + 80.0)) or 0.0
    local normSusp = (suspicion > 0) and (100.0 * suspicion / (suspicion + 80.0)) or 0.0

    return {
        gratitude = round(clamp(normGrat, 0, 100), 2),
        suspicion = round(clamp(normSusp, 0, 100), 2),
        recentDeed = recentDeed,
        recentDeedAgeHours = (recentAge ~= nil) and round(recentAge, 3) or nil,
        count = count,
    }
end

-------------------------------------------------------------------------------
-- Tactical Movement Geometry
-------------------------------------------------------------------------------
local KITE_ANGLES_DEG = { 0, 30, -30, 60, -60, 90, -90 }

function Tactics.computeKitePoint(ax, ay, threatX, threatY, desiredDist, walkCheckFn)
    local x0 = tonumber(ax) or 0
    local y0 = tonumber(ay) or 0
    local tx = tonumber(threatX) or x0
    local ty = tonumber(threatY) or y0
    local dist = math.max(1.0, tonumber(desiredDist) or 8.0)

    local dx = x0 - tx
    local dy = y0 - ty
    local curDist = math.sqrt(dx * dx + dy * dy)
    local baseAngle = (curDist > 0.001) and safeAtan2(dy, dx) or 0.0

    for i = 1, #KITE_ANGLES_DEG do
        local deg = KITE_ANGLES_DEG[i]
        local ang = baseAngle + (deg * DEG_TO_RAD)
        local cx = round(x0 + math.cos(ang) * dist, 2)
        local cy = round(y0 + math.sin(ang) * dist, 2)
        if isWalkable(walkCheckFn, cx, cy) then
            return cx, cy, deg
        end
    end

    -- Half-step fallback if full kite distance is blocked in all 7 arcs
    local halfDist = math.max(1.0, dist * 0.5)
    for i = 1, #KITE_ANGLES_DEG do
        local deg = KITE_ANGLES_DEG[i]
        local ang = baseAngle + (deg * DEG_TO_RAD)
        local cx = round(x0 + math.cos(ang) * halfDist, 2)
        local cy = round(y0 + math.sin(ang) * halfDist, 2)
        if isWalkable(walkCheckFn, cx, cy) then
            return cx, cy, deg
        end
    end

    return round(x0, 2), round(y0, 2), 0
end

function Tactics.computeFlankPoint(ax, ay, targetX, targetY, slotSeed, desiredDist, walkCheckFn)
    local x0 = tonumber(ax) or 0
    local y0 = tonumber(ay) or 0
    local tx = tonumber(targetX) or x0
    local ty = tonumber(targetY) or y0
    local radius = math.max(2.0, tonumber(desiredDist) or 8.0)

    local vx = x0 - tx
    local vy = y0 - ty
    local curDist = math.sqrt(vx * vx + vy * vy)
    local baseAngle = (curDist > 0.001) and safeAtan2(vy, vx) or 0.0

    local seedInt = seedToInt(slotSeed)
    local primarySign = ((seedInt % 2) == 0) and 1 or -1

    local candidates = {
        primarySign * 65,
        primarySign * 55,
        primarySign * 75,
        -primarySign * 65,
        -primarySign * 55,
        -primarySign * 75,
        primarySign * 90,
        -primarySign * 90,
    }

    for i = 1, #candidates do
        local deg = candidates[i]
        local ang = baseAngle + (deg * DEG_TO_RAD)
        local cx = round(tx + math.cos(ang) * radius, 2)
        local cy = round(ty + math.sin(ang) * radius, 2)
        if isWalkable(walkCheckFn, cx, cy) then
            return cx, cy, deg
        end
    end

    -- Tighter radius fallback if outer flank ring is obstructed
    local innerRadius = math.max(2.0, radius * 0.65)
    for i = 1, #candidates do
        local deg = candidates[i]
        local ang = baseAngle + (deg * DEG_TO_RAD)
        local cx = round(tx + math.cos(ang) * innerRadius, 2)
        local cy = round(ty + math.sin(ang) * innerRadius, 2)
        if isWalkable(walkCheckFn, cx, cy) then
            return cx, cy, deg
        end
    end

    return round(x0, 2), round(y0, 2), 0
end

function Tactics.computePerimeterArcPoint(centerX, centerY, slotIndex, totalSlots, radius, threatAngle)
    local cx = tonumber(centerX) or 0
    local cy = tonumber(centerY) or 0
    local total = math.max(1, math.floor(tonumber(totalSlots) or 1))
    local idx = clamp(math.floor(tonumber(slotIndex) or 1), 1, total)
    local r = math.max(1.0, tonumber(radius) or 10.0)

    local angle
    if type(threatAngle) == "number" then
        if total == 1 then
            angle = threatAngle
        else
            local span = math.min(math.pi * 1.1, (total - 1) * (math.pi / 4.5))
            local frac = ((idx - 1) / (total - 1)) - 0.5
            angle = threatAngle + (frac * span)
        end
    else
        angle = ((idx - 1) / total) * (2.0 * math.pi)
    end

    local px = round(cx + math.cos(angle) * r, 2)
    local py = round(cy + math.sin(angle) * r, 2)
    return px, py
end

function Tactics.selectBestCoverPosition(ax, ay, threatX, threatY, coverPositions, occupiedList)
    if type(coverPositions) ~= "table" or #coverPositions == 0 then
        return nil, nil
    end
    local tx = tonumber(threatX)
    local ty = tonumber(threatY)
    if tx == nil or ty == nil then
        return nil, nil
    end

    local x0 = tonumber(ax) or tx
    local y0 = tonumber(ay) or ty
    local bestEntry = nil
    local bestScore = nil
    local bestTravel = nil

    for i = 1, #coverPositions do
        local entry = coverPositions[i]
        if type(entry) == "table" then
            local cx = tonumber(entry.x)
            local cy = tonumber(entry.y)
            if cx ~= nil and cy ~= nil then
                local occupied = false
                if type(occupiedList) == "table" then
                    for j = 1, #occupiedList do
                        local occ = occupiedList[j]
                        if type(occ) == "table" then
                            local ox = tonumber(occ.x) or tonumber(occ[1])
                            local oy = tonumber(occ.y) or tonumber(occ[2])
                            if ox ~= nil and oy ~= nil and dist2D(cx, cy, ox, oy) < 1.8 then
                                occupied = true
                                break
                            end
                        end
                    end
                end

                if not occupied then
                    local tvx = tx - cx
                    local tvy = ty - cy
                    local td = math.sqrt(tvx * tvx + tvy * tvy)
                    if td >= 2.0 then
                        local nx = tonumber(entry.nx)
                        local ny = tonumber(entry.ny)
                        if (nx == nil or ny == nil) or (nx == 0 and ny == 0) then
                            local covX = tonumber(entry.coverX)
                            local covY = tonumber(entry.coverY)
                            if covX ~= nil and covY ~= nil then
                                nx = covX - cx
                                ny = covY - cy
                            else
                                nx, ny = 0, 0
                            end
                        end
                        local nLen = math.sqrt(nx * nx + ny * ny)
                        if nLen > 0.001 then
                            nx = nx / nLen
                            ny = ny / nLen
                            local dot = ((tvx / td) * nx) + ((tvy / td) * ny)
                            if dot > 0.05 then
                                local travel = dist2D(x0, y0, cx, cy)
                                local alignScore = dot * 3.0
                                local standoffScore
                                if td >= 3.5 and td <= 12.0 then
                                    standoffScore = 1.5
                                elseif td > 12.0 then
                                    standoffScore = 1.5 - (td - 12.0) * 0.12
                                else
                                    standoffScore = -1.5 - (3.5 - td) * 1.2
                                end
                                local score = round(alignScore + standoffScore - (travel * 0.22), 3)
                                if bestScore == nil or score > bestScore
                                    or (score == bestScore and travel < bestTravel) then
                                    bestEntry = entry
                                    bestScore = score
                                    bestTravel = travel
                                end
                            end
                        end
                    end
                end
            end
        end
    end

    if not bestEntry then
        return nil, nil
    end
    return bestEntry, bestScore
end

return Tactics
