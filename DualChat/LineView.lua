-------------------------------------------------------------------------------
--  EllesmereUIEnhancements - Dual Chat: LineView: a minimal chat line renderer with
--  working hyperlinks.
--
--  Why not a ScrollingMessageFrame: on this client a Lua-created SMF gets no
--  mouse scripts at all (no wheel, no hyperlink enter/click; measured by
--  EllesmereUIChat). A plain Frame with SetHyperlinksEnabled does dispatch
--  OnHyperlinkEnter/Leave/Click for its own FontStrings (Olympus and
--  EllesmereUI's friends list rely on that on WoW Forever).
--
--  So: a clipped Frame owns a small pool of FontStrings, one per visible line,
--  laid out bottom-up from the newest line (minus the scroll offset). Only
--  visible lines exist as FontStrings, so a redraw costs ~a screenful.
-------------------------------------------------------------------------------
local ADDON_NAME, ns = ...
if not ns.DC then return end

local max, min, floor = math.max, math.min, math.floor

local View = {}
View.__index = View

local LINE_GAP = 1

function ns.NewLineView(parent)
    local f = CreateFrame("Frame", nil, parent)
    f:SetClipsChildren(true)
    f:EnableMouse(true)
    f:EnableMouseWheel(true)
    if f.SetHyperlinksEnabled then f:SetHyperlinksEnabled(true) end

    local v = setmetatable({
        frame = f,
        lines = {},       -- { text, r, g, b }, oldest first
        pool = {},        -- FontStrings
        offset = 0,       -- lines scrolled up from the newest
        maxLines = 500,
        fontSize = 12,
        dirty = false,
    }, View)

    -- "More below" marker while scrolled up.
    v.more = f:CreateFontString(nil, "OVERLAY")
    v.more:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 1)
    ns.SetFont(v.more, 10)
    v.more:SetTextColor(1, 1, 1, 0.6)
    v.more:SetText("more below  v")
    v.more:Hide()

    f:SetScript("OnSizeChanged", function() v:Redraw() end)
    f:SetScript("OnShow", function() if v.dirty then v:Redraw() end end)
    f:SetScript("OnMouseWheel", function(_, delta)
        if IsShiftKeyDown() then
            if delta > 0 then v:ScrollToTop() else v:ScrollToBottom() end
        else
            -- 3 lines a notch, like EllesmereUI Chat; Ctrl scrolls 10.
            local step = IsControlKeyDown() and 10 or 3
            for _ = 1, step do
                if delta > 0 then v:ScrollUp() else v:ScrollDown() end
            end
        end
    end)
    return v
end

function View:SetShown(shown) self.frame:SetShown(shown) end
function View:IsShown() return self.frame:IsShown() end
function View:SetPoint(...) self.frame:SetPoint(...) end
function View:SetScript(...) self.frame:SetScript(...) end

function View:ApplyStyle(fontSize, maxLines)
    self.fontSize = fontSize or self.fontSize
    self.maxLines = max(50, maxLines or self.maxLines)
    for _, fs in ipairs(self.pool) do ns.SetFont(fs, self.fontSize) end
    ns.SetFont(self.more, max(8, self.fontSize - 2))
    self:Trim()
    self:Redraw()
end

function View:Trim()
    local n = #self.lines - self.maxLines
    if n > 0 then
        for _ = 1, n do table.remove(self.lines, 1) end
        self.offset = min(self.offset, max(0, #self.lines - 1))
    end
end

function View:AddMessage(text, r, g, b)
    if text == nil then return end
    self.lines[#self.lines + 1] = { text, r or 1, g or 1, b or 1 }
    -- Keep the view still while the reader is scrolled up.
    if self.offset > 0 then self.offset = self.offset + 1 end
    self:Trim()
    self:Redraw()
end

function View:Clear()
    wipe(self.lines)
    self.offset = 0
    self:Redraw()
end

-- Last time the player scrolled (the auto scroll-down idle clock).
local function Touch(self) self.lastScroll = GetTime() end

function View:ScrollUp()
    Touch(self)
    if self.offset < #self.lines - 1 then
        self.offset = self.offset + 1
        self:Redraw()
    end
end

function View:ScrollDown()
    Touch(self)
    if self.offset > 0 then
        self.offset = self.offset - 1
        self:Redraw()
    end
end

function View:ScrollToTop()
    Touch(self)
    self.offset = max(0, #self.lines - 1)
    self:Redraw()
end

function View:ScrollToBottom()
    self.offset = 0
    self:Redraw()
end

local function GetFS(self, i)
    local fs = self.pool[i]
    if not fs then
        fs = self.frame:CreateFontString(nil, "ARTWORK")
        ns.SetFont(fs, self.fontSize)
        fs:SetJustifyH("LEFT")
        if fs.SetJustifyV then fs:SetJustifyV("BOTTOM") end
        fs:SetWordWrap(true)
        if fs.SetNonSpaceWrap then fs:SetNonSpaceWrap(true) end
        fs:SetShadowColor(0, 0, 0, 0.8)
        fs:SetShadowOffset(1, -1)
        self.pool[i] = fs
    end
    return fs
end

-- Height of a laid-out line; a secret (restricted content) measurement falls
-- back to one line.
local function LineHeight(self, fs)
    local ok, h = pcall(fs.GetStringHeight, fs)
    if ok and type(h) == "number" and not ns.IsSecret(h) and h > 0 then return h end
    return self.fontSize + 2
end

function View:Redraw()
    local f = self.frame
    if not f:IsVisible() then self.dirty = true; return end
    self.dirty = false
    local w, hgt = f:GetWidth(), f:GetHeight()
    if not w or w < 10 or not hgt or hgt < 5 then return end

    local used = 0
    local y = 0
    local idx = #self.lines - self.offset
    while idx >= 1 and y < hgt do
        local l = self.lines[idx]
        used = used + 1
        local fs = GetFS(self, used)
        fs:SetWidth(w)
        if not pcall(fs.SetText, fs, l[1]) then fs:SetText("") end
        fs:SetTextColor(l[2], l[3], l[4])
        fs:ClearAllPoints()
        fs:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, y)
        fs:Show()
        y = y + LineHeight(self, fs) + LINE_GAP
        idx = idx - 1
    end
    for i = used + 1, #self.pool do
        self.pool[i]:Hide()
        self.pool[i]:SetText("")
    end
    self.more:SetShown(self.offset > 0)
end
