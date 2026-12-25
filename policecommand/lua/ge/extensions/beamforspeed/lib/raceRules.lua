-- The rules of the street races: when somebody takes you on, which race it is, who wins it, and what it pays.
-- Plain tables only and no game calls, so it can be tested outside BeamNG.

local M = {}

local floor, max, min, abs, huge = math.floor, math.max, math.min, math.abs, math.huge
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- goal: there is a finish. from, to: m by road to it. pace, spare: the clock allows for pace m/s and spare s on top
-- base, perKm, perS: the money. title, text: for the display
M.KINDS = {
  sprint = {title = 'SPRINT', text = 'Be first at the finish', goal = true, from = 1400, to = 4000, pace = 14, spare = 25, base = 120, perKm = 130},
  run = {title = 'LONG RUN', text = 'All checkpoints, then the finish', goal = true, from = 4500, to = 8000, pace = 13, spare = 40, base = 200, perKm = 150, perCheck = 20},
  catch = {title = 'CATCH HIM', text = 'Pass him before the finish', goal = true, from = 1800, to = 3500, pace = 14, spare = 25, base = 140, perKm = 130, start = 8},
  lead = {title = 'TAKE THE LEAD', text = 'Pass him and stay in front', limit = 90, base = 160, perS = 6},
  outrun = {title = 'LOSE HIM', text = 'Get 300 m away from him', limit = 120, base = 320},
  tail = {title = 'STAY ON HIM', text = 'Do not let him get away', limit = 60, base = 100, perS = 4},
  duel = {title = 'TOP SPEED', text = 'Highest speed before the line wins', goal = true, from = 800, to = 2000, pace = 25, spare = 20, base = 140, perKm = 60},
}
M.ORDER = {'sprint', 'run', 'catch', 'lead', 'outrun', 'tail', 'duel'}

M.AWAY, M.AWAY_FOR = 300, 3        -- m and s for losing him
M.CLOSE, M.SLACK = 80, 6           -- m that count as being on him, and s he may be further away, all in all
M.PASSED = 1.5                     -- s in front of him until he counts as caught
M.GONE, M.GONE_FOR = 700, 8         -- m between the two, and s: then the one behind has lost. A short while is no reason: somebody may only have turned round
M.STOOD, M.SLOW = 12, 2            -- s the player may stand still, and what counts as that, m/s
M.HURT = 25000                     -- damage taken in the race with which a car that stands counts as wrecked
M.STRAY = 500                      -- m further away from the finish than he was at his nearest: the wrong way
M.HOT, M.DIRTY = 1.25, 0.5         -- times the money when the police are after you at the finish, and when you put him into the wall or he backs out
M.MOST = 1500                      -- dollars, no race pays more: one good escape is 1300
M.COUNT = 2.4                      -- s from the challenge to the start
M.BEAT = 0.5                       -- s from one honk to the next: two short ones, and the long third one is the start
M.WAITS = 3                        -- s the top speed race waits for the second one to reach the line

---------------------------------------------------------------------------------------------------
-- How it comes to a race
---------------------------------------------------------------------------------------------------

M.NEAR = {ahead = 70, behind = 45, side = 14} -- m: who is so near can be asked

---------------------------------------------------------------------------------------------------
-- Which race
---------------------------------------------------------------------------------------------------

-- i: {reach = m of road there is ahead, straight = m of straight wide road, straightFrom, bends = degrees per km, half = m,
-- mine, his = hp per tonne or nil, ahead = the player is in front, traffic = cars per km}. last: the kind before this one.
-- Returns the weight of every kind that fits here
function M.weights(i, last)
  local k = (i.mine or 1) / (i.his or i.mine or 1)
  local w = {}
  if i.reach >= 1700 then w.sprint = 2 + (i.traffic or 0) * 0.05 end
  if i.reach >= 4900 then w.run = 1.6 end
  if i.reach >= 2100 and k >= 1.1 and not i.ahead then w.catch = 1 + min(1.5, (k - 1.1) * 2) end
  if i.reach >= 1200 then
    w.lead = i.half >= 3 and (i.ahead and 0.7 or 1.6) or 0.4
    if k >= 0.85 then w.outrun = (i.ahead and 1.8 or 0.8) + (i.bends > 200 and 0.4 or 0) end
    if k <= 1.4 and not i.ahead then w.tail = (k < 0.9 and 1.6 or 0.9) + (i.bends > 250 and 0.6 or 0) end
  end
  if i.straight >= M.KINDS.duel.from and (i.straightFrom or 0) < 500 and k > 0.6 and k < 1.7 then w.duel = 2.6 end
  if last then w[last] = nil end
  return w
end

function M.choose(i, last, random)
  local w, all = M.weights(i, last), 0
  for _, kind in ipairs(M.ORDER) do all = all + (w[kind] or 0) end
  if all <= 0 then return end
  local pick = random() * all
  for _, kind in ipairs(M.ORDER) do
    if w[kind] then
      pick = pick - w[kind]
      if pick <= 0 then return kind end
    end
  end
  for n = #M.ORDER, 1, -1 do if w[M.ORDER[n]] then return M.ORDER[n] end end
end

-- The race somebody named wants, or the one that comes nearest to it on this road. nil: too little road for any
function M.fit(want, i)
  if want == 'duel' and i.straight >= 600 and (i.straightFrom or 0) < 1500 then return 'duel' end -- they drive to the straight first
  if want == 'sprint' and i.reach >= 1700 then return want end
  if want == 'run' and i.reach >= 3200 then return 'run' end
  if want == 'catch' and i.reach >= 1700 then return 'catch' end
  if (want == 'lead' or want == 'tail' or want == 'outrun') and i.reach >= 1200 then return want end
  if i.reach >= 1700 then return 'sprint' end
  if i.reach >= 1200 then return 'lead' end
end

-- How long the finish should be away, m. reach: how much road there is
function M.length(kind, reach, random)
  local k = M.KINDS[kind]
  return k.from + (min(k.to, reach - 200) - k.from) * (0.25 + 0.75 * random())
end

---------------------------------------------------------------------------------------------------
-- The money
---------------------------------------------------------------------------------------------------

-- the difference between the cars: 1 = the same, more when his is stronger
function M.edge(mine, his)
  if not mine or not his or mine <= 0 or his <= 0 then return 1 end
  return clamp((his / mine) ^ 1.1, 0.35, 2)
end

-- o: {metres, seconds, checks, traffic = cars per km, mine, his, style}
function M.prize(kind, o)
  local k = M.KINDS[kind]
  local pay = k.base + (k.perKm or 0) * (o.metres or 0) / 1000 + (k.perS or 0) * (o.seconds or 0) + (k.perCheck or 0) * (o.checks or 0)
  pay = pay * M.edge(o.mine, o.his) * (1 + 0.35 * clamp((o.traffic or 0) / 12, 0, 1)) * (o.style == 'wild' and 1.1 or 1)
  return floor(clamp(pay, 40, M.MOST) / 5 + 0.5) * 5
end

---------------------------------------------------------------------------------------------------
-- A race from the start to the end
---------------------------------------------------------------------------------------------------

-- o: {metres (to the finish), checks = number of checkpoints, mine, his, style, traffic, damage (of the player's car), random}
function M.new(kind, o)
  local k = M.KINDS[kind]
  local edge = M.edge(o.mine, o.his)
  local r = {kind = kind, title = k.title, text = k.text, time = 0, metres = o.metres, checks = o.checks or 0, check = 1, style = o.style, damage = o.damage or 0,
    held = 0, away = 0, passed = 0, slack = M.SLACK, stood = 0, behind = 0, gone = 0, far = 0, topMe = 0, topHis = 0, bestLead = 0, place = 2, nearest = huge, hits = 0, late = 0}
  if kind == 'lead' then r.need = floor(clamp(18 / edge ^ 0.5, 12, 25) + 0.5) -- the better your car, the longer
  elseif kind == 'tail' then r.need = floor(clamp(60 / edge ^ 0.4, 40, 75) + 0.5) end
  r.limit = k.goal and floor(o.metres / k.pace + k.spare) or k.limit
  if kind == 'tail' then r.limit = r.need end
  r.left = r.limit
  r.prize = M.prize(kind, {metres = o.metres, seconds = r.need, checks = o.checks, traffic = o.traffic, mine = o.mine, his = o.his, style = o.style})
  return r
end

-- s: {me = m the front of the player's car still has to the finish line (nil without one, 0 or less: he is over it), his, meAt, hisAt = when each of them crossed it, gap = m the player is in front along the road (below 0: behind),
--  apart = m between the two as the crow flies, speed, hisSpeed, damage, onStraight = both speeds count (duel), check = true: the next
--  checkpoint was just reached, hisOut = why he is out or nil, dirty = the player put him out, reset, car = false: no car or another one,
--  busted, roadEnds = there is no more road ahead, hisTrouble = he stands or is getting free again, hisDown = the same, also while the player stands, chase, lost = m the player is further from the finish than at his nearest}
-- Returns 'won', 'lost' or 'off' (nobody wins, nothing is paid) and why; r.why says it as well. nil: it goes on
function M.update(r, s, dt)
  if r.over then return end
  local function ends(how, why) r.over, r.why = how, why return how, why end
  r.time = r.time + dt
  r.left = max(0, r.limit - r.time)
  r.chase = s.chase
  -- what ends every race
  if s.busted then return ends('lost', 'Busted') end
  if s.car == false then return ends('lost', 'You left your car') end
  if s.reset then return ends('lost', 'You reset your car') end
  -- whoever stops to look at a rival on his roof has not given up: as long as he is in trouble the player may stand
  r.stood = s.speed < M.SLOW and (s.hisDown and r.stood or r.stood + dt) or 0
  if s.damage < r.damage then r.damage = s.damage end
  if s.damage - r.damage > M.HURT and r.stood > 3 then return ends('lost', 'You wrecked your car') end
  if r.stood > M.STOOD and not s.hisOut then return ends('lost', 'You stopped') end
  if s.hisOut then
    r.dirty, r.scared, r.alone = s.dirty or nil, s.scared or nil, true
    return ends('won', s.dirty and 'You took him out' or s.hisOut)
  end

  local kind, gap = r.kind, s.gap
  r.gap, r.place = gap, gap >= 0 and 1 or 2
  r.topMe, r.topHis = max(r.topMe, s.speed), max(r.topHis, s.hisSpeed)
  r.bestLead = max(r.bestLead, gap)
  local k = M.KINDS[kind]

  if k.goal then
    if s.check and r.check <= r.checks then r.check = r.check + 1 end
    local all = r.check > r.checks
    r.part = clamp(1 - (s.me or r.metres) / r.metres, 0, 1)
    if kind ~= 'duel' then
      if (s.lost or 0) > M.STRAY then return ends('lost', 'You went the wrong way') end
      r.far = abs(gap) > M.GONE and (s.apart or M.GONE) > M.GONE * 0.6 and r.far + dt or 0 -- by the road and as the crow flies: a detour alone is not far
      if r.far > M.GONE_FOR and gap < 0 then return ends('lost', 'He is gone') end
      if r.far > M.GONE_FOR and all and kind ~= 'catch' then return ends('won', 'He gave up') end
    end
    if kind == 'catch' then
      r.passed = gap > 5 and r.passed + dt or 0
      if r.passed >= M.PASSED then return ends('won', 'You caught him') end
      if s.his <= 0 then return ends('lost', 'He got there') end
    elseif kind == 'duel' then
      if s.onStraight then -- behind the line it does not count any more
        r.fastMe, r.fastHis = max(r.fastMe or 0, s.me > 0 and s.speed or 0), max(r.fastHis or 0, s.his > 0 and s.hisSpeed or 0)
      end
      r.place = (r.fastMe or 0) >= (r.fastHis or 0) and 1 or 2
      r.waits = s.me <= 0 and (r.waits or 0) + dt or 0 -- he may still be on his way to it, as fast as he can
      if s.me <= 0 and (s.his <= 0 or r.waits > M.WAITS) or r.left <= 0 or gap < -400 then
        if r.fastMe and r.fastMe > r.fastHis then return ends('won', 'You were faster') end
        return ends('lost', r.fastMe and 'He was faster' or 'Too late')
      end
    else
      local before = s.his <= 0 and s.hisAt and s.meAt and s.hisAt < s.meAt -- both in the same moment: whoever's front was over the line earlier
      if s.me <= 0 and all and not before then return ends('won', 'You were first') end
      if s.his <= 0 then return ends('lost', 'He was first') end
    end
    if r.left <= 0 then return ends('lost', 'Too late') end
    return
  end

  if kind == 'lead' then
    if gap > 4 and s.hisTrouble then r.held = r.held -- he stands or gets out of something: that is not being faster, it does not count
    elseif gap > 4 then r.held = r.held + dt * (gap > 200 and 2 or 1) else r.held = max(0, r.held - 2 * dt) end
    r.part = clamp(r.held / r.need, 0, 1)
    if r.held >= r.need then return ends('won', 'He cannot keep up') end
    r.behind = (gap < -M.GONE * 0.5 or s.apart > M.GONE and gap < 0) and r.behind + dt or 0
    if r.behind > 3 then return ends('lost', 'He is gone') end
    if s.roadEnds then return ends(gap > 4 and 'won' or 'off', 'The road ends here') end
    if r.left <= 0 then -- in front when the time is up is won as well, even if the seconds in front were not all there yet
      if gap > 4 then return ends('won', 'You were in front at the end') end
      return ends('lost', 'He was in front at the end')
    end
  elseif kind == 'outrun' then
    r.away = s.apart > M.AWAY and gap > 0 and r.away + dt or 0
    r.part = clamp(gap > 0 and s.apart / M.AWAY or 0, 0, 1)
    if r.away >= M.AWAY_FOR then return ends('won', 'You lost him') end
    r.behind = gap < -150 and r.behind + dt or 0
    if r.behind > 5 then return ends('lost', 'He is gone') end
    if r.left <= 0 then return ends('lost', 'He is still there') end
    if s.roadEnds then return ends('off', 'The road ends here') end
  elseif kind == 'tail' then
    if s.apart > M.CLOSE then r.slack = r.slack - dt * (s.apart > 2.5 * M.CLOSE and 2 or 1) else r.slack = min(M.SLACK, r.slack + dt * 0.4) end
    r.part = clamp(r.time / r.need, 0, 1)
    r.place = s.apart <= M.CLOSE and 1 or 2
    if r.slack <= 0 then return ends('lost', 'He got away') end
    if r.time >= r.need then return ends('won', 'You stayed on him') end
    if s.roadEnds then return ends(r.time > r.need * 0.4 and 'won' or 'off', 'The road ends here') end
  end
end

-- What is paid in the end, and what changed it
function M.pay(r)
  if r.over ~= 'won' then return 0 end
  local pay, notes = r.prize, {}
  if r.dirty then pay = pay * M.DIRTY notes[#notes + 1] = 'half, you took him out'
  elseif r.scared then pay = pay * M.DIRTY notes[#notes + 1] = 'half, he backed out'
  elseif r.alone then pay = pay * M.DIRTY notes[#notes + 1] = 'half, he did not finish' end
  if r.chase then pay = min(M.MOST, pay * M.HOT) notes[#notes + 1] = 'police behind you' end
  return floor(pay / 5 + 0.5) * 5, table.concat(notes, ', ')
end

-- What the player has to know right now, one short line: the text, what is left and how it is counted
function M.line(r)
  local kind = r.kind
  if kind == 'lead' then
    if (r.gap or -1) > 4 then
      local more = max(0, min(r.need - r.held, r.left))
      return 'Stay in front of him', more, string.format('%d s to go', floor(more + 0.99))
    end
    return r.text, r.left, string.format('%d s left', floor(r.left + 0.99))
  elseif kind == 'outrun' then return (r.gap or 0) < 0 and 'Pass him, then lose him' or r.text, r.left, string.format('%d s left', floor(r.left + 0.99))
  elseif kind == 'tail' then return r.slack < M.SLACK * 0.6 and 'Get closer' or r.text, max(0, r.need - r.time), string.format('%d s to go', floor(max(0, r.need - r.time) + 0.99))
  elseif kind == 'run' and r.check <= r.checks then return string.format('Checkpoint %d of %d', r.check, r.checks), nil, nil end
  return r.text
end

return M
