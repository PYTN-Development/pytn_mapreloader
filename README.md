# pytn_mapreloader

Reload a running FiveM map or MLO from the spot you are editing. The resource uses native Lua, ACE permissions and the FiveM key binding menu. It has no framework dependencies or idle polling loop.

**Use a development server.** Restarting a map affects every client. By default, you must be the only player online. Only the developer who requested the reload is moved.

[Installation and permission setup](INSTALL.md) · [License](LICENSE)

## Usage

Stand on solid ground on foot, close any free camera or teleport tool and finish saving all changes to the running map's resource folder. You can update `_manifest.ymf` along with the map files and reload while connected.

| Action | Default |
| --- | --- |
| Reload a map and remember it | `/reloadmap my_mlo` |
| Repeat the last successful server restart | **F7** or `/reloadmap` |
| Change your key | Settings → Key Bindings → FiveM → Reload last map |

Use the exact resource folder name. In the F8 console, omit the leading slash. Each developer has a separate selection, cleared on disconnect or when the reloader restarts. A rejected request leaves the previous selection intact.

## What happens during a reload

1. The server checks your ACE, the map name and running state, and declared dependencies. It allows one reload at a time.
2. The client saves your position and heading, freezes your character and fades the screen to black before moving to the farther of two outdoor points. The screen stays black during the restart and return, with a loading indicator.
3. The server rechecks access and asks your client to run `refresh` with your command permissions. It waits for FXServer's `onResourceListRefresh` event, then checks access, the map and its dependencies again before stopping the map. If the scan times out, the map stays running.
4. After the client stop event, the client waits for streaming activity to settle before asking the server to start the map. The server also restores the map on disconnect or if no acknowledgement arrives within `SettleDelay` plus four seconds.
5. After the server confirms the restart and the client receives its start event, the client waits again. It moves your frozen character back, focuses streaming on the character and requests high detail within 80 metres. It waits for streaming activity to settle and checks collision, the floor and any required interior. The screen fades back in once, after the return or recovery finishes.

FiveM [reloads map storage for resources marked `this_is_a_map`](https://docs.fivem.net/docs/scripting-reference/resource-manifest/#this_is_a_map). The reloader uses that mechanism and targeted streaming requests. It does not delete cache files or force a global purge. A client start event alone cannot confirm that every collision file has been replaced.

If the restart or replacement registration fails, you stay at the temporary point. If the original floor or interior fails to load, the script moves you back to that point. Check F8 for the last failed location check and your saved coordinates. Check the server console for startup errors.

## Configuration

Edit [config.lua](config.lua) and restart `pytn_mapreloader` while idle.

| Setting | Purpose |
| --- | --- |
| `Command`, `DefaultKey` | Command without a slash and default keyboard key. Existing player bindings can override a changed default. |
| `Locale` | `en` (default and fallback), `nl`, `de`, `fr`, `es` or `pt-BR`. To add a language, translate a copy of `locales/en.json` and use its filename without the extension. Keep placeholders intact. |
| `Permission` | Defaults to `command.<Command>` for both the command and key. The player also needs `command.refresh`. An existing `command allow` grant covers both. |
| `SoloOnly` | Set to `false` only for coordinated testing. Other players should move away from the affected area before a reload. |
| `Maps` | With `nil`, accept maps declaring `this_is_a_map`. An explicit table replaces detection and restricts access to listed names. |
| `OverrideFolders` | Experimental support for edited GTA replacements. Map each resource name to one directory directly under `stream/`. Set to `{}` to disable. |
| `Staging` | Distant outdoor positions at character height. Choose solid, unmodified areas on your server. |
| `SettleDelay` | Minimum wait after each client stop and start, in milliseconds. Defaults to 1500. Streaming requests and map load or unload events can extend each wait by up to two seconds. |
| `ReturnDelay` | Minimum detail loading time at the original position, in milliseconds. Defaults to 1500 and is capped at half of `StreamTimeout`. Active streaming can extend this wait by up to a third of `StreamTimeout`. |
| `StreamOutDelay`, `StreamTimeout`, `RestartTimeout`, `Cooldown` | Milliseconds for unloading, loading each location, waiting for the restart and download, and spacing reloads. Increase the restart timeout for large downloads. |

For an explicit list, set the following inside the server block in `config.lua`.

```lua
Config.Maps = {
    ['my_mlo'] = true,
    ['my_exterior'] = true
}
```

Only list trusted maps. Listing a legacy resource does not add map metadata to its manifest. If another running resource declares a dependency on the target, the server console names the blocker. Plan a coordinated restart for those resources.

## Edited GTA replacements

The default entry covers `zydrec-selfstorage/stream/vanilla/`. For a different map, use a dedicated directory containing only unencrypted GTA replacements with unique filenames. Supported extensions are YBN, YMAP, YDR, YTD and YDD. Use simple names with letters, digits, underscores, hyphens or `@`, and files smaller than 16 MiB. Subdirectories are skipped. Keep custom placements, YTYP files and the map manifest in the regular map loading process.

On the first reload for a connection, the server records the mounted file hashes before stopping the resource. After each start it compares the new hashes to that snapshot. For changed files the requesting client calls `RegisterStreamingFileFromCache` with a hash directory and the original filename while still away from the map. This gives each revision its own streaming path. Repeating F7 reapplies it after the map unloads. No map files are rewritten. Use this on a solo development server with direct FXServer downloads. Custom file proxies and escrow assets are untested.

This is an experimental workaround for stale stream entries. A successful registration call does not confirm that GTA has decoded the replacement. If the reloader itself is updated mid-session, reconnect before establishing a new baseline.

## Limits

The streaming request count covers the whole game. It cannot confirm every texture is ready. If F8 repeatedly shows `Ignoring Z_BUF_ERROR with avail_in == 0` and nearby scenery stays blurry, exit FiveM completely and reconnect. Keep the log from the affected session and compare the changed stream files against a clean start.

Hot reloads can still crash a client or leave stale geometry, especially after changes to shared archetypes, replacement assets or overlapping collision files. For persistent issues, check for conflicting stream names and verify with a clean client and server start. Use the server's normal discovery and start process for newly added resources.

