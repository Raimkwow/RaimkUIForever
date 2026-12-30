local addonName, namespace = ...
local R = namespace
_G.RaimkUIForever = R
R.name, R.version = addonName, "1.6.0"
R.modules, R.moduleOrder, R.errors = {}, {}, {}
R.sourceBuild = "1.60.1.70938"
R.sourceCommit = "bebcb6bf309cf41b41bd74f8ca651e6a105b2676"
R.defaults = {
    schemaVersion = 2,
    optionsScale = 1,
    graphics = { preset = "None", backup = {}, applied = {} },
    graphicsCommands = { states = {}, pending = {} },
    graphicsDisplay = { fps = { backup = {} }, look = { backup = {} } },
    castBars = { style = "native", metal = "silver", playerScale = 1 },
    totems = { style = "native", metal = "silver", stack = true, vertical = false, unlocked = false, scale = 1,
        foldable = true, collapsed = false, spacing = 4, ascending = false },
    qualityOfLife = { autoSellJunk = false, autoRepairPersonal = false, autoRepairGuild = false, hideErrors = false,
        autoAcceptQuests = false, autoTurnInQuests = false },
    actionBars = { thinBorders = false, hideHotkeys = false, hideMacroNames = false, rangeColor = false, iconZoom = 0 },
    auras = { squareIcons = false, readableTimers = false, iconZoom = 0 },
    hud = { hideBags = false, hideMicroMenu = false, hideBagArt = false, hideMicroMenuArt = false,
        cleanBagBar = false, bagToggle = false, bagsCollapsed = false },
    minimap = { enabled = false, alpha = 1, hideZoneText = false },
    frames = { enabled = false, player = true, target = true, targettarget = true, focus = true, pet = true, petClassColor = false,
        showNames = true, showLevels = true, classColor = true,
        reverseTargetHealth = true, hideTargetThreat = true, hideTargetGlow = false,
        hidePlayerName = false, hideTargetName = false, hideNameBackground = false, hidePlayerGlow = false },
    appearance = { enabled = false, intensity = 0.52, tone = "gray", actions = true, units = true,
        minimap = true, castbars = true, panels = true, objectives = true },
    pvp = { groupCC = false, groupRaid = true, groupDefensives = true, groupSize = 24,
        glow = "pulse", ccColor = "red", defColor = "cyan", glowSize = 5, glowAlpha = 1 },
    -- slots: "BarName:index" -> family key (see Modules/Flyouts.lua). Empty: nothing shows.
    flyouts = { enabled = false, slots = {}, direction = "up", keepOpen = false, useSlotKey = true, hoverOpen = false, mouseoverShow = false, slotScale = 1 },
    -- Druids only: a mana slot under the player frame's bars in Cat and Bear form.
    druidMana = { enabled = true, text = "percent" },
    -- Bags (Modules/Bags.lua): extras on Blizzard's bag buttons, all off by default.
    -- questBag: 0 = off, 1-4 = bag slot assigned to Quest Items. The bag this addon actually
    -- flagged is game state of each character, so it lives outside profiles (questBagOwned).
    bags = { itemLevel = false, levelColor = true, upgradeArrow = false, questGlow = false, questGlowStyle = "pulse",
        qualityBorders = false, usableMark = false, junkFade = false, questBag = 0,
        -- Phase 2 (Modules/BagWindow.lua): the RaimkUI bag window, off by default.
        window = false, newSection = true, view = "type", columns = 10, windowScale = 1, windowPoint = {}, collapsed = {},
        -- Phase 2b (Modules/ItemCounts.lua): item counts across characters on tooltips, off by default.
        -- The counted items are account data, saved outside profiles (RaimkUIForeverDB.inventory).
        counts = false },
}

-- Dark Mode tones: the artwork is desaturated, then multiplied by shade * tone.
R.DarkModeTones = { gray = { 1, 1, 1 }, bronze = { 1, 0.78, 0.5 } }
function R.DarkModeRGB(shade)
    local db = R.GetDB().appearance
    local tone = R.DarkModeTones[db and db.tone] or R.DarkModeTones.gray
    return shade * tone[1], shade * tone[2], shade * tone[3]
end
-- Icon zoom: crop per side added to each style's own trim (0 = style default). There is
-- no zoom-out: the style trim is exactly what hides the frame baked into every icon's
-- artwork, so giving it back only shows that old frame under the new border.
-- Negative values saved by 0.10.33 clamp to 0.
R.MIN_ICON_ZOOM, R.MAX_ICON_ZOOM = 0, 0.30
function R.IconZoom(value)
    value = tonumber(value) or 0
    if value ~= value then return 0 end -- NaN from a hand-edited SavedVariables
    return math.max(R.MIN_ICON_ZOOM, math.min(R.MAX_ICON_ZOOM, value))
end
function R.IconCrop(trim, zoom) return math.max(0, trim + zoom) end
-- Our own button/aura frames follow Dark Mode's "Action bars" scope: the same shade and
-- tone Blizzard's bar art gets (1, 1, 1 when Dark Mode or that scope is off).
function R.CustomFrameTint()
    local db = R.GetDB().appearance
    if not db or not db.enabled or not db.actions then return 1, 1, 1 end
    return R.DarkModeRGB(1 - (tonumber(db.intensity) or 0))
end
function R.CopyDefaults(source, destination)
    for key, value in pairs(source) do
        if type(value) == "table" then
            if type(destination[key]) ~= "table" then destination[key] = {} end
            R.CopyDefaults(value, destination[key])
        elseif type(destination[key]) ~= type(value) then destination[key] = value end
    end
end

function R.RegisterModule(name, module)
    if not R.modules[name] then R.moduleOrder[#R.moduleOrder + 1] = name end
    R.modules[name] = module
end
function R.GetDB() return RaimkUIForeverDB end
function R.Print(message) print("|cffffd200Raimk|cff00c0ffUIForever|r: " .. message) end
function R.WarnOnce(key, message)
    if R.errors[key] then return end
    R.errors[key] = message
    R.Print(message)
end

local function Clamp(value, minimum, maximum, fallback)
    if type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then return fallback end
    return math.max(minimum, math.min(maximum, value))
end
-- Split the old all-unit name switch without changing existing visibility. Before the
-- defaults are filled in; also for a profile saved by an older version.
function R.SplitNames(frames)
    if type(frames) ~= "table" then return end
    if type(frames.hidePlayerName) ~= "boolean" then frames.hidePlayerName = frames.showNames == false end
    if type(frames.hideTargetName) ~= "boolean" then frames.hideTargetName = frames.showNames == false end
end
-- Values out of range go back inside it, at login and when a profile is loaded.
function R.CleanSections(db)
    db.appearance.intensity = Clamp(db.appearance.intensity, 0, 1, 0.52)
    if not R.DarkModeTones[db.appearance.tone] then db.appearance.tone = "gray" end
    db.minimap.alpha = Clamp(db.minimap.alpha, 0.35, 1, 1)
    R.CleanPvP(db.pvp)
end
local function Initialize()
    R.hadSavedSettings = type(RaimkUIForeverDB) == "table"
    if not R.hadSavedSettings then RaimkUIForeverDB = {} end
    local db = RaimkUIForeverDB
    local oldTint = type(db.appearance) == "table" and db.appearance.borderTint
    R.SplitNames(db.frames)
    R.CopyDefaults(R.defaults, db)
    if oldTint == "gray" or oldTint == "black" then
        db.appearance.enabled = true
        db.appearance.intensity = oldTint == "black" and 0.88 or 0.52
    end
    db.appearance.borderTint, db.appearance.borderColor = nil, nil
    R.CleanSections(db)
    db.optionsScale = Clamp(db.optionsScale, 0.70, 1.20, 1)
    db.minimap.scale = nil
    db.frames.targetHealthExtend = nil -- removed 0.10.21 experiment
    db.diagnostics = nil -- older versions saved /ruif status reports here
    db.loadCount = Clamp(db.loadCount, 0, 100000000, 0) + 1
    db.schemaVersion = 2
    R.clientVersion, R.clientBuild, R.clientDate, R.clientInterface = GetBuildInfo()
    -- Built and tested on Interface 16001 (1.60.1). Later 1.60.x patches keep the addon
    -- running, so a small game patch does not switch it off for everyone; a new minor
    -- version (1.61, Interface 16100 and up) does, until the addon is updated for it.
    local interface = tonumber(R.clientInterface) or 0
    R.compatible = interface >= 16000 and interface < 16100
    R.untested = R.compatible and interface ~= 16001
end

-- PvP / Group values, also used when a profile is loaded.
local PVP_COLORS = { red = true, gold = true, white = true, cyan = true, purple = true, green = true }
local PVP_GLOWS = { pulse = true, steady = true, off = true }
function R.CleanPvP(pvp)
    if type(pvp) ~= "table" then return end
    local d = R.defaults.pvp
    pvp.groupSize = math.floor(Clamp(pvp.groupSize, 16, 40, d.groupSize) + 0.5)
    pvp.glowSize = math.floor(Clamp(pvp.glowSize, 2, 10, d.glowSize) + 0.5)
    pvp.glowAlpha = Clamp(pvp.glowAlpha, 0.2, 1, d.glowAlpha)
    if not PVP_GLOWS[pvp.glow] then pvp.glow = d.glow end
    if not PVP_COLORS[pvp.ccColor] then pvp.ccColor = d.ccColor end
    if not PVP_COLORS[pvp.defColor] then pvp.defColor = d.defColor end
    for _, key in ipairs({ "groupCC", "groupRaid", "groupDefensives" }) do
        if type(pvp[key]) ~= "boolean" then pvp[key] = d[key] end
    end
end

local queued, fullApplyPending
-- 1.3.0: what waits for combat to end. A module that could not finish in combat names itself
-- with R.Defer(name); when combat ends only those modules run again (Resume, or Apply if the
-- module has none). Before, any deferral anywhere (a target change, a hidden colour in a
-- dungeon) re-ran every module over the whole UI right as combat ended, which is the moment
-- of looting: a short hitch after most pulls. A settings change made in combat still asks
-- for a full apply.
R.deferred = {}
function R.Defer(name)
    R.pending = true
    R.deferred[type(name) == "string" and name or "*"] = true
end
local function RunModule(name)
    local module = R.modules[name]
    if not module or not module.Apply then return end
    local ok, err = pcall(module.Apply, module)
    if not ok then
        module.writing = false
        local detail = not R.Secret(err) and type(err) == "string" and string.sub(err, 1, 400) or "blocked operation"
        R.WarnOnce(name, "Unable to apply module '" .. name .. "': " .. detail)
    end
end
function R.ApplyAll()
    if not R.ready or not R.compatible then return end
    if R.MutationsLocked() then fullApplyPending = true; R.pending = true; return end
    R.pending, R.deferred = false, {}
    for _, name in ipairs(R.moduleOrder) do RunModule(name) end
end

local function QueueApply(resumeOnly)
    -- Settings/world changes upgrade an already queued combat recovery to a
    -- full apply. Never lose a preference change made during combat.
    if not resumeOnly then fullApplyPending = true end
    if not R.ready or queued then return end
    if R.MutationsLocked() then R.pending = true; return end
    queued = true
    C_Timer.After(0, function()
        queued = false
        if R.MutationsLocked() then R.pending = true; return end
        R.combatResume = not fullApplyPending
        fullApplyPending = nil
        R.ApplyAll()
        R.combatResume = nil
    end)
end
function R.QueueApply() QueueApply(false) end
-- A settings change re-runs only the modules that read that section, once per frame.
-- A full apply re-scans the whole UI (Dark Mode walks every tinted frame); doing that
-- on each click or slider step is what caused a visible hitch in the options panel.
local AFFECTS = {
    -- Frames tints its outlines with the Dark Mode shade; our button/aura frames follow it too.
    appearance = { "frames", "appearance", "actionBars", "auras", "totems", "flyouts", "druidMana", "castBars" },
    hud = { "hud", "actionBars" }, -- bag buttons share the action-bar skin
    minimap = { "minimap" }, qualityOfLife = { "qualityOfLife" },
    -- Flyout buttons copy the action-bar style, zoom and keybind visibility.
    actionBars = { "actionBars", "flyouts" }, auras = { "auras" }, frames = { "frames" }, flyouts = { "flyouts" },
    -- Stance/form, bar page, vehicle and override bar changes only concern the bars.
    -- Unit frames and Dark Mode follow those changes through their own hooks, so a full
    -- apply (every unit frame and every tinted texture) on each shapeshift is not needed.
    bars = { "hud", "actionBars" }, castBars = { "castBars" }, totems = { "totems" }, pvp = { "pvp" },
    druidMana = { "druidMana" }, bags = { "bags", "bagWindow", "itemCounts" },
}
local BAR_EVENTS = { UPDATE_SHAPESHIFT_FORM = true, UPDATE_VEHICLE_ACTIONBAR = true,
    UPDATE_OVERRIDE_ACTIONBAR = true, ACTIONBAR_PAGE_CHANGED = true }
local partial, partialQueued = {}, false
function R.ApplySection(section)
    local names = AFFECTS[section]
    if not names or not R.ready or R.MutationsLocked() then R.QueueApply(); return end
    if queued then return end -- a full apply is already on its way
    for _, name in ipairs(names) do partial[name] = true end
    if partialQueued then return end
    partialQueued = true
    C_Timer.After(0, function()
        partialQueued = false
        local wanted = partial
        partial = {}
        if queued then return end
        if not R.compatible then return end
        if R.MutationsLocked() then R.QueueApply(); return end
        for _, name in ipairs(R.moduleOrder) do
            if wanted[name] then RunModule(name) end
        end
    end)
end
-- End of combat: only the modules that deferred something run again.
local resumeQueued = false
local function ResumeCombat()
    if fullApplyPending or R.deferred["*"] then QueueApply(true); return end
    if resumeQueued or not R.ready then return end
    resumeQueued = true
    C_Timer.After(0, function()
        resumeQueued = false
        if R.MutationsLocked() then R.pending = true; return end
        if fullApplyPending or R.deferred["*"] then QueueApply(true); return end
        local wanted = R.deferred
        R.pending, R.deferred = false, {}
        if not R.compatible then return end
        R.combatResume = true
        for _, name in ipairs(R.moduleOrder) do
            local module = wanted[name] and R.modules[name]
            if module and module.Resume then
                local ok, err = pcall(module.Resume, module)
                if not ok then
                    module.writing = false
                    R.WarnOnce(name .. "Resume", "Unable to resume module '" .. name .. "': "
                        .. (not R.Secret(err) and type(err) == "string" and err:sub(1, 400) or "blocked operation"))
                end
            elseif module then
                RunModule(name)
            end
        end
        R.combatResume = nil
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
    "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED", "UPDATE_SHAPESHIFT_FORM", "UPDATE_VEHICLE_ACTIONBAR",
    "UPDATE_OVERRIDE_ACTIONBAR", "BAG_UPDATE_DELAYED", "UNIT_FACTION", "ACTIONBAR_PAGE_CHANGED" }) do
    events:RegisterEvent(event)
end
-- Let the client filter unit events (Frame:RegisterUnitEvent, SimpleFrameAPI 70862):
-- raid/nameplate pets and targets are never delivered to Lua. Fallback keeps old behaviour.
if not (pcall(events.RegisterUnitEvent, events, "UNIT_PET", "player")) then events:RegisterEvent("UNIT_PET") end
if not (pcall(events.RegisterUnitEvent, events, "UNIT_TARGET", "target", "focus")) then events:RegisterEvent("UNIT_TARGET") end
-- Optional on older clients. No timer polls restriction state.
pcall(events.RegisterEvent, events, "ADDON_RESTRICTION_STATE_CHANGED")
events:SetScript("OnEvent", function(_, event, loadedAddon, newState)
    if event == "ADDON_LOADED" then
        if loadedAddon == addonName then
            Initialize()
        elseif R.ready and not R.Secret(loadedAddon) and type(loadedAddon) == "string"
            and loadedAddon:find("^Blizzard_") then
            -- Late-loaded Blizzard UIs may contain frames to discover; third-party
            -- addons cannot, so they no longer trigger a full apply.
            R.QueueApply()
        end
    elseif event == "PLAYER_LOGIN" then
        -- Load this character's profile into the live settings before any module reads them.
        if R.LoadProfile then
            local ok, err = pcall(R.LoadProfile)
            if not ok then R.WarnOnce("profiles", "Profiles unavailable: " .. tostring(err):sub(1, 200)) end
        end
        R.ready = true
        for _, name in ipairs(R.moduleOrder) do
            local module = R.modules[name]
            if module.OnLogin then
                local ok, err = pcall(module.OnLogin, module)
                if not ok then
                    module.writing = false
                    local detail = not R.Secret(err) and type(err) == "string" and err:sub(1, 400) or "restricted operation"
                    R.WarnOnce(name .. "Login", "Unable to initialize module '" .. name .. "': " .. detail)
                end
            end
        end
        R.ApplyAll()
        R.Print("loaded. Type /ruif to open settings.")
        if not R.compatible then R.Print("This game version is not supported yet; visual changes are disabled until the addon is updated.") end
    elseif event == "PLAYER_TARGET_CHANGED" or event == "PLAYER_FOCUS_CHANGED" then
        local frames = R.modules.frames
        if frames then
            local target = event == "PLAYER_TARGET_CHANGED"
            frames:QueueRefresh(target and "target" or "focus")
            frames:QueueRefresh(target and "targettarget" or "focustarget")
        end
    elseif event == "UNIT_FACTION" then
        local frames = R.modules.frames
        if frames and not R.Secret(loadedAddon) and type(loadedAddon) == "string" then
            if loadedAddon == "player" then frames:RefreshColors()
            elseif frames.units[loadedAddon] then frames:RefreshColors(loadedAddon) end
        end
    elseif event == "BAG_UPDATE_DELAYED" then
        local appearance = R.modules.appearance
        if appearance then appearance:QueueBags() end
    elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then
        local kind = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Combat
        local inactive = Enum and Enum.AddOnRestrictionState and Enum.AddOnRestrictionState.Inactive
        if R.pending and kind ~= nil and inactive ~= nil and not R.Secret(loadedAddon) and not R.Secret(newState)
            and loadedAddon == kind and newState == inactive then ResumeCombat() end
    elseif event == "PLAYER_REGEN_ENABLED" then
        if R.pending then ResumeCombat() end
    elseif event == "UNIT_PET" then
        -- Only the player's pet changes our pet frame/action bar. Group pet
        -- events must not reapply every visual module during a dungeon/raid.
        if not R.Secret(loadedAddon) and loadedAddon == "player" then R.QueueApply() end
    elseif event == "UNIT_TARGET" then
        if R.Secret(loadedAddon) or (loadedAddon ~= "target" and loadedAddon ~= "focus") then return end
        local frames = R.modules.frames
        if frames then frames:QueueRefresh(loadedAddon == "target" and "targettarget" or "focustarget") end
    elseif BAR_EVENTS[event] then
        -- In combat only the bars wait for its end, not a pass over the whole interface.
        if R.ready and R.MutationsLocked() then for _, name in ipairs(AFFECTS.bars) do R.Defer(name) end
        else R.ApplySection("bars") end
        local appearance = R.modules.appearance
        if appearance then appearance:QueueActions() end
    else
        R.QueueApply()
    end
end)

function R.Diagnostics()
    local report = { version = R.version, clientVersion = R.clientVersion, clientBuild = R.clientBuild,
        interface = R.clientInterface, sourceBuild = R.sourceBuild, sourceCommit = R.sourceCommit,
        settingsLoaded = R.hadSavedSettings, loadCount = RaimkUIForeverDB.loadCount, pendingCombat = R.pending or false,
        roots = {}, errors = {} }
    for _, name in ipairs({ "BagsBar", "MicroMenu", "MinimapCluster", "MinimapCompassTexture", "PlayerFrame",
        "TargetFrame", "PetFrame", "CharacterFrame", "ObjectiveTrackerFrame" }) do report.roots[name] = R.Safe(_G[name]) end
    local appearance = R.modules.appearance
    report.styledUnitFrames = R.modules.frames and R.modules.frames.active or 0
    report.frameBorderSource = "Retail sheet 4642466"
    report.unitArtwork = {}
    report.unitFrameStatus = {}
    report.unitArtworkCodeLoaded = type(R.UnitFrameArt) == "table"
    if R.modules.frames then
        report.unitFrameBlocked = R.modules.frames.blocked
        for unit, status in pairs(R.modules.frames.status) do report.unitFrameStatus[unit] = status end
        for unit, pending in pairs(R.modules.frames.pendingUnits) do report.unitFrameStatus[unit] = pending end
        for unit, record in pairs(R.modules.frames.units) do
            report.unitArtwork[unit] = record.active and "Frame Retail Style" or "Native"
        end
    end
    local framesModule = R.modules.frames or {}
    report.frameDiscoveryPasses = framesModule.discoveryPasses or 0
    report.frameLayoutPasses = framesModule.layoutPasses or 0
    report.frameTexturePasses = framesModule.texturePasses or 0
    report.appearanceRootScans = appearance and appearance.rootScans or 0
    report.graphics = R.GetDB().graphics.report
    report.graphicsCommands = R.GetDB().graphicsCommands
    if appearance then
        report.tintedTextures = appearance.count or 0
        report.fullAppearanceScans = appearance.fullScans or 0
        report.incrementalTextureChecks = appearance.incrementalChecks or 0
    end
    for key, message in pairs(R.errors) do report.errors[key] = message end
    R.lastDiagnostics = report -- session only; not written to SavedVariables
    R.Print("Client " .. R.clientVersion .. "." .. R.clientBuild .. "; Interface " .. R.clientInterface
        .. "; addon " .. R.version .. "; tinted textures: " .. tostring(report.tintedTextures or 0)
        .. "; settings loaded: " .. tostring(report.settingsLoaded) .. "; load count: " .. report.loadCount)
    R.Print("Appearance discovery passes: " .. tostring(report.fullAppearanceScans or 0)
        .. "; incremental texture checks: " .. tostring(report.incrementalTextureChecks or 0)
        .. "; styled unit frames: " .. report.styledUnitFrames)
    R.Print("Root scans: " .. report.appearanceRootScans .. "; frame discovery: " .. report.frameDiscoveryPasses
        .. "; frame updates: " .. report.frameLayoutPasses .. "; texture updates: " .. report.frameTexturePasses)
    R.Print("UI source reference: " .. R.sourceBuild)
    if R.untested then R.Print("Newer game patch than the one this version was tested on (1.60.1).") end
    R.Print("Unit artwork code loaded: " .. (report.unitArtworkCodeLoaded and "yes" or "no"))
    if R.modules.castBars and R.modules.castBars.status then R.Print("Cast bars: " .. R.modules.castBars.status) end
    if R.modules.totems and R.modules.totems.status then R.Print("Totems: " .. R.modules.totems.status) end
    if R.modules.druidMana and R.modules.druidMana.status then R.Print("Druid mana: " .. R.modules.druidMana.status) end
    if R.modules.frames and R.modules.frames.PrintStatus then R.modules.frames:PrintStatus(report) end
    for key, message in pairs(report.errors) do R.Print(key .. ": " .. message) end
end
-- /ruif castbar: how the client builds its casting bars (pieces, artwork, sizes), read
-- from the live frames. Diagnostic for the cast bar style; it changes nothing.
function R.CastBarReport()
    local function Num(value) return type(value) == "number" and string.format("%.0f", value) or "?" end
    for _, name in ipairs({ "PlayerCastingBarFrame", "TargetFrameSpellBar", "FocusFrameSpellBar" }) do
        local bar = _G[name]
        if not R.Safe(bar) then R.Print("castbar " .. name .. ": not found")
        else
            local fill = R.Read(bar, "GetStatusBarTexture")
            local parent = R.Read(bar, "GetParent")
            R.Print(string.format("castbar %s: %sx%s scale %s look %s fill %s parent %s", name,
                Num(R.Read(bar, "GetWidth")), Num(R.Read(bar, "GetHeight")),
                tostring(R.Read(bar, "GetScale")), tostring(rawget(bar, "look")),
                tostring(R.Atlas(fill) or R.Read(fill, "GetTexture")),
                tostring(R.Safe(parent) and R.Read(parent, "GetName") or nil)))
            local keys, lines = {}, {}
            for key, value in pairs(bar) do
                if type(key) == "string" and R.Safe(value) and type(value) == "table" then keys[value] = key end
            end
            for _, region in ipairs(R.List(bar, "GetRegions")) do
                if R.Safe(region) then
                    local kind = R.Read(region, "GetObjectType")
                    local layer, sub = R.Read(region, "GetDrawLayer")
                    lines[#lines + 1] = string.format("%s %s %s %sx%s %s%s %s", keys[region] or "-", tostring(kind),
                        tostring(R.Atlas(region) or (kind == "Texture" and R.Read(region, "GetTexture")) or ""),
                        Num(R.Read(region, "GetWidth")), Num(R.Read(region, "GetHeight")), tostring(layer),
                        tostring(sub or ""), R.Read(region, "IsShown") and "shown" or "hidden")
                end
            end
            table.sort(lines)
            for _, line in ipairs(lines) do R.Print("  " .. line) end
            local children = {}
            for _, child in ipairs(R.List(bar, "GetChildren")) do
                if R.Safe(child) then children[#children + 1] = (keys[child] or "-") .. " " .. tostring(R.Read(child, "GetObjectType")) end
            end
            if #children > 0 then R.Print("  children: " .. table.concat(children, ", ")) end
        end
    end
end
SLASH_RAIMKUIFOREVER1, SLASH_RAIMKUIFOREVER2, SLASH_RAIMKUIFOREVER3 = "/ruif", "/ruf", "/raimkuiforever"
SlashCmdList.RAIMKUIFOREVER = function(input)
    input = string.lower((input or ""):match("^%s*(.-)%s*$"))
    if input == "reload" then R.Print("Type /reload in chat.")
    elseif input == "status" or input == "diagnose" then R.Diagnostics()
    elseif input == "castbar" then R.CastBarReport()
    elseif input == "test" and R.ToggleGroupTest then R.ToggleGroupTest()
    elseif input:match("^fly") and R.FlyoutCommand then R.FlyoutCommand(input:match("^fly%s*(.-)$"))
    elseif R.OpenOptions then R.OpenOptions() end
end
