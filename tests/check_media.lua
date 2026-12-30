-- Usage: texlua check_media.lua <addon dir>
-- Every addon texture path the code can use must exist, and every file in media/ must be used.
local dir = arg[1]
package.path = arg[0]:gsub("[^/]+$", "") .. "?.lua;" .. package.path
local M = require("mockwow")
print = function() end
M.Sandbox(); M.LoadAddon(dir)
local prefix = "Interface\\AddOns\\RaimkUIForever\\"
local used, missing = {}, 0
local function Use(path)
    if type(path) ~= "string" or path:sub(1, #prefix) ~= prefix then return end
    local rel = path:sub(#prefix + 1):gsub("\\", "/")
    used[rel] = true
    local f = io.open(dir .. "/" .. rel, "rb")
    if f then f:close() else missing = missing + 1; io.write("MISSING " .. rel .. "\n") end
end
-- Files under the addon folder as "sub/name" paths. Windows has no Unix find: its FIND.EXE
-- listed nothing, and the check passed without looking at a single file.
local windows = package.config:sub(1, 1) == "\\"
local function List(sub, pattern)
    local files, command = {}, nil
    if windows then
        local root = (dir:gsub("/", "\\")):gsub("\\$", "")
        command = 'dir /s /b /a-d "' .. root .. "\\" .. (sub ~= "." and (sub .. "\\") or "") .. pattern .. '" 2>nul'
        for line in io.popen(command):lines() do
            files[#files + 1] = line:sub(#root + 2):gsub("\\", "/")
        end
    else
        command = 'cd "' .. dir .. '" && find ' .. sub .. ' -type f -name "' .. pattern .. '"'
        for line in io.popen(command):lines() do files[#files + 1] = (line:gsub("^%./", "")) end
    end
    return files
end
local art = RaimkUIForever.UnitFrameArt
for _, t in ipairs({art.fills, art.masks, art.neutral or {}}) do for _, v in pairs(t) do Use(v) end end
-- Literal paths and MEDIA .. "name" in the sources.
local sources = {}
for _, file in ipairs(List(".", "*.lua")) do
    if not file:find("^tests/") then sources[#sources + 1] = file end -- the tests live inside the addon here
end
if #sources < 10 then io.write("FAIL: only " .. #sources .. " source files found\n"); os.exit(1) end
for _, file in ipairs(sources) do
    local src = io.open(dir .. "/" .. file):read("*a")
    for name in src:gmatch('"([%w%-_/\\]+%.tga)"') do
        local rel = name:gsub("\\", "/")
        if rel:sub(1, 1) == "-" then
            -- a piece of a name built in code (e.g. unit .. "-health-neutral.tga"); covered above
        elseif not rel:find("/") then
            -- bare file names are joined to a media folder by the code
            local found
            for _, sub in ipairs({"media/", "media/frames/", "media/unitframes/"}) do
                local f = io.open(dir .. "/" .. sub .. rel, "rb"); if f then f:close(); used[sub .. rel] = true; found = true end
            end
            if not found then missing = missing + 1; io.write("MISSING " .. rel .. " (" .. file .. ")\n") end
        else Use(prefix .. name) end
    end
end
Use(prefix .. "media\\raimk-icon.tga") -- TOC IconTexture
local unused = 0
local media = List("media", "*")
if #media < 5 then io.write("FAIL: only " .. #media .. " media files found\n"); os.exit(1) end
for _, file in ipairs(media) do
    if not used[file] then unused = unused + 1; io.write("UNUSED " .. file .. "\n") end
end
io.write(string.format("-- media: %d sources, %d files, %d missing, %d unused\n", #sources, #media, missing, unused))
os.exit((missing == 0 and unused == 0) and 0 or 1)
