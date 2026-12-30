local R = RaimkUIForever
-- Totems and temporary summons. Blizzard's TotemFrame (Blizzard_UnitFrame/Mainline/TotemFrame.lua,
-- 1.60.1.70862) shows every "totem slot": shaman totems, but also guardians and other timed
-- summons, Consecration-style ground effects and similar spells, read with GetTotemInfo(slot) in
-- SHAMAN_TOTEM_PRIORITIES / STANDARD_TOTEM_PRIORITIES order. On Forever it sits over the pet frame.
--
-- The "bar" style hides Blizzard's frame (alpha only) and draws our own row of icons instead:
-- the action buttons' fine metal frame, the time left, Blizzard's tooltip, and copies of the same
-- spell stacked into one icon with a count. The bar is our own frame on UIParent (never anchored
-- to a protected frame), so it can be shown, moved and resized in combat.
--
-- Mirror, not read: our icons copy what Blizzard's hidden buttons show. After each
-- TotemFrame:Update we take its active buttons in Blizzard's order, pass GetTotemInfo's values
-- straight to our widgets and copy each button's Duration text as Blizzard writes it. In combat
-- the client returns totem data as secret values (seen in game, 1.60.1.70888): secrets can be
-- passed on but not compared, so the bar keeps working and only stacking pauses until the data
-- is readable again.
--
-- Dismissing a totem (DestroyTotem) is a protected action: our icons only show information; the
-- Native style keeps Blizzard's right-click dismiss.
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\"
local FRAMES = { silver = MEDIA .. "button-fine.tga", bronze = MEDIA .. "button-bronzefine.tga" }
local MASK = MEDIA .. "button-mask.tga"
local PREVIEW_ICON = 134400 -- Interface\Icons\INV_Misc_QuestionMark, shown only while unlocked
local ARROW = MEDIA .. "bag-arrow.tga" -- the bag bar's fold arrow, so both folds look alike
local SIZE, TICK, ARROW_SIZE = 32, 0.2, 14
local module = { status = "Native", shown = 0, active = 0 }
local bar, ticker, hooked
local buttons, groups = {}, {}
local muted = setmetatable({}, { __mode = "k" })   -- Blizzard totem buttons we made click-through
local mirror = setmetatable({}, { __mode = "k" })  -- Blizzard button -> our icon showing its time
local watched = setmetatable({}, { __mode = "k" }) -- Blizzard buttons whose Duration we copy
-- Every new slot waits SETTLE seconds before it is drawn: Blizzard can show a provisional
-- icon first, and the wait lets a new copy go straight into its stack.
local SETTLE, holding, recheck = 0.4, {}, false
-- When each slot's totem was cast, on our own clock: in combat the game hides start times and
-- Blizzard's slot order is not cast order, so the bar is ordered by when we first saw each one.
local born = {}

local function Settings()
    local db = R.GetDB().totems
    if db.style ~= "bar" then db.style = "native" end
    if not FRAMES[db.metal] then db.metal = "silver" end
    if type(db.scale) ~= "number" or not (db.scale >= 0.7 and db.scale <= 1.6) then db.scale = 1 end
    db.stack, db.vertical, db.unlocked = db.stack ~= false, db.vertical == true, db.unlocked == true
    db.foldable, db.collapsed, db.ascending = db.foldable ~= false, db.collapsed == true, db.ascending == true
    if type(db.spacing) ~= "number" or not (db.spacing >= 0 and db.spacing <= 20) then db.spacing = 4 end
    return db
end
local function UsingBar() return R.compatible and Settings().style == "bar" end

-- Blizzard's frame ------------------------------------------------------------
-- Hidden with alpha only (it is a managed child of the player frame; Hide would re-run the
-- player frame layout). Its pooled buttons are made click-through so the invisible icons do
-- not catch clicks meant for the pet frame.
local function CanTouch(frame)
    if not R.Safe(frame) then return false end
    if InCombatLockdown() then
        local ok, protected = pcall(frame.IsProtected, frame)
        if not ok or R.Secret(protected) or protected then return false end
    end
    return true
end
local function PooledButtons()
    local list, pool = {}, R.Safe(TotemFrame) and rawget(TotemFrame, "totemPool")
    if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
        pcall(function() for button in pool:EnumerateActive() do list[#list + 1] = button end end)
    end
    return list
end
local faded = false -- we hid the frame; with Native from the start it is never touched
local function ShowBlizzard(show)
    if (faded or not show) and CanTouch(TotemFrame) and pcall(TotemFrame.SetAlpha, TotemFrame, show and 1 or 0) then
        faded = not show
    end
    if show then
        for button in pairs(muted) do
            if CanTouch(button) then pcall(button.EnableMouse, button, true); muted[button] = nil end
        end
    else
        for _, button in ipairs(PooledButtons()) do
            if not muted[button] and CanTouch(button) and pcall(button.EnableMouse, button, false) then muted[button] = true end
        end
    end
end

-- Reading the slots -------------------------------------------------------------
-- The player's class; the last one seen while the game hides it.
local playerClass
local function IsShaman()
    local ok, _, class = pcall(UnitClass, "player")
    if ok and not R.Secret(class) and type(class) == "string" then playerClass = class end
    return playerClass == "SHAMAN"
end
local function SlotOrder()
    local count = tonumber(MAX_TOTEMS) or 4
    local priorities = IsShaman() and SHAMAN_TOTEM_PRIORITIES or STANDARD_TOTEM_PRIORITIES
    local order = {}
    for i = 1, count do
        local slot = type(priorities) == "table" and priorities[i] or i
        order[i] = type(slot) == "number" and slot or i
    end
    return order
end
-- Without Blizzard's frame: the active totems in Blizzard's order (nothing while values are secret).
local function ReadSlots()
    local list = {}
    if type(GetTotemInfo) ~= "function" then return list end
    for index, slot in ipairs(SlotOrder()) do
        local ok, have, name, start, duration, icon = pcall(GetTotemInfo, slot)
        if ok then
            if R.Secret(have) or R.Secret(name) or R.Secret(start) or R.Secret(duration) or R.Secret(icon) then
                return {}
            end
            if have and type(start) == "number" and type(duration) == "number" and duration > 0 and icon ~= nil then
                list[#list + 1] = { slot = slot, order = index, name = name, start = start, duration = duration,
                    icon = icon, expires = start + duration, readable = true }
            end
        end
    end
    return list
end
-- Blizzard's active buttons, in its own order, with GetTotemInfo's values passed through as they
-- are (secret or not). readable = every value can be compared, so the entry may be stacked.
local function WatchButton(blizzard)
    local duration = R.Safe(blizzard) and rawget(blizzard, "Duration")
    if watched[blizzard] or not R.Safe(duration) then return end
    watched[blizzard] = true
    pcall(hooksecurefunc, duration, "SetText", function(_, text)
        local ours = mirror[blizzard]
        if ours then pcall(ours.time.SetText, ours.time, text) end
    end)
    -- Blizzard's timer writes with SetFormattedText: copy the resulting text.
    pcall(hooksecurefunc, duration, "SetFormattedText", function(self)
        local ours = mirror[blizzard]
        if not ours then return end
        local ok, text = pcall(self.GetText, self)
        if ok then pcall(ours.time.SetText, ours.time, text) end
    end)
    pcall(hooksecurefunc, duration, "Hide", function()
        local ours = mirror[blizzard]
        if ours then ours.time:SetText("") end
    end)
end
local function Collect()
    local list = {}
    for _, blizzard in ipairs(PooledButtons()) do
        local shown, slot = R.Read(blizzard, "IsShown"), rawget(blizzard, "slot")
        if shown == true and type(slot) == "number" and not R.Secret(slot) then
            local ok, _, name, start, duration, icon = pcall(GetTotemInfo, slot)
            if ok then
                WatchButton(blizzard)
                local readable = not (R.Secret(name) or R.Secret(start) or R.Secret(duration) or R.Secret(icon))
                    and type(start) == "number" and type(duration) == "number"
                local order = rawget(blizzard, "layoutIndex")
                list[#list + 1] = { slot = slot, order = (type(order) == "number" and not R.Secret(order)) and order or slot,
                    name = name, start = start, duration = duration, icon = icon, blizzard = blizzard,
                    readable = readable, expires = readable and (start + duration) or nil }
            end
        end
    end
    table.sort(list, function(a, b) return a.order < b.order end)
    return list
end
-- Copies of one spell share one icon with a count, timed by the copy that ends first (the
-- oldest when times are hidden). What identifies the spell: its icon, else its name, whichever
-- the game lets us compare. In combat it can hide both; then every hidden summon goes into one
-- stack, except for shamans, whose totems are different spells and stay one icon each.
local function StackKey(totem, mergeHidden)
    if not R.Secret(totem.icon) and totem.icon ~= nil then return "i" .. tostring(totem.icon) end
    if not R.Secret(totem.name) and type(totem.name) == "string" and totem.name ~= "" then return "n" .. totem.name end
    return mergeHidden and "hidden" or nil
end
local function Group(list, stack)
    local mergeHidden = not IsShaman()
    local out, byIcon = {}, {}
    for _, totem in ipairs(list) do
        local key = stack and StackKey(totem, mergeHidden)
        local group = key and byIcon[key]
        if group then
            group.count = group.count + 1
            if totem.expires and group.expires and totem.expires < group.expires then
                group.slot, group.start, group.duration, group.expires, group.blizzard =
                    totem.slot, totem.start, totem.duration, totem.expires, totem.blizzard
            end
        else
            group = { slot = totem.slot, name = totem.name, icon = totem.icon, start = totem.start,
                duration = totem.duration, expires = totem.expires, blizzard = totem.blizzard, count = 1 }
            out[#out + 1] = group
            if key then byIcon[key] = group end
        end
    end
    return out
end

-- Our bar -------------------------------------------------------------------------
local function TimeText(left)
    if left >= 3600 then return string.format("%d h", math.ceil(left / 3600)) end
    if left >= 60 then return string.format("%d m", math.ceil(left / 60)) end
    return string.format("%d s", math.max(0, math.ceil(left)))
end
-- Position. What is stored is the top-left corner of the three-icon box the user places while
-- unlocked (UIParent units), whatever the direction. The main icon sits at the start of that
-- box: its top (Descending) or its bottom (Ascending); in a row, its left or its right. The bar
-- is re-anchored from this on every draw, so nothing depends on how it was anchored before.
local function Box(db)
    local room = (db.stack and not db.vertical) and 12 or 0 -- the count sits right of each icon
    return 3 * SIZE + 2 * db.spacing, 3 * (SIZE + db.spacing + room) - db.spacing, room
end
local function SavePosition()
    local db = Settings()
    local left, right, top, bottom = bar:GetLeft(), bar:GetRight(), bar:GetTop(), bar:GetBottom()
    if type(left) ~= "number" or type(right) ~= "number" or type(top) ~= "number" or type(bottom) ~= "number" then return end
    local height, width = Box(db)
    local x, y = left, top
    if db.ascending then
        if db.vertical then y = bottom + height else x = right - width end
    end
    db.anchor = { x * db.scale, y * db.scale }
end
-- Default spot: under the pet frame (or the player frame), taken once as plain screen
-- coordinates so the bar never hangs from a protected frame.
local function Anchor()
    local db = Settings()
    local a = db.anchor
    if type(a) == "table" and type(a[1]) == "number" and type(a[2]) == "number" then return a end
    local anchor = R.Safe(PetFrame) and R.Read(PetFrame, "IsShown") == true and PetFrame or PlayerFrame
    local left, bottom = R.Read(anchor, "GetLeft"), R.Read(anchor, "GetBottom")
    local scale, parentScale = R.Read(anchor, "GetEffectiveScale"), R.Read(UIParent, "GetEffectiveScale")
    if type(left) == "number" and type(bottom) == "number" and type(scale) == "number"
        and type(parentScale) == "number" and parentScale > 0 then
        local k = scale / parentScale
        a = { left * k + 24, bottom * k - 4 }
    else
        local w, h = R.Read(UIParent, "GetWidth"), R.Read(UIParent, "GetHeight")
        a = { (type(w) == "number" and w or 1280) / 2 - 260, (type(h) == "number" and h or 720) / 2 - 170 }
    end
    db.anchor = a
    return a
end
local function Tooltip(button)
    if not button.slot then return end
    GameTooltip:SetOwner(button, "ANCHOR_BOTTOMRIGHT")
    if not pcall(GameTooltip.SetTotem, GameTooltip, button.slot) then
        pcall(GameTooltip.SetText, GameTooltip, button.name)
    end
    if (button.count or 1) > 1 then GameTooltip:AddLine(button.count .. " active", 0.80, 0.52, 0.31) end
    GameTooltip:Show()
end
local function CreateButton(index)
    local button = CreateFrame("Button", nil, bar)
    button:SetSize(SIZE, SIZE)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints(button)
    button.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    local ok, mask = pcall(button.CreateMaskTexture, button)
    if ok and mask then
        mask:SetAllPoints(button)
        mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        pcall(button.icon.AddMaskTexture, button.icon, mask)
    end
    button.cooldown = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    button.cooldown:SetAllPoints(button)
    pcall(button.cooldown.SetReverse, button.cooldown, true)
    pcall(button.cooldown.SetHideCountdownNumbers, button.cooldown, true)
    pcall(button.cooldown.SetDrawEdge, button.cooldown, false)
    pcall(button.cooldown.SetSwipeColor, button.cooldown, 0, 0, 0, 0.6)
    local layer = CreateFrame("Frame", nil, button) -- frame and texts above the swipe
    layer:SetAllPoints(button)
    layer:SetFrameLevel((button:GetFrameLevel() or 0) + 3)
    button.frame = layer:CreateTexture(nil, "ARTWORK")
    button.frame:SetAllPoints(button)
    button.count = 1
    button.countText = layer:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    button.countText:SetPoint("LEFT", button, "RIGHT", 3, 0)
    button.time = layer:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    button.time:SetPoint("CENTER", button, "CENTER", 0, 0)
    button:SetScript("OnEnter", Tooltip)
    button:SetScript("OnLeave", function() GameTooltip:Hide() end)
    button:Hide()
    buttons[index] = button
    return button
end
local function CreateBar()
    if bar then return bar end
    bar = CreateFrame("Frame", "RaimkUIForeverTotemBar", UIParent)
    bar:SetSize(SIZE, SIZE)
    bar:SetFrameStrata("MEDIUM")
    bar:SetMovable(true)
    bar:SetClampedToScreen(true)
    bar:RegisterForDrag("LeftButton")
    bar:SetScript("OnDragStart", function(self) if Settings().unlocked then self:StartMoving() end end)
    bar:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); SavePosition(); module:Refresh() end)
    bar.handle = bar:CreateTexture(nil, "BACKGROUND")
    bar.handle:SetPoint("TOPLEFT", bar, "TOPLEFT", -6, 6)
    bar.handle:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", 6, -20)
    bar.handle:SetColorTexture(0.80, 0.52, 0.31, 0.22)
    bar.label = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    bar.label:SetPoint("BOTTOM", bar, "TOP", 0, 8)
    bar.label:SetText("Totems: drag to move (1 = first cast)")
    -- Fold arrow: one icon (the one that ends first) or every icon. Our own button, so it
    -- works in combat too.
    local arrow = CreateFrame("Button", nil, bar)
    arrow:SetSize(ARROW_SIZE, SIZE)
    arrow:SetFrameLevel((bar:GetFrameLevel() or 0) + 6)
    arrow.texture = arrow:CreateTexture(nil, "ARTWORK")
    arrow.texture:SetPoint("CENTER"); arrow.texture:SetSize(14, 14); arrow.texture:SetTexture(ARROW)
    arrow.texture:SetVertexColor(0.80, 0.52, 0.31, 1)
    arrow.more = arrow:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    arrow.more:SetPoint("TOP", arrow, "BOTTOM", 0, -2)
    arrow:SetScript("OnEnter", function(self) self.texture:SetVertexColor(1, 0.86, 0.62, 1) end)
    arrow:SetScript("OnLeave", function(self) self.texture:SetVertexColor(0.80, 0.52, 0.31, 1) end)
    arrow:SetScript("OnClick", function()
        local db = Settings()
        db.collapsed = not db.collapsed
        module:Refresh()
        if R.RefreshOptions then R.RefreshOptions() end
    end)
    arrow:Hide()
    bar.arrow = arrow
    bar:Hide()
    return bar
end
-- 1.4.1: while every icon shows minutes or hours, once a second is enough; the 0.2 s pace is
-- only needed when an icon counts seconds.
local SLOW_TICK, tickEvery = 1, nil
local StartTicker
local function UpdateTimes()
    local now, soonest = GetTime(), nil
    for i = 1, module.shown do
        local button = buttons[i]
        if button and button.expires and not button.mirrored then
            local left = button.expires - now
            button.time:SetText(TimeText(left))
            if not soonest or left < soonest then soonest = left end
        end
    end
    local wanted = (soonest and soonest >= 61) and SLOW_TICK or TICK
    if ticker and wanted ~= tickEvery then StartTicker(wanted) end
end
local function StopTicker() if ticker then ticker:Cancel(); ticker = nil end; tickEvery = nil end
function StartTicker(every)
    every = every or tickEvery or TICK
    if ticker and every == tickEvery then return end
    if ticker then ticker:Cancel() end
    tickEvery = every
    ticker = C_Timer.NewTicker(every, UpdateTimes)
end

-- Draws `list` (groups, or preview placeholders) on the bar.
local function Draw(list, preview)
    local db = Settings()
    -- Folded: keep only the icon that ends first; the arrow says how many are tucked away.
    local total, hidden = #list, 0
    local foldable = db.foldable and total > 1
    if foldable and db.collapsed then
        local first = list[1]
        if not preview then
            for _, group in ipairs(list) do
                if group.expires and (not first.expires or group.expires < first.expires) then first = group end
            end
        end
        list, hidden = { first }, total - 1
    end
    -- Same frame as the action buttons when they use one of our styles; otherwise the metal chosen here.
    local ab = R.ActionBarStyle and R.ActionBarStyle()
    local file = (ab and ab ~= "native" and ab ~= "thin" and (MEDIA .. "button-" .. ab .. ".tga")) or FRAMES[db.metal]
    local r, g, b = R.CustomFrameTint()
    -- The time sits inside each icon; in a row the stack count needs room on the right.
    local GAP = db.spacing
    -- Direction: descending = down / right (default), ascending = up / left.
    local sign = db.ascending and -1 or 1
    local boxHeight, boxWidth, countRoom = Box(db)
    local stepX, stepY = db.vertical and 0 or sign * (SIZE + GAP + countRoom), db.vertical and -sign * (SIZE + GAP) or 0
    local origin = db.vertical and (db.ascending and "BOTTOMLEFT" or "TOPLEFT") or (db.ascending and "TOPRIGHT" or "TOPLEFT")
    for blizzard in pairs(mirror) do mirror[blizzard] = nil end
    local timed = false
    for i, group in ipairs(list) do
        local button = buttons[i] or CreateButton(i)
        button:ClearAllPoints()
        button:SetPoint(origin, bar, origin, (i - 1) * stepX, (i - 1) * stepY)
        if not pcall(button.icon.SetTexture, button.icon, preview and PREVIEW_ICON or group.icon) then
            button.icon:SetTexture(PREVIEW_ICON)
        end
        button.frame:SetTexture(file); button.frame:SetVertexColor(r, g, b)
        button.slot, button.name, button.count, button.expires = group.slot, group.name, group.count, group.expires
        button.countText:SetText(group.count > 1 and tostring(group.count) or "")
        button.mirrored = group.blizzard ~= nil and not group.expires
        if preview then
            button.time:SetText(group.sample and tostring(group.sample) or "")
            pcall(button.cooldown.Clear, button.cooldown)
        else
            pcall(button.cooldown.SetCooldown, button.cooldown, group.start, group.duration)
            if group.blizzard and not group.expires then
                -- Blizzard rewrites its Duration text as time passes; the hook copies each update.
                mirror[group.blizzard] = button
                local duration = rawget(group.blizzard, "Duration")
                button.time:SetText("")
                if R.Safe(duration) then
                    local ok, text = pcall(duration.GetText, duration)
                    if ok then pcall(button.time.SetText, button.time, text) end
                end
            elseif group.expires then
                timed = true
            end
        end
        button:EnableMouse(not db.unlocked)
        button:Show()
    end
    for i = #list + 1, #buttons do
        local button = buttons[i]
        button.slot, button.expires = nil, nil
        button:Hide()
    end
    module.shown, module.folded = #list, hidden
    bar:SetScale(db.scale)
    local anchor = Anchor()
    local cornerX, cornerY = anchor[1] / db.scale, anchor[2] / db.scale
    if origin == "BOTTOMLEFT" then cornerY = cornerY - boxHeight
    elseif origin == "TOPRIGHT" then cornerX = cornerX + boxWidth end
    local count = math.max(1, #list)
    local extra = foldable and (ARROW_SIZE + math.max(GAP, 2)) or 0
    if db.vertical then bar:SetSize(SIZE, count * (SIZE + GAP) - GAP + extra)
    else bar:SetSize(count * (SIZE + GAP + countRoom) - GAP + extra, SIZE) end
    local arrow = bar.arrow
    if foldable then
        arrow:ClearAllPoints()
        if db.vertical then
            arrow:SetSize(SIZE, ARROW_SIZE)
            arrow:SetPoint(db.ascending and "TOP" or "BOTTOM", bar, db.ascending and "TOP" or "BOTTOM", 0, 0)
            -- base texture points right: toward the growth to unfold, back to fold
            local down, up = 3 * math.pi / 2, math.pi / 2
            if db.ascending then down, up = up, down end
            pcall(arrow.texture.SetRotation, arrow.texture, db.collapsed and down or up)
            arrow.more:ClearAllPoints(); arrow.more:SetPoint("LEFT", arrow, "RIGHT", 2, 0)
        else
            arrow:SetSize(ARROW_SIZE, SIZE)
            arrow:SetPoint(db.ascending and "LEFT" or "RIGHT", bar, db.ascending and "LEFT" or "RIGHT", 0, 0)
            local out, back = 0, math.pi
            if db.ascending then out, back = back, out end
            pcall(arrow.texture.SetRotation, arrow.texture, db.collapsed and out or back)
            arrow.more:ClearAllPoints(); arrow.more:SetPoint("TOP", arrow, "BOTTOM", 0, -2)
        end
        arrow.more:SetText(hidden > 0 and ("+" .. hidden) or "")
        arrow:Show()
    else
        arrow:Hide()
    end
    bar:ClearAllPoints()
    bar:SetPoint(origin, UIParent, "BOTTOMLEFT", cornerX, cornerY)
    bar:EnableMouse(db.unlocked)
    bar.handle:SetShown(db.unlocked); bar.label:SetShown(db.unlocked)
    bar:SetShown(#list > 0)
    -- Our own ticker only runs without Blizzard's frame (it times the icons itself).
    if timed then UpdateTimes(); StartTicker() else StopTicker() end
end

-- Refreshed after every TotemFrame:Update (Blizzard's own totem events) and when a setting
-- changes. Without Blizzard's frame we read the slots ourselves (readable values only) and a
-- 0.2 s ticker times the icons; with it, nothing of ours polls.
local function UsingBlizzard() return hooked and R.Safe(TotemFrame) and rawget(TotemFrame, "totemPool") ~= nil end
function module:Refresh()
    if not UsingBar() then return end
    CreateBar()
    local db = Settings()
    local list, hiddenData = {}, false
    if UsingBlizzard() then
        ShowBlizzard(false)
        list = Collect()
        for _, totem in ipairs(list) do if not totem.readable then hiddenData = true end end
    else
        list = ReadSlots()
    end
    -- Oldest first: the main icon is the first cast, new casts are added after it
    -- (Descending: below / right of it; Ascending: above / left of it).
    do
        local now, seen = GetTime(), {}
        for _, totem in ipairs(list) do
            seen[totem.slot] = true
            holding[totem.slot] = holding[totem.slot] or now
            if totem.readable then born[totem.slot] = totem.start
            elseif not born[totem.slot] then born[totem.slot] = now end
            totem.born = born[totem.slot]
        end
        for slot in pairs(holding) do if not seen[slot] then holding[slot], born[slot] = nil, nil end end
        table.sort(list, function(a, b)
            if a.born ~= b.born then return a.born < b.born end
            return a.order < b.order
        end)
    end
    if db.stack then
        local now, kept, waiting = GetTime(), {}, false
        for _, totem in ipairs(list) do
            local age = now - holding[totem.slot]
            if age < SETTLE then waiting = true
            else kept[#kept + 1] = totem end
        end
        list = kept
        if waiting and not recheck then
            recheck = true
            C_Timer.After(0.25, function() recheck = false; if UsingBar() then module:Refresh() end end)
        end
    end
    groups = Group(list, db.stack)
    self.active = #list
    if db.unlocked and #groups == 0 then
        -- Numbered samples: 1 is the main icon (first cast), 2 and 3 show where new ones go.
        Draw({ { count = 1, sample = 1 }, { count = 1, sample = 2 }, { count = 1, sample = 3 } }, true)
    else
        Draw(groups, false)
    end
    self.status = string.format("Bar, %d icon%s for %d active%s%s%s%s", self.shown, self.shown == 1 and "" or "s", #list,
        db.stack and ", stacked" or "", hiddenData and " (data hidden in combat)" or "",
        (self.folded or 0) > 0 and (", folded (+" .. self.folded .. ")") or "", db.unlocked and ", unlocked" or "")
end
local function Hook()
    if hooked or not R.Safe(TotemFrame) or type(TotemFrame.Update) ~= "function" then return end
    -- Runs after Blizzard has laid out its buttons: keep them hidden and copy them.
    hooked = pcall(hooksecurefunc, TotemFrame, "Update", function()
        if UsingBar() then module:Refresh() end
    end)
end
function module:Apply()
    if UsingBar() then
        Hook()
        CreateBar()
        self:Refresh()
    else
        self.status = "Native"
        self.shown, self.active = 0, 0
        StopTicker()
        if bar then bar:Hide() end
        ShowBlizzard(true)
    end
end
function R.ResetTotemPosition()
    local db = Settings()
    db.anchor, db.point = nil, nil
    if bar and UsingBar() then module:Refresh() end
end

-- Only needed without Blizzard's frame; with it, the Update hook above does the work.
local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_TOTEM_UPDATE", "PLAYER_ENTERING_WORLD", "UPDATE_SHAPESHIFT_FORM" }) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function()
    if R.ready and UsingBar() and not UsingBlizzard() then module:Refresh() end
end)
R.RegisterModule("totems", module)
