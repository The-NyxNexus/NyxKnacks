-- NyxKnacks/Modules/Crest/Core.lua
-- Last updated: November 13, 2026 11:43pm Pacific
--
-- Crest Quest: works out how many Mistcrests of each tier the character's
-- gear still needs, how many it has, how many it can still earn this week,
-- and which content gives them. Every number comes from the current season
-- in Season.lua. This file holds the math, the gear and currency reading,
-- the saved setting and the slash commands; Tab.lua draws the tab.

local ADDON_NAME, NK = ...
local AU = NK:Module("crest")

--------------------------------------------------------------------------
-- Chat output
--------------------------------------------------------------------------

local PREFIX = "|cfff6d98eCrest Quest|r: "

-- The one line every slash command prints while the module is turned off.
local TURNED_OFF = "Crest Quest is turned off. Turn it on in /knacks, then /reload."
AU.TURNED_OFF = TURNED_OFF

-- Prints one line to chat with the module's colored name in front.
local function Print(msg)
    print(PREFIX .. msg)
end

--------------------------------------------------------------------------
-- Season data
-- Season.lua fills AU.Seasons. Everything below reads the season through
-- AU.Season() at the moment it runs, so changing AU.Seasons.current takes
-- effect at once.
--------------------------------------------------------------------------

-- An empty season, used when Season.lua is missing, so nothing errors.
local EMPTY_SEASON = {
    name = "No season data", ranksPerTrack = 0, costPerRank = 0, discountedCostPerRank = 0,
    maxLevel = 90, ilvlSteps = {}, minUpgradeableIlvl = 0, trackOrder = {}, tracks = {},
    groupOrder = {}, groupNotes = {}, sources = {},
}

-- Returns the season table named by AU.Seasons.current.
function AU.Season()
    local seasons = AU.Seasons
    local season = seasons and seasons.current and seasons[seasons.current]
    if type(season) ~= "table" then return EMPTY_SEASON end
    return season
end

-- Returns the item level of a track's item at the given rank, or nil for
-- an unknown track. Rank 1 is the track's rank1Ilvl; each later rank adds
-- the matching entry of ilvlSteps.
function AU.IlvlAtRank(trackName, rank)
    local season = AU.Season()
    local track = season.tracks[trackName]
    if not track or type(track.rank1Ilvl) ~= "number" then return nil end
    local ilvl = track.rank1Ilvl
    for i = 1, (rank or 1) - 1 do
        ilvl = ilvl + (season.ilvlSteps[i] or 0)
    end
    return ilvl
end

-- Returns the item level at the top rank of a track, or nil.
function AU.TrackTopIlvl(trackName)
    return AU.IlvlAtRank(trackName, AU.Season().ranksPerTrack)
end

--------------------------------------------------------------------------
-- Gear math
-- Functions in this section work on plain values and call no game API, so
-- Tests/test-crest.lua can run them outside the game.
--------------------------------------------------------------------------

-- The 16 equipment slots that are read, with the name shown for each.
-- Shirt (4) and Tabard (18) are left out because they have no upgrade track.
AU.Slots = {
    { id = 1,  name = "Head" },
    { id = 2,  name = "Neck" },
    { id = 3,  name = "Shoulder" },
    { id = 5,  name = "Chest" },
    { id = 6,  name = "Waist" },
    { id = 7,  name = "Legs" },
    { id = 8,  name = "Feet" },
    { id = 9,  name = "Wrist" },
    { id = 10, name = "Hands" },
    { id = 11, name = "Finger 1" },
    { id = 12, name = "Finger 2" },
    { id = 13, name = "Trinket 1" },
    { id = 14, name = "Trinket 2" },
    { id = 15, name = "Back" },
    { id = 16, name = "Main Hand" },
    { id = 17, name = "Off Hand" },
}

-- Searches one tooltip line for "<TrackName> <rank>/<maxRank>", for
-- example "Champion 3/6". Returns trackName, rank, maxRank, or nil when
-- the line names no track of the current season.
function AU.ParseUpgradeLine(line)
    if type(line) ~= "string" or line == "" then return nil end
    for _, trackName in ipairs(AU.Season().trackOrder) do
        local rank, maxRank = line:match(trackName .. "%s+(%d+)%s*/%s*(%d+)")
        if rank and maxRank then
            return trackName, tonumber(rank), tonumber(maxRank)
        end
    end
    return nil
end

-- Returns the crests one item needs to reach the top rank, and true when
-- the item is still below it. Uses the discounted price when `discounted`
-- is true. Returns 0, false for an unknown track, a missing rank, or a
-- rank at or above the top.
function AU.CrestsNeededForItem(trackName, rank, discounted)
    local season = AU.Season()
    if not season.tracks[trackName] or type(rank) ~= "number" then return 0, false end
    local ranksLeft = math.max(0, season.ranksPerTrack - rank)
    local perRank = discounted and season.discountedCostPerRank or season.costPerRank
    return ranksLeft * perRank, ranksLeft > 0
end

-- Returns true when a scanned item is from an earlier season and cannot be
-- upgraded with this season's crests: its item level is below the
-- season's lowest upgradeable item level, or its upgrade line does not fit
-- the season's track (wrong number of ranks, or an item level outside the
-- track's range).
function AU.IsFromEarlierSeason(item)
    local season = AU.Season()
    local ilvl = item.currentIlvl
    if type(ilvl) == "number" and ilvl < (season.minUpgradeableIlvl or 0) then return true end
    if item.trackName and season.tracks[item.trackName] and item.rank then
        if item.maxRank and item.maxRank ~= season.ranksPerTrack then return true end
        if type(ilvl) == "number" then
            local low, high = AU.IlvlAtRank(item.trackName, 1), AU.TrackTopIlvl(item.trackName)
            if ilvl < low or ilvl > high then return true end
        end
    end
    return false
end

-- Builds a ledger from a list of scanned item records shaped like
--   { slotName, currentIlvl, trackName, rank, maxRank, inBag }
-- where every field except slotName may be nil. Items with inBag set add
-- crests but are left out of the item level averages. discountByTrack is
-- an optional table of [trackName] = true; a missing track pays full price.
function AU.AggregateLedger(scannedItems, discountByTrack)
    local season = AU.Season()
    discountByTrack = discountByTrack or {}
    local ledger = {
        perTrack = {},        -- [trackName] = { crestsNeeded, itemsBelowMax, items, discounted }
        frozen = {},          -- { slotName, currentIlvl } for each item from an earlier season
        totalCrests = 0,
        itemsScanned = 0,
        itemsUnresolved = 0,
        currentIlvlSum = 0,
        projectedIlvlSum = 0,
        ilvlSlotCount = 0,
    }

    for _, trackName in ipairs(season.trackOrder) do
        ledger.perTrack[trackName] = {
            crestsNeeded = 0,
            itemsBelowMax = 0,
            items = {}, -- { slotName, rank, ranksLeft, crests } for each item below the top rank
            discounted = discountByTrack[trackName] and true or false,
        }
    end

    for _, item in ipairs(scannedItems) do
        ledger.itemsScanned = ledger.itemsScanned + 1
        local counted = not item.inBag and type(item.currentIlvl) == "number"
        if counted then
            ledger.currentIlvlSum = ledger.currentIlvlSum + item.currentIlvl
            ledger.ilvlSlotCount = ledger.ilvlSlotCount + 1
        end
        -- The item level this item reaches once fully upgraded.
        local projected = item.currentIlvl or 0

        if AU.IsFromEarlierSeason(item) then
            ledger.frozen[#ledger.frozen + 1] = { slotName = item.slotName, currentIlvl = item.currentIlvl }
        elseif item.trackName and season.tracks[item.trackName] and item.rank then
            local t = ledger.perTrack[item.trackName]
            local crests, belowMax = AU.CrestsNeededForItem(item.trackName, item.rank, t.discounted)
            t.crestsNeeded = t.crestsNeeded + crests
            if belowMax then
                t.itemsBelowMax = t.itemsBelowMax + 1
                t.items[#t.items + 1] = {
                    slotName = item.slotName,
                    rank = item.rank,
                    ranksLeft = season.ranksPerTrack - item.rank,
                    crests = crests,
                }
            end
            ledger.totalCrests = ledger.totalCrests + crests
            projected = math.max(projected, AU.TrackTopIlvl(item.trackName) or 0)
        else
            ledger.itemsUnresolved = ledger.itemsUnresolved + 1
        end

        if counted then
            ledger.projectedIlvlSum = ledger.projectedIlvlSum + projected
        end
    end

    return ledger
end

-- Returns the current average item level and the average once every item
-- is fully upgraded. Returns nil, nil when no item level is known.
function AU.ComputeAverageIlvls(ledger)
    if not ledger or not ledger.ilvlSlotCount or ledger.ilvlSlotCount <= 0 then
        return nil, nil
    end
    return ledger.currentIlvlSum / ledger.ilvlSlotCount, ledger.projectedIlvlSum / ledger.ilvlSlotCount
end

-- Decides whether the crest numbers can be shown. They cannot while the
-- character is below the level cap or has no item on a track of the
-- current season. Returns true, or false plus the reason to show.
function AU.ComputeAvailability(level, maxLevel, ledger)
    if type(maxLevel) ~= "number" or maxLevel <= 0 then maxLevel = AU.Season().maxLevel or 90 end
    if type(level) ~= "number" or level < maxLevel then
        return false, ("Crest upgrades open up at level %d."):format(maxLevel)
    end
    local resolved = ledger and (ledger.itemsScanned - ledger.itemsUnresolved - #ledger.frozen) or 0
    if resolved <= 0 then
        return false, "No equipped item is on one of this season's upgrade tracks."
    end
    return true, nil
end

-- Bag scan filter. Returns true only for an item that is soulbound and on
-- a known upgrade track, so gear meant to be sold or traded is left out.
function AU.ShouldIncludeBagItem(item)
    return item ~= nil and item.isBound == true and item.trackName ~= nil
end

--------------------------------------------------------------------------
-- Crest table math
-- Turns a ledger and the currency readings into the rows of the table on
-- the tab. No game API is called here.
--------------------------------------------------------------------------

-- Returns how many more of a crest can be earned this week, from the
-- game's currency info, or nil when the game reports no cap. A capped
-- crest reports maxQuantity (the cap so far this season) and totalEarned.
function AU.CanEarnThisWeek(info)
    if type(info) ~= "table" then return nil end
    local cap, earned = info.maxQuantity, info.totalEarned
    if type(cap) == "number" and cap > 0 and type(earned) == "number" then
        return math.max(0, cap - earned)
    end
    return nil
end

-- Returns one row per track of the current season:
--   { track, crestName, icon, needed, have, still, canEarn, discounted, items }
-- currencyByTrack is a table of [trackName] = the game's currency info (or
-- nil when it cannot be read). still is never below 0.
function AU.BuildTierRows(ledger, currencyByTrack)
    local season = AU.Season()
    currencyByTrack = currencyByTrack or {}
    local rows = {}
    for _, trackName in ipairs(season.trackOrder) do
        local track = season.tracks[trackName]
        local t = ledger and ledger.perTrack[trackName]
        local info = currencyByTrack[trackName]
        local needed = t and t.crestsNeeded or 0
        local have = info and type(info.quantity) == "number" and info.quantity or nil
        rows[#rows + 1] = {
            track = trackName,
            crestName = track.crestName or (trackName .. " crest"),
            icon = info and info.iconFileID or nil,
            needed = needed,
            have = have,
            still = math.max(0, needed - (have or 0)),
            canEarn = AU.CanEarnThisWeek(info),
            discounted = t and t.discounted or false,
            items = t and t.items or {},
        }
    end
    return rows
end

-- Returns the track of the first row with something still to earn, or the
-- first track when nothing is left to earn.
function AU.DefaultTier(rows)
    for _, row in ipairs(rows) do
        if row.still > 0 then return row.track end
    end
    return rows[1] and rows[1].track or nil
end

--------------------------------------------------------------------------
-- Where to get them
-- Builds the source list for one crest tier from the season's sources.
--------------------------------------------------------------------------

-- Returns how many runs give `still` crests at `amount` each, rounded up,
-- or nil when the amount is not known.
function AU.RunsNeeded(still, amount)
    if type(amount) ~= "number" or amount <= 0 then return nil end
    return math.ceil(math.max(0, still or 0) / amount)
end

-- Returns true when a source is shown on this game version. A source with
-- minBuild is hidden until the interface version reaches it.
function AU.IsSourceShown(source, build)
    if source.minBuild and (type(build) ~= "number" or build < source.minBuild) then return false end
    return true
end

-- Returns the "gives" text for a source.
function AU.SourceAmountText(source)
    local text
    if type(source.amount) == "number" then
        text = tostring(source.amount)
    elseif source.amountText then
        text = source.amountText
    else
        return "amount not known yet"
    end
    if source.estimate then text = text .. " (estimate)" end
    return text
end

-- Returns the "you would need" text for a source, or "" when the amount is
-- not known.
function AU.SourceRunsText(source, still)
    local runs = AU.RunsNeeded(still, source.amount)
    if not runs then return "" end
    if runs == 0 then return "none needed" end
    local unit = source.unit or "runs"
    if runs == 1 then unit = ({ runs = "run", hunts = "hunt", stashes = "stash", bosses = "boss" })[unit] or unit end
    return runs .. " " .. unit
end

--------------------------------------------------------------------------
-- Keystone ladder and item levels
-- The season's keystone ladder becomes the Mythic+ timed and untimed
-- source rows, and the Reward Info tooltip in the Premade Group Finder
-- reads the same ladder. Item levels are worked out from { track, rank }.
--------------------------------------------------------------------------

-- Returns the item level for a { track, rank } pair, or nil.
function AU.LootIlvl(spec)
    if type(spec) ~= "table" then return nil end
    return AU.IlvlAtRank(spec[1], spec[2])
end

-- Returns "302 (Champion 4/6)" for a { track, rank } pair, or nil.
function AU.LootText(spec)
    local ilvl = AU.LootIlvl(spec)
    if not ilvl then return nil end
    return ("%d (%s %d/%d)"):format(ilvl, spec[1], spec[2], AU.Season().ranksPerTrack)
end

-- Returns the crests for finishing a ladder line over time, or nil.
function AU.UntimedAmount(key)
    if type(key.timed) ~= "number" then return nil end
    local penalty = AU.Season().untimedPenalty or 0
    return math.max(0, key.timed - penalty)
end

-- Returns the season's keystone ladder (empty when it has none).
function AU.Keystones()
    return AU.Season().keystones or {}
end

-- Returns the ladder line for a key level. Keys above the last line use
-- the last line. Returns nil below the first line.
function AU.KeystoneFor(level)
    local ladder = AU.Keystones()
    local found
    for _, key in ipairs(ladder) do
        if level >= key.level then found = key end
    end
    return found
end

-- Returns the name of a ladder line: "+4 keystone", and "+12 keystone and
-- higher" for the last line.
local function KeystoneName(key, isLast)
    return ("+%d keystone%s"):format(key.level, isLast and " and higher" or "")
end

-- Builds the timed and untimed source rows from the ladder. Kept until the
-- season changes.
local ladderCache = { season = nil, rows = nil }
local function LadderSources()
    local season = AU.Season()
    if ladderCache.season == season and ladderCache.rows then return ladderCache.rows end
    local timed, untimed = {}, {}
    local ladder = season.keystones or {}
    for i, key in ipairs(ladder) do
        local name = KeystoneName(key, i == #ladder)
        timed[#timed + 1] = {
            group = "Mythic+ (timed)", name = name, crest = key.crest, amount = key.timed,
            estimate = key.estimate, note = key.note, loot = key.loot, vault = key.vault, keystone = key,
        }
        untimed[#untimed + 1] = {
            group = "Mythic+ (untimed)", name = name, crest = key.crest, amount = AU.UntimedAmount(key),
            estimate = true, note = season.untimedNote, loot = key.loot, vault = key.vault, keystone = key,
        }
    end
    local rows = {}
    for _, r in ipairs(timed) do rows[#rows + 1] = r end
    for _, r in ipairs(untimed) do rows[#rows + 1] = r end
    ladderCache.season, ladderCache.rows = season, rows
    return rows
end

-- Returns every source of the season: the ladder rows, then `sources`.
function AU.AllSources()
    local list = {}
    for _, r in ipairs(LadderSources()) do list[#list + 1] = r end
    for _, r in ipairs(AU.Season().sources or {}) do list[#list + 1] = r end
    return list
end

-- Returns the source marked with finder = kind ("heroic" or "mythic"), or
-- nil.
function AU.FinderSource(kind)
    for _, source in ipairs(AU.Season().sources or {}) do
        if source.finder == kind then return source end
    end
    return nil
end

-- Returns the text lines describing a source's gear: end of run and Great
-- Vault, each nil when not known.
function AU.LootLines(source)
    local loot = source and AU.LootText(source.loot)
    local vault = source and AU.LootText(source.vault)
    return loot and ("End of run: " .. loot) or nil, vault and ("Great Vault: " .. vault) or nil
end

-- Returns the list of lines to show for one crest tier:
--   { kind = "group", text }                       a heading
--   { kind = "source", source, amountText, runsText } one source
--   { kind = "note", text }                        a gray note under a heading
-- A source whose crest tier is not known yet is listed under every tier.
-- Headings with no source for the tier are left out.
function AU.BuildSourceList(trackName, still, build)
    local season = AU.Season()
    local byGroup = {}
    for _, source in ipairs(AU.AllSources()) do
        if (source.crest == nil or source.crest == trackName) and AU.IsSourceShown(source, build) then
            byGroup[source.group] = byGroup[source.group] or {}
            table.insert(byGroup[source.group], source)
        end
    end
    local lines = {}
    for _, group in ipairs(season.groupOrder) do
        local list = byGroup[group]
        if list then
            lines[#lines + 1] = { kind = "group", text = group }
            for _, source in ipairs(list) do
                local name = source.name
                if source.crest == nil then name = name .. " (tier not known)" end
                lines[#lines + 1] = {
                    kind = "source",
                    source = source,
                    name = name,
                    amountText = AU.SourceAmountText(source),
                    runsText = AU.SourceRunsText(source, still),
                }
            end
            local note = season.groupNotes and season.groupNotes[group]
            if note then lines[#lines + 1] = { kind = "note", text = note } end
        end
    end
    return lines
end

--------------------------------------------------------------------------
-- Reading the game
-- Functions in this section call the game API. Each call is guarded and a
-- failed read comes back as nil or false instead of a guess.
--------------------------------------------------------------------------

-- Returns the game's interface version (120100 for patch 12.1), or 0.
function AU.GetInterfaceVersion()
    if not GetBuildInfo then return 0 end
    local ok, _, _, _, version = pcall(GetBuildInfo)
    if ok and type(version) == "number" then return version end
    return 0
end

-- Returns trackName, rank, maxRank from the first matching line of a
-- tooltip data table (from C_TooltipInfo), or nil.
local function TrackFromTooltipData(data)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    for _, line in ipairs(data.lines) do
        local text = line.leftText
        if type(text) == "string" and not (issecretvalue and issecretvalue(text)) then
            local trackName, rank, maxRank = AU.ParseUpgradeLine(text)
            if trackName then return trackName, rank, maxRank end
        end
    end
    return nil
end

-- Reads the upgrade line of an equipped item. Returns trackName, rank,
-- maxRank, or nil.
local function ScanSlot(slotID)
    if not (C_TooltipInfo and C_TooltipInfo.GetInventoryItem) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", slotID)
    if not ok then return nil end
    return TrackFromTooltipData(data)
end

-- Reads the upgrade line of an item in a bag slot. Returns trackName,
-- rank, maxRank, or nil.
local function ScanBagSlot(bagID, slot)
    if not (C_TooltipInfo and C_TooltipInfo.GetBagItem) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetBagItem, bagID, slot)
    if not ok then return nil end
    return TrackFromTooltipData(data)
end

-- Returns the item level of an item link including its upgrades, or nil.
local function GetItemLevelFromLink(link)
    if not link or not (C_Item and C_Item.GetDetailedItemLevelInfo) then return nil end
    local ok, actual = pcall(C_Item.GetDetailedItemLevelInfo, link)
    if ok and type(actual) == "number" and actual > 0 then return actual end
    return nil
end

-- Returns true when a track's Warband crest discount is unlocked, which is
-- when its discount achievement is completed by any character on the
-- account.
local function IsTrackDiscounted(trackName)
    local track = AU.Season().tracks[trackName]
    if not track or not track.discountAchievementID or not GetAchievementInfo then return false end
    local ok, _, _, _, completed = pcall(GetAchievementInfo, track.discountAchievementID)
    return ok and completed == true
end

-- Returns a table of [trackName] = true or false for the Warband discount.
local function BuildDiscountByTrack()
    local discountByTrack = {}
    for _, trackName in ipairs(AU.Season().trackOrder) do
        discountByTrack[trackName] = IsTrackDiscounted(trackName)
    end
    return discountByTrack
end

-- Returns the game's currency info for a track's crest, or nil. Tries each
-- of the track's currency IDs in order and uses the first one the game
-- returns info for. When none answers, searches the currency list for the
-- crest's name.
function AU.GetCrestCurrencyInfo(trackName)
    local track = AU.Season().tracks[trackName]
    if not track or not C_CurrencyInfo then return nil end
    if C_CurrencyInfo.GetCurrencyInfo then
        for _, id in ipairs(track.currencyIDs or {}) do
            local ok, info = pcall(C_CurrencyInfo.GetCurrencyInfo, id)
            if ok and type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
                return info
            end
        end
    end
    if not (C_CurrencyInfo.GetCurrencyListSize and C_CurrencyInfo.GetCurrencyListInfo) then return nil end
    local ok, size = pcall(C_CurrencyInfo.GetCurrencyListSize)
    if not ok or type(size) ~= "number" then return nil end
    for i = 1, size do
        local infoOk, info = pcall(C_CurrencyInfo.GetCurrencyListInfo, i)
        if infoOk and type(info) == "table" and info.name == track.crestName then
            return info
        end
    end
    return nil
end

-- Reads every equipped item in AU.Slots and returns the scanned records.
function AU.ScanEquipped()
    local items = {}
    for _, slot in ipairs(AU.Slots) do
        local link = GetInventoryItemLink and GetInventoryItemLink("player", slot.id)
        if link then
            local trackName, rank, maxRank = ScanSlot(slot.id)
            items[#items + 1] = {
                slotName = slot.name,
                currentIlvl = GetItemLevelFromLink(link),
                trackName = trackName,
                rank = rank,
                maxRank = maxRank,
            }
        end
    end
    return items
end

-- Reads the bags (the backpack through NUM_BAG_SLOTS, or through bag 4
-- when that is missing; not the reagent bag) and returns the records of
-- soulbound items on an upgrade track, marked inBag.
function AU.ScanBags()
    local items = {}
    if not (C_Container and C_Container.GetContainerNumSlots and C_Container.GetContainerItemInfo) then
        return items
    end
    for bagID = 0, (NUM_BAG_SLOTS or 4) do
        local okSlots, numSlots = pcall(C_Container.GetContainerNumSlots, bagID)
        if okSlots and type(numSlots) == "number" then
            for slot = 1, numSlots do
                local okInfo, info = pcall(C_Container.GetContainerItemInfo, bagID, slot)
                if okInfo and type(info) == "table" and info.hyperlink then
                    local trackName, rank, maxRank = ScanBagSlot(bagID, slot)
                    local candidate = {
                        slotName = "Bags",
                        currentIlvl = GetItemLevelFromLink(info.hyperlink),
                        trackName = trackName,
                        rank = rank,
                        maxRank = maxRank,
                        isBound = info.isBound and true or false,
                        inBag = true,
                    }
                    if AU.ShouldIncludeBagItem(candidate) then
                        items[#items + 1] = candidate
                    end
                end
            end
        end
    end
    return items
end

-- Returns the character's level (nil when it cannot be read) and the
-- level cap, using the season's maxLevel when the game reports none.
function AU.GetPlayerLevelInfo()
    local level = UnitLevel and UnitLevel("player") or nil
    local maxLevel = (GetMaxPlayerLevel and GetMaxPlayerLevel()) or AU.Season().maxLevel
    return level, maxLevel
end

-- Reads everything the tab shows and returns it as one table:
--   { ledger, rows, available, reason, build }
-- Equipped gear is always read; bag gear is added when the bag scan
-- setting is on. Nothing is cached: every call reads the game again.
function AU.BuildLiveState()
    local items = AU.ScanEquipped()
    if AU.db and AU.db.bagScanEnabled then
        for _, item in ipairs(AU.ScanBags()) do items[#items + 1] = item end
    end
    local ledger = AU.AggregateLedger(items, BuildDiscountByTrack())
    local currencyByTrack = {}
    for _, trackName in ipairs(AU.Season().trackOrder) do
        currencyByTrack[trackName] = AU.GetCrestCurrencyInfo(trackName)
    end
    local level, maxLevel = AU.GetPlayerLevelInfo()
    local available, reason = AU.ComputeAvailability(level, maxLevel, ledger)
    return {
        ledger = ledger,
        rows = AU.BuildTierRows(ledger, currencyByTrack),
        available = available,
        reason = reason,
        build = AU.GetInterfaceVersion(),
    }
end

--------------------------------------------------------------------------
-- Saved variables
-- NyxKnacksCrestCharDB is saved per character and holds the bag scan
-- setting.
--------------------------------------------------------------------------

NyxKnacksCrestCharDB = NyxKnacksCrestCharDB or nil

-- Creates the saved table when it is missing, fills in the default and
-- points AU.db at it.
local function InitDB()
    if type(NyxKnacksCrestCharDB) ~= "table" then
        NyxKnacksCrestCharDB = {}
    end
    if NyxKnacksCrestCharDB.bagScanEnabled == nil then
        NyxKnacksCrestCharDB.bagScanEnabled = false
    end
    if NyxKnacksCrestCharDB.finderInfo == nil then
        NyxKnacksCrestCharDB.finderInfo = true
    end
    AU.db = NyxKnacksCrestCharDB
end

-- Shows or hides Reward Info in the Premade Group Finder (Finder.lua sets
-- AU.onFinderChanged).
function AU.SetFinderInfo(on)
    if not AU.db then return end
    AU.db.finderInfo = on and true or false
    if AU.onFinderChanged then AU.onFinderChanged() end
end

-- Returns true when Reward Info in the Premade Group Finder is on.
function AU.FinderInfoEnabled()
    return not AU.disabled and AU.db ~= nil and AU.db.finderInfo ~= false
end

-- Turns the bag scan on or off and tells the tab to redraw.
function AU.SetBagScan(on)
    if not AU.db then return end
    AU.db.bagScanEnabled = on and true or false
    if AU.onDataChanged then AU.onDataChanged() end
end

--------------------------------------------------------------------------
-- Slash commands
-- /crestquest and /nkcrest. With nothing after them the NyxKnacks window
-- opens on the Crest Quest tab.
--------------------------------------------------------------------------

-- Returns "-" for nil and the number as text otherwise.
local function NumText(n)
    if n == nil then return "-" end
    return tostring(n)
end

-- Prints one chat line per crest tier that still needs crests, plus the
-- item level line.
local function PrintReport()
    local state = AU.BuildLiveState()
    if not state.available then
        Print(state.reason)
        return
    end
    local any = false
    for _, row in ipairs(state.rows) do
        if row.needed > 0 then
            any = true
            Print(("%s: need %d, have %s, still to earn %d, can earn this week %s."):format(
                row.crestName, row.needed, NumText(row.have), row.still, NumText(row.canEarn)))
        end
    end
    if not any then Print("nothing on your gear needs crests.") end
    local current, projected = AU.ComputeAverageIlvls(state.ledger)
    if current then
        Print(("average item level %.1f, %.1f once everything is upgraded."):format(current, projected))
    end
end

-- Prints the list of commands to chat.
local function PrintHelp()
    Print("commands:")
    print("  /crestquest: open the Crest Quest tab (/nkcrest works too)")
    print("  /crestquest report: print what each crest tier still needs to chat")
    print("  /crestquest bagscan on|off: also count soulbound gear in your bags")
    print("  /crestquest finder on|off: Reward Info in the Premade Group Finder")
    print("  /crestquest help: show this list")
end

-- Runs one slash command. The first word picks the command and the rest
-- of the text is its argument. While the module is turned off, every
-- command prints one line saying so.
local function HandleSlash(msg)
    if AU.disabled then
        print(TURNED_OFF)
        return
    end
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" then
        NK:OpenTab("crest")
    elseif cmd == "report" then
        PrintReport()
    elseif cmd == "bagscan" then
        local sub = rest:lower()
        if sub == "on" then
            AU.SetBagScan(true)
            Print("bag scan is on.")
        elseif sub == "off" then
            AU.SetBagScan(false)
            Print("bag scan is off.")
        else
            Print("bag scan is " .. (AU.db.bagScanEnabled and "on" or "off") .. ". Usage: /crestquest bagscan on|off")
        end
    elseif cmd == "finder" then
        local sub = rest:lower()
        if sub == "on" then
            AU.SetFinderInfo(true)
            Print("Reward Info in the Group Finder is on.")
        elseif sub == "off" then
            AU.SetFinderInfo(false)
            Print("Reward Info in the Group Finder is off.")
        else
            Print("Reward Info in the Group Finder is " .. (AU.FinderInfoEnabled() and "on" or "off") .. ". Usage: /crestquest finder on|off")
        end
    else
        PrintHelp()
    end
end

SLASH_NYXKNACKS_CREST1 = "/crestquest"
SLASH_NYXKNACKS_CREST2 = "/nkcrest"
SlashCmdList["NYXKNACKS_CREST"] = HandleSlash

--------------------------------------------------------------------------
-- Bootstrap
-- Sets up the saved variable when this addon finishes loading. A module
-- turned off in /knacks unregisters every event at that point. While on,
-- gear, currency and bag changes ask the tab to redraw (Tab.lua sets
-- AU.onDataChanged and redraws only while the tab is on screen).
--------------------------------------------------------------------------

local bootstrap = CreateFrame and CreateFrame("Frame") or nil
if bootstrap then
    bootstrap:RegisterEvent("ADDON_LOADED")
    bootstrap:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
    bootstrap:RegisterEvent("CURRENCY_DISPLAY_UPDATE")
    bootstrap:RegisterEvent("BAG_UPDATE_DELAYED")
    bootstrap:SetScript("OnEvent", function(_, event, loadedAddonName)
        if event == "ADDON_LOADED" then
            if loadedAddonName ~= ADDON_NAME then return end
            InitDB()
            if not NK:IsEnabled("crest") then
                AU.disabled = true
                bootstrap:UnregisterAllEvents()
            end
        elseif event == "BAG_UPDATE_DELAYED" and not (AU.db and AU.db.bagScanEnabled) then
            return
        elseif AU.onDataChanged then
            AU.onDataChanged()
        end
    end)
end
