-- What stands behind a building is not drawn: a street with houses on both sides, the player drives past the side streets. run_lua.py
local good, bad = 0, 0
local function check(ok, what) if ok then good = good + 1 print('  ok    ' .. what) else bad = bad + 1 print('  FAIL  ' .. what) end end
local lib = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/trafficcover.lua')
-- houses: 60 x 60 m blocks with streets of 16 m between them, 20 m high
local STEP = 76
local function solid(x, y, z) return z < 20 and x % STEP > 16 and y % STEP > 16 end
local count = 0
local function ray(ax, ay, az, bx, by, bz)
  count = count + 1
  local dx, dy, dz = bx - ax, by - ay, bz - az
  local n = math.ceil(math.sqrt(dx * dx + dy * dy + dz * dz))
  for i = 1, n - 1 do local t = i / n if solid(ax + dx * t, ay + dy * t, az + dz * t) then return false end end
  return true
end
local look = {0, 1}
local function inPicture(x, y, ex, ey) local rx, ry = x - EYE.x, y - EYE.y local r = math.sqrt(rx * rx + ry * ry) return r < 35 or (rx * look[1] + ry * look[2]) / r > 0.55 end
local function truth(d) local e = EYE return ray(e.x, e.y, e.z, d.x, d.y, 1.6) or ray(e.x, e.y, e.z, d.x + d.hx * 2.3, d.y + d.hy * 2.3, 0.9) or ray(e.x, e.y, e.z, d.x - d.hx * 2.3, d.y - d.hy * 2.3, 0.9) end
math.randomseed(4)
local function town(n)
  local list = {}
  for i = 1, n do
    local along = math.random() < 0.5
    local a, b = math.random() * 900 - 450, math.floor(math.random() * 12 - 6) * STEP + (math.random() < 0.5 and 5 or 11)
    local s = math.random() < 0.5 and 1 or -1
    list[i] = {copy = {}, v = 13, z = 0, x = along and a or b, y = along and b or a, hx = along and s or 0, hy = along and 0 or s}
  end
  return list
end
local function drive(speed, fps, seconds, n)
  EYE = {x = 8, y = 0, z = 2.5}
  local list, c = town(n), lib.new(ray, inPicture)
  local late, worst, frames, hidden, could, rays, most, shownLate = 0, 0, 0, 0, 0, 0, 0, {}
  for f = 1, seconds * fps do
    local dt = 1 / fps
    EYE.y = EYE.y + speed * dt
    for _, d in ipairs(list) do d.x, d.y = d.x + d.hx * d.v * dt, d.y + d.hy * d.v * dt if math.abs(d.x) > 460 then d.x = -d.x d.coverN, d.covered = 0, nil end if d.y - EYE.y > 460 then d.y = d.y - 900 d.covered = nil elseif d.y - EYE.y < -460 then d.y = d.y + 900 d.covered = nil end end
    c:step(dt, EYE, list)
    rays, most = rays + c.rays, math.max(most, c.rays)
    if f > fps * 2 then
      for i, d in ipairs(list) do
        if inPicture(d.x, d.y) then
          local r = math.sqrt((d.x - EYE.x) ^ 2 + (d.y - EYE.y) ^ 2)
          if r > lib.NEAR and r < lib.FAR then
            local seen = truth(d)
            frames = frames + 1
            if not seen then could = could + 1 if d.covered then hidden = hidden + 1 end end
            if seen and d.covered then late = late + 1 shownLate[i] = (shownLate[i] or 0) + dt worst = math.max(worst, shownLate[i]) else shownLate[i] = 0 end
          end
        end
      end
    end
  end
  return hidden / could, late / frames, worst, rays / (seconds * fps), most, could / frames
end
for _, k in ipairs({{0, 50, 'standing'}, {14, 50, '50 km/h'}, {40, 50, '145 km/h'}, {55, 30, '200 km/h, 30 frames a second'}}) do
  local h, late, worst, rays, most, could = drive(k[1], k[2], 20, 130)
  check(h > 0.6 and late < 0.012 and worst <= 0.3 and most <= 28, string.format('%s: %.0f %% stand behind houses, of those %.0f %% are not drawn. Missing in the picture %.2f %% of the time, %.2f s at the longest. %.1f looks per frame, %d at most', k[3], could * 100, h * 100, late * 100, worst, rays, most))
end
do -- rules
  EYE = {x = 8, y = 0, z = 2.5}
  local d = {copy = {}, x = 50, y = 180, z = 0, hx = 1, hy = 0, v = 0}
  local c = lib.new(ray, inPicture)
  local t = 0 while not d.covered and t < 5 do c:step(0.02, EYE, {d}) t = t + 0.02 end
  check(d.covered and t < 1.5, string.format('behind a house: not drawn after %.2f s', t))
  d.copy = {} c:step(0.02, EYE, {d}) check(not d.covered, 'another shape for it: drawn at first') 
  for _ = 1, 100 do c:step(0.02, EYE, {d}) end check(d.covered and c.n == 1, 'and covered again')
  look = {0, -1} c:step(0.02, EYE, {d}) check(not d.covered, 'he looks the other way: not covered, so it is there when he looks back') look = {0, 1}
  for _ = 1, 100 do c:step(0.02, EYE, {d}) end EYE = {x = 8, y = 40, z = 2.5} c:step(0.02, EYE, {d}) check(not d.covered, 'another camera: drawn at once')
  for _ = 1, 100 do c:step(0.02, EYE, {d}) end d.body = {} c:step(0.02, EYE, {d}) check(not d.covered, 'it becomes a real car: not covered') d.body = nil
  c:step(0, EYE, {}) c:step(0.02, EYE, {{}}) check(true, 'nobody there')
end
print(good .. ' ok, ' .. bad .. ' failed') print(bad == 0 and 'RESULT: all ok' or 'RESULT: WRONG')
