-- The rolling roadblock: two or three police cars ahead of the suspect drive side by side, close the road and slow down together.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
--
-- plan.slots[u] = {s, l, speed, push}. speed is the whole answer: staying level with the others, bends and the closing speed
-- are already in it, so whoever drives the car there must not add a correction for s. l is the place sideways as always.
-- plan.phase: gather  everybody takes a lane, the front one waits for the others
--             slow    side by side, slowing down, moving sideways with the suspect
--             hold    crawling, then standing. plan.closed = the suspect has stopped behind them
-- plan.done = over, plan.why = the reason in plain words, plan.side = -1 / 1 when it got through on the left / right
--
-- Sideways everything is reckoned from the middle of the road (c), not from the suspect: it moves about, the road does not.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, abs, min, max, exp, atan2 = math.sqrt, math.abs, math.min, math.max, math.exp, math.atan2
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local TWO, THREE = 9.7, 14.2  -- m, road two and three cars can close (as roomLeft + roomRight: half a metre more than the asphalt)
local EDGE = 1.6              -- same as in pathframe: its path stays this far from the edge of the road
local VERGE = 0.3             -- m, roomLeft and roomRight reach this far past the asphalt
local LEVEL = 1.5             -- m, "side by side"
local BUSY = {free = true, post = true, gate = true, block = true, cutoff = true, around = true, search = true, side = true}

local function half(u, suspect) return (u.length + suspect.length) * 0.5 end

-- how far right of the middle of the road the suspect's path runs at s
local function lineAt(tracker, s)
  local offset = tracker.roadOffset or 0
  if tracker.wayOff then return offset end
  local edge = max(0.5, (tracker.radius or 5) - EDGE)
  return offset + (clamp(offset, -edge, edge) - offset) * clamp(s / 25, 0, 1)
end

local function gripOf(u, env) return min(u.grip or 1, env.grip or 0.8) end

local function usable(u)
  return not (u.out or u.gone or u.joining or u.trapped or u.finished) and not (u.solo and BUSY[u.solo.job])
end

-- how many cars this road takes, or nil: too narrow for two or too wide for three
function M.cars(width)
  return width >= 4.8 and (width <= TWO and 2 or width <= THREE and 3) or nil
end

---------------------------------------------------------------------------------------------------
-- Is there a chance?
---------------------------------------------------------------------------------------------------

-- seconds these cars need to get side by side, and the metres left to the suspect by then
local function lineUp(set, suspect, tracker, env, width)
  local rear, front, n = set[1], set[1], #set
  for _, u in ipairs(set) do
    if u.s < rear.s then rear = u end
    if u.s > front.s then front = u end
  end
  local grip = gripOf(rear, env)
  local pull = (1.8 + 2.2 * (rear.power and rear.power.fast or 0.5)) * clamp(grip / 0.8, 0.4, 1)
  local slower = max(0, suspect.speed - rear.speed)
  local across = 0 -- the longest way sideways; lanes go from left to right in the order they are in now
  for _, u in ipairs(set) do
    local lane, c = 1, u.l + lineAt(tracker, u.s)
    for _, other in ipairs(set) do
      local oc = other.l + lineAt(tracker, other.s)
      if other ~= u and (oc < c or oc == c and other.s > u.s) then lane = lane + 1 end
    end
    across = max(across, abs(c - ((lane - 0.5) / n - 0.5) * width))
  end
  local time = max((front.s - rear.s) / 5 + slower / pull, across / (2 * clamp(grip / 0.7, 0.5, 1))) + 0.6
  return time, rear.s - half(rear, suspect) - slower * slower / (2 * pull) - 1.5 * time
end

function M.plan(units, suspect, tracker, env)
  local speed, grip = suspect.speed, env.grip or 0.8
  if not tracker.onRoad or tracker.wayOff or env.offRoad or env.lost or env.spikes or speed < 9 or speed > 55 or grip < 0.3 then return end
  if (tracker.knownTo or 0) < 110 then return end
  local width = env.roomLeft + env.roomRight
  local n = M.cars(width)
  if not n then return end
  local list = {}
  for _, u in ipairs(units) do
    if usable(u) and u.s > half(u, suspect) + 8 and u.s < 170 and (u.facing or 1) > 0.5 and abs(u.l + lineAt(tracker, u.s)) < width * 0.5 + 1 then list[#list + 1] = u end
  end
  if #list < n or tracker:bend(0, min(tracker.knownTo, 170)) > 1 then return end

  local best, bestCost
  local function try(set)
    local wide = 0
    for _, u in ipairs(set) do wide = wide + u.width end
    if wide + 0.6 > width then return end
    local time, left = lineUp(set, suspect, tracker, env, width)
    if time > 12 or left < 9 + speed * 0.15 then return end -- it would be there before they are side by side
    local cost = time
    for _, u in ipairs(set) do -- heavy cars and calm people first
      cost = cost - 2 * (u.power and u.power.heavy or 0.3) + 1.5 * (u.officer and u.officer.brave or 0.5)
    end
    if not best or cost < bestCost then best, bestCost = set, cost end
  end
  for i = 1, #list do
    for k = i + 1, #list do
      if n == 2 then try({list[i], list[k]}) else for m = k + 1, #list do try({list[i], list[k], list[m]}) end end
    end
  end
  if not best then return end

  table.sort(best, function(a, b)
    local ca, cb = a.l + lineAt(tracker, a.s), b.l + lineAt(tracker, b.s)
    if ca ~= cb then return ca < cb end
    return a.s > b.s
  end)
  local plan = {cars = best, need = n, slots = {}, aim = {}, gap = {}, want = {}, phase = 'gather', time = 0, phaseTime = 0, level = 0, away = 0, off = 0, look = 0, side = 0, drift = 0}
  for i, u in ipairs(best) do
    plan.aim[i] = u.l + lineAt(tracker, u.s)
    plan.slots[u] = {s = u.s, l = u.l, speed = u.speed, push = false}
  end
  if M.danger(plan, units, suspect, tracker, env) then return end
  return plan
end

---------------------------------------------------------------------------------------------------
-- While it runs
---------------------------------------------------------------------------------------------------

local function finish(plan, why)
  plan.done, plan.why = true, why
  return plan
end

-- Anything on the road ahead that cars side by side can not get round
function M.danger(plan, units, suspect, tracker, env)
  local front, speed = 0, 0
  for _, u in ipairs(plan.cars) do front, speed = max(front, u.s), max(speed, u.speed) end
  local far = min(178, front + 25 + speed * speed / (8 * (env.grip or 0.8)))
  local wide = (env.roomLeft + env.roomRight) * 0.5 + 1
  local function near(s, l) return s > front + 3 and s < far and abs(l + lineAt(tracker, s)) < wide end
  for _, h in ipairs(env.hazards or {}) do
    local own = false
    for _, u in ipairs(plan.cars) do if h.seat and h.seat == u.seat then own = true end end
    local dx, dy = h.x - suspect.x, h.y - suspect.y
    if not own and dx * dx + dy * dy < (far + 20) ^ 2 then
      local s, l = tracker:project(h.x, h.y, h.dx, h.dy)
      local reach = max(0, abs(l + lineAt(tracker, s)) - (h.half or 1)) -- its nearest end
      if near(s, reach - lineAt(tracker, s)) then return true end
    end
  end
  for _, u in ipairs(units) do
    if not plan.slots[u] and not u.gone and near(u.s, u.l) and ((u.facing or 1) < 0.3 or u.speed < speed - 8) then return true end
  end
  for _, c in ipairs(env.traffic or {}) do -- other people's cars, if somebody hands them over
    local dx, dy = c.x - suspect.x, c.y - suspect.y
    if dx * dx + dy * dy < (far + 20) ^ 2 then
      local s, l = tracker:project(c.x, c.y)
      local _, _, _, px, py = tracker:pointAt(s, 0)
      if near(s, l) and (c.dx * px + c.dy * py) * c.speed < speed - 8 then return true end
    end
  end
  return false
end

-- Shares the free width out between the cars and the edges of the road: the gap the suspect goes for becomes small,
-- the others stay too narrow for it as long as there is enough car for the road.
local function lanes(plan, left, right, edgeL, edgeR, target, allowed)
  local cars, gap = plan.cars, plan.gap
  local n, free = #cars, right - left
  for _, u in ipairs(cars) do free = free - u.width end
  free = max(0, free)
  local even = free / (n + 1)
  if even >= allowed - 0.05 and even < allowed + 0.13 then allowed = allowed + 0.15 end -- it just fits: a little play to shift around
  local at, sum = left, 0
  for j = 1, n + 1 do
    local d = at + even * 0.5 - target
    gap[j] = 1 - 0.65 * exp(-d * d / 3)
    sum = sum + gap[j]
    at = at + even + (cars[j] and cars[j].width or 0)
  end
  local over, slack = 0, 0
  for j = 1, n + 1 do
    gap[j] = gap[j] * free / sum
    if even < allowed then
      if gap[j] > allowed then over, gap[j] = over + gap[j] - allowed, allowed else slack = slack + allowed - gap[j] end
    end
  end
  at = left
  for j = 1, n do
    if over > 0 and slack > 0 then gap[j] = gap[j] + over * (allowed - gap[j]) / slack end
    if j > 1 then gap[j] = max(0.45, gap[j]) end -- doors do not touch
    at = at + gap[j]
    local w = cars[j].width
    plan.want[j] = clamp(at + w * 0.5, edgeL + w * 0.5 - 0.2, edgeR - w * 0.5 + 0.2)
    at = at + w
  end
end

function M.update(plan, units, suspect, tracker, env, dt)
  if plan.done then return plan end
  plan.time, plan.phaseTime = plan.time + dt, plan.phaseTime + dt
  local cars, slots = plan.cars, plan.slots

  -- did the suspect leave this road?
  plan.off = (not tracker.onRoad or env.offRoad or tracker.wayOff) and plan.off + dt or 0
  if plan.off > 1.2 then return finish(plan, 'It left the road') end
  local lost, behind = 0, nil
  for _, u in ipairs(cars) do
    if u.s < -1 and abs(u.l) < 9 and (u.facing or 1) > 0 then behind = u end
    if (u.facing or 1) < 0.2 or abs(u.l) > 14 then lost = lost + 1 end
  end
  if behind then
    plan.side = behind.l > 0 and -1 or 1
    return finish(plan, plan.side < 0 and 'It got through on the left' or 'It got through on the right')
  end
  plan.lost = lost == #cars and (plan.lost or 0) + dt or 0
  if plan.lost > 0.5 then return finish(plan, 'It turned off') end

  -- one of ours gone: the others only carry on if they still close the road
  local sum = 0
  for _, u in ipairs(cars) do sum = sum + u.s end
  for i = #cars, 1, -1 do
    local u = cars[i]
    local slot = slots[u]
    local mean = #cars > 1 and (sum - u.s) / (#cars - 1) or u.s
    slot.astray = plan.phase ~= 'gather' and (abs(u.s - mean) > 12 or (u.facing or 1) < 0.5) and (slot.astray or 0) + dt or 0
    if not usable(u) or slot.astray > 1.5 then
      sum = sum - u.s
      table.remove(cars, i)
      table.remove(plan.aim, i)
      slots[u] = nil
      plan.dropped = u
    end
  end
  local width = env.roomLeft + env.roomRight
  if #cars < 2 or #cars < (M.cars(width) or 9) then
    -- a slightly wider or narrower bit of road is no reason to stop, a missing car is
    plan.wide = (plan.wide or 0) + dt
    if #cars < 2 or plan.dropped or plan.wide > 2 then return finish(plan, plan.dropped and plan.dropped.name .. ' dropped out' or 'The road is too wide here') end
  else plan.wide = 0 end

  plan.look = plan.look - dt
  if plan.look <= 0 then
    plan.look = 0.25
    if M.danger(plan, units, suspect, tracker, env) then return finish(plan, 'Something on the road ahead') end
  end

  -- where the suspect is going sideways
  local offset = tracker.roadOffset or plan.offset or 0
  if plan.offset and dt > 0 then
    local move = offset - plan.offset
    if abs(move) > 1.2 then -- another line for the road, not a real move
      plan.drift = 0
      for i, u in ipairs(cars) do plan.aim[i] = u.l + lineAt(tracker, u.s) end
    else plan.drift = plan.drift + (clamp(move / dt, -6, 6) - plan.drift) * min(1, dt * 6) end
  end
  plan.offset = offset

  local n, mean, rear, front, slowest, grip = #cars, sum / #cars, math.huge, -math.huge, 0, env.grip or 0.8
  local gap = math.huge -- from its nose to the first of ours
  for _, u in ipairs(cars) do
    rear, front, slowest = min(rear, u.s), max(front, u.s), slowest + u.speed / n
    gap = min(gap, u.s - half(u, suspect))
    grip = min(grip, u.grip or 1)
  end
  local actual = slowest -- their mean speed

  local target = offset + clamp(plan.drift * 0.8, -2.5, 2.5)
  local habits = env.habits and env.habits.out or env.habits
  if habits and habits.dodge and gap > 6 then target = target + habits.dodge * (habits.sure or 0) * 1.2 end -- it has a favourite side
  local edgeL, edgeR = offset - env.roomLeft, offset + env.roomRight
  lanes(plan, edgeL + VERGE - min(1, env.shoulderLeft or 0), edgeR - VERGE + min(1, env.shoulderRight or 0), edgeL, edgeR, target, suspect.width - 0.25)

  local aside = 0
  for i, u in ipairs(cars) do aside = max(aside, abs(plan.want[i] - u.l - lineAt(tracker, u.s))) end
  local inLine = front - rear < LEVEL and aside < (plan.phase == 'gather' and 1 or 2)
  plan.level = inLine and plan.level + dt or 0
  plan.spread, plan.distance = front - rear, gap

  -- the speed of the line
  local corner = math.huge
  for _, u in ipairs(cars) do corner = min(corner, (tracker:cornerSpeed(u.s, max(8, u.speed), grip, env.gripAt))) end
  local v
  if plan.phase == 'gather' then
    local keep = 22 + suspect.speed * 0.4 -- not in line yet: do not let it come nearer than this
    if inLine then v = suspect.speed - clamp((gap - 8) * 0.15, 1, 8) else v = suspect.speed - clamp((gap - keep) * 0.1, -3, 6) end
    v = clamp(v, actual - 6, actual + 6)
    if not inLine and gap < 3 then return finish(plan, 'It was there too early') end
    if gap > 165 then return finish(plan, 'It stayed too far back') end
    if plan.time > 20 and not inLine then return finish(plan, 'They did not get side by side') end
    if plan.level > 0.3 and (gap < 12 + suspect.speed * 0.5 or plan.time > 20) then plan.phase, plan.phaseTime, plan.v = 'slow', 0, actual end
  end
  if plan.phase ~= 'gather' then
    plan.away = gap > (plan.phase == 'hold' and 25 or 70) and plan.away + dt or 0
    if plan.away > 1.5 then return finish(plan, 'It hung back') end
    local brake = clamp(2.3 * grip / 0.8, 0.9, 2.4)
    if gap < 4 then brake = brake * 0.8 elseif gap > 25 then brake = brake + min(1.5, (gap - 25) * 0.08) * grip end -- it brakes harder than we do: stay near it
    plan.v = max(plan.v - brake * dt, actual - 4)
    -- close behind and still fast: slow it down by leaning on it, not by a crash
    -- (once its nose is between two cars that would only keep it company)
    if suspect.speed > 3 and gap > -1 then plan.v = max(plan.v, min(actual + 1, suspect.speed - 1.5 - max(0, gap) * 0.6)) end
    if plan.v < 3.5 and plan.phase == 'slow' then plan.phase, plan.phaseTime = 'hold', 0 end
    if plan.phase == 'hold' then
      plan.v = suspect.speed < 2 and gap < 15 and 0 or min(max(plan.v, 1.5), 3)
      if plan.phaseTime > 6 then plan.v = 0 end
      if suspect.speed < 1.5 and gap < 15 then plan.closed = true end
    end
    v = plan.v
  end

  -- one place and one speed each
  local rate = (plan.phase == 'gather' and 2.2 or 2.6) * clamp(grip / 0.7, 0.5, 1) * dt
  local bends = 0
  for i, u in ipairs(cars) do
    local slot, line = slots[u], lineAt(tracker, u.s)
    plan.aim[i] = plan.aim[i] + clamp(plan.want[i] - plan.aim[i], -rate, rate)
    slot.s, slot.l = mean, plan.aim[i] - line
    local _, _, _, ax, ay = tracker:pointAt(u.s - 8, 0)
    local _, _, _, bx, by = tracker:pointAt(u.s + 8, 0)
    slot.longer = clamp(1 + atan2(ax * by - ay * bx, ax * bx + ay * by) / 16 * u.l, 0.75, 1.3) -- the outside of a bend is longer
    bends = max(bends, slot.longer)
  end
  v = min(v, corner / max(1, bends))
  plan.speed = v
  for i, u in ipairs(cars) do
    local slot = slots[u]
    local speed = v * slot.longer + clamp((mean - u.s) * 1.2, -6, 4)
    for k, other in ipairs(cars) do -- still behind each other: one lane first, then come up
      local ahead = other.s - u.s - (other.length + u.length) * 0.5
      if k ~= i and ahead > -1 and abs(other.l - u.l) < (other.width + u.width) * 0.5 + 0.2 then
        speed = min(speed, other.speed + sqrt(5 * grip * max(0, ahead - 2)) - 0.3)
      end
    end
    if plan.phase == 'hold' and v <= 0 then speed = mean - u.s > LEVEL and 1 or 0 end
    slot.speed, slot.push = max(0, speed), plan.phase ~= 'gather' and gap < 6
  end
  return plan
end

return M
