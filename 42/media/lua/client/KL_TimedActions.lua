-- KL_TimedActions.lua
-- Build 42 timed actions for utility maintenance, breaker resets, sabotage,
-- and counterplay field gear, with safe headless fallback dispatch.

require "KL_Core"
require "KL_Infrastructure"
require "KL_MultiplayerSync"

if type(ISBaseTimedAction) ~= "table" and type(require) == "function" then
    pcall(require, "TimedActions/ISBaseTimedAction")
end

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.TimedActions = KnoxLegacy.TimedActions or {}

local KL = KnoxLegacy
local TA = KL.TimedActions

TA.Classes = TA.Classes or {}

-------------------------------------------------------------------------------
-- Internal helpers (nil-safe / Kahlua-safe)
-------------------------------------------------------------------------------
local function copyTableShallow(src)
    local out = {}
    if type(src) == "table" then
        for k, v in pairs(src) do
            out[k] = v
        end
    end
    return out
end

local function isCharacterAlive(character)
    if not character then
        return false
    end
    if type(character.isDead) == "function" then
        local ok, dead = pcall(function() return character:isDead() end)
        if ok and dead then
            return false
        end
    end
    return true
end

local function stopSoundHandle(character, soundHandle)
    if not character or not soundHandle then
        return
    end
    if type(character.getEmitter) == "function" then
        local okE, emitter = pcall(function() return character:getEmitter() end)
        if okE and emitter and type(emitter.stopSound) == "function" then
            pcall(function() emitter:stopSound(soundHandle) end)
        end
    end
end

local function playActionSound(character, soundName)
    if not character or type(soundName) ~= "string" or soundName == "" then
        return nil
    end
    if type(character.getEmitter) == "function" then
        local okE, emitter = pcall(function() return character:getEmitter() end)
        if okE and emitter and type(emitter.playSound) == "function" then
            local okS, handle = pcall(function() return emitter:playSound(soundName) end)
            if okS then
                return handle
            end
        end
    end
    if type(getSoundManager) == "function" then
        local okSM, sm = pcall(getSoundManager)
        if okSM and sm and type(sm.PlaySound) == "function" then
            pcall(function() sm:PlaySound(soundName, false, 0.5) end)
        end
    end
    return nil
end

local function getCoordsFromParams(character, params)
    if type(params) == "table" then
        local px = tonumber(params.targetX) or tonumber(params.x)
        local py = tonumber(params.targetY) or tonumber(params.y)
        if px and py then
            return px, py
        end
        if params.sectorId and params.utilityType and KL.Infrastructure then
            local sec = KL.Infrastructure.getSector(params.sectorId)
            if sec and sec[params.utilityType] then
                return sec[params.utilityType].x, sec[params.utilityType].y
            end
        end
    end
    if character and type(character.getX) == "function" and type(character.getY) == "function" then
        local okX, cx = pcall(function() return character:getX() end)
        local okY, cy = pcall(function() return character:getY() end)
        if okX and okY then
            return cx, cy
        end
    end
    return nil, nil
end

local function resolveCmd(cmdKey)
    if KL.Sync and type(KL.Sync.CMD) == "table" and KL.Sync.CMD[cmdKey] then
        return KL.Sync.CMD[cmdKey]
    end
    return cmdKey
end

local function sendPayload(cmdKey, payload)
    if KL.Sync and type(KL.Sync.sendToServer) == "function" then
        local cmd = resolveCmd(cmdKey)
        local ok, res = pcall(KL.Sync.sendToServer, cmd, payload or {})
        return ok and (res ~= false)
    end
    return false
end

local function applyMetabolicTarget(actionObj, targetName)
    if not actionObj or actionObj.character == nil or Metabolics == nil then
        return
    end
    local okT, target = KL.Util.safeField(Metabolics, targetName)
    if okT and target ~= nil then
        KL.Util.safeCall(actionObj.character, "setMetabolicTarget", target)
    end
end

local function makeStandardPayload(params, playerObj, includeCoords)
    local payload = copyTableShallow(params)
    if includeCoords and playerObj then
        if payload.x == nil and type(playerObj.getX) == "function" then
            local okX, px = pcall(function() return playerObj:getX() end)
            if okX then payload.x = px end
        end
        if payload.y == nil and type(playerObj.getY) == "function" then
            local okY, py = pcall(function() return playerObj:getY() end)
            if okY then payload.y = py end
        end
    end
    return payload
end

-------------------------------------------------------------------------------
-- Action Specifications
-------------------------------------------------------------------------------
TA.ACTION_SPECS = {
    KL_RepairUtilityAction = {
        cmdKey = "REPAIR_UTILITY",
        label = "Repairing Utility Station",
        maxTime = 260,
        anim = "Build",
        sound = "RepairWithWrench",
        metabolic = "HeavyWork",
        includeCoords = false,
        validate = function(character, params)
            if not params or not params.sectorId or not params.utilityType then
                return false
            end
            if KL.Infrastructure and type(KL.Infrastructure.canPerformRepair) == "function" then
                local ok = KL.Infrastructure.canPerformRepair(character, params.sectorId, params.utilityType)
                return ok == true
            end
            return true
        end,
    },
    KL_FuelOverrideAction = {
        cmdKey = "ACTIVATE_FUEL_OVERRIDE",
        label = "Engaging Fuel Override",
        maxTime = 180,
        anim = "Loot",
        sound = "GeneratorStarting",
        metabolic = "MediumWork",
        includeCoords = false,
        validate = function(character, params)
            return params ~= nil and params.sectorId ~= nil and params.utilityType ~= nil
        end,
    },
    KL_SabotageSirenAction = {
        cmdKey = "TRIGGER_SABOTAGE",
        label = "Triggering Overload Siren",
        maxTime = 140,
        anim = "Loot",
        sound = "LightSwitch",
        metabolic = "MediumWork",
        includeCoords = false,
        validate = function(character, params)
            return params ~= nil and params.sectorId ~= nil and params.utilityType ~= nil
        end,
    },
    KL_ResetBreakerAction = {
        cmdKey = "RESET_BREAKER",
        label = "Resetting Breaker",
        maxTime = 150,
        anim = "Build",
        sound = "LightSwitch",
        metabolic = "MediumWork",
        includeCoords = false,
        validate = function(character, params)
            if not params or not params.sectorId or not params.utilityType then
                return false
            end
            if KL.Infrastructure and type(KL.Infrastructure.getSector) == "function" then
                local sec = KL.Infrastructure.getSector(params.sectorId)
                local util = sec and sec[params.utilityType]
                if util and util.breakerTripped == false then
                    return false
                end
            end
            return true
        end,
    },
    KL_DeployDecoyAction = {
        cmdKey = "DEPLOY_DECOY",
        label = "Deploying Acoustic Decoy",
        maxTime = 120,
        anim = "Loot",
        sound = "NoiseGeneratorActivate",
        metabolic = "LightWork",
        includeCoords = true,
        validate = function(character, params)
            return params ~= nil
        end,
    },
    KL_InstallBaffleAction = {
        cmdKey = "INSTALL_BAFFLE",
        label = "Installing Generator Baffle",
        maxTime = 200,
        anim = "Build",
        sound = "RepairWithWrench",
        metabolic = "HeavyWork",
        includeCoords = true,
        validate = function(character, params)
            return params ~= nil
        end,
    },
}

TA.ALIASES = {
    repair         = "KL_RepairUtilityAction",
    repair_utility = "KL_RepairUtilityAction",
    fuel_override  = "KL_FuelOverrideAction",
    override       = "KL_FuelOverrideAction",
    sabotage       = "KL_SabotageSirenAction",
    sabotage_siren = "KL_SabotageSirenAction",
    reset_breaker  = "KL_ResetBreakerAction",
    breaker        = "KL_ResetBreakerAction",
    deploy_decoy   = "KL_DeployDecoyAction",
    decoy          = "KL_DeployDecoyAction",
    install_baffle = "KL_InstallBaffleAction",
    baffle         = "KL_InstallBaffleAction",
}

-------------------------------------------------------------------------------
-- Derived ISBaseTimedAction definitions (guarded for headless tests)
-------------------------------------------------------------------------------
local function defineTimedAction(className, spec)
    local cls = ISBaseTimedAction:derive(className)

    function cls:isValid()
        if not isCharacterAlive(self.character) then
            return false
        end
        if type(spec.validate) == "function" then
            local ok, res = pcall(spec.validate, self.character, self.params)
            if not ok then
                return false
            end
            return res == true
        end
        return true
    end

    function cls:start()
        if type(self.setActionAnim) == "function" and spec.anim then
            pcall(function() self:setActionAnim(spec.anim) end)
        end
        if type(self.setOverrideHandModels) == "function" then
            pcall(function() self:setOverrideHandModels(nil, nil) end)
        end
        self.klSoundHandle = playActionSound(self.character, spec.sound)
        KL.Log.debug("ACTION", spec.label .. " started.")
    end

    function cls:update()
        local tx, ty = getCoordsFromParams(self.character, self.params)
        if tx and ty and self.character and type(self.character.faceLocation) == "function" then
            pcall(function() self.character:faceLocation(tx, ty) end)
        end
        if spec.metabolic then
            applyMetabolicTarget(self, spec.metabolic)
        end
    end

    function cls:stop()
        stopSoundHandle(self.character, self.klSoundHandle)
        self.klSoundHandle = nil
        if ISBaseTimedAction and type(ISBaseTimedAction.stop) == "function" then
            pcall(function() ISBaseTimedAction.stop(self) end)
        end
    end

    function cls:perform()
        stopSoundHandle(self.character, self.klSoundHandle)
        self.klSoundHandle = nil
        local payload = makeStandardPayload(self.params, self.character, spec.includeCoords)
        sendPayload(spec.cmdKey, payload)
        KL.Log.info("ACTION", spec.label .. " completed.")
        if ISBaseTimedAction and type(ISBaseTimedAction.perform) == "function" then
            pcall(function() ISBaseTimedAction.perform(self) end)
        end
    end

    function cls:new(character, params, maxTime)
        local o = ISBaseTimedAction.new(self, character)
        o.character = character
        o.params = copyTableShallow(params)
        o.klActionName = className
        o.klSoundHandle = nil
        o.stopOnWalk = true
        o.stopOnRun = true
        o.useProgressBar = true
        o.maxTime = tonumber(maxTime) or spec.maxTime or 120
        if character and type(character.isTimedActionInstant) == "function" then
            local okI, instant = pcall(function() return character:isTimedActionInstant() end)
            if okI and instant then
                o.maxTime = 1
            end
        end
        return o
    end

    TA.Classes[className] = cls
    return cls
end

if type(ISBaseTimedAction) == "table" and type(ISBaseTimedAction.derive) == "function" then
    KL_RepairUtilityAction = defineTimedAction("KL_RepairUtilityAction", TA.ACTION_SPECS.KL_RepairUtilityAction)
    KL_FuelOverrideAction  = defineTimedAction("KL_FuelOverrideAction",  TA.ACTION_SPECS.KL_FuelOverrideAction)
    KL_SabotageSirenAction = defineTimedAction("KL_SabotageSirenAction", TA.ACTION_SPECS.KL_SabotageSirenAction)
    KL_ResetBreakerAction  = defineTimedAction("KL_ResetBreakerAction",  TA.ACTION_SPECS.KL_ResetBreakerAction)
    KL_DeployDecoyAction   = defineTimedAction("KL_DeployDecoyAction",   TA.ACTION_SPECS.KL_DeployDecoyAction)
    KL_InstallBaffleAction = defineTimedAction("KL_InstallBaffleAction", TA.ACTION_SPECS.KL_InstallBaffleAction)
end

-------------------------------------------------------------------------------
-- Public queue/fallback helper
-------------------------------------------------------------------------------
function TA.resolveActionName(actionName)
    if type(actionName) ~= "string" then
        return nil
    end
    if TA.ACTION_SPECS[actionName] then
        return actionName
    end
    local mapped = TA.ALIASES[string.lower(actionName)]
    if mapped and TA.ACTION_SPECS[mapped] then
        return mapped
    end
    return nil
end

function TA.queueOrRun(actionName, playerObj, params)
    local resolved = TA.resolveActionName(actionName)
    if not resolved then
        KL.Log.warn("ACTION", "Unknown timed action: " .. tostring(actionName))
        return false, "unknown_action"
    end
    local spec = TA.ACTION_SPECS[resolved]
    local payload = makeStandardPayload(params, playerObj, spec.includeCoords)
    local cls = TA.Classes[resolved]

    if playerObj and cls and type(ISTimedActionQueue) == "table" and type(ISTimedActionQueue.add) == "function" then
        local okNew, actionObj = pcall(function()
            return cls:new(playerObj, payload, spec.maxTime)
        end)
        if okNew and actionObj then
            local okAdd = pcall(ISTimedActionQueue.add, actionObj)
            if okAdd then
                return true, "queued", actionObj
            end
        end
    end

    -- Fallback when ISTimedActionQueue or ISBaseTimedAction is unavailable
    local okSend = sendPayload(spec.cmdKey, payload)
    return okSend, "direct", payload
end

return TA
