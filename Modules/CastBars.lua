local R = RaimkUIForever
-- Cast bars: player, pet, target and focus. Structure read from the live client with
-- /ruif castbar (1.60.1.70862): a StatusBar whose fill Blizzard sets by atlas
-- (ui-castingbar-filling-standard, -full-channel, -uninterruptable, -interrupted ...), with
-- the regions Background, Border (ui-castingbar-frame), BorderShield, TextBorder, Text, Icon,
-- Spark and Flash. Only textures are touched: the fill is re-textured with our shaded fills
-- (same finish as the health bars), Blizzard's Border is hidden and the action buttons' metal
-- frame is drawn around the bar and around a centred copy of its icon; the spell name is shown
-- inside the bar. The player's own bar can also be scaled up.
-- Spark, flashes, timing, position and size stay Blizzard's. Atlases we do not know (crafting, empowered) keep their native fill.
local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\unitframes\\"
local FILLS = { cast = MEDIA .. "castbar-cast.tga", channel = MEDIA .. "castbar-channel.tga",
    shield = MEDIA .. "castbar-shield.tga", failed = MEDIA .. "castbar-failed.tga" }
-- The edge is the action buttons' own metal frame (media/button-*.tga), drawn as nine pieces so its rounded corners keep
-- their shape on a long, low bar. slim = the fine frame, bevel = the full one.
local BUTTON = "Interface\\AddOns\\RaimkUIForever\\media\\"
local FRAMES = {
    slim = { silver = BUTTON .. "button-fine.tga", bronze = BUTTON .. "button-bronzefine.tga", band = 7 },
    bevel = { silver = BUTTON .. "button-silver.tga", bronze = BUTTON .. "button-bronze.tga", band = 12 },
}
-- The files are 128 px squares: 24 px hold a corner (radius 16) and its band. A corner is
-- drawn 4 units wide, so the band is 2 units (full) or about 1.2 (fine) on the bar.
local CORNER, SLICE = 4, 24 / 128
local METALS = { silver = true, bronze = true }
local BARS = { "PlayerCastingBarFrame", "PetCastingBarFrame", "TargetFrameSpellBar", "FocusFrameSpellBar" }
local module = { records = {}, styled = 0 }

local function Settings()
    local db = R.GetDB().castBars
    if not FRAMES[db.style] then db.style = "native" end
    if not METALS[db.metal] then db.metal = "silver" end
    if type(db.playerScale) ~= "number" or not (db.playerScale >= 1 and db.playerScale <= 2) then db.playerScale = 1 end
    return db
end
function R.CastBarStyle() return Settings().style, Settings().metal end
function R.SetCastBarStyle(style, metal)
    local db = Settings()
    if style == "native" or FRAMES[style] then db.style = style end
    if METALS[metal] then db.metal = metal end
end

-- Which of our fills replaces a Blizzard fill atlas; nil keeps the native one.
local function FillFor(atlas)
    if R.Secret(atlas) or type(atlas) ~= "string" then return end
    atlas = atlas:lower()
    if not atlas:find("ui-castingbar-", 1, true) then return end
    if atlas:find("uninterruptable", 1, true) then return FILLS.shield end
    if atlas:find("interrupted", 1, true) then return FILLS.failed end
    if atlas:find("channel", 1, true) then return FILLS.channel end
    if atlas:find("standard", 1, true) then return FILLS.cast end
end
local function Piece(bar)
    local ok, texture = pcall(bar.CreateTexture, bar, nil, "OVERLAY", nil, 6)
    if ok and R.Safe(texture) then return texture end
end
-- Draws the metal frame round a box whose top corners are `anchor`'s and whose bottom corners
-- are `foot`'s (today always the same region). The band lies outside the box; pool (8 pieces) is reused between styles.
local function Edge(record, pool, anchor, foot, file, band)
    local o, c, s = band / 128 * CORNER / SLICE, CORNER, SLICE
    local r, g, b = 1, 1, 1
    if R.CustomFrameTint then r, g, b = R.CustomFrameTint() end
    -- 1.3.0: the icon's frame was rebuilt (8 pieces re-textured and re-anchored) on every cast,
    -- when the icon shows. Same file, band, box and shade as last time: just show the pieces.
    local key = table.concat({ tostring(file), band, tostring(anchor), tostring(foot), r, g, b }, ":")
    if pool.key == key and #pool == 8 then
        for _, piece in ipairs(pool) do pcall(piece.Show, piece) end
        return true
    end
    pool.key = nil
    -- { point, region, relative point, x, y } twice (or a size for corners), then texcoords
    local pieces = {
        { { "TOPLEFT", anchor, "TOPLEFT", -o, o }, nil, 0, s, 0, s },
        { { "TOPRIGHT", anchor, "TOPRIGHT", o, o }, nil, 1 - s, 1, 0, s },
        { { "BOTTOMLEFT", foot, "BOTTOMLEFT", -o, -o }, nil, 0, s, 1 - s, 1 },
        { { "BOTTOMRIGHT", foot, "BOTTOMRIGHT", o, -o }, nil, 1 - s, 1, 1 - s, 1 },
        { { "TOPLEFT", anchor, "TOPLEFT", c - o, o }, { "BOTTOMRIGHT", anchor, "TOPRIGHT", o - c, o - c }, s, 1 - s, 0, s },
        { { "TOPLEFT", foot, "BOTTOMLEFT", c - o, c - o }, { "BOTTOMRIGHT", foot, "BOTTOMRIGHT", o - c, -o }, s, 1 - s, 1 - s, 1 },
        { { "TOPLEFT", anchor, "TOPLEFT", -o, o - c }, { "BOTTOMRIGHT", foot, "BOTTOMLEFT", c - o, c - o }, 0, s, s, 1 - s },
        { { "TOPLEFT", anchor, "TOPRIGHT", o - c, o - c }, { "BOTTOMRIGHT", foot, "BOTTOMRIGHT", o, c - o }, 1 - s, 1, s, 1 - s },
    }
    for index, spec in ipairs(pieces) do
        local piece = pool[index] or Piece(record.bar)
        if not piece then return false end
        pool[index] = piece
        pcall(function()
            piece:SetTexture(file)
            piece:SetTexCoord(spec[3], spec[4], spec[5], spec[6])
            piece:SetVertexColor(r, g, b)
            piece:ClearAllPoints()
            piece:SetPoint(spec[1][1], spec[1][2], spec[1][3], spec[1][4], spec[1][5])
            if spec[2] then piece:SetPoint(spec[2][1], spec[2][2], spec[2][3], spec[2][4], spec[2][5])
            else piece:SetSize(c, c) end
            piece:Show()
        end)
    end
    pool.key = key
    return true
end
local function HidePool(pool) for _, line in ipairs(pool) do pcall(line.Hide, line) end end

local function Refill(record)
    if not record.active then return end
    local file = FillFor(record.atlas)
    local fill = R.Read(record.bar, "GetStatusBarTexture")
    if file and R.Safe(fill) then pcall(fill.SetTexture, fill, file) end
    -- Blizzard shows and hides its Border per cast; ours replaces it while a style is on.
    -- 1.6.0: only pieces the style has claimed (their own alpha saved) are hidden again here. The
    -- icon could be hidden on a cast before it was claimed; 0 was then saved as its own alpha, and
    -- going back to Native left Blizzard's icon invisible.
    local claimed = record.state.records
    for _, piece in ipairs({ record.border, record.textBox, record.label and record.text, record.iconCopy and record.icon, record.shield }) do
        if piece and claimed[piece] and claimed[piece].alpha then pcall(piece.SetAlpha, piece, 0) end
    end
end
-- The frame goes round the bar only, the dark box behind the spell name is
-- gone and the name is written inside the bar. Blizzard's Text and TextBorder are hidden,
-- never moved (their geometry can be restricted on the target's bar), and a label of our own
-- inside the bar repeats whatever Blizzard writes into its Text.
local function Label(record)
    local text = record.text
    if not record.active or not text then
        if record.label then pcall(record.label.Hide, record.label) end
        return
    end
    if not record.label then
        local ok, label = pcall(record.bar.CreateFontString, record.bar, nil, "OVERLAY", "GameFontHighlightSmall")
        if not ok or not R.Safe(label) then return end
        record.label = label
        pcall(function()
            label:SetPoint("LEFT", record.bar, "LEFT", 4, 0)
            label:SetPoint("RIGHT", record.bar, "RIGHT", -4, 0)
            label:SetJustifyH("CENTER")
            label:SetWordWrap(false)
            label:SetShadowColor(0, 0, 0, 1)
            label:SetShadowOffset(1, -1)
        end)
        -- The spell name can be a restricted value: it is handed straight on, never read.
        pcall(hooksecurefunc, text, "SetText", function(_, value)
            if record.active then pcall(label.SetText, label, value) end
        end)
    end
    pcall(function() record.label:SetText(text:GetText()) end)
    pcall(record.label.Show, record.label)
    record.state:Set(text, "alpha", 0)
    if record.textBox then record.state:Set(record.textBox, "alpha", 0) end
end
-- Blizzard hangs the icon from the bar's top, so it sat low beside our
-- frame. As with the name, Blizzard's icon is hidden, never moved, and a copy of our own is
-- centred on the bar's left; it shows whatever texture Blizzard gives its icon.
local ICON_GAP = 5 -- between the icon's frame and the bar's
local function IconEdge(record)
    local icon = record.icon
    local show = record.active and icon and R.Read(icon, "IsShown") == true
    if not show then
        HidePool(record.iconLines)
        if record.iconCopy then pcall(record.iconCopy.Hide, record.iconCopy) end
        return
    end
    if not record.iconCopy then
        local ok, copy = pcall(record.bar.CreateTexture, record.bar, nil, "ARTWORK", nil, 1)
        if not ok or not R.Safe(copy) then return end
        record.iconCopy = copy
        local size = R.Read(icon, "GetWidth")
        if type(size) ~= "number" or size < 8 then size = 20 end
        pcall(function()
            copy:SetSize(size, size)
            copy:SetPoint("RIGHT", record.bar, "LEFT", -ICON_GAP, 0)
            copy:SetTexCoord(0.07, 0.93, 0.07, 0.93) -- trims the dark rim spell icons carry
        end)
        -- The texture can be a restricted value: handed straight on, never read.
        pcall(hooksecurefunc, icon, "SetTexture", function(_, value)
            if record.active then pcall(copy.SetTexture, copy, value) end
        end)
    end
    pcall(function() record.iconCopy:SetTexture(icon:GetTexture()) end)
    pcall(record.iconCopy.Show, record.iconCopy)
    record.state:Set(icon, "alpha", 0)
    Edge(record, record.iconLines, record.iconCopy, record.iconCopy, record.file, record.band)
end
local function Hook(record)
    if record.hooked then return end
    record.hooked = true
    local bar = record.bar
    pcall(hooksecurefunc, bar, "SetStatusBarTexture", function(_, asset)
        if not R.Secret(asset) and type(asset) == "string" then record.atlas = asset end
        Refill(record)
    end)
    -- The icon comes and goes with the bar's look (attached to the player frame or not).
    if record.icon then
        for _, method in ipairs({ "Show", "Hide", "SetShown" }) do
            pcall(hooksecurefunc, record.icon, method, function() IconEdge(record) end)
        end
    end
end
local function Release(record)
    if not record.active then return end
    record.active = false
    HidePool(record.lines); HidePool(record.iconLines)
    if record.label then pcall(record.label.Hide, record.label) end
    if record.iconCopy then pcall(record.iconCopy.Hide, record.iconCopy) end
    record.state:Begin(); record.state:Finish() -- nothing claimed: every property goes back
    -- Give the fill back to Blizzard's own artwork.
    local fill = R.Read(record.bar, "GetStatusBarTexture")
    if R.Safe(fill) and type(record.atlas) == "string" then pcall(fill.SetAtlas, fill, record.atlas) end
end
local function Style(record, db)
    record.file, record.band = FRAMES[db.style][db.metal], FRAMES[db.style].band
    record.active = true
    Hook(record)
    if record.border then record.state:Set(record.border, "alpha", 0) end
    -- Claimed here, with its own alpha saved, also for a bar whose icon never shows: Refill hides
    -- the shield on every cast, and without this Native could not bring it back.
    if record.shield then record.state:Set(record.shield, "alpha", 0) end
    if not Edge(record, record.lines, record.bar, record.bar, record.file, record.band) then
        Release(record)
        return false
    end
    IconEdge(record)
    Label(record)
    if not record.atlas then record.atlas = R.Atlas(R.Read(record.bar, "GetStatusBarTexture")) end
    Refill(record)
    return true
end
-- Size of the player's own cast bar (1 = Blizzard's). Blizzard sets the bar's scale itself
-- (Edit Mode), so ours multiplies whatever it last set; only out of combat.
-- Edit Mode replaces this bar's SetScale and SetPoint with its own, which also write down what
-- the bar is snapped to and that "an anchor changed". Written by an addon, those notes reach
-- the action bars the next time Edit Mode reads them, and the game could then block the bars
-- in combat. So the plain methods it keeps aside (SetScaleBase, SetPointBase) do the same
-- work here: the size changes and the bar stays where it was.
-- False when it cannot be done right now (size or anchors hidden): nothing is changed then.
local function Rescale(bar, scale)
    if type(rawget(bar, "SetScaleBase")) ~= "function" or type(rawget(bar, "SetPointBase")) ~= "function" then
        return R.Write(bar, "SetScale", scale)
    end
    local old = R.Read(bar, "GetScale")
    if type(old) ~= "number" or old <= 0 then return false end
    if old == scale then return true end
    -- 1.6.0: every anchor is read before anything is written. With one hidden (just after a
    -- loading screen) the bar was resized without moving it back into place, and the way back
    -- then moved it: each such resize left the bar a bit higher on the screen.
    local count, points = R.Read(bar, "GetNumPoints"), {}
    if type(count) ~= "number" then return false end
    for i = 1, count do
        local ok, point, to, toPoint, x, y = pcall(bar.GetPoint, bar, i)
        if not ok or R.Secret(point) or R.Secret(to) or R.Secret(toPoint) or R.Secret(x) or R.Secret(y)
            or type(x) ~= "number" or type(y) ~= "number" then return false end
        points[i] = { point, to, toPoint, x, y }
    end
    if not R.Write(bar, "SetScaleBase", scale) then return false end
    for _, p in ipairs(points) do
        R.Write(bar, "SetPointBase", p[1], p[2], p[3], p[4] * old / scale, p[5] * old / scale)
    end
    -- ManageFramePositions is left to the game: run from here, every position it sets (the
    -- extra action button's among them) would carry the addon's taint into combat. The game
    -- lays the screen out again by itself, and the bar keeps its place meanwhile.
    return true
end
-- A resize the game did not let through yet: tried again a second later, ten times at most.
local function RetryResize(size)
    if size.retry or (size.tries or 0) >= 10 then return end
    size.tries, size.retry = (size.tries or 0) + 1, true
    C_Timer.After(1, function() size.retry = false; R.ApplySection("castBars") end)
end
local function Resize(self, db)
    local bar = _G.PlayerCastingBarFrame
    if not R.Safe(bar) or type(bar.SetScale) ~= "function" then return end
    local size = self.size
    if not size then
        size = { bar = bar }
        self.size = size
        pcall(hooksecurefunc, bar, "SetScale", function(_, value)
            if size.writing or R.Secret(value) or type(value) ~= "number" then return end
            size.base = value
            local factor = size.factor or 1
            if factor == 1 then return end
            if R.MutationsLocked() then size.factor = nil; R.Defer("castBars"); return end -- redone after combat
            size.writing = true
            local done = Rescale(bar, value * factor)
            size.writing = false
            if not done then size.factor = nil; RetryResize(size) end
        end)
    end
    local factor = db.playerScale
    if (size.factor or 1) == factor then return end
    if R.MutationsLocked() then R.Defer("castBars"); return end
    if not size.base then
        local current = R.Read(bar, "GetScale")
        if type(current) ~= "number" or current <= 0 then return end
        size.base = current
    end
    size.writing = true
    local done = Rescale(bar, size.base * factor)
    size.writing = false
    if done then size.factor, size.tries = factor, 0 else RetryResize(size) end
end
function module:Apply()
    if not R.compatible then return end
    local db = Settings()
    Resize(self, db)
    self.styled = 0
    for _, name in ipairs(BARS) do
        local bar = _G[name]
        if R.Safe(bar) and type(bar.SetStatusBarTexture) == "function" then
            local record = self.records[name]
            if not record or record.bar ~= bar then
                record = { bar = bar, lines = {}, iconLines = {}, state = R.NewState(),
                    border = R.Safe(rawget(bar, "Border")) and bar.Border or nil,
                    icon = R.Safe(rawget(bar, "Icon")) and bar.Icon or nil,
                    textBox = R.Safe(rawget(bar, "TextBorder")) and bar.TextBorder or nil,
                    text = R.Safe(rawget(bar, "Text")) and bar.Text or nil,
                    shield = R.Safe(rawget(bar, "BorderShield")) and bar.BorderShield or nil }
                self.records[name] = record
            end
            if db.style == "native" then Release(record)
            elseif Style(record, db) then self.styled = self.styled + 1 end
        end
    end
    self.status = db.style == "native" and "Native" or (db.style .. " " .. db.metal .. ", " .. self.styled .. " bars")
end
R.RegisterModule("castBars", module)
