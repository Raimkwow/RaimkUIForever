local R = RaimkUIForever
local module = {}
local revision = "2026-11-10.1"
local presets = { Performance = 1, Balanced = 2, Quality = 3 }
-- Native Forever settings (client 1.60.1.70862). Columns: Performance, Balanced, Quality.
-- Level names checked on the live menu: shadows 0-5 = Low, Fair, Good, High,
-- Ultra, Ultra High; compute effects 0-4 = Off, Low, Good, High, Ultra High; secondary
-- lighting 1 = Good, 2 = High; SSAO and depth 2 = Good; spell density 0 = Essential.
-- Distance sliders are 0..9 here and 1..10 in the menu.
-- Tuning follows the measured cost of each setting: the top
-- step of secondary lighting, compute effects and shadows costs far more than it shows, so
-- Quality stops one step below it. Design choices within native ranges, not FPS promises.
local entries = {
    { "graphicsShadowQuality", 1, 2, 3 },
    { "graphicsLiquidDetail", 1, 2, 3 },
    { "graphicsPBRLiquidDetail", 0, 1, 2, feature = "IsPBRWaterSupported" },
    { "graphicsParticleDensity", 2, 4, 5, particles = true, minimum = 1 },
    { "graphicsSSAO", 0, 2, 3 },
    { "graphicsDepthEffects", 0, 1, 2 },
    { "graphicsComputeEffects", 1, 3, 3 },
    { "graphicsOutlineMode", 1, 2, 2, feature = "IsOutlineModeSupported", minimum = 1 },
    { "graphicsTextureResolution", 1, 2, 2 },
    { "graphicsSpellDensity", 0, 0, 2, feature = "IsSpellVisualDensitySystemSupported" },
    { "graphicsProjectedTextures", 1, 1, 1, minimum = 1 },
    { "graphicsLightMode", 0, 1, 2, feature = "IsSecondaryLightingSupported" },
    { "graphicsViewDistance", 5, 7, 9, slider = true },
    { "graphicsEnvironmentDetail", 4, 7, 9, slider = true },
    { "graphicsGroundClutter", 2, 4, 8, slider = true },
    { "textureFilteringMode", 3, 5, 5, direct = true },
    -- Blizzard withdrew this option on October 1. Retain only for restoring
    -- a snapshot from 0.6.0, never for a new profile write.
    { "shadowrt", retired = true },
}
local allowed, watchedNames = {}, {}
for _, entry in ipairs(entries) do
    allowed[entry[1]] = true
    watchedNames[entry[1]:lower()] = true
end
local function DB() return R.GetDB().graphics end
local function Plain(value) return not R.Secret(value) and type(value) == "string" end
local function Equal(a, b)
    if not Plain(a) or not Plain(b) then return false end
    if a == b then return true end
    local x, y = tonumber(a), tonumber(b)
    return x ~= nil and y ~= nil and x == y
end
local function Read(name)
    if not C_CVar or type(C_CVar.GetCVarInfo) ~= "function" then return nil, "API unavailable" end
    local ok, value, default, account, character, locked, secure, readOnly = pcall(C_CVar.GetCVarInfo, name)
    if not ok or not Plain(value) then return nil, "Unavailable or restricted" end
    -- GetCVarInfo (CVarDocumentation 70862): value, defaultValue, isStoredServerAccount,
    -- isStoredServerCharacter, isLockedFromUser, isSecure, isReadOnly. "Stored server"
    -- only means the value is synced; Blizzard's own settings write those with SetCVar
    -- (camera zoom, CameraReduceUnexpectedMovement). Unknown flags still fail closed and
    -- locked, secure or read-only CVars are never written.
    if R.Secret(locked) or R.Secret(secure) or R.Secret(readOnly) then return nil, "Restricted flags" end
    if locked ~= false or secure ~= false or readOnly ~= false then
        return nil, "Locked by the game"
    end
    return value
end
local function Feature(name)
    local fn = C_VideoOptions and C_VideoOptions[name]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn)
    if not ok or R.Secret(value) or type(value) ~= "boolean" then return nil end
    return value
end
local function Supported(entry, value)
    if entry.slider then return value >= 0 and value <= 9 end
    local fn = IsGraphicsSettingValueSupported
    if entry.direct then fn = IsGraphicsCVarValueSupported end
    if type(fn) ~= "function" then return false end
    local ok, code
    if entry.direct then ok, code = pcall(fn, entry[1], value)
    else ok, code = pcall(fn, entry[1], value, false) end
    return ok and not R.Secret(code) and code == 0
end
local function Resolve(entry, index)
    if entry.retired then return nil, "Withdrawn by Blizzard; restore-only" end
    if entry.feature and Feature(entry.feature) ~= true then return nil, "Feature unavailable" end
    local wanted = entry[index + 1]
    if entry.particles then
        local lighting = Feature("IsSecondaryLightingSupported")
        if lighting == nil then return nil, "Lighting capability unknown" end
        if lighting then wanted = wanted - 1 end
    end
    for value = wanted, entry.minimum or 0, -1 do
        if Supported(entry, value) then
            return tostring(value), value == wanted and "Applied" or "Hardware fallback"
        end
    end
    return nil, "No supported value"
end
local function Write(name, value)
    local before = Read(name)
    if not before or not Plain(value) then return false end
    if Equal(before, value) then return true end
    if not C_CVar or type(C_CVar.SetCVar) ~= "function" then return false end
    local ok, success = pcall(C_CVar.SetCVar, name, value)
    local after = Read(name)
    return ok and not R.Secret(success) and success == true and Equal(after, value)
end
local function Notify()
    if R.RefreshGraphicsOptions then R.RefreshGraphicsOptions() end
end
local Locked = R.MutationsLocked
function module:Audit()
    local db = DB()
    if self.writing or db.preset == "None" or db.pending then return end
    local found = false
    for name, value in pairs(db.applied) do
        if allowed[name] then
            found = true
            if not Equal(Read(name), value) then
                db.preset = "None"
                self.status = "Settings changed outside the preset. Your changes have been kept."
                return
            end
        end
    end
    if not found then db.preset = "None" end
end
function module:RestorePrevious()
    local db, failed = DB(), 0
    self.writing = true
    -- Explicit restore returns every managed setting to the initial snapshot.
    -- Keep failed records across reload so restoration can be retried.
    for _, entry in ipairs(entries) do
        local name = entry[1]
        if db.backup[name] ~= nil then
            if Write(name, db.backup[name]) then
                db.backup[name], db.applied[name] = nil, nil
            elseif entry.retired and not Read(name) then
                -- Withdrawn CVar: nothing is left to restore, so do not report a failure forever.
                db.backup[name], db.applied[name] = nil, nil
            else failed = failed + 1 end
        end
    end
    self.writing = false
    db.preset = "None"
    self.status = failed == 0 and "Previous settings restored." or
        ("Restore incomplete: " .. failed .. " settings. Use Restore previous settings to retry.")
end
function module:ApplyPreset(preset)
    local db, plan, details = DB(), {}, {}
    local index = presets[preset]
    local adapted, skipped = 0, 0
    -- Prepare every write before changing anything; the backup survives preset switches.
    for _, entry in ipairs(entries) do
        local name = entry[1]
        local current, reason = Read(name)
        local desired, result
        if current then desired, result = Resolve(entry, index) else result = reason end
        if desired then
            plan[#plan + 1] = { name = name, before = current, desired = desired,
                backup = db.backup[name], applied = db.applied[name] }
            if result == "Hardware fallback" then adapted = adapted + 1 end
        else skipped = skipped + 1 end
        details[#details + 1] = { cvar = name, value = desired, result = result }
    end
    db.report = { requested = preset, build = R.clientBuild, revision = revision, settings = details,
        supported = #plan, skipped = skipped, adapted = adapted, completed = false }
    if #plan == 0 then
        self.status = "No verified settings are available on this client. Nothing was changed."
        return
    end
    local touched, failed = {}, false
    self.writing = true
    for _, row in ipairs(plan) do
        if db.backup[row.name] == nil then db.backup[row.name] = row.before end
        touched[#touched + 1] = row
        if not Write(row.name, row.desired) then failed = true; break end
        db.applied[row.name] = row.desired
    end
    if failed then
        local rollbackFailed = 0
        for i = #touched, 1, -1 do
            local row = touched[i]
            if Write(row.name, row.before) then
                db.backup[row.name], db.applied[row.name] = row.backup, row.applied
            else
                rollbackFailed = rollbackFailed + 1
                db.applied[row.name] = Read(row.name)
            end
        end
        if rollbackFailed > 0 then db.preset = "None" end
        self.status = rollbackFailed == 0 and "The client rejected a setting. Changes were rolled back." or
            "Apply failed; some values could not be restored. Use Restore previous settings to retry."
    else
        db.preset = preset
        db.revision = revision
        db.report.completed = true
        self.status = string.format("%d verified settings; %d hardware fallbacks; %d omitted.", #plan, adapted, skipped)
    end
    self.writing = false
end
function module:Apply()
    local db = DB()
    -- Ordinary UI/target/bag events never reapply a graphics preset.
    if not db.pending or not R.ready or not R.compatible then return end
    if Locked() then R.Defer("graphics"); return end
    local requested = db.pending
    db.pending = nil
    if requested == "None" then self:RestorePrevious()
    elseif presets[requested] then self:ApplyPreset(requested) end
    Notify()
end
function module:SelectPreset(preset)
    if preset ~= "None" and not presets[preset] then return end
    if not R.ready or not R.compatible then
        self.status = "Graphics presets are unavailable on this client."; Notify(); return
    end
    DB().pending = preset
    self.status = Locked() and "Waiting for combat restrictions to end." or "Applying settings..."
    self:Apply()
    Notify()
end
function module:OnLogin()
    local db = DB()
    if not presets[db.preset] then db.preset = "None" end
    if db.pending ~= "None" and not presets[db.pending] then db.pending = nil end
    -- Only the allowlist may be restored, even after SavedVariables edits.
    for _, map in ipairs({ db.backup, db.applied }) do
        for name, value in pairs(map) do
            if not allowed[name] or not Plain(value) then map[name] = nil end
        end
    end
    if db.preset ~= "None" and db.revision ~= revision then
        db.preset = "None"
        self.status = "Preset tuning has changed. Select a preset to apply it; your backup is preserved."
    end
    self:Audit()
end
function module:PrintDetails()
    local report = DB().report -- saved: nothing in it is taken for granted
    if type(report) ~= "table" or type(report.settings) ~= "table" then
        R.Print("Select a graphics preset to inspect its verified settings."); return
    end
    R.Print("Graphics: " .. tostring(report.requested) .. "; client " .. tostring(report.build))
    for _, row in ipairs(report.settings) do
        if type(row) == "table" and row.cvar ~= nil and allowed[row.cvar] then
            R.Print(row.cvar .. ": current=" .. (Read(row.cvar) or "unavailable") .. "; requested=" ..
                tostring(row.value or "unchanged") .. " (" .. tostring(row.result) .. ")")
        end
    end
    if not report.completed then R.Print("This request did not complete; the listed values are not an active profile.") end
end
local events = CreateFrame("Frame")
events:RegisterEvent("CVAR_UPDATE")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:SetScript("OnEvent", function(_, event, name)
    if not R.ready then return end
    if event == "PLAYER_REGEN_ENABLED" then module:Apply(); return end
    if module.writing or R.Secret(name) or type(name) ~= "string" then return end
    -- CVAR_UPDATE uses CVar names. Filter unrelated updates before scheduling work.
    if not watchedNames[name:lower()] or module.queued then return end
    module.queued = true
    C_Timer.After(0, function() module.queued = false; module:Audit(); Notify() end)
end)
-- Shared guarded CVar access; commands remain a separate allowlist and state.
R.GraphicsCVar = { Read = Read, Write = Write, Equal = Equal, Locked = Locked }
R.RegisterModule("graphics", module)
