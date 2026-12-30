-- Usage: texlua test_bg_colors.lua <addon dir>
-- 1.3.0: in battlegrounds the game hides a player's class (UnitClass returns a secret token).
-- The token goes straight to C_ClassColor.GetClassColor and the colour straight to
-- SetStatusBarColor (both accept secrets from addons); nothing is read or compared.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
local target = M.BuildTargetFrame("TargetFrame")
M.BuildTargetFrame("FocusFrame")
local failures, checks = 0, 0
local function ok(c, msg) checks = checks + 1; io.write((c and "ok   " or "FAIL: ") .. msg .. "\n"); if not c then failures = failures + 1 end end

-- A player whose class may be hidden. The colour object the game returns carries hidden values.
local hidden, isPlayer = false, true
local lookups = 0
_G.UnitIsPlayer = function() return isPlayer end
_G.UnitClass = function() if hidden then return M.SECRET, M.SECRET, M.SECRET end return "Mage", "MAGE", 8 end
_G.RAID_CLASS_COLORS = { MAGE = { r = 0.25, g = 0.78, b = 0.92 } }
rawset(_G, "C_ClassColor", { GetClassColor = function(token)
    lookups = lookups + 1
    local color = { r = token == M.SECRET and M.SECRET or 0.25, g = token == M.SECRET and M.SECRET or 0.78,
        b = token == M.SECRET and M.SECRET or 0.92 }
    function color:GetRGB() return self.r, self.g, self.b end
    return color
end })

M.Sandbox(); M.LoadAddon(dir)
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
M.Fire("PLAYER_LOGIN"); M.Flush()
local frames = RaimkUIForever.modules.frames
local bar = target.TargetFrameContent.TargetFrameContentMain.HealthBarsContainer.HealthBar
local fill = bar.HealthBarTexture
local rec = frames.units.target
ok(fill._color[1] == 0.25 and rec.classColor.status == "Applied", "open world: public class colour")

-- Battleground: the class is hidden.
hidden = true
frames:QueueRefresh("target"); M.Flush()
ok(fill._color[1] == M.SECRET and fill._color[2] == M.SECRET, "battleground: the game's own class colour is on the bar")
ok(rec.classColor.status:find("hidden by the game", 1, true) ~= nil, "status says so (" .. rec.classColor.status .. ")")
ok(tostring(fill._file):match("neutral"), "neutral fill under the class colour")
ok(not RaimkUIForever.deferred.frames, "nothing deferred")

-- Also in combat. Blizzard repaints its green on every health update: ours goes back on in the
-- same moment (no frame of green), without running the timers.
M.combat = true
bar:SetStatusBarColor(0, 1, 0, 1)
ok(fill._color[1] == M.SECRET, "Blizzard repaints green in combat: class colour back at once")

-- Every read hidden (colour and desaturation), as often in battlegrounds: still painted.
local realRead = RaimkUIForever.Read
RaimkUIForever.Read = function(object, method, ...)
    if method == "GetStatusBarColor" or method == "GetVertexColor" or method == "GetStatusBarDesaturation" then return M.SECRET, M.SECRET, M.SECRET, M.SECRET end
    return realRead(object, method, ...)
end
bar:SetStatusBarColor(0, 1, 0, 1)
ok(fill._color[1] == M.SECRET, "all reads hidden: class colour still painted")
frames:QueueRefresh("target"); M.Flush()
ok(fill._color[1] == M.SECRET and rec.classColor.status:find("hidden by the game", 1, true), "refresh with hidden reads: painted (" .. rec.classColor.status .. ")")
RaimkUIForever.Read = realRead
M.combat = false

-- An ally in the battleground (friendly player, class hidden too): same path.
M.reaction = 5
bar:SetStatusBarColor(0, 1, 0, 1)
ok(fill._color[1] == M.SECRET, "friendly player in a battleground: class colour")
M.reaction = nil

-- Next target an NPC (reaction colour) while the bar's colour reads back hidden.
hidden, isPlayer = false, false
frames:QueueRefresh("target"); M.Flush()
ok(fill._color[1] == 1 and fill._color[2] == 0, "NPC after a hidden class colour: reaction red, no waiting")
ok(rec.classColor.status == "Hostile NPC", "status follows the NPC")

-- Class colours off with a hidden colour on: Blizzard's green comes back.
hidden, isPlayer = true, true
frames:QueueRefresh("target"); M.Flush()
ok(fill._color[1] == M.SECRET, "hidden class colour again")
RaimkUIForeverDB.frames.classColor = false
RaimkUIForeverDB.frames.reactionColor = false
frames:Apply(); M.Flush()
ok(fill._color[1] ~= M.SECRET and fill._color[2] == 1, "option off: native green restored")
ok(lookups > 0, "colour came from the game's class colour lookup")

io.write(string.format("%d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)
