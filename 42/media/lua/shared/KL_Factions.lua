-- KL_Factions.lua
-- Data-driven symmetric faction relationship matrix, provocation tracking,
-- and zombie-as-faction compatibility layer for Knox Legacy.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.Factions = KnoxLegacy.Factions or {}

local KL = KnoxLegacy
local Factions = KL.Factions

Factions.MIN_SCORE = -100
Factions.MAX_SCORE = 100
Factions.HOSTILE_MAX = -31
Factions.NEUTRAL_MIN = -30
Factions.NEUTRAL_MAX = 30
Factions.FRIENDLY_MIN = 31
Factions.ALLIED_MIN = 66

Factions.DEFAULT_PROVOCATION_DELTA = -25
Factions.DEFAULT_PROVOCATION_WINDOW_HOURS = 0.5

Factions.DEFAULT_FACTIONS = {
    PLAYER = {
        id = "PLAYER",
        label = "Survivors (Player)",
        isLiving = true,
    },
    TECHNOCRAT = {
        id = "TECHNOCRAT",
        label = "Technocrats",
        isLiving = true,
    },
    SCAVENGER = {
        id = "SCAVENGER",
        label = "Scavengers",
        isLiving = true,
    },
    HOARDER = {
        id = "HOARDER",
        label = "Hoarders",
        isLiving = true,
    },
    RAIDER = {
        id = "RAIDER",
        label = "Raiders",
        isLiving = true,
    },
    ZOMBIES = {
        id = "ZOMBIES",
        label = "Infected",
        isLiving = false,
        defaultAgainstLiving = -100,
    },
}

-- Canonical default symmetric pair scores (keys are alphabetically sorted A::B)
Factions.DEFAULT_RELATIONS = {
    ["HOARDER::PLAYER"]      = -20,
    ["HOARDER::RAIDER"]      = -85,
    ["HOARDER::SCAVENGER"]   = -45,
    ["HOARDER::TECHNOCRAT"]  = -55,
    ["HOARDER::ZOMBIES"]     = -100,
    ["PLAYER::RAIDER"]       = -85,
    ["PLAYER::SCAVENGER"]    = 5,
    ["PLAYER::TECHNOCRAT"]   = 10,
    ["PLAYER::ZOMBIES"]      = -100,
    ["RAIDER::SCAVENGER"]    = -85,
    ["RAIDER::TECHNOCRAT"]   = -85,
    ["RAIDER::ZOMBIES"]      = -100,
    ["SCAVENGER::TECHNOCRAT"]= 45,
    ["SCAVENGER::ZOMBIES"]   = -100,
    ["TECHNOCRAT::ZOMBIES"]  = -100,
}

local _fallbackRoot = {}

local function clampScore(val)
    local n = tonumber(val) or 0
    if n < Factions.MIN_SCORE then
        return Factions.MIN_SCORE
    end
    if n > Factions.MAX_SCORE then
        return Factions.MAX_SCORE
    end
    return n
end

local function normalizeFactionId(id)
    if type(id) ~= "string" then
        return nil
    end
    local trimmed = string.match(id, "^%s*(.-)%s*$")
    if not trimmed or trimmed == "" then
        return nil
    end
    return string.upper(trimmed)
end

local function makePairKey(factionA, factionB)
    local fa = normalizeFactionId(factionA)
    local fb = normalizeFactionId(factionB)
    if not fa or not fb then
        return nil, nil, nil
    end
    if fa <= fb then
        return fa .. "::" .. fb, fa, fb
    end
    return fb .. "::" .. fa, fb, fa
end

local function getSortedKeys(tbl)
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
    table.sort(keys, function(a, b)
        return tostring(a) < tostring(b)
    end)
    return keys
end

local function getCurrentHours()
    if KL.Util and type(KL.Util.getGameHours) == "function" then
        local hrs = KL.Util.getGameHours()
        if type(hrs) == "number" then
            return hrs
        end
    end
    return 0
end

local function resolveRoot(root)
    if type(root) == "table" then
        return root
    end
    if KL.State and type(KL.State.getRoot) == "function" then
        local r = KL.State.getRoot()
        if type(r) == "table" then
            return r
        end
    end
    return _fallbackRoot
end

local function copyFactionDef(fid, src, existing)
    local base = (type(existing) == "table") and existing or {}
    local out = {
        id = fid,
        label = base.label or fid,
        isLiving = (base.isLiving ~= false),
    }
    if base.defaultAgainstLiving ~= nil then
        out.defaultAgainstLiving = clampScore(base.defaultAgainstLiving)
    end
    if type(src) == "table" then
        if type(src.label) == "string" and src.label ~= "" then
            out.label = src.label
        end
        if src.isLiving ~= nil then
            out.isLiving = (src.isLiving ~= false)
        end
        if src.defaultAgainstLiving ~= nil then
            out.defaultAgainstLiving = clampScore(src.defaultAgainstLiving)
        end
        for k, v in pairs(src) do
            if k ~= "id" and k ~= "label" and k ~= "isLiving" and k ~= "defaultAgainstLiving" then
                local vt = type(v)
                if vt == "string" or vt == "number" or vt == "boolean" then
                    out[k] = v
                end
            end
        end
    end
    return out
end

local function isFactionLiving(fid, factionsMap)
    if fid == "ZOMBIES" then
        return false
    end
    local def = (type(factionsMap) == "table") and factionsMap[fid] or Factions.DEFAULT_FACTIONS[fid]
    if type(def) == "table" and def.isLiving ~= nil then
        return def.isLiving ~= false
    end
    return true
end

local function getDefaultPairScore(fa, fb, factionsMap)
    if fa == fb then
        return Factions.MAX_SCORE
    end
    local key = makePairKey(fa, fb)
    if key and Factions.DEFAULT_RELATIONS[key] ~= nil then
        return clampScore(Factions.DEFAULT_RELATIONS[key])
    end
    local defA = (type(factionsMap) == "table") and factionsMap[fa] or Factions.DEFAULT_FACTIONS[fa]
    local defB = (type(factionsMap) == "table") and factionsMap[fb] or Factions.DEFAULT_FACTIONS[fb]
    local livingA = isFactionLiving(fa, factionsMap)
    local livingB = isFactionLiving(fb, factionsMap)
    if fa == "ZOMBIES" and livingB then
        local zScore = (type(defA) == "table" and defA.defaultAgainstLiving ~= nil)
            and defA.defaultAgainstLiving or -100
        return clampScore(zScore)
    end
    if fb == "ZOMBIES" and livingA then
        local zScore = (type(defB) == "table" and defB.defaultAgainstLiving ~= nil)
            and defB.defaultAgainstLiving or -100
        return clampScore(zScore)
    end
    if type(defA) == "table" and defA.defaultAgainstLiving ~= nil and livingB then
        return clampScore(defA.defaultAgainstLiving)
    end
    if type(defB) == "table" and defB.defaultAgainstLiving ~= nil and livingA then
        return clampScore(defB.defaultAgainstLiving)
    end
    return 0
end

local function populateZombieHostilityFor(matrix, fid)
    if not matrix or not fid or fid == "ZOMBIES" then
        return
    end
    local def = matrix.factions[fid]
    if type(def) == "table" and def.isLiving == false then
        return
    end
    local key = makePairKey(fid, "ZOMBIES")
    if key and matrix.relations[key] == nil then
        local zDef = matrix.factions.ZOMBIES or Factions.DEFAULT_FACTIONS.ZOMBIES
        local zScore = (type(zDef) == "table" and zDef.defaultAgainstLiving ~= nil)
            and zDef.defaultAgainstLiving or -100
        matrix.relations[key] = clampScore(zScore)
    end
end

function Factions.makePairKey(factionA, factionB)
    local key = makePairKey(factionA, factionB)
    return key
end

function Factions.ensureMatrix(root)
    local target = resolveRoot(root)
    if type(target.factionMatrix) ~= "table" then
        target.factionMatrix = {
            factions = {},
            relations = {},
            provocations = {},
        }
    end
    local matrix = target.factionMatrix
    if type(matrix.factions) ~= "table" then
        matrix.factions = {}
    end
    if type(matrix.relations) ~= "table" then
        matrix.relations = {}
    end
    if type(matrix.provocations) ~= "table" then
        matrix.provocations = {}
    end

    -- Ensure all default factions exist without overwriting custom fields
    local defIds = getSortedKeys(Factions.DEFAULT_FACTIONS)
    for i = 1, #defIds do
        local fid = defIds[i]
        local existing = matrix.factions[fid]
        if type(existing) ~= "table" then
            matrix.factions[fid] = copyFactionDef(fid, Factions.DEFAULT_FACTIONS[fid], nil)
        else
            existing.id = fid
            if type(existing.label) ~= "string" or existing.label == "" then
                existing.label = Factions.DEFAULT_FACTIONS[fid].label
            end
            if existing.isLiving == nil then
                existing.isLiving = (Factions.DEFAULT_FACTIONS[fid].isLiving ~= false)
            end
            if fid == "ZOMBIES" and existing.defaultAgainstLiving == nil then
                existing.defaultAgainstLiving = Factions.DEFAULT_FACTIONS.ZOMBIES.defaultAgainstLiving
            end
        end
    end

    -- Reconcile default symmetric pair scores only when not already set
    local relKeys = getSortedKeys(Factions.DEFAULT_RELATIONS)
    for i = 1, #relKeys do
        local rk = relKeys[i]
        if matrix.relations[rk] == nil then
            matrix.relations[rk] = clampScore(Factions.DEFAULT_RELATIONS[rk])
        else
            matrix.relations[rk] = clampScore(matrix.relations[rk])
        end
    end

    -- Ensure any registered living faction has default ZOMBIES hostility if unset
    local allIds = getSortedKeys(matrix.factions)
    for i = 1, #allIds do
        populateZombieHostilityFor(matrix, allIds[i])
    end

    return matrix
end

function Factions.registerFaction(factionId, def)
    local fid = normalizeFactionId(factionId)
    if not fid then
        return nil
    end
    local matrix = Factions.ensureMatrix()
    local existing = matrix.factions[fid]
    local entry = copyFactionDef(fid, def, existing)
    matrix.factions[fid] = entry

    if fid == "ZOMBIES" then
        local allIds = getSortedKeys(matrix.factions)
        for i = 1, #allIds do
            populateZombieHostilityFor(matrix, allIds[i])
        end
    elseif entry.isLiving ~= false then
        populateZombieHostilityFor(matrix, fid)
    end

    if KL.Log and type(KL.Log.info) == "function" then
        KL.Log.info("FACTIONS", "Registered faction " .. fid .. " (" .. tostring(entry.label) .. ").")
    end
    return entry
end

function Factions.getFactionIds()
    local matrix = Factions.ensureMatrix()
    return getSortedKeys(matrix.factions)
end

function Factions.getFactionDef(factionId)
    local fid = normalizeFactionId(factionId)
    if not fid then
        return nil
    end
    local matrix = Factions.ensureMatrix()
    return matrix.factions[fid]
end

function Factions.scoreToState(score)
    local s = clampScore(score)
    if s <= Factions.HOSTILE_MAX then
        return "HOSTILE"
    elseif s < Factions.FRIENDLY_MIN then
        return "NEUTRAL"
    elseif s < Factions.ALLIED_MIN then
        return "FRIENDLY"
    end
    return "ALLIED"
end

function Factions.getFactionRelation(factionA, factionB)
    local key, fa, fb = makePairKey(factionA, factionB)
    if not key then
        return 0
    end
    if fa == fb then
        return Factions.MAX_SCORE
    end
    local matrix = Factions.ensureMatrix()
    local stored = matrix.relations[key]
    if stored ~= nil then
        return clampScore(stored)
    end
    return getDefaultPairScore(fa, fb, matrix.factions)
end

function Factions.getFactionState(factionA, factionB)
    local score = Factions.getFactionRelation(factionA, factionB)
    return Factions.scoreToState(score), score
end

function Factions.setFactionRelation(factionA, factionB, score, reason)
    local key, fa, fb = makePairKey(factionA, factionB)
    if not key then
        return 0, "NEUTRAL"
    end
    if fa == fb then
        return Factions.MAX_SCORE, "ALLIED"
    end
    local matrix = Factions.ensureMatrix()
    local prevScore = Factions.getFactionRelation(fa, fb)
    local newScore = clampScore(score)
    matrix.relations[key] = newScore
    local newState = Factions.scoreToState(newScore)

    if KL.Log and type(KL.Log.info) == "function" then
        local why = (type(reason) == "string" and reason ~= "") and (" (" .. reason .. ")") or ""
        KL.Log.info("FACTIONS", key .. " relation " .. tostring(prevScore)
            .. " -> " .. tostring(newScore) .. " [" .. newState .. "]" .. why)
    end
    return newScore, newState
end

function Factions.adjustFactionRelation(factionA, factionB, delta, reason)
    local key, fa, fb = makePairKey(factionA, factionB)
    if not key then
        return 0, "NEUTRAL"
    end
    if fa == fb then
        return Factions.MAX_SCORE, "ALLIED"
    end
    local curScore = Factions.getFactionRelation(fa, fb)
    local d = tonumber(delta) or 0
    return Factions.setFactionRelation(fa, fb, curScore + d, reason)
end

function Factions.isHostile(factionA, factionB)
    return Factions.scoreToState(Factions.getFactionRelation(factionA, factionB)) == "HOSTILE"
end

function Factions.isFriendlyOrAllied(factionA, factionB)
    local state = Factions.scoreToState(Factions.getFactionRelation(factionA, factionB))
    return state == "FRIENDLY" or state == "ALLIED"
end

function Factions.isNeutral(factionA, factionB)
    return Factions.scoreToState(Factions.getFactionRelation(factionA, factionB)) == "NEUTRAL"
end

function Factions.recordProvocation(attackerFaction, victimFaction, delta, reason)
    local key, fa, fb = makePairKey(attackerFaction, victimFaction)
    if not key then
        return 0, "NEUTRAL"
    end
    if fa == fb then
        return Factions.MAX_SCORE, "ALLIED"
    end
    local matrix = Factions.ensureMatrix()
    local penalty = tonumber(delta)
    if penalty == nil then
        penalty = Factions.DEFAULT_PROVOCATION_DELTA
    elseif penalty > 0 then
        penalty = -penalty
    end
    local why = (type(reason) == "string" and reason ~= "") and reason or "provocation"
    local newScore, newState = Factions.adjustFactionRelation(fa, fb, penalty, why)
    matrix.provocations[key] = getCurrentHours()
    return newScore, newState
end

function Factions.isRecentlyProvoked(factionA, factionB, windowHours)
    local key, fa, fb = makePairKey(factionA, factionB)
    if not key or fa == fb then
        return false
    end
    local win = tonumber(windowHours)
    if win == nil then
        win = Factions.DEFAULT_PROVOCATION_WINDOW_HOURS
    end
    if win <= 0 then
        return false
    end
    local matrix = Factions.ensureMatrix()
    local raw = matrix.provocations[key]
    if type(raw) == "table" then
        raw = raw.hour or raw.time
    end
    local stamp = tonumber(raw)
    if stamp == nil then
        return false
    end
    local now = getCurrentHours()
    local elapsed = now - stamp
    if elapsed < 0 then
        return false
    end
    return elapsed <= win
end

function Factions.getFactionForAgent(agent, enclave)
    if type(agent) == "table" then
        if agent.isRaider then
            return "RAIDER"
        end
        local af = normalizeFactionId(agent.faction)
        if af then
            return af
        end
    end
    if type(enclave) == "table" then
        local ef = normalizeFactionId(enclave.faction)
        if ef then
            return ef
        end
        local ea = normalizeFactionId(enclave.archetype)
        if ea then
            return ea
        end
    end
    return "SCAVENGER"
end

function Factions.getMatrixSummary()
    local ids = Factions.getFactionIds()
    local summary = {}
    for i = 1, #ids do
        local a = ids[i]
        for j = i + 1, #ids do
            local b = ids[j]
            local score = Factions.getFactionRelation(a, b)
            summary[#summary + 1] = {
                a = a,
                b = b,
                score = score,
                state = Factions.scoreToState(score),
            }
        end
    end
    return summary
end

function Factions.resetDefaults()
    local target = resolveRoot()
    target.factionMatrix = nil
    local matrix = Factions.ensureMatrix(target)
    if KL.Log and type(KL.Log.info) == "function" then
        KL.Log.info("FACTIONS", "Faction matrix reset to defaults.")
    end
    return matrix
end

return Factions
