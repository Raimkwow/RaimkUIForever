local R = RaimkUIForever
-- Class colour for players, reaction colour for NPCs, on the health bar (and the name strip).
--
-- 1.3.0 rewrite, for battlegrounds. Blizzard paints its health green on every health update
-- (UnitFrameHealthBar_Update: SetStatusBarColor(0, 1, 0)), which in a battleground is all the
-- time. The old code repainted one frame later and only after *reading* the bar's colour and
-- desaturation, and in battlegrounds those reads are often hidden, so it kept waiting and
-- Blizzard's green won. Now:
--   * our colour is painted in the same moment as Blizzard's green (post-hook, no delay);
--   * no read gates a write: we know what is ours, and Blizzard's native health colour comes
--     from its own source (green), or from a public read when one was seen;
--   * a hidden class (battlegrounds: UnitClass returns a secret token) goes straight to
--     C_ClassColor.GetClassColor and the result straight to SetStatusBarColor/SetVertexColor.
--     All three accept secret values from addon code (Forever API docs: "AllowedWhenTainted").
--     Those values are never read, compared or used as keys.
local function Number(value)
    return not R.Secret(value) and type(value) == "number" and value == value and value >= 0 and value <= 1
end
local function Read(bar, texture)
    local r, g, b, a = R.Read(bar, texture and "GetVertexColor" or "GetStatusBarColor")
    if Number(r) and Number(g) and Number(b) and Number(a) then return { r, g, b, a } end
end
local function IsPlayer(unit)
    if type(UnitIsPlayer) ~= "function" then return end
    local ok, player = pcall(UnitIsPlayer, unit)
    if ok and not R.Secret(player) and type(player) == "boolean" then return player end
end
-- A public class colour from the client palette (Classic class colours included).
local function Class(unit)
    if type(UnitClass) ~= "function" then return end
    local classOK, _, token = pcall(UnitClass, unit)
    if not classOK or R.Secret(token) or type(token) ~= "string" then return end
    local color = type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[token] or nil
    if color == nil and C_ClassColor and type(C_ClassColor.GetClassColor) == "function" then
        local ok, result = pcall(C_ClassColor.GetClassColor, token)
        if ok and not R.Secret(result) then color = result end
    end
    if R.Secret(color) or type(color) ~= "table" then return end
    if Number(color.r) and Number(color.g) and Number(color.b) then return color.r, color.g, color.b end
end
-- The class is hidden: the game turns the secret token into the colour; we only hand it over.
local function HiddenClass(unit)
    if type(UnitClass) ~= "function" or not C_ClassColor or type(C_ClassColor.GetClassColor) ~= "function" then return end
    local ok, _, token = pcall(UnitClass, unit)
    if not ok or not R.Secret(token) then return end
    local okColor, color = pcall(C_ClassColor.GetClassColor, token)
    if not okColor or R.Secret(color) or type(color) ~= "table" or type(color.GetRGB) ~= "function" then return end
    local okRGB, r, g, b = pcall(color.GetRGB, color)
    if okRGB and (R.Secret(r) or r ~= nil) then return r, g, b end
end
local function Reaction(unit)
    if type(UnitReaction) ~= "function" then return end
    local ok, reaction = pcall(UnitReaction, unit, "player")
    if not ok or R.Secret(reaction) or type(reaction) ~= "number" or reaction ~= reaction
        or reaction < 1 or reaction > 8 or reaction % 1 ~= 0 then return end
    -- Three relationship colours for NPCs, independent of threat:
    -- unfriendly/hostile Blizzard's red, neutral yellow, friendly green.
    local index = reaction <= 3 and 2 or reaction == 4 and 4 or 5
    local color = type(FACTION_BAR_COLORS) == "table" and FACTION_BAR_COLORS[index]
    if R.Secret(color) or type(color) ~= "table" then return end
    if Number(color.r) and Number(color.g) and Number(color.b) then
        return color.r, color.g, color.b, index == 2 and "Hostile NPC" or index == 4 and "Neutral NPC" or "Friendly NPC"
    end
end

local HEALTH_GREEN = { 0, 1, 0, 1 } -- UnitFrameHealthBar_Update's colour for a connected unit
-- bar: the status bar (or the strip texture when texture is true); unit: its unit token.
-- The third argument is kept for compatibility with existing callers.
function R.NewClassColorState(bar, unit, _, texture)
    local setter = texture and "SetVertexColor" or "SetStatusBarColor"
    local state = { enabled = false, reaction = false, status = "Disabled", tinted = false }
    local owned = false        -- our colour is on the bar
    local native               -- Blizzard's own colour, last seen in a public read
    local desaturation         -- the bar's own desaturation, while ours is on
    local function Paint(r, g, b, a)
        state.writing = true
        local ok = R.Write(bar, setter, r, g, b, a)
        state.writing = false
        return ok
    end
    -- What the bar should show: r, g, b (public or hidden) and a status line, or nil.
    local function Desired()
        if not state.enabled and not state.reaction then return nil, nil, nil, "Disabled" end
        local player = IsPlayer(unit)
        if state.enabled and player == true then
            local r, g, b = Class(unit)
            if r then return r, g, b, "Applied" end
            r, g, b = HiddenClass(unit)
            if R.Secret(r) or r ~= nil then return r, g, b, "Applied (class hidden by the game; coloured by the game itself)" end
            return nil, nil, nil, "No player class color available"
        end
        if state.reaction and player == false then
            local r, g, b, label = Reaction(unit)
            if r then return r, g, b, label end
            return nil, nil, nil, "Native color; no public NPC reaction"
        end
        if player == nil then return nil, nil, nil, "Native color; unit type hidden by the game" end
        return nil, nil, nil, player and "Native color (player; class colour off)" or "Native color (NPC; reaction colour off)"
    end
    local function Neutralize()
        if texture or desaturation ~= nil then return end
        -- Plain grey under the colour, in case the neutral fill is not in place. The bar's own
        -- value is kept when it can be read; Blizzard's health bars use none (0).
        local current = R.Read(bar, "GetStatusBarDesaturation")
        desaturation = Number(current) and current or 0
        R.Write(bar, "SetStatusBarDesaturation", 1)
    end
    local function RestoreNative()
        if desaturation ~= nil then
            R.Write(bar, "SetStatusBarDesaturation", desaturation)
            desaturation = nil
        end
        if owned then
            local colour = native or (not texture and HEALTH_GREEN) or nil
            if colour then Paint(unpack(colour)) end
            owned = false
        end
    end
    local function Refresh()
        if not R.compatible then return end
        local wasTinted = state.tinted
        local r, g, b, status = Desired()
        if not R.Secret(r) and r == nil then
            RestoreNative()
            state.status, state.tinted = status, false
        else
            -- 1.6.0: Blizzard's colour is read once before ours first goes on, so turning the
            -- option off gives it back even when Blizzard has not painted the bar since.
            if not owned and native == nil then native = Read(bar, texture) end
            if texture and native == nil then
                -- A strip whose own colour is still unknown keeps it: ours could not be taken off
                -- again. Blizzard's next paint (a new target) tells it, and ours goes on then.
                state.status, state.tinted = "Waiting for the game to show the strip's own colour", false
            else
                Neutralize()
                if Paint(r, g, b) then
                    owned, state.tinted, state.status = true, true, status
                else
                    R.Defer("frames")
                    RestoreNative()
                    state.status, state.tinted = "Color write blocked", false
                end
            end
        end
        if wasTinted ~= state.tinted and state.onChange then pcall(state.onChange) end
    end
    function state:Refresh() Refresh() end
    function state:Apply(enabled, reaction)
        self.enabled, self.reaction = enabled and true or false, reaction and true or false
        Refresh()
    end
    function state:Restore() self.enabled, self.reaction = false, false; Refresh() end
    -- Blizzard painted the bar: learn its colour when public, then put ours back right away
    -- (same moment, so its green never shows). Nothing here waits for a read.
    if R.Safe(bar) and type(bar[setter]) == "function" then
        pcall(hooksecurefunc, bar, setter, function(_, r, g, b, a)
            if state.writing then return end
            -- 1.6.0: the colour Blizzard passed, kept as given. A read of it can be hidden for a
            -- while (dungeons), and an older colour then came back when the option was turned off.
            -- A hidden colour is only ever handed back to this same setter, never compared.
            if type(r) == "number" and type(g) == "number" and type(b) == "number" then
                local alpha = 1
                if type(a) == "number" then alpha = a end
                native = { r, g, b, alpha }
            else
                local current = Read(bar, texture)
                if current then native = current end
            end
            owned = false
            if state.enabled or state.reaction then Refresh() end
        end)
    end
    return state
end
