-- NyxKnacks/Modules/Demystify/Tab.lua
-- Last updated: December 28, 2026 11:06pm Pacific
--
-- The Demystify tab of the NyxKnacks window: the setting that opens the
-- copy box by itself on a new error, the error history newest first (a
-- click on an entry opens it in the copy box), and buttons that open the
-- most recent error and clear the history after a confirmation.

local _, NK = ...
local AL = NK:Module("demystify")
local UI = NK.UI

--------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------

local PAGE_WIDTH = NK.PAGE_WIDTH
local ROW_HEIGHT = 22
local VISIBLE_ROWS = 13
-- Longest error text before it is cut short with "...", and how long a
-- list row's whole text can be.
local SHORT_LENGTH = 70
local ROW_LENGTH = 96

AL.VISIBLE_ROWS = VISIBLE_ROWS

--------------------------------------------------------------------------
-- Page state
-- page: the tab page, nil until the tab is first shown.
-- ui: the widgets the refresh code updates.
-- rows: the VISIBLE_ROWS row buttons, reused as the list scrolls.
-- scrollOffset: how many entries are scrolled past at the top.
--------------------------------------------------------------------------

local page
local ui = {}
local rows = {}
local scrollOffset = 0

-- Returns the error text without its leading "path/file.lua:line: " part,
-- cut to SHORT_LENGTH characters.
local function ShortMessage(raw, maxLength)
    local limit = maxLength or SHORT_LENGTH
    local body = tostring(raw or ""):gsub("^.-%.lua:%d+:%s*", "")
    if #body > limit then
        body = body:sub(1, limit - 3) .. "..."
    end
    return body
end
AL.ShortMessage = ShortMessage

-- Returns the history entries newest first.
local function NewestFirst()
    local list = {}
    local history = NyxKnacksDemystifyDB and NyxKnacksDemystifyDB.history
    if type(history) ~= "table" then return list end
    for i = #history, 1, -1 do
        list[#list + 1] = history[i]
    end
    return list
end

--------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------

-- Redraws the checkbox and the visible rows of the history. Does nothing
-- until the page is built or while it is hidden; showing the tab redraws
-- it.
local function RefreshTab()
    if not page or not page:IsShown() then return end

    ui.autoShowCheck:Refresh()
    if ui.noticeCheck then ui.noticeCheck:Refresh() end
    if ui.quietCheck then ui.quietCheck:Refresh() end

    local entries = NewestFirst()
    local maxOffset = math.max(0, #entries - VISIBLE_ROWS)
    if scrollOffset > maxOffset then scrollOffset = maxOffset end
    if scrollOffset < 0 then scrollOffset = 0 end

    for i = 1, VISIBLE_ROWS do
        local row = rows[i]
        local entry = entries[scrollOffset + i]
        if entry then
            row.entry = entry
            local times = (entry.count or 1) > 1 and ("|cffff8080x%d|r  "):format(entry.count) or ""
            local when = entry.date and (entry.date .. " " .. tostring(entry.time or "")) or tostring(entry.time or "")
            local source = tostring(entry.addon or entry.file or "?")
            -- The date, count and source take room from the message, so the
            -- whole row fits on one line.
            local room = ROW_LENGTH - #source - (entry.date and 7 or 0) - ((entry.count or 1) > 1 and 5 or 0)
            row.text:SetText(("|cff888888%s|r  |cffffcc00%s|r  %s%s"):format(when, source, times, ShortMessage(entry.raw, math.max(20, room))))
            row:Show()
        else
            row.entry = nil
            row:Hide()
        end
    end

    ui.scrollBar:Update(scrollOffset, VISIBLE_ROWS, #entries)

    if #entries == 0 then
        ui.listNote:SetText("No errors caught yet.")
    elseif #entries > VISIBLE_ROWS then
        ui.listNote:SetText(("Showing %d to %d of %d. Scroll the list with the mouse wheel."):format(scrollOffset + 1, math.min(#entries, scrollOffset + VISIBLE_ROWS), #entries))
    else
        ui.listNote:SetText("")
    end
end
AL.RefreshTab = RefreshTab

-- Scrolls the list by delta entries (positive moves down) and redraws it.
local function ScrollList(delta)
    scrollOffset = scrollOffset + delta
    RefreshTab()
end

--------------------------------------------------------------------------
-- Clearing the history
--------------------------------------------------------------------------

-- Asks for confirmation, then clears the history. Without the game's
-- confirmation window nothing is cleared and a chat line says so.
local function ConfirmClear()
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then
        AL.Print("the confirmation window is not available, so the history was not cleared.")
        return
    end
    StaticPopupDialogs["NYXKNACKS_DEMYSTIFY_CLEAR"] = StaticPopupDialogs["NYXKNACKS_DEMYSTIFY_CLEAR"] or {
        text = "Clear the Demystify error history?",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function() AL.ClearHistory() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("NYXKNACKS_DEMYSTIFY_CLEAR")
end
AL.ConfirmClear = ConfirmClear

--------------------------------------------------------------------------
-- Building the page
--------------------------------------------------------------------------

-- Creates one history row: a full-width button with the time, the addon
-- name and the start of the error. Clicking it opens that error in the
-- copy box with keyboard focus.
local function MakeRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetSize(PAGE_WIDTH - UI.SCROLL_BAR_ROOM, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(row)
    UI.GradTex(highlight, 0.16, 0.02)

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.text:SetPoint("LEFT", row, "LEFT", 4, 0)
    row.text:SetWidth(PAGE_WIDTH - UI.SCROLL_BAR_ROOM - 8)
    row.text:SetJustifyH("LEFT")
    row.text:SetWordWrap(false)

    row:SetScript("OnClick", function(self)
        if self.entry then
            AL.ShowEntry(self.entry, true)
        end
    end)

    row:Hide()
    return row
end

-- Returns true when the copy box opens by itself on a new error.
local function IsAutoShowOn()
    return NyxKnacksDemystifyDB and NyxKnacksDemystifyDB.autoShow and true or false
end

-- Turns the copy box opening by itself on or off.
local function SetAutoShow(on)
    if not NyxKnacksDemystifyDB then AL.InitDB() end
    NyxKnacksDemystifyDB.autoShow = on and true or false
end

-- Returns true when the too many errors notice is on.
local function IsNoticeOn()
    return NyxKnacksDemystifyDB and NyxKnacksDemystifyDB.floodNotice and true or false
end

-- Turns the too many errors notice on or off.
local function SetNotice(on)
    if not NyxKnacksDemystifyDB then AL.InitDB() end
    NyxKnacksDemystifyDB.floodNotice = on and true or false
end

-- Returns true when errors are saved quietly.
local function IsQuietOn()
    return NyxKnacksDemystifyDB and NyxKnacksDemystifyDB.quiet and true or false
end

-- Turns saving quietly on or off.
local function SetQuiet(on)
    if not NyxKnacksDemystifyDB then AL.InitDB() end
    NyxKnacksDemystifyDB.quiet = on and true or false
    AL.quietNoted = false
end

-- Builds the page's widgets once, from top to bottom.
local function BuildPage(p)
    page = p
    if not NyxKnacksDemystifyDB then AL.InitDB() end

    local heading = UI.Heading(p, "Demystify")
    local intro = UI.Text(p, heading, "Explains Lua errors from any addon in plain language in chat, and keeps the last 100. Works alongside BugSack and !BugGrabber.", PAGE_WIDTH)

    ui.autoShowCheck = UI.Check(p, "Open the copy box automatically on a new error", IsAutoShowOn, SetAutoShow)
    ui.autoShowCheck:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -12)

    ui.noticeCheck = UI.Check(p, "Explain it when an addon causes too many errors at once", IsNoticeOn, SetNotice)
    ui.noticeCheck:SetPoint("TOPLEFT", ui.autoShowCheck, "BOTTOMLEFT", 0, -6)

    ui.quietCheck = UI.Check(p, "Save errors quietly (no chat lines or copy box); look through them here later", IsQuietOn, SetQuiet)
    ui.quietCheck:SetPoint("TOPLEFT", ui.noticeCheck, "BOTTOMLEFT", 0, -6)

    ui.lastButton = UI.Button(p, 140, 24, "Open latest error")
    ui.lastButton:SetPoint("TOPLEFT", ui.quietCheck, "BOTTOMLEFT", 0, -12)
    ui.lastButton:SetScript("OnClick", function() AL.ShowLast() end)

    ui.clearButton = UI.Button(p, 140, 24, "Clear history...")
    ui.clearButton:SetPoint("LEFT", ui.lastButton, "RIGHT", 8, 0)
    ui.clearButton:SetScript("OnClick", function() ConfirmClear() end)
    UI.Tooltip(ui.clearButton, "Clear history", "Asks first, then empties the list below.")

    local header = UI.Section(p, ui.lastButton, "Recent errors", PAGE_WIDTH)
    local how = UI.Text(p, header, "Newest first, with how many times each happened. Click one to open it in the copy box.", PAGE_WIDTH, UI.SECTION_GAP)

    local list = CreateFrame("Frame", nil, p)
    list:SetPoint("TOPLEFT", how, "BOTTOMLEFT", 0, -4)
    list:SetSize(PAGE_WIDTH, ROW_HEIGHT * VISIBLE_ROWS)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        ScrollList(delta > 0 and -1 or 1)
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
    ui.listNote:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -4)
end

-- Returns the page (nil until the tab is first shown), its widgets and its
-- rows.
function AL.GetTabParts()
    return page, ui, rows
end

--------------------------------------------------------------------------
-- Tab registration
--------------------------------------------------------------------------

NK:RegisterTab("demystify", {
    build = BuildPage,
    onShow = function()
        RefreshTab()
    end,
})
