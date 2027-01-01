# Client exports

Call these exports from a client script in your admin menu or custom UI. Start `pytn_mapreloader` before the resource that uses it. Pass the exact resource folder name when selecting a map.

[Server exports](#server-exports) · [Client events](#client-events) · [Built-in UI](#built-in-ui) · [Usage](#reloading-a-map) · [Configuration](#configuration) · [Installation](README.md#installation)

## `OpenMenu()`

Opens the built-in map browser. Close your own menu and release its NUI focus before calling this export.

Returns `true` when the browser requests the map list. Returns `false, 'disabled'` when the browser is disabled or `false, 'busy'` if a menu or reload is already active. Listen for `onMenuOpen` to know when the browser appears.

```lua
exports['pytn_mapreloader']:OpenMenu()
```

## `CloseMenu()`

Closes the browser or a standalone error dialog. Also cancels a pending menu request. Returns `true` if there was anything to close. A reload in progress continues.

```lua
exports['pytn_mapreloader']:CloseMenu()
```

## `ReloadMap(resource)`

Requests a reload of a running map. The server checks permissions, map selection, dependencies, other players and cooldowns. Returns `true` when the request is sent or `false` and a reason if the client cannot send it. Use `onReloadComplete` and `onReloadFailed` for the outcome.

```lua
local sent, reason = exports['pytn_mapreloader']:ReloadMap('zydrec-selfstorage')
if not sent then print(reason) end
```

## `ReloadLastMap()`

Requests the last map this player successfully reloaded on the current server. Returns `false, 'no_recent'` if the player has no saved map. Otherwise, it returns the same values as `ReloadMap`.

```lua
exports['pytn_mapreloader']:ReloadLastMap()
```

## `GetMaps(callback)`

Calls `callback(maps, reason)` with a snapshot of permitted maps, including stopped maps. On failure, `maps` is `nil` and `reason` contains an error code. This call does not open the browser or subscribe to updates.

```lua
exports['pytn_mapreloader']:GetMaps(function(maps, reason)
    if not maps then return print(reason) end

    for _, map in ipairs(maps) do
        print(map.name, map.running, map.cooldownMs)
    end
end)
```

| Field | Value |
| --- | --- |
| `name` | Exact resource folder name. |
| `description` | Resource description, if available. |
| `running` | `true` when the resource is started. |
| `cooldownMs` | Remaining cooldown in milliseconds, or `0` when it has expired. |

## `GetMapInfo(resource, callback)`

Calls `callback(info, reason)` with the same fields as a map in `GetMaps`, plus `info.counts`. Returns the counts for `ymap`, `ytyp`, `ydr`, `ytd` and `ybn` files. If `info.counts.limited` is `true`, the scan reached a [limit](#scan-limits) and the totals may be incomplete.

```lua
exports['pytn_mapreloader']:GetMapInfo('zydrec-selfstorage', function(info, reason)
    if not info then return print(reason) end

    print(info.name, info.counts.ymap, info.counts.ytyp)
end)
```

Request details when the player selects a map. The browser and client exports share a 500 ms interval for map lists and a 300 ms interval for details. Early requests return `cooldown` or `info_busy`.

## `GetLastMap()`

Returns the last successfully reloaded resource name or `nil`. Participating in another player's reload leaves this value unchanged.

```lua
local map = exports['pytn_mapreloader']:GetLastMap()
```

## `IsReloading()`

Returns `true` while the local player is taking part in a reload or waiting for safe ground.

```lua
local reloading = exports['pytn_mapreloader']:IsReloading()
```

## `IsMenuOpen()`

Returns `true` while the built-in browser is visible. A pending scan, progress panel or standalone error dialog does not count as an open browser.

```lua
local open = exports['pytn_mapreloader']:IsMenuOpen()
```

## `HasPermission(callback)`

Calls `callback(allowed, reason)` with the player's reload and refresh permission check. Use this to decide whether to show an admin menu entry. The server checks permissions again on every request.

```lua
exports['pytn_mapreloader']:HasPermission(function(allowed, reason)
    if allowed then
        exports['pytn_mapreloader']:OpenMenu()
    else
        print(reason)
    end
end)
```

The three callback exports report `timeout` after eight seconds without a reply. A failed permission check returns `false` to the callback. A failed map query returns `nil`.

# Server exports

Call these exports from a server script. They read server state without starting a reload.

## `GetMaps()`

Returns the current list of permitted maps with the same fields as the client map list. Check the player's permissions before sharing it with a client.

```lua
local maps = exports['pytn_mapreloader']:GetMaps()
```

## `IsReloading()`

Returns `true` while the server is coordinating a reload, including preparation and return.

```lua
local busy = exports['pytn_mapreloader']:IsReloading()
```

## `GetActiveReload()`

Returns `nil` when idle. Otherwise, returns a snapshot with the reload `id`, resource name (`map`), requesting player's server ID (`source`), server `phase`, `shared` flag and `elapsedMs`.

```lua
local job = exports['pytn_mapreloader']:GetActiveReload()
if job then
    print(job.map, job.source, job.phase, job.elapsedMs)
end
```

## `HasPermission(source)`

Returns `true` if the connected player has both required permissions. Solo mode, map checks and cooldowns still apply when they request a reload.

```lua
local allowed = exports['pytn_mapreloader']:HasPermission(source)
```

# Client events

Use `AddEventHandler` in a client script. Reload events run on each participating client, even when the built-in UI is disabled. Menu events describe the built-in browser only.

## `pytn_mapreloader:onReloadStart`

Fires when the local player begins a reload. `shared` means several players are participating. `passive` means another player requested the reload.

```lua
AddEventHandler('pytn_mapreloader:onReloadStart', function(map, shared, passive)
    print(map, shared, passive)
end)
```

## `pytn_mapreloader:onReloadProgress`

Fires when the local phase changes. `text` is translated and `limited` indicates an incomplete scan. The usual phases are `stage`, `unload`, `players` (shared reloads only), `refresh`, `restart`, `load`, `return` and `floor`. A fallback location check uses `recover`.

```lua
AddEventHandler('pytn_mapreloader:onReloadProgress', function(map, phase, elapsedMs, text, limited)
    SendNUIMessage({
        type = 'mapProgress', map = map, phase = phase,
        elapsedMs = elapsedMs, text = text, limited = limited
    })
end)
```

## `pytn_mapreloader:onReloadComplete`

Fires after the local player returns successfully. The duration includes the return checks.

```lua
AddEventHandler('pytn_mapreloader:onReloadComplete', function(map, elapsedMs)
    SendNUIMessage({ type = 'mapComplete', map = map, elapsedMs = elapsedMs })
end)
```

## `pytn_mapreloader:onReloadFailed`

Fires for rejected requests and failed reloads. A rejection can arrive before `onReloadStart`. `map` may be `nil` if no map was selected. Use `reason` for logic and the translated `message` for display. Some errors include remaining `seconds` or extra `detail`, such as a dependent resource.

```lua
AddEventHandler('pytn_mapreloader:onReloadFailed', function(map, reason, message, seconds, detail)
    SendNUIMessage({ type = 'mapError', map = map, reason = reason, message = message })
end)
```

## `pytn_mapreloader:onMenuOpen`

Fires when the built-in browser opens and takes NUI focus.

```lua
AddEventHandler('pytn_mapreloader:onMenuOpen', function()
    print('Map browser opened')
end)
```

## `pytn_mapreloader:onMenuClose`

Fires when the browser closes and releases NUI focus, including when a player selects a map to reload.

```lua
AddEventHandler('pytn_mapreloader:onMenuClose', function()
    print('Map browser closed')
end)
```

# Built-in UI

All three panels are enabled by default. To use your own map browser with the standard progress panel and error dialog, set the following options in [config.lua](pytn_mapreloader/config.lua).

```lua
Config.UI = {
    Browser = false,
    Progress = true,
    Errors = true
}
```

With `Browser = false`, calling `OpenMenu()` or typing `/reloadmap` without a name leaves the browser closed. Named reloads still work. With `Errors = true`, failures appear in a standalone dialog when the browser is disabled.

Set all three options to `false` to handle the full interface yourself. Screen fades, movement, permission checks and recovery remain active. Handle `onReloadFailed` so players know when a reload stops or they need help finding safe ground.

# Usage and configuration

## Reloading a map

Save related changes together. Even a change to the map's `config.lua` restarts the entire resource. Stand on solid ground on foot and close any free camera before you reload.

| Action | How to use it |
| --- | --- |
| Browse maps | Open `/reloadmap` and click **Reload** beside a running map. |
| Reload by name | Use the exact resource folder name. For example, `/reloadmap zydrec-selfstorage` reloads Vinewood Self Storage. Omit the slash in F8. |
| Repeat a reload | Click **Quick reload** and press the key you want to use. Close the browser and press the key during gameplay. |

Quick reload is off by default. Choose a single unused key without modifiers. Enable Num Lock when using number pad digits. F8 is reserved for the console. Click elsewhere or press **Esc** to keep your current shortcut. To turn it off, click **Quick reload** and then **Clear**. Hover over **Quick reload** to see the last map you successfully reloaded. Failed attempts leave that selection unchanged.

The shortcut uses your current position and the same permissions, cooldowns and safety checks as a browser reload.

With the default UI, successful reloads finish silently. If a reload fails, the browser reopens with the reason in a dialog. Click **Close** or press **Esc** to return to the list. If the list is unavailable or access is denied, either action returns you to the game.

## Shared reloads

Set `Config.SoloOnly = false` for a coordinated test. Ask everyone to stand on solid ground on foot and close any free camera. Only the player starting the reload needs the reload and refresh permissions.

Every connected player sees a black screen with the progress panel (if enabled) while the client moves them to a staging point. The server waits for everyone to be ready before stopping the map. If someone joins, leaves or cannot move safely during preparation, the server cancels the reload and leaves the map running.

After the stop, the server waits for the remaining players to unload the map. If a confirmation times out, the server attempts to restart the map and clients check their staging locations. On success, each player returns to their own position and heading after local collision and floor checks. Only the requester’s recent maps, statistics and quick reload target change.

## Map browser

Click **×** or press **Esc** to close the browser. If you are assigning a key, **Esc** cancels the change. It also dismisses an open creator filter or error dialog before closing the browser. Use the mouse for navigation and type directly in the search field. The list updates when a map starts or stops and when FXServer refreshes its resource list. Stopped maps remain visible with **Reload** disabled.

| Control | What it does |
| --- | --- |
| **All** | Shows all permitted maps that match your filters, with starred maps first. |
| **Favorites** | Shows starred maps. Click a star to add or remove a favorite. |
| **Recent** | Shows up to five distinct maps you successfully reloaded, newest first by default. |
| **Search** | Matches resource names and descriptions in the current view. Search for `Little Seoul` to find `zydrec-littleseoul`. |
| **Creator** | Select one or more creators. Choose **All creators** to clear the selection. Counts include stopped maps. |
| **Name** or **Status** | Click once for A–Z, twice for Z–A and a third time for the default order. Status uses the selected language. |
| **ⓘ** | Counts YMAP, YTYP, YDR, YTD and YBN files under `stream/` and shows your successful reload count, last duration and average duration. |

The browser groups maps by the first part of the folder name, ignoring capitalization and a leading `cfx-`. The first hyphen or underscore ends the creator name. In the [map browser preview](map-browser.png), all four maps appear under `zydrec`. The creator count includes `zydrec-starlitemotel` even though it is stopped.

The client saves your favorites, recent maps, statistics, shortcut, active view, search, creator filters and sorting locally for each server endpoint. They survive reconnects and resource restarts.

## Configuration

Edit [config.lua](pytn_mapreloader/config.lua) and restart `pytn_mapreloader` while it is idle.

| Setting | Default | Purpose |
| --- | --- | --- |
| `Config.Command` | `'reloadmap'` | Sets the command without the leading slash. Update the matching ACE grant when you change it. |
| `Config.Permission` | `'command.' .. Config.Command` | Controls browser and reload access. The developer also needs `command.refresh`. |
| `Config.SoloOnly` | `true` | Blocks reloads while other players are online. Set to `false` for [shared reloads](#shared-reloads). |
| `Config.Maps` | `nil` | Detects maps automatically. Use [exact names or wildcards](#map-selection) to limit the list. |
| `Config.Locale` | `'en'` | Selects the language for the browser, progress panel and error messages. |
| `Config.UI` | All enabled | Choose which [built-in panels](#built-in-ui) to show. |
| `Config.Debug` | `false` | Logs reload steps and elapsed milliseconds in F8 and the server console. Errors and scan warnings remain visible when disabled. |

### Map selection

Automatic detection includes resources marked `this_is_a_map 'yes'` and resources with a YMAP in `stream/` or a subfolder. New folders appear once FXServer discovers them.

To limit the list, replace `Config.Maps = nil` in the server block of `config.lua`. This example allows detected maps whose folder names start with `zydrec-` or contain `helnius` anywhere.

```lua
Config.Maps = {
    ['zydrec-*'] = true,
    ['*helnius*'] = true
}
```

Matching is case-sensitive. Each `*` matches zero or more characters. All other characters are literal. Wildcards only match detected maps. Use an exact name with `true` to include a trusted legacy map or `false` to exclude a specific match. Exact names take priority.

To allow only the four maps shown in the [preview](map-browser.png), use their exact folder names.

```lua
Config.Maps = {
    ['zydrec-selfstorage'] = true,
    ['zydrec-gemsjewelry'] = true,
    ['zydrec-littleseoul'] = true,
    ['zydrec-starlitemotel'] = true
}
```

### Languages

Choose `en`, `nl`, `de`, `fr`, `es` or `pt-BR`. English is the default and fallback. To add a language, translate a copy of [en.json](pytn_mapreloader/locales/en.json), keep the placeholders and set `Config.Locale` to the new filename without its extension.

### Cooldowns

We recommend keeping `Config.Cooldown` at `3000` ms and `Config.MapCooldown` at `30000` ms. Shorter cooldowns may increase the risk of crashes during repeated reloads.

All values are in milliseconds. An early request shows the remaining wait and does not queue a reload. Closing the browser leaves the countdown running.

| Setting | Default | When it applies |
| --- | ---: | --- |
| `Config.Cooldown` | 3000 | Between reloads of any maps. |
| `Config.MapCooldown` | 30000 | After a reload that stopped the same map finishes. |

## Streaming and recovery

Set two outdoor points in `Config.Staging` on solid ground outside the maps you edit. The reloader uses the farther point first.

1. The client saves your position and heading, fades the screen and moves you to the temporary location. The progress panel shows the current step and elapsed time.
2. The client waits for known custom YMAPs and interior layouts to unload and for streaming requests to clear. The server checks access and dependencies again after refreshing the resource list.
3. The server restarts the map. The client checks collision, the floor and any required interior before releasing your character. Reload statistics measure the time from client preparation through the return checks.

| If this happens | What to expect |
| --- | --- |
| A resource depends on the map | The reload is blocked. The dialog and server console name the dependent resource. |
| Streaming stays busy before the stop | The map stays running and the client tries to return you to your original position. |
| You disconnect while the map is offline | The server attempts to restart the map. |
| The server restores the map without client confirmation | You stay at a temporary location. Check F8 for your saved coordinates and heading. |
| The original floor or interior is missing | The client rechecks the first temporary location, then tries the second if needed. |
| Neither temporary location has a safe floor | The screen fades back in. Movement stays frozen until collision loads or an admin moves you to safe ground. |
| A nearby replacement sector is missing | The dialog and F8 identify the missing placement. Reconnect if the area looks wrong. |

### Scan limits

The server identifies replacement YMAPs by district name or folders named `vanilla`, `replacements` or `overrides`. The client checks nearby replacement sectors that streamed out during the reload.

Each scan covers up to 16 subfolder levels, 512 directories and 8,192 entries. The return check covers up to 256 unique replacement sectors. The server logs the first limit reached. The details panel and reload warn when counts or checks may be incomplete.

The reloader never writes to the selected map. Reloading can leave stale geometry or crash the client. If textures stay blurry or collision looks wrong, check for conflicting stream names and verify your export after a clean client and server start.
