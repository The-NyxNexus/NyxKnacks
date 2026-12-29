-- NyxKnacks/Modules/Talent/Tab.lua
-- Last updated: December 28, 2026 11:06pm Pacific
--
-- The Talent Alert tab of the NyxKnacks window. Three tabs under the
-- heading switch between three views. The Watch list view: a box to add a
-- spell ID with an optional label, the middle-click and reminder settings
-- with a line on when reminders come, the watch list with each spell's
-- icon, label and status, a button per row that picks whether it warns
-- when the spell is in the build or missing, a remove button per row, and
-- a Check now button. The Alert view: where warnings show, the mute in
-- force, a sample button and the Appearance section for the banner in
-- Banner.lua. The Ready check view: the on/off box, lock, sample and reset
-- buttons and the Appearance section for the ready check reminder in
-- Ready.lua. The page is built the first time the tab is shown.

local _, NK = ...
local AS = NK:Module("talent")
local UI = NK.UI

--------------------------------------------------------------------------
-- Layout and colors
--------------------------------------------------------------------------

local PAGE_WIDTH = NK.PAGE_WIDTH
local ROW_WIDTH = PAGE_WIDTH - UI.SCROLL_BAR_ROOM
local ROW_HEIGHT = 30
local ICON_SIZE = 24
local VISIBLE_ROWS = 9
-- Height of the two columns of settings on the Alert and Ready check views.
local COLUMN_HEIGHT = 190
local QUESTION_MARK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"

AS.VISIBLE_ROWS = VISIBLE_ROWS

local COLOR_GREEN = { 0.3, 1.0, 0.3 }
local COLOR_GREY = { 0.6, 0.6, 0.6 }
local COLOR_RED = { 1.0, 0.3, 0.3 }
local COLOR_YELLOW = { 1.0, 0.85, 0.2 }
local COLOR_WHITE = { 1.0, 1.0, 1.0 }

--------------------------------------------------------------------------
-- Page state
-- page: the tab page, nil until the tab is first shown.
-- ui: the widgets the refresh code updates.
-- rows: the VISIBLE_ROWS row frames, reused as the list scrolls.
-- scrollOffset: how many list entries are scrolled past at the top.
--------------------------------------------------------------------------

local page
local ui = {}
local rows = {}
local scrollOffset = 0

-- Sets a font string's text and color.
local function SetColoredText(fs, text, color)
    fs:SetText(text)
    fs:SetTextColor(color[1], color[2], color[3])
end

-- Returns the spell's icon from C_Spell.GetSpellTexture, or a question
-- mark icon when the game has none.
local function SpellIcon(spellID)
    if C_Spell and type(C_Spell.GetSpellTexture) == "function" then
        local ok, icon = pcall(C_Spell.GetSpellTexture, spellID)
        if ok and icon then return icon end
    end
    return QUESTION_MARK_ICON
end

-- Shows a feedback line under the Add row.
local function SetMessage(text, color)
    if ui.message then SetColoredText(ui.message, text, color) end
end
AS.SetWindowMessage = SetMessage

--------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------

-- Redraws the checkbox and the visible rows of the watch list. Does
-- nothing until the page is built or while it is hidden; showing the tab
-- redraws it.
local function RefreshWindow()
    if not page or not NyxKnacksTalentDB or not page:IsShown() then return end
    if ui.view == "alert" and AS.RefreshAlertTab then AS.RefreshAlertTab() end

    if ui.clickAddCheck then
        ui.clickAddCheck:Refresh()
        ui.remindCheck:Refresh()
    end

    local ids = AS.SortedIDs()
    local maxOffset = math.max(0, #ids - VISIBLE_ROWS)
    if scrollOffset > maxOffset then scrollOffset = maxOffset end
    if scrollOffset < 0 then scrollOffset = 0 end

    for i = 1, VISIBLE_ROWS do
        local row = rows[i]
        local spellID = ids[scrollOffset + i]
        if spellID then
            row.spellID = spellID
            row.icon:SetTexture(SpellIcon(spellID))
            row.nameText:SetText(("%s (%d)"):format(AS.SpellName(spellID), spellID))
            row.labelText:SetText(NyxKnacksTalentDB.watchList[spellID] or "")
            local missing = AS.WarnsWhenMissing(spellID)
            row.modeButton:SetText(missing and "Warn if missing" or "Warn if in build")
            if AS.IsWatchedSpellKnown(spellID) then
                SetColoredText(row.statusText, "in your build", COLOR_GREEN)
            else
                SetColoredText(row.statusText, "not in your build", missing and COLOR_RED or COLOR_GREY)
            end
            row:Show()
        else
            row.spellID = nil
            row:Hide()
        end
    end

    ui.scrollBar:Update(scrollOffset, VISIBLE_ROWS, #ids)

    if #ids == 0 then
        ui.listNote:SetText("The watch list is empty. Type a spell ID above and click Add, or middle-click a talent in the game's talent window.")
    elseif #ids > VISIBLE_ROWS then
        ui.listNote:SetText(("Showing %d to %d of %d. Scroll the list with the mouse wheel."):format(scrollOffset + 1, math.min(#ids, scrollOffset + VISIBLE_ROWS), #ids))
    else
        ui.listNote:SetText("")
    end
end
AS.RefreshWindow = RefreshWindow

-- Scrolls the list by delta entries (positive moves down) and redraws it.
local function ScrollList(delta)
    scrollOffset = scrollOffset + delta
    RefreshWindow()
end
AS.ScrollWindowList = ScrollList

--------------------------------------------------------------------------
-- Adding from the edit boxes
--------------------------------------------------------------------------

-- Shows the spell's name, or a red note, while a spell ID is typed.
local function PreviewTypedID()
    local text = strtrim(ui.idBox:GetText() or "")
    if text == "" then
        SetMessage("", COLOR_WHITE)
        return
    end
    local spellID = text:match("^%d+$") and tonumber(text)
    if not spellID or spellID <= 0 then
        SetMessage("Spell ID must be a positive whole number.", COLOR_RED)
        return
    end
    local name = AS.LookupSpellName(spellID)
    if name then
        SetMessage(name, COLOR_WHITE)
    else
        SetMessage("No spell found with that ID", COLOR_RED)
    end
end

-- Adds the typed spell ID with the typed label. An ID the game does not
-- recognize is added when it is a positive whole number, with a yellow
-- note. Empty or non-numeric input shows a red message and adds nothing.
local function AddFromBoxes()
    if not NyxKnacksTalentDB then AS.InitDB() end
    local text = strtrim(ui.idBox:GetText() or "")
    if text == "" then
        SetMessage("Type a spell ID first.", COLOR_RED)
        return
    end
    local spellID = text:match("^%d+$") and tonumber(text)
    if not spellID or spellID <= 0 then
        SetMessage("Spell ID must be a positive whole number.", COLOR_RED)
        return
    end

    local label = strtrim(ui.labelBox:GetText() or "")
    local wasNew = AS.AddWatch(spellID, label)
    ui.idBox:SetText("")
    ui.labelBox:SetText("")
    ui.idBox:ClearFocus()
    ui.labelBox:ClearFocus()

    local name = AS.LookupSpellName(spellID)
    if not name then
        SetMessage(("Added spell %d. Its name could not be found."):format(spellID), COLOR_YELLOW)
    elseif wasNew then
        SetMessage(("Now watching %s (%d)."):format(name, spellID), COLOR_GREEN)
    else
        SetMessage(("Already watching %s (%d). Label updated."):format(name, spellID), COLOR_GREEN)
    end
    AS.RunCheck()
end
AS.AddFromWindow = AddFromBoxes

--------------------------------------------------------------------------
-- Building the page
--------------------------------------------------------------------------

-- Creates a flat single-line edit box with a caption to its left. The
-- caption sits at x, y from the page's top left corner.
local function MakeEditBox(parent, caption, width, x, y)
    local label = UI.At(UI.Label(parent, caption, nil, UI.LABEL), parent, x, y - 4)
    local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    box:SetSize(width, 20)
    box:SetPoint("LEFT", label, "RIGHT", 8, 0)
    UI.Flat(box, UI.FIELD_BG, UI.FIELD_BORDER)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetTextInsets(6, 6, 0, 0)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function() AddFromBoxes() end)
    return box
end

-- Creates one list row: icon, name and ID, label, status, the warn-when
-- button and an x button that removes that spell.
local function MakeRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(ROW_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)

    row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.nameText:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
    row.nameText:SetWidth(330)
    row.nameText:SetJustifyH("LEFT")

    row.labelText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.labelText:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 0)
    row.labelText:SetWidth(330)
    row.labelText:SetJustifyH("LEFT")

    row.removeButton = UI.Button(row, 20, 20, "x")
    row.removeButton:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row.removeButton:SetScript("OnClick", function()
        if row.spellID then
            local spellID = row.spellID
            AS.RemoveWatch(spellID)
            SetMessage(("Stopped watching %s (%d)."):format(AS.SpellName(spellID), spellID), COLOR_WHITE)
        end
    end)

    -- Picks whether the spell warns when it is in the build or when it is
    -- missing (a talent that is always wanted).
    row.modeButton = UI.Button(row, 120, 20, "Warn if in build")
    row.modeButton:SetPoint("RIGHT", row.removeButton, "LEFT", -6, 0)
    row.modeButton:SetScript("OnClick", function()
        if row.spellID then
            local spellID = row.spellID
            local missing = not AS.WarnsWhenMissing(spellID)
            AS.SetWarnWhenMissing(spellID, missing)
            SetMessage(("%s (%d) now warns %s."):format(AS.SpellName(spellID), spellID,
                missing and "when it is missing from your build" or "when it is in your build"), COLOR_WHITE)
            AS.RunCheck()
        end
    end)

    UI.Tooltip(row.removeButton, "Stop watching", "Takes this talent off the list.")
    UI.Tooltip(row.modeButton, "When to warn", "Click to switch: warn when this talent is in your build, or when it is missing (for one you always want).")

    row.statusText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.statusText:SetPoint("RIGHT", row.modeButton, "LEFT", -8, 0)
    row.statusText:SetJustifyH("RIGHT")

    row:Hide()
    return row
end

-- The views in the order of their tabs.
local VIEWS = { "watch", "alert", "ready" }

-- Builds the page's widgets once, from top to bottom.
local function BuildPage(p)
    page = p
    if not NyxKnacksTalentDB then AS.InitDB() end

    local heading = UI.Heading(p, "Talent Alert")

    -- Three views share the page, one tab each.
    ui.tabs = UI.SubTabs(p, { "Watch list", "Alert", "Ready check" },
        function(i) AS.ShowTalentView(VIEWS[i]) end, PAGE_WIDTH)
    ui.tabs:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -10)
    ui.watchViewButton, ui.alertViewButton, ui.readyViewButton = ui.tabs.buttons[1], ui.tabs.buttons[2], ui.tabs.buttons[3]

    local w = CreateFrame("Frame", nil, p)
    w:SetAllPoints(p)
    ui.watchView = w
    ui.alertView = CreateFrame("Frame", nil, p)
    ui.alertView:SetAllPoints(p)
    ui.alertView:Hide()
    ui.readyView = CreateFrame("Frame", nil, p)
    ui.readyView:SetAllPoints(p)
    ui.readyView:Hide()

    local intro = UI.Text(w, ui.tabs, "Warns with a banner and a chat line when a watched talent is in your build, or when one you always want is missing. Middle-click a talent in the game's talent window to watch it.", PAGE_WIDTH, -12)

    -- The settings under the text, placed from the top of this frame.
    local add = CreateFrame("Frame", nil, w)
    add:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -12)
    add:SetSize(PAGE_WIDTH, 100)

    -- Add row: spell ID, optional label and the Add button.
    ui.idBox = MakeEditBox(add, "Spell ID", 80, 0, 0)
    if ui.idBox.SetNumeric then ui.idBox:SetNumeric(true) end
    ui.idBox:SetMaxLetters(10)
    ui.idBox:SetScript("OnTextChanged", function() PreviewTypedID() end)
    ui.labelBox = MakeEditBox(add, "Label", 260, 156, 0)

    ui.addButton = UI.At(UI.Button(add, 60, 20, "Add"), add, 470, 0)
    ui.addButton:SetScript("OnClick", function() AddFromBoxes() end)
    UI.Tooltip(ui.addButton, "Add", "Watches the talent with this spell ID. The label is optional: your own note on why you watch it.")

    ui.message = UI.At(UI.Label(add, "", nil, nil, PAGE_WIDTH), add, 0, -28)

    -- Middle-click and reminder settings side by side, with a line under
    -- them on when reminders come.
    ui.clickAddCheck = UI.Check(add, "Middle-click talents to watch them", AS.IsClickAddEnabled, AS.SetClickAdd)
    UI.At(ui.clickAddCheck, add, 0, -48)
    ui.remindCheck = UI.Check(add, "Remind me in dungeons and raids", AS.IsRemindEnabled, AS.SetRemind)
    UI.At(ui.remindCheck, add, 300, -48)
    ui.remindNote = UI.At(UI.Label(add, "Reminders come when you enter a dungeon or raid, at each ready check and after each boss fight. In combat they wait until it ends.", nil, UI.MUTED, PAGE_WIDTH), add, 0, -72)

    -- Watch list: VISIBLE_ROWS rows, scrolled with the mouse wheel.
    local header = UI.Section(w, add, "Watched talents", PAGE_WIDTH, -14)

    local list = CreateFrame("Frame", nil, w)
    list:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, UI.SECTION_GAP + 4)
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
        RefreshWindow()
    end)

    ui.listNote = UI.Label(w, "", nil, UI.MUTED, PAGE_WIDTH)
    ui.listNote:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 0, -6)

    -- Check now runs a check and reports the result on the message line.
    ui.checkButton = UI.Button(w, 100, 20, "Check now")
    ui.checkButton:SetPoint("BOTTOMRIGHT", header, "BOTTOMLEFT", PAGE_WIDTH, 2)
    UI.Tooltip(ui.checkButton, "Check now", "Checks your build against the list and warns about what it finds.")
    ui.checkButton:SetScript("OnClick", function()
        local knownCount, total = AS.RunCheck()
        SetMessage(("Check done: %d of %d watched spells in your build."):format(knownCount, total), COLOR_WHITE)
    end)

    if AS.BuildAlertView then AS.BuildAlertView(ui.alertView, ui.tabs) end
    if AS.BuildReadyView then AS.BuildReadyView(ui.readyView, ui.tabs) end
    AS.ShowTalentView("watch")
end

--------------------------------------------------------------------------
-- Ready check view
-- Turns the ready check reminder on or off, locks, samples and resets the
-- on-screen line, and holds its Appearance section, laid out like the
-- Feast and Cauldron Timer tab. The line itself is drawn by Ready.lua.
--------------------------------------------------------------------------

-- Returns the Feast and Cauldron Timer's display, which holds the size
-- and font lists.
local function FD()
    return NK:Module("feast").Display
end

-- Switches the page to the "watch", "alert" or "ready" view and marks its
-- tab.
function AS.ShowTalentView(which)
    if not ui.watchView then return end
    if which ~= "alert" and which ~= "ready" then which = "watch" end
    ui.watchView:Hide()
    ui.alertView:Hide()
    ui.readyView:Hide()
    if which == "ready" then
        ui.readyView:Show()
        if AS.RefreshReadyTab then AS.RefreshReadyTab() end
    elseif which == "alert" then
        ui.alertView:Show()
        if AS.RefreshAlertTab then AS.RefreshAlertTab() end
    else
        ui.watchView:Show()
        RefreshWindow()
    end
    for i, view in ipairs(VIEWS) do
        if view == which then ui.tabs:Mark(i) end
    end
    ui.view = which
end

-- Updates the ready check view's checkbox and button labels.
local function RefreshReadyTab()
    local AR = AS.Ready
    if not ui.readyCheck or not AR then return end
    local db = AR.db or AR.InitDB()
    ui.readyCheck:Refresh()
    ui.readyLock:SetText(db.locked and "Unlock line" or "Lock line")
    ui.readySample:SetText(AR.sample and "Close sample" or "Show sample")
    ui.readyNow:SetText("Right now it would say: " .. AR.LineText())
end
AS.RefreshReadyTab = RefreshReadyTab

-- Updates the ready check view's Appearance section and its sample line.
local function RefreshReadyAppearance()
    local AR = AS.Ready
    if not ui.readyAppearance or not AR then return end
    if AR.look.version == 0 then AR.ApplyLook() end
    ui.readyAppearance:Refresh()
    AR.FillRow(ui.readySampleRow, AR.LineText(), AR.LineIcon())
end

-- Builds the ready check view's widgets once: the preview, then what is on
-- screen at the left and the appearance at the right.
function AS.BuildReadyView(r, top)
    local AR = AS.Ready
    if not AR then return end
    AR.InitDB()
    local intro = UI.Text(r, top, "When a ready check starts, shows the name of the talent loadout you are using, so you can switch before the pull. Click its x to close it. It also closes when combat starts or after a minute.", PAGE_WIDTH, -12)

    -- The sample's x does nothing; the on-screen line has the working one.
    local preview = UI.PreviewPanel(r, intro, PAGE_WIDTH, FD().LineHeight("large", "large", true))
    ui.readySampleRow = AR.CreateRow(preview, nil)
    ui.readySampleRow:SetPoint("LEFT", preview, "LEFT", 14, 0)

    local left, right, colW = UI.Columns(r, preview, PAGE_WIDTH, COLUMN_HEIGHT)
    UI.ColumnSection(left, "On your screen", colW)
    ui.readyCheck = UI.At(UI.Check(left, "Show my talent loadout at ready checks",
        function() return AR.db and AR.db.enabled end,
        function(on) AR.SetEnabled(on) end), left, 0, -28)
    ui.readyLock = UI.At(UI.Button(left, 150, 24, "Unlock line"), left, 0, -54)
    ui.readyLock:SetScript("OnClick", function() AR.SetLocked(not AR.db.locked) end)
    UI.Tooltip(ui.readyLock, "Lock or unlock the line", "Unlocked, the line can be dragged anywhere.")
    ui.readySample = UI.At(UI.Button(left, 150, 24, "Show sample"), left, 158, -54)
    ui.readySample:SetScript("OnClick", function() AR.ToggleSample() end)
    UI.Tooltip(ui.readySample, "Sample", "Shows the line on your screen now, so you have something to place.")
    ui.readyReset = UI.At(UI.Button(left, 150, 24, "Reset position..."), left, 0, -84)
    ui.readyReset:SetScript("OnClick", function() AR.ConfirmReset() end)
    UI.Tooltip(ui.readyReset, "Reset position", "Asks first, then moves the line back.")
    local moveText = UI.At(UI.Label(left, "Unlock, drag the line, then lock it. Hold Shift to drag it without unlocking.", nil, UI.LABEL, colW), left, 0, -118)
    ui.readyNow = UI.Text(left, moveText, "", colW, -8)
    ui.readyNow:SetTextColor(unpack(UI.GOLD))

    ui.readyAppearance = UI.AppearanceSettings(right, colW, FD(),
        function() return AR.look end,
        function() return AR.db and AR.db.showIcons ~= false end,
        AR.SetTextSize, function(name) AR.SetFont(name) end, function(on) AR.SetShowIcons(on) end, AR.SetIconSize)
    ui.readySizeButtons, ui.readyIconSizeButtons = ui.readyAppearance.textSize.byValue, ui.readyAppearance.iconSize.byValue
    ui.readyFontMenu, ui.readyIconsCheck = ui.readyAppearance.font, ui.readyAppearance.icons

    AR.RefreshTab = RefreshReadyTab
    AR.RefreshAppearanceTab = RefreshReadyAppearance
    RefreshReadyTab()
    RefreshReadyAppearance()
end

--------------------------------------------------------------------------
-- Alert view
-- Where warnings show, the mute in force with a button that lifts it, a
-- sample button and the Appearance section for the banner in Banner.lua.
--------------------------------------------------------------------------

-- Choices for where warnings show.
local WHERE_CHOICES = {
    { value = "always", text = "Everywhere" },
    { value = "instanced", text = "Only in dungeons, raids and PvP" },
}

-- Updates the Alert view's where menu and mute line.
local function RefreshAlertTab()
    if not ui.whereMenu then return end
    ui.whereMenu:Refresh()
    local mode = AS.MuteMode()
    if mode == "instance" then
        ui.muteStatus:SetText("Muted until you leave this instance.")
    elseif mode == "session" then
        ui.muteStatus:SetText("Muted until you log out or reload.")
    else
        ui.muteStatus:SetText("Not muted. The banner's Mute button quiets Talent Alert for a while.")
    end
    if mode then ui.unmuteButton:Show() else ui.unmuteButton:Hide() end
end
AS.RefreshAlertTab = RefreshAlertTab

-- Updates the Alert view's Appearance section and its sample line.
local function RefreshAlertAppearance()
    local AB = AS.Banner
    if not ui.alertAppearance or not AB then return end
    if AB.look.version == 0 then AB.ApplyLook() end
    ui.alertAppearance:Refresh()
    AB.FillSampleRow(ui.alertSampleRow, AS.SAMPLE_SPELL_ID)
end

-- Builds the Alert view's widgets once: the preview, then where and when
-- it shows at the left and the appearance at the right.
function AS.BuildAlertView(v, top)
    local AB = AS.Banner
    if not AB then return end
    AB.InitDB()
    local intro = UI.Text(v, top, "The warning banner's appearance and where it shows. The banner offers a button to swap a choice node to its other option (in a rested area or with a Tome, out of combat) and a Mute button.", PAGE_WIDTH, -12)

    local preview = UI.PreviewPanel(v, intro, PAGE_WIDTH, FD().LineHeight("large", "large", true))
    ui.alertSampleRow = AB.CreateSampleRow(preview)
    ui.alertSampleRow:SetPoint("LEFT", preview, "LEFT", 14, 0)

    local left, right, colW = UI.Columns(v, preview, PAGE_WIDTH, COLUMN_HEIGHT)
    UI.ColumnSection(left, "On your screen", colW)
    ui.whereMenu = UI.Dropdown(left, 240, WHERE_CHOICES, AS.GetWhere, function(where) AS.SetWhere(where) end)
    UI.Row(left, -28, "Show warnings", ui.whereMenu, 0, 100)
    local whereNote = UI.At(UI.Label(left, "This also decides where the ready check line shows. Reminders still come when you enter an instance.", nil, UI.MUTED, colW), left, 0, -56)
    ui.muteStatus = UI.Text(left, whereNote, "", colW, -10)
    ui.muteStatus:SetTextColor(unpack(UI.GOLD))

    ui.alertSample = UI.Button(left, 150, 24, "Show sample")
    ui.alertSample:SetPoint("TOPLEFT", ui.muteStatus, "BOTTOMLEFT", 0, -12)
    ui.alertSample:SetScript("OnClick", function() AB.ShowSample() end)
    UI.Tooltip(ui.alertSample, "Sample", "Shows a sample warning on your screen for a few seconds.")
    ui.unmuteButton = UI.Button(left, 100, 24, "Unmute")
    ui.unmuteButton:SetPoint("LEFT", ui.alertSample, "RIGHT", 8, 0)
    ui.unmuteButton:SetScript("OnClick", function() AS.Unmute() end)

    ui.alertAppearance = UI.AppearanceSettings(right, colW, FD(),
        function() return AB.look end,
        function() return AB.db and AB.db.showIcons ~= false end,
        AB.SetTextSize, function(name) AB.SetFont(name) end, function(on) AB.SetShowIcons(on) end, AB.SetIconSize)
    ui.alertSizeButtons, ui.alertIconSizeButtons = ui.alertAppearance.textSize.byValue, ui.alertAppearance.iconSize.byValue
    ui.alertFontMenu, ui.alertIconsCheck = ui.alertAppearance.font, ui.alertAppearance.icons

    AB.RefreshTab = RefreshAlertAppearance
    RefreshAlertTab()
    RefreshAlertAppearance()
end

-- Returns the page (nil until the tab is first shown), its widgets and its
-- rows.
function AS.GetWindowParts()
    return page, ui, rows
end

--------------------------------------------------------------------------
-- Tab registration
--------------------------------------------------------------------------

NK:RegisterTab("talent", {
    build = BuildPage,
    onShow = function()
        RefreshWindow()
        if ui.view == "ready" then
            -- Fonts other addons add later show up in the font list.
            if AS.Ready then AS.Ready.LookChanged() end
            RefreshReadyTab()
        elseif ui.view == "alert" then
            if AS.Banner then AS.Banner.LookChanged() end
            RefreshAlertTab()
        end
    end,
})
