-- Finds every translation key in Coffer's source: the literal first argument
-- of each L(...) and both literals of each Ln(...). Lua 5.1 and 5.4.
local keys = {}

local ESCAPES = { n = "\n", t = "\t", ["\\"] = "\\", ['"'] = '"', ["'"] = "'" }

local function isIdent(c)
  return c ~= "" and c:find("^[%w_]") ~= nil
end

-- A long bracket opening at i ("[[" or "[=[") returns the closing text.
local function longOpen(text, i)
  local eqs = text:match("^%[(=*)%[", i)
  if not eqs then return nil end
  return "]" .. eqs .. "]", #eqs + 2
end

-- Reads one string literal starting at i (the quote). Returns value, nextIndex
-- or nil when it is not a plain literal.
local function readLiteral(text, i)
  local quote = text:sub(i, i)
  if quote ~= '"' and quote ~= "'" then return nil end
  local out = {}
  local j = i + 1
  while true do
    local c = text:sub(j, j)
    if c == "" or c == "\n" then return nil end
    if c == quote then return table.concat(out), j + 1 end
    if c == "\\" then
      local e = ESCAPES[text:sub(j + 1, j + 1)]
      if not e then return nil end
      out[#out + 1] = e
      j = j + 2
    else
      out[#out + 1] = c
      j = j + 1
    end
  end
end

function keys.scanText(text, file, found, bad)
  found = found or {}
  bad = bad or {}
  local function lineOf(upTo)
    -- count line breaks between the last counted position and upTo
    local n = 0
    for _ in text:sub(1, upTo - 1):gmatch("\n") do n = n + 1 end
    return n + 1
  end

  local function skipSpace(j)
    while true do
      local c = text:sub(j, j)
      if c == " " or c == "\t" or c == "\r" or c == "\n" then j = j + 1 else return j end
    end
  end

  local function add(key, at)
    local list = found[key]
    if not list then list = {}; found[key] = list end
    list[#list + 1] = { file = file, line = lineOf(at) }
  end

  -- Reads the arguments of a call whose "(" is at p; returns whether it was clean.
  local function readCall(name, start, p)
    local j = skipSpace(p + 1)
    local first, after = readLiteral(text, j)
    if not first then return false end
    j = skipSpace(after)
    local c = text:sub(j, j)
    if name == "L" then
      if c ~= "," and c ~= ")" then return false end
      add(first, start)
      return true
    end
    if c ~= "," then return false end
    j = skipSpace(j + 1)
    local second, after2 = readLiteral(text, j)
    if not second then return false end
    j = skipSpace(after2)
    c = text:sub(j, j)
    if c ~= "," and c ~= ")" then return false end
    add(first, start)
    add(second, start)
    return true
  end

  local i, len = 1, #text
  while i <= len do
    local c = text:sub(i, i)
    if c == "-" and text:sub(i + 1, i + 1) == "-" then
      local close, width = longOpen(text, i + 2)
      if close then
        local _, e = text:find(close, i + 2 + width, true)
        i = e and e + 1 or len + 1
      else
        local nl = text:find("\n", i, true)
        i = nl or len + 1
      end
    elseif c == '"' or c == "'" then
      local j = i + 1
      while j <= len do
        local d = text:sub(j, j)
        if d == "\\" then j = j + 2
        elseif d == c or d == "\n" then break
        else j = j + 1 end
      end
      i = j + 1
    elseif c == "[" and longOpen(text, i) then
      local close, width = longOpen(text, i)
      local _, e = text:find(close, i + width, true)
      i = e and e + 1 or len + 1
    elseif c:find("^[%a_]") then
      local word = text:match("^[%w_]+", i)
      local start = i
      i = i + #word
      if word == "L" or word == "Ln" then
        local j = skipSpace(i)
        local nxt = text:sub(j, j)
        if nxt == "(" then
          if not readCall(word, start, j) then
            bad[#bad + 1] = file .. ":" .. lineOf(start)
          end
        elseif nxt == '"' or nxt == "'" or (nxt == "[" and longOpen(text, j)) then
          bad[#bad + 1] = file .. ":" .. lineOf(start)
        end
      end
    elseif c:find("^%d") then
      -- a number such as 0x1F or 1e5: swallow it whole so letters in it are not words
      i = i + #text:match("^[%w_.]+", i)
    else
      i = i + 1
    end
  end
  return found, bad
end

local function readFile(path)
  local f = assert(io.open(path, "rb"), "cannot open " .. path)
  local text = f:read("*a")
  f:close()
  return text
end

-- Scans every Lua file the toc lists in dir except Locale.lua (its Ln calls L
-- with a variable) and the bundled libraries.
function keys.scan(dir)
  local found, bad = {}, {}
  for entry in readFile(dir .. "/Coffer.toc"):gmatch("[^\r\n]+") do
    entry = entry:match("^%s*(.-)%s*$")
    if entry:sub(-4) == ".lua" and not entry:find("[\\/]") and entry ~= "Locale.lua" then
      keys.scanText(readFile(dir .. "/" .. entry), entry, found, bad)
    end
  end
  return found, bad
end

return keys
