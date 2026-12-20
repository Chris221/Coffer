-- Comm: the sender. Worlds on a fake message bus (fake_social): who gets a message, the send queue and
-- its timing, the sharing gate, and the lockdown rules.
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

test("comm: nothing is sent with sharing off", function()
  local bus = social_bus()
  local A = player(bus, "Aaa", { guild = "G", friends = { "Ccc-Realm" }, id = 10, project = 2,
    bnet = { { id = 11, name = "Dee", realm = "Realm", project = 2 } } }, { money = 10 })
  player(bus, "Bbb", { guild = "G", id = 12, project = 2 })
  player(bus, "Ccc", { id = 13, project = 2 })
  player(bus, "Dee", { id = 11, project = 2 })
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
  A.ns.Comm.SendUpdate(GUILD)
  eq(#after(A, n0), 1)
  A.social.lockdown = true
  A:wait(70)
  eq(#after(A, n0), 1, "part 1 only")
  eq(#A.ns.Comm.state.queue, 0, "the rest is dropped")
  eq(A.ns.Comm.state.lastPayload, nil)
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
    local A = player(bus, "Aaa", { guild = "G", lockdown = false })
    player(bus, "Bbb", { guild = "G" })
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
  A.ns.Comm.SendUpdate(GUILD)
  A:wait(60)
  local sent = after(A, n0)
  local part3 = 0
  for _, m in ipairs(sent) do if m.text:find(",3,3:", 1, true) then part3 = part3 + 1 end end
  eq(part3, 0, "part 3 never goes out")
  eq(#A.ns.Comm.state.queue, 0)
  eq(A.ns.Comm.state.lastPayload, nil)
  A.social.result = 0
  local n1 = #A.sent
  A.ns.Events.Tick()
  A:wait(5)
  eq(types(after(A, n1)), "UUU")
  -- A permanent code drops the update and does not ask for another.
  A.social.result = function() return 7 end
  local n2 = #A.sent
  A.ns.Comm.SendUpdate(GUILD)
  A:wait(10)
  eq(#after(A, n2), 1)
  eq(#A.ns.Comm.state.queue, 0)
  A.social.result = 0
  A.ns.Events.Tick()
  A:wait(10)
  eq(#after(A, n2), 1, "no resend")
end)
