-- NyxKnacks/NyxHub.lua
-- Last updated: December 20, 2026 2:11am Pacific
--
-- NyxNexus: a small window opened with /nyx (or /nexus) that leads to the
-- two Nyx addons, Studio (looks) and Knacks (helpers). In code it is the
-- global table NyxHub and the frame NyxHubFrame. The same file can ship in
-- more than one addon; the copy with the highest NYXHUB_VERSION wins and
-- an older or equal copy does nothing. It uses no addon's private table,
-- so it works in whichever addon loads it.

local NYXHUB_VERSION = 17

local existing = NyxHub
if type(existing) == "table" and type(existing.version) == "number" and existing.version >= NYXHUB_VERSION then
    return
end

-- NyxNexus keeps the registry, the saved table and the slash flag of an
-- older copy, so hosts that registered with it stay registered.
local Hub = type(existing) == "table" and existing or {}
NyxHub = Hub
Hub.version = NYXHUB_VERSION
Hub.registry = type(Hub.registry) == "table" and Hub.registry or {}
-- More /nyx words, added by other shared files (NyxGuide.lua):
-- commands[word] = { help = "...", run = function(rest) end }.
Hub.commands = type(Hub.commands) == "table" and Hub.commands or {}

--------------------------------------------------------------------------
-- Look
-- The same flat dark style and button colors as NyxKnacks, copied here so
-- that NyxNexus does not depend on NyxKnacks being loaded.
--------------------------------------------------------------------------

local FLAT = "Interface\\Buttons\\WHITE8x8"
local WINDOW_BG = { 0.06, 0.06, 0.06, 1 }
local BUTTON_BG = { 0.02, 0.02, 0.02, 1 }
local BUTTON_BORDER = { 0.2, 0.2, 0.2, 1 }
local HOVER_FALLBACK = { 0.09, 0.52, 0.82, 1 }
local BORDER = { 0, 0, 0, 1 }
local DISABLED_ALPHA = 0.4

-- The aurora colors: teal, blue, purple, lavender. Studio's label runs in
-- this direction and Knacks' label in the reverse.
local TEAL = { r = 0x33, g = 0xff, b = 0xcc }
local BLUE = { r = 0x33, g = 0x99, b = 0xff }
local PURPLE = { r = 0x99, g = 0x66, b = 0xff }
local LAVENDER = { r = 0xcc, g = 0x99, b = 0xff }
Hub.STUDIO_STOPS = { TEAL, BLUE, PURPLE, LAVENDER }
Hub.KNACKS_STOPS = { LAVENDER, PURPLE, BLUE, TEAL }

-- Returns text with each character colored along stops.
function Hub.Gradient(text, stops)
    if type(text) ~= "string" or text == "" then return text end
    local n = #text
    if n == 1 then
        local c = stops[1]
        return ("|cff%02x%02x%02x%s|r"):format(c.r, c.g, c.b, text)
    end
    local segCount = #stops - 1
    local out = {}
    for i = 1, n do
        local t = (i - 1) / (n - 1) * segCount
        local seg = math.min(math.floor(t) + 1, segCount)
        local f = t - (seg - 1)
        local a, b = stops[seg], stops[seg + 1]
        out[i] = ("|cff%02x%02x%02x%s|r"):format(
            math.floor(a.r + (b.r - a.r) * f + 0.5),
            math.floor(a.g + (b.g - a.g) * f + 0.5),
            math.floor(a.b + (b.b - a.b) * f + 0.5),
            text:sub(i, i))
    end
    return table.concat(out)
end

-- Returns true when the named addon is loaded.
local function IsLoaded(name)
    if type(C_AddOns) ~= "table" or type(C_AddOns.IsAddOnLoaded) ~= "function" then return false end
    local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, name)
    return ok and loaded and true or false
end

-- Returns ElvUI's engine table when ElvUI is loaded, or nil.
local function GetElvUI()
    if not IsLoaded("ElvUI") or type(ElvUI) ~= "table" then return nil end
    return ElvUI[1]
end

-- Returns the hovered button border color: ElvUI's value color when
-- ElvUI is loaded, otherwise a blue.
local function HoverColor()
    local E = GetElvUI()
    local c = E and E.media and E.media.rgbvaluecolor
    if type(c) == "table" and type(c.r) == "number" then return c.r, c.g, c.b, 1 end
    return unpack(HOVER_FALLBACK)
end

-- Gives a frame a flat background and a one-pixel border.
local function Flat(frame, bg, border)
    pcall(frame.SetBackdrop, frame, { bgFile = FLAT, edgeFile = FLAT, edgeSize = 1 })
    pcall(frame.SetBackdropColor, frame, unpack(bg))
    pcall(frame.SetBackdropBorderColor, frame, unpack(border))
end

-- Creates a flat button with centered text whose border lights up on
-- hover and which is drawn faded while disabled.
local function Button(parent, width, height, text, fontObject)
    local btn = CreateFrame("Button", nil, parent, "BackdropTemplate")
    btn:SetSize(width, height)
    Flat(btn, BUTTON_BG, BUTTON_BORDER)
    local label = btn:CreateFontString(nil, "OVERLAY", fontObject or "GameFontNormalSmall")
    label:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn:SetFontString(label)
    btn:SetText(text)
    function btn:HoverOn()
        if self:IsEnabled() then pcall(self.SetBackdropBorderColor, self, HoverColor()) end
    end
    function btn:HoverOff()
        pcall(self.SetBackdropBorderColor, self, unpack(BUTTON_BORDER))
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

--------------------------------------------------------------------------
-- Registry
-- Each host addon registers the function that opens its own window:
-- NyxHub:Register("knacks", fn) and NyxHub:Register("studio", fn).
--------------------------------------------------------------------------

-- Stores the opener for key ("knacks" or "studio") and redraws the
-- window's buttons when it is open.
function Hub:Register(key, openFunction, resumeFunction)
    if type(key) ~= "string" or type(openFunction) ~= "function" then return end
    self.registry[key] = openFunction
    self.resume = type(self.resume) == "table" and self.resume or {}
    if type(resumeFunction) == "function" then self.resume[key] = resumeFunction end
    self:WatchHostWindows()
    if self.frame and self.frame:IsShown() then self:Refresh() end
end

-- Returns the function that opens Studio and a short description of what
-- it opens, or nil when nothing can. A registered opener comes first, then
-- NyxStudio_OpenHub.
function Hub:StudioOpener()
    if type(self.registry.studio) == "function" then
        return self.registry.studio, "Opens NyxStudio."
    end
    if type(NyxStudio_OpenHub) == "function" then
        return NyxStudio_OpenHub, "Opens NyxStudio."
    end
    return nil
end

-- Returns the function that opens NyxKnacks, or nil.
function Hub:KnacksOpener()
    if type(self.registry.knacks) == "function" then return self.registry.knacks end
    return nil
end

--------------------------------------------------------------------------
-- Saved position
-- The host passes a table to keep the window position in (NyxKnacks uses
-- NyxKnacksDB.nyxHub). Without one, the window opens in the center after
-- every /reload or login.
--------------------------------------------------------------------------

-- Sets the table that holds the window position, and moves an existing
-- window to the position saved in it.
function Hub:SetSavedTable(tbl)
    if type(tbl) ~= "table" then return end
    self.saved = tbl
    if self.place and self.place ~= tbl.lastPlace then
        tbl.lastPlace = self.place
    end
    if self.frame then self:RestorePosition() end
end

-- Saves the window's anchor into the saved table, when there is one.
function Hub:SavePosition()
    if not self.frame or type(self.saved) ~= "table" then return end
    local ok, point, _, relPoint, x, y = pcall(self.frame.GetPoint, self.frame, 1)
    if not ok or type(point) ~= "string" or type(x) ~= "number" or type(y) ~= "number" then return end
    self.saved.point = point
    self.saved.relPoint = type(relPoint) == "string" and relPoint or point
    self.saved.x, self.saved.y = x, y
end

-- Places the window at its saved anchor, or in the center of the screen.
function Hub:RestorePosition()
    local frame, s = self.frame, self.saved
    frame:ClearAllPoints()
    if type(s) == "table" and type(s.point) == "string" and type(s.relPoint) == "string"
        and type(s.x) == "number" and type(s.y) == "number" then
        frame:SetPoint(s.point, UIParent, s.relPoint, s.x, s.y)
    else
        frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
end

--------------------------------------------------------------------------
-- Window
-- Title strip with "NyxNexus" and a Close button, then two large buttons side
-- by side, each with a short description under it. Built the first time
-- it is opened, so the newest copy of this file builds it.
--------------------------------------------------------------------------

local WINDOW_WIDTH = 560
local WINDOW_HEIGHT = 148
local TITLE_HEIGHT = 30
local PAD = 14
local GAP = 12
local BIG_HEIGHT = 46
local COLUMN_WIDTH = (WINDOW_WIDTH - 2 * PAD - GAP) / 2
-- The banner art spans the window between the side margins. The art is
-- 2340 by 414 and fills the top 181 rows of a 1024 by 256 texture, so the
-- banner shows only that part of the texture.
local BANNER_WIDTH = WINDOW_WIDTH - 2 * PAD
local BANNER_HEIGHT = math.floor(BANNER_WIDTH * 414 / 2340 + 0.5)
local BANNER_TEX_BOTTOM = 181 / 256
-- Button art fills the top 91 rows of a 512 by 128 texture.
local BUTTON_ART_BOTTOM = 91 / 128
-- How bright button art is when not hovered (1 is full brightness).
local BUTTON_ART_DIM = 0.82
local BANNER_GAP = 8

-- Distance from the top of the window to the two large buttons. It grows
-- by the banner's height when the host has supplied banner art.
local contentTop = TITLE_HEIGHT + 14

Hub.STUDIO_DESC = "Style: themes, cast bar, resource bars, pip studio, cooldowns, texture and model viewers"
Hub.KNACKS_DESC = "Helpers: talent alert, macro spell fix, feast and cauldron timer, crest quest, demystify, key advisor"

-- Shows a tooltip on btn with a title and one wrapped line in color.
local function ShowTip(btn, title, line, r, g, b)
    if not GameTooltip then return end
    GameTooltip:SetOwner(btn, "ANCHOR_BOTTOM")
    GameTooltip:SetText(title)
    if line then GameTooltip:AddLine(line, r or 1, g or 1, b or 1, true) end
    GameTooltip:Show()
end

-- Hides the tooltip.
local function HideTip()
    if GameTooltip then GameTooltip:Hide() end
end

-- Creates one large button with its description under it, in the column
-- starting x pixels from the window's left edge.
local function BigButton(frame, x, label, stops, descText)
    local btn = Button(frame, COLUMN_WIDTH, BIG_HEIGHT, Hub.Gradient(label, stops), "GameFontNormalHuge")
    btn:SetPoint("TOPLEFT", frame, "TOPLEFT", x, -contentTop)
    local desc = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", btn, "BOTTOMLEFT", 0, -8)
    desc:SetWidth(COLUMN_WIDTH)
    desc:SetJustifyH("CENTER")
    desc:SetText(descText)
    btn.desc = desc
    return btn
end

-- Sets the banner art shown across the top of the window (a 1024 by 256
-- texture path inside the host addon, art in the top 236 rows). Call
-- before the window is first opened.
function Hub:SetBanner(texturePath)
    if type(texturePath) == "string" and texturePath ~= "" then
        self.bannerPath = texturePath
    end
end

-- Sets the art drawn on a large button in place of its label: key is
-- "studio" or "knacks", texturePath a 512 by 128 texture path inside the
-- host addon (art in the top 91 rows). Call before the window is first
-- opened.
function Hub:SetButtonArt(key, texturePath)
    if (key == "studio" or key == "knacks") and type(texturePath) == "string" and texturePath ~= "" then
        self.buttonArt = self.buttonArt or {}
        self.buttonArt[key] = texturePath
    end
end

-- Puts the art at path on btn in place of its label. The art brightens
-- while hovered and is drawn without color while the button is disabled.
local function SkinButton(btn, path)
    local art = btn:CreateTexture(nil, "ARTWORK")
    art:SetPoint("TOPLEFT", btn, "TOPLEFT", 1, -1)
    art:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -1, 1)
    pcall(art.SetTexture, art, path)
    art:SetTexCoord(0, 1, 0, BUTTON_ART_BOTTOM)
    art:SetVertexColor(BUTTON_ART_DIM, BUTTON_ART_DIM, BUTTON_ART_DIM)
    btn.art = art
    local label = btn:GetFontString()
    if label then label:Hide() end
    btn:HookScript("OnEnter", function(self)
        if self:IsEnabled() then self.art:SetVertexColor(1, 1, 1) end
    end)
    btn:HookScript("OnLeave", function(self)
        self.art:SetVertexColor(BUTTON_ART_DIM, BUTTON_ART_DIM, BUTTON_ART_DIM)
    end)
    btn:HookScript("OnEnable", function(self) self.art:SetDesaturated(false) end)
    btn:HookScript("OnDisable", function(self)
        self.art:SetDesaturated(true)
        self.art:SetVertexColor(BUTTON_ART_DIM, BUTTON_ART_DIM, BUTTON_ART_DIM)
    end)
end

-- Returns true while the player is in combat.
local function InCombat()
    return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false
end

-- Adds the Escape catcher to frame: an invisible child in the lowest
-- strata (so the game's own dialogs get Escape first) that takes the
-- keyboard while frame is shown. Out of combat it keeps Escape and hides
-- frame, and passes every other key on to the game. In combat the game
-- does not let addon code keep keys (SetPropagateKeyboardInput is
-- restricted), so every key passes on and the window stays open. Made
-- outside combat; when frame is built in combat, the catcher is added
-- once combat ends.
function Hub:AddEscapeCatcher(frame)
    if InCombat() then
        local waiter = CreateFrame("Frame")
        waiter:RegisterEvent("PLAYER_REGEN_ENABLED")
        waiter:SetScript("OnEvent", function(w)
            w:UnregisterAllEvents()
            Hub:AddEscapeCatcher(frame)
        end)
        return
    end
    local catcher = CreateFrame("Frame", nil, frame)
    catcher:SetFrameStrata("BACKGROUND")
    catcher:SetSize(1, 1)
    catcher:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, 0)
    local function PassKeys(on)
        if not InCombat() then pcall(catcher.SetPropagateKeyboardInput, catcher, on and true or false) end
    end
    PassKeys(true)
    pcall(catcher.EnableKeyboard, catcher, true)
    catcher:SetScript("OnKeyDown", function(_, key)
        if InCombat() then return end
        if key == "ESCAPE" and frame:IsShown() then
            PassKeys(false)
            frame:Hide()
            -- Keys pass on again from the next frame, so the catcher never
            -- keeps keys when combat starts.
            if C_Timer and C_Timer.After then C_Timer.After(0, function() PassKeys(true) end) end
        else
            PassKeys(true)
        end
    end)
    -- Combat is about to start: keys pass on, whatever happened last.
    catcher:RegisterEvent("PLAYER_REGEN_DISABLED")
    catcher:SetScript("OnEvent", function() PassKeys(true) end)
    self.escapeCatcher = catcher
end

--------------------------------------------------------------------------
-- Banner animation
-- The banner stays the same picture; soft light is drawn over it with the
-- ADD blend: a glow around the night elf that slowly breathes, star dust
-- in three groups that swell and fade one after another, small stars that
-- twinkle, and two faint shooting stars. Each piece is its own texture,
-- named after the banner art with a suffix (NyxHub_banner_glow and so on)
-- in the same Art folder. Positions are in the banner art's own pixels
-- (2340 by 414) and are scaled to the banner's size on screen.
--------------------------------------------------------------------------

local BANNER_ART_W = 2340
-- One loop of the twinkles, glow and shooting stars, in seconds.
local FX_LOOP = 5.76
-- One loop of the star dust: each of the three groups pulses once in it.
local DUST_LOOP = 11.52
local DUST_FADE = 2.6

-- Twinkling stars: x, y, size, and where in the loop it lights (0 to 1).
local BANNER_TWINKLES = {
    { 2252.8, 363.9, 10.3, 0.43 },
    { 2201.7, 262.1, 13.6, 0.582 },
    { 1147.1, 285.0, 10.7, 0.088 },
    { 1951.8, 365.8, 12.7, 0.631 },
    { 999.2, 123.6, 10.5, 0.898 },
    { 1026.4, 276.3, 14.0, 0.933 },
    { 1025.8, 388.4, 8.2, 0.84 },
    { 1358.7, 330.3, 8.2, 0.251 },
    { 1462.6, 396.2, 10.3, 0.437 },
    { 1230.4, 400.6, 8.2, 0.635 },
    { 2269.4, 145.7, 7.5, 0.629 },
    { 2114.9, 331.9, 7.5, 0.214 },
    { 1113.2, 154.8, 7.8, 0.073 },
    { 1077.1, 34.7, 9.0, 0.495 },
    { 1115, 28, 10, 0.1 },
    { 2290, 36, 9, 0.55 },
    { 1125, 150, 8, 0.8 },
    { 2275, 150, 9, 0.3 },
    { 1190, 238, 8, 0.65 },
    { 2210, 240, 8, 0.05 },
    { 1330, 345, 9, 0.4 },
    { 1990, 350, 10, 0.9 },
    { 1460, 372, 7, 0.2 },
    { 2140, 320, 8, 0.72 },
    { 1650, 12, 7, 0.47 },
    { 1880, 236, 6, 0.15 },
}

-- Shooting stars: sprite suffix, start and end of the path (art pixels),
-- when it starts in the loop and how long it takes to cross (seconds).
local BANNER_SHOOTERS = {
    { suffix = "_shoot1", x0 = 1150, y0 = 15, x1 = 1000, y1 = 95, start = 0.36, dur = 1.44 },
    { suffix = "_shoot2", x0 = 2330, y0 = 10, x1 = 2190, y1 = 70, start = 3.24, dur = 1.44 },
}

-- Adds an Alpha animation from a to b over dur seconds to group, playing
-- in the given order step.
local function AddFade(group, order, a, b, dur, smoothing, delay)
    local anim = group:CreateAnimation("Alpha")
    anim:SetOrder(order)
    anim:SetFromAlpha(a)
    anim:SetToAlpha(b)
    anim:SetDuration(math.max(dur, 0.01))
    if smoothing then anim:SetSmoothing(smoothing) end
    if delay then anim:SetStartDelay(delay) end
    return anim
end

-- Creates an ADD-blended texture on frame from path, hidden (alpha 0)
-- until its animation shows it.
local function FxTexture(frame, path, sublevel)
    local tex = frame:CreateTexture(nil, "ARTWORK", nil, sublevel)
    if not pcall(tex.SetTexture, tex, path) then return nil end
    tex:SetBlendMode("ADD")
    tex:SetAlpha(0)
    return tex
end

-- Builds the banner animation over banner (a texture on frame). The
-- textures sit next to the banner art, so a host without them shows the
-- still banner as before.
function Hub:BuildBannerFX(frame, banner)
    local base = self.bannerPath
    -- WoW Forever builds use their own banner art and have no animation.
    if type(base) ~= "string" or base:find("_Forever", 1, true) then return end
    local scale = BANNER_WIDTH / BANNER_ART_W
    local groups = {}

    -- Places tex with its center at art pixel x, y, size pixels square.
    local function Place(tex, x, y, w, h)
        tex:SetSize(w, h or w)
        tex:SetPoint("CENTER", banner, "TOPLEFT", x * scale, -y * scale)
    end

    -- Glow around the elf: always on, breathing between 75% and 100%.
    local glow = FxTexture(frame, base .. "_glow", 1)
    if glow then
        glow:SetAllPoints(banner)
        glow:SetTexCoord(0, 1, 0, BANNER_TEX_BOTTOM)
        glow:SetAlpha(0.75)
        local g = glow:CreateAnimationGroup()
        g:SetLooping("REPEAT")
        AddFade(g, 1, 0.75, 1, FX_LOOP / 2, "IN_OUT")
        AddFade(g, 2, 1, 0.75, FX_LOOP / 2, "IN_OUT")
        groups[#groups + 1] = g
    end

    -- Star dust: three layers, each swelling and fading in its own third
    -- of the loop.
    for i = 1, 3 do
        local dust = FxTexture(frame, base .. "_dust" .. i, 2)
        if dust then
            dust:SetAllPoints(banner)
            dust:SetTexCoord(0, 1, 0, BANNER_TEX_BOTTOM)
            local g = dust:CreateAnimationGroup()
            g:SetLooping("REPEAT")
            local wait = (i - 1) * DUST_LOOP / 3
            AddFade(g, 1, 0, 0, wait)
            AddFade(g, 2, 0, 0.9, DUST_FADE, "IN_OUT")
            AddFade(g, 3, 0.9, 0, DUST_FADE, "IN_OUT")
            AddFade(g, 4, 0, 0, DUST_LOOP - wait - 2 * DUST_FADE)
            groups[#groups + 1] = g
        end
    end

    -- Twinkles: each fades in and out once a loop, at its own moment.
    local twinkleFade = 1.4
    for _, t in ipairs(BANNER_TWINKLES) do
        local star = FxTexture(frame, base .. "_star", 3)
        if star then
            Place(star, t[1], t[2], math.max(5, t[3] * 1.7 * scale))
            local g = star:CreateAnimationGroup()
            g:SetLooping("REPEAT")
            local wait = t[4] * (FX_LOOP - 2 * twinkleFade)
            AddFade(g, 1, 0, 0, wait)
            AddFade(g, 2, 0, 0.7, twinkleFade, "IN_OUT")
            AddFade(g, 3, 0.7, 0, twinkleFade, "IN_OUT")
            AddFade(g, 4, 0, 0, FX_LOOP - wait - 2 * twinkleFade)
            groups[#groups + 1] = g
        end
    end

    -- Shooting stars: the sprite is drawn along its own path, head forward;
    -- it slides from the start of its path to the end while fading in and
    -- out.
    for _, s in ipairs(BANNER_SHOOTERS) do
        local shoot = FxTexture(frame, base .. s.suffix, 4)
        if shoot then
            -- The sprite is 128 pixels wide in its file and covers about
            -- 109 art pixels; its head sits 40 file pixels ahead of center.
            local size = 109 * scale
            local dx, dy = s.x1 - s.x0, s.y1 - s.y0
            local len = math.sqrt(dx * dx + dy * dy)
            local back = 40 / 128 * 109
            Place(shoot, s.x0 - dx / len * back, s.y0 - dy / len * back, size)
            local g = shoot:CreateAnimationGroup()
            g:SetLooping("REPEAT")
            AddFade(g, 1, 0, 0, s.start)
            local move = g:CreateAnimation("Translation")
            move:SetOrder(2)
            move:SetOffset(dx * scale, -dy * scale)
            move:SetDuration(s.dur)
            AddFade(g, 2, 0, 0.65, 0.25)
            AddFade(g, 2, 0.65, 0, 0.4, nil, s.dur - 0.4)
            AddFade(g, 3, 0, 0, FX_LOOP - s.start - s.dur)
            groups[#groups + 1] = g
        end
    end

    self.bannerFX = groups
    -- Plays everything whenever the window shows.
    local function PlayAll()
        for _, g in ipairs(groups) do
            if not g:IsPlaying() then g:Play() end
        end
    end
    frame:HookScript("OnShow", PlayAll)
    PlayAll()
end

-- Creates the window and its contents.
function Hub:Build()
    local bannerSpace = self.bannerPath and (BANNER_HEIGHT + BANNER_GAP) or 0
    contentTop = TITLE_HEIGHT + 14 + bannerSpace
    local frame = CreateFrame("Frame", "NyxHubFrame", UIParent, "BackdropTemplate")
    frame:SetSize(WINDOW_WIDTH, WINDOW_HEIGHT + bannerSpace)
    frame:SetFrameStrata("DIALOG")
    -- Clicking the window or showing it brings it in front of other windows.
    frame:SetToplevel(true)
    frame:HookScript("OnShow", frame.Raise)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    local E = GetElvUI()
    if not (E and frame.SetTemplate and pcall(frame.SetTemplate, frame, "Default")) then
        Flat(frame, WINDOW_BG, BORDER)
    end
    frame:Hide()
    self.frame = frame
    self:RestorePosition()

    -- Escape closes the window. It is not put in the game's
    -- UISpecialFrames list, because the game hides every window in that
    -- list whenever a center panel opens (the spellbook, the talents), and
    -- nothing is added to the game's own Escape handling, because addon
    -- code that changes the game's lists can taint the game's Escape code.
    -- A small invisible child frame takes the keyboard while the window is
    -- shown (see Hub:AddEscapeCatcher).
    self:AddEscapeCatcher(frame)

    -- The title strip is the drag handle. It stops short of the Take the
    -- tour and Close buttons so that it does not take their clicks.
    local titleBar = CreateFrame("Frame", nil, frame)
    titleBar:SetPoint("TOPLEFT", frame, "TOPLEFT", 1, -1)
    titleBar:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -186, -1)
    titleBar:SetHeight(TITLE_HEIGHT)
    titleBar:EnableMouse(true)
    titleBar:RegisterForDrag("LeftButton")
    titleBar:SetScript("OnDragStart", function() frame:StartMoving() end)
    titleBar:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        NyxHub:SavePosition()
    end)
    self.titleBar = titleBar

    local heading = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    heading:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -8)
    heading:SetText(Hub.Gradient("NyxNexus", Hub.STUDIO_STOPS))
    self.heading = heading

    -- Banner art under the title strip, when the host supplied it.
    if self.bannerPath then
        local banner = frame:CreateTexture(nil, "ARTWORK")
        banner:SetSize(BANNER_WIDTH, BANNER_HEIGHT)
        banner:SetPoint("TOP", frame, "TOP", 0, -(TITLE_HEIGHT + 6))
        pcall(banner.SetTexture, banner, self.bannerPath)
        banner:SetTexCoord(0, 1, 0, BANNER_TEX_BOTTOM)
        self.banner = banner
        -- The animation is extra: if anything in it fails, the still
        -- banner stays.
        pcall(self.BuildBannerFX, self, frame, banner)
    end

    local closeBtn = Button(frame, 60, 20, "Close")
    closeBtn:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -5)
    closeBtn:SetFrameLevel(titleBar:GetFrameLevel() + 1)
    closeBtn:SetScript("OnClick", function() NyxHub:Close() end)
    self.closeButton = closeBtn

    -- Take the tour (NyxGuide.lua), left of Close, while NyxGuide is loaded.
    local tourBtn = Button(frame, 100, 20, "Take the tour")
    tourBtn:SetPoint("RIGHT", closeBtn, "LEFT", -6, 0)
    tourBtn:SetFrameLevel(titleBar:GetFrameLevel() + 1)
    tourBtn:SetScript("OnClick", function()
        if NyxGuide and type(NyxGuide.StartTour) == "function" then
            NyxHub:Close()
            NyxGuide:StartTour()
        end
    end)
    tourBtn:HookScript("OnEnter", function(btn)
        ShowTip(btn, "Take the tour", "Shows where everything is in the Nyx addons, step by step. Also /nyx tour.")
    end)
    tourBtn:HookScript("OnLeave", function() HideTip() end)
    tourBtn:SetShown(type(NyxGuide) == "table" and type(NyxGuide.StartTour) == "function")
    self.tourButton = tourBtn

    local studio = BigButton(frame, PAD, "Studio", Hub.STUDIO_STOPS, Hub.STUDIO_DESC)
    studio:SetScript("OnClick", function() NyxHub:OpenStudio() end)
    studio:SetScript("OnEnter", function(btn)
        btn:HoverOn()
        local opener, note = NyxHub:StudioOpener()
        if opener then
            ShowTip(btn, "Studio", note)
        else
            ShowTip(btn, "Studio", "NyxStudio isn't installed yet.", 1, 0.4, 0.4)
        end
    end)
    studio:SetScript("OnLeave", function(btn) btn:HoverOff(); HideTip() end)
    if self.buttonArt and self.buttonArt.studio then SkinButton(studio, self.buttonArt.studio) end
    self.studioButton = studio

    local knacks = BigButton(frame, PAD + COLUMN_WIDTH + GAP, "Knacks", Hub.KNACKS_STOPS, Hub.KNACKS_DESC)
    knacks:SetScript("OnClick", function() NyxHub:OpenKnacks() end)
    knacks:SetScript("OnEnter", function(btn)
        btn:HoverOn()
        if NyxHub:KnacksOpener() then
            ShowTip(btn, "Knacks", "Opens NyxKnacks.")
        else
            ShowTip(btn, "Knacks", "NyxKnacks isn't installed.", 1, 0.4, 0.4)
        end
    end)
    knacks:SetScript("OnLeave", function(btn) btn:HoverOff(); HideTip() end)
    if self.buttonArt and self.buttonArt.knacks then SkinButton(knacks, self.buttonArt.knacks) end
    self.knacksButton = knacks
end

-- Turns each large button on or off by whether it has something to open.
function Hub:Refresh()
    if not self.frame then return end
    if self:StudioOpener() then self.studioButton:Enable() else self.studioButton:Disable() end
    if self:KnacksOpener() then self.knacksButton:Enable() else self.knacksButton:Disable() end
    if self.tourButton then
        self.tourButton:SetShown(type(NyxGuide) == "table" and type(NyxGuide.StartTour) == "function")
    end
end

--------------------------------------------------------------------------
-- Game menu button
-- A NyxNexus button in the game menu (the Escape menu), under AddOns. The
-- game builds the menu's buttons again every time the menu opens
-- (GameMenuFrame:InitButtons); a hook that runs after it adds this button
-- with the menu's own AddButton, so the menu places it and sizes itself
-- around it. The button is not added in combat. /nyx menu turns it off or
-- on; the choice is kept in the saved table as gameMenuButton.
--------------------------------------------------------------------------

-- Returns true when the game menu button is turned on.
function Hub:GameMenuButtonOn()
    if type(self.saved) == "table" and self.saved.gameMenuButton == false then return false end
    return self.gameMenuButtonOff ~= true
end

-- Turns the game menu button on or off. It changes the next time the game
-- menu opens.
function Hub:SetGameMenuButton(on)
    on = on and true or false
    self.gameMenuButtonOff = not on
    if type(self.saved) == "table" then self.saved.gameMenuButton = on end
end

-- Adds the NyxNexus button to menu, just under the AddOns button (or at
-- the end when there is no AddOns button). Runs after menu:InitButtons.
function Hub:AddGameMenuButton(menu)
    if InCombat() or not self:GameMenuButtonOn() or type(menu.AddButton) ~= "function" then return end
    local addonsIndex
    if type(menu.buttonPool) == "table" and type(menu.buttonPool.EnumerateActive) == "function" then
        for b in menu.buttonPool:EnumerateActive() do
            if b:GetText() == ADDONS and type(b.layoutIndex) == "number" then addonsIndex = b.layoutIndex end
        end
    end
    local btn = menu:AddButton(Hub.Gradient("NyxNexus", Hub.STUDIO_STOPS), function()
        if type(PlaySound) == "function" and SOUNDKIT then PlaySound(SOUNDKIT.IG_MAINMENU_OPTION) end
        HideUIPanel(menu)
        NyxHub:Open()
    end)
    if btn and addonsIndex then
        btn.layoutIndex = addonsIndex + 0.5
        if type(menu.MarkDirty) == "function" then menu:MarkDirty() end
    end
    self.gameMenuButton = btn
end

-- Hooks the game menu once, when the game has it and it builds its buttons
-- with InitButtons. Returns true when the hook is in place.
function Hub:HookGameMenu()
    if self.gameMenuHooked then return true end
    local menu = GameMenuFrame
    if type(menu) ~= "table" or type(menu.InitButtons) ~= "function" or type(hooksecurefunc) ~= "function" then
        return false
    end
    hooksecurefunc(menu, "InitButtons", function(m)
        if NyxHub and NyxHub.AddGameMenuButton then NyxHub:AddGameMenuButton(m) end
    end)
    self.gameMenuHooked = true
    return true
end

if not Hub:HookGameMenu() and type(CreateFrame) == "function" then
    local waiter = CreateFrame("Frame")
    waiter:RegisterEvent("PLAYER_LOGIN")
    waiter:SetScript("OnEvent", function(w)
        w:UnregisterAllEvents()
        if NyxHub and NyxHub.HookGameMenu then NyxHub:HookGameMenu() end
    end)
end

--------------------------------------------------------------------------
-- The last place
-- NyxNexus remembers which Nyx window was opened last: "home" (this
-- window), "studio" (the NyxStudio window) or "knacks" (the NyxKnacks
-- window). /nyx opens that place again; each addon's window opens on the
-- tab it showed last. The place is kept in the saved table (lastPlace),
-- which is account-wide, until the next login or character swap. The two
-- addons' windows are found by their frame names and watched with
-- HookScript, so a window opened any way (its own slash command, a
-- button, NyxNexus) counts.
--------------------------------------------------------------------------

-- The frame name of each addon's window, by place.
local HOST_FRAMES = { studio = "NyxStudioFrame", knacks = "NyxKnacksFrame" }
-- The slash command that opens each addon's window on its last tab, used
-- when the addon gave NyxNexus no resume function.
local HOST_SLASH = { studio = "NYXSTUDIO", knacks = "NYXKNACKS" }

-- Notes place as the place opened last.
function Hub:SetPlace(place)
    if place ~= "home" and not HOST_FRAMES[place] then return end
    self.place = place
    if type(self.saved) == "table" then self.saved.lastPlace = place end
end

-- Returns the place opened last: the one noted this session, else the
-- saved one, else "home".
function Hub:LastPlace()
    local place = self.place
    if not place and type(self.saved) == "table" then place = self.saved.lastPlace end
    if place ~= "home" and not HOST_FRAMES[place] then place = "home" end
    return place
end

-- Forgets the place opened last, so /nyx opens NyxNexus itself.
function Hub:ForgetPlace()
    self.place = nil
    if type(self.saved) == "table" then self.saved.lastPlace = nil end
end

-- A login or a character swap forgets the place; a /reload keeps it.
-- PLAYER_ENTERING_WORLD says which one it is (isInitialLogin is true only
-- after a login). PLAYER_LOGOUT can't be used, because it also fires
-- before a /reload. The saved table is handed over when the addons load,
-- which is before this event, so the saved place is cleared too.
if type(CreateFrame) == "function" then
    local watcher = Hub.loginWatcher or CreateFrame("Frame")
    Hub.loginWatcher = watcher
    watcher:RegisterEvent("PLAYER_ENTERING_WORLD")
    watcher:SetScript("OnEvent", function(_, _, isInitialLogin)
        if isInitialLogin and NyxHub and NyxHub.ForgetPlace then NyxHub:ForgetPlace() end
    end)
end

-- Hooks each addon's window that exists and is not watched yet, so its
-- showing notes its place.
function Hub:WatchHostWindows()
    self.watched = type(self.watched) == "table" and self.watched or {}
    for place, name in pairs(HOST_FRAMES) do
        local f = _G[name]
        if type(f) == "table" and type(f.HookScript) == "function" and not self.watched[f] then
            self.watched[f] = true
            f:HookScript("OnShow", function() if NyxHub and NyxHub.SetPlace then NyxHub:SetPlace(place) end end)
            if f.IsShown and f:IsShown() then self:SetPlace(place) end
        end
    end
end

-- Returns the window of place when it exists and is shown, else nil.
function Hub:ShownPlaceWindow(place)
    if place == "home" then return self.frame and self.frame:IsShown() and self.frame or nil end
    local f = _G[HOST_FRAMES[place] or ""]
    if type(f) == "table" and f.IsShown and f:IsShown() then return f end
    return nil
end

-- Opens place again: NyxNexus itself, or an addon's window on the tab it
-- showed last (its resume function, else its slash command with no
-- words, which opens it on its last tab). Falls back to NyxNexus when
-- the addon is not there.
function Hub:OpenPlace(place)
    if place ~= "home" then
        local resume = type(self.resume) == "table" and self.resume[place] or nil
        local slash = type(SlashCmdList) == "table" and SlashCmdList[HOST_SLASH[place] or ""] or nil
        local known = (place == "studio" and self:StudioOpener()) or (place == "knacks" and self:KnacksOpener())
        if known and (type(resume) == "function" or type(slash) == "function") then
            self:Close()
            local Run = self.Run
            if type(resume) == "function" then Run(resume) else Run(function() slash("") end) end
            self:WatchHostWindows()
            if self:ShownPlaceWindow(place) then return end
        end
    end
    self:Open()
end

--------------------------------------------------------------------------
-- Open, close, toggle and the two destinations
--------------------------------------------------------------------------

-- Shows the window, building it on first use.
function Hub:Open()
    if not self.frame then self:Build() end
    self:Refresh()
    self:WatchHostWindows()
    self.frame:Show()
    self:SetPlace("home")
end

-- Hides the window if it exists.
function Hub:Close()
    if self.frame then self.frame:Hide() end
end

-- Hides the window when it is shown, otherwise shows it.
function Hub:Toggle()
    if self.frame and self.frame:IsShown() then
        self:Close()
    else
        self:Open()
    end
end

-- Calls an opener inside pcall, passing any error to the game's error
-- handler so error display addons still see it.
local function Run(fn)
    local ok, err = pcall(fn)
    if not ok then
        local handler = type(geterrorhandler) == "function" and geterrorhandler() or nil
        if type(handler) == "function" then pcall(handler, err) end
    end
end
Hub.Run = Run

-- Closes NyxNexus and opens Studio. Does nothing when nothing can open it.
function Hub:OpenStudio()
    local opener = self:StudioOpener()
    if not opener then return end
    self:Close()
    Run(opener)
    self:WatchHostWindows()
end

-- Closes NyxNexus and opens NyxKnacks. Does nothing when it is not loaded.
function Hub:OpenKnacks()
    local opener = self:KnacksOpener()
    if not opener then return end
    self:Close()
    Run(opener)
    self:WatchHostWindows()
end

--------------------------------------------------------------------------
-- Slash command
-- /nyx and /nexus open or close NyxNexus; /nyx move turns NyxStudio's Move
-- mode on and off, /nyx menu turns the game menu button off and on, and
-- /nyx help lists the commands. The words are
-- registered once, by the first copy of this file that loads. The handler
-- is set once by the first copy that reads words after the command, and
-- always calls the current NyxHub.
--------------------------------------------------------------------------

-- Prints a chat line with the NyxNexus name in front.
local function Say(msg)
    print(Hub.Gradient("NyxNexus", Hub.STUDIO_STOPS) .. ": " .. msg)
end

-- The words after /nyx move and the NyxStudio tool each one moves.
local MOVE_TOOLS = {
    cb = { key = "castbar", tool = "Cast Bar", label = "the Cast Bar" },
    cdm = { key = "cooldowns", tool = "Trackers", label = "the trackers" },
    rb = { key = "resources", tool = "Resource Bars", label = "the Resource Bars" },
    themes = { key = "themes", tool = "Themes", label = "your Themes pieces" },
}

-- Prints the list of /nyx commands.
function Hub:PrintHelp()
    Say("/nyx opens or closes this window.")
    Say("/nyx move turns Move mode on or off for everything NyxStudio shows. Add cb (Cast Bar), cdm (trackers), rb (Resource Bars) or themes (Themes pieces) to move only that. The same command again locks it.")
    Say("/nyx menu turns the NyxNexus button in the game menu (Escape) off or on.")
    for _, key in ipairs({ "welcome", "news", "tour" }) do
        local c = type(self.commands) == "table" and self.commands[key]
        if c and c.help then Say(c.help) end
    end
    Say("/nyx help shows this list.")
end

-- Turns NyxStudio's Move mode on or off for one tool (word is cb, cdm, rb
-- or themes) or, with no word, for everything, and says what changed.
function Hub:ToggleMove(word)
    if type(NyxStudio_ToggleMoveMode) ~= "function" then
        Say("Move mode needs NyxStudio.")
        return
    end
    local tool = word ~= "" and MOVE_TOOLS[word] or nil
    if word ~= "" and not tool then
        self:PrintHelp()
        return
    end
    local on = NyxStudio_ToggleMoveMode(tool and tool.key or nil)
    local again = "/nyx move" .. (word ~= "" and (" " .. word) or "")
    if on == nil then
        Say(tool.tool .. " is turned off in NyxStudio, so there is nothing to move.")
    elseif on then
        Say("Move mode is on for " .. (tool and tool.label or "everything NyxStudio shows") .. ". Drag to move, then type " .. again .. " to lock.")
    else
        Say("Move mode is off for " .. (tool and tool.label or "everything NyxStudio shows") .. ".")
    end
end

-- Runs /nyx with the words after it. With nothing after it: when the
-- place opened last (see Hub:LastPlace) is shown, it closes; otherwise it
-- opens again, on the tab it showed last. "move", "menu" and "help" run
-- those commands, and anything else lists them.
function Hub:Slash(msg)
    local text = tostring(msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then
        self:WatchHostWindows()
        local place = self:LastPlace()
        local shown = self:ShownPlaceWindow(place) or self:ShownPlaceWindow("home")
        if shown then
            shown:Hide()
        else
            self:OpenPlace(place)
        end
        return
    end
    local command, rest = text:match("^(%S+)%s*(.-)$")
    if command == "move" then
        self:ToggleMove(rest)
    elseif type(self.commands) == "table" and type(self.commands[command]) == "table" and type(self.commands[command].run) == "function" then
        self.commands[command].run(rest)
    elseif command == "menu" then
        self:SetGameMenuButton(not self:GameMenuButtonOn())
        Say(self:GameMenuButtonOn() and "The NyxNexus button is back in the game menu."
            or "The NyxNexus button is off in the game menu. Type /nyx menu to bring it back.")
    else
        self:PrintHelp()
    end
end

if type(SlashCmdList) == "table" then
    if not Hub.slashRegistered then
        Hub.slashRegistered = true
        SLASH_NYX1 = "/nyx"
        SLASH_NYX2 = "/nexus"
    end
    if not Hub.slashReadsWords then
        Hub.slashReadsWords = true
        SlashCmdList["NYX"] = function(msg) NyxHub:Slash(msg) end
    end
end
