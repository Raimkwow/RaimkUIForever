local R = RaimkUIForever
-- PvP / Group, part 1: crowd control (and optionally big defensives) on Blizzard's party
-- and raid frames, drawn by our own aura containers (RaimkAuraKit.lua).
-- Verified against the Forever UI source (Blizzard_UnitFrame, Blizzard_CompactRaidFrames):
--   * raid-style party frames: CompactPartyFrameMember1..5 (CompactPartyFrame.memberUnitFrames);
--   * raid frames: CompactRaidFrame<N> (flat) or CompactRaidGroup<G>Member<M> (by group);
--     all of them get their unit through CompactUnitFrame_SetUnit(frame, unit);
--   * classic party frames: PartyFrame.MemberFrame1..4, unit in .unitToken ("party1".."party4").
-- Blizzard's frames are never changed: no SetParent, SetAttribute, CVars or writes. Our
-- containers live on UIParent, are anchored to the frames, and follow their visibility
-- through HookScript; the unit follows through a post-hook of CompactUnitFrame_SetUnit.
-- Nothing runs per frame: the containers watch auras inside the game engine.
local Kit = R.AuraKit
local module = { records = {}, order = {}, testing = false, stats = { boxes = 0 } }
R.RegisterModule("pvp", module)
local function DB() return R.GetDB().pvp end

local CC_GROUPS = { { key = "raimkcc", filter = "HARMFUL|CROWD_CONTROL", max = 1 } }
-- Forever also lets drinks and class buffs through BIG_DEFENSIVE on group members. The game's own
-- candidate filter "maxDuration" (allowed on group members' buffs) keeps only short effects:
-- real big defensives last 6-15 s; drinking lasts 18 s or more; class, food and permanent buffs
-- last minutes or never expire (maxDuration also drops auras without a duration).
local DEF_MAX_DURATION = 16
local DEF_GROUPS = { { key = "raimkdef", filter = "HELPFUL|BIG_DEFENSIVE", max = 1,
    candidate = { maxDuration = DEF_MAX_DURATION } } }
local CLASSIC_EXTRA = 10 -- classic party portraits are bigger than raid-style cells

local function Plain(value) if R.Secret(value) then return nil end return value end
local function GlowFor(kind)
    local db = DB()
    local color = Kit.PALETTE[kind == "def" and db.defColor or db.ccColor] or Kit.PALETTE.red
    return db.glow, color, db.glowSize, db.glowAlpha
end
local function CCGlow() return GlowFor("cc") end
local function DefGlow() return GlowFor("def") end
local function CCSize(record) return DB().groupSize + (record.classic and CLASSIC_EXTRA or 0) end
local function DefSize(record) return math.max(12, math.floor(CCSize(record) * 0.65 + 0.5)) end

-- Blizzard's own "Center Big Defensives" (Raid Frames options). When it is on, ours stay
-- hidden so the same defensive is not drawn twice. Read only; never changed. The setting is a
-- CVar; the frames read it from their option table, so a plain false there also counts as off.
local DEF_CVAR = "raidFramesCenterBigDefensive"
local function BlizzardDefensives()
    local get = C_CVar and C_CVar.GetCVarBool
    if type(get) ~= "function" then return false end
    local ok, on = pcall(get, DEF_CVAR)
    if not ok or Plain(on) ~= true then return false end
    local options = rawget(_G, "DefaultCompactUnitFrameOptions")
    if type(options) == "table" and Plain(options[DEF_CVAR]) == false then return false end
    return true
end
module.BlizzardDefensives = BlizzardDefensives

local function ValidUnit(unit)
    if R.Secret(unit) or type(unit) ~= "string" then return false end
    return unit == "player" or unit:match("^party%d$") ~= nil or unit:match("^raid%d+$") ~= nil
end
-- Which group frame this is, from its name: "party", "raid" or nil (not a group frame:
-- nameplates, arena, previews and pets are left alone).
local function CompactKind(frame)
    local name = R.Read(frame, "GetName")
    if type(name) ~= "string" then return nil end
    if name:match("^CompactPartyFrameMember%d$") then return "party" end
    if name:match("^CompactRaidFrame%d+$") or name:match("^CompactRaidGroup%dMember%d$") then return "raid" end
end
local function FrameVisible(frame)
    local ok, visible = pcall(frame.IsVisible, frame)
    visible = ok and Plain(visible)
    if visible == nil then return true end
    return visible == true
end

------------------------------------------------------------------------------
-- Records: one per Blizzard frame we follow.
------------------------------------------------------------------------------
local function Wanted(record)
    local db = DB()
    if not db.groupCC or not record.unit then return false end
    if record.kind == "raid" and not db.groupRaid then return false end
    return true
end
local function WantsDef(record)
    return Wanted(record) and DB().groupDefensives and not BlizzardDefensives()
end
local function Anchor(record)
    local owner = record.owner
    if record.classic then
        local portrait = owner.Portrait
        if R.Safe(portrait) then return portrait end
    end
    return owner
end
local function Place(record)
    local anchor = Anchor(record)
    if record.cc then
        local frame, size = record.cc.frame, record.cc.size
        frame:ClearAllPoints()
        frame:SetPoint("TOPLEFT", anchor, "CENTER", -size / 2, size / 2)
        Kit.SetFlow(record.cc, "TOPLEFT", "right", "down")
    end
    if record.def then
        local frame, size = record.def.frame, record.def.size
        frame:ClearAllPoints()
        frame:SetPoint("TOPRIGHT", record.owner, "RIGHT", -3, size / 2)
        Kit.SetFlow(record.def, "TOPRIGHT", "left", "down")
    end
end
-- A box the game refuses is not asked for again on that frame (no retry loop). A refusal in
-- combat only lasts until combat ends: Apply asks once more then.
local function NewBox(record, key, groups, glow, size)
    if record.failed and record.failed[key] then return nil end
    local box, err = Kit.NewBox({ groups = groups, size = size, glow = glow })
    if not box then
        record.failed = record.failed or {}
        record.failed[key] = InCombatLockdown() and "combat" or true
        if record.failed[key] == "combat" then R.Defer("pvp") end
        module.stats.lastError = err
        return nil
    end
    box.frame:SetFrameStrata("MEDIUM")
    box.frame:SetFrameLevel(20)
    module.stats.boxes = module.stats.boxes + 1
    return box
end
-- Shown frame: the box watches the unit and is visible. Hidden frame, test mode or option off:
-- the box is parked (hidden, no unit), so the game spends nothing on it.
-- force: same token, maybe another person behind it.
local function ShowBox(record, key, wanted, force)
    local box = record[key]
    if not box then return end
    if wanted and record.visible and not module.testing then
        Kit.Bind(box, record.unit, force)
        Kit.Show(box)
    else
        Kit.Release(box)
    end
end
local function ShowBoxes(record, force)
    ShowBox(record, "cc", Wanted(record), force)
    ShowBox(record, "def", WantsDef(record), force)
end
-- Bring one record in line with the settings, making its boxes the first time they are needed.
local function Update(record, force)
    if Wanted(record) and not record.cc then
        record.cc = NewBox(record, "cc", CC_GROUPS, CCGlow, CCSize(record))
        if record.cc then Place(record) end
    end
    if WantsDef(record) and not record.def then
        record.def = NewBox(record, "def", DEF_GROUPS, DefGlow, DefSize(record))
        if record.def then Place(record) end
    end
    ShowBoxes(record, force)
end
local function SafeUpdate(record, force)
    local ok, err = pcall(Update, record, force)
    if not ok then R.WarnOnce("pvpGroup", "Group crowd control: " .. (R.Secret(err) and "blocked" or tostring(err):sub(1, 160))) end
end
local function Track(owner, unit, kind, classic)
    local record = module.records[owner]
    if not record then
        record = { owner = owner, kind = kind, classic = classic, visible = FrameVisible(owner) }
        module.records[owner] = record
        module.order[#module.order + 1] = record
        -- Our boxes come and go with Blizzard's frame. HookScript leaves their handlers intact.
        pcall(owner.HookScript, owner, "OnShow", function()
            record.visible = true; pcall(ShowBoxes, record); if module.testing then module:DrawTest() end
        end)
        pcall(owner.HookScript, owner, "OnHide", function()
            record.visible = false; pcall(ShowBoxes, record); if module.testing then module:DrawTest() end
        end)
    end
    unit = ValidUnit(unit) and unit or nil
    local changed = record.unit ~= unit
    record.unit = unit
    if changed or not record.cc then SafeUpdate(record, changed) end
    return record
end

-- 1.4.1: with crowd control on group frames off (and no test running), group changes cost
-- nothing: no scan, no records, no hooks on Blizzard's group frames. Boxes already made are
-- parked by Apply.
local function Working() return DB().groupCC == true or module.testing == true end
-- Blizzard hands a raid-style frame its unit (a new member, a recycled frame, a reshuffle).
local function OnSetUnit(frame, unit)
    if not R.compatible or not R.Safe(frame) or not Working() then return end
    local kind = CompactKind(frame)
    if not kind then return end
    local record = module.records[frame]
    if record then
        unit = ValidUnit(unit) and unit or nil
        if record.unit ~= unit then
            record.unit = unit
            SafeUpdate(record, true)
        end
    elseif ValidUnit(unit) then
        Track(frame, unit, kind, false)
    end
end

-- Every group frame that exists right now.
local function Scan()
    local party = rawget(_G, "CompactPartyFrame")
    if R.Safe(party) and type(party.memberUnitFrames) == "table" then
        for _, frame in ipairs(party.memberUnitFrames) do
            if R.Safe(frame) and CompactKind(frame) then Track(frame, Plain(frame.unit), "party", false) end
        end
    end
    for i = 1, 80 do
        local frame = rawget(_G, "CompactRaidFrame" .. i)
        if not frame then break end
        if R.Safe(frame) then Track(frame, Plain(frame.unit), "raid", false) end
    end
    for g = 1, 8 do
        for m = 1, 5 do
            local frame = rawget(_G, "CompactRaidGroup" .. g .. "Member" .. m)
            if R.Safe(frame) then Track(frame, Plain(frame.unit), "raid", false) end
        end
    end
    local classic = rawget(_G, "PartyFrame")
    if R.Safe(classic) then
        for i = 1, 4 do
            local frame = classic["MemberFrame" .. i]
            if R.Safe(frame) then
                local unit = Plain(frame.unitToken)
                Track(frame, unit, "party", true)
            end
        end
    end
end

local hooked = false
local function Hook()
    if hooked then return end
    if type(CompactUnitFrame_SetUnit) == "function" then
        hooked = pcall(hooksecurefunc, "CompactUnitFrame_SetUnit", function(frame, unit)
            local ok, err = pcall(OnSetUnit, frame, unit)
            if not ok then R.WarnOnce("pvpHook", "Group crowd control: " .. (R.Secret(err) and "blocked" or tostring(err):sub(1, 160))) end
        end)
    end
end

-- Group changes: the same token can now be someone else, so every box is bounced once.
local rosterQueued = false
local function Roster()
    rosterQueued = false
    if not R.compatible or not Working() then return end
    pcall(Scan)
    for _, record in ipairs(module.order) do SafeUpdate(record, true) end
    if module.testing then module:DrawTest() end
end
local function QueueRoster()
    if rosterQueued or not Working() then return end
    rosterQueued = true
    C_Timer.After(0.1, Roster) -- a burst of roster events (a battleground filling up) is one pass
end

------------------------------------------------------------------------------
-- Module entry points (Apply runs out of combat, after settings changes).
------------------------------------------------------------------------------
function module:Apply()
    if not R.compatible then return end
    if not InCombatLockdown() then
        for _, record in ipairs(self.order) do
            for key, why in pairs(record.failed or {}) do if why == "combat" then record.failed[key] = nil end end
        end
    end
    if Working() then
        Hook()
        pcall(Scan)
    end
    local deferred = false
    for _, record in ipairs(self.order) do
        SafeUpdate(record, false)
        if record.cc then
            if Kit.Resize(record.cc, CCSize(record)) == "locked" then deferred = true end
            Kit.Restyle(record.cc)
        end
        if record.def then
            if Kit.Resize(record.def, DefSize(record)) == "locked" then deferred = true end
            Kit.Restyle(record.def)
        end
        pcall(Place, record)
    end
    if deferred then R.Defer("pvp") end
    if self.testing then self:DrawTest() end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "GROUP_ROSTER_UPDATE", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_DISABLED" }) do
    events:RegisterEvent(event)
end
pcall(events.RegisterEvent, events, "CVAR_UPDATE")
events:SetScript("OnEvent", function(_, event, name)
    if not R.ready then return end
    if event == "PLAYER_REGEN_DISABLED" then
        if module.testing then module:SetTest(false) end
    elseif event == "CVAR_UPDATE" then
        if type(name) == "string" and not R.Secret(name) and name:lower() == DEF_CVAR:lower() then QueueRoster() end
    elseif Working() then
        Hook()
        QueueRoster()
    end
end)

------------------------------------------------------------------------------
-- Test mode: sample icons on every shown group frame, labelled on the first one.
------------------------------------------------------------------------------
local TEST_CC, TEST_DEF = "Ability_Rogue_KidneyShot", "Spell_Holy_DivineShield"
local function TestWidgets(record)
    if record.test then return record.test end
    record.test = { cc = Kit.TestIcon(UIParent, TEST_CC), def = Kit.TestIcon(UIParent, TEST_DEF) }
    return record.test
end
local function LabelTest(test, on)
    for _, key in ipairs({ "cc", "def" }) do
        local icon = test[key]
        if on and not icon.label then
            local text = icon:CreateFontString(nil, "OVERLAY")
            text:SetFont(STANDARD_TEXT_FONT, 10, "OUTLINE"); text:SetTextColor(1, 0.82, 0.4)
            if key == "cc" then text:SetPoint("BOTTOM", icon, "TOP", 0, 6) else text:SetPoint("TOP", icon, "BOTTOM", 0, -6) end
            text:SetText(key == "cc" and "Crowd control" or "Big defensive")
            icon.label = text
        end
        if icon.label then icon.label:SetShown(on) end
    end
end
function module:DrawTest()
    local labelled, shown = false, 0
    for _, record in ipairs(self.order) do
        local on = self.testing and record.visible and Wanted(record)
        if on or record.test then
            local test = TestWidgets(record)
            local anchor = Anchor(record)
            local size, dsize = CCSize(record), DefSize(record)
            test.cc:ClearAllPoints(); test.cc:SetSize(size, size); test.cc:SetPoint("CENTER", anchor, "CENTER")
            test.def:ClearAllPoints(); test.def:SetSize(dsize, dsize)
            test.def:SetPoint("RIGHT", record.owner, "RIGHT", -3, 0)
            Kit.PaintGlow(test.cc, CCGlow())
            Kit.PaintGlow(test.def, DefGlow())
            test.cc:SetShown(on)
            test.def:SetShown(on and WantsDef(record))
            LabelTest(test, on and not labelled)
            if on then labelled, shown = true, shown + 1 end
        end
        pcall(ShowBoxes, record)
    end
    return shown
end
function module:SetTest(on, quiet)
    if on and InCombatLockdown() then R.Print("Test mode is only available out of combat."); return end
    self.testing = on and true or false
    if Working() then pcall(Scan) end
    local shown = self:DrawTest()
    if self.testing and shown == 0 and not quiet then
        if not DB().groupCC then
            R.Print("Crowd control on group frames is off.")
        else
            R.Print("No party or raid frames are shown. Join a group, or open Edit Mode to show them.")
        end
    end
    if R.RefreshOptions then R.RefreshOptions() end
end
function R.ToggleGroupTest() module:SetTest(not module.testing) end
function R.GroupTesting() return module.testing end
