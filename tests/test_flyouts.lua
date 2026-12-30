-- Usage: texlua test_flyouts.lua <addon dir>
-- Flyouts: a family button laid over an action bar slot opening a column of the same family.
-- Checks: off by default, item sorting by family (language-independent), best item first,
-- poisons main hand / off-hand, class spell families, secure snippets compile and behave,
-- slot key bound once (no UPDATE_BINDINGS loop), combat: only visuals change and the rebuild
-- waits, Blizzard's buttons never written, release, placing mode, missing templates.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end

M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
_G.GetTime = function() return 100 end
_G.UIParent = M.New("Frame", "UIParent", nil)

-- Secure frames: attributes, frame refs, protected geometry/attributes in combat.
local SECURE = { SecureHandlerClickTemplate = true, SecureHandlerEnterLeaveTemplate = true, SecureActionButtonTemplate = true }
local created, attrWrites, wraps = {}, {}, {}
local baseCreate = _G.CreateFrame
_G.CreateFrame = function(kind, name, parent, template)
    local f = baseCreate(kind, name, parent)
    f._template = template
    f._attrs, f._refs = {}, {}
    if template and SECURE[template] then f._protected = true end
    function f:SetAttribute(key, value)
        if self._protected and M.combat then error("ADDON_ACTION_BLOCKED: SetAttribute " .. tostring(key)) end
        self._attrs[key] = value
        attrWrites[#attrWrites + 1] = { frame = self, key = key, value = value }
    end
    function f:GetAttribute(key) return self._attrs[key] end
    function f:SetFrameRef(label, ref) self._refs[label] = ref end
    function f:GetFrameRef(label) return self._refs[label] end
    function f:SetParent(p)
        if self._protected and M.combat then error("ADDON_ACTION_BLOCKED: SetParent") end
        self._parent = p
    end
    function f:SetIgnoreParentAlpha(on) self._ignoreParentAlpha = on end
    function f:SetFrameLevel(l) self._level = l end
    function f:GetFrameLevel() return self._level or 1 end
    function f:RegisterForClicks(...) self._clicks = { ... } end
    function f:RegisterAutoHide(t) self._autohide = t end
    function f:AddToAutoHide(other) self._autohideWith = other end
    function f:Hide() self._shown = false; self._autohide = nil end
    if kind == "Cooldown" then
        function f:SetCooldown(s, d) self._cd = { s, d } end
        function f:SetCooldownFromDurationObject(o) self._cdObject = o end
        function f:Clear() self._cd = nil end
    end
    created[#created + 1] = f
    return f
end
_G.SecureHandlerWrapScript = function(frame, script, header, pre, post)
    wraps[#wraps + 1] = { frame = frame, script = script, header = header, pre = pre, post = post }
end
local overrides, overrideCalls, clears = {}, 0, 0
_G.SetOverrideBindingClick = function(owner, prio, key, button)
    overrideCalls = overrideCalls + 1
    overrides[key] = button
end
_G.ClearOverrideBindings = function(owner)
    clears = clears + 1
    for key, button in pairs(overrides) do if button == owner:GetName() then overrides[key] = nil end end
end
local bindings = { ACTIONBUTTON3 = { "3" } }
_G.GetBindingKey = function(command) local b = bindings[command]; if b then return b[1], b[2] end end
_G.GameTooltip = M.New("Frame", "GameTooltip", nil)
_G.RANGE_INDICATOR = "●"

-- Action bars: Blizzard's protected buttons with actionButtons.
local function Bar(name, n)
    local bar = M.New("Frame", name, nil, { protected = true }); _G[name] = bar
    bar.actionButtons = {}
    for i = 1, n do
        local b = M.New("Button", name .. "Button" .. i, bar, { protected = true, w = 45, h = 45 })
        b.HotKey = M.New("FontString", name .. "HotKey" .. i, b); b.HotKey._text = tostring(i)
        b.commandName = name == "MainActionBar" and ("ACTIONBUTTON" .. i) or nil
        bar.actionButtons[i] = b
    end
    return bar
end
local main = Bar("MainActionBar", 12)
Bar("MultiBarBottomLeft", 12)
-- The vehicle/override bar, hidden until a vehicle shows it.
local vehicle = M.New("Frame", "OverrideActionBar", nil, { protected = true }); _G.OverrideActionBar = vehicle
vehicle._shown = false

-- Character, bags and items.
local class, level = "MAGE", 30
_G.UnitClass = function(unit) if unit == "player" then return "Mage", class end return "Warrior", "WARRIOR" end
_G.UnitLevel = function() return level end
local SPELLS = { [433] = "Food", [430] = "Drink", [746] = "First Aid", [439] = "Healing Potion", [437] = "Restore Mana",
    [3561] = "Teleport: Stormwind", [10059] = "Portal: Stormwind", [5504] = "Conjure Water", [587] = "Conjure Food",
    [883] = "Call Pet" }
local known = { [3561] = true, [5504] = true, [587] = true }
-- id -> { class, subclass, spell, minLevel, ilvl }
local ITEMS = {
    [159] = { 0, 5, "Drink", 1, 5 },     -- Refreshing Spring Water
    [1179] = { 0, 5, "Drink", 15, 25 },  -- Ice Cold Milk
    [1645] = { 0, 5, "Drink", 35, 45 },  -- Moonberry Juice (too high for level 30)
    [4599] = { 0, 0, "Food", 25, 35 },   -- generic subclass, still food by its spell
    [1251] = { 0, 7, "First Aid", 1, 1 },
    [858] = { 0, 1, "Healing Potion", 3, 13 },
    [3383] = { 0, 2, "Elixir", 12, 22 },
    [6947] = { 0, 0, "Instant Poison", 20, 20 },
    [2589] = { 7, 0, nil, 0, 5 },        -- Linen Cloth: not a consumable
    [9999] = { 0, 0, nil, 1, 1 },        -- generic consumable with no use spell: left alone
}
local bags = { [0] = { 159, 1179, 1645, 4599, 1251, 858, 3383, 6947, 2589, 9999 } }
local counts = { [159] = 20, [1179] = 5, [1645] = 4, [4599] = 10, [1251] = 3, [858] = 2, [3383] = 1, [6947] = 15, [2589] = 7, [9999] = 1 }
_G.C_Container = {
    GetContainerNumSlots = function(bag) return bags[bag] and #bags[bag] or 0 end,
    GetContainerItemID = function(bag, slot) return bags[bag] and bags[bag][slot] end,
    GetItemCooldown = function(id) return 90, id == 858 and 60 or 0, 1 end,
}
_G.C_Item = {
    GetItemInfoInstant = function(id) local d = ITEMS[id]; if d then return id, "", "", "", 1000 + id, d[1], d[2] end end,
    GetItemSpell = function(id) local d = ITEMS[id]; if d and d[3] then return d[3], 1 end end,
    GetItemInfo = function(id) local d = ITEMS[id]; if d then return "Item" .. id, "link", 1, d[5], d[4] end end,
    GetItemCount = function(id) return counts[id] or 0 end,
    GetItemNameByID = function(id) return "Item" .. id end,
}
local durationObject = { kind = "duration" }
_G.C_Spell = {
    GetSpellName = function(id) return SPELLS[id] end,
    GetSpellTexture = function(id) return 2000 + id end,
    GetSpellCooldownDuration = function() return durationObject end,
    GetSpellCooldown = function() return { startTime = M.SECRET, duration = M.SECRET } end,
}
_G.C_SpellBook = { IsSpellKnown = function(id) return known[id] == true end }

M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
M.Fire("PLAYER_LOGIN"); M.Flush()
local mod = R.modules.flyouts
local db = R.GetDB().flyouts
ok(mod ~= nil, "flyouts module registered")
ok(db.enabled == false and next(db.slots) == nil, "off by default, no flyout placed")
ok(next(mod.records) == nil, "nothing created while off")
local inProfiles = false
for _, s in ipairs(R.profileSections) do if s == "flyouts" then inProfiles = true end end
ok(inProfiles, "flyouts are part of profiles")

-- Sorting into families.
ok(mod.Classify(159) == "drink" and mod.Classify(1179) == "drink", "drinks by their use spell")
ok(mod.Classify(4599) == "food", "food with a generic subclass found by its spell")
ok(mod.Classify(1251) == "bandages", "bandages")
ok(mod.Classify(858) == "potions", "potions")
ok(mod.Classify(3383) == "elixirs", "elixirs by subclass")
ok(mod.Classify(6947) == "poisons", "poisons by item ID")
ok(mod.Classify(5512) == "potions", "healthstones with potions")
ok(mod.Classify(2589) == nil and mod.Classify(9999) == nil, "cloth and unknown consumables stay out")


-- Place a drink flyout on main bar slot 3.
db.enabled = true
db.slots["MainActionBar:3"] = "drink"
local blizz = main.actionButtons[3]
M.log = {}
R.ApplySection("flyouts"); M.Flush()
local rec = mod.records["MainActionBar:3"]
ok(rec ~= nil, "a record for the assigned slot")
local master, fly = rec.master, rec.fly
ok(master._template == "SecureHandlerClickTemplate" and fly._template == "SecureHandlerEnterLeaveTemplate", "secure family button and column")
ok(master._parent == blizz, "family button hangs from the action button it covers, like the game's flyouts")
ok(master._parent ~= main, "not straight from the bar (the bar sizes itself from its direct frames)")
ok(master._ignoreParentAlpha == true, "keeps its own alpha (the covered button is faded with mouseover)")
ok(master._points[1] and master._points[1][2] == blizz, "laid exactly over the slot")
ok(blizz._scripts.OnHide and blizz._scripts.OnShow, "watches the covered button showing and hiding")
-- The covered button hides (an empty slot with "Always show buttons" off): moved to the holder.
blizz._shown = false; blizz._scripts.OnHide(blizz); M.Flush()
local holder = mod.holders.MainActionBar
ok(holder and master._parent == holder and holder._parent == main, "hidden button: hangs from the bar's holder")
ok(holder._w == 1 and holder._h == 1 and holder._points[1] and holder._points[1][1] == "CENTER", "holder is 1x1 at the bar's centre")
ok(master._points[1] and master._points[1][2] == blizz, "still laid over its slot")
-- In combat a change only waits for the end of combat (no protected SetParent).
M.combat = true
blizz._shown = true
local okCombat = pcall(blizz._scripts.OnShow, blizz); M.Flush()
ok(okCombat and master._parent == holder, "combat: nothing moved, no blocked action")
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(master._parent == blizz, "after combat: back on the button")
local okWhere = pcall(R.FlyoutCommand, "where")
ok(okWhere, "/ruif fly where runs")
ok(master._points[1][2] == blizz and master._points[2][2] == blizz, "laid over the Blizzard button")
ok((master._level or 0) > 1, "above the Blizzard button")
local touched = false
for _, entry in ipairs(M.log) do if entry.object:match("^MainActionBar") then touched = true end end
ok(not touched, "Blizzard's bar and buttons are never moved")
for _, w in ipairs(attrWrites) do if w.frame == blizz then touched = true end end
ok(not touched, "no attribute written on Blizzard's button")
local slot1, slot2 = rec.slots[1].button, rec.slots[2] and rec.slots[2].button
ok(slot1._template == "SecureActionButtonTemplate", "entries are secure action buttons")
ok(slot1._attrs.type == "item" and slot1._attrs.item == "item:1179", "best drink first (highest level you can use)")
ok(slot2 and slot2._attrs.item == "item:159", "then the lower one")
ok(rec.slots[3] == nil, "a drink above your level is left out")
ok(slot1._shown and slot2._shown, "entries shown")
ok(rec.skin.count._text == "5", "family button shows the best item's count")
ok(rec.skin.hotkey._text == "3", "family button shows the slot's key text")
ok(overrides["3"] == master:GetName(), "the slot's key opens the flyout")
local callsBefore = overrideCalls
M.Fire("UPDATE_BINDINGS"); M.Flush(); M.Flush()
R.ApplySection("flyouts"); M.Flush()
ok(overrideCalls == callsBefore, "bindings rewritten only when keys change (no UPDATE_BINDINGS loop)")
-- 1.6.0: a vehicle bar takes the main bar's keys while it is up; they come back with the main bar.
local function Vehicle(on)
    vehicle._shown = on
    local script = vehicle._scripts[on and "OnShow" or "OnHide"]
    if script then script(vehicle) end
    M.Flush()
end
Vehicle(true)
ok(overrides["3"] == nil, "in a vehicle the key goes to the vehicle's bar, not to the hidden flyout")
Vehicle(false)
ok(overrides["3"] == master:GetName(), "out of it the key opens the flyout again")
ok(fly._points[1][1] == "BOTTOM" and fly._points[1][2] == master and fly._points[1][3] == "TOP", "column opens upwards and touches the button")
ok(fly._h == 2 * (45 + 4) + 3 and fly._w == 45 + 6, "column sized for two entries")

-- Secure snippets behave: click opens and closes, the game's auto-hide closes it after the
-- pointer leaves, the slot key toggles without auto-hide, use closes on release.
local function Run(body, env)
    local fn = assert(load(body, "snippet", "t", setmetatable(env, { __index = _G })))
    return fn()
end
fly:Hide()
Run(master._attrs._onclick, { self = master, button = "LeftButton", down = false })
ok(fly._shown, "click opens the column")
ok(fly._autohide == 0.4 and fly._autohideWith == master, "opened with the mouse: auto-hide covers button and column")
Run(master._attrs._onclick, { self = master, button = "LeftButton", down = false })
ok(not fly._shown, "second click closes it")
ok(overrides["3"] == master:GetName(), "slot key bound to the button")
Run(master._attrs._onclick, { self = master, button = "HOTKEY", down = false })
ok(fly._shown and fly._autohide == nil, "opened with the key: no auto-hide (the pointer is elsewhere)")
Run(fly._attrs._onenter, { self = fly })
ok(fly._autohide == 0.4 and fly._autohideWith == master, "pointer reaching the column arms the auto-hide")
Run(master._attrs._onclick, { self = master, button = "HOTKEY", down = false })
ok(not fly._shown, "the key closes it again")
local slotClick
for _, w in ipairs(wraps) do if w.frame == slot1 and w.script == "OnClick" then slotClick = w end end
fly:Show()
local _, message = Run(slotClick.pre, { self = slot1, control = fly, button = "LeftButton", down = true })
ok(message ~= nil, "using an entry asks for the post step")
Run(slotClick.post, { self = slot1, control = fly, message = message, button = "LeftButton", down = true })
ok(fly._shown, "the press itself does not close (the action runs on release)")
Run(slotClick.post, { self = slot1, control = fly, message = message, button = "LeftButton", down = false })
ok(not fly._shown, "after the release the column closes")
-- Snippets compile as Lua (the restricted environment is Lua).
local snippets = 0
local bodies = { master._attrs._onclick, fly._attrs._onenter }
for _, w in ipairs(wraps) do bodies[#bodies + 1] = w.pre; bodies[#bodies + 1] = w.post end
for _, body in pairs(bodies) do
    if body then snippets = snippets + 1; assert(load(body), "snippet does not compile: " .. body) end
end
ok(snippets >= 6, "every snippet compiles")

-- Open on mouseover: entering the button opens; a click while hovering keeps it open.
local masterEnter
for _, w in ipairs(wraps) do if w.frame == master and w.script == "OnEnter" then masterEnter = w end end
fly:Hide()
Run(masterEnter.pre, { self = master, control = master })
ok(not fly._shown, "mouseover does nothing while the option is off")
db.hoverOpen = true
R.ApplySection("flyouts"); M.Flush()
ok(master._attrs.hoveropen == true, "option reaches the secure button")
Run(masterEnter.pre, { self = master, control = master })
ok(fly._shown and fly._autohide == 0.4, "mouseover opens the column, closing on its own after leaving")
Run(master._attrs._onclick, { self = master, button = "LeftButton", down = false })
ok(fly._shown, "a click while hovering keeps it open")
db.hoverOpen = false
R.ApplySection("flyouts"); M.Flush()
ok(master._attrs.hoveropen == nil, "off again: back to click to open")
assert(load(masterEnter.pre))

-- Show on mouseover: invisible until the pointer reaches a flyout of that bar.
fly:Hide()
db.mouseoverShow = true
R.ApplySection("flyouts"); M.Flush()
ok(master._alpha == 0, "show on mouseover: the button starts invisible")
ok(blizz._alpha == 0, "the Blizzard button under it does not show through")
function master:IsMouseOver() return true end
master._scripts.OnEnter(master)
ok(master._alpha == 1, "the pointer on it shows it")
master.IsMouseOver = nil
master._scripts.OnLeave(master); M.Flush()
ok(master._alpha == 0, "leaving hides it again")
fly:Show(); fly._scripts.OnShow(fly)
ok(master._alpha == 1, "an open column keeps it shown (also opened with the key)")
fly:Hide(); fly._scripts.OnHide(fly); M.Flush()
ok(master._alpha == 0, "column closed: hidden again")
local okCombatFade = pcall(function()
    M.combat = true
    function master:IsMouseOver() return true end
    master._scripts.OnEnter(master)
    master.IsMouseOver = nil
    master._scripts.OnLeave(master); M.Flush()
    M.combat = false
end)
M.combat = false
ok(okCombatFade and master._alpha == 0, "works in combat (alpha only)")
-- 1.4.1: Blizzard setting the covered button's alpha again is undone at once.
db.mouseoverShow = true
R.ApplySection("flyouts"); M.Flush()
blizz:SetAlpha(1)
ok(blizz._alpha == 0, "Blizzard re-showing the covered button is undone (it never peeks through)")
-- 1.4.1: Edit Mode open: flyouts visible and click-through, so the bar can be grabbed.
local editMode = M.New("Frame", "EditModeManagerFrame", nil); _G.EditModeManagerFrame = editMode
editMode._shown = true
R.ApplySection("flyouts"); M.Flush()
ok(master._mouse == false, "Edit Mode open: the flyout lets the pointer through")
ok(master._alpha == 1, "Edit Mode open: shown in full even with Show on mouseover")
editMode._shown = false
R.ApplySection("flyouts"); M.Flush()
ok(master._mouse == true and master._alpha == 0, "Edit Mode closed: clickable and invisible again")
db.mouseoverShow = false
R.ApplySection("flyouts"); M.Flush()
ok(master._alpha == 1 and blizz._alpha == 1, "option off: button and Blizzard button visible again")
blizz:SetAlpha(0.5)
ok(blizz._alpha == 0.5, "after that, Blizzard's own alpha is left alone")
blizz:SetAlpha(1)

-- A second flyout: each family button closes the other columns.
db.slots["MainActionBar:4"] = "food"
R.ApplySection("flyouts"); M.Flush()
local rec2 = mod.records["MainActionBar:4"]
ok(rec2 and rec2.slots[1].button._attrs.item == "item:4599", "food flyout with generic-subclass food")
ok(master._attrs.peers == 1 and master._refs.peer1 == rec2.fly, "peers linked so only one column is open")
fly:Show(); rec2.fly:Hide()
Run(rec2.master._attrs._onclick, { self = rec2.master, button = "LeftButton", down = false })
ok(rec2.fly._shown and not fly._shown, "opening one closes the other")

-- Combat: a new item in the bags waits; counts follow at once; nothing protected written.
M.combat = true
counts[1179] = 4
bags[0][#bags[0] + 1] = 8766 -- Morning Glory Dew, looted in combat
ITEMS[8766] = { 0, 5, "Drink", 25, 35 }; counts[8766] = 10
local writesBefore = #attrWrites
local okCombat = pcall(function() M.Fire("BAG_UPDATE_DELAYED"); M.Flush() end)
ok(okCombat, "bag update in combat raises no error")
ok(#attrWrites == writesBefore, "no attribute written in combat")
ok(rec.skin.count._text == "4", "count updated in combat")
ok(slot1._attrs.item == "item:1179", "entries unchanged until combat ends")
ok(R.deferred.flyouts == true, "the rebuild waits for the end of combat")
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(slot1._attrs.item == "item:8766", "after combat the new, better drink leads")
ok(rec.slots[3] and rec.slots[3].button._attrs.item == "item:159", "the others follow")

-- Cooldowns: items read directly; spells handed over as a duration object.
fly:Show(); mod:RefreshOpen(rec)
ok(rec2.skin.cooldown ~= nil, "cooldown widget present")

-- Mage spells; a spell family with nothing learned is not shown.
db.slots["MultiBarBottomLeft:1"] = "portals"
db.slots["MultiBarBottomLeft:2"] = "pet" -- hunter family on a mage: ignored
R.ApplySection("flyouts"); M.Flush()
local prec = mod.records["MultiBarBottomLeft:1"]
ok(prec and prec.slots[1].button._attrs.type == "spell" and prec.slots[1].button._attrs.spell == "Teleport: Stormwind",
    "known teleport cast by name (highest rank)")
ok(prec.slots[2] == nil, "unknown portal left out")
ok(mod.records["MultiBarBottomLeft:2"] == nil, "another class's family is not shown")
ok(prec.skin.cooldown._cdObject == durationObject, "spell cooldown passed as a duration object (never read)")
ok(rec.skin.hotkey ~= nil, "hotkey text on family buttons")

-- Rogue poisons.
class = "ROGUE"
db.slots["MultiBarBottomLeft:3"] = "poisons"
R.ApplySection("flyouts"); M.Flush()
local pz = mod.records["MultiBarBottomLeft:3"]
local pb = pz and pz.slots[1].button
ok(pb and pb._attrs.type == "macro" and pb._attrs.macrotext == "/use item:6947\n/use 16", "left click: poison on the main hand")
ok(pb and pb._attrs.type2 == "macro" and pb._attrs.macrotext2 == "/use item:6947\n/use 17", "right click: off-hand")
ok(mod.records["MultiBarBottomLeft:1"] == nil, "mage portals gone on a rogue")

-- Smaller column buttons: the slot button keeps its size, the entries shrink.
db.slotScale = 0.6
R.ApplySection("flyouts"); M.Flush()
ok(rec.slots[1].button._w == 27 and rec.slots[1].button._h == 27, "column buttons at 60% of the slot (45 -> 27)")
ok(rec.fly._w == 27 + 6, "column narrows with them")
ok(rec.master._points[1][2] ~= nil, "family button still covers its slot")
db.slotScale = 5
R.ApplySection("flyouts"); M.Flush()
ok(db.slotScale == 1 and rec.slots[1].button._w == 45, "size kept between 50% and 100%")

-- 1.4.1: a slot past the bar's number of icons (Edit Mode) shows no flyout.
main.numButtonsShowable = 8
R.ApplySection("flyouts"); M.Flush()
ok(mod.records["MainActionBar:3"] ~= nil, "slot 3 inside 8 icons: shown")
db.slots["MainActionBar:10"] = "drink"
R.ApplySection("flyouts"); M.Flush()
ok(mod.records["MainActionBar:10"] == nil, "slot 10 past 8 icons: not shown")
ok(mod.skipped["MainActionBar:10"] ~= nil, "and /ruif fly scan says why")
main.numButtonsShowable = 12
R.ApplySection("flyouts"); M.Flush()
ok(mod.records["MainActionBar:10"] ~= nil, "back to 12 icons: shown again")
db.slots["MainActionBar:10"] = nil
main.numButtonsShowable = nil
R.ApplySection("flyouts"); M.Flush()
-- 1.4.1: the same slot gets the same button name every session (fixed order).
local names = {}
for key, record in pairs(mod.records) do names[#names + 1] = key end
table.sort(names)
local prev = 0
local ordered = true
for _, key in ipairs(names) do
    local index = tonumber(mod.records[key].master:GetName():match("%d+$"))
    if index < prev then ordered = false end
    prev = index
end
ok(ordered or #names < 2, "button names follow bar and slot order")

-- Direction.
db.direction = "left"
R.ApplySection("flyouts"); M.Flush()
ok(rec.fly._points[1][1] == "RIGHT" and rec.fly._points[1][3] == "LEFT", "column can open to the left")

-- Shift-drag moves the button onto another slot: it takes that slot and its size.
local shift = false
_G.IsShiftKeyDown = function() return shift end
local function Drag(rec_, target)
    local m = rec_.master
    function m:StartMoving() self._moving = true end
    function m:StopMovingOrSizing() self._moving = false end
    local hovered = target and main.actionButtons[target]
    if hovered then function hovered:IsMouseOver() return true end end
    m._scripts.OnDragStart(m)
    local moved = m._moving
    m._scripts.OnDragStop(m); M.Flush()
    if hovered then hovered.IsMouseOver = nil end
    return moved
end
ok(not Drag(rec, 7), "plain drag does not move it")
ok(db.slots["MainActionBar:3"] == "drink", "slot unchanged without Shift")
shift = true
M.combat = true
ok(not Drag(rec, 7), "no moving in combat")
M.combat = false
-- During the drag: our own grid over every slot, empty ones drawn, the target lit.
main.actionButtons[9]:Hide() -- an empty slot Blizzard hides
do
    local m = rec.master
    function m:StartMoving() self._moving = true end
    function m:StopMovingOrSizing() self._moving = false end
    m._scripts.OnDragStart(m)
    local ghosts = mod.ghosts
    ok(ghosts["MainActionBar:9"] and ghosts["MainActionBar:9"]._shown and ghosts["MainActionBar:9"].bg._shown,
        "dragging shows empty slots like Blizzard's grid")
    ok(ghosts["MainActionBar:5"] and not ghosts["MainActionBar:5"].bg._shown, "filled slots keep their icon (highlight only)")
    local b9 = main.actionButtons[9]
    function b9:IsMouseOver() return true end
    mod:UpdateDropHighlight(rec)
    ok(ghosts["MainActionBar:9"].glow._shown, "the slot under the pointer lights up")
    main.actionButtons[9].IsMouseOver = nil
    mod:UpdateDropHighlight(rec)
    ok(not ghosts["MainActionBar:9"].glow._shown, "and goes dark when the pointer leaves it")
    m._scripts.OnDragStop(m); M.Flush()
    ok(not ghosts["MainActionBar:9"]._shown, "grid hidden after the drop")
    ok(db.slots["MainActionBar:3"] == "drink", "dropped on nothing: still on slot 3")
end
main.actionButtons[9]:Show()
rec = mod.records["MainActionBar:3"]
ok(Drag(rec, 7), "Shift-drag starts moving")
ok(db.slots["MainActionBar:7"] == "drink" and db.slots["MainActionBar:3"] == nil, "dropped on slot 7: the flyout moves there")
local moved = mod.records["MainActionBar:7"]
ok(moved and moved.master._points[1][2] == main.actionButtons[7], "laid over the new slot, with its size")
ok(db.positions == nil, "no free position kept")
Drag(moved, 4)
ok(db.slots["MainActionBar:4"] == "drink" and db.slots["MainActionBar:7"] == "food", "dropped on another flyout: they swap")
local back = mod.records["MainActionBar:4"]
Drag(back, nil)
ok(db.slots["MainActionBar:4"] == "drink", "dropped on nothing: back to its slot")
ok(back.master._points[1][2] == main.actionButtons[4], "re-anchored to its slot")
-- Put things back for the tests below.
db.slots["MainActionBar:7"], db.slots["MainActionBar:4"] = nil, "food"
db.slots["MainActionBar:3"] = "drink"
R.ApplySection("flyouts"); M.Flush()
rec = mod.records["MainActionBar:3"]; master = rec.master
shift = false

-- Release: removing a slot hides its button and frees its key.
db.slots["MainActionBar:3"] = nil
R.ApplySection("flyouts"); M.Flush()
ok(mod.records["MainActionBar:3"] == nil and not master._shown, "removed flyout hidden")
ok(overrides["3"] == nil, "its key goes back to the action button")
ok(master._parent == UIParent, "released button leaves the bar")

-- A burst of cooldown events in one frame is one refresh (1.6.0).
local refreshes, realRefresh = 0, mod.RefreshAll
mod.RefreshAll = function(...) refreshes = refreshes + 1; return realRefresh(...) end
for _ = 1, 5 do M.Fire("SPELL_UPDATE_COOLDOWN") end
M.Fire("BAG_UPDATE_COOLDOWN"); M.Flush()
ok(refreshes == 1, "six cooldown events in a frame: one refresh (" .. refreshes .. ")")
M.Fire("SPELL_UPDATE_COOLDOWN"); M.Flush()
ok(refreshes == 2, "the next one refreshes again")
mod.RefreshAll = realRefresh

-- Turning the feature off hides everything.
db.enabled = false
R.ApplySection("flyouts"); M.Flush()
ok(next(mod.records) == nil, "off: every flyout released")
db.enabled = true

-- Placing mode.
local okPlace = pcall(R.StartFlyoutPlacing)
ok(okPlace and mod:Placing(), "placing mode starts out of combat")
M.combat = true
M.Fire("PLAYER_REGEN_DISABLED")
ok(not mod:Placing(), "combat ends placing mode")
M.combat = false
R.FlyoutCommand("clear")
ok(next(db.slots) == nil, "/ruif fly clear removes every flyout")
local okScan = pcall(R.FlyoutCommand, "scan")
ok(okScan, "/ruif fly scan runs")
-- 1.6.0: a fight also ends placing when no flyout is placed yet (the first one, or after removing
-- the last): the marks stayed over the action bars and took every click during the fight.
local function Marks()
    local n = 0
    for _, f in ipairs(created) do if rawget(f, "edge") and rawget(f, "label") and f._shown then n = n + 1 end end
    return n
end
local opened, realOpen = 0, R.OpenOptions
R.OpenOptions = function() opened = opened + 1 end
local options = M.New("Frame", "RaimkUIForeverOptions", nil); _G.RaimkUIForeverOptions = options
R.StartFlyoutPlacing()
ok(mod:Placing() and Marks() == 24 and not mod:Active(), "placing the very first flyout: every slot marked (" .. Marks() .. ")")
M.Fire("PLAYER_REGEN_DISABLED"); M.combat = true; M.Flush()
ok(not mod:Placing() and Marks() == 0, "a fight ends it and frees the bars (" .. Marks() .. " marks left)")
ok(opened == 0, "and opens no window in the middle of the fight")
M.combat = false
db.slots["MainActionBar:5"] = "drink"; R.ApplySection("flyouts"); M.Flush()
R.StartFlyoutPlacing()
for _, f in ipairs(created) do
    if rawget(f, "edge") and f._points[1] and f._points[1][2] == main.actionButtons[5] then f._scripts.OnClick(f, "RightButton") end
end
M.Flush()
ok(next(db.slots) == nil and mod:Placing(), "the last flyout removed while placing")
M.Fire("PLAYER_REGEN_DISABLED"); M.Flush()
ok(not mod:Placing() and Marks() == 0, "a fight ends that too")
options._shown = true
R.StartFlyoutPlacing(); options._shown = false; mod:StopPlacing()
ok(opened == 1, "finished by the player: back to the options window")
ok(next(M.events.PLAYER_REGEN_DISABLED or {}) == nil or not mod:Active(), "nothing keeps listening once placed")
R.OpenOptions = realOpen; _G.RaimkUIForeverOptions = nil

-- Without the secure helpers the module stays out of the way.
_G.SecureHandlerWrapScript = nil
db.slots["MainActionBar:5"] = "drink"
local okMissing = pcall(function() R.ApplySection("flyouts"); M.Flush() end)
ok(okMissing and mod.records["MainActionBar:5"] == nil, "missing secure templates: nothing built, no error")

io.write(string.format("\n%d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
