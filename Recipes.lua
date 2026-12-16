-- The recipe cache. Every time you open one of your profession windows, the recipes you know
-- are read from the game and saved (account-wide, with which character knows what). Optional:
-- SkillUpForever's API fills in recipes for professions you haven't opened yet and for alts it
-- has seen. No frames here (the one timer frame is C_Timer).
local _, ns = ...

local C = C_TradeSkillUI

-- English profession names for SkillUp's DB2 skill lines (display and window opening only).
local SKILL_LINE_NAMES = {
  [164] = "Blacksmithing", [165] = "Leatherworking", [171] = "Alchemy", [197] = "Tailoring",
  [202] = "Engineering", [333] = "Enchanting", [185] = "Cooking", [129] = "First Aid",
  [186] = "Mining", [40] = "Poisons", [356] = "Fishing", [755] = "Jewelcrafting",
}
-- The spell that opens a profession window, when it isn't named after the profession.
local OPEN_SPELL_BY_NAME = { Mining = "Smelting" }

local function now() return time() end

local function charRecord(key, name)
  local c = ns.db.characters[key]
  if not c then
    c = { name = name or "?", recipes = {}, profs = {} }
    ns.db.characters[key] = c
  end
  if name and name ~= "?" then c.name = name end
  c.seen = now()
  return c
end

-- ---------------------------------------------------------------------------------------------
-- Queries used by the planner
-- ---------------------------------------------------------------------------------------------

-- outputs index: [itemID] = { recipeID, ... }, rebuilt when the cache changes.
local byOutput, dirty = {}, true
function ns.RecipesChanged()
  dirty = true
  ns.Fire("SUB_RECIPES_CHANGED")
end

local function rebuild()
  byOutput = {}
  for id, r in pairs(ns.db.recipes) do
    if r.output then
      local list = byOutput[r.output]
      if not list then list = {}; byOutput[r.output] = list end
      list[#list + 1] = id
    end
  end
  dirty = false
end

-- Who may craft recipeID: the current character if it knows it, else (opt-in) an alt.
-- Returns charKey or nil.
function ns.CrafterFor(recipeID)
  local me = ns.CharKey()
  local mine = ns.db.characters[me]
  if mine and mine.recipes[recipeID] then return me end
  if ns.settings.useAltRecipes then
    for key, c in pairs(ns.db.characters) do
      if key ~= me and c.recipes[recipeID] then return key end
    end
  end
end

local function isCooking(recipe)
  local prof = recipe and recipe.prof
  if not prof then return false end
  if prof == "Cooking" then return true end
  local p = ns.db.professions[prof]
  return p ~= nil and p.skillLineID == 185
end

-- What one craft of recipe makes on average for crafter: its yield, plus Master Chef's extra
-- result chance on cooking (read per character, see ReadMasterChef).
function ns.ExpectedYield(recipe, crafter)
  local y = (recipe and recipe.yield and recipe.yield > 0) and recipe.yield or 1
  local c = crafter and ns.db.characters[crafter]
  local chance = c and c.masterChef
  if chance and chance > 0 and isCooking(recipe) then y = y * (1 + chance) end
  return y
end

-- Usable recipes that make itemID: { { recipeID=, recipe=, crafter=, expectedYield= }, ... }
-- expectedYield is a forecast for that crafter (ExpectedYield); plans count crafts at the
-- recipe's own yield, since Master Chef's extra results are only a chance.
function ns.RecipesFor(itemID)
  if dirty then rebuild() end
  local out = {}
  for _, id in ipairs(byOutput[itemID] or {}) do
    local crafter = ns.CrafterFor(id)
    if crafter then
      local recipe = ns.db.recipes[id]
      out[#out + 1] = { recipeID = id, recipe = recipe, crafter = crafter,
        expectedYield = ns.ExpectedYield(recipe, crafter) }
    end
  end
  return out
end

-- ---------------------------------------------------------------------------------------------
-- Master Chef (Legacy talent, spell 1225457): each rank is a 10% chance of an extra result on
-- cooking. The rank lives in the Legacy trait trees (1187-1189, one config with tree 1118);
-- the talent's node carries trait definition 141613 or 135544. The tooltip always says 30%
-- whatever the rank, so it can't be read from there.
-- ---------------------------------------------------------------------------------------------
local MASTER_CHEF_SPELL = 1225457
local MASTER_CHEF_DEFS = { [135544] = true, [141613] = true }
local LEGACY_TREES = { 1118, 1187, 1188, 1189 }
local MASTER_CHEF_PER_RANK = 0.10
local MASTER_CHEF_UNKNOWN_RANK = 0.30 -- known but the trees didn't answer: what the tooltip says

local function try(f, ...)
  if not f then return nil end
  local ok, a = pcall(f, ...)
  if ok then return a end
end

-- The chance (0 to 0.5) for the logged-in character, or nil when it can't be told yet.
function ns.ReadMasterChef()
  local known = IsPlayerSpell and try(IsPlayerSpell, MASTER_CHEF_SPELL)
  if known == false then return 0 end
  local T = C_Traits
  local rank
  if T then
    local seen = {}
    for _, tree in ipairs(LEGACY_TREES) do
      local configID = try(T.GetConfigIDByTreeID, tree)
      local info = configID and not seen[configID] and try(T.GetConfigInfo, configID)
      if configID and info then
        seen[configID] = true
        for _, treeID in ipairs(info.treeIDs or {}) do
          for _, nodeID in ipairs(try(T.GetTreeNodes, treeID) or {}) do
            local node = try(T.GetNodeInfo, configID, nodeID)
            for _, entryID in ipairs(node and node.entryIDs or {}) do
              local entry = try(T.GetEntryInfo, configID, entryID)
              ---@cast node -nil the loop only runs when node is set
              if entry and MASTER_CHEF_DEFS[entry.definitionID] then
                local r = ns.plain(node.activeRank) or 0
                if not rank or r > rank then rank = r end
              end
            end
          end
        end
      end
    end
  end
  if rank and rank > 0 then return rank * MASTER_CHEF_PER_RANK end
  if known then return MASTER_CHEF_UNKNOWN_RANK end
  if rank == 0 then return 0 end
end

local function updateMasterChef()
  local c = ns.db and ns.db.characters[ns.CharKey()]
  if not c then return end
  local chance = ns.ReadMasterChef()
  if chance ~= nil and chance ~= c.masterChef then
    c.masterChef = chance
    ns.RecipesChanged()
  end
end
ns.On("SUB_LOGIN", function() C_Timer.After(3, updateMasterChef) end)
ns.On("TRAIT_CONFIG_UPDATED", updateMasterChef)
ns.On("TRAIT_NODE_CHANGED", function() C_Timer.After(0.5, updateMasterChef) end)
ns.On("SPELLS_CHANGED", function() C_Timer.After(0.5, updateMasterChef) end)

-- Every recipe a usable character knows: { [recipeID] = recipe }
function ns.KnownRecipes()
  local out = {}
  for id, r in pairs(ns.db.recipes) do
    if r.output and ns.CrafterFor(id) then out[id] = r end
  end
  return out
end

function ns.Profession(profKey)
  return ns.db.professions[profKey]
end

-- ---------------------------------------------------------------------------------------------
-- Reading the open profession window
-- ---------------------------------------------------------------------------------------------

-- The spell that opened the window: the player's last successful cast just before it showed.
-- Only a cast that opened a closed window counts, and never a recipe (crafts also fire casts).
local lastCast = { spellID = nil, t = 0 }
local windowOpen, freshOpen = false, false ---@type boolean, number|false
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spellID)
  if unit ~= "player" then return end
  spellID = ns.plain(spellID)
  if spellID and ns.db and ns.db.recipes[spellID] then return end
  if spellID and C and C.GetRecipeInfo and C.GetRecipeInfo(spellID) then return end
  lastCast.spellID, lastCast.t = spellID, GetTime()
end)
ns.On("TRADE_SKILL_SHOW", function()
  if not windowOpen then freshOpen = GetTime() end
  windowOpen = true
end)
ns.On("TRADE_SKILL_CLOSE", function() windowOpen = false end)
-- switching profession inside an open window is also a fresh open
ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", function() freshOpen = GetTime() end)

local function currentProfession()
  if not C then return end
  local info
  if C.GetChildProfessionInfo then
    local child = C.GetChildProfessionInfo()
    if child and ns.plain(child.professionID) and child.professionID > 0 then info = child end
  end
  if not info and C.GetBaseProfessionInfo then info = C.GetBaseProfessionInfo() end
  if not info then return end
  local name = ns.plain(info.parentProfessionName) or ns.plain(info.professionName)
  if not name or name == "" then name = ns.plain(info.professionName) end
  if not name or name == "" then return end
  -- OpenTradeSkill wants the base profession's ID
  local base = C.GetBaseProfessionInfo and C.GetBaseProfessionInfo()
  local baseID = base and ns.plain(base.professionID)
  if not baseID or baseID == 0 then baseID = ns.plain(info.professionID) end
  return name, baseID, ns.plain(info.professionName)
end
ns.CurrentProfession = currentProfession

local function isOwnWindow()
  if not C then return false end
  if C.IsTradeSkillLinked and C.IsTradeSkillLinked() then return false end
  if C.IsTradeSkillGuild and C.IsTradeSkillGuild() then return false end
  if C.IsNPCCrafting and C.IsNPCCrafting() then return false end
  return true
end

-- ---------------------------------------------------------------------------------------------
-- Requirements that aren't used up: a tool carried in the bags (the client calls it a Totem:
-- Arclight Spanner, Blacksmith Hammer, Runed Copper Rod...) and a station (SpellFocus or Area:
-- Anvil, Forge, Cooking Fire). Same read as SkillUpForever.
-- ---------------------------------------------------------------------------------------------
function ns.LiveRequirements(recipeID)
  if not (C and C.GetRecipeRequirements) then return {} end
  local ok, list = pcall(C.GetRecipeRequirements, recipeID)
  return ok and type(list) == "table" and list or {}
end

local function requirementKind(req)
  local RT = Enum and Enum.RecipeRequirementType
  local kind = ns.plain(req.type)
  if not RT or kind == nil then return end
  if kind == RT.Totem then return "tool" end
  if kind == RT.SpellFocus or kind == RT.Area then return "station" end
end

local function readRequirements(id)
  local tools, stations = {}, {}
  for _, req in ipairs(ns.LiveRequirements(id)) do
    local name, kind = ns.plain(req.name), requirementKind(req)
    if type(name) == "string" and name ~= "" then
      if kind == "tool" then tools[#tools + 1] = name
      elseif kind == "station" then stations[#stations + 1] = name end
    end
  end
  return #tools > 0 and tools or nil, #stations > 0 and stations or nil
end

-- Live: is this requirement met right now? true/false, or nil when the client doesn't say
-- (the recipe's profession isn't open).
function ns.RequirementMet(recipeID, name)
  for _, req in ipairs(ns.LiveRequirements(recipeID)) do
    if ns.plain(req.name) == name then
      local met = ns.plain(req.met)
      if met == true or met == false then return met end
    end
  end
end

-- The first station this recipe needs that you're not at; only known while its profession is open.
function ns.MissingStation(recipeID)
  for _, req in ipairs(ns.LiveRequirements(recipeID)) do
    if requirementKind(req) == "station" and ns.plain(req.met) == false then return ns.plain(req.name) end
  end
end

-- Classic tools by name, for when the item isn't in the client's cache yet.
local KNOWN_TOOLS = {
  ["arclight spanner"] = 6219, ["gyromatic micro-adjustor"] = 10498, ["blacksmith hammer"] = 5956,
  ["mining pick"] = 2901, ["skinning knife"] = 7005, ["philosopher's stone"] = 9149,
  ["runed copper rod"] = 6218, ["runed silver rod"] = 6339, ["runed golden rod"] = 11130,
  ["runed truesilver rod"] = 11145, ["runed arcanite rod"] = 16207, ["flint and tinder"] = 4471,
}
function ns.ToolItemID(name)
  if type(name) ~= "string" then return end
  local id = KNOWN_TOOLS[name:lower()]
  if id then return id end
  if C_Item and C_Item.GetItemInfoInstant then
    local ok, found = pcall(C_Item.GetItemInfoInstant, name)
    if ok and type(found) == "number" then return found end
  end
end

function ns.HasTool(itemID)
  if not itemID then return false end
  if (ns.BagCounts()[itemID] or 0) > 0 then return true end
  local count = C_Item and C_Item.GetItemCount and C_Item.GetItemCount(itemID) -- includes equipped
  return (ns.plain(count) or 0) > 0
end

local function readRecipe(id)
  local info = C.GetRecipeInfo(id)
  if not info or not ns.plain(info.learned) then return nil end
  local schematic = C.GetRecipeSchematic(id, false)
  if not schematic then return nil end
  local reagents = {}
  local BASIC = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic or 1
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    local kind = ns.plain(slot.reagentType)
    if (kind == nil or kind == BASIC) and slot.reagents and slot.reagents[1] then
      local itemID, qty = ns.plain(slot.reagents[1].itemID), ns.plain(slot.quantityRequired)
      if itemID and qty and qty > 0 then reagents[#reagents + 1] = { itemID, qty } end
    end
  end
  local output = ns.plain(schematic.outputItemID)
  local qmin, qmax = ns.plain(schematic.quantityMin) or 1, ns.plain(schematic.quantityMax) or 1
  local tools, stations = readRequirements(id)
  return {
    tools = tools, stations = stations,
    name = ns.plain(info.name), icon = ns.plain(info.icon),
    output = (output and output > 0) and output or nil,
    yield = ((qmin + qmax) / 2 > 0) and (qmin + qmax) / 2 or 1,
    reagents = reagents,
  }
end

local scanning = false
local function scan()
  if scanning or not C or not isOwnWindow() then return end
  if C.IsDataSourceChanging and C.IsDataSourceChanging() then
    C_Timer.After(0.5, scan)
    return
  end
  local profKey, skillLineID, windowName = currentProfession()
  if not profKey then return end

  local full = C.GetAllRecipeIDs ~= nil
  local ids = full and C.GetAllRecipeIDs() or (C.GetFilteredRecipeIDs and C.GetFilteredRecipeIDs()) or {}
  if #ids == 0 then return end

  local prof = ns.db.professions[profKey] or {}
  ns.db.professions[profKey] = prof
  prof.name, prof.skillLineID = profKey, skillLineID or prof.skillLineID
  prof.windowName = windowName
  if freshOpen and lastCast.spellID and math.abs(lastCast.t - freshOpen) < 3 then prof.spell = lastCast.spellID end
  freshOpen = false

  local me = charRecord(ns.CharKey(), ns.PlayerName())
  me.profs[profKey] = true
  local seen = {}
  scanning = true
  local i, changed = 1, false
  local function step()
    local stop = math.min(i + 63, #ids) -- 64 per frame: reading them all at once stalls the window
    for n = i, stop do
      local id = ids[n]
      local ok, r = pcall(readRecipe, id)
      if ok and r then
        r.prof, r.src, r.seen = profKey, "scan", now()
        local old = ns.db.recipes[id]
        if not old or old.src ~= "scan" or #old.reagents ~= #r.reagents or old.output ~= r.output then changed = true end
        if old and old.itemName then r.itemName = old.itemName end
        ns.db.recipes[id] = r
        me.recipes[id] = true
        seen[id] = true
      end
    end
    i = stop + 1
    if i <= #ids then
      C_Timer.After(0, step)
      return
    end
    -- A full list also tells us what this character no longer knows in this profession.
    if full then
      for id in pairs(me.recipes) do
        local r = ns.db.recipes[id]
        if r and r.prof == profKey and not seen[id] then me.recipes[id] = nil; changed = true end
      end
    end
    scanning = false
    ns.lastScan = { prof = profKey, count = ns.Count(seen), full = full, t = now() }
    if changed then ns.RecipesChanged() end
    ns.Fire("SUB_SCAN_DONE", profKey)
  end
  step()
end

local pendingScan = false
local function queueScan()
  if pendingScan then return end
  pendingScan = true
  C_Timer.After(0.3, function() pendingScan = false; scan() end) -- schematics can lag a frame
end
ns.On("TRADE_SKILL_SHOW", queueScan)
ns.On("TRADE_SKILL_LIST_UPDATE", queueScan)
ns.On("TRADE_SKILL_DATA_SOURCE_CHANGED", queueScan)
ns.On("NEW_RECIPE_LEARNED", queueScan)

-- ---------------------------------------------------------------------------------------------
-- Optional: SkillUpForever (recipes for professions not opened yet, and alts it has seen)
-- ---------------------------------------------------------------------------------------------

local function skillUpAPI()
  local api = type(SkillUpForever) == "table" and SkillUpForever.API
  if type(api) == "table" and type(api.Recipe) == "function" and type(api.Recipes) == "function"
    and type(api.Characters) == "function" and type(api.Knows) == "function" then
    return api
  end
end
ns.SkillUpAPI = skillUpAPI

local function spellName(id)
  if C_Spell and C_Spell.GetSpellName then return C_Spell.GetSpellName(id) end
  return GetSpellInfo and (GetSpellInfo(id))
end

-- A recipe's cast time in seconds, from the spell API, or nil when the client doesn't give one.
-- Known times are cached for the session; misses aren't, so late-loading spell info still counts.
-- Nothing is saved.
local castCache = {}
function ns.CastSeconds(recipeID)
  if not recipeID then return nil end
  local c = castCache[recipeID]
  if c then return c end
  local ms
  if C_Spell and C_Spell.GetSpellInfo then
    local info = C_Spell.GetSpellInfo(recipeID)
    ms = type(info) == "table" and ns.plain(info.castTime) or nil
  elseif GetSpellInfo then
    ms = ns.plain((select(4, GetSpellInfo(recipeID))))
  end
  if type(ms) ~= "number" or ms < 0 then return nil end
  castCache[recipeID] = ms / 1000
  return ms / 1000
end

-- SkillUp keys characters as "Name-Server..."; we key by GUID. The current character maps
-- through ForeverCore.CharacterKey(); others by first name, else a SkillUp-only record.
local function ourKeyFor(skKey, currentSkKey)
  if skKey == currentSkKey then return ns.CharKey(), ns.PlayerName() end
  local first = skKey:match("^([^%-]+)")
  for key, c in pairs(ns.db.characters) do
    if c.name and first and (c.name == first or c.name:match("^(%S+)") == first) then return key, c.name end
  end
  return "skillup:" .. skKey, first
end

function ns.ImportSkillUp()
  local api = skillUpAPI()
  if not api or not ns.settings.useSkillUp then return 0 end
  local ok, chars, reason = pcall(api.Characters)
  if ok and chars == nil and reason == "loading" then return -1 end
  if not ok or type(chars) ~= "table" then return 0 end
  local okIDs, ids = pcall(api.Recipes)
  if not okIDs or type(ids) ~= "table" then return 0 end
  local currentSkKey = type(ForeverCore) == "table" and type(ForeverCore.CharacterKey) == "function"
    and select(2, pcall(ForeverCore.CharacterKey)) or nil

  local added = 0
  for _, skKey in ipairs(chars) do
    if type(skKey) == "string" then
      local key, name = ourKeyFor(skKey, currentSkKey)
      local rec
      for _, id in ipairs(ids) do
        local okK, knows = pcall(api.Knows, skKey, id)
        if okK and knows then
          local existing = ns.db.recipes[id]
          if not existing then
            local okR, r = pcall(api.Recipe, id)
            if okR and type(r) == "table" and type(r.output) == "table" and r.output.itemID then
              local reagents = {}
              for _, g in ipairs(r.reagents or {}) do reagents[#reagents + 1] = { g.itemID, g.quantity } end
              local profKey = SKILL_LINE_NAMES[r.skillLineID] or ("skill " .. tostring(r.skillLineID))
              ns.db.recipes[id] = { name = spellName(id), output = r.output.itemID, yield = r.output.quantity or 1,
                reagents = reagents, prof = profKey, src = "skillup", seen = now() }
              if not ns.db.professions[profKey] then ns.db.professions[profKey] = { name = profKey } end
              added = added + 1
            end
          end
          if ns.db.recipes[id] then
            rec = rec or charRecord(key, name)
            if not rec.recipes[id] then rec.recipes[id] = true; added = added + 1 end
            rec.profs[ns.db.recipes[id].prof] = true
          end
        end
      end
    end
  end
  if added > 0 then ns.RecipesChanged() end
  return added
end

-- ---------------------------------------------------------------------------------------------
-- Which professions this character has, and which of them Subassembly hasn't read yet.
-- Recipes are only readable while a profession's window is open, so each has to be opened once.
-- ---------------------------------------------------------------------------------------------
local CRAFTING = { -- professions with recipes, by English name -> base skill line
  Alchemy = 171, Blacksmithing = 164, Cooking = 185, Enchanting = 333, Engineering = 202,
  ["First Aid"] = 129, Jewelcrafting = 755, Leatherworking = 165, Mining = 186, Tailoring = 197,
  Inscription = 773,
}

-- { { name=, skillLineID= } } for this character's crafting professions (gathering-only skills
-- like Herbalism, Skinning and Fishing have no recipes and are left out).
function ns.KnownProfessions()
  local list, seen = {}, {}
  local function add(name, id)
    name = ns.plain(name)
    if type(name) ~= "string" or not CRAFTING[name] or seen[name] then return end
    seen[name] = true
    list[#list + 1] = { name = name, skillLineID = ns.plain(id) or CRAFTING[name] }
  end
  if GetProfessions and GetProfessionInfo then
    local ok, a, b, c, d, e, f = pcall(GetProfessions)
    if ok then
      for _, idx in pairs({ a, b, c, d, e, f }) do
        local okI, name, _, _, _, _, _, skillLine = pcall(GetProfessionInfo, idx)
        if okI then add(name, skillLine) end
      end
    end
  end
  if #list == 0 and GetNumSkillLines and GetSkillLineInfo then
    for i = 1, GetNumSkillLines() do
      local name, isHeader = GetSkillLineInfo(i)
      if not isHeader then add(name) end
    end
  end
  table.sort(list, function(x, y) return x.name < y.name end)
  return list
end

function ns.UnreadProfessions()
  local me, out = ns.db.characters[ns.CharKey()], {}
  for _, p in ipairs(ns.KnownProfessions()) do
    local read = false
    for key in pairs(me and me.profs or {}) do
      if ns.SameProfession(key, p.name) then read = true end
    end
    if not read then out[#out + 1] = p end
  end
  return out
end

-- Read professions: open each window in turn, let the scan run, close it, move on.
local reading
local function readNext()
  if not reading then return end
  reading.i = reading.i + 1
  local p = reading.list[reading.i]
  if not p or InCombatLockdown() then
    local n = reading.done
    reading = nil
    if n > 0 then ns.Print(("read %d profession%s."):format(n, n == 1 and "" or "s")) end
    ns.Fire("SUB_READ_DONE")
    return
  end
  reading.current = p
  local token = {}
  reading.token = token
  C.OpenTradeSkill(p.skillLineID)
  -- a profession that never shows (or has nothing to read) is skipped
  C_Timer.After(8, function()
    if reading and reading.token == token then
      ns.Print("couldn't read " .. p.name .. "; open it yourself once.")
      readNext()
    end
  end)
end

function ns.IsReadingProfessions() return reading ~= nil end

function ns.ReadProfessions(list)
  if reading or InCombatLockdown() then return end
  if not (C and C.OpenTradeSkill) then ns.Print("open each profession window once so Subassembly can read it.") return end
  list = list or ns.UnreadProfessions()
  if #list == 0 then ns.Print("every profession is read.") return end
  reading = { list = list, i = 0, done = 0 }
  readNext()
end

ns.On("SUB_SCAN_DONE", function(profKey)
  local p = reading and reading.current
  if not p or not ns.SameProfession(profKey, p.name) then return end
  reading.done, reading.current, reading.token = reading.done + 1, nil, nil
  if C.CloseTradeSkill then C.CloseTradeSkill() end
  C_Timer.After(0.4, readNext)
end)

-- Say so once per login when something hasn't been read.
ns.On("SUB_LOGIN", function()
  C_Timer.After(6, function()
    local unread = ns.UnreadProfessions()
    if #unread == 0 then return end
    local names = {}
    for _, p in ipairs(unread) do names[#names + 1] = p.name end
    ns.Print(("hasn't read your %s recipes yet. Open %s once, or type /sub read."):format(
      table.concat(names, ", "), #unread == 1 and "it" or "each"))
  end)
end)

-- Names the same profession goes by (SkillUp's English name vs the window's).
local ALIASES = { Mining = "Smelting", Smelting = "Mining" }
function ns.SameProfession(a, b)
  return a ~= nil and (a == b or ALIASES[a] == b)
end

-- The spell (ID or name) that opens a profession's window.
function ns.OpenSpellFor(profKey)
  local p = ns.db.professions[profKey]
  if p and p.spell then return p.spell end
  return OPEN_SPELL_BY_NAME[profKey] or profKey
end

ns.On("SUB_LOGIN", function()
  charRecord(ns.CharKey(), ns.PlayerName())
  local tries = 0
  local function import()
    tries = tries + 1
    local ok, n = pcall(ns.ImportSkillUp)
    if ok and n == -1 and tries < 6 then C_Timer.After(10, import) end -- SkillUp still loading
  end
  C_Timer.After(5, import) -- after SkillUp has loaded its data
end)
