-- NyxKnacks/Modules/Talent/Tab.lua
-- Last updated: December 5, 2026 2:08pm Pacific
--
-- The Talent Alert tab of the NyxKnacks window. Three buttons at the top
-- right switch between three views. The Watch list view: a box to add a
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

local PAGE_WIDTH = 600
local ROW_HEIGHT = 28
local ICON_SIZE = 24
local VISIBLE_ROWS = 7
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
    local label = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y - 4)
    label:SetText(caption)

    local box = CreateFrame("EditBox", nil, parent, "BackdropTemplate")
    box:SetSize(width, 20)
    box:SetPoint("LEFT", label, "RIGHT", 8, 0)
    UI.Flat(box, UI.BUTTON_BG, UI.BUTTON_BORDER)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetTextInsets(5, 5, 0, 0)
    box:SetAutoFocus(false)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function() AddFromBoxes() end)
    return box
end

-- Creates one list row: icon, name and ID, label, status, the warn-when
-- button and an x button that removes that spell.
local function MakeRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(PAGE_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, -(index - 1) * ROW_HEIGHT)

    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ICON_SIZE, ICON_SIZE)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)

    row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.nameText:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 6, 0)
    row.nameText:SetWidth(260)
    row.nameText:SetJustifyH("LEFT")

    row.labelText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.labelText:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 6, 0)
    row.labelText:SetWidth(260)
    row.labelText:SetJustifyH("LEFT")

    row.removeButton = UI.Button(row, 20, 18, "x")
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
    row.modeButton = UI.Button(row, 110, 18, "Warn if in build")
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

    row.statusText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.statusText:SetPoint("RIGHT", row.modeButton, "LEFT", -8, 0)
    row.statusText:SetJustifyH("RIGHT")

    row:Hide()
    return row
end

-- Builds the page's widgets once, from top to bottom.
local function BuildPage(p)
    page = p
    if not NyxKnacksTalentDB then AS.InitDB() end

    local heading = UI.Heading(p, "Talent Alert")

    -- Two views share the page: the watch list and the ready check
    -- reminder. The buttons at the top right switch between them.
    local w = CreateFrame("Frame", nil, p)
    w:SetAllPoints(p)
    ui.watchView = w
    ui.alertView = CreateFrame("Frame", nil, p)
    ui.alertView:SetAllPoints(p)
    ui.alertView:Hide()
    ui.readyView = CreateFrame("Frame", nil, p)
    ui.readyView:SetAllPoints(p)
    ui.readyView:Hide()

    ui.readyViewButton = UI.Button(p, 100, 20, "Ready check")
    ui.readyViewButton:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, 0)
    ui.readyViewButton:SetScript("OnClick", function() AS.ShowTalentView("ready") end)
    ui.alertViewButton = UI.Button(p, 100, 20, "Alert")
    ui.alertViewButton:SetPoint("RIGHT", ui.readyViewButton, "LEFT", -4, 0)
    ui.alertViewButton:SetScript("OnClick", function() AS.ShowTalentView("alert") end)
    ui.watchViewButton = UI.Button(p, 100, 20, "Watch list")
    ui.watchViewButton:SetPoint("RIGHT", ui.alertViewButton, "LEFT", -4, 0)
    ui.watchViewButton:SetScript("OnClick", function() AS.ShowTalentView("watch") end)

    UI.Text(w, heading, "Warns with a banner and a chat line when a watched talent is in your build, or when one you always want is missing. Middle-click a talent in the game's talent window to watch it.", PAGE_WIDTH)

    -- Add row: spell ID, optional label and the Add button.
    ui.idBox = MakeEditBox(w, "Spell ID", 80, 0, -58)
    if ui.idBox.SetNumeric then ui.idBox:SetNumeric(true) end
    ui.idBox:SetMaxLetters(10)
    ui.idBox:SetScript("OnTextChanged", function() PreviewTypedID() end)
    ui.labelBox = MakeEditBox(w, "Label", 200, 150, -58)

    ui.addButton = UI.Button(w, 60, 20, "Add")
    ui.addButton:SetPoint("TOPRIGHT", w, "TOPRIGHT", 0, -58)
    ui.addButton:SetScript("OnClick", function() AddFromBoxes() end)

    ui.message = w:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    ui.message:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -84)
    ui.message:SetWidth(PAGE_WIDTH)
    ui.message:SetJustifyH("LEFT")
    ui.message:SetText("")

    -- Middle-click and reminder settings side by side, with a line under
    -- them on when reminders come.
    ui.clickAddCheck = UI.Check(w, "Middle-click talents to watch them", AS.IsClickAddEnabled, AS.SetClickAdd)
    ui.clickAddCheck:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -102)
    ui.remindCheck = UI.Check(w, "Remind me in dungeons and raids", AS.IsRemindEnabled, AS.SetRemind)
    ui.remindCheck:SetPoint("TOPLEFT", w, "TOPLEFT", 300, -102)
    ui.remindNote = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.remindNote:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -124)
    ui.remindNote:SetWidth(PAGE_WIDTH)
    ui.remindNote:SetJustifyH("LEFT")
    ui.remindNote:SetText("Reminders come when you enter a dungeon or raid, at each ready check and after each boss fight. In combat they wait until it ends.")

    -- Watch list: VISIBLE_ROWS rows, scrolled with the mouse wheel.
    local header = w:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -156)
    header:SetText("Watch list")

    local list = CreateFrame("Frame", nil, w)
    list:SetPoint("TOPLEFT", w, "TOPLEFT", 0, -172)
    list:SetSize(PAGE_WIDTH, ROW_HEIGHT * VISIBLE_ROWS)
    list:EnableMouseWheel(true)
    list:SetScript("OnMouseWheel", function(_, delta)
        ScrollList(delta > 0 and -1 or 1)
    end)
    ui.list = list
    for i = 1, VISIBLE_ROWS do
        rows[i] = MakeRow(list, i)
    end

    ui.listNote = w:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.listNote:SetPoint("TOPLEFT", list, "BOTTOMLEFT", 2, -4)
    ui.listNote:SetText("")

    -- Check now runs a check and reports the result on the message line.
    ui.checkButton = UI.Button(w, 100, 22, "Check now")
    ui.checkButton:SetPoint("TOPRIGHT", w, "TOPRIGHT", 0, -152)
    ui.checkButton:SetScript("OnClick", function()
        local knownCount, total = AS.RunCheck()
        SetMessage(("Check done: %d of %d watched spells in your build."):format(knownCount, total), COLOR_WHITE)
    end)

    if AS.BuildAlertView then AS.BuildAlertView(ui.alertView, heading) end
    if AS.BuildReadyView then AS.BuildReadyView(ui.readyView, heading) end
    AS.ShowTalentView("watch")
end

--------------------------------------------------------------------------
-- Ready check view
-- Turns the ready check reminder on or off, locks, samples and resets the
-- on-screen line, and holds its Appearance section, laid out like the
-- Feast and Cauldron Timer tab's. The line itself is drawn by Ready.lua.
--------------------------------------------------------------------------

local LABEL_WIDTH = 80
local APP_ROW = 20
local PAD = 8
-- Longest font name shown on the font menu button before it is shortened.
local FONT_NAME_MAX = 26
-- Width of the font menu button, and the most fonts its list shows at once.
local FONT_MENU_WIDTH = 200
local FONT_MENU_ROWS = 12
local SELECTED_TEXT = { 1, 1, 1 }
local NORMAL_TEXT = { 1, 0.82, 0 }

-- Draws one button as selected (purple background, white text) or not.
local function MarkSelected(btn, selected)
    pcall(btn.SetBackdropColor, btn, unpack(selected and UI.SELECTED_BG or UI.BUTTON_BG))
    local fs = btn.GetFontString and btn:GetFontString()
    if fs then
        local c = selected and SELECTED_TEXT or NORMAL_TEXT
        fs:SetTextColor(c[1], c[2], c[3])
    end
end

-- Returns the Feast and Cauldron Timer's display, which holds the size
-- and font lists.
local function FD()
    return NK:Module("feast").Display
end

-- Switches the page to the "watch", "alert" or "ready" view and marks its
-- button.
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
    MarkSelected(ui.readyViewButton, which == "ready")
    MarkSelected(ui.alertViewButton, which == "alert")
    MarkSelected(ui.watchViewButton, which == "watch")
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
    if not ui.readySizeButtons or not AR then return end
    if AR.look.version == 0 then AR.ApplyLook() end
    local look = AR.look
    for key, btn in pairs(ui.readySizeButtons) do MarkSelected(btn, key == look.textSize) end
    for key, btn in pairs(ui.readyIconSizeButtons) do MarkSelected(btn, key == look.iconSize) end
    ui.readyFontMenu:Refresh()
    ui.readyIconsCheck:Refresh()
    AR.FillRow(ui.readySampleRow, AR.LineText(), AR.LineIcon())
end

-- Returns a font name short enough for the font menu button.
local function ShortFontName(name)
    if #name > FONT_NAME_MAX then return name:sub(1, FONT_NAME_MAX - 3) .. "..." end
    return name
end

-- Creates one Appearance row under anchor with a label at its left.
local function AppearanceRow(parent, anchor, labelText, yOffset)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(PAGE_WIDTH - 2 * PAD, APP_ROW)
    row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOffset or -6)
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetText(labelText)
    return row
end

-- Creates Small, Medium and Large buttons starting x from the row's left.
local function SizeButtons(row, x, onPick)
    local buttons, prev = {}, nil
    for _, key in ipairs(FD().SIZE_ORDER) do
        local btn = UI.Button(row, 64, APP_ROW, FD().SIZES[key].label)
        if prev then
            btn:SetPoint("LEFT", prev, "RIGHT", 4, 0)
        else
            btn:SetPoint("LEFT", row, "LEFT", x, 0)
        end
        btn:SetScript("OnClick", function() onPick(key) end)
        buttons[key] = btn
        prev = btn
    end
    return buttons
end

-- Builds the ready check view's widgets once, from top to bottom.
function AS.BuildReadyView(r, heading)
    local AR = AS.Ready
    if not AR then return end
    AR.InitDB()
    local intro = UI.Text(r, heading, "When a ready check starts, shows the name of the talent loadout you are using, so you can switch before the pull. Click its x to close it. It also closes when combat starts or after a minute.", PAGE_WIDTH)

    ui.readyCheck = UI.Check(r, "Show my talent loadout at ready checks",
        function() return AR.db and AR.db.enabled end,
        function(on) AR.SetEnabled(on) end)
    ui.readyCheck:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -10)

    ui.readyLock = UI.Button(r, 150, 22, "Unlock line")
    ui.readyLock:SetPoint("TOPLEFT", ui.readyCheck, "BOTTOMLEFT", 0, -10)
    ui.readyLock:SetScript("OnClick", function() AR.SetLocked(not AR.db.locked) end)
    ui.readySample = UI.Button(r, 150, 22, "Show sample")
    ui.readySample:SetPoint("LEFT", ui.readyLock, "RIGHT", 8, 0)
    ui.readySample:SetScript("OnClick", function() AR.ToggleSample() end)
    ui.readyReset = UI.Button(r, 150, 22, "Reset position")
    ui.readyReset:SetPoint("LEFT", ui.readySample, "RIGHT", 8, 0)
    ui.readyReset:SetScript("OnClick", function() AR.ConfirmReset() end)

    local moveText = UI.Text(r, ui.readyLock, "Unlock, drag the line, then lock it. Hold Shift to drag it without unlocking. Reset asks first, then moves it back.", PAGE_WIDTH, -6)
    ui.readyNow = UI.Text(r, moveText, "", PAGE_WIDTH, -4)
    ui.readyNow:SetTextColor(1, 0.82, 0)

    local sampleHeight = FD().LineHeight("large", "large", true) + 8
    local panel = CreateFrame("Frame", nil, r, "BackdropTemplate")
    panel:SetSize(PAGE_WIDTH, PAD + 14 + 8 + 3 * APP_ROW + 2 * 6 + 8 + sampleHeight + PAD)
    panel:SetPoint("TOPLEFT", ui.readyNow, "BOTTOMLEFT", 0, -10)
    UI.Flat(panel, UI.PANEL_BG, UI.BUTTON_BORDER)
    ui.readyPanel = panel

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
    title:SetText("Appearance")

    local sizeRow = AppearanceRow(panel, title, "Text size", -8)
    ui.readySizeButtons = SizeButtons(sizeRow, LABEL_WIDTH, AR.SetTextSize)

    -- Font: a menu of every font, each drawn in its own font.
    local fontRow = AppearanceRow(panel, sizeRow, "Font")
    ui.readyFontMenu = UI.Dropdown(fontRow, FONT_MENU_WIDTH, function() return FD().FontChoices() end,
        function() return AR.look.fontName end,
        function(name) AR.SetFont(name) end,
        { maxRows = FONT_MENU_ROWS, shortText = ShortFontName })
    ui.readyFontMenu:SetPoint("LEFT", fontRow, "LEFT", LABEL_WIDTH, 0)

    local iconRow = AppearanceRow(panel, fontRow, "Icons")
    ui.readyIconsCheck = UI.Check(iconRow, "Show icons",
        function() return AR.db and AR.db.showIcons ~= false end,
        function(on) AR.SetShowIcons(on) end)
    ui.readyIconsCheck:SetPoint("LEFT", iconRow, "LEFT", LABEL_WIDTH, 0)
    local iconSizeLabel = iconRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconSizeLabel:SetPoint("LEFT", iconRow, "LEFT", LABEL_WIDTH + 110, 0)
    iconSizeLabel:SetText("Icon size")
    ui.readyIconSizeButtons = SizeButtons(iconRow, LABEL_WIDTH + 172, AR.SetIconSize)

    local sampleBox = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    sampleBox:SetSize(PAGE_WIDTH - 2 * PAD, sampleHeight)
    sampleBox:SetPoint("TOPLEFT", iconRow, "BOTTOMLEFT", 0, -8)
    UI.Flat(sampleBox, UI.BUTTON_BG, UI.BUTTON_BORDER)
    -- The sample's x does nothing; the on-screen line has the working one.
    ui.readySampleRow = AR.CreateRow(sampleBox, nil)
    ui.readySampleRow:SetPoint("LEFT", sampleBox, "LEFT", 8, 0)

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
    if not ui.alertSizeButtons or not AB then return end
    if AB.look.version == 0 then AB.ApplyLook() end
    local look = AB.look
    for key, btn in pairs(ui.alertSizeButtons) do MarkSelected(btn, key == look.textSize) end
    for key, btn in pairs(ui.alertIconSizeButtons) do MarkSelected(btn, key == look.iconSize) end
    ui.alertFontMenu:Refresh()
    ui.alertIconsCheck:Refresh()
    AB.FillSampleRow(ui.alertSampleRow, AS.SAMPLE_SPELL_ID)
end

-- Builds the Alert view's widgets once, from top to bottom.
function AS.BuildAlertView(v, heading)
    local AB = AS.Banner
    if not AB then return end
    AB.InitDB()
    local intro = UI.Text(v, heading, "How the warning banner looks and where it shows. The banner offers a button to swap a choice node to its other option (in a rested area or with a Tome, out of combat) and a Mute button.", PAGE_WIDTH)

    local whereLabel = v:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    whereLabel:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -14)
    whereLabel:SetText("Show warnings")
    ui.whereMenu = UI.Dropdown(v, 240, WHERE_CHOICES, AS.GetWhere, function(where) AS.SetWhere(where) end)
    ui.whereMenu:SetPoint("LEFT", whereLabel, "LEFT", LABEL_WIDTH + 20, 0)
    local whereNote = UI.Text(v, whereLabel, "This also decides where the ready check line shows. Reminders still come when you enter an instance.", PAGE_WIDTH, -12)

    ui.muteStatus = UI.Text(v, whereNote, "", PAGE_WIDTH - 110, -10)
    ui.muteStatus:SetTextColor(1, 0.82, 0)
    ui.unmuteButton = UI.Button(v, 100, 20, "Unmute")
    ui.unmuteButton:SetPoint("LEFT", ui.muteStatus, "LEFT", PAGE_WIDTH - 100, 0)
    ui.unmuteButton:SetScript("OnClick", function() AS.Unmute() end)

    ui.alertSample = UI.Button(v, 150, 22, "Show sample")
    ui.alertSample:SetPoint("TOPLEFT", ui.muteStatus, "BOTTOMLEFT", 0, -12)
    ui.alertSample:SetScript("OnClick", function() AB.ShowSample() end)

    local sampleHeight = FD().LineHeight("large", "large", true) + 8
    local panel = CreateFrame("Frame", nil, v, "BackdropTemplate")
    panel:SetSize(PAGE_WIDTH, PAD + 14 + 8 + 3 * APP_ROW + 2 * 6 + 8 + sampleHeight + PAD)
    panel:SetPoint("TOPLEFT", ui.alertSample, "BOTTOMLEFT", 0, -10)
    UI.Flat(panel, UI.PANEL_BG, UI.BUTTON_BORDER)
    ui.alertPanel = panel

    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
    title:SetText("Appearance")

    local sizeRow = AppearanceRow(panel, title, "Text size", -8)
    ui.alertSizeButtons = SizeButtons(sizeRow, LABEL_WIDTH, AB.SetTextSize)

    -- Font: a menu of every font, each drawn in its own font.
    local fontRow = AppearanceRow(panel, sizeRow, "Font")
    ui.alertFontMenu = UI.Dropdown(fontRow, FONT_MENU_WIDTH, function() return FD().FontChoices() end,
        function() return AB.look.fontName end,
        function(name) AB.SetFont(name) end,
        { maxRows = FONT_MENU_ROWS, shortText = ShortFontName })
    ui.alertFontMenu:SetPoint("LEFT", fontRow, "LEFT", LABEL_WIDTH, 0)

    local iconRow = AppearanceRow(panel, fontRow, "Icons")
    ui.alertIconsCheck = UI.Check(iconRow, "Show icons",
        function() return AB.db and AB.db.showIcons ~= false end,
        function(on) AB.SetShowIcons(on) end)
    ui.alertIconsCheck:SetPoint("LEFT", iconRow, "LEFT", LABEL_WIDTH, 0)
    local iconSizeLabel = iconRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconSizeLabel:SetPoint("LEFT", iconRow, "LEFT", LABEL_WIDTH + 110, 0)
    iconSizeLabel:SetText("Icon size")
    ui.alertIconSizeButtons = SizeButtons(iconRow, LABEL_WIDTH + 172, AB.SetIconSize)

    local sampleBox = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    sampleBox:SetSize(PAGE_WIDTH - 2 * PAD, sampleHeight)
    sampleBox:SetPoint("TOPLEFT", iconRow, "BOTTOMLEFT", 0, -8)
    UI.Flat(sampleBox, UI.BUTTON_BG, UI.BUTTON_BORDER)
    ui.alertSampleRow = AB.CreateSampleRow(sampleBox)
    ui.alertSampleRow:SetPoint("LEFT", sampleBox, "LEFT", 8, 0)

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
