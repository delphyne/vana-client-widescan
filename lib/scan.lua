-- The Wide Scan packets from the server, decoded. Pure Lua (no client API), so test/ runs it outside the client.
-- Offsets count from the start of the packet (its 4-byte header), as vana-client's net.rs reads them; a Lua string
-- position is the offset plus 1.
--
--   0x0F4  one result of a scan list: the index (+4), level (+6), kind (+7, low 3 bits: 0 a PC, 1 an NPC, 2 a
--          monster), offsets in yalms from where we stood when the list was asked for (+8 x, +0xA z) and up to 16
--          bytes of name (+0xC)
--   0x0F6  the list's state (+4): 1 a list starts, 2 it has ended
local M = {}

M.ENTRY, M.STATE = 0x0F4, 0x0F6
M.LIST_START, M.LIST_END = 1, 2
-- The client drops results with an index of 0x900 and up.
M.INDEX_END = 0x900

function M.entry(data)
  if #data < 0x1C then
    return nil
  end
  local index, level, kind, dx, dz = string.unpack("<I2BBi2i2", data, 5)
  if index >= M.INDEX_END then
    return nil
  end
  local name = data:sub(0xC + 1, 0xC + 16):match("^[^%z]*")
  return { index = index, level = level, kind = kind & 7, dx = dx, dz = dz, name = name }
end

function M.state(data)
  if #data < 8 then
    return nil
  end
  return (string.unpack("<I4", data, 5))
end

return M
