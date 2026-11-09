-------------------------------------------------------------------------------
--  EllesmereUIDualChat - Main chat clean-up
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
