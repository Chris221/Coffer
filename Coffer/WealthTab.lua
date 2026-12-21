local _, ns = ...

-- The Wealth tab: the characters' gold over the window's range as bars, the warband bank in blue on
-- top. The points come from Wealth.Series; this file draws them in a panel of its own, which UI.lua
-- shows in place of the list.

local UI, Wealth = ns.UI, ns.Wealth
local L = ns.L

local GOLD = { 1, 0.82, 0 }
local BLUE = { 0.25, 0.55, 1 }
local LEFT = 64      -- room on the left for the high and low labels
local RIGHT = 6      -- room after the last bar
local BELOW = 18     -- room under the bars for the date labels
local ABOVE = 4
local GAP = 2        -- between bars

local function paint(tex, c, a)
  if tex.SetColorTexture then tex:SetColorTexture(c[1], c[2], c[3], a or 1) else tex:SetTexture(c[1], c[2], c[3], a or 1) end
end

local function name(key)
  return key:match("^[^-]+") or key
end

-- An axis label: whole gold from 1 gold up, as silver and copper would not fit beside the bars.
local function axisCoin(v)
  if v >= 10000 then return UI.Coin(math.floor(v / 10000) * 10000) end
  return UI.Coin(v)
end

-- The hover text of one bar: its date, the total, the warband bank, and on All characters each
-- character's gold, richest first.
local function showTip(bar)
  local tip, p = _G.GameTooltip, bar.point
  if not (tip and p) then return end
  tip:SetOwner(bar, "ANCHOR_TOP")
  tip:SetText(p.title or p.label or "")
  tip:AddLine(L("Total {price}", { price = UI.Coin(p.total) }), 1, 1, 1)
  if p.warband then
    tip:AddLine(L("Warband bank {price}", { price = UI.Coin(p.warband) }), BLUE[1], BLUE[2], BLUE[3])
  end
  if bar.panel.allChars then
    local list = {}
    for key, g in pairs(p.byChar or {}) do list[#list + 1] = { name(key), g } end
    table.sort(list, function(a, b)
      if a[2] ~= b[2] then return a[2] > b[2] end
      return a[1] < b[1]
    end)
    for _, c in ipairs(list) do tip:AddLine(c[1] .. "  " .. UI.Coin(c[2]), 0.8, 0.8, 0.8) end
  end
  tip:Show()
end

local function newBar(panel)
  local bar = _G.CreateFrame("Frame", nil, panel)
  bar:EnableMouse(true)
  bar.panel = panel
  bar.gold = bar:CreateTexture(nil, "ARTWORK")
  paint(bar.gold, GOLD, 0.9)
  bar.blue = bar:CreateTexture(nil, "ARTWORK")
  paint(bar.blue, BLUE, 0.9)
  bar:SetScript("OnEnter", showTip)
  bar:SetScript("OnLeave", function() if _G.GameTooltip then _G.GameTooltip:Hide() end end)
  return bar
end

local function label(panel, justify)
  local fs = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetJustifyH(justify)
  return fs
end

local function parts(panel)
  if rawget(panel, "bars") then return end
  panel.bars = {}
  panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisable")
  panel.empty:SetPoint("CENTER", 0, 0)
  panel.high, panel.low = label(panel, "RIGHT"), label(panel, "RIGHT")
  panel.high:SetWidth(LEFT - 6)
  panel.low:SetWidth(LEFT - 6)
  panel.first, panel.last = label(panel, "LEFT"), label(panel, "RIGHT")
  panel:SetScript("OnSizeChanged", function(self, width, height)
    self.Layout(self, width, height)
  end)
  panel.Layout = function(self, width, height)
    local series = self.series
    local points = series and series.points or {}
    local n = #points
    for i = n + 1, #self.bars do self.bars[i]:Hide() end
    if n == 0 then
      self.empty:SetText(self.emptyText or "")
      self.empty:Show()
      self.high:Hide(); self.low:Hide(); self.first:Hide(); self.last:Hide()
      return
    end
    self.empty:Hide()
    width = (width and width >= 1) and width or self:GetWidth() or 0
    height = (height and height >= 1) and height or self:GetHeight() or 0
    -- Before its first layout a client can report the panel's size as 0: then the window gives it.
    if (width < 1 or height < 1) and self.FallbackSize then
      local w, h = self.FallbackSize()
      if width < 1 then width = w end
      if height < 1 then height = h end
    end
    local plotH = math.max(1, height - BELOW - ABOVE)
    -- The bars share the width right of the labels, however many there are: a step can be a
    -- fraction of a pixel, and a bar is at least 1 px wide.
    local step = math.max(1, width - LEFT - RIGHT) / n
    local bw = math.max(1, math.floor(step) - GAP)
    local bottom, top, low, high = Wealth.Scale(points)
    local span = top - bottom
    for i, p in ipairs(points) do
      local bar = self.bars[i]
      if not bar then bar = newBar(self); self.bars[i] = bar end
      bar.point = p
      local x = LEFT + (i - 1) * step
      bar:ClearAllPoints()
      bar:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", x, BELOW)
      bar:SetSize(bw, plotH)
      local goldH = math.min(plotH, math.max(0, math.floor((p.chars - bottom) / span * plotH)))
      local totalH = math.min(plotH, math.max(0, math.floor((p.total - bottom) / span * plotH)))
      if (p.chars or 0) > 0 then goldH = math.max(1, goldH) end
      totalH = math.max(totalH, goldH)
      bar.gold:ClearAllPoints()
      bar.gold:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, 0)
      bar.gold:SetSize(bw, math.max(goldH, 0.001))
      bar.blue:ClearAllPoints()
      bar.blue:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 0, goldH)
      bar.blue:SetSize(bw, math.max(totalH - goldH, 0.001))
      if p.warband and p.warband > 0 and totalH > goldH then bar.blue:Show() else bar.blue:Hide() end
      if goldH > 0 then bar.gold:Show() else bar.gold:Hide() end
      bar:Show()
    end
    self.high:ClearAllPoints()
    self.high:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
    self.high:SetText(axisCoin(high))
    self.high:Show()
    if low == high then
      self.low:Hide()  -- it would sit on the high label, saying the same
    else
      -- level with the lowest bar's top, kept inside the plot
      local lowH = math.max(0, math.min(plotH, math.floor((low - bottom) / span * plotH)))
      self.low:ClearAllPoints()
      self.low:SetPoint("LEFT", self, "BOTTOMLEFT", 0, BELOW + lowH)
      self.low:SetText(axisCoin(low))
      self.low:Show()
    end
    self.first:ClearAllPoints()
    self.first:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", LEFT, 0)
    self.first:SetText(points[1].label or "")
    self.first:Show()
    if n > 1 then
      self.last:ClearAllPoints()
      self.last:SetPoint("BOTTOMRIGHT", self, "BOTTOMLEFT", LEFT + (n - 1) * step + bw, 0)
      self.last:SetText(points[n].label or "")
      self.last:Show()
    else
      self.last:Hide()
    end
  end
end

local function draw(ctx, panel)
  parts(panel)
  local live = ns.state and ns.state.session
  panel.series = Wealth.Series(ctx.db, { range = ctx.range, char = ctx.char, sessionID = ctx.sessionID, now = ctx.now,
                                         clock = ctx.now and (_G.time or os.time)(), live = live and live.id })
  panel.allChars = ctx.char == nil
  panel:Layout()
  if #panel.series.points == 0 then return nil end
  return Wealth.SubText(panel.series)
end

UI.AddTab({ key = "wealth", label = function() return L("Wealth") end,
            empty = function() return L("No gold history yet.") end, draw = draw })
