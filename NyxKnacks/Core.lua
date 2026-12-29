-- NyxKnacks/Core.lua
-- Last updated: December 29, 2026 12:15pm Pacific
--
-- Shared core for NyxKnacks: the module list, the saved settings that
-- turn each module on or off, the tab registry the main window is built
-- from, the widget kit shared by every page, and the /knacks command.
-- This file loads first; every module file uses what it defines.

local ADDON_NAME, NK = ...
-- Most recent edit time of this addon's files, shown on the Home tab.
NyxNexus_LastUpdated = NyxNexus_LastUpdated or {}
NyxNexus_LastUpdated[ADDON_NAME] = "2026-12-29 12:15"

-- Version shown on the Home tab page. It matches the "## Version:" line in
-- NyxKnacks.toc.
NK.Version = "1.1.0"

--------------------------------------------------------------------------
-- Chat output
--------------------------------------------------------------------------

-- The prefix is "NyxKnacks" in the gradient; it is made on first use,
-- after the appearance section below has defined the colors.
local PREFIX

-- Prints a chat message with the NyxKnacks prefix.
function NK.Print(msg)
    PREFIX = PREFIX or (NK.UI.GradientText("NyxKnacks") .. ": ")
    print(PREFIX .. tostring(msg))
end

--------------------------------------------------------------------------
-- Modules
-- Each module keeps its own table, returned by NK:Module(key), so the
-- modules cannot overwrite each other's functions or values. NK.ModuleOrder
-- is the order of the Home tab buttons and the tabs.
--------------------------------------------------------------------------

NK.modules = NK.modules or {}

NK.ModuleOrder = {
    { key = "talent",    label = "Talent Alert",   desc = "Warns you when a talent you never want, such as reticle Earthquake, is in your build." },
    { key = "macro",     label = "Macro Spell Fix", desc = "Macro buttons for spells you don't know show the spell's icon, darkened, and its tooltip, like a plain spell button." },
    { key = "feast",     retailOnly = true, label = "Feast and Cauldron Timer", desc = "Countdown lines for feasts and cauldrons, with cauldron charges and how many you carry." },
    { key = "crest",     retailOnly = true, label = "Crest Quest",    desc = "Shows the crests you still need for your gear and how many runs of each kind of content would earn them." },
    { key = "demystify", label = "Demystify",      desc = "Explains Lua errors in plain language, with a copy box and a short history." },
    { key = "keys",      retailOnly = true, label = "Key Advisor", desc = "Reads your party's keystones and suggests one by score, gear and crests. Needs Details! installed." },
}

--------------------------------------------------------------------------
-- Game type
-- NyxKnacks also runs in World of Warcraft: Forever, where NK.IsForever is
-- true. Modules marked retailOnly need systems Forever does not have
-- (feasts and cauldrons, crests, Mythic+ keystones), so they are left out
-- of the module list there, and NyxKnacks_Forever.toc does not load their
-- files.
--------------------------------------------------------------------------

-- Returns true when the game is World of Warcraft: Forever. Forever is
-- project WOW_PROJECT_CAMELOT; WOW_PROJECT_FOREVER is checked too in case
-- the constant is renamed. Interface numbers 16000 to 19999 also mean
-- Forever.
function NK.DetectForever()
    local id = WOW_PROJECT_ID
    if id ~= nil then
        if WOW_PROJECT_CAMELOT ~= nil and id == WOW_PROJECT_CAMELOT then return true end
        if WOW_PROJECT_FOREVER ~= nil and id == WOW_PROJECT_FOREVER then return true end
    end
    if type(GetBuildInfo) == "function" then
        local ok, _, _, _, interface = pcall(GetBuildInfo)
        if ok and type(interface) == "number" and interface >= 16000 and interface < 20000 then
            return true
        end
    end
    return false
end

NK.IsForever = NK.DetectForever()

if NK.IsForever then
    local kept = {}
    for _, m in ipairs(NK.ModuleOrder) do
        if not m.retailOnly then kept[#kept + 1] = m end
    end
    NK.ModuleOrder = kept
end

-- Returns the label for a module key, or the key itself.
function NK.LabelFor(key)
    for _, m in ipairs(NK.ModuleOrder) do
        if m.key == key then return m.label end
    end
    return key
end

-- Returns the table for module key, creating it on first use.
function NK:Module(key)
    if not self.modules[key] then
        self.modules[key] = { key = key }
    end
    return self.modules[key]
end

--------------------------------------------------------------------------
-- Saved settings
-- NyxKnacksDB (per account) holds which modules are on, the main window's
-- position and the tab shown last. Saved variables are already loaded
-- when ADDON_LOADED fires, so modules can read these settings from their
-- own ADDON_LOADED handlers in any order.
--------------------------------------------------------------------------

-- Returns NyxKnacksDB, creating it and its fields if they are missing.
function NK:GetDB()
    if type(NyxKnacksDB) ~= "table" then NyxKnacksDB = {} end
    if type(NyxKnacksDB.enabled) ~= "table" then NyxKnacksDB.enabled = {} end
    return NyxKnacksDB
end

-- Returns true when the module is turned on. Every module is on until
-- the user turns it off.
function NK:IsEnabled(key)
    return self:GetDB().enabled[key] ~= false
end

-- Turns a module on or off. The change takes effect after /reload,
-- because a module sets itself up only when the game loads the addon.
function NK:SetEnabled(key, on)
    self:GetDB().enabled[key] = on and true or false
end

--------------------------------------------------------------------------
-- Tabs
-- A module registers its page with NK:RegisterTab. The main window
-- (Window.lua) builds a page the first time its tab is shown, by calling
-- def.build(page). def.onShow(page), when given, runs every time the tab
-- is shown.
--------------------------------------------------------------------------

NK.tabs = NK.tabs or {}

-- Stores the page definition for module key.
function NK:RegisterTab(key, def)
    def.key = key
    self.tabs[key] = def
end

--------------------------------------------------------------------------
-- Leaving edit mode
-- A module whose on-screen display can be unlocked or shown with sample
-- content registers a function with NK:OnEditEnd. Closing the NyxKnacks
-- window runs every registered function, so nothing stays unlocked or
-- showing samples after the window is gone.
--------------------------------------------------------------------------

NK.editEnders = NK.editEnders or {}

-- Adds a function to run when the window closes.
function NK:OnEditEnd(fn)
    if type(fn) == "function" then table.insert(self.editEnders, fn) end
end

-- Runs every registered function. An error in one does not stop the rest.
function NK:EndEditMode()
    for _, fn in ipairs(self.editEnders) do pcall(fn) end
end

-- Opens the main window on the given tab ("hub" or a module key).
function NK:OpenTab(key)
    if self.Window and self.Window.Open then
        self.Window:Open(key or "hub")
    end
end

-- Shows or hides the main window.
function NK:ToggleWindow()
    if self.Window and self.Window.Toggle then
        self.Window:Toggle()
    end
end

--------------------------------------------------------------------------
-- Appearance
-- The widget kit every NyxKnacks page is built from: a flat dark style
-- with thin borders, the same one NyxStudio uses, carried here in full so
-- NyxKnacks never needs NyxStudio. Only the accent differs: NyxStudio's
-- lines, tabs and marks run teal to violet, and these run from the
-- NyxKnacks banner's gold into the lavender of the potion in its emblem.
--
-- Controls take a getter and a setter. The getter returns the value to
-- show; the setter is called with the new value when the user changes
-- it. Every such control has :Refresh(), which redraws it from the
-- getter.
--------------------------------------------------------------------------

NK.UI = NK.UI or {}
local UI = NK.UI

UI.Stops = {
    { r = 0xf6, g = 0xd9, b = 0x8e }, -- gold
    { r = 0xe0, g = 0xa8, b = 0x6a }, -- amber
    { r = 0xd4, g = 0x8a, b = 0x96 }, -- rose
    { r = 0xb4, g = 0x96, b = 0xe6 }, -- lavender
}

-- Size of the page area of the main window, in pixels. Window.lua sizes
-- the window around it, and every page is laid out to it.
NK.PAGE_WIDTH, NK.PAGE_HEIGHT = 720, 548

-- The two ends of every gradient line, underline and check mark.
UI.A = { r = 0.965, g = 0.851, b = 0.557 }
UI.B = { r = 0.706, g = 0.588, b = 0.902 }

UI.FLAT = "Interface\\Buttons\\WHITE8x8"
UI.WINDOW_BG = { 0.06, 0.06, 0.06, 1 }
UI.PANEL_BG = { 0.09, 0.09, 0.10, 1 }
UI.PANEL_BORDER = { 0.16, 0.16, 0.18, 1 }
UI.BORDER = { 0, 0, 0, 1 }
UI.BUTTON_BG = { 0.02, 0.02, 0.02, 1 }
UI.BUTTON_BORDER = { 0.2, 0.2, 0.2, 1 }
UI.SELECTED_BG = { 0.17, 0.13, 0.06, 1 }
UI.SELECTED_BORDER = { 0.82, 0.64, 0.32, 1 }
UI.FIELD_BG = { 0.03, 0.03, 0.035, 1 }
UI.FIELD_BORDER = { 0.22, 0.22, 0.25, 1 }
UI.LABEL = { 0.62, 0.62, 0.66 }
UI.MUTED = { 0.5, 0.5, 0.54 }
UI.GOLD = { 1, 0.82, 0 }
UI.DISABLED_ALPHA = 0.4
local HOVER_FALLBACK = { 0.09, 0.52, 0.82, 1 }

-- Returns the color the fraction t (0 to 1) of the way from c1 to c2.
local function LerpColor(c1, c2, t)
    return {
        r = math.floor(c1.r + (c2.r - c1.r) * t + 0.5),
        g = math.floor(c1.g + (c2.g - c1.g) * t + 0.5),
        b = math.floor(c1.b + (c2.b - c1.b) * t + 0.5),
    }
end

-- Returns text with each character colored along UI.Stops (or the stops
-- given). Empty or non-string text is returned unchanged.
function UI.GradientText(text, stops)
    stops = stops or UI.Stops
    if type(text) ~= "string" or text == "" then return text end
    local n = #text
    if n <= 1 then
        local c = stops[1]
        return string.format("|cff%02x%02x%02x%s|r", c.r, c.g, c.b, text)
    end
    local segCount = #stops - 1
    local out = {}
    for i = 1, n do
        local t = (i - 1) / (n - 1)
        local segT = t * segCount
        local segIdx = math.min(math.floor(segT) + 1, segCount)
        local c = LerpColor(stops[segIdx], stops[segIdx + 1], segT - (segIdx - 1))
        out[i] = string.format("|cff%02x%02x%02x%s|r", c.r, c.g, c.b, text:sub(i, i))
    end
    return table.concat(out)
end

-- Fills texture t with a gradient from UI.A to UI.B at the given
-- opacities, left to right, or bottom to top with orientation "VERTICAL"
-- (which then puts UI.A at the top).
function UI.GradTex(t, alphaA, alphaB, orientation)
    local a, b = UI.A, UI.B
    alphaA, alphaB = alphaA or 1, alphaB or 1
    if orientation == "VERTICAL" then a, b, alphaA, alphaB = b, a, alphaB, alphaA end
    t:SetColorTexture(1, 1, 1, 1)
    pcall(t.SetGradient, t, orientation or "HORIZONTAL",
        CreateColor and CreateColor(a.r, a.g, a.b, alphaA) or { r = a.r, g = a.g, b = a.b, a = alphaA },
        CreateColor and CreateColor(b.r, b.g, b.b, alphaB) or { r = b.r, g = b.g, b = b.b, a = alphaB })
end

-- Returns ElvUI's engine table when ElvUI is loaded, or nil.
local function GetElvUI()
    local loaded = false
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, result = pcall(C_AddOns.IsAddOnLoaded, "ElvUI")
        loaded = ok and result
    end
    if not loaded or type(ElvUI) ~= "table" then return nil end
    return ElvUI[1]
end

-- Returns the border color for a hovered button: ElvUI's value color when
-- ElvUI is loaded, otherwise a blue.
function UI.HoverColor()
    local E = GetElvUI()
    local c = E and E.media and E.media.rgbvaluecolor
    if type(c) == "table" and type(c.r) == "number" then
        return c.r, c.g, c.b, 1
    end
    return unpack(HOVER_FALLBACK)
end

-- Gives a frame a flat background and a one-pixel border in the given
-- colors (the window colors when none are given).
function UI.Flat(frame, bg, border)
    pcall(frame.SetBackdrop, frame, { bgFile = UI.FLAT, edgeFile = UI.FLAT, edgeSize = 1 })
    pcall(frame.SetBackdropColor, frame, unpack(bg or UI.WINDOW_BG))
    pcall(frame.SetBackdropBorderColor, frame, unpack(border or UI.BORDER))
end

-- Gives a window ElvUI's default template when ElvUI is loaded, otherwise
-- the flat window style.
function UI.StyleWindow(frame)
    local E = GetElvUI()
    if E and frame.SetTemplate and pcall(frame.SetTemplate, frame, "Default") then
        return
    end
    UI.Flat(frame)
end

--------------------------------------------------------------------------
-- Text, headings and panels
--------------------------------------------------------------------------

-- Places f at x, y from the top left of parent and returns f.
function UI.At(f, parent, x, y)
    f:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    return f
end

-- Creates a text line that is not placed yet. width makes it wrap; color
-- is { r, g, b }.
function UI.Label(parent, text, font, color, width, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    if width then fs:SetWidth(width) end
    fs:SetJustifyH(justify or "LEFT")
    if color then fs:SetTextColor(unpack(color)) end
    fs:SetText(text)
    return fs
end

-- Creates a page heading in gradient text at the top left of page and
-- returns it.
function UI.Heading(page, text)
    return UI.At(UI.Label(page, UI.GradientText(text), "GameFontNormalLarge"), page, 0, 0)
end

-- Creates a block of wrapped gray text under anchor and returns it.
function UI.Text(page, anchor, text, width, yOffset)
    local fs = UI.Label(page, text, nil, UI.LABEL, width or 480)
    fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOffset or -8)
    return fs
end

-- Creates a section heading under anchor: gold text with a thin gradient
-- rule under it, w wide. Returns the text. What follows is placed under
-- it, UI.SECTION_GAP below.
UI.SECTION_GAP = -14
function UI.Section(parent, anchor, text, w, yOffset)
    local fs = UI.Label(parent, text, "GameFontNormal", nil, w)
    fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOffset or -16)
    fs:SetWordWrap(false)
    local rule = parent:CreateTexture(nil, "ARTWORK")
    UI.GradTex(rule, 0.55, 0)
    rule:SetSize(w, 1)
    rule:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -4)
    fs.rule = rule
    return fs
end

-- A gray label at x and the control at x + labelW on the same line, y
-- from the top of panel. Returns the label.
function UI.Row(panel, y, label, control, x, labelW)
    x, labelW = x or 0, labelW or 80
    local fs = UI.At(UI.Label(panel, label, nil, UI.LABEL), panel, x, y - 4)
    control:SetPoint("TOPLEFT", panel, "TOPLEFT", x + labelW, y)
    return fs
end

-- Creates a flat panel.
function UI.Panel(parent, w, h)
    local p = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    p:SetSize(w, h)
    UI.Flat(p, UI.PANEL_BG, UI.PANEL_BORDER)
    return p
end

-- Shows a tooltip with a title and wrapped text when the mouse is over
-- widget. text may be a function that returns the text. Keeps the
-- widget's own hover appearance.
function UI.Tooltip(widget, title, text)
    widget:HookScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        local body, bad = text, nil
        if type(text) == "function" then body, bad = text() end
        if body then GameTooltip:AddLine(body, 1, bad and 0.4 or 1, bad and 0.4 or 1, true) end
        GameTooltip:Show()
    end)
    widget:HookScript("OnLeave", function()
        if GameTooltip then GameTooltip:Hide() end
    end)
end

-- Gives a pop-up window frame the appearance of the main window: the flat
-- style, title in gradient text with a gray line of text beside it, a
-- gradient line under them and a Close button. Returns the gray text, the
-- Close button and the title.
function UI.DressWindow(frame, title, tag)
    UI.StyleWindow(frame)
    local name = UI.At(UI.Label(frame, UI.GradientText(title), "GameFontNormal"), frame, 12, -9)
    local tagText = UI.Label(frame, tag, nil, UI.MUTED)
    tagText:SetPoint("LEFT", name, "RIGHT", 10, 0)
    local line = frame:CreateTexture(nil, "ARTWORK")
    UI.GradTex(line, 0.8, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -30)
    line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -30)
    local close = UI.Button(frame, 60, 20, "Close")
    close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -5)
    close:SetScript("OnClick", function() frame:Hide() end)
    return tagText, close, name
end

--------------------------------------------------------------------------
-- Buttons and checkboxes
--------------------------------------------------------------------------

-- Creates a flat black button with a thin border and centered text. The
-- border lights up while the mouse is over it, and a disabled button is
-- drawn faded. btn:SetSelected(on) gives it the chosen appearance, which
-- also marks a page's main button. Callers that set their own OnEnter or
-- OnLeave call btn:HoverOn() and btn:HoverOff() from it.
function UI.Button(parent, width, height, text, selected)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    label:SetWordWrap(false)
    btn:SetFontString(label)
    btn:SetText(text)
    btn.selected = false
    function btn:SetSelected(on)
        self.selected = on and true or false
        UI.Flat(self, self.selected and UI.SELECTED_BG or UI.BUTTON_BG, self.selected and UI.SELECTED_BORDER or UI.BUTTON_BORDER)
    end
    function btn:HoverOn()
        if self:IsEnabled() then
            pcall(self.SetBackdropBorderColor, self, UI.HoverColor())
        end
    end
    function btn:HoverOff()
        pcall(self.SetBackdropBorderColor, self, unpack(self.selected and UI.SELECTED_BORDER or UI.BUTTON_BORDER))
    end
    btn:SetSelected(selected)
    btn:SetScript("OnEnter", btn.HoverOn)
    btn:SetScript("OnLeave", btn.HoverOff)
    btn:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    btn:SetScript("OnDisable", function(self)
        self:SetAlpha(UI.DISABLED_ALPHA)
        self:HoverOff()
    end)
    return btn
end

-- Creates a flat checkbox with a label to its right. getter returns the
-- current state; setter(state) is called when the box is clicked. Returns
-- the checkbox; checkbox:Refresh() redraws it from getter.
function UI.Check(parent, labelText, getter, setter)
    local box = CreateFrame("Button", nil, parent, "BackdropTemplate")
    box:SetSize(16, 16)
    UI.Flat(box, UI.BUTTON_BG, UI.BUTTON_BORDER)
    local mark = box:CreateTexture(nil, "OVERLAY")
    mark:SetPoint("TOPLEFT", box, "TOPLEFT", 3, -3)
    mark:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", -3, 3)
    UI.GradTex(mark, 1, 1)
    box.mark = mark
    local label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    label:SetPoint("LEFT", box, "RIGHT", 6, 0)
    label:SetText(labelText)
    box.label = label
    function box:Refresh()
        if getter() then self.mark:Show() else self.mark:Hide() end
    end
    box:SetScript("OnClick", function(self)
        setter(not getter())
        self:Refresh()
    end)
    box:SetScript("OnEnter", function(self) pcall(self.SetBackdropBorderColor, self, UI.HoverColor()) end)
    box:SetScript("OnLeave", function(self) pcall(self.SetBackdropBorderColor, self, unpack(UI.BUTTON_BORDER)) end)
    box:Refresh()
    return box
end

-- Creates a row of buttons sharing their edges, one of them chosen.
-- choices is a list of { value = v, text = t }. row.byValue holds the
-- buttons by value; row:Refresh() marks the one get returns.
function UI.Segment(parent, choices, get, set, eachW)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(#choices * (eachW - 1) + 1, 20)
    row.buttons, row.byValue = {}, {}
    for i, c in ipairs(choices) do
        local b = UI.Button(row, eachW, 20, c.text)
        b:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1) * (eachW - 1), 0)
        b:SetScript("OnClick", function()
            set(c.value)
            row:Refresh()
        end)
        b.value = c.value
        row.buttons[i] = b
        row.byValue[c.value] = b
    end
    function row:Refresh()
        UI.MarkChosen(self.buttons, get(), "value", self)
    end
    row:Refresh()
    return row
end

-- Marks the button in the list whose field equals value and unmarks the
-- rest. The chosen button sits above its neighbors so its whole border
-- shows; holder is the frame the buttons sit on.
function UI.MarkChosen(buttons, value, field, holder)
    local base = holder and holder:GetFrameLevel() or nil
    if type(base) ~= "number" then base = 1 end
    for _, b in ipairs(buttons) do
        local on = value ~= nil and b[field] == value
        b:SetSelected(on)
        b:SetFrameLevel(base + (on and 2 or 1))
    end
end

--------------------------------------------------------------------------
-- Tabs
-- Text tabs across the top of a page, w wide in all; the chosen one is
-- white and underlined in the gradient. onSelect(index) runs when one is
-- clicked. strip:Mark(index) draws one as chosen without running it.
--------------------------------------------------------------------------

function UI.SubTabs(parent, labels, onSelect, w)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetSize(w, 24)
    strip.buttons = {}
    local x = 0
    for i, label in ipairs(labels) do
        local width = math.max(52, 24 + 7 * #label)
        local b = CreateFrame("Button", nil, strip)
        b:SetSize(width, 24)
        b:SetPoint("TOPLEFT", strip, "TOPLEFT", x, 0)
        local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("CENTER", b, "CENTER", 0, 1)
        b:SetFontString(fs)
        b:SetText(label)
        b.label = fs
        local u = b:CreateTexture(nil, "OVERLAY")
        UI.GradTex(u, 1, 1)
        u:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 0)
        u:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, 0)
        u:SetHeight(2)
        b.underline = u
        b:SetScript("OnClick", function() onSelect(i) end)
        b:SetScript("OnEnter", function(self) if not self.selected then self.label:SetTextColor(1, 1, 1) end end)
        b:SetScript("OnLeave", function(self) if not self.selected then self.label:SetTextColor(unpack(UI.MUTED)) end end)
        strip.buttons[i] = b
        x = x + width + 2
    end
    local base = strip:CreateTexture(nil, "ARTWORK")
    base:SetColorTexture(0.2, 0.2, 0.23, 1)
    base:SetSize(w, 1)
    base:SetPoint("TOPLEFT", strip, "BOTTOMLEFT", 0, 0)
    function strip:Mark(i)
        for j, b in ipairs(self.buttons) do
            b.selected = j == i
            pcall(b.SetNormalFontObject, b, b.selected and "GameFontHighlight" or "GameFontNormalSmall")
            if b.selected then
                b.label:SetTextColor(1, 1, 1)
                b.underline:Show()
            else
                b.label:SetTextColor(unpack(UI.MUTED))
                b.underline:Hide()
            end
        end
    end
    strip:Mark(1)
    return strip
end

--------------------------------------------------------------------------
-- Scroll bar
-- A thin bar down the right side of a list that draws only the rows in
-- view: a dark track with a light thumb, shown only when the entries
-- don't all fit. onScroll(offset) runs when the thumb is dragged;
-- bar:Update(offset, visible, total) sets it from the list.
--------------------------------------------------------------------------

UI.SCROLL_BAR_ROOM = 12

function UI.ScrollBar(list, onScroll)
    local bar = CreateFrame("Slider", nil, list, "BackdropTemplate")
    bar:SetOrientation("VERTICAL")
    bar:SetPoint("TOPRIGHT", list, "TOPRIGHT", 0, 0)
    bar:SetPoint("BOTTOMRIGHT", list, "BOTTOMRIGHT", 0, 0)
    bar:SetWidth(6)
    UI.Flat(bar, { 0.12, 0.12, 0.14, 1 }, { 0.12, 0.12, 0.14, 1 })
    local thumb = bar:CreateTexture(nil, "OVERLAY")
    thumb:SetColorTexture(0.55, 0.55, 0.6, 1)
    thumb:SetSize(6, 30)
    bar:SetThumbTexture(thumb)
    bar:SetMinMaxValues(0, 0)
    bar:SetValueStep(1)
    pcall(bar.SetObeyStepOnDrag, bar, true)
    bar:Hide()
    local updating = false
    bar:SetScript("OnValueChanged", function(_, v)
        if not updating then onScroll(math.floor((v or 0) + 0.5)) end
    end)
    function bar:Update(offset, visible, total)
        local most = math.max(0, total - visible)
        updating = true
        self:SetMinMaxValues(0, most)
        self:SetValue(offset)
        updating = false
        if most > 0 then self:Show() else self:Hide() end
    end
    return bar
end

--------------------------------------------------------------------------
-- Menus
-- A menu button shows the current choice and a small down triangle. A
-- click opens the list of choices under it; a click on a choice picks it
-- and closes the list. choices is a list of { value = v, text = t } or a
-- function returning one. A choice can also carry font, a font file path,
-- and sample, a few letters drawn in that font at the right of its row.
--------------------------------------------------------------------------

-- Height of the menu button and of each row in its list.
local MENU_ROW = 20
-- Size of the text in a row drawn in its own font.
local MENU_FONT_SIZE = 12
-- The open list widens to fit its longest choice, up to this.
local MENU_MAX_WIDTH = 480

local openMenu

-- Closes the menu list that is open, if any.
function UI.CloseMenu()
    if openMenu then openMenu:Hide() end
    openMenu = nil
end

-- Returns the list of choices, calling choices when it is a function.
local function ChoiceList(choices)
    if type(choices) == "function" then return choices() or {} end
    return choices or {}
end

-- Draws a menu row in the font of its choice, or in the standard font.
local function SetRowFont(fs, font)
    fs:SetFontObject("GameFontNormalSmall")
    if type(font) == "string" and font ~= "" then
        pcall(fs.SetFont, fs, font, MENU_FONT_SIZE, "")
    end
end

-- Returns the width text takes on one line in the measuring font string
-- fs, or 0 when the game gives none.
local function MeasuredWidth(fs, text, font)
    SetRowFont(fs, font)
    fs:SetText(text or "")
    local ok, w = pcall(function() return fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth() end)
    return ok and type(w) == "number" and w or 0
end

-- Creates a menu button of width w. get() returns the current value;
-- set(value) runs when a choice is picked. opts (optional): maxRows, the
-- most choices the open list shows at once (the mouse wheel over the list
-- scrolls the rest, and a thin bar on its right shows where it is), and
-- shortText(text), which shortens the text shown on the button. Returns
-- the button; button:Refresh() redraws it from get.
function UI.Dropdown(parent, w, choices, get, set, opts)
    opts = opts or {}
    local maxRows = tonumber(opts.maxRows)
    local b = CreateFrame("Button", nil, parent, "BackdropTemplate")
    b:SetSize(w, MENU_ROW)
    UI.Flat(b, UI.BUTTON_BG, UI.BUTTON_BORDER)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("LEFT", b, "LEFT", 8, 0)
    fs:SetPoint("RIGHT", b, "RIGHT", -20, 0)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    b.text = fs
    -- The down triangle, drawn as four lines that get shorter.
    for i, wd in ipairs({ 7, 5, 3, 1 }) do
        local t = b:CreateTexture(nil, "OVERLAY")
        t:SetColorTexture(0.75, 0.75, 0.8, 1)
        t:SetSize(wd, 1)
        t:SetPoint("TOP", b, "TOPRIGHT", -11, -8 - i)
    end
    function b:Refresh()
        local v = get()
        local shown = ""
        for _, c in ipairs(ChoiceList(choices)) do
            if c.value == v then shown = c.text end
        end
        if shown == "" and v ~= nil and type(v) ~= "table" then shown = tostring(v) end
        if type(opts.shortText) == "function" then shown = opts.shortText(shown) end
        self.text:SetText(shown)
    end
    b:SetScript("OnEnter", function(self) pcall(self.SetBackdropBorderColor, self, UI.HoverColor()) end)
    b:SetScript("OnLeave", function(self) pcall(self.SetBackdropBorderColor, self, unpack(UI.BUTTON_BORDER)) end)
    b:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    b:SetScript("OnDisable", function(self) self:SetAlpha(UI.DISABLED_ALPHA) end)
    b:SetScript("OnClick", function(self)
        if openMenu and openMenu.owner == self then UI.CloseMenu() return end
        UI.CloseMenu()
        local list = ChoiceList(choices)
        local menu = self.menu
        if not menu then
            -- The list sits above every window, the way the game's own
            -- menus do, so it is never hidden behind the window it opened from.
            menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
            UI.Flat(menu, UI.PANEL_BG, UI.SELECTED_BORDER)
            menu:SetFrameStrata("FULLSCREEN_DIALOG")
            menu:SetClampedToScreen(true)
            menu:EnableMouse(true)
            menu:EnableMouseWheel(true)
            menu.rows = {}
            menu.owner = self
            menu.measure = menu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            menu.measure:Hide()
            self.menu = menu
            -- The list closes with its window.
            self:HookScript("OnHide", function() if openMenu == menu then UI.CloseMenu() end end)
        end
        local current = get()
        local widest = 0
        for _, c in ipairs(list) do
            local need = MeasuredWidth(menu.measure, c.text)
            if c.sample then need = need + 16 + MeasuredWidth(menu.measure, c.sample, c.font) end
            widest = math.max(widest, need)
        end
        local width = math.max(self:GetWidth() or w, math.min(MENU_MAX_WIDTH, math.ceil(widest) + 24))
        local shown = (maxRows and #list > maxRows) and maxRows or #list
        local owner = self
        -- Fills the rows with the choices from offset + 1 on.
        local function fill(offset)
            menu.offset = offset
            for i = 1, shown do
                local c = list[offset + i]
                local row = menu.rows[i]
                if not row then
                    row = UI.Button(menu, width - 4, MENU_ROW, "")
                    row:SetPoint("TOPLEFT", menu, "TOPLEFT", 2, -2 - (i - 1) * MENU_ROW)
                    local rowText = row:GetFontString()
                    rowText:SetJustifyH("LEFT")
                    rowText:SetWordWrap(false)
                    -- A sample of the choice's font, on the right of the row.
                    local sample = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    sample:SetPoint("RIGHT", row, "RIGHT", -6, 0)
                    sample:SetJustifyH("RIGHT")
                    row.sample = sample
                    menu.rows[i] = row
                end
                row:SetWidth(width - (shown < #list and 8 or 4))
                local rowText = row:GetFontString()
                rowText:ClearAllPoints()
                rowText:SetPoint("LEFT", row, "LEFT", 6, 0)
                if c.sample then
                    -- The name is drawn in the standard font and a sample in
                    -- the choice's font, so a font without letters for its
                    -- own name still has a readable name.
                    SetRowFont(rowText, nil)
                    SetRowFont(row.sample, c.font)
                    row.sample:SetText(c.sample)
                    row.sample:Show()
                    rowText:SetPoint("RIGHT", row.sample, "LEFT", -6, 0)
                else
                    SetRowFont(rowText, c.font)
                    row.sample:SetText("")
                    row.sample:Hide()
                    rowText:SetPoint("RIGHT", row, "RIGHT", -6, 0)
                end
                row:SetText(c.text)
                row:SetSelected(c.value == current)
                row.value = c.value
                row:SetScript("OnClick", function()
                    UI.CloseMenu()
                    set(c.value)
                    owner:Refresh()
                end)
                row:Show()
            end
            for i = shown + 1, #menu.rows do menu.rows[i]:Hide() end
            if menu.scrollThumb then
                local trackH = shown * MENU_ROW
                local thumbH = math.max(12, math.floor(trackH * shown / #list))
                local maxOff = #list - shown
                local y = maxOff > 0 and math.floor((trackH - thumbH) * offset / maxOff) or 0
                menu.scrollThumb:SetHeight(thumbH)
                menu.scrollThumb:ClearAllPoints()
                menu.scrollThumb:SetPoint("TOPRIGHT", menu, "TOPRIGHT", -2, -2 - y)
                if shown < #list then menu.scrollThumb:Show() else menu.scrollThumb:Hide() end
            end
        end
        if shown < #list then
            if not menu.scrollThumb then
                local thumb = menu:CreateTexture(nil, "OVERLAY")
                thumb:SetColorTexture(0.55, 0.55, 0.6, 1)
                thumb:SetWidth(3)
                menu.scrollThumb = thumb
            end
            local start = 0
            for i, c in ipairs(list) do
                if c.value == current then start = i - 1 end
            end
            -- The list opens at its top unless the current choice would
            -- be out of view; then that choice is the top row.
            if start < shown then start = 0 end
            fill(math.max(0, math.min(#list - shown, start)))
        else
            fill(0)
        end
        menu:SetScript("OnMouseWheel", function(_, delta)
            if shown >= #list then return end
            fill(math.max(0, math.min(#list - shown, (menu.offset or 0) - delta * 3)))
        end)
        menu:SetSize(width, shown * MENU_ROW + 4)
        menu:ClearAllPoints()
        menu:SetPoint("TOPLEFT", self, "BOTTOMLEFT", 0, -2)
        menu:Show()
        if type(menu.Raise) == "function" then menu:Raise() end
        openMenu = menu
    end)
    b:Refresh()
    return b
end

--------------------------------------------------------------------------
-- Escape
-- Escape closes the main window without the game's own list of windows
-- (UISpecialFrames), because the game hides every window in that list
-- whenever a center panel opens (the talents, the spellbook). Nothing is
-- added to the game's Escape handling either: addon code that changes it
-- can taint it, and the game then blocks it. Instead a small invisible
-- child frame takes the keyboard while the window is shown. Out of combat
-- it keeps Escape and passes every other key on to the game. In combat the
-- game does not let addon code keep keys (SetPropagateKeyboardInput is
-- restricted), so every key, Escape too, passes on and the window stays
-- open. NyxStudio's windows and NyxNexus work the same way.
--------------------------------------------------------------------------

-- Returns true while the player is in combat.
local function InCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- Cancels a NyxKnacks question box (a StaticPopup whose name starts with
-- "NYXKNACKS") that is on screen, so Escape answers the question before it
-- closes the window behind it. Returns true when one was cancelled.
local function CancelOpenPopup()
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Visible) ~= "function" then return false end
    for which in pairs(StaticPopupDialogs) do
        if type(which) == "string" and which:find("^NYXKNACKS") then
            local ok, shown = pcall(StaticPopup_Visible, which)
            if ok and shown then
                if type(StaticPopup_Hide) == "function" then pcall(StaticPopup_Hide, which) end
                return true
            end
        end
    end
    return false
end

-- Does what one press of Escape does while window is shown: cancels an
-- open question, or closes an open menu, or hides the window.
local function EscapeStep(window)
    if CancelOpenPopup() then return end
    if openMenu then UI.CloseMenu() return end
    window:Hide()
end

-- Makes Escape close window. The keyboard frame is made outside combat (in
-- combat, once the fight ends), and sits in the lowest strata so the
-- game's own dialogs get Escape before it. It is kept as
-- window.escapeCatcher.
function UI.CloseOnEscape(window)
    if rawget(window, "escapeCatcher") then return end
    if InCombat() then
        if rawget(window, "escapeWaiter") then return end
        local waiter = CreateFrame("Frame")
        window.escapeWaiter = waiter
        waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        waiter:SetScript("OnEvent", function(self)
            self:UnregisterAllEvents()
            window.escapeWaiter = nil
            UI.CloseOnEscape(window)
        end)
        return
    end
    local catcher = CreateFrame("Frame", nil, window)
    catcher:SetFrameStrata("BACKGROUND")
    catcher:SetSize(1, 1)
    catcher:SetPoint("TOPLEFT", window, "TOPLEFT", 0, 0)
    -- Lets keys pass on to the game (on) or keeps them, outside combat only.
    local function PassKeys(on)
        if not InCombat() then pcall(catcher.SetPropagateKeyboardInput, catcher, on and true or false) end
    end
    PassKeys(true)
    pcall(catcher.EnableKeyboard, catcher, true)
    catcher:SetScript("OnKeyDown", function(_, key)
        if InCombat() then return end
        if key ~= "ESCAPE" then PassKeys(true) return end
        PassKeys(false)
        EscapeStep(window)
        -- Keys pass on again from the next frame, so the catcher never
        -- keeps keys when combat starts.
        if C_Timer and C_Timer.After then C_Timer.After(0, function() PassKeys(true) end) end
    end)
    -- Combat is about to start: keys pass on, whatever happened last.
    catcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    catcher:SetScript("OnEvent", function() PassKeys(true) end)
    window.escapeCatcher = catcher
end

--------------------------------------------------------------------------
-- On-screen display settings
-- The pieces shared by the pages that style something shown on screen
-- (the Talent Alert banner, the ready check line and the feast list): a
-- preview panel at the top, then two columns of settings.
--------------------------------------------------------------------------

UI.COLUMN_GAP = 24
-- Longest font name shown on the font menu button before it is shortened.
local FONT_NAME_MAX = 26
-- Width of the font menu button, and the most fonts its list shows at once.
local FONT_MENU_WIDTH = 200
local FONT_MENU_ROWS = 12
-- Width of the Small, Medium and Large buttons.
local SIZE_BUTTON_WIDTH = 67

-- Returns a font name short enough for the font menu button.
local function ShortFontName(name)
    if #name > FONT_NAME_MAX then return name:sub(1, FONT_NAME_MAX - 3) .. "..." end
    return name
end

-- Creates the preview panel under anchor, w wide, tall enough for a
-- sample sampleHeight tall. The sample is placed with
-- SetPoint("LEFT", panel, "LEFT", 14, 0).
function UI.PreviewPanel(parent, anchor, w, sampleHeight)
    local panel = UI.Panel(parent, w, sampleHeight + 20)
    panel:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -12)
    return panel
end

-- Creates two columns, h tall, side by side under anchor and w wide in
-- all. Returns the left one, the right one and the width of each.
function UI.Columns(parent, anchor, w, h)
    local colW = math.floor((w - UI.COLUMN_GAP) / 2)
    local left = CreateFrame("Frame", nil, parent)
    left:SetSize(colW, h)
    left:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, -16)
    local right = CreateFrame("Frame", nil, parent)
    right:SetSize(colW, h)
    right:SetPoint("TOPLEFT", left, "TOPRIGHT", UI.COLUMN_GAP, 0)
    return left, right, colW
end

-- Creates a section heading at the top of column, w wide.
function UI.ColumnSection(column, text, w)
    local top = CreateFrame("Frame", nil, column)
    top:SetSize(1, 1)
    top:SetPoint("BOTTOMLEFT", column, "TOPLEFT", 0, 0)
    return UI.Section(column, top, text, w, 0)
end

-- Fills column (w wide) with the Appearance settings: text size, font,
-- Show icons and icon size. display is the Feast and Cauldron Timer's
-- Display, which holds the size and font lists; look() returns the
-- appearance in use (textSize, iconSize, fontName); showIcons() returns
-- the Show icons setting; the set functions take the new value. Returns
-- a table of the controls: textSize and iconSize (UI.Segment), font
-- (UI.Dropdown), icons (UI.Check), and Refresh().
function UI.AppearanceSettings(column, w, display, look, showIcons, setTextSize, setFont, setShowIcons, setIconSize)
    UI.ColumnSection(column, "Appearance", w)
    local sizes = {}
    for _, key in ipairs(display.SIZE_ORDER) do sizes[#sizes + 1] = { value = key, text = display.SIZES[key].label } end
    local set = {}
    set.textSize = UI.Segment(column, sizes, function() return look().textSize end, setTextSize, SIZE_BUTTON_WIDTH)
    UI.Row(column, -28, "Text size", set.textSize)
    set.font = UI.Dropdown(column, FONT_MENU_WIDTH, function() return display.FontChoices() end,
        function() return look().fontName end, setFont,
        { maxRows = FONT_MENU_ROWS, shortText = ShortFontName })
    UI.Row(column, -56, "Font", set.font)
    set.icons = UI.Check(column, "Show icons", showIcons, setShowIcons)
    UI.Row(column, -84, "Icons", set.icons)
    set.iconSize = UI.Segment(column, sizes, function() return look().iconSize end, setIconSize, SIZE_BUTTON_WIDTH)
    UI.Row(column, -112, "Icon size", set.iconSize)
    function set:Refresh()
        self.textSize:Refresh()
        self.font:Refresh()
        self.icons:Refresh()
        self.iconSize:Refresh()
    end
    return set
end

--------------------------------------------------------------------------
-- Dev Tools
-- NyxBuilds, the window layout builder, is a separate addon. The Home tab's
-- Dev Tools button opens it when it is loaded.
--------------------------------------------------------------------------

-- Returns true when NyxBuilds is loaded.
function NK.IsBuildsLoaded()
    if C_AddOns and C_AddOns.IsAddOnLoaded then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "NyxBuilds")
        return ok and loaded and true or false
    end
    return false
end

-- Opens NyxBuilds through its slash command handler.
function NK.OpenBuilds()
    local handler = SlashCmdList and SlashCmdList["NYXBUILDS"]
    if NK.IsBuildsLoaded() and type(handler) == "function" then
        handler("")
    else
        NK.Print("NyxBuilds isn't loaded on this character.")
    end
end

--------------------------------------------------------------------------
-- Slash command
-- /knacks or /nk with nothing after it opens or closes the window. A
-- module key or label word after it opens that tab.
--------------------------------------------------------------------------

-- Returns "/knacks talent or demystify" style text listing the
-- tab words of the modules this game has.
function NK.TabWordsText()
    local words = {}
    for _, m in ipairs(NK.ModuleOrder) do words[#words + 1] = m.key end
    if #words == 0 then return "/knacks home" end
    if #words == 1 then return "/knacks " .. words[1] end
    return "/knacks " .. table.concat(words, ", ", 1, #words - 1) .. " or " .. words[#words]
end

local TAB_WORDS = {
    home = "hub", hub = "hub", talent = "talent", talents = "talent", feast = "feast", feasts = "feast",
    cauldron = "feast", crest = "crest", crests = "crest", upgrades = "crest",
    quest = "crest", crestquest = "crest",
    demystify = "demystify", errors = "demystify", keys = "keys", key = "keys",
    macro = "macro", macros = "macro", msf = "macro",
}

SLASH_NYXKNACKS1 = "/knacks"
SLASH_NYXKNACKS2 = "/nk"
SlashCmdList["NYXKNACKS"] = function(msg)
    local word = strtrim and strtrim(msg or ""):lower() or (msg or ""):lower()
    if word == "" then
        NK:ToggleWindow()
    elseif TAB_WORDS[word] then
        NK:OpenTab(TAB_WORDS[word])
    else
        NK.Print("/knacks opens or closes the window. /knacks home opens the Home tab. " .. NK.TabWordsText() .. " opens that tab.")
    end
end

-- Addon menu (the button by the minimap): clicking the NyxKnacks entry
-- opens or closes the window. The .toc names this function.
function NyxKnacks_OnAddonCompartmentClick()
    NK:ToggleWindow()
end
