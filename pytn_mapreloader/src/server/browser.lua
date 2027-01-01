local prefix = GetCurrentResourceName() .. ':'

local lastScan, lastInfo = {}, {}
local viewers = {}
local updateQueued = false

local function describeMap(name, now)
    local description = GetResourceMetadata(name, 'description', 0)
    return {
        name = name,
        description = description and #description <= 256 and description or nil,
        running = GetResourceState(name) == 'started',
        cooldownMs = MapRegistry.cooldownRemaining(name, now) or 0
    }
end

-- Browse the FXServer registry without running a global refresh or changing a map.
local function collectMaps()
    local maps = {}
    local now = GetGameTimer()
    for i = 0, GetNumResources() - 1 do
        local name = GetResourceByFindIndex(i)
        if MapRegistry.validName(name) and MapRegistry.permittedMap(name) then
            maps[#maps + 1] = describeMap(name, now)
        end
    end
    return maps
end

-- One-shot export queries and the live browser share access checks and scan limits.
local function requestMaps(player)
    local reason = MapRegistry.checkAccess(player, true)
    if reason then return nil, reason end
    local now = GetGameTimer()
    if lastScan[player] and now - lastScan[player] < 500 then return nil, 'cooldown' end
    lastScan[player] = now
    return collectMaps()
end

local function requestInfo(player, map)
    local reason = MapRegistry.checkAccess(player, true)
    if reason then return nil, reason end
    if not MapRegistry.validName(map) then return nil, 'invalid' end
    local now = GetGameTimer()
    if lastInfo[player] and now - lastInfo[player] < 300 then return nil, 'info_busy' end
    lastInfo[player] = now
    if GetResourceState(map) == 'missing' or not MapRegistry.permittedMap(map) then
        return nil, 'invalid'
    end
    local _, _, counts = MapStreams.inspect(map)
    if not counts then return nil, 'info_failed' end
    local info = describeMap(map, now)
    info.counts = counts
    return info
end

RegisterNetEvent(prefix .. 'scan', function(id)
    local player = source
    if type(id) ~= 'number' or id % 1 ~= 0 or id < 1 or id > 2147483647 then return end
    local maps, reason = requestMaps(player)
    if maps then viewers[player] = id end
    TriggerClientEvent(prefix .. 'maps', player, id, maps, reason)
end)

RegisterNetEvent(prefix .. 'info', function(id, map)
    local player = source
    if not id or viewers[player] ~= id or not MapRegistry.validName(map) then return end
    local info, reason = requestInfo(player, map)
    TriggerClientEvent(prefix .. 'info', player, id, map, info and info.counts, reason)
end)

RegisterNetEvent(prefix .. 'unwatch', function(id)
    if viewers[source] == id then viewers[source] = nil end
end)

-- A stop event fires before the state settles. Batch changes into one snapshot.
local function queueMapUpdate(name)
    if updateQueued or not next(viewers) then return end
    if name and not (MapRegistry.validName(name) and MapRegistry.permittedMap(name)) then return end
    updateQueued = true
    SetTimeout(150, function()
        updateQueued = false
        local maps
        for player, id in pairs(viewers) do
            local reason = MapRegistry.checkAccess(player, true)
            if reason then
                viewers[player] = nil
                TriggerClientEvent(prefix .. 'maps', player, id, nil, reason)
            else
                maps = maps or collectMaps()
                TriggerClientEvent(prefix .. 'maps', player, id, maps)
            end
        end
    end)
end

AddEventHandler('onResourceStart', queueMapUpdate)

local function disconnect(player)
    lastScan[player], lastInfo[player] = nil, nil
    viewers[player] = nil
end

MapBrowser = {
    collectMaps = collectMaps,
    requestMaps = requestMaps,
    requestInfo = requestInfo,
    queueUpdate = queueMapUpdate,
    disconnect = disconnect
}
