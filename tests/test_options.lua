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
    load_addon(w.ns, "Coffer/Chars.lua")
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

test("options: a client's own coin letters, one letter or several bytes, in money, the coloured coin and the example", function()
  local keys = { "GOLD_AMOUNT_SYMBOL", "SILVER_AMOUNT_SYMBOL", "COPPER_AMOUNT_SYMBOL" }
  local saved = {}
  for _, k in ipairs(keys) do saved[k] = _G[k] end
  optionsWorld({ LARGE_NUMBER_SEPARATOR = "," }, function(w)
    local O, UI, F = w.ns.Options, w.ns.UI, w.ns.Format
    _G.GOLD_AMOUNT_SYMBOL, _G.SILVER_AMOUNT_SYMBOL, _G.COPPER_AMOUNT_SYMBOL = "G", "S", "K"
    eq(F.Money(1234567), "123G 45S 67K")
    eq(UI.Coin(1234567), "123|cffffd700G|r 45|cffc7c7cfS|r 67|cffeda55fK|r")
    eq(O.EntryText(O.SEPARATORS[3]), "Comma (12,345G)")
    _G.GOLD_AMOUNT_SYMBOL, _G.SILVER_AMOUNT_SYMBOL, _G.COPPER_AMOUNT_SYMBOL = "金", "银", "铜"
    eq(F.Money(1234567), "123金 45银 67铜")
    eq(UI.Coin(1234567), "123|cffffd700金|r 45|cffc7c7cf银|r 67|cffeda55f铜|r")
    eq(UI.Coin(-2500), "-25|cffc7c7cf银|r")
    eq(O.EntryText(O.SEPARATORS[3]), "Comma (12,345金)")
  end)
  for _, k in ipairs(keys) do _G[k] = saved[k] end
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

-- The page's controls. pageWorld wraps CreateFrame to record each widget's template, gives check
-- buttons a Text and SetChecked/GetChecked, and registers on the legacy API so the panel exists.
test("options: the clock is 12-hour when the game's clock is, until a choice is saved; realm time is off", function()
  optionsWorld({}, function(w)
    local O = w.ns.Options
    local had = _G.GetCVar
    local mode
    _G.GetCVar = function(name) if name == "timeMgrUseMilitaryTime" then return mode end end
    mode = "0"
    eq(O.Clock12({ settings = {} }), true)
    mode = "1"
    eq(O.Clock12({ settings = {} }), false)
    mode = nil
    eq(O.Clock12({ settings = {} }), false, "a client that doesn't say keeps 24-hour")
    mode = "0"
    eq(O.Clock12({ settings = { clock12 = false } }), false, "a saved choice wins")
    _G.GetCVar = function() error("unknown CVar") end
    eq(O.Clock12({ settings = {} }), false, "a client that errors on the setting keeps 24-hour")
    eq(O.RealmTime({ settings = {} }), false)
    eq(O.RealmTime({ settings = { realmTime = true } }), true)
    _G.GetCVar = had
  end)
end)

test("options: the game's clock is read again at login, once its settings have loaded", function()
  local had = _G.GetCVar
  local mode = "1"
  _G.GetCVar = function(name) if name == "timeMgrUseMilitaryTime" then return mode end end
  optionsWorld({}, function(w)
    eq(w.ns.clock.twelve, false)
    mode = "0"
    w:fire("PLAYER_ENTERING_WORLD", false, true)
    eq(w.ns.clock.twelve, true)
  end)
  _G.GetCVar = had
end)

test("options: setup applies the saved clock; a change applies it and refreshes the window", function()
  optionsWorld({}, function(w)
    eq(w.ns.clock, { twelve = true, realm = true })
    local n = 0
    w.ns.UI.Refresh = function() n = n + 1 end
    w.ns.Options.SetClock(w:db(), "clock12", false)
    eq({ w.ns.clock.twelve, w:db().settings.clock12, n }, { false, false, 1 })
    w.ns.Options.SetClock(w:db(), "realmTime", false)
    eq(w.ns.clock.realm, false)
  end, { db = { settings = { clock12 = true, realmTime = true } } })
end)

local function pageWorld(extra, fn, worldOpts)
  extra = extra or {}
  local base = S.GLOBALS.CreateFrame
  extra.InterfaceOptions_AddCategory = function() end
  extra.InterfaceOptionsFrame_OpenToCategory = function() end
  extra.CreateFrame = function(kind, name, parent, template)
    local f = base(kind, name)
    f.ckind, f.template = kind, template
    if extra.onFrame then extra.onFrame(f, name) end
    if template == "UICheckButtonTemplate" then
      f.Text = f:CreateFontString()
      f.checks, f.checked = {}, nil
      f.SetChecked = function(self, v) self.checks[#self.checks + 1] = v; self.checked = v end
      f.GetChecked = function(self) return self.checked end
    elseif kind == "DropdownButton" then
      f.SetupMenu = function(self, gen) self.menuFn = gen end
    end
    return f
  end
  local libs, hides, shows = {}, 0, 0
  libs["LibDataBroker-1.1"] = { NewDataObject = function(_, _, obj) return obj end }
  libs["LibDBIcon-1.0"] = { Register = function() end,
    Hide = function() hides = hides + 1 end, Show = function() shows = shows + 1 end }
  extra.LibStub = function(name) return libs[name] end
  optionsWorld(extra, function(w, said)
    w:db().minimap = w:db().minimap or {}
    w.ns.UI.SetupMinimap()
    fn(w, said, function() return hides, shows end)
  end, worldOpts)
end

local function radioRoot()
  local radios = {}
  return { CreateRadio = function(_, text, isSelected, onSelect)
    radios[#radios + 1] = { text = text, isSelected = isSelected, onSelect = onSelect }
  end }, radios
end

local function rowFor(O, key)
  for _, r in ipairs(O.rows) do if r.key == key then return r end end
end

test("panel: builds on first show; the minimap box is ticked by default", function()
  pageWorld({}, function(w)
    local O = w.ns.Options
    eq(O.check, nil)
    O.panel:Show()
    truthy(O.check, "built")
    eq(O.check.checks[#O.check.checks], true)
    eq(O.check.Text.text, "Show minimap button")
  end)
end)

test("panel: the minimap box shows and hides the button, and reads /coffer minimap on the next show", function()
  pageWorld({}, function(w, _, counts)
    local O = w.ns.Options
    O.panel:Show()
    O.check.GetChecked = function() return false end
    O.check.scripts.OnClick(O.check)
    eq(w:db().minimap.hide, true)
    local hides = counts()
    eq(hides, 1)
    w.ns.Events.Slash("minimap")  -- shows it again
    O.panel:Show()
    eq(O.check.checks[#O.check.checks], true)
    w.ns.Events.Slash("minimap")  -- hides it
    O.panel:Show()
    eq(O.check.checks[#O.check.checks], false)
  end)
end)

test("panel: the clock boxes show the clock in force and save a choice", function()
  pageWorld({}, function(w)
    local O = w.ns.Options
    O.panel:Show()
    eq(O.clock12.Text.text, "Use a 12-hour clock (9:05 PM)")
    eq(O.realmTime.Text.text, "Show realm time instead of this computer's")
    eq({ O.clock12.checked, O.realmTime.checked }, { false, false })
    O.clock12.GetChecked = function() return true end
    O.clock12.scripts.OnClick(O.clock12)
    eq({ w:db().settings.clock12, w.ns.clock.twelve, O.clock12.checked }, { true, true, true })
    O.realmTime.GetChecked = function() return true end
    O.realmTime.scripts.OnClick(O.realmTime)
    eq({ w:db().settings.realmTime, w.ns.clock.realm, O.realmTime.checked }, { true, true, true })
    w.ns.Options.SetClock(w:db(), "clock12", nil)
    w.ns.Options.SetClock(w:db(), "realmTime", nil)
  end)
end)

test("panel: the separator dropdown saves the choice and shows it", function()
  local xml = { GetTemplateInfo = function(n) if n == "WowStyle1DropdownTemplate" then return {} end end }
  pageWorld({ C_XMLUtil = xml }, function(w)
    local O = w.ns.Options
    O.panel:Show()
    eq(O.dropdown.ckind, "DropdownButton")
    eq(O.dropdown.template, "WowStyle1DropdownTemplate")
    local root, radios = radioRoot()
    O.dropdown.menuFn(O.dropdown, root)
    eq(#radios, 6)
    for i, entry in ipairs(O.SEPARATORS) do eq(radios[i].text, O.EntryText(entry)) end
    radios[3].onSelect()
    eq(w:db().settings.separator, ",")
    eq(radios[3].isSelected(), true)
    eq(radios[1].isSelected(), false)
  end)
end)

test("panel: the dropdown falls back to a MenuUtil menu, then to stepping", function()
  local root, radios = radioRoot()
  local owner
  local menu = { CreateContextMenu = function(o, gen) owner = o; gen(o, root) end }
  pageWorld({ MenuUtil = menu }, function(w)
    local O = w.ns.Options
    O.panel:Show()
    eq(O.dropdown.template, "UIPanelButtonTemplate")
    eq(O.dropdown.text, O.EntryText(O.SEPARATORS[1]))
    O.dropdown.scripts.OnClick(O.dropdown)
    truthy(owner == O.dropdown)
    eq(#radios, 6)
    radios[6].onSelect()
    eq(w:db().settings.separator, "'")
    eq(O.dropdown.text, O.EntryText(O.SEPARATORS[6]))
  end)
  pageWorld({}, function(w)
    local O = w.ns.Options
    O.panel:Show()
    eq(O.dropdown.template, "UIPanelButtonTemplate")
    O.dropdown.scripts.OnClick(O.dropdown)
    eq(w:db().settings.separator, "")
    eq(O.dropdown.text, O.EntryText(O.SEPARATORS[2]))
    for _ = 1, 4 do O.dropdown.scripts.OnClick(O.dropdown) end
    eq(w:db().settings.separator, "'")
    O.dropdown.scripts.OnClick(O.dropdown)  -- wraps to Game's own
    eq(w:db().settings.separator, nil)
    eq(O.dropdown.text, O.EntryText(O.SEPARATORS[1]))
  end)
end)

local function popupWorld(fn)
  local shown = {}
  local dialogs = {}
  pageWorld({ StaticPopupDialogs = dialogs, StaticPopup_Show = function(...) shown[#shown + 1] = { ... } end },
    function(w) fn(w, shown, dialogs) end)
end

local function seedOld(w)
  local d = w:db()
  d.chars["Old-Realm"] = {}
  d.sessions["old1"] = { char = "Old-Realm", startLabel = "x" }
end

test("panel: the logged-in character has no Delete; Delete asks, then removes the row and the data", function()
  popupWorld(function(w, shown, dialogs)
    seedOld(w)
    local O = w.ns.Options
    eq(next(dialogs), nil)  -- nothing defined until it is used
    O.panel:Show()
    eq(rowFor(O, "Mainy-Realm").delete.shown, false)
    local old = rowFor(O, "Old-Realm")
    eq(old.delete.shown, true)
    old.delete.scripts.OnClick(old.delete)
    eq(#shown, 1)
    eq(shown[1][1], "COFFER_DELETE_CHARACTER")
    eq(shown[1][2], "Old-Realm")
    eq(shown[1][3], nil)
    eq(shown[1][4], "Old-Realm")
    local dlg = dialogs.COFFER_DELETE_CHARACTER
    eq(dlg.button1, "Delete")
    eq(dlg.button2, "Cancel")
    eq(dlg.hideOnEscape, true)
    eq(dlg.timeout, 0)
    eq(dlg.whileDead, true)
    eq(dlg.showAlert, true)
    truthy(dlg.text:find("%%s"), "names the character")
    eq(w:db().chars["Old-Realm"] ~= nil, true)
    dlg.OnAccept(nil, "Old-Realm")
    eq(w:db().chars["Old-Realm"], nil)
    eq(w:db().sessions.old1, nil)
    eq(rowFor(O, "Old-Realm"), nil)
    truthy(rowFor(O, "Mainy-Realm"))
  end)
end)

test("panel: with no StaticPopup_Show, Delete deletes nothing", function()
  pageWorld({}, function(w)
    seedOld(w)
    local O = w.ns.Options
    O.panel:Show()
    local old = rowFor(O, "Old-Realm")
    old.delete.scripts.OnClick(old.delete)
    eq(w:db().chars["Old-Realm"] ~= nil, true)
    eq(O.DeleteCharacter("Mainy-Realm"), false)
    eq(O.DeleteCharacter("Nobody-Realm"), false)
  end)
end)

test("panel: deleting the character the window shows puts it back on This character", function()
  pageWorld({}, function(w)
    seedOld(w)
    local O, UI = w.ns.Options, w.ns.UI
    w:db().ui = { who = "Old-Realm" }
    UI.state.who, UI.state.sessionID = "Old-Realm", "old1"
    O.panel:Show()
    eq(O.DeleteCharacter("Old-Realm"), true)
    eq(UI.state.who, "me")
    eq(UI.state.sessionID, nil)
    eq(w:db().ui.who, "me")
  end)
end)

test("panel: the reset button resets the window", function()
  pageWorld({}, function(w)
    w:db().ui = { w = 700 }
    local O = w.ns.Options
    O.panel:Show()
    O.resetButton.scripts.OnClick(O.resetButton)
    eq(w:db().ui, nil)
  end)
end)

test("panel: without a minimap button the box is disabled", function()
  local disabled = 0
  local base = S.GLOBALS.CreateFrame
  optionsWorld({
    InterfaceOptions_AddCategory = function() end,
    InterfaceOptionsFrame_OpenToCategory = function() end,
    CreateFrame = function(kind, name, parent, template)
      local f = base(kind, name)
      if template == "UICheckButtonTemplate" then
        f.Text = f:CreateFontString()
        f.Disable = function() disabled = disabled + 1 end
      end
      return f
    end,
  }, function(w)
    w.ns.Options.panel:Show()
    eq(disabled, 1)
  end)
end)

test("panel: deleting a character the saved window choice names, before the window opens", function()
  pageWorld({}, function(w)
    seedOld(w)
    local UI = w.ns.UI
    w:db().ui = { who = "Old-Realm" }
    eq(UI.state.who, "me")
    eq(w.ns.Options.DeleteCharacter("Old-Realm"), true)
    eq(w:db().ui.who, "me")
    UI.Toggle()
    eq(UI.state.who, "me")
  end)
end)

test("panel: Register hides a panel that starts shown, and OnRefresh builds the page", function()
  pageWorld({ onFrame = function(f, name)
    if name == "CofferOptionsPanel" then f.shown = true end  -- the real CreateFrame shows frames
  end }, function(w)
    local O = w.ns.Options
    eq(O.panel:IsShown(), false)
    eq(O.check, nil)
    truthy(rawget(O.panel, "OnRefresh"), "OnRefresh")
    O.panel.OnRefresh(O.panel)
    truthy(O.check, "built by OnRefresh")
    O.panel.OnRefresh(O.panel)  -- again: built once
  end)
end)

test("panel: the list's content width follows its scroll frame's own size change", function()
  pageWorld({}, function(w)
    local O = w.ns.Options
    O.panel:Show()
    truthy(O.scroll.scripts.OnSizeChanged, "scroll frame hook")
    O.scroll.scripts.OnSizeChanged(O.scroll, 512, 300)
    eq(O.content.width, 512)
  end)
end)

test("panel: with no character key nothing can be deleted", function()
  popupWorld(function(w, shown)
    seedOld(w)
    local O = w.ns.Options
    w.ns.state.charKey = nil
    O.panel:Show()
    for _, r in ipairs(O.rows) do
      if r.frame:IsShown() then eq(r.delete.shown, false) end
    end
    eq(O.DeleteCharacter("Old-Realm"), false)
    eq(w:db().chars["Old-Realm"] ~= nil, true)
  end)
end)

-- A label that keeps its colour as the game does: GetTextColor returns the last one set, starting
-- from the template's colour.
local function colouredLabels(r, g, b)
  return { onFrame = function(f)
    local make = f.CreateFontString
    f.CreateFontString = function(self, ...)
      local s = make(self, ...)
      s.colors, s.color = {}, { r, g, b }
      s.GetTextColor = function(fs) return fs.color[1], fs.color[2], fs.color[3], 1 end
      s.SetTextColor = function(fs, cr, cg, cb)
        fs.color = { cr, cg, cb }
        fs.colors[#fs.colors + 1] = fs.color
      end
      return s
    end
  end }
end

test("panel: the minimap label is grey while its box is disabled, its own colour when enabled", function()
  pageWorld(colouredLabels(1, 0.82, 0), function(w)
    local O = w.ns.Options
    w.ns.UI.MinimapShown = function() return nil end
    O.panel:Show()
    local label = O.check.Text
    O.RefreshPanel()
    eq(label.colors[#label.colors], { 0.5, 0.5, 0.5 })
    w.ns.UI.MinimapShown = function() return true end
    O.RefreshPanel()
    eq(label.colors[#label.colors], { 1, 0.82, 0 })
  end)
end)

test("panel: a minimap label with no colour to read goes back to the game's gold", function()
  pageWorld({}, function(w)
    local O = w.ns.Options
    w.ns.UI.MinimapShown = function() return nil end
    O.panel:Show()
    local label = O.check.Text
    local colors = {}
    label.SetTextColor = function(_, r, g, b) colors[#colors + 1] = { r, g, b } end
    O.RefreshPanel()
    eq(colors[#colors], { 0.5, 0.5, 0.5 })
    w.ns.UI.MinimapShown = function() return true end
    O.RefreshPanel()
    eq(colors[#colors], { 1, 0.82, 0 })
  end)
end)

test("panel: the delete dialog sets preferredIndex", function()
  popupWorld(function(w, shown, dialogs)
    seedOld(w)
    w.ns.Options.ConfirmDelete("Old-Realm")
    eq(dialogs.COFFER_DELETE_CHARACTER.preferredIndex, 3)
  end)
end)

test("panel: the delete dialog says your other characters' sales stay, older ones go, and the alt goes", function()
  popupWorld(function(w, shown, dialogs)
    seedOld(w)
    w.ns.Options.ConfirmDelete("Old-Realm")
    local text = dialogs.COFFER_DELETE_CHARACTER.text
    truthy(text:find("What your other characters sold stays with them", 1, true), "sold credit stays")
    truthy(text:find("older sales", 1, true), "older sales go")
    truthy(text:find("alt list", 1, true), "alt list")
  end)
end)

-- The sharing box, who gets it, and hidden players.
local function enableRecording(f) f.SetEnabled = function(self, v) self.enabled = v end end

local SHARE_LINE = "Sends your characters' class, level and 30-day time and gold for each farming activity and "
  .. "zone to your guild and online friends who use Coffer. Never your gold, your items or your alts' names."
local TRIAL = "Trial and Veteran accounts can't send addon messages, so this account can't share."

local function click(box, state)
  box.GetChecked = function() return state end
  box.scripts.OnClick(box)
end

test("options: the sharing box shows and toggles sharing, and the route boxes can be set either way", function()
  pageWorld({ onFrame = enableRecording }, function(w)
    local O = w.ns.Options
    O.panel:Show()
    eq(O.shareCheck.Text.text, "Share my farming rates on the leaderboard")
    eq(O.shareLine.text, SHARE_LINE)
    eq(O.shareCheck.checked, false)
    eq(O.shareCheck.enabled, true)
    local want = { guild = "With my guild", friends = "With my friends", bnet = "With my Battle.net friends" }
    for kind, text in pairs(want) do
      local box = O.routeChecks[kind]
      eq(box.Text.text, text)
      eq(box.checked, true, kind .. " shows Comm.Route")
      eq(box.enabled, true, kind .. " can be changed while sharing is off")
    end
    -- With sharing off, a box only saves the setting, so you can pick who gets it before sharing.
    click(O.routeChecks.friends, false)
    eq(w:db().settings.shareFriends, false)
    eq(O.routeChecks.friends.checked, false)
    eq(w.ns.Comm.Route("friends"), false)
    eq(w:db().settings.share, nil, "sharing stays off")
    click(O.shareCheck, true)
    eq(w:db().settings.share, true)
    eq(O.shareCheck.checked, true)
    for kind in pairs(want) do eq(O.routeChecks[kind].enabled, true) end
    eq(O.routeChecks.friends.checked, false, "turning sharing on keeps what you set")
    click(O.routeChecks.bnet, false)
    eq(w:db().settings.shareBnet, false)
    click(O.shareCheck, false)
    eq(w:db().settings.share, false)
    eq(O.shareCheck.checked, false)
    eq(O.routeChecks.friends.checked, false, "a route keeps its saved value while sharing is off")
    eq(O.routeChecks.guild.enabled, true)
    click(O.routeChecks.friends, true)
    eq(w:db().settings.shareFriends, true)
    eq(O.routeChecks.friends.checked, true)
  end)
end)

test("options: on a trial account the sharing box is disabled and the line says why", function()
  pageWorld({ onFrame = enableRecording }, function(w)
    w.api.IsTrialAccount = function() return true end
    local O = w.ns.Options
    O.panel:Show()
    eq(O.shareCheck.enabled, false)
    eq(O.shareCheck.checked, false)
    eq(O.shareLine.text, TRIAL)
    eq(O.routeChecks.guild.enabled, false)
    click(O.shareCheck, true)
    eq(w:db().settings.share, nil)
    eq(O.shareCheck.checked, false)
    w.api.IsTrialAccount = function() return false end
    O.RefreshPanel()
    eq(O.shareCheck.enabled, true)
    eq(O.shareLine.text, SHARE_LINE)
  end)
end)

test("options: hidden players are counted and shown again", function()
  pageWorld({ onFrame = enableRecording }, function(w)
    local O = w.ns.Options
    O.panel:Show()
    eq(O.hiddenLabel.text, "Hidden players: 0")
    eq(O.hiddenButton.text, "Show them again")
    eq(O.hiddenButton.enabled, false)
    w:db().hidden = { AbCdEfGh12 = "Bob", ZyXwVuTs98 = "Cy" }
    O.RefreshPanel()
    eq(O.hiddenLabel.text, "Hidden players: 2")
    eq(O.hiddenButton.enabled, true)
    O.hiddenButton.scripts.OnClick(O.hiddenButton)
    eq(w.ns.Share.HiddenCount(w:db()), 0)
    eq(O.hiddenLabel.text, "Hidden players: 0")
    eq(O.hiddenButton.enabled, false)
  end)
end)

test("options: the new controls leave the reset button where it was, below the realm-time box", function()
  pageWorld({}, function(w)
    local O = w.ns.Options
    O.panel:Show()
    -- x offsets down the chain: the box under realm time, its line, the first route box, the rest, hidden players
    local x = O.shareCheck.anchor.x + O.shareLine.anchor.x + O.routeChecks.guild.anchor.x
      + O.routeChecks.friends.anchor.x + O.routeChecks.bnet.anchor.x + O.hiddenLabel.anchor.x
    eq(x, 4, "Hidden players sits where the reset button did, 4 right of the realm-time box")
    eq(O.resetButton.anchor.x, 0)
  end)
end)
