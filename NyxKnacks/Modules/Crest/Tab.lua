-- NyxKnacks/Modules/Crest/Tab.lua
-- Last updated: December 28, 2026 11:06pm Pacific
--
-- The Crest Quest tab of the NyxKnacks window: the Group Finder Reward
-- Info checkbox, the bag scan checkbox, the item level line, a table with
-- one row per crest tier (needed, you have, still to earn, can earn this
-- week), a line for gear from an earlier season, and "Where to get them",
-- a scrolling list of the content that gives the chosen crest and how many
-- runs it would take.

local _, NK = ...
local AU = NK:Module("crest")
local UI = NK.UI

local PAGE_WIDTH = NK.PAGE_WIDTH
local ROW_HEIGHT = 22       -- height of one crest table row
local LIST_ROW_HEIGHT = 18  -- height of one line in the source list
local VISIBLE_LINES = 11    -- most source list lines shown at once
local MIN_LINES = 3         -- fewest source list lines shown at once
local HINT_ROOM = 18        -- room kept under the list for the scroll hint
local MAX_TIERS = 6         -- crest table rows built (a season may have up to this many tracks)
local TIER_BUTTON_WIDTH = 110
local TIER_BUTTON_GAP = -1 -- joined: neighbors share an edge

-- Crest table columns: heading, x offset, width.
local COLUMNS = {
    { "Crest", 0, 230 },
    { "Needed", 235, 80 },
    { "You have", 320, 90 },
    { "Still to earn", 415, 115 },
    { "Can earn this week", 535, 185 },
}

-- Source list columns: heading, x offset, width.
local LIST_COLUMNS = {
    { "Source", 0, 300 },
    { "Gives each time", 305, 220 },
    { "You would need", 530, 178 },
}

-- The tab's widgets, filled in when the page is built.
local ui = {}

-- What the tab last drew: the live state, the chosen tier, the source
-- list lines and how far the list is scrolled.
local view = { state = nil, tier = nil, lines = {}, offset = 0 }

--------------------------------------------------------------------------
-- Small helpers
--------------------------------------------------------------------------

-- Creates a left-aligned text cell placed x, y from the top left of parent.
local function Cell(parent, x, width, y, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetWidth(width)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    return fs
end

-- Returns "-" for nil and the number as text otherwise.
local function NumText(n)
    if n == nil then return "-" end
    return tostring(n)
end

-- Returns the crest table row for a track in the current state, or nil.
local function RowFor(trackName)
    if not view.state then return nil end
    for _, row in ipairs(view.state.rows) do
        if row.track == trackName then return row end
    end
    return nil
end

--------------------------------------------------------------------------
-- Tooltips
--------------------------------------------------------------------------

-- Shows the per-item detail for one crest tier: each slot with its rank
-- and ranks left, the discount, and the crest counts.
local function ShowTierTooltip(owner, row)
    if not GameTooltip or not row then return end
    local season = AU.Season()
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(row.crestName)
    if row.discounted then
        GameTooltip:AddLine(("Warband discount unlocked: %d crests per rank."):format(season.discountedCostPerRank), 0.4, 1, 0.4, true)
    end
    if #row.items == 0 then
        GameTooltip:AddLine("Nothing that is counted needs this crest.", 0.7, 0.7, 0.7)
    else
        for _, entry in ipairs(row.items) do
            GameTooltip:AddLine(("%s: rank %d/%d, %d %s left, %d crests"):format(
                entry.slotName, entry.rank, season.ranksPerTrack, entry.ranksLeft,
                entry.ranksLeft == 1 and "rank" or "ranks", entry.crests), 1, 1, 1)
        end
    end
    GameTooltip:AddLine(("Needed %d, you have %s, still to earn %d."):format(row.needed, NumText(row.have), row.still), 1, 0.82, 0, true)
    GameTooltip:Show()
end

-- Shows one source's note: where its number comes from.
local function ShowSourceTooltip(owner, line)
    if not GameTooltip or not line or line.kind ~= "source" then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(line.name)
    local loot, vault = AU.LootLines(line.source)
    if loot then GameTooltip:AddLine(loot, 1, 1, 1) end
    if vault then GameTooltip:AddLine(vault, 1, 1, 1) end
    if line.source.note then
        GameTooltip:AddLine(line.source.note, 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- Hides the game tooltip.
local function HideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

--------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------

-- Fills the visible source list lines from view.lines, starting at
-- view.offset, and updates the scroll hint.
local function DrawSourceList()
    local shown = view.visible or VISIBLE_LINES
    for i, r in ipairs(ui.listRows) do
        local line = i <= shown and view.lines[view.offset + i] or nil
        r.line = line
        r.name:SetText("")
        r.amount:SetText("")
        r.runs:SetText("")
        if line then
            r:Show()
            if line.kind == "group" then
                r.name:SetFontObject("GameFontNormalSmall")
                r.name:SetText(line.text)
            elseif line.kind == "note" then
                r.name:SetFontObject("GameFontDisableSmall")
                r.name:SetText("   " .. line.text)
            else
                r.name:SetFontObject("GameFontHighlightSmall")
                r.name:SetText("   " .. line.name)
                r.amount:SetText(line.amountText)
                r.runs:SetText(line.runsText)
            end
            -- A note line runs across all three columns.
            r.name:SetWidth(line.kind == "note" and PAGE_WIDTH - UI.SCROLL_BAR_ROOM or LIST_COLUMNS[1][3])
        else
            r:Hide()
        end
    end
    local total = #view.lines
    ui.scrollBar:Update(view.offset, shown, total)
    if total > shown then
        ui.scrollHint:SetText(("Lines %d to %d of %d. Scroll with the mouse wheel for more."):format(
            view.offset + 1, math.min(total, view.offset + shown), total))
    elseif total == 0 then
        ui.scrollHint:SetText("No source for this crest is known yet.")
    else
        ui.scrollHint:SetText("")
    end
end

-- Moves the source list by `step` lines, kept inside the list.
local function ScrollSources(step)
    local maxOffset = math.max(0, #view.lines - (view.visible or VISIBLE_LINES))
    view.offset = math.max(0, math.min(maxOffset, view.offset + step))
    DrawSourceList()
end
AU.ScrollSources = ScrollSources

-- Picks the crest tier for "Where to get them", rebuilds its source list
-- from the top and redraws the tier buttons and the list.
local function SelectTier(trackName)
    view.tier = trackName
    view.offset = 0
    local row = RowFor(trackName)
    local still = row and row.still or 0
    local build = view.state and view.state.build or 0
    view.lines = trackName and AU.BuildSourceList(trackName, still, build) or {}
    UI.MarkChosen(ui.tierButtons, trackName, "track", ui.tierHolder)
    if row then
        ui.sourcesTitle:SetText(("Where to get %s: %d still to earn"):format(row.crestName, row.still))
    else
        ui.sourcesTitle:SetText("Where to get them")
    end
    DrawSourceList()
end
AU.SelectTier = SelectTier

-- Reads the game again and redraws the whole page. Keeps the chosen tier
-- when it still exists, otherwise picks the default tier.
local function Redraw()
    if not ui.tableRows then return end
    local state = AU.BuildLiveState()
    view.state = state
    local season = AU.Season()

    local current, projected = AU.ComputeAverageIlvls(state.ledger)
    if not state.available then
        ui.ilvlLine:SetText(state.reason or "")
    elseif current then
        ui.ilvlLine:SetText(("Average item level: |cffffffff%.1f|r now, |cff33ffcc%.1f|r once everything is upgraded."):format(current, projected))
    else
        ui.ilvlLine:SetText("Average item level: not known yet.")
    end

    for i, r in ipairs(ui.tableRows) do
        local row = state.rows[i]
        r.data = row
        if row then
            r:Show()
            local ok = row.icon and pcall(r.icon.SetTexture, r.icon, row.icon)
            if not ok then r.icon:SetTexture("Interface\\Icons\\INV_Misc_QuestionMark") end
            r.name:SetText(row.crestName)
            r.needed:SetText(tostring(row.needed))
            if row.discounted and row.needed > 0 then
                r.needed:SetTextColor(0.4, 1, 0.4)
            else
                r.needed:SetTextColor(1, 1, 1)
            end
            r.have:SetText(NumText(row.have))
            r.still:SetText(tostring(row.still))
            if row.still > 0 then r.still:SetTextColor(1, 0.82, 0) else r.still:SetTextColor(0.6, 0.6, 0.6) end
            r.canEarn:SetText(NumText(row.canEarn))
        else
            r:Hide()
        end
    end

    -- Rows and tier buttons beyond the season's tracks are hidden. The
    -- frozen line sits under the last row in use, and the tier buttons
    -- share the page width.
    local count = math.min(#season.trackOrder, MAX_TIERS)
    ui.frozenLine:ClearAllPoints()
    ui.frozenLine:SetPoint("TOPLEFT", ui.tableFrame, "TOPLEFT", 0, -(count + 1) * ROW_HEIGHT - 4)
    local width = count > 0 and math.floor((PAGE_WIDTH - TIER_BUTTON_GAP * (count - 1)) / count) or TIER_BUTTON_WIDTH
    for i, btn in ipairs(ui.tierButtons) do
        local trackName = season.trackOrder[i]
        btn.track = trackName
        btn:SetWidth(math.min(width, TIER_BUTTON_WIDTH))
        if trackName then
            btn:SetText(trackName)
            btn:Show()
        else
            btn:Hide()
        end
    end

    local frozen = state.ledger.frozen
    if #frozen > 0 then
        local parts = {}
        for _, f in ipairs(frozen) do
            parts[#parts + 1] = f.currentIlvl and ("%s (%d)"):format(f.slotName, f.currentIlvl) or f.slotName
        end
        ui.frozenLine:SetText("From an earlier season, cannot be upgraded: " .. table.concat(parts, ", ") .. ".")
    else
        ui.frozenLine:SetText("")
    end

    ui.bagCheck:Refresh()
    ui.finderCheck:Refresh()
    ui.footNote:SetText(((season.estimateNote or "") .. " " .. (season.capNote or "")):gsub("^%s+", ""))

    -- The source list shows as many lines as fit above the foot note, so
    -- a long line about earlier-season gear never pushes it into the note.
    local listTop, noteTop = ui.list:GetTop(), ui.footNote:GetTop()
    local visible = VISIBLE_LINES
    if listTop and noteTop then
        visible = math.floor((listTop - noteTop - HINT_ROOM) / LIST_ROW_HEIGHT)
        visible = math.max(MIN_LINES, math.min(VISIBLE_LINES, visible))
    end
    view.visible = visible
    ui.list:SetHeight(LIST_ROW_HEIGHT * visible)

    local keep = view.tier and RowFor(view.tier) and view.tier or AU.DefaultTier(state.rows)
    SelectTier(keep)
end
AU.RedrawTab = Redraw

--------------------------------------------------------------------------
-- Building the page
--------------------------------------------------------------------------

-- Builds one crest table row: a hover area with the icon and five cells.
local function MakeTierRow(parent, index)
    local r = CreateFrame("Button", nil, parent)
    r:SetSize(PAGE_WIDTH, ROW_HEIGHT)
    r:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -index * ROW_HEIGHT)
    local wash = r:CreateTexture(nil, "HIGHLIGHT")
    UI.GradTex(wash, 0.16, 0.02)
    wash:SetAllPoints(r)
    local icon = r:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", r, "LEFT", 0, 0)
    r.icon = icon
    r.name = Cell(r, 21, COLUMNS[1][3] - 21, -4)
    r.needed = Cell(r, COLUMNS[2][2], COLUMNS[2][3], -4)
    r.have = Cell(r, COLUMNS[3][2], COLUMNS[3][3], -4)
    r.still = Cell(r, COLUMNS[4][2], COLUMNS[4][3], -4)
    r.canEarn = Cell(r, COLUMNS[5][2], COLUMNS[5][3], -4)
    r:SetScript("OnEnter", function(self) ShowTierTooltip(self, self.data) end)
    r:SetScript("OnLeave", HideTooltip)
    return r
end

-- Builds one source list line with its three cells.
local function MakeListRow(parent, index)
    local r = CreateFrame("Frame", nil, parent)
    r:SetSize(PAGE_WIDTH - UI.SCROLL_BAR_ROOM, LIST_ROW_HEIGHT)
    r:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * LIST_ROW_HEIGHT)
    r:EnableMouse(true)
    r.name = Cell(r, LIST_COLUMNS[1][2], LIST_COLUMNS[1][3], -1)
    r.amount = Cell(r, LIST_COLUMNS[2][2], LIST_COLUMNS[2][3], -1)
    r.runs = Cell(r, LIST_COLUMNS[3][2], LIST_COLUMNS[3][3], -1)
    r:SetScript("OnEnter", function(self) ShowSourceTooltip(self, self.line) end)
    r:SetScript("OnLeave", HideTooltip)
    r:EnableMouseWheel(true)
    r:SetScript("OnMouseWheel", function(_, delta) ScrollSources(delta > 0 and -1 or 1) end)
    return r
end

-- Builds the page's widgets once. Every part is anchored under the one
-- above it, so a longer text pushes the rest down instead of overlapping.
local function BuildPage(page)
    local heading = UI.Heading(page, "Crest Quest")

    -- The bag scan checkbox sits at the top right, its label ending at
    -- the page's right edge.
    ui.bagCheck = UI.Check(page, "Include soulbound gear in bags",
        function() return AU.db and AU.db.bagScanEnabled and true or false end,
        function(on) AU.SetBagScan(on) end)
    local labelWidth = ui.bagCheck.label:GetStringWidth() or 180
    ui.bagCheck:SetPoint("TOPLEFT", page, "TOPLEFT", PAGE_WIDTH - 22 - math.ceil(labelWidth), -2)

    UI.Tooltip(ui.bagCheck, "Include soulbound gear in bags", "Counts the upgrades left on soulbound gear in your bags too, not only on what you wear.")

    -- The Group Finder Reward Info checkbox sits just left of it.
    ui.finderCheck = UI.Check(page, "Reward Info in Group Finder",
        function() return AU.FinderInfoEnabled() end,
        function(on) AU.SetFinderInfo(on) end)
    local finderWidth = ui.finderCheck.label:GetStringWidth() or 160
    ui.finderCheck:SetPoint("TOPLEFT", page, "TOPLEFT",
        PAGE_WIDTH - 22 - math.ceil(labelWidth) - 18 - 22 - math.ceil(finderWidth), -2)

    UI.Tooltip(ui.finderCheck, "Reward Info in Group Finder", "Adds a Reward Info label to the Group Finder. Point at it to see what each dungeon difficulty gives.")

    ui.ilvlLine = UI.Text(page, heading, "", PAGE_WIDTH, -10)

    -- Crest table: a heading row and one row per crest tier.
    local tableFrame = CreateFrame("Frame", nil, page)
    tableFrame:SetPoint("TOPLEFT", ui.ilvlLine, "BOTTOMLEFT", 0, -10)
    tableFrame:SetSize(PAGE_WIDTH, (MAX_TIERS + 1) * ROW_HEIGHT)
    for _, col in ipairs(COLUMNS) do
        local fs = Cell(tableFrame, col[2], col[3], -4)
        fs:SetTextColor(unpack(UI.MUTED))
        fs:SetText(col[1])
    end
    ui.tableRows = {}
    for i = 1, MAX_TIERS do
        ui.tableRows[i] = MakeTierRow(tableFrame, i)
    end
    ui.tableFrame = tableFrame

    -- Redraw anchors this line under the last crest row in use.
    ui.frozenLine = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.frozenLine:SetPoint("TOPLEFT", tableFrame, "BOTTOMLEFT", 0, -4)
    ui.frozenLine:SetWidth(PAGE_WIDTH)
    ui.frozenLine:SetJustifyH("LEFT")
    ui.frozenLine:SetTextColor(1, 0.6, 0.3)

    -- Where to get them.
    ui.sourcesTitle = UI.Section(page, ui.frozenLine, "Where to get them", PAGE_WIDTH, -12)

    ui.tierHolder = CreateFrame("Frame", nil, page)
    ui.tierHolder:SetSize(PAGE_WIDTH, 20)
    ui.tierHolder:SetPoint("TOPLEFT", ui.sourcesTitle, "BOTTOMLEFT", 0, UI.SECTION_GAP)
    ui.tierButtons = {}
    for i = 1, MAX_TIERS do
        local btn = UI.Button(ui.tierHolder, TIER_BUTTON_WIDTH, 20, "")
        if i == 1 then
            btn:SetPoint("TOPLEFT", ui.tierHolder, "TOPLEFT", 0, 0)
        else
            btn:SetPoint("TOPLEFT", ui.tierButtons[i - 1], "TOPRIGHT", TIER_BUTTON_GAP, 0)
        end
        btn:SetScript("OnClick", function(self) SelectTier(self.track) end)
        ui.tierButtons[i] = btn
    end

    local listHeader = CreateFrame("Frame", nil, page)
    listHeader:SetPoint("TOPLEFT", ui.tierButtons[1], "BOTTOMLEFT", 0, -10)
    listHeader:SetSize(PAGE_WIDTH, LIST_ROW_HEIGHT)
    for _, col in ipairs(LIST_COLUMNS) do
        local fs = Cell(listHeader, col[2], col[3], -1)
        fs:SetTextColor(unpack(UI.MUTED))
        fs:SetText(col[1])
    end

    local list = CreateFrame("Frame", nil, page)
    list:SetPoint("TOPLEFT", listHeader, "BOTTOMLEFT", 0, -2)
    list:SetSize(PAGE_WIDTH, LIST_ROW_HEIGHT * VISIBLE_LINES)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta) ScrollSources(delta > 0 and -1 or 1) end)
    ui.list = list
    ui.listRows = {}
    for i = 1, VISIBLE_LINES do
        ui.listRows[i] = MakeListRow(list, i)
    end
    ui.scrollBar = UI.ScrollBar(list, function(offset)
        view.offset = offset
        DrawSourceList()
    end)

    ui.scrollHint = page:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.scrollHint:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -4)
    ui.scrollHint:SetWidth(PAGE_WIDTH)
    ui.scrollHint:SetJustifyH("LEFT")

    ui.footNote = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.footNote:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 2)
    ui.footNote:SetWidth(PAGE_WIDTH)
    ui.footNote:SetJustifyH("LEFT")
    ui.footNote:SetTextColor(unpack(UI.MUTED))

    -- Core.lua calls this when gear, currency or bags change; the page is
    -- redrawn only while it is on screen.
    ui.page = page
    AU.onDataChanged = function()
        if ui.page and ui.page:IsVisible() then Redraw() end
    end
end

-- Returns the tab's widgets and what it last drew (empty until built).
function AU.GetTabParts()
    return ui, view
end

--------------------------------------------------------------------------
-- Tab registration
--------------------------------------------------------------------------

NK:RegisterTab("crest", {
    build = BuildPage,
    onShow = function()
        Redraw()
    end,
})
