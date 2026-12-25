-- The suspect slows down and turns round in the road: one car drives into its flank while it stands across, so that it does not get round.
-- At heat 1 and 2 nobody touches it: there one car drives in front of its nose and stops.
-- Plain numbers and no game calls, so it can be tested outside BeamNG. lib/tactics.lua asks it every frame.

if jit then jit.off(true, true) end -- see tactics.lua
local M = {}

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max

M.WAY, M.FAST = 9, 11          -- m/s: from here on it shows which way it drives; so fast it must have been lately
M.LATELY = 8                   -- s
M.SLOW, M.SLOWER = 9.5, 7      -- m/s: who turns right round, and who only stands across so far. A bend of the road or a junction is taken faster
M.SURE, M.LONGEST = 0.2, 7     -- s until they are sure; s: after that it is something else
M.NEAR, M.FAR = 7, 65          -- m to the car that does it
M.HIT = {8, 4}                 -- m/s it hits with: at least, and so much more with the fury (0 to 1.5): 36 to 50 km/h
M.MOST = 26                    -- m/s: nobody comes in faster than this
M.BRAKE = 5                    -- m/s2 it counts on
M.PAUSE = 5                    -- s until the next one tries it
M.BLOCK = 6.5                  -- m in front of its nose, from middle to middle about 11

function M.new() return {time = 0, fast = -99, count = 0, since = 0, again = 0, on = false, tries = 0} end

-- Is it turning round? s = {x, y, dx, dy, speed, vx, vy}. road: dx, dy of its road, when it follows a bend that is no turn
function M.watch(w, s, dt)
  w.time = w.time + dt
  local vx, vy = s.vx or s.dx * s.speed, s.vy or s.dy * s.speed
  local v = sqrt(vx * vx + vy * vy)
  local along = vx * s.dx + vy * s.dy
  if v > M.WAY and along > 0.8 * v then
    if not w.x then w.x, w.y = s.dx, s.dy end
    local part = min(1, dt / 0.6)
    local x, y = w.x + (s.dx - w.x) * part, w.y + (s.dy - w.y) * part
    local len = sqrt(x * x + y * y)
    if len > 0.1 then w.x, w.y = x / len, y / len else w.x, w.y = s.dx, s.dy end
    if v > M.FAST then w.fast = w.time end
  end
  if not w.x then return false end
  local dot = s.dx * w.x + s.dy * w.y
  local now
  if w.on then
    w.since = w.since + dt
    now = v < M.SLOW + 1.5 and (dot < 0.75 or along < -0.8) and not (dot < -0.9 and along > 5) and w.since < M.LONGEST
  else
    now = w.time - w.fast < M.LATELY and (v < M.SLOWER and dot < 0.45 or v < 5 and dot < 0.72 or v < M.SLOW and dot < -0.1 or along < -0.8 and v < M.SLOWER and dot < 0.92)
  end
  w.count = now and min(M.SURE, w.count + dt) or max(0, w.count - dt)
  if not w.on and w.count >= M.SURE then w.on, w.since = true, 0
  elseif w.on and (w.count <= 0 or w.since >= M.LONGEST) then w.on, w.count, w.fast = false, 0, -99 end
  return w.on
end

-- s until this car could be there, or nil when it is in no place for it. others: a colleague in between is a reason not to
function M.fits(u, s, units)
  if u.out or u.trapped or u.lame or u.offRoad or u.joining or u.blind then return end
  local rx, ry = s.x - u.x, s.y - u.y
  local d = sqrt(rx * rx + ry * ry)
  if d < M.NEAR or d > M.FAR then return end
  rx, ry = rx / d, ry / d
  local ahead = rx * u.dx + ry * u.dy
  if ahead < 0.8 then return end -- it would have to turn first
  if u.speed * u.speed > M.MOST * M.MOST + 2 * 7 * d then return end -- far too fast for it
  for i = 1, #units do
    local c = units[i]
    if c ~= u and not c.out then
      local x, y = c.x - u.x, c.y - u.y
      local on = x * rx + y * ry
      if on > 1 and on < d - 1 and abs(x * ry - y * rx) < 2.4 then return end
    end
  end
  return d / max(6, u.speed) + (1 - ahead) * 3
end

function M.pick(w, s, units, contactOnly)
  if not w.on or w.time < w.again then return end
  local best, bestTime
  for i = 1, #units do
    local u = units[i]
    if u.contact or not contactOnly then
      local t = M.fits(u, s, units)
      if t and (not bestTime or t < bestTime) then best, bestTime = u, t end
    end
  end
  return best
end

-- Where it drives and how fast. block: only stand in its way. Returns x, y, speed, gap (m between the two cars)
function M.aim(u, s, fury, block)
  local vx, vy = s.vx or s.dx * s.speed, s.vy or s.dy * s.speed
  local rx, ry = s.x - u.x, s.y - u.y
  local d = sqrt(rx * rx + ry * ry)
  if block then
    local x, y = s.x + s.dx * (M.BLOCK + s.length * 0.5) + vx * 0.4, s.y + s.dy * (M.BLOCK + s.length * 0.5) + vy * 0.4
    local left = sqrt((x - u.x) ^ 2 + (y - u.y) ^ 2)
    return x, y, left < 2.5 and 0 or min(14, sqrt(2 * 3.5 * max(0, left - 1.5))), d
  end
  local t = min(1.3, d / max(6, u.speed)) * 0.8
  local x, y = s.x + vx * t + s.dx * s.length * 0.22, s.y + vy * t + s.dy * s.length * 0.22 -- the front wheel: that stops the turn
  local gap = max(0, d - u.length * 0.5 - s.width * 0.5 - 0.3)
  local hit = M.HIT[1] + M.HIT[2] * min(1.5, fury)
  return x, y, min(M.MOST, sqrt(hit * hit + 2 * M.BRAKE * max(0, gap - 3))), gap
end

return M
