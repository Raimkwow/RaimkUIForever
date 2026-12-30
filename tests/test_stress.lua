-- Usage: lua test_stress.lua <addon dir> [steps] [first seed] [seeds]
-- Everything at once, at random (1.6.0): the whole interface (stress_ui.lua), the addon loaded with
-- every comparison watched (instrument.lua), and thousands of steps: clicks on every option, profile
-- changes, hovering and dragging, game events, fights starting and ending, values hidden by the game.
-- Started from a clean install, from settings like a real player's, from old versions and from
-- damaged settings. After every step: no Lua error, no addon warning, nothing protected touched in a
-- fight, none of the game's own bag functions called. At the end, with everything off: every
-- Blizzard piece looks as Blizzard left it, and nothing hidden or broken was saved.
local dir = arg[1]
local here = arg[0]:gsub("\\", "/"):gsub("[^/]+$", "")
local STEPS, FIRST, SEEDS = tonumber(arg[2]) or 350, tonumber(arg[3]) or 1, tonumber(arg[4]) or 24
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end

-- Each case gets a game of its own: a fresh set of globals.
local BASE = {}
for k, v in pairs(_G) do BASE[k] = v end
local function NewGame()
    local env = {}
    for k, v in pairs(BASE) do env[k] = v end
    env._G = env
    local function Load(file)
        local f = assert(io.open(here .. file .. ".lua", "rb"))
        local src = f:read("*a"); f:close()
        return setfenv(assert(loadstring(src, "@" .. file .. ".lua")), env)()
    end
    env.print = function() end
    return env, Load
end

---------------------------------------------------------------- saved settings to start from
local START = {}
function START.clean() return nil end
-- Shaped like a player's settings of today (no names).
function START.player()
    return { schemaVersion = 2, loadCount = 367, optionsScale = 0.89, optionsPage = "bags", profileKeys = {}, questBagOwned = {},
        graphics = { preset = "None", backup = {}, applied = {}, revision = "2026-10-27.2", report = { { cvar = "graphicsSSAO", before = "2", after = "1" } } },
        graphicsDisplay = { fps = { backup = {} }, look = { backup = { Contrast = "50" } } }, graphicsCommands = { states = {}, pending = {} },
        castBars = { style = "slim", metal = "silver", playerScale = 1.2 },
        totems = { style = "bar", metal = "silver", vertical = true, spacing = 1, stack = true, foldable = true, point = { "CENTER", "CENTER", 10, 20 }, anchor = { "CENTER", "CENTER", 10, 20 } },
        qualityOfLife = { autoSellJunk = true, autoRepairPersonal = true, hideErrors = true, autoAcceptQuests = true, autoTurnInQuests = true },
        actionBars = { borderStyle = "fine", lastBorderStyle = "fine", rangeColor = true, hideMacroNames = true, iconZoom = 0.02 },
        auras = { borderStyle = "fine", squareIcons = true, readableTimers = true, iconZoom = 0 },
        hud = { bagToggle = true, bagsCollapsed = true, hideBagArt = true, hideMicroMenuArt = true }, minimap = { enabled = true, alpha = 0.9 },
        frames = { enabled = true, showNames = false, showLevels = false, petClassColor = true, hideNameBackground = true },
        appearance = { enabled = true, intensity = 0.4, tone = "gray" }, pvp = { groupCC = true, groupSize = 27, glowSize = 6 },
        flyouts = { enabled = true, direction = "left", hoverOpen = true, mouseoverShow = true, slotScale = 0.8,
            slots = { ["MultiBarRight:9"] = "drink", ["MultiBarRight:10"] = "food", ["MultiBarRight:11"] = "pet" } },
        bags = { window = true, columns = 9, windowScale = 0.95, windowPoint = { "BOTTOMRIGHT", "BOTTOMRIGHT", -4, 41 }, collapsed = { keyring = true, empty = true },
            itemLevel = true, questGlow = true, qualityBorders = true, counts = true },
        profiles = { Default = { frames = { enabled = true } }, Raid = { appearance = { enabled = true, borderTint = "black" } } } }
end
-- What old versions saved.
function START.old()
    return { loadCount = 12, diagnostics = { anything = true }, appearance = { borderTint = "black", borderColor = { 1, 1, 1 } }, minimap = { scale = 1.2, alpha = 0.1 },
        frames = { enabled = true, showNames = false, targetHealthExtend = 4 }, actionBars = { thinBorders = true, iconZoom = -0.05, borderStyle = "clean" },
        auras = { squareIcons = true, iconZoom = -0.02 }, flyouts = { enabled = true, positions = { a = 1 }, slots = { ["MainActionBar:3"] = "food", ["Gone:99"] = "food", ["MainActionBar:4"] = "gone" } },
        graphics = { preset = "Ultra", backup = { graphicsSSAO = "3" } }, profiles = { Old = { frames = { showNames = false } } }, profileKeys = { ["Tester - Realm"] = "Old" } }
end
-- Damaged by hand or by a crash: values of the wrong kind everywhere.
-- (No NaN or infinity: the saved file cannot hold them; a file with one does not load at all.)
local JUNK = { false, true, 0, -1, 1e9, -0.5, "", "junk", "NONE" }
function START.damaged(R, random)
    local function Break(v)
        local roll = random()
        if roll < 0.35 then
            local pick = random(#JUNK + 2)
            if pick > #JUNK then return pick == #JUNK + 1 and {} or { { 1 }, "x", { a = false } } end
            return JUNK[pick]
        end
        if type(v) == "table" then local t = {}; for k, x in pairs(v) do t[k] = Break(x) end; return t end
        return v
    end
    local db = START.player()
    for k, v in pairs(R.defaults) do if db[k] == nil then db[k] = v end end
    local out = {}
    for k, v in pairs(db) do out[k] = Break(v) end
    return out
end

---------------------------------------------------------------- one game
local CLASSES = { "SHAMAN", "DRUID", "WARRIOR", "WARLOCK", "ROGUE", "HUNTER", "MAGE", "PALADIN" }
local SECRETS = { "secretAll", "secretPoints", "secretAtlas", "secretGeometry", "restricted", "reactionSecret", "secretAfterLoading", "secretTotems", "secretUnits", "alphaInVertex" }
local seenProblems, totalSteps, totalActions = {}, 0, {}
local caught = {} -- refused operations the addon stopped by itself (pcall), by place

local function Play(seed, start, steps)
    math.randomseed(seed)
    local random = math.random
    for _ = 1, 5 do random() end
    local env, Load = NewGame()
    local M = Load("mockwow")
    local UI = Load("stress_ui")(M)
    local I = Load("instrument")
    local world = { class = CLASSES[(seed - 1) % #CLASSES + 1] }
    local name = string.format("seed %d, %s, %s", seed, start, world.class:lower())
    local problems, step, doing = {}, 0, "start"
    local function Problem(text)
        text = tostring(text)
        local key = text:gsub("0x%x+", ""):gsub("\n.*", "")
        if not problems[key] then
            problems[key] = true
            if not seenProblems[key] then
                seenProblems[key] = name .. ", step " .. step .. " (" .. doing .. "): " .. text
            end
        end
    end
    UI.Fail = Problem
    function UI.Try(what, fn, ...)
        local args, n = { ... }, select("#", ...)
        local fine, err = xpcall(function() return fn(unpack(args, 1, n)) end, function(e)
            local lines = {}
            for line in debug.traceback("", 2):gmatch("[^\n]+") do
                if line:find("%.lua:%d") and not line:find("stress") and not line:find("instrument") and not line:find("mockwow") then
                    lines[#lines + 1] = "    " .. line:gsub("^%s+", ""):gsub("^.*/", "")
                end
            end
            return tostring(e) .. " [" .. what .. "]\n" .. table.concat(lines, "\n", 1, math.min(#lines, 6))
        end)
        M.blizz, M.tainted = false, false
        if not fine then Problem(err) end
        return fine
    end
    UI.Build(world)
    local realType = type
    M.Sandbox()
    local R
    UI.Try("load", function()
        I.LoadAddon(M, dir)
        R = env.RaimkUIForever
    end)
    if not R then return problems end
    local db = START[start](R, random)
    if db then rawset(env, "RaimkUIForeverDB", db) end
    -- Graphics values the starting settings say were the player's own (their backups).
    local ownValues = {}
    local function Backups(t, depth)
        if type(t) ~= "table" or depth > 6 then return end
        for k, v in pairs(t) do
            if k == "backup" and type(v) == "table" then
                for key, value in pairs(v) do if type(value) == "string" then ownValues[key] = ownValues[key] or {}; ownValues[key][value] = true end end
            end
            Backups(v, depth + 1)
        end
    end
    Backups(db, 0)
    UI.Try("first event", M.Fire, "ADDON_LOADED", "RaimkUIForever")
    -- One player in eight logs in (or reloads) in the middle of a fight.
    local fight = seed % 8 == 5
    M.combat = fight
    UI.Try("login", M.Fire, "PLAYER_LOGIN")
    M.Flush()
    UI.Try("login", M.Fire, "PLAYER_ENTERING_WORLD", true, false)
    M.Flush()

    local function EnterFight()
        if M.combat then return end
        M.Fire("PLAYER_REGEN_DISABLED"); if random() < 0.5 then M.Flush() end
        M.combat = true
        M.Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
    end
    local function LeaveFight()
        if not M.combat then return end
        M.combat = false
        UI.lingering = random() < 0.3
        M.Fire("PLAYER_REGEN_ENABLED")
        if random() < 0.5 then M.Flush() end
        if UI.lingering then UI.lingering = false; M.Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0) end
    end

    ------------------------------------------------------------ what can happen
    local function Script(frame, script, ...) UI.Try(script .. " of " .. tostring(frame._name), UI.Run, frame, script, ...) end
    local function Seen(f) while f do if not f._shown then return false end; f = f._parent end; return true end
    local function Within(f, root) while f do if f == root then return true end; f = f._parent end end
    local function Touch(frame)
        if frame._scripts.OnEnter then Script(frame, "OnEnter", true) end
        if frame._widget == "Slider" then
            UI.Try("slider", frame.SetValue, frame, (frame._min or 0) + random() * ((frame._max or 1) - (frame._min or 0)))
        elseif frame._widget == "EditBox" then
            UI.Try("typing", function()
                frame:SetFocus(); frame._text = UI.Pick({ "", "Raid", "Ñandú |cffff0000rojo", "200-300", ">250", "<= 10", "sword", string.rep("x", 60), "Default" })
                UI.Run(frame, "OnTextChanged", true)
                if random() < 0.5 then UI.Run(frame, "OnEnterPressed") else UI.Run(frame, "OnEscapePressed") end
                frame:ClearFocus()
            end)
        elseif frame._scripts.OnClick and frame._template ~= "ContainerFrameItemButtonTemplate" then
            Script(frame, "OnClick", random() < 0.8 and "LeftButton" or "RightButton", false)
        end
        if frame._scripts.OnDragStart and random() < 0.5 then
            Script(frame, "OnDragStart", "LeftButton")
            for ticker in pairs(UI.tickers) do UI.Try("ticker", UI.AsAddon, ticker.fn, ticker) end
            if random() < 0.15 then EnterFight() end
            Script(frame, "OnDragStop")
        end
        if frame._scripts.OnLeave then Script(frame, "OnLeave", true) end
    end
    local UNITS = { "player", "target", "focus", "pet", "party1", "raid3", "nameplate4", "targettarget" }
    local function RandomPayload(event)
        local roll = random()
        if event:find("^UNIT_") or event:find("TARGET") then
            if roll < 0.15 then return M.SECRET end
            return UI.Pick(UNITS), UI.Pick({ "MANA", "ENERGY" })
        elseif event == "ADDON_LOADED" then return UI.Pick({ "Blizzard_ObjectiveTracker", "SomeAddon", "Blizzard_InspectUI" })
        elseif event == "CVAR_UPDATE" then return UI.Pick({ "maxFPS", "raidFramesCenterBigDefensive", "graphicsSSAO", "Contrast", "Sound_EnableMusic" }), "1"
        elseif event == "BAG_UPDATE" or event == "ITEM_LOCK_CHANGED" then return random(-1, 7), random(8)
        elseif event == "ADDON_RESTRICTION_STATE_CHANGED" then return random(0, 2), random(0, 1)
        elseif event == "PLAYER_EQUIPMENT_CHANGED" then return random(17), false
        elseif event == "GET_ITEM_INFO_RECEIVED" then return random(17), true end
        return roll < 0.1 and M.SECRET or random(5), random(5)
    end
    local ACTIONS = {
        { 34, "option", function()
            local panel = rawget(env, "RaimkUIForeverOptions")
            if not panel or not panel._shown then UI.Try("open options", UI.AsAddon, R.OpenOptions); return end
            local list = {}
            for _, f in ipairs(UI.addonFrames) do
                if (f._scripts.OnClick or f._widget == "Slider" or f._widget == "EditBox") and Within(f, panel) and Seen(f) then list[#list + 1] = f end
            end
            if #list > 0 then Touch(UI.Pick(list)) end
        end },
        { 3, "hidden option", function() -- a page not on screen, as a fast click during a change
            local panel, list = rawget(env, "RaimkUIForeverOptions"), {}
            if not panel then return end
            for _, f in ipairs(UI.addonFrames) do if (f._scripts.OnClick or f._widget == "Slider") and Within(f, panel) then list[#list + 1] = f end end
            if #list > 0 then Touch(UI.Pick(list)) end
        end },
        { 12, "addon frame", function()
            local panel, list = rawget(env, "RaimkUIForeverOptions"), {}
            for _, f in ipairs(UI.addonFrames) do
                if not (panel and Within(f, panel)) and (next(f._scripts)) and Seen(f) then list[#list + 1] = f end
            end
            if #list > 0 then Touch(UI.Pick(list)) end
        end },
        { 22, "game event", function()
            local list = {}
            for event, frames in pairs(M.events) do if next(frames) and event ~= "PLAYER_LOGIN" and event ~= "PLAYER_REGEN_DISABLED" and event ~= "PLAYER_REGEN_ENABLED" then list[#list + 1] = event end end
            table.sort(list)
            local event = UI.Pick(list)
            doing = "event " .. event
            M.Fire(event, RandomPayload(event))
        end },
        { 8, "fight", function() if M.combat then LeaveFight() else EnterFight() end end },
        { 5, "hidden values", function()
            local key = UI.Pick(SECRETS)
            M[key] = not M[key] or nil
        end },
        { 18, "the game changes something", function()
            local what = random(18)
            UI.Try("game", UI.AsAddon, function()
                M.blizz = true
                if what == 1 then
                    -- The simulated units all share one classification: both frames follow it, as
                    -- Blizzard's own handlers do when their unit changes.
                    M.classification = UI.Pick({ "normal", "elite", "rare", "rareelite", "minus", "worldboss" }); world.targetPlayer = random() < 0.5; M.reaction = UI.Pick({ 2, 4, 5 })
                    for _, frame in ipairs({ env.TargetFrame, env.FocusFrame }) do
                        M.blizz = true; frame:CheckClassification(); frame:CheckFaction()
                    end
                    UI.PaintHealth()
                    M.Fire(UI.Pick({ "PLAYER_TARGET_CHANGED", "PLAYER_FOCUS_CHANGED" }))
                elseif what == 2 then env.PlayerFrame_ToVehicleArt(); M.Fire("UPDATE_VEHICLE_ACTIONBAR")
                elseif what == 3 then env.PlayerFrame_ToPlayerArt(); M.Fire("UPDATE_VEHICLE_ACTIONBAR")
                elseif what == 4 then env.BagsBar:Layout()
                elseif what == 5 then UI.Pick(UI.bagButtons):SetAlpha(1)
                elseif what == 6 then local b = UI.Pick(UI.Pick(UI.bars).actionButtons); b:UpdateUsable(); env.ActionButton_UpdateRangeIndicator(b, random() < 0.8, random() < 0.5)
                elseif what == 7 then for slot = 1, 4 do world.totems[slot] = random() < 0.6 and { UI.Pick({ "Imp", "Totem", "Consecration" }), UI.time - random(20), random(60), random(3) } or nil end
                    M.Fire("PLAYER_TOTEM_UPDATE", random(4)); M.blizz = true; env.TotemFrame:Update()
                elseif what == 8 then
                    local open = random() < 0.5
                    for i, f in ipairs(UI.containers) do if open and not f._shown then f:Reanchor(); f:UpdateItems(); f:SetShown(i <= 5) elseif not open then f:SetShown(false) end end
                elseif what == 9 then world.Shuffle(); if random() < 0.3 then world.slots[random(4)] = random(0, 12) end
                    for bag = 0, 4 do M.Fire("BAG_UPDATE", bag) end; M.Fire("BAG_UPDATE_DELAYED")
                elseif what == 10 then world.bankOpen = not world.bankOpen; env.BankFrame:SetShown(world.bankOpen)
                    M.Fire(world.bankOpen and "BANKFRAME_OPENED" or "BANKFRAME_CLOSED"); if world.bankOpen then M.blizz = true; env.BankFrame.BankPanel:GenerateItemSlotsForSelectedTab() end
                elseif what == 11 then
                    local bar = UI.Pick({ env.PlayerCastingBarFrame, env.TargetFrameSpellBar, env.PetCastingBarFrame, env.FocusFrameSpellBar })
                    bar:SetShown(true); bar:SetStatusBarTexture(UI.Pick({ "ui-castingbar-filling-standard", "ui-castingbar-filling-channel", "ui-castingbar-interrupted", "ui-castingbar-uninterruptable", "ui-castingbar-full-standard" }))
                    bar.Text:SetText(M.secretUnits and M.SECRET or "Fireball"); bar.Icon:SetTexture(M.secretUnits and M.SECRET or 133); bar.BorderShield:SetShown(random() < 0.3)
                    if random() < 0.5 then bar:SetShown(false) end
                elseif what == 12 then env.CompactUnitFrame_SetUnit(UI.Pick(UI.group), UI.Pick({ "party1", "party2", "raid7", "raidpet2" })); M.Fire("GROUP_ROSTER_UPDATE")
                elseif what == 13 then local f = UI.Pick(UI.group); f:SetShown(not f._shown)
                elseif what == 14 then local b = UI.Pick(UI.auras); b:UpdateDuration(random() < 0.1 and M.SECRET or random(4000) / 10)
                elseif what == 15 then local p = UI.Pick(UI.panels); p:SetShown(not p._shown); if p == env.CharacterFrame and #p._regions < 8 then p:RefreshDisplay() end
                elseif what == 16 then env.EditModeManagerFrame:SetShown(not env.EditModeManagerFrame._shown); if random() < 0.5 then M.Fire("EDIT_MODE_LAYOUTS_UPDATED") end
                elseif what == 17 then env.OverrideActionBar:SetShown(not env.OverrideActionBar._shown); M.Fire("UPDATE_OVERRIDE_ACTIONBAR")
                else world.power = random(0, 3); M.Fire("UNIT_DISPLAYPOWER", "player"); M.Fire("UPDATE_SHAPESHIFT_FORM") end
            end)
            M.blizz = false
        end },
        { 4, "profile", function()
            local what, names = random(6), R.ProfileNames()
            UI.Try("profile", UI.AsAddon, function()
                if what == 1 then R.CreateProfile(UI.Pick({ "DPS", "Healer", "Tank", "A", "B" }), random() < 0.5)
                elseif what == 2 then R.UseProfile(UI.Pick(names))
                elseif what == 3 then R.DeleteProfile(UI.Pick(names))
                elseif what == 4 then R.CopyProfile(UI.Pick(names))
                elseif what == 5 then R.ResetProfile()
                else R.SaveProfile() end
            end)
        end },
        { 3, "chat command", function()
            local text = UI.Pick({ "", "status", "castbar", "test", "fly", "fly scan", "fly where", "fly clear", "reload", "  STATUS ", "diagnose" })
            doing = "/ruif " .. text
            UI.Try("/ruif " .. text, UI.AsAddon, env.SlashCmdList.RAIMKUIFOREVER, text)
        end },
        { 3, "tooltip", function() UI.ShowTooltip(random(8) == 8 and M.SECRET or random(17)) end },
        { 4, "time", function()
            UI.time = UI.time + random(30)
            for ticker in pairs(UI.tickers) do UI.Try("ticker", UI.AsAddon, ticker.fn, ticker) end
        end },
        { 2, "item data", function() world.late = not world.late; if not world.late then M.Fire("GET_ITEM_INFO_RECEIVED", random(17), true) end end },
        { 1, "a place for a flyout", function()
            local slots = R.GetDB().flyouts.slots
            slots[UI.Pick({ "MainActionBar:", "MultiBarRight:", "MultiBarBottomLeft:", "StanceBar:" }) .. random(12)] = UI.Pick({ "food", "drink", "pet", "poisons", "potions", "teleports" })
            R.GetDB().flyouts.enabled = true
            UI.Try("flyouts", UI.AsAddon, R.ApplySection, "flyouts")
        end },
    }
    local weight = 0
    for _, a in ipairs(ACTIONS) do weight = weight + a[1] end
    local function Check()
        for key, message in pairs(R.errors) do Problem("addon warning " .. key .. ": " .. tostring(message)) end
        for key in pairs(UI.blocked) do Problem("refused in combat: " .. key) end
        for key in pairs(UI.forbidden) do Problem("not for addons: " .. key) end
    end
    Check()
    for n = 1, steps do
        step = n
        local roll, action = random() * weight, nil
        for _, a in ipairs(ACTIONS) do roll = roll - a[1]; if roll <= 0 then action = a; break end end
        action = action or ACTIONS[1]
        doing = action[2]
        totalActions[action[2]] = (totalActions[action[2]] or 0) + 1
        UI.Try(action[2], action[3])
        if random() < 0.75 then M.Flush() end
        Check()
    end
    totalSteps = totalSteps + steps

    ------------------------------------------------------------ the end: everything off again
    -- Out of the dungeon: the loading screen, then the game as usual for a while.
    doing = "everything off"
    local function Settle()
        for _ = 1, 3 do
            M.Flush()
            -- Blizzard keeps the aura timers ticking.
            UI.Try("aura timers", UI.AsAddon, function() for _, b in ipairs(UI.auras) do M.blizz = true; b:UpdateDuration(random(4000) / 10) end end)
            M.blizz = false
            for ticker in pairs(UI.tickers) do UI.Try("ticker", UI.AsAddon, ticker.fn, ticker) end
        end
        M.Flush()
    end
    for _, key in ipairs(SECRETS) do M[key] = nil end
    world.late = false
    LeaveFight(); UI.lingering = false; M.Flush()
    M.Fire("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
    M.Fire("PLAYER_ENTERING_WORLD", false, false)
    Settle()
    env.EditModeManagerFrame._shown, env.EditModeManagerFrame._shadow._shown = false, false
    if R.modules.flyouts:Placing() then UI.Try("stop placing", UI.AsAddon, R.modules.flyouts.StopPlacing, R.modules.flyouts) end
    UI.Try("graphics off", UI.AsAddon, function()
        R.modules.graphics:SelectPreset("None")
        for _, group in ipairs({ "fps", "look" }) do R.modules.graphicsDisplay:Select(group, "None") end
        for _, entry in ipairs(R.modules.graphicsCommands.entries) do R.modules.graphicsCommands:SelectCommand(entry.name, false) end
        for _, key in ipairs({ "maxCamera", "cameraComfort", "mediumGrass" }) do R.modules.graphicsCommands:SelectImageOption(key, false) end
    end)
    UI.Try("reset", UI.AsAddon, R.ResetProfile); M.Flush()
    UI.Try("druid bar off", UI.AsAddon, function() R.GetDB().druidMana.enabled = false; R.ApplyAll() end); M.Flush()
    UI.Try("bags closed", UI.AsAddon, function() M.blizz = true
        for _, f in ipairs(UI.containers) do f:SetShown(false); f:Reanchor() end; env.BagsBar:Layout() end)
    M.blizz = false
    M.Fire("PLAYER_ENTERING_WORLD", false, true)
    Settle()
    Check()
    for _, left in ipairs(UI.Leftovers()) do Problem("left behind with everything off: " .. left) end
    for _, key in ipairs(UI.StrayKeys()) do Problem("written on a Blizzard frame: " .. key) end
    for key, v in pairs(world.startCVars) do
        if world.cvars[key] ~= v and not (ownValues[key] and ownValues[key][world.cvars[key]]) then Problem("graphics value not given back: " .. key .. " " .. tostring(world.cvars[key]) .. " instead of " .. v) end
    end
    for bag in pairs(world.flags) do Problem("bag " .. bag .. " still assigned to quest items") end
    if next(UI.keys) then Problem("a key still opens a flyout: " .. tostring((next(UI.keys)))) end
    if not (M.events.UI_ERROR_MESSAGE and M.events.UI_ERROR_MESSAGE[env.UIErrorsFrame]) then Problem("red error messages still hidden") end
    -- The saved file: only plain values, nothing hidden, not a number, or in a circle.
    local function Saved(t, path, parents)
        for k, v in pairs(t) do
            local at = path .. "." .. tostring(k)
            if v == M.SECRET or k == M.SECRET then Problem("hidden value saved in " .. at)
            elseif type(v) == "function" or type(v) == "userdata" then Problem("cannot be saved: " .. at)
            elseif type(v) == "number" and v ~= v then Problem("not a number saved in " .. at)
            elseif type(v) == "table" then
                if parents[v] or v._kind then Problem("cannot be saved: " .. at)
                else parents[v] = true; Saved(v, at, parents); parents[v] = nil end
            end
        end
    end
    UI.Try("logout", M.Fire, "PLAYER_LOGOUT")
    Saved(R.GetDB(), "db", {})
    for global in pairs(M.newGlobals) do
        if not tostring(global):find("^Raimk") and not tostring(global):find("^SLASH_RAIMK") then Problem("stray global: " .. tostring(global)) end
    end
    for at, n in pairs(M.refused or {}) do caught[at] = (caught[at] or 0) + n end
    if UI.trace and next(problems) then
        io.write("  TRACE " .. name .. "\n")
        for i = math.max(1, #UI.traceLog - 50), #UI.traceLog do io.write("    " .. UI.traceLog[i] .. "\n") end
    end
    return problems
end

local STARTS = { "clean", "player", "old", "damaged" }
for seed = FIRST, FIRST + SEEDS - 1 do
    local start = STARTS[(seed - 1) % #STARTS + 1]
    local fine, result = pcall(Play, seed, start, STEPS)
    local count = 0
    if fine then for _ in pairs(result) do count = count + 1 end else result = tostring(result) end
    ok(fine and count == 0, "game " .. seed .. " (" .. start .. "): " .. (fine and count .. " problems" or result))
end
-- One line per kind of problem (names and numbers taken out), with how often and one example.
local kinds, order = {}, {}
for key, text in pairs(seenProblems) do
    local kind = key:gsub("[%w_]-%d+", "#"):gsub("%-?%d+%.?%d*", "#"):gsub("seed #.-%): ", "")
    kind = kind:gsub("^(left behind with everything off: )[%w_#]+(%.[%w_]+).*$", "%1*%2")
    if not kinds[kind] then kinds[kind] = { n = 0, example = text }; order[#order + 1] = kind end
    kinds[kind].n = kinds[kind].n + 1
end
table.sort(order)
for i, kind in ipairs(order) do
    if i <= 40 then io.write(string.format("  PROBLEM x%d %s\n", kinds[kind].n, kinds[kind].example:sub(1, 420))) end
end
if os.getenv("RAIMK_VERBOSE") then
    for at, n in pairs(caught) do io.write("  stopped by the addon itself at " .. at .. " x" .. n .. "\n") end
    for what, n in pairs(totalActions) do io.write("  " .. what .. " x" .. n .. "\n") end
end
io.write(string.format("-- %d checks, %d failures, %d steps\n", checks, failures, totalSteps))
os.exit(failures == 0 and 0 or 1)
