-- The //widescan command's words and the search bar's text, as tests of a scan result. Pure Lua (no client API), so
-- test/ runs it outside the client. tokens, parse_index and pattern are vana-client-pop's (lib/query.lua).
--
-- The command matches as pop does: each word is a target, a 0x-prefixed index or a name matched whole, with * and ?
-- as wildcards, and double quotes hold a name with spaces together. The search bar is one target, typed as it
-- comes: plain text matches anywhere in a name, text with a wildcard matches the whole name, 0x... is an index.
local M = {}

-- The words of a line, as the client splits them at spaces, joined again and split at spaces with double quotes
-- holding a name with spaces together ("Valkurm Emperor").
function M.tokens(words)
  local line = table.concat(words, " ")
  local out, i = {}, 1
  while i <= #line do
    local c = line:sub(i, i)
    if c:match("%s") then
      i = i + 1
    elseif c == '"' then
      local close = line:find('"', i + 1, true) or (#line + 1)
      out[#out + 1] = line:sub(i + 1, close - 1)
      i = close + 1
    else
      local stop = line:find('[%s"]', i) or (#line + 1)
      out[#out + 1] = line:sub(i, stop - 1)
      i = stop
    end
  end
  return out
end

-- An index needs the 0x prefix, so names that look like hex ("beef") stay names.
function M.parse_index(word)
  local hex = word and word:lower():match("^0x(%x+)$")
  local index = hex and tonumber(hex, 16)
  if not index or index <= 0 or index > 0xFFFF then
    return nil
  end
  return index
end

-- A wildcard pattern (* any run of characters, ? one character) as an anchored Lua pattern.
function M.pattern(wildcard)
  local out = wildcard:gsub("[%^%$%(%)%%%.%[%]%+%-]", "%%%0"):gsub("%*", ".*"):gsub("%?", ".")
  return "^" .. out .. "$"
end

-- The command as a request:
--   { kind = "help" } | { kind = "stop" }
--   | { kind = "scan", text = <the targets as typed>, test = <function(index, name)>? }   (no test: every result)
function M.parse(words)
  local args = M.tokens(words or {})
  local first = args[1] and args[1]:lower()
  if first == "help" then
    return { kind = "help" }
  elseif (first == "stop" or first == "end") and #args == 1 then
    return { kind = "stop" }
  elseif not first then
    return { kind = "scan", text = "" }
  end
  local targets = {}
  for i, word in ipairs(args) do
    local index = M.parse_index(word)
    targets[i] = index and { index = index } or { pattern = M.pattern(word:lower()) }
  end
  local function test(index, name)
    for _, t in ipairs(targets) do
      if t.index then
        if t.index == index then return true end
      elseif name:lower():match(t.pattern) then
        return true
      end
    end
    return false
  end
  return { kind = "scan", text = table.concat(words, " "), test = test }
end

-- The search bar's text as a test function(index, name), or nil when it is empty (every result).
function M.bar(text)
  local want = (text or ""):match("^%s*(.-)%s*$"):lower()
  if want == "" then
    return nil
  end
  local index = M.parse_index(want)
  if index then
    return function(i) return i == index end
  elseif want:find("[%*%?]") then
    local pattern = M.pattern(want)
    return function(_, name) return name:lower():match(pattern) ~= nil end
  end
  return function(_, name) return name:lower():find(want, 1, true) ~= nil end
end

return M
