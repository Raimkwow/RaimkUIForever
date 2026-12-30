-- Usage: texlua test_small_frames.lua <addon dir>
-- 1.2.1: target of target, focus target and pet, the frames the simulator did not have.
-- With 1.2.0 they failed with "Compat.lua:113: table index is nil" and stayed Blizzard's.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
local tot = M.BuildSmallFrame("TargetFrameToT")
local fot = M.BuildSmallFrame("FocusFrameToT")
local pet = M.BuildPetFrame()
M.Sandbox()
local loaded, err = pcall(M.LoadAddon, dir)
ok(loaded, "TOC loads " .. (loaded and "" or tostring(err)))
if not loaded then os.exit(1) end
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
local frames = R.modules.frames
local function Check(label)
    for _, key in ipairs({"targettarget", "focustarget", "pet"}) do
        local st = tostring(frames.status[key])
        ok(not st:find("deferred", 1, true) and not st:find("failed", 1, true) and not st:find("Native for now", 1, true)
            and frames.units[key] and frames.units[key].active, label .. ": " .. key .. " styled (" .. st .. ")")
    end
end
M.Fire("PLAYER_LOGIN"); M.Flush(); M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
Check("login")
ok(PetFrameHealthBar._h == 10 and PetFrameManaBar._w == 74, "pet bars at the addon's size")
-- 1.2.3: target of target / focus target bars inside the small outline (Mainline values).
local function At(o, point, rel, rp, x, y)
    local a = o._points[1]
    return #o._points == 1 and a[1] == point and a[2] == rel and a[3] == rp and a[4] == x and a[5] == y
end
local function ToTStyled(t)
    return t.HealthBar._w == 70 and t.HealthBar._h == 10 and At(t.HealthBar, "BOTTOMRIGHT", t, "RIGHT", -6, -2.5)
        and At(t.HealthBar.HealthBarMask, "TOPLEFT", t.HealthBar, "TOPLEFT", -29, 3)
        and t.ManaBar._w == 74 and t.ManaBar._h == 7 and At(t.ManaBar, "TOPLEFT", t.HealthBar, "BOTTOMLEFT", -4, -1)
        and At(t.ManaBar.ManaBarMask, "TOPLEFT", t.ManaBar, "TOPLEFT", -27, 4)
end
local function ToTNative(t)
    return t.HealthBar._h == 11 and At(t.HealthBar, "BOTTOMRIGHT", t, "RIGHT", -5, -4)
        and At(t.HealthBar.HealthBarMask, "TOPLEFT", t.HealthBar, "TOPLEFT", -28, 3)
        and t.ManaBar._w == 78 and At(t.ManaBar, "TOPLEFT", t.HealthBar, "BOTTOMLEFT", -3, -1)
end
ok(ToTStyled(tot) and ToTStyled(fot), "target of target and focus target bars fit the small outline")
-- 1.2.2: the pet's red glows hug the outline (Retail offsets), not Forever's own anchor.
local function Glow(region, tlx, tly, brx, bry)
    local a, b = region._points[1], region._points[2]
    return #region._points == 2 and a[1] == "TOPLEFT" and a[2] == PetFrameTexture and a[4] == tlx and a[5] == tly
        and b[1] == "BOTTOMRIGHT" and b[2] == PetFrameTexture and b[4] == brx and b[5] == bry
end
local function Native(region)
    local a = region._points[1]
    return #region._points == 1 and a[1] == "TOPLEFT" and a[2] == PetFrame and a[4] == 0 and a[5] == 0
end
ok(Glow(PetFrameFlash, 1, 0, -5, 2), "pet combat glow pinned to the outline (Retail 114x47 at 1,0)")
ok(Glow(PetAttackModeTexture, 0, 1, 0, 1), "pet attack-mode glow pinned to the outline (Retail 120x49 at 0,1)")
-- Hide names / levels options touch pieces small frames do not have.
RaimkUIForeverDB.frames.showNames = false; RaimkUIForeverDB.frames.showLevels = false
frames:Apply(); M.Flush()
Check("names and levels hidden")
ok(tot.Name._alpha == 0, "target of target name hidden")
RaimkUIForeverDB.frames.showNames = true; RaimkUIForeverDB.frames.showLevels = true
frames:Apply(); M.Flush()
ok(tot.Name._alpha == 1, "target of target name back")
-- Every value hidden by the game.
M.secretAll = true
frames:Apply(); M.Flush()
Check("all hidden")
RaimkUIForeverDB.frames.enabled = false
frames:Apply(); M.Flush()
local p = PetFrameHealthBar._points[1]
ok(PetFrameHealthBar._h == 11 and PetFrameManaBar._w == 77 and p[1] == "BOTTOMLEFT" and p[4] == 3 and p[5] == -5,
    "all hidden, disabled: pet bars back at Blizzard's values")
ok(Native(PetFrameFlash) and Native(PetAttackModeTexture), "all hidden, disabled: pet glows back at Blizzard's anchor")
ok(ToTNative(tot) and ToTNative(fot), "all hidden, disabled: target of target bars back at Forever's values")
RaimkUIForeverDB.frames.enabled = true
M.secretAll = nil
frames:Apply(); M.Flush()
Check("enabled again")
ok(Glow(PetFrameFlash, 1, 0, -5, 2) and Glow(PetAttackModeTexture, 0, 1, 0, 1), "enabled again: glows pinned")
ok(ToTStyled(tot), "enabled again: target of target bars fit")
-- An outline with no atlas (nil, a file texture) is not "hidden": the unit must not wait for good.
tot.FrameTexture._atlas = nil
local totRecord = frames.units.targettarget
if totRecord.assets[tot.FrameTexture] then totRecord.assets[tot.FrameTexture].atlas = nil; totRecord.assets[tot.FrameTexture].applied = false end
frames:Apply(); M.Flush()
ok(not tostring(frames.status.targettarget):find("Native for now", 1, true),
    "outline without atlas: not treated as hidden (" .. tostring(frames.status.targettarget) .. ")")
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
