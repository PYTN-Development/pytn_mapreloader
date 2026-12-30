# Install pytn_mapreloader

Use a current FiveM client and FXServer for GTA V. You need access to the server's resource folder and ACE configuration. No build, database, framework or additional Lua packages are required.

1. Copy the folder to `resources/pytn_mapreloader/`. Check that `fxmanifest.lua` is directly inside it and the `locales/` folder is present.
2. For automatic detection, check that the map's own manifest contains `this_is_a_map 'yes'`. For a restricted list or a legacy map, see [configuration](README.md#configuration).
3. If `server.cfg` already contains `add_ace group.admin command allow`, members of `group.admin` can use both `/reloadmap` and F7 without extra permissions. The resource needs no ACE of its own. For developers without general command access, use the three optional lines below and replace the license placeholder. This also lets those developers run `refresh` directly. Keep the existing map startup order.

   ```cfg
   # Optional access for developers without general command access
   add_ace group.mapdev command.reloadmap allow
   add_ace group.mapdev command.refresh allow
   add_principal identifier.license:YOUR_LICENSE_HASH group.mapdev

   ensure pytn_mapreloader
   ```

4. Start the server. On a running server, apply the ACE lines in the server console, run `refresh` to discover the new resource and run `ensure pytn_mapreloader`. The map must already be running when you request a reload. The two resources have no fixed startup order.

The default reload ACE follows `Config.Command`. If you rename the command, update the reload grant and keep the player's `command.refresh` permission.

## Verify on a development server

- Join alone as the permitted developer. Stand on foot on a known floor in a test map and face a landmark. Run `/reloadmap my_mlo`. Expect one continuous fade through the restart and a return to the same position and heading. Check nearby signs and textures when the screen fades back in. Check that the server console shows one scan, stop and start.
- Change a test object, save the updated files and wait for the cooldown. Press **F7**. Check the change visually, then walk over the floor and through the doorway. Verify that removed collision no longer obstructs the path.
- Replace the test map with a complete matching export that changes `stream/_manifest.ymf` and its placements. Stay connected and press **F7** after the cooldown. Verify one stop and start, a return to the original floor and the new placements. Repeat from outside the interior.
- For a configured replacement folder, test a larger YBN and a changed YMAP while connected. Repeat F7 without editing. Check both returns for collision, sharp nearby textures and sustained streaming errors in F8.
- Try a stopped map, an unrelated script and an account without the ACE. Each request should be rejected without stopping a resource. With a second player connected, the default solo check should also prevent a restart.
- If staging fails, verify both outdoor coordinates in `config.lua` against your server's world. If a custom interior loads slowly, increase `StreamTimeout`. See [recovery and limitations](README.md#what-happens-during-a-reload) for failed starts and missing floors.
