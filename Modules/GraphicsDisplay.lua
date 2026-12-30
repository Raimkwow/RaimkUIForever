local R = RaimkUIForever
-- Frame-rate cap and image look: small groups of native settings with one choice each.
-- Names verified on Forever 1.60.1.70862 (Config.wtf and the Advanced menu):
-- maxFPS + useMaxFPS = "Max foreground FPS"; Contrast and Brightness are
-- the 0..100 sliders. Gamma, render scale, anti-aliasing, VSync and the background cap
-- are never written. Every group keeps a backup of the values it found the first time,
-- so "Keep your own" puts them back; a value changed elsewhere releases the choice.
local api = R.GraphicsCVar
local module = {}
-- Why these numbers: a foreground cap is the main lever on GPU load, heat and fan noise.
-- Looks: contrast 60 / brightness 40-45 is the published
-- recommendation for Forever's new lighting; 70 is the upper end players report.
module.groups = {
    -- Common screen refresh rates. Any other value: the game's own slider.
    fps = { order = { "60", "100", "144", "240" }, options = {
        ["60"] = { { "maxFPS", "60" }, { "useMaxFPS", "1" } },
        ["100"] = { { "maxFPS", "100" }, { "useMaxFPS", "1" } },
        ["144"] = { { "maxFPS", "144" }, { "useMaxFPS", "1" } },
        ["240"] = { { "maxFPS", "240" }, { "useMaxFPS", "1" } },
    } },
    look = { order = { "vivid", "cinematic" }, options = {
        vivid = { { "Contrast", "60" }, { "Brightness", "45" } },
        cinematic = { { "Contrast", "70" }, { "Brightness", "40" } },
    } },
}
local allowed, watched = {}, {}
for key, group in pairs(module.groups) do
    allowed[key] = {}
    for _, rows in pairs(group.options) do
        for _, row in ipairs(rows) do allowed[key][row[1]] = true; watched[row[1]:lower()] = true end
    end
end
local function Plain(value) return not R.Secret(value) and type(value) == "string" end
local function State(key)
    local db = R.GetDB().graphicsDisplay
    if type(db[key]) ~= "table" then db[key] = {} end
    if type(db[key].backup) ~= "table" then db[key].backup = {} end
    return db[key]
end
local function Notify() if R.RefreshGraphicsOptions then R.RefreshGraphicsOptions() end end

-- Puts the saved values back. Failed ones stay in the backup for another try.
local function Restore(key)
    local state, failed = State(key), 0
    for name, value in pairs(state.backup) do
        if api.Write(name, value) then state.backup[name] = nil else failed = failed + 1 end
    end
    state.choice = nil
    state.status = failed == 0 and "Your previous values are back." or "Restore incomplete; pick Keep your own again to retry."
end
local function Choose(key, option)
    local state, rows, before = State(key), module.groups[key].options[option], {}
    -- Read everything first: nothing is written unless every setting can be.
    for i, row in ipairs(rows) do
        local current, reason = api.Read(row[1])
        if not current then state.status = row[1] .. ": " .. (reason or "unavailable") .. ". Nothing was changed."; return end
        before[i] = current
    end
    local fresh = {} -- backups made by this attempt
    for i, row in ipairs(rows) do
        if state.backup[row[1]] == nil then state.backup[row[1]] = before[i]; fresh[row[1]] = true end
        if not api.Write(row[1], row[2]) then
            -- Rejected or clamped: undo this attempt, keep any older backup.
            -- A value that cannot be put back now keeps its backup, so "Keep your own" can retry.
            local undone = true
            for j = i, 1, -1 do
                local name = rows[j][1]
                if not (api.Write(name, before[j]) or api.Equal(api.Read(name), before[j])) then undone = false
                elseif fresh[name] then state.backup[name] = nil end
            end
            state.status = "The game refused " .. row[1] .. " " .. row[2] .. ". "
                .. (undone and "Nothing was changed." or "Pick Keep your own to put your values back.")
            return
        end
    end
    state.choice, state.status = option, nil
end
function module:Apply()
    if not R.ready or not R.compatible then return end
    local waiting = false
    for key in pairs(self.groups) do if State(key).pending ~= nil then waiting = true end end
    if not waiting then return end
    if api.Locked() then R.Defer("graphicsDisplay"); return end
    self.writing = true
    for key in pairs(self.groups) do
        local state = State(key)
        local wanted = state.pending
        if wanted ~= nil then
            state.pending = nil
            if wanted == "None" then Restore(key) else Choose(key, wanted) end
        end
    end
    self.writing = false
    Notify()
end
-- option: one of the group's keys, or "None" to restore.
function module:Select(key, option)
    local group = self.groups[key]
    if not group or (option ~= "None" and not group.options[option]) then return end
    local state = State(key)
    if not R.ready or not R.compatible then state.status = "Unavailable on this client."; Notify(); return end
    state.pending = option
    self:Apply()
    Notify()
end
-- A choice stays "on" only while the game still holds its values.
function module:Audit()
    if self.writing then return end
    for key, group in pairs(self.groups) do
        local state = State(key)
        if state.choice and state.pending == nil then
            for _, row in ipairs(group.options[state.choice] or {}) do
                if not api.Equal(api.Read(row[1]), row[2]) then
                    state.choice = nil
                    state.status = "Changed in the game's own options; your earlier values are still saved."
                    break
                end
            end
        end
    end
end
-- choice (or "None"), a status line, and the live values of the group's settings.
function module:GetState(key)
    local group = self.groups[key]
    if not group then return end
    local state, seen, parts = State(key), {}, {}
    for _, option in ipairs(group.order) do
        for _, row in ipairs(group.options[option]) do
            if not seen[row[1]] then
                seen[row[1]] = true
                parts[#parts + 1] = row[1] .. " " .. (api.Read(row[1]) or "unavailable")
            end
        end
    end
    local message = state.pending ~= nil and "Waiting for combat to end." or state.status
    return state.pending or state.choice or "None", message, table.concat(parts, "  ·  ")
end
function module:OnLogin()
    for key, group in pairs(self.groups) do
        local state = State(key)
        for name, value in pairs(state.backup) do
            if not allowed[key][name] or not Plain(value) then state.backup[name] = nil end
        end
        if state.choice ~= nil and not group.options[state.choice] then state.choice = nil end
        if state.pending ~= nil and state.pending ~= "None" and not group.options[state.pending] then state.pending = nil end
        if not Plain(state.status) then state.status = nil end
    end
    self:Audit()
end
local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("CVAR_UPDATE")
events:SetScript("OnEvent", function(_, event, name)
    if not R.ready then return end
    if event == "PLAYER_REGEN_ENABLED" then module:Apply(); return end
    if module.writing or module.queued or R.Secret(name) or type(name) ~= "string" then return end
    if not watched[name:lower()] then return end
    module.queued = true
    C_Timer.After(0, function() module.queued = false; module:Audit(); Notify() end)
end)
R.RegisterModule("graphicsDisplay", module)
