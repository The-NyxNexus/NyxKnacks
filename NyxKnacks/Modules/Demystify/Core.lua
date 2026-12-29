-- NyxKnacks/Modules/Demystify/Core.lua
-- Last updated: December 28, 2026 11:06pm Pacific
--
-- Demystify catches Lua errors raised by any addon and prints a
-- plain-language explanation next to the raw message in chat. When
-- !BugGrabber is loaded it takes each error from BugGrabber's
-- "BugGrabber.BugGrabbed" callback, because BugGrabber blocks other error
-- handlers. Without BugGrabber it chains to the error handler that was
-- already installed, so the game's own handler keeps receiving every error.
-- It also throttles repeats, keeps a short history, shows the raw text in a
-- copy box and shows a notice when errors arrive faster than 10 a second.
-- The Demystify tab of the NyxKnacks window is built in Tab.lua.

local ADDON_NAME, NK = ...
local AL = NK:Module("demystify")

local PREFIX = "|cfff6d98eDemystify|r"

-- The one line every slash command prints while the module is turned off.
local TURNED_OFF = "Demystify is turned off. Turn it on in /knacks, then /reload."
AL.TURNED_OFF = TURNED_OFF

-- Prints one chat line that starts with the colored module name.
local function Print(msg)
    print(PREFIX .. ": " .. msg)
end
AL.Print = Print

--------------------------------------------------------------------------
-- Saved variables
-- NyxKnacksDemystifyDB.autoShow decides whether the copy box opens by
-- itself on a new error. NyxKnacksDemystifyDB.floodNotice decides whether
-- the "too many errors" notice is shown. NyxKnacksDemystifyDB.quiet saves
-- errors to the history without chat lines or the copy box.
-- NyxKnacksDemystifyDB.copyPos keeps where the copy box was dragged. NyxKnacksDemystifyDB.history holds the most
-- recent errors, oldest first, up to HISTORY_LIMIT entries.
--------------------------------------------------------------------------

local HISTORY_LIMIT = 100
AL.HISTORY_LIMIT = HISTORY_LIMIT

-- Creates the saved-variable table and fills in any missing setting.
local function InitDB()
    NyxKnacksDemystifyDB = NyxKnacksDemystifyDB or {}
    if NyxKnacksDemystifyDB.autoShow == nil then
        NyxKnacksDemystifyDB.autoShow = true
    end
    if NyxKnacksDemystifyDB.floodNotice == nil then
        NyxKnacksDemystifyDB.floodNotice = true
    end
    if NyxKnacksDemystifyDB.quiet == nil then
        NyxKnacksDemystifyDB.quiet = false
    end
    NyxKnacksDemystifyDB.history = NyxKnacksDemystifyDB.history or {}
end
AL.InitDB = InitDB

--------------------------------------------------------------------------
-- Friendly names for the kind of name in an error message
-- Lua names the thing that went wrong as a global, local, upvalue, field
-- or method. These phrases turn that word into plain language.
--------------------------------------------------------------------------

local KIND_PHRASE = {
    global = "a global variable or function named",
    ["local"] = "a local variable named",
    upvalue = "a variable named (from an enclosing function)",
    field = "something named",
    method = "a method named",
}

-- Returns a phrase such as "a global variable or function named 'Foo'".
local function NameClause(kind, name)
    local phrase = KIND_PHRASE[kind] or "something called"
    return ("%s '%s'"):format(phrase, name)
end

--------------------------------------------------------------------------
-- Explanations
-- Each function receives the parts captured from one error message and
-- returns the plain-language sentence for it. Several patterns share one
-- explanation, because the game client (Lua 5.1) and newer Lua versions
-- word the same error in different orders.
--------------------------------------------------------------------------

-- Calling a name that holds nothing.
local function ExplainCallNil(kind, name)
    return ("The code tried to run %s, but nothing by that name exists right now. " ..
        "Usually means: a typo in the name, a library or addon it depends on isn't loaded, " ..
        "or it's trying to use something before that something has finished setting up."):format(NameClause(kind, name))
end

-- Looking something up inside a name that holds nothing.
local function ExplainIndexNil(kind, name)
    return ("The code tried to look something up inside %s, treating it as a table or object, " ..
        "but it's actually empty (nil). Usually means: it hasn't loaded yet, a saved variable or setting " ..
        "wasn't initialized, or the wrong name is being used."):format(NameClause(kind, name))
end

-- Doing math with a value that is not a number.
local function ExplainArithmetic(badType, kind, name)
    return ("The code tried to do math (add, subtract, multiply and so on) using %s, but it's actually a %s, " ..
        "not a number. Usually means a value that was supposed to be a number came back nil, or as text."):format(
        NameClause(kind, name), badType)
end

-- Joining text with a value that is not text or a number.
local function ExplainConcatenate(badType, kind, name)
    return ("The code tried to join text together (using \"..\") with %s, but it's a %s, not text or a number. " ..
        "Usually means a value that should hold text or a number is actually empty or missing."):format(
        NameClause(kind, name), badType)
end

-- Calling a value that is not a function.
local function ExplainCallWrongType(badType, kind, name)
    return ("The code tried to use %s as if it were a function (calling it with parentheses), " ..
        "but it's actually a %s. Likely a naming collision, or a table being used where a function was meant."):format(
        NameClause(kind, name), badType)
end

--------------------------------------------------------------------------
-- Pattern table
-- Checked in order and the first match wins. Each entry has a short id, a
-- Lua pattern whose captures are passed to explain, and the explain
-- function that returns the sentence. Entries ending in "51" match the
-- wording the game client produces (Lua 5.1: "attempt to call global 'Foo'
-- (a nil value)"). The entries without it match the wording of newer Lua
-- versions ("attempt to call a nil value (global 'Foo')").
--------------------------------------------------------------------------

local PATTERNS = {
    {
        -- Midnight's hidden numbers: "attempt to perform arithmetic on local
        -- 'width' (a secret number value, while execution tainted by 'X')".
        id = "secret-value",
        pattern = "attempt to (.-) %(a secret (%a+) value(.-)%)",
        explain = function(action, valueType, rest)
            local tainter = (rest or ""):match("tainted by '([^']+)'")
            local what = ("The code tried to %s, but that %s is one the game hides during combat and in dungeons and raids (a \"secret value\", new in Midnight). Addon code isn't allowed to do math or comparisons with it, so the game stopped that step."):format(action, valueType)
            if tainter then
                return what .. (" The addon '%s' had changed this part of the game's own interface (\"tainted\" it), which is why the game's own code ran into the limit. The error points at a Blizzard file, but '%s' is the cause. Usually it needs an update for the current patch."):format(tainter, tainter)
            end
            return what .. " Usually means the addon needs an update for the current patch."
        end,
    },
    {
        id = "call-nil-named",
        pattern = "attempt to call a nil value %((%a+) '([^']+)'%)",
        explain = ExplainCallNil,
    },
    {
        id = "call-nil-named-51",
        pattern = "attempt to call (%a+) '([^']+)' %(a nil value%)",
        explain = ExplainCallNil,
    },
    {
        -- Calling a nil value that has no name, for example a table entry
        -- called directly.
        id = "call-nil",
        pattern = "attempt to call a nil value$",
        explain = function()
            return "The code tried to run something that turned out to not exist (nil). " ..
                "Usually means a function reference wasn't set up yet, or a typo in what's being called."
        end,
    },

    {
        id = "index-nil-named",
        pattern = "attempt to index a nil value %((%a+) '([^']+)'%)",
        explain = ExplainIndexNil,
    },
    {
        id = "index-nil-named-51",
        pattern = "attempt to index (%a+) '([^']+)' %(a nil value%)",
        explain = ExplainIndexNil,
    },
    {
        id = "index-nil",
        pattern = "attempt to index a nil value$",
        explain = function()
            return "The code tried to reach inside something as if it were a table, but that thing " ..
                "turned out to be empty (nil). Often an addon or library isn't loaded yet, or a setting was never saved."
        end,
    },

    {
        id = "arithmetic-named",
        pattern = "attempt to perform arithmetic on a (%a+) value %((%a+) '([^']+)'%)",
        explain = ExplainArithmetic,
    },
    {
        id = "arithmetic-named-51",
        pattern = "attempt to perform arithmetic on (%a+) '([^']+)' %(a (%a+) value%)",
        explain = function(kind, name, badType) return ExplainArithmetic(badType, kind, name) end,
    },

    {
        -- The ".." operator.
        id = "concatenate-named",
        pattern = "attempt to concatenate a (%a+) value %((%a+) '([^']+)'%)",
        explain = ExplainConcatenate,
    },
    {
        id = "concatenate-named-51",
        pattern = "attempt to concatenate (%a+) '([^']+)' %(a (%a+) value%)",
        explain = function(kind, name, badType) return ExplainConcatenate(badType, kind, name) end,
    },

    {
        id = "compare-two",
        pattern = "attempt to compare two (%a+) values",
        explain = function(t)
            return ("The code tried to compare two %s values in a way that doesn't make sense for that type " ..
                "(for example with < or >). Likely a value that should be a number came out as something else."):format(t)
        end,
    },
    {
        id = "compare-mixed",
        pattern = "attempt to compare (%a+) with (%a+)",
        explain = function(t1, t2)
            return ("The code tried to compare a %s to a %s, which Lua can't do directly. " ..
                "Usually means one side of a comparison is missing or nil when a number or string was expected."):format(t1, t2)
        end,
    },

    {
        id = "bad-argument-type",
        pattern = "bad argument #(%d+) to '([%w_%.]+)' %((%a+) expected, got (%a+)%)",
        explain = function(argNum, func, expected, got)
            if got == "nil" then
                return ("The function '%s' needed a %s for its #%s input, but got nothing at all (nil). " ..
                    "Usually means a value wasn't set before this ran, or an earlier step failed silently."):format(func, expected, argNum)
            end
            return ("The function '%s' needed a %s for its #%s input, but was given a %s instead. " ..
                "Likely a variable holding the wrong kind of value, or arguments passed in the wrong order."):format(
                func, expected, argNum, got)
        end,
    },
    {
        id = "bad-argument",
        pattern = "bad argument #(%d+) to '([%w_%.]+)' %((.-)%)",
        explain = function(argNum, func, detail)
            return ("The function '%s' was called with something wrong in its #%s input: %s."):format(func, argNum, detail)
        end,
    },

    {
        id = "table-index-nil",
        pattern = "table index is nil",
        explain = function()
            return "The code tried to store something in a table using an empty (nil) key, " ..
                "like writing myTable[nil] = value. Usually means a value that was supposed to identify " ..
                "the entry (an ID, a name) never got set."
        end,
    },
    {
        id = "table-index-nan",
        pattern = "table index is NaN",
        explain = function()
            return "The code tried to use an invalid number (\"not a number\", from a bad math operation) " ..
                "as a table key. Something upstream produced a broken calculation."
        end,
    },

    {
        id = "stack-overflow",
        pattern = "stack overflow",
        explain = function()
            return "The code ended up calling itself (directly or through a loop of functions) too many times " ..
                "without stopping. This is almost always an infinite loop, or a function that calls itself " ..
                "under conditions that never become false."
        end,
    },

    {
        -- Calling a table, string, number or boolean as if it were a
        -- function.
        id = "call-wrong-type-named",
        pattern = "attempt to call a (%a+) value %((%a+) '([^']+)'%)",
        explain = ExplainCallWrongType,
    },
    {
        id = "call-wrong-type-named-51",
        pattern = "attempt to call (%a+) '([^']+)' %(a (%a+) value%)",
        explain = function(kind, name, badType) return ExplainCallWrongType(badType, kind, name) end,
    },

    {
        -- A blocked action, as !BugGrabber words it:
        -- "[ADDON_ACTION_BLOCKED] AddOn 'X' tried to call the protected
        -- function 'Y'."
        id = "protected-call",
        pattern = "%[(ADDON_ACTION_%a+)%] AddOn '([^']+)' tried to call the protected function '([^']+)'",
        explain = function(event, addon, func)
            return ("The addon '%s' tried to use '%s', which the game only lets its own code use (or only lets addons use outside combat). " ..
                "The game stopped it, so that one action did nothing. Usually means the addon needs an update for the current patch."):format(addon, func)
        end,
    },
    {
        -- Syntax errors from code built out of text at run time
        -- (loadstring, RunScript, custom scripts).
        id = "syntax-expected",
        pattern = "'(.-)' expected",
        explain = function(expected)
            return ("A syntax error: Lua expected to see '%s' at that point in the code and didn't find it. " ..
                "This is a broken or incomplete line of code, not a normal runtime bug. It likely comes from a file " ..
                "that got corrupted, or from an addon building and loading code as text (for example a macro or custom script)."):format(expected)
        end,
    },
}
AL.PATTERNS = PATTERNS

-- Sentence used when no pattern matches.
local FALLBACK_TEXT = "Couldn't match this to a known pattern, so the raw error is shown below. " ..
    "If this keeps happening, the raw text is usually enough for someone to diagnose. Type /demystify last to copy it."
AL.FALLBACK_TEXT = FALLBACK_TEXT

--------------------------------------------------------------------------
-- Reading an error message
--------------------------------------------------------------------------

-- Returns the addon folder named in the message, for example "SomeAddon"
-- from "Interface\AddOns\SomeAddon\Core.lua:45: ...", or nil.
local function GuessAddon(msg)
    local addon = msg:match("tainted by '([^']+)'")
        or msg:match("^%[ADDON_ACTION_%a+%] AddOn '([^']+)'")
        or msg:match("[Aa]ddOns[\\/]([^\\/]+)[\\/]")
    return addon
end
AL.GuessAddon = GuessAddon

-- Returns the file name and line number (as text) named in the message, or
-- nil.
local function GuessFileLine(msg)
    local file, line = msg:match("([%w_%-%.]+%.lua):(%d+)")
    return file, line
end
AL.GuessFileLine = GuessFileLine

-- Returns the plain-language explanation for one raw error message, and
-- the id of the pattern that matched (nil when none did). The leading
-- "file.lua:line: " part is removed before matching, so the patterns do
-- not need to allow for it.
local function Translate(rawMsg)
    local body = rawMsg:gsub("^.-%.lua:%d+:%s*", "")

    for _, entry in ipairs(PATTERNS) do
        local matches = { body:find(entry.pattern) }
        if matches[1] then
            -- matches[1] and matches[2] are the start and end positions;
            -- the captures follow them.
            local captures = { select(3, unpack(matches)) }
            local ok, sentence = pcall(entry.explain, unpack(captures))
            if ok and sentence then
                return sentence, entry.id
            end
        end
    end

    return FALLBACK_TEXT, nil
end
AL.Translate = Translate

--------------------------------------------------------------------------
-- Copy box
-- A movable dialog with the plain-language explanation of an error at the
-- top and its raw text under it, selected, ready for Ctrl+C. Only the raw
-- text is in the edit box, so a copy holds the error alone. The
-- edit box does not take keyboard focus when the box opens by itself on a
-- new error, so movement keys keep working in the middle of a fight. It
-- takes focus when the box is opened with the slash command or from the
-- tab.
--------------------------------------------------------------------------

local copyFrame = nil

-- Copy box sizes: the text width, the most the text area grows to before
-- it scrolls (a share of the screen height), and the room around it.
local COPY_TEXT_W = 560
local COPY_MIN_TEXT_H = 40
local COPY_MAX_SHARE = 0.6
local COPY_CHROME_H = 64
-- Room at the right of the text for the scroll bar.
local COPY_BAR_ROOM = 12
-- The gap between the explanation and the raw text under it.
local COPY_EXPLAIN_GAP = 14
local COPY_TITLE_PLAIN = "The raw error: select all, then copy"
local COPY_TITLE_EXPLAINED = "Explains what went wrong, with the raw error to copy"
AL.COPY_TEXT_W = COPY_TEXT_W

-- Puts the copy box where the player last dragged it, or at the left side
-- of the screen.
local function PlaceCopyFrame(f)
    f:ClearAllPoints()
    local pos = NyxKnacksDemystifyDB and NyxKnacksDemystifyDB.copyPos
    if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
        f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    else
        f:SetPoint("LEFT", UIParent, "LEFT", 40, 80)
    end
end
AL.PlaceCopyFrame = PlaceCopyFrame

-- Returns the copy box, building it the first time.
local function GetCopyFrame()
    if copyFrame then return copyFrame end

    local f = CreateFrame("Frame", "NyxKnacksDemystifyCopyFrame", UIParent, "BackdropTemplate")
    f:SetSize(COPY_TEXT_W + 40, COPY_MIN_TEXT_H + COPY_CHROME_H)
    -- One strata above the NyxKnacks window, so a click on a history row
    -- (which raises that window) cannot leave the box behind it.
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    -- Clicking the window or showing it brings it in front of the other windows.
    f:SetToplevel(true)
    f:HookScript("OnShow", f.Raise)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    -- Keeps where it was dropped, as its top left corner.
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local left, top = self:GetLeft(), self:GetTop()
        if NyxKnacksDemystifyDB and type(left) == "number" and type(top) == "number" then
            NyxKnacksDemystifyDB.copyPos = { x = math.floor(left + 0.5), y = math.floor(top + 0.5) }
        end
    end)
    -- f.title is the gray line beside the name: what the box holds.
    f.title, f.closeButton, f.nameText = NK.UI.DressWindow(f, "Demystify", COPY_TITLE_PLAIN)

    -- The explanation, above the raw text. Hidden when there is none.
    local explain = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    explain:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -40)
    explain:SetWidth(COPY_TEXT_W)
    explain:SetWordWrap(true)
    explain:SetJustifyH("LEFT")
    explain:SetJustifyV("TOP")
    explain:Hide()
    f.explain = explain

    -- The text sits in a scroll area, so a long error scrolls instead of
    -- running past the box.
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -44)
    scroll:SetSize(COPY_TEXT_W, COPY_MIN_TEXT_H)
    f.scroll = scroll
    local field = CreateFrame("Frame", nil, f, "BackdropTemplate")
    field:SetPoint("TOPLEFT", scroll, "TOPLEFT", -6, 6)
    field:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", 6, -6)
    NK.UI.Flat(field, NK.UI.FIELD_BG, NK.UI.FIELD_BORDER)
    local level = field:GetFrameLevel()
    if type(level) == "number" then scroll:SetFrameLevel(level + 1) end

    local editBox = CreateFrame("EditBox", nil, scroll)
    editBox:SetMultiLine(true)
    editBox:SetWidth(COPY_TEXT_W - COPY_BAR_ROOM)
    editBox:SetHeight(COPY_MIN_TEXT_H)
    editBox:SetFontObject(ChatFontNormal)
    editBox:SetAutoFocus(false)
    editBox:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    editBox:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    scroll:SetScrollChild(editBox)
    f.editBox = editBox

    -- A thin bar at the right, shown when the text is taller than the box,
    -- and the mouse wheel scroll it. The game's own scroll range says how
    -- far it goes.
    local function Range()
        local ok, range = pcall(scroll.GetVerticalScrollRange, scroll)
        return ok and type(range) == "number" and range or 0
    end
    local bar = NK.UI.ScrollBar(scroll, function(offset) scroll:SetVerticalScroll(math.min(Range(), offset)) end)
    local function Sync()
        local at = scroll:GetVerticalScroll()
        bar:Update(type(at) == "number" and at or 0, 0, Range())
    end
    scroll:SetScript("OnScrollRangeChanged", Sync)
    scroll:SetScript("OnVerticalScroll", Sync)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        self:SetVerticalScroll(math.max(0, math.min(Range(), self:GetVerticalScroll() - delta * 30)))
    end)

    -- A hidden copy of the text at the same width, used to measure how
    -- tall the text is.
    local measure = f:CreateFontString(nil, "OVERLAY")
    measure:SetFontObject(ChatFontNormal)
    measure:SetWidth(COPY_TEXT_W - COPY_BAR_ROOM)
    measure:SetWordWrap(true)
    measure:SetJustifyH("LEFT")
    measure:Hide()
    f.measure = measure

    PlaceCopyFrame(f)
    copyFrame = f
    return f
end

-- Returns the height the copy box's text area takes for text: the text's
-- own height, at least COPY_MIN_TEXT_H and at most COPY_MAX_SHARE of the
-- screen; past that the text scrolls.
local function CopyTextHeight(f, text)
    f.measure:SetText(text)
    local h = f.measure.GetStringHeight and f.measure:GetStringHeight() or nil
    if type(h) ~= "number" then h = 0 end
    -- A count of wrapped lines (about 75 characters fit on a line) as a
    -- floor, in case the measured height comes back short.
    local lines = 0
    for line in (tostring(text) .. "\n"):gmatch("(.-)\n") do
        lines = lines + math.max(1, math.ceil(#line / 75))
    end
    h = math.max(h, lines * 15)
    local screenH = UIParent and UIParent.GetHeight and UIParent:GetHeight() or 768
    if type(screenH) ~= "number" or screenH <= 0 then screenH = 768 end
    local maxH = math.floor(screenH * COPY_MAX_SHARE)
    return math.max(COPY_MIN_TEXT_H, math.min(math.ceil(h) + 8, maxH)), math.ceil(h) + 8
end
AL.CopyTextHeight = CopyTextHeight

-- Returns the height the explanation takes at the copy box's width: its
-- measured height, and at least a count of wrapped lines (about 80
-- characters fit on a line) in case the measured height comes back short.
local function ExplainHeight(f)
    local h = f.explain.GetStringHeight and f.explain:GetStringHeight() or nil
    if type(h) ~= "number" then h = 0 end
    local lines = 0
    for line in ((f.explain:GetText() or "") .. "\n"):gmatch("(.-)\n") do
        lines = lines + math.max(1, math.ceil(#line / 80))
    end
    return math.ceil(math.max(h, lines * 14))
end

-- Shows text in the copy box with all of it selected, sized to fit the
-- text. When takeFocus is true the edit box also takes keyboard focus, so
-- Ctrl+C copies at once. explanation, when given, is shown above the
-- text under the heading "What went wrong".
local function ShowCopyBox(text, takeFocus, explanation)
    local f = GetCopyFrame()
    local extra = 0
    if type(explanation) == "string" and explanation ~= "" then
        f.explain:SetText("|cffffcc00What went wrong:|r " .. explanation)
        f.explain:Show()
        f.title:SetText(COPY_TITLE_EXPLAINED)
        extra = ExplainHeight(f) + COPY_EXPLAIN_GAP
    else
        f.explain:SetText("")
        f.explain:Hide()
        f.title:SetText(COPY_TITLE_PLAIN)
    end
    f.scroll:ClearAllPoints()
    f.scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -44 - extra)
    local shown, full = CopyTextHeight(f, text)
    f.scroll:SetHeight(shown)
    f.editBox:SetHeight(math.max(shown, full))
    f:SetHeight(shown + COPY_CHROME_H + extra)
    f.editBox:SetText(text)
    f.editBox:HighlightText()
    f:Show()
    if f.Raise then f:Raise() end
    if takeFocus then
        f.editBox:SetFocus()
    end
end
AL.ShowCopyBox = ShowCopyBox

--------------------------------------------------------------------------
-- Throttle
-- A broken OnUpdate script can raise the same error many times a second.
-- A message is announced once, and repeats within THROTTLE_SECONDS of the
-- last time it was seen are counted quietly. recentMessages is pruned once
-- it holds more than RECENT_LIMIT messages, so a long play time with many
-- different errors does not keep growing it.
--------------------------------------------------------------------------

local THROTTLE_SECONDS = 3
local RECENT_LIMIT = 200
AL.THROTTLE_SECONDS = THROTTLE_SECONDS
AL.RECENT_LIMIT = RECENT_LIMIT

local recentMessages = {} -- [msg] = { count = n, lastSeen = time }
local recentCount = 0

-- Removes every message last seen THROTTLE_SECONDS or more ago. If that
-- still leaves more than RECENT_LIMIT messages, the whole table is
-- emptied, and ShouldAnnounce then puts back the message it is handling.
local function PruneRecent(now)
    for msg, entry in pairs(recentMessages) do
        if (now - entry.lastSeen) >= THROTTLE_SECONDS then
            recentMessages[msg] = nil
            recentCount = recentCount - 1
        end
    end
    if recentCount > RECENT_LIMIT then
        recentMessages = {}
        recentCount = 0
    end
end

-- Returns true and 1 when msg should be announced. Returns false and the
-- repeat count when the same message was seen within the throttle window.
local function ShouldAnnounce(msg)
    local now = GetTime()
    local entry = recentMessages[msg]
    if entry and (now - entry.lastSeen) < THROTTLE_SECONDS then
        entry.count = entry.count + 1
        entry.lastSeen = now
        return false, entry.count
    end
    if not entry then
        recentCount = recentCount + 1
    end
    recentMessages[msg] = { count = 1, lastSeen = now }
    if recentCount > RECENT_LIMIT then
        PruneRecent(now)
        if not recentMessages[msg] then
            recentMessages[msg] = { count = 1, lastSeen = now }
            recentCount = recentCount + 1
        end
    end
    return true, 1
end
AL.ShouldAnnounce = ShouldAnnounce

-- Returns how many distinct messages the throttle is tracking.
function AL.GetRecentCount()
    return recentCount
end

-- Empties the throttle table.
local function ResetRecent()
    recentMessages = {}
    recentCount = 0
end

-- Empties the error history and the throttle table. Used by /demystify
-- clear and the Clear history button on the tab.
function AL.ClearHistory()
    if not NyxKnacksDemystifyDB then InitDB() end
    NyxKnacksDemystifyDB.history = {}
    ResetRecent()
    if type(AL.RefreshTab) == "function" then AL.RefreshTab() end
end

local previousHandler = nil
local installed = false

--------------------------------------------------------------------------
-- Too many errors notice
-- An addon raising errors faster than 10 a second makes !BugGrabber stop
-- recording for a moment and print "There are too many errors in your
-- UI" in chat. Demystify notices the same flood in two ways that work in
-- any game language: it counts the errors it receives (FLOOD_LIMIT within
-- FLOOD_WINDOW seconds), and it checks BugGrabber:IsPaused() once a
-- second. It then shows a small notice naming the addon most of those
-- errors came from. In combat the notice waits until combat ends, with
-- one chat line meanwhile. It is shown at most once every NOTICE_GAP
-- seconds.
--------------------------------------------------------------------------

local FLOOD_WINDOW = 2
local FLOOD_LIMIT = 18
local NOTICE_GAP = 300
AL.FLOOD_WINDOW, AL.FLOOD_LIMIT, AL.NOTICE_GAP = FLOOD_WINDOW, FLOOD_LIMIT, NOTICE_GAP

local recentErrors = {} -- { { time = t, source = name }, ... }, oldest first
local lastNoticeTime = nil
local pendingNotice = nil
local noticeFrame = nil

-- Removes the entries in recentErrors older than FLOOD_WINDOW seconds.
local function PruneRecentErrors(now)
    local keep = {}
    for _, e in ipairs(recentErrors) do
        if now - e.time < FLOOD_WINDOW then keep[#keep + 1] = e end
    end
    recentErrors = keep
end

-- Returns the source with the most entries in recentErrors and its count,
-- or nil when there are none.
local function TopSource()
    local counts, best, bestCount = {}, nil, 0
    for _, e in ipairs(recentErrors) do
        if e.source then
            counts[e.source] = (counts[e.source] or 0) + 1
            if counts[e.source] > bestCount then
                best, bestCount = e.source, counts[e.source]
            end
        end
    end
    return best, bestCount
end
AL.TopSource = TopSource

-- Returns the explanation of the newest saved error from source, or nil.
local function LatestExplanationFor(source)
    local history = NyxKnacksDemystifyDB and NyxKnacksDemystifyDB.history or {}
    for i = #history, 1, -1 do
        local entry = history[i]
        if entry.addon == source or entry.file == source then return entry.explanation end
    end
    return nil
end

-- Returns the notice text for source (nil when it is not known).
local function NoticeText(source, count)
    local lines = {
        "An addon is causing more than 10 Lua errors a second. When that happens, BugGrabber stops recording errors for a moment to protect your frame rate and prints \"There are too many errors in your UI\" in chat. Your game keeps running, but the addon causing it is probably partly broken.",
    }
    if source then
        lines[#lines + 1] = ("Most of the errors came from |cffffcc00%s|r (%d in the last few seconds)."):format(source, count or 0)
        local explanation = LatestExplanationFor(source)
        if explanation then
            lines[#lines + 1] = "What went wrong: " .. explanation
        end
        if source:match("^Blizzard_") then
            lines[#lines + 1] = ("What to do: %s is the game's own code, so the real cause is usually another addon. Open the errors and look for \"tainted by\" in the text; that names it."):format(source)
        else
            lines[#lines + 1] = ("What to do: update %s, or turn it off in the AddOns list and /reload. If it started right after a patch, its author may not have updated it yet."):format(source)
        end
    else
        lines[#lines + 1] = "Demystify couldn't tell which addon it was. Open BugSack, or the Demystify tab, to see the errors."
    end
    return table.concat(lines, "\n\n")
end
AL.NoticeText = NoticeText

-- Returns the notice window, building it the first time. It sits near the
-- top of the screen and does not block clicks anywhere else.
local function GetNoticeFrame()
    if noticeFrame then return noticeFrame end
    local f = CreateFrame("Frame", "NyxKnacksDemystifyNotice", UIParent, "BackdropTemplate")
    f:SetSize(420, 200)
    f:SetPoint("TOP", UIParent, "TOP", 0, -110)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    -- f.title is the gray line beside the name.
    f.title, f.closeButton = NK.UI.DressWindow(f, "Demystify", "Too many errors at once")

    local body = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    body:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -42)
    body:SetWidth(380)
    body:SetJustifyH("LEFT")
    body:SetJustifyV("TOP")
    body:SetWordWrap(true)
    f.body = body

    local see = NK.UI.Button(f, 120, 24, "See errors", true)
    see:SetScript("OnClick", function()
        f:Hide()
        NK:OpenTab("demystify")
    end)
    f.seeButton = see

    noticeFrame = f
    return f
end

-- Shows the notice for source with count errors.
local function ShowNotice(source, count)
    local f = GetNoticeFrame()
    f.body:SetText(NoticeText(source, count))
    local textHeight = f.body.GetStringHeight and f.body:GetStringHeight() or 120
    if type(textHeight) ~= "number" or textHeight <= 0 then textHeight = 120 end
    f:SetHeight(math.floor(textHeight + 92))
    f.seeButton:ClearAllPoints()
    f.seeButton:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 20, 16)
    f:Show()
end
AL.ShowNotice = ShowNotice

-- Shows the notice now, or after combat with one chat line meanwhile.
-- Does nothing when the notice is turned off or was shown less than
-- NOTICE_GAP seconds ago.
local function TriggerNotice()
    if not NyxKnacksDemystifyDB then InitDB() end
    if not NyxKnacksDemystifyDB.floodNotice then return end
    local now = GetTime()
    if lastNoticeTime and now - lastNoticeTime < NOTICE_GAP then return end
    lastNoticeTime = now
    local source, count = TopSource()
    if InCombatLockdown and InCombatLockdown() then
        pendingNotice = { source = source, count = count }
        Print(("too many errors at once%s. Details after combat."):format(source and (", mostly from " .. source) or ""))
        return
    end
    ShowNotice(source, count)
end
AL.TriggerNotice = TriggerNotice

-- Records one error for the flood count and starts the notice when
-- FLOOD_LIMIT errors arrived within FLOOD_WINDOW seconds.
local function NoteForFlood(source)
    local now = GetTime()
    recentErrors[#recentErrors + 1] = { time = now, source = source }
    PruneRecentErrors(now)
    if #recentErrors >= FLOOD_LIMIT then
        TriggerNotice()
    end
end

-- Shows a notice that waited for combat to end.
function AL.ShowPendingNotice()
    if not pendingNotice then return end
    local p = pendingNotice
    pendingNotice = nil
    ShowNotice(p.source, p.count)
end

-- Forgets the flood count and when the notice was last shown.
function AL.ResetNotice()
    recentErrors = {}
    lastNoticeTime = nil
    pendingNotice = nil
end

--------------------------------------------------------------------------
-- Error handling
--------------------------------------------------------------------------

-- Announces one error: chat lines, a history entry, a redraw of the tab's
-- history list and, when autoShow is on, the copy box. Repeats inside the
-- throttle window are skipped, but every error counts toward the too many
-- errors notice. stack is the call stack when it is known (from
-- BugGrabber); it is kept with the history entry and shown in the copy
-- box. Values the game marks as secret are ignored.
local function HandleError(rawMsg, stack)
    if issecretvalue and issecretvalue(rawMsg) then return end
    if type(rawMsg) ~= "string" then
        rawMsg = tostring(rawMsg)
    end
    if type(stack) ~= "string" or (issecretvalue and issecretvalue(stack)) then stack = nil end
    if not NyxKnacksDemystifyDB then InitDB() end

    local addon = GuessAddon(rawMsg)
    local file = GuessFileLine(rawMsg)
    NoteForFlood(addon or file)

    local history = NyxKnacksDemystifyDB.history
    local announce = ShouldAnnounce(rawMsg)
    if not announce then
        -- A quick repeat adds to the count of its saved entry.
        local latest = history[#history]
        if latest and latest.raw == rawMsg then
            latest.count = (latest.count or 1) + 1
        end
        return
    end

    local explanation = Translate(rawMsg)
    local quiet = NyxKnacksDemystifyDB.quiet

    local sourceLabel
    if addon then
        sourceLabel = ("|cffffcc00%s|r"):format(addon)
    elseif file then
        sourceLabel = ("|cffffcc00%s|r"):format(file)
    else
        sourceLabel = "|cffffcc00(unknown source)|r"
    end

    if quiet then
        -- One line a session, so it is clear errors are still being saved.
        if not AL.quietNoted then
            AL.quietNoted = true
            Print("saving errors quietly. Type /demystify to look through them.")
        end
    else
        print(("%s [%s]: %s"):format(PREFIX, sourceLabel, explanation))
        print(("  |cff888888raw: %s|r"):format(rawMsg))
    end

    -- The same error seen before moves to the end with its count.
    local count = 1
    for i = #history, 1, -1 do
        if history[i].raw == rawMsg then
            count = (history[i].count or 1) + 1
            table.remove(history, i)
            break
        end
    end
    table.insert(history, {
        time = date("%H:%M:%S"),
        date = date("%b %d"),
        addon = addon,
        file = (not addon) and file or nil,
        raw = rawMsg,
        stack = stack,
        explanation = explanation,
        count = count,
    })
    while #history > HISTORY_LIMIT do
        table.remove(history, 1)
    end

    if type(AL.RefreshTab) == "function" then
        pcall(AL.RefreshTab)
    end

    if NyxKnacksDemystifyDB.autoShow and not quiet then
        pcall(ShowCopyBox, AL.EntryText({ raw = rawMsg, stack = stack }), false, explanation)
    end
end
AL.HandleError = HandleError

-- Opens a history entry in the copy box: its explanation at the top (worked
-- out again when the entry was saved without one) and its raw text under it.
function AL.ShowEntry(entry, takeFocus)
    local explanation = entry.explanation
    if type(explanation) ~= "string" or explanation == "" then
        explanation = (Translate(tostring(entry.raw or "")))
    end
    ShowCopyBox(AL.EntryText(entry), takeFocus, explanation)
end

-- Returns the text the copy box shows for a history entry: the raw error,
-- then the call stack when it is known.
function AL.EntryText(entry)
    if entry.stack and entry.stack ~= "" then
        return entry.raw .. "\n\n" .. entry.stack
    end
    return entry.raw
end

-- Runs HandleError inside pcall, so a failure in Demystify is reported on
-- one chat line and never breaks the caller.
local function SafeHandle(msg, stack)
    local ok, err = pcall(HandleError, msg, stack)
    if not ok then
        pcall(function()
            print(PREFIX .. " hit an internal error while explaining an error (the raw error still goes to the normal handler): " .. tostring(err))
        end)
    end
end

-- The function installed with seterrorhandler when !BugGrabber is not
-- loaded. It explains the error, then passes it to the handler that was
-- installed before it.
local function ChainedHandler(msg)
    SafeHandle(msg)
    if previousHandler then
        previousHandler(msg)
    end
end
AL.ChainedHandler = ChainedHandler

-- Installs ChainedHandler once, keeping the current handler as the one to
-- pass every error on to.
local function InstallHandler()
    if installed then return end
    if type(geterrorhandler) ~= "function" or type(seterrorhandler) ~= "function" then return end
    previousHandler = geterrorhandler()
    seterrorhandler(ChainedHandler)
    installed = true
end
AL.InstallHandler = InstallHandler

--------------------------------------------------------------------------
-- !BugGrabber
-- BugGrabber replaces seterrorhandler with a function that does nothing,
-- so no other addon can see errors through the error handler while it is
-- loaded. It announces every error it records with the EventRegistry
-- callback "BugGrabber.BugGrabbed" (the error's table ID), and
-- BugGrabber:GetErrorByID returns the error: message, stack, counter,
-- session.
--------------------------------------------------------------------------

local bugGrabberLinked = false
local pauseTicker = nil

-- Returns true when BugGrabber's API is there.
local function HasBugGrabber()
    return type(BugGrabber) == "table" and type(BugGrabber.GetErrorByID) == "function"
        and type(EventRegistry) == "table" and type(EventRegistry.RegisterCallback) == "function"
end

-- Explains the error BugGrabber just recorded.
local function OnBugGrabbed(_, tableID)
    local ok, err = pcall(BugGrabber.GetErrorByID, BugGrabber, tableID)
    if not ok or type(err) ~= "table" then return end
    SafeHandle(err.message, err.stack)
end
AL.OnBugGrabbed = OnBugGrabbed

-- Checks once a second whether BugGrabber has stopped recording because of
-- a flood, and starts the notice when it has.
local function CheckBugGrabberPaused()
    local ok, paused = pcall(BugGrabber.IsPaused, BugGrabber)
    if ok and paused then TriggerNotice() end
end
AL.CheckBugGrabberPaused = CheckBugGrabberPaused

-- Starts taking errors from BugGrabber. Returns true when linked.
local function LinkBugGrabber()
    if bugGrabberLinked then return true end
    if not HasBugGrabber() then return false end
    EventRegistry:RegisterCallback("BugGrabber.BugGrabbed", OnBugGrabbed, AL)
    if type(BugGrabber.IsPaused) == "function" and C_Timer and C_Timer.NewTicker then
        pauseTicker = C_Timer.NewTicker(1, CheckBugGrabberPaused)
    end
    bugGrabberLinked = true
    return true
end
AL.LinkBugGrabber = LinkBugGrabber

-- Returns true when errors come from BugGrabber.
function AL.IsBugGrabberLinked()
    return bugGrabberLinked
end

-- Adds the errors BugGrabber recorded this session before Demystify was
-- listening (while the game was loading) to the history without chat
-- lines, and prints one line saying how many there were.
local function ImportEarlyErrors()
    if not bugGrabberLinked or type(BugGrabber.GetDB) ~= "function" then return 0 end
    local okDb, db = pcall(BugGrabber.GetDB, BugGrabber)
    local okSession, session = pcall(BugGrabber.GetSessionId, BugGrabber)
    if not okDb or type(db) ~= "table" then return 0 end
    local history = NyxKnacksDemystifyDB.history
    local known = {}
    for _, entry in ipairs(history) do known[entry.raw] = true end
    local added = 0
    for _, err in ipairs(db) do
        local msg = type(err) == "table" and err.message
        if type(msg) == "string" and not (issecretvalue and issecretvalue(msg))
            and (not okSession or err.session == session) and not known[msg] then
            known[msg] = true
            local addon = GuessAddon(msg)
            local file = GuessFileLine(msg)
            history[#history + 1] = {
                time = type(err.time) == "number" and date("%H:%M:%S", err.time) or date("%H:%M:%S"),
                addon = addon,
                file = (not addon) and file or nil,
                raw = msg,
                stack = type(err.stack) == "string" and err.stack or nil,
                explanation = (Translate(msg)),
            }
            added = added + 1
        end
    end
    while #history > HISTORY_LIMIT do
        table.remove(history, 1)
    end
    if added > 0 then
        Print(("%d error%s happened while the game was loading. Type /demystify history to see %s."):format(
            added, added == 1 and "" or "s", added == 1 and "it" or "them"))
        if type(AL.RefreshTab) == "function" then pcall(AL.RefreshTab) end
    end
    return added
end
AL.ImportEarlyErrors = ImportEarlyErrors

--------------------------------------------------------------------------
-- Startup
-- When this addon's saved variables have loaded, Demystify links to
-- BugGrabber if it is there, and installs its own error handler if not.
-- At login it tries BugGrabber once more (in case it loaded later) and
-- adds the errors BugGrabber caught while the game was loading. A module
-- turned off in /knacks unregisters its events and never installs
-- anything, so the error handler chain is left as it was.
--------------------------------------------------------------------------

local bootstrap = CreateFrame("Frame")
bootstrap:RegisterEvent("ADDON_LOADED")
bootstrap:RegisterEvent("PLAYER_LOGIN")
bootstrap:RegisterEvent("PLAYER_REGEN_ENABLED")
bootstrap:SetScript("OnEvent", function(_, event, loadedAddonName)
    if event == "ADDON_LOADED" then
        if loadedAddonName ~= ADDON_NAME then return end
        InitDB()
        if not NK:IsEnabled("demystify") then
            AL.disabled = true
            bootstrap:UnregisterAllEvents()
            return
        end
        if not LinkBugGrabber() then
            InstallHandler()
        end
    elseif event == "PLAYER_LOGIN" then
        if AL.disabled then return end
        LinkBugGrabber()
        pcall(ImportEarlyErrors)
    elseif event == "PLAYER_REGEN_ENABLED" then
        AL.ShowPendingNotice()
    end
end)

--------------------------------------------------------------------------
-- Slash commands
-- /demystify and /et run the same handler. With nothing after the command
-- it opens the NyxKnacks window on the Demystify tab.
--------------------------------------------------------------------------

-- Opens the most recent error in the copy box with keyboard focus, or
-- prints that none has been caught.
local function ShowLast()
    local history = NyxKnacksDemystifyDB.history
    local last = history[#history]
    if last then
        AL.ShowEntry(last, true)
    else
        Print("no errors caught yet.")
    end
end
AL.ShowLast = ShowLast

-- Prints the command list.
local function PrintHelp()
    Print("commands (/demystify or /et):")
    print("  /demystify: open the Demystify tab")
    print("  /demystify last: open the most recent error in the copy box")
    print("  /demystify history: list the saved errors with their explanations")
    print("  /demystify clear: clear the history")
    print("  /demystify autoshow on|off: open the copy box by itself on new errors, or not")
    print("  /demystify notice on|off: show a notice when an addon causes too many errors at once, or not")
    print("  /demystify quiet on|off: save errors without chat lines or the copy box, to look through later")
    print("  /demystify help: show this list")
end

SLASH_NYXKNACKS_DEMYSTIFY1 = "/demystify"
SLASH_NYXKNACKS_DEMYSTIFY2 = "/et"
SlashCmdList["NYXKNACKS_DEMYSTIFY"] = function(msg)
    if AL.disabled then
        print(TURNED_OFF)
        return
    end
    msg = strtrim((msg or ""):lower())
    if not NyxKnacksDemystifyDB then InitDB() end

    if msg == "" then
        NK:OpenTab("demystify")

    elseif msg == "last" then
        ShowLast()

    elseif msg == "history" then
        if #NyxKnacksDemystifyDB.history == 0 then
            Print("no errors caught yet.")
        else
            for _, entry in ipairs(NyxKnacksDemystifyDB.history) do
                local times = (entry.count or 1) > 1 and (" (x%d)"):format(entry.count) or ""
                print(("  [%s] %s%s: %s"):format(entry.time, entry.addon or entry.file or "?", times, entry.explanation))
            end
        end

    elseif msg == "clear" then
        AL.ClearHistory()
        Print("history cleared.")

    elseif msg == "autoshow on" then
        NyxKnacksDemystifyDB.autoShow = true
        if type(AL.RefreshTab) == "function" then AL.RefreshTab() end
        Print("the copy box will open by itself on new errors.")

    elseif msg == "quiet on" or msg == "quiet off" then
        NyxKnacksDemystifyDB.quiet = (msg == "quiet on")
        AL.quietNoted = false
        if type(AL.RefreshTab) == "function" then AL.RefreshTab() end
        if NyxKnacksDemystifyDB.quiet then
            Print("errors are saved quietly, with no chat lines or copy box. Type /demystify to look through them.")
        else
            Print("errors are explained in chat again.")
        end

    elseif msg == "notice on" or msg == "notice off" then
        NyxKnacksDemystifyDB.floodNotice = (msg == "notice on")
        if type(AL.RefreshTab) == "function" then AL.RefreshTab() end
        if NyxKnacksDemystifyDB.floodNotice then
            Print("a notice will show when an addon causes too many errors at once.")
        else
            Print("the too many errors notice is off. BugGrabber's chat line still appears.")
        end

    elseif msg == "autoshow off" then
        NyxKnacksDemystifyDB.autoShow = false
        if type(AL.RefreshTab) == "function" then AL.RefreshTab() end
        Print("the copy box will not open by itself. Check chat, or type /demystify last to open the most recent error.")

    else
        PrintHelp()
    end
end
