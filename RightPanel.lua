-------------------------------------------------------------------------------
--  EllesmereUIDualChat - Right panel (read-only message panel)
--
--  ElvUI's right chat, rebuilt as our OWN frames: a panel with a single
--  "Loot / Trade" tab and one combined message view (LineView.lua), fed
--  directly from chat events (loot, money, xp, reputation, Trade, ...).
--
--  It is not a Blizzard chat window, so there is no edit box, it can never
--  become the active chat, and nothing here touches Blizzard chat frames.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.DC then return end
local EUI = ns.EUI

local RP = {}
ns.RightPanel = RP

local max, floor = math.max, math.floor

-------------------------------------------------------------------------------
--  Message categories
--    events     : chat events that carry this category
--    group      : Blizzard message group (for moving it out of the main chat)
--    color      : ChatTypeInfo key for the line color
--    channel    : matcher for CHAT_MSG_CHANNEL (zone channel id / base name)
-------------------------------------------------------------------------------
local CATS = {
    { key = "loot",       label = "Loot",            events = { "CHAT_MSG_LOOT" },                  group = "LOOT",                  color = "LOOT" },
    { key = "money",      label = "Money",           events = { "CHAT_MSG_MONEY" },                 group = "MONEY",                 color = "MONEY" },
    { key = "currency",   label = "Currency",        events = { "CHAT_MSG_CURRENCY" },              group = "CURRENCY",              color = "CURRENCY" },
    { key = "xp",         label = "Experience",      events = { "CHAT_MSG_COMBAT_XP_GAIN" },        group = "COMBAT_XP_GAIN",        color = "COMBAT_XP_GAIN" },
    { key = "honor",      label = "Honor",           events = { "CHAT_MSG_COMBAT_HONOR_GAIN" },     group = "COMBAT_HONOR_GAIN",     color = "COMBAT_HONOR_GAIN" },
    { key = "rep",        label = "Reputation",      events = { "CHAT_MSG_COMBAT_FACTION_CHANGE" }, group = "COMBAT_FACTION_CHANGE", color = "COMBAT_FACTION_CHANGE" },
    { key = "skill",      label = "Skill-ups",       events = { "CHAT_MSG_SKILL" },                 group = "SKILL",                 color = "SKILL" },
    { key = "tradeskill", label = "Crafting",        events = { "CHAT_MSG_TRADESKILLS" },           group = "TRADESKILLS",           color = "TRADESKILLS" },
    { key = "trade",      label = "Trade channel",   channel = { id = 2,  name = "trade" } },
}
ns.CATS = CATS
local CAT_BY_KEY, CAT_BY_EVENT = {}, {}
for _, c in ipairs(CATS) do
    CAT_BY_KEY[c.key] = c
    for _, e in ipairs(c.events or {}) do CAT_BY_EVENT[e] = c end
end

local panel, content, strip, tab, view = nil, nil, nil, nil, nil

local function DB() return ns.db.right end
local function CDB() return ns.cdb end

-- Whether a category is shown in the panel ("hidden" = not shown).
local function Targets(cat)
    local r = DB().route[cat.key]
    return r ~= nil and r ~= "hidden"
end

-------------------------------------------------------------------------------
--  Formatting
-------------------------------------------------------------------------------
local function TypeColor(key)
    local info = ChatTypeInfo and ChatTypeInfo[key]
    if info and info.r then return info.r, info.g, info.b end
    return 1, 1, 1
end

local function Timestamp()
    if not DB().timestamps then return "" end
    local fmt = GetCVar and GetCVar("showTimestamps")
    if not fmt or fmt == "none" or fmt == "" then fmt = "%H:%M " end
    local ok, s = pcall(BetterDate or date, fmt, time())
    return ok and s and ("|cff8a8a8a" .. s .. "|r") or ""
end

local function ClassColorHex(guid)
    if not guid or ns.IsSecret(guid) or guid == "" then return nil end
    local ok, _, class = pcall(GetPlayerInfoByGUID, guid)
    if not ok or not class then return nil end
    local c = (C_ClassColor and C_ClassColor.GetClassColor and C_ClassColor.GetClassColor(class))
        or (RAID_CLASS_COLORS and RAID_CLASS_COLORS[class])
    if not c then return nil end
    if c.GenerateHexColor then return c:GenerateHexColor() end
    return ("ff%02x%02x%02x"):format(c.r * 255, c.g * 255, c.b * 255)
end

local function ChannelPrefix(index, baseName)
    local cfg = ns.ChatSettings()
    if cfg and cfg.abbreviateChannels ~= false then
        return ("[%d] "):format(index)
    end
    return ("[%d. %s] "):format(index, baseName or "")
end

-------------------------------------------------------------------------------
--  Delivery
-------------------------------------------------------------------------------
local function History() return CDB().history[1] end

local function HistoryAdd(text, r, g, b)
    local n = DB().historyLines or 0
    if n <= 0 or ns.IsSecret(text) or type(text) ~= "string" then return end
    local h = History()
    h[#h + 1] = { text, r, g, b }
    while #h > n do table.remove(h, 1) end
end

local function Deliver(_, text, r, g, b)
    if not view then return end
    if not pcall(view.AddMessage, view, text, r, g, b) then return end
    HistoryAdd(text, r, g, b)
end

-- Other addons' chat filters (spam filters etc.) run on our lines too.
local filterProxy  -- set to the view's frame once built
local function Pack(...) return { n = select("#", ...), ... } end

local function RunFilters(event, ...)
    local get = _G.ChatFrame_GetMessageEventFilters
        or (ChatFrameUtil and ChatFrameUtil.GetMessageEventFilters)
    local okList, list = pcall(function() return get and get(event) end)
    if not okList then list = nil end
    if not list or #list == 0 then return false, Pack(...) end
    local args = Pack(...)
    for _, filter in ipairs(list) do
        local res = Pack(pcall(filter, filterProxy, event, unpack(args, 1, args.n)))
        if res[1] then
            if res[2] then return true end
            if res.n > 2 and res[3] ~= nil then  -- Blizzard: new args only when given
                args = Pack(unpack(res, 3, res.n))
            end
        end
    end
    return false, args
end

local function MatchChannel(zoneID, baseName)
    for _, c in ipairs(CATS) do
        local m = c.channel
        if m then
            if zoneID and not ns.IsSecret(zoneID) and zoneID == m.id then return c end
            if type(baseName) == "string" and not ns.IsSecret(baseName)
                and baseName:lower():gsub("%s", ""):find(m.name, 1, true) then
                return c
            end
        end
    end
end

local function IsIgnored(name)
    if not name or ns.IsSecret(name) or not (C_FriendList and C_FriendList.IsIgnored) then return false end
    local ok, v = pcall(C_FriendList.IsIgnored, name)
    return ok and v or false
end

local function OnChannel(event, ...)
    local zoneID, baseName = select(7, ...), select(9, ...)
    local cat = MatchChannel(zoneID, baseName)
    if not cat or not Targets(cat) then return end
    local drop, a = RunFilters(event, ...)
    if drop then return end
    local text, author, _, _, _, flags, _, index, base, _, lineID, guid = unpack(a, 1, a.n)
    if IsIgnored(author) then return end

    local r, g, b = TypeColor((index and not ns.IsSecret(index)) and ("CHANNEL" .. index) or "CHANNEL")
    local ok, line = pcall(function()
        local display = author
        if Ambiguate and not ns.IsSecret(author) then display = Ambiguate(author, "none") end
        local hex = ClassColorHex(guid)
        if hex then display = "|c" .. hex .. display .. "|r" end
        local flag = ""
        if flags == "GM" or flags == "DEV" then flag = "<GM> "
        elseif flags == "AFK" then flag = "<AFK> "
        elseif flags == "DND" then flag = "<DND> " end
        local link = ("|Hplayer:%s:%s:CHANNEL:%s|h[%s]|h"):format(author, tostring(lineID or 0), tostring(index or 0), display)
        return Timestamp() .. ChannelPrefix(index or 0, base) .. flag .. link .. ": " .. text
    end)
    if not ok then
        -- Restricted (secret) content we can't format: show the text alone.
        ok, line = pcall(function() return Timestamp() .. text end)
        if not ok then line = text end
    end
    Deliver(cat, line, r, g, b)
end

local function OnSystemish(event, ...)
    local cat = CAT_BY_EVENT[event]
    if not cat or not Targets(cat) then return end
    local drop, a = RunFilters(event, ...)
    if drop then return end
    local text = a[1]
    if not text then return end
    local r, g, b = TypeColor(cat.color)
    local ok, line = pcall(function() return Timestamp() .. text end)
    Deliver(cat, ok and line or text, r, g, b)
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, ...)
    if event == "CHAT_MSG_CHANNEL" then
        OnChannel(event, ...)
    else
        OnSystemish(event, ...)
    end
end)

local function RegisterMessageEvents()
    ev:UnregisterAllEvents()
    if not ns.db.enabled then return end
    local needChannel = false
    for _, c in ipairs(CATS) do
        if Targets(c) then
            if c.channel then needChannel = true end
            for _, e in ipairs(c.events or {}) do pcall(ev.RegisterEvent, ev, e) end
        end
    end
    if needChannel then ev:RegisterEvent("CHAT_MSG_CHANNEL") end
end

-------------------------------------------------------------------------------
--  Item / spell links
--  Hover: tooltip. Click: pin it in the item-reference tooltip (click again
--  to close). Ctrl-click: dressing room. Nothing here opens Blizzard chat
--  menus, whispers, or writes into the chat edit box (taint rules), so
--  player names and shift-click-to-link are left alone.
-------------------------------------------------------------------------------
local TOOLTIP_LINKS = { item = true, spell = true, achievement = true, quest = true,
    currency = true, enchant = true, talent = true, keystone = true, battlepet = true }

local function LinkType(link)
    return type(link) == "string" and link:match("^(%a+):") or nil
end

local function OnLinkEnter(self, link)
    if not TOOLTIP_LINKS[LinkType(link)] then return end
    GameTooltip:SetOwner(self, "ANCHOR_CURSOR")
    if pcall(GameTooltip.SetHyperlink, GameTooltip, link) then
        GameTooltip:Show()
    else
        GameTooltip:Hide()
    end
end

local function OnLinkLeave() GameTooltip:Hide() end

local pinnedLink
local function OnLinkClick(self, link, text, button)
    local kind = LinkType(link)
    if not TOOLTIP_LINKS[kind] then return end
    if IsControlKeyDown() and kind == "item" and DressUpItemLink then
        pcall(DressUpItemLink, link)
        return
    end
    local t = ItemRefTooltip
    if not t then return end
    if t:IsShown() and pinnedLink == link then
        t:Hide()
        pinnedLink = nil
        return
    end
    -- Show it directly (no ShowUIPanel / SetItemRef from addon code).
    local ok = pcall(function()
        if not t:IsShown() then t:SetOwner(UIParent, "ANCHOR_PRESERVE") end
        t:SetHyperlink(link)
        t:Show()
    end)
    pinnedLink = ok and link or nil
end


-------------------------------------------------------------------------------
--  Frames
-------------------------------------------------------------------------------
local function NewView()
    local v = ns.NewLineView(content)
    v:SetPoint("TOPLEFT", content, "TOPLEFT", 6, -3)
    v:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -6, 4)
    v:SetScript("OnHyperlinkEnter", OnLinkEnter)
    v:SetScript("OnHyperlinkLeave", OnLinkLeave)
    v:SetScript("OnHyperlinkClick", OnLinkClick)
    return v
end

-- The single tab, as ElvUI's right chat shows it: a label only.
local function NewTab()
    local t = CreateFrame("Frame", nil, strip)
    t.text = t:CreateFontString(nil, "OVERLAY")
    ns.SetFont(t.text, 11)
    t.text:SetPoint("CENTER", 0, 1)
    t.line = t:CreateTexture(nil, "OVERLAY")
    t.line:SetPoint("BOTTOMLEFT", 4, 0)
    t.line:SetPoint("BOTTOMRIGHT", -4, 0)
    t.line:SetHeight(2)
    return t
end

function RP:UpdateTabs()
    if not tab then return end
    local name = DB().tabName
    if not name or name == "" then name = "Loot / Trade" end
    ns.SetFont(tab.text, 11)
    tab.text:SetText(name)
    tab.text:SetTextColor(1, 1, 1, 1)
    tab:ClearAllPoints()
    tab:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", 4, 0)
    tab:SetSize(max(40, tab.text:GetStringWidth() + 20), strip:GetHeight())
    local ar, ag, ab = ns.AccentColor()
    tab.line:SetColorTexture(ar, ag, ab, 1)
end

local function ReplayHistory()
    for _, l in ipairs(History()) do
        if type(l[1]) == "string" then pcall(view.AddMessage, view, l[1], l[2], l[3], l[4]) end
    end
end

-------------------------------------------------------------------------------
--  Panel layout
-------------------------------------------------------------------------------
local function BarReserve()
    local bars = ns.db.bars
    if bars.right.enabled then return bars.height + bars.gap end
    return 0
end

local function ApplyPanelPoint()
    local p = DB().position
    panel:ClearAllPoints()
    if p and p.point then
        panel:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        panel:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -4, 4 + BarReserve())
    end
end

local function ApplyPanelSize()
    panel:SetSize(max(120, DB().width), max(60, DB().height))
    strip:SetHeight(max(16, DB().tabStrip))
end

function RP:GetFrame() return panel end
function RP:HasPinned() return true end
function RP:IsCollapsed() return CDB().collapsed == true end

function RP:ApplyLayout()
    if not panel then return end
    panel:SetShown(ns.db.enabled)
    ApplyPanelSize()
    ApplyPanelPoint()
    local r, g, b, a = ns.ChatBgColor()
    panel.bg:SetColorTexture(r, g, b, a)
    strip.bg:SetColorTexture(r, g, b, DB().stripAlpha or a)
    view:ApplyStyle(DB().fontSize, DB().maxLines)
    -- Saved history follows a lowered "Saved Lines" setting right away.
    local keep = max(0, DB().historyLines or 0)
    local h = History()
    while #h > keep do table.remove(h, 1) end
    local collapsed = self:IsCollapsed() and not ns.IsUnlockActive()
    content:SetShown(not collapsed)
    strip:SetShown(not collapsed)
    panel.bg:SetShown(not collapsed)
    panel.border:SetShown(not collapsed)
    self:UpdateTabs()
    RegisterMessageEvents()
end

function RP:ToggleCollapsed()
    CDB().collapsed = not CDB().collapsed
    self:ApplyLayout()
end

function RP:ClearTab()
    if view then view:Clear() end
    wipe(History())
    ns.Print("Cleared the right panel.")
end

function RP:Create()
    panel = CreateFrame("Frame", "EllesmereUIDualChatRightPanel", UIParent)
    panel:SetFrameStrata("LOW")
    panel:SetFrameLevel(1)
    panel:SetClampedToScreen(true)
    panel.bg = panel:CreateTexture(nil, "BACKGROUND")
    panel.bg:SetAllPoints()
    panel.border = CreateFrame("Frame", nil, panel)
    panel.border:SetAllPoints()
    ns.AddBorder(panel.border, 1, 1, 1, 0.12)

    strip = CreateFrame("Frame", nil, panel)
    strip:SetPoint("TOPLEFT")
    strip:SetPoint("TOPRIGHT")
    strip.bg = strip:CreateTexture(nil, "BACKGROUND")
    strip.bg:SetAllPoints()

    content = CreateFrame("Frame", nil, panel)
    content:SetPoint("TOPLEFT", strip, "BOTTOMLEFT")
    content:SetPoint("BOTTOMRIGHT")

    tab = NewTab()
    view = NewView()
    view:ApplyStyle(DB().fontSize, DB().maxLines)  -- font must exist before any AddMessage
    filterProxy = view.frame  -- filters get a real frame as `self`
end

-------------------------------------------------------------------------------
--  Unlock mode
-------------------------------------------------------------------------------
local function RegisterUnlock()
    if not (EUI.RegisterUnlockElements and EUI.MakeUnlockElement) then return end
    EUI:RegisterUnlockElements({
        EUI.MakeUnlockElement({
            key = "EUIDualChat_Right",
            label = "Right Chat",
            group = "Dual Chat",
            order = 610,
            getFrame = function() return panel end,
            getSize = function() return panel:GetWidth(), panel:GetHeight() end,
            isHidden = function() return not ns.db.enabled end,
            setWidth = function(_, w)
                DB().width = max(120, floor(w + 0.5))
                ApplyPanelSize()
            end,
            setHeight = function(_, h)
                DB().height = max(60, floor(h + 0.5))
                ApplyPanelSize()
            end,
            savePos = function(_, point, relPoint, x, y)
                if not point then return end
                DB().position = { point = point, relPoint = relPoint or point, x = x, y = y }
                if not ns.IsUnlockActive() then ApplyPanelPoint() end
            end,
            loadPos = function()
                local p = DB().position
                if not p then return nil end
                return { point = p.point, relPoint = p.relPoint or p.point, x = p.x or 0, y = p.y or 0 }
            end,
            clearPos = function()
                DB().position = nil
                ApplyPanelPoint()
            end,
            applyPos = function() ApplyPanelPoint() end,
        }),
    }, ADDON_NAME)

    if EUI.RegisterUnlockModeListener then
        -- A collapsed panel shows while unlocked so its mover has something to outline.
        EUI:RegisterUnlockModeListener(ADDON_NAME, function() RP:ApplyLayout() end)
    end
end

function RP:Init()
    self:Create()
    ReplayHistory()
    view:ScrollToBottom()
    RegisterUnlock()
end
