-- Usage: texlua test_unitframes.lua <addon dir>
-- Per-file checks for Modules/UnitFrames (0.11.0):
-- 1) Load order: every UF.X a file reads while loading is defined by an earlier file,
--    and every UF.X read anywhere is defined somewhere.
-- 2) Option rows (hide threat %, names, levels) hide with alpha 0 and come back.
-- 3) Reverse target bars: Reverse on, Standard back.
-- 4) /ruif status prints the unit frame lines.
-- 5) Bar events only re-run the bar modules (0.11.5).
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end

-- 1) static load order
local order = {"Parts", "Layouts", "Skin", "Glow", "Bars", "Engine", "Status"}
local defined, all, reads = {}, {}, {}
for i, name in ipairs(order) do
    local src = assert(io.open(dir .. "/Modules/UnitFrames/" .. name .. ".lua")):read("*a")
    -- reads at load time: top-level "local a, b = UF.a, UF.b" imports (may span lines)
    for block in src:gmatch("\nlocal [%w_, ]+ =%s*(UF%.[%w_%., \r\n]+)") do
        for field in block:gmatch("UF%.([%w_]+)") do
            ok(defined[field] ~= nil, name .. ".lua imports UF." .. field .. " from an earlier file")
        end
    end
    for field in src:gmatch("UF%.([%w_]+)%s*=[^=]") do defined[field] = defined[field] or i; all[field] = true end
    for lhs in src:gmatch("\n(UF%.[%w_%., ]+)=[^=]") do -- UF.a, UF.b = ...
        for field in lhs:gmatch("UF%.([%w_]+)") do defined[field] = defined[field] or i; all[field] = true end
    end
    local ctor = src:match("\nlocal UF = (%b{})")
    for field in (ctor or ""):gmatch("([%w_]+)%s*=") do defined[field] = defined[field] or i; all[field] = true end
    for field in src:gmatch("function UF%.([%w_]+)") do defined[field] = defined[field] or i; all[field] = true end
    for field in src:gmatch("UF%.([%w_]+)") do reads[field] = name end
end
for field, file in pairs(reads) do ok(all[field], "UF." .. field .. " (read in " .. file .. ".lua) is defined") end

-- 2-4) runtime
local lines = {}
print = function(s) lines[#lines + 1] = tostring(s) end
local target = M.BuildTargetFrame("TargetFrame")
M.BuildTargetFrame("FocusFrame")
M.Sandbox()
M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
M.Fire("PLAYER_LOGIN"); M.Flush()
local db = R.GetDB().frames -- the active profile
db.hideTargetThreat, db.hideTargetName, db.showLevels = false, false, true
R.ApplyAll(); M.Flush()
ok(R.UF and R.modules.frames == R.UF.module, "one module object shared by the seven files")
local main = target.TargetFrameContent.TargetFrameContentMain
local threat = target.TargetFrameContent.TargetFrameContentContextual.NumericalThreat
local function Toggle(field, value, region, label)
    local before = region:GetAlpha()
    db[field] = value; R.ApplyAll(); M.Flush()
    ok(region:GetAlpha() == 0, label .. " hidden")
    db[field] = not value; R.ApplyAll(); M.Flush()
    ok(region:GetAlpha() == before, label .. " back to " .. tostring(before))
end
Toggle("hideTargetThreat", true, threat, "threat percentage")
Toggle("hideTargetName", true, main.Name, "target name")
Toggle("showLevels", false, main.LevelText, "target level")
db.reverseTargetHealth = true; R.ApplyAll(); M.Flush()
local bar = target.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar
ok(bar:GetFillStyle() == Enum.StatusBarFillStyle.Reverse, "reverse target bars on")
db.reverseTargetHealth = false; R.ApplyAll(); M.Flush()
ok(bar:GetFillStyle() ~= Enum.StatusBarFillStyle.Reverse, "reverse target bars off")
lines = {}
SlashCmdList.RAIMKUIFOREVER("status")
local text = table.concat(lines, "\n")
ok(text:find("target: Frame Retail Style applied", 1, true), "status prints the target line")
ok(text:find("target Health color:", 1, true), "status prints the health colour")
-- 5) Bar events (stance, page, vehicle) re-run only the bar modules; world entry runs all.
local frames = R.modules.frames
local barCalls, realApply = 0, R.modules.actionBars.Apply
R.modules.actionBars.Apply = function(self) barCalls = barCalls + 1; return realApply(self) end
for _, event in ipairs({"UPDATE_SHAPESHIFT_FORM", "ACTIONBAR_PAGE_CHANGED", "UPDATE_VEHICLE_ACTIONBAR", "UPDATE_OVERRIDE_ACTIONBAR"}) do
    local before, bars = frames.layoutPasses, barCalls
    M.Fire(event); M.Flush()
    ok(frames.layoutPasses == before and barCalls == bars + 1, event .. ": bars re-applied, unit frames left alone")
end
local before, bars = frames.layoutPasses, barCalls
M.combat = true; M.Fire("UPDATE_SHAPESHIFT_FORM"); M.Flush()
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(frames.layoutPasses == before and barCalls == bars + 1, "a bar event in combat: the bars are caught up after it, unit frames left alone")
before = frames.layoutPasses
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
ok(frames.layoutPasses > before, "entering the world still applies everything")
R.modules.actionBars.Apply = realApply
-- 6) Loading screen: reads restricted outside combat (hearthstone, Deeprun Tram). Since 1.2.0
--    every piece's native value is known (Blizzard's source or an earlier public read), so the
--    frame stays styled instead of waiting or falling back to native.
M.secretAfterLoading = true
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
ok(frames.pendingUnits.target == nil and frames.units.target.active and frames.units.target.art.applied,
    "restricted reads after a loading screen: target stays styled: " .. tostring(frames.status.target))
ok(not frames.retryQueued, "no retries needed")
local swapped = 0
for _, asset in pairs(frames.units.target.assets) do if asset.applied then swapped = swapped + 1 end end
ok(swapped > 0, "our textures stay on (" .. swapped .. ")")
M.secretAfterLoading = false
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
ok(frames.pendingUnits.target == nil and frames.status.target == "Frame Retail Style applied",
    "readable again: " .. tostring(frames.status.target))
-- A piece whose native value was never seen and has no known value still defers (and the
-- Blocked() fallback sends that unit back to native, whole). A fresh layout state shows it:
M.secretAfterLoading = true
local probe = M.New("Texture", "Probe", nil)
local okSet, why = R.NewLayoutState():Set({{probe, "width", 10}})
ok(okSet == false and tostring(why):find("Cannot snapshot", 1, true), "unknown native value: deferred (" .. tostring(why) .. ")")
M.secretAfterLoading = false
-- 7) Heal prediction uses our neutral health fill, so the incoming heal fills the slot like health.
local fills = R.UnitFrameArt.fills
ok(fills["ui-hud-unitframe-player-portraiton-bar-health-status"] == fills["ui-hud-unitframe-player-portraiton-bar-health"]:gsub("health%.tga$", "health-neutral.tga")
    and fills["ui-hud-unitframe-target-portraiton-bar-health-status"] ~= nil, "heal prediction takes the neutral health fill")
R.errors = {}
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
