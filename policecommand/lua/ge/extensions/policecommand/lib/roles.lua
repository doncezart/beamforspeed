-- What a police car close to the suspect has in mind right now. Without this every car in front blocks and every car behind rams.
-- Each one picks something else than its colleagues, sticks to it for some seconds and then changes its mind; who sits in it (officers.lua)
-- decides what it likes. Plain numbers and no game calls, so it can be tested outside BeamNG.
--
-- In front:  block   stays in front of its nose and brakes (the old way, see Team:command)
--            lane    keeps one lane and gets slower, the other one stays free
--            check   drives along as if nothing happened, then stamps on the brakes
--            weave   swings from one side of the road to the other
--            run     keeps well ahead and waits for a better moment
--            decoy   moves over and lets it through, to sit on its tail afterwards
-- Behind:    hound   on its bumper, rams and PITs (the strikes of Team:strikeRound)
--            shadow  hangs back a bit, in the other lane, and waits
--            feint   sticks its nose next to the rear wheel, now left, now right. Sometimes it is not a fake
--            flank   comes up beside it, stays there, then leans on it slowly
--            pass    goes past without touching it, to do something in front
--            sprint  drops back for a run-up and comes in fast

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local sin, abs, min, max = math.sin, math.abs, math.min, math.max
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- weight, and for how many seconds. likes: what the character of the driver makes of the weight
M.FRONT = {
  block = {1.0, 4, 8, likes = {reckless = 1.3}},
  lane  = {1.0, 5, 9, likes = {careful = 1.8, reckless = 0.6}},
  check = {1.1, 4, 7, likes = {reckless = 1.6, careful = 0.4}},
  weave = {0.8, 4, 8, likes = {reckless = 1.4, careful = 0.6}},
  run   = {0.8, 4, 7, likes = {veteran = 1.5}},
  decoy = {0.6, 4, 6, likes = {veteran = 1.6, careful = 1.3}},
}
M.REAR = {
  hound  = {2.2, 6, 12, likes = {reckless = 1.3, careful = 0.6}},
  shadow = {0.7, 4, 8, likes = {careful = 2, reckless = 0.4}},
  feint  = {1.1, 5, 9, likes = {veteran = 1.7}},
  flank  = {1.1, 6, 10, likes = {steady = 1.5}},
  pass   = {1.2, 6, 10, likes = {veteran = 1.3, reckless = 1.2, careful = 0.6}},
  sprint = {0.8, 6, 9, likes = {reckless = 1.8, careful = 0.3}},
}
local STRIKES = {hound = true, sprint = true} -- in these it may ram and PIT
local FRONT_ORDER, REAR_ORDER = {'block', 'lane', 'check', 'weave', 'run', 'decoy'}, {'hound', 'shadow', 'feint', 'flank', 'pass', 'sprint'}

-- may this car start a ram or a PIT now?
function M.strikes(u)
  local r = u.role
  return not r or STRIKES[r.name] and not r.back or r.name == 'feint' and r.real or false
end

local function pick(u, list, order, others, o, random)
  local sum, weights = 0, o.weights
  for i, name in ipairs(order) do
    local d = list[name]
    local w = d[1] * (u.officer and d.likes[u.officer.id] or 1)
    for _, other in ipairs(others) do if other ~= u and other.role and other.role.name == name then w = w * 0.15 end end
    if u.lastRole == name then w = w * 0.15 end
    if name == 'hound' and o.hounds == 0 then w = w * 2.5 end -- somebody has to keep it busy
    if (name == 'flank' or name == 'pass' or name == 'feint') and not o.wide then w = 0 end
    if name == 'pass' and (o.ahead > 1 or u.power and u.power.fast < 0.5) then w = 0 end
    if (name == 'lane' or name == 'weave' or name == 'decoy') and not o.wide then w = 0 end
    if name == 'sprint' and not u.contact then w = 0 end
    weights[i] = w
    sum = sum + w
  end
  local at = random() * sum
  for i, name in ipairs(order) do
    at = at - weights[i]
    if at <= 0 and weights[i] > 0 then return name end
  end
  return order[1]
end

-- pack: the cars that are not away on a job of their own. room(side): metres from the suspect to the edge of the road. active: false = nobody has one
local opts = {weights = {}}
function M.update(pack, suspect, room, time, active, random)
  if not active then
    for _, u in ipairs(pack) do u.role = nil end
    return
  end
  opts.ahead, opts.hounds = 0, 0
  opts.wide = max(room(-1), room(1)) > suspect.width * 0.5 + 2.4
  for _, u in ipairs(pack) do
    if u.s > 0 then opts.ahead = opts.ahead + 1 end
    if u.role and u.role.name == 'hound' then opts.hounds = opts.hounds + 1 end
  end
  local few = #pack < 3 -- then nobody can afford to wait or to show off
  for _, u in ipairs(pack) do
    local half = (u.length + suspect.length) * 0.5
    local front = u.s > (u.role and u.role.front and -half or half - 0.5)
    local r = u.role
    if u.trapped or (u.facing or 1) < 0.5 or abs(u.s) > 90 then u.role = nil
    elseif not r or time > r.till or r.front ~= front then
      local name = pick(u, front and M.FRONT or M.REAR, front and FRONT_ORDER or REAR_ORDER, pack, opts, random)
      if r and r.name == 'decoy' and not front then name = 'hound' end -- that is what it was for
      if few and (name == 'shadow' or name == 'feint' or name == 'run' or name == 'decoy') then name = front and 'block' or 'hound' end
      local d = (front and M.FRONT or M.REAR)[name]
      local side = room(-1) > room(1) and -1 or 1
      if min(room(-1), room(1)) > suspect.width * 0.5 + 2.4 and random() < 0.5 then side = -side end
      if abs(u.l) > 1.5 then side = u.l < 0 and -1 or 1 end
      u.lastRole = name
      u.role = {name = name, front = front, since = time, till = time + d[2] + (d[3] - d[2]) * random(), side = side, turn = 1.4 + 1.2 * random(), real = random() < 0.4, at = 1.5 + 2 * random()}
      if name == 'hound' or name == 'decoy' then u.tailUntil = max(u.tailUntil or 0, name == 'hound' and u.role.till or 0) end
      if name == 'pass' or name == 'shadow' or name == 'flank' or name == 'feint' then u.tailUntil = 0 end
    end
  end
end

-- What that means: s, l, extra speed, push, top speed (nil = none), at least this much faster, words. nil = drive as always.
-- halfLen, halfWid: from middle to middle when they touch. left, right: metres from the suspect to the edges of the road
local side = {[-1] = 'left', [1] = 'right'}
function M.goal(u, suspect, halfLen, halfWid, left, right, time, fury)
  local r, v = u.role, suspect.speed
  local t = time - r.since
  local gap = abs(u.s) - halfLen
  local name = r.name
  local mid = (right - left) * 0.5 -- the middle of the road, seen from the suspect
  if name == 'lane' then
    local l = r.side < 0 and -left + u.width * 0.5 + 0.5 or right - u.width * 0.5 - 0.5
    return halfLen + max(3, 14 - 2.5 * t), l, 0, false, gap < 25 and v - min(6, 1.5 + 0.7 * t) or nil, nil, 'Holding the ' .. side[r.side] .. ' lane'
  elseif name == 'check' then
    local phase = t % (r.at + 2.6)
    if phase > r.at and phase < r.at + 0.9 and gap < 10 + 0.6 * v then return halfLen + 1, clamp(u.l, -1, 1), 0, true, v - 7 - 3 * fury, nil, 'Brake check' end
    return halfLen + 7 + 0.22 * v, 0, 0.5, false, nil, nil, 'Driving in front of you'
  elseif name == 'weave' then
    local pace = 2 * math.pi / (2.8 + v * 0.03)
    local reach = min(max(0, (left + right) * 0.5 - u.width * 0.5 - 0.6), 4 / (pace * pace)) -- as far as the tyres take it that quickly
    return halfLen + 7 + 0.2 * v, mid + min(reach, 2.6) * sin(t * pace), 0, false, gap < 20 and v - 1 or nil, nil, 'Swinging across in front of you'
  elseif name == 'run' then
    return halfLen + 28 + 0.7 * v, mid * 0.5, 1, false, nil, nil, 'Keeping ahead of you'
  elseif name == 'decoy' then
    local l = r.side < 0 and -left + u.width * 0.5 + 0.2 or right - u.width * 0.5 - 0.2
    return -halfLen - 1, l, 0, false, v - 5, nil, 'Moving over, letting you past'
  elseif name == 'shadow' then
    local other = (math.floor(t / 3.5) % 2 == 0) and 1 or -1
    return -halfLen - 7 - 0.25 * v, other * r.side * 1.7, 0, false, nil, nil, 'Waiting for its moment'
  elseif name == 'feint' then
    local n = math.floor(t / r.turn)
    local s = n % 2 == 0 and r.side or -r.side
    local out = (t / r.turn) % 1 > 0.35 -- first across behind it, then the nose comes up
    if (s < 0 and left or right) < halfWid + u.width * 0.5 then s = -s end
    return out and -halfLen + 1.2 or -halfLen - 1.8, s * (halfWid + (out and 0.5 or 0.2)), out and 0.5 or 0, false, nil, nil, 'Showing its nose on your ' .. side[s]
  elseif name == 'flank' then
    local lean = u.s > -1.8 and abs(u.l) < halfWid + 1.6 and t > r.at + 1
    return 0.3, r.side * (halfWid + (lean and -0.15 or 0.7)), 0, lean, nil, nil, (lean and 'Leaning on your ' or 'Coming up on your ') .. side[r.side]
  elseif name == 'pass' then
    local clear = u.s > halfLen + 2
    return halfLen + 22 + 0.4 * v, clear and u.l * 0.5 or r.side * (halfWid + 0.8), 1, false, nil, 4 + 2 * fury, 'Going past on your ' .. side[r.side]
  elseif name == 'sprint' then
    if not r.go and (gap > 16 + 0.2 * v or t > 4) then r.go = t end
    r.back = not r.go
    if r.back then return -halfLen - 24 - 0.25 * v, r.side * 1.2, 0, false, nil, nil, 'Dropping back for a run-up' end
    return -halfLen + 1, 0, 1, true, nil, 5 + 3 * fury, 'Coming in fast'
  end
end

return M
