-- KL_UI_Debug.lua
-- In-game tabbed Debug Suite window (ISCollapsableWindow / ISPanel) providing
-- instant power/water toggles, enclave spawner & tactical blackboard inspector,
-- horde heat-map visualizer & drift trigger, live event console, and automated
-- test runner hook.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISLabel"
require "KL_Core"
pcall(require, "KL_Factions")
require "KL_Infrastructure"
require "KL_HordeDirector"
require "KL_NPC_Brain"
require "KL_MultiplayerSync"
require "KL_TestRunner"
pcall(require, "KL_BaseGrid")
pcall(require, "KL_AI_Tactics")
pcall(require, "KL_ExtractionBridge")
require "KL_UI_StationTerminal"
pcall(require, "KL_UI_Theme")
pcall(require, "KL_UI_Gamepad")

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.DebugUI = KnoxLegacy.DebugUI or {}

local KL = KnoxLegacy
local UI = KL.DebugUI

local _EVENT_ROTATION = {
    "ICE_STORM_SURGE",
    "TRANSFORMER_ARC_FIRE",
    "SUPPLY_CONVOY_DROP",
}
local _nextEventIdx = 1

local SHORT_TACTICAL_ROLES = {
    SUPPRESSOR = "SUP",
    FLANKER = "FLK",
    POINT = "PNT",
    MEDIC_SUPPORT = "MED",
    LOOKOUT = "LKT",
}

local ROLE_CHIP_ORDER = {
    { key = "SUPPRESSOR", tag = "SUP", r = 0.96, g = 0.62, b = 0.24 },
    { key = "FLANKER", tag = "FLK", r = 0.28, g = 0.82, b = 0.96 },
    { key = "POINT", tag = "PNT", r = 0.95, g = 0.38, b = 0.34 },
    { key = "MEDIC_SUPPORT", tag = "MED", r = 0.26, g = 0.90, b = 0.56 },
    { key = "LOOKOUT", tag = "LKT", r = 0.64, g = 0.72, b = 0.98 },
}

local function getTheme()
    return KL.UITheme
end

local function makeRgb(r, g, b)
    return { r, g, b, r = r, g = g, b = b }
end

local function getLocalPlayerObj()
    if KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        return KL.Util.getLocalPlayer()
    end
    if type(getSpecificPlayer) == "function" then
        local okS, sp = pcall(getSpecificPlayer, 0)
        if okS and sp then return sp end
    end
    return nil
end

local function factionStateColor(state)
    local st = string.upper(tostring(state or "NEUTRAL"))
    if st == "ALLIED" then
        return 0.22, 0.92, 0.56
    elseif st == "FRIENDLY" then
        return 0.48, 0.90, 0.44
    elseif st == "HOSTILE" then
        return 0.96, 0.32, 0.30
    end
    return 0.68, 0.78, 0.86
end

local function getLocalPlayerCoords()
    local p = getLocalPlayerObj()
    if p and type(p.getX) == "function" and type(p.getY) == "function" then
        local okX, x = pcall(function() return p:getX() end)
        local okY, y = pcall(function() return p:getY() end)
        if okX and okY and type(x) == "number" and type(y) == "number" then
            return x, y
        end
    end
    return 10618, 9312
end

-------------------------------------------------------------------------------
-- Thin nil-safe forwarders to KnoxLegacy.UITheme (no duplicated fallback logic)
-------------------------------------------------------------------------------
local function getViewportSize()
    local T = getTheme()
    if T and type(T.getViewportSize) == "function" then return T.getViewportSize() end
    return 1280, 720
end

local function fontHeight(font)
    local T = getTheme()
    if T and type(T.fontHeight) == "function" then return T.fontHeight(font) end
    return 15
end

local function measureTextX(font, text)
    local T = getTheme()
    if T and type(T.measureText) == "function" then return T.measureText(font, text) end
    if T and type(T.measureTextX) == "function" then return T.measureTextX(font, text) end
    return #tostring(text or "") * 7
end

local function measurePill(font, text)
    local T = getTheme()
    if T and type(T.measurePill) == "function" then return T.measurePill(font, text) end
    return math.floor(measureTextX(font, text)) + 14
end

local function truncateToWidth(font, text, maxW)
    local T = getTheme()
    if T and type(T.truncateToWidth) == "function" then return T.truncateToWidth(font, text, maxW) end
    return tostring(text or "")
end

local function responsiveWindowRect(prefW, prefH, minW, minH)
    local T = getTheme()
    if T and type(T.responsiveWindowRect) == "function" then
        return T.responsiveWindowRect(prefW, prefH, minW, minH)
    end
    return 16, 16, prefW or 780, prefH or 620
end

local function getExtractionStatus()
    local EB = KL.ExtractionBridge
    if type(EB) == "table" and type(EB.getStatus) == "function" then
        local ok, st = pcall(EB.getStatus)
        if ok and type(st) == "table" then
            return st
        end
    end
    return {
        available = false,
        active = false,
        simulated = false,
        mode = "ABSENT",
        powerBoost = false,
        readinessPct = 0,
        alliedSupportCount = 0,
        heatSpikesSent = 0,
    }
end

local function styleWindow(win)
    local T = getTheme()
    if T and type(T.styleWindow) == "function" then T.styleWindow(win) end
end

local function styleChildPanel(p)
    p.backgroundColor = { r = 0.04, g = 0.06, b = 0.09, a = 0.95 }
    p.borderColor = { r = 0.20, g = 0.32, b = 0.40, a = 0.86 }
end

local function styleButton(btn, variant)
    local T = getTheme()
    if T and type(T.styleButton) == "function" then T.styleButton(btn, variant) end
end

local function setTabActive(btn, isActive)
    local T = getTheme()
    if T and type(T.setTabActive) == "function" then T.setTabActive(btn, isActive) end
end

local function drawCard(panel, x, y, w, h, accentRgb, title, fontMed)
    local T = getTheme()
    if T and type(T.drawCard) == "function" then T.drawCard(panel, x, y, w, h, accentRgb, title, fontMed) end
end

local function drawPill(panel, text, x, y, r, g, b, font, h)
    local T = getTheme()
    if T and type(T.drawPill) == "function" then return T.drawPill(panel, text, x, y, r, g, b, font, h) end
    return measurePill(font, text) + 6
end

local function drawPillRight(panel, text, rightX, y, r, g, b, font, h)
    local T = getTheme()
    if T and type(T.drawPillRight) == "function" then return T.drawPillRight(panel, text, rightX, y, r, g, b, font, h) end
    return math.floor((tonumber(rightX) or 0) - measurePill(font, text)) - 6
end

local function drawBar(panel, x, y, w, h, frac, r, g, b, showMidTick)
    local T = getTheme()
    if T and type(T.drawBar) == "function" then T.drawBar(panel, x, y, w, h, frac, r, g, b, showMidTick) end
end

local function drawSectionHeader(panel, text, x, y, w, r, g, b, font)
    local T = getTheme()
    if T and type(T.drawSectionHeader) == "function" then T.drawSectionHeader(panel, text, x, y, w, r, g, b, font) end
end

local function statusColor(status)
    local T = getTheme()
    if T and type(T.statusColor) == "function" then return T.statusColor(status) end
    return 0.46, 0.54, 0.62
end

local function tierColor(tier)
    local T = getTheme()
    if T and type(T.tierColor) == "function" then return T.tierColor(tier) end
    return 0.62, 0.70, 0.78
end

local function postureColor(posture)
    local T = getTheme()
    if T and type(T.postureColor) == "function" then return T.postureColor(posture) end
    return 0.48, 0.95, 0.72
end

local function loadColor(ratio)
    local T = getTheme()
    if T and type(T.loadColor) == "function" then return T.loadColor(ratio) end
    return 0.28, 0.84, 0.62
end

local function threatColor(band)
    local b = string.upper(tostring(band or "QUIET"))
    if b == "CRITICAL" then return 0.98, 0.28, 0.28
    elseif b == "HIGH" then return 0.98, 0.56, 0.22
    elseif b == "ELEVATED" then return 0.96, 0.80, 0.26
    end
    local T = getTheme()
    if T and type(T.threatColor) == "function" then return T.threatColor(band) end
    return 0.66, 0.86, 0.74
end

-------------------------------------------------------------------------------
-- Action helpers
-------------------------------------------------------------------------------
local function newButton(x, y, w, h, label, target, fn, variant)
    local btn = ISButton:new(x, y, w, h, label, target, function(...)
        local ok = pcall(fn, ...)
        if not ok and KL.Log and type(KL.Log.warn) == "function" then
            pcall(KL.Log.warn, "DEBUG", "Debug action failed")
        end
    end)
    btn:initialise()
    styleButton(btn, variant)
    return btn
end

local function sendCmd(cmdKey, params)
    local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD[cmdKey]) or cmdKey
    if KL.Sync and type(KL.Sync.sendToServer) == "function" then
        KL.Sync.sendToServer(cmd, params)
    end
end

local function debugLog(message)
    if KL.Log and type(KL.Log.info) == "function" then
        pcall(KL.Log.info, "DEBUG", message)
    end
    if type(print) == "function" then
        pcall(print, "[KnoxLegacy] " .. tostring(message))
    end
end

local function inspectSurvivorModels()
    local EW = KL.EnclaveWorld
    if not EW or type(EW.getSpawnStats) ~= "function" then
        debugLog("Survivor models: spawn stats unavailable")
        return
    end
    local ok, st = pcall(EW.getSpawnStats)
    if not ok or type(st) ~= "table" then
        debugLog("Survivor models: spawn stats unavailable")
        return
    end
    local attempts = tonumber(st.attempts) or 0
    local successes = tonumber(st.successes) or 0
    local failures = tonumber(st.failures) or 0
    local living = tonumber(st.activeLiving) or 0
    local cooldown = tonumber(st.cooldownCount) or 0
    debugLog(string.format("Survivor models: living=%d fallback=%d cooldown=%d (attempts=%d successes=%d failures=%d)",
        living, failures, cooldown, attempts, successes, failures))
    if type(EW.inspectActiveActors) == "function" then
        local okI, lines = pcall(EW.inspectActiveActors)
        if okI and type(lines) == "table" then
            for i = 1, #lines do
                debugLog("ACTOR " .. tostring(lines[i]))
            end
        end
    end
end

local function deployTestCompound()
    local px, py = getLocalPlayerCoords()
    sendCmd("DEBUG_DEPLOY_COMPOUND", { x = math.floor(px), y = math.floor(py) })
    debugLog("Requested full bastion deployment (6 nodes)")
end

local function reloadNearestTurret()
    local BG = KL.BaseGrid
    if not BG or type(BG.findNearestNode) ~= "function" then
        debugLog("Turret reload: Base Grid unavailable")
        return
    end
    local px, py = getLocalPlayerCoords()
    local ok, node = pcall(BG.findNearestNode, px, py, 200, "AUTO_TURRET")
    if ok and type(node) == "table" and node.id ~= nil then
        sendCmd("RELOAD_TURRET", { nodeId = node.id, free = true })
        debugLog("Reloaded nearest turret (+12 rds)")
    else
        debugLog("Turret reload: no turret deployed within 200 tiles")
    end
end

local function triggerTestSupplyDrop()
    local BG = KL.BaseGrid
    if not BG or type(BG.findNearestNode) ~= "function" then
        debugLog("Supply drop: Base Grid unavailable")
        return
    end
    local px, py = getLocalPlayerCoords()
    local ok, node = pcall(BG.findNearestNode, px, py, 200, "SUPPLY_BEACON")
    if ok and type(node) == "table" and node.id ~= nil then
        sendCmd("REQUEST_SUPPLY_DROP", { nodeId = node.id })
        debugLog("Requested supply drop from nearest beacon")
    else
        debugLog("Supply drop: no beacon deployed within 200 tiles")
    end
end

local function openStationTerminal()
    if KL.StationTerminalUI and type(KL.StationTerminalUI.openForSector) == "function" then
        KL.StationTerminalUI.openForSector(nil)
    end
end

local function toMoralePercent(val)
    if type(val) ~= "number" then
        return nil
    end
    if val <= 1.01 then
        return math.floor(KL.Util.clamp(val, 0, 1) * 100 + 0.5)
    end
    return math.floor(KL.Util.clamp(val, 0, 100) + 0.5)
end

local function heatBandForValue(heat)
    local h = tonumber(heat) or 0
    if h >= 90 then
        return "CRITICAL"
    elseif h >= 60 then
        return "HIGH"
    elseif h >= 28 then
        return "ELEVATED"
    end
    return "QUIET"
end

local function classifyLogEntry(entry)
    local lvl = string.upper(tostring(entry.level or "INFO"))
    local msg = tostring(entry.message or "")
    local msgUp = string.upper(msg)
    if lvl == "ERROR" or string.find(msgUp, "[FAIL]", 1, true) or string.find(msgUp, "FAIL:", 1, true) then
        return 1.0, 0.36, 0.36, "FAIL"
    elseif lvl == "WARN" then
        return 1.0, 0.80, 0.30, "WARN"
    elseif lvl == "DEBUG" then
        return 0.58, 0.74, 0.88, "DEBUG"
    elseif string.find(msgUp, "[PASS]", 1, true)
        or (tostring(entry.category) == "TEST" and string.find(msgUp, "PASS", 1, true))
        or (tostring(entry.category) == "UI" and string.find(msgUp, "PASSED", 1, true)) then
        return 0.30, 0.94, 0.58, "PASS"
    end
    return 0.86, 0.92, 0.90, "INFO"
end

-------------------------------------------------------------------------------
-- Window Definition
-------------------------------------------------------------------------------
if type(ISCollapsableWindow) == "table" and type(ISCollapsableWindow.derive) == "function" then
    UI.Window = ISCollapsableWindow:derive("KL_DebugWindow")
    local Win = UI.Window

    function Win:new(x, y, w, h)
        local o = ISCollapsableWindow.new(self, x, y, w, h)
        o.title = KL.Util.safeText("UI_KL_DebugTitle", "Knox Legacy - Debug Suite")
        o.resizable = false
        o.moveWithMouse = true
        styleWindow(o)
        o.activeTab = "GRID"
        o.selectedEnclaveId = nil
        o.selectedFactionPairIdx = 1
        o.refreshTimer = 0
        o.lastTestResult = nil
        o._enclaveRowRects = {}
        o._gridRows = {}
        o._enclaveRows = {}
        o._hordeRows = {}
        o._logRows = {}
        o:setWantKeyEvents(false)
        return o
    end

    function Win:close()
        UI.close()
    end

    function Win:createChildren()
        ISCollapsableWindow.createChildren(self)
        local tabY = 24
        local tabW = math.floor((self.width - 20 - 18) / 4)
        local tabH = 26

        self.btnTabGrid = newButton(10, tabY, tabW, tabH, KL.Util.safeText("UI_KL_TabGrid", "Grid"), self, function() self:switchTab("GRID") end, "secondary")
        self:addChild(self.btnTabGrid)

        self.btnTabEnc = newButton(10 + (tabW + 6), tabY, tabW, tabH, KL.Util.safeText("UI_KL_TabEnclaves", "Enclaves"), self, function() self:switchTab("ENCLAVES") end, "secondary")
        self:addChild(self.btnTabEnc)

        self.btnTabHorde = newButton(10 + (tabW + 6) * 2, tabY, tabW, tabH, KL.Util.safeText("UI_KL_TabHorde", "Horde"), self, function() self:switchTab("HORDE") end, "secondary")
        self:addChild(self.btnTabHorde)

        self.btnTabLog = newButton(10 + (tabW + 6) * 3, tabY, tabW, tabH, KL.Util.safeText("UI_KL_TabLog", "Log & Tests"), self, function() self:switchTab("LOG") end, "secondary")
        self:addChild(self.btnTabLog)

        local bodyY = 56
        local bodyW = self.width - 20
        local bodyH = self.height - bodyY - 10

        self:buildGridPanel(10, bodyY, bodyW, bodyH)
        self:buildEnclavePanel(10, bodyY, bodyW, bodyH)
        self:buildHordePanel(10, bodyY, bodyW, bodyH)
        self:buildLogPanel(10, bodyY, bodyW, bodyH)

        self:switchTab("GRID")
    end

    function Win:attachTabPrerender(panel, tabKey)
        local parentWin = self
        local origPrerender = panel.prerender
        panel.prerender = function(panelSelf)
            if type(origPrerender) == "function" then
                origPrerender(panelSelf)
            end
            if parentWin and parentWin.activeTab == tabKey then
                local ok = pcall(parentWin.renderTabInPanel, parentWin, panelSelf, tabKey)
                if not ok and type(panelSelf.drawText) == "function" then
                    panelSelf:drawText("Debug data unavailable", 12, 108, 1.0, 0.45, 0.35, 1.0, UIFont and UIFont.Small or nil)
                end
            end
        end
    end

    function Win:buildGridPanel(x, y, w, h)
        local p = ISPanel:new(x, y, w, h)
        styleChildPanel(p)
        p:initialise()
        self:attachTabPrerender(p, "GRID")
        self:addChild(p)
        self.panelGrid = p

        local topW = math.floor((w - 16 - 18) / 4)
        local topW4 = math.max(96, w - 8 - (8 + (topW + 6) * 3))
        local gR1 = {}
        local gR2 = {}
        local gR3 = {}
        local function addG(row, btn)
            p:addChild(btn)
            row[#row + 1] = btn
            return btn
        end
        addG(gR1, newButton(8, 8, topW, 24, "All Power ON", self, function()
            sendCmd("DEBUG_TOGGLE_UTILITY", { sectorId = "ALL", utilityType = "power", isOnline = true })
        end, "success"))

        addG(gR1, newButton(8 + (topW + 6), 8, topW, 24, "All Power OFF", self, function()
            sendCmd("DEBUG_TOGGLE_UTILITY", { sectorId = "ALL", utilityType = "power", isOnline = false })
        end, "danger"))

        addG(gR1, newButton(8 + (topW + 6) * 2, 8, topW, 24, "All Water ON", self, function()
            sendCmd("DEBUG_TOGGLE_UTILITY", { sectorId = "ALL", utilityType = "water", isOnline = true })
        end, "primary"))

        addG(gR1, newButton(8 + (topW + 6) * 3, 8, topW4, 24, "All Water OFF", self, function()
            sendCmd("DEBUG_TOGGLE_UTILITY", { sectorId = "ALL", utilityType = "water", isOnline = false })
        end, "warn"))

        -- Row 2: Station Terminal + v2.2 Grid & Extraction Bridge Controls
        addG(gR2, newButton(8, 38, topW, 24, "Open Station Terminal", self, function()
            openStationTerminal()
        end, "primary"))

        addG(gR2, newButton(8 + (topW + 6), 38, topW, 24, "Force Brownout", self, function()
            local px, py = getLocalPlayerCoords()
            local sid = (KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function")
                and KL.Infrastructure.getSectorIdForCoords(px, py) or nil
            sendCmd("DEBUG_FORCE_BROWNOUT", { sectorId = sid })
            debugLog("Requested sector brownout (" .. tostring(sid or "nearest") .. ")")
        end, "warn"))

        addG(gR2, newButton(8 + (topW + 6) * 2, 38, topW, 24, "Restore All Sectors", self, function()
            sendCmd("DEBUG_RESTORE_ALL_SECTORS", {})
            debugLog("Requested full grid restore across all sectors")
        end, "success"))

        self.btnToggleExtraction = newButton(8 + (topW + 6) * 3, 38, topW4, 24, "Toggle Extraction", self, function()
            local px, py = getLocalPlayerCoords()
            local sid = (KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function")
                and KL.Infrastructure.getSectorIdForCoords(px, py) or nil
            sendCmd("DEBUG_TOGGLE_EXTRACTION", { sectorId = sid, x = math.floor(px), y = math.floor(py) })
            debugLog("Toggled Extraction Bridge simulation (" .. tostring(sid or "sector") .. ")")
        end, "primary")
        self._lastExtractBtnActive = nil
        addG(gR2, self.btnToggleExtraction)

        local footY = h - 34
        local footW = math.floor((w - 16 - 18) / 4)
        addG(gR3, newButton(8, footY, footW, 26, "Toggle Power", self, function()
            local px, py = getLocalPlayerCoords()
            local sid = KL.Infrastructure.getSectorIdForCoords(px, py)
            local nowOn = KL.Infrastructure.isPowerOnline(sid)
            sendCmd("DEBUG_TOGGLE_UTILITY", { sectorId = sid, utilityType = "power", isOnline = not nowOn })
        end, "primary"))

        addG(gR3, newButton(8 + (footW + 6), footY, footW, 26, "Toggle Water", self, function()
            local px, py = getLocalPlayerCoords()
            local sid = KL.Infrastructure.getSectorIdForCoords(px, py)
            local nowOn = KL.Infrastructure.isWaterOnline(sid)
            sendCmd("DEBUG_TOGGLE_UTILITY", { sectorId = sid, utilityType = "water", isOnline = not nowOn })
        end, "primary"))

        addG(gR3, newButton(8 + (footW + 6) * 2, footY, footW, 26, KL.Util.safeText("UI_KL_TripBreaker", "Trip Nearest Breaker"), self, function()
            local px, py = getLocalPlayerCoords()
            local sid = KL.Infrastructure.getSectorIdForCoords(px, py)
            sendCmd("DEBUG_TRIP_BREAKER", { sectorId = sid, utilityType = "power" })
        end, "warn"))

        addG(gR3, newButton(8 + (footW + 6) * 3, footY, math.max(100, w - 8 - (8 + (footW + 6) * 3)), 26, KL.Util.safeText("UI_KL_TriggerEvent", "Trigger Event"), self, function()
            local kind = _EVENT_ROTATION[_nextEventIdx]
            _nextEventIdx = (_nextEventIdx % #_EVENT_ROTATION) + 1
            sendCmd("DEBUG_TRIGGER_EVENT", { eventKind = kind })
        end, "danger"))
        self._gridRows = { gR1, gR2, gR3 }
    end

    function Win:buildEnclavePanel(x, y, w, h)
        local p = ISPanel:new(x, y, w, h)
        styleChildPanel(p)
        p:initialise()
        self:attachTabPrerender(p, "ENCLAVES")
        local parentWin = self
        p.onMouseDown = function(panelSelf, mx, my)
            if parentWin and type(parentWin.handleEnclaveListClick) == "function" then
                if parentWin:handleEnclaveListClick(mx or 0, my or 0) then
                    return true
                end
            end
            if type(ISPanel.onMouseDown) == "function" then
                return ISPanel.onMouseDown(panelSelf, mx, my)
            end
            return false
        end
        self:addChild(p)
        self.panelEnclaves = p

        -- Row 1: Spawning & Overlay / Diagnostics
        local colW = math.floor((w - 16 - 18) / 4)
        local eR1, eR2, eR3, eR4 = {}, {}, {}, {}
        local function addE(row, btn)
            p:addChild(btn)
            row[#row + 1] = btn
            return btn
        end
        addE(eR1, newButton(8, 8, colW, 24, KL.Util.safeText("UI_KL_SpawnEnclave", "Spawn Enclave Here"), self, function()
            local px, py = getLocalPlayerCoords()
            sendCmd("DEBUG_SPAWN_ENCLAVE", { x = px + 2, y = py + 2, memberCount = 4 })
        end, "success"))

        addE(eR1, newButton(8 + (colW + 6), 8, colW, 24, KL.Util.safeText("UI_KL_ToggleAIOverlay", "Toggle AI Visualizer"), self, function()
            KL.DebugFlags.showEnclaveOverlay = not KL.DebugFlags.showEnclaveOverlay
            KL.Log.info("DEBUG", "Enclave AI visualizer -> " .. tostring(KL.DebugFlags.showEnclaveOverlay))
        end, "primary"))

        addE(eR1, newButton(8 + (colW + 6) * 2, 8, colW, 24, KL.Util.safeText("UI_KL_SpawnDistress", "Spawn Distress Call"), self, function()
            local px, py = getLocalPlayerCoords()
            sendCmd("DEBUG_SPAWN_DISTRESS", { x = px, y = py })
        end, "warn"))

        addE(eR1, newButton(8 + (colW + 6) * 3, 8, math.max(110, w - 8 - (8 + (colW + 6) * 3)), 24, "Inspect Survivor Models", self, function()
            inspectSurvivorModels()
        end, "secondary"))

        -- Row 2: World / Bastion / Turret / Cycle
        local bastW = math.floor(colW * 1.25)
        local dropW = math.floor(colW * 0.92)
        local rldW = math.floor(colW * 0.98)
        local cycX = 8 + bastW + 6 + dropW + 6 + rldW + 6
        local cycW = math.max(92, w - 8 - cycX)

        addE(eR2, newButton(8, 38, bastW, 24, "Deploy Full Bastion (6 Nodes)", self, function()
            deployTestCompound()
        end, "primary"))

        addE(eR2, newButton(8 + bastW + 6, 38, dropW, 24, "Trigger Supply Drop", self, function()
            triggerTestSupplyDrop()
        end, "success"))

        addE(eR2, newButton(8 + bastW + 6 + dropW + 6, 38, rldW, 24, "Reload Nearest Turret", self, function()
            reloadNearestTurret()
        end, "warn"))

        addE(eR2, newButton(cycX, 38, cycW, 24, "Cycle Enclave", self, function()
            self:cycleSelectedEnclave()
        end, "secondary"))

        -- Row 3: Selected Enclave Teleport & Force Request
        local tpW = math.max(144, math.min(186, colW + 10))
        local rqW = math.max(126, math.min(160, colW))
        addE(eR3, newButton(8, 68, tpW, 24, "Teleport to Enclave", self, function()
            self:teleportToSelectedEnclave()
        end, "primary"))

        addE(eR3, newButton(8 + tpW + 6, 68, rqW, 24, "Force Request", self, function()
            self:forceRequestForSelectedEnclave()
        end, "warn"))
        self._enclaveRow3Right = 8 + tpW + 6 + rqW

        -- Faction Matrix & Affinity Editor (anchored above footer, zero overlap at 1280x800)
        local footY = h - 34
        local fmH = 112
        local fmLocalY = footY - fmH - 6
        self._fmLocalY = fmLocalY
        self._fmCardH = fmH

        local eR_fmNav = {}
        local navBtnW = 92
        local navY = fmLocalY + 25
        addE(eR_fmNav, newButton(16, navY, navBtnW, 22, "< Prev Pair", self, function()
            self:stepFactionPair(-1)
        end, "secondary"))
        addE(eR_fmNav, newButton(w - 16 - navBtnW, navY, navBtnW, 22, "Next Pair >", self, function()
            self:stepFactionPair(1)
        end, "secondary"))
        self._fmNavLeft = 16 + navBtnW + 6
        self._fmNavRight = w - 16 - navBtnW - 6

        local eR_fmAct = {}
        local actY = fmLocalY + 53
        local fmSpecs = {
            { lbl = "-25",           w = 58,  var = "danger",    fn = function() self:applyFactionRelation({ delta = -25 }) end },
            { lbl = "+25",           w = 58,  var = "success",   fn = function() self:applyFactionRelation({ delta = 25 }) end },
            { lbl = "Hostile (-75)", w = 114, var = "danger",    fn = function() self:applyFactionRelation({ score = -75 }) end },
            { lbl = "Neutral (0)",   w = 104, var = "secondary", fn = function() self:applyFactionRelation({ score = 0 }) end },
            { lbl = "Allied (+80)",  w = 110, var = "success",   fn = function() self:applyFactionRelation({ score = 80 }) end },
            { lbl = "+25 Affinity",  w = 148, var = "primary",   fn = function() self:boostTargetAffinity(25) end },
        }
        local fmGap = 6
        local fmInnerW = w - 32
        local fmPrefSum = 0
        for i = 1, #fmSpecs do
            fmPrefSum = fmPrefSum + fmSpecs[i].w
        end
        local fmAvail = fmInnerW - fmGap * (#fmSpecs - 1)
        local fmScale = (fmPrefSum > 0) and (fmAvail / fmPrefSum) or 1.0
        local fx = 16
        for i = 1, #fmSpecs do
            local sp = fmSpecs[i]
            local bw = (i == #fmSpecs)
                and math.max(92, (w - 16) - fx)
                or math.max(48, math.floor(sp.w * fmScale))
            addE(eR_fmAct, newButton(fx, actY, bw, 24, sp.lbl, self, sp.fn, sp.var))
            fx = fx + bw + fmGap
        end

        -- Footer: Diplomacy & Raid actions
        local footW = math.floor((w - 16 - 24) / 5)
        addE(eR4, newButton(8, footY, footW, 26, "Set HOSTILE", self, function()
            self:applyNearestRelation("HOSTILE")
        end, "danger"))

        addE(eR4, newButton(8 + (footW + 6), footY, footW, 26, "Set NEUTRAL", self, function()
            self:applyNearestRelation("NEUTRAL")
        end, "secondary"))

        addE(eR4, newButton(8 + (footW + 6) * 2, footY, footW, 26, "Set ALLIED", self, function()
            self:applyNearestRelation("ALLIED")
        end, "success"))

        addE(eR4, newButton(8 + (footW + 6) * 3, footY, footW, 26, KL.Util.safeText("UI_KL_LaunchRaid", "Launch Raid"), self, function()
            local px, py = getLocalPlayerCoords()
            sendCmd("DEBUG_LAUNCH_RAID", { x = px, y = py })
        end, "warn"))

        addE(eR4, newButton(8 + (footW + 6) * 4, footY, math.max(96, w - 8 - (8 + (footW + 6) * 4)), 26, KL.Util.safeText("UI_KL_CallReinforceBtn", "Reinforcements"), self, function()
            sendCmd("CALL_REINFORCEMENTS", {})
        end, "primary"))
        self._enclaveRows = { eR1, eR2, eR3, eR_fmNav, eR_fmAct, eR4 }
    end

    function Win:handleEnclaveListClick(mx, my)
        if self.activeTab ~= "ENCLAVES" or type(self._enclaveRowRects) ~= "table" then
            return false
        end
        for i = 1, #self._enclaveRowRects do
            local r = self._enclaveRowRects[i]
            if r and mx >= r.x and mx <= (r.x + r.w) and my >= r.y and my <= (r.y + r.h) then
                self.selectedEnclaveId = r.id
                return true
            end
        end
        return false
    end

    function Win:onMouseDown(x, y)
        if self.activeTab == "ENCLAVES" and self.panelEnclaves then
            local lx = (x or 0) - (tonumber(self.panelEnclaves.x) or 10)
            local ly = (y or 0) - (tonumber(self.panelEnclaves.y) or 56)
            if self:handleEnclaveListClick(lx, ly) then
                return true
            end
        end
        if type(ISCollapsableWindow.onMouseDown) == "function" then
            return ISCollapsableWindow.onMouseDown(self, x, y)
        end
        return false
    end

    function Win:cycleSelectedEnclave()
        local enclaves = (KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function")
            and (KL.NPCBrain.getEnclaves() or {}) or {}
        local ids = KL.Util.sortedKeys(enclaves)
        if #ids == 0 then
            self.selectedEnclaveId = nil
            return
        end
        local curIdx = 0
        for i = 1, #ids do
            if ids[i] == self.selectedEnclaveId then
                curIdx = i
                break
            end
        end
        self.selectedEnclaveId = ids[(curIdx % #ids) + 1]
    end

    function Win:resolveSelectedEnclave(enclaves, ids, px, py)
        if self.selectedEnclaveId and enclaves[self.selectedEnclaveId] then
            return enclaves[self.selectedEnclaveId]
        end
        local bestEnc, bestDist = nil, math.huge
        for i = 1, #ids do
            local enc = enclaves[ids[i]]
            if enc then
                local d = KL.Util.dist2D(px, py, enc.x or 0, enc.y or 0)
                if d < bestDist then
                    bestDist = d
                    bestEnc = enc
                end
            end
        end
        if bestEnc then
            self.selectedEnclaveId = bestEnc.id
        end
        return bestEnc
    end

    function Win:getCurrentSelectedEnclave()
        local px, py = getLocalPlayerCoords()
        local enclaves = (KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function")
            and (KL.NPCBrain.getEnclaves() or {}) or {}
        local ids = KL.Util.sortedKeys(enclaves)
        return self:resolveSelectedEnclave(enclaves, ids, px, py)
    end

    function Win:teleportToSelectedEnclave()
        local target = self:getCurrentSelectedEnclave()
        if target and target.id then
            sendCmd("DEBUG_TELEPORT_ENCLAVE", { enclaveId = target.id })
            debugLog("Requested teleport to enclave " .. tostring(target.name or target.id))
        else
            debugLog("Teleport skipped: no active enclave selected")
        end
    end

    function Win:forceRequestForSelectedEnclave()
        local target = self:getCurrentSelectedEnclave()
        if target and target.id then
            sendCmd("DEBUG_FORCE_REQUEST", { enclaveId = target.id })
            debugLog("Requested forced service request for " .. tostring(target.name or target.id))
        else
            debugLog("Force request skipped: no active enclave selected")
        end
    end

    function Win:applyNearestRelation(tier)
        local target = self:getCurrentSelectedEnclave()
        if target and target.id then
            sendCmd("DEBUG_SET_RELATION", { enclaveId = target.id, tier = tier })
        end
    end

    function Win:getFactionPairs()
        if KL.Factions and type(KL.Factions.getMatrixSummary) == "function" then
            local ok, list = pcall(KL.Factions.getMatrixSummary)
            if ok and type(list) == "table" then
                return list
            end
        end
        return {}
    end

    function Win:getSelectedFactionPair()
        local list = self:getFactionPairs()
        if #list == 0 then
            return nil, 0, 0
        end
        local idx = math.floor(tonumber(self.selectedFactionPairIdx) or 1)
        if idx < 1 then idx = 1 end
        if idx > #list then idx = #list end
        self.selectedFactionPairIdx = idx
        return list[idx], idx, #list
    end

    function Win:stepFactionPair(delta)
        local list = self:getFactionPairs()
        if #list == 0 then
            self.selectedFactionPairIdx = 1
            return nil
        end
        local cur = math.floor(tonumber(self.selectedFactionPairIdx) or 1)
        if cur < 1 or cur > #list then
            cur = 1
        end
        local nextIdx = ((cur - 1 + (tonumber(delta) or 1)) % #list) + 1
        self.selectedFactionPairIdx = nextIdx
        return list[nextIdx]
    end

    function Win:applyFactionRelation(opts)
        local pair = self:getSelectedFactionPair()
        if not pair or not pair.a or not pair.b then
            debugLog("Faction relation update skipped: faction matrix unavailable")
            return
        end
        local o = type(opts) == "table" and opts or {}
        local targetScore
        if o.score ~= nil then
            targetScore = KL.Util.clamp(tonumber(o.score) or 0, -100, 100)
        else
            local base = tonumber(pair.score) or 0
            targetScore = KL.Util.clamp(base + (tonumber(o.delta) or 0), -100, 100)
        end
        sendCmd("DEBUG_SET_FACTION_REL", {
            factionA = pair.a,
            factionB = pair.b,
            score = targetScore,
            delta = o.delta,
        })
        debugLog(string.format("Faction relation %s <-> %s -> %d", tostring(pair.a), tostring(pair.b), math.floor(targetScore + 0.5)))
    end

    function Win:getTargetAffinityAgent()
        if not KL.NPCBrain then
            return nil
        end
        local px, py = getLocalPlayerCoords()
        if type(KL.NPCBrain.findNearestAgent) == "function" then
            local near = KL.NPCBrain.findNearestAgent(px, py, 24)
            if near then
                return near
            end
        end
        local selEnc = self:getCurrentSelectedEnclave()
        if selEnc and type(selEnc.memberIds) == "table" and #selEnc.memberIds > 0
            and type(KL.NPCBrain.getAgent) == "function" then
            for i = 1, #selEnc.memberIds do
                local ag = KL.NPCBrain.getAgent(selEnc.memberIds[i])
                if ag then
                    return ag
                end
            end
        end
        if type(KL.NPCBrain.findNearestAgent) == "function" then
            return KL.NPCBrain.findNearestAgent(px, py, 999999)
        end
        return nil
    end

    function Win:boostTargetAffinity(delta)
        local ag = self:getTargetAffinityAgent()
        if not ag or ag.id == nil then
            debugLog("Affinity boost skipped: no active survivor found")
            return
        end
        local amt = tonumber(delta) or 25
        sendCmd("DEBUG_SET_AFFINITY", {
            agentId = ag.id,
            delta = amt,
        })
        debugLog(string.format("Adjusted personal affinity for %s (%+d)", tostring(ag.name or ag.id), math.floor(amt + 0.5)))
    end

    function Win:buildHordePanel(x, y, w, h)
        local p = ISPanel:new(x, y, w, h)
        styleChildPanel(p)
        p:initialise()
        self:attachTabPrerender(p, "HORDE")
        self:addChild(p)
        self.panelHorde = p

        local isHeatOn = (KL.DebugFlags and (KL.DebugFlags.showHordeOverlay == true or KL.DebugFlags.showHeatMap == true)) == true
        local btnLbl = isHeatOn and "Heat-Map Overlay: ON" or "Heat-Map Overlay: OFF"
        self.btnToggleHeatMap = newButton(8, 8, 194, 26, btnLbl, self, function()
            local nextState = not (KL.DebugFlags.showHordeOverlay == true or KL.DebugFlags.showHeatMap == true)
            KL.DebugFlags.showHordeOverlay = nextState
            KL.DebugFlags.showHeatMap = nextState
            KL.Log.info("DEBUG", "Horde heat-map overlay -> " .. tostring(nextState))
        end, isHeatOn and "success" or "primary")
        self._lastHeatMapBtnState = isHeatOn
        p:addChild(self.btnToggleHeatMap)

        local hDrift = newButton(208, 8, 160, 26, KL.Util.safeText("UI_KL_TriggerDrift", "Trigger Horde Drift"), self, function()
            local px, py = getLocalPlayerCoords()
            sendCmd("DEBUG_TRIGGER_HORDE", { x = px, y = py, intensity = 160 })
        end, "danger")
        p:addChild(hDrift)

        local hDecoy = newButton(374, 8, 152, 26, "Spawn Test Decoy", self, function()
            local px, py = getLocalPlayerCoords()
            sendCmd("DEBUG_SPAWN_DECOY", { x = math.floor(px), y = math.floor(py) })
            debugLog("Requested test decoy beacon at player position")
        end, "primary")
        p:addChild(hDecoy)
        self._hordeRows = { { self.btnToggleHeatMap, hDrift, hDecoy } }
    end

    function Win:buildLogPanel(x, y, w, h)
        local p = ISPanel:new(x, y, w, h)
        styleChildPanel(p)
        p:initialise()
        self:attachTabPrerender(p, "LOG")
        self:addChild(p)
        self.panelLog = p

        local lRun = newButton(8, 8, 134, 26, KL.Util.safeText("UI_KL_RunTests", "Run Test Suite"), self, function()
            local res = KL.Tests.runAll()
            self.lastTestResult = res
            KL.Log.info("UI", res.summary)
        end, "success")
        p:addChild(lRun)

        local lClr = newButton(148, 8, 96, 26, KL.Util.safeText("UI_KL_ClearLog", "Clear Log"), self, function()
            KL.Log.clear()
        end, "warn")
        p:addChild(lClr)

        local lIntel = newButton(250, 8, 198, 26, KL.Util.safeText("UI_KL_OpenIntelBtn", "Open Intel & Milestones"), self, function()
            if KL.IntelUI and type(KL.IntelUI.toggle) == "function" then
                KL.IntelUI.toggle(self._klPlayerNum)
            end
        end, "primary")
        p:addChild(lIntel)

        local lHud = newButton(454, 8, math.max(120, w - 462), 26, KL.Util.safeText("UI_KL_ToggleHUD", "Toggle Sector HUD"), self, function()
            if KL.HUD and type(KL.HUD.toggle) == "function" then
                KL.HUD.toggle()
            else
                KL.DebugFlags.showSectorHUD = not KL.DebugFlags.showSectorHUD
            end
        end, "secondary")
        p:addChild(lHud)
        self._logRows = { { lRun, lClr, lIntel, lHud } }
    end

    function Win:switchTab(tab)
        self.activeTab = tab
        if self.panelGrid then self.panelGrid:setVisible(tab == "GRID") end
        if self.panelEnclaves then self.panelEnclaves:setVisible(tab == "ENCLAVES") end
        if self.panelHorde then self.panelHorde:setVisible(tab == "HORDE") end
        if self.panelLog then self.panelLog:setVisible(tab == "LOG") end
        setTabActive(self.btnTabGrid, tab == "GRID")
        setTabActive(self.btnTabEnc, tab == "ENCLAVES")
        setTabActive(self.btnTabHorde, tab == "HORDE")
        setTabActive(self.btnTabLog, tab == "LOG")
    end

    function Win:render()
        ISCollapsableWindow.render(self)
        if KL.UIGamepad and type(KL.UIGamepad.drawOverlay) == "function" then
            pcall(KL.UIGamepad.drawOverlay, self)
        end
    end

    function Win:renderGridSectorRow(panel, font, sec, sid, idx, curSectorId, layout)
        local p = sec.power or {}
        local w = sec.water or {}
        local ry = layout.rowStartY + (idx - 1) * layout.rowStep
        local rh = layout.rowStep - 2
        local isHere = (curSectorId == sid)

        if type(panel.drawRect) == "function" then
            if isHere then
                panel:drawRect(layout.ix, ry, layout.iw, rh, 0.44, 0.12, 0.28, 0.36)
                panel:drawRect(layout.ix, ry, 2, rh, 0.96, 0.34, 0.86, 0.96)
            elseif (idx % 2) == 1 then
                panel:drawRect(layout.ix, ry, layout.iw, rh, 0.38, 0.09, 0.13, 0.18)
            else
                panel:drawRect(layout.ix, ry, layout.iw, rh, 0.18, 0.05, 0.07, 0.10)
            end
        end

        local fSmH = layout.fSmH or fontHeight(font)
        local pillH = layout.pillH or math.max(16, fSmH + 2)
        local textY = ry + math.max(1, math.floor((rh - fSmH) * 0.5))
        local pillY = ry + math.max(1, math.floor((rh - pillH) * 0.5))
        local barY = ry + math.max(2, math.floor((rh - 8) * 0.5))

        -- Sector Name
        local sr, sg, sb = isHere and 0.98 or 0.88, isHere and 0.96 or 0.92, isHere and 0.72 or 0.90
        panel:drawText(truncateToWidth(font, tostring(sec.name or sid), math.max(50, layout.colPwr - layout.colSec - 6)),
            layout.colSec, textY, sr, sg, sb, 1.0, font)

        -- Power status pill
        local pState = p.breakerTripped and "TRIPPED" or tostring(p.status or "OFFLINE")
        local pr, pg, pb = statusColor(pState)
        drawPill(panel, pState, layout.colPwr, pillY, pr, pg, pb, font, pillH)

        -- Integrity bar + pct (measured width)
        local integ = KL.Util.clamp(tonumber(p.integrity) or 0, 0, 100)
        local pctStr = string.format("%.0f%%", integ)
        local intPctW = math.max(36, math.floor(measureTextX(font, "100%")) + 8)
        local intBarW = math.max(32, (layout.colLoad - layout.colInt) - intPctW - 6)
        drawBar(panel, layout.colInt, barY, intBarW, 8, integ / 100.0, pr, pg, pb, false)
        panel:drawText(pctStr, layout.colInt + intBarW + 5, textY, 0.82, 0.88, 0.90, 1.0, font)

        -- Grid load bar + kW (measured width)
        local loadKw = tonumber(p.loadKw) or 0
        local capKw = tonumber(p.capacityKw) or 0
        local lRatio = (capKw > 0) and KL.Util.clamp(loadKw / capKw, 0, 1) or 0
        local lr, lg, lb = loadColor(lRatio)
        local kwStr = string.format("%d/%dkW", math.floor(loadKw + 0.5), math.floor(capKw + 0.5))
        local kwW = math.max(60, math.floor(measureTextX(font, kwStr)) + 8)
        local ldBarW = math.max(26, (layout.colWtr - layout.colLoad) - kwW - 6)
        drawBar(panel, layout.colLoad, barY, ldBarW, 8, lRatio, lr, lg, lb, false)
        panel:drawText(kwStr, layout.colLoad + ldBarW + 5, textY, 0.80, 0.86, 0.90, 1.0, font)

        -- Water pill
        local wState = w.breakerTripped and "TRIPPED" or tostring(w.status or "OFFLINE")
        local wr, wg, wb = statusColor(wState)
        local wShort = (wState == "ONLINE") and string.format("ON %.0f%%", tonumber(w.integrity) or 0)
            or ((wState == "OFFLINE") and "OFF" or wState)
        drawPill(panel, wShort, layout.colWtr, pillY, wr, wg, wb, font, pillH)

        -- Compact flags
        local flgX = layout.colFlg
        local flags = {}
        if p.brownoutActive then flags[#flags + 1] = { "BRN", 0.96, 0.68, 0.24 } end
        if (tonumber(p.tieLineAssistKw) or 0) > 0 then flags[#flags + 1] = { "TIE", 0.34, 0.82, 0.96 } end
        if (tonumber(p.fuelOverrideHours) or 0) > 0 then flags[#flags + 1] = { "OVR", 0.98, 0.84, 0.30 } end
        if #flags == 0 then
            panel:drawText("-", flgX + 4, textY, 0.44, 0.52, 0.58, 1.0, font)
        else
            for fi = 1, #flags do
                local fl = flags[fi]
                if flgX + measurePill(font, fl[1]) <= layout.flgMaxX then
                    flgX = flgX + drawPill(panel, fl[1], flgX, pillY, fl[2], fl[3], fl[4], font, pillH)
                end
            end
        end
    end

    function Win:renderExtractionStrip(panel, font, cardX, stripY, cardW, stripH)
        local ext = getExtractionStatus()
        local mode = string.upper(tostring(ext.mode or "ABSENT"))
        local active = (ext.active == true)
        local boost = (ext.powerBoost == true)
        local rdy = math.floor(KL.Util.clamp(tonumber(ext.readinessPct) or 0, 0, 100) + 0.5)
        local allies = math.floor(tonumber(ext.alliedSupportCount) or 0)
        local spikes = math.floor(tonumber(ext.heatSpikesSent) or 0)

        if self.btnToggleExtraction and self._lastExtractBtnActive ~= active then
            self._lastExtractBtnActive = active
            styleButton(self.btnToggleExtraction, active and "warn" or "primary")
        end

        local mr, mg, mb = 0.54, 0.62, 0.70
        if mode == "EXTERNAL" then
            mr, mg, mb = 0.24, 0.90, 0.56
        elseif mode == "SIMULATED" then
            mr, mg, mb = 0.98, 0.76, 0.26
        end
        local ar, ag, ab = active and 0.26 or 0.52, active and 0.88 or 0.60, active and 0.68 or 0.68
        drawCard(panel, cardX, stripY, cardW, stripH, active and makeRgb(ar, ag, ab) or makeRgb(mr, mg, mb), nil, nil)

        local fSmH = fontHeight(font)
        local pillH = math.max(17, fSmH + 2)
        local ix = cardX + 10
        local py = stripY + math.max(3, math.floor((stripH - pillH) * 0.5))
        local ty = stripY + math.max(3, math.floor((stripH - fSmH) * 0.5))
        local rightEdge = cardX + cardW - 10

        local lbl = "EXTRACT"
        panel:drawText(lbl, ix, ty, 0.64, 0.80, 0.90, 1.0, font)
        local cx = ix + math.floor(measureTextX(font, lbl)) + 8
        cx = cx + drawPill(panel, mode, cx, py, mr, mg, mb, font, pillH)
        cx = cx + drawPill(panel, active and "ACTIVE" or "IDLE", cx, py, ar, ag, ab, font, pillH)
        local br, bg, bb = boost and 0.24 or 0.74, boost and 0.88 or 0.62, boost and 0.54 or 0.36
        cx = cx + drawPill(panel, boost and "PWR BOOST" or "NO BOOST", cx, py, br, bg, bb, font, pillH)

        local stats = string.format("RDY %d%% | ALLIES %d | HEAT %d", rdy, allies, spikes)
        panel:drawText(truncateToWidth(font, stats, math.max(60, rightEdge - cx - 2)), cx + 2, ty, 0.86, 0.92, 0.95, 1.0, font)
    end

    function Win:renderGridTab(panel, font, cardX, cardW, panelBottom)
        local fSmH = fontHeight(font)
        local pillH = math.max(16, fSmH + 2)
        local px, py = getLocalPlayerCoords()
        local curSectorId = (KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function")
            and KL.Infrastructure.getSectorIdForCoords(px, py) or nil
        local sectors = (KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function")
            and (KL.Infrastructure.getSectors() or {}) or {}
        local ids = KL.Util.sortedKeys(sectors)

        local pwrOn, wtrOn = 0, 0
        for i = 1, #ids do
            local sec = sectors[ids[i]]
            if sec and sec.power and (sec.power.status == "ONLINE" or sec.power.status == "OVERRIDE") and not sec.power.breakerTripped then
                pwrOn = pwrOn + 1
            end
            if sec and sec.water and (sec.water.status == "ONLINE" or sec.water.status == "OVERRIDE") and not sec.water.breakerTripped then
                wtrOn = wtrOn + 1
            end
        end

        -- Compact Extraction Bridge status strip below Row 2 buttons (panel-local y=68)
        local stripY = 68
        local stripH = math.max(32, pillH + 12)
        self:renderExtractionStrip(panel, font, cardX, stripY, cardW, stripH)

        -- Main Sector Telemetry Card (bounded cleanly above Regional Event & footer buttons)
        local evCardH = math.max(38, pillH + 16)
        local secCardY = stripY + stripH + 6
        local evCardY = panelBottom - 40 - evCardH - 6
        local secCardH = math.max(120, evCardY - secCardY - 6)
        drawCard(panel, cardX, secCardY, cardW, secCardH, makeRgb(0.26, 0.78, 0.92), nil, nil)

        local ix, iw = cardX + 10, cardW - 20
        local rightEdge = cardX + cardW - 10
        local wtrTxt = string.format("WTR %d/%d", wtrOn, #ids)
        local pwrTxt = string.format("PWR %d/%d", pwrOn, #ids)
        local cntStr = tostring(#ids) .. " SECTORS"
        local rx = drawPillRight(panel, wtrTxt, rightEdge, secCardY + 5,
            wtrOn > 0 and 0.28 or 0.56, wtrOn > 0 and 0.76 or 0.62, wtrOn > 0 and 0.94 or 0.68, font, pillH)
        rx = drawPillRight(panel, pwrTxt, rx, secCardY + 5,
            pwrOn > 0 and 0.24 or 0.56, pwrOn > 0 and 0.88 or 0.62, pwrOn > 0 and 0.54 or 0.68, font, pillH)
        local cntW = math.floor(measureTextX(font, cntStr))
        rx = rx - cntW - 6
        panel:drawText(cntStr, rx, secCardY + 6, 0.64, 0.76, 0.82, 1.0, font)
        drawSectionHeader(panel, "SECTOR INFRASTRUCTURE TELEMETRY", ix, secCardY + 6, math.max(80, rx - ix - 8), 0.52, 0.88, 0.96, font)

        local hdrY = secCardY + 5 + math.max(fSmH, pillH) + 5
        local rowStartY = hdrY + fSmH + 4
        local minStep = math.max(21, pillH + 4)
        local maxRows = math.max(1, math.min(#ids, math.floor((secCardY + secCardH - 6 - rowStartY) / minStep)))
        local layout = {
            fSmH = fSmH,
            pillH = pillH,
            ix = ix,
            iw = iw,
            colSec = ix + 4,
            colPwr = ix + math.floor(iw * 0.19),
            colInt = ix + math.floor(iw * 0.34),
            colLoad = ix + math.floor(iw * 0.52),
            colWtr = ix + math.floor(iw * 0.72),
            colFlg = ix + math.floor(iw * 0.85),
            flgMaxX = cardX + cardW - 12,
            rowStartY = rowStartY,
            rowStep = (#ids > 0) and math.min(28, math.max(minStep, math.floor((secCardY + secCardH - 6 - rowStartY) / math.max(1, maxRows)))) or 25,
        }

        panel:drawText("SECTOR", layout.colSec, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("POWER", layout.colPwr, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("INTEGRITY", layout.colInt, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("GRID LOAD", layout.colLoad, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("WATER", layout.colWtr, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("FLAGS", layout.colFlg, hdrY, 0.56, 0.68, 0.76, 1.0, font)

        if #ids == 0 then
            local lines = KL.Infrastructure.getSummaryLines()
            for i = 1, math.min(8, #lines) do
                panel:drawText(truncateToWidth(font, lines[i], iw), ix, layout.rowStartY + (i - 1) * (fSmH + 4), 0.86, 0.92, 0.90, 1.0, font)
            end
        else
            for i = 1, maxRows do
                local sid = ids[i]
                self:renderGridSectorRow(panel, font, sectors[sid], sid, i, curSectorId, layout)
            end
        end

        -- Active Regional Event Banner Card
        local ev = (KL.Infrastructure and type(KL.Infrastructure.getActiveRegionalEvent) == "function")
            and KL.Infrastructure.getActiveRegionalEvent() or nil
        drawCard(panel, cardX, evCardY, cardW, evCardH, ev and makeRgb(0.98, 0.66, 0.22) or makeRgb(0.36, 0.46, 0.54), nil, nil)
        local evPillY = evCardY + math.max(4, math.floor((evCardH - pillH) * 0.5))
        local evTxtY = evCardY + math.max(4, math.floor((evCardH - fSmH) * 0.5))
        local evPillAdv = drawPill(panel, "REGIONAL EVENT", ix, evPillY,
            ev and 0.98 or 0.46, ev and 0.66 or 0.56, ev and 0.22 or 0.64, font, pillH)
        local evTextX = ix + evPillAdv + 4
        local evMaxW = math.max(100, (cardX + cardW - 12) - evTextX)
        if ev then
            local evText = string.format("%s (%.1fh remaining)%s",
                tostring(ev.label or ev.kind),
                tonumber(ev.remainingHours) or 0,
                ev.sectorName and (" @ " .. tostring(ev.sectorName)) or "")
            panel:drawText(truncateToWidth(font, evText, evMaxW), evTextX, evTxtY, 1.0, 0.84, 0.44, 1.0, font)
        else
            panel:drawText("None active - regional grid operating under nominal weather load.", evTextX, evTxtY, 0.66, 0.74, 0.78, 1.0, font)
        end
    end

    function Win:renderEnclaveListCard(panel, font, cardX, tblY, cardW, tblH, enclaves, ids, selectedEnc, px, py, playerId)
        local fSmH = fontHeight(font)
        local pillH = math.max(16, fSmH + 2)
        drawCard(panel, cardX, tblY, cardW, tblH, makeRgb(0.92, 0.76, 0.30), nil, nil)
        local ix, iw = cardX + 10, cardW - 20
        local rightEdge = cardX + cardW - 10

        panel:drawText("ACTIVE ENCLAVES", ix, tblY + 6, 0.96, 0.88, 0.54, 1.0, font)
        local cPillX = ix + math.floor(measureTextX(font, "ACTIVE ENCLAVES")) + 8
        local cPillAdv = drawPill(panel, tostring(#ids), cPillX, tblY + 5, 0.90, 0.74, 0.30, font, pillH)
        local ovOn = KL.DebugFlags.showEnclaveOverlay == true
        local ovAdv = drawPill(panel, ovOn and "AI OVERLAY: ON" or "AI OVERLAY: OFF", cPillX + cPillAdv, tblY + 5,
            ovOn and 0.24 or 0.50, ovOn and 0.88 or 0.58, ovOn and 0.54 or 0.66, font, pillH)
        local hint = "Click row to inspect"
        local hintX = rightEdge - math.floor(measureTextX(font, hint))
        if hintX > (cPillX + cPillAdv + ovAdv + 6) then
            panel:drawText(hint, hintX, tblY + 6, 0.58, 0.68, 0.74, 1.0, font)
        end

        local divY = tblY + 5 + math.max(fSmH, pillH) + 4
        if type(panel.drawRect) == "function" then
            panel:drawRect(ix, divY, iw, 1, 0.38, 0.86, 0.72, 0.34)
        end

        local colCamp = ix + 6
        local colArch = ix + math.floor(iw * 0.28)
        local colStand = ix + math.floor(iw * 0.45)
        local colMbr = ix + math.floor(iw * 0.60)
        local colFort = ix + math.floor(iw * 0.70)
        local colDist = ix + math.floor(iw * 0.84)
        local colReq = ix + math.floor(iw * 0.92)

        local hdrY = divY + 4
        panel:drawText("CAMP", colCamp, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("ARCHETYPE", colArch, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("STANDING", colStand, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("MEMBERS", colMbr, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("FORT %", colFort, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("DIST", colDist, hdrY, 0.56, 0.68, 0.76, 1.0, font)
        panel:drawText("REQ", colReq, hdrY, 0.56, 0.68, 0.76, 1.0, font)

        local rowStartY = hdrY + fSmH + 3
        local rowH = math.max(22, pillH + 4)
        local maxListRows = math.max(1, math.floor((tblY + tblH - 4 - rowStartY) / rowH))

        local startIdx = 1
        if #ids > maxListRows and selectedEnc then
            local selPos = 1
            for i = 1, #ids do
                if ids[i] == selectedEnc.id then
                    selPos = i
                    break
                end
            end
            if selPos > maxListRows then
                startIdx = math.max(1, math.min(#ids - maxListRows + 1, selPos - math.floor(maxListRows / 2)))
            end
        end

        if #ids == 0 then
            panel:drawText("No active enclaves. Use 'Spawn Enclave Here' above.", colCamp, rowStartY + 6, 0.66, 0.74, 0.78, 1.0, font)
            return
        end

        local endIdx = math.min(#ids, startIdx + maxListRows - 1)
        local visRow = 0
        for idx = startIdx, endIdx do
            local enc = enclaves[ids[idx]]
            local ry = rowStartY + visRow * rowH
            visRow = visRow + 1

            local tier = KL.NPCBrain.getRelationTier(enc, playerId)
            local tr, tg, tb = tierColor(tier)
            local dist = KL.Util.dist2D(px, py, enc.x, enc.y)
            local fortPct = math.floor(KL.Util.clamp(tonumber(enc.fortificationLevel) or 0, 0, 1) * 100 + 0.5)
            local isSel = (selectedEnc and enc.id == selectedEnc.id)

            self._enclaveRowRects[#self._enclaveRowRects + 1] = {
                id = enc.id, x = ix, y = ry, w = iw, h = rowH - 1,
            }

            if type(panel.drawRect) == "function" then
                if isSel then
                    panel:drawRect(ix, ry, iw, rowH - 1, 0.54, 0.14, 0.30, 0.38)
                    panel:drawRect(ix, ry, 3, rowH - 1, 0.98, 0.96, 0.84, 0.34)
                elseif (visRow % 2) == 1 then
                    panel:drawRect(ix, ry, iw, rowH - 1, 0.36, 0.09, 0.13, 0.18)
                else
                    panel:drawRect(ix, ry, iw, rowH - 1, 0.18, 0.05, 0.07, 0.10)
                end
            end
            if isSel and type(panel.drawRectBorder) == "function" then
                panel:drawRectBorder(ix, ry, iw, rowH - 1, 0.72, 0.38, 0.80, 0.92)
            end

            local textY = ry + math.max(1, math.floor((rowH - fSmH) * 0.5))
            local pillY = ry + math.max(1, math.floor((rowH - pillH) * 0.5))
            local cr, cg, cb = isSel and 0.98 or 0.90, isSel and 0.96 or 0.93, isSel and 0.68 or 0.90
            panel:drawText(truncateToWidth(font, tostring(enc.name or enc.id), colArch - colCamp - 6), colCamp, textY, cr, cg, cb, 1.0, font)
            panel:drawText(truncateToWidth(font, tostring(KL.NPCBrain.getArchetypeLabel(enc)), colStand - colArch - 6), colArch, textY, 0.78, 0.86, 0.90, 1.0, font)
            drawPill(panel, tostring(tier), colStand, pillY, tr, tg, tb, font, pillH)
            panel:drawText(tostring(#(enc.memberIds or {})), colMbr + 10, textY, 0.88, 0.92, 0.94, 1.0, font)

            local pctW = math.max(34, math.floor(measureTextX(font, "100%")) + 6)
            local fBarW = math.max(24, (colDist - colFort) - pctW - 6)
            drawBar(panel, colFort, ry + math.max(2, math.floor((rowH - 7) * 0.5)), fBarW, 7, fortPct / 100.0, 0.34, 0.82, 0.72, false)
            panel:drawText(string.format("%d%%", fortPct), colFort + fBarW + 4, textY, 0.82, 0.90, 0.86, 1.0, font)
            panel:drawText(string.format("%.0fm", dist), colDist, textY, 0.76, 0.84, 0.88, 1.0, font)

            if enc.activeRequest and not enc.activeRequest.completed then
                drawPill(panel, "REQ", colReq, pillY, 0.96, 0.74, 0.24, font, pillH)
            else
                panel:drawText("-", colReq + 10, textY, 0.44, 0.52, 0.58, 1.0, font)
            end
        end
    end

    function Win:renderBlackboardRolesAndIntents(panel, font, ix, iw, rightEdge, bbY, bbH, row3Y, selectedEnc, board, tactics, playerId)
        local fSmH = fontHeight(font)
        local pillH = math.max(16, fSmH + 2)
        local roleCounts = {
            SUPPRESSOR = 0, FLANKER = 0, POINT = 0, MEDIC_SUPPORT = 0, LOOKOUT = 0,
        }
        local intentEntries = {}
        local agentsMap = (KL.NPCBrain and type(KL.NPCBrain.getAgents) == "function")
            and (KL.NPCBrain.getAgents() or {}) or {}
        local mIds = selectedEnc.memberIds or {}
        for i = 1, #mIds do
            local aid = mIds[i]
            local ag = agentsMap[aid]
            local rName = (board and type(board.roleAssignments) == "table" and board.roleAssignments[aid])
                or (ag and ag.tacticalRole) or nil
            if not rName and ag and type(tactics.getAgentTacticalRole) == "function" then
                local okR, rVal = pcall(tactics.getAgentTacticalRole, ag, selectedEnc)
                if okR and type(rVal) == "string" then rName = rVal end
            end
            if rName and roleCounts[rName] ~= nil then
                roleCounts[rName] = roleCounts[rName] + 1
            end
            if ag then
                intentEntries[#intentEntries + 1] = {
                    name = tostring(ag.name or aid),
                    role = SHORT_TACTICAL_ROLES[rName] or "TAC",
                    detail = tostring(ag.tacticalIntent
                        or (board and board.roleReasons and board.roleReasons[aid])
                        or tostring(ag.state or "PATROL")),
                }
            end
        end

        -- Row 3: Compact colored Role Chips (measured X, ZERO collision)
        local r3TxtY = row3Y + math.max(0, math.floor((pillH - fSmH) * 0.5))
        panel:drawText("Roles", ix, r3TxtY, 0.74, 0.84, 0.88, 1.0, font)
        local chipX = ix + math.floor(measureTextX(font, "Roles")) + 10
        for i = 1, #ROLE_CHIP_ORDER do
            local rc = ROLE_CHIP_ORDER[i]
            local cnt = roleCounts[rc.key] or 0
            local cr, cg, cb = (cnt == 0) and 0.42 or rc.r, (cnt == 0) and 0.48 or rc.g, (cnt == 0) and 0.54 or rc.b
            local chipLbl = rc.tag .. ":" .. tostring(cnt)
            if chipX + measurePill(font, chipLbl) <= rightEdge then
                chipX = chipX + drawPill(panel, chipLbl, chipX, row3Y, cr, cg, cb, font, pillH)
            end
        end

        -- Row 4: Dual Gratitude / Suspicion Mini Bars + Deeds (measured X, ZERO collision)
        local row4Y = row3Y + pillH + 6
        local mem = nil
        if type(tactics.getMemorySummary) == "function" then
            local okM, m = pcall(tactics.getMemorySummary, selectedEnc, playerId)
            if okM and type(m) == "table" then mem = m end
        end
        local grat = mem and KL.Util.clamp(tonumber(mem.gratitude) or 0, 0, 1) or 0
        local susp = mem and KL.Util.clamp(tonumber(mem.suspicion) or 0, 0, 1) or 0
        local gratStr = string.format("%.2f", grat)
        local suspStr = string.format("%.2f", susp)
        local gLblW = math.floor(measureTextX(font, "GRAT"))
        local sLblW = math.floor(measureTextX(font, "SUSP"))
        local valW = math.max(math.floor(measureTextX(font, gratStr)), math.floor(measureTextX(font, suspStr)))
        local miniBarW = math.min(96, math.max(46, math.floor(iw * 0.13)))
        local miniBarY = row4Y + math.max(2, math.floor((fSmH - 8) * 0.5))

        panel:drawText("GRAT", ix, row4Y, 0.44, 0.92, 0.64, 1.0, font)
        local gBarX = ix + gLblW + 8
        drawBar(panel, gBarX, miniBarY, miniBarW, 8, grat, 0.26, 0.88, 0.56, false)
        local gxEnd = gBarX + miniBarW + 6
        panel:drawText(gratStr, gxEnd, row4Y, 0.72, 0.94, 0.82, 1.0, font)

        local sx = gxEnd + valW + 16
        panel:drawText("SUSP", sx, row4Y, 0.96, 0.56, 0.42, 1.0, font)
        local sBarX = sx + sLblW + 8
        drawBar(panel, sBarX, miniBarY, miniBarW, 8, susp, 0.94, 0.40, 0.32, false)
        local sxEnd = sBarX + miniBarW + 6
        panel:drawText(suspStr, sxEnd, row4Y, 0.96, 0.72, 0.64, 1.0, font)

        local dx = sxEnd + valW + 16
        local deedLine = string.format("Deeds: %d | Last: %s%s",
            mem and (tonumber(mem.count) or 0) or 0,
            (mem and mem.recentDeed and tostring(mem.recentDeed) ~= "") and tostring(mem.recentDeed) or "none",
            (mem and type(mem.recentDeedAgeHours) == "number") and string.format(" (%.1fh)", mem.recentDeedAgeHours) or "")
        if rightEdge - dx >= 50 then
            panel:drawText(truncateToWidth(font, deedLine, rightEdge - dx), dx, row4Y, 0.78, 0.86, 0.90, 1.0, font)
        end

        -- Row 5+: Member Intents (2-column clean layout, guarded when card is compact)
        local intY = row4Y + fSmH + 6
        if (intY + fSmH + 14) > (bbY + bbH) then
            return
        end
        if type(panel.drawRect) == "function" then
            panel:drawRect(ix, intY, iw, 1, 0.26, 0.44, 0.56, 0.66)
        end
        panel:drawText("MEMBER INTENTS", ix, intY + 4, 0.64, 0.80, 0.92, 1.0, font)

        local gridY = intY + 4 + fSmH + 3
        local intStep = math.max(20, pillH + 3)
        local maxIntentRows = math.max(1, math.floor((bbY + bbH - gridY - 4) / intStep))
        local colW = math.floor((iw - 12) / 2)

        if #intentEntries == 0 then
            panel:drawText("Routine camp rotation - perimeter steady.", ix, gridY, 0.66, 0.76, 0.80, 1.0, font)
            return
        end

        for idx = 1, math.min(#intentEntries, maxIntentRows * 2) do
            local ent = intentEntries[idx]
            local ex = ix + ((idx - 1) % 2) * (colW + 12)
            local ey = gridY + math.floor((idx - 1) / 2) * intStep
            if ey + pillH > bbY + bbH - 2 then
                break
            end
            local chipR, chipG, chipB = 0.56, 0.70, 0.86
            for ci = 1, #ROLE_CHIP_ORDER do
                if ROLE_CHIP_ORDER[ci].tag == ent.role then
                    chipR, chipG, chipB = ROLE_CHIP_ORDER[ci].r, ROLE_CHIP_ORDER[ci].g, ROLE_CHIP_ORDER[ci].b
                    break
                end
            end
            local pAdv = drawPill(panel, ent.role, ex, ey, chipR, chipG, chipB, font, pillH)
            local eTxtY = ey + math.max(0, math.floor((pillH - fSmH) * 0.5))
            panel:drawText(truncateToWidth(font, ent.name .. ": " .. ent.detail, math.max(40, colW - pAdv)),
                ex + pAdv, eTxtY, 0.84, 0.92, 0.96, 1.0, font)
        end
    end

    function Win:renderSquadBlackboardCard(panel, font, cardX, bbY, cardW, bbH, selectedEnc, playerId)
        local fSmH = fontHeight(font)
        local pillH = math.max(16, fSmH + 2)
        local ix, iw = cardX + 10, cardW - 20
        local rightEdge = cardX + cardW - 10

        if not selectedEnc then
            drawCard(panel, cardX, bbY, cardW, bbH, makeRgb(0.42, 0.52, 0.60), nil, nil)
            drawSectionHeader(panel, "SQUAD BLACKBOARD", ix, bbY + 6, iw, 0.64, 0.74, 0.82, font)
            panel:drawText("Select or spawn an enclave to inspect live AI 3.0 squad state.", ix, bbY + 32, 0.68, 0.76, 0.82, 1.0, font)
            return
        end

        local tactics = KL.AITactics
        local board, env = nil, nil
        if tactics and type(tactics.getSquadBoard) == "function" then
            local okB, b = pcall(tactics.getSquadBoard, selectedEnc.id)
            if okB and type(b) == "table" then board = b end
        end
        if tactics and type(tactics.getEnvironmentContext) == "function" then
            local okE, e = pcall(tactics.getEnvironmentContext)
            if okE and type(e) == "table" then env = e end
        end

        local posture = string.upper(tostring((board and board.posture) or "CALM"))
        local pr, pg, pb = postureColor(posture)
        local selTier = KL.NPCBrain.getRelationTier(selectedEnc, playerId)
        local str, stg, stb = tierColor(selTier)

        drawCard(panel, cardX, bbY, cardW, bbH, makeRgb(pr, pg, pb), nil, nil)

        -- Header row: Squad Blackboard title + right-side pills via drawPillRight
        local envTag = ((board and board.isNight) or (env and env.isNight)) and "NIGHT" or "DAY"
        if (board and board.isStorm) or (env and env.isStorm) then
            envTag = envTag .. "/STORM"
        end
        local threatCnt = (board and tonumber(board.threatCount)) or 0
        local rx = drawPillRight(panel, envTag, rightEdge, bbY + 5,
            (envTag == "DAY") and 0.94 or 0.54, (envTag == "DAY") and 0.82 or 0.68, (envTag == "DAY") and 0.38 or 0.96, font, pillH)
        rx = drawPillRight(panel, "THREATS: " .. tostring(threatCnt), rx, bbY + 5,
            (threatCnt > 0) and 0.98 or 0.42, (threatCnt > 0) and 0.40 or 0.76, (threatCnt > 0) and 0.28 or 0.66, font, pillH)
        rx = drawPillRight(panel, posture, rx, bbY + 5, pr, pg, pb, font, pillH)

        local bbTitle = string.format("SQUAD BLACKBOARD: %s  [%s]", tostring(selectedEnc.name or selectedEnc.id), tostring(selTier))
        panel:drawText(truncateToWidth(font, bbTitle, math.max(60, rx - ix - 4)), ix, bbY + 6, str, stg, stb, 1.0, font)
        local divY = bbY + 5 + math.max(fSmH, pillH) + 4
        if type(panel.drawRect) == "function" then
            panel:drawRect(ix, divY, iw, 1, 0.36, pr, pg, pb)
        end

        if not tactics then
            panel:drawText("AI 3.0 Tactics module not loaded.", ix, divY + 8, 0.76, 0.80, 0.78, 1.0, font)
            return
        end

        -- Row 2: Visual Morale Bar + Focus / Threat Centroid (measured X)
        local row2Y = divY + 5
        local moralePct = toMoralePercent(board and board.squadMorale)
        local mr, mg, mb = 0.28, 0.88, 0.56
        if moralePct ~= nil and moralePct < 35 then
            mr, mg, mb = 0.96, 0.32, 0.34
        elseif moralePct ~= nil and moralePct < 65 then
            mr, mg, mb = 0.96, 0.76, 0.26
        end
        panel:drawText("Morale", ix, row2Y, 0.74, 0.84, 0.88, 1.0, font)
        local morBarX = ix + math.floor(measureTextX(font, "Morale")) + 8
        local morBarW = math.min(186, math.max(90, math.floor(iw * 0.25)))
        drawBar(panel, morBarX, row2Y + math.max(2, math.floor((fSmH - 10) * 0.5)), morBarW, 10, (moralePct ~= nil) and (moralePct / 100.0) or 0.5, mr, mg, mb, false)
        local morValTxt = moralePct ~= nil and (tostring(moralePct) .. "%") or "N/A"
        local morValX = morBarX + morBarW + 8
        panel:drawText(morValTxt, morValX, row2Y, mr, mg, mb, 1.0, font)

        local focX = morValX + math.max(36, math.floor(measureTextX(font, "100%"))) + 14
        local fx, fy = board and tonumber(board.focusTargetX) or nil, board and tonumber(board.focusTargetY) or nil
        local tcx, tcy = board and tonumber(board.threatCentroidX) or nil, board and tonumber(board.threatCentroidY) or nil
        local focTxt = "Focus: None | Perimeter Clear"
        local fr, fg, fb = 0.66, 0.80, 0.78
        if fx and fy then
            focTxt = string.format("Focus: (%.0f, %.0f)", fx, fy)
            if tcx and tcy then focTxt = focTxt .. string.format(" | Centroid: (%.0f, %.0f)", tcx, tcy) end
            fr, fg, fb = 0.96, 0.84, 0.52
        elseif tcx and tcy then
            focTxt = string.format("Threat Centroid: (%.0f, %.0f) | Focus: None", tcx, tcy)
            fr, fg, fb = 0.96, 0.80, 0.48
        end
        panel:drawText(truncateToWidth(font, focTxt, math.max(80, rightEdge - focX)), focX, row2Y, fr, fg, fb, 1.0, font)

        local row3Y = row2Y + math.max(fSmH, 14) + 5
        self:renderBlackboardRolesAndIntents(panel, font, ix, iw, rightEdge, bbY, bbH, row3Y, selectedEnc, board, tactics, playerId)
    end

    function Win:renderFactionMatrixCard(panel, font, cardX, fmY, cardW, fmH)
        local fSmH = fontHeight(font)
        local pillH = math.max(16, fSmH + 2)
        local pair, pairIdx, pairTotal = self:getSelectedFactionPair()
        local sr, sg, sb = factionStateColor(pair and pair.state or "NEUTRAL")

        drawCard(panel, cardX, fmY, cardW, fmH, makeRgb(sr, sg, sb), nil, nil)

        local ix = cardX + 10
        local iw = cardW - 20
        local rightEdge = cardX + cardW - 10

        local idxTxt = (pairTotal > 0) and string.format("PAIR %d/%d", pairIdx, pairTotal) or "UNAVAILABLE"
        local pillLeft = drawPillRight(panel, idxTxt, rightEdge, fmY + 4, sr, sg, sb, font, pillH)
        drawSectionHeader(panel, "FACTION MATRIX & AFFINITY", ix, fmY + 5, math.max(80, pillLeft - ix - 4), 0.54, 0.88, 0.96, font)

        -- Center readout box between < Prev Pair and Next Pair > buttons (panel-local)
        local boxX = tonumber(self._fmNavLeft) or 114
        local boxRight = tonumber(self._fmNavRight) or (cardX + cardW - 114)
        local boxW = math.max(120, boxRight - boxX)
        local boxY = fmY + 25
        local boxH = 22
        if type(panel.drawRect) == "function" then
            panel:drawRect(boxX, boxY, boxW, boxH, 0.92, 0.03, 0.05, 0.08)
        end
        if type(panel.drawRectBorder) == "function" then
            panel:drawRectBorder(boxX, boxY, boxW, boxH, 0.84, sr, sg, sb)
        end

        local pairLine
        if pair then
            local sc = math.floor((tonumber(pair.score) or 0) + 0.5)
            local sign = (sc > 0) and "+" or ""
            pairLine = string.format("%s <-> %s : %s%d [%s]",
                tostring(pair.a), tostring(pair.b), sign, sc, tostring(pair.state or "NEUTRAL"))
        else
            pairLine = "KL_Factions matrix not loaded."
        end
        local dispPair = truncateToWidth(font, pairLine, boxW - 14)
        local pw = measureTextX(font, dispPair)
        local ptx = boxX + math.max(6, math.floor((boxW - pw) * 0.5))
        local pty = boxY + math.max(2, math.floor((boxH - fSmH) * 0.5))
        panel:drawText(dispPair, ptx, pty, sr, sg, sb, 1.0, font)

        -- Bottom line: Target NPC for +25 Affinity readout
        local affY = fmY + 84
        local ag = self:getTargetAffinityAgent()
        if ag then
            local pObj = getLocalPlayerObj()
            local affVal = 20
            if KL.NPCBrain and type(KL.NPCBrain.getAgentAffinity) == "function" then
                local okA, v = pcall(KL.NPCBrain.getAgentAffinity, ag, pObj)
                if okA and type(v) == "number" then affVal = math.floor(v + 0.5) end
            elseif type(ag.affinity) == "number" then
                affVal = math.floor(ag.affinity + 0.5)
            end
            local enc = (KL.NPCBrain and type(KL.NPCBrain.getEnclave) == "function")
                and KL.NPCBrain.getEnclave(ag.enclaveId) or nil
            local fac = (KL.Factions and type(KL.Factions.getFactionForAgent) == "function")
                and tostring(KL.Factions.getFactionForAgent(ag, enc)) or tostring(ag.faction or "SCAVENGER")
            local thresh = (KL.NPCBrain and tonumber(KL.NPCBrain.RECRUIT_AFFINITY_THRESHOLD)) or 60
            local statusNote = (affVal >= thresh) and "Recruitable" or string.format("Need %d+", thresh)
            local affLine = string.format("Affinity Target: %s [%s] | Affinity: %d/100 (%s)",
                tostring(ag.name or ag.id), fac, affVal, statusNote)
            local ar, agc, ab = (affVal >= thresh) and 0.36 or 0.78, (affVal >= thresh) and 0.92 or 0.86, (affVal >= thresh) and 0.58 or 0.92
            panel:drawText(truncateToWidth(font, affLine, iw), ix, affY, ar, agc, ab, 1.0, font)
        else
            panel:drawText("Affinity Target: No active survivor nearby (spawn an enclave above).", ix, affY, 0.62, 0.72, 0.78, 1.0, font)
        end
    end

    function Win:renderEnclavesTab(panel, font, cardX, cardW, panelBottom)
        local fSmH = fontHeight(font)
        local pillH = math.max(17, fSmH + 2)
        local enclaves = KL.NPCBrain.getEnclaves() or {}
        local ids = KL.Util.sortedKeys(enclaves)
        local px, py = getLocalPlayerCoords()
        local playerId = KL.Util.getPlayerId(getLocalPlayerObj())
        local selectedEnc = self:resolveSelectedEnclave(enclaves, ids, px, py)

        self._enclaveRowRects = {}

        -- Selected enclave indicator aligned right of Row 3 Teleport / Force Request buttons (panel-local y=71)
        local tagX = (tonumber(self._enclaveRow3Right) or 346) + 10
        local tagMaxW = (cardX + cardW) - tagX - 4
        if tagMaxW >= 90 then
            local selName = selectedEnc and tostring(selectedEnc.name or selectedEnc.id) or "None"
            local tagTxt = truncateToWidth(font, "TARGET: " .. selName, tagMaxW - 14)
            drawPill(panel, tagTxt, tagX, 70,
                selectedEnc and 0.36 or 0.54, selectedEnc and 0.84 or 0.62, selectedEnc and 0.96 or 0.68, font, pillH)
        end

        local tblY = 98
        local fmH = tonumber(self._fmCardH) or 112
        local fmY = tonumber(self._fmLocalY) or (panelBottom - 40 - fmH)
        local availH = math.max(150, fmY - tblY - 6)
        local bbH = math.min(168, math.max(96, math.floor(availH * 0.56)))
        local tblH = math.max(82, availH - bbH - 6)
        local bbY = tblY + tblH + 6

        self:renderEnclaveListCard(panel, font, cardX, tblY, cardW, tblH, enclaves, ids, selectedEnc, px, py, playerId)
        self:renderSquadBlackboardCard(panel, font, cardX, bbY, cardW, bbH, selectedEnc, playerId)
        self:renderFactionMatrixCard(panel, font, cardX, fmY, cardW, fmH)
    end

    function Win:renderHordeWavesAndBandsCard(panel, font, cardX, waveY, cardW, waveH, waves)
        local fSmH = fontHeight(font)
        local pillH = math.max(16, fSmH + 2)
        local rowStep = math.max(22, pillH + 4)
        local ix, iw = cardX + 12, cardW - 24
        drawCard(panel, cardX, waveY, cardW, waveH, makeRgb(0.94, 0.34, 0.32), nil, nil)
        local leftW = math.floor(iw * 0.50) - 8
        local rightX = ix + leftW + 16
        local rightW = iw - leftW - 16

        if type(panel.drawRect) == "function" then
            panel:drawRect(ix + leftW + 8, waveY + 10, 1, waveH - 20, 0.32, 0.42, 0.54, 0.64)
        end

        drawSectionHeader(panel, "MIGRATION WAVES", ix, waveY + 6, leftW, 0.98, 0.52, 0.42, font)
        local wy = waveY + 6 + fSmH + 6
        if #waves == 0 then
            panel:drawText("No active migration waves.", ix, wy + 2, 0.64, 0.74, 0.78, 1.0, font)
        else
            local clearTarget = (KL.HordeDirector and KL.HordeDirector.WAVE_CLEAR_KILLS) or 18
            for i = 1, math.min(4, #waves) do
                if wy + pillH > waveY + waveH - 4 then break end
                local wv = waves[i]
                local phase = string.upper(tostring(wv.phase or "INBOUND"))
                local wr, wg, wb = threatColor(phase == "ACTIVE" and "WAVE ACTIVE" or "WAVE INBOUND")
                local pAdv = drawPill(panel, phase, ix, wy, wr, wg, wb, font, pillH)
                local desc = string.format("%s (%.1fh)", tostring(wv.sectorName or wv.sectorId or "Sector"), tonumber(wv.remainingHours) or 0)
                if phase == "ACTIVE" then
                    desc = desc .. string.format(" %d/%d", tonumber(wv.kills) or 0, clearTarget)
                end
                panel:drawText(truncateToWidth(font, desc, math.max(60, leftW - pAdv)), ix + pAdv, wy + math.max(0, math.floor((pillH - fSmH) * 0.5)), 0.94, 0.88, 0.84, 1.0, font)
                wy = wy + rowStep
            end
        end

        drawSectionHeader(panel, "SECTOR THREAT BANDS", rightX, waveY + 6, rightW, 0.68, 0.84, 0.96, font)
        local sectors = (KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function")
            and (KL.Infrastructure.getSectors() or {}) or {}
        local sIds = KL.Util.sortedKeys(sectors)
        local subColW = math.floor((rightW - 8) / 2)
        local secStartY = waveY + 6 + fSmH + 6
        local maxSecRows = math.max(1, math.floor((waveY + waveH - 4 - secStartY) / rowStep))
        for i = 1, math.min(#sIds, maxSecRows * 2) do
            local sid = sIds[i]
            local band = (KL.HordeDirector and type(KL.HordeDirector.getSectorThreatBand) == "function")
                and KL.HordeDirector.getSectorThreatBand(sid) or "QUIET"
            local br, bg, bb = threatColor(band)
            local shortBand = band
            if band == "HIGH ACTIVITY" then shortBand = "HIGH"
            elseif band == "DEAD-ZONE CALM" then shortBand = "CALM"
            elseif band == "WAVE ACTIVE" then shortBand = "WAVE"
            elseif band == "WAVE INBOUND" then shortBand = "INBND"
            end
            local sx = rightX + ((i - 1) % 2) * (subColW + 8)
            local sy = secStartY + math.floor((i - 1) / 2) * rowStep
            local pillLeft = drawPillRight(panel, shortBand, sx + subColW, sy, br, bg, bb, font, pillH)
            panel:drawText(truncateToWidth(font, tostring(sectors[sid].name or sid), math.max(40, pillLeft - sx - 2)),
                sx, sy + math.max(0, math.floor((pillH - fSmH) * 0.5)), 0.84, 0.90, 0.92, 1.0, font)
        end
    end

    function Win:renderHordeTab(panel, font, cardX, cardW, panelBottom)
        local fSmH = fontHeight(font)
        local pillH = math.max(16, fSmH + 2)
        local hotspots = KL.HordeDirector.getTopHotspots(10)
        local w = KL.HordeDirector.getWeatherModifiers()
        local waves = KL.HordeDirector.getActiveWaves()
        local map = KL.HordeDirector.getMap()
        local peakHeat = (#hotspots > 0 and (tonumber(hotspots[1].heat) or 0)) or 0
        local peakBand = (#waves > 0) and "WAVE ACTIVE" or heatBandForValue(peakHeat)
        local pbr, pbg, pbb = threatColor(peakBand)

        -- Right-side status pill & active highlight on Heat-Map toggle button (panel-local y=12)
        local ovOn = (KL.DebugFlags.showHordeOverlay == true or KL.DebugFlags.showHeatMap == true)
        if self.btnToggleHeatMap and self._lastHeatMapBtnState ~= ovOn then
            self._lastHeatMapBtnState = ovOn
            self.btnToggleHeatMap.title = ovOn and "Heat-Map Overlay: ON" or "Heat-Map Overlay: OFF"
            styleButton(self.btnToggleHeatMap, ovOn and "success" or "primary")
        end
        local ovLbl = ovOn and "HEAT-MAP: ON" or "HEAT-MAP: OFF"
        if (cardX + cardW - measurePill(font, ovLbl)) >= 532 then
            drawPillRight(panel, ovLbl, cardX + cardW, 12,
                ovOn and 0.24 or 0.50, ovOn and 0.88 or 0.58, ovOn and 0.54 or 0.66, font, math.max(18, pillH))
        end

        -- 1. KPI Overview Card
        local kpiY = 42
        local kpiH = math.max(60, 10 + fSmH + 8 + math.max(fSmH, pillH) + 10)
        drawCard(panel, cardX, kpiY, cardW, kpiH, makeRgb(pbr, pbg, pbb), nil, nil)
        local ix, iw = cardX + 12, cardW - 24
        local cellW = math.floor(iw / 4)

        local kpis = {
            { lbl = "ACTIVE HOTSPOTS", val = tostring(#hotspots), r = 0.96, g = 0.78, b = 0.36 },
            { lbl = "MIGRATION WAVES", val = tostring(#waves), r = (#waves > 0) and 0.98 or 0.44, g = (#waves > 0) and 0.36 or 0.86, b = (#waves > 0) and 0.32 or 0.62 },
            { lbl = "DECOYS / BAFFLES", val = string.format("%d / %d", KL.Util.tableCount(map.decoys), KL.Util.tableCount(map.baffles)), r = 0.46, g = 0.84, b = 0.94 },
            { lbl = "PEAK HEAT", val = string.format("%.1f", peakHeat), r = pbr, g = pbg, b = pbb, pill = peakBand },
        }
        local kpiValY = kpiY + 10 + fSmH + 6
        for i = 1, #kpis do
            local k = kpis[i]
            local kx = ix + (i - 1) * cellW
            if i > 1 and type(panel.drawRect) == "function" then
                panel:drawRect(kx - 8, kpiY + 10, 1, kpiH - 20, 0.30, 0.42, 0.54, 0.64)
            end
            panel:drawText(truncateToWidth(font, k.lbl, cellW - 12), kx, kpiY + 10, 0.58, 0.68, 0.76, 1.0, font)
            panel:drawText(k.val, kx, kpiValY, k.r, k.g, k.b, 1.0, font)
            if k.pill then
                local pillTxt = k.pill
                local vx = kx + math.floor(measureTextX(font, k.val)) + 8
                local cellRight = kx + cellW - 4
                if vx + measurePill(font, pillTxt) > cellRight then
                    if pillTxt == "WAVE ACTIVE" then pillTxt = "WAVE"
                    elseif pillTxt == "CRITICAL" then pillTxt = "CRIT"
                    elseif pillTxt == "ELEVATED" then pillTxt = "ELEV"
                    end
                end
                if vx + measurePill(font, pillTxt) <= cellRight then
                    drawPill(panel, pillTxt, vx, kpiValY - 1, k.r, k.g, k.b, font, pillH)
                end
            end
        end

        -- 2. Top Acoustic Heat Cells Card
        local hotY = kpiY + kpiH + 8
        local waveH = math.min(168, math.max(118, math.floor((panelBottom - hotY - 16) * 0.44)))
        local hotH = math.max(120, panelBottom - hotY - waveH - 14)

        drawCard(panel, cardX, hotY, cardW, hotH, makeRgb(0.96, 0.52, 0.24), nil, nil)
        local wxLbl = string.format("WX A:%.2f D:%.2f", tonumber(w.acousticMult) or 1, tonumber(w.driftMult) or 1)
        local wxLeft = drawPillRight(panel, wxLbl, cardX + cardW - 10, hotY + 5, 0.36, 0.72, 0.90, font, pillH)
        drawSectionHeader(panel, "TOP ACOUSTIC HEAT CELLS", ix, hotY + 6, math.max(80, wxLeft - ix - 4), 0.98, 0.72, 0.38, font)

        local colCell = ix + 4
        local colBar = ix + math.floor(iw * 0.18)
        local colSrc = ix + math.floor(iw * 0.58)
        local colBand = ix + math.floor(iw * 0.84)

        local hdrY = hotY + 5 + math.max(fSmH, pillH) + 4
        panel:drawText("CELL", colCell, hdrY, 0.58, 0.68, 0.76, 1.0, font)
        panel:drawText("HEAT INTENSITY", colBar, hdrY, 0.58, 0.68, 0.76, 1.0, font)
        panel:drawText("LAST SOURCE", colSrc, hdrY, 0.58, 0.68, 0.76, 1.0, font)
        panel:drawText("BAND", colBand, hdrY, 0.58, 0.68, 0.76, 1.0, font)

        local rowStartY = hdrY + fSmH + 3
        local rowH = math.max(22, pillH + 4)
        local maxHot = math.max(1, math.min(6, math.floor((hotY + hotH - 4 - rowStartY) / rowH)))
        if #hotspots == 0 then
            panel:drawText("No elevated acoustic heat cells recorded.", colCell, rowStartY + 6, 0.66, 0.74, 0.78, 1.0, font)
        else
            local profiles = (KL.HordeDirector and KL.HordeDirector.SOURCE_PROFILES) or {}
            local heatValW = math.max(40, math.floor(measureTextX(font, "999.9")) + 8)
            local barW = math.max(54, (colSrc - colBar) - heatValW - 8)
            for i = 1, math.min(maxHot, #hotspots) do
                local h = hotspots[i]
                local ry = rowStartY + (i - 1) * rowH
                if type(panel.drawRect) == "function" then
                    if (i % 2) == 1 then
                        panel:drawRect(ix, ry, iw, rowH - 1, 0.36, 0.10, 0.13, 0.17)
                    else
                        panel:drawRect(ix, ry, iw, rowH - 1, 0.18, 0.05, 0.07, 0.10)
                    end
                end
                local band = heatBandForValue(h.heat)
                local br, bg, bb = threatColor(band)
                local txtY = ry + math.max(1, math.floor((rowH - fSmH) * 0.5))
                local pilY = ry + math.max(1, math.floor((rowH - pillH) * 0.5))
                panel:drawText(string.format("(%d, %d)", tonumber(h.cx) or 0, tonumber(h.cy) or 0), colCell, txtY, 0.90, 0.92, 0.90, 1.0, font)
                drawBar(panel, colBar, ry + math.max(2, math.floor((rowH - 9) * 0.5)), barW, 9, KL.Util.clamp((tonumber(h.heat) or 0) / 150.0, 0, 1), br, bg, bb, false)
                panel:drawText(string.format("%.1f", tonumber(h.heat) or 0), colBar + barW + 6, txtY, br, bg, bb, 1.0, font)

                local srcKey = tostring(h.lastSource or "unknown")
                local prof = profiles[srcKey]
                panel:drawText(truncateToWidth(font, (prof and prof.label) or srcKey, colBand - colSrc - 8), colSrc, txtY, 0.80, 0.86, 0.90, 1.0, font)
                drawPill(panel, band, colBand, pilY, br, bg, bb, font, pillH)
            end
        end

        -- 3. Active Migration Waves & Sector Threat Bands Card
        self:renderHordeWavesAndBandsCard(panel, font, cardX, hotY + hotH + 8, cardW, waveH, waves)
    end

    function Win:renderLogTab(panel, font, cardX, cardW, panelBottom)
        local fSmH = fontHeight(font)
        local pillH = math.max(18, fSmH + 2)
        local ix = cardX + 10
        local iw = cardW - 20
        local rightEdge = cardX + cardW - 10

        -- 1. Test Suite Pass/Fail Banner Card (panel-local y=42)
        local banY = 42
        local banH = math.max(42, pillH + 20)
        local res = self.lastTestResult
        local passed = (type(res) == "table" and ((tonumber(res.failed) or 0) == 0))
        local accent = (type(res) == "table")
            and (passed and makeRgb(0.24, 0.90, 0.54) or makeRgb(0.98, 0.32, 0.32))
            or makeRgb(0.38, 0.62, 0.80)
        drawCard(panel, cardX, banY, cardW, banH, accent, nil, nil)

        local bPilY = banY + math.max(4, math.floor((banH - pillH) * 0.5))
        local bTxtY = banY + math.max(4, math.floor((banH - fSmH) * 0.5))
        if type(res) == "table" then
            local badge = passed and "PASS" or "FAIL"
            local br, bg, bb = passed and 0.24 or 0.98, passed and 0.90 or 0.34, passed and 0.54 or 0.34
            local pAdv = drawPill(panel, badge, ix, bPilY, br, bg, bb, font, pillH)
            local sumTxt = tostring(res.summary or (passed and "All automated tests passed." or "One or more tests failed."))
            panel:drawText(truncateToWidth(font, sumTxt, math.max(100, iw - pAdv - 4)), ix + pAdv + 4, bTxtY, br, bg, bb, 1.0, font)
        else
            local pAdv = drawPill(panel, "READY", ix, bPilY, 0.36, 0.72, 0.90, font, pillH)
            panel:drawText(truncateToWidth(font, "Click 'Run Test Suite' to execute automated Knox Legacy verification.", math.max(100, iw - pAdv - 4)),
                ix + pAdv + 4, bTxtY, 0.74, 0.84, 0.90, 1.0, font)
        end

        -- 2. Recessed Dark Console Log Card
        local conY = banY + banH + 8
        local conH = math.max(140, panelBottom - conY - 6)
        drawCard(panel, cardX, conY, cardW, conH, makeRgb(0.30, 0.62, 0.86), nil, nil)

        local entries = KL.Log.getEntries() or {}
        local cntTxt = string.format("%d / %d entries", #entries, tonumber(KL.Log._maxEntries) or 200)
        local cntW = math.floor(measureTextX(font, cntTxt))
        drawSectionHeader(panel, "LIVE EVENT CONSOLE", ix, conY + 6, math.max(80, iw - cntW - 10), 0.54, 0.84, 0.96, font)
        panel:drawText(cntTxt, rightEdge - cntW, conY + 6, 0.60, 0.72, 0.80, 1.0, font)

        -- Recessed dark console well
        local wellX = ix
        local wellY = conY + 6 + fSmH + 6
        local wellW = iw
        local wellH = math.max(80, (conY + conH - 8) - wellY)
        if type(panel.drawRect) == "function" then
            panel:drawRect(wellX, wellY, wellW, wellH, 0.98, 0.02, 0.03, 0.05)
        end
        if type(panel.drawRectBorder) == "function" then
            panel:drawRectBorder(wellX, wellY, wellW, wellH, 0.85, 0.16, 0.24, 0.32)
        end

        local lineH = math.max(16, fSmH + 2)
        local maxLines = math.max(4, math.floor((wellH - 10) / lineH))
        local startIdx = math.max(1, #entries - maxLines + 1)
        if #entries == 0 then
            panel:drawText("Console buffer empty.", wellX + 8, wellY + 6, 0.56, 0.66, 0.72, 1.0, font)
        else
            local row = 0
            local lineMaxW = math.max(100, wellW - 16)
            for i = startIdx, #entries do
                local e = entries[i]
                local r, g, b = classifyLogEntry(e)
                local msg = string.format("[%.1fh][%s][%s] %s",
                    tonumber(e.time) or 0, tostring(e.level), tostring(e.category), tostring(e.message))
                panel:drawText(truncateToWidth(font, msg, lineMaxW), wellX + 8, wellY + 5 + row * lineH, r, g, b, 1.0, font)
                row = row + 1
            end
        end
    end

    function Win:renderTabInPanel(panel, tabKey)
        local font = UIFont and UIFont.Small or nil
        local pw = tonumber(panel.width) or (self.width - 20)
        local ph = tonumber(panel.height) or (self.height - 66)
        local cardX = 8
        local cardW = math.max(320, pw - 16)
        local panelBottom = ph

        if tabKey == "GRID" then
            self:renderGridTab(panel, font, cardX, cardW, panelBottom)
        elseif tabKey == "ENCLAVES" then
            self:renderEnclavesTab(panel, font, cardX, cardW, panelBottom)
        elseif tabKey == "HORDE" then
            self:renderHordeTab(panel, font, cardX, cardW, panelBottom)
        elseif tabKey == "LOG" then
            self:renderLogTab(panel, font, cardX, cardW, panelBottom)
        end
    end
    local DEBUG_TABS = { "GRID", "ENCLAVES", "HORDE", "LOG" }
    if KL.UIGamepad and type(KL.UIGamepad.attach) == "function" then
        KL.UIGamepad.attach(Win, {
            getRows = function(w)
                local rows = {
                    { w.btnTabGrid, w.btnTabEnc, w.btnTabHorde, w.btnTabLog },
                }
                local activeRows = w._gridRows
                if w.activeTab == "ENCLAVES" then activeRows = w._enclaveRows
                elseif w.activeTab == "HORDE" then activeRows = w._hordeRows
                elseif w.activeTab == "LOG" then activeRows = w._logRows
                end
                if type(activeRows) == "table" then
                    for i = 1, #activeRows do
                        rows[#rows + 1] = activeRows[i]
                    end
                end
                return rows
            end,
            onTabStep = function(w, delta)
                local idx = 1
                for i = 1, #DEBUG_TABS do
                    if DEBUG_TABS[i] == w.activeTab then
                        idx = i
                        break
                    end
                end
                idx = ((idx - 1 + delta) % #DEBUG_TABS) + 1
                w:switchTab(DEBUG_TABS[idx])
            end,
            onX = function(w)
                if w.activeTab == "GRID" then
                    openStationTerminal()
                elseif w.activeTab == "ENCLAVES" then
                    w:cycleSelectedEnclave()
                elseif w.activeTab == "HORDE" then
                    local nextState = not (KL.DebugFlags.showHordeOverlay == true or KL.DebugFlags.showHeatMap == true)
                    KL.DebugFlags.showHordeOverlay = nextState
                    KL.DebugFlags.showHeatMap = nextState
                elseif w.activeTab == "LOG" and KL.Tests and type(KL.Tests.runAll) == "function" then
                    local res = KL.Tests.runAll()
                    w.lastTestResult = res
                    KL.Log.info("UI", res.summary)
                end
            end,
            onY = function(w)
                if w.activeTab == "ENCLAVES" then
                    KL.DebugFlags.showEnclaveOverlay = not KL.DebugFlags.showEnclaveOverlay
                elseif w.activeTab == "HORDE" then
                    local px, py = getLocalPlayerCoords()
                    sendCmd("DEBUG_TRIGGER_HORDE", { x = px, y = py, intensity = 160 })
                end
            end,
            onClose = function()
                UI.close()
            end,
            getHints = function(w)
                local xLbl = "Terminal"
                local yLbl = nil
                if w.activeTab == "ENCLAVES" then
                    xLbl = "Cycle Camp"
                    yLbl = "AI Overlay"
                elseif w.activeTab == "HORDE" then
                    xLbl = "Heat Map"
                    yLbl = "Horde Drift"
                elseif w.activeTab == "LOG" then
                    xLbl = "Run Tests"
                end
                local hints = {
                    { btn = "A", label = "Activate" },
                    { btn = "B", label = "Close" },
                    { btn = "LB_RB", label = "Tabs" },
                    { btn = "X", label = xLbl },
                }
                if yLbl then
                    hints[#hints + 1] = { btn = "Y", label = yLbl }
                end
                return hints
            end,
        })
    end
end

function UI.open(playerNum)
    if not UI.Window then
        return nil
    end
    if UI._instance then
        UI._instance:setVisible(true)
        UI._instance:bringToTop()
        if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
            KL.UIGamepad.acquireFocus(UI._instance, playerNum)
        end
        return UI._instance
    end
    local okW, win = pcall(function()
        local _, sh = getViewportSize()
        local prefH = math.min(640, math.max(520, sh - 64))
        local wx, wy, ww, wh = responsiveWindowRect(780, prefH, 680, 520)
        if (wy + wh) > (sh - 28) then
            wy = math.max(12, sh - 28 - wh)
        end
        local w = UI.Window:new(wx, wy, ww, wh)
        w:initialise()
        w:addToUIManager()
        return w
    end)
    if not okW or not win then
        return nil
    end
    UI._instance = win
    if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
        KL.UIGamepad.acquireFocus(win, playerNum)
    end
    return win
end

function UI.close()
    if UI._instance then
        if KL.UIGamepad and type(KL.UIGamepad.releaseFocus) == "function" then
            KL.UIGamepad.releaseFocus(UI._instance)
        end
        UI._instance:setVisible(false)
    end
end

function UI.toggle(playerNum)
    if UI._instance and UI._instance:getIsVisible() then
        UI.close()
    else
        UI.open(playerNum)
    end
end

return UI
