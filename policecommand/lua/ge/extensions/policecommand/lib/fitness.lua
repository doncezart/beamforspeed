-- Is this police car still any use? Judged by the ground it covers, not by whether it moves: a car that wriggles,
-- spins its wheels, drives in circles or crawls along on a bent wheel gets nowhere, whatever its speedometer says.
-- Plain numbers only and no game calls, so it can be tested on recorded chases.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max

local WINDOW = 10      -- s, how far back it looks
local STRUGGLING = 8   -- s of bad progress before the others stop counting on it
local FINISHED = 34    -- s of bad progress before it is given up on
local FINISHED_BROKEN = 6 -- the same for a car that lost a wheel or its engine
local STUCK = 1.7      -- after that, a car that does not move at all is given up on so much faster
local LAME, LAME_OUT = 3, 8 -- s that a car does not get any faster although nothing is in its way: the others go past it / it is out
local LOOK = 6         -- s it looks at for that
local FREE = 5.5       -- m/s over the last 2 s: it is out, whatever happened before

function M.new() return {n = 0, timer = 0, sum = 0, bad = 0, weak = 0, v = {}, g = {}, k = 0, soon = 0} end

-- Something is broken in it: it has clear road and the driver wants to go much faster, but nothing happens.
local function lame(f, speed, given, dt)
  f.soon = f.soon - dt
  if f.soon > 0 then return end
  f.soon = 0.5
  local n = LOOK * 2
  f.k = f.k + 1
  f.v[f.k], f.g[f.k] = speed, min(40, given or speed)
  f.v[f.k - n], f.g[f.k - n] = nil, nil
  if f.k < n then return end
  local early, late, wanted = 0, 0, 0
  for i = 1, n do
    local v = f.v[f.k - n + i]
    if i <= n / 2 then early = early + v else late = late + v end
    wanted = wanted + f.g[f.k - n + i]
  end
  early, late, wanted = early / n * 2, late / n * 2, wanted / n
  local v = (early + late) * 0.5
  if v > 1.5 and v < 19 and wanted > v * 1.5 + 4 and late - early < 2.5 then f.weak = f.weak + 0.5 else f.weak = max(0, f.weak - 0.5) end
end

-- want: the speed it was told to drive. broken: a wheel is off or the engine is dead.
-- speed, given: how fast it is and what its driver is going for right now, after looking at the road (nil: it manoeuvres, or not known)
function M.update(f, x, y, want, broken, dt, speed, given)
  if speed then lame(f, speed, given, dt) end
  f.sum = f.sum + min(30, abs(want)) * dt
  f.timer = f.timer + dt
  if f.timer >= 1 then
    f.n = f.n + 1
    f[f.n] = {x, y, f.sum / f.timer}
    f[f.n - WINDOW - 1] = nil
    local old = f[f.n - WINDOW]
    if old then
      local wanted = 0
      for i = f.n - WINDOW + 1, f.n do wanted = wanted + f[i][3] end
      wanted = wanted / WINDOW
      local got = sqrt((x - old[1]) ^ 2 + (y - old[2]) ^ 2) / WINDOW
      if wanted > 1.5 and got < 0.25 then f.bad = f.bad + f.timer * (f.bad > STRUGGLING and STUCK or 1)
      elseif wanted > 1.5 and got < max(0.8, wanted * 0.25) then f.bad = f.bad + f.timer
      elseif wanted > 8 and got < wanted * 0.45 then f.bad = f.bad + f.timer * (wanted > 20 and 1.2 or 0.6) -- too slow to be in a chase
      elseif wanted > 1.5 then f.bad = max(0, f.bad - 3 * f.timer) end
    end
    -- The look back is long, so a car that just got loose would count as stuck for seconds more, and creep while the suspect gets away
    local then_ = f[f.n - 2]
    f.moving = then_ and sqrt((x - then_[1]) ^ 2 + (y - then_[2]) ^ 2) / 2 > FREE or false
    f.timer, f.sum = 0, 0
  end
  f.struggling = f.bad > STRUGGLING and not f.moving
  f.finished = f.bad > (broken and FINISHED_BROKEN or FINISHED) + (f.moving and 10 or 0) -- driving in circles counts as moving, but not for ever
  f.lame = f.weak > LAME
  f.finished = f.finished or f.weak > LAME_OUT
  return f
end

return M
