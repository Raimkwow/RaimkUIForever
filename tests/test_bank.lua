-- Usage: texlua test_bank.lua <addon dir>
-- Bags phase 2b (1.6.0): the bag extras on Blizzard's bank buttons (BankFrame.BankPanel,
-- pool enumerated as button -> true, GetBankTabID/GetContainerSlotID), and item counts
-- across characters on tooltips: off by default (nothing hooked, nothing saved), bags read
-- once and then only where they changed, combat waits, the bank read only while open and
-- kept after it closes, warband bank, tooltip lines and order, forget a character, off.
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

-- Items: id -> link, equip slot, level, quality.
local ITEMS = {
    [101] = { link = "|Hitem:101::|h[Potion]|h", loc = "", quality = 1 },
    [102] = { link = "|Hitem:102::|h[Bread]|h", loc = "", quality = 1 },
    [201] = { link = "|Hitem:201::|h[Sword]|h", loc = "INVTYPE_WEAPONMAINHAND", level = 33, quality = 3 },
}
local byLink = {}
for id, item in pairs(ITEMS) do item.id = id; byLink[item.link] = item end
-- contents[bag][slot] = { id, count }. Bags 0 and 1, keyring -1, bank tabs 6-7, warband tab 15.
local slots = { [0] = 4, [1] = 2, [-1] = 0, [6] = 3, [7] = 2, [15] = 2 }
local contents = {
    [0] = { { 101, 5 }, { 102, 2 } },
    [1] = {},
    [6] = { { 201, 1 }, { 101, 2 } },
    [7] = {},
    [15] = { { 101, 4 } },
}
local bankData = true -- false: the client no longer answers for the bank tabs
local function IsBank(bag) return bag == 6 or bag == 7 or bag == 15 end

_G.NUM_TOTAL_BAG_FRAMES = 1
_G.Enum.BagIndex = { Keyring = -1, Backpack = 0, Bag_1 = 1, CharacterBankTab_1 = 6, CharacterBankTab_2 = 7,
    AccountBankTab_1 = 15, Characterbanktab = -2, Accountbanktab = -3 }
_G.Enum.BankType = { Character = 0, Account = 2 }
_G.Enum.TooltipDataType = { Item = 0 }
_G.C_Container = {
    GetContainerNumSlots = function(b)
        if IsBank(b) and not bankData then return 0 end
        return slots[b] or 0
    end,
    GetContainerItemInfo = function(b, s)
        if IsBank(b) and not bankData then return nil end
        local entry = contents[b] and contents[b][s]
        if not entry then return nil end
        local item = ITEMS[entry[1]]
        return { itemID = entry[1], stackCount = entry[2], hyperlink = item.link, quality = item.quality }
    end,
    GetContainerItemQuestInfo = function() return { isQuestItem = false, isActive = false } end,
}
local view = { [0] = false, [2] = false }
local tabs = { [0] = { 6, 7 }, [2] = { 15 } }
_G.C_Bank = {
    CanViewBank = function(t) return view[t] == true end,
    FetchPurchasedBankTabIDs = function(t) return tabs[t] or {} end,
}
_G.ItemLocation = {
    CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end,
    CreateFromEquipmentSlot = function(_, s) return { equip = s } end,
}
_G.C_Item = {
    GetItemInfoInstant = function(link) local item = byLink[link]; return item.id, "t", "s", item.loc, 1, 0, 0 end,
    GetCurrentItemLevel = function(location)
        if location.equip then return nil end
        local entry = contents[location.bag] and contents[location.bag][location.slot]
        return entry and ITEMS[entry[1]].level
    end,
    GetItemSpell = function() return nil end,
    GetItemQualityColor = function(q) return 0.1 * q, 0.2, 0.3 end,
}
_G.C_PlayerInfo = { CanUseItem = function() return true end }
_G.GetInventoryItemLink = function() return nil end
_G.GetInventorySlotInfo = function() return nil end
_G.HUD_EDIT_MODE_BAGS_LABEL, _G.BANK, _G.ACCOUNT_BANK_PANEL_TITLE = "Bags", "Bank", "Warband Bank"

-- The game's tooltip data processor: post-calls are kept and called by the test.
local postCalls = {}
_G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) postCalls[#postCalls + 1] = { kind = kind, fn = fn } end }
local function FakeTooltip(name)
    local t = { name = name, lines = {} }
    function t.IsForbidden() return false end
    function t.AddLine(self, text) self.lines[#self.lines + 1] = { left = text } end
    function t.AddDoubleLine(self, left, right) self.lines[#self.lines + 1] = { left = left, right = right } end
    return t
end
_G.GameTooltip, _G.ItemRefTooltip, _G.ShoppingTooltip1 = FakeTooltip("GameTooltip"), FakeTooltip("ItemRefTooltip"), FakeTooltip("ShoppingTooltip1")
local function Show(tooltip, id)
    tooltip.lines = {}
    for _, call in ipairs(postCalls) do
        if call.kind == Enum.TooltipDataType.Item then call.fn(tooltip, { type = 0, id = id }) end
    end
    return tooltip.lines
end
local function Plain(text) return type(text) == "string" and (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) or text end

-- Blizzard's bank: BankFrame.BankPanel with a pool of buttons on tab 6.
local bankFrame = M.New("Frame", "BankFrame", nil); _G.BankFrame = bankFrame
local panel = M.New("Frame", "BankPanel", bankFrame); bankFrame.BankPanel = panel
local bankButtons, active = {}, {}
for i = 1, 3 do
    local b = M.New("Button", "BankItem" .. i, panel)
    b.GetBankTabID = function() return 6 end
    b.GetContainerSlotID = function() return i end
    bankButtons[i], active[b] = b, true
end
panel.EnumerateValidItems = function() return pairs(active) end
local generated, refreshed = 0, 0
panel.GenerateItemSlotsForSelectedTab = function() generated = generated + 1 end
panel.RefreshAllItemsForSelectedTab = function() refreshed = refreshed + 1 end
local function Keys(t) local n = 0; for k in pairs(t) do if type(k) == "string" then n = n + 1 end end; return n end
local keysBefore = {}
for i, b in ipairs(bankButtons) do keysBefore[i] = Keys(b) end

M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
M.Fire("PLAYER_LOGIN"); M.Flush()
local db = R.GetDB().bags
local counts = R.modules.itemCounts

------------------------------------------------------------------------------
-- Extras on the bank's buttons
------------------------------------------------------------------------------
local function Level(b)
    local o = b._children[1]
    for _, region in ipairs(o and o._regions or {}) do if region._kind == "FontString" then return region end end
end
ok(#bankButtons[1]._children == 0, "off: nothing of ours on the bank's buttons")
db.itemLevel = true; R.ApplySection("bags"); M.Flush()
local level = Level(bankButtons[1])
ok(level ~= nil and level._shown and level._text == 33, "item level on a sword in the bank (33)")
ok(Level(bankButtons[2]) == nil or not Level(bankButtons[2])._shown, "no item level on a potion in the bank")
panel:GenerateItemSlotsForSelectedTab(); panel:RefreshAllItemsForSelectedTab(); M.Flush()
ok(generated == 1 and refreshed == 1, "the bank panel's own methods still run")
contents[6][1] = nil -- the sword is taken out; Blizzard refreshes the panel
panel:RefreshAllItemsForSelectedTab(); M.Flush()
ok(not Level(bankButtons[1])._shown, "a refresh of the bank panel repaints its buttons")
contents[6][1] = { 201, 1 }
panel:GenerateItemSlotsForSelectedTab(); M.Flush()
ok(Level(bankButtons[1])._shown, "a new page of the bank panel is painted")
db.itemLevel = false; R.ApplySection("bags"); M.Flush()
ok(not Level(bankButtons[1])._shown, "turning off clears the bank's buttons")
local clean = true
for i, b in ipairs(bankButtons) do clean = clean and Keys(b) == keysBefore[i] end
ok(clean, "no keys of ours written on the bank's buttons")

------------------------------------------------------------------------------
-- Item counts
------------------------------------------------------------------------------
ok(db.counts == false, "item counts are off by default")
ok(#postCalls == 0 and RaimkUIForeverDB.inventory == nil and next(M.events.BAG_UPDATE or {}) == nil,
    "off: no tooltip hook, no events, nothing saved")
ok(#counts:Characters() == 0, "off: the options list is empty")

db.counts = true; R.ApplySection("bags"); M.Flush()
local me = RaimkUIForeverDB.inventory and RaimkUIForeverDB.inventory.chars[RaimkUIForever.CharacterKey()]
ok(#postCalls == 1, "on: one tooltip post-call for items")
ok(me and me.bags[0] and me.bags[0][101] == 5 and me.bags[0][102] == 2 and me.bags[1] == nil,
    "on: this character's bags are read (5 potions, 2 bread; empty bag saves nothing)")
ok(me and me.class == "WARRIOR" and me.name == "Mob" and me.realm == "Realm", "the character's name, realm and class are saved")
ok(#Show(GameTooltip, 102) == 0, "an item only in the bags you carry adds no lines")

-- Other characters, as saved by earlier sessions.
local chars = RaimkUIForeverDB.inventory.chars
chars["Alt - Realm"] = { name = "Alt", realm = "Realm", class = "WARRIOR", bankSeen = true,
    bags = { [0] = { [101] = 3 } }, bank = { [6] = { [101] = 7 } } }
chars["Far - Other"] = { name = "Far", realm = "Other", class = "MAGE", bags = { [1] = { [101] = 1 } }, bank = {} }
local lines = Show(GameTooltip, 101)
ok(#lines == 5 and lines[1].left == " ", "blank line, three characters and a total")
ok(Plain(lines[2].left) == "Mob" and Plain(lines[2].right) == "5  (Bags)", "this character first: 5 (Bags)")
ok(lines[2].left:find("^|cffc79c6e") ~= nil, "names take their class colour")
ok(Plain(lines[3].left) == "Alt" and Plain(lines[3].right) == "10  (Bags 3 · Bank 7)", "then the most: Alt 10 (Bags 3 · Bank 7)")
ok(Plain(lines[4].left) == "Far - Other" and Plain(lines[4].right) == "1  (Bags)", "another realm shows its name")
ok(Plain(lines[5].left) == "Total" and lines[5].right == "16", "total 16")
ok(#Show(ItemRefTooltip, 101) == 5, "chat links get the counts too")
ok(#Show(ShoppingTooltip1, 101) == 0, "comparison tooltips are left alone")
ok(#Show(GameTooltip, M.SECRET) == 0, "a secret item id adds nothing")

-- Bags: only the bag that changed is read again, after the batch.
contents[0][1] = { 101, 6 }
M.Fire("BAG_UPDATE", 0); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(me.bags[0][101] == 6, "a changed bag is read again after BAG_UPDATE_DELAYED")
M.combat = true
contents[0][1] = { 101, 4 }
M.Fire("BAG_UPDATE", 0); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(me.bags[0][101] == 6, "in combat the read waits")
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(me.bags[0][101] == 4, "after combat the waiting bag is read")
M.combat = true
contents[0][1] = { 101, 3 }
M.Fire("BAG_UPDATE", 0); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
lines = Show(GameTooltip, 101)
ok(Plain(lines[2].right) == "3  (Bags)", "a tooltip in combat reads the waiting bag first")
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()

-- Bank: never read while closed; read when it opens and while open; kept after it closes.
M.Fire("BAG_UPDATE", 6); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(next(me.bank) == nil and not me.bankSeen, "a closed bank is not read")
view[0], view[2] = true, true
M.Fire("BANKFRAME_OPENED"); M.Flush()
local warband = RaimkUIForeverDB.inventory.warband
ok(me.bank[6] and me.bank[6][101] == 2 and me.bank[6][201] == 1 and me.bank[7] == nil and me.bankSeen,
    "opening the bank reads its tabs")
ok(warband[15] and warband[15][101] == 4, "the warband bank is read when the banker shows it")
lines = Show(GameTooltip, 101)
ok(Plain(lines[2].right) == "5  (Bags 3 · Bank 2)", "this character: bags and bank")
local band
for _, line in ipairs(lines) do if Plain(line.left) == "Warband Bank" then band = line end end
ok(band and band.right == "4", "a warband bank line")
ok(Plain(lines[#lines].left) == "Total" and lines[#lines].right == "20", "total with banks and warband: 20")
contents[6][2] = { 101, 9 }
M.Fire("BAG_UPDATE", 6); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(me.bank[6][101] == 9, "a bank tab that changes while open is read again")
M.Fire("BANKFRAME_CLOSED"); view[0], view[2] = false, false
bankData = false
M.Fire("BAG_UPDATE", 6); M.Fire("BAG_UPDATE_DELAYED"); M.Flush()
ok(me.bank[6] and me.bank[6][101] == 9, "after closing, the saved bank is kept")
bankData = true

-- A banker that only shows the character bank leaves the warband bank as saved.
view[0] = true
tabs[2] = {}
M.Fire("BANKFRAME_OPENED"); M.Flush()
ok(warband[15] and warband[15][101] == 4, "warband bank kept when the banker does not show it")
M.Fire("BANKFRAME_CLOSED"); view[0] = false
-- No answer about the tabs is not the same as having none: what was saved stays.
view[0], view[2] = true, true
local fetch = C_Bank.FetchPurchasedBankTabIDs
C_Bank.FetchPurchasedBankTabIDs = function() error("not ready") end
bankData = false
M.Fire("BANKFRAME_OPENED"); M.Flush()
ok(me.bank[6] and me.bank[6][101] == 9 and warband[15] and warband[15][101] == 4, "no answer about the tabs: saved counts are kept")
bankData, contents[6][2] = true, { 101, 8 }
M.Fire("BANK_TABS_CHANGED"); M.Flush()
ok(me.bank[6] and me.bank[6][101] == 8, "and the tabs already known are still read")
contents[7] = { { 102, 3 } }
C_Bank.FetchPurchasedBankTabIDs = nil
C_Bank.FetchPurchasedBankTabData = function(t) return t == 0 and { { ID = 6 }, { ID = 7 } } or { { ID = 15 } } end
M.Fire("BANK_TABS_CHANGED"); M.Flush()
ok(me.bank[7] and me.bank[7][102] == 3, "without the list of tabs, their data is used")
C_Bank.FetchPurchasedBankTabIDs, C_Bank.FetchPurchasedBankTabData = fetch, nil
tabs[0], tabs[2] = { 6 }, { 15 }
M.Fire("BANK_TABS_CHANGED"); M.Flush()
ok(me.bank[7] == nil and me.bank[6] ~= nil and warband[15] ~= nil, "a tab that is really gone is dropped, the others stay")
tabs[0], tabs[2], contents[7] = { 6, 7 }, {}, {}
M.Fire("BANKFRAME_CLOSED"); view[0], view[2] = false, false

-- Options list and forgetting a character.
local list = counts:Characters()
ok(#list == 3 and list[1].mine and list[1].bank and list[2].key == "Alt - Realm", "list: this character first, then by name")
ok(counts:Forget("Alt - Realm") and chars["Alt - Realm"] == nil, "forget another character")
ok(not counts:Forget(RaimkUIForever.CharacterKey()) and chars[RaimkUIForever.CharacterKey()] ~= nil, "this character cannot be forgotten")
lines = Show(GameTooltip, 101)
local alt = false
for _, line in ipairs(lines) do alt = alt or Plain(line.left) == "Alt" end
ok(not alt, "a forgotten character leaves the tooltip")

-- Off again: nothing listens, tooltips add nothing, saved data stays for later.
db.counts = false; R.ApplySection("bags"); M.Flush()
ok(next(M.events.BAG_UPDATE or {}) == nil and next(M.events.BANKFRAME_OPENED or {}) == nil, "off: events released")
ok(#Show(GameTooltip, 101) == 0, "off: tooltips add nothing")
ok(chars[RaimkUIForever.CharacterKey()] ~= nil, "off: saved counts are kept")

-- Errors reported by any module.
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no module reported an error" .. (#errs > 0 and (": " .. table.concat(errs, " | ")) or ""))

io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
