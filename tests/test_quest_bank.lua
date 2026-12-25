-- Money a quest takes, bank slots, and what a quest hands over when it is accepted.
require("fake_wow")

local LETTER, WOOL = 4865, 2592 -- a grey item standing in for a quest's letter; cloth
local MOB = "Creature-0-1-0-1-116-0000000001"

local function world(money)
  local w = new_world({ money = money or 5000 })
  w:login()
  w:wait(15)
  return w
end

-- The Complete Quest click on a quest of that name, which asks for cost (nil: the client does not say).
local function complete(w, title, cost)
  w.api.GetTitleText = function() return title end
  w.api.GetQuestMoneyToGet = function() return cost end
  w.hooks.GetQuestReward(1)
end

test("quest cost: the money a quest asks for is a quest cost, named after the quest", function()
  local w = world()
  for _ = 1, 3 do
    complete(w, "More Sparklematic Action", 300)
    w:pay(-300)
    w:fire("QUEST_TURNED_IN", 2953, 0, 0)
    w:wait(14)
  end
  local e = w:events("questcost")
  eq(#e, 3)
  eq({ e[1].d, e[1].ch }, { -300, "More Sparklematic Action" })
  eq(#w:events("other"), 0)
  eq(w:session().cash.out.questcost["More Sparklematic Action"][0][1], -900)
end)

test("quest cost: a client that does not tell the price files it the same", function()
  local w = world()
  complete(w, "The Sparklematic 5200!", nil)
  w:pay(-300)
  eq(w:events("questcost")[1].d, -300)
end)

test("quest cost: a turn-in with no click seen has no name", function()
  local w = world()
  complete(w, "An older quest", 300)
  w:wait(60)
  w:fire("QUEST_TURNED_IN", 2953, 0, 0)
  w:pay(-300)
  local e = w:events("questcost")[1]
  eq({ e.d, e.ch }, { -300, nil })
end)

test("quest cost: a repair or a purchase right after a turn-in stays what it is", function()
  local w = world()
  complete(w, "A quest", 0)
  w:fire("QUEST_TURNED_IN", 5, 0, 0)
  w:fire("MERCHANT_SHOW")
  w.hooks.RepairAllItems()
  w:pay(-120)
  w:fire("MERCHANT_CLOSED")
  eq(w:events("repair")[1].d, -120)
  eq(#w:events("questcost"), 0)
end)

test("quest cost: a flight or a bank slot right after a turn-in stays what it is", function()
  local w = world(20000)
  complete(w, "A quest", 0)
  w:fire("TAXIMAP_OPENED")
  w.hooks.TakeTaxiNode(1)
  w:fire("TAXIMAP_CLOSED")
  w:pay(-99)
  eq(w:events("flight")[1].d, -99)
  w:wait(20)
  complete(w, "A quest", 0)
  w:fire("BANKFRAME_OPENED")
  w:pay(-1000)
  eq(w:events("bankslot")[1].d, -1000)
  eq(#w:events("questcost"), 0)
end)

test("quest cost: the probe says what the client gave for the name and the price", function()
  local w = world()
  w.ns.state.probe = true
  complete(w, "A quest", 300)
  local p = w:db().probe
  truthy(p[#p]:find("quest reward asked for: A quest, takes 300", 1, true), p[#p])
  complete(w, nil, nil)
  truthy(p[#p]:find("quest reward asked for: ?, takes ?", 1, true), p[#p])
  w:fire("QUEST_ACCEPTED", 92415)
  truthy(p[#p]:find("quest accepted", 1, true), p[#p])
end)

test("quest cost: with a merchant open, a charge of the quest's own price is the quest's", function()
  local w = world()
  w:fire("MERCHANT_SHOW")
  complete(w, "A quest", 300)
  w:pay(-300)
  eq(w:events("questcost")[1].d, -300)
end)

test("quest cost: quest gold is still income", function()
  local w = world()
  complete(w, "A quest", 0)
  w:pay(250)
  eq(w:events("quest")[1].d, 250)
end)

test("bank slots: money taken while the bank is open is a bank slot", function()
  local w = world(20000)
  w:fire("BANKFRAME_OPENED")
  w:wait(5)
  w:pay(-10000)
  w:fire("BANKFRAME_CLOSED")
  eq(w:events("bankslot")[1].d, -10000)
  eq(#w:events("other"), 0)
  w:pay(-7)
  eq(w:events("other")[1].d, -7, "the bank closed: no longer")
end)

test("bank slots: gold put in the warband bank is still a transfer", function()
  local w = new_world({ client = "retail", money = 20000 })
  w:login()
  w:wait(15)
  w:fire("BANKFRAME_OPENED")
  w.hooks.DepositMoney(w.api.Enum.BankType.Account, 5000)
  w:pay(-5000)
  eq(w:events("transfer")[1].d, -5000)
  eq(#w:events("bankslot"), 0)
end)

local function origin(w, id)
  local e = (w:char().tally.bags[id] or {})[1] or {}
  return { e.o, e.est }
end

test("quest items: what a quest hands over as it is accepted is from the quest", function()
  local w = world()
  w:fire("QUEST_ACCEPTED", 92415)
  w:wait(1)
  w:add(LETTER, 1)
  eq(origin(w, LETTER), { "quest" })
end)

test("quest items: an item that lands between the click and the event too", function()
  local w = world()
  w.hooks.AcceptQuest()
  w:add(LETTER, 1)
  w:fire("QUEST_ACCEPTED", 92415)
  eq(origin(w, LETTER), { "quest" })
end)

test("quest items: loot is still the mob's, and an item long after is not the quest's", function()
  local w = world()
  w:fire("QUEST_ACCEPTED", 1)
  w.loot = { { id = WOOL, n = 1, guid = MOB } }
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
  w:add(WOOL, 1)
  w:fire("LOOT_CLOSED")
  eq(origin(w, WOOL), { "mob" })
  w:wait(30)
  w:add(159, 1)
  eq(origin(w, 159), { "unknown", true })
end)

test("quest items: something bought right after accepting is bought", function()
  local w = world()
  w.merchant[1] = { id = 159, price = 25, stack = 5 }
  w:fire("QUEST_ACCEPTED", 1)
  w:fire("MERCHANT_SHOW")
  w:buy(1)
  eq(origin(w, 159)[1], "bought")
end)

test("clients: the Accept click is hooked where the client has it", function()
  local w = world()
  local found
  for _, t in ipairs(w.ns.Events.HOOK_TARGETS) do if t.name == "AcceptQuest" then found = true end end
  truthy(found)
end)

-- What else brings gold or items right after a turn-in.
local LINEN, WATER = 2589, 159

-- One quest turned in that pays gold: the click, then its money and the event, in either order.
local function reward(w, gold, eventFirst)
  w.api.GetRewardMoney = function() return gold end
  complete(w, "A quest", 0)
  if eventFirst then w:fire("QUEST_TURNED_IN", 5, 0, gold) end
  if gold > 0 then w:pay(gold) end
  if not eventFirst then w:fire("QUEST_TURNED_IN", 5, 0, gold) end
end

local function lootCoin(w, copper)
  w.loot = { { n = 0, guid = MOB } }
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
  w:pay(copper)
  w:fire("LOOT_CLOSED")
end

local function gains(w)
  local out = {}
  for _, e in ipairs(w:db().events) do if e.d > 0 then out[#out + 1] = e.cat .. " " .. e.d end end
  return out
end

test("quest gold: a mob's coin right after the reward came is looted coin", function()
  for _, eventFirst in ipairs({ true, false }) do
    local w = world()
    reward(w, 250, eventFirst)
    w:wait(1)
    lootCoin(w, 7)
    eq(gains(w), { "quest 250", "loot 7" })
    eq(w:events("loot")[1].o, "mob")
  end
end)

test("quest gold: a mob's coin that comes before the reward is looted coin too", function()
  local w = world()
  w:fire("QUEST_TURNED_IN", 5, 0, 250) -- turned in out in the field: no click
  lootCoin(w, 7)
  w:pay(250)
  eq(gains(w), { "loot 7", "quest 250" })
end)

test("quest gold: a mob's coin after a quest that pays nothing is looted coin", function()
  local w = world()
  reward(w, 0)
  w:wait(1)
  lootCoin(w, 7)
  eq(gains(w), { "loot 7" })
end)

test("quest gold: a sale right after a turn-in is a sale, and its items are gone", function()
  local w = world()
  w:fire("BANKFRAME_OPENED")
  w:fire("BANKFRAME_CLOSED")
  w:add(LINEN, 5)
  reward(w, 250)
  w:wait(1)
  w:fire("MERCHANT_SHOW")
  w:sell(LINEN)
  w:fire("MERCHANT_CLOSED")
  eq(gains(w), { "quest 250", "vendor 65" })
  eq(w:char().tally.bags[LINEN], nil)
end)

test("quest gold: with a merchant open and sales waiting, the reward is still the quest's", function()
  local w = world()
  w:add(LINEN, 5)
  w:fire("MERCHANT_SHOW")
  w.hooks.UseContainerItem(0, w:slotOf(LINEN))
  reward(w, 250)
  w:pay(65)
  eq(gains(w), { "quest 250", "vendor 65" })
end)

test("quest gold: two quests turned in before either pays, apart or in one change", function()
  local w = world()
  w:fire("QUEST_TURNED_IN", 5, 0, 250)
  w:fire("QUEST_TURNED_IN", 6, 0, 100)
  w:pay(100)
  w:pay(250)
  eq(gains(w), { "quest 100", "quest 250" })

  local w2 = world()
  w2:fire("QUEST_TURNED_IN", 5, 0, 250)
  w2:fire("QUEST_TURNED_IN", 6, 0, 100)
  w2:pay(350)
  lootCoin(w2, 7)
  eq(gains(w2), { "quest 350", "loot 7" })
end)

test("quest gold: an amount the client did not name is the quest's when nothing else explains it", function()
  local w = world()
  w:fire("QUEST_TURNED_IN", 5, 0, 250)
  w:pay(900)
  eq(gains(w), { "quest 900" })
  local w2 = world()
  complete(w2, "A quest", 0) -- no amount at all, and a merchant with nothing sold
  w2:fire("MERCHANT_SHOW")
  w2:pay(250)
  eq(gains(w2), { "quest 250" })
end)

test("quest items: something bought right after a turn-in is bought, at its price", function()
  local w = world()
  w.merchant[1] = { id = WATER, price = 25, stack = 5 }
  reward(w, 250)
  w:wait(1)
  w:fire("MERCHANT_SHOW")
  w:buy(1)
  local e = w:char().tally.bags[WATER][1]
  eq({ e.o, e.cost }, { "bought", 5 })
end)

test("quest items: with a merchant open, a reward nobody bought is still the quest's", function()
  local w = world()
  w:fire("MERCHANT_SHOW")
  reward(w, 250)
  w:add(WATER, 1)
  eq(origin(w, WATER), { "quest" })
end)

test("quest gold: another gain that comes first does not use up the quest's own", function()
  local w = world()
  w.api.IsInGroup = function() return true end
  w:fire("QUEST_TURNED_IN", 5, 0, 250)
  w:pay(7) -- a party member's kill: no window here says so
  w:pay(250)
  local e = w:events("quest")
  eq(e[#e].d, 250)
end)
