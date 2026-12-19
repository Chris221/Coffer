local _, ns = ...

-- The Board tab: your characters ranked by gold per hour for one farming activity over the last 30
-- days, each with the zone it does that activity best in. The figures come from Board.Rows; this
-- file lays them out and reads zone names and class colours from the game. It always spans the 30
-- days, so the cards show All time, and it ranks every character whatever the character picker says.
-- The window's own code stays in UI.lua.

local UI, Labels, Board, Farm = ns.UI, ns.Labels, ns.Board, ns.Farm

local DEFAULT = "herbing"
local EMPTY = "No one on the board yet. Farm herbs, ore, leather, fish or mobs for 30 minutes to get on it."

-- The activity shown: the one picked (saved in db.ui), else Herbing.
local function activity(db)
  local o = db.ui and db.ui.boardActivity
  if o and Farm.BOARD[o] then return o end
  return DEFAULT
end

-- A zone's name from the game: Unknown zone for zone 0 or a map it can't name.
local function zoneName(z)
  local cmap = ns.Events.api.C_Map
  if z == 0 or type(cmap) ~= "table" then return "Unknown zone" end
  local info = ns.Events.ask(cmap.GetMapInfo, z)
  local name = type(info) == "table" and info.name
  if type(name) == "string" and name ~= "" then return name end
  return "Unknown zone"
end

local function byte(x)
  return math.max(0, math.min(255, math.floor(x * 255 + 0.5)))
end

-- A name in its class colour, where the client has class colours and the class is known.
local function colored(name, class)
  local colors = ns.Events.api.RAID_CLASS_COLORS
  local c = class and type(colors) == "table" and colors[class]
  if type(c) ~= "table" then return name end
  local hex = c.colorStr
  if type(hex) ~= "string" or not hex:match("^%x%x%x%x%x%x%x%x$") then
    local r, g, b = tonumber(c.r), tonumber(c.g), tonumber(c.b)
    if not (r and g and b) then return name end
    hex = string.format("ff%02x%02x%02x", byte(r), byte(g), byte(b))
  end
  return "|c" .. hex .. name .. "|r"
end

local function stripped(text)
  return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
end

-- Hover a ranked line: every zone of that activity with its rate and time, most time first.
local function zoneTip(row)
  return function(tooltip, line)
    tooltip:SetText(stripped(line.text))
    for _, z in ipairs(row.zones) do
      tooltip:AddLine(zoneName(z.zone) .. "  " .. UI.Coin(z.perHour) .. "/h  " .. UI.Duration(z.sec), 0.8, 0.8, 0.8)
    end
  end
end

local function rankedLine(n, row)
  local e = row.entry
  local text = n .. ". " .. colored(e.name, e.class)
  if e.level then text = text .. "  lvl " .. e.level end
  text = text .. "  " .. zoneName(row.zone)
  if e.you then text = text .. "  (you)" end
  return { kind = "row", text = text, right = UI.Coin(row.perHour) .. "/h · " .. UI.Duration(row.sec),
           tip = zoneTip(row) }
end

-- The line at the top: the activity shown, and a click that picks another.
local function pickerLine(db, o)
  local items = {}
  for i, key in ipairs(Farm.ORDER) do
    items[i] = { text = Labels.origins[key], current = key == o, pick = function()
      db.ui = db.ui or {}
      db.ui.boardActivity = key
    end }
  end
  return {
    kind = "row", text = Labels.origins[o] .. " v", right = "last 30 days",
    click = function(_, row) UI.OpenMenu(row, "Rank by", items) end,
    tip = function(tooltip)
      tooltip:SetText(Labels.origins[o])
      tooltip:AddLine("Gold per hour over the last 30 days. Click to pick another activity.", 0.8, 0.8, 0.8, true)
    end,
  }
end

local function lines(ctx)
  local db = ctx.db
  local now = (_G.time or os.time)()
  local o = activity(db)
  local out = { pickerLine(db, o) }
  local entries = Board.Own(db, now, ns.state and ns.state.charKey)
  local ranked, under = Board.Rows(entries, o)
  for i, row in ipairs(ranked) do out[#out + 1] = rankedLine(i, row) end
  for _, row in ipairs(under) do
    out[#out + 1] = { text = row.entry.name .. "  " .. zoneName(row.zone) .. "  under 30 min" }
  end
  if #ranked == 0 and #under == 0 then
    local anyone = false
    for _, key in ipairs(Farm.ORDER) do
      local r, u = Board.Rows(entries, key)
      if #r > 0 or #u > 0 then
        anyone = true
        break
      end
    end
    out[#out + 1] = { text = anyone and ("No one on the board for " .. Labels.origins[o] .. " yet.") or EMPTY }
  end
  return out
end

UI.AddTab({ key = "board", label = "Board", empty = EMPTY, lines = lines, allTime = true })
