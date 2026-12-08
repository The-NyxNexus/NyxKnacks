-- NyxKnacks/Modules/Crest/Season.lua
-- Last updated: November 13, 2026 11:17pm Pacific
--
-- The season data Crest Quest runs on: the upgrade tracks, the crest
-- prices, the crest currencies, the Mythic+ keystone ladder (crests and
-- item levels per key level) and every other place that gives crests. All
-- of the crest math in Core.lua, and the crest icons in the Premade Group
-- Finder (Finder.lua), read from the season named by `current`.

--------------------------------------------------------------------------
-- How to add next season (no coding needed)
--
--  1. Copy the whole midnight2 block below, from the line
--     "AU.Seasons.midnight2 = {" down to its closing "}", and paste the
--     copy underneath it.
--  2. In the copy, change "midnight2" to a new short name, for example
--     "midnight3", and change `name` to the season's full name.
--  3. Change the numbers to the new season's numbers: ranks per track,
--     crests per rank, each track's crest name, currency IDs, discount
--     achievement and starting item level, the item level steps, the
--     lowest item level that can still be upgraded, the keystone ladder
--     and the sources.
--  4. Change the `current` line at the top to the new short name.
--  5. Leave the old block where it is. It is not used once `current`
--     points somewhere else, and it is a handy record of last season.
--
-- Each source line works the same way: `group` is the heading it is
-- listed under, `crest` is the track whose crest it gives (or nil when
-- that is not known yet), `amount` is how many it gives each time (or nil
-- when that is not known yet), and `note` says where the number comes
-- from and how sure it is. Set `estimate = true` to show "(estimate)"
-- beside the amount. Set `minBuild` to hide a source until the game is on
-- that patch (120105 is patch 12.1.5). Set `loot` and `vault` to
-- { "Track", rank } to show the item level of the end-of-run drop and the
-- Great Vault choice (the item level is worked out from the track).
--
-- The keystone ladder has one line per key level. `timed` is the crests
-- for finishing in time; finishing over time gives `untimedPenalty` fewer
-- of the same crest. The ladder fills the "Mythic+ (timed)" and
-- "Mythic+ (untimed)" source rows by itself, so Mythic+ keys are not
-- listed again under `sources`. The last line counts for every higher key.
--------------------------------------------------------------------------

local _, NK = ...
local AU = NK:Module("crest")

AU.Seasons = AU.Seasons or {}

-- The season Crest Quest uses. Change this one word to switch seasons.
AU.Seasons.current = "midnight2"

--------------------------------------------------------------------------
-- Midnight Season 2 (patch 12.1)
--------------------------------------------------------------------------

AU.Seasons.midnight2 = {
    name = "Midnight Season 2",

    ranksPerTrack = 6,          -- ranks on each upgrade track (1/6 through 6/6)
    costPerRank = 20,           -- crests for one rank at full price
    discountedCostPerRank = 10, -- crests for one rank once the track's Warband discount is unlocked
    maxLevel = 90,              -- level cap, used when the game does not report one

    -- Item level gained from each rank to the next (1 to 2, 2 to 3, and
    -- so on). There is one number fewer than there are ranks.
    ilvlSteps = { 3, 3, 4, 3, 3 },

    -- Gear below this item level is from an earlier season and cannot be
    -- upgraded with this season's crests.
    minUpgradeableIlvl = 266,

    -- The order the tracks are shown in. The names must match what the
    -- game prints on item tooltips ("Champion 3/6").
    trackOrder = { "Adventurer", "Veteran", "Champion", "Hero", "Myth" },

    -- One entry per track. crestName is the currency's name in the game,
    -- currencyIDs lists the currency IDs to try in order (the first one
    -- the game knows is used), rank1Ilvl is the item level at rank 1, and
    -- discountAchievementID is the achievement that unlocks the track's
    -- Warband discount. The top item level is rank1Ilvl plus all of
    -- ilvlSteps.
    tracks = {
        Adventurer = { crestName = "Adventurer Mistcrest", currencyIDs = { 3442, 3437 }, rank1Ilvl = 266, discountAchievementID = 62410 },
        Veteran    = { crestName = "Veteran Mistcrest",    currencyIDs = { 3443, 3438 }, rank1Ilvl = 279, discountAchievementID = 62411 },
        Champion   = { crestName = "Champion Mistcrest",   currencyIDs = { 3444 },       rank1Ilvl = 292, discountAchievementID = 62412 },
        Hero       = { crestName = "Hero Mistcrest",       currencyIDs = { 3445 },       rank1Ilvl = 305, discountAchievementID = 62414 },
        Myth       = { crestName = "Myth Mistcrest",       currencyIDs = { 3446 },       rank1Ilvl = 318, discountAchievementID = 62416 },
    },

    -- The weekly cap and the note shown under the source list.
    weeklyCap = 100,
    capNote = "Each crest is capped at 100 a week, adding up week to week. The cap is lifted from the week of October 20, 2026.",
    estimateNote = "Amounts marked (estimate) come from guides that give a range or disagree with each other.",

    -- The headings of the source list, in the order they are shown.
    groupOrder = { "Mythic+ (timed)", "Mythic+ (untimed)", "Dungeons", "Raids", "Delves (bountiful)", "Delves (not bountiful)", "World", "Labyrinth" },

    -- A gray line shown under a heading.
    groupNotes = {
        ["Raids"] = "On Normal and Heroic the last boss also gives 10 crests of the next tier up.",
        ["Delves (bountiful)"] = "Tier 8 and up: 5 more crests when every nemesis pack is killed.",
        ["World"] = "Some world crests depend on your World Tier (Normal or Heroic).",
    },

    -- Mythic+ keystones. loot is the end-of-run drop and vault is the
    -- Great Vault choice the next week, as { track, rank }. Item levels
    -- and crests match Warcraft Wiki's Midnight Season 2 table; the +11
    -- and +12 item levels come from season guides (the same as +10).
    untimedPenalty = 4,
    untimedNote = "Over time: 4 fewer crests than a timed run, the same crest. This is how last expansion worked; not confirmed for this season.",
    keystones = {
        { level = 2,  crest = "Champion", timed = 12, loot = { "Champion", 2 }, vault = { "Hero", 1 }, note = "From season guides." },
        { level = 3,  crest = "Champion", timed = 14, loot = { "Champion", 2 }, vault = { "Hero", 1 }, note = "From season guides." },
        { level = 4,  crest = "Hero",     timed = 10, loot = { "Champion", 3 }, vault = { "Hero", 2 }, note = "From season guides." },
        { level = 5,  crest = "Hero",     timed = 10, loot = { "Champion", 4 }, vault = { "Hero", 2 }, estimate = true, note = "Sources disagree: Method says 12, Warcraft Wiki says 10. The lower number is used." },
        { level = 6,  crest = "Hero",     timed = 12, loot = { "Hero", 1 },     vault = { "Hero", 3 }, estimate = true, note = "Sources disagree: Method says 14, Warcraft Wiki says 12. The lower number is used." },
        { level = 7,  crest = "Hero",     timed = 14, loot = { "Hero", 1 },     vault = { "Hero", 4 }, estimate = true, note = "Sources disagree: Method says 16, Warcraft Wiki says 14. The lower number is used." },
        { level = 8,  crest = "Hero",     timed = 18, loot = { "Hero", 2 },     vault = { "Hero", 4 }, note = "From season guides." },
        { level = 9,  crest = "Myth",     timed = 10, loot = { "Hero", 2 },     vault = { "Hero", 4 }, note = "From season guides." },
        { level = 10, crest = "Myth",     timed = 12, loot = { "Hero", 3 },     vault = { "Myth", 1 }, note = "From season guides." },
        { level = 11, crest = "Myth",     timed = 14, loot = { "Hero", 3 },     vault = { "Myth", 1 }, note = "From season guides." },
        { level = 12, crest = "Myth",     timed = 16, loot = { "Hero", 3 },     vault = { "Myth", 1 }, note = "From season guides." },
    },

    -- Every other place that gives crests. `unit` is the word used for the
    -- run count ("runs" when it is left out).
    sources = {
        -- Dungeons without a keystone.
        { group = "Dungeons", name = "Normal dungeon", note = "Drops gear that is not on an upgrade track. No guide lists crests from it, so it probably gives none (not confirmed)." },
        { group = "Dungeons", name = "Heroic dungeon", finder = "heroic", crest = "Veteran", amount = 10, loot = { "Adventurer", 4 }, vault = { "Veteran", 4 }, note = "From season guides. Item levels are for this season's dungeons." },
        { group = "Dungeons", name = "Mythic 0 dungeon", finder = "mythic", crest = "Champion", amount = 10, loot = { "Champion", 1 }, vault = { "Champion", 4 }, note = "From season guides. Item levels are for this season's dungeons." },

        -- The Venomous Abyss (8 bosses). Each boss gives 10 to 20, rising
        -- with boss order; the exact values per boss are not published.
        { group = "Raids", name = "The Venomous Abyss, Raid Finder", crest = "Veteran", unit = "bosses", note = "Crest type confirmed by several guides. Amount not published." },
        { group = "Raids", name = "The Venomous Abyss, Normal", crest = "Champion", amountText = "10 to 20 per boss", unit = "bosses", estimate = true, note = "10 to 20 per boss, rising with boss order. Exact values per boss not published." },
        { group = "Raids", name = "The Venomous Abyss, Heroic", crest = "Hero", amountText = "10 to 20 per boss", unit = "bosses", estimate = true, note = "10 to 20 per boss, rising with boss order. Exact values per boss not published." },
        { group = "Raids", name = "The Venomous Abyss, Mythic", crest = "Myth", amountText = "10 to 20 per boss", unit = "bosses", estimate = true, note = "10 to 20 per boss, rising with boss order. Exact values per boss not published." },

        -- Bountiful Delves.
        { group = "Delves (bountiful)", name = "Tier 4", crest = "Adventurer", amount = 4, note = "From season guides." },
        { group = "Delves (bountiful)", name = "Tier 5", crest = "Veteran", amount = 4, note = "From season guides." },
        { group = "Delves (bountiful)", name = "Tier 6", crest = "Veteran", amount = 6, note = "From season guides." },
        { group = "Delves (bountiful)", name = "Tier 7", crest = "Champion", amount = 4, note = "From season guides." },
        { group = "Delves (bountiful)", name = "Tier 8", crest = "Champion", amount = 6, note = "From season guides. 5 more when every nemesis pack is killed." },
        { group = "Delves (bountiful)", name = "Tier 9", crest = "Champion", amount = 8, note = "From season guides. 5 more when every nemesis pack is killed." },
        { group = "Delves (bountiful)", name = "Tier 10", crest = "Champion", amount = 10, note = "From season guides. 5 more when every nemesis pack is killed." },
        { group = "Delves (bountiful)", name = "Tier 11", crest = "Hero", amount = 15, note = "From season guides. 5 more when every nemesis pack is killed." },
        { group = "Delves (bountiful)", name = "Gilded Stash (after Tier 11)", crest = "Myth", amount = 5, unit = "stashes", note = "From season guides. Up to 4 stashes a week." },

        -- Delves that are not bountiful.
        { group = "Delves (not bountiful)", name = "Any tier", note = "Drops gear that is not on an upgrade track. No guide lists crests from it, so it probably gives none (not confirmed)." },

        -- Outdoor content.
        { group = "World", name = "Prey hunt, Normal", crest = "Adventurer", amount = 10, unit = "hunts", note = "From season guides." },
        { group = "World", name = "Prey hunt, Hard", crest = "Veteran", amount = 10, unit = "hunts", note = "From season guides." },
        { group = "World", name = "Prey hunt, Nightmare", crest = "Champion", amount = 10, unit = "hunts", note = "From season guides." },
        { group = "World", name = "World quests, rares and elites", crest = "Adventurer", note = "On both World Tiers. Amount not published." },
        { group = "World", name = "World boss and weeklies, Normal", crest = "Adventurer", note = "On the Normal World Tier. Amount not published." },
        { group = "World", name = "World boss and weeklies, Heroic", crest = "Veteran", note = "On the Heroic World Tier. Amount not published." },
        { group = "World", name = "Repeatable world events", crest = "Adventurer", note = "Amount not published. Some guides also list Veteran crests here." },
        { group = "World", name = "Weekly world events", crest = "Champion", note = "Amount not published. One guide says Veteran crests instead." },

        -- Labyrinth of Kindo'jan, from patch 12.1.5.
        { group = "Labyrinth", name = "Kindo'jan kill, Hero crests", crest = "Hero", amount = 10, minBuild = 120105, note = "Ancestral Bounty. From season guides (Icy Veins and others agree)." },
        { group = "Labyrinth", name = "Kindo'jan kill, Myth crests", crest = "Myth", amount = 10, minBuild = 120105, note = "Ancestral Bounty. From season guides (Icy Veins and others agree)." },
        { group = "Labyrinth", name = "Heavy Trunks", minBuild = 120105, note = "Reported to give double the crests of a normal Delve trunk. Exact amounts not published." },
    },
}
