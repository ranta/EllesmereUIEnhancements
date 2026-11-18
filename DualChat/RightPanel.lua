-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Dual Chat: Right panel (read-only message panel)
--
--  ElvUI's right chat, rebuilt as our OWN frames: a panel with a single
--  "Loot / Trade" title strip and one combined message view (LineView.lua), fed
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
    -- System messages: only the lines matching `match` (Blizzard's own global
    -- strings, English fallback). No group: SYSTEM can't leave the main chat.
    { key = "appearance", label = "Appearance collection", events = { "CHAT_MSG_SYSTEM" }, color = "SYSTEM",
      match = {
          { "ERR_LEARN_TRANSMOG_S",   "%s has been added to your appearance collection." },
          { "ERR_REVOKE_TRANSMOG_S",  "%s has been removed from your appearance collection." },
      } },
    { key = "trade",      label = "Trade channel",   channel = { id = 2,  name = "trade" } },
}
ns.CATS = CATS

-- Global-string format ("%s has been added ...") -> anchored Lua pattern.
local function FormatToPattern(fmt)
    -- Placeholders (%s, %d, positional %1$s) become markers first, then the
    -- rest is escaped, then the markers become captures-free wildcards.
    local p = fmt:gsub("%%%d?%$?s", "\1"):gsub("%%%d?%$?d", "\2")
    p = p:gsub("([%%%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("\1", ".+"):gsub("\2", "%%d+")
    return "^" .. p .. "$"
end

local CAT_BY_EVENT = {}
for _, c in ipairs(CATS) do
    for _, e in ipairs(c.events or {}) do CAT_BY_EVENT[e] = c end
    if c.match then
        local pats = {}
        for _, m in ipairs(c.match) do
            local fmt = _G[m[1]]
            if type(fmt) ~= "string" then fmt = m[2] end
            pats[#pats + 1] = FormatToPattern(fmt)
        end
        c.patterns = pats
    end
end

-- Categories with `match` only take the lines one of their patterns fits.
local function MatchesCat(cat, text)
    if not cat.patterns then return true end
    if type(text) ~= "string" or ns.IsSecret(text) then return false end
    for _, p in ipairs(cat.patterns) do
        if text:find(p) then return true end
    end
    return false
end

local panel, content, strip, title, view = nil, nil, nil, nil, nil

local function DB() return ns.db.right end
local function CDB() return ns.cdb end

-- Whether the panel shows this message category (Messages options page).
local function IsShownCat(cat)
    return DB().shown[cat.key] == true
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
local function SavedLines() return CDB().savedLines end

local function SaveLine(text, r, g, b)
    local n = DB().historyLines or 0
    if n <= 0 or ns.IsSecret(text) or type(text) ~= "string" then return end
    local h = SavedLines()
    h[#h + 1] = { text, r, g, b }
    while #h > n do table.remove(h, 1) end
end

local testing = false  -- /dualchat test lines are shown but never saved
local testCount = 0

local function Deliver(text, r, g, b)
    if not view then return end
    if not pcall(view.AddMessage, view, text, r, g, b) then return end
    if testing then
        testCount = testCount + 1
    else
        SaveLine(text, r, g, b)
    end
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
    if not cat or not IsShownCat(cat) then return end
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
    Deliver(line, r, g, b)
end

local function OnSystemish(event, ...)
    local cat = CAT_BY_EVENT[event]
    if not cat or not IsShownCat(cat) then return end
    if not MatchesCat(cat, (...)) then return end
    local drop, a = RunFilters(event, ...)
    if drop then return end
    local text = a[1]
    if not text then return end
    local r, g, b = TypeColor(cat.color)
    local ok, line = pcall(function() return Timestamp() .. text end)
    Deliver(ok and line or text, r, g, b)
end

local function Dispatch(event, ...)
    if event == "CHAT_MSG_CHANNEL" then
        OnChannel(event, ...)
    else
        OnSystemish(event, ...)
    end
end

local ev = CreateFrame("Frame")
ev:SetScript("OnEvent", function(_, event, ...) Dispatch(event, ...) end)

-------------------------------------------------------------------------------
--  /dualchat test: sample lines through the real event path (formatting,
--  filters, shown categories, links), so the panel can be checked without
--  waiting for loot. Nothing is sent anywhere; it only feeds our own panel.
-------------------------------------------------------------------------------
local function Fmt(pattern, fallback, ...)
    local ok, s = pcall(string.format, pattern or fallback, ...)
    if ok then return s end
    return fallback:format(...)
end

local SAMPLE_ITEMS = {
    { 2589,  "Linen Cloth",  "ffffffff" },
    { 818,   "Tigerseye",    "ff1eff00" },
    { 1210,  "Shadowgem",    "ff1eff00" },
    { 19019, "Thunderfury, Blessed Blade of the Windseeker", "ffff8000" },
}

local function SampleLink(i)
    local it = SAMPLE_ITEMS[i]
    local getInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
    if getInfo then
        local ok, _, link = pcall(getInfo, it[1])
        if ok and type(link) == "string" then return link end
    end
    return ("|c%s|Hitem:%d::::::::1:::::::|h[%s]|h|r"):format(it[3], it[1], it[2])
end

function RP:Test()
    if not view then return end
    local me = UnitName("player") or "You"
    local guid = UnitGUID("player")
    local events = {
        { "CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF, "You receive loot: %s.", SampleLink(2)) },
        { "CHAT_MSG_LOOT", Fmt(LOOT_ITEM_SELF_MULTIPLE, "You receive loot: %sx%d.", SampleLink(1), 5) },
        { "CHAT_MSG_LOOT", Fmt(LOOT_ITEM, "%s receives loot: %s.", "Thrall", SampleLink(3)) },
        { "CHAT_MSG_MONEY", Fmt(YOU_LOOT_MONEY, "You loot %s", "1 Gold, 23 Silver, 45 Copper") },
        { "CHAT_MSG_COMBAT_XP_GAIN", Fmt(COMBATLOG_XPGAIN_FIRSTPERSON, "%s dies, you gain %d experience.", "Defias Thug", 120) },
        { "CHAT_MSG_COMBAT_FACTION_CHANGE", Fmt(FACTION_STANDING_INCREASED, "Your %s reputation has increased by %d.", "Stormwind", 25) },
        { "CHAT_MSG_SKILL", Fmt(SKILL_RANK_UP, "Your skill in %s has increased to %d.", "Mining", 75) },
        { "CHAT_MSG_SYSTEM", Fmt(ERR_LEARN_TRANSMOG_S, "%s has been added to your appearance collection.", SampleLink(4)) },
        { "CHAT_MSG_CHANNEL",
            "WTS " .. SampleLink(4) .. " - also selling " .. SampleLink(1) .. " stacks, PST!",
            me, "", "2. Trade - City", me, "", 2, 2, "Trade - City", 0, 0, guid },
    }
    testing, testCount = true, 0
    for _, e in ipairs(events) do
        pcall(Dispatch, unpack(e))
    end
    testing = false
    view:ScrollToBottom()
    ns.Print("Added %d sample lines (message types switched off in the options are skipped).", testCount)
    if self:IsCollapsed() then
        ns.Print("The right panel is hidden: /dualchat toggle shows it.")
    end
end

local function RegisterMessageEvents()
    ev:UnregisterAllEvents()
    if not ns.db.enabled then return end
    local needChannel = false
    for _, c in ipairs(CATS) do
        if IsShownCat(c) then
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
    -- Profession links ([Enchanting]) open the linking player's recipe list.
    -- Only Blizzard's SetItemRef knows how; it shows a UI panel, so never in
    -- combat (a panel opened from addon code there can be blocked).
    if kind == "trade" then
        -- Shift-click would make SetItemRef write into the chat edit box,
        -- which taints it (the panel never links into chat).
        if IsShiftKeyDown() then return end
        if InCombatLockdown() then
            ns.Print("Profession links can't be opened in combat.")
        elseif SetItemRef then
            pcall(SetItemRef, link, text, button, DEFAULT_CHAT_FRAME)
        end
        return
    end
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
    local pad = ns.Skin.Padding() + 2
    local v = ns.NewLineView(content)
    v:SetPoint("TOPLEFT", content, "TOPLEFT", pad, -3)
    v:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", -pad, pad)
    v:SetScript("OnHyperlinkEnter", OnLinkEnter)
    v:SetScript("OnHyperlinkLeave", OnLinkLeave)
    v:SetScript("OnHyperlinkClick", OnLinkClick)
    return v
end

-- The title at the top left, as ElvUI's right chat shows its one tab.
local function NewTitle()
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

-- Message font size: 0 follows the main chat window's font size.
local function FontSize()
    local size = DB().fontSize or 0
    if size > 0 then return size end
    local ok, _, mainSize = pcall(GetChatWindowInfo, 1)
    if ok and type(mainSize) == "number" and not ns.IsSecret(mainSize) and mainSize > 0 then
        return mainSize
    end
    return 12
end

function RP:UpdateTitle()
    if not title then return end
    local name = DB().title
    if not name or name == "" then name = "Loot / Trade" end
    local stripFill, textColor, lineColor, size = ns.Skin.TitleStyle()
    local r, g, b, a = ns.ChatBgColor()
    if stripFill then
        strip.bg:SetColorTexture(stripFill[1], stripFill[2], stripFill[3], stripFill[4])
    else
        strip.bg:SetColorTexture(r, g, b, 0)
    end
    ns.SetFont(title.text, size)
    title.text:SetText(name)
    title.text:SetTextColor(textColor[1], textColor[2], textColor[3], textColor[4])
    title:ClearAllPoints()
    title:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", ns.Skin.Padding(), 0)
    title:SetSize(max(40, title.text:GetStringWidth() + 20), strip:GetHeight())
    title.line:SetShown(lineColor ~= nil)
    if lineColor then title.line:SetColorTexture(lineColor[1], lineColor[2], lineColor[3], lineColor[4]) end
end

local function ReplaySavedLines()
    for _, l in ipairs(SavedLines()) do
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
    -- The screen clamp also covers the right data bar hanging under the
    -- panel (a negative bottom inset grows the clamp box downward), so no
    -- drag or saved spot can push the bar off the bottom of the screen.
    panel:SetClampRectInsets(0, 0, 0, -BarReserve())
    panel:ClearAllPoints()
    if p and p.point then
        panel:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
    else
        panel:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -4, 4 + BarReserve())
    end
end

local function ApplyPanelSize()
    panel:SetSize(max(120, DB().width), max(60, DB().height))
    strip:SetHeight(max(16, DB().titleStrip))
end

function RP:GetFrame() return panel end

-- Fade.lua: a fully faded panel must not catch clicks or the mouse wheel.
function RP:SetMouseEnabled(on)
    if not view then return end
    view.frame:EnableMouse(on)
    view.frame:EnableMouseWheel(on)
end
function RP:IsCollapsed() return CDB().collapsed == true end

function RP:ApplyLayout()
    if not panel then return end
    panel:SetShown(ns.db.enabled)
    ApplyPanelSize()
    ApplyPanelPoint()
    view:ApplyStyle(FontSize(), DB().maxLines)
    -- Saved history follows a lowered "Saved Lines" setting right away.
    local keep = max(0, DB().historyLines or 0)
    local h = SavedLines()
    while #h > keep do table.remove(h, 1) end
    local collapsed = self:IsCollapsed() and not ns.IsUnlockActive()
    content:SetShown(not collapsed)
    strip:SetShown(not collapsed)
    ns.Skin.Paint(panel.skin, not collapsed)
    if panel.divider then panel.divider:SetShown(not collapsed) end
    self:UpdateTitle()
    RegisterMessageEvents()
end

function RP:ToggleCollapsed()
    CDB().collapsed = not CDB().collapsed
    self:ApplyLayout()
end

function RP:Clear()
    if view then view:Clear() end
    wipe(SavedLines())
    ns.Print("Cleared the right panel.")
end

function RP:Create()
    panel = CreateFrame("Frame", "EllesmereUIDualChatRightPanel", UIParent)
    panel:SetFrameStrata("LOW")
    panel:SetFrameLevel(1)
    panel:SetClampedToScreen(true)
    panel.skin = ns.Skin.New(panel)

    -- Title strip, inside the frame's border in the WoW Forever look.
    local inset = ns.Skin.Look() == "forever" and 3 or 0
    strip = CreateFrame("Frame", nil, panel)
    strip:SetPoint("TOPLEFT", inset, -inset)
    strip:SetPoint("TOPRIGHT", -inset, -inset)
    strip.bg = strip:CreateTexture(nil, "BACKGROUND")
    strip.bg:SetAllPoints()
    panel.divider = ns.Skin.NewDivider(panel.skin)
    if panel.divider then
        local pad = ns.Skin.Padding()
        panel.divider:SetPoint("BOTTOMLEFT", strip, "BOTTOMLEFT", pad, -2)
        panel.divider:SetPoint("BOTTOMRIGHT", strip, "BOTTOMRIGHT", -pad, -2)
    end

    content = CreateFrame("Frame", nil, panel)
    content:SetPoint("TOPLEFT", strip, "BOTTOMLEFT")
    content:SetPoint("BOTTOMRIGHT")

    title = NewTitle()
    view = NewView()
    view:ApplyStyle(FontSize(), DB().maxLines)  -- font must exist before any AddMessage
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
            -- The mover also wraps the right data bar hanging under the panel
            -- (it moves with the panel anyway). Width/height fields and resize
            -- still mean the panel alone.
            getBottomExtra = function() return BarReserve() end,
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
    ReplaySavedLines()
    view:ScrollToBottom()
    RegisterUnlock()
    -- Font size 0 follows the main chat's size. Blizzard's tab menu changes
    -- it without any event, so check it every few seconds (one cheap read).
    C_Timer.NewTicker(3, function()
        if view and (DB().fontSize or 0) == 0 then
            local size = FontSize()
            if size ~= view.fontSize then view:ApplyStyle(size, DB().maxLines) end
        end
    end)
    -- Scrolled up and left alone: jump back to the newest line after the
    -- configured idle time (0 = never). Hovering the panel counts as reading.
    C_Timer.NewTicker(1, function()
        local delay = DB().autoScroll or 0
        if not view or delay <= 0 or view.offset == 0 then return end
        if view.frame:IsVisible() and view.frame:IsMouseOver() then
            view.lastScroll = GetTime()
            return
        end
        if GetTime() - (view.lastScroll or 0) >= delay then view:ScrollToBottom() end
    end)
end
