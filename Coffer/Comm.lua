local _, ns = ...

-- Comm: the game glue of leaderboard sharing: the addon message prefix, the sharing switch and the three
-- routes, who gets a message, the send queue, what is listened to, the hello / answer / update / stop
-- conversation, hiding the game's "player not found" line after Coffer's own whisper, and the player's own
-- test commands (/coffer board check, echo and fake).
-- With sharing off nothing is sent, but the player's own check and the stop that goes out as sharing is
-- turned off; what arrives is still read, whatever the routes say. The routes are the guild, whispers to
-- character friends and Battle.net game data, never party, raid, instance or a channel. Every game call
-- goes through ask, every event argument through plain, and nothing that arrives can raise an error.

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
Comm.FRIENDS_GAP = 1   -- the friend lists are looked at no more often than this
Comm.HIDE_WAIT = 5     -- a "player not found" line this soon after Coffer whispered them is hidden
Comm.MAX_WHISPERED = 50 -- the names last whispered, kept for that
Comm.CHECK_WAIT = 10   -- a board check says what came back this long after it went
Comm.NOT_FOUND = "No player named '%s' is currently playing." -- when the client has no ERR_CHAT_PLAYER_NOT_FOUND_S

-- In memory only. queue: { { to, text, opts, group, tries, held } } sent oldest first. started: the group
-- of the update part last sent, whose rest a check waits behind (enqueue). owed: the update
-- to everyone is owed again (a route turned off); owedTo: the recipients owed a resend of one that failed
-- them, by recipient key. known: the friends known to use Coffer this login, { ["w:" .. name] or
-- ["b:" .. id] = recipient }. partials: updates still missing parts (Share.Join). unknown: whispers from
-- senders not on the roster or the friends list yet, { { m, sender, at } } oldest first. answers: the
-- hellos waiting for an answer, by recipient key. online: the friends a hello reached at the last look, by
-- recipient key. hello: the login hello waiting, { at, by }. lastPayload: the update last sent to
-- everyone. whispered: the names Coffer last whispered, { { name, at } } oldest first. friendsWait /
-- friendsAgain: a look at the friend lists ran less than FRIENDS_GAP ago / another is due when that wait
-- ends. hid: the last line hidden. guildNames / friendNames: the roster's and the friends list's names as
-- last read, { n, names } (guildIndex, friendIndex). showPending: lines that came in wait for the
-- window's next redraw (showNew). The test commands: echo is on (your own updates are
-- whispered to you too), echoPlayer is the last one that came back, fake is the list of made-up players,
-- check is the board check waiting for its results.
local state = {
  queue = {}, known = {}, nextAt = 0, backoff = Comm.BACKOFF, gen = 0, inPump = false,
  groups = 0, started = nil, owed = false, owedTo = {}, lastPayload = nil, mid = nil,
  partials = {}, unknown = {}, answers = {}, online = {}, hello = nil, helloGone = false,
  rosterSeen = false, nextUpdate = nil, whispered = {}, friendsWait = false, friendsAgain = false, hid = nil,
  guildNames = nil, friendNames = nil, showPending = false,
  echo = false, echoPlayer = nil, fake = nil, check = nil,
}
Comm.state = state

local function db() return E.db() end
local function epoch() return tonumber((ask(E.api.time))) or 0 end

local function home()
  local r = ask(E.api.GetNormalizedRealmName)
  if type(r) == "string" and r ~= "" then return r end
  return nil
end

-- The character being played, by the name chat writes it with, or nil when the client gives none.
-- WoW: Forever characters have surnames: chat, the guild roster and Battle.net write "Name Surname", a
-- whisper needs all of it, and UnitName("player") gives the two parts. So where the realm is unknown,
-- a second part is the surname. UnitNameUnmodified (the name as it is, not as a setting shows it) is read
-- first where the client has it.
local function myName()
  local n, second = ask(E.api.UnitNameUnmodified, "player")
  if type(n) ~= "string" or n == "" then n, second = ask(E.api.UnitName, "player") end
  if type(n) ~= "string" or n == "" then return nil end
  if not n:find(" ", 1, true) and type(second) == "string" and second ~= "" and not home() then
    n = n .. " " .. second
  end
  return n
end

-- A whisper to yourself: Name-Realm, or your name as myName gives it where the realm is unknown (Forever).
-- Nil with no name.
local function myself()
  local n, r = myName(), home()
  if not n then return nil end
  return { kind = "whisper", name = r and (n .. "-" .. r) or n }
end

-- The client letter this game sends and accepts.
local function client()
  local interface = tonumber((select(4, ask(E.api.GetBuildInfo))))
  return ns.Share.CLIENT_CODES[ns.Report.Client(interface)] or "u"
end

local function realmKey(r) return (r:lower():gsub("%s", "")) end

-- A name's parts: the character name, the surname (Forever writes "Name Surname") or nil, and the realm
-- (after the first "-") or nil.
local function nameParts(s)
  local head, realm = s:match("^([^%-]*)%-(.*)$")
  if not head then head = s end
  if realm == "" then realm = nil end
  local base, surname = head:match("^(%S*)%s+(.-)%s*$")
  if not base then base = head end
  if surname == "" then surname = nil end
  return base, surname, realm
end

-- The same character? The character names must match; surnames only when both names carry one (the
-- client can leave it out); a missing realm matches `home`, or anything while `home` is unknown.
function Comm.SameName(a, b, home)
  if type(a) ~= "string" or type(b) ~= "string" then return false end
  local an, as, ar = nameParts(a)
  local bn, bs, br = nameParts(b)
  if an ~= bn then return false end
  if as and bs and as:lower() ~= bs:lower() then return false end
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

-- The three routes, each saved in its own setting and on unless it is false, so every save starts with
-- all three on.
local ROUTE_FIELD = { guild = "shareGuild", friends = "shareFriends", bnet = "shareBnet" }

function Comm.Route(kind)
  local field = ROUTE_FIELD[kind]
  if not field then return false end
  local d = db()
  local s = d and type(d.settings) == "table" and d.settings
  return not (s and s[field] == false)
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

-- Run fn in `delay` seconds. False when the client has no timer.
local function after(delay, fn)
  local api = E.api
  if not (api.C_Timer and type(api.C_Timer.After) == "function") then return false end
  ask(api.C_Timer.After, delay, fn)
  return true
end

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
-- goes. With `resend`, a group of an update to everyone (opts.everyone) owes its own recipient a resend,
-- which the next tick sends (owedTo); the others got it, so lastPayload stays. A resend, an answer to a
-- hello and the whisper to yourself aren't updates to everyone, so their failure owes nothing: the next
-- update to everyone, or the friend's next hello, reaches them.
local function dropGroup(e, why, resend)
  local i = 1
  while i <= #state.queue do
    if state.queue[i].group == e.group then table.remove(state.queue, i) else i = i + 1 end
  end
  if resend and e.opts.everyone then state.owedTo[keyOf(e.to)] = e.to end
  E.probe("board drop " .. ROUTE[e.to.kind] .. " " .. why)
end

-- A name Coffer whispers, with the time, for HideSystem: the last MAX_WHISPERED names, newest last.
local function remember(name)
  local list = state.whispered
  for i = #list, 1, -1 do
    if list[i].name == name then table.remove(list, i) end
  end
  list[#list + 1] = { name = name, at = E.now() }
  while #list > Comm.MAX_WHISPERED do table.remove(list, 1) end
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
  remember(to.name)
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
          e.opts.result = r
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
          if e.group then state.started = e.group end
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
-- stop (opts.stop). A check goes to the front, behind any check already there, so an update queued
-- before it can't hold it past its report. But it waits behind the rest of an update already started:
-- in front of it, a check held by a lockdown would keep that rest from timing out (and being sent again),
-- and its receivers would get half an update. opts.group ties the parts of one update together; opts.echo
-- marks a whisper to yourself (board echo), which no route reaches or drops. opts.result is the game's
-- answer to the last try.
local function enqueue(to, text, opts)
  opts = opts or {}
  if type(to) ~= "table" or not ROUTE[to.kind] then return false end
  if not (Comm.Sharing() or opts.test or opts.stop) then
    E.probe("board drop " .. tostring(ROUTE[to.kind]) .. " off")
    return false
  end
  local q, e = state.queue, { to = to, text = text, opts = opts, group = opts.group }
  if opts.test then
    local i = 1
    while q[i] and (q[i].opts.test or (state.started and q[i].group == state.started)) do i = i + 1 end
    table.insert(q, i, e)
  else
    q[#q + 1] = e
  end
  return true
end

function Comm.Send(to, text, opts)
  local ok = enqueue(to, text, opts)
  if ok then pump() end
  return ok
end

-- Who gets a message ------------------------------------------------------------------------------------------

-- Names are looked up by their character name (before any surname or realm), lowercased, so finding one
-- doesn't walk a whole roster: index[base:lower()] = the full names with that base. Comm.SameName decides
-- among those, so its surname and realm rules (and its case) still apply.
local NONE = {}

local function nameKey(name) return (name:match("^[^%- ]*")):lower() end

local function addName(index, name)
  local k = nameKey(name)
  local list = index[k]
  if not list then
    list = {}
    index[k] = list
  end
  list[#list + 1] = name
end

-- Is `name` (the same character, by Comm.SameName with home h) in the index?
local function found(index, name, h)
  if type(name) ~= "string" then return false end
  local list = index[nameKey(name)]
  if not list then return false end
  for _, n in ipairs(list) do
    if Comm.SameName(n, name, h) then return true end
  end
  return false
end

-- The guild roster's names, remembered until GUILD_ROSTER_UPDATE or until the member count changes
-- (state.guildNames = { n, names }); none outside a guild.
local function guildIndex()
  if ask(E.api.IsInGuild) ~= true then return NONE end
  local n = tonumber((ask(E.api.GetNumGuildMembers))) or 0
  local g = state.guildNames
  if g and g.n == n then return g.names end
  local names = {}
  for i = 1, n do
    local name = ask(E.api.GetGuildRosterInfo, i)
    if type(name) == "string" and name ~= "" then addName(names, name) end
  end
  state.guildNames = { n = n, names = names }
  return names
end

local function friendCount()
  local fl = E.api.C_FriendList
  return fl and tonumber((ask(fl.GetNumFriends))) or 0
end

-- fn(name, connected) for each of the first n character friends, in list order.
local function eachFriend(n, fn)
  local fl = E.api.C_FriendList
  if not fl then return end
  for i = 1, n do
    local info = ask(fl.GetFriendInfoByIndex, i)
    local name = type(info) == "table" and plain(info.name)
    if type(name) == "string" and name ~= "" then fn(name, plain(info.connected) == true) end
  end
end

-- The character friends' names, online or not, remembered until FRIENDLIST_UPDATE or until their count
-- changes (state.friendNames = { n, names }).
local function friendIndex()
  local n = friendCount()
  local f = state.friendNames
  if f and f.n == n then return f.names end
  local names = {}
  eachFriend(n, function(name) addName(names, name) end)
  state.friendNames = { n = n, names = names }
  return names
end

-- The character friends connected now, read afresh (the list is short, and who is online changes all
-- the time): their names in list order, and the same as an index.
local function onlineFriends()
  local list, index = {}, {}
  eachFriend(friendCount(), function(name, connected)
    if connected then
      list[#list + 1] = name
      addName(index, name)
    end
  end)
  return list, index
end

-- A Battle.net game account on WoW, on this game version.
local function sameGame(info)
  local api = E.api
  local wow = type(api.BNET_CLIENT_WOW) == "string" and api.BNET_CLIENT_WOW or "WoW"
  local project = plain(info.wowProjectID)
  return plain(info.clientProgram) == wow
    and (project == nil or api.WOW_PROJECT_ID == nil or project == api.WOW_PROJECT_ID)
end

-- A game account online now, on WoW and this game version.
local function playing(info)
  return type(info) == "table" and plain(info.isOnline) ~= false and sameGame(info)
end

-- The character a game account plays, as Name-Realm (Name when there's no realm), or nil.
local function bnChar(info)
  local char, realm = plain(info.characterName), plain(info.realmName)
  if type(char) ~= "string" or char == "" then return nil end
  if type(realm) == "string" and realm ~= "" then char = char .. "-" .. realm end
  return char
end

-- A game account's info when it is online now, on WoW and this game version; else nil.
local function bnOnline(id)
  local bn = E.api.C_BattleNet
  local info = bn and ask(bn.GetGameAccountInfoByID, id)
  if not playing(info) then return nil end
  return info
end

-- The routes on now. guild: the guild route is on and the player is in a guild.
local function routes()
  return {
    guild = Comm.Route("guild") and ask(E.api.IsInGuild) == true,
    friends = Comm.Route("friends"),
    bnet = Comm.Route("bnet"),
  }
end

-- Everyone a hello goes to, by the routes on: the guild channel; each online character friend the guild
-- doesn't reach; each online Battle.net account on this game version whose character neither the guild
-- nor a character friend's whisper reaches.
function Comm.Recipients()
  local api, out, h, r = E.api, {}, home(), routes()
  if r.guild then out[#out + 1] = { kind = "guild" } end
  local guild = r.guild and guildIndex() or NONE
  local whispered = {}
  if r.friends then
    for _, name in ipairs((onlineFriends())) do
      if not found(guild, name, h) then
        addName(whispered, name)
        out[#out + 1] = { kind = "whisper", name = name }
      end
    end
  end
  local bn, seen = api.C_BattleNet, {}
  if r.bnet and bn then
    local total = tonumber((ask(api.BNGetNumFriends))) or 0
    for i = 1, total do
      local accounts = tonumber((ask(bn.GetFriendNumGameAccounts, i))) or 0
      for j = 1, accounts do
        local info = ask(bn.GetFriendGameAccountInfo, i, j)
        local id = type(info) == "table" and plain(info.gameAccountID)
        if id ~= nil and id ~= false and not seen[id] and playing(info) then
          local char = bnChar(info)
          if not (char and (found(guild, char, h) or found(whispered, char, h))) then
            seen[id] = true
            out[#out + 1] = { kind = "bn", id = id }
          end
        end
      end
    end
  end
  return out
end

-- Messages --------------------------------------------------------------------------------------------------------

-- A hello to everyone who might use Coffer. Returns the recipients it went to.
function Comm.Hello()
  local d = db()
  if not (d and Comm.Sharing()) then return {} end
  local text = ns.Share.Message("hello", client(), shareID(d))
  local list = Comm.Recipients()
  for _, to in ipairs(list) do Comm.Send(to, text) end
  return list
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
-- can drop the whole update. everyone: part of an update to everyone (broadcast), not an answer. echo:
-- the whisper to yourself (board echo).
local function sendPayload(d, to, payload, everyone, echo)
  state.groups = state.groups + 1
  local group = state.groups
  for _, text in ipairs(ns.Share.Parts(payload, client(), shareID(d), nextMid())) do
    enqueue(to, text, { group = group, everyone = everyone, echo = echo })
  end
  pump()
end

-- With board echo on and sharing on, the update whispered to yourself, whatever the routes say. It isn't
-- an update to everyone, so its failure leaves lastPayload and owed alone.
local function echoUpdate(d, payload)
  local to = myself()
  if state.echo and to and Comm.Sharing() then sendPayload(d, to, payload, false, true) end
end

-- The current update, in parts, to one recipient: the answer to a hello. lastPayload is what went to
-- everyone, so an answer leaves it alone, sent or failed.
function Comm.SendUpdate(to)
  local d = db()
  if not (d and Comm.Sharing()) then return end
  sendPayload(d, to, currentPayload(d))
end

-- The known friends a message to everyone goes to by the routes r (as routes() gives them), as a list, so
-- a send can't change the table being walked:
-- * with the friends route, each known character friend connected now whom the guild doesn't reach;
-- * with the Battle.net route, each known account online now on this game version whose character neither
--   the guild nor one of those whispers reaches.
-- The guild reaches its roster only while the guild route is on.
local function knownList(r)
  local list, h = {}, home()
  local guild = r.guild and guildIndex() or NONE
  local whispered = {}
  if r.friends then
    local _, connected = onlineFriends()
    for _, to in pairs(state.known) do
      if to.kind == "whisper" and found(connected, to.name, h) and not found(guild, to.name, h) then
        list[#list + 1] = to
        addName(whispered, to.name)
      end
    end
  end
  if r.bnet then
    for _, to in pairs(state.known) do
      local info = to.kind == "bn" and bnOnline(to.id)
      if info then
        local char = bnChar(info)
        if not (char and (found(guild, char, h) or found(whispered, char, h))) then list[#list + 1] = to end
      end
    end
  end
  return list
end

-- The update to everyone. It settles every resend owed (owed and owedTo), and a recipient it fails is
-- owed one again (dropGroup). With board echo on, it is whispered to you too.
local function broadcast(d, payload)
  state.owed = false
  state.owedTo = {}
  state.lastPayload = payload
  local r = routes()
  if r.guild then sendPayload(d, { kind = "guild" }, payload, true) end
  for _, to in ipairs(knownList(r)) do sendPayload(d, to, payload, true) end
  echoUpdate(d, payload)
end

-- The update to the guild and to each known friend, by the routes on.
function Comm.Broadcast()
  local d = db()
  if not (d and Comm.Sharing()) then return end
  broadcast(d, currentPayload(d))
end

-- The current update, once, to each recipient owed a resend whom a route on still reaches (the guild
-- with the guild route on; a friend as an update to everyone would reach them now). It isn't an update
-- to everyone: lastPayload stays, and a recipient it fails isn't owed again until the next one.
local function resendOwed(d)
  local owed = state.owedTo
  state.owedTo = {}
  local r, payload = routes(), currentPayload(d)
  if owed.guild and r.guild then sendPayload(d, { kind = "guild" }, payload) end
  for _, to in ipairs(knownList(r)) do
    if owed[keyOf(to)] then sendPayload(d, to, payload) end
  end
end

-- The stops as sharing goes off: to everyone an update to everyone would reach now.
local function stops(d)
  local text = ns.Share.Message("stop", client(), d.shareID)
  local r = routes()
  if r.guild then Comm.Send({ kind = "guild" }, text, { stop = true }) end
  for _, to in ipairs(knownList(r)) do Comm.Send(to, text, { stop = true }) end
end

-- The friends in a list of recipients (all but the guild), by recipient key.
local function friendKeys(list)
  local set = {}
  for _, to in ipairs(list) do
    if to.kind ~= "guild" then set[keyOf(to)] = true end
  end
  return set
end

-- A hello to everyone, then the first update to everyone FIRST_UPDATE later.
local function sayHello()
  state.hello = nil
  state.online = friendKeys(Comm.Hello())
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
    state.owedTo = {}
    state.lastPayload = nil
    if was and type(d.shareID) == "string" then stops(d) end
  end
  refresh()
  return true
end

-- Friends coming online ---------------------------------------------------------------------------------------

-- A hello to each friend a hello reaches now who wasn't reached at the last look.
local function lookAtFriends()
  if not (state.helloGone and Comm.Sharing()) then return end
  local d = db()
  local text = ns.Share.Message("hello", client(), shareID(d))
  local list = Comm.Recipients()
  for _, to in ipairs(list) do
    if to.kind ~= "guild" and not state.online[keyOf(to)] then Comm.Send(to, text) end
  end
  state.online = friendKeys(list)
end

-- With sharing on, once the login hello has gone. Called on FRIENDLIST_UPDATE, BN_FRIEND_INFO_CHANGED
-- and BN_FRIEND_ACCOUNT_ONLINE, which can come many times a second: the first is looked at at once,
-- those in the FRIENDS_GAP after it once that wait ends.
function Comm.FriendsChanged()
  if not (state.helloGone and Comm.Sharing()) then return end
  if state.friendsWait then
    state.friendsAgain = true
    return
  end
  state.friendsWait = after(Comm.FRIENDS_GAP, function()
    state.friendsWait = false
    if state.friendsAgain then
      state.friendsAgain = false
      Comm.FriendsChanged()
    end
  end)
  lookAtFriends()
end

-- Choosing who gets it ---------------------------------------------------------------------------------------

-- The kind of recipient each route reaches, but the guild channel.
local ROUTE_KIND = { friends = "whisper", bnet = "bn" }

-- With route `kind` just turned off: what's queued on it that no route still on reaches goes, a whole
-- update at a time, so no half update follows. That's the guild channel, or a whisper to someone who is
-- neither a friend (friends route on) nor on the roster (guild route on), or Battle.net. Stops, the
-- player's own checks and the whisper to yourself (board echo) stay.
local function dropQueued(kind)
  local r, h = routes(), home()
  local guild = r.guild and guildIndex() or NONE
  local friends = r.friends and friendIndex() or NONE
  local function gone(to)
    if to.kind == "guild" then return kind == "guild" end
    if to.kind == "bn" then return kind == "bnet" end
    return kind ~= "bnet" and not (found(guild, to.name, h) or found(friends, to.name, h))
  end
  local i = 1
  while state.queue[i] do
    local e = state.queue[i]
    if not (e.opts.stop or e.opts.test or e.opts.echo) and gone(e.to) then
      if e.group then dropGroup(e, "off", false) else
        table.remove(state.queue, i)
        E.probe("board drop " .. ROUTE[e.to.kind] .. " off")
      end
    else
      i = i + 1
    end
  end
end

-- A route turned off with sharing on: what's still queued on it goes; a stop to the players on it whom no
-- route still on reaches (the guild channel; or each known character friend, but one whose known
-- Battle.net account the Battle.net route reaches; or each known Battle.net account). Then, once an
-- update to everyone has gone, it is owed again, so the next tick sends it to the routes still on;
-- before that, the first update (FIRST_UPDATE) does.
local function routeOff(d, kind)
  local sent = state.lastPayload ~= nil
  dropQueued(kind)
  local text = ns.Share.Message("stop", client(), shareID(d))
  if kind == "guild" then
    if ask(E.api.IsInGuild) == true then Comm.Send({ kind = "guild" }, text, { stop = true }) end
  else
    local r, h, played = routes(), home(), {}
    r[kind] = true
    if kind == "friends" and r.bnet then
      for _, to in pairs(state.known) do
        local info = to.kind == "bn" and bnOnline(to.id)
        local char = info and bnChar(info)
        if char then addName(played, char) end
      end
    end
    for _, to in ipairs(knownList(r)) do
      if to.kind == ROUTE_KIND[kind] and not (to.kind == "whisper" and found(played, to.name, h)) then
        Comm.Send(to, text, { stop = true })
      end
    end
  end
  if sent then
    state.lastPayload = nil
    state.owed = true
  end
end

-- Turn one route ("guild", "friends" or "bnet") on or off. With sharing on:
-- * off: what's queued on it goes, its players are told to drop your lines, your update is resent to the
--   rest (once one has gone to everyone), and a hello goes to each friend a route still on reaches now
--   and didn't before (a guildmate on Battle.net, say);
-- * on: a hello on that route, and the next update to everyone goes out even if it didn't change, so its
--   players get your lines within UPDATE_GAP.
-- With sharing off, only the setting changes.
function Comm.SetRoute(kind, on)
  local field, d = ROUTE_FIELD[kind], db()
  if not (field and d) then return end
  d.settings = d.settings or {}
  on = on and true or false
  local was = Comm.Route(kind)
  d.settings[field] = on
  if was ~= on and Comm.Sharing() then
    if on then
      local list = Comm.Recipients()
      local text = ns.Share.Message("hello", client(), shareID(d))
      for _, to in ipairs(list) do
        if to.kind == (ROUTE_KIND[kind] or "guild") then Comm.Send(to, text) end
      end
      state.online = friendKeys(list)
      state.lastPayload = nil
    else
      routeOff(d, kind)
      lookAtFriends()
    end
  end
  refresh()
end

-- Receiving -----------------------------------------------------------------------------------------------------

local KIND_LETTER = { hello = "H", part = "U", stop = "S", check = "C" }
local CHANNEL_ROUTE = { GUILD = "guild", WHISPER = "whisper" }

local function drop(route, why) E.probe("board drop " .. route .. " " .. why) end

-- Is one of the routes that reach a sender on? via: { guild = bool, friends = bool, bnet = bool }.
local function reached(via)
  for kind, yes in pairs(via) do
    if yes and Comm.Route(kind) then return true end
  end
  return false
end

-- One answer per recipient, a random few seconds after its hello, so a guild doesn't answer at once.
-- Only while a route that reaches the sender is on, looked at again as it goes.
local function answer(to, via)
  if not (Comm.Sharing() and reached(via)) then return end
  local k = keyOf(to)
  if state.answers[k] then return end
  state.answers[k] = true
  local scheduled = after(math.random(2, 8), function()
    state.answers[k] = nil
    if reached(via) then Comm.SendUpdate(to) end
  end)
  if not scheduled then state.answers[k] = nil end
end

-- The window shows the board's lines as they are now.
local function redraw()
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

-- Lines that came in show at most once a second: the first schedules a redraw a second later, and those
-- before it ride along (a guild sending at once would otherwise redraw the window for each). At once
-- without a timer.
local function showNew()
  if state.showPending then return end
  state.showPending = after(1, function()
    state.showPending = false
    redraw()
  end)
  if not state.showPending then redraw() end
end

-- An accepted message. sender is what the event named (a name, or a Battle.net game account id); to is
-- where an answer goes; name is the one its lines show under; learn: the sender becomes a known friend
-- (whatever the routes say); via: the routes that reach the sender (answer); from: the character that
-- sent it, "Name-Realm" (saved with its lines: one character is one player). A stop forgets the sender.
local function handle(route, m, sender, to, name, learn, via, from)
  E.probe(string.format("board got %s %s from %s", route, KIND_LETTER[m.kind], tostring(sender)))
  local d = db()
  if m.kind == "hello" then
    if learn then state.known[keyOf(to)] = to end
    answer(to, via)
  elseif m.kind == "part" then
    local payload = ns.Share.Join(state.partials, route:sub(1, 1) .. ":" .. tostring(sender), m, E.now())
    if payload == nil then return end
    local p = ns.Share.Decode(payload)
    if not p then return drop(route, "limits") end
    local h = home()
    ns.Share.Apply(d, m.id, name, p, epoch(), from, function(a, b) return Comm.SameName(a, b, h) end)
    if learn then state.known[keyOf(to)] = to end
    showNew()
  elseif m.kind == "stop" then
    ns.Share.Stop(d, m.id)
    state.known[keyOf(to)] = nil
    showNew()
  end
end

-- A board check came back (readable has made sure you sent it, on the guild channel or by whisper). It
-- counts only while it is pending and carries its nonce: the guild channel answers for the guild message,
-- a whisper for the whisper. Never saved or answered.
local function checked(route, m, sender)
  local c = state.check
  if not (c and m.nonce == c.nonce) then return drop(route, "check") end
  E.probe(string.format("board got %s C from %s", route, tostring(sender)))
  c.back[route == "guild" and "guild" or "whisper"] = true
end

-- A part of your own update with board echo on: once whole, it is the echo player, as another player
-- would see it. Never in db.peers, never learnt or answered.
local function echoed(route, m, sender)
  E.probe(string.format("board got %s U from %s", route, tostring(sender)))
  local payload = ns.Share.Join(state.partials, "echo", m, E.now())
  if payload == nil then return end
  local p = ns.Share.Decode(payload)
  if not p then return drop(route, "limits") end
  local name = type(sender) == "string" and Comm.DisplayName(sender, home()) or myName() or "?"
  state.echoPlayer = { id = m.id, name = name, heard = epoch(), chars = p.chars, names = p.names, mark = "echo" }
  showNew()
end

-- Sent by the character being played: the sender's name is yours (Forever's realm-less names match by the
-- base name).
local function fromMe(sender)
  local me = myName()
  return me ~= nil and type(sender) == "string" and Comm.SameName(sender, me, home())
end

-- The checks every message passes first: a line of ours, for this game version. Then the player's own
-- tests, which go no further: a board check, and with board echo on, a part of your own update, each
-- only when you sent it on the guild channel or by whisper (chat: the message came as one of those).
-- Any other check, and anything else carrying your id, is dropped. The message, or nil when dropped or
-- taken.
local function readable(route, text, sender, chat)
  local d = db()
  if not (d and type(d.peers) == "table") then return nil end
  local m = ns.Share.Parse(text)
  if not m then return drop(route, "parse") end
  if m.client ~= client() then return drop(route, "client") end
  if m.kind == "check" then
    if chat and fromMe(sender) then return checked(route, m, sender) end
    return drop(route, "check")
  end
  if m.id == d.shareID then
    if m.kind == "part" and state.echo and chat and fromMe(sender) then return echoed(route, m, sender) end
    return drop(route, "own")
  end
  return m
end

-- A whisper is from a guild member (on the roster) or a character friend. A friend becomes known, in the
-- guild or not (a message to everyone leaves out the ones the guild reaches); a guild member who isn't a
-- friend doesn't. A hello is answered by the guild route for a member, the friends route for a friend.
local function whisperFrom(m, sender, h)
  local friend = found(friendIndex(), sender, h)
  local member = found(guildIndex(), sender, h)
  if not (friend or member) then return false end
  handle("whisper", m, sender, { kind = "whisper", name = sender }, Comm.DisplayName(sender, h), friend,
    { guild = member, friends = friend }, sender)
  return true
end

-- The whispers kept from senders not known yet, looked at again: one whose sender is known now is
-- handled, one kept for UNKNOWN_WAIT is dropped. Oldest first.
local function recheck()
  local list = state.unknown
  if #list == 0 then return end
  state.unknown = {}
  local h, t = home(), E.now()
  for _, e in ipairs(list) do
    local age = t - e.at
    if age <= Comm.UNKNOWN_WAIT + 1e-6 and whisperFrom(e.m, e.sender, h) then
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
-- prefix is no concern of Coffer's and writes nothing. A guild-channel sender who is a connected
-- character friend becomes known, so the friends route reaches them with the guild route off; their
-- hello is answered by either route.
local function fromAddon(prefix, text, channel, sender)
  prefix, text, channel, sender = plain(prefix), plain(text), plain(channel), plain(sender)
  if prefix ~= Comm.PREFIX then return end
  local route = CHANNEL_ROUTE[channel] or (type(channel) == "string" and channel:lower()) or "?"
  local m = readable(route, text, sender, CHANNEL_ROUTE[channel] ~= nil)
  if not m then return end
  if not CHANNEL_ROUTE[channel] then return drop(route, "channel") end
  if type(sender) ~= "string" or sender == "" then return drop(route, "sender") end
  if route == "guild" then
    local h = home()
    -- Most guild senders aren't friends: the remembered list says so without reading who is online.
    local friend = found(friendIndex(), sender, h) and found(select(2, onlineFriends()), sender, h)
    return handle(route, m, sender, { kind = "whisper", name = sender }, Comm.DisplayName(sender, h), friend,
      { guild = true, friends = friend }, sender)
  end
  if not whisperFrom(m, sender, home()) then keep(m, sender) end
end

-- BN_CHAT_MSG_ADDON: a Battle.net friend whose game account is WoW on this game version.
local function fromBattleNet(prefix, text, _, senderID)
  prefix, text, senderID = plain(prefix), plain(text), plain(senderID)
  if prefix ~= Comm.PREFIX then return end
  local m = readable("bn", text, senderID, false)
  if not m then return end
  if type(senderID) ~= "number" then return drop("bn", "sender") end
  local api = E.api
  local info = api.C_BattleNet and ask(api.C_BattleNet.GetGameAccountInfoByID, senderID)
  if type(info) ~= "table" then return drop("bn", "stranger") end
  if not sameGame(info) then return drop("bn", "game") end
  local char = bnChar(info)
  if not char then return drop("bn", "stranger") end
  handle("bn", m, senderID, { kind = "bn", id = senderID }, Comm.DisplayName(char, home()), true, { bnet = true },
    char)
end

-- The offline line ---------------------------------------------------------------------------------------------

-- The game's "player not found" line as a pattern capturing the name: ERR_CHAT_PLAYER_NOT_FOUND_S (a %s
-- format), else NOT_FOUND, its magic characters escaped. Nil when the format has no %s.
local function notFoundPattern()
  local fmt = E.api.ERR_CHAT_PLAYER_NOT_FOUND_S
  if type(fmt) ~= "string" then fmt = Comm.NOT_FOUND end
  local head, tail = fmt:match("^(.-)%%%d*%$?s(.*)$")
  if not head then return nil end
  local function esc(s) return (s:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0")) end
  return "^" .. esc(head) .. "(.+)" .. esc(tail) .. "$"
end

-- True when msg is the game's "player not found" line for a name Coffer whispered in the last HIDE_WAIT
-- seconds: the line is Coffer's doing, so it is hidden. The name stays remembered (the chat filter asks
-- once per chat frame) and leaves the known friends.
function Comm.HideSystem(msg)
  msg = plain(msg)
  if type(msg) ~= "string" or #state.whispered == 0 then return false end
  local pattern = notFoundPattern()
  local name = pattern and msg:match(pattern)
  if not name then return false end
  local t, h = E.now(), home()
  for i = #state.whispered, 1, -1 do
    local w = state.whispered[i]
    if t - w.at <= Comm.HIDE_WAIT + 1e-6 and Comm.SameName(w.name, name, h) then
      for k, to in pairs(state.known) do
        if to.kind == "whisper" and Comm.SameName(to.name, name, h) then state.known[k] = nil end
      end
      if not (state.hid and state.hid.msg == msg and state.hid.at == t) then
        state.hid = { msg = msg, at = t }
        E.probe("board hide " .. name)
      end
      return true
    end
  end
  return false
end

-- The login hello --------------------------------------------------------------------------------------------

-- Goes once HELLO_DELAY has passed and the roster has come since it was asked for (or ROSTER_WAIT has
-- passed), so guildmates' whispered answers find them on it. It waits for the roster whatever IsInGuild
-- says at login (it can say no for the first seconds); whether the guild gets it is read as it goes.
local function tryHello()
  local w = state.hello
  if not w then return end
  local t = E.now()
  if t < w.at - 1e-6 then return end
  if not state.rosterSeen and t < w.by - 1e-6 then return end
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
-- * the update to everyone owed again after a route went off (lastPayload cleared) goes, once the login
--   hello has gone;
-- * else, once nextUpdate has come, the update goes to everyone if it changed since it last did;
-- * then, unless that sent it, the recipients owed a resend (owedTo) get it, once the login hello has gone.
-- All wait while a lockdown lasts.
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
  if state.helloGone and next(state.owedTo) then resendOwed(d) end
end

-- The test commands -------------------------------------------------------------------------------------------

local CLIENT_NAMES = {
  retail = "Retail", mists = "Mists Classic", era = "Classic Era", tbc = "TBC Anniversary", forever = "WoW Forever",
}

local function clientName()
  local interface = tonumber((select(4, ask(E.api.GetBuildInfo))))
  return CLIENT_NAMES[ns.Report.Client(interface)] or "unknown client"
end

-- Is the message sent with these opts still queued (waiting, retrying or held by a lockdown)?
local function queued(opts)
  for _, e in ipairs(state.queue) do
    if e.opts == opts then return true end
  end
  return false
end

-- What a check heard on one path ("guild" or "whisper"): yes when it came back, not sent yet while it is
-- still queued, else the game's refusal of its last try, else no.
local function cameBack(c, path)
  if c.back[path] then return "yes" end
  if c.sent[path] and queued(c.sent[path]) then return "not sent yet" end
  local r = c.sent[path] and c.sent[path].result
  if type(r) == "number" and r ~= 0 then return "not sent (result " .. tostring(r) .. ")" end
  return "no"
end

-- /coffer board check: a check message to the guild (when in one) and a whisper to yourself, whatever the
-- sharing setting and the routes say; what came back is said CHECK_WAIT after it goes. A second check while one
-- is pending has its own nonce and its own report, and the first's nonce no longer counts.
local function check()
  local c = { nonce = math.random(1, 999999999), back = {}, sent = {} }
  state.check = c
  local text = ns.Share.Message("check", client(), c.nonce)
  local head = "Coffer board check (" .. clientName() .. "): "
  local guild = ask(E.api.IsInGuild) == true
  if guild then
    c.sent.guild = { test = true }
    Comm.Send({ kind = "guild" }, text, c.sent.guild)
  end
  local to = myself()
  if to then
    c.sent.whisper = { test = true }
    Comm.Send(to, text, c.sent.whisper)
  end
  -- What is queued ahead of it (the rest of an update half sent, an earlier check) goes first, one
  -- SEND_GAP each, so the report waits that much longer and still comes CHECK_WAIT after the check goes.
  local wait = Comm.CHECK_WAIT
  for i, e in ipairs(state.queue) do
    if e.opts == c.sent.guild or e.opts == c.sent.whisper then
      wait = wait + (i - 1) * Comm.SEND_GAP
      break
    end
  end
  E.Say(head .. (guild and "sent a test message to your guild and a whisper to yourself"
    or "sent a whisper to yourself (you're not in a guild)") .. "; results in " .. wait .. " seconds.")
  local function report()
    if state.check == c then state.check = nil end
    E.Say(head .. "guild message came back: " .. (guild and cameBack(c, "guild") or "not in a guild")
      .. ". Whisper to yourself came back: " .. cameBack(c, "whisper") .. ".")
  end
  if not after(wait, report) then report() end
end

-- /coffer board echo: on, your own update is whispered to you too (at once, and with every update to
-- everyone) and shows on your board as "<name> (echo)"; off, the echo player and any whisper to yourself
-- still queued go. Not saved.
local function echo()
  state.echo = not state.echo
  if state.echo then
    local text = 'Coffer: board echo on until /reload; your own shared lines show as "' .. (myName() or "?") .. ' (echo)".'
    if not Comm.Sharing() then text = text .. " Sharing is off, so nothing goes out until you turn it on." end
    E.Say(text)
    local d = db()
    if d then echoUpdate(d, currentPayload(d)) end
    return
  end
  local i = 1
  while state.queue[i] do
    local e = state.queue[i]
    if e.opts.echo and e.group then
      dropGroup(e, "off", false)
    elseif e.opts.echo then
      table.remove(state.queue, i)
      E.probe("board drop whisper off")
    else
      i = i + 1
    end
  end
  state.echoPlayer = nil
  E.Say("Coffer: board echo off.")
  redraw()
end

-- The made-up players of board fake, in id order: each character { class, level, acts } (the first the
-- one being played), each activity { minutes, gold an hour }. Minutes are multiples of 12, so every
-- zone's share comes to whole seconds and whole copper.
local FAKE = {
  { name = "Ashgrove", chars = {
    { "DRUID", 60, { herbing = { 180, 42 }, skinning = { 96, 28 } } },
  } },
  { name = "Bramblewood", chars = {
    { "WARRIOR", 58, { mining = { 240, 55 }, mob = { 120, 18 } } },
    { "HUNTER", 34, { skinning = { 72, 22 }, herbing = { 48, 16 } } },
  } },
  { name = "Corvina", chars = {
    { "MAGE", 60, { mob = { 300, 64 }, fishing = { 60, 12 } } },
    { "PRIEST", 45, { herbing = { 144, 38 }, mining = { 84, 31 } } },
    { "ROGUE", 27, { skinning = { 48, 14 }, mob = { 96, 20 }, fishing = { 60, 10 } } },
  } },
  { name = "Dunmere", daysAgo = 3, chars = {
    { "PALADIN", 52, { mining = { 360, 71 }, mob = { 156, 47 }, herbing = { 108, 35 } } },
  } },
  { name = "Elowen", chars = {
    { "SHAMAN", 60, { fishing = { 216, 26 }, herbing = { 132, 49 } } },
    { "WARLOCK", 41, { mob = { 168, 33 }, skinning = { 60, 19 } } },
  } },
  { name = "Fenwick", chars = {
    { "ROGUE", 60, { skinning = { 288, 86 }, mob = { 204, 90 }, mining = { 192, 58 } } },
  } },
}
local DEADMINES = 36

-- One made-up activity: `minutes` at `gold` an hour, half of it in your zone at 4g an hour more, a
-- quarter each in zone 0 and the Deadmines at 4g less. A zone that is one of the others adds into it.
local function fakeAct(zone, minutes, gold)
  local zones = {}
  local function add(z, sec, g)
    local c = zones[z] or { sec = 0, cu = 0 }
    c.sec = c.sec + sec
    c.cu = c.cu + math.floor(g * 10000 * sec / 3600 + 0.5)
    zones[z] = c
  end
  add(zone, minutes * 30, gold + 4)
  add(0, minutes * 15, gold - 4)
  add(-DEADMINES, minutes * 15, gold - 4)
  return { sec = minutes * 60, cu = math.floor(gold * 10000 * minutes / 60 + 0.5), zones = zones }
end

-- The six made-up players, each built as an update and put through Share.Encode and Share.Decode, so they
-- show as a real one would. Ids test000001 ... test000006, so one hidden stays hidden.
local function fakePlayers()
  local zone = tonumber((E.Zone())) or 0
  local now, out = epoch(), {}
  for i, f in ipairs(FAKE) do
    local chars = {}
    for j, c in ipairs(f.chars) do
      local acts = {}
      for o, a in pairs(c[3]) do acts[o] = fakeAct(zone, a[1], a[2]) end
      chars[j] = { named = j == 1, class = c[1], level = c[2], acts = acts }
    end
    local p = ns.Share.Decode(ns.Share.Encode({ chars = chars, names = { [DEADMINES] = "The Deadmines" } }))
    if p then
      out[#out + 1] = { id = string.format("test%06d", i), name = f.name, heard = now - (f.daysAgo or 0) * 86400,
                        chars = p.chars, names = p.names, mark = "test" }
    end
  end
  return out
end

-- /coffer board fake: the made-up players on the board, marked "(test)", or gone again. Not saved.
local function fake()
  if state.fake then
    state.fake = nil
    E.Say("Coffer: the made-up players are gone.")
  else
    state.fake = fakePlayers()
    E.Say("Coffer: six made-up players marked (test) are on the board until /reload.")
  end
  redraw()
end

-- The board's lines that aren't saved: the echo player (when there is one), then the made-up players,
-- each { id, name, heard, chars, names, mark }.
function Comm.Extra()
  local out = {}
  if state.echoPlayer then out[1] = state.echoPlayer end
  for _, x in ipairs(state.fake or {}) do out[#out + 1] = x end
  return out
end

local BOARD = { check = check, echo = echo, fake = fake }

-- /coffer board check | echo | fake; anything else lists the three.
function ns.commands.board(rest)
  local fn = BOARD[(((rest or ""):match("^%s*(%S*)")) or ""):lower()]
  if fn then return fn() end
  for _, line in ipairs(E.BOARD_HELP) do E.Say(line) end
end

-- The events ----------------------------------------------------------------------------------------------------

local handlers = E.handlers
handlers.CHAT_MSG_ADDON = fromAddon
handlers.BN_CHAT_MSG_ADDON = fromBattleNet

-- The roster or the friends list changed: their names are read again when next looked up.
function handlers.GUILD_ROSTER_UPDATE()
  state.guildNames = nil
  state.rosterSeen = true
  recheck()
  tryHello()
end

function handlers.FRIENDLIST_UPDATE()
  state.friendNames = nil
  recheck()
  Comm.FriendsChanged()
end

function handlers.BN_FRIEND_INFO_CHANGED() Comm.FriendsChanged() end
function handlers.BN_FRIEND_ACCOUNT_ONLINE() Comm.FriendsChanged() end
