-- NyxKnacks/Modules/Feast/Core.lua
-- Last updated: November 2, 2026 8:51pm Pacific
--
-- The Feast and Cauldron Timer shows a short list of countdown lines, one for each
-- feast, cauldron, repair bot or buff pause object placed by the player or
-- a group member, until the object despawns. A cauldron line also shows an estimate of the charges
-- left and how many of its flasks or potions the player is carrying. A
-- cauldron whose placement could not be seen gets a line from the first
-- flask or potion taken from it. This file holds the line data, event
-- handling, the check for spells the game hides, the once-per-0.2-second
-- countdown, saved variables, the appearance setters, slash commands and
-- the mouse probe.

local ADDON_NAME, NK = ...
local AP = NK:Module("feast")

local PREFIX = "|cfff6d98eFeast and Cauldron Timer|r"

-- The one line every slash command prints while the module is turned off.
local TURNED_OFF = "Feast and Cauldron Timer is turned off. Turn it on in /knacks, then /reload."
AP.TURNED_OFF = TURNED_OFF

-- Prints one chat line that starts with the colored module name.
local function Print(msg)
    print(PREFIX .. ": " .. msg)
end
AP.Print = Print

-- Seconds between countdown updates.
AP.TICK_SECONDS = 0.2
-- Most lines shown at once. Adding another removes the oldest.
AP.MAX_LINES = 10
-- A take seen once from a spell cast and once from a loot message for the
-- same player within this many seconds counts as one take.
AP.TAKE_PAIR_SECONDS = 2
-- The same placement spell seen twice within this many seconds, when the
-- cast ID cannot be read, counts as one placement.
AP.PLACEMENT_REPEAT_SECONDS = 1

AP.lines = {}
AP.inCombat = false

-- Returns the game clock in seconds.
function AP.Now()
    return GetTime()
end

--------------------------------------------------------------------------
-- Safe reads
-- Event arguments about other players can be restricted values that raise
-- an error when compared or used in arithmetic. These helpers return a
-- plain value, or nil when the value is restricted or the wrong type.
--------------------------------------------------------------------------

-- Returns true when the game reports v as a restricted value.
local function IsSecret(v)
    if type(issecretvalue) ~= "function" then return false end
    local ok, secret = pcall(issecretvalue, v)
    return ok and secret == true
end
AP.IsSecret = IsSecret

-- Returns v when it is a readable positive number, or nil.
local function ReadNumber(v)
    if type(v) ~= "number" or IsSecret(v) then return nil end
    local ok, good = pcall(function() return v > 0 end)
    if ok and good then return v end
    return nil
end
AP.ReadNumber = ReadNumber

-- Returns v when it is a readable non-empty string, or nil.
local function ReadString(v)
    if type(v) ~= "string" or IsSecret(v) then return nil end
    local ok, good = pcall(function() return v ~= "" end)
    if ok and good then return v end
    return nil
end
AP.ReadString = ReadString

-- Returns a player name without its realm part, or nil.
local function ShortName(name)
    name = ReadString(name)
    if not name then return nil end
    local ok, short = pcall(string.match, name, "^([^%-]+)")
    if ok and short then return short end
    return name
end

-- Returns the player's own name without realm.
local function PlayerName()
    local ok, name = pcall(UnitName, "player")
    return (ok and ShortName(name)) or "player"
end

--------------------------------------------------------------------------
-- Formatting
--------------------------------------------------------------------------

-- Returns seconds left as m:ss, rounding up so a line reads 0:01 during
-- its last second.
function AP.FormatRemaining(seconds)
    local s = math.ceil(seconds or 0)
    if s < 0 then s = 0 end
    return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end

-- Returns the main text of a line: "<Name>: despawning in m:ss", or
-- "<Name>: at most m:ss left" for a cauldron line started from a take,
-- whose real placement time is unknown.
function AP.FormatLineText(line, now)
    local left = (line.expiresAt or 0) - (now or AP.Now())
    if line.fromTake then
        return ("%s: at most %s left"):format(line.name or "?", AP.FormatRemaining(left))
    end
    return ("%s: despawning in %s"):format(line.name or "?", AP.FormatRemaining(left))
end

-- Returns "left/max" for a cauldron line that tracks charges, or nil.
function AP.FormatCharges(line)
    if not line.chargesMax then return nil end
    return ("%d/%d"):format(line.chargesLeft or 0, line.chargesMax)
end

-- Returns how many of the line's flasks or potions the player carries.
function AP.CarriedFor(line)
    if line.test then return line.testCarried or 0 end
    return line.carried or 0
end

--------------------------------------------------------------------------
-- Names, icons and bag counts
--------------------------------------------------------------------------

-- Returns the display name for a placement: the spell name for a feast,
-- the item name for a cauldron, or the English name in Data.lua.
local function LookupName(spellID, entry)
    if entry.kind == "feast" and C_Spell and C_Spell.GetSpellName then
        local ok, name = pcall(C_Spell.GetSpellName, spellID)
        if ok and ReadString(name) then return name end
    end
    if entry.itemID and C_Item and C_Item.GetItemNameByID then
        local ok, name = pcall(C_Item.GetItemNameByID, entry.itemID)
        if ok and ReadString(name) then return name end
    end
    return entry.name
end

-- Returns the icon for a placement: the item's icon, then the spell's
-- icon, then the question mark icon (file 134400).
local function LookupIcon(spellID, entry)
    if entry.itemID and C_Item and C_Item.GetItemIconByID then
        local ok, icon = pcall(C_Item.GetItemIconByID, entry.itemID)
        if ok and (ReadNumber(icon) or ReadString(icon)) then return icon end
    end
    if C_Spell and C_Spell.GetSpellTexture then
        local ok, icon = pcall(C_Spell.GetSpellTexture, spellID)
        if ok and (ReadNumber(icon) or ReadString(icon)) then return icon end
    end
    return 134400
end

-- Returns how many of one item the player has in their bags.
local function ItemCount(itemID)
    local fn = (C_Item and C_Item.GetItemCount) or GetItemCount
    if type(fn) ~= "function" then return 0 end
    local ok, n = pcall(fn, itemID)
    if ok then return ReadNumber(n) or 0 end
    return 0
end

-- Returns the total carried of every item a cauldron kind hands out, all
-- quality ranks summed.
function AP.CountCarried(cauldronKind)
    local total = 0
    for _, itemID in ipairs(AP.TakeItems[cauldronKind] or {}) do
        total = total + ItemCount(itemID)
    end
    return total
end

-- Updates the bag count on every real cauldron line and redraws.
function AP.RefreshCarried()
    for _, line in ipairs(AP.lines) do
        if line.kind == "cauldron" and not line.test then
            line.carried = AP.CountCarried(line.cauldronKind)
        end
    end
    if AP.Display.root then AP.Display.Refresh() end
end

-- Returns true when the addon has any way to see takes from a cauldron
-- kind: a take spell or a handed-out item for it.
local function HasTakeSignals(cauldronKind)
    for _, kind in pairs(AP.TakeSpells) do
        if kind == cauldronKind then return true end
    end
    local items = AP.TakeItems[cauldronKind]
    return items ~= nil and #items > 0
end

--------------------------------------------------------------------------
-- Repair and buff pause items
-- Each item in AP.ItemPlacements is added to AP.Placements under the spell
-- its use casts, so a placement is seen the same way as a feast. The
-- game may not know an item's use spell until the item's data has loaded,
-- so items still missing are asked for again when GET_ITEM_INFO_RECEIVED
-- or PLAYER_ENTERING_WORLD arrives.
--------------------------------------------------------------------------

AP.itemSpellFound = {} -- [itemID] = spell ID its use casts, once known
AP.itemRequests = {} -- [itemID] = how many times its data was asked for
AP.MAX_ITEM_REQUESTS = 3

-- Returns the spell ID an item's use casts, or nil when the game has no
-- answer yet. Asks the game to load the item's data when it has none, at
-- most MAX_ITEM_REQUESTS times per item, so an item the game never answers
-- for is not asked for on every item data event.
local function ItemUseSpell(itemID)
    local fn = (C_Item and C_Item.GetItemSpell) or GetItemSpell
    if type(fn) ~= "function" then return nil end
    local ok, _, spellID = pcall(fn, itemID)
    local id = ok and ReadNumber(spellID) or nil
    if id and id > 0 then return id end
    local asked = AP.itemRequests[itemID] or 0
    if asked < AP.MAX_ITEM_REQUESTS and C_Item and type(C_Item.RequestLoadItemDataByID) == "function" then
        AP.itemRequests[itemID] = asked + 1
        pcall(C_Item.RequestLoadItemDataByID, itemID)
    end
    return nil
end

-- Adds one placement entry for an item under a spell ID, unless that spell
-- already has an entry.
local function AddItemEntry(spellID, item)
    if AP.Placements[spellID] then return end
    AP.Placements[spellID] = {
        kind = item.kind,
        itemID = item.itemID,
        name = item.name,
        duration = item.duration,
    }
end

-- Adds every repair and buff pause item to AP.Placements: its Wowhead
-- spell ID when Data.lua lists one, and the spell the game says the
-- item's use casts. Returns how many items are still waiting for the
-- game's answer; an item already asked for MAX_ITEM_REQUESTS times is no
-- longer counted, so the item data event stops being watched.
function AP.ResolveItemPlacements()
    local waiting = 0
    for _, item in ipairs(AP.ItemPlacements or {}) do
        if item.spellID then AddItemEntry(item.spellID, item) end
        if not AP.itemSpellFound[item.itemID] then
            local id = ItemUseSpell(item.itemID)
            if id then
                AP.itemSpellFound[item.itemID] = id
                AddItemEntry(id, item)
            elseif (AP.itemRequests[item.itemID] or 0) < AP.MAX_ITEM_REQUESTS then
                waiting = waiting + 1
            end
        end
    end
    return waiting
end

--------------------------------------------------------------------------
-- Lines
-- AP.lines holds the lines in the order they were added; the last entry
-- is drawn at the bottom of the list.
--------------------------------------------------------------------------

local nextLineId = 0
local ticker = nil
local dismissedUntil = {} -- [cauldronKind] = game time a dismissed cauldron line would have ended

-- Starts the countdown ticker while there are lines and stops it when
-- there are none.
local function EnsureTicker()
    if #AP.lines > 0 then
        if not ticker and C_Timer and C_Timer.NewTicker then
            ticker = C_Timer.NewTicker(AP.TICK_SECONDS, AP.Tick)
        end
    elseif ticker then
        ticker:Cancel()
        ticker = nil
    end
end

-- Returns true while the countdown ticker is running.
function AP.IsTicking()
    return ticker ~= nil
end

-- Adds a line for a placement spell and returns it, or nil when the spell
-- is not in AP.Placements. opts can set test, testCarried, chargesLeft
-- and fromTake (the line starts from a take, not from the placement).
function AP.AddPlacement(spellID, opts)
    local entry = AP.Placements[spellID]
    if not entry then return nil end
    opts = opts or {}
    nextLineId = nextLineId + 1
    local line = {
        id = nextLineId,
        spellID = spellID,
        kind = entry.kind,
        cauldronKind = entry.cauldronKind,
        name = LookupName(spellID, entry),
        icon = LookupIcon(spellID, entry),
        expiresAt = AP.Now() + entry.duration,
        test = opts.test == true,
        testCarried = opts.testCarried,
        fromTake = opts.fromTake == true,
        carried = 0,
    }
    if entry.kind == "cauldron" and entry.charges and HasTakeSignals(entry.cauldronKind) then
        line.chargesMax = entry.charges
        line.chargesLeft = opts.chargesLeft or entry.charges
    end
    if entry.kind == "cauldron" and not line.test then
        line.carried = AP.CountCarried(entry.cauldronKind)
    end
    AP.lines[#AP.lines + 1] = line
    while #AP.lines > AP.MAX_LINES do
        table.remove(AP.lines, 1)
    end
    EnsureTicker()
    AP.Display.Refresh()
    return line
end

-- Removes the line with this id. Returns true when it found and removed
-- one. A dismissed real cauldron line also stops takes of its kind from
-- adding a new line until its time would have run out.
function AP.Dismiss(lineId)
    for i, line in ipairs(AP.lines) do
        if line.id == lineId then
            if line.kind == "cauldron" and not line.test and line.cauldronKind then
                dismissedUntil[line.cauldronKind] = line.expiresAt
            end
            table.remove(AP.lines, i)
            EnsureTicker()
            AP.Display.Refresh()
            return true
        end
    end
    return false
end

-- Removes every line whose time has run out.
function AP.RemoveExpired(now)
    now = now or AP.Now()
    for i = #AP.lines, 1, -1 do
        if AP.lines[i].expiresAt <= now then
            table.remove(AP.lines, i)
        end
    end
end

-- Runs every 0.2 seconds while there are lines: drops expired lines,
-- redraws, and stops the ticker once the list is empty.
function AP.Tick()
    AP.RemoveExpired()
    AP.Display.Refresh()
    EnsureTicker()
end

--------------------------------------------------------------------------
-- Takes
-- A take lowers the charges of the newest cauldron line of that kind. A
-- take can be seen twice (as the taker's spell cast and as their loot
-- message), so for each player a take from one source is paired with the
-- next take from the other source within AP.TAKE_PAIR_SECONDS and counted
-- once. A take with no cauldron line of its kind adds one first: the
-- cauldron was placed where its placement could not be seen, so the line
-- counts down the cauldron's full time from this take and reads "at
-- most".
--------------------------------------------------------------------------

local pendingTakes = {} -- [name] = { source = "spell" or "loot", n = count, t = time }

-- Returns the newest real cauldron line of this kind that tracks charges.
local function NewestCauldron(cauldronKind, now)
    for i = #AP.lines, 1, -1 do
        local line = AP.lines[i]
        if line.kind == "cauldron" and line.cauldronKind == cauldronKind and line.chargesMax
            and not line.test and line.expiresAt > now then
            return line
        end
    end
    return nil
end

-- Returns the placement spell of the cauldron that hands out this kind,
-- or nil.
local function CauldronSpellFor(cauldronKind)
    for spellID, entry in pairs(AP.Placements) do
        if entry.kind == "cauldron" and entry.cauldronKind == cauldronKind then
            return spellID
        end
    end
    return nil
end

-- Adds a cauldron line for a kind from its first take and returns it.
-- Returns nil when no cauldron with charges hands out that kind, or while
-- a dismissed cauldron line of that kind would still be counting down.
function AP.AddFromTake(cauldronKind)
    local spellID = CauldronSpellFor(cauldronKind)
    if not spellID or not AP.Placements[spellID].charges or not HasTakeSignals(cauldronKind) then return nil end
    local quietUntil = dismissedUntil[cauldronKind]
    if quietUntil and AP.Now() < quietUntil then return nil end
    return AP.AddPlacement(spellID, { fromTake = true })
end

-- Records one take of a cauldron kind by the named player, seen from
-- source "spell" or "loot". Returns true when a charge was taken off.
function AP.RecordTake(cauldronKind, who, source)
    local now = AP.Now()
    local line = NewestCauldron(cauldronKind, now) or AP.AddFromTake(cauldronKind)
    if not line then return false end
    who = who or "?"

    local pending = pendingTakes[who]
    if pending and now - pending.t > AP.TAKE_PAIR_SECONDS then
        pendingTakes[who] = nil
        pending = nil
    end
    if pending and pending.source ~= source and pending.n > 0 then
        pending.n = pending.n - 1
        if pending.n == 0 then pendingTakes[who] = nil end
        return false
    end

    if line.chargesLeft > 0 then
        line.chargesLeft = line.chargesLeft - 1
    end
    if pending and pending.source == source then
        pending.n = pending.n + 1
        pending.t = now
    else
        pendingTakes[who] = { source = source, n = 1, t = now }
    end
    AP.Display.Refresh()
    return true
end

-- Clears the take pairing state.
function AP.ResetTakePairs()
    pendingTakes = {}
end

--------------------------------------------------------------------------
-- Spells the game hides
-- The game hides the unit and spell of other players' casts from addons
-- unless a spell is marked as never hidden; the player's own casts stay
-- readable. AP.CheckCastSecrecy asks the game, for each placement spell,
-- whether its casts by others can be read, and AP.NoteHiddenCast records
-- that a hidden cast was seen. The Feast tab shows the result in words.
--------------------------------------------------------------------------

-- "readable": every placement spell is marked never hidden. "hidden":
-- at least one can be hidden. "unknown": the game gave no answer.
AP.othersCastSecrecy = "unknown"
-- Game clock time of the last hidden cast seen, or nil.
AP.hiddenCastAt = nil

-- Records that a cast arrived with its unit or spell hidden, and redraws
-- the tab's status line the first time.
function AP.NoteHiddenCast()
    local first = AP.hiddenCastAt == nil
    AP.hiddenCastAt = AP.Now()
    if first and type(AP.RefreshTab) == "function" then AP.RefreshTab() end
end

-- Asks C_Secrets.GetSpellCastSecrecy about every placement spell and sets
-- AP.othersCastSecrecy. Level 0 is "never secret" in the game's
-- SecrecyLevel list. Returns the new value.
function AP.CheckCastSecrecy()
    local fn = type(C_Secrets) == "table" and C_Secrets.GetSpellCastSecrecy or nil
    if type(fn) ~= "function" then
        AP.othersCastSecrecy = "unknown"
        return AP.othersCastSecrecy
    end
    local never = (type(Enum) == "table" and type(Enum.SecrecyLevel) == "table" and Enum.SecrecyLevel.NeverSecret) or 0
    local result = "readable"
    for spellID in pairs(AP.Placements) do
        local ok, level = pcall(fn, spellID)
        if not ok or type(level) ~= "number" or IsSecret(level) then
            result = "unknown"
            break
        end
        if level ~= never then result = "hidden" end
    end
    AP.othersCastSecrecy = result
    return result
end

-- Returns the sentence the Feast tab shows about other players' feasts
-- and cauldrons right now.
function AP.OthersStatusText()
    if AP.othersCastSecrecy == "readable" then
        return "Right now: the game lets this helper see feasts and cauldrons other players put down."
    end
    if AP.hiddenCastAt or AP.othersCastSecrecy == "hidden" then
        return "Right now: the game hides other players' spells, so only your own feasts, cauldrons, repair bots and pause objects, and cauldrons someone takes from, show up."
    end
    return "Right now: not known yet. This line changes once the game hides a spell from this helper."
end

--------------------------------------------------------------------------
-- Spell cast detection
-- UNIT_SPELLCAST_SUCCEEDED is read for "player", "partyN" and "raidN".
-- A cast is seen once per unit token that points at the caster, so casts
-- are matched by cast ID, and party or raid tokens that point at the
-- player are skipped because the "player" event covers them.
--------------------------------------------------------------------------

local seenCasts = {}       -- [castGUID] = time first seen
local lastPlacementAt = {} -- [spellID] = time, used when the cast ID cannot be read

-- Returns true for "player", "partyN" and "raidN" unit tokens.
local function IsGroupUnit(unit)
    unit = ReadString(unit)
    if not unit then return false end
    if unit == "player" then return true end
    local ok1, party = pcall(string.match, unit, "^party%d$")
    local ok2, raid = pcall(string.match, unit, "^raid%d+$")
    return (ok1 and party ~= nil) or (ok2 and raid ~= nil)
end
AP.IsGroupUnit = IsGroupUnit

-- Returns true when a party or raid unit token points at the player. The
-- answer can be restricted on dungeon and raid maps; a restricted answer
-- counts as no.
local function IsPlayerAlias(unit)
    if unit == "player" or type(UnitIsUnit) ~= "function" then return false end
    local ok, same = pcall(UnitIsUnit, unit, "player")
    if not ok or IsSecret(same) then return false end
    return same == true
end

-- Returns true the first time a cast ID is seen and false after that.
-- A cast ID that cannot be read counts as new.
local function FirstSighting(castGUID, now)
    castGUID = ReadString(castGUID)
    if not castGUID then return true end
    for guid, t in pairs(seenCasts) do
        if now - t > 10 then seenCasts[guid] = nil end
    end
    if seenCasts[castGUID] then return false end
    seenCasts[castGUID] = now
    return true
end

-- Handles one UNIT_SPELLCAST_SUCCEEDED. Adds a line for a placement spell
-- and records a take for a take spell. A cast whose unit or spell ID the
-- game hides is counted by AP.NoteHiddenCast and otherwise ignored, as
-- are unknown values.
function AP.HandleSpellcast(unit, castGUID, spellID)
    if IsSecret(unit) or IsSecret(spellID) then
        AP.NoteHiddenCast()
        return
    end
    if not IsGroupUnit(unit) or IsPlayerAlias(unit) then return end
    local id = ReadNumber(spellID)
    if not id then return end
    local entry = AP.Placements[id]
    local takeKind = AP.TakeSpells[id]
    if not entry and not takeKind then return end

    local now = AP.Now()
    if not FirstSighting(castGUID, now) then return end

    if entry then
        if not ReadString(castGUID) then
            local last = lastPlacementAt[id]
            if last and now - last < AP.PLACEMENT_REPEAT_SECONDS then return end
        end
        lastPlacementAt[id] = now
        AP.AddPlacement(id)
    else
        local who
        if unit == "player" then
            who = PlayerName()
        else
            local ok, name = pcall(UnitName, unit)
            who = (ok and ShortName(name)) or unit
        end
        AP.RecordTake(takeKind, who, "spell")
    end
end

--------------------------------------------------------------------------
-- Loot message detection
-- Taking from a cauldron creates a Fleeting flask or potion, which shows
-- as a loot message with the item link. The message's sender name
-- identifies who took it; a message with no name is the player's own.
--------------------------------------------------------------------------

-- Handles one CHAT_MSG_LOOT. Records a take when the linked item is one a
-- cauldron hands out.
function AP.HandleLoot(text, playerName, _, _, playerName2)
    text = ReadString(text)
    if not text then return end
    local ok, idText = pcall(string.match, text, "|Hitem:(%d+)")
    if not ok or not idText then return end
    local cauldronKind = AP.TakeItemKind[tonumber(idText)]
    if not cauldronKind then return end
    local who = ShortName(playerName2) or ShortName(playerName) or PlayerName()
    AP.RecordTake(cauldronKind, who, "loot")
end

--------------------------------------------------------------------------
-- Combat
--------------------------------------------------------------------------

-- Hides the list while in combat and shows it again after. Lines keep
-- counting down while hidden.
function AP.SetCombat(inCombat)
    AP.inCombat = inCombat and true or false
    if not AP.inCombat then AP.RemoveExpired() end
    AP.Display.Refresh()
end

--------------------------------------------------------------------------
-- Test lines
--------------------------------------------------------------------------

-- Returns true when any test line is showing.
function AP.HasTestLines()
    for _, line in ipairs(AP.lines) do
        if line.test then return true end
    end
    return false
end

-- Shows sample feast and cauldron lines, or removes them when they are
-- already showing. Returns true when lines were added.
function AP.ToggleTest()
    if AP.HasTestLines() then
        for i = #AP.lines, 1, -1 do
            if AP.lines[i].test then table.remove(AP.lines, i) end
        end
        EnsureTicker()
        AP.Display.Refresh()
        Print("test lines cleared.")
        return false
    end
    AP.AddPlacement(1259659, { test = true })
    AP.AddPlacement(1240019, { test = true, chargesLeft = 28, testCarried = 3 })
    AP.AddPlacement(1240225, { test = true, chargesLeft = 61, testCarried = 0 })
    Print("showing test lines. Type /nkfeast test again to clear them.")
    return true
end

--------------------------------------------------------------------------
-- Saved variables, lock and position
-- NyxKnacksFeastCharDB (per character) holds locked, position, textSize,
-- font, showIcons and iconSize.
--------------------------------------------------------------------------

-- Values given to settings that are missing or of the wrong type.
AP.DEFAULTS = {
    textSize = "small",
    font = "Friz Quadrata",
    showIcons = true,
    iconSize = "small",
}

-- Creates the saved-variable table and fills in missing fields. A size
-- that is not small, medium or large is set back to small.
function AP.InitDB()
    if type(NyxKnacksFeastCharDB) ~= "table" then NyxKnacksFeastCharDB = {} end
    local db = NyxKnacksFeastCharDB
    if db.locked == nil then db.locked = true end
    if type(db.textSize) ~= "string" or not AP.Display.SIZES[db.textSize] then db.textSize = AP.DEFAULTS.textSize end
    if type(db.iconSize) ~= "string" or not AP.Display.SIZES[db.iconSize] then db.iconSize = AP.DEFAULTS.iconSize end
    if type(db.showIcons) ~= "boolean" then db.showIcons = AP.DEFAULTS.showIcons end
    if type(db.font) ~= "string" or db.font == "" then db.font = AP.DEFAULTS.font end
    AP.db = db
end

--------------------------------------------------------------------------
-- Appearance
-- Each setter saves one setting, applies it to the list and the tab's
-- sample line at once, and returns true when the value was accepted.
--------------------------------------------------------------------------

-- Applies the saved appearance to the list and to the tab, once Tab.lua
-- has set AP.RefreshAppearanceTab.
function AP.ApplyAppearance()
    AP.Display.ApplyAppearance()
    AP.Display.Refresh()
    if type(AP.RefreshAppearanceTab) == "function" then
        AP.RefreshAppearanceTab()
    end
end

-- Sets the text size: "small", "medium" or "large".
function AP.SetTextSize(size)
    if type(size) ~= "string" or not AP.Display.SIZES[size] then return false end
    if not AP.db then AP.InitDB() end
    AP.db.textSize = size
    AP.ApplyAppearance()
    return true
end

-- Sets the side icon size: "small", "medium" or "large".
function AP.SetIconSize(size)
    if type(size) ~= "string" or not AP.Display.SIZES[size] then return false end
    if not AP.db then AP.InitDB() end
    AP.db.iconSize = size
    AP.ApplyAppearance()
    return true
end

-- Shows or hides the icons on both sides of every line.
function AP.SetShowIcons(show)
    if not AP.db then AP.InitDB() end
    AP.db.showIcons = show and true or false
    AP.ApplyAppearance()
    return true
end

-- Sets the font by its name in AP.Display.ListFonts(). Returns false for a
-- name that is not in the list.
function AP.SetFont(name)
    if type(name) ~= "string" then return false end
    for _, f in ipairs(AP.Display.ListFonts()) do
        if f.name == name then
            if not AP.db then AP.InitDB() end
            AP.db.font = name
            AP.ApplyAppearance()
            return true
        end
    end
    return false
end

-- Returns the font in the list that a typed word picks: a list number, an
-- exact name (any capitalization), or the only name that contains the
-- word. Returns nil when none or several match.
function AP.FindFont(word)
    if type(word) ~= "string" or word == "" then return nil end
    local list = AP.Display.ListFonts()
    local n = tonumber(word)
    if n then return list[n] end
    local lower = word:lower()
    for _, f in ipairs(list) do
        if f.name:lower() == lower then return f end
    end
    local found
    for _, f in ipairs(list) do
        if f.name:lower():find(lower, 1, true) then
            if found then return nil end
            found = f
        end
    end
    return found
end

-- Locks or unlocks the list. While unlocked it is shown with a shaded
-- background and can be dragged.
function AP.SetLocked(locked)
    if not AP.db then AP.InitDB() end
    AP.db.locked = locked and true or false
    AP.Display.Refresh()
end

-- Leaves edit mode when the NyxKnacks window closes: locks the list and
-- removes the sample lines. Real lines stay.
NK:OnEditEnd(function()
    if AP.disabled or not AP.db then return end
    if not AP.db.locked then AP.SetLocked(true) end
    if AP.HasTestLines() then AP.ToggleTest() end
end)

-- Clears the saved position and moves the list to the default position.
function AP.ResetPosition()
    if not AP.db then AP.InitDB() end
    AP.db.position = nil
    AP.Display.ApplyPosition()
    Print("the list is back in its default position.")
end

-- Asks for confirmation before resetting the position.
function AP.ConfirmReset()
    if type(StaticPopupDialogs) ~= "table" or type(StaticPopup_Show) ~= "function" then
        Print("the confirmation window is not available, so the position was not changed.")
        return
    end
    StaticPopupDialogs["NYXKNACKS_FEAST_RESET_CONFIRM"] = StaticPopupDialogs["NYXKNACKS_FEAST_RESET_CONFIRM"] or {
        text = "Move the Feast and Cauldron Timer list back to its default position?",
        button1 = YES or "Yes",
        button2 = NO or "No",
        OnAccept = function() AP.ResetPosition() end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
    StaticPopup_Show("NYXKNACKS_FEAST_RESET_CONFIRM")
end

--------------------------------------------------------------------------
-- Mouse probe
-- Prints what is under the mouse cursor so the user can check whether a
-- piece of the game's interface is a frame addons can read. Every call on
-- a frame is wrapped in pcall, because forbidden frames raise errors.
--------------------------------------------------------------------------

-- Calls frame[method](frame) inside pcall and returns the result or nil.
local function SafeCall(frame, method)
    local ok, fn = pcall(function() return frame[method] end)
    if not ok or type(fn) ~= "function" then return nil end
    local ok2, result = pcall(fn, frame)
    if ok2 then return result end
    return nil
end

-- Returns a frame's name, or "(unnamed)".
local function FrameName(frame)
    local name = SafeCall(frame, "GetName")
    if type(name) == "string" and not IsSecret(name) and name ~= "" then return name end
    return "(unnamed)"
end

-- Returns a list of the frames under the mouse, top first.
local function MouseFrames()
    if type(GetMouseFoci) == "function" then
        local ok, foci = pcall(GetMouseFoci)
        if ok and type(foci) == "table" then return foci end
    end
    if type(GetMouseFocus) == "function" then
        local ok, focus = pcall(GetMouseFocus)
        if ok and focus then return { focus } end
    end
    return {}
end

-- Prints a description of each frame under the mouse: name, object type,
-- whether it is forbidden, protected or part of a nameplate, and the
-- names of its parents up to the top. Returns how many were described.
function AP.Probe()
    local foci = MouseFrames()
    local count = 0
    for _ in ipairs(foci) do count = count + 1 end
    if count == 0 then
        Print("probe: nothing under the mouse. The game world and the 3D scene count as nothing.")
        return 0
    end
    for i, frame in ipairs(foci) do
        local forbidden = SafeCall(frame, "IsForbidden") == true
        local protected = SafeCall(frame, "IsProtected") == true
        local objType = SafeCall(frame, "GetObjectType")
        if type(objType) ~= "string" then objType = "unknown" end

        local chain = {}
        local nameplate = false
        local current = frame
        for _ = 1, 25 do
            local name = FrameName(current)
            if name:lower():find("nameplate", 1, true) then nameplate = true end
            if current ~= frame then chain[#chain + 1] = name end
            local parent = SafeCall(current, "GetParent")
            if not parent then break end
            current = parent
        end

        Print(("probe %d: %s, type %s, forbidden %s, protected %s, nameplate %s"):format(
            i, FrameName(frame), objType,
            forbidden and "yes" or "no", protected and "yes" or "no", nameplate and "yes" or "no"))
        if #chain > 0 then
            print("  parents: " .. table.concat(chain, " > "))
        else
            print("  parents: none")
        end
    end
    return count
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_REGEN_DISABLED")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
frame:RegisterEvent("CHAT_MSG_LOOT")
frame:RegisterEvent("BAG_UPDATE_DELAYED")
frame:RegisterEvent("MODIFIER_STATE_CHANGED")
frame:RegisterEvent("GET_ITEM_INFO_RECEIVED")

-- Sends each event to its handler. On this addon's ADDON_LOADED, a module
-- turned off in /knacks unregisters every event and builds nothing, so it
-- does nothing until the next reload. The spell cast and loot handlers run
-- inside pcall, so a restricted value in their arguments never raises an
-- error. PLAYER_ENTERING_WORLD reads the appearance again, because other
-- addons can register their fonts after this one loads, and asks the game
-- again which placement spells it hides. Both ADDON_LOADED and
-- PLAYER_ENTERING_WORLD look up the use spells of the repair and buff
-- pause items, and GET_ITEM_INFO_RECEIVED looks up any still missing.
frame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local name = ...
        if name == ADDON_NAME then
            AP.InitDB()
            if not NK:IsEnabled("feast") then
                AP.disabled = true
                self:UnregisterAllEvents()
                return
            end
            AP.ResolveItemPlacements()
            AP.Display.ApplyAppearance()
            AP.Display.Build()
            AP.Display.ApplyPosition()
            AP.Display.Refresh()
        end
    elseif event == "PLAYER_ENTERING_WORLD" then
        AP.ResolveItemPlacements()
        AP.Display.ApplyAppearance()
        AP.CheckCastSecrecy()
        local ok, inCombat = pcall(InCombatLockdown)
        AP.SetCombat(ok and inCombat == true)
    elseif event == "MODIFIER_STATE_CHANGED" then
        AP.Display.UpdateMouse()
    elseif event == "PLAYER_REGEN_DISABLED" then
        AP.SetCombat(true)
    elseif event == "PLAYER_REGEN_ENABLED" then
        AP.SetCombat(false)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        pcall(AP.HandleSpellcast, ...)
    elseif event == "CHAT_MSG_LOOT" then
        pcall(AP.HandleLoot, ...)
    elseif event == "BAG_UPDATE_DELAYED" then
        AP.RefreshCarried()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        -- Unregisters the event when every item's use spell is known.
        if AP.ResolveItemPlacements() == 0 then
            self:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
        end
    end
end)

--------------------------------------------------------------------------
-- Slash commands
-- /nkfeast with nothing after it opens the NyxKnacks window on the Feast
-- and Cauldron Timer tab. The words after it run the other commands.
--------------------------------------------------------------------------

-- Prints the command list.
local function PrintHelp()
    Print("commands (/nkfeast):")
    print("  /nkfeast: open the Feast and Cauldron Timer tab")
    print("  /nkfeast unlock: unlock the list so it can be dragged")
    print("  /nkfeast lock: lock the list in place")
    print("  /nkfeast test: show sample lines, or clear them")
    print("  /nkfeast reset: move the list back to its default position (asks first)")
    print("  /nkfeast size small, medium or large: set the text size")
    print("  /nkfeast font: list the fonts; /nkfeast font <number or name>: use one")
    print("  /nkfeast icons on or off: show or hide the icons beside each line")
    print("  /nkfeast iconsize small, medium or large: set the icon size")
    print("  /nkfeast probe: describe what is under the mouse")
    print("  /nkfeast help: show this list")
end

-- Returns the label of a size key, for example "Medium".
local function SizeLabel(size)
    local s = AP.Display.SIZES[size]
    return s and s.label or tostring(size)
end

-- Prints the numbered font list with the font in use marked.
local function PrintFonts()
    local current = AP.Display.look.fontName
    Print("fonts (type /nkfeast font and a number or name):")
    for i, f in ipairs(AP.Display.ListFonts()) do
        local mark = (f.name == current) and "  (in use)" or ""
        print(("  %d. %s%s"):format(i, f.name, mark))
    end
end

-- Runs /nkfeast size and /nkfeast iconsize. setter is AP.SetTextSize or
-- AP.SetIconSize; what names the setting in the reply.
local function SizeCommand(word, setter, what, cmd)
    if setter(word) then
        Print(("%s: %s."):format(what, SizeLabel(word)))
    else
        Print(("type /nkfeast %s small, /nkfeast %s medium or /nkfeast %s large."):format(cmd, cmd, cmd))
    end
end

-- Prints the one-line hint for the current lock state.
local function PrintLockHint()
    if AP.db.locked then
        Print("locked. Hold Shift and drag the list to move it, or type /nkfeast unlock. /nkfeast help lists all commands.")
    else
        Print("unlocked. Drag the list to move it, then type /nkfeast lock. /nkfeast help lists all commands.")
    end
end

SLASH_NYXKNACKS_FEAST1 = "/nkfeast"

SlashCmdList["NYXKNACKS_FEAST"] = function(msg)
    if AP.disabled then
        print(TURNED_OFF)
        return
    end
    if not AP.db then AP.InitDB() end
    msg = strtrim(msg or "")
    local cmd = (msg:match("^(%S*)") or ""):lower()
    local rest = strtrim(msg:match("^%S*%s*(.*)$") or "")
    local word = rest:lower()

    if cmd == "" then
        NK:OpenTab("feast")
    elseif cmd == "unlock" then
        AP.SetLocked(false)
        PrintLockHint()
    elseif cmd == "lock" then
        AP.SetLocked(true)
        PrintLockHint()
    elseif cmd == "test" then
        AP.ToggleTest()
    elseif cmd == "reset" then
        AP.ConfirmReset()
    elseif cmd == "size" then
        SizeCommand(word, AP.SetTextSize, "text size", "size")
    elseif cmd == "iconsize" then
        SizeCommand(word, AP.SetIconSize, "icon size", "iconsize")
    elseif cmd == "icons" then
        if word == "on" or word == "off" then
            AP.SetShowIcons(word == "on")
            Print("icons " .. word .. ".")
        else
            Print("type /nkfeast icons on or /nkfeast icons off.")
        end
    elseif cmd == "font" then
        if rest == "" then
            PrintFonts()
        else
            local f = AP.FindFont(rest)
            if f and AP.SetFont(f.name) then
                Print("font: " .. f.name .. ".")
            else
                Print("no single font matches \"" .. rest .. "\". Type /nkfeast font for the list.")
            end
        end
    elseif cmd == "probe" then
        AP.Probe()
    else
        PrintHelp()
    end
end
