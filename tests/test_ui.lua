-- Pure parts of the window: labels, display lines, footer text, slash commands.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
load_addon(ns, "Coffer/Drops.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/UI.lua")
_G.Coffer_OnCompartmentClick = nil  -- defined by UI.lua for the game; not needed here
local L, UI = ns.Labels, ns.UI

local function view(earned, spent, extra)
  local v = { earned = earned or {}, spent = spent or {}, cashIn = 0, net = 0, active = 0,
              perHour = nil, transfersIn = 0, transfersOut = 0 }
  for k, val in pairs(extra or {}) do v[k] = val end
  return v
end

local function row(origin, copper, opts)
  opts = opts or {}
  return { origin = origin, copper = copper, estimated = opts.est or false, unsold = opts.unsold or 0,
           channels = opts.channels or {}, items = opts.items or {} }
end

test("ui: Battlegrounds has a label, an icon and a colour, and the Log can move to it", function()
  eq(L.Origin("battleground"), "Battlegrounds")
  truthy(L.icons.battleground, "icon")
  truthy(L.colors.battleground, "colour")
  local there = false
  local ns = load_addon({}, "Coffer/Core.lua")
  load_addon(ns, "Coffer/Log.lua")
  for _, a in ipairs(ns.Log.ACTIVITIES) do there = there or a == "battleground" end
  truthy(there, "in the Log's list")
end)

test("ui: origin labels incl. estimated and Flipping", function()
  eq(L.Origin("herbing"), "Herbing")
  eq(L.Origin("mob"), "Mob drops")
  eq(L.Origin("container"), "Chests & containers")
  eq(L.Origin("bought"), "Flipping")
  eq(L.Origin("loot"), "Looted coin")
  eq(L.Origin("herbing", true), "Herbing (estimated)")
  eq(L.Origin("weird"), "weird")
end)

test("ui: spent and channel labels", function()
  eq(L.Spent("vendorbuy"), "Vendor purchases")
  eq(L.Spent("ahdeposit"), "AH deposits")
  eq(L.Spent("cod"), "COD paid")
  eq(L.Spent("other"), "Other")
  eq(L.Spent("weird"), "weird")
  eq(L.Channel("ah"), "AH")
  eq(L.Channel("vendor"), "vendor")
  eq(L.Channel("quest"), "quest reward")
  eq(L.Channel("loot"), "looted coin")
  eq(L.Channel("weird"), "weird")
end)

-- An activity's tooltip rows as plain text: "left|right", "left" alone, or "" for a gap.
local function tipRows(line)
  local out = {}
  for i, r in ipairs(UI.OriginTip(line)) do
    local text = (r[1] or "") .. (r[2] and "|" .. r[2] or "")
    out[i] = (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
  end
  return out
end

test("ui: collapsed origin row, its tooltip one row per channel", function()
  local v = view({ row("herbing", 102500, {
    channels = { { ch = "ah", copper = 81000 }, { ch = "vendor", copper = 21500 } },
    items = { { itemID = 765, n = 12, copper = 102500 } } }) })
  local lines = UI.Lines(v)
  eq(#lines, 1)
  eq(lines[1].kind, "origin")
  eq(lines[1].text, "Herbing")
  eq(lines[1].indent, 0)
  eq(lines[1].copper, 102500)
  eq(tipRows(lines[1]), { "AH|8g 10s", "Vendor|2g 15s" })
  eq(lines[1].key, "herbing")
  eq(lines[1].expanded, false)
end)

test("ui: expanded origin row lists items indented", function()
  local v = view({
    row("herbing", 600, { channels = { { ch = "vendor", copper = 600 } },
      items = { { itemID = 765, n = 12, copper = 500 }, { itemID = 2589, n = 1, copper = 100 } } }),
    row("quest", 300, { channels = { { ch = "quest", copper = 300 } } }),
  })
  local lines = UI.Lines(v, { herbing = true })
  eq(#lines, 4)
  eq(lines[1].expanded, true)
  eq({ lines[2].kind, lines[2].indent, lines[2].itemID, lines[2].n, lines[2].copper, lines[2].text },
     { "item", 1, 765, 12, 500, "item:765" })
  eq(lines[3].itemID, 2589)
  eq(lines[4].text, "Quests")
  eq(lines[4].kind, "origin")
end)

test("ui: estimated and tallied rows of one activity merge into one line", function()
  local v = view({
    row("mob", 600, { channels = { { ch = "vendor", copper = 600 } } }),
    row("herbing", 500, { unsold = 4, channels = { { ch = "ah", copper = 500 } },
      items = { { itemID = 765, n = 2, copper = 500 } } }),
    row("herbing", 200, { est = true, unsold = 1, channels = { { ch = "ah", copper = 120 }, { ch = "vendor", copper = 80 } },
      items = { { itemID = 765, n = 1, copper = 120 }, { itemID = 785, n = 1, copper = 80 } } }),
  })
  local lines = UI.Lines(v, { herbing = true })
  eq(lines[1].key, "herbing")
  eq(lines[1].text, "Herbing (some est.)")
  eq(lines[1].copper, 700)
  eq(tipRows(lines[1]), { "AH|6s 20c", "Vendor|80c", "", "5 unsold" })
  eq(lines[1].expanded, true)
  eq({ lines[2].itemID, lines[2].n, lines[2].copper }, { 765, 3, 620 })
  eq({ lines[3].itemID, lines[3].n, lines[3].copper }, { 785, 1, 80 })
  eq(lines[4].text, "Mob drops")
  eq(#lines, 4)
end)

test("ui: items you already had read Already owned, never (est.)", function()
  local v = view({ row("unknown", 3889, { est = true, channels = { { ch = "vendor", copper = 3889 } } }) })
  local lines = UI.Lines(v)
  eq(lines[1].text, "Already owned")
end)

test("ui: unsold count sits in the tooltip, incl. a row with only unsold stock", function()
  local v = view({ row("mob", 500, { unsold = 3 }), row("herbing", 0, { est = true, unsold = 7 }) })
  local lines = UI.Lines(v)
  eq(lines[1].text, "Mob drops")
  eq(tipRows(lines[1]), { "3 unsold" }, "no gap above it without channels")
  eq(lines[2].text, "Herbing (est.)")
  eq(lines[2].copper, 0)
  eq(tipRows(lines[2]), { "7 unsold" })
end)

test("ui: spent lines", function()
  local v = view({}, { { cat = "repair", copper = 18000 }, { cat = "ahdeposit", copper = 9000 } })
  local lines = UI.SpentLines(v)
  eq(#lines, 2)
  eq({ lines[1].text, lines[1].copper, lines[1].kind, lines[1].indent }, { "Repairs", 18000, "spent", 0 })
  eq(lines[2].text, "AH deposits")
end)

test("ui: the summary lists Earned, then Spent, each with its total and its own shares", function()
  local v = view({ row("mob", 300), row("quest", 100) }, { { cat = "repair", copper = 50 } })
  local lines = UI.SummaryLines(v)
  local got = {}
  for i, l in ipairs(lines) do got[i] = { l.kind, l.key, l.copper, l.pct } end
  eq(got, { { "section", "earned", 400 }, { "origin", "mob", 300, 75 }, { "origin", "quest", 100, 25 },
            { "section", "spent", 50 }, { "spent", "spent:repair", 50, 100 } })
  eq({ lines[2].frac, lines[5].frac }, { 1, 1 }, "each section's longest bar is full")
end)

test("ui: a closed section keeps its title and total; an empty one says so", function()
  local v = view({ row("mob", 300) }, {})
  local lines = UI.SummaryLines(v, {}, { earned = true })
  eq(#lines, 3)
  eq({ lines[1].text, lines[1].copper, lines[1].closed }, { "Earned", 300, true })
  eq({ lines[2].text, lines[2].copper, lines[2].closed }, { "Spent", 0, false })
  eq(lines[3].text, "Nothing spent.")
end)

test("ui: a tooltip row starts with a capital in every alphabet", function()
  eq(UI.Capital("vendor"), "Vendor"); eq(UI.Capital("AH"), "AH"); eq(UI.Capital(""), "")
  eq(UI.Capital("échange"), "Échange"); eq(UI.Capital("торговец"), "Торговец")
  eq(UI.Capital("аукцион"), "Аукцион"); eq(UI.Capital("почта"), "Почта")
  eq(UI.Capital("商人"), "商人"); eq(UI.Capital("상인"), "상인")
end)

test("ui: a loss in a tooltip row keeps its sign, and nothing unpriced is said without prices", function()
  eq(tipRows({ channels = { { ch = "ah", copper = -332 } }, unsold = 2, unpriced = 2, unsoldValue = 0 }),
     { "AH|-3s 32c", "", "2 unsold" })
  eq(UI.OriginTip({}), {})
end)

test("ui: the Cash net tooltip adds up", function()
  local v = view({}, { { cat = "repair", copper = 12254 } }, { cashIn = 30484, net = 18230 })
  local sums = UI.NetTip(v)
  eq(sums, { { "Cash in", UI.Coin(30484) }, { "Spent", "-" .. UI.Coin(12254) }, { "Cash net", "+" .. UI.Coin(18230) } })
  eq(UI.NetTip(view())[2][2], UI.Coin(0), "no minus on nothing spent")
end)

test("ui: no activity's bar looks like the red of Spent", function()
  local s = L.SPENT_COLOR
  for key, c in pairs(L.colors) do
    local apart = math.sqrt((c[1] - s[1]) ^ 2 + (c[2] - s[2]) ^ 2 + (c[3] - s[3]) ^ 2)
    assert(apart > 0.15, key .. " is too close to Spent: " .. apart)
  end
end)

test("ui: totals", function()
  local v = view({ row("mob", 500), row("quest", 250) }, { { cat = "repair", copper = 100 } })
  eq({ UI.Totals(v) }, { 750, 100 })
end)

test("ui: duration", function()
  eq(UI.Duration(6720), "1h 52m")
  eq(UI.Duration(3900), "1h 05m")
  eq(UI.Duration(300), "5m")
  eq(UI.Duration(0), "0m")
  eq(UI.Duration(nil), "0m")
end)

test("ui: footer with per hour, signed net, no transfers", function()
  local line, transfers = UI.Footer(view({}, {}, { active = 6720, net = 201400, perHour = 104500 }))
  eq(line, "Active 1h 52m · Cash in 0c · Cash net +20g 14s · 10g 45s / hour")
  eq(transfers, nil)
end)

test("ui: footer without per hour, negative net, transfers", function()
  local line, transfers = UI.Footer(view({}, {}, { active = 30, net = -2500, transfersIn = 0,
    transfersOut = 10000 }))
  eq(line, "Active 0m · Cash in 0c · Cash net -25s")
  eq(transfers, "Transfers: in 0c / out 1g")
end)

test("ui: past session line", function()
  local s = { id = 3, char = "Mainy-Realm", start = 0, active = 6720, net = 201400, earned = 0, perHour = 104500 }
  local fmt = function() return "Dec 10 14:02" end
  eq(UI.SessionLine(s, false, fmt), "Dec 10 14:02 · 1h 52m · +20g 14s · 10g 45s/h")
  s.perHour = nil
  eq(UI.SessionLine(s, true, fmt), "Dec 10 14:02 · Mainy-Realm · 1h 52m · +20g 14s")
end)

-- Slash commands, driven through the fake client.
local function slashWorld()
  local w = new_world()
  w:login()
  local said = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }
  return w, said
end

local function joined(said) return table.concat(said, "\n") end

test("slash: empty toggles the window", function()
  local w = slashWorld()
  local n = 0
  w.ns.UI = { Toggle = function() n = n + 1 end }
  w.ns.Events.Slash("")
  w.ns.Events.Slash("   ")
  eq(n, 2)
end)

test("slash: alt add, list, remove", function()
  local w, said = slashWorld()
  local E = w.ns.Events
  E.Slash("alt add twinky")
  eq(w:db().alts["Twinky-Realm"], true)
  E.Slash("alt add Foo-Argent Dawn")
  eq(w:db().alts["Foo-ArgentDawn"], true)
  for i = #said, 1, -1 do said[i] = nil end
  E.Slash("ALT list")
  local out = joined(said)
  truthy(out:find("Foo%-ArgentDawn"), "list shows Foo")
  truthy(out:find("Mainy%-Realm"), "list shows self")
  truthy(out:find("Foo%-ArgentDawn") < out:find("Twinky%-Realm"), "list sorted")
  E.Slash("alt remove Twinky")
  eq(w:db().alts["Twinky-Realm"], nil)
  E.Slash("alt remove Nobody")
  truthy(said[#said]:find("not"), "remove of unknown says so")
end)

test("slash: alt add with no name prints usage", function()
  local w, said = slashWorld()
  w.ns.Events.Slash("alt add")
  truthy(joined(said):find("/coffer alt add"), "usage shown")
end)

test("slash: reset ui clears saved window state", function()
  local w, said = slashWorld()
  w:db().ui = { point = "LEFT", x = 5, y = 5 }
  local reset = false
  w.ns.UI = { Reset = function() reset = true end }
  w.ns.Events.Slash("reset ui")
  eq(w:db().ui, nil)
  eq(reset, true)
  eq(said[#said], "Coffer: window size and position reset.")
end)

test("slash: help and unknown print the command list", function()
  local w, said = slashWorld()
  w.ns.Events.Slash("help")
  local help = joined(said)
  for _, c in ipairs({ "/coffer alt add", "/coffer alt remove", "/coffer alt list", "/coffer reset ui",
                       "/coffer probe", "/coffer bug", "/coffer settings" }) do
    truthy(help:find(c, 1, true), "help lists " .. c)
  end
  for i = #said, 1, -1 do said[i] = nil end
  w.ns.Events.Slash("bogus")
  eq(joined(said), help)
end)

test("slash: probe still toggles", function()
  local w = slashWorld()
  w.ns.Events.Slash("probe")
  eq(w.ns.state.probe, true)
  w.ns.Events.Slash("probe")
  eq(w.ns.state.probe, false)
end)

test("ui: coin colours do not touch digits inside colour codes", function()
  eq(UI.Coin(10520), "1|cffffd700g|r 05|cffc7c7cfs|r 20|cffeda55fc|r")
  eq(UI.Coin(-2500), "-25|cffc7c7cfs|r")
end)

test("ui: coin colours land on the letters with a separator", function()
  ns.Format.SetSeparator(",")
  local ok, err = pcall(function()
    eq(UI.Coin(12345678), "1,234|cffffd700g|r 56|cffc7c7cfs|r 78|cffeda55fc|r")
  end)
  ns.Format.SetSeparator("")
  if not ok then error(err, 0) end
end)

test("ui: footer shows cash in", function()
  local line = UI.Footer(view({}, {}, { active = 600, cashIn = 51000, net = 41000 }))
  eq(line, "Active 10m · Cash in 5g 10s · Cash net +4g 10s")
end)

test("ui: coin and reward channels, other income, never a dash", function()
  eq(L.Channel("coin"), "coin")
  eq(L.Channel("reward"), "reward")
  eq(L.Origin("income"), "Other income")
  local v = view({
    row("mob", 65000, { channels = { { ch = "vendor", copper = 45000 }, { ch = "-", copper = 1 },
      { ch = "coin", copper = 19999 } } }),
    row("income", 107, { channels = { { ch = "mail", copper = 77 }, { ch = "ahdeposit", copper = 30 } } }),
  })
  local lines = UI.Lines(v)
  eq(tipRows(lines[1]), { "Vendor|4g 50s", "Coin|1g 99s 99c" })
  eq(lines[2].text, "Other income")
  eq(tipRows(lines[2]), { "Mail|77c", "Deposits back|30c" })
end)

test("ui: gear label", function()
  eq(L.Origin("gear"), "Gear resold")
end)

test("ui: bars scale to the top line and give percents of the total", function()
  local lines = UI.Bars({
    { kind = "origin", copper = 300 }, { kind = "item", copper = 999 },
    { kind = "origin", copper = 100 }, { kind = "origin", copper = 0 },
  })
  eq(lines[1].frac, 1)
  eq(lines[1].pct, 75)
  eq(lines[2].frac, nil)
  eq(lines[3].frac, 100 / 300)
  eq(lines[3].pct, 25)
  eq(lines[4].frac, 0)
  eq(lines[4].pct, 0)
end)

test("ui: bars with nothing earned are empty, never divide by zero", function()
  local lines = UI.Bars({ { kind = "origin", copper = 0 }, { text = "Nothing earned yet." } })
  eq(lines[1].frac, 0)
  eq(lines[1].pct, 0)
  eq(lines[2].frac, 0)
end)

test("ui: every activity and spending category has an icon and a colour", function()
  for key in pairs(L.origins) do
    assert(L.icons[key], "icon for " .. key)
    assert(L.colors[key], "colour for " .. key)
  end
  for key in pairs(L.spent) do assert(L.icons["spent:" .. key], "icon for spent " .. key) end
  eq(L.Icon("weird"), "Interface\\Icons\\INV_Misc_QuestionMark")
  local c = L.Color("weird")
  assert(c[1] and c[2] and c[3])
  eq(L.Icon("repair", true), L.icons["spent:repair"])
end)

test("ui: cards from a view", function()
  local c = UI.Cards(view({ row("mob", 500) }, { { cat = "repair", copper = 200 } }, { net = 300, perHour = 900 }))
  eq(c.earned, 500)
  eq(c.spent, 200)
  eq(c.net, 300)
  eq(c.perHour, 900)
  eq(UI.Cards(view()).perHour, nil)
end)

test("ui: sub line with and without transfers", function()
  eq(UI.SubLine(view({}, {}, { active = 6720, cashIn = 200 })), "Active 1h 52m · |cffffffffCash in 2s|r")
  local s = UI.SubLine(view({}, {}, { active = 60, cashIn = 0, transfersIn = 100, transfersOut = 0 }))
  assert(s:find("Transfers in 1s / out 0c", 1, true), s)
end)

test("ui: tiny shares read <1%, rows with only unsold stock carry the count", function()
  local lines = UI.Bars({ { kind = "origin", copper = 100000 }, { kind = "origin", copper = 30 } })
  eq(lines[1].pctText, "100%")
  eq(lines[2].pct, 0)
  eq(lines[2].pctText, "<1%")
  local l = UI.Lines(view({ row("crafted", 0, { unsold = 3 }) }))
  eq(l[1].unsold, 3)
  eq(UI.Bars({ { kind = "origin", copper = 0 } })[1].pctText, "")
end)

test("ui: minimap tooltip lines with the best activity", function()
  local v = view({ row("quest", 300), row("mob", 500) }, {}, { net = -200, perHour = nil })
  local l = UI.ButtonLines(v)
  eq(l[1][1], "Earned")
  eq(l[2][2]:sub(1, 1), "-")
  eq(l[3][2], "n/a")
  eq(l[4][1], "Best: Mob drops")
  eq(#UI.ButtonLines(view()), 3)
end)

test("minimap: registers one launcher with the saved position table", function()
  local w = new_world()
  w:login()
  load_addon(w.ns, "Coffer/Query.lua")
  load_addon(w.ns, "Coffer/UI.lua")
  _G.Coffer_OnCompartmentClick = nil
  local made, registered = {}, {}
  local libs = {
    ["LibDataBroker-1.1"] = { NewDataObject = function(_, name, obj) made[name] = obj; return obj end },
    ["LibDBIcon-1.0"] = {
      Register = function(_, name, obj, saved) registered[#registered + 1] = { name, obj, saved } end,
      Hide = function() end, Show = function() end,
    },
  }
  local old = _G.LibStub
  _G.LibStub = function(name) return libs[name] end
  local ok, err = pcall(function()
    w:db().minimap = { minimapPos = 200 }
    w.ns.UI.SetupMinimap()
    w.ns.UI.SetupMinimap()  -- a second call does nothing
    eq(#registered, 1)
    eq(registered[1][1], "Coffer")
    eq(registered[1][3].minimapPos, 200)
    eq(made.Coffer.type, "launcher")
    eq(w.ns.UI.ToggleMinimapButton(), false)
    eq(w:db().minimap.hide, true)
    eq(w.ns.UI.ToggleMinimapButton(), true)
    eq(w:db().minimap.hide, nil)
  end)
  _G.LibStub = old
  if not ok then error(err, 0) end
end)

test("minimap: right-click opens settings; left-click toggles the window", function()
  local w = new_world()
  w:login()
  local prior = _G.Coffer_OnCompartmentClick
  load_addon(w.ns, "Coffer/Query.lua")
  load_addon(w.ns, "Coffer/UI.lua")
  local compartment = _G.Coffer_OnCompartmentClick  -- this world's, not an earlier test's
  local made = {}
  local libs = {
    ["LibDataBroker-1.1"] = { NewDataObject = function(_, name, obj) made[name] = obj; return obj end },
    ["LibDBIcon-1.0"] = { Register = function() end, Hide = function() end, Show = function() end },
  }
  local old = _G.LibStub
  _G.LibStub = function(name) return libs[name] end
  local ok, err = pcall(function()
    local opens, toggles = 0, 0
    w.ns.Options = { Available = function() return true end, Open = function() opens = opens + 1 end }
    w.ns.UI.Toggle = function() toggles = toggles + 1 end
    w.ns.UI.SetupMinimap()
    made.Coffer.OnClick(nil, "RightButton")
    eq(opens, 1)
    eq(toggles, 0)
    made.Coffer.OnClick(nil, "LeftButton")
    eq(toggles, 1)
    eq(opens, 1)
    compartment("Coffer", "RightButton")
    eq(opens, 2)
    compartment("Coffer", "LeftButton")
    eq(toggles, 2)
    local lines = {}
    made.Coffer.OnTooltipShow({
      AddLine = function(_, t) lines[#lines + 1] = t end,
      AddDoubleLine = function() end,
    })
    eq(lines[#lines], "Click to open or close the window. Right-click for settings.")
    w.ns.Options.Available = function() return false end
    made.Coffer.OnClick(nil, "RightButton")
    eq(opens, 2)
    eq(toggles, 3)
    lines = {}
    made.Coffer.OnTooltipShow({ AddLine = function(_, t) lines[#lines + 1] = t end, AddDoubleLine = function() end })
    eq(lines[#lines], "Click to open or close the window.")
  end)
  _G.LibStub = old
  _G.Coffer_OnCompartmentClick = prior
  if not ok then error(err, 0) end
end)

test("slash: minimap toggles the button, or says it is unavailable", function()
  local w, said = slashWorld()
  local shown = true
  w.ns.UI = { ToggleMinimapButton = function() shown = not shown; return shown end }
  w.ns.Events.Slash("minimap")
  truthy(said[#said]:find("hidden", 1, true), said[#said])
  w.ns.UI = {}
  w.ns.Events.Slash("minimap")
  truthy(said[#said]:find("not available", 1, true), said[#said])
end)

test("load: saved minimap position survives InitDB", function()
  local ns = load_addon({}, "Coffer/Core.lua")
  eq(ns.InitDB({ minimap = { minimapPos = 42 } }).minimap.minimapPos, 42)
end)

test("ui: unsold value joins the tooltip, the empty-row money text and the sub line", function()
  local r = row("herbing", 500, { unsold = 4 }); r.unsoldValue = 12000; r.unpriced = 0
  local z = row("mob", 0, { unsold = 3 }); z.unsoldValue = 150; z.unpriced = 1
  local v = view({ r, z }, {}, { unsoldValue = 12150 })
  local lines = UI.Lines(v)
  eq(tipRows(lines[1]), { "4 unsold|~1g 20s" })
  eq(tipRows(lines[2]), { "3 unsold|~1s 50c", "1 unpriced" })
  eq(lines[2].unsoldValue, 150)
  eq(UI.UnsoldText(lines[2]), "3 unsold ~1s 50c")
  eq(UI.UnsoldText({ unsold = 3 }), "3 unsold")
  eq(UI.SubLine(view({}, {}, { active = 60, cashIn = 0, unsoldValue = 12150 })),
     "Active 1m · |cffffffffCash in 0c|r · Unsold ~1g 21s 50c")
  local bl = UI.ButtonLines(v)
  eq(bl[#bl][1], "Unsold (est.)"); eq(bl[#bl][2], "~" .. UI.Coin(12150))
end)

test("prices: GoldCap value when installed, else nothing", function()
  load_addon(ns, "Coffer/Prices.lua")
  local P = ns.Prices
  _G.GoldCap = nil
  eq(P.Value(5), nil); eq(P.Available(), false)
  _G.GoldCap = {}  -- another addon's `GoldCap = GoldCap or {}` before GoldCap loaded
  eq(P.Value(5), nil); eq(P.Available(), false)
  _G.GoldCap = { GetValue = function(id)
    if id == 1 then return 1234.6, 900 end
    if id == 2 then return nil, 800 end
    if id == 3 then error("boom") end
  end }
  eq(P.Available(), true)
  eq(P.Value(1), 1234, "headline value, whole copper")
  eq(P.Value(2), 800, "cheapest lot when no headline")
  eq(P.Value(3), nil, "an error in GoldCap is nothing")
  eq(P.Value(4), nil)
  _G.GoldCap = nil
end)

test("prices: Auctionator when GoldCap has nothing, GoldCap first", function()
  load_addon(ns, "Coffer/Prices.lua")
  local P = ns.Prices
  local calls = {}
  _G.GoldCap = nil
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(caller, id)
    calls[#calls + 1] = caller
    if id == 1 then return 500 end
    if id == 2 then return 0 end
    if id == 3 then error("boom") end
    if id == 6 then return 777.9 end
  end } } }
  eq(P.Available(), true, "Auctionator alone is a price source")
  eq(P.Value(1), 500)
  eq(calls[1], "Coffer", "Auctionator wants the caller's addon name")
  eq(P.Value(2), nil, "a zero price is nothing")
  eq(P.Value(3), nil, "an error in Auctionator is nothing")
  eq(P.Value(4), nil)
  eq(P.Value(6), 777, "whole copper")

  _G.GoldCap = { GetValue = function(id) if id == 1 then return 1234 end end }
  eq(P.Value(1), 1234, "GoldCap wins when it has a price")
  eq(P.Value(6), 777, "Auctionator fills in what GoldCap has no price for")

  _G.Auctionator = { API = {} }  -- loaded without the v1 API
  _G.GoldCap = nil
  eq(P.Available(), false); eq(P.Value(1), nil)
  _G.Auctionator = nil
end)

test("prices: TSM market value, then its minimum buyout", function()
  load_addon(ns, "Coffer/Prices.lua")
  local P = ns.Prices
  local asked = {}
  _G.TSM_API = { GetCustomPriceValue = function(source, itemString)
    asked[#asked + 1] = source .. " " .. itemString
    if itemString == "i:1" and source == "DBMarket" then return 900 end
    if itemString == "i:2" and source == "DBMinBuyout" then return 450.5 end
    if itemString == "i:3" then error("Invalid TSM itemString") end
    return nil, "no value"
  end }
  eq(P.Available(), true)
  eq(P.Value(1), 900)
  eq(asked[1], "DBMarket i:1", "TSM item strings are i:<itemID>")
  eq(P.Value(2), 450, "minimum buyout when there is no market value")
  eq(P.Value(3), nil, "an error in TSM is nothing")
  eq(P.Value(4), nil)
  _G.TSM_API = nil
end)

test("prices: Auctioneer market value by item ID", function()
  load_addon(ns, "Coffer/Prices.lua")
  local P = ns.Prices
  _G.AucAdvanced = { API = { GetMarketValue = function(item)
    if item == 1 then return 321.7, 12, 3 end
    if item == 2 then error("boom") end
  end } }
  eq(P.Available(), true)
  eq(P.Value(1), 321, "the first return is the value, in copper")
  eq(P.Value(2), nil); eq(P.Value(3), nil)
  _G.AucAdvanced = { API = {} }
  eq(P.Available(), false)
  _G.AucAdvanced = nil
end)

test("prices: sources are asked GoldCap, Auctionator, TSM, Auctioneer", function()
  load_addon(ns, "Coffer/Prices.lua")
  local P = ns.Prices
  _G.GoldCap = { GetValue = function(id) if id == 1 then return 1 end end }
  _G.Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) if id <= 2 then return 2 end end } } }
  _G.TSM_API = { GetCustomPriceValue = function(_, s) if s ~= "i:4" then return 3 end end }
  _G.AucAdvanced = { API = { GetMarketValue = function() return 4 end } }
  eq(P.Value(1), 1); eq(P.Value(2), 2); eq(P.Value(3), 3); eq(P.Value(4), 4)
  _G.GoldCap, _G.Auctionator, _G.TSM_API, _G.AucAdvanced = nil, nil, nil, nil
end)

test("ui: footer: bank transfers are named", function()
  local Money = function(c) return ns.Format.Money(c) end
  local _, transfers = UI.Footer(view({}, {}, { transfersIn = 700, transfersOut = 500,
    transfersBy = { warband = { 0, 500 }, guild = { 700, 0 } } }))
  eq(transfers, "Transfers: in " .. Money(700) .. " / out " .. Money(500)
    .. " · Warband bank in " .. Money(0) .. " / out " .. Money(500)
    .. " · Guild bank in " .. Money(700) .. " / out " .. Money(0))
end)

test("ui: window size fits between the minimum and the screen", function()
  eq({ UI.FitSize(nil, nil) }, { 560, 440 })
  eq({ UI.FitSize(400, 300) }, { 520, 360 })
  eq({ UI.FitSize(1600, 1000, 1024, 700) }, { 1024, 700 })
  eq({ UI.FitSize(700, 500, 1920, 1080) }, { 700, 500 })
  eq({ UI.FitSize(560, 440, 400, 300) }, { 400, 300 })  -- a screen below the minimum: the screen wins
  eq(UI.CardWidth(560), 129)
  eq(UI.CardWidth(760), 179)
end)

test("ui: spent rows expand into their detail, old-only rows do not", function()
  local v = view({}, {
    { cat = "vendorbuy", copper = 300, details = { { item = 2320, copper = 300, n = 3 } } },
    { cat = "repair", copper = 200, details = { { copper = 200, n = 0 } } },
  })
  local lines = UI.SpentLines(v)
  eq(#lines, 2)
  eq({ lines[1].key, lines[1].hasItems, lines[2].hasItems }, { "spent:vendorbuy", true, false })
  lines = UI.Bars(UI.SpentLines(v, { ["spent:vendorbuy"] = true, ["spent:repair"] = true }))
  eq(#lines, 3)
  eq(lines[2], { kind = "spentitem", itemID = 2320, n = 3, copper = 300, indent = 1 })
  eq({ lines[1].expanded, lines[3].expanded }, { true, false })
  eq(lines[3].frac, 200 / 300)
end)

test("ui: a spending detail line names the item with its count, or the label", function()
  eq(UI.SpentItemText({ itemID = 2320, n = 3, copper = 300 }, "[Coarse Thread]"),
     "[Coarse Thread] |cffaaaaaa×3 · each 1s|r")
  eq(UI.SpentItemText({ itemID = 2320, n = 1, copper = 100 }, "[Coarse Thread]"), "[Coarse Thread] |cffaaaaaa×1|r")
  eq(UI.SpentItemText({ label = "Sentinel Hill", n = 0, copper = 50 }), "Sentinel Hill")
  eq(UI.SpentItemText({ n = 0, copper = 45 }), "|cff999999(no detail)|r")
end)

test("ui: a costed item reads sold, cost and profit each", function()
  local it = { itemID = 4313, n = 5, costed = 5, cost = 8680, costGross = 11005, costEst = true }
  eq(UI.CostText(it), "each: sold 22s 01c · cost ~17s 36c · profit +4s 65c")
  it.n = 7
  eq(UI.CostText(it), "each: sold 22s 01c · cost ~17s 36c · profit +4s 65c · cost unknown for 2")
  eq(UI.CostText({ itemID = 1, n = 3, costed = 0 }), nil)
  eq(UI.CostText({ itemID = 1, n = 3 }), nil)
end)

test("ui: an expanded Crafted row puts the cost line under its item", function()
  local item = { itemID = 4313, n = 5, copper = 2325, costed = 5, cost = 8680, costGross = 11005,
                 prices = { [2375] = 2, [2180] = 3 } }
  local v = view({ row("crafted", 2325, { items = { item } }) })
  local lines = UI.Lines(v, { crafted = true })
  eq(#lines, 3)
  eq({ lines[2].kind, lines[2].costed, lines[2].prices }, { "item", 5, { [2375] = 2, [2180] = 3 } })
  eq(lines[3], { kind = "detail", indent = 2, text = "each: sold 22s 01c · cost 17s 36c · profit +4s 65c" })
  lines = UI.Bars(lines)
  eq(lines[3].frac, nil)
end)

test("ui: the craft heading says when one craft made other items too", function()
  local mats = { { id = 2449, n = 20, copper = 2000, how = "bought" } }
  local line = { kind = "item", itemID = 39151, n = 3 }
  local function heading(craft)
    return UI.ItemTip(line, { crafts = { [39151] = craft } }, nil, function() return "Earthroot" end)[1].text
  end
  eq(heading({ n = 3, cost = 800, others = 1, mats = mats }), "One craft (made 3, along with 1 other item) used:")
  eq(heading({ n = 1, cost = 800, others = 2, mats = mats }), "One craft (along with 2 other items) used:")
  eq(heading({ n = 3, cost = 800, mats = mats }), "One craft (made 3) used:")
end)

test("ui: a loss reads as a minus profit and the row has no bar", function()
  eq(UI.CostText({ itemID = 1, n = 1, costed = 1, cost = 300, costGross = 200 }), "each: sold 2s · cost 3s · profit -1s")
  -- Each figure agrees with the others: 13c sold and 7c cost over 5 read 3c, 1c and +2c.
  eq(UI.CostText({ itemID = 1, n = 5, costed = 5, cost = 7, costGross = 13 }), "each: sold 3c · cost 1c · profit +2c")
  -- 5 sold for 5c that cost 23c: each the total's share, rounded.
  eq(UI.CostText({ itemID = 159, n = 5, costed = 5, cost = 23, costGross = 5 }), "each: sold 1c · cost 5c · profit -4c")
  local lines = UI.Bars({ { kind = "origin", copper = -500 }, { kind = "origin", copper = 200 } })
  eq({ lines[1].frac, lines[1].pctText, lines[2].frac }, { 0, "", 1 })
end)

test("ui: the item tooltip lists the mobs an item drops from", function()
  local db = { mobs = { [116] = { name = "Defias Pillager", n = 80 } },
    drops = { [2589] = { [116] = { k = 12, n = 15, t = 1, w = { ["1436:The Molsen Farm"] = { k = 12, t = 1 } } } } } }
  local lines = UI.ItemTip({ kind = "item", itemID = 2589, n = 3 }, db, nil, function() end,
    function() return "Westfall" end)
  local texts = {}
  for _, l in ipairs(lines) do texts[#texts + 1] = l.text end
  eq(texts, { "Drops from:", "  Defias Pillager 15% (12 of 80) \194\183 Westfall, The Molsen Farm" })
  eq({ lines[1].r, lines[1].g, lines[1].b }, { 1, 0.82, 0 })
end)

test("ui: the item tooltip adds nothing for an item with no drop record", function()
  local db = { mobs = {}, drops = { [765] = {} } }
  eq(#UI.ItemTip({ kind = "item", itemID = 2589, n = 3 }, db, nil, function() end, function() return "Westfall" end), 0)
  eq(#UI.ItemTip({ kind = "item", itemID = 2589, n = 3 }, { mobs = {}, drops = {} }, nil, function() end), 0)
end)

test("ui: the item tooltip lists prices, the last craft and what is still listed", function()
  local line = { kind = "item", itemID = 4313, n = 5, listed = 3, prices = { [2375] = 2, [2180] = 3 },
                 costed = 5, cost = 8680, costGross = 11005, costEst = true }
  local db = { crafts = { [4313] = { n = 1, cost = 1736, mats = {
    { id = 2997, n = 4, copper = 720, how = "crafted" }, { id = 2318, n = 2, copper = 0, how = "market" } } } } }
  local char = { tally = { bags = {}, listed = { [4313] = { name = "Red Woolen Boots",
    entries = { { o = "crafted", n = 3, p = 2293 } } } } } }
  local nameOf = function(id) return ({ [2997] = "Bolt", [2318] = "Light Leather" })[id] end
  local texts = {}
  for _, l in ipairs(UI.ItemTip(line, db, char, nameOf)) do texts[#texts + 1] = l.text end
  eq(texts, {
    "Sold for: 23s 75c ×2, 21s 80c ×3",
    "One craft used:",
    "  4× Bolt 1s 80c each (crafted)",
    "  2× Light Leather 0c each (~market)",
    "Cost each ~17s 36c · profit +4s 65c each, +23s 25c total",
    "Still listed: 3 at 22s 93c",
  })
  eq(#UI.ItemTip({ kind = "item", itemID = 9, n = 2 }, {}, nil, nameOf), 0)
end)

-- /coffer lang: a hidden preview of another language. It saves a code; a reload shows it.
local LANG_CODES = "deDE, enGB, enUS, esES, esMX, frFR, itIT, koKR, ptBR, ruRU, zhCN, zhTW"

local function reload(w, opts)
  local w2 = new_world(opts)
  w2.api.CofferDB = w:db()
  return w2
end

test("slash: lang saves the code and shows it after a reload, before the settings page is built", function()
  local w, said = slashWorld()
  w.ns.Locale.add("Show minimap button", "Minikartenknopf zeigen", "b", "c", "d", "e", "f", "g", "h", "i")
  w.ns.Events.Slash("lang dede")
  eq(w:db().settings.lang, "deDE")
  eq(said[#said], "Coffer: text language set to deDE. Type /reload to see it.")
  eq(w.ns.L("Show minimap button"), "Show minimap button", "English until a reload")
  local w2 = reload(w)
  w2.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w2.ns.Locale.add("Show minimap button", "Minikartenknopf zeigen", "b", "c", "d", "e", "f", "g", "h", "i")
  local seen
  w2.ns.Options = { Setup = function() seen = w2.ns.Locale.Code() end }
  w2:login(false)
  eq(seen, "deDE", "the column is set before Options.Setup")
  eq(w2.ns.L("Show minimap button"), "Minikartenknopf zeigen")
end)

test("slash: lang alone goes back to the game's own language", function()
  local w, said = slashWorld()
  w.ns.Events.Slash("lang ruRU")
  w.ns.Events.Slash("lang")
  eq(w:db().settings.lang, nil)
  eq(said[#said], "Coffer: text language back to the game's own. Type /reload to see it.")
  local w2 = reload(w, { locale = "frFR" })
  w2.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w2:login(false)
  eq(w2.ns.Locale.Code(), "frFR")
end)

test("slash: lang with an unknown code saves nothing and lists the codes", function()
  local w, said = slashWorld()
  w.ns.Events.Slash("lang xxXX")
  eq(w:db().settings.lang, nil)
  eq(said[#said], "Coffer: unknown language code xxXX. Codes: " .. LANG_CODES .. ".")
end)

test("slash: a saved language code Coffer does not know reads English", function()
  local w = new_world({ db = { settings = { lang = "xxXX" } } })
  w:login()
  eq(w.ns.Locale.Code(), nil)
  eq(w.ns.L("AM"), "AM")
end)

test("slash: a saved language code Coffer does not know reads the game's own on a translated client", function()
  local w = new_world({ locale = "deDE", db = { settings = { lang = "xxXX" } } })
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w:login()
  eq(w.ns.Locale.Code(), "deDE")
  eq(w.ns.L("Cancel"), "Abbrechen")
end)

test("slash: lang enUS on a German client reads English after a reload", function()
  local w = new_world({ locale = "deDE" })
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w:login()
  eq(w.ns.Locale.Code(), "deDE")
  w.ns.Events.Slash("lang enUS")
  eq(w:db().settings.lang, "enUS")
  local w2 = reload(w, { locale = "deDE" })
  w2:login(false)
  eq(w2.ns.Locale.Code(), nil)
end)

test("slash: the help text does not mention lang", function()
  local w, said = slashWorld()
  w.ns.Events.Slash("help")
  truthy(not joined(said):find("lang", 1, true), "help mentions lang")
end)

-- The one-time note on a translated client.
local function noteWorld(opts, saved)
  local w = new_world(opts)
  if saved then w.api.CofferDB = saved end
  local said = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }
  return w, said
end

local function noteCount(said)
  local n = 0
  for _, m in ipairs(said) do if m:find("its translations are new", 1, true) then n = n + 1 end end
  return n
end

-- The note's line, and its button's label, reading English in every column of this world, so the
-- English note can be found and checked whole.
local NOTE = "{addon} was written in English, and its translations are new. If any wording reads wrong, please report it with the window's {button} button or {cmd}."

local function englishNote(w)
  for _, key in ipairs({ NOTE, "Report a problem" }) do
    w.ns.Locale.add(key, key, key, key, key, key, key, key, key, key)
  end
end

test("note: said once on a translated client, then never again", function()
  local w, said = noteWorld({ locale = "deDE" })
  englishNote(w)
  w:login()
  eq(noteCount(said), 1)
  eq(said[#said], "|cffffd100Coffer|r was written in English, and its translations are new. If any wording reads wrong, please report it with the window's Report a problem button or /coffer bug.")
  eq(w:db().settings.langNote, true)
  w:login(false)
  eq(noteCount(said), 1)
  local w2, said2 = noteWorld({ locale = "deDE" }, w:db())
  englishNote(w2)
  w2:login(false)
  eq(noteCount(said2), 0)
end)

test("note: never said on an English client, and the flag stays unset", function()
  local w, said = noteWorld({ locale = "enGB" })
  w:login()
  eq(noteCount(said), 0)
  eq(w:db().settings.langNote, nil)
end)

test("note: the preview on an English client says it once", function()
  local w, said = noteWorld({ db = { settings = { lang = "deDE" } } })
  englishNote(w)
  w:login()
  eq(noteCount(said), 1)
  w:login(false)
  eq(noteCount(said), 1)
end)

test("note: waits out combat, then is said once at PLAYER_REGEN_ENABLED", function()
  local w, said = noteWorld({ locale = "koKR" })
  englishNote(w)
  w.inCombat = true
  w:login()
  eq(noteCount(said), 0)
  eq(w:db().settings.langNote, nil)
  w.inCombat = false
  w:fire("PLAYER_REGEN_ENABLED")
  eq(noteCount(said), 1)
  w:fire("PLAYER_REGEN_ENABLED")
  eq(noteCount(said), 1)
end)

-- Already owned: when each item was picked up.
local DEC17 = os.time({ year = 2026, month = 12, day = 17, hour = 22, min = 51, sec = 0 })
test("ui: an Already owned item's pickup date, span and unseen pickup", function()
  eq(UI.PickedText(nil), nil)
  eq(UI.PickedText({}), nil)
  eq(UI.PickedText({ [40] = { n = 1, day = "20261217", start = DEC17 } }), "picked up Dec 17")
  eq(UI.PickedText({ [40] = { n = 1, day = "20261217" }, [41] = { n = 2, day = "20261217" } }), "picked up Dec 17")
  eq(UI.PickedText({ [40] = { n = 1, day = "20261217" }, [50] = { n = 1, day = "20261221" }, [45] = { n = 1, day = "20261219" } }),
    "picked up Dec 17 to Dec 21")
  eq(UI.PickedText({ none = { n = 1 } }), "pickup not seen")
  eq(UI.PickedText({ none = { n = 1 }, [40] = { n = 1, day = "20261217" } }), "picked up Dec 17")
end)

test("ui: the pickups of guessed and corrected Already owned rows add up on one line", function()
  local a = { itemID = 4313, n = 1, copper = 5, picked = { [40] = { n = 1, day = "20261217" } } }
  local b = { itemID = 4313, n = 2, copper = 5, picked = { [40] = { n = 2, day = "20261217" }, none = { n = 1 } } }
  local v = view({ row("unknown", 5, { est = true, items = { a } }), row("unknown", 5, { items = { b } }) })
  local lines = UI.Lines(v, { unknown = true })
  eq(lines[2].picked, { [40] = { n = 3, day = "20261217" }, none = { n = 1 } })
  eq(a.picked[40].n, 1, "the view is left alone")
end)

test("ui: the item tooltip lists the sessions an item was picked up in, newest first", function()
  local line = { kind = "item", itemID = 4313, n = 4, picked = { none = { n = 1 },
    [30] = { n = 2, day = "20261117" }, [40] = { n = 1, day = "20261217", start = DEC17 },
    [41] = { n = 1, day = "20261218", start = DEC17 + 86400, name = "Gnomeregan" } } }
  local texts = {}
  for _, l in ipairs(UI.ItemTip(line, {}, nil, function() end)) do texts[#texts + 1] = l.text end
  eq(texts, { "Picked up in Gnomeregan", "Picked up in Dec 17 22:51", "Picked up in Nov 17 2026 \195\1512",
    "Coffer didn't see this arrive" })
end)

test("ui: the item tooltip shows five pickup sessions, then how many more", function()
  local picked = {}
  for i = 1, 7 do picked[i] = { n = 1, day = "2026121" .. i } end
  local lines = UI.ItemTip({ kind = "item", itemID = 4313, n = 7, picked = picked }, {}, nil, function() end)
  eq(#lines, 6)
  eq({ lines[1].text, lines[6].text }, { "Picked up in Dec 17 2026", "and 2 more sessions" })
end)
