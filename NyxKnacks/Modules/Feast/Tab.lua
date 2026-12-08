-- NyxKnacks/Modules/Feast/Tab.lua
-- Last updated: December 7, 2026 12:20am Pacific
--
-- The Feast and Cauldron Timer tab of the NyxKnacks window: buttons that
-- lock or unlock the on-screen list, show or clear sample lines, and put
-- the list back in its default position; the Appearance section (text
-- size, font, icons) with a sample line drawn in the chosen look; a
-- section on what the game lets the helper see of other players' feasts
-- and cauldrons, with a line saying how it stands right now; and a short
-- note on the probe. The countdown list itself stays on screen and is
-- drawn by Display.lua.

local _, NK = ...
local AP = NK:Module("feast")
local UI = NK.UI

local PAGE_WIDTH = 590
-- Width of the label column in the Appearance section.
local LABEL_WIDTH = 80
-- Height of one Appearance row and its buttons.
local ROW_HEIGHT = 20
-- Space between the Appearance panel's border and its contents.
local PAD = 8
-- Width of the Appearance panel's contents.
local INNER_WIDTH = PAGE_WIDTH - 2 * PAD
-- Longest font name shown on the font menu button before it is shortened.
local FONT_NAME_MAX = 26
-- Width of the font menu button, and the most fonts its list shows at once.
local FONT_MENU_WIDTH = 200
local FONT_MENU_ROWS = 12
-- Text color of the selected size button and of the others.
local SELECTED_TEXT = { 1, 1, 1 }
local NORMAL_TEXT = { 1, 0.82, 0 }

-- The tab's widgets, filled in when the page is built.
local ui = {}

-- The sample line drawn on the tab. Its time left reads 2:45 because it is
-- drawn with the clock at 0.
local SAMPLE_LINE = { name = "Hearty Midnight Feast", expiresAt = 165 }
-- Item whose icon the sample line shows (Hearty Silvermoon Parade).
local SAMPLE_ICON_ITEM = 266985

--------------------------------------------------------------------------
-- Button labels
--------------------------------------------------------------------------

-- Sets the Lock and Sample buttons' labels and the line about other
-- players' feasts from the current state. Runs whenever the list is
-- redrawn and each time the tab is shown. Does nothing before the page is
-- built.
local function RefreshTab()
    if not ui.lockButton then return end
    ui.othersStatus:SetText(AP.OthersStatusText())
    if AP.db and AP.db.locked then
        ui.lockButton:SetText("Unlock list")
    else
        ui.lockButton:SetText("Lock list")
    end
    if AP.HasTestLines() then
        ui.testButton:SetText("Clear sample lines")
    else
        ui.testButton:SetText("Show sample lines")
    end
end
AP.RefreshTab = RefreshTab

--------------------------------------------------------------------------
-- Appearance controls
--------------------------------------------------------------------------

-- Draws one button as selected (purple background, white text) or not.
local function MarkSelected(btn, selected)
    pcall(btn.SetBackdropColor, btn, unpack(selected and UI.SELECTED_BG or UI.BUTTON_BG))
    local fs = btn.GetFontString and btn:GetFontString()
    if fs then
        local c = selected and SELECTED_TEXT or NORMAL_TEXT
        fs:SetTextColor(c[1], c[2], c[3])
    end
end

-- Returns a font name short enough for the font menu button.
local function ShortFontName(name)
    if #name > FONT_NAME_MAX then return name:sub(1, FONT_NAME_MAX - 3) .. "..." end
    return name
end

-- Returns the icon for the sample line: the sample item's icon, or the
-- question mark icon (file 134400).
local function SampleIcon()
    if C_Item and C_Item.GetItemIconByID then
        local ok, icon = pcall(C_Item.GetItemIconByID, SAMPLE_ICON_ITEM)
        if ok and (type(icon) == "number" or type(icon) == "string") and not AP.IsSecret(icon) then
            return icon
        end
    end
    return 134400
end

-- Updates the Appearance section from the saved settings: which size
-- buttons are selected, the font menu, the Show icons box and the sample
-- line. Does nothing before the page is built.
local function RefreshAppearance()
    if not ui.sizeButtons then return end
    local look = AP.Display.look
    for key, btn in pairs(ui.sizeButtons) do MarkSelected(btn, key == look.textSize) end
    for key, btn in pairs(ui.iconSizeButtons) do MarkSelected(btn, key == look.iconSize) end
    ui.fontMenu:Refresh()
    ui.iconsCheck:Refresh()
    SAMPLE_LINE.icon = SAMPLE_LINE.icon or SampleIcon()
    AP.Display.FillRow(ui.sampleRow, SAMPLE_LINE, 0)
end
AP.RefreshAppearanceTab = RefreshAppearance

-- Creates one Appearance row under anchor: a frame the width of the
-- panel's contents with a label at its left. Controls are placed LABEL_WIDTH from its left.
local function AppearanceRow(page, anchor, labelText, yOffset)
    local row = CreateFrame("Frame", nil, page)
    row:SetSize(INNER_WIDTH, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOffset or -6)
    local label = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", row, "LEFT", 0, 0)
    label:SetText(labelText)
    row.label = label
    return row
end

-- Creates Small, Medium and Large buttons in a row, starting at x from the
-- row's left edge. onPick(sizeKey) runs on a click. Returns the buttons
-- keyed by size.
local function SizeButtons(row, x, onPick)
    local buttons, prev = {}, nil
    for _, key in ipairs(AP.Display.SIZE_ORDER) do
        local btn = UI.Button(row, 64, ROW_HEIGHT, AP.Display.SIZES[key].label)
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

--------------------------------------------------------------------------
-- Building the page
--------------------------------------------------------------------------

-- Builds the page's widgets once, from top to bottom. Each part is
-- anchored under the part above it, so longer text pushes the rest down
-- instead of overlapping it.
local function BuildPage(page)
    local heading = UI.Heading(page, "Feast and Cauldron Timer")
    local intro = UI.Text(page, heading, "Shows a countdown for each feast, cauldron, repair bot or buff pause object you or your group puts down. Cauldron lines also show the charges left and how many flasks or potions you carry.", PAGE_WIDTH)

    -- Lock or unlock the list, show or clear the sample lines (the same as
    -- /nkfeast test), and move the list back to its default place after a
    -- confirmation, side by side.
    ui.lockButton = UI.Button(page, 150, 22, "Unlock list")
    ui.lockButton:SetPoint("TOPLEFT", intro, "BOTTOMLEFT", 0, -12)
    ui.lockButton:SetScript("OnClick", function()
        AP.SetLocked(not AP.db.locked)
    end)

    ui.testButton = UI.Button(page, 150, 22, "Show sample lines")
    ui.testButton:SetPoint("LEFT", ui.lockButton, "RIGHT", 8, 0)
    ui.testButton:SetScript("OnClick", function()
        AP.ToggleTest()
    end)

    ui.resetButton = UI.Button(page, 150, 22, "Reset position")
    ui.resetButton:SetPoint("LEFT", ui.testButton, "RIGHT", 8, 0)
    ui.resetButton:SetScript("OnClick", function()
        AP.ConfirmReset()
    end)

    local moveText = UI.Text(page, ui.lockButton, "Unlock, drag the list, then lock it. A locked list lets clicks pass through except on each line's x button; hold Shift to drag it without unlocking. Sample lines give you something to place (real lines stay). Reset asks first, then moves the list back to the top middle of the screen.", PAGE_WIDTH, -6)

    -- Appearance: a panel with the text size, font and icon controls and
    -- a sample line in the chosen look. The panel's height is the sum of
    -- the parts stacked inside it.
    local sampleHeight = AP.Display.LineHeight("large", "large", true) + 8
    local panel = CreateFrame("Frame", nil, page, "BackdropTemplate")
    panel:SetSize(PAGE_WIDTH, PAD + 14 + 8 + 3 * ROW_HEIGHT + 2 * 6 + 8 + sampleHeight + PAD)
    panel:SetPoint("TOPLEFT", moveText, "BOTTOMLEFT", 0, -12)
    UI.Flat(panel, UI.PANEL_BG, UI.BUTTON_BORDER)
    ui.appearancePanel = panel

    local appearance = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    appearance:SetPoint("TOPLEFT", panel, "TOPLEFT", PAD, -PAD)
    appearance:SetText("Appearance")

    local sizeRow = AppearanceRow(panel, appearance, "Text size", -8)
    ui.sizeButtons = SizeButtons(sizeRow, LABEL_WIDTH, AP.SetTextSize)

    -- Font: a menu of every font, each drawn in its own font.
    local fontRow = AppearanceRow(panel, sizeRow, "Font")
    ui.fontMenu = UI.Dropdown(fontRow, FONT_MENU_WIDTH, AP.Display.FontChoices,
        function() return AP.Display.look.fontName end,
        function(name) AP.SetFont(name) end,
        { maxRows = FONT_MENU_ROWS, shortText = ShortFontName })
    ui.fontMenu:SetPoint("LEFT", fontRow, "LEFT", LABEL_WIDTH, 0)

    -- Icons: the Show icons box, then the icon size buttons.
    local iconRow = AppearanceRow(panel, fontRow, "Icons")
    ui.iconsCheck = UI.Check(iconRow, "Show icons",
        function() return AP.db and AP.db.showIcons ~= false end,
        function(on) AP.SetShowIcons(on) end)
    ui.iconsCheck:SetPoint("LEFT", iconRow, "LEFT", LABEL_WIDTH, 0)
    local iconSizeLabel = iconRow:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    iconSizeLabel:SetPoint("LEFT", iconRow, "LEFT", LABEL_WIDTH + 110, 0)
    iconSizeLabel:SetText("Icon size")
    ui.iconSizeButtons = SizeButtons(iconRow, LABEL_WIDTH + 172, AP.SetIconSize)

    -- The sample line, drawn by Display.lua with the current look on a
    -- dark box like the game screen. The box is tall enough for the
    -- largest text and icons, so nothing moves when a size changes.
    local sampleBox = CreateFrame("Frame", nil, panel, "BackdropTemplate")
    sampleBox:SetSize(INNER_WIDTH, sampleHeight)
    sampleBox:SetPoint("TOPLEFT", iconRow, "BOTTOMLEFT", 0, -8)
    UI.Flat(sampleBox, UI.BUTTON_BG, UI.BUTTON_BORDER)
    ui.sampleBox = sampleBox
    ui.sampleRow = AP.Display.CreateRow(sampleBox)
    ui.sampleRow:SetPoint("LEFT", sampleBox, "LEFT", 8, 0)

    -- What the game lets this helper see in dungeons and raids, and the
    -- current answer, kept up to date by RefreshTab.
    local raidHeading = page:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    raidHeading:SetPoint("TOPLEFT", panel, "BOTTOMLEFT", 0, -12)
    raidHeading:SetText("Other players' feasts, cauldrons and repair bots")
    local raidText = UI.Text(page, raidHeading, "Your own always show. The game hides which spells other players cast, in dungeons and raids for sure, so a feast someone else puts down cannot show there. A cauldron someone else puts down shows once anyone takes from it, marked \"at most\" because its time is counted from that first take.", PAGE_WIDTH, -4)
    ui.othersStatus = UI.Text(page, raidText, "", PAGE_WIDTH, -4)
    ui.othersStatus:SetTextColor(1, 0.82, 0)

    RefreshTab()
    RefreshAppearance()
end

-- Returns the tab's widgets (empty until the page is built).
function AP.GetTabParts()
    return ui
end

--------------------------------------------------------------------------
-- Tab registration
--------------------------------------------------------------------------

-- Each time the tab is shown, the font list is read again (other addons
-- can add fonts at any time) and the controls are redrawn.
NK:RegisterTab("feast", {
    build = BuildPage,
    onShow = function()
        AP.ApplyAppearance()
        RefreshTab()
    end,
})
