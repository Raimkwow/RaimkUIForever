-- Usage: texlua test_reload_hidden.lua <addon dir>
-- 1.2.0: /reload inside a dungeon with every hideable value hidden from the start (nothing ever
-- seen in public). The frame must stay whole Blizzard (never half-styled), keep retrying, and
-- style itself on its own once the game shows the values again.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
local target = M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
M.secretAll = true
M.Fire("PLAYER_LOGIN"); M.Flush(); M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
local frames = R.modules.frames
local applied = 0
for _, asset in pairs(frames.units.target.assets) do if asset.applied then applied = applied + 1 end end
local c = target.TargetFrameContainer
local main = target.TargetFrameContent.TargetFrameContentMain
local strip = main.ReputationColor._points[1]
ok(applied == 0 and c.FrameTexture._file == nil and c.FrameTexture._points[1][4] == 0
    and strip[4] == -82 and strip[5] == -26 and main.Name._justify ~= "LEFT",
    "everything hidden from the start: target is whole Blizzard (art, strip, name), not half-styled")
ok(tostring(frames.status.target):find("Native for now", 1, true) and frames.retryQueued,
    "it says why and keeps retrying: " .. tostring(frames.status.target))
M.secretAll = nil
for _ = 1, 3 do local list = M.timers; M.timers = {}; for _, fn in ipairs(list) do fn() end end
M.Flush()
ok(frames.status.target == "Frame Retail Style applied" and c.FrameTexture._file ~= nil,
    "styles itself once the game shows the values: " .. tostring(frames.status.target))
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
