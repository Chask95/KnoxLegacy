-- KL_UI_StationTerminal.lua
-- Interactive Utility & Compound Terminal: live substation / pump status,
-- load meters, repair and breaker actions, plus the Base Grid compound card.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "KL_Core"
require "KL_Infrastructure"
require "KL_MultiplayerSync"
pcall(require, "KL_UI_Theme")
pcall(require, "KL_UI_Gamepad")

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.StationTerminalUI = KnoxLegacy.StationTerminalUI or {}

local KL = KnoxLegacy
local ST = KL.StationTerminalUI

local TIER_ROMAN = { [0] = "0", "I", "II", "III", "IV" }
local TIER_NAMES = { [0] = "Unsecured", "Outpost", "Compound", "Stronghold", "Bastion" }

local FALLBACK_C = {
    windowBg     = { r = 0.055, g = 0.075, b = 0.098, a = 0.96 },
    windowBorder = { r = 0.220, g = 0.340, b = 0.420, a = 0.92 },
    surface      = { r = 0.082, g = 0.110, b = 0.142, a = 0.94 },
    surfaceAlt   = { r = 0.105, g = 0.140, b = 0.178, a = 0.92 },
    surfaceDark  = { r = 0.038, g = 0.052, b = 0.070, a = 0.96 },
    border       = { r = 0.200, g = 0.310, b = 0.380, a = 0.88 },
    borderBright = { r = 0.340, g = 0.560, b = 0.660, a = 0.95 },
    accent       = { r = 0.280, g = 0.780, b = 0.860, a = 1.00 },
    ok           = { r = 0.240, g = 0.880, b = 0.540, a = 1.00 },
    warn         = { r = 0.960, g = 0.760, b = 0.260, a = 1.00 },
    danger       = { r = 0.960, g = 0.340, b = 0.300, a = 1.00 },
    info         = { r = 0.380, g = 0.820, b = 0.980, a = 1.00 },
    text         = { r = 0.930, g = 0.950, b = 0.960, a = 1.00 },
    textMuted    = { r = 0.680, g = 0.750, b = 0.800, a = 1.00 },
    textDim      = { r = 0.460, g = 0.540, b = 0.600, a = 1.00 },
    pillBgAlpha  = 0.86,
}

-------------------------------------------------------------------------------
-- Thin nil-safe forwarders to KnoxLegacy.UITheme (no duplicated fallback logic)
-------------------------------------------------------------------------------
local function getTheme()
    return KL.UITheme
end

local function palette()
    local T = getTheme()
    if T and type(T.C) == "table" then return T.C end
    return FALLBACK_C
end

local function getLocalPlayer()
    if KL.Util and type(KL.Util.getLocalPlayer) == "function" then
        return KL.Util.getLocalPlayer()
    end
    if type(getSpecificPlayer) == "function" then
        local okS, sp = pcall(getSpecificPlayer, 0)
        if okS and sp then return sp end
    end
    return nil
end

local function getPlayerPos(p)
    if p and type(p.getX) == "function" and type(p.getY) == "function" then
        local okX, x = pcall(function() return p:getX() end)
        local okY, y = pcall(function() return p:getY() end)
        if okX and okY and type(x) == "number" and type(y) == "number" then
            return x, y
        end
    end
    return nil, nil
end

local function getViewportSize()
    local T = getTheme()
    if T and type(T.getViewportSize) == "function" then return T.getViewportSize() end
    return 1280, 720
end

local function responsiveWindowRect(prefW, prefH, minW, minH)
    local T = getTheme()
    if T and type(T.responsiveWindowRect) == "function" then
        return T.responsiveWindowRect(prefW, prefH, minW, minH)
    end
    return 16, 16, prefW or 760, prefH or 660
end

local function fontHeight(font)
    local T = getTheme()
    if T and type(T.fontHeight) == "function" then return T.fontHeight(font) end
    return 15
end

local function textWidth(font, text)
    local T = getTheme()
    if T and type(T.measureText) == "function" then return T.measureText(font, text) end
    if T and type(T.measureTextX) == "function" then return T.measureTextX(font, text) end
    return #tostring(text or "") * 7
end

local function truncateToWidth(font, text, maxW)
    local T = getTheme()
    if T and type(T.truncateToWidth) == "function" then return T.truncateToWidth(font, text, maxW) end
    return tostring(text or "")
end

local function styleWindow(win)
    local T = getTheme()
    if T and type(T.styleWindow) == "function" then T.styleWindow(win) end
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
    return math.floor(textWidth(font, text)) + 20
end

local function drawPillRight(panel, text, rightX, y, r, g, b, font, h)
    local T = getTheme()
    if T and type(T.drawPillRight) == "function" then return T.drawPillRight(panel, text, rightX, y, r, g, b, font, h) end
    return math.floor((tonumber(rightX) or 0) - math.floor(textWidth(font, text) + 14)) - 6
end

local function drawBar(panel, x, y, w, h, frac, r, g, b, showMidTick)
    local T = getTheme()
    if T and type(T.drawBar) == "function" then T.drawBar(panel, x, y, w, h, frac, r, g, b, showMidTick) end
end

local function statusColor(status, tripped, override)
    local T = getTheme()
    if T and type(T.statusColor) == "function" then return T.statusColor(status, tripped, override) end
    return 0.52, 0.58, 0.64
end

local function loadColor(ratio)
    local T = getTheme()
    if T and type(T.loadColor) == "function" then return T.loadColor(ratio) end
    return 0.24, 0.88, 0.52
end

-------------------------------------------------------------------------------
-- Data helpers
-------------------------------------------------------------------------------
local function baseGridReady(fnName)
    return KL.BaseGrid ~= nil and type(KL.BaseGrid[fnName]) == "function"
end

local function pickValue(t, keys)
    if type(t) ~= "table" then
        return nil
    end
    for i = 1, #keys do
        local v = t[keys[i]]
        if v ~= nil then
            return v
        end
    end
    return nil
end

local function pickNumber(sources, keys)
    for i = 1, #sources do
        local v = pickValue(sources[i], keys)
        if type(v) == "number" then
            return v
        end
    end
    return nil
end

local function nodeTypeKey(node)
    if type(node) ~= "table" then
        return nil
    end
    local t = node.nodeType or node.type or node.kind
    if t == nil then
        return nil
    end
    local NT = (KL.BaseGrid and KL.BaseGrid.NODE_TYPES) or {}
    local keys = { "JUNCTION_BOX", "FLOODLIGHT_TOWER", "PERIMETER_ALARM", "SUPPLY_BEACON", "AUTO_TURRET", "WATER_PURIFIER" }
    for i = 1, #keys do
        if t == keys[i] or (NT[keys[i]] ~= nil and t == NT[keys[i]]) then
            return keys[i]
        end
    end
    return nil
end

local function readCompound(sectorId, playerId)
    local info = {
        tier = 0, tierName = TIER_NAMES[0], score = 0,
        junction = 0, floodlight = 0, alarm = 0, beacon = 0,
        turret = 0, purifier = 0,
        turretAmmo = 0, turretKills = 0, purifierWater = 0,
        uptime = 0, supplyReady = false, cooldown = 0,
        alert = nil, beaconNodeId = nil, hasData = false,
    }
    if not sectorId or not KL.BaseGrid then
        return info
    end

    if baseGridReady("getCompoundSummary") then
        local ok, s = pcall(KL.BaseGrid.getCompoundSummary, sectorId, playerId)
        if ok and type(s) == "table" then
            info.hasData = true
            local sources = { s.nodeCounts, s.activeCounts, s.counts, s }
            local tier = pickNumber({ s }, { "tier", "tierLevel", "compoundTier" })
            info.tier = KL.Util.clamp(math.floor(tier or 0), 0, 4)
            local nm = pickValue(s, { "tierName", "tierLabel", "label" })
            info.tierName = (type(nm) == "string" and nm ~= "") and nm or TIER_NAMES[info.tier]
            info.score = KL.Util.clamp(pickNumber({ s }, { "fortificationScore", "fortification", "score" }) or 0, 0, 100)
            info.junction = pickNumber(sources, { "junctionBoxes", "junctionBox", "junctions", "JUNCTION_BOX" }) or 0
            info.floodlight = pickNumber(sources, { "floodlights", "floodlightTowers", "floodlight", "FLOODLIGHT_TOWER" }) or 0
            info.alarm = pickNumber(sources, { "alarms", "perimeterAlarms", "alarm", "PERIMETER_ALARM" }) or 0
            info.beacon = pickNumber(sources, { "beacons", "supplyBeacons", "beacon", "SUPPLY_BEACON" }) or 0
            info.turret = pickNumber(sources, { "autoTurrets", "turrets", "AUTO_TURRET" }) or 0
            info.purifier = pickNumber(sources, { "waterPurifiers", "purifiers", "WATER_PURIFIER" }) or 0
            info.turretAmmo = pickNumber({ s }, { "turretAmmo" }) or 0
            info.turretKills = pickNumber({ s }, { "turretKills" }) or 0
            info.purifierWater = pickNumber({ s }, { "purifierWater" }) or 0
            info.uptime = pickNumber({ s }, { "uptimeHours", "uptime" }) or 0
            info.cooldown = pickNumber({ s }, { "nextDropReadyInHours", "supplyCooldownHours", "cooldownHours" }) or 0
            local ready = pickValue(s, { "supplyDropReady", "dropReady", "supplyReady" })
            if ready == nil then
                ready = (s.nextDropReadyInHours ~= nil) and info.cooldown <= 0
            end
            info.supplyReady = ready == true
        end
    end

    if baseGridReady("getActiveAlertForSector") then
        local okA, alert = pcall(KL.BaseGrid.getActiveAlertForSector, sectorId)
        if okA and alert then
            info.alert = alert
        end
    end

    if baseGridReady("getNodes") then
        local okN, nodes = pcall(KL.BaseGrid.getNodes)
        if okN and type(nodes) == "table" then
            local counted = { JUNCTION_BOX = 0, FLOODLIGHT_TOWER = 0, PERIMETER_ALARM = 0, SUPPLY_BEACON = 0, AUTO_TURRET = 0, WATER_PURIFIER = 0 }
            for _, node in pairs(nodes) do
                local key = nodeTypeKey(node)
                if key and type(node.x) == "number" and type(node.y) == "number" then
                    local nsid = node.sectorId
                    if not nsid and KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function" then
                        local okS, r = pcall(KL.Infrastructure.getSectorIdForCoords, node.x, node.y)
                        if okS then nsid = r end
                    end
                    if nsid == sectorId then
                        counted[key] = counted[key] + 1
                        if key == "SUPPLY_BEACON" and node.id ~= nil and not info.beaconNodeId then
                            info.beaconNodeId = node.id
                        end
                    end
                end
            end
            if not info.hasData then
                info.junction = counted.JUNCTION_BOX
                info.floodlight = counted.FLOODLIGHT_TOWER
                info.alarm = counted.PERIMETER_ALARM
                info.beacon = counted.SUPPLY_BEACON
                info.turret = counted.AUTO_TURRET
                info.purifier = counted.WATER_PURIFIER
                info.supplyReady = counted.SUPPLY_BEACON > 0
            end
        end
    end
    return info
end

local function resolveDefaultSector()
    local sectors = (KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function")
        and KL.Infrastructure.getSectors() or nil
    if type(sectors) ~= "table" then
        return nil
    end
    local px, py = getPlayerPos(getLocalPlayer())
    if px and py then
        if type(KL.Infrastructure.getSectorIdForCoords) == "function" then
            local ok, sid = pcall(KL.Infrastructure.getSectorIdForCoords, px, py)
            if ok and sid and sectors[sid] then
                return sid
            end
        end
        if type(KL.Infrastructure.findNearestFacility) == "function" then
            local ok, fac = pcall(KL.Infrastructure.findNearestFacility, px, py, 99999)
            if ok and type(fac) == "table" and fac.sectorId then
                return fac.sectorId
            end
        end
    end
    local ids = KL.Util.sortedKeys(sectors)
    return ids[1]
end

local function dispatchAction(actionName, cmdKey, params)
    local p = getLocalPlayer()
    if KL.TimedActions and type(KL.TimedActions.queueOrRun) == "function" and p then
        local ok, handled = pcall(KL.TimedActions.queueOrRun, actionName, p, params)
        if ok and handled then
            return true
        end
    end
    if KL.Sync and type(KL.Sync.sendToServer) == "function" then
        local cmd = (KL.Sync.CMD and KL.Sync.CMD[cmdKey]) or cmdKey
        pcall(KL.Sync.sendToServer, cmd, params)
        return true
    end
    return false
end

local function formatRepairReq(playerObj, sectorId, utilityType)
    if not sectorId or not KL.Infrastructure or type(KL.Infrastructure.canPerformRepair) ~= "function" then
        return false, "Requirements unavailable", "unavailable"
    end
    local okCall, canRep, reason, spec = pcall(KL.Infrastructure.canPerformRepair, playerObj, sectorId, utilityType)
    if not okCall then
        return false, "Requirements unavailable", "error"
    end
    if reason == "already_optimal" then
        return false, "Optimal (95%+) - no repair needed", reason
    end
    if not spec then
        return canRep, tostring(reason or "No spec"), tostring(reason or "")
    end
    local parts = {}
    if type(spec.skills) == "table" then
        local skKeys = KL.Util.sortedKeys(spec.skills)
        for i = 1, #skKeys do
            local k = skKeys[i]
            parts[#parts + 1] = k .. " " .. tostring(spec.skills[k])
        end
    end
    local itemParts = {}
    if type(spec.items) == "table" then
        for i = 1, #spec.items do
            local it = spec.items[i]
            local shortName = tostring(it.type or ""):gsub("^KnoxLegacy%.KL_", ""):gsub("^Base%.", "")
            itemParts[#itemParts + 1] = tostring(it.count or 1) .. "x " .. shortName
        end
    end
    local summary = string.format("Stage %d: %s | %s",
        tonumber(spec.stage) or 1,
        table.concat(parts, ", "),
        table.concat(itemParts, ", "))
    return canRep, summary, tostring(reason or "")
end

local function formatUptime(hours)
    local h = math.floor(tonumber(hours) or 0)
    local d = math.floor(h / 24)
    if d > 0 then
        return string.format("%dd %dh", d, h - d * 24)
    end
    return string.format("%dh", h)
end

local COMPOUND_BADGE_IDS = {
    grid_tied_base = true,
    knox_bastion = true,
    logistics_commander = true,
    automated_bastion = true,
}

local function readCompoundMilestoneHint(playerId)
    if not KL.Milestones or type(KL.Milestones.getSummary) ~= "function" then
        return nil
    end
    local ok, sum = pcall(KL.Milestones.getSummary, playerId)
    if not ok or type(sum) ~= "table" or type(sum.badges) ~= "table" then
        return nil
    end
    local unlockedCnt, totalCnt = 0, 0
    local nextLocked = nil
    local lastUnlocked = nil
    for i = 1, #sum.badges do
        local b = sum.badges[i]
        if type(b) == "table" and COMPOUND_BADGE_IDS[b.id] then
            totalCnt = totalCnt + 1
            if b.unlocked then
                unlockedCnt = unlockedCnt + 1
                lastUnlocked = b
            elseif not nextLocked then
                nextLocked = b
            end
        end
    end
    if totalCnt == 0 then
        return nil
    end
    return {
        unlocked = unlockedCnt,
        total = totalCnt,
        featured = nextLocked or lastUnlocked,
    }
end

-------------------------------------------------------------------------------
-- Elevated Utility Card Renderer (Power Substation / Water Pump)
-------------------------------------------------------------------------------
local function computeTerminalLayout(panel)
    local font = UIFont and UIFont.Small or nil
    local fontMed = UIFont and UIFont.Medium or font
    local fSmH = fontHeight(font)
    local fMedH = fontHeight(fontMed)
    local pillH = math.max(16, fSmH + 2)
    local hdrBarH = math.max(32, math.max(24, fMedH + 8) + 6)
    local hdrDivOff = math.max(25, math.max(fMedH, pillH) + 7)
    local rowH = math.max(fSmH, pillH)
    local utilH = hdrDivOff + 5 + rowH + 6 + math.max(fSmH, 14) + 6 + rowH + 7
    local pwrY = 22 + hdrBarH + 6
    local wtrY = pwrY + utilH + 6
    local actY = wtrY + utilH + 6
    local actBtnH = math.max(24, fSmH + 8)
    local actReqY = actY + hdrDivOff + 5
    local actFbY = actReqY + fSmH + 4
    local actBtnY = actFbY + rowH + 6
    local actH = (actBtnY - actY) + actBtnH + 8
    local compY = actY + actH + 6
    local compH = math.max(180, (panel.height or 660) - compY - 12)
    return {
        fSmH = fSmH,
        fMedH = fMedH,
        pillH = pillH,
        hdrBarH = hdrBarH,
        hdrDivOff = hdrDivOff,
        rowH = rowH,
        utilH = utilH,
        pwrY = pwrY,
        wtrY = wtrY,
        actY = actY,
        actReqY = actReqY,
        actFbY = actFbY,
        actBtnY = actBtnY,
        actBtnH = actBtnH,
        actH = actH,
        compY = compY,
        compH = compH,
    }
end

local function drawUtilityCard(panel, y, label, util, isTarget, font, fontMed, lay)
    local C = palette()
    local x = 12
    local w = panel.width - 24
    local fSmH = (lay and lay.fSmH) or fontHeight(font)
    local pillH = (lay and lay.pillH) or math.max(16, fSmH + 2)
    local hdrDivOff = (lay and lay.hdrDivOff) or math.max(25, math.max(fontHeight(fontMed), pillH) + 7)
    local rowH = (lay and lay.rowH) or math.max(fSmH, pillH)
    local h = (lay and lay.utilH) or (hdrDivOff + 5 + rowH + 6 + math.max(fSmH, 14) + 6 + rowH + 7)

    if type(util) ~= "table" then
        drawCard(panel, x, y, w, h, C.textDim, label, fontMed)
        panel:drawText("No utility data available.", x + 12, y + hdrDivOff + 8, C.textDim.r, C.textDim.g, C.textDim.b, 1.0, font)
        return
    end

    local tripped = util.breakerTripped == true
    local override = (tonumber(util.fuelOverrideHours) or 0) > 0
    local status = tripped and "TRIPPED" or tostring(util.status or "OFFLINE")
    local sr, sg, sb = statusColor(status, tripped, override)

    drawCard(panel, x, y, w, h, { r = sr, g = sg, b = sb }, nil, fontMed)
    if isTarget and type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(x, y, w, h, 0.92, C.borderBright.r, C.borderBright.g, C.borderBright.b)
    end
    if type(panel.drawRect) == "function" then
        panel:drawRect(x + 10, y + hdrDivOff, math.max(0, w - 20), 1, 0.55, C.border.r, C.border.g, C.border.b)
    end

    -- Top-right status pills via drawPillRight (ZERO overlap)
    local pills = {}
    if isTarget then
        pills[#pills + 1] = { "TARGET", C.accent.r, C.accent.g, C.accent.b }
    end
    if override then
        pills[#pills + 1] = { string.format("OVR %.0fh", tonumber(util.fuelOverrideHours) or 0), C.warn.r, C.warn.g, C.warn.b }
    end
    if util.brownoutActive then
        pills[#pills + 1] = { "BROWNOUT", 1.00, 0.58, 0.24 }
    end
    if tripped then
        pills[#pills + 1] = { "BREAKER", C.danger.r, C.danger.g, C.danger.b }
    end
    pills[#pills + 1] = { status, sr, sg, sb }

    local curRight = x + w - 8
    for i = #pills, 1, -1 do
        local p = pills[i]
        curRight = drawPillRight(panel, p[1], curRight, y + 5, p[2], p[3], p[4], font, pillH)
    end

    local titleMaxW = math.max(80, curRight - (x + 11) - 4)
    local titleDisp = truncateToWidth(fontMed, tostring(util.name or label), titleMaxW)
    panel:drawText(titleDisp, x + 11, y + 5, C.text.r, C.text.g, C.text.b, 1.0, fontMed)

    -- Row 1: Stage pill + Integrity label + bar + percentage (measured X, ZERO collision)
    local stage = math.floor(tonumber(util.stage) or 0)
    local integrity = KL.Util.clamp(tonumber(util.integrity) or 0, 0, 100)
    local stgR, stgG, stgB = C.textMuted.r, C.textMuted.g, C.textMuted.b
    if stage >= 3 then
        stgR, stgG, stgB = C.ok.r, C.ok.g, C.ok.b
    elseif stage >= 1 then
        stgR, stgG, stgB = C.warn.r, C.warn.g, C.warn.b
    end
    local r1Y = y + hdrDivOff + 5
    local r1TextY = r1Y + math.max(0, math.floor((rowH - fSmH) * 0.5))
    local nextX = x + 12 + drawPill(panel, string.format("STAGE %d/3", stage), x + 12, r1Y, stgR, stgG, stgB, font, pillH)
    panel:drawText("Integrity", nextX + 4, r1TextY, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    local intPctTxt = string.format("%.0f%%", integrity)
    local intPctW = math.max(38, math.floor(textWidth(font, intPctTxt)) + 8)
    local intBarX = nextX + 4 + math.floor(textWidth(font, "Integrity")) + 8
    local intBarW = math.max(80, (x + w - 12 - intPctW) - intBarX)
    local ir, ig, ib = C.info.r, C.info.g, C.info.b
    if integrity < 40 then
        ir, ig, ib = C.danger.r, C.danger.g, C.danger.b
    elseif integrity < 75 then
        ir, ig, ib = C.warn.r, C.warn.g, C.warn.b
    end
    drawBar(panel, intBarX, r1Y + math.max(2, math.floor((rowH - 10) * 0.5)), intBarW, 10, integrity / 100.0, ir, ig, ib, true)
    panel:drawText(intPctTxt, intBarX + intBarW + 8, r1TextY, ir, ig, ib, 1.0, font)

    -- Row 2: kW Load bar (measured label X, ZERO collision)
    local r2Y = r1Y + rowH + 6
    local r2H = math.max(fSmH, 14)
    local cap = tonumber(util.capacityKw) or 0
    local load = tonumber(util.loadKw) or 0
    local ratio = 0
    if cap > 0 then
        ratio = load / cap
    elseif load > 0 then
        ratio = 1.2
    end
    local lr, lg, lb = loadColor(ratio)
    local kwText = string.format("%.0f / %.0f kW (%.0f%%)", load, cap, ratio * 100)
    local kwW = math.max(136, math.floor(textWidth(font, kwText)) + 10)
    panel:drawText("kW Load", x + 12, r2Y, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    local loadBarX = x + 12 + math.floor(textWidth(font, "kW Load")) + 10
    local loadBarW = math.max(80, (x + w - 12 - kwW) - loadBarX)
    drawBar(panel, loadBarX, r2Y + math.max(1, math.floor((r2H - 12) * 0.5)), loadBarW, 12, ratio, lr, lg, lb, true)
    panel:drawText(kwText, x + w - kwW - 4, r2Y, lr, lg, lb, 1.0, font)

    -- Row 3: Tie-Line Assist indicator
    local r3Y = r2Y + r2H + 6
    local r3TextY = r3Y + math.max(0, math.floor((rowH - fSmH) * 0.5))
    local tie = tonumber(util.tieLineAssistKw) or 0
    if tie > 0 then
        local tx = x + 12 + drawPill(panel, string.format("TIE-LINE +%.0f kW", tie), x + 12, r3Y, C.info.r, C.info.g, C.info.b, font, pillH)
        local remW = math.max(60, (x + w - 12) - (tx + 2))
        panel:drawText(truncateToWidth(font, "Receiving surplus power from adjacent ONLINE substation", remW), tx + 2, r3TextY, C.info.r, C.info.g, C.info.b, 0.90, font)
    else
        local tx = x + 12 + drawPill(panel, "TIE-LINE STANDBY", x + 12, r3Y, C.textDim.r, C.textDim.g, C.textDim.b, font, pillH)
        local remW = math.max(60, (x + w - 12) - (tx + 2))
        panel:drawText(truncateToWidth(font, "No adjacent grid surplus currently linked", remW), tx + 2, r3TextY, C.textDim.r, C.textDim.g, C.textDim.b, 0.92, font)
    end
end

-------------------------------------------------------------------------------
-- Window Definition
-------------------------------------------------------------------------------
if type(ISCollapsableWindow) == "table" and type(ISCollapsableWindow.derive) == "function" then
    ST.Window = ISCollapsableWindow:derive("KL_StationTerminalWindow")
    local Win = ST.Window

    function Win:new(x, y, w, h)
        local o = ISCollapsableWindow.new(self, x, y, w, h)
        o.title = KL.Util.safeText("UI_KL_TerminalTitle", "Knox Legacy - Utility & Compound Terminal")
        o.resizable = false
        o.moveWithMouse = true
        styleWindow(o)
        o.sectorId = nil
        o.utilityType = "power"
        o.frame = 0
        o.lastFeedback = nil
        o.compound = readCompound(nil, nil)
        o:setWantKeyEvents(false)
        return o
    end

    function Win:close()
        ST.close()
    end

    function Win:addTerminalButton(x, y, w, label, variant, fn)
        local btn = ISButton:new(x, y, w, 24, label, self, function()
            local ok = pcall(fn)
            if not ok and KL.Log and type(KL.Log.warn) == "function" then
                pcall(KL.Log.warn, "UI", "Terminal action failed")
            end
        end)
        btn:initialise()
        styleButton(btn, variant or "secondary")
        self:addChild(btn)
        return btn
    end

    function Win:createChildren()
        ISCollapsableWindow.createChildren(self)
        local W = self.width
        local lay = computeTerminalLayout(self)

        -- Header controls (sector selector + Power/Water switcher tabs)
        local hdrBtnY = 22 + math.max(3, math.floor((lay.hdrBarH - 24) * 0.5))
        self.btnPrev = self:addTerminalButton(16, hdrBtnY, 28, "<", "secondary", function() self:cycleSector(-1) end)
        self.btnNext = self:addTerminalButton(48, hdrBtnY, 28, ">", "secondary", function() self:cycleSector(1) end)

        self.btnPower = self:addTerminalButton(W - 180, hdrBtnY, 80, "POWER", "tabActive", function()
            self.utilityType = "power"
            self.lastFeedback = nil
            self:updateButtons()
        end)
        self.btnWater = self:addTerminalButton(W - 96, hdrBtnY, 80, "WATER", "tab", function()
            self.utilityType = "water"
            self.lastFeedback = nil
            self:updateButtons()
        end)

        -- 5 color-coded action buttons seated cleanly inside the dynamic Action card
        local padIn = 22
        local gap = 6
        local usableW = math.max(360, W - padIn * 2 - 4 * gap)
        local wRepair = math.floor(usableW * 0.19)
        local wReset = math.floor(usableW * 0.20)
        local wFuel = math.floor(usableW * 0.25)
        local wSiren = math.floor(usableW * 0.20)
        local x0 = padIn
        local x1 = x0 + wRepair + gap
        local x2 = x1 + wReset + gap
        local x3 = x2 + wFuel + gap
        local x4 = x3 + wSiren + gap
        local wIntel = math.max(72, (W - padIn) - x4)
        local by = lay.actBtnY
        self.btnRepair = self:addTerminalButton(x0, by, wRepair, "Repair Stage", "success", function()
            local p = getLocalPlayer()
            local canRep, _, reason = formatRepairReq(p, self.sectorId, self.utilityType)
            if not canRep then
                local msg = "Repair blocked: " .. tostring(reason)
                self.lastFeedback = msg
                if p and type(p.Say) == "function" then
                    pcall(function() p:Say(msg) end)
                end
                return
            end
            self.lastFeedback = nil
            dispatchAction("repair", "REPAIR_UTILITY", { sectorId = self.sectorId, utilityType = self.utilityType })
        end)
        self.btnReset = self:addTerminalButton(x1, by, wReset, "Reset Breaker", "warn", function()
            dispatchAction("reset_breaker", "RESET_BREAKER", { sectorId = self.sectorId, utilityType = self.utilityType })
        end)
        self.btnFuel = self:addTerminalButton(x2, by, wFuel, "Fuel Override 36h", "primary", function()
            dispatchAction("fuel_override", "ACTIVATE_FUEL_OVERRIDE", { sectorId = self.sectorId, utilityType = self.utilityType })
        end)
        self.btnSiren = self:addTerminalButton(x3, by, wSiren, "Overload Siren", "danger", function()
            dispatchAction("sabotage", "TRIGGER_SABOTAGE", { sectorId = self.sectorId, utilityType = self.utilityType })
        end)
        self.btnIntel = self:addTerminalButton(x4, by, wIntel, "Intel Map", "secondary", function()
            if KL.IntelUI and type(KL.IntelUI.toggle) == "function" then
                KL.IntelUI.toggle()
            end
        end)

        -- Supply Drop button seated cleanly inside bottom of Compound card
        local supW = math.max(206, math.floor(textWidth(UIFont and UIFont.Small or nil, "Request Supply Drop") + 28))
        self.btnSupply = self:addTerminalButton(22, self.height - 46, supW, "Request Supply Drop", "primary", function()
            local info = self.compound
            if info and info.beaconNodeId ~= nil then
                local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.REQUEST_SUPPLY_DROP) or "REQUEST_SUPPLY_DROP"
                KL.Sync.sendToServer(cmd, { nodeId = info.beaconNodeId })
            end
        end)

        self:setSector(resolveDefaultSector())
        if KL.UIGamepad and type(KL.UIGamepad.refreshFocus) == "function" then
            KL.UIGamepad.refreshFocus(self)
        end
    end

    function Win:setSector(sectorId)
        self.sectorId = sectorId
        self.lastFeedback = nil
        self:refreshData()
        self:updateButtons()
    end

    function Win:cycleSector(step)
        local sectors = (KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function")
            and KL.Infrastructure.getSectors() or nil
        if type(sectors) ~= "table" then
            return
        end
        local ids = KL.Util.sortedKeys(sectors)
        if #ids == 0 then
            return
        end
        local idx = 1
        for i = 1, #ids do
            if ids[i] == self.sectorId then
                idx = i
                break
            end
        end
        idx = ((idx - 1 + step) % #ids) + 1
        self:setSector(ids[idx])
    end

    function Win:getSector()
        if not self.sectorId or not KL.Infrastructure or type(KL.Infrastructure.getSector) ~= "function" then
            return nil
        end
        local ok, sec = pcall(KL.Infrastructure.getSector, self.sectorId)
        if ok and type(sec) == "table" then
            return sec
        end
        return nil
    end

    function Win:getSectorIndexLabel()
        local sectors = (KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function")
            and KL.Infrastructure.getSectors() or nil
        if type(sectors) ~= "table" then
            return ""
        end
        local ids = KL.Util.sortedKeys(sectors)
        for i = 1, #ids do
            if ids[i] == self.sectorId then
                return string.format("(%d/%d)", i, #ids)
            end
        end
        return ""
    end

    function Win:refreshData()
        local playerId = KL.Util.getPlayerId(getLocalPlayer())
        self.compound = readCompound(self.sectorId, playerId)
    end

    function Win:updateButtons()
        local function setEnabled(btn, state)
            if btn and type(btn.setEnable) == "function" then
                pcall(function() btn:setEnable(state) end)
            end
        end
        local sec = self:getSector()
        local util = sec and sec[self.utilityType] or nil
        setTabActive(self.btnPower, self.utilityType == "power")
        setTabActive(self.btnWater, self.utilityType == "water")
        setEnabled(self.btnRepair, util ~= nil)
        setEnabled(self.btnReset, util ~= nil and util.breakerTripped == true)
        setEnabled(self.btnFuel, util ~= nil)
        setEnabled(self.btnSiren, util ~= nil)
        local info = self.compound
        local supplyOk = (info ~= nil and info.beacon > 0 and info.supplyReady == true and info.beaconNodeId ~= nil)
        setEnabled(self.btnSupply, supplyOk)
        styleButton(self.btnSupply, supplyOk and "success" or "secondary")
    end

    function Win:prerender()
        ISCollapsableWindow.prerender(self)
        if self.isCollapsed then
            return
        end
        local ok = pcall(function() self:renderTerminal() end)
        if not ok then
            self:drawText("Terminal data unavailable", 14, 60, 1.0, 0.45, 0.35, 1.0, UIFont and UIFont.Small or nil)
        end
    end

    function Win:render()
        if type(ISCollapsableWindow.render) == "function" then
            ISCollapsableWindow.render(self)
        end
        if KL.UIGamepad and type(KL.UIGamepad.drawOverlay) == "function" then
            pcall(KL.UIGamepad.drawOverlay, self)
        end
    end

    function Win:renderTerminal()
        self.frame = self.frame + 1
        if self.frame % 20 == 1 then
            self:refreshData()
            self:updateButtons()
        end

        local C = palette()
        local font = UIFont and UIFont.Small or nil
        local fontMed = UIFont and UIFont.Medium or font
        local sec = self:getSector()
        local W = self.width
        local lay = computeTerminalLayout(self)

        -- Styled Header Bar backdrop (buttons render cleanly on top since this runs in prerender)
        self:drawRect(12, 22, W - 24, lay.hdrBarH, 0.94, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
        if type(self.drawRectBorder) == "function" then
            self:drawRectBorder(12, 22, W - 24, lay.hdrBarH, 0.80, C.border.r, C.border.g, C.border.b)
        end
        local sname = sec and tostring(sec.name or self.sectorId) or "No Sector Selected"
        local idxLbl = self:getSectorIndexLabel()
        local tgtLbl = "TARGET"
        local tgtX = W - 186 - textWidth(font, tgtLbl)
        local idxW = (idxLbl ~= "") and (textWidth(font, idxLbl) + 8) or 0
        local headerMaxW = math.max(80, tgtX - 86 - idxW - 10)
        local dispName = truncateToWidth(fontMed, sname, headerMaxW)
        local hdrMedY = 22 + math.max(3, math.floor((lay.hdrBarH - lay.fMedH) * 0.5))
        local hdrSmY = 22 + math.max(4, math.floor((lay.hdrBarH - lay.fSmH) * 0.5))
        self:drawText(dispName, 86, hdrMedY, C.accent.r, C.accent.g, C.accent.b, 1.0, fontMed)
        if idxLbl ~= "" then
            local nw = textWidth(fontMed, dispName)
            self:drawText(idxLbl, 92 + nw, hdrSmY, C.textDim.r, C.textDim.g, C.textDim.b, 0.95, font)
        end
        self:drawText(tgtLbl, tgtX, hdrSmY, C.textDim.r, C.textDim.g, C.textDim.b, 0.95, font)

        -- Elevated Power Substation & Water Pump Cards (font-aware dynamic Y)
        if not sec then
            drawCard(self, 12, lay.pwrY, W - 24, lay.utilH * 2 + 6, C.textDim, "UTILITY TELEMETRY", fontMed)
            self:drawText("No utility data available for this sector.", 24, lay.pwrY + lay.hdrDivOff + 10, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
        else
            drawUtilityCard(self, lay.pwrY, "Power Substation", sec.power, self.utilityType == "power", font, fontMed, lay)
            drawUtilityCard(self, lay.wtrY, "Water Pump", sec.water, self.utilityType == "water", font, fontMed, lay)
        end

        -- Elevated Station Actions & Repair Card (action buttons synced to lay.actBtnY)
        local actY = lay.actY
        local actH = lay.actH
        local targetTag = string.upper(tostring(self.utilityType or "power"))
        drawCard(self, 12, actY, W - 24, actH, C.accent, "STATION ACTIONS  -  " .. targetTag, fontMed)

        local maxLineW = math.max(160, W - 48)
        local canRep, reqLine, repReason = formatRepairReq(getLocalPlayer(), self.sectorId, self.utilityType)
        local reqText = "Repair: " .. tostring(reqLine or "Unavailable")
        self:drawText(truncateToWidth(font, reqText, maxLineW), 22, lay.actReqY, C.warn.r, C.warn.g, C.warn.b, 0.98, font)

        local fbY = lay.actFbY
        local fbTxtY = fbY + math.max(0, math.floor((lay.rowH - lay.fSmH) * 0.5))
        if self.lastFeedback then
            local cleanFb = tostring(self.lastFeedback):gsub("KnoxLegacy%.KL_", ""):gsub("Base%.", "")
            local nx = 22 + drawPill(self, "BLOCKED", 22, fbY, C.danger.r, C.danger.g, C.danger.b, font, lay.pillH)
            self:drawText(truncateToWidth(font, cleanFb, (W - 22) - nx), nx + 2, fbTxtY, C.danger.r, C.danger.g, C.danger.b, 1.0, font)
        elseif not canRep and repReason and repReason ~= "already_optimal" and string.sub(repReason, 1, 21) == "missing_requirements:" then
            local cleanMiss = string.sub(repReason, 22):gsub("KnoxLegacy%.KL_", ""):gsub("Base%.", "")
            local nx = 22 + drawPill(self, "MISSING", 22, fbY, C.warn.r, C.warn.g, C.warn.b, font, lay.pillH)
            self:drawText(truncateToWidth(font, cleanMiss, (W - 22) - nx), nx + 2, fbTxtY, C.warn.r, C.warn.g, C.warn.b, 0.98, font)
        elseif repReason == "already_optimal" then
            local nx = 22 + drawPill(self, "OPTIMAL", 22, fbY, C.ok.r, C.ok.g, C.ok.b, font, lay.pillH)
            self:drawText("Facility integrity is optimal (95%+).", nx + 2, fbTxtY, C.ok.r, C.ok.g, C.ok.b, 0.96, font)
        elseif canRep then
            local nx = 22 + drawPill(self, "READY", 22, fbY, C.ok.r, C.ok.g, C.ok.b, font, lay.pillH)
            self:drawText("All skills and parts ready - click Repair Stage.", nx + 2, fbTxtY, C.ok.r, C.ok.g, C.ok.b, 0.98, font)
        else
            self:drawText(truncateToWidth(font, tostring(repReason or "Select a valid facility."), maxLineW), 22, fbTxtY, C.textDim.r, C.textDim.g, C.textDim.b, 0.95, font)
        end

        self:renderCompoundCard(font, fontMed, lay)
    end

    function Win:renderCompoundCard(font, fontMed, lay)
        local C = palette()
        local info = self.compound or readCompound(nil, nil)
        local x = 12
        local y = (lay and lay.compY) or 396
        local w = self.width - 24
        local h = (lay and lay.compH) or math.max(180, self.height - y - 12)
        local fSmH = (lay and lay.fSmH) or fontHeight(font)
        local fMedH = (lay and lay.fMedH) or fontHeight(fontMed)
        local pillH = (lay and lay.pillH) or math.max(16, fSmH + 2)
        local hdrDivOff = (lay and lay.hdrDivOff) or math.max(25, math.max(fMedH, pillH) + 7)

        local tr, tg, tb = C.textDim.r, C.textDim.g, C.textDim.b
        if info.tier >= 3 then
            tr, tg, tb = C.ok.r, C.ok.g, C.ok.b
        elseif info.tier >= 1 then
            tr, tg, tb = C.warn.r, C.warn.g, C.warn.b
        end

        drawCard(self, x, y, w, h, { r = tr, g = tg, b = tb }, nil, fontMed)
        local tierBadge = string.format("TIER %s  -  %s", TIER_ROMAN[info.tier] or "0", string.upper(tostring(info.tierName)))
        local tierLeft = drawPillRight(self, tierBadge, x + w - 10, y + 5, tr, tg, tb, font, pillH)
        self:drawText(truncateToWidth(fontMed, "BASE GRID COMPOUND", math.max(80, tierLeft - (x + 11) - 4)),
            x + 11, y + 5, C.text.r, C.text.g, C.text.b, 1.0, fontMed)
        if type(self.drawRect) == "function" then
            self:drawRect(x + 10, y + hdrDivOff, math.max(0, w - 20), 1, 0.55, C.border.r, C.border.g, C.border.b)
        end

        if not baseGridReady("getCompoundSummary") then
            self:drawText("Base Grid module offline.", x + 12, y + hdrDivOff + 8, C.textDim.r, C.textDim.g, C.textDim.b, 1.0, font)
            return
        end

        -- Clean 2x3 Node Inventory Grid (dynamically bounded above btnSupply)
        local btnTop = self.height - 46
        local compact = (h < 250)
        local fortY = y + hdrDivOff + (compact and 4 or 6)
        self:drawText("Fortification", x + 12, fortY, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
        local scoreTxt = string.format("%.0f / 100", info.score)
        local scoreW = math.max(58, math.floor(textWidth(font, scoreTxt)) + 8)
        local fr, fg, fb = C.danger.r, C.danger.g, C.danger.b
        if info.score >= 66 then
            fr, fg, fb = C.ok.r, C.ok.g, C.ok.b
        elseif info.score >= 33 then
            fr, fg, fb = C.warn.r, C.warn.g, C.warn.b
        end
        local fortBarX = x + 12 + math.floor(textWidth(font, "Fortification")) + 10
        local fortBarW = math.max(90, (x + w - 12 - scoreW) - fortBarX)
        drawBar(self, fortBarX, fortY + math.max(1, math.floor((fSmH - 12) * 0.5)), fortBarW, 12, info.score / 100.0, fr, fg, fb, true)
        self:drawText(scoreTxt, x + w - scoreW - 4, fortY, fr, fg, fb, 1.0, font)

        local gridY = fortY + math.max(fSmH, 14) + (compact and 5 or 6)
        local tileGap = 8
        local rowGap = compact and 4 or 6
        local stripH = math.max(24, pillH + 6)
        local stripGap = compact and 5 or 7
        local maxMidH = math.max(84, (btnTop - 6) - gridY)
        local maxTileH = math.floor((maxMidH - stripH - stripGap - rowGap) / 2)
        local minTileH = math.max(32, math.max(fMedH, fSmH) + fSmH + 6)
        local tileH = math.max(32, math.min(math.max(44, minTileH), maxTileH))
        local tileW = math.floor((w - 24 - tileGap * 2) / 3)

        local turretLow = (info.turret > 0 and (info.turretAmmo or 0) <= 0)
        local beaconSub = "Deploy beacon"
        local beaconSubCol = C.textDim
        if info.beacon > 0 then
            if info.supplyReady then
                beaconSub = "Drop READY"
                beaconSubCol = C.ok
            else
                beaconSub = string.format("CD %.1fh", info.cooldown or 0)
                beaconSubCol = C.warn
            end
        end

        local nodesGrid = {
            {
                name = "Junction Boxes",
                count = info.junction,
                sub = "Grid power link",
                subCol = C.textMuted,
                accent = (info.junction > 0) and C.ok or C.textDim,
            },
            {
                name = "Floodlights",
                count = info.floodlight,
                sub = "Night perimeter",
                subCol = C.textMuted,
                accent = (info.floodlight > 0) and C.warn or C.textDim,
            },
            {
                name = "Perimeter Alarms",
                count = info.alarm,
                sub = info.alert and "TRIGGERED!" or "Early warning",
                subCol = info.alert and C.danger or C.textMuted,
                accent = info.alert and C.danger or ((info.alarm > 0) and C.accent or C.textDim),
            },
            {
                name = "Supply Beacons",
                count = info.beacon,
                sub = beaconSub,
                subCol = beaconSubCol,
                accent = (info.beacon > 0 and info.supplyReady) and C.ok or ((info.beacon > 0) and C.warn or C.textDim),
            },
            {
                name = "Auto-Turrets",
                count = info.turret,
                sub = string.format("%d rds | %d kills", math.floor(info.turretAmmo or 0), math.floor(info.turretKills or 0)),
                subCol = turretLow and C.danger or C.info,
                accent = turretLow and C.danger or ((info.turret > 0) and C.ok or C.textDim),
            },
            {
                name = "Water Purifiers",
                count = info.purifier,
                sub = string.format("%d units water", math.floor(info.purifierWater or 0)),
                subCol = C.info,
                accent = (info.purifier > 0) and C.info or C.textDim,
            },
        }

        local subOffY = math.min(tileH - fSmH - 2, math.max(fMedH + 2, fSmH + 4))
        for i = 1, 6 do
            local item = nodesGrid[i]
            local col = (i - 1) % 3
            local row = math.floor((i - 1) / 3)
            local tx = x + 12 + col * (tileW + tileGap)
            local ty = gridY + row * (tileH + rowGap)
            local n = math.floor(item.count or 0)
            local ac = item.accent

            self:drawRect(tx, ty, tileW, tileH, 0.92, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
            if type(self.drawRectBorder) == "function" then
                self:drawRectBorder(tx, ty, tileW, tileH, n > 0 and 0.80 or 0.55,
                    n > 0 and ac.r or C.border.r,
                    n > 0 and ac.g or C.border.g,
                    n > 0 and ac.b or C.border.b)
            end
            self:drawRect(tx, ty, 3, tileH, 0.95, ac.r, ac.g, ac.b)

            local cntStr = tostring(n)
            self:drawText(cntStr, tx + 9, ty + 2, ac.r, ac.g, ac.b, 1.0, fontMed)
            local cntW = math.max(16, math.floor(textWidth(fontMed, cntStr)) + 6)
            self:drawText(truncateToWidth(font, item.name, tileW - cntW - 14), tx + 9 + cntW, ty + 4, C.text.r, C.text.g, C.text.b, 0.96, font)
            self:drawText(truncateToWidth(font, item.sub, tileW - 16), tx + 9, ty + subOffY, item.subCol.r, item.subCol.g, item.subCol.b, 0.95, font)
        end

        -- Alert highlight / Perimeter + Compound Milestone status strip
        local stripY = math.min(gridY + tileH * 2 + rowGap + stripGap, btnTop - stripH - 5)
        local stripPillY = stripY + math.max(2, math.floor((stripH - pillH) * 0.5))
        local stripTxtY = stripY + math.max(3, math.floor((stripH - fSmH) * 0.5))
        if info.alert then
            local pulse = true
            if type(getTimestampMs) == "function" then
                local okT, ms = pcall(getTimestampMs)
                if okT and type(ms) == "number" then
                    pulse = (math.floor(ms / 420) % 2) == 0
                end
            end
            local msg = "PERIMETER ALARM TRIGGERED"
            if type(info.alert) == "string" and info.alert ~= "" then
                msg = string.upper(info.alert)
            elseif type(info.alert) == "table" then
                local m = info.alert.message or info.alert.text
                if type(m) == "string" and m ~= "" then
                    msg = string.upper(m)
                end
            end
            self:drawRect(x + 12, stripY, w - 24, stripH, pulse and 0.62 or 0.36, 0.56, 0.10, 0.09)
            if type(self.drawRectBorder) == "function" then
                self:drawRectBorder(x + 12, stripY, w - 24, stripH, 0.96, C.danger.r, C.danger.g, C.danger.b)
            end
            local ax = x + 18 + drawPill(self, "ALERT", x + 18, stripPillY, C.danger.r, C.danger.g, C.danger.b, font, pillH)
            self:drawText(truncateToWidth(font, msg, (x + w - 18) - ax), ax + 2, stripTxtY, 1.0, 0.88, 0.78, 1.0, font)
        else
            self:drawRect(x + 12, stripY, w - 24, stripH, 0.86, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
            if type(self.drawRectBorder) == "function" then
                self:drawRectBorder(x + 12, stripY, w - 24, stripH, 0.65, C.border.r, C.border.g, C.border.b)
            end
            local sx = x + 18 + drawPill(self, "PERIMETER CLEAR", x + 18, stripPillY, C.ok.r, C.ok.g, C.ok.b, font, pillH)
            local msInfo = readCompoundMilestoneHint(KL.Util.getPlayerId(getLocalPlayer()))
            if msInfo and msInfo.featured then
                local b = msInfo.featured
                local pTag = b.unlocked and "UNLOCKED" or ((type(b.progress) == "string" and b.progress ~= "") and ("LOCKED " .. b.progress) or "LOCKED")
                local pr, pg, pb = b.unlocked and C.ok.r or C.warn.r, b.unlocked and C.ok.g or C.warn.g, b.unlocked and C.ok.b or C.warn.b
                local rightLim = drawPillRight(self, pTag, x + w - 18, stripPillY, pr, pg, pb, font, pillH)
                local msDesc = (type(b.desc) == "string" and b.desc ~= "") and (" - " .. b.desc) or ""
                local msTxt = string.format("Uptime %s | %s%s", formatUptime(info.uptime), tostring(b.label or "Milestone"), msDesc)
                self:drawText(truncateToWidth(font, msTxt, math.max(80, rightLim - sx - 6)), sx + 4, stripTxtY, C.textMuted.r, C.textMuted.g, C.textMuted.b, 0.96, font)
            else
                self:drawText("Grid Uptime: " .. formatUptime(info.uptime), sx + 6, stripTxtY, C.textMuted.r, C.textMuted.g, C.textMuted.b, 0.96, font)
            end
        end

        -- Supply Drop status text right of self.btnSupply (measured X, ZERO overlap)
        local footHintY = (self.height - 46) + math.max(3, math.floor((24 - fSmH) * 0.5))
        local hintX = (self.btnSupply and ((tonumber(self.btnSupply.x) or 22) + (tonumber(self.btnSupply.width) or 206) + 10)) or 238
        local hintMaxW = math.max(100, (x + w - 12) - hintX)
        if info.beacon <= 0 then
            self:drawText(truncateToWidth(font, "Deploy a Supply Drop Beacon in this sector to call aerial resupply.", hintMaxW),
                hintX, footHintY, C.textDim.r, C.textDim.g, C.textDim.b, 0.95, font)
        elseif info.supplyReady then
            self:drawText(truncateToWidth(font, "Beacon linked - aerial supply drop ready for dispatch.", hintMaxW),
                hintX, footHintY, C.ok.r, C.ok.g, C.ok.b, 0.98, font)
        else
            self:drawText(truncateToWidth(font, string.format("Supply beacon recharging - next drop available in %.1fh.", info.cooldown or 0), hintMaxW),
                hintX, footHintY, C.warn.r, C.warn.g, C.warn.b, 0.96, font)
        end
    end
    if KL.UIGamepad and type(KL.UIGamepad.attach) == "function" then
        KL.UIGamepad.attach(Win, {
            getRows = function(w)
                return {
                    { w.btnPrev, w.btnNext, w.btnPower, w.btnWater },
                    { w.btnRepair, w.btnReset, w.btnFuel, w.btnSiren, w.btnIntel },
                    { w.btnSupply },
                }
            end,
            onTabStep = function(w, delta)
                w:cycleSector(delta)
            end,
            onY = function(w)
                w.utilityType = (w.utilityType == "power") and "water" or "power"
                w.lastFeedback = nil
                w:updateButtons()
            end,
            onX = function(w)
                if KL.IntelUI and type(KL.IntelUI.open) == "function" then
                    KL.IntelUI.open(w._klPlayerNum)
                end
            end,
            onClose = function()
                ST.close()
            end,
            getHints = function()
                return {
                    { btn = "A", label = "Activate" },
                    { btn = "B", label = "Close" },
                    { btn = "LB_RB", label = "Sector" },
                    { btn = "Y", label = "Power/Water" },
                    { btn = "X", label = "Intel Map" },
                }
            end,
        })
    end
end

function ST.openForSector(sectorId, playerNum)
    if not ST.Window then
        return nil
    end
    if ST.instance then
        local okV = pcall(function()
            ST.instance:setVisible(true)
            ST.instance:bringToTop()
        end)
        if okV then
            if sectorId then
                pcall(function() ST.instance:setSector(sectorId) end)
            end
            if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
                KL.UIGamepad.acquireFocus(ST.instance, playerNum)
            end
            return ST.instance
        end
        ST.instance = nil
    end
    local ok, win = pcall(function()
        local _, sh = getViewportSize()
        local prefH = math.min(690, math.max(600, sh - 64))
        local wx, wy, ww, wh = responsiveWindowRect(760, prefH, 680, 600)
        if (wy + wh) > (sh - 28) then
            wy = math.max(12, sh - 28 - wh)
        end
        local w = ST.Window:new(wx, wy, ww, wh)
        w:initialise()
        w:addToUIManager()
        return w
    end)
    if not ok or not win then
        ST.instance = nil
        return nil
    end
    ST.instance = win
    if sectorId then
        pcall(function() win:setSector(sectorId) end)
    end
    if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
        KL.UIGamepad.acquireFocus(win, playerNum)
    end
    return win
end

function ST.close()
    local inst = ST.instance
    if not inst then
        return
    end
    if KL.UIGamepad and type(KL.UIGamepad.releaseFocus) == "function" then
        KL.UIGamepad.releaseFocus(inst)
    end
    pcall(function() inst:setVisible(false) end)
    pcall(function() inst:removeFromUIManager() end)
    ST.instance = nil
end

function ST.toggle(sectorId, playerNum)
    local inst = ST.instance
    if inst then
        local okVis, vis = pcall(function() return inst:getIsVisible() end)
        if okVis and vis then
            ST.close()
            return nil
        end
        ST.instance = nil
    end
    return ST.openForSector(sectorId, playerNum)
end

return ST
