require("fake_wow")
local CLIENTS = { "forever", "retail", "mists", "era", "tbc" }

-- Wire against a client's globals; returns the set of "owner.name" it hooked ("name" for a global).
-- setup(api), if given, changes the client's globals first.
local function wired(client, setup)
  local w = new_world({ client = client })
  if setup then setup(w.api) end
  local hooked = {}
  w.api.hooksecurefunc = function(tbl, name)
    for k, v in pairs(w.api) do if v == tbl then hooked[k .. "." .. name] = true end end
    if tbl == w.api then hooked[name] = true end
  end
  w.api.CreateFrame = function() return { RegisterEvent = function() end, SetScript = function() end } end
  w.ns.Events.Wire()
  return hooked
end

test("clients: wiring hooks only what each client has", function()
  for _, c in ipairs(CLIENTS) do wired(c) end -- no error anywhere
  local era, mists = wired("era"), wired("mists")
  -- The real client has FulfillOrder; the crafter's commission comes by mail, so it is not hooked.
  local retail = wired("retail", function(api) api.C_CraftingOrders.FulfillOrder = function() end end)
  truthy(era.PostAuction and not era["C_AuctionHouse.PostItem"], "era: legacy posting")
  truthy(retail["C_AuctionHouse.PostItem"] and not retail.PostAuction, "retail: modern posting")
  truthy(not mists["C_Bank.DepositMoney"], "mists has no warband bank")
  truthy(retail["C_CraftingOrders.PlaceNewOrder"], "retail: crafting orders")
  eq(retail["C_CraftingOrders.FulfillOrder"], nil, "FulfillOrder is not hooked")
end)

test("clients: the Complete Quest click is hooked on every client", function()
  for _, c in ipairs(CLIENTS) do truthy(wired(c).GetQuestReward, c) end
end)

test("clients: a vendor buyback is hooked on every client", function()
  for _, c in ipairs(CLIENTS) do truthy(wired(c).BuybackItem, c) end
end)

-- Another addon's global of the same name is not the client's C_Bank/C_AuctionHouse/C_CraftingOrders
-- function: a target with an owner is hooked in that table or not at all.
test("clients: a target's owner missing never falls back to a same-named global", function()
  local function plant(api)
    local function noop() end
    api.DepositMoney, api.WithdrawMoney, api.PostItem, api.PostCommodity = noop, noop, noop, noop
    api.PlaceNewOrder, api.SellAllJunkItems = noop, noop
  end
  for _, c in ipairs({ "era", "mists" }) do
    local h = wired(c, plant)
    for _, name in ipairs({ "DepositMoney", "WithdrawMoney", "PostItem", "PostCommodity", "PlaceNewOrder", "SellAllJunkItems" }) do
      eq(h[name], nil, c .. ": bare " .. name)
    end
  end
end)

test("clients: a vendor sale records on every client", function()
  for _, c in ipairs(CLIENTS) do
    local w = new_world({ client = c, money = 0 })
    w:login(); w:add(2589, 5)
    w:fire("MERCHANT_SHOW"); w:sell(2589); w:fire("MERCHANT_CLOSED")
    eq(w:events("vendor")[1].d, 65, c)
  end
end)

-- Real values the client marks secret: read as they are, the herbing spell and the creature GUID
-- would place the herbs for sure; through plain() they are unknown, so the herbs are a guess.
test("clients: retail secret values are ignored", function()
  local w = new_world({ client = "retail", money = 0 })
  local GUID = "Creature-0-3767-0-12-1234-0000ABCDEF"
  w.api.issecretvalue = function(v) return v == GUID or v == 2366 end
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, 2366)
  eq(w.ns.state.lastCast, nil, "a secret spell ID is not stored")
  eq(w.ns.state.lastSpell, nil)
  w.loot = { { id = 765, n = 2, guid = GUID } }
  w:fire("LOOT_READY", false); w:add(765, 2); w:fire("LOOT_CLOSED")
  eq(w:char().tally.bags[765][1].est, true, "unreadable source: a guess, no error")
end)

-- Retail and Forever name their containers in Enum.BagIndex. The classic clients' generated Enum
-- has bank numbers their own bank frame does not use (BankBag_1 = 6, ReagentBag = 5): there the bank
-- is BANK_CONTAINER plus NUM_BAG_SLOTS + 1 .. NUM_BAG_SLOTS + NUM_BANKBAGSLOTS.
test("clients: carried, bank and warband containers on each client", function()
  local function ids(c)
    local w = new_world({ client = c })
    local B = w.ns.Bags
    return B.BagIDs(w.api), B.BankIDs(w.api), B.AccountIDs(w.api)
  end
  local function range(a, b, first)
    local t = first and { first } or {}
    for i = a, b do t[#t + 1] = i end
    return t
  end
  for _, c in ipairs({ "retail", "forever" }) do
    local bags, bank, warband = ids(c)
    eq(bags, range(0, 5), c)
    eq(bank, range(6, 14), c .. ": CharacterBankTab_1..9")
    eq(warband, range(15, 23), c .. ": AccountBankTab_1..9")
  end
  local bags, bank, warband = ids("era")
  eq(bags, range(0, 4), "era: the generated ReagentBag (5) is the bank's first bag")
  eq(bank, range(5, 10, -1), "era: six bank bags")
  eq(warband, {}, "era: no warband bank")
  for _, c in ipairs({ "tbc", "mists" }) do
    bags, bank, warband = ids(c)
    eq(bags, range(0, 4), c)
    eq(bank, range(5, 11, -1), c .. ": seven bank bags")
    eq(warband, {}, c)
  end
  for _, c in ipairs(CLIENTS) do
    local seen = {}
    local b1, b2, b3 = ids(c)
    for _, list in ipairs({ b1, b2, b3 }) do
      for _, id in ipairs(list) do
        eq(seen[id], nil, c .. ": bag " .. id .. " in two sets")
        seen[id] = true
      end
    end
  end
end)

test("clients: a classic reagent bag outside the bank's bags is carried", function()
  local w = new_world({ client = "mists" })
  w.api.Enum.BagIndex.ReagentBag = 20
  eq(w.ns.Bags.BagIDs(w.api), { 0, 1, 2, 3, 4, 20 })
end)
