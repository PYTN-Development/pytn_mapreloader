local resource = GetCurrentResourceName()
local prefix = resource .. ':'
local settleDelay = Config.SettleDelay or 1500
local active

local function notify(key, map)
    BeginTextCommandThefeedPost('STRING')
    AddTextComponentSubstringPlayerName(Translate(key, map))
    EndTextCommandThefeedPostTicker(false, false)
end

RegisterCommand(Config.Command, function(_, args)
    if active then return end
    if #args > 1 then return notify('usage') end
    TriggerServerEvent(prefix .. 'request', args[1])
end, false)
RegisterKeyMapping(Config.Command, Translate('binding'), 'keyboard', Config.DefaultKey)

RegisterNetEvent(prefix .. 'notice', function(key)
    if source == 65535 then notify(key) end
end)

RegisterNetEvent(prefix .. 'refresh', function(id)
    local job = active
    if source ~= 65535 or not job or job.id ~= id or not job.away
        or job.refreshRequested or job.result then return end
    -- Send the server command with the requesting player's ACE permissions.
    job.refreshRequested = true
    ExecuteCommand('refresh')
end)

RegisterNetEvent(prefix .. 'result', function(id, status, overrides)
    if source == 65535 and active and active.id == id and not active.result then
        active.result, active.overrides = status, overrides
    end
end)

AddEventHandler('onClientResourceStop', function(name)
    local job = active
    if job and name == job.map and job.refreshRequested then
        job.stoppedAt, job.startedAt = GetGameTimer(), nil
    end
end)

AddEventHandler('onClientResourceStart', function(name)
    local job = active
    if job and name == job.map and job.stoppedAt and not job.startedAt then
        job.startedAt = GetGameTimer()
    end
end)

-- Resource events and the game's map streaming run on different schedules.
local function mapActivity()
    if active then active.lastChange = GetGameTimer() end
end
AddEventHandler('mapDataLoaded', mapActivity)
AddEventHandler('mapDataUnloaded', mapActivity)

local function settled(job, since, minimum, extra)
    local now = GetGameTimer()
    if GetNumberOfStreamingRequests() > 0 then job.lastChange = now end
    -- Unrelated parts of the world can keep streaming indefinitely.
    return now - since >= minimum and (now - (job.lastChange or since) >= 300
        or now - since >= minimum + (extra or 2000))
end

local function stagingPoint(origin)
    local best, distance
    for _, point in ipairs(Config.Staging) do
        local position = vector3(point.x, point.y, point.z)
        local delta = #(position - origin)
        if not distance or delta > distance then best, distance = position, delta end
    end
    return best
end

local function validPed(job)
    return PlayerPedId() == job.ped and DoesEntityExist(job.ped)
        and not IsEntityDead(job.ped) and IsPedOnFoot(job.ped)
end

local function waitForRestart(job)
    local start = GetGameTimer()
    while validPed(job) and GetGameTimer() - start < Config.RestartTimeout do
        if job.result and job.result ~= 'started' then return job.result end
        if job.stoppedAt and not job.startedAt and not job.acknowledged
            and settled(job, job.stoppedAt, settleDelay) then
            job.acknowledged = true
            TriggerServerEvent(prefix .. 'ack', job.id, 'unloaded')
        end
        if job.result == 'started' and job.startedAt and GetResourceState(job.map) == 'started' then
            -- Register after the map mount, while still away. Keep the GTA basename
            -- and give each revision a distinct raw streaming path owned by the map.
            if job.overrides and GetGameTimer() > job.startedAt then
                for _, entry in ipairs(job.overrides) do
                    local ok, err = pcall(RegisterStreamingFileFromCache, job.map, entry.path, entry.cache)
                    if not ok then
                        print(('^1[%s] Cannot stream %s: %s^7'):format(resource, entry.path, err))
                        return 'override_failed'
                    end
                end
                job.overrides, job.startedAt = nil, GetGameTimer()
            end
            if not job.overrides and settled(job, job.startedAt, settleDelay) then return 'started' end
        end
        Wait(50)
    end
    return 'timeout'
end

local function clearStreaming(job)
    if job.hd then ClearHdArea() end
    if job.focus then ClearFocus() end
    job.hd, job.focus = false, false
end

local function move(job, pos)
    SetEntityCoordsNoOffset(job.ped, pos.x, pos.y, pos.z, false, false, true)
    SetEntityHeading(job.ped, job.heading)
end

-- A loaded collision sector can still contain a hole where an MLO floor used to be.
local function hasFloor(job, pos)
    if not job.probe then
        job.probe = StartShapeTestLosProbe(pos.x, pos.y, pos.z + 0.2,
            pos.x, pos.y, pos.z - 1.65, 17, job.ped, 4)
    end
    local state, hit, _, normal = GetShapeTestResult(job.probe)
    if state ~= 1 then job.probe = nil end
    return state == 2 and (hit == 1 or hit == true) and normal.z > 0.45
end

local function fadeOut()
    DoScreenFadeOut(250)
    local start = GetGameTimer()
    while not IsScreenFadedOut() and GetGameTimer() - start < 1000 do Wait(0) end
    return IsScreenFadedOut()
end

local function requestCollision(pos)
    RequestCollisionAtCoord(pos.x, pos.y, pos.z)
    RequestAdditionalCollisionAtCoord(pos.x, pos.y, pos.z)
end

local function locationIssue(job, pos, needInterior)
    if #(GetEntityCoords(job.ped) - pos) >= 1.0 then return 'position mismatch' end
    if IsEntityWaitingForWorldCollision(job.ped) then return 'waiting for world collision' end
    if not HasCollisionLoadedAroundEntity(job.ped) then return 'collision not loaded' end
    local interior = GetInteriorFromEntity(job.ped)
    if needInterior and interior == 0 then
        interior = GetInteriorAtCoords(pos.x, pos.y, pos.z)
        if interior == 0 then return 'interior missing' end
    end
    if interior ~= 0 and not IsInteriorReady(interior) then return 'interior not ready' end
    if hasFloor(job, pos) then return end
    -- Outdoors a ground query can confirm a nearby walkable surface if the ray misses.
    if not needInterior and interior == 0 then
        local found, z, normal = GetGroundZAndNormalFor_3dCoord(pos.x, pos.y, pos.z + 0.2)
        if found and z <= pos.z + 0.1 and z >= pos.z - 1.65 and normal.z > 0.45 then return end
    end
    return 'floor not confirmed'
end

local function streamAt(job, pos, needInterior, returning)
    if not validPed(job) then return false end
    clearStreaming(job)
    job.probe, job.moved = nil, true
    move(job, pos)
    if returning then
        -- Keep a single streaming origin at the player. A remote load scene would
        -- compete with the player's location while the new map is streaming in.
        SetFocusEntity(job.ped)
        job.focus = true
        SetHdArea(pos.x, pos.y, pos.z, 80.0)
        job.hd = true
    end
    requestCollision(pos)
    local start, issue = GetGameTimer(), 'initial load'
    local nextRequest = 200
    local delay = math.min(Config.ReturnDelay or 1500, Config.StreamTimeout // 2)
    while validPed(job) and GetGameTimer() - start < Config.StreamTimeout do
        Wait(0)
        local elapsed = GetGameTimer() - start
        if elapsed >= nextRequest then
            nextRequest = elapsed + 200
            if IsEntityWaitingForWorldCollision(job.ped) or not HasCollisionLoadedAroundEntity(job.ped) then
                requestCollision(pos)
            end
        end
        if returning and GetResourceState(job.map) ~= 'started' then return false end
        if returning and not settled(job, start, delay, Config.StreamTimeout // 3) then
            issue = 'streaming in progress'
        elseif elapsed >= 250 then
            issue = locationIssue(job, pos, needInterior)
            if not issue then return true end
        end
    end
    if validPed(job) then
        print(('[%s] %s timed out for %s at %.3f, %.3f, %.3f (%s).')
            :format(resource, pos == job.origin and 'Return' or 'Staging', job.map, pos.x, pos.y, pos.z, issue))
    end
    return false
end

local function reload(job)
    FreezeEntityPosition(job.ped, true)
    if not fadeOut() then return 'cancelled' end

    -- A map load can start its own fade while the player is still away.
    CreateThread(function()
        while active == job do
            if IsScreenFadingIn() or IsScreenFadedIn() then DoScreenFadeOut(0) end
            Wait(0)
        end
    end)

    if not BusyspinnerIsOn() then
        BeginTextCommandBusyspinnerOn('STRING')
        AddTextComponentSubstringPlayerName(Translate('loading', job.map))
        EndTextCommandBusyspinnerOn(5)
        job.spinner = true
    end
    if streamAt(job, job.stage, false) then
        local start = GetGameTimer()
        while validPed(job) and not job.result and not settled(job, start, Config.StreamOutDelay) do
            Wait(50)
        end
        if not validPed(job) then return 'cancelled' end
        if not job.result and (#(GetEntityCoords(job.ped) - job.stage) >= 1.0
            or GetInteriorFromEntity(job.ped) ~= 0) then
            job.result = 'staging'
        end
        if not job.result then
            job.away = true
            TriggerServerEvent(prefix .. 'ack', job.id, 'away')
            local status = waitForRestart(job)
            if status == 'timeout' or status == 'failed' or status == 'override_failed' then return status end
        end
    else
        job.result = 'staging'
    end

    if not validPed(job) then return 'cancelled' end
    if GetResourceState(job.map) ~= 'started' then return 'failed' end
    if streamAt(job, job.origin, job.inside, true)
        and GetResourceState(job.map) == 'started' then
        return job.result == 'started' and 'success' or job.result or 'cancelled'
    end
    if not validPed(job) then return 'cancelled' end
    streamAt(job, job.stage, false)
    return 'unsafe'
end

local function cleanup(job, interrupted)
    clearStreaming(job)
    if job.spinner then BusyspinnerOff() end
    if DoesEntityExist(job.ped) then
        if interrupted and job.moved and validPed(job) then
            move(job, job.away and job.stage or job.origin)
        end
        FreezeEntityPosition(job.ped, false)
    end
    DoScreenFadeIn(250)
    active = nil
    TriggerServerEvent(prefix .. 'ack', job.id, 'done')
end

RegisterNetEvent(prefix .. 'prepare', function(id, map)
    if source ~= 65535 or active then return end
    local ped = PlayerPedId()
    if not IsPedOnFoot(ped) or IsEntityDead(ped) or IsEntityPositionFrozen(ped)
        or IsEntityInAir(ped) or IsPedRagdoll(ped) or IsEntityAttached(ped)
        or not IsScreenFadedIn() or IsNewLoadSceneActive() or IsPlayerSwitchInProgress()
        or GetResourceState(map) ~= 'started' then
        TriggerServerEvent(prefix .. 'ack', id, 'done')
        return notify('unavailable')
    end

    local origin = GetEntityCoords(ped)
    local job = {
        id = id, map = map, ped = ped, origin = origin, stage = stagingPoint(origin),
        heading = GetEntityHeading(ped), inside = GetInteriorFromEntity(ped) ~= 0
    }
    active = job
    local ok, key = xpcall(reload, debug.traceback, job)
    cleanup(job, not ok)
    if not ok then
        print(('^1[%s] %s^7'):format(resource, key))
        key = 'cancelled'
    end
    if job.moved and validPed(job) and #(GetEntityCoords(ped) - origin) > 1.0 then
        print(('[%s] Saved position before reload of %s: %.3f, %.3f, %.3f, heading %.2f')
            :format(resource, map, origin.x, origin.y, origin.z, job.heading))
    end
    notify(key, map)
end)

AddEventHandler('onResourceStop', function(name)
    if name == resource and active then cleanup(active, true) end
end)
