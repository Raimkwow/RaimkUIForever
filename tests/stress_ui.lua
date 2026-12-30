-- A fuller game interface for test_stress.lua, on top of mockwow.lua: every frame the addon looks
-- for, each Blizzard object with a second copy ("shadow") that only Blizzard's own calls change, so
-- the test can tell exactly what the addon left behind. In combat any protected call on a protected
-- frame, or on a frame one hangs from, is refused and written down, as the game does.
return function(M)
    local UI = { objects = {}, addonFrames = {}, blocked = {}, forbidden = {}, owned = {}, time = 1000 }
    local Methods, random = M.Methods, math.random
    local unpack = unpack

    ---------------------------------------------------------------- who is running
    -- M.blizz: Blizzard's code runs. M.tainted: Blizzard's code, but called by the addon.
    function UI.Native(fn)
        return function(...)
            local blizz, tainted = M.blizz, M.tainted
            if not blizz then M.tainted = true end
            M.blizz = true
            local r = { n = select("#", ...), pcall(fn, ...) }
            M.blizz, M.tainted = blizz, tainted
            if not r[1] then error(r[2], 0) end
            return unpack(r, 2, 10)
        end
    end
    local Native = UI.Native
    function UI.AsAddon(fn, ...)
        local blizz, tainted = M.blizz, M.tainted
        M.blizz, M.tainted = false, false
        local r = { pcall(fn, ...) }
        M.blizz, M.tainted = blizz, tainted
        if not r[1] then error(r[2], 0) end
        return unpack(r, 2, 10)
    end
    local function Where()
        for level = 3, 30 do
            local info = debug.getinfo(level, "Sl")
            if not info then return "?" end
            local file = info.source:match("([%w_]+%.lua)$")
            if file and file ~= "stress_ui.lua" and file ~= "mockwow.lua" and file ~= "Compat.lua" and file ~= "Layout.lua" and file ~= "instrument.lua" then
                return file .. ":" .. info.currentline
            end
        end
        return "?"
    end

    ---------------------------------------------------------------- protected frames
    local explicit, version, cacheVersion, implicit = {}, 0, -1, {}
    local function IsFrame(o) return type(o) == "table" and (o._kind == "Frame" or o._kind == "StatusBar" or o._kind == "Button") end
    local function Protected(o)
        if cacheVersion ~= version then
            cacheVersion, implicit = version, {}
            local function Mark(f)
                if not IsFrame(f) or implicit[f] then return end
                implicit[f] = true
                Mark(f._parent)
                for _, p in ipairs(f._points) do Mark(p[2]) end
            end
            for _, f in ipairs(explicit) do Mark(f) end
        end
        return implicit[o] == true
    end
    UI.Protected = Protected
    local function Guard(o, name)
        if not M.combat or (M.blizz and not M.tainted) or not IsFrame(o) or not Protected(o) then return end
        local key = tostring(o._name) .. ":" .. name .. " from " .. Where()
        UI.blocked[key] = (UI.blocked[key] or 0) + 1
        error("ADDON_ACTION_BLOCKED: " .. key, 0)
    end
    function Methods.IsProtected(o) return Protected(o), o._protected == true end

    ---------------------------------------------------------------- more widget methods
    local function Noop() end
    local function Visible(o)
        while o do
            if not o._shown then return false end
            o = o._parent
        end
        return true
    end
    local function Run(o, script, ...)
        local fn = o._scripts and o._scripts[script]
        if fn then return fn(o, ...) end
    end
    UI.Run = Run
    local function SetShown(o, shown)
        shown = shown and true or false
        if o._shown == shown then return end
        local parentVisible = not o._parent or Visible(o._parent)
        o._shown = shown
        if not parentVisible or not IsFrame(o) then return end
        local function Tell(f)
            Run(f, shown and "OnShow" or "OnHide")
            for _, child in ipairs({ unpack(f._children) }) do if child._shown then Tell(child) end end
        end
        Tell(o)
    end
    function Methods.Show(o) SetShown(o, true) end
    function Methods.Hide(o) SetShown(o, false) end
    function Methods.SetShown(o, s) SetShown(o, s) end
    local rawIsShown = function(o) return o._shown end
    -- Only Blizzard's frames hide their state; the addon's own frames never touched a hidden value.
    Methods.IsShown = function(o) if M.secretAll and o._shadow then return M.SECRET end return rawIsShown(o) end
    Methods.IsVisible = function(o) if M.secretAll and o._shadow then return M.SECRET end return Visible(o) end
    function Methods.GetNumChildren(o) return #o._children end
    function Methods.GetNumRegions(o) return #o._regions end
    function Methods.GetID(o) return o._id or 0 end
    function Methods.SetID(o, id) o._id = id end
    function Methods.GetFrameLevel(o) return o._level or 1 end
    function Methods.SetFrameLevel(o, l) assert(type(l) == "number", "SetFrameLevel needs a number"); o._level = l end
    function Methods.SetParent(o, p)
        for i, child in ipairs(o._parent and o._parent._children or {}) do
            if child == o then table.remove(o._parent._children, i); break end
        end
        o._parent = p
        if p then table.insert(p._children, o) end
    end
    function Methods.GetAttribute(o, key) return o._attributes and o._attributes[key] end
    function Methods.SetAttribute(o, key, value) o._attributes = o._attributes or {}; o._attributes[key] = value end
    function Methods.GetBagID(o) return o._attributes and o._attributes.bagid end
    function Methods.GetFont(o) if M.secretAll and o._shadow then return M.SECRET end
        local f = o._fontSpec or { "Fonts\\FRIZQT__.TTF", 11, "" }; return f[1], f[2], f[3] end
    function Methods.SetFont(o, file, size, flags) assert(type(file) == "string" and type(size) == "number", "SetFont"); o._fontSpec = { file, size, flags or "" }; return true end
    function Methods.GetStringHeight() return 0 end
    function Methods.GetStringWidth(o) return type(o._text) == "string" and #o._text * 6 or 0 end
    function Methods.IsMouseOver(o) return UI.mouseOver == o end
    function Methods.GetCenter(o) if M.secretGeometry and M.combat or M.secretAll then return M.SECRET, M.SECRET end
        return (tonumber(tostring(o._name):match("(%d+)$")) or 0) * 40, 100 end
    function Methods.GetLeft(o) return 10 end
    function Methods.GetTop(o) return 10 end
    function Methods.HasFocus(o) return UI.focus == o end
    function Methods.SetFocus(o) if UI.focus ~= o then UI.focus = o; Run(o, "OnEditFocusGained") end end
    function Methods.ClearFocus(o) if UI.focus == o then UI.focus = nil; Run(o, "OnEditFocusLost") end end
    function Methods.IsOwned(o, owner) return o._owner == owner end
    function Methods.SetOwner(o, owner) o._owner = owner end
    function Methods.IsEventRegistered(o, e) return M.events[e] ~= nil and M.events[e][o] ~= nil end
    function Methods.RegisterEvent(o, e) assert(type(e) == "string"); M.events[e] = M.events[e] or {}; M.events[e][o] = true end
    function Methods.RegisterUnitEvent(o, e, ...) assert(type(e) == "string"); M.events[e] = M.events[e] or {}
        local units = {}; for _, u in ipairs({ ... }) do units[u] = true end; M.events[e][o] = units end
    function Methods.UnregisterAllEvents(o) for _, list in pairs(M.events) do list[o] = nil end end
    function Methods.SetMinMaxValues(o, lo, hi) o._min, o._max = lo, hi end
    function Methods.GetMinMaxValues(o) return o._min or 0, o._max or 1 end
    function Methods.SetValueStep(o, step) o._step = step end
    function Methods.GetValue(o) return o._value end
    function Methods.SetValue(o, v)
        if v == M.SECRET or o._min == M.SECRET or o._max == M.SECRET then o._value = v; return end -- the game draws it
        assert(type(v) == "number" and v == v, "SetValue needs a number")
        if o._widget == "Slider" then
            v = math.max(o._min or 0, math.min(o._max or 1, v))
            if o._step and o._step > 0 then v = (o._min or 0) + math.floor((v - (o._min or 0)) / o._step + 0.5) * o._step end
            if o._value ~= v then o._value = v; Run(o, "OnValueChanged", v, true) end
            return
        end
        o._value = v
        if o._fillTex then
            local f = (v - (o._min or 0)) / math.max((o._max or 1) - (o._min or 0), 1)
            o._fillTex._uv, o._fillTex._w = { 0, 0, 0, 1, f, 0, f, 1 }, (o._w or 0) * f
        end
    end
    function Methods.SetText(o, t) o._text = t; if o._widget == "EditBox" then Run(o, "OnTextChanged", false) end end
    function Methods.SetPortraitToAsset() end
    function Methods.SetTitle() end
    function Methods.SetScale(o, s) assert(s == M.SECRET or type(s) == "number" and s > 0 and s == s, "SetScale needs a size above 0"); o._scale = s end
    function Methods.SetAlpha(o, a) assert(a == M.SECRET or type(a) == "number" and a == a, "SetAlpha needs a number"); o._alpha = a end
    function Methods.SetCooldown(o, s, d) o._cooldown = { s, d } end
    function Methods.SetCooldownFromDurationObject(o, d) o._cooldown = d end
    function Methods.StartMoving(o) Guard(o, "StartMoving"); o._moving = true end
    function Methods.StopMovingOrSizing(o) if o._moving then o._moving = nil
        o._points = { { "CENTER", nil, "CENTER", random(-400, 400) + 0.4, random(-300, 300) + 0.6 } } end end
    local basePoint = Methods.SetPoint
    local POINTS = { TOPLEFT = true, TOP = true, TOPRIGHT = true, LEFT = true, CENTER = true, RIGHT = true, BOTTOMLEFT = true, BOTTOM = true, BOTTOMRIGHT = true }
    function Methods.SetPoint(o, point, rel, relPoint, x, y)
        assert(POINTS[point], "SetPoint: unknown point " .. tostring(point))
        if type(rel) == "string" and not POINTS[rel] then rel = _G[rel] end
        if type(rel) == "table" then
            assert(rel ~= o, "SetPoint: anchored to itself")
            assert(relPoint == nil or POINTS[relPoint], "SetPoint: unknown relative point " .. tostring(relPoint))
            -- The game refuses a circle of anchors.
            local seen = {}
            local function Circle(f) if f == o then return true end
                if type(f) ~= "table" or seen[f] then return false end
                seen[f] = true
                for _, p in ipairs(f._points or {}) do if Circle(p[2]) then return true end end
                return false end
            assert(not Circle(rel), "SetPoint: " .. tostring(o._name) .. " would depend on itself")
        end
        return basePoint(o, point, rel, relPoint, x, y)
    end
    for _, name in ipairs({ "SetNormalTexture", "SetPushedTexture", "SetHighlightTexture", "SetNormalAtlas", "SetPushedAtlas" }) do Methods[name] = Noop end
    function Methods.CreateAnimationGroup()
        local g = {}
        function g:SetLooping() end
        function g:CreateAnimation() return setmetatable({}, { __index = function() return Noop end }) end
        function g:Play() self.playing = true end
        function g:Stop() self.playing = false end
        function g:IsPlaying() return self.playing == true end
        return g
    end

    -- SetAtlas also replaces the crop: the atlas brings its own corner coordinates.
    local baseAtlas = Methods.SetAtlas
    function Methods.SetAtlas(o, atlas, useSize) o._uv = nil; return baseAtlas(o, atlas, useSize) end

    ---------------------------------------------------------------- shadows and guards
    local STATE = { "ClearAllPoints", "SetPoint", "SetAllPoints", "SetWidth", "SetHeight", "SetSize", "SetAtlas", "SetTexture", "SetColorTexture",
        "SetTexCoord", "SetVertexColor", "SetDesaturation", "SetDesaturated", "SetAlpha", "SetShown", "SetFillStyle", "SetJustifyH",
        "SetText", "SetFontObject", "SetFont", "AddMaskTexture", "RemoveMaskTexture", "SetScale", "SetBlendMode", "EnableMouse", "SetWordWrap", "SetShadowOffset", "SetShadowColor", "SetDrawLayer",
        "SetStatusBarDesaturation" }
    UI.FIELDS = { "_points", "_w", "_h", "_atlas", "_file", "_colour", "_uv", "_color", "_desat", "_alpha", "_fill", "_justify", "_text",
        "_font", "_fontSpec", "_masks", "_scale", "_blend", "_mouse", "_wrap", "_shadowColour", "_layer", "_sub", "_shown", "_sbDesat" }
    -- RAIMK_TRACE=<name>: every change to objects of that name, who made it and from where.
    UI.trace, UI.traceLog = os.getenv("RAIMK_TRACE"), {}
    local function Trace(o, name, ...)
        local parts = {}
        for i = 1, select("#", ...) do local v = select(i, ...); parts[i] = type(v) == "table" and tostring(v._name) or tostring(v) end
        UI.traceLog[#UI.traceLog + 1] = string.format("%s:%s(%s) %s %s", tostring(o._name), name, table.concat(parts, ","), M.blizz and (M.tainted and "blizz-called-by-addon" or "blizz") or "addon", Where())
    end
    for _, name in ipairs(STATE) do
        local original = Methods[name]
        Methods[name] = function(o, ...)
            if UI.trace and o._name == UI.trace then Trace(o, name, ...) end
            if M.blizz and o._shadow then original(o._shadow, ...) end
            return original(o, ...)
        end
    end
    function Methods.Show(o) return Methods.SetShown(o, true) end
    function Methods.Hide(o) return Methods.SetShown(o, false) end
    for _, name in ipairs({ "SetPoint", "ClearAllPoints", "SetAllPoints", "SetWidth", "SetHeight", "SetSize", "SetScale", "SetParent", "Show", "Hide",
        "SetShown", "SetAttribute", "EnableMouse", "SetFrameLevel", "SetFrameStrata", "SetHitRectInsets", "SetID", "EnableKeyboard", "SetToplevel",
        "Raise", "Lower", "SetMouseClickEnabled", "SetMouseMotionEnabled", "SetPropagateMouseClicks", "RegisterForClicks", "SetMovable", "SetClampedToScreen" }) do
        local original = Methods[name] or Noop
        Methods[name] = function(o, ...)
            Guard(o, name)
            if name == "SetPoint" or name == "ClearAllPoints" or name == "SetAllPoints" or name == "SetParent" then version = version + 1 end
            return original(o, ...)
        end
    end
    function Methods.SetScript(o, script, fn)
        if o._shadow and not M.blizz then UI.forbidden["SetScript on " .. o._name .. " from " .. Where()] = true end
        o._scripts[script] = fn and function(...) return UI.AsAddon(fn, ...) end or nil
    end
    function Methods.HookScript(o, script, fn)
        local old = o._scripts[script]
        o._scripts[script] = function(...) if old then old(...) end; UI.AsAddon(fn, ...) end
    end

    ---------------------------------------------------------------- globals with more behaviour
    local baseNew = M.New
    function M.New(kind, name, parent, opts)
        local o = baseNew(kind, name, parent, opts)
        if o._protected then explicit[#explicit + 1] = o; version = version + 1 end
        return o
    end
    local CREATED = { Frame = "Frame", Button = "Button", StatusBar = "StatusBar" }
    _G.CreateFrame = function(kind, name, parent, template)
        assert(type(kind) == "string", "CreateFrame needs a kind")
        if kind == "AuraContainer" then assert(parent == UIParent, "containers are created on UIParent") end
        local secure = type(template) == "string" and template:find("Secure") ~= nil
        local f = M.New(CREATED[kind] or (kind == "ItemButton" and "Button") or "Frame", name, parent, { protected = secure })
        f._widget, f._template, f._addon = kind, template, true
        if name then _G[name] = f end
        if template == "ContainerFrameItemButtonTemplate" then
            f.icon = M.New("Texture", name .. "IconTexture", f); f.IconBorder = M.New("Texture", name .. "IconBorder", f)
        end
        if kind == "StatusBar" then f._fillTex = M.New("Texture", "Fill", f) end
        if kind == "AuraContainer" then
            f._groups, f._units = {}, {}
            function f:AddAuraGroup(key, filter, opts)
                local button = _G.CreateFrame("Button", nil, self)
                function button:SetIcon(t) self._icon = t end
                function button:SetDurationCooldown(cd) self._cd = cd end
                self._groups[key] = { filter = filter, opts = opts, button = button }
                opts.initializeFrame(button)
            end
            function f:SetAuraGroupLayout() end
            function f:SetUnit(unit) self._unit = unit end
            function f:SetEnabled() end
        end
        UI.addonFrames[#UI.addonFrames + 1] = f
        return f
    end
    _G.hooksecurefunc = function(a, b, c)
        local t, name, fn = a, b, c
        if type(a) == "string" then t, name, fn = _G, a, b end
        local original = t[name]
        if type(original) ~= "function" then error("hooksecurefunc: no function " .. tostring(name)) end
        assert(type(fn) == "function", "hooksecurefunc needs a function")
        rawset(t, name, function(...)
            local r = { original(...) }
            UI.AsAddon(fn, ...)
            return unpack(r, 1, 10)
        end)
    end
    -- Delivered to a copy of the list: a handler may register or release events while it runs.
    function M.Fire(event, ...)
        local list = {}
        for frame, units in pairs(M.events[event] or {}) do list[#list + 1] = { frame, units } end
        local first = ...
        for _, entry in ipairs(list) do
            local frame, units = entry[1], entry[2]
            if M.events[event][frame] and (units == true or units[first]) then
                local fn = frame._scripts.OnEvent
                if fn then UI.Try("event " .. event, UI.AsAddon, fn, frame, event, ...) end
            end
        end
    end
    local tickers = {}
    UI.tickers = tickers
    _G.C_Timer = {
        After = function(delay, fn) assert(type(delay) == "number" and type(fn) == "function"); table.insert(M.timers, fn) end,
        NewTicker = function(_, fn) local t = { fn = fn }; tickers[t] = true
            function t:Cancel() tickers[self] = nil end; return t end,
        NewTimer = function(_, fn) local t = {}; function t:Cancel() self.off = true end
            table.insert(M.timers, function() if not t.off then fn(t) end end); return t end,
    }
    function M.Flush()
        for _ = 1, 40 do
            local list = M.timers; M.timers = {}
            if #list == 0 then return end
            UI.time = UI.time + 0.3 -- a timer means time goes by
            for _, fn in ipairs(list) do UI.Try("timer", UI.AsAddon, fn) end
        end
        local from = {}
        for _, fn in ipairs(M.timers) do local i = debug.getinfo(fn, "S"); from[#from + 1] = tostring(i.short_src):match("[^/\\]+$") .. ":" .. i.linedefined end
        M.timers = {}
        UI.Fail("timers never settle: " .. table.concat(from, ", "))
    end

    ---------------------------------------------------------------- building Blizzard's interface
    local function Copy(v) if type(v) ~= "table" or v._kind then return v end
        local t = {}; for k, x in pairs(v) do t[k] = Copy(x) end; return t end
    local Register
    local function Shadow(o)
        local s = setmetatable({}, getmetatable(o))
        for k, v in pairs(o) do if type(k) == "string" and k:sub(1, 1) == "_" then rawset(s, k, Copy(v)) end end
        s._children, s._regions, s._scripts, s._shadow = {}, {}, {}, nil
        rawset(s, "_kind", "Shadow") -- never a frame: no scripts, no guards
        return s
    end
    function Register(o)
        if UI.owned[o] or type(o) ~= "table" or not o._kind then return end
        UI.owned[o] = true
        UI.objects[#UI.objects + 1] = o
        for _, r in ipairs(o._regions) do Register(r) end
        for _, c in ipairs(o._children) do Register(c) end
    end
    local roots = {}
    local function Root(kind, name, opts)
        local o = M.New(kind, name, _G.UIParent, opts)
        _G[name] = o; roots[#roots + 1] = o
        return o
    end
    local function Tex(parent, name, atlas, extra)
        local t = M.New("Texture", name, parent, { atlas = atlas })
        for k, v in pairs(extra or {}) do rawset(t, k, v) end
        return t
    end
    local function Str(parent, name, text) local f = M.New("FontString", name, parent); f._text = text; return f end
    local function Link(id) return "|cffffffff|Hitem:" .. id .. "::::|h[Item " .. id .. "]|h|r" end

    function UI.Build(world)
        M.blizz = true
        _G.GetTime = function() return UI.time end
        _G.UIParent = M.New("Frame", "UIParent", nil, { w = 1920, h = 1080 }); roots[#roots + 1] = _G.UIParent
        _G.GameTooltip = Root("Frame", "GameTooltip"); _G.GameTooltip._shown = false
        _G.UISpecialFrames = {}
        _G.RANGE_INDICATOR = "●"
        _G.STANDARD_TEXT_FONT = "Fonts\\FRIZQT__.TTF"
        _G.GameNormalNumberFont = M.New("Font", "GameNormalNumberFont"); _G.WhiteLargeNumberFont = M.New("Font", "WhiteLargeNumberFont")

        -- Action bars.
        local COMMAND = { MainActionBar = "ACTIONBUTTON" }
        local function Bar(name, n)
            local bar = Root("Frame", name, { protected = true, w = 500, h = 45 })
            bar.actionButtons, bar.numButtonsShowable = {}, n
            local border = Tex(bar, name .. "BorderArt", "UI-HUD-ActionBar-Frame"); bar.BorderArt = border
            for i = 1, n do
                local b = M.New("Button", name .. "Button" .. i, bar, { protected = true, w = 45, h = 45 })
                b:SetPoint("TOPLEFT", bar, "TOPLEFT", (i - 1) * 47, 0)
                b.icon = Tex(b, b._name .. "Icon"); b.icon._file = 1000 + i
                b.IconMask = M.New("MaskTexture", b._name .. "IconMask", b); b.icon:AddMaskTexture(b.IconMask)
                b.NormalTexture = Tex(b, b._name .. "NormalTexture", "UI-HUD-ActionBar-IconFrame")
                b.SlotArt = Tex(b, b._name .. "SlotArt", "ui-hud-actionbar-iconframe-slot")
                b.SlotBackground = Tex(b, b._name .. "SlotBackground", "UI-HUD-ActionBar-IconFrame-Background")
                b.HotKey = Str(b, b._name .. "HotKey", tostring(i)); b.Name = Str(b, b._name .. "Name", "Macro")
                b.commandName = COMMAND[name] and COMMAND[name] .. i or nil
                b.action = i
                b.UpdateUsable = Native(function(self) local c = UI.Pick({ { 1, 1, 1 }, { 0.5, 0.5, 1 }, { 0.4, 0.4, 0.4 } }); self.icon:SetVertexColor(c[1], c[2], c[3]) end)
                bar.actionButtons[i] = b
            end
            return bar
        end
        UI.bars = {}
        for _, name in ipairs({ "MainActionBar", "MultiBarBottomLeft", "MultiBarBottomRight", "MultiBarRight", "MultiBarLeft", "MultiBar5", "MultiBar6", "MultiBar7" }) do
            UI.bars[#UI.bars + 1] = Bar(name, 12)
        end
        for _, name in ipairs({ "PetActionBar", "StanceBar", "PossessActionBar" }) do UI.bars[#UI.bars + 1] = Bar(name, 10) end
        _G.OverrideActionBar = Root("Frame", "OverrideActionBar", { protected = true }); _G.OverrideActionBar._shown = false
        _G.ActionButton_UpdateRangeIndicator = Native(function(self, checks, inRange)
            if self.HotKey then local c = (checks and not inRange) and { 1, 0.1, 0.1 } or { 0.6, 0.6, 0.6 }; self.HotKey:SetVertexColor(c[1], c[2], c[3]) end
        end)

        -- Bag bar and micro menu.
        local bags = Root("Frame", "BagsBar", { w = 260, h = 45 })
        bags.BorderArt = Tex(bags, "BagsBorder", "UI-HUD-ActionBar-Frame")
        Tex(bags, "BagsSlotBackground", "UI-HUD-ActionBar-IconFrame-Background")
        local buttons, dividers = {}, {}
        for i = 1, 5 do
            local b = M.New("Button", i == 1 and "MainMenuBarBackpackButton" or ("CharacterBag" .. (i - 2) .. "Slot"), bags, { w = 45, h = 45 })
            _G[b._name] = b
            b._mouse = true
            b.icon = Tex(b, b._name .. "Icon"); b.SquareMask = M.New("MaskTexture", b._name .. "SquareMask", b); b.icon:AddMaskTexture(b.SquareMask)
            b.NormalTexture = Tex(b, b._name .. "Frame", "ui-hud-actionbar-iconframe-bags")
            buttons[i] = b
            if i > 1 then dividers[#dividers + 1] = M.New("Frame", "BagsDivider" .. i, bags); Tex(dividers[#dividers], "BagsDividerArt" .. i, "ui-hud-actionbar-frame-divider") end
        end
        bags.IsHorizontal = function() return UI.bagsHorizontal ~= false end
        bags.IsDirectionLeft = function() return true end
        bags.IsDirectionUp = function() return false end
        bags.GetBagButtonAnchorPoints = function() return "RIGHT", "LEFT", -5, 0 end
        bags.HorizontalDividersPool = { EnumerateActive = function() return pairs((function() local t = {}; for _, d in ipairs(dividers) do t[d] = true end; return t end)()) end }
        bags.UpdateDividers = Native(function() for _, d in ipairs(dividers) do d:SetShown(true) end end)
        bags.Layout = Native(function(self)
            for i, b in ipairs(buttons) do
                b:ClearAllPoints()
                if i == 1 then b:SetPoint("RIGHT", self, "RIGHT", 0, 0) else b:SetPoint("RIGHT", buttons[i - 1], "LEFT", -5, 0) end
            end
            self:SetSize(260, 45)
            self:UpdateDividers()
        end)
        bags:Layout()
        _G.MainMenuBarBagManager = { allBagButtons = buttons }
        UI.bagButtons = buttons
        local micro = Root("Frame", "MicroMenu", { w = 300, h = 40 })
        for i = 1, 10 do
            local b = M.New("Button", "MicroButton" .. i, micro, { w = 30, h = 40 }); b._mouse = true
            Tex(b, "MicroButtonBg" .. i, "UI-HUD-MicroMenu-ButtonBG-Up"); Tex(b, "MicroButtonBgDown" .. i, "UI-HUD-MicroMenu-ButtonBG-Down")
        end

        -- Minimap, tracker, panels, chat.
        local cluster = Root("Frame", "MinimapCluster")
        cluster.ZoneTextButton = M.New("Button", "MinimapZoneTextButton", cluster); cluster.ZoneTextButton._mouse = true
        _G.Minimap = M.New("Frame", "Minimap", cluster)
        _G.MinimapBackdrop = M.New("Frame", "MinimapBackdrop", _G.Minimap)
        _G.MinimapCompassTexture = Tex(_G.MinimapBackdrop, "MinimapCompassTexture", "ui-hud-minimap-frame")
        _G.MinimapCompassTextureUnderlay = Tex(_G.MinimapBackdrop, "MinimapCompassTextureUnderlay", "ui-hud-minimap-frame-underlay")
        local tracker = Root("Frame", "ObjectiveTrackerFrame"); Tex(tracker, "TrackerHeader", "UI-QuestTracker-Primary-Objective-Header")
        _G.EditModeManagerFrame = Root("Frame", "EditModeManagerFrame"); _G.EditModeManagerFrame._shown = false
        UI.panels = {}
        for _, name in ipairs({ "CharacterFrame", "PlayerSpellsFrame", "QuestFrame", "GossipFrame", "MerchantFrame", "ClassTrainerFrame", "FriendsFrame", "GameMenuFrame" }) do
            local p = Root("Frame", name); p._shown = false; UI.panels[#UI.panels + 1] = p
            for _, atlas in ipairs({ "UI-Frame-Metal-CornerTopLeft", "_UI-Frame-Metal-EdgeTop", "!UI-Frame-Metal-EdgeLeft" }) do Tex(p, name .. atlas, atlas) end
        end
        _G.CharacterFrame.RefreshDisplay = Native(function(self) Tex(self, "CharacterLate", "_UI-Frame-Metal-EdgeBottom") end)
        _G.CharacterStatsPaneScrollBox = Root("Frame", "CharacterStatsPaneScrollBox")
        _G.CharacterStatsPaneScrollBox.ScrollBox = M.New("Frame", "CharacterStatsPaneScrollBoxScrollBox", _G.CharacterStatsPaneScrollBox)
        _G.CharacterStatsPaneScrollBox.ScrollBox.OnViewInitializedFrame = Native(function() end)
        for i = 1, 3 do Root("Frame", "ChatFrame" .. i); local tab = Root("Button", "ChatFrame" .. i .. "Tab"); Tex(tab, "ChatTab" .. i, "chatframe-tab-left") end
        local errors = Root("Frame", "UIErrorsFrame"); errors:RegisterEvent("UI_ERROR_MESSAGE")

        -- Unit frames.
        M.BuildTargetFrame("TargetFrame"); M.BuildTargetFrame("FocusFrame")
        M.blizz = true
        M.BuildSmallFrame("TargetFrameToT"); M.BuildSmallFrame("FocusFrameToT"); M.BuildPetFrame()
        for _, name in ipairs({ "TargetFrame", "FocusFrame", "TargetFrameToT", "FocusFrameToT", "PetFrame" }) do
            local f = _G[name]; f._parent = _G.UIParent; table.insert(_G.UIParent._children, f); roots[#roots + 1] = f
        end
        for _, name in ipairs({ "TargetFrame", "FocusFrame" }) do
            local f = _G[name]
            -- TargetFrame_CheckFaction paints the name strip on every target change.
            f.CheckFaction = function(self)
                local c = ({ [2] = { 1, 0, 0 }, [4] = { 1, 1, 0 }, [5] = { 0, 1, 0 } })[M.reaction or 4] or { 0, 0, 1 }
                self.TargetFrameContent.TargetFrameContentMain.ReputationColor:SetVertexColor(c[1], c[2], c[3])
            end
            for _, method in ipairs({ "UpdateHealthBarVisuals", "CheckClassification", "CheckFaction" }) do
                local fn = f[method]
                f[method] = Native(function(...) fn(...); M.blizz = true end)
            end
            f:CheckFaction()
        end
        -- Camelot/TargetFrame.lua, TargetFrameMixin:OnLoad (run by the focus too): the glow hangs
        -- from TargetFrame.TargetFrameContainer for both frames.
        local glow = _G.FocusFrame.TargetFrameContainer.Flash
        glow:ClearAllPoints(); glow:SetPoint("CENTER", _G.TargetFrame.TargetFrameContainer, "CENTER", -1, 1)
        -- Same OnLoad: the mana bar's numbers (ManaBarText CENTER 0,0, LeftText LEFT 6,0, RightText RIGHT -7,0),
        -- the name centred and 117 wide; then the first CheckClassification (wings hidden for a normal unit).
        for _, name in ipairs({ "TargetFrame", "FocusFrame" }) do
            local main = _G[name].TargetFrameContent.TargetFrameContentMain
            main.Name:SetWidth(117); main.Name:SetJustifyH("CENTER")
            _G[name]:CheckClassification(); M.blizz = true
            local mana = main.ManaBar
            mana.LeftText:ClearAllPoints(); mana.LeftText:SetPoint("LEFT", mana, "LEFT", 6, 0)
            mana.RightText:ClearAllPoints(); mana.RightText:SetPoint("RIGHT", mana, "RIGHT", -7, 0)
        end
        local pf = Root("Button", "PlayerFrame", { protected = true, w = 232, h = 100 }); pf.unit = "player"
        local pc = M.New("Frame", "PlayerFrameContainer", pf, { protected = true }); pf.PlayerFrameContainer = pc
        pc.FrameTexture = Tex(pc, "PlayerFrameTexture", "UI-HUD-UnitFrame-Player-PortraitOn"); pc.FrameTexture:SetPoint("TOPLEFT", pc, "TOPLEFT", 19, -14)
        pc.FrameFlash = Tex(pc, "PlayerFrameFlash", "UI-HUD-UnitFrame-Player-PortraitOn-InCombat"); pc.FrameFlash:SetPoint("CENTER", pc, "CENTER", -1, 0)
        pc.VehicleFrameTexture = Tex(pc, "PlayerFrameVehicleTexture", "UI-HUD-UnitFrame-Player-PortraitOn-Vehicle"); pc.VehicleFrameTexture._shown = false
        pc.PlayerPortrait = Tex(pc, "PlayerPortrait"); pc.PlayerPortrait:SetSize(60, 60); pc.PlayerPortrait:SetPoint("TOPLEFT", pc, "TOPLEFT", 24, -19)
        pc.PlayerPortraitMask = M.New("MaskTexture", "PlayerPortraitMask", pc, { atlas = "UI-HUD-UnitFrame-Player-Portrait-Mask" }); pc.PlayerPortraitMask:SetPoint("TOPLEFT", pc, "TOPLEFT", 24, -19)
        local content = M.New("Frame", "PlayerFrameContent", pf, { protected = true }); pf.PlayerFrameContent = content
        local main = M.New("Frame", "PlayerFrameContentMain", content, { protected = true }); content.PlayerFrameContentMain = main
        local contextual = M.New("Frame", "PlayerFrameContentContextual", content); content.PlayerFrameContentContextual = contextual
        main.StatusTexture = Tex(main, "PlayerStatusTexture", "UI-HUD-UnitFrame-Player-PortraitOn-Status")
        main.HitIndicator = M.New("Frame", "PlayerHitIndicator", main)
        local hbc = M.New("Frame", "PlayerHealthBarsContainer", main, { protected = true }); main.HealthBarsContainer = hbc
        local hb = M.New("StatusBar", "PlayerHealthBar", hbc, { protected = true }); hbc.HealthBar = hb
        hb.HealthBarTexture = Tex(hb, "PlayerHealthBarTexture", "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health"); hb._fillTex = hb.HealthBarTexture
        hbc.HealthBarMask = M.New("MaskTexture", "PlayerHealthBarMask", hbc, { atlas = "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health-Mask" })
        local area = M.New("Frame", "PlayerManaBarArea", main, { protected = true }); main.ManaBarArea = area
        local mb = M.New("StatusBar", "PlayerManaBar", area, { protected = true }); area.ManaBar = mb
        mb.Texture = Tex(mb, "PlayerManaBarTexture", "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana"); mb._fillTex = mb.Texture
        mb.ManaBarMask = M.New("MaskTexture", "PlayerManaBarMask", mb, { atlas = "UI-HUD-UnitFrame-Player-PortraitOn-Bar-Mana-Mask" }); mb.Texture:AddMaskTexture(mb.ManaBarMask)
        for _, pair in ipairs({ { hbc, "Health" }, { mb, "Mana" } }) do
            for _, side in ipairs({ "LeftText", "RightText" }) do pair[1][side] = Str(pair[1], "Player" .. pair[2] .. side, "1") end
        end
        mb.ManaBarText = Str(mb, "PlayerManaBarText", "1")
        _G.PlayerName = Str(main, "PlayerName", "Me"); _G.PlayerLevelText = Str(main, "PlayerLevelText", "60")
        main.LevelBackgroundCircle = Tex(main, "PlayerLevelCircle", "UI-HUD-UnitFrame-Player-PortraitOn-LevelCircle")
        -- Camelot/PlayerFrame.lua, PlayerFrame_OnLoad: the name centred and 116 wide, the level in its circle.
        _G.PlayerName:SetPoint("CENTER", main, "TOPLEFT", 149, -37); _G.PlayerName:SetWidth(116); _G.PlayerName:SetJustifyH("CENTER")
        _G.PlayerLevelText:SetPoint("CENTER", main.LevelBackgroundCircle, "CENTER", 0, -0.5)
        _G.PlayerLevelText:SetFontObject(_G.WhiteLargeNumberFont); _G.PlayerLevelText:SetJustifyH("RIGHT")
        _G.PlayerFrame_UpdateHealthBarVisuals = Native(function()
            hbc:SetSize(124, 15); hbc:ClearAllPoints(); hbc:SetPoint("TOPLEFT", main, "TOPLEFT", 87, -46)
            hb:SetSize(124, 20); hb:ClearAllPoints(); hb:SetPoint("TOPLEFT", hbc, "TOPLEFT", 0, 3)
            hb.HealthBarTexture:SetAtlas("UI-HUD-UnitFrame-Player-PortraitOn-Bar-Health")
            hbc.HealthBarMask:SetSize(130, 32); hbc.HealthBarMask:ClearAllPoints(); hbc.HealthBarMask:SetPoint("TOPLEFT", hb, "TOPLEFT", -2, 6)
        end)
        _G.PlayerFrame_UpdateManaBarVisuals = Native(function()
            mb:SetSize(124, 10); mb:ClearAllPoints(); mb:SetPoint("TOPLEFT", area, "TOPLEFT", 87, -61)
            mb.ManaBarMask:SetSize(131, 12); mb.ManaBarMask:ClearAllPoints(); mb.ManaBarMask:SetPoint("TOPLEFT", mb, "TOPLEFT", -2, 2)
        end)
        local combo = Root("Frame", "PlayerBottomManagedFrameContainer", { protected = true }); combo:SetPoint("TOP", pf, "BOTTOM", 30, 25)
        _G.PlayerFrame_GetManaBar = function() return mb end
        _G.PlayerFrame_ToPlayerArt = Native(function()
            pf.unit = "player"; pc.VehicleFrameTexture:SetShown(false); pc.FrameTexture:SetShown(true)
            combo:ClearAllPoints(); combo:SetPoint("TOP", pf, "BOTTOM", 30, 25)
            _G.PlayerFrame_UpdateHealthBarVisuals(); _G.PlayerFrame_UpdateManaBarVisuals()
        end)
        _G.PlayerFrame_ToVehicleArt = Native(function() pf.unit = "vehicle"; pc.VehicleFrameTexture:SetShown(true); pc.FrameTexture:SetShown(false) end)
        _G.PlayerFrame_UpdateLevel = Native(function() _G.PlayerLevelText:SetText(tostring(random(60))) end)
        _G.PlayerFrame_UpdatePlayerNameTextAnchor = Native(function() _G.PlayerName:ClearAllPoints(); _G.PlayerName:SetPoint("CENTER", main, "TOPLEFT", 149, -37) end)
        _G.PlayerFrame_ToPlayerArt()

        -- UnitFrameHealthBar_Update: the health bars of these frames are painted green.
        local health = {}
        local function FindBars(o) if o._kind == "StatusBar" and tostring(o._name):find("HealthBar") then health[#health + 1] = o end
            for _, c in ipairs(o._children) do FindBars(c) end end
        for _, name in ipairs({ "TargetFrame", "FocusFrame", "TargetFrameToT", "FocusFrameToT", "PetFrame", "PlayerFrame" }) do FindBars(_G[name]) end
        UI.PaintHealth = Native(function() for _, bar in ipairs(health) do bar:SetStatusBarColor(0, 1, 0) end end)
        UI.PaintHealth()
        M.blizz = true
        -- Cast bars; the player's has Edit Mode's own SetScale and SetPoint.
        for _, name in ipairs({ "PlayerCastingBarFrame", "PetCastingBarFrame", "TargetFrameSpellBar", "FocusFrameSpellBar" }) do
            local bar = M.BuildCastBar(name, _G.UIParent, name:find("Spell") ~= nil); roots[#roots + 1] = bar
            bar:SetPoint("BOTTOM", _G.UIParent, "BOTTOM", 0, 200)
            bar._shown = false
        end
        local cast = _G.PlayerCastingBarFrame
        cast.SetScaleBase = function(self, s) return Methods.SetScale(self, s) end
        cast.SetPointBase = function(self, ...) return Methods.SetPoint(self, ...) end
        cast.IsInDefaultPosition = function() return true end
        cast.isManagedFrame = true
        _G.ManageFramePositions = function() UI.forbidden["ManageFramePositions called from " .. Where()] = not M.blizz or nil end

        -- Auras.
        UI.auras = {}
        for _, name in ipairs({ "BuffFrame", "DebuffFrame" }) do
            local root = Root("Frame", name); root.auraFrames = {}
            for i = 1, 8 do
                local b = M.New("Button", name .. "Aura" .. i, root, { w = 30, h = 40 })
                b.Icon = Tex(b, b._name .. "Icon"); b.Icon._file = 500 + i
                b.Duration = Str(b, b._name .. "Duration", "5 m"); b.Count = Str(b, b._name .. "Count", "2")
                if i == 8 then b.isAuraAnchor = true end
                b.UpdateDuration = Native(function(self, left) self.Duration:SetText(left == M.SECRET and left or (math.floor(left) .. " s")) end)
                root.auraFrames[i] = b; UI.auras[#UI.auras + 1] = b
            end
        end

        -- Party and raid.
        local party = Root("Frame", "CompactPartyFrame"); party.memberUnitFrames = {}
        UI.group = {}
        local function Compact(name, unit, parent)
            local f = M.New("Button", name, parent or _G.UIParent, { protected = true, w = 72, h = 36 }); _G[name] = f; f.unit = unit
            UI.group[#UI.group + 1] = f
            return f
        end
        for i = 1, 5 do party.memberUnitFrames[i] = Compact("CompactPartyFrameMember" .. i, i == 1 and "player" or "party" .. (i - 1), party) end
        for i = 1, 10 do Compact("CompactRaidFrame" .. i, i <= 5 and "raid" .. i or nil); roots[#roots + 1] = _G["CompactRaidFrame" .. i] end
        local classic = Root("Frame", "PartyFrame")
        for i = 1, 4 do
            local f = M.New("Button", "PartyMemberFrame" .. i, classic, { protected = true, w = 120, h = 50 }); f.unitToken = "party" .. i
            f.Portrait = Tex(f, f._name .. "Portrait"); classic["MemberFrame" .. i] = f; UI.group[#UI.group + 1] = f
        end
        _G.CompactUnitFrame_SetUnit = Native(function(frame, unit) frame.unit = unit; if frame._keys then frame._keys.unit = "blizz" end end)
        _G.AuraContainerSortMethod = { AuraInstanceIDOnly = 3 }; _G.AuraContainerSortDirection = { Normal = 0 }
        _G.AnchorUtil = { FlowLayoutAxis = { Horizontal = 1 }, FlowDirection = { Left = 1, Right = 2, Up = 3, Down = 4 } }

        -- Totems.
        _G.MAX_TOTEMS = 4; _G.STANDARD_TOTEM_PRIORITIES = { 1, 2, 3, 4 }; _G.SHAMAN_TOTEM_PRIORITIES = { 2, 1, 3, 4 }
        world.totems = {}
        _G.GetTotemInfo = function(slot)
            local t = world.totems[slot]
            if M.secretTotems then return M.SECRET, M.SECRET, M.SECRET, M.SECRET, M.SECRET end
            if not t then return false, "", 0, 0, nil end
            return true, t[1], t[2], t[3], t[4]
        end
        local totem = Root("Frame", "TotemFrame")
        local pool = {}
        for i = 1, 4 do
            local b = M.New("Button", "TotemButton" .. i, totem); b.Duration = Str(b, b._name .. "Duration"); b._mouse, b._shown = true, false; pool[i] = b
        end
        totem.totemPool = { EnumerateActive = function() local i = 0; return function() i = i + 1; return pool[i] end end }
        totem.Update = Native(function(self)
            local n = 0
            for slot = 1, 4 do
                if M.secretTotems or world.totems[slot] then n = n + 1; pool[n].slot, pool[n].layoutIndex = slot, slot; pool[n]._keys.slot, pool[n]._keys.layoutIndex = "blizz", "blizz"; pool[n]:SetShown(true) end
            end
            for i = n + 1, 4 do pool[i]:SetShown(false) end
        end)

        -- Items, bags and bank.
        local ITEMS = {
            { 1, 2, "INVTYPE_WEAPONMAINHAND", 3, 30 }, { 2, 4, "INVTYPE_HEAD", 2, 10 }, { 3, 4, "INVTYPE_CHEST", 3, 40 }, { 4, 0, "", 1, 13, 1, "Healing Potion" },
            { 5, 15, "", 0, 1 }, { 6, 12, "", 1, 1 }, { 7, 0, "", 1, 25, 5, "Drink" }, { 8, 0, "", 1, 35, 5, "Food" }, { 9, 4, "INVTYPE_FINGER", 4, 5 },
            { 10, 7, "", 1, 1 }, { 11, 1, "INVTYPE_BAG", 1, 1 }, { 12, 6, "INVTYPE_AMMO", 1, 1 }, { 13, 13, "", 1, 1 }, { 14, 9, "", 3, 20 },
            { 15, 2, "INVTYPE_2HWEAPON", 4, 60 }, { 16, 4, "INVTYPE_SHIELD", 2, 22 }, { 17, 0, "", 1, 20, 0, "Instant Poison" }, { 6948, 15, "", 1, 1 },
        }
        local byID = {}
        for _, i in ipairs(ITEMS) do byID[i[1]] = { id = i[1], class = i[2], loc = i[3], quality = i[4], level = i[5], sub = i[6] or 0, spell = i[7], link = Link(i[1]) } end
        local function Item(v) if type(v) == "string" then v = tonumber(v:match("item:(%d+)")) end; return byID[v] end
        world.items, world.slots, world.contents, world.flags, world.late = byID, { [0] = 16, [1] = 8, [2] = 6, [3] = 0, [4] = 4, [-1] = 4, [6] = 6, [7] = 4, [15] = 4 }, {}, {}, false
        function world.Shuffle()
            for bag, n in pairs(world.slots) do
                world.contents[bag] = {}
                for slot = 1, n do if random() < 0.7 then world.contents[bag][slot] = { ITEMS[random(#ITEMS)][1], random(20) } end end
            end
        end
        world.Shuffle()
        local function At(bag, slot) local e = world.contents[bag] and world.contents[bag][slot]; if e and slot <= (world.slots[bag] or 0) then return byID[e[1]], e[2] end end
        _G.NUM_TOTAL_BAG_FRAMES, _G.NUM_BAG_SLOTS, _G.NUM_TOTAL_EQUIPPED_BAG_SLOTS, _G.NUM_CONTAINER_FRAMES = 4, 4, 4, 6
        _G.Enum.BagIndex = { Keyring = -1, Backpack = 0, Bag_1 = 1, CharacterBankTab_1 = 6, CharacterBankTab_2 = 7, AccountBankTab_1 = 15 }
        _G.Enum.BankType = { Character = 0, Account = 2 }; _G.Enum.TooltipDataType = { Item = 0 }; _G.Enum.BagSlotFlags = { ClassQuestItems = 32 }
        _G.Enum.PowerType = { Mana = 0 }
        _G.Enum.AddOnRestrictionType = { Combat = 1 }; _G.Enum.AddOnRestrictionState = { Inactive = 0, Active = 1 }
        _G.C_RestrictedActions = { GetAddOnRestrictionState = function() return (M.combat or UI.lingering) and 1 or 0 end }
        _G.C_ActionBar = { ShouldShowKeyring = function() return true end }
        _G.GetKeyRingSize = function() return world.slots[-1] end
        _G.C_Container = {
            GetContainerNumSlots = function(bag) return world.slots[bag] or 0 end,
            GetContainerNumFreeSlots = function(bag) return 1, bag == 2 and 1 or 0 end,
            GetBagName = function(bag) return "Bag " .. bag end,
            GetContainerItemID = function(bag, slot) local i = At(bag, slot); return i and i.id end,
            GetContainerItemInfo = function(bag, slot)
                local i, count = At(bag, slot)
                if not i then return nil end
                return { itemID = i.id, hyperlink = i.link, quality = not world.late and i.quality or nil, stackCount = count, iconFileID = 100 + i.id, isLocked = random() < 0.1,
                    isFiltered = random() < 0.1, hasNoValue = i.id == 5 and random() < 0.5, isReadable = false }
            end,
            GetContainerItemQuestInfo = function(bag, slot) local i = At(bag, slot); return { isQuestItem = i ~= nil and i.class == 12, isActive = false, questID = i and i.id == 14 and 99 or nil } end,
            GetItemCooldown = function() return UI.time - 5, random() < 0.3 and 60 or 0, 1 end,
            GetBagSlotFlag = function(bag, flag) return world.flags[bag] == true end,
            SetBagSlotFlag = function(bag, flag, on) assert(bag >= 1 and bag <= 4); if M.combat then UI.blocked["SetBagSlotFlag from " .. Where()] = 1 end; world.flags[bag] = on or nil end,
            SetItemSearch = function(text) assert(type(text) == "string") end,
            SortBags = function() if M.combat then UI.blocked["SortBags from " .. Where()] = 1 end end,
        }
        _G.C_NewItems = { IsNewItem = function() return random() < 0.1 end, RemoveNewItem = function() end }
        _G.ItemLocation = { CreateFromBagAndSlot = function(_, b, s) return { bag = b, slot = s } end, CreateFromEquipmentSlot = function(_, s) return { equip = s } end }
        world.worn = { [16] = 15, [1] = 2, [5] = 3, [11] = 9 }
        _G.GetInventoryItemLink = function(_, slot) local i = world.worn[slot]; return i and byID[i].link end
        _G.GetInventorySlotInfo = function() return nil end
        _G.C_Item = {
            GetItemInfoInstant = function(v) local i = Item(v); if i then return i.id, "t", "s", i.loc, 100 + i.id, i.class, i.sub end end,
            GetItemInfo = function(v) local i = Item(v); if i and not world.late then return "Item " .. i.id, i.link, i.quality, i.level, 1, "t", "s", 1, i.loc, 1, 5 end end,
            GetCurrentItemLevel = function(at) if world.late then return nil end
                local i; if at.equip then i = byID[world.worn[at.equip] or 0] else i = At(at.bag, at.slot) end; return i and i.level end,
            GetItemSpell = function(v) local i = Item(v); if i and i.spell then return i.spell, 1 end end,
            GetItemQualityColor = function(q) return 0.1 * q, 0.2, 0.3, "ff112233" end,
            GetItemCount = function(v) return Item(v) and 3 or 0 end,
            GetItemNameByID = function(v) local i = Item(v); return i and "Item " .. i.id end,
            GetItemSubClassInfo = function(c, s) return "Sub " .. c .. ":" .. s end, GetItemClassInfo = function(c) return "Class " .. c end,
        }
        _G.C_PlayerInfo = { CanUseItem = function(id) return id ~= 3 end }
        _G.C_Bank = { CanViewBank = function(t) return world.bankOpen == true end, FetchPurchasedBankTabIDs = function(t) return t == 0 and { 6, 7 } or { 15 } end }
        _G.C_CurrencyInfo = { GetCoinTextureString = function(c) return tostring(c) end }
        _G.GetMoney = function() return 12345 end; _G.GetMoneyString = function(m) return tostring(m) end
        _G.HUD_EDIT_MODE_BAGS_LABEL, _G.BANK, _G.ACCOUNT_BANK_PANEL_TITLE = "Bags", "Bank", "Warband Bank"
        local function ItemButton(parent, name, bag, slot)
            local b = M.New("Button", name, parent, { w = 37, h = 37 }); b._mouse = true
            b.icon = Tex(b, name .. "Icon"); b.IconBorder = Tex(b, name .. "Border", "auctionhouse-itemicon-border-white")
            b.GetBagID = function() return bag end; b.GetID = function() return slot end
            b.GetBankTabID = function() return bag end; b.GetContainerSlotID = function() return slot end
            return b
        end
        UI.containers = {}
        for i = 1, 6 do
            local f = Root("Frame", "ContainerFrame" .. i); f._shown = false
            Tex(f, "Container" .. i .. "Edge", "_UI-Frame-Metal-EdgeTop")
            local list = {}
            for slot = 1, 8 do list[slot] = ItemButton(f, f._name .. "Item" .. slot, i - 1, slot) end
            f.EnumerateValidItems = function() return function(_, n) n = n + 1; if list[n] then return n, list[n] end end, f, 0 end
            f.UpdateItems = Native(function() for _, b in ipairs(list) do b.icon:SetTexture(100 + random(9)) end end)
            f.Reanchor = Native(function(self) self:ClearAllPoints(); self:SetPoint("BOTTOMRIGHT", _G.UIParent, "BOTTOMRIGHT", -5, 80 * i) end)
            f:Reanchor()
            UI.containers[i] = f
        end
        _G.BagItemSearchBox = Root("Frame", "BagItemSearchBox")
        rawset(_G, "ContainerFrameCombinedBags", nil)
        -- Blizzard's own bag functions: only the game may call them.
        for _, name in ipairs({ "IsBagOpen", "IsAnyBagOpen", "OpenBag", "OpenBackpack", "OpenAllBags", "CloseBag", "CloseBackpack", "CloseAllBags", "ToggleBag",
            "ToggleBackpack", "ToggleAllBags", "UpdateContainerFrameAnchors", "ContainerFrame_UpdateAll", "GetBagsShown", "ContainerFrameUtil_EnumerateContainerFrames",
            "ContainerFrameUtil_EnumerateBagFrames", "ContainerFrameUtil_GetShownFrameForID", "ContainerFrameUtil_GetItemButtonAndContainer", "UseContainerItem" }) do
            _G[name] = function() UI.forbidden[name .. " called from " .. Where()] = true end
        end
        local bank = Root("Frame", "BankFrame"); bank._shown = false
        local panel = M.New("Frame", "BankPanel", bank); bank.BankPanel = panel
        local bankButtons = {}
        for slot = 1, 6 do bankButtons[ItemButton(panel, "BankItem" .. slot, 6, slot)] = true end
        panel.EnumerateValidItems = function() return pairs(bankButtons) end
        panel.GenerateItemSlotsForSelectedTab = Native(function() end); panel.RefreshAllItemsForSelectedTab = Native(function() end)
        local posts = {}
        _G.TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) posts[#posts + 1] = fn end }
        function UI.ShowTooltip(id) for _, fn in ipairs(posts) do UI.Try("tooltip", UI.AsAddon, fn, _G.GameTooltip, { type = 0, id = id }) end end

        -- Spells, secure pieces, keys.
        world.spells = { [433] = "Food", [430] = "Drink", [746] = "First Aid", [439] = "Healing Potion", [437] = "Restore Mana", [883] = "Call Pet" }
        _G.C_Spell = { GetSpellName = function(id) return world.spells[id] or ("Spell " .. tostring(id)) end, GetSpellTexture = function(id) return 2000 + id end,
            GetSpellCooldownDuration = function() return {} end, GetSpellCooldown = function() return { startTime = M.SECRET, duration = M.SECRET } end }
        _G.C_SpellBook = { IsSpellKnown = function(id) return id % 2 == 0 end }
        _G.UnitLevel = function() return 30 end
        _G.SecureHandlerWrapScript = function(frame) if M.combat then Guard(frame, "WrapScript") end end
        local keys = {}
        UI.keys = keys
        _G.SetOverrideBindingClick = function(owner, _, key, button) if M.combat then UI.blocked["SetOverrideBindingClick from " .. Where()] = 1 end; keys[key] = button end
        _G.ClearOverrideBindings = function(owner) if M.combat then UI.blocked["ClearOverrideBindings from " .. Where()] = 1 end
            for key, button in pairs(keys) do if button == owner:GetName() then keys[key] = nil end end end
        _G.GetBindingKey = function(command) return command and command:match("%d+$") end

        -- Units.
        _G.UnitClass = function(unit) if M.secretUnits and unit ~= "player" then return M.SECRET, M.SECRET end return world.class, world.class end
        _G.UnitPowerType = function() return world.power or 0 end
        _G.UnitPowerMax = function() return M.secretUnits and M.SECRET or 1000 end
        _G.UnitPower = function() return M.secretUnits and M.SECRET or random(1000) end
        _G.UnitIsPlayer = function() if M.secretUnits then return M.SECRET end return world.targetPlayer or false end
        _G.UnitExists = function(unit) return world.gone ~= unit end
        _G.UnitName = function() return "Tester" end
        _G.RAID_CLASS_COLORS = setmetatable({}, { __index = function() return { r = 0.5, g = 0.4, b = 0.3, colorStr = "ff998877" } end })
        _G.C_ClassColor = { GetClassColor = function() if M.secretUnits then return nil end return { r = 0.5, g = 0.4, b = 0.3 } end }
        _G.GetPhysicalScreenSize = function() return 2560, 1440 end

        -- Merchant, quests.
        local shift = false
        _G.C_MerchantFrame = { GetNumJunkItems = function() return 2 end, IsSellAllJunkEnabled = function() return true end, SellAllJunkItems = function() world.sold = (world.sold or 0) + 1 end }
        _G.CanMerchantRepair = function() return true end; _G.GetRepairAllCost = function() return 50, true end; _G.CanGuildBankRepair = function() return random() < 0.5 end
        _G.GetGuildBankWithdrawMoney = function() return -1 end; _G.GetGuildBankMoney = function() return 1000 end; _G.RepairAllItems = function() end
        _G.IsShiftKeyDown = function() return random() < 0.2 end
        _G.QuestFlagsPVP = function() return random() < 0.2 end; _G.QuestGetAutoAccept = function() return random() < 0.2 end
        for _, name in ipairs({ "AcceptQuest", "AcknowledgeAutoAcceptQuest", "CompleteQuest", "GetQuestReward", "SelectActiveQuest", "SelectAvailableQuest" }) do _G[name] = function() end end
        _G.IsQuestCompletable = function() return true end; _G.GetQuestMoneyToGet = function() return 0 end; _G.GetNumQuestChoices = function() return random(0, 2) end
        _G.GetNumActiveQuests = function() return 1 end; _G.GetNumAvailableQuests = function() return 1 end
        _G.GetActiveTitle = function() return "Quest", true end; _G.IsActiveQuestTrivial = function() return false end
        _G.GetAvailableQuestInfo = function() return false, 0, false, false, 5 end
        _G.C_GossipInfo = { GetActiveQuests = function() return { { questID = 10, isComplete = true } } end, GetAvailableQuests = function() return { { questID = 11, isTrivial = false } } end,
            SelectActiveQuest = function() end, SelectAvailableQuest = function() end }

        -- Graphics values.
        world.cvars = { groundEffectDensity = "32", groundEffectDist = "160", groundEffectFade = "70", ResampleAlwaysSharpen = "0", weatherDensity = "2",
            cameraDistanceMaxZoomFactor = "2.0", CameraReduceUnexpectedMovement = "0", maxFPS = "150", useMaxFPS = "1", Contrast = "55", Brightness = "50", Gamma = "1", maxFPSBk = "8",
            graphicsShadowQuality = "2", graphicsLiquidDetail = "3", graphicsPBRLiquidDetail = "1", graphicsParticleDensity = "2",
            graphicsSSAO = "2", graphicsDepthEffects = "2", graphicsComputeEffects = "2", graphicsOutlineMode = "2",
            graphicsTextureResolution = "2", graphicsSpellDensity = "0", graphicsProjectedTextures = "1", graphicsLightMode = "1",
            graphicsViewDistance = "7", graphicsEnvironmentDetail = "7", graphicsGroundClutter = "4", textureFilteringMode = "5", raidFramesCenterBigDefensive = "0" }
        world.startCVars = Copy(world.cvars)
        _G.C_CVar = {
            GetCVar = function(name) return world.cvars[name] end,
            GetCVarBool = function(name) return world.cvars[name] == "1" end,
            GetCVarInfo = function(name) local v = world.cvars[name]; if v == nil then error("unknown cvar " .. tostring(name)) end; return v, v, false, false, false, false, false end,
            SetCVar = function(name, value) assert(world.cvars[name] ~= nil, "unknown cvar"); world.cvars[name] = tostring(value); world.changed = name; return true end,
        }
        _G.C_VideoOptions = setmetatable({}, { __index = function() return function() return true end end })
        _G.IsGraphicsSettingValueSupported = function() return 0 end; _G.IsGraphicsCVarValueSupported = function() return 0 end
        _G.C_Texture = { GetAtlasInfo = function(atlas)
            local s = type(atlas) == "string" and M.atlasSize[atlas:lower()]
            if s then return { width = s[1], height = s[2] } end
        end }

        -- Every object now gets its second copy, and its keys are written down.
        for _, root in ipairs(roots) do Register(root) end
        -- Art declared in XML with useAtlasSize starts at its atlas size.
        for _, o in ipairs(UI.objects) do
            local size = type(o._atlas) == "string" and M.atlasSize[o._atlas:lower()]
            if size and (o._w or 0) == 0 then o._w, o._h = size[1], size[2]; o._shadowSized = true end
        end
        for _, o in ipairs(UI.objects) do
            o._keys = {}
            for k, v in pairs(o) do o._keys[k] = type(v) end
        end
        for _, o in ipairs(UI.objects) do o._shadow = Shadow(o) end
        M.blizz = false
    end
    function UI.Pick(list) return list[random(#list)] end

    ---------------------------------------------------------------- what is left behind
    local function Show(v)
        if type(v) ~= "table" then return tostring(v) end
        if v._kind then return tostring(v._name) end
        if type(v[1]) == "table" or type(next(v)) == "string" and type(select(2, next(v))) == "table" then -- anchors
            local out = {}; for k, p in pairs(v) do out[#out + 1] = tostring(k) .. "=" .. Show(p) end; return "{" .. table.concat(out, " ") .. "}"
        end
        local out = {}
        for _, x in ipairs(v) do out[#out + 1] = Show(x) end
        if #out == 0 then for k in pairs(v) do out[#out + 1] = Show(k) end end
        return "{" .. table.concat(out, ",") .. "}"
    end
    local function Same(a, b)
        if type(a) == "number" and type(b) == "number" then return math.abs(a - b) < 0.002 end
        if type(a) ~= "table" or type(b) ~= "table" or a._kind or b._kind then return a == b end
        for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
        for k in pairs(b) do if a[k] == nil then return false end end
        return true
    end
    local DEFAULT = { _alpha = 1, _scale = 1, _desat = 0, _mouse = false, _masks = {}, _uv = { 0, 0, 0, 1, 1, 0, 1, 1 }, _fontSpec = { "Fonts\\FRIZQT__.TTF", 11, "" }, _fill = "STANDARD",
        _blend = "BLEND", _justify = "CENTER", _layer = "ARTWORK", _sub = 0, _sbDesat = 0 }
    local function Field(o, key) local v = rawget(o, key); if v == nil then v = DEFAULT[key] end
        if key == "_uv" and type(v) == "table" and #v == 4 then v = { v[1], v[3], v[1], v[4], v[2], v[3], v[2], v[4] } end
        if key == "_points" and type(v) == "table" then local list = {}; for _, p in ipairs(v) do list[p[1]] = { p[2], p[3], p[4], p[5] } end; v = list end
        return v end
    function UI.Leftovers()
        local list = {}
        for _, o in ipairs(UI.objects) do
            local s = o._shadow
            -- The boss wings are anchored again by Blizzard each time it shows them (CheckClassification).
            local wingsHidden = o._name == "BossPortraitFrameTexture" and not o._shown and not s._shown
            for _, key in ipairs(o == _G.GameTooltip and {} or UI.FIELDS) do
              if not (wingsHidden and key == "_points") then
                local a, b = Field(o, key), Field(s, key)
                if not Same(a, b) then list[#list + 1] = o._name .. "." .. key .. ": " .. Show(a) .. " instead of " .. Show(b) end
              end
            end
        end
        return list
    end
    function UI.StrayKeys()
        local list = {}
        for _, o in ipairs(UI.objects) do
            for k, v in pairs(o) do
                if type(k) ~= "string" or k:sub(1, 1) ~= "_" then
                    if o._keys[k] == nil and type(v) ~= "function" then list[#list + 1] = o._name .. "." .. tostring(k) end
                end
            end
        end
        return list
    end
    return UI
end
