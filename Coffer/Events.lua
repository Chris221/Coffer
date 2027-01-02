local _, ns = ...

-- Glue between the WoW API and the pure logic. Every API read goes through E.api (the game's _G,
-- or a fake in tests) and through ask(), so a missing API or a secret value (WoW: Forever restricts
-- addons like Midnight does) reads as nil. Coffer's own logic is never wrapped in pcall: its errors
-- reach the game's error handler (and Snag). Hooks are run through xpcall with that same handler
-- (E.RunHook), so an error there is still reported but cannot break the client call it hooks.

local E = { api = _G, handlers = {}, hooks = {} }
ns.Events = E
local handlers, hooks = E.handlers, E.hooks
local unpack = unpack or table.unpack
local L = ns.L

local PREFIX = "|cffffd100Coffer probe:|r"
-- Lines the probe keeps in CofferDB.probe, oldest dropped first. Raise it for a long in-game test,
-- and put it back before a release.
local PROBE_CAP = 3000 -- lines kept: some hours of play, so a whole session can be read after it
local QUEST_WINDOW = 3     -- s: the Complete Quest click or QUEST_TURNED_IN -> money / items
local TAXI_WINDOW = 3      -- s: TakeTaxiNode -> the flight's money (the map closes before it lands)
local TOKEN_ARMED = 60     -- s: a WoW Token buy dialog at a known price -> the player's Accept and the gold taken
local TOKEN_WINDOW = 5     -- s: the same with no price known (any loss then is taken for the token)
local ORDER_WINDOW = 5     -- s: PlaceNewOrder -> the crafting order's fee
local AUCTIONABLE_TOKEN_ITEM_ID = 122270  -- the tradable WoW Token (Blizzard_AuctionHouseUtil.lua)
local LOOT_AFTER = 1       -- s: autoloot coins can land just after LOOT_CLOSED
local BANK_MONEY_WINDOW = 3  -- s: a warband/guild bank gold call -> the money change
local LEGACY_POST_WINDOW = 5  -- s: a legacy AH post owes a deposit this long after its call or latest evidence
E.BUY_WINDOW = 10          -- s: an AH purchase call -> the money it takes
E.CANCEL_WINDOW = 10       -- s: an auction cancelled -> its item back in the bags
local TICK = 30
local PICK_POCKET = 921   -- spell id
-- s: Pick Pocket is instant, so its loot window opens only after the server answers.
local PICK_WINDOW = 2
local OPEN_WINDOW = 2      -- s: an item in the bags opened -> its loot window
local NOTE_WINDOW = 10     -- s: a loot window this soon after Pick Pocket or Pick Lock is noted (CofferDB.picks)
local NOTES = 200          -- of those kept, newest last
local NAME_BATCH = 40      -- nameless mobs asked for at once (E.NameMobs)
local NAME_TRIES = 5       -- times one is asked for before it is left till the next login or reload
local CORPSES = 200        -- corpse GUIDs remembered per session (Drops: each counts once)

local state = {
  probe = false,      -- /coffer probe; kept in CofferDB.probeOn, so it stays on across logins and reloads
  lootOpen = false,   -- a loot window is open and already handled (LOOT_READY and LOOT_OPENED both fire)
  lastSpell = nil,    -- { kind, at }
  lastCast = nil,     -- { id, name, at }: the player's last spell cast, recognised or not (probe)
  lastPick = nil,     -- { id, at, on, claimed }: the last Pick Pocket or Pick Lock; on: GUIDs it can have been cast on
                      -- (nil when none could be read); claimed once a window was its pickpocket
  pickSent = nil,     -- the same set for a Pick Pocket on its way, read as the player sent it
  context = {},       -- open windows: merchant, mail, auction, trade, taxi, trainer, loot, bank, tradeskill
  questAt = nil,      -- a quest was just turned in: the click (GetQuestReward), then QUEST_TURNED_IN
  questTitle = nil, questCost = nil, -- that quest's name and the copper it asks for, read at the click (nil: not known)
  turnIns = {},       -- quests just turned in, for the gold they pay: { at, gold (nil: not known), turned, paid } (E.TurnIn)
  acceptAt = nil,     -- a quest was just accepted: the click (AcceptQuest), then QUEST_ACCEPTED
  bankMoney = nil,    -- warband/guild bank gold moved: { at, ch = "warband" | "guild", sign = -1 deposit | 1 withdrawal }
  tokenBuy = nil,     -- a WoW Token buy dialog shown: { at, price } (price nil when unknown)
  orderAt = nil,      -- a crafting order was placed (C_CraftingOrders.PlaceNewOrder)
  taxiAt = nil,       -- TakeTaxiNode called (the flight is paid after TAXIMAP_CLOSED)
  pendingLoot = {},   -- itemID -> { o, est, at, m, z } from the last loot windows (m: npc id of the mob, false when mixed; z: the zone)
  lateLoot = {},      -- loot that has not reached the bags yet, kept longer (Bags.Remember)
  landed = {},        -- what just reached the bags, for a roll reported after its item (Bags.Won)
  rolls = {},         -- rolls won this session, once each: "encounter:drop" -> item link
  nameTries = {},     -- npcID -> times its name was asked for (E.NameMobs)
  corpses = { seen = {}, order = {} }, -- this session's looted corpses: seen[guid] = { [itemID] = true }, order = guids oldest first
  mobNames = {},      -- npcID -> name seen this session (target, mouseover)
  lootOrigin = nil, lootClosedAt = nil,
  lootEst = nil,      -- lootOrigin is a guess (Origin.FromLoot): its coin gets no zone (Farm)
  sold = {},          -- merchant sales waiting for their money: { itemID, n, price } (FIFO)
  buys = {},          -- itemID -> { cost } bought at the open merchant
  repair = false,     -- a repair waiting for its charge: { bill = copper or nil }
  repairBill = nil,   -- what repairing everything cost as the merchant opened
  lastSpend = nil,
  ahBuy = nil,        -- the AH purchase under way: { id, n, total, at } (Hooks.lua: buying)
  cancels = {},       -- itemID -> { n, at }: auctions cancelled, their items not back yet
  vendorBuys = {},    -- merchant purchases waiting for their money: { id, cost, at } (FIFO); back = the buyback it is
  vendorLots = {},    -- the last vendor sales, oldest first, for a buyback: Money's lots with evs, their log entries
  backs = {},         -- buybacks clicked, waiting for their item: { id, n, lot, at } (Bags.Pickup)
  trainerBuys = {},   -- trainer purchases waiting for their money: { name, cost, at } (FIFO)
  trainerPaid = {},   -- skill name -> when its money came (a late second click is no purchase)
  taxiTo = nil, codFrom = nil,
  posts = 0,          -- deposits owed by created AH posts, not charged yet
  postIDs = {},       -- the item of each of those deposits, in step with posts (FIFO)
  pendingPosts = {},  -- posts sent, not yet answered: { id, name, n, price, owed, charged } (FIFO)
  warnedPost = nil,
  legacyPost = nil,   -- the legacy AH post under way: { id, name, stackSize, total, price, listed, charged, created }
  sellItem = nil,     -- legacy AH: the item last put in the sell slot { id, name }
  mailStage = nil,    -- mail to an alt waiting for MAIL_SEND_SUCCESS: { key, items = { {id, n} } }
  mailQueue = {},     -- inbox money takes waiting for their money: { money, invoice = ... } or { money, sender = ... }
  mailTakes = {},     -- inbox items taken and not landed yet, oldest first (Bags.AddTake): { id, n, key, at, ahReturn, buyCost, alt }
  recipient = nil, cod = nil, sendMoney = nil,
  tradePartner = nil, tradeSnap = nil, tradeDoneAt = nil,
  craftAt = nil,
  craftSure = nil,    -- that cast is known to be a recipe, so its item may land late (Bags.LateCraft)
  craftMakes = nil,   -- the item that recipe makes, when the client says
  craftGot = nil,     -- when that cast's item landed
  openedAt = nil, openedID = nil, -- the last item opened from the bags
  openedNoted = nil,  -- its line in CofferDB.picks is written
  openedSeen = nil,   -- its loot window has come
  craft = nil,        -- the craft under way: its materials so far (Craft.New), from the cast on
  craftMade = nil,    -- products tallied before their materials showed: { { id, n } } (Bags.CraftUse)
  broke = nil,        -- the item last disenchanted, prospected or milled: { at, id, win, closedAt } (Bags.Breaking)
  craftShares = nil,  -- during one bag update: each product's share of a craft that made several (Bags.Update)
  settleUntil = nil,  -- loading screen: bag reads never lower the bags as last seen till then (Bags.Settle)
  bagsRead = nil,     -- the last carried read's { slots, units }, for the probe (Bags.Settle)
  bankMoves = nil,    -- the bank is open: half moves waiting for their other side (Bags.AtBank)
  session = nil, charKey = nil, realm = nil, ticker = nil,
}
E.state = state
ns.state = state

-- A value the client may hand back as a secret: nil instead.
local function plain(v)
  local secret = E.api.issecretvalue
  if v == nil or type(secret) ~= "function" then return v end
  local ok, yes = pcall(secret, v)
  if ok and not yes then return v end
  return nil
end
E.plain = plain

local function plainAll(ok, ...)
  if not ok then return nil end
  local n = select("#", ...)
  local t = { ... }
  for i = 1, n do t[i] = plain(t[i]) end
  return unpack(t, 1, n)
end

-- Call one WoW API function; nil when it is missing or errors, secrets as nil.
local function ask(fn, ...)
  if type(fn) ~= "function" then return nil end
  return plainAll(pcall(fn, ...))
end
E.ask = ask

local function now() return tonumber(ask(E.api.GetTime)) or 0 end
local function epoch() return tonumber(ask(E.api.time)) or 0 end
E.now = now

local function db() return E.api.CofferDB end
E.db = db
local function charData()
  local d = db()
  return d and state.charKey and d.chars[state.charKey]
end

E.charData = charData

local function say(msg)
  local f = E.api.DEFAULT_CHAT_FRAME
  if f then f:AddMessage(msg) else print(msg) end
end
E.Say = say

-- Print a probe line and keep it in CofferDB.probe (newest last, capped) for reading after logout.
-- quiet: keep it without printing (a line for every pickup would flood the chat). After
-- /coffer probe quiet (CofferDB.probeQuiet) no line is printed.
local function probe(text, quiet)
  if not state.probe then return end
  local d = db()
  if not quiet and not (d and d.probeQuiet) then say(PREFIX .. " " .. text) end
  if d then
    d.probe = d.probe or {}
    d.probe[#d.probe + 1] = (ask(E.api.date, "%m/%d %H:%M:%S ") or "") .. text
    while #d.probe > PROBE_CAP do table.remove(d.probe, 1) end
  end
end

E.probe = probe

-- The probe has come on (switched on, or back on at a login or reload): say so once, and save which
-- character and client the lines after it come from. back: at a login or reload, where a quiet probe
-- says nothing.
local function probeOn(back)
  local d = db()
  if not (d and d.probeQuiet) then
    say(L("Coffer probe: on"))
  elseif not back then
    say(L("Coffer probe: on, saved but not shown in chat"))
  end
  local interface = tonumber((select(4, ask(E.api.GetBuildInfo))))
  probe(string.format("on: %s (%s)", state.charKey or "?", ns.Report.Client(interface)), true)
end

-- Current money context.
local CONTEXT_ORDER = { "merchant", "mail", "auction", "trade", "trainer", "taxi", "loot", "transmog", "barber", "reforge", "blackmarket" }
-- WoW: Forever can shut the mailbox with no MAIL_CLOSED (walking from it straight to an
-- auctioneer, say), so a mail visit also ends when the client says the mailbox is not open.
local function endStaleMail()
  if not state.context.mail then return end
  local api = E.api
  local manager, kinds = api.C_PlayerInteractionManager, api.Enum and api.Enum.PlayerInteractionType
  if not (manager and kinds and kinds.MailInfo) then return end
  if ask(manager.IsInteractingWithNpcOfType, kinds.MailInfo) == false then E.Dispatch("MAIL_CLOSED") end
end

-- Which context a money change or a bag increase belongs to. The first that applies wins:
--   1. bankmoney: a warband or guild bank gold call within BANK_MONEY_WINDOW. Given a money change
--      (delta), only of the sign the call expects: a deposit claims a loss, a withdrawal a gain;
--      the other sign goes on down this list;
--   2. quest: the Complete Quest click (GetQuestReward: the money can land before the event) or
--      QUEST_TURNED_IN within QUEST_WINDOW. A loss that is not the quest's own price goes to an
--      open window, a flight or the bank first (a repair right after a turn-in). A gain is the
--      quest's when it is what the quest pays, or when nothing else explains it (gainFrom), and
--      only once for each quest turned in (questOwes);
--   3. what a gain is known to come from (gainFrom): a sale, a mail taken, a trade, then loot, so
--      a lockbox opened at the mailbox keeps its coin; else an open window, in CONTEXT_ORDER;
--   4. a window just closed: taxi (TakeTaxiNode within TAXI_WINDOW, the map shuts before the
--      flight is paid), trade (a finished trade within Bags.TAKE_WINDOW), loot (LOOT_CLOSED within
--      LOOT_AFTER, for autoloot coins);
--   5. none.
-- A loss may then be taken by a spend window the client opened (spendWindow, in buildCtx):
--   token: a WoW Token buy dialog at a known price claims the first loss of exactly that price
--      within TOKEN_ARMED, when the context is none or auction, even with an AH deposit owed; with
--      no price known, any loss within TOKEN_WINDOW, when the context is none or auction and no
--      deposit is owed. Closing the auction house disarms it;
--   craftorder: PlaceNewOrder within ORDER_WINDOW, when the context is none;
--   bankslot: the bank is open and the context is none: a bank slot or tab is all it sells.
-- A gain nothing explains while in a group is a party member's coin share (isCoinShare, UNPAID).
local function openWindow()
  for _, k in ipairs(CONTEXT_ORDER) do
    if state.context[k] then return k end
  end
end

-- A quest is being turned in: the click (turned false) or its event (true), and the copper it pays
-- when the client says. The event belongs to the oldest click still waiting for one.
function E.TurnIn(turned, gold)
  local t, live, entry = now(), {}, nil
  for _, q in ipairs(state.turnIns) do
    if t - q.at <= QUEST_WINDOW then
      live[#live + 1] = q
      if turned and not entry and not q.turned then entry = q end
    end
  end
  if not entry then
    entry = {}
    live[#live + 1] = entry
  end
  entry.at, entry.turned, entry.gold = t, turned, gold or entry.gold
  state.turnIns = live
end

-- The quests just turned in that this gain pays, or nil: the one that pays exactly this, or all that
-- still owe when they add up to it. Else the oldest the client named no amount for. Else, when nothing
-- explains the gain (known), it is taken for a quest's but pays none, so the real reward still counts: {}.
local function questOwes(delta, known)
  local owing, sum, unnamed = {}, 0, nil
  for _, q in ipairs(state.turnIns) do
    if not q.paid and now() - q.at <= QUEST_WINDOW then
      if q.gold == delta then return { q } end
      owing[#owing + 1] = q
      sum = sum + (q.gold or 0)
      if not q.gold then unnamed = unnamed or q end
    end
  end
  if #owing == 0 then return nil end
  if sum == delta and not unnamed then return owing end
  if unnamed then return { unnamed } end
  return not known and {} or nil
end

-- The queued mail takes this money pays for, as their first and last place in the queue: the one mail
-- that held exactly this much, else the neighbours that add up to it (Open All can be answered with
-- one change for several mails). A take whose money could not be read is the last resort. Nil when no
-- mail explains the money.
local function findMails(delta)
  local q = state.mailQueue
  for i, m in ipairs(q) do
    if m.money == delta then return i, i end
  end
  for i = 1, #q do
    local sum = 0
    for j = i, #q do
      sum = sum + q[j].money
      if sum == delta then return i, j end
      if sum > delta then break end
    end
  end
  for i, m in ipairs(q) do
    if m.money == 0 then return i, i end
  end
end

-- Where a gain is known to come from, whatever else is open: a sale waiting for its money, a mail
-- taken, a finished trade, or a loot window that is open or just closed. Nil when none of them.
local function gainFrom(delta)
  local t, open = now(), state.context
  if open.merchant and #state.sold > 0 then return "merchant" end
  if open.mail and findMails(delta) then return "mail" end
  if open.trade and state.tradeSnap then return "trade" end
  if state.tradeDoneAt and t - state.tradeDoneAt <= ns.Bags.TAKE_WINDOW then return "trade" end
  local closed = state.lootClosedAt and t - state.lootClosedAt <= LOOT_AFTER
  if state.lootOrigin and (open.loot or closed) then return "loot" end
end

-- Returns the kind, and for a quest's gold the turn-ins it pays (questOwes; can be none).
local function contextKind(delta)
  endStaleMail()
  local t = now()
  local bank = state.bankMoney
  if bank and t - bank.at <= BANK_MONEY_WINDOW and (delta == nil or delta * bank.sign > 0) then
    return "bankmoney"
  end
  local open = openWindow()
  if delta and delta > 0 then
    local known = gainFrom(delta)
    local owes = questOwes(delta, known)
    if owes then return "quest", owes end
    if known then return known end
  elseif state.questAt and t - state.questAt <= QUEST_WINDOW then
    local flight = state.taxiAt and t - state.taxiAt <= TAXI_WINDOW
    local elsewhere = (open and open ~= "loot") or flight or state.context.bank
    if not (elsewhere and delta and delta < 0 and state.questCost ~= -delta) then return "quest" end
  end
  if open then return open end
  if state.taxiAt and t - state.taxiAt <= TAXI_WINDOW then return "taxi" end
  if state.tradeDoneAt and t - state.tradeDoneAt <= ns.Bags.TAKE_WINDOW then return "trade" end
  if state.lootClosedAt and t - state.lootClosedAt <= LOOT_AFTER then return "loot" end
  return "none"
end
ns.ContextKind = contextKind
E.contextKind = contextKind

-- A loot window entry still waiting for its bag update (stale ones are dropped).
function E.lootWaiting()
  local t, waiting = now(), false
  for id, p in pairs(state.pendingLoot) do
    local open = p.broke and p.broke == ns.Bags.Breaking(t) -- what came out of an item waits in its window
    if open or t - p.at <= ns.Bags.LOOT_WINDOW then waiting = true else state.pendingLoot[id] = nil end
  end
  return waiting
end

local function guidKind(guid)
  if type(guid) ~= "string" then return nil end
  return guid:match("^(%a+)%-")
end

-- itemID, classID, subClassID from a link or id.
local function itemInfo(item)
  if item == nil then return nil end
  local api = E.api
  local fn = (api.C_Item and api.C_Item.GetItemInfoInstant) or api.GetItemInfoInstant
  local id, _, _, _, _, classID, subClassID = ask(fn, item)
  return id, classID, subClassID
end

-- GetItemInfo's returns (C_Item first): name, link, quality, ..., sellPrice (11th).
local function fullInfo(id)
  local api = E.api
  return ask((api.C_Item and api.C_Item.GetItemInfo) or api.GetItemInfo, id)
end

E.itemInfo, E.fullInfo = itemInfo, fullInfo

-- The client's name for the WoW Token item, kept once known. GetItemInfo knows it only after the
-- item's data is loaded, so ask for it up front (login, mailbox) and again when it is needed.
function E.requestToken()
  local ci = E.api.C_Item
  if ci then ask(ci.RequestLoadItemDataByID, AUCTIONABLE_TOKEN_ITEM_ID) end
end
function E.tokenName()
  if not state.tokenName then
    local name = fullInfo(AUCTIONABLE_TOKEN_ITEM_ID)
    if type(name) == "string" then state.tokenName = name end
  end
  return state.tokenName
end

-- Whether a WoW Token purchase takes this loss (the token is bought at the auction house's token
-- tab, so nothing else must be open). The buy dialog gives the player time to Accept at its
-- guaranteed price, so a known price waits for exactly that loss; with no price, a short window.
local function tokenClaims(kind, t, delta)
  local buy = state.tokenBuy
  if not buy or (kind ~= "none" and kind ~= "auction") then return false end
  if buy.price then return delta == -buy.price and t - buy.at <= TOKEN_ARMED end
  return t - buy.at <= TOKEN_WINDOW and not E.depositOwed()
end

-- Spending inside a window opened by the client (a token purchase, a placed crafting order). An
-- open window decides first: the order window only counts with nothing open.
local function spendWindow(kind, t, delta)
  if tokenClaims(kind, t, delta) then return "token" end
  if kind == "none" and state.orderAt and t - state.orderAt <= ORDER_WINDOW then return "craftorder" end
  if kind == "none" and state.context.bank then return "bankslot" end
end

function E.guess(id)
  local _, class, sub = itemInfo(id)
  local _, _, quality = fullInfo(id)
  return ns.Origin.Guess(class, sub, quality, id)
end

local function spellName(spellID)
  local api = E.api
  if api.C_Spell and api.C_Spell.GetSpellName then return ask(api.C_Spell.GetSpellName, spellID) end
  return (ask(api.GetSpellInfo, spellID))
end

-- The ticker: counts time, but only up to 5 minutes after the last activity.
local function tick()
  if state.session then
    ns.Sessions.Tick(state.session, epoch(), ask(E.api.UnitIsAFK, "player") == true)
    if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then ns.UI.Refresh() end
  end
  if ns.Comm then ns.Comm.Tick() end
  E.NameMobs()
end
E.Tick = tick

-- The player did something (money, loot, own cast): counts time and restarts the idle clock.
local function activity()
  if state.session then
    ns.Sessions.Touch(state.session, epoch(), ask(E.api.UnitIsAFK, "player") == true)
  end
end
E.Activity = activity

local function isAlt(name)
  local d = db()
  return d ~= nil and ns.Alts.Is(d, name, state.realm)
end

E.isAlt = isAlt

local function pack(...) return { n = select("#", ...), ... } end

-- Every (guid, quantity) pair a loot slot's sources give; secret values are nil holes.
local function lootSources(slot)
  return pack(ask(E.api.GetLootSourceInfo, slot))
end

local NAME_UNITS = { "target", "mouseover", "softinteract" }
local CAST_UNITS = { "target", "mouseover", "softenemy", "softinteract" } -- what a cast can have been on

-- A creature's name: from the target, mouseover or soft-interact unit when it is that very creature,
-- else the last name seen for its kind.
local function mobName(guid, npc)
  for _, unit in ipairs(NAME_UNITS) do
    if ask(E.api.UnitGUID, unit) == guid then
      local name = ask(E.api.UnitName, unit)
      if type(name) == "string" and name ~= "" then return name end
    end
  end
  return state.mobNames[npc]
end

-- Whether the creatures these loot slots come from are alive: false when one is known to be dead (several corpses
-- at once, whatever else is among them), else true when one is alive, nil when nothing says.
local function sourceLives(sources)
  local lives
  for _, src in ipairs(sources) do
    for i = 1, src.n, 2 do
      if guidKind(src[i]) == "Creature" then
        for _, unit in ipairs(NAME_UNITS) do
          if ask(E.api.UnitGUID, unit) == src[i] then
            local dead = ask(E.api.UnitIsDead, unit)
            if dead == true then return false end
            if dead == false then lives = true end
          end
        end
      end
    end
  end
  return lives
end

-- The units a cast can have been on (a macro's mouseover too), as a set of GUIDs, or nil when none can be read.
local function castOn()
  local on
  for _, unit in ipairs(CAST_UNITS) do
    local guid = ask(E.api.UnitGUID, unit)
    if type(guid) == "string" then
      on = on or {}
      on[guid] = true
    end
  end
  return on
end

-- Is the window that just opened a pickpocket? guid and lives are its source's, opening: an Opening cast just
-- opened it. The player just cast Pick Pocket, on this mob as far as can be told, and that cast has had no window
-- yet; or the player is a rogue and the mob is still alive. A corpse never is.
local function pocketed(guid, lives, opening)
  local kind = guidKind(guid)
  if lives == false or not (kind == "Creature" or kind == nil) then return false end
  local p = state.lastPick
  if p and p.id == PICK_POCKET and not p.claimed and now() - p.at <= PICK_WINDOW
    and (kind == nil or not p.on or p.on[guid]) then
    p.claimed = true
    return true
  end
  local char = charData()
  return lives == true and not opening and char ~= nil and char.class == "ROGUE"
end

-- Keeps why a pickpocket, a lockbox or a window close to one was filed as it was (CofferDB.picks), so a saved
-- file can show a wrong guess. IDs, times and Coffer's own words only, never a name.
local function note(line)
  local d = db()
  if not (d and d.picks) then return end
  local c, p = state.lastCast, state.lastPick
  line.t = epoch()
  line.cast = c and c.id
  if p then line.pick, line.age = p.id, math.floor((now() - p.at) * 10 + 0.5) / 10 end
  d.picks[#d.picks + 1] = line
  while #d.picks > NOTES do table.remove(d.picks, 1) end
end

-- A lockbox whose loot reached the bags with no window seen: one line per box.
function E.NoteBox(o)
  if state.openedNoted then return end
  state.openedNoted = true
  note({ k = "bags", box = state.openedID, o = o })
end

-- Counts a mob corpse the first time it is looted this session; past CORPSES the oldest is forgotten.
local function noteCorpse(d, guid, npc)
  local c = state.corpses
  if c.seen[guid] then return end
  c.seen[guid] = {}
  c.order[#c.order + 1] = guid
  if #c.order > CORPSES then c.seen[table.remove(c.order, 1)] = nil end
  ns.Drops.Corpse(d, npc, mobName(guid, npc))
end

-- The zone a loot window opened in, read once per window.
function E.windowZone(win)
  if not win.z then win.z = E.Zone() end
  return win.z
end

-- Records one mob loot slot (itemID nil for coin) in the drop record: each creature source is one
-- corpse, once, and its item once. win holds the window's place (read once, only when an item is written) and each item's mob.
-- Returns the npc id every source of the item in this window shares, false when they differ, nil
-- when no source is a creature.
local function recordDrop(win, itemID, src)
  local d = db()
  if not d or not d.mobs then return nil end
  local m = itemID and win.m[itemID]
  for i = 1, src.n, 2 do
    local guid = src[i]
    local npc = type(guid) == "string" and ns.Drops.NpcOf(guid) or nil
    if npc then
      noteCorpse(d, guid, npc)
      if itemID then
        local seen = state.corpses.seen[guid]
        if seen and not seen[itemID] then
          seen[itemID] = true
          if not win.place then
            win.place = ns.Drops.Place(E.windowZone(win), ask(E.api.GetSubZoneText) or "")
          end
          ns.Drops.Item(d, itemID, npc, tonumber(src[i + 1]) or 1, win.place, epoch())
        end
        if m == nil then m = npc elseif m ~= npc then m = false end
      end
    end
  end
  if itemID then win.m[itemID] = m end
  return m
end

-- The probe's note on a slot's first creature source: " npc=<id or none> <name or ?>".
local function lootMobText(src)
  for i = 1, src.n, 2 do
    local npc = type(src[i]) == "string" and ns.Drops.NpcOf(src[i]) or nil
    if npc then return string.format("npc=%d %s", npc, mobName(src[i], npc) or "?") end
  end
  return "npc=none ?"
end

-- One loot window, handled once however many of LOOT_READY / LOOT_OPENED arrive. Each item slot
-- becomes a pending loot entry for the bag diff; the first slot's origin credits looted coins.
local function handleLoot()
  if state.lootOpen then return end
  local api = E.api
  local n = tonumber(ask(api.GetNumLootItems)) or 0
  state.lootOpen = n > 0 -- nothing to read yet on LOOT_READY: LOOT_OPENED tries again
  state.context.loot = true
  state.lootOrigin, state.lootEst = nil, nil
  activity()
  local fishing = ask(api.IsFishingLoot) == true
  local spell, age
  if state.lastSpell then spell, age = state.lastSpell.kind, now() - state.lastSpell.at end
  local cast = state.lastCast and string.format("cast=%d %s", state.lastCast.id, state.lastCast.name or "?")
    or "cast=none"

  local sources = {}
  for slot = 1, n do sources[slot] = lootSources(slot) end
  local first = n > 0 and sources[1][1] or nil
  local firstKind = guidKind(first)
  local lives = sourceLives(sources)
  local box = firstKind == "Item" and api.C_Item and ask(api.C_Item.GetItemIDByGUID, first) or nil
  -- An item just broken down (disenchanted, say) has one window too, unless a box was opened since.
  local ofItem = n > 0 and not fishing and (firstKind == "Item" or firstKind == nil)
  local b, broke = state.broke, nil
  if b and ofItem and not b.win and now() - b.at <= OPEN_WINDOW and not (state.openedAt and state.openedAt >= b.at) then
    b.win, b.id, broke = true, box, b
  elseif b and n > 0 and b.win and not b.closedAt then
    b.closedAt = now() -- another window: that one is gone, whether or not its closing was heard
  end
  -- An opened box has one window.
  if not broke and n > 0 and (firstKind == "Item" or firstKind == nil) and state.openedAt and not state.openedSeen
    and now() - state.openedAt <= OPEN_WINDOW then
    box = box or state.openedID
    state.openedSeen = true
  end
  -- One answer for the whole window: its coin takes the first slot's origin.
  local fresh = spell and age <= ns.Origin.SPELL_WINDOW and spell or nil
  local gathered = fresh and fresh ~= "open" and fresh ~= "lock"
  local pocket = n > 0 and not fishing and not gathered and pocketed(first, lives, fresh == "open")

  local win = { m = {} }
  for slot = 1, n do
    local link = ask(api.GetLootSlotLink, slot)
    local _, _, qty, r4, r5 = ask(api.GetLootSlotInfo, slot)
    -- Retail: icon, name, qty, currencyID, quality; older: icon, name, qty, quality, locked.
    local quality = (type(r4) == "number" and r4) or (type(r5) == "number" and r5) or nil
    local src = sources[slot]
    local guid = src[1]
    local kind = guidKind(guid)
    local itemID, class, sub = itemInfo(link)
    local origin, est = ns.Origin.FromLoot({
      guidKind = kind, spell = spell, spellAge = age, isFishing = fishing,
      broke = broke ~= nil, pocket = pocket, opened = box,
      itemClass = class, itemSubClass = sub, quality = quality, itemID = itemID,
    })
    if not state.lootOrigin then state.lootOrigin, state.lootEst = origin, est or nil end
    local m
    if origin == "mob" and not est and not sourceLives({ src }) then m = recordDrop(win, itemID, src) end
    if itemID then
      local p = { o = origin, est = est, at = now(), m = m, broke = broke }
      if ns.Farm.For(origin) and not est then p.z = E.windowZone(win) end
      state.pendingLoot[itemID] = p
      -- A guessed origin is not worth remembering: a late pickup is guessed the same way.
      if not est and not broke and type(guid) == "string" then
        ns.Bags.Remember(itemID, guid, win, math.max(1, tonumber(qty) or 1), p)
      end
    end
    probe(string.format("loot slot %d: guid=%s spell=%s age=%s fishing=%s -> %s%s  %s %s %s",
      slot, tostring(kind or "unreadable"), tostring(spell or "none"),
      age and string.format("%.1fs", age) or "n/a", tostring(fishing),
      origin, est and " (est)" or "", link or "(coin)", cast, state.probe and lootMobText(src) or ""))
  end
  if n == 0 then
    probe("loot window: no slots readable")
    return
  end
  local boxed = state.lootOrigin == "lockbox" and firstKind ~= "GameObject" and box or nil
  if boxed then state.openedNoted = true end
  if boxed or lives or (state.lastPick and now() - state.lastPick.at <= NOTE_WINDOW) then
    note({ k = firstKind, box = boxed, live = lives, n = n, o = state.lootOrigin, est = state.lootEst })
  end
end

-- Merchant sales the money covers: from the front until their prices reach delta (at least one),
-- so a junk seller's burst of sales is credited per PLAYER_MONEY.
-- Purchases waiting for the money they take (vendor items, trainer skills): one per loss, oldest
-- first; one older than QUEUE_AGE took no money (bought with something else, or refused).
local QUEUE_AGE = 5
function E.queue(q, entry)
  entry.at = now()
  q[#q + 1] = entry
end

-- Vendor purchases a loss paid for. The client can read two charges as one money change, and a
-- pickup put back (or a refused buy) charges nothing, so the loss takes the earliest run of
-- queued clicks whose charges add up to it (each between its lo and hi: a bulk buy can come in
-- under the listed price, Hooks.lua captureBuy), and clicks before that run are dropped. Returns
-- (purchase, parts): one item as { id, n }, or several as parts { { id, n, paid } } in order. No
-- run adds up: the oldest click as before, its count from its unit cost.
local function vendorPaid(loss)
  local live = {}
  for _, e in ipairs(state.vendorBuys) do
    if now() - e.at <= QUEUE_AGE then live[#live + 1] = e end
  end
  for i = 1, #live do
    local lo, hi = 0, 0
    for j = i, #live do
      lo, hi = lo + live[j].lo, hi + live[j].hi
      if loss >= lo and loss <= hi then
        local parts, byID = {}, {}
        for k = i, j do
          local e = live[k]
          local key = e.back or e.id -- a buyback stays apart from a purchase of the same item
          local p = byID[key]
          if not p then
            p = { id = e.id, n = 0, lo = 0, hi = 0, back = e.back }
            byID[key], parts[#parts + 1] = p, p
          end
          p.n, p.lo, p.hi = p.n + e.n, p.lo + e.lo, p.hi + e.hi
        end
        -- Each item at its listed price, less the discount the charge shows, taken first from the
        -- items with the most room for it (the bulk buys).
        local over, order = hi - loss, {}
        for k, p in ipairs(parts) do order[k] = p end
        table.sort(order, function(a, b) return a.hi - a.lo > b.hi - b.lo end)
        for _, p in ipairs(order) do
          local take = math.min(over, p.hi - p.lo)
          p.paid, over = p.hi - take, over - take
        end
        state.vendorBuys = { unpack(live, j + 1) }
        probe(string.format("vendor charge %d (listed %d): %d clicks, %d items, %d clicks dropped", loss, hi,
          j - i + 1, #parts, i - 1))
        if #parts == 1 then return { id = parts[1].id, n = parts[1].n, back = parts[1].back } end
        return nil, parts
      end
      if lo > loss then break end
    end
  end
  local e = table.remove(live, 1)
  state.vendorBuys = live
  if not e then return nil end
  probe(string.format("vendor charge %d: no clicks add up, item %d", loss, e.id))
  return { id = e.id, cost = e.cost }
end

-- Buybacks. The merchant keeps the last LOTS sales; buying one back undoes it, as if never sold.
local LOTS = 12

-- Remember what a money change sold (lots: Money.Attribute's, evs: the log entries, in order).
local function keepLots(lots, evs)
  for _, lot in ipairs(lots) do
    lot.evs = { unpack(evs, lot.first, lot.first + #lot.recs - 1) }
    table.insert(state.vendorLots, lot)
    if #state.vendorLots > LOTS then table.remove(state.vendorLots, 1) end
  end
end

-- The sale a buyback of n itemID for price is of: the newest that sold for that, else the newest.
-- One already clicked is only picked when no other fits (the first click was refused).
function E.lotFor(itemID, n, price)
  local best, score
  for i = #state.vendorLots, 1, -1 do
    local lot = state.vendorLots[i]
    if lot.id == itemID and lot.n == n then
      local clicked = false
      for _, b in ipairs(state.backs) do
        if b.lot == lot and now() - b.at <= QUEUE_AGE then clicked = true end
      end
      local s = (clicked and 0 or 2) + (lot.d == price and 1 or 0)
      if not score or s > score then best, score = lot, s end
    end
  end
  return best
end

-- A sale moved to another activity in the Log since (Log.Fix) comes back as that. A cost keeps its own.
local function labelled(e, ev)
  if e.mp then e.mc, e.mp = nil, nil end -- its craft is over: the cost is unknown
  if ev.fx and ev.o then
    e.o, e.est, e.fx = ev.o, ev.est, { o = ev.fx.o, est = ev.fx.est }
  elseif e.fx and not ev.fx then
    e.o, e.est, e.fx = e.fx.o, e.fx.est, nil
  end
  return e
end

-- The money for a buyback moved: its sale leaves the log and the totals, and the item's entries are
-- back in the tally. Returns the copper the sale had brought in, or nil when it can't be undone.
local function undoSale(back)
  local lot, d, char = back and back.lot, db(), charData()
  if not lot or lot.undone or not ns.Log.Unsell(d, lot.evs, lot.recs) then return nil end
  lot.undone = true
  for i = #state.vendorLots, 1, -1 do
    if state.vendorLots[i] == lot then table.remove(state.vendorLots, i) end
  end
  for i, e in ipairs(lot.entries) do ns.Tally.Add(char, lot.id, labelled(e, lot.evs[i])) end
  probe(string.format("bought back: item %d x%d, its sale for %d undone", lot.id, lot.n, lot.d))
  return lot.d
end

-- Takes the buybacks out of a loss at the merchant: what is left of it was spent.
local function boughtBack(ctx, delta)
  if ctx.vendorBuy then return delta + (undoSale(ctx.vendorBuy.back) or 0) end
  local left = {}
  for _, p in ipairs(ctx.vendorParts or {}) do
    local d = undoSale(p.back)
    if d then delta = delta + d else left[#left + 1] = p end
  end
  if ctx.vendorParts then ctx.vendorParts = left end
  return delta
end

-- Is this skill already bought: waiting for its money, or paid for moments ago?
function E.trainerPending(name)
  local paid = state.trainerPaid[name]
  if paid and now() - paid <= QUEUE_AGE then return true end
  for _, e in ipairs(state.trainerBuys) do
    if e.name == name and now() - e.at <= QUEUE_AGE then return true end
  end
  return false
end

-- Trainer skills a loss paid for. The client can read several purchases as one money change, so
-- the loss takes the earliest run of queued skills whose costs add up to it; skills before that run
-- were refused and are dropped. Returns (name, parts): one skill's name, or several as parts
-- { { name, paid } } in order. No run adds up (or a cost is unknown): the oldest skill as before.
local function trainerPaid(loss)
  local live = {}
  for _, e in ipairs(state.trainerBuys) do
    if now() - e.at <= QUEUE_AGE then live[#live + 1] = e end
  end
  for i = 1, #live do
    local sum = 0
    for j = i, #live do
      if not live[j].cost then break end
      sum = sum + live[j].cost
      if sum == loss then
        local parts = {}
        for k = i, j do
          parts[#parts + 1] = { name = live[k].name, paid = live[k].cost }
          state.trainerPaid[live[k].name] = now()
        end
        state.trainerBuys = { unpack(live, j + 1) }
        probe(string.format("trainer charge %d: %d skills, %d clicks dropped", loss, #parts, i - 1))
        if #parts == 1 then return parts[1].name end
        return nil, parts
      end
      if sum > loss then break end
    end
  end
  local e = table.remove(live, 1)
  state.trainerBuys = live
  if not e then return nil end
  state.trainerPaid[e.name] = now()
  probe(string.format("trainer charge %d: no skills add up, %s", loss, e.name))
  return e.name
end

-- What repairing everything costs at the open merchant, or nil (nothing to repair, or unknown).
function E.repairBill()
  local cost = tonumber(plain(ask(E.api.GetRepairAllCost)))
  return cost and cost > 0 and cost or nil
end

-- The queued sales a gain at the merchant paid for, and the repair bill it also paid (nil when none).
-- Sales are paid in the order they were made, but a repair asked for right after them can be charged in
-- the same money change as some, which then reads as their price less the bill (a loss when the bill is
-- more). So: the first sales that add up to the change; else, with a repair waiting, the first that
-- add up to the change and its bill; else a later run that adds up, the sales before it being
-- refused or paid inside a repair of unknown cost. None adds up: sales are taken until they cover a
-- gain, as before; for a loss, nil.
local function takeSold(delta)
  local q = state.sold
  local function run(first, total)
    local sum = 0
    for last = first, #q do
      local price = q[last][3] or 0
      if price <= 0 then return nil end
      sum = sum + price
      if sum == total then return last end
      if sum > total then return nil end
    end
  end
  local function take(first, last)
    local out = { unpack(q, first, last) }
    state.sold = { unpack(q, last + 1) }
    return out
  end
  local last = delta > 0 and run(1, delta)
  if last then return take(1, last) end
  local bill = state.repair and state.repair.bill
  last = bill and delta + bill > 0 and run(1, delta + bill)
  if last then
    probe(string.format("repair of %d and %d sales in one change of %+d", bill, last, delta))
    return take(1, last), bill
  end
  if delta < 0 then return nil end
  for first = 2, #q do
    last = run(first, delta)
    if last then
      probe(string.format("sales: %d skipped, no money of their own", first - 1))
      return take(first, last)
    end
  end
  local sum = 0
  for i, line in ipairs(q) do
    sum = sum + (line[3] or 0)
    if sum >= delta or i == #q then return take(1, i) end
  end
  return {}
end

-- Takes the mails this money pays for (findMails) out of the queue. Nil when no mail explains the
-- money; the queue is then left alone, so a take whose money never came cannot claim another mail's.
local function takeMails(delta)
  local first, last = findMails(delta)
  if not first then return nil end
  local out = {}
  for _ = first, last do out[#out + 1] = table.remove(state.mailQueue, first) end
  return out
end

-- A party member looting a corpse pays everyone their share with no loot window here. So, in a
-- group, income that nothing open explains is looted coin. The guild bank is the one other source.
local UNPAID = { none = true, mail = true, auction = true, trainer = true, taxi = true,
  transmog = true, barber = true, reforge = true, blackmarket = true }
local function isCoinShare(kind)
  local api = E.api
  if not UNPAID[kind] or ask(api.IsInGroup) ~= true then return false end
  local manager, kinds = api.C_PlayerInteractionManager, api.Enum and api.Enum.PlayerInteractionType
  return not (manager and kinds and kinds.GuildBanker
    and ask(manager.IsInteractingWithNpcOfType, kinds.GuildBanker) == true)
end

local ZONE = 3 -- the game's map type for a zone; a continent and the world are smaller numbers

-- The saved name of instance id (db.instances, kept from the game while inside it), or nil.
function E.InstanceName(id)
  local d = db()
  local name = d and type(d.instances) == "table" and d.instances[tonumber(id)]
  if type(name) == "string" and name ~= "" then return name end
  return nil
end

-- The instance the player is in, as a zone: minus the game's instance number, so it never meets a
-- map number; its name is kept in db.instances so the board names it later. Then, for the probe,
-- the instance's type and number. Nil outside an instance or where the game won't say which.
local function instanceZone()
  local api = E.api
  if not ask(api.IsInInstance) then return nil end
  local name, kind, _, _, _, _, _, id = ask(api.GetInstanceInfo)
  id = tonumber(id)
  if not id or id <= 0 then return nil end
  local d = db()
  if type(d) == "table" and type(name) == "string" and name ~= "" then
    d.instances = type(d.instances) == "table" and d.instances or {}
    d.instances[id] = name
  end
  return -id, "instance " .. tostring(kind or "?") .. " " .. id
end

-- The map the game finds at the player's spot on map id, or nil.
local function spotMap(cmap, id)
  local pos = ask(cmap.GetPlayerMapPosition, id, "player")
  if type(pos) ~= "table" then return nil end
  local x, y = tonumber(plain(pos.x)), tonumber(plain(pos.y))
  if not (x and y) then return nil end
  local info = ask(cmap.GetMapInfoAtPosition, id, x, y)
  local found = type(info) == "table" and tonumber(plain(info.mapID))
  if found and found ~= id then return found end
  return nil
end

-- The zone the player is in, as the board counts zones. Inside an instance, the instance
-- (instanceZone), whatever map the game gives: Forever's game gives none in a dungeon and a whole
-- continent in its tunnel, and a client mapping some floors and not others would split it. Else
-- the map (Farm.ZoneOf), 0 with none; where that is a continent or bigger (a tunnel the game
-- doesn't map), the zone at the player's spot on it, or the continent where the spot finds none.
-- Then, for the probe, the map the game gave, its map type, and how the zone was found when not
-- from that map ("instance <type> <number>", "spot <map>"). C_Map is read through ask, and ZoneOf
-- sees only the functions this client has.
function E.Zone()
  local api = E.api
  local cmap = api.C_Map
  local proxy, raw, zone, micro = {}, nil, 0, nil
  if type(cmap) == "table" and type(cmap.GetBestMapForUnit) == "function" then
    for _, name in ipairs({ "GetMapInfo", "GetMapGroupID", "GetMapGroupMembersInfo" }) do
      local fn = cmap[name]
      if type(fn) == "function" then proxy[name] = function(...) return ask(fn, ...) end end
    end
    local types = api.Enum and api.Enum.UIMapType
    micro = type(types) == "table" and tonumber(types.Micro) or nil -- nil: ZoneOf's own, 5
    raw = tonumber((ask(cmap.GetBestMapForUnit, "player")))
    zone = ns.Farm.ZoneOf(raw, proxy, micro)
  end
  local function mapType(id)
    local info = id and id ~= 0 and proxy.GetMapInfo and proxy.GetMapInfo(id)
    return type(info) == "table" and tonumber(info.mapType) or nil
  end
  local inside, how = instanceZone()
  if inside then return inside, raw, mapType(raw), how end
  local zoneType = mapType(zone)
  if zone ~= 0 and zoneType and zoneType < ZONE then
    local id = zone
    for _ = 1, 3 do
      local found = spotMap(cmap, id)
      if not found then break end
      id = found
      if (mapType(id) or ZONE) >= ZONE then break end
    end
    if id ~= zone then zone, how = ns.Farm.ZoneOf(id, proxy, micro), "spot " .. id end
  end
  return zone, raw, mapType(raw), how
end

-- A zone's name for the probe: ? for no zone, else the window's own (UI.ZoneName) where it is
-- loaded, else the instance's saved name or the map's.
local function zoneName(z)
  if not z or z == 0 then return "?" end
  local UI = ns.UI
  if type(UI) == "table" and type(UI.ZoneName) == "function" then return UI.ZoneName(z, nil, "Unknown zone") end
  if z < 0 then return E.InstanceName(-z) or "?" end
  local cmap = E.api.C_Map
  local info = type(cmap) == "table" and ask(cmap.GetMapInfo, z)
  local name = type(info) == "table" and info.name
  return type(name) == "string" and name ~= "" and name or "?"
end

local function whole(v)
  v = tonumber(v)
  return v and tostring(math.floor(v + 0.5)) or nil
end

-- With the probe on, a saved (not printed) line for one tick of the farming clock (Farm.Clock): the
-- activity, the seconds added and why, the zone credited (z; the current one when none) and the
-- map the game gave with its type, then how the zone was found when not from that map (E.Zone).
-- 0 or ? stand in for what the client doesn't give.
function E.ProbeClock(o, added, why, z, twice)
  if not state.probe then return end
  local zone, raw, mapType, how = E.Zone()
  z = tonumber(z) or zone
  probe(string.format("clock: %s +%ss (%s) zone %s %s map %s type %s%s%s", tostring(o or "?"), whole(added) or "0",
    tostring(why or "?"), whole(z) or "0", zoneName(z), whole(raw) or "0", whole(mapType) or "?",
    how and (" " .. how) or "", twice and (" twice " .. whole(twice) .. "s") or ""), true)
end

-- Looted coin of a farming activity carries the zone it was looted in; coin from a chest gets none,
-- which keeps the log small. A guessed origin gets none either: guesses don't count on the board.
local function farmZone(ctx)
  if ns.Farm.For(ctx.lootOrigin) and not ctx.lootEst then ctx.zone = E.Zone() end
  return ctx
end

local function buildCtx(delta)
  local kind, owes = contextKind(delta)
  for _, q in ipairs(owes or {}) do q.paid = true end
  if delta < 0 then kind = spendWindow(kind, now(), delta) or kind end
  local mails = kind == "mail" and delta > 0 and takeMails(delta) or nil
  if delta > 0 and not mails and isCoinShare(kind) then
    return farmZone({ kind = "loot", now = epoch(), session = state.session.id, lootOrigin = "mob", share = true })
  end
  local ctx = {
    kind = kind ~= "none" and kind or nil, now = epoch(), session = state.session.id,
    repair = state.repair, recipient = state.recipient, cod = state.cod,
    sendMoney = state.sendMoney,
    tradePartner = state.tradePartner, lootOrigin = state.lootOrigin, lootEst = state.lootEst,
    bankCh = kind == "bankmoney" and state.bankMoney.ch or nil,
  }
  if kind == "loot" then farmZone(ctx) end
  if kind == "merchant" and (delta > 0 or state.repair) then ctx.sold, ctx.repairPaid = takeSold(delta) end
  if kind == "auction" and delta < 0 then E.ahLoss(ctx, delta) end
  if delta < 0 then
    if kind == "merchant" and not state.repair then ctx.vendorBuy, ctx.vendorParts = vendorPaid(-delta) end
    if kind == "trainer" then ctx.trainerBuy, ctx.trainerParts = trainerPaid(-delta) end
    if kind == "taxi" then ctx.taxiTo = state.taxiTo end
    if kind == "quest" then ctx.questTitle = state.questTitle end
    if kind == "mail" then ctx.codFrom = state.codFrom end
  end
  if mails and #mails > 1 then
    ctx.mails = mails
  elseif mails then
    local m = mails[1]
    ctx.invoice, ctx.sender, ctx.ahRefund, ctx.token, ctx.craft = m.invoice, m.sender, m.ahRefund, m.token, m.craft
  end
  return ctx
end

-- A loss with the AH open: a purchase under way whose total is exactly the loss, else a deposit
-- when one is owed, else the purchase under way, else a purchase of nothing known.
-- A charge this close to a purchase's quote (a tenth of it) is the purchase, even with a deposit
-- owed: a commodity's price can move between the quote and the buy.
local function nearQuote(total, loss)
  return total ~= nil and math.abs(total - loss) <= math.max(1, math.floor(total / 10))
end
function E.ahLoss(ctx, delta)
  local b = state.ahBuy
  if b and now() - b.at > E.BUY_WINDOW then b = nil end
  local buy = b and { id = b.id, n = b.n, arrived = b.arrived }
  if b and (b.total == -delta or nearQuote(b.total, -delta)) then
    ctx.ahAction, ctx.buy = "buy", buy
  elseif E.depositOwed() then
    ctx.ahAction, ctx.depositItem = "post", E.nextDepositItem()
  elseif b then
    ctx.ahAction, ctx.buy = "buy", buy
  end
end

-- AH deposits owed: by a created post, or by a pending one (the charge can come before the answer).
-- A post owes one deposit per auction it puts up (p.owed); p.charged counts those charged so far.
local function unchargedPending()
  for _, p in ipairs(state.pendingPosts) do
    if (p.charged or 0) < (p.owed or 1) then return p end
  end
end
-- Legacy AH (Classic Era, TBC Anniversary): list the post's stacks up to n as they are seen.
function E.legacyList(lp, n)
  local char = charData()
  n = math.min(n, lp.total)
  while lp.listed < n do
    if lp.id and char then ns.Tally.List(char, lp.id, lp.name, lp.stackSize, lp.price) end
    lp.listed = lp.listed + 1
  end
end
local function legacyOwed()
  local lp = state.legacyPost
  return lp ~= nil and lp.charged < lp.total and now() - lp.at <= LEGACY_POST_WINDOW
end
function E.depositOwed() return state.posts > 0 or unchargedPending() ~= nil or legacyOwed() end
-- The item the next deposit is charged for, without charging it (nil when unknown or none owed).
function E.nextDepositItem()
  if state.posts > 0 then return state.postIDs[1] or nil end
  local p = unchargedPending()
  if p then return p.id end
  if legacyOwed() then return state.legacyPost.id end
end
function E.chargeDeposit()
  if state.posts > 0 then
    state.posts = state.posts - 1
    table.remove(state.postIDs, 1)
    return true
  end
  local p = unchargedPending()
  if p then p.charged = (p.charged or 0) + 1 return true end
  if legacyOwed() then
    local lp = state.legacyPost
    lp.charged, lp.at = lp.charged + 1, now()
    E.legacyList(lp, lp.charged)
    return true
  end
  return false
end

-- PLAYER_MONEY: one Attribute per change; records sum to the change (Money guarantees it).
local function onMoney()
  local money = tonumber(ask(E.api.GetMoney))
  local d, char = db(), charData()
  if not (money and d and char and state.session) then return end
  if char.lastMoney == nil then char.lastMoney = money return end
  local delta = money - char.lastMoney
  if delta ~= 0 then
    local ctx = buildCtx(delta)
    probe(string.format("money %+d copper, context=%s%s%s", delta, ctx.kind or "none",
      ctx.share and " (group share)" or "", ctx.mails and (" (" .. #ctx.mails .. " mails)") or ""))
    local spent = delta < 0 and boughtBack(ctx, delta) or delta
    local records, sales, lots = ns.Money.Attribute(spent, ctx, char, isAlt)
    keepLots(lots, ns.Sessions.Record(d, state.session, records))
    -- Looted coin with a zone is a pickup of its activity: a tick of the farming clock (Farm). Its
    -- gold was credited in Sessions.Record.
    for _, r in ipairs(records) do
      if r.cat == "loot" and r.ch == "coin" and r.z then
        local added, why, twice = ns.Farm.Clock(d, state.charKey, r.o, r.z, r.t)
        if state.probe then E.ProbeClock(r.o, added, why, r.z, twice) end
      end
    end
    ns.Sales.Add(d, state.session, sales)
    if delta < 0 and ctx.kind == "auction" then
      if ctx.ahAction == "post" and E.chargeDeposit() then
        probe(string.format("deposit charged for item %s", tostring(ctx.depositItem)))
      else
        local left = true
        if ctx.ahAction == "buy" then
          state.ahBuy = nil
          -- Units that already arrived (Bags.Pickup, before this money) need no lot.
          local buy, n, total = ctx.buy, ctx.buy.n, -delta
          if n and buy.arrived then
            local rest = n - buy.arrived
            total, n, left = rest > 0 and math.floor(total * rest / buy.n) or 0, rest, rest > 0
          end
          if left then ns.Bags.AddLot(char, buy.id, n, total, epoch()) end
        end
        if left then state.lastSpend = { at = now(), delta = delta } end
      end
    end
    if ctx.kind == "merchant" and (delta < 0 or ctx.repairPaid) then state.repair = false end
    if delta > 0 and ctx.kind == "mail" then
      if ctx.ahRefund then ns.Bags.DropLot(char, delta) end
      for _, m in ipairs(ctx.mails or {}) do
        if m.ahRefund then ns.Bags.DropLot(char, m.money) end
      end
    end
    if delta < 0 and ctx.kind == "taxi" then state.taxiAt, state.taxiTo = nil, nil end
    if delta < 0 and ctx.kind == "token" then state.tokenBuy = nil end
    if delta < 0 and ctx.kind == "craftorder" then state.orderAt = nil end
    -- A bank gold call waits for the change of its own sign (contextKind).
    if ctx.kind == "bankmoney" then state.bankMoney = nil end
    -- One-shots belong to this money change only.
    state.recipient, state.cod, state.sendMoney, state.codFrom = nil, nil, nil, nil
    activity()
  end
  char.lastMoney = money
end
handlers.PLAYER_MONEY = onMoney

-- WoW Token bought with gold: the buy dialog (WowTokenUI's WOW_TOKEN_BUYOUT_AUCTION) shows the
-- guaranteed price and waits for the player's Accept; the gold moves after that. The server's
-- answer (TOKEN_BUY_RESULT) arms nothing.
function handlers.TOKEN_BUY_CONFIRM_REQUIRED()
  local token = E.api.C_WowTokenPublic
  local price = tonumber(token and ask(token.GetGuaranteedPrice))
  state.tokenBuy = { at = now(), price = price and price > 0 and price or nil }
end

-- The realm part of character keys. WoW: Forever's GetRealmName() answers "" (GoldCap notes it in
-- Core/ForeverScan.lua), so fall back to the server number in the player's GUID
-- ("Player-<server>-<id>"), then to "Forever". Every key on this client uses the same answer.
local function nonEmpty(s)
  if type(s) ~= "string" then return nil end
  s = s:gsub("%s+", "")
  return s ~= "" and s or nil
end
-- Does this client name its realm? WoW: Forever does not, and gives surnames where others give realms.
function E.HasRealm() return nonEmpty(ask(E.api.GetNormalizedRealmName)) ~= nil or nonEmpty(ask(E.api.GetRealmName)) ~= nil end

function E.RealmName()
  local api = E.api
  local realm = nonEmpty(ask(api.GetNormalizedRealmName)) or nonEmpty(ask(api.GetRealmName))
  if realm then return realm end
  local guid = ask(api.UnitGUID, "player")
  local server = type(guid) == "string" and guid:match("^Player%-(%d+)%-")
  return server or "Forever"
end

-- Report times: formatted by the game's date function, else the OS.
local function fmt(f, t)
  return ask(E.api.date, f, t) or os.date(f, t)
end
local function clock(t) return fmt("%m-%d %H:%M:%S", t) end
local function stamp(t) return fmt("%Y-%m-%d %H:%M", t) end

-- The text Snag attaches to a Coffer report.
function E.ContextText()
  local api = E.api
  local meta = (api.C_AddOns and api.C_AddOns.GetAddOnMetadata) or api.GetAddOnMetadata
  return ns.Report.Context(db(), {
    version = ask(meta, "Coffer", "Version"),
    interface = tonumber((select(4, ask(api.GetBuildInfo)))),
    probe = state.probe,
    clock = clock,
    now = tonumber(ask(api.time)),
    stamp = stamp,
  })
end

-- Snag's API when this build of Snag has one we can use, else nil.
local function snag()
  local s = E.api.SnagAPI
  if type(s) == "table" and s.API and type(s.ReportProblem) == "function" then return s end
end

-- Hand Snag the context; again at each load and report, as Snag may load after Coffer.
local function registerContext()
  local s = snag()
  if s and type(s.SetContext) == "function" then pcall(s.SetContext, "Coffer", E.ContextText) end
end

-- Open Snag's report box for Coffer; one install line when Snag is missing, old or errors.
function E.ReportProblem()
  local s = snag()
  if s then
    registerContext()
    if pcall(s.ReportProblem, "Coffer") then return end
  end
  say(L("Coffer: to report a problem, install or update Snag. It makes a report to paste at bugs.chrissiena.com."))
end

-- Windows a loading screen always ends; a lost close event must not file later spending there.
local ENDED_BY_LOADING = { "transmog", "barber", "reforge", "blackmarket" }

-- The warband bank's gold, saved one number a day (Wealth.Reading). Clients without the API save
-- nothing; so does a read that gives no number. Entering the world (`entering`: login, reload or a
-- loading screen) the account's data may not have loaded yet, so a 0 read then is not saved.
local function readWarband(d, entering)
  local api = E.api
  if not (api.C_Bank and api.C_Bank.FetchDepositedMoney and api.Enum and api.Enum.BankType
    and api.Enum.BankType.Account ~= nil) then return end
  local copper = tonumber((ask(api.C_Bank.FetchDepositedMoney, api.Enum.BankType.Account)))
  if copper and (copper > 0 or not entering) then ns.Wealth.Reading(d, copper, epoch()) end
end

-- PLAYER_ENTERING_WORLD: who we are, the session, the login money check, the bag baseline.
function handlers.PLAYER_ENTERING_WORLD(isInitialLogin, isReloadingUi)
  -- The bags may still be loading: the settling window (Bags.Settle) ends SETTLE seconds from now,
  -- with a read forced just after. Before any return, so the window always ends.
  local api = E.api
  registerContext()
  -- The game's account settings (its clock among them) are loaded by now.
  if ns.Options and ns.Options.ApplyClock and api.CofferDB then ns.Options.ApplyClock(api.CofferDB) end
  state.settleUntil = now() + ns.Bags.SETTLE
  if api.C_Timer and type(api.C_Timer.After) == "function" then
    api.C_Timer.After(ns.Bags.SETTLE + 0.1, function() handlers.BAG_UPDATE_DELAYED() end)
    api.C_Timer.After(ns.Bags.SETTLE + 0.1, function() E.NameMobs() end)
  end
  for _, k in ipairs(ENDED_BY_LOADING) do state.context[k] = nil end
  E.requestToken()
  local d = db()
  if not d then return end
  E.LangNote()
  state.realm = E.RealmName()
  local key = ns.Alts.Learn(d, ask(api.UnitName, "player"), state.realm)
  if not key then return end
  state.charKey = key
  if state.probeAnnounce then
    state.probeAnnounce = nil
    probeOn(true)
  end
  d.chars[key] = d.chars[key] or {}
  local char = d.chars[key]
  -- The surname, to know this character by when mail or a trade names it (Alts.Find).
  local _, surname = ask(api.UnitName, "player")
  if type(surname) == "string" and surname ~= "" and not E.HasRealm() then char.surname = surname end
  -- Class and level, for the board. A client that gives none keeps what was saved.
  local _, class = ask(api.UnitClass, "player")
  if type(class) == "string" then char.class = class end
  local level = tonumber(ask(api.UnitLevel, "player"))
  if level then char.level = level end
  local t = epoch()
  state.session = ns.Sessions.Begin(d, key, t, isInitialLogin == true, isReloadingUi == true)
  -- The farming clock starts at a login or reload; it runs on across a loading screen.
  if isInitialLogin or isReloadingUi then ns.Farm.Start(key, t) end
  probe(string.format("world: %s login %s reload %s, clock %s", key, tostring(isInitialLogin == true),
    tostring(isReloadingUi == true), (isInitialLogin or isReloadingUi) and "restarted" or "kept"))
  if isInitialLogin then
    ns.Sessions.Compact(d, t)
    ns.Farm.Prune(d, t)
    ns.Share.PrunePeers(d, t)
    ns.Sessions.PruneLog(d, t)
    ns.Bags.PruneTransit(d, t)
    ns.Bags.PruneLots(char, t)
  end

  local money = tonumber(ask(api.GetMoney))
  if money then
    if char.lastMoney and char.lastMoney ~= money then
      ns.Sessions.Record(d, state.session, { { t = t, d = money - char.lastMoney, cat = "other" } })
    end
    char.lastMoney = money
  end
  readWarband(d, true)

  local bags, _, slots, units = ns.Bags.Carried()
  ns.Bags.ProbeContainers("entering world", units)
  if bags then
    if not char.bagCounts then ns.Bags.Reconcile(char, bags) end -- a first read: nothing to hold
    ns.Bags.Settle(char, bags, slots, units, false) -- picks nothing up (Bags.Settling)
  end

  if not state.ticker and api.C_Timer and type(api.C_Timer.NewTicker) == "function" then
    state.ticker = api.C_Timer.NewTicker(TICK, tick)
  end
  -- Sharing last, after the session and money code: the roster request and the login hello.
  if ns.Comm then ns.Comm.Entered(isInitialLogin, isReloadingUi) end
end

-- Said once, on a client reading a translation: the wording is new, so ask players to report any that
-- reads wrong. It follows the language in use (a preview shows it too). Not in combat: the next
-- PLAYER_REGEN_ENABLED tries again. True when said.
function E.LangNote()
  local d = db()
  if not ns.Locale.Code() or not d or not d.settings or d.settings.langNote then return false end
  if E.api.InCombatLockdown and E.api.InCombatLockdown() then return false end
  d.settings.langNote = true
  say(L("{addon} was written in English, and its translations are new. If any wording reads wrong, please report it with the window's {button} button or {cmd}.",
    { addon = "|cffffd100Coffer|r", button = L("Report a problem"), cmd = "/coffer bug" }))
  return true
end

function handlers.PLAYER_REGEN_ENABLED()
  E.LangNote()
end

function handlers.ADDON_LOADED(addon)
  if addon ~= "Coffer" then return end
  E.api.CofferDB = ns.InitDB(E.api.CofferDB or {})
  -- The text language comes first, before anything builds a window or a page: the preview saved by
  -- /coffer lang, else the game's own. A saved code Coffer doesn't know falls back to the game's own;
  -- enUS and enGB are the English preview and read English.
  local lang, game = E.api.CofferDB.settings.lang, E.api.GetLocale and E.api.GetLocale()
  if not ns.Locale.Use(lang or game) and lang and lang ~= "enUS" and lang ~= "enGB" then
    ns.Locale.Use(game)
  end
  if ns.Comm then ns.Comm.Loaded() end
  -- A probe left on stays on: it comes back at a login or reload, and says so once the character is
  -- known (PLAYER_ENTERING_WORLD).
  if E.api.CofferDB.probeOn == true then state.probe, state.probeAnnounce = true, true end
  ns.Log.MoveOldSales(E.api.CofferDB)
  ns.Sales.Seed(E.api.CofferDB)
  registerContext()
  if ns.UI and ns.UI.SetupMinimap then ns.UI.SetupMinimap() end
  if ns.Options and ns.Options.Setup then ns.Options.Setup(E.api.CofferDB) end
end

handlers.LOOT_READY = handleLoot
handlers.LOOT_OPENED = handleLoot
-- A creature the player targets or mouses over: its name is learnt for its kind, and fills in a
-- mob already looted without one.
local function learnName(unit)
  local d = db()
  if not d or not d.mobs then return end
  local guid = ask(E.api.UnitGUID, unit)
  local npc = type(guid) == "string" and ns.Drops.NpcOf(guid) or nil
  local name = npc and ask(E.api.UnitName, unit)
  if type(name) ~= "string" or name == "" then return end
  if state.mobNames[npc] == name then return end
  state.mobNames[npc] = name
  ns.Drops.Name(d, npc, name)
end

-- The client's own name for a kind of creature, from its npc id alone: the tooltip of a creature link. Only ever a
-- creature's name, never a player's or a pet's. nil while the client is still loading it, or has none.
local function creatureName(npc)
  local api = E.api
  local info = api.C_TooltipInfo
  local data = info and ask(info.GetHyperlink, string.format("unit:Creature-0-0-0-0-%d-0000000000", npc))
  local lines = type(data) == "table" and plain(data.lines)
  local line = type(lines) == "table" and plain(lines[1])
  local name = type(line) == "table" and plain(line.leftText)
  if type(name) ~= "string" or name == "" then return nil end
  if name == api.RETRIEVING_DATA or name == api.UNKNOWNOBJECT or name == api.UNKNOWN then return nil end
  return name
end

-- Names the mobs looted without one. WoW: Forever hides every creature's name inside an instance, so a dungeon's
-- mobs are looked up by id once outside. The first ask only starts the client loading it; the next tick asks again.
function E.NameMobs()
  local d = db()
  if not d or not d.mobs or ask(E.api.IsInInstance) then return end
  local asked = 0
  for npc, m in pairs(d.mobs) do
    local tries = state.nameTries[npc] or 0
    if not m.name and tries < NAME_TRIES and asked < NAME_BATCH then
      asked, state.nameTries[npc] = asked + 1, tries + 1
      local name = creatureName(npc)
      if name then
        state.mobNames[npc] = name
        ns.Drops.Name(d, npc, name)
      end
    end
  end
end

function handlers.PLAYER_TARGET_CHANGED() learnName("target") end
function handlers.UPDATE_MOUSEOVER_UNIT() learnName("mouseover") end

function handlers.LOOT_CLOSED()
  state.lootOpen = false
  state.context.loot = nil
  state.lootClosedAt = now()
  local b = state.broke
  if b and b.win and not b.closedAt then b.closedAt = now() end
end

local namesLearned = false -- the localized gathering names are read once, on the first cast

-- What a Pick Pocket is on is read as it is sent: a mouseover macro's mouse can be elsewhere by the
-- time the server answers.
function handlers.UNIT_SPELLCAST_SENT(unit, _, _, spellID)
  if unit == "player" and plain(spellID) == PICK_POCKET then state.pickSent = castOn() end
end

-- The item a spell makes as a recipe, else false; nil when the client can't be asked. GetRecipeInfo is no help:
-- on Forever it answers for every spell, Claw too. Only what GetRecipeSchematic says it makes tells them apart.
local function recipeMakes(spellID)
  local tsu = E.api.C_TradeSkillUI
  if not (tsu and tsu.GetRecipeSchematic) then return nil end
  local recipe = ask(tsu.GetRecipeSchematic, spellID, false)
  local item = type(recipe) == "table" and tonumber(plain(recipe.outputItemID)) or 0
  return item > 0 and item or false
end

-- Whether the probe keeps a cast: one that gathers, opens, breaks down or crafts. A fight's spells would push
-- everything else out of the log; the loot line names the last cast, whatever it was.
local function worthProbing(spellID, kind, makes)
  return kind or makes or spellID == PICK_POCKET or state.context.tradeskill
end

function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = plain(spellID)
  if type(spellID) ~= "number" then return end
  if not namesLearned then
    namesLearned = true
    ns.Origin.LearnNames(spellName)
  end
  local name = spellName(spellID)
  state.lastCast = { id = spellID, name = name, at = now() }
  local kind = ns.Origin.SpellKind(spellID, name)
  if spellID == PICK_POCKET or kind == "lock" then
    local sent = spellID == PICK_POCKET and state.pickSent or nil
    state.lastPick = { id = spellID, at = now(), on = sent or castOn() }
    if sent then state.pickSent = nil end
  end
  local makes = recipeMakes(spellID)
  -- Saved, not printed: herb after herb would bury the chat.
  if state.probe and worthProbing(spellID, kind, makes) then
    probe(string.format("cast %d %s -> %s", spellID, name or "?", kind or "-"), true)
  end
  if kind and kind ~= "break" then
    state.lastSpell = { kind = kind, at = now() }
  else
    if kind or state.context.tradeskill or makes then
      local char = charData()
      if char then ns.Bags.CraftSettle(char) end
      state.craftAt, state.craftGot = now(), nil
      -- A client that can't say what is a recipe (nil): the open tradeskill window has to do.
      state.craftSure, state.craftMakes = not kind and makes ~= false, makes or nil
      state.craft = ns.Craft.New(now())
      state.broke = kind and { at = now() } or nil
    end
  end
  activity()
end

function handlers.PLAYER_LEVEL_UP(level)
  local char = charData()
  level = tonumber(plain(level))
  if char and level then char.level = level end
end

-- Only the turn-in: QUEST_COMPLETE fires when the reward dialog opens.
function handlers.QUEST_TURNED_IN(questID, _, money)
  -- No click just before it: what was read at an earlier one is another quest's.
  if not (state.questAt and now() - state.questAt <= QUEST_WINDOW) then state.questTitle, state.questCost = nil, nil end
  state.questAt = now()
  E.TurnIn(true, tonumber(plain(money)))
  probe(string.format("quest %s turned in, money %s", tostring(plain(questID)), tostring(plain(money))))
end

-- A quest can hand over an item as it is accepted (Bags.Pickup).
function handlers.QUEST_ACCEPTED()
  state.acceptAt = now()
  probe("quest accepted")
end

-- Group rolls. An item won from a corpse someone else opened never shows in a loot window here; the
-- loot history says who won (Bags.Won). The other two events only leave probe lines, kept, not
-- printed; a winner's name is never saved.
local function linkID(link)
  link = plain(link)
  return type(link) == "string" and link:match("item:(%d+)") or "?"
end

local function shown(v)
  v = plain(v)
  return v == nil and "?" or tostring(v)
end

function handlers.START_LOOT_ROLL(rollID, _, lootHandle)
  if not state.probe then return end
  probe(string.format("roll %s started: item %s, loot %s", shown(rollID),
    linkID(ask(E.api.GetLootRollItemLink, rollID)), shown(lootHandle)), true)
end

function handlers.LOOT_ITEM_ROLL_WON(link, quantity, rollType, roll)
  if not state.probe then return end
  probe(string.format("roll won: item %s x%s, type %s, rolled %s", linkID(link), shown(quantity),
    shown(rollType), shown(roll)), true)
end

-- Fires for every change to a drop, also after its roll is over: a win counts once, until the drop is
-- rolled for again (the client reuses its key).
function handlers.LOOT_HISTORY_UPDATE_DROP(encounterID, key)
  local history = E.api.C_LootHistory
  local info = history and ask(history.GetSortedInfoForDrop, encounterID, key)
  local winner = type(info) == "table" and plain(info.winner)
  local drop = shown(encounterID) .. ":" .. shown(key)
  if type(winner) ~= "table" then
    if type(info) == "table" then state.rolls[drop] = nil end
    return
  end
  local mine = plain(winner.isSelf)
  local link, char = plain(info.itemHyperlink), charData()
  local itemID = tonumber(linkID(link))
  if mine and itemID and char and state.rolls[drop] ~= link then
    state.rolls[drop] = link
    ns.Bags.Won(char, itemID, "roll " .. drop)
  end
  probe(string.format("roll result: item %s, drop %s of encounter %s, won by %s", linkID(info.itemHyperlink),
    shown(key), shown(encounterID), mine and "you" or mine == false and "another player" or "?"), true)
end

-- Equipping moves an item between the bags and a slot; Bags.Carried counts both, so nothing is lost.
function handlers.PLAYER_EQUIPMENT_CHANGED() handlers.BAG_UPDATE_DELAYED() end

function handlers.BAG_UPDATE_DELAYED()
  local char = charData()
  if char and state.session then ns.Bags.Update(char) end
end

-- Windows. OPEN sets the flag; a handler of the same name may do more.
local OPEN = {
  MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
  MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
  AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
  TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
  TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
  TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
  BANKFRAME_OPENED = { "bank", true }, BANKFRAME_CLOSED = { "bank", false },
  TRADE_SKILL_SHOW = { "tradeskill", true }, TRADE_SKILL_CLOSE = { "tradeskill", false },
  TRANSMOGRIFY_OPEN = { "transmog", true }, TRANSMOGRIFY_CLOSE = { "transmog", false },
  BARBER_SHOP_OPEN = { "barber", true }, BARBER_SHOP_CLOSE = { "barber", false },
  FORGE_MASTER_OPENED = { "reforge", true }, FORGE_MASTER_CLOSED = { "reforge", false },
  BLACK_MARKET_OPEN = { "blackmarket", true }, BLACK_MARKET_CLOSE = { "blackmarket", false },
}

local function clearMerchant() state.sold, state.buys, state.repair, state.vendorBuys = {}, {}, false, {} end
function handlers.MERCHANT_SHOW()
  clearMerchant()
  state.repairBill = E.repairBill()
end
handlers.MERCHANT_CLOSED = clearMerchant
local function clearMail()
  state.mailQueue, state.recipient, state.cod, state.mailStage = {}, nil, nil, nil
  state.sendMoney, state.draftMoney = nil, nil
  -- state.mailTakes stays: an item can land after the mailbox closed. Each take ages out (Bags.FromMail).
end
function handlers.MAIL_SHOW()
  clearMail()
  E.requestToken()
end
handlers.MAIL_CLOSED = clearMail
function handlers.AUCTION_HOUSE_CLOSED()
  state.posts, state.postIDs, state.pendingPosts, state.warnedPost = 0, {}, {}, nil
  state.cancels, state.ahBuy = {}, nil
  state.legacyPost, state.sellItem = nil, nil
  state.tokenBuy = nil -- the token buy dialog closes with the auction house
end

-- Bank: the same update as a bag change there (Bags.AtBank) while it is open.
local function bankChanged()
  local char = charData()
  if char and state.context.bank then ns.Bags.AtBank(char) end
end
function handlers.BANKFRAME_OPENED()
  ns.Bags.ProbeContainers("bank opened")
  state.bankMoves = nil -- the first read compares with the last visit: no half moves from it
  bankChanged()
  local d = db()
  if d then readWarband(d) end
end
-- The warband bank's gold changed (a deposit or withdrawal anywhere): read it, and redraw the
-- window if it is up (never building it).
function handlers.ACCOUNT_MONEY()
  local d = db()
  if d then readWarband(d) end
  if ns.UI and ns.UI.frame and ns.UI.frame:IsShown() then ns.UI.Refresh() end
end
function handlers.BANKFRAME_CLOSED() ns.Bags.BankClosed() end
-- The world is about to be rebuilt; the bags may read with items missing until well after it is
-- back. The settling window opens now and PLAYER_ENTERING_WORLD gives it its end.
function handlers.PLAYER_LEAVING_WORLD()
  state.settleUntil = math.huge
  probe(string.format("leaving world: bag reads held until %d s after entering", ns.Bags.SETTLE))
end
handlers.PLAYERBANKSLOTS_CHANGED = bankChanged
handlers.PLAYERREAGENTBANKSLOTS_CHANGED = bankChanged

-- Windows that belong to an NPC or mailbox: the client shows one at a time, so opening one ends
-- any other whose own close event never came.
local NPC_CLOSE = {
  merchant = "MERCHANT_CLOSED", mail = "MAIL_CLOSED", auction = "AUCTION_HOUSE_CLOSED",
  taxi = "TAXIMAP_CLOSED", trainer = "TRAINER_CLOSED", bank = "BANKFRAME_CLOSED",
  transmog = "TRANSMOGRIFY_CLOSE", reforge = "FORGE_MASTER_CLOSED", blackmarket = "BLACK_MARKET_CLOSE",
  barber = "BARBER_SHOP_CLOSE",
}

-- Dispatch: window flag first, then the handler. No pcall: errors must surface.
function E.Dispatch(event, ...)
  local o = OPEN[event]
  if o and o[2] and NPC_CLOSE[o[1]] then
    for kind, close in pairs(NPC_CLOSE) do
      if kind ~= o[1] and state.context[kind] then E.Dispatch(close) end
    end
  end
  if o then state.context[o[1]] = o[2] or nil end
  local h = handlers[event]
  if h then h(...) end
end

-- Slash commands: a small dispatch table so later tasks can add subcommands.
local commands = {}
ns.commands = commands

function commands.probe(rest)
  if rest == "dump" then
    local d = db()
    local lines = d and d.probe or {}
    say(string.format("Coffer probe: %d line(s) saved in CofferDB.probe (read after logout).", #lines))
    for i = math.max(1, #lines - 29), #lines do say(lines[i]) end
    return
  end
  local d = db()
  if rest == "quiet" then
    -- Switches the probe on without its lines in chat; said again, they are shown again.
    if d then d.probeQuiet = not (state.probe and d.probeQuiet) or nil end
    state.probe = true
  else
    state.probe = not state.probe
  end
  if d then d.probeOn = state.probe end
  if state.probe then probeOn() else say(L("Coffer probe: off")) end
  ns.Bags.ProbeContainers("probe on") -- the login one came before the probe could be on
end

-- The board's test commands (Comm.lua's commands.board); /coffer board alone lists them.
local BOARD_HELP = {
  "  /coffer board check - test whether your guild messages and a whisper to yourself come back",
  "  /coffer board echo - show your own shared lines as others would see them (until /reload)",
  "  /coffer board fake - fill the board with six made-up players (until /reload)",
}
E.BOARD_HELP = BOARD_HELP

-- The command list, built when shown (a lookup at load would freeze it in English). Each command sits
-- in a blank; the board's three test lines stay English.
local function helpLines()
  return {
    L("{addon} commands:", { addon = "|cffffd100Coffer|r" }),
    "  " .. L("{cmd} - show or hide the window", { cmd = "/coffer" }),
    "  " .. L("{cmd} - count gold moved to this character as a transfer", { cmd = "/coffer alt add <Name[-Realm]>" }),
    "  " .. L("{cmd} - forget an alt", { cmd = "/coffer alt remove <Name[-Realm]>" }),
    "  " .. L("{cmd} - list known alts", { cmd = "/coffer alt list" }),
    "  " .. L("{cmd} - put the window back in the middle", { cmd = "/coffer reset ui" }),
    "  " .. L("{cmd} - show or hide the minimap button", { cmd = "/coffer minimap" }),
    "  " .. L("{cmd} - open Coffer's settings (also {others})", { cmd = "/coffer settings", others = "options, config" }),
    "  " .. L("{cmd} - report something Coffer got wrong (needs Snag)", { cmd = "/coffer bug" }),
    "  " .. L("{cmd} - debug output for loot and money events (stays on until turned off)", { cmd = "/coffer probe [quiet, dump]" }),
    BOARD_HELP[1], BOARD_HELP[2], BOARD_HELP[3],
    "  " .. L("{cmd} - this list", { cmd = "/coffer help" }),
  }
end
E.HELP = helpLines

function commands.bug()
  E.ReportProblem()
end

-- /coffer lang <code> previews a language after a /reload; with no code it goes back to the game's own.
-- Not in the help text: CONTRIBUTING.md describes it.
function commands.lang(rest)
  local d = db()
  if not d or not d.settings then return end
  rest = rest or ""
  if rest == "" then
    d.settings.lang = nil
    say(L("Coffer: text language back to the game's own. Type {cmd} to see it.", { cmd = "/reload" }))
    return
  end
  local want, found = rest:lower(), nil
  for code in pairs(ns.Locale.COLUMNS) do if code:lower() == want then found = code end end
  if want == "enus" then found = "enUS" elseif want == "engb" then found = "enGB" end
  if not found then
    say(L("Coffer: unknown language code {code}. Codes: {codes}.",
      { code = rest, codes = "deDE, enGB, enUS, esES, esMX, frFR, itIT, koKR, ptBR, ruRU, zhCN, zhTW" }))
    return
  end
  d.settings.lang = found
  say(L("Coffer: text language set to {code}. Type {cmd} to see it.", { code = found, cmd = "/reload" }))
end

function commands.minimap()
  local shown = ns.UI and ns.UI.ToggleMinimapButton and ns.UI.ToggleMinimapButton()
  if shown == nil then say(L("Coffer: the minimap button is not available.")) return end
  say(shown and L("Coffer: minimap button shown.") or L("Coffer: minimap button hidden."))
end

local function openSettings()
  if ns.Options and ns.Options.Open then ns.Options.Open()
  else say(L("Coffer: settings aren't available on this client.")) end
end
commands.settings = openSettings
commands.options = openSettings
commands.config = openSettings

function commands.help()
  for _, line in ipairs(helpLines()) do say(line) end
end

-- The window lives in UI.lua (loaded before this file); looked up at call time.
commands[""] = function()
  if ns.UI and ns.UI.Toggle then ns.UI.Toggle() end
end

function commands.alt(rest)
  local d = db()
  if not d then return end
  local sub, arg = (rest or ""):match("^(%S*)%s*(.-)$")
  sub = (sub or ""):lower()
  if sub == "add" then
    local key = ns.Alts.Add(d, arg, state.realm)
    if key then say(L("Coffer: {name} added to your alts.", { name = key }))
    else say(L("Coffer: usage {cmd}", { cmd = "/coffer alt add <Name[-Realm]>" })) end
  elseif sub == "remove" then
    if arg == "" then
      say(L("Coffer: usage {cmd}", { cmd = "/coffer alt remove <Name[-Realm]>" }))
    elseif ns.Alts.Remove(d, arg, state.realm) then
      say(L("Coffer: {name} removed from your alts.", { name = ns.Alts.Key(arg, state.realm) or arg }))
    else
      say(L("Coffer: {name} is not on your alt list.", { name = arg }))
    end
  elseif sub == "list" then
    local keys = {}
    for key in pairs(d.alts) do keys[#keys + 1] = key end
    table.sort(keys)
    say(L("Coffer: {n} alt(s): {list}", { n = #keys, list = #keys > 0 and table.concat(keys, L(", ")) or L("none") }))
  else
    commands.help()
  end
end

-- Forget the saved window size and position and put the window back (also the page's button).
function E.ResetWindow()
  local d = db()
  if d then d.ui = nil end
  if ns.UI and ns.UI.Reset then ns.UI.Reset() end
  say(L("Coffer: window size and position reset."))
end

function commands.reset(rest)
  if (rest or ""):lower() ~= "ui" then return commands.help() end
  E.ResetWindow()
end

local function slash(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  local fn = commands[(cmd or ""):lower()]
  if fn then fn(rest) else commands.help() end
end
E.Slash = slash

-- Registered at load: the client's SlashCmdList exists before addons load, no frame needed.
local function registerSlash()
  if type(_G.SlashCmdList) ~= "table" then return end
  _G.SLASH_COFFER1 = "/coffer"
  _G.SlashCmdList["COFFER"] = slash
end
registerSlash()

-- Run one hook. Hooks run inside other code's calls (Scrap's sell loop, Open All, a bag click), so
-- a Coffer error must not stop that caller: it goes to the game's error handler (fetched now, so
-- Snag sees it) and the caller carries on. Event handlers stay unprotected.
function E.RunHook(name, ...)
  local fn = hooks[name]
  if not fn then return end
  local handler = E.api.geterrorhandler
  handler = type(handler) == "function" and handler()
  if type(handler) ~= "function" then return fn(...) end
  local n = select("#", ...)
  local args = { ... }
  xpcall(function() fn(unpack(args, 1, n)) end, handler)
end

-- Chat filter on system lines: hides the game's "player not found" line when it follows Coffer's own
-- whisper (Comm.HideSystem), and adds the listed price to an auction-sold line (E.SaleNote). Runs once
-- per chat frame; an error goes to the error handler and the line shows unchanged.
function E.SystemFilter(_, _, msg, ...)
  local handler = E.api.geterrorhandler
  handler = type(handler) == "function" and handler() or function() end
  local ok, hide, note = xpcall(function()
    local comm = ns.Comm
    if comm and comm.HideSystem and comm.HideSystem(msg) then return true end
    return false, E.SaleNote and E.SaleNote(msg)
  end, handler)
  if ok and hide then return true end
  if ok and note then return false, note, ... end
  return false
end

-- Every function Wire hooks, in the game's own tables. owner = the table's name in the client
-- (omitted for a global function); a client without the owner or the function is skipped, never
-- hooked as a global of the same name. The hook handler is hooks[name]; a target with no handler
-- yet is harmless (E.RunHook returns).
E.HOOK_TARGETS = {
  { name = "BuyMerchantItem" }, { name = "PickupMerchantItem" }, { name = "BuybackItem" }, { name = "RepairAllItems" },
  { name = "TakeInboxMoney" }, { name = "TakeInboxItem" }, { name = "AutoLootMailItem" },
  { name = "SetSendMailMoney" }, { name = "SendMail" }, { name = "TakeTaxiNode" }, { name = "BuyTrainerService" },
  { name = "GetQuestReward" }, { name = "AcceptQuest" },
  { owner = "C_MerchantFrame", name = "SellAllJunkItems" },
  { owner = "C_AuctionHouse", name = "PostItem" }, { owner = "C_AuctionHouse", name = "PostCommodity" },
  { owner = "C_AuctionHouse", name = "ConfirmPostItem" }, { owner = "C_AuctionHouse", name = "ConfirmPostCommodity" },
  { owner = "C_AuctionHouse", name = "StartCommoditiesPurchase" },
  { owner = "C_AuctionHouse", name = "ConfirmCommoditiesPurchase" }, { owner = "C_AuctionHouse", name = "PlaceBid" },
  { owner = "C_AuctionHouse", name = "CancelAuction" },
  { name = "PostAuction" }, { name = "PlaceAuctionBid" },
  { owner = "C_Bank", name = "DepositMoney" }, { owner = "C_Bank", name = "WithdrawMoney" },
  { name = "DepositGuildBankMoney" }, { name = "WithdrawGuildBankMoney" },
  { owner = "C_CraftingOrders", name = "PlaceNewOrder" },
}

-- Wire up inside the game. Called by Hooks.lua, the last file, once every handler exists. Reads the
-- game through E.api so a test can wire against any client's set of functions.
function E.Wire()
  local api = E.api
  local frame = api.CreateFrame("Frame")
  ns.frame = frame
  local function try(event) return pcall(frame.RegisterEvent, frame, event) end
  for event in pairs(handlers) do try(event) end
  for event in pairs(OPEN) do try(event) end
  frame:SetScript("OnEvent", function(_, event, ...) E.Dispatch(event, ...) end)

  local function hook(tbl, name)
    if type(tbl) == "table" and type(tbl[name]) == "function" then
      api.hooksecurefunc(tbl, name, function(...) E.RunHook(name, ...) end)
    end
  end
  -- One UseContainerItem hook only, so a global wrapper over C_Container cannot count a sale twice.
  if api.C_Container and type(api.C_Container.UseContainerItem) == "function" then
    hook(api.C_Container, "UseContainerItem")
  else
    hook(api, "UseContainerItem")
  end
  for _, t in ipairs(E.HOOK_TARGETS) do
    if t.owner then
      local tbl = api[t.owner]
      if tbl then hook(tbl, t.name) end
    else
      hook(api, t.name)
    end
  end
  if type(api.ChatFrame_AddMessageEventFilter) == "function" then
    api.ChatFrame_AddMessageEventFilter("CHAT_MSG_SYSTEM", E.SystemFilter)
  end

  registerSlash()
end
