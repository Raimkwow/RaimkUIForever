local R = RaimkUIForever
local module = { records = {}, watched = {}, refreshHooks = {}, rootsWatched = {}, dirty = {}, rootCache = {}, pendingRoots = {}, count = 0, rootScans = 0 }
local roots = {
    actions = { "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft",
        "MultiBar5", "MultiBar6", "MultiBar7", "PetActionBar", "StanceBar", "BagsBar", "MicroMenu" },
    units = { "PlayerFrame", "TargetFrame", "FocusFrame", "PetFrame", "TargetFrameToT", "FocusFrameToT", "PartyFrame" },
    minimap = { "MinimapCluster", "MinimapBackdrop", "MinimapCompassTexture", "MinimapCompassTextureUnderlay" },
    castbars = { "PlayerCastingBarFrame", "PetCastingBarFrame", "TargetFrameSpellBar", "FocusFrameSpellBar" },
    panels = { "CharacterFrame", "PlayerSpellsFrame", "QuestFrame", "GossipFrame", "MerchantFrame", "ClassTrainerFrame",
        "FriendsFrame", "GameMenuFrame", "ContainerFrameCombinedBags", "BagItemSearchBox",
        "RaimkUIForeverBagWindow" }, -- the RaimkUI bag window darkens like Blizzard's bags (1.6.0)
    objectives = { "ObjectiveTrackerFrame" },
}
-- ContainerFrame.lua creates NUM_CONTAINER_FRAMES frames (bags + reagent + backpack).
local function ContainerCount() return tonumber(NUM_CONTAINER_FRAMES) or 13 end
-- 1.6.0: colours travel as plain numbers. Every tinted texture is read on each full apply, and a
-- table per read was most of what Dark Mode left for the game to clean up.
local function Near(r, g, b, r2, g2, b2)
    return math.abs(r - r2) <= 0.0001 and math.abs(g - g2) <= 0.0001 and math.abs(b - b2) <= 0.0001
end
local function Same(saved, r, g, b) return saved ~= nil and Near(saved[1], saved[2], saved[3], r, g, b) end
local function ReadColor(texture)
    local r, g, b, a = R.Read(texture, "GetVertexColor")
    if type(r) == "number" and type(g) == "number" and type(b) == "number" and type(a) == "number" then
        return r, g, b, a
    end
end
-- 1.6.0: the vertex alpha a texture keeps under our tint. Forever can fold a texture's own alpha
-- into the alpha GetVertexColor returns, so art another option has hidden (SetAlpha 0) reads 0;
-- written back, that 0 kept it invisible once both options were off. The read is trusted only
-- while the texture's own alpha is 1; otherwise Blizzard's usual 1 is kept.
local function VertexAlpha(texture, alpha)
    local own = R.Read(texture, "GetAlpha")
    if type(own) == "number" and own >= 0.999 and type(alpha) == "number" then return alpha end
    return 1
end
function module:Write(texture, method, ...)
    self.writing = true
    local ok = R.Write(texture, method, ...)
    self.writing = false
    return ok
end
function module:QueueTexture(texture)
    if not R.ready or not R.compatible then return end
    if R.UnitArtTextures and R.UnitArtTextures[texture] then return end
    local state = self.records[texture]
    local db, category = R.GetDB().appearance, self.watched[texture]
    -- Existing records still need restoration; inactive categories with no
    -- owned tint require neither atlas reads nor a deferred callback.
    if not state and (not db.enabled or not category or not db[category]) then return end
    local atlas = R.Atlas(texture)
    if not state and not (atlas and R.ArtAtlases[atlas]) then return end
    self.dirty[texture] = true
    if R.MutationsLocked() then R.Defer("appearance"); return end
    if self.queued then return end
    self.queued = true
    C_Timer.After(0, function()
        module.queued = false
        if not R.compatible then module.dirty = {}; return end
        if R.MutationsLocked() then R.Defer("appearance"); return end
        local dirty = module.dirty
        module.dirty = {}
        local db = R.GetDB().appearance
        for object in pairs(dirty) do
            module.incrementalChecks = (module.incrementalChecks or 0) + 1
            local category = module.watched[object]
            local atlas = R.Atlas(object)
            if R.UnitArtTextures and R.UnitArtTextures[object] then
                -- The Retail-style frames own these textures and their reversible tint.
            elseif db.enabled and category and db[category] and atlas and R.ArtAtlases[atlas] then
                module:Tint(object, 1 - db.intensity, category)
            else
                local state = module.records[object]
                if state and module:Restore(object, state) then module.records[object] = nil end
            end
        end
        module.count = 0
        for _ in pairs(module.records) do module.count = module.count + 1 end
    end)
end
-- Every watched texture gets one hook, SetAtlas: that is how a pooled or empty region becomes
-- Blizzard art. The colour/texture hooks go only on art we may tint. 1.3.0: before, all five
-- went on every texture of every watched root, action button icons included, and Blizzard
-- recolours those icons constantly in combat (range, mana, usable), so each recolour ran a hook
-- with several protected reads for an icon we never touch.
local LATE_HOOKS = { "SetTexture", "SetVertexColor", "SetDesaturation", "SetDesaturated" }
local artHooked = setmetatable({}, { __mode = "k" })
local function OnChange(texture, method)
    if module.writing or (R.UnitArtTextures and R.UnitArtTextures[texture]) then return end
    local state = module.records[texture]
    -- Preserve a new native color even if it happens to equal our current shade.
    if state and method == "SetVertexColor" then
        local r, g, b, a = ReadColor(texture)
        if r then state.rgb, state.alpha = { r, g, b }, VertexAlpha(texture, a); state.lastRGB = nil end
    elseif state and (method == "SetDesaturation" or method == "SetDesaturated") then
        local value = R.Read(texture, "GetDesaturation")
        if type(value) == "number" then state.desaturation = value; state.lastDesaturation = nil end
    end
    if state or (R.ready and R.GetDB().appearance.enabled) then module:QueueTexture(texture) end
end
-- One function per method, shared by every texture (the hook is handed the texture itself).
local lateHooks = {}
for _, method in ipairs(LATE_HOOKS) do lateHooks[method] = function(texture) OnChange(texture, method) end end
local function HookArt(texture)
    if artHooked[texture] or not hooksecurefunc then return end
    artHooked[texture] = true
    for _, method in ipairs(LATE_HOOKS) do
        if type(texture[method]) == "function" then
            pcall(hooksecurefunc, texture, method, lateHooks[method])
        end
    end
end
local function OnSetAtlas(texture)
    if not artHooked[texture] then
        local now = R.Atlas(texture)
        if now and R.ArtAtlases[now] then HookArt(texture) end
    end
    OnChange(texture, "SetAtlas")
end
-- atlas: the texture's current atlas when the caller already read it (saves a read).
function module:Watch(texture, category, atlas)
    local first = not self.watched[texture]
    self.watched[texture] = category
    if not hooksecurefunc then return end
    if first and type(texture.SetAtlas) == "function" then
        pcall(hooksecurefunc, texture, "SetAtlas", OnSetAtlas)
    end
    if not artHooked[texture] then
        if atlas == nil then atlas = R.Atlas(texture) end
        if (atlas and R.ArtAtlases[atlas]) or self.records[texture] then HookArt(texture) end
    end
end
function module:Tint(texture, shade, category)
    local cr, cg, cb, alpha = ReadColor(texture)
    local desaturation = R.Read(texture, "GetDesaturation")
    if not cr or type(desaturation) ~= "number" then return end
    local state = self.records[texture]
    if not state then
        state = { rgb = { cr, cg, cb }, alpha = VertexAlpha(texture, alpha), desaturation = desaturation }
        self.records[texture] = state
    else
        if state.lastRGB and not Same(state.lastRGB, cr, cg, cb) then state.rgb, state.alpha = { cr, cg, cb }, VertexAlpha(texture, alpha) end
        if state.lastDesaturation and math.abs(desaturation - state.lastDesaturation) > 0.0001 then
            state.desaturation = desaturation
        end
    end
    if self.touched then self.touched[texture] = true end
    self:Watch(texture, category)
    local r, g, b = R.DarkModeRGB(shade)
    if Near(cr, cg, cb, r, g, b) or self:Write(texture, "SetVertexColor", r, g, b, state.alpha or 1) then
        local nr, ng, nb = ReadColor(texture)
        if not nr then state.lastRGB = nil
        elseif not Same(state.lastRGB, nr, ng, nb) then state.lastRGB = { nr, ng, nb } end
    end
    if desaturation == 1 or self:Write(texture, "SetDesaturation", 1) then
        state.lastDesaturation = R.Read(texture, "GetDesaturation")
    end
    self.count = self.count + 1
end
function module:ScanRoot(root, category, force)
    if not R.Safe(root) then return end
    self:WatchRoot(root, category)
    local children, regions = R.Read(root, "GetNumChildren"), R.Read(root, "GetNumRegions")
    local cache = self.rootCache[root]
    if cache and not force and cache.children == children and cache.regions == regions then return end
    self.rootCache[root] = {children = children, regions = regions}
    self.rootScans = self.rootScans + 1
    R.Walk(root, function(object)
        if R.Read(object, "GetObjectType") ~= "Texture" then return end
        if R.UnitArtTextures and R.UnitArtTextures[object] then return end
        local atlas = R.Atlas(object)
        local group = atlas and atlas:match("^ui%-castingbar%-") and "castbars" or category
        -- Watch future atlas changes on pooled regions, including currently empty slots.
        self:Watch(object, group, atlas or false)
        if atlas and R.ArtAtlases[atlas] and R.GetDB().appearance[group] then self:QueueTexture(object) end
    end)
end
function module:QueueRoot(root, category, force)
    if not R.ready or not R.compatible or not R.Safe(root) then return end
    local db = R.GetDB().appearance
    if not db.enabled or not db[category] then return end
    local prior = self.pendingRoots[root]
    self.pendingRoots[root] = {category = category, force = force or (prior and prior.force)}
    if R.MutationsLocked() then R.Defer("appearance"); return end
    if self.rootsQueued then return end
    self.rootsQueued = true
    C_Timer.After(0, function()
        self.rootsQueued = false
        if R.MutationsLocked() then R.Defer("appearance"); return end
        local pending = self.pendingRoots; self.pendingRoots = {}
        for object, request in pairs(pending) do
            local settings = R.GetDB().appearance
            if settings.enabled and settings[request.category] then self:ScanRoot(object, request.category, request.force) end
        end
    end)
end
-- Action bar roots after a stance/page/vehicle change: only roots whose contents changed
-- are walked again (ScanRoot's cache); known textures update through their own hooks.
function module:QueueActions()
    for _, name in ipairs(roots.actions) do self:QueueRoot(_G[name], "actions") end
end
function module:QueueBags()
    local settings = R.GetDB().appearance
    if not settings.enabled or not settings.panels then return end
    if R.Read(ContainerFrameCombinedBags, "IsShown") then self:QueueRoot(ContainerFrameCombinedBags, "panels") end
    for i = 1, ContainerCount() do
        local root = _G["ContainerFrame" .. i]
        if R.Read(root, "IsShown") then self:QueueRoot(root, "panels") end
    end
end
function module:WatchRoot(root, category)
    if self.rootsWatched[root] or not root.HookScript then return end
    local ok = pcall(root.HookScript, root, "OnShow", function()
        -- Known unit textures update through their own hooks; no all-unit sweep on Show.
        if category ~= "units" and category ~= "castbars" then module:QueueRoot(root, category) end
    end)
    if ok then self.rootsWatched[root] = true end
end
function module:Restore(texture, state)
    local r, g, b = ReadColor(texture)
    local desaturation = R.Read(texture, "GetDesaturation")
    if not r or type(desaturation) ~= "number" then return false end
    local colorDone = not state.lastRGB or not Same(state.lastRGB, r, g, b)
    if not colorDone then
        colorDone = self:Write(texture, "SetVertexColor", state.rgb[1], state.rgb[2], state.rgb[3], state.alpha or 1)
        if colorDone then state.lastRGB = nil end
    end
    local desaturationDone = not state.lastDesaturation or math.abs(desaturation - state.lastDesaturation) > 0.0001
    if not desaturationDone then
        desaturationDone = self:Write(texture, "SetDesaturation", state.desaturation)
        if desaturationDone then state.lastDesaturation = nil end
    end
    return colorDone and desaturationDone
end
function module:WatchPanelRefresh(object, method)
    if not R.Safe(object) or type(object[method]) ~= "function" or not hooksecurefunc then return end
    self.refreshHooks[object] = self.refreshHooks[object] or {}
    if self.refreshHooks[object][method] then return end
    local ok = pcall(hooksecurefunc, object, method, function()
        local db = R.GetDB().appearance
        if db.enabled and db.panels then module:QueueRoot(object, "panels", method == "OnViewInitializedFrame") end
    end)
    if ok then self.refreshHooks[object][method] = true end
end
-- Combat-only recovery consumes the dirty queues. A normal apply still discovers roots and
-- recolors every enabled category after settings changes.
function module:Resume()
    if R.MutationsLocked() then R.Defer("appearance"); return end
    local roots, textures = self.pendingRoots, self.dirty
    self.pendingRoots, self.dirty = {}, {}
    for root, request in pairs(roots) do self:QueueRoot(root, request.category, request.force) end
    for texture in pairs(textures) do self:QueueTexture(texture) end
end
function module:Apply()
    if R.MutationsLocked() then R.Defer("appearance"); return end
    if R.combatResume then return self:Resume() end
    self.fullScans = (self.fullScans or 0) + 1
    local pending = self.pendingRoots; self.pendingRoots = {}
    self.touched, self.count = {}, 0
    local db = R.GetDB().appearance
    if db.enabled then
        for category, names in pairs(roots) do
            if db[category] then for _, name in ipairs(names) do self:ScanRoot(_G[name], category) end end
        end
        if db.panels then
            self:WatchPanelRefresh(CharacterFrame, "RefreshDisplay")
            for _, name in ipairs({"CharacterStatsPaneScrollBox", "CharacterStatsPanePetScrollBox"}) do
                local pane = _G[name]
                if R.Safe(pane) then self:WatchPanelRefresh(pane.ScrollBox, "OnViewInitializedFrame") end
            end
            self:WatchPanelRefresh(ContainerFrameCombinedBags, "UpdateItems")
            for i = 1, ContainerCount() do
                local root = _G["ContainerFrame" .. i]
                self:ScanRoot(root, "panels"); self:WatchPanelRefresh(root, "UpdateItems")
            end
            for i = 1, 10 do
                self:ScanRoot(_G["ChatFrame" .. i], "panels"); self:ScanRoot(_G["ChatFrame" .. i .. "Tab"], "panels")
            end
        end
        for root, request in pairs(pending) do
            if db[request.category] then self:ScanRoot(root, request.category, request.force) end
        end
        for texture, category in pairs(self.watched) do
            if not (R.UnitArtTextures and R.UnitArtTextures[texture]) and db[category] then
                local atlas = R.Atlas(texture)
                if atlas and R.ArtAtlases[atlas] then self:Tint(texture, 1 - db.intensity, category) end
            end
        end
    end
    for texture, state in pairs(self.records) do
        if not self.touched[texture] and self:Restore(texture, state) then self.records[texture] = nil end
    end
    self.touched = nil
end
R.RegisterModule("appearance", module)
