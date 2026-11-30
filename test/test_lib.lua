-- lib/ under plain Lua.
local T = require("test.t")
local P = require("test.packets")
local query = require("lib.query")
local scan = require("lib.scan")
local results = require("lib.results")

local function passes(test, index, name)
  return test(index, name) and true or false
end

return {
  ["tokens keep a quoted name together"] = function()
    T.equal(query.tokens({ '"Valkurm', 'Emperor"', "0xF8", "hare*" }), { "Valkurm Emperor", "0xF8", "hare*" })
  end,

  ["an index needs the 0x prefix"] = function()
    T.equal(query.parse_index("0x1A2"), 0x1A2)
    T.equal(query.parse_index("0X0e7"), 0xE7)
    T.equal(query.parse_index("beef"), nil)
    T.equal(query.parse_index("300"), nil)
    T.equal(query.parse_index("0x0"), nil)
  end,

  ["the command's words"] = function()
    T.equal(query.parse({}).kind, "scan")
    T.equal(query.parse({}).test, nil)
    T.equal(query.parse({ "help" }).kind, "help")
    T.equal(query.parse({ "stop" }).kind, "stop")
    T.equal(query.parse({ "END" }).kind, "stop")
    -- More words after it: a mob's name.
    T.equal(query.parse({ "stop", "sign" }).kind, "scan")
    T.equal(query.parse({ "hare*", "0xF8" }).text, "hare* 0xF8")
  end,

  ["the command matches whole names, with wildcards, and indexes"] = function()
    local test = query.parse({ "hare" }).test
    T.equal(passes(test, 1, "Hare"), true)
    T.equal(passes(test, 1, "Wild Hare"), false)
    test = query.parse({ "*hare*" }).test
    T.equal(passes(test, 1, "Wild Hare"), true)
    T.equal(passes(test, 1, "Mighty Rarab"), false)
    test = query.parse({ "wild", "h?re" }).test
    T.equal(passes(test, 1, "Wild Hare"), false)
    T.equal(passes(test, 1, "Hure"), true)
    test = query.parse({ '"wild', 'hare"' }).test
    T.equal(passes(test, 1, "Wild Hare"), true)
    test = query.parse({ "0xF8", "okyu*" }).test
    T.equal(passes(test, 0xF8, "Valkurm Emperor"), true)
    T.equal(passes(test, 0xE7, "Okyupete"), true)
    T.equal(passes(test, 0xE8, "Damselfly"), false)
  end,

  ["a pattern's own characters are plain in a name"] = function()
    local test = query.parse({ "ni'zho-b*" }).test
    T.equal(passes(test, 1, "Ni'Zho-Bladebender"), true)
    test = query.parse({ "a.c" }).test
    T.equal(passes(test, 1, "abc"), false)
  end,

  ["the search bar matches anywhere, until it has a wildcard"] = function()
    T.equal(query.bar(""), nil)
    T.equal(query.bar("   "), nil)
    local test = query.bar(" Har ")
    T.equal(passes(test, 1, "Wild Hare"), true)
    T.equal(passes(test, 1, "Mighty Rarab"), false)
    -- A space is part of the name.
    T.equal(passes(query.bar("wild h"), 1, "Wild Hare"), true)
    test = query.bar("har*")
    T.equal(passes(test, 1, "Wild Hare"), false)
    T.equal(passes(test, 1, "Hare"), true)
    T.equal(passes(query.bar("*h?re"), 1, "Wild Hare"), true)
    test = query.bar("0x0e7")
    T.equal(passes(test, 0xE7, "Okyupete"), true)
    T.equal(passes(test, 0xE8, "0x0e7"), false)
    -- Plain text is not a pattern.
    T.equal(passes(query.bar("%a"), 1, "Hare"), false)
  end,

  ["a scan entry"] = function()
    T.equal(scan.entry(P.entry(0xE7, "Okyupete", -30, 12, 2, 25)),
      { index = 0xE7, level = 25, kind = 2, dx = -30, dz = 12, name = "Okyupete" })
    T.equal(scan.entry(P.entry(0x900, "Too high")), nil)
    T.equal(scan.entry("short"), nil)
    T.equal(scan.state(P.state(2)), 2)
    T.equal(scan.state("abcd"), nil)
  end,

  ["rows are named from the zone list, placed from the origin and sorted"] = function()
    local entries = {
      scan.entry(P.entry(0x12, "Wild Hare", 5, -5)),
      scan.entry(P.entry(0x11, "Wild Hare", 1, 1)),
      scan.entry(P.entry(0x30, "", 0, 0)),
      scan.entry(P.entry(0x20, "packet name", 0, 0)),
    }
    local rows = results.rows(entries, { [0x20] = "Damselfly" }, nil, { x = 100, z = -50 })
    T.equal(results.cells(rows), { { "?", "0x030" }, { "Damselfly", "0x020" }, { "Wild Hare", "0x011" },
      { "Wild Hare", "0x012" } })
    T.equal({ rows[4].x, rows[4].z }, { 105, -55 })
    T.equal(results.label(rows[2]), "Damselfly [0x020]")
    rows = results.rows(entries, {}, query.bar("hare"))
    T.equal(#rows, 2)
    T.equal(rows[1].x, nil)
  end,
}
