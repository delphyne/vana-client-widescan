# vana-client-widescan

Wide Scan for [vana-client](https://github.com/lenonk/vana-client): `//wsn` runs a real Wide Scan and lists what the
server found in a window with a search bar. Track a mob from the list, and see the row under the cursor on the
[Map mod](https://github.com/delphyne/vana-client-map)'s minimap. It is modelled on the Windower addon
[widescan](https://github.com/Windower/Lua/tree/dev/addons/widescan) by Nifim, without its placeholder lists.

## What it does

- **Scans first.** Every command asks the server for a Wide Scan, so the list is what is up and in your job's scan
  range right now, not the zone's whole name list.
- **Says nothing until the scan has ended.** Then: one match is tracked with one line, several open the window, none
  says `No matches found.` A scan the server does not answer is given up after 10 seconds (the **Scan Timeout** setting, 1 to 30) with one line.
- **The window** lists each result by name and id (its index, as `0x0E7`), sorted by name. Enter, a click, or the
  controller's confirm on a row tracks it and closes the window. Under the list are the search bar and the buttons
  **Track**, **Stop** (stop tracking), **Rescan** and **Close**.
- **The search bar** narrows the list as you type: plain text matches anywhere in a name, text with `*` or `?`
  matches the whole name, and `0x1A2` matches an index. Typing goes to it wherever the cursor is.
- **The row under the cursor is marked on the Map mod's maps** with a bright blue target, pinned to the minimap's
  edge in its direction while it is out of view. The mark is there only while the window is open. It sits where the
  client has the mob now when it is loaded, else where the scan found it.
- **Controller:** the d-pad moves through the rows and on to the buttons, confirm tracks or presses, cancel closes.
  The search bar needs a keyboard; on a controller, give the search in the command (`/wsn hare*`, in a macro).

## Commands

`/wsn` and `/widescan` are the same command (`//wsn` works too).

| Command | What it does |
| --- | --- |
| `/wsn` | Scans and opens the window on every result. |
| `/wsn <target> [<target> ...]` | Scans for the targets. One match is tracked; several open the window on the matches, the first under the cursor. |
| `/wsn stop` (or `end`) | Stops tracking. |
| `/wsn help` | Lists these forms. |

A target is a `0x`-prefixed index, or a name matched whole and without regard to case, with `*` (any run of
characters) and `?` (one character) as wildcards. Double quotes hold a name with spaces together.

```
/wsn                        every result
/wsn okyupete               the mob named Okyupete
/wsn *hare                  every name ending in "hare"
/wsn "valkurm emperor"      a name with a space
/wsn 0x0E7                  the mob at index 0x0E7
/wsn hare* 0x14A            either
```

## Permissions

Grant both on the mod's Permissions tab, or with `/lua grant widescan <permission>`:

- `packets.read`: the Wide Scan list comes only in the server's packets (0x0F4 and 0x0F6). The mod only reads them;
  it changes and sends no packets itself.
- `actions`: the scan, the tracking and stopping it go through the client's own actions (`actions.scan`, `track`,
  `untrack`), each only from a command you type or a press in the window.

## Install

```sh
make install
```

`make install` runs `make check` (below), then links this folder into vana-client's mods folder as `widescan`:
`~/.local/share/vana-client/mods` on Linux (`$XDG_DATA_HOME` if set), `~/Library/Application Support/vana-client/mods`
on macOS (`MODS_DIR=...` overrides). It is a link, so `/lua reload widescan` loads an edit. Then in the client:
Config → Settings → Mods, switch on **Wide Scan**, grant it `packets.read` and `actions`, and `/lua load widescan`.

The mark on the minimap needs the Map mod (`map`) with its `mark` function; without it everything else works.

## Differences from the Windower addon

- A window with a search bar, where the addon printed its matches to the chat log.
- No `scan` and `track` verbs and no `name` / `index` keys: a target is an index when it starts with `0x`, else a
  name, and one match is always tracked.
- Several targets in one command all count (the addon kept the last of each kind).
- No placeholder lists.
- A new scan ends the track that was running, as the game's own Wide Scan does.

## Development

| Target | What it does |
| --- | --- |
| `make check` | Lua syntax and stray globals, `mod.toml`'s rules, then the tests. |
| `make test` | The tests alone (`lua test/run.lua`). |
| `make install` / `make uninstall` | Link the mod into the client's mods folder, or remove the link. |
| `make stubs` | LuaLS stubs of the client's API for an editor. |

| File | What it holds |
| --- | --- |
| `init.lua` | The glue to the client: the scan, the packet hooks, the window, the mark, the command. |
| `lib/query.lua` | The command's words and the search bar's text as tests of a result. |
| `lib/scan.lua` | The Wide Scan packets, decoded. |
| `lib/results.lua` | A scan list as the window's rows. |
| `test/` | `test_lib.lua` runs `lib/`; `test_init.lua` runs `init.lua` against stand-ins for the client's API. |

## Licence

See `LICENSE`: the Windower addon's licence (BSD 3-clause, Nifim), which also covers this mod.
