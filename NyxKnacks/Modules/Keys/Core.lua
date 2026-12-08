-- NyxKnacks/Modules/Keys/Core.lua
-- Last updated: November 15, 2026 9:20pm Pacific
--
-- Key Advisor: reads the keystones in the party and suggests one. Each
-- key gets points from three things: score (members who would beat their
-- best run), gear (members whose item level is under what the key gives)
-- and crests (members who still need the crest the key gives). Party keys
-- and item levels come from LibOpenRaid when another addon provides it;
-- the player's own always come from the game. Crest needs come from Crest
-- Quest for the player and, for party members, from their own NyxKnacks
-- over addon messages. The page lives in Tab.lua.

local ADDON_NAME, NK = ...
local KA = NK:Module("keys")

local LIB_NAME = "LibOpenRaid-1.0"

-- Units checked for party members, in display order.
local UNITS = { "player", "party1", "party2", "party3", "party4" }

--------------------------------------------------------------------------
-- Reading game values
-- Some game values can be secret (readable only by the game's own code).
-- Every value read from the game passes through KA.Readable before use.
--------------------------------------------------------------------------

-- Returns value when it is not secret and has the expected Lua type,
-- otherwise nil.
function KA.Readable(value, expected)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, value)
        if not ok or secret then return nil end
    end
    if type(value) ~= expected then return nil end
    return value
end
local Readable = KA.Readable

-- Calls api[fnName](...) safely and returns its first result when it is
-- a readable number, otherwise nil.
local function CallNumber(api, fnName, ...)
    if type(api) ~= "table" or type(api[fnName]) ~= "function" then return nil end
    local ok, value = pcall(api[fnName], ...)
    if not ok then return nil end
    return Readable(value, "number")
end

-- Returns the realm-free part of a "Name-Realm" string.
local function StripRealm(name)
    return (name:match("^([^%-]+)")) or name
end

-- Returns the unit's full name ("Name-Realm" for another realm) and its
-- short name, either of which can be nil when it cannot be read.
local function UnitNames(unit)
    local full, short
    if type(GetUnitName) == "function" then
        local ok, n = pcall(GetUnitName, unit, true)
        if ok then full = Readable(n, "string") end
    end
    if type(UnitName) == "function" then
        local ok, n = pcall(UnitName, unit)
        if ok then short = Readable(n, "string") end
    end
    if short then short = StripRealm(short) elseif full then short = StripRealm(full) end
    return full or short, short
end

-- Returns true when the unit exists.
local function UnitPresent(unit)
    if type(UnitExists) ~= "function" then return unit == "player" end
    local ok, exists = pcall(UnitExists, unit)
    return ok and Readable(exists, "boolean") == true
end

-- Returns the player's class ID, or nil.
local function PlayerClassID()
    if type(UnitClass) ~= "function" then return nil end
    local ok, _, _, classID = pcall(UnitClass, "player")
    if not ok then return nil end
    return Readable(classID, "number")
end

--------------------------------------------------------------------------
-- Dungeons
-- C_ChallengeMode.GetMapUIInfo(challengeMapID) returns the dungeon name,
-- its ID, its time limit in seconds and its texture.
--------------------------------------------------------------------------

-- Returns the dungeon name and time limit for a challenge map ID, or nil
-- when the game does not know the ID.
function KA.DungeonInfo(mapID)
    if type(mapID) ~= "number" then return nil end
    if type(C_ChallengeMode) ~= "table" or type(C_ChallengeMode.GetMapUIInfo) ~= "function" then return nil end
    local ok, name, _, timeLimit = pcall(C_ChallengeMode.GetMapUIInfo, mapID)
    if not ok then return nil end
    name = Readable(name, "string")
    if not name or name == "" then return nil end
    return name, Readable(timeLimit, "number")
end

--------------------------------------------------------------------------
-- LibOpenRaid
-- LibOpenRaid shares keystones between party members who have it. It is
-- not part of NyxKnacks: it ships inside Details! and other addons.
-- Field names differ between library versions, so the dungeon is read
-- from challengeMapID, mythicPlusMapID or mapID, whichever the game
-- recognises as a dungeon first.
--------------------------------------------------------------------------

-- Returns the LibOpenRaid table, or nil when no loaded addon provides it.
function KA.GetLib()
    if LibStub == nil then return nil end
    local ok, lib = pcall(LibStub, LIB_NAME, true)
    if ok and type(lib) == "table" then return lib end
    return nil
end

-- Field names that can hold the dungeon in a LibOpenRaid keystone entry,
-- in the order they are tried.
local MAP_FIELDS = { "challengeMapID", "mythicPlusMapID", "mapID" }

-- Returns the challenge map ID from a LibOpenRaid keystone entry, or nil.
-- A field is used only when the game recognises it as a dungeon. When the
-- dungeon list cannot be read at all, the first positive challengeMapID or
-- mythicPlusMapID is used instead.
local function MapIDFromInfo(info)
    for _, field in ipairs(MAP_FIELDS) do
        local id = Readable(info[field], "number")
        if id and id > 0 and KA.DungeonInfo(id) then return id end
    end
    if type(C_ChallengeMode) ~= "table" or type(C_ChallengeMode.GetMapUIInfo) ~= "function" then
        for i = 1, 2 do
            local id = Readable(info[MAP_FIELDS[i]], "number")
            if id and id > 0 then return id end
        end
    end
    return nil
end

-- Asks party members' LibOpenRaid for their keystones. Returns true when
-- the request was sent.
function KA.RequestPartyKeys()
    local lib = KA.GetLib()
    if not lib or type(lib.RequestKeystoneDataFromParty) ~= "function" then return false end
    local ok = pcall(lib.RequestKeystoneDataFromParty)
    return ok
end

-- Called by LibOpenRaid when a keystone in the group changes.
function KA.OnKeystoneUpdate()
    KA.NotifyChanged()
end

-- Registers for LibOpenRaid's keystone updates once, when the library is
-- loaded.
function KA.RegisterLibCallback()
    if KA.libCallbackRegistered then return end
    local lib = KA.GetLib()
    if not lib or type(lib.RegisterCallback) ~= "function" then return end
    local ok = pcall(lib.RegisterCallback, KA, "KeystoneUpdate", "OnKeystoneUpdate")
    if ok then KA.libCallbackRegistered = true end
end

--------------------------------------------------------------------------
-- Collecting keys and members
-- A key is { owner, unit, classID, mapID, level, dungeon, timeLimit }.
-- A member is { unit, name, runs, known }, where runs is a list of
-- { challengeModeID, bestRunLevel, finishedSuccess } and known is false
-- when the member's best runs could not be read.
--------------------------------------------------------------------------

-- Returns a lookup from party member name (full and short) to unit.
local function PartyNameLookup()
    local lookup = {}
    for i = 2, #UNITS do
        local unit = UNITS[i]
        if UnitPresent(unit) then
            local full, short = UnitNames(unit)
            if full then lookup[full] = unit end
            if short and not lookup[short] then lookup[short] = unit end
        end
    end
    return lookup
end

-- Returns the position of unit in UNITS, so keys can be sorted in party
-- order.
local function UnitOrder(unit)
    for i, u in ipairs(UNITS) do
        if u == unit then return i end
    end
    return #UNITS + 1
end

-- Returns what a key of a level gives, from Crest Quest's season data:
-- { crest = track name, lootIlvl, vaultIlvl }, or nil when Crest Quest or
-- its keystone ladder is not there or the level is under the ladder.
function KA.KeyRewards(level)
    local AU = NK.modules and NK.modules.crest or nil
    if type(AU) ~= "table" or type(AU.KeystoneFor) ~= "function" or type(level) ~= "number" then return nil end
    local ok, line = pcall(AU.KeystoneFor, level)
    if not ok or type(line) ~= "table" then return nil end
    local rewards = { crest = line.crest }
    local okLoot, loot = pcall(AU.LootIlvl, line.loot)
    if okLoot and type(loot) == "number" then rewards.lootIlvl = loot end
    local okVault, vault = pcall(AU.LootIlvl, line.vault)
    if okVault and type(vault) == "number" then rewards.vaultIlvl = vault end
    return rewards
end

-- Fills in the dungeon name, time limit and rewards of a key.
local function AddDungeon(key)
    local name, timeLimit = KA.DungeonInfo(key.mapID)
    key.dungeon = name or ("Dungeon " .. tostring(key.mapID))
    key.timeLimit = timeLimit
    key.rewards = KA.KeyRewards(key.level)
    return key
end

-- Returns the list of keys in the party and whether LibOpenRaid is
-- available. The player's own key comes from C_MythicPlus; the other
-- members' keys come from LibOpenRaid and only for current party members.
function KA.CollectKeys()
    local keys = {}

    local mapID = CallNumber(C_MythicPlus, "GetOwnedKeystoneChallengeMapID")
    local level = CallNumber(C_MythicPlus, "GetOwnedKeystoneLevel")
    if mapID and level and mapID > 0 and level > 0 then
        local _, short = UnitNames("player")
        keys[#keys + 1] = AddDungeon({
            owner = short or "You", unit = "player", classID = PlayerClassID(),
            mapID = mapID, level = level,
        })
    end

    local lib = KA.GetLib()
    if not lib then return keys, false end
    if type(lib.GetAllKeystonesInfo) ~= "function" then return keys, true end

    local ok, all = pcall(lib.GetAllKeystonesInfo)
    if ok and type(all) == "table" then
        local lookup = PartyNameLookup()
        for name, info in pairs(all) do
            name = Readable(name, "string")
            if name and type(info) == "table" then
                local unit = lookup[name] or lookup[StripRealm(name)]
                local keyLevel = Readable(info.level, "number")
                local keyMap = MapIDFromInfo(info)
                if unit and keyLevel and keyLevel > 0 and keyMap then
                    keys[#keys + 1] = AddDungeon({
                        owner = StripRealm(name), unit = unit, classID = Readable(info.classID, "number"),
                        mapID = keyMap, level = keyLevel,
                    })
                end
            end
        end
    end

    table.sort(keys, function(a, b) return UnitOrder(a.unit) < UnitOrder(b.unit) end)
    return keys, true
end

-- Returns a member's best runs as a clean list, and whether the game
-- returned a rating summary for the unit at all.
local function ReadRuns(unit)
    local runs = {}
    if type(C_PlayerInfo) ~= "table" or type(C_PlayerInfo.GetPlayerMythicPlusRatingSummary) ~= "function" then
        return runs, false
    end
    local ok, summary = pcall(C_PlayerInfo.GetPlayerMythicPlusRatingSummary, unit)
    if not ok or type(summary) ~= "table" then return runs, false end
    if type(summary.runs) ~= "table" then return runs, true end
    for _, run in ipairs(summary.runs) do
        if type(run) == "table" then
            local id = Readable(run.challengeModeID, "number")
            local best = Readable(run.bestRunLevel, "number")
            local timed = Readable(run.finishedSuccess, "boolean")
            if id and best then
                runs[#runs + 1] = { challengeModeID = id, bestRunLevel = best, finishedSuccess = timed == true }
            end
        end
    end
    return runs, true
end

--------------------------------------------------------------------------
-- Gear and crests
-- A member's item level is a number or nil (not known). A member's crest
-- needs are a table of [track name] = true, empty when they need none,
-- or nil when not known. The player's own come from the game and Crest
-- Quest. A party member's item level comes from LibOpenRaid; their crest
-- needs arrive from their own NyxKnacks (see "Sharing crest needs").
--------------------------------------------------------------------------

-- Returns the player's equipped item level, or nil.
function KA.OwnItemLevel()
    if type(GetAverageItemLevel) ~= "function" then return nil end
    local ok, overall, equipped = pcall(GetAverageItemLevel)
    if not ok then return nil end
    return Readable(equipped, "number") or Readable(overall, "number")
end

-- Returns a lookup of item levels LibOpenRaid knows, by character name
-- (as the library gives it and without its realm). Empty without the
-- library.
function KA.LibItemLevels()
    local levels = {}
    local lib = KA.GetLib()
    if not lib or type(lib.GetAllUnitsGear) ~= "function" then return levels end
    local ok, all = pcall(lib.GetAllUnitsGear)
    if not ok or type(all) ~= "table" then return levels end
    for name, gear in pairs(all) do
        name = Readable(name, "string")
        if name and type(gear) == "table" then
            local ilvl = Readable(gear.ilevel, "number")
            if ilvl and ilvl > 0 then
                levels[name] = ilvl
                local short = StripRealm(name)
                if not levels[short] then levels[short] = ilvl end
            end
        end
    end
    return levels
end

-- How long the player's own crest needs are kept before Crest Quest is
-- read again, in seconds. Reading it scans every equipped item.
local OWN_NEEDS_SECONDS = 20

-- Returns the time in seconds, for the caches and the send throttle.
local function Now()
    if type(GetTime) == "function" then
        local ok, t = pcall(GetTime)
        if ok and type(t) == "number" then return t end
    end
    return 0
end

-- Returns the crest tracks the player still needs crests for and can
-- still earn this week, as [track] = true, from Crest Quest. Returns nil
-- when Crest Quest is not there or cannot say.
function KA.OwnCrestNeeds()
    local now = Now()
    if KA.ownNeeds ~= nil and KA.ownNeedsAt and now - KA.ownNeedsAt < OWN_NEEDS_SECONDS then
        return KA.ownNeeds or nil
    end
    local needs = false
    local AU = NK.modules and NK.modules.crest or nil
    if type(AU) == "table" and type(AU.BuildLiveState) == "function" then
        local ok, state = pcall(AU.BuildLiveState)
        if ok and type(state) == "table" and type(state.rows) == "table" then
            needs = {}
            if state.available then
                for _, row in ipairs(state.rows) do
                    if type(row.still) == "number" and row.still > 0 and (row.canEarn == nil or row.canEarn > 0) then
                        needs[row.track] = true
                    end
                end
            end
        end
    end
    KA.ownNeeds, KA.ownNeedsAt = needs, now
    return needs or nil
end

-- Returns the list of group members (the player and party1 to party4 that
-- exist) with their best runs, item level and crest needs.
function KA.CollectMembers()
    local members = {}
    local libLevels = KA.LibItemLevels()
    for _, unit in ipairs(UNITS) do
        if UnitPresent(unit) then
            local full, short = UnitNames(unit)
            local runs, known = ReadRuns(unit)
            local m = { unit = unit, name = short or unit, runs = runs, known = known }
            if unit == "player" then
                m.ilvl = KA.OwnItemLevel()
                m.crests = KA.OwnCrestNeeds()
            else
                m.ilvl = (full and libLevels[full]) or (short and libLevels[short]) or nil
                m.crests = KA.PartyCrestNeeds(full, short)
            end
            members[#members + 1] = m
        end
    end
    return members
end

--------------------------------------------------------------------------
-- Sharing crest needs
-- The game shows an addon only the player's own crests, so each NyxKnacks
-- tells the party which crest tracks its player still needs, over addon
-- messages. "N:" followed by track names with commas is a list of needs
-- ("N:" alone means none); "Q" asks everyone to send theirs. Needs are
-- kept by sender name for the session.
--------------------------------------------------------------------------

KA.COMM_PREFIX = "NyxKeys"
-- The least time between two sends of the player's needs, in seconds.
local SEND_GAP_SECONDS = 5
KA.partyNeeds = {}

-- Returns the needs message for a table of [track] = true, tracks in the
-- season's order.
function KA.EncodeNeeds(needs)
    local names = {}
    for track in pairs(needs or {}) do
        if type(track) == "string" and not track:find("[,:]") then names[#names + 1] = track end
    end
    table.sort(names)
    return "N:" .. table.concat(names, ",")
end

-- Returns the table of needs in a needs message, or nil when text is not
-- one.
function KA.DecodeNeeds(text)
    if type(text) ~= "string" or text:sub(1, 2) ~= "N:" then return nil end
    local needs = {}
    for track in text:sub(3):gmatch("[^,]+") do
        if #track <= 24 then needs[track] = true end
    end
    return needs
end

-- Returns what a party member said they need, by full or short name, or
-- nil when they have said nothing.
function KA.PartyCrestNeeds(full, short)
    return (full and KA.partyNeeds[full]) or (short and KA.partyNeeds[short]) or nil
end

-- Sends one addon message to the party inside pcall. Returns true when
-- the game took it.
local function SendComm(text)
    if type(C_ChatInfo) ~= "table" or type(C_ChatInfo.SendAddonMessage) ~= "function" then return false end
    if type(IsInGroup) ~= "function" then return false end
    local okGroup, inGroup = pcall(IsInGroup)
    if not okGroup or inGroup ~= true then return false end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, KA.COMM_PREFIX, text, "PARTY")
    return ok and result ~= false
end

-- Tells the party the player's crest needs, at most once every
-- SEND_GAP_SECONDS unless force is true. Nothing is sent when Crest Quest
-- cannot say what is needed.
function KA.ShareNeeds(force)
    local now = Now()
    if not force and KA.lastShareAt and now - KA.lastShareAt < SEND_GAP_SECONDS then return false end
    local needs = KA.OwnCrestNeeds()
    if not needs then return false end
    KA.lastShareAt = now
    return SendComm(KA.EncodeNeeds(needs))
end

-- Asks the party's NyxKnacks for their crest needs and sends the
-- player's own.
function KA.RequestNeeds()
    SendComm("Q")
    KA.ShareNeeds(true)
end

-- Handles an addon message from the party: stores a needs list under the
-- sender's full and short name, and answers a question with the player's
-- own needs.
function KA.OnComm(prefix, text, channel, sender)
    if prefix ~= KA.COMM_PREFIX then return end
    text, sender = Readable(text, "string"), Readable(sender, "string")
    if not text or not sender then return end
    if text == "Q" then
        KA.ShareNeeds(false)
        return
    end
    local needs = KA.DecodeNeeds(text)
    if not needs then return end
    KA.partyNeeds[sender] = needs
    KA.partyNeeds[StripRealm(sender)] = needs
    KA.NotifyChanged()
end

-- Registers the addon message prefix once.
function KA.RegisterComm()
    if KA.commRegistered then return end
    if type(C_ChatInfo) ~= "table" or type(C_ChatInfo.RegisterAddonMessagePrefix) ~= "function" then return end
    local ok = pcall(C_ChatInfo.RegisterAddonMessagePrefix, KA.COMM_PREFIX)
    if ok then KA.commRegistered = true end
end

--------------------------------------------------------------------------
-- Ranking
-- Pure functions: they read only their arguments, so the tests can run
-- them without the game. Each member can give a key up to three points:
--   score:  the key's level is above their best for that dungeon. A timed
--           best counts at its level, an untimed best one level lower,
--           and no run counts as 0.
--   gear:   their item level is under the item level of the key's
--           end-of-run loot or its Great Vault choice.
--   crests: the key gives a crest they still need.
-- A member whose item level or crest needs are not known gives no gear
-- or crest point.
--------------------------------------------------------------------------

-- Returns the member's best level for a dungeon, for comparison.
function KA.BestFor(member, mapID)
    local best = 0
    for _, run in ipairs(member.runs or {}) do
        if run.challengeModeID == mapID and type(run.bestRunLevel) == "number" then
            local level = run.finishedSuccess and run.bestRunLevel or (run.bestRunLevel - 1)
            if level > best then best = level end
        end
    end
    return best
end

-- Returns true when the key could give the member a gear upgrade.
function KA.GearGain(key, member)
    local r = key.rewards
    if type(r) ~= "table" or type(member.ilvl) ~= "number" then return false end
    return (type(r.lootIlvl) == "number" and r.lootIlvl > member.ilvl)
        or (type(r.vaultIlvl) == "number" and r.vaultIlvl > member.ilvl)
end

-- Returns true when the key gives a crest the member still needs.
function KA.CrestGain(key, member)
    local r = key.rewards
    if type(r) ~= "table" or type(r.crest) ~= "string" or type(member.crests) ~= "table" then return false end
    return member.crests[r.crest] == true
end

-- Returns the entry for one key:
--   { key, total, gainers, sum, names, gear, gearNames, crests,
--     crestNames, points, gearKnown, crestsKnown }
-- gainers, gear and crests are the three sub-points (how many members
-- gain each way), points their total, sum the levels above members'
-- bests, and gearKnown and crestsKnown how many members' item level and
-- crest needs were known.
function KA.ScoreKey(key, members)
    local entry = {
        key = key, total = #members, gainers = 0, sum = 0, names = {},
        gear = 0, gearNames = {}, crests = 0, crestNames = {}, gearKnown = 0, crestsKnown = 0,
    }
    for _, m in ipairs(members) do
        local best = KA.BestFor(m, key.mapID)
        if best < key.level then
            entry.gainers = entry.gainers + 1
            entry.sum = entry.sum + (key.level - best)
            entry.names[#entry.names + 1] = m.name
        end
        if type(m.ilvl) == "number" then entry.gearKnown = entry.gearKnown + 1 end
        if type(m.crests) == "table" then entry.crestsKnown = entry.crestsKnown + 1 end
        if KA.GearGain(key, m) then
            entry.gear = entry.gear + 1
            entry.gearNames[#entry.gearNames + 1] = m.name
        end
        if KA.CrestGain(key, m) then
            entry.crests = entry.crests + 1
            entry.crestNames[#entry.crestNames + 1] = m.name
        end
    end
    entry.points = entry.gainers + entry.gear + entry.crests
    return entry
end

-- Returns "9 points (score 4, gear 3, crests 2)" for an entry.
function KA.PointsText(entry)
    return ("%d %s (score %d, gear %d, crests %d)"):format(
        entry.points, entry.points == 1 and "point" or "points", entry.gainers, entry.gear, entry.crests)
end

-- Orders two entries: most points first, then most levels above members'
-- bests, then party order.
local function BetterEntry(a, b)
    if a.points ~= b.points then return a.points > b.points end
    if a.sum ~= b.sum then return a.sum > b.sum end
    return a.index < b.index
end

-- Returns "Name's +12 Dungeon" for a key.
function KA.KeyLabel(key)
    return ("%s's +%d %s"):format(key.owner or "Someone", key.level or 0, key.dungeon or ("Dungeon " .. tostring(key.mapID)))
end

-- Returns the one-line result text for a ranking or random pick.
function KA.DescribeResult(result)
    local p = result.pick
    if result.reason == "none" or not p then
        return "No keys were found."
    end
    local gains = ("%d of %d would beat their best"):format(p.gainers, p.total)
    -- The points are named once gear or crests are known for anyone.
    local known = (p.gearKnown or 0) + (p.crestsKnown or 0) > 0 and type(p.points) == "number"
    local points = known and (" " .. KA.PointsText(p) .. ".") or ""
    if result.reason == "clear" then
        return ("Suggested key: %s. %s.%s"):format(KA.KeyLabel(p.key), gains, points)
    elseif result.reason == "single" then
        return ("Only one key was found: %s. %s.%s"):format(KA.KeyLabel(p.key), gains, points)
    elseif result.reason == "tie" then
        if known then
            return ("No clear winner, so this was picked at random from the %d keys with %d points: %s. %s.%s"):format(
                #result.tied, p.points, KA.KeyLabel(p.key), gains, points)
        end
        return ("No clear winner, so this was picked at random from the %d keys where %s: %s."):format(#result.tied, gains, KA.KeyLabel(p.key))
    end
    return ("Picked at random: %s. %s.%s"):format(KA.KeyLabel(p.key), gains, points)
end

-- Ranks keys for the members and picks one. Keys are sorted by points,
-- then by the sum of levels above members' bests. The top key is a clear
-- winner when it has more points than the second, or the same points
-- and a sum at least 2 higher; otherwise the pick is random among the
-- keys tied with the top on points. random(n) returns 1 to n and
-- defaults to math.random. Returns { ranked, pick, reason, tied, text },
-- where reason is "none", "single", "clear" or "tie".
function KA.RankKeys(keys, members, random)
    random = random or math.random
    keys, members = keys or {}, members or {}
    local ranked = {}
    for i, key in ipairs(keys) do
        local entry = KA.ScoreKey(key, members)
        entry.index = i
        ranked[#ranked + 1] = entry
    end
    table.sort(ranked, BetterEntry)

    local result = { ranked = ranked, memberCount = #members }
    if #ranked == 0 then
        result.reason = "none"
    elseif #ranked == 1 then
        result.reason, result.pick = "single", ranked[1]
    else
        local top, second = ranked[1], ranked[2]
        if top.points > second.points or (top.points == second.points and top.sum >= second.sum + 2) then
            result.reason, result.pick = "clear", top
        else
            local tied = {}
            for _, entry in ipairs(ranked) do
                if entry.points == top.points then tied[#tied + 1] = entry end
            end
            result.reason, result.tied = "tie", tied
            result.pick = tied[random(#tied)]
        end
    end
    result.text = KA.DescribeResult(result)
    return result
end

-- Picks one of the keys at random, ignoring the ranking. Returns a result
-- in the same shape as KA.RankKeys, with reason "random" (or "none").
function KA.PickRandom(keys, members, random)
    random = random or math.random
    keys, members = keys or {}, members or {}
    local result = { ranked = {}, memberCount = #members }
    if #keys == 0 then
        result.reason = "none"
    else
        result.reason = "random"
        result.pick = KA.ScoreKey(keys[random(#keys)], members)
    end
    result.text = KA.DescribeResult(result)
    return result
end

--------------------------------------------------------------------------
-- Actions
-- Used by the slash command and the tab's buttons. KA.lastResult holds
-- the most recent pick for "Tell my party" and the party report.
--------------------------------------------------------------------------

-- Runs Tab.lua's redraw hook, when the tab has set one.
function KA.NotifyChanged()
    if type(KA.onDataChanged) == "function" then
        pcall(KA.onDataChanged)
    end
end

-- Reads the keys and members, ranks the keys and returns the result.
function KA.Suggest()
    KA.ShareNeeds(false)
    KA.lastResult = KA.RankKeys(KA.CollectKeys(), KA.CollectMembers())
    KA.NotifyChanged()
    return KA.lastResult
end

-- Reads the keys and members, picks a key at random and returns the
-- result.
function KA.Random()
    KA.lastResult = KA.PickRandom(KA.CollectKeys(), KA.CollectMembers())
    KA.NotifyChanged()
    return KA.lastResult
end

-- Asks LibOpenRaid for the party's keys, then redraws the tab after a
-- short wait for the replies (at once when C_Timer is not available).
function KA.Refresh()
    KA.RequestPartyKeys()
    KA.RequestNeeds()
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(1.5, KA.NotifyChanged)
    else
        KA.NotifyChanged()
    end
end

-- Returns true when the player is in a group.
local function InGroup()
    if type(IsInGroup) ~= "function" then return false end
    local ok, inGroup = pcall(IsInGroup)
    return ok and Readable(inGroup, "boolean") == true
end

-- Returns true when the game is blocking addon chat messages (during some
-- encounters). Returns false when the check does not exist in the client.
local function ChatLocked()
    if type(C_ChatInfo) ~= "table" or type(C_ChatInfo.InChatMessagingLockdown) ~= "function" then return false end
    local ok, locked = pcall(C_ChatInfo.InChatMessagingLockdown)
    return ok and locked == true
end

-- Returns the game's chat send function: C_ChatInfo.SendChatMessage when
-- it exists, otherwise the older SendChatMessage, or nil.
local function ChatSender()
    local send = (type(C_ChatInfo) == "table" and C_ChatInfo.SendChatMessage) or SendChatMessage
    if type(send) ~= "function" then return nil end
    return send
end

-- Checks that a message can go to party chat right now. Returns the send
-- function, or prints why not and returns nil.
local function PartySender()
    if not InGroup() then
        NK.Print("You are not in a group, so there is no one to tell.")
        return nil
    end
    if ChatLocked() then
        NK.Print("Chat is locked right now, try again after combat.")
        return nil
    end
    local send = ChatSender()
    if not send then
        NK.Print("Party chat isn't available.")
        return nil
    end
    return send
end

-- Returns text made safe for chat: color codes, texture and atlas codes
-- and any other escape sequences are removed, and line breaks become
-- spaces. The game rejects chat messages that carry most escape codes.
function KA.ChatSafe(text)
    text = tostring(text or "")
    text = text:gsub("|n", " ")
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    text = text:gsub("|T.-|t", ""):gsub("|A.-|a", "")
    text = text:gsub("|", "")
    text = text:gsub("[\r\n]+", " ")
    return text
end

-- Sends one message to party chat inside pcall. Returns true when sent.
local function SendToParty(send, text)
    return (pcall(send, KA.ChatSafe(text), "PARTY"))
end

-- Sends the last result to party chat. Does nothing but print a note when
-- there is no result, the player is not in a group, or chat is locked.
-- Returns true when the message was sent.
function KA.TellParty()
    local result = KA.lastResult
    if type(result) ~= "table" or type(result.text) ~= "string" then
        NK.Print("Suggest a key first, then tell your party.")
        return false
    end
    local send = PartySender()
    if not send then return false end
    local ok = SendToParty(send, "Key Advisor: " .. result.text)
    if not ok then NK.Print("The message could not be sent.") end
    return ok
end

--------------------------------------------------------------------------
-- Party report
-- A short multi-line report for party chat: a header, one line per key
-- and the current suggestion. Lines are sent REPORT_STEP seconds apart so
-- the game's chat throttle does not drop any of them.
--------------------------------------------------------------------------

KA.REPORT_MAX_LINES = 6
local REPORT_STEP = 0.3

-- Returns the report lines for keys and members (pure: reads only its
-- arguments). result, when it has a pick, adds the suggestion as the last
-- line. With more keys than fit in KA.REPORT_MAX_LINES, the keys the
-- fewest members would beat their best on are left out; the rest keep
-- their party order. Each key's line names its points once gear or crests
-- are known for anyone. Returns an empty list when there are no keys.
function KA.BuildReport(keys, members, result)
    keys, members = keys or {}, members or {}
    local lines = {}
    if #keys == 0 then return lines end

    local suggestion
    if type(result) == "table" and result.pick and type(result.text) == "string" then
        suggestion = result.text
    end

    local entries = {}
    for i, key in ipairs(keys) do
        local entry = KA.ScoreKey(key, members)
        entry.index = i
        entries[#entries + 1] = entry
    end
    local room = KA.REPORT_MAX_LINES - 1 - (suggestion and 1 or 0)
    if #entries > room then
        table.sort(entries, BetterEntry)
        for i = #entries, room + 1, -1 do table.remove(entries, i) end
        table.sort(entries, function(a, b) return a.index < b.index end)
    end

    lines[1] = ("Key Advisor: %d %s in the group"):format(#keys, #keys == 1 and "key" or "keys")
    for _, e in ipairs(entries) do
        local k = e.key
        local detail = ("%d of %d would beat their best"):format(e.gainers, e.total)
        if e.gearKnown + e.crestsKnown > 0 then detail = KA.PointsText(e) end
        lines[#lines + 1] = ("%s: +%d %s (%s)"):format(
            k.owner or "Someone", k.level or 0, k.dungeon or ("Dungeon " .. tostring(k.mapID)), detail)
    end
    if suggestion then lines[#lines + 1] = suggestion end
    for i, line in ipairs(lines) do lines[i] = KA.ChatSafe(line) end
    return lines
end

-- Reads the keys and members and sends the report to party chat, one
-- line every REPORT_STEP seconds (all at once when C_Timer is not
-- available). Each delayed line checks the group and the chat lock again
-- before it is sent. Returns the number of lines sent or queued.
function KA.SendReport()
    local lines = KA.BuildReport(KA.CollectKeys(), KA.CollectMembers(), KA.lastResult)
    if #lines == 0 then
        NK.Print("No keys were found, so there is nothing to report.")
        return 0
    end
    local send = PartySender()
    if not send then return 0 end

    if not SendToParty(send, lines[1]) then
        NK.Print("The report could not be sent.")
        return 0
    end
    local timer = type(C_Timer) == "table" and type(C_Timer.After) == "function" and C_Timer.After or nil
    for i = 2, #lines do
        local line = lines[i]
        if timer then
            timer((i - 1) * REPORT_STEP, function()
                if not InGroup() or ChatLocked() then return end
                local later = ChatSender()
                if later then SendToParty(later, line) end
            end)
        else
            SendToParty(send, line)
        end
    end
    return #lines
end

--------------------------------------------------------------------------
-- Events
-- At load, a module that is turned off unregisters every event and stays
-- idle. When on, it redraws the tab when the group or the player's bags
-- change and when LibOpenRaid reports a new keystone.
--------------------------------------------------------------------------

local events = CreateFrame("Frame")
KA.eventFrame = events
events:RegisterEvent("ADDON_LOADED")
events:SetScript("OnEvent", function(self, event, arg1, ...)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        if not NK:IsEnabled("keys") then
            KA.active = false
            self:UnregisterAllEvents()
            return
        end
        KA.active = true
        self:UnregisterEvent("ADDON_LOADED")
        self:RegisterEvent("PLAYER_LOGIN")
        self:RegisterEvent("GROUP_ROSTER_UPDATE")
        self:RegisterEvent("BAG_UPDATE_DELAYED")
        self:RegisterEvent("CHAT_MSG_ADDON")
        KA.RegisterLibCallback()
        KA.RegisterComm()
    elseif event == "PLAYER_LOGIN" then
        -- The addon that provides LibOpenRaid can load after NyxKnacks.
        KA.RegisterLibCallback()
        KA.RegisterComm()
    elseif event == "CHAT_MSG_ADDON" then
        pcall(KA.OnComm, arg1, ...)
    else
        -- A changed group hears the player's crest needs.
        if event == "GROUP_ROSTER_UPDATE" then pcall(KA.ShareNeeds, false) end
        KA.NotifyChanged()
    end
end)

--------------------------------------------------------------------------
-- Slash commands
-- /keyadvisor or /nkkeys alone opens the tab; "pick" prints a suggestion,
-- "random" prints a random key, "report" sends the party report and
-- "help" lists the commands.
--------------------------------------------------------------------------

-- Handles /keyadvisor and /nkkeys.
function KA.HandleSlash(msg)
    if not KA.active then
        NK.Print("Key Advisor is turned off. Turn it on in /knacks, then /reload.")
        return
    end
    local word = tostring(msg or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
    if word == "" then
        NK:OpenTab("keys")
    elseif word == "pick" then
        NK.Print(KA.Suggest().text)
    elseif word == "random" then
        NK.Print(KA.Random().text)
    elseif word == "report" then
        KA.SendReport()
    else
        NK.Print("/keyadvisor opens the Key Advisor tab. /keyadvisor pick suggests a key. /keyadvisor random picks one at random. /keyadvisor report sends the key report to party chat. /nkkeys works the same way.")
    end
end

SLASH_NYXKEYADVISOR1 = "/keyadvisor"
SLASH_NYXKEYADVISOR2 = "/nkkeys"
SlashCmdList["NYXKEYADVISOR"] = function(msg) KA.HandleSlash(msg) end
