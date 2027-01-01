local resource = GetCurrentResourceName()
local prefix = resource .. ':'
local pending = {}
local sequence = 0

local function complete(id, value, reason)
    local request = pending[id]
    if not request then return end
    pending[id] = nil
    if request.operation == 'permission' then value = value == true end
    local ok, err = pcall(request.callback, value, reason)
    if not ok then
        print(('[%s] %s callback failed: %s'):format(resource, request.operation, err))
    end
end

local function query(operation, callback, map)
    -- FiveM passes callbacks from other resources as callable function references.
    if type(callback) ~= 'function' and not (type(callback) == 'table'
        and rawget(callback, '__cfx_functionReference')) then
        return false, 'invalid_callback'
    end
    sequence = sequence % 2147483647 + 1
    local id = sequence
    pending[id] = { operation = operation, callback = callback }
    if operation == 'info' and (type(map) ~= 'string' or #map > 128) then
        complete(id, nil, 'invalid')
        return false, 'invalid'
    end
    SetTimeout(8000, function() complete(id, nil, 'timeout') end)
    if operation == 'maps' then MapClient.lastScanAt = GetGameTimer() end
    TriggerServerEvent(prefix .. 'query', id, operation, map)
    return true
end

RegisterNetEvent(prefix .. 'reply', function(id, value, reason)
    if source == 65535 then complete(id, value, reason) end
end)

exports('OpenMenu', MapClient.openMenu)
exports('CloseMenu', function() return MapClient.closeMenu() end)
exports('IsMenuOpen', MapClient.isMenuOpen)
exports('ReloadMap', MapClient.requestReload)
exports('ReloadLastMap', MapClient.reloadLast)
exports('GetLastMap', function() return ReloadProfile.recent[1] end)
exports('IsReloading', function() return MapClient.active ~= nil end)
exports('GetMaps', function(callback) return query('maps', callback) end)
exports('GetMapInfo', function(map, callback) return query('info', callback, map) end)
exports('HasPermission', function(callback) return query('permission', callback) end)
