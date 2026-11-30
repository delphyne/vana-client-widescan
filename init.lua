-- Wide Scan: //widescan (or //wsn) asks the server for a Wide Scan and shows what it found in a window with a search
-- bar; a row is tracked from there, and the row the cursor is on is marked on the Map mod's minimap. After the
-- Windower addon widescan (Nifim), without its placeholder lists.
--
-- The command words, the search bar's matching, the packets and the rows live in lib/ (plain Lua, tested under
-- test/); this file is the glue to the client: actions.scan / track / untrack, packet hooks for the results (the
-- client offers no other way to read them), a window, and mods.call to the Map mod for the mark.
local query = require("lib.query")
local scan = require("lib.scan")
local results = require("lib.results")

local PREFIX = "[widescan] "
-- The chat modes whose colours the lines take: the Windower logger's log and error colours.
local COLOUR, ERROR = 207, 167
-- A scan the server has not answered in this long is given up (it answers nothing when it refuses).
local TIMEOUT = 5
local WIN, LIST, BAR, BUTTONS = "widescan", "list", "q", "do"
local TRACK, STOP, RESCAN, CLOSE = 1, 2, 3, 4
local ROWS_SHOWN = 12
-- The mark on the Map mod's maps: bright blue, sent again every MARK_EVERY seconds (the Map mod drops a mark that
-- is not renewed, so one never outlives this mod).
local MARK_COLOUR = { 40, 170, 255, 255 }
local MARK_EVERY = 1

local function say(line)
  chat.add(PREFIX .. line, { colour = COLOUR })
end

local function warn(line)
  chat.add(PREFIX .. line, { colour = ERROR })
end

--------------------------------------------------------------------------------------------------------------------
-- The scan list: whoever asked for it (us, the game's menu, another mod), the last whole one is kept.
--------------------------------------------------------------------------------------------------------------------

local list = { entries = {}, origin = nil } -- the last list that ended, and where we stood when it was asked for
local incoming                              -- the list arriving: { entries, origin }
local asked_from                            -- where we stood when the last request went
local ended = 0                             -- counts the lists that ended
local on_list                               -- called when a list ends (set below)

local function here()
  local me = game.player()
  return me and me.pos and { x = me.pos.x, z = me.pos.z }
end

local function new_list()
  return { entries = {}, origin = asked_from or here() }
end

packets.on_out(scan.ENTRY, function()
  asked_from = here()
end)

packets.on_in(scan.STATE, function(p)
  if p.injected then return end
  local state = scan.state(p.data)
  if state == scan.LIST_START then
    incoming = new_list()
  elseif state == scan.LIST_END and incoming then
    list, incoming = incoming, nil
    ended = ended + 1
    on_list()
  end
end)

packets.on_in(scan.ENTRY, function(p)
  if p.injected then return end
  local e = scan.entry(p.data)
  if not e then return end
  incoming = incoming or new_list()
  incoming.entries[#incoming.entries + 1] = e
end)

-- The zone's names by index (the Wide Scan names): game.npc_names is by server id, whose low 12 bits are the index.
local function names_by_index()
  local out = {}
  for id, name in pairs(game.npc_names()) do
    out[id & 0xFFF] = name
  end
  return out
end

local function rows_for(test)
  return results.rows(list.entries, names_by_index(), test, list.origin)
end

--------------------------------------------------------------------------------------------------------------------
-- The mark on the Map mod's maps: the row the list's cursor is on, while the window is open.
--------------------------------------------------------------------------------------------------------------------

local marked, marked_at -- the index marked, and clock() when it was last sent

local function unmark()
  if marked then
    pcall(mods.call, "map", "mark", "widescan")
    marked, marked_at = nil, nil
  end
end

-- The row's place: where the client has it now when it is loaded, else where the scan found it.
local function place(row)
  local ok, e = pcall(game.entity, row.index)
  if ok and e and e.pos then
    return e.pos.x, e.pos.z
  end
  return row.x, row.z
end

local function mark(row)
  local now = clock()
  if marked == row.index and now - marked_at < MARK_EVERY then return end
  local x, z = place(row)
  if not x then
    unmark()
    return
  end
  pcall(mods.call, "map", "mark", "widescan", { x = x, z = z, colour = MARK_COLOUR })
  marked, marked_at = row.index, now
end

--------------------------------------------------------------------------------------------------------------------
-- The window: the results (name and id), the search bar under them, and the buttons. The list comes first because
-- a window's cursor starts on its first control: the first row is under it as the window opens, for Enter or the
-- controller's confirm. Typing goes to the search bar wherever the cursor is.
--------------------------------------------------------------------------------------------------------------------

-- What the window shows: its rows, the test that picked them (nil: all), and whether it is open.
local view = { rows = {}, test = nil, open = false }

local function close()
  view.open = false
  unmark()
  if ui.is_open(WIN) then ui.close(WIN) end
end

local function show(rows, test, text)
  view.rows, view.test, view.open = rows, test, true
  ui.window(WIN, {
    title = "Wide Scan",
    help = "Enter tracks the row. Type to search: part of a name, a name with * or ?, or an index (0x1A2).",
    elements = {
      { type = "list", id = LIST, rows = results.cells(rows), at = 1, height = ROWS_SHOWN,
        columns = { { title = "Name" }, { title = "ID", width = 70, align = "right" } } },
      { type = "input", id = BAR, label = "Search", text = text or "", max = 32, filter = true,
        tip = "Part of a name, a name with * or ? wildcards, or an index (0x1A2)." },
      { type = "buttons", id = BUTTONS, items = { "Track", "Stop", "Rescan", "Close" } },
    },
  })
  ui.open(WIN)
end

local function cursor_row()
  local l = ui.get(WIN, LIST)
  return l and view.rows[l.at]
end

-- The rows again from the list we hold, keeping the search bar's text. The cursor goes to the first row, or with
-- `keep` stays on the mob it was on while the new rows still have it (a new list under an open window).
local function refresh(keep)
  local was = keep and cursor_row()
  view.rows = rows_for(view.test)
  local at = 1
  for i, row in ipairs(view.rows) do
    if was and row.index == was.index then at = i end
  end
  ui.update(WIN, LIST, { rows = results.cells(view.rows), at = at })
end

local function track(row)
  actions.track(row.index)
  say("Tracking: " .. results.label(row))
end

function on_list()
  if view.open then refresh(true) end
end

-- Asks for a list and waits for it. True once one has ended; false (with a line) when none did in TIMEOUT seconds.
local function fresh_list()
  local before = ended
  actions.scan()
  wait_until(function() return ended ~= before end, TIMEOUT)
  if ended == before then
    warn(("Wide Scan got no answer in %d seconds."):format(TIMEOUT))
    return false
  end
  return true
end

ui.on(WIN, function(_, e)
  if e.kind == "close" then
    close()
  elseif e.kind == "edit" and e.id == BAR then
    view.test = query.bar(e.text)
    refresh()
  elseif e.kind == "select" and e.id == LIST then
    local row = view.rows[e.index]
    if row then
      track(row)
      close()
    end
  elseif e.kind == "press" and e.id == BUTTONS then
    if e.index == TRACK then
      local row = cursor_row()
      if row then
        track(row)
        close()
      end
    elseif e.index == STOP then
      actions.untrack()
    elseif e.index == RESCAN then
      fresh_list() -- on_list shows it
    elseif e.index == CLOSE then
      close()
    end
  end
end)

events.on("frame", function()
  if not view.open then return end
  if not ui.is_open(WIN) then
    close()
    return
  end
  local row = cursor_row()
  if row then mark(row) else unmark() end
end)

events.on("zone_change", function()
  close()
  list, incoming, asked_from = { entries = {}, origin = nil }, nil, nil
end)

events.on("unload", unmark)

--------------------------------------------------------------------------------------------------------------------
-- The command. Nothing is said until the list has ended.
--------------------------------------------------------------------------------------------------------------------

local function command(...)
  local request = query.parse({ ... })
  if request.kind == "help" then
    for _, line in ipairs(commands.usage("widescan")) do
      say(line)
    end
    return
  elseif request.kind == "stop" then
    actions.untrack()
    return
  end
  if not fresh_list() then return end
  local rows = rows_for(request.test)
  if request.test and #rows == 0 then
    say("No matches found.")
  elseif request.test and #rows == 1 then
    track(rows[1])
  else
    show(rows, request.test, request.text)
  end
end

commands.register("widescan", command)
commands.register("wsn", command)
