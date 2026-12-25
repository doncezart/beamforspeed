-- Somebody sits in the broken car that the player pushes (event 'lane', beamforspeed/lib/eventkinds.lua): no engine, but a wheel and a brake.
-- They steer it to the right, off the road, keep it from rolling into the other lane, brake when it gets fast, and stop it where it is out of the way.

local M = {}

local MOST = 0.35      -- rad to the road at most, about 20 degrees: more than that and a push from behind turns it round
local FAST = 7         -- m/s: from here on the driver brakes a little
local GAIN = 2.6       -- of the wheel per rad that the car points the wrong way

local min, max, abs = math.min, math.max, math.abs

local on, x0, y0, dx, dy, goal = false
local wheel, hold = 0, 0 -- hold: what it takes against a push on one corner, learned on the way

local function pedal(brake) input.event('brake', brake, FILTER_DIRECT) end

-- px, py: a point on the line it stands on now, dirX, dirY: along the road, right: m to the right of that line where it has to go
function M.start(px, py, dirX, dirY, right)
  local len = max(0.001, math.sqrt(dirX * dirX + dirY * dirY))
  x0, y0, dx, dy, goal = px, py, dirX / len, dirY / len, right
  on, wheel, hold = true, 0, 0
end

function M.stop()
  if not on then return end
  on = false
  input.event('steering', 0, 'FILTER_AI', nil, nil, nil, 'ai')
end

-- What the driver does. right: m to the right of the line, off: rad the car points to the right of the road, speed along the road in m/s.
-- Returns the wheel (-1..1, right is +), the brake (0..1) and by how much it points the wrong way. Nothing of the game in here, so that it can be tested
function M.plan(right, off, speed, to)
  local rest = to - right
  local want = max(-MOST, min(MOST, rest * 0.16))
  local brake = speed > FAST and min(0.5, (speed - FAST) * 0.12) or 0
  if right < -1.2 then brake = max(brake, speed > 1 and 0.6 or 0) end -- it drifts into the other lane: hold it, and let the next push start from here
  if rest < 0.5 then brake = 1 end -- there
  return max(-1, min(1, (want - off) * GAIN)), brake, want - off
end

function M.updateGFX(dt)
  if not on then return end
  local p, d = obj:getPosition(), obj:getDirectionVector()
  local v = obj:getVelocity()
  local right = (p.x - x0) * dy - (p.y - y0) * dx
  local off = math.atan2(d.x * dy - d.y * dx, d.x * dx + d.y * dy)
  local speed = v.x * d.x + v.y * d.y
  if speed < -0.3 then off = -off end -- pushed backwards the wheel works the other way round
  local steer, brake, wrong = M.plan(right, off, abs(speed), goal)
  if abs(speed) > 0.5 then hold = max(-0.6, min(0.6, hold + wrong * 1.5 * dt)) end
  steer = max(-1, min(1, steer + hold))
  wheel = wheel + max(-2.5 * dt, min(2.5 * dt, steer - wheel))
  input.event('steering', wheel, 'FILTER_AI', nil, nil, nil, 'ai') -- like the game's own AI: right is +
  pedal(brake)
  if brake >= 1 and abs(speed) < 0.4 then
    input.event('parkingbrake', 1, FILTER_DIRECT)
    M.stop()
  end
end

M.onReset = M.stop

return M
