-- The settings page's registration, opening and the separator setting, against the stub frame API.
require("fake_wow")

local S = require("frame_stub")

-- Runs fn(w, said) with a logged-in world whose Query, UI and Options are loaded, the frame
-- globals set, and `extra` globals set (a nil value clears one); every _G key touched is restored.
local function optionsWorld(extra, fn, worldOpts)
  extra = extra or {}
  local keys = { "Settings", "InterfaceOptions_AddCategory", "InterfaceOptionsFrame_OpenToCategory",
                 "InCombatLockdown", "LARGE_NUMBER_SEPARATOR", "CofferOptionsPanel" }
  local saved = {}
  for _, k in ipairs(keys) do saved[k] = _G[k]; _G[k] = extra[k] end
  S.withFrameApi(function()
    local w = new_world(worldOpts)
    load_addon(w.ns, "Coffer/Query.lua")
    load_addon(w.ns, "Coffer/UI.lua")
    load_addon(w.ns, "Coffer/Options.lua")
    local said = {}
    w.api.DEFAULT_CHAT_FRAME = { AddMessage = function(_, m) said[#said + 1] = m end }
    w:login()
    fn(w, said)
  end, extra)
  for _, k in ipairs(keys) do _G[k] = saved[k] end
end

test("options: separator follows the game's own, a saved choice, or none", function()
  optionsWorld({ LARGE_NUMBER_SEPARATOR = "." }, function(w)
    local O = w.ns.Options
    eq(O.Separator({ settings = {} }), ".")
    eq(O.Separator({ settings = { separator = "" } }), "")
    eq(O.EntryText(O.SEPARATORS[3]), "Comma (12,345g)")
    eq(O.EntryText(O.SEPARATORS[1]), "Game's own (12.345g)")
    _G.LARGE_NUMBER_SEPARATOR = nil
    eq(O.Separator({ settings = {} }), "")
    _G.LARGE_NUMBER_SEPARATOR = ","
    eq(O.EntryText(O.SEPARATORS[1]), "Game's own (12,345g)")
  end)
end)

test("options: setup applies the saved separator; a change refreshes the window", function()
  optionsWorld({}, function(w)
    eq(w.ns.Format.Money(12340000), "1'234g")
    local n = 0
    w.ns.UI.Refresh = function() n = n + 1 end
    w.ns.Options.SetSeparator(w:db(), ",")
    eq(w.ns.Format.Money(12340000), "1,234g")
    eq(w:db().settings.separator, ",")
    eq(n, 1)
    w.ns.Options.SetSeparator(w:db(), nil)
    eq(w:db().settings.separator, nil)
    eq(w.ns.Format.Money(12340000), "1234g")
  end, { db = { settings = { separator = "'" } } })
end)

test("options: registers on the Settings API and opens to its category", function()
  local registered, added, opened = {}, nil, nil
  local settings = {
    RegisterCanvasLayoutCategory = function(frame, name)
      registered.frame, registered.name = frame, name
      return { GetID = function() return 77 end }
    end,
    RegisterAddOnCategory = function(cat) added = cat end,
    OpenToCategory = function(id) opened = id end,
  }
  optionsWorld({ Settings = settings }, function(w)
    local O = w.ns.Options
    eq(registered.name, "Coffer")
    truthy(registered.frame == O.panel, "the panel is registered")
    truthy(added == O.category, "the category is added to the AddOns list")
    eq(O.mode, "settings")
    eq(O.panel.name, "Coffer")
    truthy(O.Available())
    eq(O.Open(), true)
    eq(opened, 77)
  end)
end)

test("options: falls back to InterfaceOptions on an older client", function()
  local added, opens = nil, 0
  optionsWorld({
    InterfaceOptions_AddCategory = function(panel) added = panel end,
    InterfaceOptionsFrame_OpenToCategory = function(panel) opens = opens + 1; eq(panel, added) end,
  }, function(w)
    local O = w.ns.Options
    eq(O.mode, "legacy")
    eq(added.name, "Coffer")
    eq(O.Open(), true)
    eq(opens, 2)
  end)
end)

test("options: with neither, settings are unavailable and say so", function()
  optionsWorld({}, function(w, said)
    eq(w.ns.Options.mode, nil)
    eq(w.ns.Options.Available(), false)
    w.ns.Events.Slash("settings")
    eq(said[#said], "Coffer: settings aren't available on this client.")
  end)
end)

test("options: never opens in combat", function()
  local opened = false
  optionsWorld({
    Settings = {
      RegisterCanvasLayoutCategory = function() return { GetID = function() return 1 end } end,
      RegisterAddOnCategory = function() end,
      OpenToCategory = function() opened = true end,
    },
    InCombatLockdown = function() return true end,
  }, function(w, said)
    eq(w.ns.Options.Open(), false)
    eq(opened, false)
    eq(said[#said], "Coffer: settings can't open in combat.")
  end)
end)

test("options: a partial Settings API is not used; no error, and it says unavailable", function()
  optionsWorld({ Settings = { RegisterCanvasLayoutCategory = function() error("must not register") end,
                              RegisterAddOnCategory = function() end } }, function(w, said)
    eq(w.ns.Options.mode, nil)
    eq(w.ns.Options.Open(), false)
    eq(said[#said], "Coffer: settings aren't available on this client.")
  end)
end)

test("options: a legacy client missing its open function is unavailable", function()
  optionsWorld({ InterfaceOptions_AddCategory = function() error("must not register") end }, function(w, said)
    eq(w.ns.Options.mode, nil)
    eq(w.ns.Options.Open(), false)
    eq(said[#said], "Coffer: settings aren't available on this client.")
  end)
end)

test("options: a partial Settings API falls back to a complete legacy one", function()
  optionsWorld({ Settings = { RegisterCanvasLayoutCategory = function() error("no") end },
                 InterfaceOptions_AddCategory = function() end,
                 InterfaceOptionsFrame_OpenToCategory = function() end }, function(w)
    eq(w.ns.Options.mode, "legacy")
  end)
end)

test("options: registers only once", function()
  local n = 0
  optionsWorld({ InterfaceOptions_AddCategory = function() n = n + 1 end,
                 InterfaceOptionsFrame_OpenToCategory = function() end }, function(w)
    eq(w.ns.Options.Register(), "legacy")
    eq(n, 1)
  end)
end)

test("options: the panel builds its widgets once, on first show", function()
  optionsWorld({ InterfaceOptions_AddCategory = function() end,
                 InterfaceOptionsFrame_OpenToCategory = function() end }, function(w)
    local O = w.ns.Options
    local built, refreshed = 0, 0
    O.Build = function() built = built + 1 end
    O.RefreshPanel = function() refreshed = refreshed + 1 end
    O.panel:Show()
    O.panel:Show()
    eq(built, 1)
    eq(refreshed, 2)
  end)
end)

test("slash: settings, options and config open the panel", function()
  optionsWorld({}, function(w)
    local n = 0
    w.ns.Options.Open = function() n = n + 1 end
    w.ns.Events.Slash("settings")
    w.ns.Events.Slash("options")
    w.ns.Events.Slash("config")
    eq(n, 3)
  end)
end)
