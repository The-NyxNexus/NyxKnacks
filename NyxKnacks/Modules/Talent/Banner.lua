-- NyxKnacks/Modules/Talent/Banner.lua
-- Last updated: December 5, 2026 2:08pm Pacific
--
-- The Talent Alert banner: the warning lines near the top of the screen.
-- Each line shows the warning in the chosen look (text size, font, the
-- spell's icon on both sides and icon size), and, when the spell sits in
-- a choice node, a button that swaps the node to its other option. Under
-- the lines a Mute button offers "Until I leave this instance" and "Until
-- I log out or reload". The banner stays up while the mouse is on one of
-- its buttons. The size and font lists come from the Feast and Cauldron
-- Timer's Display.lua. The settings live in NyxKnacksTalentDB.banner; the
-- controls are on the Alert view of the Talent Alert tab, built in Tab.lua.

local ADDON_NAME, NK = ...
local AS = NK:Module("talent")
local UI = NK.UI

AS.Banner = AS.Banner or {}
local AB = AS.Banner

-- Seconds the banner stays fully shown, then seconds it takes to fade.
AB.HOLD = 6
AB.FADE = 2
-- Warnings that arrive within this many seconds of the banner appearing
-- are added under it instead of replacing it.
AB.JOIN = 1
-- The most warning lines the banner holds at once.
AB.MAX_LINES = 4
-- Distance from the top of the screen to the banner.
AB.TOP_OFFSET = 160
-- Space between parts of a line, between lines and around the buttons.
local GAP = 6
local LINE_GAP = 4
local BUTTON_HEIGHT = 20
-- Width of the Mute button and of each mute choice.
local MUTE_WIDTH = 60
local MUTE_CHOICE_WIDTH = 190
-- Room added to a swap button's text width for its border.
local BUTTON_PAD = 28
-- Question mark icon, used when a spell has no icon.
local QUESTION_MARK = 134400

AB.DEFAULTS = {
    textSize = "medium",
    font = "Friz Quadrata",
    showIcons = true,
    iconSize = "medium",
}

-- Returns the Feast and Cauldron Timer's display table.
local function FD()
    return NK:Module("feast").Display
end

-- Returns true while the player is in combat.
local function InCombat()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, inCombat = pcall(InCombatLockdown)
    return ok and inCombat == true
end

--------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------

-- Fills in NyxKnacksTalentDB.banner and sets AB.db. A size the display
-- does not know goes back to the default.
function AB.InitDB()
    NyxKnacksTalentDB = NyxKnacksTalentDB or {}
    if type(NyxKnacksTalentDB.banner) ~= "table" then NyxKnacksTalentDB.banner = {} end
    local db = NyxKnacksTalentDB.banner
    local sizes = FD().SIZES
    if type(db.textSize) ~= "string" or not sizes[db.textSize] then db.textSize = AB.DEFAULTS.textSize end
    if type(db.iconSize) ~= "string" or not sizes[db.iconSize] then db.iconSize = AB.DEFAULTS.iconSize end
    if type(db.showIcons) ~= "boolean" then db.showIcons = AB.DEFAULTS.showIcons end
    if type(db.font) ~= "string" or db.font == "" then db.font = AB.DEFAULTS.font end
    AB.db = db
    return db
end

-- Returns the settings, creating them first when needed.
local function DB()
    return AB.db or AB.InitDB()
end

--------------------------------------------------------------------------
-- Appearance
--------------------------------------------------------------------------

AB.look = { version = 0 }

-- Reads the saved appearance into AB.look.
function AB.ApplyLook()
    local db = DB()
    local display = FD()
    local look = AB.look
    look.textSize = db.textSize
    look.iconSize = db.iconSize
    look.showIcons = db.showIcons ~= false
    look.text = display.SIZES[look.textSize].text
    look.icon = display.SIZES[look.iconSize].icon
    look.lineHeight = display.LineHeight(look.textSize, look.iconSize, look.showIcons)
    look.fontName, look.fontPath = display.ResolveFont(db.font)
    look.version = look.version + 1
    return look
end

-- Remembers a font string's starting font file and flags.
local function RememberBaseFont(fs)
    local ok, path, _, flags = pcall(fs.GetFont, fs)
    fs.nkBasePath = (ok and type(path) == "string" and path ~= "") and path or "Fonts\\FRIZQT__.TTF"
    fs.nkBaseFlags = (ok and type(flags) == "string") and flags or ""
end

-- Sets a font string to the chosen font and size, falling back to its
-- starting file when the game refuses the chosen one.
local function ApplyFont(fs, size)
    local path = AB.look.fontPath or fs.nkBasePath
    local ok, result = pcall(fs.SetFont, fs, path, size, fs.nkBaseFlags)
    if not ok or result == false then
        pcall(fs.SetFont, fs, fs.nkBasePath, size, fs.nkBaseFlags)
    end
end

-- Returns the width a font string needs for its text.
local function TextWidth(fs, text, size)
    if fs then
        local ok, w = pcall(fs.GetStringWidth, fs)
        if ok and type(w) == "number" and w > 0 then return w end
    end
    return #(text or "") * 7 * (size or 12) / 12
end

-- Returns the spell's icon, or a question mark.
local function SpellIcon(spellID)
    if type(spellID) == "number" and C_Spell and type(C_Spell.GetSpellTexture) == "function" then
        local ok, icon = pcall(C_Spell.GetSpellTexture, spellID)
        if ok and icon then return icon end
    end
    return QUESTION_MARK
end

--------------------------------------------------------------------------
-- The banner frame
-- The banner itself never takes the mouse, so clicks pass through it;
-- only its buttons do. Every part is made directly on the banner frame.
--------------------------------------------------------------------------

-- Keeps the banner up while the mouse is on one of its buttons.
local function HoldWhileHovered(btn)
    btn:HookScript("OnEnter", function() AB.hovered = true end)
    btn:HookScript("OnLeave", function() AB.hovered = false end)
end

-- Fades the banner out after AB.HOLD seconds and hides it at the end.
local function OnUpdate(self, elapsed)
    if AB.hovered then
        self.age = math.min(self.age, AB.HOLD)
        self:SetAlpha(1)
        return
    end
    self.age = self.age + (elapsed or 0)
    if self.age >= AB.HOLD + AB.FADE then
        self:Hide()
    elseif self.age > AB.HOLD then
        self:SetAlpha(1 - (self.age - AB.HOLD) / AB.FADE)
    end
end

-- Creates line i's parts (two icons, the text and the swap button) once.
local function LineParts(root, i)
    root.parts = root.parts or {}
    local p = root.parts[i]
    if p then return p end
    p = {}
    p.leftIcon = root:CreateTexture(nil, "ARTWORK")
    p.rightIcon = root:CreateTexture(nil, "ARTWORK")
    p.text = root:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    RememberBaseFont(p.text)
    p.swap = UI.Button(root, 120, BUTTON_HEIGHT, "")
    p.swap:SetScript("OnClick", function() AB.SwapLine(i) end)
    HoldWhileHovered(p.swap)
    p.lookVersion = -1
    root.parts[i] = p
    return p
end

-- Creates the banner frame once, with its Mute button and the two mute
-- choices.
function AB.Build()
    if AB.root then return AB.root end
    local root = CreateFrame("Frame", "NyxKnacksTalentBanner", UIParent)
    root:SetSize(400, 80)
    root:SetPoint("TOP", UIParent, "TOP", 0, -AB.TOP_OFFSET)
    root:SetFrameStrata("HIGH")
    root:EnableMouse(false)
    root.age = 0
    root:SetScript("OnUpdate", OnUpdate)

    root.mute = UI.Button(root, MUTE_WIDTH, BUTTON_HEIGHT, "Mute")
    root.mute:SetScript("OnClick", function() AB.ToggleMuteChoices() end)
    HoldWhileHovered(root.mute)
    root.muteInstance = UI.Button(root, MUTE_CHOICE_WIDTH, BUTTON_HEIGHT, "Until I leave this instance")
    root.muteInstance:SetScript("OnClick", function() AB.PickMute("instance") end)
    HoldWhileHovered(root.muteInstance)
    root.muteSession = UI.Button(root, MUTE_CHOICE_WIDTH, BUTTON_HEIGHT, "Until I log out or reload")
    root.muteSession:SetScript("OnClick", function() AB.PickMute("session") end)
    HoldWhileHovered(root.muteSession)
    root.muteInstance:Hide()
    root.muteSession:Hide()

    root:Hide()
    AB.root = root
    return root
end

-- Lays the lines out from the top, each centered, then the Mute button
-- and its choices under them. Swap buttons are shown only out of combat.
function AB.Layout()
    local root = AB.root
    if not root then return end
    local look = AB.look
    if look.version == 0 then AB.ApplyLook() end
    local lines = root.lines or {}
    local combat = InCombat()
    local y, widest = 0, MUTE_WIDTH
    for i, line in ipairs(lines) do
        local p = LineParts(root, i)
        if p.lookVersion ~= look.version then
            ApplyFont(p.text, look.text)
            p.leftIcon:SetSize(look.icon, look.icon)
            p.rightIcon:SetSize(look.icon, look.icon)
            p.lookVersion = look.version
        end
        -- Text is set only when it changed, so a line is written once.
        if p.shownText ~= line.text then
            p.text:SetText(line.text)
            p.shownText = line.text
        end
        local icon = SpellIcon(line.spellID)
        p.leftIcon:SetTexture(icon)
        p.rightIcon:SetTexture(icon)

        -- The line's parts left to right, with the width of each.
        local parts = {}
        if look.showIcons then
            parts[#parts + 1] = { p.leftIcon, look.icon }
            p.leftIcon:Show()
        else
            p.leftIcon:Hide()
        end
        parts[#parts + 1] = { p.text, TextWidth(p.text, line.text, look.text) }
        if look.showIcons then
            parts[#parts + 1] = { p.rightIcon, look.icon }
            p.rightIcon:Show()
        else
            p.rightIcon:Hide()
        end
        if line.swap and not line.swapped and not combat then
            local label = "Swap to " .. line.swap.toName
            p.swap:SetText(label)
            local fs = p.swap:GetFontString()
            local w = math.floor(TextWidth(fs, label, 12) + BUTTON_PAD + 0.5)
            p.swap:SetWidth(w)
            parts[#parts + 1] = { p.swap, w }
            p.swap:Show()
        else
            p.swap:Hide()
        end

        local width = 0
        for k, part in ipairs(parts) do width = width + part[2] + (k > 1 and GAP or 0) end
        local x = -width / 2
        for _, part in ipairs(parts) do
            local widget, w = part[1], part[2]
            widget:ClearAllPoints()
            widget:SetPoint("LEFT", root, "TOP", x, -(y + look.lineHeight / 2))
            x = x + w + GAP
        end
        widest = math.max(widest, width)
        y = y + look.lineHeight + LINE_GAP
    end
    -- Parts of lines no longer shown are hidden.
    for i = #lines + 1, #(root.parts or {}) do
        local p = root.parts[i]
        p.leftIcon:Hide(); p.rightIcon:Hide(); p.text:Hide(); p.swap:Hide()
    end
    for i = 1, #lines do root.parts[i].text:Show() end

    -- The Mute button, centered, with its choices beside it when open.
    y = y + 2
    root.mute:ClearAllPoints()
    local choices = {}
    if root.muteOpen then
        if AS.CurrentAnyInstanceKey() then choices[#choices + 1] = root.muteInstance end
        choices[#choices + 1] = root.muteSession
    end
    local rowWidth = MUTE_WIDTH + #choices * (MUTE_CHOICE_WIDTH + GAP)
    local x = -rowWidth / 2
    root.mute:SetPoint("TOPLEFT", root, "TOP", x, -y)
    root.mute:Show()
    x = x + MUTE_WIDTH + GAP
    root.muteInstance:Hide()
    root.muteSession:Hide()
    for _, btn in ipairs(choices) do
        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", root, "TOP", x, -y)
        btn:Show()
        x = x + MUTE_CHOICE_WIDTH + GAP
    end
    widest = math.max(widest, rowWidth)
    root:SetSize(math.ceil(widest), y + BUTTON_HEIGHT)
end

--------------------------------------------------------------------------
-- Showing warnings
--------------------------------------------------------------------------

-- Adds a warning line and shows the banner at full strength for AB.HOLD
-- seconds. A line arriving within AB.JOIN seconds of the banner appearing
-- is added under the others; otherwise it replaces them. spellID (or nil)
-- gives the icon and the swap button.
function AB.Show(text, spellID)
    local root = AB.root or AB.Build()
    local line = { text = text, spellID = spellID }
    if type(spellID) == "number" and type(AS.FindChoice) == "function" then
        line.swap = AS.FindChoice(spellID)
    end
    if root:IsShown() and root.age < AB.JOIN and root.lines and not root.sample then
        if #root.lines < AB.MAX_LINES then root.lines[#root.lines + 1] = line end
    else
        root.lines = { line }
        root.muteOpen = false
        for _, p in ipairs(root.parts or {}) do p.shownText = nil end
    end
    root.sample = false
    root.age = 0
    root:SetAlpha(1)
    AB.Layout()
    root:Show()
end

-- Shows a sample warning in the current look (from the tab). The sample
-- has no swap button.
function AB.ShowSample()
    local root = AB.root or AB.Build()
    local spellID = AS.SAMPLE_SPELL_ID
    root.lines = { { text = ("|cffff4444Talent Alert:|r %s (ID %d) is in your current build: sample warning."):format(AS.SpellName(spellID), spellID), spellID = spellID } }
    for _, p in ipairs(root.parts or {}) do p.shownText = nil end
    root.sample = true
    root.muteOpen = false
    root.age = 0
    root:SetAlpha(1)
    AB.Layout()
    root:Show()
end

-- Swaps the choice node of line i to its other option and reports what
-- happened in chat. The line's button goes away once the swap is sent.
function AB.SwapLine(i)
    local root = AB.root
    local line = root and root.lines and root.lines[i]
    if not line or not line.swap then return end
    local ok, msg = AS.SwapChoice(line.spellID)
    AS.Print(msg)
    if ok then
        line.swapped = true
        AB.Layout()
    end
end

-- Opens or closes the mute choices.
function AB.ToggleMuteChoices()
    local root = AB.root
    if not root then return end
    root.muteOpen = not root.muteOpen
    AB.Layout()
end

-- Mutes Talent Alert ("instance" or "session"), says so in chat and hides
-- the banner.
function AB.PickMute(mode)
    if AS.Mute(mode) then
        AS.Print(mode == "instance" and "muted until you leave this instance."
            or "muted until you log out or reload.")
    end
    AB.hovered = false
    if AB.root then
        AB.root.muteOpen = false
        AB.root:Hide()
    end
end

--------------------------------------------------------------------------
-- The sample on the tab
-- One warning line in the current look, drawn in a box on the Alert view.
--------------------------------------------------------------------------

-- Creates the sample line's parts under parent.
function AB.CreateSampleRow(parent)
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(200, FD().ROW_HEIGHT)
    row.leftIcon = row:CreateTexture(nil, "ARTWORK")
    row.rightIcon = row:CreateTexture(nil, "ARTWORK")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    RememberBaseFont(row.text)
    row.lookVersion = -1
    return row
end

-- Fills the sample line with a warning for spellID in the current look.
-- Returns the line's width.
function AB.FillSampleRow(row, spellID)
    local look = AB.look
    if look.version == 0 then AB.ApplyLook() end
    if row.lookVersion ~= look.version then
        ApplyFont(row.text, look.text)
        row.leftIcon:SetSize(look.icon, look.icon)
        row.rightIcon:SetSize(look.icon, look.icon)
        row:SetHeight(look.lineHeight)
        row.lookVersion = look.version
    end
    local text = ("|cffff4444Talent Alert:|r %s is in your current build"):format(AS.SpellName(spellID))
    row.text:SetText(text)
    local icon = SpellIcon(spellID)
    row.leftIcon:SetTexture(icon)
    row.rightIcon:SetTexture(icon)
    local width, prev = 0, nil
    local function place(widget, w)
        widget:ClearAllPoints()
        if prev then widget:SetPoint("LEFT", prev, "RIGHT", GAP, 0) else widget:SetPoint("LEFT", row, "LEFT", 0, 0) end
        width = width + w + (prev and GAP or 0)
        prev = widget
    end
    if look.showIcons then row.leftIcon:Show(); place(row.leftIcon, look.icon) else row.leftIcon:Hide() end
    place(row.text, TextWidth(row.text, text, look.text))
    if look.showIcons then row.rightIcon:Show(); place(row.rightIcon, look.icon) else row.rightIcon:Hide() end
    row:SetWidth(width)
    return width
end

--------------------------------------------------------------------------
-- Setters
-- Each saves one setting, redraws a banner that is up and the tab, and
-- returns true when the value was accepted.
--------------------------------------------------------------------------

-- Applies a look change everywhere.
local function LookChanged()
    AB.ApplyLook()
    if AB.root and AB.root:IsShown() then AB.Layout() end
    if type(AB.RefreshTab) == "function" then AB.RefreshTab() end
end
AB.LookChanged = LookChanged

-- Sets the text size: "small", "medium" or "large".
function AB.SetTextSize(size)
    if type(size) ~= "string" or not FD().SIZES[size] then return false end
    DB().textSize = size
    LookChanged()
    return true
end

-- Sets the icon size: "small", "medium" or "large".
function AB.SetIconSize(size)
    if type(size) ~= "string" or not FD().SIZES[size] then return false end
    DB().iconSize = size
    LookChanged()
    return true
end

-- Shows or hides the icons on both sides of each line.
function AB.SetShowIcons(show)
    DB().showIcons = show and true or false
    LookChanged()
    return true
end

-- Sets the font by name. Returns false for a name not in the font list.
function AB.SetFont(name)
    if type(name) ~= "string" then return false end
    for _, f in ipairs(FD().ListFonts()) do
        if f.name == name then
            DB().font = name
            LookChanged()
            return true
        end
    end
    return false
end

--------------------------------------------------------------------------
-- Events
-- Combat hides the swap buttons (talents can't change in combat) and
-- brings them back when it ends.
--------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
AB.eventFrame = frame

frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            AB.InitDB()
            if not NK:IsEnabled("talent") then
                self:UnregisterAllEvents()
                return
            end
            AB.ApplyLook()
        end
    elseif AB.root and AB.root:IsShown() then
        AB.Layout()
    end
end)
