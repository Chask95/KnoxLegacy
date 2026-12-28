-- KL_UI_Gamepad.lua
-- Dual-function Gamepad / Steam Deck + Mouse & Keyboard navigation helper for
-- Knox Legacy ISUI windows. Attaches native Build 42 Joypad callbacks, 2D
-- spatial focus navigation, visual focus rings, and compact bottom button-
-- prompt strips while leaving all M&K interactions 100% untouched.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.UIGamepad = KnoxLegacy.UIGamepad or {}

local KL = KnoxLegacy
local GP = KL.UIGamepad

local PROMPT_BAR_H = 22
local PROMPT_PAD_X = 8
local PROMPT_GAP = 10

-------------------------------------------------------------------------------
-- Palette helpers (falls back cleanly if KL_UI_Theme is not yet loaded)
-------------------------------------------------------------------------------
local function themeC()
    local T = KL.UITheme
    if T and type(T.C) == "table" then
        return T.C
    end
    return nil
end

local function focusColor(enabled)
    if enabled then
        local c = themeC()
        if c and c.accent then
            return c.accent.r, c.accent.g, c.accent.b
        end
        return 0.28, 0.84, 0.96
    end
    return 0.88, 0.64, 0.24
end

local function measureTextX(font, text)
    local T = KL.UITheme
    if T and type(T.measureTextX) == "function" then
        return T.measureTextX(font, text)
    end
    local s = tostring(text or "")
    if #s == 0 then
        return 0
    end
    if type(getTextManager) == "function" then
        local ok, tm = pcall(getTextManager)
        if ok and tm and type(tm.MeasureStringX) == "function" then
            local okM, mw = pcall(function() return tm:MeasureStringX(font, s) end)
            if okM and type(mw) == "number" and mw > 0 then
                return mw
            end
        end
    end
    return #s * 7
end

-------------------------------------------------------------------------------
-- Safe Joypad state & focus handoff (strictly no-op when M&K-only)
-------------------------------------------------------------------------------
function GP.getJoypadData(playerNum)
    if type(JoypadState) ~= "table" or type(JoypadState.players) ~= "table" then
        return nil
    end
    local idx = math.floor(tonumber(playerNum) or 0) + 1
    if idx < 1 then
        idx = 1
    end
    local jd = JoypadState.players[idx]
    if type(jd) == "table" then
        return jd
    end
    return nil
end

function GP.isGamepadActive(playerNum)
    return GP.getJoypadData(playerNum) ~= nil
end

function GP.acquireFocus(win, playerNum)
    if type(win) ~= "table" then
        return false
    end
    local pNum = (playerNum ~= nil) and (tonumber(playerNum) or 0) or (tonumber(win._klPlayerNum) or 0)
    win._klPlayerNum = pNum
    local jd = GP.getJoypadData(pNum)
    if not jd then
        return false
    end
    local prev = jd.focus
    if prev ~= nil and prev ~= win then
        win._klPrevJoypadFocus = prev
    end
    win.joyfocus = jd
    jd.focus = win
    GP.refreshFocus(win)
    if type(updateJoypadFocus) == "function" then
        pcall(updateJoypadFocus, jd)
    elseif type(setJoypadFocus) == "function" then
        pcall(setJoypadFocus, pNum, win)
    end
    return true
end

function GP.releaseFocus(win)
    if type(win) ~= "table" then
        return false
    end
    local pNum = tonumber(win._klPlayerNum) or 0
    local jd = win.joyfocus or GP.getJoypadData(pNum)
    local prev = win._klPrevJoypadFocus
    win._klPrevJoypadFocus = nil
    win.joyfocus = nil
    if not jd then
        return false
    end
    if jd.focus ~= win then
        return false
    end
    local restore = nil
    if prev ~= nil and prev ~= win then
        local vis = true
        if type(prev.getIsVisible) == "function" then
            local okV, v = pcall(function() return prev:getIsVisible() end)
            if okV then
                vis = (v == true)
            end
        elseif type(prev.isVisible) == "function" then
            local okV, v = pcall(function() return prev:isVisible() end)
            if okV then
                vis = (v == true)
            end
        end
        if vis then
            restore = prev
        end
    end
    jd.focus = restore
    if type(updateJoypadFocus) == "function" then
        pcall(updateJoypadFocus, jd)
    elseif type(setJoypadFocus) == "function" then
        pcall(setJoypadFocus, pNum, restore)
    end
    return true
end

-------------------------------------------------------------------------------
-- Button visibility & window-relative coordinate helpers
-------------------------------------------------------------------------------
local function isButtonVisible(btn, win)
    if type(btn) ~= "table" then
        return false
    end
    if type(btn.getIsVisible) == "function" then
        local ok, v = pcall(function() return btn:getIsVisible() end)
        if ok and v ~= true then
            return false
        end
    elseif btn.visible == false then
        return false
    end
    -- Walk up parent chain to ensure enclosing tab panels are also visible
    local cur = btn.parent
    local depth = 0
    while cur ~= nil and cur ~= win and depth < 8 do
        if type(cur.getIsVisible) == "function" then
            local ok, v = pcall(function() return cur:getIsVisible() end)
            if ok and v ~= true then
                return false
            end
        elseif cur.visible == false then
            return false
        end
        cur = cur.parent
        depth = depth + 1
    end
    return true
end

function GP.getButtonRectInWindow(btn, win)
    if type(btn) ~= "table" then
        return 0, 0, 0, 0
    end
    local bx = tonumber(btn.x) or 0
    local by = tonumber(btn.y) or 0
    local bw = tonumber(btn.width) or 0
    local bh = tonumber(btn.height) or 0
    local cur = btn.parent
    local depth = 0
    while cur ~= nil and cur ~= win and depth < 8 do
        bx = bx + (tonumber(cur.x) or 0)
        by = by + (tonumber(cur.y) or 0)
        cur = cur.parent
        depth = depth + 1
    end
    return math.floor(bx), math.floor(by), math.floor(bw), math.floor(bh)
end

local function collectVisibleRows(win)
    local spec = win and win._klGamepadSpec or nil
    if not spec or type(spec.getRows) ~= "function" then
        return {}
    end
    local ok, rawRows = pcall(spec.getRows, win)
    if not ok or type(rawRows) ~= "table" then
        return {}
    end
    local out = {}
    for r = 1, #rawRows do
        local src = rawRows[r]
        if type(src) == "table" then
            local row = {}
            for c = 1, #src do
                local btn = src[c]
                if isButtonVisible(btn, win) then
                    row[#row + 1] = btn
                end
            end
            if #row > 0 then
                out[#out + 1] = row
            end
        end
    end
    return out
end

function GP.refreshFocus(win)
    if type(win) ~= "table" then
        return nil
    end
    local rows = collectVisibleRows(win)
    if #rows == 0 then
        win._klGpRow = 1
        win._klGpCol = 1
        return nil
    end
    local r = math.floor(tonumber(win._klGpRow) or 1)
    if r < 1 then r = 1 end
    if r > #rows then r = #rows end
    local row = rows[r]
    local c = math.floor(tonumber(win._klGpCol) or 1)
    if c < 1 then c = 1 end
    if c > #row then c = #row end
    win._klGpRow = r
    win._klGpCol = c
    return row[c], r, c, rows
end

function GP.getFocusedButton(win)
    local btn = GP.refreshFocus(win)
    return btn
end

function GP.activateButton(btn)
    if type(btn) ~= "table" or btn.enable == false then
        return false
    end
    if type(btn.forceClick) == "function" then
        local ok = pcall(function() btn:forceClick() end)
        if ok then
            return true
        end
    end
    if type(btn.onclick) == "function" then
        local ok = pcall(btn.onclick, btn.target, btn)
        return ok == true
    end
    return false
end

-------------------------------------------------------------------------------
-- 2D D-pad navigation (Left/Right wrap, Up/Down closest horizontal center)
-------------------------------------------------------------------------------
local function moveHorizontal(win, delta)
    local _, r, c, rows = GP.refreshFocus(win)
    if not rows or #rows == 0 then
        return false
    end
    local row = rows[r]
    if #row == 0 then
        return false
    end
    local nc = ((c - 1 + delta) % #row) + 1
    win._klGpRow = r
    win._klGpCol = nc
    return true
end

local function moveVertical(win, delta)
    local curBtn, r, _, rows = GP.refreshFocus(win)
    if not rows or #rows == 0 then
        return false
    end
    local nr = ((r - 1 + delta) % #rows) + 1
    local targetRow = rows[nr]
    local bestCol = 1
    if curBtn and #targetRow > 1 then
        local cx, _, cw = GP.getButtonRectInWindow(curBtn, win)
        local center = cx + cw * 0.5
        local bestDist = math.huge
        for i = 1, #targetRow do
            local tx, _, tw = GP.getButtonRectInWindow(targetRow[i], win)
            local dist = math.abs((tx + tw * 0.5) - center)
            if dist < bestDist then
                bestDist = dist
                bestCol = i
            end
        end
    end
    win._klGpRow = nr
    win._klGpCol = bestCol
    return true
end

local function resolveJoypadConst(name, fallback)
    if type(Joypad) == "table" and Joypad[name] ~= nil then
        return Joypad[name]
    end
    return fallback
end

-------------------------------------------------------------------------------
-- Attach native Build 42 Joypad callbacks to an ISUI window class/instance
-------------------------------------------------------------------------------
function GP.attach(winProto, spec)
    if type(winProto) ~= "table" or type(spec) ~= "table" then
        return false
    end
    winProto._klGamepadSpec = spec

    function winProto:onGainJoypadFocus(joypadData)
        self.joyfocus = joypadData
        GP.refreshFocus(self)
    end

    function winProto:onLoseJoypadFocus(joypadData)
        local _ = joypadData
        self.joyfocus = nil
    end

    function winProto:onJoypadDirLeft(joypadData)
        local _ = joypadData
        return moveHorizontal(self, -1)
    end

    function winProto:onJoypadDirRight(joypadData)
        local _ = joypadData
        return moveHorizontal(self, 1)
    end

    function winProto:onJoypadDirUp(joypadData)
        local _ = joypadData
        return moveVertical(self, -1)
    end

    function winProto:onJoypadDirDown(joypadData)
        local _ = joypadData
        return moveVertical(self, 1)
    end

    function winProto:onJoypadDown(button, joypadData)
        local btnA = resolveJoypadConst("AButton", 0)
        local btnB = resolveJoypadConst("BButton", 1)
        local btnX = resolveJoypadConst("XButton", 2)
        local btnY = resolveJoypadConst("YButton", 3)
        local btnLB = resolveJoypadConst("LBumper", 4)
        local btnRB = resolveJoypadConst("RBumper", 5)

        if button == btnA then
            local focused = GP.getFocusedButton(self)
            return GP.activateButton(focused)
        elseif button == btnB then
            if type(spec.onClose) == "function" then
                pcall(spec.onClose, self, joypadData)
            elseif type(self.close) == "function" then
                pcall(self.close, self)
            end
            return true
        elseif button == btnLB and type(spec.onTabStep) == "function" then
            pcall(spec.onTabStep, self, -1, joypadData)
            GP.refreshFocus(self)
            return true
        elseif button == btnRB and type(spec.onTabStep) == "function" then
            pcall(spec.onTabStep, self, 1, joypadData)
            GP.refreshFocus(self)
            return true
        elseif button == btnX and type(spec.onX) == "function" then
            pcall(spec.onX, self, joypadData)
            GP.refreshFocus(self)
            return true
        elseif button == btnY and type(spec.onY) == "function" then
            pcall(spec.onY, self, joypadData)
            GP.refreshFocus(self)
            return true
        end
        return false
    end

    return true
end

-------------------------------------------------------------------------------
-- Visual Focus Ring & Compact Bottom Prompt Strip (hidden when M&K-only)
-------------------------------------------------------------------------------
local function getButtonTexture(btnCode)
    if type(Joypad) ~= "table" or type(Joypad.Texture) ~= "table" then
        return nil
    end
    local tx = Joypad.Texture
    if btnCode == "A" then return tx.AButton
    elseif btnCode == "B" then return tx.BButton
    elseif btnCode == "X" then return tx.XButton
    elseif btnCode == "Y" then return tx.YButton
    elseif btnCode == "DPAD" then return tx.DPad
    end
    return nil
end

local function buttonBadgeMeta(btnCode)
    if btnCode == "A" then
        return "A", 0.24, 0.88, 0.54
    elseif btnCode == "B" then
        return "B", 0.96, 0.38, 0.34
    elseif btnCode == "X" then
        return "X", 0.38, 0.78, 0.98
    elseif btnCode == "Y" then
        return "Y", 0.98, 0.80, 0.28
    elseif btnCode == "LB_RB" then
        return "LB/RB", 0.72, 0.84, 0.96
    elseif btnCode == "DPAD" then
        return "D-Pad", 0.72, 0.84, 0.96
    end
    return tostring(btnCode or "?"), 0.72, 0.84, 0.96
end

local function drawFocusRing(win, btn)
    if not btn or type(win.drawRectBorder) ~= "function" then
        return false
    end
    local x, y, w, h = GP.getButtonRectInWindow(btn, win)
    if w <= 2 or h <= 2 then
        return false
    end
    local enabled = (btn.enable ~= false)
    local r, g, b = focusColor(enabled)
    -- Crisp 2px outer halo ring for Steam Deck readability
    win:drawRectBorder(x - 2, y - 2, w + 4, h + 4, enabled and 0.96 or 0.78, r, g, b)
    win:drawRectBorder(x - 1, y - 1, w + 2, h + 2, enabled and 0.90 or 0.60, r, g, b)
    if type(win.drawRect) == "function" and enabled then
        -- Small corner ticks make the active selection unmistakable at 1280x800
        win:drawRect(x - 2, y - 2, 7, 2, 1.0, 0.92, 0.99, 1.0)
        win:drawRect(x + w - 5, y - 2, 7, 2, 1.0, 0.92, 0.99, 1.0)
        win:drawRect(x - 2, y + h, 7, 2, 1.0, 0.92, 0.99, 1.0)
        win:drawRect(x + w - 5, y + h, 7, 2, 1.0, 0.92, 0.99, 1.0)
    end
    return true
end

local function drawPromptStrip(win, hints)
    if type(hints) ~= "table" or #hints == 0 then
        return false
    end
    if type(win.drawRect) ~= "function" or type(win.drawText) ~= "function" then
        return false
    end
    local font = UIFont and UIFont.Small or nil
    local W = tonumber(win.width) or 640
    local H = tonumber(win.height) or 480

    -- Draw strip snugly below window when viewport permits, else inside bottom rim
    local barY = H + 2
    local sh = 800
    if type(getCore) == "function" then
        local okC, core = pcall(getCore)
        if okC and core and type(core.getScreenHeight) == "function" then
            local okH, ch = pcall(function() return core:getScreenHeight() end)
            if okH and type(ch) == "number" and ch > 0 then
                sh = ch
            end
        end
    end
    local winY = tonumber(win.y) or 0
    if (winY + barY + PROMPT_BAR_H) > (sh - 2) then
        barY = H - PROMPT_BAR_H
    end

    local c = themeC()
    local bg = (c and c.surfaceDark) or { r = 0.038, g = 0.052, b = 0.070 }
    local brd = (c and c.borderBright) or { r = 0.34, g = 0.56, b = 0.66 }
    win:drawRect(0, barY, W, PROMPT_BAR_H, 0.95, bg.r, bg.g, bg.b)
    if type(win.drawRectBorder) == "function" then
        win:drawRectBorder(0, barY, W, PROMPT_BAR_H, 0.88, brd.r, brd.g, brd.b)
    end

    local cx = PROMPT_PAD_X
    local maxX = W - PROMPT_PAD_X
    local midY = barY + 4

    for i = 1, #hints do
        local h = hints[i]
        if type(h) == "table" and h.btn and h.label then
            local badgeText, br, bgCol, bb = buttonBadgeMeta(h.btn)
            local lbl = tostring(h.label)
            local lblW = measureTextX(font, lbl)
            local tex = getButtonTexture(h.btn)
            local badgeW = tex and 16 or math.floor(measureTextX(font, badgeText) + 10)
            local totalItemW = badgeW + 4 + lblW
            if (cx + totalItemW) > maxX then
                break
            end
            if tex and type(win.drawTextureScaled) == "function" then
                pcall(function() win:drawTextureScaled(tex, cx, barY + 3, 16, 16, 1.0, 1.0, 1.0, 1.0) end)
            else
                win:drawRect(cx, barY + 3, badgeW, 16, 0.90, br * 0.25, bgCol * 0.25, bb * 0.25)
                if type(win.drawRectBorder) == "function" then
                    win:drawRectBorder(cx, barY + 3, badgeW, 16, 0.95, br, bgCol, bb)
                end
                win:drawText(badgeText, cx + 5, midY, br, bgCol, bb, 1.0, font)
            end
            win:drawText(lbl, cx + badgeW + 4, midY, 0.90, 0.94, 0.96, 1.0, font)
            cx = cx + totalItemW + PROMPT_GAP
        end
    end
    return true
end

function GP.drawOverlay(win)
    if type(win) ~= "table" or win.isCollapsed then
        return false
    end
    if win.joyfocus == nil and not GP.isGamepadActive(win._klPlayerNum) then
        return false
    end
    local focused = GP.getFocusedButton(win)
    if focused then
        pcall(drawFocusRing, win, focused)
    end
    local spec = win._klGamepadSpec
    local hints = nil
    if spec and type(spec.getHints) == "function" then
        local okH, hVal = pcall(spec.getHints, win)
        if okH and type(hVal) == "table" then
            hints = hVal
        end
    end
    if hints then
        pcall(drawPromptStrip, win, hints)
    end
    return true
end

return GP
