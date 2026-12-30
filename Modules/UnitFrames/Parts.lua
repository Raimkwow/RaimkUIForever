-- Unit frames, part 1 of 7: shared helpers and the native pieces of each frame.
-- Load order (RaimkUIForever.toc): Parts, Layouts, Skin, Glow, Bars, Engine, Status.
-- The files share one private table, R.UF; only R.modules.frames is public.
-- Third-party notice: licenses/THIRD-PARTY-NOTICES.txt.
local R = RaimkUIForever
local art = R.UnitFrameArt
local module = { units = {}, status = {}, pendingUnits = {}, active = 0, dirty = {}, assets = {}, watched = {}, globalHooks = {},
    discoveryPasses = 0, layoutPasses = 0, texturePasses = 0 }
local UF = { module = module }
R.UF = UF
R.UnitArtTextures = {}
UF.entries = { {"player", "PlayerFrame"}, {"target", "TargetFrame"}, {"focus", "FocusFrame"},
    {"targettarget", "TargetFrameToT"}, {"focustarget", "FocusFrameToT"}, {"pet", "PetFrame"} }
UF.Locked = R.MutationsLocked
local function Path(value, ...)
    for i = 1, select("#", ...) do
        if not R.Safe(value) then return end
        value = value[select(i, ...)]
    end
    if R.Safe(value) then return value end
end
local function Resolve(key, root)
    if not R.Safe(root) then return nil, "Native frame unavailable" end
    local small, player = key == "targettarget" or key == "focustarget" or key == "pet", key == "player"
    local container = small and root or Path(root, player and "PlayerFrameContainer" or "TargetFrameContainer")
    local main = small and root or Path(root, player and "PlayerFrameContent" or "TargetFrameContent",
        player and "PlayerFrameContentMain" or "TargetFrameContentMain")
    local health = small and Path(root, "HealthBar") or Path(main, "HealthBarsContainer")
    local mana = player and Path(main, "ManaBarArea", "ManaBar") or Path(main, "ManaBar")
    local r = { root = root, main = main, container = container, health = health,
        bar = small and health or Path(health, "HealthBar"), mana = mana,
        name = player and PlayerName or Path(main, "Name"), level = player and PlayerLevelText or Path(main, "LevelText"),
        circle = Path(main, "LevelBackgroundCircle"), strip = Path(main, "ReputationColor"),
        portrait = Path(container, player and "PlayerPortrait" or "Portrait"),
        portraitMask = Path(container, player and "PlayerPortraitMask" or "PortraitMask"),
        small = small, player = player }
    if key == "pet" then r.health, r.bar, r.mana, r.name = PetFrameHealthBar, PetFrameHealthBar, PetFrameManaBar, PetName end
    for _, field in ipairs({"root", "main", "container", "health", "bar", "mana"}) do
        if not R.Safe(r[field]) then return nil, "Missing or inaccessible " .. field end
    end
    if not small and not R.Safe(Path(health, "HealthBarMask")) then return nil, "Health mask unavailable" end
    if not small then
        for _, field in ipairs({"name", "level", "portrait", "portraitMask"}) do
            if not R.Safe(r[field]) then return nil, "Missing or inaccessible " .. field end
        end
        if not player and not R.Safe(r.strip) then return nil, "Reaction strip unavailable" end
    end
    return r
end
local function Put(plan, object, key, value, native)
    if R.Safe(object) then plan[#plan + 1] = {object, key, value, native} end
end
local function Point(plan, object, point, relative, relativePoint, x, y, native)
    if R.Safe(relative) then Put(plan, object, "points", {{point, relative, relativePoint, x, y, n = 5}}, native) end
end
local function Size(plan, object, w, h, nativeW, nativeH)
    Put(plan, object, "width", w, nativeW); Put(plan, object, "height", h, nativeH)
end
local function Vehicle(r)
    if not r.player then return false end
    local unit = r.root.unit
    if R.Secret(unit) then return true end
    return unit == "vehicle" or R.Read(Path(r.container, "VehicleFrameTexture"), "IsShown") == true
end
-- Another Retail-style unit frame addon would fight over the same textures: if it is
-- loaded, this module stays out of the way (status explains why).
local function Conflict()
    if C_AddOns and type(C_AddOns.IsAddOnLoaded) == "function" then
        local ok, loaded = pcall(C_AddOns.IsAddOnLoaded, "DenoRetailFrames")
        return ok and not R.Secret(loaded) and loaded == true
    end
    return false
end
local function Enabled(key)
    local db = R.GetDB().frames
    return db.enabled and db[key == "focustarget" and "targettarget" or key]
        and (key ~= "focustarget" or db.focus)
end
local function Hook(object, method, callback)
    if not R.Safe(object) or type(object[method]) ~= "function" then return end
    module.watched[object] = module.watched[object] or {}
    if module.watched[object][method] then return end
    if pcall(hooksecurefunc, object, method, callback) then module.watched[object][method] = true end
end
local function ArtKey(atlas)
    if R.Secret(atlas) or type(atlas) ~= "string" then return end
    atlas = atlas:lower()
    if atlas == "ui-hud-unitframe-target-rare-portraiton" then return "ui-hud-unitframe-target-portraiton" end
    return atlas
end
local function IsArtAtlas(atlas)
    local key = ArtKey(atlas)
    return key and (art.art[key] or art.masks[key] or art.fills[key])
end
UF.Path = Path
UF.Resolve = Resolve
UF.Put = Put
UF.Point = Point
UF.Size = Size
UF.Vehicle = Vehicle
UF.Conflict = Conflict
UF.Enabled = Enabled
UF.Hook = Hook
UF.ArtKey = ArtKey
UF.IsArtAtlas = IsArtAtlas
