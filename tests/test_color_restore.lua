-- Usage: lua test_color_restore.lua <addon dir>
-- Class colours on a bar or name strip (FrameColors.lua, 1.6.0): turned off, the bar gets back
-- the colour it had, also when Blizzard has not painted it again since ours went on.
local dir = arg[1]
package.path = arg[0]:gsub("[^/\\]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever"); M.Fire("PLAYER_LOGIN"); M.Flush()
_G.UnitIsPlayer = function() return true end
_G.UnitClass = function() return "Mage", "MAGE" end
_G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
local strip = M.New("Texture", "Strip", UIParent)
strip:SetVertexColor(1, 1, 0, 1) -- Blizzard's neutral strip, painted before the option existed
local state = R.NewClassColorState(strip, "target", nil, true)
state:Apply(true, false)
ok(math.abs(strip._color[1] - 0.25) < 0.001 and math.abs(strip._color[3] - 0.92) < 0.001, "class colour on the strip")
state:Restore()
ok(strip._color[1] == 1 and strip._color[2] == 1 and strip._color[3] == 0, "turned off: Blizzard's yellow is back (" .. table.concat(strip._color, ",") .. ")")
local bar = M.New("StatusBar", "Bar", UIParent)
bar._fillTex = M.New("Texture", "BarFill", bar)
bar:SetStatusBarColor(0.1, 0.9, 0.1)
local barState = R.NewClassColorState(bar, "target")
barState:Apply(true, false)
ok(math.abs(bar._fillTex._color[1] - 0.25) < 0.001, "class colour on the bar")
barState:Restore()
ok(math.abs(bar._fillTex._color[1] - 0.1) < 0.001 and math.abs(bar._fillTex._color[2] - 0.9) < 0.001, "turned off: the bar's own green is back (" .. table.concat(bar._fillTex._color, ",") .. ")")
-- Blizzard paints the strip again while the game hides its colour from reads (a dungeon).
local hidden = false
local strip2 = M.New("Texture", "Strip2", UIParent)
local plainRead = strip2.GetVertexColor
function strip2:GetVertexColor() if hidden then return M.SECRET, M.SECRET, M.SECRET, M.SECRET end return plainRead(self) end
strip2:SetVertexColor(1, 0, 0, 1)
local state2 = R.NewClassColorState(strip2, "target", nil, true)
state2:Apply(true, false)
hidden = true
strip2:SetVertexColor(1, 1, 0) -- Blizzard: a new target, a neutral one
ok(math.abs(strip2._color[1] - 0.25) < 0.001, "class colour put back over Blizzard's new paint")
hidden = false
state2:Restore()
ok(strip2._color[1] == 1 and strip2._color[2] == 1 and strip2._color[3] == 0, "turned off: Blizzard's latest colour, not the older red (" .. table.concat(strip2._color, ",") .. ")")
-- The strip's own colour hidden when the option goes on: it waits for Blizzard's next paint.
local strip3 = M.New("Texture", "Strip3", UIParent)
local read3 = strip3.GetVertexColor
hidden = true
function strip3:GetVertexColor() if hidden then return M.SECRET, M.SECRET, M.SECRET, M.SECRET end return read3(self) end
strip3:SetVertexColor(0, 1, 0, 1)
local state3 = R.NewClassColorState(strip3, "target", nil, true)
state3:Apply(true, false)
ok(strip3._color[1] == 0 and strip3._color[2] == 1, "own colour unknown: the strip keeps it for now")
strip3:SetVertexColor(1, 1, 0) -- Blizzard: a new target
ok(math.abs(strip3._color[1] - 0.25) < 0.001, "after Blizzard's next paint: class colour on")
state3:Restore()
ok(strip3._color[1] == 1 and strip3._color[2] == 1 and strip3._color[3] == 0, "turned off: Blizzard's colour back (" .. table.concat(strip3._color, ",") .. ")")
hidden = false
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)