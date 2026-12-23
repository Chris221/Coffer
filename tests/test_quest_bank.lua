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
