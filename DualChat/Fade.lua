-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Dual Chat: Fade with the main chat
--
--  EllesmereUI Chat fades its panels when idle (and hides them by its
--  visibility rules). There is no public event for that, so we read the
--  alpha of EUI's chat panels (a read of EUI's own frames, never a write or
--  hook) a few times a second and copy it onto our panel and data bars.
--
--  Which panel: EUI only re-fades panels that are shown, and Blizzard's dock
--  hides ChatFrame1 while another docked tab (combat log, whispers) is
--  selected. So we take the highest alpha among the SHOWN chat panels; none
--  shown at all means EUI hid the whole chat (alpha 0).
--
--  At alpha 0 our frames also stop taking the mouse (as EUI's do), so an
--  invisible panel never blocks clicks or camera drags. While visible,
--  hovering the right panel shows it fully so its links stay readable.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.DC then return end

local Fade = {}
ns.Fade = Fade

local INTERVAL = 0.05
local accum = 0
local lastRight, lastLeft

local function MaxWindows()
    local cc = Constants and Constants.ChatFrameConstants
    return (cc and cc.MaxChatWindows) or NUM_CHAT_WINDOWS or 10
end

-- Highest alpha among EUI's shown chat panels; 0 when it has panels but
-- none is shown; nil when it has none (not loaded / not built yet).
local function Read()
    local any, best = false, nil
    for i = 1, MaxWindows() do
        local cf = _G["ChatFrame" .. i]
        local bg = cf and ns.GetEUIPanel(cf)
        if bg then
            any = true
            if bg:IsShown() then
                local ok, a = pcall(bg.GetAlpha, bg)
                if ok and type(a) == "number" and not ns.IsSecret(a) then
                    best = best and math.max(best, a) or a
                end
            end
        end
    end
    if not any then return nil end
    return best or 0
end

local function Apply(rightAlpha, leftAlpha)
    if rightAlpha == lastRight and leftAlpha == lastLeft then return end
    local panel = ns.RightPanel and ns.RightPanel:GetFrame()
    if panel then panel:SetAlpha(rightAlpha) end
    if ns.RightPanel and ns.RightPanel.SetMouseEnabled then ns.RightPanel:SetMouseEnabled(rightAlpha > 0) end
    local bars = ns.DataBars and ns.DataBars:GetBars()
    if bars then
        if bars.Right then bars.Right:SetAlpha(rightAlpha) end
        if bars.Left then bars.Left:SetAlpha(leftAlpha) end
    end
    if ns.DataBars and ns.DataBars.SetMouseEnabled then
        ns.DataBars:SetMouseEnabled("Right", rightAlpha > 0)
        ns.DataBars:SetMouseEnabled("Left", leftAlpha > 0)
    end
    lastRight, lastLeft = rightAlpha, leftAlpha
end

local ticker = CreateFrame("Frame")
ticker:Hide()
ticker:SetScript("OnUpdate", function(_, dt)
    accum = accum + dt
    if accum < INTERVAL then return end
    accum = 0
    local a = Read() or 1
    if ns.IsUnlockActive() then a = 1 end
    local right = a
    -- Hover wakes a faded panel, but never one EUI's visibility rules hid.
    if a > 0 then
        local panel = ns.RightPanel and ns.RightPanel:GetFrame()
        local bars = ns.DataBars and ns.DataBars:GetBars()
        if (panel and panel:IsMouseOver()) or (bars and bars.Right and bars.Right:IsMouseOver()) then
            right = 1
        end
    end
    Apply(right, a)
end)

-- Called on every settings refresh.
function Fade.Refresh()
    -- (EUI's chat panels may not exist yet at login: Read() returns nil and
    -- we stay fully shown until they do.)
    local on = ns.db.enabled and ns.db.right.fadeWithChat and ns.EUIChatLoaded()
    ticker:SetShown(on and true or false)
    if not on then Apply(1, 1) end
end
