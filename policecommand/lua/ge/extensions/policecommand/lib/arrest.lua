-- Catching the suspect: a meter that fills while it stands still with police close by. Nobody has to touch it.
-- Plain numbers only and no game calls, so it can be tested on recorded chases.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, min, max = math.sqrt, math.min, math.max

local CLOSE = 25                  -- m, police this close count
local TIME = {8, 6, 4.5}          -- s it takes with one, two, three or more cars close
local ROOM = 5                    -- m it may shuffle about and still count as stopped
local FAR, FAR_WAIT, FAR_TIME = 50, 12, 15 -- it cannot get away and the police cannot get close either

function M.new() return {meter = 0, still = 0} end

-- returns the meter, 0 to 1. It stays at 1 once it is full.
function M.update(a, x, y, speed, units, dt)
  if a.meter >= 1 then return 1 end
  if not a.x or (x - a.x) ^ 2 + (y - a.y) ^ 2 > ROOM * ROOM or speed > 5 then a.x, a.y, a.still = x, y, 0 end
  a.still = a.still + dt
  local close, nearest = 0, math.huge
  for _, u in ipairs(units) do
    local d = sqrt((u.x - x) ^ 2 + (u.y - y) ^ 2)
    if d < CLOSE then close = close + 1 end
    nearest = min(nearest, d)
  end
  a.close = close
  if a.still < 1.5 then a.meter = max(0, a.meter - dt / 4)
  elseif close > 0 then a.meter = min(1, a.meter + dt / TIME[min(close, #TIME)])
  elseif a.still > FAR_WAIT and nearest < FAR then a.meter = min(1, a.meter + dt / FAR_TIME) end
  return a.meter
end

return M
