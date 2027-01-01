local resource = GetCurrentResourceName()
local prefix = resource .. ':'

local active
local sequence = 0

local function trace(job, step)
    if Config.Debug then
        print(('[%s] #%d %s +%d ms: %s'):format(resource, job.id, job.map, GetGameTimer() - job.begin, step))
    end
end

local function reject(player, map, reason, seconds, detail)
    local name = type(map) == 'string' and #map <= 128 and map or nil
    TriggerClientEvent(prefix .. 'notice', player, reason, seconds, detail, name)
end

local function release(job)
    if active ~= job then return end
    trace(job, 'released')
    active = nil
    MapRegistry.finish(job)
    MapBrowser.queueUpdate()
end

local function result(job, status, detail)
    trace(job, status)
    job.phase = 'returning'
    for player in pairs(job.members) do
        local denied = status == 'denied' or status == 'refresh_denied'
        local reason = denied and player ~= job.player and 'cancelled' or status
        TriggerClientEvent(prefix .. 'result', player, job.id, reason, detail)
    end
    SetTimeout(MapTiming.restartTimeout + 3 * MapTiming.streamTimeout + 5000, function()
        release(job)
    end)
end

-- Finish a reload even if the player leaves or the client acknowledgement is lost.
local function resumeReload(job, confirmed)
    if active ~= job or job.phase ~= 'stopped' then return end
    job.phase = 'starting'
    if GetResourceState(job.map) == 'stopped' then
        local ok, err = pcall(StartResource, job.map)
        if not ok then print(('^1[%s] %s^7'):format(resource, err)) end
    end
    if GetResourceState(job.map) ~= 'started' then
        print(('^1[%s] Failed to start %s. Check its errors in the server console.^7')
            :format(resource, job.map))
        return result(job, 'failed')
    end
    -- A recovery start restores the map but cannot confirm a safe client return.
    result(job, confirmed and 'started' or 'timeout')
end

-- Snapshot the players once. Never stop a map under a new, unstaged player.
local function participants(requester)
    local shared = false
    local members = { [requester] = 'preparing' }
    if not Config.SoloOnly then
        for _, id in ipairs(GetPlayers()) do
            local player = tonumber(id)
            if player ~= requester then
                members[player] = 'preparing'
                shared = true
            end
        end
    end
    return members, shared
end

local function checkGroup(job)
    local reason = MapRegistry.checkAccess(job.player)
    if reason then return reason end
    if not Config.SoloOnly then
        for _, id in ipairs(GetPlayers()) do
            if not job.members[tonumber(id)] then return 'group_cancelled' end
        end
    end
end

local function everyone(job, state)
    for _, step in pairs(job.members) do
        if step ~= state then return false end
    end
    return true
end

local function beforeStop(job)
    return job.phase == 'preparing' or job.phase == 'checking' or job.phase == 'refreshing'
end

local function leave(job, player)
    job.members[player] = nil
    if not next(job.members) then
        resumeReload(job)
        release(job)
    elseif beforeStop(job) then
        result(job, 'group_cancelled')
    elseif job.phase == 'stopped' and everyone(job, 'unloaded') then
        resumeReload(job, true)
    end
end

local function requestRefresh(job)
    local reason = checkGroup(job)
    if reason then return result(job, reason) end
    job.phase = 'refreshing'
    trace(job, job.phase)
    TriggerClientEvent(prefix .. 'refresh', job.player, job.id)
    SetTimeout(math.min(10000, MapTiming.restartTimeout // 2), function()
        if active == job and job.phase == 'refreshing' then result(job, 'refresh_timeout') end
    end)
end

local function checkReload(player, map)
    if active then return 'busy' end
    local reason = MapRegistry.checkAccess(player)
    if reason then return reason end
    local failure, detail = MapRegistry.checkTarget(map)
    if failure then return failure, nil, detail end
    local remaining, key = MapRegistry.cooldownRemaining(map, GetGameTimer())
    if remaining then return key, math.ceil(remaining / 1000) end
end

RegisterNetEvent(prefix .. 'request', function(map)
    local player = tonumber(source) or source
    local reason, seconds, detail = checkReload(player, map)
    if reason then return reject(player, map, reason, seconds, detail) end
    local placements, custom, counts = MapStreams.inspect(map)
    if not placements then return reject(player, map, 'info_failed') end
    sequence = sequence + 1
    local job = {
        id = sequence,
        player = player,
        map = map,
        phase = 'preparing',
        begin = GetGameTimer()
    }
    job.members, job.shared = participants(player)
    trace(job, 'preparing')
    active = job
    for member in pairs(job.members) do
        TriggerClientEvent(prefix .. 'prepare', member, job.id, map, placements, custom,
            counts and counts.limited, job.shared, member ~= player)
    end
    SetTimeout(2 * MapTiming.streamTimeout + MapTiming.streamOutDelay + 5000, function()
        if active == job and (job.phase == 'preparing' or job.phase == 'checking') then
            result(job, job.shared and 'group_cancelled' or 'cancelled')
        end
    end)
end)

RegisterNetEvent(prefix .. 'ack', function(id, step)
    local job, player = active, tonumber(source) or source
    if not job or id ~= job.id or not job.members[player] then return end
    if step == 'done' then
        leave(job, player)
    elseif step == 'cancel' and beforeStop(job) then
        result(job, player == job.player and 'stream_busy' or 'group_cancelled')
    elseif step == 'away' and job.phase == 'preparing' then
        job.members[player] = 'away'
        if not everyone(job, 'away') then return end
        if not job.shared then return requestRefresh(job) end
        -- Recheck every other client before the requester runs the single refresh.
        job.phase = 'checking'
        job.members[job.player] = 'ready'
        for member in pairs(job.members) do
            if member ~= job.player then TriggerClientEvent(prefix .. 'refresh', member, id) end
        end
        SetTimeout(5000, function()
            if active == job and job.phase == 'checking' then result(job, 'group_cancelled') end
        end)
    elseif step == 'ready' and job.phase == 'checking' and job.members[player] == 'away' then
        job.members[player] = 'ready'
        if everyone(job, 'ready') then requestRefresh(job) end
    elseif step == 'unloaded' and job.phase == 'stopped' then
        job.members[player] = 'unloaded'
        if everyone(job, 'unloaded') then resumeReload(job, true) end
    end
end)

-- Only FXServer's completed scan can advance a staged reload.
AddEventHandler('onResourceListRefresh', function()
    MapStreams.invalidate()
    MapBrowser.queueUpdate()
    local job = active
    if not job or job.phase ~= 'refreshing' then return end
    local reason = checkGroup(job)
    if reason then return result(job, reason) end
    local failureReason, detail = MapRegistry.checkTarget(job.map)
    if failureReason then return result(job, failureReason, detail) end
    job.phase = 'stopping'
    local stopped, failure = pcall(StopResource, job.map)
    if not stopped or GetResourceState(job.map) ~= 'stopped' then
        print(('^1[%s] Cannot stop %s: %s^7'):format(resource, job.map, tostring(failure)))
        return result(job, 'stop_failed')
    end
    trace(job, 'stopped')
    job.phase, job.stopped = 'stopped', true
    -- Do not leave a map offline if the stop acknowledgement gets lost.
    SetTimeout(MapTiming.settleDelay + 4000, function() resumeReload(job) end)
end)

AddEventHandler('playerDropped', function()
    local player = tonumber(source) or source
    local job = active
    if job and job.members[player] then leave(job, player) end
    MapBrowser.disconnect(player)
end)

AddEventHandler('onResourceStop', function(name)
    MapBrowser.queueUpdate(name)
    if name == resource and active then
        resumeReload(active)
    end
end)

-- Only expose a snapshot. The member list and restart controls stay private.
function MapRegistry.activeReload()
    if not active then return nil end
    return {
        id = active.id,
        map = active.map,
        source = active.player,
        phase = active.phase,
        shared = active.shared,
        elapsedMs = GetGameTimer() - active.begin
    }
end
