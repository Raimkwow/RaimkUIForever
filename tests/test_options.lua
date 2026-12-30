-- Usage: texlua test_options.lua <addon dir>
-- Flips every boolean setting (and Dark Mode tones) one by one, applies, flips back,
-- in and out of combat, and checks that no module reports an error.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
local target = M.BuildTargetFrame("TargetFrame")
M.BuildTargetFrame("FocusFrame")
M.Sandbox()
M.LoadAddon(dir)
local R = RaimkUIForever
M.Fire("ADDON_LOADED", "RaimkUIForever")
RaimkUIForeverDB.frames.enabled = true
M.Fire("PLAYER_LOGIN"); M.Flush()
local flips, failures = 0, 0
local function Check(label)
    local errs = {}
    for k, v in pairs(R.errors) do errs[#errs + 1] = k .. "=" .. tostring(v) end
    if #errs > 0 then failures = failures + 1; io.write("FAIL " .. label .. ": " .. table.concat(errs, " | ") .. "\n") end
    for k in pairs(R.errors) do R.errors[k] = nil end
end
for _, combat in ipairs({false, true}) do
    for section, values in pairs(R.defaults) do
        if type(values) == "table" then
            for key, value in pairs(values) do
                if type(value) == "boolean" then
                    local db = RaimkUIForeverDB[section]
                    db[key] = not db[key]; M.combat = combat
                    R.ApplySection(section); R.ApplyAll(); M.Flush()
                    target:CheckClassification(); M.Flush()
                    M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
                    Check(section .. "." .. key .. (combat and " (combat)" or ""))
                    db[key] = not db[key]; R.ApplySection(section); R.ApplyAll(); M.Flush()
                    Check(section .. "." .. key .. " back")
                    flips = flips + 1
                end
            end
        end
    end
end
RaimkUIForeverDB.appearance.enabled = true
for _, tone in ipairs({"gray", "bronze"}) do
    RaimkUIForeverDB.appearance.tone = tone; R.ApplyAll(); M.Flush(); Check("tone " .. tone)
end
-- The options window open when a fight starts: the game locks the interface just after the event.
R.OpenOptions(); M.Flush()
local panel = _G.RaimkUIForeverOptions
local function Footer()
    for _, region in ipairs(panel._regions) do
        local text = region._text
        if type(text) == "string" and (text:find("^In combat") or text:find("^Changes apply")) then return text end
    end
    return "?"
end
local function Expect(text, label)
    flips = flips + 1
    if not Footer():find(text, 1, true) then failures = failures + 1; io.write("FAIL " .. label .. ": " .. Footer() .. "\n") end
end
if panel._scripts.OnShow then panel._scripts.OnShow(panel) end
Expect("Changes apply instantly", "footer out of combat")
M.Fire("PLAYER_REGEN_DISABLED"); M.combat = true; M.Flush()
Expect("In combat", "footer when a fight starts")
M.combat = false; M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
Expect("Changes apply instantly", "footer after the fight")
-- The fight ended but the game keeps its limits a little longer: the footer waits for them.
M.combat = true; M.Fire("PLAYER_REGEN_DISABLED"); M.Flush()
M.Fire("PLAYER_REGEN_ENABLED"); M.Flush()
Expect("In combat", "footer while the game still limits the interface")
M.combat = false; M.Fire("ADDON_RESTRICTION_STATE_CHANGED", 0, 0); M.Flush()
Expect("Changes apply instantly", "footer once the limits end")
panel:Hide(); Check("options window")
local status = R.modules.frames.status.target
io.write(string.format("-- %d option flips, %d failures; target status: %s\n", flips, failures, tostring(status)))
os.exit(failures == 0 and status == "Frame Retail Style applied" and 0 or 1)
