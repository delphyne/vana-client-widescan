-- Wide Scan packets as the server sends them, for the tests: whole packets, header first (the id in the low 9 bits
-- of the first word, the size in 4-byte units above it).
local P = {}

local function packet(id, body)
  while (#body + 4) % 4 ~= 0 do body = body .. "\0" end
  return string.pack("<I2I2", id | (((#body + 4) // 4) << 9), 0) .. body
end
P.packet = packet

-- 0x0F4: one result. kind 0 a PC, 1 an NPC, 2 a monster; dx, dz the offsets from where the scan was asked for.
function P.entry(index, name, dx, dz, kind, level)
  local n = name:sub(1, 16)
  return packet(0x0F4, string.pack("<I2BBi2i2", index, level or 1, kind or 2, dx or 0, dz or 0) .. n
    .. ("\0"):rep(16 - #n))
end

-- 0x0F6: 1 a list starts, 2 it has ended.
function P.state(state)
  return packet(0x0F6, string.pack("<I4", state))
end

return P
