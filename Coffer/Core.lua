local _, ns = ...

-- v1 kept cash as cash[category][channel][itemID]; v2 splits it by direction first, so money in
-- and out of one category no longer cancel. A v1 cell moves under "in" or "out" by its sign.
local function splitCash(cash)
  local out = { ["in"] = {}, out = {} }
  for cat, chans in pairs(cash or {}) do
    for ch, items in pairs(chans) do
      for item, e in pairs(items) do
        local dir = out[(e[1] or 0) < 0 and "out" or "in"]
        dir[cat] = dir[cat] or {}
        dir[cat][ch] = dir[cat][ch] or {}
        dir[cat][ch][item] = e
      end
    end
  end
  return out
end

function ns.DayKey(t)
  return (date or os.date)("%Y%m%d", t)
end

function ns.StampSession(s)
  if not s.start then return end
  s.startDay = s.startDay or ns.DayKey(s.start)
  s.startLabel = s.startLabel or (date or os.date)("%b %d %H:%M", s.start)
end

-- Fill a saved-variables table with defaults, keeping anything already there.
function ns.InitDB(saved)
  saved = saved or {}
  if saved.v == 1 then
    for _, s in pairs(saved.sessions or {}) do s.cash = splitCash(s.cash) end
    for _, d in pairs(saved.days or {}) do d.cash = splitCash(d.cash) end
    saved.v = 2
  end
  if saved.v == nil then saved.v = 2 end
  if saved.chars == nil then saved.chars = {} end
  if saved.alts == nil then saved.alts = {} end
  if saved.sessions == nil then saved.sessions = {} end
  if saved.days == nil then saved.days = {} end
  if saved.events == nil then saved.events = {} end
  if saved.recentPickups == nil then saved.recentPickups = {} end
  if saved.settings == nil then saved.settings = {} end
  if saved.crafts == nil then saved.crafts = {} end
  if saved.nextSession == nil then saved.nextSession = 1 end
  for _, s in pairs(saved.sessions) do ns.StampSession(s) end
  return saved
end
