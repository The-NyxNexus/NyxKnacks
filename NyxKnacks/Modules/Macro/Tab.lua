-- NyxKnacks/Modules/Macro/Tab.lua
-- Last updated: December 28, 2026 11:06pm Pacific
--
-- The Macro Spell Fix tab of the NyxKnacks window: the on or off setting
-- for this character, a button that checks every bar now, and the list of
-- macros on the bars with what was done for each one.

local _, NK = ...
local MS = NK:Module("macro")
local UI = NK.UI

--------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------

local PAGE_WIDTH = NK.PAGE_WIDTH
local ROW_HEIGHT = 22
local VISIBLE_ROWS = 14
MS.VISIBLE_ROWS = VISIBLE_ROWS

--------------------------------------------------------------------------
-- Page state
-- page: the tab page, nil until the tab is first shown.
-- ui: the widgets the refresh code updates.
-- rows: the VISIBLE_ROWS list rows, reused as the list scrolls.
-- scrollOffset: how many macros are scrolled past at the top.
--------------------------------------------------------------------------

local page
local ui = {}
local rows = {}
local scrollOffset = 0

-- Returns the text of one list row for a found macro.
function MS.RowText(entry)
    local name = tostring(entry.name or "?")
    local count = (entry.buttons or 1) > 1 and (" |cff888888(%d buttons)|r"):format(entry.buttons) or ""
    if entry.result == "fix" then
        return ("|cffffcc00%s|r%s: %s, not known (darkened, with its tooltip)"):format(name, count, tostring(entry.spell and entry.spell.name or "?"))
    elseif entry.result == "known" then
        return ("|cffffcc00%s|r%s: |cff888888%s, known (left to the game)|r"):format(name, count, tostring(entry.spell and entry.spell.name or "?"))
    end
    return ("|cffffcc00%s|r%s: |cffff8080no spell found (left as it is)|r"):format(name, count)
end

--------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------

-- Redraws the checkbox and the visible rows. Does nothing until the page
-- is built or while it is hidden; showing the tab redraws it.
local function RefreshTab()
    if not page or not page:IsShown() then return end
    ui.onCheck:Refresh()

    local found = MS.IsOn() and MS.found or {}
    local maxOffset = math.max(0, #found - VISIBLE_ROWS)
    if scrollOffset > maxOffset then scrollOffset = maxOffset end
    if scrollOffset < 0 then scrollOffset = 0 end

    for i = 1, VISIBLE_ROWS do
        local row = rows[i]
        local entry = found[scrollOffset + i]
        if entry then
            row.text:SetText(MS.RowText(entry))
            row:Show()
        else
            row:Hide()
        end
    end

    ui.scrollBar:Update(scrollOffset, VISIBLE_ROWS, #found)

    if not MS.IsOn() then
        ui.listNote:SetText("The fix is off for this character.")
    elseif #found == 0 then
        ui.listNote:SetText("No macros found on your action bars.")
    elseif #found > VISIBLE_ROWS then
        ui.listNote:SetText(("Showing %d to %d of %d. Scroll the list with the mouse wheel."):format(scrollOffset + 1, math.min(#found, scrollOffset + VISIBLE_ROWS), #found))
    else
        ui.listNote:SetText("")
    end
end
MS.RefreshTab = RefreshTab

--------------------------------------------------------------------------
-- Building the page
--------------------------------------------------------------------------

-- Creates one list row: a line of text across the page.
local function MakeRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(PAGE_WIDTH - UI.SCROLL_BAR_ROOM, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row, "LEFT", 0, 0)
    row.text:SetWidth(PAGE_WIDTH - UI.SCROLL_BAR_ROOM)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)
    row:Hide()
    return row
end

-- Builds the page's widgets once, from top to bottom.
local function BuildPage(p)
    page = p
    MS.InitDB()

    local heading = UI.Heading(p, "Macro Spell Fix")
    local intro = UI.Text(p, heading, "A macro for a spell you don't know shows that spell's icon, darkened, and the spell's tooltip, like a plain spell button. Macros for spells you know are left to the game.", PAGE_WIDTH)

    ui.onCheck = UI.Check(p, "On for this character", MS.IsOn, MS.SetOn)
    ui.onCheck:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -12)

    ui.rescanButton = UI.Button(p, 140, 24, "Check bars now")
    ui.rescanButton:SetPoint("TOPLEFT", ui.onCheck, "BOTTOMLEFT", 0, -12)
    ui.rescanButton:SetScript("OnClick", function() MS.RequestRescan() end)
    UI.Tooltip(ui.rescanButton, "Check bars now", "Reads every macro on your action bars again.")

    local header = UI.Section(p, ui.rescanButton, "Macros on your action bars", PAGE_WIDTH)

    local list = CreateFrame("Frame", nil, p)
    list:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, UI.SECTION_GAP + 4)
    list:SetSize(PAGE_WIDTH, ROW_HEIGHT * VISIBLE_ROWS)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        scrollOffset = scrollOffset + (delta > 0 and -1 or 1)
        RefreshTab()
    end)
    ui.list = list
    for i = 1, VISIBLE_ROWS do
        rows[i] = MakeRow(list, i)
    end
    ui.scrollBar = UI.ScrollBar(list, function(offset)
        scrollOffset = offset
        RefreshTab()
    end)

    ui.listNote = UI.Label(p, "", nil, UI.MUTED, PAGE_WIDTH)
    ui.listNote:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -6)
end

-- Returns the page (nil until the tab is first shown), its widgets and its
-- rows.
function MS.GetTabParts()
    return page, ui, rows
end

--------------------------------------------------------------------------
-- Tab registration
--------------------------------------------------------------------------

NK:RegisterTab("macro", {
    build = BuildPage,
    onShow = function()
        MS.RequestRescan()
        RefreshTab()
    end,
})
