-- A small fake WoW client for the event tests: one bag, money, a clock, a merchant, a mailbox,
-- a loot window, a trade window and (Retail and Forever) one warband bank tab. Each new_world()
-- loads a fresh copy of the addon (state is file-local) and points ns.Events.api at the fake.
-- Drive it with w:fire(event, ...); call the hook handlers directly through w.hooks (the game
-- would call them via hooksecurefunc, i.e. right after the real function ran and before the
-- server answered).

local FILES = { "Core", "Origin", "Tally", "Money", "Sessions", "Alts", "Query", "Bags", "Events", "Hooks" }

local ITEMS = {
  [765] = { name = "Silverleaf", class = 7, sub = 9, quality = 1, sell = 5 },
  [2589] = { name = "Linen Cloth", class = 7, sub = 5, quality = 1, sell = 13 },
  [159] = { name = "Refreshing Spring Water", class = 0, sub = 5, quality = 1, sell = 1 },
  [4470] = { name = "Simple Wood", class = 7, sub = 11, quality = 1, sell = 5 },
  [2318] = { name = "Light Leather", class = 7, sub = 6, quality = 1, sell = 15 },
  [4865] = { name = "Ruined Pelt", class = 15, sub = 0, quality = 0, sell = 3 },
  [122270] = { name = "WoW Token", class = 15, sub = 0, quality = 8, sell = 0 },
  [13057] = { name = "Bloodpike", class = 2, sub = 6, quality = 3, sell = 5382 },
}

local function idOf(item)
  if type(item) == "number" then return item end
  if type(item) == "string" then return tonumber(item) or tonumber(item:match("item:(%d+)")) end
  return nil
end

-- The game globals each client has, as inert stubs: forever, retail, mists, era, tbc.
local function noop() end
local function fns(names)
  local t = {}
  for _, n in ipairs(names) do t[n] = noop end
  return t
end

function client_api(name)
  local a = {
    CreateFrame = function() return { RegisterEvent = noop, SetScript = noop } end,
    hooksecurefunc = noop, ChatFrame_AddMessageEventFilter = noop,
    C_Container = fns({ "UseContainerItem" }),
    BuyMerchantItem = noop, PickupMerchantItem = noop, RepairAllItems = noop, TakeInboxMoney = noop,
    TakeInboxItem = noop, AutoLootMailItem = noop, SetSendMailMoney = noop, SendMail = noop,
    TakeTaxiNode = noop,
  }
  local function modernAH()
    a.C_AuctionHouse = fns({ "PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity" })
  end
  local function guildBank() a.DepositGuildBankMoney = noop; a.WithdrawGuildBankMoney = noop end
  local function legacyAH() a.PostAuction = noop; a.GetAuctionSellItemInfo = noop end
  if name == "forever" or name == "retail" then
    modernAH(); guildBank()
    a.C_MerchantFrame = fns({ "SellAllJunkItems" })
    a.C_Bank = fns({ "DepositMoney", "WithdrawMoney" })
    a.C_CraftingOrders = fns({ "PlaceNewOrder", "FulfillOrder" })
    a.Enum = { BankType = { Character = 0, Guild = 1, Account = 2 },
      BagIndex = { AccountBankTab_1 = 12, AccountBankTab_2 = 13, AccountBankTab_3 = 14,
        AccountBankTab_4 = 15, AccountBankTab_5 = 16 } }
    if name == "retail" then a.issecretvalue = function() return false end end
  elseif name == "mists" then
    modernAH(); guildBank()
  elseif name == "era" then
    legacyAH()
  elseif name == "tbc" then
    legacyAH(); guildBank()
  else
    error("unknown client " .. tostring(name), 2)
  end
  return a
end

function new_world(opts)
  opts = opts or {}
  local ns = {}
  for _, f in ipairs(FILES) do load_addon(ns, "Coffer/" .. f .. ".lua") end

  local w = {
    ns = ns, items = ITEMS, hooks = ns.Events.hooks, clock = 1000, money = opts.money or 0,
    name = opts.name or "Mainy", realm = "Realm",
    bag = {},        -- slot -> { id, n, hasLoot }
    merchant = {},   -- index -> { id, price, stack }
    inbox = {},      -- index -> { sender, subject, money, cod, invoice = {...}, items = { {id, n} } }
    loot = {},       -- slot -> { id = nil for coin, n, guid }
    send = {},       -- attachment index -> { id, n }
    tradeOut = {}, tradeIn = {}, tradePartner = nil,
    worn = {},       -- equipment slot -> itemID
    -- The warband bank's first tab, bag 12 (Retail and Forever only): slot -> { id, n }. Pass
    -- opts.warband to share one between worlds, as one account's characters do.
    warband = opts.warband or {},
  }
  local hasWarband = opts.client == "retail" or opts.client == "forever"
  local WARBAND_TAB, WARBAND_SLOTS = 12, 98

  local api = { CofferDB = opts.db }
  w.api = api
  api.GetTime = function() return w.clock end
  api.time = function() return 1700000000 + math.floor(w.clock) end
  api.GetMoney = function() return w.money end
  api.UnitName = function(unit)
    if unit == "player" then return w.name end
    if unit == "NPC" then return w.tradePartner end
  end
  api.GetRealmName = function() return w.realm end
  api.UnitIsAFK = function() return false end
  api.GetInventoryItemID = function(unit, slot) if unit == "player" then return w.worn[slot] end end

  local function container(bag)
    if bag == 0 then return w.bag, 32 end
    if hasWarband and bag == WARBAND_TAB then return w.warband, WARBAND_SLOTS end
  end
  api.C_Container = {
    GetContainerNumSlots = function(bag)
      local _, slots = container(bag)
      return slots or 0
    end,
    GetContainerItemInfo = function(bag, slot)
      local slots = container(bag)
      local s = slots and slots[slot]
      if s then return { itemID = s.id, stackCount = s.n, hasLoot = s.hasLoot, quality = ITEMS[s.id].quality } end
    end,
  }
  api.GetItemInfoInstant = function(item)
    local id = idOf(item)
    local it = ITEMS[id]
    if not it then return nil end
    return id, "", "", "", 0, it.class, it.sub
  end
  api.GetItemInfo = function(item)
    local id = idOf(item)
    local it = ITEMS[id]
    if not it then return nil end
    return it.name, "item:" .. id, it.quality, 1, 1, "", "", 20, "", 0, it.sell
  end
  api.C_Item = {
    GetItemID = function(loc) return loc.id end,
    GetItemName = function(loc) return ITEMS[loc.id] and ITEMS[loc.id].name end,
  }

  api.GetMerchantItemID = function(i) return w.merchant[i] and w.merchant[i].id end
  api.GetMerchantItemInfo = function(i)
    local m = w.merchant[i]
    if m then return ITEMS[m.id].name, 0, m.price, m.stack end
  end

  api.GetInboxHeaderInfo = function(i)
    local m = w.inbox[i]
    if m then return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, m.items ~= nil end
  end
  api.GetInboxInvoiceInfo = function(i)
    local v = w.inbox[i] and w.inbox[i].invoice
    if v then return v.type, v.name, "Buyer", v.bid, v.bid, v.deposit, v.cut, 0, 0, 0, v.count end
  end
  api.GetSendMailMoney = function() return w.sendMoney or 0 end
  api.GetSendMailItem = function(i)
    local s = w.send[i]
    if s then return ITEMS[s.id].name, s.id, 0, s.n end
  end

  api.GetNumLootItems = function() return #w.loot end
  api.GetLootSlotLink = function(slot)
    local l = w.loot[slot]
    if l and l.id then return "item:" .. l.id end
  end
  api.GetLootSlotInfo = function(slot)
    local l = w.loot[slot]
    if l then return 0, l.id and ITEMS[l.id].name or "Coins", l.n, nil, l.id and ITEMS[l.id].quality or 0 end
  end
  api.GetLootSourceInfo = function(slot)
    local l = w.loot[slot]
    if l then return l.guid, l.n end
  end
  api.IsFishingLoot = function() return false end

  api.GetTradePlayerItemLink = function(i) return w.tradeOut[i] and ("item:" .. w.tradeOut[i].id) end
  api.GetTradePlayerItemInfo = function(i)
    local t = w.tradeOut[i]
    if t then return ITEMS[t.id].name, 0, t.n end
  end
  api.GetTradeTargetItemLink = function(i) return w.tradeIn[i] and ("item:" .. w.tradeIn[i].id) end
  api.GetTradeTargetItemInfo = function(i)
    local t = w.tradeIn[i]
    if t then return ITEMS[t.id].name, 0, t.n end
  end
  api.GetPlayerTradeMoney = function() return w.tradeMoneyOut or 0 end
  api.GetTargetTradeMoney = function() return w.tradeMoneyIn or 0 end

  -- A client profile fills in what the fake does not define (one level into shared tables).
  if opts.client then
    for k, v in pairs(client_api(opts.client)) do
      if api[k] == nil then
        api[k] = v
      elseif type(v) == "table" and type(api[k]) == "table" then
        for k2, v2 in pairs(v) do if api[k][k2] == nil then api[k][k2] = v2 end end
      end
    end
  end

  ns.Events.api = api

  function w:fire(event, ...) return ns.Events.Dispatch(event, ...) end
  function w:wait(dt) self.clock = self.clock + dt end
  function w:login(initial)
    self:fire("ADDON_LOADED", "Coffer")
    self:fire("PLAYER_ENTERING_WORLD", initial ~= false, false)
  end
  function w:db() return self.api.CofferDB end
  function w:key() return self.name .. "-" .. self.realm end
  function w:char() return self:db().chars[self:key()] end
  function w:session() return self.ns.state.session end
  function w:slotOf(id)
    for slot = 1, 32 do
      if self.bag[slot] and self.bag[slot].id == id then return slot end
    end
  end
  function w:count(id)
    local s = self:slotOf(id)
    return s and self.bag[s].n or 0
  end
  -- Put n of an item in the bag (one slot per item id) and let the client settle.
  function w:add(id, n, settle)
    local s = self:slotOf(id)
    if s then
      self.bag[s].n = self.bag[s].n + n
    else
      for slot = 1, 32 do
        if not self.bag[slot] then self.bag[slot] = { id = id, n = n }; break end
      end
    end
    if settle ~= false then self:fire("BAG_UPDATE_DELAYED") end
  end
  function w:remove(id, n, settle)
    local s = self:slotOf(id)
    self.bag[s].n = self.bag[s].n - n
    if self.bag[s].n <= 0 then self.bag[s] = nil end
    if settle ~= false then self:fire("BAG_UPDATE_DELAYED") end
  end
  -- Move n of an item from the bag into the warband bank (one slot per item id), or back; both
  -- sides change before the client settles once.
  local function warbandSlotOf(id)
    for slot = 1, WARBAND_SLOTS do
      if w.warband[slot] and w.warband[slot].id == id then return slot end
    end
  end
  function w:deposit(id, n)
    self:remove(id, n, false)
    local s = warbandSlotOf(id)
    if s then
      self.warband[s].n = self.warband[s].n + n
    else
      for slot = 1, WARBAND_SLOTS do
        if not self.warband[slot] then self.warband[slot] = { id = id, n = n }; break end
      end
    end
    self:fire("BAG_UPDATE_DELAYED")
  end
  function w:withdraw(id, n)
    local s = warbandSlotOf(id)
    self.warband[s].n = self.warband[s].n - n
    if self.warband[s].n <= 0 then self.warband[s] = nil end
    self:add(id, n)
  end
  -- Money changes by d copper; PLAYER_MONEY fires.
  function w:pay(d)
    self.money = self.money + d
    self:fire("PLAYER_MONEY")
  end
  -- Sell a whole stack at the open merchant the way the client does it.
  function w:sell(id)
    local slot = self:slotOf(id)
    local n = self.bag[slot].n
    self.hooks.UseContainerItem(0, slot)
    self:remove(id, n, false)
    self:pay(ITEMS[id].sell * n)
    self:fire("BAG_UPDATE_DELAYED")
  end
  -- Equip an item from the bag into an equipment slot, and take it off again (the client fires both events).
  function w:equip(id, slot)
    self:remove(id, 1, false)
    self.worn[slot] = id
    self:fire("PLAYER_EQUIPMENT_CHANGED", slot, false)
    self:fire("BAG_UPDATE_DELAYED")
  end
  function w:unequip(slot)
    local id = self.worn[slot]
    self.worn[slot] = nil
    self:add(id, 1, false)
    self:fire("PLAYER_EQUIPMENT_CHANGED", slot, true)
    self:fire("BAG_UPDATE_DELAYED")
  end
  -- Buy merchant row i once.
  function w:buy(i)
    local m = self.merchant[i]
    self.hooks.BuyMerchantItem(i, 1)
    self:pay(-m.price)
    self:add(m.id, m.stack)
  end
  -- Recorded events for this db, optionally filtered by category.
  function w:events(cat)
    local out = {}
    for _, e in ipairs(self:db().events) do
      if not cat or e.cat == cat then out[#out + 1] = e end
    end
    return out
  end
  function w:recordedSum()
    local s = 0
    for _, e in ipairs(self:db().events) do s = s + e.d end
    return s
  end
  return w
end
