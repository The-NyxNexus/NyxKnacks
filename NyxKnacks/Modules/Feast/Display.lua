-- NyxKnacks/Modules/Feast/Display.lua
-- Last updated: December 5, 2026 2:33pm Pacific
--
-- Draws the list of feast and cauldron lines: one row per line, newest at
-- the bottom, each with the object's icon on both sides of its countdown
-- text, the charges left and a green check with the bag count for a
-- cauldron, and a small close button. Also applies the appearance settings
-- (text size, font, icons), handles dragging the list and saving its
-- position. Uses only plain frames, textures and font strings, so showing
-- and hiding them is allowed in combat.

local _, NK = ...
local AP = NK:Module("feast")

AP.Display = AP.Display or {}
local Display = AP.Display

--------------------------------------------------------------------------
-- Layout constants
--------------------------------------------------------------------------

local GAP = 4
local MIN_WIDTH = 220

-- Row height at the Small text size with Small icons.
Display.ROW_HEIGHT = 22

-- Ready check tick texture used for the green check mark.
Display.CHECK_TEXTURE = "Interface\\RaidFrame\\ReadyCheck-Ready"
-- Small "x" close button textures.
Display.CLOSE_UP = "Interface\\Buttons\\UI-Panel-MinimizeButton-Up"
Display.CLOSE_DOWN = "Interface\\Buttons\\UI-Panel-MinimizeButton-Down"
Display.CLOSE_HIGHLIGHT = "Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight"

-- Fraction of the screen height between the top edge and the top of the
-- list in its default position.
Display.DEFAULT_TOP_FRACTION = 0.22

--------------------------------------------------------------------------
-- Appearance settings
-- The three sizes, in order. text is the font size of every piece of text
-- on a line; mark is the size of the close button and the green check;
-- icon is the side icon size used by the separate icon size setting.
--------------------------------------------------------------------------

Display.SIZE_ORDER = { "small", "medium", "large" }

Display.SIZES = {
    small  = { label = "Small",  text = 12, mark = 16, icon = 18 },
    medium = { label = "Medium", text = 16, mark = 20, icon = 24 },
    large  = { label = "Large",  text = 20, mark = 24, icon = 30 },
}

-- The default font's name. Its path is left empty so each piece of text
-- keeps the game's own standard font file, which matches the player's
-- game language.
Display.DEFAULT_FONT = "Friz Quadrata"

-- The game's built-in fonts, offered first in the font list.
Display.GAME_FONTS = {
    { name = "Friz Quadrata", path = nil },
    { name = "Arial Narrow",  path = "Fonts\\ARIALN.TTF" },
    { name = "Skurri",        path = "Fonts\\SKURRI.TTF" },
    { name = "Morpheus",      path = "Fonts\\MORPHEUS.TTF" },
}

-- Font files of the built-in fonts. A LibSharedMedia font that points at
-- one of these files is a repeat and is left out of the list.
local GAME_FONT_FILES = {
    ["fonts\\frizqt__.ttf"] = true,
    ["fonts\\arialn.ttf"] = true,
    ["fonts\\skurri.ttf"] = true,
    ["fonts\\morpheus.ttf"] = true,
}

-- Returns a font file path in lower case with forward slashes turned into
-- backslashes, for comparing two paths.
local function NormalPath(path)
    return (path:lower():gsub("/", "\\"))
end

-- Returns LibSharedMedia-3.0 when another addon has loaded it, or nil.
local function GetSharedMedia()
    if type(LibStub) ~= "table" and type(LibStub) ~= "function" then return nil end
    local ok, lib = pcall(function() return LibStub("LibSharedMedia-3.0", true) end)
    if ok and type(lib) == "table" then return lib end
    return nil
end

-- Returns the fonts the user can choose, as a list of { name, path,
-- source }: the four built-in fonts first, then every font LibSharedMedia
-- lists (when it is loaded) whose name and file are not already in the
-- list. source is "game" or "shared".
function Display.ListFonts()
    local list, seenNames = {}, {}
    for _, f in ipairs(Display.GAME_FONTS) do
        list[#list + 1] = { name = f.name, path = f.path, source = "game" }
        seenNames[f.name:lower()] = true
    end
    local lsm = GetSharedMedia()
    if not lsm or type(lsm.List) ~= "function" or type(lsm.Fetch) ~= "function" then
        return list
    end
    local ok, names = pcall(lsm.List, lsm, "font")
    if not ok or type(names) ~= "table" then return list end
    local seenFiles = {}
    for file in pairs(GAME_FONT_FILES) do seenFiles[file] = true end
    for _, name in ipairs(names) do
        if type(name) == "string" and name ~= "" and not seenNames[name:lower()] then
            local okPath, path = pcall(lsm.Fetch, lsm, "font", name, true)
            if okPath and type(path) == "string" and path ~= "" and not seenFiles[NormalPath(path)] then
                list[#list + 1] = { name = name, path = path, source = "shared" }
                seenNames[name:lower()] = true
                seenFiles[NormalPath(path)] = true
            end
        end
    end
    return list
end

-- Returns the font to use for a saved font name: its name, its file path
-- (nil for the default font) and its place in Display.ListFonts(). A name
-- that is not in the list gives the default font.
function Display.ResolveFont(name)
    local list = Display.ListFonts()
    if type(name) == "string" then
        for i, f in ipairs(list) do
            if f.name == name then return f.name, f.path, i end
        end
    end
    return list[1].name, list[1].path, 1
end

-- Returns the font list as choices for a font menu (UI.Dropdown): each
-- font's name in the standard font, with a sample drawn in that font.
function Display.FontChoices()
    local out = {}
    for _, f in ipairs(Display.ListFonts()) do
        out[#out + 1] = { value = f.name, text = f.name, font = f.path, sample = "Abc 123" }
    end
    return out
end

-- Returns a size key from the saved settings, or "small" when the saved
-- value is missing or not one of the three sizes.
local function SizeKey(value)
    if type(value) == "string" and Display.SIZES[value] then return value end
    return "small"
end

-- The look in use, worked out from the saved settings by
-- Display.ApplyAppearance. version goes up on every change so each row
-- knows when to set its fonts again.
Display.look = {
    textSize = "small", iconSize = "small", showIcons = true,
    text = 12, mark = 16, icon = 18, lineHeight = 22,
    fontName = "Friz Quadrata", fontPath = nil, version = 0,
}

-- Returns the line height for a text size, an icon size and whether icons
-- are shown: tall enough for the text, the close button and the icons.
function Display.LineHeight(textSize, iconSize, showIcons)
    local t = Display.SIZES[SizeKey(textSize)]
    local h = math.max(t.text + 10, t.mark + 6)
    if showIcons then
        h = math.max(h, Display.SIZES[SizeKey(iconSize)].icon + 4)
    end
    return h
end

-- Reads the saved appearance settings into Display.look. Runs on load,
-- when the game world is entered (so fonts other addons register late are
-- found) and whenever a setting changes.
function Display.ApplyAppearance()
    local db = AP.db or {}
    local look = Display.look
    look.textSize = SizeKey(db.textSize)
    look.iconSize = SizeKey(db.iconSize)
    look.showIcons = db.showIcons ~= false
    local t = Display.SIZES[look.textSize]
    look.text = t.text
    look.mark = t.mark
    look.icon = Display.SIZES[look.iconSize].icon
    look.lineHeight = Display.LineHeight(look.textSize, look.iconSize, look.showIcons)
    look.fontName, look.fontPath = Display.ResolveFont(db.font)
    look.version = look.version + 1
    return look
end

-- Remembers a font string's starting font file and flags, so the default
-- font keeps the game's own file and outline.
local function RememberBaseFont(fs)
    local ok, path, _, flags = pcall(fs.GetFont, fs)
    if ok and type(path) == "string" and path ~= "" then
        fs.nkBasePath = path
    else
        fs.nkBasePath = "Fonts\\FRIZQT__.TTF"
    end
    fs.nkBaseFlags = (ok and type(flags) == "string") and flags or ""
end

-- Sets a font string to the chosen font at the given size. When the game
-- refuses the chosen font file, the font string's starting file is used.
local function ApplyFont(fs, size)
    local path = Display.look.fontPath or fs.nkBasePath
    local ok, result = pcall(fs.SetFont, fs, path, size, fs.nkBaseFlags)
    if not ok or result == false then
        pcall(fs.SetFont, fs, fs.nkBasePath, size, fs.nkBaseFlags)
    end
end

--------------------------------------------------------------------------
-- Position
--------------------------------------------------------------------------

-- Returns the default position as point, relative point, x and y: top
-- center of the screen, about 22 percent of the screen height down.
function Display.DefaultPosition()
    local height = 768
    if UIParent and UIParent.GetHeight then
        local ok, h = pcall(UIParent.GetHeight, UIParent)
        if ok and type(h) == "number" and h > 0 then height = h end
    end
    return "TOP", "TOP", 0, -math.floor(height * Display.DEFAULT_TOP_FRACTION + 0.5)
end

-- Anchors the list at the saved position, or at the default position when
-- none is saved.
function Display.ApplyPosition()
    local root = Display.root
    if not root then return end
    local point, relPoint, x, y
    local saved = AP.db and AP.db.position
    if type(saved) == "table" and saved.point then
        point, relPoint, x, y = saved.point, saved.relPoint or saved.point, saved.x or 0, saved.y or 0
    else
        point, relPoint, x, y = Display.DefaultPosition()
    end
    root:ClearAllPoints()
    root:SetPoint(point, UIParent, relPoint, x, y)
end

-- Saves the list's current anchor into the character's saved variables.
function Display.SavePosition()
    local root = Display.root
    if not (root and AP.db) then return end
    local point, _, relPoint, x, y = root:GetPoint(1)
    if not point then return end
    AP.db.position = { point = point, relPoint = relPoint or point, x = x or 0, y = y or 0 }
end

--------------------------------------------------------------------------
-- Dragging
-- The list takes the mouse while it is unlocked, and while it is locked
-- only for as long as the Shift key is held. The rest of the time a locked
-- list lets clicks pass through to the game world, except on each line's
-- close button. A drag in progress keeps the mouse until it ends, so the
-- list never keeps following the pointer.
--------------------------------------------------------------------------

Display.dragging = false

-- Returns true while the Shift key is held.
local function ShiftHeld()
    if type(IsShiftKeyDown) ~= "function" then return false end
    local ok, down = pcall(IsShiftKeyDown)
    return ok and down == true
end

-- Returns true when a drag may start: the list is unlocked, or Shift is
-- held.
function Display.CanDrag()
    if AP.db and not AP.db.locked then return true end
    return ShiftHeld()
end

-- Turns the list's mouse handling on or off from the lock state, the
-- Shift key and any drag in progress.
function Display.UpdateMouse()
    local root = Display.root
    if not root then return end
    local on = Display.dragging or Display.CanDrag()
    root:EnableMouse(on and true or false)
end

-- Ends a drag in progress and saves where the list was dropped.
function Display.EndDrag()
    local root = Display.root
    if not root then return end
    if Display.dragging then
        root:StopMovingOrSizing()
        Display.dragging = false
        Display.SavePosition()
    end
    Display.UpdateMouse()
end

--------------------------------------------------------------------------
-- Root frame
--------------------------------------------------------------------------

-- Creates the list's root frame once. It can be dragged with the left
-- mouse button while the list is unlocked, or while Shift is held.
function Display.Build()
    if Display.root then return Display.root end
    local root = CreateFrame("Frame", "NyxKnacksFeastFrame", UIParent)
    root:SetSize(MIN_WIDTH, Display.look.lineHeight)
    root:SetFrameStrata("MEDIUM")
    root:SetMovable(true)
    root:SetClampedToScreen(true)
    root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart", function(self)
        if Display.CanDrag() then
            Display.dragging = true
            self:StartMoving()
        end
    end)
    root:SetScript("OnDragStop", function()
        Display.EndDrag()
    end)
    root:SetScript("OnHide", function()
        Display.EndDrag()
    end)

    -- Shaded background and label shown only while unlocked.
    local bg = root:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(root)
    bg:SetColorTexture(0, 0, 0, 0.45)
    root.unlockBg = bg

    local label = root:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("BOTTOM", root, "TOP", 0, 2)
    label:SetText("Feast and Cauldron Timer: drag to move, /nkfeast lock when done")
    root.unlockLabel = label

    root.rows = {}
    root:Hide()
    Display.root = root
    Display.ApplyPosition()
    return root
end

--------------------------------------------------------------------------
-- Rows
--------------------------------------------------------------------------

-- Creates one row under parent with its two icons, text, charges text,
-- check mark, bag count and close button, and returns it. The close button
-- removes the row's line. The Feast tab uses the same row for its sample.
function Display.CreateRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(MIN_WIDTH, Display.ROW_HEIGHT)

    row.leftIcon = row:CreateTexture(nil, "ARTWORK")
    row.leftIcon:SetSize(18, 18)

    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    RememberBaseFont(row.text)

    row.rightIcon = row:CreateTexture(nil, "ARTWORK")
    row.rightIcon:SetSize(18, 18)

    row.charges = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    RememberBaseFont(row.charges)

    row.check = row:CreateTexture(nil, "ARTWORK")
    row.check:SetSize(16, 16)
    row.check:SetTexture(Display.CHECK_TEXTURE)

    row.count = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.count:SetTextColor(0.25, 1, 0.25)
    RememberBaseFont(row.count)

    local close = CreateFrame("Button", nil, row)
    close:SetSize(16, 16)
    close:SetNormalTexture(Display.CLOSE_UP)
    close:SetPushedTexture(Display.CLOSE_DOWN)
    close:SetHighlightTexture(Display.CLOSE_HIGHLIGHT, "ADD")
    close:SetScript("OnClick", function()
        if row.lineId then AP.Dismiss(row.lineId) end
    end)
    row.close = close

    row.lookVersion = -1
    return row
end

-- Sets a row's fonts and part sizes from Display.look. Does nothing when
-- the row already uses the current look.
local function StyleRow(row)
    local look = Display.look
    if row.lookVersion == look.version then return end
    ApplyFont(row.text, look.text)
    ApplyFont(row.charges, look.text)
    ApplyFont(row.count, look.text)
    row.leftIcon:SetSize(look.icon, look.icon)
    row.rightIcon:SetSize(look.icon, look.icon)
    row.check:SetSize(look.mark, look.mark)
    row.close:SetSize(look.mark, look.mark)
    row:SetHeight(look.lineHeight)
    row.lookVersion = look.version
end

-- Returns the width a font string needs for its text.
local function TextWidth(fs, text)
    local ok, w = pcall(fs.GetStringWidth, fs)
    if ok and type(w) == "number" and w > 0 then return w end
    return #(text or "") * 7 * Display.look.text / 12
end

-- Places one widget to the right of the previous one and returns the new
-- running width.
local function Chain(row, widget, prev, width, gap)
    widget:ClearAllPoints()
    if prev then
        widget:SetPoint("LEFT", prev, "RIGHT", gap, 0)
    else
        widget:SetPoint("LEFT", row, "LEFT", 0, 0)
    end
    return width + (prev and gap or 0)
end

-- Fills one row from a line and lays out its parts from left to right.
-- Returns the row's width. With icons turned off, both side icons are
-- hidden and the text starts at the row's left edge.
function Display.FillRow(row, line, now)
    StyleRow(row)
    local look = Display.look
    row.lineId = line.id

    local icon = line.icon or 134400
    row.leftIcon:SetTexture(icon)
    row.rightIcon:SetTexture(icon)

    local text = AP.FormatLineText(line, now)
    row.text:SetText(text)

    local chargesText = AP.FormatCharges(line)
    local carried = AP.CarriedFor(line)

    local width = 0
    local prev = nil

    if look.showIcons then
        row.leftIcon:Show()
        width = Chain(row, row.leftIcon, prev, width, GAP) + look.icon
        prev = row.leftIcon
    else
        row.leftIcon:Hide()
    end

    width = Chain(row, row.text, prev, width, GAP) + TextWidth(row.text, text)
    prev = row.text

    if look.showIcons then
        row.rightIcon:Show()
        width = Chain(row, row.rightIcon, prev, width, GAP) + look.icon
        prev = row.rightIcon
    else
        row.rightIcon:Hide()
    end

    if chargesText then
        row.charges:SetText(chargesText)
        row.charges:Show()
        width = Chain(row, row.charges, prev, width, GAP + 2) + TextWidth(row.charges, chargesText)
        prev = row.charges
    else
        row.charges:SetText("")
        row.charges:Hide()
    end

    if carried > 0 then
        local countText = "x" .. carried
        row.count:SetText(countText)
        row.check:Show()
        row.count:Show()
        width = Chain(row, row.check, prev, width, GAP + 2) + look.mark
        prev = row.check
        width = Chain(row, row.count, prev, width, 1) + TextWidth(row.count, countText)
        prev = row.count
    else
        row.count:SetText("")
        row.check:Hide()
        row.count:Hide()
    end

    width = Chain(row, row.close, prev, width, GAP + 2) + look.mark

    row:SetWidth(width)
    return width
end

--------------------------------------------------------------------------
-- Refresh
--------------------------------------------------------------------------

-- Redraws every row from AP.lines and decides whether the list is shown.
-- The list is hidden in combat, and otherwise shown while it has lines or
-- is unlocked. Also updates the button labels on the tab, once Tab.lua
-- has set AP.RefreshTab.
function Display.Refresh()
    local root = Display.root or Display.Build()
    local lines = AP.lines or {}
    local now = AP.Now()
    local unlocked = AP.db and not AP.db.locked
    local lineHeight = Display.look.lineHeight

    local maxWidth = MIN_WIDTH
    for i, line in ipairs(lines) do
        local row = root.rows[i]
        if not row then
            row = Display.CreateRow(root)
            root.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOP", root, "TOP", 0, -(i - 1) * lineHeight)
        local w = Display.FillRow(row, line, now)
        if w > maxWidth then maxWidth = w end
        row:Show()
    end
    for i = #lines + 1, #root.rows do
        root.rows[i].lineId = nil
        root.rows[i]:Hide()
    end

    root:SetSize(maxWidth, math.max(1, #lines) * lineHeight)

    if unlocked then
        root.unlockBg:Show()
        root.unlockLabel:Show()
    else
        root.unlockBg:Hide()
        root.unlockLabel:Hide()
    end
    Display.UpdateMouse()

    if AP.inCombat then
        root:Hide()
    elseif #lines > 0 or unlocked then
        root:Show()
    else
        root:Hide()
    end

    if type(AP.RefreshTab) == "function" then
        AP.RefreshTab()
    end
end
