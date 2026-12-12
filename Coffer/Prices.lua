-- Market prices for loot still in the bags, from GoldCap when it is installed (never required).
-- GoldCap.GetValue is GoldCap's public API for other addons; its saved data is private and is
-- never read. Without GoldCap every price is nil and the window looks as it always did.
local _, ns = ...
local Prices = {}
ns.Prices = Prices

local function api()
  local gc = _G.GoldCap
  if type(gc) == "table" and type(gc.GetValue) == "function" then return gc end
end

-- Whether a price source is there at all.
function Prices.Available()
  return api() ~= nil
end

-- One unit of itemID in whole copper: GoldCap's headline value, else its cheapest lot; nil when
-- GoldCap is missing, has no price, or errors.
function Prices.Value(itemID)
  local gc = api()
  if not gc then return nil end
  local ok, value, cheapest = pcall(gc.GetValue, itemID)
  if not ok then return nil end
  local v = value or cheapest
  if type(v) == "number" and v > 0 then return math.floor(v) end
  return nil
end
