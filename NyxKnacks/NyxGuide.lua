-- NyxKnacks/NyxGuide.lua
-- Last updated: December 5, 2026 4:22pm Pacific
--
-- NyxNexus welcome, what's new and tour, shared by the Nyx addons. In code
-- it is the global table NyxGuide. The same file ships in more than one
-- addon; the copy with the highest NYXGUIDE_VERSION wins and an older or
-- equal copy does nothing. It uses no addon's private table.
--
-- Each addon registers itself with NyxGuide:RegisterAddon(info):
--   key      "studio" or "knacks" (also the order: studio first)
--   name     the addon's name, e.g. "NyxStudio"
--   version  the addon's version, e.g. "1.0.0"
--   notes    the addon's release notes (see ReleaseNotes.lua), or nil
--   flags    a saved table (account-wide) NyxGuide writes what was seen to
--   steps    function returning the addon's tour steps, or nil
--   home     function that opens the addon's window on its Home tab
--   hide     function that closes the addon's window (the tour closes it
--            when it moves on to the next addon's steps)
--   links    list of { label = "...", url = "..." } shown in the welcome
--            in boxes the player can copy from (the game opens no links)
--
-- A tour step: { title = "...", text = "...", open = function() end,
-- target = function() return frame or { frame, ... } or nil end }. open
-- runs first; the target frames are outlined (several are outlined as one
-- box). A step with no target shows its note in the middle of the screen.
--
-- Once per account, a few seconds after login, the welcome window shows.
-- After that, when an addon's version is newer than the one last seen and
-- its notes have entries for the versions in between, the window shows
-- what's new instead. /nyx welcome, /nyx news and /nyx tour open them by
-- hand.

local NYXGUIDE_VERSION = 1

local existing = NyxGuide
if type(existing) == "table" and type(existing.version) == "number" and existing.version >= NYXGUIDE_VERSION then
    return
end

local Guide = type(existing) == "table" and existing or {}
NyxGuide = Guide
Guide.version = NYXGUIDE_VERSION
Guide.addons = type(Guide.addons) == "table" and Guide.addons or {}

-- The order addons appear in, in the tour and in what's new.
local ORDER = { studio = 1, knacks = 2 }

-- How long after login the welcome or what's new window waits, in seconds.
Guide.LOGIN_DELAY = 4

--------------------------------------------------------------------------
-- Look: the flat dark style of NyxNexus.
--------------------------------------------------------------------------

local FLAT = "Interface\\Buttons\\WHITE8x8"
local WINDOW_BG = { 0.06, 0.06, 0.06, 0.97 }
local BUTTON_BG = { 0.02, 0.02, 0.02, 1 }
local BUTTON_BORDER = { 0.2, 0.2, 0.2, 1 }
local HOVER = { 0.2, 0.8, 0.9, 1 }
local BORDER = { 0, 0, 0, 1 }
local GOLD = { 1, 0.82, 0 }
local MUTED = { 0.6, 0.6, 0.6 }
local TEAL = { 0.2, 1, 0.8 }
local DIM = { 0, 0, 0, 0.55 }

local function Flat(frame, bg, border)
    pcall(frame.SetBackdrop, frame, { bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    pcall(frame.SetBackdropColor, frame, unpack(bg))
    pcall(frame.SetBackdropBorderColor, frame, unpack(border))
end

-- A flat button whose border lights up on hover.
local function Button(parent, width, height, text)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    Flat(btn, BUTTON_BG, BUTTON_BORDER)
    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn:SetFontString(label)
    btn:SetText(text)
    btn:SetScript("OnEnter", function(self) pcall(self.SetBackdropBorderColor, self, unpack(HOVER)) end)
    btn:SetScript("OnLeave", function(self) pcall(self.SetBackdropBorderColor, self, unpack(BUTTON_BORDER)) end)
    return btn
end

-- A font string with the given font object, color and wrap width.
local function Text(parent, text, font, color, width)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if width then fs:SetWidth(width) end
    if color then fs:SetTextColor(color[1], color[2], color[3]) end
    fs:SetText(text or "")
    return fs
end

local function InCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

local function Say(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ffccNyxNexus|r: " .. tostring(msg))
    end
end

--------------------------------------------------------------------------
-- Registry and saved flags
--------------------------------------------------------------------------

-- Returns the registered addons in display order.
function Guide:Addons()
    local list = {}
    for _, info in pairs(self.addons) do list[#list + 1] = info end
    table.sort(list, function(a, b) return (ORDER[a.key] or 9) < (ORDER[b.key] or 9) end)
    return list
end

-- Registers an addon (see the top of this file). A second call with the
-- same key replaces the first.
function Guide:RegisterAddon(info)
    if type(info) ~= "table" or type(info.key) ~= "string" then return end
    if type(info.flags) == "table" and type(info.flags.seenVersions) ~= "table" then info.flags.seenVersions = {} end
    self.addons[info.key] = info
    self:HookLogin()
end

-- Returns every registered addon's saved flags table.
local function FlagTables()
    local out = {}
    for _, info in pairs(Guide.addons) do
        if type(info.flags) == "table" then out[#out + 1] = info.flags end
    end
    return out
end

-- Returns true when any addon's flags say the welcome was seen.
function Guide:WelcomeSeen()
    for _, t in ipairs(FlagTables()) do
        if t.welcomeSeen then return true end
    end
    return false
end

-- Splits "1.2.10" into numbers. Words or missing parts count as 0.
local function VersionParts(v)
    local out = {}
    for part in tostring(v or ""):gmatch("[^%.]+") do out[#out + 1] = tonumber(part:match("^%d+")) or 0 end
    return out
end

-- Returns -1, 0 or 1 as version a is older than, the same as or newer
-- than version b.
function Guide.CompareVersions(a, b)
    local pa, pb = VersionParts(a), VersionParts(b)
    for i = 1, math.max(#pa, #pb) do
        local x, y = pa[i] or 0, pb[i] or 0
        if x < y then return -1 elseif x > y then return 1 end
    end
    return 0
end

-- Returns the newest version of addon name that any flags table saw, or
-- nil.
function Guide:SeenVersion(name)
    local best
    for _, t in ipairs(FlagTables()) do
        local v = type(t.seenVersions) == "table" and t.seenVersions[name]
        if type(v) == "string" and (not best or Guide.CompareVersions(v, best) > 0) then best = v end
    end
    return best
end

-- Writes into every flags table that the welcome was seen and which
-- version of each addon was seen.
function Guide:MarkSeen()
    local tables = FlagTables()
    for _, t in ipairs(tables) do
        t.welcomeSeen = true
        if type(t.seenVersions) ~= "table" then t.seenVersions = {} end
        for _, info in pairs(self.addons) do
            if type(info.name) == "string" and info.version then t.seenVersions[info.name] = tostring(info.version) end
        end
    end
end

-- Returns what's new: a list of { info, entries } with each addon's notes
-- entries newer than the version last seen (all of them when all is
-- true) and not newer than its version. A seen version newer than the
-- addon's own (a version number started over) counts as its own.
function Guide:NewNotes(all)
    local out = {}
    for _, info in ipairs(self:Addons()) do
        local seen = not all and self:SeenVersion(info.name) or nil
        if seen and Guide.CompareVersions(seen, info.version) > 0 then seen = info.version end
        local entries = {}
        for _, e in ipairs(type(info.notes) == "table" and info.notes or {}) do
            local v = e.version
            local afterSeen = not seen or Guide.CompareVersions(v, seen) > 0
            local upToNow = Guide.CompareVersions(v, info.version) <= 0
            if afterSeen and upToNow and ((e.new and #e.new > 0) or (e.fixed and #e.fixed > 0)) then
                entries[#entries + 1] = e
            end
        end
        table.sort(entries, function(a, b) return Guide.CompareVersions(a.version, b.version) > 0 end)
        if #entries > 0 then out[#out + 1] = { info = info, entries = entries } end
    end
    return out
end

--------------------------------------------------------------------------
-- The welcome and what's new window
--------------------------------------------------------------------------

local WIN_W, WIN_H = 460, 400
local WIN_H_MIN, WIN_H_MAX = 220, 520
local INNER = WIN_W - 40

Guide.WELCOME_TITLE = "Welcome to NyxNexus!"
Guide.WELCOME_TEXT = "Thank you so much for downloading! This is my very first addon, and it means a lot that you're giving it a try.\n\n"
    .. "If something breaks, feels confusing, or you have an idea, please tell me in the comments on CurseForge. Every bit of feedback helps.\n\n"
    .. "I'm so excited to see the amazing things you create. If you make something you love, I hope you'll share it!"
Guide.WELCOME_SIGNATURE = "Nyx"

-- Builds the window once.
function Guide:BuildWindow()
    if self.window then return self.window end
    local f = CreateFrame("Frame", "NyxGuideWindow", UIParent, "BackdropTemplate")
    f:SetSize(WIN_W, WIN_H)
    f:SetPoint("CENTER", UIParent, "CENTER", 0, 60)
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    Flat(f, WINDOW_BG, BORDER)
    f:Hide()

    f.title = Text(f, "", "GameFontNormalLarge", TEAL)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -18)

    -- The body scrolls when the notes are long.
    local scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 20, -52)
    scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 52)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(INNER, 10)
    scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local max = math.max(0, (body:GetHeight() or 0) - (self:GetHeight() or 0))
        local v = math.max(0, math.min(max, (self:GetVerticalScroll() or 0) - delta * 30))
        self:SetVerticalScroll(v)
    end)
    f.scroll, f.body = scroll, body
    f.lines = {}

    f.primary = Button(f, 140, 24, "Take the tour")
    f.primary:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -20, 16)
    f.secondary = Button(f, 120, 24, "Maybe later")
    f.secondary:SetPoint("RIGHT", f.primary, "LEFT", -8, 0)
    f.secondary:SetScript("OnClick", function() f:Hide() end)

    if NyxHub and type(NyxHub.AddEscapeCatcher) == "function" then pcall(NyxHub.AddEscapeCatcher, NyxHub, f) end
    self.window = f
    return f
end

-- Puts lines of text in the body, top to bottom. Each line is { text,
-- font, color, gap } (gap: space above it).
-- Returns the i-th copy box of the window: a one-line box whose text
-- cannot be changed and is all selected when clicked, ready for Ctrl+C.
local function CopyBox(f, i)
    f.boxes = f.boxes or {}
    local box = f.boxes[i]
    if box then return box end
    box = CreateFrame("EditBox", nil, f.body, "BackdropTemplate")
    box:SetSize(INNER, 20)
    box:SetAutoFocus(false)
    box:SetFontObject("GameFontHighlightSmall")
    box:SetTextInsets(6, 6, 0, 0)
    Flat(box, BUTTON_BG, BUTTON_BORDER)
    box:SetScript("OnEditFocusGained", function(self) self:HighlightText() end)
    box:SetScript("OnMouseUp", function(self) self:HighlightText() end)
    box:SetScript("OnTextChanged", function(self, user)
        if user and self.url then self:SetText(self.url); self:HighlightText() end
    end)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    f.boxes[i] = box
    return box
end

-- Puts lines in the body, top to bottom. A line { link = url } is a copy
-- box holding url.
local function FillBody(f, lines)
    for _, fs in ipairs(f.lines) do fs:Hide() end
    for _, b in ipairs(f.boxes or {}) do b:Hide() end
    local y, nBox = 0, 0
    local textLines = {}
    for _, l in ipairs(lines) do
        if l.link then
            nBox = nBox + 1
            local box = CopyBox(f, nBox)
            box.url = l.link
            box:SetText(l.link)
            box:SetCursorPosition(0)
            box:ClearAllPoints()
            y = y + (l.gap or 4)
            box:SetPoint("TOPLEFT", f.body, "TOPLEFT", 0, -y)
            box:Show()
            y = y + 20
        else
            textLines[#textLines + 1] = l
            l.y = nil
            local i = #textLines
            local fs = f.lines[i]
            if not fs then
                fs = Text(f.body, "", nil, nil, INNER)
                f.lines[i] = fs
            end
            fs:SetFontObject(l.font or "GameFontHighlight")
            local c = l.color or { 1, 1, 1 }
            fs:SetTextColor(c[1], c[2], c[3])
            fs:SetWidth(INNER - (l.indent or 0))
            fs:SetText(l.text or "")
            fs:ClearAllPoints()
            y = y + (l.gap or 0)
            fs:SetPoint("TOPLEFT", f.body, "TOPLEFT", l.indent or 0, -y)
            fs:Show()
            local h = fs:GetStringHeight()
            if type(h) ~= "number" or h <= 0 then h = 14 end
            y = y + h
        end
    end
    f.body:SetHeight(math.max(10, y))
    f.scroll:SetVerticalScroll(0)
    -- The window fits its text, up to WIN_H_MAX; longer text scrolls.
    f:SetHeight(math.max(WIN_H_MIN, math.min(WIN_H_MAX, y + 104)))
end

-- Returns the body lines for what's new (from Guide:NewNotes).
local function NotesLines(news)
    local lines = {}
    for i, n in ipairs(news) do
        for j, e in ipairs(n.entries) do
            local head = n.info.name .. " " .. tostring(e.version)
            if e.date then head = head .. "  |cff999999" .. e.date .. "|r" end
            lines[#lines + 1] = { text = head, font = "GameFontNormal", color = GOLD, gap = (i == 1 and j == 1) and 0 or 14 }
            for _, part in ipairs({ { "New", e.new }, { "Fixed", e.fixed } }) do
                if type(part[2]) == "table" and #part[2] > 0 then
                    lines[#lines + 1] = { text = part[1], font = "GameFontNormalSmall", color = TEAL, gap = 6 }
                    for _, item in ipairs(part[2]) do
                        lines[#lines + 1] = { text = "- " .. tostring(item), font = "GameFontHighlightSmall", gap = 3, indent = 8 }
                    end
                end
            end
        end
    end
    return lines
end

-- Shows the welcome window.
function Guide:ShowWelcome()
    local f = self:BuildWindow()
    f.title:SetText(self.WELCOME_TITLE)
    local lines = {
        { text = self.WELCOME_TEXT, font = "GameFontHighlight" },
        { text = self.WELCOME_SIGNATURE, font = "GameFontNormal", color = TEAL, gap = 12 },
    }
    -- Each addon's pages, in copy boxes.
    local first = true
    for _, info in ipairs(self:Addons()) do
        for _, link in ipairs(type(info.links) == "table" and info.links or {}) do
            if type(link.url) == "string" and link.url ~= "" then
                if first then
                    lines[#lines + 1] = { text = "Click a box, then press Ctrl+C to copy the address.", font = "GameFontHighlightSmall", color = MUTED, gap = 16 }
                    first = false
                end
                lines[#lines + 1] = { text = link.label or info.name, font = "GameFontNormalSmall", color = GOLD, gap = 8 }
                lines[#lines + 1] = { link = link.url, gap = 3 }
            end
        end
    end
    lines[#lines + 1] = { text = "Take the tour to see where everything is. You can take it again any time from the Home tab or with /nyx tour.", font = "GameFontHighlightSmall", color = MUTED, gap = 18 }
    FillBody(f, lines)
    f.primary:SetText("Take the tour")
    f.primary:SetScript("OnClick", function() f:Hide(); Guide:StartTour() end)
    f.secondary:SetText("Maybe later")
    f.secondary:Show()
    f.mode = "welcome"
    f:Show()
    self:MarkSeen()
end

-- Shows what's new. all: every entry up to each addon's version, not
-- only those since the version last seen. Returns false when there is
-- nothing to show.
function Guide:ShowNews(all)
    local news = self:NewNotes(all)
    if #news == 0 then
        if all then Say("There are no release notes yet.") end
        return false
    end
    local f = self:BuildWindow()
    f.title:SetText("What's new")
    FillBody(f, NotesLines(news))
    f.primary:SetText("Close")
    f.primary:SetScript("OnClick", function() f:Hide() end)
    f.secondary:SetText("Take the tour")
    f.secondary:SetScript("OnClick", function() f:Hide(); Guide:StartTour() end)
    f.secondary:Show()
    f.mode = "news"
    f:Show()
    self:MarkSeen()
    return true
end

-- At login: the welcome once per account, else what's new when there is
-- any. Waits for combat to end.
function Guide:CheckOnLogin()
    if InCombat() then
        local waiter = CreateFrame("Frame")
        waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        waiter:SetScript("OnEvent", function(w)
            w:UnregisterAllEvents()
            Guide:CheckOnLogin()
        end)
        return
    end
    if next(self.addons) == nil then return end
    if not self:WelcomeSeen() then
        self:ShowWelcome()
    elseif not self:ShowNews(false) then
        self:MarkSeen()
    end
end

-- Runs Guide:CheckOnLogin a few seconds after the first world entry of
-- the session. Set up once.
function Guide:HookLogin()
    if self.loginHooked then return end
    self.loginHooked = true
    local f = CreateFrame("Frame")
    f:RegisterEvent("PLAYER_ENTERING_WORLD")
    f:SetScript("OnEvent", function(w)
        w:UnregisterAllEvents()
        if C_Timer and C_Timer.After then
            C_Timer.After(Guide.LOGIN_DELAY, function() Guide:CheckOnLogin() end)
        else
            Guide:CheckOnLogin()
        end
    end)
end

--------------------------------------------------------------------------
-- The tour
--------------------------------------------------------------------------

local NOTE_W = 300
local PAD = 6

Guide.TOUR_START = { addon = "NyxNexus", title = "Welcome to the tour",
    text = "This shows where things are and what you can do. Next and Back move between steps; End tour (or Escape) stops it. Nothing in the tour changes your settings." }
Guide.TOUR_END = { addon = "NyxNexus", title = "You're all set",
    text = "Take the tour again any time with Take the tour on the Home tab, or /nyx tour. /nyx news shows the release notes. Questions, ideas or a bug? Leave a comment on CurseForge." }

-- Returns the tour's steps: the opening step, every step of every
-- registered addon in order (each gets its addon's name as step.addon),
-- and the closing step.
function Guide:TourSteps()
    local all = { self.TOUR_START }
    for _, info in ipairs(self:Addons()) do
        if type(info.steps) == "function" then
            local ok, steps = pcall(info.steps)
            if ok and type(steps) == "table" then
                for _, s in ipairs(steps) do
                    s.addon = s.addon or info.name
                    all[#all + 1] = s
                end
            end
        end
    end
    all[#all + 1] = self.TOUR_END
    return all
end

-- Builds the tour's frames once: four dark panels round a hole (they
-- take the clicks that land on them), the outline round the hole, and
-- the note.
function Guide:BuildTour()
    if self.tour then return self.tour end
    local t = {}
    local shade = CreateFrame("Frame", "NyxGuideTour", UIParent)
    shade:SetAllPoints(UIParent)
    shade:SetFrameStrata("FULLSCREEN_DIALOG")
    shade:Hide()
    t.shade = shade
    t.dims = {}
    for i = 1, 4 do
        local d = CreateFrame("Frame", nil, shade)
        d:EnableMouse(true)
        local tex = d:CreateTexture(nil, "BACKGROUND")
        tex:SetAllPoints(d)
        tex:SetColorTexture(DIM[1], DIM[2], DIM[3], DIM[4])
        t.dims[i] = d
    end
    local ring = CreateFrame("Frame", nil, shade, "BackdropTemplate")
    pcall(ring.SetBackdrop, ring, { edgeFile = FLAT, edgeSize = 2 })
    pcall(ring.SetBackdropBorderColor, ring, TEAL[1], TEAL[2], TEAL[3], 1)
    ring.elapsed = 0
    ring:SetScript("OnUpdate", function(self, dt)
        self.elapsed = (self.elapsed or 0) + (dt or 0)
        self:SetAlpha(0.65 + 0.35 * math.abs(math.sin(self.elapsed * 2.5)))
    end)
    t.ring = ring

    local note = CreateFrame("Frame", "NyxGuideTourNote", shade, "BackdropTemplate")
    note:SetWidth(NOTE_W)
    note:SetFrameLevel(ring:GetFrameLevel() + 5)
    note:EnableMouse(true)
    note:SetClampedToScreen(true)
    Flat(note, WINDOW_BG, { TEAL[1], TEAL[2], TEAL[3], 1 })
    note.addon = Text(note, "", "GameFontDisableSmall", MUTED)
    note.addon:SetPoint("TOPLEFT", note, "TOPLEFT", 12, -10)
    note.count = Text(note, "", "GameFontDisableSmall", MUTED)
    note.count:SetPoint("TOPRIGHT", note, "TOPRIGHT", -12, -10)
    note.count:SetJustifyH("RIGHT")
    note.title = Text(note, "", "GameFontNormal", GOLD, NOTE_W - 24)
    note.title:SetPoint("TOPLEFT", note.addon, "BOTTOMLEFT", 0, -6)
    note.text = Text(note, "", "GameFontHighlightSmall", nil, NOTE_W - 24)
    note.text:SetPoint("TOPLEFT", note.title, "BOTTOMLEFT", 0, -6)
    note.nextBtn = Button(note, 80, 22, "Next")
    note.nextBtn:SetPoint("BOTTOMRIGHT", note, "BOTTOMRIGHT", -10, 10)
    -- The step changes a moment after the click, once the button is let go.
    local function later(fn)
        if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
    end
    note.nextBtn:SetScript("OnClick", function() later(function() Guide:TourGo(1) end) end)
    note.backBtn = Button(note, 80, 22, "Back")
    note.backBtn:SetPoint("RIGHT", note.nextBtn, "LEFT", -6, 0)
    note.backBtn:SetScript("OnClick", function() later(function() Guide:TourGo(-1) end) end)
    note.endBtn = Button(note, 80, 22, "End tour")
    note.endBtn:SetPoint("BOTTOMLEFT", note, "BOTTOMLEFT", 10, 10)
    note.endBtn:SetScript("OnClick", function() Guide:EndTour() end)
    t.note = note
    if NyxHub and type(NyxHub.AddEscapeCatcher) == "function" then pcall(NyxHub.AddEscapeCatcher, NyxHub, note) end
    note:HookScript("OnHide", function()
        if Guide.tourActive and not Guide.tourPausing and not Guide.tourStepping then Guide:EndTour() end
    end)

    -- Combat pauses the tour; it comes back where it was afterwards.
    local watcher = CreateFrame("Frame")
    watcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    watcher:RegisterEvent("PLAYER_REGEN_ENABLED")
    watcher:SetScript("OnEvent", function(_, event)
        if not Guide.tourActive then return end
        if event == "PLAYER_REGEN_DISABLED" then
            Guide.tourPausing = true
            shade:Hide()
            Guide.tourPausing = false
            Guide.tourPaused = true
            Say("The tour is paused for combat. It comes back when combat ends.")
        elseif Guide.tourPaused then
            Guide.tourPaused = false
            Guide:ShowStep()
        end
    end)
    self.tour = t
    return t
end

-- Returns the left, bottom, right and top of a frame or of several frames
-- together, on screen, or nil when none is shown.
local function TargetRect(target)
    local list = type(target) == "table" and not target.GetObjectType and target or { target }
    local l, b, r, top
    for _, fr in ipairs(list) do
        if type(fr) == "table" and fr.GetLeft and (not fr.IsVisible or fr:IsVisible()) then
            local fl, fb, fw, fh = fr:GetLeft(), fr:GetBottom(), fr:GetWidth(), fr:GetHeight()
            if type(fl) == "number" and type(fb) == "number" and type(fw) == "number" and type(fh) == "number" then
                local s = (fr.GetEffectiveScale and fr:GetEffectiveScale() or 1) / (UIParent:GetEffectiveScale() or 1)
                fl, fb, fw, fh = fl * s, fb * s, fw * s, fh * s
                l = l and math.min(l, fl) or fl
                b = b and math.min(b, fb) or fb
                r = r and math.max(r, fl + fw) or fl + fw
                top = top and math.max(top, fb + fh) or fb + fh
            end
        end
    end
    if not l then return nil end
    return l - PAD, b - PAD, r + PAD, top + PAD
end

-- Places the four dark panels round the hole (l, b, r, t), or over the
-- whole screen when there is no hole.
local function PlaceDims(t, l, b, r, top)
    local W, H = UIParent:GetWidth() or 1920, UIParent:GetHeight() or 1080
    local d = t.dims
    for _, dim in ipairs(d) do dim:ClearAllPoints() end
    if not l then
        d[1]:SetAllPoints(UIParent)
        for i = 2, 4 do d[i]:Hide() end
        d[1]:Show()
        return
    end
    -- Above, below, left and right of the hole.
    d[1]:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, top)
    d[1]:SetSize(W, math.max(1, H - top))
    d[2]:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, 0)
    d[2]:SetSize(W, math.max(1, b))
    d[3]:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 0, b)
    d[3]:SetSize(math.max(1, l), math.max(1, top - b))
    d[4]:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", r, b)
    d[4]:SetSize(math.max(1, W - r), math.max(1, top - b))
    for _, dim in ipairs(d) do dim:Show() end
end

-- Places the note beside the hole: to the right when there is room, else
-- to the left, else below or above; in the middle with no hole.
local function PlaceNote(note, l, b, r, top)
    note:ClearAllPoints()
    if not l then
        note:SetPoint("CENTER", UIParent, "CENTER", 0, 80)
        return
    end
    local W = UIParent:GetWidth() or 1920
    local nh = note:GetHeight() or 150
    if W - r > NOTE_W + 20 then
        note:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", r + 12, top)
    elseif l > NOTE_W + 20 then
        note:SetPoint("TOPRIGHT", UIParent, "BOTTOMLEFT", l - 12, top)
    elseif b > nh + 20 then
        note:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", l, b - 12)
    else
        note:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, top + 12)
    end
end

-- Shows the current step: runs its open, then (a moment later, so the
-- window has drawn) outlines its target and places its note.
function Guide:ShowStep()
    local t = self:BuildTour()
    local step = self.tourSteps and self.tourSteps[self.tourIndex]
    if not step then self:EndTour(); return end
    if InCombat() then self.tourPaused = true; return end
    -- Moving to another addon's steps closes the window of the addon
    -- whose steps came before (NyxNexus's own steps change nothing).
    local mine
    for _, info in pairs(self.addons) do
        if info.name == step.addon then mine = info end
    end
    local last = self.tourLastAddon
    if mine and last and last ~= mine then
        if type(last.hide) == "function" then pcall(last.hide) end
    end
    if mine then self.tourLastAddon = mine end
    self.tourStepping = true
    if type(step.open) == "function" then pcall(step.open) end
    self.tourStepping = false
    local note = t.note
    note.addon:SetText(step.addon or "")
    note.count:SetText(("Step %d of %d"):format(self.tourIndex, #self.tourSteps))
    note.title:SetText(step.title or "")
    note.text:SetText(step.text or "")
    note.backBtn:SetEnabled(self.tourIndex > 1)
    note.nextBtn:SetText(self.tourIndex == #self.tourSteps and "Finish" or "Next")
    local th = note.title:GetStringHeight()
    local xh = note.text:GetStringHeight()
    if type(th) ~= "number" then th = 14 end
    if type(xh) ~= "number" then xh = 40 end
    note:SetHeight(10 + 12 + 6 + th + 6 + xh + 16 + 22 + 10)
    local function place()
        if not self.tourActive or self.tourSteps[self.tourIndex] ~= step then return end
        local target
        if type(step.target) == "function" then
            local ok, v = pcall(step.target)
            if ok then target = v end
        end
        local l, b, r, top
        if target then l, b, r, top = TargetRect(target) end
        PlaceDims(t, l, b, r, top)
        if l then
            t.ring:ClearAllPoints()
            t.ring:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", l, b)
            t.ring:SetSize(r - l, top - b)
            t.ring:Show()
        else
            t.ring:Hide()
        end
        PlaceNote(note, l, b, r, top)
        t.shade:Show()
        note:Show()
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.05, place) else place() end
end

-- Starts the tour at its first step. Not in combat.
function Guide:StartTour()
    if InCombat() then
        Say("The tour can start once combat ends.")
        return
    end
    local steps = self:TourSteps()
    if #steps <= 2 then return end
    if self.window then self.window:Hide() end
    self.tourSteps = steps
    self.tourIndex = 1
    self.tourLastAddon = nil
    self.tourActive = true
    self.tourPaused = false
    self:ShowStep()
end

-- Goes forward (1) or back (-1) one step; past the last step ends the
-- tour.
function Guide:TourGo(delta)
    if not self.tourActive then return end
    local i = (self.tourIndex or 1) + delta
    if i < 1 then return end
    if i > #self.tourSteps then
        self:EndTour()
        Say("That's the tour. Take it again any time from the Home tab or with /nyx tour.")
        return
    end
    self.tourIndex = i
    self:ShowStep()
end

-- Ends the tour and hides its frames.
function Guide:EndTour()
    self.tourActive = false
    self.tourPaused = false
    if self.tour then
        self.tour.shade:Hide()
    end
end

-- Returns true while the tour is running (shown or paused).
function Guide:TourRunning()
    return self.tourActive and true or false
end

--------------------------------------------------------------------------
-- /nyx welcome, /nyx news and /nyx tour (NyxHub passes them here)
--------------------------------------------------------------------------

if NyxHub then
    NyxHub.commands = type(NyxHub.commands) == "table" and NyxHub.commands or {}
    NyxHub.commands.welcome = { help = "/nyx welcome shows the welcome window again.", run = function() NyxGuide:ShowWelcome() end }
    NyxHub.commands.news = { help = "/nyx news shows the release notes.", run = function() NyxGuide:ShowNews(true) end }
    NyxHub.commands.tour = { help = "/nyx tour starts the tour of the Nyx addons.", run = function() NyxGuide:StartTour() end }
end
