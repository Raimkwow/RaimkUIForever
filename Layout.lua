local R = RaimkUIForever

local function Failure(index, key, stage, detail)
    local message = stage .. " " .. key .. " (step " .. index .. ")"
    if not R.Secret(detail) and type(detail) == "string" then
        message = message .. ": " .. detail:sub(1, 180):gsub("[\r\n]", " ")
    end
    return false, message
end
-- Why a value cannot be used; nil when it can.
local function Refused(value, method)
    if R.Secret(value) then return method .. " restricted" end
    if type(value) == "number" and (value ~= value or value == math.huge or value == -math.huge) then return method .. " invalid number" end
end
local function Checked(method, ok, ...)
    if not ok then return nil, method .. " failed" end
    local n = select("#", ...)
    for i = 1, n do
        local refused = Refused((select(i, ...)), method)
        if refused then return nil, refused end
    end
    return { n = n, ... }
end
local function Read(object, method, ...)
    if not R.Safe(object) or type(object[method]) ~= "function" then return nil, method .. " unavailable" end
    return Checked(method, pcall(object[method], object, ...))
end
-- 1.6.0: sizes, point counts and atlas names are one value each. These reads run for every piece
-- on every target change, so they return the value itself: true, value; or false, reason.
local function ReadOne(object, method)
    if not R.Safe(object) or type(object[method]) ~= "function" then return false, method .. " unavailable" end
    local ok, value = pcall(object[method], object)
    if not ok then return false, method .. " failed" end
    local refused = Refused(value, method)
    if refused then return false, refused end
    return true, value
end
local function Equal(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) == "number" then return math.abs(a - b) < 0.001 end
    if type(a) ~= "table" then return a == b end
    if a.GetObjectType or b.GetObjectType then return a == b end
    -- 1.6.0: `n` only counts the values. A read carries it and our own plan values do not; when
    -- it counted, a value we wrote while its read was hidden looked like Blizzard's own once the
    -- read was public again, and turning the option off then put our value back.
    for k, v in pairs(a) do if k ~= "n" and not Equal(v, b[k]) then return false end end
    for k in pairs(b) do if k ~= "n" and a[k] == nil then return false end end
    return true
end
-- What a read gives back for a value we wrote: a mask's load mode is how the file is loaded,
-- never part of what GetTexture returns. Kept for a value whose readback was hidden, so the next
-- public read is recognised as ours and not taken for a new Blizzard value.
local function AsRead(key, value)
    if (key == "texture" or key == "textureSource") and type(value) == "table" and value.mask ~= nil then
        local copy = {}
        for k, v in pairs(value) do if k ~= "mask" then copy[k] = v end end
        return copy
    end
    return value
end
local getters = { color = "GetVertexColor", desaturation = "GetDesaturation", blendMode = "GetBlendMode",
    font = "GetFontObject", justify = "GetJustifyH", fillStyle = "GetFillStyle", reverseFill = "GetReverseFill" }
local function Capture(object, key)
    if getters[key] then
        return Read(object, getters[key])
    elseif key == "width" or key == "height" then
        local ok, value = ReadOne(object, key == "width" and "GetWidth" or "GetHeight")
        if ok and type(value) == "number" then return value end
    elseif key == "points" then
        local ok, count = ReadOne(object, "GetNumPoints")
        if not ok then return nil, count end
        if type(count) ~= "number" or count < 0 or count > 16 then return nil, "Invalid point count" end
        local points = {}
        for i = 1, count do
            local point, detail = Read(object, "GetPoint", i)
            if not point then return nil, detail end
            points[i] = point
        end
        return points
    elseif key == "texture" or key == "textureSource" then
        local ok, atlas = ReadOne(object, "GetAtlas")
        if not ok then return nil, atlas end
        local snapshot
        if type(atlas) == "string" and atlas ~= "" then
            snapshot = { atlas = atlas }
        else
            local file
            ok, file = ReadOne(object, "GetTexture")
            if not ok then return nil, file end
            snapshot = { file = file }
        end
        -- StatusBar owns its fill's UVs (which may be secret). The Retail style changes only
        -- the source for fills/masks; never read, save or replay their UVs.
        if key == "textureSource" then return snapshot end
        local uv, reason = Read(object, "GetTexCoord")
        if uv and uv.n == 8 then snapshot.uv = uv
        elseif not snapshot.atlas then return nil, reason or "GetTexCoord invalid count" end
        -- A public atlas is independently restorable via SetAtlas even when its
        -- current UVs cannot be inspected. No restricted value is retained.
        return snapshot
    end
end
local function Write(object, key, value)
    if key == "blendMode" then object:SetBlendMode(value[1])
    elseif key == "fillStyle" then object:SetFillStyle(value[1])
    elseif key == "reverseFill" then object:SetReverseFill(value[1])
    elseif key == "color" then object:SetVertexColor(unpack(value, 1, value.n or #value))
    elseif key == "desaturation" then object:SetDesaturation(value[1])
    elseif key == "font" then object:SetFontObject(value[1])
    elseif key == "justify" then object:SetJustifyH(value[1])
    elseif key == "width" then object:SetWidth(value)
    elseif key == "height" then object:SetHeight(value)
    elseif key == "points" then
        object:ClearAllPoints()
        for _, point in ipairs(value) do object:SetPoint(unpack(point, 1, point.n or 5)) end
    elseif key == "texture" or key == "textureSource" then
        if value.atlas then object:SetAtlas(value.atlas)
        else
            local ok
            if value.mask then ok = object:SetTexture(value.file, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
            else ok = object:SetTexture(value.file) end
            -- nil is an intentional clear, not a failed asset load.
            if ok == false and value.file ~= nil then error("texture unavailable") end
        end
        if key == "texture" and value.uv then object:SetTexCoord(unpack(value.uv, 1, value.uv.n or #value.uv)) end
    end
end

-- 1.2.0: the last public native value seen for each object/property, for the whole session.
-- Forever hides values by "aspect" (Blizzard_APIDocumentationGenerated: GetPoint/GetWidth are
-- SecretWhenAnchoringSecret; GetAlpha, GetVertexColor, GetTexCoord, GetDesaturation...
-- SecretReturnsForAspect), and which aspect is hidden depends on the moment (dungeon, death,
-- loading screen, combat). A value read once in public is still Blizzard's later, so it can
-- stand in when the same read turns secret. Weak keys: frames are never kept alive by it.
local nativeSeen = setmetatable({}, { __mode = "k" })
local function Remember(object, key, value)
    if value == nil then return end
    nativeSeen[object] = nativeSeen[object] or {}
    nativeSeen[object][key] = value
end
local function Known(object, key, baseline)
    if baseline ~= nil then return baseline end
    return nativeSeen[object] and nativeSeen[object][key]
end
R.RememberNative, R.KnownNative = Remember, Known
-- Each property has its own baseline. A native position reset must not replace
-- the saved native width with our custom width. All reads reject secret values.
-- True when writing to the object could be blocked (protected frame) or we cannot tell.
function R.IsProtectedObject(object)
    if type(object) ~= "table" then return true end
    local method = object.IsProtected
    if type(method) ~= "function" then return false end -- textures/font strings: never protected
    local ok, protected = pcall(method, object)
    return not ok or R.Secret(protected) or protected and true or false
end
function R.NewLayoutState()
    local state = { records = {}, order = {} }
    function state:Set(plan)
        local snapshots, unreadable = {}, {}
        self.unverified = 0
        for i, item in ipairs(plan) do
            local reason
            snapshots[i], reason = Capture(item[1], item[2])
            if snapshots[i] == nil then
                -- 1.2.0: a value the client hides is not a reason to give up. Its native value is
                -- known from Blizzard's source (item[4]) or from an earlier public read; with
                -- either, our public value is written without reading. Never in combat.
                -- Only a piece whose native value is wholly unknown still defers.
                local known = Known(item[1], item[2], item[4])
                if known == nil or R.MutationsLocked() then return Failure(i, item[2], "Cannot snapshot", reason) end
                snapshots[i], unreadable[i] = known, true
            end
        end
        for i, item in ipairs(plan) do
            local object, key, desired = unpack(item)
            self.records[object] = self.records[object] or {}
            local record = self.records[object][key]
            if not record then
                record = { original = snapshots[i], object = object, key = key }
                if not unreadable[i] then Remember(object, key, snapshots[i]) end
                self.records[object][key] = record
                self.order[#self.order + 1] = record
            elseif not unreadable[i] and record.last ~= nil and not Equal(snapshots[i], record.last) then
                record.original = snapshots[i]
                Remember(object, key, snapshots[i])
            end
            -- Every record has a known original now, so a hidden readback is never a failure.
            record.allowUnreadable = true
            local unchanged = record.last ~= nil and Equal(snapshots[i], record.last) and Equal(record.desired, desired)
            if unreadable[i] or (not unchanged and not Equal(snapshots[i], desired)) then
                local ok, err = pcall(Write, object, key, desired)
                local reason
                record.last, reason = Capture(object, key)
                if not ok then
                    record.desired = nil
                    -- Best effort: a failed SetPoint after ClearAllPoints must not leave the frame unanchored.
                    if not unreadable[i] then pcall(Write, object, key, snapshots[i]) end
                    return Failure(i, key, "Write failed", err)
                end
                if record.last == nil then
                    if not record.allowUnreadable then record.desired = nil; return Failure(i, key, "Readback blocked", reason) end
                    record.last = AsRead(key, desired) -- public command, never a secret readback
                end
            end
            record.desired = desired
        end
        -- Size can change as a consequence of anchors. Record only the final geometry.
        for _, item in ipairs(plan) do
            local record = self.records[item[1]][item[2]]
            local current = Capture(item[1], item[2])
            if current == nil and record.allowUnreadable then
                record.last = AsRead(item[2], record.desired)
                self.unverified = self.unverified + 1
            else record.last = current end
        end
        self.applied = true
        return true
    end
    -- Combat: Blizzard resets these objects to native (CheckClassification when the target
    -- changes or aggro moves), and geometry reads are secret then. Write back exactly what
    -- we last applied, with no snapshot, and only on objects that are not protected.
    -- Bookkeeping is untouched: after combat the normal Set reads our own values back
    -- (== record.last) and keeps the native originals for a later restore.
    -- How many of our objects could be blocked right now (0 = Reassert can write them all).
    function state:ProtectedCount()
        local count = 0
        for _, record in ipairs(self.order) do
            if R.IsProtectedObject(record.object) then count = count + 1 end
        end
        return count
    end
    function state:Reassert()
        if not self.applied then return 0 end
        local done = 0
        for _, record in ipairs(self.order) do
            local object = record.object
            if record.desired ~= nil and not R.IsProtectedObject(object)
                and pcall(Write, object, record.key, record.desired) then
                done = done + 1
            end
        end
        return done
    end
    function state:Restore()
        self.applied = false
        self.unverified = 0
        local remaining = {}
        -- Snapshot ownership before restoring any dependent property.
        local owned = {}
        for _, record in ipairs(self.order) do
            local current = Capture(record.object, record.key)
            local direct = current == nil and record.allowUnreadable and not R.MutationsLocked()
            owned[record] = direct or (current ~= nil and (record.last == nil or Equal(current, record.last)))
            if current == nil and not direct then remaining[record] = true end
        end
        for _, record in ipairs(self.order) do
            if owned[record] then
                if not pcall(Write, record.object, record.key, record.original) then remaining[record] = true end
            end
        end
        local order = self.order
        self.records, self.order = {}, {}
        for _, record in ipairs(order) do
            if remaining[record] then
                self.records[record.object] = self.records[record.object] or {}
                self.records[record.object][record.key] = record
                self.order[#self.order + 1] = record
            end
        end
        return next(remaining) == nil
    end
    return state
end
