local resource = GetCurrentResourceName()
local prefix = resource .. ':'

local function readyAtStage(job)
    return MapStreaming.validPed(job) and #(GetEntityCoords(job.ped) - job.stage) < 1.0
        and GetInteriorFromEntity(job.ped) == 0 and not next(job.resident)
        and GetNumberOfStreamingRequests() == 0
        and (not job.layoutChange or GetGameTimer() - job.layoutChange >= MapTiming.streamOutDelay)
end

RegisterNetEvent(prefix .. 'refresh', function(id)
    local job = MapClient.active
    if source ~= 65535 or not job or job.id ~= id or not job.away
        or job.refreshRequested or job.result then return end
    -- Streaming can resume during the round trip to the server.
    if not readyAtStage(job) then
        TriggerServerEvent(prefix .. 'ack', id, 'cancel')
        return
    end
    job.refreshRequested = true
    job.deadline = GetGameTimer() + MapTiming.restartTimeout
    MapClient.progress(job, 'refresh')
    if job.passive then
        TriggerServerEvent(prefix .. 'ack', id, 'ready')
    else
        -- Only the requesting player needs the refresh ACE.
        ExecuteCommand('refresh')
    end
end)

RegisterNetEvent(prefix .. 'result', function(id, status, detail)
    local job = MapClient.active
    if source == 65535 and job and job.id == id and not job.result then
        job.result, job.detail = status, detail
    end
end)

AddEventHandler('onClientResourceStop', function(name)
    local job = MapClient.active
    if job and name == job.map and job.refreshRequested then
        MapClient.progress(job, 'restart')
        job.stoppedAt, job.startedAt = GetGameTimer(), nil
    end
end)

AddEventHandler('onClientResourceStart', function(name)
    local job = MapClient.active
    if job and name == job.map and job.stoppedAt and not job.startedAt then
        MapClient.progress(job, 'load')
        job.startedAt = GetGameTimer()
    end
end)

-- An offline resource can be absent from the client's registry.
local function isUnloaded(map)
    local state = GetResourceState(map)
    return state == 'stopped' or state == 'missing' or state == 'uninitialized' or state == 'unknown'
end

local function waitForReload(job)
    -- Early arrivals must not spend their restart timeout waiting for slower players.
    job.deadline = GetGameTimer() + MapTiming.restartTimeout
    if job.shared then
        job.deadline = job.begin + 2 * MapTiming.streamTimeout + MapTiming.streamOutDelay + 8000
    end
    while MapStreaming.validPed(job) and GetGameTimer() < job.deadline do
        if job.result and job.result ~= 'started' then return job.result end
        if job.stoppedAt and not job.startedAt and not job.acknowledged
            and not next(job.resident) and isUnloaded(job.map)
            and MapStreaming.settled(job, job.stoppedAt, MapTiming.settleDelay) then
            job.acknowledged = true
            TriggerServerEvent(prefix .. 'ack', job.id, 'unloaded')
        end
        if job.result == 'started' and job.startedAt and GetResourceState(job.map) == 'started' then
            -- The server can restore a stopped map on its own after a lost acknowledgement.
            if not job.acknowledged then return 'timeout' end
            if MapStreaming.settled(job, job.startedAt, MapTiming.settleDelay) then return 'started' end
        end
        Wait(50)
    end
    return 'timeout'
end

local function fadeOut()
    DoScreenFadeOut(250)
    local start = GetGameTimer()
    while not IsScreenFadedOut() and GetGameTimer() - start < 1000 do Wait(0) end
    return IsScreenFadedOut()
end

local function runReload(job)
    FreezeEntityPosition(job.ped, true)
    if not fadeOut() then return 'cancelled' end

    -- A map load can start its own fade while the player is still away.
    CreateThread(function()
        while MapClient.active == job and not job.waiting do
            if IsScreenFadingIn() or IsScreenFadedIn() then DoScreenFadeOut(0) end
            Wait(0)
        end
    end)

    MapClient.progress(job, 'stage')
    if not job.result and MapStreaming.streamAt(job, job.stage, false) then
        MapClient.progress(job, 'unload')
        local start = GetGameTimer()
        while MapStreaming.validPed(job) and not job.result do
            local pending = next(job.resident)
            if not pending and MapStreaming.settled(job, start, MapTiming.streamOutDelay) then break end
            if GetGameTimer() - start >= MapTiming.streamOutDelay + MapTiming.streamTimeout then
                print(('[%s] Cancelled %s before stop: %s.'):format(resource, job.map,
                    pending and ('placement %s still loaded'):format(pending) or 'streaming still busy'))
                job.result = 'stream_busy'
                break
            end
            Wait(50)
        end
        if not MapStreaming.validPed(job) then return 'cancelled' end
        if not job.result and (#(GetEntityCoords(job.ped) - job.stage) >= 1.0
            or GetInteriorFromEntity(job.ped) ~= 0) then
            job.result = 'staging'
        end
        if not job.result then
            job.away = true
            if job.shared then MapClient.progress(job, 'players') end
            TriggerServerEvent(prefix .. 'ack', job.id, 'away')
            local status = waitForReload(job)
            if status == 'timeout' or status == 'failed' then return status end
        end
    elseif not job.result then
        job.result = 'staging'
    end

    if job.shared and not job.away then TriggerServerEvent(prefix .. 'ack', job.id, 'cancel') end

    if not MapStreaming.validPed(job) then return 'cancelled' end
    if GetResourceState(job.map) ~= 'started' then return 'unsafe' end
    MapClient.progress(job, 'return')
    if Config.Debug and job.result == 'started' then
        print(('[%s] Returning to %s %d ms after client start.'):format(
            resource, job.map, GetGameTimer() - job.startedAt))
    end
    if MapStreaming.streamAt(job, job.origin, job.inside, true) and GetResourceState(job.map) == 'started' then
        local missing = MapStreaming.missingSector(job)
        if missing then
            print(('[%s] %s reloaded but %s did not stream back in.'):format(resource, job.map, missing))
            job.detail = missing
            return 'stream_unconfirmed'
        end
        if job.result == 'started' then return 'success' end
        return job.result or 'cancelled'
    end
    if not MapStreaming.validPed(job) then return 'cancelled' end
    return 'unsafe'
end

local function cleanup(job, interrupted)
    if job.waiting then MapClient.closeMenu(true) end
    MapStreaming.clear(job)
    MapClient.finishProgress()
    if DoesEntityExist(job.ped) then
        if interrupted and not job.waiting and job.moved and MapStreaming.validPed(job) then
            MapStreaming.move(job, job.away and job.stage or job.origin)
        end
        FreezeEntityPosition(job.ped, false)
    end
    if not job.waiting then DoScreenFadeIn(250) end
    MapClient.active = nil
    if not job.waiting then TriggerServerEvent(prefix .. 'ack', job.id, 'done') end
end

RegisterNetEvent(prefix .. 'prepare', function(id, map, placements, custom, limited, shared, passive)
    if source ~= 65535 then return end
    if MapClient.active then
        if MapClient.active.id ~= id then TriggerServerEvent(prefix .. 'ack', id, 'done') end
        return
    end
    MapClient.closeMenu()
    local ped = PlayerPedId()
    if not IsPedOnFoot(ped) or IsEntityDead(ped) or IsEntityPositionFrozen(ped)
        or IsEntityInAir(ped) or IsPedRagdoll(ped) or IsEntityAttached(ped)
        or not IsScreenFadedIn() or IsNewLoadSceneActive() or IsPlayerSwitchInProgress()
        or GetResourceState(map) ~= 'started' then
        TriggerServerEvent(prefix .. 'ack', id, 'done')
        MapClient.showFailure('unavailable', map, nil, nil, passive, passive)
        return
    end

    local origin = GetEntityCoords(ped)
    local stage = MapStreaming.stagingPoint(origin)
    if not stage then
        TriggerServerEvent(prefix .. 'ack', id, 'done')
        MapClient.showFailure('staging', map, nil, nil, passive, passive)
        return
    end
    local job = {
        id = id,
        map = map,
        begin = GetGameTimer(),
        shared = shared,
        passive = passive,
        limited = limited,
        ped = ped,
        origin = origin,
        stage = stage,
        heading = GetEntityHeading(ped),
        inside = GetInteriorFromEntity(ped) ~= 0
    }
    MapStreaming.track(job, placements, custom)
    MapClient.active = job
    TriggerEvent(prefix .. 'onReloadStart', map, shared == true, passive == true)

    local ok, key = xpcall(runReload, debug.traceback, job)
    if MapClient.active ~= job then return end

    if MapStreaming.validPed(job) and (key == 'unsafe' or key == 'timeout' or key == 'failed') then
        local checked, safe = xpcall(MapStreaming.recover, debug.traceback, job)
        if not checked then print(safe) end
        if not safe and MapStreaming.validPed(job) and MapClient.active == job then
            -- Do not drop the player through unconfirmed ground. Allow an admin
            -- teleport or late collision to restore a safe position.
            job.waiting = true
            MapStreaming.clear(job)
            MapClient.finishProgress()
            DoScreenFadeIn(250)
            MapClient.showFailure('no_floor', map)
            TriggerServerEvent(prefix .. 'ack', job.id, 'done')
            MapStreaming.waitForGround(job)
        end
    end

    if MapClient.active ~= job then return end
    cleanup(job, not ok)
    if not ok then
        print(('^1[%s] %s^7'):format(resource, key))
        key = 'cancelled'
    end
    if job.moved and MapStreaming.validPed(job) and #(GetEntityCoords(ped) - origin) > 1.0 then
        print(('[%s] Saved position before reload of %s: %.3f, %.3f, %.3f, heading %.2f')
            :format(resource, map, origin.x, origin.y, origin.z, job.heading))
    end
    local elapsed = GetGameTimer() - job.begin
    if Config.Debug then
        print(('[%s] #%d %s finished in %d ms: %s'):format(resource, job.id, map, elapsed, key))
    end
    if key == 'success' then
        if not passive then RecordReload(map, elapsed) end
        TriggerEvent(prefix .. 'onReloadComplete', map, elapsed)
    elseif not job.waiting then
        MapClient.showFailure(key, map, nil, job.detail, passive)
    end
end)

AddEventHandler('onResourceStop', function(name)
    if name ~= resource then return end
    MapClient.closeMenu()
    local job = MapClient.active
    if job then
        cleanup(job, true)
        if not job.waiting then MapClient.showFailure('cancelled', job.map, nil, nil, false, true) end
    end
end)
