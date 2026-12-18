-- Market prices for loot still in the bags, from auction addons when they are installed (never
-- required): GoldCap, Auctionator, TradeSkillMaster and Auctioneer, asked in that order, and the
-- first real price wins. Each is asked through its public API for other addons; no addon's saved
-- data is read. Without any of them every price is nil and the window looks as it always did.
local _, ns = ...
local Prices = {}
ns.Prices = Prices

-- A positive price in whole copper, else nil.
local function copper(v)
  if type(v) == "number" and v > 0 then return math.floor(v) end
end

local SOURCES = {
  -- GoldCap: its headline value, else its cheapest lot.
  {
    api = function()
      local gc = _G.GoldCap
      if type(gc) == "table" and type(gc.GetValue) == "function" then return gc.GetValue end
    end,
    value = function(getValue, itemID)
      local value, cheapest = getValue(itemID)
      return copper(value) or copper(cheapest)
    end,
  },
  -- Auctionator: the last price it scanned. The caller ID is this addon's name.
  {
    api = function()
      local a = _G.Auctionator
      local v1 = type(a) == "table" and type(a.API) == "table" and a.API.v1
      if type(v1) == "table" and type(v1.GetAuctionPriceByItemID) == "function" then
        return v1.GetAuctionPriceByItemID
      end
    end,
    value = function(getPrice, itemID)
      return copper(getPrice("Coffer", itemID))
    end,
  },
  -- TradeSkillMaster: AuctionDB's market value, else its minimum buyout. TSM raises an error on
  -- anything it does not like, so each source is tried on its own.
  {
    api = function()
      local tsm = rawget(_G, "TSM_API")
      if type(tsm) == "table" and type(tsm.GetCustomPriceValue) == "function" then
        return tsm.GetCustomPriceValue
      end
    end,
    value = function(getValue, itemID)
      local itemString = "i:" .. itemID
      for _, source in ipairs({ "DBMarket", "DBMinBuyout" }) do
        local ok, v = pcall(getValue, source, itemString)
        if ok and copper(v) then return copper(v) end
      end
    end,
  },
  -- Auctioneer: its market value from all its stat modules. It takes an item ID, and returns
  -- the value in copper first (then how often it was seen).
  {
    api = function()
      local auc = _G.AucAdvanced
      local api = type(auc) == "table" and auc.API
      if type(api) == "table" and type(api.GetMarketValue) == "function" then
        return api.GetMarketValue
      end
    end,
    value = function(getMarketValue, itemID)
      return copper((getMarketValue(itemID)))
    end,
  },
}

-- Whether any price source is there at all.
function Prices.Available()
  for _, s in ipairs(SOURCES) do
    if s.api() then return true end
  end
  return false
end

-- One unit of itemID in whole copper from the first source that has a price; nil when none
-- is installed, none has a price, or they error.
function Prices.Value(itemID)
  for _, s in ipairs(SOURCES) do
    local fn = s.api()
    if fn then
      local ok, v = pcall(s.value, fn, itemID)
      if ok and v then return v end
    end
  end
  return nil
end
