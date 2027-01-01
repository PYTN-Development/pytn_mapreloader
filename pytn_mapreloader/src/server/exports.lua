local prefix = GetCurrentResourceName() .. ':'

local function hasPermission(player)
    player = tonumber(player)
    if not player or player < 1 or player % 1 ~= 0 or not GetPlayerName(player) then return false end
    return MapRegistry.checkAccess(player, true) == nil
end

exports('GetMaps', MapBrowser.collectMaps)
exports('HasPermission', hasPermission)
exports('GetActiveReload', MapRegistry.activeReload)
exports('IsReloading', function()
    return MapRegistry.activeReload() ~= nil
end)

-- An export query never subscribes the caller to live browser updates.
RegisterNetEvent(prefix .. 'query', function(id, operation, map)
    local player = source
    if type(id) ~= 'number' or id % 1 ~= 0 or id < 1 or id > 2147483647 then return end
    local value, reason
    if operation == 'maps' then
        value, reason = MapBrowser.requestMaps(player)
    elseif operation == 'info' then
        value, reason = MapBrowser.requestInfo(player, map)
    elseif operation == 'permission' then
        reason = MapRegistry.checkAccess(player, true)
        value = reason == nil
    else
        return
    end
    TriggerClientEvent(prefix .. 'reply', player, id, value, reason)
end)
