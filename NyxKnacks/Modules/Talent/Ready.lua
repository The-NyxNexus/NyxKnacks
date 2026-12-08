-- NyxKnacks/Modules/Talent/Ready.lua
-- Last updated: November 15, 2026 6:52pm Pacific
--
-- Ready check reminder, part of Talent Alert. When a ready check starts,
-- one line appears on screen with the name of the talent loadout you are
-- using, your spec's icon on both sides and a small x button that closes
-- it. The line also closes when combat starts and after
-- AR.SHOW_SECONDS. It can be turned on or off, moved, and given the same
-- appearance choices as the Feast and Cauldron Timer (text size, font,
-- icons and icon size). The size and font lists come from the Feast and
-- Cauldron Timer's Display.lua, which loads before this file. The
-- settings live in NyxKnacksTalentDB.ready. The controls are on the Ready
-- check view of the Talent Alert tab, built in Tab.lua.

local ADDON_NAME, NK = ...
local AS = NK:Module("talent")

AS.Ready = AS.Ready or {}
local AR = AS.Ready

local PREFIX = "|cfff6d98eTalent Alert|r"

-- Prints one chat line that starts with the colored module name.
local function Print(msg)
    print(PREFIX .. ": " .. msg)
end

-- Seconds the line stays up when nobody closes it.
AR.SHOW_SECONDS = 60
-- Fraction of the screen height between the top edge and the line in its
-- default position (a little below the Feast and Cauldron Timer's list).
AR.DEFAULT_TOP_FRACTION = 0.30
-- Narrowest the line is drawn.
local MIN_WIDTH = 200
local GAP = 4
-- Question mark icon, used when the spec icon cannot be read.
local QUESTION_MARK = 134400

AR.DEFAULTS = {
    enabled = true,
    locked = true,
    textSize = "small",
    font = "Friz Quadrata",
    showIcons = true,
    iconSize = "small",
}

--------------------------------------------------------------------------
-- Shared look
-- The size and font lists belong to the Feast and Cauldron Timer's
-- display. They are read when needed, not when this file loads.
--------------------------------------------------------------------------

-- Returns the Feast and Cauldron Timer's display table.
local function FD()
    return NK:Module("feast").Display
end

-- Returns true when the game reports v as a restricted value.
local function IsSecret(v)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, v)
    return ok and secret == true
end

-- Returns v when it is a plain number, otherwise nil.
local function ReadNumber(v)
    if IsSecret(v) or type(v) ~= "number" then return nil end
    return v
end

-- Returns v when it is a plain, non-empty string, otherwise nil.
local function ReadString(v)
    if IsSecret(v) or type(v) ~= "string" or v == "" then return nil end
    return v
end

--------------------------------------------------------------------------
-- Saved settings
--------------------------------------------------------------------------

-- Fills in NyxKnacksTalentDB.ready and sets AR.db. A size the display does
-- not know goes back to small.
function AR.InitDB()
    NyxKnacksTalentDB = NyxKnacksTalentDB or {}
    if type(NyxKnacksTalentDB.ready) ~= "table" then NyxKnacksTalentDB.ready = {} end
    local db = NyxKnacksTalentDB.ready
    local sizes = FD().SIZES
    if type(db.enabled) ~= "boolean" then db.enabled = AR.DEFAULTS.enabled end
    if type(db.locked) ~= "boolean" then db.locked = AR.DEFAULTS.locked end
    if type(db.textSize) ~= "string" or not sizes[db.textSize] then db.textSize = AR.DEFAULTS.textSize end
    if type(db.iconSize) ~= "string" or not sizes[db.iconSize] then db.iconSize = AR.DEFAULTS.iconSize end
    if type(db.showIcons) ~= "boolean" then db.showIcons = AR.DEFAULTS.showIcons end
    if type(db.font) ~= "string" or db.font == "" then db.font = AR.DEFAULTS.font end
    AR.db = db
    return db
end

-- Returns the settings, creating them first when needed.
local function DB()
    return AR.db or AR.InitDB()
end

--------------------------------------------------------------------------
-- Reading the loadout
--------------------------------------------------------------------------

-- Calls fn with the arguments inside pcall and returns its results after
-- a true, or just false when it errors or is not a function.
local function Try(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

-- Returns the game's spec functions: C_SpecializationInfo's (12.x), or
-- the older global ones when those are all there is.
local function SpecFunctions()
    local SI = type(C_SpecializationInfo) == "table" and C_SpecializationInfo or nil
    local getSpec = SI and SI.GetSpecialization or GetSpecialization
    local getInfo = SI and SI.GetSpecializationInfo or GetSpecializationInfo
    return getSpec, getInfo
end

-- Returns the current spec's ID, name and icon, or nils.
function AR.SpecInfo()
    local getSpec, getInfo = SpecFunctions()
    local okIndex, index = Try(getSpec)
    index = okIndex and ReadNumber(index) or nil
    if not index then return nil end
    local ok, specID, name, _, icon = Try(getInfo, index)
    if not ok then return nil end
    return ReadNumber(specID), ReadString(name), (ReadNumber(icon) or ReadString(icon))
end

-- Returns the name of the talent loadout in use: "Starter Build" while the
-- starter build is on, otherwise the name of the saved loadout last
-- picked for the current spec. Returns nil when no saved loadout has been
-- picked or the game gives no answer.
function AR.LoadoutName()
    local CT = type(C_ClassTalents) == "table" and C_ClassTalents or nil
    if not CT then return nil end
    local okStarter, starter = Try(CT.GetStarterBuildActive)
    if okStarter and starter == true and not IsSecret(starter) then return "Starter Build" end
    local specID = AR.SpecInfo()
    if not specID then return nil end
    local okID, configID = Try(CT.GetLastSelectedSavedConfigID, specID)
    configID = okID and ReadNumber(configID) or nil
    if not configID or type(C_Traits) ~= "table" then return nil end
    local okInfo, info = Try(C_Traits.GetConfigInfo, configID)
    if not okInfo or type(info) ~= "table" then return nil end
    return ReadString(info.name)
end

-- Returns the line's text: "Talents: <loadout> (<spec>)", or a note
-- that no saved loadout is picked.
function AR.LineText()
    local _, specName = AR.SpecInfo()
    local loadout = AR.LoadoutName()
    local text
    if loadout then
        text = "Talents: " .. loadout
    else
        text = "Talents: no saved loadout picked"
    end
    if specName then text = text .. " (" .. specName .. ")" end
    return text
end

-- Returns the icon for the line: the current spec's icon, or a question
-- mark.
function AR.LineIcon()
    local _, _, icon = AR.SpecInfo()
    return icon or QUESTION_MARK
end

--------------------------------------------------------------------------
-- Appearance
-- Display.look-style table for this line only, worked out from the saved
-- settings.
--------------------------------------------------------------------------

AR.look = { version = 0 }

-- Reads the saved appearance into AR.look.
function AR.ApplyLook()
    local db = DB()
    local display = FD()
    local look = AR.look
    look.textSize = db.textSize
    look.iconSize = db.iconSize
    look.showIcons = db.showIcons ~= false
    look.text = display.SIZES[look.textSize].text
    look.mark = display.SIZES[look.textSize].mark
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
    local path = AR.look.fontPath or fs.nkBasePath
    local ok, result = pcall(fs.SetFont, fs, path, size, fs.nkBaseFlags)
    if not ok or result == false then
        pcall(fs.SetFont, fs, fs.nkBasePath, size, fs.nkBaseFlags)
    end
end

-- Returns the width a font string needs for its text.
local function TextWidth(fs, text)
    local ok, w = pcall(fs.GetStringWidth, fs)
    if ok and type(w) == "number" and w > 0 then return w end
    return #(text or "") * 7 * (AR.look.text or 12) / 12
end

--------------------------------------------------------------------------
-- The row
-- Used for the line on screen and for the sample on the tab.
--------------------------------------------------------------------------

-- Creates a row under parent with two icons, the text and an x button.
-- onClose runs when the x button is clicked.
function AR.CreateRow(parent, onClose)
    local display = FD()
    local row = CreateFrame("Frame", nil, parent)
    row:SetSize(MIN_WIDTH, display.ROW_HEIGHT)
    row.leftIcon = row:CreateTexture(nil, "ARTWORK")
    row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    RememberBaseFont(row.text)
    row.rightIcon = row:CreateTexture(nil, "ARTWORK")
    local close = CreateFrame("Button", nil, row)
    close:SetSize(16, 16)
    close:SetNormalTexture(display.CLOSE_UP)
    close:SetPushedTexture(display.CLOSE_DOWN)
    close:SetHighlightTexture(display.CLOSE_HIGHLIGHT, "ADD")
    close:SetScript("OnClick", function()
        if type(onClose) == "function" then onClose() end
    end)
    row.close = close
    row.lookVersion = -1
    return row
end

-- Places a widget to the right of the previous one.
local function Chain(row, widget, prev, gap)
    widget:ClearAllPoints()
    if prev then
        widget:SetPoint("LEFT", prev, "RIGHT", gap, 0)
    else
        widget:SetPoint("LEFT", row, "LEFT", 0, 0)
    end
end

-- Fills a row with text and an icon in the current look and lays it out
-- left to right. Returns the row's width.
function AR.FillRow(row, text, icon)
    local look = AR.look
    if row.lookVersion ~= look.version then
        ApplyFont(row.text, look.text)
        row.leftIcon:SetSize(look.icon, look.icon)
        row.rightIcon:SetSize(look.icon, look.icon)
        row.close:SetSize(look.mark, look.mark)
        row:SetHeight(look.lineHeight)
        row.lookVersion = look.version
    end
    row.leftIcon:SetTexture(icon)
    row.rightIcon:SetTexture(icon)
    row.text:SetText(text)

    local width, prev = 0, nil
    if look.showIcons then
        row.leftIcon:Show()
        Chain(row, row.leftIcon, prev, GAP)
        width = width + look.icon
        prev = row.leftIcon
    else
        row.leftIcon:Hide()
    end
    Chain(row, row.text, prev, GAP)
    width = width + (prev and GAP or 0) + TextWidth(row.text, text)
    prev = row.text
    if look.showIcons then
        row.rightIcon:Show()
        Chain(row, row.rightIcon, prev, GAP)
        width = width + GAP + look.icon
        prev = row.rightIcon
    else
        row.rightIcon:Hide()
    end
    Chain(row, row.close, prev, GAP + 2)
    width = width + GAP + 2 + look.mark
    row:SetWidth(width)
    return width
end

--------------------------------------------------------------------------
-- State
-- AR.active is true while the line is up because of a ready check;
-- AR.sample is true while the tab's sample is up. Each showing gets a new
-- token, so the timer of an earlier showing never hides a later one.
--------------------------------------------------------------------------

AR.active = false
AR.sample = false
AR.inCombat = false
local showToken = 0

-- Returns the default position: top center, AR.DEFAULT_TOP_FRACTION of the
-- screen height down.
function AR.DefaultPosition()
    local height = 768
    if UIParent and UIParent.GetHeight then
        local ok, h = pcall(UIParent.GetHeight, UIParent)
        if ok and type(h) == "number" and h > 0 then height = h end
    end
    return "TOP", "TOP", 0, -math.floor(height * AR.DEFAULT_TOP_FRACTION + 0.5)
end

-- Anchors the line at its saved position or the default one.
function AR.ApplyPosition()
    local root = AR.root
    if not root then return end
    local saved = DB().position
    local point, relPoint, x, y
    if type(saved) == "table" and saved.point then
        point, relPoint, x, y = saved.point, saved.relPoint or saved.point, saved.x or 0, saved.y or 0
    else
        point, relPoint, x, y = AR.DefaultPosition()
    end
    root:ClearAllPoints()
    root:SetPoint(point, UIParent, relPoint, x, y)
end

-- Saves the line's current anchor.
function AR.SavePosition()
    local root = AR.root
    if not root then return end
    local point, _, relPoint, x, y = root:GetPoint(1)
    if not point then return end
    DB().position = { point = point, relPoint = relPoint or point, x = x or 0, y = y or 0 }
end

-- Returns true while Shift is held.
local function ShiftHeld()
    if type(IsShiftKeyDown) ~= "function" then return false end
    local ok, down = pcall(IsShiftKeyDown)
    return ok and down == true
end

AR.dragging = false

-- Returns true when a drag may start: the line is unlocked, or Shift is
-- held.
function AR.CanDrag()
    return DB().locked == false or ShiftHeld()
end

-- Turns the line's mouse handling on while it can be dragged, so a locked
-- line lets clicks pass through except on its x button.
function AR.UpdateMouse()
    if not AR.root then return end
    AR.root:EnableMouse((AR.dragging or AR.CanDrag()) and true or false)
end

-- Ends a drag in progress and saves where the line was dropped.
function AR.EndDrag()
    if not AR.root then return end
    if AR.dragging then
        AR.root:StopMovingOrSizing()
        AR.dragging = false
        AR.SavePosition()
    end
    AR.UpdateMouse()
end

-- Creates the line's frame once.
function AR.Build()
    if AR.root then return AR.root end
    local root = CreateFrame("Frame", "NyxKnacksReadyCheckFrame", UIParent)
    root:SetSize(MIN_WIDTH, FD().ROW_HEIGHT)
    root:SetFrameStrata("MEDIUM")
    root:SetMovable(true)
    root:SetClampedToScreen(true)
    root:RegisterForDrag("LeftButton")
    root:SetScript("OnDragStart", function(self)
        if AR.CanDrag() then
            AR.dragging = true
            self:StartMoving()
        end
    end)
    root:SetScript("OnDragStop", function() AR.EndDrag() end)
    root:SetScript("OnHide", function() AR.EndDrag() end)

    local bg = root:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(root)
    bg:SetColorTexture(0, 0, 0, 0.45)
    root.unlockBg = bg
    local label = root:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("BOTTOM", root, "TOP", 0, 2)
    label:SetText("Ready check reminder: drag to move, /nktalent ready lock when done")
    root.unlockLabel = label

    root.row = AR.CreateRow(root, function() AR.Close() end)
    root.row:SetPoint("LEFT", root, "LEFT", 0, 0)
    root:Hide()
    AR.root = root
    AR.ApplyPosition()
    return root
end

-- Redraws the line and decides whether it is shown: while a ready check
-- line or the sample is up, or while unlocked, and never in combat.
function AR.Refresh()
    local root = AR.root or AR.Build()
    local db = DB()
    if AR.look.version == 0 then AR.ApplyLook() end
    local unlocked = db.locked == false
    local w = AR.FillRow(root.row, AR.LineText(), AR.LineIcon())
    root:SetSize(math.max(MIN_WIDTH, w), AR.look.lineHeight)
    if unlocked then
        root.unlockBg:Show()
        root.unlockLabel:Show()
    else
        root.unlockBg:Hide()
        root.unlockLabel:Hide()
    end
    AR.UpdateMouse()
    if not AR.inCombat and (AR.active or AR.sample or unlocked) then
        root:Show()
    else
        root:Hide()
    end
    if type(AR.RefreshTab) == "function" then AR.RefreshTab() end
end

-- Shows the line for a ready check, when the reminder is on and Talent
-- Alert may warn right now (not muted, and in instanced content when it
-- warns only there). Returns true when it was shown.
function AR.ShowForReadyCheck()
    if AS.disabled or not DB().enabled then return false end
    if type(AS.WarningsAllowed) == "function" and not AS.WarningsAllowed() then return false end
    if AR.inCombat or (InCombatLockdown and InCombatLockdown()) then return false end
    showToken = showToken + 1
    local token = showToken
    AR.active = true
    AR.Refresh()
    if C_Timer and C_Timer.After then
        C_Timer.After(AR.SHOW_SECONDS, function()
            if token == showToken and AR.active then
                AR.active = false
                AR.Refresh()
            end
        end)
    end
    return true
end

-- Closes the line (the x button). The sample closes too.
function AR.Close()
    showToken = showToken + 1
    AR.active = false
    AR.sample = false
    AR.Refresh()
end

-- Closes a ready check line when a pull countdown starts (the game's own
-- countdown, which /countdown and the boss mod pull timers use). The
-- sample and an unlocked line stay.
function AR.EndForCountdown()
    if not AR.active then return false end
    showToken = showToken + 1
    AR.active = false
    AR.Refresh()
    return true
end

-- Shows or hides the sample line. Returns the new state.
function AR.ToggleSample()
    AR.sample = not AR.sample
    AR.Refresh()
    return AR.sample
end

-- Starts or ends combat. Combat closes a ready check line; the sample
-- and an unlocked line come back after combat.
function AR.SetCombat(inCombat)
    AR.inCombat = inCombat and true or false
    if AR.inCombat then
        showToken = showToken + 1
        AR.active = false
    end
    AR.Refresh()
end

--------------------------------------------------------------------------
-- Setters
-- Each saves one setting and redraws the line and the tab. Each returns
-- true when the value was accepted.
--------------------------------------------------------------------------

-- Turns the reminder on or off. Turning it off closes the line.
function AR.SetEnabled(on)
    DB().enabled = on and true or false
    if not on then
        AR.active = false
    end
    AR.Refresh()
    return true
end

-- Locks or unlocks the line.
function AR.SetLocked(locked)
    DB().locked = locked and true or false
    if locked then AR.EndDrag() end
    AR.Refresh()
    return true
end

-- Applies a look change everywhere.
local function LookChanged()
    AR.ApplyLook()
    AR.Refresh()
    if type(AR.RefreshAppearanceTab) == "function" then AR.RefreshAppearanceTab() end
end
AR.LookChanged = LookChanged

-- Sets the text size: "small", "medium" or "large".
function AR.SetTextSize(size)
    if type(size) ~= "string" or not FD().SIZES[size] then return false end
    DB().textSize = size
    LookChanged()
    return true
end

-- Sets the icon size: "small", "medium" or "large".
function AR.SetIconSize(size)
    if type(size) ~= "string" or not FD().SIZES[size] then return false end
    DB().iconSize = size
    LookChanged()
    return true
end

-- Shows or hides the icons on both sides.
function AR.SetShowIcons(show)
    DB().showIcons = show and true or false
    LookChanged()
    return true
end

-- Sets the font by name. Returns false for a name not in the font list.
function AR.SetFont(name)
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

-- Moves the line back to its default position.
function AR.ResetPosition()
    DB().position = nil
    AR.ApplyPosition()
    AR.Refresh()
end

-- Asks for confirmation, then moves the line back to its default position.
function AR.ConfirmReset()
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then
        AR.ResetPosition()
        return
    end
    StaticPopupDialogs.NYXKNACKS_READY_RESET_CONFIRM = StaticPopupDialogs.NYXKNACKS_READY_RESET_CONFIRM or {
        text = "Move the ready check reminder back to its default place?",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function() AR.ResetPosition() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
    }
    StaticPopup_Show("NYXKNACKS_READY_RESET_CONFIRM")
end

--------------------------------------------------------------------------
-- Slash command: /nktalent ready ...
-- Called by the /nktalent handler in Core.lua with the words after
-- "ready".
--------------------------------------------------------------------------

function AR.SlashCommand(rest)
    local word = strtrim(rest or ""):lower()
    if word == "on" then
        AR.SetEnabled(true)
    elseif word == "off" then
        AR.SetEnabled(false)
    elseif word == "test" then
        AR.ToggleSample()
        Print(AR.sample and "showing the ready check reminder sample. Click its x to close it." or "ready check reminder sample closed.")
        return
    elseif word == "lock" then
        AR.SetLocked(true)
        Print("ready check reminder locked.")
        return
    elseif word == "unlock" then
        AR.SetLocked(false)
        Print("ready check reminder unlocked. Drag it, then type /nktalent ready lock.")
        return
    elseif word == "reset" then
        AR.ConfirmReset()
        return
    elseif word ~= "" then
        Print("usage: /nktalent ready on|off|test|lock|unlock|reset")
        return
    end
    Print(("the ready check reminder is %s. Right now it would say: %s"):format(DB().enabled and "on" or "off", AR.LineText()))
end

--------------------------------------------------------------------------
-- Events
-- Talent Alert's own frame in Core.lua handles its reminders; this frame
-- only shows and closes the line. When Talent Alert is turned off in
-- /knacks, this frame unregisters its events too.
--------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("READY_CHECK")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("MODIFIER_STATE_CHANGED")
frame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
frame:RegisterEvent("TRAIT_CONFIG_UPDATED")
-- A pull countdown closes the line. START_PLAYER_COUNTDOWN is the game's
-- countdown (/countdown and the boss mods' pull timers); START_TIMER is
-- the older name. A client without one of them is skipped.
for _, countdownEvent in ipairs({ "START_PLAYER_COUNTDOWN", "START_TIMER" }) do
    pcall(frame.RegisterEvent, frame, countdownEvent)
end
AR.eventFrame = frame

-- The event arguments are never read, since some can be secret in raids.
frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            AR.InitDB()
            if not NK:IsEnabled("talent") then
                self:UnregisterAllEvents()
                return
            end
            AR.inCombat = (InCombatLockdown and InCombatLockdown()) and true or false
            AR.ApplyLook()
            AR.Build()
            AR.Refresh()
        end
    elseif event == "READY_CHECK" then
        AR.ShowForReadyCheck()
    elseif event == "START_PLAYER_COUNTDOWN" or event == "START_TIMER" then
        AR.EndForCountdown()
    elseif event == "PLAYER_REGEN_DISABLED" then
        AR.SetCombat(true)
    elseif event == "PLAYER_REGEN_ENABLED" then
        AR.SetCombat(false)
    elseif event == "MODIFIER_STATE_CHANGED" then
        AR.UpdateMouse()
    elseif AR.root and AR.root:IsShown() then
        -- A spec or loadout change while the line is up redraws it.
        AR.Refresh()
    end
end)
