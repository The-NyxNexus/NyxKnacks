-- NyxKnacks/Core.lua
-- Last updated: December 7, 2026 12:33am Pacific
--
-- Shared core for NyxKnacks: the module list, the saved settings that
-- turn each module on or off, the tab registry the main window is built
-- from, the flat look shared by every page, and the /knacks command.
-- This file loads first; every module file uses what it defines.

local ADDON_NAME, NK = ...
-- Most recent edit time of this addon's files, shown on the Home tab.
NyxNexus_LastUpdated = NyxNexus_LastUpdated or {}
NyxNexus_LastUpdated[ADDON_NAME] = "2026-12-06 19:10"

-- Version shown on the Home tab page. It matches the "## Version:" line in
-- NyxKnacks.toc.
NK.Version = "1.0.0"

--------------------------------------------------------------------------
-- Chat output
--------------------------------------------------------------------------

-- The prefix is "NyxKnacks" in the gradient; it is made on first use,
-- after the look section below has defined the colors.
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
-- Look
-- Flat dark style with thin borders that matches ElvUI. The gradient text
-- runs from the NyxKnacks banner's gold into the rose and lavender of the
-- aurora potion in its emblem: gold, amber, rose, lavender.
--------------------------------------------------------------------------

NK.UI = NK.UI or {}
local UI = NK.UI

UI.Stops = {
    { r = 0xf6, g = 0xd9, b = 0x8e }, -- gold
    { r = 0xe0, g = 0xa8, b = 0x6a }, -- amber
    { r = 0xd4, g = 0x8a, b = 0x96 }, -- rose
    { r = 0xb4, g = 0x96, b = 0xe6 }, -- lavender
}

UI.FLAT = "Interface\\Buttons\\WHITE8x8"
UI.WINDOW_BG = { 0.06, 0.06, 0.06, 1 }
UI.PANEL_BG = { 0.09, 0.09, 0.09, 1 }
UI.BORDER = { 0, 0, 0, 1 }
UI.BUTTON_BG = { 0.02, 0.02, 0.02, 1 }
UI.BUTTON_BORDER = { 0.2, 0.2, 0.2, 1 }
UI.SELECTED_BG = { 0.12, 0.10, 0.20, 1 }
local HOVER_FALLBACK = { 0.09, 0.52, 0.82, 1 }
local DISABLED_ALPHA = 0.4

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

-- Gives the main window ElvUI's default template when ElvUI is loaded,
-- otherwise the flat window style.
function UI.StyleWindow(frame)
    local E = GetElvUI()
    if E and frame.SetTemplate and pcall(frame.SetTemplate, frame, "Default") then
        return
    end
    UI.Flat(frame)
end

-- Creates a flat black button with a thin border and centered text. The
-- border lights up while the mouse is over it, and a disabled button is
-- drawn faded. Callers that set their own OnEnter or OnLeave call
-- btn:HoverOn() and btn:HoverOff() from it.
function UI.Button(parent, width, height, text, fontObject)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    UI.Flat(btn, UI.BUTTON_BG, UI.BUTTON_BORDER)
    local label = btn:CreateFontString(nil, "OVERLAY", fontObject or "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn:SetFontString(label)
    btn:SetText(text)
    function btn:HoverOn()
        if self:IsEnabled() then
            pcall(self.SetBackdropBorderColor, self, UI.HoverColor())
        end
    end
    function btn:HoverOff()
        pcall(self.SetBackdropBorderColor, self, unpack(UI.BUTTON_BORDER))
    end
    btn:SetScript("OnEnter", btn.HoverOn)
    btn:SetScript("OnLeave", btn.HoverOff)
    btn:SetScript("OnEnable", function(self) self:SetAlpha(1) end)
    btn:SetScript("OnDisable", function(self)
        self:SetAlpha(DISABLED_ALPHA)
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
    mark:SetColorTexture(0.6, 0.4, 1, 1)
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

--------------------------------------------------------------------------
-- Menus
-- A menu button shows the current choice and a small down triangle. A
-- click opens the list of choices under it; a click on a choice picks it
-- and closes the list. choices is a list of { value = v, text = t } or a
-- function returning one. A choice can also carry font, a font file path,
-- to draw its row in that font (an empty path keeps the standard font).
--------------------------------------------------------------------------

-- Height of the menu button and of each row in its list.
local MENU_ROW = 20
-- Text colors of the chosen row and of the others.
local MENU_CHOSEN_TEXT = { 1, 1, 1 }
local MENU_TEXT = { 1, 0.82, 0 }
-- Size of the text in a row drawn in its own font.
local MENU_FONT_SIZE = 12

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
    b:SetScript("OnDisable", function(self) self:SetAlpha(DISABLED_ALPHA) end)
    b:SetScript("OnClick", function(self)
        if openMenu and openMenu.owner == self then UI.CloseMenu() return end
        UI.CloseMenu()
        local list = ChoiceList(choices)
        local menu = self.menu
        if not menu then
            -- The list sits above every window, the way the game's own
            -- menus do, so it is never hidden behind the window it opened from.
            menu = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
            UI.Flat(menu, UI.PANEL_BG, UI.BUTTON_BORDER)
            menu:SetFrameStrata("FULLSCREEN_DIALOG")
            menu:SetClampedToScreen(true)
            menu:EnableMouse(true)
            menu:EnableMouseWheel(true)
            menu.rows = {}
            menu.owner = self
            self.menu = menu
            -- The list closes with its window.
            self:HookScript("OnHide", function() if openMenu == menu then UI.CloseMenu() end end)
        end
        local current = get()
        local width = self:GetWidth() or w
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
                    rowText:ClearAllPoints()
                    rowText:SetPoint("LEFT", row, "LEFT", 6, 0)
                    rowText:SetPoint("RIGHT", row, "RIGHT", -6, 0)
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
                local chosen = c.value == current
                pcall(row.SetBackdropColor, row, unpack(chosen and UI.SELECTED_BG or UI.BUTTON_BG))
                local tc = chosen and MENU_CHOSEN_TEXT or MENU_TEXT
                rowText:SetTextColor(tc[1], tc[2], tc[3])
                row.sample:SetTextColor(tc[1], tc[2], tc[3])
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

-- Creates a page heading in gradient text at the top left of page and
-- returns it.
function UI.Heading(page, text)
    local fs = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    fs:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    fs:SetText(UI.GradientText(text))
    return fs
end

-- Creates a block of wrapped body text under anchor and returns it.
function UI.Text(page, anchor, text, width, yOffset)
    local fs = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", 0, yOffset or -8)
    fs:SetWidth(width or 480)
    fs:SetJustifyH("LEFT")
    fs:SetText(text)
    return fs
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
