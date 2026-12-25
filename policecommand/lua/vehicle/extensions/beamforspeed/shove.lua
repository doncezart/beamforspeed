-- How hard the nitrous pushes, and how much faster the fuel goes than in the real world.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

local M = {}

local min, max, abs = math.min, math.max, math.abs
local function clamp(v, a, b) return v < a and a or v > b and b or v end

M.LEAST, M.MOST = 40, 260            -- kW a shot of nitrous has at least and at most
M.TORQUE = 0.75                    -- share of the engine's own best torque it may add: more than that only makes the clutch slip
M.ELECTRIC = 0.45                  -- share of extra torque for electric cars, which have nothing to burn
M.ALOFT = 0.5                      -- with fewer wheels than this on the ground there is nothing to push against

-- kW: 65 % of what a small engine has, 40 % of a very strong one (500 kW)
function M.shot(watts)
  local kw = max(0, watts or 0) / 1000
  return clamp(kw * (0.65 - 0.25 * clamp((kw - 100) / 400, 0, 1)), M.LEAST, M.MOST)
end

-- 0 to 1: how much of it the engine gets at this speed. It ends below the limit of the engine (rad/s), so it can never push it over
function M.revs(now, limit) return clamp((limit - now) / (limit * 0.05), 0, 1) end

-- m/s, about how fast a car with this much power (watts) gets: where the air takes everything the wheels give
function M.topSpeed(watts) return clamp((max(20000, watts or 0) * 0.8 / 0.43) ^ (1 / 3), 38, 115) end

-- 0 to 1: how much of the nitrous this moment allows. ground: share of the wheels on the ground. up: z of the car's roof direction
function M.share(speed, top, steer, ground, up)
  if ground < M.ALOFT or up < 0.6 or speed < -1 then return 0 end
  local straight = 1 - 0.75 * clamp((abs(steer) - 0.25) / 0.5, 0, 1)
  local room = clamp((top * 1.06 - speed) / (top * 0.3), 0, 1) -- fades near the top speed and ends a little above it
  return straight * room * clamp((ground - M.ALOFT) / (1 - M.ALOFT) + 0.4, 0, 1)
end

-- How many times faster the tank empties than for real, so that a full one lasts so many minutes of hard driving in every car.
-- energy: J in a full tank. watts: the engine's best. Hard driving takes about a third of that on average.
local HARD, WASTE = 0.33, {fuel = 0.3, electric = 0.88}
function M.thirst(energy, watts, electric, minutes)
  if not energy or energy <= 0 or not watts or watts <= 0 then return 1 end
  local real = energy / (watts * HARD / (electric and WASTE.electric or WASTE.fuel)) -- s
  return clamp(real / (max(1, minutes) * 60), 1, 40)
end

return M
