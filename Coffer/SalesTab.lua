local _, ns = ...

-- The AH Sales tab: what was sold on the auction house in the window's range, one line per item,
-- with each item's dated sales a click away. Sorted by gold, or by newest sale (a click on the top
-- line, saved as db.ui.salesSort). The rows come from Sales.View; the window's own code
-- stays in UI.lua, and this file adds a tab to it.

local UI, Sales = ns.UI, ns.Sales

local GREY = "|cff999999"
local UNKNOWN_ICON = "Interface\\Icons\\INV_Misc_QuestionMark"
local PAGE = 50  -- dated sales shown under an opened item, and how many more each click adds

local function dateOf(fmt, t)
  return ns.Date(fmt, t)  -- the clock chosen in settings
end

local function nameAndIcon(item)
  if item == 0 then return "Unknown item", UNKNOWN_ICON end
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
      tooltip:AddLine("Profit counts the " .. row.costed .. " units whose cost Coffer knows.", 0.7, 0.7, 0.7, true)
    end
    tooltip:AddLine("Click to see each sale.", 0.5, 0.8, 1)
  end
end

local function rowText(row, name, open)
  local text = name .. "  " .. GREY .. "sold " .. row.n
  if row.avg then text = text .. "   avg " .. UI.Coin(row.avg) end
  if row.low then
    if row.low == row.high then
      text = text .. " (" .. UI.Coin(row.low) .. ")"
    else
      text = text .. " (" .. UI.Coin(row.low) .. "-" .. UI.Coin(row.high) .. ")"
    end
  end
  if row.profit then
    text = text .. " · profit " .. (row.profitEst and "~" or "") .. UI.Signed(row.profit) .. " each"
  end
  return text .. "|r" .. (open and "  " .. GREY .. "-|r" or "  " .. GREY .. "+|r")
end

local function saleLine(row, sale)
  local n, d = sale.n or 0, sale.d or 0
  local text = GREY .. dateOf("%b %d %H:%M", sale.t) .. "|r  "
  if row.item == 0 and sale.nm then text = text .. sale.nm .. " " end
  text = text .. "×" .. n
  if n > 0 then text = text .. "  " .. UI.Coin(math.floor(d / n)) .. " each" end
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
      kind = "row", text = (byDate and "Newest sale first" or "Most gold first")
        .. GREY .. "  ·  click to sort by " .. (byDate and "gold" or "newest sale") .. "|r",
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
        out[#out + 1] = { kind = "row", sub = true, text = "Show " .. PAGE .. " more", click = function()
          state.saleLimits[key] = limit + PAGE
          UI.Refresh()
        end }
      end
      if (row.undated or 0) > 0 then
        out[#out + 1] = { kind = "row", sub = true,
                          text = GREY .. "+ " .. row.undated .. " earlier units sold, no dates|r" }
      end
    end
  end
  return out
end

UI.AddTab({ key = "sales", label = "AH Sales", empty = "No auction sales yet.", lines = lines })
