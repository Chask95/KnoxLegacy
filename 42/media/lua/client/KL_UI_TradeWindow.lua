-- KL_UI_TradeWindow.lua
-- Player-facing Trade & Request Terminal for interacting with enclave
-- survivors, viewing trust tiers and tactical standing, fulfilling requests,
-- managing escorts, and executing structured catalog trades.

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "KL_Core"
pcall(require, "KL_Factions")
require "KL_Radio"
require "KL_NPC_Brain"
require "KL_NPC_Dialogue"
require "KL_MultiplayerSync"
pcall(require, "KL_AI_Tactics")
pcall(require, "KL_UI_Theme")
pcall(require, "KL_UI_Gamepad")

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.TradeUI = KnoxLegacy.TradeUI or {}

local KL = KnoxLegacy
local TradeUI = KL.TradeUI

local function getTheme()
    return KL.UITheme
end

local function makeRgb(r, g, b)
    return { r, g, b, r = r, g = g, b = b }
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

local function affinityColor(score)
    local s = tonumber(score) or 0
    if s >= 80 then
        return 0.22, 0.92, 0.56
    elseif s >= 60 then
        return 0.46, 0.90, 0.46
    elseif s >= 35 then
        return 0.38, 0.80, 0.94
    elseif s >= 15 then
        return 0.96, 0.74, 0.28
    end
    return 0.96, 0.36, 0.32
end

-------------------------------------------------------------------------------
-- Thin nil-safe forwarders to KnoxLegacy.UITheme (no duplicated fallback logic)
-------------------------------------------------------------------------------
local function tierColor(tier)
    local T = getTheme()
    if T and type(T.tierColor) == "function" then return T.tierColor(tier) end
    return 0.62, 0.70, 0.78
end

local function postureColor(posture)
    local T = getTheme()
    if T and type(T.postureColor) == "function" then return T.postureColor(posture) end
    return 0.36, 0.90, 0.66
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
    return 16, 16, prefW or 740, prefH or 620
end

local function fontHeight(font)
    local T = getTheme()
    if T and type(T.fontHeight) == "function" then return T.fontHeight(font) end
    return 15
end

local function measureText(font, text)
    local T = getTheme()
    if T and type(T.measureText) == "function" then return T.measureText(font, text) end
    return #tostring(text or "") * 7
end

local function measurePill(font, text)
    local T = getTheme()
    if T and type(T.measurePill) == "function" then return T.measurePill(font, text) end
    return math.floor(measureText(font, text)) + 14
end

local function wrapText(font, text, maxW, maxLines)
    local T = getTheme()
    if T and type(T.wrapText) == "function" then return T.wrapText(font, text, maxW, maxLines) end
    local s = tostring(text or "")
    return (#s > 0) and { s } or {}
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

local function rolePillColor(role)
    local r = string.upper(tostring(role or ""))
    if r == "TRADER" then
        return 0.30, 0.86, 0.62
    elseif r == "LEADER" then
        return 0.96, 0.78, 0.28
    elseif r == "GUARD" then
        return 0.92, 0.44, 0.34
    elseif r == "MEDIC" then
        return 0.36, 0.88, 0.92
    elseif r == "SCOUT" then
        return 0.62, 0.72, 0.98
    end
    return 0.56, 0.66, 0.76
end

local function readSquadPosture(enclaveId)
    local tactics = KL.AITactics
    if not tactics or type(tactics.getSquadBoard) ~= "function" then
        return nil
    end
    local ok, board = pcall(tactics.getSquadBoard, enclaveId)
    if ok and type(board) == "table" and board.posture then
        return string.upper(tostring(board.posture))
    end
    return nil
end

local function readMemorySummary(enclave, playerId)
    local tactics = KL.AITactics
    if not tactics or type(tactics.getMemorySummary) ~= "function" then
        return nil
    end
    local ok, mem = pcall(tactics.getMemorySummary, enclave, playerId)
    if ok and type(mem) == "table" then
        return mem
    end
    return nil
end

local function readAgentAmmoInfo(agent)
    if not agent then
        return nil
    end
    if KL.NPCBrain and type(KL.NPCBrain.getAgentAmmoInfo) == "function" then
        local ok, info = pcall(KL.NPCBrain.getAgentAmmoInfo, agent)
        if ok and type(info) == "table" then
            return info
        end
    end
    local magCap = tonumber(agent.magCapacity) or 0
    local maxRes = tonumber(agent.maxReserveAmmo) or 0
    local isRanged = (agent.primaryRangedType ~= nil) or (magCap > 0) or (maxRes > 0)
    if not isRanged then
        return {
            isRanged = false,
            magRounds = 0,
            magCapacity = 0,
            reserveAmmo = 0,
            maxReserveAmmo = 0,
            total = 0,
            outOfAmmo = false,
        }
    end
    local mag = math.max(0, math.floor(tonumber(agent.magRounds) or 0))
    local res = math.max(0, math.floor(tonumber(agent.reserveAmmo) or 0))
    local out = (agent.outOfAmmo == true) or (mag <= 0 and res <= 0)
    return {
        isRanged = true,
        magRounds = mag,
        magCapacity = magCap,
        reserveAmmo = res,
        maxReserveAmmo = maxRes,
        total = mag + res,
        outOfAmmo = out,
    }
end

local function readAgentHealth(agent)
    if not agent then
        return 0, "KIA", 0.90, 0.25, 0.25
    end
    local rawHp = nil
    if KL.NPCBrain and type(KL.NPCBrain.getAgentHealth) == "function" then
        local ok, val = pcall(KL.NPCBrain.getAgentHealth, agent)
        if ok and type(val) == "number" then
            rawHp = val
        end
    end
    if rawHp == nil and agent.id and KL.EnclaveWorld and type(KL.EnclaveWorld.getActor) == "function" then
        local okA, actor = pcall(KL.EnclaveWorld.getActor, agent.id)
        if okA and actor and KL.Util and type(KL.Util.hasMethod) == "function" and type(KL.Util.safeCall) == "function" then
            if KL.Util.hasMethod(actor, "isDead") then
                local okD, isDead = KL.Util.safeCall(actor, "isDead")
                if okD and isDead == true then
                    rawHp = 0
                end
            end
            if rawHp == nil and KL.Util.hasMethod(actor, "getBodyDamage") then
                local okB, bd = KL.Util.safeCall(actor, "getBodyDamage")
                if okB and bd and KL.Util.hasMethod(bd, "getOverallBodyHealth") then
                    local okH, bh = KL.Util.safeCall(bd, "getOverallBodyHealth")
                    if okH and type(bh) == "number" then
                        rawHp = bh
                    end
                end
            end
            if rawHp == nil and KL.Util.hasMethod(actor, "getHealth") then
                local okH, ah = KL.Util.safeCall(actor, "getHealth")
                if okH and type(ah) == "number" then
                    rawHp = ah * 100
                end
            end
        end
    end
    if rawHp == nil then
        if agent.dead == true then
            rawHp = 0
        elseif type(agent.health) == "number" then
            rawHp = agent.health
        else
            local inj = (type(agent.needs) == "table" and tonumber(agent.needs.injury)) or 0
            rawHp = math.floor((1 - inj) * 100)
        end
    end
    local hp = KL.Util.clamp(math.floor((tonumber(rawHp) or 0) + 0.5), 0, 100)
    if hp <= 0 or agent.dead == true then
        return 0, "KIA", 0.90, 0.25, 0.25
    elseif hp < 30 then
        return hp, "CRITICAL", 0.95, 0.34, 0.30
    elseif hp < 65 then
        return hp, "INJURED", 0.96, 0.72, 0.26
    end
    return hp, "HEALTHY", 0.30, 0.88, 0.56
end

TradeUI.readAgentHealth = readAgentHealth

local function buildCompanionHint(agent, comp, pendingSwapConfirm)
    if comp.isCompanion then
        return string.format("%s is your active companion (Cap 1). Toggle behavior or share supplies.", tostring(agent.name or "Survivor")),
            0.78, 0.96, 0.84
    elseif pendingSwapConfirm and comp.otherCompanion then
        return string.format("Confirm: Dismiss %s and recruit %s? (Hard cap: 1 companion)",
            tostring(comp.otherCompanion.name or "current companion"), tostring(agent.name or "Survivor")),
            1.0, 0.82, 0.44
    elseif comp.canRecruit and comp.otherCompanion then
        return string.format("Eligible! Swapping dismisses %s (retains affinity) and recruits %s.",
            tostring(comp.otherCompanion.name or "current companion"), tostring(agent.name or "Survivor")),
            0.96, 0.86, 0.54
    elseif comp.canRecruit then
        return string.format("%s is ready to join you as your active companion.", tostring(agent.name or "Survivor")),
            0.78, 0.96, 0.84
    elseif comp.factionHostile then
        return "Cannot bond or recruit while faction/enclave is HOSTILE.",
            0.96, 0.56, 0.50
    end
    return string.format("Build rapport, trade, or help camp to reach Affinity %d+ (or ALLIED) to recruit.", comp.threshold),
        0.76, 0.84, 0.88
end

local function buildRequestHint(enclave, tier)
    local hasReq = enclave and enclave.activeRequest and not enclave.activeRequest.completed
    if hasReq then
        return "Request: " .. tostring(enclave.activeRequest.summary or "Supply assistance needed"),
            0.98, 0.92, 0.74, true
    elseif tier == "HOSTILE" or tier == "WARY" then
        return "Tip: Bring 2 basic supplies (Beans / Scrap / Elec Scrap) to Broker Truce.",
            0.96, 0.80, 0.58, false
    end
    return "No active camp request right now.", 0.76, 0.82, 0.86, false
end

function TradeUI.getCompanionInfo(agent, enclave, playerObj, playerId)
    local threshold = (KL.NPCBrain and tonumber(KL.NPCBrain.RECRUIT_AFFINITY_THRESHOLD)) or 60
    local tier = (enclave and KL.NPCBrain and type(KL.NPCBrain.getRelationTier) == "function")
        and tostring(KL.NPCBrain.getRelationTier(enclave, playerId) or "NEUTRAL") or "NEUTRAL"
    local affinity = 20
    if agent and KL.NPCBrain and type(KL.NPCBrain.getAgentAffinity) == "function" then
        local okA, val = pcall(KL.NPCBrain.getAgentAffinity, agent, playerObj or playerId)
        if okA and type(val) == "number" then
            affinity = val
        end
    elseif agent and type(agent.affinity) == "number" then
        affinity = agent.affinity
    end
    affinity = KL.Util.clamp(math.floor(affinity + 0.5), 0, 100)

    local activeCompanion = (KL.NPCBrain and type(KL.NPCBrain.getActiveEscort) == "function")
        and KL.NPCBrain.getActiveEscort(playerObj) or nil
    local isCompanion = false
    if agent then
        if agent.escortPlayerId ~= nil and agent.escortPlayerId == playerId then
            isCompanion = true
        elseif activeCompanion and activeCompanion.id == agent.id then
            isCompanion = true
        end
    end
    local otherCompanion = (activeCompanion and agent and activeCompanion.id ~= agent.id) and activeCompanion or nil

    local factionHostile = (tier == "HOSTILE")
    if not factionHostile and agent and KL.Factions and type(KL.Factions.getFactionForAgent) == "function"
        and type(KL.Factions.isHostile) == "function" then
        local okF, af = pcall(KL.Factions.getFactionForAgent, agent, enclave)
        if okF and af then
            local okH, h = pcall(KL.Factions.isHostile, "PLAYER", af)
            if okH and h == true then
                factionHostile = true
            end
        end
    end

    local canRecruit = false
    local recruitReason = nil
    if agent and KL.NPCBrain and type(KL.NPCBrain.canRecruitCompanion) == "function" then
        local okC, elig, rsn, info = pcall(KL.NPCBrain.canRecruitCompanion, agent.id, playerObj)
        if okC then
            canRecruit = (elig == true)
            recruitReason = rsn
            if type(info) == "table" then
                if type(info.affinity) == "number" then
                    affinity = KL.Util.clamp(math.floor(info.affinity + 0.5), 0, 100)
                end
                if type(info.threshold) == "number" then
                    threshold = info.threshold
                end
                if info.factionHostile == true then
                    factionHostile = true
                end
                if info.existingCompanion and info.existingCompanion.id ~= agent.id then
                    otherCompanion = info.existingCompanion
                end
            end
        end
    elseif agent then
        canRecruit = (agent.recruitable ~= false) and (not factionHostile)
            and (tier == "ALLIED" or affinity >= threshold)
    end

    local mode = string.upper(tostring((agent and agent.companionMode) or "FOLLOW"))
    if mode ~= "WAIT" then mode = "FOLLOW" end
    local stance = string.upper(tostring((agent and agent.companionStance) or "AGGRESSIVE"))
    if stance ~= "PASSIVE" then stance = "AGGRESSIVE" end

    return {
        affinity = affinity,
        threshold = threshold,
        tier = tier,
        isCompanion = isCompanion,
        activeCompanion = activeCompanion,
        otherCompanion = otherCompanion,
        canRecruit = canRecruit,
        recruitReason = recruitReason,
        factionHostile = factionHostile,
        mode = mode,
        stance = stance,
    }
end

-------------------------------------------------------------------------------
-- Window Definition
-------------------------------------------------------------------------------
if type(ISCollapsableWindow) == "table" and type(ISCollapsableWindow.derive) == "function" then
    TradeUI.Window = ISCollapsableWindow:derive("KL_TradeWindow")
    local Win = TradeUI.Window

    function Win:new(x, y, w, h, agentId)
        local o = ISCollapsableWindow.new(self, x, y, w, h)
        o.title = KL.Util.safeText("UI_KL_TradeTitle", "Knox Legacy - Trade & Request Terminal")
        o.resizable = false
        o.moveWithMouse = true
        styleWindow(o)
        o.agentId = agentId
        o.catalogButtons = {}
        o.actionButtons = {}
        o.companionButtons = {}
        o.companionRows = {}
        o.pendingSwapConfirm = false
        o:setWantKeyEvents(false)
        return o
    end

    function Win:getLayoutMetrics(catalog, isCompanion, compLinesCount, reqLinesCount)
        local font = UIFont and UIFont.Small or nil
        local fontMed = (UIFont and UIFont.Medium) or font
        local fSmH = fontHeight(font)
        local fMedH = fontHeight(fontMed)
        local pillH = math.max(16, fSmH + 2)
        local barH = 8
        local pad = 12
        local cardX = pad
        local cardW = math.max(360, self.width - pad * 2)
        local innerX = cardX + 12
        local innerW = cardW - 22

        -- 1. Hero Card dynamic row geometry (zero bar/pill overlap at any font size)
        local heroY = 26
        local row1Y = heroY + 6
        local row2Y = row1Y + math.max(fMedH, pillH) + 5
        local hpRowY = row2Y + math.max(fSmH, pillH) + 6
        local hpBarY = hpRowY + math.max(fSmH, pillH) + 3
        local row3Y = hpBarY + barH + 6
        local barY = row3Y + math.max(fSmH, pillH) + 3
        local row4Y = barY + barH + 6
        local affBarY = row4Y + math.max(fSmH, pillH) + 3
        local row5Y = affBarY + barH + 6
        local heroH = (row5Y - heroY) + fSmH + 7

        -- 2. Companion Actions Card
        local compY = heroY + heroH + 6
        local compHdrH = math.max(fSmH, pillH)
        local compTextY = compY + 5 + compHdrH + 4
        local cLines = math.max(1, math.min(2, tonumber(compLinesCount) or 1))
        local compBtnH = math.max(22, fSmH + 7)
        local compBtn1Y = compTextY + cLines * (fSmH + 2) + 5
        local compBtn2Y = compBtn1Y + compBtnH + 5
        local compH = isCompanion
            and ((compBtn2Y - compY) + compBtnH + 7)
            or ((compBtn1Y - compY) + compBtnH + 7)

        -- 3. Request & Diplomacy Card (supports 2 wrapped lines without clipping)
        local reqY = compY + compH + 6
        local reqHdrH = math.max(fSmH, pillH)
        local reqTextY = reqY + 5 + reqHdrH + 4
        local rLines = math.max(1, math.min(2, tonumber(reqLinesCount) or 1))
        local reqBtnH = math.max(23, fSmH + 7)
        local reqBtnY = reqTextY + rLines * (fSmH + 2) + 5
        local reqH = (reqBtnY - reqY) + reqBtnH + 7

        -- 4. Enclave Trade Catalog Card (dynamic Trade button width from max label)
        local catY = reqY + reqH + 6
        local catH = math.max(130, self.height - catY - 10)
        local catHdrH = math.max(fSmH, pillH)
        local rowStartY = catY + 6 + catHdrH + 5
        local catList = (type(catalog) == "table") and catalog or {}
        local count = math.max(1, (#catList > 0) and #catList or (tonumber(catalog) or 7))

        local maxLblW = 0
        for i = 1, #catList do
            local r = catList[i]
            if r then
                local wLbl = measureText(font, "Trade: " .. tostring(r.costDesc or ""))
                if wLbl > maxLblW then
                    maxLblW = wLbl
                end
            end
        end
        local maxAllowedBtnW = math.floor(cardW * 0.42)
        local tradeBtnW = math.min(maxAllowedBtnW, math.max(152, math.floor(maxLblW + 22)))
        local tradeBtnX = cardX + cardW - 10 - tradeBtnW

        local availH = math.max(60, (catY + catH - 6) - rowStartY)
        local minStep = math.max(18, pillH + 2)
        local rowStep = math.min(30, math.max(minStep, math.floor(availH / count)))
        local btnH = math.min(math.max(20, fSmH + 5), math.max(16, rowStep - 3))

        return {
            fSmH = fSmH,
            fMedH = fMedH,
            pillH = pillH,
            barH = barH,
            pad = pad,
            cardX = cardX,
            cardW = cardW,
            innerX = innerX,
            innerW = innerW,
            heroY = heroY,
            heroH = heroH,
            row1Y = row1Y,
            row2Y = row2Y,
            hpRowY = hpRowY,
            hpBarY = hpBarY,
            row3Y = row3Y,
            barY = barY,
            row4Y = row4Y,
            affBarY = affBarY,
            row5Y = row5Y,
            compY = compY,
            compH = compH,
            compTextY = compTextY,
            compBtn1Y = compBtn1Y,
            compBtn2Y = compBtn2Y,
            compBtnH = compBtnH,
            reqY = reqY,
            reqH = reqH,
            reqTextY = reqTextY,
            reqBtnY = reqBtnY,
            reqBtnH = reqBtnH,
            catY = catY,
            catH = catH,
            rowStartY = rowStartY,
            rowStep = rowStep,
            btnH = btnH,
            tradeBtnW = tradeBtnW,
            tradeBtnX = tradeBtnX,
        }
    end

    function Win:getContext()
        local agent = (self.agentId and KL.NPCBrain and type(KL.NPCBrain.getAgent) == "function")
            and KL.NPCBrain.getAgent(self.agentId)
            or nil
        local enclave = (agent and KL.NPCBrain and type(KL.NPCBrain.getEnclave) == "function")
            and KL.NPCBrain.getEnclave(agent.enclaveId)
            or nil
        local playerObj = getLocalPlayer()
        local playerId = KL.Util.getPlayerId(playerObj)
        return agent, enclave, playerObj, playerId
    end

    function Win:clearDynamicButtons()
        local lists = { self.catalogButtons, self.actionButtons, self.companionButtons }
        for li = 1, #lists do
            local arr = lists[li]
            if type(arr) == "table" then
                for i = 1, #arr do
                    local btn = arr[i]
                    if btn and type(self.removeChild) == "function" then
                        pcall(function() self:removeChild(btn) end)
                    end
                end
            end
        end
        self.catalogButtons = {}
        self.actionButtons = {}
        self.companionButtons = {}
        self.companionRows = {}
    end

    function Win:addButtonRow(specs, lay, rowY, btnH, targetList)
        local created = {}
        if type(specs) ~= "table" or #specs == 0 then
            return created
        end
        local font = UIFont and UIFont.Small or nil
        local gap = 8
        local widths = {}
        local totalPref = 0
        for i = 1, #specs do
            local measured = math.floor(measureText(font, specs[i].label) + 20)
            local wPref = math.max(specs[i].prefW or 100, measured)
            widths[i] = wPref
            totalPref = totalPref + wPref
        end
        local maxRowW = lay.innerW - 2
        local totalNeeded = totalPref + gap * math.max(0, #specs - 1)
        local scale = (totalNeeded > maxRowW and totalPref > 0)
            and ((maxRowW - gap * math.max(0, #specs - 1)) / totalPref) or 1.0

        local bx = lay.innerX
        local rowRightLim = lay.cardX + lay.cardW - 10
        for i = 1, #specs do
            local sp = specs[i]
            local bw = math.max(76, math.floor(widths[i] * scale))
            if bx + bw > rowRightLim then
                bw = math.max(64, rowRightLim - bx)
            end
            local btn = ISButton:new(bx, rowY, bw, btnH, sp.label, self, sp.fn)
            btn:initialise()
            styleButton(btn, sp.variant)
            btn:setEnable(sp.enabled == true)
            btn._klGpTag = sp.gpTag
            self:addChild(btn)
            targetList[#targetList + 1] = btn
            created[#created + 1] = btn
            bx = bx + bw + gap
        end
        return created
    end

    function Win:rebuildControls()
        self:clearDynamicButtons()
        if type(ISButton) ~= "table" then
            return
        end
        local agent, enclave, playerObj, playerId = self:getContext()
        if not agent or not enclave then
            return
        end

        local comp = TradeUI.getCompanionInfo(agent, enclave, playerObj, playerId)
        if comp.isCompanion or not comp.otherCompanion then
            self.pendingSwapConfirm = false
        end

        local catalog = (KL.Dialogue and type(KL.Dialogue.getTradeCatalog) == "function")
            and KL.Dialogue.getTradeCatalog(enclave, playerId)
            or {}
        local font = UIFont and UIFont.Small or nil
        local innerW = math.max(360, self.width - 24) - 22
        local compMsg = buildCompanionHint(agent, comp, self.pendingSwapConfirm)
        local reqMsg = buildRequestHint(enclave, comp.tier)
        local compLines = wrapText(font, compMsg, innerW, 2)
        local reqLines = wrapText(font, reqMsg, innerW, 2)
        local lay = self:getLayoutMetrics(catalog, comp.isCompanion, #compLines, #reqLines)

        -- 1. Companion Actions Buttons (wired into self.companionRows for Gamepad + M&K)
        if comp.isCompanion then
            local nextMode = (comp.mode == "WAIT") and "FOLLOW" or "WAIT"
            local modeLbl = (comp.mode == "WAIT") and "Mode: Wait Here" or "Mode: Follow"
            local nextStance = (comp.stance == "PASSIVE") and "AGGRESSIVE" or "PASSIVE"
            local stanceLbl = (comp.stance == "PASSIVE") and "Stance: Passive" or "Stance: Aggressive"

            local row1Specs = {
                {
                    label = modeLbl,
                    prefW = 166,
                    variant = (comp.mode == "WAIT") and "warn" or "primary",
                    enabled = true,
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.COMPANION_COMMAND) or "COMPANION_COMMAND"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                            cmdType = "MODE",
                            value = nextMode,
                        })
                        self:rebuildControls()
                    end,
                },
                {
                    label = stanceLbl,
                    prefW = 176,
                    variant = (comp.stance == "PASSIVE") and "secondary" or "warn",
                    enabled = true,
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.COMPANION_COMMAND) or "COMPANION_COMMAND"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                            cmdType = "STANCE",
                            value = nextStance,
                        })
                        self:rebuildControls()
                    end,
                },
                {
                    label = "Dismiss Companion",
                    gpTag = "ESCORT",
                    prefW = 166,
                    variant = "danger",
                    enabled = true,
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.DISMISS_ESCORT) or "DISMISS_ESCORT"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                        })
                        self:rebuildControls()
                    end,
                },
            }
            local row2Specs = {
                {
                    label = "Give Bandage (+Heal/+Aff)",
                    prefW = 200,
                    variant = "success",
                    enabled = true,
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.COMPANION_SHARE) or "COMPANION_SHARE"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                            direction = "GIVE_MED",
                        })
                        self:rebuildControls()
                    end,
                },
                {
                    label = "Give Rations (+Aff)",
                    prefW = 164,
                    variant = "primary",
                    enabled = true,
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.COMPANION_SHARE) or "COMPANION_SHARE"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                            direction = "GIVE_FOOD",
                        })
                        self:rebuildControls()
                    end,
                },
                {
                    label = "Give Ammo (+12 rds)",
                    prefW = 172,
                    variant = "warn",
                    enabled = true,
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.COMPANION_SHARE) or "COMPANION_SHARE"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                            direction = "GIVE_AMMO",
                        })
                        self:rebuildControls()
                    end,
                },
            }
            local r1 = self:addButtonRow(row1Specs, lay, lay.compBtn1Y, lay.compBtnH, self.companionButtons)
            local r2 = self:addButtonRow(row2Specs, lay, lay.compBtn2Y, lay.compBtnH, self.companionButtons)
            if #r1 > 0 then self.companionRows[#self.companionRows + 1] = r1 end
            if #r2 > 0 then self.companionRows[#self.companionRows + 1] = r2 end
        elseif self.pendingSwapConfirm == true and comp.otherCompanion then
            local confirmSpecs = {
                {
                    label = "Confirm Swap",
                    gpTag = "ESCORT",
                    prefW = 168,
                    variant = "danger",
                    enabled = true,
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.SWAP_COMPANION) or "SWAP_COMPANION"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                            enclaveId = enclave.id,
                            forceSwap = true,
                        })
                        self.pendingSwapConfirm = false
                        self:rebuildControls()
                    end,
                },
                {
                    label = "Cancel",
                    prefW = 120,
                    variant = "secondary",
                    enabled = true,
                    fn = function()
                        self.pendingSwapConfirm = false
                        self:rebuildControls()
                    end,
                },
            }
            local r1 = self:addButtonRow(confirmSpecs, lay, lay.compBtn1Y, lay.compBtnH, self.companionButtons)
            if #r1 > 0 then self.companionRows[#self.companionRows + 1] = r1 end
        else
            local compSpecs = {}
            compSpecs[#compSpecs + 1] = {
                label = "Talk / Build Rapport",
                prefW = 178,
                variant = "primary",
                enabled = (comp.tier ~= "HOSTILE" and not comp.factionHostile),
                fn = function()
                    local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.NPC_INTERACT) or "NPC_INTERACT"
                    KL.Sync.sendToServer(cmd, {
                        agentId = self.agentId,
                        enclaveId = enclave.id,
                        optionId = "chat_bond",
                    })
                    self:rebuildControls()
                end,
            }
            if comp.otherCompanion then
                local curName = tostring(comp.otherCompanion.name or "Current")
                if #curName > 16 then
                    curName = string.sub(curName, 1, 13) .. "..."
                end
                compSpecs[#compSpecs + 1] = {
                    label = "Swap Companion (Dismiss " .. curName .. ")",
                    gpTag = "ESCORT",
                    prefW = 290,
                    variant = "warn",
                    enabled = (comp.canRecruit == true),
                    fn = function()
                        self.pendingSwapConfirm = true
                        self:rebuildControls()
                    end,
                }
            else
                compSpecs[#compSpecs + 1] = {
                    label = "Recruit Companion",
                    gpTag = "ESCORT",
                    prefW = 178,
                    variant = "success",
                    enabled = (comp.canRecruit == true),
                    fn = function()
                        local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.RECRUIT_ESCORT) or "RECRUIT_ESCORT"
                        KL.Sync.sendToServer(cmd, {
                            agentId = self.agentId,
                            enclaveId = enclave.id,
                        })
                        self:rebuildControls()
                    end,
                }
            end
            local r1 = self:addButtonRow(compSpecs, lay, lay.compBtn1Y, lay.compBtnH, self.companionButtons)
            if #r1 > 0 then self.companionRows[#self.companionRows + 1] = r1 end
        end

        -- 2. Request & Diplomacy Actions
        local tier = comp.tier
        local hasReq = enclave.activeRequest and not enclave.activeRequest.completed
        local activeCall = (KL.Radio and type(KL.Radio.getActiveDistressForEnclave) == "function")
            and KL.Radio.getActiveDistressForEnclave(enclave.id)
            or nil

        local specs = {}
        specs[#specs + 1] = {
            label = "Fulfill Request",
            gpTag = "REQUEST",
            prefW = 124,
            variant = "success",
            enabled = (hasReq and tier ~= "HOSTILE"),
            fn = function()
                local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.NPC_INTERACT) or "NPC_INTERACT"
                KL.Sync.sendToServer(cmd, {
                    agentId = self.agentId,
                    enclaveId = enclave.id,
                    optionId = "fulfill_request",
                })
                self:rebuildControls()
            end,
        }

        if tier == "HOSTILE" or tier == "WARY" then
            specs[#specs + 1] = {
                label = "Broker Truce",
                gpTag = "TRUCE",
                prefW = 122,
                variant = "warn",
                enabled = true,
                fn = function()
                    local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.BROKER_TRUCE) or "BROKER_TRUCE"
                    KL.Sync.sendToServer(cmd, {
                        enclaveId = enclave.id,
                    })
                    self:rebuildControls()
                end,
            }
        end

        if tier == "ALLIED" then
            specs[#specs + 1] = {
                label = "Call Reinforcements",
                prefW = 148,
                variant = "primary",
                enabled = true,
                fn = function()
                    local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.CALL_REINFORCEMENTS) or "CALL_REINFORCEMENTS"
                    KL.Sync.sendToServer(cmd, {})
                    self:rebuildControls()
                end,
            }
        end

        if activeCall and tier ~= "HOSTILE" then
            specs[#specs + 1] = {
                label = "Answer Distress",
                prefW = 128,
                variant = "danger",
                enabled = true,
                fn = function()
                    local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.NPC_INTERACT) or "NPC_INTERACT"
                    KL.Sync.sendToServer(cmd, {
                        agentId = self.agentId,
                        enclaveId = enclave.id,
                        optionId = "answer_distress",
                    })
                    self:rebuildControls()
                end,
            }
        end

        self:addButtonRow(specs, lay, lay.reqBtnY, lay.reqBtnH, self.actionButtons)

        -- 3. Structured Trade Catalog buttons
        for i = 1, #catalog do
            local row = catalog[i]
            local btnText = "Trade: " .. tostring(row.costDesc)
            local itemKey = row.key
            local ry = lay.rowStartY + (i - 1) * lay.rowStep
            local rowH = lay.rowStep - 2
            if ry + rowH > lay.catY + lay.catH - 2 then
                break
            end
            local btnY = ry + math.max(1, math.floor((rowH - lay.btnH) * 0.5))
            local btn = ISButton:new(lay.tradeBtnX, btnY, lay.tradeBtnW, lay.btnH, btnText, self, function()
                local cmd = (KL.Sync and KL.Sync.CMD and KL.Sync.CMD.CATALOG_TRADE) or "CATALOG_TRADE"
                KL.Sync.sendToServer(cmd, {
                    agentId = self.agentId,
                    enclaveId = enclave.id,
                    itemKey = itemKey,
                })
                self:rebuildControls()
            end)
            btn:initialise()
            styleButton(btn, row.available and "primary" or "secondary")
            btn:setEnable(row.available == true)
            self:addChild(btn)
            self.catalogButtons[#self.catalogButtons + 1] = btn
        end
        if KL.UIGamepad and type(KL.UIGamepad.refreshFocus) == "function" then
            KL.UIGamepad.refreshFocus(self)
        end
    end

    function Win:createChildren()
        ISCollapsableWindow.createChildren(self)
        self:rebuildControls()
    end

    function Win:setAgent(agentId)
        self.agentId = agentId
        self.pendingSwapConfirm = false
        self:rebuildControls()
    end

    function Win:prerender()
        ISCollapsableWindow.prerender(self)
        if self.isCollapsed then
            return
        end
        local ok = pcall(function() self:renderBody() end)
        if not ok then
            self:drawText("Trade terminal data unavailable.", 16, 42, 1.0, 0.45, 0.35, 1.0, UIFont and UIFont.Small or nil)
        end
    end

    function Win:render()
        ISCollapsableWindow.render(self)
        if KL.UIGamepad and type(KL.UIGamepad.drawOverlay) == "function" then
            pcall(KL.UIGamepad.drawOverlay, self)
        end
    end

    function Win:renderCompanionCard(font, agent, comp, lay, cx, rightEdge, compLines, cmr, cmg, cmb)
        local compAccent = comp.isCompanion and makeRgb(0.24, 0.90, 0.56)
            or (self.pendingSwapConfirm and makeRgb(0.98, 0.46, 0.28) or makeRgb(0.32, 0.76, 0.94))
        drawCard(self, lay.cardX, lay.compY, lay.cardW, lay.compH, compAccent, nil, nil)

        local cBadge, cbr, cbg, cbb
        if comp.isCompanion then
            cBadge = comp.mode .. " | " .. comp.stance
            cbr, cbg, cbb = (comp.mode == "WAIT") and 0.96 or 0.24, (comp.mode == "WAIT") and 0.76 or 0.90, (comp.mode == "WAIT") and 0.26 or 0.56
        elseif self.pendingSwapConfirm and comp.otherCompanion then
            cBadge, cbr, cbg, cbb = "CONFIRM SWAP (CAP 1)", 0.98, 0.42, 0.30
        elseif comp.otherCompanion then
            cBadge = "ACTIVE: " .. tostring(comp.otherCompanion.name or "Companion")
            if #cBadge > 24 then cBadge = string.sub(cBadge, 1, 21) .. "..." end
            cbr, cbg, cbb = 0.96, 0.76, 0.28
        elseif comp.canRecruit then
            cBadge, cbr, cbg, cbb = "READY TO RECRUIT", 0.26, 0.90, 0.56
        else
            cBadge, cbr, cbg, cbb = "MAX 1 COMPANION", 0.58, 0.68, 0.76
        end
        local badgeLeft = drawPillRight(self, cBadge, rightEdge, lay.compY + 5, cbr, cbg, cbb, font, lay.pillH)
        drawSectionHeader(self, "COMPANION ACTIONS", cx, lay.compY + 6, math.max(80, badgeLeft - cx - 4), 0.54, 0.90, 0.96, font)

        for li = 1, #compLines do
            self:drawText(compLines[li], cx, lay.compTextY + (li - 1) * (lay.fSmH + 2), cmr, cmg, cmb, 1.0, font)
        end
    end

    function Win:renderCatalogCard(font, catalog, lay, cx, rightEdge)
        drawCard(self, lay.cardX, lay.catY, lay.cardW, lay.catH, makeRgb(0.28, 0.84, 0.58), nil, nil)

        local availCount = 0
        for i = 1, #catalog do
            if catalog[i] and catalog[i].available then
                availCount = availCount + 1
            end
        end
        local countTxt = string.format("%d/%d AVAILABLE", availCount, #catalog)
        local countW = measureText(font, countTxt)
        drawSectionHeader(self, "ENCLAVE TRADE CATALOG", cx, lay.catY + 6, math.max(80, rightEdge - countW - 10 - cx), 0.44, 0.92, 0.68, font)
        self:drawText(countTxt, rightEdge - countW, lay.catY + 6, 0.68, 0.84, 0.76, 1.0, font)

        for i = 1, #catalog do
            local row = catalog[i]
            local ry = lay.rowStartY + (i - 1) * lay.rowStep
            local rowH = lay.rowStep - 2
            if ry + rowH > lay.catY + lay.catH - 2 then
                break
            end
            if type(self.drawRect) == "function" then
                if (i % 2) == 1 then
                    self:drawRect(cx - 2, ry, lay.innerW + 2, rowH, 0.42, 0.10, 0.14, 0.18)
                else
                    self:drawRect(cx - 2, ry, lay.innerW + 2, rowH, 0.22, 0.05, 0.08, 0.11)
                end
            end

            local textY = ry + math.max(1, math.floor((rowH - lay.fSmH) * 0.5))
            local pillY = ry + math.max(1, math.floor((rowH - lay.pillH) * 0.5))
            local label = tostring(row.label or "")
            if row.available then
                local pillLeft = drawPillRight(self, "AVAILABLE", lay.tradeBtnX - 8, pillY, 0.24, 0.86, 0.52, font, lay.pillH)
                local labelMaxW = math.max(60, pillLeft - cx - 6)
                self:drawText(truncateToWidth(font, label, labelMaxW), cx + 4, textY, 0.90, 0.95, 0.92, 1.0, font)
            else
                local pillLeft = drawPillRight(self, "LOCKED", lay.tradeBtnX - 8, pillY, 0.88, 0.40, 0.32, font, lay.pillH)
                local labelMaxW = math.max(60, pillLeft - cx - 6)
                local reason = tostring(row.reason or "locked")
                local fullLabel = label .. " (" .. reason .. ")"
                self:drawText(truncateToWidth(font, fullLabel, labelMaxW), cx + 4, textY, 0.58, 0.62, 0.66, 1.0, font)
            end
        end
    end

    function Win:renderHeroCard(font, fontMed, agent, enclave, comp, lay, cx, rightEdge, score, tr, tg, tb, archLabel, posture, mem, ammo)
        local tier = comp.tier
        drawCard(self, lay.cardX, lay.heroY, lay.cardW, lay.heroH, makeRgb(tr, tg, tb), nil, nil)

        -- Row 1: Camp Name + right-aligned Posture & Archetype pills (ZERO overlap)
        local rightCursor = rightEdge
        if posture then
            local pr, pg, pb = postureColor(posture)
            rightCursor = drawPillRight(self, posture, rightCursor, lay.row1Y, pr, pg, pb, font, lay.pillH)
        end
        local archText = string.upper(tostring(archLabel))
        rightCursor = drawPillRight(self, archText, rightCursor, lay.row1Y, 0.34, 0.72, 0.88, font, lay.pillH)

        local nameMaxW = math.max(60, rightCursor - cx - 4)
        self:drawText(truncateToWidth(fontMed, tostring(enclave.name or "Enclave"), nameMaxW),
            cx, lay.row1Y, 0.96, 0.94, 0.84, 1.0, fontMed)

        -- Row 2: Contact Name + [ROLE] (+ [COMPANION]) + right-aligned Ammo Pill
        local row2Right = rightEdge
        if ammo and ammo.isRanged then
            local ammoTxt, amr, amg, amb
            if ammo.outOfAmmo or (ammo.magRounds <= 0 and ammo.reserveAmmo <= 0) then
                ammoTxt, amr, amg, amb = "OUT OF AMMO [MELEE]", 0.96, 0.34, 0.30
            else
                ammoTxt = string.format("Ammo: %d/%d", ammo.magRounds, ammo.reserveAmmo)
                local capTot = math.max(1, (ammo.magCapacity or 0) + (ammo.maxReserveAmmo or 0))
                if ammo.total > math.max(4, math.floor(capTot * 0.35)) then
                    amr, amg, amb = 0.24, 0.88, 0.54
                else
                    amr, amg, amb = 0.96, 0.76, 0.26
                end
            end
            row2Right = drawPillRight(self, ammoTxt, row2Right, lay.row2Y, amr, amg, amb, font, lay.pillH)
        elseif ammo then
            row2Right = drawPillRight(self, "MELEE", row2Right, lay.row2Y, 0.62, 0.72, 0.80, font, lay.pillH)
        end

        local roleRaw = tostring(agent.role or "survivor")
        local roleTag = string.upper(roleRaw)
        local rr, rg, rb = rolePillColor(roleRaw)
        local contactPrefix = "Contact: " .. tostring(agent.name or "Survivor")
        local pillsReserveW = measurePill(font, roleTag) + 10
            + (comp.isCompanion and (measurePill(font, "COMPANION") + 6) or 0)
        local contactMaxW = math.max(60, (row2Right - cx - 4) - pillsReserveW)
        local contactShown = truncateToWidth(font, contactPrefix, contactMaxW)
        local row2TextY = lay.row2Y + math.max(0, math.floor((lay.pillH - lay.fSmH) * 0.5))
        self:drawText(contactShown, cx, row2TextY, 0.84, 0.90, 0.92, 1.0, font)
        local roleX = cx + math.floor(measureText(font, contactShown)) + 10
        local roleAdv = drawPill(self, roleTag, roleX, lay.row2Y, rr, rg, rb, font, lay.pillH)
        if comp.isCompanion and (roleX + roleAdv + measurePill(font, "COMPANION") <= row2Right + 2) then
            drawPill(self, "COMPANION", roleX + roleAdv, lay.row2Y, 0.26, 0.90, 0.56, font, lay.pillH)
        end

        -- Row 2b: Survivor Health label + right-aligned status pill, bar CLEARLY below
        local hp, hpStatus, hpr, hpg, hpb = readAgentHealth(agent)
        local hpPillLeft = drawPillRight(self, hpStatus, rightEdge, lay.hpRowY, hpr, hpg, hpb, font, lay.pillH)
        local hpLabel = string.format("Health: %d / 100", hp)
        local hpTextY = lay.hpRowY + math.max(0, math.floor((lay.pillH - lay.fSmH) * 0.5))
        self:drawText(truncateToWidth(font, hpLabel, math.max(80, hpPillLeft - cx - 4)), cx, hpTextY, hpr, hpg, hpb, 1.0, font)
        drawBar(self, cx, lay.hpBarY, lay.innerW, lay.barH, hp / 100.0, hpr, hpg, hpb, false)

        -- Row 3: Enclave Standing label + right-aligned Tier Pill, bar CLEARLY below
        local scoreSign = (score > 0) and ("+" .. tostring(score)) or tostring(score)
        local tierLeft = drawPillRight(self, tier, rightEdge, lay.row3Y, tr, tg, tb, font, lay.pillH)
        local trustTxt = string.format("Enclave Standing: %s / 100", scoreSign)
        local row3TextY = lay.row3Y + math.max(0, math.floor((lay.pillH - lay.fSmH) * 0.5))
        self:drawText(truncateToWidth(font, trustTxt, math.max(80, tierLeft - cx - 4)), cx, row3TextY, tr, tg, tb, 1.0, font)

        local ratio = KL.Util.clamp((score + 100) / 200.0, 0, 1)
        drawBar(self, cx, lay.barY, lay.innerW, lay.barH, ratio, tr, tg, tb, true)
        if type(self.drawRect) == "function" and tier == "ALLIED" then
            local fillW = math.floor(lay.innerW * ratio)
            if fillW > 2 then
                self:drawRect(cx + 1, lay.barY + 1, fillW - 2, 2, 0.85, 0.98, 0.86, 0.34)
            end
        end

        -- Row 4: Personal Affinity label + right-aligned Recruitable Pill, bar CLEARLY below
        local ar, ag, ab = affinityColor(comp.affinity)
        local affNote, nr, ng, nb
        if comp.factionHostile then
            affNote, nr, ng, nb = "HOSTILE", 0.96, 0.34, 0.30
        elseif comp.isCompanion then
            affNote, nr, ng, nb = "ACTIVE COMPANION", 0.24, 0.92, 0.56
        elseif tier == "ALLIED" then
            affNote, nr, ng, nb = "Allied (Recruitable)", 0.24, 0.90, 0.56
        elseif comp.affinity >= comp.threshold then
            affNote, nr, ng, nb = string.format("Recruitable >= %d", comp.threshold), 0.44, 0.90, 0.48
        else
            affNote, nr, ng, nb = string.format("Recruitable >= %d / Allied", comp.threshold), 0.72, 0.80, 0.86
        end
        local affPillLeft = drawPillRight(self, affNote, rightEdge, lay.row4Y, nr, ng, nb, font, lay.pillH)
        local affLabel = string.format("Affinity: %d/100", comp.affinity)
        local row4TextY = lay.row4Y + math.max(0, math.floor((lay.pillH - lay.fSmH) * 0.5))
        self:drawText(truncateToWidth(font, affLabel, math.max(80, affPillLeft - cx - 4)), cx, row4TextY, ar, ag, ab, 1.0, font)

        drawBar(self, cx, lay.affBarY, lay.innerW, lay.barH, comp.affinity / 100.0, ar, ag, ab, false)
        if type(self.drawRect) == "function" then
            local threshX = cx + math.floor(lay.innerW * (comp.threshold / 100.0))
            self:drawRect(threshX, lay.affBarY, 1, lay.barH, 0.90, 0.98, 0.92, 0.52)
        end

        -- Row 5: Dynamically spaced GRAT / SUSP mini-bars + Deeds (ZERO text collision)
        local memY = lay.row5Y
        if mem then
            local grat = KL.Util.clamp(tonumber(mem.gratitude) or 0, 0, 1)
            local susp = KL.Util.clamp(tonumber(mem.suspicion) or 0, 0, 1)
            local deeds = tonumber(mem.count) or 0
            local gratStr = string.format("%.2f", grat)
            local suspStr = string.format("%.2f", susp)
            local gratLblW = math.floor(measureText(font, "GRAT"))
            local suspLblW = math.floor(measureText(font, "SUSP"))
            local valW = math.max(math.floor(measureText(font, gratStr)), math.floor(measureText(font, suspStr)))
            local fixedW = gratLblW + 8 + 6 + valW + 16 + suspLblW + 8 + 6 + valW + 16 + 112
            local miniW = math.min(112, math.max(44, math.floor((lay.innerW - fixedW) / 2)))
            local miniBarY = memY + math.max(2, math.floor((lay.fSmH - 7) * 0.5))

            self:drawText("GRAT", cx, memY, 0.48, 0.92, 0.68, 1.0, font)
            local gratBarX = cx + gratLblW + 8
            drawBar(self, gratBarX, miniBarY, miniW, 7, grat, 0.26, 0.88, 0.56, false)
            local gxVal = gratBarX + miniW + 6
            self:drawText(gratStr, gxVal, memY, 0.72, 0.92, 0.80, 1.0, font)

            local sx = gxVal + valW + 16
            self:drawText("SUSP", sx, memY, 0.96, 0.58, 0.42, 1.0, font)
            local suspBarX = sx + suspLblW + 8
            drawBar(self, suspBarX, miniBarY, miniW, 7, susp, 0.94, 0.42, 0.32, false)
            local sxVal = suspBarX + miniW + 6
            self:drawText(suspStr, sxVal, memY, 0.94, 0.74, 0.66, 1.0, font)

            local deedX = sxVal + valW + 16
            local deedMaxW = math.max(0, rightEdge - deedX)
            if deedMaxW >= 44 then
                local deedTxt = string.format("Deeds: %d", deeds)
                if mem.recentDeed and tostring(mem.recentDeed) ~= "" then
                    deedTxt = deedTxt .. " (" .. tostring(mem.recentDeed) .. ")"
                end
                self:drawText(truncateToWidth(font, deedTxt, deedMaxW), deedX, memY, 0.72, 0.80, 0.86, 1.0, font)
            end
        else
            local members = #(enclave.memberIds or {})
            local fortPct = math.floor((tonumber(enclave.fortificationLevel) or 0) * 100 + 0.5)
            self:drawText(string.format("Camp Strength: %d survivors | Fortification: %d%%", members, fortPct),
                cx, memY, 0.68, 0.76, 0.82, 1.0, font)
        end
    end

    function Win:renderBody()
        local font = UIFont and UIFont.Small or nil
        local fontMed = (UIFont and UIFont.Medium) or font
        local agent, enclave, playerObj, playerId = self:getContext()
        if not agent or not enclave then
            drawCard(self, 12, 28, self.width - 24, 60, makeRgb(0.86, 0.46, 0.34), nil, nil)
            self:drawText("No active enclave contact selected.", 24, 50, 0.92, 0.70, 0.60, 1.0, font)
            return
        end

        local comp = TradeUI.getCompanionInfo(agent, enclave, playerObj, playerId)
        local catalog = (KL.Dialogue and type(KL.Dialogue.getTradeCatalog) == "function")
            and KL.Dialogue.getTradeCatalog(enclave, playerId)
            or {}
        local innerWPre = math.max(360, self.width - 24) - 22
        local compMsg, cmr, cmg, cmb = buildCompanionHint(agent, comp, self.pendingSwapConfirm)
        local reqText, rtr, rtg, rtb, hasReq = buildRequestHint(enclave, comp.tier)
        local compLines = wrapText(font, compMsg, innerWPre, 2)
        local reqLines = wrapText(font, reqText, innerWPre, 2)
        local lay = self:getLayoutMetrics(catalog, comp.isCompanion, #compLines, #reqLines)

        local archLabel = (KL.NPCBrain and type(KL.NPCBrain.getArchetypeLabel) == "function"
            and KL.NPCBrain.getArchetypeLabel(enclave)) or tostring(enclave.archetype or "Survivors")
        local score = (KL.NPCBrain and type(KL.NPCBrain.getRelationScore) == "function")
            and (tonumber(KL.NPCBrain.getRelationScore(enclave, playerId)) or 0) or 0
        local tier = comp.tier
        local tr, tg, tb = tierColor(tier)
        local posture = readSquadPosture(enclave.id)
        local mem = readMemorySummary(enclave, playerId)
        local ammo = readAgentAmmoInfo(agent)
        local cx = lay.innerX
        local rightEdge = lay.cardX + lay.cardW - 10

        -- 1. Hero Enclave Contact & Personal Affinity Card
        self:renderHeroCard(font, fontMed, agent, enclave, comp, lay, cx, rightEdge, score, tr, tg, tb, archLabel, posture, mem, ammo)

        -- 2. Companion Actions Card (Hard Cap = 1 with Inline Swap Confirm)
        self:renderCompanionCard(font, agent, comp, lay, cx, rightEdge, compLines, cmr, cmg, cmb)

        -- 3. Elevated Request & Diplomacy Card (wrapped to 2 lines cleanly)
        local reqAccent = hasReq and makeRgb(0.96, 0.76, 0.26)
            or ((tier == "HOSTILE" or tier == "WARY") and makeRgb(0.94, 0.46, 0.28) or makeRgb(0.32, 0.68, 0.86))
        drawCard(self, lay.cardX, lay.reqY, lay.cardW, lay.reqH, reqAccent, nil, nil)

        local badgeTxt, br, bg, bb = "NO REQUEST", 0.54, 0.62, 0.70
        if hasReq then
            badgeTxt, br, bg, bb = "ACTIVE REQUEST", 0.96, 0.76, 0.26
        elseif tier == "HOSTILE" or tier == "WARY" then
            badgeTxt, br, bg, bb = "TRUCE AVAILABLE", 0.96, 0.54, 0.26
        elseif tier == "ALLIED" then
            badgeTxt, br, bg, bb = "ALLIED ACCESS", 0.26, 0.90, 0.56
        end
        local reqBadgeLeft = drawPillRight(self, badgeTxt, rightEdge, lay.reqY + 5, br, bg, bb, font, lay.pillH)
        drawSectionHeader(self, "REQUEST & DIPLOMACY", cx, lay.reqY + 6, math.max(80, reqBadgeLeft - cx - 4), 0.76, 0.88, 0.96, font)

        for li = 1, #reqLines do
            self:drawText(reqLines[li], cx, lay.reqTextY + (li - 1) * (lay.fSmH + 2), rtr, rtg, rtb, 1.0, font)
        end

        -- 4. Clean Trade Catalog Table Card
        self:renderCatalogCard(font, catalog, lay, cx, rightEdge)
    end
    if KL.UIGamepad and type(KL.UIGamepad.attach) == "function" then
        KL.UIGamepad.attach(Win, {
            getRows = function(w)
                local rows = {}
                if type(w.companionRows) == "table" then
                    for i = 1, #w.companionRows do
                        local r = w.companionRows[i]
                        if type(r) == "table" and #r > 0 then
                            rows[#rows + 1] = r
                        end
                    end
                end
                if type(w.actionButtons) == "table" and #w.actionButtons > 0 then
                    rows[#rows + 1] = w.actionButtons
                end
                if type(w.catalogButtons) == "table" then
                    for i = 1, #w.catalogButtons do
                        rows[#rows + 1] = { w.catalogButtons[i] }
                    end
                end
                return rows
            end,
            onX = function(w)
                if type(w.actionButtons) ~= "table" then return end
                for i = 1, #w.actionButtons do
                    local b = w.actionButtons[i]
                    if b and (b._klGpTag == "REQUEST" or b._klGpTag == "TRUCE") and b.enable ~= false then
                        KL.UIGamepad.activateButton(b)
                        return
                    end
                end
            end,
            onY = function(w)
                local lists = { w.companionButtons, w.actionButtons }
                for li = 1, #lists do
                    local arr = lists[li]
                    if type(arr) == "table" then
                        for i = 1, #arr do
                            local b = arr[i]
                            if b and b._klGpTag == "ESCORT" and b.enable ~= false then
                                KL.UIGamepad.activateButton(b)
                                return
                            end
                        end
                    end
                end
            end,
            onClose = function(w)
                if w and w.pendingSwapConfirm == true then
                    w.pendingSwapConfirm = false
                    w:rebuildControls()
                    return
                end
                TradeUI.close()
            end,
            getHints = function(w)
                local bLabel = (w and w.pendingSwapConfirm == true) and "Cancel Swap" or "Close"
                return {
                    { btn = "A", label = "Select" },
                    { btn = "B", label = bLabel },
                    { btn = "DPAD", label = "Browse" },
                    { btn = "X", label = "Request/Truce" },
                    { btn = "Y", label = "Companion" },
                }
            end,
        })
    end
end

function TradeUI.openForAgent(agentId, playerNum)
    if not TradeUI.Window then
        return nil
    end
    if TradeUI._instance then
        TradeUI._instance:setAgent(agentId)
        TradeUI._instance:setVisible(true)
        TradeUI._instance:bringToTop()
        if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
            KL.UIGamepad.acquireFocus(TradeUI._instance, playerNum)
        end
        return TradeUI._instance
    end
    local _, sh = getViewportSize()
    local maxH = math.max(580, sh - 64)
    local prefH = math.min(756, maxH)
    local minH = math.min(616, maxH)
    local wx, wy, ww, wh = responsiveWindowRect(740, prefH, 660, minH)
    if (wy + wh) > (sh - 28) then
        wy = math.max(12, sh - 28 - wh)
    end
    local win = TradeUI.Window:new(wx, wy, ww, wh, agentId)
    win:initialise()
    win:addToUIManager()
    TradeUI._instance = win
    if KL.UIGamepad and type(KL.UIGamepad.acquireFocus) == "function" then
        KL.UIGamepad.acquireFocus(win, playerNum)
    end
    return win
end

function TradeUI.close()
    if TradeUI._instance then
        if KL.UIGamepad and type(KL.UIGamepad.releaseFocus) == "function" then
            KL.UIGamepad.releaseFocus(TradeUI._instance)
        end
        TradeUI._instance:setVisible(false)
    end
end

function TradeUI.toggle(agentId, playerNum)
    if TradeUI._instance and TradeUI._instance:getIsVisible() then
        if agentId and TradeUI._instance.agentId ~= agentId then
            TradeUI.openForAgent(agentId, playerNum)
        else
            TradeUI.close()
        end
    else
        TradeUI.openForAgent(agentId, playerNum)
    end
end

return TradeUI
