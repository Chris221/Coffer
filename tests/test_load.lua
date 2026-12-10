-- Static checks: the toc points at real files and carries the right metadata.
local function read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

local function tocFiles()
  local toc = read("Coffer/Coffer.toc")
  truthy(toc, "Coffer/Coffer.toc missing")
  local files, meta = {}, {}
  for line in toc:gmatch("[^\r\n]+") do
    local k, v = line:match("^##%s*([^:]+):%s*(.-)%s*$")
    if k then meta[k] = v
    elseif not line:match("^#") and line:match("%S") then
      files[#files + 1] = (line:gsub("\\", "/"):match("^%s*(.-)%s*$"))
    end
  end
  return files, meta
end

test("load: every file the toc lists exists", function()
  local files = tocFiles()
  truthy(#files > 0, "toc lists no files")
  for _, f in ipairs(files) do
    truthy(read("Coffer/" .. f), "toc lists missing file " .. f)
  end
end)

test("load: toc has Snag and 16001", function()
  local _, meta = tocFiles()
  eq(meta["Interface"], "16001")
  eq(meta["OptionalDeps"], "Snag")
  eq(meta["X-Snag"], "1")
  eq(meta["SavedVariables"], "CofferDB")
end)

test("load: InitDB fills empty and keeps existing", function()
  local ns = load_addon({}, "Coffer/Core.lua")
  eq(ns.InitDB({}).nextSession, 1)
  eq(ns.InitDB({ nextSession = 7 }).nextSession, 7)
  local db = ns.InitDB({})
  eq(db.v, 1)
  eq(db.chars, {})
  eq(db.events, {})
end)
