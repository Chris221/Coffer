-- Marked runs: every line the window and its hovers show goes through the lookup, so with the test
-- mark on, no English may be left outside a mark. Later areas (the other tabs, the settings page,
-- chat) add their own runs below, the same way.
require("fake_wow")

local S = require("frame_stub")
local marked = require("marked")

-- The test world's own names (never looked up): the character, its realm, the items, zones, areas
-- and mobs the data below uses, and the labels a spending detail carries from the game.
local ALLOW = {
  "Mainy-Realm", "Mainy", "Realm",
  "Silverleaf", "Linen Cloth", "Refreshing Spring Water", "Simple Wood", "Light Leather", "Ruined Pelt",
  "Bloodpike", "Coarse Thread", "Wool Cloth", "Bolt of Woolen Cloth", "Red Woolen Boots",
  "Blue Dye", "Fine Thread",
  "Westfall", "Felwood", "Ashenvale", "The Molsen Farm", "Jangolode Mine", "Shadow Hold",
  "Defias Pillager", "Murloc Tidehunter", "Gnoll Brute", "Harvest Golem", "Flightmaster", "Herb loop",
}

-- The Earned and Spent views the window draws, made by hand so every kind of line shows: every
-- activity, channel and spending category, estimated and part-estimated rows, unsold stock with and
-- without a price, unpriced stock, a crafted sale with a cost, and a cost unknown for some.
local ORIGINS = { "herbing", "mining", "skinning", "fishing", "mob", "container", "quest", "bought",
                  "crafted", "trade", "mail", "loot", "unknown", "income", "gear" }
local SPENT = { "vendorbuy", "repair", "ahdeposit", "ahbuy", "postage", "cod", "training", "flight", "trade",
                "mail", "other", "transmog", "barber", "reforge", "token", "craftorder", "questcost", "bankslot" }
local CHANNELS = { "vendor", "ah", "coin", "reward", "mail", "trade", "other", "ahdeposit", "ahbuy", "token",
                   "commission", "craftorder", "loot", "quest" }

local function fakeView(range)
  local earned = {}
  for i, o in ipairs(ORIGINS) do
    earned[#earned + 1] = { origin = o, copper = 40000 - i * 1000, estimated = (o == "unknown" or o == "mining"),
      unsold = 0, unpriced = 0, channels = { { ch = CHANNELS[(i - 1) % #CHANNELS + 1], copper = 5000 },
                                             { ch = "-", copper = 1 } }, items = {} }
  end
  local function row(o) for _, r in ipairs(earned) do if r.origin == o then return r end end end
  -- the same activity both tallied and guessed: "(some est.)"
  earned[#earned + 1] = { origin = "herbing", copper = 900, estimated = true, unsold = 0, unpriced = 0,
    channels = { { ch = "ahdeposit", copper = 300 } }, items = {} }
  local herb = row("herbing")
  herb.unsold, herb.unsoldValue, herb.unpriced = 6, 12000, 2
  herb.channels = {}
  for i, ch in ipairs(CHANNELS) do herb.channels[i] = { ch = ch, copper = 1000 + i } end
  herb.items = { { itemID = 765, n = 4, copper = 30000, held = 2, listed = 3, prices = { [7500] = 4, [6000] = 1 } } }
  row("skinning").unsold = 3                          -- unsold stock with no price
  row("bought").copper, row("bought").unsold, row("bought").unsoldValue = 0, 3, 5000  -- only unsold stock
  row("mob").items = { { itemID = 2589, n = 9, copper = 1170 }, { itemID = 4865, n = 2, copper = 6 } }
  row("unknown").items = {
    { itemID = 13057, n = 2, copper = 9460, picked = { [40] = { n = 1, day = "20261217", start = 1797565894 },
      [41] = { n = 2, day = "20261218" }, none = { n = 1 } } },
    { itemID = 2997, n = 1, copper = 5, picked = { [40] = { n = 1, day = "20261217" } } },
    { itemID = 2320, n = 1, copper = 4, picked = { none = { n = 1 } } } }
  for i = 42, 46 do row("unknown").items[1].picked[i] = { n = 1, day = "202612" .. (i - 23) } end
  row("crafted").unsold = 1
  row("crafted").items = {
    { itemID = 4313, n = 5, copper = 11005, held = 1, listed = 3, costed = 5, cost = 8680, costGross = 11005, costEst = true,
      prices = { [2375] = 2, [2180] = 3 } },
    { itemID = 2592, n = 3, copper = 99, costed = 1, cost = 20, costGross = 33 },
    { itemID = 6260, n = 1, copper = 12 },
  }
  local spent = {}
  for i, cat in ipairs(SPENT) do
    spent[#spent + 1] = { cat = cat, copper = 3000 - i, details = {} }
  end
  spent[1].details = { { item = 159, n = 5, copper = 125 }, { item = 2589, n = 1, copper = 13 }, { n = 0, copper = 5 } }
  spent[2].details = { { ch = "Flightmaster", n = 0, copper = 40 } }
  return { earned = earned, spent = spent, cashIn = 12345, net = range == "session" and -250 or 66000,
    active = 6720, perHour = range ~= "session" and 104500 or nil, transfersIn = 20000, transfersOut = 5000,
    transfersBy = { warband = { 20000, 0 }, guild = { 0, 5000 } }, unsoldValue = 17000,
    sharedArchive = range == "all" or nil }
end

-- The window built and shown in a world with two past runs (one named), the Query view replaced by
-- the hand-made one (a session opened from History keeps the real one), a recording tooltip as
-- GameTooltip and the data the Earned hovers read: drops, a craft and a listing. locale, when given,
-- is the game's language (its one-time note goes to a quiet chat frame).
local function openMarked(fn, extra, markOn, locale)
  local tip = marked.tooltip()
  local globals = { GameTooltip = tip }
  for k, v in pairs(extra or {}) do globals[k] = v end
  S.withFrameApi(function()
    local w = new_world({ money = 1000, locale = locale })
    if locale then w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end } end
    w:login()
    w:wait(60)
    w:login()
    local d, key = w:db(), w:key()
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    local real = w.ns.Query.View
    w.ns.Query.View = function(db, opts)
      if opts.sessionID then return real(db, opts) end
      return fakeView(opts.range)
    end
    -- what the Earned hovers read
    d.crafts[4313] = { n = 3, others = 2, cost = 800, mats = {
      { id = 2997, n = 4, copper = 720, how = "crafted" }, { id = 2318, n = 2, copper = 0, how = "market" },
      { id = 2320, n = 1, copper = 100, how = "bought" }, { id = 2321, n = 1, copper = 0, how = "free" },
      { id = 2592, n = 1, copper = 0, how = "unpriced" }, { id = 6260, n = 1, copper = 12, how = "mixed" } } }
    d.crafts[2592] = { n = 1, others = 1, cost = 20, mats = { { id = 2320, n = 1, copper = 20, how = "bought" } } }
    local char = d.chars[key]
    char.tally = char.tally or { bags = {}, listed = {} }
    char.tally.listed[4313] = { name = "Red Woolen Boots", entries = { { o = "crafted", n = 3, p = 2293 },
                                                                       { o = "crafted", n = 1, p = 2500 } } }
    char.tally.listed[765] = { name = "Silverleaf", entries = { { o = "herbing", n = 3, p = 800 } } }
    local Drops = w.ns.Drops
    -- Linen Cloth: five mobs, the third with no name, so the hover says "and 2 more" and "Unknown mob"
    Drops.Corpse(d, 1, "Defias Pillager"); Drops.Item(d, 2589, 1, 2, Drops.Place(1436, "The Molsen Farm"), 100)
    Drops.Corpse(d, 2, "Murloc Tidehunter"); Drops.Item(d, 2589, 2, 1, Drops.Place(1436, "Jangolode Mine"), 100)
    Drops.Item(d, 2589, 3, 1, Drops.Place(1448, ""), 100)
    Drops.Corpse(d, 4, "Gnoll Brute"); Drops.Item(d, 2589, 4, 1, Drops.Place(1440, "Shadow Hold"), 100)
    Drops.Corpse(d, 5, "Harvest Golem"); Drops.Item(d, 2589, 5, 1, Drops.Place(0, ""), 100)
    if markOn then marked.on(w.ns) end  -- after the files are loaded, before the window is built
    w.ns.UI.Toggle()
    fn({ w = w, ns = w.ns, UI = w.ns.UI, f = w.ns.UI.frame, tip = tip, d = d })
  end, globals)
end

-- Every text the window holds right now, added to seen (in order, once each).
local function harvest(seen)
  for line in S.texts():gmatch("[^\n]+") do
    if not seen.set[line] then seen.set[line] = true; seen[#seen + 1] = line end
  end
end

-- Hover every row, so the tooltip lines are recorded.
local function hoverRows(f)
  for _, r in ipairs(f.list.rows) do
    if rawget(r, "line") and r.scripts.OnEnter then r.scripts.OnEnter(r) end
  end
end

local function expandAll(UI)
  UI.state.expanded = {}
  for _, o in ipairs(ORIGINS) do UI.state.expanded[o] = true end
  for _, c in ipairs(SPENT) do UI.state.expanded["spent:" .. c] = true end
end

local function pick(f, list, value)
  for _, b in ipairs(list) do if b.value == value then b.scripts.OnClick(b) end end
end

test("marked: the window, every tab and range", function()
  openMarked(function(o)
    local UI, f = o.UI, o.f
    local seen = { set = {} }
    for _, who in ipairs({ "me", "all" }) do
      UI.state.who = who
      for _, tab in ipairs({ "summary", "history" }) do
        for _, range in ipairs({ "session", "today", "week", "all" }) do
          UI.state.tab, UI.state.range, UI.state.sessionID, UI.state.at = tab, range, nil, nil
          expandAll(UI)
          UI.Refresh()
          harvest(seen)
          hoverRows(f)
        end
      end
    end
    -- an open session (the real view: nothing earned or spent in it), then dates opened from elsewhere
    local past
    for id, s in pairs(o.d.sessions) do if not past or id < past then past = id end end
    o.d.sessions[past].name = "Herb loop"
    UI.state.who = "me"
    UI.OpenSession(past, "history")
    harvest(seen)
    hoverRows(f)
    UI.OpenDates("week", 1700000000, "Best week", "records")
    harvest(seen)
    UI.state.who = "all"
    UI.Refresh()
    harvest(seen)
    truthy(#seen > 40, "the run drew text")
    local shown = 0
    for _, line in ipairs(seen) do if line:find("«", 1, true) then shown = shown + 1 end end
    truthy(shown > 40, "marked lines were drawn: " .. shown)
    marked.check(seen, ALLOW)
    marked.check(o.tip.lines, ALLOW)
  end, nil, true)
end)

test("marked: hovers on the Summary tab", function()
  openMarked(function(o)
    local UI, f, tip = o.UI, o.f, o.tip
    UI.state.tab, UI.state.range, UI.state.who = "summary", "today", "me"
    expandAll(UI)
    UI.Refresh()
    local function find(test)
      for _, r in ipairs(f.list.rows) do
        local l = rawget(r, "line")
        if l and test(l) then return r end
      end
    end
    local function hover(row)
      tip.lines = {}
      row.scripts.OnEnter(row)
      return table.concat(tip.lines, "\n")
    end
    local seen = {}
    -- an item row of Mob drops: the drops (more than three mobs, one unnamed) and the sale lines
    local mobItem = find(function(l) return l.kind == "item" and l.itemID == 2589 end)
    local text = hover(mobItem)
    truthy(text:find("Drops from:", 1, true), text)
    truthy(text:find("and 2 more", 1, true), text)
    truthy(text:find("Unknown mob", 1, true), text)
    marked.check(tip.lines, ALLOW)
    -- the item with sale prices, still listed over a range of prices, held and listed
    local herbItem = find(function(l) return l.kind == "item" and l.itemID == 765 end)
    text = hover(herbItem)
    truthy(text:find("Sold for:", 1, true), text)
    truthy(text:find("Still listed:", 1, true), text)
    marked.check(tip.lines, ALLOW)
    -- crafted rows: the craft used, the cost, a listing over a range, and a cost unknown for some
    local boots = find(function(l) return l.kind == "item" and l.itemID == 4313 end)
    text = hover(boots)
    truthy(text:find("One craft", 1, true), text)
    truthy(text:find("along with 2 other items", 1, true), text)
    truthy(text:find(" to ", 1, true), text)
    marked.check(tip.lines, ALLOW)
    local wool = find(function(l) return l.kind == "item" and l.itemID == 2592 end)
    text = hover(wool)
    truthy(text:find("along with 1 other item", 1, true), text)
    marked.check(tip.lines, ALLOW)
    -- Already owned rows: the dates picked up, one date, and never seen to arrive
    local owned = find(function(l) return l.kind == "item" and l.itemID == 13057 end)
    truthy(owned.label:GetText():find("picked up", 1, true), owned.label:GetText())
    text = hover(owned)
    truthy(text:find("Picked up in", 1, true) and text:find("and 2 more sessions", 1, true), text)
    truthy(text:find("Coffer didn't see this arrive", 1, true), text)
    marked.check(tip.lines, ALLOW)
    for _, id in ipairs({ 13057, 2997, 2320 }) do
      marked.check({ find(function(l) return l.kind == "item" and l.itemID == id end).label:GetText() }, ALLOW)
    end
    local cost = find(function(l) return l.kind == "detail" and l.text:find("cost unknown", 1, true) end)
    truthy(cost, "a cost line with an unknown cost")
    marked.check({ cost.label:GetText() }, ALLOW)
    -- an activity row and a spending row
    tip.lines = {}
    hoverRows(f)
    marked.check(tip.lines, ALLOW)
    -- the two sections, shown and hidden, and the Cash net card
    for _ = 1, 2 do
      for _, key in ipairs({ "earned", "spent" }) do
        local r = find(function(l) return l.kind == "section" and l.key == key end)
        truthy(hover(r):find("«Click to ", 1, true), hover(r))
        marked.check(tip.lines, ALLOW)
        r.scripts.OnMouseUp(r)
      end
    end
    truthy(hover(f.cards.net):find("«Cash in»", 1, true), hover(f.cards.net))
    marked.check(tip.lines, ALLOW)
    -- the minimap button
    local made = {}
    local libs = {
      ["LibDataBroker-1.1"] = { NewDataObject = function(_, name, obj) made[name] = obj; return obj end },
      ["LibDBIcon-1.0"] = { Register = function() end, Hide = function() end, Show = function() end },
    }
    local old = _G.LibStub
    _G.LibStub = function(name) return libs[name] end
    local ok, err = pcall(function()
      UI.SetupMinimap()
      tip.lines = {}
      made.Coffer.OnTooltipShow(tip)
      truthy(#tip.lines > 6, "the button's lines")
      marked.check(tip.lines, ALLOW)
      truthy(tip.lines[2]:find("«", 1, true), tip.lines[2])
    end)
    _G.LibStub = old
    if not ok then error(err, 0) end
    -- the footer and the line under the cards, in words
    marked.check({ UI.Footer(fakeView("all")) }, ALLOW)
    marked.check({ select(2, UI.Footer(fakeView("all"))) }, ALLOW)
    marked.check({ UI.SubLine(fakeView("all")) }, ALLOW)
  end, nil, true)
end)

test("marked: labels are looked up when shown", function()
  local ns = load_addon({}, "Coffer/UI.lua")  -- loaded with the mark off
  marked.on(ns)
  local Labels = ns.Labels
  eq(Labels.Origin("mob"), "«Mob drops»")
  eq(Labels.Origin("mob", true), "««Mob drops» (estimated)»")
  eq(Labels.Spent("repair"), "«Repairs»")
  eq(Labels.Channel("ah"), "«AH»")
  eq(Labels.Transfer("guild"), "«Guild bank»")
  eq(Labels.Origin("weird"), "weird")
  eq(Labels.Spent("weird"), "weird")
  eq(Labels.Channel("weird"), "weird")
  -- every key the tables hold has a lookup
  for key in pairs(Labels.origins) do truthy(Labels.Origin(key):find("«", 1, true), key) end
  for key in pairs(Labels.spent) do truthy(Labels.Spent(key):find("«", 1, true), key) end
  for key in pairs(Labels.channels) do truthy(Labels.Channel(key):find("«", 1, true), key) end
  for key in pairs(Labels.transfers) do truthy(Labels.Transfer(key):find("«", 1, true), key) end
  truthy(ns.UI.Duration(300):find("«", 1, true))
  truthy(ns.UI.Duration(6720):find("«", 1, true))
  marked.off(ns)
  eq(Labels.Origin("mob"), "Mob drops")
end)

local LONG = "Laufbezeichnung jetzt dauerhaft speichern"

local function widths(language)
  local out
  S.withFrameApi(function()
    local w = new_world({ money = 1000 })
    w:login()
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    if language then
      w.ns.Locale.add("Save name", LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG)
      w.ns.Locale.add("Session", LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG)
      w.ns.Locale.add("< Back", LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG)
      w.ns.Locale.add("Report a problem", LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG, LONG)
      w.ns.Locale.Use("deDE")
    end
    w.ns.UI.Toggle()
    local f = w.ns.UI.frame
    out = { save = f.saveName:GetWidth(), back = f.back:GetWidth(), report = f.report:GetWidth(),
            range1 = f.tabs[1]:GetWidth(), range2x = f.tabs[2].anchor.x, min = w.ns.UI.MinWidth(f),
            frame = f:GetWidth(), nameX = f.runName.anchor.x }
  end)
  return out
end

test("width: a long label widens its button and the window's minimum", function()
  eq(#LONG >= 40, true)
  local en, de = widths(false), widths(true)
  eq({ en.save, en.back, en.range1 }, { 104, 72, 78 }, "English buttons keep today's widths")
  eq(en.report, 110, "English Report a problem keeps today's 110")
  eq(en.min, 520, "English minimum width")
  eq({ en.range2x, en.nameX }, { 94, 172 }, "English layout keeps its places")
  truthy(de.save > 104, "Save name widened: " .. de.save)
  truthy(de.back > 72, "Back widened: " .. de.back)
  truthy(de.report > en.report, "Report a problem widened: " .. de.report)
  truthy(de.range1 > 78, "a range button widened: " .. de.range1)
  truthy(de.range2x > en.range2x, "the next range button moved over")
  truthy(de.nameX > en.nameX, "the run name box moved clear of the longer Back button")
  truthy(de.min > en.min, "the window's minimum grew: " .. de.min)
  truthy(de.frame >= de.min, "the window itself is at least the minimum")
end)

-- ---------------------------------------------------------------------------------------------
-- The other tabs: Log, AH Sales, Wealth, Records and Board. Each run builds a world holding the
-- data that makes every optional line show, turns the mark on after the files are loaded, and
-- checks that every line the tab draws and every hover says is marked.

local TAB_FILES = { "Query", "UI", "LogTab", "SalesTab", "WealthTab", "Records", "RecordsTab", "Farm", "Board",
                    "BoardTab" }

local TAB_ALLOW = {
  "Mainy-Realm", "Mainy", "Realm", "Bob-Realm", "Bob", "Bobalt", "Zed", "Me", "Altie", "Carl",
  "Silverleaf", "Linen Cloth", "Red Woolen Boots", "Ruined Pelt",
  "Defias Pillager", "Westfall", "Felwood", "Wailing Caverns", "Silk run", "Flightmaster", "Herb loop",
}

local function worldTime(get)
  return function(t)
    if t then return os.time(t) end
    return get().api.time()
  end
end

local function itemInfo(id)
  local names = { [765] = "Silverleaf", [2589] = "Linen Cloth", [4313] = "Red Woolen Boots", [2592] = "Ruined Pelt" }
  if names[id] then return names[id], "[" .. names[id] .. "]" end
end

-- fn(o) runs in a world with every tab file loaded, the window built with the mark on, a recording
-- tooltip as GameTooltip. setup(o) runs first, with the mark off. With opts.locale the game is in that
-- language and the mark stays off, so the real rows are drawn.
local function tabWorld(setup, fn, opts)
  opts = opts or {}
  local tip = marked.tooltip()
  local w
  local globals = { GameTooltip = tip, time = worldTime(function() return w end), GetItemInfo = itemInfo }
  S.withFrameApi(function()
    w = new_world({ money = opts.money or 5000, locale = opts.locale })
    if opts.locale then w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end } end
    w:login()
    for _, f in ipairs(TAB_FILES) do load_addon(w.ns, "Coffer/" .. f .. ".lua") end
    local o = { w = w, ns = w.ns, UI = w.ns.UI, tip = tip, d = w:db(), s = w:session() }
    if setup then setup(o) end
    if not opts.locale then marked.on(w.ns) end
    o.UI.Toggle()
    o.f = o.UI.frame
    fn(o)
  end, globals)
end

local function rowsOf(f)
  local out = {}
  for _, r in ipairs(f.list.rows) do
    if rawget(r, "line") and r.shown ~= false then out[#out + 1] = r end
  end
  return out
end

local function hoverAll(f)
  for _, r in ipairs(rowsOf(f)) do
    if r.scripts.OnEnter then r.scripts.OnEnter(r) end
  end
end

local function joined(list) return table.concat(list, "\n") end

local function show(o, tab, range, who)
  o.UI.state.tab, o.UI.state.range, o.UI.state.who = tab, range, who
  o.UI.state.sessionID, o.UI.state.at = nil, nil
  o.UI.Refresh()
end

-- The data behind each tab's runs (here and in "every language draws" below).
local function logData(o)
  local d, sid, t = o.d, o.s.id, o.w.api.time()
  d.mobs = { [116] = { name = "Defias Pillager", n = 3 } }
  d.sessionDay = { [77] = "20261201:Mainy-Realm" }
  local function add(ev) ev.sid = sid; ev.t = ev.t or t; d.events[#d.events + 1] = ev end
  -- a pickup with a zone and a mob, one folded long ago, one with no pickup, one guessed
  add({ d = 40, cat = "vendor", ch = "vendor", item = 765, n = 2, o = "mob", s = sid, c = "Mainy-Realm", m = 116, z = 1448 })
  add({ d = 41, cat = "vendor", ch = "vendor", item = 765, n = 2, o = "herbing", s = 77, c = "Mainy-Realm" })
  add({ d = 42, cat = "vendor", ch = "vendor", item = 765, n = 2, o = "herbing" })
  add({ d = 43, cat = "vendor", ch = "vendor", item = 765, n = 2, o = "herbing", est = true, s = sid, c = "Mainy-Realm" })
  add({ d = 44, cat = "ah", ch = "ah", item = 2589, n = 3, o = "mob", cost = 10, profit = 34, s = sid, c = "Mainy-Realm" })
  add({ d = 45, cat = "ah", ch = "ah", nm = "Linen Cloth", n = 3 })
  -- spent: with an item, with a channel, with neither
  add({ d = -50, cat = "vendorbuy", ch = "vendor", item = 2589, n = 4 })
  add({ d = -51, cat = "repair", ch = "Flightmaster" })
  add({ d = -52, cat = "postage", ch = "-" })
  -- looted coin (with a count), a quest reward, a commission, every kind of income
  add({ d = 60, cat = "loot", ch = "coin", coins = 3, o = "mob", t = t - 100 })
  add({ d = 61, cat = "loot", ch = "coin", t = t - 101 })
  add({ d = 62, cat = "quest", ch = "reward", o = "quest" })
  add({ d = 63, cat = "quest", ch = "reward" })
  add({ d = 64, cat = "craftorder", ch = "commission" })
  for _, cat in ipairs({ "mail", "trade", "other", "token", "craftorder", "ahbuy", "ahdeposit" }) do
    add({ d = 70, cat = cat, ch = cat, t = t - 200 })
    add({ d = 71, cat = cat, ch = cat, o = "mining", t = t - 201 })
  end
  -- transfers, and an entry moved by the player
  add({ d = 90, cat = "transfer", ch = "warband" })
  add({ d = -90, cat = "transfer", ch = "guild" })
  add({ d = 91, cat = "transfer", ch = "other" })
  add({ d = 92, cat = "transfer" })
  add({ d = 93, cat = "loot", ch = "coin", o = "mining", est = true, fx = { o = "mob", cat = "loot", ch = "coin" } })
  add({ d = 94, cat = "mail", ch = "mail", fx = { o = "mining", cat = "mail", ch = "mail" } })
  -- more than a page
  for i = 1, 205 do add({ d = i, cat = "loot", ch = "coin", o = "mob", t = t - 1000 - i }) end
end

test("marked: the Log tab, its hovers and its chooser", function()
  tabWorld(logData, function(o)
    local UI, f, tip = o.UI, o.f, o.tip
    local seen = { set = {} }
    for _, who in ipairs({ "me", "all" }) do
      for _, range in ipairs({ "session", "today", "week", "all" }) do
        show(o, "log", range, who)
        harvest(seen)
        hoverAll(f)
      end
    end
    show(o, "log", "all", "all")
    -- the chooser, on a row of each kind
    local opened = 0
    for _, r in ipairs(rowsOf(f)) do
      if r.line.click and opened < 40 and not r.line.text:find("Show", 1, true) then
        r.scripts.OnMouseUp(r)
        harvest(seen)
        opened = opened + 1
      end
    end
    truthy(opened > 10, "choosers opened: " .. opened)
    local all = joined(tip.lines)
    truthy(all:find("«, from Defias Pillager»", 1, true), all)
    truthy(all:find("Picked up in", 1, true) and all:find("«Coffer guessed this activity from the item's type»", 1, true), all)
    truthy(all:find("«Click to file it elsewhere.»", 1, true), all)
    local text = joined(seen)
    truthy(text:find("«Looted coin»", 1, true), text)
    truthy(text:find("(Coffer's)", 1, true), text)
    truthy(text:find("«Show 200 more»", 1, true), text)
    marked.check(seen, TAB_ALLOW)
    marked.check(tip.lines, TAB_ALLOW)
  end)
end)

local function salesData(o)
  local d, s, w = o.d, o.s, o.w
  local rec = { t = s.start + 60, d = 950, cat = "ah", ch = "ah", item = 765, n = 12, o = "herbing" }
  w.ns.Sessions.Record(d, s, { rec })
  -- 10 of the 12 are dated; five have a known cost, estimated, a price range over several sales
  w.ns.Sales.Add(d, s, { { t = s.start + 60, i = 765, n = 5, d = 500, k = 100, kn = 5, kd = 500, e = true },
                         { t = s.start + 70, i = 765, n = 5, d = 450 } })
  -- an item with more dated sales than a page, one sold at a single price, one unknown
  for i = 1, 55 do
    w.ns.Sales.Add(d, s, { { t = s.start + 100 + i, i = 2589, n = 1, d = 30 + i % 3, k = 5, kn = 1, kd = 30 } })
  end
  w.ns.Sessions.Record(d, s, { { t = s.start + 80, d = 1700, cat = "ah", ch = "ah", item = 2589, n = 55, o = "mob" } })
  w.ns.Sales.Add(d, s, { { t = s.start + 90, i = 4313, n = 1, d = 70 } })
  w.ns.Sessions.Record(d, s, { { t = s.start + 90, d = 70, cat = "ah", ch = "ah", item = 4313, n = 1, o = "crafted" } })
  w.ns.Sessions.Record(d, s, { { t = s.start + 90, d = 95, cat = "ah", ch = "ah", n = 2, o = "unknown" } })
  w.ns.Sales.Add(d, s, { { t = s.start + 95, i = 0, nm = "Ruined Pelt", n = 2, d = 95 } })
end

test("marked: the AH Sales tab, its hovers and an open item", function()
  tabWorld(salesData, function(o)
    local UI, f, tip = o.UI, o.f, o.tip
    local seen = { set = {} }
    for _, sort in ipairs({ false, "date" }) do
      o.d.ui = o.d.ui or {}
      o.d.ui.salesSort = sort or nil
      show(o, "sales", "all", "all")
      UI.state.expanded = {}
      for _, item in ipairs({ 765, 2589, 4313, 0 }) do UI.state.expanded["sale:" .. item] = true end
      UI.Refresh()
      harvest(seen)
      hoverAll(f)
    end
    local text = joined(seen)
    truthy(text:find("«sold {n}»", 1, true) or text:find("«sold 12»", 1, true), text)
    truthy(text:find("«Show 50 more»", 1, true), text)
    truthy(text:find("earlier units sold, no dates»", 1, true), text)
    truthy(text:find("«profit ~", 1, true), text)
    truthy(joined(tip.lines):find("«Click to see each sale.»", 1, true))
    truthy(joined(tip.lines):find("whose cost Coffer knows.»", 1, true), joined(tip.lines))
    marked.check(seen, TAB_ALLOW)
    marked.check(tip.lines, TAB_ALLOW)
  end)
end)

local function wealthData(o)
  local ns, d, s = o.ns, o.d, o.s
  ns.Sessions.Record(d, s, { { t = s.start + 60, d = 800, cat = "loot", ch = "coin", o = "mining" } })
  d.chars["Bob-Realm"] = { lastMoney = 3000 }
  local b = ns.Sessions.Begin(d, "Bob-Realm", s.start - 2 * 86400, true)
  ns.Sessions.Record(d, b, { { t = b.start + 60, d = 200, cat = "loot", ch = "coin", o = "mining" } })
  ns.Sessions.Touch(b, b.start + 3600)
  -- weeks back, so the longer ranges draw weekly bars
  local c = ns.Sessions.Begin(d, "Bob-Realm", s.start - 40 * 86400, true)
  ns.Sessions.Record(d, c, { { t = c.start + 60, d = 150, cat = "loot", ch = "coin", o = "mining" } })
  ns.Sessions.Touch(c, c.start + 600)
  ns.Wealth.Reading(d, 20000, s.start)
end

test("marked: the Wealth tab, its bars and their hovers", function()
  tabWorld(wealthData, function(o)
    local UI, f, tip = o.UI, o.f, o.tip
    local seen = { set = {} }
    local bars = 0
    for _, who in ipairs({ "me", "all" }) do
      for _, range in ipairs({ "session", "today", "week", "all" }) do
        show(o, "wealth", range, who)
        harvest(seen)
        if f.sub and f.sub.GetText then seen[#seen + 1] = f.sub:GetText() end
        for _, b in ipairs(f.panels.wealth.bars or {}) do
          if b:IsShown() then b.scripts.OnEnter(b); bars = bars + 1 end
        end
      end
    end
    truthy(bars > 8, "bars hovered: " .. bars)
    local all = joined(tip.lines)
    truthy(all:find("«Total ", 1, true), all)
    truthy(all:find("«Warband bank ", 1, true), all)
    local text = joined(seen)
    truthy(text:find("«Now ", 1, true) and text:find("this period»", 1, true), text)
    truthy(text:find("«warband ", 1, true), text)
    marked.check(seen, TAB_ALLOW)
    marked.check(tip.lines, TAB_ALLOW)
    -- the dates read through the lookup too
  end)
end)

local function recordsData(o)
  local ns, d, s = o.ns, o.d, o.s
  ns.Sessions.Record(d, s, { { t = s.start + 60, d = 800, cat = "loot", ch = "coin", o = "mining" } })
  d.chars["Bob-Realm"] = { lastMoney = 3000 }
  local b = ns.Sessions.Begin(d, "Bob-Realm", s.start - 2 * 86400, true)
  ns.Sessions.Record(d, b, { { t = b.start + 60, d = 200, cat = "loot", ch = "coin", o = "mining" } })
  ns.Sessions.Touch(b, b.start + 3600)
  for m = 5, 40, 5 do ns.Sessions.Touch(s, s.start + m * 60, false) end
  s.name = "Silk run"
  ns.Sales.Add(d, s, { { t = s.start + 120, i = 765, n = 10, d = 950 } })
  d.chars["Carl-Realm"] = { lastMoney = 0 }
  local c = ns.Sessions.Begin(d, "Carl-Realm", s.start - 100 * 86400, true)
  ns.Sessions.Record(d, c, { { t = c.start + 60, d = 700, cat = "loot", ch = "coin", o = "mining" } })
  for m = 5, 30, 5 do ns.Sessions.Touch(c, c.start + m * 60, false) end
  ns.Sessions.Begin(d, "Carl-Realm", s.start - 99 * 86400, true)
  ns.Sessions.Compact(d, s.start)
end

test("marked: the Records tab and its hovers", function()
  tabWorld(recordsData, function(o)
    local f, tip = o.f, o.tip
    local seen = { set = {} }
    for _, who in ipairs({ "all", "me" }) do
      show(o, "records", "session", who)
      harvest(seen)
      hoverAll(f)
    end
    show(o, "records", "session", "all")
    local text = joined(seen)
    truthy(text:find("«Best session»", 1, true), text)
    truthy(text:find("«Profitable weeks»", 1, true), text)
    truthy(text:find("current", 1, true) and text:find("«current {n}»", 1, true) or text:find("«current ", 1, true), text)
    local all = joined(tip.lines)
    truthy(all:find("«Click to open the session.»", 1, true) or all:find("«Its session is in the daily totals now.»", 1, true), all)
    truthy(all:find("«Weeks start on ", 1, true), all)
    marked.check(seen, TAB_ALLOW)
    marked.check(tip.lines, TAB_ALLOW)
  end)
end)

-- Bob after 18 herb nodes in Wailing Caverns, with an alt that farmed in Felwood. locale, when
-- given, is his game's language.
local function bobFarms(locale)
  local bob = new_world({ name = "Bob", locale = locale })
  if locale then bob.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end } end
  bob:login()
  bob.instance = { name = "Wailing Caverns", type = "party", id = 43 }
  for i = 1, 18 do
    if i > 1 then bob:wait(120) end
    bob:fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
    bob:wait(0.3)
    bob.loot = { { id = 765, n = 3, guid = "GameObject-0-1-2-3-4-5" } }
    bob:fire("LOOT_READY", false)
    bob:fire("LOOT_OPENED", false)
    bob:wait(0.2)
    bob:add(765, 3)
    bob:fire("LOOT_CLOSED")
  end
  bob.instance = nil
  local d = bob:db()
  local day = bob.ns.DayKey(bob.api.time())
  d.farm["Bobalt-Realm"] = { [day] = { herbing = { [1448] = { 3000, 500 } } } }
  d.chars["Bobalt-Realm"] = { class = "MAGE", level = 40 }
  return bob
end

-- Bob's update, as it reaches Mainy.
local function bobArrives(o, ago)
  local w = o.w
  local bob = bobFarms()
  local d = bob:db()
  local now = w.api.time()
  local p = w.ns.Share.Decode(w.ns.Share.Encode(bob.ns.Share.Payload(d, now, bob:key())))
  w.ns.Share.Apply(w:db(), "AbCdEfGh12", "Bob", p, now - (ago or 3 * 86400))
  return p
end

local function boardData(o)
  local w, d = o.w, o.d
  local peerData = bobArrives(o, 3 * 86400)
  -- a second peer heard yesterday, and an own character that farmed under 30 minutes
  w.ns.Share.Apply(d, "ZyXwVuTs98", "Bob", peerData, w.api.time() - 86400)
  d.chars["Altie-Realm"] = { class = "MAGE", level = 10 }
  local day = w.ns.DayKey(w.api.time())
  d.farm["Altie-Realm"] = { [day] = { herbing = { [1448] = { 300, 60 } } } }
  d.farm[o.w:key()] = { [day] = { herbing = { [1448] = { 30000, 3600 } } } }  -- an hour: ranked, "(you)"
  w.ns.Comm.Extra = function()
    local p = d.peers.AbCdEfGh12
    return {
      { id = "Echo000001", name = "Me", heard = w.api.time(), chars = p.chars, names = p.names, mark = "echo" },
      { id = "Test000001", name = "Zed", heard = w.api.time(), chars = p.chars, names = p.names, mark = "test" },
    }
  end
end

test("marked: the Board tab, its hovers, menus and every sharing line", function()
  tabWorld(boardData, function(o)
    local UI, f, tip, ns, d = o.UI, o.f, o.tip, o.ns, o.d
    local seen = { set = {} }
    local Comm = ns.Comm
    d.ui = d.ui or {}
    d.ui.boardActivity = "herbing" -- other players are not in All farming
    local configs = {
      { can = false },
      { can = true, sharing = false },
      { can = true, sharing = true, routes = {} },
      { can = true, sharing = true, routes = { guild = true } },
      { can = true, sharing = true, routes = { friends = true } },
      { can = true, sharing = true, routes = { bnet = true } },
      { can = true, sharing = true, routes = { guild = true, friends = true } },
      { can = true, sharing = true, routes = { guild = true, friends = true, bnet = true } },
    }
    local was = { Comm.CanShare, Comm.Sharing, Comm.Route }
    for _, c in ipairs(configs) do
      Comm.CanShare = function() return c.can end
      Comm.Sharing = function() return c.sharing end
      Comm.Route = function(kind) return c.routes and c.routes[kind] end
      show(o, "board", "all", "all")
      harvest(seen)
      hoverAll(f)
    end
    Comm.CanShare, Comm.Sharing, Comm.Route = was[1], was[2], was[3]
    -- the activity picker and its menu, on each activity
    show(o, "board", "all", "all")
    for _, r in ipairs(rowsOf(f)) do
      if r.line.click and r.line.text:find("«Activity:", 1, true) then r.scripts.OnMouseUp(r); harvest(seen) end
    end
    -- the menu on another player's line, then every other activity (some have nobody on the board)
    for _, r in ipairs(rowsOf(f)) do
      if r.line.menu and r.line.text:find("Bob", 1, true) then r.scripts.OnMouseUp(r, "RightButton"); harvest(seen) end
    end
    for _, key in ipairs({ "all", "mining", "skinning", "fishing", "mob" }) do
      d.ui = d.ui or {}
      d.ui.boardActivity = key
      show(o, "board", "all", "all")
      harvest(seen)
      hoverAll(f)
    end
    local text = joined(seen)
    for _, want in ipairs({ "«alt of Bob»", "«alt of «Me (echo)»»", "«Me (echo)»", "«under 30 min»", "«lvl 60»",
                            "«(test)»", "«(you)»", "«3 days ago»", "«1 day ago»" }) do
      truthy(text:find(want, 1, true), "board shows " .. want .. " in " .. text)
    end
    local all = joined(tip.lines)
    truthy(all:find("«Last heard ", 1, true), all)
    marked.check(seen, TAB_ALLOW)
    marked.check(tip.lines, TAB_ALLOW)
  end)
end)

test("marked: the empty states draw marked", function()
  tabWorld(nil, function(o)
    local UI = o.UI
    local want = {
      { "summary", "«Nothing earned yet.»" }, { "summary", "«Nothing spent.»" }, { "history", "«No sessions yet.»" },
    }
    for _, w in ipairs(want) do
      UI.state.who = "all"
      -- a world with no past runs: the current session holds nothing yet
      for id in pairs(o.d.sessions) do o.d.sessions[id] = nil end
      UI.state.tab, UI.state.range, UI.state.sessionID, UI.state.at = w[1], "all", nil, nil
      UI.Refresh()
      truthy(S.texts():find(w[2], 1, true), w[1] .. " shows " .. w[2] .. " in " .. S.texts())
    end
    for _, w in ipairs({ { "log", "«No gold changes in this range.»" }, { "sales", "«No auction sales yet.»" },
                         { "wealth", "«No gold history yet.»" },
                         { "board", "«No one on the board yet." } }) do
      show(o, w[1], "all", "all")
      truthy(S.texts():find(w[2], 1, true), w[1] .. " shows " .. w[2])
    end
  end, { money = 0 })
end)

-- The settings page: built with the mark on, in a world like test_options' pageWorld (legacy
-- registration, check buttons with a Text, a legacy panel that shows itself).
local SETTINGS_ALLOW = { "Mainy-Realm", "Old-Realm" }

-- With locale the game is in that language and the mark stays off.
local function settingsWorld(extra, fn, locale)
  extra = extra or {}
  local keys = { "Settings", "InterfaceOptions_AddCategory", "InterfaceOptionsFrame_OpenToCategory",
                 "InCombatLockdown", "LARGE_NUMBER_SEPARATOR", "CofferOptionsPanel", "GetAddOnMetadata" }
  local saved = {}
  for _, k in ipairs(keys) do saved[k] = _G[k]; _G[k] = extra[k] end
  _G.InterfaceOptions_AddCategory = function() end
  _G.InterfaceOptionsFrame_OpenToCategory = function() end
  _G.GetAddOnMetadata = function() return "1.0.0" end
  local base = S.GLOBALS.CreateFrame
  local globals = { LibStub = function(name)
    if name == "LibDataBroker-1.1" then return { NewDataObject = function(_, _, obj) return obj end } end
    return { Register = function() end, Hide = function() end, Show = function() end }
  end }
  for k, v in pairs(extra) do globals[k] = v end
  globals.CreateFrame = function(kind, name, parent, template)
    local f = base(kind, name)
    f.ckind, f.template = kind, template
    if template == "UICheckButtonTemplate" then
      f.Text = f:CreateFontString()
      f.SetChecked = function(self, v) self.checked = v end
      f.GetChecked = function(self) return self.checked end
    elseif kind == "DropdownButton" then
      f.SetupMenu = function(self, gen) self.menuFn = gen end
    end
    return f
  end
  S.withFrameApi(function()
    local w = new_world({ locale = locale })
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/Chars.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    load_addon(w.ns, "Coffer/Options.lua")
    w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    w:login()
    w:db().minimap = w:db().minimap or {}
    w.ns.UI.SetupMinimap()
    w:db().chars["Old-Realm"] = {}
    w:db().sessions.old1 = { char = "Old-Realm", startLabel = "x" }
    if not locale then marked.on(w.ns) end
    fn(w)
  end, globals)
  for _, k in ipairs(keys) do _G[k] = saved[k] end
end

local function radioTexts(O)
  local out = {}
  local root = { CreateRadio = function(_, text) out[#out + 1] = text end }
  O.dropdown.menuFn(O.dropdown, root)
  return out
end

test("marked: the settings page", function()
  local xml = { GetTemplateInfo = function(n) if n == "WowStyle1DropdownTemplate" then return {} end end }
  settingsWorld({ C_XMLUtil = xml, LARGE_NUMBER_SEPARATOR = "," }, function(w)
    local O, Comm = w.ns.Options, w.ns.Comm
    local seen = {}
    local function add(list) for _, t in ipairs(list) do seen[#seen + 1] = t end end
    local was = { Comm.CanShare, Comm.Sharing, Comm.Route, w.ns.Share.HiddenCount }
    O.panel:Show()
    for _, c in ipairs({ { can = false, n = 0 }, { can = true, n = 3 } }) do
      Comm.CanShare = function() return c.can end
      Comm.Sharing = function() return true end
      Comm.Route = function() return true end
      w.ns.Share.HiddenCount = function() return c.n end
      O.RefreshPanel()
      add({ S.texts() })
    end
    Comm.CanShare, Comm.Sharing, Comm.Route, w.ns.Share.HiddenCount = was[1], was[2], was[3], was[4]
    local text = S.texts()
    for _, want in ipairs({ "«Coffer 1.0.0»", "«Show minimap button»", "«Thousands separator»",
                            "«Use a 12-hour clock (9:05 PM)»", "«Show realm time instead of this computer's»",
                            "«Share my farming rates on the leaderboard»", "«With my guild»", "«With my friends»",
                            "«With my Battle.net friends»", "«Hidden players: 3»", "«Hidden players: 0»",
                            "«Show them again»", "«Reset window size and position»", "«Characters»",
                            "«Delete»", "«Mainy-Realm (logged in)»", "«Trial and Veteran accounts can't send",
                            "«Sends your characters' class" }) do
      truthy(text:find(want, 1, true) or (seen[1] .. seen[2]):find(want, 1, true), "page shows " .. want)
    end
    local radios = radioTexts(O)
    eq(#radios, 6)
    eq(radios[1], "«Game's own (12,345g)»")
    eq(radios[3], "«Comma (12,345g)»")
    add(radios)
    add({ S.texts() })
    marked.check(seen, SETTINGS_ALLOW)
  end)
  -- the stepping button shows the entry's text
  settingsWorld({}, function(w)
    local O = w.ns.Options
    O.panel:Show()
    eq(O.dropdown.text, "«Game's own (12345g)»")
    O.dropdown.scripts.OnClick(O.dropdown)
    eq(O.dropdown.text, "«None (12345g)»")
    marked.check({ S.texts(), O.dropdown.text }, SETTINGS_ALLOW)
  end)
end)

test("marked: the reset popup", function()
  local dialogs = {}
  settingsWorld({ StaticPopupDialogs = dialogs, StaticPopup_Show = function() end }, function(w)
    local O = w.ns.Options
    O.panel:Show()
    O.ConfirmDelete("Old-Realm")
    local dlg = dialogs.COFFER_DELETE_CHARACTER
    eq({ dlg.button1, dlg.button2 }, { "«Delete»", "«Cancel»" })
    truthy(dlg.text:find("%%s"), "names the character")
    truthy(dlg.text:sub(1, 3) == "«D", dlg.text)
    marked.check({ dlg.text, dlg.button1, dlg.button2 }, SETTINGS_ALLOW)
  end)
end)

-- Chat: what each slash command and chat line says, captured as it is said. The probe, the board test
-- commands and their lines stay English (they are not looked up), so they are not part of this run.
local CHAT_ALLOW = { "Mainy-Realm", "Mainy", "Twinky-Realm", "Twinky", "Realm", "Nobody", "Argent Dawn", "Foo",
                     "A buyer has been found for your auction of", "Silverleaf", "Bloodpike" }

-- With locale the game is in that language, the mark stays off, and what the login says is kept too.
local function chatWorld(locale)
  local w = new_world({ money = 1000, locale = locale })
  local said = {}
  if locale then w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end } end
  w:login()
  load_addon(w.ns, "Coffer/Query.lua")
  load_addon(w.ns, "Coffer/UI.lua")
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }
  if not locale then marked.on(w.ns) end
  return w, said
end

test("marked: chat", function()
  local w, said = chatWorld()
  local E, realUI = w.ns.Events, w.ns.UI
  for _, cmd in ipairs({ "help", "bogus", "alt add twinky", "alt add", "alt remove Twinky", "alt remove",
                         "alt remove Nobody", "alt add Foo-Argent Dawn", "alt list", "reset", "reset ui",
                         "minimap", "bug", "settings", "lang deDE", "lang", "lang xxXX" }) do
    E.Slash(cmd)
  end
  w:db().settings.langNote = nil
  w.ns.Locale.Use("deDE")
  E.LangNote()
  w.ns.Locale.Use(nil)
  -- the minimap button: shown, hidden, and a client without one
  w.ns.UI = { ToggleMinimapButton = function() return true end }
  E.Slash("minimap")
  w.ns.UI = { ToggleMinimapButton = function() return false end }
  E.Slash("minimap")
  -- no alts at all
  for k in pairs(w:db().alts) do w:db().alts[k] = nil end
  E.Slash("alt list")
  local text = table.concat(said, "\n")
  for _, want in ipairs({ "«Coffer: Twinky-Realm added to your alts.»", "«Coffer: Twinky-Realm removed from your alts.»",
                          "«Coffer: Nobody is not on your alt list.»", "«Coffer: window size and position reset.»",
                          "«Coffer: the minimap button is not available.»", "«Coffer: minimap button shown.»",
                          "«Coffer: minimap button hidden.»", "«Coffer: settings aren't available on this client.»",
                          "«Coffer: to report a problem, install or update Snag. It makes a report to paste at bugs.chrissiena.com.»",
                          "«Coffer: 0 alt(s): «none»»",
                          "«Coffer: text language set to deDE. Type /reload to see it.»",
                          "«Coffer: text language back to the game's own. Type /reload to see it.»",
                          "«Coffer: unknown language code xxXX. Codes: deDE, enGB, enUS, esES, esMX, frFR, itIT, koKR, ptBR, ruRU, zhCN, zhTW.»",
                          "«|cffffd100Coffer|r was written in English, and its translations are new. If any wording reads wrong, please report it with the window's «Report a problem» button or /coffer bug.»" }) do
    truthy(text:find(want, 1, true), "chat says " .. want .. " in " .. text)
  end
  truthy(text:find("«Coffer: usage {cmd}", 1, true) == nil, "no blank left unfilled")
  truthy(text:find("{", 1, true) == nil, "no blank left unfilled in " .. text)
  -- every help line but the board's three test lines is looked up
  local help = 0
  for _, line in ipairs(said) do
    if line:find("^  «/coffer") or line:find("commands:", 1, true) then
      if not line:find("/coffer board ", 1, true) then
        help = help + 1
        truthy(line:find("«", 1, true), "help line is marked: " .. line)
      end
    end
  end
  eq(help, 33)  -- eleven lines, shown by help, bogus and reset
  -- the probe's on and off lines are looked up; its own lines and its zone fallback stay English
  w.ns.UI = realUI
  local from = #said
  E.Slash("probe")
  E.Slash("probe")
  eq({ said[from + 1], said[#said] }, { "«Coffer probe: on»", "«Coffer probe: off»" })
  E.Slash("probe quiet")
  eq(said[#said], "«Coffer probe: on, saved but not shown in chat»")
  E.Slash("probe quiet")
  E.Slash("probe")
  w:db().probe = {}
  E.Slash("probe")
  E.ProbeClock("mining", 5, "x", 99999)
  local last = w:db().probe[#w:db().probe]
  truthy(last:find("zone 99999 Unknown zone ", 1, true), last)
  truthy(not last:find("«", 1, true), last)
  E.Slash("probe")
  -- everything said, but the board's test lines and the probe's own lines (both stay English)
  local checked = {}
  for i, line in ipairs(said) do
    if i <= from and not line:find("/coffer board ", 1, true) then checked[#checked + 1] = line end
  end
  marked.check(checked, CHAT_ALLOW)
  -- the settings page's own chat lines
  settingsWorld({ InCombatLockdown = function() return true end }, function(sw)
    local lines = {}
    sw.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) lines[#lines + 1] = m end }
    eq(sw.ns.Options.Open(), false)
    sw.ns.Options.mode = nil
    _G.InCombatLockdown = function() return false end
    eq(sw.ns.Options.Open(), false)
    eq(lines, { "«Coffer: settings can't open in combat.»", "«Coffer: settings aren't available on this client.»" })
    marked.check(lines, CHAT_ALLOW)
  end)
end)

local SOLD = "A buyer has been found for your auction of %s."

-- Silverleaf listed at two prices and Bloodpike at one, then both sold: the two system lines with the
-- listed price added, each in its own slot (a line the filter gave back as nil leaves its slot empty).
local SOLD_NAMES = { "Silverleaf", "Bloodpike" }
local function soldLines(w)
  w.api.ERR_AUCTION_SOLD_S = SOLD
  w:add(765, 10)
  w:add(13057, 1)
  w:fire("AUCTION_HOUSE_SHOW")
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 4200)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  w.hooks.PostCommodity({ id = 765 }, 1, 10, 3800)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 2)
  w.hooks.PostItem({ id = 13057 }, 1, 1, 50000, 123456)
  w:fire("AUCTION_HOUSE_AUCTION_CREATED", 3)
  w:fire("AUCTION_HOUSE_CLOSED")
  local out = {}
  for i, name in ipairs(SOLD_NAMES) do
    local _, msg = w.ns.Events.SystemFilter(nil, "CHAT_MSG_SYSTEM", SOLD:format(name))
    out[i] = msg
  end
  return out
end

test("marked: the auction-sold line", function()
  local w = chatWorld()
  local out = soldLines(w)
  eq(out[1], SOLD:format("Silverleaf") .. " «(listed at «38s to 42s» each)»")
  eq(out[2], SOLD:format("Bloodpike") .. " «(listed at 12g 34s 56c)»")
  marked.check(out, CHAT_ALLOW)
end)

-- ---------------------------------------------------------------------------------------------
-- Every language drawn: for each code Coffer reads, a game in that language draws its real rows (no
-- mark) on the same screens as the marked runs: every tab and range with the hovers, the settings
-- page, the reset popup, the chat lines and /coffer help. Nothing may error, and every text shown
-- must be whole UTF-8: a byte cut through a Chinese or Korean letter would break it.

-- True when s is whole UTF-8: no stray continuation byte, no cut letter, no overlong or surrogate form.
local function utf8ok(s)
  local i, n = 1, #s
  while i <= n do
    local c = s:byte(i)
    local len, lo, hi = 1, 0x80, 0xBF
    if c >= 0xC2 and c <= 0xDF then len = 2
    elseif c >= 0xE0 and c <= 0xEF then
      len = 3
      if c == 0xE0 then lo = 0xA0 elseif c == 0xED then hi = 0x9F end
    elseif c >= 0xF0 and c <= 0xF4 then
      len = 4
      if c == 0xF0 then lo = 0x90 elseif c == 0xF4 then hi = 0x8F end
    elseif c >= 0x80 then
      return false
    end
    for k = 1, len - 1 do
      local b = s:byte(i + k)
      if not b or b < (k == 1 and lo or 0x80) or b > (k == 1 and hi or 0xBF) then return false end
    end
    i = i + len
  end
  return true
end

test("utf8: the check passes whole letters and catches cut ones", function()
  truthy(utf8ok("Gagné · Заработано · 수입 · 收入 · |cffffd100Coffer|r"))
  truthy(not utf8ok(("收入"):sub(1, 4)), "a letter cut in half")
  truthy(not utf8ok(("Заработано"):sub(1, 3)), "a Cyrillic letter cut")
  truthy(not utf8ok("\128abc"), "a stray continuation byte")
  truthy(not utf8ok("\192\175"), "an overlong slash")
end)

local LANG_CODES = {}
for code in pairs(load_addon({}, "Coffer/Locale.lua").Locale.COLUMNS) do LANG_CODES[#LANG_CODES + 1] = code end
table.sort(LANG_CODES)

local RANGES = { "session", "today", "week", "all" }

-- Every text the screens show in language `code`, in one list.
local function drawAll(code)
  local texts = {}
  local function keep(list) for _, t in ipairs(list) do texts[#texts + 1] = t end end
  local function inUse(ns) eq(ns.Locale.Code(), code, "the column in use") end

  -- the window: Summary and History on every range for both pickers, an open session and dates
  -- opened from Records, the hovers, the line under the cards and the minimap button
  openMarked(function(o)
    inUse(o.ns)
    local UI, f, tip = o.UI, o.f, o.tip
    local seen = { set = {} }
    for _, who in ipairs({ "me", "all" }) do
      UI.state.who = who
      for _, tab in ipairs({ "summary", "history" }) do
        for _, range in ipairs(RANGES) do
          UI.state.tab, UI.state.range, UI.state.sessionID, UI.state.at = tab, range, nil, nil
          expandAll(UI)
          UI.Refresh()
          harvest(seen)
          hoverRows(f)
        end
      end
    end
    local past
    for id in pairs(o.d.sessions) do if not past or id < past then past = id end end
    o.d.sessions[past].name = "Herb loop"
    UI.state.who = "me"
    UI.OpenSession(past, "history")
    harvest(seen)
    hoverRows(f)
    UI.OpenDates("week", 1700000000, "Best week", "records")
    harvest(seen)
    f.cards.net.scripts.OnEnter(f.cards.net)
    keep(seen)
    keep(tip.lines)
    keep({ UI.Footer(fakeView("all")) })
    keep({ select(2, UI.Footer(fakeView("all"))) })
    keep({ UI.SubLine(fakeView("all")) })
    local made = {}
    local libs = {
      ["LibDataBroker-1.1"] = { NewDataObject = function(_, name, obj) made[name] = obj; return obj end },
      ["LibDBIcon-1.0"] = { Register = function() end, Hide = function() end, Show = function() end },
    }
    local old = _G.LibStub
    _G.LibStub = function(name) return libs[name] end
    local ok, err = pcall(function()
      UI.SetupMinimap()
      tip.lines = {}
      made.Coffer.OnTooltipShow(tip)
      keep(tip.lines)
    end)
    _G.LibStub = old
    if not ok then error(err, 0) end
  end, nil, false, code)

  -- the other tabs, each on its own data, every range and picker, with what each one opens
  local tabs = { { "log", logData }, { "sales", salesData }, { "wealth", wealthData }, { "records", recordsData },
                 { "board", boardData } }
  for _, t in ipairs(tabs) do
    tabWorld(t[2], function(o)
      inUse(o.ns)
      local UI, f = o.UI, o.f
      local seen = { set = {} }
      local function each()
        for _, who in ipairs({ "me", "all" }) do
          for _, range in ipairs(RANGES) do
            show(o, t[1], range, who)
            if t[1] == "sales" then
              UI.state.expanded = {}
              for _, item in ipairs({ 765, 2589, 4313, 0 }) do UI.state.expanded["sale:" .. item] = true end
              UI.Refresh()
            end
            harvest(seen)
            hoverAll(f)
            if t[1] == "wealth" then
              if f.sub and f.sub.GetText then seen[#seen + 1] = f.sub:GetText() end
              for _, b in ipairs(f.panels.wealth.bars or {}) do
                if b:IsShown() then b.scripts.OnEnter(b) end
              end
            end
          end
        end
      end
      if t[1] == "sales" then
        for _, sort in ipairs({ false, "date" }) do
          o.d.ui = o.d.ui or {}
          o.d.ui.salesSort = sort or nil
          each()
        end
      elseif t[1] == "board" then
        local Comm = o.ns.Comm
        local was = { Comm.CanShare, Comm.Sharing, Comm.Route }
        for _, c in ipairs({ { can = false }, { can = true, sharing = false }, { can = true, sharing = true, routes = {} },
                             { can = true, sharing = true, routes = { guild = true } },
                             { can = true, sharing = true, routes = { friends = true } },
                             { can = true, sharing = true, routes = { guild = true, friends = true, bnet = true } } }) do
          Comm.CanShare = function() return c.can end
          Comm.Sharing = function() return c.sharing end
          Comm.Route = function(kind) return c.routes and c.routes[kind] end
          show(o, "board", "all", "all")
          harvest(seen)
          hoverAll(f)
        end
        Comm.CanShare, Comm.Sharing, Comm.Route = was[1], was[2], was[3]
        -- the activity picker and a player's menu, then every activity
        show(o, "board", "all", "all")
        for _, r in ipairs(rowsOf(f)) do
          if r.line.click and not r.line.menu then r.scripts.OnMouseUp(r); harvest(seen) end
        end
        for _, r in ipairs(rowsOf(f)) do
          if r.line.menu and r.line.text:find("Bob", 1, true) then r.scripts.OnMouseUp(r, "RightButton"); harvest(seen) end
        end
        for _, key in ipairs({ "all", "mining", "skinning", "fishing", "mob" }) do
          o.d.ui = o.d.ui or {}
          o.d.ui.boardActivity = key
          each()
        end
      else
        each()
      end
      if t[1] == "log" then
        -- the chooser, on every entry that has one (not the "show more" line)
        show(o, "log", "all", "all")
        local more = o.ns.L("Show {n} more", { n = 200 })
        local opened = 0
        for _, r in ipairs(rowsOf(f)) do
          if r.line.click and opened < 40 and r.line.text ~= more then
            r.scripts.OnMouseUp(r)
            harvest(seen)
            opened = opened + 1
          end
        end
        truthy(opened > 10, "choosers opened: " .. opened)
      end
      keep(seen)
      keep(o.tip.lines)
    end, { locale = code })
  end

  -- the settings page, both sharing states, the separator menu, the reset popup and its chat lines
  local xml = { GetTemplateInfo = function(n) if n == "WowStyle1DropdownTemplate" then return {} end end }
  local dialogs = {}
  settingsWorld({ C_XMLUtil = xml, LARGE_NUMBER_SEPARATOR = ",", StaticPopupDialogs = dialogs,
                  StaticPopup_Show = function() end }, function(w)
    inUse(w.ns)
    local O, Comm = w.ns.Options, w.ns.Comm
    local was = { Comm.CanShare, Comm.Sharing, Comm.Route, w.ns.Share.HiddenCount }
    O.panel:Show()
    for _, c in ipairs({ { can = false, n = 0 }, { can = true, n = 3 } }) do
      Comm.CanShare = function() return c.can end
      Comm.Sharing = function() return true end
      Comm.Route = function() return true end
      w.ns.Share.HiddenCount = function() return c.n end
      O.RefreshPanel()
      keep({ S.texts() })
    end
    Comm.CanShare, Comm.Sharing, Comm.Route, w.ns.Share.HiddenCount = was[1], was[2], was[3], was[4]
    local radios = radioTexts(O)
    eq(#radios, 6)
    keep(radios)
    O.ConfirmDelete("Old-Realm")
    local dlg = dialogs.COFFER_DELETE_CHARACTER
    keep({ dlg.text, dlg.button1, dlg.button2 })
    -- the game fills the popup's one %s with the name
    local ok, filled = pcall(string.format, dlg.text, "Old-Realm")
    truthy(ok and filled:find("Old-Realm", 1, true), "the popup names the character: " .. tostring(filled))
    keep({ filled })
  end, code)
  settingsWorld({}, function(w)
    local O = w.ns.Options
    O.panel:Show()
    keep({ O.dropdown.text })
    O.dropdown.scripts.OnClick(O.dropdown)
    keep({ S.texts(), O.dropdown.text })
  end, code)
  settingsWorld({ InCombatLockdown = function() return true end }, function(sw)
    local lines = {}
    sw.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) lines[#lines + 1] = m end }
    sw.ns.Options.Open()
    sw.ns.Options.mode = nil
    _G.InCombatLockdown = function() return false end
    sw.ns.Options.Open()
    eq(#lines, 2)
    keep(lines)
  end, code)

  -- chat: the login note, /coffer help and every command's answers, and the auction-sold lines
  local w, said = chatWorld(code)
  inUse(w.ns)
  local E = w.ns.Events
  for _, cmd in ipairs({ "help", "bogus", "alt add twinky", "alt add", "alt remove Twinky", "alt remove",
                         "alt remove Nobody", "alt add Foo-Argent Dawn", "alt list", "reset ui", "minimap", "bug",
                         "settings", "lang deDE", "lang", "lang xxXX", "probe", "probe" }) do
    E.Slash(cmd)
  end
  w:db().settings.langNote = nil
  E.LangNote()
  for k in pairs(w:db().alts) do w:db().alts[k] = nil end
  E.Slash("alt list")
  keep(said)
  -- The chat filter hides an error in the sale note and hands back no line, so each line is checked
  -- here: there, and longer than the game's own (Coffer's listed price was added).
  local sold = soldLines(chatWorld(code))
  for i, name in ipairs(SOLD_NAMES) do
    local line = sold[i]
    truthy(type(line) == "string" and #line > #SOLD:format(name), "the sold line for " .. name .. " has its note: " .. tostring(line))
  end
  keep(sold)
  return texts
end

for _, code in ipairs(LANG_CODES) do
  test("every language draws: " .. code, function()
    local texts = drawAll(code)
    truthy(#texts > 300, "the run drew text: " .. #texts)
    for _, text in ipairs(texts) do
      truthy(utf8ok(text), code .. " shows text that is not whole UTF-8: " .. text)
    end
  end)
end

-- With a language's real rows: every button along the top and every range tab is at least as wide as
-- its label plus padding, the run name's label stays clear of its box, and the window's narrowest
-- width holds both top rows (the ranges and the picker; Back, the name and Save name).
local function fitted(code)
  S.withFrameApi(function()
    local w = new_world({ money = 1000, locale = code })
    w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
    w:login()
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    eq(w.ns.Locale.Code(), code)
    local UI = w.ns.UI
    UI.Toggle()
    local f = UI.frame
    local function holds(b, pad, what)
      local need = b:GetTextWidth() + pad
      truthy(b:GetWidth() >= need, what .. " (" .. tostring(b:GetText()) .. ") is " .. b:GetWidth() .. " wide, needs " .. need)
    end
    for i, b in ipairs(f.tabs) do holds(b, 24, "range tab " .. i) end
    holds(f.back, 24, "Back")
    holds(f.saveName, 24, "Save name")
    holds(f.report, 12, "Report a problem")
    for _, who in ipairs({ "me", "all" }) do
      UI.state.who = who
      UI.Refresh()
      holds(f.who, 24, "the character picker")
    end
    local labelEnd = f.runLabel.anchor.x + f.runLabel:GetStringWidth() + 8
    truthy(f.runName.anchor.x >= labelEnd, "the name box starts at " .. f.runName.anchor.x .. ", its label ends at " .. labelEnd)
    local last = f.tabs[#f.tabs]
    local ranges = last.anchor.x + last:GetWidth() + 8 + f.who:GetWidth() + 14
    local named = f.runName.anchor.x + f.runName:GetWidth() + 8 + f.saveName:GetWidth() + 14
    local min = UI.MinWidth(f)
    truthy(min >= ranges, "the minimum " .. min .. " holds the ranges and the picker, " .. ranges)
    truthy(min >= named, "the minimum " .. min .. " holds Back, the name and Save name, " .. named)
    truthy(f:GetWidth() >= min, "the window " .. f:GetWidth() .. " is at least its minimum " .. min)
  end)
end

for _, code in ipairs({ "deDE", "ruRU" }) do
  test("width: in " .. code .. " every top button and range tab holds its label, and so does the window's minimum", function()
    fitted(code)
  end)
end

-- Sharing sends codes, not words: the payload built with German active is the same bytes as with no column.
test("sharing: the payload with deDE active is byte-identical to the English one", function()
  local bob = bobFarms("deDE")
  local ns, d, now, key = bob.ns, bob:db(), bob.api.time(), bob:key()
  eq(ns.Locale.Code(), "deDE")
  local de = ns.Share.Encode(ns.Share.Payload(d, now, key))
  ns.Locale.Use(nil)
  local en = ns.Share.Encode(ns.Share.Payload(d, now, key))
  ns.Locale.Use("deDE")
  eq(de, en)
  local p = ns.Share.Decode(en)
  truthy(p and p.chars and next(p.chars), "the payload carries the characters")
end)
