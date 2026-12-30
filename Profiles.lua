local R = RaimkUIForever
-- Named, account-wide profiles. Each character picks one; characters without a
-- choice use "Default". Modules keep reading the live sections in
-- RaimkUIForeverDB (frames, appearance, ...): a profile is copied into them on
-- login or switch, and copied back on logout or before a switch. Graphics,
-- graphics commands and panel preferences hold CVar backups / UI state and are
-- deliberately not part of a profile.
local SECTIONS = { "frames", "appearance", "hud", "minimap", "qualityOfLife", "actionBars", "auras", "castBars", "totems", "pvp", "flyouts", "druidMana", "bags" }
local DEFAULT, MAX_PROFILES, MAX_NAME = "Default", 20, 24
R.profileSections = SECTIONS

local function Copy(value)
    if type(value) ~= "table" then return value end
    local copy = {}
    for key, inner in pairs(value) do
        if type(key) == "string" or type(key) == "number" then copy[key] = Copy(inner) end
    end
    return copy
end
local function Store()
    local db = R.GetDB()
    if type(db.profiles) ~= "table" then db.profiles = {} end
    if type(db.profileKeys) ~= "table" then db.profileKeys = {} end
    -- 1.6.0: a damaged settings file can hold a profile that is not a table or a name that is not
    -- text; such entries are dropped instead of breaking every profile action.
    for name, profile in pairs(db.profiles) do
        if type(name) ~= "string" or name == "" or type(profile) ~= "table" then db.profiles[name] = nil end
    end
    for key, name in pairs(db.profileKeys) do
        if type(key) ~= "string" or type(name) ~= "string" then db.profileKeys[key] = nil end
    end
    return db.profiles, db.profileKeys
end
local function Snapshot()
    local db, snapshot = R.GetDB(), {}
    for _, section in ipairs(SECTIONS) do snapshot[section] = Copy(db[section]) end
    return snapshot
end
local function Defaults()
    local snapshot = {}
    for _, section in ipairs(SECTIONS) do snapshot[section] = Copy(R.defaults[section]) end
    return snapshot
end
-- Keys older versions saved and no longer use (Core cleans them from the live settings at
-- load; 1.4.1 also from a profile, so they do not come back with it).
local OBSOLETE = { minimap = { "scale" }, frames = { "targetHealthExtend" },
    appearance = { "borderTint", "borderColor" }, flyouts = { "positions" } }
-- Copy a stored profile into the live sections, filling options added since it was saved.
local function Load(profile)
    local db = R.GetDB()
    for _, section in ipairs(SECTIONS) do
        db[section] = Copy(type(profile[section]) == "table" and profile[section] or {})
        for _, key in ipairs(OBSOLETE[section] or {}) do db[section][key] = nil end
        if section == "frames" then R.SplitNames(db.frames) end
        R.CopyDefaults(R.defaults[section], db[section])
    end
    R.CleanSections(db)
end
local function Find(name)
    local profiles = Store()
    if type(name) ~= "string" then return end
    local lower = string.lower(name)
    for existing in pairs(profiles) do
        if string.lower(existing) == lower then return existing end
    end
end

function R.CharacterKey()
    local okName, name = pcall(UnitName, "player")
    local okRealm, realm = pcall(GetRealmName)
    if not okName or R.Secret(name) or type(name) ~= "string" or name == "" then return nil end
    if not okRealm or R.Secret(realm) or type(realm) ~= "string" then realm = "" end
    return realm ~= "" and (name .. " - " .. realm) or name
end
function R.ActiveProfile() return R.activeProfile or DEFAULT end
function R.ProfileNames()
    local names = {}
    for name in pairs((Store())) do if name ~= DEFAULT then names[#names + 1] = name end end
    table.sort(names, function(a, b) return string.lower(a) < string.lower(b) end)
    table.insert(names, 1, DEFAULT)
    return names
end
function R.ProfileUsers(name)
    local _, keys = Store()
    local count = 0
    for _, assigned in pairs(keys) do if assigned == name then count = count + 1 end end
    if name == DEFAULT then
        -- Characters with no explicit choice also use Default; they are not tracked.
        return count, true
    end
    return count, false
end
function R.SaveProfile()
    if not R.activeProfile then return end
    local profiles = Store()
    profiles[R.activeProfile] = Snapshot()
end
-- PLAYER_LOGIN, before modules initialise: migrate once, then load this character's profile.
function R.LoadProfile()
    local profiles, keys = Store()
    if type(profiles[DEFAULT]) ~= "table" then profiles[DEFAULT] = Snapshot() end
    local key = R.CharacterKey()
    local name = key and keys[key]
    if type(name) ~= "string" or type(profiles[name]) ~= "table" then
        if key then keys[key] = nil end
        name = DEFAULT
    end
    R.activeProfile = name
    Load(profiles[name])
end
function R.UseProfile(name)
    local profiles, keys = Store()
    name = Find(name)
    if not name then return false, "That profile does not exist." end
    R.SaveProfile()
    local key = R.CharacterKey()
    if key then keys[key] = name ~= DEFAULT and name or nil end
    R.activeProfile = name
    Load(profiles[name])
    R.QueueApply()
    return true
end
function R.CleanProfileName(text)
    if R.Secret(text) or type(text) ~= "string" then return nil end
    -- Strip UI escape sequences and trim; keep letters, numbers, spaces and simple punctuation.
    -- 1.4.1: whole escape sequences go (colour, texture, atlas, link), not only their bars:
    -- "Raid |cffff0000" used to become "Raid cffff0000".
    text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", ""):gsub("|A.-|a", "")
        :gsub("|H.-|h(.-)|h", "%1"):gsub("|", ""):gsub("[%c]", ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("%s+", " ")
    if text == "" then return nil end
    if #text > MAX_NAME then
        -- Cut between letters, never inside one: accented letters take two bytes or more.
        local cut = MAX_NAME
        while cut > 0 and (text:byte(cut + 1) or 0) >= 128 and text:byte(cut + 1) < 192 do cut = cut - 1 end
        text = text:sub(1, cut):gsub("%s+$", "")
    end
    return text
end
-- Creates a profile from the current settings (or from defaults) and switches this character to it.
function R.CreateProfile(text, fromDefaults)
    local profiles = Store()
    local name = R.CleanProfileName(text)
    if not name then return false, "Type a name first." end
    if Find(name) then return false, "\"" .. Find(name) .. "\" already exists." end
    local count = 0
    for _ in pairs(profiles) do count = count + 1 end
    if count >= MAX_PROFILES then return false, "You can keep up to " .. MAX_PROFILES .. " profiles." end
    R.SaveProfile()
    profiles[name] = fromDefaults and Defaults() or Snapshot()
    return R.UseProfile(name)
end
function R.DeleteProfile(name)
    local profiles, keys = Store()
    name = Find(name)
    if not name then return false, "That profile does not exist." end
    if name == DEFAULT then return false, "Default cannot be deleted." end
    if name == R.ActiveProfile() then return false, "Switch to another profile before deleting this one." end
    profiles[name] = nil
    for character, assigned in pairs(keys) do
        if assigned == name then keys[character] = nil end -- falls back to Default
    end
    return true
end
-- Copies another profile's settings into the active one.
function R.CopyProfile(name)
    local profiles = Store()
    name = Find(name)
    if not name then return false, "That profile does not exist." end
    if name == R.ActiveProfile() then return false, "That is already the active profile." end
    Load(profiles[name])
    R.SaveProfile()
    R.QueueApply()
    return true
end
function R.ResetProfile()
    Load(Defaults())
    R.SaveProfile()
    R.QueueApply()
    return true
end

local events = CreateFrame("Frame")
events:RegisterEvent("PLAYER_LOGOUT")
events:SetScript("OnEvent", function()
    if R.ready then pcall(R.SaveProfile) end
end)
