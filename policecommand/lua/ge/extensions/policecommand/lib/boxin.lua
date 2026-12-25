-- Boxing the suspect in on purpose: one car in front, one beside it, one behind. They agree on it first, nobody attacks while they get into
-- place, and then the one in front gets slower and slower. Without this it only happened by chance, and the ramming broke it up.
-- Plain numbers and no game calls, so it can be tested outside BeamNG.
--
-- plan.phase: gather  everybody goes to their place. No car in front yet: dispatch sends one (plan.call)
--             close   the front car comes down to its bumper, the side car draws level
--             hold    shut: slower and slower, all three lean on it
-- plan.front, plan.beside, plan.rear = cars. plan.done = over, plan.why = in plain words, plan.won = it stands

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local abs, min, max = math.abs, math.min, math.max
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local WAIT, GATHER, CLOSE = 26, 18, 12   -- s: for a car from ahead, for the places, to shut it
local SLOW = 2.6                         -- m/s2: how the front car brakes once it is shut

local BUSY = {post = true, gate = true, side = true, rolling = true, search = true, free = true, block = true}
local function usable(u) return not (u.out or u.gone or u.joining or u.trapped or u.finished or u.lame) and (u.facing or 1) > 0.5 and not (u.solo and BUSY[u.solo.job]) end

-- the car furthest in front that is any use there: it is in front of the suspect and not too far on
local function frontCar(units, suspect, a, b)
  local best, most
  for _, u in ipairs(units) do if u ~= a and u ~= b then
    local half = (u.length + suspect.length) * 0.5
    if usable(u) and u.s > half + 1 and u.s < 170 and abs(u.l) < 12 and not (u.solo and u.solo.job ~= 'lead') then
      local value = -u.s + 12 * (u.power and u.power.heavy or 0.3)
      if not best or value > most then best, most = u, value end
    end
  end end
  return best
end

-- left, right: metres from the suspect to the edges of the road
function M.plan(units, suspect, left, right)
  if suspect.speed < 9 or suspect.speed > 62 or left + right < 6.2 then return end
  local near = {}
  for _, u in ipairs(units) do if usable(u) and not u.solo and u.s < 4 and u.s > -45 then near[#near + 1] = u end end
  local front = frontCar(units, suspect)
  if #near < 2 then return end
  table.sort(near, function(a, b) if a.s ~= b.s then return a.s > b.s end return tostring(a.id) < tostring(b.id) end)
  local side = left > right and -1 or 1 -- where it could get out
  local plan = {phase = 'gather', time = 0, phaseTime = 0, front = front, side = side, call = not front, shut = 0, away = 0, slots = {}}
  -- beside it goes who is further on already and quick, behind it the other one
  local a, b = near[1], near[2]
  if (b.power and b.power.fast or 0.5) > (a.power and a.power.fast or 0.5) + 0.25 and b.s > a.s - 12 then a, b = b, a end
  plan.beside, plan.rear = a, b
  plan.runner = not front and near[3] or nil -- nobody ahead: this one tries to get past, while dispatch looks for one further on
  if abs(a.l) > 1.5 and a.s > -suspect.length and (a.l < 0 and left or right) > suspect.width * 0.5 + a.width + 0.3 then plan.side = a.l < 0 and -1 or 1 end
  return plan
end

local function finish(plan, why, won) plan.done, plan.why, plan.won = true, why, won return plan end

-- Until there is a car in front only the one that tries to get there has a place, the others go on as before: no let-up while it waits
function M.part(plan, u)
  if not plan or plan.done then return end
  if not plan.front then return u == plan.runner and 'runner' or nil end
  return u == plan.front and 'front' or u == plan.beside and 'side' or u == plan.rear and 'rear' or nil
end

-- is somebody waiting ahead of it who could be the front car? Then now is the moment
function M.chance(units, suspect)
  local u = frontCar(units, suspect)
  return u and u.s < 40 + 3 * max(0, suspect.speed - u.speed) + 0.8 * suspect.speed
end

function M.update(plan, units, suspect, left, right, drift, fury, dt)
  plan.time, plan.phaseTime = plan.time + dt, plan.phaseTime + dt
  local v = suspect.speed
  local a, b = plan.beside, plan.rear
  if suspect.speed < 2.5 and plan.phase == 'hold' then return finish(plan, 'It is boxed in', true) end
  for _, name in ipairs({'front', 'beside', 'rear'}) do
    local u = plan[name]
    if u and not usable(u) then return finish(plan, u.name .. ' is out of it') end
  end
  if not plan.front then
    plan.front = frontCar(units, suspect, a, b)
    if plan.front then plan.call, plan.phaseTime = false, 0
    elseif plan.time > WAIT then return finish(plan, 'Nobody could get in front') end
  end
  local f = plan.front
  local need = suspect.width * 0.5 + a.width + 0.2
  local free = plan.side < 0 and left or right
  if plan.phase ~= 'hold' and free < need and (plan.side < 0 and right or left) > need + 0.5 then plan.side = -plan.side end

  local fh, ah, bh = f and (f.length + suspect.length) * 0.5, (a.length + suspect.length) * 0.5, (b.length + suspect.length) * 0.5
  local gap = f and f.s - fh or 99
  if f and f.s < 0 then return finish(plan, 'It got past ' .. f.name) end
  local level = abs(a.s) < 3 and a.l * plan.side > 0 and abs(a.l) < (a.width + suspect.width) * 0.5 + 2
  local tail = b.s > -bh - 9 and b.s < 0
  if a.s < -60 or b.s < -80 or f and f.s > 220 then plan.away = plan.away + dt else plan.away = max(0, plan.away - dt) end
  if plan.away > 2 then return finish(plan, 'They could not stay with it') end

  if plan.phase == 'gather' then
    if f and gap < 18 + 0.3 * v and a.s > -ah - 8 and tail then plan.phase, plan.phaseTime = 'close', 0
    elseif f and plan.phaseTime > GATHER then return finish(plan, 'They did not get into place') end
  elseif plan.phase == 'close' then
    if gap < 5 and level and tail then plan.shut = plan.shut + dt else plan.shut = 0 end
    if plan.shut > 0.3 then plan.phase, plan.phaseTime, plan.v = 'hold', 0, v
    elseif plan.phaseTime > CLOSE then return finish(plan, 'They could not shut it') end
  else
    plan.open = (gap > 9 or not level and abs(a.s) > 7) and (plan.open or 0) + dt or 0
    if plan.open > 1.4 then return finish(plan, 'It got out of the box') end
    plan.v = max(0, min(plan.v, v + 0.5) - (SLOW + fury) * dt)
  end

  -- places: s, l, extra, push, top speed, at least so much faster, words
  local slots, on = plan.slots, plan.phase
  local goal = (a.width + suspect.width) * 0.5
  if f then
    local p = slots.front or {}; slots.front = p
    local near = on == 'gather' and 12 + 0.2 * v or 2
    p.s, p.l, p.extra, p.push = fh + near, clamp(drift * 0.6 + (on == 'gather' and 0 or -plan.side * 0.45), -1.8, 1.8), 0, on ~= 'gather' and gap < 6
    p.top = on == 'hold' and plan.v or gap > near + 25 and max(6, v - min(12, 4 + gap * 0.06)) or gap > near + 1.5 and v - 1 - min(4, (gap - near) * 0.25) or nil
    p.text = on == 'hold' and 'Slowing you down' or on == 'close' and 'Shutting the front' or 'Taking the front'
  end
  local p = slots.side or {}; slots.side = p
  local out = on == 'gather' and 0.9 or on == 'close' and 0.45 or 0.05
  p.s, p.l, p.extra, p.push = on == 'gather' and (plan.front and -2.5 or -ah - 1.5) or 0.4, plan.side * (goal + out), 0, on == 'hold'
  p.least = on ~= 'hold' and a.s < -2.5 and plan.front and 3 or nil
  p.text = (on == 'hold' and 'Holding your ' or 'Taking your ') .. (plan.side < 0 and 'left' or 'right') .. ' side'
  p = slots.rear or {}; slots.rear = p
  p.s, p.l, p.extra, p.push = -bh - (on == 'gather' and 5 or on == 'close' and 2 or 0), -plan.side * (on == 'hold' and 0.2 or 0.5), on == 'hold' and 0.3 or 0, on == 'hold'
  p.text = on == 'hold' and 'Closed behind you' or 'Taking the rear'
  if plan.runner and not f then
    p = slots.runner or {}; slots.runner = p
    local u = plan.runner
    local s = left > right and -1 or 1
    if plan.side == s and min(left, right) > suspect.width * 0.5 + u.width + 0.3 then s = -s end -- not through the side car
    p.s, p.l, p.extra, p.push, p.least, p.text = (u.length + suspect.length) * 0.5 + 8, u.s > suspect.length + 1 and u.l * 0.5 or s * ((u.width + suspect.width) * 0.5 + 0.7), 1, false, 5 + 2 * fury, 'Going past to get in front'
  end
  return plan
end

return M
