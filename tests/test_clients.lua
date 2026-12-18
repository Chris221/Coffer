require("fake_wow")
local CLIENTS = { "forever", "retail", "mists", "era", "tbc" }

-- Wire against a client's globals; returns the set of "owner.name" it hooked.
local function wired(client)
  local w = new_world({ client = client })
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
  local era, retail, mists = wired("era"), wired("retail"), wired("mists")
  truthy(era.PostAuction and not era["C_AuctionHouse.PostItem"], "era: legacy posting")
  truthy(retail["C_AuctionHouse.PostItem"] and not retail.PostAuction, "retail: modern posting")
  truthy(not mists["C_Bank.DepositMoney"], "mists has no warband bank")
end)

test("clients: a vendor sale records on every client", function()
  for _, c in ipairs(CLIENTS) do
    local w = new_world({ client = c, money = 0 })
    w:login(); w:add(2589, 5)
    w:fire("MERCHANT_SHOW"); w:sell(2589); w:fire("MERCHANT_CLOSED")
    eq(w:events("vendor")[1].d, 65, c)
  end
end)

test("clients: retail secret values are ignored", function()
  local w = new_world({ client = "retail", money = 0 })
  local SECRET = {}
  w.api.issecretvalue = function(v) return v == SECRET end
  w:login()
  w:fire("UNIT_SPELLCAST_SUCCEEDED", "player", nil, SECRET)
  w.loot = { { id = 765, n = 2, guid = SECRET } }
  w:fire("LOOT_READY", false); w:add(765, 2); w:fire("LOOT_CLOSED")
  eq(w:char().tally.bags[765][1].est, true, "unreadable source: a guess, no error")
end)
