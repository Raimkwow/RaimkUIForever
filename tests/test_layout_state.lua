-- Usage: lua test_layout_state.lua <addon dir>
-- Layout states (Layout.lua, 1.6.0): a value we wrote while the game hid its read must still be
-- known as ours once the read is public again, so turning the option off gives Blizzard's back.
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
M.Fire("ADDON_LOADED", "RaimkUIForever"); M.Fire("PLAYER_LOGIN"); M.Flush()

-- A bar and a text whose reads the game hides for a while (another player's frame, a dungeon).
local hidden = false
local bar = M.New("StatusBar", "SomeBar", UIParent)
bar._fill = "STANDARD"
function bar:GetFillStyle() if hidden then return M.SECRET end return self._fill end
local text = M.New("FontString", "SomeText", UIParent)
text._justify = "CENTER"
function text:GetJustifyH() if hidden then return M.SECRET end return self._justify end
local tex = M.New("Texture", "SomeTexture", UIParent)
local plan = {
    { bar, "fillStyle", { "REVERSE" }, { "STANDARD" } },
    { text, "justify", { "LEFT" }, { "CENTER" } },
    { tex, "color", { 0.2, 0.3, 0.4, 1 } },
}
local state = R.NewLayoutState()
hidden = true
ok(state:Set(plan), "applied while the game hides the reads")
ok(bar._fill == "REVERSE" and text._justify == "LEFT", "our values are on")
hidden = false
ok(state:Set(plan), "applied again once the reads are public")
ok(state:Restore(), "turned off")
ok(bar._fill == "STANDARD", "Blizzard's own fill direction comes back (" .. tostring(bar._fill) .. ")")
ok(text._justify == "CENTER", "Blizzard's own text alignment comes back (" .. tostring(text._justify) .. ")")
ok(tex._color[1] == 1 and tex._color[4] == 1, "Blizzard's own colour comes back")

-- A mask swapped for our own file while the game hid its atlas: the file's load mode is not part
-- of what the game reads back, so the swap is still known as ours.
local mask = M.New("MaskTexture", "SomeMask", UIParent, { atlas = "Native-Mask" })
function mask:GetAtlas() if hidden then return M.SECRET end return self._atlas end
local maskPlan = { { mask, "textureSource", { file = "Interface\\AddOns\\Mask.tga", mask = true }, { atlas = "Native-Mask" } } }
state = R.NewLayoutState()
hidden = true
ok(state:Set(maskPlan) and mask._file == "Interface\\AddOns\\Mask.tga", "mask swapped while its atlas is hidden")
hidden = false
ok(state:Set(maskPlan), "applied again once it is public")
ok(state:Restore() and mask._atlas == "Native-Mask", "turned off: Blizzard's own mask comes back (" .. tostring(mask._atlas or mask._file) .. ")")

-- Blizzard changing the value itself is still learnt as its new native.
state = R.NewLayoutState()
ok(state:Set(plan) and bar._fill == "REVERSE", "applied")
bar._fill = "CENTER"
ok(state:Set(plan) and bar._fill == "REVERSE", "Blizzard changed it; ours goes back on")
ok(state:Restore() and bar._fill == "CENTER", "turned off: Blizzard's newer value, not the first one")
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)