-- KL_ClientMain.lua
-- Client startup sync, player weapon-noise reporting, overhead survivor
-- nameplates, de-overlapped AI Visualizer cards, Base Grid world pills,
-- and Horde Migration overlays.

require "KL_Core"
require "KL_Factions"
require "KL_Radio"
require "KL_Infrastructure"
require "KL_WorldProps"
require "KL_HordeDirector"
require "KL_NPC_Dialogue"
require "KL_NPC_Brain"
require "KL_Raids"
require "KL_VehicleGrid"
require "KL_EnclaveWorld"
require "KL_MultiplayerSync"
pcall(require, "KL_SurvivorVisuals")
pcall(require, "KL_BaseGrid")
pcall(require, "KL_AI_Tactics")
require "KL_TimedActions"
pcall(require, "KL_UI_Theme")
pcall(require, "KL_UI_Gamepad")
require "KL_UI_HUD"
require "KL_UI_TradeWindow"
require "KL_UI_StationTerminal"

local KL = KnoxLegacy
KL.ClientMain = KL.ClientMain or {}
local _lastSectorPower = {}
local _lastRadioHour = -1
local _modelRefreshFrame = {}
KL.ClientRenderStats = KL.ClientRenderStats or {
    lastRendered = 0,
    totalRendered = 0,
    frames = 0,
}

local ROLE_LABELS = {
    guard = "Guard",
    engineer = "Engineer",
    scout = "Scout",
    trader = "Trader",
    scavenger = "Scavenger",
}

local NODE_LABELS = {
    JUNCTION_BOX     = { text = "Jct Box",    r = 0.34, g = 0.90, b = 0.58 },
    FLOODLIGHT_TOWER = { text = "Floodlight", r = 0.98, g = 0.88, b = 0.44 },
    PERIMETER_ALARM  = { text = "Alarm",      r = 1.00, g = 0.50, b = 0.28 },
    SUPPLY_BEACON    = { text = "Beacon",     r = 0.38, g = 0.86, b = 0.98 },
    AUTO_TURRET      = { text = "Turret",     r = 1.00, g = 0.68, b = 0.26 },
    WATER_PURIFIER   = { text = "Purifier",   r = 0.36, g = 0.86, b = 0.98 },
}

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

local function readXY(obj)
    if not obj or type(obj.getX) ~= "function" or type(obj.getY) ~= "function" then
        return nil, nil
    end
    local okX, x = pcall(function() return obj:getX() end)
    local okY, y = pcall(function() return obj:getY() end)
    if okX and okY and type(x) == "number" and type(y) == "number" then
        return x, y
    end
    return nil, nil
end

local function readZ(obj)
    if obj and type(obj.getZ) == "function" then
        local ok, z = pcall(function() return obj:getZ() end)
        if ok and type(z) == "number" then
            return z
        end
    end
    return 0
end

local function worldToScreen(wx, wy, wz)
    if type(isoToScreenX) ~= "function" or type(isoToScreenY) ~= "function" then
        return nil, nil
    end
    local okX, sx = pcall(isoToScreenX, 0, wx, wy, wz or 0)
    local okY, sy = pcall(isoToScreenY, 0, wx, wy, wz or 0)
    if okX and okY and type(sx) == "number" and type(sy) == "number" then
        return sx, sy
    end
    return nil, nil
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

local function drawWorldRectSafe(tex, x, y, w, h, r, g, b, a)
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

local function drawWorldBorderSafe(tex, x, y, w, h, r, g, b, a)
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
    if not drawWorldRectSafe(tex, bx, by, bw, 1, r, g, b, a) then
        return false
    end
    drawWorldRectSafe(tex, bx, by + bh - 1, bw, 1, r, g, b, a)
    drawWorldRectSafe(tex, bx, by + 1, 1, bh - 2, r, g, b, a)
    drawWorldRectSafe(tex, bx + bw - 1, by + 1, 1, bh - 2, r, g, b, a)
    return true
end

local function measureTextXSafe(tm, font, text)
    local s = tostring(text or "")
    if tm and type(tm.MeasureStringX) == "function" then
        local ok, w = pcall(function() return tm:MeasureStringX(font, s) end)
        if ok and type(w) == "number" and (#s == 0 or w > 0) then
            return w
        end
    end
    local T = getTheme()
    if T and type(T.measureTextX) == "function" then
        return T.measureTextX(font, s)
    end
    return #s * 7
end

local function measureTextYSafe(tm, font, text)
    if tm and type(tm.MeasureStringY) == "function" then
        local ok, h = pcall(function() return tm:MeasureStringY(font, text or "Ag") end)
        if ok and type(h) == "number" and h >= 10 and h <= 24 then
            return h
        end
    end
    return 14
end

local function truncateTextSafe(tm, font, text, maxW)
    local s = tostring(text or "")
    if #s == 0 or maxW <= 20 then
        return ""
    end
    local T = getTheme()
    if T and type(T.truncateToWidth) == "function" then
        return T.truncateToWidth(font, s, maxW)
    end
    if measureTextXSafe(tm, font, s) <= maxW then
        return s
    end
    local maxChars = math.max(4, math.floor(maxW / 7))
    if #s <= maxChars then
        return s
    end
    return string.sub(s, 1, maxChars - 3) .. "..."
end

local function drawWorldPillSafe(tm, tex, font, text, cx, y, r, g, b, accentRgb, alpha, centered)
    local T = getTheme()
    if T and type(T.drawWorldPill) == "function" then
        return T.drawWorldPill(tm, tex, font, text, cx, y, r, g, b, accentRgb, alpha, centered)
    end
    local label = tostring(text or "")
    local a = tonumber(alpha) or 0.96
    local tw = measureTextXSafe(tm, font, label)
    local th = measureTextYSafe(tm, font, label)
    local padL = accentRgb and 9 or 7
    local padR = 7
    local padY = 3
    local boxW = math.floor(tw + padL + padR)
    local boxH = math.floor(th + padY * 2)
    local boxX = (centered ~= false) and math.floor(cx - boxW * 0.5) or math.floor(cx)
    local boxY = math.floor(y)

    local drewBg = false
    if tex then
        drewBg = drawWorldRectSafe(tex, boxX, boxY, boxW, boxH, 0.047, 0.063, 0.082, 0.82 * a)
        if drewBg then
            drawWorldBorderSafe(tex, boxX, boxY, boxW, boxH, 0.23, 0.36, 0.44, 0.84 * a)
            if type(accentRgb) == "table" then
                local ar = tonumber(accentRgb.r or accentRgb[1]) or r
                local ag = tonumber(accentRgb.g or accentRgb[2]) or g
                local ab = tonumber(accentRgb.b or accentRgb[3]) or b
                drawWorldRectSafe(tex, boxX, boxY, 2, boxH, ar, ag, ab, 0.96 * a)
            end
        end
    end
    if tm and type(tm.DrawString) == "function" then
        local tx = boxX + padL
        local ty = boxY + padY
        pcall(function()
            if not drewBg then
                tm:DrawString(font, tx - 1, ty + 1, label, 0.0, 0.0, 0.0, 0.72 * a)
            end
            tm:DrawString(font, tx + 1, ty + 1, label, 0.0, 0.0, 0.0, 0.88 * a)
            tm:DrawString(font, tx, ty, label, r, g, b, 0.98 * a)
        end)
    end
    return boxX, boxY, boxW, boxH
end

local function measureWorldPillBox(tm, font, text, hasAccent)
    local tw = measureTextXSafe(tm, font, text)
    local th = measureTextYSafe(tm, font, text)
    local padL = hasAccent and 9 or 7
    local padR = 7
    local padY = 3
    return math.floor(tw + padL + padR), math.floor(th + padY * 2)
end

local function formatTopScores(scores, maxCount)
    if type(scores) ~= "table" then
        return ""
    end
    local pairsList = {}
    for k, v in pairs(scores) do
        pairsList[#pairsList + 1] = { k = tostring(k), v = tonumber(v) or 0 }
    end
    table.sort(pairsList, function(a, b)
        if a.v ~= b.v then
            return a.v > b.v
        end
        return a.k < b.k
    end)
    local limit = tonumber(maxCount) or 2
    local out = {}
    for i = 1, math.min(limit, #pairsList) do
        out[#out + 1] = string.format("%s:%.2f", pairsList[i].k, pairsList[i].v)
    end
    return table.concat(out, " ")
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

local function postureRGB(posture)
    local T = getTheme()
    if T and type(T.postureColor) == "function" then
        return T.postureColor(posture)
    end
    local p = string.upper(tostring(posture or "CALM"))
    if p == "RETREATING" then
        return 0.98, 0.32, 0.48
    elseif p == "ENGAGED" then
        return 1.0, 0.46, 0.24
    elseif p == "ALERT" then
        return 0.98, 0.82, 0.28
    end
    return 0.36, 0.88, 0.74
end

local function tierRGB(tier)
    local T = getTheme()
    if T and type(T.tierColor) == "function" then
        return T.tierColor(tier)
    end
    local t = string.upper(tostring(tier or "NEUTRAL"))
    if t == "ALLIED" then
        return 0.24, 0.90, 0.56
    elseif t == "FRIENDLY" then
        return 0.50, 0.88, 0.44
    elseif t == "NEUTRAL" then
        return 0.64, 0.72, 0.78
    elseif t == "WARY" then
        return 0.96, 0.64, 0.26
    end
    return 0.96, 0.34, 0.30
end

local function getCachedSquadBoard(enclaveId, boardCache)
    if enclaveId == nil then
        return nil
    end
    local cached = boardCache[enclaveId]
    if cached ~= nil then
        return (cached ~= false) and cached or nil
    end
    local board = nil
    if KL.AITactics and type(KL.AITactics.getSquadBoard) == "function" then
        local ok, b = pcall(KL.AITactics.getSquadBoard, enclaveId)
        if ok and type(b) == "table" then
            board = b
        end
    end
    boardCache[enclaveId] = board or false
    return board
end

local function getCachedMemTags(enc, playerId, memCache)
    if not enc or enc.id == nil then
        return ""
    end
    local cached = memCache[enc.id]
    if cached ~= nil then
        return cached
    end
    local tag = ""
    if KL.AITactics and type(KL.AITactics.getMemorySummary) == "function" then
        local ok, mem = pcall(KL.AITactics.getMemorySummary, enc, playerId)
        if ok and type(mem) == "table" then
            local parts = {}
            if (tonumber(mem.gratitude) or 0) >= 0.25 then
                parts[#parts + 1] = "GRAT+"
            end
            if (tonumber(mem.suspicion) or 0) >= 0.25 then
                parts[#parts + 1] = "SUSP+"
            end
            tag = table.concat(parts, " ")
        end
    end
    memCache[enc.id] = tag
    return tag
end

local function trimCompact(s, maxLen)
    local txt = tostring(s or "")
    if #txt <= maxLen then
        return txt
    end
    return string.sub(txt, 1, math.max(1, maxLen - 3)) .. "..."
end

-------------------------------------------------------------------------------
-- Screen-space collision de-overlapping for world pills & cards
-------------------------------------------------------------------------------
local function findRectCollision(placedRects, x, y, w, h, pad)
    for i = 1, #placedRects do
        local r = placedRects[i]
        if x < (r.x + r.w + pad) and (x + w + pad) > r.x
            and y < (r.y + r.h + pad) and (y + h + pad) > r.y then
            return r
        end
    end
    return nil
end

local function placeRectAvoiding(placedRects, rx, ry, rw, rh, opts)
    local pad = (opts and opts.pad) or 4
    local minY = (opts and opts.minY) or 76
    local maxShiftUp = (opts and opts.maxShiftUp) or 140
    local maxShiftDown = (opts and opts.maxShiftDown) or 64

    local baseX = math.floor(rx)
    local baseY = math.floor(ry)
    if baseY < minY then
        baseY = minY
    end

    local fx, fy = baseX, baseY
    local hit = findRectCollision(placedRects, fx, fy, rw, rh, pad)

    if hit then
        -- 1. Stack cleanly upward above colliding cards/pills
        local candY = fy
        local resolved = false
        for _ = 1, 14 do
            local h2 = findRectCollision(placedRects, baseX, candY, rw, rh, pad)
            if not h2 then
                fx, fy = baseX, candY
                resolved = true
                break
            end
            local nextY = math.floor(h2.y - rh - pad)
            if (baseY - nextY) > maxShiftUp or nextY < minY then
                break
            end
            candY = nextY
        end

        -- 2. If headroom exhausted, try modest downward shift
        if not resolved then
            candY = math.floor(hit.y + hit.h + pad)
            for _ = 1, 8 do
                if (candY - baseY) > maxShiftDown then
                    break
                end
                local h2 = findRectCollision(placedRects, baseX, candY, rw, rh, pad)
                if not h2 then
                    fx, fy = baseX, candY
                    resolved = true
                    break
                end
                candY = math.floor(h2.y + h2.h + pad)
            end
        end

        -- 3. Fallback horizontal nudge on tight clusters
        if not resolved then
            local sideStep = math.floor(rw * 0.55) + pad + 6
            local offsets = {
                { dx = sideStep,  dy = 0 },
                { dx = -sideStep, dy = 0 },
                { dx = sideStep,  dy = -(rh + pad) },
                { dx = -sideStep, dy = -(rh + pad) },
            }
            for i = 1, #offsets do
                local cx = baseX + offsets[i].dx
                local cy = math.max(minY, baseY + offsets[i].dy)
                if not findRectCollision(placedRects, cx, cy, rw, rh, pad) then
                    fx, fy = cx, cy
                    resolved = true
                    break
                end
            end
        end

        -- 4. Final bounded clamp if screen neighborhood is completely saturated
        if not resolved then
            fy = math.max(minY, baseY - math.min(maxShiftUp, rh + pad))
        end
    end

    placedRects[#placedRects + 1] = { x = fx, y = fy, w = rw, h = rh }
    return fx, fy, (fx ~= baseX or fy ~= baseY)
end

local function forEachListEntry(list, limit, fn)
    if not list or type(list.size) ~= "function" or type(list.get) ~= "function" then
        return
    end
    local okSz, total = pcall(function() return list:size() end)
    if not okSz or type(total) ~= "number" then
        return
    end
    local cap = (type(limit) == "number" and limit > 0) and math.min(total, limit) or total
    for i = 0, cap - 1 do
        local okE, entry = pcall(function() return list:get(i) end)
        if okE and entry then
            fn(entry)
        end
    end
end

local function isZombieObj(obj)
    if not obj then
        return false
    end
    if type(instanceof) == "function" then
        local ok, res = pcall(instanceof, obj, "IsoZombie")
        if ok and res == true then
            return true
        end
    end
    if type(obj.isZombie) == "function" then
        local okZ, iz = pcall(function() return obj:isZombie() end)
        if okZ and iz == true then
            return true
        end
    end
    if type(obj.getObjectName) == "function" then
        local okN, nm = pcall(function() return obj:getObjectName() end)
        if okN and nm == "Zombie" then
            return true
        end
    end
    return false
end

local function getActorIdentity(actor)
    if type(actor.getOnlineID) == "function" then
        local ok, id = pcall(function() return actor:getOnlineID() end)
        if ok and type(id) == "number" and id >= 0 then
            return "O" .. tostring(id)
        end
    end
    return tostring(actor)
end

local function resolveRoleLabel(agent, tier)
    local roleKey = agent and agent.role and string.lower(tostring(agent.role)) or nil
    if roleKey and ROLE_LABELS[roleKey] then
        return ROLE_LABELS[roleKey]
    end
    if tier == "ALLIED" then
        return "Ally"
    end
    return "Scavenger"
end

-- Collects living materialized survivor nameplate entries for unified
-- de-overlapped rendering.
local function collectMaterializedEntries(px, py, playerId, agents, enclaves, showAll)
    local entries = {}
    local byAgentId = {}
    local seen = {}
    if type(getCell) ~= "function" then
        return entries, byAgentId
    end
    local okCell, cell = pcall(getCell)
    if not okCell or not cell then
        return entries, byAgentId
    end

    local localPlayer = getLocalPlayer()
    local maxDist = showAll and 140 or 32

    local function handleActor(actor)
        if actor == localPlayer or type(actor.getModData) ~= "function" then
            return
        end
        if isZombieObj(actor) then
            return
        end
        if type(actor.isDead) == "function" then
            local okD, dead = pcall(function() return actor:isDead() end)
            if okD and dead == true then
                return
            end
        end
        if not showAll then
            local visible = true
            if type(actor.getAlpha) == "function" then
                local okA, a = pcall(function() return actor:getAlpha(0) end)
                if okA and type(a) == "number" and a < 0.25 then
                    visible = false
                end
            end
            if visible and type(actor.getCurrentSquare) == "function" then
                local okSq, sq = pcall(function() return actor:getCurrentSquare() end)
                if okSq and sq and type(sq.isCanSee) == "function" then
                    local okSee, see = pcall(function() return sq:isCanSee(0) end)
                    if okSee and see == false then
                        visible = false
                    end
                end
            end
            if not visible then
                return
            end
        end
        local okMd, md = pcall(function() return actor:getModData() end)
        if not okMd or type(md) ~= "table" then
            return
        end
        local isRaider = md.KL_IsRaider == true
        local isReinforce = md.KL_ReinforceId ~= nil
        local isCaravan = md.KL_CaravanId ~= nil
        local agentId = md.KL_AgentId
        if not (isRaider or isReinforce or isCaravan or agentId ~= nil) then
            return
        end

        local key
        if agentId ~= nil then
            key = "A:" .. tostring(agentId)
        elseif isCaravan then
            key = "C:" .. tostring(md.KL_CaravanId)
        else
            key = "E:" .. getActorIdentity(actor)
        end
        if seen[key] then
            return
        end
        seen[key] = true

        local ax, ay = readXY(actor)
        if not ax then
            return
        end
        local dist = KL.Util.dist2D(px, py, ax, ay)
        if dist > maxDist then
            return
        end
        local sx, sy = worldToScreen(ax, ay, readZ(actor))
        if not sx or not sy then
            return
        end

        local entry = {
            key = key,
            agentId = agentId,
            actor = actor,
            animKey = (agentId ~= nil) and ("agent:" .. tostring(agentId)) or md.KL_SlotKey or actor,
            slotKey = md.KL_SlotKey,
            sx = sx,
            sy = sy,
            dist = dist,
            isVisualizer = false,
            isReloading = false,
            isOutOfAmmo = false,
        }

        if isRaider then
            entry.label = "Raider"
            entry.r, entry.g, entry.b = 1.0, 0.42, 0.38
            entry.accent = { 0.98, 0.30, 0.26 }
        elseif isReinforce then
            entry.label = "Allied Reinforcements"
            entry.r, entry.g, entry.b = 0.46, 0.96, 0.66
            entry.accent = { 0.24, 0.90, 0.56 }
        elseif isCaravan then
            entry.label = "Trade Caravan"
            entry.r, entry.g, entry.b = 0.48, 0.90, 1.0
            entry.accent = { 0.36, 0.84, 0.98 }
        else
            local agent = agents[agentId]
            if agent and agent.dead == true then
                return
            end
            local enc = agent and enclaves[agent.enclaveId] or nil
            local tier = (enc and KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function")
                and KL.NPCBrain.getRelationTier(enc, playerId) or "NEUTRAL"
            local tr, tg, tb = tierRGB(tier)
            local name = agent and tostring(agent.name) or "Survivor"
            local roleLabel = resolveRoleLabel(agent, tier)
            entry.agent = agent
            entry.enc = enc
            entry.tier = tier
            entry.label = name .. "  " .. roleLabel
            entry.r, entry.g, entry.b = 0.93, 0.96, 0.97
            if tier == "HOSTILE" then
                entry.r, entry.g, entry.b = 1.0, 0.54, 0.48
            elseif tier == "ALLIED" or tier == "FRIENDLY" then
                entry.r, entry.g, entry.b = 0.78, 0.98, 0.84
            end
            entry.accent = { tr, tg, tb }
            if agent and agent.outOfAmmo == true then
                entry.isOutOfAmmo = true
            end
            if agentId ~= nil then
                byAgentId[agentId] = entry
            end
        end

        if KL.EnclaveWorld then
            if type(KL.EnclaveWorld.getActiveCombatAnim) == "function" then
                local okAnim, rec = pcall(KL.EnclaveWorld.getActiveCombatAnim, entry.animKey)
                if not (okAnim and type(rec) == "table") and agentId ~= nil then
                    okAnim, rec = pcall(KL.EnclaveWorld.getActiveCombatAnim, agentId)
                end
                if okAnim and type(rec) == "table" and rec.kind == "RELOAD" then
                    entry.isReloading = true
                end
            end
            if not entry.isOutOfAmmo and entry.slotKey ~= nil
                and type(KL.EnclaveWorld.getSlotAmmo) == "function" then
                local okS, slot = pcall(KL.EnclaveWorld.getSlotAmmo, entry.slotKey)
                if okS and type(slot) == "table" and slot.outOfAmmo == true then
                    entry.isOutOfAmmo = true
                end
            end
        end

        entries[#entries + 1] = entry
    end

    if KL.EnclaveWorld and type(KL.EnclaveWorld.getActiveLivingActors) == "function" then
        local okA, living = pcall(KL.EnclaveWorld.getActiveLivingActors)
        if okA and type(living) == "table" then
            for i = 1, #living do
                pcall(handleActor, living[i])
            end
        end
    end
    if type(cell.getObjectListForLua) == "function" then
        local okO, oList = pcall(function() return cell:getObjectListForLua() end)
        if okO and oList then
            forEachListEntry(oList, nil, function(e) pcall(handleActor, e) end)
        end
    elseif type(cell.getObjectList) == "function" then
        local okO, oList = pcall(function() return cell:getObjectList() end)
        if okO and oList and type(oList.get) == "function" then
            forEachListEntry(oList, nil, function(e) pcall(handleActor, e) end)
        end
    end
    if type(cell.getSurvivorList) == "function" then
        local okS, sList = pcall(function() return cell:getSurvivorList() end)
        if okS and sList then
            forEachListEntry(sList, nil, function(e) pcall(handleActor, e) end)
        end
    end

    return entries, byAgentId
end

local function drawVisualizerCard(tm, tex, font, entry, playerId, boardCache, memCache, placedRects)
    local a = entry.agent
    local enc = entry.enc
    if not a then
        return
    end
    local tier = entry.tier or ((enc and KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function")
        and KL.NPCBrain.getRelationTier(enc, playerId) or "NEUTRAL")
    local tr, tg, tb = tierRGB(tier)

    -- Resolve AI 3.0 tactical role, squad posture, morale %, memory tags
    local tRole = a.tacticalRole
    local board = getCachedSquadBoard(a.enclaveId, boardCache)
    if KL.AITactics and type(KL.AITactics.getAgentTacticalRole) == "function" then
        local okR, rVal, bVal = pcall(KL.AITactics.getAgentTacticalRole, a, enc)
        if okR then
            if type(rVal) == "string" and rVal ~= "" then
                tRole = rVal
            end
            if type(bVal) == "table" then
                board = bVal
                if a.enclaveId ~= nil then
                    boardCache[a.enclaveId] = bVal
                end
            end
        end
    end
    if not tRole and board and type(board.roleAssignments) == "table" then
        tRole = board.roleAssignments[a.id]
    end

    local posture = (board and board.posture) or nil
    local moralePct = toMoralePercent(board and board.squadMorale)
    if moralePct == nil and type(a.needs) == "table" then
        moralePct = toMoralePercent(a.needs.morale)
    end
    local memTags = getCachedMemTags(enc, playerId, memCache)

    local archShort = ""
    if enc then
        if KL.NPCBrain and type(KL.NPCBrain.getArchetypeLabel) == "function" then
            local okL, lbl = pcall(KL.NPCBrain.getArchetypeLabel, enc)
            if okL and type(lbl) == "string" and lbl ~= "" then
                archShort = trimCompact(lbl, 14)
            end
        elseif enc.archetype then
            archShort = trimCompact(tostring(enc.archetype), 14)
        end
    end

    local maxTextW = 246
    local lines = {}

    -- Line 1 (Header): Name, Role, Archetype / Standing
    local roleLbl = resolveRoleLabel(a, tier)
    local headStr
    if archShort ~= "" then
        headStr = string.format("%s  %s | %s [%s]", tostring(a.name or "Survivor"), roleLbl, archShort, tier)
    else
        headStr = string.format("%s  %s [%s]", tostring(a.name or "Survivor"), roleLbl, tier)
    end
    lines[#lines + 1] = {
        text = truncateTextSafe(tm, font, headStr, maxTextW),
        r = tr, g = tg, b = tb,
        isHeader = true,
    }

    -- Line 2 (Squad / Tactical): Role, Posture, Morale, Memory tags
    local tacParts = {}
    if tRole and tRole ~= "" then
        tacParts[#tacParts + 1] = tostring(tRole)
    end
    if posture and posture ~= "" then
        tacParts[#tacParts + 1] = tostring(posture)
    end
    if moralePct ~= nil then
        tacParts[#tacParts + 1] = string.format("M:%d%%", moralePct)
    end
    if memTags ~= "" then
        tacParts[#tacParts + 1] = memTags
    end
    if #tacParts > 0 then
        local pr, pg, pb = postureRGB(posture)
        lines[#lines + 1] = {
            text = truncateTextSafe(tm, font, table.concat(tacParts, "  "), maxTextW),
            r = pr, g = pg, b = pb,
        }
    end

    -- Line 3 (Behavior / Utility Top 2): BT node + top 2 utility scores
    local top2 = formatTopScores(a.lastScores, 2)
    local btStr = tostring(a.btNode or a.state or "Idle")
    if top2 ~= "" then
        btStr = btStr .. " | " .. top2
    end
    lines[#lines + 1] = {
        text = truncateTextSafe(tm, font, btStr, maxTextW),
        r = 0.76, g = 0.90, b = 0.98,
    }

    -- Line 4 (Intent / Target vector)
    local vx = math.floor((a.targetX or a.x) - a.x)
    local vy = math.floor((a.targetY or a.y) - a.y)
    local intent = (type(a.tacticalIntent) == "string" and a.tacticalIntent ~= "") and a.tacticalIntent or nil
    local reason = (type(a.tacticalReason) == "string" and a.tacticalReason ~= "") and a.tacticalReason
        or (board and type(board.roleReasons) == "table" and board.roleReasons[a.id]) or nil
    local vecStr
    if intent and reason then
        vecStr = string.format("%s (%s) -> (%+d,%+d)", trimCompact(intent, 14), trimCompact(reason, 16), vx, vy)
    elseif intent then
        vecStr = string.format("%s -> (%+d,%+d)", trimCompact(intent, 20), vx, vy)
    elseif reason then
        vecStr = string.format("%s -> (%+d,%+d)", trimCompact(reason, 20), vx, vy)
    else
        vecStr = string.format("Target -> (%+d,%+d)", vx, vy)
    end
    lines[#lines + 1] = {
        text = truncateTextSafe(tm, font, vecStr, maxTextW),
        r = 0.98, g = 0.84, b = 0.36,
    }

    local textH = measureTextYSafe(tm, font, "Ag")
    local lineStep = math.max(14, textH + 1)
    local maxW = 120
    for i = 1, #lines do
        local lw = measureTextXSafe(tm, font, lines[i].text)
        if lw > maxW then
            maxW = lw
        end
    end

    local padL = 10
    local padR = 8
    local padTop = 5
    local padBot = 5
    local headerExtra = 3
    local cardW = math.floor(maxW + padL + padR)
    local cardH = math.floor(padTop + #lines * lineStep + headerExtra + padBot)

    local rawX = math.floor(entry.sx - cardW * 0.5)
    local rawY = math.floor(entry.sy - cardH - 36)
    local fx, fy, shifted = placeRectAvoiding(placedRects, rawX, rawY, cardW, cardH, {
        pad = 5,
        minY = 92,
        maxShiftUp = 220,
        maxShiftDown = 96,
    })

    -- Accent bar reflects active posture when alerted/engaged/retreating, else relation tier
    local ar, ag, ab = tr, tg, tb
    local pUpper = posture and string.upper(tostring(posture)) or "CALM"
    if pUpper == "ENGAGED" or pUpper == "RETREATING" or pUpper == "ALERT" then
        ar, ag, ab = postureRGB(posture)
    end

    local drewBg = false
    if tex then
        drewBg = drawWorldRectSafe(tex, fx, fy, cardW, cardH, 0.047, 0.063, 0.082, 0.86)
        if drewBg then
            drawWorldBorderSafe(tex, fx, fy, cardW, cardH, 0.24, 0.38, 0.46, 0.86)
            drawWorldRectSafe(tex, fx, fy, 3, cardH, ar, ag, ab, 0.96)
            -- Subtle header separator hairline
            drawWorldRectSafe(tex, fx + 6, fy + padTop + lineStep + 1, math.max(0, cardW - 12), 1, 0.26, 0.40, 0.48, 0.50)
            -- Subtle tether tick if pushed upward away from anchor
            if shifted and (rawY - fy) > 10 then
                local tetherX = math.floor(fx + cardW * 0.5)
                local tetherH = math.min(20, math.max(4, (rawY + cardH) - (fy + cardH)))
                drawWorldRectSafe(tex, tetherX, fy + cardH, 1, tetherH, ar, ag, ab, 0.38)
            end
        end
    end

    local cy = fy + padTop
    for i = 1, #lines do
        local ln = lines[i]
        local tx = fx + padL
        pcall(function()
            if not drewBg then
                tm:DrawString(font, tx - 1, cy + 1, ln.text, 0.0, 0.0, 0.0, 0.72)
            end
            tm:DrawString(font, tx + 1, cy + 1, ln.text, 0.0, 0.0, 0.0, 0.90)
            tm:DrawString(font, tx, cy, ln.text, ln.r, ln.g, ln.b, 0.98)
        end)
        cy = cy + lineStep
        if i == 1 then
            cy = cy + headerExtra
        end
    end
    return fx, fy, cardW, cardH
end

local function resolveNodeKey(node)
    local t = node.nodeType or node.type or node.kind
    if t == nil then
        return nil
    end
    local NT = (KL.BaseGrid and KL.BaseGrid.NODE_TYPES) or {}
    for key, _ in pairs(NODE_LABELS) do
        if t == key or (NT[key] ~= nil and t == NT[key]) then
            return key
        end
    end
    return nil
end

local function drawBaseNodePills(tm, tex, font, px, py, visualizerOn, placedRects)
    if not KL.BaseGrid or type(KL.BaseGrid.getNodes) ~= "function" then
        return
    end
    local okN, nodes = pcall(KL.BaseGrid.getNodes)
    if not okN or type(nodes) ~= "table" then
        return
    end
    local maxDist = visualizerOn and 60 or 28
    local maxCount = visualizerOn and 60 or 24
    local pillAlpha = visualizerOn and 0.94 or 0.86

    local list = {}
    for _, node in pairs(nodes) do
        if type(node) == "table" and type(node.x) == "number" and type(node.y) == "number" then
            local dist = KL.Util.dist2D(px, py, node.x, node.y)
            if dist <= maxDist then
                local key = resolveNodeKey(node)
                local def = key and NODE_LABELS[key] or nil
                if def then
                    local sx, sy = worldToScreen(node.x, node.y, tonumber(node.z) or 0)
                    if sx and sy then
                        local txt = def.text
                        if key == "AUTO_TURRET" then
                            txt = string.format("Turret %d rds", math.floor(tonumber(node.ammo) or 0))
                        elseif key == "WATER_PURIFIER" then
                            txt = string.format("Purifier %dL", math.floor(tonumber(node.waterUnits) or 0))
                        end
                        list[#list + 1] = {
                            txt = txt,
                            r = def.r, g = def.g, b = def.b,
                            sx = sx, sy = sy,
                            dist = dist,
                        }
                    end
                end
            end
        end
    end

    if #list > 1 then
        table.sort(list, function(a, b)
            if math.abs(a.dist - b.dist) > 0.05 then
                return a.dist < b.dist
            end
            if a.sy ~= b.sy then
                return a.sy < b.sy
            end
            return a.sx < b.sx
        end)
    end

    local cap = math.min(#list, maxCount)
    for i = 1, cap do
        local item = list[i]
        local bw, bh = measureWorldPillBox(tm, font, item.txt, true)
        local rawX = math.floor(item.sx - bw * 0.5)
        local rawY = math.floor(item.sy - 26)
        local fx, fy = placeRectAvoiding(placedRects, rawX, rawY, bw, bh, {
            pad = 4,
            minY = visualizerOn and 92 or 66,
            maxShiftUp = 90,
            maxShiftDown = 48,
        })
        drawWorldPillSafe(tm, tex, font, item.txt, fx, fy,
            0.90, 0.94, 0.96, { item.r, item.g, item.b }, pillAlpha, false)
    end
end

local COMPASS_POINTS = {
    "N", "NNE", "NE", "ENE",
    "E", "ESE", "SE", "SSE",
    "S", "SSW", "SW", "WSW",
    "W", "WNW", "NW", "NNW",
}

local function formatCompassBearing(dx, dy)
    local vx = tonumber(dx) or 0
    local vy = tonumber(dy) or 0
    if math.abs(vx) < 0.001 and math.abs(vy) < 0.001 then
        return "HERE"
    end
    -- PZ map coords: -Y is North, +X is East
    local ang = (KL.Util and type(KL.Util.atan2) == "function")
        and KL.Util.atan2(vx, -vy)
        or (type(math.atan2) == "function" and math.atan2(vx, -vy) or 0)
    if ang < 0 then
        ang = ang + math.pi * 2
    end
    local idx = (math.floor((ang / (math.pi * 2)) * 16 + 0.5) % 16) + 1
    return COMPASS_POINTS[idx] or "N"
end

local function heatColorGradient(heat)
    local h = tonumber(heat) or 0
    if h >= 100 then
        return 1.00, 0.28, 0.26
    elseif h >= 60 then
        local t = (h - 60) / 40.0
        return 1.00, 0.62 - t * 0.34, 0.24
    elseif h >= 30 then
        local t = (h - 30) / 30.0
        return 0.96 + t * 0.04, 0.84 - t * 0.22, 0.30 - t * 0.06
    end
    local t = KL.Util.clamp(h / 30.0, 0, 1)
    return 0.36 + t * 0.60, 0.86 - t * 0.02, 0.94 - t * 0.64
end

local function formatVisualStatePill(rec, md)
    if type(md) ~= "table" then
        return nil
    end
    local rawState = md.KL_VisualState
    if type(rawState) ~= "string" or rawState == "" then
        return nil
    end
    local st = string.upper(rawState)
    local dmg = (type(md.KL_DamageState) == "string") and string.upper(md.KL_DamageState) or nil
    local kind = (type(rec) == "table" and rec.kind) or md.KL_WorldPropKind or ""

    if kind == "decoy_beacon" then
        if st == "ACTIVE" then
            return "DECOY ACTIVE", 0.98, 0.78, 0.26
        elseif st == "DEPLETED" then
            return "DECOY DEPLETED", 0.56, 0.64, 0.70
        end
        return "DECOY " .. st, 0.84, 0.88, 0.92
    end

    if kind == "power_cabinet" or md.KL_UtilityType == "power" then
        local label = "PWR " .. st
        if dmg == "DAMAGED" and st ~= "DAMAGED" and st ~= "TRIPPED" then
            label = label .. " | DMG"
        end
        local T = getTheme()
        local r, g, b
        if st == "DAMAGED" then
            r, g, b = 0.98, 0.44, 0.24
        elseif T and type(T.statusColor) == "function" then
            r, g, b = T.statusColor(st, st == "TRIPPED", st == "OVERRIDE")
        else
            r, g, b = (st == "ONLINE") and 0.24 or 0.96, (st == "ONLINE") and 0.88 or 0.72, (st == "ONLINE") and 0.54 or 0.26
        end
        return label, r, g, b
    end

    if kind == "water_console" or md.KL_UtilityType == "water" then
        local label = "WTR " .. st
        if dmg == "DAMAGED" and st ~= "DAMAGED" and st ~= "TRIPPED" then
            label = label .. " | DMG"
        end
        local r, g, b = 0.56, 0.64, 0.70
        if st == "ONLINE" or st == "OVERRIDE" then
            r, g, b = 0.34, 0.86, 0.98
        elseif st == "DEGRADED" or st == "PARTIAL" then
            r, g, b = 0.96, 0.76, 0.26
        elseif st == "TRIPPED" or st == "DAMAGED" then
            r, g, b = 0.98, 0.42, 0.28
        end
        return label, r, g, b
    end

    return st, 0.78, 0.88, 0.94
end

local function findSquarePropModData(cell, rec)
    if not cell or type(cell.getGridSquare) ~= "function" then
        return nil
    end
    local okSq, sq = pcall(function() return cell:getGridSquare(rec.x, rec.y, rec.z or 0) end)
    if not okSq or not sq or type(sq.getObjects) ~= "function" then
        return nil
    end
    local okO, objs = pcall(function() return sq:getObjects() end)
    if not okO or not objs or type(objs.size) ~= "function" or type(objs.get) ~= "function" then
        return nil
    end
    local okSz, total = pcall(function() return objs:size() end)
    if not okSz or type(total) ~= "number" then
        return nil
    end
    for i = 0, total - 1 do
        local okG, o = pcall(function() return objs:get(i) end)
        if okG and o and type(o.getModData) == "function" then
            local okM, md = pcall(function() return o:getModData() end)
            if okM and type(md) == "table" and md.KL_WorldProp == rec.key then
                return md
            end
        end
    end
    return nil
end

local function drawWorldPropVisualPills(tm, tex, font, px, py, visualizerOn, placedRects)
    local WP = KL.WorldProps
    if type(WP) ~= "table" or type(WP.getMaterialized) ~= "function" then
        return
    end
    if type(getCell) ~= "function" then
        return
    end
    local okC, cell = pcall(getCell)
    if not okC or not cell then
        return
    end
    local okM, props = pcall(WP.getMaterialized)
    if not okM or type(props) ~= "table" then
        return
    end

    local maxDist = visualizerOn and 42 or 22
    local pillAlpha = visualizerOn and 0.90 or 0.80
    local list = {}

    for _, rec in pairs(props) do
        if type(rec) == "table" and type(rec.x) == "number" and type(rec.y) == "number" then
            local dist = KL.Util.dist2D(px, py, rec.x, rec.y)
            if dist <= maxDist then
                local md = findSquarePropModData(cell, rec)
                if md and type(md.KL_VisualState) == "string" and md.KL_VisualState ~= "" then
                    local label, ar, ag, ab = formatVisualStatePill(rec, md)
                    if label then
                        local sx, sy = worldToScreen(rec.x, rec.y, tonumber(rec.z) or 0)
                        if sx and sy then
                            list[#list + 1] = {
                                txt = label,
                                r = ar, g = ag, b = ab,
                                sx = sx, sy = sy,
                                dist = dist,
                            }
                        end
                    end
                end
            end
        end
    end

    if #list > 1 then
        table.sort(list, function(a, b)
            if math.abs(a.dist - b.dist) > 0.05 then
                return a.dist < b.dist
            end
            if a.sy ~= b.sy then
                return a.sy < b.sy
            end
            return a.sx < b.sx
        end)
    end

    local cap = math.min(#list, 12)
    for i = 1, cap do
        local item = list[i]
        local bw, bh = measureWorldPillBox(tm, font, item.txt, true)
        local rawX = math.floor(item.sx - bw * 0.5)
        local rawY = math.floor(item.sy - 30)
        local fx, fy = placeRectAvoiding(placedRects, rawX, rawY, bw, bh, {
            pad = 4,
            minY = visualizerOn and 92 or 66,
            maxShiftUp = 84,
            maxShiftDown = 48,
        })
        drawWorldPillSafe(tm, tex, font, item.txt, fx, fy,
            0.90, 0.94, 0.96, { item.r, item.g, item.b }, pillAlpha, false)
    end
end

local function drawHordeHeatMapOverlay(tm, tex, font, px, py, visualizerOn, placedRects)
    if not KL.HordeDirector or type(KL.HordeDirector.getTopHotspots) ~= "function" then
        return
    end
    local hotspots = KL.HordeDirector.getTopHotspots(12) or {}
    local peakHeat = 0

    for i = 1, #hotspots do
        local h = hotspots[i]
        local heat = tonumber(h.heat) or 0
        if heat > peakHeat then
            peakHeat = heat
        end
        local sx, sy = worldToScreen(h.wx, h.wy, 0)
        if sx and sy then
            local dx = (tonumber(h.wx) or px) - px
            local dy = (tonumber(h.wy) or py) - py
            local dist = KL.Util.dist2D(px, py, tonumber(h.wx) or px, tonumber(h.wy) or py)
            local locTag
            if dist >= 5 then
                locTag = string.format("%s %dm", formatCompassBearing(dx, dy), math.floor(dist + 0.5))
            else
                locTag = string.format("(%d,%d)", tonumber(h.cx) or 0, tonumber(h.cy) or 0)
            end
            local vecTxt = ""
            if type(h.vector) == "table" and (tonumber(h.vector.strength) or 0) > 0.1 then
                vecTxt = " -> " .. formatCompassBearing(h.vector.dx, h.vector.dy)
            end
            local msg = string.format("HEAT %.1f | %s%s", heat, locTag, vecTxt)
            local hr, hg, hb = heatColorGradient(heat)
            local bw, bh = measureWorldPillBox(tm, font, msg, true)
            local pillH = bh + 3
            local fx, fy = placeRectAvoiding(placedRects, math.floor(sx - bw * 0.5), math.floor(sy), bw, pillH, {
                pad = 5,
                minY = visualizerOn and 92 or 66,
                maxShiftUp = 110,
                maxShiftDown = 64,
            })
            local bx, by, rw, rh = drawWorldPillSafe(tm, tex, font, msg, fx, fy, hr, hg, hb, { hr, hg, hb }, 0.95, false)
            -- Subtle bottom heat-intensity gradient bar inside pill footprint
            if tex and rw and rw > 6 then
                local frac = KL.Util.clamp(heat / 150.0, 0.06, 1.0)
                local barW = math.max(4, math.floor((rw - 4) * frac))
                drawWorldRectSafe(tex, bx + 2, by + rh, rw - 4, 3, 0.03, 0.05, 0.07, 0.88)
                drawWorldRectSafe(tex, bx + 2, by + rh, barW, 3, hr, hg, hb, 0.95)
            end
        end
    end

    local sh = 720
    local T = getTheme()
    if T and type(T.getViewportSize) == "function" then
        local _, vh = T.getViewportSize()
        sh = vh
    elseif type(getCore) == "function" then
        local okC, core = pcall(getCore)
        if okC and core and type(core.getScreenHeight) == "function" then
            local okH, vh = pcall(function() return core:getScreenHeight() end)
            if okH and type(vh) == "number" and vh > 0 then
                sh = vh
            end
        end
    end
    local pr, pg, pb = heatColorGradient(peakHeat)
    local summary = string.format("HORDE HEAT-MAP | %d hotspots | Peak %.1f", #hotspots, peakHeat)
    drawWorldPillSafe(tm, tex, font, summary, 18, sh - 46,
        1.0, 0.86, 0.42, { pr, pg, pb }, 0.96, false)
end

local function drawShotVFX()
    local list = KL.ShotVFX
    if type(list) ~= "table" or #list == 0 then
        return
    end
    if Texture == nil or SpriteRenderer == nil then
        return
    end
    local okTex, tex = pcall(function()
        if type(Texture.getWhite) == "function" then
            return Texture.getWhite()
        end
        return nil
    end)
    if not okTex or not tex then
        return
    end
    local sr = SpriteRenderer.instance
    if not sr then
        return
    end
    local nowMs = 0
    if type(getTimestampMs) == "function" then
        local okT, ms = pcall(getTimestampMs)
        if okT and type(ms) == "number" then
            nowMs = ms
        end
    end
    for i = #list, 1, -1 do
        local e = list[i]
        local age = nowMs - (tonumber(e.bornMs) or nowMs)
        local ttl = tonumber(e.ttlMs) or 190
        if age >= ttl or age < 0 then
            table.remove(list, i)
        else
            local alpha = 1.0 - (age / ttl)
            local sx1, sy1 = worldToScreen(e.x1, e.y1, e.z1 or 0)
            local sx2, sy2 = worldToScreen(e.x2, e.y2, e.z2 or 0)
            if sx1 and sy1 and sx2 and sy2 then
                local r, g, b = 1.0, 0.88, 0.35
                if e.isHostile then
                    r, g, b = 1.0, 0.35, 0.22
                end
                if type(sr.renderline) == "function" then
                    pcall(function()
                        sr:renderline(tex, math.floor(sx1), math.floor(sy1 - 40), math.floor(sx2), math.floor(sy2 - 36), r, g, b, alpha)
                    end)
                end
                if type(sr.renderi) == "function" then
                    pcall(function()
                        sr:renderi(tex, math.floor(sx1 - 3), math.floor(sy1 - 43), 6, 6, 1.0, 0.95, 0.65, alpha, nil)
                    end)
                end
            end
        end
    end
end

local function drawCombatStatusBadge(tm, tex, font, entry, anchorX, anchorY, anchorW, placedRects)
    if type(entry) ~= "table" then
        return
    end
    local badgeText, tr, tg, tb, accent = nil, nil, nil, nil, nil
    if entry.isReloading == true then
        badgeText = "[RELOADING]"
        tr, tg, tb = 1.0, 0.82, 0.30
        accent = { 0.98, 0.72, 0.18 }
    elseif entry.isOutOfAmmo == true or (type(entry.agent) == "table" and entry.agent.outOfAmmo == true) then
        badgeText = "[NO AMMO]"
        tr, tg, tb = 1.0, 0.52, 0.34
        accent = { 0.96, 0.38, 0.24 }
    end
    if not badgeText then
        return
    end
    local bw, bh = measureWorldPillBox(tm, font, badgeText, true)
    local rawX = math.floor(anchorX + (anchorW - bw) * 0.5)
    local rawY = math.floor(anchorY - bh - 3)
    local bx, by = placeRectAvoiding(placedRects, rawX, rawY, bw, bh, {
        pad = 2,
        minY = 44,
        maxShiftUp = 40,
        maxShiftDown = 12,
    })
    drawWorldPillSafe(tm, tex, font, badgeText, bx, by, tr, tg, tb, accent, 0.96, false)
end

local function formatCompanionHudLine(escort)
    if type(escort) ~= "table" then
        return nil, nil, nil
    end
    local name = tostring(escort.name or "Companion")
    local hp = 100
    if KL.NPCBrain and type(KL.NPCBrain.getAgentHealth) == "function" then
        local okH, hVal = pcall(KL.NPCBrain.getAgentHealth, escort)
        if okH and type(hVal) == "number" then
            hp = KL.Util.clamp(math.floor(hVal + 0.5), 0, 100)
        end
    elseif escort.dead == true then
        hp = 0
    elseif type(escort.health) == "number" then
        hp = KL.Util.clamp(math.floor(escort.health + 0.5), 0, 100)
    else
        local inj = (type(escort.needs) == "table" and tonumber(escort.needs.injury)) or 0
        hp = KL.Util.clamp(math.floor((1.0 - inj) * 100 + 0.5), 0, 100)
    end
    local mode = string.upper(tostring(escort.companionMode or "FOLLOW"))
    if mode ~= "WAIT" then
        mode = "FOLLOW"
    end
    local stance = string.upper(tostring(escort.companionStance or "AGGRESSIVE"))
    if stance ~= "PASSIVE" then
        stance = "AGGRESSIVE"
    end
    return string.format("Companion: %s | HP %d%% | %s | %s", name, hp, mode, stance), mode, stance
end

local function hasActiveHudAlerts(player, px, py)
    if KL.Raids and type(KL.Raids.getActiveRaids) == "function" then
        local okR, raids = pcall(KL.Raids.getActiveRaids)
        if okR and type(raids) == "table" and #raids > 0 then
            return true
        end
    end
    if KL.Infrastructure and type(KL.Infrastructure.getActiveRegionalEvent) == "function" then
        local okE, ev = pcall(KL.Infrastructure.getActiveRegionalEvent)
        if okE and type(ev) == "table" then
            return true
        end
    end
    if KL.BaseGrid and type(KL.BaseGrid.getActiveAlertForSector) == "function"
        and KL.Infrastructure and type(KL.Infrastructure.getSectorIdForCoords) == "function"
        and type(px) == "number" and type(py) == "number" then
        local okS, sid = pcall(KL.Infrastructure.getSectorIdForCoords, px, py)
        if okS and sid then
            local okA, alert = pcall(KL.BaseGrid.getActiveAlertForSector, sid)
            if okA and alert then
                return true
            end
        end
    end
    local _ = player
    return false
end

local function getViewportSizeSafe()
    local T = getTheme()
    if T and type(T.getViewportSize) == "function" then
        local ok, sw, sh = pcall(T.getViewportSize)
        if ok and type(sw) == "number" and sw > 0 and type(sh) == "number" and sh > 0 then
            return math.floor(sw), math.floor(sh)
        end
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

local function drawCompanionStatusHud(tm, tex, font, player, flags, px, py, placedRects)
    if not flags or flags.showSectorHUD ~= true then
        return false
    end
    if not KL.NPCBrain or type(KL.NPCBrain.getActiveEscort) ~= "function" then
        return false
    end
    local okE, escort = pcall(KL.NPCBrain.getActiveEscort, player)
    if not okE or type(escort) ~= "table" then
        return false
    end
    local line, mode, stance = formatCompanionHudLine(escort)
    if not line then
        return false
    end

    local sw, sh = getViewportSizeSafe()
    local barX = (sw >= 2200) and 82 or 74
    local barY = (flags.showEnclaveOverlay == true) and 46 or 26
    local textH = measureTextYSafe(tm, font, "Ag")
    local pillH = math.max(18, textH + 4)
    local hasAlerts = hasActiveHudAlerts(player, px, py)
    local hudH = (pillH + 8) + (hasAlerts and (pillH + 7) or 0)
    local compY = barY + hudH + 4
    local maxBottom = sh - 56
    if compY > maxBottom then
        compY = maxBottom
    end

    local maxTextW = math.max(200, math.min(520, sw - barX - 36))
    local dispLine = truncateTextSafe(tm, font, line, maxTextW)
    local accent = { 0.26, 0.90, 0.56 }
    if mode == "WAIT" then
        accent = { 0.96, 0.76, 0.26 }
    elseif stance == "PASSIVE" then
        accent = { 0.36, 0.84, 0.96 }
    end

    local bx, by, bw, bh = drawWorldPillSafe(tm, tex, font, dispLine, barX, compY,
        0.90, 0.96, 0.94, accent, 0.96, false)
    if type(placedRects) == "table" and bx and by and bw and bh then
        placedRects[#placedRects + 1] = { x = bx, y = by, w = bw, h = bh }
    end
    return true
end

-------------------------------------------------------------------------------
-- Press [E] to Talk (Contract E) - non-intrusive proximity & safety guards
-------------------------------------------------------------------------------
local _etalk = {}

function _etalk.safeStaticCall(cls, methodName)
    if cls == nil then
        return false, nil
    end
    local okF, fn = KL.Util.safeField(cls, methodName)
    if not okF or type(fn) ~= "function" then
        return false, nil
    end
    return pcall(fn)
end

function _etalk.forEachCollection(col, limit, fn)
    if col == nil then
        return
    end
    local cap = (type(limit) == "number" and limit > 0) and limit or 128
    local okIt, it = KL.Util.safeCall(col, "iterator")
    if okIt and it ~= nil then
        local count = 0
        local okH, hasNext = KL.Util.safeCall(it, "hasNext")
        while okH and hasNext == true and count < cap do
            local okN, item = KL.Util.safeCall(it, "next")
            if okN and item ~= nil then
                fn(item)
            end
            count = count + 1
            okH, hasNext = KL.Util.safeCall(it, "hasNext")
        end
        return
    end
    local okSz, total = KL.Util.safeCall(col, "size")
    if okSz and type(total) == "number" and total > 0 then
        local lim = math.min(total, cap)
        for i = 0, lim - 1 do
            local okG, item = KL.Util.safeCall(col, "get", i)
            if okG and item ~= nil then
                fn(item)
            end
        end
    end
end

function _etalk.isUiVisible(win)
    if win == nil then
        return false
    end
    local okG, gv = KL.Util.safeCall(win, "getIsVisible")
    if okG then
        return gv == true
    end
    local okV, v = KL.Util.safeCall(win, "isVisible")
    if okV then
        return v == true
    end
    if type(win) == "table" then
        if win.visible ~= nil then
            return win.visible == true
        end
        if win.isVisible == true then
            return true
        end
    end
    return false
end

function _etalk.hasOpenKLWindow()
    if KL.TradeUI then
        if _etalk.isUiVisible(KL.TradeUI._instance) or _etalk.isUiVisible(KL.TradeUI.instance) then
            return true
        end
    end
    if KL.StationTerminalUI then
        if _etalk.isUiVisible(KL.StationTerminalUI.instance) or _etalk.isUiVisible(KL.StationTerminalUI._instance) then
            return true
        end
    end
    if KL.StationUI then
        if _etalk.isUiVisible(KL.StationUI.instance) or _etalk.isUiVisible(KL.StationUI._instance) then
            return true
        end
    end
    if KL.IntelUI then
        if _etalk.isUiVisible(KL.IntelUI._instance) or _etalk.isUiVisible(KL.IntelUI.instance) then
            return true
        end
    end
    if KL.DebugUI then
        if _etalk.isUiVisible(KL.DebugUI._instance) or _etalk.isUiVisible(KL.DebugUI.instance) then
            return true
        end
    end
    return false
end

function _etalk.isChatFocused()
    if type(ISChat) == "table" then
        if ISChat.focused == true then
            return true
        end
        local inst = ISChat.instance
        if inst ~= nil then
            if type(inst) == "table" and inst.focused == true then
                return true
            end
            local okTe, te = KL.Util.safeField(inst, "textEntry")
            if okTe and te ~= nil then
                local okF, foc = KL.Util.safeCall(te, "isFocused")
                if okF and foc == true then
                    return true
                end
            end
        end
    end
    return false
end

function _etalk.isPauseOrMapOpen()
    if type(isGamePaused) == "function" then
        local okP, paused = pcall(isGamePaused)
        if okP and paused == true then
            return true
        end
    end
    if type(MainScreen) == "table" and _etalk.isUiVisible(MainScreen.instance) then
        return true
    end
    if ISWorldMap_instance ~= nil and _etalk.isUiVisible(ISWorldMap_instance) then
        return true
    end
    return false
end

function _etalk.hasBlockingModalOrMenu()
    if type(ISModalDialog) == "table" and _etalk.isUiVisible(ISModalDialog.instance) then
        return true
    end
    if type(ISContextMenu) == "table" and _etalk.isUiVisible(ISContextMenu.instance) then
        return true
    end
    if UIManager ~= nil then
        local okMod, mod = _etalk.safeStaticCall(UIManager, "getModal")
        if okMod and mod ~= nil then
            return true
        end
        local okList, uiList = _etalk.safeStaticCall(UIManager, "getUI")
        if okList and uiList ~= nil then
            local blocked = false
            _etalk.forEachCollection(uiList, 128, function(el)
                if blocked then
                    return
                end
                local okVis, vis = KL.Util.safeCall(el, "isVisible")
                if okVis and vis == true then
                    local okTbl, tbl = KL.Util.safeCall(el, "getTable")
                    if okTbl and type(tbl) == "table" then
                        local tName = tbl.Type
                        if tName == "ISModalDialog" or tName == "ISModalRichText"
                            or tName == "ISTextBox" or tName == "ISContextMenu" then
                            blocked = true
                        end
                    end
                end
            end)
            if blocked then
                return true
            end
        end
    end
    return false
end

function _etalk.hasActiveTimedAction(player)
    if player == nil then
        return false
    end
    local okHt, hasTa = KL.Util.safeCall(player, "hasTimedActions")
    if okHt and hasTa == true then
        return true
    end
    if type(ISTimedActionQueue) == "table" then
        if type(ISTimedActionQueue.queues) == "table" then
            local q = ISTimedActionQueue.queues[player]
            if type(q) == "table" and type(q.queue) == "table" and #q.queue > 0 then
                return true
            end
        end
        if KL.Util.hasMethod(player, "getCharacterActions")
            and type(ISTimedActionQueue.isPlayerDoingAction) == "function" then
            local okD, doing = pcall(ISTimedActionQueue.isPlayerDoingAction, player)
            if okD and doing == true then
                return true
            end
        end
        if type(ISTimedActionQueue.queues) ~= "table" and type(ISTimedActionQueue.getTimedActionQueue) == "function" then
            local okQ, q = pcall(ISTimedActionQueue.getTimedActionQueue, player)
            if okQ and type(q) == "table" and type(q.queue) == "table" and #q.queue > 0 then
                return true
            end
        end
    end
    return false
end

function _etalk.isVanillaInteractableObj(obj)
    if obj == nil then
        return false
    end
    if type(instanceof) == "function" then
        local okD, isDoor = pcall(instanceof, obj, "IsoDoor")
        if okD and isDoor == true then
            return true
        end
        local okW, isWin = pcall(instanceof, obj, "IsoWindow")
        if okW and isWin == true then
            return true
        end
        local okC, isCurt = pcall(instanceof, obj, "IsoCurtain")
        if okC and isCurt == true then
            return true
        end
        local okT, isThump = pcall(instanceof, obj, "IsoThumpable")
        if okT and isThump == true then
            local okTd, td = KL.Util.safeCall(obj, "isDoor")
            if okTd and td == true then
                return true
            end
            local okTw, tw = KL.Util.safeCall(obj, "isWindow")
            if okTw and tw == true then
                return true
            end
        end
    end
    local okId, idFlag = KL.Util.safeCall(obj, "isDoor")
    if okId and idFlag == true then
        return true
    end
    local okIw, iwFlag = KL.Util.safeCall(obj, "isWindow")
    if okIw and iwFlag == true then
        return true
    end
    local okIc, icFlag = KL.Util.safeCall(obj, "isCurtain")
    if okIc and icFlag == true then
        return true
    end
    local okNm, nm = KL.Util.safeCall(obj, "getObjectName")
    if okNm and (nm == "Door" or nm == "Window" or nm == "Curtain") then
        return true
    end
    if KL.Util.hasMethod(obj, "ToggleCurtain") then
        return true
    end
    return false
end

function _etalk.hasAdjacentVanillaInteractable(player, radius)
    local maxR = tonumber(radius) or 1.35
    local px, py = readXY(player)
    if not px or not py then
        return false
    end
    local pz = readZ(player)

    if KL.VehicleGrid and type(KL.VehicleGrid.findNearbyVehicle) == "function" then
        local okV, veh = pcall(KL.VehicleGrid.findNearbyVehicle, player, maxR)
        if okV and veh ~= nil then
            return true
        end
    end

    local cell = nil
    local okPc, pCell = KL.Util.safeCall(player, "getCell")
    if okPc and pCell ~= nil then
        cell = pCell
    elseif type(getCell) == "function" then
        local okGc, gCell = pcall(getCell)
        if okGc and gCell ~= nil then
            cell = gCell
        end
    end
    if cell == nil then
        return false
    end

    local okVl, vehList = KL.Util.safeCall(cell, "getVehicles")
    if okVl and vehList ~= nil then
        local foundVeh = false
        _etalk.forEachCollection(vehList, 64, function(v)
            if foundVeh then
                return
            end
            local vx, vy = readXY(v)
            if vx and vy and math.abs(readZ(v) - pz) <= 0.6 then
                if KL.Util.dist2D(px, py, vx, vy) <= maxR then
                    foundVeh = true
                end
            end
        end)
        if foundVeh then
            return true
        end
    end

    if not KL.Util.hasMethod(cell, "getGridSquare") then
        return false
    end
    local ix = math.floor(px)
    local iy = math.floor(py)
    local iz = math.floor(pz)
    local foundObj = false

    for dx = -1, 1 do
        for dy = -1, 1 do
            local tx = ix + dx
            local ty = iy + dy
            local sqDist = math.min(
                KL.Util.dist2D(px, py, tx, ty),
                KL.Util.dist2D(px, py, tx + 0.5, ty + 0.5)
            )
            if sqDist <= maxR then
                local okSq, sq = KL.Util.safeCall(cell, "getGridSquare", tx, ty, iz)
                if okSq and sq ~= nil then
                    local okVc, vc = KL.Util.safeCall(sq, "getVehicleContainer")
                    if okVc and vc ~= nil then
                        return true
                    end
                    local okObjs, objs = KL.Util.safeCall(sq, "getObjects")
                    if okObjs and objs ~= nil then
                        _etalk.forEachCollection(objs, 32, function(o)
                            if not foundObj and _etalk.isVanillaInteractableObj(o) then
                                foundObj = true
                            end
                        end)
                        if foundObj then
                            return true
                        end
                    end
                    local okSpec, specs = KL.Util.safeCall(sq, "getSpecialObjects")
                    if okSpec and specs ~= nil then
                        _etalk.forEachCollection(specs, 32, function(o)
                            if not foundObj and _etalk.isVanillaInteractableObj(o) then
                                foundObj = true
                            end
                        end)
                        if foundObj then
                            return true
                        end
                    end
                end
            end
        end
    end

    return false
end

function _etalk.canTriggerETalk(player)
    local p = player or getLocalPlayer()
    if p == nil then
        return false
    end
    local okD, dead = KL.Util.safeCall(p, "isDead")
    if okD and dead == true then
        return false
    end
    local okS, asleep = KL.Util.safeCall(p, "isAsleep")
    if okS and asleep == true then
        return false
    end
    local okV, veh = KL.Util.safeCall(p, "getVehicle")
    if okV and veh ~= nil then
        return false
    end
    local okSv, seated = KL.Util.safeCall(p, "isSeatedInVehicle")
    if okSv and seated == true then
        return false
    end
    if _etalk.hasOpenKLWindow() then
        return false
    end
    if _etalk.isPauseOrMapOpen() then
        return false
    end
    if _etalk.isChatFocused() then
        return false
    end
    if _etalk.hasBlockingModalOrMenu() then
        return false
    end
    if _etalk.hasActiveTimedAction(p) then
        return false
    end
    local okAim, aiming = KL.Util.safeCall(p, "isAiming")
    if okAim and aiming == true then
        return false
    end
    local okAs, atkStarted = KL.Util.safeCall(p, "isAttackStarted")
    if okAs and atkStarted == true then
        return false
    end
    local okAtk, attacking = KL.Util.safeCall(p, "isAttacking")
    if okAtk and attacking == true then
        return false
    end
    if _etalk.hasAdjacentVanillaInteractable(p, 1.35) then
        return false
    end
    return true
end

function _etalk.resolveAgentById(agentId)
    if agentId == nil or not KL.NPCBrain then
        return nil
    end
    if type(KL.NPCBrain.getAgent) == "function" then
        local okA, ag = pcall(KL.NPCBrain.getAgent, agentId)
        if okA and type(ag) == "table" then
            return ag
        end
    end
    if type(KL.NPCBrain.getAgents) == "function" then
        local okAll, agents = pcall(KL.NPCBrain.getAgents)
        if okAll and type(agents) == "table" then
            local ag = agents[agentId]
            if type(ag) == "table" then
                return ag
            end
        end
    end
    return nil
end

function _etalk.getNearestInteractableNpc(player, maxDist)
    local p = player or getLocalPlayer()
    if p == nil then
        return nil, nil, nil
    end
    local px, py = readXY(p)
    if not px or not py then
        return nil, nil, nil
    end
    local pz = readZ(p)
    local range = tonumber(maxDist) or 3.2
    local playerId = KL.Util.getPlayerId(p)

    local bestAgent, bestActor, bestDist = nil, nil, math.huge
    local fbAgent, fbActor, fbDist = nil, nil, math.huge
    local seenAgents = {}
    local seenActors = {}

    local function considerActor(actor)
        if actor == nil or actor == p or seenActors[actor] then
            return
        end
        seenActors[actor] = true
        if isZombieObj(actor) then
            return
        end
        local okDead, dead = KL.Util.safeCall(actor, "isDead")
        if okDead and dead == true then
            return
        end
        local okMd, md = KL.Util.safeCall(actor, "getModData")
        if not okMd or type(md) ~= "table" then
            return
        end
        if md.KL_IsRaider == true then
            return
        end
        local agentId = md.KL_AgentId
        if agentId == nil or seenAgents[agentId] then
            return
        end
        local agent = _etalk.resolveAgentById(agentId)
        if not agent or agent.dead == true or agent.alive == false or agent.isRaider == true then
            return
        end
        seenAgents[agentId] = true

        local ax, ay = readXY(actor)
        if not ax or not ay then
            return
        end
        if math.abs(readZ(actor) - pz) > 0.6 then
            return
        end
        local dist = KL.Util.dist2D(px, py, ax, ay)
        if dist > range then
            return
        end

        local tier = "NEUTRAL"
        if KL.NPCBrain and type(KL.NPCBrain.getEnclave) == "function"
            and type(KL.NPCBrain.getRelationTier) == "function" then
            local okE, enc = pcall(KL.NPCBrain.getEnclave, agent.enclaveId)
            if okE and type(enc) == "table" then
                local okT, t = pcall(KL.NPCBrain.getRelationTier, enc, playerId)
                if okT and type(t) == "string" then
                    tier = t
                end
            end
        end

        if tier ~= "HOSTILE" then
            if dist < bestDist then
                bestAgent, bestActor, bestDist = agent, actor, dist
            end
        else
            if dist < fbDist then
                fbAgent, fbActor, fbDist = agent, actor, dist
            end
        end
    end

    if KL.EnclaveWorld and type(KL.EnclaveWorld.getActiveLivingActors) == "function" then
        local okL, living = pcall(KL.EnclaveWorld.getActiveLivingActors)
        if okL and type(living) == "table" then
            for i = 1, #living do
                pcall(considerActor, living[i])
            end
        end
    end

    local cell = nil
    local okPc, pCell = KL.Util.safeCall(p, "getCell")
    if okPc and pCell ~= nil then
        cell = pCell
    elseif type(getCell) == "function" then
        local okGc, gCell = pcall(getCell)
        if okGc and gCell ~= nil then
            cell = gCell
        end
    end
    if cell ~= nil then
        local okO, oList = KL.Util.safeCall(cell, "getObjectListForLua")
        if okO and oList ~= nil then
            _etalk.forEachCollection(oList, 512, function(e) pcall(considerActor, e) end)
        else
            local okO2, oList2 = KL.Util.safeCall(cell, "getObjectList")
            if okO2 and oList2 ~= nil then
                _etalk.forEachCollection(oList2, 512, function(e) pcall(considerActor, e) end)
            end
        end
        local okS, sList = KL.Util.safeCall(cell, "getSurvivorList")
        if okS and sList ~= nil then
            _etalk.forEachCollection(sList, 256, function(e) pcall(considerActor, e) end)
        end
    end

    if KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function"
        and KL.NPCBrain and type(KL.NPCBrain.getAgents) == "function" then
        local okAg, allAgents = pcall(KL.NPCBrain.getAgents)
        if okAg and type(allAgents) == "table" then
            for aId, a in pairs(allAgents) do
                if not seenAgents[aId] and type(a) == "table" and a.dead ~= true and a.alive ~= false and a.isRaider ~= true then
                    local okAct, act = pcall(KL.EnclaveWorld.getActor, aId)
                    if okAct and act ~= nil then
                        pcall(considerActor, act)
                    end
                end
            end
        end
    end

    if bestAgent ~= nil then
        return bestAgent, bestActor, bestDist
    end
    if fbAgent ~= nil then
        return fbAgent, fbActor, fbDist
    end
    return nil, nil, nil
end

function _etalk.getTalkPromptLabel(playerNum)
    local isGp = false
    if KL.UIGamepad and type(KL.UIGamepad.isGamepadActive) == "function" then
        local okGp, gp = pcall(KL.UIGamepad.isGamepadActive, playerNum)
        if okGp and gp == true then
            isGp = true
        end
    end
    return isGp and "[A] Talk" or "[E] Talk"
end

function _etalk.drawTalkPromptBelow(tm, tex, font, anchorX, anchorY, anchorW, anchorH, playerNum, placedRects)
    local label = _etalk.getTalkPromptLabel(playerNum)
    local pw, ph = measureWorldPillBox(tm, font, label, true)
    local px = math.floor(anchorX + (anchorW - pw) * 0.5)
    local py = math.floor(anchorY + anchorH + 3)
    drawWorldPillSafe(tm, tex, font, label, px, py,
        0.98, 0.96, 0.80, { 0.28, 0.90, 0.96 }, 0.98, false)
    if type(placedRects) == "table" then
        placedRects[#placedRects + 1] = { x = px, y = py, w = pw, h = ph }
    end
end

function _etalk.onKeyPressedImpl(key)
    if Keyboard == nil then
        return
    end
    local okK, keyE = KL.Util.safeField(Keyboard, "KEY_E")
    if not okK or keyE == nil or key ~= keyE then
        return
    end
    local player = getLocalPlayer()
    if not player or not _etalk.canTriggerETalk(player) then
        return
    end
    local agent, actor = _etalk.getNearestInteractableNpc(player, 3.2)
    if not agent or agent.id == nil then
        return
    end
    local px, py = readXY(player)
    if actor ~= nil and px ~= nil and py ~= nil then
        KL.Util.safeCall(actor, "faceLocation", px, py)
    end
    local playerNum = 0
    local okPn, pn = KL.Util.safeCall(player, "getPlayerNum")
    if okPn and type(pn) == "number" and pn >= 0 then
        playerNum = pn
    end
    if KL.TradeUI then
        if type(KL.TradeUI.openForAgent) == "function" then
            pcall(KL.TradeUI.openForAgent, agent.id, playerNum)
        elseif type(KL.TradeUI.open) == "function" then
            pcall(KL.TradeUI.open, agent.id, playerNum)
        end
    end
end

local function onKeyPressed(key)
    pcall(_etalk.onKeyPressedImpl, key)
end

local function drawDebugOverlaysImpl()
    pcall(drawShotVFX)
    if KL.EnclaveWorld and type(KL.EnclaveWorld.renderCombatVFX) == "function" then
        pcall(KL.EnclaveWorld.renderCombatVFX)
    end
    local tm = (type(getTextManager) == "function") and getTextManager() or nil
    if not tm or type(tm.DrawString) ~= "function" then
        return
    end
    local player = getLocalPlayer()
    if not player then
        return
    end
    local flags = KL.DebugFlags or {}
    if KL.HUD and type(KL.HUD.draw) == "function" then
        pcall(KL.HUD.draw)
    end
    local px, py = readXY(player)
    if not px then
        return
    end
    local playerNum = 0
    local okPn, pn = KL.Util.safeCall(player, "getPlayerNum")
    if okPn and type(pn) == "number" and pn >= 0 then
        playerNum = pn
    end
    local font = UIFont and UIFont.Small or nil
    local tex = getWhiteTextureSafe()
    local playerId = KL.Util.getPlayerId(player)
    local visualizerOn = (flags.showEnclaveOverlay == true)
    local placedRects = {}
    pcall(drawCompanionStatusHud, tm, tex, font, player, flags, px, py, placedRects)

    local talkAgent, talkActor = nil, nil
    if _etalk.canTriggerETalk(player) then
        talkAgent, talkActor = _etalk.getNearestInteractableNpc(player, 3.2)
    end
    local drewTalkPrompt = false

    if KL.NPCBrain then
        local agents = KL.NPCBrain.getAgents() or {}
        local enclaves = KL.NPCBrain.getEnclaves() or {}
        local nearestDist = math.huge
        local nearestEnc = nil

        for _, enc in pairs(enclaves) do
            local d = KL.Util.dist2D(px, py, enc.x, enc.y)
            if d < nearestDist then
                nearestDist = d
                nearestEnc = enc
            end
        end

        local entries, byAgentId = collectMaterializedEntries(px, py, playerId, agents, enclaves, visualizerOn)
        local boardCache = {}
        local memCache = {}

        if visualizerOn then
            for _, a in pairs(agents) do
                local d = (a.dead ~= true) and KL.Util.dist2D(px, py, a.x, a.y) or math.huge
                if d <= 140 then
                    local existing = byAgentId[a.id]
                    if existing then
                        existing.isVisualizer = true
                        existing.agent = a
                        existing.enc = existing.enc or enclaves[a.enclaveId]
                    else
                        local sx, sy = worldToScreen(a.x, a.y, 0)
                        if sx and sy then
                            local enc = enclaves[a.enclaveId]
                            local tier = (enc and type(KL.NPCBrain.getRelationTier) == "function")
                                and KL.NPCBrain.getRelationTier(enc, playerId) or "NEUTRAL"
                            entries[#entries + 1] = {
                                key = "A:" .. tostring(a.id),
                                agentId = a.id,
                                agent = a,
                                enc = enc,
                                tier = tier,
                                sx = sx,
                                sy = sy,
                                dist = d,
                                isVisualizer = true,
                            }
                        end
                    end
                end
            end
        end

        -- Sort nearest first (stable tie-breakers) so close NPCs anchor cleanly
        if #entries > 1 then
            table.sort(entries, function(a, b)
                if math.abs(a.dist - b.dist) > 0.05 then
                    return a.dist < b.dist
                end
                if a.sy ~= b.sy then
                    return a.sy < b.sy
                end
                if a.sx ~= b.sx then
                    return a.sx < b.sx
                end
                return tostring(a.key) < tostring(b.key)
            end)
        end

        for i = 1, #entries do
            local e = entries[i]
            if e.isVisualizer then
                local vx, vy, vw, vh = drawVisualizerCard(tm, tex, font, e, playerId, boardCache, memCache, placedRects)
                if vx and vy and vw then
                    drawCombatStatusBadge(tm, tex, font, e, vx, vy, vw, placedRects)
                end
                if talkAgent and e.agentId == talkAgent.id and vx and vy and vw and vh then
                    _etalk.drawTalkPromptBelow(tm, tex, font, vx, vy, vw, vh, playerNum, placedRects)
                    drewTalkPrompt = true
                end
            else
                local bw, bh = measureWorldPillBox(tm, font, e.label, true)
                local rawX = math.floor(e.sx - bw * 0.5)
                local rawY = math.floor(e.sy - 66)
                local fx, fy = placeRectAvoiding(placedRects, rawX, rawY, bw, bh, {
                    pad = 4,
                    minY = visualizerOn and 92 or 66,
                    maxShiftUp = 130,
                    maxShiftDown = 52,
                })
                drawWorldPillSafe(tm, tex, font, e.label, fx, fy,
                    e.r, e.g, e.b, e.accent, 0.96, false)
                drawCombatStatusBadge(tm, tex, font, e, fx, fy, bw, placedRects)
                if talkAgent and e.agentId == talkAgent.id then
                    _etalk.drawTalkPromptBelow(tm, tex, font, fx, fy, bw, bh, playerNum, placedRects)
                    drewTalkPrompt = true
                end
            end
        end

        -- Top AI Overlay banner in a dark-frosted pill at x=74, y=14 (above HUD at y=46)
        if visualizerOn then
            local encText
            local br, bg, bb = 0.36, 0.88, 0.74
            if nearestEnc then
                encText = string.format("AI OVERLAY | Camp: %s (%.0f tiles)", tostring(nearestEnc.name), nearestDist)
                local nb = getCachedSquadBoard(nearestEnc.id, boardCache)
                local nMem = getCachedMemTags(nearestEnc, playerId, memCache)
                if nb then
                    local mPct = toMoralePercent(nb.squadMorale) or 0
                    local pos = tostring(nb.posture or "CALM")
                    br, bg, bb = postureRGB(pos)
                    encText = encText .. string.format(" | %s  M:%d%%  T:%d",
                        pos, mPct, tonumber(nb.threatCount) or 0)
                end
                if nMem ~= "" then
                    encText = encText .. "  " .. nMem
                end
            else
                encText = "AI OVERLAY | No active enclaves"
            end
            drawWorldPillSafe(tm, tex, font, encText, 74, 14,
                0.92, 0.96, 0.95, { br, bg, bb }, 0.98, false)
        end
    else
        local entries = collectMaterializedEntries(px, py, playerId, {}, {}, visualizerOn)
        for i = 1, #entries do
            local e = entries[i]
            local bw, bh = measureWorldPillBox(tm, font, e.label, true)
            local rawX = math.floor(e.sx - bw * 0.5)
            local rawY = math.floor(e.sy - 66)
            local fx, fy = placeRectAvoiding(placedRects, rawX, rawY, bw, bh, {
                pad = 4,
                minY = 66,
                maxShiftUp = 130,
                maxShiftDown = 52,
            })
            drawWorldPillSafe(tm, tex, font, e.label, fx, fy,
                e.r, e.g, e.b, e.accent, 0.96, false)
            drawCombatStatusBadge(tm, tex, font, e, fx, fy, bw, placedRects)
            if talkAgent and e.agentId == talkAgent.id then
                _etalk.drawTalkPromptBelow(tm, tex, font, fx, fy, bw, bh, playerNum, placedRects)
                drewTalkPrompt = true
            end
        end
    end

    if talkAgent and not drewTalkPrompt and talkActor ~= nil then
        local ax, ay = readXY(talkActor)
        if ax and ay then
            local sx, sy = worldToScreen(ax, ay, readZ(talkActor))
            if sx and sy then
                _etalk.drawTalkPromptBelow(tm, tex, font, sx - 40, sy - 66, 80, 18, playerNum, placedRects)
            end
        end
    end

    -- Sleek Base Grid node world pills (<=28 tiles normally, <=60 in visualizer mode)
    drawBaseNodePills(tm, tex, font, px, py, visualizerOn, placedRects)

    -- Subtle WorldProps visual-state pills (only when md.KL_VisualState is set)
    drawWorldPropVisualPills(tm, tex, font, px, py, visualizerOn, placedRects)

    if (flags.showHordeOverlay == true or flags.showHeatMap == true) and KL.HordeDirector then
        drawHordeHeatMapOverlay(tm, tex, font, px, py, visualizerOn, placedRects)
    end
end

local function drawDebugOverlays()
    pcall(drawDebugOverlaysImpl)
end

local function pruneModelRefreshCache(frameNow)
    local stale = {}
    for actor, lastFrame in pairs(_modelRefreshFrame) do
        local drop = false
        if (frameNow - (tonumber(lastFrame) or 0)) > 1200 or isZombieObj(actor) then
            drop = true
        elseif type(actor.isDead) == "function" then
            local okD, dead = pcall(function() return actor:isDead() end)
            if okD and dead == true then
                drop = true
            end
        end
        if not drop and type(actor.getCurrentSquare) == "function" then
            local okSq, sq = pcall(function() return actor:getCurrentSquare() end)
            if not okSq or sq == nil then
                drop = true
            end
        end
        if drop then
            stale[#stale + 1] = actor
        end
    end
    for i = 1, #stale do
        _modelRefreshFrame[stale[i]] = nil
    end
end

local function renderLivingNPCsImpl()
    local stats = KL.ClientRenderStats
    stats.frames = (stats.frames or 0) + 1
    stats.lastRendered = 0
    if (stats.frames % 600) == 0 then
        pruneModelRefreshCache(stats.frames)
    end

    local localPlayer = getLocalPlayer()
    if not localPlayer then
        return
    end
    local px, py = readXY(localPlayer)
    if not px then
        return
    end
    local playerIndex = 0
    if type(localPlayer.getPlayerNum) == "function" then
        local okN, n = pcall(function() return localPlayer:getPlayerNum() end)
        if okN and type(n) == "number" and n >= 0 then
            playerIndex = n
        end
    end

    local actors = nil
    if KL.EnclaveWorld and type(KL.EnclaveWorld.getActiveLivingActors) == "function" then
        local okA, list = pcall(KL.EnclaveWorld.getActiveLivingActors)
        if okA and type(list) == "table" and #list > 0 then
            actors = list
        end
    end
    if not actors and type(getCell) == "function" then
        local okC, cell = pcall(getCell)
        if okC and cell and type(cell.getObjectListForLua) == "function" then
            local okL, oList = pcall(function() return cell:getObjectListForLua() end)
            if okL and oList then
                local found = {}
                forEachListEntry(oList, nil, function(obj)
                    if obj ~= localPlayer and not isZombieObj(obj) and type(obj.getModData) == "function" then
                        local okM, md = pcall(function() return obj:getModData() end)
                        if okM and type(md) == "table" and md.KL_IsLivingModel == true then
                            found[#found + 1] = obj
                        end
                    end
                end)
                if #found > 0 then
                    actors = found
                end
            end
        end
    end
    if not actors or #actors == 0 then
        return
    end

    local drawQueue = {}
    local frameNow = stats.frames
    for i = 1, #actors do
        local actor = actors[i]
        if actor and actor ~= localPlayer and not isZombieObj(actor) then
            local dead = false
            if type(actor.isDead) == "function" then
                local okD, d = pcall(function() return actor:isDead() end)
                dead = (okD and d == true)
            end
            if not dead then
                local ax, ay = readXY(actor)
                if ax and ay and KL.Util.dist2D(px, py, ax, ay) <= 48 then
                    local okSq, sq = false, nil
                    if type(actor.getCurrentSquare) == "function" then
                        okSq, sq = pcall(function() return actor:getCurrentSquare() end)
                    end
                    if okSq and sq then
                        local canSee = true
                        if type(sq.isCanSee) == "function" then
                            local okSee, s = pcall(function() return sq:isCanSee(playerIndex) end)
                            if okSee and s == false then
                                canSee = false
                            end
                        end
                        if canSee then
                            local hasModel = true
                            if type(actor.hasActiveModel) == "function" then
                                local okM, hm = pcall(function() return actor:hasActiveModel() end)
                                if okM and hm == false then
                                    hasModel = false
                                end
                            end
                            if not hasModel and KL.SurvivorVisuals and type(KL.SurvivorVisuals.refreshModel) == "function" then
                                local lastR = _modelRefreshFrame[actor] or -999
                                if (frameNow - lastR) >= 120 then
                                    _modelRefreshFrame[actor] = frameNow
                                    pcall(KL.SurvivorVisuals.refreshModel, actor)
                                end
                            end
                            local light = nil
                            if type(sq.getLightInfo) == "function" then
                                local okLi, li = pcall(function() return sq:getLightInfo(playerIndex) end)
                                if okLi then
                                    light = li
                                end
                            end
                            if light ~= nil then
                                drawQueue[#drawQueue + 1] = {
                                    actor = actor,
                                    ax = ax,
                                    ay = ay,
                                    az = readZ(actor),
                                    light = light,
                                    depth = ax + ay,
                                }
                            end
                        end
                    end
                end
            end
        end
    end

    if #drawQueue > 1 then
        table.sort(drawQueue, function(a, b) return a.depth < b.depth end)
    end
    local rendered = 0
    for i = 1, #drawQueue do
        local e = drawQueue[i]
        if KL.EnclaveWorld and type(KL.EnclaveWorld.applyRenderFacing) == "function" then
            pcall(KL.EnclaveWorld.applyRenderFacing, e.actor)
        end
        if type(e.actor.renderShadow) == "function" then
            pcall(function() e.actor:renderShadow(e.ax, e.ay, e.az) end)
        end
        if type(e.actor.render) == "function" then
            local okRen = pcall(function() e.actor:render(e.ax, e.ay, e.az, e.light, true, false, nil) end)
            if okRen then
                rendered = rendered + 1
            end
        end
    end
    stats.lastRendered = rendered
    stats.totalRendered = (stats.totalRendered or 0) + rendered
end

local function renderLivingNPCs()
    pcall(renderLivingNPCsImpl)
end

local function onWeaponSwingImpl(character, weapon)
    if not character or not weapon then
        return
    end
    local localPlayer = getLocalPlayer()
    if localPlayer and character ~= localPlayer then
        return
    end
    local isRanged = false
    if type(weapon.isRanged) == "function" then
        local ok, res = pcall(function() return weapon:isRanged() end)
        if ok then isRanged = res == true end
    end
    if isRanged then
        local cx, cy = readXY(character)
        if not cx then
            return
        end
        KL.Sync.sendToServer(KL.Sync.CMD.REPORT_NOISE, {
            x = cx,
            y = cy,
            amount = 28,
            radius = 200,
            source = "gunshot",
        })
    end
end

local function onWeaponSwing(character, weapon)
    pcall(onWeaponSwingImpl, character, weapon)
end

local function checkDiegeticSignifiersImpl()
    local player = getLocalPlayer()
    if not player or not KL.Infrastructure then
        return
    end
    local px, py = readXY(player)
    if not px then
        return
    end
    local sid = KL.Infrastructure.getSectorIdForCoords(px, py)
    if sid then
        local sec = KL.Infrastructure.getSector(sid)
        if sec and sec.power then
            local cur = sec.power.status
            local prev = _lastSectorPower[sid]
            if prev ~= nil and prev ~= cur then
                local msg = nil
                if cur == "ONLINE" then
                    msg = "The distant grid hums back to life across " .. sec.name .. "."
                elseif cur == "DEGRADED" then
                    msg = "Lights flicker unevenly across " .. sec.name .. " - substation brownout."
                elseif cur == "OVERRIDE" then
                    msg = "A harsh backup engine roars online at the " .. sec.name .. " station."
                elseif cur == "TRIPPED" then
                    msg = "Breakers tripped across " .. sec.name .. " - substation offline."
                elseif cur == "OFFLINE" then
                    msg = "Streetlights blink out across " .. sec.name .. "."
                end
                if msg and type(player.Say) == "function" then
                    pcall(function() player:Say(msg) end)
                end
                if type(getSoundManager) == "function" then
                    local okSM, sm = pcall(getSoundManager)
                    if okSM and sm and type(sm.PlaySound) == "function" then
                        pcall(function() sm:PlaySound("LightSwitch", false, 0.35) end)
                    end
                end
            end
            _lastSectorPower[sid] = cur
        end
    end

    -- Surface one-time campaign onboarding beacon on a fresh save
    if KL.State and type(KL.State.getRoot) == "function" then
        local root = KL.State.getRoot()
        if root and root.onboardingShown ~= true then
            root.onboardingShown = true
            if KL.Radio and type(KL.Radio.broadcast) == "function" and type(root.radioFeed) == "table" and #root.radioFeed == 0 then
                KL.Radio.broadcast("NET",
                    "Automated beacon active. Press [E] near survivors to talk, or right-click -> Knox Legacy for Operations & Intel.",
                    sid, { x = px, y = py })
            end
            if type(player.Say) == "function" then
                pcall(function()
                    player:Say("94.6 MHz beacon live. Press [E] near survivors to talk, or right-click -> Knox Legacy for Operations & Intel.")
                end)
            end
        end
    end

    -- Surface latest 94.6 MHz radio bulletin when player carries a receiver
    if KL.Radio and KL.Radio.playerHasReceiver(player) then
        local recent = KL.Radio.getRecentBulletins(1)
        if #recent > 0 and recent[1].hour > _lastRadioHour then
            if _lastRadioHour >= 0 and type(player.Say) == "function" then
                pcall(function()
                    player:Say("[" .. KL.Radio.FREQUENCY_MHZ .. " MHz] " .. recent[1].message)
                end)
            end
            _lastRadioHour = recent[1].hour
        end
    end
end

local function checkDiegeticSignifiers()
    pcall(checkDiegeticSignifiersImpl)
end

local function onClientGameBoot()
    pcall(function()
        KL.DebugFlags = KL.DebugFlags or {}
    end)
end

local function onClientMainMenuEnter()
    pcall(function()
        _lastSectorPower = {}
        _lastRadioHour = -1
        _modelRefreshFrame = {}
    end)
end

local function onClientGameStart()
    pcall(function()
        if KL.Util and type(KL.Util.isClientSide) == "function" and KL.Util.isClientSide() then
            if KL.Sync and type(KL.Sync.sendToServer) == "function" and KL.Sync.CMD then
                KL.Sync.sendToServer(KL.Sync.CMD.REQ_FULL_SYNC, {})
            end
        end
    end)
end

KL.ClientMain.getNearestInteractableNpc = _etalk.getNearestInteractableNpc
KL.ClientMain.canTriggerETalk = _etalk.canTriggerETalk
KL.ClientMain.onKeyPressed = onKeyPressed
KL.ClientMain.drawDebugOverlays = drawDebugOverlays
KL.ClientMain.formatCompanionHudLine = formatCompanionHudLine
KL.ClientMain.drawCompanionStatusHud = drawCompanionStatusHud
KL.ClientMain.formatCompassBearing = formatCompassBearing
KL.ClientMain.formatVisualStatePill = formatVisualStatePill
KL.ClientMain.heatColorGradient = heatColorGradient

if type(Events) == "table" then
    if Events.OnGameBoot and type(Events.OnGameBoot.Add) == "function" then
        pcall(Events.OnGameBoot.Add, onClientGameBoot)
    end
    if Events.OnMainMenuEnter and type(Events.OnMainMenuEnter.Add) == "function" then
        pcall(Events.OnMainMenuEnter.Add, onClientMainMenuEnter)
    end
    if Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        pcall(Events.OnGameStart.Add, onClientGameStart)
    end
    if Events.EveryOneMinute and type(Events.EveryOneMinute.Add) == "function" then
        pcall(Events.EveryOneMinute.Add, checkDiegeticSignifiers)
    end
    if Events.OnWeaponSwing and type(Events.OnWeaponSwing.Add) == "function" then
        pcall(Events.OnWeaponSwing.Add, onWeaponSwing)
    end
    if Events.OnKeyPressed and type(Events.OnKeyPressed.Add) == "function" then
        pcall(Events.OnKeyPressed.Add, onKeyPressed)
    end
    if Events.OnPreUIDraw and type(Events.OnPreUIDraw.Add) == "function" then
        pcall(Events.OnPreUIDraw.Add, drawDebugOverlays)
    elseif Events.OnPostUIDraw and type(Events.OnPostUIDraw.Add) == "function" then
        pcall(Events.OnPostUIDraw.Add, drawDebugOverlays)
    end
    if Events.OnPostRender and type(Events.OnPostRender.Add) == "function" then
        pcall(Events.OnPostRender.Add, renderLivingNPCs)
    end
end
