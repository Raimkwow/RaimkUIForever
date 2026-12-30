-- Loads the addon with every comparison, yes/no test and table key watched.
-- The game refuses `==`, `and`, `or`, `not`, `if` and `t[key]` on a hidden ("secret") value; plain
-- Lua in the simulator does not notice. This rewrites the source while loading (same lines, same
-- meaning) so those operations go through checks that fail exactly like the game.
-- Plain Lua 5.1 grammar; anything newer is reported as a syntax error, which the game would do too.
local I = {}

local KEYWORDS = {}
for word in ("and break do else elseif end false for function if in local nil not or repeat return then true until while"):gmatch("%a+") do
    KEYWORDS[word] = true
end

local function Tokenize(src, name)
    local tokens, i, line, n = {}, 1, 1, #src
    local function Fail(msg) error(name .. ":" .. line .. ": " .. msg, 0) end
    local function Long(at) -- at "[": [==[ ... ]==]
        local level = src:match("^%[(=*)%[", at)
        if not level then return end
        local _, stop = src:find("]" .. level .. "]", at, true)
        if not stop then Fail("unfinished long string") end
        return stop
    end
    while true do
        local start = i
        while true do -- blanks and comments
            local _, e = src:find("^%s+", i)
            if e then i = e + 1
            elseif src:sub(i, i + 1) == "--" then
                local stop = Long(i + 2)
                if stop then i = stop + 1
                else i = (src:find("\n", i, true) or n + 1) end
            else break end
        end
        local pre = src:sub(start, i - 1)
        for _ in pre:gmatch("\n") do line = line + 1 end
        if i > n then tokens[#tokens + 1] = { t = "eof", s = "", pre = pre, line = line }; return tokens end
        local c, kind, stop, _ = src:sub(i, i), nil, nil, nil
        if c:find("[%a_]") then
            _, stop = src:find("^[%w_]+", i)
            kind = KEYWORDS[src:sub(i, stop)] and src:sub(i, stop) or "name"
        elseif c:find("%d") or (c == "." and src:find("^%.%d", i)) then
            _, stop = src:find("^0[xX]%x+", i)
            if not stop then
                _, stop = src:find("^%d*%.?%d*", i)
                local _, e = src:find("^[eE][%+%-]?%d+", stop + 1) -- 1e5
                stop = e or stop
            end
            if src:find("^[%w_]", stop + 1) then Fail("malformed number") end
            kind = "number"
        elseif c == '"' or c == "'" then
            local j = i + 1
            while true do
                local d = src:sub(j, j)
                if d == "" or d == "\n" then Fail("unfinished string") end
                if d == "\\" then
                    local e = src:sub(j + 1, j + 1)
                    if not e:find("[abfnrtv\\\"'\n%d]") then Fail("escape \\" .. e .. " is not Lua 5.1") end
                    j = j + 2
                elseif d == c then break
                else j = j + 1 end
            end
            stop, kind = j, "string"
        elseif c == "[" and Long(i) then stop, kind = Long(i), "string"
        else
            for _, op in ipairs({ "...", "..", "==", "~=", "<=", ">=" }) do
                if src:sub(i, i + #op - 1) == op then stop, kind = i + #op - 1, op; break end
            end
            if not kind then
                if not c:find("[%+%-%*/%%%^#<>=%(%){}%[%];:,%.]") then Fail("unexpected symbol " .. c) end
                stop, kind = i, c
            end
        end
        local text = src:sub(i, stop)
        tokens[#tokens + 1] = { t = kind, s = text, pre = pre, line = line }
        for _ in text:gmatch("\n") do line = line + 1 end
        i = stop + 1
    end
end

local BINARY = { ["or"] = { 1, 1 }, ["and"] = { 2, 2 }, ["<"] = { 3, 3 }, [">"] = { 3, 3 }, ["<="] = { 3, 3 }, [">="] = { 3, 3 },
    ["~="] = { 3, 3 }, ["=="] = { 3, 3 }, [".."] = { 5, 4 }, ["+"] = { 6, 6 }, ["-"] = { 6, 6 }, ["*"] = { 7, 7 }, ["/"] = { 7, 7 },
    ["%"] = { 7, 7 }, ["^"] = { 10, 9 } }
local UNARY = 8

function I.Rewrite(src, name)
    local tokens, at = Tokenize(src, name), 1
    local Expr, Block
    local function Peek() return tokens[at].t end
    local function Fail(msg) error(name .. ":" .. tokens[at].line .. ": " .. msg .. " near '" .. tokens[at].s .. "'", 0) end
    local function Take(kind)
        local token = tokens[at]
        if kind and token.t ~= kind then Fail(kind .. " expected") end
        at = at + 1
        return token.pre .. token.s
    end
    local function List(one)
        local out = { one() }
        while Peek() == "," do out[#out + 1] = Take(); out[#out + 1] = one() end
        return table.concat(out)
    end
    local function Names() return List(function() return Take("name") end) end
    local function Table()
        local out = { Take("{") }
        while Peek() ~= "}" do
            if Peek() == "[" then
                out[#out + 1] = Take() .. "__key(" .. Expr(0) .. ")" .. Take("]") .. Take("=") .. Expr(0)
            elseif Peek() == "name" and tokens[at + 1].t == "=" then out[#out + 1] = Take() .. Take("=") .. Expr(0)
            else out[#out + 1] = Expr(0) end
            if Peek() == "," or Peek() == ";" then out[#out + 1] = Take() else break end
        end
        out[#out + 1] = Take("}")
        return table.concat(out)
    end
    local function Body()
        local out = { Take("(") }
        while Peek() ~= ")" do
            out[#out + 1] = Peek() == "..." and Take() or Take("name")
            if Peek() == "," then out[#out + 1] = Take() else break end
        end
        out[#out + 1] = Take(")"); out[#out + 1] = Block(); out[#out + 1] = Take("end")
        return table.concat(out)
    end
    local function Args()
        if Peek() == "string" then return Take() elseif Peek() == "{" then return Table() end
        local out = Take("(")
        if Peek() ~= ")" then out = out .. List(function() return Expr(0) end) end
        return out .. Take(")")
    end
    -- name or (expr), then .field [key] :method(args) (args)
    local function Suffixed()
        local out, call = {}, false
        if Peek() == "(" then out[1] = Take() .. Expr(0) .. Take(")") else out[1] = Take("name") end
        while true do
            local t = Peek()
            if t == "." then out[#out + 1] = Take() .. Take("name"); call = false
            elseif t == "[" then out[#out + 1] = Take() .. "__key(" .. Expr(0) .. ")" .. Take("]"); call = false
            elseif t == ":" then out[#out + 1] = Take() .. Take("name") .. Args(); call = true
            elseif t == "(" or t == "string" or t == "{" then out[#out + 1] = Args(); call = true
            else return table.concat(out), call end
        end
    end
    local function Simple()
        local t = Peek()
        if t == "number" or t == "string" or t == "nil" or t == "true" or t == "false" or t == "..." then return Take()
        elseif t == "{" then return Table()
        elseif t == "function" then return Take() .. Body()
        else return (Suffixed()) end
    end
    function Expr(limit)
        local left
        local t = Peek()
        if t == "not" then left = Take() .. " __test(" .. Expr(UNARY) .. ")"
        elseif t == "-" or t == "#" then left = Take() .. Expr(UNARY)
        else left = Simple() end
        while BINARY[Peek()] and BINARY[Peek()][1] > limit do
            local kind = Peek()
            local op = Take()
            local right = Expr(BINARY[kind][2])
            if kind == "and" or kind == "or" then left = " __test(" .. left .. ")" .. op .. right
            elseif kind == "==" then left = " __same(" .. left .. "," .. right .. ")"
            elseif kind == "~=" then left = "(not __same(" .. left .. "," .. right .. "))"
            else left = left .. op .. right end
        end
        return left
    end
    local function Test() return " __test(" .. Expr(0) .. ")" end
    local ENDS = { ["end"] = true, ["else"] = true, ["elseif"] = true, ["until"] = true, eof = true }
    local function Statement()
        local t = Peek()
        if t == "if" then
            local out = { Take() .. Test() .. Take("then") .. Block() }
            while Peek() == "elseif" do out[#out + 1] = Take() .. Test() .. Take("then") .. Block() end
            if Peek() == "else" then out[#out + 1] = Take() .. Block() end
            return table.concat(out) .. Take("end")
        elseif t == "while" then return Take() .. Test() .. Take("do") .. Block() .. Take("end")
        elseif t == "do" then return Take() .. Block() .. Take("end")
        elseif t == "for" then
            local out = Take() .. Names()
            if Peek() == "=" then out = out .. Take() .. List(function() return Expr(0) end)
            else out = out .. Take("in") .. List(function() return Expr(0) end) end
            return out .. Take("do") .. Block() .. Take("end")
        elseif t == "repeat" then return Take() .. Block() .. Take("until") .. Test()
        elseif t == "function" then
            local out = Take() .. Take("name")
            while Peek() == "." do out = out .. Take() .. Take("name") end
            if Peek() == ":" then out = out .. Take() .. Take("name") end
            return out .. Body()
        elseif t == "local" then
            local out = Take()
            if Peek() == "function" then return out .. Take() .. Take("name") .. Body() end
            out = out .. Names()
            if Peek() == "=" then out = out .. Take() .. List(function() return Expr(0) end) end
            return out
        end
        local first, call = Suffixed()
        if Peek() == "=" or Peek() == "," then
            while Peek() == "," do first = first .. Take() .. (Suffixed()) end
            return first .. Take("=") .. List(function() return Expr(0) end)
        end
        if not call then Fail("syntax error") end
        return first
    end
    function Block()
        local out = {}
        while not ENDS[Peek()] do
            if Peek() == "return" or Peek() == "break" then
                local last = Peek()
                out[#out + 1] = Take()
                if last == "return" and not ENDS[Peek()] and Peek() ~= ";" then out[#out + 1] = List(function() return Expr(0) end) end
                if Peek() == ";" then out[#out + 1] = Take() end
                if not ENDS[Peek()] then Fail("'end' expected") end
                break
            end
            out[#out + 1] = Statement()
            if Peek() == ";" then out[#out + 1] = Take() end
        end
        return table.concat(out)
    end
    local code = Block()
    if Peek() ~= "eof" then Fail("end of file expected") end
    return code .. Take("eof")
end

-- The addon's own globals: the checks, and a `type` that tells what a hidden value is (as in the
-- game: the kind is public, the value is not).
function I.Environment(M)
    local function Hidden(v) return v == M.SECRET end
    M.refused = {} -- "file:line" -> times, also for errors the addon catches itself
    local function Refuse(what)
        local info = debug.getinfo(3, "Sl")
        local at = info.source:sub(2) .. ":" .. info.currentline
        M.refused[at] = (M.refused[at] or 0) + 1
        error(at .. ": attempt to " .. what .. " a secret value", 0)
    end
    local kinds = { "number", "string", "boolean" }
    local env = {
        __test = function(v) if Hidden(v) then Refuse("perform a boolean test on") end return v end,
        __same = function(a, b) if Hidden(a) or Hidden(b) then Refuse("compare") end return a == b end,
        __key = function(k) if Hidden(k) then Refuse("index a table with") end return k end,
        type = function(...)
            local v = ...
            if Hidden(v) then return kinds[math.random(#kinds)] end
            return type(...)
        end,
        tostring = function(...) if Hidden((...)) then return M.SECRET end return tostring(...) end,
        tonumber = function(...) if Hidden((...)) then return M.SECRET end return tonumber(...) end,
    }
    return setmetatable(env, { __index = _G, __newindex = _G })
end

-- Same as M.LoadAddon, with the checks in. Returns the namespace, the files and how many were rewritten.
function I.LoadAddon(M, dir)
    local ns, files = {}, {}
    local f = assert(io.open(dir .. "/RaimkUIForever.toc", "rb"))
    local toc = f:read("*a"); f:close()
    for line in toc:gmatch("[^\r\n]+") do
        if not line:match("^##") and line:match("%S") then files[#files + 1] = (line:gsub("\\", "/")) end
    end
    local env = I.Environment(M)
    for _, file in ipairs(files) do
        local handle = assert(io.open(dir .. "/" .. file, "rb"))
        local src = handle:read("*a"); handle:close()
        local chunk = assert(loadstring(I.Rewrite(src, file), "@" .. file))
        setfenv(chunk, env)
        chunk("RaimkUIForever", ns)
    end
    return ns, files
end
return I
