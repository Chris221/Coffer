local _, ns = ...

-- Coffer's page in the game's Options -> AddOns list: registration, opening, and the thousands
-- separator. Registered at ADDON_LOADED (nothing is built when the file loads); the widgets are
-- built on the page's first show. Reads the game through _G, like UI.lua.
local Options = {}
ns.Options = Options
local L = ns.L

-- The dropdown's entries, in order. A nil sep (Game's own) follows LARGE_NUMBER_SEPARATOR. The words
-- are looked up when the entry is shown (EntryText), never here.
Options.SEPARATORS = {
  { key = "game" },
  { key = "none", sep = "" },
  { key = "comma", sep = "," },
  { key = "period", sep = "." },
  { key = "space", sep = " " },
  { key = "apostrophe", sep = "'" },
}

-- What the game groups digits with; "" when the client has none.
function Options.GameSeparator()
  local sep = _G.LARGE_NUMBER_SEPARATOR
  if type(sep) == "string" then return sep end
  return ""
end

-- The separator in force: the saved choice, else the game's own.
function Options.Separator(db)
  local saved = db and db.settings and db.settings.separator
  if saved ~= nil then return saved end
  return Options.GameSeparator()
end

-- "Comma (12,345g)": the label, then 12345 grouped with that entry's separator, in the client's gold letter.
function Options.EntryText(entry)
  local sep = entry.sep
  if sep == nil then sep = Options.GameSeparator() end
  local example = "12" .. sep .. "345" .. ns.Format.CoinLetters()
  local key = entry.key
  if key == "none" then return L("None ({example})", { example = example }) end
  if key == "comma" then return L("Comma ({example})", { example = example }) end
  if key == "period" then return L("Period ({example})", { example = example }) end
  if key == "space" then return L("Space ({example})", { example = example }) end
  if key == "apostrophe" then return L("Apostrophe ({example})", { example = example }) end
  return L("Game's own ({example})", { example = example })
end

-- Save a choice (nil = Game's own), hand it to Format, and redraw the window if it is built.
function Options.SetSeparator(db, sep)
  db.settings.separator = sep
  ns.Format.SetSeparator(Options.Separator(db))
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

local function db() return ns.Events and ns.Events.db() end

-- The clock. 12-hour, until set, follows the game's own clock (its 24-hour mode off); a client that
-- doesn't say keeps 24-hour, as Coffer always showed. Realm time is off until set.
function Options.GameClock12()
  local get = (_G.C_CVar and _G.C_CVar.GetCVar) or _G.GetCVar
  if not get then return false end
  local ok, v = pcall(get, "timeMgrUseMilitaryTime")
  return ok and (v == "0" or v == 0)
end

function Options.Clock12(d)
  local saved = d and d.settings and d.settings.clock12
  if saved ~= nil then return saved end
  return Options.GameClock12()
end

function Options.RealmTime(d)
  return (d and d.settings and d.settings.realmTime) == true
end

function Options.ApplyClock(d)
  ns.clock.twelve, ns.clock.realm = Options.Clock12(d) and true or false, Options.RealmTime(d)
end

-- Save one clock choice (field "clock12" or "realmTime"), apply it, and redraw the window.
function Options.SetClock(d, field, value)
  d.settings = d.settings or {}
  d.settings[field] = value
  Options.ApplyClock(d)
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

-- The dropdown entry the saved choice names (Game's own when none, or one no longer in the list).
local function currentEntry(d)
  local saved = d and d.settings and d.settings.separator
  if saved ~= nil then
    for _, entry in ipairs(Options.SEPARATORS) do
      if entry.sep == saved then return entry end
    end
  end
  return Options.SEPARATORS[1]
end

local function chooseEntry(entry)
  local d = db()
  if not d then return end
  d.settings = d.settings or {}
  Options.SetSeparator(d, entry.sep)
  Options.RefreshPanel()
end

-- The six radios, for the template dropdown and for the MenuUtil menu.
local function fillMenu(root)
  for _, entry in ipairs(Options.SEPARATORS) do
    root:CreateRadio(Options.EntryText(entry), function() return currentEntry(db()) == entry end,
      function() chooseEntry(entry) end)
  end
end

-- Delete one character's records, then put the window and the page right. False when it refuses
-- (the logged-in or an unknown character).
function Options.DeleteCharacter(key)
  local d = db()
  if not (d and ns.Chars) then return false end
  -- Without the logged-in key nothing says which character must stay.
  local current = ns.state and ns.state.charKey
  if current == nil then return false end
  if not ns.Chars.Delete(d, key, current) then return false end
  if ns.UI and ns.UI.ForgetCharacter then ns.UI.ForgetCharacter(key) end
  Options.RefreshPanel()
  return true
end

-- A sale counts in the session it is sold in (Sessions.Target), so what your other characters sold
-- stays with them; older sales, counted where the items were picked up, go with the character.
-- Chars.Delete drops the alt too.
-- The text keeps one %s for the game to put the character's name in.
local function deleteText()
  return L("Delete all of Coffer's data for {name}?\nIts sessions and totals leave All characters too. What your other characters sold stays with them, except older sales Coffer counted where the items were picked up, which go with it. It also leaves your alt list. This can't be undone.", { name = "%s" })
end

-- Ask before deleting. Without StaticPopup_Show nothing is deleted.
function Options.ConfirmDelete(key)
  local show, dialogs = _G.StaticPopup_Show, _G.StaticPopupDialogs
  if not (show and dialogs) then return end
  if not dialogs.COFFER_DELETE_CHARACTER then
    dialogs.COFFER_DELETE_CHARACTER = {
      text = deleteText(),
      button1 = L("Delete"),
      button2 = L("Cancel"),
      OnAccept = function(_, data) Options.DeleteCharacter(data) end,
      hideOnEscape = true,
      timeout = 0,
      whileDead = true,
      showAlert = true,
      preferredIndex = 3,  -- keeps the popup off the slots other addons' popups can taint
    }
  end
  show("COFFER_DELETE_CHARACTER", key, nil, key)
end

local ROW_H = 24
local LABEL_GOLD = { 1, 0.82, 0 }  -- GameFontNormal's gold, when the label's colour can't be read

-- A button no narrower than today's width and wide enough for its (translated) text.
local function fitWidth(button, minWidth)
  if ns.UI and ns.UI.FitWidth then ns.UI.FitWidth(button, minWidth) end
end

local function addonVersion()
  local get = (_G.C_AddOns and _G.C_AddOns.GetAddOnMetadata) or _G.GetAddOnMetadata
  return get and get("Coffer", "Version") or nil
end

local function buildCheck(panel)
  local check = _G.CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  check:SetPoint("TOPLEFT", 16, -52)
  local label = check.Text or check.text
  if not label then
    label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", check, "RIGHT", 4, 0)
  end
  label:SetText(L("Show minimap button"))
  Options.checkLabel = label
  -- The label's own colour, to put back when the box is enabled again after being greyed.
  local r, g, b
  if label.GetTextColor then r, g, b = label:GetTextColor() end
  Options.checkColor = r and { r, g, b } or LABEL_GOLD
  check:SetScript("OnClick", function(self)
    if ns.UI and ns.UI.SetMinimapShown then ns.UI.SetMinimapShown(self:GetChecked() and true or false) end
    Options.RefreshPanel()
  end)
  return check
end

-- A box for one clock choice, saved as settings[field].
local function clockCheck(panel, text, field)
  local check = _G.CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  local label = check.Text or check.text
  if not label then
    label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", check, "RIGHT", 4, 0)
  end
  label:SetText(text)
  check.label = label
  check:SetScript("OnClick", function(self)
    local d = db()
    if not d then return end
    Options.SetClock(d, field, self:GetChecked() and true or false)
    Options.RefreshPanel()
  end)
  return check
end

-- A box with its own label and click.
local function plainCheck(panel, text, onClick)
  local check = _G.CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
  local label = check.Text or check.text
  if not label then
    label = check:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    label:SetPoint("LEFT", check, "RIGHT", 4, 0)
  end
  label:SetText(text)
  -- The label's own colour, to put back when the box is enabled again after being greyed.
  local r, g, b
  if label.GetTextColor then r, g, b = label:GetTextColor() end
  check.cofferLabel, check.cofferColor = label, r and { r, g, b } or LABEL_GOLD
  check:SetScript("OnClick", onClick)
  return check
end

-- Enable or grey a control; a label is greyed with its box, and gets its own colour back.
local function setEnabled(control, on)
  if control.SetEnabled then
    control:SetEnabled(on)
  elseif on then
    control:Enable()
  else
    control:Disable()
  end
  local label = rawget(control, "cofferLabel")
  if label and label.SetTextColor then
    if on then
      local c = rawget(control, "cofferColor") or LABEL_GOLD
      label:SetTextColor(c[1], c[2], c[3])
    else
      label:SetTextColor(0.5, 0.5, 0.5)
    end
  end
end

-- The three route boxes, in order: the key and the line, looked up when the page is built.
local function routeBoxes()
  return {
    { "guild", L("With my guild") },
    { "friends", L("With my friends") },
    { "bnet", L("With my Battle.net friends") },
  }
end

-- The sharing box, the line under it, who gets it, and hidden players.
local function buildSharing(panel)
  local CreateFrame = _G.CreateFrame
  Options.shareCheck = plainCheck(panel, L("Share my farming rates on the leaderboard"), function(self)
    -- SetSharing refreshes the window and this page; a refusal (Trial) changes nothing, so put the box back.
    if ns.Comm then ns.Comm.SetSharing(self:GetChecked() and true or false) end
    Options.RefreshPanel()
  end)
  Options.shareCheck:SetPoint("TOPLEFT", Options.realmTime, "BOTTOMLEFT", 0, -10)
  Options.shareLine = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  Options.shareLine:SetPoint("TOPLEFT", Options.shareCheck, "BOTTOMLEFT", 28, 0)
  Options.shareLine:SetWidth(440)
  Options.shareLine:SetJustifyH("LEFT")
  Options.routeChecks = {}
  local above, indent = Options.shareLine, -4
  for _, r in ipairs(routeBoxes()) do
    local kind = r[1]
    local box = plainCheck(panel, r[2], function(self)
      if ns.Comm then ns.Comm.SetRoute(kind, self:GetChecked() and true or false) end
      Options.RefreshPanel()
    end)
    box:SetPoint("TOPLEFT", above, "BOTTOMLEFT", indent, -2)
    Options.routeChecks[kind] = box
    above, indent = box, 0
  end
  Options.hiddenLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  -- the route boxes sit 24 px in; back out so this and everything below keep the old left edge
  Options.hiddenLabel:SetPoint("TOPLEFT", above, "BOTTOMLEFT", -20, -10)
  Options.hiddenButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  Options.hiddenButton:SetSize(130, 22)
  Options.hiddenButton:SetPoint("LEFT", Options.hiddenLabel, "RIGHT", 12, 0)
  Options.hiddenButton:SetText(L("Show them again"))
  fitWidth(Options.hiddenButton, 130)
  Options.hiddenButton:SetScript("OnClick", function()
    local d = db()
    if d and ns.Share then ns.Share.ShowHidden(d) end
    Options.RefreshPanel()
    if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
  end)
end

-- The dropdown, of the best kind the client has: template, MenuUtil menu, or stepping button.
local function buildDropdown(panel)
  local CreateFrame = _G.CreateFrame
  local xml = _G.C_XMLUtil
  if xml and xml.GetTemplateInfo and xml.GetTemplateInfo("WowStyle1DropdownTemplate") then
    local dd = CreateFrame("DropdownButton", nil, panel, "WowStyle1DropdownTemplate")
    dd:SetWidth(220)
    dd:SetupMenu(function(_, root) fillMenu(root) end)
    dd.kind = "template"
    return dd
  end
  local btn = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  btn:SetSize(220, 24)
  local MenuUtil = _G.MenuUtil
  if MenuUtil and MenuUtil.CreateContextMenu then
    btn.kind = "menu"
    btn:SetScript("OnClick", function(self)
      MenuUtil.CreateContextMenu(self, function(_, root) fillMenu(root) end)
    end)
  else
    btn.kind = "step"
    btn:SetScript("OnClick", function()
      local current = currentEntry(db())
      for i, entry in ipairs(Options.SEPARATORS) do
        if entry == current then
          chooseEntry(Options.SEPARATORS[i % #Options.SEPARATORS + 1])
          return
        end
      end
    end)
  end
  return btn
end

-- Create the page's widgets, once (the first time the page is shown).
function Options.Build()
  local panel, CreateFrame = Options.panel, _G.CreateFrame
  if not (panel and CreateFrame) then return end

  local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 16, -16)
  local version = addonVersion()
  title:SetText(version and L("Coffer {version}", { version = version }) or "Coffer")

  Options.check = buildCheck(panel)

  local sepLabel = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  sepLabel:SetPoint("TOPLEFT", Options.check, "BOTTOMLEFT", 4, -14)
  sepLabel:SetText(L("Thousands separator"))
  Options.dropdown = buildDropdown(panel)
  Options.dropdown:SetPoint("LEFT", sepLabel, "RIGHT", 12, 0)

  Options.clock12 = clockCheck(panel, L("Use a 12-hour clock (9:05 PM)"), "clock12")
  Options.clock12:SetPoint("TOPLEFT", sepLabel, "BOTTOMLEFT", -4, -12)
  Options.realmTime = clockCheck(panel, L("Show realm time instead of this computer's"), "realmTime")
  Options.realmTime:SetPoint("TOPLEFT", Options.clock12, "BOTTOMLEFT", 0, -2)

  Options.resetButton = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
  Options.resetButton:SetSize(220, 24)
  buildSharing(panel)
  Options.resetButton:SetPoint("TOPLEFT", Options.hiddenLabel, "BOTTOMLEFT", 0, -12)
  Options.resetButton:SetText(L("Reset window size and position"))
  fitWidth(Options.resetButton, 220)
  Options.resetButton:SetScript("OnClick", function() ns.Events.ResetWindow() end)

  local heading = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
  heading:SetPoint("TOPLEFT", Options.resetButton, "BOTTOMLEFT", 0, -20)
  heading:SetText(L("Characters"))
  local help = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  help:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -4)
  help:SetText(L("Delete a character's Coffer data, for characters you renamed or deleted."))

  Options.scroll = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
  Options.scroll:SetPoint("TOPLEFT", help, "BOTTOMLEFT", 0, -8)
  Options.scroll:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -32, 12)
  Options.content = CreateFrame("Frame", nil, Options.scroll)
  Options.content:SetSize(400, ROW_H)
  Options.scroll:SetScrollChild(Options.content)
  -- The scroll frame says its own width once laid out, and again when the settings window resizes.
  local function follow(_, width)
    if width and width > 0 then Options.content:SetWidth(width) end
  end
  if Options.scroll.HookScript then
    Options.scroll:HookScript("OnSizeChanged", follow)
  else
    Options.scroll:SetScript("OnSizeChanged", follow)
  end
  Options.rows = {}
end

local function makeRow(i)
  local frame = _G.CreateFrame("Frame", nil, Options.content)
  frame:SetHeight(ROW_H)
  frame:SetPoint("TOPLEFT", Options.content, "TOPLEFT", 0, -(i - 1) * ROW_H)
  frame:SetPoint("TOPRIGHT", Options.content, "TOPRIGHT", 0, -(i - 1) * ROW_H)
  local label = frame:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
  label:SetPoint("LEFT", 4, 0)
  local delete = _G.CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  delete:SetSize(70, 22)
  delete:SetPoint("RIGHT", -4, 0)
  delete:SetText(L("Delete"))
  fitWidth(delete, 70)
  local row = { frame = frame, label = label, delete = delete }
  delete:SetScript("OnClick", function() if row.key then Options.ConfirmDelete(row.key) end end)
  return row
end

local function refreshRows(d)
  local current = ns.state and ns.state.charKey
  local list = ns.Chars.List(d, current)
  local rows = Options.rows
  for i, entry in ipairs(list) do
    local row = rows[i] or makeRow(i)
    rows[i] = row
    row.key = entry.key
    row.label:SetText(entry.current and L("{name} (logged in)", { name = entry.key }) or entry.key)
    if entry.current or current == nil then row.delete:Hide() else row.delete:Show() end
    row.frame:Show()
  end
  for i = #list + 1, #rows do
    rows[i].key = nil
    rows[i].frame:Hide()
  end
  local width = Options.scroll:GetWidth()
  if width and width > 0 then Options.content:SetWidth(width) end
  Options.content:SetHeight(math.max(#list, 1) * ROW_H)
end

-- The sharing box, its line, the route boxes and the hidden count, from the saved data.
function Options.RefreshSharing(d)
  local Comm = ns.Comm
  if not (Comm and Options.shareCheck) then return end
  local can, on = Comm.CanShare(), Comm.Sharing()
  Options.shareCheck:SetChecked(on)
  setEnabled(Options.shareCheck, can)
  if can then
    Options.shareLine:SetText(L("Sends your characters' class, level and 30-day time and gold for each farming activity and zone to your guild and online friends who use Coffer. Never your gold, your items or your alts' names."))
  else
    Options.shareLine:SetText(L("Trial and Veteran accounts can't send addon messages, so this account can't share."))
  end
  -- The route boxes can be set with sharing off too (it only saves them), so you can pick who gets it
  -- before the first hello goes; greyed only where sharing can't be turned on.
  for kind, box in pairs(Options.routeChecks) do
    box:SetChecked(Comm.Route(kind))
    setEnabled(box, can)
  end
  local n = ns.Share and ns.Share.HiddenCount(d) or 0
  Options.hiddenLabel:SetText(L("Hidden players: {count}", { count = n }))
  setEnabled(Options.hiddenButton, n > 0)
end

-- Sync the widgets to the saved data: the minimap box, the dropdown's text, the character rows.
function Options.RefreshPanel()
  if not Options.check then return end
  local shown = ns.UI and ns.UI.MinimapShown and ns.UI.MinimapShown()
  if shown == nil then
    Options.check:Disable()
    Options.check:SetChecked(false)
  else
    Options.check:Enable()
    Options.check:SetChecked(shown)
  end
  -- Disable() may leave the label's colour alone, so grey it, and give it its own colour back after.
  local label = Options.checkLabel
  if label and label.SetTextColor then
    if shown == nil then
      label:SetTextColor(0.5, 0.5, 0.5)
    else
      local c = Options.checkColor or LABEL_GOLD
      label:SetTextColor(c[1], c[2], c[3])
    end
  end
  local d = db()
  if not d then return end
  Options.ApplyClock(d)  -- the game's own clock may have changed since login
  Options.clock12:SetChecked(Options.Clock12(d) and true or false)
  Options.realmTime:SetChecked(Options.RealmTime(d))
  Options.RefreshSharing(d)
  local dd = Options.dropdown
  if dd.kind == "template" then
    if dd.GenerateMenu then dd:GenerateMenu() end
  else
    dd:SetText(Options.EntryText(currentEntry(d)))
    fitWidth(dd, 220)
  end
  refreshRows(d)
end

local built = false
local function onShow()
  if not built then
    built = true
    Options.Build()
  end
  Options.RefreshPanel()
end

local registered = false

-- Create the page and register it: "settings" (the Settings canvas layout), "legacy"
-- (InterfaceOptions), or nil when the client has neither or no CreateFrame. Runs once.
function Options.Register()
  if registered then return Options.mode end
  registered = true
  local settings = _G.Settings
  -- A mode needs every call it makes: a client with only part of an API gets the other mode or none.
  local canvas = type(settings) == "table" and settings.RegisterCanvasLayoutCategory
    and settings.RegisterAddOnCategory and settings.OpenToCategory and settings.RegisterCanvasLayoutCategory
  local legacy = _G.InterfaceOptions_AddCategory and _G.InterfaceOptionsFrame_OpenToCategory
    and _G.InterfaceOptions_AddCategory
  if not _G.CreateFrame or not (canvas or legacy) then return nil end
  local panel = _G.CreateFrame("Frame", "CofferOptionsPanel")
  -- CreateFrame returns a shown frame; hidden, the game's Show fires OnShow on the first visit.
  panel:Hide()
  panel.name = "Coffer"
  panel:SetScript("OnShow", onShow)
  panel.OnRefresh = onShow  -- the settings window calls this on every display
  Options.panel = panel
  if canvas then
    local category = canvas(panel, "Coffer")
    settings.RegisterAddOnCategory(category)
    Options.category = category
    Options.mode = "settings"
  else
    legacy(panel)
    Options.mode = "legacy"
  end
  return Options.mode
end

function Options.Available()
  return Options.mode ~= nil
end

-- Open the page. Says why and returns false in combat or when the client has no settings page.
function Options.Open()
  local combat = _G.InCombatLockdown
  if combat and combat() then
    ns.Events.Say(L("Coffer: settings can't open in combat."))
    return false
  end
  if not Options.Available() then
    ns.Events.Say(L("Coffer: settings aren't available on this client."))
    return false
  end
  if Options.mode == "settings" then
    _G.Settings.OpenToCategory(Options.category:GetID())
  else
    -- The old frame opens to the wrong page the first time; calling twice is the usual cure.
    _G.InterfaceOptionsFrame_OpenToCategory(Options.panel)
    _G.InterfaceOptionsFrame_OpenToCategory(Options.panel)
  end
  return true
end

-- At ADDON_LOADED: apply the saved separator and clock, then register the page.
function Options.Setup(db)
  ns.Format.SetSeparator(Options.Separator(db))
  Options.ApplyClock(db)
  Options.Register()
end
