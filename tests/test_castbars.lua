-- Usage: texlua test_castbars.lua <addon dir>
-- Cast bars (0.13.0): our fill per cast state, native Border hidden, metal edge around the
-- bar and its icon, silver/bronze, unknown fills left alone, and a clean return to native.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
local target = M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
local player = M.BuildCastBar("PlayerCastingBarFrame", nil, false)
-- Edit Mode gives this bar its own SetScale and SetPoint (EditModeSystemTemplates.lua,
-- OnSystemLoad): they keep the bar in place and write notes for Edit Mode. `notes` counts them.
local notes, managed, inDefaultPlace = 0, 0, false
player.SetScaleBase, player.SetPointBase = player.SetScale, player.SetPoint
player.SetPoint = function(self, ...) self:SetPointBase(...); notes = notes + 1 end
player.SetScale = function(self, new)
    local old = self:GetScale()
    self:SetScaleBase(new)
    if old == new then return end
    for i = 1, self:GetNumPoints() do
        local point, to, toPoint, x, y = self:GetPoint(i)
        self:SetPoint(point, to, toPoint, x * old / new, y * old / new)
    end
    if self.isManagedFrame and self:IsInDefaultPosition() then ManageFramePositions() end
end
player.isManagedFrame = true
player.IsInDefaultPosition = function() return inDefaultPlace end
_G.ManageFramePositions = function() managed = managed + 1 end
local anchor = M.New("Frame", "PlayerFrame", nil)
player:SetPointBase("TOPRIGHT", anchor, "BOTTOMRIGHT", -24, 12)
local spell = M.BuildCastBar("TargetFrameSpellBar", target, true)
rawset(_G, "GetPhysicalScreenSize", function() return 3840, 2160 end)
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever"); M.Fire("PLAYER_LOGIN"); M.Flush()
local module = R.modules.castBars
-- The eight pieces of the metal frame drawn from `anchor` (bar or icon); returns the count
-- and the file they use.
local function IconCopy(bar)
    for _, region in ipairs({ bar:GetRegions() }) do
        local p = region._points[1]
        if region._kind == "Texture" and p and p[1] == "RIGHT" and p[2] == bar and p[3] == "LEFT" then return region end
    end
end
local function Lines(bar, anchor)
    if anchor == "icon" then anchor = IconCopy(bar) end
    if not anchor then return 0 end
    local n, file = 0
    for _, region in ipairs({ bar:GetRegions() }) do
        local first = region._points[1] and region._points[1][2]
        local own = first == anchor or (anchor == bar and first == bar.TextBorder)
        if type(region._file) == "string" and region._file:find("button%-") and region._shown ~= false and own then
            n = n + 1; file = region._file
        end
    end
    return n, file
end
local panelOf = {}
ok(module and (R.CastBarStyle()) == "native", "native by default")
ok(player.Border:GetAlpha() == 1 and player._fillTex:GetAtlas() == "ui-castingbar-full-standard" and Lines(player, player) == 0,
    "native: nothing touched at login")

R.SetCastBarStyle("slim"); R.ApplySection("castBars"); M.Flush()
ok(player.Border:GetAlpha() == 0, "slim: Blizzard's border hidden")
ok(Lines(player, player) == 8, "fine frame: eight pieces around the bar")
ok(Lines(player, "icon") == 0, "no edge around a hidden icon")
-- The frame goes round the bar only; the name is written inside the bar by our own label.
local function Label(bar)
    for _, region in ipairs({ bar:GetRegions() }) do
        if region._kind == "FontString" and region ~= bar.Text and region._points[1] and region._points[1][2] == bar then return region end
    end
end
local bottom = 0
for _, region in ipairs({ player:GetRegions() }) do
    if type(region._file) == "string" and region._file:find("button%-") and region._points[1] and region._points[1][2] == player.TextBorder then bottom = bottom + 1 end
end
ok(bottom == 0, "the frame goes round the bar only, not the name box")
ok(player.TextBorder:GetAlpha() == 0 and player.Text:GetAlpha() == 0, "Blizzard's name box and text hidden")
local label = Label(spell)
ok(label and label._shown ~= false, "our label inside the bar")
spell.Text:SetText("Bola de Fuego")
ok(label and label:GetText() == "Bola de Fuego", "label repeats what Blizzard writes")
local copy = IconCopy(spell)
ok(copy and copy._shown ~= false and spell.Icon:GetAlpha() == 0, "icon: Blizzard's hidden, our centred copy shown")
ok(copy and copy._uv and math.abs(copy._uv[1] - 0.07) < 0.001, "copy trims the icon's own dark rim")
spell.Icon:SetTexture(136197)
ok(copy and copy:GetTexture() == 136197, "copy shows the texture Blizzard gives its icon")
ok(spell.BorderShield:GetAlpha() == 0, "Blizzard's shield art hidden with a style on")
ok(Lines(spell, "icon") == 8, "target icon gets the same edge")
ok(tostring(player._fillTex:GetTexture()):find("castbar%-cast%.tga"), "idle fill already ours")
local cases = { ["ui-castingbar-filling-standard"] = "castbar%-cast", ["ui-castingbar-filling-channel"] = "castbar%-channel",
    ["ui-castingbar-full-channel"] = "castbar%-channel", ["ui-castingbar-uninterruptable"] = "castbar%-shield",
    ["ui-castingbar-interrupted"] = "castbar%-failed" }
for atlas, file in pairs(cases) do
    spell:SetStatusBarTexture(atlas)
    ok(tostring(spell._fillTex:GetTexture()):find(file), atlas .. " -> " .. file:gsub("%%", ""))
end
spell:SetStatusBarTexture("ui-castingbar-filling-applyingcrafting")
ok(spell._fillTex:GetAtlas() == "ui-castingbar-filling-applyingcrafting", "unknown fills stay Blizzard's")
player.Border:SetAlpha(1); player:SetStatusBarTexture("ui-castingbar-filling-standard")
ok(player.Border:GetAlpha() == 0, "border hidden again on the next cast")

local _, fine = Lines(player, player)
ok(tostring(fine):find("button%-fine%.tga"), "fine frame uses the action buttons' fine frame")
R.SetCastBarStyle(nil, "bronze"); R.ApplySection("castBars"); M.Flush()
local n, bronze = Lines(player, player)
ok(n == 8 and tostring(bronze):find("button%-bronzefine%.tga"), "bronze swaps the file on the same pieces")
R.SetCastBarStyle("bevel"); R.ApplySection("castBars"); M.Flush()
n, bronze = Lines(player, player)
ok(n == 8 and tostring(bronze):find("button%-bronze%.tga"), "full frame uses the buttons' full frame")
R.SetCastBarStyle("slim"); R.ApplySection("castBars"); M.Flush()
player.Icon:Show()
ok(Lines(player, "icon") == 8, "icon edge appears when the icon is shown")
player.Icon:Hide()
ok(Lines(player, "icon") == 0, "and goes when it hides")

R.SetCastBarStyle("native"); R.ApplySection("castBars"); M.Flush()
ok(Lines(player, player) == 0 and Lines(spell, "icon") == 0, "native: all our lines hidden")
ok(player.Border:GetAlpha() == 1, "native: Blizzard's border back")
ok(player.TextBorder:GetAlpha() == 1 and player.Text:GetAlpha() == 1 and Label(player)._shown == false, "native: Blizzard's name box and text back, label hidden")
spell.Text:SetText("Otro"); ok(Label(spell):GetText() == "Bola de Fuego", "native: the label is no longer fed")
ok(spell.Icon:GetAlpha() == 1 and IconCopy(spell)._shown == false and spell.BorderShield:GetAlpha() == 1, "native: Blizzard's icon and shield back, copy hidden")
ok(player._fillTex:GetAtlas() == "ui-castingbar-filling-standard", "native: Blizzard's fill back")
spell:SetStatusBarTexture("ui-castingbar-filling-channel")
ok(spell._fillTex:GetAtlas() == "ui-castingbar-filling-channel", "native: later casts are left alone")
M.combat = true
R.SetCastBarStyle("bevel", "silver"); R.modules.castBars:Apply()
ok(Lines(player, player) == 8, "textures only: can be applied in combat")
M.combat = false
-- Player cast bar size
local db = R.GetDB().castBars
db.playerScale = 1.5; R.ApplySection("castBars"); M.Flush()
ok(math.abs(player:GetScale() - 1.5) < 0.001, "player bar scaled to 150%")
ok(math.abs(spell:GetScale() - 1) < 0.001, "target bar not scaled")
player:SetScale(1.2) -- Edit Mode sets its own scale
ok(math.abs(player:GetScale() - 1.8) < 0.001, "our factor multiplies the scale Blizzard sets")
M.combat = true; db.playerScale = 2; R.modules.castBars:Apply()
ok(math.abs(player:GetScale() - 1.8) < 0.001, "size is not changed in combat")
M.combat = false; R.modules.castBars:Apply()
ok(math.abs(player:GetScale() - 2.4) < 0.001, "and is applied afterwards")
db.playerScale = 1; R.ApplySection("castBars"); M.Flush()
ok(math.abs(player:GetScale() - 1.2) < 0.001, "100% gives Blizzard's scale back")
-- 1.6.0: the size never goes through Edit Mode's own functions. The notes they write, made by an
-- addon, would reach the action bars the next time Edit Mode reads them.
local function Place() local _, to, _, x, y = player:GetPoint(1); return to, x * player:GetScale(), y * player:GetScale() end
ok(notes == 1, "the only note for Edit Mode is the one from its own size change (" .. notes .. ")")
notes, managed = 0, 0
db.playerScale = 1.5; R.ApplySection("castBars"); M.Flush()
local to, px, py = Place()
ok(math.abs(player:GetScale() - 1.8) < 0.001 and notes == 0, "resized without writing notes for Edit Mode (" .. notes .. ")")
ok(to == anchor and math.abs(px + 24) < 0.001 and math.abs(py - 12) < 0.001, "and the bar stays where it was")
ok(managed == 0, "a bar placed by hand needs no new layout of the screen")
player:SetScale(1); to, px, py = Place()
ok(math.abs(player:GetScale() - 1.5) < 0.001 and notes == 1 and math.abs(px + 24) < 0.001, "after Edit Mode's own change too")
inDefaultPlace = true
db.playerScale = 1.2; R.ApplySection("castBars"); M.Flush()
ok(managed == 0 and notes == 1, "in its default place too: the screen layout is left to the game, never run by the addon (" .. managed .. ")")
-- Anchors hidden for a moment (just after a loading screen): no resize until they can be read,
-- so the bar never drifts from its place.
M.secretPoints = { [player] = true }
db.playerScale = 1.4; R.ApplySection("castBars"); M.Flush()
M.secretPoints = nil
to, px, py = Place()
ok(math.abs(player:GetScale() - 1.2) < 0.001 and math.abs(px + 24) < 0.001 and math.abs(py - 12) < 0.001,
    "anchor hidden: the size waits and the bar stays put (" .. player:GetScale() .. ", " .. px .. ", " .. py .. ")")
R.ApplySection("castBars"); M.Flush()
to, px, py = Place()
ok(math.abs(player:GetScale() - 1.4) < 0.001 and math.abs(px + 24) < 0.001 and math.abs(py - 12) < 0.001,
    "once it can be read: resized, still in the same place (" .. px .. ", " .. py .. ")")
-- A client whose Edit Mode keeps no plain methods aside: the bar's own SetScale, as before.
local base = player.SetScaleBase
player.SetScaleBase, player.SetScale = nil, function(self, value) base(self, value) end
db.playerScale = 1; R.ApplySection("castBars"); M.Flush()
ok(math.abs(player:GetScale() - 1) < 0.001, "without those methods the size still changes")
-- A bar styled while its icon is hidden: a cast must not hide the icon before the style claims
-- it, or going back to Native leaves Blizzard's icon invisible.
local icon = player.Icon
icon:Show(); R.SetCastBarStyle("slim"); R.ApplySection("castBars"); M.Flush()
R.SetCastBarStyle("native"); R.ApplySection("castBars"); M.Flush()
icon:Hide(); R.SetCastBarStyle("slim"); R.ApplySection("castBars"); M.Flush()
player:SetStatusBarTexture("ui-castingbar-filling-standard") -- a cast
icon:Show() -- Blizzard shows the icon again
ok(icon:GetAlpha() == 0, "slim: Blizzard's icon hidden behind our copy")
R.SetCastBarStyle("native"); R.ApplySection("castBars"); M.Flush()
ok(icon:GetAlpha() == 1, "back to Native: Blizzard's icon visible (" .. icon:GetAlpha() .. ")")
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
