-- NyxKnacks/Modules/Talent/Core.lua
-- Last updated: December 5, 2026 2:08pm Pacific
--
-- Talent Alert warns when a watched spell or talent is in the current
-- build, or, for a talent marked as always wanted, when it is missing. A
-- new install starts with an empty watch list; the samples on the tab and
-- the banner use 61882, the Earthquake placed at the targeting reticle
-- (46260 is the Earthquake cast at the current target). A watched spell
-- alerts once when it comes into the build (or goes missing) and again
-- only after that changes back and returns. Checks run after login, spec changes, talent changes
-- and spell book changes, and from the slash commands. Reminders repeat
-- the warning for every watched spell still in the build when the player
-- enters a dungeon or raid, at each ready check and after each boss
-- fight; a reminder that comes up in combat waits until combat ends.
-- Middle-clicking a talent while the talent window is open adds that
-- talent to the watch list. The banner has a button that swaps a choice
-- node to its other option and a Mute button (until the player leaves
-- the instance, or until the next login or reload). The ready check reminder (the loadout name on
-- screen at each ready check) lives in Ready.lua, and /nktalent ready
-- passes its words there. The Talent Alert tab of the NyxKnacks window
-- is built in Tab.lua.

local ADDON_NAME, NK = ...
local AS = NK:Module("talent")

local PREFIX = "|cfff6d98eTalent Alert|r"
local ALERT_PREFIX = "|cffff4444Talent Alert:|r"

-- The one line every slash command prints while the module is turned off.
local TURNED_OFF = "Talent Alert is turned off. Turn it on in /knacks, then /reload."
AS.TURNED_OFF = TURNED_OFF

-- Prints one chat line that starts with the colored module name.
local function Print(msg)
    print(PREFIX .. ": " .. msg)
end
AS.Print = Print

--------------------------------------------------------------------------
-- Default watch list
-- Spell ID to label. Copied into the saved variables the first time the
-- addon loads; after that the slash commands edit the saved copy.
--------------------------------------------------------------------------

local DEFAULT_WATCH_LIST = {}
AS.DEFAULT_WATCH_LIST = DEFAULT_WATCH_LIST

-- The spell the sample warnings show (the tab's sample line and the
-- banner's Show sample).
AS.SAMPLE_SPELL_ID = 61882

-- Label used when a spell is added without one.
local DEFAULT_LABEL = "watched talent"

--------------------------------------------------------------------------
-- Saved variables and alert state
-- NyxKnacksTalentDB.watchList is saved. NyxKnacksTalentDB.warnMissing
-- (the spells that warn when they are missing instead of present),
-- NyxKnacksTalentDB.where, NyxKnacksTalentDB.clickAdd and
-- NyxKnacksTalentDB.remind are written only once the user changes them. The record of which spells have
-- already alerted is a plain local table, so it starts empty after every
-- login or reload and a talent that stayed selected alerts once again.
--------------------------------------------------------------------------

local alerted = {} -- [spellID] = true once that spell has alerted

-- Creates the saved-variable table and fills in the default watch list
-- the first time.
local function InitDB()
    NyxKnacksTalentDB = NyxKnacksTalentDB or {}
    if NyxKnacksTalentDB.watchList == nil then
        NyxKnacksTalentDB.watchList = {}
        for spellID, label in pairs(DEFAULT_WATCH_LIST) do
            NyxKnacksTalentDB.watchList[spellID] = label
        end
    end
end
AS.InitDB = InitDB

-- Returns true when the spell has alerted and no check has found it
-- unknown since.
function AS.HasAlerted(spellID)
    return alerted[spellID] == true
end

--------------------------------------------------------------------------
-- Spell-known check
--------------------------------------------------------------------------

-- Calls fn(spellID) inside pcall. Returns true and the answer as a boolean
-- when fn is a function that ran without error, or false otherwise.
local function TryKnown(fn, spellID)
    if type(fn) ~= "function" then return false end
    local ok, known = pcall(fn, spellID)
    if not ok then return false end
    return true, known == true
end

-- Returns true when the player knows the spell, counting a spell that
-- replaces it through a talent. The first API that exists and runs without
-- error gives the answer: C_SpellBook.IsSpellKnownOrOverridesKnown, then
-- the global IsSpellKnownOrOverridesKnown, then C_SpellBook.IsSpellKnown,
-- then the global IsSpellKnown. Returns false when none can answer.
local function IsWatchedSpellKnown(spellID)
    local book = type(C_SpellBook) == "table" and C_SpellBook or nil
    local answered, known
    if book then
        answered, known = TryKnown(book.IsSpellKnownOrOverridesKnown, spellID)
        if answered then return known end
    end
    answered, known = TryKnown(_G.IsSpellKnownOrOverridesKnown, spellID)
    if answered then return known end
    if book then
        answered, known = TryKnown(book.IsSpellKnown, spellID)
        if answered then return known end
    end
    answered, known = TryKnown(_G.IsSpellKnown, spellID)
    if answered then return known end
    return false
end
AS.IsWatchedSpellKnown = IsWatchedSpellKnown

--------------------------------------------------------------------------
-- Alerting
--------------------------------------------------------------------------

-- Returns the spell's name from C_Spell.GetSpellInfo, or nil when the game
-- does not recognize the spell ID.
local function LookupSpellName(spellID)
    if C_Spell and C_Spell.GetSpellInfo then
        local ok, info = pcall(C_Spell.GetSpellInfo, spellID)
        if ok and type(info) == "table" and type(info.name) == "string" then
            return info.name
        end
    end
    return nil
end
AS.LookupSpellName = LookupSpellName

-- Returns the spell's name, or "spell <id>" when it has none.
local function SpellName(spellID)
    return LookupSpellName(spellID) or ("spell " .. spellID)
end
AS.SpellName = SpellName

-- Returns true while the player is in combat.
local function InCombat()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, inCombat = pcall(InCombatLockdown)
    return ok and inCombat == true
end

-- Shows a warning on the banner (Banner.lua) with the spell's icon and,
-- when the spell sits in a choice node, a swap button.
local function ShowBanner(text, spellID)
    if AS.Banner and AS.Banner.Show then AS.Banner.Show(text, spellID) end
end
AS.ShowBanner = ShowBanner

-- Words added to a reminder, by the moment that started it.
local REMIND_WORDS = {
    instance = "reminder on entering this dungeon or raid",
    readycheck = "reminder at the ready check",
    encounter = "reminder after the boss fight",
}
AS.REMIND_WORDS = REMIND_WORDS

-- Shows the warning as a chat line and on the banner. reason is nil for a
-- first warning, or a key of REMIND_WORDS for a reminder. missing is true
-- for a spell that warns when it is not in the build. The banner gets a
-- swap button when the spell sits in a choice node that can be switched.
local function Alert(spellID, label, reason, missing)
    local fmt = missing and "%s %s (ID %d) is not in your current build: %s."
        or "%s %s (ID %d) is in your current build: %s."
    local msg = fmt:format(ALERT_PREFIX, SpellName(spellID), spellID, label or DEFAULT_LABEL)
    if reason and REMIND_WORDS[reason] then
        msg = msg .. " (" .. REMIND_WORDS[reason] .. ")"
    end
    print(msg)
    ShowBanner(msg, spellID)
end

--------------------------------------------------------------------------
-- Where warnings show, and muting
-- NyxKnacksTalentDB.where is "always" (nil means the same) or "instanced":
-- only in dungeons, raids, scenarios, battlegrounds and arenas. A mute
-- lasts until the player leaves the instance it was set in ("instance"),
-- or until the next login or reload ("session"); it is never saved. Both
-- quiet the warnings and the ready check line. A spell that would warn
-- while quiet is marked as warned, so nothing bursts out afterwards; the
-- reminders still come at the next instance, ready check or boss fight.
--------------------------------------------------------------------------

-- Instance types that count as instanced content.
local INSTANCED = { party = true, raid = true, scenario = true, pvp = true, arena = true }
AS.INSTANCED = INSTANCED

local muteMode = nil   -- nil, "instance" or "session"
local muteKey = nil    -- the instance an "instance" mute was set in

-- Returns a key for the instance the player is in (any of INSTANCED),
-- made of the instance type and the instance ID, or nil outside one.
local function CurrentAnyInstanceKey()
    if type(IsInInstance) ~= "function" then return nil end
    local ok, inInstance, instanceType = pcall(IsInInstance)
    if not ok or inInstance ~= true or not INSTANCED[instanceType] then return nil end
    local id
    if type(GetInstanceInfo) == "function" then
        local okInfo, _, _, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
        if okInfo and type(instanceID) == "number" then id = instanceID end
    end
    return instanceType .. ":" .. tostring(id or "?")
end
AS.CurrentAnyInstanceKey = CurrentAnyInstanceKey

-- Returns "always" or "instanced".
function AS.GetWhere()
    if NyxKnacksTalentDB and NyxKnacksTalentDB.where == "instanced" then return "instanced" end
    return "always"
end

-- Sets where warnings show: "always" or "instanced". Returns false for
-- anything else.
function AS.SetWhere(where)
    if where ~= "always" and where ~= "instanced" then return false end
    if not NyxKnacksTalentDB then InitDB() end
    NyxKnacksTalentDB.where = where
    AS.NotifyChanged()
    return true
end

-- Returns the mute in force ("instance" or "session"), or nil.
function AS.MuteMode()
    return muteMode
end

-- Returns true while Talent Alert is muted.
function AS.IsMuted()
    return muteMode ~= nil
end

-- Mutes Talent Alert. "instance" needs the player to be in an instance.
-- Returns true when the mute was set.
function AS.Mute(mode)
    if mode == "instance" then
        local key = CurrentAnyInstanceKey()
        if not key then return false end
        muteMode, muteKey = "instance", key
    elseif mode == "session" then
        muteMode, muteKey = "session", nil
    else
        return false
    end
    AS.NotifyChanged()
    return true
end

-- Lifts the mute.
function AS.Unmute()
    muteMode, muteKey = nil, nil
    AS.NotifyChanged()
end

-- Lifts an "instance" mute once the player is no longer in that
-- instance. Returns true when it lifted one.
function AS.CheckMuteEnd()
    if muteMode ~= "instance" or CurrentAnyInstanceKey() == muteKey then return false end
    AS.Unmute()
    Print("the mute ended when you left the instance.")
    return true
end

-- Returns true when warnings may show right now: not muted, and either
-- warnings show everywhere or the player is in instanced content.
function AS.WarningsAllowed()
    if muteMode then return false end
    if AS.GetWhere() == "instanced" and not CurrentAnyInstanceKey() then return false end
    return true
end

--------------------------------------------------------------------------
-- Choice nodes
-- Reads the active talent loadout to find the choice node (a node with two
-- options) that holds a spell, and swaps it to the other option. Every
-- call runs inside pcall. A change needs a rested area or a Tome and
-- can't happen in combat; the game says when it won't allow one.
--------------------------------------------------------------------------

-- Returns v when it is a plain string, else nil.
local function PlainString(v)
    if type(issecretvalue) == "function" then
        local ok, secret = pcall(issecretvalue, v)
        if ok and secret then return nil end
    end
    if type(v) == "string" and v ~= "" then return v end
    return nil
end

-- Returns the spell ID (and the spell it replaces, if any) of an option
-- in the loadout, or nil.
local function EntrySpells(configID, entryID)
    local entry = C_Traits.GetEntryInfo(configID, entryID)
    if type(entry) ~= "table" or not entry.definitionID then return nil end
    local def = C_Traits.GetDefinitionInfo(entry.definitionID)
    if type(def) ~= "table" then return nil end
    return def.spellID, def.overriddenSpellID
end

-- Returns the choice node holding spellID in the active loadout, as a
-- table: configID, nodeID, toEntry (the option it would swap to), toSpell
-- and toName. Hero talent tree choices are left out. Returns nil when the
-- spell is in no choice node that has been bought, or the game gives no
-- answer.
function AS.FindChoice(spellID)
    if type(C_ClassTalents) ~= "table" or type(C_Traits) ~= "table" then return nil end
    local ok, found = pcall(function()
        local configID = C_ClassTalents.GetActiveConfigID()
        if not configID then return nil end
        local config = C_Traits.GetConfigInfo(configID)
        if type(config) ~= "table" or type(config.treeIDs) ~= "table" then return nil end
        local subTree = Enum and Enum.TraitNodeType and Enum.TraitNodeType.SubTreeSelection
        for _, treeID in ipairs(config.treeIDs) do
            for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
                local node = C_Traits.GetNodeInfo(configID, nodeID)
                if type(node) == "table" and type(node.entryIDs) == "table" and #node.entryIDs == 2
                    and (subTree == nil or node.type ~= subTree)
                    and type(node.activeEntry) == "table" and node.activeEntry.entryID
                    and ((node.activeRank or 0) > 0 or (node.ranksPurchased or 0) > 0) then
                    local active = node.activeEntry.entryID
                    local spells = {}
                    local holds = false
                    for k, entryID in ipairs(node.entryIDs) do
                        local s1, s2 = EntrySpells(configID, entryID)
                        spells[k] = s1
                        if s1 == spellID or s2 == spellID then holds = true end
                    end
                    if holds then
                        local to = node.entryIDs[1] == active and 2 or 1
                        local toSpell = spells[to]
                        local toName = toSpell and LookupSpellName(toSpell)
                        local fromName = spells[3 - to] and LookupSpellName(spells[3 - to])
                        -- Two options with the same name (the two Earthquakes)
                        -- are told apart as "the other" one.
                        if not toName then
                            toName = "the other option"
                        elseif toName == fromName then
                            toName = "the other " .. toName
                        end
                        return { configID = configID, nodeID = nodeID, toEntry = node.entryIDs[to],
                            toSpell = toSpell, toName = toName }
                    end
                end
            end
        end
        return nil
    end)
    if ok then return found end
    return nil
end

-- Returns the current spec's ID, or nil. The spec functions moved to
-- C_SpecializationInfo in 12.x; the old globals are used when it is
-- missing.
local function CurrentSpecID()
    local SI = type(C_SpecializationInfo) == "table" and C_SpecializationInfo or nil
    local getSpec = SI and SI.GetSpecialization or GetSpecialization
    local getInfo = SI and SI.GetSpecializationInfo or GetSpecializationInfo
    if type(getSpec) ~= "function" or type(getInfo) ~= "function" then return nil end
    local ok, specID = pcall(function() return (getInfo(getSpec())) end)
    if ok and type(specID) == "number" then return specID end
    return nil
end

-- Returns the saved loadout the player has selected for the current spec
-- (its config ID), or nil for the starter build or when the game gives no
-- answer.
function AS.SelectedLoadoutID()
    if type(C_ClassTalents) ~= "table" or type(C_ClassTalents.GetLastSelectedSavedConfigID) ~= "function" then return nil end
    local ok, id = pcall(function()
        if type(C_ClassTalents.GetStarterBuildActive) == "function" and C_ClassTalents.GetStarterBuildActive() then return nil end
        local specID = CurrentSpecID()
        if not specID then return nil end
        return C_ClassTalents.GetLastSelectedSavedConfigID(specID)
    end)
    if ok and type(id) == "number" then return id end
    return nil
end

-- Applies the edited active talents and saves them into the selected
-- loadout, as the talent screen's Apply button does
-- (C_ClassTalents.CommitConfig with the loadout's ID). Committing the
-- active talents alone (C_Traits.CommitConfig) changes the talents but
-- leaves the loadout as it was, so the talent screen showed a build that
-- matched no loadout. With no selected loadout (the starter build) the
-- active talents are committed as before. Returns true when the game
-- took it.
function AS.CommitToLoadout(activeConfigID)
    local loadoutID = AS.SelectedLoadoutID()
    if loadoutID and type(C_ClassTalents.CommitConfig) == "function" then
        local result = C_ClassTalents.CommitConfig(loadoutID)
        if result ~= false and type(C_ClassTalents.UpdateLastSelectedSavedConfigID) == "function" then
            local specID = CurrentSpecID()
            if specID then pcall(C_ClassTalents.UpdateLastSelectedSavedConfigID, specID, loadoutID) end
        end
        return result ~= false
    end
    return C_Traits.CommitConfig(activeConfigID) ~= false
end

-- Swaps the choice node holding spellID to its other option and saves the
-- change. Returns true or false and a line saying what happened.
function AS.SwapChoice(spellID)
    if InCombat() then return false, "talents can't be changed in combat." end
    local choice = AS.FindChoice(spellID)
    if not choice then return false, "that talent is not in a choice node in your current build." end
    if type(C_Traits.CanEditConfig) == "function" then
        local ok, canEdit, why = pcall(C_Traits.CanEditConfig, choice.configID)
        if ok and canEdit == false then
            return false, "can't change talents here: " .. (PlainString(why) or "you need a rested area or a Tome.")
        end
    end
    local okSet, set = pcall(C_Traits.SetSelection, choice.configID, choice.nodeID, choice.toEntry)
    if not okSet or set == false then
        return false, "the game did not allow the swap."
    end
    local okCommit, committed = pcall(AS.CommitToLoadout, choice.configID)
    if not okCommit or committed == false then
        if type(C_Traits.RollbackConfig) == "function" then pcall(C_Traits.RollbackConfig, choice.configID) end
        return false, "the game did not save the swap."
    end
    return true, ("switching to %s."):format(choice.toName)
end

--------------------------------------------------------------------------
-- Watch list editing
-- Shared by the slash commands, the middle-click and the tab.
--------------------------------------------------------------------------

-- Tells the tab that the watch list or its status changed. Does nothing
-- until Tab.lua has set AS.RefreshWindow.
function AS.NotifyChanged()
    if type(AS.RefreshWindow) == "function" then
        AS.RefreshWindow()
    end
end

-- Returns true when the spell ID is on the watch list.
function AS.IsWatched(spellID)
    return NyxKnacksTalentDB ~= nil and NyxKnacksTalentDB.watchList[spellID] ~= nil
end

-- Puts the spell on the watch list with the label (DEFAULT_LABEL when the
-- label is nil or empty) and clears its alert state so it can alert again.
-- Returns true when the spell was not watched before. The caller runs the
-- check afterwards.
function AS.AddWatch(spellID, label)
    local wasNew = NyxKnacksTalentDB.watchList[spellID] == nil
    NyxKnacksTalentDB.watchList[spellID] = (label ~= nil and label ~= "" and label) or DEFAULT_LABEL
    alerted[spellID] = nil
    return wasNew
end

-- Takes the spell off the watch list and clears its alert state.
function AS.RemoveWatch(spellID)
    NyxKnacksTalentDB.watchList[spellID] = nil
    if NyxKnacksTalentDB.warnMissing then NyxKnacksTalentDB.warnMissing[spellID] = nil end
    alerted[spellID] = nil
    AS.NotifyChanged()
end

-- Returns true when the spell warns when it is missing from the build
-- (a talent that is always wanted) instead of when it is in it.
function AS.WarnsWhenMissing(spellID)
    local t = NyxKnacksTalentDB and NyxKnacksTalentDB.warnMissing
    return type(t) == "table" and t[spellID] == true
end

-- Sets whether the spell warns when it is missing (true) or when it is in
-- the build (false), and clears its alert state. The caller runs the check
-- afterwards.
function AS.SetWarnWhenMissing(spellID, missing)
    if not NyxKnacksTalentDB then InitDB() end
    if type(NyxKnacksTalentDB.warnMissing) ~= "table" then NyxKnacksTalentDB.warnMissing = {} end
    NyxKnacksTalentDB.warnMissing[spellID] = missing and true or nil
    alerted[spellID] = nil
end

--------------------------------------------------------------------------
-- Check
-- Alerts for each watched spell that is in the build (or, for one marked
-- as always wanted, missing from it) and has not alerted yet. A spell
-- whose state goes back has its alert state cleared, so it alerts again
-- when it changes once more (for example after a loadout swap). While
-- Talent Alert is muted, a spell is marked as alerted without a warning,
-- so lifting the mute does not bring a burst of warnings.
--------------------------------------------------------------------------

-- Runs the check over the whole watch list. With a reminder reason (a key
-- of REMIND_WORDS), every spell that warns now warns again, even one that
-- has already warned. Returns how many watched spells are known and how
-- many are watched. Does nothing while the module is turned off.
local function RunCheck(reason)
    if AS.disabled or not NyxKnacksTalentDB then return 0, 0 end
    local knownCount, total = 0, 0
    local quiet = not AS.WarningsAllowed()
    for spellID, label in pairs(NyxKnacksTalentDB.watchList) do
        total = total + 1
        local known = IsWatchedSpellKnown(spellID)
        if known then knownCount = knownCount + 1 end
        local missing = AS.WarnsWhenMissing(spellID)
        if known ~= missing then
            if (reason or not alerted[spellID]) and not quiet then
                Alert(spellID, label, reason, missing)
            end
            alerted[spellID] = true
        else
            alerted[spellID] = nil
        end
    end
    AS.NotifyChanged()
    return knownCount, total
end
AS.RunCheck = RunCheck

--------------------------------------------------------------------------
-- Debounce
-- A talent or loadout change fires several events close together
-- (TRAIT_CONFIG_UPDATED, PLAYER_SPECIALIZATION_CHANGED, SPELLS_CHANGED).
-- They are collapsed into one check half a second after the first.
--------------------------------------------------------------------------

local DEBOUNCE_SECONDS = 0.5
AS.DEBOUNCE_SECONDS = DEBOUNCE_SECONDS

local pendingCheck = false
-- The reminder waiting to run with the next check, or nil.
local reminderReason = nil

-- Schedules one check unless one is already waiting. A waiting reminder
-- runs with it, unless the player is in combat by then; the reminder then
-- stays waiting and PLAYER_REGEN_ENABLED schedules it again.
local function QueueCheck()
    if pendingCheck then return end
    pendingCheck = true
    C_Timer.After(DEBOUNCE_SECONDS, function()
        pendingCheck = false
        if reminderReason and InCombat() then return end
        local reason = reminderReason
        reminderReason = nil
        RunCheck(reason)
    end)
end
AS.QueueCheck = QueueCheck

-- Returns the reminder waiting to run, or nil.
function AS.PendingReminder()
    return reminderReason
end

--------------------------------------------------------------------------
-- Reminders
-- NyxKnacksTalentDB.remind is nil until the user changes it; nil and true
-- both mean on. Entering a dungeon or raid, a ready check and the end of
-- a boss fight each ask for a reminder. Talents cannot be changed in
-- combat, so a reminder asked for in combat waits until combat ends.
--------------------------------------------------------------------------

-- Returns true when reminders are on.
function AS.IsRemindEnabled()
    return not (NyxKnacksTalentDB and NyxKnacksTalentDB.remind == false)
end

-- Turns reminders on or off and saves the choice. Turning them off drops
-- a reminder that is waiting.
function AS.SetRemind(enabled)
    if not NyxKnacksTalentDB then InitDB() end
    NyxKnacksTalentDB.remind = enabled and true or false
    if not enabled then reminderReason = nil end
    AS.NotifyChanged()
end

-- Asks for a reminder (reason is a key of REMIND_WORDS). Returns true when
-- one was scheduled.
function AS.Remind(reason)
    if AS.disabled or not NyxKnacksTalentDB or not AS.IsRemindEnabled() then return false end
    if not REMIND_WORDS[reason] then return false end
    reminderReason = reason
    QueueCheck()
    return true
end

-- The dungeon or raid the player was last seen in, or nil outside one.
local lastInstanceKey = nil

-- Returns a key for the dungeon or raid the player is in, made of the
-- instance type and the instance ID, or nil outside one.
local function CurrentInstanceKey()
    if type(IsInInstance) ~= "function" then return nil end
    local ok, inInstance, instanceType = pcall(IsInInstance)
    if not ok or inInstance ~= true then return nil end
    if instanceType ~= "raid" and instanceType ~= "party" then return nil end
    local id
    if type(GetInstanceInfo) == "function" then
        local okInfo, _, _, _, _, _, _, _, instanceID = pcall(GetInstanceInfo)
        if okInfo and type(instanceID) == "number" then id = instanceID end
    end
    return instanceType .. ":" .. tostring(id or "?")
end
AS.CurrentInstanceKey = CurrentInstanceKey

-- Asks for a reminder when the player is in a different dungeon or raid
-- than at the last look. Returns true when it asked for one.
function AS.CheckInstanceEntry()
    local key = CurrentInstanceKey()
    if key == lastInstanceKey then return false end
    lastInstanceKey = key
    if key then return AS.Remind("instance") end
    return false
end

--------------------------------------------------------------------------
-- Events
--------------------------------------------------------------------------

local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_SPECIALIZATION_CHANGED")
frame:RegisterEvent("TRAIT_CONFIG_UPDATED")
frame:RegisterEvent("SPELLS_CHANGED")
frame:RegisterEvent("ZONE_CHANGED_NEW_AREA")
frame:RegisterEvent("READY_CHECK")
frame:RegisterEvent("ENCOUNTER_END")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")

-- ADDON_LOADED for this addon sets up the saved variables. When the module
-- is turned off in /knacks, it then unregisters every event and stops the
-- middle-click poller, so the module does nothing until the next reload.
-- Entering the world or a new zone asks for a reminder when the player is
-- now in a different dungeon or raid; a ready check and the end of a boss
-- fight ask for one; the end of combat runs a reminder that waited. The
-- event arguments are never read, since some can be secret in raids. Every
-- other registered event queues a check.
frame:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 == ADDON_NAME then
            InitDB()
            if not NK:IsEnabled("talent") then
                AS.disabled = true
                self:UnregisterAllEvents()
                if AS.clickPoller then
                    AS.clickPoller:SetScript("OnUpdate", nil)
                end
            end
        end
        return
    end
    if event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        AS.CheckMuteEnd()
        AS.CheckInstanceEntry()
    elseif event == "READY_CHECK" then
        AS.Remind("readycheck")
    elseif event == "ENCOUNTER_END" then
        AS.Remind("encounter")
    elseif event == "PLAYER_REGEN_ENABLED" then
        if not reminderReason then return end
    end
    QueueCheck()
end)

--------------------------------------------------------------------------
-- Middle-click setting
-- NyxKnacksTalentDB.clickAdd is nil until the user changes it; nil and true
-- both mean on.
--------------------------------------------------------------------------

-- Returns true when middle-clicking a talent adds it to the watch list.
function AS.IsClickAddEnabled()
    return not (NyxKnacksTalentDB and NyxKnacksTalentDB.clickAdd == false)
end

-- Turns middle-click to watch talents on or off and saves the choice.
function AS.SetClickAdd(enabled)
    if not NyxKnacksTalentDB then InitDB() end
    NyxKnacksTalentDB.clickAdd = enabled and true or false
    AS.NotifyChanged()
end

--------------------------------------------------------------------------
-- Reading the talent under the mouse
-- Every step only reads from the game's talent buttons and runs inside
-- pcall. Nothing here changes, hooks or re-parents a Blizzard frame,
-- because the talent window is sensitive to addon taint.
--------------------------------------------------------------------------

-- How many parents above the hovered region are searched for a talent.
local MAX_PARENT_LEVELS = 6
AS.MAX_PARENT_LEVELS = MAX_PARENT_LEVELS

-- Returns v when it is a positive whole number of type number, or nil.
-- A value the game marks as secret, or one that raises an error when
-- compared, is rejected.
local function ValidSpellID(v)
    local ok, result = pcall(function()
        if type(v) ~= "number" then return nil end
        if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
        if v > 0 and v < 2147483648 and v == math.floor(v) then return v end
        return nil
    end)
    if ok then return result end
    return nil
end
AS.ValidSpellID = ValidSpellID

-- Calls obj:method(...) inside pcall when obj has that method. Returns the
-- first result, or nil when the method is missing or raises an error.
local function TryMethod(obj, method, ...)
    local okGet, fn = pcall(function() return obj[method] end)
    if not okGet or type(fn) ~= "function" then return nil end
    local ok, result = pcall(fn, obj, ...)
    if ok then return result end
    return nil
end

-- Reads a field from obj inside pcall. Returns nil on any error.
local function TryField(obj, key)
    local ok, value = pcall(function() return obj[key] end)
    if ok then return value end
    return nil
end

-- Turns a talent entry ID into a spell ID through the active talent
-- loadout: C_ClassTalents.GetActiveConfigID, C_Traits.GetEntryInfo, then
-- C_Traits.GetDefinitionInfo. Returns nil when any step fails.
local function SpellIDFromEntry(entryID)
    if type(entryID) ~= "number" then return nil end
    if type(C_ClassTalents) ~= "table" or type(C_Traits) ~= "table" then return nil end
    local ok, spellID = pcall(function()
        local configID = C_ClassTalents.GetActiveConfigID()
        if not configID then return nil end
        local entryInfo = C_Traits.GetEntryInfo(configID, entryID)
        if type(entryInfo) ~= "table" or not entryInfo.definitionID then return nil end
        local defInfo = C_Traits.GetDefinitionInfo(entryInfo.definitionID)
        return type(defInfo) == "table" and defInfo.spellID or nil
    end)
    if ok then return ValidSpellID(spellID) end
    return nil
end

-- Returns the spell ID one object describes, trying in order: its
-- GetSpellID method, the spellID in the table its GetDefinitionInfo
-- method returns, then its entry ID (GetEntryID method or entryID field)
-- looked up through C_Traits. Returns nil when none gives a valid ID.
local function SpellIDFromObject(obj)
    local id = ValidSpellID(TryMethod(obj, "GetSpellID"))
    if id then return id end

    local defInfo = TryMethod(obj, "GetDefinitionInfo")
    if type(defInfo) == "table" then
        id = ValidSpellID(TryField(defInfo, "spellID"))
        if id then return id end
    end

    local entryID = TryMethod(obj, "GetEntryID")
    if entryID == nil then entryID = TryField(obj, "entryID") end
    return SpellIDFromEntry(entryID)
end

-- Returns the spell ID of the talent at focus. The hovered region is tried
-- first and then each parent up to MAX_PARENT_LEVELS above it, so the
-- nearest talent button wins: an option in an open choice flyout gives its
-- own spell rather than the choice node's. When none of them answers, the
-- spell shown in GameTooltip is used. Returns nil when nothing gives a
-- valid spell ID.
local function ReadSpellIDFrom(focus)
    local obj = focus
    for _ = 0, MAX_PARENT_LEVELS do
        if obj == nil then break end
        local id = SpellIDFromObject(obj)
        if id then return id end
        obj = TryMethod(obj, "GetParent")
    end

    if GameTooltip and TryMethod(GameTooltip, "IsShown") then
        local ok, _, tipSpellID = pcall(function() return GameTooltip:GetSpell() end)
        if ok then
            local id = ValidSpellID(tipSpellID)
            if id then return id end
        end
    end
    return nil
end
AS.ReadSpellIDFrom = ReadSpellIDFrom

--------------------------------------------------------------------------
-- Middle-click polling
-- A frame of this addon's own runs an OnUpdate about every 0.05 seconds.
-- It does nothing unless middle-click is on, the player is out of combat
-- and PlayerSpellsFrame (the game's talent window) exists and is shown.
-- Then a middle button that was up on the last poll and is down now adds
-- the hovered talent. Middle-click is used because left-click spends a
-- point, right-click removes one and shift-click links the talent in chat.
--------------------------------------------------------------------------

local POLL_SECONDS = 0.05
AS.POLL_SECONDS = POLL_SECONDS

-- lastMiddleDown: the middle button state at the previous poll. It is set
-- to true while polling is inactive, so a button still held when polling
-- starts does not count as a new press.
local lastMiddleDown = true
local sinceLastPoll = 0

-- Returns true when the game's talent window exists and is shown.
local function TalentWindowShown()
    local f = PlayerSpellsFrame
    if f == nil then return false end
    return TryMethod(f, "IsShown") == true
end

-- Returns the topmost region under the mouse, or nil.
local function MouseFocus()
    if type(GetMouseFoci) == "function" then
        local ok, foci = pcall(GetMouseFoci)
        if ok and type(foci) == "table" then return foci[1] end
        return nil
    elseif type(GetMouseFocus) == "function" then
        local ok, focus = pcall(GetMouseFocus)
        if ok then return focus end
    end
    return nil
end

-- Returns true when focus is inside the talent window: either a
-- descendant of PlayerSpellsFrame or under the mouse while the mouse is
-- over PlayerSpellsFrame.
local function IsInsideTalentWindow(focus)
    local f = PlayerSpellsFrame
    if focus == nil or f == nil then return false end
    local obj = focus
    for _ = 1, 40 do
        if obj == nil then break end
        if obj == f then return true end
        obj = TryMethod(obj, "GetParent")
    end
    return TryMethod(f, "IsMouseOver") == true
end

-- Adds the talent at focus to the watch list and prints the result.
local function HandleTalentClick(focus)
    local spellID = ReadSpellIDFrom(focus)
    if not spellID then
        Print("could not read a talent under the mouse.")
        return
    end
    if AS.IsWatched(spellID) then
        Print(("already watching %s (%d)."):format(SpellName(spellID), spellID))
        return
    end
    AS.AddWatch(spellID, DEFAULT_LABEL)
    Print(("now watching %s (%d). You will be warned when it is in your build."):format(SpellName(spellID), spellID))
    RunCheck()
end

-- One poll: detects a new middle press over the talent window.
local function PollMiddleClick()
    if AS.disabled or not NyxKnacksTalentDB or not AS.IsClickAddEnabled() then
        lastMiddleDown = true
        return
    end
    if type(InCombatLockdown) == "function" and InCombatLockdown() then
        lastMiddleDown = true
        return
    end
    if not TalentWindowShown() then
        lastMiddleDown = true
        return
    end
    if type(IsMouseButtonDown) ~= "function" then return end

    local down = IsMouseButtonDown("MiddleButton") and true or false
    local pressed = down and not lastMiddleDown
    lastMiddleDown = down
    if not pressed then return end

    local focus = MouseFocus()
    if not IsInsideTalentWindow(focus) then return end
    HandleTalentClick(focus)
end
AS.PollMiddleClick = PollMiddleClick

-- The polling frame never enables the mouse, so it is not in the frame
-- stack GetMouseFoci reads and never hides what is under the cursor.
local poller = CreateFrame("Frame", nil, UIParent)
poller:SetScript("OnUpdate", function(self, elapsed)
    sinceLastPoll = sinceLastPoll + (elapsed or 0)
    if sinceLastPoll < POLL_SECONDS then return end
    sinceLastPoll = 0
    PollMiddleClick()
end)
AS.clickPoller = poller

--------------------------------------------------------------------------
-- Slash commands
-- /nktalent and /tw run the same handler. With nothing after the command
-- it opens the NyxKnacks window on the Talent Alert tab.
--------------------------------------------------------------------------

-- Returns the watched spell IDs in ascending order.
local function SortedIDs()
    local ids = {}
    for spellID in pairs(NyxKnacksTalentDB.watchList) do
        ids[#ids + 1] = spellID
    end
    table.sort(ids)
    return ids
end
AS.SortedIDs = SortedIDs

-- Prints every watched spell with its label and whether it is in the
-- current build.
local function PrintWatchList()
    local ids = SortedIDs()
    if #ids == 0 then
        Print("the watch list is empty. Add a spell with /nktalent add <spellID> [label].")
        return
    end
    Print("watching:")
    for _, spellID in ipairs(ids) do
        local status = IsWatchedSpellKnown(spellID) and "in your build" or "not in your build"
        if AS.WarnsWhenMissing(spellID) then status = status .. ", warns when missing" end
        print(("  %d: %s (%s)"):format(spellID, NyxKnacksTalentDB.watchList[spellID], status))
    end
end

-- Prints the command list.
local function PrintHelp()
    Print("commands (/nktalent or /tw):")
    print("  /nktalent: open the Talent Alert tab")
    print("  /nktalent window: open the Talent Alert tab")
    print("  /nktalent check: run a check now")
    print("  /nktalent list: show the watched spell IDs")
    print("  /nktalent add <spellID> [label]: watch a spell ID")
    print("  /nktalent remove <spellID>: stop watching a spell ID")
    print("  /nktalent missing <spellID> [label]: warn when a talent you always want is missing")
    print("  /nktalent present <spellID>: warn when the spell is in your build again")
    print("  /nktalent where always|instanced: warn everywhere, or only in dungeons, raids and PvP")
    print("  /nktalent mute instance|session|off: quiet Talent Alert until you leave this instance, until you log out or reload, or not")
    print("  /nktalent clickadd on|off: turn middle-click to watch talents on or off")
    print("  /nktalent remind on|off: turn reminders in dungeons and raids on or off")
    print("  /nktalent ready on|off: show your talent loadout's name at each ready check")
    print("  /nktalent ready test|lock|unlock|reset: sample, move or reset the ready check line")
    print("  /nktalent help: show this list")
end

SLASH_NYXKNACKS_TALENT1 = "/nktalent"
SLASH_NYXKNACKS_TALENT2 = "/tw"

SlashCmdList["NYXKNACKS_TALENT"] = function(msg)
    if AS.disabled then
        print(TURNED_OFF)
        return
    end
    if not NyxKnacksTalentDB then InitDB() end
    msg = strtrim(msg or "")
    local cmd, rest = msg:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" or cmd == "window" then
        NK:OpenTab("talent")

    elseif cmd == "clickadd" then
        local value = (rest or ""):lower()
        if value == "on" then
            AS.SetClickAdd(true)
        elseif value == "off" then
            AS.SetClickAdd(false)
        elseif value ~= "" then
            Print("usage: /nktalent clickadd on|off")
            return
        end
        Print(("middle-click to watch talents is %s."):format(AS.IsClickAddEnabled() and "on" or "off"))

    elseif cmd == "remind" then
        local value = (rest or ""):lower()
        if value == "on" then
            AS.SetRemind(true)
        elseif value == "off" then
            AS.SetRemind(false)
        elseif value ~= "" then
            Print("usage: /nktalent remind on|off")
            return
        end
        Print(("reminders in dungeons and raids are %s."):format(AS.IsRemindEnabled() and "on" or "off"))

    elseif cmd == "ready" then
        if AS.Ready and AS.Ready.SlashCommand then AS.Ready.SlashCommand(rest) end

    elseif cmd == "check" then
        local knownCount, total = RunCheck()
        if total == 0 then
            Print("the watch list is empty.")
        else
            Print(("check done: %d of %d watched spells in your build."):format(knownCount, total))
        end

    elseif cmd == "list" then
        PrintWatchList()

    elseif cmd == "add" then
        local spellID, label = rest:match("^(%d+)%s*(.-)$")
        if not spellID then
            Print("usage: /nktalent add <spellID> [label]")
            return
        end
        spellID = tonumber(spellID)
        AS.AddWatch(spellID, label)
        Print(("watching spell %d."):format(spellID))
        RunCheck()

    elseif cmd == "missing" or cmd == "present" then
        local spellID, label = rest:match("^(%d+)%s*(.-)$")
        if not spellID then
            Print(("usage: /nktalent %s <spellID>%s"):format(cmd, cmd == "missing" and " [label]" or ""))
            return
        end
        spellID = tonumber(spellID)
        if cmd == "missing" then
            if not AS.IsWatched(spellID) or (label and label ~= "") then AS.AddWatch(spellID, label) end
            AS.SetWarnWhenMissing(spellID, true)
            Print(("%s (%d) will warn you when it is missing from your build."):format(SpellName(spellID), spellID))
        else
            if not AS.IsWatched(spellID) then
                Print(("spell %d is not on the watch list."):format(spellID))
                return
            end
            AS.SetWarnWhenMissing(spellID, false)
            Print(("%s (%d) will warn you when it is in your build."):format(SpellName(spellID), spellID))
        end
        RunCheck()

    elseif cmd == "where" then
        local value = (rest or ""):lower()
        if value ~= "" and not AS.SetWhere(value) then
            Print("usage: /nktalent where always|instanced")
            return
        end
        Print(AS.GetWhere() == "instanced" and "warnings show only in dungeons, raids and PvP."
            or "warnings show everywhere.")

    elseif cmd == "mute" then
        local value = (rest or ""):lower()
        if value == "off" then
            AS.Unmute()
            Print("not muted.")
        elseif value == "instance" then
            if AS.Mute("instance") then
                Print("muted until you leave this instance.")
            else
                Print("you are not in an instance. Try /nktalent mute session.")
            end
        elseif value == "session" then
            AS.Mute("session")
            Print("muted until you log out or reload.")
        elseif value == "" then
            local mode = AS.MuteMode()
            Print(mode == "instance" and "muted until you leave this instance."
                or mode == "session" and "muted until you log out or reload." or "not muted.")
        else
            Print("usage: /nktalent mute instance|session|off")
        end

    elseif cmd == "remove" then
        local spellID = tonumber(rest)
        if not spellID then
            Print("usage: /nktalent remove <spellID>")
            return
        end
        AS.RemoveWatch(spellID)
        Print(("stopped watching spell %d."):format(spellID))

    else
        PrintHelp()
    end
end
