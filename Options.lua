local R = RaimkUIForever
-- RaimkUIForever settings panel. Original copper/charcoal theme; every widget
-- belongs to this addon. Widget methods used here are verified against the
-- Forever 1.60.1.70862 generated API (SimpleFrame/ScrollFrame/Slider/FontString).
--
-- Layout (1.6.0 redesign): each page opens with its icon, title and a count of what is
-- switched on. Settings read as one list per card (label and description on the left,
-- control on the right, a hairline between items). A card can carry its own on/off switch
-- in its header: while it is off, the card folds to its title and description, so a page
-- only shows the settings that matter right now. Cards that need another option first
-- (Retail Style, Dark Mode) fold the same way and say what they need.

local MEDIA = "Interface\\AddOns\\RaimkUIForever\\media\\"
local C = {
    background = { 0.047, 0.044, 0.041, 0.98 }, surface = { 0.072, 0.066, 0.060, 1 },
    card = { 0.092, 0.083, 0.074, 1 }, border = { 0.22, 0.185, 0.155, 1 }, line = { 0.16, 0.14, 0.12, 1 },
    accent = { 0.80, 0.52, 0.31, 1 }, accentSoft = { 0.80, 0.52, 0.31, 0.16 }, selected = { 0.17, 0.12, 0.085, 1 },
    text = { 0.93, 0.89, 0.82, 1 }, muted = { 0.62, 0.59, 0.55, 1 }, faint = { 0.45, 0.43, 0.40, 1 },
    hover = { 1, 1, 1, 0.035 }, track = { 0.19, 0.165, 0.145, 1 }, knobOff = { 0.58, 0.55, 0.51, 1 },
    trackOff = { 0.13, 0.118, 0.105, 1 }, knobIdle = { 0.33, 0.31, 0.29, 1 }, veil = { 0.092, 0.083, 0.074, 0.64 },
    warn = { 0.92, 0.66, 0.33, 1 }, hairline = { 0.13, 0.117, 0.104, 1 }, cardOff = { 0.080, 0.073, 0.066, 1 },
}
local CLEAR = { 0, 0, 0, 0 }
local PANEL_W, PANEL_H = 1000, 740
local CONTENT_W = 728          -- content area
local BODY_W = 660             -- scroll child width (content minus padding and scrollbar gutter)
local ITEM_W = BODY_W - 24     -- one setting line inside a card
local PAD = 26                 -- left edge of every text inside a card
local CARD_GAP = 14
local panel, footerStatus
local pages, navButtons, refreshers, refreshing = {}, {}, {}, false
local building                 -- page being built: switches register on it for the "on" count
local currentPage              -- page on screen

------------------------------------------------------------------------------
-- Primitives
------------------------------------------------------------------------------
local function Paint(texture, color) texture:SetColorTexture(color[1], color[2], color[3], color[4] or 1) end
local function Text(parent, value, font, color, width)
    local text = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
    text:SetJustifyH("LEFT"); text:SetText(value or "")
    local c = color or C.text
    text:SetTextColor(c[1], c[2], c[3], c[4] or 1)
    if width then text:SetWidth(width); text:SetWordWrap(true) end
    return text
end
local function Tint(text, c) text:SetTextColor(c[1], c[2], c[3], c[4] or 1) end
-- Height of a wrapped string: the client measures it; if it cannot yet, estimate from
-- its length (about 5.2 px per character at the small sizes, 13 px per line).
local function TextHeight(text, value, width, lineHeight)
    local ok, height = pcall(text.GetStringHeight, text)
    height = ok and not R.Secret(height) and tonumber(height) or nil
    if height and height > 1 then return height end
    local lines = 0
    for line in string.gmatch((value or "") .. "\n", "([^\n]*)\n") do
        lines = lines + math.max(1, math.ceil(string.len(line) * 5.2 / width))
    end
    return math.max(1, lines) * (lineHeight or 13)
end
-- Larger heading than the stock fonts offer; kept as is if the client refuses.
local function Grow(text, factor)
    pcall(function()
        local font, size, flags = text:GetFont()
        if font and size then text:SetFont(font, size * factor, flags) end
    end)
end
local function Disc(parent, layer, sublevel, size, color)
    local disc = parent:CreateTexture(nil, layer, nil, sublevel)
    disc:SetTexture(MEDIA .. "portrait-mask.tga"); disc:SetSize(size, size)
    disc:SetVertexColor(color[1], color[2], color[3], color[4] or 1)
    return disc
end
-- Three solid strips and four quarter discs keep a constant corner radius at any size.
-- The seven pieces are made with the first visible colour: most surfaces are hover or selection
-- highlights that stay clear, and all of them together were a third of the panel's textures.
local function BuildSurface(surface, frame, inset, radius, sublevel)
    surface.pieces = {}
    local function Piece()
        local texture = frame:CreateTexture(nil, "BACKGROUND", nil, sublevel)
        surface.pieces[#surface.pieces + 1] = texture
        return texture
    end
    local center = Piece()
    center:SetPoint("TOPLEFT", frame, "TOPLEFT", inset + radius, -inset)
    center:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset - radius, inset)
    local left, right = Piece(), Piece()
    left:SetPoint("TOPLEFT", frame, "TOPLEFT", inset, -inset - radius)
    left:SetPoint("BOTTOMRIGHT", frame, "BOTTOMLEFT", inset + radius, inset + radius)
    right:SetPoint("TOPLEFT", frame, "TOPRIGHT", -inset - radius, -inset - radius)
    right:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -inset, inset + radius)
    for _, corner in ipairs({
        { "TOPLEFT", inset, -inset, 0, 0.5, 0, 0.5 }, { "TOPRIGHT", -inset, -inset, 0.5, 1, 0, 0.5 },
        { "BOTTOMLEFT", inset, inset, 0, 0.5, 0.5, 1 }, { "BOTTOMRIGHT", -inset, inset, 0.5, 1, 0.5, 1 },
    }) do
        local texture = Piece()
        texture:SetPoint(corner[1], frame, corner[1], corner[2], corner[3])
        texture:SetSize(radius, radius)
        texture:SetTexture(MEDIA .. "portrait-mask.tga")
        texture:SetTexCoord(corner[4], corner[5], corner[6], corner[7])
    end
end
local function RoundedSurface(frame, inset, radius, sublevel)
    local surface = {}
    function surface:SetColor(color)
        if self.color == color then return end
        self.color = color
        if not self.pieces then
            if color[4] == 0 then return end
            BuildSurface(self, frame, inset, radius, sublevel)
        end
        for i, texture in ipairs(self.pieces) do
            if i <= 3 then Paint(texture, color)
            else texture:SetVertexColor(color[1], color[2], color[3], color[4] or 1) end
        end
    end
    return surface
end
local function Skin(frame, background, border, radius)
    radius = radius or 8
    frame.edge = RoundedSurface(frame, 0, radius, -7)
    frame.fill = RoundedSurface(frame, 1, radius - 1, -6)
    frame.edge:SetColor(border or C.border)
    frame.fill:SetColor(background or C.card)
end
local function RunRefreshers(list)
    for _, refresh in ipairs(list) do
        -- A failing refresher must not leave `refreshing` stuck (sliders would stop responding).
        local ok, err = pcall(refresh)
        if not ok then R.WarnOnce("optionsRefresh", "Options refresh failed: " .. tostring(err):sub(1, 200)) end
    end
end
-- Only the page on screen is brought up to date, plus the counts in the menu; the others
-- refresh when they are opened (ShowPage).
local function Refresh()
    refreshing = true
    if currentPage then RunRefreshers(currentPage.refreshers) end
    RunRefreshers(refreshers)
    refreshing = false
end
local function OnRefresh(fn)
    local list = building and building.refreshers or refreshers
    list[#list + 1] = fn
end
-- Unavailable controls are dimmed by a veil in the card colour on top, never by frame
-- alpha: the controls are stacked opaque pieces (edge under fill, pill ends over the
-- middle) and at partial alpha those pieces showed through each other, so switches
-- looked stuck halfway. The veil also takes the mouse, so nothing under it can be used.
-- Made the first time the control is dimmed: most never are.
local function Veil(frame)
    local veil
    return function(dimmed)
        if not veil then
            if not dimmed then return end
            veil = CreateFrame("Frame", nil, frame)
            veil:SetAllPoints(frame)
            veil:SetFrameLevel((frame:GetFrameLevel() or 0) + 8)
            local fill = veil:CreateTexture(nil, "OVERLAY", nil, 7)
            fill:SetAllPoints(veil); Paint(fill, C.veil)
            veil:EnableMouse(true)
        end
        veil:SetShown(dimmed and true or false)
    end
end
-- Unit Frames changes update only the Frames module; keep errors out of click handlers.
local function ApplyFrames()
    local frames = R.modules.frames
    if not frames then return end
    local ok, err = pcall(frames.Apply, frames)
    if not ok then R.WarnOnce("optionsFrames", "Unit frame update failed: " .. tostring(err):sub(1, 200)) end
end
local function DB(section) return section and R.GetDB()[section] or R.GetDB() end
local function Setting(section, key)
    return function() return DB(section)[key] == true end,
        function(value)
            DB(section)[key] = value and true or false
            if section == "frames" then ApplyFrames() else R.ApplySection(section) end
        end
end
local function Percent(value) return string.format("%d%%", math.floor(value * 100 + 0.5)) end
local function Whole(value) return string.format("%d", value) end
-- Each page counts its switches that are on and usable, for its header and the menu.
-- A switch inside a folded card does nothing right now, so it is not counted.
local function CountSwitch(get, enabled)
    if building then building.switches[#building.switches + 1] = { get = get, enabled = enabled, card = building.card } end
end

------------------------------------------------------------------------------
-- Controls
------------------------------------------------------------------------------
-- Pill switch; the whole row is the click target.
local function Switch(parent)
    local switch = CreateFrame("Frame", nil, parent)
    switch:SetSize(36, 20)
    local left = Disc(switch, "ARTWORK", 0, 20, C.track); left:SetPoint("LEFT")
    local right = Disc(switch, "ARTWORK", 0, 20, C.track); right:SetPoint("RIGHT")
    local mid = switch:CreateTexture(nil, "ARTWORK", nil, 0)
    mid:SetPoint("TOPLEFT", 10, 0); mid:SetPoint("BOTTOMRIGHT", -10, 0)
    local knob = Disc(switch, "ARTWORK", 2, 14, C.knobOff)
    -- unavailable: the option has no effect right now (e.g. Native Forever frames), so the
    -- switch shows off and grey; the saved choice is kept and returns with its parent.
    function switch:SetValue(on, hovered, unavailable)
        if unavailable then on = false end
        local track = on and C.accent or (unavailable and C.trackOff or C.track)
        left:SetVertexColor(track[1], track[2], track[3], 1); right:SetVertexColor(track[1], track[2], track[3], 1)
        Paint(mid, track)
        local k = unavailable and C.knobIdle or (on and C.text or (hovered and C.text or C.knobOff))
        knob:SetVertexColor(k[1], k[2], k[3], 1)
        knob:ClearAllPoints(); knob:SetPoint("LEFT", switch, "LEFT", on and 19 or 3, 0)
    end
    return switch
end
local function Radio(parent)
    local radio = CreateFrame("Frame", nil, parent)
    radio:SetSize(18, 18)
    local ring = Disc(radio, "ARTWORK", 0, 18, C.track); ring:SetPoint("CENTER")
    local hole = Disc(radio, "ARTWORK", 1, 12, C.card); hole:SetPoint("CENTER")
    local dot = Disc(radio, "ARTWORK", 2, 8, C.accent); dot:SetPoint("CENTER")
    function radio:SetValue(on, hovered, unavailable)
        local c = unavailable and C.track or ((on or hovered) and C.accent or C.track)
        ring:SetVertexColor(c[1], c[2], c[3], 1)
        local d = unavailable and C.knobIdle or C.accent
        dot:SetVertexColor(d[1], d[2], d[3], 1)
        dot:SetShown(on)
    end
    return radio
end
-- One setting line: label and description on the left, switch or radio on the right.
-- spec = { label, desc, get(), set(value), status() -> text, enabled() -> bool, radio = bool }
local function Row(parent, spec, width)
    local row = CreateFrame("Button", nil, parent)
    local hover = RoundedSurface(row, 0, 6, -4); hover:SetColor(CLEAR)
    local control = spec.radio and Radio(row) or Switch(row)
    local textWidth = width - 84
    local label = Text(row, spec.label, "GameFontHighlight", C.text, textWidth)
    local desc = Text(row, spec.desc, "GameFontHighlightSmall2", C.muted, textWidth)
    local status
    if spec.radio then
        -- Radio lists read left to right: the dot first, then the choice.
        control:SetPoint("TOPLEFT", row, "TOPLEFT", 14, -13)
        label:SetPoint("TOPLEFT", 46, -12)
    else
        label:SetPoint("TOPLEFT", 14, -12)
    end
    desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
    local height = 12 + TextHeight(label, spec.label, textWidth, 14) + 4
        + ((spec.desc and spec.desc ~= "") and TextHeight(desc, spec.desc, textWidth) or 0) + 12
    if spec.status then
        status = Text(row, "", "GameFontHighlightSmall", C.accent, textWidth)
        status:SetPoint("TOPLEFT", desc, "BOTTOMLEFT", 0, -5)
        height = height + 18
    end
    height = math.max(spec.radio and 46 or 50, math.floor(height + 0.5))
    row:SetSize(width, height)
    if not spec.radio then control:SetPoint("RIGHT", row, "RIGHT", -14, 0) end
    local hovered = false
    local dim = Veil(row)
    local function Update()
        local enabled = not spec.enabled or spec.enabled()
        row.enabledState = enabled
        dim(not enabled)
        if not enabled then hovered = false end
        local on = spec.get() and true or false
        control:SetValue(on, hovered and enabled, not enabled)
        hover:SetColor((hovered and enabled) and C.hover or CLEAR)
        if status then status:SetText(spec.status() or "") end
    end
    row:SetScript("OnEnter", function() hovered = true; Update() end)
    row:SetScript("OnLeave", function() hovered = false; Update() end)
    row:SetScript("OnClick", function()
        if not row.enabledState then return end
        spec.set(not spec.get())
        Refresh()
    end)
    OnRefresh(Update)
    if not spec.radio then CountSwitch(spec.get, spec.enabled) end
    row.Update, row.rowHeight = Update, height
    return row
end
local function ActionButton(parent, label, width, callback, primary)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 32)
    Skin(button, primary and C.selected or C.surface, primary and C.accent or C.border, 6)
    local text = Text(button, label, "GameFontHighlight", C.text)
    text:SetPoint("CENTER"); text:SetJustifyH("CENTER")
    button.label = text
    button:SetScript("OnClick", callback)
    button:SetScript("OnEnter", function(self)
        self.edge:SetColor(C.accent); self.fill:SetColor(C.selected); text:SetTextColor(1, 1, 1, 1)
    end)
    button:SetScript("OnLeave", function(self)
        self.edge:SetColor(primary and C.accent or C.border); self.fill:SetColor(primary and C.selected or C.surface)
        Tint(text, C.text)
    end)
    return button
end
-- Segmented choice: options = { {label, value}, ... }, get() -> value, set(value).
-- The chosen segment is filled and outlined in copper, so the current value reads at a glance.
local function Segmented(parent, width, options, get, set, enabled, noVeil)
    local control = CreateFrame("Frame", nil, parent)
    control:SetSize(width, 36)
    Skin(control, C.surface, C.border, 8)
    local segmentWidth = (width - 8) / #options
    local segments = {}
    for i, option in ipairs(options) do
        local segment = CreateFrame("Button", nil, control)
        segment:SetSize(segmentWidth, 28)
        segment:SetPoint("TOPLEFT", control, "TOPLEFT", 4 + (i - 1) * segmentWidth, -4)
        local edge = RoundedSurface(segment, 0, 6, -3)
        local fill = RoundedSurface(segment, 1, 5, -2)
        local label = Text(segment, option[1], "GameFontHighlight", C.muted)
        label:SetPoint("CENTER"); label:SetJustifyH("CENTER")
        segment.paint = function(hovered)
            local selected = get() == option[2]
            edge:SetColor(selected and C.accent or CLEAR)
            fill:SetColor(selected and C.selected or (hovered and C.hover or CLEAR))
            Tint(label, (selected or hovered) and C.text or C.muted)
        end
        segment:SetScript("OnEnter", function() segment.paint(true) end)
        segment:SetScript("OnLeave", function() segment.paint(false) end)
        segment:SetScript("OnClick", function()
            if enabled and not enabled() then return end
            set(option[2]); Refresh()
        end)
        segments[i] = segment
    end
    local dim = not noVeil and Veil(control)
    OnRefresh(function()
        for _, segment in ipairs(segments) do segment.paint(false) end
        if dim then dim(enabled and not enabled()) end
    end)
    return control
end
-- "+2.5%" / "-1%" / "0%": icon zoom is relative to each style's own trim.
local function ZoomText(v)
    v = math.floor(v * 1000 + 0.5) / 10
    if v == 0 then return "0%" end
    return (v > 0 and "+" or "") .. (v == math.floor(v) and string.format("%d%%", v) or string.format("%.1f%%", v))
end
-- spec = { label, section, key, min, max, step, format(value) -> text, changed(value), enabled(), live }
local function SliderControl(parent, width, spec)
    local holder = CreateFrame("Frame", nil, parent)
    holder:SetSize(width, 60)
    local label = Text(holder, spec.label, "GameFontHighlight", C.text)
    label:SetPoint("TOPLEFT", 14, -12)
    local value = Text(holder, "", "GameFontHighlight", C.accent, 80)
    value:SetPoint("TOPRIGHT", -14, -12); value:SetJustifyH("RIGHT")
    local slider = CreateFrame("Slider", nil, holder)
    slider:SetPoint("TOPLEFT", 14, -34); slider:SetPoint("TOPRIGHT", -14, -34); slider:SetHeight(18)
    slider:SetOrientation("HORIZONTAL"); slider:EnableMouse(true)
    slider:SetMinMaxValues(spec.min, spec.max); slider:SetValueStep(spec.step); slider:SetObeyStepOnDrag(true)
    local track = slider:CreateTexture(nil, "BACKGROUND")
    track:SetPoint("LEFT", 0, 0); track:SetPoint("RIGHT", 0, 0); track:SetHeight(4); Paint(track, C.track)
    local thumb = Disc(slider, "OVERLAY", 2, 14, C.text)
    slider:SetThumbTexture(thumb)
    -- A copper ring around the thumb, drawn under it so the thumb's own size never changes.
    local ring = Disc(slider, "OVERLAY", 1, 20, C.accent)
    ring:SetPoint("CENTER", thumb, "CENTER", 0, 0)
    local fill = slider:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("LEFT", track, "LEFT", 0, 0); fill:SetPoint("RIGHT", thumb, "CENTER", 0, 0)
    fill:SetHeight(4); Paint(fill, C.accent)
    local format = spec.format or function(v) return string.format("%.0f%%", v * 100) end
    local dim = Veil(holder)
    OnRefresh(function()
        local current = DB(spec.section)[spec.key]
        slider:SetValue(current); value:SetText(format(current))
        dim(spec.enabled and not spec.enabled())
    end)
    -- Dragging fires on every step; the game is updated at most every 0.1 s with the
    -- latest value (the label follows instantly). `live` controls only move the panel.
    local commitQueued = false
    local function Commit()
        commitQueued = false
        local v = DB(spec.section)[spec.key]
        if spec.changed then spec.changed(v) elseif spec.section then R.ApplySection(spec.section) else R.QueueApply() end
    end
    slider:SetScript("OnValueChanged", function(_, v)
        if refreshing then return end
        v = math.max(spec.min, math.min(spec.max, math.floor(v / spec.step + 0.5) * spec.step))
        if DB(spec.section)[spec.key] == v then return end
        DB(spec.section)[spec.key] = v; value:SetText(format(v))
        if spec.live then Commit()
        elseif not commitQueued then commitQueued = true; C_Timer.After(0.1, Commit) end
    end)
    return holder
end
-- Card header switch: the whole card is on or off; off folds the card to its header.
local function HeaderToggle(parent, toggle)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(92, 30)
    local switch = Switch(button); switch:SetPoint("RIGHT", -4, 0)
    local state = Text(button, "", "GameFontHighlightSmall", C.faint)
    state:SetPoint("RIGHT", switch, "LEFT", -10, 0); state:SetJustifyH("RIGHT")
    local hovered = false
    local function Update()
        local on = toggle.get() and true or false
        switch:SetValue(on, hovered)
        state:SetText(on and "ON" or "OFF")
        Tint(state, on and C.accent or (hovered and C.text or C.faint))
    end
    button:SetScript("OnEnter", function() hovered = true; Update() end)
    button:SetScript("OnLeave", function() hovered = false; Update() end)
    button:SetScript("OnClick", function() toggle.set(not toggle.get()); Refresh() end)
    OnRefresh(Update)
    CountSwitch(toggle.get)
    return button
end

------------------------------------------------------------------------------
-- Page and card layout
------------------------------------------------------------------------------
-- Cards are stacked by their own heights on every refresh, so a card that folds or
-- grows (profile and character lists) moves the ones below it.
local Page = {}
Page.__index = Page
local Card = {}
Card.__index = Card
-- options = { toggle = { get, set } , requires = fn, requiresText = text }
function Page:Card(title, note, options)
    options = options or {}
    local card = setmetatable({ page = self, y = 0, items = 0, toggle = options.toggle,
        requires = options.requires, requiresText = options.requiresText }, Card)
    local frame = CreateFrame("Frame", nil, self.body)
    frame:SetWidth(BODY_W)
    Skin(frame, C.card, C.line, 10)
    card.frame = frame
    self.card = card
    local titleWidth = BODY_W - PAD * 2 - (options.toggle and 100 or 0)
    local pip = frame:CreateTexture(nil, "ARTWORK")
    pip:SetSize(3, 14); pip:SetPoint("TOPLEFT", frame, "TOPLEFT", 14, -21); Paint(pip, C.accent)
    card.pip = pip
    local heading = Text(frame, title, "GameFontNormal", C.text, titleWidth)
    heading:SetPoint("TOPLEFT", PAD, -20)
    card.heading = heading
    local top = 20 + TextHeight(heading, title, titleWidth, 15)
    if note then
        local text = Text(frame, note, "GameFontHighlightSmall2", C.muted, titleWidth)
        text:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -6)
        card.noteText = text
        top = top + 6 + TextHeight(text, note, titleWidth)
    end
    card.headerHeight = math.floor(top + 18 + 0.5)
    if options.toggle then
        local toggle = HeaderToggle(frame, options.toggle)
        toggle:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -14, -14)
    end
    if options.requires then
        local lock = Text(frame, options.requiresText or "", "GameFontHighlightSmall2", C.warn, titleWidth)
        lock:SetPoint("TOPLEFT", frame, "TOPLEFT", PAD, -card.headerHeight + 10)
        card.lock = lock
    end
    -- Everything below the header lives in the body, which folds away as one piece.
    local body = CreateFrame("Frame", nil, frame)
    body:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -card.headerHeight + 6)
    body:SetWidth(BODY_W)
    card.body = body
    self.cards[#self.cards + 1] = card
    return card
end
-- A hairline between two settings of the same card.
function Card:Separate()
    if self.items > 0 then
        local line = self.body:CreateTexture(nil, "ARTWORK")
        line:SetPoint("TOPLEFT", self.body, "TOPLEFT", PAD, -self.y)
        line:SetPoint("TOPRIGHT", self.body, "TOPRIGHT", -PAD, -self.y)
        line:SetHeight(1); Paint(line, C.hairline)
    end
    self.items = self.items + 1
end
-- Option rows, one per line. (A second argument from older layouts is ignored.)
function Card:Rows(specs)
    local rows = {}
    for _, spec in ipairs(specs) do
        self:Separate()
        local row = Row(self.body, spec, ITEM_W)
        row:SetPoint("TOPLEFT", self.body, "TOPLEFT", 12, -self.y)
        self.y = self.y + row.rowHeight
        rows[#rows + 1] = row
    end
    return rows
end
function Card:Add(control, height, x)
    control:SetPoint("TOPLEFT", self.body, "TOPLEFT", x or 12, -self.y)
    self.y = self.y + height
    return control
end
-- A labelled segmented choice. Short choices sit on the right of their label, like a
-- switch; long ones take the full width under it.
-- spec = { label, desc, options, get, set, enabled }
function Card:Choice(spec)
    self:Separate()
    local holder = CreateFrame("Frame", nil, self.body)
    local segment = 64
    for _, option in ipairs(spec.options) do segment = math.max(segment, string.len(option[1]) * 7 + 30) end
    local inlineWidth = segment * #spec.options + 8
    local inline = inlineWidth <= 340
    local textWidth = inline and (ITEM_W - inlineWidth - 44) or (ITEM_W - 28)
    local label = Text(holder, spec.label, "GameFontHighlight", C.text, textWidth)
    local textHeight = TextHeight(label, spec.label, textWidth, 14)
    local desc
    if spec.desc then
        desc = Text(holder, spec.desc, "GameFontHighlightSmall2", C.muted, textWidth)
        desc:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -4)
        textHeight = textHeight + 4 + TextHeight(desc, spec.desc, textWidth)
    end
    local control
    local height
    if inline then
        height = math.max(56, math.floor(textHeight + 24 + 0.5))
        control = Segmented(holder, inlineWidth, spec.options, spec.get, spec.set, spec.enabled, true)
        control:SetPoint("RIGHT", holder, "RIGHT", -14, 0)
        label:SetPoint("TOPLEFT", 14, -math.floor((height - textHeight) / 2 + 0.5))
    else
        label:SetPoint("TOPLEFT", 14, -12)
        control = Segmented(holder, ITEM_W - 28, spec.options, spec.get, spec.set, spec.enabled, true)
        control:SetPoint("TOPLEFT", holder, "TOPLEFT", 14, -(12 + textHeight + 10))
        height = math.floor(12 + textHeight + 10 + 36 + 14 + 0.5)
    end
    holder:SetSize(ITEM_W, height)
    local dim = Veil(holder)
    OnRefresh(function() dim(spec.enabled and not spec.enabled()) end)
    self:Add(holder, height)
    return holder
end
function Card:Slider(spec)
    self:Separate()
    return self:Add(SliderControl(self.body, ITEM_W, spec), 60)
end
function Card:Buttons(list)
    local x, buttons = PAD, {}
    for _, entry in ipairs(list) do
        local button = ActionButton(self.body, entry[1], entry[3] or 200, entry[2], entry.primary)
        button:SetPoint("TOPLEFT", self.body, "TOPLEFT", x, -(self.y + 8))
        x = x + (entry[3] or 200) + 10
        buttons[#buttons + 1] = button
    end
    self.y = self.y + 48
    return buttons
end
-- A footnote: small text behind a thin copper-grey rule, kept apart from the settings.
function Card:Note(value, color)
    local width = BODY_W - PAD * 2 - 12
    local text = Text(self.body, value, "GameFontHighlightSmall2", color or C.faint, width)
    text:SetPoint("TOPLEFT", self.body, "TOPLEFT", PAD + 12, -(self.y + 8))
    local rule = self.body:CreateTexture(nil, "ARTWORK")
    rule:SetPoint("TOPLEFT", text, "TOPLEFT", -12, 1); rule:SetPoint("BOTTOMLEFT", text, "BOTTOMLEFT", -12, -1)
    rule:SetWidth(2); Paint(rule, C.line)
    -- Notes filled in later (status, feedback) show their rule only with text.
    if value == "" then self.page.rules[rule] = text end
    -- Notes whose text changes later keep room for two lines.
    local height = value == "" and 26 or TextHeight(text, value, width)
    self.y = self.y + 8 + math.max(13, height) + 6
    return text
end
function Card:Done() end
function Card:IsOpen()
    if self.requires and not self.requires() then return false end
    return not self.toggle or self.toggle.get() and true or false
end
-- Open, folded (switched off) or waiting for another option.
function Card:Update()
    local waiting = self.requires and not self.requires()
    local open = self:IsOpen()
    self.body:SetShown(open)
    if self.lock then self.lock:SetShown(waiting and true or false) end
    self.body:SetHeight(math.max(1, self.y))
    local height = self.headerHeight + (open and (self.y + 10) or (waiting and 18 or 0))
    self.frame:SetHeight(height)
    -- A folded card sits back a little; an open one gets the copper pip.
    self.frame.fill:SetColor(open and C.card or C.cardOff)
    Paint(self.pip, open and C.accent or C.line)
    return height
end
-- A size the game may hide (right after a loading screen) counts as unknown.
local function Num(value) return not R.Secret(value) and tonumber(value) or nil end
local function UpdateScrollbar(page)
    local view = Num(page.scroll:GetHeight()) or 0
    local range = Num(page.scroll:GetVerticalScrollRange()) or 0
    if range <= 1 or view <= 0 then page.bar:Hide(); page.thumb:Hide(); return end
    page.bar:Show(); page.thumb:Show()
    local trackHeight = view - 16
    local thumbHeight = math.max(36, trackHeight * view / (view + range))
    local offset = (trackHeight - thumbHeight) * ((Num(page.scroll:GetVerticalScroll()) or 0) / range)
    page.thumb:SetHeight(thumbHeight)
    page.thumb:ClearAllPoints(); page.thumb:SetPoint("TOP", page.bar, "TOP", 0, -offset)
end
function Page:Layout()
    local y = 0
    for _, card in ipairs(self.cards) do
        card.frame:ClearAllPoints()
        card.frame:SetPoint("TOPLEFT", self.body, "TOPLEFT", 0, -y)
        y = y + card:Update() + CARD_GAP
    end
    self.body:SetHeight(math.max(10, y))
    self.scroll:UpdateScrollChildRect()
    -- A card that folded may leave the view past the end of the page.
    local range = Num(self.scroll:GetVerticalScrollRange()) or 0
    if (Num(self.scroll:GetVerticalScroll()) or 0) > range then self.scroll:SetVerticalScroll(range) end
    if self.frame:IsShown() then UpdateScrollbar(self) end
end
function Page:ActiveCount()
    local count = 0
    for _, switch in ipairs(self.switches) do
        if (not switch.card or switch.card:IsOpen()) and (not switch.enabled or switch.enabled()) and switch.get() then
            count = count + 1
        end
    end
    return count
end
function Page:Done()
    building = nil
    OnRefresh(function()
        if self == currentPage then
            for rule, text in pairs(self.rules) do rule:SetShown((text:GetText() or "") ~= "") end
            self:Layout()
        end
        if self.uncounted then return end
        local count = self:ActiveCount()
        self.count:SetText(count > 0 and (count .. " on") or "All off")
        Tint(self.count, count > 0 and C.accent or C.faint)
        self.countPill.edge:SetColor(count > 0 and C.accent or C.border)
        local nav = navButtons[self.key]
        if nav then nav.SetCount(count) end
    end)
end
-- uncounted: pages of choices rather than switches (Graphics, Profiles, General) show no count.
local function NewPage(content, key, title, description, uncounted)
    local page = setmetatable({ key = key, cards = {}, switches = {}, refreshers = {}, rules = {}, uncounted = uncounted }, Page)
    building = page
    local frame = CreateFrame("Frame", nil, content)
    frame:SetAllPoints(); frame:Hide()
    page.frame = frame
    -- Header: the section's own icon in a copper-edged tile, its title and what it does.
    local tile = CreateFrame("Frame", nil, frame)
    tile:SetSize(52, 52); tile:SetPoint("TOPLEFT", 32, -24)
    Skin(tile, C.card, C.accent, 8)
    local image = tile:CreateTexture(nil, "ARTWORK")
    image:SetPoint("TOPLEFT", 4, -4); image:SetPoint("BOTTOMRIGHT", -4, 4)
    page.icon = image
    local heading = Text(frame, title, "GameFontNormalLarge", C.text)
    Grow(heading, 1.2)
    heading:SetPoint("TOPLEFT", tile, "TOPRIGHT", 16, -4)
    local sub = Text(frame, description, "GameFontHighlightSmall2", C.muted, CONTENT_W - 64 - 68 - 100)
    sub:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -6)
    -- How many of this page's switches are on.
    local pill = CreateFrame("Frame", nil, frame)
    pill:SetSize(76, 24); pill:SetPoint("TOPRIGHT", -32, -28); pill:SetShown(not uncounted)
    Skin(pill, C.selected, C.border, 12)
    local count = Text(pill, "", "GameFontHighlightSmall", C.accent)
    count:SetPoint("CENTER"); count:SetJustifyH("CENTER")
    page.count, page.countPill = count, pill
    local divider = frame:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", 32, -98); divider:SetPoint("TOPRIGHT", -32, -98); divider:SetHeight(1)
    Paint(divider, C.line)
    local scroll = CreateFrame("ScrollFrame", nil, frame)
    scroll:SetPoint("TOPLEFT", 32, -112); scroll:SetPoint("BOTTOMRIGHT", -36, 14)
    local body = CreateFrame("Frame", nil, scroll)
    body:SetSize(BODY_W, 10)
    scroll:SetScrollChild(body)
    scroll:EnableMouseWheel(true)
    page.scroll, page.body = scroll, body
    local bar = frame:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("TOPRIGHT", -18, -120); bar:SetPoint("BOTTOMRIGHT", -18, 22); bar:SetWidth(3)
    Paint(bar, C.line)
    local thumb = frame:CreateTexture(nil, "OVERLAY")
    thumb:SetWidth(3); Paint(thumb, C.accent)
    page.bar, page.thumb = bar, thumb
    scroll:SetScript("OnMouseWheel", function(self, delta)
        local range = Num(self:GetVerticalScrollRange()) or 0
        local current = Num(self:GetVerticalScroll()) or 0
        self:SetVerticalScroll(math.max(0, math.min(range, current - delta * 56)))
        UpdateScrollbar(page)
    end)
    scroll:SetScript("OnVerticalScroll", function() UpdateScrollbar(page) end)
    scroll:SetScript("OnScrollRangeChanged", function() UpdateScrollbar(page) end)
    pages[key] = page
    return page
end

------------------------------------------------------------------------------
-- Panel shell
------------------------------------------------------------------------------
local function FitPanel()
    if not panel then return end
    local width, height = Num(UIParent:GetWidth()), Num(UIParent:GetHeight())
    local scale = R.GetDB().optionsScale
    -- Fit the available UI space without rewriting the user's preference.
    if width and height and width > 40 and height > 40 then scale = math.min(scale, (width - 32) / PANEL_W, (height - 32) / PANEL_H) end
    panel:SetScale(scale)
end
local function UpdateFooter()
    if not footerStatus then return end
    if R.MutationsLocked() then
        footerStatus:SetText("In combat: frame changes are queued and apply when combat ends.")
        Tint(footerStatus, C.warn)
    else
        footerStatus:SetText("Changes apply instantly and are saved per account.")
        Tint(footerStatus, C.muted)
    end
end
local function ShowPage(key)
    if not pages[key] then key = "frames" end
    for name, page in pairs(pages) do
        local selected = name == key
        page.frame:SetShown(selected)
        navButtons[name].selected = selected
        navButtons[name].paint(false)
    end
    currentPage = pages[key]
    pages[key].scroll:SetVerticalScroll(0)
    R.GetDB().optionsPage = key
    Refresh()
    UpdateScrollbar(pages[key])
end
local function IconTexture(name)
    local fallback = MEDIA .. "raimk-icon.tga"
    -- Resolve the icon against the running client; a missing asset uses our own R.
    if type(GetFileIDFromPath) == "function" then
        local ok, id = pcall(GetFileIDFromPath, "Interface\\Icons\\" .. name .. ".blp")
        if ok and not R.Secret(id) and type(id) == "number" and id > 0 then return id end
    end
    return fallback
end
local function SetIcon(texture, name)
    local ok, accepted = pcall(texture.SetTexture, texture, IconTexture(name))
    if not ok or R.Secret(accepted) or accepted == false then texture:SetTexture(MEDIA .. "raimk-icon.tga") end
    texture:SetTexCoord(0.08, 0.92, 0.08, 0.92)
end
local function NavButton(parent, key, label, icon)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(196, 36)
    local fill = RoundedSurface(button, 0, 6, -4)
    local bar = button:CreateTexture(nil, "ARTWORK")
    bar:SetPoint("LEFT", 0, 0); bar:SetSize(3, 20); Paint(bar, C.accent)
    local frame = button:CreateTexture(nil, "ARTWORK")
    frame:SetSize(24, 24); frame:SetPoint("LEFT", 12, 0); Paint(frame, C.border)
    local image = button:CreateTexture(nil, "OVERLAY")
    image:SetSize(22, 22); image:SetPoint("CENTER", frame, "CENTER")
    SetIcon(image, icon)
    local text = Text(button, label, "GameFontHighlight", C.muted)
    text:SetPoint("LEFT", 46, 0)
    -- How many switches are on in that section; nothing when all are off.
    local count = Text(button, "", "GameFontHighlightSmall", C.faint)
    count:SetPoint("RIGHT", -12, 0); count:SetJustifyH("RIGHT")
    local current = 0
    button.paint = function(hovered)
        fill:SetColor(button.selected and C.selected or (hovered and C.hover or CLEAR))
        bar:SetShown(button.selected)
        Tint(text, (button.selected or hovered) and C.text or C.muted)
        Tint(count, button.selected and C.accent or C.faint)
    end
    function button.SetCount(value)
        if value == current then return end
        current = value
        count:SetText(value > 0 and tostring(value) or "")
    end
    button:SetScript("OnEnter", function() button.paint(true) end)
    button:SetScript("OnLeave", function() button.paint(false) end)
    button:SetScript("OnClick", function() ShowPage(key) end)
    navButtons[key] = button
    return button
end

------------------------------------------------------------------------------
-- Pages
------------------------------------------------------------------------------
local function FramesEnabled() return DB("frames").enabled == true end
local NEEDS_RETAIL = "Needs Retail Style (Frame style, above)."
local function BuildUnitFrames(content)
    local page = NewPage(content, "frames", "Unit Frames",
        "Retail-style player, target, focus and pet frames on Forever's native unit frames.")
    local style = page:Card("Frame style", "Retail Style swaps artwork and layout only. Health, mana, auras and clicks stay native.")
    style:Choice({ label = "Unit frame look", desc = "Changes wait for combat to end.",
        options = { { "Native Forever", false }, { "Retail Style", true } },
        get = function() return FramesEnabled() end,
        set = function(value) DB("frames").enabled = value; ApplyFrames() end })
    style:Done()

    local function FrameRow(label, desc, key)
        local get, set = Setting("frames", key)
        return { label = label, desc = desc, get = get, set = set, enabled = FramesEnabled }
    end
    local retail = { requires = FramesEnabled, requiresText = NEEDS_RETAIL }
    local units = page:Card("Apply to", "Which frames take the Retail look.", retail)
    units:Rows({
        FrameRow("Player", "Your own frame, mirrored from the target art.", "player"),
        FrameRow("Target", "Also styles the focus frame's shared layout.", "target"),
        FrameRow("Focus", "Focus frame and its target.", "focus"),
        FrameRow("Target of target", "Small frames next to target and focus.", "targettarget"),
        FrameRow("Pet", "Pet portrait, health and resource bars.", "pet"),
    })
    units:Done()

    local colors = page:Card("Health & colors", nil, retail)
    colors:Rows({
        FrameRow("Class color", "Color player health bars by class. NPCs use hostile, neutral and friendly colors.", "classColor"),
        FrameRow("Pet uses owner class color", "Tint your pet's health bar with your class color.", "petClassColor"),
        FrameRow("Reverse target bars", "Target health and mana drain toward the portrait, mirroring the player.", "reverseTargetHealth"),
    })
    colors:Done()

    local names = page:Card("Names & levels", nil, retail)
    names:Rows({
        FrameRow("Hide name background", "Removes the colored name strip and the red aggro band above the name.", "hideNameBackground"),
        FrameRow("Show levels", "Level numbers on player, target and focus.", "showLevels"),
        FrameRow("Hide player name", "Your own name above the health bar.", "hidePlayerName"),
        FrameRow("Hide target name", "The target's name above its health bar.", "hideTargetName"),
        FrameRow("Show other names", "Focus, pet and target-of-target names.", "showNames"),
    })
    names:Done()

    local combat = page:Card("Combat indicators", nil, retail)
    combat:Rows({
        FrameRow("Hide target / focus glow", "Removes the red threat glow around target and focus.", "hideTargetGlow"),
        FrameRow("Hide player glow", "Removes the player's combat and resting flash art.", "hidePlayerGlow"),
        FrameRow("Hide threat percentage", "Hides the numeric threat value above the target.", "hideTargetThreat"),
    })
    combat:Done()

    -- Cast bars work with either frame style: they only swap the bar's own textures.
    local cast = page:Card("Cast bars", "Player, pet, target and focus. Shaded fills, the action buttons' metal frame and the spell name inside the bar.")
    local function CastStyle() return (R.CastBarStyle()) end
    local function CastMetal() local _, metal = R.CastBarStyle(); return metal end
    local function CastCustom() return CastStyle() ~= "native" end
    cast:Choice({ label = "Style", options = { { "Native", "native" }, { "Fine frame", "slim" }, { "Full frame", "bevel" } },
        get = CastStyle, set = function(value) R.SetCastBarStyle(value); R.ApplySection("castBars") end })
    cast:Choice({ label = "Metal", options = { { "Silver", "silver" }, { "Bronze", "bronze" } },
        get = CastMetal, set = function(value) R.SetCastBarStyle(nil, value); R.ApplySection("castBars") end, enabled = CastCustom })
    cast:Slider({ label = "Player cast bar size", section = "castBars", key = "playerScale",
        min = 1, max = 2, step = 0.05, format = Percent })
    cast:Note("Gold: casting. Green: channelling. Grey: cannot be interrupted. Red: interrupted.")
    cast:Note("The size is for your own cast bar, with any style. It grows from where Edit Mode anchors it; changes wait for combat to end.")
    cast:Done()

    -- Druid mana works with either frame style: the slot is our own frame under the bars.
    local druidGet, druidSet = Setting("druidMana", "enabled")
    local druid = page:Card("Druid mana", "Druids only. In Cat and Bear form a slot in the frame's own metal shows your mana under energy or rage.",
        { toggle = { get = druidGet, set = druidSet } })
    druid:Choice({ label = "Text on the bar", options = { { "None", "none" }, { "Percent", "percent" }, { "Value", "value" } },
        get = function() return DB("druidMana").text end,
        set = function(value) DB("druidMana").text = value; R.ApplySection("druidMana") end })
    druid:Note("Hidden in caster, Travel and Aquatic form, where mana is already your main bar. Combo points move down a little to make room for it.")
    druid:Done()

    -- Totems work with either frame style: the bar is our own frame.
    local function TotemDB() return DB("totems") end
    local function TotemBar() return TotemDB().style == "bar" end
    local totems = page:Card("Totems & summons", "A RaimkUI bar for shaman totems, temporary summons and effects like Consecration, which share Blizzard's totem slots.",
        { toggle = { get = TotemBar, set = function(on) TotemDB().style = on and "bar" or "native"; R.ApplySection("totems") end } })
    totems:Choice({ label = "Metal", options = { { "Silver", "silver" }, { "Bronze", "bronze" } },
        get = function() return TotemDB().metal end,
        set = function(value) TotemDB().metal = value; R.ApplySection("totems") end })
    totems:Choice({ label = "Order", options = { { "Descending", false }, { "Ascending", true } },
        get = function() return TotemDB().ascending == true end,
        set = function(value) TotemDB().ascending = value; R.ApplySection("totems") end })
    local function TotemRow(label, desc, key)
        local get, set = Setting("totems", key)
        return { label = label, desc = desc, get = get, set = set }
    end
    totems:Rows({
        TotemRow("Stack the same spell", "One icon per spell with a count: 1, 2, 3.", "stack"),
        TotemRow("Vertical", "Icons in a column instead of a row.", "vertical"),
        TotemRow("Unlock to move", "Drag the bar anywhere, then lock it again.", "unlocked"),
        TotemRow("Fold arrow", "An arrow on the bar folds it to one icon, the one that ends first.", "foldable"),
        (function()
            local spec = TotemRow("Folded", "Show one icon; the arrow says how many more are active.", "collapsed")
            spec.enabled = function() return TotemDB().foldable ~= false end
            return spec
        end)(),
    })
    totems:Slider({ label = "Size", section = "totems", key = "scale", min = 0.7, max = 1.6, step = 0.05, format = Percent })
    totems:Slider({ label = "Space between icons", section = "totems", key = "spacing", min = 0, max = 20, step = 1, format = Whole })
    totems:Buttons({ { "Reset position", function() R.ResetTotemPosition() end, 160 } })
    totems:Note("Icons show the time left and a tooltip. Right-click dismiss is protected, so it stays on Blizzard's own totem frame.")
    totems:Done()
    page:Done()
end
local function BuildDarkMode(content)
    local page = NewPage(content, "appearance", "Dark Mode",
        "Gray or bronze tint for Blizzard's decorative borders. Icons, text and combat indicators keep their colors.")
    local enabledGet, enabledSet = Setting("appearance", "enabled")
    local function Enabled() return DB("appearance").enabled == true end
    local main = page:Card("Dark artwork", "Off restores every native color.", { toggle = { get = enabledGet, set = enabledSet } })
    main:Choice({ label = "Tone", options = { { "Gray", "gray" }, { "Bronze", "bronze" } },
        get = function() return DB("appearance").tone end,
        set = function(value) DB("appearance").tone = value; R.ApplySection("appearance") end })
    main:Slider({ label = "Darkness", section = "appearance", key = "intensity", min = 0, max = 1, step = 0.01 })
    main:Buttons({
        { "Gray preset", function() local db = DB("appearance"); db.enabled, db.intensity = true, 0.52; Refresh(); R.ApplySection("appearance") end, 150 },
        { "Black preset", function() local db = DB("appearance"); db.enabled, db.intensity = true, 0.88; Refresh(); R.ApplySection("appearance") end, 150 },
    })
    main:Done()
    local scope = page:Card("Apply to", "Where the tint goes.", { requires = Enabled, requiresText = "Turn on Dark artwork first." })
    local function ScopeRow(label, desc, key)
        local get, set = Setting("appearance", key)
        return { label = label, desc = desc, get = get, set = set, enabled = Enabled }
    end
    scope:Rows({
        ScopeRow("Action bars", "Bar borders, bag buttons, micro menu and the addon's button and aura frames.", "actions"),
        ScopeRow("Unit frames", "Frame outlines; bars and portraits keep color.", "units"),
        ScopeRow("Minimap", "Minimap ring and compass.", "minimap"),
        ScopeRow("Cast bars", "Player, pet, target and focus cast bar borders.", "castbars"),
        ScopeRow("Panels and bags", "Character, spellbook, merchant, bags and chat tabs.", "panels"),
        ScopeRow("Objective tracker", "Quest tracker headers.", "objectives"),
    })
    scope:Done()
    page:Done()
end
local function BuildHud(content)
    local page = NewPage(content, "hud", "HUD & Minimap", "Declutter the bag bar, micro menu and minimap.")
    local function HudRow(label, desc, section, key)
        local get, set = Setting(section, key)
        return { label = label, desc = desc, get = get, set = set }
    end
    local function BagsVisible() return not DB("hud").hideBags end
    local function BagRow(label, desc, key)
        local row = HudRow(label, desc, "hud", key)
        row.enabled = BagsVisible
        return row
    end
    local bags = page:Card("Bag bar")
    bags:Rows({
        HudRow("Hide bag bar", "Hides every bag button.", "hud", "hideBags"),
        BagRow("Clean bag bar", "Drops the long frame and dividers; bags keep their own frames.", "cleanBagBar"),
        BagRow("Fold arrow", "Adds an arrow next to the backpack that folds the other bags away.", "bagToggle"),
        BagRow("Hide all bag artwork", "Bare icons, no frames at all.", "hideBagArt"),
    })
    bags:Note("With Clean bag bar on, bags take the Action Bars custom border too.")
    bags:Done()
    local micro = page:Card("Micro menu")
    micro:Rows({
        HudRow("Hide micro menu", "Hides the character, spellbook and menu buttons.", "hud", "hideMicroMenu"),
        HudRow("Hide micro menu artwork", "Keeps the buttons, removes their backgrounds.", "hud", "hideMicroMenuArt"),
    })
    micro:Done()
    local map = page:Card("Minimap", "Size and position stay native.")
    map:Rows({
        HudRow("Custom opacity", "Fade the map itself.", "minimap", "enabled"),
        HudRow("Hide zone title", "Removes the zone name above the minimap.", "minimap", "hideZoneText"),
    })
    map:Slider({ label = "Map opacity", section = "minimap", key = "alpha",
        min = 0.35, max = 1, step = 0.01, changed = function() DB("minimap").enabled = true; Refresh(); R.ApplySection("minimap") end })
    map:Note("Moving the slider turns custom opacity on.")
    map:Done()
    page:Done()
end
local function BuildActionBars(content)
    local page = NewPage(content, "actionBars", "Action Bars & Auras",
        "Cleaner buttons and easier-to-read buffs. Everything returns to native when switched off.")
    local function BarRow(label, desc, section, key)
        local get, set = Setting(section, key)
        return { label = label, desc = desc, get = get, set = set }
    end
    local function Style() return R.ActionBarStyle and R.ActionBarStyle() or "native" end
    local function Custom() return Style() ~= "native" end
    local function SetStyle(value)
        if R.SetActionBarStyle then R.SetActionBarStyle(value); R.ApplySection("actionBars") end
    end
    local border = page:Card("Button border", "A frame of our own around every action, pet and stance button. Off keeps Blizzard's.",
        { toggle = { get = Custom, set = function(on)
            SetStyle(on and (R.LastActionBarStyle and R.LastActionBarStyle() or "silver") or "native")
        end } })
    local styleText = {
        silver = "A bevelled silver frame that matches the player frame's ring.",
        fine = "A slimmer silver edge: between Silver and Thin.",
        bronze = "The Silver frame in warm bronze, to match this panel.",
        bronzefine = "The slim edge in bronze: between Bronze and Thin.",
        thin = "Square icons with a fine 1px dark border instead of the frame.",
    }
    border:Choice({ label = "Style",
        options = { { "Silver", "silver" }, { "Silver Fine", "fine" }, { "Bronze", "bronze" }, { "Bronze Fine", "bronzefine" }, { "Thin", "thin" } },
        get = Style, set = SetStyle })
    local styleNote = border:Note("")
    OnRefresh(function() styleNote:SetText(styleText[Style()] or "") end)
    border:Done()

    local bars = page:Card("Action buttons", "Applies to every action, pet and stance bar. Changes made in combat wait until it ends.")
    bars:Rows({
        BarRow("Out of range in red", "Tints the icon red while the target is out of range.", "actionBars", "rangeColor"),
        BarRow("Hide keybinds", "Hides the key text in the button corner.", "actionBars", "hideHotkeys"),
        BarRow("Hide macro names", "Hides the macro name under the icon.", "actionBars", "hideMacroNames"),
    })
    bars:Slider({ label = "Icon zoom", section = "actionBars", key = "iconZoom",
        min = R.MIN_ICON_ZOOM, max = R.MAX_ICON_ZOOM, step = 0.005, format = ZoomText })
    bars:Done()

    local flyGet, flySet = Setting("flyouts", "enabled")
    local fly = page:Card("Flyouts", "One button on your bar opens a column of the same family: food, drink, potions, pet, poisons and more.",
        { toggle = { get = flyGet, set = flySet } })
    fly:Buttons({ { "Place flyouts", function() if R.StartFlyoutPlacing then R.StartFlyoutPlacing() end end, 160, primary = true } })
    fly:Choice({ label = "Opens towards", options = { { "Up", "up" }, { "Down", "down" }, { "Left", "left" }, { "Right", "right" } },
        get = function() return DB("flyouts").direction end,
        set = function(value) DB("flyouts").direction = value; R.ApplySection("flyouts") end })
    fly:Slider({ label = "Size of the buttons in the column", section = "flyouts",
        key = "slotScale", min = 0.5, max = 1, step = 0.05, format = Percent })
    fly:Rows({
        BarRow("Show on mouseover", "Flyout buttons stay invisible until the pointer reaches them; a bar's flyouts show together.", "flyouts", "mouseoverShow"),
        BarRow("Open on mouseover", "The column opens when the pointer reaches the button, no click.", "flyouts", "hoverOpen"),
        BarRow("Stay open after use", "Off: the column closes once you use something.", "flyouts", "keepOpen"),
        BarRow("Button's key opens it", "The key bound to that slot opens its flyout.", "flyouts", "useSlotKey"),
    })
    fly:Note("Works in combat. Items you pick up in combat join their flyout when combat ends.")
    fly:Note("Poisons: left-click for the main hand, right-click for the off-hand.")
    fly:Note("Shift-drag a flyout button onto another action button to move it there (two flyouts swap).")
    fly:Done()

    local auras = page:Card("Buffs & debuffs")
    local auraText = {
        none = "Blizzard's own aura icons.",
        thin = "Square icons with a fine 1px dark border.",
        fine = "Square icons wrapped in the slim silver edge.",
        bronzefine = "Square icons wrapped in the slim bronze edge.",
    }
    local function AuraStyle() return R.AuraStyle and R.AuraStyle() or "none" end
    auras:Choice({ label = "Border", options = { { "None", "none" }, { "Thin", "thin" }, { "Silver Fine", "fine" }, { "Bronze Fine", "bronzefine" } },
        get = AuraStyle, set = function(value)
            if R.SetAuraStyle then R.SetAuraStyle(value); R.ApplySection("auras") end
        end })
    local auraNote = auras:Note("")
    OnRefresh(function() auraNote:SetText(auraText[AuraStyle()] or "") end)
    auras:Rows({
        BarRow("Readable timers", "Outlined text: 2h, 5m, 42, then tenths under 10 seconds.", "auras", "readableTimers"),
    })
    auras:Slider({ label = "Icon zoom", section = "auras", key = "iconZoom",
        min = R.MIN_ICON_ZOOM, max = R.MAX_ICON_ZOOM, step = 0.005, format = ZoomText })
    auras:Done()
    page:Done()
end
local function BuildBags(content)
    local page = NewPage(content, "bags", "Bags",
        "A RaimkUI bag window and extras for your bags and bank. Each one is off until you choose it.")
    local function BagRow(label, desc, key, enabled)
        local get, set = Setting("bags", key)
        return { label = label, desc = desc, get = get, set = set, enabled = enabled }
    end
    local windowGet, windowSet = Setting("bags", "window")
    local function ByType() return DB("bags").view ~= "bag" end
    local win = page:Card("Bag window",
        "One RaimkUI window that replaces Blizzard's bags. Keybinds, merchants and the bank open it as usual.",
        { toggle = { get = windowGet, set = windowSet } })
    win:Choice({ label = "Layout", desc = "Click the window's portrait to switch it there too.",
        options = { { "By type", "type" }, { "Each bag apart", "bag" } },
        get = function() return DB("bags").view end,
        set = function(value) DB("bags").view = value; R.ApplySection("bags") end })
    win:Rows({ BagRow("New items section", "Items you just got wait at the top until you have seen them.", "newSection", ByType) })
    win:Slider({ label = "Columns", section = "bags", key = "columns", min = 6, max = 16, step = 1, format = Whole })
    win:Slider({ label = "Window size", section = "bags", key = "windowScale", min = 0.7, max = 1.3, step = 0.05, format = Percent })
    win:Note("By type: Hearthstone, Quest, Equipment, Potions, Food & Drink, Recipes, Junk and more, side by side. Each bag apart keeps its empty slots in place. The search box also takes item levels, such as 200-300 or >250.")
    win:Note("Drag the window by its title. Items are used with a click, in or out of combat, as in Blizzard's bags.")
    win:Done()

    local function LevelOn() return DB("bags").itemLevel == true end
    local info = page:Card("Item info", "Blizzard already colours each slot's border by quality; these add what it does not show, in your bags and in the bank.")
    info:Rows({
        BagRow("Item level", "Shows the item level on weapons and armour.", "itemLevel"),
        BagRow("Colour by quality", "The item level takes the item's quality colour.", "levelColor", LevelOn),
        BagRow("Upgrade arrow", "A green arrow when the item has a higher level than what you wear in that slot.", "upgradeArrow"),
        BagRow("Stronger quality borders", "A bolder quality frame for green, blue and purple items.", "qualityBorders"),
    })
    info:Done()

    local function GlowOn() return DB("bags").questGlow == true end
    local marks = page:Card("Highlights")
    marks:Rows({ BagRow("Quest glow", "A golden glow on quest items. Items that start a quest always pulse.", "questGlow") })
    marks:Choice({ label = "Quest glow style", options = { { "Pulse", "pulse" }, { "Steady", "steady" } },
        get = function() return DB("bags").questGlowStyle end,
        set = function(value) DB("bags").questGlowStyle = value; R.ApplySection("bags") end, enabled = GlowOn })
    marks:Rows({
        BagRow("Usable mark", "A small green corner on items you can use: potions, food, quest tools.", "usableMark"),
        BagRow("Fade junk", "Darkens gray items and shows the coin, not only at a merchant.", "junkFade"),
    })
    marks:Done()

    local quest = page:Card("Quest bag",
        "Uses the game's own bag assignment (bag gear > Assign To > Quest Items). New quest items go there; Sort moves the ones you carry.")
    quest:Choice({ label = "Bag for quest items", options = { { "Off", 0 }, { "Bag 1", 1 }, { "Bag 2", 2 }, { "Bag 3", 3 }, { "Bag 4", 4 } },
        get = function() return DB("bags").questBag end,
        set = function(value)
            DB("bags").questBag = value
            if R.modules.bags then R.modules.bags:ApplyQuestBag() end
            R.ApplySection("bags")
        end })
    local status = quest:Note("", C.accent)
    OnRefresh(function()
        local module = R.modules.bags
        status:SetText(module and module.questStatus or "The backpack cannot be assigned; pick one of your four bags.")
    end)
    quest:Buttons({ { "Sort bags now", function() if R.modules.bags then R.modules.bags:SortNow() end end, 180 } })
    quest:Done()

    -- Item counts: the card grows with the list of characters.
    local countsGet, countsSet = Setting("bags", "counts")
    local counts = page:Card("Item counts",
        "Item tooltips show how many your characters keep in their bags and bank, and how many wait in the warband bank. Shown when the item is somewhere besides the bags you carry.",
        { toggle = { get = countsGet, set = countsSet } })
    counts:Note("A character is counted from its next login with this on; its bank, from its next visit to a banker.")
    local listY, rows, armed = counts.y + 4, {}, nil
    local ROW_H = 46
    local empty = Text(counts.body, "No characters counted yet.", "GameFontHighlightSmall2", C.faint, BODY_W - PAD * 2)
    empty:SetPoint("TOPLEFT", counts.body, "TOPLEFT", PAD, -(listY + 4))
    -- Rows are built on demand, one per counted character.
    local function GetRow(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Frame", nil, counts.body)
        row:SetSize(ITEM_W, ROW_H)
        row:SetPoint("TOPLEFT", counts.body, "TOPLEFT", 12, -(listY + (i - 1) * ROW_H))
        if i > 1 then
            local line = row:CreateTexture(nil, "ARTWORK")
            line:SetPoint("TOPLEFT", 14, 0); line:SetPoint("TOPRIGHT", -14, 0); line:SetHeight(1); Paint(line, C.hairline)
        end
        local name = Text(row, "", "GameFontHighlight", C.text, 380)
        name:SetPoint("TOPLEFT", 14, -8)
        local where = Text(row, "", "GameFontHighlightSmall2", C.muted, 380)
        where:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -4)
        -- Two clicks: Forget, then Confirm.
        local forget = ActionButton(row, "Forget", 96, function()
            if armed ~= row.key then armed = row.key; Refresh(); return end
            armed = nil
            if R.modules.itemCounts then R.modules.itemCounts:Forget(row.key) end
            Refresh()
        end)
        forget:SetPoint("RIGHT", -14, 0)
        row.name, row.where, row.forget = name, where, forget
        rows[i] = row
        return row
    end
    OnRefresh(function()
        local module = R.modules.itemCounts
        local list = module and module:Characters() or {}
        for i = 1, math.max(#rows, #list) do
            local entry = list[i]
            local row = entry and GetRow(i) or rows[i]
            row.key = entry and entry.key
            row:SetShown(entry ~= nil)
            if entry then
                row.name:SetText(entry.label)
                local where = entry.bank and "Bags and bank" or "Bags; bank not seen yet"
                row.where:SetText(entry.mine and ("This character  ·  " .. where) or where)
                row.forget:SetShown(not entry.mine)
                row.forget.label:SetText(armed == entry.key and "Confirm" or "Forget")
            end
        end
        empty:SetShown(#list == 0)
        counts.y = listY + math.max(#list * ROW_H, 24)
    end)
    page:Done()
end
local function BuildQualityOfLife(content)
    local page = NewPage(content, "qualityOfLife", "Quality of Life", "Everyday conveniences. Each one is off until you choose it.")
    local function QoLRow(label, desc, key)
        local get, set = Setting("qualityOfLife", key)
        return { label = label, desc = desc, get = get, set = set }
    end
    local merchant = page:Card("Merchant", "Runs once when a merchant opens. Skipped in combat; takes effect on your next visit.")
    merchant:Rows({
        QoLRow("Sell junk", "Sells gray items using Blizzard's own junk filter.", "autoSellJunk"),
        QoLRow("Repair with your gold", "Repairs when guild funds are off or insufficient.", "autoRepairPersonal"),
        QoLRow("Prefer guild repairs", "Uses guild funds first when your allowance covers it.", "autoRepairGuild"),
    })
    merchant:Done()
    local quests = page:Card("Quests", "Hold Shift while talking to an NPC to handle that window yourself.")
    quests:Rows({
        QoLRow("Accept quests", "Accepts offered quests. Low-level and PvP quests are left to you.", "autoAcceptQuests"),
        QoLRow("Turn in quests", "Completes finished quests. Never picks between rewards or pays gold.", "autoTurnInQuests"),
    })
    quests:Done()
    local feedback = page:Card("Interface feedback")
    feedback:Rows({ QoLRow("Hide red error messages", "Silences \"Not enough mana\" style errors. Info messages stay.", "hideErrors") })
    feedback:Done()
    page:Done()
end
local function CommandRow(name, label, desc)
    local module = R.modules.graphicsCommands
    return {
        label = label, desc = desc,
        get = function() local checked = module:GetCommandState(name); return checked end,
        set = function(value) module:SelectCommand(name, value and true or false) end,
        status = function()
            local _, message, current = module:GetCommandState(name)
            return (current and ("Current " .. current .. "  ·  ") or "") .. (message or "")
        end,
    }
end
local function BuildPvP(content)
    local page = NewPage(content, "pvp", "PvP / Group",
        "Crowd control on party and raid frames: a large icon with its timer and a glow, drawn by the game itself.")
    local function PvP() return DB("pvp") end
    local function GroupOn() return PvP().groupCC == true end
    local groupGet, groupSet = Setting("pvp", "groupCC")
    local group = page:Card("Crowd control", "Stuns, fears and roots, centred on Blizzard's party and raid frames (raid style or classic style). Other addons' group frames are not covered.",
        { toggle = { get = groupGet, set = groupSet } })
    local function PvPRow(label, desc, key, status)
        local get, set = Setting("pvp", key)
        return { label = label, desc = desc, get = get, set = set, status = status }
    end
    group:Rows({
        PvPRow("Raid frames too", "Off: party frames only.", "groupRaid"),
        PvPRow("Big defensives", "A small icon on the right of the frame. Only effects of up to 16 seconds, so drinking, food and class buffs stay out.", "groupDefensives", function()
            local pvp = R.modules.pvp
            if pvp and pvp.BlizzardDefensives and pvp.BlizzardDefensives() then return "Blizzard's own are on: ours stay hidden." end
            return ""
        end),
    })
    group:Slider({ label = "Icon size", section = "pvp", key = "groupSize", min = 16, max = 40, step = 1, format = Whole })
    group:Note("If Blizzard's own debuffs are on in its Raid Frame options, a crowd control may also show there as a small debuff.")
    group:Done()

    local glow = page:Card("Glow", "Size and glow changes reach icons already on screen out of combat; the rest follow on their next crowd control.",
        { requires = GroupOn, requiresText = "Turn on Crowd control first." })
    local function GlowOn() return PvP().glow ~= "off" end
    glow:Choice({ label = "Glow", options = { { "Pulse", "pulse" }, { "Steady", "steady" }, { "Off", "off" } },
        get = function() return PvP().glow end, set = function(value) PvP().glow = value; R.ApplySection("pvp") end })
    local colors = R.AuraKit and R.AuraKit.COLORS or { { "Red", "red" } }
    glow:Choice({ label = "Crowd control colour", options = colors, enabled = GlowOn,
        get = function() return PvP().ccColor end, set = function(value) PvP().ccColor = value; R.ApplySection("pvp") end })
    glow:Choice({ label = "Defensive colour", options = colors, enabled = GlowOn,
        get = function() return PvP().defColor end, set = function(value) PvP().defColor = value; R.ApplySection("pvp") end })
    glow:Slider({ label = "Glow size", section = "pvp", key = "glowSize", min = 2, max = 10, step = 1, enabled = GlowOn,
        format = function(value) return string.format("%d px", value) end })
    glow:Slider({ label = "Glow intensity", section = "pvp", key = "glowAlpha", min = 0.2, max = 1, step = 0.05, enabled = GlowOn })
    glow:Done()

    local preview = page:Card("Preview", "Sample icons on every party or raid frame shown, each labelled. Out of combat only; it stops when combat starts.")
    local test = preview:Buttons({ { "Test", function() if R.ToggleGroupTest then R.ToggleGroupTest() end end, 160, primary = true } })[1]
    OnRefresh(function() test.label:SetText(R.GroupTesting and R.GroupTesting() and "Stop test" or "Test") end)
    preview:Note("Alone? Open Edit Mode to show the party frames.")
    preview:Done()
    page:Done()
end
local function BuildCamera(content)
    local page = NewPage(content, "camera", "Camera", "Zoom distance and comfort, saved with a backup of your original values.")
    local module = R.modules.graphicsCommands
    local function ImageRow(key, label, desc)
        return {
            label = label, desc = desc,
            get = function() local checked = module:GetImageOptionState(key); return checked end,
            set = function(value) module:SelectImageOption(key, value and true or false) end,
            status = function()
                local _, message = module:GetImageOptionState(key)
                return ((message or ""):gsub("\n", "  ·  "))
            end,
        }
    end
    local view = page:Card("Distance & comfort")
    view:Rows({
        ImageRow("maxCamera", "Maximum zoom distance", "Forever's native maximum (2.0). Does not move the camera."),
        ImageRow("cameraComfort", "Reduce camera movement", "Asks the camera to avoid unexpected swings."),
    })
    view:Done()
    local advanced = page:Card("Advanced", "Beyond the native 1.0-2.0 range. The client may clamp or reject it; rejected values are restored.")
    advanced:Rows({ CommandRow("cameraDistanceMaxZoomFactor", "Extended zoom limit (4.0)", "Lets you zoom out further than Blizzard's slider. More of the world on screen: slightly more work in busy places.\n/console cameraDistanceMaxZoomFactor 4.0") })
    advanced:Buttons({ { "Restore camera settings", function()
        module:SelectImageOption("maxCamera", false); module:SelectImageOption("cameraComfort", false)
    end, 220 } })
    advanced:Done()
    page:Done()
end
local function BuildGraphics(content)
    local page = NewPage(content, "graphics", "Graphics",
        "Base graphics only. Raid and battleground overrides keep priority. Ray tracing, render scale and anti-aliasing are never changed.", true)
    local graphics = R.modules.graphics
    local function Current() local db = DB("graphics"); return db.pending or db.preset end
    local presets = page:Card("Preset", "Three tuned starting points. Your own values are saved first, so None brings them back.")
    local specs = {}
    for _, choice in ipairs({
        { "None", "Keep your own settings", "Selecting it restores the values saved before a preset was applied." },
        { "Performance", "Performance", "For modest PCs: the costly lighting, fog and shadows go low; the world stays readable." },
        { "Balanced", "Balanced", "Recommended. Forever's new lighting and fog at the levels that cost little." },
        { "Quality", "Quality", "For strong PCs: everything high, one step below the levels that only add heat." },
    }) do
        specs[#specs + 1] = { label = choice[2], desc = choice[3], radio = true,
            get = function() return Current() == choice[1] end,
            set = function() graphics:SelectPreset(choice[1]) end }
    end
    presets:Rows(specs)
    local status = presets:Note("", C.accent)
    OnRefresh(function()
        graphics:Audit()
        local db = DB("graphics")
        status:SetText("Active: " .. db.preset .. (db.pending and ("  ·  Pending: " .. db.pending) or "")
            .. "  ·  " .. (graphics.status or "Pick a preset; your original values are kept for restore."))
    end)
    presets:Buttons({
        { "Restore previous settings", function() graphics:SelectPreset("None") end, 220 },
        { "Print settings report", function() graphics:PrintDetails() end, 200 },
    })
    presets:Done()
    -- One choice per group; "Keep your own" restores what the group found the first time.
    local display = R.modules.graphicsDisplay
    local function ChoiceCard(key, title, note, choices)
        local card = page:Card(title, note)
        local rows = {}
        for _, choice in ipairs(choices) do
            rows[#rows + 1] = { label = choice[2], desc = choice[3], radio = true,
                get = function() return (display:GetState(key)) == choice[1] end,
                set = function() display:Select(key, choice[1]) end }
        end
        card:Rows(rows)
        local line = card:Note("", C.accent)
        OnRefresh(function()
            display:Audit()
            local _, message, values = display:GetState(key)
            line:SetText("Now: " .. values .. (message and ("  ·  " .. message) or ""))
        end)
        card:Done()
    end
    ChoiceCard("fps", "Frame rate limit", "Fewer frames mean less work for the graphics card: lower temperature and fan noise. Pick your screen's refresh rate or lower; only the foreground limit is changed.", {
        { "None", "Keep your own", "Restores the limit you had before. For any other number, use the game's own slider." },
        { "60", "60 FPS", "For 60 Hz screens. Coolest and quietest; best for modest PCs." },
        { "100", "100 FPS", "For 100 Hz screens, or to give a fast card some rest." },
        { "144", "144 FPS", "For 144 Hz screens." },
        { "240", "240 FPS", "For 240 Hz screens. The most work for the graphics card." },
    })
    ChoiceCard("look", "Image look", "Contrast and brightness only; the result depends on your screen. Gamma is left alone.", {
        { "None", "Keep your own", "Restores the contrast and brightness you had before." },
        { "vivid", "Vivid", "Contrast 60, brightness 45. Deeper shadows, the new lighting stands out." },
        { "cinematic", "Cinematic", "Contrast 70, brightness 40. Darker and moodier; dark caves get harder to read." },
    })
    local commands = page:Card("Advanced commands", "Optional console values with their own backup. Each one states its load; HEAVY ones lower FPS and raise temperature.")
    local rows = {}
    local commandModule = R.modules.graphicsCommands
    rows[#rows + 1] = { label = "Ground detail density (medium)",
        desc = "More grass than the menu allows, a middle step below the full value. MODERATE extra work for the graphics card.\n/console groundEffectDensity 128",
        get = function() local checked = commandModule:GetImageOptionState("mediumGrass"); return checked end,
        set = function(value) commandModule:SelectImageOption("mediumGrass", value and true or false) end,
        status = function()
            local _, message = commandModule:GetImageOptionState("mediumGrass")
            return ((message or ""):gsub("\n", "  ·  "))
        end }
    for _, entry in ipairs(R.modules.graphicsCommands.entries) do
        if entry.name ~= "cameraDistanceMaxZoomFactor" then
            rows[#rows + 1] = CommandRow(entry.name, entry.label, entry.description .. "\n/console " .. entry.name .. " " .. entry.value)
        end
    end
    commands:Rows(rows)
    commands:Buttons({ { "Restore visual commands", function()
        for _, entry in ipairs(R.modules.graphicsCommands.entries) do
            if entry.name ~= "cameraDistanceMaxZoomFactor" then R.modules.graphicsCommands:SelectCommand(entry.name, false) end
        end
    end, 220 } })
    commands:Done()
    page:Done()
end
local function BuildProfiles(content)
    local page = NewPage(content, "profiles", "Profiles",
        "Named setups shared by all your characters. Each character remembers the one it uses.", true)
    local message
    local function Feedback(ok, text)
        if not message then return end
        message:SetText(text or ""); Tint(message, ok and C.accent or C.warn)
    end

    local current = page:Card("This character", "Graphics presets and panel preferences are shared by every profile.")
    local holder = CreateFrame("Frame", nil, current.body)
    holder:SetSize(BODY_W - PAD * 2, 44)
    local who = Text(holder, "", "GameFontHighlightSmall2", C.muted)
    who:SetPoint("TOPLEFT", 0, -2)
    local active = Text(holder, "", "GameFontNormalLarge", C.accent)
    active:SetPoint("TOPLEFT", who, "BOTTOMLEFT", 0, -6)
    current:Add(holder, 48, PAD)
    local armed
    local resetButton = current:Buttons({ { "Reset to defaults", function()
        if armed ~= "reset" then armed = "reset"; Refresh(); return end
        armed = nil
        R.ResetProfile()
        Feedback(true, "\"" .. R.ActiveProfile() .. "\" reset to default settings.")
        Refresh()
    end, 200 } })[1]
    current:Note("Reset needs a second click.")
    current:Done()
    OnRefresh(function()
        who:SetText((R.CharacterKey() or "This character") .. " uses")
        active:SetText(R.ActiveProfile())
    end)

    local create = page:Card("New profile", "Starts from your current settings and switches this character to it.")
    local line = CreateFrame("Frame", nil, create.body)
    line:SetSize(BODY_W - PAD * 2, 34)
    local box = CreateFrame("Frame", nil, line)
    box:SetSize(300, 34); box:SetPoint("LEFT")
    Skin(box, C.surface, C.border, 6)
    local edit = CreateFrame("EditBox", nil, box)
    edit:SetPoint("TOPLEFT", 12, 0); edit:SetPoint("BOTTOMRIGHT", -12, 0)
    edit:SetFontObject("GameFontHighlight"); edit:SetAutoFocus(false); edit:SetMaxLetters(24)
    local hint = Text(box, "Profile name", "GameFontHighlight", C.faint)
    hint:SetPoint("LEFT", 12, 0)
    local function UpdateHint() hint:SetShown((edit:GetText() or "") == "" and not edit:HasFocus()) end
    local function Create()
        local ok, err = R.CreateProfile(edit:GetText())
        if ok then
            Feedback(true, "Created \"" .. R.ActiveProfile() .. "\" and switched to it.")
            edit:SetText(""); edit:ClearFocus()
        else Feedback(false, err) end
        UpdateHint(); Refresh()
    end
    edit:SetScript("OnEnterPressed", Create)
    edit:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    edit:SetScript("OnEditFocusGained", function() box.edge:SetColor(C.accent); UpdateHint() end)
    edit:SetScript("OnEditFocusLost", function() box.edge:SetColor(C.border); UpdateHint() end)
    edit:SetScript("OnTextChanged", UpdateHint)
    local createButton = ActionButton(line, "Create", 120, Create, true)
    createButton:SetPoint("LEFT", box, "RIGHT", 10, 0)
    create:Add(line, 42, PAD)
    local quick = Text(create.body, "Quick start:", "GameFontHighlightSmall2", C.muted)
    quick:SetPoint("TOPLEFT", create.body, "TOPLEFT", PAD, -(create.y + 17))
    local x = PAD + 84
    for _, name in ipairs({ "DPS", "Healer", "Tank" }) do
        local button = ActionButton(create.body, name, 96, function()
            local exists
            for _, existing in ipairs(R.ProfileNames()) do if string.lower(existing) == string.lower(name) then exists = existing end end
            local ok, err
            if exists then ok, err = R.UseProfile(exists) else ok, err = R.CreateProfile(name) end
            Feedback(ok, ok and ("Now using \"" .. R.ActiveProfile() .. "\".") or err)
            Refresh()
        end)
        button:SetPoint("TOPLEFT", create.body, "TOPLEFT", x, -(create.y + 8))
        x = x + 106
    end
    create.y = create.y + 48
    message = create:Note("", C.accent)
    create:Done()

    -- Profile list: a pool of rows; the card grows with the number of profiles.
    local list = page:Card("All profiles", "Click a profile to use it on this character.")
    local rows = {}
    local listY = list.y + 4
    local ROW_H = 52
    -- Rows are built on demand: most players keep one or two profiles.
    local function GetRow(i)
        if rows[i] then return rows[i] end
        local row = CreateFrame("Button", nil, list.body)
        row:SetSize(ITEM_W, ROW_H)
        row:SetPoint("TOPLEFT", list.body, "TOPLEFT", 12, -(listY + (i - 1) * (ROW_H + 2)))
        local hover = RoundedSurface(row, 0, 6, -4); hover:SetColor(CLEAR)
        local radio = Radio(row); radio:SetPoint("LEFT", 14, 0)
        local name = Text(row, "", "GameFontHighlight", C.text, 380)
        name:SetPoint("TOPLEFT", 46, -10)
        local info = Text(row, "", "GameFontHighlightSmall2", C.muted, 380)
        info:SetPoint("TOPLEFT", name, "BOTTOMLEFT", 0, -5)
        local delete = ActionButton(row, "Delete", 96, function()
            if armed ~= row.profile then armed = row.profile; Refresh(); return end
            armed = nil
            local ok, err = R.DeleteProfile(row.profile)
            Feedback(ok, ok and ("Deleted \"" .. row.profile .. "\".") or err)
            Refresh()
        end)
        delete:SetPoint("RIGHT", -12, 0)
        row.delete = delete
        row:SetScript("OnEnter", function() hover:SetColor(C.hover); radio:SetValue(row.profile == R.ActiveProfile(), true) end)
        row:SetScript("OnLeave", function()
            local isActive = row.profile == R.ActiveProfile()
            hover:SetColor(isActive and C.selected or CLEAR); radio:SetValue(isActive, false)
        end)
        row:SetScript("OnClick", function()
            if not row.profile or row.profile == R.ActiveProfile() then return end
            local ok, err = R.UseProfile(row.profile)
            Feedback(ok, ok and ("Now using \"" .. row.profile .. "\".") or err)
            armed = nil
            Refresh()
        end)
        row.radio, row.name, row.info, row.hover = radio, name, info, hover
        rows[i] = row
        return row
    end
    OnRefresh(function()
        local names = R.ProfileNames()
        for i = 1, math.max(#rows, #names) do
            local profile = names[i]
            local row = profile and GetRow(i) or rows[i]
            row.profile = profile
            row:SetShown(profile ~= nil)
            if profile then
                local isActive = profile == R.ActiveProfile()
                local users, isDefault = R.ProfileUsers(profile)
                row.name:SetText(profile)
                local detail
                if isActive then detail = "Active on this character"
                elseif isDefault then detail = "Used by characters without a choice"
                elseif users > 0 then detail = "Used by " .. users .. (users == 1 and " character" or " characters")
                else detail = "Not used yet" end
                row.info:SetText(detail)
                Tint(row.info, isActive and C.accent or C.muted)
                row.radio:SetValue(isActive, false)
                -- The active profile keeps a soft highlight, like the selected page in the menu.
                row.hover:SetColor(isActive and C.selected or CLEAR)
                local canDelete = profile ~= "Default" and not isActive
                row.delete:SetShown(canDelete)
                if canDelete then row.delete.label:SetText(armed == profile and "Confirm" or "Delete") end
            end
        end
        resetButton.label:SetText(armed == "reset" and "Click again to reset" or "Reset to defaults")
        list.y = listY + #names * (ROW_H + 2)
    end)
    page:Done()
end
local function BuildGeneral(content)
    local page = NewPage(content, "general", "General", "Panel preferences and diagnostics.", true)
    local look = page:Card("Panel", "Smaller screens are fitted automatically; your preferred scale is kept.")
    look:Slider({ label = "Panel scale", key = "optionsScale", min = 0.70, max = 1.20, step = 0.01, changed = FitPanel, live = true })
    look:Done()
    local about = page:Card("About", "RaimkUIForever, by RaimkEU. An interface companion for World of Warcraft: Forever.")
    about:Note("Open with /ruif (or /ruf). /ruif status prints a short report to include when asking for help.")
    about:Note("Game artwork belongs to Blizzard Entertainment. Third-party notices: licenses folder.")
    about:Buttons({ { "Print diagnostics", function() R.Diagnostics() end, 180, primary = true } })
    about:Done()
    page:Done()
end

------------------------------------------------------------------------------
-- Build
------------------------------------------------------------------------------
local function CreatePanel()
    if panel then return panel end
    panel = CreateFrame("Frame", "RaimkUIForeverOptions", UIParent)
    panel:SetSize(PANEL_W, PANEL_H); panel:SetPoint("CENTER"); FitPanel()
    panel:SetFrameStrata("DIALOG"); panel:SetClampedToScreen(true)
    panel:SetMovable(true); panel:EnableMouse(true)
    Skin(panel, C.background, C.border, 14)

    local header = CreateFrame("Frame", nil, panel)
    header:SetPoint("TOPLEFT", 20, -14); header:SetPoint("TOPRIGHT", -70, -14); header:SetHeight(64)
    header:EnableMouse(true); header:RegisterForDrag("LeftButton")
    header:SetScript("OnDragStart", function() panel:StartMoving() end)
    header:SetScript("OnDragStop", function() panel:StopMovingOrSizing() end)
    local icon = header:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("LEFT", 4, 0); icon:SetSize(50, 50); icon:SetTexture(MEDIA .. "raimk-icon.tga")
    local title = Text(header, "RaimkUIForever", "GameFontNormalLarge", C.text)
    title:SetPoint("TOPLEFT", icon, "TOPRIGHT", 14, -8)
    local tagline = Text(header, "Interface companion for World of Warcraft: Forever", "GameFontHighlightSmall2", C.muted)
    tagline:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)

    local close = CreateFrame("Button", nil, panel)
    close:SetSize(34, 34); close:SetPoint("TOPRIGHT", -24, -28)
    Skin(close, C.surface, C.border, 8)
    local x = Text(close, "X", "GameFontHighlight", C.muted); x:SetPoint("CENTER"); x:SetJustifyH("CENTER")
    close:SetScript("OnClick", function() panel:Hide() end)
    close:SetScript("OnEnter", function(self) self.edge:SetColor(C.accent); x:SetTextColor(1, 1, 1, 1) end)
    close:SetScript("OnLeave", function(self) self.edge:SetColor(C.border); Tint(x, C.muted) end)

    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", 20, -90); divider:SetPoint("TOPRIGHT", -20, -90); divider:SetHeight(1); Paint(divider, C.line)

    local navigation = CreateFrame("Frame", nil, panel)
    navigation:SetPoint("TOPLEFT", 20, -104); navigation:SetSize(220, 586)
    Skin(navigation, C.surface, C.line, 10)
    local content = CreateFrame("Frame", nil, panel)
    content:SetPoint("TOPLEFT", 252, -104); content:SetSize(CONTENT_W, 586)
    Skin(content, C.surface, C.line, 10)

    local groups = {
        { "Interface", {
            { "frames", "Unit Frames", "Achievement_Character_Human_Male", BuildUnitFrames },
            { "appearance", "Dark Mode", "Spell_Shadow_Shadowform", BuildDarkMode },
            { "actionBars", "Action Bars & Auras", "Ability_Warrior_BattleShout", BuildActionBars },
            { "hud", "HUD & Minimap", "INV_Misc_Map_01", BuildHud },
            { "bags", "Bags", "INV_Misc_Bag_08", BuildBags },
        } },
        { "Gameplay", {
            { "pvp", "PvP / Group", "Ability_Rogue_KidneyShot", BuildPvP },
            { "qualityOfLife", "Quality of Life", "INV_Misc_Coin_01", BuildQualityOfLife },
            { "camera", "Camera", "INV_Misc_Spyglass_03", BuildCamera },
        } },
        { "System", {
            { "graphics", "Graphics", "Spell_Holy_MagicalSentry", BuildGraphics },
            { "profiles", "Profiles", "INV_Misc_Book_09", BuildProfiles },
            { "general", "General", "INV_Misc_Gear_01", BuildGeneral },
        } },
    }
    local y = 20
    for _, group in ipairs(groups) do
        local heading = Text(navigation, string.upper(group[1]), "GameFontNormalSmall", C.faint)
        heading:SetPoint("TOPLEFT", 22, -y)
        y = y + 20
        for _, entry in ipairs(group[2]) do
            local button = NavButton(navigation, entry[1], entry[2], entry[3])
            button:SetPoint("TOPLEFT", 12, -y)
            y = y + 38 -- 11 pages since 1.6.0 (Bags): 38 keeps the list clear of the hint below
            entry[4](content)
            -- The page header shows the same icon as its menu entry.
            if pages[entry[1]] then SetIcon(pages[entry[1]].icon, entry[3]) end
        end
        y = y + 14
    end
    local hint = Text(navigation, "/ruif opens this panel.\n/ruif status prints diagnostics.", "GameFontHighlightSmall", C.faint, 180)
    hint:SetPoint("BOTTOMLEFT", 22, 20)

    local footerLine = panel:CreateTexture(nil, "ARTWORK")
    footerLine:SetPoint("BOTTOMLEFT", 20, 44); footerLine:SetPoint("BOTTOMRIGHT", -20, 44); footerLine:SetHeight(1); Paint(footerLine, C.line)
    footerStatus = Text(panel, "", "GameFontHighlightSmall2", C.muted)
    footerStatus:SetPoint("BOTTOMLEFT", 26, 18)
    local keys = Text(panel, "Drag the header to move  ·  Esc to close", "GameFontHighlightSmall2", C.faint)
    keys:SetPoint("BOTTOMRIGHT", -26, 18); keys:SetJustifyH("RIGHT")

    -- Module hooks: graphics modules call these after asynchronous changes.
    R.RefreshGraphicsOptions = function() if panel:IsShown() then Refresh() end end
    R.RefreshGraphicsCommands = function() end -- covered by the full refresh above
    R.RefreshOptions = R.RefreshGraphicsOptions
    OnRefresh(function() R.modules.graphicsCommands:Audit() end)

    panel:SetScript("OnShow", function()
        FitPanel(); UpdateFooter(); Refresh()
        local current = pages[R.GetDB().optionsPage or "frames"]
        if current then UpdateScrollbar(current) end
    end)
    for _, event in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
        panel:RegisterEvent(event)
    end
    pcall(panel.RegisterEvent, panel, "ADDON_RESTRICTION_STATE_CHANGED") -- as in Core.lua
    local function Update() if panel:IsShown() then UpdateFooter(); Refresh() end end
    panel:SetScript("OnEvent", function(_, event)
        if event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then FitPanel(); Update()
        -- The game locks the interface just after the event that starts a fight: look one frame later.
        elseif panel:IsShown() then C_Timer.After(0, Update) end
    end)
    -- Esc closes the panel. Guarded: a missing table must not break panel creation.
    if type(UISpecialFrames) == "table" then table.insert(UISpecialFrames, "RaimkUIForeverOptions") end
    ShowPage(type(R.GetDB().optionsPage) == "string" and R.GetDB().optionsPage or "frames")
    panel:Hide()
    return panel
end
function R.OpenOptions()
    local options = CreatePanel()
    if options:IsShown() then options:Hide() else options:Show() end
end
