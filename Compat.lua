local R = RaimkUIForever

function R.Secret(value)
    if issecretvalue and issecretvalue(value) then return true end
    return canaccessvalue and not canaccessvalue(value) or false
end

-- Also defer during the transition into/out of combat restrictions. Every
-- native mutation path uses this guard, including queued texture refreshes.
function R.MutationsLocked()
    if InCombatLockdown() then return true end
    local kind = Enum and Enum.AddOnRestrictionType and Enum.AddOnRestrictionType.Combat
    local inactive = Enum and Enum.AddOnRestrictionState and Enum.AddOnRestrictionState.Inactive
    local getter = C_RestrictedActions and C_RestrictedActions.GetAddOnRestrictionState
    if kind ~= nil and inactive ~= nil and type(getter) == "function" then
        local ok, state = pcall(getter, kind)
        if not ok or R.Secret(state) or state ~= inactive then return true end
    end
    return false
end

function R.Safe(object)
    if R.Secret(object) then return false end
    if type(object) ~= "table" and type(object) ~= "userdata" then return false end
    if object.IsForbidden then
        local ok, forbidden = pcall(object.IsForbidden, object)
        if not ok or R.Secret(forbidden) or forbidden then return false end
    end
    return true
end

function R.Read(object, method)
    if not R.Safe(object) or type(object[method]) ~= "function" then return end
    local ok, a, b, c, d = pcall(object[method], object)
    if not ok or R.Secret(a) or R.Secret(b) or R.Secret(c) or R.Secret(d) then return end
    return a, b, c, d
end

function R.Write(object, method, ...)
    if not R.Safe(object) or type(object[method]) ~= "function" then return false end
    local ok = pcall(object[method], object, ...)
    if not ok then R.WarnOnce(method, "A visual change was blocked; it will be retried outside combat.") end
    return ok
end

local function Collect(ok, ...) if ok then return { ... } end return {} end
function R.List(object, method)
    if not R.Safe(object) or type(object[method]) ~= "function" then return {} end
    return Collect(pcall(object[method], object))
end

function R.Walk(root, visit)
    local seen, count = {}, 0
    local function Walk(frame, depth)
        if not R.Safe(frame) or seen[frame] or depth > 14 or count >= 4000 then return end
        seen[frame] = true
        count = count + 1
        visit(frame)
        for _, region in ipairs(R.List(frame, "GetRegions")) do
            if R.Safe(region) then visit(region) end
        end
        for _, child in ipairs(R.List(frame, "GetChildren")) do Walk(child, depth + 1) end
    end
    Walk(root, 0)
    return count
end

function R.Atlas(texture)
    if R.Read(texture, "GetObjectType") ~= "Texture" then return end
    local atlas = R.Read(texture, "GetAtlas")
    if type(atlas) == "string" then return string.lower(atlas) end
end

local properties = {
    alpha = { "GetAlpha", "SetAlpha", "number" },
    scale = { "GetScale", "SetScale", "number" },
    mouse = { "IsMouseEnabled", "EnableMouse", "boolean" },
}
local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) == "number" then return math.abs(a - b) < 0.0001 end
    return a == b
end

-- A property is restored only while its last observed value is still ours.
-- Failed writes retain the record so a subsequent apply can retry restoration.
-- 1.2.0: a hidden (secret) read no longer stops a change. Alpha/scale are secret "aspects"
-- (SecretReturnsForAspect) whenever Blizzard last wrote them with a secret value, which happens
-- to threat and unit pieces in dungeons. The native value then comes from an earlier public read
-- (R.KnownNative) or, for alpha only, Blizzard's default 1 (the pieces this addon hides are
-- shown at full alpha by Blizzard; it fades them only with Show/Hide). Not in combat.
local defaults = { alpha = 1 }
function R.NewState()
    local store = { records = {}, touched = {} }
    function store:Begin() self.touched = {} end
    function store:Set(object, property, desired, native)
        local spec = properties[property]
        -- 1.2.1: a piece that does not exist (small frames have no level text, no name...) is
        -- not a hidden value. 1.2.0 took it for one and saved it under a nil key (error on
        -- pet, target of target and focus target: "Compat.lua:113: table index is nil").
        if not R.Safe(object) or type(object[spec[1]]) ~= "function" then return false end
        local current = R.Read(object, spec[1])
        local hidden = type(current) ~= spec[3]
        local record = self.records[object]
        local state = record and record[property]
        if hidden then
            if R.MutationsLocked() then return false end
            local known = state and state.original
            if known == nil then known = R.KnownNative and R.KnownNative(object, property, native) end
            if known == nil then known = defaults[property] end
            if type(known) ~= spec[3] then return false end
            current = known
        elseif R.RememberNative and not (state and state.last ~= nil and Equal(current, state.last)) then
            R.RememberNative(object, property, current)
        end
        if not record then record = {}; self.records[object] = record end
        if not state then state = { original = current }; record[property] = state
        elseif not hidden and state.last ~= nil and not Equal(current, state.last) then state.original = current end
        self.touched[object] = self.touched[object] or {}
        self.touched[object][property] = true
        if (hidden or not Equal(current, desired)) and not R.Write(object, spec[2], desired) then return false end
        local readback = R.Read(object, spec[1])
        state.last = type(readback) == spec[3] and readback or desired
        return true
    end
    function store:Finish()
        for object, record in pairs(self.records) do
            for property, state in pairs(record) do
                if not (self.touched[object] and self.touched[object][property]) then
                    local spec = properties[property]
                    local current = R.Read(object, spec[1])
                    if type(current) == spec[3] then
                        if state.last == nil or not Equal(current, state.last)
                            or R.Write(object, spec[2], state.original) then record[property] = nil end
                    elseif not R.MutationsLocked() and R.Write(object, spec[2], state.original) then
                        -- Hidden now: we wrote it last, so it is ours to give back.
                        record[property] = nil
                    end
                end
            end
            if next(record) == nil then self.records[object] = nil end
        end
    end
    return store
end

R.WatchedRoots = {}
-- section: the settings section to re-apply when the root shows again (nil = everything).
function R.WatchRoot(root, section)
    if not R.Safe(root) or R.WatchedRoots[root] or not root.HookScript then return end
    local ok = pcall(root.HookScript, root, "OnShow", function()
        if section then R.ApplySection(section) else R.QueueApply() end
    end)
    if ok then R.WatchedRoots[root] = true end
end
