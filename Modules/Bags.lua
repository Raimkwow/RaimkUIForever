-- Bags, phase 1: extras drawn on Blizzard's own bag buttons (item level, upgrade arrow,
-- quest glow, stronger quality borders, usable mark, faded junk) and a quest bag that uses
-- the game's own "Assign to: Quest Items" bag flag. Phase 2b: the same extras on the
-- buttons of Blizzard's bank.
--
-- Nothing of Blizzard's is written. Each button gets one child frame of ours, kept in a
-- weak table (never a key on Blizzard's button). Updates ride on Blizzard's own
-- ContainerFrameMixin:UpdateItems (Mainline ContainerFrame.lua, rama forever), which the
-- game already batches per bag update and only runs for open bags, and on the bank panel's
-- own refreshes (BankFrameTemplates.lua): closed bags and a closed bank cost nothing and no
-- code runs per frame. Item facts are cached per hyperlink.
-- Copyright (c) 2026 RaimkEU. All Rights Reserved.
local R = RaimkUIForever
local module = { status = "off" }
local Kit = R.AuraKit

local overlays = setmetatable({}, { __mode = "k" }) -- Blizzard button -> our overlay
local hooked = setmetatable({}, { __mode = "k" })   -- container frame -> true
local items, itemCount = {}, 0                       -- hyperlink -> facts
local equipped, equippedDirty = {}, true             -- inventory slot -> item level
local worn = {}                                      -- inventory slot -> equip location, or false
local pending, retryQueued = false, false
local events = CreateFrame("Frame")

local QUALITY_MIN = 2 -- Uncommon and up get the stronger border / coloured level
local POOR = 0
local GLOW = { 1, 0.78, 0.15 }
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\"
local CACHE_LIMIT = 600
-- Fit to the slot, tuned in game (1.6.0): Blizzard's quality frame art reaches 1 px past the
-- icon, so our copy sits 1 px inside it; the quest glow starts 3 px inside the icon and fades
-- out exactly at its edge, so nothing spills onto the slot's dark frame or the next slot.
local RIM_INSET = 1
local GLOW_INSET, GLOW_REACH = 3, 3

local function DB() return R.GetDB().bags end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f = pcall(fn, ...)
    if not ok or R.Secret(a) then return nil end
    return a, b, c, d, e, f
end
local function Number(value) return not R.Secret(value) and type(value) == "number" and value == value end

-- Settings that draw on the buttons (the quest bag is a separate, one-off action).
local function Drawing(db)
    return db.itemLevel or db.upgradeArrow or db.questGlow or db.qualityBorders or db.usableMark or db.junkFade
end

------------------------------------------------------------------------------
-- Item facts
------------------------------------------------------------------------------
-- Equipment location -> inventory slots it can go in (InventorySlots, Mainline 12.x).
local SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_SHIELD = { 17 },
    INVTYPE_HOLDABLE = { 17 }, INVTYPE_RANGED = { 16 }, INVTYPE_RANGEDRIGHT = { 16 },
}
-- Forever may keep a separate ranged slot (18); use it only if the client reports one.
local function RangedSlots()
    local slot = Call(GetInventorySlotInfo, "RANGEDSLOT")
    if Number(slot) then
        SLOTS.INVTYPE_RANGED, SLOTS.INVTYPE_RANGEDRIGHT = { slot }, { slot }
        SLOTS.INVTYPE_THROWN, SLOTS.INVTYPE_RELIC = { slot }, { slot }
    end
end

local function LevelAt(location)
    if not location or not C_Item then return nil end
    local level = Call(C_Item.GetCurrentItemLevel, location)
    if Number(level) and level > 0 then return level end
end
local function BagLocation(bag, slot)
    if type(ItemLocation) ~= "table" or type(ItemLocation.CreateFromBagAndSlot) ~= "function" then return end
    return Call(ItemLocation.CreateFromBagAndSlot, ItemLocation, bag, slot)
end
local function SlotLocation(slot)
    if type(ItemLocation) ~= "table" or type(ItemLocation.CreateFromEquipmentSlot) ~= "function" then return end
    return Call(ItemLocation.CreateFromEquipmentSlot, ItemLocation, slot)
end
local function CheckEquipped()
    if equippedDirty then equipped, worn, equippedDirty = {}, {}, false end
end
-- Equip location of the item worn in a slot; nil when the slot is empty.
local function WornType(slot)
    CheckEquipped()
    if worn[slot] == nil then
        local link = Call(GetInventoryItemLink, "player", slot)
        local _, _, _, equipLoc = Call(C_Item and C_Item.GetItemInfoInstant, link)
        worn[slot] = link and (type(equipLoc) == "string" and equipLoc or "") or false
    end
    return worn[slot] or nil
end
local function EquippedLevel(slot)
    CheckEquipped()
    local level = equipped[slot]
    if level == nil then
        if Call(GetInventoryItemLink, "player", slot) then
            level = LevelAt(SlotLocation(slot))
            if not level then pending = true; return nil end -- not loaded yet: asked again when it is
        else
            level = 0 -- empty slot: anything wearable is better
        end
        equipped[slot] = level
    end
    return level or nil
end

-- Facts that only depend on the item itself. Item level is read from the bag slot
-- (scaling items), so it is cached by hyperlink too: the link carries the item's bonuses.
local function Facts(link, bag, slot)
    local facts = items[link]
    if facts then return facts end
    if not C_Item then return end
    local itemID, _, _, equipLoc = Call(C_Item.GetItemInfoInstant, link)
    if not Number(itemID) then return end
    facts = { itemID = itemID, slots = type(equipLoc) == "string" and SLOTS[equipLoc] or nil }
    if facts.slots then
        facts.level = LevelAt(BagLocation(bag, slot))
        if not facts.level then pending = true; return facts end -- not loaded: do not cache
        local canUse = C_PlayerInfo and C_PlayerInfo.CanUseItem
        if type(canUse) == "function" then
            local usable = Call(canUse, itemID)
            if usable == nil then pending = true; return facts end
            facts.wearable = usable == true
        else
            facts.wearable = true
        end
    end
    local spell = Call(C_Item.GetItemSpell, link)
    facts.usable = type(spell) == "string" and spell ~= ""
    if itemCount >= CACHE_LIMIT then items, itemCount = {}, 0 end
    items[link], itemCount = facts, itemCount + 1
    return facts
end
-- The hands are not two plain slots. With a two-hander on, the off hand is empty because it has
-- to be: shields and held items compare with the two-hander. A one-hander compares with the off
-- hand only if there is a weapon in it, or it is free and the character can dual wield.
local MAIN, OFF = { 16 }, { 17 }
local HANDS = { 16, 17 }
local OFF_WEAPON = { INVTYPE_WEAPON = true, INVTYPE_WEAPONOFFHAND = true, INVTYPE_WEAPONMAINHAND = true, INVTYPE_2HWEAPON = true }
local function CompareSlots(slots)
    local first, both = slots[1], slots[2] == 17
    if first ~= 17 and not both then return slots end
    local off = WornType(17)
    local twoHander = not off and WornType(16) == "INVTYPE_2HWEAPON"
    if first == 17 then return twoHander and MAIN or OFF end
    if off then return OFF_WEAPON[off] and HANDS or MAIN end
    if twoHander or Call(rawget(_G, "CanDualWield")) ~= true then return MAIN end
    return HANDS
end
local function IsUpgrade(facts)
    if not (facts and facts.slots and facts.level and facts.wearable) then return false end
    local lowest
    for _, slot in ipairs(CompareSlots(facts.slots)) do
        local level = EquippedLevel(slot)
        if level == nil then return false end -- equipped item not loaded: no guess
        if not lowest or level < lowest then lowest = level end
    end
    return lowest ~= nil and facts.level > lowest
end

------------------------------------------------------------------------------
-- Our pieces on a button
------------------------------------------------------------------------------
local function Edge(frame)
    local t = frame:CreateTexture(nil, "OVERLAY", nil, 5)
    t:SetColorTexture(1, 1, 1, 1)
    return t
end
local function Overlay(button)
    local o = overlays[button]
    if o then return o end
    local ok, frame = pcall(CreateFrame, "Frame", nil, button)
    if not ok or not frame then return end
    frame:SetAllPoints(button)
    local level = R.Read(button, "GetFrameLevel")
    if Number(level) then frame:SetFrameLevel(level + 2) end
    frame:EnableMouse(false)
    o = { frame = frame }
    -- The quest glow hugs the icon (the slot), not the button's larger outer box.
    local okHost, host = pcall(CreateFrame, "Frame", nil, frame)
    o.glowHost = okHost and host or frame
    if okHost then host:EnableMouse(false) end
    -- Junk: a dark veil over the icon and the game's own coin mark.
    o.veil = frame:CreateTexture(nil, "OVERLAY", nil, 1)
    o.veil:SetColorTexture(0, 0, 0, 0.55)
    o.coin = frame:CreateTexture(nil, "OVERLAY", nil, 6)
    o.coin:SetAtlas("bags-junkcoin", true); o.coin:SetPoint("TOPLEFT", 1, -1)
    -- Stronger quality border. First choice: a second copy of Blizzard's own quality frame
    -- (IconBorder: same art, same rectangle, so it follows the slot's rounded edge exactly),
    -- added on top in the quality colour. If that art cannot be read: four 2-pixel edges
    -- on the icon itself (never the button's outer box, which is larger than the slot).
    o.rim = frame:CreateTexture(nil, "OVERLAY", nil, 5)
    o.rim:SetBlendMode("ADD")
    local inner = R.Safe(button.icon) and button.icon or (R.Safe(button.Icon) and button.Icon) or frame
    if o.glowHost ~= frame then
        o.glowHost:SetPoint("TOPLEFT", inner, "TOPLEFT", GLOW_INSET, -GLOW_INSET)
        o.glowHost:SetPoint("BOTTOMRIGHT", inner, "BOTTOMRIGHT", -GLOW_INSET, GLOW_INSET)
    end
    o.veil:SetAllPoints(inner)
    o.edges = { Edge(frame), Edge(frame), Edge(frame), Edge(frame) }
    local e = o.edges
    e[1]:SetPoint("TOPLEFT", inner); e[1]:SetPoint("TOPRIGHT", inner); e[1]:SetHeight(2)
    e[2]:SetPoint("BOTTOMLEFT", inner); e[2]:SetPoint("BOTTOMRIGHT", inner); e[2]:SetHeight(2)
    e[3]:SetPoint("TOPLEFT", inner, "TOPLEFT", 0, -2); e[3]:SetPoint("BOTTOMLEFT", inner, "BOTTOMLEFT", 0, 2); e[3]:SetWidth(2)
    e[4]:SetPoint("TOPRIGHT", inner, "TOPRIGHT", 0, -2); e[4]:SetPoint("BOTTOMRIGHT", inner, "BOTTOMRIGHT", 0, 2); e[4]:SetWidth(2)
    -- Usable: a small corner mark, top right.
    o.usable = frame:CreateTexture(nil, "OVERLAY", nil, 6)
    o.usable:SetTexture(MEDIA .. "bag-usable.tga"); o.usable:SetSize(14, 14)
    o.usable:SetPoint("TOPRIGHT", -1, -1); o.usable:SetVertexColor(0.35, 1, 0.45, 0.95)
    -- Upgrade: the game's own green arrow, top left.
    o.arrow = frame:CreateTexture(nil, "OVERLAY", nil, 7)
    o.arrow:SetAtlas("bags-greenarrow", true); o.arrow:SetPoint("TOPLEFT", 0, 0)
    -- Item level, bottom right (gear never stacks, so the count is not there).
    o.level = frame:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    o.level:SetPoint("BOTTOMRIGHT", -2, 2); o.level:SetJustifyH("RIGHT")
    overlays[button] = o
    module.hasOverlays = true
    return o
end
local function HideAll(o)
    o.veil:Hide(); o.coin:Hide(); o.usable:Hide(); o.arrow:Hide(); o.level:Hide(); o.rim:Hide()
    for _, edge in ipairs(o.edges) do edge:Hide() end
    if Kit then pcall(Kit.PaintGlow, o.glowHost, "off") end
end
local function QualityRGB(quality)
    if not Number(quality) then return end
    if C_Item and C_Item.GetItemQualityColor then
        local r, g, b = Call(C_Item.GetItemQualityColor, quality)
        if Number(r) and Number(g) and Number(b) then return r, g, b end
    end
    local c = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality]
    if type(c) == "table" and Number(c.r) then return c.r, c.g, c.b end
end

-- Copy Blizzard's quality frame (art + rectangle) onto our texture. Read only, never written.
local function CopyBorder(rim, native, r, g, b)
    if not R.Safe(native) or R.Read(native, "GetObjectType") ~= "Texture" then return false end
    local atlas = R.Atlas(native)
    if atlas then
        if not pcall(rim.SetAtlas, rim, atlas) then return false end
    else
        local file = R.Read(native, "GetTexture")
        if file == nil or not pcall(rim.SetTexture, rim, file) then return false end
        local ok, a, b2, c, d, e, f, g2, h = pcall(native.GetTexCoord, native)
        if ok and Number(a) and Number(b2) and Number(c) and Number(d) and Number(e) and Number(f)
            and Number(g2) and Number(h) then
            pcall(rim.SetTexCoord, rim, a, b2, c, d, e, f, g2, h)
        end
    end
    rim:ClearAllPoints()
    if not pcall(rim.SetPoint, rim, "TOPLEFT", native, "TOPLEFT", RIM_INSET, -RIM_INSET) then return false end
    rim:SetPoint("BOTTOMRIGHT", native, "BOTTOMRIGHT", -RIM_INSET, RIM_INSET)
    rim:SetVertexColor(r, g, b, 1)
    return true
end

-- Bag and slot of a button: bag buttons answer GetBagID/GetID; bank buttons
-- (BankPanelItemButtonMixin) answer GetBankTabID/GetContainerSlotID.
local function Where(button)
    local bag, slot = Call(button.GetBagID, button), Call(button.GetID, button)
    if Number(bag) and Number(slot) then return bag, slot end
    return Call(button.GetBankTabID, button), Call(button.GetContainerSlotID, button)
end

local function Paint(button, db)
    local bag, slot = Where(button)
    if not Number(bag) or not Number(slot) then return end
    local info = Call(C_Container.GetContainerItemInfo, bag, slot)
    local o = overlays[button]
    if type(info) ~= "table" or R.Secret(info.hyperlink) or type(info.hyperlink) ~= "string" then
        if o then HideAll(o) end
        return
    end
    o = o or Overlay(button)
    if not o then return end
    local quality = Number(info.quality) and info.quality or nil
    local facts = Facts(info.hyperlink, bag, slot)
    local r, g, b = QualityRGB(quality)

    -- Junk: gray items that sell.
    local junk = db.junkFade and quality == POOR and info.hasNoValue ~= true
    junk = junk and true or false
    o.veil:SetShown(junk); o.coin:SetShown(junk)

    -- Stronger border for Uncommon and up.
    local border = db.qualityBorders and quality and quality >= QUALITY_MIN and r
    local copied = border and CopyBorder(o.rim, button.IconBorder, r, g, b)
    o.rim:SetShown(copied and true or false)
    for _, edge in ipairs(o.edges) do
        if border and not copied then edge:SetVertexColor(r, g, b, 1) end
        edge:SetShown(border and not copied and true or false)
    end

    -- Item level on gear.
    local level = db.itemLevel and facts and facts.slots and facts.level
    if level then
        o.level:SetText(level)
        if db.levelColor and r and quality >= QUALITY_MIN then o.level:SetTextColor(r, g, b, 1)
        else o.level:SetTextColor(1, 1, 1, 1) end
    end
    o.level:SetShown(level and true or false)

    o.arrow:SetShown(db.upgradeArrow and IsUpgrade(facts) or false)
    o.usable:SetShown(db.usableMark and facts and facts.usable and not junk or false)

    -- Quest glow: quest starters always pulse; other quest items follow the setting.
    if Kit then
        local style = "off"
        if db.questGlow then
            local quest = Call(C_Container.GetContainerItemQuestInfo, bag, slot)
            if type(quest) == "table" then
                local id = not R.Secret(quest.questID) and quest.questID or nil
                if id and quest.isActive ~= true then style = "pulse"
                elseif id or quest.isQuestItem == true then style = db.questGlowStyle == "steady" and "steady" or "pulse" end
            end
        end
        pcall(Kit.PaintGlow, o.glowHost, style, GLOW, GLOW_REACH, style == "pulse" and 1 or 0.85)
    end
end

-- Bags list their buttons as (index, button); the bank's button pool as (button, true).
local function PaintFrame(frame)
    if not R.compatible then return end
    local db = DB()
    local on = Drawing(db)
    local ok, iterator, state, start = pcall(frame.EnumerateValidItems, frame)
    if not ok or type(iterator) ~= "function" then return end
    for first, second in iterator, state, start do
        local button = type(first) == "table" and first or second
        if R.Safe(button) then
            if on then
                local done = pcall(Paint, button, db)
                if not done and overlays[button] then HideAll(overlays[button]) end
            elseif overlays[button] then
                HideAll(overlays[button])
            end
        end
    end
end

local function ContainerFrames()
    local list = {}
    if R.Safe(ContainerFrameCombinedBags) then list[#list + 1] = ContainerFrameCombinedBags end
    for i = 1, tonumber(NUM_CONTAINER_FRAMES) or 13 do
        local frame = _G["ContainerFrame" .. i]
        if R.Safe(frame) then list[#list + 1] = frame end
    end
    return list
end
-- Blizzard's bank panel (BankFrame.BankPanel), once the game has built it.
local function BankPanel()
    local bank = rawget(_G, "BankFrame")
    local panel = R.Safe(bank) and bank.BankPanel
    if R.Safe(panel) then return panel end
end
local function PaintOpen()
    for _, frame in ipairs(ContainerFrames()) do
        if R.Read(frame, "IsShown") then PaintFrame(frame) end
    end
    local panel = BankPanel()
    if panel and R.Read(panel, "IsVisible") then PaintFrame(panel) end
end
-- What is open now, on Blizzard's bags or on our window, which repaints its own buttons.
local function Repaint()
    if not DB().window then PaintOpen(); return end
    local panel = BankPanel()
    if panel and R.Read(panel, "IsVisible") then PaintFrame(panel) end
    local window = R.modules.bagWindow
    if window and window.QueueRebuild then window:QueueRebuild() end
end
local function WaitForItems()
    if pending then events:RegisterEvent("GET_ITEM_INFO_RECEIVED") end
end
-- Item data that was not loaded yet: one repaint of the open bags once the game has it.
local function Retry()
    if retryQueued then return end
    retryQueued = true
    C_Timer.After(0.25, function()
        retryQueued = false
        pending = false
        events:UnregisterEvent("GET_ITEM_INFO_RECEIVED") -- listened to again if something is still missing
        Repaint()
        WaitForItems()
    end)
end
local function Hook(frame)
    if hooked[frame] or type(frame.UpdateItems) ~= "function" or not hooksecurefunc then return end
    local ok = pcall(hooksecurefunc, frame, "UpdateItems", function(self)
        -- Off: a bag painted earlier is cleared once when it shows again.
        if not Drawing(DB()) and not module.hasOverlays then return end
        if DB().window then return end -- Blizzard's bags are out of sight; the window paints its own
        PaintFrame(self)
        WaitForItems()
    end)
    if ok then hooked[frame] = true end
end
-- The bank panel builds its buttons for a page (GenerateItemSlotsForSelectedTab) and
-- refreshes them after a batch of bag updates (RefreshAllItemsForSelectedTab); both are the
-- panel's own methods, hooked on the panel, after Blizzard has drawn each button.
local function HookBank()
    local panel = BankPanel()
    if not panel or hooked[panel] or not hooksecurefunc then return end
    local function After(self)
        if not Drawing(DB()) and not module.hasOverlays then return end
        PaintFrame(self)
        WaitForItems()
    end
    local done = false
    for _, method in ipairs({ "GenerateItemSlotsForSelectedTab", "RefreshAllItemsForSelectedTab" }) do
        if type(panel[method]) == "function" and pcall(hooksecurefunc, panel, method, After) then done = true end
    end
    if done then hooked[panel] = true end
end

events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_EQUIPMENT_CHANGED" then
        equippedDirty = true
        if DB().upgradeArrow then Repaint(); WaitForItems() end
    elseif event == "PLAYER_LEVEL_UP" then
        items, itemCount, equippedDirty = {}, 0, true -- heirlooms and level-gated gear
        Repaint(); WaitForItems()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        Retry()
    elseif event == "BAG_CONTAINER_UPDATE" then
        module:ApplyQuestBag()
    end
end)

-- The RaimkUI bag window (BagWindow.lua) paints its own buttons through this.
function module:PaintButton(button)
    local db = DB()
    if Drawing(db) then
        if not pcall(Paint, button, db) and overlays[button] then HideAll(overlays[button]) end
        WaitForItems()
    elseif overlays[button] then
        HideAll(overlays[button])
    end
end

------------------------------------------------------------------------------
-- Quest bag: the game's own bag flag (bags 1-4 only; the backpack cannot be assigned).
------------------------------------------------------------------------------
local function QuestFlag() return Enum and Enum.BagSlotFlags and Enum.BagSlotFlags.ClassQuestItems end
local function BagExists(bag)
    local slots = Call(C_Container.GetContainerNumSlots, bag)
    return Number(slots) and slots > 0
end
-- Per character, outside profiles: the bag whose Quest Items flag this addon set.
local function Owned(value)
    local root = R.GetDB()
    if type(root.questBagOwned) ~= "table" then root.questBagOwned = {} end
    local key = R.CharacterKey and R.CharacterKey() or "?"
    if value ~= nil then root.questBagOwned[key] = value ~= 0 and value or nil end
    local owned = tonumber(root.questBagOwned[key]) or 0
    return (owned >= 1 and owned <= 4) and owned or 0
end
function module:ApplyQuestBag()
    local db, flag = DB(), QuestFlag()
    if not flag or not C_Container or type(C_Container.SetBagSlotFlag) ~= "function" then
        self.questStatus = "Bag assignment is not available in this client."
        return
    end
    if R.MutationsLocked() then R.Defer("bags"); return end
    local wanted, owned = db.questBag, Owned()
    -- Give back the bag we flagged before, only if the flag is still ours.
    if owned ~= 0 and owned ~= wanted then
        if Call(C_Container.GetBagSlotFlag, owned, flag) == true then
            pcall(C_Container.SetBagSlotFlag, owned, flag, false)
        end
        Owned(0)
    end
    if wanted == 0 then self.questStatus = nil; return end
    if not BagExists(wanted) then
        self.questStatus = "There is no bag in slot " .. wanted .. "."
        return
    end
    if Call(C_Container.GetBagSlotFlag, wanted, flag) ~= true then
        if not pcall(C_Container.SetBagSlotFlag, wanted, flag, true) then
            self.questStatus = "The game refused the assignment; it will be retried."
            return
        end
    end
    Owned(wanted)
    self.questStatus = "Bag " .. wanted .. " collects quest items. Sort to move the ones you carry."
end
function module:SortNow()
    if R.MutationsLocked() then R.Print("Bags can be sorted after combat."); return end
    if C_Container and type(C_Container.SortBags) == "function" then pcall(C_Container.SortBags) end
end

------------------------------------------------------------------------------
function module:OnLogin()
    local db = DB()
    for _, key in ipairs({ "itemLevel", "levelColor", "upgradeArrow", "questGlow", "qualityBorders",
        "usableMark", "junkFade" }) do
        if type(db[key]) ~= "boolean" then db[key] = R.defaults.bags[key] end
    end
    if db.questGlowStyle ~= "steady" then db.questGlowStyle = "pulse" end
    local v = tonumber(db.questBag) or 0
    db.questBag = (v >= 1 and v <= 4) and math.floor(v) or 0
    RangedSlots()
end
function module:Apply()
    if not R.ready or not R.compatible then return end
    local db = DB()
    local drawing = Drawing(db)
    if drawing then
        for _, frame in ipairs(ContainerFrames()) do Hook(frame) end
        HookBank()
    end
    if drawing ~= self.listening then
        self.listening = drawing
        if drawing then
            events:RegisterEvent("PLAYER_EQUIPMENT_CHANGED"); events:RegisterEvent("PLAYER_LEVEL_UP")
        else
            events:UnregisterEvent("PLAYER_EQUIPMENT_CHANGED"); events:UnregisterEvent("PLAYER_LEVEL_UP")
            events:UnregisterEvent("GET_ITEM_INFO_RECEIVED")
        end
    end
    -- Settings changed: repaint (or clear) what is open now. Hidden bags repaint on open.
    Repaint()
    if drawing then WaitForItems() end
    local questBag = db.questBag ~= 0 or Owned() ~= 0
    if questBag ~= self.watchingBags then
        self.watchingBags = questBag
        if questBag then events:RegisterEvent("BAG_CONTAINER_UPDATE") else events:UnregisterEvent("BAG_CONTAINER_UPDATE") end
    end
    self:ApplyQuestBag()
    self.status = drawing and "on" or "off"
end
R.RegisterModule("bags", module)
