local _, ns = ...

-- Comm: the game glue of leaderboard sharing. This part sends: the addon message prefix, the sharing
-- switch, who gets a message and the send queue. With sharing off nothing is sent, but the player's own
-- check and the stop that goes out as sharing is turned off. The routes are the guild, whispers and
-- Battle.net game data, never party, raid, instance or a channel. Every game call goes through ask.

local Comm = {}
ns.Comm = Comm

local E = ns.Events
local ask = E.ask

Comm.PREFIX = "CofferBoard"
Comm.SEND_GAP = 1      -- seconds between two messages
Comm.BACKOFF = 2       -- the first wait after a throttled send; doubles up to MAX_BACKOFF
Comm.MAX_BACKOFF = 30
Comm.MAX_TRIES = 5

-- In memory only. queue: { { to, text, opts, group, tries, held } } sent oldest first. known: the
-- friends known to use Coffer this login, { ["w:" .. name] or ["b:" .. id] = recipient }.
local state = {
  queue = {}, known = {}, nextAt = 0, backoff = Comm.BACKOFF, gen = 0, inPump = false,
  groups = 0, owed = false, lastPayload = nil, mid = nil,
}
Comm.state = state

local function db() return E.db() end

local function home()
  local r = ask(E.api.GetNormalizedRealmName)
  if type(r) == "string" and r ~= "" then return r end
  return nil
end

-- The client letter this game sends and accepts.
local function client()
  local interface = tonumber((select(4, ask(E.api.GetBuildInfo))))
  return ns.Share.CLIENT_CODES[ns.Report.Client(interface)] or "u"
end

local function realmKey(r) return (r:lower():gsub("%s", "")) end

-- The same character? Names split at the first "-"; a missing realm matches `home`, or anything while
-- `home` is unknown.
function Comm.SameName(a, b, home)
  if type(a) ~= "string" or type(b) ~= "string" then return false end
  local an, ar = a:match("^([^%-]*)%-(.*)$")
  if not an then an, ar = a, nil end
  local bn, br = b:match("^([^%-]*)%-(.*)$")
  if not bn then bn, br = b, nil end
  if an ~= bn then return false end
  if ar == "" then ar = nil end
  if br == "" then br = nil end
  if ar and br then return realmKey(ar) == realmKey(br) end
  if not ar and not br then return true end
  local known = ar or br
  if type(home) ~= "string" or home == "" then return true end
  return realmKey(known) == realmKey(home)
end

-- Sharing -----------------------------------------------------------------------------------------------

function Comm.CanShare()
  if ask(E.api.IsTrialAccount) == true then return false end
  if ask(E.api.IsVeteranTrialAccount) == true then return false end
  return true
end

function Comm.Sharing()
  local d = db()
  return d ~= nil and type(d.settings) == "table" and d.settings.share == true and Comm.CanShare()
end

local function refresh()
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
  if ns.Options and ns.Options.RefreshPanel then ns.Options.RefreshPanel() end
end

local function shareID(d)
  if type(d.shareID) ~= "string" or #d.shareID ~= ns.Share.ID_LEN then
    d.shareID = ns.Share.NewID(math.random)
  end
  return d.shareID
end

-- The key a recipient is known by: one friend counts once however it was learnt.
local function keyOf(to)
  if to.kind == "guild" then return "guild" end
  if to.kind == "bn" then return "b:" .. tostring(to.id) end
  return "w:" .. tostring(to.name)
end

local ROUTE = { guild = "guild", whisper = "whisper", bn = "bn" }

local function letter(text) return type(text) == "string" and text:sub(2, 2) or "?" end

local function lockdown() return ask(E.api.C_ChatInfo and E.api.C_ChatInfo.InChatMessagingLockdown) == true end

-- The send queue --------------------------------------------------------------------------------------------

local pump

-- Run the pump again in `delay` seconds; a later call replaces an earlier one.
local function schedule(delay)
  local api = E.api
  if not (api.C_Timer and type(api.C_Timer.After) == "function") then return end
  state.gen = state.gen + 1
  local gen = state.gen
  ask(api.C_Timer.After, delay, function()
    if state.gen == gen then pump() end
  end)
end

local function remove(e)
  for i, q in ipairs(state.queue) do
    if q == e then table.remove(state.queue, i) return end
  end
end

local function allowed(e) return Comm.Sharing() or e.opts.test or e.opts.stop end

-- The rest of an update whose parts a lockdown held too long: its receivers would keep half of it, so
-- all of it goes and the next tick sends it again.
local function dropGroup(e, why, resend)
  local i = 1
  while i <= #state.queue do
    if state.queue[i].group == e.group then table.remove(state.queue, i) else i = i + 1 end
  end
  state.lastPayload = nil
  if resend then state.owed = true end
  E.probe("board drop " .. ROUTE[e.to.kind] .. " " .. why)
end

-- One send attempt: the game's answer, or false when the route is missing altogether.
local function transmit(e)
  local api, to = E.api, e.to
  if to.kind == "bn" then
    local bn = api.C_BattleNet
    if bn and type(bn.SendGameData) == "function" then return true, ask(bn.SendGameData, to.id, Comm.PREFIX, e.text) end
    if type(api.BNSendGameData) == "function" then return true, ask(api.BNSendGameData, to.id, Comm.PREFIX, e.text) end
    return false
  end
  local ci = api.C_ChatInfo
  if not (ci and type(ci.SendAddonMessage) == "function") then return false end
  if to.kind == "guild" then return true, ask(ci.SendAddonMessage, Comm.PREFIX, e.text, "GUILD") end
  return true, ask(ci.SendAddonMessage, Comm.PREFIX, e.text, "WHISPER", to.name)
end

-- Sends the next message when its time has come. One message per SEND_GAP.
function pump()
  if state.inPump then return end
  state.inPump = true
  local q = state.queue
  while q[1] do
    local e = q[1]
    local route = ROUTE[e.to.kind]
    if not allowed(e) then
      if e.group then dropGroup(e, "off", false) else
        table.remove(q, 1)
        E.probe("board drop " .. route .. " off")
      end
    else
      local t = E.now()
      if t < state.nextAt - 1e-6 then
        schedule(state.nextAt - t)
        break
      end
      local held = lockdown()
      local sent, r
      if not held then
        sent, r = transmit(e)
        if not sent then
          if e.group then dropGroup(e, "route", false) else
            table.remove(q, 1)
            E.probe("board drop " .. route .. " route")
          end
        else
          E.probe(string.format("board send %s %s result %s", route, letter(e.text),
            type(r) == "number" and tostring(r) or "-"))
          if r == 11 then held = true end
        end
      end
      if held then
        e.held = e.held or t
        if e.group and t - e.held > ns.Share.JOIN_TIMEOUT then
          dropGroup(e, "held", true)
        else
          state.nextAt = t + Comm.SEND_GAP
          schedule(Comm.SEND_GAP)
          break
        end
      elseif sent then
        if type(r) ~= "number" or r == 0 then
          table.remove(q, 1)
          state.backoff = Comm.BACKOFF
          state.nextAt = t + Comm.SEND_GAP
          if q[1] then schedule(Comm.SEND_GAP) end
        elseif r == 3 or r == 8 or r == 9 then
          e.tries = (e.tries or 0) + 1
          if e.tries >= Comm.MAX_TRIES then
            if e.group then dropGroup(e, "tries", true) else
              table.remove(q, 1)
              E.probe("board drop " .. route .. " tries")
            end
            state.backoff = Comm.BACKOFF
            state.nextAt = t + Comm.SEND_GAP
            if q[1] then schedule(Comm.SEND_GAP) end
          else
            state.nextAt = t + state.backoff
            state.backoff = math.min(state.backoff * 2, Comm.MAX_BACKOFF)
            schedule(state.nextAt - t)
          end
        else
          if e.group then dropGroup(e, "result", false) else
            table.remove(q, 1)
            E.probe("board drop " .. route .. " result")
          end
          state.nextAt = t + Comm.SEND_GAP
          if q[1] then schedule(Comm.SEND_GAP) end
        end
        break
      end
    end
  end
  state.inPump = false
end

-- Queues one message to one recipient: only while sharing, or for the player's own check (opts.test) and a
-- stop (opts.stop). opts.group ties the parts of one update together.
local function enqueue(to, text, opts)
  opts = opts or {}
  if type(to) ~= "table" or not ROUTE[to.kind] then return false end
  if not (Comm.Sharing() or opts.test or opts.stop) then
    E.probe("board drop " .. tostring(ROUTE[to.kind]) .. " off")
    return false
  end
  state.queue[#state.queue + 1] = { to = to, text = text, opts = opts, group = opts.group }
  return true
end

function Comm.Send(to, text, opts)
  local ok = enqueue(to, text, opts)
  if ok then pump() end
  return ok
end

-- Who gets a message ------------------------------------------------------------------------------------------

local function guildNames()
  local list = {}
  if ask(E.api.IsInGuild) ~= true then return list end
  local n = tonumber((ask(E.api.GetNumGuildMembers))) or 0
  for i = 1, n do
    local name = ask(E.api.GetGuildRosterInfo, i)
    if type(name) == "string" and name ~= "" then list[#list + 1] = name end
  end
  return list
end

local function anyName(list, name, h)
  for _, n in ipairs(list) do
    if Comm.SameName(n, name, h) then return true end
  end
  return false
end

function Comm.Recipients()
  local api, out, h = E.api, {}, home()
  local inGuild = ask(api.IsInGuild) == true
  if inGuild then out[#out + 1] = { kind = "guild" } end
  local guild = guildNames()
  local friends = {}
  local fl = api.C_FriendList
  if fl then
    local n = tonumber((ask(fl.GetNumFriends))) or 0
    for i = 1, n do
      local info = ask(fl.GetFriendInfoByIndex, i)
      if type(info) == "table" and type(info.name) == "string" and info.name ~= "" then
        friends[#friends + 1] = info.name
        if info.connected == true and not anyName(guild, info.name, h) then
          out[#out + 1] = { kind = "whisper", name = info.name }
        end
      end
    end
  end
  local bn, seen = api.C_BattleNet, {}
  if bn then
    local total = tonumber((ask(api.BNGetNumFriends))) or 0
    local wow = type(api.BNET_CLIENT_WOW) == "string" and api.BNET_CLIENT_WOW or "WoW"
    for i = 1, total do
      local accounts = tonumber((ask(bn.GetFriendNumGameAccounts, i))) or 0
      for j = 1, accounts do
        local info = ask(bn.GetFriendGameAccountInfo, i, j)
        if type(info) == "table" and info.gameAccountID ~= nil and info.clientProgram == wow
            and info.isOnline ~= false and not seen[info.gameAccountID]
            and (info.wowProjectID == nil or api.WOW_PROJECT_ID == nil or info.wowProjectID == api.WOW_PROJECT_ID) then
          local name = info.characterName
          if type(name) == "string" and name ~= "" then
            if type(info.realmName) == "string" and info.realmName ~= "" then name = name .. "-" .. info.realmName end
            if anyName(guild, name, h) or anyName(friends, name, h) then name = nil end
          else
            name = ""
          end
          if name then
            seen[info.gameAccountID] = true
            out[#out + 1] = { kind = "bn", id = info.gameAccountID }
          end
        end
      end
    end
  end
  return out
end

-- Messages --------------------------------------------------------------------------------------------------------

-- A hello to everyone who might use Coffer.
function Comm.Hello()
  local d = db()
  if not (d and Comm.Sharing()) then return end
  local text = ns.Share.Message("hello", client(), shareID(d))
  for _, to in ipairs(Comm.Recipients()) do Comm.Send(to, text) end
end

local function nextMid()
  if not state.mid then state.mid = math.random(1, 9999) end
  local m = state.mid
  state.mid = m >= 9999 and 1 or m + 1
  return m
end

-- The current update, in parts, to one recipient.
function Comm.SendUpdate(to)
  local d = db()
  if not (d and Comm.Sharing()) then return end
  local epoch = tonumber((ask(E.api.time))) or 0
  local payload = ns.Share.Encode(ns.Share.Payload(d, epoch, E.state.charKey))
  state.groups = state.groups + 1
  local group = state.groups
  state.lastPayload = payload
  -- Every part is queued before the first goes out, so a failure can drop the whole update.
  for _, text in ipairs(ns.Share.Parts(payload, client(), shareID(d), nextMid())) do
    enqueue(to, text, { group = group })
  end
  pump()
end

-- The update to the guild and to each known friend.
function Comm.Broadcast()
  if not Comm.Sharing() then return end
  if ask(E.api.IsInGuild) == true then Comm.SendUpdate({ kind = "guild" }) end
  for _, to in pairs(state.known) do Comm.SendUpdate(to) end
end

local function stops(d)
  local text = ns.Share.Message("stop", client(), d.shareID)
  if ask(E.api.IsInGuild) == true then Comm.Send({ kind = "guild" }, text, { stop = true }) end
  for _, to in pairs(state.known) do Comm.Send(to, text, { stop = true }) end
end

-- Turn sharing on or off. On returns false, changing nothing, when this account can't share.
function Comm.SetSharing(on)
  local d = db()
  if not d then return false end
  d.settings = d.settings or {}
  if on then
    if not Comm.CanShare() then return false end
    shareID(d)
    d.settings.share = true
    Comm.Hello()
  else
    local was = d.settings.share == true
    d.settings.share = false
    -- Only the player's own checks stay queued; any update still waiting never goes out.
    local keep = {}
    for _, e in ipairs(state.queue) do
      if e.opts.test then keep[#keep + 1] = e end
    end
    state.queue = keep
    state.owed = false
    state.lastPayload = nil
    if was and type(d.shareID) == "string" then stops(d) end
  end
  refresh()
  return true
end

-- Hooks from Events.lua ------------------------------------------------------------------------------------

-- ADDON_LOADED: the prefix is registered whatever the setting, so Coffer can hear a check or a hello.
function Comm.Loaded()
  local api = E.api
  if api.C_ChatInfo and type(api.C_ChatInfo.RegisterAddonMessagePrefix) == "function" then
    ask(api.C_ChatInfo.RegisterAddonMessagePrefix, Comm.PREFIX)
  elseif type(api.RegisterAddonMessagePrefix) == "function" then
    ask(api.RegisterAddonMessagePrefix, Comm.PREFIX)
  end
end

-- PLAYER_ENTERING_WORLD: for now it only asks for the guild roster; hello and update timing come later.
function Comm.Entered(isInitialLogin, isReloadingUi)
  local api = E.api
  if api.C_GuildInfo and type(api.C_GuildInfo.GuildRoster) == "function" then
    ask(api.C_GuildInfo.GuildRoster)
  elseif type(api.GuildRoster) == "function" then
    ask(api.GuildRoster)
  end
end

-- The ticker: for now it only sends again an update a failed send cut short (lastPayload cleared and a
-- resend owed); the timed updates come later.
function Comm.Tick()
  if not state.owed or state.lastPayload ~= nil then return end
  if not Comm.Sharing() or lockdown() then return end
  state.owed = false
  Comm.Broadcast()
end
