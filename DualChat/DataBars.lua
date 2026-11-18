-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Dual Chat: Data bars (ElvUI's LeftChatDataPanel /
--  RightChatDataPanel).
--
--  Left bar hangs under EllesmereUIChat's main chat panel (our frame anchored
--  to THEIR frame - never to a Blizzard chat frame). Right bar hangs under
--  our right panel.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.DC then return end

local DB = {}
ns.DataBars = DB

local max, floor = math.max, math.floor
local bars = {}          -- side -> bar frame
local leftAnchorTries = 0

local function BDB() return ns.db.bars end

-------------------------------------------------------------------------------
--  Datatexts
-------------------------------------------------------------------------------
local function Safe(fn, ...)
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

local function Num(v) return type(v) == "number" and not ns.IsSecret(v) and v or nil end

local function Hex(r, g, b) return ("|cff%02x%02x%02x"):format(r * 255, g * 255, b * 255) end
local function Accent() return Hex(ns.AccentColor()) end

local function FormatMoney(copper)
    copper = Num(copper) or 0
    local g = floor(copper / 10000)
    local s = floor((copper % 10000) / 100)
    local c = copper % 100
    if g > 0 then
        return ("%s|cffffd700g|r %d|cffc7c7cfs|r"):format(BreakUpLargeNumbers and BreakUpLargeNumbers(g) or g, s)
    elseif s > 0 then
        return ("%d|cffc7c7cfs|r %d|cffeda55fc|r"):format(s, c)
    end
    return ("%d|cffeda55fc|r"):format(c)
end

local sessionMoneyStart

local function SafeToggle(fn, ...)
    if InCombatLockdown() then return end
    if type(fn) == "function" then pcall(fn, ...) end
end

local DT = {}
local DT_ORDER = { "none", "time", "system", "gold", "durability", "bags", "friends", "guild", "coords", "zone" }
DB.DT_ORDER = DT_ORDER

DT.none = { label = "None", text = function() return "" end }

DT.time = {
    label = "Time",
    tick = 1,
    text = function()
        local b = BDB()
        if b.serverTime and GetGameTime then
            local h, m = GetGameTime()
            if not b.time24 then
                local suffix = h >= 12 and " PM" or " AM"
                h = h % 12; if h == 0 then h = 12 end
                return ("%d:%02d%s"):format(h, m, suffix)
            end
            return ("%02d:%02d"):format(h, m)
        end
        return date(b.time24 and "%H:%M" or "%I:%M %p")
    end,
    tooltip = function(tt)
        tt:AddLine(date("%A, %d %B %Y"), 1, 1, 1)
        if GetGameTime then
            local h, m = GetGameTime()
            tt:AddDoubleLine("Server time", ("%02d:%02d"):format(h, m), 0.7, 0.7, 0.7, 1, 1, 1)
        end
        tt:AddDoubleLine("Local time", date("%H:%M"), 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddLine("Click: stopwatch / clock", 0.5, 0.5, 0.5)
    end,
    click = function()
        SafeToggle(_G.ToggleTimeManager or _G.Stopwatch_Toggle)
    end,
}

DT.system = {
    label = "System (FPS / ms)",
    tick = 1,
    text = function()
        local fps = Num(GetFramerate()) or 0
        local _, _, home, world = GetNetStats()
        local ms = Num(world) or Num(home) or 0
        return ("%s%d|r fps  %s%d|r ms"):format(Accent(), floor(fps + 0.5), Accent(), ms)
    end,
    tooltip = function(tt)
        local down, up, home, world = GetNetStats()
        tt:AddDoubleLine("Home latency", ("%d ms"):format(Num(home) or 0), 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddDoubleLine("World latency", ("%d ms"):format(Num(world) or 0), 0.7, 0.7, 0.7, 1, 1, 1)
        tt:AddDoubleLine("Bandwidth in / out", ("%.2f / %.2f KB/s"):format(Num(down) or 0, Num(up) or 0), 0.7, 0.7, 0.7, 1, 1, 1)
        if collectgarbage then
            tt:AddDoubleLine("Lua memory", ("%.1f MB"):format(collectgarbage("count") / 1024), 0.7, 0.7, 0.7, 1, 1, 1)
        end
    end,
}

DT.gold = {
    label = "Gold",
    events = { "PLAYER_MONEY", "PLAYER_ENTERING_WORLD" },
    text = function()
        local m = Num(GetMoney())
        if m and not sessionMoneyStart then sessionMoneyStart = m end
        return FormatMoney(m)
    end,
    tooltip = function(tt)
        local m = Num(GetMoney()) or 0
        tt:AddDoubleLine("Current", FormatMoney(m), 0.7, 0.7, 0.7, 1, 1, 1)
        if sessionMoneyStart then
            local diff = m - sessionMoneyStart
            tt:AddDoubleLine(diff >= 0 and "Session profit" or "Session loss", FormatMoney(math.abs(diff)),
                0.7, 0.7, 0.7, diff >= 0 and 0.3 or 1, diff >= 0 and 1 or 0.3, 0.3)
        end
        tt:AddLine("Click: bags", 0.5, 0.5, 0.5)
    end,
    click = function() SafeToggle(_G.ToggleAllBags) end,
}

local function LowestDurability()
    local lowest
    for slot = 1, 18 do
        local cur, mx = GetInventoryItemDurability(slot)
        cur, mx = Num(cur), Num(mx)
        if cur and mx and mx > 0 then
            local pct = cur / mx * 100
            if not lowest or pct < lowest then lowest = pct end
        end
    end
    return lowest
end

DT.durability = {
    label = "Durability",
    events = { "UPDATE_INVENTORY_DURABILITY", "PLAYER_EQUIPMENT_CHANGED", "PLAYER_ENTERING_WORLD" },
    text = function()
        local p = LowestDurability()
        if not p then return "Dur: --" end
        local col = p < 25 and "|cffff4040" or p < 50 and "|cffffd040" or Accent()
        return ("Dur: %s%d%%|r"):format(col, floor(p + 0.5))
    end,
    tooltip = function(tt)
        tt:AddLine("Lowest durability across equipped items", 1, 1, 1)
        tt:AddLine("Click: character", 0.5, 0.5, 0.5)
    end,
    click = function()
        if _G.ToggleCharacter then SafeToggle(_G.ToggleCharacter, "PaperDollFrame") end
    end,
}

DT.bags = {
    label = "Bag space",
    events = { "BAG_UPDATE_DELAYED", "PLAYER_ENTERING_WORLD" },
    text = function()
        local C = C_Container
        if not C then return "Bags: --" end
        local free, total = 0, 0
        for bag = 0, (NUM_BAG_SLOTS or 4) do
            local n = Num(Safe(C.GetContainerNumSlots, bag)) or 0
            local f, bagType = Safe(C.GetContainerNumFreeSlots, bag)
            f, bagType = Num(f), Num(bagType)
            if n > 0 and (not bagType or bagType == 0) then
                total = total + n
                free = free + (f or 0)
            end
        end
        return ("Bags: %s%d|r/%d"):format(Accent(), free, total)
    end,
    tooltip = function(tt)
        tt:AddLine("Free / total general bag slots", 1, 1, 1)
        tt:AddLine("Click: bags", 0.5, 0.5, 0.5)
    end,
    click = function() SafeToggle(_G.ToggleAllBags) end,
}

DT.friends = {
    label = "Friends",
    events = { "FRIENDLIST_UPDATE", "BN_FRIEND_ACCOUNT_ONLINE", "BN_FRIEND_ACCOUNT_OFFLINE",
               "BN_FRIEND_INFO_CHANGED", "PLAYER_ENTERING_WORLD" },
    text = function()
        local online = 0
        if C_FriendList and C_FriendList.GetNumOnlineFriends then
            online = online + (Num(Safe(C_FriendList.GetNumOnlineFriends)) or 0)
        end
        if BNGetNumFriends then
            local _, bnOnline = Safe(BNGetNumFriends)
            online = online + (Num(bnOnline) or 0)
        end
        return ("Friends: %s%d|r"):format(Accent(), online)
    end,
    tooltip = function(tt)
        tt:AddLine("Online friends (character + Battle.net)", 1, 1, 1)
        tt:AddLine("Click: friends list", 0.5, 0.5, 0.5)
    end,
    click = function() SafeToggle(_G.ToggleFriendsFrame, 1) end,
}

DT.guild = {
    label = "Guild",
    events = { "GUILD_ROSTER_UPDATE", "PLAYER_GUILD_UPDATE", "PLAYER_ENTERING_WORLD" },
    text = function()
        if not IsInGuild() then return "No guild" end
        local _, online = Safe(GetNumGuildMembers)
        return ("Guild: %s%d|r"):format(Accent(), Num(online) or 0)
    end,
    tooltip = function(tt)
        local name = IsInGuild() and GetGuildInfo and GetGuildInfo("player")
        tt:AddLine(name or "Not in a guild", 1, 1, 1)
        tt:AddLine("Click: guild", 0.5, 0.5, 0.5)
    end,
    click = function()
        if _G.ToggleGuildFrame then SafeToggle(_G.ToggleGuildFrame)
        else SafeToggle(_G.ToggleFriendsFrame, 3) end
    end,
}

DT.coords = {
    label = "Coordinates",
    tick = 0.5,
    text = function()
        local map = C_Map and Safe(C_Map.GetBestMapForUnit, "player")
        local pos = map and Safe(C_Map.GetPlayerMapPosition, map, "player")
        if not pos then return "--, --" end
        local x, y = Safe(pos.GetXY, pos)
        x, y = Num(x), Num(y)
        if not (x and y) or (x == 0 and y == 0) then return "--, --" end
        return ("%.1f, %.1f"):format(x * 100, y * 100)
    end,
    click = function() SafeToggle(_G.ToggleWorldMap) end,
}

DT.zone = {
    label = "Zone",
    events = { "ZONE_CHANGED", "ZONE_CHANGED_INDOORS", "ZONE_CHANGED_NEW_AREA", "PLAYER_ENTERING_WORLD" },
    text = function()
        local z = GetMinimapZoneText and GetMinimapZoneText() or GetZoneText()
        return z or ""
    end,
    click = function() SafeToggle(_G.ToggleWorldMap) end,
}

function DB.DatatextChoices()
    local values = {}
    for _, k in ipairs(DT_ORDER) do values[k] = DT[k].label end
    return values, DT_ORDER
end

-------------------------------------------------------------------------------
--  Slots
-------------------------------------------------------------------------------
local slotsByEvent = {}  -- event -> { slot, ... }
local tickSlots = {}     -- slot -> true
local evFrame = CreateFrame("Frame")
local tickFrame = CreateFrame("Frame")

local function UpdateSlot(slot)
    local dt = DT[slot.key] or DT.none
    local ok, txt = pcall(dt.text)
    slot.text:SetText(ok and txt or "")
end

evFrame:SetScript("OnEvent", function(_, event)
    local list = slotsByEvent[event]
    if not list then return end
    for _, slot in ipairs(list) do
        if slot:IsVisible() then UpdateSlot(slot) end
    end
end)

local tickAccum = {}
tickFrame:SetScript("OnUpdate", function(_, elapsed)
    for slot in pairs(tickSlots) do
        local dt = DT[slot.key]
        local t = (tickAccum[slot] or 0) + elapsed
        if dt and t >= (dt.tick or 1) then
            t = 0
            if slot:IsVisible() then UpdateSlot(slot) end
        end
        tickAccum[slot] = t
    end
end)

local function RebuildSubscriptions()
    for _, list in pairs(slotsByEvent) do wipe(list) end
    wipe(tickSlots)
    evFrame:UnregisterAllEvents()
    for _, bar in pairs(bars) do
        if bar:IsShown() then
            for _, slot in ipairs(bar.slots) do
                local dt = DT[slot.key]
                if dt and dt.events then
                    for _, e in ipairs(dt.events) do
                        slotsByEvent[e] = slotsByEvent[e] or {}
                        table.insert(slotsByEvent[e], slot)
                        pcall(evFrame.RegisterEvent, evFrame, e)
                    end
                end
                if dt and dt.tick then tickSlots[slot] = true end
            end
        end
    end
    tickFrame:SetShown(next(tickSlots) ~= nil)
end

local function Slot_OnEnter(self)
    local dt = DT[self.key]
    if not (dt and dt.tooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_TOP", 0, 4)
    GameTooltip:ClearLines()
    GameTooltip:AddLine(dt.label, ns.AccentColor())
    pcall(dt.tooltip, GameTooltip)
    GameTooltip:Show()
end

local function Slot_OnLeave() GameTooltip:Hide() end

local function Slot_OnClick(self)
    local dt = DT[self.key]
    if dt and dt.click then dt.click() end
end

local function CreateBar(side)
    local bar = CreateFrame("Frame", "EllesmereUIDualChat" .. side .. "DataBar", UIParent)
    bar:SetFrameStrata("LOW")
    bar:SetFrameLevel(2)
    bar.skin = ns.Skin.New(bar)  -- same look as the chat panels (Skin.lua)
    bar.slots = {}
    for i = 1, 3 do
        local s = CreateFrame("Button", nil, bar)
        s:RegisterForClicks("LeftButtonUp")
        s.text = s:CreateFontString(nil, "OVERLAY")
        ns.SetFont(s.text, 11)
        s.text:SetAllPoints()
        s.text:SetJustifyH("CENTER")
        s.text:SetWordWrap(false)
        s:SetScript("OnEnter", Slot_OnEnter)
        s:SetScript("OnLeave", Slot_OnLeave)
        s:SetScript("OnClick", Slot_OnClick)
        bar.slots[i] = s
    end
    bar.side = side
    return bar
end


-------------------------------------------------------------------------------
--  Layout
-------------------------------------------------------------------------------
local function StyleBar(bar)
    ns.Skin.Paint(bar.skin, BDB().backdrop)
    local c = ns.ChatSettings()
    local size = (c and c.tabFontSize) or 11
    for _, s in ipairs(bar.slots) do ns.SetFont(s.text, size) end
end

local function LayoutSlots(bar)
    local pad = ns.Skin.Padding()
    local w = bar:GetWidth() - 2 * pad
    if w <= 0 then return end
    local n = #bar.slots
    local sw = w / n
    for i, s in ipairs(bar.slots) do
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", bar, "TOPLEFT", pad + (i - 1) * sw, 0)
        s:SetSize(sw, bar:GetHeight())
    end
end

function DB:GetBars() return bars end

-- Fade.lua: a fully faded bar must not catch clicks.
function DB:SetMouseEnabled(side, on)
    local bar = bars[side]
    if not bar then return end
    for _, s in ipairs(bar.slots) do s:EnableMouse(on) end
end

local function AnchorLeft(bar)
    local b = BDB()
    local euiPanel = ns.GetEUIPanel(_G.ChatFrame1)
    bar:ClearAllPoints()
    if euiPanel then
        bar:SetPoint("TOPLEFT", euiPanel, "BOTTOMLEFT", 0, -b.gap)
        bar:SetPoint("TOPRIGHT", euiPanel, "BOTTOMRIGHT", 0, -b.gap)
        bar.anchored = true
    else
        bar:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 4, 4)
        bar:SetWidth(ns.db.right.width)
        bar.anchored = false
    end
    bar:SetHeight(b.height)
end

local function AnchorRight(bar)
    local b = BDB()
    local panel = ns.RightPanel:GetFrame()
    bar:ClearAllPoints()
    bar:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 0, -b.gap)
    bar:SetPoint("TOPRIGHT", panel, "BOTTOMRIGHT", 0, -b.gap)
    bar:SetHeight(b.height)
end

function DB:ApplyLayout()
    if not bars.Left then return end
    local b = BDB()
    local on = ns.db.enabled
    for side, bar in pairs(bars) do
        local cfg = side == "Left" and b.left or b.right
        bar:SetShown(on and cfg.enabled)
        for i, s in ipairs(bar.slots) do s.key = cfg.slots[i] or "none" end
        StyleBar(bar)
    end
    AnchorLeft(bars.Left)
    AnchorRight(bars.Right)
    -- Sizes resolve after anchoring; lay out slots on the next frame.
    C_Timer.After(0, function()
        LayoutSlots(bars.Left)
        LayoutSlots(bars.Right)
        for _, bar in pairs(bars) do
            for _, s in ipairs(bar.slots) do UpdateSlot(s) end
        end
    end)
    RebuildSubscriptions()
end

-- EllesmereUIChat builds its panel during its login passes; retry the left
-- anchor until that panel exists.
local function RetryLeftAnchor()
    if not bars.Left or bars.Left.anchored then return end
    leftAnchorTries = leftAnchorTries + 1
    if ns.GetEUIPanel(_G.ChatFrame1) then
        DB:ApplyLayout()
    elseif leftAnchorTries < 15 then
        C_Timer.After(1, RetryLeftAnchor)
    end
end

function DB:Init()
    bars.Left = CreateBar("Left")
    bars.Right = CreateBar("Right")
    bars.Left:SetScript("OnSizeChanged", LayoutSlots)
    bars.Right:SetScript("OnSizeChanged", LayoutSlots)
    local login = CreateFrame("Frame")
    login:RegisterEvent("PLAYER_ENTERING_WORLD")
    login:SetScript("OnEvent", function()
        C_Timer.After(1.5, function()
            DB:ApplyLayout()
            RetryLeftAnchor()
            if IsInGuild() and C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster) end
        end)
    end)
end
