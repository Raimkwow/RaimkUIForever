-- Usage: texlua test_compat.lua <addon dir> <interface number> <expected: on|off>
-- The addon keeps working on later 1.60.x patches and switches itself off on a new minor version.
local dir, interface, expected = arg[1], tonumber(arg[2]), arg[3]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
_G.GetBuildInfo = function() return "1.60.x", "70999", "Dec 1 2026", interface end
M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
R.GetDB().frames.enabled = true
M.Fire("PLAYER_LOGIN"); M.Flush()
local on = R.compatible == true
local styled = R.modules.frames.status.target == "Frame Retail Style applied"
local good = (expected == "on") == on and (expected == "on") == styled
io.write(string.format("%s interface %d: compatible %s, target styled %s, untested %s\n", good and "ok  " or "FAIL",
    interface, tostring(on), tostring(styled), tostring(R.untested)))
os.exit(good and 0 or 1)
