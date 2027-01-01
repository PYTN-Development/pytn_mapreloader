-- Local preferences belong to one server and never grant access to a map.
local key = 'browser:' .. (GetCurrentServerEndpoint() or 'local')
local ok, saved = pcall(json.decode, GetResourceKvpString(key) or '{}')
if not ok or type(saved) ~= 'table' then saved = {} end

local function names(list, limit)
    local result = {}
    if type(list) == 'table' then
        for _, name in ipairs(list) do
            if type(name) == 'string' and #name <= 128 then
                result[#result + 1] = name
                if #result == limit then break end
            end
        end
    end
    return result
end

ReloadProfile = {
    recent = names(saved.recent, 5),
    stats = {}
}
if type(saved.stats) == 'table' then
    for name, stats in pairs(saved.stats) do
        if type(name) == 'string' and type(stats) == 'table'
            and type(stats.count) == 'number' and stats.count > 0
            and type(stats.total) == 'number' and type(stats.last) == 'number' then
            ReloadProfile.stats[name] = stats
        end
    end
end

-- One Windows virtual key. Keep F8 for the console and Escape for cancellation.
local function validShortcut(code)
    if not code or code % 1 ~= 0 then return false end
    return code == 8 or code == 9 or code == 13 or code == 19 or code == 20
        or (code >= 32 and code <= 40) or (code >= 45 and code <= 57)
        or (code >= 65 and code <= 90) or (code >= 96 and code <= 135 and code ~= 108 and code ~= 119)
        or code == 144 or code == 145 or (code >= 186 and code <= 192)
        or (code >= 219 and code <= 223) or code == 226
end

local function preferences(data)
    local code = tonumber(data.quick)
    local profile = ReloadProfile
    profile.quick = validShortcut(code) and code or 0
    profile.quickLabel = profile.quick ~= 0 and type(data.quickLabel) == 'string'
        and #data.quickLabel <= 24 and data.quickLabel or nil
    profile.favorites = names(data.favorites, 4096)
    profile.creators = names(data.creators, 4096)
    profile.query = type(data.query) == 'string' and #data.query <= 512 and data.query or ''
    profile.sort = (data.sort == 'name' or data.sort == 'status') and data.sort or nil
    profile.direction = data.direction == -1 and -1 or 1
    profile.view = (data.view == 'recent' or data.view == 'favorites') and data.view or 'all'
end
preferences(saved)

function SaveReloadPreferences(data)
    if type(data) ~= 'table' then return end
    preferences(data)
    SetResourceKvp(key, json.encode(ReloadProfile))
end

function RecordReload(map, elapsed)
    local recent = ReloadProfile.recent
    for i = #recent, 1, -1 do
        if recent[i] == map then table.remove(recent, i) end
    end
    table.insert(recent, 1, map)
    recent[6] = nil
    local stats = ReloadProfile.stats[map] or {}
    stats.count = (stats.count or 0) + 1
    stats.total = (stats.total or 0) + elapsed
    stats.last = elapsed
    ReloadProfile.stats[map] = stats
    SetResourceKvp(key, json.encode(ReloadProfile))
end
