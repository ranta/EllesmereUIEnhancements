-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Nameplates: Target On Top (db.npTargetOnTop)
--
--  The target's nameplate is often hidden behind chat and addon windows. A
--  nameplate's whole frame tree is drawn as one unit in the game's nameplate
--  layer, under the normal UI, so no strata set inside it can lift it above
--  the UI (EllesmereUI's own "Casts In Front of Nameplates" notes the same).
--
--  How: while a plate is the target, it is moved out of the Blizzard nameplate
--  into a holder frame under UIParent at db.npTargetStrata (default DIALOG):
--  * Position: the plate keeps its anchor to the nameplate, and anchors work
--    across parents, so it still follows the unit with no per-frame code.
--  * Size / visibility: the holder ignores UIParent's scale and copies the
--    nameplate's effective scale, alpha and visibility every frame (one small
--    OnUpdate, only while a plate is lifted).
--  * Strata: SetFrameStrata on the plate carries down to its child frames.
--    EllesmereUI sets some children's strata itself (raised aura slots, the
--    cast bar lift, ...), so its SetFrameStrata calls on plate frames are
--    post-hooked: the value it asked for is remembered (to put back later)
--    and, while the plate is lifted, overridden again with ours.
--  It is put back into its nameplate when it stops being the target.
--  Combat: a plate anchored to a protected nameplate is itself protected while
--  in combat lockdown, and SetParent / SetFrameStrata / SetFrameLevel / SetScale
--  on it are then blocked (ADDON_ACTION_BLOCKED). Those changes wait for
--  PLAYER_REGEN_ENABLED instead; unprotected plates still swap in combat.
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
local raisedUnit    -- its unit token (EllesmereUI clears plate.unit on release)
local homeParent    -- the Blizzard nameplate it came from
local isSecret = _G.issecretvalue
local deferred = false  -- a swap waits for combat to end (see Locked)

-- True when changing this frame now is an action only the Blizzard UI may do
local function Locked(frame)
    return frame ~= nil and InCombatLockdown() and frame:IsProtected() and true or false
end

-- Holder under UIParent the lifted plate lives in. Ignores UIParent's scale and
-- copies the nameplate's, so the plate keeps its exact on-nameplate size.
local holder = CreateFrame("Frame", nil, UIParent)
holder:SetIgnoreParentScale(true)
holder:SetSize(1, 1)
holder:SetPoint("CENTER")
holder:EnableMouse(false)

-- Mirrors the nameplate's scale / alpha / visibility onto the holder. A
-- separate frame, so it keeps running while the holder is faded out.
local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function()
    local np = homeParent
    if not np then return end
    local ok, s = pcall(np.GetEffectiveScale, np)
    if ok and s and not (isSecret and isSecret(s)) and s > 0 and holder:GetScale() ~= s
        and not Locked(holder) then
        holder:SetScale(s)
    end
    local a = 0
    if np:IsVisible() then
        local okA, ea = pcall(np.GetEffectiveAlpha, np)
        a = (okA and ea and not (isSecret and isSecret(ea))) and ea or 1
    end
    if holder:GetAlpha() ~= a then holder:SetAlpha(a) end
end)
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
        if strata ~= raisedStrata and not Locked(frame) then
            busy = true
            frame:SetFrameStrata(raisedStrata)
            busy = false
        end
    else
        wanted[frame] = strata
    end
end

-- Calls fn(frame) for root and every descendant frame, parents first.
-- Skips frames addon code may not access, and everything under them: the plate
-- holds Blizzard's aura buttons (Blizzard_AuraContainerFrameProviders), which
-- report IsForbidden() == false yet throw "Attempt to access forbidden object"
-- on GetFrameStrata / GetChildren. So access is probed with pcall instead.
local function Walk(frame, fn)
    if frame:IsForbidden() or not pcall(frame.GetFrameStrata, frame) then return end
    local res = { pcall(frame.GetChildren, frame) }
    if not res[1] then return end
    fn(frame)
    for i = 2, #res do Walk(res[i], fn) end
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
    local home = homeParent
    raised, raisedStrata, raisedUnit, homeParent = nil, nil, nil, nil
    driver:Hide()
    local base = wanted[plate] or "MEDIUM"
    busy = true
    -- Back into its nameplate, unless EllesmereUI already moved it (recycled
    -- for another unit: its SetUnit parents it to the new nameplate).
    if plate:GetParent() == holder then
        if home then plate:SetParent(home) else plate:Hide() end
    end
    -- Parents first: the root's strata carries down, then each child that
    -- EllesmereUI gave its own strata gets that back.
    Walk(plate, function(f)
        local s = (f == plate) and base or wanted[f]
        if s and f:GetFrameStrata() ~= s then f:SetFrameStrata(s) end
    end)
    busy = false
end

local function Raise(plate)
    local home = plate:GetParent()
    if not home or home == holder then return end
    local strata = db.npTargetStrata or DEFAULTS.npTargetStrata
    Walk(plate, Track)
    raised, raisedStrata, raisedUnit, homeParent = plate, strata, plate.unit, home
    holder:SetFrameStrata(strata)
    driver:GetScript("OnUpdate")()  -- scale / alpha right away, not a frame late
    driver:Show()
    busy = true
    -- Keeps its anchor to the nameplate (anchors work across parents)
    local level = plate:GetFrameLevel()
    plate:SetParent(holder)
    plate:SetFrameStrata(strata)  -- carries down to every child
    plate:SetFrameLevel(level)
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
    if Locked(raised) or Locked(plate) then
        -- Protected in combat: swap once combat ends (Update runs again then)
        deferred = true
        return
    end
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
        self:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then
        if not deferred then return end
        deferred = false
        Update()
        return
    end
    if event == "NAME_PLATE_UNIT_REMOVED" and raised and raisedUnit == arg1 and not Locked(raised) then
        -- The plate goes back to EllesmereUI's pool: hand it back as it was.
        Lower()
    end
    -- EllesmereUI builds / swaps the plate in its own handler for the same
    -- event (sometimes a frame later); look after it has.
    C_Timer.After(0, Update)
end)
