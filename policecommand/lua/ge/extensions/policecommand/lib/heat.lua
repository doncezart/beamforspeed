-- How badly the police want this suspect: 0 to 100 points, ten levels. Time, speed and above all violence push it up.
-- Being out of sight, or driving calmly, lets it cool down.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local min, max = math.min, math.max

M.LEVELS = {0, 10, 20, 31, 42, 54, 66, 77, 88, 96} -- points where each level starts
M.TOP = #M.LEVELS
local CALM = 13                 -- m/s: below this for a while counts as playing it cool
local SLACK = 4                 -- points it has to drop below a level before that level ends
M.NAMES = {'Routine stop', 'Fleeing suspect', 'Reckless driver', 'Dangerous driver', 'Full pursuit', 'Major pursuit', 'Public danger', 'All units', 'Top priority', 'Everything we have'}
M.BRIDGES = 9 -- from this level on they also close bridges and very narrow roads, where their own cars hardly get past

-- what comes out of the garage goes in five steps, two levels each: see fleet.lua
function M.tier(level) return math.ceil((level or 5) / 2) end

function M.new(level)
  level = level or 1
  return {points = M.LEVELS[level] + (level > 1 and 2 or 0), level = level, tier = M.tier(level), news = {}, time = 0, top = level, calmFor = 0, trend = 0}
end

-- one thing the suspect did
function M.add(h, points, why)
  h.points = min(100, h.points + points)
  if points >= 1 then
    local last = h.news[#h.news]
    if last and last.why == why and h.time - last.time < 5 then last.points, last.time = last.points + points, h.time
    else
      h.news[#h.news + 1] = {time = h.time, points = points, why = why}
      if #h.news > 30 then table.remove(h.news, 1) end
    end
  end
  if points > 0 then h.calmFor = 0 end
end

-- unseen: seconds since any police car last saw the suspect. Returns 1 or -1 when the level changes.
function M.update(h, speed, unseen, dt)
  h.time = h.time + dt
  h.calmFor = speed < CALM and h.calmFor + dt or 0
  local rate
  if unseen > 30 then rate = -1.5
  elseif unseen > 10 then rate = -0.6
  elseif h.calmFor > 12 then rate = -0.3
  else rate = 0.05 + (speed > 28 and 0.03 or 0) + (speed > 42 and 0.04 or 0) end -- from heat 3 to 10 it takes about eight minutes of a hard chase
  h.trend = rate
  h.points = max(0, min(100, h.points + rate * dt))
  local level = h.level
  while level < M.TOP and h.points >= M.LEVELS[level + 1] do level = level + 1 end
  while level > 1 and h.points < M.LEVELS[level] - SLACK do level = level - 1 end
  local change = level - h.level
  h.level, h.tier, h.top = level, M.tier(level), max(h.top, level)
  if change ~= 0 then return change > 0 and 1 or -1 end
end

-- two cars touched: who ran into whom? Speeds in m/s, positions in m.
function M.ram(h, suspect, unit)
  local rx, ry = unit.x - suspect.x, unit.y - suspect.y
  local len = max(0.1, math.sqrt(rx * rx + ry * ry))
  rx, ry = rx / len, ry / len
  local mine = (suspect.vx or 0) * rx + (suspect.vy or 0) * ry          -- the suspect towards the police car
  local theirs = -((unit.dx * rx + unit.dy * ry) * unit.speed)           -- the police car towards the suspect
  if mine > theirs and mine + theirs > 1.5 then
    M.add(h, min(4, 1 + (mine + theirs) * 0.18), 'ran into ' .. unit.name)
    return true
  end
  M.add(h, 0.1, 'contact')
end

-- Out of sight is not out of trouble: the police keep the trail for a while, and people phone in what they see.
-- trail: s without anybody seeing the suspect before they have to search. call: s between two calls, nil = nobody calls.
-- know: s the clock stands still after a call; the search moves to where it was at that moment, see search.lua. Only somebody who drives fast or on the road is worth a call: hide, or drive calmly.
M.SEARCH = {
  {trail = 6}, {trail = 6.5, call = 24, know = 3}, {trail = 7, call = 20, know = 3}, {trail = 8, call = 17, know = 3.5},
  {trail = 9, call = 15, know = 4}, {trail = 10, call = 13, know = 4.5}, {trail = 11, call = 11, know = 5},
  {trail = 12, call = 9.5, know = 5.5}, {trail = 13, call = 8, know = 6}, {trail = 14, call = 7, know = 6.5},
}
function M.worthACall(speed, offRoad) return speed > (offRoad and 25 or 15) end

-- how the police behave at each level
M.PLAN = {
  -- total: cars that are involved at the same time: the chasers, and those that wait ahead, stand in a roadblock or in a side road. size: the most
  -- that chase. least, hold: once this many chase, so many cars stay in the garage for the work up the road, as long as there are few of them
  -- team: 1 calm, 2 firm, 3 aggressive. wait: s until a replacement. support: s between roadblocks and the like.
  -- spikes: at most one strip at a time and this many s (rest) until the next one
  -- lunge: share of the roadblocks that wait for the suspect and then drive forward to close the gap
  {team = 1, size = 2, total = 2, least = 1, hold = 0, wait = 12, support = nil},
  {team = 1, size = 2, total = 2, least = 1, hold = 0, wait = 11, support = nil},
  {team = 2, size = 3, total = 5, least = 2, hold = 0, wait = 9,  support = 65, block = 1, lunge = 0.2},
  {team = 2, size = 4, total = 6, least = 2, hold = 0, wait = 8,  support = 48, block = 1, side = 0.5, lunge = 0.35},
  {team = 3, size = 5, total = 7, least = 3, hold = 1, wait = 7,  support = 34, block = 1.2, spikes = 0.8, rest = 110, side = 1, lunge = 0.45},
  {team = 3, size = 5, total = 8, least = 3, hold = 1, wait = 6,  support = 30, block = 1.2, spikes = 0.8, rest = 100, side = 1.2, lunge = 0.5},
  {team = 3, size = 6, total = 10, least = 4, hold = 2, wait = 5,  support = 26, block = 1.3, spikes = 0.8, rest = 90, side = 1.4, lunge = 0.55},
  {team = 3, size = 7, total = 11, least = 4, hold = 2, wait = 4,  support = 23, block = 1.4, spikes = 0.8, rest = 78, side = 1.6, lunge = 0.6},
  {team = 3, size = 7, total = 12, least = 5, hold = 3, wait = 3,  support = 20, block = 1.5, spikes = 0.9, rest = 66, side = 1.8, lunge = 0.65},
  {team = 3, size = 8, total = 14, least = 5, hold = 3, wait = 2, support = 17, ram = 45, block = 1.6, spikes = 0.9, rest = 60, side = 2, lunge = 0.7},
}

-- seconds of searching before they give up looking (it does not count while somebody thinks he saw something, see search.lua)
function M.giveUp(h) return 40 + 7 * h.level end

return M
