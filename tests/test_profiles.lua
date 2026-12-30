-- Usage: texlua test_profiles.lua <addon dir>
-- Profiles: Default always there, create (from current or defaults), switch, copy, reset,
-- delete rules, name cleaning, the 20-profile limit, per-character choice, options added
-- since a profile was saved, and keys older versions left in a profile.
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
local playerName = "Arrow"
_G.UnitName = function(unit) if unit == "player" then return playerName end return "Mob" end
_G.GetRealmName = function() return "Forever" end
_G.UnitGUID = function() return "Player-1-" .. playerName end
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
M.Fire("PLAYER_LOGIN"); M.Flush()
local db = R.GetDB()

ok(R.ActiveProfile() == "Default", "a new character uses Default")
ok(type(db.profiles.Default) == "table", "Default exists from the first login")
local names = R.ProfileNames()
ok(names[1] == "Default", "Default listed first")

-- Create from the current settings: the new profile starts as a copy and becomes active.
db.minimap.alpha = 0.5
local created = R.CreateProfile("  Raid  setup |cffff0000 ")
ok(created and R.ActiveProfile() == "Raid setup", "name cleaned (spaces, escape bars) and profile active")
ok(db.profiles["Raid setup"].minimap.alpha == 0.5, "created from the current settings")
ok(select(2, R.CreateProfile("raid SETUP")) ~= nil, "a second profile with the same name (any case) is refused")
ok(select(2, R.CreateProfile("   ")) ~= nil, "an empty name is refused")

-- Switch: settings swap and the old profile keeps what it had.
db.minimap.alpha = 0.7
ok(R.UseProfile("Default"), "switch back to Default")
ok(db.minimap.alpha == 0.5, "Default keeps the value it had when we left it")
ok(db.profiles["Raid setup"].minimap.alpha == 0.7, "the change was saved to the profile left")
ok(db.profileKeys[R.CharacterKey()] == nil, "Default is not stored as an explicit choice")
R.UseProfile("Raid setup")
ok(db.profileKeys[R.CharacterKey()] == "Raid setup", "this character remembers its profile")

-- A profile from defaults.
ok(R.CreateProfile("Clean", true) and db.minimap.alpha == 1, "created from defaults")

-- Copy another profile into the active one.
ok(R.CopyProfile("Raid setup") and db.minimap.alpha == 0.7, "copy brings the other profile's values")
ok(select(2, R.CopyProfile("Clean")) ~= nil, "copying the active profile onto itself is refused")

-- Reset.
db.minimap.alpha = 0.4
ok(R.ResetProfile() and db.minimap.alpha == 1 and db.profiles.Clean.minimap.alpha == 1, "reset to defaults, saved")

-- Delete rules.
ok(select(2, R.DeleteProfile("Default")) ~= nil, "Default cannot be deleted")
ok(select(2, R.DeleteProfile("Clean")) ~= nil, "the active profile cannot be deleted")
R.UseProfile("Default")
db.profileKeys["Other - Forever"] = "Raid setup"
ok(R.DeleteProfile("Raid setup"), "another profile can be deleted")
ok(db.profiles["Raid setup"] == nil and db.profileKeys["Other - Forever"] == nil, "characters on it fall back to Default")

-- The 20-profile limit.
local made = 0
for i = 1, 25 do if R.CreateProfile("P" .. i) then made = made + 1 end end
local count = 0
for _ in pairs(db.profiles) do count = count + 1 end
ok(count == 20, "no more than 20 profiles")

-- Options added after a profile was saved are filled in; keys from older versions are dropped.
db.profiles.Old = { minimap = { alpha = 0.6, scale = 1.3 }, frames = { targetHealthExtend = true },
    appearance = { borderTint = "gray" }, flyouts = { positions = { ["MainActionBar:3"] = { x = 1, y = 2 } } } }
db.profiles.P20 = nil
R.UseProfile("Old")
ok(db.minimap.alpha == 0.6, "old profile's own value kept")
ok(db.minimap.scale == nil and db.frames.targetHealthExtend == nil and db.appearance.borderTint == nil
    and db.flyouts.positions == nil, "keys older versions used are not brought back")
ok(type(db.flyouts.slots) == "table" and db.pvp.groupSize == 24, "sections added since are filled with defaults")

-- Another character on the same account starts on Default.
R.UseProfile("Default")
playerName = "Tv"
R.LoadProfile()
ok(R.ActiveProfile() == "Default", "a second character without a choice uses Default")
-- Logout saves the live settings into the active profile.
db.minimap.alpha = 0.9
M.Fire("PLAYER_LOGOUT")
ok(db.profiles.Default.minimap.alpha == 0.9, "logout saves the active profile")

io.write(string.format("\n%d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
