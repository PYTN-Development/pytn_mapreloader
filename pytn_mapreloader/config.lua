Config = {}

-- General
Config.Debug = false -- Log reload phases and timing in F8 and the server console.
Config.Locale = 'en'
Config.Command = 'reloadmap'

-- Built-in UI. Disable individual panels when another resource handles them.
-- Exports, events, screen fades and safe movement remain active.
Config.UI = {
    Browser = true,
    Progress = true,
    Errors = true
}

-- Recovery locations
-- Use solid outdoor ground outside the maps you edit. The farther point is tried first.
Config.Staging = {
    { x = -45.1562, y = 6301.64, z = 31.6114 },
    { x = -1352.43, y = -1542.75, z = 4.42268 }
}

-- Server permissions and reload limits
if IsDuplicityVersion() then
    Config.Permission = 'command.' .. Config.Command -- Inherits the standard FiveM command ACE.
    Config.SoloOnly = true -- Set to false to move all players together during a reload.

    -- We recommend keeping both defaults (3000 ms and 30000 ms).
    -- Shorter cooldowns may increase the risk of crashes during repeated reloads.
    Config.Cooldown = 3000 -- ms between reloads
    Config.MapCooldown = 30000 -- ms after a completed stop/start before reloading the same map

    -- nil accepts this_is_a_map resources and resources streaming YMAP files.
    -- Use * to filter detected maps. Exact names can also allow trusted legacy maps.
    -- Example: Config.Maps = { ['zydrec-*'] = true, ['*helnius*'] = true }
    Config.Maps = nil
end
