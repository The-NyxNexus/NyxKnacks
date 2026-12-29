-- NyxKnacks/Modules/Feast/Tab.lua
-- Last updated: December 28, 2026 11:06pm Pacific
--
-- The Feast and Cauldron Timer tab of the NyxKnacks window: a sample line
-- drawn in the chosen appearance; buttons that lock or unlock the
-- on-screen list, show or clear sample lines, and put the list back in
-- its default position; the Appearance section (text size, font, icons); a
-- section on what the game lets the helper see of other players' feasts
-- and cauldrons, with a line saying how it stands right now; and a short
-- note on the probe. The countdown list itself stays on screen and is
-- drawn by Display.lua.

local _, NK = ...
local AP = NK:Module("feast")
local UI = NK.UI

local PAGE_WIDTH = NK.PAGE_WIDTH
-- Height of the two columns of settings.
local COLUMN_HEIGHT = 158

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

-- Updates the Appearance section from the saved settings and redraws the
-- sample line. Does nothing before the page is built.
local function RefreshAppearance()
    if not ui.appearance then return end
    ui.appearance:Refresh()
    SAMPLE_LINE.icon = SAMPLE_LINE.icon or SampleIcon()
    AP.Display.FillRow(ui.sampleRow, SAMPLE_LINE, 0)
end
AP.RefreshAppearanceTab = RefreshAppearance

--------------------------------------------------------------------------
-- Building the page
--------------------------------------------------------------------------

-- Builds the page's widgets once, from top to bottom. Each part is
-- anchored under the part above it, so longer text pushes the rest down
-- instead of overlapping it.
local function BuildPage(page)
    local heading = UI.Heading(page, "Feast and Cauldron Timer")
    local intro = UI.Text(page, heading, "Shows a countdown for each feast, cauldron, repair bot or buff pause object you or your group puts down. Cauldron lines also show the charges left and how many flasks or potions you carry.", PAGE_WIDTH)

    -- Preview: the sample line, drawn by Display.lua in the current
    -- appearance. The panel is tall enough for the largest text and icons,
    -- so nothing moves when a size changes.
    local preview = UI.PreviewPanel(page, intro, PAGE_WIDTH, AP.Display.LineHeight("large", "large", true))
    ui.sampleBox = preview
    ui.sampleRow = AP.Display.CreateRow(preview)
    ui.sampleRow:SetPoint("LEFT", preview, "LEFT", 14, 0)

    local left, right, colW = UI.Columns(page, preview, PAGE_WIDTH, COLUMN_HEIGHT)

    -- Lock or unlock the list, show or clear the sample lines (the same as
    -- /nkfeast test), and move the list back to its default place after a
    -- confirmation.
    UI.ColumnSection(left, "On your screen", colW)
    ui.lockButton = UI.At(UI.Button(left, 150, 24, "Unlock list"), left, 0, -28)
    ui.lockButton:SetScript("OnClick", function()
        AP.SetLocked(not AP.db.locked)
    end)
    UI.Tooltip(ui.lockButton, "Lock or unlock the list", "Unlocked, the list can be dragged anywhere. Locked, clicks pass through it except on each line's x button.")
    ui.testButton = UI.At(UI.Button(left, 150, 24, "Show sample lines"), left, 158, -28)
    ui.testButton:SetScript("OnClick", function()
        AP.ToggleTest()
    end)
    UI.Tooltip(ui.testButton, "Sample lines", "Gives you something to place. Real lines stay.")
    ui.resetButton = UI.At(UI.Button(left, 150, 24, "Reset position..."), left, 0, -58)
    ui.resetButton:SetScript("OnClick", function()
        AP.ConfirmReset()
    end)
    UI.Tooltip(ui.resetButton, "Reset position", "Asks first, then moves the list back to the top middle of the screen.")
    UI.At(UI.Label(left, "Unlock, drag the list, then lock it. A locked list lets clicks pass through except on each line's x button; hold Shift to drag it without unlocking.", nil, UI.LABEL, colW), left, 0, -92)

    ui.appearance = UI.AppearanceSettings(right, colW, AP.Display,
        function() return AP.Display.look end,
        function() return AP.db and AP.db.showIcons ~= false end,
        AP.SetTextSize, function(name) AP.SetFont(name) end, function(on) AP.SetShowIcons(on) end, AP.SetIconSize)
    ui.sizeButtons, ui.iconSizeButtons = ui.appearance.textSize.byValue, ui.appearance.iconSize.byValue
    ui.fontMenu, ui.iconsCheck = ui.appearance.font, ui.appearance.icons

    -- What the game lets this helper see in dungeons and raids, and the
    -- current answer, kept up to date by RefreshTab.
    local others = UI.Section(page, left, "Other players' feasts, cauldrons and repair bots", PAGE_WIDTH, -12)
    local othersText = UI.Text(page, others, "Your own always show. The game hides which spells other players cast, in dungeons and raids for sure, so a feast someone else puts down cannot show there. A cauldron someone else puts down shows once anyone takes from it, marked \"at most\" because its time is counted from that first take.", PAGE_WIDTH, UI.SECTION_GAP)
    ui.othersStatus = UI.Text(page, othersText, "", PAGE_WIDTH, -8)
    ui.othersStatus:SetTextColor(unpack(UI.GOLD))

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
