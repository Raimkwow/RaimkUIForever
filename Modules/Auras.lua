local R = RaimkUIForever
-- Player buff/debuff polish. Verified against Forever 1.60.1.70862 Blizzard_BuffFrame:
-- BuffFrame/DebuffFrame keep a fixed pool in `auraFrames` (AuraButtonTemplate:
-- Icon, Duration, Count). Blizzard never sets the icon's tex coords, and writes the
-- timer in AuraButtonMixin:UpdateDuration(timeLeft), called through securecall
-- from OnUpdate. We post-hook that method per button and only rewrite the text.
local module = {}
local ROOTS = { "BuffFrame", "DebuffFrame" }
local BORDER = { 0.02, 0.018, 0.016, 1 }
local skins = setmetatable({}, { __mode = "k" })
local fonts = setmetatable({}, { __mode = "k" })  -- fontString -> original { path, size, flags }
local hooked = setmetatable({}, { __mode = "k" })
local function DB() return R.GetDB().auras end
-- Border style: "none", "thin" (1px lines, the old Square icons) or one of the slim
-- bevelled frames shared with the action bars. Profiles from before 0.10.33 only have
-- squareIcons, so the style is derived from it until one is chosen.
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\"
local FRAMES = { fine = MEDIA .. "button-fine.tga", bronzefine = MEDIA .. "button-bronzefine.tga" }
local STYLES = { none = true, thin = true, fine = true, bronzefine = true }
-- The slim frame sits exactly on the icon's edge: Blizzard anchors the Duration text to
-- the icon's edge (and re-anchors it every frame), so anything outside it would cover
-- the timer.
local FRAME_OUTSET = 0
local function Style(db)
    if STYLES[db.borderStyle] then return db.borderStyle end
    return db.squareIcons and "thin" or "none"
end
function R.AuraStyle() return Style(DB()) end
function R.SetAuraStyle(style)
    if not STYLES[style] then return end
    local db = DB()
    db.borderStyle, db.squareIcons = style, style ~= "none"
end
local readable = false -- cached from the settings in Apply; read every frame by OnDuration
local fontApplied = setmetatable({}, { __mode = "k" })

local function Buttons()
    local list = {}
    for _, name in ipairs(ROOTS) do
        local root = _G[name]
        local frames = R.Safe(root) and rawget(root, "auraFrames")
        if type(frames) == "table" then
            for _, button in ipairs(frames) do
                -- Skip private-aura anchors (BuffFramePrivateAuraAnchorTemplate, isAuraAnchor):
                -- they stay shown while empty and the game draws those auras itself, so a
                -- border on them shows as an empty box with no debuff.
                if R.Safe(button) and not rawget(button, "isAuraAnchor") and R.Safe(button.Icon)
                    and type(button.Icon.SetTexCoord) == "function" then
                    list[#list + 1] = button
                end
            end
        end
    end
    return list
end

local function CreateSkin(button)
    local icon = button.Icon
    local skin = { lines = {} }
    local ok = pcall(function()
        for _, spec in ipairs({
            { { "TOPLEFT", -1, 1 }, { "TOPRIGHT", 1, 1 }, "h" }, { { "BOTTOMLEFT", -1, -1 }, { "BOTTOMRIGHT", 1, -1 }, "h" },
            { { "TOPLEFT", -1, 1 }, { "BOTTOMLEFT", -1, -1 }, "w" }, { { "TOPRIGHT", 1, 1 }, { "BOTTOMRIGHT", 1, -1 }, "w" },
        }) do
            local line = button:CreateTexture(nil, "BACKGROUND", nil, 7) -- under the Duration text
            line:SetPoint(spec[1][1], icon, spec[1][1], spec[1][2], spec[1][3])
            line:SetPoint(spec[2][1], icon, spec[2][1], spec[2][2], spec[2][3])
            if spec[3] == "h" then line:SetHeight(1) else line:SetWidth(1) end
            line:SetColorTexture(BORDER[1], BORDER[2], BORDER[3], BORDER[4])
            skin.lines[#skin.lines + 1] = line
        end
    end)
    if not ok then return end
    skins[button] = skin
    return skin
end
local SQUARE_TRIM = 0.08
local crops = setmetatable({}, { __mode = "k" }) -- button -> crop per side we last wrote
local function SetFrame(button, skin, file)
    if file and not skin.frame then
        -- BACKGROUND 7: above the Icon (BACKGROUND 0); the Duration text shares this layer
        -- and font strings draw over textures, so the timer is never covered.
        local ok, frame = pcall(button.CreateTexture, button, nil, "BACKGROUND", nil, 7)
        if not ok or not frame then return end
        frame:SetPoint("TOPLEFT", button.Icon, "TOPLEFT", -FRAME_OUTSET, FRAME_OUTSET)
        frame:SetPoint("BOTTOMRIGHT", button.Icon, "BOTTOMRIGHT", FRAME_OUTSET, -FRAME_OUTSET)
        skin.frame = frame
    end
    if not skin.frame then return end
    if file and skin.file ~= file then skin.frame:SetTexture(file); skin.file = file end
    if file then
        local r, g, b = R.CustomFrameTint()
        skin.frame:SetVertexColor(r, g, b)
    end
    skin.frame:SetShown(file ~= nil)
    -- The frames have rounded corners, so the square icon is clipped to the same
    -- outline (the mask the action buttons use); without it the icon's corners would show.
    local on = file ~= nil
    if on ~= (skin.masked or false) then
        if on and not skin.mask then
            local ok, mask = pcall(button.CreateMaskTexture, button)
            if ok and R.Safe(mask) and pcall(function()
                mask:SetTexture(MEDIA .. "button-mask.tga", "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
                mask:SetAllPoints(button.Icon)
            end) then skin.mask = mask end
        end
        if skin.mask and R.Write(button.Icon, on and "AddMaskTexture" or "RemoveMaskTexture", skin.mask) then
            skin.masked = on or nil
        end
    end
end
local function SetSquare(button, style, zoom)
    local square = style ~= "none"
    local skin = skins[button] or (square and CreateSkin(button))
    if skin then
        for _, line in ipairs(skin.lines) do line:SetShown(style == "thin") end
        SetFrame(button, skin, FRAMES[style])
    end
    -- Square trim plus the user's zoom. Blizzard never sets these tex coords.
    local crop = R.IconCrop(square and SQUARE_TRIM or 0, zoom)
    if math.abs((crops[button] or 0) - crop) < 0.0001 then return end
    if R.Write(button.Icon, "SetTexCoord", crop, 1 - crop, crop, 1 - crop) then
        crops[button] = crop > 0 and crop or nil
    end
end

-- Outlined, slightly larger text; the original font is restored when turned off.
local function SetReadableFont(text, size, wanted)
    if not R.Safe(text) or (fontApplied[text] or false) == wanted then return end
    if wanted then
        if not fonts[text] then
            local path, current, flags = R.Read(text, "GetFont")
            if type(path) ~= "string" or type(current) ~= "number" then return end
            fonts[text] = { path, current, flags }
        end
        if R.Write(text, "SetFont", fonts[text][1], size, "OUTLINE") then fontApplied[text] = true end
    elseif fonts[text] then
        local original = fonts[text]
        if R.Write(text, "SetFont", original[1], original[2], original[3] or "") then
            fonts[text], fontApplied[text] = nil, nil
        end
    end
end

-- 1h+ -> "2h", 1m+ -> "5m", 10s+ -> "42", under 10s -> "7.3".
local function Format(seconds)
    if seconds >= 3600 then return string.format("%dh", math.ceil(seconds / 3600)) end
    if seconds >= 60 then return string.format("%dm", math.ceil(seconds / 60)) end
    if seconds >= 9.95 then return string.format("%d", math.floor(seconds + 0.5)) end
    return string.format("%.1f", seconds)
end
-- Runs every frame for every visible aura (Blizzard's OnUpdate), so it stays lean:
-- one cached flag, no pcall. Blizzard has just shown/hidden and written this same
-- FontString in UpdateDuration, so it is safe to address directly.
local function OnDuration(button, timeLeft)
    if not readable or type(timeLeft) ~= "number" or (issecretvalue and issecretvalue(timeLeft)) then return end
    local text = button.Duration
    if not text then return end
    -- The game can hide whether the timer is shown (a hidden aura in combat): asked first.
    local shown = text:IsShown()
    if (issecretvalue and issecretvalue(shown)) or not shown then return end
    text:SetText(Format(timeLeft > 0 and timeLeft or 0))
end
local function Hook(button)
    if hooked[button] or type(button.UpdateDuration) ~= "function" then return end
    if pcall(hooksecurefunc, button, "UpdateDuration", OnDuration) then hooked[button] = true end
end

function module:Apply()
    if not R.ready or not R.compatible then return end
    if R.MutationsLocked() then R.Defer("auras"); return end
    local db = DB()
    readable = db.readableTimers == true
    local zoom, style = R.IconZoom(db.iconZoom), Style(db)
    for _, button in ipairs(Buttons()) do
        SetSquare(button, style, zoom)
        SetReadableFont(button.Duration, 12, db.readableTimers)
        SetReadableFont(button.Count, 13, db.readableTimers)
        if db.readableTimers then Hook(button) end
    end
end
function module:OnLogin()
    local db = DB()
    for key, value in pairs(R.defaults.auras) do
        if type(value) == "boolean" then db[key] = db[key] == true end
    end
    db.iconZoom = R.IconZoom(db.iconZoom)
    if not STYLES[db.borderStyle] then db.borderStyle = nil end
end
R.RegisterModule("auras", module)
