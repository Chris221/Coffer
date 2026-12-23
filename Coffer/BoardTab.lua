local _, ns = ...

-- The Board tab: your characters ranked by gold per hour for one farming activity, or all of them as
-- one, over the last 30 days, each with the zone it does that best in. The figures come from Board.Rows; this
-- file lays them out and reads zone names and class colours from the game. It always spans the 30
-- days, so the cards show All time, and it ranks every character whatever the character picker says.
-- The window's own code stays in UI.lua.

local UI, Labels, Board, Farm = ns.UI, ns.Labels, ns.Board, ns.Farm
local L, Ln = ns.L, ns.Ln

local DEFAULT = Farm.ALL
local PICKS = { Farm.ALL } -- the activity picker's choices
for _, o in ipairs(Farm.ORDER) do PICKS[#PICKS + 1] = o end

local function emptyText()
  return L("No one on the board yet. Farm herbs, ore, leather, fish or mobs for 30 minutes to get on it.")
end

-- The activity shown: the one picked (saved in db.ui), else All farming.
local function activity(db)
  local o = db.ui and db.ui.boardActivity
  if o and (Farm.BOARD[o] or o == Farm.ALL) then return o end
  return DEFAULT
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

-- Hover a line: every zone of that activity with its rate and time, most time first. Another player's
-- zones are named with the names that player sent; their line ends with when they were last heard.
local function zoneTip(row)
  return function(tooltip, line)
    local e = row.entry
    tooltip:SetText(stripped(line.text))
    for _, z in ipairs(row.zones) do
      tooltip:AddLine(UI.ZoneName(z.zone, e.names) .. "  " .. L("{price}/h", { price = UI.Coin(z.perHour) })
                      .. "  " .. UI.Duration(z.sec), 0.8, 0.8, 0.8)
    end
    if not e.you and type(e.heard) == "number" then
      tooltip:AddLine(L("Last heard {date}", { date = ns.Date(L("%b %d %H:%M"), e.heard) }), 0.8, 0.8, 0.8)
    end
  end
end

-- "  1 day ago" / "  N days ago" for a player last heard before today, else "".
local function ago(heard, now)
  if type(heard) ~= "number" then return "" end
  local days = ns.Records.Serial(ns.DayKey(now)) - ns.Records.Serial(ns.DayKey(heard))
  if days < 1 then return "" end
  return "  " .. Ln("{n} day ago", "{n} days ago", days)
end

-- The player behind a line: "Bob" for "Bob", "alt of Bob" and "Bob (echo)" (the name the player
-- sent, kept apart from the words a line adds).
local function playerName(e)
  return e.player or e.name
end

-- Right-click another player's line: Hide that player (all their lines), kept in db.hidden.
local function hideMenu(db, e)
  local name = playerName(e)
  return function(_, row)
    UI.OpenMenu(row, name, { { text = L("Hide {name}", { name = name }), pick = function()
      ns.Share.Hide(db, e.peer, name)
      if ns.Options and ns.Options.RefreshPanel then ns.Options.RefreshPanel() end
    end } })
  end
end

local function rankedLine(db, now, n, row)
  local e = row.entry
  local text = n .. ". " .. colored(e.name, e.class)
  if e.level then text = text .. "  " .. L("lvl {level}", { level = e.level }) end
  text = text .. "  " .. UI.ZoneName(row.zone, e.names)
  if e.you then
    text = text .. "  " .. L("(you)")
  else
    if e.mark == "test" then text = text .. "  " .. L("(test)") end
    text = text .. ago(e.heard, now)
  end
  return { kind = "row", text = text, right = L("{price}/h", { price = UI.Coin(row.perHour) }) .. L(" · ") .. UI.Duration(row.sec),
           tip = zoneTip(row), menu = (not e.you and e.peer) and hideMenu(db, e) or nil }
end

-- The sharing line's texts, looked up when drawn.
local function trialText() return L("Trial and Veteran accounts can't send addon messages, so this account can't share.") end
local function offText() return L("Sharing is off: nobody sees your rates. Click to share.") end
local function offTip()
  return L("Coffer sends nothing while sharing is off. Your guild's updates still reach you; your friends' reach you once you share.")
end
local function nobodyText() return L("Sharing is on, but no one is ticked in settings, so nothing goes out. Click to stop.") end
local ROUTES = { "guild", "friends", "bnet" }
local function routeText(kind)
  if kind == "guild" then return L("your guildmates") end
  if kind == "friends" then return L("your friends") end
  return L("your Battle.net friends")
end

-- A hover that starts with a line's full text: rows don't wrap, so a narrow window cuts a long one.
local function tipOf(text, more)
  return function(tooltip)
    tooltip:SetText(text)
    if more then tooltip:AddLine(more, 0.8, 0.8, 0.8, true) end
  end
end

-- The line at the foot: whether your rates go out, to whom, and a click that switches it.
local function sharingLine()
  local Comm = ns.Comm
  if not Comm.CanShare() then
    local trial = trialText()
    return { text = trial, tip = tipOf(trial) }
  end
  local function toggle() Comm.SetSharing(not Comm.Sharing()) end
  if not Comm.Sharing() then
    local off = offText()
    return { kind = "row", text = off, click = toggle, menu = function() end, tip = tipOf(off, offTip()) }
  end
  local who = {}
  for _, kind in ipairs(ROUTES) do
    if Comm.Route(kind) then who[#who + 1] = routeText(kind) end
  end
  local text
  if #who == 0 then
    text = nobodyText()
  elseif #who == 3 then
    text = L("Sharing your rates with your guild and friends who use Coffer. Click to stop.")
  else
    text = L("Sharing your rates with {who} who use Coffer. Click to stop.", { who = table.concat(who, L(" and ")) })
  end
  -- menu: a right-click does nothing (it would otherwise fall through to click).
  return { kind = "row", text = text, click = toggle, menu = function() end, tip = tipOf(text) }
end

-- The down arrow the game's own dropdown button shows, at the font's height.
local ARROW = "|TInterface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up:0|t"

-- The line at the top: the activity shown with a dropdown's arrow, and a click that picks another.
local function pickerLine(db, o)
  local items = {}
  for i, key in ipairs(PICKS) do
    items[i] = { text = Labels.Origin(key), current = key == o, pick = function()
      db.ui = db.ui or {}
      db.ui.boardActivity = key
    end }
  end
  return {
    kind = "row", text = L("Activity: {activity} {arrow}", { activity = Labels.Origin(o), arrow = ARROW }),
    right = L("last 30 days"),
    click = function(_, row) UI.OpenMenu(row, L("Activity"), items) end,
    tip = function(tooltip)
      tooltip:SetText(Labels.Origin(o))
      if o == Farm.ALL then
        tooltip:AddLine(L("Herbing, mining, skinning, fishing and mob drops together. Time spent on two at once counts once."),
                        0.8, 0.8, 0.8, true)
      end
      tooltip:AddLine(L("Gold per hour over the last 30 days. Click to pick another activity."), 0.8, 0.8, 0.8, true)
    end,
  }
end

local function lines(ctx)
  local db = ctx.db
  local now = (_G.time or os.time)()
  local o = activity(db)
  local out = { pickerLine(db, o) }
  local entries = Board.Own(db, now, ns.state and ns.state.charKey)
  local extra = ns.Comm and ns.Comm.Extra and ns.Comm.Extra() or {}
  local peers = Board.Peers(db, extra)
  for _, e in ipairs(peers) do entries[#entries + 1] = e end
  local ranked, under = Board.Rows(entries, o)
  for i, row in ipairs(ranked) do out[#out + 1] = rankedLine(db, now, i, row) end
  for _, row in ipairs(under) do
    out[#out + 1] = { text = row.entry.name .. "  " .. UI.ZoneName(row.zone) .. "  " .. L("under 30 min"),
                      tip = zoneTip(row) }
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
    local text = anyone and L("No one on the board for {activity} yet.", { activity = Labels.Origin(o) }) or emptyText()
    out[#out + 1] = { text = text, tip = tipOf(text) }
  end
  -- An update has each activity's time but not how much of it overlaps, so others can't be ranked here.
  if o == Farm.ALL and #peers > 0 then
    local text = L("Other players aren't in All farming yet. Pick another activity to see them.")
    out[#out + 1] = { text = text, tip = tipOf(text) }
  end
  out[#out + 1] = sharingLine()
  return out
end

UI.AddTab({ key = "board", label = function() return L("Board") end, empty = emptyText, lines = lines,
            allTime = true })
