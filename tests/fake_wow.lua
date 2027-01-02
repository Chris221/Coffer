-- A small fake WoW client for the event tests: one bag, money, a clock with C_Timer.After, a
-- merchant, a mailbox, a loot window, a trade window and (Retail and Forever) one warband bank
-- tab. Each new_world()
-- loads a fresh copy of the addon (state is file-local) and points ns.Events.api at the fake.
-- Drive it with w:fire(event, ...); call the hook handlers directly through w.hooks (the game
-- would call them via hooksecurefunc, i.e. right after the real function ran and before the
-- server answered).

local FILES = { "Locale", "Core", "Origin", "Tally", "Craft", "Money", "Sessions", "Alts", "Chars", "Query", "Log", "Sales", "Wealth", "Records", "Farm", "Drops", "Board", "Share", "Bags", "Report", "Events", "Comm", "Hooks" }

local ITEMS = {
  [765] = { name = "Silverleaf", class = 7, sub = 9, quality = 1, sell = 5 },
  [2589] = { name = "Linen Cloth", class = 7, sub = 5, quality = 1, sell = 13 },
  [159] = { name = "Refreshing Spring Water", class = 0, sub = 5, quality = 1, sell = 1 },
  [4470] = { name = "Simple Wood", class = 7, sub = 11, quality = 1, sell = 5 },
  [2318] = { name = "Light Leather", class = 7, sub = 6, quality = 1, sell = 15 },
  [4865] = { name = "Ruined Pelt", class = 15, sub = 0, quality = 0, sell = 3 },
  [122270] = { name = "WoW Token", class = 15, sub = 0, quality = 8, sell = 0 },
  [13057] = { name = "Bloodpike", class = 2, sub = 6, quality = 3, sell = 5382 },
  [2320] = { name = "Coarse Thread", class = 7, sub = 5, quality = 1, sell = 2 },
  [2592] = { name = "Wool Cloth", class = 7, sub = 5, quality = 1, sell = 33 },
  [2997] = { name = "Bolt of Woolen Cloth", class = 7, sub = 5, quality = 1, sell = 100 },
  [4313] = { name = "Red Woolen Boots", class = 4, sub = 1, quality = 2, sell = 220 },
  [6260] = { name = "Blue Dye", class = 7, sub = 11, quality = 1, sell = 12 },
  [4632] = { name = "Ornate Bronze Lockbox", class = 15, sub = 0, quality = 2, sell = 0 },
  [16882] = { name = "Battered Junkbox", class = 15, sub = 0, quality = 1, sell = 0 },
  [5523] = { name = "Small Barnacled Clam", class = 15, sub = 0, quality = 1, sell = 16 },
  [2321] = { name = "Fine Thread", class = 7, sub = 5, quality = 1, sell = 25 },
}

local unpack = unpack or table.unpack

-- The maps C_Map knows: the world, two continents, three zones, a cave in one and a cave below that, and a
-- dungeon's two floors (one map group).
local MAPS = {
  [947] = { mapID = 947, name = "Azeroth", mapType = 1, parentMapID = 946 },
  [1414] = { mapID = 1414, name = "Kalimdor", mapType = 2, parentMapID = 947 },
  [1415] = { mapID = 1415, name = "Eastern Kingdoms", mapType = 2, parentMapID = 947 },
  [1448] = { mapID = 1448, name = "Felwood", mapType = 3, parentMapID = 1414 },
  [1440] = { mapID = 1440, name = "Ashenvale", mapType = 3, parentMapID = 1414 },
  [1436] = { mapID = 1436, name = "Westfall", mapType = 3, parentMapID = 1415 },
  [9001] = { mapID = 9001, name = "Shadow Hold", mapType = 5, parentMapID = 1448 },
  [9002] = { mapID = 9002, name = "Shadow Hold Depths", mapType = 5, parentMapID = 9001 },
  [291] = { mapID = 291, name = "The Deadmines", mapType = 4, parentMapID = 52 },
  [292] = { mapID = 292, name = "The Deadmines", mapType = 4, parentMapID = 52 },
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

-- Enum.BagIndex as each client generates it (Gethe/wow-ui-source BagIndexConstants.lua). Live and
-- forever: CharacterBankTab_1..9 = 6..14, AccountBankTab_1..9 = 15..23. The classic branches (Era,
-- TBC Anniversary, Mists) list BankBag_1..7 = 6..12 and AccountBankTab_1..5 = 13..17, but their own
-- bank frame counts NUM_BAG_SLOTS + 1 .. NUM_BAG_SLOTS + NUM_BANKBAGSLOTS after BANK_CONTAINER.
local function bagIndex(modern)
  local e = { Backpack = 0, Bag_1 = 1, Bag_2 = 2, Bag_3 = 3, Bag_4 = 4, ReagentBag = 5 }
  if modern then
    e.Keyring, e.Characterbanktab, e.Accountbanktab = -1, -2, -3
    for i = 1, 9 do e["CharacterBankTab_" .. i] = 5 + i; e["AccountBankTab_" .. i] = 14 + i end
  else
    e.Accountbanktab, e.Bankbag, e.Reagentbank, e.Keyring, e.Bank = -5, -4, -3, -2, -1
    for i = 1, 7 do e["BankBag_" .. i] = 5 + i end
    for i = 1, 5 do e["AccountBankTab_" .. i] = 12 + i end
  end
  return e
end

function client_api(name)
  local a = {
    CreateFrame = function() return { RegisterEvent = noop, SetScript = noop } end,
    hooksecurefunc = noop, ChatFrame_AddMessageEventFilter = noop,
    C_Container = fns({ "UseContainerItem" }),
    BuyMerchantItem = noop, PickupMerchantItem = noop, BuybackItem = noop, RepairAllItems = noop, TakeInboxMoney = noop,
    TakeInboxItem = noop, AutoLootMailItem = noop, SetSendMailMoney = noop, SendMail = noop,
    TakeTaxiNode = noop, BuyTrainerService = noop, GetQuestReward = noop, AcceptQuest = noop,
  }
  local function modernAH()
    a.C_AuctionHouse = fns({ "PostItem", "PostCommodity", "ConfirmPostItem", "ConfirmPostCommodity",
      "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase", "PlaceBid", "CancelAuction" })
  end
  local function guildBank() a.DepositGuildBankMoney = noop; a.WithdrawGuildBankMoney = noop end
  local function legacyAH() a.PostAuction = noop; a.GetAuctionSellItemInfo = noop; a.PlaceAuctionBid = noop end
  local function classicBags(bankBags)
    a.Enum = { BagIndex = bagIndex(false) }
    a.NUM_BAG_SLOTS, a.NUM_BANKBAGSLOTS, a.BANK_CONTAINER = 4, bankBags, -1
  end
  if name == "forever" or name == "retail" then
    modernAH(); guildBank()
    a.C_MerchantFrame = fns({ "SellAllJunkItems" })
    a.C_Bank = fns({ "DepositMoney", "WithdrawMoney" })
    a.C_CraftingOrders = fns({ "PlaceNewOrder" })
    a.Enum = { BankType = { Character = 0, Guild = 1, Account = 2 }, BagIndex = bagIndex(true) }
    if name == "retail" then a.issecretvalue = function() return false end end
  elseif name == "mists" then
    modernAH(); guildBank(); classicBags(7)
  elseif name == "era" then
    legacyAH(); classicBags(6)
  elseif name == "tbc" then
    legacyAH(); guildBank(); classicBags(7)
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
    sold = {},       -- the merchant's buyback list, oldest first: index -> { id, n, price }
    inbox = {},      -- index -> { sender, subject, money, cod, invoice = {...}, items = { {id, n} } }
    loot = {},       -- slot -> { id = nil for coin, n, guid }
    send = {},       -- attachment index -> { id, n }
    tradeOut = {}, tradeIn = {}, tradePartner = nil,
    worn = {},       -- equipment slot -> itemID
    -- The warband bank's first tab, bag 15 (AccountBankTab_1; Retail and Forever only): slot ->
    -- { id, n }. Pass opts.warband to share one between worlds, as one account's characters do.
    warband = opts.warband or {},
    containers = {}, -- any other bag ID -> { slots, items = slot -> { id, n } }: see w:container
    timers = {},     -- C_Timer.After callbacks waiting: { at, fn }; w:wait fires them when due
    map = 1448,      -- the player's map (C_Map.GetBestMapForUnit); a test may set w.class and w.level
    -- w.spot = { on = mapID, x, y, map = mapID }, or a list of them: where the player stands on map
    -- `on`, and the map C_Map.GetMapInfoAtPosition finds there. w.instance = { name, type, id }: the instance the
    -- player is in (IsInInstance, GetInstanceInfo); nil outside one.
  }
  local hasWarband = opts.client == "retail" or opts.client == "forever"
  local WARBAND_TAB, WARBAND_SLOTS = 15, 98

  w.units = {} -- unit -> { guid, name }, read by UnitGUID and UnitName
  local api = { CofferDB = opts.db }
  w.api = api
  api.GetTime = function() return w.clock end
  api.GetLocale = function() return opts.locale or "enUS" end
  api.InCombatLockdown = function() return w.inCombat == true end
  api.time = function() return 1700000000 + math.floor(w.clock) end
  api.GetMoney = function() return w.money end
  api.UnitName = function(unit)
    if unit == "player" then return w.name end
    if unit == "NPC" then return w.tradePartner end
    local u = w.units[unit]
    return u and u.name
  end
  api.UnitGUID = function(unit)
    local u = w.units[unit]
    return u and u.guid
  end
  api.GetSubZoneText = function() return w.subzone or "" end
  api.GetRealmName = function() return w.realm end
  api.UnitIsAFK = function() return false end
  api.UnitIsDead = function(unit)
    local u = w.units[unit]
    if u then return u.dead end
  end
  api.UnitClass = function() return "Druid", w.class or "DRUID", 11 end
  api.UnitLevel = function() return w.level or 60 end
  api.C_Map = {
    GetBestMapForUnit = function() return w.map end,
    GetMapInfo = function(id) return MAPS[id] end,
    GetMapGroupID = function(id) return (id == 291 or id == 292) and 7 or nil end,
    GetMapGroupMembersInfo = function(g) if g == 7 then return { { mapID = 292 }, { mapID = 291 } } end end,
    -- A position as the game gives one: a vector with x and y fields and GetXY.
    GetPlayerMapPosition = function(id, unit)
      local s = unit == "player" and w:spotOn(id)
      if s then return { x = s.x, y = s.y, GetXY = function(v) return v.x, v.y end } end
    end,
    GetMapInfoAtPosition = function(id, x, y)
      local s = w:spotOn(id)
      if s and x == s.x and y == s.y then return MAPS[s.map] end
    end,
  }
  -- Outside an instance the game names the continent and gives type "none".
  api.IsInInstance = function()
    if w.instance then return true, w.instance.type end
    return false, "none"
  end
  api.GetInstanceInfo = function()
    local i = w.instance
    if i then return i.name, i.type, 1, "Normal", 5, 0, false, i.id, 5, nil end
    return "Kalimdor", "none", 0, "", 0, 0, false, 1, 0, nil
  end
  api.C_Timer = {
    After = function(delay, fn) w.timers[#w.timers + 1] = { at = w.clock + delay, fn = fn } end,
  }
  api.GetInventoryItemID = function(unit, slot) if unit == "player" then return w.worn[slot] end end

  local function container(bag)
    if bag == 0 then return w.bag, 32 end
    if hasWarband and bag == WARBAND_TAB then return w.warband, WARBAND_SLOTS end
    local c = w.containers[bag]
    if c then return c.items, c.slots end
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

  api.GetNumBuybackItems = function() return #w.sold end
  api.GetBuybackItemInfo = function(i)
    local b = w.sold[i]
    if b then return ITEMS[b.id].name, 0, b.price, b.n, 0, true end
  end
  api.GetBuybackItemLink = function(i)
    return w.sold[i] and "|cffffffff|Hitem:" .. w.sold[i].id .. "::::::::20:::::::|h[" .. ITEMS[w.sold[i].id].name .. "]|h|r"
  end

  api.GetInboxHeaderInfo = function(i)
    local m = w.inbox[i]
    if m then return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, 30, m.items ~= nil end
  end
  -- name, item ID, texture, count: like the client, nil once the attachment is gone.
  api.GetInboxItem = function(i, a)
    local it = w.inbox[i] and w.inbox[i].items and w.inbox[i].items[a]
    if it then return ITEMS[it.id] and ITEMS[it.id].name, it.id, nil, it.n end
  end
  api.GetInboxInvoiceInfo = function(i)
    local v = w.inbox[i] and w.inbox[i].invoice
    if v then return v.type, v.name, "Buyer", v.bid, v.bid, v.deposit, v.cut, 0, 0, 0, v.count end
  end
  api.GetSendMailMoney = function() return w.sendMoney or 0 end
  -- Trainer rows (index -> { name, sub, cost }) and flight destinations (index -> name). A row with
  -- no cost reads as the client giving none.
  w.trainer, w.taxiNames = {}, {}
  api.GetTrainerServiceInfo = function(i)
    local t = w.trainer[i]
    if t then return t.name, "available", 0, 1, t.sub end
  end
  api.GetTrainerServiceCost = function(i)
    local t = w.trainer[i]
    if t and t.cost then return t.cost, 0, 0 end
  end
  api.TaxiNodeName = function(i) return w.taxiNames[i] end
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
    if l and l.sources then return unpack(l.sources) end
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

  -- The auction house's own lists: w.auctions (auctionID -> { id }) for a modern bid, w.browse
  -- (index -> { id, count }) for a legacy one, w.owned ({ OwnedAuctionInfo }) for the player's own.
  w.auctions, w.browse, w.owned = {}, {}, {}
  if api.C_AuctionHouse then
    api.C_AuctionHouse.GetAuctionInfoByID = function(id)
      local a = w.auctions[id]
      if a then return { itemKey = { itemID = a.id } } end
    end
    api.C_AuctionHouse.GetNumOwnedAuctions = function() return #w.owned end
    api.C_AuctionHouse.GetOwnedAuctionInfo = function(i) return w.owned[i] end
  end
  if api.PostAuction then
    api.GetAuctionItemInfo = function(list, i)
      local b = list == "list" and w.browse[i]
      if not b then return nil end
      return ITEMS[b.id].name, 0, b.count, 1, true, 1, "", 0, 0, 0, 0, false, nil, "Seller", nil, 0, b.id, true
    end
  end

  -- The warband bank's gold (Retail and Forever): w.warbandMoney, nil unless a test sets it. Only
  -- the account bank type answers, as in the game.
  if api.C_Bank then
    api.C_Bank.FetchDepositedMoney = function(kind)
      if kind == api.Enum.BankType.Account then return w.warbandMoney end
    end
  end

  ns.Events.api = api

  function w:fire(event, ...) return ns.Events.Dispatch(event, ...) end
  -- Time passes. C_Timer.After callbacks that come due fire in order, each at its own time.
  function w:wait(dt)
    local target = self.clock + dt
    while true do
      local due
      for i, t in ipairs(self.timers) do
        if t.at <= target and (not due or t.at < self.timers[due].at) then due = i end
      end
      if not due then break end
      local t = table.remove(self.timers, due)
      self.clock = math.max(self.clock, t.at)
      t.fn()
    end
    self.clock = target
  end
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
  -- Another container (a character bank tab, the classic bank or one of its bags, another warband
  -- tab) with this many slots; returns its slot table.
  function w:container(bag, slots)
    self.containers[bag] = { slots = slots, items = {} }
    return self.containers[bag].items
  end
  -- Move n of an item from one container to another (one slot per item id in each); both sides
  -- change before the client settles once. Bag 0 is the bag, bag 15 the warband bank's first tab.
  function w:move(id, n, from, to)
    local src, srcSlots = container(from)
    local dst, dstSlots = container(to)
    local function slotOf(t, max)
      for slot = 1, max do if t[slot] and t[slot].id == id then return slot end end
    end
    local s = slotOf(src, srcSlots)
    src[s].n = src[s].n - n
    if src[s].n <= 0 then src[s] = nil end
    local d = slotOf(dst, dstSlots)
    if d then
      dst[d].n = dst[d].n + n
    else
      for slot = 1, dstSlots do
        if not dst[slot] then dst[slot] = { id = id, n = n }; break end
      end
    end
    self:fire("BAG_UPDATE_DELAYED")
  end
  -- Move n of an item from the bag into the warband bank, or back.
  function w:deposit(id, n) self:move(id, n, 0, WARBAND_TAB) end
  function w:withdraw(id, n) self:move(id, n, WARBAND_TAB, 0) end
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
    self.sold[#self.sold + 1] = { id = id, n = n, price = ITEMS[id].sell * n }
    self:pay(ITEMS[id].sell * n)
    self:fire("BAG_UPDATE_DELAYED")
  end
  -- Buy back row i of the merchant's list (the newest by default). bagFirst: the item lands before
  -- its money moves.
  function w:buyback(i, bagFirst)
    i = i or #self.sold
    self.hooks.BuybackItem(i)
    local b = table.remove(self.sold, i)
    if bagFirst then self:add(b.id, b.n) end
    self:pay(-b.price)
    if not bagFirst then self:add(b.id, b.n) end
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
  -- Buy merchant row i once: one stack, the way a right-click does.
  function w:buy(i)
    local m = self.merchant[i]
    self.hooks.BuyMerchantItem(i)
    self:pay(-m.price)
    self:add(m.id, m.stack)
  end
  -- Recorded events for this db, optionally filtered by category.
  -- The spot (w.spot, one or a list) on map id, or nil.
  function w:spotOn(id)
    local spots = self.spot
    if spots and spots.on then spots = { spots } end
    for _, s in ipairs(spots or {}) do
      if s.on == id then return s end
    end
  end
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
