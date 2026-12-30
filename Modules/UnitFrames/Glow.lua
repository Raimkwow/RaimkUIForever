-- Unit frames, part 4 of 7: threat glow. Hide it, split it (no red band over the name)
-- and keep suppressed regions invisible whatever Blizzard does to them.
local R = RaimkUIForever
local UF = R.UF
local art = R.UnitFrameArt
-- Threat glow without the red band above the name ("Hide name background").
-- A MaskTexture on the Flash never took effect in game, so the band is removed
-- geometrically instead: Blizzard's Flash is emptied (same path as "Hide target
-- glow") and two of our textures draw the rest of the same art - the portrait
-- column and the lower-left outline. They mirror exactly what Blizzard does to the
-- Flash: Show/Hide/SetShown and SetVertexColor (UnitFrame_UpdateThreatIndicator,
-- Mainline UnitFrame.lua 70862). SetVertexColor accepts secret threat colours from
-- addon code (SecretArguments = AllowedWhenTainted), so colours are forwarded as-is.
local SPLIT_X, SPLIT_Y = 0.645, 0.34 -- band = left 64.5% x top 34% of the glow art
local splitHooks = setmetatable({}, { __mode = "k" })
local function SplitPieces(record, flash)
    if record.glowPieces then return record.glowPieces end
    local parent = R.Read(flash, "GetParent")
    if not R.Safe(parent) then return end
    local c = art.art["ui-hud-unitframe-target-portraiton-incombat"]
    if not c then return end
    local w, h = c.w or 188, c.h or 67
    local L, Rt, T, B = c[1] / art.width, c[2] / art.width, c[3] / art.height, c[4] / art.height
    local cutU, cutV = L + (Rt - L) * SPLIT_X, T + (B - T) * SPLIT_Y
    local pieces = {}
    local ok = pcall(function()
        -- Fixed size, anchored to the Flash's CENTER: a target change in combat (body pull)
        -- makes Blizzard SetAtlas(..., UseAtlasSize) the Flash back to its native size, and
        -- we may not resize it then. Corner anchors stretched the pieces upward with it,
        -- drawing the red band above the frame; the centre never moves with SetAtlas.
        local right = parent:CreateTexture(nil, "ARTWORK", nil, 1)
        right:SetTexture(art.sheet)
        right:SetTexCoord(cutU, Rt, T, B)
        right:SetSize(w * (1 - SPLIT_X), h)
        right:SetPoint("TOPLEFT", flash, "CENTER", -w / 2 + w * SPLIT_X, h / 2)
        local lower = parent:CreateTexture(nil, "ARTWORK", nil, 1)
        lower:SetTexture(art.sheet)
        lower:SetTexCoord(L, cutU, cutV, B)
        lower:SetSize(w * SPLIT_X, h * (1 - SPLIT_Y))
        lower:SetPoint("TOPLEFT", flash, "CENTER", -w / 2, h / 2 - h * SPLIT_Y)
        pieces[1], pieces[2] = right, lower
    end)
    if not ok then return end
    record.glowPieces = pieces
    return pieces
end
local function ForEachPiece(record, method, ...)
    for _, piece in ipairs(record.glowPieces or {}) do pcall(piece[method], piece, ...) end
end
local function SyncPieces(record, flash)
    local on = record.glowSplit and record.maskedFlash == flash
    local okShown, shown = pcall(flash.IsShown, flash)
    ForEachPiece(record, "SetShown", on and okShown and not R.Secret(shown) and shown == true)
    -- Colour only; the native Flash is suppressed at alpha 0 and Forever reports
    -- that alpha in its vertex colour, which would make the pieces invisible.
    local ok, r, g, b = pcall(flash.GetVertexColor, flash)
    if ok then ForEachPiece(record, "SetVertexColor", r, g, b, 1) end
end
local function HookFlash(record, flash)
    if splitHooks[flash] then return true end
    local ok = pcall(function()
        hooksecurefunc(flash, "Show", function() if record.glowSplit then ForEachPiece(record, "Show") end end)
        hooksecurefunc(flash, "Hide", function() ForEachPiece(record, "Hide") end)
        hooksecurefunc(flash, "SetShown", function(_, shown)
            if R.Secret(shown) then return end
            ForEachPiece(record, "SetShown", record.glowSplit and shown and true or false)
        end)
        hooksecurefunc(flash, "SetVertexColor", function(_, r, g, b, a) ForEachPiece(record, "SetVertexColor", r, g, b, a) end)
    end)
    if ok then splitHooks[flash] = true end
    return ok
end
-- Regions an option hides (the native threat Flash, the red name strip) are kept
-- invisible whatever touches them. Blizzard re-shows, re-atlases and recolours them in
-- combat (body pull, aggro moving to you), when our normal apply is deferred, and their
-- alpha can read back secret after a secret colour, so a one-off alpha write is not
-- enough. SetAlpha on these textures is not protected; `suppressWriting` stops our own
-- write re-entering the hook.
local suppressed = setmetatable({}, { __mode = "k" })   -- region -> true while hidden by us
local suppressHooked = setmetatable({}, { __mode = "k" })
local suppressWriting = false
local function Suppress(region)
    if not suppressed[region] or suppressWriting then return end
    local ok, alpha = pcall(region.GetAlpha, region)
    if ok and not R.Secret(alpha) and alpha == 0 then return end
    suppressWriting = true
    pcall(region.SetAlpha, region, 0)
    suppressWriting = false
end
local function SetSuppressed(record, region, on)
    if not R.Safe(region) then return end
    if on and not suppressHooked[region] then
        local ok = pcall(function()
            for _, method in ipairs({ "Show", "SetShown", "SetAtlas", "SetTexture", "SetAlpha", "SetVertexColor" }) do
                hooksecurefunc(region, method, Suppress)
            end
        end)
        if not ok then return end
        suppressHooked[region] = true
    end
    record.suppressedRegions = record.suppressedRegions or {}
    record.suppressedRegions[region] = on or nil
    suppressed[region] = on or nil
    if on then Suppress(region) end
end
local function ThreatSplit(record, flash, enabled)
    if not enabled or not R.Safe(flash) then
        record.glowSplit = nil
        ForEachPiece(record, "Hide")
        return not enabled
    end
    if not SplitPieces(record, flash) or not HookFlash(record, flash) then return false end
    record.glowSplit, record.maskedFlash = true, flash
    SyncPieces(record, flash)
    return true
end
UF.SetSuppressed = SetSuppressed
UF.ThreatSplit = ThreatSplit
