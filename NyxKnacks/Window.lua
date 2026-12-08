-- NyxKnacks/Window.lua
-- Last updated: December 7, 2026 12:20am Pacific
--
-- The NyxKnacks main window: a column of tab buttons on the left (Home
-- first, then one per module) and the selected tab's page on the right.
-- The Home tab turns modules on or off and opens their tabs. The window is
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

local WINDOW_WIDTH = 840
local WINDOW_HEIGHT = 480
local TITLE_HEIGHT = 30
local NAV_WIDTH = 200
local NAV_BUTTON_HEIGHT = 24
local NAV_GAP = 4
local PAGE_WIDTH = 600
local PAGE_HEIGHT = 420
local HUB_BUTTON_WIDTH = 200
-- The Home page banner spans the page. The art is 3336 by 536 and fills the
-- top 165 rows of a 1024 by 256 texture.
local HUB_BANNER_WIDTH = PAGE_WIDTH
local HUB_BANNER_HEIGHT = math.floor(PAGE_WIDTH * 536 / 3336 + 0.5)
local BANNER_TEX_BOTTOM = 165 / 256
local HUB_ROW_GAP = 12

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

-- Creates the window: frame, title strip, Close button, tab column and
-- page area. Pages are created later, the first time each tab is shown.
function Window:Build()
    local frame = CreateFrame("Frame", "NyxKnacksFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT)
    frame:SetFrameStrata("DIALOG")
    -- Clicking the window or showing it brings it in front of other windows.
    frame:SetToplevel(true)
    frame:HookScript("OnShow", frame.Raise)
    -- Closing the window takes every helper out of edit mode.
    frame:HookScript("OnHide", function() NK:EndEditMode() end)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    UI.StyleWindow(frame)
    frame:Hide()
    self.frame = frame
    self:RestorePosition()

    -- Escape closes the window. UISpecialFrames is the game's own list of
    -- windows Escape closes; the name is added to it, never replacing it.
    if type(UISpecialFrames) == "table" then
        local listed = false
        for _, name in ipairs(UISpecialFrames) do
            if name == "NyxKnacksFrame" then listed = true end
        end
        if not listed then table.insert(UISpecialFrames, "NyxKnacksFrame") end
    end

    -- The title strip is the drag handle for moving the window. It stops
    -- short of the right edge so that it does not take the Close button's
    -- clicks.
    local titleBar = CreateFrame("Frame", nil, frame)
    titleBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    titleBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -80, -1)
    titleBar:SetHeight(TITLE_HEIGHT)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function() frame:StartMoving() end)
    titleBar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        Window:SavePosition()
    end)
    self.titleBar = titleBar

    local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -9)
    title:SetText(UI.GradientText("NyxKnacks"))
    self.title = title

    local closeBtn = UI.Button(frame, 60, 20, "Close")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -5)
    closeBtn:SetFrameLevel(titleBar:GetFrameLevel() + 1)
    closeBtn:SetScript("OnClick", function() Window:Hide() end)
    self.closeButton = closeBtn

    -- Tab column: one flat button per tab, top to bottom.
    self.navButtons = {}
    local y = -(TITLE_HEIGHT + 10)
    for _, tab in ipairs(self:TabList()) do
        local btn = UI.Button(frame, NAV_WIDTH, NAV_BUTTON_HEIGHT, tab.label)
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
        btn:SetScript("OnClick", function() Window:SelectTab(tab.key) end)
        self.navButtons[tab.key] = btn
        y = y - (NAV_BUTTON_HEIGHT + NAV_GAP)
    end

    -- Page area to the right of the tab column. Each tab's page and
    -- notice are children of it.
    local area = CreateFrame("Frame", nil, frame)
    area:SetPoint("TOPLEFT", frame, "TOPLEFT", NAV_WIDTH + 24, -(TITLE_HEIGHT + 12))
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
        notice.message = UI.Text(notice, notice.heading, "", PAGE_WIDTH - 20, -10)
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

    for k, btn in pairs(self.navButtons) do
        pcall(btn.SetBackdropColor, btn, unpack(k == key and UI.SELECTED_BG or UI.BUTTON_BG))
    end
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
            self:ShowNotice(key, label, label .. " is turned off. Turn it on from the Home tab, then type /reload.")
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
-- The NyxKnacks banner, one row per module (a button that
-- opens the module's tab, its description and an On checkbox) and a
-- footer with the version, the last-updated time, NyxNexus and Dev Tools.
--------------------------------------------------------------------------

-- Creates the Home page's contents.
function Window:BuildHub(page)
    -- The NyxKnacks banner art across the top of the page.
    local banner = page:CreateTexture(nil, "ARTWORK")
    banner:SetSize(HUB_BANNER_WIDTH, HUB_BANNER_HEIGHT)
    banner:SetPoint("TOPLEFT", page, "TOPLEFT", 0, 0)
    pcall(banner.SetTexture, banner, ArtPath("NyxKnacks_banner"))
    banner:SetTexCoord(0, 1, 0, BANNER_TEX_BOTTOM)
    self.hubBanner = banner

    self.hubRows = {}
    local y = -(HUB_BANNER_HEIGHT + 14)
    for _, m in ipairs(NK.ModuleOrder) do
        local btn = UI.Button(page, HUB_BUTTON_WIDTH, 22, UI.GradientText(m.label))
        btn:SetPoint("TOPLEFT", page, "TOPLEFT", 0, y)
        btn:SetScript("OnClick", function() Window:SelectTab(m.key) end)

        local desc = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        desc:SetPoint("TOPLEFT", btn, "TOPRIGHT", 10, -2)
        desc:SetWidth(PAGE_WIDTH - HUB_BUTTON_WIDTH - 80)
        desc:SetJustifyH("LEFT")
        desc:SetText(m.desc or "")

        local check = UI.Check(page, "On",
            function() return NK:IsEnabled(m.key) end,
            function(state)
                NK:SetEnabled(m.key, state)
                NK.Print(m.label .. " will turn " .. (state and "on" or "off") .. " after /reload.")
            end)
        check:SetPoint("TOPLEFT", page, "TOPLEFT", PAGE_WIDTH - 50, y - 3)

        self.hubRows[m.key] = { button = btn, desc = desc, check = check }
        -- Each row is as tall as its button or its wrapped description,
        -- whichever is taller, so rows never crowd or drift apart.
        local descHeight = desc.GetStringHeight and desc:GetStringHeight()
        if type(descHeight) ~= "number" then descHeight = 0 end
        y = y - (math.max(22, descHeight + 2) + HUB_ROW_GAP)
    end

    -- Footer, along the bottom of the page: where to get help, the
    -- version and the last-updated line.
    local help = page:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    help:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 36)
    help:SetText("Questions, ideas or a bug? Leave a comment on the NyxKnacks page on CurseForge.")
    self.helpText = help
    local version = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    version:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 18)
    version:SetText(UI.GradientText("NyxKnacks v" .. tostring(NK.Version)))
    self.versionText = version

    local updated = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    updated:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 2)
    self.updatedText = updated

    local dev = UI.Button(page, 100, 20, "Dev Tools")
    dev:SetPoint("BOTTOMRIGHT", page, "BOTTOMRIGHT", 0, 2)
    dev:SetScript("OnClick", function() NK.OpenBuilds() end)
    dev:SetScript("OnEnter", function(self)
        self:HoverOn()
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Dev Tools")
        if NK.IsBuildsLoaded() then
            GameTooltip:AddLine("Opens NyxBuilds, the window layout builder.", 1, 1, 1, true)
        else
            GameTooltip:AddLine("NyxBuilds isn't loaded on this character, so there is nothing to open.", 1, 0.4, 0.4, true)
        end
        GameTooltip:Show()
    end)
    dev:SetScript("OnLeave", function(self)
        self:HoverOff()
        if GameTooltip then GameTooltip:Hide() end
    end)
    self.devToolsButton = dev

    local nyx = UI.Button(page, 100, 20, "NyxNexus")
    nyx:SetPoint("BOTTOMRIGHT", dev, "BOTTOMLEFT", -8, 0)
    local tour = UI.Button(page, 110, 20, "Take the tour")
    tour:SetPoint("BOTTOMRIGHT", nyx, "BOTTOMLEFT", -8, 0)
    tour:SetScript("OnClick", function() if NyxGuide and NyxGuide.StartTour then NyxGuide:StartTour() end end)
    tour:SetScript("OnEnter", function(self)
        self:HoverOn()
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Take the tour")
        GameTooltip:AddLine("Shows where everything is in NyxKnacks (and NyxStudio, if you have it), step by step. Also /nyx tour.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    tour:SetScript("OnLeave", function(self)
        self:HoverOff()
        if GameTooltip then GameTooltip:Hide() end
    end)
    self.tourButton = tour
    nyx:SetScript("OnClick", function() Window.OpenNyxHub() end)
    nyx:SetScript("OnEnter", function(self)
        self:HoverOn()
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("NyxNexus")
        GameTooltip:AddLine("Opens NyxNexus (/nyx), which leads to NyxStudio and NyxKnacks.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    nyx:SetScript("OnLeave", function(self)
        self:HoverOff()
        if GameTooltip then GameTooltip:Hide() end
    end)
    self.nyxHubButton = nyx
end

-- Redraws the Home tab checkboxes, the NyxNexus and Dev Tools buttons and the
-- last-updated line. Runs every time the Home tab is shown.
function Window:RefreshHub()
    if self.hubRows then
        for _, row in pairs(self.hubRows) do row.check:Refresh() end
    end
    if self.devToolsButton then
        if NK.IsBuildsLoaded() then
            self.devToolsButton:Enable()
        else
            self.devToolsButton:Disable()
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
