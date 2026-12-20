-- A fake social layer for the leaderboard tests: addon messages, the guild roster, character friends
-- and Battle.net friends, joined to fake_wow worlds. Every send is recorded in w.sent and delivered at
-- once, through the receiving world's own w:fire. Use after require("fake_wow").

function social_bus()
  local bus = { worlds = {}, online = {}, guildEcho = false }

  -- The name chat writes a world's character with: Name-Realm, or with opts.surname (WoW: Forever)
  -- "Name Surname", which is also the only name a whisper reaches.
  local function fullName(w)
    if w.social and w.social.surname then return w.name .. " " .. w.social.surname end
    return w.name .. "-" .. w.realm
  end

  local function matches(w, name)
    if w.social and w.social.surname then return name == fullName(w) end
    return name == fullName(w) or name == w.name
  end

  local function worldNamed(name)
    for _, o in ipairs(bus.worlds) do
      if matches(o, name) then return o end
    end
  end

  function bus:join(w, opts)
    opts = opts or {}
    w.social, w.sent, w.prefixes = opts, {}, {}
    w.rosterOn = (opts.rosterDelay or 0) == 0
    bus.worlds[#bus.worlds + 1] = w
    local api = w.api

    local function result(chatType, target)
      local r = opts.result
      if r == nil then return 0 end
      if type(r) == "function" then return r(chatType, target) end
      return r
    end

    local function delivers(r) return type(r) ~= "number" or r == 0 end

    api.C_ChatInfo = {
      RegisterAddonMessagePrefix = function(prefix)
        w.prefixes[prefix] = true
        return 0
      end,
      SendAddonMessage = function(prefix, text, chatType, target)
        w.sent[#w.sent + 1] = { via = "addon", prefix = prefix, text = text, chatType = chatType, target = target }
        local r = result(chatType, target)
        if delivers(r) then
          if chatType == "GUILD" then
            for _, o in ipairs(bus.worlds) do
              if o.social.guild and o.social.guild == opts.guild and (o ~= w or bus.guildEcho) then
                o:fire("CHAT_MSG_ADDON", prefix, text, "GUILD", fullName(w))
              end
            end
          elseif chatType == "WHISPER" then
            local o = worldNamed(target)
            if o then o:fire("CHAT_MSG_ADDON", prefix, text, "WHISPER", fullName(w)) end
          end
        end
        return r
      end,
    }
    if opts.lockdown ~= nil then
      api.C_ChatInfo.InChatMessagingLockdown = function() return opts.lockdown end
    end

    -- The guild roster: this world's guild, every joined world in it, and opts.roster's extra names.
    api.IsInGuild = function() return opts.guild ~= nil end
    local function roster()
      local list = {}
      if not opts.guild or not w.rosterOn then return list end
      for _, o in ipairs(bus.worlds) do
        if o.social.guild == opts.guild then list[#list + 1] = fullName(o) end
      end
      for _, n in ipairs(opts.roster or {}) do list[#list + 1] = n end
      return list
    end
    api.GetNumGuildMembers = function()
      local n = #roster()
      local online = opts.online or math.min(n, 1)
      return n, online, online
    end
    api.GetGuildRosterInfo = function(i) return roster()[i] end
    api.C_GuildInfo = {
      GuildRoster = function()
        w.rosterRequests = (w.rosterRequests or 0) + 1
        local delay = opts.rosterDelay or 0
        if delay == 0 then
          w.rosterOn = true
          w:fire("GUILD_ROSTER_UPDATE")
        else
          api.C_Timer.After(delay, function()
            w.rosterOn = true
            w:fire("GUILD_ROSTER_UPDATE")
          end)
        end
      end,
    }

    -- Character friends: connected while a world of that name is joined and bus.online[name] ~= false.
    local friends = opts.friends or {}
    api.C_FriendList = {
      GetNumFriends = function() return #friends end,
      GetFriendInfoByIndex = function(i)
        local name = friends[i]
        if not name then return nil end
        return { name = name, connected = worldNamed(name) ~= nil and bus.online[name] ~= false }
      end,
    }

    -- Battle.net friends: one game account each.
    local bnet = opts.bnet or {}
    local function account(b)
      return {
        gameAccountID = b.id, clientProgram = b.client or "WoW", wowProjectID = b.project,
        characterName = b.name, realmName = b.realm,
        isOnline = b.online ~= false and bus.online[b.name] ~= false,
      }
    end
    api.BNGetNumFriends = function() return #bnet, #bnet end
    api.BNET_CLIENT_WOW = "WoW"
    api.WOW_PROJECT_ID = opts.project
    api.C_BattleNet = {
      GetFriendNumGameAccounts = function(i) return bnet[i] and 1 or 0 end,
      GetFriendGameAccountInfo = function(i, j)
        if bnet[i] and j == 1 then return account(bnet[i]) end
      end,
      GetGameAccountInfoByID = function(id)
        for _, b in ipairs(bnet) do
          if b.id == id then return account(b) end
        end
      end,
    }
    local function sendGameData(id, prefix, text)
      w.sent[#w.sent + 1] = { via = "bn", prefix = prefix, text = text, target = id }
      for _, o in ipairs(bus.worlds) do
        if o.social.id == id then o:fire("BN_CHAT_MSG_ADDON", prefix, text, "WHISPER", opts.id) end
      end
    end
    if opts.bnLegacy then api.BNSendGameData = sendGameData else api.C_BattleNet.SendGameData = sendGameData end

    if opts.trial ~= nil then api.IsTrialAccount = function() return opts.trial end end
    if opts.veteran ~= nil then api.IsVeteranTrialAccount = function() return opts.veteran end end
    if opts.surname then
      -- Forever: the name and the surname as two values, and no realm anywhere.
      local unitName = api.UnitName
      api.UnitName = function(unit)
        if unit == "player" then return w.name, opts.surname end
        return unitName(unit)
      end
      api.GetRealmName = function() return "" end
    end
    api.GetBuildInfo = function() return "1.0.0", "1", "Jan 1 2000", opts.interface or 11509 end
    api.GetNormalizedRealmName = function()
      if opts.home ~= nil then return opts.home end
      return w.realm
    end
    return w
  end

  function bus:wait(dt)
    for _, w in ipairs(bus.worlds) do w:wait(dt) end
  end

  return bus
end
