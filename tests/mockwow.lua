-- Simulated WoW Forever environment for RaimkUIForever tests (texlua / Lua 5.x).
-- Only what the addon touches; widget methods follow the names in the Forever API.
local M = { log = {}, timers = {}, combat = false, blizz = false }
_G.MOCK = M

-- Permissive stub for globals the tests do not model (Settings API, menus...).
-- Stubs answer IsForbidden with a truthy value, so R.Safe treats them as unusable.
local Stub
local stubMeta = {}
stubMeta.__index = function() return Stub end
stubMeta.__call = function() return Stub end
stubMeta.__newindex = function() end
stubMeta.__concat = function() return "stub" end
stubMeta.__tostring = function() return "stub" end
for _, op in ipairs({"__add", "__sub", "__mul", "__div", "__unm"}) do stubMeta[op] = function() return 0 end end
stubMeta.__lt = function() return false end
stubMeta.__le = function() return false end
Stub = setmetatable({}, stubMeta)
M.Stub = Stub

local function Noop() end
local Methods = {}
local function IsWidgetFrame(o) return o._kind == "Frame" or o._kind == "StatusBar" or o._kind == "Button" end
local widgetMeta = { __index = function(o, k)
    if k == "IsProtected" then
        if IsWidgetFrame(o) then return Methods.IsProtected end
        return nil
    end
    local m = Methods[k]
    if m then return m end
    if type(k) == "string" and k:match("^[A-Z]") then return Noop end
end }
local GEOMETRY = { SetPoint = true, ClearAllPoints = true, SetWidth = true, SetHeight = true, SetSize = true,
    SetAllPoints = true }
local function Log(o, method, ...)
    if o._protected and GEOMETRY[method] then
        M.log[#M.log + 1] = { object = o._name, method = method, blizzard = M.blizz, combat = M.combat }
        if M.combat and not M.blizz then error("ADDON_ACTION_BLOCKED: " .. o._name .. ":" .. method, 3) end
    end
end
function M.New(kind, name, parent, opts)
    opts = opts or {}
    local o = setmetatable({ _kind = kind, _name = name or kind, _parent = parent, _points = {},
        _w = opts.w or 0, _h = opts.h or 0, _alpha = 1, _shown = true, _color = {1, 1, 1, 1}, _desat = 0,
        _protected = opts.protected, _regions = {}, _children = {}, _atlas = opts.atlas, _fill = "STANDARD",
        _scripts = {} }, widgetMeta)
    if parent then
        if kind == "Frame" or kind == "StatusBar" or kind == "Button" then table.insert(parent._children, o)
        else table.insert(parent._regions, o) end
    end
    return o
end
function Methods.GetObjectType(o) return o._kind end
function Methods.GetName(o) return o._name end
function Methods.IsProtected(o) return M.combat and o._protected or false, false end
function Methods.IsForbidden() return false end
function Methods.GetParent(o) return o._parent end
function Methods.GetRegions(o) return unpack(o._regions) end
function Methods.GetChildren(o) return unpack(o._children) end
function Methods.ClearAllPoints(o) Log(o, "ClearAllPoints"); o._points = {} end
function Methods.SetPoint(o, point, rel, relPoint, x, y)
    Log(o, "SetPoint")
    if type(rel) == "number" then rel, relPoint, x, y = o._parent, point, rel, relPoint end
    if rel == nil then rel = o._parent end
    relPoint = relPoint or point
    for i, p in ipairs(o._points) do
        if p[1] == point then table.remove(o._points, i); break end
    end
    table.insert(o._points, { point, rel, relPoint, x or 0, y or 0 })
end
function Methods.SetAllPoints(o, rel) Log(o, "SetAllPoints"); o._points = { {"TOPLEFT", rel or o._parent, "TOPLEFT", 0, 0},
    {"BOTTOMRIGHT", rel or o._parent, "BOTTOMRIGHT", 0, 0} } end
function Methods.GetNumPoints(o) return #o._points end
function Methods.GetPoint(o, i)
    if M.combat and M.secretGeometry then return M.SECRET end -- [DUDA] how much geometry reads secret in combat
    if M.secretAfterLoading then return M.SECRET end -- the moment after a loading screen (1.60.1.70888)
    -- Dungeons (1.60.1.70938, 1.1.3): anchors of the target pieces stay secret out of combat.
    if M.secretPoints and (M.secretPoints == true or M.secretPoints[o]) then return M.SECRET end
    local p = o._points[i or 1]; if p then return unpack(p, 1, 5) end
end
function Methods.SetWidth(o, w) Log(o, "SetWidth"); o._w = w end
function Methods.SetHeight(o, h) Log(o, "SetHeight"); o._h = h end
function Methods.SetSize(o, w, h) Log(o, "SetSize"); o._w, o._h = w, h or w end
-- After a loading screen (Deeprun Tram, 1.1.2) sizes were blocked too, not only anchors. Since
-- 1.1.3 secret anchors alone no longer send the target art back to native (known baselines).
function Methods.GetWidth(o) if M.secretAfterLoading then return M.SECRET end return o._w end
function Methods.GetHeight(o) if M.secretAfterLoading then return M.SECRET end return o._h end
function Methods.GetSize(o) return o._w, o._h end
function Methods.SetAtlas(o, atlas, useSize)
    o._atlas, o._file = atlas, nil
    if useSize and M.atlasSize[atlas and atlas:lower()] then
        local s = M.atlasSize[atlas:lower()]; o._w, o._h = s[1], s[2]
    end
end
-- On death (1.1.5) the client kept GetAtlas secret on the bar fills.
function Methods.GetAtlas(o) if M.secretAtlas then return M.SECRET end return o._atlas end
function Methods.SetTexture(o, file) o._file, o._atlas = file, nil; return true end
function Methods.GetTexture(o) return o._file end
function Methods.SetColorTexture(o, r, g, b, a) o._colour, o._file, o._atlas = {r, g, b, a}, nil, nil end
function Methods.SetTexCoord(o, ...) o._uv = { ... } end
function Methods.GetTexCoord(o) if o._uv then return unpack(o._uv) end return 0, 0, 0, 1, 1, 0, 1, 1 end
function Methods.SetVertexColor(o, r, g, b, a) o._color = { r, g, b, a or 1 } end
function Methods.GetVertexColor(o)
    -- [DUDA] Forever may fold a texture's own alpha into its vertex alpha: modelled when
    -- M.alphaInVertex is set (0.10.47 hid the native mana fill and the copy vanished in game).
    if M.alphaInVertex and o._kind == "Texture" then
        return o._color[1], o._color[2], o._color[3], (o._color[4] or 1) * (o._alpha or 1)
    end
    return unpack(o._color)
end
function Methods.SetDesaturation(o, d) o._desat = d end
function Methods.SetDesaturated(o, d) o._desat = d and 1 or 0 end
function Methods.GetDesaturation(o) return o._desat end
function Methods.SetAlpha(o, a) o._alpha = a end
function Methods.GetAlpha(o) return o._alpha end
function Methods.Show(o) o._shown = true end
function Methods.Hide(o) o._shown = false end
function Methods.SetShown(o, s) o._shown = s and true or false end
function Methods.IsShown(o) return o._shown end
-- Scroll frames (the options panel): nothing scrolls in the simulator, so the range is 0.
function Methods.GetVerticalScrollRange(o) return o._scrollRange or 0 end
function Methods.GetVerticalScroll(o) return o._scroll or 0 end
function Methods.SetVerticalScroll(o, v) o._scroll = v end
function Methods.IsVisible(o) return o._shown end
function Methods.SetFillStyle(o, s) o._fill = s end
function Methods.GetFillStyle(o) return o._fill end
function Methods.SetJustifyH(o, j) o._justify = j end
function Methods.SetText(o, t) o._text = t end
function Methods.GetText(o) return o._text end
function Methods.SetWordWrap(o, w) o._wrap = w end
function Methods.SetShadowOffset(o, x, y) o._shadow = { x, y } end
function Methods.SetShadowColor(o, r, g, b, a) o._shadowColour = { r, g, b, a } end
function Methods.GetJustifyH(o) return o._justify or "CENTER" end
function Methods.SetFontObject(o, f) o._font = f end
function Methods.GetFontObject(o) return o._font end
function Methods.SetScript(o, s, f) o._scripts[s] = f end
function Methods.GetScript(o, s) return o._scripts[s] end
function Methods.HookScript(o, s, f) local old = o._scripts[s]
    o._scripts[s] = function(...) if old then old(...) end f(...) end end
function Methods.RegisterEvent(o, e) M.events[e] = M.events[e] or {}; M.events[e][o] = true end
function Methods.RegisterUnitEvent(o, e) Methods.RegisterEvent(o, e) end
function Methods.UnregisterEvent(o, e) if M.events[e] then M.events[e][o] = nil end end
function Methods.CreateTexture(o, name, layer, _, sub)
    local t = M.New("Texture", name or (o._name .. ".tex"), o); t._layer, t._sub = layer, sub; return t
end
function Methods.GetStatusBarTexture(o) return o._fillTex end
function Methods.SetStatusBarTexture(o, tex) if o._fillTex then o._fillTex:SetAtlas(tex) end end
function Methods.SetStatusBarColor(o, r, g, b, a) if o._fillTex then o._fillTex:SetVertexColor(r, g, b, a) end end
function Methods.GetStatusBarColor(o) if o._fillTex then return o._fillTex:GetVertexColor() end return 1, 1, 1, 1 end
function Methods.SetStatusBarDesaturation(o, d) o._sbDesat = d end
function Methods.GetStatusBarDesaturation(o) return o._sbDesat or 0 end
-- StatusBar fill: the fill texture's crop follows the value (texcoord x right = value).
function Methods.SetMinMaxValues(o, lo, hi) o._min, o._max = lo, hi end
function Methods.SetValue(o, v)
    o._value = v
    if o._fillTex then
        local f = (v - (o._min or 0)) / math.max((o._max or 1) - (o._min or 0), 1)
        o._fillTex._uv = {0, 0, 0, 1, f, 0, f, 1}
        o._fillTex._w = o._w * f
    end
end
function Methods.CreateMaskTexture(o, name) return M.New("MaskTexture", name or (o._name .. ".mask"), o) end
function Methods.CreateFontString(o, name) return M.New("FontString", name or (o._name .. ".fs"), o) end
function Methods.AddMaskTexture(o, m) o._masks = o._masks or {}; o._masks[m] = true end
function Methods.RemoveMaskTexture(o, m) if o._masks then o._masks[m] = nil end end
function Methods.GetScale(o) return o._scale or 1 end
function Methods.SetScale(o, s) o._scale = s end
function Methods.GetDrawLayer(o) return o._layer or "ARTWORK", o._sub or 0 end
function Methods.SetDrawLayer(o, l, sub) o._layer, o._sub = l, sub end
function Methods.GetBlendMode(o) return o._blend or "BLEND" end
function Methods.SetBlendMode(o, b) o._blend = b end
function Methods.GetEffectiveScale() return 1 end
function Methods.IsMouseEnabled(o) return o._mouse or false end
function Methods.EnableMouse(o, m) o._mouse = m end

-- 1.2.0 stress: every aspect the API can hide (Blizzard_APIDocumentationGenerated), hidden at once.
for _, name in ipairs({"GetPoint", "GetWidth", "GetHeight", "GetSize", "GetAtlas", "GetAlpha", "GetVertexColor",
    "GetDesaturation", "GetTexCoord", "GetStatusBarColor", "GetStatusBarDesaturation", "GetFillStyle", "IsShown"}) do
    local original = Methods[name]
    if original then
        Methods[name] = function(...) if M.secretAll then return M.SECRET end return original(...) end
    end
end
M.Methods = Methods
M.events = {}
M.atlasSize = {
    ["ui-hud-unitframe-target-portraiton-bar-health-mask"] = { 129, 35 }, -- [DUDA] real size not in source; test value
    ["ui-hud-unitframe-target-portraiton"] = { 192, 67 },
    ["ui-hud-unitframe-target-portraiton-incombat"] = { 188, 67 },
}
function M.Fire(event, ...)
    for frame in pairs(M.events[event] or {}) do
        local f = frame._scripts.OnEvent
        if f then f(frame, event, ...) end
    end
end
function M.Flush()
    for _ = 1, 20 do
        local list = M.timers; M.timers = {}
        if #list == 0 then return end
        for _, fn in ipairs(list) do fn() end
    end
end

-- Globals
_G.CreateFrame = function(kind, name, parent)
    local f = M.New(kind == "StatusBar" and "StatusBar" or (kind == "Button" and "Button" or "Frame"), name, parent)
    if name then _G[name] = f end
    return f
end
_G.hooksecurefunc = function(a, b, c)
    local t, name, fn = a, b, c
    if type(a) == "string" then t, name, fn = _G, a, b end
    local orig = t[name]
    if type(orig) ~= "function" then error("hooksecurefunc: no function " .. tostring(name)) end
    t[name] = function(...) local r = { orig(...) }; fn(...); return unpack(r) end
end
_G.C_Timer = { After = function(_, fn) table.insert(M.timers, fn) end,
    NewTicker = function() return { Cancel = Noop } end, NewTimer = function() return { Cancel = Noop } end }
_G.InCombatLockdown = function() return M.combat end
_G.GetBuildInfo = function() return "1.60.1", "70862", "Nov 1 2026", 16001 end
-- Like the game: arithmetic, ordering, concatenation or length on a secret value is an error.
local function SecretError() error("attempt to perform arithmetic on a secret value", 2) end
M.SECRET = setmetatable({}, { __tostring = function() return "secret" end, __add = SecretError, __sub = SecretError,
    __mul = SecretError, __div = SecretError, __unm = SecretError, __lt = SecretError, __le = SecretError,
    __concat = SecretError, __len = SecretError, __call = SecretError })
_G.issecretvalue = function(v) return v == M.SECRET end
_G.UnitClassification = function() if M.restricted then return M.SECRET end return M.classification or "normal" end
-- Camelot/TargetFrameUtils.lua:9-19
_G.UnitIsBossMob = function() return false end
_G.GetBossPortraitFrameData = function(unit, classification)
    if UnitIsBossMob(unit) then return "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold-Winged", 11, -4
    elseif classification == "rareelite" or classification == "rare" then
        return "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Rare-Silver-Winged", 8, -7
    elseif classification == "elite" then return "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold", 0, 1 end
end
_G.UnitExists = function() return true end
_G.UnitIsPlayer = function() return false end
_G.UnitClass = function() return "Warrior", "WARRIOR" end
_G.UnitReaction = function() if M.reactionSecret then return M.SECRET end return M.reaction or 2 end
_G.FACTION_BAR_COLORS = { [2] = { r = 1, g = 0, b = 0 }, [4] = { r = 1, g = 1, b = 0 }, [5] = { r = 0, g = 1, b = 0 } }
_G.UnitName = function() return "Mob" end
_G.GetRealmName = function() return "Realm" end
_G.UnitGUID = function() return "Player-1" end
_G.SlashCmdList = {}
_G.Enum = { StatusBarFillStyle = { Standard = "STANDARD", Reverse = "REVERSE", Center = "CENTER" } }
_G.TextureKitConstants = { UseAtlasSize = true }
_G.C_AddOns = { IsAddOnLoaded = function() return false end }
_G.RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43 } }
_G.wipe = function(t) for k in pairs(t) do t[k] = nil end return t end
_G.tinsert, _G.tremove = table.insert, table.remove
_G.strsplit = function(sep, s) local out = {}
    for piece in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = piece end return unpack(out) end
_G.strtrim = function(s) return (s:gsub("^%s+", ""):gsub("%s+$", "")) end
_G.format = string.format
_G.GameNormalNumberFont = M.New("Font", "GameNormalNumberFont")

-- Target/Focus frame tree following Mainline/TargetFrame.xml + Camelot/TargetFrame.lua (70862).
-- 1.2.1: small frames (target of target, focus target, pet). The 1.2.0 nil-key error only
-- happened on these, which the simulator did not have. Shapes from Mainline/TargetFrame.xml
-- (TargetFrameToT: FrameTexture, Portrait, Name, HealthBar, ManaBar; no level text) and
-- Mainline/PetFrame.xml (PetFrameTexture, PetPortrait, PetName, PetFrameHealthBar/ManaBar).
function M.BuildSmallFrame(globalName)
    local root = M.New("Button", globalName, nil, { protected = true })
    _G[globalName] = root
    root.FrameTexture = M.New("Texture", "FrameTexture", root, { atlas = "UI-HUD-UnitFrame-TargetofTarget-PortraitOn" })
    root.Portrait = M.New("Texture", "Portrait", root)
    root.Name = M.New("FontString", "Name", root)
    root.HealthBar = M.New("StatusBar", "HealthBar", root, { protected = true, w = 70, h = 10 })
    root.HealthBar.HealthBarTexture = M.New("Texture", "HealthBarTexture", root.HealthBar,
        { atlas = "UI-HUD-UnitFrame-TargetofTarget-PortraitOn-Bar-Health" })
    root.HealthBar._fillTex = root.HealthBar.HealthBarTexture
    root.ManaBar = M.New("StatusBar", "ManaBar", root, { protected = true, w = 74, h = 7 })
    root.ManaBar.ManaBarTexture = M.New("Texture", "ManaBarTexture", root.ManaBar,
        { atlas = "UI-HUD-UnitFrame-TargetofTarget-PortraitOn-Bar-Mana" })
    root.ManaBar._fillTex = root.ManaBar.ManaBarTexture
    -- 1.2.3: Forever's own geometry (Camelot/TargetFrame.lua TargetOfTargetMixin:OnLoad).
    root.HealthBar.HealthBarMask = M.New("MaskTexture", "HealthBarMask", root.HealthBar)
    root.ManaBar.ManaBarMask = M.New("MaskTexture", "ManaBarMask", root.ManaBar)
    root.HealthBar:SetHeight(11); root.HealthBar:SetPoint("BOTTOMRIGHT", root, "RIGHT", -5, -4)
    root.HealthBar.HealthBarMask:SetPoint("TOPLEFT", root.HealthBar, "TOPLEFT", -28, 3)
    root.ManaBar:SetWidth(78); root.ManaBar:SetPoint("TOPLEFT", root.HealthBar, "BOTTOMLEFT", -3, -1)
    root.ManaBar.ManaBarMask:SetPoint("TOPLEFT", root.ManaBar, "TOPLEFT", -27, 4)
    return root
end
function M.BuildPetFrame()
    local root = M.New("Button", "PetFrame", nil, { protected = true })
    _G.PetFrame = root
    _G.PetFrameTexture = M.New("Texture", "PetFrameTexture", root, { atlas = "UI-HUD-UnitFrame-TargetofTarget-PortraitOn" })
    -- Camelot/PetFrame.lua OnLoad: both glows TOPLEFT of PetFrame 0,0 at their atlas size.
    _G.PetFrameFlash = M.New("Texture", "PetFrameFlash", root, { atlas = "UI-HUD-UnitFrame-TargetofTarget-PortraitOn-InCombat" })
    _G.PetFrameFlash:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
    _G.PetAttackModeTexture = M.New("Texture", "PetAttackModeTexture", root, { atlas = "UI-HUD-UnitFrame-TargetofTarget-PortraitOn-Status" })
    _G.PetAttackModeTexture:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
    _G.PetPortrait = M.New("Texture", "PetPortrait", root)
    root.Portrait = _G.PetPortrait
    _G.PetName = M.New("FontString", "PetName", root)
    _G.PetFrameHealthBar = M.New("StatusBar", "PetFrameHealthBar", root, { protected = true, w = 70, h = 11 })
    _G.PetFrameHealthBar:SetPoint("BOTTOMLEFT", _G.PetPortrait, "RIGHT", 3, -5)
    _G.PetFrameHealthBarMask = M.New("MaskTexture", "PetFrameHealthBarMask", root)
    _G.PetFrameHealthBarMask:SetPoint("TOPLEFT", _G.PetFrameHealthBar, "TOPLEFT", -28, 3)
    _G.PetFrameManaBar = M.New("StatusBar", "PetFrameManaBar", root, { protected = true, w = 77, h = 7 })
    _G.PetFrameManaBar:SetPoint("TOPLEFT", _G.PetFrameHealthBar, "BOTTOMLEFT", -3, -1)
    _G.PetFrameManaBarMask = M.New("MaskTexture", "PetFrameManaBarMask", root)
    _G.PetFrameManaBarMask:SetPoint("TOPLEFT", _G.PetFrameManaBar, "TOPLEFT", -27, 4)
    root.unit = "pet"
    return root
end
function M.BuildTargetFrame(globalName)
    local root = M.New("Button", globalName, nil, { protected = true })
    _G[globalName] = root
    local container = M.New("Frame", globalName .. ".TargetFrameContainer", root, { protected = true })
    root.TargetFrameContainer = container
    container.FrameTexture = M.New("Texture", "FrameTexture", container, { atlas = "UI-HUD-UnitFrame-Target-PortraitOn" })
    container.Flash = M.New("Texture", "Flash", container, { atlas = "UI-HUD-UnitFrame-Target-PortraitOn-InCombat" })
    container.Portrait = M.New("Texture", "Portrait", container)
    container.PortraitMask = M.New("MaskTexture", "PortraitMask", container)
    local content = M.New("Frame", globalName .. ".TargetFrameContent", root, { protected = true })
    root.TargetFrameContent = content
    local main = M.New("Frame", "TargetFrameContentMain", content, { protected = true })
    content.TargetFrameContentMain = main
    local contextual = M.New("Frame", "TargetFrameContentContextual", content, { protected = true })
    content.TargetFrameContentContextual = contextual
    contextual.HighLevelTexture = M.New("Texture", "HighLevelTexture", contextual)
    contextual.NumericalThreat = M.New("Frame", "NumericalThreat", contextual)
    local hbc = M.New("Frame", "HealthBarsContainer", main, { protected = true, w = 126, h = 20 })
    main.HealthBarsContainer = hbc
    hbc.RightText = M.New("FontString", "RightText", hbc)
    hbc.TempMaxHealthLoss = M.New("StatusBar", "TempMaxHealthLoss", hbc, { protected = true })
    hbc.TempMaxHealthLoss.TempMaxHealthLossTexture = M.New("Texture", "TempMaxHealthLossTexture", hbc.TempMaxHealthLoss)
    local bar = M.New("StatusBar", "HealthBar", hbc, { protected = true, w = 126, h = 20 })
    hbc.HealthBar = bar
    bar.HealthBarTexture = M.New("Texture", "HealthBarTexture", bar, { atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health" })
    hbc.HealthBarMask = M.New("MaskTexture", "HealthBarMask", hbc, { atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health-Mask" })
    local mana = M.New("StatusBar", "ManaBar", main, { protected = true, w = 134, h = 10 })
    main.ManaBar = mana
    mana.ManaBarMask = M.New("MaskTexture", "ManaBarMask", mana, { atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Mana-Mask" })
    mana.Texture = M.New("Texture", "ManaTexture", mana, { atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Bar-Mana" })
    mana._fillTex = mana.Texture
    bar._fillTex = bar.HealthBarTexture
    mana.ManaBarText = M.New("FontString", "ManaBarText", mana)
    mana.LeftText = M.New("FontString", "LeftText", mana)
    mana.RightText = M.New("FontString", "RightText", mana)
    mana.Texture:AddMaskTexture(mana.ManaBarMask)
    main.Name = M.New("FontString", "Name", main)
    main.LevelText = M.New("FontString", "LevelText", main)
    main.LevelBackgroundCircle = M.New("Texture", "LevelBackgroundCircle", main)
    main.ReputationColor = M.New("Texture", "ReputationColor", main)
    root.totalAbsorbBar = M.New("StatusBar", "totalAbsorbBar", root, { protected = true })
    root.totalAbsorbBar.Fill = M.New("Texture", "Fill", root.totalAbsorbBar)
    root.totalAbsorbBar.TiledFillOverlay = M.New("Texture", "TiledFillOverlay", root.totalAbsorbBar)
    root.unit = globalName == "TargetFrame" and "target" or "focus"
    -- Native layout: XML anchors, then Camelot OnLoad and UpdateHealthBarVisuals.
    M.blizz = true
    hbc:SetPoint("BOTTOMRIGHT", container, "LEFT", 148, 2)
    bar:SetPoint("TOPLEFT", hbc, "TOPLEFT")
    hbc.HealthBarMask:SetPoint("TOPLEFT", -1, 6)
    mana:SetPoint("TOPRIGHT", hbc, "BOTTOMRIGHT", 8, -1)
    mana:SetWidth(134); mana:ClearAllPoints(); mana:SetPoint("TOPRIGHT", hbc, "BOTTOMRIGHT", 4, -1)
    mana.ManaBarText:SetPoint("CENTER", mana, "CENTER", 0, 0)
    mana.LeftText:SetPoint("LEFT", 2, 0); mana.RightText:SetPoint("RIGHT", -13, 0)
    mana:SetMinMaxValues(0, 100); mana:SetValue(100)
    container.Flash:SetPoint("CENTER", container, "CENTER", -1, 1)
    M.blizz = false
    -- Camelot/TargetFrame.lua:71-87, verbatim calls.
    function root:UpdateHealthBarVisuals(classification)
        M.blizz = true
        local healthBarsContainer = self.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer
        local healthBar = healthBarsContainer.HealthBar
        healthBarsContainer.TempMaxHealthLoss.TempMaxHealthLossTexture:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn-Bar-TempHPLoss", true)
        healthBar.HealthBarTexture:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health", true)
        healthBar:ClearAllPoints()
        healthBar:SetPoint("TOPLEFT", healthBarsContainer, "TOPLEFT", 0, 3)
        healthBarsContainer:SetHeight(15)
        healthBarsContainer:SetWidth(126)
        healthBarsContainer:SetPoint("BOTTOMRIGHT", self.TargetFrameContainer, "LEFT", 147, -9)
        healthBarsContainer.RightText:SetPoint("RIGHT", -3, 0)
        healthBarsContainer.HealthBarMask:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn-Bar-Health-Mask", true)
        healthBarsContainer.HealthBarMask:SetPoint("TOPLEFT", -1, 9)
        M.blizz = false
    end
    container.BossPortraitFrameTexture = M.New("Texture", "BossPortraitFrameTexture", container,
        { atlas = "UI-HUD-UnitFrame-Target-PortraitOn-Boss-Gold" })
    M.blizz = true
    container.Portrait:SetPoint("TOPRIGHT", -26, -19)
    container.FrameTexture:SetPoint("CENTER")
    container.BossPortraitFrameTexture:SetPoint("TOPRIGHT", -11, -8)
    main.ReputationColor:SetPoint("TOPRIGHT", -75, -25) -- XML
    main.ReputationColor:ClearAllPoints(); main.ReputationColor:SetPoint("TOPRIGHT", main, "TOPRIGHT", -82, -26) -- Camelot OnLoad
    mana.ManaBarMask:SetPoint("TOPLEFT", -61, 3)
    M.blizz = false
    function root:CheckFaction() end
    -- Mainline/TargetFrame.lua:388-451 (the parts that touch art and geometry).
    function root:CheckClassification()
        local classification = UnitClassification(self.unit)
        local ft = self.TargetFrameContainer.FrameTexture
        if classification == "minus" then
            ft:SetAtlas("UI-HUD-UnitFrame-Target-MinusMob-PortraitOn", true)
            self.TargetFrameContainer.Flash:SetAtlas("UI-HUD-UnitFrame-Target-MinusMob-PortraitOn-InCombat", true)
        else
            if classification == "rare" or classification == "rareelite" then
                ft:SetAtlas("UI-HUD-UnitFrame-Target-Rare-PortraitOn", true)
            else
                ft:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn", true)
            end
            self.TargetFrameContainer.Flash:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn-InCombat", true)
        end
        self:UpdateHealthBarVisuals(classification)
        local wings = self.TargetFrameContainer.BossPortraitFrameTexture
        local atlas, x, y = GetBossPortraitFrameData(self.unit, classification)
        if atlas then
            wings:SetAtlas(atlas, true)
            wings:SetPoint("TOPRIGHT", self.TargetFrameContainer, "TOPRIGHT", x, y)
            wings:Show()
        else wings:Hide() end
    end
    root:UpdateHealthBarVisuals("normal")
    return root
end

-- Load the addon exactly as the TOC lists it.
-- A casting bar as /ruif castbar shows it on 1.60.1.70862 (the pieces the addon uses).
function M.BuildCastBar(globalName, parent, iconShown)
    local bar = M.New("StatusBar", globalName, parent, { w = 150, h = 10 })
    _G[globalName] = bar
    bar._fillTex = M.New("Texture", "Fill", bar, { atlas = "ui-castingbar-full-standard" })
    bar.Background = M.New("Texture", "Background", bar, { atlas = "ui-castingbar-background" })
    bar.Border = M.New("Texture", "Border", bar, { atlas = "ui-castingbar-frame" })
    bar.BorderShield = M.New("Texture", "BorderShield", bar, { atlas = "ui-castingbar-shield" })
    bar.TextBorder = M.New("Texture", "TextBorder", bar, { atlas = "ui-castingbar-textbox" })
    bar.Text = M.New("FontString", "Text", bar)
    bar.Icon = M.New("Texture", "Icon", bar)
    bar.Icon._shown = iconShown and true or false
    bar.Spark = M.New("Texture", "Spark", bar, { atlas = "ui-castingbar-pip" })
    return bar
end

function M.LoadAddon(dir)
    -- RAIMK_WATCHED=1: every comparison and yes/no test is checked for hidden values (instrument.lua).
    if os.getenv("RAIMK_WATCHED") then return require("instrument").LoadAddon(M, dir) end
    local ns = {}
    local toc = assert(io.open(dir .. "/RaimkUIForever.toc")):read("*a")
    local files = {}
    for line in toc:gmatch("[^\r\n]+") do
        if not line:match("^##") and line:match("%S") then files[#files + 1] = line:gsub("\\", "/") end
    end
    for _, file in ipairs(files) do
        local chunk = assert(loadfile(dir .. "/" .. file))
        chunk("RaimkUIForever", ns)
    end
    return ns, files
end

-- Unknown globals read as stubs (Settings, menus...). Writes are recorded so the
-- smoke test can list every global the addon creates.
function M.Sandbox()
    M.newGlobals = {}
    setmetatable(_G, {
        __index = function(_, k) if type(k) == "string" and k:match("^[A-Z]") and not k:match("^Raimk") and not k:match("^SLASH_") then return Stub end end,
        __newindex = function(t, k, v) M.newGlobals[k] = true; rawset(t, k, v) end,
    })
end
return M
