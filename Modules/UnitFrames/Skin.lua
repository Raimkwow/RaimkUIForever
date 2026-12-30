-- Unit frames, part 3 of 7: artwork. Swaps Forever's atlases for the Retail-style sheet,
-- our bar fills (green or neutral) and masks; clean outlines; Dark Mode tint of the outline.
local R = RaimkUIForever
local UF = R.UF
local module, art = UF.module, R.UnitFrameArt
local Path, Put, Size, Enabled, Hook, ArtKey, IsArtAtlas = UF.Path, UF.Put, UF.Size, UF.Enabled, UF.Hook, UF.ArtKey, UF.IsArtAtlas
local AtlasSize = UF.AtlasSize
-- Existing RaimkUI Retail artwork, copied unchanged; no runtime Retail dependency.
local cleanMedia = "Interface\\AddOns\\RaimkUIForever\\media\\frames\\"
local cleanArt = {
    ["ui-hud-unitframe-player-portraiton"] = "target-no-shadow.tga",
    ["ui-hud-unitframe-target-portraiton"] = "target-no-shadow.tga",
    ["ui-hud-unitframe-player-portraiton-classresource"] = "player-class-no-shadow.tga",
    ["ui-hud-unitframe-targetoftarget-portraiton"] = "small-no-shadow.tga",
}
-- Retail offsets of the pet glows from the 120x49 outline: {TOPLEFT}, {BOTTOMRIGHT}.
-- Flash 114x47 at TOPLEFT 1,0 -> BOTTOMRIGHT -5,2; status 120x49 at TOPLEFT 0,1 -> BOTTOMRIGHT 0,1.
local PET_GLOWS = {
    ["ui-hud-unitframe-targetoftarget-portraiton-incombat"] = { {1, 0}, {-5, 2} },
    ["ui-hud-unitframe-targetoftarget-portraiton-status"] = { {0, 1}, {0, 1} },
}
-- Step 2: the outline is the round Retail-style target art (normal, elite, rare; not the native
-- minus-mob art). Read from the public atlas our SetAtlas hook keeps; secret => false.
local function RetailArtShown(record, container)
    local base = Path(container, "FrameTexture")
    local asset = base and record.assets[base]
    return asset and ArtKey(asset.atlas) == "ui-hud-unitframe-target-portraiton" or false
end
local function Claim(texture, asset)
    -- Only the Retail-style adapter owns the colors of substituted artwork. Avoid Dark Mode hook ping-pong.
    R.UnitArtTextures[texture] = asset
    local appearance = R.modules.appearance
    if appearance and appearance.records[texture] then
        if appearance:Restore(texture, appearance.records[texture]) then appearance.records[texture] = nil end
    end
end
local function Release(asset)
    if not asset.applied then return end
    local tintOK, layoutOK = asset.tint:Restore(), asset.layout:Restore()
    asset.alpha:Begin(); asset.alpha:Finish()
    R.UnitArtTextures[asset.region] = nil
    asset.applied = not (tintOK and layoutOK and next(asset.alpha.records) == nil)
    local appearance = R.modules.appearance
    if appearance and R.Read(asset.region, "GetObjectType") == "Texture" then
        appearance:Watch(asset.region, "units")
        appearance:QueueTexture(asset.region)
    end
end
local function Retail(asset, textureOnly)
    if not R.compatible then return end
    local region, atlas = asset.region, asset.atlas
    if not asset.owner.active or not Enabled(asset.owner.key) or not IsArtAtlas(atlas) then
        if textureOnly then return false, "Native/unknown or restricted atlas; deferred" end
        Release(asset); return
    end
    -- 1.1.5: Blizzard's own atlas as the native baseline (Layout.lua, item[4]). When the player
    -- dies (and in some dungeon moments) the client keeps GetAtlas secret on the bar fills
    -- ("Cannot snapshot textureSource: GetAtlas restricted") and the whole frame went back to
    -- native. The atlas name is the public one Blizzard passed to SetAtlas/SetStatusBarTexture
    -- (our hooks only keep non-secret names; IsArtAtlas checked it above). Restoring it with
    -- SetAtlas also gives back its own texture coordinates. Sizes: the atlas size, as Blizzard
    -- draws these pieces (useAtlasSize), only when C_Texture.GetAtlasInfo returns plain numbers.
    local native = {atlas = atlas}
    local nativeW, nativeH = AtlasSize(atlas)
    atlas = ArtKey(atlas)
    local kind, plan, c = R.Read(region, "GetObjectType"), {}, art.art[atlas]
    if not textureOnly then asset.alpha:Begin() end
    if kind == "MaskTexture" then
        -- A module can swap a mask for a while (druid mana: the power bar's corner).
        local file = art.override[atlas] or art.masks[atlas]
        if file == "circle" then Put(plan, region, "textureSource", {atlas = "CircleMaskScalable"}, native)
        elseif file then Put(plan, region, "textureSource", {file = file, mask = true}, native) end
    elseif kind == "Texture" and art.fills[atlas] then
        -- A tinted health bar (Class color / NPC reaction) uses the neutral fill.
        local neutral = asset.owner.neutralHealth and art.neutral and art.neutral[atlas]
        Put(plan, region, "textureSource", {file = neutral or art.fills[atlas]}, native)
    elseif kind == "Texture" and c then
        if c.hide then
            if textureOnly then return true end
            asset.alpha:Set(region, "alpha", 0)
        else
            local left, right = c[1] / art.width, c[2] / art.width
            if c.mirror then left, right = right, left end
            local top, bottom = c[3] / art.height, c[4] / art.height
            local file = art.sheet
            if R.GetDB().frames.hideNameBackground and cleanArt[atlas] then
                file = cleanMedia .. cleanArt[atlas]
                left, right, top, bottom = c.mirror and 1 or 0, c.mirror and 0 or 1, 0, 1
            end
            if atlas == "ui-hud-unitframe-target-portraiton-incombat" then
                -- Hide name background: the native glow is emptied; ThreatSplit draws it without the band.
                if R.GetDB().frames.hideTargetGlow
                    or (R.GetDB().frames.hideNameBackground and asset.owner.threatMaskFailed) then
                    file = nil
                end
            end
            if asset.owner.key == "player" and R.GetDB().frames.hidePlayerGlow
                and (atlas == "ui-hud-unitframe-player-portraiton-status"
                    or atlas == "ui-hud-unitframe-player-portraiton-incombat"
                    or atlas == "ui-hud-unitframe-player-portraiton-classresource-incombat") then
                -- Clear only decorative flash art. Blizzard can keep animating
                -- alpha/visibility; no per-frame hook or new timer is needed.
                file = nil
            end
            Put(plan, region, "texture", {file = file, uv = {left, top, left, bottom, right, top, right, bottom, n = 8}}, native)
            if c.w and not textureOnly then Size(plan, region, c.w, c.h, nativeW, nativeH) end
            -- 1.2.2: the pet's red combat glow (PetFrameFlash, -InCombat) and attack-mode glow
            -- (PetAttackModeTexture, -Status) kept Forever's own size and anchor (Camelot/PetFrame.lua
            -- OnLoad: TOPLEFT of PetFrame 0,0, atlas size) under the Retail art, so the red stuck out
            -- past the outline on the right and above the bars. Retail (Mainline/PetFrame.xml, live):
            -- outline 120x49 at the frame's CENTER, flash 114x47 at TOPLEFT 1,0, status 120x49 at
            -- TOPLEFT 0,1. Both are now pinned to the outline itself with those offsets, so they
            -- follow it whatever size it is drawn at. Native baseline: Camelot's single anchor.
            local glowOffsets = PET_GLOWS[atlas]
            local outline = _G.PetFrameTexture
            if glowOffsets and not textureOnly and asset.owner.key == "pet" and R.Safe(outline)
                and (region == _G.PetFrameFlash or region == _G.PetAttackModeTexture) then
                local tl, br = glowOffsets[1], glowOffsets[2]
                Put(plan, region, "points", {
                    {"TOPLEFT", outline, "TOPLEFT", tl[1], tl[2], n = 5},
                    {"BOTTOMRIGHT", outline, "BOTTOMRIGHT", br[1], br[2], n = 5},
                }, R.Safe(_G.PetFrame) and {{"TOPLEFT", _G.PetFrame, "TOPLEFT", 0, 0, n = 5}} or nil)
            end
        end
    end
    if #plan > 0 or (c and c.hide) then
        asset.applied = true
        if textureOnly then R.UnitArtTextures[region] = asset else Claim(region, asset) end
        local valid, reason = asset.layout:Set(plan)
        if not valid then
            if textureOnly then return false, atlas .. ": " .. reason end
            -- A failed resource must not restore unrelated frame artwork.
            asset.owner.assetError = atlas .. ": " .. reason
            return false, asset.owner.assetError
        end
        if textureOnly then
            module.texturePasses = module.texturePasses + 1
            return true
        end
        local appearance = R.GetDB().appearance
        -- The Retail-style reaction/class strip and red combat flash retain their information colors.
        local outline = atlas == "ui-hud-unitframe-player-portraiton" or atlas == "ui-hud-unitframe-target-portraiton"
            or atlas == "ui-hud-unitframe-targetoftarget-portraiton"
        local tintOK, tintReason = true, nil
        if outline and appearance.enabled and appearance.units then
            local _, _, _, alpha = R.Read(region, "GetVertexColor")
            if type(alpha) == "number" then
                local shade = 1 - appearance.intensity
                local r, g, b = R.DarkModeRGB(shade)
                -- Native: Blizzard draws these outlines undesaturated and white.
                tintOK, tintReason = asset.tint:Set({{region, "desaturation", {1}, {0}},
                    {region, "color", {r, g, b, alpha}, {1, 1, 1, alpha}}})
            end
        else tintOK = asset.tint:Restore() end
        -- 1.2.0: the Dark Mode shade is cosmetic. Its colour/desaturation can be hidden
        -- (VertexColor/Desaturation aspects); that used to count as a failed texture and send
        -- the whole frame back to native. Now the outline just keeps its colour for the moment.
        if not tintOK then asset.owner.tintNote = atlas .. ": " .. (tintReason or "tint restore pending") end
    end
    if not textureOnly then asset.alpha:Finish() end
    module.texturePasses = module.texturePasses + 1
    return true
end
-- 1.6.0: Blizzard has just named this piece's art. That is what turning the style off gives back,
-- also while the game hides reads of the texture: an older outline came back before.
local function NativeNamed(asset)
    local records = asset.atlas and asset.layout.records[asset.region]
    if not records then return end
    for _, key in ipairs({ "texture", "textureSource" }) do
        if records[key] then records[key].original = { atlas = asset.atlas } end
    end
end
local function Watch(record, region)
    if not R.Safe(region) then return end
    local kind = R.Read(region, "GetObjectType")
    if kind ~= "Texture" and kind ~= "MaskTexture" then return end
    local asset = module.assets[region]
    if not asset then
        asset = {region = region, owner = record, atlas = R.Read(region, "GetAtlas"),
            layout = R.NewLayoutState(), tint = R.NewLayoutState(), alpha = R.NewState()}
        module.assets[region] = asset; record.assets[region] = asset
        Hook(region, "SetAtlas", function(_, atlas)
            if module.writing then return end
            -- Never retain/compare a secret atlas picked from secret unit state.
            asset.atlas = not R.Secret(atlas) and type(atlas) == "string" and atlas or nil
            NativeNamed(asset)
            if asset.owner.active then module:QueueAsset(asset) end
        end)
    elseif asset.owner ~= record then
        -- A native root can be replaced and later reused. Existing hooks must
        -- follow its current owner, not the retired record from first discovery.
        asset.owner.assets[region] = nil
        asset.owner = record
        record.assets[region] = asset
    end
    return asset
end
-- Discover each native hierarchy once, not on every target or health event.
local function WatchAll(record, root, roots)
    local seen, count = {}, 0
    local function Walk(frame, depth)
        if depth > 8 or count >= 1000 or not R.Safe(frame) or seen[frame] then return end
        if frame ~= root and roots[frame] then return end
        seen[frame], count = true, count + 1
        if R.Read(frame, "GetObjectType") == "StatusBar" then
            Watch(record, R.Read(frame, "GetStatusBarTexture"))
            Hook(frame, "SetStatusBarTexture", function(bar, atlas)
                if module.writing then return end
                local owner = module.units[record.key]
                if not owner or owner.root ~= root then return end
                local asset = Watch(owner, R.Read(bar, "GetStatusBarTexture"))
                if asset then
                    asset.atlas = not R.Secret(atlas) and type(atlas) == "string" and atlas or nil
                    NativeNamed(asset)
                    if owner.active then module:QueueAsset(asset) end
                end
            end)
        end
        for _, region in ipairs(R.List(frame, "GetRegions")) do Watch(record, region) end
        for _, child in ipairs(R.List(frame, "GetChildren")) do Walk(child, depth + 1) end
    end
    Walk(root, 0)
    module.discoveryPasses = module.discoveryPasses + 1
end
UF.RetailArtShown = RetailArtShown
UF.Release = Release
UF.Retail = Retail
UF.Watch = Watch
UF.WatchAll = WatchAll
