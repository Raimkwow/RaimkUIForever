-- Usage: texlua test_bags_items.lua <addon dir>
-- Bags module (1.6.0): every extra off by default; item level only on gear; upgrade arrow
-- only when better than what is worn and wearable; junk veil, usable mark, quality border;
-- quest glow (starters pulse); turning off clears; item facts cached per link; Blizzard's
-- buttons get no keys of ours; quest bag uses the game flag, gives back only its own flag,
-- waits for combat and reports a missing bag.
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

-- Bag contents: [slot] = item. Bag 0, slots 1-8.
local LINKS = {
    sword = { link = "|Hitem:1::|h[Sword]|h", id = 1, loc = "INVTYPE_WEAPONMAINHAND", level = 30, quality = 3 },
    helm = { link = "|Hitem:2::|h[Helm]|h", id = 2, loc = "INVTYPE_HEAD", level = 10, quality = 2 },
    plate = { link = "|Hitem:3::|h[Plate]|h", id = 3, loc = "INVTYPE_CHEST", level = 40, quality = 3, cannotUse = true },
    potion = { link = "|Hitem:4::|h[Potion]|h", id = 4, loc = "", quality = 1, spell = "Healing" },
    junk = { link = "|Hitem:5::|h[Bone]|h", id = 5, loc = "", quality = 0 },
    worthless = { link = "|Hitem:6::|h[Note]|h", id = 6, loc = "", quality = 0, noValue = true },
    starter = { link = "|Hitem:7::|h[Letter]|h", id = 7, loc = "", quality = 1, quest = { questID = 99, isActive = false, isQuestItem = false } },
    questItem = { link = "|Hitem:8::|h[Claw]|h", id = 8, loc = "", quality = 1, quest = { isQuestItem = true, isActive = false } },
    ring = { link = "|Hitem:9::|h[Ring]|h", id = 9, loc = "INVTYPE_FINGER", level = 5, quality = 2 },
}
local bag = { "sword", "helm", "plate", "potion", "junk", "worthless", "starter", "questItem", "ring" }
local byLink, byID = {}, {}
for _, item in pairs(LINKS) do byLink[item.link] = item; byID[item.id] = item end
local equippedLevels = { [16] = 20, [1] = 15, [5] = 10, [11] = 3 } -- 12 (second ring) empty
local instantCalls = 0

_G.ItemLocation = {
    CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end,
    CreateFromEquipmentSlot = function(_, s) return { equip = s } end,
}
_G.C_Item = {
    GetItemInfoInstant = function(link)
        instantCalls = instantCalls + 1
        local item = byLink[link]; return item.id, "t", "s", item.loc, 1, 0, 0
    end,
    GetCurrentItemLevel = function(location)
        if location.equip then return equippedLevels[location.equip] end
        local item = LINKS[bag[location.slot]]; return item and item.level
    end,
    GetItemSpell = function(link) local item = byLink[link]; return item.spell end,
    GetItemQualityColor = function(q) return 0.1 * q, 0.2, 0.3 end,
}
_G.C_PlayerInfo = { CanUseItem = function(id) return not byID[id].cannotUse end }
_G.GetInventoryItemLink = function(_, slot) return equippedLevels[slot] and "|Hitem:100::|h[Worn]|h" or nil end
_G.GetInventorySlotInfo = function() return nil end

-- Bag flags (Enum.BagSlotFlags.ClassQuestItems = 32, BagConstantsDocumentation).
local flags, bagSlots = {}, { [1] = 16, [2] = 16, [3] = 16, [4] = 0 }
local flagWrites = 0
_G.C_Container = {
    GetContainerItemInfo = function(b, s)
        local item = LINKS[bag[s]]
        if b ~= 0 or not item then return nil end
        return { hyperlink = item.link, quality = item.quality, hasNoValue = item.noValue == true, stackCount = 1 }
    end,
    GetContainerItemQuestInfo = function(b, s)
        local item = LINKS[bag[s]]
        return item and item.quest or { isQuestItem = false, isActive = false }
    end,
    GetContainerNumSlots = function(b) return bagSlots[b] or 0 end,
    GetBagSlotFlag = function(b, f) return flags[b .. ":" .. f] == true end,
    SetBagSlotFlag = function(b, f, v)
        if M.combat then error("ADDON_ACTION_BLOCKED") end
        flagWrites = flagWrites + 1; flags[b .. ":" .. f] = v and true or nil
    end,
    SortBags = function() end,
}
_G.Enum.BagSlotFlags = { ClassQuestItems = 32 }

-- One Blizzard container frame (ContainerFrameMixin): buttons, EnumerateValidItems, UpdateItems.
local frame = M.New("Frame", "ContainerFrame1", nil); _G.ContainerFrame1 = frame
_G.NUM_CONTAINER_FRAMES = 1
local buttons = {}
for i = 1, #bag do
    local b = M.New("Button", "ContainerFrame1Item" .. i, frame)
    b.GetBagID = function() return 0 end
    b.GetID = function() return i end
    buttons[i] = b
end
-- Blizzard's own quality frame (IconBorder) on the helm and its icon, as in ItemButtonTemplate.
buttons[2].icon = M.New("Texture", "ContainerFrame1Item2IconTexture", buttons[2])
buttons[2].IconBorder = M.New("Texture", "ContainerFrame1Item2IconBorder", buttons[2])
buttons[2].IconBorder:SetAtlas("auctionhouse-itemicon-border-white")
local function Keys(t) local n = 0; for k in pairs(t) do if type(k) == "string" then n = n + 1 end end; return n end
local keysBefore = {}
for i, b in ipairs(buttons) do keysBefore[i] = Keys(b) end
frame.EnumerateValidItems = function(self)
    return function(_, index) index = index + 1; if buttons[index] then return index, buttons[index] end end, self, 0
end
frame.UpdateItems = function() end

M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
local glows = {}
local paint = R.AuraKit.PaintGlow
R.AuraKit.PaintGlow = function(icon, style, ...) glows[icon] = style; return paint(icon, style, ...) end
M.Fire("ADDON_LOADED", "RaimkUIForever")
M.Fire("PLAYER_LOGIN"); M.Flush()
local db = R.GetDB().bags
local module = R.modules.bags

local allOff = db.itemLevel == false and db.upgradeArrow == false and db.questGlow == false and db.qualityBorders == false
    and db.usableMark == false and db.junkFade == false and db.questBag == 0
ok(allOff, "every bag extra is off by default")
frame:UpdateItems(); M.Flush()
local untouched = true
for _, b in ipairs(buttons) do untouched = untouched and #b._children == 0 end
ok(untouched, "off: no frame of ours on Blizzard's buttons")

local function Overlay(i) return buttons[i]._children[1] end
local function GlowHost(i) local o = Overlay(i); return o and o._children[1] end
local function Find(i, test)
    local o = Overlay(i)
    if not o then return end
    for _, region in ipairs(o._regions) do if test(region) then return region end end
end
local function Level(i) return Find(i, function(r) return r._kind == "FontString" end) end
local function Atlas(i, name) return Find(i, function(r) return r._atlas == name end) end
local function Shown(region) return region ~= nil and region._shown == true end

-- Item level.
db.itemLevel = true; R.ApplySection("bags"); M.Flush()
ok(Shown(Level(1)) and Level(1)._text == 30, "item level shows on a weapon (30)")
ok(Shown(Level(2)) and Level(2)._text == 10, "item level shows on armour (10)")
ok(not Shown(Level(4)), "no item level on a potion")
local calls = instantCalls
frame:UpdateItems(); frame:UpdateItems(); M.Flush()
ok(instantCalls == calls, "item facts are cached per link (no new lookups on refresh)")

-- Upgrade arrow: sword 30 > worn 20; helm 10 < 15; plate cannot be worn; ring: second slot empty.
db.upgradeArrow = true; R.ApplySection("bags"); M.Flush()
ok(Shown(Atlas(1, "bags-greenarrow")), "upgrade arrow on a better weapon")
ok(not Shown(Atlas(2, "bags-greenarrow")), "no arrow on a worse helm")
ok(not Shown(Atlas(3, "bags-greenarrow")), "no arrow on gear the class cannot wear")
ok(Shown(Atlas(9, "bags-greenarrow")), "arrow on a ring when a ring slot is empty")
equippedLevels[16] = 40; M.Fire("PLAYER_EQUIPMENT_CHANGED"); M.Flush()
ok(not Shown(Atlas(1, "bags-greenarrow")), "arrow goes when a better weapon is equipped")

-- Junk veil and coin; worthless gray items are not junk.
db.junkFade = true; R.ApplySection("bags"); M.Flush()
ok(Shown(Atlas(5, "bags-junkcoin")), "junk: coin on a gray item that sells")
ok(not Shown(Atlas(6, "bags-junkcoin")), "junk: no coin on a gray item with no value")

-- Usable mark.
local function Usable(i) return Find(i, function(r) return type(r._file) == "string" and r._file:find("bag%-usable") end) end
db.usableMark = true; R.ApplySection("bags"); M.Flush()
ok(Usable(4) ~= nil and Shown(Usable(4)), "usable mark on a potion")
ok(not Shown(Usable(2)), "no usable mark on plain armour")

-- Quality border (four edges) on blue, none on white.
local function Edges(i)
    local n = 0
    local o = Overlay(i)
    for _, r in ipairs(o and o._regions or {}) do if r._colour and r._shown then n = n + 1 end end
    return n
end
db.qualityBorders = true; R.ApplySection("bags"); M.Flush()
ok(Edges(1) >= 4, "stronger border on a blue item")
ok(Edges(4) == 0 or Edges(4) == nil or Edges(4) < 4, "no stronger border on a white item")
local rim = Find(2, function(r) return r._atlas == "auctionhouse-itemicon-border-white" end)
ok(Shown(rim) and rim._blend == "ADD" and rim._points[1] and rim._points[1][2] == buttons[2].IconBorder
    and rim._points[2] and rim._points[2][2] == buttons[2].IconBorder,
    "the stronger border copies Blizzard's own quality frame, same art and same rectangle")
ok(Edges(2) == 0, "with Blizzard's frame copied, no square edges are drawn")

-- Quest glow: starters pulse, quest items follow the setting, others off.
db.questGlow = true; R.ApplySection("bags"); M.Flush()
ok(glows[GlowHost(7)] == "pulse", "quest starter pulses")
ok(glows[GlowHost(8)] == "pulse", "quest item pulses by default")
ok(glows[GlowHost(4)] == "off", "no glow on a potion")
db.questGlowStyle = "steady"; R.ApplySection("bags"); M.Flush()
ok(glows[GlowHost(8)] == "steady" and glows[GlowHost(7)] == "pulse", "steady quest items; starters still pulse")

-- Everything off clears what was drawn.
for _, key in ipairs({ "itemLevel", "upgradeArrow", "junkFade", "usableMark", "qualityBorders", "questGlow" }) do db[key] = false end
R.ApplySection("bags"); M.Flush()
ok(not Shown(Level(1)) and not Shown(Atlas(5, "bags-junkcoin")) and glows[GlowHost(7)] == "off", "turning off clears every extra")

local clean = true
for i, b in ipairs(buttons) do clean = clean and Keys(b) == keysBefore[i] end
ok(clean, "no keys of ours written on Blizzard's buttons")

-- Quest bag.
db.questBag = 2; module:ApplyQuestBag(); M.Flush()
ok(flags["2:32"] == true, "quest bag: bag 2 gets the game's Quest Items flag")
db.questBag = 3; module:ApplyQuestBag(); M.Flush()
ok(flags["2:32"] == nil and flags["3:32"] == true, "quest bag: moving to bag 3 gives bag 2 back")
flags["1:32"] = true -- the player's own assignment on bag 1
db.questBag = 0; module:ApplyQuestBag(); M.Flush()
ok(flags["3:32"] == nil and flags["1:32"] == true, "quest bag off: only our flag is removed")
db.questBag = 4; module:ApplyQuestBag(); M.Flush()
ok(flags["4:32"] == nil and module.questStatus and module.questStatus:find("no bag"), "quest bag: an empty bag slot is reported")
M.combat = true
local writes = flagWrites
db.questBag = 2; module:ApplyQuestBag()
ok(flagWrites == writes, "quest bag: nothing is written in combat")
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(flags["2:32"] == true, "quest bag: applied after combat")
ok(R.profileSections and table.concat(R.profileSections, ","):find("bags"), "bag settings are part of profiles")
ok(R.GetDB().bags.questBagOwned == nil and type(R.GetDB().questBagOwned) == "table", "the flagged bag is kept per character, outside profiles")

local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
