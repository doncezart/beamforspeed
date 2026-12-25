-- Tuning garage: the showroom camera. It turns around the car and glides to the part the player looks at. Plain mathematics, no game calls.
-- Angles in degrees. yaw 0 = in front of the car, 90 = at its left side, 180 = behind it. All distances grow with the size of the car.

local M = {}

local rad, sin, cos, min, max, abs, exp = math.rad, math.sin, math.cos, math.min, math.max, math.abs, math.exp

-- yaw, pitch, dist = in car lengths. at = where it looks: sideways (+ left), forward, up, in half widths / half lengths / heights from the middle of the floor
M.LOOKS = {
  car = {yaw = 38, pitch = 11, dist = 1.42, at = {0, 0, 0.42}},
  side = {yaw = 68, pitch = 8, dist = 1.35, at = {0, 0, 0.42}},
  front = {yaw = 24, pitch = 9, dist = 0.95, at = {0, 0.7, 0.36}},
  hood = {yaw = 30, pitch = 24, dist = 0.95, at = {0, 0.5, 0.55}},
  rear = {yaw = 150, pitch = 12, dist = 1.0, at = {0, -0.7, 0.5}},
  exhaust = {yaw = 160, pitch = 4, dist = 0.85, at = {0, -0.9, 0.25}},
  wheel = {yaw = 62, pitch = 5, dist = 0.72, at = {0.9, 0.58, 0.24}},
  wheelRear = {yaw = 118, pitch = 5, dist = 0.72, at = {0.9, -0.55, 0.24}},
  engine = {yaw = 20, pitch = 42, dist = 0.78, at = {0, 0.55, 0.5}},
  engineRear = {yaw = 165, pitch = 42, dist = 0.78, at = {0, -0.5, 0.5}},
  inside = {yaw = 74, pitch = 16, dist = 0.8, at = {0.2, 0, 0.68}},
}
M.SIDE = 0.17        -- the car stands to the right of the middle, because the list is on the left. In parts of the distance
M.GLIDE = 1.1        -- s from one look to the next
M.LOW, M.HIGH = -2, 65
M.NEAR, M.FAR = 0.55, 1.8 -- how far the player may zoom
local IDLE, DRIFT = 7, 2.2 -- s without a hand on it until it turns by itself, and degrees per s

local function smooth(t) t = max(0, min(1, t)) return t * t * t * (t * (t * 6 - 15) + 10) end
local function shortest(a) return (a + 180) % 360 - 180 end

function M.new()
  local l = M.LOOKS.car
  local c = {t = 1, idle = 0, turn = 0, tilt = 0, zoom = 1, drift = 0, look = 'car'}
  c.now = {yaw = l.yaw - 25, pitch = l.pitch + 4, dist = l.dist * 1.25, x = 0, y = 0, z = 0.42}
  c.from = M.copy(c.now)
  return c
end
function M.copy(p) return {yaw = p.yaw, pitch = p.pitch, dist = p.dist, x = p.x, y = p.y, z = p.z} end

function M.to(c, look)
  if not M.LOOKS[look] then look = 'car' end
  if c.look == look and c.t < 1 then return end
  c.from, c.look, c.t = M.copy(c.now), look, 0
  c.turn, c.tilt, c.zoom, c.drift, c.idle = 0, 0, 1, 0, 0
end

-- the hand of the player: degrees and a factor
function M.move(c, yaw, pitch, zoom)
  c.idle = 0
  c.turn = c.turn + (yaw or 0)
  c.tilt = c.tilt + (pitch or 0)
  local l = M.LOOKS[c.look]
  c.tilt = max(M.LOW, min(M.HIGH, l.pitch + c.tilt)) - l.pitch
  c.zoom = max(M.NEAR, min(M.FAR, c.zoom * (zoom or 1)))
end

function M.update(c, dt)
  local l = M.LOOKS[c.look]
  c.t = min(1, c.t + dt / M.GLIDE)
  c.idle = c.idle + dt
  if c.idle > IDLE then c.drift = c.drift + DRIFT * dt * min(1, (c.idle - IDLE) / 2) end
  local s, f, n = smooth(c.t), c.from, c.now
  local quick = 1 - exp(-dt * 12) -- the hand is followed softly
  local function at(from, target, key)
    local v = from + (target - from) * s
    if c.t >= 1 then v = n[key] + (target - n[key]) * quick end
    n[key] = v
  end
  local yaw = l.yaw + c.turn + c.drift
  local a = f.yaw + shortest(yaw - f.yaw) * s
  if c.t >= 1 then a = n.yaw + shortest(yaw - n.yaw) * quick end
  n.yaw = a
  at(f.pitch, l.pitch + c.tilt, 'pitch')
  at(f.dist, l.dist * c.zoom, 'dist')
  at(f.x, l.at[1], 'x')
  at(f.y, l.at[2], 'y')
  at(f.z, l.at[3], 'z')
  return n
end

-- car = {x, y, z = middle of its floor, fx, fy, fz = forwards, lx, ly, lz = to its left, ux, uy, uz = up, length, width, height}.
-- free(px,py,pz, dx,dy,dz, far) -> how far one can go that way (may be nil). Gives where the camera is and where it looks to: px, py, pz, tx, ty, tz
function M.place(c, car, free)
  local n = c.now
  local hw, hl = car.width / 2, car.length / 2
  local function world(side, ahead, up)
    return car.x + car.lx * side + car.fx * ahead + car.ux * up, car.y + car.ly * side + car.fy * ahead + car.uy * up, car.z + car.lz * side + car.fz * ahead + car.uz * up
  end
  local tx, ty, tz = world(n.x * hw, n.y * hl, n.z * car.height)
  local size = max(3.4, min(7.5, car.length))
  local dist = n.dist * size
  local a, p = rad(n.yaw), rad(n.pitch)
  local side, ahead, up = sin(a) * cos(p), cos(a) * cos(p), sin(p)
  local dx = car.lx * side + car.fx * ahead + car.ux * up
  local dy = car.ly * side + car.fy * ahead + car.uy * up
  local dz = car.lz * side + car.fz * ahead + car.uz * up
  if free then
    local room = free(tx, ty, tz, dx, dy, dz, dist + 0.4)
    if room and room < dist + 0.4 then dist = max(1.6, room - 0.4) end
  end
  local px, py, pz = tx + dx * dist, ty + dy * dist, tz + dz * dist
  if pz < car.z + 0.25 then pz = car.z + 0.25 end
  -- looking a little to the left of the part puts it to the right of the middle
  local h = max(1e-6, math.sqrt(dx * dx + dy * dy))
  local rx, ry = dy / h, -dx / h -- to the left as seen by the camera
  local shift = M.SIDE * dist
  return px, py, pz, tx + rx * shift, ty + ry * shift, tz
end

return M
