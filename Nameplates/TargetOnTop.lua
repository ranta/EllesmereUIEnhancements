-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Nameplates: Target On Top (db.npTargetOnTop)
--
--  EllesmereUI nameplates are drawn on the MEDIUM frame strata, the same layer
--  as chat and most addon windows, so the target's plate often ends up hidden
--  behind them. This lifts the current target's plate (and everything on it)
--  to a higher strata (db.npTargetStrata, default DIALOG) and puts it back
--  when it stops being the target.
--
--  How: SetFrameStrata on the plate's root frame carries down to all its child
--  frames. EllesmereUI sets some children's strata itself (raised aura slots,
--  the cast bar lift, ...), so every SetFrameStrata EllesmereUI makes on a
--  plate frame is post-hooked: the value it asked for is remembered (to put
--  back later) and, while that plate is the target, overridden again with ours.
--  Nothing in EllesmereUI is edited.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if not EUI or EUI_CLIENT_BLOCKED then return end
if not C_AddOns.IsAddOnLoaded("EllesmereUINameplates") then return end

local DEFAULTS = { npTargetOnTop = true, npTargetStrata = "DIALOG" }
local STRATA_VALUES = { HIGH = "High", DIALOG = "Dialog", FULLSCREEN = "Fullscreen" }
local STRATA_ORDER = { "HIGH", "DIALOG", "FULLSCREEN" }
local db, npNS

local raised        -- the plate currently lifted (nil if none)
local raisedStrata  -- the strata it was lifted to
local busy = false  -- our own SetFrameStrata calls (skip the hook)
local wanted = setmetatable({}, { __mode = "k" })  -- frame -> strata EllesmereUI set
local hooked = setmetatable({}, { __mode = "k" })

local function IsUnder(frame, root)
    while frame do
        if frame == root then return true end
        frame = frame:GetParent()
    end
    return false
end

local function OnSetStrata(frame, strata)
    if busy then return end
    if raised and IsUnder(frame, raised) then
        -- EllesmereUI sometimes copies the plate's strata to a child (the cast
        -- bar un-lift); while lifted that is our value, really meaning "the
        -- plate's own", so remember the plate's instead.
        wanted[frame] = (strata == raisedStrata) and (wanted[raised] or "MEDIUM") or strata
        if strata ~= raisedStrata then
            busy = true
            frame:SetFrameStrata(raisedStrata)
            busy = false
        end
    else
        wanted[frame] = strata
    end
end

-- Calls fn(frame) for root and every descendant frame, parents first
local function Walk(frame, fn)
    fn(frame)
    for _, child in ipairs({ frame:GetChildren() }) do Walk(child, fn) end
end

local function Track(frame)
    if wanted[frame] == nil then wanted[frame] = frame:GetFrameStrata() end
    if not hooked[frame] then
        hooked[frame] = true
        hooksecurefunc(frame, "SetFrameStrata", OnSetStrata)
    end
end

local function Lower()
    local plate = raised
    if not plate then return end
    raised, raisedStrata = nil, nil
    local base = wanted[plate] or "MEDIUM"
    busy = true
    -- Parents first: the root's strata carries down, then each child that
    -- EllesmereUI gave its own strata gets that back.
    Walk(plate, function(f)
        local s = (f == plate) and base or wanted[f]
        if s and f:GetFrameStrata() ~= s then f:SetFrameStrata(s) end
    end)
    busy = false
end

local function Raise(plate)
    local strata = db.npTargetStrata or DEFAULTS.npTargetStrata
    Walk(plate, Track)
    raised, raisedStrata = plate, strata
    busy = true
    plate:SetFrameStrata(strata)  -- carries down to every child
    busy = false
end

local function FindTargetPlate()
    if not (npNS and npNS.plates and UnitExists("target")) then return end
    local cached = npNS._cachedTargetPlate
    if cached and cached.unit and cached:IsShown() and UnitIsUnit(cached.unit, "target") then
        return cached
    end
    for _, plate in pairs(npNS.plates) do
        if plate.unit and UnitIsUnit(plate.unit, "target") then return plate end
    end
end

local function Update()
    local plate = (db and db.npTargetOnTop) and FindTargetPlate() or nil
    local strata = db and db.npTargetStrata
    if plate == raised and (not plate or strata == raisedStrata) then return end
    Lower()
    if plate then Raise(plate) end
end

-------------------------------------------------------------------------------
--  Settings: a module on the Enhancements options page (Options.lua)
-------------------------------------------------------------------------------
do
    local function Prebuild() return EUI.IsSearchPrebuild and EUI.IsSearchPrebuild() end
    ns.optionModules[#ns.optionModules + 1] = {
        key = "Nameplates",
        title = "Nameplates",
        description = "Tweaks for EllesmereUI Nameplates.",
        pages = { "Nameplates" },
        buildPage = function(_, parent, y)
            local W = EUI.Widgets
            local _, h
            _, h = W:SectionHeader(parent, "TARGET NAMEPLATE", y); y = y - h
            _, h = W:Toggle(parent, "Target Nameplate On Top", y,
                function() return db.npTargetOnTop end,
                function(v)
                    db.npTargetOnTop = v and true or false
                    if not Prebuild() then Update() end
                end,
                "Draws your target's nameplate above chat, unit frames and other addon windows instead of behind them."); y = y - h
            _, h = W:Dropdown(parent, "Target Nameplate Strata", y, STRATA_VALUES,
                function() return db.npTargetStrata end,
                function(v)
                    db.npTargetStrata = v
                    if not Prebuild() then Update() end
                end,
                STRATA_ORDER,
                "How high the target's nameplate is lifted. High: above chat and most windows. Dialog: also above most addon popups. Fullscreen: above nearly everything except tooltips and menus."); y = y - h
            return math.abs(y)
        end,
        onReset = function()
            for k, v in pairs(DEFAULTS) do db[k] = v end
            Update()
        end,
    }
end

-------------------------------------------------------------------------------
--  Init
-------------------------------------------------------------------------------
local f = CreateFrame("Frame")
f:RegisterEvent("ADDON_LOADED")
f:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        self:UnregisterEvent("ADDON_LOADED")
        EllesmereUIEnhancementsDB = EllesmereUIEnhancementsDB or {}
        db = EllesmereUIEnhancementsDB
        for k, v in pairs(DEFAULTS) do
            if db[k] == nil then db[k] = v end
        end
        npNS = EUI._ModuleNS and EUI._ModuleNS["EllesmereUINameplates"]
        if not (npNS and npNS.plates) then
            print("|cff0cd29fEllesmereUI|r Enhancements - Target Nameplate On Top: EllesmereUI Nameplates has changed, the feature is off.")
            return
        end
        self:RegisterEvent("PLAYER_TARGET_CHANGED")
        self:RegisterEvent("NAME_PLATE_UNIT_ADDED")
        self:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
        self:RegisterEvent("PLAYER_ENTERING_WORLD")
        return
    end
    if event == "NAME_PLATE_UNIT_REMOVED" and raised and raised.unit == arg1 then
        -- The plate goes back to EllesmereUI's pool: hand it back as it was.
        Lower()
    end
    -- EllesmereUI builds / swaps the plate in its own handler for the same
    -- event (sometimes a frame later); look after it has.
    C_Timer.After(0, Update)
end)
