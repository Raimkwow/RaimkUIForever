local R = RaimkUIForever
-- Flyouts: one button on an action bar slot that opens a column of the same family (food,
-- drink, potions, pet, poisons...). Built for Forever 1.60.1 (source 70938):
--   * Blizzard's own flyouts (C_Flyout, SpellFlyout) take their content from the server, so
--     they cannot hold our families. Everything here is our own secure frames instead.
--   * The family button is a SecureHandlerClickTemplate laid over a Blizzard action button
--     (parented to its bar, so it hides with the bar). Opening and closing run as restricted
--     snippets, so both work in combat. Blizzard's buttons are never written to.
--   * Each entry is a SecureActionButtonTemplate (type item / spell / macro). Attributes and
--     which entries exist can only change out of combat: items looted in combat join the
--     column when it ends, and an empty stack just greys out until then.
--   * Item counts and item cooldowns are plain values in Forever; spell cooldowns can be
--     secret, so they go to the cooldown widget as a duration object and are never read.
--   * Work happens only on game events (bags, spells, bindings, cooldowns). Nothing runs
--     every frame.
local module = { status = "Off", records = {}, entries = {}, waitingItems = false }
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\"
local FRAMES = { silver = MEDIA .. "button-silver.tga", fine = MEDIA .. "button-fine.tga",
    bronze = MEDIA .. "button-bronze.tga", bronzefine = MEDIA .. "button-bronzefine.tga" }
local MASK = MEDIA .. "button-mask.tga"
local BORDER = { 0.02, 0.018, 0.016, 1 }
local BACKDROP = { 0.14, 0.13, 0.12, 0.45 }
local SQUARE_TRIM, MAX_SLOTS, GAP, PAD, DEFAULT_SIZE = 0.07, 12, 4, 3, 36
-- Bars a flyout can sit on, and the key-binding command of each bar's buttons (used when a
-- button has no commandName field).
local BARS = { "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft",
    "MultiBar5", "MultiBar6", "MultiBar7" }
local BAR_SET = {}
for _, name in ipairs(BARS) do BAR_SET[name] = true end
local BINDINGS = { MainActionBar = "ACTIONBUTTON", MultiBarBottomLeft = "MULTIACTIONBAR1BUTTON",
    MultiBarBottomRight = "MULTIACTIONBAR2BUTTON", MultiBarRight = "MULTIACTIONBAR3BUTTON",
    MultiBarLeft = "MULTIACTIONBAR4BUTTON", MultiBar5 = "MULTIACTIONBAR5BUTTON", MultiBar6 = "MULTIACTIONBAR6BUTTON",
    MultiBar7 = "MULTIACTIONBAR7BUTTON" }
local DIRECTIONS = { up = true, down = true, left = true, right = true }

-- Families ------------------------------------------------------------------------------
-- Item families come from the bags; spell families from the spellbook (base rank IDs, cast by
-- name so the highest rank you know is used).
local FAMILIES = {
    { key = "food", label = "Food", icon = "Interface\\Icons\\INV_Misc_Food_15" },
    { key = "drink", label = "Drink", icon = "Interface\\Icons\\INV_Drink_07" },
    { key = "potions", label = "Potions", icon = "Interface\\Icons\\INV_Potion_51" },
    { key = "elixirs", label = "Elixirs & Flasks", icon = "Interface\\Icons\\INV_Potion_32" },
    { key = "scrolls", label = "Scrolls", icon = "Interface\\Icons\\INV_Scroll_03" },
    { key = "bandages", label = "Bandages", icon = "Interface\\Icons\\INV_Misc_Bandage_15" },
    { key = "poisons", label = "Poisons", class = "ROGUE", icon = "Interface\\Icons\\Ability_Poisons" },
    { key = "pet", label = "Pet", class = "HUNTER", spells = { 883, 2641, 982, 136, 6991, 1002, 1515 } },
    { key = "demons", label = "Demons", class = "WARLOCK", spells = { 688, 697, 712, 691, 1122, 18540, 126, 18708 } },
    { key = "portals", label = "Teleports & Portals", class = "MAGE",
        spells = { 3561, 3562, 3565, 3567, 3563, 3566, 10059, 11416, 11419, 11417, 11418, 11420 } },
    { key = "conjure", label = "Conjure", class = "MAGE", spells = { 5504, 587, 759, 3552, 10053, 10054 } },
    { key = "imbues", label = "Weapon Imbues", class = "SHAMAN", spells = { 8017, 8024, 8033, 8232 } },
}
local FAMILY = {}
for _, family in ipairs(FAMILIES) do FAMILY[family.key] = family end
module.FAMILIES, module.FAMILY = FAMILIES, FAMILY

-- Rogue poisons (Instant, Deadly, Crippling, Mind-numbing, Wound) and healthstones, by item ID.
local POISONS, HEALTHSTONES = {}, {}
for _, id in ipairs({ 6947, 6949, 6950, 8926, 8927, 8928, 2892, 2893, 8984, 8985, 20844, 3775, 3776,
    5237, 6951, 9186, 10918, 10920, 10921, 10922 }) do POISONS[id] = true end
for _, id in ipairs({ 5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009, 5510, 19010, 19011,
    9421, 19012, 19013 }) do HEALTHSTONES[id] = true end
-- Consumable (class 0) subclasses that name the family on their own. Some Classic items
-- report the generic subclass, so the item's use spell is checked first.
local SUBCLASS = { [1] = "potions", [2] = "elixirs", [3] = "elixirs", [4] = "scrolls", [5] = "food", [7] = "bandages" }
-- The game's own names for the use spells (Food, Drink, First Aid, Healing Potion,
-- Restore Mana), read in the client's language so every locale matches.
local REFERENCE = { food = 433, drink = 430, bandages = 746, heal = 439, mana = 437 }
local names

local function Call(fn, ...)
    if type(fn) ~= "function" then return end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if not ok then return end
    return a, b, c, d, e, f, g
end
local function Plain(value) return not R.Secret(value) and value ~= nil end
local function SpellName(id)
    local name = C_Spell and Call(C_Spell.GetSpellName, id)
    if Plain(name) and type(name) == "string" then return name end
end
local function SpellNames()
    if names then return names end
    local list, complete = {}, true
    for key, id in pairs(REFERENCE) do
        list[key] = SpellName(id)
        if not list[key] then complete = false end
    end
    if complete then names = list end
    return list
end
function module.Classify(itemID)
    if POISONS[itemID] then return "poisons" end
    if HEALTHSTONES[itemID] then return "potions" end
    local _, _, _, _, _, classID, subclassID = Call(C_Item and C_Item.GetItemInfoInstant, itemID)
    if not Plain(classID) or classID ~= 0 then return nil end
    local spell = Call(C_Item and C_Item.GetItemSpell, itemID)
    if Plain(spell) and type(spell) == "string" then
        local ref = SpellNames()
        if spell == ref.drink then return "drink" end
        if spell == ref.food then return "food" end
        if spell == ref.bandages then return "bandages" end
        if spell == ref.heal or spell == ref.mana then return "potions" end
    end
    return Plain(subclassID) and SUBCLASS[subclassID] or nil
end

local function PlayerClass()
    local _, class = Call(UnitClass, "player")
    return Plain(class) and class or nil
end
local function Known(id)
    local book = C_SpellBook
    local value = book and Call(book.IsSpellKnown, id)
    if Plain(value) then return value == true end
    value = Call(IsPlayerSpell, id)
    if Plain(value) then return value == true end
    return false
end
local function FamilyAllowed(family, class)
    return family ~= nil and (not family.class or family.class == class)
end

-- Bag scan: every distinct item once, with its family, count, icon and level.
local function BagItems()
    local list, seen = {}, {}
    local container = C_Container
    if type(container) ~= "table" then return list end
    local last = tonumber(NUM_TOTAL_EQUIPPED_BAG_SLOTS) or tonumber(NUM_BAG_SLOTS) or 4
    for bag = 0, last do
        local slots = Call(container.GetContainerNumSlots, bag)
        if Plain(slots) and type(slots) == "number" then
            for slot = 1, slots do
                local id = Call(container.GetContainerItemID, bag, slot)
                if Plain(id) and type(id) == "number" and not seen[id] then
                    seen[id] = true
                    list[#list + 1] = id
                end
            end
        end
    end
    return list
end
local function ItemCount(id)
    local count = Call(C_Item and C_Item.GetItemCount, id)
    return Plain(count) and type(count) == "number" and count or 0
end
local function ItemIcon(id)
    local _, _, _, _, icon = Call(C_Item and C_Item.GetItemInfoInstant, id)
    return Plain(icon) and icon or nil
end
-- Required level; nil while the item's data is not cached yet.
local function ItemLevel(id)
    local name, _, _, itemLevel, minLevel = Call(C_Item and C_Item.GetItemInfo, id)
    if not Plain(name) then return nil end
    return Plain(minLevel) and tonumber(minLevel) or 0, Plain(itemLevel) and tonumber(itemLevel) or 0
end
local function PlayerLevel()
    local level = Call(UnitLevel, "player")
    return Plain(level) and tonumber(level) or 60
end

-- Entries per family: { kind, id, icon, count, name }. Best first (highest level).
function module:Scan()
    local class, level = PlayerClass(), PlayerLevel()
    local entries, waiting = {}, false
    for _, family in ipairs(FAMILIES) do entries[family.key] = {} end
    for _, id in ipairs(BagItems()) do
        local key = module.Classify(id)
        if key and FamilyAllowed(FAMILY[key], class) then
            local minLevel, itemLevel = ItemLevel(id)
            if not minLevel then waiting = true end
            if (minLevel or 0) <= level then
                local list = entries[key]
                list[#list + 1] = { kind = "item", id = id, icon = ItemIcon(id), count = ItemCount(id),
                    level = minLevel or 0, ilvl = itemLevel or 0, poison = key == "poisons" }
            end
        end
    end
    for _, list in pairs(entries) do
        table.sort(list, function(a, b)
            if a.level ~= b.level then return a.level > b.level end
            if a.ilvl ~= b.ilvl then return a.ilvl > b.ilvl end
            return a.id > b.id
        end)
    end
    for _, family in ipairs(FAMILIES) do
        if family.spells and FamilyAllowed(family, class) then
            local list = entries[family.key]
            for _, id in ipairs(family.spells) do
                local name = SpellName(id)
                if name and Known(id) then
                    local icon = C_Spell and Call(C_Spell.GetSpellTexture, id)
                    list[#list + 1] = { kind = "spell", id = id, name = name, icon = Plain(icon) and icon or nil }
                end
            end
        end
    end
    self.entries, self.waitingItems = entries, waiting
    return entries
end
-- What a family offers this character: nil when it is not for this class, or a spell family
-- with nothing learned yet (the Blizzard button stays visible then).
local function FamilyEntries(key)
    local family = FAMILY[key]
    if not FamilyAllowed(family, PlayerClass()) then return nil end
    local list = module.entries[key] or {}
    if family.spells and #list == 0 then return nil end
    return list
end
module.FamilyEntries = FamilyEntries

-- Settings ------------------------------------------------------------------------------
local function Settings()
    local db = R.GetDB().flyouts
    if type(db.slots) ~= "table" then db.slots = {} end
    for key, family in pairs(db.slots) do
        local bar, index = type(key) == "string" and key:match("^(%w+):(%d+)$")
        if not bar or not BAR_SET[bar] or not FAMILY[family] then db.slots[key] = nil end
    end
    if not DIRECTIONS[db.direction] then db.direction = "up" end
    db.positions = nil -- free positions from the first Shift-drag build: buttons always sit on a slot
    db.enabled, db.keepOpen, db.useSlotKey = db.enabled == true, db.keepOpen == true, db.useSlotKey ~= false
    db.hoverOpen, db.mouseoverShow = db.hoverOpen == true, db.mouseoverShow == true
    -- Size of the column's buttons against the slot's button (0.5 to 1).
    local scale = tonumber(db.slotScale)
    db.slotScale = scale and scale == scale and math.max(0.5, math.min(1, scale)) or 1
    return db
end
module.Settings = Settings
local function Field(object, key)
    if not R.Safe(object) then return end
    local ok, value = pcall(function() return object[key] end)
    if ok and R.Safe(value) then return value end
    if ok and Plain(value) then return value end
end
local function BarButton(barName, index)
    local bar = _G[barName]
    local buttons = R.Safe(bar) and rawget(bar, "actionButtons")
    local button = type(buttons) == "table" and buttons[index]
    if R.Safe(button) then return button, bar end
end
-- 1.4.1: a slot past the bar's "Number of icons" (Edit Mode) is hidden by Blizzard and may
-- keep an old position; its flyout is not shown (the Blizzard button stays as it is).
local function Showable(bar)
    for _, field in ipairs({ "numButtonsShowable", "numShowingButtons" }) do
        local value = Field(bar, field)
        if type(value) == "number" and value >= 0 then return value end
    end
end
local function Resolve(key)
    local barName, index = key:match("^(%w+):(%d+)$")
    index = tonumber(index)
    if not barName or not index then return end
    local button, bar = BarButton(barName, index)
    if not button then return nil, "no such button" end
    local showable = Showable(bar)
    if showable and index > showable then return nil, "past the bar's number of icons (Edit Mode)" end
    return button, bar, barName, index
end

-- Secure snippets -------------------------------------------------------------------------
-- Click the family button: close it if open, otherwise close the other flyouts and open it.
-- Opening and closing. The game's own auto-hide closes a column opened with the mouse once the
-- pointer has been off the button and the column for a moment (RegisterAutoHide, a restricted
-- frame method). A column opened with the slot's key ("HOTKEY" click) stays until the key is
-- pressed again, an entry is used, or the pointer passes over it and leaves.
-- With "open on mouseover", a mouse click on an open column keeps it open.
local CLICK = [=[
    local fly = self:GetFrameRef("flyout")
    if not fly then return end
    local key = button == "HOTKEY"
    if fly:IsShown() then
        if key or not self:GetAttribute("hoveropen") then fly:Hide() end
        return
    end
    local peers = self:GetAttribute("peers") or 0
    for i = 1, peers do
        local other = self:GetFrameRef("peer" .. i)
        if other then other:Hide() end
    end
    fly:Show()
    if not key then
        fly:RegisterAutoHide(0.4)
        fly:AddToAutoHide(self)
    end
]=]
-- "Open on mouseover": entering the family button opens its column (and closes the others).
local MASTER_ENTER = [=[
    if not self:GetAttribute("hoveropen") then return end
    local fly = self:GetFrameRef("flyout")
    if not fly or fly:IsShown() then return end
    local peers = self:GetAttribute("peers") or 0
    for i = 1, peers do
        local other = self:GetFrameRef("peer" .. i)
        if other then other:Hide() end
    end
    fly:Show()
    fly:RegisterAutoHide(0.4)
    fly:AddToAutoHide(self)
]=]
-- The pointer reaching a column (also one opened with the key) arms the auto-hide.
local PANEL_ENTER = [=[
    self:RegisterAutoHide(0.4)
    self:AddToAutoHide(self:GetParent())
]=]
-- After an entry is used (on the release, once the action has run) the column closes.
local SLOT_PRE = [=[ return nil, true ]=]
local SLOT_POST = [=[
    if not down and not control:GetAttribute("keepopen") then control:Hide() end
]=]

-- Look -----------------------------------------------------------------------------------
local function Style()
    local style = R.ActionBarStyle and R.ActionBarStyle() or "native"
    if style ~= "native" and style ~= "thin" and not FRAMES[style] then style = "silver" end
    return style
end
local function Skin(button, isMaster)
    local skin = {}
    skin.backdrop = button:CreateTexture(nil, "BACKGROUND", nil, -8)
    skin.backdrop:SetAllPoints(button)
    skin.backdrop:SetColorTexture(BACKDROP[1], BACKDROP[2], BACKDROP[3], BACKDROP[4])
    skin.icon = button:CreateTexture(nil, "BACKGROUND", nil, 1)
    skin.icon:SetAllPoints(button)
    skin.frame = button:CreateTexture(nil, "ARTWORK", nil, 7)
    skin.frame:SetAllPoints(button)
    skin.lines = {}
    for i, spec in ipairs({ { "TOPLEFT", "TOPRIGHT", true }, { "BOTTOMLEFT", "BOTTOMRIGHT", true },
        { "TOPLEFT", "BOTTOMLEFT", false }, { "TOPRIGHT", "BOTTOMRIGHT", false } }) do
        local line = button:CreateTexture(nil, "OVERLAY", nil, 7)
        line:SetPoint(spec[1], button, spec[1], 0, 0)
        line:SetPoint(spec[2], button, spec[2], 0, 0)
        if spec[3] then line:SetHeight(1) else line:SetWidth(1) end
        line:SetColorTexture(BORDER[1], BORDER[2], BORDER[3], BORDER[4])
        skin.lines[i] = line
    end
    local ok, mask = pcall(button.CreateMaskTexture, button)
    if ok and mask then
        pcall(mask.SetTexture, mask, MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(button)
        skin.mask = mask
    end
    local okCd, cooldown = pcall(CreateFrame, "Cooldown", nil, button, "CooldownFrameTemplate")
    if okCd and cooldown then cooldown:SetAllPoints(button); skin.cooldown = cooldown end
    skin.count = button:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    skin.count:SetPoint("BOTTOMRIGHT", button, "BOTTOMRIGHT", -2, 2)
    skin.count:SetJustifyH("RIGHT")
    if isMaster then
        skin.hotkey = button:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmallGray")
        skin.hotkey:SetPoint("TOPRIGHT", button, "TOPRIGHT", -2, -3)
        skin.hotkey:SetJustifyH("RIGHT")
        skin.arrow = button:CreateTexture(nil, "OVERLAY", nil, 6)
        skin.arrow:SetSize(14, 7)
        pcall(skin.arrow.SetAtlas, skin.arrow, "UI-HUD-ActionBar-Flyout")
    end
    local okH, highlight = pcall(button.CreateTexture, button, nil, "HIGHLIGHT")
    if okH and highlight then
        highlight:SetAllPoints(button)
        highlight:SetColorTexture(1, 1, 1, 0.12)
        skin.highlight = highlight
    end
    return skin
end
local function ApplyLook(skin, style, zoom, r, g, b)
    local framed = FRAMES[style] ~= nil
    local file = FRAMES[style]
    if file then
        skin.frame:SetTexture(file)
        skin.frame:SetVertexColor(r, g, b)
    elseif style == "native" then
        pcall(skin.frame.SetAtlas, skin.frame, "UI-HUD-ActionBar-IconFrame")
        skin.frame:SetVertexColor(r, g, b)
    end
    skin.frame:SetShown(file ~= nil or style == "native")
    for _, line in ipairs(skin.lines) do line:SetShown(style == "thin") end
    if skin.mask and (skin.masked or false) ~= framed then
        local method = framed and "AddMaskTexture" or "RemoveMaskTexture"
        pcall(skin.icon[method], skin.icon, skin.mask)
        pcall(skin.backdrop[method], skin.backdrop, skin.mask)
        skin.masked = framed
    end
    local crop = R.IconCrop(SQUARE_TRIM, zoom)
    skin.icon:SetTexCoord(crop, 1 - crop, crop, 1 - crop)
end
local function SetIcon(skin, entry, family)
    local icon = entry and entry.icon or family.icon
    if not pcall(skin.icon.SetTexture, skin.icon, icon) then skin.icon:SetTexture(family.icon) end
    local empty = not entry or (entry.kind == "item" and entry.count <= 0)
    skin.icon:SetDesaturated(empty)
    skin.icon:SetVertexColor(empty and 0.6 or 1, empty and 0.6 or 1, empty and 0.6 or 1)
    local count = entry and entry.kind == "item" and entry.count or nil
    skin.count:SetText(count and count > 1 and tostring(count) or "")
end
local function SetCooldown(skin, entry)
    local cooldown = skin.cooldown
    if not cooldown then return end
    if not entry then pcall(cooldown.Clear, cooldown); return end
    if entry.kind == "item" then
        local getter = (C_Container and C_Container.GetItemCooldown) or (C_Item and C_Item.GetItemCooldown)
        local start, duration = Call(getter, entry.id)
        if Plain(start) and Plain(duration) and type(start) == "number" and type(duration) == "number" then
            if duration > 0 then pcall(cooldown.SetCooldown, cooldown, start, duration) else pcall(cooldown.Clear, cooldown) end
        end
        return
    end
    -- Spells: the duration object goes straight to the widget (secret-safe, never read).
    local object = C_Spell and Call(C_Spell.GetSpellCooldownDuration, entry.id)
    if object ~= nil and type(cooldown.SetCooldownFromDurationObject) == "function"
        and pcall(cooldown.SetCooldownFromDurationObject, cooldown, object) then return end
    local info = C_Spell and Call(C_Spell.GetSpellCooldown, entry.id)
    if type(info) == "table" and Plain(info.startTime) and Plain(info.duration) then
        if info.duration > 0 then pcall(cooldown.SetCooldown, cooldown, info.startTime, info.duration)
        else pcall(cooldown.Clear, cooldown) end
    end
end

-- Tooltips (insecure hooks on our own buttons; they only show information).
local function ShowTooltip(button)
    local entry = button.raimkEntry
    local tip = GameTooltip
    if not R.Safe(tip) then return end
    pcall(function()
        tip:SetOwner(button, "ANCHOR_RIGHT")
        if entry and entry.kind == "item" then tip:SetItemByID(entry.id)
        elseif entry and entry.kind == "spell" then tip:SetSpellByID(entry.id)
        else
            local family = button.raimkFamily
            tip:SetText(family and family.label or "Flyout")
        end
        if entry and entry.poison then tip:AddLine("Left-click: main hand. Right-click: off-hand.", 0.6, 0.8, 1) end
        tip:Show()
    end)
end
local function HideTooltip()
    if R.Safe(GameTooltip) then pcall(GameTooltip.Hide, GameTooltip) end
end
local function MasterTooltip(master)
    local record = master.raimkRecord
    local tip = GameTooltip
    if not record or not R.Safe(tip) then return end
    pcall(function()
        tip:SetOwner(master, "ANCHOR_RIGHT")
        tip:SetText(record.family.label)
        local list = record.entries or {}
        tip:AddLine(#list > 0 and "Click to open." or "Nothing of this kind in your bags.", 0.8, 0.8, 0.8)
        tip:AddLine("Shift-drag onto another action button to move it there.", 0.6, 0.6, 0.6)
        tip:Show()
    end)
end

-- Show on mouseover --------------------------------------------------------------------
-- The family buttons stay invisible (alpha 0: not a protected change, so it also works in
-- combat, and an invisible button still takes the pointer). The pointer on any of them shows
-- every flyout button on that bar; an open column keeps them shown; leaving hides them again
-- shortly after. The Blizzard button under each flyout is faded too, so nothing shows through.
-- Driven by enter/leave/show/hide on our own frames only.
local fadeQueued = {}
local function Hovered(record)
    if record.moving or R.Read(record.fly, "IsShown") then return true end
    return Call(record.master.IsMouseOver, record.master) == true
end
-- 1.4.1: Blizzard can set that button's alpha again (page change, Edit Mode); a hook puts it
-- straight back to 0 while a flyout covers it (never on a protected button in combat).
local fadedButtons = setmetatable({}, { __mode = "k" })
local alphaHooked = setmetatable({}, { __mode = "k" })
local restoringAlpha = false
local function KeepFaded(blizz)
    if alphaHooked[blizz] then return end
    alphaHooked[blizz] = pcall(hooksecurefunc, blizz, "SetAlpha", function(self, alpha)
        if restoringAlpha or not fadedButtons[self] or R.Secret(alpha) or alpha == 0 then return end
        if InCombatLockdown() then
            local ok, protected = pcall(self.IsProtected, self)
            if not ok or R.Secret(protected) or protected then return end
        end
        restoringAlpha = true
        pcall(self.SetAlpha, self, 0)
        restoringAlpha = false
    end) or nil
end
local function FadeBlizzard(record, faded)
    local blizz = record.blizz
    if not blizz then return end
    if faded then
        KeepFaded(blizz)
        fadedButtons[blizz] = true
        if R.Read(blizz, "GetAlpha") ~= 0 then
            restoringAlpha = true
            pcall(blizz.SetAlpha, blizz, 0)
            restoringAlpha = false
        end
        record.blizzFaded = true
    elseif record.blizzFaded then
        fadedButtons[blizz] = nil
        restoringAlpha = true
        pcall(blizz.SetAlpha, blizz, 1)
        restoringAlpha = false
        record.blizzFaded = nil
    end
end
function module:UpdateFade(barName)
    local db = R.GetDB().flyouts
    -- Shown in full while placing and while Edit Mode is open (you see where they are).
    local fade = db.mouseoverShow == true and not (self.Placing and self:Placing()) and not self.editMode
    local show = not fade
    if fade then
        for _, record in pairs(self.records) do
            if record.barName == barName and Hovered(record) then show = true; break end
        end
    end
    for _, record in pairs(self.records) do
        if record.barName == barName then
            pcall(record.master.SetAlpha, record.master, show and 1 or 0)
            FadeBlizzard(record, fade)
        end
    end
end
function module:UpdateFades()
    local bars = {}
    for _, record in pairs(self.records) do
        if record.barName then bars[record.barName] = true end
    end
    for barName in pairs(bars) do self:UpdateFade(barName) end
end
local function ShowGroup(record)
    if record.barName then module:UpdateFade(record.barName) end
end
local function QueueFade(record)
    local barName = record.barName
    if not barName or fadeQueued[barName] or not R.GetDB().flyouts.mouseoverShow then return end
    fadeQueued[barName] = true
    C_Timer.After(0.15, function()
        fadeQueued[barName] = nil
        module:UpdateFade(barName)
    end)
end

-- Records: one family button + column per assigned slot ----------------------------------
local pool, nextIndex = {}, 0
local function Available()
    return type(SecureHandlerWrapScript) == "function"
end
local function NewRecord()
    nextIndex = nextIndex + 1
    local name = "RaimkUIForeverFlyout" .. nextIndex
    local record = { slots = {}, index = nextIndex }
    local ok = pcall(function()
        local master = CreateFrame("Button", name, UIParent, "SecureHandlerClickTemplate")
        master:RegisterForClicks("AnyUp")
        master:Hide()
        local fly = CreateFrame("Frame", name .. "Panel", master, "SecureHandlerEnterLeaveTemplate")
        fly:Hide()
        fly:EnableMouse(true)
        -- No background: only the buttons show. The frame stays mouse-enabled (invisible)
        -- so moving between buttons keeps the column open.
        fly:SetAttribute("_onenter", PANEL_ENTER)
        master:SetFrameRef("flyout", fly)
        master:SetAttribute("_onclick", CLICK)
        SecureHandlerWrapScript(master, "OnEnter", master, MASTER_ENTER)
        -- Shift-drag moves the button to another slot (out of combat).
        master:RegisterForDrag("LeftButton")
        master:SetScript("OnDragStart", function() module:BeginMove(record) end)
        master:SetScript("OnDragStop", function() module:EndMove(record) end)
        master:HookScript("OnEnter", MasterTooltip)
        master:HookScript("OnLeave", HideTooltip)
        master:HookScript("OnEnter", function() ShowGroup(record) end)
        master:HookScript("OnLeave", function() QueueFade(record) end)
        fly:HookScript("OnShow", function() module:RefreshOpen(record); ShowGroup(record) end)
        fly:HookScript("OnHide", function() QueueFade(record) end)
        fly:HookScript("OnLeave", function() QueueFade(record) end)
        master.raimkRecord = record
        record.master, record.fly, record.skin = master, fly, Skin(master, true)
    end)
    if not ok then return nil end
    return record
end
local function Slot(record, j)
    local slot = record.slots[j]
    if slot then return slot end
    local ok = pcall(function()
        local button = CreateFrame("Button", record.master:GetName() .. "Slot" .. j, record.fly, "SecureActionButtonTemplate")
        button:RegisterForClicks("AnyUp", "AnyDown")
        button:SetAttribute("useOnKeyDown", false)
        SecureHandlerWrapScript(button, "OnClick", record.fly, SLOT_PRE, SLOT_POST)
        button:HookScript("OnEnter", ShowTooltip)
        button:HookScript("OnLeave", HideTooltip)
        button:HookScript("OnLeave", function() QueueFade(record) end)
        slot = { button = button, skin = Skin(button, false) }
        record.slots[j] = slot
    end)
    if ok then return slot end
end
local ACTION_KEYS = { "type", "item", "spell", "macrotext", "type2", "macrotext2" }
local function SetAction(button, entry)
    for _, key in ipairs(ACTION_KEYS) do button:SetAttribute(key, nil) end
    if not entry then return end
    if entry.kind == "spell" then
        button:SetAttribute("type", "spell")
        button:SetAttribute("spell", entry.name)
    elseif entry.poison then
        -- Apply to the main hand (left click, slot 16) or the off-hand (right click, slot 17).
        local use = "/use item:" .. entry.id
        button:SetAttribute("type", "macro")
        button:SetAttribute("macrotext", use .. "\n/use 16")
        button:SetAttribute("type2", "macro")
        button:SetAttribute("macrotext2", use .. "\n/use 17")
    else
        button:SetAttribute("type", "item")
        button:SetAttribute("item", "item:" .. entry.id)
    end
end
local function EntryKey(entry)
    return entry.kind .. ":" .. tostring(entry.id)
end
-- Column layout: the column touches the family button, entries stacked away from it.
local function Layout(record, count, size, direction)
    local fly, master = record.fly, record.master
    fly:ClearAllPoints()
    local length = math.max(count, 0) * (size + GAP) + PAD
    local across = size + 2 * PAD
    local anchors = { up = { "BOTTOM", "TOP" }, down = { "TOP", "BOTTOM" }, left = { "RIGHT", "LEFT" }, right = { "LEFT", "RIGHT" } }
    local a = anchors[direction]
    fly:SetPoint(a[1], master, a[2], 0, 0)
    if direction == "up" or direction == "down" then fly:SetSize(across, length) else fly:SetSize(length, across) end
    for j, slot in ipairs(record.slots) do
        local button = slot.button
        button:ClearAllPoints()
        button:SetSize(size, size)
        local offset = GAP + (j - 1) * (size + GAP)
        if direction == "up" then button:SetPoint("BOTTOM", fly, "BOTTOM", 0, offset)
        elseif direction == "down" then button:SetPoint("TOP", fly, "TOP", 0, -offset)
        elseif direction == "left" then button:SetPoint("RIGHT", fly, "RIGHT", -offset, 0)
        else button:SetPoint("LEFT", fly, "LEFT", offset, 0) end
    end
    local arrow = record.skin.arrow
    if arrow then
        arrow:ClearAllPoints()
        local spot = { up = { "TOP", 0, 3 }, down = { "BOTTOM", 0, -3 }, left = { "LEFT", -3, 0 }, right = { "RIGHT", 3, 0 } }
        local rotation = { up = 0, down = math.pi, left = math.pi / 2, right = -math.pi / 2 }
        local s = spot[direction]
        arrow:SetPoint(s[1], master, s[1], s[2], s[3])
        pcall(arrow.SetRotation, arrow, rotation[direction])
    end
end
local function HotkeyText(blizz)
    local hotkey = Field(blizz, "HotKey")
    local text = hotkey and R.Read(hotkey, "GetText")
    if type(text) ~= "string" or text == RANGE_INDICATOR then return "" end
    return text
end
local function SlotKeys(blizz, barName, index)
    local command = Field(blizz, "commandName")
    if type(command) ~= "string" then command = BINDINGS[barName] and (BINDINGS[barName] .. index) end
    local keys = {}
    if not command then return keys end
    local a, b = Call(GetBindingKey, command)
    if Plain(a) and type(a) == "string" then keys[#keys + 1] = a end
    if Plain(b) and type(b) == "string" then keys[#keys + 1] = b end
    return keys
end
-- Shift-drag: the button follows the pointer; on release it lands on the action button under
-- the pointer (or the nearest one under the dragged button), taking that slot and its size.
-- A slot that already has a flyout swaps with it; anywhere else it goes back to its slot.
local function Center(frame)
    local x, y = R.Read(frame, "GetCenter")
    local scale = R.Read(frame, "GetEffectiveScale")
    if type(x) ~= "number" or type(y) ~= "number" then return end
    scale = type(scale) == "number" and scale > 0 and scale or 1
    return x * scale, y * scale, scale
end
function module:DropTarget(record)
    local mx, my = Center(record.master)
    local best, bestDistance
    for _, barName in ipairs(BARS) do
        local bar = _G[barName]
        local buttons = R.Safe(bar) and R.Read(bar, "IsVisible") and rawget(bar, "actionButtons")
        if type(buttons) == "table" then
            for index, blizz in ipairs(buttons) do
                if R.Safe(blizz) and index <= (Showable(bar) or index) then
                    local key = barName .. ":" .. index
                    local okOver, over = pcall(blizz.IsMouseOver, blizz)
                    if okOver and over == true then return key end
                    local bx, by, scale = Center(blizz)
                    local width = R.Read(blizz, "GetWidth")
                    if mx and bx and type(width) == "number" then
                        local distance = math.sqrt((mx - bx) ^ 2 + (my - by) ^ 2)
                        if distance < width * scale * 0.6 and (not bestDistance or distance < bestDistance) then
                            best, bestDistance = key, distance
                        end
                    end
                end
            end
        end
    end
    return best
end
-- While dragging, every slot of the visible bars shows like Blizzard's own grid when you drag
-- a spell: empty slots appear as dark framed squares and the slot it would land on lights up.
-- These are our own plain frames (never Blizzard's grid, which is secure), shown only during
-- the drag; the highlight follows the pointer on a short timer that exists only while dragging.
local ghosts, dragTicker = {}, nil
local function Ghost(key, blizz, look)
    local ghost = ghosts[key]
    if not ghost then
        ghost = CreateFrame("Frame", nil, UIParent)
        ghost:EnableMouse(false)
        ghost.bg = ghost:CreateTexture(nil, "BACKGROUND", nil, -8)
        ghost.bg:SetAllPoints(ghost)
        ghost.bg:SetColorTexture(0.07, 0.07, 0.07, 0.82)
        ghost.frame = ghost:CreateTexture(nil, "ARTWORK", nil, 7)
        ghost.frame:SetAllPoints(ghost)
        ghost.glow = ghost:CreateTexture(nil, "OVERLAY", nil, 7)
        ghost.glow:SetAllPoints(ghost)
        ghost.glow:SetColorTexture(1, 0.82, 0.2, 0.35)
        ghost.glow:Hide()
        local ok, mask = pcall(ghost.CreateMaskTexture, ghost)
        if ok and mask then
            pcall(mask.SetTexture, mask, MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(ghost)
            ghost.mask = mask
        end
        ghosts[key] = ghost
    end
    ghost:ClearAllPoints()
    ghost:SetAllPoints(blizz)
    local strata = R.Read(blizz, "GetFrameStrata")
    if type(strata) == "string" then ghost:SetFrameStrata(strata) end
    local level = R.Read(blizz, "GetFrameLevel")
    ghost:SetFrameLevel((type(level) == "number" and level or 1) + 14)
    -- Empty slots (hidden by Blizzard) get the dark square; filled ones only the highlight.
    local empty = R.Read(blizz, "IsShown") ~= true
    local file = FRAMES[look.style]
    ghost.bg:SetShown(empty)
    if file then ghost.frame:SetTexture(file)
    else pcall(ghost.frame.SetAtlas, ghost.frame, "UI-HUD-ActionBar-IconFrame") end
    ghost.frame:SetVertexColor(look.r, look.g, look.b)
    ghost.frame:SetShown(empty and look.style ~= "thin")
    if ghost.mask and (ghost.masked or false) ~= (file ~= nil) then
        pcall(file and ghost.bg.AddMaskTexture or ghost.bg.RemoveMaskTexture, ghost.bg, ghost.mask)
        pcall(file and ghost.glow.AddMaskTexture or ghost.glow.RemoveMaskTexture, ghost.glow, ghost.mask)
        ghost.masked = file ~= nil
    end
    ghost.glow:Hide()
    ghost:Show()
end
function module:ShowGhosts()
    local r, g, b = R.CustomFrameTint()
    local look = { style = Style(), r = r, g = g, b = b }
    for _, barName in ipairs(BARS) do
        local bar = _G[barName]
        local buttons = R.Safe(bar) and R.Read(bar, "IsVisible") and rawget(bar, "actionButtons")
        if type(buttons) == "table" then
            for index, blizz in ipairs(buttons) do
                if R.Safe(blizz) and index <= (Showable(bar) or index) then pcall(Ghost, barName .. ":" .. index, blizz, look) end
            end
        end
    end
end
function module:HideGhosts()
    if dragTicker then pcall(dragTicker.Cancel, dragTicker); dragTicker = nil end
    for _, ghost in pairs(ghosts) do ghost.glow:Hide(); ghost:Hide() end
    self.dropKey = nil
end
function module:UpdateDropHighlight(record)
    local target = self:DropTarget(record)
    if target == self.dropKey then return end
    local old = self.dropKey and ghosts[self.dropKey]
    if old then old.glow:Hide() end
    local new = target and ghosts[target]
    if new then new.glow:Show() end
    self.dropKey = target
end
module.ghosts = ghosts
function module:BeginMove(record)
    if not record.key or R.MutationsLocked() or not Call(IsShiftKeyDown) then return end
    local master = record.master
    pcall(record.fly.Hide, record.fly)
    HideTooltip()
    pcall(master.SetMovable, master, true)
    record.moving = pcall(master.StartMoving, master)
    if not record.moving then return end
    -- Above the grid and the other flyout buttons while it is carried.
    local level = R.Read(master, "GetFrameLevel")
    if type(level) == "number" then pcall(master.SetFrameLevel, master, level + 20) end
    self:ShowGhosts()
    ShowGroup(record)
    self:UpdateDropHighlight(record)
    if C_Timer and type(C_Timer.NewTicker) == "function" then
        dragTicker = C_Timer.NewTicker(0.05, function()
            if record.moving then module:UpdateDropHighlight(record) else module:HideGhosts() end
        end)
    end
end
function module:EndMove(record)
    if not record.moving then return end
    record.moving = false
    local master = record.master
    pcall(master.StopMovingOrSizing, master)
    pcall(master.SetUserPlaced, master, false) -- our own saved position, not the layout cache
    local target = record.key and self:DropTarget(record)
    self:HideGhosts()
    if target and target ~= record.key then
        local db = Settings()
        local other = db.slots[target]
        db.slots[target], db.slots[record.key] = db.slots[record.key], other
        -- The frames move with their flyouts (no new secure frames per move).
        local records = self.records
        records[target], records[record.key] = records[record.key], records[target]
    end
    -- Apply anchors every button to its (new) slot again, with that slot's size.
    if R.MutationsLocked() then R.Defer("flyouts") else self:Apply() end
end
-- Where a flyout hangs (1.4.2). Like the game's own spell flyouts, it hangs from the action
-- button it covers, not straight from the bar: a bar sizes itself from the frames directly in
-- it, so a flyout parented to the bar could push the bar off the spot set in Edit Mode.
-- A button the game keeps hidden (an empty slot with "Always show buttons" off) would hide the
-- flyout with it, so that one hangs from a 1x1 holder pinned to the bar's centre instead.
local holders = {}
local function Holder(bar, barName)
    local holder = holders[barName]
    if not holder then
        holder = CreateFrame("Frame", nil, bar)
        holder:SetSize(1, 1)
        holder:SetPoint("CENTER", bar, "CENTER", 0, 0)
        holders[barName] = holder
    end
    if R.Read(holder, "GetParent") ~= bar then
        pcall(holder.SetParent, holder, bar)
        pcall(holder.ClearAllPoints, holder)
        pcall(holder.SetPoint, holder, "CENTER", bar, "CENTER", 0, 0)
    end
    pcall(holder.Show, holder)
    return holder
end
module.holders = holders
-- A covered button that hides or shows later (its slot emptied or filled) moves its flyout
-- out of combat.
local visibilityHooked = setmetatable({}, { __mode = "k" })
local function WatchVisibility(blizz)
    if visibilityHooked[blizz] then return end
    local function Changed(self)
        if not module.covered[self] then return end
        if R.MutationsLocked() then R.Defer("flyouts"); return end
        -- Grouped: dragging a spell shows and hides every button of the bar at once.
        if module.visibilityQueued then return end
        module.visibilityQueued = true
        C_Timer.After(0.2, function()
            module.visibilityQueued = false
            if R.MutationsLocked() then R.Defer("flyouts") else module:Apply() end
        end)
    end
    local okHide = pcall(blizz.HookScript, blizz, "OnHide", Changed)
    local okShow = pcall(blizz.HookScript, blizz, "OnShow", Changed)
    visibilityHooked[blizz] = (okHide or okShow) or nil
end
module.covered = setmetatable({}, { __mode = "k" })
local function Anchor(master, blizz, bar, barName)
    local parent = R.Read(blizz, "IsShown") == true and blizz or Holder(bar, barName)
    if R.Read(master, "GetParent") ~= parent then master:SetParent(parent) end
    -- The covered button is faded to 0 with "Show on mouseover": the flyout keeps its own alpha.
    pcall(master.SetIgnoreParentAlpha, master, true)
    return parent
end
-- A vehicle or override bar takes the main bar's place and its keys (ActionButton.lua,
-- GetActionButtonForID). The slot's key must reach that bar then, not a flyout that is out of
-- sight with the main bar. Out of combat, like every key change.
local function KeysTaken(barName)
    return barName == "MainActionBar" and R.Read(OverrideActionBar, "IsShown") == true
end
function module:Configure(record, key, family, blizz, bar, barName, index, db, look)
    local master, fly = record.master, record.fly
    local entries = FamilyEntries(family.key) or {}
    -- Moved to another slot: the button it used to cover gets its look back.
    if record.blizz and record.blizz ~= blizz then
        FadeBlizzard(record, false)
        self.covered[record.blizz] = nil
    end
    record.key, record.family, record.blizz, record.barName = key, family, blizz, barName
    master.raimkFamily = family
    record.parent = Anchor(master, blizz, bar, barName)
    self.covered[blizz] = true
    WatchVisibility(blizz)
    local strata = R.Read(blizz, "GetFrameStrata")
    if type(strata) == "string" then master:SetFrameStrata(strata) end
    local level = R.Read(blizz, "GetFrameLevel")
    master:SetFrameLevel((type(level) == "number" and level or 1) + 10)
    -- The column sits above every bar (a bar stacked above this one must not cover it).
    fly:SetFrameStrata("HIGH")
    master:ClearAllPoints()
    master:SetAllPoints(blizz)
    -- The slot's width in the flyout's own units (the holder may not share the button's scale).
    local size = R.Read(blizz, "GetWidth")
    local from, to = R.Read(blizz, "GetEffectiveScale"), R.Read(master, "GetEffectiveScale")
    if type(size) == "number" and type(from) == "number" and type(to) == "number" and to > 0 then
        size = size * from / to
    end
    size = type(size) == "number" and size > 8 and size or DEFAULT_SIZE
    local count = math.min(#entries, MAX_SLOTS)
    local slotSize = math.max(12, math.floor(size * db.slotScale + 0.5))
    local signature = {}
    for j = 1, count do signature[j] = EntryKey(entries[j]) end
    signature = table.concat(signature, ",") .. "|" .. db.direction .. "|" .. slotSize .. "|" .. look.style
    for j = 1, count do
        local slot = Slot(record, j)
        if not slot then count = j - 1; break end
    end
    if record.signature ~= signature then
        for j, slot in ipairs(record.slots) do
            local entry = j <= count and entries[j] or nil
            SetAction(slot.button, entry)
            slot.button.raimkEntry, slot.button.raimkFamily = entry, family
            slot.button:SetShown(entry ~= nil)
        end
        Layout(record, count, slotSize, db.direction)
        record.signature = signature
    end
    fly:SetAttribute("keepopen", db.keepOpen or nil)
    master:SetAttribute("hoveropen", db.hoverOpen or nil)
    record.entries = entries
    ApplyLook(record.skin, look.style, look.zoom, look.r, look.g, look.b)
    for _, slot in ipairs(record.slots) do ApplyLook(slot.skin, look.style, look.zoom, look.r, look.g, look.b) end
    record.skin.hotkey:SetText(HotkeyText(blizz))
    record.skin.hotkey:SetShown(not R.GetDB().actionBars.hideHotkeys)
    self:RefreshVisuals(record)
    -- The slot's own key opens the flyout (override bindings: not saved, removed on release).
    -- Only rewritten when the keys change: setting them fires UPDATE_BINDINGS again.
    local keys = db.useSlotKey and not KeysTaken(barName) and SlotKeys(blizz, barName, index) or {}
    local wanted = table.concat(keys, ",")
    if record.bound ~= wanted then
        pcall(ClearOverrideBindings, master)
        for _, bind in ipairs(keys) do
            pcall(SetOverrideBindingClick, master, false, bind, master:GetName(), "HOTKEY")
        end
        record.bound = wanted
    end
    -- Edit Mode open: the flyout lets the pointer through, so the bar can be grabbed anywhere.
    pcall(master.EnableMouse, master, not self.editMode)
    if self.editMode then pcall(fly.Hide, fly) end
    master:Show()
end
function module:Release(key)
    local record = self.records[key]
    if not record then return end
    self.records[key] = nil
    if record.bound and record.bound ~= "" then pcall(ClearOverrideBindings, record.master) end
    record.bound = nil
    pcall(record.fly.Hide, record.fly)
    pcall(record.master.Hide, record.master)
    FadeBlizzard(record, false)
    pcall(record.master.SetAlpha, record.master, 1)
    if record.blizz then self.covered[record.blizz] = nil end
    record.blizz, record.barName, record.parent = nil, nil, nil
    pcall(record.master.SetParent, record.master, UIParent)
    record.key, record.signature, record.entries = nil, nil, nil
    record.master.raimkFamily = nil
    pool[#pool + 1] = record
end
local function Acquire()
    local record = table.remove(pool)
    if record then return record end
    return NewRecord()
end
-- Each family button can close the others' columns.
local function LinkPeers(records)
    local list = {}
    for _, record in pairs(records) do list[#list + 1] = record end
    for _, record in ipairs(list) do
        local n = 0
        for _, other in ipairs(list) do
            if other ~= record then
                n = n + 1
                record.master:SetFrameRef("peer" .. n, other.fly)
            end
        end
        record.master:SetAttribute("peers", n)
    end
end

-- Visuals that can change in combat: icons, counts, desaturation, cooldowns.
function module:RefreshVisuals(record)
    for _, entry in ipairs(record.entries or {}) do
        if entry.kind == "item" then entry.count = ItemCount(entry.id) end
    end
    local first = record.entries and record.entries[1]
    SetIcon(record.skin, first, record.family)
    SetCooldown(record.skin, first)
    if R.Read(record.fly, "IsShown") then self:RefreshOpen(record) end
end
function module:RefreshOpen(record)
    for _, slot in ipairs(record.slots) do
        local entry = slot.button.raimkEntry
        if entry then
            if entry.kind == "item" then entry.count = ItemCount(entry.id) end
            SetIcon(slot.skin, entry, record.family)
            SetCooldown(slot.skin, entry)
        end
    end
end
function module:RefreshAll()
    for _, record in pairs(self.records) do self:RefreshVisuals(record) end
end

-- Apply -----------------------------------------------------------------------------------
local events
local EVENTS = { "BAG_UPDATE_DELAYED", "SPELLS_CHANGED", "UPDATE_BINDINGS", "PLAYER_LEVEL_UP",
    "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN", "GET_ITEM_INFO_RECEIVED", "PLAYER_REGEN_DISABLED",
    "EDIT_MODE_LAYOUTS_UPDATED" }
local WatchOverrideBar -- defined with the events below
local listening = false
local function Listen(on)
    if not events or listening == on then return end
    for _, event in ipairs(EVENTS) do
        if on then pcall(events.RegisterEvent, events, event) else pcall(events.UnregisterEvent, events, event) end
    end
    listening = on
end
function module:Active()
    local db = R.GetDB().flyouts
    return db.enabled == true and type(db.slots) == "table" and next(db.slots) ~= nil
end
function module:Apply()
    if not R.ready or not R.compatible then return end
    local db = Settings()
    if R.MutationsLocked() then
        if self:Active() or next(self.records) then R.Defer("flyouts") end
        return
    end
    if not self:Active() then
        for key in pairs(self.records) do self:Release(key) end
        Listen(false)
        self.status = "Off"
        return
    end
    if not Available() then self.status = "Unavailable (secure templates missing)"; return end
    Listen(true)
    WatchOverrideBar()
    self.editMode = R.Read(EditModeManagerFrame, "IsShown") == true
    self:Scan()
    local zoom = R.IconZoom(R.GetDB().actionBars.iconZoom)
    local r, g, b = R.CustomFrameTint()
    local look = { style = Style(), zoom = zoom, r = r, g = g, b = b }
    local used, shown = {}, 0
    -- A fixed order (bar, then slot), so each slot gets the same button name every session.
    local keys = {}
    for key in pairs(db.slots) do keys[#keys + 1] = key end
    table.sort(keys)
    self.skipped = {}
    for _, key in ipairs(keys) do
        local familyKey = db.slots[key]
        local family = FAMILY[familyKey]
        local blizz, bar, barName, index = Resolve(key)
        if not blizz then self.skipped[key] = bar or "slot not found" end
        if blizz and FamilyEntries(familyKey) then
            local record = self.records[key] or Acquire()
            if record then
                self.records[key] = record
                local ok, err = pcall(self.Configure, self, record, key, family, blizz, bar, barName, index, db, look)
                if ok then used[key] = true; shown = shown + 1
                else R.WarnOnce("flyout" .. key, "Flyout could not be set up: " .. tostring(err):sub(1, 200)) end
            end
        end
    end
    for key in pairs(self.records) do
        if not used[key] then self:Release(key) end
    end
    LinkPeers(self.records)
    self:UpdateFades()
    self.status = shown .. " flyout" .. (shown == 1 and "" or "s")
end
function module:Resume() self:Apply() end

-- Events: bag/spell changes rebuild out of combat; in combat only the visuals follow.
local rebuildQueued = false
local function QueueRebuild()
    if R.MutationsLocked() then R.Defer("flyouts"); module:RefreshAll(); return end
    if rebuildQueued then return end
    rebuildQueued = true
    C_Timer.After(0.2, function()
        rebuildQueued = false
        module:Apply()
    end)
end
-- The vehicle/override bar coming and going: see KeysTaken.
local overrideHooked = false
function WatchOverrideBar()
    if overrideHooked or not R.Safe(OverrideActionBar) then return end
    local function Changed() if module:Active() then QueueRebuild() end end
    overrideHooked = pcall(OverrideActionBar.HookScript, OverrideActionBar, "OnShow", Changed)
    pcall(OverrideActionBar.HookScript, OverrideActionBar, "OnHide", Changed)
end
-- The game sends several cooldown events per cast: one refresh per frame covers them all.
local refreshQueued = false
local function QueueRefresh()
    if refreshQueued then return end
    refreshQueued = true
    C_Timer.After(0, function() refreshQueued = false; module:RefreshAll() end)
end
local function OnEvent(_, event)
    if not module:Active() then return end
    if event == "SPELL_UPDATE_COOLDOWN" or event == "BAG_UPDATE_COOLDOWN" then
        QueueRefresh()
    elseif event == "GET_ITEM_INFO_RECEIVED" then
        if module.waitingItems then QueueRebuild() end
    elseif event == "PLAYER_REGEN_DISABLED" then
        for _, record in pairs(module.records) do
            if record.moving then module:EndMove(record) end
        end
    else
        QueueRebuild()
    end
end

-- Placing: an insecure overlay on every button of the visible bars; click one to choose its
-- family. Out of combat only: a fight ends it at once, as the overlays take every click meant
-- for the bars. `watch` listens for that on its own, also with no flyout placed yet.
local placer = { overlays = {}, active = false }
local function PlacerBanner()
    if placer.banner then return placer.banner end
    local banner = CreateFrame("Frame", "RaimkUIForeverFlyoutPlacer", UIParent)
    banner:SetFrameStrata("DIALOG")
    banner:SetSize(430, 58)
    banner:SetPoint("TOP", UIParent, "TOP", 0, -120)
    local bg = banner:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(banner)
    bg:SetColorTexture(0.06, 0.05, 0.045, 0.92)
    local title = banner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOP", banner, "TOP", 0, -10)
    title:SetText("Flyouts: click an action button to choose its family")
    local hint = banner:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    hint:SetPoint("TOP", title, "BOTTOM", 0, -6)
    hint:SetText("Right-click removes a flyout. Esc or Done when finished.")
    local done = CreateFrame("Button", nil, banner, "UIPanelButtonTemplate")
    done:SetSize(70, 22)
    done:SetPoint("RIGHT", banner, "RIGHT", -8, 0)
    done:SetText("Done")
    done:SetScript("OnClick", function() module:StopPlacing() end)
    banner:SetScript("OnHide", function() if placer.active then module:StopPlacing() end end)
    if type(UISpecialFrames) == "table" then pcall(table.insert, UISpecialFrames, "RaimkUIForeverFlyoutPlacer") end
    banner:Hide()
    placer.banner = banner
    return banner
end
local function ClosePicker()
    if placer.picker then placer.picker:Hide() end
end
local function RefreshOverlays()
    local slots = Settings().slots
    for key, overlay in pairs(placer.overlays) do
        local family = FAMILY[slots[key]]
        overlay.edge:SetColorTexture(family and 1 or 0.8, family and 0.82 or 0.8, family and 0.2 or 0.8, family and 0.5 or 0.18)
        overlay.label:SetText(family and family.label or "")
    end
end
local function Assign(key, familyKey)
    local db = Settings()
    db.slots[key] = familyKey
    if familyKey then db.enabled = true end
    ClosePicker()
    RefreshOverlays()
    module:Apply()
end
local function OpenPicker(key, overlay)
    local picker = placer.picker
    if not picker then
        picker = CreateFrame("Frame", nil, UIParent)
        picker:SetFrameStrata("FULLSCREEN_DIALOG")
        picker:EnableMouse(true)
        local bg = picker:CreateTexture(nil, "BACKGROUND")
        bg:SetAllPoints(picker)
        bg:SetColorTexture(0.06, 0.05, 0.045, 0.96)
        picker.rows = {}
        placer.picker = picker
    end
    for _, row in ipairs(picker.rows) do row:Hide() end
    module:Scan()
    local options = {}
    for _, family in ipairs(FAMILIES) do
        local list = FamilyEntries(family.key)
        if list then options[#options + 1] = { family = family, count = #list } end
    end
    local current = Settings().slots[key]
    if current then options[#options + 1] = { remove = true } end
    local width, height = 210, 22
    for i, option in ipairs(options) do
        local row = picker.rows[i]
        if not row then
            row = CreateFrame("Button", nil, picker)
            row:SetSize(width - 8, height)
            row.icon = row:CreateTexture(nil, "ARTWORK")
            row.icon:SetSize(18, 18)
            row.icon:SetPoint("LEFT", row, "LEFT", 4, 0)
            row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            row.text:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
            row.text:SetJustifyH("LEFT")
            local hl = row:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(row)
            hl:SetColorTexture(1, 0.82, 0.2, 0.18)
            picker.rows[i] = row
        end
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", picker, "TOPLEFT", 4, -4 - (i - 1) * height)
        if option.remove then
            row.icon:SetTexture("Interface\\Buttons\\UI-GroupLoot-Pass-Up")
            row.text:SetText("|cffff7060Remove flyout|r")
            row:SetScript("OnClick", function() Assign(key, nil) end)
        else
            local family = option.family
            local first = (module.entries[family.key] or {})[1]
            row.icon:SetTexture(first and first.icon or family.icon)
            local mark = current == family.key and "|cffffd200> |r" or ""
            row.text:SetText(mark .. family.label .. " |cff9a9a9a(" .. option.count .. ")|r")
            row:SetScript("OnClick", function() Assign(key, family.key) end)
        end
        row:Show()
    end
    picker:SetSize(width, #options * height + 8)
    picker:ClearAllPoints()
    picker:SetPoint("BOTTOMLEFT", overlay, "TOPRIGHT", 4, 4)
    picker:SetClampedToScreen(true)
    picker:Show()
end
local function Overlay(key, blizz)
    local overlay = placer.overlays[key]
    if not overlay then
        overlay = CreateFrame("Button", nil, UIParent)
        overlay:SetFrameStrata("DIALOG")
        overlay:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        overlay.edge = overlay:CreateTexture(nil, "OVERLAY")
        overlay.edge:SetAllPoints(overlay)
        overlay.label = overlay:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        overlay.label:SetPoint("BOTTOM", overlay, "TOP", 0, 1)
        overlay:SetScript("OnClick", function(self, button)
            if button == "RightButton" then Assign(key, nil) else OpenPicker(key, self) end
        end)
        placer.overlays[key] = overlay
    end
    overlay:ClearAllPoints()
    overlay:SetAllPoints(blizz)
    overlay:Show()
    return overlay
end
function module:StartPlacing()
    if not R.compatible then return end
    if R.MutationsLocked() then R.Print("Flyouts: leave combat to place them."); return end
    if not Available() then R.Print("Flyouts are not available on this client."); return end
    local options = _G.RaimkUIForeverOptions
    placer.reopen = R.Safe(options) and R.Read(options, "IsShown") or false
    if placer.reopen then pcall(options.Hide, options) end
    placer.active = true
    for _, barName in ipairs(BARS) do
        local bar = _G[barName]
        if R.Safe(bar) and R.Read(bar, "IsVisible") then
            local buttons = rawget(bar, "actionButtons")
            if type(buttons) == "table" then
                for index, blizz in ipairs(buttons) do
                    if R.Safe(blizz) and index <= (Showable(bar) or index) then Overlay(barName .. ":" .. index, blizz) end
                end
            end
        end
    end
    RefreshOverlays()
    PlacerBanner():Show()
    module:UpdateFades() -- every flyout shows while placing
    if not placer.watch then
        placer.watch = CreateFrame("Frame")
        placer.watch:SetScript("OnEvent", function() module:StopPlacing(true) end)
    end
    placer.watch:RegisterEvent("PLAYER_REGEN_DISABLED")
end
-- fight: combat ended it, so the options window does not come back over the screen.
function module:StopPlacing(fight)
    if not placer.active then return end
    placer.active = false
    ClosePicker()
    for _, overlay in pairs(placer.overlays) do overlay:Hide() end
    if placer.banner and placer.banner:IsShown() then placer.banner:Hide() end
    self:UpdateFades()
    if placer.watch then placer.watch:UnregisterEvent("PLAYER_REGEN_DISABLED") end
    local reopen = placer.reopen and not fight
    placer.reopen = false
    if reopen and R.OpenOptions then
        local options = _G.RaimkUIForeverOptions
        if not (R.Safe(options) and R.Read(options, "IsShown")) then R.OpenOptions() end
    end
end
function module:Placing() return placer.active end
function R.StartFlyoutPlacing() module:StartPlacing() end

-- /ruif fly [scan|clear]
function R.FlyoutCommand(arg)
    arg = arg or ""
    if arg == "scan" then
        module:Scan()
        local ref = SpellNames()
        R.Print("Flyouts: use-spell names food=" .. tostring(ref.food) .. " drink=" .. tostring(ref.drink)
            .. " first aid=" .. tostring(ref.bandages))
        for _, family in ipairs(FAMILIES) do
            local list = FamilyEntries(family.key)
            if list then
                local parts = {}
                for i, entry in ipairs(list) do
                    if i > 8 then parts[#parts + 1] = "..."; break end
                    local name = entry.name or Call(C_Item and C_Item.GetItemNameByID, entry.id) or entry.id
                    parts[#parts + 1] = tostring(name) .. (entry.kind == "item" and (" x" .. entry.count) or "")
                end
                R.Print(family.label .. " (" .. #list .. "): " .. table.concat(parts, ", "))
            end
        end
        -- Consumables no family took, with their class/subclass, to tune the sorting.
        local other = {}
        for _, id in ipairs(BagItems()) do
            local _, _, _, _, _, classID, subclassID = Call(C_Item and C_Item.GetItemInfoInstant, id)
            if Plain(classID) and classID == 0 and not module.Classify(id) then
                local spell = Call(C_Item and C_Item.GetItemSpell, id)
                other[#other + 1] = tostring(Call(C_Item and C_Item.GetItemNameByID, id) or id) .. " [0/" .. tostring(subclassID)
                    .. (Plain(spell) and (" " .. tostring(spell)) or "") .. "]"
            end
        end
        if #other > 0 then R.Print("Not sorted: " .. table.concat(other, ", ")) end
        for key, why in pairs(module.skipped or {}) do R.Print("Not shown: " .. key .. " (" .. why .. ")") end
        R.Print("Status: " .. module.status)
    elseif arg == "where" then
        module:Where()
    elseif arg == "clear" then
        if R.MutationsLocked() then R.Print("Flyouts: leave combat first."); return end
        Settings().slots = {}
        module:Apply()
        R.Print("Flyouts: every flyout removed.")
    elseif module:Placing() then
        module:StopPlacing()
    else
        module:StartPlacing()
    end
end

-- /ruif fly where: positions of each flyout, its slot, its bar and the bags, to tell which
-- one moved if a flyout is ever off its spot.
local function Rect(frame)
    if not R.Safe(frame) then return "none" end
    local left, top = R.Read(frame, "GetLeft"), R.Read(frame, "GetTop")
    local width, height = R.Read(frame, "GetWidth"), R.Read(frame, "GetHeight")
    local scale = R.Read(frame, "GetEffectiveScale")
    if type(left) ~= "number" or type(top) ~= "number" or type(width) ~= "number" or type(height) ~= "number" then
        return "no position"
    end
    scale = type(scale) == "number" and scale or 1
    return string.format("x %.1f y %.1f (%.1fx%.1f, scale %.2f)", left * scale, top * scale, width * scale, height * scale, scale)
end
local function FrameLabel(frame)
    local name = R.Safe(frame) and R.Read(frame, "GetName")
    return type(name) == "string" and name or "holder"
end
function module:Where()
    local keys = {}
    for key in pairs(self.records) do keys[#keys + 1] = key end
    table.sort(keys)
    if #keys == 0 then R.Print("Flyouts: none shown. Status: " .. tostring(self.status)); return end
    local bars = {}
    for _, key in ipairs(keys) do
        local record = self.records[key]
        local bar = record.barName and _G[record.barName]
        if record.barName and not bars[record.barName] then
            bars[record.barName] = true
            R.Print(record.barName .. ": " .. Rect(bar))
        end
        R.Print(key .. " slot: " .. Rect(record.blizz) .. " | flyout: " .. Rect(record.master)
            .. " | hangs from " .. FrameLabel(record.parent))
    end
    for _, name in ipairs({ "BagsBar", "MainMenuBarBackpackButton" }) do
        if R.Safe(_G[name]) then R.Print(name .. ": " .. Rect(_G[name])) end
    end
end

function module:OnLogin()
    Settings()
    events = CreateFrame("Frame")
    events:SetScript("OnEvent", OnEvent)
    -- Edit Mode opening/closing: flyouts turn click-through and visible, then back.
    local manager = EditModeManagerFrame
    if R.Safe(manager) and manager.HookScript then
        pcall(manager.HookScript, manager, "OnShow", function() R.ApplySection("flyouts") end)
        pcall(manager.HookScript, manager, "OnHide", function() R.ApplySection("flyouts") end)
    end
end
R.RegisterModule("flyouts", module)
