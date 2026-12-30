-- NyxKnacks/Window.lua
-- Last updated: December 29, 2026 10:30pm Pacific
--
-- The NyxKnacks main window: a menu on the left (Home, then one line per
-- module) and the selected tab's page on the right. The Home tab has a
-- card per module that opens its tab and turns it on or off. The window is
-- built the first time it is opened and remembers its position and the
-- tab shown last. This file also connects NyxKnacks to NyxNexus, the
-- window opened with /nyx (NyxHub.lua).

local ADDON_NAME, NK = ...
local UI = NK.UI

local Window = {}
NK.Window = Window

--------------------------------------------------------------------------
-- Layout
-- Sizes in pixels. The page area is the part of the window to the right
-- of the tab column.
--------------------------------------------------------------------------

local TITLE_HEIGHT = 30
-- The menu is a little wider than NyxStudio's (176), so the longest name,
-- Feast and Cauldron Timer, fits.
local NAV_WIDTH, NAV_BUTTON_HEIGHT, NAV_GAP = 200, 28, 2
local PAGE_X, PAGE_WIDTH, PAGE_HEIGHT = 224, NK.PAGE_WIDTH, NK.PAGE_HEIGHT
local WINDOW_WIDTH, WINDOW_HEIGHT = PAGE_X + PAGE_WIDTH + 12, PAGE_HEIGHT + 42 + 10
-- The Home page banner, in the page's top right corner. The art is 3336 by
-- 536 and fills the top 165 rows of a 1024 by 256 texture.
local BANNER_WIDTH = 300
local BANNER_HEIGHT = math.floor(BANNER_WIDTH * 536 / 3336 + 0.5)
local BANNER_TEX_BOTTOM = 165 / 256
-- The Home page's cards, two to a row.
local CARD_GAP, CARD_H = 12, 104
local CARD_W = math.floor((PAGE_WIDTH - CARD_GAP) / 2)
-- The picture on each module's card, one of the game's icons.
local CARD_ICONS = {
    talent = "Interface\\Icons\\Ability_Marksmanship",
    macro = "Interface\\Icons\\INV_Misc_Wrench_01",
    feast = "Interface\\Icons\\INV_Misc_Food_15",
    crest = "Interface\\Icons\\INV_Shield_06",
    demystify = "Interface\\Icons\\INV_Misc_Spyglass_02",
    keys = "Interface\\Icons\\INV_Misc_Key_03",
}

-- Returns the path of a texture in the Art folder; in World of Warcraft:
-- Forever it is the version of the art whose name ends in _Forever.
local function ArtPath(name)
    return "Interface\\AddOns\\NyxKnacks\\Art\\" .. name .. (NK.IsForever and "_Forever" or "")
end

--------------------------------------------------------------------------
-- Last-updated text
-- The footer shows NyxKnacks' entry in NyxNexus_LastUpdated, which Core.lua
-- sets as "YYYY-MM-DD HH:MM" in 24-hour Pacific time.
--------------------------------------------------------------------------

local MONTH_NAMES = {
    "January", "February", "March", "April", "May", "June",
    "July", "August", "September", "October", "November", "December",
}

local DAYS_IN_MONTH = { 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31 }

-- Returns the number of days in the given month, counting leap years.
local function DaysInMonth(year, month)
    if month == 2 and year % 4 == 0 and (year % 100 ~= 0 or year % 400 == 0) then
        return 29
    end
    return DAYS_IN_MONTH[month]
end

-- Turns a "YYYY-MM-DD HH:MM" stamp into display text such as
-- "October 9, 2026 12:50am Pacific". Returns nil for anything that is not
-- a string in exactly that shape, or whose date or time is out of range.
function Window.FormatStamp(stamp)
    if type(stamp) ~= "string" then return nil end
    local year, month, day, hour, minute = stamp:match("^(%d%d%d%d)%-(%d%d)%-(%d%d) (%d%d):(%d%d)$")
    if not year then return nil end
    month, day, hour, minute = tonumber(month), tonumber(day), tonumber(hour), tonumber(minute)
    if month < 1 or month > 12 then return nil end
    if day < 1 or day > DaysInMonth(tonumber(year), month) then return nil end
    if hour > 23 or minute > 59 then return nil end
    local hour12 = hour % 12
    if hour12 == 0 then hour12 = 12 end
    return ("%s %d, %s %d:%02d%s Pacific"):format(MONTH_NAMES[month], day, year, hour12, minute, hour < 12 and "am" or "pm")
end

-- Returns the footer's "Last updated: ..." line for NyxKnacks.
local function LastUpdatedLine()
    local stamp = type(NyxNexus_LastUpdated) == "table" and NyxNexus_LastUpdated[ADDON_NAME] or nil
    return "Last updated: " .. (Window.FormatStamp(stamp) or "unknown")
end

--------------------------------------------------------------------------
-- Module state at load
-- A module sets itself up only when the game loads the addon, so turning
-- it on or off on the Home tab takes effect after /reload. Window.loadedOn
-- records which modules were on at load, and a module tab is built only
-- when its module was on at load.
--------------------------------------------------------------------------

Window.loadedOn = {}

local loader = CreateFrame("Frame")
loader:RegisterEvent("ADDON_LOADED")
loader:SetScript("OnEvent", function(self, event, name)
    if name ~= ADDON_NAME then return end
    for _, m in ipairs(NK.ModuleOrder) do
        Window.loadedOn[m.key] = NK:IsEnabled(m.key)
    end
    Window.ConnectNyxHub()
    Window.ConnectNyxGuide()
    self:UnregisterEvent("ADDON_LOADED")
end)

--------------------------------------------------------------------------
-- The tab shown last, across logins
-- A login or a character swap forgets the tab shown last, so the window
-- opens on the Home tab; a /reload keeps it. PLAYER_ENTERING_WORLD says
-- which one it is (isInitialLogin is true only after a login).
--------------------------------------------------------------------------

-- Forgets the tab shown last.
function Window.ForgetLastTab()
    NK:GetDB().lastTab = nil
end

Window.loginWatcher = CreateFrame("Frame")
Window.loginWatcher:RegisterEvent("PLAYER_ENTERING_WORLD")
Window.loginWatcher:SetScript("OnEvent", function(_, _, isInitialLogin)
    if isInitialLogin then Window.ForgetLastTab() end
end)

--------------------------------------------------------------------------
-- NyxNexus
-- NyxNexus (NyxHub.lua, the global table NyxHub) is the /nyx window
-- shared with NyxStudio. NyxKnacks registers itself as its "knacks"
-- destination, which opens this window on the Home tab, and gives it
-- NyxKnacksDB.nyxHub to keep its position in.
--------------------------------------------------------------------------

-- Returns the NyxHub table when a loaded addon provides it, or nil.
function Window.GetNyxHub()
    if type(NyxHub) == "table" and type(NyxHub.Register) == "function" then return NyxHub end
    return nil
end

-- Registers NyxKnacks with NyxNexus (an opener for the Home tab and a
-- resume function that opens the tab shown last) and passes it its saved
-- table.
-- Runs when the addon has loaded, because saved variables are ready then.
function Window.ConnectNyxHub()
    local hub = Window.GetNyxHub()
    if not hub then return end
    hub:Register("knacks", function() NK:OpenTab("hub") end,
        function() NK:OpenTab(NK:GetDB().lastTab or "hub") end)
    if type(hub.SetBanner) == "function" then
        hub:SetBanner(ArtPath("NyxHub_banner"))
    end
    if type(hub.SetButtonArt) == "function" then
        hub:SetButtonArt("studio", ArtPath("NyxHub_button_studio"))
        hub:SetButtonArt("knacks", ArtPath("NyxHub_button_knacks"))
    end
    if type(hub.SetSavedTable) == "function" then
        local db = NK:GetDB()
        if type(db.nyxHub) ~= "table" then db.nyxHub = {} end
        hub:SetSavedTable(db.nyxHub)
    end
end

--------------------------------------------------------------------------
-- Welcome, what's new and tour (NyxGuide.lua)
--------------------------------------------------------------------------

-- What each helper's tour step says, by tab key.
local TOUR_TEXT = {
    talent = { "Talent Alert", "Warns you when a talent you never want (or always want) is wrong in your build: as you enter a dungeon or raid, at each ready check and after each boss. Add a talent by its spell ID or by middle-clicking it in the talent window." },
    macro = { "Macro Spell Fix", "A macro for a spell you don't know shows that spell's icon, darkened, and its tooltip, like a plain spell button." },
    feast = { "Feast and Cauldron Timer", "A countdown for each feast, cauldron, repair bot or similar object your group puts down, with cauldron charges." },
    crest = { "Crest Quest", "The crests you still need for your gear and how many of each kind of run would earn them, plus a Reward Info table in the Group Finder." },
    demystify = { "Demystify", "Explains Lua errors from any addon in plain language, with a copy box and a short history." },
    keys = { "Key Advisor", "Reads your party's keystones and suggests one by score, gear and crests. Needs Details! to see the keys." },
}

-- Returns NyxKnacks' steps for the NyxNexus tour: the window, the Home
-- ticks, then one step for each helper that is turned on.
function Window.TourSteps()
    local function nav(keys)
        local out = {}
        for _, k in ipairs(keys) do
            local b = Window.navButtons and Window.navButtons[k]
            if b then out[#out + 1] = b end
        end
        return out
    end
    local steps = {
        { title = "NyxKnacks", open = function() NK:OpenTab("hub") end,
          text = "Small helpers in one window, one tab each. Open it any time with /knacks, or /nyx for NyxNexus.",
          target = function()
              local keys = { "hub" }
              for _, m in ipairs(NK.ModuleOrder) do keys[#keys + 1] = m.key end
              return nav(keys)
          end },
        { title = "Turn helpers on or off", open = function() NK:OpenTab("hub") end,
          text = "Untick a helper you don't want. It stops loading after /reload.",
          target = function()
              local out = {}
              for _, row in pairs(Window.hubRows or {}) do out[#out + 1] = row.check end
              return out
          end },
    }
    for _, m in ipairs(NK.ModuleOrder) do
        local words = TOUR_TEXT[m.key]
        if words and Window.loadedOn[m.key] then
            local key = m.key
            steps[#steps + 1] = { title = words[1], text = words[2],
                open = function() NK:OpenTab(key) end,
                target = function() return nav({ key }) end }
        end
    end
    return steps
end

-- NyxKnacks's pages, shown in the welcome window in copy boxes.
-- The addon's CurseForge page and source repository, shown in the footer.
Window.LINKS = {
    { label = "NyxKnacks on CurseForge", url = "https://www.curseforge.com/wow/addons/nyxknacks" },
    { label = "NyxKnacks on GitHub", url = "https://github.com/The-NyxNexus/NyxKnacks" },
}

-- Registers NyxKnacks with NyxGuide: its version, release notes, saved
-- flags, tour steps and pages.
function Window.ConnectNyxGuide()
    local guide = NyxGuide
    if type(guide) ~= "table" or type(guide.RegisterAddon) ~= "function" then return end
    local db = NK:GetDB()
    if type(db.nyxGuide) ~= "table" then db.nyxGuide = {} end
    guide:RegisterAddon({
        key = "knacks", name = "NyxKnacks", version = NK.Version, notes = NK.ReleaseNotes,
        flags = db.nyxGuide, steps = Window.TourSteps, home = function() NK:OpenTab("hub") end,
        links = Window.LINKS,
        hide = function() Window:Hide() end,
    })
end

-- Hides this window and opens NyxNexus.
function Window.OpenNyxHub()
    local hub = Window.GetNyxHub()
    if not hub or type(hub.Open) ~= "function" then return end
    Window:Hide()
    hub:Open()
end

-- Returns true when the module was on when the addon loaded. Before the
-- addon has loaded, the current setting is used.
local function WasLoadedOn(key)
    local on = Window.loadedOn[key]
    if on == nil then return NK:IsEnabled(key) end
    return on
end

--------------------------------------------------------------------------
-- Tabs
--------------------------------------------------------------------------

-- Returns the tab list in display order: Home, then each module.
function Window:TabList()
    local list = { { key = "hub", label = "Home" } }
    for _, m in ipairs(NK.ModuleOrder) do
        list[#list + 1] = { key = m.key, label = m.label }
    end
    return list
end

-- Returns true when key names a tab in the tab list.
function Window:IsValidTab(key)
    if type(key) ~= "string" then return false end
    for _, tab in ipairs(self:TabList()) do
        if tab.key == key then return true end
    end
    return false
end

--------------------------------------------------------------------------
-- Position
-- NyxKnacksDB.window holds point, relPoint, x and y of the window's
-- anchor to UIParent.
--------------------------------------------------------------------------

-- Saves the window's current anchor to NyxKnacksDB.window.
function Window:SavePosition()
    if not self.frame then return end
    local ok, point, _, relPoint, x, y = pcall(self.frame.GetPoint, self.frame, 1)
    if not ok or type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return end
    NK:GetDB().window = { point = point, relPoint = type(relPoint) == "string" and relPoint or point, x = x, y = y }
end

-- Places the window at its saved anchor, or in the center of the screen
-- when no valid position is saved.
function Window:RestorePosition()
    local frame = self.frame
    local w = NK:GetDB().window
    frame:ClearAllPoints()
    if type(w) == "table" and type(w.point) == "string" and type(w.relPoint) == "string"
        and type(w.x) == "number" and type(w.y) == "number" then
        frame:SetPoint(w.point, UIParent, w.relPoint, w.x, w.y)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

--------------------------------------------------------------------------
-- Building the window
--------------------------------------------------------------------------

-- Creates one line of the menu: its name at the left; the chosen one has a
-- gold wash and a gradient bar at its left edge.
local function NavButton(parent, label)
    local b = CreateFrame("Button", nil, parent)
    b:SetSize(NAV_WIDTH, NAV_BUTTON_HEIGHT)
    local wash = b:CreateTexture(nil, "BACKGROUND")
    UI.GradTex(wash, 0.24, 0.03)
    wash:SetAllPoints()
    local bar = b:CreateTexture(nil, "ARTWORK")
    UI.GradTex(bar, 1, 1, "VERTICAL")
    bar:SetPoint("TOPLEFT", b, "TOPLEFT", 0, 0)
    bar:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 0, 0)
    bar:SetWidth(3)
    local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("LEFT", b, "LEFT", 14, 0)
    b:SetFontString(fs)
    b:SetText(label)
    b.wash, b.bar = wash, bar
    local function Draw(self, over)
        if self.selected or over then
            self.wash:Show()
            fs:SetTextColor(1, 1, 1)
        else
            self.wash:Hide()
            fs:SetTextColor(0.78, 0.78, 0.82)
        end
        self.wash:SetAlpha(self.selected and 1 or 0.45)
        if self.selected then self.bar:Show() else self.bar:Hide() end
    end
    function b:SetSelected(on)
        self.selected = on and true or false
        Draw(self, false)
    end
    b:SetScript("OnEnter", function(self) Draw(self, true) end)
    b:SetScript("OnLeave", function(self) Draw(self, false) end)
    b:SetSelected(false)
    return b
end

-- Creates the window: frame, title strip, Close button, menu and page
-- area. Pages are created later, the first time each tab is shown.
function Window:Build()
    local frame = CreateFrame("Frame", "NyxKnacksFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
    frame:SetFrameStrata("DIALOG")
    -- Clicking the window or showing it brings it in front of other windows.
    frame:SetToplevel(true)
    -- The whole window takes the mouse, so a click or the wheel on an empty
    -- part of it never reaches the game world behind it.
    frame:EnableMouse(true)
    pcall(frame.EnableMouseWheel, frame, true)
    frame:HookScript("OnShow", frame.Raise)
    -- Closing the window takes every helper out of edit mode.
    frame:HookScript("OnHide", function() NK:EndEditMode() end)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    UI.StyleWindow(frame)
    frame:Hide()
    self.frame = frame
    self:RestorePosition()

    -- Escape closes the window; opening the talents or the spellbook
    -- doesn't (see UI.CloseOnEscape in Core.lua).
    UI.CloseOnEscape(frame)

    -- The title strip is the drag handle for moving the window. It stops
    -- short of the right edge so that it does not take the Close button's
    -- clicks.
    local titleBar = CreateFrame("Frame", nil, frame)
    titleBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    titleBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -80, -1)
    titleBar:SetHeight(TITLE_HEIGHT - 2)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function() frame:StartMoving() end)
    titleBar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        Window:SavePosition()
    end)
    self.titleBar = titleBar

    local title = UI.At(UI.Label(frame, UI.GradientText("NyxKnacks"), "GameFontNormal"), frame, 12, -9)
    self.title = title
    local tag = UI.Label(frame, "Small helpers in one window", nil, UI.MUTED)
    tag:SetPoint("LEFT", title, "RIGHT", 10, 0)
    self.tag = tag

    local closeBtn = UI.Button(frame, 60, 20, "Close")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -5)
    closeBtn:SetFrameLevel(titleBar:GetFrameLevel() + 1)
    closeBtn:SetScript("OnClick", function() Window:Hide() end)
    self.closeButton = closeBtn

    local line = frame:CreateTexture(nil, "ARTWORK")
    UI.GradTex(line, 0.8, 0.8)
    line:SetHeight(1)
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -TITLE_HEIGHT)
    line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -1, -TITLE_HEIGHT)

    -- The menu: Home, a heading, then one line per module.
    self.navButtons = {}
    local y = -(TITLE_HEIGHT + 10)
    for _, tab in ipairs(self:TabList()) do
        local btn = NavButton(frame, tab.label)
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
        btn:SetScript("OnClick", function() Window:SelectTab(tab.key) end)
        self.navButtons[tab.key] = btn
        y = y - (NAV_BUTTON_HEIGHT + NAV_GAP)
        if tab.key == "hub" then
            self.navHead = UI.At(UI.Label(frame, "HELPERS", nil, UI.MUTED), frame, 20, y - 10)
            y = y - 30
        end
    end

    -- Page area to the right of the menu. Each tab's page and notice are
    -- children of it.
    local area = CreateFrame("Frame", nil, frame)
    area:SetPoint("TOPLEFT", frame, "TOPLEFT", PAGE_X, -(TITLE_HEIGHT + 12))
    area:SetSize(PAGE_WIDTH, PAGE_HEIGHT)
    self.area = area

    -- pages and notices hold each tab's frames by key; built marks the
    -- tabs whose contents have been created.
    self.pages = {}
    self.notices = {}
    self.built = {}
end

-- Returns the page frame for a tab, creating it on first use.
function Window:GetPage(key)
    if not self.pages[key] then
        local page = CreateFrame("Frame", nil, self.area)
        page:SetPoint("TOPLEFT", self.area, "TOPLEFT", 0, 0)
        page:SetSize(PAGE_WIDTH, PAGE_HEIGHT)
        page:Hide()
        self.pages[key] = page
    end
    return self.pages[key]
end

-- Shows a module tab's notice page: the module heading and one message.
-- The notice frame is created on first use and its message is set on
-- every call.
function Window:ShowNotice(key, label, message)
    local notice = self.notices[key]
    if not notice then
        notice = CreateFrame("Frame", nil, self.area)
        notice:SetPoint("TOPLEFT", self.area, "TOPLEFT", 0, 0)
        notice:SetSize(PAGE_WIDTH, PAGE_HEIGHT)
        notice.heading = UI.Heading(notice, label)
        notice.message = UI.At(UI.Label(notice, "", nil, nil, PAGE_WIDTH - 20), notice, 0, -34)
        self.notices[key] = notice
    end
    notice.message:SetText(message)
    notice:Show()
    return notice
end

-- Reports an error from a module's build or onShow function through the
-- game's error handler, so error display addons still see it, and keeps
-- the window working.
local function ReportError(err)
    local handler = type(geterrorhandler) == "function" and geterrorhandler() or nil
    if type(handler) == "function" then
        pcall(handler, err)
    else
        NK.Print(tostring(err))
    end
end

-- Shows the given tab ("hub" when key is not a known tab), highlights its
-- button and saves it as NyxKnacksDB.lastTab. A module tab whose module
-- was off at load shows the turned-off note; a module with no registered
-- tab shows "Not available."; otherwise the module's build function runs
-- once and its onShow function runs every time.
function Window:SelectTab(key)
    if not self.frame then self:Build() end
    if not self:IsValidTab(key) then key = "hub" end
    self.current = key
    NK:GetDB().lastTab = key

    UI.CloseMenu()
    for k, btn in pairs(self.navButtons) do btn:SetSelected(k == key) end
    for _, page in pairs(self.pages) do page:Hide() end
    for _, notice in pairs(self.notices) do notice:Hide() end

    if key == "hub" then
        local page = self:GetPage("hub")
        if not self.built.hub then
            self.built.hub = true
            self:BuildHub(page)
        end
        page:Show()
        self:RefreshHub()
        return
    end

    local label = NK.LabelFor(key)
    if not WasLoadedOn(key) then
        if NK:IsEnabled(key) then
            self:ShowNotice(key, label, label .. " turns on after /reload.")
        else
            self:ShowNotice(key, label, label .. " is turned off. Turn it on from Home, then type /reload.")
        end
        return
    end

    local def = NK.tabs and NK.tabs[key]
    if type(def) ~= "table" or type(def.build) ~= "function" then
        self:ShowNotice(key, label, "Not available.")
        return
    end

    local page = self:GetPage(key)
    if not self.built[key] then
        self.built[key] = true
        local ok, err = pcall(def.build, page)
        if not ok then ReportError(err) end
    end
    page:Show()
    if type(def.onShow) == "function" then
        local ok, err = pcall(def.onShow, page)
        if not ok then ReportError(err) end
    end
end

--------------------------------------------------------------------------
-- Home tab
-- The NyxKnacks banner, a card per module (its name and description; a
-- click opens its tab) with an On checkbox, and a footer with the version,
-- the last-updated time, the tour, NyxNexus and Dev Tools.
--------------------------------------------------------------------------

-- Creates module m's card at x, y: a picture, its name and what it does.
-- A click opens its tab. The On checkbox sits in its top right corner.
local function Card(page, x, y, m)
    local c = UI.At(CreateFrame("Button", nil, page, "BackdropTemplate"), page, x, y)
    c:SetSize(CARD_W, CARD_H)
    UI.Flat(c, UI.PANEL_BG, UI.PANEL_BORDER)
    local icon = c:CreateTexture(nil, "ARTWORK")
    icon:SetSize(44, 34)
    icon:SetPoint("TOPLEFT", c, "TOPLEFT", 14, -16)
    pcall(icon.SetTexture, icon, CARD_ICONS[m.key])
    icon:SetTexCoord(0.08, 0.92, 0.175, 0.825)
    local title = UI.Label(c, m.label, "GameFontHighlight")
    title:SetPoint("TOPLEFT", c, "TOPLEFT", 72, -16)
    local desc = UI.Label(c, m.desc or "", nil, UI.LABEL, CARD_W - 72 - 16)
    desc:SetPoint("TOPLEFT", c, "TOPLEFT", 72, -38)
    c:SetScript("OnEnter", function(self) pcall(self.SetBackdropBorderColor, self, UI.HoverColor()) end)
    c:SetScript("OnLeave", function(self) pcall(self.SetBackdropBorderColor, self, unpack(UI.PANEL_BORDER)) end)
    c:SetScript("OnClick", function() Window:SelectTab(m.key) end)

    local check = UI.Check(c, "On",
        function() return NK:IsEnabled(m.key) end,
        function(state)
            NK:SetEnabled(m.key, state)
            NK.Print(m.label .. " will turn " .. (state and "on" or "off") .. " after /reload.")
        end)
    check:SetPoint("TOPLEFT", c, "TOPRIGHT", -52, -14)
    UI.Tooltip(check, "On", "Turns " .. m.label .. " on or off after /reload. A helper that is off does nothing at all, and its settings are kept.")
    return { button = c, title = title, icon = icon, desc = desc, check = check }
end

-- Creates the Home page's contents.
function Window:BuildHub(page)
    UI.At(UI.Label(page, "What would you like help with?", "GameFontHighlightLarge"), page, 0, -4)
    UI.At(UI.Label(page, "Pick one to see its settings.", nil, UI.LABEL), page, 0, -28)
    local banner = page:CreateTexture(nil, "ARTWORK")
    banner:SetSize(BANNER_WIDTH, BANNER_HEIGHT)
    banner:SetPoint("TOPRIGHT", page, "TOPRIGHT", 0, 2)
    pcall(banner.SetTexture, banner, ArtPath("NyxKnacks_banner"))
    banner:SetTexCoord(0, 1, 0, BANNER_TEX_BOTTOM)
    self.hubBanner = banner

    self.hubRows = {}
    for i, m in ipairs(NK.ModuleOrder) do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        self.hubRows[m.key] = Card(page, col * (CARD_W + CARD_GAP), -60 - row * (CARD_H + CARD_GAP), m)
    end

    -- Footer, along the bottom of the page: where to get help, the
    -- version and the last-updated line, with the buttons at the right.
    self.helpText = UI.At(UI.Label(page, "Questions, ideas or a bug? Leave a comment on the NyxKnacks page on CurseForge.", nil, UI.MUTED), page, 0, -(PAGE_HEIGHT - 48))
    self.versionText = UI.At(UI.Label(page, UI.GradientText("NyxKnacks v" .. tostring(NK.Version))), page, 0, -(PAGE_HEIGHT - 30))
    self.updatedText = UI.At(UI.Label(page, "", nil, UI.MUTED), page, 0, -(PAGE_HEIGHT - 14))

    local dev = UI.Button(page, 100, 22, "Dev Tools")
    dev:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 0)
    dev:SetScript("OnClick", function() NK.OpenBuilds() end)
    UI.Tooltip(dev, "Dev Tools", "Opens NyxBuilds, the window layout builder.")
    self.devToolsButton = dev

    local nyx = UI.Button(page, 100, 22, "NyxNexus")
    nyx:SetPoint("RIGHT", dev, "LEFT", -8, 0)
    nyx:SetScript("OnClick", function() Window.OpenNyxHub() end)
    UI.Tooltip(nyx, "NyxNexus", "Opens NyxNexus (/nyx), which leads to NyxStudio and NyxKnacks.")
    self.nyxHubButton = nyx

    local tour = UI.Button(page, 110, 22, "Take the tour")
    tour:SetPoint("RIGHT", nyx, "LEFT", -8, 0)
    tour:SetScript("OnClick", function() if NyxGuide and NyxGuide.StartTour then NyxGuide:StartTour() end end)
    UI.Tooltip(tour, "Take the tour", "Shows where everything is in NyxKnacks (and NyxStudio, if you have it), step by step. Also /nyx tour.")
    self.tourButton = tour
end

-- Redraws the Home tab checkboxes, the NyxNexus and Dev Tools buttons (Dev
-- Tools only shows with NyxBuilds loaded) and the last-updated line. Runs every time the Home tab is shown.
function Window:RefreshHub()
    if self.hubRows then
        for _, row in pairs(self.hubRows) do row.check:Refresh() end
    end
    if self.devToolsButton then
        local loaded = NK.IsBuildsLoaded()
        self.devToolsButton:SetShown(loaded)
        self.nyxHubButton:ClearAllPoints()
        if loaded then
            self.nyxHubButton:SetPoint("RIGHT", self.devToolsButton, "LEFT", -8, 0)
        else
            self.nyxHubButton:SetPoint("BOTTOMRIGHT", self.devToolsButton:GetParent(), "BOTTOMRIGHT", 0, 0)
        end
    end
    if self.nyxHubButton then
        if Window.GetNyxHub() then
            self.nyxHubButton:Enable()
        else
            self.nyxHubButton:Disable()
        end
    end
    if self.updatedText then
        self.updatedText:SetText(LastUpdatedLine())
    end
end

--------------------------------------------------------------------------
-- Open, close, toggle
-- NK:OpenTab and NK:ToggleWindow (Core.lua) call these.
--------------------------------------------------------------------------

-- Shows the window on the given tab, or on the Home tab when key is nil or
-- not a known tab.
function Window:Open(key)
    if not self.frame then self:Build() end
    self:SelectTab(key or "hub")
    self.frame:Show()
end

-- Hides the window if it exists.
function Window:Hide()
    if self.frame then self.frame:Hide() end
end

-- Hides the window when it is shown; otherwise shows it on the tab shown
-- last, or on the Home tab.
function Window:Toggle()
    if self.frame and self.frame:IsShown() then
        self:Hide()
    else
        self:Open(NK:GetDB().lastTab)
    end
end
