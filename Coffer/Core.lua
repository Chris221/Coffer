local _, ns = ...

-- Fill a saved-variables table with defaults, keeping anything already there.
function ns.InitDB(saved)
  saved = saved or {}
  if saved.v == nil then saved.v = 1 end
  if saved.chars == nil then saved.chars = {} end
  if saved.alts == nil then saved.alts = {} end
  if saved.sessions == nil then saved.sessions = {} end
  if saved.days == nil then saved.days = {} end
  if saved.events == nil then saved.events = {} end
  if saved.nextSession == nil then saved.nextSession = 1 end
  return saved
end
