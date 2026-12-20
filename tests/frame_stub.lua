-- A stub of the frame API, shared by the tests that build Coffer's frames (window, settings page).
-- Any widget method it does not define is a no-op; to make one "missing" in a test, set it to
-- false on the stub (for example in a CreateFrame wrapper).
require("fake_wow")

local M = { made = {} }  -- made: every stub created since withFrameApi began, to find rows and cards

local POINTS = {}
for _, p in ipairs({ "TOPLEFT", "TOP", "TOPRIGHT", "LEFT", "CENTER", "RIGHT", "BOTTOMLEFT", "BOTTOM", "BOTTOMRIGHT" }) do
  POINTS[p] = true
end

local function stub(kind)
  local o = { kind = kind, shown = kind ~= "frame-hidden", scripts = {}, text = nil }
  -- The last SetPoint call as o.anchor = { point, x, y }; every point set since the last
  -- ClearAllPoints as o.points[point] = { relPoint, x, y }, a later call on the same point replacing
  -- it, as the game does (no frame kept, so eq on frames still ends).
  o.points = {}
  o.SetPoint = function(self, point, ...)
    local nums, relPoint = {}, nil
    for i = 1, select("#", ...) do
      local v = select(i, ...)
      if type(v) == "number" then nums[#nums + 1] = v end
      if POINTS[v] and not relPoint then relPoint = v end
    end
    self.anchor = { point = point, x = nums[1] or 0, y = nums[2] or 0 }
    self.points[point] = { relPoint = relPoint or point, x = nums[1] or 0, y = nums[2] or 0 }
  end
  o.ClearAllPoints = function(self) self.points = {} end
  M.made[#M.made + 1] = o
  return setmetatable(o, { __index = function(_, k)
    return function() return nil end  -- any other widget method: a no-op
  end })
end

-- Sizes are recorded (and returned by GetWidth/GetHeight, 560 wide until set; 440 tall, except the
-- frameStub default of 270 tall, set below); resize-bound calls
-- are kept as f.calls[name] = { ... }.
local function sized(f)
  f.calls = {}
  f.SetSize = function(self, w, h) self.width, self.height = w, h end
  f.SetWidth = function(self, w) self.width = w end
  f.SetHeight = function(self, h) self.height = h end
  f.GetWidth = function(self) return rawget(self, "width") or 560 end
  f.GetHeight = function(self) return rawget(self, "height") or 440 end
  for _, name in ipairs({ "SetResizeBounds", "SetMinResize", "SetMaxResize" }) do
    f[name] = function(self, ...) self.calls[name] = { ... } end
  end
end

local function frameStub()
  local f = stub("frame")
  f.shown = false
  f.Show = function(self) self.shown = true; if self.scripts.OnShow then self.scripts.OnShow(self) end end
  f.Hide = function(self) self.shown = false end
  f.IsShown = function(self) return self.shown end
  f.GetFrameLevel = function(self) return rawget(self, "level") or 1 end
  f.SetFrameLevel = function(self, n) self.level = n end
  f.HookScript = function(self, name, fn)  -- runs after an existing script, as the game does
    local old = self.scripts[name]
    self.scripts[name] = old and function(...) old(...); fn(...) end or fn
  end
  f.SetScript = function(self, name, fn) self.scripts[name] = fn end
  f.GetScript = function(self, name) return self.scripts[name] end
  f.CreateTexture = function() return stub("texture") end
  f.CreateFontString = function()
    local s = stub("fontstring")
    s.SetText = function(self, t) self.text = t end
    s.GetText = function(self) return self.text end
    s.SetWidth = function(self, w) self.width = w end
    s.GetWidth = function(self) return rawget(self, "width") or 0 end
    -- 6 pixels a character, colour codes aside: enough to tell a wider text from a narrower one
    s.GetStringWidth = function(self)
      return #((self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 6
    end
    return s
  end
  f.Disable = function(self) self.disabled = true end
  f.Enable = function(self) self.disabled = false end
  f.SetText = function(self, t) self.text = t end
  f.GetText = function(self) return self.text end
  -- A button's label width, the same rule as GetStringWidth: 6 pixels a character, colour codes aside
  f.GetTextWidth = function(self)
    return #((self.text or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * 6
  end
  f.GetPoint = function() return "CENTER", nil, "CENTER", 0, 0 end
  f.StartMoving = function() end
  f.Inset = false  -- the template part; absent here
  f.ScrollBar = false
  sized(f)
  f.GetHeight = function(self) return rawget(self, "height") or 270 end  -- the list's scroll frame, until sized
  f.GetName = function() return nil end
  return f
end

local saved = {}
M.GLOBALS = {
  CreateFrame = function(kind, name)
    local f = frameStub()
    f.CloseButton = frameStub()
    if name then _G[name] = f end
    return f
  end,
  UIParent = {},
  UISpecialFrames = {},
  C_Timer = { After = function(_, fn) fn() end },
  GameTooltip = setmetatable({}, { __index = function() return function() end end }),
}

-- Runs fn with the frame globals set; extra is a table of more globals for this call only.
function M.withFrameApi(fn, extra)
  M.made = {}
  local set = {}
  for k, v in pairs(M.GLOBALS) do set[k] = v end
  for k, v in pairs(extra or {}) do set[k] = v end
  for k, v in pairs(set) do saved[k] = _G[k]; _G[k] = v end
  local ok, err = pcall(fn)
  for k in pairs(set) do _G[k] = saved[k] end
  _G.CofferFrame, _G.CofferListScroll = nil, nil
  if not ok then error(err, 0) end
end

function M.texts()
  local out = {}
  for _, o in ipairs(M.made) do local t = rawget(o, "text"); if type(t) == "string" then out[#out + 1] = t end end
  return table.concat(out, "\n")
end

M.frameStub = frameStub
return M
