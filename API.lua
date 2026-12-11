-- Public API for other add-ons: Subassembly.API.v1. The contract (shapes, units, reason codes,
-- events, stability rules) is docs/API.md; change it only by adding, and raise MINOR when you
-- do. This file is a thin adapter over ns.*: argument checks, copies, attribution, the chat
-- notice and event forwarding. No planning logic lives here.
--
-- Errors: a caller's mistake raises error(msg, level) at the caller's line. Validators below
-- raise at level 3 (validator -> API function -> caller); API functions raise at level 2.
-- Never `return f()` where f can raise: a tail call drops a frame and blames the wrong line.
local _, ns = ...

local CallbackHandler = LibStub("CallbackHandler-1.0")

---@class SubassemblyAPIv1
local api = { MINOR = 1 }

Subassembly = Subassembly or {}
Subassembly.API = Subassembly.API or {}
Subassembly.API.v1 = api

local PREFIX = "Subassembly API: "
local floor = math.floor

-- ---------------------------------------------------------------------------------------------
-- Readiness and callbacks
-- ---------------------------------------------------------------------------------------------
local callbacks = CallbackHandler:New(api)
local ready = false

---True once saved variables are loaded and the character is known (after PLAYER_LOGIN).
---@return boolean
function api.IsReady() return ready end

ns.On("SUB_LOGIN", function()
  ready = true
  callbacks:Fire("READY")
end)

local function forward(event, ...)
  if ready then callbacks:Fire(event, ...) end
end
ns.On("SUB_PLAN_CHANGED", function() forward("PLANS_CHANGED") end)
ns.On("SUB_LISTS_CHANGED", function() forward("LISTS_CHANGED") end)
ns.On("SUB_CRAFT_LOGGED", function(entry) forward("CRAFT_LOG_UPDATED", entry and entry.o or nil) end)

-- Recipes, Master Chef and the alt-recipes setting: at most one RECIPES_CHANGED per frame.
local recipesQueued = false
local function recipesChanged()
  if recipesQueued then return end
  recipesQueued = true
  C_Timer.After(0, function()
    recipesQueued = false
    forward("RECIPES_CHANGED")
  end)
end
ns.On("SUB_RECIPES_CHANGED", recipesChanged)
ns.On("SUB_SETTINGS_CHANGED", recipesChanged)

-- ---------------------------------------------------------------------------------------------
-- Argument checks (each raises at level 3: the API function's caller)
-- ---------------------------------------------------------------------------------------------
local function checkCaller(caller)
  if type(caller) ~= "string" or caller == "" then
    error(PREFIX .. "the first argument must be your add-on's name (a non-empty string)", 3)
  end
end

-- itemID, plain-digit string, item link or "item:N..." -> positive integer itemID, else nil.
-- Strings go through digit patterns only (no hex, no exponent, so "1e999" cannot become inf);
-- numbers must be finite integers below 2^31 (this also rejects inf and nan).
local function toItemID(item)
  local id
  if type(item) == "number" then
    id = item
  elseif type(item) == "string" then
    id = tonumber(item:match("^%d+$") or item:match("item:(%d+)"))
  end
  if not id or not (id > 0 and id < 2 ^ 31 and id == floor(id)) then return nil end
  return id
end

local function checkItem(item)
  local id = toItemID(item)
  if not id then
    error(PREFIX .. "item must be an itemID, an item link or an \"item:N\" string (got " .. tostring(item) .. ")", 3)
  end
  return id
end

-- nil -> default; a number is floored, then clamped to 1..max; anything else raises.
local function checkLimit(v, default, max, name)
  if v == nil then return default end
  if type(v) ~= "number" then error(PREFIX .. name .. " must be a number", 3) end
  return math.max(1, math.min(max, floor(v)))
end

local function checkWriteReady()
  if not ready then
    error(PREFIX .. "not ready yet: wait for IsReady() or the READY callback", 3)
  end
end
