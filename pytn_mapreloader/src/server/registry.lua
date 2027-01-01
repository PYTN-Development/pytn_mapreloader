local resource = GetCurrentResourceName()

local lastReload = {}
local finishedAt

local function dependsOn(name, key, targets)
    for i = 0, GetNumResourceMetadata(name, key) - 1 do
        if targets[GetResourceMetadata(name, key, i)] then return true end
    end
end

local function checkAccess(player, browsing)
    if not IsPlayerAceAllowed(player, Config.Permission) then return 'denied' end
    if not browsing and Config.SoloOnly and #GetPlayers() > 1 then return 'solo' end
    if not IsPlayerAceAllowed(player, 'command.refresh') then return 'refresh_denied' end
end

local function validName(map)
    return type(map) == 'string' and #map <= 128 and map ~= resource
        and map:match('^[%w_][%w_.%-]*$') ~= nil
end

-- Match literal segments in order. Only '*' can consume extra characters.
local function matchesWildcard(map, pattern)
    local cursor = 1
    for offset, part in pattern:gmatch('()([^*]+)') do
        if offset + #part > #pattern then
            return #map - #part + 1 >= cursor and map:sub(-#part) == part
        end
        local first, last = map:find(part, cursor, true)
        if not first or (offset == 1 and first ~= 1) then return false end
        cursor = last + 1
    end
    return true
end

local function matchesAnyWildcard(map, rules)
    for pattern, enabled in pairs(rules) do
        if enabled == true and type(pattern) == 'string' and pattern:find('*', 1, true)
            and matchesWildcard(map, pattern) then
            return true
        end
    end
    return false
end

local function permittedMap(map)
    if GetNumResourceMetadata(map, 'server_only') > 0 then return false end
    local rules = Config.Maps
    if rules ~= nil then
        if type(rules) ~= 'table' then return false end
        -- Exact entries can include legacy maps or exclude a wildcard match.
        if rules[map] ~= nil then return rules[map] == true end
        if not matchesAnyWildcard(map, rules) then return false end
    end
    return GetNumResourceMetadata(map, 'this_is_a_map') > 0 or MapStreams.hasPlacement(map)
end

local function checkTarget(map)
    if map == nil then return 'usage' end
    if not validName(map) then return 'invalid' end
    if GetResourceState(map) ~= 'started' then return 'inactive' end
    if not permittedMap(map) then return 'invalid' end

    -- Require a real resource name (no provide aliases). Avoid cascading stops.
    local found = false
    local targets = { [map] = true }
    for i = 0, GetNumResourceMetadata(map, 'provide') - 1 do
        targets[GetResourceMetadata(map, 'provide', i)] = true
    end
    for i = 0, GetNumResources() - 1 do
        local name = GetResourceByFindIndex(i)
        if name == map then
            found = true
        elseif name and GetResourceState(name) == 'started' then
            -- The Lua manifest loader also strips the final s from 'dependencies'.
            if dependsOn(name, 'dependency', targets) or dependsOn(name, 'dependencie', targets) then
                print(('[%s] Cannot reload %s while %s depends on it.'):format(resource, map, name))
                return 'dependent', name
            end
        end
    end
    if not found then return 'invalid' end
end

local function cooldownRemaining(map, now)
    local global = finishedAt and Config.Cooldown - (now - finishedAt) or 0
    local specific = lastReload[map] and (Config.MapCooldown or 30000) - (now - lastReload[map]) or 0
    if specific > 0 and specific >= global then return specific, 'map_cooldown' end
    if global > 0 then return global, 'cooldown' end
end

local function finish(job)
    finishedAt = GetGameTimer()
    if job.stopped then lastReload[job.map] = finishedAt end
end

MapRegistry = {
    validName = validName,
    permittedMap = permittedMap,
    checkAccess = checkAccess,
    checkTarget = checkTarget,
    cooldownRemaining = cooldownRemaining,
    finish = finish
}
