-- Test helper: run a screen with every looked-up line wrapped in a mark, then
-- check that no English is left outside a mark.
local M = {}

function M.on(ns)
  ns.Locale.Mark(function(s) return "«" .. s .. "»" end)
end

function M.off(ns)
  ns.Locale.Mark(nil)
end

-- A GameTooltip recorder: every line shown is kept, in order, in `lines`.
function M.tooltip()
  local tip = { lines = {} }
  local function add(...)
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      if type(v) == "string" then tip.lines[#tip.lines + 1] = v end
    end
  end
  function tip:AddLine(text) add(text) end
  function tip:AddDoubleLine(left, right) add(left, right) end
  function tip:SetText(text) add(text) end
  return setmetatable(tip, { __index = function() return function() end end })
end

local function plain(s)
  return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

-- Text with every mark removed, nested ones too: a blank filled with an already marked line sits
-- inside the outer mark. Each outermost mark leaves one space, so words either side stay apart.
local function stripMarks(s)
  local out, depth, i = {}, 0, 1
  while i <= #s do
    local two = s:sub(i, i + 1)
    if two == "«" then
      if depth == 0 then out[#out + 1] = " " end
      depth = depth + 1
      i = i + 2
    elseif two == "»" then
      if depth > 0 then depth = depth - 1 end
      i = i + 2
    else
      if depth == 0 then out[#out + 1] = s:sub(i, i) end
      i = i + 1
    end
  end
  return table.concat(out)
end

-- A /coffer command removed: from "/coffer" to the first ":" or " - " (a help line's description
-- follows it), or the end of the line.
local function stripCommands(s)
  local out, i = {}, 1
  while true do
    local a = s:find("/coffer", i, true)
    if not a then out[#out + 1] = s:sub(i); break end
    out[#out + 1] = s:sub(i, a - 1) .. " "
    local colon, dash = s:find(":", a, true), s:find(" - ", a, true)
    local stop = colon and dash and math.min(colon, dash) or colon or dash
    if not stop then break end
    i = (stop == colon) and stop + 1 or stop + 3
  end
  return table.concat(out)
end

-- The English words left once marks, codes, links and allowed text are removed.
function M.leftover(texts, allow)
  local found = {}
  for _, text in ipairs(texts) do
    local s = text
    s = stripMarks(s)
    s = s:gsub("|H.-|h.-|h", " ")
    s = s:gsub("|T.-|t", " ")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", " ")
    s = s:gsub("|r", " ")
    s = stripCommands(s)
    for _, a in ipairs(allow or {}) do s = s:gsub("%f[%w]" .. plain(a) .. "%f[%W]", " ") end
    s = s:gsub("Coffer", " ")
    s = s:gsub("item:%d+", " ")
    for word in s:gmatch("%a%a+") do found[#found + 1] = word end
  end
  return found
end

function M.check(texts, allow)
  eq(M.leftover(texts, allow), {})
end

return M
