-- Usage: texlua test_resume.lua <addon dir>
-- 1.3.0 combat resume: after combat only the modules that deferred something run again
-- (before, any deferral re-ran every module over the whole UI right when looting). Also: Dark
-- Mode hooks only art textures for colour changes, and frame notes are not deferrals.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end

M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
-- An action bar: Blizzard's frame art (an art atlas) and a button icon (a plain file).
local bar = M.New("Frame", "MainActionBar", nil); _G.MainActionBar = bar
local frameArt = M.New("Texture", "BarArt", bar, { atlas = "ui-hud-actionbar-frame" })
local icon = M.New("Texture", "Icon", bar)
icon._file = 136243

M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
local db = R.GetDB()
db.frames.enabled = true
db.appearance.enabled, db.appearance.actions = true, true
M.Fire("PLAYER_LOGIN"); M.Flush()

-- Count how often each module runs.
local runs = {}
for name, module in pairs(R.modules) do
    for _, method in ipairs({ "Apply", "Resume" }) do
        local original = module[method]
        if type(original) == "function" then
            module[method] = function(self, ...) runs[name] = (runs[name] or 0) + 1; return original(self, ...) end
        end
    end
end
local function Reset() for k in pairs(runs) do runs[k] = nil end end
local SELF_RESUMING = { graphics = true, graphicsCommands = true, graphicsDisplay = true }
local function Others(except)
    local n = 0
    for name, count in pairs(runs) do if not except[name] and not SELF_RESUMING[name] then n = n + count end end
    return n
end

-- Dark Mode: the art is hooked for colour changes, the icon only for SetAtlas.
ok(rawget(frameArt, "SetVertexColor") ~= nil, "Dark Mode hooks colour changes on art")
ok(rawget(icon, "SetVertexColor") == nil and rawget(icon, "SetAtlas") ~= nil,
    "icon: only SetAtlas hooked (no hook on every range/mana recolour)")
local queued = 0
local appearance = R.modules.appearance
local realQueue = appearance.QueueTexture
appearance.QueueTexture = function(self, t) if t == icon then queued = queued + 1 end return realQueue(self, t) end
icon:SetVertexColor(0.4, 0.4, 0.4)
ok(queued == 0, "icon recolour costs nothing")
icon:SetAtlas("ui-hud-actionbar-iconframe")
ok(rawget(icon, "SetVertexColor") ~= nil, "a region that becomes art gets its colour hooks")
appearance.QueueTexture = realQueue
M.Flush()

-- A target change in combat: only the unit frames run afterwards, only for that unit.
M.combat = true
Reset()
M.Fire("PLAYER_TARGET_CHANGED"); M.Flush()
ok(R.pending == true and R.deferred.frames, "target change in combat waits for combat to end")
local frames = R.modules.frames
local applied = {}
local realApplyUnit = frames.ApplyUnit
frames.ApplyUnit = function(self, record) applied[record.key] = true; return realApplyUnit(self, record) end
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok((runs.frames or 0) >= 1, "frames resumed")
ok(Others({ frames = true }) == 0, "no other module re-ran after combat")
ok(applied.target and not applied.player, "only the target was styled again, not every unit")
ok(R.pending == false and next(R.deferred) == nil, "nothing left pending")
frames.ApplyUnit = realApplyUnit

-- A setting changed in combat still gets a full apply.
M.combat = true
Reset()
R.QueueApply(); M.Flush()
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok((runs.actionBars or 0) >= 1 and (runs.appearance or 0) >= 1 and (runs.frames or 0) >= 1, "settings change in combat: full apply after")

-- Two modules deferred: both resume, nothing else.
M.combat = true
Reset()
R.Defer("actionBars"); R.Defer("castBars")
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(runs.actionBars == 1 and runs.castBars == 1 and Others({ actionBars = true, castBars = true }) == 0, "only the deferred modules run")

-- A stance, form or bar page change in combat concerns the bars only, also after the fight.
for _, event in ipairs({ "UPDATE_SHAPESHIFT_FORM", "ACTIONBAR_PAGE_CHANGED" }) do
    M.combat = true
    Reset()
    M.Fire(event); M.Flush()
    M.combat = false
    M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
    ok((runs.hud or 0) == 1 and (runs.actionBars or 0) == 1, event .. " in combat: the bars are looked at once after it")
    ok(Others({ hud = true, actionBars = true, appearance = true }) == 0, event .. " in combat: the rest of the interface is left alone")
end
Reset()
M.Fire("UPDATE_SHAPESHIFT_FORM"); M.Flush()
ok((runs.hud or 0) == 1 and (runs.actionBars or 0) == 1 and Others({ hud = true, actionBars = true, appearance = true }) == 0,
    "out of combat: at once, and only the bars")

-- An unnamed deferral (older code path) is still a full apply.
Reset()
R.Defer(); M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok((runs.frames or 0) >= 1 and (runs.hud or 0) >= 1, "unnamed deferral: full apply")

-- Out of combat nothing pending: the end of combat does nothing at all.
Reset()
M.combat = true; M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(Others({}) == 0, "a pull with nothing deferred costs nothing when it ends")

-- A permanent note (no API for it) is not a deferral.
db.frames.hideNameBackground = true
R.QueueApply(); M.Flush()
local status = frames.status.target or ""
ok(not R.deferred.frames or not status:find("deferred", 1, true), "no deferral from informational notes (" .. status .. ")")

io.write(string.format("%d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
