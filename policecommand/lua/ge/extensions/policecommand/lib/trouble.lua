-- Places where a police car got stuck, rolled over or slid back down, and slopes too steep to follow.
-- One car learning the hard way is enough: the next ones go round by road.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, min, max = math.sqrt, math.min, math.max
local NEAR = 11       -- m around a bad place that count as the same place
local FORGET = 240    -- s
local BEHIND = 260    -- m, how far back along the trail a car looks

function M.new() return {} end

function M.add(list, x, y, time, why)
  for _, p in ipairs(list) do
    if (p.x - x) ^ 2 + (p.y - y) ^ 2 < NEAR * NEAR then
      p.count, p.time, p.why = p.count + 1, time, why
      return p
    end
  end
  local p = {x = x, y = y, count = 1, time = time, why = why}
  list[#list + 1] = p
  if #list > 40 then table.remove(list, 1) end
  return p
end

function M.at(list, x, y, time)
  for _, p in ipairs(list) do
    if time - p.time < FORGET and (p.x - x) ^ 2 + (p.y - y) ^ 2 < NEAR * NEAR then return p end
  end
end

-- the steepest slope a car can drive up: grip decides, a proper off-roader does better
function M.climb(grip, offroad) return min(offroad and 0.7 or 0.5, max(0.12, grip * (offroad and 0.75 or 0.55))) end

-- Is the suspect's trail between this car and the suspect something it can drive?
-- Returns nil if so, else the place on the trail (s) where it ends, and the reason.
function M.blocked(list, tracker, u, grip, time)
  local up = M.climb(grip, u.offroader)
  local from = max(u.s, -BEHIND)
  if from > -10 then return end
  local _, _, z0 = tracker:pointAt(from, 0)
  local zs, n = {z0}, 1
  for s = from + 4, -4, 4 do
    local x, y, z = tracker:pointAt(s, 0)
    n = n + 1
    zs[n] = z
    if n > 2 then
      local slope = (z - zs[n - 2]) / 8
      if slope > up then return s - 8, 'too steep' end
      if slope < -0.75 then return s - 8, 'a drop' end
    end
    if tracker:offRoadAt(s) then
      local p = M.at(list, x, y, time)
      if p and (p.count > 1 or not u.offroader) then return s, p.why end
    end
  end
end

return M
