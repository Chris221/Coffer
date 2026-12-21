local _, ns = ...

-- The AH Sales tab: what was sold on the auction house in the window's range, one line per item,
-- with each item's dated sales a click away. Sorted by gold, or by newest sale (a click on the top
-- line, saved as db.ui.salesSort). The rows come from Sales.View; the window's own code
-- stays in UI.lua, and this file adds a tab to it.

local UI, Sales = ns.UI, ns.Sales
local L = ns.L

local GREY = "|cff999999"
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local PAGE = 50  -- dated sales shown under an opened item, and how many more each click adds

local function dateOf(fmt, t)
  return ns.Date(fmt, t)  -- the clock chosen in settings
end

local function nameAndIcon(item)
  if item == 0 then return L("Unknown item"), UNKNOWN_ICON end
  return UI.ItemText(item)
end

local function datedUnits(row)
  local units = 0
  for _, sale in ipairs(row.sales) do units = units + (sale.n or 0) end
  return units
end

local function tip(row, name)
  return function(tooltip)
    if row.item ~= 0 and tooltip.SetItemByID then
      tooltip:SetItemByID(row.item)
    else
      tooltip:SetText(name)
    end
    if row.costed and row.costed < datedUnits(row) then
      tooltip:AddLine(L("Profit counts the {n} units whose cost Coffer knows.", { n = row.costed }), 0.7, 0.7, 0.7, true)
    end
    tooltip:AddLine(L("Click to see each sale."), 0.5, 0.8, 1)
  end
end

local function rowText(row, name, open)
  local text = name .. "  " .. GREY .. L("sold {n}", { n = row.n })
  if row.avg then text = text .. "   " .. L("avg {price}", { price = UI.Coin(row.avg) }) end
  if row.low then
    if row.low == row.high then
      text = text .. " " .. L("({text})", { text = UI.Coin(row.low) })
    else
      text = text .. " " .. L("({low}-{high})", { low = UI.Coin(row.low), high = UI.Coin(row.high) })
    end
  end
  if row.profit then
    local profit = UI.Signed(row.profit)
    text = text .. L(" · ") .. (row.profitEst and L("profit ~{profit} each", { profit = profit })
                                or L("profit {profit} each", { profit = profit }))
  end
  return text .. "|r" .. (open and "  " .. GREY .. "-|r" or "  " .. GREY .. "+|r")
end

local function saleLine(row, sale)
  local n, d = sale.n or 0, sale.d or 0
  local text = GREY .. dateOf(L("%b %d %H:%M"), sale.t) .. "|r  "
  if row.item == 0 and sale.nm then text = text .. sale.nm .. " " end
  text = text .. L("×{n}", { n = n })
  if n > 0 then text = text .. "  " .. L("{price} each", { price = UI.Coin(math.floor(d / n)) }) end
  return { kind = "row", sub = true, text = text, right = UI.Coin(d) }
end

local function lines(ctx)
  local state = ctx.state
  local saved = ctx.db.ui
  local byDate = saved and saved.salesSort == "date"
  local rows = Sales.View(ctx.db, { range = ctx.range, char = ctx.char, sessionID = ctx.sessionID, now = ctx.now,
                                    sort = byDate and "date" or nil })
  local out = {}
  if #rows > 1 then
    out[1] = {
      kind = "row", text = (byDate and L("Newest sale first") or L("Most gold first"))
        .. GREY .. " " .. L(" · ") .. " " .. (byDate and L("click to sort by gold") or L("click to sort by newest sale")) .. "|r",
      click = function()
        ctx.db.ui = ctx.db.ui or {}
        ctx.db.ui.salesSort = (not byDate) and "date" or nil
        UI.Refresh()
      end,
    }
  end
  for _, row in ipairs(rows) do
    local key = "sale:" .. row.item
    local open = state.expanded[key] == true
    local name, icon = nameAndIcon(row.item)
    out[#out + 1] = {
      kind = "row", icon = icon, text = rowText(row, name, open), right = UI.Coin(row.copper),
      click = function()
        state.expanded[key] = not open or nil
        if open and state.saleLimits then state.saleLimits[key] = nil end
        UI.Refresh()
      end,
      tip = tip(row, name),
    }
    if open then
      state.saleLimits = state.saleLimits or {}
      local limit = state.saleLimits[key] or PAGE
      for i = 1, math.min(#row.sales, limit) do out[#out + 1] = saleLine(row, row.sales[i]) end
      if #row.sales > limit then
        out[#out + 1] = { kind = "row", sub = true, text = L("Show {n} more", { n = PAGE }), click = function()
          state.saleLimits[key] = limit + PAGE
          UI.Refresh()
        end }
      end
      if (row.undated or 0) > 0 then
        out[#out + 1] = { kind = "row", sub = true,
                          text = GREY .. L("+ {n} earlier units sold, no dates", { n = row.undated }) .. "|r" }
      end
    end
  end
  return out
end

UI.AddTab({ key = "sales", label = function() return L("AH Sales") end,
            empty = function() return L("No auction sales yet.") end, lines = lines })
