-- The context Coffer hands to Snag with a problem report. Pure logic, no WoW API calls: the
-- caller passes the version, interface, probe state and a clock in opts. Names are never read.
local _, ns = ...
local Report = {}
ns.Report = Report

Report.RECENT = 20

local function inRange(n, lo, hi) return n >= lo and n <= hi end

function Report.Client(interface)
  local n = tonumber(interface)
  if not n then return "unknown" end
  -- Forever sits inside the Era range, so it is checked first.
  if inRange(n, 16000, 16999) then return "forever" end
  if inRange(n, 10000, 19999) then return "era" end
  if inRange(n, 20000, 29999) then return "tbc" end
  if inRange(n, 50000, 59999) then return "mists" end
  if n >= 100000 then return "retail" end
  return "unknown"
end

-- Remember one item pickup; keeps the newest RECENT.
function Report.Remember(db, entry)
  local r = db.recentPickups
  if not r then
    r = {}
    db.recentPickups = r
  end
  r[#r + 1] = entry
  while #r > Report.RECENT do table.remove(r, 1) end
end

-- The last RECENT usable records of a list, as { t, text } in saved order.
local function tail(list, text, out)
  local picked = {}
  for _, e in ipairs(list or {}) do
    if type(e) == "table" and tonumber(e.t) then picked[#picked + 1] = e end
  end
  for i = math.max(1, #picked - Report.RECENT + 1), #picked do
    out[#out + 1] = { t = tonumber(picked[i].t), e = picked[i], text = text, seq = #out + 1 }
  end
end

local function gold(e, at)
  local item = tonumber(e.item)
  return at .. " gold " .. tostring(tonumber(e.d) or 0) .. " " .. tostring(e.cat or "?")
    .. (item and item ~= 0 and (" item " .. item) or "")
    .. (e.o and (" " .. tostring(e.o)) or "")
    .. (tonumber(e.coins) and (" x" .. e.coins) or "")
    .. (e.est and " (guess)" or "")
end

local function pickup(e, at)
  return at .. " item " .. tostring(e.item or "?") .. " x" .. tostring(tonumber(e.n) or 1) .. " "
    .. tostring(e.o or "unknown") .. (e.est and " (guess)" or "")
end

function Report.Context(db, opts)
  opts = opts or {}
  db = db or {}
  local summary = string.format("Coffer %s on %s (%s), probe %s", tostring(opts.version or "?"),
    Report.Client(opts.interface), tostring(opts.interface or "?"), opts.probe and "on" or "off")
  if opts.now and opts.stamp then summary = summary .. ", at " .. tostring(opts.stamp(opts.now)) end
  local lines = { summary }
  local all = {}
  tail(db.events, gold, all)
  tail(db.recentPickups, pickup, all)
  -- Gold records come first in `all`, so ties keep gold before pickups.
  for i, r in ipairs(all) do r.seq = i end
  table.sort(all, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    return a.seq < b.seq
  end)
  local clock = opts.clock or function(t) return os.date("%m-%d %H:%M:%S", t) end
  for _, r in ipairs(all) do lines[#lines + 1] = r.text(r.e, clock(r.t)) end
  return table.concat(lines, "\n")
end
