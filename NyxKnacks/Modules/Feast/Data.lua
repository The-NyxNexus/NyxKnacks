-- NyxKnacks/Modules/Feast/Data.lua
-- Last updated: November 1, 2026 4:02pm Pacific
--
-- The spells and items the Feast and Cauldron Timer watches for: the spell that places
-- each feast and cauldron, the items that place repair bots and buff
-- pause objects, how long the placed object lasts, how many
-- charges a cauldron starts with, the spells a player casts when taking a
-- flask or potion from a cauldron, and the items those takes hand out.

local _, NK = ...
local AP = NK:Module("feast")

--------------------------------------------------------------------------
-- Placements
-- Keyed by the spell that places the object. kind is "feast" or
-- "cauldron". itemID is the item whose use casts the spell; its icon and
-- name are looked up at run time. name is the English fallback used only
-- when the game has no name for it yet. duration is in seconds. A cauldron
-- also has cauldronKind ("flask" or "potion") and its starting charges.
--------------------------------------------------------------------------

AP.Placements = {
    -- Feasts
    [1259659] = { kind = "feast", itemID = 255845, name = "Silvermoon Parade",           duration = 180 },
    [1259658] = { kind = "feast", itemID = 255846, name = "Harandar Celebration",        duration = 180 },
    [1259656] = { kind = "feast", itemID = 242273, name = "Blooming Feast",              duration = 180 },
    [1259657] = { kind = "feast", itemID = 242272, name = "Quel'dorei Medley",           duration = 180 },
    [1278895] = { kind = "feast", itemID = 266985, name = "Hearty Silvermoon Parade",    duration = 180 },
    [1278929] = { kind = "feast", itemID = 266996, name = "Hearty Harandar Celebration", duration = 180 },
    [1278909] = { kind = "feast", itemID = 242745, name = "Hearty Blooming Feast",       duration = 180 },
    [1278915] = { kind = "feast", itemID = 266986, name = "Hearty Quel'dorei Medley",    duration = 180 },
    [1296432] = { kind = "feast", itemID = 275264, name = "Amani Cornucopia",            duration = 180 },
    [1296433] = { kind = "feast", itemID = 275265, name = "Loa's Gathering",             duration = 180 },
    [1296434] = { kind = "feast", itemID = 275266, name = "Feast of Knowledge",          duration = 180 },

    -- Cauldrons
    [1240019] = { kind = "cauldron", cauldronKind = "flask",  itemID = 241319, name = "Cauldron of Sin'dorei Flasks", duration = 300, charges = 40 },
    [1240225] = { kind = "cauldron", cauldronKind = "potion", itemID = 241285, name = "Voidlight Potion Cauldron",    duration = 300, charges = 80 },
}

--------------------------------------------------------------------------
-- Repair and buff pause items
-- Placed objects found by the item that places them rather than by a
-- spell ID, because the spell IDs of most of these could not be confirmed.
-- AP.ResolveItemPlacements asks the game for each item's use spell and
-- adds it to AP.Placements. spellID, when set, is a spell ID taken from
-- Wowhead and is added straight away as well. kind is "repair" (a repair
-- bot or hammer anyone in the group can repair at) or "pause" (an object
-- that stops flask, phial and Well Fed timers while you stand near it).
-- duration is in seconds; confirmed marks a duration taken from a written
-- source. An unconfirmed duration is a best guess to check in game.
--------------------------------------------------------------------------

AP.ItemPlacements = {
    -- Repair
    { itemID = 49040,  kind = "repair", name = "Jeeves",                    duration = 600, confirmed = true },  -- 10 min (Warcraft Wiki), a toy
    { itemID = 132514, kind = "repair", name = "Auto-Hammer",               duration = 600, confirmed = false }, -- time not found in any source
    { itemID = 18232,  kind = "repair", name = "Field Repair Bot 74A",      duration = 600, confirmed = true },  -- 10 min (item text)
    { itemID = 34113,  kind = "repair", name = "Field Repair Bot 110G",     duration = 600, confirmed = false },
    { itemID = 40769,  kind = "repair", name = "Scrapbot Construction Kit", duration = 600, confirmed = false },

    -- Buff pause
    { itemID = 221949, kind = "pause", name = "Pausing Pylon", duration = 900, confirmed = true, spellID = 452993 },  -- 15 min (Wowhead spell)
    { itemID = 248409, kind = "pause", name = "W-47CH D0G",    duration = 900, confirmed = true, spellID = 1259647 }, -- 15 min (Wowhead spell, Icy Veins)
}

--------------------------------------------------------------------------
-- Take spells
-- Spell to cauldron kind. A player casts one of these when taking a flask
-- or potion from a cauldron; each creates one of the items listed below.
--------------------------------------------------------------------------

AP.TakeSpells = {
    -- Flask cauldron
    [1240041] = "flask",  -- Create Midnight Flask of Mastery, item 245932
    [1239994] = "flask",  -- Create Midnight Flask of Haste, item 245931
    [1240014] = "flask",  -- Create Midnight Flask of Versatility, item 245927
    [1240016] = "flask",  -- Create Midnight Flask of Critical Strike, item 245928

    -- Potion cauldron
    [1240239] = "potion", -- Create Light's Potential Potion, item 245897
    [1240247] = "potion", -- Create Light's Potential Potion, item 245898
    [1240241] = "potion", -- Create Potion of Zealotry, item 245900
    [1240248] = "potion", -- Create Potion of Zealotry, item 245901
    [1240249] = "potion", -- Create Potion of Recklessness, item 245902
    [1240242] = "potion", -- Create Potion of Recklessness, item 245903
    [1240252] = "potion", -- Create Potion of Devoured Dreams, item 245904
    [1240245] = "potion", -- Create Potion of Devoured Dreams, item 245905
    [1240250] = "potion", -- Create Draught of Rampant Abandon, item 245910
    [1240244] = "potion", -- Create Draught of Rampant Abandon, item 245911
    [1240238] = "potion", -- Create Midnight Mana Potion, item 245917
    [1240246] = "potion", -- Create Midnight Mana Potion, item 245916
}

--------------------------------------------------------------------------
-- Items handed out
-- Cauldron kind to the list of item IDs it hands out, both quality ranks of
-- each. These are the "Fleeting" versions, which only come from a cauldron.
-- The bag count next to a cauldron line is the sum of these.
--------------------------------------------------------------------------

AP.TakeItems = {
    flask = {
        245926, 245927, -- Fleeting Flask of Thalassian Resistance
        245928, 245929, -- Fleeting Flask of the Shattered Sun
        245930, 245931, -- Fleeting Flask of the Blood Knights
        245932, 245933, -- Fleeting Flask of the Magisters
    },
    potion = {
        245897, 245898, -- Fleeting Light's Potential
        245900, 245901, -- Fleeting Potion of Zealotry
        245902, 245903, -- Fleeting Potion of Recklessness
        245904, 245905, -- Fleeting Potion of Devoured Dreams
        245910, 245911, -- Fleeting Draught of Rampant Abandon
        245916, 245917, -- Fleeting Lightfused Mana Potion
        245918, 245919, -- Fleeting Silvermoon Health Potion
    },
}

-- Item ID to cauldron kind, built from AP.TakeItems for quick lookups.
AP.TakeItemKind = {}
for cauldronKind, items in pairs(AP.TakeItems) do
    for _, itemID in ipairs(items) do
        AP.TakeItemKind[itemID] = cauldronKind
    end
end
