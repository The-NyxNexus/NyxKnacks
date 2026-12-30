-- NyxKnacks/ReleaseNotes.lua
-- Last updated: December 29, 2026 11:49pm Pacific
--
-- What changed in each version, for players. NyxNexus's what's new
-- window (NyxGuide.lua) shows the entries newer than the version a player
-- saw last. To add a version: put a new entry at the top with its
-- version (the same as ## Version in the .toc), the date, and short
-- plain lines under new and fixed (either list can be left out).

local ADDON_NAME, NK = ...

NK.ReleaseNotes = {
    {
        version = "1.1.1",
        date = "December 30, 2026",
        fixed = {
            "Ready for patch 12.2: the game no longer calls NyxKnacks out of date there.",
            "The Dev Tools button, which had nothing to open, is gone from the Home page.",
        },
    },
    -- 1.0.1 was never released, so its line is in 1.1.0.
    {
        version = "1.1.0",
        date = "December 29, 2026",
        new = {
            "A refreshed window that matches NyxStudio: more room, a Home page with a card for each helper, and clearer tabs, lists and menus.",
            "NyxKnacks stays open when you open your talents, spellbook or another game window. Escape closes one thing at a time.",
            "The NyxNexus banner is animated: a soft glow, drifting star dust, twinkling stars and the odd shooting star.",
        },
    },
    {
        version = "1.0.0",
        date = "December 7, 2026",
        new = {
            "First public release: Talent Alert, Macro Spell Fix, Feast and Cauldron Timer, Crest Quest, Demystify and Key Advisor.",
        },
    },
}
