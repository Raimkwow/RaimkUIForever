-- Usage: texlua test_light.lua <addon dir>
-- What the addon costs (1.6.0): the options panel makes its hidden pieces only when needed and
-- refreshes only the page on screen (menu counts stay right for all), and a target change or a
-- full apply leaves little for the game to clean up. Limits are well above today's figures.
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
local bar = M.New("Frame", "MainActionBar", nil); _G.MainActionBar = bar
local art = {}
for i = 1, 100 do art[i] = M.New("Texture", "Art" .. i, bar, { atlas = "ui-hud-actionbar-iconframe" }) end
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
local db = R.GetDB()
db.frames.enabled, db.appearance.enabled = true, true
M.Fire("PLAYER_LOGIN"); M.Flush()

local function Garbage(n, fn)
    fn(); M.Flush(); fn(); M.Flush()
    collectgarbage("collect"); collectgarbage("stop")
    local before = collectgarbage("count")
    for _ = 1, n do fn(); M.Flush() end
    local each = (collectgarbage("count") - before) / n
    collectgarbage("restart")
    return each
end
local target = Garbage(20, function() M.Fire("PLAYER_TARGET_CHANGED") end)
ok(target < 45, string.format("a target change leaves %.0f KB (limit 45)", target))
local apply = Garbage(10, function() R.ApplyAll() end)
-- The watched mode allocates on its own: 66 to 134 KB for the same version.
local limit = os.getenv("RAIMK_WATCHED") and 200 or 100
ok(apply < limit, string.format("a full apply leaves %.0f KB (limit %d)", apply, limit))

-- Shared Dark Mode hooks still follow Blizzard's own recolours, texture by texture.
ok(art[1]._desat == 1 and art[2]._desat == 1, "Dark Mode tints the bar art")
art[1]:SetVertexColor(0.3, 0.6, 0.9); M.Flush()
ok(art[1]._color[1] == art[2]._color[1], "a texture Blizzard recolours is tinted again")
db.appearance.enabled = false; R.ApplySection("appearance"); M.Flush()
ok(math.abs(art[1]._color[3] - 0.9) < 0.001 and art[2]._color[1] == 1, "off: each texture gets its own native colour back")

-- The panel.
local made, new = 0, M.New
M.New = function(...) made = made + 1; return new(...) end
R.OpenOptions(); M.Flush()
ok(made > 0 and made < 3500, "opening the panel makes " .. made .. " pieces (limit 3500; it was 4500)")
local panel = RaimkUIForeverOptions
local nav = {}
local function Walk(o, visit) for _, child in ipairs(o._children) do visit(child); Walk(child, visit) end end
Walk(panel, function(o) if rawget(o, "SetCount") then nav[#nav + 1] = o end end)
ok(#nav == 11, "eleven pages in the menu")
local function Count(button)
    local value
    for _, region in ipairs(button._regions) do if region._kind == "FontString" then value = region._text end end
    return tonumber(value) or 0
end
local frames = Count(nav[1])
nav[2]._scripts.OnClick(nav[2]); M.Flush()
db.frames.showLevels = not db.frames.showLevels
R.RefreshOptions()
ok(Count(nav[1]) == frames + (db.frames.showLevels and 1 or -1), "the menu counts a page that is not on screen")
for _, button in ipairs(nav) do button._scripts.OnClick(button); M.Flush() end
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "every page opens without warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)