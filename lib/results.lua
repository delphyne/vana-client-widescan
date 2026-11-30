-- A scan list as the window's rows. Pure Lua (no client API), so test/ runs it outside the client.
local M = {}

-- "0x0E7": the index as the window and the messages show it.
function M.id(index)
  return ("0x%03X"):format(index)
end

-- "Okyupete [0x0E7]"
function M.label(row)
  return ("%s [%s]"):format(row.name, M.id(row.index))
end

-- The entries (lib/scan.lua's) that pass `test` (nil: all of them), named from the zone's list `names` (by index)
-- where it has the index, else by the packet's name; sorted by name, then index. `origin` ({ x, z }, where we stood
-- when the list was asked for) turns each entry's offsets into its place.
function M.rows(entries, names, test, origin)
  local out = {}
  for _, e in ipairs(entries) do
    local name = names[e.index] or (e.name ~= "" and e.name) or "?"
    if not test or test(e.index, name) then
      out[#out + 1] = {
        index = e.index, name = name, level = e.level, kind = e.kind,
        x = origin and origin.x + e.dx, z = origin and origin.z + e.dz,
      }
    end
  end
  table.sort(out, function(a, b)
    local an, bn = a.name:lower(), b.name:lower()
    if an ~= bn then return an < bn end
    return a.index < b.index
  end)
  return out
end

-- The list element's rows: name and id.
function M.cells(rows)
  local out = {}
  for i, row in ipairs(rows) do
    out[i] = { row.name, M.id(row.index) }
  end
  return out
end

return M
