local resource = GetCurrentResourceName()
local prefix = resource .. ':'
local ui = Config.UI or {}

-- The reload controller owns the active job. Menu state stays local to this file.
MapClient = {}

local menuOpen, scanId, menuId = false, 0, nil
local shortcutArmed = false
local pendingError
local closeOnly = false

function MapClient.progress(job, phase)
    if MapClient.active ~= job or job.phase == phase then return end
    job.phase = phase
    local elapsed = GetGameTimer() - job.begin
    if Config.Debug then
        print(('[%s] #%d %s +%d ms: %s'):format(resource, job.id, job.map, elapsed, phase))
    end
    local text = Translate('phase_' .. phase)
    TriggerEvent(prefix .. 'onReloadProgress', job.map, phase, elapsed, text, job.limited == true)
    if ui.Progress == false then return end
    SendNUIMessage({
        type = 'progress', map = job.map, phase = phase, elapsed = elapsed,
        text = text, limited = job.limited and Translate('partial')
    })
end

function MapClient.finishProgress()
    if ui.Progress ~= false then SendNUIMessage({ type = 'finish' }) end
end

local function closeMenu(onlyIfBlocked)
    if not menuId or (onlyIfBlocked and not closeOnly) then return false end
    TriggerServerEvent(prefix .. 'unwatch', menuId)
    menuId, pendingError, closeOnly = nil, nil, false
    if not menuOpen then return true end
    menuOpen = false
    shortcutArmed = false
    SetNuiFocus(false, false)
    SendNUIMessage({ type = 'close' })
    if ui.Browser ~= false then TriggerEvent(prefix .. 'onMenuClose') end
    return true
end

local function openMenu(maps, message, blocked)
    if blocked and ui.Errors == false then return closeMenu() end
    if IsEntityDead(PlayerPedId()) or IsPlayerSwitchInProgress() then return closeMenu() end
    local id = menuId
    closeOnly = blocked == true
    pendingError = nil
    SendNUIMessage({
        type = 'open', id = id, maps = maps,
        locale = Config.Locale, strings = GetTranslations(), profile = ReloadProfile,
        error = message, closeOnly = closeOnly, dialogOnly = ui.Browser == false,
        errorsEnabled = ui.Errors ~= false
    })
    if menuOpen then return end
    menuOpen = true
    SetNuiFocus(true, true)
    if ui.Browser ~= false then TriggerEvent(prefix .. 'onMenuOpen') end
    CreateThread(function()
        while menuId == id do
            if IsEntityDead(PlayerPedId()) or IsPlayerSwitchInProgress() then
                return closeMenu()
            end
            Wait(250)
        end
    end)
end

local function scan(message)
    scanId = scanId + 1
    local id = scanId
    menuId, pendingError = id, message
    local function request()
        if menuId ~= id or menuOpen then return end
        MapClient.lastScanAt = GetGameTimer()
        TriggerServerEvent(prefix .. 'scan', id)
        SetTimeout(8000, function()
            if menuId ~= id or menuOpen then return end
            openMenu({}, pendingError or Translate('scan_failed'), true)
        end)
    end
    -- Both a recent GetMaps call and a rejected click can precede a menu request.
    local lastScanAt = MapClient.lastScanAt
    local delay = lastScanAt and 550 - (GetGameTimer() - lastScanAt) or 0
    if delay > 0 then SetTimeout(delay, request) else request() end
end

local function showFailure(key, map, seconds, detail, readOnly, silent)
    local message = Translate(key, map, seconds, detail)
    TriggerEvent(prefix .. 'onReloadFailed', map, key, message, seconds, detail)
    if silent or ui.Errors == false then return end
    if MapClient.active and not MapClient.active.waiting then return end
    if menuOpen then
        SendNUIMessage({ type = 'error', error = message })
    elseif menuId then
        pendingError = message
    elseif ui.Browser == false or readOnly or MapClient.active or key == 'denied' or key == 'refresh_denied' then
        -- Other players in a shared reload only need the error dialog.
        scanId = scanId + 1
        menuId = scanId
        openMenu({}, message, true)
    else
        scan(message)
    end
end

MapClient.closeMenu = closeMenu
MapClient.showFailure = showFailure

function MapClient.openMenu()
    if ui.Browser == false then return false, 'disabled' end
    if MapClient.active or menuId then return false, 'busy' end
    scan()
    return true
end

function MapClient.isMenuOpen()
    return menuOpen and ui.Browser ~= false
end

function MapClient.requestReload(map)
    if MapClient.active then return false, 'busy' end
    if type(map) ~= 'string' or #map > 128 or not map:match('^[%w_][%w_.%-]*$') then
        showFailure('invalid', type(map) == 'string' and #map <= 128 and map or nil)
        return false, 'invalid'
    end
    closeMenu()
    TriggerServerEvent(prefix .. 'request', map)
    return true
end

function MapClient.reloadLast()
    local map = ReloadProfile.recent[1]
    if map then return MapClient.requestReload(map) end
    showFailure('no_recent')
    return false, 'no_recent'
end

RegisterNetEvent(prefix .. 'maps', function(id, maps, reason)
    if source ~= 65535 or not menuId or id ~= menuId or closeOnly then return end
    if reason or type(maps) ~= 'table' then
        return openMenu({}, pendingError or Translate(reason or 'scan_failed'), true)
    end
    if menuOpen then return SendNUIMessage({ type = 'update', maps = maps }) end
    if MapClient.active then return closeMenu() end
    openMenu(maps, pendingError)
end)

RegisterNUICallback('preferences', function(data, cb)
    if menuOpen and not closeOnly and type(data) == 'table' and data.id == menuId then
        SaveReloadPreferences(data)
    end
    cb(true)
end)

RegisterNUICallback('info', function(data, cb)
    if not menuOpen or closeOnly or type(data) ~= 'table' or type(data.name) ~= 'string' then return cb(false) end
    TriggerServerEvent(prefix .. 'info', menuId, data.name)
    cb(true)
end)

RegisterNetEvent(prefix .. 'info', function(id, map, counts, reason)
    if source == 65535 and menuOpen and not closeOnly and id == menuId then
        SendNUIMessage({ type = 'info', name = map, counts = counts, reason = reason })
    end
end)

RegisterNUICallback('close', function(data, cb)
    if menuOpen and not closeOnly and type(data) == 'table' then SaveReloadPreferences(data.profile) end
    closeMenu()
    cb(true)
end)

RegisterNUICallback('reload', function(data, cb)
    if not menuOpen or closeOnly or type(data) ~= 'table'
        or type(data.name) ~= 'string' then return cb(false) end
    SaveReloadPreferences(data.profile)
    local sent = MapClient.requestReload(data.name)
    cb(sent)
end)

RegisterNetEvent(prefix .. 'notice', function(key, seconds, detail, map)
    if source == 65535 then showFailure(key, map, seconds, detail) end
end)

RegisterCommand(Config.Command, function(_, args)
    if MapClient.active or menuId then return end
    if #args == 0 then return MapClient.openMenu() end
    if #args > 1 then return showFailure('usage') end
    MapClient.requestReload(args[1])
end, false)

-- The hotkey only operates in gameplay. Use the same server request as the browser.
CreateThread(function()
    while true do
        local code = ReloadProfile.quick
        if code == 0 or MapClient.active or menuId then
            shortcutArmed = false
            Wait(200)
        else
            local pressed = IsRawKeyPressed(code)
            local available = not IsNuiFocused() and not IsPauseMenuActive()
            if pressed and shortcutArmed and available
                and not IsRawKeyDown(16) and not IsRawKeyDown(17) and not IsRawKeyDown(18) then
                MapClient.reloadLast()
            end
            -- Closing the browser with the captured key held must never trigger a reload.
            shortcutArmed = not pressed and not IsRawKeyDown(code)
            Wait(0)
        end
    end
end)
