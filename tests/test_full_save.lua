-- full-save.json: where a whole saved file holds other people's names, for the Snag Companion app to replace before a
-- player sends one. The app gets it from the site, for the version it finds installed, so it is not in the addon's
-- folder. These tests read the places the way the app does.
require("fake_wow")
require("fake_social")
local json = require("share_filter").json

local function load()
  local f = assert(io.open("full-save.json", "rb"))
  local text = f:read("*a")
  f:close()
  return json(text)
end

local function set(list)
  local s = {}
  for _, v in ipairs(list) do s[v] = true end
  return s
end

-- The texts at one place: a path ends in a value, or in <key> for the table's own keys; * is any key.
local function at(root, path, found)
  local steps = {}
  for s in path:gmatch("[^.]+") do steps[#steps + 1] = s end
  local function walk(t, i)
    if i > #steps then
      if type(t) == "string" then found[t] = true end
    elseif type(t) == "table" then
      if steps[i] == "<key>" then
        for k in pairs(t) do if type(k) == "string" then found[k] = true end end
      elseif steps[i] == "*" then
        for _, v in pairs(t) do walk(v, i + 1) end
      else
        walk(t[steps[i]], i + 1)
      end
    end
  end
  walk(root, 1)
end

-- The names in the texts written like one of `lines`: what stands where <name> is, up to the line's next
-- words, or to the end when it is last.
local function inLines(root, lines, found)
  local function read(text)
    for _, line in ipairs(lines) do
      local before, after = line:match("^(.-)<name>(.*)$")
      local _, stop = text:find(before, 1, true)
      local last = stop and (after == "" and #text or (text:find(after, stop + 1, true) or 0) - 1)
      if last and last > stop then found[text:sub(stop + 1, last)] = true end
    end
  end
  local function walk(t)
    for k, v in pairs(t) do
      if type(k) == "string" then read(k) end
      if type(v) == "table" then walk(v) elseif type(v) == "string" then read(v) end
    end
  end
  walk(root)
end

-- Every name at the list's places and in its lines, sorted: without its words and the player's own characters. On Forever mail
-- names those "First Surname" and the save keys them "First-Realm"; one with no surname saved yet (not logged
-- in since they are kept) goes by the first name alone, as in Alts.Find.
local function people(db)
  local list, found, own, noSurname, out = load(), {}, {}, {}, {}
  for _, path in ipairs(list.people) do at({ CofferDB = db }, path, found) end
  inLines(db, list.lines, found)
  for key, c in pairs(db.chars) do
    local first = key:match("^[^-]+")
    own[key:lower()], own[first:lower()] = true, true
    if c.surname then own[(first .. " " .. c.surname):lower()] = true else noSurname[first:lower()] = true end
  end
  local words = set(list.words)
  for name in pairs(found) do
    local first = name:lower():match("^(%S+)%s")
    if not words[name] and not own[name:lower()] and not noSurname[first or ""] then out[#out + 1] = name end
  end
  table.sort(out)
  return out
end

local function mailTo(w, name)
  w:fire("MAIL_SHOW")
  w.hooks.SendMail(name, "hi", "")
  w:pay(-30)
  w:fire("MAIL_SEND_SUCCESS")
  w:fire("MAIL_CLOSED")
end

-- Mainy mails, trades, trains, flies, pays for a quest and hears another player.
local function busyWorld()
  local w = new_world({ money = 100000 })
  w:login()
  w:wait(15)
  mailTo(w, "Zzann Smith")
  w.tradePartner = "Zzbob"
  w:fire("TRADE_SHOW")
  w.tradeMoneyOut = 500
  w:fire("TRADE_ACCEPT_UPDATE", 1, 1)
  w:fire("TRADE_CLOSED")
  w:pay(-500)
  w:wait(15)
  w.trainer[1] = { name = "Turn Undead", sub = "Rank 1" }
  w:fire("TRAINER_SHOW")
  w.hooks.BuyTrainerService(1)
  w:pay(-500)
  w:fire("TRAINER_CLOSED")
  w:wait(15)
  w.taxiNames[2] = "Sentinel Hill, Westfall"
  w:fire("TAXIMAP_OPENED")
  w.hooks.TakeTaxiNode(2)
  w:fire("TAXIMAP_CLOSED")
  w:pay(-50)
  w:wait(15)
  w.api.GetTitleText = function() return "Bloodied Insignia" end
  w.api.GetQuestMoneyToGet = function() return 300 end
  w.hooks.GetQuestReward(1)
  w:pay(-300)
  local db = w:db()
  w.ns.Share.Apply(db, "AbCdEfGh12", "Zzcat", { chars = {}, names = { [36] = "The Deadmines" } }, w.api.time(), "Zzcat-Farrealm")
  w.ns.Share.Hide(db, "AbCdEfGh13", "Zzdan")
  return w, db
end

local EVERYONE = { "Zzann Smith", "Zzbob", "Zzcat", "Zzcat-Farrealm", "Zzdan" }

-- What the site refuses in a list. A refused list means no button, and nobody would see why.
local FIELDS = { format = true, about = true, people = true, characters = true, surnames = true, words = true, lines = true }

local function complaints(list)
  local out = {}
  local function check(ok, what) if not ok then out[#out + 1] = what end end
  local function sizes(name, least, most, longest)
    local texts = list[name] or {}
    check(#texts >= least and #texts <= most, name .. ": how many")
    for _, v in ipairs(texts) do check(#v > 0 and #v <= longest, name .. ": " .. v) end
  end
  for field in pairs(list) do check(FIELDS[field], "unknown field " .. field) end
  check(list.format == 1, "format")
  sizes("about", 1, 10, 120)
  sizes("words", 0, 500, 100)
  sizes("lines", 0, 50, 200)
  for _, line in ipairs(list.lines or {}) do
    check(select(2, line:gsub("<name>", "")) == 1, "one <name>: " .. line)
  end
  check(#list.people <= 200, "people: how many")
  local seen = {}
  for _, path in ipairs(list.people) do
    local steps = select(2, path:gsub("[^.]+", ""))
    local key = path:find("<key>", 1, true)
    check(path:find("^CofferDB%.") and steps >= 2 and steps <= 16, "path: " .. path)
    check(not key or path:sub(key - 1) == ".<key>", "<key> last: " .. path)
    check(not seen[path], "twice: " .. path)
    seen[path] = true
  end
  check(list.characters == "CofferDB.chars", "characters")
  check(not list.surnames or list.surnames:sub(1, #list.characters + 3) == list.characters .. ".*.", "surnames")
  return out
end

test("full save: the list keeps to the site's rules", function()
  eq(complaints(load()), {})
  local f = assert(io.open("full-save.json", "rb"))
  local size = f:seek("end")
  f:close()
  truthy(size <= 64 * 1024, "at most 64 KB")
end)

test("full save: a list the site would refuse is noticed", function()
  local function broken(change)
    local list = load()
    change(list)
    return #complaints(list)
  end
  eq(broken(function(l) l.surname, l.surnames = l.surnames, nil end), 1, "a misspelt field")
  eq(broken(function(l) l.people[1] = "CofferDB.<key>.name" end), 1, "<key> in the middle")
  eq(broken(function(l) l.people[1] = l.people[2] end), 1, "a place twice")
  eq(broken(function(l) l.lines[1] = "send mail" end), 1, "a line without <name>")
  eq(broken(function(l) l.about[1] = ("x"):rep(121) end), 1, "a long about line")
  eq(broken(function(l) l.surnames = "CofferDB.alts.*.surname" end), 1, "surnames of something else")
end)

test("full save: the list is not in the addon players download", function()
  local inside = io.open("Coffer/full-save.json", "rb")
  if inside then inside:close() end
  eq(inside, nil, "in the addon's folder")
  local f = assert(io.open(".pkgmeta", "rb"))
  local ignore = f:read("*a"):match("\nignore:\r?\n(.-)\r?\n\r?\n")
  f:close()
  truthy(ignore and ignore:find("- full-save.json", 1, true), "the packager leaves it out")
end)

test("full save: the people you mail, trade with, hear from and hide are found, and nothing else is", function()
  local _, db = busyWorld()
  eq(people(db), EVERYONE)
end)

test("full save: an old session's people are found once it is a day's total", function()
  local w, db = busyWorld()
  local s = w:session()
  s["end"] = s.last
  db.open = {}
  w.ns.Sessions.Compact(db, w.api.time() + 400 * 86400)
  eq(db.sessions[s.id], nil, "archived")
  db.events = {}
  eq(people(db), EVERYONE)
end)

test("full save: a run over midnight keeps its people findable", function()
  local db = { chars = {}, sessions = { { extraDays = { ["20261216"] = { cash = { out = { cod = { Zzeve = { [0] = { -5, 0 } } } } } } } } } }
  eq(people(db), { "Zzeve" })
end)

test("full save: a mail or trade moved in the Log still gives its person", function()
  local ns = load_addon({}, "Coffer/Core.lua")
  for _, f in ipairs({ "Tally", "Sessions", "Query", "Log" }) do load_addon(ns, "Coffer/" .. f .. ".lua") end
  for _, cat in ipairs(ns.Log.SPENT) do
    if cat ~= "postage" then
      local w = new_world({ money = 100000 })
      w:login()
      w:wait(15)
      mailTo(w, "Zzann Smith")
      load_addon(w.ns, "Coffer/Query.lua")
      load_addon(w.ns, "Coffer/Log.lua")
      local e = w:events("postage")[1]
      truthy(w.ns.Log.Fix(w:db(), e, "spent:" .. cat), "moved to " .. cat)
      eq(people(w:db()), { "Zzann Smith" }, cat)
    end
  end
end)

test("full save: every spending category is a place for people, or is known to name something else", function()
  local ns = load_addon({}, "Coffer/Core.lua")
  for _, f in ipairs({ "Tally", "Sessions", "Query", "Log" }) do load_addon(ns, "Coffer/" .. f .. ".lua") end
  local paths = set(load().people)
  local names = { flight = true, training = true, questcost = true } -- where to, which skill, which quest
  for _, cat in ipairs(ns.Log.SPENT) do
    for _, root in ipairs({ "sessions.*", "sessions.*.extraDays.*", "days.*" }) do
      local path = "CofferDB." .. root .. ".cash.out." .. cat .. ".<key>"
      eq(paths[path] or false, not names[cat], path)
    end
  end
end)

-- With the debug log on, some people are only in it.
local function logged(fn, opts)
  local bus = social_bus()
  local w = new_world(opts or { money = 100000 })
  bus:join(w, { guild = "G", friends = { "Zzfay-Realm" } })
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w:login()
  w:wait(15)
  w.ns.Events.state.probe = true
  fn(w)
  return w:db()
end

local function hears(w, kind, channel, sender)
  local Share = w.ns.Share
  local code = Share.CLIENT_CODES[w.ns.Report.Client((select(4, w.api.GetBuildInfo())))] or "u"
  w:fire("CHAT_MSG_ADDON", w.ns.Comm.PREFIX, Share.Message(kind, code, "AbCdEfGh12"), channel, sender)
end

test("full save: someone who is only in the debug log is found", function()
  local function only(name, fn) eq(people(logged(fn)), { name }) end
  only("Zzann Smith", function(w)
    w.hooks.SendMail("Zzann Smith", "hi", "") -- the mail never went
    w:fire("MAIL_FAILED")
  end)
  only("Zzbob", function(w)
    w.tradePartner = "Zzbob"
    w:fire("TRADE_SHOW")
    w:fire("TRADE_ACCEPT_UPDATE", 1, 1)
  end)
  for _, kind in ipairs({ "hello", "stop" }) do
    only("Zzeve-Realm", function(w) hears(w, kind, "GUILD", "Zzeve-Realm") end)
    only("Zzfay-Realm", function(w) hears(w, kind, "WHISPER", "Zzfay-Realm") end)
  end
end)

test("full save: a log line with no name in it gives none", function()
  eq(people(logged(function(w)
    w:fire("TRADE_ACCEPT_UPDATE", 1, 1) -- the game doesn't say with whom
    w.ns.Events.probe("board got bn U from 21") -- a Battle.net account's number
    w.ns.Events.probe("cancelled auction back: item 2318 x2, 1 from listed")
    w.ns.Events.probe("board drop guild own")
  end)), {})
end)

test("full save: every line it reads for a name is one Coffer writes", function()
  local source = {}
  for _, f in ipairs({ "Comm", "Hooks" }) do
    local h = assert(io.open("Coffer/" .. f .. ".lua", "rb"))
    source[#source + 1] = h:read("*a")
    h:close()
  end
  source = table.concat(source)
  for _, line in ipairs(load().lines) do
    local code = line:gsub("^board got %a+ %u from ", "board got %%s %%s from "):gsub("<name>$", ""):gsub("<name>", "%%s")
    truthy(#line <= 200 and source:find(code, 1, true), line .. " as " .. code)
  end
end)

test("full save: your own characters are not other people, with or without a surname", function()
  local w = new_world({ money = 100000 })
  w:login()
  w:wait(15)
  local db = w:db()
  db.chars["Alty-Realm"], db.alts["Alty-Realm"] = { surname = "Brightwood" }, true
  mailTo(w, "Alty Brightwood")
  mailTo(w, "alty")
  mailTo(w, "Alty Zzother") -- another player with the same first name
  eq(people(db), { "Alty Zzother" })
  db.chars["Alty-Realm"].surname = nil
  eq(people(db), {}, "no surname saved yet")
end)

test("full save: the words are the channels Coffer has", function()
  local words = set(load().words)
  local share = require("share_filter").load()
  for _, c in ipairs(share.words.channel) do truthy(words[c], "channel " .. c) end
end)
