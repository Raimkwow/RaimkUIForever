-- Usage: texlua test_totems.lua <addon dir>
-- Totems & summons bar: hides Blizzard's TotemFrame (alpha, click-through buttons), shows our
-- icons, stacks copies of one spell with a count, falls back to Blizzard's frame on secret data,
-- and puts everything back on Native.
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
local now = 100
_G.GetTime = function() return now end
_G.MAX_TOTEMS = 4
_G.STANDARD_TOTEM_PRIORITIES = { 1, 2, 3, 4 }
_G.SHAMAN_TOTEM_PRIORITIES = { 2, 1, 3, 4 }
local slots = {}
_G.GetTotemInfo = function(slot)
    local t = slots[slot]
    if not t then return false, "", 0, 0, nil end
    if M.secretTotems then return M.SECRET, M.SECRET, M.SECRET, M.SECRET, M.SECRET end
    return true, t[1], t[2], t[3], t[4]
end
_G.GameTooltip = M.New("Frame", "GameTooltip", nil)
-- Blizzard's TotemFrame: a pool of buttons, filled by Update in priority order (TotemFrame.lua).
local totemFrame = M.New("Frame", "TotemFrame", nil); _G.TotemFrame = totemFrame
local pooled = {}
for i = 1, 4 do
    local b = M.New("Button", "TotemButton" .. i, totemFrame)
    b.Duration = M.New("FontString", "TotemButton" .. i .. "Duration", b)
    b:EnableMouse(true); b:Hide()
    pooled[i] = b
end
totemFrame.totemPool = { EnumerateActive = function() local i = 0; return function() i = i + 1; return pooled[i] end end }
-- Blizzard's Update, simplified: one shown button per active slot, then its duration text.
totemFrame.Update = function(self)
    local n = 0
    for slot = 1, 4 do
        local have, _, start, duration = GetTotemInfo(slot)
        if have == M.SECRET or have then
            n = n + 1
            local b = pooled[n]; b.slot, b.layoutIndex = slot, slot; b:Show()
            if start == M.SECRET then b.Duration:SetText(M.SECRET)
            else b.Duration:SetText(math.ceil(start + duration - now) .. " s") end
        end
    end
    for i = n + 1, 4 do pooled[i]:Hide() end
end
local function BlizzardUpdate()
    totemFrame:Update(); M.Flush()
    now = now + 0.5; totemFrame:Update(); M.Flush() -- new slots settle
end
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
M.Fire("PLAYER_LOGIN"); M.Flush()
local totems = R.modules.totems
local db = R.GetDB().totems
ok(totems and db.style == "native", "module loaded, Native by default")
ok(totemFrame:GetAlpha() == 1, "Native: Blizzard's frame untouched")
totemFrame:SetAlpha(0.4); R.ApplyAll(); M.Flush() -- faded by the game or by another addon
ok(totemFrame:GetAlpha() == 0.4, "Native: what others do with Blizzard's frame is respected")
totemFrame:SetAlpha(1)
-- Two copies of one summon and a different effect.
slots[1] = { "Wild Imp", 95, 20, 1001 }
slots[2] = { "Wild Imp", 98, 20, 1001 }
slots[3] = { "Consecration", 99, 12, 2002 }
db.style = "bar"; R.ApplyAll(); M.Flush(); BlizzardUpdate()
local bar = _G.RaimkUIForeverTotemBar
ok(totemFrame:GetAlpha() == 0, "bar: Blizzard's frame hidden")
ok(pooled[1]:IsMouseEnabled() == false and pooled[2]:IsMouseEnabled() == false, "bar: hidden Blizzard icons are click-through")
ok(bar and bar:IsShown() and totems.shown == 2 and totems.active == 3, "stacked: 3 active in 2 icons (" .. tostring(totems.status) .. ")")
db.stack = false; R.ApplySection("totems"); M.Flush()
ok(totems.shown == 3, "unstacked: one icon each")
db.stack = true; R.ApplySection("totems"); M.Flush()
-- Find the stacked icon and check count and time (soonest copy: 95 + 20 = 115 -> 15 s).
local found
for _, child in ipairs({ bar:GetChildren() }) do
    if child.countText and child:IsShown() and child.countText:GetText() == "2" then found = child end
end
ok(found and found.slot == 1 and found.time:GetText() == "15 s", "count 2, timed by the copy that ends first: "
    .. tostring(found and found.time:GetText()))
-- Fold: one icon (the one that ends first) and "+N" on the arrow; the arrow toggles it.
slots[4] = { "Searing Totem", 99, 60, 3003 }
BlizzardUpdate()
ok(bar.arrow:IsShown() and totems.shown == 3, "expanded: every icon plus the fold arrow")
bar.arrow:GetScript("OnClick")(bar.arrow)
local first
for _, child in ipairs({ bar:GetChildren() }) do if child.slot and child:IsShown() then first = child end end
ok(db.collapsed and totems.shown == 1 and first and first.slot == 3 and bar.arrow.more:GetText() == "+2",
    "folded by the arrow: only the one ending first (Consecration, 11 s) and +2 on the arrow")
bar.arrow:GetScript("OnClick")(bar.arrow)
ok(not db.collapsed and totems.shown == 3 and bar.arrow.more:GetText() == "", "unfolded again: all three")
db.foldable = false; R.ApplySection("totems"); M.Flush()
ok(not bar.arrow:IsShown(), "fold arrow switched off: no arrow")
db.foldable = true; slots[4] = nil; BlizzardUpdate()
-- Secret data in combat (seen in game): Blizzard stays hidden, our bar keeps every icon
-- (not stacked: secrets cannot be compared) and copies Blizzard's time text.
-- A new summon of the same spell: held a moment, then joins its stack (count 2 -> 3), never alone.
slots[4] = { "Wild Imp", now, 20, 1001 }
totemFrame:Update(); M.Flush()
ok(totems.shown == 2 and totems.active == 3, "new summon held for a moment, not shown alone")
now = now + 0.5; totemFrame:Update(); M.Flush()
local three = false
for _, child in ipairs({ bar:GetChildren() }) do if child:IsShown() and child.countText and child.countText:GetText() == "3" then three = true end end
ok(totems.shown == 2 and three, "then it joins the stack directly: 3")
slots[4] = nil; BlizzardUpdate()
M.secretTotems = true
BlizzardUpdate()
local function Shown()
    local list = {}
    for _, child in ipairs({ bar:GetChildren() }) do if child.slot and child:IsShown() then list[#list + 1] = child end end
    return list
end
local one = Shown()
ok(totemFrame:GetAlpha() == 0 and bar:IsShown() and #one == 1 and one[1].countText:GetText() == "3",
    "hidden data in combat: still ONE icon with the count (3): " .. totems.status)
ok(one[1].time:GetText() == M.SECRET, "hidden data: time copied from Blizzard's button")
pooled[1].Duration:SetText("7 s")
ok(Shown()[1].time:GetText() == "7 s", "Blizzard's time updates are copied as they happen")
-- A new summon in combat: the same icon, count 4.
slots[4] = { "Wild Imp", now, 20, 1001 }; BlizzardUpdate()
one = Shown()
ok(#one == 1 and one[1].countText:GetText() == "4", "another summon in combat: same icon, count 4")
slots[4] = nil; BlizzardUpdate()
-- Shamans: totems are different spells, so hidden ones stay one icon each, in cast order.
_G.UnitClass = function() return "Shaman", "SHAMAN" end
local keep = slots[1]; slots[1] = nil; BlizzardUpdate()
slots[1] = keep; now = now + 3; BlizzardUpdate()
local drawn = {}
for _, child in ipairs(Shown()) do local _, _, _, x = child:GetPoint(1); drawn[#drawn + 1] = { child.slot, x } end
table.sort(drawn, function(a, b) return a[2] < b[2] end)
ok(#drawn == 3 and drawn[3][1] == 1, "shaman, hidden data: one icon each, in cast order (last: slot " .. tostring(drawn[3] and drawn[3][1]) .. ")")
_G.UnitClass = function() return M.SECRET, M.SECRET end
BlizzardUpdate()
ok(#Shown() == 3, "the class hidden too: the one already known is used, still one icon each (" .. #Shown() .. ")")
_G.UnitClass = function() return "Warrior", "WARRIOR" end
M.secretTotems = false
BlizzardUpdate()
ok(totems.shown == 2 and totemFrame:GetAlpha() == 0, "readable again: stacked back to 2 icons")
-- Spacing: row width follows the setting.
db.spacing = 0; R.ApplySection("totems"); M.Flush()
local tight = bar:GetWidth()
db.spacing = 20; R.ApplySection("totems"); M.Flush()
-- two icons and the fold arrow: one gap between the icons, one before the arrow (at least 2)
ok(bar:GetWidth() - tight == 38, "space between icons changes the bar width (" .. tight .. " -> " .. bar:GetWidth() .. ")")
db.spacing = 4; R.ApplySection("totems"); M.Flush()
-- Direction: the main icon sits at the top of the placed box (Descending) or its bottom (Ascending).
db.vertical = true; db.anchor = { 500, 400 }; db.scale = 1; db.spacing = 4
db.ascending = false; R.ApplySection("totems"); M.Flush()
local p, _, _, x, y = bar:GetPoint(1)
ok(p == "TOPLEFT" and x == 500 and y == 400, "Descending: anchored at the top of the box (" .. tostring(p) .. " " .. tostring(y) .. ")")
db.ascending = true; R.ApplySection("totems"); M.Flush()
p, _, _, x, y = bar:GetPoint(1)
ok(p == "BOTTOMLEFT" and x == 500 and y == 400 - (3 * 32 + 2 * 4), "Ascending: anchored at the bottom of the same box (" .. tostring(p) .. " " .. tostring(y) .. ")")
db.ascending = false; R.ApplySection("totems"); M.Flush()
p, _, _, x, y = bar:GetPoint(1)
ok(p == "TOPLEFT" and y == 400, "back to Descending: same top again, no drift")
db.vertical = false; R.ApplySection("totems"); M.Flush()
-- Unlock: placeholders while empty, bar takes the mouse.
slots = {}; BlizzardUpdate()
db.unlocked = true; R.ApplySection("totems"); M.Flush()
ok(bar:IsShown() and bar:IsMouseEnabled() and totems.shown == 3, "unlocked with nothing active: preview icons to place the bar")
db.unlocked = false; R.ApplySection("totems"); M.Flush()
ok(not bar:IsShown(), "locked and empty: bar hidden")
-- Native again: everything back.
db.style = "native"; R.ApplySection("totems"); M.Flush()
ok(totemFrame:GetAlpha() == 1 and pooled[1]:IsMouseEnabled() == true, "Native: Blizzard's frame and clicks restored")
local errs = {}
for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
ok(#errs == 0, "no addon warnings " .. table.concat(errs, " | "))
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
