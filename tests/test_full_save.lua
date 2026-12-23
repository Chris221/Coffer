-- Coffer/full-save.json: where a whole saved file holds other people's names, for the Snag Companion app to replace
-- before a player sends one. These tests read the places the way the app does.
require("fake_wow")
local json = require("share_filter").json

local function load()
  local f = assert(io.open("Coffer/full-save.json", "rb"))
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

-- Every name at the list's places, sorted: without its words and the player's own characters. On Forever mail
-- names those "First Surname" and the save keys them "First-Realm"; one with no surname saved yet (not logged
-- in since they are kept) goes by the first name alone, as in Alts.Find.
local function people(db)
  local list, found, own, noSurname, out = load(), {}, {}, {}, {}
  for _, path in ipairs(list.people) do at({ CofferDB = db }, path, found) end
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

test("full save: the list reads as the app needs it", function()
  local list = load()
  eq(list.format, 1)
  truthy(#list.about >= 1 and #list.about <= 10, "1 to 10 lines")
  for _, line in ipairs(list.about) do truthy(#line > 0 and #line <= 120, "at most 120 characters: " .. line) end
  eq(list.characters, "CofferDB.chars")
  local seen = {}
  for _, path in ipairs(list.people) do
    truthy(path:find("^CofferDB%.") and not seen[path], path)
    seen[path] = true
  end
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
