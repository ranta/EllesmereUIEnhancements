-------------------------------------------------------------------------------
--  EllesmereUIDualChat - Options page (EllesmereUI Plugin API v5)
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.DC then return end
local EUI = ns.EUI
if not (EUI.RegisterPlugin) then return end

local function R() return ns.db.right end
local function B() return ns.db.bars end

local function Prebuild() return EUI.IsSearchPrebuild and EUI.IsSearchPrebuild() end

-- Setter wrapper: write, then refresh (skipped during the search pre-build).
local function Set(fn)
    return function(v)
        fn(v)
        if not Prebuild() then ns.Refresh() end
    end
end

-------------------------------------------------------------------------------
--  Layout page
-------------------------------------------------------------------------------
local function BuildLayout(parent, y)
    local W = EUI.Widgets
    local _, h

    _, h = W:SectionHeader(parent, "GENERAL", y); y = y - h
    _, h = W:Toggle(parent, "Enable Dual Chat", y,
        function() return ns.db.enabled end,
        Set(function(v) ns.db.enabled = v end),
        "Shows the right chat panel and the data bars."); y = y - h

    _, h = W:SectionHeader(parent, "RIGHT CHAT PANEL", y); y = y - h
    _, h = W:Slider(parent, "Width", y, 120, 1200, 1,
        function() return R().width end, Set(function(v) R().width = v end)); y = y - h
    _, h = W:Slider(parent, "Height", y, 60, 800, 1,
        function() return R().height end, Set(function(v) R().height = v end)); y = y - h
    _, h = W:Slider(parent, "Title Strip Height", y, 16, 40, 1,
        function() return R().titleStrip end, Set(function(v) R().titleStrip = v end)); y = y - h
    _, h = W:Slider(parent, "Font Size", y, 0, 24, 1,
        function() return R().fontSize end, Set(function(v) R().fontSize = v end),
        "0 follows the main chat's font size."); y = y - h
    _, h = W:Toggle(parent, "Fade With Main Chat", y,
        function() return R().fadeWithChat end, Set(function(v) R().fadeWithChat = v end),
        "The panel and data bars follow EllesmereUI Chat's idle fade and visibility. Hovering the panel shows it fully."); y = y - h
    _, h = W:Slider(parent, "Auto Scroll Down (sec)", y, 0, 120, 1,
        function() return R().autoScroll end, Set(function(v) R().autoScroll = v end),
        "After scrolling up, jump back to the newest line once the panel has been left alone this long. 0 turns it off."); y = y - h
    _, h = W:Slider(parent, "Main Chat Auto Scroll Down (sec)", y, 0, 120, 1,
        function() return ns.db.mainAutoScroll end, Set(function(v) ns.db.mainAutoScroll = v end),
        "The same for the main chat windows: scrolled up and left alone this long, they jump back to the newest line. 0 turns it off."); y = y - h

    _, h = W:SectionHeader(parent, "ACTIONS", y); y = y - h
    _, h = W:Button(parent, "Reset Panel Position", y, function()
        if Prebuild() then return end
        R().position = nil
        ns.Refresh()
    end); y = y - h
    _, h = W:Button(parent, "Mirror Main Chat To Panel", y, function()
        if not Prebuild() then ns.MainChat.ConfirmMirror() end
    end); y = y - h

    return math.abs(y)
end

-------------------------------------------------------------------------------
--  Messages page
-------------------------------------------------------------------------------
local function BuildMessages(parent, y)
    local W = EUI.Widgets
    local _, h

    _, h = W:SectionHeader(parent, "SHOWN IN THE LOOT / TRADE PANEL", y); y = y - h
    for _, cat in ipairs(ns.CATS) do
        _, h = W:Toggle(parent, cat.label, y,
            function() return R().shown[cat.key] == true end,
            Set(function(v) R().shown[cat.key] = v and true or false end)); y = y - h
    end

    _, h = W:SectionHeader(parent, "DISPLAY", y); y = y - h
    _, h = W:Toggle(parent, "Timestamps", y,
        function() return R().timestamps end, Set(function(v) R().timestamps = v end),
        "Uses the timestamp format from Blizzard's chat settings (HH:MM when that is off)."); y = y - h
    _, h = W:Slider(parent, "Saved Lines", y, 0, 500, 10,
        function() return R().historyLines end, Set(function(v) R().historyLines = v end),
        "Lines kept across reloads and logins (per character). 0 turns it off."); y = y - h
    _, h = W:Button(parent, "Clear Panel", y, function()
        if not Prebuild() then ns.RightPanel:Clear() end
    end); y = y - h

    _, h = W:SectionHeader(parent, "MAIN CHAT", y); y = y - h
    _, h = W:Button(parent, "Move These Out Of Main Chat", y, function()
        if not Prebuild() then ns.MainChat.ConfirmMove() end
    end); y = y - h
    _, h = W:Button(parent, "Restore Main Chat", y, function()
        if not Prebuild() then ns.MainChat.ConfirmRestore() end
    end); y = y - h

    return math.abs(y)
end

-------------------------------------------------------------------------------
--  Data bars page
-------------------------------------------------------------------------------
local function SlotDropdowns(parent, y, title, cfg)
    local W = EUI.Widgets
    local _, h
    local values, order = ns.DataBars.DatatextChoices()
    _, h = W:SectionHeader(parent, title, y); y = y - h
    _, h = W:Toggle(parent, "Enable", y,
        function() return cfg().enabled end, Set(function(v) cfg().enabled = v end)); y = y - h
    for i, label in ipairs({ "Left Slot", "Middle Slot", "Right Slot" }) do
        _, h = W:Dropdown(parent, label, y, values,
            function() return cfg().slots[i] or "none" end,
            Set(function(v) cfg().slots[i] = v end), order); y = y - h
    end
    return y
end

local function BuildBars(parent, y)
    local W = EUI.Widgets
    local _, h
    _, h = W:SectionHeader(parent, "DATA BARS", y); y = y - h
    _, h = W:Slider(parent, "Bar Height", y, 14, 40, 1,
        function() return B().height end, Set(function(v) B().height = v end)); y = y - h
    _, h = W:Slider(parent, "Gap Below Chat", y, 0, 20, 1,
        function() return B().gap end, Set(function(v) B().gap = v end)); y = y - h
    _, h = W:Toggle(parent, "Bar Background", y,
        function() return B().backdrop end, Set(function(v) B().backdrop = v end)); y = y - h
    _, h = W:Toggle(parent, "24-Hour Clock", y,
        function() return B().time24 end, Set(function(v) B().time24 = v end)); y = y - h
    _, h = W:Toggle(parent, "Show Server Time", y,
        function() return B().serverTime end, Set(function(v) B().serverTime = v end)); y = y - h

    y = SlotDropdowns(parent, y, "LEFT BAR (UNDER MAIN CHAT)", function() return B().left end)
    y = SlotDropdowns(parent, y, "RIGHT BAR (UNDER RIGHT CHAT)", function() return B().right end)
    return math.abs(y)
end

-------------------------------------------------------------------------------
--  Registration
-------------------------------------------------------------------------------
local function DeepCopy(t)
    local o = {}
    for k, v in pairs(t) do o[k] = type(v) == "table" and DeepCopy(v) or v end
    return o
end

EUI.RegisterPlugin(ADDON_NAME, {
    label = "Dual Chat",
    modules = {
        {
            key = "General",
            title = "Dual Chat",
            description = "ElvUI-style right panel that shows loot, Trade and more (read-only), plus data bars. Move/resize the panel in Unlock Mode.",
            pages = { "Layout", "Messages", "Data Bars" },
            buildPage = function(pageName, parent, yOffset)
                if pageName == "Messages" then return BuildMessages(parent, yOffset) end
                if pageName == "Data Bars" then return BuildBars(parent, yOffset) end
                return BuildLayout(parent, yOffset)
            end,
            onReset = function()
                EllesmereUIDualChatDB = DeepCopy(ns.DEFAULTS)
                ns.db = EllesmereUIDualChatDB
                ns.Refresh()
                local key = EUI.GetPluginModuleKey and EUI.GetPluginModuleKey(ADDON_NAME, "General")
                if key and EUI.InvalidateModulePageCache then EUI:InvalidateModulePageCache(key) end
                if key and EUI.GetActiveModule and EUI:GetActiveModule() == key and EUI.RefreshPage then
                    EUI:RefreshPage(true)
                end
            end,
        },
    },
})
