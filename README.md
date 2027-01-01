# PYTN Map Reloader

A standalone FiveM resource for reloading maps and MLOs on a development server. Save your changes, open `/reloadmap` and choose the map you're editing.

Your screen fades to black while the reloader moves you to a temporary outdoor location. A progress panel shows each step of the restart. Once the floor and interior are ready, you return to your original position and heading.

**PYTN** · Creator and maintainer · [Showcase](https://youtu.be/DCyWOBV-Rd0) · [GitHub](https://github.com/PYTN-Development) · [Discord](https://discord.gg/pytn)

[Installation](#installation) · [Map browser](map-browser.png) · [Documentation](DOCS.md) · [License](LICENSE)

## Installation

The resource runs on FXServer for GTA V without a framework, database or build step. By default, you must be the only player online.

1. Download the `.zip` file and extract it.
2. Drag the `pytn_mapreloader` folder containing `fxmanifest.lua` into your server's `resources` folder.
3. Open `server.cfg` and add the following line. Keep your existing map load order.

   ```cfg
   ensure pytn_mapreloader
   ```

4. Grant the developer both commands below. Skip this step if the developer already has both permissions through `group.admin`. Replace `YOUR_LICENSE_HASH` with the developer's license hash.

   ```cfg
   add_ace group.mapdev command.reloadmap allow
   add_ace group.mapdev command.refresh allow
   add_principal identifier.license:YOUR_LICENSE_HASH group.mapdev
   ```

   The `command.refresh` permission also lets the developer run `refresh` directly.

5. Save `server.cfg` and start your server. Make sure your test map is running.
6. Join alone, close any free camera and stand on solid ground facing a landmark. Open `/reloadmap` and click **Reload** beside the test map. Check that you return facing the same landmark and can walk on the floor.

You can change the language, command, permitted maps and cooldowns in [config.lua](pytn_mapreloader/config.lua). Enabling [shared reloads](DOCS.md#shared-reloads) temporarily moves everyone on the server and shows progress on each player's screen.

## Map browser

Search by name or description, filter by creator and star your favorite maps. **Recent** shows the last five maps you successfully reloaded.

[![Map browser showing four Zydrec maps and the file counts and reload times for Vinewood Self Storage](map-browser.png)](map-browser.png)

Click **ⓘ** to see a map's file counts and reload times. After a reload, the **Reload** button counts down until the map is available again.

To reload the same map without opening the browser, click **Quick reload** and press the key you want to use. The key repeats your last successful reload.

## Admin menu integration

To open the map browser from your admin menu, close your own menu and call this export from a client script.

```lua
exports['pytn_mapreloader']:OpenMenu()
```

To build your own UI, see the [client exports](DOCS.md#client-exports), [server exports](DOCS.md#server-exports), [client events](DOCS.md#client-events) and [UI settings](DOCS.md#built-in-ui).