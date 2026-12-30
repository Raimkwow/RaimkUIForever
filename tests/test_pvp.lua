-- Usage: texlua test_pvp.lua <addon dir>
-- PvP / Group phase 1: crowd control and big defensive containers on Blizzard's party and
-- raid frames. Checks: containers built on UIParent and never parented to Blizzard frames,
-- unit bounce on recycled frames, visibility following the frame, nothing written to
-- protected frames, defensives hidden when Blizzard's own are on, test mode, combat safety.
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
_G.GetTime = function() return 100 end
local cvars = { raidFramesCenterBigDefensive = false }
rawset(_G, "C_CVar", { GetCVarBool = function(name) return cvars[name] end, GetCVar = function() return "0" end,
    SetCVar = function() error("the addon must not change CVars") end })
rawset(_G, "AuraContainerSortMethod", { AuraInstanceIDOnly = 3 })
rawset(_G, "AuraContainerSortDirection", { Normal = 0 })
rawset(_G, "AnchorUtil", { FlowLayoutAxis = { Horizontal = 1 }, FlowDirection = { Left = 1, Right = 2, Up = 3, Down = 4 } })

-- Widgets the base mock lacks: animation groups, cooldowns and the AuraContainer.
local containers = {}
local baseCreate = _G.CreateFrame
local function Extend(f)
    f.CreateAnimationGroup = function()
        local g = { playing = false }
        function g:SetLooping() end
        function g:CreateAnimation() return { SetFromAlpha = function() end, SetToAlpha = function() end,
            SetDuration = function() end, SetSmoothing = function() end } end
        function g:Play() self.playing = true end
        function g:Stop() self.playing = false end
        function g:IsPlaying() return self.playing end
        return g
    end
    return f
end
_G.CreateFrame = function(kind, name, parent, template)
    local f = Extend(baseCreate(kind, name, parent))
    f._template = template
    if kind == "Cooldown" then
        f.SetCooldown = function(self, start, dur) self._cd = { start, dur } end
    elseif kind == "AuraContainer" then
        assert(parent == UIParent, "containers are created on UIParent")
        f._groups, f._units, f._enabled = {}, {}, true
        function f:AddAuraGroup(key, filter, opts)
            if M.unknownFilter and filter:find(M.unknownFilter, 1, true) then error("invalid filter") end
            self._groups[key] = { filter = filter, opts = opts }
            -- The game makes its first button right away; we only style it.
            local button = Extend(baseCreate("Button", "AuraButton", self))
            function button:SetIcon(t) self._icon = t end
            function button:SetDurationCooldown(cd) self._cdFrame = cd end
            opts.initializeFrame(button)
            self._groups[key].button = button
        end
        function f:SetAuraGroupLayout(key, layout) self._groups[key].opts.layout = layout end
        function f:SetUnit(unit) self._units[#self._units + 1] = unit; self._unit = unit end
        function f:SetEnabled(on) self._enabled = on; if on then self._refreshes = (self._refreshes or 0) + 1 end end
        function f:SetParent(p) self._parent = p; self._reparented = p end
        containers[#containers + 1] = f
    end
    return f
end

-- Blizzard group frames: protected buttons (geometry writes on them are logged).
_G.UIParent = M.New("Frame", "UIParent", nil)
local partyHost = M.New("Frame", "CompactPartyFrame", nil); _G.CompactPartyFrame = partyHost
partyHost.memberUnitFrames = {}
local function Compact(name, unit)
    local f = M.New("Button", name, nil, { protected = true, w = 72, h = 36 })
    _G[name] = f
    f.unit = unit
    return f
end
for i = 1, 5 do partyHost.memberUnitFrames[i] = Compact("CompactPartyFrameMember" .. i, i == 1 and "player" or ("party" .. (i - 1))) end
local raid1 = Compact("CompactRaidFrame1", nil)
local classicHost = M.New("Frame", "PartyFrame", nil); _G.PartyFrame = classicHost
for i = 1, 4 do
    local f = M.New("Button", "PartyMemberFrame" .. i, classicHost, { protected = true, w = 120, h = 50 })
    f.unitToken = "party" .. i
    f.Portrait = M.New("Texture", "PartyMemberFrame" .. i .. "Portrait", f)
    classicHost["MemberFrame" .. i] = f
end
local setUnitCalls = 0
_G.CompactUnitFrame_SetUnit = function(frame, unit) setUnitCalls = setUnitCalls + 1; frame.unit = unit end
-- A nameplate also runs through CompactUnitFrame_SetUnit; it must be ignored.
local plate = M.New("Button", "NamePlate1UnitFrame", nil, { protected = true })

M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
local offByDefault = R.GetDB().pvp.groupCC == false
R.GetDB().pvp.groupCC = true -- the user turns it on
M.Fire("PLAYER_LOGIN"); M.Flush()
local mod = R.modules.pvp
ok(offByDefault, "off by default, like every feature")
ok(R.AuraKit and R.AuraKit.version == 1, "shared engine loaded")
ok(mod ~= nil, "pvp module registered")
ok(R.GetDB().pvp.groupCC == true and R.GetDB().pvp.groupSize == 24, "defaults present")

local function RecordOf(frame) return mod.records[frame] end
local p1 = partyHost.memberUnitFrames[2]
local rec = RecordOf(p1)
ok(rec and rec.cc and rec.cc.unit == "party1", "raid-style party1 followed with a CC box")
ok(rec and rec.def and rec.def.unit == "party1", "big defensive box built")
ok(rec.cc.frame._groups.raimkcc.filter == "HARMFUL|CROWD_CONTROL", "CC filter")
ok(rec.def.frame._groups.raimkdef.filter == "HELPFUL|BIG_DEFENSIVE", "defensive filter")
ok(rec.cc.frame._groups.raimkcc.opts.maxFrameCount == 1, "one large CC icon")
local cand = rec.def.frame._groups.raimkdef.opts.candidateFilters
ok(cand and cand.maxDuration == 16, "defensives limited to short effects (drinks and class buffs out)")
ok(rec.cc.frame._groups.raimkcc.opts.candidateFilters == nil, "CC has no extra filter")
ok(rec.cc.frame._groups.raimkcc.opts.sortMethod == 3, "sorted by aura instance")
local button = rec.cc.frame._groups.raimkcc.button
ok(button._w == 24 and button._h == 24, "button gets its own size in initializeFrame")
ok(button._icon ~= nil and button._cdFrame ~= nil, "icon and cooldown handed to the button")
local halo
for _, child in ipairs(button._children) do if child.pieces then halo = child end end
ok(halo and #halo.pieces == 8 and halo.anim:IsPlaying(), "9-slice halo painted and pulsing")
ok(halo and halo.pieces[1]._color and halo.pieces[1]._color[1] == 1 and halo.pieces[1]._color[2] == 0.16, "halo in the crowd-control red")
local dhalo
for _, child in ipairs(rec.def.frame._groups.raimkdef.button._children) do if child.pieces then dhalo = child end end
ok(dhalo and dhalo.pieces[1]._color[1] == 0.25, "defensive halo in cyan")
local reparented = false
for _, c in ipairs(containers) do if c._reparented then reparented = true end end
ok(not reparented, "no container is reparented onto a Blizzard frame")
local point = rec.cc.frame._points[1]
ok(point and point[2] == p1 and point[3] == "CENTER", "CC anchored to the frame centre")
ok(#rec.cc.frame._units >= 2 and rec.cc.frame._units[#rec.cc.frame._units - 1] == "none", "unit bounced through none")
ok((rec.cc.frame._refreshes or 0) >= 1, "SetEnabled refresh after show")
ok(RecordOf(partyHost.memberUnitFrames[1]).unit == "player", "player cell followed")
ok(not RecordOf(raid1) or not RecordOf(raid1).cc, "raid frame without a unit has no box")

-- Classic party frames: icon on the portrait, a bit larger.
local c1 = classicHost.MemberFrame1
local crec = RecordOf(c1)
ok(crec and crec.classic and crec.cc and crec.cc.unit == "party1", "classic party frame followed")
ok(crec.cc.frame._points[1][2] == c1.Portrait, "classic: icon on the portrait")
ok(crec.cc.size == 34, "classic: icon 10 px larger")

-- Blizzard recycles a raid frame in combat: the hook rebinds, nothing protected is touched.
M.log = {}
M.combat = true
CompactUnitFrame_SetUnit(raid1, "raid3")
local rrec = RecordOf(raid1)
ok(rrec and rrec.cc and rrec.cc.unit == "raid3", "raid frame picked up through the SetUnit hook in combat")
CompactUnitFrame_SetUnit(plate, "nameplate1")
ok(not RecordOf(plate), "nameplates ignored")
CompactUnitFrame_SetUnit(raid1, "raidpet3")
ok(rrec.unit == nil and not rrec.cc.shown, "pet tokens ignored, box released")
CompactUnitFrame_SetUnit(raid1, "raid3")
local addonWrites = 0
for _, entry in ipairs(M.log) do if not entry.blizzard then addonWrites = addonWrites + 1 end end
ok(addonWrites == 0, "no geometry written to protected frames")

-- Same token, another person (group change): every box is bounced once.
local before = #rec.cc.frame._units
M.Fire("GROUP_ROSTER_UPDATE"); M.Flush()
ok(#rec.cc.frame._units == before + 2, "roster change bounces the unit")
M.combat = false

-- Visibility follows Blizzard's frame.
p1._scripts.OnHide(p1)
ok(rec.cc.shown == false and rec.def.shown == false, "hidden with the frame")
ok(rec.cc.unit == nil and rec.cc.frame._unit == "none", "hidden box parked: watches no unit")
local parkedCalls = #rec.cc.frame._units
M.Fire("GROUP_ROSTER_UPDATE"); M.Flush()
ok(#rec.cc.frame._units == parkedCalls, "parked box left alone on roster changes")
p1._scripts.OnShow(p1)
ok(rec.cc.shown == true and rec.cc.unit == "party1" and rec.cc.frame._unit == "party1", "shown and bound again with the frame")

-- Blizzard's centred defensives on: ours step aside (read only).
cvars.raidFramesCenterBigDefensive = true
M.Fire("CVAR_UPDATE", "raidFramesCenterBigDefensive"); M.Flush()
ok(rec.def.shown == false and rec.def.unit == nil, "defensives hidden while Blizzard's are on")
cvars.raidFramesCenterBigDefensive = false
M.Fire("CVAR_UPDATE", "raidFramesCenterBigDefensive"); M.Flush()
ok(rec.def.shown == true and rec.def.unit == "party1", "defensives back")

-- Options: raid off, size change (out of combat), and combat defers the resize.
R.GetDB().pvp.groupRaid = false
mod:Apply()
ok(not rrec.cc.shown, "raid frames off")
R.GetDB().pvp.groupRaid = true
R.GetDB().pvp.groupSize = 30
M.combat = true
R.pending = false
mod:Apply()
ok(rec.cc.size == 24 and R.pending == true, "resize waits for combat to end")
M.combat = false
mod:Apply()
ok(rec.cc.size == 30 and button._w == 30, "resize applied out of combat")
ok(rec.cc.frame._groups.raimkcc.opts.layout.elementWidth == 30, "layout follows the size")

-- Glow style reaches existing buttons.
R.GetDB().pvp.glow = "off"; mod:Apply()
R.GetDB().pvp.glow = "pulse"; R.GetDB().pvp.ccColor = "gold"; mod:Apply()
ok(halo.pieces[1]._color[2] == 0.78 and halo.anim:IsPlaying(), "glow restyle reaches existing buttons")

-- Test mode.
mod:SetTest(true)
ok(mod.testing and rec.test and rec.test.cc:IsShown(), "test icons on a shown frame")
ok(rec.cc.shown == false, "real boxes hidden during test")
local labels = 0
for _, r in ipairs(mod.order) do if r.test and r.test.cc.label and r.test.cc.label:IsShown() then labels = labels + 1 end end
ok(labels == 1, "one labelled sample")
M.combat = true
M.Fire("PLAYER_REGEN_DISABLED")
ok(not mod.testing and not rec.test.cc:IsShown(), "test stops when combat starts")
ok(rec.cc.shown == true, "real boxes back after test")
M.combat = false

-- Off: everything released.
R.GetDB().pvp.groupCC = false; mod:Apply()
ok(not rec.cc.shown and rec.cc.unit == nil, "feature off releases boxes")
-- 1.4.1: while off, group changes do no work: a new group frame is not followed or hooked.
local frameOff = Compact("CompactRaidFrame9", nil)
CompactUnitFrame_SetUnit(frameOff, "raid9")
M.Fire("GROUP_ROSTER_UPDATE"); M.Flush()
ok(RecordOf(frameOff) == nil, "feature off: no new frames followed on group changes")
R.GetDB().pvp.groupCC = true; mod:Apply()
ok(rec.cc.shown and rec.cc.unit == "party1", "feature back on")

-- An unknown filter skips that group only.
M.unknownFilter = "BIG_DEFENSIVE"
local frameX = Compact("CompactRaidFrame2", nil)
CompactUnitFrame_SetUnit(frameX, "raid5")
local xrec = RecordOf(frameX)
ok(xrec and xrec.cc and not xrec.def, "unknown defensive filter: CC still works")
M.unknownFilter = nil

-- A container the game refuses is not retried on every update.
M.unknownFilter = "CROWD_CONTROL"
local frameY = Compact("CompactRaidFrame3", nil)
local before = #containers
CompactUnitFrame_SetUnit(frameY, "raid6")
local yrec = RecordOf(frameY)
local made = #containers - before
for _ = 1, 5 do mod:Apply(); M.Fire("GROUP_ROSTER_UPDATE"); M.Flush() end
ok(yrec and not yrec.cc and #containers - before == made, "refused container not retried")
M.unknownFilter = nil

-- Blizzard's option table says off: ours stay even if the CVar is on.
cvars.raidFramesCenterBigDefensive = true
rawset(_G, "DefaultCompactUnitFrameOptions", { raidFramesCenterBigDefensive = false })
ok(not mod.BlizzardDefensives(), "option table off wins")
rawset(_G, "DefaultCompactUnitFrameOptions", { raidFramesCenterBigDefensive = true })
ok(mod.BlizzardDefensives(), "CVar and option table on")
cvars.raidFramesCenterBigDefensive = false

-- 1.4.1: the temporary diagnostic is gone.
ok(R.GroupDiagnostics == nil, "/ruif ccdiag removed")
local found = false
for _, s in ipairs(R.profileSections) do if s == "pvp" then found = true end end
ok(found, "pvp settings belong to profiles")
R.GetDB().pvp.groupSize = 999; R.GetDB().pvp.glow = "bogus"; R.CleanPvP(R.GetDB().pvp)
ok(R.GetDB().pvp.groupSize == 40 and R.GetDB().pvp.glow == "pulse", "bad saved values cleaned")

io.write(string.format("%d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
