local R = RaimkUIForever
-- Druid mana in forms. In Cat and Bear form the player frame shows only energy or rage, and
-- Forever has no alternate mana bar for them (Mainline/AlternatePowerBar.lua pairs the druid's
-- mana with Lunar Power only). This adds a third bar for mana, as Retail does.
--
-- Two looks, one bar:
-- * Retail Style frames: the player's outline grows a third slot, fused into it. An overlay
--   (media/unitframes/druid-mana-slot.tga) is drawn over the outline in its own layer: the mana
--   slot's band repeated one slot lower, the old bottom border turned into a divider, the right
--   end straightened, the portrait ring kept on top. It is built pixel by pixel from the outline
--   the player wears (media/frames/target-no-shadow.tga, mirrored), so drawn over it the frame
--   reads as one three-slot piece. The fill is cut by the slot's own mask
--   (druid-mana-slot-mask.tga), so it stops at the ring like health and energy do.
--   Energy or rage then takes player-mana-mask-druid.tga, which fills the old corner square.
-- * Native Forever frames: Forever's own outline is not ours to extend, so the slot hangs under
--   it as a small tray of the same metal (druid-mana-tray.tga, three pieces).
-- Both files come from tools/make_druid_mana_slot.py and make_druid_mana_tray.py in the workspace.
--
-- Cost: nothing for other classes (no events registered). For druids: no OnUpdate. Shape and
-- power-type events decide whether the slot shows; power events are listened to only while it
-- is shown. Every value goes straight to our own bar.
--
-- Combat: the overlay is a texture and the bar our own frame; neither is ever protected, so
-- showing, hiding and filling work mid-fight. Blizzard's combo points sit right under the frame
-- (PlayerBottomManagedFrameContainer, TOP of PlayerFrame BOTTOM 30,25); with the slot on they
-- go 10 lower, exactly where Blizzard puts them when it shows its own alternate power bar
-- (Mainline/PlayerFrame.lua PlayerFrame_ToPlayerArt: 30,15). That move is made once, out of
-- combat, and kept in every form, so nothing protected is touched when shifting.
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\unitframes\\"
local FILL = MEDIA .. "player-mana.tga"
local SLOT, SLOT_MASK = MEDIA .. "druid-mana-slot.tga", MEDIA .. "druid-mana-slot-mask.tga"
local TRAY = MEDIA .. "druid-mana-tray.tga"
local MASK_LEFT, MASK_RIGHT = MEDIA .. "druid-mana-mask-left.tga", MEDIA .. "druid-mana-mask-right.tga"
local MANA = Enum and Enum.PowerType and Enum.PowerType.Mana or 0
-- The power bar's mask while the slot is fused: the frame's old bevelled bottom corner is glass
-- there, so energy and rage fill that corner square (the player's own mask follows the bevel).
local CORNER_ATLAS = "ui-hud-unitframe-player-portraiton-bar-mana-mask"
local CORNER_MASK = MEDIA .. "player-mana-mask-druid.tga"
-- Overlay: 384x42 px at 2x, outline rows 101-142, so 50.5 units below the outline's top and as
-- wide as it (192 x 21). Its slot is outline rows 111-130 (10 units, the mana bar's height),
-- from column 80 (its left end follows the portrait ring down, then a bevelled border under
-- the ring) to 379 (the right border).
local SLOT_H, SLOT_DY = 21, -50.5
local SLOT_FILL = { left = 40, top = -5, right = -2.5, bottom = 6 }
-- Tray: 64x34 px = 32x17 units, caps 8 wide; slot rows 4-23, 2.5 units in from each end.
-- Placed from the mana bar: its right end lines up with the outline's (+3), 1 unit of the
-- outline's shadow between both borders (-1), and it starts clear of the portrait (+3).
local CAP_W, TRAY_H = 8, 17
local TRAY_FILL = { left = 2.5, top = -2, right = -2.5, bottom = 5 }
local DX_LEFT, DX_RIGHT, DY = 3, 2.5, -1 -- the mana bar is 134.5 wide (Layouts.lua)
local TEXT_MODES = { none = true, percent = true, value = true }
local module = { status = "Off" }
local holder, bar, fill, label, pieces, slot, slotMask, trayMasks
local isDruid, shown, listening, fused = false, false, false, nil
local lastText
local container = R.NewLayoutState()
local events = CreateFrame("Frame")

local function Settings()
    local db = R.GetDB().druidMana
    db.enabled = db.enabled ~= false
    if not TEXT_MODES[db.text] then db.text = "percent" end
    return db
end
local function Child(object, ...)
    for i = 1, select("#", ...) do
        if not R.Safe(object) then return end
        object = object[select(i, ...)]
    end
    if R.Safe(object) then return object end
end
local function ManaBar()
    if type(PlayerFrame_GetManaBar) == "function" then
        local ok, manaBar = pcall(PlayerFrame_GetManaBar)
        if ok and R.Safe(manaBar) then return manaBar end
    end
    return Child(PlayerFrame, "PlayerFrameContent", "PlayerFrameContentMain", "ManaBarArea", "ManaBar")
end
local function Outline() return Child(PlayerFrame, "PlayerFrameContainer", "FrameTexture") end
-- The player wears our Retail-style outline right now (not Forever's, not the vehicle's).
local function RetailOutline()
    local frames = R.modules.frames
    local record = frames and frames.units and frames.units.player
    return record and record.active == true and Outline() ~= nil or false
end

-- Building -----------------------------------------------------------------------
local function Piece(left, right)
    local texture = holder:CreateTexture(nil, "BACKGROUND")
    texture:SetTexture(TRAY)
    texture:SetTexCoord(left, right, 0, 1)
    return texture
end
local function CapMask(file, point)
    local mask = bar:CreateMaskTexture()
    mask:SetTexture(file, "CLAMPTOWHITE", "CLAMPTOWHITE")
    mask:SetSize(CAP_W, TRAY_H)
    mask:SetPoint(point, holder, point, 0, 0)
    return mask
end
local function Create()
    if holder then return true end
    local manaBar = ManaBar()
    if not manaBar or not R.Safe(PlayerFrame) then return false end
    local ok = pcall(function()
        holder = CreateFrame("Frame", nil, PlayerFrame)
        holder:Hide()
        -- Above the outline and level with the player's own bars.
        local level = R.Read(manaBar, "GetFrameLevel")
        if type(level) == "number" then holder:SetFrameLevel(level + 1) end
        local left, mid, right = Piece(0, 16 / 64), Piece(16.5 / 64, 47.5 / 64), Piece(48 / 64, 1)
        left:SetSize(CAP_W, TRAY_H); left:SetPoint("TOPLEFT")
        right:SetSize(CAP_W, TRAY_H); right:SetPoint("TOPRIGHT")
        mid:SetPoint("TOPLEFT", left, "TOPRIGHT"); mid:SetPoint("BOTTOMRIGHT", right, "BOTTOMLEFT")
        pieces = { left, mid, right }
        bar = CreateFrame("StatusBar", nil, holder)
        bar:SetStatusBarTexture(FILL)
        bar:SetMinMaxValues(0, 1)
        bar:SetValue(0)
        fill = bar:GetStatusBarTexture()
        trayMasks = { CapMask(MASK_LEFT, "TOPLEFT"), CapMask(MASK_RIGHT, "TOPRIGHT") }
        slotMask = bar:CreateMaskTexture()
        slotMask:SetTexture(SLOT_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        slotMask:SetAllPoints(holder)
        label = bar:CreateFontString(nil, "OVERLAY", TextStatusBarText and "TextStatusBarText" or "GameFontHighlightSmall")
        label:SetPoint("CENTER", bar, "CENTER", 0, 0)
    end)
    if not ok then
        if holder then pcall(holder.Hide, holder) end
        holder, bar, fill, label, pieces, slotMask, trayMasks = nil, nil, nil, nil, nil, nil, nil
        return false
    end
    return true
end
-- The overlay lives with the outline: same frame, same layer, one sublevel above it.
local function CreateSlot()
    if slot then return true end
    local outline, frame = Outline(), Child(PlayerFrame, "PlayerFrameContainer")
    if not outline or not frame then return false end
    local layer, sub = R.Read(outline, "GetDrawLayer")
    if type(layer) ~= "string" then layer, sub = "BORDER", 0 end
    sub = math.min((type(sub) == "number" and sub or 0) + 1, 7)
    local ok = pcall(function()
        slot = frame:CreateTexture(nil, layer, nil, sub)
        slot:Hide()
        slot:SetTexture(SLOT)
        slot:SetHeight(SLOT_H)
        slot:SetPoint("TOPLEFT", outline, "TOPLEFT", 0, SLOT_DY)
        slot:SetPoint("TOPRIGHT", outline, "TOPRIGHT", 0, SLOT_DY)
    end)
    if not ok then
        if slot then pcall(slot.Hide, slot) end
        slot = nil
        return false
    end
    return true
end
-- Switch the bar between the fused slot and the tray. Only our own pieces move.
local function Look(want)
    if fused == want then return end
    fused = want
    holder:ClearAllPoints()
    bar:ClearAllPoints()
    local inset
    if want then
        holder:SetAllPoints(slot)
        inset = SLOT_FILL
        for _, mask in ipairs(trayMasks) do fill:RemoveMaskTexture(mask) end
        fill:AddMaskTexture(slotMask)
    else
        local manaBar = ManaBar()
        holder:SetHeight(TRAY_H)
        holder:SetPoint("TOPLEFT", manaBar, "BOTTOMLEFT", DX_LEFT, DY)
        holder:SetPoint("TOPRIGHT", manaBar, "BOTTOMRIGHT", DX_RIGHT, DY)
        inset = TRAY_FILL
        fill:RemoveMaskTexture(slotMask)
        for _, mask in ipairs(trayMasks) do fill:AddMaskTexture(mask) end
    end
    bar:SetPoint("TOPLEFT", holder, "TOPLEFT", inset.left, inset.top)
    bar:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", inset.right, inset.bottom)
    for _, texture in ipairs(pieces) do texture:SetShown(not want) end
end
-- Hand the frame module the druid's power-bar mask (or take it back) and let it re-apply only that
-- mask. A texture, never protected: fine in combat. Its own re-applies read the same choice.
local function Corner(on)
    local art = R.UnitFrameArt
    if not art or not art.override or (art.override[CORNER_ATLAS] ~= nil) == on then return end
    art.override[CORNER_ATLAS] = on and CORNER_MASK or nil
    local frames, mask = R.modules.frames, Child(ManaBar(), "ManaBarMask")
    local asset = frames and frames.assets and mask and frames.assets[mask]
    -- Only on a styled frame: a native one keeps Blizzard's mask, and its next styling reads this.
    if asset and asset.owner and asset.owner.active and type(frames.QueueAsset) == "function" then
        if frames.writing then
            -- Called from the frame module's own pass (Retail Style just turned on in Cat or Bear
            -- form), which ignores requests while it writes: ask again once it is done.
            C_Timer.After(0, function()
                if asset.owner and asset.owner.active then pcall(frames.QueueAsset, frames, asset) end
            end)
        else pcall(frames.QueueAsset, frames, asset) end
    end
end
-- Dark Mode shades the frame's outline; the slot is the same metal, so it takes the same shade.
local function Tint()
    local db = R.GetDB().appearance
    local dark = db and db.enabled and db.units
    local r, g, b = 1, 1, 1
    if dark then r, g, b = R.DarkModeRGB(1 - (tonumber(db.intensity) or 0)) end
    for _, texture in ipairs({ slot, pieces and pieces[1], pieces and pieces[2], pieces and pieces[3] }) do
        if texture then
            pcall(texture.SetDesaturation, texture, dark and 1 or 0)
            pcall(texture.SetVertexColor, texture, r, g, b, 1)
        end
    end
end

-- Values ----------------------------------------------------------------------
local function Text(current, maximum)
    local mode = Settings().text
    local value
    if mode ~= "none" then
        if R.Secret(current) or R.Secret(maximum) then
            -- A hidden value can still be shown, never read: hand it straight to the text.
            if mode == "value" and pcall(label.SetText, label, current) then
                lastText = nil
                label:Show()
                return
            end
        elseif type(current) == "number" and type(maximum) == "number" and maximum > 0 then
            value = mode == "percent" and (math.floor(current / maximum * 100 + 0.5) .. "%")
                or tostring(math.floor(current + 0.5))
        end
    end
    if not value then lastText = nil; label:Hide(); return end
    if value ~= lastText then label:SetText(value); lastText = value end
    label:Show()
end
local function UpdatePower()
    if not bar then return end
    local okMax, maximum = pcall(UnitPowerMax, "player", MANA)
    local okNow, current = pcall(UnitPower, "player", MANA)
    if okMax then pcall(bar.SetMinMaxValues, bar, 0, maximum) end
    if okNow then pcall(bar.SetValue, bar, current) end
    Text(okNow and current, okMax and maximum)
end
local function Listen(on)
    if listening == on then return end
    listening = on
    for _, event in ipairs({ "UNIT_POWER_UPDATE", "UNIT_MAXPOWER" }) do
        if on then
            if not pcall(events.RegisterUnitEvent, events, event, "player") then events:RegisterEvent(event) end
        else
            events:UnregisterEvent(event)
        end
    end
end

-- When it shows ------------------------------------------------------------------
-- Which classes: a second bar only makes sense when the frame's bar is not mana but the player
-- still has mana behind it. In Forever only the druid's forms do that (Cat: energy, Bear: rage).
-- Warriors and rogues have no mana at all; hunters, paladins, shamans, priests, mages and
-- warlocks always show mana as their own bar. So other classes never register a single event,
-- and even for a druid the bar needs a real mana pool (UnitPowerMax) and a non-mana bar shown.
local function Wanted()
    if not R.ready or not R.compatible or not isDruid or not Settings().enabled then return false end
    local unit = R.Safe(PlayerFrame) and PlayerFrame.unit
    if unit ~= nil and (R.Secret(unit) or unit ~= "player") then return false end -- vehicle art
    local ok, powerType = pcall(UnitPowerType, "player")
    if not ok or R.Secret(powerType) or type(powerType) ~= "number" or powerType == MANA then return false end
    local okMax, maximum = pcall(UnitPowerMax, "player", MANA)
    -- A hidden maximum still means a mana pool: show it, the bar only passes values on.
    return okMax and (R.Secret(maximum) or (type(maximum) == "number" and maximum > 0)) or false
end
local function Evaluate()
    local want = Wanted()
    if want and not holder and not Create() then want = false end
    shown = want
    Listen(want)
    if not holder then return end
    if want then
        local retail = RetailOutline() and (slot ~= nil or CreateSlot())
        if retail and not slot then retail = false end
        if not pcall(Look, retail) then fused = nil end
        if slot then slot:SetShown(retail) end
        Corner(retail and fused == true)
        UpdatePower()
        holder:Show()
    else
        holder:Hide()
        if slot then slot:Hide() end
        Corner(false)
    end
end

-- Combo points -----------------------------------------------------------------
local function ContainerWanted() return R.compatible and isDruid and Settings().enabled end
local function PlaceContainer()
    local frame = _G.PlayerBottomManagedFrameContainer
    if not R.Safe(frame) or not R.Safe(PlayerFrame) then return end
    if R.MutationsLocked() then R.Defer("druidMana"); return end
    if ContainerWanted() then
        local ok, reason = container:Set({ { frame, "points", { { "TOP", PlayerFrame, "BOTTOM", 30, 15, n = 5 } },
            { { "TOP", PlayerFrame, "BOTTOM", 30, 25, n = 5 } } } })
        module.containerNote = not ok and reason or nil
    elseif next(container.records) then
        container:Restore()
    end
end

function module:Apply()
    local db = Settings()
    -- Built out of combat (login, settings), so the first shift mid-fight only shows it.
    if isDruid and db.enabled and R.compatible and not R.MutationsLocked() then
        Create()
        if RetailOutline() then CreateSlot() end
    end
    Tint()
    PlaceContainer()
    Evaluate()
    if not isDruid then self.status = "Not a druid"
    elseif not db.enabled then self.status = "Off"
    else
        self.status = (shown and (fused and "shown in the frame" or "shown as a tray") or "hidden (mana form)") .. ", text " .. db.text
            .. (self.containerNote and (", combo points: " .. self.containerNote) or "")
    end
end
function module:OnLogin()
    local ok, _, class = pcall(UnitClass, "player")
    isDruid = ok and not R.Secret(class) and class == "DRUID"
    if not isDruid then return end
    -- Blizzard puts its combo points back at 30,25 whenever it redraws the player art.
    if type(PlayerFrame_ToPlayerArt) == "function" then
        pcall(hooksecurefunc, "PlayerFrame_ToPlayerArt", function()
            if ContainerWanted() then PlaceContainer() end
        end)
    end
    -- Retail Style on or off, vehicle art, a frame redraw: the frame module re-applies the player
    -- frame; follow it (fused slot or tray) right after.
    local frames = R.modules.frames
    if frames and type(frames.ApplyUnit) == "function" then
        pcall(hooksecurefunc, frames, "ApplyUnit", function(_, record)
            if type(record) == "table" and record.key == "player" and shown ~= nil then Evaluate() end
        end)
    end
    if not pcall(events.RegisterUnitEvent, events, "UNIT_DISPLAYPOWER", "player") then events:RegisterEvent("UNIT_DISPLAYPOWER") end
    events:RegisterEvent("UPDATE_SHAPESHIFT_FORM")
    events:RegisterEvent("PLAYER_ENTERING_WORLD")
end
events:SetScript("OnEvent", function(_, event, unit)
    if event == "UNIT_POWER_UPDATE" or event == "UNIT_MAXPOWER" then
        if shown and (R.Secret(unit) or unit == "player") then UpdatePower() end
    elseif event ~= "UNIT_DISPLAYPOWER" or R.Secret(unit) or unit == "player" then
        Evaluate()
    end
end)
R.RegisterModule("druidMana", module)
