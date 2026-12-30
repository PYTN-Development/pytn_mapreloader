local resource = GetCurrentResourceName()
local prefix = resource .. ':'
local lastMap = {}
local originalOverrides = {}
local active, finishedAt
local sequence = 0

local function reject(player, reason)
    TriggerClientEvent(prefix .. 'notice', player, reason)
end

local function dependsOn(name, key, targets)
    for i = 0, GetNumResourceMetadata(name, key) - 1 do
        if targets[GetResourceMetadata(name, key, i)] then return true end
    end
end

local function checkAccess(player)
    if not IsPlayerAceAllowed(player, Config.Permission) then return 'denied' end
    if Config.SoloOnly and #GetPlayers() > 1 then return 'solo' end
    if not IsPlayerAceAllowed(player, 'command.refresh') then return 'refresh_denied' end
end

local function checkTarget(map)
    if map == nil then return 'usage' end
    if type(map) ~= 'string' or #map > 128 or not map:match('^[%w_][%w_.%-]*$')
        or map == resource then return 'invalid' end

    if GetResourceState(map) ~= 'started' then return 'inactive' end
    if GetNumResourceMetadata(map, 'server_only') > 0 then return 'invalid' end
    if Config.Maps ~= nil then
        if Config.Maps[map] ~= true then return 'invalid' end
    elseif GetNumResourceMetadata(map, 'this_is_a_map') == 0 then
        return 'invalid'
    end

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
                return 'dependent'
            end
        end
    end
    if not found then return 'invalid' end
end

local function release(job)
    if active ~= job then return end
    active = nil
    finishedAt = GetGameTimer()
end

local function result(job, status, overrides)
    job.phase = 'returning'
    TriggerClientEvent(prefix .. 'result', job.player, job.id, status, overrides)
    SetTimeout(Config.RestartTimeout + 2 * Config.StreamTimeout + 5000, function()
        release(job)
    end)
end

-- FXServer returns the current mounted entry for an already registered name.
-- Keep the first snapshot for this connection. F7 must reapply changed paths
-- after each stop, even if the latest edit only touched the manifest.
local replacements = { ybn = true, ymap = true, ydr = true, ytd = true, ydd = true }
local function streamOverrides(job, snapshot)
    local map, player = job.map, job.player
    local folder = Config.OverrideFolders and Config.OverrideFolders[map]
    if not folder then return end
    local originals = originalOverrides[player] or {}
    if snapshot and originals[map] then return end
    assert(folder:match('^[%w_%-]+$'), 'Invalid override directory')
    local path = 'stream/' .. folder .. '/'
    local files = assert(io.readdir('@' .. map .. '/' .. path))
    local names = {}
    for name in files:lines() do
        local ext = name:match('^[%w_@%-]+%.(%w+)$')
        if ext and replacements[ext:lower()] then names[#names + 1] = name end
    end
    files:close()
    local hashes, entries = {}, {}
    for _, name in ipairs(names) do
        local cache = RegisterResourceAsset(map, path .. name)
        local entry = cache and json.decode(cache)
        assert(entry and entry.isResource and entry.size < 0xffffff
            and #entry.hash == 40 and entry.hash:match('^%x+$'), 'Unsupported override ' .. name)
        hashes[name] = entry.hash
        if not snapshot and originals[map][name] ~= entry.hash then
            entries[#entries + 1] = { path = 'v' .. entry.hash .. '/' .. name, cache = cache }
        end
    end
    if snapshot then
        originals[map] = hashes
        originalOverrides[player] = originals
    elseif #entries > 0 then
        return entries
    end
end

-- Once stopped, recovery must run even if the player leaves or loses permission.
local function restart(job)
    if active ~= job or job.phase ~= 'stopped' then return end
    job.phase = 'starting'
    if GetResourceState(job.map) == 'stopped' then
        StartResource(job.map)
    end
    if GetResourceState(job.map) ~= 'started' then
        print(('^1[%s] Failed to start %s. Check its errors in the server console.^7')
            :format(resource, job.map))
        return result(job, 'failed')
    end
    lastMap[job.player] = job.map
    local ok, overrides = pcall(streamOverrides, job, false)
    if not ok then
        print(('^1[%s] Cannot register replacements for %s: %s^7'):format(resource, job.map, overrides))
        return result(job, 'override_failed')
    end
    result(job, 'started', overrides)
end

RegisterNetEvent(prefix .. 'request', function(map)
    local player = source
    if active then return reject(player, 'busy') end
    if finishedAt and GetGameTimer() - finishedAt < Config.Cooldown then
        return reject(player, 'cooldown')
    end
    if map == nil then map = lastMap[player] end
    local reason = checkAccess(player) or checkTarget(map)
    if reason then return reject(player, reason) end

    sequence = sequence + 1
    local job = { player = player, id = sequence, map = map, phase = 'preparing' }
    active = job
    TriggerClientEvent(prefix .. 'prepare', player, job.id, map)
    SetTimeout(Config.StreamTimeout + Config.StreamOutDelay + 5000, function()
        if active == job and job.phase == 'preparing' then result(job, 'cancelled') end
    end)
end)

RegisterNetEvent(prefix .. 'ack', function(id, step)
    local job = active
    if not job or source ~= job.player or id ~= job.id then return end
    if step == 'done' then
        restart(job)
        release(job)
    elseif step == 'away' and job.phase == 'preparing' then
        local reason = checkAccess(job.player)
        if reason then return result(job, reason) end
        job.phase = 'refreshing'
        TriggerClientEvent(prefix .. 'refresh', job.player, job.id)
        SetTimeout(math.min(10000, Config.RestartTimeout // 2), function()
            if active == job and job.phase == 'refreshing' then result(job, 'cancelled') end
        end)
    elseif step == 'unloaded' and job.phase == 'stopped' then
        restart(job)
    end
end)

-- Only FXServer's completed scan can advance a pending reload.
AddEventHandler('onResourceListRefresh', function()
    local job = active
    if not job or job.phase ~= 'refreshing' then return end
    local reason = checkAccess(job.player) or checkTarget(job.map)
    if reason then return result(job, reason) end
    local ok, err = pcall(streamOverrides, job, true)
    if not ok then
        print(('^1[%s] Cannot inspect replacements for %s: %s^7'):format(resource, job.map, err))
        return result(job, 'cancelled')
    end
    job.phase = 'stopping'
    StopResource(job.map)
    if GetResourceState(job.map) ~= 'stopped' then
        return result(job, 'cancelled')
    end
    job.phase = 'stopped'
    -- Do not leave a map offline if the stop acknowledgement gets lost.
    SetTimeout((Config.SettleDelay or 1500) + 4000, function() restart(job) end)
end)

AddEventHandler('playerDropped', function()
    local player = source
    local job = active
    if job and player == job.player then
        restart(job)
        release(job)
    end
    lastMap[player] = nil
    originalOverrides[player] = nil
end)

AddEventHandler('onResourceStop', function(name)
    if name == resource and active then restart(active) end
end)
