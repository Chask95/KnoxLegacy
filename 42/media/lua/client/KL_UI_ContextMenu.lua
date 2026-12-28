-- KL_UI_ContextMenu.lua
-- Adds a single compact, non-destructive "Knox Legacy" right-click submenu
-- for Utility Stations, Base Grid, Field Gear, Operations & Intel, and
-- quick Companion Commands (while [E] is the primary way to talk to NPCs).

require "KL_Core"
pcall(require, "KL_Factions")
pcall(require, "ISUI/ISModalDialog")
require "KL_Radio"
require "KL_Infrastructure"
require "KL_HordeDirector"
require "KL_NPC_Dialogue"
require "KL_NPC_Brain"
require "KL_Raids"
require "KL_VehicleGrid"
require "KL_MultiplayerSync"
require "KL_TimedActions"
require "KL_UI_TradeWindow"
require "KL_UI_HUD"
require "KL_UI_StationTerminal"

local KL = KnoxLegacy
KL.ContextMenu = KL.ContextMenu or {}

local BASE_ITEMS = {
    JUNCTION_BOX = "KnoxLegacy.KL_BaseJunctionBox",
    FLOODLIGHT_TOWER = "KnoxLegacy.KL_FloodlightTowerKit",
    PERIMETER_ALARM = "KnoxLegacy.KL_PerimeterAlarmKit",
    SUPPLY_BEACON = "KnoxLegacy.KL_SupplyDropBeacon",
    AUTO_TURRET = "KnoxLegacy.KL_AutoTurretKit",
    WATER_PURIFIER = "KnoxLegacy.KL_WaterPurifierUnit",
}
local NODE_LABELS = {
    JUNCTION_BOX = "Junction Box",
    FLOODLIGHT_TOWER = "Floodlight Tower",
    PERIMETER_ALARM = "Perimeter Alarm",
    SUPPLY_BEACON = "Supply Drop Beacon",
    AUTO_TURRET = "Automated Turret",
    WATER_PURIFIER = "Water Purifier",
}
local BLUEPRINT_ITEM = "KnoxLegacy.KL_CompoundBlueprint"
local BASE_NODE_RANGE = 16

local function guard(fn)
    return function(...)
        local ok = pcall(fn, ...)
        if not ok and KL.Log and type(KL.Log.warn) == "function" then
            pcall(KL.Log.warn, "UI", "Context action failed")
        end
    end
end

local function addOpt(menu, label, target, fn)
    if not menu or type(menu.addOption) ~= "function" then
        return nil
    end
    local ok, opt = pcall(function()
        if fn then
            return menu:addOption(label, target, guard(fn))
        end
        return menu:addOption(label, target, nil)
    end)
    if ok then
        return opt
    end
    return nil
end

local function addInfoRow(menu, label)
    local opt = addOpt(menu, label, nil, nil)
    if opt then
        opt.notAvailable = true
    end
    return opt
end

local function addSectionRow(menu, title)
    return addInfoRow(menu, "-- " .. tostring(title) .. " --")
end

local function addSubMenu(context, label)
    local ok, sub = pcall(function()
        local opt = context:addOption(label, nil, nil)
        local s = ISContextMenu:getNew(context)
        context:addSubMenu(opt, s)
        return s
    end)
    if ok then
        return sub
    end
    return nil
end

local function trimSubLabel(text)
    local s = tostring(text or "")
    local trimmed = string.gsub(s, "^Knox Legacy:%s*", "")
    if trimmed ~= "" then
        return trimmed
    end
    return s
end

local function markUnavailable(opt, text)
    if not opt then
        return
    end
    opt.notAvailable = true
    if text and type(ISWorldObjectContextMenu) == "table" and type(ISWorldObjectContextMenu.addToolTip) == "function" then
        local ok, tip = pcall(ISWorldObjectContextMenu.addToolTip)
        if ok and tip then
            tip.description = tostring(text)
            opt.toolTip = tip
        end
    end
end

local function readPos(playerObj)
    if not playerObj then
        return nil, nil, 0
    end
    local okX, x = pcall(function() return playerObj:getX() end)
    local okY, y = pcall(function() return playerObj:getY() end)
    local okZ, z = pcall(function() return playerObj:getZ() end)
    if okX and okY and type(x) == "number" and type(y) == "number" then
        return x, y, (okZ and type(z) == "number") and z or 0
    end
    return nil, nil, 0
end

local function dispatchTimedAction(actionName, playerObj, cmdKey, params)
    if KL.TimedActions and type(KL.TimedActions.queueOrRun) == "function" then
        local ok, handled = pcall(KL.TimedActions.queueOrRun, actionName, playerObj, params)
        if ok and handled then
            return
        end
    end
    local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD[cmdKey]) or cmdKey
    if KL.Sync and type(KL.Sync.sendToServer) == "function" then
        KL.Sync.sendToServer(cmd, params)
    end
end

local function sendCmd(cmdKey, params)
    local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD[cmdKey]) or cmdKey
    if KL.Sync and type(KL.Sync.sendToServer) == "function" then
        KL.Sync.sendToServer(cmd, params)
    end
end

local function playerHasItem(playerObj, fullType)
    if not playerObj or type(playerObj.getInventory) ~= "function" then
        return false
    end
    local ok, inv = pcall(function() return playerObj:getInventory() end)
    if not ok or not inv then
        return false
    end
    if type(inv.getCountTypeRecurse) == "function" then
        local ok2, cnt = pcall(function() return inv:getCountTypeRecurse(fullType) end)
        if ok2 and type(cnt) == "number" then
            return cnt > 0
        end
    end
    return false
end

local function baseGridFn(name)
    return KL.BaseGrid ~= nil and type(KL.BaseGrid[name]) == "function"
end

local function nodeTypeValue(key)
    -- Commands and BaseGrid lookups take the string key (NODE_TYPES values are spec tables)
    return key
end

local function formatNodeLabel(rawType)
    local key = tostring(rawType or "node")
    return NODE_LABELS[key] or key
end

local function findNode(x, y, key)
    if not baseGridFn("findNearestNode") then
        return nil
    end
    local ok, node
    if key then
        ok, node = pcall(KL.BaseGrid.findNearestNode, x, y, BASE_NODE_RANGE, nodeTypeValue(key))
    else
        ok, node = pcall(KL.BaseGrid.findNearestNode, x, y, BASE_NODE_RANGE)
    end
    if ok and type(node) == "table" then
        return node
    end
    return nil
end

local function describeNodeState(node)
    local parts = {}
    local on = node.enabled
    if on == nil then on = node.active end
    if on == nil then on = node.isOn end
    parts[#parts + 1] = (on == true) and "ON" or "OFF"
    if baseGridFn("isNodePowered") then
        local ok, powered = pcall(KL.BaseGrid.isNodePowered, node)
        if ok and powered == false then
            parts[#parts + 1] = "No Power"
        end
    end
    local mode = node.mode or node.alarmMode
    if type(mode) == "string" and mode ~= "" then
        parts[#parts + 1] = string.upper(mode)
    end
    return table.concat(parts, " | ")
end

local function addTerminalOption(menu, sectorId, playerNum)
    addOpt(menu, KL.Util.safeText("ContextMenu_KL_OpenTerminal", "Open Substation & Grid Terminal"), nil, function()
        if KL.StationTerminalUI and type(KL.StationTerminalUI.openForSector) == "function" then
            KL.StationTerminalUI.openForSector(sectorId, playerNum)
        end
    end)
end

local function buildBaseGridMenu(context, playerObj, px, py, pz, sectorId, playerNum)
    local hasKit = {}
    local anyKit = false
    for key, itemType in pairs(BASE_ITEMS) do
        hasKit[key] = playerHasItem(playerObj, itemType)
        if hasKit[key] then
            anyKit = true
        end
    end
    if playerHasItem(playerObj, BLUEPRINT_ITEM) then
        anyKit = true
    end

    local nearAny = findNode(px, py, nil)
    local nearLight = findNode(px, py, "FLOODLIGHT_TOWER")
    local nearAlarm = findNode(px, py, "PERIMETER_ALARM")
    local nearBeacon = findNode(px, py, "SUPPLY_BEACON")
    local nearTurret = findNode(px, py, "AUTO_TURRET")
    local nearPurifier = findNode(px, py, "WATER_PURIFIER")

    local hasNearbyNode = (nearAny ~= nil or nearLight ~= nil or nearAlarm ~= nil
        or nearBeacon ~= nil or nearTurret ~= nil or nearPurifier ~= nil)
    if not anyKit and not hasNearbyNode then
        return
    end

    local sub = addSubMenu(context, trimSubLabel(KL.Util.safeText("ContextMenu_KL_BaseGrid", "Base Grid & Defenses")))
    if not sub then
        return
    end

    -- 1. Nearby deployed node controls first for immediate access
    if hasNearbyNode then
        addSectionRow(sub, "Nearby Nodes")
        if nearLight and nearLight.id ~= nil then
            addOpt(sub, "Toggle Floodlight [" .. describeNodeState(nearLight) .. "]", nearLight.id, function(nodeId)
                sendCmd("TOGGLE_BASE_NODE", { nodeId = nodeId })
            end)
        end
        if nearAlarm and nearAlarm.id ~= nil then
            addOpt(sub, "Toggle Alarm Mode [" .. describeNodeState(nearAlarm) .. "]", nearAlarm.id, function(nodeId)
                sendCmd("TOGGLE_BASE_NODE", { nodeId = nodeId })
            end)
        end
        if nearBeacon and nearBeacon.id ~= nil then
            addOpt(sub, KL.Util.safeText("ContextMenu_KL_RequestSupplyDrop", "Request Enclave Supply Drop"), nearBeacon.id, function(nodeId)
                sendCmd("REQUEST_SUPPLY_DROP", { nodeId = nodeId })
            end)
        end
        if nearTurret and nearTurret.id ~= nil then
            local tAmmo = math.floor(tonumber(nearTurret.ammo) or 0)
            addOpt(sub, KL.Util.safeText("ContextMenu_KL_ReloadTurret", "Reload Perimeter Turret (+12 rds)") .. " [" .. tostring(tAmmo) .. " rds]", nearTurret.id, function(nodeId)
                sendCmd("RELOAD_TURRET", { nodeId = nodeId })
            end)
        end
        if nearPurifier and nearPurifier.id ~= nil then
            local pWater = math.floor(tonumber(nearPurifier.waterUnits) or 0)
            addOpt(sub, KL.Util.safeText("ContextMenu_KL_UsePurifier", "Drink / Purify Water") .. " [" .. tostring(pWater) .. " units]", nearPurifier.id, function(nodeId)
                sendCmd("USE_WATER_PURIFIER", { nodeId = nodeId })
            end)
        end
        if nearAny and nearAny.id ~= nil then
            addOpt(sub, "Dismantle Nearest Node (" .. formatNodeLabel(nearAny.nodeType or nearAny.type) .. ")", nearAny.id, function(nodeId)
                sendCmd("REMOVE_BASE_NODE", { nodeId = nodeId })
            end)
        end
    end

    -- 2. Deploy Base Grid Kits
    addSectionRow(sub, "Deploy Kits")
    local tx, ty, tz = math.floor(px), math.floor(py), math.floor(pz)
    local deployDefs = {
        { "JUNCTION_BOX", "ContextMenu_KL_DeployJunctionBox", "Deploy Base Grid Junction Box", "Junction Box Kit" },
        { "FLOODLIGHT_TOWER", "ContextMenu_KL_DeployFloodlight", "Deploy Perimeter Floodlight Tower", "Floodlight Tower Kit" },
        { "PERIMETER_ALARM", "ContextMenu_KL_DeployAlarm", "Deploy Perimeter Alarm Sensor", "Perimeter Alarm Kit" },
        { "SUPPLY_BEACON", "ContextMenu_KL_DeploySupplyBeacon", "Deploy Supply Drop Beacon", "Supply Drop Beacon" },
        { "AUTO_TURRET", "ContextMenu_KL_DeployTurret", "Deploy Automated Perimeter Turret Here", "Auto Turret Kit" },
        { "WATER_PURIFIER", "ContextMenu_KL_DeployPurifier", "Deploy Grid Water Purifier Here", "Water Purifier Unit" },
    }
    for i = 1, #deployDefs do
        local def = deployDefs[i]
        local key = def[1]
        local opt = addOpt(sub, KL.Util.safeText(def[2], def[3]), key, function(nodeKey)
            sendCmd("DEPLOY_BASE_NODE", { nodeType = nodeTypeValue(nodeKey), x = tx, y = ty, z = tz })
        end)
        if opt and not hasKit[key] then
            markUnavailable(opt, "Requires " .. def[4] .. " in your inventory.")
        end
    end

    -- 3. Terminal shortcut
    addSectionRow(sub, "Terminal")
    addTerminalOption(sub, sectorId, playerNum)
end

local function isInVehicle(playerObj)
    if not playerObj or type(playerObj.getVehicle) ~= "function" then
        return false
    end
    local ok, veh = pcall(function() return playerObj:getVehicle() end)
    return ok and veh ~= nil
end

local function findNearbyVehicleSafe(playerObj, dist)
    if not KL.VehicleGrid or type(KL.VehicleGrid.findNearbyVehicle) ~= "function" then
        return nil
    end
    local ok, veh = pcall(KL.VehicleGrid.findNearbyVehicle, playerObj, dist)
    if ok then
        return veh
    end
    return nil
end

local function openSwapCompanionModal(playerNum, currentComp, newAgent, newEnc)
    if not newAgent then
        return false
    end
    local curName = tostring((currentComp and currentComp.name) or "your current companion")
    local newName = tostring(newAgent.name or "Survivor")
    local msg = string.format("Dismiss %s and recruit %s as your companion? (Max 1 active companion.)", curName, newName)
    local targetId = newAgent.id
    local encId = (newEnc and newEnc.id) or newAgent.enclaveId

    local function doSwap()
        sendCmd("SWAP_COMPANION", {
            agentId = targetId,
            enclaveId = encId,
            forceSwap = true,
        })
    end

    if type(ISModalDialog) == "table" and type(ISModalDialog.new) == "function" then
        local okM, modal = pcall(function()
            local sw, sh = 1280, 720
            if type(getCore) == "function" then
                local okC, core = pcall(getCore)
                if okC and core then
                    if type(core.getScreenWidth) == "function" then
                        local okW, cw = pcall(function() return core:getScreenWidth() end)
                        if okW and type(cw) == "number" and cw > 0 then sw = cw end
                    end
                    if type(core.getScreenHeight) == "function" then
                        local okH, ch = pcall(function() return core:getScreenHeight() end)
                        if okH and type(ch) == "number" and ch > 0 then sh = ch end
                    end
                end
            end
            local mw, mh = 390, 144
            local mx = math.floor((sw - mw) * 0.5)
            local my = math.floor((sh - mh) * 0.5)
            local pNum = tonumber(playerNum) or 0
            local dlg = ISModalDialog:new(mx, my, mw, mh, msg, true, nil, function(_, button)
                if button and button.internal == "YES" then
                    doSwap()
                end
            end, pNum)
            dlg:initialise()
            dlg:addToUIManager()
            if type(JoypadState) == "table" and type(JoypadState.players) == "table"
                and JoypadState.players[pNum + 1] ~= nil and type(setJoypadFocus) == "function" then
                pcall(setJoypadFocus, pNum, dlg)
            end
            return dlg
        end)
        if okM and modal then
            return modal
        end
    end

    doSwap()
    return true
end

local function buildCompanionMenu(context, playerObj, comp, playerNum)
    if not context or type(comp) ~= "table" then
        return nil
    end
    local compName = tostring(comp.name or "Companion")
    local sub = addSubMenu(context, "Companion Commands (" .. compName .. ")")
    if not sub then
        return nil
    end

    local mode = string.upper(tostring(comp.companionMode or "FOLLOW"))
    if mode ~= "WAIT" then mode = "FOLLOW" end
    local stance = string.upper(tostring(comp.companionStance or "AGGRESSIVE"))
    if stance ~= "PASSIVE" then stance = "AGGRESSIVE" end

    local affStr = ""
    if KL.NPCBrain and type(KL.NPCBrain.getAgentAffinity) == "function" then
        local okA, aff = pcall(KL.NPCBrain.getAgentAffinity, comp, playerObj)
        if okA and type(aff) == "number" then
            affStr = string.format(" | Affinity: %d/100", math.floor(aff + 0.5))
        end
    end
    addInfoRow(sub, string.format("Mode: %s | Stance: %s%s", mode, stance, affStr))

    addSectionRow(sub, "Movement")
    local followLbl = (mode == "FOLLOW") and "Follow Me [Active]" or "Follow Me"
    addOpt(sub, followLbl, comp.id, function(aId)
        sendCmd("COMPANION_COMMAND", { agentId = aId, cmdType = "MODE", value = "FOLLOW" })
    end)
    local waitLbl = (mode == "WAIT") and "Wait Here [Active]" or "Wait Here"
    addOpt(sub, waitLbl, comp.id, function(aId)
        sendCmd("COMPANION_COMMAND", { agentId = aId, cmdType = "MODE", value = "WAIT" })
    end)

    addSectionRow(sub, "Combat Stance")
    local aggLbl = (stance == "AGGRESSIVE") and "Stance: Aggressive [Active]" or "Stance: Aggressive"
    addOpt(sub, aggLbl, comp.id, function(aId)
        sendCmd("COMPANION_COMMAND", { agentId = aId, cmdType = "STANCE", value = "AGGRESSIVE" })
    end)
    local pasLbl = (stance == "PASSIVE") and "Stance: Passive [Active]" or "Stance: Passive"
    addOpt(sub, pasLbl, comp.id, function(aId)
        sendCmd("COMPANION_COMMAND", { agentId = aId, cmdType = "STANCE", value = "PASSIVE" })
    end)

    addSectionRow(sub, "Supplies & Roster")
    addOpt(sub, "Give Ammo (+12 rds)", comp.id, function(aId)
        sendCmd("COMPANION_SHARE", { agentId = aId, direction = "GIVE_AMMO" })
    end)
    addOpt(sub, "Share Bandage", comp.id, function(aId)
        sendCmd("COMPANION_SHARE", { agentId = aId, direction = "GIVE_MED" })
    end)
    addOpt(sub, "Share Rations", comp.id, function(aId)
        sendCmd("COMPANION_SHARE", { agentId = aId, direction = "GIVE_FOOD" })
    end)
    addOpt(sub, KL.Util.safeText("ContextMenu_KL_OpenTrade", "Open Trade & Request Terminal"), comp.id, function(aId)
        if KL.TradeUI and type(KL.TradeUI.openForAgent) == "function" then
            KL.TradeUI.openForAgent(aId, playerNum)
        end
    end)
    addOpt(sub, "Dismiss Companion", comp.id, function(aId)
        sendCmd("DISMISS_ESCORT", { agentId = aId })
    end)

    return sub
end

local function resolveContextPlayer(playerNum)
    local pNum = tonumber(playerNum) or 0
    if pNum == 0 and KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        local lp = KL.Util.getLocalPlayer()
        if lp then
            return lp
        end
    end
    if type(getSpecificPlayer) == "function" then
        local okS, sp = pcall(getSpecificPlayer, pNum)
        if okS and sp then
            return sp
        end
    end
    return nil
end

local function checkCanRecruitAgent(agent, enc, playerObj, playerId)
    if not agent then
        return false, nil
    end
    if KL.NPCBrain and type(KL.NPCBrain.canRecruitCompanion) == "function" then
        local okC, eligible, reason, info = pcall(KL.NPCBrain.canRecruitCompanion, agent.id, playerObj)
        if okC then
            return eligible == true, reason, info
        end
    end
    local tier = (enc and KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function")
        and KL.NPCBrain.getRelationTier(enc, playerId) or "NEUTRAL"
    return (tier == "ALLIED" and agent.recruitable ~= false), nil, nil
end

local function buildUtilityStationSubmenu(parentMenu, playerObj, px, py, inVehicle, playerId, playerNum)
    local facility = (KL.Infrastructure and type(KL.Infrastructure.findNearestFacility) == "function")
        and KL.Infrastructure.findNearestFacility(px, py, 35) or nil
    if not facility or type(facility.data) ~= "table" then
        return
    end
    local title = trimSubLabel(KL.Util.safeText("ContextMenu_KL_UtilityStation", "Utility Station"))
    local sub = addSubMenu(parentMenu, title .. " - " .. tostring(facility.sectorName))
    if not sub then
        return
    end

    local u = facility.data
    local stateTag = u.breakerTripped and "TRIPPED" or tostring(u.status or "OFFLINE")
    addInfoRow(sub, string.format("%s | %s (Stage %d/3)",
        tostring(facility.facilityName), stateTag, tonumber(u.stage) or 0))
    local metricsLine = string.format("Integrity: %.0f%% | Load: %d/%d kW",
        tonumber(u.integrity) or 0, tonumber(u.loadKw) or 0, tonumber(u.capacityKw) or 0)
    if u.brownoutActive then
        metricsLine = metricsLine .. " | BROWNOUT"
    end
    addInfoRow(sub, metricsLine)

    if not inVehicle then
        addSectionRow(sub, "Maintenance")
        local canRepair, reason = false, "unavailable"
        if type(KL.Infrastructure.canPerformRepair) == "function" then
            local okR, cr, rs = pcall(KL.Infrastructure.canPerformRepair, playerObj, facility.sectorId, facility.utilityType)
            if okR then
                canRepair, reason = cr, rs
            end
        end
        local repairLabel = KL.Util.safeText("ContextMenu_KL_RepairStage", "Perform Utility Repair")
        local rOpt = addOpt(sub, repairLabel, playerObj, function(p)
            dispatchTimedAction("repair", p, "REPAIR_UTILITY", {
                sectorId = facility.sectorId,
                utilityType = facility.utilityType,
            })
        end)
        if not canRepair then
            markUnavailable(rOpt, reason)
        end

        if u.breakerTripped then
            local brkLabel = KL.Util.safeText("ContextMenu_KL_ResetBreaker", "Reset Tripped Breaker")
            addOpt(sub, brkLabel, playerObj, function(p)
                dispatchTimedAction("reset_breaker", p, "RESET_BREAKER", {
                    sectorId = facility.sectorId,
                    utilityType = facility.utilityType,
                })
            end)
        end

        addSectionRow(sub, "Override & Siren")
        local ovrLabel = KL.Util.safeText("ContextMenu_KL_FuelOverride", "Engage Emergency Fuel Override (36h)")
        addOpt(sub, ovrLabel, playerObj, function(p)
            dispatchTimedAction("fuel_override", p, "ACTIVATE_FUEL_OVERRIDE", {
                sectorId = facility.sectorId,
                utilityType = facility.utilityType,
            })
        end)

        if findNearbyVehicleSafe(playerObj, 14) ~= nil then
            local siphonLabel = KL.Util.safeText("ContextMenu_KL_SiphonVehicle", "Siphon Vehicle Fuel for Override (42h)")
            addOpt(sub, siphonLabel, nil, function()
                sendCmd("SIPHON_VEHICLE_OVERRIDE", {
                    sectorId = facility.sectorId,
                    utilityType = facility.utilityType,
                })
            end)
        end

        local sabLabel = KL.Util.safeText("ContextMenu_KL_SabotageSiren", "Trigger Overload / Purge Siren")
        addOpt(sub, sabLabel, playerObj, function(p)
            dispatchTimedAction("sabotage", p, "TRIGGER_SABOTAGE", {
                sectorId = facility.sectorId,
                utilityType = facility.utilityType,
            })
        end)

        -- Optional redirect onto a nearby hostile enclave perimeter
        if KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function"
            and type(KL.NPCBrain.getRelationTier) == "function" then
            local enclaves = KL.NPCBrain.getEnclaves() or {}
            for _, enc in pairs(enclaves) do
                if type(enc) == "table" and enc.sectorId == facility.sectorId
                    and KL.NPCBrain.getRelationTier(enc, playerId) == "HOSTILE" then
                    addOpt(sub, "Redirect Siren -> " .. tostring(enc.name), enc, function(targetEnc)
                        dispatchTimedAction("sabotage", playerObj, "TRIGGER_SABOTAGE", {
                            sectorId = facility.sectorId,
                            utilityType = facility.utilityType,
                            targetX = targetEnc.x,
                            targetY = targetEnc.y,
                        })
                    end)
                end
            end
        end
    end

    addSectionRow(sub, "Terminals")
    addTerminalOption(sub, facility.sectorId, playerNum)
    addOpt(sub, KL.Util.safeText("ContextMenu_KL_OpenIntel", "Open Regional Intel & Milestones"), nil, function()
        if KL.IntelUI and type(KL.IntelUI.toggle) == "function" then
            KL.IntelUI.toggle(playerNum)
        end
    end)
end

local function buildFieldGearSubmenu(parentMenu, playerObj, px, py, curSectorId)
    local hasDecoy = playerHasItem(playerObj, "KnoxLegacy.KL_AcousticDecoyBeacon")
    local hasBaffle = playerHasItem(playerObj, "KnoxLegacy.KL_GeneratorBaffleKit")
    local hasFlare = playerHasItem(playerObj, "KnoxLegacy.KL_SignalFlarePack")
    local nearVeh = findNearbyVehicleSafe(playerObj, 14)
    local canChargeVeh = nearVeh ~= nil and curSectorId ~= nil
        and KL.Infrastructure and type(KL.Infrastructure.isPowerOnline) == "function"
        and KL.Infrastructure.isPowerOnline(curSectorId) == true

    if not (hasDecoy or hasBaffle or hasFlare or canChargeVeh) then
        return
    end
    local gSub = addSubMenu(parentMenu, trimSubLabel(KL.Util.safeText("ContextMenu_KL_FieldGear", "Field Gear")))
    if not gSub then
        return
    end
    if canChargeVeh then
        addOpt(gSub, KL.Util.safeText("ContextMenu_KL_ChargeVehicle", "Charge Vehicle Battery"), nil, function()
            sendCmd("CHARGE_VEHICLE_BATTERY", {})
        end)
    end
    if hasDecoy then
        addOpt(gSub, KL.Util.safeText("ContextMenu_KL_DeployDecoy", "Deploy Acoustic Decoy Beacon Here"), playerObj, function(p)
            dispatchTimedAction("deploy_decoy", p, "DEPLOY_DECOY", { x = px, y = py })
        end)
    end
    if hasBaffle then
        addOpt(gSub, KL.Util.safeText("ContextMenu_KL_InstallBaffle", "Install Generator Sound Baffle Here"), playerObj, function(p)
            dispatchTimedAction("install_baffle", p, "INSTALL_BAFFLE", { x = px, y = py })
        end)
    end
    if hasFlare then
        addOpt(gSub, KL.Util.safeText("ContextMenu_KL_TriggerFlare", "Fire Signal Flare Here"), nil, function()
            sendCmd("TRIGGER_FLARE", { x = px, y = py })
        end)
    end
end

local function buildMenu(playerNum, context, worldObjects, test)
    if test then
        return
    end
    local _ = worldObjects
    local playerObj = resolveContextPlayer(playerNum)
    if not playerObj or not context then
        return
    end
    local px, py, pz = readPos(playerObj)
    if not px or not py then
        return
    end
    local inVehicle = isInVehicle(playerObj)
    local playerId = KL.Util.getPlayerId(playerObj)
    local curSectorId = (KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function")
        and KL.Infrastructure.getSectorIdForCoords(px, py) or nil

    -- Single compact top-level "Knox Legacy" submenu so vanilla & other mods stay uncluttered.
    -- Press [E] near survivors is the primary talk/trade/dialogue interaction.
    local rootSub = addSubMenu(context, KL.Util.safeText("ContextMenu_KL_RootMenu", "Knox Legacy"))
    if not rootSub then
        return
    end

    -- 1. Utility Station controls (when standing near a substation or pumping station)
    buildUtilityStationSubmenu(rootSub, playerObj, px, py, inVehicle, playerId, playerNum)

    -- 2. Quick Companion Commands & optional Swap Companion (no redundant Talk/Hail/Donate clutter)
    local activeCompanion = (KL.NPCBrain and type(KL.NPCBrain.getActiveEscort) == "function")
        and KL.NPCBrain.getActiveEscort(playerObj) or nil
    local nearestAgent = (KL.NPCBrain and type(KL.NPCBrain.findNearestAgent) == "function")
        and KL.NPCBrain.findNearestAgent(px, py, 24) or nil

    if activeCompanion then
        local compNear = (nearestAgent and nearestAgent.id == activeCompanion.id)
        if not compNear and type(activeCompanion.x) == "number" and type(activeCompanion.y) == "number" then
            compNear = (KL.Util.dist2D(px, py, activeCompanion.x, activeCompanion.y) <= 28)
        end
        if compNear then
            buildCompanionMenu(rootSub, playerObj, activeCompanion, playerNum)
        end
    end

    if activeCompanion and nearestAgent and nearestAgent.id ~= activeCompanion.id
        and KL.NPCBrain and type(KL.NPCBrain.getEnclave) == "function" then
        local enc = KL.NPCBrain.getEnclave(nearestAgent.enclaveId)
        if enc and checkCanRecruitAgent(nearestAgent, enc, playerObj, playerId) then
            local swapLbl = "Swap Companion (" .. tostring(nearestAgent.name or "Survivor") .. ")"
            addOpt(rootSub, swapLbl, nearestAgent.id, function()
                openSwapCompanionModal(playerNum, activeCompanion, nearestAgent, enc)
            end)
        end
    end

    -- 3. Base Grid & Field Gear (hidden while seated in a vehicle)
    if not inVehicle then
        buildBaseGridMenu(rootSub, playerObj, px, py, pz, curSectorId, playerNum)
        buildFieldGearSubmenu(rootSub, playerObj, px, py, curSectorId)
    end

    -- 4. Always-accessible Operations, Terminal & HUD controls
    addSectionRow(rootSub, "Operations & Intel")
    addOpt(rootSub, KL.Util.safeText("ContextMenu_KL_OpenOperations", "Open Operations & Regional Intel"), nil, function()
        if KL.IntelUI and type(KL.IntelUI.open) == "function" then
            local win = KL.IntelUI.open(playerNum)
            if win then
                win.activeTab = "OPS"
            end
        end
    end)
    addTerminalOption(rootSub, curSectorId, playerNum)
    addOpt(rootSub, KL.Util.safeText("ContextMenu_KL_ToggleHUD", "Toggle Sector HUD"), nil, function()
        if KL.HUD and type(KL.HUD.toggle) == "function" then
            KL.HUD.toggle()
        end
    end)

    -- 5. Debug Suite Toggle (available in -debug, Admin, or Sandbox KL_AllowDebugMenu)
    if KL.Util.isDebugAllowed(playerObj) then
        local dbgLabel = trimSubLabel(KL.Util.safeText("ContextMenu_KL_OpenDebug", "Debug Suite"))
        addOpt(rootSub, dbgLabel, nil, function()
            if KL.DebugUI and type(KL.DebugUI.toggle) == "function" then
                KL.DebugUI.toggle(playerNum)
            end
        end)
    end
end

local function onFillWorldObjectContextMenu(playerNum, context, worldObjects, test)
    local ok = pcall(buildMenu, playerNum, context, worldObjects, test)
    if not ok and KL.Log and type(KL.Log.warn) == "function" then
        pcall(KL.Log.warn, "UI", "Context menu build skipped")
    end
end

KL.ContextMenu.buildMenu = buildMenu
KL.ContextMenu.buildCompanionMenu = buildCompanionMenu
KL.ContextMenu.openSwapCompanionModal = openSwapCompanionModal

if type(Events) == "table" and Events.OnFillWorldObjectContextMenu
    and type(Events.OnFillWorldObjectContextMenu.Add) == "function" then
    pcall(Events.OnFillWorldObjectContextMenu.Add, onFillWorldObjectContextMenu)
end
