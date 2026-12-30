-- Usage: texlua test_dungeon_art.lua <addon dir>
-- 1.1.3: in dungeons the client keeps the anchors of the target art secret even out of
-- combat ("Art: Cannot snapshot points (step 6): GetPoint restricted"), and the target went
-- back to native for good. The art now uses Blizzard's known anchors (Forever 1.60.1.70938)
-- as its native baseline, so it is styled anyway and turning the style off puts it back.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function out(s) io.write(s .. "\n") end
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; out("FAIL: " .. msg) else out("ok   " .. msg) end
end
print = function() end
local target = M.BuildTargetFrame("TargetFrame")
local focus = M.BuildTargetFrame("FocusFrame")
M.Sandbox()
local loaded, err = pcall(M.LoadAddon, dir)
ok(loaded, "TOC loads " .. (loaded and "" or tostring(err)))
if not loaded then os.exit(1) end
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
local function At(obj, point, rel, x, y)
    local p = obj._points[1]
    return #obj._points == 1 and p[1] == point and (rel == nil or p[2] == rel) and p[4] == x and p[5] == y
end
local function Pieces(root)
    local c, main = root.TargetFrameContainer, root.TargetFrameContent.TargetFrameContentMain
    return c, main, main.ManaBar
end
local function Styled(root)
    local c, main, mana = Pieces(root)
    return At(c.FrameTexture, "CENTER", c, -2, -1) and At(c.Portrait, "TOPRIGHT", c, -28, -20)
        and At(main.ReputationColor, "TOPRIGHT", main, -77, -26) and At(c.Flash, "CENTER", c, -2, 1)
        and At(mana.ManaBarMask, "TOPLEFT", mana, -57, 1) and At(mana.ManaBarText, "CENTER", mana, 4, -2)
        and At(mana.LeftText, "LEFT", mana, 6, -2) and At(mana.RightText, "RIGHT", mana, -9, -2)
end
local function Blizzard(root)
    local c, main, mana = Pieces(root)
    return At(c.FrameTexture, "CENTER", c, 0, 0) and At(c.Portrait, "TOPRIGHT", c, -26, -19)
        and At(main.ReputationColor, "TOPRIGHT", main, -82, -26)
        and At(c.Flash, "CENTER", target.TargetFrameContainer, -1, 1)
        and At(mana.ManaBarMask, "TOPLEFT", mana, -61, 3) and At(mana.ManaBarText, "CENTER", mana, 0, 0)
        and At(mana.LeftText, "LEFT", mana, 6, 0) and At(mana.RightText, "RIGHT", mana, -7, 0)
end
local frames = R.modules.frames

-- 1) Entering a dungeon: every anchor read is secret from the first pass.
M.secretPoints = true
M.Fire("PLAYER_LOGIN"); M.Flush()
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
local status = tostring(frames.status.target)
out("-- dungeon status: " .. status)
ok(not status:find("Native for now", 1, true) and not status:find("Art:", 1, true), "target is not sent back to native over the art anchors")
ok(frames.units.target.art.applied and Styled(target), "target art moved onto the native bars with secret anchors")
ok(Styled(focus), "focus too")
ok(frames.units.target.artShift == true, "Retail-style outline (shift) on")

-- 2) Turning the style off in the dungeon writes Blizzard's own anchors back.
RaimkUIForeverDB.frames.enabled = false
frames:Apply(); M.Flush()
ok(Blizzard(target), "disabled: target art at Blizzard's anchors (Camelot OnLoad / TargetFrame.xml)")
ok(Blizzard(focus), "disabled: focus art at Blizzard's anchors (glow on TargetFrame's container, as Blizzard)")
RaimkUIForeverDB.frames.enabled = true
frames:Apply(); M.Flush()
ok(Styled(target), "enabled again in the dungeon: styled")

-- 3) Only some pieces secret (the case seen in game, step 6 = ManaBarText).
M.secretPoints = { [target.TargetFrameContent.TargetFrameContentMain.ManaBar.ManaBarText] = true }
frames:QueueRefresh("target"); M.Flush()
ok(Styled(target) and not tostring(frames.status.target):find("Art:", 1, true), "one secret anchor: styled, no Art deferral")

-- 4) In combat with secret anchors: no protected writes, art kept.
M.secretPoints = true
M.combat = true; M.log = {}
target:CheckClassification(); M.Flush()
local protected = 0
for _, e in ipairs(M.log) do if not e.blizzard then protected = protected + 1 end end
ok(protected == 0 and Styled(target), "combat: art kept, nothing protected written")
M.combat = false
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()

-- 5) Leaving the dungeon: readable again, normal path.
M.secretPoints = nil
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
ok(frames.status.target == "Frame Retail Style applied" and Styled(target), "outside: " .. tostring(frames.status.target))
RaimkUIForeverDB.frames.enabled = false
frames:Apply(); M.Flush()
local c, main = Pieces(target)
ok(At(main.ReputationColor, "TOPRIGHT", main, -82, -26) and At(c.Flash, "CENTER", nil, -1, 1), "disabled outside: native again")

-- 6) 1.1.4 player bars: "Health: Cannot snapshot width (step 4)" in dungeons. Anchors and sizes
--    secret: the plan is written with the addon's values, and a restore writes Blizzard's.
--    1.5.0: the bars are half a unit wider (126.5, 134.5) so their fills reach the outline's
--    right border; the masks keep their place (TOPRIGHT 0.5 and 60.5 from the wider bars).
M.secretPoints, M.secretAfterLoading = nil, nil
rawset(_G, "C_Texture", {})
_G.C_Texture.GetAtlasInfo = function(atlas)
    local sizes = { ["UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health-Mask"] = {130, 34},
        ["UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Mask"] = {131, 12} } -- test values
    local s = sizes[atlas]; if s then return { width = s[1], height = s[2] } end
end
local pf = M.New("Frame", "PlayerFrame", nil)
local container = M.New("Frame", "PlayerFrameContainer", pf)
local pmain = M.New("Frame", "PlayerFrameContentMain", pf)
local area = M.New("Frame", "ManaBarArea", pmain)
pmain.ManaBarArea = area
local hbc = M.New("Frame", "HealthBarsContainer", pmain); hbc._protected = true
local hbar = M.New("StatusBar", "HealthBar", hbc); hbar._protected = true
local pmana = M.New("StatusBar", "ManaBar", area); pmana._protected = true
hbc.HealthBarMask = M.New("MaskTexture", "HealthBarMask", hbc)
pmana.ManaBarMask = M.New("MaskTexture", "ManaBarMask", pmana)
local portrait = M.New("Texture", "PlayerPortrait", container)
local pmask = M.New("MaskTexture", "PlayerPortraitMask", container)
-- Native (Camelot UpdateHealthBarVisuals / UpdateManaBarVisuals, PlayerFrame.xml)
hbc:SetWidth(124); hbc:SetHeight(15); hbc:SetPoint("TOPLEFT", pmain, "TOPLEFT", 87, -46)
hbar:SetWidth(124); hbar:SetHeight(20); hbar:SetPoint("TOPLEFT", hbc, "TOPLEFT", 0, 3)
hbc.HealthBarMask:SetWidth(130); hbc.HealthBarMask:SetHeight(32); hbc.HealthBarMask:SetPoint("TOPLEFT", hbar, "TOPLEFT", -2, 6)
pmana:SetWidth(124); pmana:SetHeight(10); pmana:SetPoint("TOPLEFT", area, "TOPLEFT", 87, -61)
pmana.ManaBarMask:SetWidth(131); pmana.ManaBarMask:SetHeight(12); pmana.ManaBarMask:SetPoint("TOPLEFT", pmana, "TOPLEFT", -2, 2)
portrait:SetWidth(60); portrait:SetHeight(60); portrait:SetPoint("TOPLEFT", container, "TOPLEFT", 24, -19)
pmask:SetPoint("TOPLEFT", container, "TOPLEFT", 24, -19)
local pr = { root = pf, container = container, main = pmain, health = hbc, bar = hbar, mana = pmana,
    portrait = portrait, portraitMask = pmask, player = true }
local function Geo(o, w, h, point, rel, rp, x, y)
    local p = o._points[1]
    return (w == nil or o._w == w) and (h == nil or o._h == h) and #o._points == 1
        and p[1] == point and p[2] == rel and p[3] == rp and p[4] == x and p[5] == y
end
local function PlayerStyled()
    return Geo(hbc, 126.5, 20, "TOPLEFT", pmain, "TOPLEFT", 83, -40) and Geo(hbar, 126.5, 20, "TOPLEFT", hbc, "TOPLEFT", 0, 0)
        and Geo(hbc.HealthBarMask, 128, 32, "TOPRIGHT", hbc, "TOPRIGHT", 0.5, 6)
        and Geo(pmana, 134.5, 10, "TOPLEFT", area, "TOPLEFT", 75, -61)
        and Geo(pmana.ManaBarMask, 256, 16, "TOPRIGHT", pmana, "TOPRIGHT", 60.5, 3)
        and Geo(portrait, 58, 58, "TOPLEFT", container, "TOPLEFT", 26, -19) and #pmask._points == 2
end
local function PlayerNative()
    return Geo(hbc, 124, 15, "TOPLEFT", pmain, "TOPLEFT", 87, -46) and Geo(hbar, 124, 20, "TOPLEFT", hbc, "TOPLEFT", 0, 3)
        and Geo(hbc.HealthBarMask, 130, 32, "TOPLEFT", hbar, "TOPLEFT", -2, 6)
        and Geo(pmana, 124, 10, "TOPLEFT", area, "TOPLEFT", 87, -61)
        and Geo(pmana.ManaBarMask, 131, 12, "TOPLEFT", pmana, "TOPLEFT", -2, 2)
        and Geo(portrait, 60, 60, "TOPLEFT", container, "TOPLEFT", 24, -19)
        and Geo(pmask, nil, nil, "TOPLEFT", container, "TOPLEFT", 24, -19)
end
local plan = R.UF.PlayerBars(pr)
local baselines = 0
for _, item in ipairs(plan) do if item[4] ~= nil then baselines = baselines + 1 end end
ok(baselines == #plan and #plan == 19, "every player bar item has Blizzard's baseline (" .. baselines .. "/" .. #plan .. ")")
M.secretAfterLoading = true -- anchors and sizes secret, as in the dungeon
local state = R.NewLayoutState()
local applied, why = state:Set(plan)
ok(applied and PlayerStyled(), "secret player geometry: styled anyway " .. tostring(why))
M.combat = true
local blocked = not state:Set(R.UF.PlayerBars(pr))
ok(blocked and PlayerStyled(), "in combat with secret geometry: nothing written, kept as is")
M.combat = false
ok(state:Restore() and PlayerNative(), "restore with secret geometry: Blizzard's player layout back")
M.secretAfterLoading = nil
state = R.NewLayoutState()
ok(state:Set(R.UF.PlayerBars(pr)) and PlayerStyled() and state:Restore() and PlayerNative(), "readable: styled and restored as before")

-- 7) 1.1.5: on death the client keeps GetAtlas secret on the bar fills ("Texture: …-bar-mana:
--    Cannot snapshot textureSource (step 1): GetAtlas restricted"). The frame stays styled with
--    our textures; turning the style off gives Blizzard's atlas back.
local tbar = target.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar
local tfill = tbar:GetStatusBarTexture()
local tframe = target.TargetFrameContainer.FrameTexture
local nativeFill = tfill._atlas -- style off since 5): Blizzard's own
RaimkUIForeverDB.frames.enabled = true
frames:Apply(); M.Flush()
M.secretAtlas = true
frames:QueueRefresh("target"); M.Flush()
local st = tostring(frames.status.target)
ok(not st:find("Native for now", 1, true) and not st:find("Texture:", 1, true), "secret atlases: target stays styled (" .. st .. ")")
ok(type(tfill._file) == "string" and tfill._file:find("RaimkUIForever", 1, true) and tframe._file ~= nil, "our health fill and outline are drawn")
RaimkUIForeverDB.frames.enabled = false
frames:Apply(); M.Flush()
ok(tfill._atlas ~= nil and tfill._atlas:lower() == tostring(nativeFill):lower() and tfill._file == nil, "disabled with secret atlases: Blizzard's fill atlas back (" .. tostring(tfill._atlas) .. ")")
ok(tframe._atlas ~= nil and tframe._file == nil, "disabled: Blizzard's outline atlas back (" .. tostring(tframe._atlas) .. ")")
M.secretAtlas = nil
RaimkUIForeverDB.frames.enabled = true
frames:Apply(); M.Flush()
ok(frames.status.target == "Frame Retail Style applied", "readable again: " .. tostring(frames.status.target))

-- 8) 1.2.0 stress: every hideable aspect hidden at once (positions, sizes, atlas, alpha, colour,
--    desaturation, texcoords, fill style, shown). The frames were seen in public before.
M.secretAll = true
frames:Apply(); M.Flush()
for _, key in ipairs({"target", "focus"}) do
    local st = tostring(frames.status[key])
    ok(not st:find("Native for now", 1, true) and frames.units[key].active and frames.units[key].art.applied,
        "all hidden: " .. key .. " styled (" .. st .. ")")
end
ok(Styled(target), "all hidden: target art where it belongs")
RaimkUIForeverDB.frames.hideTargetThreat = true
frames:Apply(); M.Flush()
local threat = target.TargetFrameContent.TargetFrameContentContextual.NumericalThreat
ok(threat._alpha == 0, "all hidden: 'Hide threat %' still hides it (alpha was secret)")
RaimkUIForeverDB.frames.hideTargetThreat = false
frames:Apply(); M.Flush()
ok(threat._alpha == 1, "all hidden: threat % back")
RaimkUIForeverDB.frames.enabled = false
frames:Apply(); M.Flush()
ok(Blizzard(target) and tframe._atlas ~= nil and tframe._file == nil, "all hidden: disable gives Blizzard's frame back")
RaimkUIForeverDB.frames.enabled = true
frames:Apply(); M.Flush()
ok(Styled(target) and frames.units.target.active, "all hidden: enable again")
M.combat = true
target:CheckClassification(); M.Flush()
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
ok(Styled(target), "all hidden: through combat")
M.secretAll = nil
frames:Apply(); M.Flush()
ok(frames.status.target == "Frame Retail Style applied", "readable again: " .. tostring(frames.status.target))

-- 9) 1.2.1: a piece that does not exist (small frames: pet, target of target) is not a hidden
--    value. 1.2.0 raised "Compat.lua:113: table index is nil" on them.
for _, hiddenAll in ipairs({false, true}) do
    M.secretAll = hiddenAll or nil
    local store = R.NewState()
    local okCall, result = pcall(store.Set, store, nil, "alpha", 0)
    ok(okCall and result == false, "missing piece, values hidden " .. tostring(hiddenAll) .. ": skipped, no error (" .. tostring(result) .. ")")
    local noAlpha = {}
    okCall, result = pcall(store.Set, store, noAlpha, "alpha", 0)
    ok(okCall and result == false, "object without GetAlpha: skipped, no error")
    okCall = pcall(store.Finish, store)
    ok(okCall, "Finish after skipped pieces: no error")
end
M.secretAll = nil
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
out(string.format("-- %d checks, %d failures", checks, failures))
os.exit(failures == 0 and 0 or 1)
