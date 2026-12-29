-- NyxKnacks/Modules/Keys/Tab.lua
-- Last updated: December 28, 2026 11:06pm Pacific
--
-- The Key Advisor tab in the NyxKnacks window: buttons to refresh the
-- keys, suggest one or pick one at random, a row per key in the party,
-- the result line, and buttons that tell the party the result or send
-- it the full key report.

local ADDON_NAME, NK = ...
local KA = NK:Module("keys")
local UI = NK.UI

local Tab = {}
KA.Tab = Tab

local MAX_ROWS = 5
local ROW_HEIGHT = 22
local PAGE_TEXT_WIDTH = NK.PAGE_WIDTH

local LIB_HINT = "To see your party's keys, install Details! Only your own key is shown."
local DEPENDENCY_LINE = "Needs Details! to see your party's keys."

--------------------------------------------------------------------------
-- Class colors
--------------------------------------------------------------------------

-- Returns the class file name (such as "SHAMAN") for a class ID, or nil.
local function ClassFile(classID)
    if type(C_CreatureInfo) == "table" and type(C_CreatureInfo.GetClassInfo) == "function" then
        local ok, info = pcall(C_CreatureInfo.GetClassInfo, classID)
        if ok and type(info) == "table" then
            local file = KA.Readable(info.classFile, "string")
            if file then return file end
        end
    end
    if type(GetClassInfo) == "function" then
        local ok, _, file = pcall(GetClassInfo, classID)
        if ok then return KA.Readable(file, "string") end
    end
    return nil
end

-- Returns the "ffrrggbb" color code for a class ID, or nil when the class
-- or its color cannot be read.
function Tab.ClassColorCode(classID)
    if type(classID) ~= "number" then return nil end
    local file = ClassFile(classID)
    if not file then return nil end
    local r, g, b
    if type(C_ClassColor) == "table" and type(C_ClassColor.GetClassColor) == "function" then
        local ok, color = pcall(C_ClassColor.GetClassColor, file)
        if ok and type(color) == "table" and type(color.r) == "number" then
            r, g, b = color.r, color.g, color.b
        end
    end
    if not r and type(RAID_CLASS_COLORS) == "table" and type(RAID_CLASS_COLORS[file]) == "table" then
        local color = RAID_CLASS_COLORS[file]
        if type(color.r) == "number" then r, g, b = color.r, color.g, color.b end
    end
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return nil end
    return ("ff%02x%02x%02x"):format(math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5))
end

-- Returns the key owner's name, class colored when the class is known.
local function OwnerText(key)
    local code = Tab.ClassColorCode(key.classID)
    if code then return "|c" .. code .. key.owner .. "|r" end
    return key.owner
end

--------------------------------------------------------------------------
-- Building the page
--------------------------------------------------------------------------

-- Creates a text cell placed x, y from the top left of parent.
local function Cell(parent, x, width, y)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    fs:SetWidth(width)
    fs:SetJustifyH("LEFT")
    return fs
end

-- Creates the tab's contents on page.
function Tab.Build(page)
    Tab.page = page
    local heading = UI.Heading(page, "Key Advisor")
    local desc = UI.Text(page, heading, "Reads the keystones in your party and suggests one, from three things: score, gear and crests.", PAGE_TEXT_WIDTH, -8)

    -- Permanent dependency line, in gray under the description.
    local needs = UI.Text(page, desc, DEPENDENCY_LINE, PAGE_TEXT_WIDTH, -6)
    needs:SetTextColor(unpack(UI.MUTED))
    Tab.dependencyLine = needs

    -- Everything below is stacked: each part is anchored under the one
    -- above it, so a longer text pushes the rest down instead of
    -- overlapping it.
    local refresh = UI.Button(page, 120, 24, "Refresh keys")
    refresh:SetPoint("TOPLEFT", needs, "BOTTOMLEFT", 0, -12)
    refresh:SetScript("OnClick", function() KA.Refresh() end)
    UI.Tooltip(refresh, "Refresh keys", "Asks your party for their keys again.")
    Tab.refreshButton = refresh

    local suggest = UI.Button(page, 120, 24, "Suggest a key", true)
    suggest:SetPoint("TOPLEFT", refresh, "TOPRIGHT", 8, 0)
    suggest:SetScript("OnClick", function()
        KA.Suggest()
        Tab.Redraw()
    end)
    UI.Tooltip(suggest, "Suggest a key", "Picks the key with the most points, or one at random when there is no clear winner. Points are explained at the bottom of the page.")
    Tab.suggestButton = suggest

    local random = UI.Button(page, 120, 24, "Pick at random")
    random:SetPoint("TOPLEFT", suggest, "TOPRIGHT", 8, 0)
    random:SetScript("OnClick", function()
        KA.Random()
        Tab.Redraw()
    end)
    UI.Tooltip(random, "Pick at random", "Picks any one of the keys listed.")
    Tab.randomButton = random

    -- Key table: a heading row and one row per key. A party has at most
    -- five keys.
    local keysTitle = UI.Section(page, refresh, "Keys in your party", PAGE_TEXT_WIDTH)
    local tableFrame = CreateFrame("Frame", nil, page)
    tableFrame:SetPoint("TOPLEFT", keysTitle, "BOTTOMLEFT", 0, UI.SECTION_GAP)
    tableFrame:SetSize(PAGE_TEXT_WIDTH, (MAX_ROWS + 1) * ROW_HEIGHT)
    local columns = {
        { "Owner", 0, 150 }, { "Dungeon", 155, 235 }, { "Level", 395, 50 }, { "Score", 450, 70 },
        { "Gear", 525, 55 }, { "Crests", 585, 60 }, { "Points", 650, 60 },
    }
    for _, col in ipairs(columns) do
        local fs = Cell(tableFrame, col[2], col[3], 0)
        fs:SetTextColor(unpack(UI.MUTED))
        fs:SetText(col[1])
    end
    Tab.rows = {}
    for i = 1, MAX_ROWS do
        local y = -i * ROW_HEIGHT
        Tab.rows[i] = {
            owner = Cell(tableFrame, columns[1][2], columns[1][3], y),
            dungeon = Cell(tableFrame, columns[2][2], columns[2][3], y),
            level = Cell(tableFrame, columns[3][2], columns[3][3], y),
            gains = Cell(tableFrame, columns[4][2], columns[4][3], y),
            gear = Cell(tableFrame, columns[5][2], columns[5][3], y),
            crests = Cell(tableFrame, columns[6][2], columns[6][3], y),
            points = Cell(tableFrame, columns[7][2], columns[7][3], y),
        }
    end
    Tab.empty = Cell(tableFrame, 0, PAGE_TEXT_WIDTH, -ROW_HEIGHT)

    local membersNote = UI.Text(page, tableFrame, "", PAGE_TEXT_WIDTH, -6)
    Tab.membersNote = membersNote

    -- The LibOpenRaid hint is empty when the library is present, so it
    -- takes no space.
    local hint = UI.Text(page, membersNote, "", PAGE_TEXT_WIDTH, -6)
    hint:SetTextColor(unpack(UI.GOLD))
    Tab.hint = hint

    local result = page:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    result:SetPoint("TOPLEFT", hint, "BOTTOMLEFT", 0, -10)
    result:SetWidth(PAGE_TEXT_WIDTH)
    result:SetJustifyH("LEFT")
    Tab.result = result

    local tell = UI.Button(page, 120, 24, "Tell my party")
    tell:SetPoint("TOPLEFT", result, "BOTTOMLEFT", 0, -10)
    tell:SetScript("OnClick", function() KA.TellParty() end)
    UI.Tooltip(tell, "Tell my party", "Puts the line above in party chat.")
    Tab.tellButton = tell

    local report = UI.Button(page, 150, 24, "Send report to party")
    report:SetPoint("TOPLEFT", tell, "TOPRIGHT", 8, 0)
    report:SetScript("OnClick", function() KA.SendReport() end)
    UI.Tooltip(report, "Send report to party", "Puts a short line for each key in party chat.")
    Tab.reportButton = report

    local planned = page:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    planned:SetPoint("BOTTOMLEFT", page, "BOTTOMLEFT", 0, 2)
    planned:SetWidth(PAGE_TEXT_WIDTH)
    planned:SetJustifyH("LEFT")
    planned:SetTextColor(unpack(UI.MUTED))
    planned:SetText("Points: each person adds 1 for score (would beat their best run), 1 for gear (item level under the key's loot or Great Vault reward) and 1 for crests (still needs the crest the key gives).")
    Tab.planned = planned

    -- Core.lua calls this when the keys or the group change; the page is
    -- redrawn only while it is on screen.
    KA.onDataChanged = function()
        if Tab.page and Tab.page:IsVisible() then Tab.Redraw() end
    end
end

--------------------------------------------------------------------------
-- Drawing
--------------------------------------------------------------------------

-- Fills the rows, the LibOpenRaid hint, the members note, the result line
-- and the two party buttons from the current keys and members. Send
-- report to party is on whenever at least one key is listed.
function Tab.Redraw()
    if not Tab.rows then return end
    local keys, hasLib = KA.CollectKeys()
    local members = KA.CollectMembers()
    Tab.lastKeys = keys

    Tab.hint:SetText(hasLib and "" or LIB_HINT)

    for i, row in ipairs(Tab.rows) do
        local key = keys[i]
        if key then
            local entry = KA.ScoreKey(key, members)
            row.owner:SetText(OwnerText(key))
            row.dungeon:SetText(key.dungeon)
            row.level:SetText("+" .. tostring(key.level))
            row.gains:SetText(("%d of %d"):format(entry.gainers, entry.total))
            -- A question mark when nobody's item level or crests are known.
            row.gear:SetText(entry.gearKnown > 0 and tostring(entry.gear) or "?")
            row.crests:SetText(entry.crestsKnown > 0 and tostring(entry.crests) or "?")
            row.points:SetText(tostring(entry.points))
        else
            row.owner:SetText("")
            row.dungeon:SetText("")
            row.level:SetText("")
            row.gains:SetText("")
            row.gear:SetText("")
            row.crests:SetText("")
            row.points:SetText("")
        end
    end
    if #keys == 0 then
        Tab.empty:SetText("No keys found. Click Refresh keys to ask your party again.")
        Tab.empty:Show()
        Tab.reportButton:Disable()
    else
        Tab.empty:Hide()
        Tab.reportButton:Enable()
    end

    local unknown = 0
    for _, m in ipairs(members) do
        if not m.known then unknown = unknown + 1 end
    end
    local notes = {}
    if unknown > 0 then
        notes[#notes + 1] = ("Best runs could not be read for %d group %s, so %s as having no runs."):format(
            unknown, unknown == 1 and "member" or "members", unknown == 1 and "that member counts" or "they count")
    end
    local gearKnown, crestsKnown = 0, 0
    for _, m in ipairs(members) do
        if type(m.ilvl) == "number" then gearKnown = gearKnown + 1 end
        if type(m.crests) == "table" then crestsKnown = crestsKnown + 1 end
    end
    if #members > 0 and (gearKnown < #members or crestsKnown < #members) then
        notes[#notes + 1] = ("Item level is known for %d of %d and crest needs for %d of %d. Item levels come from Details!; crest needs only from people who also run NyxKnacks. Anyone not known adds no gear or crest point."):format(
            gearKnown, #members, crestsKnown, #members)
    end
    Tab.membersNote:SetText(table.concat(notes, " "))

    if KA.lastResult and KA.lastResult.text then
        Tab.result:SetText(KA.lastResult.text)
        Tab.tellButton:Enable()
    else
        Tab.result:SetText("Click Suggest a key or Pick at random.")
        Tab.tellButton:Disable()
    end
end

NK:RegisterTab("keys", {
    build = Tab.Build,
    onShow = function(page) Tab.Redraw() end,
})
