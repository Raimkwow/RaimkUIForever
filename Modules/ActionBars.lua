local R = RaimkUIForever
-- Action bar polish: thin square borders, optional hotkey/macro text, and a red
-- icon when the target is out of range. Verified against Forever 1.60.1.70862:
-- buttons come from each bar's `actionButtons` (Blizzard_ActionBar/Shared/ActionBar.lua),
-- range from the global ActionButton_UpdateRangeIndicator(self, checksRange, inRange)
-- fed by ACTION_RANGE_CHECK_UPDATE (non-secret payload), usable colour from
-- ActionBarActionButtonMixin:UpdateUsable. Only textures and font alphas change:
-- nothing protected, and no field is written on Blizzard's secure buttons.
local module, state = {}, R.NewState()
local BARS = { "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft",
    "MultiBar5", "MultiBar6", "MultiBar7", "PossessActionBar", "PetActionBar", "StanceBar" }
local BORDER = { 0.02, 0.018, 0.016, 1 }
-- Behind the icon (shows on empty slots): a soft translucent grey, not a black hole.
local BACKDROP = { 0.14, 0.13, 0.12, 0.45 }
local RANGE = { 0.92, 0.26, 0.24 }
local WHITE = { 1, 1, 1 }
local FRAME_ART = { "NormalTexture", "SlotArt", "SlotBackground" } -- Blizzard art the custom styles replace
local skins = setmetatable({}, { __mode = "k" })   -- button -> our textures and original icon state
local usable = setmetatable({}, { __mode = "k" })  -- button -> last colour Blizzard gave the icon
local outOfRange = setmetatable({}, { __mode = "k" })
local hooked = setmetatable({}, { __mode = "k" })
local rangeHooked, applied
local function DB() return R.GetDB().actionBars end
-- Button frame style. "native" leaves Blizzard's frame (UI-HUD-ActionBar-IconFrame, the
-- same atlas Retail uses) untouched; "thin" is our flat 1px square. Profiles saved before
-- 0.10.29 only have thinBorders, so the style is derived from it until one is chosen.
-- (The 0.10.29 "clean" style was removed; a saved "clean" reads as native.)
local STYLES = { native = true, thin = true, silver = true, fine = true, bronze = true, bronzefine = true }
-- Our own bevelled frames (media/button-*.tga, drawn for this addon to match the
-- player frame's silver ring). They replace Blizzard's frame like "thin" does.
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\"
local FRAMES = { silver = MEDIA .. "button-silver.tga", fine = MEDIA .. "button-fine.tga",
    bronze = MEDIA .. "button-bronze.tga", bronzefine = MEDIA .. "button-bronzefine.tga" }
-- The frames have rounded corners; this mask (same outline) clips the square icon and
-- backdrop so no dark corner pokes out past the frame.
local CORNER_MASK = MEDIA .. "button-mask.tga"
local function Style(db)
    if STYLES[db.borderStyle] then return db.borderStyle end
    return db.thinBorders and "thin" or "native"
end
function R.ActionBarStyle() return Style(DB()) end
function R.SetActionBarStyle(style)
    if not STYLES[style] then return end
    local db = DB()
    db.borderStyle, db.thinBorders = style, style == "thin"
    if style ~= "native" then db.lastBorderStyle = style end
end
-- The style the "Custom border" switch turns back on.
function R.LastActionBarStyle()
    local last = DB().lastBorderStyle
    return (STYLES[last] and last ~= "native") and last or "silver"
end
-- Everything this module changes is static until a setting changes (Blizzard's
-- UpdateButtonArt swaps atlases but never alpha), so world events that trigger a
-- full apply (shapeshift, bar paging, vehicles) skip the ~130-button walk.
local function Signature(db, count)
    local hud = R.GetDB().hud
    local r, g, b = R.CustomFrameTint()
    return table.concat({ Style(db), R.IconZoom(db.iconZoom), string.format("%.3f,%.3f,%.3f", r, g, b), tostring(db.hideHotkeys), tostring(db.hideMacroNames),
        tostring(db.rangeColor), tostring(hud.cleanBagBar), tostring(hud.hideBagArt), tostring(hud.hideBags), count }, ":")
end

-- Bag buttons share the action-bar look when the clean bag bar is on
-- (Camelot BaseBagSlotButton: icon + SquareMask + "ui-hud-actionbar-iconframe-bags").
local function BagButtons(list)
    local hud = R.GetDB().hud
    if not hud.cleanBagBar or hud.hideBagArt or hud.hideBags then return end
    local buttons = R.Safe(MainMenuBarBagManager) and rawget(MainMenuBarBagManager, "allBagButtons")
    if type(buttons) ~= "table" then return end
    for _, button in ipairs(buttons) do
        if R.Safe(button) then list[#list + 1] = button end
    end
end
local function Buttons()
    local list = {}
    BagButtons(list)
    for _, name in ipairs(BARS) do
        local bar = _G[name]
        local buttons = R.Safe(bar) and rawget(bar, "actionButtons")
        if type(buttons) == "table" then
            for _, button in ipairs(buttons) do
                if R.Safe(button) then list[#list + 1] = button end
            end
        end
    end
    return list
end
local function Field(button, key)
    local value = R.Safe(button) and button[key]
    if R.Safe(value) then return value end
end

local function Line(button, points)
    local line = button:CreateTexture(nil, "OVERLAY", nil, 7)
    for _, p in ipairs(points) do line:SetPoint(p[1], button, p[1], p[2], p[3]) end
    line:SetColorTexture(BORDER[1], BORDER[2], BORDER[3], BORDER[4])
    return line
end
local function CreateSkin(button)
    local skin = { lines = {} }
    local ok = pcall(function()
        skin.backdrop = button:CreateTexture(nil, "BACKGROUND", nil, -8)
        skin.backdrop:SetAllPoints(button)
        skin.backdrop:SetColorTexture(BACKDROP[1], BACKDROP[2], BACKDROP[3], BACKDROP[4])
        local top = Line(button, { { "TOPLEFT", 0, 0 }, { "TOPRIGHT", 0, 0 } }); top:SetHeight(1)
        local bottom = Line(button, { { "BOTTOMLEFT", 0, 0 }, { "BOTTOMRIGHT", 0, 0 } }); bottom:SetHeight(1)
        local left = Line(button, { { "TOPLEFT", 0, 0 }, { "BOTTOMLEFT", 0, 0 } }); left:SetWidth(1)
        local right = Line(button, { { "TOPRIGHT", 0, 0 }, { "BOTTOMRIGHT", 0, 0 } }); right:SetWidth(1)
        skin.lines = { top, bottom, left, right }
    end)
    if not ok then return end
    skins[button] = skin
    return skin
end
-- style: nil hides everything, "thin" shows the 1px lines, a FRAMES key shows that frame.
local tint = { 1, 1, 1 } -- Dark Mode shade for our frame textures, set in Apply
local function ShowSkin(skin, style, button)
    if skin.backdrop then skin.backdrop:SetShown(style ~= nil) end
    for _, line in ipairs(skin.lines) do line:SetShown(style == "thin") end
    local file = style and FRAMES[style]
    if file and not skin.frame and button then
        -- ARTWORK: above the icon (BACKGROUND), below the keybind/macro text (OVERLAY).
        local ok, frame = pcall(button.CreateTexture, button, nil, "ARTWORK", nil, 7)
        if ok and frame then frame:SetAllPoints(button); skin.frame = frame end
    end
    if skin.frame then
        if file and skin.file ~= file then skin.frame:SetTexture(file); skin.file = file end
        if file then skin.frame:SetVertexColor(tint[1], tint[2], tint[3]) end
        skin.frame:SetShown(file ~= nil)
    end
end
-- Square icon: drop the rounded IconMask (the custom styles draw their own edge).
local function SetIconShape(button, square)
    local skin = skins[button]
    local icon, mask = Field(button, "icon"), Field(button, "IconMask") or Field(button, "SquareMask")
    if not skin or not icon then return end
    if square and not skin.square then
        if mask and R.Write(icon, "RemoveMaskTexture", mask) then skin.unmasked = mask end
        skin.square = true
    elseif not square and skin.square then
        if skin.unmasked then R.Write(icon, "AddMaskTexture", skin.unmasked); skin.unmasked = nil end
        skin.square = nil
    end
end
-- Icon crop per side: the style's trim of the icon's baked-in edge plus the user's zoom.
-- Blizzard never sets these tex coords (SetTexture keeps them), so one write sticks.
local SQUARE_TRIM = 0.07
local crops = setmetatable({}, { __mode = "k" })
local function SetIconCrop(button, crop)
    if math.abs((crops[button] or 0) - crop) < 0.0001 then return end
    local icon = Field(button, "icon")
    if icon and R.Write(icon, "SetTexCoord", crop, 1 - crop, crop, 1 - crop) then
        crops[button] = crop > 0 and crop or nil
    end
end

local function SetCornerMask(button, on)
    local skin = skins[button]
    if not skin or (skin.cornerMask or false) == on then return end
    local icon = Field(button, "icon")
    if on then
        if not skin.maskTexture then
            local ok, mask = pcall(button.CreateMaskTexture, button)
            if not ok or not mask then return end
            mask:SetTexture(CORNER_MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            mask:SetAllPoints(button)
            skin.maskTexture = mask
        end
        if icon then R.Write(icon, "AddMaskTexture", skin.maskTexture) end
        if skin.backdrop then pcall(skin.backdrop.AddMaskTexture, skin.backdrop, skin.maskTexture) end
        skin.cornerMask = true
    else
        if icon then R.Write(icon, "RemoveMaskTexture", skin.maskTexture) end
        if skin.backdrop then pcall(skin.backdrop.RemoveMaskTexture, skin.backdrop, skin.maskTexture) end
        skin.cornerMask = nil
    end
end

local tinting = false -- our own range tint is going on: it is not Blizzard's colour
local function Tint(button, color)
    local icon = Field(button, "icon")
    if not icon then return end
    tinting = true
    R.Write(icon, "SetVertexColor", color[1], color[2], color[3])
    tinting = false
end
-- One table per button, refilled: this runs on every usable update.
local function Remember(button, r, g, b)
    if type(r) ~= "number" or type(g) ~= "number" or type(b) ~= "number" then return end
    local saved = usable[button]
    if saved then saved[1], saved[2], saved[3] = r, g, b else usable[button] = { r, g, b } end
end
local function RestoreRange(button)
    if not outOfRange[button] then return end
    outOfRange[button] = nil
    Tint(button, usable[button] or WHITE)
end
-- Only buttons with UpdateUsable get the range tint: that method is what lets us
-- restore Blizzard's own usable / not-enough-mana colour afterwards.
local function OnRange(button, checksRange, inRange)
    if not usable[button] and not hooked[button] then return end
    if R.Secret(checksRange) or R.Secret(inRange) then return end
    local db = R.GetDB() and DB()
    if db and db.rangeColor and checksRange and not inRange then
        outOfRange[button] = true
        Tint(button, RANGE)
    else
        RestoreRange(button)
    end
end
local function OnUsable(button)
    Remember(button, R.Read(Field(button, "icon"), "GetVertexColor"))
    if outOfRange[button] then Tint(button, RANGE) end
end
local function Hook(button)
    if hooked[button] or type(button.UpdateUsable) ~= "function" then return end
    if pcall(hooksecurefunc, button, "UpdateUsable", OnUsable) then
        hooked[button] = true
        -- 1.6.0: what Blizzard writes into the icon is its usable colour as well. The game can
        -- hide reads of the icon, and the colour read earlier then came back after the range tint
        -- (white on a spell that could not be cast). A hidden colour is only handed back, never compared.
        local icon = Field(button, "icon")
        if icon then
            pcall(hooksecurefunc, icon, "SetVertexColor", function(_, r, g, b)
                if not tinting then Remember(button, r, g, b) end
            end)
        end
        OnUsable(button)
    end
end

function module:Apply()
    if not R.ready or not R.compatible then return end
    if R.MutationsLocked() then R.Defer("actionBars"); return end
    local db = DB()
    if not rangeHooked and type(ActionButton_UpdateRangeIndicator) == "function" then
        rangeHooked = pcall(hooksecurefunc, "ActionButton_UpdateRangeIndicator", OnRange)
    end
    local buttons = Buttons()
    local signature = Signature(db, #buttons)
    if signature == applied then return end
    local failed = false
    local function Set(region, property, value)
        if not state:Set(region, property, value) then failed = true end
    end
    state:Begin()
    local visited = {}
    local style = Style(db)
    local zoom = R.IconZoom(db.iconZoom)
    tint[1], tint[2], tint[3] = R.CustomFrameTint()
    for _, button in ipairs(buttons) do
        visited[button] = true
        if style == "thin" or FRAMES[style] then
            local skin = skins[button] or CreateSkin(button)
            if skin then
                ShowSkin(skin, style, button)
                SetIconShape(button, true)
                SetCornerMask(button, FRAMES[style] ~= nil)
                for _, key in ipairs(FRAME_ART) do
                    local region = Field(button, key)
                    if not region and key == "NormalTexture" then region = R.Read(button, "GetNormalTexture") end
                    if R.Safe(region) then Set(region, "alpha", 0) end
                end
            end
        else
            if skins[button] then
                ShowSkin(skins[button], nil)
                SetCornerMask(button, false)
                SetIconShape(button, false)
            end
        end
        SetIconCrop(button, R.IconCrop(style ~= "native" and SQUARE_TRIM or 0, zoom))
        local hotkey, name = Field(button, "HotKey"), Field(button, "Name")
        if db.hideHotkeys and hotkey then Set(hotkey, "alpha", 0) end
        if db.hideMacroNames and name then Set(name, "alpha", 0) end
        if db.rangeColor then Hook(button) elseif outOfRange[button] then RestoreRange(button) end
    end
    -- Buttons that left the set (e.g. bags when the clean bag bar is turned off) lose our skin.
    for button, skin in pairs(skins) do
        if not visited[button] then ShowSkin(skin, nil); SetCornerMask(button, false); SetIconShape(button, false) end
    end
    for button in pairs(crops) do
        if not visited[button] then SetIconCrop(button, 0) end
    end
    state:Finish()
    applied = not failed and signature or nil -- retry next time if anything was refused
end
function module:OnLogin()
    local db = DB()
    for key, value in pairs(R.defaults.actionBars) do
        if type(value) == "boolean" then db[key] = db[key] == true end
    end
    db.iconZoom = R.IconZoom(db.iconZoom)
    if not STYLES[db.borderStyle] then db.borderStyle = nil end
    if not STYLES[db.lastBorderStyle] then db.lastBorderStyle = nil end
end
R.RegisterModule("actionBars", module)
