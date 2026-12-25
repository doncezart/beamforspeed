-- Jobs. Every kind answers the same four questions: offer (where, what does it pay, how risky), start, update (how far, how long, how damaged,
-- do the police come) and finish (what it pays in the end). A new kind is a new row in KINDS, plus a few lines in update when it has its own rule.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.

local M = {}

local floor, max, min, sqrt = math.floor, math.max, math.min, math.sqrt

-- base + perKm = the pay in dollars, pace = the m/s the clock allows for, spare = s on top of that
M.KINDS = {
  courier = {name = 'Courier', risk = 'low risk', base = 100, perKm = 160, pace = 16.7, spare = 30, goal = 'Deliver'},
  hot = {name = 'Hot delivery', risk = 'police will come', base = 300, perKm = 450, pace = 14, spare = 120, goal = 'Deliver', police = true},
  getaway = {name = 'Getaway', risk = 'a sure chase', base = 900, perKm = 150, pace = 16.7, spare = 60, goal = 'Pick up', police = true},
}
M.ORDER = {'courier', 'hot', 'getaway'}
M.APART, M.FAR = 600, 4000         -- m from start to goal: at least, and at most
M.NEAR, M.AWAY = 100, 2000         -- m from the player to a new offer
M.FORGET = 3000                    -- m, an offer this far behind makes room for a nearer one
M.SPREAD = 200                     -- m between two offers
M.REACH, M.STILL = 8, 1.5          -- m and m/s: what counts as being there
M.UNSEEN = 3                       -- s out of sight before a hot parcel can be handed over
M.WAIT = 3                         -- s until they are in the car
M.HURT, M.WRECK = 15000, 40000     -- damage that costs all it can cost, and damage that ends the job
M.HURT_MOST = 0.6                  -- never more than this part of the pay
M.CALLS, M.PATIENCE = 3, 20        -- how often the police are called before we give up, and s between two calls

local function far(ax, ay, bx, by) return sqrt((ax - bx) ^ 2 + (ay - by) ^ 2) end

-- Points on real roads where a job can start or end: not on crossings, on the side of the road, spread over the whole map
function M.points(graph, positions, radius, most)
  local names, out = {}, {}
  for name in pairs(graph) do names[#names + 1] = name end
  table.sort(names)
  local good = {}
  for _, name in ipairs(names) do
    local p, wide, links, other, best = positions[name], radius[name] or 0, 0, nil, 0
    for to, edge in pairs(graph[name]) do
      links = links + 1
      if positions[to] and (not other or tostring(to) < tostring(other)) then other = to end
      if edge.type ~= 'private' then best = max(best, edge.drivability or 1) end
    end
    if p and other and links == 2 and wide >= 2.4 and best >= 0.5 then
      local q = positions[other]
      local dx, dy = q.x - p.x, q.y - p.y
      local len = sqrt(dx * dx + dy * dy)
      if len > 3 then good[#good + 1] = {x = p.x + dy / len * wide * 0.5, y = p.y - dx / len * wide * 0.5, z = p.z, node = name} end
    end
  end
  local step = max(1, #good / (most or 400))
  for i = 1, #good, step do out[#out + 1] = good[floor(i)] end
  return out
end

function M.pay(kind, metres) local k = M.KINDS[kind] return floor((k.base + k.perKm * metres / 1000) / 10 + 0.5) * 10 end
function M.seconds(kind, metres) local k = M.KINDS[kind] return floor(metres / k.pace + k.spare) end

-- One try to find a job of this kind near x, y. offers: the ones that are there already. node: where the player is on the road.
-- random(n): 1..n. length(a, b): m by road between two nodes, nil when there is no way. Returns the offer or nil, then try again later.
function M.offer(kind, points, offers, x, y, node, random, length)
  local n = #points
  if n < 2 then return end
  local from
  for _ = 1, 30 do
    local p = points[random(n)]
    local d = far(p.x, p.y, x, y)
    local fits = d >= M.NEAR and d <= M.AWAY
    for _, o in ipairs(offers) do fits = fits and far(p.x, p.y, o.x, o.y) >= M.SPREAD end
    if fits then from = p break end
  end
  if not from then return end
  local to
  for _ = 1, 30 do
    local p = points[random(n)]
    local d = far(p.x, p.y, from.x, from.y)
    if d >= M.APART and d <= M.FAR then to = p break end
  end
  if not to or from.node ~= node and not length(node, from.node) then return end
  local metres = length(from.node, to.node)
  if not metres then return end
  metres = max(metres, far(from.x, from.y, to.x, to.y))
  return {kind = kind, x = from.x, y = from.y, z = from.z, goal = {kind = 'goal', x = to.x, y = to.y, z = to.z}, metres = metres, pay = M.pay(kind, metres), seconds = M.seconds(kind, metres)}
end

-- The offer is taken. car, damage: what the player drives and how broken it is by now
function M.start(offer, car, damage)
  return {kind = offer.kind, goal = offer.goal, metres = offer.metres, pay = offer.pay, left = offer.seconds, time = 0, stage = 'drive',
    whole = far(offer.x, offer.y, offer.goal.x, offer.goal.y), car = car, damage = damage or 0, hurt = 0, wait = 0, calls = 0, callIn = 0}
end

-- s: {x, y, z, speed, car (nil on foot), damage, road (on a road), chased, coming (the police are on their way), unseen (s), news (from lib/chasewatch.lua)}
-- Returns 'call' (start a police chase now), 'aboard', 'done', 'failed' or nil. j.why says why it failed, j.hint what is missing at the goal.
function M.update(j, s, dt)
  local function fail(why) j.stage, j.why = 'over', why return 'failed' end
  if j.stage == 'over' then return end
  j.time, j.hint = j.time + dt, nil
  -- the parcel remembers every hit; a repair or another car does not mend it
  if s.car then
    if s.car ~= j.car then j.car = s.car elseif s.damage > j.damage then j.hurt = j.hurt + s.damage - j.damage end
    j.damage = s.damage
  end
  if j.hurt >= M.WRECK then return fail(j.kind == 'getaway' and 'You wrecked it' or 'The parcel is destroyed') end
  if s.news == 'busted' then return fail('Busted') end
  local aboard = j.kind ~= 'getaway' or j.stage ~= 'drive' -- a chase on the way to them is not theirs: with it the police never came for them, or they were free at once
  if s.chased and aboard then j.hunted, j.calls = true, 0 end
  if s.news == 'escaped' and j.hunted then j.free = true end
  if s.news == 'over' and j.kind == 'hot' then j.hunted, j.quiet = false, true end -- stopped by hand: no extra pay for that

  local dist = far(s.x, s.y, j.goal.x, j.goal.y)
  if j.stage ~= 'run' then
    j.left = j.left - dt
    if j.left <= 0 then j.left = 0 return fail('Too late') end
  end
  local there = s.car and dist < M.REACH and math.abs(s.z - j.goal.z) < 5
  local still = math.abs(s.speed) < M.STILL

  if j.kind == 'getaway' then
    if j.stage == 'drive' then
      if there and still then j.wait = j.wait + dt else j.wait = 0 end
      if there and not still then j.hint = 'Stop here' end
      if j.wait >= M.WAIT then j.stage, j.called = 'run', true return 'aboard' end
      return
    end
    if j.free then j.stage = 'over' return 'done' end
    if s.news == 'fined' then return fail('The police stopped you and took them') end -- without this the job never ended: nobody was after them any more
    if j.hunted and s.news == 'over' then return fail('The chase was called off') end
  end

  -- getting the police to come: only from a car that is moving on a road, and more than once if nobody turns up
  if M.KINDS[j.kind].police and not j.hunted and not j.quiet and not s.coming then
    if j.kind == 'hot' and not j.called and (dist < 0.7 * j.whole or j.time > 45) then j.called = true end
    if j.called then
      j.callIn = j.callIn - dt
      if j.callIn <= 0 then
        if j.calls >= M.CALLS then
          j.quiet = true
          if j.kind == 'getaway' then return fail('Nobody came after you') end
        elseif s.car and s.road and s.speed > 5 then
          j.calls, j.callIn = j.calls + 1, M.PATIENCE
          return 'call'
        end
      end
    end
  end

  if j.kind ~= 'getaway' and there then
    if s.coming then j.hint = 'The police are coming. Not now'
    elseif s.chased and (s.unseen or 0) < M.UNSEEN then j.hint = 'Not while they can see you'
    elseif not still then j.hint = 'Stop here to deliver'
    else j.stage = 'over' return 'done' end
  end
end

-- What it pays in the end, and what damage took off
function M.finish(j)
  local pay = j.pay
  if j.kind == 'hot' and not j.hunted then pay = min(pay, M.pay('courier', j.metres)) end -- nobody came: an ordinary delivery
  local lost = floor(pay * M.HURT_MOST * min(1, j.hurt / M.HURT))
  if lost < pay * 0.02 then lost = 0 end
  return pay - lost, lost
end

return M
