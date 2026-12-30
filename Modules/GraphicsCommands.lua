local R = RaimkUIForever
local api = R.GraphicsCVar
local module = {}
-- Exact user-requested values. Availability is checked on the running client;
-- accepting a CVar value does not prove its visual effect or supported bounds.
module.entries = {
    -- Each description ends with its load on the graphics card, so players on modest or
    -- hot-running PCs know what they are switching on. Grass is the costly group:
    -- the guides' tests put the grass commands at roughly 20 FPS.
    { name = "groundEffectDensity", value = "256", label = "Ground detail density (full)",
        description = "The densest grass and ground details. HEAVY: clearly more work and heat for the graphics card." },
    { name = "groundEffectFade", value = "370", label = "Ground detail fade",
        description = "Grass fades in softly instead of popping up. Light." },
    { name = "groundEffectDist", value = "500", label = "Ground detail distance",
        description = "Draws grass much farther away. HEAVY together with a high density." },
    { name = "ResampleAlwaysSharpen", value = "1", label = "Image sharpening",
        description = "Sharper image at 100% render scale; strength is the game's Resample Sharpness slider. Light." },
    { name = "weatherDensity", value = "3", label = "Weather density",
        description = "Thicker rain and snow. Light, and only while the weather is active." },
    { name = "cameraDistanceMaxZoomFactor", value = "4.0", label = "Camera zoom limit",
        description = "Requests a farther zoom-out limit. Does not move the camera automatically." },
}
local allowed = {}
for _, entry in ipairs(module.entries) do allowed[entry.name] = entry end
local managed = {}
for _, entry in ipairs(module.entries) do managed[#managed + 1] = entry end
managed[#managed + 1] = { name = "CameraReduceUnexpectedMovement", value = "1" }
allowed.CameraReduceUnexpectedMovement = managed[#managed]
local watchedNames = {}
for name in pairs(allowed) do watchedNames[name:lower()] = true end
local imageOptions = {
    maxCamera = { { "cameraDistanceMaxZoomFactor", "2.0" } },
    cameraComfort = { { "CameraReduceUnexpectedMovement", "1" } },
    -- A middle step for grass. Guides give 64 as the least worth using
    -- and 128-256 for dense grass; it shares the backup of the 256 command.
    mediumGrass = { { "groundEffectDensity", "128" } },
}
local IMAGE_KEYS = { "maxCamera", "cameraComfort", "mediumGrass" }
local function DB() return R.GetDB().graphicsCommands end
local function Plain(value) return not R.Secret(value) and type(value) == "string" end
local function ValidValue(name, value)
    return Plain(value) and (value == allowed[name].value or
        (name == "cameraDistanceMaxZoomFactor" and value == "2.0") or
        (name == "groundEffectDensity" and value == "128"))
end
local function ImagePending()
    local db = DB()
    if type(db.imagePending) ~= "table" then db.imagePending = {} end
    return db.imagePending
end
local function State(name)
    local db = DB()
    if type(db.states[name]) ~= "table" then db.states[name] = {} end
    return db.states[name]
end
local function Notify()
    if R.RefreshGraphicsOptions then R.RefreshGraphicsOptions() end
    if R.RefreshGraphicsCommands then R.RefreshGraphicsCommands() end
end
function module:Audit()
    if self.writing then return end
    for _, entry in ipairs(managed) do
        local state = State(entry.name)
        if state.enabled and not api.Equal(api.Read(entry.name), state.value or entry.value) then
            state.enabled = false
            state.status = "Changed externally; saved value is still available to restore."
        end
    end
end
function module:GetCommandState(name)
    if not allowed[name] then return end
    local state = State(name)
    local current, reason = api.Read(name)
    local pending = DB().pending[name]
    local checked = state.enabled == true and api.Equal(current, allowed[name].value)
    if pending ~= nil then checked = pending end
    local message = state.status or "Off; value will be checked when selected."
    if not current then message = reason or "Unavailable"
    elseif pending ~= nil then message = "Pending: waiting for combat restrictions to end."
    elseif checked then message = "Enabled; client accepted the requested value."
    elseif state.enabled then message = "Its other option is active with a different value; the original backup is shared." end
    for key, rows in pairs(imageOptions) do
        if ImagePending()[key] ~= nil then
            for _, row in ipairs(rows) do
                if row[1] == name then
                    checked = ImagePending()[key] and api.Equal(row[2], allowed[name].value)
                    message = "Pending: its other option changes after combat."
                end
            end
        end
    end
    return checked, message, current
end
local function Change(name, enabled, value)
    local state, entry = State(name), allowed[name]
    value = value or entry.value
    if not enabled then
        state.enabled = false
        if state.backup == nil then state.status = "Off."; return true end
        if api.Write(name, state.backup) then
            state.backup = nil
            state.value = nil
            state.status = "Previous value restored."
            return true
        else state.status = "Restore failed; saved value kept. Retry with this page's Restore button."; return false end
    end
    local before, reason = api.Read(name)
    if not before then state.enabled = false; state.status = reason; return false end
    local previousBackup = state.backup
    if state.backup == nil then state.backup = before end
    if api.Write(name, value) then
        state.enabled = true
        state.value = value
        state.status = "Enabled; client accepted the requested value."
        return true
    else
        state.enabled = false
        if api.Write(name, before) then
            state.backup = previousBackup
            state.status = "Requested value rejected or clamped; previous value restored."
        else state.status = "Apply/restore failed; saved value kept. Use this page's Restore button." end
        return false
    end
end
local function ImageChange(key, enabled)
    local rows, before = imageOptions[key], {}
    if not enabled then
        for _, row in ipairs(rows) do Change(row[1], false) end
        return
    end
    -- Preserve a previously active camera value if a replacement is rejected.
    for _, row in ipairs(rows) do
        local name, value = row[1], api.Read(row[1])
        if not value then
            State(name).status = "Option unavailable; camera values were not changed."
            return
        end
        local state = State(name)
        before[#before + 1] = { name = name, current = value, backup = state.backup,
            enabled = state.enabled, value = state.value, status = state.status }
    end
    for i, row in ipairs(rows) do
        if not Change(row[1], true, row[2]) then
            for j = i, 1, -1 do
                local old = before[j]
                local state = State(old.name)
                if api.Write(old.name, old.current) then
                    state.backup, state.enabled, state.value = old.backup, old.enabled, old.value
                    state.status = "Option rejected; previous camera values restored."
                else
                    state.enabled = false
                    state.status = "Restore incomplete; use Restore camera settings to retry."
                end
            end
            return
        end
    end
end
function module:GetImageOptionState(key)
    local rows = imageOptions[key]
    if not rows then return end
    local pending = ImagePending()[key]
    if pending ~= nil then return pending, "Pending: waiting for combat restrictions to end." end
    local all, details, status = true, {}, nil
    for _, row in ipairs(rows) do
        local state, current, reason = State(row[1]), api.Read(row[1])
        local active = state.enabled and api.Equal(current, row[2])
        if DB().pending[row[1]] ~= nil then
            active = DB().pending[row[1]] and api.Equal(allowed[row[1]].value, row[2])
            status = "Pending: Advanced commands change after combat."
        end
        all = all and active
        local label = row[1] == "groundEffectDensity" and "Density" or
            (row[1] == "CameraReduceUnexpectedMovement" and "Camera comfort" or "Zoom factor")
        details[#details + 1] = label .. ": " .. (current or reason or "unavailable")
        if not active and not status then status = state.status end
    end
    return all == true, table.concat(details, "  |  ") .. (status and ("\n" .. status) or "")
end
function module:SelectImageOption(key, enabled)
    if not imageOptions[key] or type(enabled) ~= "boolean" or not R.ready or not R.compatible then return end
    for _, row in ipairs(imageOptions[key]) do DB().pending[row[1]] = nil end
    ImagePending()[key] = enabled
    self:Apply(); Notify()
end
function module:Apply()
    if not R.ready or not R.compatible then return end
    local pending = DB().pending
    if not next(pending) and not next(ImagePending()) then return end
    if api.Locked() then R.Defer("graphicsCommands"); return end
    self.writing = true
    for _, entry in ipairs(managed) do
        local wanted = pending[entry.name]
        if wanted ~= nil then
            pending[entry.name] = nil
            Change(entry.name, wanted)
        end
    end
    for _, key in ipairs(IMAGE_KEYS) do
        local wanted = ImagePending()[key]
        if wanted ~= nil then ImagePending()[key] = nil; ImageChange(key, wanted) end
    end
    self.writing = false
    self:Audit()
    Notify()
end
function module:SelectCommand(name, enabled)
    if not allowed[name] or type(enabled) ~= "boolean" then return end
    if not R.ready or not R.compatible then
        State(name).status = "Unsupported client; command not applied."; Notify(); return
    end
    DB().pending[name] = enabled
    for key, rows in pairs(imageOptions) do
        for _, row in ipairs(rows) do if row[1] == name then ImagePending()[key] = nil end end
    end
    self:Apply()
    Notify()
end
function module:OnLogin()
    local db = DB()
    for name, state in pairs(db.states) do
        if not allowed[name] or type(state) ~= "table" then db.states[name] = nil
        else
            if not Plain(state.backup) then state.backup = nil end
            if not ValidValue(name, state.value) then state.value = allowed[name].value end
            state.enabled = state.enabled == true and state.backup ~= nil
            if not Plain(state.status) then state.status = nil end
        end
    end
    for key, wanted in pairs(ImagePending()) do
        if not imageOptions[key] or type(wanted) ~= "boolean" then ImagePending()[key] = nil end
    end
    for name, wanted in pairs(db.pending) do
        if not allowed[name] or type(wanted) ~= "boolean" then db.pending[name] = nil end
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
    if not watchedNames[name:lower()] then return end
    module.queued = true
    C_Timer.After(0, function() module.queued = false; module:Audit(); Notify() end)
end)
R.RegisterModule("graphicsCommands", module)
