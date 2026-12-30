-- Usage: texlua test_graphics.lua <addon dir>
-- Graphics presets (three, tuned 2026-11-10), frame-rate limit and image look:
-- values written, backups, restore, refusal, outside changes and combat deferral.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
local cvars = { groundEffectDensity = "32", groundEffectDist = "160", groundEffectFade = "70", ResampleAlwaysSharpen = "0", weatherDensity = "2",
    cameraDistanceMaxZoomFactor = "2.0", CameraReduceUnexpectedMovement = "0", maxFPS = "150", useMaxFPS = "1", Contrast = "55", Brightness = "50", Gamma = "1", maxFPSBk = "8",
    graphicsShadowQuality = "2", graphicsLiquidDetail = "3", graphicsPBRLiquidDetail = "1", graphicsParticleDensity = "2",
    graphicsSSAO = "2", graphicsDepthEffects = "2", graphicsComputeEffects = "2", graphicsOutlineMode = "2",
    graphicsTextureResolution = "2", graphicsSpellDensity = "0", graphicsProjectedTextures = "1", graphicsLightMode = "1",
    graphicsViewDistance = "7", graphicsEnvironmentDetail = "7", graphicsGroundClutter = "4", textureFilteringMode = "5" }
local refuse, locked, writes = {}, {}, {}
rawset(_G, "C_CVar", {
    GetCVarInfo = function(name)
        if cvars[name] == nil then error("unknown cvar") end
        return cvars[name], cvars[name], false, false, locked[name] or false, false, false
    end,
    SetCVar = function(name, value)
        if refuse[name] then return false end
        cvars[name] = tostring(value); writes[#writes + 1] = name
        return true
    end,
})
rawset(_G, "C_VideoOptions", setmetatable({}, { __index = function() return function() return true end end }))
rawset(_G, "IsGraphicsSettingValueSupported", function() return 0 end)
rawset(_G, "IsGraphicsCVarValueSupported", function() return 0 end)
M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever"); M.Fire("PLAYER_LOGIN"); M.Flush()
local display, graphics = R.modules.graphicsDisplay, R.modules.graphics
ok(display and graphics, "graphics modules loaded")
ok(#writes == 0, "login writes no graphics setting")

-- Frame-rate limit
display:Select("fps", "100")
ok(cvars.maxFPS == "100" and cvars.useMaxFPS == "1", "100 FPS limit written")
ok((display:GetState("fps")) == "100", "limit shown as chosen")
display:Select("fps", "60")
ok(cvars.maxFPS == "60", "switching limits")
display:Select("fps", "None")
ok(cvars.maxFPS == "150", "Keep your own restores the first value (150), not the intermediate one")
ok((display:GetState("fps")) == "None" and next(R.GetDB().graphicsDisplay.fps.backup) == nil, "backup cleared after restore")
ok(cvars.maxFPSBk == "8" and cvars.Gamma == "1", "background limit and gamma never touched")

-- Image look
display:Select("look", "vivid")
ok(cvars.Contrast == "60" and cvars.Brightness == "45", "Vivid: contrast 60, brightness 45")
display:Select("look", "cinematic")
ok(cvars.Contrast == "70" and cvars.Brightness == "40", "Cinematic: contrast 70, brightness 40")
cvars.Contrast = "52"; M.Fire("CVAR_UPDATE", "Contrast", "52"); M.Flush()
ok((display:GetState("look")) == "None", "a change in the game's options releases the look")
ok(cvars.Contrast == "52", "and the player's new value is kept")
display:Select("look", "None")
ok(cvars.Contrast == "55" and cvars.Brightness == "50", "restore still returns the original values")

-- Refusal: nothing half-applied
refuse.Brightness = true
display:Select("look", "vivid")
ok(cvars.Contrast == "55" and cvars.Brightness == "50", "refused look leaves both values as they were")
ok((display:GetState("look")) == "None" and next(R.GetDB().graphicsDisplay.look.backup) == nil, "no stale backup after a refusal")
refuse.Brightness = nil
locked.maxFPS = true
display:Select("fps", "100")
ok(cvars.maxFPS == "150", "a locked setting is not written")
locked.maxFPS = nil

-- Combat: deferred, last choice wins
M.combat = true
display:Select("fps", "240"); display:Select("fps", "144")
ok(cvars.maxFPS == "150", "nothing written in combat")
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(cvars.maxFPS == "144", "applied after combat (last choice)")
display:Select("fps", "None")

-- A choice saved by 0.12.0 that no longer exists is not selectable
display:Select("fps", "120")
ok(cvars.maxFPS == "150", "120 is no longer an option")

-- Grass density: medium (128) and full (256) share one backup
local commands = R.modules.graphicsCommands
commands:SelectImageOption("mediumGrass", true)
ok(cvars.groundEffectDensity == "128" and (commands:GetImageOptionState("mediumGrass")) == true, "medium grass writes 128")
ok((commands:GetCommandState("groundEffectDensity")) == false, "the full row is not shown as on")
commands:SelectCommand("groundEffectDensity", true)
ok(cvars.groundEffectDensity == "256" and (commands:GetImageOptionState("mediumGrass")) == false, "full replaces medium")
commands:SelectImageOption("mediumGrass", true)
ok(cvars.groundEffectDensity == "128", "and back to medium")
commands:SelectImageOption("mediumGrass", false)
ok(cvars.groundEffectDensity == "32", "turning it off restores the player's own density (32)")
ok(cvars.groundEffectDist == "160" and cvars.groundEffectFade == "70", "other grass values untouched")
commands:SelectCommand("weatherDensity", true)
ok(cvars.weatherDensity == "3" and (commands:GetCommandState("weatherDensity")) == true, "weather density command")
commands:SelectCommand("weatherDensity", false)
ok(cvars.weatherDensity == "2", "weather density restored")
for _, entry in ipairs(commands.entries) do
    if entry.name:find("groundEffectD") then ok(entry.description:find("HEAVY", 1, true), entry.name .. " is marked as heavy") end
end

-- Presets
ok(graphics and R.GetDB().graphics.preset == "None", "no preset at start")
graphics:SelectPreset("Clarity + FPS")
ok(R.GetDB().graphics.preset == "None", "the retired fourth preset cannot be selected")
local expect = {
    Performance = { graphicsShadowQuality = "1", graphicsComputeEffects = "1", graphicsLightMode = "0", graphicsSSAO = "0", graphicsSpellDensity = "0", graphicsViewDistance = "5" },
    Balanced = { graphicsShadowQuality = "2", graphicsComputeEffects = "3", graphicsLightMode = "1", graphicsSSAO = "2", graphicsSpellDensity = "0", graphicsViewDistance = "7" },
    Quality = { graphicsShadowQuality = "3", graphicsComputeEffects = "3", graphicsLightMode = "2", graphicsSSAO = "3", graphicsPBRLiquidDetail = "2", graphicsViewDistance = "9" },
}
for _, name in ipairs({ "Performance", "Balanced", "Quality" }) do
    graphics:SelectPreset(name)
    local good = R.GetDB().graphics.preset == name
    for cvar, value in pairs(expect[name]) do
        if cvars[cvar] ~= value then good = false; io.write("  " .. name .. " " .. cvar .. " = " .. tostring(cvars[cvar]) .. ", wanted " .. value .. "\n") end
    end
    ok(good, name .. " preset values")
    ok(cvars.graphicsProjectedTextures == "1", name .. " keeps projected textures on")
end
ok(tonumber(cvars.graphicsShadowQuality) < 5 and tonumber(cvars.graphicsComputeEffects) < 4 and tonumber(cvars.graphicsLightMode) < 3,
    "Quality stays below the top step of shadows, compute effects and secondary lighting")
graphics:SelectPreset("None")
ok(cvars.graphicsShadowQuality == "2" and cvars.graphicsComputeEffects == "2" and cvars.graphicsViewDistance == "7", "presets restore the player's own values")
-- The saved details of the last preset: a whole one is printed, a damaged one never stops the command.
local printed = 0
local realPrint = R.Print
R.Print = function(text) if type(text) ~= "string" then error("not a text") end printed = printed + 1 end
ok(pcall(graphics.PrintDetails, graphics) and printed > 10, "the last preset's details are listed (" .. printed .. " lines)")
for name, report in pairs({ empty = {}, text = "x", ["no name"] = { settings = {} }, ["odd rows"] = { requested = "Quality",
    settings = { 5, {}, { cvar = "unknown" }, { cvar = "graphicsSSAO", value = {}, result = 3 } } } }) do
    R.GetDB().graphics.report = report
    printed = 0
    ok(pcall(graphics.PrintDetails, graphics) and printed > 0, "damaged details (" .. name .. ") are skipped")
end
R.GetDB().graphics.report = nil
R.Print = realPrint
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
