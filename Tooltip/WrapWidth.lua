-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Tooltip: Wide Wrapped Lines (db.tooltipWrapWidth)
--
--  Why unit tooltips get tall and narrow: GameTooltip sizes itself to its
--  widest NON-wrapping line, and every wrapping line is then wrapped to that
--  width. On a unit tooltip the non-wrapping lines are short (name, guild,
--  level), while the quest lines (quest title, "Name: 3/8 Objective" for you
--  and each party member) are added as wrapping lines. So with a full party
--  on the same quest, every long objective line breaks into 2-3 rows.
--  EllesmereUI's tooltip skin makes it worse: smaller fonts and stripped
--  player titles make the name lines - and so the whole tooltip - narrower.
--
--  Fix: after a unit / world object tooltip is laid out, measure how wide its
--  wrapped lines want to be, raise the tooltip's minimum width to that (capped
--  at db.tooltipWrapMaxWidth) and lay it out again. The minimum width is reset
--  when the tooltip is cleared, so item / spell tooltips are never affected.
--  Nothing in EllesmereUI is edited; this is hooks only.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if not EUI or EUI_CLIENT_BLOCKED then return end

local DEFAULTS = { tooltipWrapWidth = true, tooltipWrapMaxWidth = 420 }
local db

local tt = _G.GameTooltip
local isSecret = _G.issecretvalue
local active = false   -- the tooltip currently shows a unit / object
local raised = false   -- we set a minimum width that must be undone on clear
local relaying = false -- inside our own re-Show

local function Usable(v)
    return v ~= nil and not (isSecret and isSecret(v))
end

-- Width the tooltip needs so no wrapped line breaks (nil if none would)
local function WantedWidth()
    local n = tt:NumLines() or 0
    local name = tt:GetName()
    local ttW = tt:GetWidth()
    if not (name and Usable(n) and Usable(ttW)) then return end
    local want
    for i = 1, n do
        local fs = _G[name .. "TextLeft" .. i]
        if fs and fs:IsShown() and fs:CanWordWrap() then
            local full, cur = fs:GetUnboundedStringWidth(), fs:GetWidth()
            if Usable(full) and Usable(cur) and cur > 0 and full > cur + 1 then
                -- A wrapped line spans the content width; the rest is padding
                local w = full + (ttW - cur) + 2
                if not want or w > want then want = w end
            end
        end
    end
    return want
end

local function Widen()
    if relaying or not active or not (db and db.tooltipWrapWidth) then return end
    if tt:IsForbidden() then return end
    local ok, want = pcall(WantedWidth)
    if not ok or not want then return end
    want = math.min(want, db.tooltipWrapMaxWidth or DEFAULTS.tooltipWrapMaxWidth)
    if want <= tt:GetWidth() + 0.5 then return end
    tt:SetMinimumWidth(math.ceil(want))
    raised = true
    -- Lay out again at the new width. pcall'd like EllesmereUI's own re-Show:
    -- a tooltip showing secret-capable content can deny an addon re-Show.
    relaying = true
    pcall(tt.Show, tt)
    relaying = false
end

local function OnCleared()
    active = false
    if raised then
        raised = false
        tt:SetMinimumWidth(0)
    end
end

local function OnData(tip)
    if tip ~= tt then return end
    active = true
    -- A data refresh of a tooltip that is already up may not re-Show it
    if tt:IsShown() then Widen() end
end

-------------------------------------------------------------------------------
--  Settings: a module on the Enhancements options page (Options.lua)
-------------------------------------------------------------------------------
do
    local function Prebuild() return EUI.IsSearchPrebuild and EUI.IsSearchPrebuild() end
    ns.optionModules[#ns.optionModules + 1] = {
        key = "Tooltip",
        title = "Tooltip",
        description = "Tweaks for the game tooltip.",
        pages = { "Tooltip" },
        buildPage = function(_, parent, y)
            local W = EUI.Widgets
            local _, h
            _, h = W:SectionHeader(parent, "UNIT TOOLTIPS", y); y = y - h
            _, h = W:Toggle(parent, "Widen For Long Lines", y,
                function() return db.tooltipWrapWidth end,
                function(v)
                    db.tooltipWrapWidth = v and true or false
                    if not v and not Prebuild() then OnCleared() end
                end,
                "Unit and world object tooltips grow wider instead of taller when a line would wrap, e.g. the quest progress lines of a full party on the same quest."); y = y - h
            _, h = W:Slider(parent, "Maximum Width", y, 250, 700, 10,
                function() return db.tooltipWrapMaxWidth end,
                function(v) db.tooltipWrapMaxWidth = v end,
                "The tooltip never grows wider than this; longer lines still wrap."); y = y - h
            return math.abs(y)
        end,
        onReset = function()
            for k, v in pairs(DEFAULTS) do db[k] = v end
        end,
    }
end

-------------------------------------------------------------------------------
--  Init
-------------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, _, name)
    if name ~= ADDON_NAME then return end
    self:UnregisterEvent("ADDON_LOADED")

    EllesmereUIEnhancementsDB = EllesmereUIEnhancementsDB or {}
    db = EllesmereUIEnhancementsDB
    for k, v in pairs(DEFAULTS) do
        if db[k] == nil then db[k] = v end
    end

    if not (tt and tt.SetMinimumWidth and TooltipDataProcessor
        and TooltipDataProcessor.AddTooltipPostCall and Enum.TooltipDataType) then return end
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, OnData)
    if Enum.TooltipDataType.Object then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Object, OnData)
    end
    -- SetOwner / ClearLines / every data refresh fire OnTooltipCleared first.
    tt:HookScript("OnTooltipCleared", OnCleared)
    -- A post-hook on the Show method runs after all OnShow handlers, i.e. after
    -- EllesmereUI's skin has applied its fonts and re-shown the tooltip.
    hooksecurefunc(tt, "Show", Widen)
end)
