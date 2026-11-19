-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Bags: Bank main categories only
--  (db.bankMainCategoryOnly)
--
--  With the bank's "Group by Category" on, EllesmereUI splits some categories
--  again by item type or gear slot (Trade Goods > Cloth, Cooking, Metal &
--  Stone, ...). This keeps only the main category level, as the bag window
--  does: each category is one grid, its items still in that type order.
--
--  How: EUI_BankFrame:RefreshBank first builds a layout list (headers and slot
--  positions), stores it in EUI_BankFrame._layout and only then draws it. The
--  split table is private, so instead the finished layout is rewritten in
--  place, between the two steps: the sub-headers under a category are dropped,
--  their slots joined into the category's grid, and every y below recomputed.
--  The moment in between is caught through EUI_CategoryManager:
--  IsJunkMarkerEnabled, which RefreshBank calls right after storing the
--  layout and before drawing it. Grid display only (list / compact untouched).
--  Nothing in EllesmereUI is edited.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
local EUI = _G.EllesmereUI
if not EUI or EUI_CLIENT_BLOCKED then return end
if not C_AddOns.IsAddOnLoaded("EllesmereUIBags") then return end

local DEFAULTS = { bankMainCategoryOnly = true }
-- EllesmereUIBags_Bank.lua's layout metrics: header height by depth, the gap
-- after a slot grid
local HEADER_H_TOP, HEADER_H_SUB, GRID_GAP = 22, 18, 6
local db, bagsNS, bank
local SLOT_SIZE, SPACING = 34, 4

local inRefresh = false
local done = setmetatable({}, { __mode = "k" })  -- layouts already rewritten

local function Enabled() return db and db.bankMainCategoryOnly end
local function BP() return (EUI._bagsDB and EUI._bagsDB.profile) or {} end

-- Rewrites one layout list in place. Returns true when something changed.
local function Rewrite(layout)
    local CM = _G.EUI_CategoryManager
    if not (CM and CM.GetCategories) then return false end
    local catNames = {}
    for _, c in ipairs(CM:GetCategories()) do
        if c.name then catNames[c.name] = true end
    end

    -- Blocks: a header, or a run of slots. A sub-header right under a category
    -- header (one level deeper, not itself a category) is dropped and its
    -- slots join the category's run.
    local blocks, catDepth, merged = {}, nil, false
    local run
    for _, e in ipairs(layout) do
        if e.isHeader then
            local d = e.depth or 0
            if catDepth and d == catDepth + 1 and not catNames[e.name or ""] then
                merged = true  -- sub-header: keep collecting into the category's run
            else
                catDepth = (e.name and catNames[e.name]) and d or nil
                blocks[#blocks + 1] = e
                run = nil
            end
        else
            if not run then
                run = { slots = {} }
                blocks[#blocks + 1] = run
            end
            run.slots[#run.slots + 1] = e
        end
    end
    if not merged then return false end

    -- Lay the blocks out again from the top, as RefreshBank does
    local first = layout[1]
    local y = first and first.y or -6
    local startX = bank._layoutStartX or 15
    local cols = BP().bankColumns or 14
    local pitch = SLOT_SIZE + SPACING
    wipe(layout)
    for _, b in ipairs(blocks) do
        if b.isHeader then
            b.y = y
            layout[#layout + 1] = b
            y = y - (((b.depth or 0) == 0) and HEADER_H_TOP or HEADER_H_SUB)
        else
            for i, s in ipairs(b.slots) do
                s.x = startX + ((i - 1) % cols) * pitch
                s.y = y - math.floor((i - 1) / cols) * pitch
                layout[#layout + 1] = s
            end
            y = y - math.ceil(#b.slots / cols) * pitch - GRID_GAP
        end
    end
    local child = bank._scrollFrame and bank._scrollFrame:GetScrollChild()
    if child then child:SetHeight(math.abs(y) + 10) end
    return true
end

local function Hook()
    bank = _G.EUI_BankFrame
    local CM = _G.EUI_CategoryManager
    if not (bank and bank.RefreshBank and CM and CM.IsJunkMarkerEnabled) then return false end

    if bagsNS then
        SLOT_SIZE, SPACING = bagsNS.SLOT_SIZE or SLOT_SIZE, bagsNS.SPACING or SPACING
        if bagsNS.OnSlotMetrics then
            bagsNS.OnSlotMetrics(function(m) SLOT_SIZE, SPACING = m[1], m[2] end)
        end
    end

    local origRefresh = bank.RefreshBank
    bank.RefreshBank = function(self, ...)
        if inRefresh then return origRefresh(self, ...) end
        inRefresh = true
        local ok, err = pcall(origRefresh, self, ...)
        inRefresh = false
        if not ok then error(err, 0) end
    end

    local origJunk = CM.IsJunkMarkerEnabled
    CM.IsJunkMarkerEnabled = function(...)
        if inRefresh and Enabled() then
            local layout = bank._layout
            if layout and not done[layout] then
                done[layout] = true
                if not (bank.IsListMode and bank.IsListMode())
                    and not (bank.IsCompactMode and bank.IsCompactMode()) then
                    local ok, err = pcall(Rewrite, layout)
                    if not ok then geterrorhandler()(err) end
                end
            end
        end
        return origJunk(...)
    end
    return true
end

local function RefreshBank()
    if bank and bank:IsVisible() then bank:RefreshBank() end
end

-------------------------------------------------------------------------------
--  Settings: rows on the Enhancements > Bags page (MergeReagents.lua)
-------------------------------------------------------------------------------
ns.bagsPageExtras = ns.bagsPageExtras or {}
ns.bagsPageExtras[#ns.bagsPageExtras + 1] = {
    build = function(parent, y)
        local W = EUI.Widgets
        local _, h
        _, h = W:SectionHeader(parent, "BANK", y); y = y - h
        _, h = W:Toggle(parent, "Group by Main Category Only", y,
            function() return db.bankMainCategoryOnly end,
            function(v)
                db.bankMainCategoryOnly = v and true or false
                if not (EUI.IsSearchPrebuild and EUI.IsSearchPrebuild()) then RefreshBank() end
            end,
            "With the bank's Group by Category on, each category is one grid (all Trade Goods together) instead of being split again into Cloth, Cooking, Metal & Stone and so on. Grid display only."); y = y - h
        return y
    end,
    reset = function()
        db.bankMainCategoryOnly = DEFAULTS.bankMainCategoryOnly
        RefreshBank()
    end,
}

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
    bagsNS = EUI._ModuleNS and EUI._ModuleNS["EllesmereUIBags"]
    if not Hook() then
        print("|cff0cd29fEllesmereUI|r Enhancements - Bank categories: EllesmereUI Bags has changed, the bank hook could not be installed.")
    end
end)
