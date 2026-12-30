-- RaimkAuraKit: the Raimk aura icon engine, shared by RaimkUIForever and RaimkPlatesForever.
-- The same file ships in both addons; each loads its own copy, so neither depends on the
-- other. Copyright (c) 2026 RaimkEU. All Rights Reserved.
--
-- The game's AuraContainer frame does all the aura work: given a unit and a filter (for
-- example "harmful + crowd control") it finds the auras and draws them on buttons we style
-- once, when each button is created. No aura is ever read here, so secret values are no
-- obstacle. What the game needs, learned in game:
--   * buttons get their size from us (the layout only places them);
--   * groups are added while the container sits on UIParent, never inside a frame whose
--     sizes may be secret;
--   * the same token back with another person behind it needs a bounce through "none";
--   * after showing, SetEnabled(false) then (true) is the game's own full re-read;
--   * a button can only be styled in initializeFrame: with secret auras it is forbidden later.
local addonName, ns = ...
local KIT_VERSION = 1
if type(ns.AuraKit) == "table" and (ns.AuraKit.version or 0) >= KIT_VERSION then return end
local Kit = { version = KIT_VERSION }
ns.AuraKit = Kit

local MEDIA = "Interface\\AddOns\\" .. addonName .. "\\media\\"
local GLOW_FILE = MEDIA .. "aura-glow.tga"
local GLOW_SLICE = 18 / 64 -- 16 texels of fade + the 2-texel corner
Kit.PALETTE = { red = { 1, 0.16, 0.10 }, gold = { 1, 0.78, 0.15 }, white = { 1, 1, 1 },
    cyan = { 0.25, 0.85, 1 }, purple = { 0.78, 0.38, 1 }, green = { 0.30, 1, 0.35 } }
Kit.COLORS = { { "Red", "red" }, { "Gold", "gold" }, { "White", "white" }, { "Cyan", "cyan" },
    { "Purple", "purple" }, { "Green", "green" } }
Kit.GLOW_STYLES = { pulse = true, steady = true, off = true }
Kit.SPACING = 2
local GLOW_COORDS = {
    { 0, GLOW_SLICE, 0, GLOW_SLICE }, { 1 - GLOW_SLICE, 1, 0, GLOW_SLICE },
    { 0, GLOW_SLICE, 1 - GLOW_SLICE, 1 }, { 1 - GLOW_SLICE, 1, 1 - GLOW_SLICE, 1 },
    { GLOW_SLICE, 1 - GLOW_SLICE, 0, GLOW_SLICE }, { GLOW_SLICE, 1 - GLOW_SLICE, 1 - GLOW_SLICE, 1 },
    { 0, GLOW_SLICE, GLOW_SLICE, 1 - GLOW_SLICE }, { 1 - GLOW_SLICE, 1, GLOW_SLICE, 1 - GLOW_SLICE } }

local function Secret(value)
    if issecretvalue and issecretvalue(value) then return true end
    return canaccessvalue and not canaccessvalue(value) or false
end
Kit.Secret = Secret
local function Locked() return InCombatLockdown() end

------------------------------------------------------------------------------
-- Glow: a soft 9-slice halo around an icon (ADD blend). The pulse is an engine
-- animation, so it costs nothing per frame in Lua.
------------------------------------------------------------------------------
local glows = setmetatable({}, { __mode = "k" }) -- icon -> halo frame
local function MakeGlow(icon)
    local ok, f = pcall(CreateFrame, "Frame", nil, icon)
    if not ok or not f then return end
    if not pcall(f.SetAllPoints, f, icon) then f:Hide(); return end
    f:EnableMouse(false)
    f.pieces = {}
    for i = 1, 8 do
        local piece = f:CreateTexture(nil, "OVERLAY", nil, 7)
        if piece.SetSnapToPixelGrid then piece:SetSnapToPixelGrid(false) end
        if piece.SetTexelSnappingBias then piece:SetTexelSnappingBias(0) end
        piece:SetTexture(GLOW_FILE); piece:SetTexCoord(unpack(GLOW_COORDS[i])); piece:SetBlendMode("ADD")
        f.pieces[i] = piece
    end
    local anim = f:CreateAnimationGroup()
    anim:SetLooping("BOUNCE")
    local fade = anim:CreateAnimation("Alpha")
    fade:SetFromAlpha(1); fade:SetToAlpha(0.3); fade:SetDuration(0.55); fade:SetSmoothing("IN_OUT")
    f.anim = anim
    return f
end
-- style: "pulse", "steady" or "off"; color: a PALETTE entry; size: reach in pixels.
function Kit.PaintGlow(icon, style, color, size, alpha)
    local f = glows[icon]
    if style == "off" or not color then
        if f then f.anim:Stop(); f:Hide() end
        return
    end
    if not f then
        f = MakeGlow(icon)
        if not f then return end
        glows[icon] = f
    end
    size, alpha = size or 5, alpha or 1
    local key = style .. ":" .. size .. ":" .. alpha .. ":" .. color[1] .. color[2] .. color[3]
    if f.key ~= key then
        f.key = key
        local p, piece = f.pieces, size * 18 / 16
        for i = 1, 8 do p[i]:ClearAllPoints(); p[i]:SetVertexColor(color[1], color[2], color[3], alpha) end
        p[1]:SetPoint("TOPLEFT", f, "TOPLEFT", -size, size); p[1]:SetSize(piece, piece)
        p[2]:SetPoint("TOPRIGHT", f, "TOPRIGHT", size, size); p[2]:SetSize(piece, piece)
        p[3]:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", -size, -size); p[3]:SetSize(piece, piece)
        p[4]:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", size, -size); p[4]:SetSize(piece, piece)
        p[5]:SetPoint("TOPLEFT", p[1], "TOPRIGHT"); p[5]:SetPoint("BOTTOMRIGHT", p[2], "BOTTOMLEFT")
        p[6]:SetPoint("TOPLEFT", p[3], "TOPRIGHT"); p[6]:SetPoint("BOTTOMRIGHT", p[4], "BOTTOMLEFT")
        p[7]:SetPoint("TOPLEFT", p[1], "BOTTOMLEFT"); p[7]:SetPoint("BOTTOMRIGHT", p[3], "TOPRIGHT")
        p[8]:SetPoint("TOPLEFT", p[2], "BOTTOMLEFT"); p[8]:SetPoint("BOTTOMRIGHT", p[4], "TOPRIGHT")
        if style == "pulse" then f.anim:Play() else f.anim:Stop(); f:SetAlpha(1) end
    elseif style == "pulse" and not f.anim:IsPlaying() then
        f.anim:Play()
    end
    f:Show()
end

------------------------------------------------------------------------------
-- Boxes: one AuraContainer with one or more filtered groups.
-- spec = {
--   groups = { { key = "raimkcc", filter = "HARMFUL|CROWD_CONTROL", max = 1,
--                candidate = { maxDuration = 16 } }, ... },   -- candidate: optional, game-side
--   size = 24,                                 -- icon size in pixels
--   glow = function(group) return style, color, size, alpha end,
--   decorate = function(button, box, group) end, -- optional extra pieces, made once per button
-- }
------------------------------------------------------------------------------
-- A fresh table each time: the container may keep the one it is given.
local function Layout(size)
    local s = Kit.SPACING
    return { elementWidth = size, elementHeight = size, elementSpacing = s, lineSpacing = s,
        elementSpacingX = s, elementSpacingY = s }
end
local function InitButton(box, button, group)
    pcall(button.SetSize, button, box.size, box.size)
    pcall(button.SetFlattensRenderLayers, button, true)
    local edge = button:CreateTexture(nil, "BACKGROUND", nil, 0)
    edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1); edge:SetColorTexture(0, 0, 0, 1)
    local icon = button:CreateTexture(nil, "BACKGROUND", nil, 1)
    icon:SetAllPoints(button); icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    pcall(button.SetIcon, button, icon)
    local cd = CreateFrame("Cooldown", nil, button, "CooldownFrameTemplate")
    cd:SetAllPoints(button); cd:SetDrawEdge(false); pcall(cd.SetDrawBling, cd, false)
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(false) end
    pcall(button.SetDurationCooldown, button, cd)
    box.buttons[#box.buttons + 1] = button
    box.groupOf[button] = group
    if box.spec.glow then pcall(Kit.PaintGlow, button, box.spec.glow(group)) end
    if box.spec.decorate then pcall(box.spec.decorate, button, box, group) end
end
-- Returns the box, or nil and a short reason. A filter the client doesn't know only skips
-- its own group.
function Kit.NewBox(spec)
    local ok, frame = pcall(CreateFrame, "AuraContainer", nil, UIParent, "CustomAuraContainerTemplate")
    if not ok or not frame then return nil, ok and "no frame" or tostring(frame):sub(1, 80) end
    frame:Hide()
    pcall(frame.EnableMouse, frame, false)
    local box = { frame = frame, spec = spec, buttons = {}, groupOf = setmetatable({}, { __mode = "k" }),
        groups = {}, skipped = {}, size = spec.size or 24 }
    for _, group in ipairs(spec.groups) do
        local opts = { maxFrameCount = group.max or 1, layout = Layout(box.size),
            initializeFrame = function(button) pcall(InitButton, box, button, group) end,
            candidateFilters = group.candidate }
        if AuraContainerSortMethod and AuraContainerSortMethod.AuraInstanceIDOnly then opts.sortMethod = AuraContainerSortMethod.AuraInstanceIDOnly end
        if AuraContainerSortDirection and AuraContainerSortDirection.Normal then opts.sortDirection = AuraContainerSortDirection.Normal end
        local added, err = pcall(frame.AddAuraGroup, frame, group.key, group.filter, opts)
        if added then box.groups[#box.groups + 1] = group.key
        else box.skipped[#box.skipped + 1] = group.key .. ": " .. (Secret(err) and "blocked" or tostring(err):sub(1, 80)) end
    end
    if #box.groups == 0 then return nil, box.skipped[1] or "no group" end
    return box
end
-- Where the icons start and which way they grow. point: the box's own corner.
function Kit.SetFlow(box, point, horizontal, vertical)
    local frame = box.frame
    if not (AnchorUtil and AnchorUtil.FlowLayoutAxis and AnchorUtil.FlowDirection) then return end
    pcall(frame.SetFlowLayoutAxis, frame, AnchorUtil.FlowLayoutAxis.Horizontal)
    pcall(frame.SetFlowLayoutAnchorPoint, frame, point)
    pcall(frame.SetFlowLayoutGrowthDirection, frame,
        horizontal == "left" and AnchorUtil.FlowDirection.Left or AnchorUtil.FlowDirection.Right,
        vertical == "up" and AnchorUtil.FlowDirection.Up or AnchorUtil.FlowDirection.Down)
end
-- New icon size, out of combat only. Returns true when done, "locked" in combat (try again
-- later) and false when the game refuses it (no point retrying).
function Kit.Resize(box, size)
    if box.size == size then return true end
    if Locked() then return "locked" end
    local frame = box.frame
    for _, key in ipairs(box.groups) do
        if not pcall(frame.SetAuraGroupLayout, frame, key, Layout(size)) then
            box.size = size -- the buttons below still follow; never retried every combat
            for _, button in ipairs(box.buttons) do pcall(button.SetSize, button, size, size) end
            return false
        end
    end
    box.size = size
    for _, button in ipairs(box.buttons) do pcall(button.SetSize, button, size, size) end
    return true
end
-- Settings changed: repaint the glow where the game still allows it.
function Kit.Restyle(box)
    if not box.spec.glow then return end
    for _, button in ipairs(box.buttons) do
        pcall(Kit.PaintGlow, button, box.spec.glow(box.groupOf[button]))
    end
end
-- Point the box at a unit. force: same token, maybe another person behind it.
function Kit.Bind(box, unit, force)
    local frame = box.frame
    if force or box.unit ~= unit then
        local shown = box.shown
        frame:Hide()
        pcall(frame.SetUnit, frame, "none")
        pcall(frame.SetUnit, frame, unit)
        box.unit, box.enabledFor = unit, nil
        if shown then Kit.Show(box) end
    end
end
function Kit.Show(box)
    local frame = box.frame
    box.shown = true
    frame:Show()
    if box.unit and box.enabledFor ~= box.unit then
        pcall(frame.SetEnabled, frame, false)
        pcall(frame.SetEnabled, frame, true)
        box.enabledFor = box.unit
    end
end
function Kit.Hide(box)
    box.shown = false
    box.frame:Hide()
end
-- Off duty: hidden and watching no unit, so the game does no work for it.
function Kit.Release(box)
    if box.unit == nil and not box.shown then return end
    Kit.Hide(box)
    pcall(box.frame.SetUnit, box.frame, "none")
    box.unit, box.enabledFor = nil, nil
end

------------------------------------------------------------------------------
-- Test icons: our own frames with a sample spell, a running timer and the glow,
-- for previewing outside combat (the containers cannot be fed fake auras).
------------------------------------------------------------------------------
function Kit.TestIcon(parent, iconName, label)
    local frame = CreateFrame("Frame", nil, parent)
    frame:SetFrameStrata("HIGH")
    frame:EnableMouse(false)
    local edge = frame:CreateTexture(nil, "BACKGROUND", nil, 0)
    edge:SetPoint("TOPLEFT", -1, 1); edge:SetPoint("BOTTOMRIGHT", 1, -1); edge:SetColorTexture(0, 0, 0, 1)
    local image = frame:CreateTexture(nil, "BACKGROUND", nil, 1)
    image:SetAllPoints(frame)
    image:SetTexture("Interface\\Icons\\" .. iconName); image:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    local cd = CreateFrame("Cooldown", nil, frame, "CooldownFrameTemplate")
    cd:SetAllPoints(frame); cd:SetDrawEdge(false); pcall(cd.SetDrawBling, cd, false)
    if cd.SetHideCountdownNumbers then cd:SetHideCountdownNumbers(false) end
    -- Restart when it runs out: driven by the cooldown's own event, nothing per frame.
    cd:SetScript("OnCooldownDone", function(self) if frame:IsShown() then self:SetCooldown(GetTime(), 8) end end)
    frame:SetScript("OnShow", function() cd:SetCooldown(GetTime(), 8) end)
    if label then
        local text = frame:CreateFontString(nil, "OVERLAY")
        text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE"); text:SetTextColor(1, 0.82, 0.4)
        text:SetPoint("BOTTOM", frame, "TOP", 0, 6)
        text:SetText(label)
        frame.label = text
    end
    frame.image, frame.cooldown = image, cd
    frame:Hide()
    return frame
end
