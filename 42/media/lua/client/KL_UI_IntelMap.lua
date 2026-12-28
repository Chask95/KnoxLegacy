-- KL_UI_IntelMap.lua
-- Player-facing diegetic Operations, Grid Schematic, Regional Tactical Map,
-- 94.6 MHz Radio & Requests log, and persistent Legacy Milestones window.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISPanel"
require "ISUI/ISButton"
require "KL_Core"
require "KL_Radio"
require "KL_Infrastructure"
require "KL_HordeDirector"
require "KL_NPC_Brain"
pcall(require, "KL_AI_Tactics")
pcall(require, "KL_UI_Theme")
pcall(require, "KL_UI_Gamepad")

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.IntelUI = KnoxLegacy.IntelUI or {}

local KL = KnoxLegacy
local UI = KL.IntelUI

local MAP_MIN_X = 2600
local MAP_MAX_X = 14400
local MAP_MIN_Y = 2000
local MAP_MAX_Y = 13800

local SHORT_SECTOR_NAMES = {
    KL_Sector_Muldraugh = "Muldraugh",
    KL_Sector_Rosewood = "Rosewood",
    KL_Sector_Riverside = "Riverside",
    KL_Sector_WestPoint = "West Pt",
    KL_Sector_MarchRidge = "March Rdg",
    KL_Sector_LouisvilleSouth = "LV South",
    KL_Sector_EchoCreek = "Echo Creek",
    KL_Sector_Ekron = "Ekron",
}

local TIER_ROMAN = { [0] = "0", "I", "II", "III", "IV" }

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
    return 16, 16, prefW or 880, prefH or 620
end

local function fontHeight(font)
    local T = getTheme()
    if T and type(T.fontHeight) == "function" then return T.fontHeight(font) end
    return 15
end

local function measureTextX(font, txt)
    local T = getTheme()
    if T and type(T.measureText) == "function" then return T.measureText(font, txt) end
    if T and type(T.measureTextX) == "function" then return T.measureTextX(font, txt) end
    return #tostring(txt or "") * 7
end

local function measurePill(font, txt)
    local T = getTheme()
    if T and type(T.measurePill) == "function" then return T.measurePill(font, txt) end
    return math.floor(measureTextX(font, txt)) + 14
end

local function truncateToWidth(font, text, maxW)
    local T = getTheme()
    if T and type(T.truncateToWidth) == "function" then return T.truncateToWidth(font, text, maxW) end
    return tostring(text or "")
end

local function wrapText(font, text, maxW, maxLines)
    local T = getTheme()
    if T and type(T.wrapText) == "function" then return T.wrapText(font, text, maxW, maxLines) end
    local s = tostring(text or "")
    return (#s > 0) and { s } or {}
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

local function safePulse()
    if type(getTimestampMs) == "function" then
        local ok, ms = pcall(getTimestampMs)
        if ok and type(ms) == "number" then
            return (math.floor(ms / 420) % 2) == 0
        end
    end
    return true
end

local function getPowerStateTag(power)
    if not power then return "OFFLINE" end
    if power.breakerTripped then return "TRIPPED" end
    return tostring(power.status or "OFFLINE")
end

local function sectorStatusColor(status, tripped, override)
    local T = getTheme()
    if T and type(T.statusColor) == "function" then return T.statusColor(status, tripped, override) end
    return 0.52, 0.58, 0.64
end

local function enclaveTierColor(tier)
    local T = getTheme()
    if T and type(T.tierColor) == "function" then return T.tierColor(tier) end
    return 0.64, 0.72, 0.78
end

local function postureIndicatorColor(posture)
    local T = getTheme()
    if T and type(T.postureColor) == "function" then return T.postureColor(posture) end
    return 0.36, 0.88, 0.74
end

local function loadMeterColor(ratio)
    local T = getTheme()
    if T and type(T.loadColor) == "function" then return T.loadColor(ratio) end
    return 0.24, 0.88, 0.52
end

local function threatBandColor(band)
    local T = getTheme()
    if T and type(T.threatColor) == "function" then return T.threatColor(band) end
    return 0.66, 0.86, 0.74
end

local BADGE_FALLBACK_DESC = {
    first_spark         = "Restore any sector power substation or water pump to Stage 3/3.",
    regional_lineman    = "Have 3 or more sectors powered online at the same time.",
    knox_restored       = "Power 6 or more sectors online simultaneously across Knox County.",
    trusted_envoy       = "Complete 3 supply or service requests for survivor enclaves.",
    storm_breaker       = "Survive and clear 2 horde migration waves.",
    quiet_streets       = "Clear a horde wave to earn a Dead-Zone Calm sector.",
    trade_corridor      = "Escort or complete 2 inter-enclave trade caravans.",
    long_watch          = "Keep the regional grid powered for 7 cumulative days (168h).",
    first_responder     = "Respond to and resolve an emergency 94.6 MHz distress call.",
    peacekeeper         = "Witness or resolve an enclave faction skirmish in the field.",
    raid_breaker        = "Repel a hostile raid launched against a sector or enclave.",
    knox_alliance       = "Unite allied enclaves and form the Knox Regional Alliance.",
    grid_tied_base      = "Deploy a Base Grid Junction Box linked to an online sector.",
    knox_bastion        = "Upgrade a Base Grid compound to Tier 4 (Knox Bastion).",
    logistics_commander = "Call in 3 aerial supply drops via a Supply Drop Beacon.",
    automated_bastion   = "Eliminate 5 hostiles using Base Grid Auto-Turrets.",
}

local function getEnclaveTacticsSummary(enc, playerId)
    local posture = nil
    local hasGrat = false
    local hasSusp = false
    local tactics = KL.AITactics
    if not tactics or not enc then
        return nil, false, false
    end
    if enc.id ~= nil and type(tactics.getSquadBoard) == "function" then
        local okB, board = pcall(tactics.getSquadBoard, enc.id)
        if okB and type(board) == "table" and type(board.posture) == "string" then
            local p = string.upper(board.posture)
            if p == "ALERT" or p == "ENGAGED" or p == "RETREATING" then
                posture = p
            end
        end
    end
    if type(tactics.getMemorySummary) == "function" then
        local okM, mem = pcall(tactics.getMemorySummary, enc, playerId)
        if okM and type(mem) == "table" then
            hasGrat = (tonumber(mem.gratitude) or 0) >= 0.25
            hasSusp = (tonumber(mem.suspicion) or 0) >= 0.25
        end
    end
    return posture, hasGrat, hasSusp
end

-------------------------------------------------------------------------------
-- Non-overlapping spatial layout engine for Regional Tactical Map
-------------------------------------------------------------------------------
local function boxesOverlap(ax, ay, aw, ah, bx, by, bw, bh, pad)
    local p = pad or 3
    return not (ax + aw + p <= bx or bx + bw + p <= ax or ay + ah + p <= by or by + bh + p <= ay)
end

local function hasCollision(placed, x, y, w, h, pad)
    for i = 1, #placed do
        local b = placed[i]
        if boxesOverlap(x, y, w, h, b.x, b.y, b.w, b.h, pad) then
            return true
        end
    end
    return false
end

local function nearestPointOnBox(ax, ay, bx, by, bw, bh)
    local nx = math.max(bx, math.min(ax, bx + bw))
    local ny = math.max(by, math.min(ay, by + bh))
    return nx, ny
end

local function placeStationLabel(placed, sx, sy, w, h, minX, minY, maxX, maxY)
    local halfW = math.floor(w * 0.5)
    local cands = {
        { x = sx + 10, y = sy - 10 },
        { x = sx - w - 10, y = sy - 10 },
        { x = sx - halfW, y = sy + 11 },
        { x = sx - halfW, y = sy - h - 11 },
        { x = sx + 10, y = sy + 8 },
        { x = sx - w - 10, y = sy + 8 },
        { x = sx + 10, y = sy - h - 6 },
        { x = sx - w - 10, y = sy - h - 6 },
        { x = sx + 18, y = sy - 10 },
        { x = sx - w - 18, y = sy - 10 },
        { x = sx + 18, y = sy + 12 },
        { x = sx - w - 18, y = sy + 12 },
        { x = sx + 18, y = sy - h - 10 },
        { x = sx - w - 18, y = sy - h - 10 },
        { x = sx - halfW, y = sy + 20 },
        { x = sx - halfW, y = sy - h - 20 },
    }
    for i = 1, #cands do
        local cx = math.max(minX, math.min(cands[i].x, maxX - w))
        local cy = math.max(minY, math.min(cands[i].y, maxY - h))
        if not hasCollision(placed, cx, cy, w, h, 3) then
            placed[#placed + 1] = { x = cx, y = cy, w = w, h = h }
            return cx, cy, false
        end
    end
    -- Fallback clamp outside immediate dot
    local fx = math.max(minX, math.min(sx + 10, maxX - w))
    local fy = math.max(minY, math.min(sy - 10, maxY - h))
    placed[#placed + 1] = { x = fx, y = fy, w = w, h = h }
    return fx, fy, true
end

local function placeSmartBadge(placed, ax, ay, tagW, tagH, minX, minY, maxX, maxY)
    local halfW = math.floor(tagW * 0.5)
    local halfH = math.floor(tagH * 0.5)
    local rings = {
        -- Ring 1: tight 8-way
        {
            { ax + 12, ay - halfH },
            { ax - tagW - 12, ay - halfH },
            { ax - halfW, ay - tagH - 12 },
            { ax - halfW, ay + 12 },
            { ax + 11, ay - tagH - 10 },
            { ax - tagW - 11, ay - tagH - 10 },
            { ax + 11, ay + 10 },
            { ax - tagW - 11, ay + 10 },
        },
        -- Ring 2: medium offset (clears nearby station labels)
        {
            { ax - halfW, ay - tagH - 26 },
            { ax - halfW, ay + 26 },
            { ax + 24, ay - tagH - 18 },
            { ax - tagW - 24, ay - tagH - 18 },
            { ax + 24, ay + 18 },
            { ax - tagW - 24, ay + 18 },
            { ax + 30, ay - halfH },
            { ax - tagW - 30, ay - halfH },
        },
        -- Ring 3: wider radial ring
        {
            { ax - halfW, ay - tagH - 42 },
            { ax - halfW, ay + 42 },
            { ax - tagW - 36, ay - tagH - 28 },
            { ax + 36, ay - tagH - 28 },
            { ax - tagW - 36, ay + 28 },
            { ax + 36, ay + 28 },
            { ax - tagW - 46, ay - halfH },
            { ax + 46, ay - halfH },
            { ax - halfW - 36, ay - tagH - 36 },
            { ax - halfW + 36, ay - tagH - 36 },
            { ax - halfW - 36, ay + 36 },
            { ax - halfW + 36, ay + 36 },
        },
        -- Ring 4: extended fallback ring
        {
            { ax - halfW, ay - tagH - 60 },
            { ax - halfW, ay + 60 },
            { ax - tagW - 58, ay - tagH - 40 },
            { ax + 58, ay - tagH - 40 },
            { ax - tagW - 58, ay + 40 },
            { ax + 58, ay + 40 },
            { ax - tagW - 68, ay - halfH },
            { ax + 68, ay - halfH },
            { ax - halfW - 54, ay - tagH - 52 },
            { ax - halfW + 54, ay - tagH - 52 },
            { ax - halfW - 54, ay + 52 },
            { ax - halfW + 54, ay + 52 },
        },
    }

    for rIdx = 1, #rings do
        local ring = rings[rIdx]
        for i = 1, #ring do
            local cx = math.floor(math.max(minX, math.min(ring[i][1], maxX - tagW)))
            local cy = math.floor(math.max(minY, math.min(ring[i][2], maxY - tagH)))
            if not hasCollision(placed, cx, cy, tagW, tagH, 3) then
                placed[#placed + 1] = { x = cx, y = cy, w = tagW, h = tagH }
                local nx, ny = nearestPointOnBox(ax, ay, cx, cy, tagW, tagH)
                local dist = math.sqrt((nx - ax) * (nx - ax) + (ny - ay) * (ny - ay))
                return cx, cy, (dist > 9)
            end
        end
    end
    return nil, nil, false
end

local function worldToCanvas(wx, wy, plotX, plotY, plotW, plotH)
    local x = tonumber(wx) or MAP_MIN_X
    local y = tonumber(wy) or MAP_MIN_Y
    local nx = KL.Util.clamp((x - MAP_MIN_X) / (MAP_MAX_X - MAP_MIN_X), 0, 1)
    local ny = KL.Util.clamp((y - MAP_MIN_Y) / (MAP_MAX_Y - MAP_MIN_Y), 0, 1)
    return math.floor(plotX + nx * plotW), math.floor(plotY + ny * plotH)
end

local function drawLineRects(panel, x1, y1, x2, y2, size, a, r, g, b, dashed)
    if type(panel.drawRect) ~= "function" then
        return
    end
    local dx = x2 - x1
    local dy = y2 - y1
    local dist = math.max(math.abs(dx), math.abs(dy))
    local stepDiv = (size <= 1) and 1.5 or 2
    local steps = math.min(200, math.max(1, math.floor(dist / stepDiv)))
    local half = math.floor(size / 2)
    for i = 0, steps do
        if (not dashed) or ((math.floor(i / 3) % 2) == 0) then
            local t = i / steps
            local px = math.floor(x1 + dx * t) - half
            local py = math.floor(y1 + dy * t) - half
            panel:drawRect(px, py, size, size, a, r, g, b)
        end
    end
end

local function getSectorAnchor(sec)
    if not sec then
        return nil, nil
    end
    if sec.power and sec.power.x and sec.power.y then
        return sec.power.x, sec.power.y
    end
    if sec.bounds then
        return (sec.bounds.x1 + sec.bounds.x2) * 0.5, (sec.bounds.y1 + sec.bounds.y2) * 0.5
    end
    return nil, nil
end

local function getActiveEventSafe()
    if KL.Infrastructure and type(KL.Infrastructure.getActiveRegionalEvent) == "function" then
        local ok, ev = pcall(KL.Infrastructure.getActiveRegionalEvent)
        if ok and type(ev) == "table" then
            return ev
        end
    end
    return nil
end

local function getActiveRaidsSafe()
    if KL.Raids and type(KL.Raids.getActiveRaids) == "function" then
        local ok, raids = pcall(KL.Raids.getActiveRaids)
        if ok and type(raids) == "table" then
            return raids
        end
    end
    return {}
end

local function drawCompassBadge(panel, cx, cy, cw, ch, font)
    local C = palette()
    panel:drawRect(cx, cy, cw, ch, 0.92, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
    if type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(cx, cy, cw, ch, 0.88, C.borderBright.r, C.borderBright.g, C.borderBright.b)
    end
    local mid = cx + math.floor(cw * 0.5)
    -- Crisp upward north chevron
    panel:drawRect(mid, cy + 3, 1, 2, 0.98, C.accent.r, C.accent.g, C.accent.b)
    panel:drawRect(mid - 1, cy + 5, 3, 1, 0.96, C.accent.r, C.accent.g, C.accent.b)
    panel:drawRect(mid - 2, cy + 6, 5, 1, 0.92, C.accent.r, C.accent.g, C.accent.b)
    panel:drawRect(mid - 3, cy + 7, 7, 1, 0.72, C.accent.r, C.accent.g, C.accent.b)
    local nw = measureTextX(font, "N")
    panel:drawText("N", cx + math.floor((cw - nw) * 0.5), cy + 10, C.text.r, C.text.g, C.text.b, 0.98, font)
end

local function drawMapBadgePill(panel, text, x, y, w, h, r, g, b, font)
    panel:drawRect(x, y, w, h, 0.92, 0.035, 0.050, 0.068)
    panel:drawRect(x, y, 2, h, 0.96, r, g, b)
    if type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(x, y, w, h, 0.92, r, g, b)
    end
    local tw = measureTextX(font, text)
    local tx = x + 3 + math.floor((w - 4 - tw) * 0.5)
    panel:drawText(text, tx, y + 1, r, g, b, 0.98, font)
end

-------------------------------------------------------------------------------
-- Tab 3: Regional Tactical Map (overlap-free multi-pass renderer)
-------------------------------------------------------------------------------
local function drawMapGridAndFrame(panel, mapCtx, font)
    local C = palette()
    local mx = 14
    local my = 56
    local mw = panel.width - 28
    local mh = panel.height - 102
    local headerH = 26
    local legendH = 44

    -- Outer tactical map card
    panel:drawRect(mx, my, mw, mh, 0.96, 0.045, 0.064, 0.084)
    if type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(mx, my, mw, mh, 0.92, C.border.r, C.border.g, C.border.b)
    end
    -- Header bar
    panel:drawRect(mx + 1, my + 1, mw - 2, headerH, 0.96, C.surface.r, C.surface.g, C.surface.b)
    panel:drawRect(mx + 1, my + headerH, mw - 2, 1, 0.72, C.border.r, C.border.g, C.border.b)
    panel:drawRect(mx, my, 3, headerH + 1, 0.96, C.accent.r, C.accent.g, C.accent.b)

    -- Inner tactical viewport frame
    local innerX = mx + 6
    local innerY = my + headerH + 5
    local innerW = mw - 12
    local innerH = mh - headerH - legendH - 10
    panel:drawRect(innerX, innerY, innerW, innerH, 0.96, 0.036, 0.052, 0.070)
    if type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(innerX, innerY, innerW, innerH, 0.78, 0.17, 0.27, 0.34)
    end

    -- Subtle tactical gridlines + faint intersection ticks
    local gridCols = 6
    local gridRows = 5
    for i = 1, gridCols - 1 do
        local gx = math.floor(innerX + (innerW * i) / gridCols)
        panel:drawRect(gx, innerY + 1, 1, innerH - 2, 0.30, 0.16, 0.25, 0.31)
    end
    for j = 1, gridRows - 1 do
        local gy = math.floor(innerY + (innerH * j) / gridRows)
        panel:drawRect(innerX + 1, gy, innerW - 2, 1, 0.30, 0.16, 0.25, 0.31)
    end
    for i = 1, gridCols - 1 do
        local gx = math.floor(innerX + (innerW * i) / gridCols)
        for j = 1, gridRows - 1 do
            local gy = math.floor(innerY + (innerH * j) / gridRows)
            panel:drawRect(gx - 2, gy, 5, 1, 0.42, 0.24, 0.38, 0.46)
            panel:drawRect(gx, gy - 2, 1, 5, 0.42, 0.24, 0.38, 0.46)
        end
    end

    local sectors = KL.Infrastructure and KL.Infrastructure.getSectors() or {}
    local secIds = KL.Util.sortedKeys(sectors)
    local onlineCount = 0
    for i = 1, #secIds do
        local sec = sectors[secIds[i]]
        local tag = sec and getPowerStateTag(sec.power) or "OFFLINE"
        if tag == "ONLINE" or tag == "OVERRIDE" then
            onlineCount = onlineCount + 1
        end
    end

    -- Top map header content (right-to-left pills via drawPillRight)
    local fSmH = fontHeight(font)
    local pillH = math.max(16, fSmH + 2)
    local hdrPillY = my + math.max(3, math.floor((headerH - pillH) * 0.5))
    local hdrTxtY = my + math.max(3, math.floor((headerH - fSmH) * 0.5))
    local onlineLabel = string.format("%d/%d ONLINE", onlineCount, #secIds)
    local oCol = (onlineCount > 0) and C.ok or C.textMuted
    local rightCur = drawPillRight(panel, onlineLabel, mx + mw - 8, hdrPillY, oCol.r, oCol.g, oCol.b, font, pillH)

    local activeEv = getActiveEventSafe()
    if activeEv then
        local evName = tostring(activeEv.label or activeEv.name or activeEv.kind or "EVENT")
        local evAvail = math.max(0, rightCur - (mx + 220))
        if evAvail > 60 then
            rightCur = drawPillRight(panel, truncateToWidth(font, "EVENT: " .. evName, evAvail - 16), rightCur, hdrPillY, C.warn.r, C.warn.g, C.warn.b, font, pillH)
        end
    end

    local titleTxt = truncateToWidth(font, "KNOX COUNTRY TACTICAL GRID", math.max(80, rightCur - (mx + 11) - 6))
    panel:drawText(titleTxt, mx + 11, hdrTxtY, C.accent.r, C.accent.g, C.accent.b, 0.98, font)

    -- Compass badge in top-right of inner plot (reserved FIRST!)
    local compW, compH = 26, 26
    local compX = innerX + innerW - compW - 6
    local compY = innerY + 6
    drawCompassBadge(panel, compX, compY, compW, compH, font)

    mapCtx.mx = mx
    mapCtx.my = my
    mapCtx.mw = mw
    mapCtx.mh = mh
    mapCtx.legendH = legendH
    mapCtx.innerX = innerX
    mapCtx.innerY = innerY
    mapCtx.innerW = innerW
    mapCtx.innerH = innerH
    mapCtx.plotX = innerX + 26
    mapCtx.plotY = innerY + 20
    mapCtx.plotW = math.max(160, innerW - 86)
    mapCtx.plotH = math.max(120, innerH - 40)
    mapCtx.clampMinX = innerX + 4
    mapCtx.clampMinY = innerY + 4
    mapCtx.clampMaxX = innerX + innerW - 4
    mapCtx.clampMaxY = innerY + innerH - 4
    mapCtx.sectors = sectors
    mapCtx.secIds = secIds
    mapCtx.pulseOn = safePulse()
    mapCtx.placed = {
        { x = compX - 4, y = compY - 4, w = compW + 8, h = compH + 8 },
    }
end

local function drawMapGridLinks(panel, mapCtx)
    local sectors = mapCtx.sectors
    local secIds = mapCtx.secIds
    local plotX, plotY, plotW, plotH = mapCtx.plotX, mapCtx.plotY, mapCtx.plotW, mapCtx.plotH
    local adj = (KL.Infrastructure and KL.Infrastructure.SECTOR_ADJACENCY) or {}
    local seenEdge = {}

    for i = 1, #secIds do
        local sid = secIds[i]
        local secA = sectors[sid]
        local ax, ay = getSectorAnchor(secA)
        local neighbors = adj[sid] or {}
        if ax and ay then
            local statusA = getPowerStateTag(secA.power)
            local cx1, cy1 = worldToCanvas(ax, ay, plotX, plotY, plotW, plotH)
            for j = 1, #neighbors do
                local nid = neighbors[j]
                local edgeKey = (sid < nid) and (sid .. "|" .. nid) or (nid .. "|" .. sid)
                if not seenEdge[edgeKey] and sectors[nid] then
                    seenEdge[edgeKey] = true
                    local bx, by = getSectorAnchor(sectors[nid])
                    if bx and by then
                        local statusB = getPowerStateTag(sectors[nid].power)
                        local cx2, cy2 = worldToCanvas(bx, by, plotX, plotY, plotW, plotH)
                        local bothPowered = (statusA == "ONLINE" or statusA == "OVERRIDE")
                            and (statusB == "ONLINE" or statusB == "OVERRIDE")
                        local anyDegraded = (statusA == "DEGRADED" or statusB == "DEGRADED"
                            or statusA == "OVERRIDE" or statusB == "OVERRIDE")
                        local anyTripped = (statusA == "TRIPPED" or statusB == "TRIPPED")
                        if bothPowered then
                            drawLineRects(panel, cx1, cy1, cx2, cy2, 4, 0.20, 0.24, 0.92, 0.56, false)
                            drawLineRects(panel, cx1, cy1, cx2, cy2, 2, 0.88, 0.24, 0.90, 0.54, false)
                        elseif anyTripped then
                            drawLineRects(panel, cx1, cy1, cx2, cy2, 2, 0.62, 0.98, 0.40, 0.22, true)
                        elseif anyDegraded then
                            drawLineRects(panel, cx1, cy1, cx2, cy2, 4, 0.16, 0.96, 0.76, 0.26, false)
                            drawLineRects(panel, cx1, cy1, cx2, cy2, 2, 0.78, 0.96, 0.76, 0.26, false)
                        else
                            drawLineRects(panel, cx1, cy1, cx2, cy2, 1, 0.56, 0.26, 0.36, 0.44, false)
                        end
                    end
                end
            end
        end
    end

    -- Active caravan route lines (dashed cyan)
    local caravans = (KL.Radio and type(KL.Radio.getActiveCaravans) == "function")
        and KL.Radio.getActiveCaravans() or {}
    mapCtx.caravans = caravans
    for i = 1, #caravans do
        local c = caravans[i]
        if c and c.startX and c.startY and c.endX and c.endY then
            local sx, sy = worldToCanvas(c.startX, c.startY, plotX, plotY, plotW, plotH)
            local ex, ey = worldToCanvas(c.endX, c.endY, plotX, plotY, plotW, plotH)
            drawLineRects(panel, sx, sy, ex, ey, 1, 0.52, 0.30, 0.88, 1.0, true)
        end
    end
end

local function drawMapStations(panel, mapCtx, font)
    local sectors = mapCtx.sectors
    local secIds = mapCtx.secIds
    local placed = mapCtx.placed
    local plotX, plotY, plotW, plotH = mapCtx.plotX, mapCtx.plotY, mapCtx.plotW, mapCtx.plotH
    local stationRenderList = {}

    for i = 1, #secIds do
        local sid = secIds[i]
        local sec = sectors[sid]
        local ax, ay = getSectorAnchor(sec)
        if ax and ay then
            local sx, sy = worldToCanvas(ax, ay, plotX, plotY, plotW, plotH)
            local st = getPowerStateTag(sec.power)
            local sr, sg, sb = sectorStatusColor(st, sec.power and sec.power.breakerTripped,
                sec.power and (tonumber(sec.power.fuelOverrideHours) or 0) > 0)
            local label = SHORT_SECTOR_NAMES[sid] or tostring(sec.name or sid)
            placed[#placed + 1] = { x = sx - 10, y = sy - 10, w = 20, h = 20 }
            stationRenderList[#stationRenderList + 1] = {
                sx = sx, sy = sy, st = st, sr = sr, sg = sg, sb = sb, label = label,
            }
        end
    end

    -- Reserve & place ALL station labels BEFORE any SOS/RAID/Enclave badges
    local fSmH = fontHeight(font)
    local lineStep = math.max(12, fSmH - 1)
    for i = 1, #stationRenderList do
        local stItem = stationRenderList[i]
        local secW = math.max(measureTextX(font, stItem.label), measureTextX(font, stItem.st)) + 4
        local secH = lineStep + fSmH + 2
        local lx, ly = placeStationLabel(placed, stItem.sx, stItem.sy, secW, secH,
            mapCtx.clampMinX, mapCtx.clampMinY, mapCtx.clampMaxX, mapCtx.clampMaxY)
        stItem.lx = lx
        stItem.ly = ly
        stItem.lw = secW
        stItem.lh = secH
        stItem.lineStep = lineStep
    end

    -- Draw concentric station nodes + pulse ring for online/alerted stations
    local pulseOn = mapCtx.pulseOn
    for i = 1, #stationRenderList do
        local s = stationRenderList[i]
        if s.st == "ONLINE" or s.st == "OVERRIDE" or s.st == "TRIPPED" or s.st == "DEGRADED" then
            local ringSize = pulseOn and 18 or 14
            local ringHalf = math.floor(ringSize * 0.5)
            local ringAlpha = pulseOn and 0.72 or 0.42
            if type(panel.drawRectBorder) == "function" then
                panel:drawRectBorder(s.sx - ringHalf, s.sy - ringHalf, ringSize, ringSize, ringAlpha, s.sr, s.sg, s.sb)
            end
        end
        panel:drawRect(s.sx - 6, s.sy - 6, 12, 12, 0.24, s.sr, s.sg, s.sb)
        panel:drawRect(s.sx - 5, s.sy - 5, 10, 10, 0.96, 0.04, 0.06, 0.08)
        panel:drawRect(s.sx - 4, s.sy - 4, 8, 8, 0.96, s.sr, s.sg, s.sb)
        panel:drawRect(s.sx - 1, s.sy - 1, 2, 2, 0.85, 0.96, 0.99, 1.0)
    end

    mapCtx.stationRenderList = stationRenderList
end

local function collectMapDynamicMarkers(mapCtx)
    local placed = mapCtx.placed
    local plotX, plotY, plotW, plotH = mapCtx.plotX, mapCtx.plotY, mapCtx.plotW, mapCtx.plotH
    local player = getLocalPlayer()
    local playerId = KL.Util.getPlayerId(player)

    local enclaves = (KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function")
        and KL.NPCBrain.getEnclaves() or {}
    local encIds = KL.Util.sortedKeys(enclaves)
    local encRenderList = {}
    for idx = 1, #encIds do
        local enc = enclaves[encIds[idx]]
        if enc and enc.x and enc.y then
            local ex, ey = worldToCanvas(enc.x, enc.y, plotX, plotY, plotW, plotH)
            local tier = "NEUTRAL"
            if KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function" then
                local okT, t = pcall(KL.NPCBrain.getRelationTier, enc, playerId)
                if okT and t then
                    tier = t
                end
            end
            local er, eg, eb = enclaveTierColor(tier)
            local posture, hasGrat, hasSusp = getEnclaveTacticsSummary(enc, playerId)
            placed[#placed + 1] = { x = ex - 6, y = ey - 6, w = 12, h = 12 }
            encRenderList[#encRenderList + 1] = {
                ex = ex, ey = ey, er = er, eg = eg, eb = eb,
                posture = posture, hasGrat = hasGrat, hasSusp = hasSusp,
            }
        end
    end

    local calls = (KL.Radio and type(KL.Radio.getActiveDistressCalls) == "function")
        and KL.Radio.getActiveDistressCalls() or {}
    local sosList = {}
    for i = 1, #calls do
        local c = calls[i]
        if c and c.x and c.y then
            local dx, dy = worldToCanvas(c.x, c.y, plotX, plotY, plotW, plotH)
            placed[#placed + 1] = { x = dx - 7, y = dy - 7, w = 14, h = 14 }
            sosList[#sosList + 1] = { dx = dx, dy = dy }
        end
    end

    local raids = getActiveRaidsSafe()
    local raidList = {}
    for i = 1, #raids do
        local rd = raids[i]
        if rd and rd.x and rd.y then
            local rx, ry = worldToCanvas(rd.x, rd.y, plotX, plotY, plotW, plotH)
            placed[#placed + 1] = { x = rx - 8, y = ry - 8, w = 16, h = 16 }
            raidList[#raidList + 1] = { rx = rx, ry = ry }
        end
    end

    local ux, uy = nil, nil
    if player and type(player.getX) == "function" and type(player.getY) == "function" then
        local okX, px = pcall(function() return player:getX() end)
        local okY, py = pcall(function() return player:getY() end)
        if okX and okY and type(px) == "number" and type(py) == "number" then
            ux, uy = worldToCanvas(px, py, plotX, plotY, plotW, plotH)
            placed[#placed + 1] = { x = ux - 7, y = uy - 7, w = 14, h = 14 }
        end
    end

    mapCtx.encRenderList = encRenderList
    mapCtx.sosList = sosList
    mapCtx.raidList = raidList
    mapCtx.ux = ux
    mapCtx.uy = uy
end

local function drawMapBadgesAndLabels(panel, mapCtx, font)
    local C = palette()
    local placed = mapCtx.placed
    local pulseOn = mapCtx.pulseOn
    local minX, minY = mapCtx.clampMinX, mapCtx.clampMinY
    local maxX, maxY = mapCtx.clampMaxX, mapCtx.clampMaxY
    local pendingPills = {}

    local function queueBadge(txt, ax, ay, r, g, b)
        local bw = math.floor(measureTextX(font, txt) + 12)
        local bh = 15
        local bx, by, leader = placeSmartBadge(placed, ax, ay, bw, bh, minX, minY, maxX, maxY)
        if bx and by then
            pendingPills[#pendingPills + 1] = {
                text = txt, x = bx, y = by, w = bw, h = bh,
                ax = ax, ay = ay, leader = leader,
                r = r, g = g, b = b,
            }
        end
    end

    -- Priority order: RAID -> SOS -> Enclave Posture/Memory
    for i = 1, #mapCtx.raidList do
        local rd = mapCtx.raidList[i]
        queueBadge("RAID", rd.rx, rd.ry, 1.00, 0.34, 0.28)
    end
    for i = 1, #mapCtx.sosList do
        local s = mapCtx.sosList[i]
        queueBadge("SOS", s.dx, s.dy, 1.00, pulseOn and 0.86 or 0.56, pulseOn and 0.24 or 0.20)
    end
    for i = 1, #mapCtx.encRenderList do
        local e = mapCtx.encRenderList[i]
        local tagParts = {}
        if e.posture then tagParts[#tagParts + 1] = e.posture end
        if e.hasGrat then tagParts[#tagParts + 1] = "GRAT" end
        if e.hasSusp then tagParts[#tagParts + 1] = "SUSP" end
        if #tagParts > 0 then
            local tr, tg, tb = 0.88, 0.94, 0.92
            if e.posture then
                tr, tg, tb = postureIndicatorColor(e.posture)
            elseif e.hasSusp and not e.hasGrat then
                tr, tg, tb = 1.00, 0.52, 0.32
            elseif e.hasGrat then
                tr, tg, tb = 0.36, 0.96, 0.74
            end
            queueBadge(table.concat(tagParts, " "), e.ex, e.ey, tr, tg, tb)
        end
    end

    -- Draw crisp thin leader lines BEFORE text labels & pills
    for i = 1, #pendingPills do
        local bp = pendingPills[i]
        if bp.leader then
            local nx, ny = nearestPointOnBox(bp.ax, bp.ay, bp.x, bp.y, bp.w, bp.h)
            drawLineRects(panel, bp.ax, bp.ay, nx, ny, 1, 0.68, bp.r, bp.g, bp.b, false)
            panel:drawRect(nx - 1, ny - 1, 3, 3, 0.85, bp.r, bp.g, bp.b)
        end
    end

    -- Draw station labels cleanly (with subtle dark backing for contrast over gridlines)
    local stations = mapCtx.stationRenderList or {}
    for i = 1, #stations do
        local s = stations[i]
        panel:drawRect(s.lx - 2, s.ly - 1, s.lw + 2, s.lh + 1, 0.68, 0.036, 0.052, 0.070)
        panel:drawText(s.label, s.lx, s.ly, C.text.r, C.text.g, C.text.b, 0.98, font)
        panel:drawText(s.st, s.lx, s.ly + (s.lineStep or 13), s.sr, s.sg, s.sb, 0.96, font)
    end

    -- Draw non-overlapping badge pills cleanly on top
    for i = 1, #pendingPills do
        local bp = pendingPills[i]
        drawMapBadgePill(panel, bp.text, bp.x, bp.y, bp.w, bp.h, bp.r, bp.g, bp.b, font)
    end
end

local function drawMapDynamicOverlays(panel, mapCtx, font)
    collectMapDynamicMarkers(mapCtx)
    local pulseOn = mapCtx.pulseOn
    local hasBorder = (type(panel.drawRectBorder) == "function")

    -- Draw enclave dots + corner memory pips
    for i = 1, #mapCtx.encRenderList do
        local e = mapCtx.encRenderList[i]
        if e.posture and hasBorder then
            local pr, pg, pb = postureIndicatorColor(e.posture)
            panel:drawRectBorder(e.ex - 5, e.ey - 5, 10, 10, (e.posture == "ALERT" or pulseOn) and 0.96 or 0.56, pr, pg, pb)
        end
        panel:drawRect(e.ex - 3, e.ey - 3, 6, 6, 0.96, e.er, e.eg, e.eb)
        if hasBorder then
            panel:drawRectBorder(e.ex - 3, e.ey - 3, 6, 6, 0.92, 0.03, 0.04, 0.06)
        end
        if e.hasGrat then
            panel:drawRect(e.ex + 3, e.ey - 5, 3, 3, 0.98, 0.32, 0.96, 0.76)
        end
        if e.hasSusp then
            panel:drawRect(e.ex + 3, e.ey + 2, 3, 3, 0.98, 1.0, 0.44, 0.24)
        end
    end

    -- Draw caravan pips
    local caravans = mapCtx.caravans or {}
    for i = 1, #caravans do
        local c = caravans[i]
        if c and c.x and c.y then
            local cx, cy = worldToCanvas(c.x, c.y, mapCtx.plotX, mapCtx.plotY, mapCtx.plotW, mapCtx.plotH)
            panel:drawRect(cx - 4, cy - 4, 8, 8, 0.26, 0.28, 0.94, 1.0)
            panel:drawRect(cx - 3, cy - 3, 6, 6, 0.98, 0.28, 0.94, 1.0)
            if hasBorder then
                panel:drawRectBorder(cx - 4, cy - 4, 8, 8, 0.92, 0.05, 0.14, 0.18)
            end
        end
    end

    -- Draw SOS & RAID marker rings at exact world coords
    for i = 1, #mapCtx.sosList do
        local s = mapCtx.sosList[i]
        local dg, db = pulseOn and 0.86 or 0.50, pulseOn and 0.24 or 0.18
        if hasBorder then
            panel:drawRectBorder(s.dx - 6, s.dy - 6, 12, 12, pulseOn and 0.98 or 0.70, 1.00, dg, db)
        end
        panel:drawRect(s.dx - 2, s.dy - 2, 4, 4, 0.98, 1.00, dg, db)
    end

    for i = 1, #mapCtx.raidList do
        local rd = mapCtx.raidList[i]
        panel:drawRect(rd.rx - 4, rd.ry - 4, 8, 8, 0.96, 0.98, 0.24, 0.24)
        if hasBorder then
            panel:drawRectBorder(rd.rx - 7, rd.ry - 7, 14, 14, pulseOn and 0.98 or 0.62, 1.0, 0.34, 0.28)
        end
    end

    -- Draw player crosshair on top of markers
    if mapCtx.ux and mapCtx.uy then
        local ux, uy = mapCtx.ux, mapCtx.uy
        panel:drawRect(ux - 7, uy, 5, 1, 0.98, 1.0, 1.0, 1.0)
        panel:drawRect(ux + 3, uy, 5, 1, 0.98, 1.0, 1.0, 1.0)
        panel:drawRect(ux, uy - 7, 1, 5, 0.98, 1.0, 1.0, 1.0)
        panel:drawRect(ux, uy + 3, 1, 5, 0.98, 1.0, 1.0, 1.0)
        panel:drawRect(ux - 1, uy - 1, 3, 3, 0.96, 0.38, 0.92, 1.0)
    end

    drawMapBadgesAndLabels(panel, mapCtx, font)
end

local function drawMapLegend(panel, mapCtx, font)
    local C = palette()
    local mx, mw = mapCtx.mx, mapCtx.mw
    local legendH = mapCtx.legendH
    local ly = mapCtx.my + mapCtx.mh - legendH

    panel:drawRect(mx + 1, ly, mw - 2, legendH - 1, 0.96, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
    panel:drawRect(mx + 1, ly, mw - 2, 1, 0.78, C.border.r, C.border.g, C.border.b)

    local rows = {
        {
            yOff = 8,
            items = {
                { label = "ONLINE",  r = 0.24, g = 0.88, b = 0.54 },
                { label = "DEG/OVR", r = 0.96, g = 0.76, b = 0.26 },
                { label = "TRIPPED", r = 1.00, g = 0.38, b = 0.22 },
                { label = "OFFLINE", r = 0.52, g = 0.58, b = 0.64 },
                { label = "ENCLAVE", r = 0.50, g = 0.88, b = 0.44 },
            },
        },
        {
            yOff = 26,
            items = {
                { label = "CARAVAN",   r = 0.28, g = 0.94, b = 1.00 },
                { label = "SOS",       r = 1.00, g = 0.86, b = 0.24 },
                { label = "RAID",      r = 0.98, g = 0.30, b = 0.28 },
                { label = "YOU",       r = 0.95, g = 0.98, b = 1.00 },
                { label = "ALT/ENG",   r = 1.00, g = 0.46, b = 0.24 },
                { label = "GRAT/SUSP", r = 0.36, g = 0.96, b = 0.74 },
            },
        },
    }
    local padX = 14
    local hasBorder = (type(panel.drawRectBorder) == "function")
    for rIdx = 1, #rows do
        local row = rows[rIdx]
        local items = row.items
        local step = math.floor((mw - padX * 2) / #items)
        for i = 1, #items do
            local it = items[i]
            local sx = mx + padX + (i - 1) * step
            panel:drawRect(sx, ly + row.yOff, 8, 8, 0.98, it.r, it.g, it.b)
            if hasBorder then
                panel:drawRectBorder(sx, ly + row.yOff, 8, 8, 0.85, 0.04, 0.06, 0.08)
            end
            panel:drawText(it.label, sx + 12, ly + row.yOff - 3, C.textMuted.r, C.textMuted.g, C.textMuted.b, 0.96, font)
        end
    end
end

local function renderTacticalMap(panel, font)
    if type(panel.drawRect) ~= "function" then
        return
    end
    local mapCtx = {}
    drawMapGridAndFrame(panel, mapCtx, font)
    drawMapGridLinks(panel, mapCtx)
    drawMapStations(panel, mapCtx, font)
    drawMapDynamicOverlays(panel, mapCtx, font)
    drawMapLegend(panel, mapCtx, font)
end

-------------------------------------------------------------------------------
-- Tab 1: Operations (Hero Objective + 2-col KPI Cards + Bridge + 4 Stage Cards)
-------------------------------------------------------------------------------
local function readExtractionBridgeStatus()
    local eb = KL.ExtractionBridge
    if type(eb) ~= "table" or type(eb.getStatus) ~= "function" then
        return nil
    end
    local ok, st = pcall(eb.getStatus)
    if not ok or type(st) ~= "table" then
        return nil
    end
    if st.active ~= true and st.available ~= true then
        return nil
    end
    return st
end

local function renderExtractionBridgeStrip(panel, mx, y, w, h, eb, font)
    local C = palette()
    local isActive = (eb.active == true)
    local powerBoost = (eb.powerBoost == true)
    local rawMode = string.upper(tostring(eb.mode or ""))
    if rawMode ~= "EXTERNAL" and rawMode ~= "SIMULATED" then
        rawMode = (eb.simulated == true) and "SIMULATED" or "EXTERNAL"
    end
    local readiness = math.floor(KL.Util.clamp(tonumber(eb.readinessPct) or 0, 0, 100) + 0.5)
    local allies = math.max(0, math.floor(tonumber(eb.alliedSupportCount) or 0))
    local heatSpikes = math.max(0, math.floor(tonumber(eb.heatSpikesSent) or 0))
    local secName = eb.sectorName
    if type(secName) ~= "string" or secName == "" then
        secName = (eb.sectorId and SHORT_SECTOR_NAMES[eb.sectorId]) or tostring(eb.sectorId or "Knox")
    end

    local accent = C.info
    if isActive then
        accent = powerBoost and C.ok or C.warn
    end
    drawCard(panel, mx, y, w, h, accent)

    local pillY = y + math.max(4, math.floor((h - 16) * 0.5))
    local textY = y + math.max(5, math.floor((h - 14) * 0.5))
    local curX = mx + 10
    local rightLim = mx + w - 10

    local modeTag = "EXTRACT: " .. rawMode
    local mCol = (rawMode == "EXTERNAL") and C.accent or C.info
    curX = curX + drawPill(panel, modeTag, curX, pillY, mCol.r, mCol.g, mCol.b, font, 16)

    local stateTxt = isActive and "ACTIVE" or "STANDBY"
    local sCol = isActive and C.ok or C.textMuted
    curX = curX + drawPill(panel, stateTxt, curX, pillY, sCol.r, sCol.g, sCol.b, font, 16)

    local boostTxt = powerBoost and "PWR BOOST" or "NO BOOST"
    local bCol = powerBoost and C.ok or (isActive and C.warn or C.textDim)
    curX = curX + drawPill(panel, boostTxt, curX, pillY, bCol.r, bCol.g, bCol.b, font, 16)

    local statsTxt = string.format("%s | Ready %d%% | Allies %d | Heat %d",
        tostring(secName), readiness, allies, heatSpikes)
    local availW = math.max(60, rightLim - curX - 2)
    panel:drawText(truncateToWidth(font, statsTxt, availW), curX + 2, textY,
        C.text.r, C.text.g, C.text.b, 0.96, font)
end

local function renderOperationsTab(panel, font, fontMed)
    local C = palette()
    local player = getLocalPlayer()
    local status = (KL.Operations and type(KL.Operations.getStatus) == "function")
        and KL.Operations.getStatus(player) or nil
    local sum = (KL.Milestones and type(KL.Milestones.getSummary) == "function")
        and KL.Milestones.getSummary(KL.Util.getPlayerId(player)) or nil

    local mx = 14
    local w = panel.width - 28
    local bottomLimit = panel.height - 46

    if not status then
        drawCard(panel, mx, 58, w, 64, C.danger, "OPERATIONS BRIEFING", fontMed)
        panel:drawText("Operations data unavailable.", mx + 12, 92, C.danger.r, C.danger.g, C.danger.b, 1.0, font)
        return
    end

    local ebStatus = readExtractionBridgeStatus()
    local fSmH = fontHeight(font)
    local fMedH = fontHeight(fontMed or font)
    local pillH = math.max(16, fSmH + 2)
    local usableH = bottomLimit - 56
    local compact = (usableH < 500) or (ebStatus ~= nil and usableH < 525)

    -- 1. Hero Next Objective Card (font-aware vertical spacing)
    local oy = 56
    local heroRow1H = math.max(fMedH, pillH)
    local oh = math.max(compact and 50 or 54, 6 + heroRow1H + 5 + fSmH + 7)
    local heroAccent = status.allianceFormed and C.ok or C.warn
    drawCard(panel, mx, oy, w, oh, heroAccent)

    local badgeTxt = status.allianceFormed and "ALLIANCE FORMED" or string.format("STAGE %d / 4", tonumber(status.stage) or 1)
    local bx = mx + 11
    bx = bx + drawPill(panel, badgeTxt, bx, oy + 6, heroAccent.r, heroAccent.g, heroAccent.b, font, pillH)
    local secPillTxt = string.upper(tostring(status.currentSectorName or "OUTSKIRTS"))
    local secLeft = drawPillRight(panel, secPillTxt, mx + w - 10, oy + 6, C.accent.r, C.accent.g, C.accent.b, font, pillH)
    local objTitle = status.allianceFormed
        and "Knox Regional Alliance Complete"
        or ("Objective: " .. tostring(status.stageTitle or ""))
    local maxObjW = math.max(80, secLeft - bx - 4)
    panel:drawText(truncateToWidth(fontMed or font, objTitle, maxObjW), bx + 2, oy + 5, C.text.r, C.text.g, C.text.b, 1.0, fontMed or font)

    panel:drawText(truncateToWidth(font, tostring(status.nextStep or ""), w - 24), mx + 11, oy + 6 + heroRow1H + 4, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)

    -- 2. Two-Column KPI Cards with progress bars (font-aware row/bar Y offsets)
    local ky = oy + oh + (compact and 6 or 7)
    local barH = compact and 9 or 10
    local bar1Y = ky + 5 + fSmH + 3
    local row2Y = bar1Y + barH + (compact and 6 or 7)
    local bar2Y = row2Y + fSmH + 3
    local kh = (bar2Y - ky) + barH + 7
    local colGap = 10
    local colW = math.floor((w - colGap) / 2)

    local onlineSec = tonumber(status.onlineSectors) or (sum and tonumber(sum.onlineSectors)) or 0
    local totalSec = math.max(1, tonumber(status.totalSectors) or (sum and tonumber(sum.totalSectors)) or 8)
    local uptimeDays = (sum and tonumber(sum.uptimeDays)) or 0
    local alliedEnc = tonumber(status.alliedEnclaves) or (sum and tonumber(sum.alliedEnclaves)) or 0
    local allianceTargetEnc = (KL.Raids and tonumber(KL.Raids.ALLIANCE_ENCLAVES)) or 3
    local comp = type(status.compound) == "table" and status.compound or {}
    local compTier = math.floor(tonumber(comp.tier) or 0)
    local compScore = tonumber(comp.score) or 0

    -- Left KPI Card: Regional Grid & Uptime
    local leftAccent = (onlineSec > 0) and C.ok or C.accent
    drawCard(panel, mx, ky, colW, kh, leftAccent)
    panel:drawText("REGIONAL POWER & UPTIME", mx + 11, ky + 5, C.accent.r, C.accent.g, C.accent.b, 1.0, font)
    local pwrVal = string.format("%d / %d ONLINE", onlineSec, totalSec)
    panel:drawText(pwrVal, mx + colW - measureTextX(font, pwrVal) - 10, ky + 5,
        onlineSec > 0 and C.ok.r or C.textMuted.r,
        onlineSec > 0 and C.ok.g or C.textMuted.g,
        onlineSec > 0 and C.ok.b or C.textMuted.b, 1.0, font)
    drawBar(panel, mx + 11, bar1Y, colW - 22, barH, onlineSec / totalSec, C.ok.r, C.ok.g, C.ok.b, true)

    panel:drawText("Grid Uptime (7d goal)", mx + 11, row2Y, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    local upVal = string.format("%.2f days", uptimeDays)
    panel:drawText(upVal, mx + colW - measureTextX(font, upVal) - 10, row2Y, C.info.r, C.info.g, C.info.b, 1.0, font)
    drawBar(panel, mx + 11, bar2Y, colW - 22, barH, math.min(1, uptimeDays / 7.0), C.info.r, C.info.g, C.info.b, true)

    -- Right KPI Card: Compound & Enclave Alliance
    local rx = mx + colW + colGap
    local rightAccent = status.allianceFormed and C.ok or (compTier >= 2 and C.info or C.warn)
    drawCard(panel, rx, ky, colW, kh, rightAccent)
    panel:drawText("BASTION & ALLIANCE", rx + 11, ky + 5, C.accent.r, C.accent.g, C.accent.b, 1.0, font)
    local tierLbl = string.format("Tier %s (%.0f%%)", TIER_ROMAN[compTier] or "0", compScore)
    panel:drawText(tierLbl, rx + colW - measureTextX(font, tierLbl) - 10, ky + 5, C.warn.r, C.warn.g, C.warn.b, 1.0, font)
    local fr, fg, fb = C.danger.r, C.danger.g, C.danger.b
    if compScore >= 66 then
        fr, fg, fb = C.ok.r, C.ok.g, C.ok.b
    elseif compScore >= 33 then
        fr, fg, fb = C.warn.r, C.warn.g, C.warn.b
    end
    drawBar(panel, rx + 11, bar1Y, colW - 22, barH, compScore / 100.0, fr, fg, fb, true)

    panel:drawText("Allied Enclaves", rx + 11, row2Y, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    local allVal = string.format("%d / %d camps", alliedEnc, allianceTargetEnc)
    panel:drawText(allVal, rx + colW - measureTextX(font, allVal) - 10, row2Y,
        alliedEnc >= allianceTargetEnc and C.ok.r or C.text.r,
        alliedEnc >= allianceTargetEnc and C.ok.g or C.text.g,
        alliedEnc >= allianceTargetEnc and C.ok.b or C.text.b, 1.0, font)
    drawBar(panel, rx + 11, bar2Y, colW - 22, barH, math.min(1, alliedEnc / math.max(1, allianceTargetEnc)), C.ok.r, C.ok.g, C.ok.b, false)

    -- 2b. Optional compact Extraction Bridge status strip (only when active or available)
    local sy = ky + kh + (compact and 6 or 8)
    if ebStatus then
        local ebH = 28
        renderExtractionBridgeStrip(panel, mx, sy, w, ebH, ebStatus, font)
        sy = sy + ebH + (compact and 6 or 7)
    end

    -- 3. 4 Campaign Stage Progress Cards (strictly bounded to bottomLimit)
    local stages = status.stages or {}
    local stageCount = math.max(1, #stages)
    local remH = math.max(120, bottomLimit - sy)
    local gap = (remH >= 260) and 6 or 5
    local cardH = math.max(40, math.min(72, math.floor((remH - (stageCount - 1) * gap) / stageCount)))
    local cardTextW = math.max(120, w - 24)

    for i = 1, #stages do
        local st = stages[i]
        local isDone = (st.done == true)
        local isCurrent = (not isDone and st.num == status.stage)
        local stRgb = C.textDim
        local pillTxt = "PENDING"
        if isDone then
            stRgb = C.ok
            pillTxt = "DONE"
        elseif isCurrent then
            stRgb = C.warn
            pillTxt = "ACTIVE"
        end

        drawCard(panel, mx, sy, w, cardH, stRgb)
        local pEnd = mx + 11 + drawPill(panel, pillTxt, mx + 11, sy + 5, stRgb.r, stRgb.g, stRgb.b, font, pillH)
        local progTxt = tostring(st.progressText or "")
        local progW = measureTextX(font, progTxt)
        local titleMaxW = math.max(100, (mx + w - progW - 18) - pEnd)
        local stageTitle = string.format("Stage %d: %s", tonumber(st.num) or i, tostring(st.title or ""))
        panel:drawText(truncateToWidth(fontMed or font, stageTitle, titleMaxW), pEnd + 2, sy + 4,
            isCurrent and C.text.r or stRgb.r,
            isCurrent and C.text.g or stRgb.g,
            isCurrent and C.text.b or stRgb.b, 1.0, fontMed or font)
        panel:drawText(progTxt, mx + w - progW - 10, sy + 6, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)

        local detailY = sy + 5 + math.max(fMedH, pillH) + 3
        local detailLine = string.gsub(tostring(st.detailText or ""), "([^ ]) %[", "%1  [")
        if (detailY + fSmH) <= (sy + cardH - 2) then
            panel:drawText(truncateToWidth(font, detailLine, cardTextW), mx + 11, detailY, C.text.r, C.text.g, C.text.b, 0.92, font)
        end
        local subY = detailY + fSmH + 2
        if (subY + fSmH) <= (sy + cardH - 2) then
            if st.subDetailText and st.subDetailText ~= "" then
                panel:drawText(truncateToWidth(font, tostring(st.subDetailText), cardTextW), mx + 11, subY, C.info.r, C.info.g, C.info.b, 0.94, font)
            elseif st.num == 3 and status.nearestEnclave and status.nearestEnclave.requestSummary and status.nearestEnclave.requestSummary ~= "" then
                panel:drawText(truncateToWidth(font, "Active Request: " .. tostring(status.nearestEnclave.requestSummary), cardTextW),
                    mx + 11, subY, C.warn.r, C.warn.g, C.warn.b, 0.96, font)
            end
        end
        sy = sy + cardH + gap
    end
end

-------------------------------------------------------------------------------
-- Tab 2: Grid Schematic (Structured table card with zebra shading & pills)
-------------------------------------------------------------------------------
local function renderGridSchematicRow(panel, sec, sid, idx, layout, font)
    local C = palette()
    local ry = layout.rowsStartY + (idx - 1) * layout.rowH
    local p = type(sec.power) == "table" and sec.power or {}
    local wt = type(sec.water) == "table" and sec.water or {}
    local pTag = getPowerStateTag(p)
    local pOvr = (tonumber(p.fuelOverrideHours) or 0) > 0
    local pr, pg, pb = sectorStatusColor(pTag, p.breakerTripped == true, pOvr)
    local wTag = (wt.breakerTripped == true) and "TRIPPED" or tostring(wt.status or "OFFLINE")
    local wr, wg, wb = sectorStatusColor(wTag, wt.breakerTripped == true, (tonumber(wt.fuelOverrideHours) or 0) > 0)

    -- Zebra row shading + subtle 2px left power accent
    local bgCol = (idx % 2 == 0) and C.surfaceAlt or C.surfaceDark
    panel:drawRect(layout.innerX, ry, layout.innerW, layout.rowH - 1, (idx % 2 == 0) and 0.56 or 0.40, bgCol.r, bgCol.g, bgCol.b)
    panel:drawRect(layout.innerX, ry, 2, layout.rowH - 1, 0.90, pr, pg, pb)

    local fSmH = layout.fSmH or fontHeight(font)
    local pillH = layout.pillH or math.max(16, fSmH + 2)
    local textY = ry + math.max(1, math.floor((layout.rowH - fSmH) * 0.5))
    local pillY = ry + math.max(1, math.floor((layout.rowH - pillH) * 0.5))
    local barY = ry + math.max(2, math.floor((layout.rowH - 10) * 0.5))

    panel:drawText(truncateToWidth(font, tostring(sec.name or sid), (layout.colPwr - layout.colSec) - 6),
        layout.colSec, textY, C.text.r, C.text.g, C.text.b, 0.98, font)
    drawPill(panel, pTag, layout.colPwr, pillY, pr, pg, pb, font, pillH)

    -- Inline mini load bar + percentage
    local ratio = tonumber(p.loadRatio) or 0
    local mlr, mlg, mlb = loadMeterColor(ratio)
    drawBar(panel, layout.colLoad, barY, layout.barW, 10, ratio, mlr, mlg, mlb, false)
    panel:drawText(string.format("%d%%", math.floor(ratio * 100 + 0.5)), layout.colLoad + layout.barW + 6, textY, mlr, mlg, mlb, 0.96, font)

    -- Water status pill
    drawPill(panel, wTag, layout.colWtr, pillY, wr, wg, wb, font, pillH)

    -- Threat band pill
    local band = (KL.HordeDirector and type(KL.HordeDirector.getSectorThreatBand) == "function"
        and tostring(KL.HordeDirector.getSectorThreatBand(sid))) or "QUIET"
    local tr, tg, tb = threatBandColor(band)
    local shortBand = band
    if band == "DEAD-ZONE CALM" then
        shortBand = "DEAD-ZONE"
    elseif band == "HIGH ACTIVITY" then
        shortBand = "HIGH ACT"
    elseif band == "WAVE INBOUND" then
        shortBand = "WAVE INB"
    elseif band == "WAVE ACTIVE" then
        shortBand = "WAVE ACT"
    end
    drawPill(panel, shortBand, layout.colThreat, pillY, tr, tg, tb, font, pillH)

    -- Compact operational tags (TIE / OVR / BROWNOUT)
    local tx = layout.colTags
    local tagMaxX = layout.innerX + layout.innerW - 4
    local tagList = {}
    if (tonumber(p.tieLineAssistKw) or 0) > 0 then
        tagList[#tagList + 1] = { "TIE", C.info.r, C.info.g, C.info.b }
    end
    if pOvr then
        tagList[#tagList + 1] = { "OVR", C.warn.r, C.warn.g, C.warn.b }
    end
    if p.brownoutActive then
        tagList[#tagList + 1] = { "BROWNOUT", 1.00, 0.58, 0.24 }
    end
    if #tagList == 0 then
        panel:drawText("-", tx + 2, textY, C.textDim.r, C.textDim.g, C.textDim.b, 0.85, font)
    else
        for k = 1, #tagList do
            local tgItem = tagList[k]
            if tx + measurePill(font, tgItem[1]) <= tagMaxX then
                tx = tx + drawPill(panel, tgItem[1], tx, pillY, tgItem[2], tgItem[3], tgItem[4], font, pillH)
            end
        end
    end
end

local function renderGridSchematicTab(panel, font, fontMed)
    local C = palette()
    local mx = 14
    local w = panel.width - 28
    local fSmH = fontHeight(font)
    local fMedH = fontHeight(fontMed or font)
    local pillH = math.max(16, fSmH + 2)
    local sectors = (KL.Infrastructure and type(KL.Infrastructure.getSectors) == "function" and KL.Infrastructure.getSectors()) or {}
    local ids = KL.Util.sortedKeys(sectors)

    local pwrOnline, wtrOnline, totalLoadRatio, loadSamples = 0, 0, 0, 0
    for i = 1, #ids do
        local sec = sectors[ids[i]]
        if type(sec) == "table" then
            local pTag = getPowerStateTag(sec.power)
            if pTag == "ONLINE" or pTag == "OVERRIDE" then
                pwrOnline = pwrOnline + 1
            end
            if type(sec.water) == "table" and (sec.water.status == "ONLINE" or sec.water.status == "OVERRIDE") then
                wtrOnline = wtrOnline + 1
            end
            if type(sec.power) == "table" then
                totalLoadRatio = totalLoadRatio + (tonumber(sec.power.loadRatio) or 0)
                loadSamples = loadSamples + 1
            end
        end
    end
    local avgLoadPct = (loadSamples > 0) and math.floor((totalLoadRatio / loadSamples) * 100 + 0.5) or 0

    -- Compact top summary strip
    local sumY = 56
    local sumH = math.max(30, pillH + 12)
    local sumPillY = sumY + math.max(4, math.floor((sumH - pillH) * 0.5))
    drawCard(panel, mx, sumY, w, sumH, (pwrOnline > 0) and C.ok or C.accent)
    local sx = mx + 12
    local pCol = (pwrOnline > 0) and C.ok or C.textMuted
    sx = sx + drawPill(panel, string.format("POWER %d/%d", pwrOnline, #ids), sx, sumPillY, pCol.r, pCol.g, pCol.b, font, pillH)
    local wCol = (wtrOnline > 0) and C.info or C.textMuted
    sx = sx + drawPill(panel, string.format("WATER %d/%d", wtrOnline, #ids), sx, sumPillY, wCol.r, wCol.g, wCol.b, font, pillH)
    local lr, lg, lb = loadMeterColor(avgLoadPct / 100.0)
    sx = sx + drawPill(panel, string.format("AVG LOAD %d%%", avgLoadPct), sx, sumPillY, lr, lg, lb, font, pillH)

    local activeEv = getActiveEventSafe()
    if activeEv then
        local evTxt = "EVENT: " .. tostring(activeEv.label or activeEv.name or activeEv.kind or "ACTIVE")
        local remW = (mx + w - 10) - sx
        if remW > 80 then
            drawPill(panel, truncateToWidth(font, evTxt, remW - 16), sx, sumPillY, C.warn.r, C.warn.g, C.warn.b, font, pillH)
        end
    end

    -- Main structured table card
    local ty = sumY + sumH + 8
    local th = math.max(240, (panel.height - 46) - ty)
    drawCard(panel, mx, ty, w, th, C.accent, "REGIONAL UTILITY SCHEMATIC", fontMed)

    local innerX = mx + 10
    local innerW = w - 20
    local hdrY = ty + math.max(30, fMedH + 12)
    local hdrH = math.max(22, fSmH + 7)
    local layout = {
        fSmH = fSmH,
        pillH = pillH,
        innerX = innerX,
        innerW = innerW,
        colSec = innerX + 8,
        colPwr = innerX + math.floor(innerW * 0.17),
        colLoad = innerX + math.floor(innerW * 0.31),
        colWtr = innerX + math.floor(innerW * 0.49),
        colThreat = innerX + math.floor(innerW * 0.63),
        colTags = innerX + math.floor(innerW * 0.81),
        rowsStartY = hdrY + hdrH + 2,
    }
    local availRowsH = math.max(140, (ty + th - 24) - layout.rowsStartY)
    local rowCount = math.max(1, #ids)
    layout.rowH = math.max(math.max(24, pillH + 5), math.min(34, math.floor(availRowsH / rowCount)))
    local pctW = math.max(36, math.floor(measureTextX(font, "100%")) + 10)
    layout.barW = math.max(46, math.min(82, (layout.colWtr - layout.colLoad) - pctW - 6))

    panel:drawRect(innerX, hdrY, innerW, hdrH, 0.94, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
    panel:drawRect(innerX, hdrY + hdrH - 1, innerW, 1, 0.72, C.border.r, C.border.g, C.border.b)
    panel:drawText("SECTOR", layout.colSec, hdrY + 4, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    panel:drawText("POWER", layout.colPwr, hdrY + 4, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    panel:drawText("LOAD", layout.colLoad, hdrY + 4, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    panel:drawText("WATER", layout.colWtr, hdrY + 4, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    panel:drawText("ACTIVITY BAND", layout.colThreat, hdrY + 4, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    panel:drawText("STATUS TAGS", layout.colTags, hdrY + 4, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)

    for i = 1, #ids do
        local sid = ids[i]
        local sec = sectors[sid]
        if type(sec) == "table" then
            if layout.rowsStartY + i * layout.rowH > ty + th - 4 then
                break
            end
            renderGridSchematicRow(panel, sec, sid, i, layout, font)
        end
    end

    if ty + th - 18 > layout.rowsStartY + rowCount * layout.rowH then
        local legendTxt = "TIE = adjacent grid surplus assist  |  OVR = 36h fuel override active  |  BROWNOUT = load exceeds capacity"
        panel:drawText(truncateToWidth(font, legendTxt, math.max(120, innerW - 8)),
            innerX + 4, ty + th - 19, C.textDim.r, C.textDim.g, C.textDim.b, 0.92, font)
    end
end

-------------------------------------------------------------------------------
-- Tab 4: Radio 94.6 & Requests (Elevated section cards with pills)
-------------------------------------------------------------------------------
local function bulletinCatColor(cat)
    local C = palette()
    local c = string.upper(tostring(cat or "NET"))
    if c == "RAID" or c == "ALERT" or c == "SOS" then
        return C.danger.r, C.danger.g, C.danger.b
    elseif c == "GRID" or c == "POWER" then
        return C.ok.r, C.ok.g, C.ok.b
    elseif c == "EVENT" or c == "HORDE" then
        return C.warn.r, C.warn.g, C.warn.b
    end
    return C.info.r, C.info.g, C.info.b
end

local function renderRadioRequestsCard(panel, mx, reqY, w, reqH, font, fontMed)
    local C = palette()
    local enclaves = (KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function" and KL.NPCBrain.getEnclaves()) or {}
    local encIds = KL.Util.sortedKeys(enclaves)
    local reqItems = {}
    for i = 1, #encIds do
        local enc = enclaves[encIds[i]]
        if type(enc) == "table" and enc.activeRequest and not enc.activeRequest.completed then
            reqItems[#reqItems + 1] = {
                camp = tostring(enc.name or "Camp"),
                summary = tostring(enc.activeRequest.summary or "Supply request"),
            }
        end
    end
    local caravans = (KL.Radio and type(KL.Radio.getActiveCaravans) == "function" and KL.Radio.getActiveCaravans()) or {}

    local fSmH = fontHeight(font)
    local pillH = math.max(16, fSmH + 2)
    drawCard(panel, mx, reqY, w, reqH, C.info, nil, fontMed)
    local rightLim = drawPillRight(panel, string.format("%d CARAVAN", #caravans), mx + w - 10, reqY + 5, C.info.r, C.info.g, C.info.b, font, pillH)
    rightLim = drawPillRight(panel, string.format("%d REQ", #reqItems), rightLim, reqY + 5, C.warn.r, C.warn.g, C.warn.b, font, pillH)
    panel:drawText(truncateToWidth(fontMed, "ACTIVE ENCLAVE REQUESTS & CARAVANS", math.max(80, rightLim - (mx + 11) - 4)),
        mx + 11, reqY + 5, C.text.r, C.text.g, C.text.b, 1.0, fontMed)
    local hdrDivOff = math.max(25, math.max(fontHeight(fontMed), pillH) + 7)
    if type(panel.drawRect) == "function" then
        panel:drawRect(mx + 10, reqY + hdrDivOff, math.max(0, w - 20), 1, 0.55, C.border.r, C.border.g, C.border.b)
    end

    local rowY = reqY + hdrDivOff + 6
    local rowStep = math.max(22, pillH + 5)
    local maxRows = math.max(2, math.floor((reqH - hdrDivOff - 10) / rowStep))
    local drawn = 0
    for i = 1, #reqItems do
        if drawn >= maxRows then break end
        local it = reqItems[i]
        local nx = mx + 12 + drawPill(panel, "REQ", mx + 12, rowY, C.warn.r, C.warn.g, C.warn.b, font, pillH)
        panel:drawText(truncateToWidth(font, it.camp .. "  -  " .. it.summary, (mx + w - 12) - nx),
            nx + 2, rowY + math.max(0, math.floor((pillH - fSmH) * 0.5)), C.text.r, C.text.g, C.text.b, 0.96, font)
        rowY = rowY + rowStep
        drawn = drawn + 1
    end
    for i = 1, #caravans do
        if drawn >= maxRows then break end
        local c = caravans[i]
        local nx = mx + 12 + drawPill(panel, "CARAVAN", mx + 12, rowY, C.info.r, C.info.g, C.info.b, font, pillH)
        local prog = KL.Util.clamp(tonumber(c.progress) or 0, 0, 1)
        local pctTxt = string.format("%d%%", math.floor(prog * 100 + 0.5))
        local barW = 76
        local barX = mx + w - barW - measureTextX(font, pctTxt) - 22
        local routeTxt = string.format("%s -> %s", tostring(c.fromName or "?"), tostring(c.toName or "?"))
        local txtY = rowY + math.max(0, math.floor((pillH - fSmH) * 0.5))
        panel:drawText(truncateToWidth(font, routeTxt, math.max(80, barX - nx - 10)), nx + 2, txtY, C.info.r, C.info.g, C.info.b, 0.98, font)
        drawBar(panel, barX, rowY + math.max(2, math.floor((pillH - 10) * 0.5)), barW, 10, prog, C.info.r, C.info.g, C.info.b, false)
        panel:drawText(pctTxt, barX + barW + 6, txtY, C.textMuted.r, C.textMuted.g, C.textMuted.b, 0.96, font)
        rowY = rowY + rowStep
        drawn = drawn + 1
    end
    if drawn == 0 then
        panel:drawText("No open enclave supply requests or active trade caravans right now.", mx + 12, rowY + 2, C.textDim.r, C.textDim.g, C.textDim.b, 1.0, font)
    end
end

local function renderRadioTab(panel, font, fontMed)
    local C = palette()
    local mx = 14
    local w = panel.width - 28
    local bottomLimit = panel.height - 46
    local fSmH = fontHeight(font)
    local fMedH = fontHeight(fontMed or font)
    local pillH = math.max(16, fSmH + 2)
    local hdrDivOff = math.max(25, math.max(fMedH, pillH) + 7)
    local rowStep = math.max(20, pillH + 3)

    -- Card 1: 94.6 MHz Automated Bulletins
    local bY = 56
    local bH = math.max(114, hdrDivOff + 8 + 4 * rowStep)
    local bulletins = (KL.Radio and type(KL.Radio.getRecentBulletins) == "function" and KL.Radio.getRecentBulletins(4)) or {}
    drawCard(panel, mx, bY, w, bH, C.ok, nil, fontMed)
    local bRight = drawPillRight(panel, string.format("%d LOGGED", #bulletins), mx + w - 10, bY + 5, C.ok.r, C.ok.g, C.ok.b, font, pillH)
    panel:drawText(truncateToWidth(fontMed, "94.6 MHz AUTOMATED BULLETINS", math.max(80, bRight - (mx + 11) - 4)),
        mx + 11, bY + 5, C.text.r, C.text.g, C.text.b, 1.0, fontMed)
    if type(panel.drawRect) == "function" then
        panel:drawRect(mx + 10, bY + hdrDivOff, math.max(0, w - 20), 1, 0.55, C.border.r, C.border.g, C.border.b)
    end

    if #bulletins == 0 then
        panel:drawText("Monitoring 94.6 MHz - no regional broadcasts logged yet.", mx + 12, bY + hdrDivOff + 8, C.textDim.r, C.textDim.g, C.textDim.b, 1.0, font)
    else
        local hrColW = math.max(44, math.floor(measureTextX(font, "999.9h")) + 8)
        for i = 1, math.min(4, #bulletins) do
            local b = bulletins[i]
            local ry = bY + hdrDivOff + 5 + (i - 1) * rowStep
            local txtY = ry + math.max(0, math.floor((pillH - fSmH) * 0.5))
            panel:drawText(string.format("%.1fh", tonumber(b.hour) or 0), mx + 12, txtY, C.textDim.r, C.textDim.g, C.textDim.b, 0.96, font)
            local cat = string.upper(tostring(b.category or "NET"))
            local cr, cg, cb = bulletinCatColor(cat)
            local nextX = mx + 12 + hrColW + drawPill(panel, cat, mx + 12 + hrColW, ry, cr, cg, cb, font, pillH)
            panel:drawText(truncateToWidth(font, tostring(b.message or ""), math.max(80, (mx + w - 12) - nextX)),
                nextX + 2, txtY, C.text.r, C.text.g, C.text.b, 0.96, font)
        end
    end

    -- Middle 2-Column Row: Emergency Distress Calls | Regional Event & Active Raids
    local midY = bY + bH + 8
    local midH = math.max(120, hdrDivOff + 8 + 3 * (rowStep + 5))
    local halfW = math.floor((w - 10) / 2)

    -- Left Card: Emergency Distress Calls
    local calls = (KL.Radio and type(KL.Radio.getActiveDistressCalls) == "function")
        and KL.Radio.getActiveDistressCalls() or {}
    local sosCol = (#calls > 0) and C.warn or C.textMuted
    drawCard(panel, mx, midY, halfW, midH, (#calls > 0) and C.warn or C.textDim, nil, fontMed)
    local sosPill = (#calls > 0) and string.format("%d ACTIVE", #calls) or "CLEAR"
    local sosLeft = drawPillRight(panel, sosPill, mx + halfW - 10, midY + 5, sosCol.r, sosCol.g, sosCol.b, font, pillH)
    panel:drawText(truncateToWidth(fontMed, "EMERGENCY DISTRESS CALLS", math.max(60, sosLeft - (mx + 11) - 4)),
        mx + 11, midY + 5, C.text.r, C.text.g, C.text.b, 1.0, fontMed)
    if type(panel.drawRect) == "function" then
        panel:drawRect(mx + 10, midY + hdrDivOff, math.max(0, halfW - 20), 1, 0.55, C.border.r, C.border.g, C.border.b)
    end

    if #calls == 0 then
        panel:drawText(truncateToWidth(font, "No active distress beacons on 94.6 MHz.", halfW - 24), mx + 12, midY + hdrDivOff + 8, C.textDim.r, C.textDim.g, C.textDim.b, 1.0, font)
        panel:drawText(truncateToWidth(font, "Check Regional Map when an enclave calls SOS.", halfW - 24), mx + 12, midY + hdrDivOff + 10 + fSmH + 4, C.textDim.r, C.textDim.g, C.textDim.b, 0.85, font)
    else
        for i = 1, math.min(3, #calls) do
            local c = calls[i]
            local ry = midY + hdrDivOff + 6 + (i - 1) * (rowStep + 5)
            local txtY = ry + math.max(0, math.floor((pillH - fSmH) * 0.5))
            local nx = mx + 12 + drawPill(panel, "SOS", mx + 12, ry, C.warn.r, C.warn.g, C.warn.b, font, pillH)
            local timeTxt = string.format("%.1fh left", tonumber(c.remainingHours) or 0)
            local tw = measureTextX(font, timeTxt)
            local desc = string.format("%s (%s)", tostring(c.enclaveName or c.enclaveId or "Camp"), tostring(c.reason or "emergency"))
            panel:drawText(truncateToWidth(font, desc, math.max(60, (mx + halfW - tw - 18) - nx)), nx + 2, txtY, C.text.r, C.text.g, C.text.b, 0.98, font)
            panel:drawText(timeTxt, mx + halfW - tw - 10, txtY, C.warn.r, C.warn.g, C.warn.b, 0.96, font)
        end
    end

    -- Right Card: Regional Event & Active Raids
    local rx = mx + halfW + 10
    local activeEv = getActiveEventSafe()
    local raids = getActiveRaidsSafe()
    local evAccent = (#raids > 0) and C.danger or (activeEv and C.warn or C.textDim)
    drawCard(panel, rx, midY, halfW, midH, evAccent, nil, fontMed)
    local evStatusTxt = (#raids > 0) and string.format("%d RAID", #raids) or (activeEv and "EVENT" or "QUIET")
    local evLeft = drawPillRight(panel, evStatusTxt, rx + halfW - 10, midY + 5, evAccent.r, evAccent.g, evAccent.b, font, pillH)
    panel:drawText(truncateToWidth(fontMed, "REGIONAL EVENT & RAIDS", math.max(60, evLeft - (rx + 11) - 4)),
        rx + 11, midY + 5, C.text.r, C.text.g, C.text.b, 1.0, fontMed)
    if type(panel.drawRect) == "function" then
        panel:drawRect(rx + 10, midY + hdrDivOff, math.max(0, halfW - 20), 1, 0.55, C.border.r, C.border.g, C.border.b)
    end

    local evRowY = midY + hdrDivOff + 6
    if activeEv then
        local nx = rx + 12 + drawPill(panel, "EVENT", rx + 12, evRowY, C.warn.r, C.warn.g, C.warn.b, font, pillH)
        local evLine = string.format("%s  [%s] %.1fh",
            tostring(activeEv.label or activeEv.name or activeEv.kind or "Grid Event"),
            tostring(activeEv.sectorName or activeEv.sectorId or "Knox"),
            tonumber(activeEv.remainingHours) or 0)
        panel:drawText(truncateToWidth(font, evLine, (rx + halfW - 12) - nx), nx + 2, evRowY + math.max(0, math.floor((pillH - fSmH) * 0.5)), C.warn.r, C.warn.g, C.warn.b, 0.98, font)
    else
        panel:drawText("No active regional grid event.", rx + 12, evRowY + 1, C.textDim.r, C.textDim.g, C.textDim.b, 0.95, font)
    end

    local rdRowY = evRowY + rowStep + 5
    if #raids == 0 then
        panel:drawText("No active enclave raids reported.", rx + 12, rdRowY + 1, C.textDim.r, C.textDim.g, C.textDim.b, 0.95, font)
    else
        for i = 1, math.min(2, #raids) do
            local rd = raids[i]
            local cy = rdRowY + (i - 1) * (rowStep + 5)
            local nx = rx + 12 + drawPill(panel, "RAID", rx + 12, cy, C.danger.r, C.danger.g, C.danger.b, font, pillH)
            local rdLine = string.format("%s  [%s] %d/%d kills (%.1fh)",
                tostring(rd.attackerName or "Hostiles"),
                tostring(rd.phase or "ACTIVE"),
                tonumber(rd.kills) or 0,
                tonumber(rd.requiredKills) or 6,
                tonumber(rd.remainingHours) or 0)
            panel:drawText(truncateToWidth(font, rdLine, (rx + halfW - 12) - nx), nx + 2, cy + math.max(0, math.floor((pillH - fSmH) * 0.5)), C.danger.r, C.danger.g, C.danger.b, 0.98, font)
        end
    end

    -- Bottom Card: Active Enclave Requests & Caravans
    local reqY = midY + midH + 8
    renderRadioRequestsCard(panel, mx, reqY, w, math.max(96, bottomLimit - reqY), font, fontMed)
end

-------------------------------------------------------------------------------
-- Tab 5: Legacy Milestones (KPI Cards + Counters + Paginated Full-Desc Badges)
-------------------------------------------------------------------------------
local function badgeProgressHasEffort(progStr)
    local s = tostring(progStr or "")
    if s == "" then
        return false
    end
    local num = tonumber(string.match(s, "(%d+)"))
    return (num ~= nil and num > 0)
end

local function getLegacyPaginationLayout(panel, font, fontMed, badgeCount)
    local mx = 14
    local w = panel.width - 28
    local bottomLimit = panel.height - 46
    local fSmH = fontHeight(font)
    local fMedH = fontHeight(fontMed or font)
    local pillH = math.max(16, fSmH + 2)

    local kpiY = 56
    local kpiH = math.max(58, 6 + fSmH + 3 + fMedH + 6 + 8 + 8)
    local cntY = kpiY + kpiH + 6
    local cntH = math.max(40, 5 + (fSmH + 3) * 2 + 5)
    local secY = cntY + cntH + 8
    local navH = math.max(20, pillH + 2)
    local gridY = secY + navH + 5

    local cols = 2
    local colGap = 8
    local colW = math.floor((w - colGap) / cols)
    local rowGap = 6
    local minCardH = 5 + math.max(fSmH, pillH) + 3 + (fSmH + 1) * 2 + 5
    local availH = math.max(minCardH * 2, bottomLimit - gridY)
    local rowsPerPage = math.max(2, math.floor((availH + rowGap) / (minCardH + rowGap)))
    local perPage = rowsPerPage * cols
    local total = math.max(0, tonumber(badgeCount) or 0)
    local totalPages = math.max(1, math.ceil(total / math.max(1, perPage)))
    local cardH = math.min(minCardH + 12, math.max(minCardH, math.floor((availH - (rowsPerPage - 1) * rowGap) / rowsPerPage)))

    return {
        mx = mx,
        w = w,
        bottomLimit = bottomLimit,
        fSmH = fSmH,
        fMedH = fMedH,
        pillH = pillH,
        kpiY = kpiY,
        kpiH = kpiH,
        cntY = cntY,
        cntH = cntH,
        secY = secY,
        navH = navH,
        gridY = gridY,
        cols = cols,
        colGap = colGap,
        colW = colW,
        rowGap = rowGap,
        rowsPerPage = rowsPerPage,
        perPage = perPage,
        totalPages = totalPages,
        cardH = cardH,
    }
end

local function renderLegacyTab(panel, font, fontMed)
    local C = palette()
    local p = getLocalPlayer()
    local sum = (KL.Milestones and type(KL.Milestones.getSummary) == "function")
        and KL.Milestones.getSummary(KL.Util.getPlayerId(p)) or nil
    if not sum then
        drawCard(panel, 14, 58, panel.width - 28, 64, C.danger, "LEGACY MILESTONES", fontMed)
        panel:drawText("Legacy milestone data unavailable.", 26, 92, C.danger.r, C.danger.g, C.danger.b, 1.0, font)
        return
    end

    local badges = type(sum.badges) == "table" and sum.badges or {}
    local lay = getLegacyPaginationLayout(panel, font, fontMed, #badges)
    panel._legacyTotalPages = lay.totalPages
    local curPage = math.floor(tonumber(panel.legacyPage) or 1)
    if curPage < 1 then curPage = 1 end
    if curPage > lay.totalPages then curPage = lay.totalPages end
    panel.legacyPage = curPage
    if type(panel.syncLegacyPaginationButtons) == "function" then
        panel:syncLegacyPaginationButtons(lay)
    end

    local mx, w = lay.mx, lay.w
    local kpiY, kpiH = lay.kpiY, lay.kpiH
    local kpiGap = 8
    local kpiW = math.floor((w - kpiGap * 2) / 3)
    local valY = kpiY + 6 + lay.fSmH + 2
    local kpiBarY = valY + lay.fMedH + 4

    local onlineSec = tonumber(sum.onlineSectors) or 0
    local totalSec = math.max(1, tonumber(sum.totalSectors) or 8)
    local uptimeDays = tonumber(sum.uptimeDays) or 0
    local allied = tonumber(sum.alliedEnclaves) or 0
    local allianceTarget = (KL.Raids and tonumber(KL.Raids.ALLIANCE_ENCLAVES)) or 3

    -- KPI 1: Sectors Powered
    drawCard(panel, mx, kpiY, kpiW, kpiH, onlineSec > 0 and C.ok or C.textDim)
    panel:drawText("SECTORS POWERED", mx + 10, kpiY + 5, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    local sVal = string.format("%d / %d", onlineSec, totalSec)
    panel:drawText(sVal, mx + 10, valY, onlineSec > 0 and C.ok.r or C.text.r, onlineSec > 0 and C.ok.g or C.text.g, onlineSec > 0 and C.ok.b or C.text.b, 1.0, fontMed or font)
    drawBar(panel, mx + 10, kpiBarY, kpiW - 20, 8, onlineSec / totalSec, C.ok.r, C.ok.g, C.ok.b, false)

    -- KPI 2: Grid Uptime
    local kx2 = mx + kpiW + kpiGap
    drawCard(panel, kx2, kpiY, kpiW, kpiH, C.info)
    panel:drawText("GRID UPTIME", kx2 + 10, kpiY + 5, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    panel:drawText(string.format("%.2f days", uptimeDays), kx2 + 10, valY, C.info.r, C.info.g, C.info.b, 1.0, fontMed or font)
    drawBar(panel, kx2 + 10, kpiBarY, kpiW - 20, 8, math.min(1, uptimeDays / 7.0), C.info.r, C.info.g, C.info.b, false)

    -- KPI 3: Allied Camps
    local kx3 = kx2 + kpiW + kpiGap
    local kpi3W = (mx + w) - kx3
    drawCard(panel, kx3, kpiY, kpi3W, kpiH, allied >= allianceTarget and C.ok or C.warn)
    panel:drawText("ALLIED CAMPS", kx3 + 10, kpiY + 5, C.textMuted.r, C.textMuted.g, C.textMuted.b, 1.0, font)
    panel:drawText(string.format("%d / %d", allied, allianceTarget), kx3 + 10, valY,
        allied >= allianceTarget and C.ok.r or C.warn.r,
        allied >= allianceTarget and C.ok.g or C.warn.g,
        allied >= allianceTarget and C.ok.b or C.warn.b, 1.0, fontMed or font)
    drawBar(panel, kx3 + 10, kpiBarY, kpi3W - 20, 8, math.min(1, allied / math.max(1, allianceTarget)), C.warn.r, C.warn.g, C.warn.b, false)

    -- 2. Counters Strip Card (2 clean 4-column rows)
    local cntY, cntH = lay.cntY, lay.cntH
    drawCard(panel, mx, cntY, w, cntH, C.accent)
    local stats = {
        { "Restored", tonumber(sum.stationsRestored) or 0 },
        { "Requests", tonumber(sum.requestsCompleted) or 0 },
        { "Waves", tonumber(sum.wavesSurvived) or 0 },
        { "Dead-Zones", tonumber(sum.deadZonesEarned) or 0 },
        { "Caravans", tonumber(sum.caravansCompleted) or 0 },
        { "Distress", tonumber(sum.distressResolved) or 0 },
        { "Skirmishes", tonumber(sum.skirmishesLogged) or 0 },
        { "Raids Repelled", tonumber(sum.raidsRepelled) or 0 },
    }
    local statColW = math.floor((w - 24) / 4)
    local statRowStep = lay.fSmH + 3
    for i = 1, #stats do
        local col = (i - 1) % 4
        local row = math.floor((i - 1) / 4)
        local sx = mx + 12 + col * statColW
        local sy = cntY + 5 + row * statRowStep
        local lbl = stats[i][1] .. ":"
        local val = tostring(stats[i][2])
        panel:drawText(lbl, sx, sy, C.textMuted.r, C.textMuted.g, C.textMuted.b, 0.96, font)
        local lw = measureTextX(font, lbl)
        local isPos = stats[i][2] > 0
        panel:drawText(val, sx + lw + 5, sy,
            isPos and C.ok.r or C.text.r,
            isPos and C.ok.g or C.text.g,
            isPos and C.ok.b or C.text.b, 1.0, font)
    end

    -- 3. Achievement Badges Section Header + Pagination Info + 2-Column Full-Description Cards
    local unlockedCnt = 0
    for i = 1, #badges do
        if badges[i].unlocked then
            unlockedCnt = unlockedCnt + 1
        end
    end
    local hdrTxt = string.format("LEGACY ACHIEVEMENT BADGES  (%d / %d UNLOCKED)", unlockedCnt, #badges)
    if lay.totalPages > 1 then
        hdrTxt = hdrTxt .. string.format("  -  PAGE %d / %d", curPage, lay.totalPages)
    end
    local navReserveW = (lay.totalPages > 1) and 156 or 0
    drawSectionHeader(panel, hdrTxt, mx, lay.secY + math.max(1, math.floor((lay.navH - lay.fSmH) * 0.5)),
        math.max(120, w - navReserveW), C.accent.r, C.accent.g, C.accent.b, font)

    local startIdx = (curPage - 1) * lay.perPage + 1
    local endIdx = math.min(#badges, startIdx + lay.perPage - 1)
    local pageItems = {}
    for i = startIdx, endIdx do
        pageItems[#pageItems + 1] = badges[i]
    end

    for idx = 1, #pageItems do
        local b = pageItems[idx]
        local col = (idx - 1) % lay.cols
        local row = math.floor((idx - 1) / lay.cols)
        local bx = mx + col * (lay.colW + lay.colGap)
        local by = lay.gridY + row * (lay.cardH + lay.rowGap)
        if by + lay.cardH > lay.bottomLimit + 2 then
            break
        end
        local unlocked = (b.unlocked == true)
        if unlocked then
            panel:drawRect(bx, by, lay.colW, lay.cardH, 0.94, 0.068, 0.145, 0.118)
            if type(panel.drawRectBorder) == "function" then
                panel:drawRectBorder(bx, by, lay.colW, lay.cardH, 0.85, C.ok.r, C.ok.g, C.ok.b)
            end
            panel:drawRect(bx, by, 3, lay.cardH, 0.98, C.ok.r, C.ok.g, C.ok.b)
        else
            panel:drawRect(bx, by, lay.colW, lay.cardH, 0.90, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
            if type(panel.drawRectBorder) == "function" then
                panel:drawRectBorder(bx, by, lay.colW, lay.cardH, 0.65, C.border.r, C.border.g, C.border.b)
            end
            panel:drawRect(bx, by, 3, lay.cardH, 0.72, C.textDim.r, C.textDim.g, C.textDim.b)
        end

        local progStr = (type(b.progress) == "string" and b.progress ~= "") and b.progress or ""
        local pillTxt, pr, pg, pb
        if unlocked then
            pillTxt, pr, pg, pb = "UNLOCKED", C.ok.r, C.ok.g, C.ok.b
        elseif progStr ~= "" then
            pillTxt = "LOCKED " .. progStr
            if badgeProgressHasEffort(progStr) then
                pr, pg, pb = C.warn.r, C.warn.g, C.warn.b
            else
                pr, pg, pb = C.textMuted.r, C.textMuted.g, C.textMuted.b
            end
        else
            pillTxt, pr, pg, pb = "LOCKED", C.textDim.r, C.textDim.g, C.textDim.b
        end

        local pillY = by + 5
        local pillLeft = drawPillRight(panel, pillTxt, bx + lay.colW - 8, pillY, pr, pg, pb, font, lay.pillH)
        local lblY = pillY + math.max(0, math.floor((lay.pillH - lay.fSmH) * 0.5))
        local maxLblW = math.max(60, pillLeft - (bx + 11) - 4)
        panel:drawText(truncateToWidth(font, tostring(b.label or ""), maxLblW), bx + 11, lblY,
            unlocked and C.text.r or C.text.r,
            unlocked and C.text.g or C.text.g,
            unlocked and C.text.b or C.text.b, unlocked and 1.0 or 0.90, font)

        local descTxt = (type(b.desc) == "string" and b.desc ~= "")
            and b.desc
            or (BADGE_FALLBACK_DESC[b.id] or "Complete regional field operations to unlock this milestone.")
        local descY = pillY + math.max(lay.fSmH, lay.pillH) + 3
        local descLines = wrapText(font, descTxt, math.max(80, lay.colW - 20), 2)
        for li = 1, #descLines do
            local ly = descY + (li - 1) * (lay.fSmH + 1)
            if ly + lay.fSmH <= by + lay.cardH - 2 then
                panel:drawText(descLines[li], bx + 11, ly,
                    unlocked and C.ok.r or C.textMuted.r,
                    unlocked and C.ok.g or C.textMuted.g,
                    unlocked and C.ok.b or C.textMuted.b, unlocked and 0.90 or 0.92, font)
            end
        end
    end
end

-------------------------------------------------------------------------------
-- Optional Build 42 World Map Annotation
-------------------------------------------------------------------------------
function UI.annotateWorldMap()
    local mapUI = ISWorldMap_instance
    if not mapUI or mapUI.javaObject == nil or not KL.Util.hasMethod(mapUI.javaObject, "getAPI") then
        KL.Log.info("INTEL", "Open the in-game world map once to enable symbol annotations.")
        return false
    end
    local okApi, api = KL.Util.safeCall(mapUI.javaObject, "getAPI")
    if not okApi or api == nil then
        return false
    end
    local okSym, sym = KL.Util.safeCall(api, "getSymbolsAPI")
    if not okSym or sym == nil or not KL.Util.hasMethod(sym, "addUntranslatedText") then
        return false
    end

    if KL.Util.hasMethod(sym, "getSymbolCount") and KL.Util.hasMethod(sym, "getSymbolByIndex")
        and KL.Util.hasMethod(sym, "removeSymbolByIndex") then
        local okCnt, cnt = KL.Util.safeCall(sym, "getSymbolCount")
        if okCnt and type(cnt) == "number" then
            for i = cnt - 1, 0, -1 do
                local okS, s = KL.Util.safeCall(sym, "getSymbolByIndex", i)
                if okS and s ~= nil then
                    local okT, txt = KL.Util.safeCall(s, "getUntranslatedText")
                    if okT and type(txt) == "string" and string.sub(txt, 1, 4) == "[KL]" then
                        KL.Util.safeCall(sym, "removeSymbolByIndex", i)
                    end
                end
            end
        end
    end

    local sectors = KL.Infrastructure.getSectors()
    local added = 0
    for sid, sec in pairs(sectors) do
        local band = KL.HordeDirector and KL.HordeDirector.getSectorThreatBand(sid) or "QUIET"
        local label = string.format("[KL] %s PWR:%s [%s]", sec.name, sec.power.status, band)
        local okAdd, mark = KL.Util.safeCall(sym, "addUntranslatedText", label, "note", sec.power.x, sec.power.y)
        if okAdd then
            if mark ~= nil then
                KL.Util.safeCall(mark, "setRGBA", 0.20, 0.72, 0.35, 1.0)
                KL.Util.safeCall(mark, "setAnchor", 0.5, 0.5)
                KL.Util.safeCall(mark, "setScale", 0.66)
            end
            added = added + 1
        end
    end
    local p = getLocalPlayer()
    local playerId = KL.Util.getPlayerId(p)
    local encAdded = 0
    if KL.NPCBrain and type(KL.NPCBrain.getEnclaves) == "function" then
        for _, enc in pairs(KL.NPCBrain.getEnclaves() or {}) do
            if enc and enc.x and enc.y then
                local tier = (type(KL.NPCBrain.getRelationTier) == "function")
                    and KL.NPCBrain.getRelationTier(enc, playerId) or "NEUTRAL"
                local posture, hasGrat, hasSusp = getEnclaveTacticsSummary(enc, playerId)
                local extras = ""
                if posture then
                    extras = extras .. " " .. posture
                end
                if hasGrat then
                    extras = extras .. " GRAT"
                end
                if hasSusp then
                    extras = extras .. " SUSP"
                end
                local eLabel = string.format("[KL] %s [%s%s]", tostring(enc.name or "Camp"), tostring(tier), extras)
                local er, eg, eb = enclaveTierColor(tier)
                local okE, mark = KL.Util.safeCall(sym, "addUntranslatedText", eLabel, "note", enc.x, enc.y)
                if okE then
                    if mark ~= nil then
                        KL.Util.safeCall(mark, "setRGBA", er, eg, eb, 1.0)
                        KL.Util.safeCall(mark, "setAnchor", 0.5, 0.5)
                        KL.Util.safeCall(mark, "setScale", 0.62)
                    end
                    encAdded = encAdded + 1
                end
            end
        end
    end
    if p ~= nil then
        KL.Util.safeCall(p, "Say",
            "Marked " .. tostring(added) .. " sectors and " .. tostring(encAdded) .. " enclaves on the world map.")
    end
    KL.Log.info("INTEL", "Annotated " .. tostring(added) .. " sector notes and " .. tostring(encAdded) .. " enclave notes onto the world map.")
    return (added + encAdded) > 0
end

-------------------------------------------------------------------------------
-- Window Definition
-------------------------------------------------------------------------------
if type(ISCollapsableWindow) == "table" and type(ISCollapsableWindow.derive) == "function" then
    UI.Window = ISCollapsableWindow:derive("KL_IntelWindow")
    local Win = UI.Window

    function Win:new(x, y, w, h)
        local o = ISCollapsableWindow.new(self, x, y, w, h)
        o.title = KL.Util.safeText("UI_KL_IntelTitle", "Knox Legacy - Regional Intel & Milestones")
        o.resizable = true
        o.minimumWidth = math.min(760, w)
        o.minimumHeight = math.min(510, h)
        o.moveWithMouse = true
        o.activeTab = "OPS"
        o.legacyPage = 1
        o._legacyTotalPages = 1
        styleWindow(o)
        o:setWantKeyEvents(false)
        return o
    end

    function Win:close()
        UI.close()
    end

    function Win:syncLegacyPaginationButtons(lay)
        local show = (self.activeTab == "LEGACY") and ((tonumber(self._legacyTotalPages) or 1) > 1)
        if self.btnLegacyPrev then
            if type(self.btnLegacyPrev.setVisible) == "function" then
                self.btnLegacyPrev:setVisible(show)
            else
                self.btnLegacyPrev.visible = show
            end
            if show and lay then
                local btnW = 70
                local nextX = lay.mx + lay.w - btnW
                local prevX = nextX - btnW - 6
                if type(self.btnLegacyPrev.setX) == "function" then self.btnLegacyPrev:setX(prevX) end
                if type(self.btnLegacyPrev.setY) == "function" then self.btnLegacyPrev:setY(lay.secY) end
                if type(self.btnLegacyPrev.setWidth) == "function" then self.btnLegacyPrev:setWidth(btnW) end
                if type(self.btnLegacyPrev.setHeight) == "function" then self.btnLegacyPrev:setHeight(lay.navH) end
                if type(self.btnLegacyPrev.setEnable) == "function" then
                    self.btnLegacyPrev:setEnable((tonumber(self.legacyPage) or 1) > 1)
                end
            end
        end
        if self.btnLegacyNext then
            if type(self.btnLegacyNext.setVisible) == "function" then
                self.btnLegacyNext:setVisible(show)
            else
                self.btnLegacyNext.visible = show
            end
            if show and lay then
                local btnW = 70
                local nextX = lay.mx + lay.w - btnW
                if type(self.btnLegacyNext.setX) == "function" then self.btnLegacyNext:setX(nextX) end
                if type(self.btnLegacyNext.setY) == "function" then self.btnLegacyNext:setY(lay.secY) end
                if type(self.btnLegacyNext.setWidth) == "function" then self.btnLegacyNext:setWidth(btnW) end
                if type(self.btnLegacyNext.setHeight) == "function" then self.btnLegacyNext:setHeight(lay.navH) end
                if type(self.btnLegacyNext.setEnable) == "function" then
                    self.btnLegacyNext:setEnable((tonumber(self.legacyPage) or 1) < (tonumber(self._legacyTotalPages) or 1))
                end
            end
        end
    end

    function Win:stepLegacyPage(delta)
        local total = math.max(1, tonumber(self._legacyTotalPages) or 1)
        local cur = math.floor(tonumber(self.legacyPage) or 1)
        local nxt = cur + (tonumber(delta) or 0)
        if nxt < 1 then nxt = 1 end
        if nxt > total then nxt = total end
        self.legacyPage = nxt
        self:syncLegacyPaginationButtons(getLegacyPaginationLayout(self, UIFont and UIFont.Small or nil, UIFont and UIFont.Medium or nil, 16))
        if KL.UIGamepad and type(KL.UIGamepad.refreshFocus) == "function" then
            KL.UIGamepad.refreshFocus(self)
        end
    end

    function Win:syncTabStyles()
        setTabActive(self.btnOps, self.activeTab == "OPS")
        setTabActive(self.btnGrid, self.activeTab == "GRID")
        setTabActive(self.btnMap, self.activeTab == "MAP")
        setTabActive(self.btnRadio, self.activeTab == "RADIO")
        setTabActive(self.btnLegacy, self.activeTab == "LEGACY")
        if self.activeTab ~= "LEGACY" then
            self:syncLegacyPaginationButtons(nil)
        end
    end

    function Win:switchTab(tabId)
        self.activeTab = tabId
        self:syncTabStyles()
        if tabId == "LEGACY" then
            local badgeCount = (KL.Milestones and type(KL.Milestones.BADGES) == "table") and #KL.Milestones.BADGES or 16
            local lay = getLegacyPaginationLayout(self, UIFont and UIFont.Small or nil, UIFont and UIFont.Medium or nil, badgeCount)
            self._legacyTotalPages = lay.totalPages
            self:syncLegacyPaginationButtons(lay)
        end
        if KL.UIGamepad and type(KL.UIGamepad.refreshFocus) == "function" then
            KL.UIGamepad.refreshFocus(self)
        end
    end

    function Win:layoutControls()
        local W = self.width
        local H = self.height
        local pad = 14
        local gap = 6
        local tabY = 23
        local totalW = math.max(520, W - pad * 2)
        -- Weighted tab widths so "Radio 94.6 & Requests" never truncates
        local weights = { 0.175, 0.185, 0.175, 0.265, 0.200 }
        local btns = { self.btnOps, self.btnGrid, self.btnMap, self.btnRadio, self.btnLegacy }
        local usableW = totalW - gap * (#btns - 1)
        local curX = pad
        for i = 1, #btns do
            local btn = btns[i]
            local bw = (i == #btns) and ((pad + totalW) - curX) or math.floor(usableW * weights[i])
            if btn then
                if type(btn.setX) == "function" then btn:setX(curX) end
                if type(btn.setY) == "function" then btn:setY(tabY) end
                if type(btn.setWidth) == "function" then btn:setWidth(bw) end
            end
            curX = curX + bw + gap
        end

        local footY = H - 38
        local annW = math.min(198, math.max(146, math.floor((W - pad * 2 - 8) * 0.44)))
        local termW = math.min(246, math.max(176, math.floor((W - pad * 2 - 8) * 0.54)))
        if self.btnAnnotate then
            if type(self.btnAnnotate.setX) == "function" then self.btnAnnotate:setX(pad) end
            if type(self.btnAnnotate.setY) == "function" then self.btnAnnotate:setY(footY) end
            if type(self.btnAnnotate.setWidth) == "function" then self.btnAnnotate:setWidth(annW) end
        end
        if self.btnTerminal then
            if type(self.btnTerminal.setX) == "function" then self.btnTerminal:setX(pad + annW + 8) end
            if type(self.btnTerminal.setY) == "function" then self.btnTerminal:setY(footY) end
            if type(self.btnTerminal.setWidth) == "function" then self.btnTerminal:setWidth(termW) end
        end
    end

    function Win:createChildren()
        ISCollapsableWindow.createChildren(self)
        local tabY = 23
        self.btnOps = ISButton:new(14, tabY, 136, 24, KL.Util.safeText("UI_KL_IntelTabOps", "Operations"), self, function() self:switchTab("OPS") end)
        self.btnOps:initialise()
        self:addChild(self.btnOps)

        self.btnGrid = ISButton:new(156, tabY, 140, 24, KL.Util.safeText("UI_KL_IntelTabGrid", "Grid Schematic"), self, function() self:switchTab("GRID") end)
        self.btnGrid:initialise()
        self:addChild(self.btnGrid)

        self.btnMap = ISButton:new(302, tabY, 134, 24, KL.Util.safeText("UI_KL_IntelTabMap", "Regional Map"), self, function() self:switchTab("MAP") end)
        self.btnMap:initialise()
        self:addChild(self.btnMap)

        self.btnRadio = ISButton:new(442, tabY, 180, 24, KL.Util.safeText("UI_KL_IntelTabRadio", "Radio 94.6 & Requests"), self, function() self:switchTab("RADIO") end)
        self.btnRadio:initialise()
        self:addChild(self.btnRadio)

        self.btnLegacy = ISButton:new(628, tabY, 146, 24, KL.Util.safeText("UI_KL_IntelTabLegacy", "Legacy Milestones"), self, function() self:switchTab("LEGACY") end)
        self.btnLegacy:initialise()
        self:addChild(self.btnLegacy)

        self.btnLegacyPrev = ISButton:new(self.width - 160, 170, 70, 20, "< Prev", self, function()
            self:stepLegacyPage(-1)
        end)
        self.btnLegacyPrev:initialise()
        styleButton(self.btnLegacyPrev, "secondary")
        self.btnLegacyPrev:setVisible(false)
        self:addChild(self.btnLegacyPrev)

        self.btnLegacyNext = ISButton:new(self.width - 84, 170, 70, 20, "Next >", self, function()
            self:stepLegacyPage(1)
        end)
        self.btnLegacyNext:initialise()
        styleButton(self.btnLegacyNext, "secondary")
        self.btnLegacyNext:setVisible(false)
        self:addChild(self.btnLegacyNext)

        self.btnAnnotate = ISButton:new(14, self.height - 34, 198, 24, KL.Util.safeText("UI_KL_AnnotateMap", "Annotate World Map"), self, function()
            UI.annotateWorldMap()
        end)
        self.btnAnnotate:initialise()
        styleButton(self.btnAnnotate, "secondary")
        self:addChild(self.btnAnnotate)

        self.btnTerminal = ISButton:new(220, self.height - 34, 246, 24, KL.Util.safeText("ContextMenu_KL_OpenTerminal", "Open Substation & Grid Terminal"), self, function()
            if KL.StationTerminalUI and type(KL.StationTerminalUI.openForSector) == "function" then
                KL.StationTerminalUI.openForSector(nil)
            end
        end)
        self.btnTerminal:initialise()
        styleButton(self.btnTerminal, "primary")
        self:addChild(self.btnTerminal)

        self:layoutControls()
        self:syncTabStyles()
    end

    function Win:onResize()
        if type(ISCollapsableWindow.onResize) == "function" then
            pcall(ISCollapsableWindow.onResize, self)
        end
        local minW = self.minimumWidth or 760
        local minH = self.minimumHeight or 510
        if self.width < minW and type(self.setWidth) == "function" then
            self:setWidth(minW)
        end
        if self.height < minH and type(self.setHeight) == "function" then
            self:setHeight(minH)
        end
        self:layoutControls()
    end

    function Win:prerender()
        ISCollapsableWindow.prerender(self)
        if self.isCollapsed then
            return
        end
        local ok = pcall(function() self:renderContent() end)
        if not ok then
            self:drawText("Intel data unavailable.", 18, 62, 1.0, 0.45, 0.35, 1.0, UIFont and UIFont.Small or nil)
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

    function Win:renderContent()
        local C = palette()
        local font = UIFont and UIFont.Small or nil
        local fontMed = UIFont and UIFont.Medium or font

        self:syncTabStyles()

        -- Subtle tab bar divider & active indicator rail
        if type(self.drawRect) == "function" then
            self:drawRect(14, 50, self.width - 28, 1, 0.65, C.border.r, C.border.g, C.border.b)
            local activeBtn = self.btnOps
            if self.activeTab == "GRID" then activeBtn = self.btnGrid
            elseif self.activeTab == "MAP" then activeBtn = self.btnMap
            elseif self.activeTab == "RADIO" then activeBtn = self.btnRadio
            elseif self.activeTab == "LEGACY" then activeBtn = self.btnLegacy
            end
            if activeBtn and type(activeBtn.x) == "number" and type(activeBtn.width) == "number" then
                self:drawRect(activeBtn.x, 49, activeBtn.width, 2, 0.98, C.accent.r, C.accent.g, C.accent.b)
            end

            -- Clean footer backdrop bar (drawn in prerender so footer buttons sit cleanly on top)
            local footBarY = self.height - 40
            self:drawRect(1, footBarY, self.width - 2, 39, 0.94, C.surfaceDark.r, C.surfaceDark.g, C.surfaceDark.b)
            self:drawRect(1, footBarY, self.width - 2, 1, 0.72, C.border.r, C.border.g, C.border.b)
            local footTag = "KNOX FIELD-OPS  |  94.6 MHz"
            local fw = measureTextX(font, footTag)
            local termEnd = (self.btnTerminal and type(self.btnTerminal.x) == "number" and type(self.btnTerminal.width) == "number")
                and (self.btnTerminal.x + self.btnTerminal.width) or 466
            if (self.width - fw - 16) > (termEnd + 14) then
                self:drawText(footTag, self.width - fw - 16, footBarY + 11, C.textDim.r, C.textDim.g, C.textDim.b, 0.92, font)
            end
        end

        if self.activeTab == "OPS" then
            renderOperationsTab(self, font, fontMed)
        elseif self.activeTab == "GRID" then
            renderGridSchematicTab(self, font, fontMed)
        elseif self.activeTab == "MAP" then
            renderTacticalMap(self, font)
        elseif self.activeTab == "RADIO" then
            renderRadioTab(self, font, fontMed)
        elseif self.activeTab == "LEGACY" then
            renderLegacyTab(self, font, fontMed)
        end
    end

    local INTEL_TABS = { "OPS", "GRID", "MAP", "RADIO", "LEGACY" }
    if KL.UIGamepad and type(KL.UIGamepad.attach) == "function" then
        KL.UIGamepad.attach(Win, {
            getRows = function(w)
                local rows = {
                    { w.btnOps, w.btnGrid, w.btnMap, w.btnRadio, w.btnLegacy },
                }
                if w.activeTab == "LEGACY" and w.btnLegacyPrev and w.btnLegacyNext then
                    rows[#rows + 1] = { w.btnLegacyPrev, w.btnLegacyNext }
                end
                rows[#rows + 1] = { w.btnAnnotate, w.btnTerminal }
                return rows
            end,
            onTabStep = function(w, delta)
                local idx = 1
                for i = 1, #INTEL_TABS do
                    if INTEL_TABS[i] == w.activeTab then
                        idx = i
                        break
                    end
                end
                idx = ((idx - 1 + delta) % #INTEL_TABS) + 1
                w:switchTab(INTEL_TABS[idx])
            end,
            onX = function()
                UI.annotateWorldMap()
            end,
            onY = function(w)
                if KL.StationTerminalUI and type(KL.StationTerminalUI.openForSector) == "function" then
                    KL.StationTerminalUI.openForSector(nil, w._klPlayerNum)
                end
            end,
            onClose = function()
                UI.close()
            end,
            getHints = function()
                return {
                    { btn = "A", label = "Select" },
                    { btn = "B", label = "Close" },
                    { btn = "LB_RB", label = "Tabs" },
                    { btn = "X", label = "Annotate Map" },
                    { btn = "Y", label = "Terminal" },
                }
            end,
        })
    end
end

function UI.open(playerNum)
    if not UI.Window then
        return nil
    end
    if UI._instance then
        local okV = pcall(function()
            UI._instance:setVisible(true)
            UI._instance:bringToTop()
        end)
        if okV then
            if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
                KL.UIGamepad.acquireFocus(UI._instance, playerNum)
            end
            return UI._instance
        end
        UI._instance = nil
    end
    local _, sh = getViewportSize()
    local prefH = math.min(660, math.max(520, sh - 64))
    local wx, wy, ww, wh = responsiveWindowRect(880, prefH, 760, 520)
    if (wy + wh) > (sh - 28) then
        wy = math.max(12, sh - 28 - wh)
    end
    local win = UI.Window:new(wx, wy, ww, wh)
    win:initialise()
    win:addToUIManager()
    UI._instance = win
    if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
        KL.UIGamepad.acquireFocus(win, playerNum)
    end
    return win
end

function UI.close()
    local inst = UI._instance
    if not inst then
        return
    end
    if KL.UIGamepad and type(KL.UIGamepad.releaseFocus) == "function" then
        KL.UIGamepad.releaseFocus(inst)
    end
    pcall(function() inst:setVisible(false) end)
    pcall(function() inst:removeFromUIManager() end)
    UI._instance = nil
end

function UI.toggle(playerNum)
    if UI._instance then
        local okVis, vis = pcall(function() return UI._instance:getIsVisible() end)
        if okVis and vis then
            UI.close()
            return nil
        end
        UI._instance = nil
    end
    return UI.open(playerNum)
end

return UI
