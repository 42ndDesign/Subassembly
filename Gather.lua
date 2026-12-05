-- What to take from the mail or the bank, and when to stop: materials in craft order, one step's
-- set at a time, in whole crafts, leaving a couple of bag slots free so the crafts have somewhere
-- to put what they make. Taking everything at once can fill the bags with half of every step's
-- materials and none complete. Pure: no WoW API (Mail.lua and Logistics.lua feed it).
local _, ns = ...

local Gather = {}
ns.Gather = Gather

-- Free slots kept back for craft results. Crafts run one at a time and most use up more stacks
-- than they make, so one slot for the result and one spare is enough.
Gather.RESERVE = 2

--[[ Gather.Plan(a) -> plan
a.steps     = { { name=, crafts=, perCraft = {[id]=n}, fixed = {[id]=n} }, ... } in craft order,
              this character's steps only (fixed: tools, needed once whatever the crafts)
a.want      = {[id]=n} what the source holds for the plans (alloc.collect or alloc.grab)
a.bags      = {[id]=n} what the bags hold now
a.stacks    = {[id]=n} how many bag slots each item fills now
a.free      = empty bag slots
a.maxStack  = function(id) -> stack size
a.chunks    = {[id]={count, ...}} when the source only hands out whole pieces (mail attachments,
              in the order they'll be taken); nil when any amount can be taken (the bank)
a.reserve   = slots to keep free (default Gather.RESERVE)

plan = { take = {[id]=n}, items = total taken, steps = steps whose set was taken in full,
         partial = name of a step only partly covered, stoppedAt = name of the first step that
         got nothing, left = true when wanted items stay behind } ]]
function Gather.Plan(a)
  local reserve = a.reserve or Gather.RESERVE
  local budget = (a.free or 0) - reserve
  local wantLeft, have, used, slots, next_ = {}, {}, {}, {}, {}
  for id, n in pairs(a.want or {}) do if n > 0 then wantLeft[id] = n end end
  for id, n in pairs(a.bags or {}) do have[id] = n end
  for id, n in pairs(a.stacks or {}) do slots[id] = n end
  local plan = { take = {}, items = 0, steps = 0 }

  local function stackOf(id) return math.max(1, a.maxStack and a.maxStack(id) or 20) end

  -- How much of id taking `n` really moves (whole attachments for mail), and how many new
  -- slots that fills.
  local function amount(id, n)
    if n <= 0 then return 0 end
    local chunks = a.chunks and a.chunks[id]
    if not chunks then return math.min(n, wantLeft[id] or 0) end
    local got, i = 0, next_[id] or 1
    while got < n and chunks[i] do got, i = got + chunks[i], i + 1 end
    return got
  end
  local function newSlots(id, n)
    if n <= 0 then return 0 end
    local s = slots[id] or 0
    local after = math.max(s, math.ceil(((have[id] or 0) + n) / stackOf(id)))
    return after - s
  end
  local function commit(id, n)
    if n <= 0 then return end
    local chunks = a.chunks and a.chunks[id]
    if chunks then
      local got, i = 0, next_[id] or 1
      while got < n and chunks[i] do got, i = got + chunks[i], i + 1 end
      next_[id] = i
    end
    slots[id] = math.max(slots[id] or 0, math.ceil(((have[id] or 0) + n) / stackOf(id)))
    have[id] = (have[id] or 0) + n
    wantLeft[id] = math.max(0, (wantLeft[id] or 0) - n)
    if wantLeft[id] == 0 then wantLeft[id] = nil end
    plan.take[id] = (plan.take[id] or 0) + n
    plan.items = plan.items + n
  end

  -- The takes for `k` crafts of a step: {[id]=n}, the slots they fill, whether anything's needed.
  local function takesFor(step, k)
    local takes, cost, any = {}, 0, false
    local function need(id, qty)
      local short = qty - math.max(0, (have[id] or 0) - (used[id] or 0))
      if short > 0 and wantLeft[id] then
        local n = amount(id, math.min(short, wantLeft[id]))
        if n > 0 then takes[id], cost, any = n, cost + newSlots(id, n), true end
      end
    end
    for id, per in pairs(step.perCraft or {}) do need(id, per * k) end
    for id, n in pairs(step.fixed or {}) do if not takes[id] then need(id, n) end end
    return takes, cost, any
  end

  local stopped = false
  for _, step in ipairs(a.steps or {}) do
    local crafts = math.max(1, step.crafts or 1)
    local takes, cost, any = takesFor(step, crafts)
    local fitted = crafts
    if any and cost > budget then
      fitted = 0
      for k = crafts - 1, 1, -1 do
        takes, cost = takesFor(step, k)
        if cost <= budget then fitted = k break end
      end
    end
    if fitted == 0 then
      plan.stoppedAt = step.name
      stopped = true
      break
    end
    for id, n in pairs(takes) do commit(id, n) end
    budget = budget - cost
    if fitted < crafts then
      plan.partial = step.name
      stopped = true
      break
    end
    if any then plan.steps = plan.steps + 1 end
    for id, per in pairs(step.perCraft or {}) do used[id] = (used[id] or 0) + per * crafts end
    for id, n in pairs(step.fixed or {}) do used[id] = (used[id] or 0) + n end
  end

  -- What's left once your own steps are served (materials for alts, mostly): a piece at a time
  -- while it fits, in item order so the result doesn't depend on table order.
  if not stopped then
    local ids = {}
    for id in pairs(wantLeft) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      while wantLeft[id] do
        local chunks = a.chunks and a.chunks[id]
        local n = chunks and (chunks[next_[id] or 1] or 0) or wantLeft[id]
        if n <= 0 then break end
        local cost = newSlots(id, n)
        if cost > budget then
          if chunks then break end
          -- the bank splits stacks: take what fits in the slots left
          local room = (slots[id] or 0) + budget
          n = math.min(n, room * stackOf(id) - (have[id] or 0))
          if n <= 0 then break end
          cost = newSlots(id, n)
        end
        commit(id, n)
        budget = budget - cost
        if chunks and not chunks[next_[id]] then wantLeft[id] = nil end
      end
    end
  end

  plan.left = next(wantLeft) ~= nil
  return plan
end

-- After a take that stopped short: what's still waiting and why. where = "in the mail", say.
function Gather.StopNote(plan, where)
  if not (plan and plan.left) then return end
  local from = plan.partial or plan.stoppedAt
  return ("Your bags are nearly full, so the rest%s stays %s: craft these first, then take more."):format(
    from and (" (from " .. from .. " on)") or "", where)
end
