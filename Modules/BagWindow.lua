-- Bags, phase 2: one RaimkUI bag window with automatic sections (New, Hearthstone, Quest,
-- Equipment, Potions, Elixirs, Flasks, Food & Drink, Bandages, Scrolls, Consumables, Trade
-- Goods, Recipes, Other, Junk), search, sort, money and free slots. A click on the portrait
-- switches to the "by bag" view: one section per bag, every slot in place. Phase 3: sections
-- flow side by side and wrap, so small ones share a row, and the search box also takes an
-- item level range ("200-300", ">250").
--
-- Blizzard keeps owning when bags open and close (keybinds, merchants, bank, Esc): its bag
-- frames still open and close as always, only out of sight, and this window mirrors them by
-- looking at the frames, never through the game's bag functions (see "Blizzard's bag frames").
-- Item buttons are Blizzard's own ContainerFrameItemButtonTemplate, given their bag
-- through the "bagid" attribute exactly as the game's comment asks (ContainerFrame.lua,
-- SetBagID: "Prevent bagID from tainting all interaction with items through attributes"),
-- so clicking an item uses it in or out of combat as the native bags do. Each slot has its own
-- button, made out of combat and never given another slot (see "One button per bag slot").
-- While the window is closed only the size of each bag is looked at, once per batched bag update
-- (BAG_UPDATE_DELAYED) and out of combat; while open, it rebuilds once per update. Never per frame.
-- Copyright (c) 2026 RaimkEU. All Rights Reserved.
local R = RaimkUIForever
local module = { status = "off" }
local events = CreateFrame("Frame")

local SLOT, GAP, PAD, HEADER = 37, 4, 11, 22
local TOP, FOOTER_H, MIN_W = 62, 34, 300 -- content starts under the title bar and search row
local SECTION_GAP, ROW_GAP = 14, 6       -- between sections in a row, and between rows
local PLUS = "Interface\\Buttons\\UI-PlusButton-Up" -- shown on folded sections only
local SEARCH_HINT = "Search, or item level 200-300"
-- Section names come from the game's own strings, so they follow the client language
-- (Spanish client: "Equipo", "Consumibles"...); English is only the fallback.
local function L(global, fallback)
    local value = rawget(_G, global)
    return type(value) == "string" and value ~= "" and value or fallback
end
-- The game's own names for item classes and subclasses (C_Item.GetItemSubClassInfo), so the
-- finer sections also follow the client language ("Poción", "Comida y bebida"...).
local subNames = {}
local function SubName(classID, subClassID, fallback)
    local key = classID .. ":" .. subClassID
    if subNames[key] then return subNames[key] end
    local get = C_Item and C_Item.GetItemSubClassInfo or rawget(_G, "GetItemSubClassInfo")
    local ok, name = false, nil
    if type(get) == "function" then ok, name = pcall(get, classID, subClassID) end
    name = ok and not R.Secret(name) and type(name) == "string" and name ~= "" and name or nil
    if name then subNames[key] = name end
    return name or fallback
end
local function ClassLabel(classID, fallback)
    local get = C_Item and C_Item.GetItemClassInfo or rawget(_G, "GetItemClassInfo")
    local ok, name = false, nil
    if type(get) == "function" then ok, name = pcall(get, classID) end
    return ok and not R.Secret(name) and type(name) == "string" and name ~= "" and name or fallback
end
-- The hearthstone's section takes the item's own name from its link ("[Hearthstone]").
local function LinkName(entries, fallback)
    local link = entries and entries[1] and entries[1].info and entries[1].info.hyperlink
    local name = type(link) == "string" and link:match("%[(.-)%]")
    return name and name ~= "" and name or fallback
end
local SECTIONS = {
    { key = "new", label = function() return L("NEW", "New") end },
    { key = "hearth", label = function(entries) return LinkName(entries, "Hearthstone") end },
    { key = "quest", label = function() return L("BAG_FILTER_QUEST_ITEMS", "Quest") end },
    { key = "equipment", label = function() return L("BAG_FILTER_EQUIPMENT", "Equipment") end },
    { key = "potion", label = function() return SubName(0, 1, "Potion") end },
    { key = "elixir", label = function() return SubName(0, 2, "Elixir") end },
    { key = "flask", label = function() return SubName(0, 3, "Flask") end },
    { key = "food", label = function() return SubName(0, 5, "Food & Drink") end },
    { key = "bandage", label = function() return SubName(0, 7, "Bandage") end },
    { key = "scroll", label = function() return SubName(0, 4, "Scroll") end },
    { key = "consumables", label = function() return L("BAG_FILTER_CONSUMABLES", "Consumables") end },
    { key = "trade", label = function() return L("BAG_FILTER_PROFESSION_GOODS", "Trade Goods") end },
    { key = "recipe", label = function() return ClassLabel(9, "Recipe") end },
    { key = "other", label = function() return L("MISCELLANEOUS", "Other") end },
    { key = "junk", label = function() return L("BAG_FILTER_JUNK", "Junk") end },
}
-- Item classes (Enum.ItemClass, Mainline 12.x): 0 Consumable, 2 Weapon, 3 Gem, 4 Armor,
-- 5 Reagent, 7 Tradeskill, 8 Item Enhancement, 9 Recipe, 12 Quest, 16 Glyph, 19 Profession.
-- TRADE: classes that count as trade goods; NOT_GEAR: equip slots that
-- are not gear even when the item is armour or a weapon.
local TRADE = { [3] = true, [5] = true, [7] = true, [8] = true, [16] = true, [19] = true }
-- Consumable subclasses (Enum.ItemConsumableSubclass): 1 Potion, 2 Elixir, 3 Flask, 4 Scroll,
-- 5 Food & Drink, 7 Bandage. The rest stay under Consumables.
local CONSUMABLE = { [1] = "potion", [2] = "elixir", [3] = "flask", [4] = "scroll", [5] = "food", [7] = "bandage" }
local HEARTHSTONES = { [6948] = true }
local NOT_GEAR = { [""] = true, INVTYPE_NON_EQUIP_IGNORE = true, INVTYPE_BAG = true, INVTYPE_QUIVER = true }
local function IsGear(c) return (c.classID == 2 or c.classID == 4) and not NOT_GEAR[c.equipLoc] end
-- Special bags (C_Container.GetContainerNumFreeSlots bagFamily) get a section of their own,
-- named after the bag itself ("Light Quiver"); these names are only the fallback.
local FAMILY = { [1] = "Quiver", [2] = "Ammo Pouch", [4] = "Soul Bag" }
local window, pool, made, bySlot, headers = nil, {}, 0, {}, {} -- pool: every button by "bag:slot"; bySlot: those drawn now
local classes, classCount = {}, 0 -- hyperlink -> { classID, equipLoc }
local rebuildQueued = false
local QueueRebuild -- defined after Rebuild
-- Item level search: the range typed in the search box (nil when it holds words), and the
-- levels read for it, kept until the text changes.
local levelLow, levelHigh, levels = nil, nil, {}

local function DB() return R.GetDB().bags end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f = pcall(fn, ...)
    if not ok or R.Secret(a) then return nil end
    return a, b, c, d, e, f
end
local function Number(value) return not R.Secret(value) and type(value) == "number" and value == value end
local function On() local db = DB(); return db.window == true and R.compatible end
-- The window as last applied. Blizzard's bags are only hidden while it is on: the option alone
-- can change before it applies (a fight holds it), and bags hidden then were never given back.
local function Live() return module.status == "on" end

-- Bags the window shows: backpack, the four bags and the reagent bag when the client has one.
local function BagIDs()
    local last = tonumber(NUM_TOTAL_BAG_FRAMES) or tonumber(NUM_BAG_SLOTS) or 4
    local list = {}
    for bag = 0, last do list[#list + 1] = bag end
    return list
end
-- Forever's keyring (KEYRING_CONTAINER), when the game shows one.
local function Keyring()
    local id = rawget(_G, "KEYRING_CONTAINER")
    if not Number(id) then id = Enum and Enum.BagIndex and Enum.BagIndex.Keyring end
    if not Number(id) then return end
    if C_ActionBar and C_ActionBar.ShouldShowKeyring and Call(C_ActionBar.ShouldShowKeyring) ~= true then return end
    local size = Call(rawget(_G, "ContainerFrame_GetContainerNumSlots"), id) or Call(rawget(_G, "GetKeyRingSize"))
    if Number(size) and size > 0 then return id, size end
end
local function NumSlots(bag)
    local slots = Call(C_Container.GetContainerNumSlots, bag)
    return Number(slots) and slots or 0
end
local function Family(bag)
    if bag == 0 then return 0 end
    local _, family = Call(C_Container.GetContainerNumFreeSlots, bag)
    return Number(family) and family or 0
end
-- Dark Mode (Appearance, "panels") darkens the window's metal, search box, money box and
-- empty slots exactly as it darkens Blizzard's bags. Its scan is cached per frame, so this
-- only walks frames that gained children since the last look.
local function Darken(frame)
    local look = R.modules.appearance
    if look and look.QueueRoot then look:QueueRoot(frame, "panels") end
end
-- The game's own word for free slots: NUM_FREE_SLOTS is "(%d free)" on English clients.
local freeWord
local function FreeWord()
    if freeWord then return freeWord end
    local format = rawget(_G, "NUM_FREE_SLOTS")
    local word = type(format) == "string" and format:gsub("%%%d*%$?[ds]", ""):gsub("[%(%):]", "") or ""
    word = word:match("^%s*(.-)%s*$") or ""
    freeWord = word ~= "" and word or "free"
    return freeWord
end
-- What one item sells for (C_Item.GetItemInfo, 11th value); 0 while the game has no data.
local function SellPrice(link)
    local getInfo = C_Item and C_Item.GetItemInfo
    if type(getInfo) ~= "function" then return 0 end
    local ok, _, _, _, _, _, _, _, _, _, _, price = pcall(getInfo, link)
    return ok and Number(price) and price > 0 and price or 0
end
local function MoneyText(copper)
    local text = Call(rawget(_G, "GetMoneyString"), copper, true)
    if type(text) ~= "string" and C_CurrencyInfo then text = Call(C_CurrencyInfo.GetCoinTextureString, copper) end
    return type(text) == "string" and text or nil
end

------------------------------------------------------------------------------
-- Blizzard's bag frames (they keep working; we only move them out of sight)
------------------------------------------------------------------------------
-- Only the frames themselves are read, moved and hidden here. Never call the game's own bag
-- functions (IsBagOpen, CloseAllBags, UpdateContainerFrameAnchors, ContainerFrameUtil_...): they
-- keep private notes that the game's bag code reads later, such as its list of bag frames, made
-- by whoever asks first, and which window opened the bags. With one of those notes written by an
-- addon, opening the bank marks every later bag click as the addon's, and the game refuses
-- potions, food and anything else used from a bag until the next reload.
local function ContainerFrames()
    local list = {}
    if R.Safe(ContainerFrameCombinedBags) then list[#list + 1] = ContainerFrameCombinedBags end
    for i = 1, tonumber(NUM_CONTAINER_FRAMES) or 13 do
        local frame = _G["ContainerFrame" .. i]
        if R.Safe(frame) then list[#list + 1] = frame end
    end
    return list
end
local function StowBlizzard()
    if not Live() then return end
    for _, frame in ipairs(ContainerFrames()) do
        if R.Read(frame, "IsShown") then
            pcall(frame.SetAlpha, frame, 0)
            pcall(frame.ClearAllPoints, frame)
            pcall(frame.SetPoint, frame, "TOPRIGHT", UIParent, "TOPLEFT", -4000, 0)
        end
    end
end
local function AnyBagOpen()
    for _, frame in ipairs(ContainerFrames()) do
        if R.Read(frame, "IsShown") == true then return true end
    end
    return false
end
local function CloseBlizzard()
    for _, frame in ipairs(ContainerFrames()) do
        if R.Read(frame, "IsShown") == true then pcall(frame.Hide, frame) end
    end
end
-- Window off: Blizzard's bags can be seen again. One still open is closed, as it was left out of
-- the screen; the game puts every bag in its place each time it opens.
local function RestoreBlizzard()
    CloseBlizzard()
    for _, frame in ipairs(ContainerFrames()) do pcall(frame.SetAlpha, frame, 1) end
end

-- "200-300", ">250", ">=250", "<100", "<=100" or "=226" (spaces allowed): an item level
-- range to look for, as low, high. Anything else is a normal search.
local function LevelRange(text)
    if type(text) ~= "string" or R.Secret(text) then return end
    text = text:gsub("%s+", "")
    local low, high = text:match("^(%d+)%-(%d+)$")
    if low then
        low, high = tonumber(low), tonumber(high)
        if low > high then low, high = high, low end
        return low, high
    end
    local op, value = text:match("^([<>=]=?)(%d+)$")
    value = tonumber(value)
    if not value then return end
    if op == ">" then return value + 1, math.huge
    elseif op == ">=" then return value, math.huge
    elseif op == "<" then return 0, value - 1
    elseif op == "<=" then return 0, value
    elseif op == "=" then return value, value end
end

------------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------------
local function SavePosition()
    local point, _, relativePoint, x, y = window:GetPoint(1)
    if type(point) ~= "string" or not Number(x) or not Number(y) then return end
    DB().windowPoint = { point, relativePoint, math.floor(x + 0.5), math.floor(y + 0.5) }
end
local function PlaceWindow()
    local p = DB().windowPoint
    window:ClearAllPoints()
    if type(p) == "table" and type(p[1]) == "string" and type(p[2]) == "string" and Number(p[3]) and Number(p[4])
        and pcall(window.SetPoint, window, p[1], UIParent, p[2], p[3], p[4]) then return end
    window:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -60, 110)
end
-- The saved size, always one the game accepts.
local function Scale()
    local scale = tonumber(DB().windowScale) or 1
    return scale == scale and math.max(0.7, math.min(1.3, scale)) or 1
end
local function Money()
    if not window or not window.moneyText then return end -- the native money frame updates itself
    local money = Call(GetMoney)
    local text = Number(money) and (Call(GetMoneyString, money, true) or Call(GetCoinTextureString, money))
    window.moneyText:SetText(type(text) == "string" and text or "")
end

-- The window wears Blizzard's own bag frame (PortraitFrameFlatTemplate, the template of
-- ContainerFrameTemplate and of the combined bag), so it looks exactly like Forever's bags:
-- same metal, title, round portrait, close button, search box and money frame.
local function CreateWindow()
    if window then return window end
    local ok, f = pcall(CreateFrame, "Frame", "RaimkUIForeverBagWindow", UIParent, "PortraitFrameFlatTemplate")
    if not ok or not f then f = CreateFrame("Frame", "RaimkUIForeverBagWindow", UIParent) end
    f:SetFrameStrata("MEDIUM"); f:SetToplevel(true); f:SetClampedToScreen(true)
    f:SetMovable(true); f:EnableMouse(true); f:Hide()
    if f.SetTitle then pcall(f.SetTitle, f, L("COMBINED_BAG_TITLE", "Bags")) end
    -- The template's own portrait (62 px under its round mask) fills the big ring. The 36 px
    -- size Blizzard's bags use belongs to their smaller ring (HeldBagLayout) and left the
    -- icon in a corner of this one.
    if f.SetPortraitToAsset then pcall(f.SetPortraitToAsset, f, "Interface/Icons/Inv_misc_bag_08") end
    -- Drag by the title bar.
    local drag = CreateFrame("Frame", nil, f)
    drag:SetPoint("TOPLEFT", 40, 0); drag:SetPoint("TOPRIGHT", -30, 0); drag:SetHeight(24)
    drag:EnableMouse(true); drag:RegisterForDrag("LeftButton")
    drag:SetScript("OnDragStart", function() f:StartMoving() end)
    drag:SetScript("OnDragStop", function() f:StopMovingOrSizing(); SavePosition() end)
    -- The template's close button hides the window; OnHide closes Blizzard's bag state too.
    -- Search: the game's own item search box, centred under the title.
    local okSearch, search = pcall(CreateFrame, "EditBox", "RaimkUIForeverBagWindowSearch", f, "BagSearchBoxTemplate")
    if not okSearch or not search then search = CreateFrame("EditBox", "RaimkUIForeverBagWindowSearch", f, "SearchBoxTemplate") end
    search:SetHeight(20)
    search:SetPoint("TOP", f, "TOP", -6, -32)
    -- Words go to the game's own item search, as in Blizzard's bags. An item level range is
    -- ours: the game's search is cleared and the window dims what is out of range itself.
    search:HookScript("OnTextChanged", function(self)
        local text = self:GetText()
        text = not R.Secret(text) and type(text) == "string" and text or ""
        local wasLevel = levelLow ~= nil
        levelLow, levelHigh = LevelRange(text)
        levels = {}
        if C_Container and C_Container.SetItemSearch then pcall(C_Container.SetItemSearch, levelLow and "" or text) end
        -- A range the window understood shows in green.
        if levelLow then pcall(self.SetTextColor, self, 0.45, 1, 0.45) else pcall(self.SetTextColor, self, 1, 1, 1) end
        if levelLow or wasLevel then QueueRebuild() end
    end)
    search:HookScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L("SEARCH", "Search"))
        GameTooltip:AddLine("Type a name, or an item level for weapons and armour: 200-300, >250, <100 or =226.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    search:HookScript("OnLeave", function() GameTooltip:Hide() end)
    f.search = search
    -- Sort: the same button art as the backpack's.
    local sort = CreateFrame("Button", nil, f)
    sort:SetSize(28, 26); sort:SetPoint("LEFT", search, "RIGHT", 8, 0)
    sort:SetNormalAtlas("bags-button-autosort-up"); sort:SetPushedAtlas("bags-button-autosort-down")
    sort:SetHighlightTexture("Interface\\Buttons\\ButtonHilight-Square", "ADD")
    sort:SetScript("OnClick", function() if R.modules.bags then R.modules.bags:SortNow() end end)
    sort:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_LEFT"); GameTooltip:SetText(L("BAG_CLEANUP_BAGS", "Sort bags")); GameTooltip:Show()
    end)
    sort:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Footer: free slots, and the backpack's own money frame (it updates itself).
    f.free = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.free:SetPoint("BOTTOMLEFT", PAD + 2, 14)
    local okMoney, money = pcall(CreateFrame, "Frame", "RaimkUIForeverBagWindowMoneyFrame", f, "ContainerMoneyFrameTemplate")
    if okMoney and money then
        money:ClearAllPoints(); money:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 8)
        f.moneyFrame = money
    else
        f.moneyText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.moneyText:SetPoint("BOTTOMRIGHT", -PAD, 14); f.moneyText:SetJustifyH("RIGHT")
    end
    -- The portrait switches the view, as Blizzard's bag portrait opens its bag menu:
    -- items by type, or each bag on its own with its empty slots in place.
    local switch = CreateFrame("Button", nil, f)
    local container = f.PortraitContainer
    local portrait = type(container) == "table" and container.portrait
    if type(portrait) == "table" then switch:SetAllPoints(portrait) else switch:SetPoint("TOPLEFT", -5, 7); switch:SetSize(62, 62) end
    -- Above the title drag strip and the portrait itself, so its hover glow shows on the icon.
    local level = drag:GetFrameLevel()
    local portraitLevel = type(container) == "table" and type(container.GetFrameLevel) == "function" and container:GetFrameLevel()
    if Number(portraitLevel) and (not Number(level) or portraitLevel > level) then level = portraitLevel end
    if Number(level) then switch:SetFrameLevel(level + 1) end
    switch:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight", "ADD")
    local function SwitchTip(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(L("COMBINED_BAG_TITLE", "Bags"))
        GameTooltip:AddLine(DB().view == "bag" and "Click: sort items by type." or "Click: show each bag with its empty slots.", 1, 1, 1, true)
        GameTooltip:Show()
    end
    switch:SetScript("OnEnter", SwitchTip)
    switch:SetScript("OnLeave", function() GameTooltip:Hide() end)
    switch:SetScript("OnClick", function(self)
        local db = DB()
        db.view = db.view == "bag" and "type" or "bag"
        QueueRebuild()
        if GameTooltip:IsOwned(self) then SwitchTip(self) end
    end)
    f.switch = switch
    f.body = CreateFrame("Frame", nil, f)
    f.body:SetPoint("TOPLEFT", PAD, -TOP)
    f:SetScript("OnShow", function() module:OnWindowShow() end)
    f:SetScript("OnHide", function() module:OnWindowHide() end)
    window = f
    -- Esc closes it like any panel (the hide also closes Blizzard's bag state).
    if type(UISpecialFrames) == "table" and R.Safe(UISpecialFrames) then
        UISpecialFrames[#UISpecialFrames + 1] = "RaimkUIForeverBagWindow"
    end
    PlaceWindow()
    return f
end

------------------------------------------------------------------------------
-- Items
------------------------------------------------------------------------------
local function Classify(link)
    local c = classes[link]
    if c then return c end
    local instant = C_Item and C_Item.GetItemInfoInstant
    if type(instant) ~= "function" then return { equipLoc = "" } end
    local ok, itemID, _, _, equipLoc, _, classID, subClassID = pcall(instant, link)
    if not ok or not Number(itemID) then return { equipLoc = "" } end
    c = { classID = Number(classID) and classID or nil, subClassID = Number(subClassID) and subClassID or nil,
        equipLoc = not R.Secret(equipLoc) and type(equipLoc) == "string" and equipLoc or "", itemID = itemID }
    if classCount >= 600 then classes, classCount = {}, 0 end
    classes[link], classCount = c, classCount + 1
    return c
end
-- Item level as the game reads it in the bag slot (the number shown on the button).
local function ItemLevel(bag, slot)
    local location = rawget(_G, "ItemLocation")
    if not C_Item or type(location) ~= "table" then return end
    local here = Call(location.CreateFromBagAndSlot, location, bag, slot)
    local level = here and Call(C_Item.GetCurrentItemLevel, here)
    if Number(level) and level > 0 then return level end
end
-- Whether a slot shows as found: the game's search for words, our range for item levels
-- (weapons and armour only). Empty slots always show.
local function Matches(info, bag, slot)
    if not info then return true end
    if not levelLow then return not info.isFiltered end
    local c = Classify(info.hyperlink)
    if not IsGear(c) then return false end
    local level = levels[info.hyperlink]
    if not level then
        level = ItemLevel(bag, slot) -- not cached while the game has no data for it yet
        levels[info.hyperlink] = level
    end
    return level ~= nil and level >= levelLow and level <= levelHigh
end
local function Section(bag, slot, info, c)
    if C_NewItems and DB().newSection and Call(C_NewItems.IsNewItem, bag, slot) == true then return "new" end
    if HEARTHSTONES[c.itemID] then return "hearth" end
    local quest = Call(C_Container.GetContainerItemQuestInfo, bag, slot)
    if (type(quest) == "table" and (quest.isQuestItem == true or (Number(quest.questID)))) or c.classID == 12 then
        return "quest"
    end
    if info.quality == 0 and info.hasNoValue ~= true then return "junk" end
    if IsGear(c) then return "equipment" end
    if c.classID == 0 then return CONSUMABLE[c.subClassID] or "consumables" end
    if c.classID == 9 then return "recipe" end
    if c.classID and TRADE[c.classID] then return "trade" end
    return "other"
end
local function Order(a, b)
    if a.quality ~= b.quality then return a.quality > b.quality end
    if a.itemID ~= b.itemID then return a.itemID < b.itemID end
    if a.count ~= b.count then return a.count > b.count end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
end

-- One button per bag slot, made out of combat and kept for that slot. Using an item is a
-- protected action, and the game can refuse it ("blocked from an action only available to the
-- Blizzard UI") from a button an addon made or pointed at another slot during a fight. Before,
-- buttons were made as the window needed them and changed slot on every rebuild.
-- A slot that still appears in combat gets a stand-in that shows the item and can be dragged but
-- takes no right click; the real button replaces it when the fight ends.
local standIn = {}
local function Button(bag, slot)
    local key = bag .. ":" .. slot
    local combat = InCombatLockdown()
    local button = pool[key]
    if button and (combat or not standIn[key]) then return button end
    local ok, new = pcall(CreateFrame, "ItemButton", "RaimkUIForeverBagItem" .. (made + 1), window.body,
        "ContainerFrameItemButtonTemplate")
    if not ok or not new then return button end
    made = made + 1
    if button then button:Hide() end
    new:SetAttribute("bagid", bag)
    new:SetID(slot)
    if combat then pcall(new.RegisterForClicks, new, "LeftButtonUp") end
    standIn[key] = combat and true or nil
    pool[key] = new
    return new
end
-- Every slot the bags have now, ready before a fight can start: at login, when the bags change
-- (a bag's size can arrive after login, or a bigger one be worn) and as a fight begins. A bag of
-- the size it had is skipped, unless a stand-in is still waiting for its button.
local ready = {} -- bag -> slots with their button made
local function PrepareBag(bag, slots)
    if ready[bag] == slots and next(standIn) == nil then return end
    for slot = 1, slots do Button(bag, slot) end
    ready[bag] = slots
end
-- bagsOnly: leave the keyring out. The game works its size out key by key (GetKeyRingSize), too
-- much for every bag update; the look as a fight begins still covers it.
local function Prepare(bagsOnly)
    if not window or InCombatLockdown() then return end
    local before = made
    for _, bag in ipairs(BagIDs()) do PrepareBag(bag, NumSlots(bag)) end
    if not bagsOnly then
        local keyring, size = Keyring()
        if keyring then PrepareBag(keyring, size) end
    end
    if made ~= before then Darken(window.body) end
end
-- The same refresh Blizzard's ContainerFrameMixin:UpdateItems does for one button.
local function Refresh(button, bag, slot, info)
    local texture = info and info.iconFileID
    pcall(ClearItemButtonOverlay, button)
    pcall(button.SetHasItem, button, texture)
    pcall(button.SetItemButtonTexture, button, texture)
    pcall(button.SyncAppearanceWithHasItem, button)
    pcall(SetItemButtonQuality, button, info and info.quality, info and info.hyperlink, false, info and info.isBound)
    pcall(SetItemButtonCount, button, info and info.stackCount)
    pcall(SetItemButtonDesaturated, button, info and info.isLocked)
    local quest = info and Call(C_Container.GetContainerItemQuestInfo, bag, slot)
    if type(quest) == "table" then pcall(button.UpdateQuestItem, button, quest.isQuestItem, quest.questID, quest.isActive)
    else pcall(button.UpdateQuestItem, button, false, nil, false) end
    pcall(button.UpdateNewItem, button, info and info.quality)
    pcall(button.UpdateJunkItem, button, info and info.quality, info and info.hasNoValue)
    pcall(button.UpdateCooldown, button, texture)
    pcall(button.SetReadable, button, info and info.isReadable)
    pcall(button.SetMatchesSearch, button, Matches(info, bag, slot))
    local extras = R.modules.bags
    if extras and extras.PaintButton then extras:PaintButton(button) end
    button:Show()
end

-- Section titles are buttons: a click folds the section away (saved), another brings it back.
-- A title is as wide as its section (plus the gap after it); a longer one ends in "...", and
-- its tooltip shows it whole. Only a folded section shows a sign: the plus.
local function Measure(fontString)
    local ok, w = pcall(fontString.GetUnboundedStringWidth, fontString)
    if ok and Number(w) and w > 0 then return w end
end
local function HeaderColour(header, hovered)
    if hovered then header.text:SetTextColor(1, 1, 1)
    elseif header.collapsed then header.text:SetTextColor(0.62, 0.62, 0.62)
    else header.text:SetTextColor(1, 0.82, 0) end
end
local function Header(index)
    local header = headers[index]
    if header then return header end
    header = CreateFrame("Button", nil, window.body)
    header:SetHeight(HEADER - 4)
    header.icon = header:CreateTexture(nil, "ARTWORK")
    header.icon:SetSize(12, 12); header.icon:SetPoint("LEFT", 0, 0)
    header.text = header:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    header.text:SetJustifyH("LEFT"); header.text:SetWordWrap(false)
    header:SetScript("OnClick", function(self)
        local collapsed = DB().collapsed
        collapsed[self.key] = not collapsed[self.key] or nil
        QueueRebuild()
    end)
    header:SetScript("OnEnter", function(self)
        HeaderColour(self, true)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(self.label or "")
        if self.detail and self.detail ~= "" then GameTooltip:AddLine(self.detail, 0.8, 0.8, 0.8) end
        GameTooltip:AddLine(self.collapsed and "Click to show it again." or "Click to fold it away.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    header:SetScript("OnLeave", function(self) HeaderColour(self, false); GameTooltip:Hide() end)
    headers[index] = header
    return header
end

-- Read every slot once and sort it into the sections to draw.
local function Read(bag, slot)
    local info = Call(C_Container.GetContainerItemInfo, bag, slot)
    if type(info) == "table" and type(info.hyperlink) == "string" and not R.Secret(info.hyperlink) then return info end
end
-- One bag as one section, every slot in place (used and empty), titled "used/size".
local function BagSection(key, bag, slots, label)
    local section = { key = key, label = label, entries = {}, used = 0 }
    for slot = 1, slots do
        local info = Read(bag, slot)
        if info then section.used = section.used + 1 end
        section.entries[slot] = { bag = bag, slot = slot, info = info }
    end
    section.count = section.used .. "/" .. slots
    return section
end
local function BagName(bag, fallback)
    local name = Call(C_Container.GetBagName, bag)
    return type(name) == "string" and name ~= "" and name or fallback
end

-- "By bag" view: the backpack and each bag in order, like the quiver in the type view.
local function CollectByBag()
    local list, free, total = {}, 0, 0
    for _, bag in ipairs(BagIDs()) do
        local slots = NumSlots(bag)
        if slots > 0 then
            local family = Family(bag)
            local fallback = bag == 0 and L("BACKPACK_TOOLTIP", "Backpack") or FAMILY[family] or ("Bag " .. bag)
            local section = BagSection("bag:" .. bag, bag, slots, BagName(bag, fallback))
            if family == 0 then total, free = total + slots, free + slots - section.used end
            list[#list + 1] = section
        end
    end
    local keyring, size = Keyring()
    if keyring then list[#list + 1] = BagSection("keyring", keyring, size, L("KEYRING", "Keyring")) end
    return list, free, total
end

local function Collect()
    local db = DB()
    local groups, specials, empty, free, total, junkValue = {}, {}, {}, 0, 0, 0
    for _, s in ipairs(SECTIONS) do groups[s.key] = {} end
    for _, bag in ipairs(BagIDs()) do
        local slots, family = NumSlots(bag), Family(bag)
        if family ~= 0 and slots > 0 then
            -- A quiver, ammo pouch, soul bag...: its own section, every slot in place.
            specials[#specials + 1] = BagSection("family:" .. family, bag, slots, BagName(bag, FAMILY[family] or "Special Bag"))
        else
            for slot = 1, slots do
                total = total + 1
                local info = Read(bag, slot)
                if info then
                    local c = Classify(info.hyperlink)
                    local key = Section(bag, slot, info, c)
                    local list = groups[key]
                    local count = Number(info.stackCount) and info.stackCount or 1
                    list[#list + 1] = { bag = bag, slot = slot, info = info, itemID = c.itemID or 0,
                        quality = Number(info.quality) and info.quality or 1, count = count }
                    if key == "junk" then
                        -- What the junk is worth, shown on its title (price kept with the item's class).
                        if not c.price then local price = SellPrice(info.hyperlink); if price > 0 then c.price = price end end
                        junkValue = junkValue + (c.price or 0) * count
                    end
                else
                    free = free + 1
                    empty[#empty + 1] = { bag = bag, slot = slot }
                end
            end
        end
    end
    local keyring, size = Keyring()
    if keyring then specials[#specials + 1] = BagSection("keyring", keyring, size, L("KEYRING", "Keyring")) end
    -- Final order: item sections (sorted), special bags and keyring (slot order), empty slots.
    local list = {}
    for _, s in ipairs(SECTIONS) do
        local entries = groups[s.key]
        if #entries > 0 then
            table.sort(entries, Order)
            list[#list + 1] = { key = s.key, label = s.label(entries), entries = entries, count = #entries,
                value = s.key == "junk" and junkValue > 0 and MoneyText(junkValue) or nil }
        end
    end
    for _, special in ipairs(specials) do list[#list + 1] = special end
    if #empty > 0 then list[#list + 1] = { key = "empty", label = L("EMPTY", "Empty"), entries = empty, count = #empty } end
    return list, free, total
end

function module:Rebuild()
    if not window or not window:IsShown() then return end
    local db = DB()
    if type(db.collapsed) ~= "table" then db.collapsed = {} end
    local columns = math.max(6, math.min(16, math.floor(tonumber(db.columns) or 10)))
    local width = math.max(columns * (SLOT + GAP) - GAP, MIN_W - PAD * 2)
    local list, free, total
    if db.view == "bag" then list, free, total = CollectByBag() else list, free, total = Collect() end
    local madeButtons, madeHeaders = made, #headers
    bySlot = {}
    -- Sections flow side by side: each is as wide as its items (up to the full width) and
    -- starts a new row when it does not fit in what is left of the current one.
    local x, y, rowHeight = 0, 0, 0
    for i, section in ipairs(list) do
        local header = Header(i)
        local collapsed = db.collapsed[section.key] == true
        local cols = math.max(1, math.min(#section.entries, columns))
        local blockWidth = cols * (SLOT + GAP) - GAP
        local rows = collapsed and 0 or math.ceil(#section.entries / cols)
        header.key, header.collapsed, header.label = section.key, collapsed, section.label
        header.detail = section.count .. (section.value and ("   " .. section.value) or "")
        header.text:SetText(section.label .. "  |cff9a9aa0" .. header.detail .. "|r")
        -- A folded section is only its title, so it is as wide as the title, not its items.
        local textWidth = collapsed and Measure(header.text)
        if textWidth then blockWidth = math.min(width, math.max(SLOT, 15 + math.ceil(textWidth))) end
        if x > 0 and x + blockWidth > width then x, y, rowHeight = 0, y + rowHeight + ROW_GAP, 0 end
        local titleWidth = math.min(blockWidth + SECTION_GAP - 4, width - x)
        header:ClearAllPoints(); header:SetPoint("TOPLEFT", window.body, "TOPLEFT", x, -y); header:SetWidth(titleWidth)
        header.icon:SetTexture(PLUS); header.icon:SetShown(collapsed)
        header.text:ClearAllPoints()
        if collapsed then header.text:SetPoint("LEFT", header.icon, "RIGHT", 3, 0)
        else header.text:SetPoint("LEFT", header, "LEFT", 0, 0) end
        header.text:SetWidth(math.max(1, titleWidth - (collapsed and 15 or 0)))
        HeaderColour(header, false)
        header:Show()
        if not collapsed then
            for n, entry in ipairs(section.entries) do
                local button = Button(entry.bag, entry.slot)
                if button then
                    local col, row = (n - 1) % cols, math.floor((n - 1) / cols)
                    button:ClearAllPoints()
                    button:SetPoint("TOPLEFT", window.body, "TOPLEFT", x + col * (SLOT + GAP), -(y + HEADER + row * (SLOT + GAP)))
                    Refresh(button, entry.bag, entry.slot, entry.info)
                    bySlot[entry.bag .. ":" .. entry.slot] = button
                end
            end
        end
        x = x + blockWidth + SECTION_GAP
        rowHeight = math.max(rowHeight, HEADER + rows * (SLOT + GAP))
    end
    y = y + rowHeight
    for n = #list + 1, #headers do headers[n]:Hide() end
    for key, button in pairs(pool) do if not bySlot[key] then button:Hide() end end
    window.free:SetText(string.format("%d / %d %s", free, total, FreeWord()))
    -- Orange when the bags are nearly full, red when they are.
    if free == 0 then window.free:SetTextColor(1, 0.25, 0.2)
    elseif free <= 4 then window.free:SetTextColor(1, 0.6, 0.1)
    else window.free:SetTextColor(1, 1, 1) end
    Money()
    if window.search then
        -- A wide box says it takes item levels too; a narrow one keeps the game's own word.
        local searchWidth = math.max(140, width - 110)
        window.search:SetWidth(searchWidth)
        local hint = window.search.Instructions
        if type(hint) == "table" and type(hint.SetText) == "function" then
            pcall(hint.SetText, hint, searchWidth >= 240 and SEARCH_HINT or L("SEARCH", "Search"))
        end
    end
    local height = math.max(y, SLOT)
    window.body:SetSize(width, height)
    window:SetSize(width + PAD * 2, TOP + height + FOOTER_H)
    if made ~= madeButtons or #headers ~= madeHeaders then Darken(window.body) end
end
function QueueRebuild()
    if rebuildQueued then return end
    rebuildQueued = true
    C_Timer.After(0, function() rebuildQueued = false; module:Rebuild() end)
end
-- For Bags.lua: new gear or late item data changes what the buttons show.
function module:QueueRebuild()
    if window and window:IsShown() then QueueRebuild() end
end

------------------------------------------------------------------------------
-- Open / close: mirror Blizzard's bag state
------------------------------------------------------------------------------
local WHILE_OPEN = { "ITEM_LOCK_CHANGED", "BAG_UPDATE_COOLDOWN", "INVENTORY_SEARCH_UPDATE", "BAG_NEW_ITEMS_UPDATED",
    "QUEST_ACCEPTED", "UNIT_QUEST_LOG_CHANGED", "PLAYER_MONEY", "MERCHANT_SHOW", "MERCHANT_CLOSED" }
function module:OnWindowShow()
    for _, event in ipairs(WHILE_OPEN) do events:RegisterEvent(event) end
    self:Rebuild()
end
function module:OnWindowHide()
    for _, event in ipairs(WHILE_OPEN) do events:UnregisterEvent(event) end
    if window and window.search then window.search:SetText("") end
    -- As Blizzard does when a bag closes: what you saw is no longer new.
    if C_NewItems and C_NewItems.RemoveNewItem then
        for key in pairs(bySlot) do
            local bag, slot = key:match("^(%-?%d+):(%d+)$")
            if bag then pcall(C_NewItems.RemoveNewItem, tonumber(bag), tonumber(slot)) end
        end
    end
    CloseBlizzard()
end
local syncQueued = false
local function Sync()
    if syncQueued then return end
    syncQueued = true
    C_Timer.After(0, function()
        syncQueued = false
        if not Live() then return end
        StowBlizzard()
        local open = AnyBagOpen()
        if open and not (window and window:IsShown()) then CreateWindow():Show()
        elseif not open and window and window:IsShown() then window:Hide() end
    end)
end

-- Listened to with the window closed too, for slots gained since the last look: the batched bag
-- update, and the two fired just before combat locks and just after it ends.
local ALWAYS = { "BAG_UPDATE_DELAYED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }
events:SetScript("OnEvent", function(_, event, a, b)
    if event == "PLAYER_REGEN_DISABLED" then Prepare(); return end
    if event == "PLAYER_REGEN_ENABLED" then
        local waiting = next(standIn) ~= nil
        Prepare()
        if waiting and window and window:IsShown() then QueueRebuild() end
        return
    end
    if event == "BAG_UPDATE_DELAYED" then Prepare(true) end
    if not window or not window:IsShown() then return end
    if event == "ITEM_LOCK_CHANGED" then
        -- Picking an item up only greys that one slot; the move itself comes with a bag update.
        local button = Number(a) and Number(b) and bySlot[a .. ":" .. b]
        if button then
            local info = Call(C_Container.GetContainerItemInfo, a, b)
            pcall(SetItemButtonDesaturated, button, type(info) == "table" and info.isLocked)
        end
    elseif event == "BAG_UPDATE_COOLDOWN" then
        for _, button in pairs(bySlot) do pcall(button.UpdateCooldown, button, button.hasItem) end
    elseif event == "PLAYER_MONEY" then
        Money()
    elseif event == "UNIT_QUEST_LOG_CHANGED" then
        if not R.Secret(a) and a == "player" then QueueRebuild() end
    else
        QueueRebuild()
    end
end)

local hooked = false
local function Hook()
    if hooked or not hooksecurefunc then return end
    hooked = true
    if type(UpdateContainerFrameAnchors) == "function" then pcall(hooksecurefunc, "UpdateContainerFrameAnchors", StowBlizzard) end
    for _, frame in ipairs(ContainerFrames()) do
        -- Out of sight at once (no one-frame flash); the window follows on the next frame.
        pcall(frame.HookScript, frame, "OnShow", function(self)
            if Live() then pcall(self.SetAlpha, self, 0) end
            Sync()
        end)
        pcall(frame.HookScript, frame, "OnHide", Sync)
    end
end

function module:OnLogin()
    local db = DB()
    if type(db.window) ~= "boolean" then db.window = false end
    if type(db.newSection) ~= "boolean" then db.newSection = true end
    if type(db.collapsed) ~= "table" then db.collapsed = {} end
    if db.view ~= "type" and db.view ~= "bag" then db.view = "type" end
    db.columns = math.max(6, math.min(16, math.floor(tonumber(db.columns) or 10)))
    db.windowScale = Scale()
end
function module:Apply()
    if not R.ready then return end
    local on = On()
    if on then
        Hook()
        CreateWindow()
        for _, event in ipairs(ALWAYS) do events:RegisterEvent(event) end
        Prepare()
        Darken(window)
        window:SetScale(Scale())
        PlaceWindow()
        self.status = "on"
        Sync()
        if window:IsShown() then QueueRebuild() end
    elseif self.status == "on" then
        self.status = "off"
        for _, event in ipairs(ALWAYS) do events:UnregisterEvent(event) end
        if window then window:Hide() end
        RestoreBlizzard()
    end
end
R.RegisterModule("bagWindow", module)
