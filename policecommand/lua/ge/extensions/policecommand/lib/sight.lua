-- Can somebody in one car see another car? One rule for all: offences, the radar, witnesses, the chase and the search.
-- A road above or below is another world: from under a bridge nobody sees who drives over it, and nobody up there sees who is below.
-- No game calls of its own, so it can be tested outside BeamNG: new(ray, ground)
--   ray(x, y, z, dx, dy, dz, dist) -> metres until something solid that belongs to the map, dist when there is nothing
--   ground(x, y, z) -> height of the first surface below that place (a very low number when there is none)
-- Cheap: one ray, and only when the two are at different heights up to three looks at the ground. Ask the simple things (distance) first.

local M = {}

local sqrt, abs = math.sqrt, math.abs
M.LEVEL = 3.5            -- m up or down: as much as a road goes up by itself on the way to somebody near
M.HIGH = 12              -- m: further up or down than this it is another road, whatever is between
local EYE, ROOF = 1, 0.7 -- m above the reference point of a car: the eyes of the driver, and what he looks for
local DECK = 3           -- m: with so much air under the road it is a bridge

-- Does the road of the upper one stop somewhere on the way to the lower one? Then they are on two levels
local function levels(S, hx, hy, hz, lx, ly, lz)
  local under = S.ground(hx, hy, hz - 1.8) -- from below the deck. On the ground there is nothing further down
  if not under or under < hz - 60 or under > hz - DECK then return false end
  for i = 1, 2 do -- a ramp or a sloping bridge is still there on the way down
    local t = i / 3
    local z = hz + (lz - hz) * t
    local s = S.ground(hx + (lx - hx) * t, hy + (ly - hy) * t, z + 1.5)
    if not s or s < z - 2 then return true end
  end
  return false
end

-- from: the one who looks, at: the one who is looked at
function M.sees(S, fx, fy, fz, ax, ay, az)
  fz, az = fz or 0, az or 0
  local dx, dy, dz = ax - fx, ay - fy, az + ROOF - fz - EYE
  local d, up = sqrt(dx * dx + dy * dy + dz * dz), az - fz
  if abs(up) > M.HIGH and abs(up) > 0.12 * d then return false end -- far away on a hill road it can be more
  if d < 4 then return true end
  local other = abs(up) > M.LEVEL
  -- on the level a kerb or a bump right at the car does not hide it. From above or below that is the edge of the bridge
  if S.ray(fx, fy, fz + EYE, dx / d, dy / d, dz / d, d) < d - (other and 0.8 or 3) then return false end
  if not other then return true end
  if up > 0 then return not levels(S, ax, ay, az, fx, fy, fz) end
  return not levels(S, fx, fy, fz, ax, ay, az)
end

function M.new(ray, ground) return {ray = ray, ground = ground, sees = M.sees} end

-- With the functions of the game
local game
function M.game()
  if game then return game end
  local from, dir = vec3(), vec3()
  game = M.new(function(x, y, z, dx, dy, dz, dist)
    from:set(x, y, z) dir:set(dx, dy, dz)
    return castRayStatic(from, dir, dist)
  end, function(x, y, z)
    from:set(x, y, z)
    return be:getSurfaceHeightBelow(from)
  end)
  return game
end

return M
