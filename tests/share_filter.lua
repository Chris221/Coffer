-- Reads Coffer/share.json and applies it to a CofferDB the way the Snag Companion app does, for test_share_list.
-- The app has its own copy of these rules; this one is for checking the list.
local M = {}

-- JSON, as much of it as share.json uses (no escapes in its strings).
function M.json(text)
  local at = 1
  local value
  local function peek()
    at = text:find("%S", at) or #text + 1
    return text:sub(at, at)
  end
  local function take(c)
    if peek() ~= c then error("share.json: expected " .. c .. " at " .. at) end
    at = at + 1
  end
  local function str()
    take('"')
    local stop = text:find('"', at, true)
    local s = text:sub(at, stop - 1)
    if s:find("\\", 1, true) then error("share.json: escapes aren't read here: " .. s) end
    at = stop + 1
    return s
  end
  local function each(close, one)
    at = at + 1
    if peek() == close then at = at + 1 return end
    while true do
      one()
      if peek() == close then at = at + 1 return end
      take(",")
    end
  end
  function value()
    local c, out = peek(), {}
    if c == '"' then return str() end
    if c == "[" then
      each("]", function() out[#out + 1] = value() end)
      return out
    end
    if c == "{" then
      each("}", function()
        peek()
        local k = str()
        take(":")
        if out[k] ~= nil then error("share.json: " .. k .. " is there twice") end
        out[k] = value()
      end)
      return out
    end
    local n = text:match("^%d+", at)
    if not n then error("share.json: unexpected " .. c .. " at " .. at) end
    at = at + #n
    return tonumber(n)
  end
  local out = value()
  if peek() ~= "" then error("share.json: more after the end") end
  return out
end

-- Every kind and key the app knows; it refuses the whole list over one it doesn't.
local KINDS = { number = true, flag = true, character = true, ["game text"] = true }
local function check(list, rule, path)
  if type(rule) == "string" then
    if not (KINDS[rule] or list.words[rule]) then error("share.json: unknown kind " .. rule .. " at " .. path) end
    return
  end
  if rule[1] ~= nil then
    if #rule ~= 1 or type(rule[1]) ~= "table" then error("share.json: a list holds one object, at " .. path) end
    return check(list, rule[1], path)
  end
  for k, r in pairs(rule) do
    if k:find("<", 1, true) then
      for part in (k .. ":"):gmatch("([^:]*):") do
        local name = part:match("^<(.+)>$")
        if not name or name == "flag" or not (KINDS[name] or list.words[name]) then
          error("share.json: unknown kind of key " .. k .. " at " .. path)
        end
      end
    end
    check(list, r, path .. "." .. k)
  end
end

function M.load()
  local f = assert(io.open("Coffer/share.json", "rb"))
  local text = f:read("*a")
  f:close()
  local list = M.json(text)
  for name in pairs(list.words) do
    if KINDS[name] then error("share.json: words can't be called " .. name) end
  end
  check(list, list.data, "data")
  return list
end

local function has(list, word)
  for _, w in ipairs(list) do if w == word then return true end end
  return false
end

-- What of `saved` (a CofferDB) the list sends. say(path, what) hears of everything that isn't sent as it is:
-- "key" (not in the list), "kind" (not what the list says it is) or "word" (not in its word list).
function M.apply(list, saved, say)
  say = say or function() end
  local own = saved.chars or {}
  local function word(name, v, path)
    if has(assert(list.words[name], "no words called " .. name), v) then return v end
    say(path, "word", v)
    return "?"
  end
  -- A key as sent, or nil where the pattern doesn't fit it.
  local function keyAs(pattern, k, path)
    local s = tostring(k)
    if pattern == s then return s end
    if pattern == "<number>" then return tonumber(s) and s or nil end
    if pattern == "<character>" then return own[s] and "Own" or "someone" end
    if pattern == "<number>:<game text>" then return s:match("^%-?%d+:.*$") end
    local name = pattern:match("^<(.+)>$")
    return name and word(name, s, path) or nil
  end
  local value
  local function tableAs(rules, t, path)
    local out = {}
    for k, v in pairs(t) do
      local pattern, name = rules[tostring(k)] ~= nil and tostring(k) or nil, tostring(k)
      if not pattern then
        for p in pairs(rules) do
          if p:find("<", 1, true) then
            local sent = keyAs(p, k, path .. "." .. p)
            if sent then pattern, name = p, sent end
          end
        end
      end
      if pattern then
        local sent = value(rules[pattern], v, path .. "." .. pattern)
        while out[name] ~= nil do name = name .. "+" end
        out[name] = sent
      else
        say(path .. "." .. tostring(k), "key", v)
      end
    end
    return out
  end
  function value(rule, v, path)
    local kind = type(v)
    if type(rule) == "table" then
      if kind ~= "table" then say(path, "kind", v) return nil end
      -- [{ ... }]: a list of tables.
      if rule[1] then return tableAs({ ["<number>"] = rule[1] }, v, path) end
      return tableAs(rule, v, path)
    end
    if rule == "number" and kind == "number" then return v end
    if rule == "flag" and kind == "boolean" then return v end
    if kind == "string" then
      if rule == "character" then return own[v] and "Own" or "someone" end
      if rule == "game text" then return v end
      if list.words[rule] then return word(rule, v, path) end
    end
    say(path, "kind", v)
    return nil
  end
  return value(list.data.CofferDB, saved, "CofferDB")
end

return M
