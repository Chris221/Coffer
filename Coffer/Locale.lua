local _, ns = ...
-- Every piece of Coffer's own text goes through L (or Ln for counts).
-- The English line is both the key and the fallback; a row holds the nine
-- translations in the client column order below.
local Locale = {}
ns.Locale = Locale

Locale.COLUMNS = { deDE = 1, frFR = 2, esES = 3, esMX = 3, ptBR = 4, itIT = 5,
                   ruRU = 6, koKR = 7, zhCN = 8, zhTW = 9 }

local rows = {}
local column = nil
local markFn = nil

-- English, German, French, Spanish, Portuguese, Italian, Russian, Korean, Simplified and Traditional Chinese
function Locale.add(english, ...)
  rows[english] = { ... }
end

function Locale.Use(code)
  column = Locale.COLUMNS[code]
  return column ~= nil
end

-- Test hook: fn(english) returns the shown text; nil turns it off.
function Locale.Mark(fn)
  markFn = fn
end

local function fill(text, values)
  if not values then return text end
  return (text:gsub("{([%a_]+)}", function(name)
    local v = values[name]
    if v == nil then return nil end
    return tostring(v)
  end))
end

function ns.L(english, values)
  local text
  if markFn then
    text = markFn(english)
  else
    local row = column and rows[english]
    text = row and row[column] or english
  end
  return fill(text, values)
end

function ns.Ln(one, other, n, values)
  local v = {}
  if values then for k, x in pairs(values) do v[k] = x end end
  if v.n == nil then v.n = n end
  return ns.L(n == 1 and one or other, v)
end

Locale.Use(GetLocale and GetLocale())
