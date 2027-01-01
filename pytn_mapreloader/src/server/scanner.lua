-- Only the server selects files. The placement list is rebuilt for the requested
-- resource, so renamed maps and nested stream folders need no configuration.
MapStreams = {}

local replacementDirs = { vanilla = true, replacements = true, overrides = true }
local function worldName(name)
    -- GTA district codes, optionally preceded by a DLC prefix.
    local stem = name:gsub('^%w+@', '')
    return stem:match('^%a%a?%a?%d+_') or stem:match('^%w+_%a%a?%a?%d+_')
end

local function scan(map, firstPlacement)
    local files, entries, dirs = {}, 0, 0
    local counts = { ymap = 0, ytyp = 0, ydr = 0, ytd = 0, ybn = 0 }
    local function limit(reason)
        if counts.limited then return end
        counts.limited = true
        print(('[%s] Partial scan of %s: %s.'):format(GetCurrentResourceName(), map, reason))
    end
    local function walk(path, depth, replacement)
        if depth > 16 then return limit('depth exceeds 16') end
        if dirs >= 512 then return limit('directory limit (512)') end
        if entries >= 8192 then return limit('entry limit (8192)') end
        dirs = dirs + 1
        local dir = io.readdir('@' .. map .. '/' .. path)
        if not dir then return end
        local children = {}
        for file in dir:lines() do
            entries = entries + 1
            if entries > 8192 then limit('entry limit (8192)') break end
            if #file <= 180 and not file:find('[/\\:%c]') and file:sub(1, 1) ~= '.' then
                local lower = file:lower()
                local stem, ext = lower:match('^(.+)%.(%w+)$')
                if type(counts[ext]) == 'number' then counts[ext] = counts[ext] + 1 end
                if ext == 'ymap' then
                    if firstPlacement then dir:close() return true end
                    if stem:match('^[%w_@%+%-]+$') then
                        -- Two files with the same streaming name have ambiguous ownership.
                        if files[stem] ~= nil then
                            files[stem] = false
                        elseif not stem:find('_milo') and (replacement or worldName(stem)) then
                            files[stem] = 'sector'
                        else
                            files[stem] = 'custom'
                        end
                    end
                elseif not ext or ext:match('^%d+$') then
                    children[#children + 1] = file
                end
            end
        end
        dir:close()
        for _, name in ipairs(children) do
            if walk(path .. name .. '/', depth + 1, replacement or replacementDirs[name:lower()]) then
                return true
            end
        end
    end
    if walk('stream/', 0, false) then return true end
    if firstPlacement then return false end
    local names, custom = {}, {}
    for name, kind in pairs(files) do
        if kind == 'sector' then names[#names + 1] = name end
        -- Layouts can change between mounts. Only check these on the way out.
        if kind == 'custom' then custom[#custom + 1] = GetHashKey(name) end
    end
    table.sort(names)
    if #names > 256 then limit('more than 256 replacement sectors') end
    for i = #names, 257, -1 do names[i] = nil end
    return names, custom, counts
end

function MapStreams.inspect(map)
    local ok, placements, custom, counts = pcall(scan, map, false)
    if ok then return placements, custom, counts end
    print(('[%s] Could not inspect %s/stream: %s'):format(GetCurrentResourceName(), map, placements))
end

local detected = {}
function MapStreams.hasPlacement(map)
    if detected[map] == nil then
        local ok, found = pcall(scan, map, true)
        detected[map] = ok and found == true
    end
    return detected[map]
end

function MapStreams.invalidate()
    detected = {}
end
