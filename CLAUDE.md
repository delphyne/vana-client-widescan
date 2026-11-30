# Working in this repo

- The repo root is the mod folder (`mod.toml`, `init.lua`). `make install` links it into the client's mods folder
  (`~/.local/share/vana-client/mods/widescan` on Linux, `~/Library/Application Support/vana-client/mods/widescan` on
  macOS), so an edit is live after `/lua reload widescan` in game; tell the user when one is needed.
- `make check` before handing over: Lua syntax and stray globals on every Lua file, `tools/check.py` on `mod.toml`,
  then the tests. The host's Lua may be 5.5; the client runs 5.4: avoid 5.5-only syntax.
- Keep logic that does not need the client in `lib/` (Lua's own names only; check-globals enforces it) with tests in
  `test/test_lib.lua`; `init.lua` is the glue to the client's API, and `test/test_init.lua` runs it against stand-ins
  that keep the client's timing (a scan answered in a later frame, wait_until on a frame clock).
- The API is vana-client's: `../vana-client/docs/modding/reference/` (our fork, delphyne/vana-client; upstream
  lenonk/vana-client). The Wide Scan packet offsets are the client's own: `crates/vana-client/src/client/net.rs`
  (0x0F4, 0x0F6) and `client/widescan.rs`.
- Game actions need only `actions`, so they must run while handling the player's input: in the command (which keeps
  that right across `wait_until`) or in the window's handler. A packet hook, a timer or the frame handler may not
  scan or track.
- The window's list is its first element on purpose: a window's cursor starts on its first control, and the client
  has no call to move it. The list sends no event when its cursor moves, so the frame handler reads it.
- The mark on the minimap is the Map mod's: `mods.call("map", "mark", "widescan", { x, z, colour })`, cleared with no
  table (`../vana-client-map`, "Marks from other mods" in its `init.lua`). The Map mod drops a mark not sent again
  within 3 seconds, so it is sent every second while a row is under the cursor.
- The Windower addon `../windower-Lua/addons/widescan` (Nifim) is where the idea and the command come from; the
  README lists where this mod differs. `LICENSE` carries its notice: keep both. `lib/query.lua`'s tokens, index and
  wildcard code is `../vana-client-pop`'s; the sibling mods share this layout: keep the Makefile, `tools/` and
  `test/run.lua` in step.
- The client logs to `vana-client.log` in its data folder (Lua errors included).
