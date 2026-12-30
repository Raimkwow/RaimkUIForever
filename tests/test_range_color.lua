-- Usage: lua test_range_color.lua <addon dir>
-- Range tint on action buttons (ActionBars.lua, 1.6.0): back in range, the icon gets Blizzard's
-- latest usable colour, also when the game hid reads of the icon as Blizzard painted it.
local dir = arg[1]
package.path = arg[0]:gsub("[^/\\]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
local failures, checks = 0, 0
local function ok(cond, msg)
    checks = checks + 1
    if not cond then failures = failures + 1; io.write("FAIL: " .. msg .. "\n") else io.write("ok   " .. msg .. "\n") end
end
print = function() end
local bar = M.New("Frame", "MultiBarLeft", nil, { protected = true }); _G.MultiBarLeft = bar
local button = M.New("Button", "MultiBarLeftButton1", bar, { protected = true, w = 45, h = 45 })
local icon = M.New("Texture", "MultiBarLeftButton1Icon", button)
button.icon = icon
bar.actionButtons = { button }
local hidden = false
local read = icon.GetVertexColor
function icon:GetVertexColor() if hidden then return M.SECRET, M.SECRET, M.SECRET, M.SECRET end return read(self) end
local colour = { 1, 1, 1 }
function button:UpdateUsable() self.icon:SetVertexColor(colour[1], colour[2], colour[3]) end
_G.ActionButton_UpdateRangeIndicator = function() end
M.Sandbox(); M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.actionBars.rangeColor = true
M.Fire("PLAYER_LOGIN"); M.Flush()
M.Fire("PLAYER_ENTERING_WORLD"); M.Flush()
local function Colour() local r, g, b = read(icon); return string.format("%.2f,%.2f,%.2f", r, g, b) end
button:UpdateUsable()
ActionButton_UpdateRangeIndicator(button, true, false)
ok(Colour() == "0.92,0.26,0.24", "out of range: red icon (" .. Colour() .. ")")
ActionButton_UpdateRangeIndicator(button, true, true)
ok(Colour() == "1.00,1.00,1.00", "back in range: Blizzard's white (" .. Colour() .. ")")
colour, hidden = { 0.4, 0.4, 0.4 }, true
button:UpdateUsable() -- cannot be cast now, while the game hides the icon's colour
hidden = false
ActionButton_UpdateRangeIndicator(button, true, false)
ActionButton_UpdateRangeIndicator(button, true, true)
ok(Colour() == "0.40,0.40,0.40", "back in range after a hidden update: Blizzard's grey, not the old white (" .. Colour() .. ")")
colour = { 0.5, 0.5, 1 }
ActionButton_UpdateRangeIndicator(button, true, false)
button:UpdateUsable() -- out of mana while out of range
ok(Colour() == "0.92,0.26,0.24", "an update while out of range keeps the red (" .. Colour() .. ")")
ActionButton_UpdateRangeIndicator(button, true, true)
ok(Colour() == "0.50,0.50,1.00", "back in range: Blizzard's out-of-mana blue (" .. Colour() .. ")")
RaimkUIForeverDB.actionBars.rangeColor = false
ActionButton_UpdateRangeIndicator(button, true, false)
ok(Colour() == "0.50,0.50,1.00", "option off: no red (" .. Colour() .. ")")
ok(next(R.errors) == nil, "no warnings")
io.write(string.format("-- %d checks, %d failures\n", checks, failures))
os.exit(failures == 0 and 0 or 1)