-------------------------------------------------------------------------------
--  EllesmereUIDualChat - Core
--
--  Companion to EllesmereUI Chat: an ElvUI-style right panel that SHOWS
--  loot / trade / etc. messages read-only, plus data bars under both chats.
--
--  Design rules (taken from EllesmereUIChat's own measured taint notes):
--    * The right panel is entirely our own frames: it is not a Blizzard chat
--      window, has no edit box and can never become the active chat.
--    * We never touch Blizzard chat frames, tabs or edit boxes, never hook
--      FCF_* / FCFDock_* / chat OnEvent, never call FCF_OpenNewWindow.
--    * Changing what the MAIN chat shows only writes the chat window config
--      through the C API and then reloads, so Blizzard rebuilds it securely.
--    * No files of other addons are modified. The only EllesmereUIChat
--      internals read are its settings table and its main panel frame (to
--      hang the left data bar under it), both guarded (see Bridge).
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if EUI_CLIENT_BLOCKED then return end
local EUI = _G.EllesmereUI
if not EUI then return end

ns.EUI = EUI
ns.ADDON_NAME = ADDON_NAME
ns.DC = true

-------------------------------------------------------------------------------
--  Saved variables
-------------------------------------------------------------------------------
ns.DEFAULTS = {
    enabled = true,
    right = {
        width = 412,
        height = 180,
        position = nil,          -- { point, relPoint, x, y } (unlock mode)
        tabStrip = 24,           -- height of the tab strip at the top
        stripAlpha = 0.45,
        tabName = "Loot / Trade",
        -- Which message categories the panel shows: "show" or "hidden".
        -- (ElvUI's Loot / Trade set; Crafting is off there too.)
        route = {
            loot = "show", money = "show", currency = "show", xp = "show",
            honor = "show", rep = "show", skill = "show", tradeskill = "hidden",
            trade = "show",
        },
        fontSize = 12,
        timestamps = true,       -- uses Blizzard's timestamp format setting
        maxLines = 500,
        historyLines = 100,      -- lines kept across reloads (0 = off)
    },
    bars = {
        height = 22,
        gap = 2,
        backdrop = true,
        time24 = true,
        serverTime = false,
        left  = { enabled = true, slots = { "time", "friends", "guild" } },
        right = { enabled = true, slots = { "durability", "bags", "gold" } },
    },
}

ns.CHAR_DEFAULTS = {
    collapsed = false,  -- right panel hidden (/dualchat toggle)
    history = { {} },   -- saved lines: history[1] = { { text, r, g, b }, ... }
    moved = nil,        -- what was taken out of the main chat: { groups = {}, channels = {} }
}

local function MergeDefaults(dst, src)
    for k, v in pairs(src) do
        if type(v) == "table" then
            if type(dst[k]) ~= "table" then dst[k] = {} end
            MergeDefaults(dst[k], v)
        elseif dst[k] == nil then
            dst[k] = v
        end
    end
    return dst
end

-------------------------------------------------------------------------------
--  Helpers
-------------------------------------------------------------------------------
local PREFIX = "|cff0cd29fDual Chat|r: "
function ns.Print(msg, ...)
    if select("#", ...) > 0 then msg = msg:format(...) end
    DEFAULT_CHAT_FRAME:AddMessage(PREFIX .. msg)
end

function ns.IsSecret(...)
    local f = _G.issecretvalue
    if not f then return false end
    for i = 1, select("#", ...) do
        if f((select(i, ...))) then return true end
    end
    return false
end

function ns.IsUnlockActive()
    local fn = EUI.IsUnlockModeActive
    if not fn then return false end
    local ok, v = pcall(fn, EUI)  -- works for both the method and the plain-function form
    return ok and v == true
end

function ns.Font()
    local path, flags
    if EUI.GetFontPath then
        local ok, p = pcall(EUI.GetFontPath, "chat")
        if ok then path = p end
    end
    if EUI.GetFontOutlineFlag then
        local ok, f = pcall(EUI.GetFontOutlineFlag, "chat")
        if ok then flags = f end
    end
    return path or STANDARD_TEXT_FONT, flags or ""
end

function ns.SetFont(fs, size)
    local path, flags = ns.Font()
    if not fs:SetFont(path, size, flags) then
        fs:SetFont(STANDARD_TEXT_FONT, size, "")
    end
end

function ns.AccentColor()
    if EUI.GetAccentColor then
        local ok, r, g, b = pcall(EUI.GetAccentColor)
        if ok and r then return r, g, b end
    end
    return 0.05, 0.82, 0.61
end

-- 1px border via EllesmereUI's pixel-perfect helper when present.
function ns.AddBorder(frame, r, g, b, a)
    local PP = EUI.PP
    if PP and PP.CreateBorder then
        if pcall(PP.CreateBorder, frame, r, g, b, a, 1) then return end
    end
    -- Fallback: four textures.
    local function edge(p1, p2, horiz)
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetColorTexture(r, g, b, a)
        t:SetPoint(p1); t:SetPoint(p2)
        if horiz then t:SetHeight(1) else t:SetWidth(1) end
    end
    edge("TOPLEFT", "TOPRIGHT", true)
    edge("BOTTOMLEFT", "BOTTOMRIGHT", true)
    edge("TOPLEFT", "BOTTOMLEFT", false)
    edge("TOPRIGHT", "BOTTOMRIGHT", false)
end

-------------------------------------------------------------------------------
--  Bridge to EllesmereUIChat (read-only lookups).
--  Everything here is optional: when a lookup fails we fall back to sane
--  defaults, so an EllesmereUIChat update can at worst change the look.
-------------------------------------------------------------------------------
function ns.EUIChatLoaded()
    return C_AddOns and C_AddOns.IsAddOnLoaded and C_AddOns.IsAddOnLoaded("EllesmereUIChat") or false
end

-- The chat module's settings table (colors, channel abbreviation).
function ns.ChatSettings()
    local db = _G._ECHAT_DB
    return db and db.profile and db.profile.chat or nil
end

function ns.ChatBgColor()
    local c = ns.ChatSettings()
    if c then
        return c.bgR or 0.03, c.bgG or 0.045, c.bgB or 0.05, c.bgAlpha or 0.65
    end
    return 0.03, 0.045, 0.05, 0.65
end

-- EllesmereUIChat's own background panel for a chat frame (a UIParent child it
-- places numerically from the chat frame's rect), or nil. Only used to hang
-- the left data bar under the main chat.
function ns.GetEUIPanel(cf)
    local cfd = EUI._chatCFD
    if type(cfd) ~= "function" or not cf then return nil end
    local ok, d = pcall(cfd, cf)
    return ok and type(d) == "table" and d.bg or nil
end

-------------------------------------------------------------------------------
--  Refresh fan-out (options call this after every change)
-------------------------------------------------------------------------------
function ns.Refresh()
    if ns.RightPanel then ns.RightPanel:ApplyLayout() end
    if ns.DataBars then ns.DataBars:ApplyLayout() end
end

-------------------------------------------------------------------------------
--  Boot
-------------------------------------------------------------------------------
-- Settings from v0.1/v0.2 (real pinned chat window) that no longer exist.
local STALE_RIGHT = { "stripBackdrop", "autoFit", "offL", "offR", "offT", "offB", "showHint", "allowCombatLog", "linkTooltips", "fade", "fadeTime" }

local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:RegisterEvent("PLAYER_LOGIN")
boot:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        EllesmereUIDualChatDB = MergeDefaults(EllesmereUIDualChatDB or {}, ns.DEFAULTS)
        EllesmereUIDualChatCharDB = MergeDefaults(EllesmereUIDualChatCharDB or {}, ns.CHAR_DEFAULTS)
        ns.db = EllesmereUIDualChatDB
        ns.cdb = EllesmereUIDualChatCharDB
        for _, k in ipairs(STALE_RIGHT) do ns.db.right[k] = nil end
        ns.db.setup = nil
        -- v0.3/v0.4 had two tabs (Loot, Trade) and LFG/General channels:
        -- one combined tab now. Any old tab choice means "show".
        local route = ns.db.right.route
        for k, v in pairs(route) do
            if v == "tab1" or v == "tab2" or v == "both" then route[k] = "show" end
        end
        route.lfg, route.general = nil, nil
        ns.db.right.tab1Name, ns.db.right.tab2Name = nil, nil
        ns.cdb.tab = nil
        local hist = ns.cdb.history
        for i = #hist, 2, -1 do hist[i] = nil end  -- keep the first tab's lines
        -- The data bar hide button is gone: drop its settings, and never
        -- leave a panel hidden with no button to bring it back.
        if ns.db.toggle then
            ns.db.toggle = nil
            ns.cdb.collapsed = false
        end
        if ns.cdb.pinnedID then ns.oldPinnedID = ns.cdb.pinnedID end
        ns.cdb.pinnedID, ns.cdb.setupDone = nil, nil
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_LOGIN" then
        if ns.RightPanel then ns.RightPanel:Init() end
        if ns.DataBars then ns.DataBars:Init() end
        ns.Refresh()
        if ns.oldPinnedID then
            C_Timer.After(5, function()
                ns.Print("The right panel now shows messages by itself. The chat window it used before (ChatFrame%d) is a normal window again: close it from its tab's right-click menu if you don't want it.", ns.oldPinnedID)
            end)
        end
        self:UnregisterEvent("PLAYER_LOGIN")
    end
end)

-------------------------------------------------------------------------------
--  Slash command
-------------------------------------------------------------------------------
local HELP = "/dualchat [options] | toggle | clear | reset"
SLASH_EUIDUALCHAT1 = "/dualchat"
SLASH_EUIDUALCHAT2 = "/euidc"
SlashCmdList.EUIDUALCHAT = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    local RP = ns.RightPanel
    if msg == "toggle" then
        RP:ToggleCollapsed()
    elseif msg == "clear" then
        RP:ClearTab()
    elseif msg == "reset" then
        ns.db.right.position = nil
        ns.Refresh()
        ns.Print("Right panel position reset.")
    elseif msg == "help" then
        ns.Print(HELP)
    else
        if InCombatLockdown() then ns.Print("Options can't open in combat."); return end
        if EUI.OpenPlugin and EUI.OpenPlugin(ADDON_NAME) then return end
        ns.Print(HELP)
    end
end

-- Keybind-friendly global.
function EllesmereUIDualChat_ToggleRight()
    if ns.RightPanel then ns.RightPanel:ToggleCollapsed() end
end
