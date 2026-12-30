Config = {
    Locale = 'en',
    Command = 'reloadmap',
    DefaultKey = 'F7', -- Players can rebind this in Settings > Key Bindings > FiveM.

    -- Ped positions on solid outdoor ground. The farther point is used.
    -- Keep both outside the maps you edit.
    Staging = {
        { x = -45.1562, y = 6301.64, z = 31.6114 },
        { x = -1352.43, y = -1542.75, z = 4.42268 }
    },
    StreamTimeout = 12000, -- ms per location
    StreamOutDelay = 1500, -- ms to stay away after staging collision loads
    SettleDelay = 1500, -- minimum ms after each client stop and start
    ReturnDelay = 1500, -- minimum ms to stream local detail before fading back in
    RestartTimeout = 30000 -- ms for server restart and client download
}

if IsDuplicityVersion() then
    Config.Permission = 'command.' .. Config.Command -- Inherits the standard FiveM command ACE.
    Config.SoloOnly = true -- A resource restart affects every connected client.
    Config.Cooldown = 3000 -- ms after a reload

    -- nil accepts resources with this_is_a_map metadata.
    -- A table replaces auto-detection. Use exact folder names for trusted maps only.
    Config.Maps = nil -- e.g. { ['my_mlo'] = true, ['my_map'] = true }

    -- Experimental. Only list folders containing plain GTA replacement files.
    -- Paths are relative to the map's stream directory. Use {} to disable.
    Config.OverrideFolders = {
        ['zydrec-selfstorage'] = 'vanilla'
    }
end
