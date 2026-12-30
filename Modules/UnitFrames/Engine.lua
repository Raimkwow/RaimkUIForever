-- Unit frames, part 6 of 7: the engine. Discovers the frames, applies, restores and
-- re-asserts every part in combat with the reversible states of Layout.lua.
local R = RaimkUIForever
local UF = R.UF
local module, art = UF.module, R.UnitFrameArt
local Locked, entries = UF.Locked, UF.entries
local Path, Resolve, Vehicle, Enabled, Conflict, Hook, ArtKey, IsArtAtlas =
    UF.Path, UF.Resolve, UF.Vehicle, UF.Enabled, UF.Conflict, UF.Hook, UF.ArtKey, UF.IsArtAtlas
local PlayerText, PlayerBars, PetBars, ToTBars, TargetText, TargetBars, TargetArt =
    UF.PlayerText, UF.PlayerBars, UF.PetBars, UF.ToTBars, UF.TargetText, UF.TargetBars, UF.TargetArt
local Release, Retail, Watch, WatchAll, RetailArtShown = UF.Release, UF.Retail, UF.Watch, UF.WatchAll, UF.RetailArtShown
local SetSuppressed, ThreatSplit = UF.SetSuppressed, UF.ThreatSplit
local PlayerLevelColor, WhiteShield, NativeFill, ManaFill, BossOrnament, TintedHealth, DirectionPlan =
    UF.PlayerLevelColor, UF.WhiteShield, UF.NativeFill, UF.ManaFill, UF.BossOrnament, UF.TintedHealth, UF.DirectionPlan
-- Options that only hide a piece (alpha 0, restored when the option is off). A new hide
-- option is one more row: {piece of the frame, when it is hidden}.
local HIDE = {
    { function(r) return Path(r.root, "TargetFrameContent", "TargetFrameContentContextual", "NumericalThreat") end,
        function(key, db) return key == "target" and db.hideTargetThreat end },
    { function(r) return r.name end,
        function(key, db) return (key == "player" and db.hidePlayerName) or (key == "target" and db.hideTargetName)
            or (key ~= "player" and key ~= "target" and not db.showNames) end },
    { function(r) return r.level end, function(_, db) return not db.showLevels end },
}
local function Restore(record)
    -- Before the alpha restore below, so the hooks let it through.
    for region in pairs(record.suppressedRegions or {}) do SetSuppressed(record, region, false) end
    ThreatSplit(record, nil, false)
    record.active, record.visible = false, false
    if record.classColor then record.classColor:Restore() end
    if record.stripColor then record.stripColor:Restore() end
    record.levelColor:Restore(); record.shield:Restore()
    record.bars:Restore(); record.text:Restore(); record.power:Restore(); record.direction:Restore(); record.glow:Restore()
    -- Art offset back to native (outline, portrait, boss wings).
    if record.art then record.art:Restore() end
    if record.artShift then record.artShift = false; BossOrnament(record, false) end
    if record.manaFill then record.manaFillOn = false; pcall(record.manaFill.Hide, record.manaFill); NativeFill(record, nil) end
    record.neutralHealth = false
    for _, asset in pairs(record.assets) do Release(asset) end
    record.alpha:Begin(); record.alpha:Finish()
end
local function HookTarget(record)
    Hook(record.root, "UpdateHealthBarVisuals", function(_, classification)
        if module.writing then return end
        local owner = module.units[record.key]
        if not owner or owner.root ~= record.root then return end
        local record = owner
        record.classification = not R.Secret(classification) and type(classification) == "string" and classification or nil
        record.classificationRestricted = R.Secret(classification)
        -- Native has finished resetting its health layout. Apply in this same
        -- call, as the Retail style does, before a native-layout frame is rendered.
        if R.ready and R.compatible and not module.loginPending and Enabled(record.key) and not Locked() then
            module.dirty[record.key] = nil
            module:Run({[record.key] = true})
        else
            -- In combat Blizzard has just put the native bar/glow geometry back; re-write
            -- ours now (minus mobs and restricted classifications keep native bars).
            if R.ready and R.compatible and Enabled(record.key) then
                module:CombatReassert(record, true) -- Bars plan = masks only
            end
            module:QueueRefresh(record.key)
        end
    end)
    -- Blizzard puts the boss wings back after our UpdateHealthBarVisuals hook.
    Hook(record.root, "CheckClassification", function()
        local owner = module.units[record.key]
        if owner and owner.root == record.root and owner.active and owner.artShift then BossOrnament(owner, true) end
    end)
    Hook(record.root, "CheckFaction", function()
        local owner = module.units[record.key]
        if not module.writing and owner and owner.root == record.root then module:QueueRefresh(owner.key) end
    end)
end
local function HookPlayer()
    for _, name in ipairs({"PlayerFrame_ToPlayerArt", "PlayerFrame_UpdateLevel", "PlayerFrame_UpdatePlayerNameTextAnchor",
        "PlayerFrame_UpdateHealthBarVisuals", "PlayerFrame_UpdateManaBarVisuals", "PlayerFrame_ToVehicleArt"}) do
        if not module.globalHooks[name] and type(_G[name]) == "function" then
            local ok = pcall(hooksecurefunc, name, function() if not module.writing then module:QueueRefresh("player") end end)
            if ok then module.globalHooks[name] = true end
        end
    end
end
function module:Discover()
    local roots, resolved = {}, {}
    for _, entry in ipairs(entries) do
        local key, root = entry[1], _G[entry[2]]
        if key == "targettarget" then root = Path(TargetFrame, "totFrame") or root
        elseif key == "focustarget" then root = Path(FocusFrame, "totFrame") or root end
        if R.Safe(root) then roots[root], resolved[key] = true, root end
    end
    for _, entry in ipairs(entries) do
        local key, root = entry[1], resolved[entry[1]]
        local old = self.units[key]
        if old and old.root ~= root then Restore(old); self.units[key] = nil end
        if root and not self.units[key] then
            local record = {key = key, root = root, assets = {}, bars = R.NewLayoutState(), text = R.NewLayoutState(),
                power = R.NewLayoutState(), direction = R.NewLayoutState(), glow = R.NewLayoutState(), art = R.NewLayoutState(),
                levelColor = R.NewLayoutState(), shield = R.NewLayoutState(), alpha = R.NewState()}
            self.units[key] = record
            WatchAll(record, root, roots)
            if key == "target" or key == "focus" then HookTarget(record) end
            if key == "player" then HookPlayer() end
        end
    end
end
-- A deferral caused by reads the client refused (not a missing feature or a setting), on a
-- piece the frame cannot look right without: bars, art, textures. Text is left out: in
-- dungeons the client keeps enemy name widths secret all the time, and the frame was always
-- styled fine without moving the name.
local function Blocked(deferred)
    for _, reason in ipairs(deferred) do
        -- Text and single textures are left out: a hidden enemy name (dungeons) or one fill the
        -- client will not let us read (the mana fill right after dying) leaves the frame fine.
        -- (Merged from the 21:38 edit of 13-nov; since 1.2.0 both rarely fail anyway.)
        local part = reason:match("^(%a+):")
        if part ~= "Text" and part ~= "Texture" and (reason:find("Cannot snapshot", 1, true) or reason:find("restricted", 1, true)) then
            return true
        end
    end
    return false
end
function module:ApplyUnit(record)
    local key = record.key
    if self.conflict or not Enabled(key) then
        Restore(record); self.status[key] = self.conflict and "Conflict with another Retail-style unit frame addon: disable it" or "Disabled in settings"; return
    end
    local r, reason = Resolve(key, record.root)
    if not r or Vehicle(r) then Restore(record); self.status[key] = reason or "Native vehicle style"; return end
    -- 1.2.0: a texture whose atlas was hidden when it was first seen (a /reload inside a
    -- dungeon) had no atlas until Blizzard happened to set it again, so the frame stayed
    -- native for good. Read it again now, only while it is not ours and only if public.
    for region, asset in pairs(record.assets) do
        if asset.atlas == nil and not asset.applied then
            local atlas = R.Read(region, "GetAtlas")
            if type(atlas) == "string" and atlas ~= "" then asset.atlas = atlas end
        end
    end
    -- While the outline's atlas is still unknown the frame can only stay Blizzard's; keep
    -- retrying (slowly, out of combat) so it styles itself as soon as the game shows it.
    local outline = Path(r.container, "FrameTexture")
    -- 1.2.1: only when GetAtlas really returns a secret. An outline with no atlas (nil) or
    -- drawn from a file is not "hidden", and must not keep the unit waiting for good.
    local hiddenOutline = false
    if outline and record.assets[outline] and record.assets[outline].atlas == nil
        and type(outline.GetAtlas) == "function" then
        local okAtlas, value = pcall(outline.GetAtlas, outline)
        hiddenOutline = okAtlas and R.Secret(value) and true or false
    end
    -- Initial classification is read only when public. HookTarget updates it after native resets.
    local classification = record.classification
    if not r.small and not r.player and type(UnitClassification) == "function" then
        local ok, value = pcall(UnitClassification, key)
        if ok and not R.Secret(value) then classification = value; record.classificationRestricted = false
        else classification = nil; record.classificationRestricted = true end
    end
    -- Target/focus bars are always native now; whether the art moves to them
    -- follows the outline actually shown (Retail-style art => shift; native minus art => none).
    -- This also covers restricted classifications, whose bars were left unstyled before.
    local retailArt = not r.small and not r.player and RetailArtShown(record, r.container)
    local textPlan = r.small and {} or (r.player and PlayerText(r) or TargetText(r))
    local nativeBars = not r.player and not r.small and not retailArt
    local barsPlan = key == "pet" and PetBars(r) or r.small and ToTBars(r) or (r.player and PlayerBars(r) or (not nativeBars and TargetBars(r) or {}))
    -- deferred: what a later pass can still fix (retried); notes: permanent facts, shown only.
    local deferred, notes = {}, {}
    -- Counts as restricted: Blocked() below keeps the whole unit Blizzard's (coherent) meanwhile.
    if hiddenOutline then deferred[1] = "Art: frame art atlas restricted for now" end
    local function ApplyPart(label, state, plan, restore)
        local ok, detail
        if restore then ok = state:Restore() else ok, detail = state:Set(plan) end
        if not ok then deferred[#deferred + 1] = label .. ": " .. (detail or "restore pending") end
        return ok
    end
    -- Text is applied separately from its classification/bar hook. A secret
    -- name width must not prevent public health geometry or artwork updates.
    ApplyPart("Text", record.text, textPlan)
    -- No target mana geometry any more; restore anything an older plan set.
    if not r.small and not r.player then ApplyPart("Power", record.power, nil, true) end
    -- The bars plan only holds masks (textures), so a restricted
    -- classification no longer has to defer it.
    ApplyPart("Health", record.bars, barsPlan, nativeBars)
    if not r.small and not r.player then
        if ApplyPart("Art", record.art, TargetArt(r, retailArt)) and (record.artShift or false) ~= retailArt then
            record.artShift = retailArt; BossOrnament(record, retailArt)
        end
        ManaFill(record, r, record.artShift)
    end
    record.active, record.visible, record.assetError, record.tintNote = true, true, nil, nil
    record.alpha:Begin()
    record.alpha:Set(r.circle, "alpha", 0)
    local db = R.GetDB().frames
    if not r.small and not r.player then
        local flash, base = Path(r.container, "Flash"), Path(r.container, "FrameTexture")
        local baseAsset = base and record.assets[base]
        local trim = db.hideNameBackground and not db.hideTargetGlow and baseAsset
            and ArtKey(baseAsset.atlas) == "ui-hud-unitframe-target-portraiton"
        -- The Flash anchor (Retail-style/XML CENTER 0,2, moved with the outline) is in
        -- TargetArt; record.glow only restores what older builds set.
        ApplyPart("Threat glow", record.glow, nil, true)
        local split = ThreatSplit(record, flash, trim)
        -- Without the split (unusual frame art, or it could not be built) the whole glow is
        -- cleared, so "Hide name background" never shows the red band.
        local clear = db.hideNameBackground and not db.hideTargetGlow
        if clear and not (trim and split) then
            notes[#notes + 1] = "Threat glow split unavailable: target glow cleared instead"
        end
        if (record.threatMaskFailed or false) ~= clear then
            record.threatMaskFailed = clear
            -- Already inside a writing pass: re-texture the Flash directly.
            local flashAsset = flash and record.assets[flash]
            if flashAsset and IsArtAtlas(flashAsset.atlas) then pcall(Retail, flashAsset, true) end
        end
        -- Blizzard re-sets the Flash atlas on every target change (CheckClassification,
        -- even in combat, when we may not re-texture). Alpha survives SetAtlas, so the
        -- native glow stays invisible; our split pieces have their own alpha.
        record.suppressFlash = (clear or db.hideTargetGlow) and true or false
        -- Save the native alpha before suppressing; SetSuppressed writes 0 at
        -- once, and the state then kept 0 as "native", so the glow never came back.
        if record.suppressFlash and R.Safe(flash) then record.alpha:Set(flash, "alpha", 0) end
        SetSuppressed(record, flash, record.suppressFlash)
    end
    if key == "target" and db.reverseTargetHealth then
        local plan = DirectionPlan(r)
        if plan then ApplyPart("Health/resource direction", record.direction, plan)
        else notes[#notes + 1] = "Health/resource direction: native API unavailable" end
    else ApplyPart("Health/resource direction", record.direction, nil, true) end
    for _, rule in ipairs(HIDE) do
        if rule[2](key, db) then
            local region = rule[1](r)
            if R.Safe(region) then record.alpha:Set(region, "alpha", 0) end
        end
    end
    local hideStrip = db.hideNameBackground and not r.small and not r.player
    record.suppressStrip, record.stripRegion = hideStrip and true or false, r.strip
    -- Native alpha saved before suppressing (same fix as the Flash above).
    if hideStrip then record.alpha:Set(r.strip, "alpha", 0) end
    if not r.player then SetSuppressed(record, r.strip, hideStrip) end
    record.alpha:Finish()
    -- Explicit Retail-style mask choices are needed when enabling after native special-resource art.
    if r.player then
        for _, pair in ipairs({{Path(r.health, "HealthBarMask"), "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health-Mask"},
            {Path(r.mana, "ManaBarMask"), "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Mask"},
            {r.portraitMask, "UI-HUD-UnitFrame-Player-Portrait-Mask"}}) do
            local asset = Watch(record, pair[1]); if asset then asset.atlas = pair[2] end
        end
        PlayerLevelColor(record, r)
    end
    -- Colour first, so the health fill below is chosen for it (neutral or green).
    if not record.classColor then record.classColor = R.NewClassColorState(r.bar, key == "pet" and "player" or key, Locked) end
    record.classColor.onChange = record.classColor.onChange or function() module:UpdateNeutral(key) end
    record.classColor:Apply(key == "pet" and db.petClassColor or key ~= "pet" and db.classColor,
        key ~= "player" and key ~= "pet")
    record.neutralHealth = TintedHealth(record)
    for _, asset in pairs(record.assets) do Retail(asset) end
    if record.assetError then
        local failure = record.assetError
        deferred[#deferred + 1] = "Texture: " .. failure
    end
    if not r.small and not r.player and R.Safe(r.strip) then
        if not record.stripColor then record.stripColor = R.NewClassColorState(r.strip, key, Locked, true) end
        record.stripColor:Apply(true)
    end
    if not r.small then WhiteShield(record) end
    -- Reads blocked by the client (after a loading screen, or inside places like the Deeprun
    -- Tram) leave only some pieces applied: the frame looked broken. Then the whole unit goes
    -- back to Blizzard's native look, coherent, and the retries restyle it once reads work.
    if Blocked(deferred) then
        Restore(record)
        -- Restore puts the layout back but not our textures (art, fills, masks): those stayed,
        -- drawn at native positions, which was the broken elite target in dungeons. Release them
        -- too, so the frame is wholly Blizzard's until the retry styles it again.
        for _, asset in pairs(record.assets) do pcall(Release, asset) end
        self.status[key] = "Native for now (the game is hiding some values; blocked reads); retrying: " .. table.concat(deferred, "; ")
        self.pendingUnits[key] = self.status[key]
        self.layoutPasses = self.layoutPasses + 1
        return
    end
    UF.SetStatus(record, deferred, nativeBars, notes)
    self.layoutPasses = self.layoutPasses + 1
end
function module:Run(dirty)
    if not R.ready or not R.compatible then return end
    if Locked() then R.Defer("frames"); return end
    self.writing = true
    for key in pairs(dirty) do
        self.pendingUnits[key] = nil
        if self.units[key] then
            local ok, err = pcall(self.ApplyUnit, self, self.units[key])
            if not ok then
                -- A failure on one unit must not strip every active unit's art.
                R.Defer("frames")
                self.pendingUnits[key] = "Update deferred; see diagnostic error"
                self.status[key] = self.pendingUnits[key]
                R.WarnOnce("frames:" .. key, "Unit frame update failed (" .. key .. "): "
                    .. (not R.Secret(err) and type(err) == "string" and err:sub(1, 250) or "restricted operation"))
            end
        end
    end
    self.active = 0
    for _, record in pairs(self.units) do if record.active then self.active = self.active + 1 end end
    self.writing = false
    self:RetryDeferred()
end
-- Right after a loading screen (hearthstone, portal, instance) the client can keep some
-- frame reads restricted for a moment outside combat. A unit that had to wait then stayed
-- half-styled until the next combat ended. A few spaced retries (about 15 s in all, no
-- polling) finish it; a new world entry or settings change starts the count again.
-- Quick tries first; then, while a unit still waits on blocked reads (a long loading area
-- such as the Deeprun Tram), one try every SLOW seconds out of combat until it works.
-- 1.4.1: the slow tries stop after about 3 minutes (SLOW_MAX). A target change still restyles
-- the unit on its own, and the next loading screen or settings change starts the tries again.
local RETRY, SLOW, SLOW_MAX = { 0.5, 1, 2, 4, 8 }, 10, 18
local function WaitingOnReads(pending)
    for _, reason in pairs(pending) do
        if type(reason) == "string" and reason:find("blocked reads", 1, true) then return true end
    end
    return false
end
function module:RetryDeferred()
    if self.retryQueued then return end
    if not next(self.pendingUnits) then self.retryStep, self.slowTries = 0, 0; return end
    if Locked() then R.Defer("frames"); return end -- the end of combat resumes it
    local step = (self.retryStep or 0) + 1
    local delay = RETRY[step]
    if not delay then
        if not WaitingOnReads(self.pendingUnits) then return end
        self.slowTries = (self.slowTries or 0) + 1
        if self.slowTries > SLOW_MAX then return end
        delay, step = SLOW, #RETRY
    end
    self.retryStep, self.retryQueued = step, true
    C_Timer.After(delay, function()
        self.retryQueued = false
        if not next(self.pendingUnits) then return end
        -- Combat started while a unit waited: without this nothing tried again when it ended.
        if Locked() then R.Defer("frames"); return end
        self.retrying = true
        local ok = pcall(self.Apply, self)
        self.retrying = false
        if not ok then self.writing = false end
    end)
end
-- All or nothing: the bar container, bars, masks and frame art only line up together.
-- In combat anything anchored to the (protected) unit frame can itself count as
-- protected; writing only the pieces we may would leave the health bar half-moved,
-- so if any piece is protected none is written and the frame keeps
-- Blizzard's native layout until combat ends.
function module:CombatReassert(record, bars)
    if not record.active or self.writing then return end
    -- Record.direction (fill style on the protected bars) is left out: Blizzard's
    -- UpdateHealthBarVisuals never resets it (Camelot/TargetFrame.lua:71-87), so there is
    -- nothing to re-write and it must not make the whole reassert skip.
    local states = { record.text, record.power, record.glow }
    -- The moved outline/portrait (textures). Only while the Retail-style art is shown;
    -- a switch to the native minus art in combat keeps native until combat ends.
    if record.art then
        -- The outline can change in combat (minus <-> normal mob). Its pieces are all
        -- textures, so the matching plan is written now; Set refuses (no write) if a
        -- position cannot be read in combat, and the old plan is re-applied instead.
        local retailArt = RetailArtShown(record, Path(record.root, "TargetFrameContainer"))
        if retailArt ~= (record.artShift or false) then
            local r = Resolve(record.key, record.root)
            self.writing = true
            local ok, valid = pcall(record.art.Set, record.art, r and TargetArt(r, retailArt) or {})
            self.writing = false
            if r and ok and valid then record.artShift = retailArt; BossOrnament(record, retailArt); ManaFill(record, r, retailArt) end
        end
        states[#states + 1] = record.art
    end
    if bars then states[#states + 1] = record.bars end
    for _, asset in pairs(record.assets) do
        if asset.applied and asset.layout then states[#states + 1] = asset.layout end
    end
    local protected = 0
    for _, state in ipairs(states) do
        local ok, count = pcall(state.ProtectedCount, state)
        protected = protected + (ok and count or 1)
    end
    if protected > 0 then
        record.combatReassert = "skipped (" .. protected .. " protected in combat): native layout until combat ends"
        return
    end
    self.writing = true -- our own writes must not re-enter the SetAtlas/Show hooks
    local written = 0
    for _, state in ipairs(states) do
        local ok, count = pcall(state.Reassert, state)
        if ok then written = written + count end
    end
    self.writing = false
    record.combatReassert = "re-applied " .. written .. " values in combat"
end
function module:Schedule()
    if self.queued then return end
    if Locked() then R.Defer("frames"); return end
    self.queued = true
    C_Timer.After(0, function()
        self.queued = false
        if Locked() then R.Defer("frames"); return end
        local dirty, assets = self.dirty, self.dirtyAssets or {}
        self.dirty, self.dirtyAssets = {}, {}
        self:Run(dirty)
        self.writing = true
        for asset in pairs(assets) do
            if not dirty[asset.owner.key] then
                asset.owner.assetError = nil
                local ok, _, reason = pcall(Retail, asset)
                if not ok or asset.owner.assetError then
                    R.Defer("frames")
                    self.pendingUnits[asset.owner.key] = "Texture deferred: " .. (asset.owner.assetError or "setter failed")
                    self.status[asset.owner.key] = self.pendingUnits[asset.owner.key]
                end
            end
        end
        self.writing = false
        self.active = 0
        for _, record in pairs(self.units) do if record.active then self.active = self.active + 1 end end
    end)
end
function module:QueueAsset(asset)
    if self.writing or not R.ready or not R.compatible then return end
    -- Unknown decorative atlases are owned by Blizzard (elite dragon, quest icons).
    -- Leave them alone; a secret atlas must never select a replacement.
    if not IsArtAtlas(asset.atlas) then return end
    self.writing = true
    local ok, applied, reason = pcall(Retail, asset, true)
    self.writing = false
    if not ok then
        -- On failure pcall's second value is the error, not "applied".
        reason = not R.Secret(applied) and type(applied) == "string" and applied:sub(1, 200) or nil
        applied = false
    end
    if Locked() or not ok or not applied then
        R.Defer("frames")
        self.pendingUnits[asset.owner.key] = (not ok or not applied)
            and ("Texture deferred: " .. (reason or "operation rejected"))
            or "Layout/tint pending combat; public texture updates active"
    end
    self.dirtyAssets = self.dirtyAssets or {}; self.dirtyAssets[asset] = true
    if not Locked() then self:Schedule() end
end
-- Swap the health fill (neutral <-> green) when the tint appears or goes,
-- also in combat (texture only).
function module:UpdateNeutral(key)
    local record = self.units[key]
    if not record or not record.active then return end
    local tinted = TintedHealth(record)
    if tinted == (record.neutralHealth or false) then return end
    record.neutralHealth = tinted
    local was = self.writing
    self.writing = true
    for _, asset in pairs(record.assets) do
        local atlas = ArtKey(asset.atlas)
        if atlas and art.neutral and art.neutral[atlas] then pcall(Retail, asset, true) end
    end
    self.writing = was
end
local function RefreshColors(record)
    if record and record.active then
        if record.classColor then record.classColor:Refresh() end
        if record.stripColor then record.stripColor:Refresh() end
        module:UpdateNeutral(record.key)
    end
end
function module:RefreshColors(key)
    if not R.ready or not R.compatible or not R.GetDB().frames.enabled then return end
    if key then RefreshColors(self.units[key])
    else for _, record in pairs(self.units) do RefreshColors(record) end end
end
function module:QueueRefresh(key)
    if self.writing or not R.ready or not R.compatible or not R.GetDB().frames.enabled then return end
    if key then self.dirty[key] = true else for unit in pairs(self.units) do self.dirty[unit] = true end end
    -- Native target health has lockColor=true and may not call its color setter
    -- when switching units. Clear stale class RGB/desaturation on unit events,
    -- including combat; only the layout below needs to wait for combat to end.
    self:RefreshColors(key)
    if Locked() then
        for unit in pairs(self.dirty) do
            self.pendingUnits[unit] = self.pendingUnits[unit] or "Layout refresh pending combat/restrictions"
        end
    end
    self:Schedule()
end
function module:Apply()
    if not R.ready or not R.compatible then return end
    if self.loginPending then return end
    if not self.retrying then self.retryStep, self.slowTries = 0, 0 end
    if Locked() then R.Defer("frames"); self.blocked = "Waiting for combat/restrictions to end"; return end
    self.conflict = Conflict()
    self.blocked = self.conflict and "Another Retail-style unit frame addon is active. Disable it and /reload to use Frame Retail Style." or nil
    if self.conflict then R.WarnOnce("unitFrameConflict", self.blocked) end
    self.writing = true; self:Discover(); self.writing = false
    local dirty = {}; for key in pairs(self.units) do dirty[key] = true end
    self.dirty, self.dirtyAssets = {}, {}
    self:Run(dirty)
end
-- End of combat (Core): only the units that changed or waited in combat are styled again,
-- with their queued textures; the colours of every unit are refreshed (cheap, texture-only).
-- Before 1.3.0 every unit was rebuilt after every pull.
function module:Resume()
    if not R.ready or not R.compatible or self.loginPending then return end
    for key in pairs(self.pendingUnits) do self.dirty[key] = true end
    self:RefreshColors()
    if next(self.dirty) or next(self.dirtyAssets or {}) then self:Schedule() end
end
function module:OnLogin()
    -- Apply after Blizzard's login callbacks, including native prediction-bar initialization.
    self.loginPending = true
    C_Timer.After(0, function() self.loginPending = false; self:Apply() end)
end
