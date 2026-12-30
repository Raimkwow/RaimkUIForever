-- Usage: lua test_profiles_damaged.lua <addon dir>
-- Profiles from a damaged settings file (Profiles.lua, 1.6.0): entries that are not profiles are
-- dropped, and every profile action keeps working.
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
RaimkUIForeverDB = { profiles = { Default = { frames = { enabled = true } }, Broken = 5, Empty = "", [7] = {}, Raid = { auras = { squareIcons = true } } },
    profileKeys = { ["Someone - Realm"] = 3, ["Other - Realm"] = "Raid" } }
M.Fire("ADDON_LOADED", "RaimkUIForever"); M.Fire("PLAYER_LOGIN"); M.Flush()
local names = table.concat(R.ProfileNames(), ",")
ok(names == "Default,Raid", "only real profiles are listed (" .. names .. ")")
for _, step in ipairs({
    { "use Raid", function() R.UseProfile("Raid") end },
    { "use a broken one", function() R.UseProfile("Broken") end },
    { "copy", function() R.CopyProfile("Raid") end },
    { "create", function() R.CreateProfile("New", true) end },
    { "delete", function() R.DeleteProfile("New") end },
    { "reset", function() R.ResetProfile() end },
    { "save", function() R.SaveProfile() end },
}) do
    local fine, err = pcall(step[2])
    ok(fine, step[1] .. " works" .. (fine and "" or (": " .. tostring(err))))
end
ok(next(R.errors) == nil, "no warnings")
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)