-- Usage: texlua test_target.lua <addon dir>
-- RaimkUIForever target/focus redesign tests (0.10.42), run outside the game.
-- 1) Smoke: whole TOC loads, login runs, no warnings, no stray globals.
-- 2) Geometry: the addon never sizes/anchors a protected piece (health container,
--    health bar, mana bar), in or out of combat, target and focus.
-- 3) Art fit: outline, portrait, strip and glow moved -2,-1 onto the native bars;
--    mana mask moved onto the moved mana slot; native minus art not moved.
-- 4) Combat: Blizzard's in-combat CheckClassification -> "re-applied", art kept.
-- 5) Threat glow split and suppression; native glow comes back when the option is off.
-- 6) Disable: everything back to native.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function out(s) io.write(s .. "\n") end
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; out("FAIL: " .. msg) else out("ok   " .. msg) end
end
print = function() end -- the addon's chat output

M.alphaInVertex = true -- worst case seen in game (0.10.47): the copy must stay opaque anyway
local target = M.BuildTargetFrame("TargetFrame")
local focus = M.BuildTargetFrame("FocusFrame")
M.Sandbox()
local loaded, err = pcall(M.LoadAddon, dir)
ok(loaded, "TOC loads without errors " .. (loaded and "" or tostring(err)))
if not loaded then os.exit(1) end
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
M.Fire("PLAYER_LOGIN"); M.Flush()
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
local allowed = { RaimkUIForever = true, RaimkUIForeverDB = true,
    SLASH_RAIMKUIFOREVER1 = true, SLASH_RAIMKUIFOREVER2 = true, SLASH_RAIMKUIFOREVER3 = true }
local stray = {}
for k in pairs(M.newGlobals) do if not allowed[k] then stray[#stray + 1] = k end end
table.sort(stray)
ok(#stray == 0, "no stray globals" .. (#stray > 0 and (": " .. table.concat(stray, ", ")) or ""))
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings at login " .. table.concat(errs, " | "))
local tocVersion = assert(io.open(dir .. "/RaimkUIForever.toc")):read("*a"):match("## Version: ([%d%.]+)")
ok(R.version == tocVersion, "Core.lua version matches the .toc (" .. tostring(R.version) .. " / " .. tostring(tocVersion) .. ")")
local frames = R.modules.frames
ok(frames.status.target == "Frame Retail Style applied", "target styled out of combat (" .. tostring(frames.status.target) .. ")")
ok(frames.status.focus == "Frame Retail Style applied", "focus styled out of combat (" .. tostring(frames.status.focus) .. ")")

local function AddonProtectedWrites()
    local list = {}
    for _, e in ipairs(M.log) do if not e.blizzard then list[#list + 1] = e.object .. ":" .. e.method end end
    return list
end
local function Parts(root)
    local c, main = root.TargetFrameContainer, root.TargetFrameContent.TargetFrameContentMain
    return c, main, main.HealthBarsContainer, main.HealthBarsContainer.HealthBar, main.ManaBar
end
local function Native(root)
    local _, _, hbc, bar, mana = Parts(root)
    local p1, p2, p3 = hbc._points[1], bar._points[1], mana._points[1]
    return hbc._w == 126 and hbc._h == 15 and #hbc._points == 1 and p1[1] == "BOTTOMRIGHT" and p1[3] == "LEFT"
        and p1[4] == 147 and p1[5] == -9 and #bar._points == 1 and p2[4] == 0 and p2[5] == 3
        and bar._w == 126 and bar._h == 20 and mana._w == 134 and #mana._points == 1
        and p3[1] == "TOPRIGHT" and p3[3] == "BOTTOMRIGHT" and p3[4] == 4 and p3[5] == -1
end
local function At(obj, point, x, y)
    local p = obj._points[1]
    return #obj._points == 1 and p[1] == point and p[4] == x and p[5] == y
end
local function Shifted(root, shifted)
    local c, main, hbc, _, mana = Parts(root)
    local dx, dy = shifted and -2 or 0, shifted and -1 or 0
    return At(c.FrameTexture, "CENTER", dx, dy) and At(c.Portrait, "TOPRIGHT", -26 + dx, -19 + dy)
        and At(main.ReputationColor, "TOPRIGHT", -75 + dx, -25 + dy)
        and At(c.Flash, "CENTER", shifted and -2 or 0, shifted and 1 or 2)
end
local w = AddonProtectedWrites()
ok(#w == 0, "addon wrote no protected geometry out of combat" .. (#w > 0 and (": " .. table.concat(w, ", ")) or ""))
ok(Native(target) and Native(focus), "target/focus bars keep native Forever geometry")
local _, tmain, thbc = Parts(target)
local tmask, mmask = thbc.HealthBarMask, tmain.ManaBar.ManaBarMask
ok(tmask._w == 128 and tmask._h == 32 and At(tmask, "TOPLEFT", -1, 9), "health mask 128x32 at native -1,9 (= -1,+6 from bar)")
ok(At(mmask, "TOPLEFT", -57, 1), "mana mask moved +4,-2 onto the moved mana slot")
ok(Shifted(target, true) and Shifted(focus, true), "outline, portrait, name strip and glow moved -2,-1")
ok(thbc.HealthBar._fill == "REVERSE", "reverseTargetHealth still reverses the bar fill")
ok(target.TargetFrameContainer.FrameTexture._file ~= nil, "target outline replaced by Retail-style art")

-- Mana fill: our texture fills the moved slot, following the native fill.
local tmana = tmain.ManaBar
local function Copy()
    for _, region in ipairs(tmana._regions) do
        if region._name == "ManaBar.tex" then return region end
    end
end
local copy = Copy()
local function CopyOK(label)
    local fill = tmana.Texture
    local p1, p2 = copy and copy._points[1], copy and copy._points[2]
    local same = copy and copy._file == fill._file and copy._file ~= nil
        and table.concat(copy._uv or {}, ",") == table.concat(fill._uv or {0, 0, 0, 1, 1, 0, 1, 1}, ",")
        and copy._color[1] == fill._color[1] and copy._color[2] == fill._color[2] and copy._color[3] == fill._color[3]
        and (copy._color[4] or 1) == 1 and (copy._alpha or 1) == 1
    ok(copy and copy._shown and p1 and p1[1] == "TOPLEFT" and p1[2] == fill and p1[4] == 4 and p1[5] == -2
        and p2 and p2[1] == "BOTTOMRIGHT" and p2[2] == fill and p2[4] == 4 and p2[5] == -2 and same, label)
end
CopyOK("mana fill copy: on the slot (+4,-2 from the native fill), same file/crop/colour")
ok(tmana.Texture._alpha == 0, "native mana fill hidden under the copy (no 4-unit sliver with reversed bars)")
-- 1.3.0: something brings the native fill back (Forever colour writes reach its alpha) while
-- the target drinks: the next value change hides it again (the "step" at the moving end).
tmana.Texture._alpha = 1
tmana:SetValue(60)
ok(tmana.Texture._alpha == 0, "value change hides the native fill again (no step while regenerating)")
ok(copy and copy._masks and copy._masks[tmana.ManaBarMask], "mana fill copy cut by the moved mana mask")
ok(copy and copy._layer == "ARTWORK" and copy._sub == 1, "mana fill copy drawn just above the native fill, below the numbers")
ok(At(tmana.ManaBarText, "CENTER", 4, -2) and At(tmana.LeftText, "LEFT", 6, -2) and At(tmana.RightText, "RIGHT", -9, -2),
    "mana numbers centred on the slot")
tmana:SetValue(40)
CopyOK("mana fill copy follows a value change (crop copied)")
M.combat = true
tmana:SetStatusBarTexture("UI-HUD-UnitFrame-Target-PortraitOn-Bar-Rage"); tmana:SetStatusBarColor(1, 1, 1); M.Flush()
ok(tmana.Texture._file and tostring(tmana.Texture._file):match("target%-rage"), "power change in combat: native fill swapped to Retail-style rage")
CopyOK("power change in combat: copy follows the rage fill")
M.combat = false
tmana:SetStatusBarTexture("UI-HUD-UnitFrame-Target-PortraitOn-Bar-Mana"); tmana:SetValue(100); M.Flush()
CopyOK("back to mana, full bar")

-- Elite: wings re-anchored with the same offset after Blizzard places them.
M.classification = "elite"
target:CheckClassification(); M.Flush()
ok(At(target.TargetFrameContainer.BossPortraitFrameTexture, "TOPRIGHT", -2, 0), "elite wings moved -2,-1 (native 0,1)")
M.classification = "rare"
target:CheckClassification(); M.Flush()
ok(At(target.TargetFrameContainer.BossPortraitFrameTexture, "TOPRIGHT", 6, -8), "rare wings moved -2,-1 (native 8,-7)")
ok(Shifted(target, true) and Native(target), "rare: Retail-style art shifted, native bars")

-- Combat: body pull / aggro change. Blizzard reruns CheckClassification.
M.log = {}
M.combat = true
M.classification = "normal"
target:CheckClassification()
focus:CheckClassification()
local rec = frames.units.target
out("-- target combat layout: " .. tostring(rec.combatReassert))
out("-- focus combat layout: " .. tostring(frames.units.focus.combatReassert))
ok(type(rec.combatReassert) == "string" and rec.combatReassert:match("^re%-applied"), "target combat layout re-applied")
ok(type(frames.units.focus.combatReassert) == "string" and frames.units.focus.combatReassert:match("^re%-applied"),
    "focus combat layout re-applied")
w = AddonProtectedWrites()
ok(#w == 0, "addon wrote no protected geometry in combat" .. (#w > 0 and (": " .. table.concat(w, ", ")) or ""))
ok(tmask._w == 128 and tmask._h == 32, "health mask size re-applied in combat after Blizzard's UseAtlasSize")
ok(Native(target) and Shifted(target, true), "in combat: native bars and moved art, same as out of combat")
M.Flush()
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(frames.status.target == "Frame Retail Style applied", "target styled again after combat")
ok(Shifted(target, true) and Native(target), "after combat: unchanged")

-- Minus mob: native minus art, native bars, nothing moved.
M.log = {}; M.classification = "minus"
target:CheckClassification(); M.Flush()
frames:QueueRefresh("target"); M.Flush()
ok(#AddonProtectedWrites() == 0 and Native(target), "minus mob: native bars, no protected writes")
ok(Shifted(target, false), "minus mob: native art not moved")
ok(At(mmask, "TOPLEFT", -61, 3), "minus mob: mana mask back to native")
ok(copy and not copy._shown, "minus mob: mana fill copy hidden")
ok(tmana.Texture._alpha == 1, "minus mob: native mana fill visible again")

-- Outline changes in combat (body pull switching between a minus mob and a normal one).
M.combat = true; M.classification = "normal"
target:CheckClassification(); M.Flush()
ok(Shifted(target, true) and Native(target), "combat minus -> normal: art moved at once")
ok(rec and frames.units.target.combatReassert:match("^re%-applied"), "combat minus -> normal: re-applied")
M.classification = "minus"
target:CheckClassification(); M.Flush()
ok(Shifted(target, false) and At(mmask, "TOPLEFT", -61, 3), "combat normal -> minus: art back unmoved at once")
-- Same, if the game hides positions in combat: nothing is written half-way, no error.
M.secretGeometry = true; M.classification = "normal"
local okSwitch = pcall(target.CheckClassification, target); M.Flush()
ok(okSwitch and Shifted(target, false), "secret positions in combat: old art kept, no error")
M.secretGeometry = nil; M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(Shifted(target, true) and Native(target), "after combat: art fixed for the normal mob")
CopyOK("after combat: mana fill copy back on")
M.classification = nil

-- Restricted classification (secret value): Retail-style art still fits the bars.
M.classification = nil; M.restricted = true
target:CheckClassification(); M.Flush()
frames:QueueRefresh("target"); M.Flush()
ok(Shifted(target, true) and Native(target), "restricted classification: art moved, bars native")
out("-- restricted status: " .. tostring(frames.status.target))
M.restricted = nil
target:CheckClassification(); M.Flush()
frames:QueueRefresh("target"); M.Flush()

-- Threat glow split with Hide name background.
RaimkUIForeverDB.frames.hideNameBackground = true
frames:Apply(); M.Flush()
rec = frames.units.target
local flash, strip = target.TargetFrameContainer.Flash, tmain.ReputationColor
ok(rec.glowSplit == true, "threat glow split active with Hide name background")
local piece = rec.glowPieces and rec.glowPieces[1]
ok(piece and piece._points[1][2] == flash and piece._points[1][3] == "CENTER", "split pieces hang from the moved Flash CENTER")
ok(flash._alpha == 0 and strip._alpha == 0, "native Flash and name strip suppressed (alpha 0)")
ok(piece and (piece._color[4] or 1) == 1, "split glow pieces stay opaque while the native Flash is at alpha 0")
M.combat = true
flash:SetAtlas("UI-HUD-UnitFrame-Target-PortraitOn-InCombat", true); flash:SetAlpha(1); flash:Show()
ok(flash._alpha == 0, "Flash stays suppressed when Blizzard re-shows it in combat")
M.combat = false
RaimkUIForeverDB.frames.hideNameBackground = false
frames:Apply(); M.Flush()
ok(flash._alpha == 1, "Flash visible again when the option is off")
ok(strip._alpha == 1, "name strip visible again when the option is off")
RaimkUIForeverDB.frames.hideTargetGlow = true
frames:Apply(); M.Flush()
ok(flash._alpha == 0, "Hide target glow hides the Flash")
RaimkUIForeverDB.frames.hideTargetGlow = false
frames:Apply(); M.Flush()
ok(flash._alpha == 1, "Flash back after Hide target glow is off")

-- Disable: everything we set goes back to native.
M.classification = "elite"; target:CheckClassification(); M.Flush()
RaimkUIForeverDB.frames.enabled = false
frames:Apply(); M.Flush()
for _, record in pairs(frames.units) do frames:ApplyUnit(record) end
ok(tmask._w == 129 and tmask._h == 35 and tmask._atlas ~= nil, "disable restores native mask size and atlas")
ok(thbc.HealthBar._fill == "STANDARD", "disable restores native fill direction")
local c = target.TargetFrameContainer
ok(Native(target) and At(c.FrameTexture, "CENTER", 0, 0) and At(c.Portrait, "TOPRIGHT", -26, -19)
    and At(tmain.ReputationColor, "TOPRIGHT", -82, -26) and At(c.Flash, "CENTER", -1, 1),
    "disable: native bars and native art positions (Camelot OnLoad strip -82,-26, Flash -1,1)")
ok(At(mmask, "TOPLEFT", -61, 3), "disable: native mana mask")
ok(copy and not copy._shown, "disable: mana fill copy hidden")
ok(tmana.Texture._alpha == 1, "disable: native mana fill alpha restored")
ok(At(tmana.ManaBarText, "CENTER", 0, 0) and At(tmana.RightText, "RIGHT", -13, 0), "disable: native mana numbers")
ok(At(target.TargetFrameContainer.BossPortraitFrameTexture, "TOPRIGHT", 0, 1), "disable: native elite wings")

out(string.format("-- %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
