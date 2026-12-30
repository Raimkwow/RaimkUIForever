-- Unit frames, part 5 of 7: bars. Target mana fill, boss wings, gold player level,
-- white absorb shield and whether the health bar is tinted.
local R = RaimkUIForever
local UF = R.UF
local module = UF.module
local Locked = UF.Locked
local Path, Put, Hook, ART_DX, ART_DY, MANA_DX, MANA_DY = UF.Path, UF.Put, UF.Hook, UF.ART_DX, UF.ART_DY, UF.MANA_DX, UF.MANA_DY
-- The client stores colors as float32 (0.82 reads back as 0.8199999928...), so
-- exact equality would treat our own gold as a foreign color and flip it back.
local function Near(a, b) return type(a) == "number" and math.abs(a - b) < 0.001 end
local function PlayerLevelColor(record, r)
    local red, green, blue, alpha = R.Read(r.level, "GetVertexColor")
    if Near(red, 1) and Near(green, 1) and Near(blue, 1) and type(alpha) == "number" then
        record.levelColor:Set({{r.level, "color", {1, 0.82, 0, alpha}}})
    elseif not (Near(red, 1) and Near(green, 0.82) and Near(blue, 0)) then
        record.levelColor:Restore()
    end
end
local function WhiteShield(record)
    local bar, plan = Path(record.root, "totalAbsorbBar"), {}
    for field, alpha in pairs({Fill = 0.35, TiledFillOverlay = 0.8}) do
        local texture = Path(bar, field)
        Put(plan, texture, "desaturation", {1}); Put(plan, texture, "color", {1, 1, 1, alpha})
    end
    return record.shield:Set(plan)
end
-- Forever's mana bar is 10 tall and fixed (protected), but the moved Retail-style slot
-- starts 2 lower, so its last 2 rows would stay empty. One texture of ours, inside the native bar (so it shows
-- and hides with it), is anchored to the native fill moved by MANA_DX,MANA_DY: it
-- follows the fill's width by itself (no value is read, secret or not) and copies its
-- file, crop (texcoords) and colour. Drawn just above the native fill and below the
-- bar's numbers (OVERLAY), cut by the same mask. A texture is never protected, so all
-- of this also runs in combat.
-- The native fill hides under our copy (alpha 0, its own value kept to restore).
-- With the target bars reversed the fill is anchored on the ring side, so it peeks out
-- 4 units past the copy's moving edge whenever it is visible: a "step" at the moving end.
-- Alpha on a texture is never protected. Blizzard does not set the fill's alpha itself, but
-- in Forever its colour writes reach it (the fill reports alpha in its vertex colour), so it
-- is hidden again on every value change too (1.3.0: one cheap call, kept after the step showed
-- while the target was drinking).
local function NativeFill(record, fill)
    local hidden = record.manaFillHidden
    if hidden and hidden ~= fill then
        pcall(hidden.SetAlpha, hidden, record.manaFillAlpha or 1)
        record.manaFillHidden, record.manaFillAlpha = nil, nil
    end
    if fill and record.manaFillHidden ~= fill then
        local ok, alpha = pcall(fill.GetAlpha, fill)
        record.manaFillAlpha = ok and not R.Secret(alpha) and type(alpha) == "number" and alpha or 1
        record.manaFillHidden = fill
    end
    if fill then pcall(fill.SetAlpha, fill, 0) end
end
-- Plain functions (not closures made on every value change).
local function CopyCrop(copy, fill) copy:SetTexCoord(fill:GetTexCoord()) end
local function CopyColour(copy, fill)
    local r, g, b = fill:GetVertexColor()
    copy:SetVertexColor(r, g, b, 1)
end
local function SyncManaFill(record)
    local copy, bar = record.manaFill, record.manaFillBar
    if not copy or not record.manaFillOn then return end
    local fill = R.Read(bar, "GetStatusBarTexture")
    if not R.Safe(fill) then return end
    NativeFill(record, fill)
    -- Anchors and hooks are needed once per fill texture; this runs on every value change.
    local first = record.manaFillSource ~= fill
    if first then
        record.manaFillSource = fill
        pcall(function()
            copy:ClearAllPoints()
            copy:SetPoint("TOPLEFT", fill, "TOPLEFT", MANA_DX, MANA_DY)
            copy:SetPoint("BOTTOMRIGHT", fill, "BOTTOMRIGHT", MANA_DX, MANA_DY)
        end)
    end
    local file = R.Read(fill, "GetTexture")
    if file then pcall(copy.SetTexture, copy, file) end
    -- Passed straight through: never compared or stored, so a restricted value is fine.
    pcall(CopyCrop, copy, fill)
    -- Colour only (red, green, blue); the copy keeps its own full opacity. The
    -- native fill is at alpha 0 underneath and Forever reports that alpha in its vertex
    -- colour, so copying all four values would make the copy invisible.
    pcall(CopyColour, copy, fill)
    pcall(copy.SetAlpha, copy, 1)
    local layer, sub = R.Read(fill, "GetDrawLayer")
    if type(layer) == "string" and layer ~= "OVERLAY" and layer ~= "HIGHLIGHT" then
        pcall(copy.SetDrawLayer, copy, layer, math.min((type(sub) == "number" and sub or 0) + 1, 7))
    end
    if not first then return end
    -- Blizzard can hand the bar a new fill texture; follow it and keep its changes in sync.
    for _, method in ipairs({"SetTexture", "SetAtlas", "SetTexCoord", "SetVertexColor"}) do
        Hook(fill, method, function()
            local owner = module.units[record.key]
            if owner and owner.manaFill == copy then SyncManaFill(owner) end
        end)
    end
end
local function ManaFill(record, r, on)
    if on and not record.manaFill and R.Safe(r.mana) and not Locked() then
        local ok, copy = pcall(r.mana.CreateTexture, r.mana, nil, "ARTWORK", nil, 7)
        if ok and R.Safe(copy) then
            record.manaFill, record.manaFillBar = copy, r.mana
            local mask = Path(r.mana, "ManaBarMask")
            if mask then pcall(copy.AddMaskTexture, copy, mask) end
            local function Sync()
                local owner = module.units[record.key]
                if owner and owner.manaFill == copy then SyncManaFill(owner) end
            end
            -- A value change only moves the fill's crop (1.3.0: it used to re-copy file, colour,
            -- layer and alpha too, several calls per mana tick of the target in combat).
            local function SyncCrop()
                local owner = module.units[record.key]
                if not owner or owner.manaFill ~= copy or not owner.manaFillOn then return end
                local fill = owner.manaFillSource
                if fill and R.Read(owner.manaFillBar, "GetStatusBarTexture") == fill then
                    pcall(fill.SetAlpha, fill, 0)
                    pcall(CopyCrop, copy, fill)
                else
                    SyncManaFill(owner)
                end
            end
            for _, method in ipairs({"SetStatusBarTexture", "SetStatusBarColor"}) do Hook(r.mana, method, Sync) end
            for _, method in ipairs({"SetValue", "SetMinMaxValues"}) do Hook(r.mana, method, SyncCrop) end
        end
    end
    local copy = record.manaFill
    if not copy then return end
    record.manaFillOn = on and record.manaFillBar == r.mana or false
    if record.manaFillOn then SyncManaFill(record); pcall(copy.Show, copy)
    else pcall(copy.Hide, copy); NativeFill(record, nil) end
end
-- Elite/rare/boss wings: Blizzard re-anchors them after UpdateHealthBarVisuals in every
-- CheckClassification (Mainline/TargetFrame.lua:424-433), with the offsets of
-- GetBossPortraitFrameData (Camelot/TargetFrameUtils.lua:9-19). Re-anchor the same
-- texture with the art offset.
-- 1.2.0: in dungeons UnitClassification is secret, so the wings stayed 2,1 off the moved
-- outline (the broken elite frame). The offsets now come from the wing atlas itself, which
-- Blizzard sets from literal names (public; kept by our SetAtlas hook in record.assets):
local WINGS = {
    ["ui-hud-unitframe-target-portraiton-boss-gold-winged"] = { 11, -4 },        -- boss
    ["ui-hud-unitframe-target-portraiton-boss-rare-silver-winged"] = { 8, -7 },  -- rare, rare elite
    ["ui-hud-unitframe-target-portraiton-boss-gold"] = { 0, 1 },                 -- elite
}
local function WingOffsets(record, wings)
    local asset = record.assets and record.assets[wings]
    local atlas = asset and asset.atlas
    if type(atlas) == "string" and not R.Secret(atlas) then
        local known = WINGS[atlas:lower()]
        if known then return known[1], known[2] end
    end
    -- Fallback: Blizzard's own function, only with public values.
    local unit = record.root.unit
    if R.Secret(unit) or type(unit) ~= "string" or type(UnitClassification) ~= "function"
        or type(GetBossPortraitFrameData) ~= "function" then return end
    local ok, classification = pcall(UnitClassification, unit)
    if not ok or R.Secret(classification) then return end
    local okData, wingAtlas, x, y = pcall(GetBossPortraitFrameData, unit, classification)
    if not okData or R.Secret(wingAtlas) or R.Secret(x) or R.Secret(y) or not wingAtlas
        or type(x) ~= "number" or type(y) ~= "number" then return end
    return x, y
end
local function BossOrnament(record, shift)
    local container = Path(record.root, "TargetFrameContainer")
    local wings = Path(container, "BossPortraitFrameTexture")
    if not wings then return end
    local x, y = WingOffsets(record, wings)
    if not x then return end
    pcall(wings.SetPoint, wings, "TOPRIGHT", container, "TOPRIGHT",
        x + (shift and ART_DX or 0), y + (shift and ART_DY or 0))
end
-- Is the health bar tinted right now? Only a colour actually written counts; if
-- it is missing or restricted, the bar keeps Blizzard's colour and the green fill.
local function TintedHealth(record)
    local state = record.classColor
    return state and state.tinted and true or false
end
-- Reverse target bars: health and mana drain left to right, mirroring the player. A plan for
-- record.direction, or nil when the client has no fill-direction API.
local function DirectionPlan(r)
    local styles = Enum and Enum.StatusBarFillStyle
    local plan = {}
    for _, bar in ipairs({r.bar, r.mana}) do
        if styles and styles.Reverse ~= nil and type(bar.SetFillStyle) == "function" then
            -- Target health/mana XML inherits the UI.xsd Standard default.
            -- The getters can be secret even outside combat on other players.
            Put(plan, bar, "fillStyle", {styles.Reverse}, styles.Standard ~= nil and {styles.Standard} or nil)
        elseif type(bar.SetReverseFill) == "function" then
            Put(plan, bar, "reverseFill", {true})
        end
    end
    return #plan == 2 and plan or nil
end
UF.PlayerLevelColor = PlayerLevelColor
UF.WhiteShield = WhiteShield
UF.NativeFill = NativeFill
UF.ManaFill = ManaFill
UF.BossOrnament = BossOrnament
UF.TintedHealth = TintedHealth
UF.DirectionPlan = DirectionPlan
