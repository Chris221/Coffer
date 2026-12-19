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

-- The client an Interface number releases for, by build.js flavorFor's ranges; nil for a flavor
-- Coffer does not support (Wrath, Cata, Titan).
local function clientFor(n)
  if n >= 16000 and n < 17000 then return "forever" end
  if n >= 10000 and n < 20000 then return "era" end
  if n >= 20000 and n < 30000 then return "tbc" end
  if n >= 50000 and n < 60000 then return "mists" end
  if n >= 100000 then return "retail" end
end

-- Checks one "## Interface:" value: integers only, each for a supported client, at least one per
-- client, and exactly one for Era, TBC and Forever (no PTR there; the daily bump may add a PTR
-- number for Mists and Retail).
local function checkInterface(line)
  local counts = { era = 0, forever = 0, tbc = 0, mists = 0, retail = 0 }
  for n in line:gmatch("[^,]+") do
    truthy(n:match("^%s*%d+%s*$"), "Interface entry is not a number: " .. n)
    local c = clientFor(tonumber(n))
    truthy(c, "Interface number fits no client: " .. n)
    counts[c] = counts[c] + 1
  end
  for _, c in ipairs({ "era", "tbc", "forever" }) do eq(counts[c], 1, c) end
  for _, c in ipairs({ "mists", "retail" }) do truthy(counts[c] >= 1, "no " .. c .. " interface") end
end

test("load: the Interface check accepts PTR numbers and catches typos", function()
  checkInterface("11509, 16001, 20506, 50504, 120107, 120200")
  checkInterface("11509, 16001, 20506, 50504, 50505, 120107, 120200") -- a Mists PTR too
  for _, bad in ipairs({
    "11509, 16001, 50504, 120107",                 -- no TBC
    "11509, 11510, 16001, 20506, 50504, 120107",   -- two Era numbers
    "11509, 16001, 20506, 50504",                  -- no Retail
    "11509, 16001, 20506, 34400, 50504, 120107",   -- a Wrath number
    "11509, 16001, 20506, 5o504, 120107",          -- not a number
  }) do
    truthy(not pcall(checkInterface, bad), "should fail: " .. bad)
  end
end)

test("load: toc lists every client", function()
  local _, meta = tocFiles()
  checkInterface(meta["Interface"])
  eq(meta["OptionalDeps"], "Snag, GoldCap, Auctionator, TradeSkillMaster, Auc-Advanced")
  eq(meta["X-Snag"], "1")
  eq(meta["SavedVariables"], "CofferDB")
end)

test("load: InitDB fills empty and keeps existing", function()
  local ns = load_addon({}, "Coffer/Core.lua")
  eq(ns.InitDB({}).nextSession, 1)
  eq(ns.InitDB({ nextSession = 7 }).nextSession, 7)
  local db = ns.InitDB({})
  eq(db.v, 2)
  eq(db.chars, {})
  eq(db.events, {})
  eq(db.recentPickups, {})
  eq(db.settings, {})
end)

test("load: InitDB moves v1 cash cells under a direction by sign", function()
  local ns = load_addon({}, "Coffer/Core.lua")
  local db = ns.InitDB({ v = 1, sessions = { [1] = { cash = {
    repair = { ["-"] = { [0] = { -30, 0 } } },
    vendor = { vendor = { [5] = { 100, 2 } } },
    transfer = { ["-"] = { [0] = { -200, 0 } }, mail = { [0] = { 300, 0 } } },
  } } }, days = { ["20260101"] = { cash = { loot = { ["-"] = { [0] = { 70, 0 } } } } } } })
  eq(db.v, 2)
  eq(db.sessions[1].cash, {
    ["in"] = { vendor = { vendor = { [5] = { 100, 2 } } }, transfer = { mail = { [0] = { 300, 0 } } } },
    out = { repair = { ["-"] = { [0] = { -30, 0 } } }, transfer = { ["-"] = { [0] = { -200, 0 } } } },
  })
  eq(db.days["20260101"].cash, { ["in"] = { loot = { ["-"] = { [0] = { 70, 0 } } } }, out = {} })
  -- Already v2: left alone.
  local again = ns.InitDB(db)
  eq(again.sessions[1].cash.out.repair["-"][0], { -30, 0 })
end)

test("load: toc has compartment entry", function()
  local _, meta = tocFiles()
  eq(meta["AddonCompartmentFunc"], "Coffer_OnCompartmentClick")
  eq(meta["IconTexture"], [[Interface\AddOns\Coffer\Media\icon]])
end)

-- Load every toc file in order with a fake SlashCmdList (no CreateFrame, so nothing is wired and
-- no frame may be built). Globals set here are cleared again even when the test fails.
test("load: slash commands registered", function()
  local files = tocFiles()
  local saved = { SlashCmdList = _G.SlashCmdList, SLASH_COFFER1 = _G.SLASH_COFFER1,
                  Coffer_OnCompartmentClick = _G.Coffer_OnCompartmentClick }
  _G.SlashCmdList = {}
  local ok, err = pcall(function()
    local ns = {}
    -- Embedded libraries need the game (LibDBIcon builds a tooltip at load): left out here.
    for _, f in ipairs(files) do
      if not f:match("^Libs/") then load_addon(ns, "Coffer/" .. f) end
    end
    eq(type(_G.SlashCmdList.COFFER), "function", "SlashCmdList.COFFER")
    eq(_G.SLASH_COFFER1, "/coffer")
    eq(type(_G.Coffer_OnCompartmentClick), "function", "Coffer_OnCompartmentClick")
    eq(type(ns.UI), "table", "ns.UI")
    eq(ns.UI.frame, nil, "no window built at load")
  end)
  for k, v in pairs(saved) do _G[k] = v end
  if not ok then error(err, 0) end
end)
