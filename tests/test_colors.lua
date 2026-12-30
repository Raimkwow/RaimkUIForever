-- Usage: texlua test_colors.lua <addon dir>
-- 0.10.48: a tinted health bar (Class color / NPC reaction) uses the neutral fill; without a
-- public colour it keeps Blizzard's colour and the green fill. Also in combat.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
local target = M.BuildTargetFrame("TargetFrame")
M.BuildTargetFrame("FocusFrame")
M.Sandbox()
M.LoadAddon(dir)
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
M.Fire("PLAYER_LOGIN"); M.Flush()
local frames = RaimkUIForever.modules.frames
local failures = 0
local function ok(c, msg) io.write((c and "ok   " or "FAIL: ") .. msg .. "\n"); if not c then failures = failures + 1 end end
local fill = target.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar.HealthBarTexture
local function File() return tostring(fill._file) end
local rec = frames.units.target
io.write("-- target health colour: " .. tostring(rec.classColor and rec.classColor.status) .. "; fill " .. File() .. "\n")
ok(rec.classColor.status == "Hostile NPC", "hostile NPC gets the reaction colour")
ok(File():match("target%-health%-neutral%.tga$"), "tinted health uses the neutral fill")
ok(fill._color[1] == 1 and fill._color[2] == 0 and fill._color[3] == 0, "neutral fill tinted red")

-- No public reaction: Blizzard's colour and the green fill come back, also in combat.
M.combat = true
M.reactionSecret = true
frames:QueueRefresh("target"); M.Flush()
ok(not File():match("neutral"), "restricted reaction in combat: back to the green fill")
M.reactionSecret = nil; M.reaction = 4
frames:QueueRefresh("target"); M.Flush()
ok(File():match("target%-health%-neutral%.tga$") and rec.classColor.status == "Neutral NPC",
    "neutral NPC in combat: neutral fill again, tinted yellow")
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()

-- Blizzard recolours the bar itself (its own hook path): the fill follows.
M.reactionSecret = true
target.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar:SetStatusBarColor(0, 1, 0, 1); M.Flush()
ok(not File():match("neutral"), "Blizzard recolour with no public reaction: green fill")
M.reactionSecret = nil; M.reaction = 2

-- Disable: native green fill and colour.
frames:QueueRefresh("target"); M.Flush()
RaimkUIForeverDB.frames.enabled = false
frames:Apply(); M.Flush()
ok(not File():match("RaimkUIForever"), "disable: native fill (no addon texture)")
io.write(string.format("-- %d failures\n", failures))
os.exit(failures == 0 and 0 or 1)
