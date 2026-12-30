-- Usage: texlua test_review_160.lua <addon dir>
-- Faults found in the full code review of 1.6.0, one section each: Dark Mode recolours the
-- cast bars, the cast shield comes back with Native, profile names cut between letters, old
-- and out-of-range values in a profile, group crowd control refused in combat, a graphics
-- value that cannot be undone keeps its backup, frames waiting on blocked reads when combat
-- starts, upgrade arrows and two-handers, late item data, and bank
-- tabs that report no slots.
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
local castBar = M.BuildCastBar("PlayerCastingBarFrame", nil, false) -- its icon never shows
_G.UIParent = M.New("Frame", "UIParent", nil)

-- Graphics settings: Brightness can be made to refuse, Contrast to stick.
local cvars, refuse = { Contrast = "55", Brightness = "50", maxFPS = "150", useMaxFPS = "1" }, {}
rawset(_G, "C_CVar", {
    GetCVarInfo = function(name)
        if cvars[name] == nil then error("unknown cvar") end
        return cvars[name], cvars[name], false, false, false, false, false
    end,
    GetCVarBool = function() return false end,
    SetCVar = function(name, value)
        if refuse[name] and refuse[name](tostring(value)) then return false end
        cvars[name] = tostring(value); return true
    end,
})

-- Group frames, and aura containers the game refuses while `M.noContainers` is set.
local party = M.New("Frame", "CompactPartyFrame", nil); _G.CompactPartyFrame = party
local member = M.New("Button", "CompactPartyFrameMember1", nil, { protected = true, w = 72, h = 36 })
member.unit = "player"; party.memberUnitFrames = { member }
_G.CompactUnitFrame_SetUnit = function(frame, unit) frame.unit = unit end
local baseCreate, tries = _G.CreateFrame, 0
_G.CreateFrame = function(kind, name, parent, template)
    if kind == "AuraContainer" then
        tries = tries + 1
        if M.noContainers then error("blocked") end
    end
    return baseCreate(kind, name, parent)
end

-- Bags: one item per slot of the backpack; the bank has tab 6.
local ITEMS = {
    { loc = "INVTYPE_WEAPON", level = 30 }, { loc = "INVTYPE_SHIELD", level = 25 },
    { loc = "INVTYPE_2HWEAPON", level = 45 }, { loc = "INVTYPE_HOLDABLE", level = 60 },
    { loc = "INVTYPE_HEAD", level = 20 },
}
local WORN = {}
for i, item in ipairs(ITEMS) do item.id, item.link = i, "|Hitem:" .. i .. "::|h[I]|h" end
local byLink = {}
for _, item in ipairs(ITEMS) do byLink[item.link] = item end
for _, loc in ipairs({ "INVTYPE_2HWEAPON", "INVTYPE_WEAPON", "INVTYPE_SHIELD", "INVTYPE_HEAD" }) do
    byLink["worn:" .. loc] = { id = 900, loc = loc }
end
local bankSlots = 2
_G.Enum.BagIndex = { Backpack = 0, CharacterBankTab_1 = 6 }
_G.Enum.BankType = { Character = 0, Account = 2 }
_G.C_Bank = { CanViewBank = function(t) return t == 0 end, FetchPurchasedBankTabIDs = function(t) return t == 0 and { 6 } or {} end }
_G.NUM_TOTAL_BAG_FRAMES = 0
_G.C_Container = {
    GetContainerNumSlots = function(bag) return bag == 0 and #ITEMS or bag == 6 and bankSlots or 0 end,
    GetContainerNumFreeSlots = function() return 0, 0 end,
    GetBagName = function() return "Backpack" end,
    GetContainerItemInfo = function(bag, slot)
        if bag == 6 then return slot <= bankSlots and slot == 1 and { itemID = 77, stackCount = 3, hyperlink = "x" } or nil end
        local item = bag == 0 and ITEMS[slot]
        return item and { itemID = item.id, hyperlink = item.link, quality = 1, stackCount = 1 } or nil
    end,
    GetContainerItemQuestInfo = function() return { isQuestItem = false, isActive = false } end,
    SetItemSearch = function() end,
}
_G.ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end,
    CreateFromEquipmentSlot = function(_, s) return { equip = s } end }
_G.C_Item = {
    GetItemInfoInstant = function(link) local i = byLink[link]; return i.id, "t", "s", i.loc, 1, 2, 0 end,
    GetCurrentItemLevel = function(at)
        if at.equip then return WORN[at.equip] and WORN[at.equip].level end
        return not M.bagLevelsLate and ITEMS[at.slot] and ITEMS[at.slot].level or nil
    end,
    GetItemSpell = function() return nil end, GetItemQualityColor = function() return 1, 1, 1 end,
}
_G.C_PlayerInfo = { CanUseItem = function() return true end }
_G.GetInventoryItemLink = function(_, slot) return WORN[slot] and ("worn:" .. WORN[slot].loc) or nil end
_G.GetInventorySlotInfo = function() return nil end
local dualWield = false
_G.CanDualWield = function() return dualWield end
_G.GetMoney = function() return 0 end
_G.GetMoneyString = function() return "0" end
_G.NUM_CONTAINER_FRAMES = 1
local bagFrame = M.New("Frame", "ContainerFrame1", nil); _G.ContainerFrame1 = bagFrame
local slots = {}
for i = 1, #ITEMS do
    slots[i] = M.New("Button", "ContainerFrame1Item" .. i, bagFrame)
    slots[i].GetBagID = function() return 0 end
    slots[i].GetID = function() return i end
end
bagFrame.EnumerateValidItems = function(self)
    return function(_, i) i = i + 1; if slots[i] then return i, slots[i] end end, self, 0
end
bagFrame.UpdateItems = function() end

M.Sandbox()
local _, files = M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
R.GetDB().pvp.groupCC = true
-- 1. Group crowd control refused in combat (a reload mid-fight) is asked for again after it.
M.noContainers, M.combat = true, true
M.Fire("PLAYER_LOGIN"); M.Flush()
R.modules.pvp:Apply(); M.Flush()
local record = R.modules.pvp.records[member]
ok(record and not record.cc and tries > 0, "in combat the game refuses the crowd control box")
local before = tries
M.Fire("GROUP_ROSTER_UPDATE"); M.Flush()
ok(tries == before, "and it is not asked for again and again during the fight")
M.noContainers, M.combat = false, false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
-- The simulator's plain frame takes no aura group, so a new request is what can be seen here.
ok(tries > before, "after combat the box is asked for again")
R.GetDB().pvp.groupCC = false; R.ApplySection("pvp"); M.Flush()
local db = R.GetDB()

-- 2. Dark Mode recolours the cast bar's metal.
R.SetCastBarStyle("slim"); R.ApplySection("castBars"); M.Flush()
local function Metal()
    for _, region in ipairs(castBar._regions) do
        if type(region._file) == "string" and region._file:find("button%-") and region._shown then return region._color[1] end
    end
end
ok(Metal() == 1, "cast bar metal in its own colour without Dark Mode")
db.appearance.enabled, db.appearance.intensity = true, 0.88; R.ApplySection("appearance"); M.Flush()
ok(Metal() and Metal() < 0.9, "Dark Mode reaches the cast bar's metal at once (" .. tostring(Metal()) .. ")")
db.appearance.enabled = false; R.ApplySection("appearance"); M.Flush()
ok(Metal() == 1, "and leaves it at once")

-- 3. The shield of a bar whose icon never showed comes back with Native.
castBar:SetStatusBarTexture("ui-castingbar-uninterruptable")
ok(castBar.BorderShield:GetAlpha() == 0, "shield hidden while styled")
R.SetCastBarStyle("native"); R.ApplySection("castBars"); M.Flush()
ok(castBar.BorderShield:GetAlpha() == 1, "Native gives the shield back")

-- 4. Profiles.
local long = R.CleanProfileName(string.rep("a", 23) .. "ñandu")
ok(long == string.rep("a", 23), "a long name is never cut inside a letter")
ok(R.CleanProfileName(string.rep("ñ", 12)) == string.rep("ñ", 12), "24 bytes of accented letters are kept whole")
ok(R.CleanProfileName(string.rep("a", 23) .. " bc") == string.rep("a", 23), "no space left at the end of a cut name")
db.profiles.Old = { frames = { showNames = false }, appearance = { intensity = 7, tone = "pink" }, minimap = { alpha = 0.01 } }
R.UseProfile("Old"); M.Flush()
ok(db.frames.hidePlayerName == true and db.frames.hideTargetName == true, "an old profile's hidden names stay hidden")
ok(db.appearance.intensity == 1 and db.appearance.tone == "gray" and db.minimap.alpha == 0.35, "out-of-range values are brought back in range")
R.UseProfile("Default"); M.Flush()

-- 5. A value that cannot be put back keeps its backup.
local display = R.modules.graphicsDisplay
refuse.Brightness = function() return true end
refuse.Contrast = function(value) return value == "55" end
display:Select("look", "vivid"); M.Flush()
local backup = db.graphicsDisplay.look.backup
ok(cvars.Contrast == "60" and backup.Contrast == "55", "the original contrast is kept for another try")
ok(backup.Brightness == nil, "a value that never changed needs no backup")
refuse.Brightness, refuse.Contrast = nil, nil
display:Select("look", "None"); M.Flush()
ok(cvars.Contrast == "55" and next(backup) == nil, "Keep your own then puts it back")

-- 6. Unit frames waiting on blocked reads when combat starts are finished after it.
db.frames.enabled = true
M.secretAfterLoading = true
R.modules.frames:Apply()
local waiting = next(R.modules.frames.pendingUnits) ~= nil
M.combat = true; R.deferred.frames = nil; M.Flush()
ok(waiting and R.deferred.frames, "a retry that meets combat waits for its end")
M.combat, M.secretAfterLoading = false, false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(next(R.modules.frames.pendingUnits) == nil, "and the frame is finished then")

-- 7. Upgrade arrows and the two hands.
db.bags.upgradeArrow = true
local function Arrow(button)
    for _, child in ipairs(button._children) do
        for _, region in ipairs(child._regions) do if region._atlas == "bags-greenarrow" then return region._shown end end
    end
    return false
end
local function Wear(main, off)
    WORN[16], WORN[17] = main, off
    M.Fire("PLAYER_EQUIPMENT_CHANGED"); M.Flush()
end
R.ApplySection("bags"); M.Flush()
Wear({ loc = "INVTYPE_2HWEAPON", level = 40 })
ok(not Arrow(slots[1]), "two-hander worn: no arrow on a lower one-hander")
ok(not Arrow(slots[2]), "two-hander worn: no arrow on a lower shield")
ok(Arrow(slots[3]), "two-hander worn: arrow on a better two-hander")
ok(Arrow(slots[4]), "two-hander worn: arrow on a held item above it")
dualWield = true; Wear({ loc = "INVTYPE_2HWEAPON", level = 40 })
ok(not Arrow(slots[1]), "also for a character that can dual wield")
Wear({ loc = "INVTYPE_WEAPON", level = 40 })
ok(Arrow(slots[1]), "dual wield with the off hand free: arrow on a one-hander")
Wear({ loc = "INVTYPE_WEAPON", level = 40 }, { loc = "INVTYPE_WEAPON", level = 20 })
ok(Arrow(slots[1]), "better than the off-hand weapon: arrow")
Wear({ loc = "INVTYPE_WEAPON", level = 40 }, { loc = "INVTYPE_SHIELD", level = 20 })
ok(not Arrow(slots[1]) and Arrow(slots[2]), "shield worn: the one-hander compares with the main hand, the shield with the shield")
dualWield = false; Wear({ loc = "INVTYPE_WEAPON", level = 40 })
ok(not Arrow(slots[1]) and Arrow(slots[2]), "no dual wield: no arrow for a free off hand, but yes for a shield")

-- 8. Worn gear not loaded yet: the arrow comes once the game has it.
WORN[1] = { loc = "INVTYPE_HEAD" }; M.Fire("PLAYER_EQUIPMENT_CHANGED"); M.Flush()
ok(not Arrow(slots[5]), "worn helm not loaded: no guess")
WORN[1].level = 10; M.Fire("GET_ITEM_INFO_RECEIVED", 900); M.Flush()
ok(Arrow(slots[5]), "loaded: the arrow shows")
ok(next(M.events.GET_ITEM_INFO_RECEIVED or {}) == nil, "and nothing keeps listening for item data")

-- 9. The same with the RaimkUI bag window on.
-- The window's buttons answer for their bag and slot, as the game's item button template does.
local meta = getmetatable(bagFrame)
local index = meta.__index
meta.__index = function(o, k)
    if k == "SetAttribute" then return function(self, key, v) rawset(self, "_attr_" .. key, v) end end
    if k == "SetID" then return function(self, id) rawset(self, "_id", id) end end
    if k == "GetBagID" and rawget(o, "_attr_bagid") then return function(self) return rawget(self, "_attr_bagid") end end
    if k == "GetID" and rawget(o, "_id") then return function(self) return rawget(self, "_id") end end
    return index(o, k)
end
M.bagLevelsLate = true
db.bags.window, db.bags.itemLevel = true, true
M.Fire("PLAYER_LEVEL_UP"); R.ApplySection("bags"); M.Flush()
local window = rawget(_G, "RaimkUIForeverBagWindow")
if window._scripts.OnShow then window._scripts.OnShow(window) end; M.Flush()
local rebuilds, realRebuild = 0, R.modules.bagWindow.Rebuild
R.modules.bagWindow.Rebuild = function(...) rebuilds = rebuilds + 1; return realRebuild(...) end
ok(window._shown and next(M.events.GET_ITEM_INFO_RECEIVED or {}) ~= nil, "window: levels not loaded, it waits for the item data")
M.bagLevelsLate = false
M.Fire("GET_ITEM_INFO_RECEIVED", 1); M.Flush()
ok(rebuilds == 1, "window: one repaint when the data arrives (" .. rebuilds .. ")")
ok(next(M.events.GET_ITEM_INFO_RECEIVED or {}) == nil, "window: and it stops listening")
rebuilds = 0
Wear({ loc = "INVTYPE_WEAPON", level = 5 })
ok(rebuilds == 1, "window: repainted when you change gear (" .. rebuilds .. ")")

-- 10. A bank tab that reports no slots keeps its saved counts.
db.bags.counts = true; R.ApplySection("bags"); M.Flush()
M.Fire("BANKFRAME_OPENED"); M.Flush()
local me = db.inventory.chars[R.CharacterKey()]
ok(me.bank[6] and me.bank[6][77] == 3, "the bank tab is read")
bankSlots = 0
M.Fire("BAG_UPDATE", 6); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(me.bank[6] and me.bank[6][77] == 3, "no slots reported: what was saved stays")

-- 11. Values the game hides: ask first whether it is hidden, compare afterwards (read from the code,
-- the simulator cannot tell). A colour's red is the first value of a possibly hidden colour.
local early, lines = {}, 0
for _, file in ipairs(files) do
    local f = assert(io.open(dir .. "/" .. file, "rb"))
    local number = 0
    for line in (f:read("*a"):gsub("\r", "") .. "\n"):gmatch("([^\n]*)\n") do
        number, lines = number + 1, lines + 1
        local code = line:gsub("%-%-.*", "")
        local wrong = code:find("%f[%w_]([%w_%.]+) [~=]= nil and not R%.Secret%(%1%)") or code:find("%f[%w_]([%w_%.]+) == nil or R%.Secret%(%1%)")
        if file:find("FrameColors") and code:find("%f[%w_]r [~=]= nil") and not code:find("R%.Secret%(r%).*%f[%w_]r [~=]= nil") then wrong = true end
        if wrong then early[#early + 1] = file .. ":" .. number end
    end
    f:close()
end
ok(lines > 5000 and #early == 0, "no possibly hidden value is compared before asking (" .. table.concat(early, ", ") .. ")")

local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
