local _, ns = ...

-- Share: what a leaderboard update holds, and the wire it travels on. Pure: no frames, no game API.
-- An update is the 30-day farming totals of the player's characters, written as text, cut into parts
-- that fit an addon message, and put back together on the other side. Everything read from the wire
-- is checked here; a bad update is dropped whole, and nothing that arrives can raise an error.

local Share = {}
ns.Share = Share

Share.VERSION = "1"
Share.MAX_CHARS, Share.MAX_ZONES, Share.MAX_NAMES = 20, 30, 30
Share.MAX_LEVEL, Share.MAX_SEC, Share.MAX_DIGITS = 200, 2592000, 12
Share.MAX_PARTS, Share.CHUNK, Share.NAME_MAX, Share.ID_LEN = 20, 220, 64, 10
Share.JOIN_TIMEOUT, Share.MAX_PARTIALS, Share.AGE = 60, 300, 30 * 86400
Share.MAX_PEERS = 1000 -- other players' lines saved at most
Share.CLASSES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "DEATHKNIGHT", "SHAMAN", "MAGE",
                  "WARLOCK", "MONK", "DRUID", "DEMONHUNTER", "EVOKER" }
Share.CODES = { herbing = "h", mining = "m", skinning = "s", fishing = "f", mob = "b" }
Share.CLIENT_CODES = { retail = "r", mists = "m", era = "e", tbc = "t", forever = "f", unknown = "u" }

local MAX_ZONE_DIGITS = 7
local MAX_MESSAGE = 255
local FIT = { 30, 20, 10, 5, 3, 1, 0 } -- the zone cap per activity, stepped down until the update fits
local ALNUM = "^[A-Za-z0-9]+$"
local ALPHABET = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789"

local CLASS_SET = {}
for _, c in ipairs(Share.CLASSES) do CLASS_SET[c] = true end
local CODE_ACT = {}
for act, code in pairs(Share.CODES) do CODE_ACT[code] = act end

local floor = math.floor

-- A whole number in 0..hi as text, whatever v is (nil, negative, fractional, NaN, huge).
local function clamp(v, hi)
  v = tonumber(v)
  if not v or v ~= v or v < 0 then return 0 end
  if v > hi then return hi end
  return floor(v)
end

local function num(v) return string.format("%.0f", v) end

-- Digits only, at most MAX_DIGITS of them (maxDigits when given), read as a number; nil otherwise.
local function digits(s, maxDigits)
  if type(s) ~= "string" or not s:find("^%d+$") or #s > (maxDigits or Share.MAX_DIGITS) then return nil end
  return tonumber(s)
end

local function zoneNumber(s)
  if type(s) ~= "string" then return nil end
  local neg, d = s:match("^(%-?)(%d+)$")
  local n = digits(d, MAX_ZONE_DIGITS)
  if not n then return nil end
  if neg == "-" and n > 0 then n = -n end
  return n
end

-- s cut to at most n bytes, never inside a UTF-8 sequence.
local function cut(s, n)
  if #s <= n then return s end
  local at = n
  while at > 0 do
    local b = s:byte(at + 1)
    if b and b >= 0x80 and b <= 0xBF then at = at - 1 else break end
  end
  return s:sub(1, at)
end

local SPECIAL = {}
for c in ("%;,:/=|"):gmatch(".") do SPECIAL[c] = true end

-- Every byte outside 0x20-0x7E, and each of % ; , : / = |, as % and two uppercase hex digits.
local function escape(s)
  return (s:gsub(".", function(c)
    local b = c:byte()
    if b < 32 or b > 126 or SPECIAL[c] then return string.format("%%%02X", b) end
  end))
end

-- The text back, or nil when it holds a byte outside 0x20-0x7E, a bare special, or a broken escape.
local function unescape(s)
  if s:find("[^\32-\126]") or s:find("[;,:/=|]") then return nil end
  if s:gsub("%%%x%x", ""):find("%%") then return nil end
  return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

-- A decoded name without control bytes or "|", cut to NAME_MAX; nil when nothing is left.
local function cleanName(s)
  s = s:gsub(".", function(c)
    if c:byte() < 32 or c == "|" then return "" end
  end)
  s = cut(s, Share.NAME_MAX)
  if s == "" then return nil end
  return s
end

-- What a character's saved farm data says: p = { chars = { { named, class, level, acts } },
-- names = { [instanceID] = name } }. Characters come named first, then most seconds, then by key.
function Share.Payload(db, now, currentKey)
  local list = {}
  local names = {}
  for key in pairs(db.farm or {}) do
    local acts, total, any = {}, 0, false
    for o, a in pairs(ns.Farm.Summary(db, key, now)) do
      if Share.CODES[o] and ((a.sec or 0) > 0 or (a.cu or 0) > 0) then
        local zones = {}
        for z, c in pairs(a.zones or {}) do
          if type(z) == "number" and ((c.sec or 0) > 0 or (c.cu or 0) > 0) then
            zones[z] = { sec = c.sec, cu = c.cu }
            local name = z < 0 and type(db.instances) == "table" and db.instances[-z]
            if type(name) == "string" and name ~= "" then names[-z] = name end
          end
        end
        acts[o] = { sec = a.sec, cu = a.cu, zones = zones }
        total, any = total + (a.sec or 0), true
      end
    end
    if any then
      local ch = db.chars and db.chars[key] or {}
      list[#list + 1] = { key = key, total = total, char = {
        named = key == currentKey,
        class = type(ch.class) == "string" and ch.class or nil,
        level = type(ch.level) == "number" and ch.level or nil,
        acts = acts,
      } }
    end
  end
  table.sort(list, function(a, b)
    if a.char.named ~= b.char.named then return a.char.named end
    if a.total ~= b.total then return a.total > b.total end
    return a.key < b.key
  end)
  local chars = {}
  for i, e in ipairs(list) do chars[i] = e.char end
  return { chars = chars, names = names }
end

-- One character's record text for the zone cap, and the seconds per instance it holds.
local function charText(ch, cap, instSec)
  local role = ch.named and "N" or "A"
  local class = CLASS_SET[ch.class] and ch.class or ""
  local lv = tonumber(ch.level)
  local level = (lv and lv >= 1 and lv <= Share.MAX_LEVEL and lv == floor(lv)) and num(lv) or ""
  local out = { role .. class .. "," .. level }
  for _, o in ipairs(ns.Farm.ORDER) do
    local code, a = Share.CODES[o], type(ch.acts) == "table" and ch.acts[o]
    if code and type(a) == "table" then
      local sec = clamp(a.sec, Share.MAX_SEC)
      local cu = clamp(a.cu, 999999999999)
      local zones = {}
      for z, c in pairs(type(a.zones) == "table" and a.zones or {}) do
        if type(z) == "number" and z == floor(z) and math.abs(z) < 10 ^ MAX_ZONE_DIGITS and type(c) == "table" then
          zones[#zones + 1] = { z = z, sec = math.min(clamp(c.sec, Share.MAX_SEC), sec), cu = clamp(c.cu, 999999999999) }
        end
      end
      table.sort(zones, function(x, y)
        if x.sec ~= y.sec then return x.sec > y.sec end
        return x.z < y.z
      end)
      local text = { code .. num(sec) .. ":" .. num(cu) }
      for i = 1, math.min(cap, #zones) do
        local zc = zones[i]
        text[#text + 1] = (zc.z < 0 and "-" .. num(-zc.z) or num(zc.z)) .. ":" .. num(zc.sec) .. ":" .. num(zc.cu)
        if zc.z < 0 then instSec[-zc.z] = (instSec[-zc.z] or 0) + zc.sec end
      end
      out[#out + 1] = table.concat(text, ",")
    end
  end
  return table.concat(out, "/")
end

local function build(chars, names, cap)
  local instSec, records = {}, {}
  for i, ch in ipairs(chars) do records[i] = charText(ch, cap, instSec) end
  local ids = {}
  for id in pairs(instSec) do
    if type(names) == "table" and type(names[id]) == "string" and cut(names[id], Share.NAME_MAX) ~= "" then
      ids[#ids + 1] = id
    end
  end
  table.sort(ids, function(a, b)
    if instSec[a] ~= instSec[b] then return instSec[a] > instSec[b] end
    return a < b
  end)
  for i = 1, math.min(#ids, Share.MAX_NAMES) do
    records[#records + 1] = "I" .. num(ids[i]) .. "=" .. escape(cut(names[ids[i]], Share.NAME_MAX))
  end
  return table.concat(records, ";")
end

-- The update as text: its characters in order (named, most seconds, as given), each activity with
-- its full totals and its zones most seconds first, and the zone cap stepped down until it fits.
function Share.Encode(p)
  local src = type(p) == "table" and type(p.chars) == "table" and p.chars or {}
  local list = {}
  for i, ch in ipairs(src) do
    if type(ch) == "table" then
      local total = 0
      for _, a in pairs(type(ch.acts) == "table" and ch.acts or {}) do
        if type(a) == "table" then total = total + clamp(a.sec, Share.MAX_SEC) end
      end
      list[#list + 1] = { i = i, ch = ch, named = ch.named and true or false, total = total }
    end
  end
  table.sort(list, function(a, b)
    if a.named ~= b.named then return a.named end
    if a.total ~= b.total then return a.total > b.total end
    return a.i < b.i
  end)
  local chars = {}
  for i = 1, math.min(#list, Share.MAX_CHARS) do chars[i] = list[i].ch end
  local text
  for _, cap in ipairs(FIT) do
    text = build(chars, p and p.names, math.min(cap, Share.MAX_ZONES))
    if #text <= Share.MAX_PARTS * Share.CHUNK then break end
  end
  return text
end

-- One "N" / "A" record, as { named, class, level, acts }, or nil when it breaks the rules.
local function readChar(rec)
  local role, class, lvl, tail = rec:match("^([NA])(%u*),(%d*)(.*)$")
  if not role then return nil end
  if class ~= "" and not CLASS_SET[class] then return nil end
  local level
  if lvl ~= "" then
    level = digits(lvl)
    if not level or level < 1 or level > Share.MAX_LEVEL then return nil end
  end
  local acts = {}
  if tail ~= "" then
    if tail:sub(1, 1) ~= "/" then return nil end
    for part in (tail:sub(2) .. "/"):gmatch("([^/]*)/") do
      local o = CODE_ACT[part:sub(1, 1)]
      if not o or acts[o] then return nil end
      local act
      for field in (part:sub(2) .. ","):gmatch("([^,]*),") do
        if not act then
          local s, c = field:match("^(%d+):(%d+)$")
          local sec, cu = digits(s), digits(c)
          if not (sec and cu) or sec > Share.MAX_SEC then return nil end
          act = { sec = sec, cu = cu, zones = {} }
        else
          local z, s, c = field:match("^([^:]*):([^:]*):([^:]*)$")
          z, s, c = zoneNumber(z), digits(s), digits(c)
          if not (z and s and c) or s > act.sec or act.zones[z] then return nil end
          local n = 0
          for _ in pairs(act.zones) do n = n + 1 end
          if n >= Share.MAX_ZONES then return nil end
          act.zones[z] = { sec = s, cu = c }
        end
      end
      acts[o] = act
    end
  end
  return { named = role == "N", class = class ~= "" and class or nil, level = level, acts = acts }
end

-- The update from its text: p as Share.Payload gives it, or nil when the whole update must go.
function Share.Decode(s)
  if type(s) ~= "string" or #s > Share.MAX_PARTS * MAX_MESSAGE then return nil end
  local p = { chars = {}, names = {} }
  if s == "" then return p end
  local count, names, named = 0, 0, false
  for rec in (s .. ";"):gmatch("([^;]*);") do
    count = count + 1
    if count > Share.MAX_CHARS + Share.MAX_NAMES then return nil end
    local kind = rec:sub(1, 1)
    if kind == "I" then
      local id, raw = rec:match("^I(%d+)=(.*)$")
      id = digits(id, MAX_ZONE_DIGITS)
      if not id or p.names[id] then return nil end
      names = names + 1
      if names > Share.MAX_NAMES then return nil end
      raw = unescape(raw)
      if not raw then return nil end
      p.names[id] = cleanName(raw)
    else
      local ch = readChar(rec)
      if not ch or #p.chars >= Share.MAX_CHARS then return nil end
      if ch.named then
        if named then return nil end
        named = true
      end
      p.chars[#p.chars + 1] = ch
    end
  end
  return p
end

-- The type-U messages that carry a payload: part i of n of update mid.
function Share.Parts(payload, client, id, mid)
  local n = math.max(1, math.ceil(#payload / Share.CHUNK))
  local out = {}
  for i = 1, n do
    local chunk = payload:sub((i - 1) * Share.CHUNK + 1, i * Share.CHUNK)
    out[i] = Share.VERSION .. "U" .. client .. id .. "," .. mid .. "," .. i .. "," .. n .. ":" .. chunk
  end
  return out
end

local KINDS = { hello = "H", stop = "S", check = "C" }

function Share.Message(kind, client, value)
  return Share.VERSION .. KINDS[kind] .. client .. tostring(value)
end

-- A received line as { kind, client, id, mid, i, n, chunk, nonce }, or nil when it isn't one of ours.
function Share.Parse(text)
  if type(text) ~= "string" or #text > MAX_MESSAGE then return nil end
  if text:sub(1, 1) ~= Share.VERSION then return nil end
  local t, client = text:sub(2, 2), text:sub(3, 3)
  if not client:find("^%a$") then return nil end
  if t == "C" then
    local nonce = digits(text:sub(4), 9)
    if not nonce then return nil end
    return { kind = "check", client = client, nonce = nonce }
  end
  local id = text:sub(4, 3 + Share.ID_LEN)
  if #id ~= Share.ID_LEN or not id:find(ALNUM) then return nil end
  local rest = text:sub(4 + Share.ID_LEN)
  if t == "H" or t == "S" then
    if rest ~= "" then return nil end
    return { kind = t == "H" and "hello" or "stop", client = client, id = id }
  end
  if t ~= "U" then return nil end
  local mid, i, n, at = rest:match("^,(%d+),(%d+),(%d+):()")
  if not mid or #mid > 4 or #i > 2 or #n > 2 then return nil end
  mid, i, n = tonumber(mid), tonumber(i), tonumber(n)
  if i < 1 or i > n or n > Share.MAX_PARTS then return nil end
  return { kind = "part", client = client, id = id, mid = mid, i = i, n = n, chunk = rest:sub(at) }
end

-- Keeps part m of an update under its sender, and returns the whole payload once every part is in.
-- buffers[key] = { n, parts, count, last }; the buffer whose last part is oldest goes when there are
-- more than MAX_PARTIALS. A one-part update comes straight back.
function Share.Join(buffers, from, m, now)
  if type(m) ~= "table" or m.kind ~= "part" then return nil end
  if m.n == 1 then return m.chunk end
  local key = tostring(from) .. ":" .. m.id .. ":" .. m.mid
  local buf = buffers[key]
  if not buf or buf.n ~= m.n then
    buf = { n = m.n, parts = {}, count = 0, last = now }
    buffers[key] = buf
    local total, oldest = 0, nil
    for k, b in pairs(buffers) do
      total = total + 1
      if k ~= key and (not oldest or b.last < buffers[oldest].last) then oldest = k end
    end
    if total > Share.MAX_PARTIALS and oldest then buffers[oldest] = nil end
  end
  if buf.parts[m.i] == nil then buf.count = buf.count + 1 end
  buf.parts[m.i] = m.chunk
  buf.last = now
  if buf.count < buf.n then return nil end
  buffers[key] = nil
  return table.concat(buf.parts, "", 1, buf.n)
end

-- Drops every buffer that has had no new part for JOIN_TIMEOUT.
function Share.Expire(buffers, now)
  for key, buf in pairs(buffers) do
    if now - buf.last >= Share.JOIN_TIMEOUT then buffers[key] = nil end
  end
end

-- A player id: ID_LEN characters of [A-Za-z0-9], each picked by random(1, 62).
function Share.NewID(random)
  local out = {}
  for i = 1, Share.ID_LEN do
    local k = random(1, #ALPHABET)
    out[i] = ALPHABET:sub(k, k)
  end
  return table.concat(out)
end

local function heardOf(peer) return type(peer) == "table" and tonumber(peer.heard) or 0 end

-- At most MAX_PEERS saved: over it, the oldest heard go, never `keep` (the one just heard).
local function capPeers(peers, keep)
  local n = 0
  for _ in pairs(peers) do n = n + 1 end
  local over = n - Share.MAX_PEERS
  if over <= 0 then return end
  local list = {}
  for id in pairs(peers) do
    if id ~= keep then list[#list + 1] = id end
  end
  table.sort(list, function(a, b)
    local ha, hb = heardOf(peers[a]), heardOf(peers[b])
    if ha ~= hb then return ha < hb end
    return a < b
  end)
  for i = 1, math.min(over, #list) do peers[list[i]] = nil end
end

-- Saved lines of other players: db.peers[id] = { name, heard, chars, names, from }.
-- An update replaces everything that player had. `from` is the character that sent it, as Comm read it
-- ("Name-Realm"); an update from that character under a new id drops its other ids (one character is one
-- player, and a new install or a second PC makes a new id). same(a, b) says whether two senders are one
-- character (Comm passes its SameName); without it, equal names are. A peer saved with no `from` (an
-- older save) is never taken for a sender's, and goes by age or the cap like any other.
function Share.Apply(db, id, name, p, now, from, same)
  local peers = db.peers
  if type(from) == "string" and from ~= "" then
    local base = from:match("^[^%-]*")
    for other, peer in pairs(peers) do
      local f = type(peer) == "table" and peer.from
      -- Only a name with the same start can be the same character; same() decides.
      if other ~= id and type(f) == "string" and f:sub(1, #base) == base then
        if (same and same(f, from)) or (not same and f == from) then peers[other] = nil end
      end
    end
  end
  peers[id] = { name = name, heard = now, chars = p.chars, names = p.names, from = from }
  capPeers(peers, id)
end

function Share.Stop(db, id)
  db.peers[id] = nil
end

-- Drops players not heard from for AGE. Runs at initial login only.
function Share.PrunePeers(db, now)
  for id, peer in pairs(db.peers) do
    if (peer.heard or 0) < now - Share.AGE then db.peers[id] = nil end
  end
end

function Share.Hide(db, id, name)
  db.hidden[id] = name
end

function Share.ShowHidden(db)
  for id in pairs(db.hidden) do db.hidden[id] = nil end
end

function Share.HiddenCount(db)
  local n = 0
  for _ in pairs(db.hidden) do n = n + 1 end
  return n
end
