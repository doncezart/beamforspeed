-- The suspect's way out when it is blocked or boxed in. It thinks the whole thing through first: every short sequence of forward and backward
-- pieces its body fits through, until the nose points along the road with room in front of it. The quickest one is driven to the end, without
-- second thoughts. When there is no way at all it shoves the cars aside, the lightest side first. Plain maths, no game calls.

local M = {}

local core = require('extensions/policecommand/driverCore')
local body = core.body

local abs, min, max, sqrt, floor = math.abs, math.min, math.max, math.sqrt, math.floor
local function clamp(v, lo, hi) return v < lo and lo or v > hi and hi or v end

local ROLLS = 90         -- curves it tries per frame
local PIECE = 8          -- m, longest piece
local BEAM = 14          -- ideas it follows up at the same time
local DEEP = 5           -- pieces at most
local AWAY = 9           -- m of room in front of the nose, then it is out

-- st: a state of driverCore, for what it remembers of the walls and how tight the car turns
function M.new(st) return {st = st, phase = 'think', time = 0, fails = {}, plans = 0} end

-- Can it just drive off from here? Along the road, either way; without a road wherever there is room. Returns metres it takes and the direction.
local function exit(b, e, p, road)
  local st = b.st
  if not road then
    for i = 0, 2 do
      local steer = i == 2 and -0.6 or i * 0.6
      local d, _, _, dx, dy = body.roll(st, e, p.x, p.y, p.dx, p.dy, 1, steer, p.wheel, AWAY + 3)
      if d >= AWAY + 3 then return d, dx, dy end
    end
    return
  end
  local best, bx, by
  for s = -1, 1, 2 do
    local gx, gy = road[3] * s, road[4] * s
    local along, across = p.dx * gx + p.dy * gy, gx * p.dy - gy * p.dx
    if along > -0.3 then
      local d, x, y, dx, dy, round = 0, p.x, p.y, p.dx, p.dy, along > 0.93
      if not round then d, x, y, dx, dy, round = body.roll(st, e, x, y, dx, dy, 1, across > 0 and 1 or -1, p.wheel, 9, nil, gx, gy, 0.93) end
      if round then
        local cross = gx * dy - gy * dx
        local free = body.roll(st, e, x, y, dx, dy, 1, clamp(cross * 1.5, -0.5, 0.5), 0, AWAY)
        if free >= AWAY and (not best or d < best) then best, bx, by = d, gx, gy end
      end
    end
  end
  return best, bx, by
end

local function think(b, e, tight)
  local x, y = body.rearAxle(e)
  b.phase, b.tight = 'think', tight
  b.beam, b.found, b.node, b.best, b.depth, b.known = {{x = x, y = y, dx = e.dx, dy = e.dy, wheel = b.st.wheel, time = 0, last = 0}}, {}, 1, nil, 1, {}
end

local function offer(b, e, road, p) -- is this the best way out so far?
  local d, gx, gy = exit(b, e, p, road)
  if not d then return end
  local total = p.time + d / 4 + (p.last < 0 and 1 or 0)
  if not b.best or total < b.best.total then b.best = {total = total, node = p, gx = gx, gy = gy} end
end

-- Returns true when it is through with thinking
local function search(b, e, cmd, road)
  local st, count = b.st, 0
  body.gather(st, e, cmd, b.tight)
  if b.depth == 1 and b.node == 1 then
    offer(b, e, road, b.beam[1])
    if b.best then return true end
  end
  while count < ROLLS do
    local p = b.beam[b.node]
    if not p then -- all ideas of this length seen
      if b.best or b.depth >= DEEP or #b.found == 0 then return true end
      table.sort(b.found, function(q, r) return q.score < r.score end)
      b.beam = {}
      for i = 1, min(BEAM, #b.found) do b.beam[i] = b.found[i] end
      b.found, b.node, b.depth = {}, 1, b.depth + 1
      p = b.beam[1]
    end
    b.node = b.node + 1
    for drive = 1, -1, -2 do
      if drive ~= p.last then
        for steer = -1, 1 do
          local d = body.roll(st, e, p.x, p.y, p.dx, p.dy, drive, steer, p.wheel, PIECE)
          count = count + 1
          for part = 1, d > 2.4 and 2 or 1 do
            local far = part == 1 and d or d * 0.5
            if far > 0.35 then
              local _, x, y, dx, dy = body.roll(st, e, p.x, p.y, p.dx, p.dy, drive, steer, p.wheel, far)
              local time = p.time + sqrt(far) * 0.75 + (p.last ~= 0 and 0.9 or drive < 0 and 0.4 or 0)
              local key = floor(x * 2) + floor(y * 2) * 1e4 + floor(dx * 6) * 1e8 + floor(dy * 6) * 1e10 + drive * 1e12
              if not (b.known[key] and b.known[key] <= time + 0.05) and not (b.best and time > b.best.total) then
                b.known[key] = time
                local cross = road and abs(dx * road[4] - dy * road[3]) or 0
                local c = {x = x, y = y, dx = dx, dy = dy, wheel = steer, time = time, last = drive, from = p, drive = drive, steer = steer, far = far, score = time + cross * 1.5}
                b.found[#b.found + 1] = c
                offer(b, e, road, c)
                count = count + 4
              end
            end
          end
        end
      end
    end
  end
end

local function begin(b, e) -- the way out it found, as a list of pieces
  local list, p = {}, b.best.node
  while p and p.far do table.insert(list, 1, p); p = p.from end
  b.list, b.gx, b.gy, b.at = list, b.best.gx, b.best.gy, 0
  b.phase, b.done, b.still, b.plans = 'drive', 0, 0, b.plans + 1
  b.at = 1
  if not list[1] then b.phase, b.since = 'leave', 0 end
end

-- No way out without touching anybody: which side gives way? Walls and spikes never do.
local nobody = {}
local function shove(b, e, cmd)
  local st = b.st
  local x, y = body.rearAxle(e)
  local best, bestScore, bestRoom
  local clear = {}
  for pass = 1, 2 do
    nobody.walls, nobody.cars = cmd.walls, pass == 1 and cmd.cars or nil
    body.gather(st, e, nobody, true)
    for drive = 1, -1, -2 do for k = -2, 2 do
      local key = drive * 10 + k
      local room = body.roll(st, e, x, y, e.dx, e.dy, drive, k * 0.5, st.wheel, 9)
      if pass == 1 then clear[key] = room
      else
        local score = room + clear[key] * 0.6 - (b.fails[key] or 0) * 4 + (drive > 0 and 0.8 or 0) - abs(k) * 0.2 - (drive == b.shoved and 3 or 0)
          + (b.spin and k * drive * b.spin * 0.8 or 0) -- every push turns it the same way round, forward and back
        if not best or score > bestScore then best, bestScore, bestRoom = {drive = drive, steer = k * 0.5, key = key}, score, room end
      end
    end end
  end
  best.far = max(1, bestRoom - 0.5)
  if best.steer ~= 0 and not b.spin then b.spin = best.steer * best.drive > 0 and 1 or -1 end
  if (b.fails[best.key] or 0) > 1 then b.spin = b.spin and -b.spin end
  b.phase, b.push, b.done, b.still, b.since, b.shoved = 'shove', best, 0, 0, 0, best.drive
end

local function wheelTo(b, e, steer, dt) b.st.wheel = b.st.wheel + clamp(steer - b.st.wheel, -4 * dt, 4 * dt) return steer end

-- Returns steering, push (negative = backwards), what it is doing, and true when it is out. road = {x, y, dx, dy} or nil
function M.step(b, e, cmd, road, ray, piece, dt)
  local st = b.st
  st.time, b.time = st.time + dt, b.time + dt
  body.learnRadius(st, e, dt)
  local v, grip = abs(e.speed), e.grip or 0.8
  if b.time <= dt * 1.5 then
    body.feel(st, e, ray, piece, 70)
    think(b, e)
  end
  body.feel(st, e, ray, piece, 5)

  if b.phase == 'think' then
    if v > 0.7 then -- the pose has to stand still for that, more or less
      if b.depth > 1 or b.node > 1 then think(b, e, b.tight) end
      return st.wheel, e.speed > 0 and -1 or 1, 'looking for a way out'
    end
    if search(b, e, cmd, road) then
      if b.best and b.plans < 7 then begin(b, e)
      elseif not b.tight and b.plans < 7 then think(b, e, true)
      else shove(b, e, cmd); b.plans = 0 end
    end
    return st.wheel, 0, 'looking for a way out'
  end

  if b.phase == 'drive' then
    local leg = b.list[b.at]
    local rolling = e.speed * leg.drive
    b.done = b.done + max(0, rolling) * dt
    b.still = v < 0.3 and b.still + dt or 0
    local left = leg.far - b.done
    if left < rolling * abs(rolling) / (16 * grip) + 0.08 then
      b.at, b.done, b.still = b.at + 1, 0, 0
      leg = b.list[b.at]
      if not leg then b.phase, b.since = 'leave', 0
      else left, rolling = leg.far, e.speed * leg.drive end
    end
    if leg then
      -- the wheels go over to the other side in the last bit of rolling out, not only when it stands
      local steer = rolling < -1.8 and b.list[b.at - 1] and b.list[b.at - 1].steer or leg.steer
      wheelTo(b, e, steer, dt)
      if rolling > -0.3 then
        body.gather(st, e, cmd, true)
        local x, y = body.rearAxle(e)
        local room = body.roll(st, e, x, y, e.dx, e.dy, leg.drive, leg.steer, st.wheel, min(left, 5))
        if room < min(left, 5) - 0.8 and room < 0.6 + v * v / (14 * grip) then think(b, e) end -- somebody has moved into the way
        left = min(left, max(room, 0.3))
      end
      if b.still > (b.done < 0.3 and 1.3 or 0.6) then -- something it does not see: remember it and think again
        local s = leg.drive > 0 and 0.25 or -e.length - 0.25
        for k = -1, 1 do body.note(st, e.x + e.dx * s + e.dy * k * 0.8, e.y + e.dy * s - e.dx * k * 0.8) end
        think(b, e)
      end
      local fast = min(7, sqrt(2 * 7 * grip * max(0, left)) + 0.5)
      return steer, leg.drive * clamp((fast - rolling) * 0.9, -1, 1), 'getting out: ' .. (leg.drive > 0 and 'forward' or 'back')
    end
  end

  if b.phase == 'shove' then
    local p = b.push
    local rolling = e.speed * p.drive
    b.done, b.since = b.done + max(0, rolling) * dt, b.since + dt
    b.still = v < 0.35 and b.still + dt or 0
    if b.done > p.far or b.done > 4.5 or b.still > (b.done < 0.12 and 1.2 or 0.3) or b.since > 4 then
      if b.done < 0.8 then b.fails[p.key] = (b.fails[p.key] or 0) + 1 end
      think(b, e)
    end
    return wheelTo(b, e, p.steer, dt), p.drive, 'shoving them aside'
  end

  -- out: along the road and away
  b.since = b.since + dt
  b.still = v < 0.3 and b.still + dt or 0
  local along, across = e.dx * b.gx + e.dy * b.gy, b.gx * e.dy - b.gy * e.dx
  local steer = clamp(across * 2, -1, 1)
  if along < 0 then steer = across > 0 and 1 or -1 end
  if e.speed < -1.8 then steer = st.wheel end
  wheelTo(b, e, steer, dt)
  if along > 0.88 and e.speed > 5 then return steer, 1, 'getting away', true end
  if b.still > 1.4 or b.since > 5 then think(b, e)
  elseif e.speed > -0.3 then
    body.gather(st, e, cmd, true)
    local x, y = body.rearAxle(e)
    if body.roll(st, e, x, y, e.dx, e.dy, 1, steer, st.wheel, 3 + v * v / (14 * grip)) < 0.4 + v * v / (14 * grip) then think(b, e) end
  end
  return steer, along > 0.5 and 1 or clamp((6.5 - e.speed) * 0.8, 0, 1), 'getting away'
end

return M
