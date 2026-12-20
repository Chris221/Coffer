-- Comm: sending and receiving. Worlds on a fake message bus (fake_social): who gets a message, the send
-- queue and its timing, the sharing gate, the lockdown rules, who is listened to, and the hello / answer /
-- update / stop conversation.
require("fake_wow")
require("fake_social")

-- A world on the bus, logged in. The bus joins it first, so the social API is there at load.
local function player(bus, name, social, wopts)
  wopts = wopts or {}
  wopts.name = name
  local w = new_world(wopts)
  bus:join(w, social)
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  w:login()
  return w
end

-- A world whose save already has sharing on, so its login hello is the one that goes out.
local function sharer(bus, name, social, wopts)
  wopts = wopts or {}
  wopts.db = wopts.db or { settings = { share = true } }
  return player(bus, name, social, wopts)
end

-- Farmed lines for one character, written straight into the save: sec seconds and cu copper of activity
-- o in zone z today. char, when given, is the character's saved class and level.
local function farmed(w, key, o, z, sec, cu, char)
  local d = w:db()
  local day = w.ns.DayKey(w.api.time())
  d.farm[key] = d.farm[key] or {}
  d.farm[key][day] = d.farm[key][day] or {}
  d.farm[key][day][o] = { [z] = { sec, cu } }
  if char then d.chars[key] = char end
end

-- The names other players' lines show under on w's board, sorted.
local function boardNames(w)
  local out = {}
  for _, e in ipairs(w.ns.Board.Peers(w:db())) do out[#out + 1] = e.name end
  table.sort(out)
  return out
end

local function probed(w, text)
  for _, line in ipairs(w:db().probe or {}) do
    if line:find(text, 1, true) then return true end
  end
  return false
end

local function routeOf(m)
  return m.via == "bn" and ("bn " .. tostring(m.target)) or (m.chatType .. " " .. tostring(m.target))
end

local function count(t)
  local n = 0
  for _ in pairs(t) do n = n + 1 end
  return n
end

local GUILD = { kind = "guild" }

-- Messages sent after the first n (a count taken earlier).
local function after(w, n)
  local out = {}
  for i = n + 1, #w.sent do out[#out + 1] = w.sent[i] end
  return out
end

-- Every message's second character: its type.
local function types(list)
  local out = {}
  for i, m in ipairs(list) do out[i] = m.text:sub(2, 2) end
  return table.concat(out)
end

local function kill(w, coin)
  w.loot = { { n = 0, guid = "Creature-0-1-2-3-4-5" } }
  w:fire("LOOT_READY", false)
  w:fire("LOOT_OPENED", false)
  w:pay(coin)
  w:fire("LOOT_CLOSED")
end

test("comm: with sharing off you still get guild updates and send nothing", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Ccc-Realm" }, id = 10, project = 2,
    bnet = { { id = 11, name = "Dee", realm = "Realm", project = 2 } } }, { money = 10 })
  local B = player(bus, "Bbb", { guild = "G", id = 12, project = 2 })
  local C = player(bus, "Ccc", { id = 13, project = 2, friends = { "Aaa-Realm" } })
  local D = player(bus, "Dee", { id = 11, project = 2,
    bnet = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } } })
  A:login()
  A:fire("PLAYER_ENTERING_WORLD", false, false)
  A:fire("PLAYER_ENTERING_WORLD", false, true)
  A:wait(60)
  kill(A, 37)
  A:wait(20)
  for _ = 1, 20 do
    bus:wait(30)
    A.ns.Events.Tick()
  end
  bus.online["Ccc-Realm"] = false
  A:fire("FRIENDLIST_UPDATE")
  bus.online["Ccc-Realm"] = nil
  A:fire("FRIENDLIST_UPDATE")
  A.ns.Comm.Hello()
  A.ns.Comm.Broadcast()
  A.ns.Comm.SendUpdate(GUILD)
  bus:wait(60)
  eq(#A.sent, 0)
  -- The others share: a hello reaches A by each route, and B's update to the guild shows.
  kill(B, 50)
  for _, w in ipairs({ B, C, D }) do w.ns.Comm.SetSharing(true) end
  bus:wait(10)
  eq(#B.sent + #C.sent + #D.sent, 3, "three hellos")
  B.ns.Comm.Broadcast()
  for _ = 1, 4 do
    bus:wait(30)
    A.ns.Events.Tick()
  end
  eq(#A.sent, 0, "no answer and no update")
  local peer = A:db().peers[B:db().shareID]
  truthy(peer, "B's update reached A")
  eq(peer.name, "Bbb")
  eq(#peer.chars, 1)
  truthy(not A.ns.Comm.Sharing())
end)

test("comm: the prefix is registered at load whatever the setting", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  truthy(A.prefixes["CofferBoard"])
  eq(A.ns.Comm.PREFIX, "CofferBoard")
  eq(#A.sent, 0)
  -- A client without the social API loads and logs in with no error and does nothing.
  local plain = new_world({})
  plain:login()
  plain:fire("PLAYER_ENTERING_WORLD", false, false)
  plain.ns.Events.Tick()
  eq(plain.ns.Comm.SetSharing(true), true)
  eq(plain.ns.Comm.Recipients(), {})
  plain.ns.Comm.Hello()
  plain.ns.Comm.Broadcast()
  plain:wait(30)
  eq(plain.ns.Comm.SetSharing(false), true)
end)

test("comm: Trial and Veteran accounts can't turn sharing on", function()
  for _, kind in ipairs({ "trial", "veteran" }) do
    local bus = social_bus()
    local A = player(bus, "Aaa", { guild = "G", [kind] = true })
    eq(A.ns.Comm.CanShare(), false)
    eq(A.ns.Comm.SetSharing(true), false)
    eq(A:db().settings.share, nil)
    eq(A:db().shareID, nil)
    eq(A.ns.Comm.Sharing(), false)
    bus:wait(30)
    eq(#A.sent, 0)
  end
  local bus = social_bus()
  local B = player(bus, "Bbb", { guild = "G", trial = false, veteran = false })
  eq(B.ns.Comm.SetSharing(true), true)
  local C = player(bus, "Ccc", { guild = "G" })
  eq(C.ns.Comm.SetSharing(true), true)
  truthy(C.ns.Comm.Sharing())
  -- A setting left on from before a trial account is not sharing.
  B.social.trial = true
  eq(B.ns.Comm.Sharing(), false)
end)

test("comm: the player id is made once", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  eq(A:db().shareID, nil)
  A.ns.Comm.SetSharing(true)
  local id = A:db().shareID
  eq(#id, 10)
  truthy(id:find("^[A-Za-z0-9]+$"))
  A.ns.Comm.SetSharing(false)
  A.ns.Comm.SetSharing(true)
  eq(A:db().shareID, id)
  eq(A:db().settings.share, true)
  A.ns.Comm.SetSharing(false)
  eq(A:db().settings.share, false)
end)

test("comm: one message a second", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  for i = 1, 5 do A.ns.Comm.Send(GUILD, "1Hem" .. i, { test = true }) end
  eq(#A.sent, 1)
  A:wait(0.5)
  eq(#A.sent, 1)
  A:wait(0.5)
  eq(#A.sent, 2)
  for want = 3, 5 do
    A:wait(1)
    eq(#A.sent, want)
  end
  A:wait(10)
  eq(#A.sent, 5)
  eq(#A.ns.Comm.state.queue, 0)
end)

test("comm: throttled sends back off and retry", function()
  for _, code in ipairs({ 3, 8, 9 }) do
    local bus = social_bus()
    local A, at = nil, {}
    A = player(bus, "Aaa", { guild = "G", result = function()
      if A.sent[#A.sent].text == "1Hfail" then
        at[#at + 1] = A.clock
        return code
      end
      return 0
    end })
    local t0 = A.clock
    A.ns.Comm.Send(GUILD, "1Hfail", { test = true })
    A.ns.Comm.Send(GUILD, "1Hnext", { test = true })
    A:wait(1.9)
    eq(#at, 1)
    A:wait(0.2)
    eq(#at, 2)
    A:wait(3.8)
    eq(#at, 2)
    A:wait(0.2)
    eq(#at, 3)
    A:wait(60)
    eq(#at, 5, "five tries and no more")
    eq(at, { t0, t0 + 2, t0 + 6, t0 + 14, t0 + 30 })
    eq(A.sent[#A.sent].text, "1Hnext")
    eq(#A.ns.Comm.state.queue, 0)
    -- The wait is back to 2 s after a send.
    A.ns.Comm.Send(GUILD, "1Hfail", { test = true })
    A:wait(2.1)
    eq(#at, 7)
  end
end)

test("comm: a boolean or no return counts as sent", function()
  for _, result in ipairs({ true, false, function() end, 5 }) do
    local bus = social_bus()
    local A = player(bus, "Aaa", { guild = "G", result = result })
    A.ns.Comm.Send(GUILD, "1Hone", { test = true })
    A.ns.Comm.Send(GUILD, "1Htwo", { test = true })
    A:wait(30)
    eq(#A.sent, 2, "each goes once, even when the answer is a code that drops it")
    eq(#A.ns.Comm.state.queue, 0)
  end
end)

test("comm: sending waits out the lockdown", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", lockdown = true })
  A.ns.Comm.Send(GUILD, "1Hone", { test = true })
  A:wait(10)
  eq(#A.sent, 0)
  A.social.lockdown = false
  A:wait(1)
  eq(#A.sent, 1)
  -- Result 11 waits the same way, without counting a try.
  local held = true
  local B = player(bus, "Bbb", { guild = "G", result = function() return held and 11 or 0 end })
  B.ns.Comm.Send(GUILD, "1Hone", { test = true })
  B:wait(10)
  eq(#B.ns.Comm.state.queue, 1)
  held = false
  B:wait(1)
  eq(#B.ns.Comm.state.queue, 0)
  eq(B.sent[#B.sent].text, "1Hone")
  -- No lockdown function: it goes at once.
  local C = player(bus, "Ccc", { guild = "G" })
  C.ns.Comm.Send(GUILD, "1Hone", { test = true })
  eq(#C.sent, 1)
end)

test("comm: who gets a hello", function()
  for _, legacy in ipairs({ false, true }) do
    local bus = social_bus()
    local A = player(bus, "Aaa", { guild = "G", id = 10, project = 2, bnLegacy = legacy,
      friends = { "Bbb-Realm", "Ccc-Realm", "Ddd-Realm" },
      bnet = {
        { id = 21, name = "Eee", realm = "Realm", project = 2 },
        { id = 22, name = "Fff", realm = "Realm", project = 5 },
        { id = 23, name = "Ggg", realm = "Realm", client = "D4" },
        { id = 24, name = "Bbb", realm = "Realm", project = 2 },
        { id = 25, name = "Ccc", realm = "Realm", project = 2 },
        { id = 26, name = "Hhh", realm = "Realm", project = 2, online = false },
      } })
    local got = {}
    local function spy(name, w)
      w.ns.Events.handlers.CHAT_MSG_ADDON = function(...) got[#got + 1] = { name, ... } end
      w.ns.Events.handlers.BN_CHAT_MSG_ADDON = function(...) got[#got + 1] = { name, "bn", ... } end
    end
    spy("B", player(bus, "Bbb", { guild = "G", id = 12, project = 2 }))
    spy("C", player(bus, "Ccc", { id = 13, project = 2 }))
    spy("D", player(bus, "Ddd", { id = 14, project = 2 }))
    spy("E", player(bus, "Eee", { id = 21, project = 2 }))
    bus.online["Ddd-Realm"] = false
    eq(#A.ns.Comm.Recipients(), 3)
    eq(A.ns.Comm.SetSharing(true), true)
    bus:wait(10)
    eq(#A.sent, 3)
    local id = A:db().shareID
    local routes = {}
    for _, m in ipairs(A.sent) do
      eq(m.prefix, "CofferBoard")
      eq(m.text, "1He" .. id)
      routes[#routes + 1] = m.via == "bn" and ("bn " .. m.target) or (m.chatType .. " " .. tostring(m.target))
    end
    eq(routes, { "GUILD nil", "WHISPER Ccc-Realm", "bn 21" })
    eq(#got, 3)
    local seen = {}
    for _, g in ipairs(got) do seen[g[1]] = true end
    eq(seen, { B = true, C = true, E = true })
  end
end)

test("comm: names match as the game gives them", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", {})
  local same = A.ns.Comm.SameName
  truthy(same("Bob", "Bob-Realm", "Realm"))
  truthy(same("Bob-Realm", "Bob", "Realm"))
  truthy(not same("Bob", "Bob-Other", "Realm"))
  truthy(not same("Bob", "Bobby-Realm", "Realm"))
  truthy(same("Bob", "Bob-Other", nil), "home unknown")
  truthy(same("Bob", "Bob-Other", ""), "home unknown")
  truthy(same("Bob-Burning Blades", "Bob-burningblades", "Realm"))
  truthy(not same("Bob-Burning Blades", "Bob-Realm", "Realm"))
  truthy(same("Bob", "Bob", "Realm"))
  truthy(same("Bob", "Bob-Burning Blades", "BurningBlades"))
  truthy(not same(nil, "Bob", "Realm"))
end)

test("comm: on Forever a friend's bare name still matches the guild's long one", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", home = "", friends = { "Bbb", "Ccc" },
    roster = { "Bbb-CAMWOWUS1Realm2PvP" } })
  A.api.GetNormalizedRealmName = function() return "" end
  player(bus, "Bbb", {})
  player(bus, "Ccc", {})
  local r = A.ns.Comm.Recipients()
  eq(#r, 2)
  eq(r[1], { kind = "guild" })
  eq(r[2], { kind = "whisper", name = "Ccc" })
end)

-- An update of three parts, whatever the farm data says.
local function bigUpdate(w)
  w.ns.Share.Encode = function() return string.rep("x", 500) end
end

test("comm: a long lockdown drops the rest of an update and sends it again", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", lockdown = false })
  bigUpdate(A)
  A.ns.Comm.SetSharing(true)
  A:wait(5)
  local n0 = #A.sent
  A.ns.Comm.Broadcast()
  eq(#after(A, n0), 1)
  A.social.lockdown = true
  A:wait(70)
  eq(#after(A, n0), 1, "part 1 only")
  eq(#A.ns.Comm.state.queue, 0, "the rest is dropped")
  truthy(A.ns.Comm.state.lastPayload, "an update to everyone went: lastPayload stays")
  eq(A.ns.Comm.state.owedTo, { guild = GUILD }, "a resend is owed to the guild")
  A.ns.Events.Tick()
  A:wait(5)
  eq(#after(A, n0), 1, "no resend while the lockdown lasts")
  A:wait(20)
  A.social.lockdown = false
  A.ns.Events.Tick()
  A:wait(5)
  local sent = after(A, n0)
  eq(types(sent), "UUUU")
  local first, mid = sent[1].text:match("^1Ue%w+,(%d+),1,3:")
  truthy(first, "part 1 of 3")
  local mid2 = sent[2].text:match("^1Ue%w+,(%d+),1,3:")
  truthy(mid2 and mid2 ~= first, "a fresh update number")
  truthy(sent[3].text:match(",2,3:"))
  truthy(sent[4].text:match(",3,3:"))
  -- Sent once: the next tick has nothing more to say.
  A.ns.Events.Tick()
  A:wait(5)
  eq(#after(A, n0), 4)
end)

test("comm: a check typed while an update is half sent waits behind the rest of it", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", lockdown = false })
  bigUpdate(A)
  A.ns.Comm.SetSharing(true)
  A:wait(5)
  local n0 = #A.sent
  A.ns.Comm.Broadcast()
  eq(#after(A, n0), 1, "part 1 went")
  A.social.lockdown = true
  A.ns.Events.Slash("board check")
  local function queue()
    local out = {}
    for i, e in ipairs(A.ns.Comm.state.queue) do out[i] = e.text:sub(2, 2) .. " " .. e.to.kind end
    return out
  end
  eq(queue(), { "U guild", "U guild", "C guild", "C whisper" }, "the check waits behind the update's rest")
  -- The held rest still times out, so the guild is owed the update again.
  A:wait(70)
  eq(#after(A, n0), 1, "nothing more while the lockdown lasts")
  eq(A.ns.Comm.state.owedTo, { guild = GUILD }, "a resend is owed to the guild")
  eq(queue(), { "C guild", "C whisper" }, "only the check is left")
  A.social.lockdown = false
  A.ns.Events.Tick()
  A:wait(10)
  local sent = after(A, n0)
  eq(types(sent), "UCCUUU")
  local mid1 = sent[1].text:match("^1Ue%w+,(%d+),1,3:")
  local mid2 = sent[4].text:match("^1Ue%w+,(%d+),1,3:")
  truthy(mid2 and mid2 ~= mid1, "the whole update again, under a fresh number")
  truthy(sent[5].text:match(",2,3:"))
  truthy(sent[6].text:match(",3,3:"))
end)

test("comm: the update numbers count on and wrap", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  A.ns.Comm.SetSharing(true)
  A.ns.Comm.state.mid = 9999
  A.ns.Comm.SendUpdate(GUILD)
  A.ns.Comm.SendUpdate(GUILD)
  A:wait(5)
  local mids = {}
  for _, m in ipairs(A.sent) do
    local mid = m.text:match("^1U%a%w+,(%d+),")
    if mid then mids[#mids + 1] = mid end
  end
  eq(mids, { "9999", "1" })
end)

test("comm: the probe logs sends and drops", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  local function last() local p = A:db().probe or {}; return p[#p] end
  A.ns.Comm.SetSharing(true)
  A:wait(5)
  eq(A:db().probe, nil, "the probe is off: nothing is written")
  A.ns.Events.state.probe = true
  A.ns.Comm.Send(GUILD, "1Hxx")
  truthy(last():find("board send guild H result 0", 1, true), tostring(last()))
  A.ns.Comm.Send({ kind = "whisper", name = "Zed-Realm" }, "1Uxx")
  A:wait(2)
  truthy(last():find("board send whisper U result 0", 1, true), tostring(last()))
  -- A message the gate refuses at send time.
  A.ns.Comm.Send(GUILD, "1Hyy")
  A.ns.Comm.Send(GUILD, "1Hzz")
  A:db().settings.share = false
  A:wait(5)
  truthy(last():find("board drop guild off", 1, true), tostring(last()))
  -- And a throttled send.
  A.social.result = 3
  A.ns.Comm.Send(GUILD, "1Cxx", { test = true })
  truthy(last():find("board send guild C result 3", 1, true), tostring(last()))
  A.social.result = function() end
  A:wait(5)
  truthy(last():find("board send guild C result -", 1, true), tostring(last()))
end)

test("comm: turning sharing off sends only stops", function()
  for _, locked in ipairs({ false, true }) do
    local bus = social_bus()
    local A = player(bus, "Aaa", { guild = "G", lockdown = false, friends = { "Ccc-Realm" } })
    player(bus, "Bbb", { guild = "G" })
    player(bus, "Ccc", {})
    bigUpdate(A)
    A.ns.Comm.SetSharing(true)
    A:wait(5)
    A.ns.Comm.state.known["w:Ccc-Realm"] = { kind = "whisper", name = "Ccc-Realm" }
    A.ns.Comm.Broadcast()
    local n0 = #A.sent
    truthy(#A.ns.Comm.state.queue > 0, "parts still queued")
    A.social.lockdown = locked
    eq(A.ns.Comm.SetSharing(false), true)
    eq(A:db().settings.share, false)
    if locked then
      A:wait(40)
      eq(#after(A, n0), 0, "stops wait out the lockdown")
      A.social.lockdown = false
      A:wait(2)
    else
      A:wait(60)
    end
    local sent = after(A, n0)
    eq(#sent, 2)
    eq(types(sent), "SS")
    local kinds = {}
    for _, m in ipairs(sent) do kinds[m.chatType] = m.target or true end
    eq(kinds, { GUILD = true, WHISPER = "Ccc-Realm" })
    eq(sent[1].text, "1Se" .. A:db().shareID)
    eq(#A.ns.Comm.state.queue, 0)
    -- Nothing more, whatever happens next.
    A.ns.Comm.Broadcast()
    A.ns.Comm.Hello()
    A:wait(60)
    eq(#after(A, n0), 2)
  end
end)

test("comm: a check stays queued when sharing goes off", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  A.ns.Comm.SetSharing(true)
  A:wait(5)
  A.ns.Comm.Send(GUILD, "1Hone", { test = true })
  A.ns.Comm.Send({ kind = "whisper", name = "Aaa-Realm" }, "1C123", { test = true })
  local n0 = #A.sent
  A.ns.Comm.SetSharing(false)
  A:wait(10)
  local texts = {}
  for _, m in ipairs(after(A, n0)) do texts[#texts + 1] = m.text:sub(1, 2) end
  table.sort(texts)
  eq(texts, { "1C", "1S" })
end)

test("comm: the guild size is the first number the game gives, whatever follows", function()
  for _, online in ipairs({ 1, 40 }) do
    local bus = social_bus()
    local roster = {}
    for i = 1, 45 do roster[i] = "Mem" .. i .. "-Realm" end
    local A = player(bus, "Aaa", { guild = "G", online = online, roster = roster, friends = { "Mem3-Realm", "Zed-Realm" } })
    player(bus, "Zed", {})
    local n, o = A.api.GetNumGuildMembers()
    eq(n, 46)
    eq(o, online)
    local r = A.ns.Comm.Recipients()
    eq(#r, 2, "Mem3 is a guildmate, Zed a friend")
    eq(r[2], { kind = "whisper", name = "Zed-Realm" })
  end
end)

test("comm: a part that keeps failing drops its whole update and sends it again on the next tick", function()
  local bus = social_bus()
  local A
  A = player(bus, "Aaa", { guild = "G", result = function()
    local m = A.sent[#A.sent].text
    if m:find(",2,3:", 1, true) then return 3 end
    return 0
  end })
  bigUpdate(A)
  A.ns.Comm.SetSharing(true)
  A:wait(5)
  local n0 = #A.sent
  A.ns.Comm.Broadcast()
  A:wait(60)
  local sent = after(A, n0)
  local part3 = 0
  for _, m in ipairs(sent) do if m.text:find(",3,3:", 1, true) then part3 = part3 + 1 end end
  eq(part3, 0, "part 3 never goes out")
  eq(#A.ns.Comm.state.queue, 0)
  truthy(A.ns.Comm.state.lastPayload, "lastPayload stays")
  eq(A.ns.Comm.state.owedTo, { guild = GUILD }, "a resend is owed to the guild")
  A.social.result = 0
  local n1 = #A.sent
  A.ns.Events.Tick()
  A:wait(5)
  eq(types(after(A, n1)), "UUU")
  -- A permanent code drops the update and does not ask for another.
  A.social.result = function() return 7 end
  local n2 = #A.sent
  A.ns.Comm.Broadcast()
  A:wait(10)
  eq(#after(A, n2), 1)
  eq(#A.ns.Comm.state.queue, 0)
  eq(A.ns.Comm.state.owedTo, {})
  A.social.result = 0
  A.ns.Events.Tick()
  A:wait(10)
  eq(#after(A, n2), 1, "no resend")
end)

test("comm: a friend whose whispers keep failing gets one resend, and the guild no extra update", function()
  -- 9 is throttled until it is dropped (a resend owed to that friend only); 12 drops it at once (nothing owed).
  for _, code in ipairs({ 9, 12 }) do
    local bus = social_bus()
    local A = sharer(bus, "Aaa", { guild = "G", friends = { "Fff-Realm" },
      result = function(chatType) return chatType == "WHISPER" and code or 0 end })
    player(bus, "Fff", { friends = { "Aaa-Realm" } })
    farmed(A, "Aaa-Realm", "herbing", 1448, 3000, 500)
    A.ns.Comm.state.known["w:Fff-Realm"] = { kind = "whisper", name = "Fff-Realm" }
    local t0, guildAt, toFriend = A.clock, {}, {}
    for _ = 1, 40 do -- 20 minutes, the figures unchanged
      local n = #A.sent
      bus:wait(30)
      A.ns.Events.Tick()
      for _, m in ipairs(after(A, n)) do
        if m.text:sub(2, 2) == "U" then
          if m.chatType == "GUILD" then
            guildAt[#guildAt + 1] = A.clock - t0
          elseif m.target == "Fff-Realm" then
            toFriend[m.text] = true -- each try of one part is the same text; a new update is a new one
          end
        end
      end
    end
    eq(guildAt, { 90 }, code .. ": the guild gets the update once, nothing having changed")
    eq(count(toFriend), code == 9 and 2 or 1, code .. ": the friend's update, and a resend only after a throttle")
    eq(A.ns.Comm.state.owedTo, {}, code .. ": nothing is owed at the end")
  end
  -- A resend goes only to someone a route still reaches.
  for _, online in ipairs({ true, false }) do
    local bus = social_bus()
    local A = sharer(bus, "Aaa", { friends = { "Fff-Realm" } })
    player(bus, "Fff", { friends = { "Aaa-Realm" } })
    A:wait(10)
    local F = { kind = "whisper", name = "Fff-Realm" }
    A.ns.Comm.state.known["w:Fff-Realm"] = F
    A.ns.Comm.state.owedTo = { ["w:Fff-Realm"] = F }
    if not online then bus.online["Fff-Realm"] = false end
    A:fire("FRIENDLIST_UPDATE")
    local n = #A.sent
    A.ns.Events.Tick()
    A:wait(5)
    local got = {}
    for _, m in ipairs(after(A, n)) do got[#got + 1] = routeOf(m) .. " " .. m.text:sub(2, 2) end
    eq(got, online and { "WHISPER Fff-Realm U" } or {}, online and "online" or "offline")
    eq(A.ns.Comm.state.owedTo, {})
  end
end)

-- Receiving, and the conversation --------------------------------------------------------------------------

test("comm: a hello gets an answer, and it shows", function()
  local bus = social_bus()
  local B = player(bus, "Bob", { guild = "G" })
  farmed(B, "Bob-Realm", "herbing", 1448, 3600, 200000)
  farmed(B, "Zyx-Realm", "mining", 1440, 2400, 90000, { class = "MAGE", level = 30 })
  B.ns.Comm.SetSharing(true)
  local A = sharer(bus, "Ann", { guild = "G" })
  local nB = #B.sent
  A:wait(4.9)
  eq(#A.sent, 0, "the hello waits 5 s")
  A:wait(0.1)
  eq(types(A.sent), "H")
  eq(A.sent[1].chatType, "GUILD")
  eq(A.sent[1].text, "1He" .. A:db().shareID)
  B:wait(1.9)
  eq(#after(B, nB), 0, "the answer waits at least 2 s")
  B:wait(6.1)
  local answer = after(B, nB)
  eq(#answer, 1, "answered within 8 s")
  eq(answer[1].chatType, "WHISPER")
  eq(answer[1].target, "Ann-Realm")
  eq(answer[1].text:sub(1, 3), "1Ue")
  local peer = A:db().peers[B:db().shareID]
  truthy(peer, "B's lines are saved")
  eq(peer.name, "Bob")
  eq(peer.heard, A.api.time())
  eq(#peer.chars, 2)
  eq(peer.chars[2].class, "MAGE")
  eq(peer.chars[2].level, 30)
  eq(boardNames(A), { "Bob", "alt of Bob" })
  -- A guildmate's answer comes by whisper, but the guild already reaches them: not a known friend.
  eq(A.ns.Comm.state.known, {})
end)

test("comm: each hello is answered on its own route", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", id = 10, project = 2, friends = { "Ccc-Realm" },
    bnet = { { id = 14, name = "Ddd", realm = "Realm", project = 2 } } })
  local B = player(bus, "Bbb", { guild = "G", id = 12, project = 2 })
  local C = player(bus, "Ccc", { id = 13, project = 2, friends = { "Aaa-Realm" } })
  local D = player(bus, "Ddd", { id = 14, project = 2,
    bnet = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } } })
  A.ns.Comm.SetSharing(true)
  bus:wait(10)
  local n0 = #A.sent
  eq(n0, 3, "A's own hellos, unanswered while the others don't share")
  for _, w in ipairs({ B, C, D }) do w.ns.Comm.SetSharing(true) end
  bus:wait(10)
  bus:wait(10)
  local routes = {}
  for _, m in ipairs(after(A, n0)) do
    eq(m.text:sub(1, 3), "1Ue")
    routes[#routes + 1] = routeOf(m)
  end
  table.sort(routes)
  eq(routes, { "WHISPER Bbb-Realm", "WHISPER Ccc-Realm", "bn 14" })
  local keys = {}
  for k in pairs(A.ns.Comm.state.known) do keys[#keys + 1] = k end
  table.sort(keys)
  eq(keys, { "b:14", "w:Ccc-Realm" }, "the friends are known now, the guildmate isn't")
  for _, w in ipairs({ B, C, D }) do truthy(w:db().peers[A:db().shareID], "A's answer reached " .. w.name) end
  -- Two hellos while an answer is pending get one answer.
  local n1 = #A.sent
  B.ns.Comm.Hello()
  B:wait(1)
  B.ns.Comm.Hello()
  B:wait(1)
  A:wait(10)
  local toB = 0
  for _, m in ipairs(after(A, n1)) do
    if m.target == "Bbb-Realm" then toB = toB + 1 end
  end
  eq(toB, 1, "one answer for two hellos")
end)

test("comm: hellos go out at login and reload, not after a loading screen", function()
  local bus = social_bus()
  local A = sharer(bus, "Aaa", { guild = "G" })
  A:wait(10)
  eq(types(A.sent), "H", "at login")
  A:fire("PLAYER_ENTERING_WORLD", false, false)
  A:wait(60)
  eq(types(A.sent), "H", "a loading screen says nothing")
  A:fire("PLAYER_ENTERING_WORLD", false, true)
  A:wait(4.9)
  eq(types(A.sent), "H")
  A:wait(0.2)
  eq(types(A.sent), "HH", "a reload says hello again")
  eq(A.rosterRequests, 3, "the roster is asked for each time")
  -- Outside a guild there's no roster to wait for.
  local S = sharer(bus, "Sss", { friends = { "Aaa-Realm" } })
  S:wait(4.9)
  eq(#S.sent, 0)
  S:wait(0.2)
  eq(types(S.sent), "H")
  eq(S.sent[1].target, "Aaa-Realm")
  -- With sharing off at login, nothing.
  local O = player(bus, "Ooo", { guild = "G" })
  O:wait(60)
  eq(#O.sent, 0)
end)

test("comm: answers that come before the guild roster still count", function()
  local bus = social_bus()
  local B = player(bus, "Bbb", { guild = "G" })
  farmed(B, "Bbb-Realm", "herbing", 1448, 3600, 200000)
  B.ns.Comm.SetSharing(true)
  local A = sharer(bus, "Aaa", { guild = "G", rosterDelay = 12 })
  A:wait(11.9)
  eq(#A.sent, 0, "the hello waits for the roster")
  A:wait(0.1)
  eq(types(A.sent), "H")
  -- The roster is held back again, and B's whispered answer comes before it.
  A.rosterOn = false
  A.api.C_GuildInfo.GuildRoster()
  B:wait(10)
  local id = B:db().shareID
  eq(A:db().peers[id], nil, "B isn't on the roster yet")
  eq(#A.ns.Comm.state.unknown, 1, "the whisper is kept")
  A:wait(12)
  truthy(A:db().peers[id], "saved once the roster came")
  eq(A:db().peers[id].name, "Bbb")
  eq(#A.ns.Comm.state.unknown, 0)
  -- A stranger's whisper is still dropped after 60 s.
  A.ns.Events.state.probe = true
  local update = A.ns.Share.Parts("N,/h600:10", "e", "Zed0000001", 5)[1]
  A:fire("CHAT_MSG_ADDON", "CofferBoard", update, "WHISPER", "Zed-Realm")
  eq(#A.ns.Comm.state.unknown, 1)
  A:fire("GUILD_ROSTER_UPDATE")
  A:fire("FRIENDLIST_UPDATE")
  eq(#A.ns.Comm.state.unknown, 1, "still a stranger")
  A:wait(59)
  eq(#A.ns.Comm.state.unknown, 1)
  truthy(not probed(A, "board drop whisper stranger"))
  A:wait(1.1)
  eq(#A.ns.Comm.state.unknown, 0)
  eq(A:db().peers["Zed0000001"], nil)
  truthy(probed(A, "board drop whisper stranger"))
  -- At most MAX_UNKNOWN are kept.
  for i = 1, 55 do A:fire("CHAT_MSG_ADDON", "CofferBoard", update, "WHISPER", "Zed" .. i .. "-Realm") end
  eq(#A.ns.Comm.state.unknown, 50)
  truthy(probed(A, "board drop whisper full"))
  A:wait(61)
  eq(#A.ns.Comm.state.unknown, 0)
  eq(A:db().peers["Zed0000001"], nil)
  -- A roster that never comes holds the hello for 30 s at most.
  local L = sharer(social_bus(), "Lll", { guild = "G", rosterDelay = 100 })
  L:wait(29.9)
  eq(#L.sent, 0)
  L:wait(0.2)
  eq(types(L.sent), "H")
end)

test("comm: the login hello waits for the roster even before the game says you're in a guild", function()
  local bus = social_bus()
  local B = player(bus, "Bbb", { guild = "G" })
  B.ns.Events.state.probe = true
  local A = new_world({ name = "Aaa", db = { settings = { share = true } } })
  bus:join(A, { guild = "G", rosterDelay = 12 })
  A.api.DEFAULT_CHAT_FRAME = { AddMessage = function() end }
  A.api.IsInGuild = function() return A.rosterOn end -- no at login, yes once the roster has come
  A:login()
  A:wait(11.9)
  eq(#A.sent, 0, "the hello waits for the roster")
  A:wait(0.2)
  eq(#A.sent, 1)
  eq(routeOf(A.sent[1]), "GUILD nil", "and goes to the guild")
  eq(types(A.sent), "H")
  truthy(probed(B, "board got guild H from Aaa-Realm"))
end)

test("comm: sharing's login hook runs after the session and money code", function()
  local w = new_world({ name = "Aaa", money = 50 })
  local seen
  local real = w.ns.Comm.Entered
  w.ns.Comm.Entered = function(...)
    local char = w:db().chars[w:key()]
    seen = { session = w.ns.state.session ~= nil, money = char and char.lastMoney or "none" }
    return real(...)
  end
  w:login()
  eq(seen, { session = true, money = 50 })
end)

test("comm: ten updates in a second refresh the window once", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  local refreshed = 0
  A.ns.UI = { Refresh = function() refreshed = refreshed + 1 end }
  local function update(i, sender)
    A:fire("CHAT_MSG_ADDON", "CofferBoard", A.ns.Share.Parts("N,/h600:10", "e", string.format("Ten%07d", i), i)[1],
      "GUILD", sender or ("P" .. i .. "-Realm"))
  end
  for i = 1, 10 do
    update(i)
    A:wait(0.09)
  end
  eq(count(A:db().peers), 10, "each is saved as it comes")
  eq(refreshed, 0, "the window waits")
  A:wait(0.2)
  eq(refreshed, 1, "then shows all ten at once")
  A:wait(5)
  eq(refreshed, 1)
  update(11)
  A:wait(1)
  eq(refreshed, 2, "a later one refreshes again")
  A:fire("CHAT_MSG_ADDON", "CofferBoard", "1SeTen0000001", "GUILD", "P1-Realm")
  eq(A:db().peers.Ten0000001, nil)
  A:wait(1)
  eq(refreshed, 3, "and so does a stop")
end)

test("comm: a friend coming online gets a hello", function()
  local bus = social_bus()
  player(bus, "Ccc", { id = 13, project = 2 })
  player(bus, "Eee", { id = 21, project = 2 })
  bus.online["Ccc-Realm"] = false
  bus.online["Eee"] = false
  local A = sharer(bus, "Aaa", { friends = { "Ccc-Realm" }, id = 10, project = 2,
    bnet = { { id = 21, name = "Eee", realm = "Realm", project = 2 } } })
  A:wait(2)
  bus.online["Ccc-Realm"] = nil
  A:fire("FRIENDLIST_UPDATE")
  eq(#A.sent, 0, "nothing before the login hello")
  A:wait(4)
  eq(#A.sent, 1)
  eq(routeOf(A.sent[1]), "WHISPER Ccc-Realm", "the login hello")
  A:fire("FRIENDLIST_UPDATE")
  A:wait(2)
  eq(#A.sent, 1, "no second hello to a friend already online")
  bus.online["Ccc-Realm"] = false
  A:fire("FRIENDLIST_UPDATE")
  bus.online["Ccc-Realm"] = nil
  A:fire("FRIENDLIST_UPDATE")
  A:wait(2)
  eq(#A.sent, 2)
  eq(routeOf(A.sent[2]), "WHISPER Ccc-Realm", "back online")
  bus.online["Eee"] = nil
  A:fire("BN_FRIEND_ACCOUNT_ONLINE", 5)
  A:wait(2)
  eq(#A.sent, 3)
  eq(routeOf(A.sent[3]), "bn 21")
  A:fire("BN_FRIEND_INFO_CHANGED", 5)
  A:wait(2)
  eq(#A.sent, 3)
  eq(types(A.sent), "HHH")
  -- With sharing off, nothing.
  A.ns.Comm.SetSharing(false)
  local n = #A.sent
  bus.online["Ccc-Realm"] = false
  A:fire("FRIENDLIST_UPDATE")
  bus.online["Ccc-Realm"] = nil
  A:fire("FRIENDLIST_UPDATE")
  A:wait(5)
  eq(#A.sent, n)
  -- Turned on again, it looks afresh: the hello reaches both, and a friend list change adds nothing.
  A.ns.Comm.SetSharing(true)
  A:wait(3)
  eq(#A.sent, n + 2)
  A:fire("FRIENDLIST_UPDATE")
  A:fire("BN_FRIEND_INFO_CHANGED", 5)
  A:wait(3)
  eq(#A.sent, n + 2)
end)

test("comm: your update goes out a minute after login, then at most every 5 minutes when it changes", function()
  local bus = social_bus()
  local B = player(bus, "Bbb", { guild = "G" })
  B.ns.Comm.SetSharing(true)
  local A = sharer(bus, "Aaa", { guild = "G" })
  local t0 = A.clock
  local farming = { [30] = true, [210] = true, [420] = true, [1000] = true }
  -- Whispers fail with failCode while it is set. tries[k]: the sends of the answer to B's k-th hello.
  local at, tries, k, failCode, kept, owedEver = {}, { 0, 0, 0 }, 1, nil, nil, false
  A.social.result = function(chatType)
    if failCode and chatType == "WHISPER" then return failCode end
    return 0
  end
  for s = 1, 1200 do
    local n = #A.sent
    bus:wait(1)
    if farming[s] then kill(A, 50 + s) end
    -- The second answer's drop must owe no one a resend (a tick would empty owedTo again, so look every second).
    if s >= 100 and s < 200 and next(A.ns.Comm.state.owedTo) then owedEver = true end
    -- B says hello after the first kill: A's answer to B must not hold back the update to the guild.
    if s == 40 then B.ns.Comm.Hello() end
    -- A second hello, whose answer is throttled until it is dropped: no resend to everyone follows.
    if s == 100 then
      k, failCode = 2, 3
      B.ns.Comm.Hello()
    end
    if s == 200 then
      failCode = nil
      eq(A.ns.Comm.state.owed, false, "a dropped answer owes nothing")
      eq(owedEver, false, "not even to the friend it missed")
      eq(at, { 90 }, "and nothing more went to everyone")
    end
    -- A third, whose answer gets a code that drops it at once: lastPayload stays, so the unchanged
    -- figures don't go out again at the 990 s tick.
    if s == 700 then
      k, failCode, kept = 3, 7, A.ns.Comm.state.lastPayload
      truthy(kept, "the 690 s update is the last one sent to everyone")
      B.ns.Comm.Hello()
    end
    if s == 720 then
      failCode = nil
      eq(A.ns.Comm.state.lastPayload, kept, "a failed answer leaves lastPayload alone")
      eq(A.ns.Comm.state.owed, false)
    end
    if s % 30 == 0 then A.ns.Events.Tick() end
    for i = n + 1, #A.sent do
      local m = A.sent[i]
      if m.text:find("^1Ue%w+,%d+,1,") then
        if m.chatType == "GUILD" then at[#at + 1] = A.clock - t0 else tries[k] = tries[k] + 1 end
      end
    end
  end
  eq(tries, { 1, 5, 1 }, "answered; tried five times, then dropped; dropped at once")
  truthy(at[1] and at[1] >= 60, "the first update comes a minute or more after login")
  for i = 2, #at do truthy(at[i] - at[i - 1] >= 300, "five minutes or more between updates") end
  -- Kills at 30, 210 and 420 s; the 990 s tick has nothing new, and the kill at 1000 s waits for 1290 s.
  eq(at, { 90, 390, 690 })
end)

test("comm: a resend owed waits for the login hello", function()
  for _, owe in ipairs({
    function(Comm) Comm.state.owedTo = { guild = GUILD } end, -- as after an update to the guild that failed
    function(Comm) Comm.state.owed = true end,                -- as after a route turned off
  }) do
    local bus = social_bus()
    local A = sharer(bus, "Aaa", { guild = "G", rosterDelay = 12 })
    A:wait(6)
    owe(A.ns.Comm)
    A.ns.Events.Tick()
    A:wait(2)
    eq(#A.sent, 0, "no resend before the hello")
    A:wait(4)
    eq(types(A.sent), "H")
    A.ns.Events.Tick()
    A:wait(2)
    eq(types(A.sent), "HU", "then it goes")
    A.ns.Events.Tick()
    A:wait(2)
    eq(types(A.sent), "HU", "once")
  end
end)

test("comm: stop removes your lines on other clients", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Ccc-Realm" } })
  farmed(A, "Aaa-Realm", "herbing", 1448, 3600, 200000)
  local B = player(bus, "Bbb", { guild = "G" })
  local C = player(bus, "Ccc", { friends = { "Aaa-Realm" } })
  B.ns.Comm.SetSharing(true)
  C.ns.Comm.SetSharing(true)
  A.ns.Comm.SetSharing(true)
  bus:wait(10)
  bus:wait(10)
  A.ns.Comm.Broadcast()
  bus:wait(10)
  local id = A:db().shareID
  truthy(B:db().peers[id], "the guild has A's lines")
  truthy(C:db().peers[id], "the friend has A's lines")
  eq(boardNames(B), { "Aaa" })
  A.ns.Comm.SetSharing(false)
  bus:wait(10)
  eq(B:db().peers[id], nil)
  eq(C:db().peers[id], nil)
  eq(boardNames(C), {})
end)

test("comm: a friend in your guild is known, and sent to once, through the guild", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Bbb-Realm", "Ccc-Realm" } })
  local B = player(bus, "Bbb", { guild = "G", friends = { "Aaa-Realm" } })
  local C = player(bus, "Ccc", { friends = { "Aaa-Realm" } })
  B.ns.Comm.SetSharing(true)
  C.ns.Comm.SetSharing(true)
  A.ns.Comm.SetSharing(true)
  bus:wait(10)
  bus:wait(10)
  local keys = {}
  for k in pairs(A.ns.Comm.state.known) do keys[#keys + 1] = k end
  table.sort(keys)
  eq(keys, { "w:Bbb-Realm", "w:Ccc-Realm" }, "both friends answered by whisper and are known")
  local n0 = #A.sent
  A.ns.Comm.Broadcast()
  bus:wait(10)
  local routes = {}
  for _, m in ipairs(after(A, n0)) do routes[#routes + 1] = routeOf(m) end
  table.sort(routes)
  eq(routes, { "GUILD nil", "WHISPER Ccc-Realm" }, "B gets it through the guild only")
  local n1 = #A.sent
  A.ns.Comm.SetSharing(false)
  bus:wait(10)
  routes = {}
  for _, m in ipairs(after(A, n1)) do routes[#routes + 1] = routeOf(m) .. " " .. m.text:sub(2, 2) end
  table.sort(routes)
  eq(routes, { "GUILD nil S", "WHISPER Ccc-Realm S" })
  eq(B:db().peers[A:db().shareID], nil)
end)

test("comm: who is listened to", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Fri-Realm" }, roster = { "Mem-Realm" }, id = 10,
    project = 2, bnet = {
      { id = 21, name = "Bee", realm = "Realm", project = 2 },
      { id = 22, name = "Pro", realm = "Realm", project = 5 },
      { id = 23, name = "Dia", realm = "Realm", client = "D4" },
      { id = 24, project = 2 },
    } })
  A.ns.Events.state.probe = true
  local Share = A.ns.Share
  local function update(id, letter) return Share.Parts("N,/h600:10", letter or "e", id, 3)[1] end
  local function addon(id, channel, sender, prefix, letter)
    A:fire("CHAT_MSG_ADDON", prefix or "CofferBoard", update(id, letter), channel, sender)
  end
  local function bn(id, sender) A:fire("BN_CHAT_MSG_ADDON", "CofferBoard", update(id), "WHISPER", sender) end
  -- Accepted.
  addon("Gld0000001", "GUILD", "Ggg-Other")
  addon("Frd0000001", "WHISPER", "Fri-Realm")
  addon("Mem0000001", "WHISPER", "Mem-Realm")
  bn("Bnt0000001", 21)
  -- Dropped.
  addon("Str0000001", "WHISPER", "Str-Realm")
  bn("Pro0000001", 22)
  bn("Dia0000001", 23)
  bn("Nam0000001", 24)
  bn("Unk0000001", 25)
  for _, ch in ipairs({ "PARTY", "RAID", "INSTANCE_CHAT", "CHANNEL" }) do addon("Pty0000001", ch, "Mem-Realm") end
  addon("Ltr0000001", "GUILD", "Ggg-Other", nil, "r")
  -- Ignored.
  local lines = #A:db().probe
  addon("Pfx0000001", "GUILD", "Ggg-Other", "OtherAddon")
  eq(#A:db().probe, lines, "another prefix writes nothing")
  A:wait(61)
  local saved = {}
  for id, p in pairs(A:db().peers) do saved[id] = p.name end
  eq(saved, { Gld0000001 = "Ggg (*)", Frd0000001 = "Fri", Mem0000001 = "Mem", Bnt0000001 = "Bee" })
  eq(A.ns.Comm.state.known["w:Fri-Realm"], { kind = "whisper", name = "Fri-Realm" })
  eq(A.ns.Comm.state.known["b:21"], { kind = "bn", id = 21 })
  eq(A.ns.Comm.state.known["w:Mem-Realm"], nil, "a guild member is reached through the guild")
  for _, line in ipairs({
    "board got guild U from Ggg-Other", "board got whisper U from Fri-Realm", "board got whisper U from Mem-Realm",
    "board got bn U from 21", "board drop whisper stranger", "board drop bn game", "board drop bn stranger",
    "board drop party channel", "board drop raid channel", "board drop instance_chat channel",
    "board drop channel channel", "board drop guild client",
  }) do
    truthy(probed(A, line), line)
  end
end)

test("comm: one sender is one player, saved with who sent it", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Fri-Realm" }, id = 10, project = 2,
    bnet = { { id = 21, name = "Bee", realm = "Realm", project = 2 } } })
  local Share = A.ns.Share
  local function update(id, mid) return Share.Parts("N,/h600:10", "e", id, mid)[1] end
  for i = 1, 500 do
    A:fire("CHAT_MSG_ADDON", "CofferBoard", update(string.format("Qq%08d", i), i), "GUILD", "Ccc-Realm")
  end
  eq(count(A:db().peers), 1, "a guildmate sending 500 ids is one player")
  eq(A:db().peers.Qq00000500.from, "Ccc-Realm")
  -- The same character by whisper, by its bare name, is the same player.
  A:fire("CHAT_MSG_ADDON", "CofferBoard", update("Fri0000001", 1), "WHISPER", "Fri-Realm")
  A:fire("CHAT_MSG_ADDON", "CofferBoard", update("Fri0000002", 2), "WHISPER", "Fri")
  eq(A:db().peers.Fri0000001, nil)
  eq(A:db().peers.Fri0000002.from, "Fri")
  -- A Battle.net sender by the character it plays, not its game account (which changes each session).
  A:fire("BN_CHAT_MSG_ADDON", "CofferBoard", update("Bnt0000001", 1), "WHISPER", 21)
  eq(A:db().peers.Bnt0000001.from, "Bee-Realm")
  -- The same character on the guild channel later, under a new id: one player still.
  A:fire("CHAT_MSG_ADDON", "CofferBoard", update("Bnt0000002", 2), "GUILD", "Bee-Realm")
  eq(A:db().peers.Bnt0000001, nil)
  eq(count(A:db().peers), 3)
end)

test("comm: the roster and the friends list are remembered until they change", function()
  local bus = social_bus()
  local roster, friends = { "Old-Realm" }, { "Zed-Realm" }
  local A = player(bus, "Aaa", { guild = "G", roster = roster, friends = friends })
  local api = A.api
  local rosterWalks, friendWalks = 0, 0
  local realRoster, realFriend = api.GetGuildRosterInfo, api.C_FriendList.GetFriendInfoByIndex
  api.GetGuildRosterInfo = function(...) rosterWalks = rosterWalks + 1; return realRoster(...) end
  api.C_FriendList.GetFriendInfoByIndex = function(...) friendWalks = friendWalks + 1; return realFriend(...) end
  local mid = 0
  local function whisper(id, sender)
    mid = mid + 1
    A:fire("CHAT_MSG_ADDON", "CofferBoard", A.ns.Share.Parts("N,/h600:10", "e", id, mid)[1], "WHISPER", sender)
  end
  whisper("Old0000001", "Old-Realm")
  truthy(A:db().peers.Old0000001, "a member's whisper is taken")
  local r0, f0 = rosterWalks, friendWalks
  for i = 2, 6 do whisper("Old000000" .. i, "Old-Realm") end
  eq({ rosterWalks, friendWalks }, { r0, f0 }, "more whispers read neither list again")
  -- One member leaves and another joins: the count is the same, so only the event tells. The clock
  -- doesn't move.
  roster[1] = "New-Realm"
  A:fire("GUILD_ROSTER_UPDATE")
  whisper("New0000001", "New-Realm")
  truthy(A:db().peers.New0000001, "a member who joined is found")
  whisper("Old0000009", "Old-Realm")
  eq(A:db().peers.Old0000009, nil, "a member who left isn't")
  eq(#A.ns.Comm.state.unknown, 1, "their whisper is kept, as a stranger's is")
  -- A friend replaced by another, the same way.
  friends[1] = "Fri-Realm"
  A:fire("FRIENDLIST_UPDATE")
  whisper("Fri0000001", "Fri-Realm")
  truthy(A:db().peers.Fri0000001, "a friend added is found")
  eq(A.ns.Comm.state.known["w:Fri-Realm"], { kind = "whisper", name = "Fri-Realm" })
  whisper("Zed0000001", "Zed-Realm")
  eq(A:db().peers.Zed0000001, nil, "a friend removed isn't")
  -- A member count that changes without the event is read again too.
  roster[2] = "Two-Realm"
  whisper("Two0000001", "Two-Realm")
  truthy(A:db().peers.Two0000001)
  -- Out of the guild, no member is found.
  A.social.guild = nil
  whisper("New0000002", "New-Realm")
  eq(A:db().peers.New0000002, nil)
end)

test("comm: your own messages are dropped", function()
  local bus = social_bus()
  bus.guildEcho = true
  local A = sharer(bus, "Aaa", { guild = "G" })
  A.ns.Events.state.probe = true
  kill(A, 50)
  A:wait(10)
  A.ns.Comm.Broadcast()
  A:wait(10)
  eq(A:db().peers, {})
  eq(types(A.sent), "HU", "no answer to its own hello")
  truthy(probed(A, "board drop guild own"))
end)

test("comm: interleaved updates from several players join separately", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  local Share = A.ns.Share
  -- A payload of several parts that decodes: three characters with 30 zones each.
  local function big(cu)
    local recs = {}
    for c = 1, 3 do
      local fields = { (c == 1 and "N" or "A") .. ",/h3000:" .. cu }
      for z = 1, 30 do fields[#fields + 1] = z .. ":10:" .. z end
      recs[c] = table.concat(fields, ",")
    end
    return table.concat(recs, ";")
  end
  truthy(Share.Decode(big(1)), "the control decodes")
  local senders = {
    { name = "Bbb-Realm", parts = Share.Parts(big(1), "e", "Bbb0000001", 7) },
    { name = "Ccc-Realm", parts = Share.Parts(big(2), "e", "Ccc0000001", 7), skip = 2 },
    { name = "Ddd-Realm", parts = Share.Parts(big(3), "e", "Ddd0000001", 7), reverse = true },
  }
  local n = #senders[1].parts
  truthy(n >= 3, "several parts")
  local function send(text, sender) A:fire("CHAT_MSG_ADDON", "CofferBoard", text, "GUILD", sender) end
  for i = 1, n do
    for _, s in ipairs(senders) do
      local k = s.reverse and (n + 1 - i) or i
      if k ~= s.skip then send(s.parts[k], s.name) end
    end
  end
  local peers = A:db().peers
  truthy(peers["Bbb0000001"], "B's lines are saved")
  eq(peers["Bbb0000001"].name, "Bbb")
  eq(#peers["Bbb0000001"].chars, 3)
  eq(peers["Bbb0000001"].chars[1].acts.herbing.cu, 1)
  eq(peers["Ddd0000001"].chars[1].acts.herbing.cu, 3, "D's, sent in reverse, too")
  eq(peers["Ccc0000001"], nil, "C's is missing a part")
  eq(count(A.ns.Comm.state.partials), 1)
  A:wait(59)
  A.ns.Events.Tick()
  eq(count(A.ns.Comm.state.partials), 1)
  A:wait(1)
  A.ns.Events.Tick()
  eq(count(A.ns.Comm.state.partials), 0, "C's buffer is gone after 60 s")
  send(senders[2].parts[2], "Ccc-Realm")
  eq(peers["Ccc0000001"], nil, "a late part doesn't finish it")
end)

test("comm: Forever names match", function()
  -- Both realm functions give "", and senders read Name-CAMWOWUS1Realm2PvP.
  local bus = social_bus()
  local B = player(bus, "Bob", { home = "", friends = { "Aaa" } })
  B.realm = "CAMWOWUS1Realm2PvP"
  B.api.GetRealmName = function() return "" end
  farmed(B, B.ns.Events.state.charKey, "herbing", 1448, 3600, 200000)
  B.ns.Comm.SetSharing(true)
  local A = player(bus, "Aaa", { home = "", friends = { "Bob" } })
  A.api.GetRealmName = function() return "" end
  A.ns.Comm.SetSharing(true)
  A:wait(2)
  B:wait(10)
  local peer = A:db().peers[B:db().shareID]
  truthy(peer, "the friend's whisper is accepted")
  eq(peer.name, "Bob")
  truthy(A.ns.Comm.state.known["w:Bob-CAMWOWUS1Realm2PvP"])
  -- With your own realm known, a guildmate from another realm is marked.
  local bus2 = social_bus()
  local A2 = player(bus2, "Aaa", { guild = "G" })
  local B2 = player(bus2, "Bob", { guild = "G" })
  B2.realm = "Other"
  farmed(B2, B2.ns.Events.state.charKey, "herbing", 1448, 3600, 200000)
  B2.ns.Comm.SetSharing(true)
  B2.ns.Comm.Broadcast()
  B2:wait(5)
  local id = B2:db().shareID
  eq(A2:db().peers[id].name, "Bob (*)")
  A2.api.FOREIGN_SERVER_LABEL = " (other realm)"
  B2.ns.Comm.Broadcast()
  B2:wait(5)
  eq(A2:db().peers[id].name, "Bob (other realm)")
  local name = A2.ns.Comm.DisplayName
  eq(name("Bob-Other", "Realm"), "Bob (other realm)")
  A2.api.FOREIGN_SERVER_LABEL = nil
  eq(name("Bob-Other", "Realm"), "Bob (*)")
  eq(name("Bob-Realm", "Realm"), "Bob")
  eq(name("Bob", "Realm"), "Bob")
  eq(name("Bob-Other", nil), "Bob", "no mark while your realm is unknown")
  eq(name("Bob-Other", ""), "Bob")
  eq(name("Bob-Burning Blades", "BurningBlades"), "Bob")
  eq(name("Bob-", "Realm"), "Bob")
end)

test("comm: hostile text through the event raises no error", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Fri-Realm" } }, { interface = 16000 })
  local B = player(bus, "Bbb", { guild = "G" }, { interface = 16000 })
  farmed(B, "Bbb-Realm", "herbing", 1448, 3600, 200000)
  B.ns.Comm.SetSharing(true)
  B.ns.Comm.Broadcast()
  B:wait(5)
  local Share = A.ns.Share
  local before = deepcopy(A:db().peers)
  truthy(before[B:db().shareID], "the control: B's update is saved")
  local function fire(...)
    local ok, err = pcall(A.fire, A, ...)
    truthy(ok, "the event raised: " .. tostring(err))
  end
  local ID = "AbCdEfGh12"
  -- Task 1's bad messages and bad updates, and Review Focus 1's own.
  local hostile = {
    "2HfAbCdEfGh12", "1XfAbCdEfGh12", "", "1", "1H", "1Hf",
    "1HfAbCdEfGh1", "1HfAbCdEfGh123", "1HfAbCdEfGh-2", "1UfAbCdEfG-12,7,1,2:x",
    "1UfAbCdEfGh12,7,0,2:x", "1UfAbCdEfGh12,7,3,2:x", "1UfAbCdEfGh12,7,1,21:x",
    "1UfAbCdEfGh12,7,1,2", "1UfAbCdEfGh12,,1,2:x", "1UfAbCdEfGh12,12345,1,2:x",
    "1UfAbCdEfGh12,7,001,2:x", "1UfAbCdEfGh12,7,1,2x:x", "1UfAbCdEfGh12,0x7,1,2:x",
    "1Cf", "1Cf1234567890", "1Cfabc", "1Cf-1", "1Cf1e5", "1CfAbCdEfGh12", "1H1AbCdEfGh12",
    "1UfAbCdEfGh12,7,1,2:" .. string.rep("x", 236),
    "1HfAbCdEfGh12 ", "1SfAbCdEfGh12x", "1Sf" .. B:db().shareID .. "x",
    "1UfAbCdEfGh12,7,0,0:x", "1UfAbCdEfGh12,7,99,99:x", "1UfAbCdEfGh12,1e3,1,1:x",
    string.rep("1", 300), "1UfAbCdEfGh12,7,1,1:" .. string.rep("N", 280),
    Share.Parts(string.rep("N,/h60:1;", 40), "f", ID, 8)[1], -- part 1 of 2, and the rest never comes
  }
  local badUpdates = {
    "X", "N", "N,/x60:1", "N,/h60:1;", ";N,/h60:1", "A,/h60:1,1448:61:0", "A,201/h60:1", "A,0/h60:1",
    "AKNIGHT,70/h60:1", "Adruid,70", "A,/h-1:1", "A,/h1.5:1", "A,/h0x1F:1", "A,/h1e999:1", "A,/h2592001:1",
    "A,/h 5:1", "A,/h60:1234567890123", "A,/h1234567890123:1", "A,/h60:1,1:1:1234567890123",
    "A,/h60:1,-12345678:1:0", "A,/h60:1,1.5:1:0", "A,/h60:1,0x1:1:0", "A,/h60:1,1:1", "A,/h60:1,1:1:0:0",
    "N,/h60:1;N,/h60:1", "A,/h60:1/h60:1", "A,/h60:1/z60:1", "A,/h60:1/", "A,/h60", "A,/h:1",
    "A,;I1", "A,;I=x", "A,;Ix=y", "A,;I5=a;I5=b",
  }
  local zones = { "A,/h9999:1" }
  for z = 1, 31 do zones[#zones + 1] = z .. ":1:0" end
  badUpdates[#badUpdates + 1] = table.concat(zones, ",")
  for _, s in ipairs(badUpdates) do hostile[#hostile + 1] = "1UfAbCdEfGh12,7,1,1:" .. s end
  math.randomseed(2)
  for _ = 1, 300 do
    local t = {}
    for i = 1, math.random(0, 300) do t[i] = string.char(math.random(0, 255)) end
    hostile[#hostile + 1] = table.concat(t)
  end
  for _, s in ipairs(hostile) do
    fire("CHAT_MSG_ADDON", "CofferBoard", s, "GUILD", "Evil-Realm")
    fire("CHAT_MSG_ADDON", "CofferBoard", s, "WHISPER", "Fri-Realm")
    fire("CHAT_MSG_ADDON", "CofferBoard", s, "WHISPER", "Stranger-Realm")
    fire("BN_CHAT_MSG_ADDON", "CofferBoard", s, "WHISPER", 99)
  end
  -- Arguments of the wrong kind, or none.
  local hello = "1Hf" .. ID
  for _, args in ipairs({
    {}, { "CofferBoard" }, { "CofferBoard", 12, "GUILD", "Evil-Realm" }, { "CofferBoard", {}, "GUILD", "Evil-Realm" },
    { "CofferBoard", hello, "GUILD" }, { "CofferBoard", hello, "GUILD", 12 }, { "CofferBoard", hello, "GUILD", {} },
    { "CofferBoard", hello, "GUILD", "" }, { "CofferBoard", hello, nil, "Evil-Realm" },
    { "CofferBoard", hello, {}, "Evil-Realm" },
    { "CofferBoard", hello, "WHISPER", {} }, { {}, hello, "GUILD", "Evil-Realm" }, { 12, hello, "GUILD", "Evil-Realm" },
  }) do
    fire("CHAT_MSG_ADDON", args[1], args[2], args[3], args[4])
    fire("BN_CHAT_MSG_ADDON", args[1], args[2], args[3], args[4])
  end
  fire("BN_CHAT_MSG_ADDON", "CofferBoard", hello, "WHISPER", "21")
  fire("GUILD_ROSTER_UPDATE")
  fire("FRIENDLIST_UPDATE")
  A:wait(61)
  A.ns.Events.Tick()
  eq(A:db().peers, before, "nothing saved, nothing removed")
  eq(count(A.ns.Comm.state.partials), 0)
  eq(#A.ns.Comm.state.unknown, 0)
  eq(#A.sent, 0)
  -- Task 1's fuzz, with the receiver's own client letter, so it gets as far as joining and reading. A
  -- cut or changed seed can still be a good update, so here only: no error, and B's lines untouched.
  math.randomseed(1)
  local function randomBytes(n)
    local t = {}
    for i = 1, n do t[i] = string.char(math.random(0, 255)) end
    return table.concat(t)
  end
  local seeds = {
    Share.Message("hello", "f", ID), Share.Message("stop", "f", ID), Share.Message("check", "f", 42),
    Share.Parts("N,/h600:10,1448:600:10;A,/b300:5,-36:300:5;I36=The Deadmines", "f", ID, 3)[1],
    "N" .. "DRUID,70/h600:10,1448:600:10/m60:1", "A,/h1:1;I9=%41%4",
  }
  local inputs = {}
  for _ = 1, 2000 do inputs[#inputs + 1] = randomBytes(math.random(0, 300)) end
  for _, s in ipairs(seeds) do
    for _ = 1, 60 do
      local c = { s:byte(1, -1) }
      for _ = 1, math.random(1, 4) do
        if #c > 0 then c[math.random(1, #c)] = math.random(0, 255) end
      end
      local m = {}
      for i, b in ipairs(c) do m[i] = string.char(b) end
      local mutated = table.concat(m)
      inputs[#inputs + 1] = mutated
      inputs[#inputs + 1] = s:sub(1, math.random(0, #s))
      inputs[#inputs + 1] = s:sub(math.random(1, #s))
      inputs[#inputs + 1] = s .. s
      inputs[#inputs + 1] = (mutated .. ";"):rep(math.random(1, 8))
    end
  end
  for _, s in ipairs(inputs) do fire("CHAT_MSG_ADDON", "CofferBoard", s, "GUILD", "Fuzz-Realm") end
  A:wait(61)
  A.ns.Events.Tick()
  eq(count(A.ns.Comm.state.partials), 0)
  eq(A:db().peers[B:db().shareID], before[B:db().shareID])
  for id, p in pairs(A:db().peers) do
    truthy(type(id) == "string" and #id == 10, "a saved id")
    truthy(type(p.name) == "string" and type(p.chars) == "table" and #p.chars <= 20, "a saved peer")
  end
end)

test("comm: alt names never travel", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Ccc-Realm" }, id = 10, project = 2,
    bnet = { { id = 14, name = "Ddd", realm = "Realm", project = 2 } } })
  farmed(A, "Aaa-Realm", "herbing", 1448, 3600, 200000)
  farmed(A, "Zyxwalt-Realm", "mining", 1440, 2400, 90000, { class = "MAGE", level = 30 })
  farmed(A, "Qopalt-Elsewhere", "fishing", 1436, 1200, 5000, { class = "PRIEST", level = 12 })
  local B = player(bus, "Bbb", { guild = "G" })
  local C = player(bus, "Ccc", { friends = { "Aaa-Realm" } })
  local D = player(bus, "Ddd", { id = 14, project = 2,
    bnet = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } } })
  for _, w in ipairs({ B, C, D }) do w.ns.Comm.SetSharing(true) end
  A.ns.Comm.SetSharing(true)
  for _ = 1, 12 do
    bus:wait(30)
    A.ns.Events.Tick()
  end
  kill(A, 50)
  B.ns.Comm.Hello()
  for _ = 1, 12 do
    bus:wait(30)
    A.ns.Events.Tick()
  end
  local id = A:db().shareID
  for _, w in ipairs({ B, C, D }) do
    eq(#w:db().peers[id].chars, 3, w.name .. " has all three of A's characters")
  end
  A.ns.Comm.SetSharing(false)
  bus:wait(30)
  truthy(types(A.sent):find("H") and types(A.sent):find("U") and types(A.sent):find("S"), types(A.sent))
  for _, m in ipairs(A.sent) do
    for _, word in ipairs({ "Zyxwalt", "Qopalt", "Elsewhere" }) do
      truthy(not m.text:find(word, 1, true), word .. " travelled in " .. m.text)
    end
  end
end)

-- Who to share with, and the offline line ------------------------------------------------------------------

-- A in guild G with Bbb (a guildmate who is also A's friend) and Ccc (a friend outside the guild), and
-- Battle.net friends playing Bbb, Ccc and Eee. Nobody else shares.
local function routesWorld()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", id = 10, project = 2, friends = { "Bbb-Realm", "Ccc-Realm" },
    bnet = {
      { id = 12, name = "Bbb", realm = "Realm", project = 2 },
      { id = 13, name = "Ccc", realm = "Realm", project = 2 },
      { id = 21, name = "Eee", realm = "Realm", project = 2 },
    } })
  player(bus, "Bbb", { guild = "G", id = 12, project = 2 })
  player(bus, "Ccc", { id = 13, project = 2 })
  player(bus, "Eee", { id = 21, project = 2 })
  return bus, A
end

-- The messages w sent after the first n, as "route type", sorted.
local function sentRoutes(w, n)
  local out = {}
  for _, m in ipairs(after(w, n)) do out[#out + 1] = routeOf(m) .. " " .. m.text:sub(2, 2) end
  table.sort(out)
  return out
end

local function withType(list, t)
  local out = {}
  for i, r in ipairs(list) do out[i] = r .. " " .. t end
  return out
end

test("comm: each route can be turned off", function()
  local cases = {
    { off = {}, want = { "GUILD nil", "WHISPER Ccc-Realm", "bn 21" } },
    { off = { "guild" }, want = { "WHISPER Bbb-Realm", "WHISPER Ccc-Realm", "bn 21" } },
    { off = { "friends" }, want = { "GUILD nil", "bn 13", "bn 21" } },
    { off = { "bnet" }, want = { "GUILD nil", "WHISPER Ccc-Realm" } },
    { off = { "guild", "friends" }, want = { "bn 12", "bn 13", "bn 21" } },
    { off = { "guild", "friends", "bnet" }, want = {} },
  }
  for _, c in ipairs(cases) do
    local label = "with " .. (#c.off > 0 and table.concat(c.off, " and ") or "nothing") .. " off"
    local bus, A = routesWorld()
    local Comm = A.ns.Comm
    local s = A:db().settings
    -- A save without the fields starts with all three on.
    eq(s.shareGuild, nil)
    eq(s.shareFriends, nil)
    eq(s.shareBnet, nil)
    for _, k in ipairs({ "guild", "friends", "bnet" }) do eq(Comm.Route(k), true, k) end
    for _, k in ipairs(c.off) do Comm.SetRoute(k, false) end
    for _, k in ipairs(c.off) do eq(Comm.Route(k), false, k) end
    if c.off[1] == "guild" then eq(s.shareGuild, false) end
    local rs = {}
    for _, to in ipairs(Comm.Recipients()) do
      rs[#rs + 1] = to.kind == "bn" and ("bn " .. to.id) or to.kind == "guild" and "GUILD nil" or ("WHISPER " .. to.name)
    end
    table.sort(rs)
    eq(rs, c.want, "recipients " .. label)
    -- The hello follows the routes.
    Comm.SetSharing(true)
    bus:wait(10)
    eq(sentRoutes(A, 0), withType(c.want, "H"), "hello " .. label)
    -- And so does an update to everyone, as if all four had told A they use Coffer.
    for _, name in ipairs({ "Bbb-Realm", "Ccc-Realm" }) do Comm.state.known["w:" .. name] = { kind = "whisper", name = name } end
    for _, id in ipairs({ 12, 13, 21 }) do Comm.state.known["b:" .. id] = { kind = "bn", id = id } end
    local n = #A.sent
    Comm.Broadcast()
    bus:wait(10)
    eq(sentRoutes(A, n), withType(c.want, "U"), "update " .. label)
  end
  -- Not a route.
  local _, A = routesWorld()
  eq(A.ns.Comm.Route("party"), false)
  eq(A.ns.Comm.Route(nil), false)
  A.ns.Comm.SetRoute("party", false)
  A.ns.Comm.SetRoute(nil, false)
  eq(A:db().settings.party, nil)
  eq(A:db().settings.shareParty, nil)
  A.ns.Comm.SetRoute("guild", false)
  eq(A:db().settings.shareGuild, false)
  A.ns.Comm.SetRoute("guild", true)
  eq(A:db().settings.shareGuild, true)
  eq(A.ns.Comm.Route("guild"), true)
end)

test("comm: a hello is answered only on a route that's on", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", id = 10, project = 2, friends = { "Ccc-Realm", "Ddd-Realm" },
    bnet = { { id = 21, name = "Eee", realm = "Realm", project = 2 } } })
  local B = player(bus, "Bbb", { guild = "G", id = 12, project = 2 })                -- a guildmate
  local C = player(bus, "Ccc", { id = 13, project = 2, friends = { "Aaa-Realm" } })  -- a friend
  local D = player(bus, "Ddd", { guild = "G", id = 14, project = 2 })                -- a friend in the guild
  local E = player(bus, "Eee", { id = 21, project = 2,
    bnet = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } } })             -- a Battle.net friend
  local Comm = A.ns.Comm
  local function answers(n)
    local out = {}
    for _, m in ipairs(after(A, n)) do
      if m.text:sub(2, 2) == "U" then out[#out + 1] = routeOf(m) end
    end
    table.sort(out)
    return out
  end
  Comm.SetSharing(true)
  Comm.SetRoute("guild", false)
  bus:wait(10)
  local n0 = #A.sent
  for _, w in ipairs({ B, C, D, E }) do w.ns.Comm.SetSharing(true) end
  bus:wait(10)
  bus:wait(10)
  eq(answers(n0), { "WHISPER Ccc-Realm", "WHISPER Ddd-Realm", "bn 21" },
    "the guild route is off: the guildmate gets no answer, the friend in the guild gets a whisper")
  eq(Comm.state.known["w:Ddd-Realm"], { kind = "whisper", name = "Ddd-Realm" }, "a friend heard on the guild channel is known")
  eq(Comm.state.known["w:Bbb-Realm"], nil, "a guildmate who isn't a friend isn't")
  Comm.SetRoute("guild", true)
  Comm.SetRoute("friends", false)
  Comm.SetRoute("bnet", false)
  bus:wait(10)
  local n1 = #A.sent
  for _, w in ipairs({ B, C, D, E }) do w.ns.Comm.Hello() end
  bus:wait(10)
  bus:wait(10)
  eq(answers(n1), { "WHISPER Bbb-Realm", "WHISPER Ddd-Realm" },
    "only the guild route is on: the friend's and the Battle.net friend's hellos get no answer")
  -- A route turned off while an answer waits takes the answer with it.
  local n2 = #A.sent
  B.ns.Comm.Hello()
  Comm.SetRoute("guild", false)
  bus:wait(10)
  eq(answers(n2), {})
end)

test("comm: turning a route off tells those players and resends to the rest", function()
  local bus = social_bus()
  local back = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } }
  local A = player(bus, "Aaa", { guild = "G", id = 10, project = 2, friends = { "Bbb-Realm", "Ccc-Realm" },
    bnet = {
      { id = 12, name = "Bbb", realm = "Realm", project = 2 },
      { id = 13, name = "Ccc", realm = "Realm", project = 2 },
      { id = 21, name = "Eee", realm = "Realm", project = 2 },
    } })
  local B = player(bus, "Bbb", { guild = "G", id = 12, project = 2, friends = { "Aaa-Realm" }, bnet = back })
  local M = player(bus, "Mmm", { guild = "G" })
  local C = player(bus, "Ccc", { id = 13, project = 2, friends = { "Aaa-Realm" }, bnet = back })
  local E = player(bus, "Eee", { id = 21, project = 2, bnet = back })
  farmed(A, "Aaa-Realm", "herbing", 1448, 3600, 200000)
  local Comm = A.ns.Comm
  Comm.SetSharing(true)
  bus:wait(10)
  -- As if each had told A they use Coffer: Bbb and Ccc by whisper, all three accounts by Battle.net.
  for _, name in ipairs({ "Bbb-Realm", "Ccc-Realm" }) do Comm.state.known["w:" .. name] = { kind = "whisper", name = name } end
  for _, id in ipairs({ 12, 13, 21 }) do Comm.state.known["b:" .. id] = { kind = "bn", id = id } end
  Comm.Broadcast()
  bus:wait(10)
  local id = A:db().shareID
  local function have() return { B:db().peers[id] ~= nil, M:db().peers[id] ~= nil, C:db().peers[id] ~= nil, E:db().peers[id] ~= nil } end
  eq(have(), { true, true, true, true })
  local function resend()
    local n = #A.sent
    A.ns.Events.Tick()
    bus:wait(10)
    return sentRoutes(A, n)
  end
  -- The guild route off: one stop to the guild, then the friend in the guild gets it by whisper.
  local n = #A.sent
  Comm.SetRoute("guild", false)
  bus:wait(5)
  eq(sentRoutes(A, n), { "GUILD nil S", "WHISPER Bbb-Realm H" }, "and a hello to the friend the guild no longer reaches")
  eq(have(), { false, false, true, true })
  eq(Comm.state.lastPayload, nil)
  eq(Comm.state.owed, true, "a resend is owed")
  eq(resend(), { "WHISPER Bbb-Realm U", "WHISPER Ccc-Realm U", "bn 21 U" })
  eq(have(), { true, false, true, true })
  eq(resend(), {}, "sent once")
  -- The guild route on: a hello, then the next update to everyone goes though nothing changed.
  n = #A.sent
  Comm.SetRoute("guild", true)
  for _ = 1, 10 do
    bus:wait(30)
    A.ns.Events.Tick()
  end
  bus:wait(10)
  eq(sentRoutes(A, n), { "GUILD nil H", "GUILD nil U", "WHISPER Ccc-Realm U", "bn 21 U" })
  eq(have(), { true, true, true, true })
  -- The friends route off: no whisper stop to the friend the guild still reaches, nor to Ccc, whose
  -- account the Battle.net route still reaches; that account gets the resend now.
  n = #A.sent
  Comm.SetRoute("friends", false)
  bus:wait(5)
  eq(sentRoutes(A, n), { "bn 13 H" })
  eq(have(), { true, true, true, true })
  eq(resend(), { "GUILD nil U", "bn 13 U", "bn 21 U" })
  eq(have(), { true, true, true, true })
  Comm.SetRoute("friends", true)
  bus:wait(5)
  -- An update to everyone (turning the route on cleared the last one), then the Battle.net route off:
  -- no stop to an account the guild or a friend's whisper reaches.
  Comm.Broadcast()
  bus:wait(10)
  n = #A.sent
  Comm.SetRoute("bnet", false)
  bus:wait(5)
  eq(sentRoutes(A, n), { "bn 21 S" })
  eq(have(), { true, true, true, false })
  eq(resend(), { "GUILD nil U", "WHISPER Ccc-Realm U" })
  eq(have(), { true, true, true, false })
end)

test("comm: turning a route on says hello there", function()
  local bus, A = routesWorld()
  local Comm = A.ns.Comm
  local refreshed = 0
  A.ns.UI = { Refresh = function() refreshed = refreshed + 1 end }
  -- With sharing off, a route change only saves the setting.
  for _, k in ipairs({ "guild", "friends", "bnet" }) do Comm.SetRoute(k, false) end
  eq(refreshed, 3, "each change refreshes the window")
  local s = A:db().settings
  eq({ s.shareGuild, s.shareFriends, s.shareBnet }, { false, false, false })
  Comm.SetRoute("guild", true)
  Comm.SetRoute("guild", false)
  bus:wait(10)
  eq(#A.sent, 0, "with sharing off, route changes send nothing")
  eq(Comm.state.owed, false)
  -- Sharing on with every route off says nothing.
  Comm.SetSharing(true)
  bus:wait(10)
  eq(#A.sent, 0)
  local n = #A.sent
  Comm.SetRoute("bnet", true)
  bus:wait(5)
  eq(sentRoutes(A, n), { "bn 12 H", "bn 13 H", "bn 21 H" }, "no other route reaches any of them")
  n = #A.sent
  Comm.SetRoute("friends", true)
  bus:wait(5)
  eq(sentRoutes(A, n), { "WHISPER Bbb-Realm H", "WHISPER Ccc-Realm H" }, "with the guild route off, the friend in it too")
  n = #A.sent
  Comm.SetRoute("guild", true)
  bus:wait(5)
  eq(sentRoutes(A, n), { "GUILD nil H" }, "the guild channel only")
  -- Already on: nothing. Nor does a friend list change after say hello twice.
  n = #A.sent
  Comm.SetRoute("guild", true)
  A:fire("FRIENDLIST_UPDATE")
  A:fire("BN_FRIEND_INFO_CHANGED", 5)
  bus:wait(5)
  eq(#after(A, n), 0)
  eq(Comm.state.owed, false, "turning routes on owes no resend")
end)

test("comm: offline known friends aren't whispered", function()
  local bus = social_bus()
  local back = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } }
  local A = player(bus, "Aaa", { id = 10, project = 2, friends = { "Ccc-Realm", "Ddd-Realm" },
    bnet = { { id = 21, name = "Eee", realm = "Realm", project = 2 }, { id = 22, name = "Fff", realm = "Realm", project = 2 } } })
  local C = player(bus, "Ccc", { id = 13, project = 2, friends = { "Aaa-Realm" } })
  local D = player(bus, "Ddd", { id = 14, project = 2, friends = { "Aaa-Realm" } })
  local E = player(bus, "Eee", { id = 21, project = 2, bnet = back })
  local F = player(bus, "Fff", { id = 22, project = 2, bnet = back })
  for _, w in ipairs({ C, D, E, F }) do w.ns.Comm.SetSharing(true) end
  A.ns.Comm.SetSharing(true)
  bus:wait(10)
  bus:wait(10)
  local keys = {}
  for k in pairs(A.ns.Comm.state.known) do keys[#keys + 1] = k end
  table.sort(keys)
  eq(keys, { "b:21", "b:22", "w:Ccc-Realm", "w:Ddd-Realm" })
  bus.online["Ccc-Realm"] = false
  bus.online["Eee"] = false
  local n = #A.sent
  A.ns.Comm.Broadcast()
  bus:wait(10)
  eq(sentRoutes(A, n), { "WHISPER Ddd-Realm U", "bn 22 U" })
  -- A route's stops skip them.
  n = #A.sent
  A.ns.Comm.SetRoute("friends", false)
  A.ns.Comm.SetRoute("bnet", false)
  bus:wait(10)
  eq(sentRoutes(A, n), { "WHISPER Ddd-Realm S", "bn 22 S" })
  A.ns.Comm.SetRoute("friends", true)
  A.ns.Comm.SetRoute("bnet", true)
  bus:wait(10)
  -- And so do the stops as sharing goes off.
  n = #A.sent
  A.ns.Comm.SetSharing(false)
  bus:wait(10)
  eq(sentRoutes(A, n), { "WHISPER Ddd-Realm S", "bn 22 S" })
end)

test("comm: a friend's stop makes them unknown", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { friends = { "Ccc-Realm" }, id = 10, project = 2,
    bnet = { { id = 21, name = "Eee", realm = "Realm", project = 2 } } })
  local C = player(bus, "Ccc", { friends = { "Aaa-Realm" }, id = 13, project = 2 })
  local E = player(bus, "Eee", { id = 21, project = 2, bnet = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } } })
  C.ns.Comm.SetSharing(true)
  E.ns.Comm.SetSharing(true)
  A.ns.Comm.SetSharing(true)
  bus:wait(10)
  bus:wait(10)
  truthy(A.ns.Comm.state.known["w:Ccc-Realm"])
  truthy(A.ns.Comm.state.known["b:21"])
  C.ns.Comm.SetSharing(false)
  E.ns.Comm.SetSharing(false)
  bus:wait(10)
  eq(A.ns.Comm.state.known, {})
end)

test("comm: a burst of friend list changes is looked at once a second", function()
  local bus = social_bus()
  player(bus, "Ccc", {})
  local A = sharer(bus, "Aaa", { friends = { "Ccc-Realm" }, id = 10, project = 2 })
  local walks = 0
  local real = A.api.BNGetNumFriends
  A.api.BNGetNumFriends = function(...)
    walks = walks + 1
    return real(...)
  end
  A:wait(6)
  eq(types(A.sent), "H")
  eq(walks, 1, "the login hello looks once")
  for _ = 1, 20 do A:fire("BN_FRIEND_INFO_CHANGED", 5) end
  eq(walks, 2, "the first change is looked at at once")
  A:wait(1)
  eq(walks, 3, "and the rest once, a second later")
  A:wait(5)
  eq(walks, 3)
  -- A friend who goes and comes back within that second still gets their hello.
  bus.online["Ccc-Realm"] = false
  A:fire("FRIENDLIST_UPDATE")
  bus.online["Ccc-Realm"] = nil
  A:fire("FRIENDLIST_UPDATE")
  A:wait(1)
  eq(types(A.sent), "HH")
  eq(walks, 5)
end)

test("comm: the offline line after Coffer's whisper is hidden", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { friends = { "Bob-Realm" } }, { money = 1000 })
  local B = player(bus, "Bob", { friends = { "Aaa-Realm" } })
  B.ns.Comm.SetSharing(true)
  eq(A.ns.Comm.state.known["w:Bob-Realm"], { kind = "whisper", name = "Bob-Realm" }, "Bob's hello: a known friend")
  A.ns.Events.state.probe = true
  local E = A.ns.Events
  local function filter(msg, ...) return E.SystemFilter(nil, "CHAT_MSG_SYSTEM", msg, ...) end
  local line = "No player named 'Bob' is currently playing."
  eq(filter(line), false, "before Coffer whispers Bob")
  A.ns.Comm.SetSharing(true)
  eq(routeOf(A.sent[#A.sent]), "WHISPER Bob-Realm", "the hello whispers Bob")
  A:wait(4.9)
  eq(filter(line), true, "Bob went offline: the line is hidden")
  eq(A.ns.Comm.state.known["w:Bob-Realm"], nil, "and Bob leaves the known friends")
  eq(select("#", filter(line)), 1)
  eq(filter(line), true, "in every chat frame")
  eq(filter("No player named 'Bob-Realm' is currently playing."), true, "with the realm too")
  eq(filter("No player named 'Zed' is currently playing."), false, "a name Coffer didn't whisper")
  eq(filter("No player named '' is currently playing."), false)
  truthy(probed(A, "board hide Bob"))
  A:wait(1.1)
  eq(filter(line), false, "6 seconds after the whisper")
  -- Another language's format, its magic characters taken as themselves.
  A.api.ERR_CHAT_PLAYER_NOT_FOUND_S = "Spieler '%s' nicht gefunden (offline)."
  A.ns.Comm.Hello()
  eq(routeOf(A.sent[#A.sent]), "WHISPER Bob-Realm")
  eq(filter("Spieler 'Bob' nicht gefunden (offline)."), true, "the client's own format")
  eq(filter("Spieler 'Bob' nicht gefunden offline!"), false)
  eq(filter(line), false, "the English line isn't this client's")
  A.api.ERR_CHAT_PLAYER_NOT_FOUND_S = 12
  eq(filter(line), true, "a format that isn't a string: the English one")
  -- Nothing it's handed raises an error.
  for _, bad in ipairs({ 12, {}, "", true, string.rep("No player named '", 400) }) do
    local ok, r = pcall(filter, bad)
    truthy(ok, tostring(r))
    eq(r, false)
  end
  local ok, r = pcall(filter, nil)
  truthy(ok, tostring(r))
  eq(r, false)
  -- A sale line still gets its note.
  local SOLD = "A buyer has been found for your auction of %s."
  A.api.ERR_AUCTION_SOLD_S = SOLD
  A:add(765, 10)
  A:fire("AUCTION_HOUSE_SHOW")
  A.hooks.PostCommodity({ id = 765 }, 1, 10, 4200)
  A:fire("AUCTION_HOUSE_AUCTION_CREATED", 1)
  A:fire("AUCTION_HOUSE_CLOSED")
  local hide, msg, extra = filter(SOLD:format("Silverleaf"), "x")
  eq({ hide, msg, extra }, { false, SOLD:format("Silverleaf") .. " (listed at 42s each)", "x" })
  eq(select("#", filter("You pet Orange Tabby.")), 1)
end)

test("comm: a route turned on gets your update at the next one", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G" })
  local M = player(bus, "Mmm", { guild = "G" })
  farmed(A, "Aaa-Realm", "herbing", 1448, 3600, 200000)
  A.ns.Comm.SetRoute("guild", false)
  A.ns.Comm.SetSharing(true)
  for _ = 1, 3 do
    bus:wait(30)
    A.ns.Events.Tick()
  end
  truthy(A.ns.Comm.state.lastPayload, "the first update to everyone went, to nobody")
  eq(#A.sent, 0)
  A.ns.Comm.SetRoute("guild", true)
  eq(A.ns.Comm.state.owed, false, "no resend owed: it waits for the next update")
  local due = A.ns.Comm.state.nextUpdate
  for _ = 1, 11 do
    bus:wait(30)
    A.ns.Events.Tick()
    if A.clock < due then eq(types(A.sent), "H", "nothing to everyone before the next update") end
  end
  truthy(M:db().peers[A:db().shareID], "the guild has your lines within five minutes, with nothing new farmed")
  eq(types(A.sent), "HU")
end)

test("comm: with the guild route off, a guildmate on Battle.net is said hello to", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", id = 10, project = 2,
    bnet = { { id = 12, name = "Bbb", realm = "Realm", project = 2 } } })
  local B = player(bus, "Bbb", { guild = "G", id = 12, project = 2,
    bnet = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } } })
  B.ns.Comm.SetSharing(true)
  A.ns.Comm.SetSharing(true)
  bus:wait(10)
  bus:wait(10)
  eq(A.ns.Comm.state.known, {}, "the guild reaches each: no Battle.net message either way")
  local n = #A.sent
  A.ns.Comm.SetRoute("guild", false)
  bus:wait(10)
  bus:wait(10)
  eq(sentRoutes(A, n), { "GUILD nil S", "bn 12 H" })
  eq(A.ns.Comm.state.known["b:12"], { kind = "bn", id = 12 }, "B answered by Battle.net")
  n = #A.sent
  bus:wait(30)
  A.ns.Events.Tick()
  bus:wait(10)
  eq(sentRoutes(A, n), { "bn 12 U" }, "the first update to everyone reaches B by Battle.net")
  truthy(B:db().peers[A:db().shareID], "and B has A's lines")
end)

test("comm: a route turned off before your first update leaves it on time", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Ccc-Realm" } })
  local C = player(bus, "Ccc", { friends = { "Aaa-Realm" } })
  farmed(A, "Aaa-Realm", "herbing", 1448, 3600, 200000)
  C.ns.Comm.SetSharing(true)
  A.ns.Comm.SetSharing(true)
  local t0 = A.clock
  bus:wait(1)
  A.ns.Comm.SetRoute("guild", false)
  eq(A.ns.Comm.state.owed, false, "nothing has gone to everyone yet, so nothing is owed")
  A.ns.Events.Tick()
  eq(A.ns.Comm.state.lastPayload, nil, "no update to everyone at the first tick")
  local function updates()
    local out = {}
    for _, m in ipairs(A.sent) do
      if m.text:sub(2, 2) == "U" then out[#out + 1] = routeOf(m) end
    end
    return out
  end
  for _ = 1, 5 do
    bus:wait(10)
    A.ns.Events.Tick()
    if A.clock < t0 + 60 then eq(updates(), {}, "nothing to everyone before FIRST_UPDATE") end
  end
  truthy(A.ns.Comm.state.known["w:Ccc-Realm"], "Ccc answered the hello and is known")
  bus:wait(10)
  A.ns.Events.Tick()
  bus:wait(5)
  eq(updates(), { "WHISPER Ccc-Realm" }, "the first update, at FIRST_UPDATE")
  truthy(C:db().peers[A:db().shareID], "Ccc has your lines")
end)

test("comm: what's queued on a route turned off doesn't go", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", id = 10, project = 2, friends = { "Ccc-Realm" },
    bnet = { { id = 21, name = "Eee", realm = "Realm", project = 2 } } })
  local M = player(bus, "Mmm", { guild = "G" })
  local C = player(bus, "Ccc", { friends = { "Aaa-Realm" } })
  local E = player(bus, "Eee", { id = 21, project = 2, bnet = { { id = 10, name = "Aaa", realm = "Realm", project = 2 } } })
  -- An update of three parts that decodes: two characters with 30 zones each.
  local recs = {}
  for c = 1, 2 do
    local fields = { (c == 1 and "N" or "A") .. ",/h3000:1" }
    for z = 1, 30 do fields[#fields + 1] = z .. ":10:" .. z end
    recs[c] = table.concat(fields, ",")
  end
  local payload = table.concat(recs, ";")
  truthy(A.ns.Share.Decode(payload), "the control decodes")
  eq(#A.ns.Share.Parts(payload, "e", "AbCdEfGh12", 1), 3)
  A.ns.Share.Encode = function() return payload end
  local Comm = A.ns.Comm
  Comm.SetSharing(true)
  bus:wait(5)
  Comm.state.known["w:Ccc-Realm"] = { kind = "whisper", name = "Ccc-Realm" }
  Comm.state.known["b:21"] = { kind = "bn", id = 21 }
  local id = A:db().shareID
  local function have() return { M:db().peers[id] ~= nil, C:db().peers[id] ~= nil, E:db().peers[id] ~= nil } end
  -- Each update has three parts; the first part to the guild goes at once, the rest wait their turn.
  local function queued(turnOff)
    Comm.Broadcast()
    local n = #A.sent
    eq(routeOf(A.sent[n]), "GUILD nil")
    turnOff()
    bus:wait(20)
    return sentRoutes(A, n)
  end
  -- The guild route off: only the stop goes to the guild, and the player's own check still goes.
  eq(queued(function()
    Comm.Send(GUILD, "1C123", { test = true })
    Comm.SetRoute("guild", false)
  end), { "GUILD nil C", "GUILD nil S", "WHISPER Ccc-Realm U", "WHISPER Ccc-Realm U", "WHISPER Ccc-Realm U",
    "bn 21 U", "bn 21 U", "bn 21 U" })
  eq(have(), { false, true, true }, "Mmm never had a whole update")
  Comm.SetRoute("guild", true)
  bus:wait(5)
  -- The friends route off: the whisper parts go too.
  eq(queued(function() Comm.SetRoute("friends", false) end),
    { "GUILD nil U", "GUILD nil U", "WHISPER Ccc-Realm S", "bn 21 U", "bn 21 U", "bn 21 U" })
  eq(have(), { true, false, true })
  Comm.SetRoute("friends", true)
  bus:wait(5)
  -- The Battle.net route off: and the Battle.net parts.
  eq(queued(function() Comm.SetRoute("bnet", false) end),
    { "GUILD nil U", "GUILD nil U", "WHISPER Ccc-Realm U", "WHISPER Ccc-Realm U", "WHISPER Ccc-Realm U", "bn 21 S" })
  eq(have(), { true, true, false }, "the routes still on got whole updates")
  eq(#Comm.state.queue, 0)
end)

-- The test commands --------------------------------------------------------------------------------------

-- What w says in chat from now on, probe lines left out.
local function chat(w)
  local said = {}
  w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m)
    if not m:find("Coffer probe:", 1, true) then said[#said + 1] = m end
  end }
  return said
end

-- The names other players' lines show under on w's board, the echo and made-up players included, sorted.
local function boardWith(w)
  local out = {}
  for _, e in ipairs(w.ns.Board.Peers(w:db(), w.ns.Comm.Extra())) do out[#out + 1] = e.name end
  table.sort(out)
  return out
end

test("comm: board check reports each path", function()
  local HEAD = "Coffer board check (Classic Era): "
  local SENT = HEAD .. "sent a test message to your guild and a whisper to yourself; results in 10 seconds."
  local function result(g, w) return HEAD .. "guild message came back: " .. g .. ". Whisper to yourself came back: " .. w .. "." end
  -- In a guild whose messages come back to the sender: both come back. Sharing is off.
  local bus = social_bus()
  bus.guildEcho = true
  local A = player(bus, "Mainy", { guild = "G" })
  local B = player(bus, "Bbb", { guild = "G" })
  A.ns.Events.state.probe = true
  B.ns.Events.state.probe = true
  local said = chat(A)
  eq(A.ns.Comm.Sharing(), false)
  A.ns.Events.Slash("board check")
  eq(said, { SENT })
  A:wait(1)
  eq(#A.sent, 2, "one to the guild, one whisper")
  eq(routeOf(A.sent[1]), "GUILD nil")
  eq(routeOf(A.sent[2]), "WHISPER Mainy-Realm")
  truthy(A.sent[1].text:find("^1Ce%d+$"), A.sent[1].text)
  eq(A.sent[2].text, A.sent[1].text)
  local nonce = tonumber(A.sent[1].text:sub(4))
  truthy(nonce >= 1 and nonce <= 999999999)
  A:wait(8.5)
  eq(#said, 1, "the results wait 10 s")
  A:wait(0.5)
  eq(said, { SENT, result("yes", "yes") })
  truthy(probed(A, "board got guild C from Mainy-Realm"))
  truthy(probed(A, "board got whisper C from Mainy-Realm"))
  -- Reported, it is no longer pending: a late copy of it is dropped.
  truthy(not probed(A, "board drop guild check"))
  A:fire("CHAT_MSG_ADDON", "CofferBoard", A.sent[1].text, "GUILD", "Mainy-Realm")
  truthy(probed(A, "board drop guild check"), "a late copy is dropped")
  A:wait(60)
  eq(#A.sent, 2, "nothing else is sent")
  eq(A:db().peers, {})
  eq(A.ns.Comm.state.known, {})
  eq(A.ns.Comm.state.unknown, {})
  -- Another Coffer in the guild drops it: nothing saved, nothing answered.
  eq(#B.sent, 0)
  eq(B:db().peers, {})
  truthy(probed(B, "board drop guild check"))
  -- The guild's messages don't come back: no.
  bus.guildEcho = false
  A.ns.Events.Slash("board check")
  A:wait(10)
  eq(said[#said], result("no", "yes"))
  -- A check with another client's letter, or a nonce not pending, doesn't count, on any channel.
  A.ns.Events.Slash("board check")
  local text = A.sent[#A.sent].text
  local mine = tonumber(text:sub(4))
  A:wait(1)
  A:fire("CHAT_MSG_ADDON", "CofferBoard", "1Cr" .. mine, "GUILD", "Mainy-Realm")
  A:fire("CHAT_MSG_ADDON", "CofferBoard", "1Ce" .. (mine % 999999999 + 1), "GUILD", "Mainy-Realm")
  truthy(probed(A, "board drop guild client"))
  A:wait(10)
  eq(said[#said], result("no", "yes"))
  -- A second check while one is pending: its own nonce and its own report; the first's nonce is stale.
  local n0 = #A.sent
  A.ns.Events.Slash("board check")
  A:wait(1)
  local first = A.sent[n0 + 1].text
  A:wait(4)
  A.ns.Events.Slash("board check")
  A:wait(1)
  local second = A.sent[#A.sent].text
  truthy(first ~= second, "a fresh nonce")
  local before = #said
  A:fire("CHAT_MSG_ADDON", "CofferBoard", first, "GUILD", "Mainy-Realm")
  A:wait(4)
  eq(#said, before + 1, "the first's report")
  eq(said[#said], result("no", "yes"))
  A:wait(5)
  eq(#said, before + 2, "the second's report")
  eq(said[#said], result("no", "yes"), "the first's nonce counted for neither")
  eq(B:db().peers, {})
  eq(#B.sent, 0)

  -- Outside a guild: a whisper only.
  bus = social_bus()
  local C = player(bus, "Mainy", {})
  said = chat(C)
  C.ns.Events.Slash("board check")
  eq(said, { HEAD .. "sent a whisper to yourself (you're not in a guild); results in 10 seconds." })
  C:wait(10)
  eq(#C.sent, 1)
  eq(routeOf(C.sent[1]), "WHISPER Mainy-Realm")
  eq(said[2], result("not in a guild", "yes"))

  -- A send the game refuses.
  for _, case in ipairs({ { 10, "not sent (result 10)", "not sent (result 10)" },
                          { function(chatType) return chatType == "WHISPER" and 10 or 0 end, "yes", "not sent (result 10)" } }) do
    bus = social_bus()
    bus.guildEcho = true
    local D = player(bus, "Mainy", { guild = "G", result = case[1] })
    said = chat(D)
    D.ns.Events.Slash("board check")
    D:wait(10)
    eq(said[2], result(case[2], case[3]))
  end

  -- Each client by its name; Forever has no realm, so the whisper goes to the bare name.
  for _, c in ipairs({ { 11509, "Classic Era" }, { 11600, "Classic Era" }, { 16000, "WoW Forever" },
                       { 20505, "TBC Anniversary" }, { 50500, "Mists Classic" }, { 110200, "Retail" },
                       { 900, "unknown client" } }) do
    bus = social_bus()
    local W = player(bus, "Mainy", { interface = c[1], home = c[1] == 16000 and "" or nil })
    said = chat(W)
    W.ns.Events.Slash("board check")
    eq(said[1], "Coffer board check (" .. c[2] .. "): sent a whisper to yourself (you're not in a guild); results in 10 seconds.")
    W:wait(10)
    eq(routeOf(W.sent[1]), c[1] == 16000 and "WHISPER Mainy" or "WHISPER Mainy-Realm")
    eq(said[2], "Coffer board check (" .. c[2] .. "): guild message came back: not in a guild. Whisper to yourself came back: yes.")
  end
end)

test("comm: only your own guild message or whisper counts for check and echo", function()
  local HEAD = "Coffer board check (Classic Era): "
  local bus = social_bus()
  -- Your guild messages don't come back, and your whisper to yourself is refused, so nothing of yours
  -- comes back: only what others send could say yes.
  local A = player(bus, "Mainy", { guild = "G", id = 10, project = 2,
    result = function(chatType) return chatType == "WHISPER" and 10 or 0 end,
    bnet = { { id = 21, name = "Bee", realm = "Realm", project = 2 } } })
  player(bus, "Bbb", { guild = "G" })
  A.ns.Events.state.probe = true
  local said = chat(A)
  A.ns.Events.Slash("board check")
  local text = A.sent[1].text
  truthy(text:find("^1Ce%d+$"), text)
  local function fire(channel, sender) A:fire("CHAT_MSG_ADDON", "CofferBoard", text, channel, sender) end
  fire("WHISPER", "Bbb-Realm")
  fire("GUILD", "Bbb-Realm")
  for _, ch in ipairs({ "PARTY", "RAID", "INSTANCE_CHAT", "CHANNEL" }) do fire(ch, "Mainy-Realm") end
  A:fire("BN_CHAT_MSG_ADDON", "CofferBoard", text, "WHISPER", 21)
  A:wait(10)
  eq(said[#said], HEAD .. "guild message came back: no. Whisper to yourself came back: not sent (result 10).")
  for _, line in ipairs({ "board drop whisper check", "board drop guild check", "board drop party check",
                          "board drop raid check", "board drop instance_chat check", "board drop channel check",
                          "board drop bn check" }) do
    truthy(probed(A, line), line)
  end
  -- Your own guild message and whisper still count.
  A.social.result = nil
  A.ns.Events.Slash("board check")
  text = A.sent[#A.sent].text
  fire("GUILD", "Mainy-Realm")
  A:wait(10)
  eq(said[#said], HEAD .. "guild message came back: yes. Whisper to yourself came back: yes.")

  -- A part carrying your id from anyone else never reaches the echo player.
  local d = A:db()
  d.shareID = "Mine000001"
  A.ns.Events.Slash("board echo")
  local part = A.ns.Share.Parts("N,/h600:10", "e", d.shareID, 7)[1]
  local function forge(channel, sender) A:fire("CHAT_MSG_ADDON", "CofferBoard", part, channel, sender) end
  forge("GUILD", "Bbb-Realm")
  forge("WHISPER", "Bbb-Realm")
  forge("PARTY", "Mainy-Realm")
  A:fire("BN_CHAT_MSG_ADDON", "CofferBoard", part, "WHISPER", 21)
  eq(A.ns.Comm.state.echoPlayer, nil)
  eq(d.peers, {}, "and it isn't saved either")
  truthy(probed(A, "board drop guild own") and probed(A, "board drop whisper own") and probed(A, "board drop bn own"))
  forge("WHISPER", "Mainy-Realm")
  truthy(A.ns.Comm.state.echoPlayer, "your own whisper is")
  A.ns.Comm.state.echoPlayer = nil
  forge("GUILD", "Mainy-Realm")
  truthy(A.ns.Comm.state.echoPlayer, "and your own guild message")
end)

test("comm: Forever surnames: you are whispered and recognized by your whole name", function()
  -- Seen in game on Forever (2026-12-20): UnitName("player") gives "Safycha", "Forever"; chat, the guild
  -- roster and Battle.net write "Safycha Forever"; a whisper to "Safycha" alone finds no one.
  local HEAD = "Coffer board check (WoW Forever): "
  local bus = social_bus()
  bus.guildEcho = true
  local A = player(bus, "Safycha", { guild = "G", surname = "Forever", home = "", interface = 16000 })
  local B = player(bus, "Dirtydjango", { guild = "G", surname = "Fett", home = "", interface = 16000 })
  A.ns.Events.state.probe = true
  local said = chat(A)
  A.ns.Events.Slash("board check")
  A:wait(10)
  eq(routeOf(A.sent[2]), "WHISPER Safycha Forever")
  eq(said[#said], HEAD .. "guild message came back: yes. Whisper to yourself came back: yes.")
  truthy(probed(A, "board got guild C from Safycha Forever"))
  truthy(probed(A, "board got whisper C from Safycha Forever"))

  -- Echo comes back, under your whole name, and a guildmate gets your lines.
  farmed(A, A.ns.Events.state.charKey, "herbing", 1448, 3600, 200000)
  A.ns.Comm.SetSharing(true)
  A.ns.Events.Slash("board echo")
  A:wait(5)
  truthy(A.ns.Comm.state.echoPlayer, "the echo came back")
  eq(A.ns.Comm.state.echoPlayer.name, "Safycha Forever")
  A.ns.Comm.Broadcast()
  A:wait(5)
  eq(B:db().peers[A:db().shareID].name, "Safycha Forever")

  -- Matching: the character name decides; surnames only when both carry one.
  local same = A.ns.Comm.SameName
  truthy(same("Safycha Forever", "Safycha", nil))
  truthy(same("Safycha", "Safycha Forever", nil))
  truthy(same("Safycha Forever", "safycha forever", nil) == false, "the character name's case still counts")
  truthy(same("Bob Fett", "Bob fett", nil))
  truthy(not same("Bob Fett", "Bob Smith", nil))
  truthy(not same("Safycha Forever", "Saf", nil))
  truthy(same("Bob Fett-Realm", "Bob", "Realm"))
  truthy(not same("Bob Fett-Other", "Bob Fett", "Realm"))
  truthy(same("Bob-Realm", "Bob-Realm", "Realm"))

  -- With no surname from the client yet, the whisper goes to the name alone, as before.
  local bus2 = social_bus()
  local C = player(bus2, "Mainy", { home = "", interface = 16000 })
  C.api.UnitName = function(unit) if unit == "player" then return "Mainy", "" end end
  C.ns.Events.Slash("board check")
  C:wait(1)
  eq(routeOf(C.sent[1]), "WHISPER Mainy")
  -- UnitNameUnmodified, where the client has it, comes first: a setting can hide the surname from UnitName.
  C.api.UnitNameUnmodified = function(unit) if unit == "player" then return "Mainy", "Smith" end end
  C.ns.Events.Slash("board check")
  C:wait(1)
  eq(routeOf(C.sent[#C.sent]), "WHISPER Mainy Smith")
end)

test("comm: board echo off takes only the whispers to yourself", function()
  local bus = social_bus()
  local A = sharer(bus, "Mainy", { guild = "G", lockdown = false })
  A:wait(10)
  chat(A)
  A.social.lockdown = true
  A.ns.Comm.Send(GUILD, "1Hkept")
  A.ns.Comm.Send({ kind = "whisper", name = "Mainy-Realm" }, "1Ualone", { echo = true }) -- no group
  A.ns.Events.Slash("board echo")
  A.ns.Events.Slash("board echo")
  local left = {}
  for _, e in ipairs(A.ns.Comm.state.queue) do left[#left + 1] = e.text end
  eq(left, { "1Hkept" })
end)

test("comm: a check goes ahead of the updates not started yet, and one still held says not sent yet", function()
  local HEAD = "Coffer board check (Classic Era): "
  local function result(g, w) return HEAD .. "guild message came back: " .. g .. ". Whisper to yourself came back: " .. w .. "." end
  local bus = social_bus()
  bus.guildEcho = true
  local friends = { "Faa-Realm", "Fbb-Realm", "Fcc-Realm", "Fdd-Realm" }
  local A = sharer(bus, "Mainy", { guild = "G", friends = friends, lockdown = false })
  for _, f in ipairs(friends) do player(bus, f:match("^[^-]+"), { friends = { "Mainy-Realm" } }) end
  A:wait(10)
  bigUpdate(A)
  for _, f in ipairs(friends) do A.ns.Comm.state.known["w:" .. f] = { kind = "whisper", name = f } end
  A.ns.Comm.Broadcast()
  eq(#A.ns.Comm.state.queue, 14, "an update of three parts to the guild and four friends, one part gone")
  local said = chat(A)
  A.ns.Events.Slash("board check")
  local first = {}
  for i = 1, 5 do
    local e = A.ns.Comm.state.queue[i]
    first[i] = e.text:sub(2, 2) .. " " .. (e.to.name == "Mainy-Realm" and "yourself" or e.to.kind)
  end
  eq(first, { "U guild", "U guild", "C guild", "C yourself", "U whisper" },
    "behind the rest of the guild's half-sent update, ahead of the friends' updates")
  -- The two parts ahead of it go first, a second each, so the report waits two seconds more.
  eq(said[1], HEAD .. "sent a test message to your guild and a whisper to yourself; results in 12 seconds.")
  A:wait(11)
  eq(said[2], nil, "not yet")
  A:wait(1)
  eq(said[2], result("yes", "yes"), "the check went before the friends' updates")
  A:wait(20)
  eq(#A.ns.Comm.state.queue, 0, "and the update after it")
  local parts = 0
  for _, m in ipairs(A.sent) do if m.text:find("^1Ue") then parts = parts + 1 end end
  eq(parts, 15, "every part went")
  -- A second check while the first is still queued goes behind it, not in front.
  A.social.lockdown = true
  A.ns.Events.Slash("board check")
  A.ns.Comm.Send(GUILD, "1C1", { test = true })
  local q = A.ns.Comm.state.queue
  eq({ q[1].to.kind, q[2].to.kind, q[3].text }, { "guild", "whisper", "1C1" })
  -- Held by a lockdown for the whole 10 s: not sent yet, on both paths.
  A:wait(10)
  eq(said[#said], result("not sent yet", "not sent yet"))
  A.social.lockdown = false
  A:wait(5)
  eq(#A.ns.Comm.state.queue, 0)
end)

test("comm: board echo shows your lines as another player would see them", function()
  local ON = 'Coffer: board echo on until /reload; your own shared lines show as "Mainy (echo)".'
  for _, guild in ipairs({ "G", false }) do
    local bus = social_bus()
    bus.guildEcho = true
    local A = sharer(bus, "Mainy", { guild = guild or nil })
    farmed(A, "Mainy-Realm", "herbing", 1448, 3600, 200000)
    farmed(A, "Alty-Realm", "mining", 1440, 2400, 90000, { class = "MAGE", level = 30 })
    A:wait(30)
    A.ns.Events.state.probe = true
    local Comm = A.ns.Comm
    local said = chat(A)
    local n0, at = #A.sent, A.api.time()
    A.ns.Events.Slash("board echo")
    eq(said, { ON })
    eq(Comm.state.echo, true)
    A:wait(5)
    eq(sentRoutes(A, n0), { "WHISPER Mainy-Realm U" }, "your update, whispered to yourself at once")
    local x = Comm.state.echoPlayer
    truthy(x, "the whisper fills the echo player")
    eq(x.id, A:db().shareID)
    eq(x.mark, "echo")
    eq(x.heard, at, "heard as it came, at once")
    eq(boardWith(A), { "Mainy (echo)", "alt of Mainy (echo)" })
    eq(Comm.Extra()[1], x)
    eq(A:db().peers, {}, "never saved")
    eq(Comm.state.known, {}, "never learnt")
    eq(Comm.state.unknown, {})
    -- Every update to everyone whispers you too; your own guild update counts as well.
    Comm.state.echoPlayer = nil
    n0 = #A.sent
    Comm.Broadcast()
    A:wait(5)
    eq(sentRoutes(A, n0), guild and { "GUILD nil U", "WHISPER Mainy-Realm U" } or { "WHISPER Mainy-Realm U" })
    truthy(Comm.state.echoPlayer)
    eq(A:db().peers, {})
    eq(Comm.state.known, {})
    -- A failed whisper to yourself leaves the update to everyone alone.
    A.social.result = function(chatType) return chatType == "WHISPER" and 10 or 0 end
    Comm.Broadcast()
    A:wait(5)
    truthy(Comm.state.lastPayload, "the update to everyone still counts as sent")
    eq(Comm.state.owed, false)
    A.social.result = nil
    -- No answer to anything of your own.
    n0 = #A.sent
    A:wait(60)
    eq(#after(A, n0), 0)
    -- Off: the echo player goes, and nothing more is whispered to you.
    A.ns.Events.Slash("board echo")
    eq(said[#said], "Coffer: board echo off.")
    eq(Comm.state.echo, false)
    eq(Comm.state.echoPlayer, nil)
    eq(boardWith(A), {})
    n0 = #A.sent
    Comm.Broadcast()
    A:wait(5)
    eq(sentRoutes(A, n0), guild and { "GUILD nil U" } or {})
    eq(Comm.state.echoPlayer, nil, "your own update with echo off is dropped")
    if guild then truthy(probed(A, "board drop guild own")) end
    eq(A:db().peers, {})
  end

  -- With sharing off: nothing goes out, until sharing is turned on.
  local bus = social_bus()
  local B = player(bus, "Mainy", { guild = "G" })
  farmed(B, "Mainy-Realm", "herbing", 1448, 3600, 200000)
  local said = chat(B)
  B.ns.Events.Slash("board echo")
  eq(said, { ON .. " Sharing is off, so nothing goes out until you turn it on." })
  B.ns.Comm.Broadcast()
  for _ = 1, 12 do
    B:wait(30)
    B.ns.Events.Tick()
  end
  eq(#B.sent, 0)
  eq(B.ns.Comm.state.echoPlayer, nil)
  -- Turned on: the first update to everyone whispers you too.
  B.ns.Comm.SetSharing(true)
  for _ = 1, 4 do
    B:wait(30)
    B.ns.Events.Tick()
  end
  eq(sentRoutes(B, 0), { "GUILD nil H", "GUILD nil U", "WHISPER Mainy-Realm U" })
  eq(boardWith(B), { "Mainy (echo)" })

  -- Echo parts still queued when a route goes off still go; when echo goes off they don't.
  bus = social_bus()
  local C = sharer(bus, "Mainy", { guild = "G" })
  C:wait(30)
  bigUpdate(C)
  local n0 = #C.sent
  C.ns.Events.Slash("board echo")
  C.ns.Comm.Broadcast()
  C.ns.Comm.SetRoute("guild", false)
  C:wait(20)
  local sent = sentRoutes(C, n0)
  local whispers = 0
  for _, r in ipairs(sent) do if r == "WHISPER Mainy-Realm U" then whispers = whispers + 1 end end
  eq(whispers, 6, "both echo updates whole: the one at echo on, and the broadcast's")
  eq(#sent, 7, "and the stop to the guild; no guild part")
  n0 = #C.sent
  C.ns.Comm.Broadcast()
  eq(#after(C, n0), 1, "the first part goes at once")
  C.ns.Events.Slash("board echo")
  C:wait(20)
  eq(#after(C, n0), 1, "the rest of the whisper to yourself goes with echo")
  eq(#C.ns.Comm.state.queue, 0)
end)

test("comm: board fake fills the board", function()
  local NAMES = { "Ashgrove", "Bramblewood", "Corvina", "Dunmere", "Elowen", "Fenwick" }
  local bus = social_bus()
  local A = player(bus, "Mainy", { guild = "G" })
  local said = chat(A)
  local ns = A.ns
  A.ns.Events.Slash("board fake")
  eq(said, { "Coffer: six made-up players marked (test) are on the board until /reload." })
  local extra = ns.Comm.Extra()
  eq(#extra, 6)
  local classes = {}
  for _, c in ipairs(ns.Share.CLASSES) do classes[c] = true end
  local zone = (ns.Events.Zone())
  local now, old, alts = A.api.time(), 0, 0
  for i, x in ipairs(extra) do
    eq(x.id, string.format("test%06d", i))
    eq(x.name, NAMES[i])
    eq(x.mark, "test")
    eq(x.names, { [36] = "The Deadmines" })
    if x.heard == now - 3 * 86400 then old = old + 1 else eq(x.heard, now, x.name) end
    truthy(#x.chars >= 1 and #x.chars <= 3, x.name)
    for _, c in ipairs(x.chars) do
      if not c.named then alts = alts + 1 end
      truthy(classes[c.class], tostring(c.class))
      truthy(c.level >= 20 and c.level <= 60, x.name)
      local n = 0
      for o, a in pairs(c.acts) do
        n = n + 1
        truthy(ns.Farm.BOARD[o], o)
        truthy(a.sec >= 2400 and a.sec <= 6 * 3600, x.name .. " " .. o .. " " .. a.sec)
        local rate = ns.Board.Rate(a.cu, a.sec)
        truthy(rate >= 100000 and rate <= 900000, x.name .. " " .. o .. " " .. rate)
        local sec = 0
        for z, zc in pairs(a.zones) do
          truthy(z == zone or z == 0 or z == -36, tostring(z))
          sec = sec + zc.sec
        end
        eq(sec, a.sec, "the zones add up")
        truthy(a.zones[zone] and a.zones[0] and a.zones[-36], "your zone, 0 and the Deadmines")
      end
      truthy(n == 2 or n == 3, x.name .. " has " .. n)
    end
  end
  eq(old, 1, "one heard 3 days ago, the rest today")
  truthy(alts > 0, "some alts")
  -- On the board, marked, each player ranked somewhere; none saved, nothing sent.
  local entries = ns.Board.Peers(A:db(), extra)
  local ranked = {}
  for _, e in ipairs(entries) do eq(e.mark, "test") end
  for _, o in ipairs(ns.Farm.ORDER) do
    for _, row in ipairs((ns.Board.Rows(entries, o))) do ranked[row.entry.peer] = true end
  end
  eq(count(ranked), 6)
  eq(A:db().peers, {})
  eq(#A.sent, 0)
  -- Hide one: its lines go, and stay gone the next time.
  ns.Share.Hide(A:db(), "test000003", "Corvina")
  for _, name in ipairs(boardWith(A)) do truthy(not name:find("Corvina", 1, true), name) end
  truthy(#boardWith(A) > 0)
  -- A second fake removes them.
  A.ns.Events.Slash("board fake")
  eq(said[#said], "Coffer: the made-up players are gone.")
  eq(ns.Comm.Extra(), {})
  eq(boardWith(A), {})
  A.ns.Events.Slash("board fake")
  local shown = {}
  for _, e in ipairs(ns.Board.Peers(A:db(), ns.Comm.Extra())) do shown[e.peer] = true end
  eq(count(shown), 5, "Corvina still hidden")
  ns.Share.ShowHidden(A:db())
  shown = {}
  for _, e in ipairs(ns.Board.Peers(A:db(), ns.Comm.Extra())) do shown[e.peer] = true end
  eq(count(shown), 6, "shown again")
  eq(A:db().peers, {})

  -- In the Deadmines, or nowhere: the zones merge and all six still come.
  for _, where in ipairs({ "instance", "none" }) do
    local W = player(social_bus(), "Mainy", {})
    if where == "instance" then W.instance = { name = "The Deadmines", type = "party", id = 36 } else W.map = nil end
    chat(W)
    W.ns.Events.Slash("board fake")
    local list = W.ns.Comm.Extra()
    eq(#list, 6, where)
    for _, x in ipairs(list) do
      for _, c in ipairs(x.chars) do
        for _, a in pairs(c.acts) do
          local sec = 0
          for _, zc in pairs(a.zones) do sec = sec + zc.sec end
          eq(sec, a.sec, where)
        end
      end
    end
  end
end)
