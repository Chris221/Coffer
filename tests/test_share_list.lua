-- Coffer/share.json: what the Snag Companion app may send of CofferDB when a player turns that on. Everything the
-- list doesn't name stays on the PC, so these tests are about what it names.
require("fake_wow")
local F = require("share_filter")

-- Saved, and left out of the list on purpose. A new field in CofferDB belongs in share.json or here.
local LEFT_OUT = {
  -- Other people, or the player's own names.
  "CofferDB.peers", "CofferDB.hidden", "CofferDB.alts", "CofferDB.shareID",
  "CofferDB.chars.<character>.surname",
  -- What the player named a session.
  "CofferDB.sessions.<number>.name",
  -- Free text: chat and log lines, labels in the player's language, item names from mail.
  "CofferDB.probe", "CofferDB.probeOn", "CofferDB.probeQuiet",
  "CofferDB.sessions.<number>.startLabel",
  "CofferDB.sales.<number>.nm", "CofferDB.events.<number>.nm",
  "CofferDB.chars.<character>.tally.listed.<number>.name",
  -- Where the player is, by a name the game gives; the zone numbers are sent.
  "CofferDB.instances",
  -- How much gold the player has in all, and what the account keeps together.
  "CofferDB.chars.<character>.lastMoney", "CofferDB.warband", "CofferDB.warbandCounts", "CofferDB.warbandGold",
  -- Settings and window places.
  "CofferDB.settings", "CofferDB.ui", "CofferDB.minimap",
  -- Sums of what is sent, bookkeeping, and pickup days: saved as text, which the list has no kind for (the
  -- pickup's session is sent).
  "CofferDB.days", "CofferDB.sessionDay", "CofferDB.records", "CofferDB.open", "CofferDB.nextSession",
  "CofferDB.salesSeeded", "CofferDB.salesMoved",
  "CofferDB.transit.<character>.<number>.<number>.day",
  "CofferDB.sessions.<number>.startDay", "CofferDB.events.<number>.day",
  "CofferDB.chars.<character>.tally.bags.<number>.<number>.day",
  "CofferDB.chars.<character>.tally.listed.<number>.entries.<number>.day",
}
local leftOut = {}
for _, path in ipairs(LEFT_OUT) do leftOut[path] = true end

-- Every world the other test files make from here on: this file is the last to load, and tests run after that.
local worlds = {}
local newWorld = new_world
function new_world(...)
  local w = newWorld(...)
  worlds[#worlds + 1] = w
  return w
end

-- The paths of the list's rules that hold `kind`, sorted.
local function places(rules, kind, path, out)
  for k, r in pairs(rules) do
    local at = type(k) == "number" and path .. ".<number>" or path .. "." .. k
    if type(k) == "string" and k:find(kind, 1, true) then out[#out + 1] = at end
    if type(r) == "table" then places(r, kind, at, out) elseif r == kind then out[#out + 1] = at end
  end
  table.sort(out)
  return out
end

test("share list: it is there, and says what is sent in lines the app can show", function()
  local list = F.load()
  eq(list.format, 1)
  truthy(#list.about >= 1 and #list.about <= 10, "1 to 10 lines")
  for _, line in ipairs(list.about) do truthy(#line > 0 and #line <= 120, "at most 120 characters: " .. line) end
  eq(list.characters, { table = "CofferDB.chars", class = "class" })
end)

test("share list: only a mob's name and the area it was looted in are sent as text", function()
  local list = F.load()
  -- Drops.Corpse and Drops.Name: UnitName of a unit whose GUID is a Creature, never a player or a pet.
  -- Drops.Place: GetSubZoneText.
  eq(places(list.data, "game text", "", {}), {
    ".CofferDB.drops.<number>.<number>.w.<number>:<game text>",
    ".CofferDB.mobs.<number>.name",
  })
end)

test("share list: the words are every activity, category and channel Coffer has", function()
  local list = F.load()
  local ns = load_addon({}, "Coffer/Core.lua")
  for _, f in ipairs({ "Origin", "Tally", "Craft", "Farm", "Log", "Query", "UI" }) do load_addon(ns, "Coffer/" .. f .. ".lua") end
  local function set(words)
    local s = {}
    for _, w in ipairs(list.words[words]) do s[w] = true end
    return s
  end
  local origin, activity, category, channel = set("origin"), set("activity"), set("category"), set("channel")
  for o in pairs(ns.Labels.origins) do
    truthy(origin[o], "origin " .. o)
    truthy(activity[o] and activity[o .. "*"], "activity " .. o .. ", and guessed")
  end
  truthy(origin[ns.Farm.OVERLAP], "the overlap kept beside the farmed origins")
  for c in pairs(ns.Labels.spent) do truthy(category[c], "category " .. c) end
  for c in pairs(ns.Labels.channels) do truthy(channel[c], "channel " .. c) end
  for c in pairs(ns.Labels.transfers) do truthy(channel[c], "channel " .. c) end
end)

test("share list: a name in any text or key of the saved data is not sent", function()
  local NAME = "Zzbobzz"
  local list = F.load()
  -- A save with that name everywhere the list has a word, a character or a key, and in what it leaves out.
  local function planted(rule)
    if type(rule) == "string" then return NAME end
    local t = {}
    for k, r in pairs(rule) do
      if type(k) == "number" then
        t[1], t[NAME] = planted(r), planted(r)
      elseif k:find("^<number>:") then
        t["1436:Moonbrook"] = planted(r)
      elseif k == "<number>" then
        t[7], t[NAME] = planted(r), planted(r)
      elseif k:find("<", 1, true) then
        t[NAME], t[NAME .. " Smith"], t["Zzbobzz-6923"] = planted(r), planted(r), planted(r)
      else
        t[k] = planted(r)
      end
    end
    t.unlisted, t[NAME .. " again"] = NAME, { [NAME] = NAME }
    return t
  end
  local saved = planted(list.data.CofferDB)
  saved.mobs = { [116] = { name = "Defias Bandit", n = 1 } } -- the one text that is the game's
  -- One character is the player's own, with the name in everything it holds.
  local own = planted(list.data.CofferDB.chars["<character>"])
  own.surname = NAME
  saved.chars = { ["Own-1"] = own }
  for path in pairs(leftOut) do
    local key = path:match("^CofferDB%.(%a+)$")
    if key then saved[key] = { [NAME] = NAME, NAME } end
  end
  local seen = 0
  local function look(v, path)
    if type(v) == "table" then
      for k, x in pairs(v) do
        look(k, path)
        look(x, path .. "." .. tostring(k))
      end
    elseif type(v) == "string" then
      seen = seen + 1
      eq(v:find("Zzbob", 1, true), nil, path .. " holds " .. v)
    end
  end
  look(F.apply(list, saved), "sent")
  truthy(seen > 100, "it looked at something")
end)

test("share list: people you trade with, mail and learn from are not sent", function()
  local w = new_world({ money = 10000 })
  w:login()
  w:fire("MAIL_SHOW")
  w.hooks.SendMail("Zzbobzz")
  w:pay(-30)
  w:fire("MAIL_SEND_SUCCESS")
  w:fire("MAIL_CLOSED")
  local sent = w:db().events
  eq(sent[#sent].ch, "Zzbobzz", "Coffer keeps who the mail went to")
  local out = F.apply(F.load(), w:db())
  eq(out.events[tostring(#sent)].ch, "?")
  eq(out.events[tostring(#sent)].d, -30)
  local cash = out.sessions[tostring(w:session().id)].cash.out.postage
  eq(cash.Zzbobzz, nil)
  truthy(cash["?"], "the postage is still counted")
end)

-- What finding the mail price mix-up of 2027-01-01 needed and the list didn't have.
test("share list: purchases not collected yet, items in the mail to an alt and item counts are sent", function()
  local w = new_world({ money = 10000, client = "forever" })
  w:login()
  local key, entry = w:key(), { o = "bought", n = 3, cost = 12.5, s = 7, c = w:key() }
  local saved = {
    chars = { [key] = {
      lots = { [765] = { { n = 37, total = 5180, t = 1798845374 } } },
      bagCounts = { [765] = 4 }, bankCounts = { [2318] = 2 }, lastMoney = 424242,
    } },
    transit = { [key] = { [765] = { entry } }, ["Zzbobzz-Realm"] = { [765] = { entry } } },
    transitAt = { [key] = { [765] = 1798845374 } },
    warband = { [765] = { entry } },
  }
  local out = F.apply(F.load(), saved)
  local sent = { o = "bought", n = 3, cost = 12.5, s = 7, c = "Own" }
  eq(out, {
    chars = { Own = {
      lots = { ["765"] = { ["1"] = { n = 37, total = 5180, t = 1798845374 } } },
      bagCounts = { ["765"] = 4 }, bankCounts = { ["2318"] = 2 },
    } },
    -- A character that isn't the player's own goes without its name.
    transit = { Own = { ["765"] = { ["1"] = sent } }, someone = { ["765"] = { ["1"] = sent } } },
    transitAt = { Own = { ["765"] = 1798845374 } },
  }, "and neither how much gold there is nor the warband bank")
end)

-- Last of all: what every world of every test file saved.
test("share list: everything Coffer saves is in the list or left out on purpose", function()
  local list = F.load()
  -- Words that stand for something the player named or the game named: "?" is what they should become.
  local free = { ["CofferDB.events.<number>.ch"] = true, ["CofferDB.events.<number>.fx.ch"] = true }
  local missing, count = {}, 0
  for _, w in ipairs(worlds) do
    local db = w.api and w.api.CofferDB
    if type(db) == "table" and type(db.chars) == "table" then
      count = count + 1
      F.apply(list, db, function(path, what, v)
        if leftOut[path] or free[path] or path:find("%.cash%.<way>%.<category>%.<channel>$") then return end
        -- m: false is "several mobs", which a number can't say.
        if v == false and path:find("%.m$") then return end
        if path == "CofferDB.sessions.old1" then return end -- a made-up key in the settings tests
        missing[path .. " (" .. what .. ", such as " .. (type(v) == "table" and "a table" or tostring(v)) .. ")"] = true
      end)
    end
  end
  local names = {}
  for m in pairs(missing) do names[#names + 1] = m end
  table.sort(names)
  eq(names, {}, count .. " saves")
  -- Run alone, this file has only its own few saves to look at.
  if not (arg and arg[1]) then truthy(count > 500, "saves of the other tests, " .. count) end
end)
