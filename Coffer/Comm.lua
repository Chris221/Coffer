local _, ns = ...

-- Comm: the game glue of leaderboard sharing: the addon message prefix, the sharing switch, who gets a
-- message, the send queue, what is listened to, and the hello / answer / update / stop conversation.
-- With sharing off nothing is sent, but the player's own check and the stop that goes out as sharing is
-- turned off; what arrives is still read. The routes are the guild, whispers and Battle.net game data,
-- never party, raid, instance or a channel. Every game call goes through ask, every event argument
-- through plain, and nothing that arrives can raise an error.

local Comm = {}
ns.Comm = Comm

local E = ns.Events
local ask, plain = E.ask, E.plain

Comm.PREFIX = "CofferBoard"
Comm.SEND_GAP = 1      -- seconds between two messages
Comm.BACKOFF = 2       -- the first wait after a throttled send; doubles up to MAX_BACKOFF
Comm.MAX_BACKOFF = 30
Comm.MAX_TRIES = 5
Comm.HELLO_DELAY = 5   -- the login hello waits this long at least
Comm.ROSTER_WAIT = 30  -- and, in a guild, for the roster, but no longer than this
Comm.FIRST_UPDATE = 60 -- the first update to everyone, after the hello
Comm.UPDATE_GAP = 300  -- then at most one this often, and only when it changed
Comm.MAX_UNKNOWN = 50  -- whispers kept from senders not known yet
Comm.UNKNOWN_WAIT = 60 -- each for this long at most

-- In memory only. queue: { { to, text, opts, group, tries, held } } sent oldest first. known: the
-- friends known to use Coffer this login, { ["w:" .. name] or ["b:" .. id] = recipient }. partials:
-- updates still missing parts (Share.Join). unknown: whispers from senders not on the roster or the
-- friends list yet, { { m, sender, at } } oldest first. answers: the hellos waiting for an answer, by
-- recipient key. online: the friends online at the last hello, by recipient key. hello: the login hello
-- waiting, { at, by }. lastPayload: the update last sent to everyone.
local state = {
  queue = {}, known = {}, nextAt = 0, backoff = Comm.BACKOFF, gen = 0, inPump = false,
  groups = 0, owed = false, lastPayload = nil, mid = nil,
  partials = {}, unknown = {}, answers = {}, online = {}, hello = nil, helloGone = false,
  rosterSeen = false, nextUpdate = nil,
}
Comm.state = state

local function db() return E.db() end
local function epoch() return tonumber((ask(E.api.time))) or 0 end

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

-- The name a sender's lines show under: the base name, marked with the game's FOREIGN_SERVER_LABEL (else
-- " (*)") when a realm is given, `home` is known and they differ.
function Comm.DisplayName(full, home)
  if type(full) ~= "string" then return "?" end
  local base, realm = full:match("^([^%-]*)%-(.*)$")
  if not base then return full end
  if realm ~= "" and type(home) == "string" and home ~= "" and realmKey(realm) ~= realmKey(home) then
    local label = E.api.FOREIGN_SERVER_LABEL
    return base .. (type(label) == "string" and label or " (*)")
  end
  return base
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

-- The rest of an update one of whose parts failed: its receivers would keep half of it, so all of it
-- goes. For an update to everyone (opts.everyone), lastPayload is cleared, and with `resend` the next
-- tick sends it again. A failed answer to a hello just goes: the friend's next hello, or the next update
-- to everyone, reaches them.
local function dropGroup(e, why, resend)
  local i = 1
  while i <= #state.queue do
    if state.queue[i].group == e.group then table.remove(state.queue, i) else i = i + 1 end
  end
  if e.opts.everyone then
    state.lastPayload = nil
    if resend then state.owed = true end
  end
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

-- The character friends' names, online or not.
local function friendNames()
  local list, fl = {}, E.api.C_FriendList
  if not fl then return list end
  local n = tonumber((ask(fl.GetNumFriends))) or 0
  for i = 1, n do
    local info = ask(fl.GetFriendInfoByIndex, i)
    local name = type(info) == "table" and plain(info.name)
    if type(name) == "string" and name ~= "" then list[#list + 1] = name end
  end
  return list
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

local function currentPayload(d)
  return ns.Share.Encode(ns.Share.Payload(d, epoch(), E.state.charKey))
end

-- One payload, in parts, to one recipient. Every part is queued before the first goes out, so a failure
-- can drop the whole update. everyone: part of an update to everyone (broadcast), not an answer.
local function sendPayload(d, to, payload, everyone)
  state.groups = state.groups + 1
  local group = state.groups
  for _, text in ipairs(ns.Share.Parts(payload, client(), shareID(d), nextMid())) do
    enqueue(to, text, { group = group, everyone = everyone })
  end
  pump()
end

-- The current update, in parts, to one recipient: the answer to a hello. lastPayload is what went to
-- everyone, so an answer leaves it alone, sent or failed.
function Comm.SendUpdate(to)
  local d = db()
  if not (d and Comm.Sharing()) then return end
  sendPayload(d, to, currentPayload(d))
end

-- The known friends a message to everyone goes to, as a list, so a send can't change the table being
-- walked. In a guild, a known friend on its roster is left out: the guild message already reaches them.
local function knownList(inGuild)
  local list, guild, h = {}, inGuild and guildNames() or {}, home()
  for _, to in pairs(state.known) do
    if not (to.kind == "whisper" and anyName(guild, to.name, h)) then list[#list + 1] = to end
  end
  return list
end

-- lastPayload is set before the sends, so a drop while sending clears it; a broadcast is the resend owed.
local function broadcast(d, payload)
  state.owed = false
  state.lastPayload = payload
  local inGuild = ask(E.api.IsInGuild) == true
  if inGuild then sendPayload(d, { kind = "guild" }, payload, true) end
  for _, to in ipairs(knownList(inGuild)) do sendPayload(d, to, payload, true) end
end

-- The update to the guild and to each known friend.
function Comm.Broadcast()
  local d = db()
  if not (d and Comm.Sharing()) then return end
  broadcast(d, currentPayload(d))
end

local function stops(d)
  local text = ns.Share.Message("stop", client(), d.shareID)
  local inGuild = ask(E.api.IsInGuild) == true
  if inGuild then Comm.Send({ kind = "guild" }, text, { stop = true }) end
  for _, to in ipairs(knownList(inGuild)) do Comm.Send(to, text, { stop = true }) end
end

-- The friends a hello reaches now (Recipients without the guild), by recipient key.
local function onlineFriends()
  local set = {}
  for _, to in ipairs(Comm.Recipients()) do
    if to.kind ~= "guild" then set[keyOf(to)] = true end
  end
  return set
end

-- A hello to everyone, then the first update to everyone FIRST_UPDATE later.
local function sayHello()
  state.hello = nil
  Comm.Hello()
  state.online = onlineFriends()
  state.helloGone = true
  state.nextUpdate = E.now() + Comm.FIRST_UPDATE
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
    sayHello()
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

-- Friends coming online ---------------------------------------------------------------------------------------

-- With sharing on, once the login hello has gone: a hello to each friend who wasn't online at the last
-- look. Called on FRIENDLIST_UPDATE, BN_FRIEND_INFO_CHANGED and BN_FRIEND_ACCOUNT_ONLINE.
function Comm.FriendsChanged()
  if not (state.helloGone and Comm.Sharing()) then return end
  local d = db()
  local text = ns.Share.Message("hello", client(), shareID(d))
  local now = {}
  for _, to in ipairs(Comm.Recipients()) do
    if to.kind ~= "guild" then
      local k = keyOf(to)
      now[k] = true
      if not state.online[k] then Comm.Send(to, text) end
    end
  end
  state.online = now
end

-- Receiving -----------------------------------------------------------------------------------------------------

local KIND_LETTER = { hello = "H", part = "U", stop = "S", check = "C" }
local CHANNEL_ROUTE = { GUILD = "guild", WHISPER = "whisper" }

local function drop(route, why) E.probe("board drop " .. route .. " " .. why) end

local function after(delay, fn)
  local api = E.api
  if not (api.C_Timer and type(api.C_Timer.After) == "function") then return false end
  ask(api.C_Timer.After, delay, fn)
  return true
end

-- One answer per recipient, a random few seconds after its hello, so a guild doesn't answer at once.
local function answer(to)
  if not Comm.Sharing() then return end
  local k = keyOf(to)
  if state.answers[k] then return end
  state.answers[k] = true
  local scheduled = after(math.random(2, 8), function()
    state.answers[k] = nil
    Comm.SendUpdate(to)
  end)
  if not scheduled then state.answers[k] = nil end
end

local function showNew()
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

-- An accepted message. sender is what the event named (a name, or a Battle.net game account id); to is
-- where an answer goes; name is the one its lines show under; learn: the sender becomes a known friend.
local function handle(route, m, sender, to, name, learn)
  E.probe(string.format("board got %s %s from %s", route, KIND_LETTER[m.kind], tostring(sender)))
  local d = db()
  if m.kind == "hello" then
    if learn then state.known[keyOf(to)] = to end
    answer(to)
  elseif m.kind == "part" then
    local payload = ns.Share.Join(state.partials, route:sub(1, 1) .. ":" .. tostring(sender), m, E.now())
    if payload == nil then return end
    local p = ns.Share.Decode(payload)
    if not p then return drop(route, "limits") end
    ns.Share.Apply(d, m.id, name, p, epoch())
    if learn then state.known[keyOf(to)] = to end
    showNew()
  elseif m.kind == "stop" then
    ns.Share.Stop(d, m.id)
    showNew()
  end
end

-- The checks every message passes first: a line of ours, for this game version, not a check (the
-- player's own test) and not the player's own. The message, or nil when dropped.
local function readable(route, text)
  local d = db()
  if not (d and type(d.peers) == "table") then return nil end
  local m = ns.Share.Parse(text)
  if not m then return drop(route, "parse") end
  if m.client ~= client() then return drop(route, "client") end
  if m.kind == "check" then return drop(route, "check") end
  if m.id == d.shareID then return drop(route, "own") end
  return m
end

-- A whisper is from a guild member (on the roster) or a character friend. A friend becomes known, in the
-- guild or not (a message to everyone leaves out the ones the guild reaches); a guild member who isn't a
-- friend doesn't.
local function whisperFrom(m, sender, guild, friends, h)
  local friend = anyName(friends, sender, h)
  if not (friend or anyName(guild, sender, h)) then return false end
  handle("whisper", m, sender, { kind = "whisper", name = sender }, Comm.DisplayName(sender, h), friend)
  return true
end

-- The whispers kept from senders not known yet, looked at again: one whose sender is known now is
-- handled, one kept for UNKNOWN_WAIT is dropped. Oldest first.
local function recheck()
  local list = state.unknown
  if #list == 0 then return end
  state.unknown = {}
  local h, guild, friends, t = home(), guildNames(), friendNames(), E.now()
  for _, e in ipairs(list) do
    local age = t - e.at
    if age <= Comm.UNKNOWN_WAIT + 1e-6 and whisperFrom(e.m, e.sender, guild, friends, h) then
      -- handled
    elseif age >= Comm.UNKNOWN_WAIT - 1e-6 then
      drop("whisper", "stranger")
    else
      state.unknown[#state.unknown + 1] = e
    end
  end
end

-- A whisper whose sender is neither on the roster nor a friend yet (the roster loads after login, so an
-- answer can come first) is kept for a while.
local function keep(m, sender)
  if #state.unknown >= Comm.MAX_UNKNOWN then return drop("whisper", "full") end
  state.unknown[#state.unknown + 1] = { m = m, sender = sender, at = E.now() }
  after(Comm.UNKNOWN_WAIT, recheck)
end

-- CHAT_MSG_ADDON: the guild channel, or a whisper from a guild member or a friend. Another addon's
-- prefix is no concern of Coffer's and writes nothing.
local function fromAddon(prefix, text, channel, sender)
  prefix, text, channel, sender = plain(prefix), plain(text), plain(channel), plain(sender)
  if prefix ~= Comm.PREFIX then return end
  local route = CHANNEL_ROUTE[channel] or (type(channel) == "string" and channel:lower()) or "?"
  local m = readable(route, text)
  if not m then return end
  if not CHANNEL_ROUTE[channel] then return drop(route, "channel") end
  if type(sender) ~= "string" or sender == "" then return drop(route, "sender") end
  if route == "guild" then
    return handle(route, m, sender, { kind = "whisper", name = sender }, Comm.DisplayName(sender, home()), false)
  end
  if not whisperFrom(m, sender, guildNames(), friendNames(), home()) then keep(m, sender) end
end

-- BN_CHAT_MSG_ADDON: a Battle.net friend whose game account is WoW on this game version.
local function fromBattleNet(prefix, text, _, senderID)
  prefix, text, senderID = plain(prefix), plain(text), plain(senderID)
  if prefix ~= Comm.PREFIX then return end
  local m = readable("bn", text)
  if not m then return end
  if type(senderID) ~= "number" then return drop("bn", "sender") end
  local api = E.api
  local info = api.C_BattleNet and ask(api.C_BattleNet.GetGameAccountInfoByID, senderID)
  if type(info) ~= "table" then return drop("bn", "stranger") end
  local wow = type(api.BNET_CLIENT_WOW) == "string" and api.BNET_CLIENT_WOW or "WoW"
  local project = plain(info.wowProjectID)
  if plain(info.clientProgram) ~= wow
      or (project ~= nil and api.WOW_PROJECT_ID ~= nil and project ~= api.WOW_PROJECT_ID) then
    return drop("bn", "game")
  end
  local char, realm = plain(info.characterName), plain(info.realmName)
  if type(char) ~= "string" or char == "" then return drop("bn", "stranger") end
  if type(realm) == "string" and realm ~= "" then char = char .. "-" .. realm end
  handle("bn", m, senderID, { kind = "bn", id = senderID }, Comm.DisplayName(char, home()), true)
end

-- The login hello --------------------------------------------------------------------------------------------

-- Goes once HELLO_DELAY has passed and, in a guild, the roster has come since it was asked for (or
-- ROSTER_WAIT has passed), so guildmates' whispered answers find them on it.
local function tryHello()
  local w = state.hello
  if not w then return end
  local t = E.now()
  if t < w.at - 1e-6 then return end
  if ask(E.api.IsInGuild) == true and not state.rosterSeen and t < w.by - 1e-6 then return end
  state.hello = nil
  if Comm.Sharing() then sayHello() end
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

-- PLAYER_ENTERING_WORLD: asks for the guild roster; at a login or reload, with sharing on, the hello
-- waits for it (tryHello). After a loading screen nothing else happens.
function Comm.Entered(isInitialLogin, isReloadingUi)
  local api = E.api
  state.rosterSeen = false
  if api.C_GuildInfo and type(api.C_GuildInfo.GuildRoster) == "function" then
    ask(api.C_GuildInfo.GuildRoster)
  elseif type(api.GuildRoster) == "function" then
    ask(api.GuildRoster)
  end
  if not (isInitialLogin or isReloadingUi) or not Comm.Sharing() then return end
  local t = E.now()
  state.hello = { at = t + Comm.HELLO_DELAY, by = t + Comm.ROSTER_WAIT }
  after(Comm.HELLO_DELAY, tryHello)
  after(Comm.ROSTER_WAIT, tryHello)
end

-- The ticker (every 30 s):
-- * incomplete updates and whispers kept too long go;
-- * an update to everyone a failed send cut short (lastPayload cleared and a resend owed) goes again,
--   once the login hello has gone;
-- * else, once nextUpdate has come, the update goes to everyone if it changed since it last did.
-- Both wait while a lockdown lasts.
function Comm.Tick()
  ns.Share.Expire(state.partials, E.now())
  recheck()
  tryHello()
  if not Comm.Sharing() or lockdown() then return end
  local d, t = db(), E.now()
  if state.owed and state.lastPayload == nil and state.helloGone then
    state.nextUpdate = t + Comm.UPDATE_GAP
    broadcast(d, currentPayload(d))
  elseif state.nextUpdate and t >= state.nextUpdate then
    state.nextUpdate = t + Comm.UPDATE_GAP
    local payload = currentPayload(d)
    if payload ~= state.lastPayload then broadcast(d, payload) end
  end
end

-- The events ----------------------------------------------------------------------------------------------------

local handlers = E.handlers
handlers.CHAT_MSG_ADDON = fromAddon
handlers.BN_CHAT_MSG_ADDON = fromBattleNet

function handlers.GUILD_ROSTER_UPDATE()
  state.rosterSeen = true
  recheck()
  tryHello()
end

function handlers.FRIENDLIST_UPDATE()
  recheck()
  Comm.FriendsChanged()
end

function handlers.BN_FRIEND_INFO_CHANGED() Comm.FriendsChanged() end
function handlers.BN_FRIEND_ACCOUNT_ONLINE() Comm.FriendsChanged() end
