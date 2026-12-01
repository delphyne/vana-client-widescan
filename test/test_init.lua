-- init.lua run against stand-ins for the client's API (in its own environment, so nothing leaks into the other
-- tests). The stand-ins keep the client's timing: a scan is answered by the fake server in a later frame, commands
-- and window handlers run as coroutines, and wait_until waits on a clock the test moves on, a quarter second a frame.
local T = require("test.t")
local P = require("test.packets")

-- Server ids of the zone's NPCs and monsters: the index in the low 12 bits.
local ZONE = 0x01000000 + (100 << 12)
local FRAME = 0.25

local function client()
  local c = { lines = {}, did = {}, now = 1000, mobs = {}, respond = true, me = { x = 100, z = -50 },
    win = nil, open = false, marks = {}, map = true, settings = { timeout = 10 } }
  local tasks, queued, hooks, out_hooks, handlers, registered = {}, {}, {}, {}, {}, {}
  local win_handler

  local function task(fn)
    tasks[#tasks + 1] = { co = coroutine.create(fn), ready = function() return true end }
  end

  local function deliver(data)
    local id = string.unpack("<I2", data) & 0x1FF
    for _, fn in ipairs(hooks[id] or {}) do
      fn({ id = id, data = data, original = data, injected = false, blocked = false, outgoing = false })
    end
  end
  c.deliver = deliver

  local function act(what)
    c.did[#c.did + 1] = what
  end

  local function element(id)
    for _, el in ipairs(c.win.elements) do
      if el.id == id then return el end
    end
    error(('no element "%s" in "widescan"'):format(id))
  end

  local env = setmetatable({
    chat = { add = function(text) c.lines[#c.lines + 1] = text end },
    clock = function() return c.now end,
    settings = { get = function(key) return c.settings[key] end },
    commands = {
      register = function(name, fn) registered[name] = fn end,
      usage = function(name) return { "//" .. name, "//" .. name .. " stop" } end,
    },
    events = { on = function(name, fn)
      handlers[name] = handlers[name] or {}
      table.insert(handlers[name], fn)
    end },
    wait_until = function(test, timeout)
      local due = timeout and c.now + timeout
      coroutine.yield(function() return test() or (due and c.now >= due) end)
    end,
    packets = {
      on_in = function(id, fn)
        hooks[id] = hooks[id] or {}
        table.insert(hooks[id], fn)
      end,
      on_out = function(id, fn)
        out_hooks[id] = out_hooks[id] or {}
        table.insert(out_hooks[id], fn)
      end,
    },
    ui = {
      window = function(id, spec)
        assert(id == "widescan")
        c.win = spec
      end,
      open = function() c.open = true end,
      close = function() c.open = false end,
      is_open = function() return c.open end,
      on = function(_, fn) win_handler = fn end,
      update = function(_, id, fields)
        local el = element(id)
        for k, v in pairs(fields) do el[k] = v end
      end,
      get = function(_, id)
        if not c.win then error('no window "widescan"') end
        local el = element(id)
        return el.type == "list" and { at = el.at } or { text = el.text }
      end,
    },
    mods = { call = function(mod, name, id, spec)
      assert(mod == "map" and name == "mark" and id == "widescan")
      if not c.map then error("mods.call: no mod map loaded") end
      c.marks[#c.marks + 1] = spec or "clear"
    end },
    game = {
      player = function() return { pos = { x = c.me.x, y = 0, z = c.me.z } } end,
      entity = function(index)
        local m = c.mobs[index]
        return m and m.live and { index = index, pos = { x = m.live.x, y = 0, z = m.live.z } } or nil
      end,
      npc_names = function()
        local names = {}
        for index, m in pairs(c.mobs) do names[ZONE + index] = m.name end
        return names
      end,
    },
    actions = {
      scan = function()
        act("scan")
        for _, fn in ipairs(out_hooks[0x0F4] or {}) do fn({}) end
        queued[#queued + 1] = function()
          if not c.respond then return end
          deliver(P.state(1))
          local indexes = {}
          for index in pairs(c.mobs) do indexes[#indexes + 1] = index end
          table.sort(indexes)
          for _, index in ipairs(indexes) do
            local m = c.mobs[index]
            deliver(P.entry(index, m.name, m.dx or 0, m.dz or 0))
          end
          deliver(P.state(2))
        end
      end,
      track = function(index) act(("track 0x%X"):format(index)) end,
      untrack = function() act("untrack") end,
    },
  }, { __index = _G })
  assert(loadfile("init.lua", "t", env))()

  -- One frame: the server's answers, then the commands and waits that are due, then the frame handlers.
  function c.frame()
    c.now = c.now + FRAME
    local now_queued = queued
    queued = {}
    for _, fn in ipairs(now_queued) do fn() end
    local due = tasks
    tasks = {}
    for _, entry in ipairs(due) do
      if entry.ready() then
        local ok, ready = coroutine.resume(entry.co)
        if not ok then error(ready, 0) end
        if coroutine.status(entry.co) ~= "dead" then
          entry.ready = ready
          tasks[#tasks + 1] = entry
        end
      else
        tasks[#tasks + 1] = entry
      end
    end
    for _, fn in ipairs(handlers.frame or {}) do fn(FRAME) end
  end

  function c.seconds(s)
    for _ = 1, math.floor(s / FRAME + 0.5) do c.frame() end
  end

  function c.take()
    local lines = c.lines
    c.lines = {}
    return lines
  end

  function c.actions()
    local did = c.did
    c.did = {}
    return did
  end

  function c.take_marks()
    local marks = c.marks
    c.marks = {}
    return marks
  end

  -- //wsn with these words (or another of the command's names), run as the client runs a command: a coroutine.
  function c.run(...)
    local words = { ... }
    task(function() registered.wsn(table.unpack(words)) end)
    c.frame()
  end

  -- A window event, run as the client runs the handler: a coroutine.
  function c.event(e)
    task(function() win_handler("widescan", e) end)
    c.frame()
  end

  -- The player types in the search bar.
  function c.type(text)
    element("q").text = text
    c.event({ kind = "edit", id = "q", text = text })
  end

  -- The list's cursor moves (no event comes of it).
  function c.cursor(at)
    element("list").at = at
  end

  function c.rows()
    return element("list").rows
  end

  function c.emit(name, ...)
    for _, fn in ipairs(handlers[name] or {}) do fn(...) end
  end

  c.registered = registered
  return c
end

-- A zone with three hares, a rarab and an NM.
local function zone()
  local c = client()
  c.mobs[0x11] = { name = "Wild Hare", dx = 10, dz = 0 }
  c.mobs[0x12] = { name = "Wild Hare", dx = -20, dz = 5 }
  c.mobs[0x13] = { name = "Wild Hare", dx = 0, dz = 40 }
  c.mobs[0x20] = { name = "Mighty Rarab", dx = 3, dz = 3 }
  c.mobs[0xE7] = { name = "Okyupete", dx = -100, dz = 200 }
  return c
end

return {
  ["both command names run the same handler"] = function()
    local c = client()
    T.equal(c.registered.widescan ~= nil, true)
    T.equal(c.registered.widescan, c.registered.wsn)
  end,

  ["a bare command scans and opens the window on every result, saying nothing"] = function()
    local c = zone()
    c.run()
    T.equal(c.actions(), { "scan" })
    T.equal(c.open, false)
    c.frame()
    c.frame()
    T.equal(c.open, true)
    T.equal(c.take(), {})
    T.equal(c.rows(), { { "Mighty Rarab", "0x020" }, { "Okyupete", "0x0E7" }, { "Wild Hare", "0x011" },
      { "Wild Hare", "0x012" }, { "Wild Hare", "0x013" } })
    T.equal(c.win.elements[1].at, 1)
    T.equal(c.win.elements[2].filter, true)
  end,

  ["one match is tracked, with one line once the scan has ended"] = function()
    local c = zone()
    c.run("oky*")
    T.equal(c.take(), {})
    c.seconds(1)
    T.equal(c.actions(), { "scan", "track 0xE7" })
    T.equal(c.take(), { "[widescan] Tracking: Okyupete [0x0E7]" })
    T.equal(c.open, false)
  end,

  ["an index is a target"] = function()
    local c = zone()
    c.run("0x12")
    c.seconds(1)
    T.equal(c.actions(), { "scan", "track 0x12" })
  end,

  ["several matches open the window on them, the first under the cursor"] = function()
    local c = zone()
    c.run('"wild', 'hare"')
    c.seconds(1)
    T.equal(c.actions(), { "scan" })
    T.equal(c.take(), {})
    T.equal(c.open, true)
    T.equal(c.rows(), { { "Wild Hare", "0x011" }, { "Wild Hare", "0x012" }, { "Wild Hare", "0x013" } })
    T.equal(c.win.elements[1].at, 1)
    T.equal(c.win.elements[2].text, '"wild hare"')
  end,

  ["no match says so and opens nothing"] = function()
    local c = zone()
    c.run("hare")
    c.seconds(1)
    T.equal(c.take(), { "[widescan] No matches found." })
    T.equal(c.open, false)
  end,

  ["a scan the server does not answer is given up after the timeout (ten seconds by default)"] = function()
    local c = zone()
    c.respond = false
    c.run("oky*")
    c.seconds(9.5)
    T.equal(c.take(), {})
    c.seconds(1)
    T.equal(c.take(), { "[widescan] Wide Scan got no answer in 10 seconds." })
    T.equal(c.actions(), { "scan" })
  end,

  ["the timeout is the Scan Timeout setting"] = function()
    local c = zone()
    c.settings.timeout = 3
    c.respond = false
    c.run("oky*")
    c.seconds(2.5)
    T.equal(c.take(), {})
    c.seconds(1)
    T.equal(c.take(), { "[widescan] Wide Scan got no answer in 3 seconds." })
  end,

  ["stop ends tracking without a scan"] = function()
    local c = zone()
    c.run("stop")
    T.equal(c.actions(), { "untrack" })
  end,

  ["the search bar narrows the rows"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    c.type("ar")
    T.equal(#c.rows(), 4)
    c.type("rar")
    T.equal(c.rows(), { { "Mighty Rarab", "0x020" } })
    c.type("*hare")
    T.equal(#c.rows(), 3)
    c.type("0xe7")
    T.equal(c.rows(), { { "Okyupete", "0x0E7" } })
    c.type("")
    T.equal(#c.rows(), 5)
  end,

  ["a command's matches stand until the bar is edited"] = function()
    local c = zone()
    c.run("wild*", "0x20")
    c.seconds(1)
    T.equal(#c.rows(), 4)
    c.type("wild")
    T.equal(#c.rows(), 3)
  end,

  ["choosing a row tracks it and closes the window"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    c.actions()
    c.cursor(4)
    c.event({ kind = "select", id = "list", index = 4 })
    T.equal(c.actions(), { "track 0x12" })
    T.equal(c.take(), { "[widescan] Tracking: Wild Hare [0x012]" })
    T.equal(c.open, false)
  end,

  ["the buttons: track the cursor's row, stop, rescan, close"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    c.actions()
    c.event({ kind = "press", id = "do", index = 2 })
    T.equal(c.actions(), { "untrack" })
    T.equal(c.open, true)

    c.type("hare")
    c.mobs[0x14] = { name = "Wild Hare" }
    c.event({ kind = "press", id = "do", index = 3 })
    c.seconds(1)
    T.equal(c.actions(), { "scan" })
    T.equal(#c.rows(), 4)

    c.cursor(2)
    c.event({ kind = "press", id = "do", index = 1 })
    T.equal(c.actions(), { "track 0x12" })
    T.equal(c.open, false)

    c.run()
    c.seconds(1)
    c.event({ kind = "press", id = "do", index = 4 })
    T.equal(c.open, false)
  end,

  ["track on an empty list does nothing"] = function()
    local c = client()
    c.run()
    c.seconds(1)
    T.equal(c.open, true)
    c.actions()
    c.event({ kind = "press", id = "do", index = 1 })
    T.equal(c.actions(), {})
    T.equal(c.open, true)
  end,

  ["the cursor's row is marked on the map while the window is open"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    -- Mighty Rarab, where the scan found it: the place we stood plus its offsets.
    local marks = c.take_marks()
    T.equal(marks[1], { x = 103, z = -47, colour = { 40, 170, 255, 255 } })
    -- Sent again every second, not every frame.
    T.equal(#marks <= 2, true)
    c.seconds(2)
    T.equal(#c.take_marks(), 2)

    c.cursor(2)
    c.frame()
    T.equal(c.take_marks()[1], { x = 0, z = 150, colour = { 40, 170, 255, 255 } })

    -- A loaded entity is marked where the client has it now.
    c.mobs[0xE7].live = { x = 7, z = 8 }
    c.seconds(1)
    local last = c.take_marks()
    T.equal({ last[#last].x, last[#last].z }, { 7, 8 })

    c.event({ kind = "close" })
    T.equal(c.take_marks(), { "clear" })
    c.seconds(2)
    T.equal(c.take_marks(), {})
  end,

  ["the mark goes when a row is tracked, with the search's last row, and on a zone change"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    c.take_marks()
    c.type("nothing here")
    T.equal(c.take_marks(), { "clear" })
    c.type("")
    c.take_marks()
    c.event({ kind = "select", id = "list", index = 1 })
    T.equal(c.take_marks(), { "clear" })

    c.run()
    c.seconds(1)
    c.take_marks()
    c.emit("zone_change", 101, 100)
    T.equal(c.open, false)
    T.equal(c.take_marks(), { "clear" })
  end,

  ["without the Map mod the window still works"] = function()
    local c = zone()
    c.map = false
    c.run()
    c.seconds(1)
    T.equal(c.open, true)
    c.event({ kind = "select", id = "list", index = 2 })
    T.equal(c.actions(), { "scan", "track 0xE7" })
  end,

  ["the origin is where we stood when the scan was asked for"] = function()
    local c = zone()
    c.run()
    c.me = { x = 500, z = 500 }
    c.seconds(1)
    T.equal(c.take_marks()[1], { x = 103, z = -47, colour = { 40, 170, 255, 255 } })
  end,

  ["a list someone else asked for refreshes the open window"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    c.deliver(P.state(1))
    c.deliver(P.entry(0x30, "Damselfly"))
    c.deliver(P.state(2))
    T.equal(c.rows(), { { "Damselfly", "0x030" } })
  end,

  ["a new list keeps the cursor on its mob"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    c.cursor(2) -- Okyupete
    c.mobs[0x05] = { name = "Bumblebee" }
    c.event({ kind = "press", id = "do", index = 3 })
    c.seconds(1)
    T.equal(c.rows()[3], { "Okyupete", "0x0E7" })
    T.equal(c.win.elements[1].at, 3)
    -- Gone from the next list: back to the first row.
    c.mobs[0xE7] = nil
    c.event({ kind = "press", id = "do", index = 3 })
    c.seconds(1)
    T.equal(c.win.elements[1].at, 1)
  end,

  ["a window closed some other way drops the mark"] = function()
    local c = zone()
    c.run()
    c.seconds(1)
    c.take_marks()
    c.open = false
    c.frame()
    T.equal(c.take_marks(), { "clear" })
  end,
}
