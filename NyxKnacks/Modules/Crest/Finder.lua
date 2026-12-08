-- NyxKnacks/Modules/Crest/Finder.lua
-- Last updated: December 5, 2026 9:21am Pacific
--
-- Reward Info in the Premade Group Finder: a crest icon with the words
-- "Reward Info" in the NyxKnacks colors, at the top right of the Group
-- Finder window. It shows while the Dungeons list is open. Hovering it
-- shows one table for this season's dungeons: Heroic, Mythic 0 and every
-- keystone level from +2 to +12, with the crests for a timed and an
-- over-time run, the item level of the end-of-run drop and the item level
-- offered in the Great Vault. Every number is read from Season.lua.
--
-- Blizzard hides each listing's title (where "+11" is written) from
-- addons, so a group's key level cannot be read; the table covers every
-- level instead.

local _, NK = ...
local AU = NK:Module("crest")
local UI = NK.UI

local DUNGEON_CATEGORY = 2   -- Group Finder category for dungeons
local ICON_SIZE = 18
local FALLBACK_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local LABEL = "Reward Info"

-- Where the button sits: its right edge this far from the Group Finder
-- window's top right corner.
local OFFSET_X, OFFSET_Y = -48, -17

-- Color codes for crest names in the tooltip.
local CREST_COLORS = {
    Adventurer = "ffffffff",
    Veteran = "ff1eff00",
    Champion = "ff0070dd",
    Hero = "ffa335ee",
    Myth = "ffff8000",
}

-- Returns v when it is a readable value of type kind, otherwise nil. A
-- secret value counts as not known.
local function Readable(v, kind)
    if issecretvalue and issecretvalue(v) then return nil end
    if type(v) ~= kind then return nil end
    return v
end

-- Returns text in the crest track's color.
local function Colored(track, text)
    local code = CREST_COLORS[track]
    if not code then return text end
    return "|c" .. code .. text .. "|r"
end

--------------------------------------------------------------------------
-- Tooltip lines (plain values only, so Tests/test-crest.lua can run them
-- outside the game)
--------------------------------------------------------------------------

-- Returns "302 / 308" for a source's drop and vault, with "?" for an item
-- level that is not known.
local function DropVaultText(loot, vault)
    local drop, chest = AU.LootIlvl(loot), AU.LootIlvl(vault)
    return ("%s / %s"):format(drop and tostring(drop) or "?", chest and tostring(chest) or "?")
end

-- Returns the Reward Info table as lines of { left, right }. The first
-- line is the header. Also returns true when a timed amount is marked as
-- an estimate.
function AU.RewardTooltipLines()
    local lines = { { "Run   Crests: timed / over time", "Drop / Vault" } }
    for _, kind in ipairs({ "heroic", "mythic" }) do
        local source = AU.FinderSource(kind)
        if source and source.crest then
            local name = kind == "heroic" and "Heroic" or "Mythic 0"
            lines[#lines + 1] = {
                ("%s   %s  %s"):format(name, Colored(source.crest, source.crest), tostring(source.amount or "?")),
                DropVaultText(source.loot, source.vault),
            }
        end
    end
    local ladder = AU.Keystones()
    local anyEstimate = false
    for i, key in ipairs(ladder) do
        local untimed = AU.UntimedAmount(key)
        if key.estimate then anyEstimate = true end
        lines[#lines + 1] = {
            ("+%d%s   %s  %s%s / %s"):format(key.level, i == #ladder and "+" or "",
                Colored(key.crest, key.crest), tostring(key.timed or "?"), key.estimate and "*" or "",
                untimed and tostring(untimed) or "?"),
            DropVaultText(key.loot, key.vault),
        }
    end
    return lines, anyEstimate
end

--------------------------------------------------------------------------
-- Tooltip
--------------------------------------------------------------------------

-- Shows the Reward Info tooltip on the button.
local function ShowTooltip(owner)
    if not GameTooltip then return end
    local season = AU.Season()
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOMRIGHT")
    GameTooltip:SetText(UI.GradientText(LABEL))
    GameTooltip:AddLine(season.name .. " dungeons", 0.7, 0.7, 0.7)
    GameTooltip:AddLine(" ")
    local lines, anyEstimate = AU.RewardTooltipLines()
    for i, l in ipairs(lines) do
        if i == 1 then
            GameTooltip:AddDoubleLine(l[1], l[2], 0.6, 0.6, 0.6, 0.6, 0.6, 0.6)
        else
            GameTooltip:AddDoubleLine(l[1], l[2], 1, 1, 1, 1, 1, 1)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(("Over time: %d fewer crests of the same kind (estimate)."):format(season.untimedPenalty or 0), 0.7, 0.7, 0.7, true)
    if anyEstimate then
        GameTooltip:AddLine("* Timed amount is an estimate: guides disagree.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:AddLine("Drop: item level from the chest at the end. Vault: item level offered in the Great Vault next week.", 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine("Blizzard hides each group's key level from addons, so every level is listed.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
end

local function HideTooltip()
    if GameTooltip then GameTooltip:Hide() end
end

--------------------------------------------------------------------------
-- The button
--------------------------------------------------------------------------

local button             -- the Reward Info button, made once
local currentCategory    -- the category the search list shows, or nil when unknown

-- Returns the icon of the season's top keystone crest (Myth), or a
-- question mark when the currency cannot be read.
local function CrestIcon()
    local ladder = AU.Keystones()
    local top = ladder[#ladder]
    local info = top and AU.GetCrestCurrencyInfo and AU.GetCrestCurrencyInfo(top.crest)
    return info and (info.iconFileID or info.icon) or FALLBACK_ICON
end

-- Shows the button only when the setting is on and the search list shows
-- dungeons (or its category cannot be read).
local function UpdateShown()
    if not button then return end
    local show = AU.FinderInfoEnabled()
        and (currentCategory == nil or currentCategory == DUNGEON_CATEGORY)
    if show then button:Show() else button:Hide() end
end
AU.onFinderChanged = UpdateShown

-- Makes the button on the search list, anchored to the Group Finder
-- window's top right. Returns true once it exists.
local function MakeButton()
    if button then return true end
    local panel = LFGListFrame and LFGListFrame.SearchPanel
    local window = PVEFrame or LFGListFrame
    if not panel or not window then return false end

    button = CreateFrame("Button", nil, panel)
    button:SetSize(ICON_SIZE + 6 + 70, ICON_SIZE + 4)
    button:SetPoint("RIGHT", window, "TOPRIGHT", OFFSET_X, OFFSET_Y)
    -- Above the window's title bar and border, which the game draws at
    -- high frame levels over the window's contents.
    button:SetFrameLevel(math.min(9000, math.max((panel:GetFrameLevel() or 1) + 20, (window:GetFrameLevel() or 1) + 600)))

    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetSize(ICON_SIZE, ICON_SIZE)
    button.icon:SetPoint("LEFT", button, "LEFT", 2, 0)
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local ok = pcall(button.icon.SetTexture, button.icon, CrestIcon())
    if not ok then button.icon:SetTexture(FALLBACK_ICON) end

    button.label = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    button.label:SetPoint("LEFT", button.icon, "RIGHT", 5, 0)
    button.label:SetText(UI.GradientText(LABEL))

    button.highlight = button:CreateTexture(nil, "HIGHLIGHT")
    button.highlight:SetAllPoints(button.icon)
    button.highlight:SetColorTexture(1, 1, 1, 0.2)

    button:SetScript("OnEnter", ShowTooltip)
    button:SetScript("OnLeave", HideTooltip)

    currentCategory = Readable(panel.categoryID, "number")
    UpdateShown()
    return true
end
AU.MakeFinderButton = MakeButton

-- Returns the button (nil until it is made).
function AU.GetFinderButton()
    return button
end

-- Called after the game sets the search list's category.
function AU.OnFinderCategory(categoryID)
    currentCategory = Readable(categoryID, "number")
    UpdateShown()
end

--------------------------------------------------------------------------
-- Setup
-- The button is made once the Group Finder exists. A hook after the
-- game's LFGListSearchPanel_SetCategory shows or hides it when the list
-- switches between dungeons, raids and the other categories; the hook
-- only reads the category and never changes the game's frames.
--------------------------------------------------------------------------

local hooked = false
local function Setup()
    if AU.disabled then return true end
    MakeButton()
    if not hooked and hooksecurefunc and type(LFGListSearchPanel_SetCategory) == "function" then
        hooksecurefunc("LFGListSearchPanel_SetCategory", function(_, categoryID)
            pcall(AU.OnFinderCategory, categoryID)
        end)
        hooked = true
    end
    return button ~= nil and hooked
end

local watcher = CreateFrame and CreateFrame("Frame") or nil
if watcher then
    watcher:RegisterEvent("PLAYER_LOGIN")
    watcher:RegisterEvent("ADDON_LOADED")
    watcher:SetScript("OnEvent", function(self)
        if AU.disabled or Setup() then self:UnregisterAllEvents() end
    end)
end
