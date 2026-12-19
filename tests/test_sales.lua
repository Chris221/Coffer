-- Sales: the permanent list of auction house sales.
require("fake_wow")

local ns = load_addon({}, "Coffer/Core.lua")
load_addon(ns, "Coffer/Tally.lua")
load_addon(ns, "Coffer/Sessions.lua")
load_addon(ns, "Coffer/Query.lua")
load_addon(ns, "Coffer/UI.lua")
load_addon(ns, "Coffer/Log.lua")
load_addon(ns, "Coffer/Sales.lua")
_G.Coffer_OnCompartmentClick = nil  -- defined by UI.lua for the game; not needed here

local function newdb()
  return { v = 1, chars = {}, alts = {}, sessions = {}, days = {}, events = {}, nextSession = 1 }
end

test("sales: Add stamps the seller and session", function()
  local db = newdb()
  local s = { id = 3, char = "Ann-Realm" }
  ns.Sales.Add(db, s, { { t = 100, i = 7, n = 4, d = 380 }, { t = 100, nm = "Mystery", n = 2, d = 95 } })
  eq(db.sales, { { t = 100, i = 7, n = 4, d = 380, c = "Ann-Realm", sid = 3 },
                 { t = 100, nm = "Mystery", n = 2, d = 95, c = "Ann-Realm", sid = 3 } })
  ns.Sales.Add(db, s, {})
  ns.Sales.Add(db, s, nil)
  eq(#db.sales, 2)
end)
