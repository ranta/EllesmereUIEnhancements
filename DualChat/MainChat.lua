-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Dual Chat: Main chat clean-up
--
--  Optional: take the categories the right panel shows out of the MAIN chat
--  (ElvUI does the same when it sets up its right chat), and put them back.
--
--  Changing a live chat frame's message list from Lua (ChatFrame_RemoveMessageGroup
--  and friends) writes Blizzard's chat tables from insecure code, which taints
--  the chat box. So we only write the per-character chat CONFIG through the C
--  API and reload; Blizzard then rebuilds the main chat from it securely.
--
--  WoW Forever only lets addon code reload inside a click/keypress, and only
--  when the reload is asked for FIRST in that click. So the confirm click
--  reloads, then writes the config (the client reloads after the click's code
--  has finished, so the writes and saved variables still land).
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.DC then return end
local EUI = ns.EUI

local MainChat = {}
ns.MainChat = MainChat

local REQUIRED = { "GetChatWindowMessages", "GetChatWindowChannels", "AddChatWindowMessages",
    "RemoveChatWindowMessages", "AddChatWindowChannel", "RemoveChatWindowChannel" }

function MainChat.Available()
    for _, fn in ipairs(REQUIRED) do
        if type(_G[fn]) ~= "function" then return false, fn end
    end
    return true
end

-- Message groups currently on the main window (window 1).
local function MainGroups()
    local set = {}
    local list = { pcall(GetChatWindowMessages, 1) }
    if list[1] then
        for i = 2, #list do
            local g = list[i]
            if type(g) == "string" and not ns.IsSecret(g) then set[g] = true end
        end
    end
    return set
end

-- Channel names configured on the main window, localized as the game has them.
local function MainChannels()
    local out = {}
    local list = { pcall(GetChatWindowChannels, 1) }
    if list[1] then
        for i = 2, #list, 2 do
            local ch = list[i]
            if type(ch) == "string" and not ns.IsSecret(ch) then out[#out + 1] = ch end
        end
    end
    return out
end

local function IsShownCat(cat)
    return ns.db.right.shown[cat.key] == true
end

local function ChannelMatches(cat, name)
    if not cat.channel then return false end
    return name:lower():gsub("%s", ""):find(cat.channel.name, 1, true) ~= nil
end

-- What MoveFromMain would remove right now: groups present on the main window
-- and matching channels, for every category the right panel shows.
local function Plan()
    local groups, channels = {}, {}
    local present = MainGroups()
    local mainCh = MainChannels()
    for _, cat in ipairs(ns.CATS) do
        if IsShownCat(cat) then
            if cat.group and present[cat.group] then groups[#groups + 1] = cat.group end
            for _, ch in ipairs(mainCh) do
                if ChannelMatches(cat, ch) and not tContains(channels, ch) then
                    channels[#channels + 1] = ch
                end
            end
        end
    end
    return groups, channels
end

local function WriteMove(groups, channels)
    local moved = ns.cdb.moved or { groups = {}, channels = {} }
    for _, g in ipairs(groups) do
        pcall(RemoveChatWindowMessages, 1, g)
        if not tContains(moved.groups, g) then moved.groups[#moved.groups + 1] = g end
    end
    for _, ch in ipairs(channels) do
        pcall(RemoveChatWindowChannel, 1, ch)
        if not tContains(moved.channels, ch) then moved.channels[#moved.channels + 1] = ch end
    end
    ns.cdb.moved = moved
end

local function WriteRestore()
    local moved = ns.cdb.moved
    if not moved then return end
    for _, g in ipairs(moved.groups) do pcall(AddChatWindowMessages, 1, g) end
    for _, ch in ipairs(moved.channels) do pcall(AddChatWindowChannel, 1, ch) end
    ns.cdb.moved = nil
end

-- Confirm popup whose confirm click reloads first, then runs `work`.
local function ConfirmReload(title, message, confirmText, work)
    if EUI.ShowConfirmPopup then
        EUI:ShowConfirmPopup({
            title = title,
            message = message,
            confirmText = confirmText,
            cancelText = "Cancel",
            reload = true,
            onConfirm = work,
        })
        return
    end
    -- Fallback: Blizzard popup, reload asked for first in the click.
    StaticPopupDialogs.EUIDUALCHAT_CONFIRM = {
        text = title .. "\n\n" .. message,
        button1 = confirmText,
        button2 = CANCEL or "Cancel",
        OnAccept = function() ReloadUI(); work() end,
        timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
    }
    StaticPopup_Show("EUIDUALCHAT_CONFIRM")
end

local function Precheck()
    if InCombatLockdown() then ns.Print("Not in combat."); return false end
    local ok, missing = MainChat.Available()
    if not ok then ns.Print("This client lacks %s; can't change the main chat.", missing); return false end
    return true
end

function MainChat.ConfirmMove()
    if not Precheck() then return end
    local groups, channels = Plan()
    if #groups == 0 and #channels == 0 then
        ns.Print("The main chat already shows none of the right panel's messages.")
        return
    end
    ConfirmReload("Dual Chat",
        ("Stop showing the right panel's messages in the main chat too?\n(%d message types, %d channels)\n\nThis reloads your UI. You can undo it here later.")
            :format(#groups, #channels),
        "Move & Reload",
        function() WriteMove(groups, channels) end)
end

function MainChat.ConfirmRestore()
    if not Precheck() then return end
    if not ns.cdb.moved then
        ns.Print("Nothing was moved out of the main chat on this character.")
        return
    end
    ConfirmReload("Dual Chat",
        "Show those messages in the main chat again?\n\nThis reloads your UI.",
        "Restore & Reload",
        WriteRestore)
end

-------------------------------------------------------------------------------
--  Mirror: size the main chat like the right panel and place it at the mirror
--  image of the panel's spot (same gap from the left screen edge as the panel
--  has from the right one, same height from the bottom).
--
--  EllesmereUI Chat owns ChatFrame1's rect: it keeps chatPosition / chatSize
--  in its own settings and applies them through its own taint-safe anchor
--  path (never SetSize on ChatFrame1, which taints the dock). Moving the frame
--  from here would fight that and taint chat, so we only write those two
--  settings and reload; EllesmereUI Chat places the window on login, exactly
--  as if it had been dragged and resized there with its own grip.
-------------------------------------------------------------------------------
local MIN_W, MIN_H = 220, 100 -- EllesmereUI Chat's own resize grip limits

-- A frame's rect in screen pixels: left, bottom, right, top (nil when
-- unresolved or secret; also when hidden if mustShow). ChatFrame1 itself can
-- be hidden while another tab is selected and still has its rect.
local function ScreenRect(f, mustShow)
    if not f or (mustShow and not f:IsShown()) then return nil end
    local l, b, w, h = f:GetRect()
    if not (l and b and w and h) or ns.IsSecret(l, b, w, h) then return nil end
    local s = f:GetEffectiveScale()
    return l * s, b * s, (l + w) * s, (b + h) * s
end

local function EUIChatData(cf)
    local cfd = EUI._chatCFD
    if type(cfd) ~= "function" then return nil end
    local ok, d = pcall(cfd, cf)
    return ok and type(d) == "table" and d or nil
end

-- The chatPosition / chatSize that mirror the right panel, or nil + reason.
local function MirrorTarget()
    local cfg = ns.ChatSettings()
    if not (ns.EUIChatLoaded() and cfg) then return nil, "EllesmereUI Chat isn't loaded." end
    if ns.IsUnlockActive() then return nil, "Close Unlock Mode first." end
    local RP = ns.RightPanel
    if not ns.db.enabled or RP:IsCollapsed() then return nil, "Show the right panel first." end

    local cf1 = _G.ChatFrame1
    local d = EUIChatData(cf1)
    local pl, pb, pr, pt = ScreenRect(RP:GetFrame(), true)
    local cl, cb, cr, ct = ScreenRect(cf1)
    local gl, gb, gr, gt = ScreenRect(d and d.bg)
    if not (pl and cl and gl) then return nil, "Can't read the window positions right now." end

    -- The tab row sits on Blizzard's dock above the panel background: the
    -- main chat's visible top is the tabs' top, so the right panel's height
    -- (title strip included) maps onto background + tabs.
    -- EllesmereUI Chat draws its own tabs: each sits on the bottom of
    -- Blizzard's (invisible) tab and is its own tab height tall, which is
    -- shorter than Blizzard's 26px dock. The Blizzard look shows Blizzard's
    -- tab itself.
    local _, tb, _, tt = ScreenRect(_G.ChatFrame1Tab)
    if tb then
        local forever = ns.Skin.Look() == "forever"
        local top = tt
        if forever or not cfg.useBlizzardStyle then
            local tabH = (cfg.useClassicStyle and 32) or (forever and 28) or (cfg.tabHeight or 24)
            top = tb + tabH * d.bg:GetEffectiveScale()
        end
        if top > gt then gt = top end
    end

    -- How far the visible chat panel reaches past ChatFrame1 on each side
    -- (tab row, input box, padding), so the PANEL ends up the panel's size.
    local il, ib, ir, it = cl - gl, cb - gb, gr - cr, gt - ct

    -- A sidebar on the panel's left counts toward the gap from the screen
    -- edge, so the whole main chat sits as far in as the right panel.
    -- A sidebar set to "never" stays a shown (invisible) frame, so go by the
    -- setting, not the frame: only a left sidebar that can appear counts.
    local side = 0
    if not cfg.sidebarRight and (cfg.sidebarVisibility or "always") ~= "never" then
        local sl = ScreenRect(d.sidebar, true)
        if sl and sl < gl then side = gl - sl end
    end

    local screenW = UIParent:GetWidth() * UIParent:GetEffectiveScale()
    local left = (screenW - pr) + side
    local w = (pr - pl) - il - ir
    local h = (pt - pb) - ib - it
    local x = left + il
    local y = pb + ib

    local s = cf1:GetEffectiveScale()
    w, h = math.max(MIN_W, math.floor(w / s + 0.5)), math.max(MIN_H, math.floor(h / s + 0.5))
    return { point = "BOTTOMLEFT", relPoint = "BOTTOMLEFT", x = x / s, y = y / s }, { w = w, h = h }
end

function MainChat.ConfirmMirror()
    if InCombatLockdown() then ns.Print("Not in combat."); return end
    local pos, size = MirrorTarget()
    if not pos then ns.Print(size); return end
    ConfirmReload("Dual Chat",
        "Resize the main chat to the right panel's size and move it to the mirrored spot on the left?\n\nThis reloads your UI. You can still move and resize it afterwards as usual.",
        "Mirror & Reload",
        function()
            local cfg = ns.ChatSettings()
            if not cfg then return end
            cfg.chatPosition = pos
            cfg.chatSize = size
        end)
end

-------------------------------------------------------------------------------
--  Auto scroll-down for the main chat windows: a window scrolled back and
--  left alone jumps back to the newest line after db.mainAutoScroll seconds.
--
--  Read-only polling plus the window's own ScrollToBottom method, the same
--  call EllesmereUI Chat's wheel handler makes; its post-hooks carry the
--  scroll into its own view. No hooks or writes into Blizzard chat here.
--  The clock restarts whenever the window's scroll position changes (wheel,
--  scrollbar, page keys) and while the mouse is over the chat.
-------------------------------------------------------------------------------
local lastOffset, lastCount, lastChange = {}, {}, {}

local function MouseOverChat(cf)
    if cf:IsMouseOver() then return true end
    local bg = ns.GetEUIPanel(cf)
    return bg and bg:IsVisible() and bg:IsMouseOver() or false
end

local function AutoScrollTick()
    local delay = ns.db.mainAutoScroll or 0
    if delay <= 0 then return end
    local now = GetTime()
    for i = 1, (NUM_CHAT_WINDOWS or 10) do
        local cf = _G["ChatFrame" .. i]
        if cf and cf:IsVisible() and cf.GetScrollOffset and cf.ScrollToBottom then
            local off = cf:GetScrollOffset()
            local count = cf.GetNumMessages and cf:GetNumMessages() or 0
            if type(off) == "number" and type(count) == "number" and not ns.IsSecret(off, count) then
                -- While scrolled back, new lines push the offset up by their
                -- count to hold the view still: that is not the player scrolling.
                local pushed = lastOffset[i] and lastOffset[i] > 0 and lastCount[i]
                    and off - lastOffset[i] == count - lastCount[i]
                lastCount[i] = count
                if off ~= lastOffset[i] then
                    lastOffset[i] = off
                    if not pushed or not lastChange[i] then lastChange[i] = now end
                end
                if off > 0 then
                    if MouseOverChat(cf) then
                        lastChange[i] = now
                    elseif now - lastChange[i] >= delay and not InCombatLockdown() then
                        cf:ScrollToBottom()
                    end
                end
            end
        end
    end
end

function MainChat.InitAutoScroll()
    C_Timer.NewTicker(1, AutoScrollTick)
end
