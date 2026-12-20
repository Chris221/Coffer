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
  "WoW Token", "Bloodpike", "Coarse Thread", "Wool Cloth", "Bolt of Woolen Cloth", "Red Woolen Boots",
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
                "mail", "other", "transmog", "barber", "reforge", "token", "craftorder" }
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
-- GameTooltip and the data the Earned hovers read: drops, a craft and a listing.
local function openMarked(fn, extra, markOn)
  local tip = marked.tooltip()
  local globals = { GameTooltip = tip }
  for k, v in pairs(extra or {}) do globals[k] = v end
  S.withFrameApi(function()
    local w = new_world({ money = 1000 })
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
      for _, tab in ipairs({ "earned", "spent", "history" }) do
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
    UI.state.tab = "spent"
    UI.Refresh()
    harvest(seen)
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

test("marked: hovers on the Earned tab", function()
  openMarked(function(o)
    local UI, f, tip = o.UI, o.f, o.tip
    UI.state.tab, UI.state.range, UI.state.who = "earned", "today", "me"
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
    local cost = find(function(l) return l.kind == "detail" and l.text:find("cost unknown", 1, true) end)
    truthy(cost, "a cost line with an unknown cost")
    marked.check({ cost.label:GetText() }, ALLOW)
    -- an activity row and a spending row
    tip.lines = {}
    hoverRows(f)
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
  truthy(en.report >= 110, "Report a problem is never narrower than today's 110")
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
