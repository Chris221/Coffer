local _, ns = ...

-- Glue between the WoW API and the pure logic. Must never error when an API is missing or hands
-- back a secret value (WoW: Forever restricts addons like Midnight does).

local PREFIX = "|cffffd100Coffer probe:|r"
local PROBE_CAP = 300

local state = {
  probe = false,
  lootOpen = false,   -- a loot window is open and already handled (LOOT_READY and LOOT_OPENED both fire)
  lastSpell = nil,    -- { kind, at }
  context = {},       -- open contexts: merchant, mail, auction, trade, taxi, trainer, loot = true
  questAt = nil,
  lastMoney = nil,
}
ns.state = state

local function now() return (_G.GetTime and _G.GetTime()) or 0 end

-- A value the client may hand back as a secret: nil instead.
local function plain(v)
  local secret = _G.issecretvalue
  if v == nil or type(secret) ~= "function" then return v end
  local ok, yes = pcall(secret, v)
  if ok and not yes then return v end
  return nil
end

local function db() return _G.CofferDB end

local function say(msg)
  if _G.DEFAULT_CHAT_FRAME then _G.DEFAULT_CHAT_FRAME:AddMessage(msg) else print(msg) end
end

-- Print a probe line and keep it in CofferDB.probe (newest last, capped) for reading after logout.
local function probe(text)
  if not state.probe then return end
  say(PREFIX .. " " .. text)
  local d = db()
  if d then
    d.probe = d.probe or {}
    d.probe[#d.probe + 1] = (_G.date and _G.date("%H:%M:%S ") or "") .. text
    while #d.probe > PROBE_CAP do table.remove(d.probe, 1) end
  end
end

-- Current context kind, for the money probe.
local CONTEXT_ORDER = { "merchant", "mail", "auction", "trade", "trainer", "taxi", "loot" }
local function contextKind()
  if state.questAt and now() - state.questAt <= 3 then return "quest" end
  for _, k in ipairs(CONTEXT_ORDER) do
    if state.context[k] then return k end
  end
  return "none"
end
ns.ContextKind = contextKind

local function guidKind(guid)
  guid = plain(guid)
  if type(guid) ~= "string" then return nil end
  return guid:match("^(%a+)%-")
end

local function itemInfo(link)
  if type(link) ~= "string" then return nil end
  local fn = (_G.C_Item and _G.C_Item.GetItemInfoInstant) or _G.GetItemInfoInstant
  if not fn then return nil end
  local ok, id, _, _, _, _, classID, subClassID = pcall(fn, link)
  if not ok then return nil end
  return plain(id), plain(classID), plain(subClassID)
end

local function spellName(spellID)
  local ok, name
  if _G.C_Spell and _G.C_Spell.GetSpellName then
    ok, name = pcall(_G.C_Spell.GetSpellName, spellID)
  elseif _G.GetSpellInfo then
    ok, name = pcall(_G.GetSpellInfo, spellID)
  end
  return ok and plain(name) or nil
end

-- One loot window, handled once however many of LOOT_READY / LOOT_OPENED arrive.
local function handleLoot()
  if state.lootOpen then return end
  state.lootOpen = true
  state.context.loot = true
  if not state.probe then return end

  local okF, fishing = pcall(_G.IsFishingLoot or function() return false end)
  fishing = okF and plain(fishing) == true
  local okN, n = pcall(_G.GetNumLootItems or function() return 0 end)
  n = okN and tonumber(plain(n)) or 0
  local spell, age
  if state.lastSpell then spell, age = state.lastSpell.kind, now() - state.lastSpell.at end

  for slot = 1, n do
    local okL, link = pcall(_G.GetLootSlotLink or function() end, slot)
    link = okL and plain(link) or nil
    local okI, _, _, _, _, quality = pcall(_G.GetLootSlotInfo or function() end, slot)
    quality = okI and tonumber(plain(quality)) or nil
    local src = { pcall(_G.GetLootSourceInfo or function() end, slot) }
    local guid = src[1] and src[2] or nil
    local kind = guidKind(guid)
    local itemID, class, sub = itemInfo(link)
    local origin, est = ns.Origin.FromLoot({
      guidKind = kind, spell = spell, spellAge = age, isFishing = fishing,
      itemClass = class, itemSubClass = sub, quality = quality, itemID = itemID,
    })
    probe(string.format("loot slot %d: guid=%s spell=%s age=%s fishing=%s -> %s%s  %s",
      slot, tostring(kind or "unreadable"), tostring(spell or "none"),
      age and string.format("%.1fs", age) or "n/a", tostring(fishing),
      origin, est and " (est)" or "", link or "(coin)"))
  end
  if n == 0 then probe("loot window: no slots readable") end
end

local function onMoney()
  local okM, money = pcall(_G.GetMoney or function() end)
  money = okM and tonumber(plain(money)) or nil
  if not money then return end
  if state.lastMoney then
    local delta = money - state.lastMoney
    if delta ~= 0 then
      probe(string.format("money %+d copper, context=%s", delta, contextKind()))
    end
  end
  state.lastMoney = money
end

local OPEN = {
  MERCHANT_SHOW = { "merchant", true }, MERCHANT_CLOSED = { "merchant", false },
  MAIL_SHOW = { "mail", true }, MAIL_CLOSED = { "mail", false },
  AUCTION_HOUSE_SHOW = { "auction", true }, AUCTION_HOUSE_CLOSED = { "auction", false },
  TRADE_SHOW = { "trade", true }, TRADE_CLOSED = { "trade", false },
  TAXIMAP_OPENED = { "taxi", true }, TAXIMAP_CLOSED = { "taxi", false },
  TRAINER_SHOW = { "trainer", true }, TRAINER_CLOSED = { "trainer", false },
}

local handlers = {}

function handlers.ADDON_LOADED(addon)
  if addon ~= "Coffer" then return end
  _G.CofferDB = ns.InitDB(_G.CofferDB or {})
  local okM, money = pcall(_G.GetMoney or function() end)
  state.lastMoney = okM and tonumber(plain(money)) or nil
end

handlers.LOOT_READY = handleLoot
handlers.LOOT_OPENED = handleLoot
function handlers.LOOT_CLOSED()
  state.lootOpen = false
  state.context.loot = nil
end

function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = plain(spellID)
  if type(spellID) ~= "number" then return end
  local kind = ns.Origin.SpellKind(spellID, spellName(spellID))
  if kind then state.lastSpell = { kind = kind, at = now() } end
end

handlers.PLAYER_MONEY = onMoney
function handlers.QUEST_COMPLETE() state.questAt = now() end
function handlers.QUEST_TURNED_IN() state.questAt = now() end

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
  state.probe = not state.probe
  say("Coffer probe: " .. (state.probe and "on" or "off"))
end

local function slash(msg)
  local cmd, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
  local fn = commands[(cmd or ""):lower()]
  if fn then fn(rest) else say("Coffer: /coffer probe [dump]") end
end

-- Only wire up inside the game.
if _G.CreateFrame then
  local frame = _G.CreateFrame("Frame")
  ns.frame = frame
  local function try(event) return pcall(frame.RegisterEvent, frame, event) end
  for event in pairs(handlers) do try(event) end
  for event in pairs(OPEN) do try(event) end
  frame:SetScript("OnEvent", function(_, event, ...)
    local o = OPEN[event]
    if o then state.context[o[1]] = o[2] or nil return end
    local h = handlers[event]
    if h then pcall(h, ...) end
  end)
  _G.SLASH_COFFER1 = "/coffer"
  _G.SlashCmdList = _G.SlashCmdList or {}
  _G.SlashCmdList["COFFER"] = slash
end
