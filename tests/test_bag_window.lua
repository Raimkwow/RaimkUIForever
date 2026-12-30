-- Usage: texlua test_bag_window.lua <addon dir>
-- RaimkUI bag window (1.6.0): off by default and nothing created; mirrors Blizzard's bag
-- state (open/close), keeps Blizzard's frames out of sight while on and gives them back when
-- off; sorts items into sections; a quiver and the keyring get their own sections; every
-- empty slot is shown; sections fold away with a click (saved); free slot count in the game's
-- own words; junk shows what it sells for; Dark Mode darkens the window like Blizzard's bags;
-- the portrait switches to the "by bag" view (each bag with its slots in place) and back;
-- nothing is read while closed; opening in combat touches nothing protected; the game's own bag
-- functions are never called (the game would refuse items used from the bags afterwards).
-- Phase 3: finer sections named by the game (potions, food, hearthstone, recipes), sections
-- side by side that wrap when a row is full, folded sections as wide as their title, and an
-- item level search ("200-300", ">250") for weapons and armour.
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

local ITEMS = {
    { link = "|Hitem:1::|h[Sword]|h", id = 1, loc = "INVTYPE_WEAPON", class = 2, quality = 3 },
    { link = "|Hitem:2::|h[Potion]|h", id = 2, loc = "", class = 0, quality = 1, count = 5 },
    { link = "|Hitem:3::|h[Bone]|h", id = 3, loc = "", class = 15, quality = 0 },
    { link = "|Hitem:4::|h[Claw]|h", id = 4, loc = "", class = 12, quality = 1, quest = true },
    { link = "|Hitem:5::|h[Ore]|h", id = 5, loc = "", class = 7, quality = 1, count = 20 },
    { link = "|Hitem:6::|h[Bag]|h", id = 6, loc = "INVTYPE_BAG", class = 1, quality = 1 },
    { link = "|Hitem:7::|h[Arrow]|h", id = 7, loc = "INVTYPE_AMMO", class = 6, quality = 1, count = 200 },
    { link = "|Hitem:8::|h[Key]|h", id = 8, loc = "", class = 13, quality = 1 },
}
-- bag 0: 5 slots, bag 1: 3 slots, bag 2: a 4-slot quiver, keyring (-2): 2 slots
local SIZE = { [0] = 5, [1] = 3, [2] = 4, [-2] = 2 }
local contents = { [0] = { 1, 2, 3, nil, 4 }, [1] = { 5, 6, nil }, [2] = { 7 }, [-2] = { 8 } }
local reads = 0
local byLink = {}
for _, item in ipairs(ITEMS) do byLink[item.link] = item end
_G.NUM_TOTAL_BAG_FRAMES = 2
_G.KEYRING_CONTAINER = -2
_G.C_ActionBar = { ShouldShowKeyring = function() return true end }
_G.GetKeyRingSize = function() return SIZE[-2] end
_G.C_Item = { GetItemInfoInstant = function(link) local i = byLink[link]; return i.id, "t", "s", i.loc, 1, i.class, i.sub or 0 end,
    -- The game's names for item classes and subclasses (a Spanish client).
    GetItemSubClassInfo = function(class, sub) return ({ ["0:1"] = "Pociones", ["0:5"] = "Comida y bebida" })[class .. ":" .. sub] end,
    GetItemClassInfo = function(class) return class == 9 and "Recetas" or nil end,
    -- 11th value: sell price (only the bone, the junk item, sells here).
    GetItemInfo = function(link) local i = byLink[link]; return "n", link, i.quality, 1, 1, "t", "s", 1, i.loc, 1, i.id == 3 and 25 or 0 end }
_G.NUM_FREE_SLOTS = "(%d libres)" -- a Spanish client
_G.C_NewItems = { IsNewItem = function() return false end, RemoveNewItem = function() end }
_G.C_Container = {
    GetContainerNumSlots = function(bag) return SIZE[bag] or 0 end,
    GetContainerNumFreeSlots = function(bag) return 0, bag == 2 and 1 or 0 end,
    GetBagName = function(bag) return ({ [0] = "Backpack", [1] = "Linen Bag", [2] = "Light Quiver", [3] = "Mesh Bag" })[bag] end,
    GetContainerItemInfo = function(bag, slot)
        reads = reads + 1
        local id = contents[bag] and contents[bag][slot]
        local i = id and ITEMS[id]
        if not i then return nil end
        return { hyperlink = i.link, quality = i.quality, stackCount = i.count or 1, iconFileID = 100 + i.id }
    end,
    GetContainerItemQuestInfo = function(bag, slot)
        local id = contents[bag] and contents[bag][slot]
        return { isQuestItem = id and ITEMS[id].quest or false, isActive = false }
    end,
    SetItemSearch = function() end, SortBags = function() end,
}
-- The game's own bag functions keep private notes its bag code reads later. Called from an addon
-- they leave its mark there, and after a visit to the bank the game refuses potions and food used
-- from the bags. Only the game may call them, so every call is written down. The two this window
-- used to call still answer as the game's do.
local GAME_ONLY = { "IsBagOpen", "IsAnyBagOpen", "OpenBag", "OpenBackpack", "OpenAllBags", "CloseBag", "CloseBackpack",
    "CloseAllBags", "ToggleBag", "ToggleBackpack", "ToggleAllBags", "UpdateContainerFrameAnchors", "ContainerFrame_UpdateAll",
    "ContainerFrameUtil_EnumerateContainerFrames", "ContainerFrameUtil_EnumerateBagFrames",
    "ContainerFrameUtil_GetShownFrameForID", "ContainerFrameUtil_GetItemButtonAndContainer" }
local called, answer = {}, {}
for _, name in ipairs(GAME_ONLY) do
    _G[name] = function(...)
        called[name] = (called[name] or 0) + 1
        if answer[name] then return answer[name](...) end
    end
end
_G.GetMoney = function() return 12345 end
_G.GetMoneyString = function(m) return tostring(m) end
-- Two bags open at once, as with separate bags.
local blizz = M.New("Frame", "ContainerFrame1", nil); _G.ContainerFrame1 = blizz
local blizz2 = M.New("Frame", "ContainerFrame2", nil); _G.ContainerFrame2 = blizz2
_G.NUM_CONTAINER_FRAMES = 2
local function Run(frame, script) if frame._scripts[script] then frame._scripts[script](frame) end end
local function BlizzardOpens() for _, f in ipairs({ blizz, blizz2 }) do f:Show(); Run(f, "OnShow") end end
local function BlizzardCloses() for _, f in ipairs({ blizz, blizz2 }) do f:Hide(); Run(f, "OnHide") end end
answer.IsBagOpen = function(bag) return (bag == 0 and blizz._shown) or (bag == 1 and blizz2._shown) end
answer.CloseAllBags = BlizzardCloses
BlizzardCloses()

M.Sandbox()
local _, files = M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
M.Fire("PLAYER_LOGIN"); M.Flush()
local db = R.GetDB().bags
ok(db.window == false, "the bag window is off by default")
BlizzardOpens(); M.Flush()
ok(rawget(_G, "RaimkUIForeverBagWindow") == nil and blizz._alpha == 1, "off: no window is made and Blizzard's bags stay as they are")
BlizzardCloses(); M.Flush()

-- Record what the window tells each slot (the mock's widgets ignore these calls).
local pointed = 0 -- times a button was told its bag or slot
local meta = getmetatable(blizz)
local index = meta.__index
meta.__index = function(o, k)
    if k == "SetMatchesSearch" then return function(self, m) rawset(self, "_matches", m) end end
    if k == "SetID" then return function(self, id) pointed = pointed + 1; rawset(self, "_id", id) end end
    if k == "SetAttribute" then return function(self, key, v) pointed = pointed + 1; rawset(self, "_attr_" .. key, v) end end
    if k == "RegisterForClicks" then return function(self, ...) rawset(self, "_clicks", table.concat({ ... }, ",")) end end
    return index(o, k)
end
db.window = true; R.ApplySection("bags"); M.Flush()
local win = rawget(_G, "RaimkUIForeverBagWindow")
ok(win ~= nil and not win._shown, "on: the window exists, closed while the bags are closed")
reads = 0
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(reads == 0, "closed: a bag update reads nothing")

BlizzardOpens(); M.Flush()
ok(win._shown, "Blizzard opens the bags: the window opens")
ok(blizz._alpha == 0 and blizz2._alpha == 0, "Blizzard's bag frames are kept out of sight")
blizz:Hide(); Run(blizz, "OnHide"); M.Flush()
ok(win._shown, "one bag closed, another still open: the window stays")
blizz:Show(); Run(blizz, "OnShow"); M.Flush()
if win._scripts.OnShow then win._scripts.OnShow(win) end; M.Flush()
local function Headers()
    local list, byLabel = {}, {}
    for _, child in ipairs(win.body._children) do
        if child._kind == "Button" and child._shown and child.text and type(child.text._text) == "string" then
            local label = child.text._text:match("^(%a[%a ]*%a)")
            list[#list + 1] = label; byLabel[label] = child
        end
    end
    return table.concat(list, ","), byLabel
end
local function ShownButtons()
    local n = 0
    for _, child in ipairs(win.body._children) do if child._shown and child._name:find("^RaimkUIForeverBagItem") then n = n + 1 end end
    return n
end
local joined, header = Headers()
ok(joined == "Quest,Equipment,Consumables,Trade Goods,Other,Junk,Light Quiver,Keyring,Empty",
    "sections in order (empty ones hidden), then the quiver, the keyring and the empty slots: " .. joined)
ok(header["Light Quiver"] and header["Light Quiver"].text._text:find("1/4", 1, true) ~= nil,
    "the quiver is named after the bag and counts its slots: " .. tostring(header["Light Quiver"] and header["Light Quiver"].text._text))
ok(header.Keyring and header.Keyring.text._text:find("1/2", 1, true) ~= nil, "the keyring has its own section with its slots")
ok(header.Empty and header.Empty.text._text:find("2", 1, true) ~= nil, "the empty slots section counts them")
ok(ShownButtons() == 14, "6 items + 2 empty slots + 4 quiver slots + 2 keyring slots (" .. ShownButtons() .. ")")
ok(win.free._text == "2 / 8 libres", "free slots count only the normal bags, in the game's own word: " .. tostring(win.free._text))
ok(header.Junk and header.Junk.text._text:find("25", 1, true) ~= nil, "the junk title shows what the junk sells for: " .. tostring(header.Junk and header.Junk.text._text))
ok(win.moneyFrame ~= nil, "the game's own money frame is in the window")

header.Keyring._scripts.OnClick(header.Keyring); M.Flush()
local _, after = Headers()
ok(db.collapsed.keyring == true and ShownButtons() == 12 and after.Keyring ~= nil,
    "a click folds the keyring away; its title stays to bring it back (" .. ShownButtons() .. ")")
ok(after.Keyring.icon._file == "Interface\\Buttons\\UI-PlusButton-Up", "a folded section shows the plus sign")
after.Keyring._scripts.OnClick(after.Keyring); M.Flush()
ok(db.collapsed.keyring == nil and ShownButtons() == 14, "another click brings the keyring back")

-- Dark Mode: the window's metal darkens like Blizzard's bags, and slots made later are looked at too.
local metal = win:CreateTexture(); metal:SetAtlas("_UI-Frame-Metal-EdgeTop")
local look = R.GetDB().appearance
look.enabled, look.panels = true, true
R.ApplySection("appearance"); M.Flush()
ok(metal._desat == 1 and metal._color[1] < 0.9, "Dark Mode darkens the window's frame art (" .. tostring(metal._color[1]) .. ")")
SIZE[3] = 2; contents[3] = {}; _G.NUM_TOTAL_BAG_FRAMES = 3
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(ShownButtons() == 16 and R.modules.appearance.rootCache[win.body] ~= nil,
    "a new bag adds slots and Dark Mode looks at the new slots (" .. ShownButtons() .. ")")
look.enabled = false
R.ApplySection("appearance"); M.Flush()
ok(metal._desat == 0 and metal._color[1] == 1, "Dark Mode off: the window's art is given back as it was")

-- By bag: a click on the portrait shows each bag like the quiver, empty slots in place.
ok(db.view == "type" and win.switch ~= nil, "the window starts sorted by type, with the portrait as the switch")
win.switch._scripts.OnClick(win.switch); M.Flush()
local byBag, bagHeader = Headers()
ok(db.view == "bag" and byBag == "Backpack,Linen Bag,Light Quiver,Mesh Bag,Keyring",
    "by bag: one section per bag in bag order, then the keyring: " .. byBag)
ok(bagHeader.Backpack and bagHeader.Backpack.text._text:find("4/5", 1, true) ~= nil
    and bagHeader["Mesh Bag"] and bagHeader["Mesh Bag"].text._text:find("0/2", 1, true) ~= nil,
    "each bag counts its used slots: " .. tostring(bagHeader.Backpack and bagHeader.Backpack.text._text))
ok(ShownButtons() == 16, "every slot of every bag is shown in place, empty ones too (" .. ShownButtons() .. ")")
ok(win.free._text == "4 / 10 libres", "free slots still count the normal bags: " .. tostring(win.free._text))
win.switch._scripts.OnClick(win.switch); M.Flush()
ok(db.view == "type" and (Headers()):find("^Quest,") ~= nil, "another click goes back to the sections by type")


local function SlotButton(bag, slot)
    for _, child in ipairs(win.body._children) do
        if child._shown and child._name:find("^RaimkUIForeverBagItem") and rawget(child, "_attr_bagid") == bag
            and rawget(child, "_id") == slot then return child end
    end
end
local function At(widget) local p = widget and widget._points[1]; return p and p[4], p and p[5] end
ITEMS[9] = { link = "|Hitem:9::|h[Healing Potion]|h", id = 9, loc = "", class = 0, sub = 1, quality = 1 }
ITEMS[10] = { link = "|Hitem:10::|h[Bread]|h", id = 10, loc = "", class = 0, sub = 5, quality = 1 }
ITEMS[11] = { link = "|Hitem:6948::|h[Hearthstone]|h", id = 6948, loc = "", class = 15, quality = 1 }
ITEMS[12] = { link = "|Hitem:12::|h[Recipe: Bread]|h", id = 12, loc = "", class = 9, quality = 1 }
for n = 9, 12 do byLink[ITEMS[n].link] = ITEMS[n] end
SIZE[3] = 4; contents[3] = { 9, 10, 11, 12 }
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
local fine, fineHeader = Headers()
ok(fine == "Hearthstone,Quest,Equipment,Pociones,Comida y bebida,Consumables,Trade Goods,Recetas,Other,Junk,Light Quiver,Keyring,Empty",
    "finer sections in the game's own names; the hearthstone by its own name: " .. fine)
-- 10 columns = 406 px. One-item sections are 37 px plus a 14 px gap: eight share the first row.
local x1, y1 = At(fineHeader.Recetas)
local x2, y2 = At(fineHeader.Other)
local x3, y3 = At(fineHeader.Junk)
ok(x1 == 357 and y1 == 0, "eight one-item sections share the first row (" .. tostring(x1) .. "," .. tostring(y1) .. ")")
ok(x2 == 0 and y2 == -69 and x3 == 51 and y3 == -69, "the ninth starts the next row (" .. tostring(x2) .. "," .. tostring(y2) .. ")")
local kx, ky = At(fineHeader.Keyring)
local ex, ey = At(fineHeader.Empty)
ok(kx == 276 and ky == -69, "the 4-slot quiver and the keyring fit beside them (" .. tostring(kx) .. ")")
ok(ex == 0 and ey == -138, "what does not fit wraps to a new row (" .. tostring(ex) .. "," .. tostring(ey) .. ")")
local qx, qy = At(SlotButton(2, 1))
ok(qx == 102 and qy == -91, "items sit under their own title (" .. tostring(qx) .. "," .. tostring(qy) .. ")")
ok(win.body._h == 201 and win._h == 297, "the window is as tall as its rows (" .. tostring(win.body._h) .. ")")
ok(fineHeader.Junk._w == 47 and fineHeader.Junk.text._w == 47, "a title is as wide as its section; longer ones end in ...")
ok(fineHeader.Junk.icon._shown == false, "an open section shows no sign")
-- Folded: the quiver becomes just its title (60 px of text here), and the rest moves up beside it.
rawset(fineHeader["Light Quiver"].text, "GetUnboundedStringWidth", function() return 60 end)
fineHeader["Light Quiver"]._scripts.OnClick(fineHeader["Light Quiver"]); M.Flush()
local _, folded = Headers()
kx, ky = At(folded.Keyring); ex, ey = At(folded.Empty)
ok(kx == 191 and ex == 283 and ey == -69 and folded["Light Quiver"].icon._shown == true,
    "a folded section is as wide as its title, with the plus sign (" .. tostring(kx) .. "," .. tostring(ex) .. ")")
ok(win.body._h == 132, "one row less (" .. tostring(win.body._h) .. ")")
folded["Light Quiver"]._scripts.OnClick(folded["Light Quiver"]); M.Flush()

-- Item level search: weapons and armour in range stay lit; the game's search is cleared meanwhile.
local searched, levelReads = {}, 0
C_Container.SetItemSearch = function(text) searched[#searched + 1] = text end
_G.ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
C_Item.GetCurrentItemLevel = function(location)
    levelReads = levelReads + 1
    local id = contents[location.bag] and contents[location.bag][location.slot]
    return id == 1 and 250 or 1
end
local function Search(text) win.search:SetText(text); win.search._scripts.OnTextChanged(win.search); M.Flush() end
Search("200-300")
ok(searched[#searched] == "", "a level range clears the game's own search")
ok(SlotButton(0, 1)._matches == true, "200-300 finds the sword of level 250")
ok(SlotButton(0, 2)._matches == false and SlotButton(3, 1)._matches == false and SlotButton(1, 2)._matches == false,
    "things that are not weapons or armour are dimmed")
ok(SlotButton(0, 4)._matches == true, "empty slots are never dimmed")
local levelsRead = levelReads
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(levelReads == levelsRead and SlotButton(0, 1)._matches == true, "levels are read once per search, not on every bag update")
Search(">250"); ok(SlotButton(0, 1)._matches == false, ">250 leaves the 250 sword out")
Search(">= 250"); ok(SlotButton(0, 1)._matches == true, ">= 250, with a space, finds it")
Search("<100"); ok(SlotButton(0, 1)._matches == false, "<100 does not")
Search("=250"); ok(SlotButton(0, 1)._matches == true, "=250 finds it")
Search("300-200"); ok(SlotButton(0, 1)._matches == true, "a range typed backwards works too")
Search("Sword")
ok(searched[#searched] == "Sword" and SlotButton(0, 2)._matches == true and SlotButton(0, 1)._matches == true,
    "words go back to the game's search, and nothing stays dimmed by level")
Search("200-")
ok(searched[#searched] == "200-", "half a range is still a normal search")
Search("")
-- The box says what it takes when it is wide enough; a narrow one keeps the plain word.
rawset(win.search, "Instructions", M.New("FontString", "SearchHint", win.search))
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(win.search.Instructions._text == "Search, or item level 200-300", "the search box tells it takes item levels")
db.columns = 6
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(win.search.Instructions._text == "Search", "a narrow window keeps the short word: " .. tostring(win.search.Instructions._text))
db.columns = 10
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()

-- Using an item is protected: buttons must be made before a fight and never change slot in one.
local function Made()
    local n = 0
    for _, child in ipairs(win.body._children) do if child._name:find("^RaimkUIForeverBagItem") then n = n + 1 end end
    return n
end
-- The mock's Hide runs no script, so the window's own is run by hand, as the game does.
local function Closed() if not win._shown then Run(win, "OnHide") end end
BlizzardCloses(); M.Flush(); Closed()
_G.NUM_TOTAL_BAG_FRAMES = 4; SIZE[4] = 2; contents[4] = {}
local before, keyringReads, keyringSize = Made(), 0, GetKeyRingSize
_G.GetKeyRingSize = function() keyringReads = keyringReads + 1; return keyringSize() end
reads = 0
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(Made() == before + 2 and reads == 0 and keyringReads == 0,
    "a new bag with the window closed: its buttons are made at once and no item is read (" .. Made() - before .. "," .. reads .. ")")
before, pointed = Made(), 0
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(Made() == before and pointed == 0, "the next bag update makes nothing")
SIZE[4] = 5
M.Fire("PLAYER_REGEN_DISABLED")
ok(Made() == before + 3, "a fight starts before the game tells of a bigger bag: its buttons are made first (" .. Made() - before .. ")")
M.combat = true
SIZE[4] = 6; before = Made()
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(Made() == before, "in combat a bag update makes no button")
SIZE[4] = 5
before, pointed = Made(), 0
local food = SlotButton(3, 2)
BlizzardOpens(); M.Flush()
if win._scripts.OnShow then win._scripts.OnShow(win) end; M.Flush()
food = SlotButton(3, 2)
contents[3][1], contents[3][3] = contents[3][3], contents[3][1]; contents[0][1] = nil
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
win.switch._scripts.OnClick(win.switch); M.Flush(); win.switch._scripts.OnClick(win.switch); M.Flush()
ok(Made() == before and pointed == 0 and food ~= nil and SlotButton(3, 2) == food,
    "in combat the window makes no buttons and gives none another slot (" .. Made() - before .. "," .. pointed .. ")")
SIZE[-2] = 3
M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
local late = SlotButton(-2, 3)
ok(late ~= nil and late._clicks == "LeftButtonUp", "a slot that appears in combat is shown, without the right click the game would refuse")
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
local real = SlotButton(-2, 3)
ok(real ~= nil and real ~= late and not late._shown and real._clicks == nil, "after the fight a normal button takes its place")
before = Made()
M.Fire("PLAYER_REGEN_DISABLED"); M.Fire("PLAYER_REGEN_ENABLED"); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(Made() == before, "later fights and updates make nothing new")

M.combat = true
BlizzardCloses(); M.Flush()
ok(not win._shown, "Blizzard closes the bags: the window closes (in combat too)")
BlizzardOpens(); M.Flush()
if win._scripts.OnShow then win._scripts.OnShow(win) end; M.Flush()
ok(win._shown, "opens in combat without touching anything protected")
-- Its X, in combat too: Blizzard's bags close with it, or the next key press would only close them.
win:Hide(); Run(win, "OnHide")
ok(not blizz._shown and not blizz2._shown, "closing the window closes every one of Blizzard's bags")
Run(blizz, "OnHide"); Run(blizz2, "OnHide"); M.Flush()
ok(not win._shown, "and it stays closed")
M.combat = false

BlizzardOpens(); M.Flush()
ok(win._shown and blizz._alpha == 0, "the next opening shows the window again")
-- Saved values the game refuses (a settings file edited by hand): defaults instead of no window.
local plainPoint, plainScale = win.SetPoint, win.SetScale
win.SetPoint = function(self, point, ...)
    if not point:find("^[TBLRC][OEI][PTFGN]") then error("SetPoint: unknown point") end
    return plainPoint(self, point, ...)
end
win.SetScale = function(self, scale)
    if type(scale) ~= "number" or scale ~= scale or scale <= 0 then error("SetScale: must be above 0") end
    return plainScale(self, scale)
end
db.windowPoint, db.windowScale = { "MIDDLE", "MIDDLE", 5, 5 }, 0
R.ApplySection("bags"); M.Flush()
ok(win._points[1] and win._points[1][1] == "BOTTOMRIGHT" and win._points[1][4] == -60, "a position the game refuses: the window goes to its usual place")
ok(win._scale == 0.7, "a size of 0 becomes the smallest one (" .. tostring(win._scale) .. ")")
db.windowPoint, db.windowScale = { "TOPLEFT", "TOPLEFT", 30, -40 }, 1.1
R.ApplySection("bags"); M.Flush()
ok(win._points[1][1] == "TOPLEFT" and win._points[1][4] == 30 and win._scale == 1.1, "a good position and size are used as saved")
win.SetPoint, win.SetScale = nil, nil
db.window = false; R.ApplySection("bags"); M.Flush()
ok(not win._shown and blizz._alpha == 1 and blizz2._alpha == 1, "off again: Blizzard's bags come back")
ok(not blizz._shown and not blizz2._shown, "and none is left open out of the screen")
BlizzardOpens(); M.Flush()
ok(not win._shown and blizz._alpha == 1 and blizz2._alpha == 1, "off: Blizzard's bags open normally and the window stays closed")
-- The option turned on but not applied yet (a fight holds it): Blizzard's bags still show, and
-- turned off again before it applies, none of them stays hidden.
blizz:Hide(); blizz2:Hide()
db.window = true
BlizzardOpens(); M.Flush()
ok(blizz._alpha == 1 and blizz2._alpha == 1 and not win._shown, "on but not applied yet: Blizzard's bags still show")
blizz:Hide(); blizz2:Hide()
db.window = false; R.ApplySection("bags"); M.Flush()
BlizzardOpens(); M.Flush()
ok(blizz._alpha == 1 and blizz2._alpha == 1, "off again before it applied: no bag left invisible")
blizz:Hide(); blizz2:Hide(); M.Flush()
local known = Made()
SIZE[4] = 8; M.Fire("BAG_UPDATE_DELAYED"); M.Fire("PLAYER_REGEN_DISABLED"); M.Flush()
ok(Made() == known, "off: bag updates and fights make nothing")
local names = {}
for name, times in pairs(called) do names[#names + 1] = name .. " x" .. times end
table.sort(names)
ok(#names == 0, "the game's own bag functions are never called " .. table.concat(names, ", "))
-- Nor does any other file of the addon call one, directly or through pcall (comments aside).
local calls = {}
for _, file in ipairs(files) do
    local f = assert(io.open(dir .. "/" .. file, "rb"))
    local code = f:read("*a"):gsub("%-%-[^\n]*", "")
    f:close()
    for _, name in ipairs(GAME_ONLY) do
        if code:find("%f[%w_]" .. name .. "%s*%(") or code:find("[Cc]all%(%s*" .. name .. "%f[^%w_]") then
            calls[#calls + 1] = file .. ": " .. name
        end
    end
end
ok(#files > 10 and #calls == 0, "no file of the addon calls them " .. table.concat(calls, ", "))

local blocked = 0
for _, entry in ipairs(M.log) do if entry.combat and not entry.blizzard then blocked = blocked + 1 end end
ok(blocked == 0, "no protected frame moved in combat")
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
