-- Bags, phase 2b: item counts across your characters on item tooltips. Each character's
-- bags and bank, and the warband bank, are saved account-wide (outside profiles), so any
-- character can see where the rest of a stack waits.
--
-- Off by default: while off nothing is registered and nothing is saved. While on, only
-- the bags that changed are read again (BAG_UPDATE marks them; the read waits for the
-- game's batched BAG_UPDATE_DELAYED and, in combat, for combat to end). The bank can only
-- be read at the banker: its tabs are read when it opens and when they change while it is
-- open, and what was read stays saved after it closes. Tooltips use the game's own
-- TooltipDataProcessor; the last item's lines are kept until something changes.
-- Copyright (c) 2026 RaimkEU. All Rights Reserved.
local R = RaimkUIForever
local module = { status = "off" }
local events = CreateFrame("Frame")

local EVENTS = { "BAG_UPDATE", "BAG_UPDATE_DELAYED", "BAG_CONTAINER_UPDATE", "BANKFRAME_OPENED",
    "BANKFRAME_CLOSED", "BANK_TABS_CHANGED", "PLAYERBANKSLOTS_CHANGED" }
local MUTED = "|cff9a9aa0"
local dirty = {}            -- container id -> true: read it again
local bankOpen, viewable = false, {} -- "bank" / "warband" -> the banker shows it
local flushQueued, waitingCombat, hooked = false, false, false
local version = 0           -- bumped on every saved change; tooltips rebuild only then
local cache = { version = -1 }
local bankKinds             -- container id -> "bank" | "warband" (Enum.BagIndex)

local function DB() return R.GetDB().bags end
local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if not ok or R.Secret(a) then return nil end
    return a, b, c, d
end
local function Number(value) return not R.Secret(value) and type(value) == "number" and value == value end
-- The game's own words, so the lines follow the client language; English is the fallback.
local function L(global, fallback)
    local value = rawget(_G, global)
    return type(value) == "string" and value ~= "" and value or fallback
end

------------------------------------------------------------------------------
-- Saved data: RaimkUIForeverDB.inventory (account data, not settings)
-- chars["Name - Realm"] = { name, realm, class, bankSeen,
--     bags = { [bag] = { [itemID] = count } }, bank = { [tab] = { [itemID] = count } } }
-- warband = { [tab] = { [itemID] = count } }
------------------------------------------------------------------------------
local function Store()
    local root = R.GetDB()
    if type(root.inventory) ~= "table" then root.inventory = {} end
    local inv = root.inventory
    if type(inv.chars) ~= "table" then inv.chars = {} end
    if type(inv.warband) ~= "table" then inv.warband = {} end
    return inv
end
-- Read only: the options list must not create saved data while counts are off.
local function Saved()
    local inv = R.GetDB().inventory
    if type(inv) == "table" and type(inv.chars) == "table" then return inv end
end
local function Me()
    local key = module.key
    if not key then return end
    local chars = Store().chars
    local record = chars[key]
    if type(record) ~= "table" then record = {}; chars[key] = record end
    if type(record.bags) ~= "table" then record.bags = {} end
    if type(record.bank) ~= "table" then record.bank = {} end
    record.name, record.realm, record.class = module.name, module.realm, module.class
    return record
end

------------------------------------------------------------------------------
-- Containers
------------------------------------------------------------------------------
-- Backpack, bags and reagent bag, plus Forever's keyring (fixed for the session).
local bagIDs
local function BagIDs()
    if bagIDs then return bagIDs end
    bagIDs = {}
    local last = tonumber(rawget(_G, "NUM_TOTAL_BAG_FRAMES")) or tonumber(rawget(_G, "NUM_BAG_SLOTS")) or 4
    for bag = 0, last do bagIDs[bag] = true end
    local keyring = rawget(_G, "KEYRING_CONTAINER")
    if not Number(keyring) then keyring = Enum and Enum.BagIndex and Enum.BagIndex.Keyring end
    if Number(keyring) then bagIDs[keyring] = true end
    return bagIDs
end
local function BankKinds()
    if bankKinds then return bankKinds end
    bankKinds = {}
    local index = Enum and Enum.BagIndex
    if type(index) == "table" then
        for name, id in pairs(index) do
            if type(name) == "string" and Number(id) then
                if name:find("^CharacterBankTab_%d+$") then bankKinds[id] = "bank"
                elseif name:find("^AccountBankTab_%d+$") then bankKinds[id] = "warband" end
            end
        end
    end
    return bankKinds
end
local BANK_TYPES = { bank = "Character", warband = "Account" }
local function BankType(kind)
    local types = Enum and Enum.BankType
    return type(types) == "table" and types[BANK_TYPES[kind]] or nil
end
-- Tabs bought for one bank: C_Bank.FetchPurchasedBankTabIDs, or the IDs of the tab data.
-- nil when the client gives no answer, which is not the same as having no tabs.
local function PurchasedTabs(kind)
    local bankType, set = BankType(kind), {}
    if bankType == nil or not C_Bank then return nil end
    local ids = Call(C_Bank.FetchPurchasedBankTabIDs, bankType)
    if type(ids) ~= "table" then
        local data = Call(C_Bank.FetchPurchasedBankTabData, bankType)
        if type(data) ~= "table" then return nil end
        ids = {}
        for _, tab in ipairs(data) do if type(tab) == "table" then ids[#ids + 1] = tab.ID end end
    end
    for _, id in ipairs(ids) do if Number(id) then set[id] = true end end
    return set
end
local function CanView(kind)
    if not bankOpen or not viewable[kind] then return false end
    local bankType = BankType(kind)
    local can = C_Bank and bankType ~= nil and Call(C_Bank.CanViewBank, bankType)
    return can ~= false -- no answer from the client: trust the open bank
end

-- item id -> count for one container; nil when it is empty or has no bag in it.
-- false: the backpack or a bank tab, which always have slots, reports none (data not loaded):
-- keep what was saved. MarkBank drops the tabs that are really gone.
local function Read(bag)
    local slots = Call(C_Container.GetContainerNumSlots, bag)
    if not Number(slots) or slots <= 0 then
        if bag == 0 or BankKinds()[bag] then return false end
        return nil
    end
    local counts, any = {}, false
    for slot = 1, slots do
        local info = Call(C_Container.GetContainerItemInfo, bag, slot)
        if type(info) == "table" then
            local id, count = info.itemID, info.stackCount
            if Number(id) and Number(count) and count > 0 then
                counts[id] = (counts[id] or 0) + count
                any = true
            end
        end
    end
    return any and counts or nil
end

local function Flush()
    if not next(dirty) then return end
    local record = Me()
    if not record then return end
    local bags, kinds, warband = BagIDs(), BankKinds(), Store().warband
    for bag in pairs(dirty) do
        local kind = bags[bag] and "bags" or kinds[bag]
        if kind == "bags" then
            local counts = Read(bag)
            if counts ~= false then record.bags[bag] = counts; dirty[bag] = nil; version = version + 1 end
        else
            if (kind == "bank" or kind == "warband") and CanView(kind) then
                local target = kind == "bank" and record.bank or warband
                local counts = Read(bag)
                if counts ~= false then
                    target[bag] = counts; version = version + 1
                    if kind == "bank" then record.bankSeen = true end
                end
            end
            dirty[bag] = nil -- a closed bank is never read: what was saved stays
        end
    end
end
local function QueueFlush()
    if flushQueued then return end
    if InCombatLockdown() and not bankOpen then
        if not waitingCombat then waitingCombat = true; events:RegisterEvent("PLAYER_REGEN_ENABLED") end
        return
    end
    flushQueued = true
    C_Timer.After(0, function() flushQueued = false; Flush() end)
end
local function MarkBags()
    for bag in pairs(BagIDs()) do dirty[bag] = true end
end
-- The bank's tabs as the banker shows them; saved tabs that are gone are dropped.
local function MarkBank()
    if not bankOpen then return end
    local record = Me()
    if not record then return end
    for _, kind in ipairs({ "bank", "warband" }) do
        if CanView(kind) then
            local tabs = PurchasedTabs(kind)
            local target = kind == "bank" and record.bank or Store().warband
            -- Without an answer nothing saved is dropped, and the tabs already known are read.
            for id in pairs(tabs and target or {}) do if not tabs[id] then target[id] = nil; version = version + 1 end end
            for id in pairs(tabs or target) do dirty[id] = true end
        end
    end
end
local function BankViewable()
    viewable = {}
    for kind in pairs(BANK_TYPES) do
        local bankType = BankType(kind)
        local can = C_Bank and bankType ~= nil and Call(C_Bank.CanViewBank, bankType)
        -- No C_Bank answer: only the character bank is assumed.
        if can == nil then can = kind == "bank" end
        viewable[kind] = can == true
    end
end

events:SetScript("OnEvent", function(_, event, arg)
    if event == "BAG_UPDATE" then
        if Number(arg) then dirty[arg] = true end
    elseif event == "BAG_UPDATE_DELAYED" then
        QueueFlush()
    elseif event == "BANKFRAME_OPENED" then
        bankOpen = true
        BankViewable(); MarkBank(); Flush()
    elseif event == "BANKFRAME_CLOSED" then
        Flush() -- anything still pending, read while the bank can still be seen
        bankOpen, viewable = false, {}
    elseif event == "BAG_CONTAINER_UPDATE" or event == "BANK_TABS_CHANGED" or event == "PLAYERBANKSLOTS_CHANGED" then
        MarkBags(); MarkBank(); QueueFlush()
    elseif event == "PLAYER_REGEN_ENABLED" then
        waitingCombat = false
        events:UnregisterEvent("PLAYER_REGEN_ENABLED")
        QueueFlush()
    end
end)

------------------------------------------------------------------------------
-- Tooltip lines
------------------------------------------------------------------------------
local function Sum(containers, id)
    local total = 0
    if type(containers) ~= "table" then return 0 end
    for _, counts in pairs(containers) do
        local n = type(counts) == "table" and counts[id]
        if Number(n) then total = total + n end
    end
    return total
end
-- Who has the item: this character first, then the most first. False when only this
-- character's bags hold it (the bag already shows that).
local function Holders(id)
    if cache.id == id and cache.version == version then return cache.result end
    local inv, list, total, elsewhere = Saved(), {}, 0, false
    for key, record in pairs(inv and inv.chars or {}) do
        if type(record) == "table" then
            local bags, bank = Sum(record.bags, id), Sum(record.bank, id)
            if bags + bank > 0 then
                local mine = key == module.key
                list[#list + 1] = { key = key, record = record, bags = bags, bank = bank, total = bags + bank, mine = mine }
                total = total + bags + bank
                if not mine or bank > 0 then elsewhere = true end
            end
        end
    end
    local warband = inv and Sum(inv.warband, id) or 0
    if warband > 0 then elsewhere = true; total = total + warband end
    table.sort(list, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        if a.total ~= b.total then return a.total > b.total end
        return a.key < b.key
    end)
    local result = elsewhere and { list = list, warband = warband, total = total } or false
    cache.id, cache.version, cache.result = id, version, result
    return result
end
local function Hex(v) return math.floor(math.max(0, math.min(1, v)) * 255 + 0.5) end
local function ClassName(record, key)
    local name = type(record.name) == "string" and record.name ~= "" and record.name or key
    local color = type(record.class) == "string" and RAID_CLASS_COLORS and RAID_CLASS_COLORS[record.class]
    if type(color) == "table" and type(color.colorStr) == "string" then
        name = "|c" .. color.colorStr .. name .. "|r"
    elseif type(color) == "table" and Number(color.r) and Number(color.g) and Number(color.b) then
        name = string.format("|cff%02x%02x%02x%s|r", Hex(color.r), Hex(color.g), Hex(color.b), name)
    end
    if type(record.realm) == "string" and record.realm ~= "" and record.realm ~= module.realm then
        name = name .. MUTED .. " - " .. record.realm .. "|r"
    end
    return name
end
local function Where(entry)
    local bags, bank = L("HUD_EDIT_MODE_BAGS_LABEL", "Bags"), L("BANK", "Bank")
    if entry.bags > 0 and entry.bank > 0 then
        return string.format("%d  %s(%s %d · %s %d)|r", entry.total, MUTED, bags, entry.bags, bank, entry.bank)
    end
    return string.format("%d  %s(%s)|r", entry.total, MUTED, entry.bank > 0 and bank or bags)
end

local function OnTooltip(tooltip, data)
    if not module.listening or DB().counts ~= true then return end
    if tooltip ~= rawget(_G, "GameTooltip") and tooltip ~= rawget(_G, "ItemRefTooltip") then return end
    local id = type(data) == "table" and data.id
    if not Number(id) or not R.Safe(tooltip) then return end
    if next(dirty) then Flush() end
    local holders = Holders(id)
    if not holders then return end
    pcall(tooltip.AddLine, tooltip, " ")
    for _, entry in ipairs(holders.list) do
        pcall(tooltip.AddDoubleLine, tooltip, ClassName(entry.record, entry.key), Where(entry), 1, 1, 1, 1, 1, 1)
    end
    if holders.warband > 0 then
        local c = rawget(_G, "ACCOUNT_WIDE_FONT_COLOR")
        local r, g, b = 0, 0.8, 1
        if type(c) == "table" and Number(c.r) and Number(c.g) and Number(c.b) then r, g, b = c.r, c.g, c.b end
        pcall(tooltip.AddDoubleLine, tooltip, L("ACCOUNT_BANK_PANEL_TITLE", "Warband Bank"), tostring(holders.warband),
            r, g, b, 1, 1, 1)
    end
    if #holders.list + (holders.warband > 0 and 1 or 0) > 1 then
        pcall(tooltip.AddDoubleLine, tooltip, MUTED .. L("TOTAL", "Total") .. "|r", tostring(holders.total), 1, 1, 1, 1, 1, 1)
    end
end
local function HookTooltip()
    if hooked then return end
    local processor = rawget(_G, "TooltipDataProcessor")
    local itemType = Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item
    if type(processor) ~= "table" or type(processor.AddTooltipPostCall) ~= "function" or itemType == nil then return end
    -- Once per session: post-calls cannot be removed, so the callback itself checks the setting.
    hooked = pcall(processor.AddTooltipPostCall, itemType, OnTooltip)
end

------------------------------------------------------------------------------
-- Options list
------------------------------------------------------------------------------
-- Saved characters for the options page: this character first, then by name.
function module:Characters()
    local list, inv, saved = {}, Saved(), false
    for key, record in pairs(inv and inv.chars or {}) do
        if type(key) == "string" and type(record) == "table" then
            list[#list + 1] = { key = key, label = ClassName(record, key), bank = record.bankSeen == true, mine = key == self.key }
            saved = saved or key == self.key
        end
    end
    -- Just turned on: this character is listed before its first read is saved.
    if not saved and self.key and DB().counts == true then
        list[#list + 1] = { key = self.key, label = ClassName({ name = self.name, realm = self.realm, class = self.class }, self.key),
            bank = false, mine = true }
    end
    table.sort(list, function(a, b)
        if a.mine ~= b.mine then return a.mine end
        return a.key < b.key
    end)
    return list
end
-- Another character's saved items (a deleted or renamed character). This one stays.
function module:Forget(key)
    local inv = Saved()
    if key == self.key or not inv or type(inv.chars[key]) ~= "table" then return false end
    inv.chars[key] = nil
    version = version + 1
    return true
end

------------------------------------------------------------------------------
function module:OnLogin()
    local db = DB()
    if type(db.counts) ~= "boolean" then db.counts = false end
    self.key = R.CharacterKey and R.CharacterKey() or nil
    local okName, name = pcall(UnitName, "player")
    self.name = okName and not R.Secret(name) and type(name) == "string" and name or nil
    local okRealm, realm = pcall(GetRealmName)
    self.realm = okRealm and not R.Secret(realm) and type(realm) == "string" and realm or ""
    local okClass, _, class = pcall(UnitClass, "player")
    self.class = okClass and not R.Secret(class) and type(class) == "string" and class or nil
end
function module:Apply()
    if not R.ready or not R.compatible then return end
    local on = DB().counts == true and self.key ~= nil
    if on ~= self.listening then
        self.listening = on
        for _, event in ipairs(EVENTS) do
            if on then pcall(events.RegisterEvent, events, event) else events:UnregisterEvent(event) end
        end
        if on then
            HookTooltip()
            MarkBags(); QueueFlush() -- everything once; afterwards only what changes
        else
            for bag in pairs(dirty) do dirty[bag] = nil end
            if waitingCombat then waitingCombat = false; events:UnregisterEvent("PLAYER_REGEN_ENABLED") end
        end
    end
    self.status = on and "on" or "off"
end
R.RegisterModule("itemCounts", module)
