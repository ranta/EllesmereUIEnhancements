-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Bags: Merge Reagents (db.mergeReagents)
--
--  Shows the reagent bag (bag 5) together with the other bags in EllesmereUI
--  Bags instead of in its own "Reagent Bag" category / section. Everything is
--  done by wrapping EllesmereUIBags functions at runtime, so its files stay
--  untouched and an EllesmereUI update keeps this working (as long as the
--  hooked functions keep their names).
--
--  * Category views (All Items, ...): reagent bag items are sorted by type
--    like any other item (Trade Goods, ...), not forced into "Reagent Bag".
--  * OneBag view (grid and compact display): the reagent bag's slots join
--    the end of the "Main Bags" section.
--  * MultiBag keeps one section per bag, the reagent bag included.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if not EUI or EUI_CLIENT_BLOCKED then return end
-- EllesmereUI Bags is an optional dependency: without it this module is off
if not C_AddOns.IsAddOnLoaded("EllesmereUIBags") then return end

local REAGENT_BAG = 5
local ONEBAG = -1
local MAIN_KEY = "Main Bags (%d / %d)"
local REAG_KEY = "Reagent Bag (%d / %d)"
local HEADER_H = 22  -- the grid's section header height (EllesmereUIBags_Grid.lua)

local DEFAULTS = { mergeReagents = true }
local db

local function Enabled() return db and db.mergeReagents end

-- Repaint the bag window after a setting change
local function RefreshBags()
    local bags = _G.EUI_Bags
    if bags and bags:IsShown() and bags.RefreshInventory then bags:RefreshInventory() end
end

-------------------------------------------------------------------------------
--  Category views: classify reagent bag items by their type
-------------------------------------------------------------------------------
local function HookClassify()
    local mgr = _G.EUI_CategoryManager
    if not (mgr and mgr.ClassifyItem and mgr.GetCategories) then return false end
    local orig = mgr.ClassifyItem
    mgr.ClassifyItem = function(self, itemLink, itemID, bag, slot, quality)
        if bag ~= REAGENT_BAG or not Enabled() then
            return orig(self, itemLink, itemID, bag, slot, quality)
        end
        -- The original routes bag 5 straight to the category flagged
        -- isReagentBag; hide that flag for this one call.
        local flagged
        for _, cat in ipairs(self:GetCategories()) do
            if cat.isReagentBag then flagged = cat; cat.isReagentBag = nil; break end
        end
        local ok, idx = pcall(orig, self, itemLink, itemID, bag, slot, quality)
        if flagged then flagged.isReagentBag = true end
        if not ok then error(idx, 0) end
        return idx
    end
    return true
end

-------------------------------------------------------------------------------
--  OneBag view: merge the reagent bag into "Main Bags"
-------------------------------------------------------------------------------
local function HookOneBag(ns)
    if not (ns.RenderGridView and ns.GetSelection and ns.itemSlots and ns.catHeaders) then return false end

    local SLOT_SIZE, SPACING = ns.SLOT_SIZE or 34, ns.SPACING or 4
    if ns.OnSlotMetrics then
        ns.OnSlotMetrics(function(m) SLOT_SIZE, SPACING = m[1], m[2] end)
    end

    -- State of the RenderGridView pass in progress (nil outside one)
    local pass

    -- The reagent bag's slots (items + empties) in slot order
    local function ReagentSlots(tempItems, emptySlots)
        local list, filled = {}, 0
        for _, d in ipairs(tempItems or {}) do
            if d.bag == REAGENT_BAG then list[#list + 1] = d; filled = filled + 1 end
        end
        for _, d in ipairs(emptySlots or {}) do
            if d.bag == REAGENT_BAG then list[#list + 1] = d end
        end
        table.sort(list, function(a, b) return a.slot < b.slot end)
        return list, filled
    end

    -- Compact display: OneBag hands each section to ns.CompactBagsSlots.
    -- Append the reagent slots to Main Bags and drop the Reagent Bag call.
    local origCompact = ns.CompactBagsSlots
    if origCompact then
        ns.CompactBagsSlots = function(label, slots)
            local p = pass
            if p and p.compact then
                if not p.merged and label == p.mainLabel and #p.reag > 0 then
                    p.merged = true
                    local merged = {}
                    for i = 1, #slots do merged[i] = slots[i] end
                    for i = 1, #p.reag do merged[#merged + 1] = p.reag[i] end
                    label = p.Lf(MAIN_KEY, (p.mainFilled or 0) + p.reagFilled, #merged)
                    return origCompact(label, merged)
                elseif p.merged and label == p.reagLabel then
                    return
                end
            end
            return origCompact(label, slots)
        end
    end

    -- Grid display: move the Reagent Bag section's slots onto the end of the
    -- Main Bags grid, hide its header and return the new bottom (curY).
    local function MergeGrid(p, curY, child, columns)
        local mainHdr, reagHdr
        for _, hdr in pairs(ns.catHeaders) do
            if hdr:IsShown() and hdr._label then
                local t = hdr._label:GetText()
                if t == p.mainLabel then mainHdr = hdr elseif t == p.reagLabel then reagHdr = hdr end
            end
        end
        if not (mainHdr and reagHdr and p.mainTotal) then return curY end
        local _, _, _, startX, mainY = mainHdr:GetPoint(1)
        local _, _, _, _, reagY = reagHdr:GetPoint(1)
        if not (startX and mainY and reagY) then return curY end
        -- Another section between the two (WoW Forever special bags): leave as is
        for _, hdr in pairs(ns.catHeaders) do
            if hdr:IsShown() and hdr ~= mainHdr and hdr ~= reagHdr then
                local y = select(5, hdr:GetPoint(1))
                if y and y < mainY and y > reagY then return curY end
            end
        end

        local step = SLOT_SIZE + SPACING
        local mainTop, reagTop = mainY - HEADER_H, reagY - HEADER_H
        local n = p.mainTotal
        for _, btn in ipairs(ns.itemSlots) do
            local parent = btn:GetParent()
            if parent and parent:IsShown() and parent:GetID() == REAGENT_BAG and parent:GetParent() == child then
                local _, _, _, x, y = parent:GetPoint(1)
                if x and y and y <= reagTop + 0.5 then
                    local col = math.floor((x - startX) / step + 0.5)
                    local row = math.floor((reagTop - y) / step + 0.5)
                    local k = n + row * columns + col
                    parent:ClearAllPoints()
                    parent:SetPoint("TOPLEFT", startX + (k % columns) * step, mainTop - math.floor(k / columns) * step)
                end
            end
        end
        reagHdr:Hide()
        local total = n + #p.reag
        mainHdr._label:SetText(p.Lf(MAIN_KEY, (p.mainFilled or 0) + p.reagFilled, total))
        return mainTop - math.ceil(total / columns) * step
    end

    local origRender = ns.RenderGridView
    ns.RenderGridView = function(tempItems, displayItems, emptySlots, child, columns, ...)
        if not Enabled() or pass or ns.GetSelection() ~= ONEBAG then
            return origRender(tempItems, displayItems, emptySlots, child, columns, ...)
        end
        local reag, reagFilled = ReagentSlots(tempItems, emptySlots)
        local origLf = EUI.Lf
        local p = {
            reag = reag, reagFilled = reagFilled, Lf = origLf,
            compact = _G.EUI_Bags and _G.EUI_Bags.IsCompactMode and _G.EUI_Bags.IsCompactMode() == true,
        }
        -- Catch the two section labels as OneBag builds them (and the Main
        -- Bags counts), so the sections can be found again.
        EUI.Lf = function(s, ...)
            local r = origLf(s, ...)
            if s == MAIN_KEY then
                p.mainLabel, p.mainFilled, p.mainTotal = r, ...
            elseif s == REAG_KEY then
                p.reagLabel = r
            end
            return r
        end
        pass = p
        local res = { pcall(origRender, tempItems, displayItems, emptySlots, child, columns, ...) }
        pass = nil
        EUI.Lf = origLf
        if not res[1] then error(res[2], 0) end
        if not p.compact and #reag > 0 and type(res[2]) == "number" then
            local ok, y = pcall(MergeGrid, p, res[2], child, columns)
            if ok then res[2] = y else geterrorhandler()(y) end
        end
        return unpack(res, 2, table.maxn(res))
    end
    return true
end

-------------------------------------------------------------------------------
--  Settings: a module on the Enhancements options page (Options.lua), plus
--  /mergereagents
-------------------------------------------------------------------------------
do
    local function Prebuild() return EUI.IsSearchPrebuild and EUI.IsSearchPrebuild() end
    ns.optionModules[#ns.optionModules + 1] = {
        key = "Bags",
        title = "Bags",
        description = "Tweaks for EllesmereUI Bags.",
        pages = { "Bags" },
        buildPage = function(_, parent, y)
            local W = EUI.Widgets
            local _, h
            _, h = W:SectionHeader(parent, "REAGENT BAG", y); y = y - h
            _, h = W:Toggle(parent, "Merge Reagent Bag Into Bags", y,
                function() return db.mergeReagents end,
                function(v)
                    db.mergeReagents = v and true or false
                    if not Prebuild() then RefreshBags() end
                end,
                "On: reagent bag items are sorted into the normal categories, and OneBag shows the reagent bag inside Main Bags. Off: EllesmereUI's own Reagent Bag category / section."); y = y - h
            -- Other Bags features add their sections here (ns.bagsPageExtras)
            for _, extra in ipairs(ns.bagsPageExtras or {}) do y = extra.build(parent, y) end
            return math.abs(y)
        end,
        onReset = function()
            db.mergeReagents = DEFAULTS.mergeReagents
            RefreshBags()
            for _, extra in ipairs(ns.bagsPageExtras or {}) do extra.reset() end
        end,
    }
end

SLASH_ELLESMEREUIMERGEREAGENTS1 = "/mergereagents"
SlashCmdList.ELLESMEREUIMERGEREAGENTS = function(msg)
    msg = (msg or ""):lower():match("^%s*(.-)%s*$")
    if msg == "on" then db.mergeReagents = true
    elseif msg == "off" then db.mergeReagents = false
    else db.mergeReagents = not db.mergeReagents end
    RefreshBags()
    print("|cff0cd29fEllesmereUI|r Enhancements - Merge Reagents: " .. (db.mergeReagents and "|cff00ff00on|r" or "|cffff4040off|r"))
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

    local bagsNS = EUI._ModuleNS and EUI._ModuleNS["EllesmereUIBags"]
    local okClassify = HookClassify()
    local okOneBag = bagsNS and HookOneBag(bagsNS)
    if not (okClassify and okOneBag) then
        print("|cff0cd29fEllesmereUI|r Enhancements - Merge Reagents: EllesmereUI Bags has changed, some hooks could not be installed"
            .. " (categories: " .. tostring(okClassify and true or false)
            .. ", OneBag: " .. tostring(okOneBag and true or false) .. ").")
    end
end)
