-- Usage: lua test_dark_hidden.lua <addon dir>
-- Dark Mode on art another option hides (1.6.0). Forever can fold a texture's own alpha into the
-- alpha GetVertexColor returns: Dark Mode must not keep that 0 as the art's colour, or the bag
-- bar's frame stays invisible after "Hide bag bar art" and Dark Mode are both off.
local dir = arg[1]
package.path = arg[0]:gsub("[^/\\]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
local bags = M.New("Frame", "BagsBar", UIParent)
_G.BagsBar = bags
bags.BorderArt = M.New("Texture", "BagsBorder", bags, { atlas = "UI-HUD-ActionBar-Frame" })
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever"); M.Fire("PLAYER_LOGIN"); M.Flush()
M.alphaInVertex = true
local db, art = R.GetDB(), bags.BorderArt
db.hud.hideBagArt = true; R.ApplySection("hud"); M.Flush()
ok(art._alpha == 0, "bag bar art hidden")
db.appearance.enabled, db.appearance.actions = true, true; R.ApplySection("appearance"); M.Flush()
ok(art._color[1] < 0.5, "and darkened (" .. tostring(art._color[1]) .. ")")
ok(art._color[4] == 1, "its colour keeps a full alpha (" .. tostring(art._color[4]) .. ")")
db.hud.hideBagArt = false; R.ApplySection("hud"); M.Flush()
db.appearance.enabled = false; R.ApplySection("appearance"); M.Flush()
ok(art._alpha == 1, "both off: shown again")
ok(art._color[1] == 1 and art._color[4] == 1, "with Blizzard's own colour, fully visible (" .. table.concat(art._color, ",") .. ")")
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)