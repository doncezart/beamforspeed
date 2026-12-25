-- Smoke on the road. A police car in it does not see the road, one behind it does not see the suspect. What each driver makes of that:
-- for a moment he drives on as he remembers it, then straight on, and most of them brake. Whoever does not may miss the bend.
-- Plain numbers and no game calls. clouds: a list of {x, y, z, r}, see beamforspeed/lib/powers.lua

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}
local min, max, sqrt, abs = math.min, math.max, math.sqrt, math.abs

M.MEMORY = 0.45             -- s he still knows where the road goes
M.CAREFUL = 13              -- m/s a careful one slows down to in the smoke
M.BRAKE = 7                 -- m/s2
M.BACK = 0.35               -- s after it until he has found the road again
M.BEHIND = 0.82             -- share of the speed while only the view of the suspect is gone

-- is this place in the smoke?
function M.inside(clouds, x, y, z, more)
  for _, c in ipairs(clouds) do
    if (c.x - x) ^ 2 + (c.y - y) ^ 2 < (c.r + (more or 0)) ^ 2 and abs((c.z or z) - z) < 5 then return c end
  end
end

-- does smoke hang between two places?
function M.between(clouds, x1, y1, x2, y2)
  local dx, dy = x2 - x1, y2 - y1
  local len = dx * dx + dy * dy
  for _, c in ipairs(clouds) do
    local t = len > 0.01 and max(0, min(1, ((c.x - x1) * dx + (c.y - y1) * dy) / len)) or 0
    local px, py = x1 + dx * t - c.x, y1 + dy * t - c.y
    if px * px + py * py < (c.r * 0.8) ^ 2 then return c end
  end
end

-- u: a police car with its orders (aimX, aimY, wantSpeed, path, walls, push) and u.officer.nerve or brave 0..1. Changes the orders.
-- Returns 'road' (sees nothing), 'suspect' (does not see the suspect) or nil
function M.drive(u, suspect, clouds, dt, random)
  local eye = 2
  local x, y = u.x + u.dx * eye, u.y + u.dy * eye
  local v = u.speed or 0
  local b = u.blind
  local inside = clouds[1] and M.inside(clouds, x, y, u.z)
  if inside then
    if not b then
      -- how brave: from the officer if he has a character, else thrown
      local r = random and random() or 0.5
      local nerve = u.officer and (u.officer.nerve or u.officer.brave)
      b = {time = 0, dx = u.dx, dy = u.dy, brave = r > (nerve and 0.9 - 0.6 * nerve or 0.62), drift = ((random and random() or 0.5) - 0.5) * 0.08, start = v}
      u.blind = b
    end
    b.time, b.out = b.time + dt, 0
    if b.time > M.MEMORY then
      -- straight on in the direction it had, a little off to one side
      if not b.fixed then b.fixed, b.dx, b.dy = true, u.dx + u.dy * b.drift, u.dy - u.dx * b.drift end
      u.aimX, u.aimY, u.aimZ = u.x + b.dx * max(10, v * 0.8), u.y + b.dy * max(10, v * 0.8), u.z
      u.path, u.walls, u.push = nil, nil, false
    end
    local most = b.brave and b.start * 0.92 or max(M.CAREFUL, b.start - M.BRAKE * b.time)
    u.wantSpeed = min(u.wantSpeed or 0, most)
    u.text = b.brave and 'Straight through the smoke!' or 'Can not see a thing'
    return 'road'
  end
  if b then
    b.out = (b.out or 0) + dt
    if b.out > M.BACK then u.blind = nil
    else u.wantSpeed = min(u.wantSpeed or 0, max(M.CAREFUL, v)) end
  end
  if clouds[1] and not u.blind and suspect and u.s and u.s < 0 and M.between(clouds, x, y, suspect.x, suspect.y) and (u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2 > 64 then
    u.wantSpeed, u.push = min(u.wantSpeed or 0, max(M.CAREFUL, suspect.speed * M.BEHIND)), false
    u.text = 'Smoke, can not see you'
    return 'suspect'
  end
end

return M
