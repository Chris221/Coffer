-- The key scan (tests/keys.lua) and the checks on the translation rows in
-- Coffer/Locale.lua.
local keys = require("keys")

local function scan(text)
  return keys.scanText(text, "T.lua")
end

local function only(found)
  local list = {}
  for k in pairs(found) do list[#list + 1] = k end
  table.sort(list)
  return list
end

test("scanText: plain, single-quoted, escaped and two-key calls", function()
  eq(only(scan('L("a")')), { "a" })
  eq(only(scan("ns.L('b \"q\"')")), { 'b "q"' })
  eq(only(scan('Ln("one {n}", "{n} more", n)')), { "one {n}", "{n} more" })
  local found = scan('L("x\\ny")')
  truthy(found["x\ny"], "a real line break")
  eq(only(scan('L("a\\"b")')), { 'a"b' })
  eq(only(scan("L('it\\'s')")), { "it's" })
end)

test("scanText: line numbers count from the call's start", function()
  local found = scan('local x = 1\n\nlocal y = ns.L(\n  "a")')
  eq(found["a"], { { file = "T.lua", line = 3 } })
end)

test("scanText: calls it cannot read are bad", function()
  for _, src in ipairs({ 'L("a" .. b)', "L(x)", 'L"a"', 'Ln("a", x, n)', 'Ln("a")' }) do
    local found, bad = scan(src)
    eq(bad, { "T.lua:1" }, src)
  end
end)

test("scanText: lookalikes and comments are ignored", function()
  local found, bad = scan('FooL("z")\nns.Locale.add("z")\n-- L(x)\nlocal s = "L(y)"\n--[[ L(z)\nL(w) ]]')
  eq(only(found), {})
  eq(bad, {})
end)

test("scan: Coffer's own source reads cleanly", function()
  local found, bad = keys.scan("Coffer")
  eq(bad, {})
  truthy(found["Earned"], "Earned")
  truthy(found['"{name}"'], "RecordsTab's single-quoted key")
  local withBreak = false
  for k, uses in pairs(found) do
    if k:find("\n", 1, true) and uses[1].file == "Options.lua" then withBreak = true end
  end
  truthy(withBreak, "Options' delete question with its line break")
  truthy(#only(found) > 300, "about 320 keys")
end)

-- The sorted list of {name}, %x and |x tokens in a line.
local function tokens(text)
  local list = {}
  local i = 1
  while i <= #text do
    local rest = text:sub(i)
    local tok = rest:match("^{[%a_]+}") or rest:match("^%%.?") or rest:match("^|c%x%x%x%x%x%x%x%x") or rest:match("^|.?")
    if tok then
      list[#list + 1] = tok
      i = i + #tok
    else
      i = i + 1
    end
  end
  table.sort(list)
  return list
end

test("tokens: blanks, % codes and | codes", function()
  eq(tokens("a {n} b %d |cff00ff00x|r"), { "%d", "{n}", "|cff00ff00", "|r" })
  eq(tokens("100%% {a}{b}"), { "%%", "{a}", "{b}" })
  eq(tokens("a%"), { "%" })
  eq(tokens("a|"), { "|" })
  eq(tokens("%b %d %H:%M 50%"), { "%", "%H", "%M", "%b", "%d" })
end)

local ns = load_addon({}, "Coffer/Locale.lua")
local Locale = ns.Locale
local found = keys.scan("Coffer")

test("rows: nine non-empty translations each", function()
  for english, row in pairs(Locale.Rows()) do
    eq(row.n, 9, english)
    for i = 1, 9 do
      truthy(type(row[i]) == "string" and row[i] ~= "", english .. " column " .. i)
    end
  end
end)

test("rows: no key added twice", function()
  eq(Locale.Duplicates(), {})
end)

test("rows: every translation keeps the English blanks and codes", function()
  for english, row in pairs(Locale.Rows()) do
    local want = tokens(english)
    for i = 1, 9 do
      eq(tokens(row[i]), want, english .. " column " .. i)
    end
  end
end)

-- Characters a language's game font can't draw (they show as an empty box). A line with
-- Cyrillic in it is drawn whole in the game's Cyrillic font, which has « » — • but no ·
-- (seen in game on Forever, 2026-12-20).
local NO_GLYPH = { ruRU = { "\194\183" } }

test("rows: no language uses a character its game font can't draw", function()
  for code, chars in pairs(NO_GLYPH) do
    local col = Locale.COLUMNS[code]
    for english, row in pairs(Locale.Rows()) do
      for _, ch in ipairs(chars) do
        truthy(not row[col]:find(ch, 1, true), code .. " has an undrawable character in: " .. row[col])
      end
    end
  end
end)

test("rows: every row's English is a key in the source", function()
  for english in pairs(Locale.Rows()) do
    truthy(found[english], "left-over row: " .. english)
  end
end)

-- Every file the scan read: each key it found, wherever it is used, has a row. All the missing ones
-- are listed at once, each at its first use.
test("rows: every key in every scanned file has a row", function()
  local missing = {}
  for english, uses in pairs(found) do
    if not Locale.Rows()[english] then
      missing[#missing + 1] = uses[1].file .. ":" .. uses[1].line .. " " .. english
    end
  end
  table.sort(missing)
  eq(missing, {})
end)

-- The game's addon list: each code Coffer reads has its own Notes line in the toc, translated (not the
-- English one again).
test("toc: every language has its own addon-list note", function()
  local f = assert(io.open("Coffer/Coffer.toc", "rb"))
  local toc = f:read("*a")
  f:close()
  local english = toc:match("\n## Notes:[ \t]*([^\r\n]*)")
  truthy(english and english ~= "", "the English Notes line")
  local missing = {}
  for code in pairs(Locale.COLUMNS) do
    local note = toc:match("\n## Notes%-" .. code .. ":[ \t]*([^\r\n]*)")
    if not note or note == "" or note == english then missing[#missing + 1] = code end
  end
  table.sort(missing)
  eq(missing, {})
end)
