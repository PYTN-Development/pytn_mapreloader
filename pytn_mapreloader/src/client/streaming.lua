local resource = GetCurrentResourceName()

local loadedMaps = {}

-- Resource events and the game's map streaming run on different schedules.
local function mapActivity(hash, loaded)
    if type(hash) ~= 'number' then return end
    -- Keep the current set between reloads, including placements loaded before /reloadmap.
    loadedMaps[hash] = loaded or nil
    local active = MapClient.active
    if not active then return end
    active.lastChange = GetGameTimer()
    if active.custom[hash] then
        active.resident[hash] = loaded or nil
        active.layoutChange = active.lastChange
    end
    local check = active.expected and active.expected[hash]
    if check then
        if not loaded and not active.startedAt then check.required = true end
        if active.refreshRequested then check.loaded = loaded end
    end
end

AddEventHandler('mapDataLoaded', function(hash) mapActivity(hash, true) end)
AddEventHandler('mapDataUnloaded', function(hash) mapActivity(hash, false) end)

local function settled(job, since, minimum)
    local now = GetGameTimer()
    if GetNumberOfStreamingRequests() > 0 then job.lastChange = now end
    if job.layoutChange then since = math.max(since, job.layoutChange) end
    return now - since >= minimum and now - (job.lastChange or since) >= 300
end

-- Only check placements that streamed out nearby during this reload.
local function trackReturn(placements)
    if not placements then return end
    local expected = {}
    for _, name in ipairs(placements) do
        expected[GetHashKey(name)] = { name = name }
    end
    return expected
end

local function missingSector(job)
    if job.result ~= 'started' or not job.expected then return end
    for _, check in pairs(job.expected) do
        if check.required and not check.loaded then return check.name end
    end
end

local function track(job, placements, custom)
    job.expected = trackReturn(placements)
    job.custom, job.resident = {}, {}
    for _, hash in ipairs(custom or {}) do
        job.custom[hash] = true
        job.resident[hash] = loadedMaps[hash]
    end
end

local function stagingPoint(origin, exclude)
    local best, distance
    for _, point in ipairs(Config.Staging) do
        local position = vector3(point.x, point.y, point.z)
        local delta = #(position - origin)
        if (not exclude or #(position - exclude) > 1) and (not distance or delta > distance) then
            best, distance = position, delta
        end
    end
    return best
end

local function validPed(job)
    return PlayerPedId() == job.ped and DoesEntityExist(job.ped)
        and not IsEntityDead(job.ped) and IsPedOnFoot(job.ped)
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
    if job.probePos and #(job.probePos - pos) > 0.1 then job.probe = nil end
    if not job.probe then
        job.probePos = pos
        job.probe = StartShapeTestLosProbe(pos.x, pos.y, pos.z + 0.2,
            pos.x, pos.y, pos.z - 1.65, 17, job.ped, 4)
    end
    local state, hit, _, normal = GetShapeTestResult(job.probe)
    if state ~= 1 then job.probe = nil end
    return state == 2 and (hit == 1 or hit == true) and normal.z > 0.45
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
    if pos ~= job.origin and interior ~= 0 and not job.waiting then return 'staging inside' end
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
    local delay = MapTiming.returnDelay
    local sectorDeadline = MapTiming.streamTimeout * 0.8
    while validPed(job) and GetGameTimer() - start < MapTiming.streamTimeout do
        Wait(0)
        -- Another player may have cancelled while this client was still moving away.
        if job.phase == 'stage' and job.result then return false end
        local elapsed = GetGameTimer() - start
        if elapsed >= nextRequest then
            nextRequest = elapsed + 200
            if IsEntityWaitingForWorldCollision(job.ped) or not HasCollisionLoadedAroundEntity(job.ped) then
                requestCollision(pos)
            end
        end
        if returning and GetResourceState(job.map) ~= 'started' then return false end
        -- Once back, unrelated streaming must not prevent the floor check indefinitely.
        if returning and elapsed < delay + MapTiming.streamTimeout // 3 and not settled(job, start, delay) then
            issue = 'streaming in progress'
        elseif returning and elapsed < sectorDeadline and missingSector(job) then
            issue = 'waiting for map data'
        elseif elapsed >= 250 then
            if returning then MapClient.progress(job, 'floor') end
            issue = locationIssue(job, pos, needInterior)
            if not issue then return true end
            if issue == 'staging inside' and elapsed > MapTiming.streamOutDelay then return false end
        end
    end
    if validPed(job) then
        print(('[%s] %s timed out for %s at %.3f, %.3f, %.3f (%s).')
            :format(resource, pos == job.origin and 'Return' or 'Staging', job.map, pos.x, pos.y, pos.z, issue))
    end
    return false
end

local function recover(job)
    MapClient.progress(job, 'recover')
    -- The stage itself may have lost collision while the map was offline.
    if streamAt(job, job.stage, false) then return true end
    local backup = stagingPoint(job.origin, job.stage)
    if backup and streamAt(job, backup, false) then
        job.stage = backup
        return true
    end
    return false
end

local function waitForGround(job)
    while MapClient.active == job and validPed(job) do
        local pos = GetEntityCoords(job.ped)
        requestCollision(pos)
        if not locationIssue(job, pos, false) then break end
        Wait(250)
    end
end

MapStreaming = {
    track = track,
    settled = settled,
    missingSector = missingSector,
    stagingPoint = stagingPoint,
    validPed = validPed,
    move = move,
    streamAt = streamAt,
    clear = clearStreaming,
    recover = recover,
    waitForGround = waitForGround
}
