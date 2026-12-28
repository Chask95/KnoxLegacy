-- KL_UI_Theme.lua
-- Shared "Knox Field-Ops" UI theme palette, window/button stylers,
-- card/pill/bar/header primitives, world-space frosted pills, and
-- semantic color helpers for Knox Legacy UI 2.0.

KnoxLegacy = KnoxLegacy or {}
KnoxLegacy.UITheme = KnoxLegacy.UITheme or {}

local T = KnoxLegacy.UITheme

-------------------------------------------------------------------------------
-- Palette ("Knox Field-Ops" dark slate)
-------------------------------------------------------------------------------
T.C = {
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
    worldBg      = { r = 0.047, g = 0.063, b = 0.082, a = 0.82 },
    worldBorder  = { r = 0.230, g = 0.360, b = 0.440, a = 0.84 },
    gold         = { r = 0.980, g = 0.840, b = 0.340, a = 1.00 },
}

local C = T.C

local BUTTON_VARIANTS = {
    primary = {
        bg     = { r = 0.105, g = 0.265, b = 0.365, a = 0.95 },
        hover  = { r = 0.155, g = 0.365, b = 0.490, a = 0.98 },
        border = { r = 0.300, g = 0.720, b = 0.840, a = 0.95 },
        text   = { r = 0.940, g = 0.980, b = 1.000, a = 1.00 },
    },
    secondary = {
        bg     = { r = 0.105, g = 0.145, b = 0.185, a = 0.94 },
        hover  = { r = 0.165, g = 0.225, b = 0.285, a = 0.97 },
        border = { r = 0.260, g = 0.380, b = 0.460, a = 0.90 },
        text   = { r = 0.890, g = 0.930, b = 0.950, a = 1.00 },
    },
    success = {
        bg     = { r = 0.085, g = 0.260, b = 0.180, a = 0.95 },
        hover  = { r = 0.130, g = 0.365, b = 0.250, a = 0.98 },
        border = { r = 0.250, g = 0.850, b = 0.530, a = 0.95 },
        text   = { r = 0.910, g = 1.000, b = 0.940, a = 1.00 },
    },
    warn = {
        bg     = { r = 0.310, g = 0.220, b = 0.075, a = 0.95 },
        hover  = { r = 0.420, g = 0.305, b = 0.110, a = 0.98 },
        border = { r = 0.960, g = 0.760, b = 0.260, a = 0.95 },
        text   = { r = 1.000, g = 0.960, b = 0.850, a = 1.00 },
    },
    danger = {
        bg     = { r = 0.330, g = 0.105, b = 0.105, a = 0.95 },
        hover  = { r = 0.450, g = 0.155, b = 0.145, a = 0.98 },
        border = { r = 0.960, g = 0.360, b = 0.320, a = 0.95 },
        text   = { r = 1.000, g = 0.920, b = 0.920, a = 1.00 },
    },
    tab = {
        bg     = { r = 0.068, g = 0.095, b = 0.125, a = 0.92 },
        hover  = { r = 0.125, g = 0.175, b = 0.225, a = 0.96 },
        border = { r = 0.200, g = 0.300, b = 0.370, a = 0.82 },
        text   = { r = 0.680, g = 0.760, b = 0.820, a = 1.00 },
    },
    tabActive = {
        bg     = { r = 0.125, g = 0.275, b = 0.360, a = 0.98 },
        hover  = { r = 0.165, g = 0.340, b = 0.435, a = 0.98 },
        border = { r = 0.340, g = 0.820, b = 0.920, a = 1.00 },
        text   = { r = 0.960, g = 0.990, b = 1.000, a = 1.00 },
    },
    ghost = {
        bg     = { r = 0.060, g = 0.088, b = 0.118, a = 0.56 },
        hover  = { r = 0.130, g = 0.185, b = 0.240, a = 0.88 },
        border = { r = 0.220, g = 0.330, b = 0.400, a = 0.62 },
        text   = { r = 0.820, g = 0.880, b = 0.920, a = 1.00 },
    },
}

local DISABLED_BUTTON_STYLE = {
    bg     = { r = 0.060, g = 0.080, b = 0.110, a = 0.90 },
    hover  = { r = 0.060, g = 0.080, b = 0.110, a = 0.90 },
    border = { r = 0.220, g = 0.280, b = 0.350, a = 0.72 },
    text   = { r = 0.580, g = 0.660, b = 0.760, a = 0.92 },
}

-------------------------------------------------------------------------------
-- Internal helpers
-------------------------------------------------------------------------------
local function clampNum(v, lo, hi)
    local n = tonumber(v) or lo
    if n < lo then
        return lo
    end
    if n > hi then
        return hi
    end
    return n
end

local function cloneRGBA(col, alphaOverride)
    return {
        r = col.r or 0,
        g = col.g or 0,
        b = col.b or 0,
        a = alphaOverride or col.a or 1.0,
    }
end

local function unpackRGB(rgb, defR, defG, defB)
    if type(rgb) == "table" then
        local r = tonumber(rgb.r or rgb[1])
        local g = tonumber(rgb.g or rgb[2])
        local b = tonumber(rgb.b or rgb[3])
        if r and g and b then
            return r, g, b
        end
    end
    return defR, defG, defB
end

local function isDedicatedServerSafe()
    if type(isServer) == "function" then
        local ok, srv = pcall(isServer)
        if ok and srv == true then
            return true
        end
    end
    return false
end

local function getTextManagerSafe(font)
    if font == nil or isDedicatedServerSafe() then
        return nil
    end
    if type(getTextManager) == "function" then
        local ok, tm = pcall(getTextManager)
        if ok and tm then
            if type(tm.getFontFromEnum) == "function" then
                local okF, af = pcall(function() return tm:getFontFromEnum(font) end)
                if not okF or af == nil then
                    return nil
                end
            end
            return tm
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- Geometry & text measurement
-------------------------------------------------------------------------------
function T.getViewportSize()
    local sw, sh = 1280, 720
    if type(getCore) == "function" then
        local okC, core = pcall(getCore)
        if okC and core then
            if type(core.getScreenWidth) == "function" then
                local okW, valW = pcall(function() return core:getScreenWidth() end)
                if okW and type(valW) == "number" and valW > 0 then
                    sw = valW
                end
            end
            if type(core.getScreenHeight) == "function" then
                local okH, valH = pcall(function() return core:getScreenHeight() end)
                if okH and type(valH) == "number" and valH > 0 then
                    sh = valH
                end
            end
        end
    end
    return math.floor(sw), math.floor(sh)
end

function T.responsiveWindowRect(prefW, prefH, minW, minH)
    local sw, sh = T.getViewportSize()
    local margin = 16
    local gpExtra = 0
    if KnoxLegacy and KnoxLegacy.UIGamepad and type(KnoxLegacy.UIGamepad.isGamepadActive) == "function" then
        local okG, active = pcall(KnoxLegacy.UIGamepad.isGamepadActive)
        if okG and active == true then
            gpExtra = 24
        end
    end
    local floorW = tonumber(minW) or 360
    local floorH = tonumber(minH) or 260
    local reqW = tonumber(prefW) or floorW
    local reqH = tonumber(prefH) or floorH
    local availW = math.max(240, sw - margin * 2)
    local availH = math.max(180, sh - margin * 2 - gpExtra)
    local capW = math.min(availW, math.floor(sw * 0.94))
    local capH = math.min(availH, math.floor(sh * 0.92))
    local scale = 1.0
    if sw >= 2200 and sh >= 1280 then
        scale = 1.08
    end
    local targetW = math.floor(reqW * scale + 0.5)
    local targetH = math.floor(reqH * scale + 0.5)
    local cw = math.min(math.max(targetW, math.min(floorW, capW)), capW)
    local ch = math.min(math.max(targetH, math.min(floorH, capH)), capH)
    local cx = math.floor((sw - cw) * 0.5)
    local cy = math.floor((sh - ch) * 0.5)
    cx = math.max(margin, math.min(cx, sw - cw - margin))
    cy = math.max(margin, math.min(cy, sh - ch - margin))
    return math.floor(cx), math.floor(cy), math.floor(cw), math.floor(ch)
end

function T.clampWindowRect(x, y, w, h, minW, minH)
    local sw, sh = T.getViewportSize()
    local margin = 12
    local floorW = tonumber(minW) or 360
    local floorH = tonumber(minH) or 260
    local availW = math.max(200, sw - margin * 2)
    local availH = math.max(160, sh - margin * 2)
    local reqW = tonumber(w) or floorW
    local reqH = tonumber(h) or floorH
    local cw = math.min(math.max(reqW, math.min(floorW, availW)), availW)
    local ch = math.min(math.max(reqH, math.min(floorH, availH)), availH)
    local cx = math.max(margin, math.min(tonumber(x) or margin, sw - cw - margin))
    local cy = math.max(margin, math.min(tonumber(y) or margin, sh - ch - margin))
    return math.floor(cx), math.floor(cy), math.floor(cw), math.floor(ch)
end

function T.fontHeight(font)
    local f = font or (UIFont and UIFont.Small) or nil
    local tm = getTextManagerSafe(f)
    if tm and type(tm.getFontHeight) == "function" then
        local ok, h = pcall(function() return tm:getFontHeight(f) end)
        if ok and type(h) == "number" and h >= 8 and h <= 64 then
            return math.floor(h + 0.5)
        end
    end
    if tm and type(tm.MeasureStringY) == "function" then
        local okY, hy = pcall(function() return tm:MeasureStringY(f, "Ag") end)
        if okY and type(hy) == "number" and hy >= 8 and hy <= 64 then
            return math.floor(hy + 0.5)
        end
    end
    if UIFont then
        if f == UIFont.Large then
            return 22
        elseif f == UIFont.Medium then
            return 18
        end
    end
    return 15
end

function T.measureText(font, text)
    local s = tostring(text or "")
    if #s == 0 then
        return 0
    end
    local f = font or (UIFont and UIFont.Small) or nil
    local tm = getTextManagerSafe(f)
    if tm and type(tm.MeasureStringX) == "function" then
        local ok, w = pcall(function() return tm:MeasureStringX(f, s) end)
        if ok and type(w) == "number" and w > 0 then
            return w
        end
    end
    return #s * 7
end

function T.measureTextX(font, text)
    return T.measureText(font, text)
end

function T.measureTextY(font, text)
    local s = tostring(text or "Ag")
    local f = font or (UIFont and UIFont.Small) or nil
    local tm = getTextManagerSafe(f)
    if tm and type(tm.MeasureStringY) == "function" then
        local ok, h = pcall(function() return tm:MeasureStringY(f, s) end)
        if ok and type(h) == "number" and h > 0 then
            return h
        end
    end
    return T.fontHeight(f)
end

function T.measurePill(font, text)
    local label = tostring(text or "")
    local f = font or (UIFont and UIFont.Small) or nil
    return math.floor(T.measureText(f, label) + 14)
end

function T.truncateToWidth(font, text, maxW)
    local s = tostring(text or "")
    local limit = tonumber(maxW) or 0
    if limit <= 16 or #s == 0 then
        return ""
    end
    if T.measureText(font, s) <= limit then
        return s
    end
    local lo, hi, best = 1, #s, 0
    while lo <= hi do
        local mid = math.floor((lo + hi) / 2)
        local cand = string.sub(s, 1, mid) .. "..."
        if T.measureText(font, cand) <= limit then
            best = mid
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    if best <= 0 then
        return "..."
    end
    return string.sub(s, 1, best) .. "..."
end

function T.wrapText(font, text, maxWidth, maxLines)
    local s = tostring(text or "")
    if #s == 0 then
        return {}
    end
    local limit = tonumber(maxWidth) or 0
    if limit <= 20 then
        return { T.truncateToWidth(font, s, math.max(20, limit)) }
    end
    local cap = (type(maxLines) == "number" and maxLines > 0) and math.floor(maxLines) or nil
    local lines = {}
    local norm = string.gsub(s, "\r\n", "\n")
    norm = string.gsub(norm, "\r", "\n")

    local pos = 1
    local len = #norm
    local truncated = false

    while pos <= len do
        local nl = string.find(norm, "\n", pos, true)
        local para = nl and string.sub(norm, pos, nl - 1) or string.sub(norm, pos, len)
        pos = nl and (nl + 1) or (len + 1)

        local words = {}
        for w in string.gmatch(para, "%S+") do
            words[#words + 1] = w
        end

        if #words == 0 then
            if not cap or #lines < cap then
                lines[#lines + 1] = ""
            else
                truncated = true
                break
            end
        else
            local cur = ""
            for wi = 1, #words do
                local word = words[wi]
                local cand = (cur == "") and word or (cur .. " " .. word)
                if T.measureText(font, cand) <= limit then
                    cur = cand
                else
                    if cur ~= "" then
                        if cap and #lines >= cap - 1 then
                            local rest = cur
                            for rj = wi, #words do
                                rest = rest .. " " .. words[rj]
                            end
                            lines[#lines + 1] = T.truncateToWidth(font, rest, limit)
                            cur = ""
                            truncated = true
                            break
                        end
                        lines[#lines + 1] = cur
                        cur = ""
                    end
                    if T.measureText(font, word) <= limit then
                        cur = word
                    else
                        if cap and #lines >= cap - 1 then
                            local rest = word
                            for rj = wi + 1, #words do
                                rest = rest .. " " .. words[rj]
                            end
                            lines[#lines + 1] = T.truncateToWidth(font, rest, limit)
                            cur = ""
                            truncated = true
                            break
                        end
                        -- Break an overlong single token cleanly across lines
                        local rem = word
                        while #rem > 0 do
                            if T.measureText(font, rem) <= limit then
                                cur = rem
                                rem = ""
                            else
                                local lo, hi, best = 1, #rem, 1
                                while lo <= hi do
                                    local mid = math.floor((lo + hi) / 2)
                                    if T.measureText(font, string.sub(rem, 1, mid)) <= limit then
                                        best = mid
                                        lo = mid + 1
                                    else
                                        hi = mid - 1
                                    end
                                end
                                if cap and #lines >= cap - 1 then
                                    lines[#lines + 1] = T.truncateToWidth(font, rem, limit)
                                    cur = ""
                                    rem = ""
                                    truncated = true
                                    break
                                end
                                lines[#lines + 1] = string.sub(rem, 1, best)
                                rem = string.sub(rem, best + 1)
                            end
                        end
                        if truncated then
                            break
                        end
                    end
                end
            end
            if truncated then
                break
            end
            if cur ~= "" then
                if cap and #lines >= cap then
                    lines[#lines] = T.truncateToWidth(font, lines[#lines] .. " " .. cur, limit)
                    truncated = true
                    break
                end
                lines[#lines + 1] = cur
            end
        end
        if cap and #lines >= cap and pos <= len then
            lines[#lines] = T.truncateToWidth(font, lines[#lines] .. "...", limit)
            break
        end
    end

    return lines
end

-------------------------------------------------------------------------------
-- ISUI Window & Button styling
-------------------------------------------------------------------------------
function T.styleWindow(win)
    if type(win) ~= "table" then
        return
    end
    win.backgroundColor = cloneRGBA(C.windowBg)
    win.borderColor = cloneRGBA(C.windowBorder)
end

local function applyButtonColors(btn)
    if type(btn) ~= "table" then
        return
    end
    local v = btn._klVariant or BUTTON_VARIANTS.secondary
    local isEnabled = (btn.enable ~= false)
    local palette = isEnabled and v or DISABLED_BUTTON_STYLE
    btn.backgroundColor = cloneRGBA(palette.bg)
    btn.backgroundColorMouseOver = cloneRGBA(palette.hover)
    btn.borderColor = cloneRGBA(palette.border)
    btn.textColor = cloneRGBA(palette.text)
    btn.backgroundColorEnabled = cloneRGBA(v.bg)
    btn.borderColorEnabled = cloneRGBA(v.border)
    btn._klAppliedEnabled = isEnabled
end

local function klButtonDrawText(self, text, x, y, r, g, b, a, font)
    local orig = self._klOrigDrawText
    if type(orig) ~= "function" then
        return
    end
    if self._klRenderDisabled == true and text == self.title then
        local tc = self.textColor or DISABLED_BUTTON_STYLE.text
        return orig(self, text, x, y, tc.r, tc.g, tc.b, tc.a, font)
    end
    return orig(self, text, x, y, r, g, b, a, font)
end

local function klButtonSetEnable(self, bEnabled)
    local enabled = (bEnabled and true) or false
    local origSetEnable = self._klOrigSetEnable
    if type(origSetEnable) == "function" then
        origSetEnable(self, enabled)
    else
        self.enable = enabled
    end
    applyButtonColors(self)
end

local function klButtonPrerender(self)
    local isEnabled = (self.enable ~= false)
    if self._klAppliedEnabled ~= isEnabled then
        applyButtonColors(self)
    end
    local origPrerender = self._klOrigPrerender
    if type(origPrerender) == "function" then
        return origPrerender(self)
    end
end

local function klButtonRender(self)
    local isEnabled = (self.enable ~= false)
    if self._klAppliedEnabled ~= isEnabled then
        applyButtonColors(self)
    end
    local origRender = self._klOrigRender
    if type(origRender) ~= "function" then
        return
    end
    if isEnabled then
        return origRender(self)
    end
    self._klRenderDisabled = true
    local ok, err = pcall(origRender, self)
    self._klRenderDisabled = false
    if not ok then
        error(err)
    end
end

function T.styleButton(btn, variant)
    if type(btn) ~= "table" then
        return
    end
    local v = BUTTON_VARIANTS[variant] or BUTTON_VARIANTS.secondary
    btn._klVariant = v
    if not btn._klThemeWrapped then
        btn._klThemeWrapped = true
        if type(btn.setEnable) == "function" then
            btn._klOrigSetEnable = btn.setEnable
            btn.setEnable = klButtonSetEnable
        end
        if type(btn.prerender) == "function" then
            btn._klOrigPrerender = btn.prerender
            btn.prerender = klButtonPrerender
        end
        if type(btn.render) == "function" then
            btn._klOrigRender = btn.render
            btn.render = klButtonRender
        end
        if type(btn.drawText) == "function" then
            btn._klOrigDrawText = btn.drawText
            btn.drawText = klButtonDrawText
        end
    end
    applyButtonColors(btn)
end

function T.setTabActive(btn, isActive)
    if type(btn) ~= "table" then
        return
    end
    T.styleButton(btn, isActive and "tabActive" or "tab")
end

-------------------------------------------------------------------------------
-- Panel drawing primitives
-------------------------------------------------------------------------------
function T.drawCard(panel, x, y, w, h, accentRgb, title, fontMed)
    if type(panel) ~= "table" or type(panel.drawRect) ~= "function" then
        return
    end
    local s = C.surface
    local b = C.border
    panel:drawRect(x, y, w, h, s.a, s.r, s.g, s.b)
    if type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(x, y, w, h, b.a, b.r, b.g, b.b)
    end
    -- Subtle top sheen hairline for depth
    if w > 4 and h > 4 then
        panel:drawRect(x + 1, y + 1, w - 2, 1, 0.14, 0.72, 0.88, 0.96)
    end
    -- Optional 3px left accent stripe
    if accentRgb ~= nil then
        local ar, ag, ab = unpackRGB(accentRgb, C.accent.r, C.accent.g, C.accent.b)
        panel:drawRect(x, y, 3, h, 0.96, ar, ag, ab)
    end
    -- Optional card header title + subtle hairline divider
    if type(title) == "string" and title ~= "" and type(panel.drawText) == "function" then
        local f = fontMed or (UIFont and UIFont.Medium) or (UIFont and UIFont.Small) or nil
        local maxTitleW = math.max(40, w - 22)
        local disp = T.truncateToWidth(f, title, maxTitleW)
        local fh = T.fontHeight(f)
        panel:drawText(disp, x + 11, y + 5, C.text.r, C.text.g, C.text.b, 1.0, f)
        local lineOff = math.max(25, fh + 7)
        if h >= lineOff + 7 then
            local lineY = y + lineOff
            panel:drawRect(x + 10, lineY, math.max(0, w - 20), 1, 0.55, b.r, b.g, b.b)
        end
    end
end

function T.drawPill(panel, text, x, y, r, g, b, font, h)
    local label = tostring(text or "")
    local f = font or (UIFont and UIFont.Small) or nil
    local fh = T.fontHeight(f)
    local ph = tonumber(h) or math.max(16, fh + 2)
    if ph < fh then
        ph = fh + 2
    end
    local tw = T.measureText(f, label)
    local pw = T.measurePill(f, label)
    if type(panel) ~= "table" then
        return pw + 6
    end
    local cr = tonumber(r) or C.accent.r
    local cg = tonumber(g) or C.accent.g
    local cb = tonumber(b) or C.accent.b
    local bgR = clampNum(cr * 0.22 + 0.03, 0, 1)
    local bgG = clampNum(cg * 0.22 + 0.04, 0, 1)
    local bgB = clampNum(cb * 0.22 + 0.05, 0, 1)

    if type(panel.drawRect) == "function" then
        panel:drawRect(x, y, pw, ph, C.pillBgAlpha, bgR, bgG, bgB)
    end
    if type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(x, y, pw, ph, 0.90, cr, cg, cb)
    end
    if type(panel.drawText) == "function" then
        local tx = x + math.floor((pw - tw) * 0.5)
        local ty = y + math.floor((ph - fh) * 0.5)
        if ty < y then
            ty = y
        end
        panel:drawText(label, tx, ty, cr, cg, cb, 1.0, f)
    end
    return pw + 6
end

function T.drawPillRight(panel, text, rightX, y, r, g, b, font, h)
    local label = tostring(text or "")
    local f = font or (UIFont and UIFont.Small) or nil
    local pw = T.measurePill(f, label)
    local px = math.floor((tonumber(rightX) or 0) - pw)
    T.drawPill(panel, label, px, y, r, g, b, f, h)
    return px - 6
end

function T.drawBar(panel, x, y, w, h, frac, r, g, b, showMidTick)
    if type(panel) ~= "table" or type(panel.drawRect) ~= "function" then
        return
    end
    local ratio = clampNum(frac, 0, 1)
    local cr = tonumber(r) or C.accent.r
    local cg = tonumber(g) or C.accent.g
    local cb = tonumber(b) or C.accent.b
    local dk = C.surfaceDark
    local bd = C.border

    panel:drawRect(x, y, w, h, dk.a, dk.r, dk.g, dk.b)
    local innerW = math.max(0, w - 2)
    local innerH = math.max(1, h - 2)
    local fillW = math.floor(innerW * ratio)
    if fillW > 0 then
        panel:drawRect(x + 1, y + 1, fillW, innerH, 0.95, cr, cg, cb)
        if innerH >= 4 then
            local sheenH = math.min(2, math.max(1, innerH - 2))
            panel:drawRect(x + 1, y + 1, fillW, sheenH, 0.28, 1.0, 1.0, 1.0)
        end
    end
    if showMidTick == true and w >= 8 then
        local midX = x + math.floor(w * 0.5)
        panel:drawRect(midX, y + 1, 1, innerH, 0.80, 0.90, 0.94, 0.96)
    end
    if type(panel.drawRectBorder) == "function" then
        panel:drawRectBorder(x, y, w, h, 0.90, bd.r, bd.g, bd.b)
    end
end

function T.drawSectionHeader(panel, text, x, y, w, r, g, b, font)
    if type(panel) ~= "table" then
        return
    end
    local f = font or (UIFont and UIFont.Small) or nil
    local label = tostring(text or "")
    local cr = tonumber(r) or C.accent.r
    local cg = tonumber(g) or C.accent.g
    local cb = tonumber(b) or C.accent.b
    if type(panel.drawText) == "function" then
        panel:drawText(label, x, y, cr, cg, cb, 1.0, f)
    end
    if type(panel.drawRect) == "function" and type(w) == "number" then
        local tw = T.measureText(f, label)
        local th = T.fontHeight(f)
        local ruleX = x + math.floor(tw) + 8
        local ruleW = (x + w) - ruleX
        if ruleW > 4 then
            local ruleY = y + math.floor(th * 0.55)
            panel:drawRect(ruleX, ruleY, ruleW, 1, 0.52,
                clampNum(cr * 0.65 + 0.10, 0, 1),
                clampNum(cg * 0.65 + 0.14, 0, 1),
                clampNum(cb * 0.65 + 0.18, 0, 1))
        end
    end
end

-------------------------------------------------------------------------------
-- World-space tinted SpriteRenderer + TextManager frosted pills
-------------------------------------------------------------------------------
function T.getWhiteTexture()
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

function T.drawWorldRect(tex, x, y, w, h, r, g, b, a)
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

function T.drawWorldBorder(tex, x, y, w, h, r, g, b, a)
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
    local ok1 = T.drawWorldRect(tex, bx, by, bw, 1, r, g, b, a)
    if not ok1 then
        return false
    end
    T.drawWorldRect(tex, bx, by + bh - 1, bw, 1, r, g, b, a)
    T.drawWorldRect(tex, bx, by + 1, 1, bh - 2, r, g, b, a)
    T.drawWorldRect(tex, bx + bw - 1, by + 1, 1, bh - 2, r, g, b, a)
    return true
end

function T.drawWorldPill(tm, tex, font, text, cx, y, r, g, b, accentRgb, alpha, centered)
    local label = tostring(text or "")
    local a = clampNum(alpha or 1.0, 0, 1)
    local tw = #label * 7
    local th = 14
    if tm then
        local canUseTm = (type(tm) == "table")
        if not canUseTm and font ~= nil and not isDedicatedServerSafe() then
            canUseTm = true
            if type(tm.getFontFromEnum) == "function" then
                local okF, af = pcall(function() return tm:getFontFromEnum(font) end)
                if not okF or af == nil then
                    canUseTm = false
                end
            end
        end
        if canUseTm then
            if type(tm.MeasureStringX) == "function" then
                local okX, mw = pcall(function() return tm:MeasureStringX(font, label) end)
                if okX and type(mw) == "number" and (#label == 0 or mw > 0) then
                    tw = mw
                end
            end
            if type(tm.MeasureStringY) == "function" then
                local okY, mh = pcall(function() return tm:MeasureStringY(font, label) end)
                if okY and type(mh) == "number" and mh >= 10 and mh <= 28 then
                    th = mh
                end
            end
        end
    else
        tw = T.measureTextX(font, label)
        th = T.measureTextY(font, label)
    end

    local hasAccent = (accentRgb ~= nil)
    local padL = hasAccent and 9 or 7
    local padR = 7
    local padY = 3
    local boxW = math.floor(tw + padL + padR)
    local boxH = math.floor(th + padY * 2)
    local boxX = (centered ~= false) and math.floor(cx - boxW * 0.5) or math.floor(cx)
    local boxY = math.floor(y)

    local drewBg = false
    if tex then
        local wb = C.worldBg
        local wbd = C.worldBorder
        drewBg = T.drawWorldRect(tex, boxX, boxY, boxW, boxH, wb.r, wb.g, wb.b, wb.a * a)
        if drewBg then
            T.drawWorldBorder(tex, boxX, boxY, boxW, boxH, wbd.r, wbd.g, wbd.b, wbd.a * a)
            if hasAccent then
                local ar, ag, ab = unpackRGB(accentRgb, r or C.accent.r, g or C.accent.g, b or C.accent.b)
                T.drawWorldRect(tex, boxX, boxY, 2, boxH, ar, ag, ab, 0.96 * a)
            end
        end
    end

    if tm and type(tm.DrawString) == "function" then
        local tx = boxX + padL
        local ty = boxY + padY
        local tr = tonumber(r) or C.text.r
        local tg = tonumber(g) or C.text.g
        local tb = tonumber(b) or C.text.b
        pcall(function()
            if not drewBg then
                tm:DrawString(font, tx - 1, ty + 1, label, 0.0, 0.0, 0.0, 0.72 * a)
            end
            tm:DrawString(font, tx + 1, ty + 1, label, 0.0, 0.0, 0.0, 0.88 * a)
            tm:DrawString(font, tx, ty, label, tr, tg, tb, 0.98 * a)
        end)
    end

    return boxX, boxY, boxW, boxH
end

-------------------------------------------------------------------------------
-- Semantic color helpers (return r, g, b)
-------------------------------------------------------------------------------
function T.statusColor(status, tripped, override)
    if tripped then
        return 1.00, 0.38, 0.22
    elseif override then
        return 0.98, 0.84, 0.30
    end
    local st = string.upper(tostring(status or "OFFLINE"))
    if st == "ONLINE" then
        return 0.24, 0.88, 0.54
    elseif st == "DEGRADED" then
        return 0.96, 0.76, 0.26
    elseif st == "OVERRIDE" then
        return 0.98, 0.84, 0.30
    elseif st == "TRIPPED" then
        return 1.00, 0.38, 0.22
    end
    return 0.52, 0.58, 0.64
end

function T.tierColor(tier)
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

function T.postureColor(posture)
    local p = string.upper(tostring(posture or "CALM"))
    if p == "RETREATING" then
        return 0.98, 0.32, 0.48
    elseif p == "ENGAGED" then
        return 1.00, 0.46, 0.24
    elseif p == "ALERT" then
        return 0.98, 0.82, 0.28
    end
    return 0.36, 0.88, 0.74
end

function T.loadColor(ratio)
    local v = tonumber(ratio) or 0
    if v > 0.95 then
        return 0.96, 0.32, 0.26
    elseif v >= 0.70 then
        return 0.96, 0.74, 0.24
    end
    return 0.24, 0.88, 0.52
end

function T.threatColor(band)
    local b = string.upper(tostring(band or "QUIET"))
    if b == "WAVE ACTIVE" or b == "WAVE INBOUND" then
        return 0.98, 0.36, 0.30
    elseif b == "HIGH ACTIVITY" then
        return 0.98, 0.76, 0.28
    elseif b == "DEAD-ZONE CALM" then
        return 0.42, 0.90, 0.98
    end
    return 0.66, 0.86, 0.74
end

return T
