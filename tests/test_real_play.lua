require("fake_wow")
-- Cases that real play got wrong: characters with surnames, a repair paid in the same money change as
-- sales, and looted coin that crosses into another zone.

local LINEN, BOOTS, WOOD = 2589, 4313, 4470

-- WoW: Forever: the realm has no name (keys use the server number in the player's GUID), and UnitName
-- gives a character's name and surname; mail writes them as "Name Surname".
local function forever(name, surname, opts)
  opts = opts or {}
  opts.name = name
  local w = new_world(opts)
  w.realm = "4321"
  w.api.GetRealmName = function() return "" end
  w.units.player = { guid = "Player-4321-0A" .. #name }
  local plainName = w.api.UnitName
  w.api.UnitName = function(unit)
    if unit == "player" then return name, surname end
    if unit == "NPC" and w.partner then return w.partner[1], w.partner[2] end
    return plainName(unit)
  end
  w:login()
  return w
end

-- Two of the player's characters on one account, the first one playing now.
local function two()
  local alt = forever("Alty", "Brìght")
  local main = forever("Mainy", "Rivers", { db = alt:db(), money = 1000 })
  return main, alt
end

test("surnames: items mailed to another of your characters keep where they came from", function()
  local main = two()
  main:add(LINEN, 4)
  main:char().tally.bags[LINEN] = { { o = "mob", n = 4, s = main:session().id, c = main:key() } }
  main:fire("MAIL_SHOW")
  main.send = { { id = LINEN, n = 4 } }
  main.hooks.SendMail("Alty Brìght")
  main:remove(LINEN, 4, false)
  main:pay(-30)
  main:fire("MAIL_SEND_SUCCESS")
  main:fire("BAG_UPDATE_DELAYED")
  truthy(main:db().transit["Alty-4321"], "on its way to the character's own key")

  local alt = forever("Alty", "Brìght", { db = main:db() })
  alt:fire("MAIL_SHOW")
  alt.inbox[1] = { sender = "Mainy Rivers", subject = "Linen", items = { { LINEN, 4 } } }
  alt.api.GetInboxItem = function() return "Linen Cloth", LINEN, 0, 4 end
  alt.hooks.TakeInboxItem(1, 1)
  alt:add(LINEN, 4)
  eq(alt:char().tally.bags[LINEN][1].o, "mob")
end)

test("surnames: gold mailed or traded between your characters is a transfer", function()
  local main = two()
  main:fire("MAIL_SHOW")
  main.sendMoney = 500
  main.hooks.SetSendMailMoney(500)
  main.hooks.SendMail("Alty Brìght")
  main:pay(-530)
  eq(main:events("transfer")[1].d, -500)
  eq(main:events("postage")[1].d, -30)
  main:fire("MAIL_CLOSED")

  main.partner = { "Alty", "Brìght" }
  main:fire("TRADE_SHOW")
  main.tradeMoneyIn = 200
  main:fire("TRADE_ACCEPT_UPDATE", 1, 1)
  main:fire("TRADE_CLOSED")
  main:pay(200)
  eq(main:events("transfer")[2].d, 200)
end)

test("surnames: a stranger with your character's first name is not yours", function()
  local main = two()
  local A = main.ns.Alts
  eq(A.Is(main:db(), "Alty Stone", "4321"), false)
  eq(A.Is(main:db(), "Alty Brìght", "4321"), true)
  eq(A.Is(main:db(), "Alty Brìght-4321", "4321"), true)
  eq(A.Is(main:db(), "Nobody Brìght", "4321"), false)
end)

test("surnames: a trade partner's name reads as the game writes it", function()
  local main = two()
  main.partner = { "Alty", "Stone" }
  main:fire("TRADE_SHOW")
  eq(main.ns.state.tradePartner, "Alty Stone")
end)

test("surnames: a character saved before surnames were kept still counts, and one added by hand", function()
  local ns = load_addon({}, "Coffer/Core.lua")
  load_addon(ns, "Coffer/Alts.lua")
  local db = { alts = { ["Alty-4321"] = true }, chars = { ["Alty-4321"] = {} } }
  eq(ns.Alts.Is(db, "Alty Brìght", "4321"), true)
  eq(ns.Alts.Find(db, "Alty Brìght", "4321"), "Alty-4321")
  ns.Alts.Add(db, "Friendly Alt", "4321")
  eq(ns.Alts.Find(db, "Friendly Alt", "4321"), "Friendly Alt-4321")
end)

-- At a merchant with these stacks (id, n), each picked up from a mob, and a repair bill.
local function shop(bill, ...)
  local w = new_world({ money = 5000 })
  w:login()
  w:wait(60)
  for _, s in ipairs({ ... }) do
    w:add(s[1], s[2])
    w:char().tally.bags[s[1]] = { { o = "mob", n = s[2], s = w:session().id, c = w:key() } }
  end
  w.bill = bill
  w.api.GetRepairAllCost = function() return w.bill, w.bill > 0 end
  w:fire("MERCHANT_SHOW")
  -- Every stack sold at once and then a repair, as an addon that sells and repairs does it.
  function w:dump()
    local ids = {}
    for slot = 1, 32 do
      if self.bag[slot] then
        ids[#ids + 1] = self.bag[slot].id
        self.hooks.UseContainerItem(0, slot)
      end
    end
    self.hooks.RepairAllItems()
    for _, id in ipairs(ids) do self:remove(id, self:count(id), false) end
  end
  return w
end
-- 13c, 220c and 5c each: LINEN x2 = 26, BOOTS = 220, WOOD x3 = 15.

test("repair: paid in the same money change as a sale that brought in more", function()
  local w = shop(100, { BOOTS, 1 })
  w:dump()
  w:pay(120)
  eq(w:events("repair")[1].d, -100)
  eq(w:events("vendor")[1].d, 220)
  eq(w:recordedSum(), 120)
end)

test("repair: paid in the same money change as sales that brought in less", function()
  local w = shop(300, { LINEN, 2 }, { BOOTS, 1 }, { WOOD, 3 })
  w:dump()
  w:pay(-54) -- linen 26 + boots 220 - the repair
  w:pay(15)
  eq(w:events("repair")[1].d, -300)
  local v = w:events("vendor")
  eq({ v[1].item, v[1].d, v[2].item, v[2].d, v[3].item, v[3].d }, { LINEN, 26, BOOTS, 220, WOOD, 15 })
  eq(#v, 3)
  eq(w:recordedSum(), -39)
end)

test("repair: on its own it leaves the sales alone", function()
  local w = shop(300, { LINEN, 2 }, { BOOTS, 1 })
  w:dump()
  w:pay(-300)
  w:pay(26)
  w:pay(220)
  eq(w:events("repair")[1].d, -300)
  eq({ w:events("vendor")[1].d, w:events("vendor")[2].d }, { 26, 220 })
end)

test("repair: once paid inside a sale, the next purchase is a purchase", function()
  local w = shop(100, { BOOTS, 1 })
  w.merchant[1] = { id = WOOD, price = 40, stack = 1 }
  w:dump()
  w:pay(120)
  w.bill = 0
  w:buy(1)
  eq(#w:events("repair"), 1)
  eq(w:events("vendorbuy")[1].d, -40)
end)

test("repair: the bill is read as the merchant opens when it already reads 0 after the click", function()
  local w = shop(100, { BOOTS, 1 })
  w.bill = 0
  w:dump()
  w:pay(120)
  eq(w:events("repair")[1].d, -100)
  eq(w:events("vendor")[1].d, 220)
end)

test("sales: money that skips a sale with no payment of its own goes to the items it is for", function()
  local w = shop(0, { LINEN, 2 }, { BOOTS, 1 }, { WOOD, 3 })
  w.api.GetRepairAllCost = nil
  w:dump()
  w:pay(-5)  -- the repair with the linen's 26 in it: this client can't say what the repair cost
  w:pay(220)
  w:pay(15)
  local v = w:events("vendor")
  eq({ v[1].item, v[1].d, v[2].item, v[2].d }, { BOOTS, 220, WOOD, 15 })
  eq(w:events("repair")[1].d, -5)
end)

test("coin: looted in another zone it starts its own log entry", function()
  local w = new_world()
  local S = w.ns.Sessions
  w:login()
  local db, s, t = w:db(), w:session(), w.api.time()
  local function coin(at, d, z) S.Record(db, s, { { t = at, d = d, cat = "loot", ch = "coin", o = "mob", z = z } }) end
  coin(t, 30, 1431); coin(t + 5, 20, 1431); coin(t + 10, 70, 1436)
  local e = w:events("loot")
  eq(#e, 2)
  eq({ e[1].d, e[1].z, e[2].d, e[2].z }, { 50, 1431, 70, 1436 })
end)
