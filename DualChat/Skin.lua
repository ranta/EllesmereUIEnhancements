-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Dual Chat: Skin: draw our panel and data bars in the same look
--  as EllesmereUI Chat.
--
--  The look is read from EllesmereUI Chat's settings once per session (it is
--  reload-gated there too):
--    "forever" : WoW Forever style - the bronze line (Slim / Slim Textured)
--                or the Heavy Bronze window frame, via EllesmereUI's public
--                ForeverBorder* / ForeverHeavy* helpers.
--    "eui"     : EllesmereUI style - the chat fill plus the chat's own panel
--                border settings, via EllesmereUI.ApplyBorderStyle.
--    "plain"   : anything else (Blizzard / Classic style, or EllesmereUI Chat
--                not loaded) - chat fill with a thin line.
--  Everything is drawn on frames of ours; nothing here touches EUI's frames.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.DC then return end
local EUI = ns.EUI

local Skin = {}
ns.Skin = Skin

local look, kind  -- latched on first use

function Skin.Look()
    if look then return look, kind end
    local c = ns.ChatSettings()
    -- No chat settings yet: answer "plain" but don't latch, so a later call
    -- (once EllesmereUI Chat's settings exist) still finds the real look.
    if not c then return "plain", nil end
    look = "plain"
    if not c.useClassicStyle then
        if c.useBlizzardStyle then
            if EUI.IS_FOREVER == true and c.useForeverStyle == true
                and EUI.ForeverBorderOK and EUI.ForeverBorderOK()
                and EUI.ForeverBorder and EUI.ForeverBorderKind then
                look = "forever"
                kind = EUI.ForeverBorderKind(c.foreverBorder)
            end
        elseif EUI.ApplyBorderStyle then
            look = "eui"
        end
    end
    return look, kind
end

-- Inner padding a frame's content should keep from its edges in this look.
function Skin.Padding()
    local l = Skin.Look()
    if l == "forever" then return kind == "heavy" and 9 or 7 end
    return 4
end

-------------------------------------------------------------------------------
--  Building (once per frame)
-------------------------------------------------------------------------------
-- s = Skin.New(frame): a skin layer under everything else on `frame`.
function Skin.New(frame)
    local l, k = Skin.Look()
    local host = CreateFrame("Frame", nil, frame)
    host:SetAllPoints(frame)
    host:SetFrameLevel(frame:GetFrameLevel())
    host:EnableMouse(false)
    local s = { frame = frame, host = host, look = l }

    if l == "forever" and k == "heavy" then
        host:SetScale(EUI.FOREVER_HEAVY and EUI.FOREVER_HEAVY.k or 1)
        s.fill = host:CreateTexture(nil, "BACKGROUND")
        s.heavy = EUI.ForeverHeavy(host, "BORDER")
        if s.heavy then
            EUI.ForeverHeavySeat(s.heavy, host, "TOPLEFT", 0, 0, 0, 0)
            EUI.ForeverHeavyFill(s.heavy, s.fill, host, "TOPLEFT", 0, 0, 0, 0)
        else
            s.fill:SetAllPoints(host)
        end
    elseif l == "forever" then
        s.fill = host:CreateTexture(nil, "BACKGROUND")
        s.rim = EUI.ForeverBorder(host, "BORDER", 0, nil, k)
        local f = EUI.FOREVER_BORDER and EUI.FOREVER_BORDER.fill or 2.75
        if s.rim then EUI.ForeverBorderSeat(s.rim, host, "TOPLEFT", 0, 0, 0, 0) end
        s.fill:SetPoint("TOPLEFT", host, "TOPLEFT", f, -f)
        s.fill:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", -f, f)
    elseif l == "eui" then
        s.fill = host:CreateTexture(nil, "BACKGROUND")
        s.fill:SetAllPoints(host)
        local ok, b = pcall(CreateFrame, "Frame", nil, host, "BackdropTemplate")
        s.border = ok and b or CreateFrame("Frame", nil, host)
        s.border:SetAllPoints(host)
        s.border:EnableMouse(false)
        -- Above the frame's own content (title strip, text), like EUI's chat border.
        s.border:SetFrameLevel(frame:GetFrameLevel() + 3)
    else
        s.fill = host:CreateTexture(nil, "BACKGROUND")
        s.fill:SetAllPoints(host)
        s.line = CreateFrame("Frame", nil, host)
        s.line:SetAllPoints(host)
        ns.AddBorder(s.line, 1, 1, 1, 0.12)
    end
    return s
end

-- A divider under a title strip (WoW Forever slim line only), or nil.
function Skin.NewDivider(s)
    if s.look ~= "forever" or s.heavy or not EUI.ForeverBorderDivider then return nil end
    return EUI.ForeverBorderDivider(s.host, "ARTWORK")
end

-------------------------------------------------------------------------------
--  Painting (on every settings refresh)
-------------------------------------------------------------------------------
local function EUIBorderColor(c)
    local mode = c.panelBorderColorMode or "custom"
    if mode == "accent" then
        local r, g, b = ns.AccentColor()
        return r, g, b
    elseif mode == "class" then
        local _, class = UnitClass("player")
        local cc = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
        if cc then return cc.r, cc.g, cc.b end
        return 1, 1, 1
    end
    local col = c.panelBorderColor or { r = 1, g = 1, b = 1 }
    return col.r or 1, col.g or 1, col.b or 1
end

local THICKNESS = { none = 0, thin = 1, normal = 2, heavy = 3, strong = 4 }

-- bgAlpha: optional override of the fill alpha (data bars without backdrop).
function Skin.Paint(s, shown, bgAlpha)
    s.host:SetShown(shown ~= false)
    if shown == false then return end
    local r, g, b, a = ns.ChatBgColor()
    s.fill:SetColorTexture(r, g, b, bgAlpha or a)

    if s.border then
        local c = ns.ChatSettings() or {}
        local key = c.panelBorderThickness or "none"
        local size = THICKNESS[key] or 1  -- (EUI's own fallback for an unknown key)
        local tex = c.panelBorderTexture or "solid"
        local br, bg, bb = EUIBorderColor(c)
        local alpha = c.panelBorderOpacity
        if alpha == nil then alpha = (c.panelBorderColorMode or "custom") == "custom" and 0.18 or 0.5 end
        if c.hideBorders then size = 0 end
        local px = EUI.BorderPx and EUI.BorderPx(c.panelBorderThicknessPx, size, tex) or nil
        pcall(EUI.ApplyBorderStyle, s.border, size, br, bg, bb, alpha, tex,
            c.panelBorderOffsetX, c.panelBorderOffsetY, c.panelBorderShiftX, c.panelBorderShiftY,
            "chat", key, nil, px)
        s.border:SetShown(size > 0)
    end
end

-------------------------------------------------------------------------------
--  Title strip styling for the current look
--    returns: strip fill { r, g, b, a } or nil, title text color, underline
--    color or nil, title font size
-------------------------------------------------------------------------------
function Skin.TitleStyle()
    local l = Skin.Look()
    local c = ns.ChatSettings() or {}
    local size = c.tabFontSize or 11
    if l == "forever" then
        return nil, { 1, 0.82, 0, 1 }, nil, size
    end
    local ar, ag, ab = ns.AccentColor()
    if l == "eui" then
        local bgc = c.tabBackgroundColorActive or { r = 0.03, g = 0.045, b = 0.05, a = 0.65 }
        local fc = c.tabFontColorActive or { r = 1, g = 1, b = 1, a = 1 }
        local line
        if c.activeUnderline ~= false then
            if (c.activeUnderlineColorMode or "accent") == "accent" then
                line = { ar, ag, ab, 1 }
            else
                local u = c.activeUnderlineColor or { r = ar, g = ag, b = ab, a = 1 }
                line = { u.r, u.g, u.b, u.a or 1 }
            end
        end
        return { bgc.r, bgc.g, bgc.b, bgc.a or 0.65 }, { fc.r, fc.g, fc.b, fc.a or 1 }, line, size
    end
    return nil, { 1, 1, 1, 1 }, { ar, ag, ab, 1 }, size
end
