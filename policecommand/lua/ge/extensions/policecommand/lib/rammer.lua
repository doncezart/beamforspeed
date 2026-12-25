-- The heavy unit of the top heat: it appears far up the road, out of sight, and comes head-on as fast as it can. On its way it may change its
-- lane once or twice to come after the suspect, but not in the last moment: whoever dodges late enough gets past. For the rest it only steers
-- for the road, for walls and for what stands in its way. A pair stays on its two lanes.
-- Behind the suspect it brakes late, drives on and is gone as soon as nobody sees it. Two of them come side by side with a gap between them.
-- Plain numbers and no game calls, so it can be tested outside BeamNG. lib/dispatch.lua sends it, lib/tactics.lua steers it.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local roadline = require('/lua/ge/extensions/policecommand/lib/roadline')
local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')

local sqrt, abs, min, max = math.sqrt, math.abs, math.min, math.max
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

M.NEAR, M.FAR = 350, 600       -- m up the road: it starts between these
M.LEVEL = 10                   -- the heat it comes at
M.START = 28                   -- m/s it has when it appears
M.TOP = 70                     -- m/s: more it does not want
M.LAST = 1.35                  -- s before they meet: from here on it stays in its lane
local OVER = 3.4               -- m/s to the side while it changes its lane
local STEP = 12                -- m between two points of its path
local BEHIND = 420             -- m of its path behind the suspect
local GAP = 3.7                -- m of road free between two of them: a car and a bit
local WIDE = 4.6               -- m, half the width of a road two of them need
local FIRST_HIT = 26           -- g the crew stands the first time, with the bar in front (see M.jolt in boxTest.lua). After that they are like everybody
local LATE = 26                -- m behind the suspect: only then it brakes

-- The path. ahead, back: points of the road from the suspect on, and the way it came from (nil = nobody knows). offset: metres the suspect
-- drives right of the middle. o: free(x, y, z), seen(x, y, z), radius(x, y, z), two = a second one is there.
-- Returns {d, radius, starts = {{x, y, z, dx, dy, shift}}, points}, or nil and why not
function M.plan(ahead, back, x, y, offset, o)
  local start, total = roadline.progress(ahead, x, y)
  if total - start < M.NEAR + 10 then return nil, 'no road that is long enough' end
  local found, why
  for i = 0, 25 do -- the middle first, then further and nearer
    local d = 460 + (i % 2 == 0 and 1 or -1) * math.ceil(i / 2) * 11
    if d >= M.NEAR and d <= M.FAR and start + d < total - 4 then
      local p, dx, dy = roadline.at(ahead, start + d)
      local radius = o.radius(p.x, p.y, p.z) or 4
      if radius < 2.6 then why = why or 'the road is too narrow'
      elseif not o.free(p.x, p.y, p.z) then why = why or 'somebody stands there'
      elseif o.seen(p.x, p.y, p.z) then why = 'the player would see it appear'
      else found = {d = d, x = p.x, y = p.y, z = p.z, dx = -dx, dy = -dy, radius = radius} break end
    end
  end
  if not found then return nil, why or 'no place for it' end
  local points = {}
  for m = found.d, 0, -STEP do
    local p = roadline.at(ahead, start + m)
    points[#points + 1] = {p.x, p.y, p.z}
  end
  if back and back[2] then
    local from, all = roadline.progress(back, x, y)
    for m = STEP, min(BEHIND, all - from), STEP do
      local p = roadline.at(back, from + m)
      points[#points + 1] = {p.x, p.y, p.z}
    end
  else -- straight on
    local a, b = points[#points - 1], points[#points]
    local len = max(0.1, sqrt((b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2))
    for m = STEP, 60, STEP do points[#points + 1] = {b[1] + (b[1] - a[1]) / len * m, b[2] + (b[2] - a[2]) / len * m, b[3]} end
  end
  local most = max(0, found.radius - 1.5)
  local shifts = {clamp(-(offset or 0), -most, most)} -- it comes the other way: its right is the suspect's left
  if o.two and found.radius >= WIDE then local s = min(most, GAP * 0.5 + 1.05) shifts = {-s, s} end
  found.points, found.starts, found.most = points, {}, most
  for i, s in ipairs(shifts) do
    found.starts[i] = {x = found.x + found.dy * s, y = found.y - found.dx * s, z = found.z, dx = found.dx, dy = found.dy, shift = s}
  end
  return found
end

-- how it is announced: the lane as the suspect sees it. In a pair each has its own, the way out is between them
function M.lane(shift, pair)
  if pair then return 'both' end
  return abs(shift) < 0.9 and 'middle' or shift < 0 and 'right' or 'left'
end
local WORDS = {both = 'Two of them, stay in the middle', middle = 'Middle of the road', right = 'Right side', left = 'Left side'}

-- the job for one of them, see Team:soloCommand
-- random: how often it changes its lane (0, 1 or 2 times) and how long it takes to see that the suspect has moved over
function M.job(plan, i, half, random)
  local dice = random or math.random
  local shift, pair = plan.starts[i].shift, plan.starts[2] and true or false
  local lane = M.lane(shift, pair)
  return {job = 'ram', time = 0, line = roadnet.newLine(plan.points), shift = shift, want = shift, most = plan.most or 0, changes = pair and 0 or (dice() < 0.15 and 0 or dice() < 0.6 and 1 or 2), react = 0.3 + 0.5 * dice(), off = 0,
    pair = pair, half = half, gone = 0, lane = lane, words = WORDS[lane]}
end

-- The lane: does it come after the suspect? Its place across the road is solo.shift
function M.steer(solo, suspect, dt)
  if (solo.changes or 0) > 0 and not solo.passed and solo.eta and solo.eta > M.LAST then
    local line = solo.line
    local on, side = (line.done or 0) + (solo.away or 0), 0
    for _ = 1, 2 do -- where the suspect is on this path, and how far beside it
      on = clamp(on, 0, line.length)
      local x, y, _, dx, dy = line:at(on)
      on, side = on + (suspect.x - x) * dx + (suspect.y - y) * dy, (suspect.x - x) * dy - (suspect.y - y) * dx
    end
    side = clamp(side, -solo.most, solo.most)
    solo.off = abs(side - solo.want) > 1.4 and solo.off + dt or 0
    if solo.off > solo.react then
      solo.want, solo.off, solo.changes, solo.changed = side, 0, solo.changes - 1, (solo.changed or 0) + 1
      solo.lane = M.lane(side)
      solo.words = WORDS[solo.lane]
    end
  end
  local step = clamp((solo.want or solo.shift) - solo.shift, -OVER * dt, OVER * dt)
  solo.shift = solo.shift + step
  return solo.shift
end

-- Every frame: is it still on its way to the suspect, past it, or done? Fills in solo.passed, solo.away (m), solo.eta (s) and solo.leave
function M.update(solo, u, suspect, dt)
  solo.time = solo.time + dt
  local rx, ry = suspect.x - u.x, suspect.y - u.y
  local away = sqrt(rx * rx + ry * ry)
  local ahead = rx * u.dx + ry * u.dy
  local before = solo.away or away
  solo.away = away
  local closing = u.speed - (suspect.dx * u.dx + suspect.dy * u.dy) * suspect.speed
  solo.eta = away / max(5, closing)
  if not solo.passed then
    solo.apart = away > before and (solo.apart or 0) + dt or 0
    local on, left = solo.line.done or 0, 0
    left = solo.line.length - on
    -- past it, or the suspect turned off, turned round or stopped somewhere else
    if ahead < 1 and away < 60 or solo.apart > 3 or solo.time > 45 or left < 25 then
      solo.passed, solo.missed = solo.time, away > 60
    end
  elseif away > LATE or solo.time - solo.passed > 1 then solo.gone = solo.gone + dt end
  solo.leave = solo.passed and solo.gone > 0.5
  return solo.passed
end

-- the speed it drives at after it has passed. v: the speed it has
function M.after(solo, v, left, grip)
  if solo.gone <= 0 then return 60 end
  return min(max(13, v - 6), sqrt(2 * 4 * grip * max(0, left - 6)))
end

-- a hit of g: does the crew drive on?
function M.holds(u, g)
  if not u.ram or u.wasHit or g >= FIRST_HIT then return false end
  u.wasHit = true
  return true
end

return M
