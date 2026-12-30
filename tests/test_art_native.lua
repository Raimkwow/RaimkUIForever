-- Usage: lua test_art_native.lua <addon dir>
-- Unit frame art (Skin.lua, 1.6.0): Blizzard changes the target's outline while the game hides
-- reads of it (a dungeon); turning the frames off then gives back Blizzard's latest outline.
local dir = arg[1]
package.path = arg[0]:gsub("[^/\\]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
M.classification = "rare"
local target = M.BuildTargetFrame("TargetFrame")
M.BuildTargetFrame("FocusFrame")
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
M.Fire("PLAYER_LOGIN"); M.Flush()
target:CheckClassification(); M.Flush()
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
local outline = target.TargetFrameContainer.FrameTexture
ok(outline._atlas == nil and outline._file ~= nil, "styled: the rare outline is the addon's art")
M.classification, M.secretAtlas = "normal", true
target:CheckClassification(); M.Flush()
M.secretAtlas = nil
ok(outline._atlas == nil and outline._file ~= nil, "a normal target in a dungeon: still styled")
RaimkUIForeverDB.frames.enabled = false; R.ApplySection("frames"); M.Flush()
ok(outline._atlas == "UI-HUD-UnitFrame-Target-PortraitOn", "turned off: Blizzard's latest outline, not the rare one (" .. tostring(outline._atlas) .. ")")
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)