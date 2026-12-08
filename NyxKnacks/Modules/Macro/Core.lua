-- NyxKnacks/Modules/Macro/Core.lua
-- Last updated: December 5, 2026 9:17pm Pacific
--
-- Macro Spell Fix makes a macro button for a spell you do not know behave
-- like a plain spell button for that spell: the button shows the spell's
-- icon, darkened, and its tooltip shows the spell instead of only the
-- macro's name. It reads each macro on the action bars (Blizzard's bars,
-- Dominos, bars built on LibActionButton-1.0 such as Bartender4, and
-- ElvUI's bars), works out which spells it casts, and changes a button
-- only when none of those spells is known. The Macro Spell Fix tab of the
-- NyxKnacks window is built in Tab.lua.

local ADDON_NAME, NK = ...
local MS = NK:Module("macro")

local PREFIX = "|cfff6d98eMacro Spell Fix|r"

-- The one line every slash command prints while the module is turned off.
local TURNED_OFF = "Macro Spell Fix is turned off. Turn it on in /knacks, then /reload."
MS.TURNED_OFF = TURNED_OFF

-- Prints one chat line that starts with the colored module name.
local function Print(msg)
    print(PREFIX .. ": " .. msg)
end
MS.Print = Print

-- Returns true while the player is in combat.
local function InCombat()
    if type(InCombatLockdown) ~= "function" then return false end
    local ok, inCombat = pcall(InCombatLockdown)
    return ok and inCombat and true or false
end

--------------------------------------------------------------------------
-- Saved settings
-- NyxKnacksMacroCharDB (per character) holds enabled, which turns the fix
-- on or off for this character without a /reload.
--------------------------------------------------------------------------

-- Creates the saved-variable table and fills in any missing setting.
local function InitDB()
    if type(NyxKnacksMacroCharDB) ~= "table" then NyxKnacksMacroCharDB = {} end
    if NyxKnacksMacroCharDB.enabled == nil then NyxKnacksMacroCharDB.enabled = true end
end
MS.InitDB = InitDB

-- Returns true when the fix is on for this character.
function MS.IsOn()
    return type(NyxKnacksMacroCharDB) == "table" and NyxKnacksMacroCharDB.enabled ~= false
end

--------------------------------------------------------------------------
-- Reading a macro
-- The spells a macro is about come from its "#showtooltip <spell>" line
-- (or its short form "#show <spell>").
-- When that line is missing or has nothing after it, they come from every
-- /cast, /use and /castsequence line instead. Conditions in square
-- brackets are removed, not evaluated, and every choice after a semicolon
-- (and every step of a cast sequence) is kept, in order.
--------------------------------------------------------------------------

-- Returns "400254" as the number 400254 and any other text unchanged.
local function ToIdentifier(text)
    return tonumber(text) or text
end

-- Adds each spell named in one command's text to list, in order. For
-- /castsequence the "reset=" part is removed and the steps are split at
-- commas. For /use a number under 20 is an equipment slot, not a spell.
local function AddCandidates(list, text, command)
    if type(text) ~= "string" then return end
    local stripped = text:gsub("%[.-%]", "")
    local function add(piece)
        piece = piece:match("^%s*(.-)%s*$"):gsub("^!", "")
        if piece == "" then return end
        local id = ToIdentifier(piece)
        if not (command == "use" and type(id) == "number" and id < 20) then
            list[#list + 1] = id
        end
    end
    for part in (stripped .. ";"):gmatch("([^;]*);") do
        if command == "castsequence" then
            part = part:gsub("reset=%S*", "")
            for piece in (part .. ","):gmatch("([^,]*),") do add(piece) end
        else
            add(part)
        end
    end
end

-- Returns the list of spell names or IDs the macro body is about, in
-- order (empty when none is found).
function MS.ParseMacroSpells(body)
    local list = {}
    if type(body) ~= "string" or body == "" then return list end
    local lines = {}
    for line in (body .. "\n"):gmatch("([^\n]*)\n") do
        lines[#lines + 1] = line:gsub("\r", ""):match("^%s*(.-)%s*$")
    end

    for _, line in ipairs(lines) do
        local lower = line:lower()
        if lower == "#showtooltip" or lower == "#show" or lower:match("^#showtooltip%s") or lower:match("^#show%s") then
            AddCandidates(list, line:match("^%S+%s+(.+)$"), "showtooltip")
            if #list > 0 then return list end
            break
        end
    end

    for _, line in ipairs(lines) do
        local command, rest = line:match("^/(%a+)%s*(.*)$")
        command = command and command:lower()
        if command == "cast" or command == "use" or command == "castsequence" then
            AddCandidates(list, rest, command)
        end
    end
    return list
end

-- Returns the first spell name or ID the macro body is about, or nil.
function MS.ParseMacroSpell(body)
    return MS.ParseMacroSpells(body)[1]
end

--------------------------------------------------------------------------
-- Looking up a spell
--------------------------------------------------------------------------

-- Returns true when the spell is known, or is in the spellbook as a
-- spell that a talent puts in place of another.
local function IsKnown(spellID)
    if type(C_SpellBook) ~= "table" then return false end
    if type(C_SpellBook.IsSpellKnown) == "function" then
        local ok, known = pcall(C_SpellBook.IsSpellKnown, spellID)
        if ok and known then return true end
    end
    if type(C_SpellBook.IsSpellInSpellBook) == "function" then
        local bank = Enum and Enum.SpellBookSpellBank and Enum.SpellBookSpellBank.Player or 0
        local ok, inBook = pcall(C_SpellBook.IsSpellInSpellBook, spellID, bank, true)
        if ok and inBook then return true end
    end
    return false
end

-- The talents of this spec by lowercase name -> spell ID, built from the
-- active loadout's talent trees and kept until talents or the spec
-- change. The game looks a spell up by name only when it is known, so a
-- talent that is not taken is found here instead.
local talentNames

-- Forgets the talent names, so the next lookup reads the trees again.
function MS.ForgetTalentNames()
    talentNames = nil
end

-- Returns the talent names of the active loadout (an empty table when the
-- game gives no answer).
function MS.TalentNames()
    if talentNames then return talentNames end
    local names = {}
    pcall(function()
        if type(C_ClassTalents) ~= "table" or type(C_Traits) ~= "table" then return end
        local configID = C_ClassTalents.GetActiveConfigID()
        if not configID then return end
        local config = C_Traits.GetConfigInfo(configID)
        if type(config) ~= "table" or type(config.treeIDs) ~= "table" then return end
        for _, treeID in ipairs(config.treeIDs) do
            for _, nodeID in ipairs(C_Traits.GetTreeNodes(treeID) or {}) do
                local node = C_Traits.GetNodeInfo(configID, nodeID)
                for _, entryID in ipairs(type(node) == "table" and type(node.entryIDs) == "table" and node.entryIDs or {}) do
                    local entry = C_Traits.GetEntryInfo(configID, entryID)
                    local def = type(entry) == "table" and entry.definitionID and C_Traits.GetDefinitionInfo(entry.definitionID)
                    local spellID = type(def) == "table" and def.spellID
                    if type(spellID) == "number" and spellID > 0 then
                        local okName, name = pcall(C_Spell.GetSpellName, spellID)
                        if okName and type(name) == "string" and name ~= "" then
                            local key = name:lower()
                            if names[key] == nil then names[key] = spellID end
                        end
                    end
                end
            end
        end
    end)
    talentNames = names
    return names
end

-- Returns { spellID, iconID, name, known } for a spell name or ID, or nil
-- when the game does not recognize it. A name the game does not know (a
-- talent that is not taken) is looked up among this spec's talents.
function MS.ResolveSpell(identifier)
    if identifier == nil then return nil end
    if type(C_Spell) ~= "table" or type(C_Spell.GetSpellInfo) ~= "function" then return nil end
    local ok, info = pcall(C_Spell.GetSpellInfo, identifier)
    if (not ok or type(info) ~= "table") and type(identifier) == "string" then
        local id = MS.TalentNames()[identifier:lower()]
        if id then ok, info = pcall(C_Spell.GetSpellInfo, id) end
    end
    if not ok or type(info) ~= "table" or not info.spellID or not info.iconID then return nil end
    return { spellID = info.spellID, iconID = info.iconID, name = info.name, known = IsKnown(info.spellID) }
end

-- Returns what the macro body needs: "fix" and the spell to show when no
-- spell it names is known; "known" when one is (the game already shows
-- that spell); "unknown" when none of the names is a spell the game
-- recognizes.
function MS.Judge(body)
    local first
    for _, identifier in ipairs(MS.ParseMacroSpells(body)) do
        local spell = MS.ResolveSpell(identifier)
        if spell then
            if spell.known then return "known", spell end
            first = first or spell
        end
    end
    if first then return "fix", first end
    return "unknown"
end

--------------------------------------------------------------------------
-- Finding the action buttons
-- Blizzard's bars and Dominos are found by button name. Bars built on
-- LibActionButton-1.0 (Bartender4 and others) or ElvUI's own copy of it
-- (LibActionButton-1.0-ElvUI) are found through each library's list of
-- every button it made.
--------------------------------------------------------------------------

-- Each entry is a button name prefix and how many numbered buttons to try.
-- Dominos numbers all its buttons in one run, so it gets a longer range.
MS.BAR_PREFIXES = {
    { "ActionButton", 12 },
    { "MultiBarBottomLeftButton", 12 },
    { "MultiBarBottomRightButton", 12 },
    { "MultiBarLeftButton", 12 },
    { "MultiBarRightButton", 12 },
    { "MultiBar5Button", 12 },
    { "MultiBar6Button", 12 },
    { "MultiBar7Button", 12 },
    { "MultiBar8Button", 12 },
    { "DominosActionButton", 200 },
}

MS.LIBRARIES = { "LibActionButton-1.0", "LibActionButton-1.0-ElvUI" }

-- Returns the loaded button libraries (none, one or both).
local function ButtonLibraries()
    local libs = {}
    if type(LibStub) ~= "table" and type(LibStub) ~= "function" then return libs end
    for _, major in ipairs(MS.LIBRARIES) do
        local ok, lib = pcall(LibStub, major, true)
        if ok and type(lib) == "table" and type(lib.GetAllButtons) == "function" then
            libs[#libs + 1] = lib
        end
    end
    return libs
end

-- Returns every action button found, each once.
function MS.BuildButtonList()
    local list, seen = {}, {}
    local function add(btn)
        if type(btn) == "table" and not seen[btn] then
            seen[btn] = true
            list[#list + 1] = btn
        end
    end
    for _, entry in ipairs(MS.BAR_PREFIXES) do
        for i = 1, entry[2] do add(_G[entry[1] .. i]) end
    end
    for _, lib in ipairs(ButtonLibraries()) do
        local ok, buttons = pcall(lib.GetAllButtons, lib)
        if ok and type(buttons) == "table" then
            for btn in pairs(buttons) do add(btn) end
        end
    end
    return list
end

-- Returns the button's icon texture, or nil.
local function IconOf(btn)
    if type(btn.icon) == "table" then return btn.icon end
    if type(btn.GetName) == "function" then
        local ok, name = pcall(btn.GetName, btn)
        if ok and type(name) == "string" then return _G[name .. "Icon"] end
    end
    return nil
end
MS.IconOf = IconOf

-- Returns the action slot the button shows, or nil.
local function SlotOf(btn)
    if type(btn.action) == "number" then return btn.action end
    if type(btn.GetAttribute) == "function" then
        local ok, action = pcall(btn.GetAttribute, btn, "action")
        if ok and type(action) == "number" then return action end
    end
    return nil
end
MS.SlotOf = SlotOf

-- Returns the macro index in the slot, or nil when it holds no macro. For
-- a macro the game can place, the second value of GetActionInfo is the
-- spell or item the macro uses, not the macro, so the macro is found by
-- the name the slot shows.
local function MacroInSlot(slot)
    if not slot or type(GetActionInfo) ~= "function" then return nil end
    local ok, actionType, id, subType = pcall(GetActionInfo, slot)
    if not ok or actionType ~= "macro" then return nil end
    if type(C_ActionBar) == "table" and type(C_ActionBar.GetActionText) == "function"
        and type(GetMacroIndexByName) == "function" then
        local ok2, name = pcall(C_ActionBar.GetActionText, slot)
        if ok2 and type(name) == "string" and name ~= "" then
            local ok3, index = pcall(GetMacroIndexByName, name)
            if ok3 and type(index) == "number" and index > 0 then return index end
        end
    end
    if id and (subType == nil or subType == "" or subType == "macro") then return id end
    return nil
end

--------------------------------------------------------------------------
-- Changing a button
-- fixed[btn] holds { slot, macro, spellID, iconID } for each button this
-- module has changed. Every other button keeps the game's own icon and
-- tooltip. A bar that redraws a button puts the game's icon back, so the
-- spell icon is put back right after: on the button's OnShow, on the
-- button libraries' OnButtonUpdate callback, and a moment after the
-- events that redraw the game's bars.
--------------------------------------------------------------------------

local fixed = setmetatable({}, { __mode = "k" })
local tooltipHooked = setmetatable({}, { __mode = "k" })
local showHooked = setmetatable({}, { __mode = "k" })
MS.needsHooks = false

-- Returns the fix stored for the button, or nil.
function MS.FixFor(btn)
    return fixed[btn]
end

-- Returns the spell ID the button shows in its tooltip, or nil.
function MS.SpellFor(btn)
    local f = fixed[btn]
    return f and f.spellID
end

-- Returns true while the button's slot still holds the macro it was
-- changed for.
local function StillFixed(btn)
    local f = fixed[btn]
    if not f then return false end
    if SlotOf(btn) ~= f.slot or MacroInSlot(f.slot) ~= f.macro then
        -- The check of every bar gives the button its own icon back.
        MS.RequestRescan()
        return false
    end
    return true
end

-- Puts the spell icon, darkened, on the button.
local function ApplyIcon(btn)
    local f = fixed[btn]
    local icon = IconOf(btn)
    if not f or not icon then return end
    pcall(icon.SetTexture, icon, f.iconID)
    pcall(icon.SetDesaturated, icon, true)
    pcall(icon.Show, icon)
end

-- Puts the spell icon back on a changed button the bar has just redrawn.
local function Reapply(btn)
    if MS.disabled or not MS.IsOn() then return end
    if StillFixed(btn) then ApplyIcon(btn) end
end
MS.Reapply = Reapply

-- Puts the spell icon back a moment after the bar has redrawn the button
-- (after the bar's own handler has run).
local function ReapplySoon(btn)
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(0, function() Reapply(btn) end)
    else
        Reapply(btn)
    end
end

-- Hooks the button once where its bar redraws it: OnShow, the mouse
-- moving on and off it (some bars redraw the icon then), and the
-- button's own Update method when it has one.
local function HookShow(btn)
    if showHooked[btn] or type(btn.HookScript) ~= "function" then return end
    showHooked[btn] = true
    btn:HookScript("OnShow", Reapply)
    btn:HookScript("OnEnter", ReapplySoon)
    btn:HookScript("OnLeave", ReapplySoon)
    if type(btn.Update) == "function" and type(hooksecurefunc) == "function" then
        pcall(hooksecurefunc, btn, "Update", function(self) if fixed[self] then Reapply(self) end end)
    end
end

-- Shows the spell's tooltip on a changed button. The game's tooltip must
-- already belong to the button, so nothing shows when the game (or the bar
-- addon) chose not to show a tooltip.
local showingSpell = false
local function ShowSpellTooltip(tip, btn)
    if showingSpell or MS.disabled or not MS.IsOn() or not StillFixed(btn) then return end
    if type(tip) ~= "table" or type(tip.SetSpellByID) ~= "function" then return end
    if type(tip.IsOwned) == "function" and not tip:IsOwned(btn) then return end
    showingSpell = true
    pcall(tip.SetSpellByID, tip, fixed[btn].spellID)
    showingSpell = false
end

-- The game rebuilds a button's tooltip from the action again and again
-- while it is shown, so the spell's tooltip is put back each time from
-- the game's own tooltip post-call. Where the game has no tooltip
-- post-calls, the button's OnEnter shows it once instead.
local function HookTooltip(btn)
    if MS.tooltipPostCall or tooltipHooked[btn] or type(btn.HookScript) ~= "function" then return end
    tooltipHooked[btn] = true
    btn:HookScript("OnEnter", function(self) ShowSpellTooltip(GameTooltip, self) end)
end

-- Adds the tooltip post-call once.
function MS.AddTooltipPostCall()
    if MS.tooltipPostCall then return true end
    local processor = TooltipDataProcessor
    if type(processor) ~= "table" or type(processor.AddTooltipPostCall) ~= "function" then return false end
    local ok = pcall(processor.AddTooltipPostCall, processor.AllTypes or "ALL", function(tip)
        if tip ~= GameTooltip or showingSpell or type(tip.GetOwner) ~= "function" then return end
        local owner = tip:GetOwner()
        if owner and fixed[owner] then ShowSpellTooltip(tip, owner) end
    end)
    MS.tooltipPostCall = ok and true or false
    return MS.tooltipPostCall
end

-- Adds the button libraries' OnButtonUpdate callback once per library.
local libsHooked = {}
function MS.AddLibraryCallbacks()
    for _, lib in ipairs(ButtonLibraries()) do
        if not libsHooked[lib] and type(lib.RegisterCallback) == "function" then
            libsHooked[lib] = true
            pcall(lib.RegisterCallback, MS, "OnButtonUpdate", function(_, btn)
                if type(btn) == "table" and fixed[btn] then Reapply(btn) end
            end)
        end
    end
end

-- Gives the button back the game's own icon.
local function Restore(btn)
    local f = fixed[btn]
    fixed[btn] = nil
    local icon = IconOf(btn)
    if not icon then return end
    pcall(icon.SetDesaturated, icon, false)
    local slot = f and f.slot or SlotOf(btn)
    if slot and type(C_ActionBar) == "table" and type(C_ActionBar.GetActionTexture) == "function" then
        local ok, texture = pcall(C_ActionBar.GetActionTexture, slot)
        if ok and texture then pcall(icon.SetTexture, icon, texture) end
    end
end

-- Checks one button. Returns the macro index, the macro name, the result
-- ("fix", "known" or "unknown") and the spell, or nil when the button
-- holds no macro.
function MS.ProcessButton(btn)
    if type(btn) ~= "table" then return nil end
    local slot = SlotOf(btn)
    local macro = MacroInSlot(slot)
    if not macro then
        if fixed[btn] then Restore(btn) end
        return nil
    end
    local ok, name, _, body = pcall(GetMacroInfo, macro)
    if not ok then
        if fixed[btn] then Restore(btn) end
        return nil
    end
    local result, spell = MS.Judge(body)
    if result == "fix" then
        if InCombat() then
            MS.needsHooks = MS.needsHooks or not showHooked[btn]
                or (not MS.tooltipPostCall and not tooltipHooked[btn])
        else
            HookShow(btn)
            HookTooltip(btn)
        end
        fixed[btn] = { slot = slot, macro = macro, spellID = spell.spellID, iconID = spell.iconID }
        ApplyIcon(btn)
    elseif fixed[btn] then
        Restore(btn)
    end
    return macro, name, result, spell
end

--------------------------------------------------------------------------
-- Checking every bar
-- MS.found lists each macro on the bars once, for the tab: { macro, name,
-- result, spell, buttons }.
--------------------------------------------------------------------------

MS.found = {}

-- Checks every button, or gives every changed button back its own icon
-- while the fix is off for this character.
function MS.RescanAll()
    if MS.disabled then return end
    local found, byMacro = {}, {}
    if MS.IsOn() then
        for _, btn in ipairs(MS.BuildButtonList()) do
            local ok, macro, name, result, spell = pcall(MS.ProcessButton, btn)
            if ok and macro then
                local entry = byMacro[macro]
                if entry then
                    entry.buttons = entry.buttons + 1
                else
                    entry = { macro = macro, name = name, result = result, spell = spell, buttons = 1 }
                    byMacro[macro] = entry
                    found[#found + 1] = entry
                end
            end
        end
        table.sort(found, function(a, b) return tostring(a.name) < tostring(b.name) end)
    else
        for btn in pairs(fixed) do pcall(Restore, btn) end
    end
    MS.found = found
    if type(MS.RefreshTab) == "function" then pcall(MS.RefreshTab) end
end

-- Returns the number of buttons changed right now.
function MS.FixedCount()
    local n = 0
    for _ in pairs(fixed) do n = n + 1 end
    return n
end

-- Several events can arrive at once (one per bar slot at login), so a
-- check waits MS.WAIT seconds and runs once for all of them.
MS.WAIT = 0.1
local rescanPending = false

-- Asks for a check of every bar shortly.
function MS.RequestRescan()
    if MS.disabled or rescanPending then return end
    rescanPending = true
    if type(C_Timer) == "table" and type(C_Timer.After) == "function" then
        C_Timer.After(MS.WAIT, function()
            rescanPending = false
            MS.RescanAll()
        end)
    else
        rescanPending = false
        MS.RescanAll()
    end
end

-- Turns the fix on or off for this character and checks the bars.
function MS.SetOn(on)
    InitDB()
    NyxKnacksMacroCharDB.enabled = on and true or false
    MS.RequestRescan()
end

--------------------------------------------------------------------------
-- Events
-- A module turned off in /knacks unregisters its events and changes
-- nothing. Button hooks are added only out of combat; a button found in
-- combat gets them when combat ends. The button libraries' callbacks are
-- added at each loading screen, since bar addons can load after NyxKnacks.
--------------------------------------------------------------------------

local RESCAN_EVENTS = {
    "PLAYER_ENTERING_WORLD", "PLAYER_TALENT_UPDATE", "TRAIT_CONFIG_UPDATED",
    "PLAYER_SPECIALIZATION_CHANGED", "SPELLS_CHANGED", "UPDATE_MACROS",
    "ACTIONBAR_SLOT_CHANGED", "ACTIONBAR_PAGE_CHANGED", "UPDATE_BONUS_ACTIONBAR",
    "UPDATE_SHAPESHIFT_FORM", "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR",
    "SPELL_UPDATE_ICON", "UPDATE_POSSESS_BAR", "PET_STABLE_UPDATE", "PET_STABLE_SHOW",
}

local events = CreateFrame("Frame")
MS.eventFrame = events
events:RegisterEvent("ADDON_LOADED")
for _, ev in ipairs(RESCAN_EVENTS) do events:RegisterEvent(ev) end
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(self, event, arg1)
    if event == "ADDON_LOADED" then
        if arg1 ~= ADDON_NAME then return end
        InitDB()
        if not NK:IsEnabled("macro") then
            MS.disabled = true
            self:UnregisterAllEvents()
            return
        end
        MS.AddTooltipPostCall()
    elseif MS.disabled then
        return
    elseif event == "PLAYER_ENTERING_WORLD" then
        MS.ForgetTalentNames()
        MS.AddLibraryCallbacks()
        MS.RequestRescan()
    elseif event == "PLAYER_REGEN_ENABLED" then
        if MS.needsHooks then
            MS.needsHooks = false
            MS.RequestRescan()
        end
    else
        if event == "TRAIT_CONFIG_UPDATED" or event == "PLAYER_TALENT_UPDATE" or event == "PLAYER_SPECIALIZATION_CHANGED" then
            MS.ForgetTalentNames()
        end
        MS.RequestRescan()
    end
end)

--------------------------------------------------------------------------
-- Slash commands
-- /msf with nothing after it opens the NyxKnacks window on this tab.
--------------------------------------------------------------------------

-- Prints the command list.
local function PrintHelp()
    Print("commands (/msf):")
    print("  /msf: open the Macro Spell Fix tab")
    print("  /msf on|off: turn the fix on or off for this character")
    print("  /msf status: show whether it is on and how many buttons it changed")
    print("  /msf rescan: check every action bar now")
end

SLASH_NYXKNACKS_MACRO1 = "/msf"
SlashCmdList["NYXKNACKS_MACRO"] = function(msg)
    if MS.disabled then
        print(TURNED_OFF)
        return
    end
    InitDB()
    msg = strtrim((msg or ""):lower())
    if msg == "" then
        NK:OpenTab("macro")
    elseif msg == "on" then
        MS.SetOn(true)
        Print("on for this character.")
    elseif msg == "off" then
        MS.SetOn(false)
        Print("off for this character. Macro buttons show the game's own icons again.")
    elseif msg == "status" then
        Print(("%s for this character; %d button(s) changed."):format(MS.IsOn() and "on" or "off", MS.FixedCount()))
    elseif msg == "rescan" then
        MS.RequestRescan()
        Print("checking every action bar.")
    else
        PrintHelp()
    end
end
