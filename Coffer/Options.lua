local _, ns = ...

-- Coffer's page in the game's Options -> AddOns list: registration, opening, and the thousands
-- separator. Registered at ADDON_LOADED (nothing is built when the file loads); the widgets are
-- built on the page's first show. Reads the game through _G, like UI.lua.
local Options = {}
ns.Options = Options

-- The dropdown's entries, in order. A nil sep (Game's own) follows LARGE_NUMBER_SEPARATOR.
Options.SEPARATORS = {
  { key = "game", label = "Game's own" },
  { key = "none", sep = "", label = "None" },
  { key = "comma", sep = ",", label = "Comma" },
  { key = "period", sep = ".", label = "Period" },
  { key = "space", sep = " ", label = "Space" },
  { key = "apostrophe", sep = "'", label = "Apostrophe" },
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

-- "Comma (12,345g)": the label, then 12345 grouped with that entry's separator.
function Options.EntryText(entry)
  local sep = entry.sep
  if sep == nil then sep = Options.GameSeparator() end
  return entry.label .. " (12" .. sep .. "345g)"
end

-- Save a choice (nil = Game's own), hand it to Format, and redraw the window if it is built.
function Options.SetSeparator(db, sep)
  db.settings.separator = sep
  ns.Format.SetSeparator(Options.Separator(db))
  if ns.UI and ns.UI.Refresh then ns.UI.Refresh() end
end

-- Task 5 fills these in: Build creates the widgets (once), RefreshPanel syncs them to the saved data.
function Options.Build() end
function Options.RefreshPanel() end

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
  panel.name = "Coffer"
  panel:SetScript("OnShow", onShow)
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
    ns.Events.Say("Coffer: settings can't open in combat.")
    return false
  end
  if not Options.Available() then
    ns.Events.Say("Coffer: settings aren't available on this client.")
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

-- At ADDON_LOADED: apply the saved separator, then register the page.
function Options.Setup(db)
  ns.Format.SetSeparator(Options.Separator(db))
  Options.Register()
end
