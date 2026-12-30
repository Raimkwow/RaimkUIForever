local R = RaimkUIForever
-- Bag bar and micro menu. Forever (camelot) builds BagsBar like an action bar:
-- one long BorderArt ("UI-HUD-ActionBar-Frame"), NineSlice dividers from
-- HorizontalDividersPool/VerticalDividersPool, and a per-bag button frame
-- ("ui-hud-actionbar-iconframe-bags"). Retail's BagBarExpandToggle is not loaded
-- (hideExpandToggle = true), so the collapse arrow here is our own button that
-- mirrors Retail's layout: backpack, arrow, then the bags.
-- Source: Blizzard_MainMenuBarBagButtons Shared/BagsBar.lua + Camelot/*.xml (70862).
local module, state = {}, R.NewState()
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\"
local ARROW_SIZE = 12
local art = {
    ["ui-hud-actionbar-frame"] = true, ["ui-hud-actionbar-iconframe-background"] = true,
    ["ui-hud-actionbar-frame-divider"] = true, ["ui-hud-actionbar-iconframe"] = true,
    ["ui-hud-actionbar-iconframe-small"] = true, ["ui-hud-actionbar-iconframe-bags"] = true,
    ["ui-hud-actionbar-iconframe-down"] = true, ["ui-hud-actionbar-iconframe-pushed"] = true,
    ["ui-hud-micromenu-buttonbg-up"] = true, ["ui-hud-micromenu-buttonbg-down"] = true,
}
local arrow, layoutHooked, dividerHooked
local function DB() return R.GetDB().hud end
-- Folded bags Blizzard must not bring back. Item targeting (Feed Pet, enchants, "use on an
-- item" spells) makes Blizzard set the bag buttons' alpha again, which showed the folded bags
-- darkened over the action bars. A hook puts them straight back to hidden.
local foldedButtons = {}
local alphaHooked = setmetatable({}, { __mode = "k" })
local restoring = false
local function KeepFolded(button)
    if alphaHooked[button] or not R.Safe(button) then return end
    alphaHooked[button] = pcall(hooksecurefunc, button, "SetAlpha", function(self, alpha)
        if restoring or not foldedButtons[self] or R.Secret(alpha) or alpha == 0 then return end
        if InCombatLockdown() then
            local ok, protected = pcall(self.IsProtected, self)
            if not ok or R.Secret(protected) or protected then return end
        end
        restoring = true
        pcall(self.SetAlpha, self, 0)
        restoring = false
    end)
end

local function ApplyRoot(root, hideButtons, hideArt)
    if not R.Safe(root) then return end
    if not hideButtons and not hideArt then return end
    R.WatchRoot(root, "hud")
    if hideButtons then state:Set(root, "alpha", 0) end
    R.Walk(root, function(object)
        if hideButtons and object.EnableMouse and type(R.Read(object, "IsMouseEnabled")) == "boolean" then
            state:Set(object, "mouse", false)
        end
        if hideArt then
            local atlas = R.Atlas(object)
            if atlas and art[atlas] then state:Set(object, "alpha", 0) end
        end
    end)
end

-- Bag buttons in Blizzard's own order (backpack first).
local function BagButtons()
    local manager, list = MainMenuBarBagManager, {}
    local buttons = R.Safe(manager) and rawget(manager, "allBagButtons")
    if type(buttons) == "table" then
        for _, button in ipairs(buttons) do if R.Safe(button) then list[#list + 1] = button end end
    end
    return list
end
local function Dividers()
    local list = {}
    if not R.Safe(BagsBar) then return list end
    for _, key in ipairs({ "HorizontalDividersPool", "VerticalDividersPool" }) do
        local pool = rawget(BagsBar, key)
        if type(pool) == "table" and type(pool.EnumerateActive) == "function" then
            pcall(function() for divider in pool:EnumerateActive() do list[#list + 1] = divider end end)
        end
    end
    return list
end

-- True when object is the backpack or sits inside it (its own frame and icon stay).
local function Inside(object, ancestor)
    if not ancestor then return false end
    for _ = 1, 12 do
        if object == ancestor then return true end
        object = R.Read(object, "GetParent")
        if not R.Safe(object) then return false end
    end
    return false
end

-- Collapse arrow -------------------------------------------------------------
local function Expanded() return not DB().bagsCollapsed end
local function ArrowRotation()
    -- Base texture points right. Expanded: point toward the backpack (collapse);
    -- collapsed: point toward where the bags appear (expand). Same rule as Retail.
    local horizontal = R.Read(BagsBar, "IsHorizontal") ~= false
    if horizontal then
        local left = R.Read(BagsBar, "IsDirectionLeft") ~= false
        if left then return Expanded() and 0 or math.pi end
        return Expanded() and math.pi or 0
    end
    local up = R.Read(BagsBar, "IsDirectionUp") == true
    if up then return Expanded() and (3 * math.pi / 2) or (math.pi / 2) end
    return Expanded() and (math.pi / 2) or (3 * math.pi / 2)
end
local function PaintArrow(hovered)
    if not arrow then return end
    local c = hovered and { 1, 0.86, 0.62 } or { 0.80, 0.52, 0.31 }
    arrow.texture:SetVertexColor(c[1], c[2], c[3], 1)
    pcall(arrow.texture.SetRotation, arrow.texture, ArrowRotation())
end
local function CreateArrow()
    if arrow or not R.Safe(BagsBar) then return arrow end
    local ok = pcall(function()
        arrow = CreateFrame("Button", nil, BagsBar)
        -- 1.2.0: FrameLevel is a secret aspect (SecretReturnsForAspect); arithmetic on a secret
        -- value errors, which left a half-made arrow behind.
        local level = R.Read(BagsBar, "GetFrameLevel")
        arrow:SetFrameLevel((type(level) == "number" and level or 0) + 5)
        arrow.texture = arrow:CreateTexture(nil, "ARTWORK")
        arrow.texture:SetPoint("CENTER")
        arrow.texture:SetSize(14, 14)
        arrow.texture:SetTexture(MEDIA .. "bag-arrow.tga")
        arrow:SetScript("OnEnter", function() PaintArrow(true) end)
        arrow:SetScript("OnLeave", function() PaintArrow(false) end)
        arrow:SetScript("OnClick", function()
            if R.MutationsLocked() then R.Print("Bags can be folded after combat."); return end
            DB().bagsCollapsed = not DB().bagsCollapsed
            R.ApplySection("hud")
            if R.RefreshOptions then R.RefreshOptions() end
        end)
    end)
    if not ok then arrow = nil end
    return arrow
end
-- Re-run Blizzard's own anchor chain with the arrow inserted after the backpack.
local function PlaceArrow()
    if not arrow or not DB().bagToggle or R.MutationsLocked() then return end
    -- Blizzard only re-anchors bags in BagsBar:Layout, whose hook clears `grown`.
    if arrow.grown and arrow:IsShown() then PaintArrow(false); return end
    local buttons = BagButtons()
    local backpack = buttons[1]
    if not R.Safe(backpack) or type(BagsBar.GetBagButtonAnchorPoints) ~= "function" then return end
    local ok, point, relativePoint, x, y = pcall(BagsBar.GetBagButtonAnchorPoints, BagsBar)
    if not ok or type(point) ~= "string" then return end
    local horizontal = R.Read(BagsBar, "IsHorizontal") ~= false
    local height = R.Read(backpack, horizontal and "GetHeight" or "GetWidth") or 45
    arrow:SetSize(horizontal and ARROW_SIZE or height, horizontal and height or ARROW_SIZE)
    arrow:ClearAllPoints()
    arrow:SetPoint(point, backpack, relativePoint, x, y)
    local previous = arrow
    for i = 2, #buttons do
        local button = buttons[i]
        if R.Read(button, "IsShown") == true then
            R.Write(button, "ClearAllPoints")
            R.Write(button, "SetPoint", point, previous, relativePoint, x, y)
            previous = button
        end
    end
    -- Grow the bar by the arrow so its art and Edit Mode bounds still cover every bag.
    local width, barHeight = R.Read(BagsBar, "GetSize")
    if type(width) == "number" and type(barHeight) == "number" then
        if horizontal then R.Write(BagsBar, "SetSize", width + ARROW_SIZE + (x or 0), barHeight)
        else R.Write(BagsBar, "SetSize", width, barHeight + ARROW_SIZE + math.abs(y or 0)) end
    end
    arrow.grown = true
    arrow:Show()
    PaintArrow(false)
end
local function HookLayout()
    if layoutHooked or not R.Safe(BagsBar) or type(BagsBar.Layout) ~= "function" then return end
    layoutHooked = pcall(hooksecurefunc, BagsBar, "Layout", function()
        if arrow then arrow.grown = nil end
        if DB().bagToggle then
            if R.MutationsLocked() then R.Defer("hud") else PlaceArrow() end
        end
    end)
end
local function HookDividers()
    if dividerHooked or not R.Safe(BagsBar) or type(BagsBar.UpdateDividers) ~= "function" then return end
    -- Dividers are pooled frames re-acquired on every bag layout change.
    dividerHooked = pcall(hooksecurefunc, BagsBar, "UpdateDividers", function()
        local db = DB()
        -- Only the bag bar (and the bag buttons' skin) needs redoing, not the whole UI.
        if db.cleanBagBar or db.hideBagArt or db.bagsCollapsed then R.ApplySection("hud") end
    end)
end

function module:Apply()
    if R.MutationsLocked() then R.Defer("hud"); return end
    local db = DB()
    state:Begin()
    ApplyRoot(BagsBar, db.hideBags, db.hideBagArt)
    ApplyRoot(MicroMenu, db.hideMicroMenu, db.hideMicroMenuArt)
    HookDividers()
    local hideDividers = db.cleanBagBar or db.hideBagArt
    -- Clean bar: drop the long frame and dividers, keep each bag's own button frame.
    if db.cleanBagBar and R.Safe(BagsBar) then
        local border = rawget(BagsBar, "BorderArt")
        if R.Safe(border) then state:Set(border, "alpha", 0) end
    end
    if hideDividers then
        for _, divider in ipairs(Dividers()) do state:Set(divider, "alpha", 0) end
    end
    -- Fold: every bag except the backpack is faded and click-through. The bar's own art
    -- (the long frame, slot backgrounds, dividers) belongs to BagsBar, not to the bags, so
    -- it stayed behind as empty frames: everything outside the backpack is faded too.
    local folded = db.bagToggle and db.bagsCollapsed
    local nowFolded = {}
    if folded then
        local buttons = BagButtons()
        for i = 2, #buttons do
            state:Set(buttons[i], "alpha", 0)
            state:Set(buttons[i], "mouse", false)
            KeepFolded(buttons[i])
            nowFolded[buttons[i]] = true
        end
        for _, divider in ipairs(Dividers()) do state:Set(divider, "alpha", 0) end
        local backpack = buttons[1]
        if R.Safe(BagsBar) then
            local border = rawget(BagsBar, "BorderArt")
            if R.Safe(border) then state:Set(border, "alpha", 0) end
            R.Walk(BagsBar, function(object)
                local atlas = R.Atlas(object)
                if atlas and art[atlas] and not Inside(object, backpack) then state:Set(object, "alpha", 0) end
            end)
        end
    end
    foldedButtons = nowFolded -- before Finish, so unfolding restores freely
    state:Finish()
    if db.bagToggle then
        HookLayout()
        if CreateArrow() then PlaceArrow() end
    elseif arrow and arrow:IsShown() then
        arrow:Hide()
        arrow.grown = nil
        -- Let Blizzard rebuild its own anchors and bar size.
        if R.Safe(BagsBar) and type(BagsBar.Layout) == "function" then pcall(BagsBar.Layout, BagsBar) end
    end
end
function module:OnLogin()
    for key, value in pairs(R.defaults.hud) do
        if type(value) == "boolean" then DB()[key] = DB()[key] == true end
    end
end
R.RegisterModule("hud", module)
