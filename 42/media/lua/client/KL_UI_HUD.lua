-- KL_UI_HUD.lua
-- Compact Knox Field-Ops Sector Status HUD bar with color-coded mini pills
-- and secondary alert strip, drawn via SpriteRenderer and TextManager.

require "KL_Core"
require "KL_Radio"
require "KL_Infrastructure"
require "KL_HordeDirector"
require "KL_NPC_Brain"
pcall(require, "KL_UI_Theme")

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.HUD = KnoxLegacy.HUD or {}

local KL = KnoxLegacy
local HUD = KL.HUD

local function getTheme()
    return KL.UITheme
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

local function getPowerState(sec)
    local T = getTheme()
    if not sec or not sec.power then
        return "N/A", 0.56, 0.62, 0.68
    end
    local p = sec.power
    if p.breakerTripped then
        if T and type(T.statusColor) == "function" then
            local r, g, b = T.statusColor("TRIPPED", true, false)
            return "TRIPPED", r, g, b
        end
        return "TRIPPED", 1.0, 0.38, 0.22
    end
    local st = tostring(p.status or "OFFLINE")
    if p.brownoutActive then
        return st .. " BROWNOUT", 0.98, 0.76, 0.26
    elseif (tonumber(p.fuelOverrideHours) or 0) > 0 then
        if T and type(T.statusColor) == "function" then
            local r, g, b = T.statusColor(st, false, true)
            return "OVERRIDE", r, g, b
        end
        return "OVERRIDE", 0.98, 0.84, 0.30
    end
    if T and type(T.statusColor) == "function" then
        local r, g, b = T.statusColor(st, false, false)
        return st, r, g, b
    end
    if st == "ONLINE" then
        return st, 0.24, 0.88, 0.54
    elseif st == "DEGRADED" then
        return st, 0.96, 0.76, 0.26
    end
    return st, 0.52, 0.58, 0.64
end

local function getWaterState(sec)
    if not sec or not sec.water then
        return "N/A", 0.56, 0.62, 0.68
    end
    local w = sec.water
    if w.breakerTripped then
        return "TRIPPED", 0.96, 0.44, 0.34
    end
    local st = tostring(w.status or "OFFLINE")
    if st == "ONLINE" or st == "OVERRIDE" then
        return st, 0.34, 0.86, 0.98
    elseif st == "DEGRADED" then
        return st, 0.96, 0.76, 0.26
    end
    return st, 0.52, 0.58, 0.64
end

local function threatColor(band)
    local T = getTheme()
    if T and type(T.threatColor) == "function" then
        return T.threatColor(band)
    end
    if band == "WAVE ACTIVE" or band == "WAVE INBOUND" then
        return 0.98, 0.36, 0.30
    elseif band == "HIGH ACTIVITY" then
        return 0.98, 0.76, 0.28
    elseif band == "DEAD-ZONE CALM" then
        return 0.42, 0.90, 0.98
    end
    return 0.66, 0.86, 0.74
end

local function canQueryTextManager(tm, font)
    if not tm then
        return false
    end
    if type(tm) == "table" then
        return true
    end
    if font == nil then
        return false
    end
    if type(isServer) == "function" then
        local okS, srv = pcall(isServer)
        if okS and srv == true then
            return false
        end
    end
    if type(tm.getFontFromEnum) == "function" then
        local okF, af = pcall(function() return tm:getFontFromEnum(font) end)
        if not okF or af == nil then
            return false
        end
    end
    return true
end

local function measureText(tm, font, text)
    local s = tostring(text or "")
    if #s == 0 then
        return 0
    end
    if canQueryTextManager(tm, font) and type(tm.MeasureStringX) == "function" then
        local ok, w = pcall(function() return tm:MeasureStringX(font, s) end)
        if ok and type(w) == "number" and w > 0 then
            return w
        end
    end
    local T = getTheme()
    if T and type(T.measureText) == "function" then
        return T.measureText(font, s)
    end
    return #s * 7
end

local function measureTextH(tm, font, text)
    if canQueryTextManager(tm, font) and type(tm.getFontHeight) == "function" then
        local okH, fh = pcall(function() return tm:getFontHeight(font) end)
        if okH and type(fh) == "number" and fh >= 10 and fh <= 48 then
            return math.floor(fh + 0.5)
        end
    end
    local T = getTheme()
    if T and type(T.fontHeight) == "function" then
        return T.fontHeight(font)
    end
    if canQueryTextManager(tm, font) and type(tm.MeasureStringY) == "function" then
        local ok, h = pcall(function() return tm:MeasureStringY(font, text or "Ag") end)
        if ok and type(h) == "number" and h >= 10 and h <= 36 then
            return math.floor(h + 0.5)
        end
    end
    return 15
end

local function getWhiteTextureSafe()
    local T = getTheme()
    if T and type(T.getWhiteTexture) == "function" then
        return T.getWhiteTexture()
    end
    if Texture == nil then
        return nil
    end
    local ok, tex = pcall(function()
        if type(Texture.getWhite) == "function" then
            return Texture.getWhite()
        end
        return nil
    end)
    if ok and tex then
        return tex
    end
    return nil
end

local function drawRectSafe(tex, x, y, w, h, r, g, b, a)
    local T = getTheme()
    if T and type(T.drawWorldRect) == "function" then
        return T.drawWorldRect(tex, x, y, w, h, r, g, b, a)
    end
    if not tex or SpriteRenderer == nil then
        return false
    end
    local iw = math.floor(w)
    local ih = math.floor(h)
    if iw <= 0 or ih <= 0 then
        return false
    end
    local ok, drew = pcall(function()
        local inst = SpriteRenderer.instance
        if inst and type(inst.renderi) == "function" then
            inst:renderi(tex, math.floor(x), math.floor(y), iw, ih, r, g, b, a, nil)
            return true
        end
        return false
    end)
    return ok and drew == true
end

local function drawBorderSafe(tex, x, y, w, h, r, g, b, a)
    local T = getTheme()
    if T and type(T.drawWorldBorder) == "function" then
        return T.drawWorldBorder(tex, x, y, w, h, r, g, b, a)
    end
    if not tex then
        return false
    end
    local bx = math.floor(x)
    local by = math.floor(y)
    local bw = math.floor(w)
    local bh = math.floor(h)
    if bw < 2 or bh < 2 then
        return false
    end
    if not drawRectSafe(tex, bx, by, bw, 1, r, g, b, a) then
        return false
    end
    drawRectSafe(tex, bx, by + bh - 1, bw, 1, r, g, b, a)
    drawRectSafe(tex, bx, by + 1, 1, bh - 2, r, g, b, a)
    drawRectSafe(tex, bx + bw - 1, by + 1, 1, bh - 2, r, g, b, a)
    return true
end

local function drawMiniPill(tm, tex, font, text, x, y, w, h, r, g, b, hasBg)
    local px = math.floor(x)
    local py = math.floor(y)
    local pw = math.floor(w)
    local ph = math.floor(h)
    if hasBg and tex then
        local bgR = math.min(1.0, r * 0.18 + 0.035)
        local bgG = math.min(1.0, g * 0.18 + 0.045)
        local bgB = math.min(1.0, b * 0.18 + 0.058)
        drawRectSafe(tex, px, py, pw, ph, bgR, bgG, bgB, 0.88)
        drawBorderSafe(tex, px, py, pw, ph, r, g, b, 0.70)
    end
    local tw = measureText(tm, font, text)
    local th = measureTextH(tm, font, text)
    local tx = px + math.floor((pw - tw) * 0.5)
    local ty = py + math.floor((ph - th) * 0.5)
    if ty < py then
        ty = py
    end
    if not hasBg then
        tm:DrawString(font, tx - 1, ty + 1, text, 0.0, 0.0, 0.0, 0.72)
    end
    tm:DrawString(font, tx + 1, ty + 1, text, 0.0, 0.0, 0.0, 0.88)
    tm:DrawString(font, tx, ty, text, r, g, b, 0.98)
end

local function getHudExtras(playerObj)
    local escortName = nil
    if KL.NPCBrain and type(KL.NPCBrain.getActiveEscort) == "function" then
        local okE, escort = pcall(KL.NPCBrain.getActiveEscort, playerObj)
        if okE and escort and escort.name then
            escortName = tostring(escort.name)
        end
    end

    local distressCount = 0
    if KL.Radio and type(KL.Radio.getActiveDistressCalls) == "function" then
        local okD, calls = pcall(KL.Radio.getActiveDistressCalls)
        if okD and type(calls) == "table" then
            distressCount = #calls
        end
    end

    local activeRaid = nil
    if KL.Raids and type(KL.Raids.getActiveRaids) == "function" then
        local okR, raids = pcall(KL.Raids.getActiveRaids)
        if okR and type(raids) == "table" and #raids > 0 then
            activeRaid = raids[1]
        end
    end

    local activeEvent = nil
    if KL.Infrastructure and type(KL.Infrastructure.getActiveRegionalEvent) == "function" then
        local okV, ev = pcall(KL.Infrastructure.getActiveRegionalEvent)
        if okV and type(ev) == "table" then
            activeEvent = ev
        end
    end

    return escortName, distressCount, activeRaid, activeEvent
end

local function getPlayerSectorId(p)
    if not p or type(p.getX) ~= "function" or type(p.getY) ~= "function"
        or not KL.Infrastructure or type(KL.Infrastructure.getSectorIdForCoords) ~= "function" then
        return nil
    end
    local okX, px = pcall(function() return p:getX() end)
    local okY, py = pcall(function() return p:getY() end)
    if not okX or not okY or type(px) ~= "number" or type(py) ~= "number" then
        return nil
    end
    local okS, sid = pcall(KL.Infrastructure.getSectorIdForCoords, px, py)
    if okS then
        return sid
    end
    return nil
end

local function getBaseGridInfo(sid, p)
    local badge, alert = nil, nil
    if not sid or not KL.BaseGrid then
        return badge, alert
    end
    if type(KL.BaseGrid.getCompoundSummary) == "function" then
        local okP, pid = pcall(KL.Util.getPlayerId, p)
        local okS, s = pcall(KL.BaseGrid.getCompoundSummary, sid, okP and pid or nil)
        if okS and type(s) == "table" then
            local tier = tonumber(s.tier or s.tierLevel or s.compoundTier) or 0
            local nodeCount = tonumber(s.nodeCount or s.totalNodes or s.total) or 0
            local counts = s.activeCounts or s.counts or s.active
            if type(counts) == "table" then
                for _, v in pairs(counts) do
                    if type(v) == "number" then
                        nodeCount = nodeCount + v
                    end
                end
            end
            if tier > 0 or nodeCount > 0 or s.active == true then
                tier = math.max(0, math.min(4, math.floor(tier)))
                if tier >= 4 then
                    badge = "BASTION"
                else
                    badge = "BASE:T" .. tostring(tier)
                end
            end
        end
    end
    if type(KL.BaseGrid.getActiveAlertForSector) == "function" then
        local okA, a = pcall(KL.BaseGrid.getActiveAlertForSector, sid)
        if okA and a then
            alert = a
        end
    end
    return badge, alert
end

local function getViewportSizeSafe()
    local T = getTheme()
    if T and type(T.getViewportSize) == "function" then
        return T.getViewportSize()
    end
    local sw, sh = 1280, 720
    if type(getCore) == "function" then
        local okC, core = pcall(getCore)
        if okC and core then
            if type(core.getScreenWidth) == "function" then
                local okW, valW = pcall(function() return core:getScreenWidth() end)
                if okW and type(valW) == "number" and valW > 0 then sw = valW end
            end
            if type(core.getScreenHeight) == "function" then
                local okH, valH = pcall(function() return core:getScreenHeight() end)
                if okH and type(valH) == "number" and valH > 0 then sh = valH end
            end
        end
    end
    return math.floor(sw), math.floor(sh)
end

local function trimTrailingPunctuation(s)
    local out = s
    while #out > 0 do
        local ch = string.sub(out, #out, #out)
        if ch == " " or ch == ":" or ch == "-" or ch == "," or ch == ";" or ch == "|" then
            out = string.sub(out, 1, #out - 1)
        else
            break
        end
    end
    return out
end

local function truncateWordEllipsis(tm, font, text, maxW)
    local s = tostring(text or "")
    local limit = tonumber(maxW) or 0
    if #s == 0 or limit <= 20 then
        return ""
    end
    if measureText(tm, font, s) <= limit then
        return s
    end
    local lo, hi, best = 1, #s, 0
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local cand = string.sub(s, 1, mid) .. "..."
        if measureText(tm, font, cand) <= limit then
            best = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    if best <= 0 then
        return "..."
    end
    local cut = string.sub(s, 1, best)
    local nextChar = string.sub(s, best + 1, best + 1)
    if nextChar ~= "" and nextChar ~= " " then
        local minSnap = math.floor(best * 0.65)
        local snapPos = nil
        for i = best, minSnap, -1 do
            local ch = string.sub(cut, i, i)
            if ch == " " or ch == "-" or ch == "/" or ch == ":" then
                snapPos = i - 1
                break
            end
        end
        if snapPos and snapPos >= 4 then
            cut = string.sub(cut, 1, snapPos)
        end
    end
    cut = trimTrailingPunctuation(cut)
    if #cut == 0 then
        cut = string.sub(s, 1, best)
    end
    return cut .. "..."
end

local function getExtractionInfo()
    local EB = KL.ExtractionBridge
    if type(EB) ~= "table" or type(EB.getStatus) ~= "function" then
        return nil
    end
    local ok, st = pcall(EB.getStatus)
    if not ok or type(st) ~= "table" or st.active ~= true then
        return nil
    end
    return st
end

local function buildExtractionPill(ext)
    if type(ext) ~= "table" or ext.active ~= true then
        return nil
    end
    local pct = math.floor(KL.Util.clamp(tonumber(ext.readinessPct) or 0, 0, 100) + 0.5)
    local boost = (ext.powerBoost == true)
    local label = boost
        and string.format("EXTRACT %d%% +PWR", pct)
        or string.format("EXTRACT %d%%", pct)
    local r, g, b
    if (boost and pct >= 80) or pct >= 90 then
        r, g, b = 0.24, 0.90, 0.56
    elseif boost or pct >= 50 then
        r, g, b = 0.34, 0.86, 0.98
    else
        r, g, b = 0.98, 0.76, 0.26
    end
    return { text = label, r = r, g = g, b = b, pct = pct, boost = boost }
end

local function alertText(alert, tm, font, maxW)
    local raw = "PERIMETER ALARM"
    if type(alert) == "string" and alert ~= "" then
        raw = alert
    elseif type(alert) == "table" then
        local m = alert.message or alert.text
        if type(m) == "string" and m ~= "" then
            if string.find(string.upper(m), "PERIMETER ALARM", 1, true) then
                raw = m
            else
                raw = "PERIMETER ALARM: " .. m
            end
        end
    end
    local limitW = tonumber(maxW)
    if limitW and limitW > 20 then
        return truncateWordEllipsis(tm, font, raw, limitW)
    end
    return truncateWordEllipsis(tm, font, raw, 448)
end

function HUD.formatAlertText(alert, maxW, tm, font)
    return alertText(alert, tm, font, maxW)
end

function HUD.getStatusLine(playerObj)
    local p = playerObj or getLocalPlayer()
    if not p or type(p.getX) ~= "function" or not KL.Infrastructure then
        return nil
    end
    local okX, px = pcall(function() return p:getX() end)
    local okY, py = pcall(function() return p:getY() end)
    if not okX or not okY then
        return nil
    end
    local sid = KL.Infrastructure.getSectorIdForCoords(px, py)
    local sec = sid and KL.Infrastructure.getSector(sid) or nil
    local secName = sec and tostring(sec.name or sid) or "Outskirts"
    local pwrLabel = getPowerState(sec)
    local wtrLabel = getWaterState(sec)
    local band = (sid and KL.HordeDirector and type(KL.HordeDirector.getSectorThreatBand) == "function")
        and tostring(KL.HordeDirector.getSectorThreatBand(sid))
        or "QUIET"

    local line = string.format("%s | PWR:%s | WTR:%s | %s", secName, pwrLabel, wtrLabel, band)
    local escortName, distressCount = getHudExtras(p)

    local baseBadge = getBaseGridInfo(sid, p)
    if baseBadge then
        line = line .. " | " .. baseBadge
    end
    local extInfo = getExtractionInfo()
    if extInfo then
        local pct = math.floor(KL.Util.clamp(tonumber(extInfo.readinessPct) or 0, 0, 100) + 0.5)
        line = line .. " | EXTRACT:" .. tostring(pct) .. "%"
    end
    if escortName then
        line = line .. " | ESCORT:" .. escortName
    end
    if distressCount > 0 then
        line = line .. " | SOS:" .. tostring(distressCount)
    end

    return line, sec, band
end

local function buildPrimaryPills(sec, band, baseBadge, extPill, escortName, distressCount)
    local pwrLabel, pr, pg, pb = getPowerState(sec)
    local wtrLabel, wr, wg, wb = getWaterState(sec)
    local tr, tg, tb = threatColor(band)
    local pills = {
        { text = "PWR " .. pwrLabel, r = pr, g = pg, b = pb },
        { text = "WTR " .. wtrLabel, r = wr, g = wg, b = wb },
        { text = band,               r = tr, g = tg, b = tb },
    }
    if baseBadge then
        if baseBadge == "BASTION" then
            pills[#pills + 1] = { text = baseBadge, r = 0.98, g = 0.84, b = 0.34 }
        else
            pills[#pills + 1] = { text = baseBadge, r = 0.38, g = 0.84, b = 0.98 }
        end
    end
    if extPill then
        pills[#pills + 1] = extPill
    end
    if escortName then
        pills[#pills + 1] = { text = "ESCORT " .. escortName, r = 0.32, g = 0.92, b = 0.64, trimPriority = 1 }
    end
    if distressCount > 0 then
        pills[#pills + 1] = { text = "SOS " .. tostring(distressCount), r = 1.0, g = 0.72, b = 0.24 }
    end
    return pills, pr, pg, pb
end

local function buildAlertPills(tm, font, baseAlert, activeRaid, activeEvent, maxContentW, sw, pillPadX, pillGap)
    local rawAlerts = {}
    if baseAlert then
        rawAlerts[#rawAlerts + 1] = {
            kind = "ALARM",
            raw = baseAlert,
            r = 1.0, g = 0.42, b = 0.24,
        }
    end
    if activeRaid then
        local rName = tostring(activeRaid.attackerName or "Hostiles")
        local rPhase = tostring(activeRaid.phase or "ACTIVE")
        rawAlerts[#rawAlerts + 1] = {
            kind = "TEXT",
            raw = string.format("RAID [%s] %s %d/%d",
                rPhase, rName, tonumber(activeRaid.kills) or 0, tonumber(activeRaid.requiredKills) or 6),
            r = 1.0, g = 0.36, b = 0.30,
        }
    end
    if activeEvent then
        local evName = tostring(activeEvent.label or activeEvent.name or activeEvent.kind or "Grid Event")
        local evRem = tonumber(activeEvent.remainingHours) or 0
        rawAlerts[#rawAlerts + 1] = {
            kind = "TEXT",
            raw = string.format("EVENT %s (%.1fh)", evName, evRem),
            r = 0.98, g = 0.82, b = 0.30,
        }
    end

    local alerts = {}
    local count = #rawAlerts
    if count == 0 then
        return alerts
    end
    local perAlertBudget = math.max(180, math.floor((maxContentW - pillGap * (count - 1)) / count) - pillPadX)
    if count == 1 then
        local singleCap = math.max(360, math.floor((tonumber(sw) or 1280) * 0.54))
        perAlertBudget = math.min(perAlertBudget, singleCap)
    end
    for i = 1, count do
        local item = rawAlerts[i]
        local txt
        if item.kind == "ALARM" then
            txt = alertText(item.raw, tm, font, perAlertBudget)
        else
            txt = truncateWordEllipsis(tm, font, item.raw, perAlertBudget)
        end
        alerts[#alerts + 1] = {
            text = txt,
            r = item.r, g = item.g, b = item.b,
            w = math.floor(measureText(tm, font, txt) + pillPadX),
        }
    end
    return alerts
end

local function fitPrimaryRow(tm, font, secName, pills, maxContentW, divGap, pillPadX, pillGap)
    local dispSec = secName
    local secW = math.floor(measureText(tm, font, dispSec))
    local function measureTotal()
        local total = secW + divGap
        for i = 1, #pills do
            pills[i].w = math.floor(measureText(tm, font, pills[i].text) + pillPadX)
            total = total + pills[i].w
            if i < #pills then
                total = total + pillGap
            end
        end
        return total
    end
    local rowW = measureTotal()
    if rowW > maxContentW then
        -- Trim escort name pill first if present
        for i = 1, #pills do
            if pills[i].trimPriority == 1 and rowW > maxContentW then
                local over = rowW - maxContentW
                local targetTextW = math.max(70, (pills[i].w - pillPadX) - over)
                pills[i].text = truncateWordEllipsis(tm, font, pills[i].text, targetTextW)
                rowW = measureTotal()
            end
        end
    end
    if rowW > maxContentW then
        local over = rowW - maxContentW
        local targetSecW = math.max(64, secW - over)
        dispSec = truncateWordEllipsis(tm, font, dispSec, targetSecW)
        secW = math.floor(measureText(tm, font, dispSec))
        rowW = measureTotal()
    end
    return dispSec, secW, rowW
end

function HUD.draw()
    if not KL.DebugFlags or not KL.DebugFlags.showSectorHUD then
        return false
    end
    local tm = (type(getTextManager) == "function") and getTextManager() or nil
    if not tm or type(tm.DrawString) ~= "function" then
        return false
    end
    local player = getLocalPlayer()
    if not player then
        return false
    end

    local line, sec, band = HUD.getStatusLine(player)
    if not line then
        return false
    end

    local sw = getViewportSizeSafe()
    local font = UIFont and UIFont.Small or nil
    local barX = (sw >= 2200) and 82 or 74
    local barY = 26
    if KL.DebugFlags.showEnclaveOverlay then
        barY = 46
    end

    local secName = sec and tostring(sec.name or "Sector") or "Outskirts"
    local escortName, distressCount, activeRaid, activeEvent = getHudExtras(player)
    local baseBadge, baseAlert = getBaseGridInfo(getPlayerSectorId(player), player)
    local extPill = buildExtractionPill(getExtractionInfo())
    local pills, pr, pg, pb = buildPrimaryPills(sec, band, baseBadge, extPill, escortName, distressCount)

    local textH = measureTextH(tm, font, "Ag")
    local pillH = math.max(18, textH + 4)
    local pillPadX = (sw >= 2200) and 14 or 12
    local pillGap = (sw >= 2200) and 7 or 6
    local padL = 11
    local padR = 9
    local padY = 4
    local divGap = 14

    local maxHudW = math.max(420, math.min(math.floor(sw * 0.86), sw - barX - 20))
    local maxContentW = math.max(360, maxHudW - padL - padR)

    local dispSec, secW, row1W = fitPrimaryRow(tm, font, secName, pills, maxContentW, divGap, pillPadX, pillGap)
    local alerts = buildAlertPills(tm, font, baseAlert, activeRaid, activeEvent, maxContentW, sw, pillPadX, pillGap)

    local hasAlerts = (#alerts > 0)
    local row2W = 0
    for i = 1, #alerts do
        row2W = row2W + alerts[i].w
        if i < #alerts then
            row2W = row2W + pillGap
        end
    end

    local contentW = math.min(maxContentW, math.max(row1W, row2W))
    local totalW = padL + contentW + padR
    local row1H = pillH + padY * 2
    local row2H = hasAlerts and (pillH + padY * 2 + 1) or 0
    local totalH = row1H + row2H

    local ar, ag, ab = pr, pg, pb
    if activeRaid or baseAlert or band == "WAVE ACTIVE" or band == "WAVE INBOUND" then
        ar, ag, ab = 0.98, 0.34, 0.28
    elseif activeEvent or band == "HIGH ACTIVITY" then
        ar, ag, ab = 0.98, 0.78, 0.26
    elseif extPill then
        ar, ag, ab = extPill.r, extPill.g, extPill.b
    end

    local tex = getWhiteTextureSafe()
    local drewBg = false
    if tex then
        drewBg = drawRectSafe(tex, barX, barY, totalW, totalH, 0.047, 0.063, 0.082, 0.85)
        if drewBg then
            drawBorderSafe(tex, barX, barY, totalW, totalH, 0.22, 0.34, 0.42, 0.86)
            drawRectSafe(tex, barX + 3, barY + 1, math.max(0, totalW - 4), 1, 0.70, 0.88, 0.96, 0.14)
            drawRectSafe(tex, barX, barY, 3, totalH, ar, ag, ab, 0.96)
            if hasAlerts then
                drawRectSafe(tex, barX + 6, barY + row1H, math.max(0, totalW - 12), 1, 0.26, 0.38, 0.46, 0.55)
            end
        end
    end

    local ok = pcall(function()
        local cx = barX + padL
        local py = barY + padY
        local secTy = py + math.floor((pillH - textH) * 0.5)
        if secTy < py then
            secTy = py
        end

        if not drewBg then
            tm:DrawString(font, cx - 1, secTy + 1, dispSec, 0.0, 0.0, 0.0, 0.72)
        end
        tm:DrawString(font, cx + 1, secTy + 1, dispSec, 0.0, 0.0, 0.0, 0.90)
        tm:DrawString(font, cx, secTy, dispSec, 0.94, 0.96, 0.98, 0.99)
        cx = cx + secW

        if drewBg and tex then
            drawRectSafe(tex, cx + 6, py + 2, 1, math.max(8, pillH - 4), 0.30, 0.44, 0.52, 0.65)
        end
        cx = cx + divGap

        for i = 1, #pills do
            local p = pills[i]
            drawMiniPill(tm, tex, font, p.text, cx, py, p.w, pillH, p.r, p.g, p.b, drewBg)
            cx = cx + p.w + pillGap
        end

        if hasAlerts then
            local ax = barX + padL
            local ay = barY + row1H + padY + 1
            for i = 1, #alerts do
                local al = alerts[i]
                drawMiniPill(tm, tex, font, al.text, ax, ay, al.w, pillH, al.r, al.g, al.b, drewBg)
                ax = ax + al.w + pillGap
            end
        end
    end)
    return ok
end

function HUD.toggle()
    KL.DebugFlags = KL.DebugFlags or {}
    KL.DebugFlags.showSectorHUD = not (KL.DebugFlags.showSectorHUD == true)
    KL.Log.info("HUD", "Sector HUD -> " .. tostring(KL.DebugFlags.showSectorHUD))
    return KL.DebugFlags.showSectorHUD
end

return HUD
