-- Learns how this suspect drives while the chase runs: where it dodges to, brake checks, weaving, turns, leaving the road.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
--
-- Sideways movement is measured against the road (tracker.roadOffset), so a bend is not a dodge. In and before bends nothing
-- sideways counts: people cut corners, and the road's middle line is a chain of straight bits there.
-- Each habit remembers its last 12 occasions; older ones count less. guess() stays near 0 until there is enough of them.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sqrt, abs, min, max, atan2 = math.sqrt, math.abs, math.min, math.max, math.atan2
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local KEEP, FADE = 12, 0.93
local DOUBT = 3           -- made-up occasions without a result, so that one event proves nothing
local DODGE = 1.3         -- m sideways within a moment: more than a wobble
local STEP = 10           -- m between two guesses where the road goes
local ON = 40             -- m, how far ahead those guesses look

---------------------------------------------------------------------------------------------------
-- Occasions: a small ring of results. -1 / 1 = left / right, or 0 / 1 = no / yes
---------------------------------------------------------------------------------------------------

local function newRing() return {n = 0, at = 0, total = 0} end

local function note(h, name, value)
  local r = h[name]
  r.at = r.at % KEEP + 1
  r[r.at] = value
  r.n, r.total = min(KEEP, r.n + 1), r.total + 1
  h.changed = true
end

-- weighted sum of the results and the weight of all occasions
local function weigh(r)
  local sum, all, w = 0, 0, 1
  for k = 0, r.n - 1 do
    local v = r[(r.at - 1 - k) % KEEP + 1]
    sum, all, w = sum + v * w, all + w, w * FADE
  end
  return sum, all
end

local function count(r, value)
  local c = 0
  for i = 1, r.n do if r[i] == value then c = c + 1 end end
  return c
end

function M.new()
  local h = {
    dodge = newRing(), brake = newRing(), weave = newRing(), turn = newRing(), off = newRing(), pass = newRing(),
    out = {dodge = 0, brakeCheck = 0, turn = 0, offRoad = 0, weave = 0, sure = 0, pass = 0},
    time = 0, driven = 0, drift = 0, slowing = 0, swings = 0, swingAt = -9, dodgeAt = -9, touchAt = -9, passAt = -9, turnAt = -999, near = 0, tail = 0, road = 0,
    marks = {}, markAt = 0, said = {},
  }
  for i = 1, 8 do h.marks[i] = {d = -999, dx = 0, dy = 1, ok = false} end
  return h
end

-- a new chase: the same person, but another place
local function reset(h)
  h.offset, h.home, h.speed, h.x, h.move, h.braking, h.leaving = nil, nil, nil, nil, nil, nil, nil
  h.drift, h.slowing, h.swings, h.near, h.tail, h.road, h.wasOff = 0, 0, 0, 0, 0, 0, false
  h.node, h.fork, h.junctionAt = nil, nil, nil
  for _, m in ipairs(h.marks) do m.ok = false end
end

---------------------------------------------------------------------------------------------------
-- Watching
---------------------------------------------------------------------------------------------------

-- is the road straight from a bit behind the suspect to where it will be soon?
local function straight(tracker, speed)
  return tracker:bend(-15, 20 + speed * 1.2) < 0.22
end

-- a roadblock or a strip ahead: everybody brakes and steers there
local function inTheWay(suspect, tracker, env, far)
  for _, haz in ipairs(env.hazards or {}) do
    local rx, ry = haz.x - suspect.x, haz.y - suspect.y
    if rx * rx + ry * ry < far * far and rx * tracker.dx + ry * tracker.dy > -10 then return true end
  end
  return false
end

local function sideways(h, suspect, tracker, env, behind, front, speed)
  local offset = tracker.roadOffset
  local v = h.drift
  local move = h.move
  if not move then
    if abs(v) > 1.1 and speed > 7 then
      h.move = {from = offset, dir = v > 0 and 1 or -1, time = h.time, threat = behind or front, straight = straight(tracker, speed) and not inTheWay(suspect, tracker, env, 110)}
    end
    return
  end
  if v * move.dir > 0.5 and h.time - move.time < 2.5 then return end -- still going
  h.move = nil
  local far = (offset - move.from) * move.dir
  if far < DODGE or h.touchAt > move.time - 0.4 or not move.straight or not straight(tracker, speed) then return end
  -- one swing after the other is weaving
  local again = h.time - h.swingAt < 2.8 and h.swingDir == -move.dir
  h.swings = again and h.swings + 1 or 1
  h.swingAt, h.swingDir = h.time, move.dir
  if h.swings == 4 then -- a dodge and the way back are only two
    note(h, 'weave', 1)
    h.near = 0
  end
  -- Going back to its usual lane is not a dodge to the other side.
  local away = abs(offset - h.home) > abs(move.from - h.home)
  if away and move.threat and h.swings < 3 and move.time - h.dodgeAt > 0.8 then
    note(h, 'dodge', move.dir)
    h.dodgeAt = h.time
  end
end

local function braking(h, suspect, tracker, units, env, close, front)
  local b = h.braking
  local hard = max(3, 5 * min(1, (env.grip or 0.8) / 0.8))
  if not b then
    if h.slowing > hard and close and suspect.speed > 7 and not front and h.time - h.touchAt > 0.4 then
      -- a bend, the end of the road or something in the way is a good reason to brake
      local far = 25 + suspect.speed * 1.8
      if tracker:bend(0, min(178, far)) > 0.3 or tracker.onRoad and (tracker.knownTo or 180) < min(178, far) then return end
      if inTheWay(suspect, tracker, env, 160) then return end
      h.braking = {time = h.time, from = suspect.speed + 1, low = suspect.speed, peak = h.slowing, turns = h.turn.total, offs = h.off.total}
    end
    return
  end
  b.peak, b.low = max(b.peak, h.slowing), min(b.low, suspect.speed)
  if h.time - b.time < 3 then return end -- wait: did it brake for a side road, or to give up?
  h.braking = nil
  if b.from - b.low > 3 and b.peak < 13 and suspect.speed > 3 and h.turn.total == b.turns and not tracker.wayOff then
    note(h, 'brake', 1)
    h.tail = 0
  end
end

-- Turning at a junction: some time ago the road went that way, now the suspect drives another way, on a road again.
local function turning(h, suspect, tracker, env)
  local junction = true -- without the road graph: believe it
  local road, net = env.road, env.net
  if road and road.n2 and net and net.graph then
    if road.n2 ~= h.node then
      h.node = road.n2
      local ways = 0
      for _, edge in pairs(net.graph[road.n2] or {}) do if (edge.drivability or 1) >= 0.25 then ways = ways + 1 end end
      h.fork = ways > 2
    end
    if h.fork then h.junctionAt = h.driven end -- the last place where it still was in front of it
    junction = h.junctionAt and h.driven - h.junctionAt < 80
  end
  if tracker.onRoad and not tracker.wayOff and junction and suspect.speed > 4 and h.driven - h.turnAt > 70 then
    for _, m in ipairs(h.marks) do
      if m.ok and h.driven - m.d > ON and h.driven - m.d < ON + 25 then
        local angle = atan2(m.dx * tracker.dy - m.dy * tracker.dx, m.dx * tracker.dx + m.dy * tracker.dy)
        if abs(angle) > 0.75 and abs(angle) < 2.2 then
          note(h, 'turn', angle > 0 and -1 or 1)
          h.turnAt = h.driven
          for _, other in ipairs(h.marks) do other.ok = false end
          break
        end
      end
    end
  end
  if h.driven - (h.marks[h.markAt] and h.marks[h.markAt].d or -999) >= STEP then
    h.markAt = h.markAt % #h.marks + 1
    local m = h.marks[h.markAt]
    local _, _, _, dx, dy = tracker:pointAt(ON, 0)
    m.d, m.dx, m.dy = h.driven, dx, dy
    m.ok = tracker.onRoad and (tracker.knownTo or 0) >= ON and suspect.speed > 4
  end
end

local function roadblocks(h, suspect, tracker, env)
  if suspect.speed < 5 or h.time - h.passAt < 4 then return end
  for _, haz in ipairs(env.hazards or {}) do
    local rx, ry = suspect.x - haz.x, suspect.y - haz.y
    local along, aside = rx * haz.dx + ry * haz.dy, rx * haz.dy - ry * haz.dx
    if along > 0 and along < 6 and abs(aside) < 14 and tracker.dx * haz.dx + tracker.dy * haz.dy > 0.5 then
      local side = tracker.roadOffset and abs(tracker.roadOffset) > 0.7 and tracker.roadOffset or aside
      note(h, 'pass', side < 0 and -1 or 1)
      h.passAt = h.time
      return
    end
  end
end

function M.learn(h, suspect, tracker, units, env, dt)
  if dt <= 0 then return end
  local x, y, speed = suspect.x, suspect.y, suspect.speed
  if h.x and (x - h.x) ^ 2 + (y - h.y) ^ 2 > (speed * dt * 2 + 8) ^ 2 or env.lost then reset(h) end
  if env.lost then return end
  h.time = h.time + dt
  h.driven = h.driven + (h.x and sqrt((x - h.x) ^ 2 + (y - h.y) ^ 2) or 0)
  h.x, h.y = x, y

  if h.speed then h.slowing = h.slowing + (clamp((h.speed - speed) / dt, -30, 30) - h.slowing) * min(1, dt / 0.12) end
  h.speed = speed

  -- who is near enough to be a reason?
  local behind, close, front = false, false, false
  for _, u in ipairs(units) do
    if not u.out and not u.gone and u.s then
      local apart = abs(u.s) - (u.length + suspect.length) * 0.5
      if apart < 0.4 and abs(u.l) < (u.width + suspect.width) * 0.5 + 0.25 then h.touchAt = h.time end -- pushed sideways is not a dodge
      if u.s < 0 and abs(u.l) < 5 then
        if apart < 14 then behind = true end
        if apart < 12 and abs(u.l) < 2.6 then close = true end
      elseif u.s > 0 and abs(u.l) < 5 and u.s < 20 + speed * 1.2 and u.speed < speed + 2 then front = true end
    end
  end

  -- off the road, and not just a crash: it has to drive on out there
  if tracker.wayOff and not h.wasOff then h.leaving = h.time end
  h.wasOff = tracker.wayOff or false
  if h.leaving and h.time - h.leaving > 2 then
    h.leaving = nil
    if speed > 4 and tracker.wayOff then
      note(h, 'off', 1)
      h.road = 0
    end
  end
  if not tracker.wayOff then h.road = h.road + speed * dt end
  if h.road > 700 then -- a good while on the road
    h.road = 0
    note(h, 'off', 0)
  end

  local offset = tracker.onRoad and not tracker.wayOff and not env.offRoad and tracker.roadOffset or nil
  if offset and h.offset and abs(offset - h.offset) < max(0.6, 12 * dt) then
    h.drift = h.drift + ((offset - h.offset) / dt - h.drift) * min(1, dt / 0.15)
    h.home = h.home + clamp(offset - h.home, -1, 1) * dt / 3 -- where it usually drives: follows slowly, a short trip hardly moves it
    sideways(h, suspect, tracker, env, behind, front, speed)
  else -- another road line: its middle is somewhere else
    h.drift, h.move = 0, nil
    if offset then h.home = h.home and h.offset and h.home + offset - h.offset or offset end
  end
  h.offset = offset

  braking(h, suspect, tracker, units, env, close, front)
  turning(h, suspect, tracker, env)
  roadblocks(h, suspect, tracker, env)

  -- it could have, and did not
  if speed > 7 then
    if close then h.tail = h.tail + dt end
    if behind and offset then h.near = h.near + dt end
  end
  if h.tail > 8 and not h.braking then
    h.tail = 0
    note(h, 'brake', 0)
  end
  if h.near > 12 then
    h.near = 0
    note(h, 'weave', 0)
  end
  if h.changed then M.guess(h) end
end

---------------------------------------------------------------------------------------------------
-- What to make of it
---------------------------------------------------------------------------------------------------

-- 0..1 or -1..1, small as long as there is little to go on
local function share(r)
  local sum, all = weigh(r)
  return sum / (all + DOUBT)
end

function M.guess(h)
  local out = h.out
  if not h.changed then return out end
  h.changed, h.stale = false, true
  out.dodge, out.turn, out.pass = share(h.dodge), share(h.turn), share(h.pass)
  out.brakeCheck, out.weave, out.offRoad = share(h.brake), share(h.weave), share(h.off)
  local all = 0
  for _, name in ipairs({'dodge', 'brake', 'weave', 'turn', 'off', 'pass'}) do all = all + h[name].n end
  out.sure = all / (all + 8)
  return out
end

-- "right (6 of 8)" when one side clearly wins
local function favourite(r)
  local left, right = count(r, -1), count(r, 1)
  local most, all = max(left, right), left + right
  if all >= 4 and most / all >= 0.72 then return (left > right and 'left' or 'right') .. ' (' .. most .. ' of ' .. all .. ')' end
end

local function often(r, much, some)
  local yes = count(r, 1)
  if yes < 3 then return end
  if yes / r.n >= 0.4 then return much elseif yes / r.n >= 0.2 then return some end
end

-- Short sentences for the window, the most useful first. The list is kept until something changes.
function M.words(h)
  M.guess(h)
  if not h.stale then return h.said end
  h.stale = false
  local said = {}
  local function add(text) if text and #said < 4 then said[#said + 1] = text end end
  local dodge, turn, pass = favourite(h.dodge), favourite(h.turn), favourite(h.pass)
  add(dodge and 'Usually dodges to the ' .. dodge)
  add(often(h.brake, 'Brake-checks often', 'Brake-checks sometimes'))
  add(often(h.weave, 'Weaves a lot to keep us back', 'Weaves now and then'))
  add(turn and 'Usually turns ' .. turn)
  add(pass and 'Passes roadblocks on the ' .. pass)
  add(often(h.off, 'Often leaves the road', 'Leaves the road now and then'))
  h.said = said
  return said
end

return M
