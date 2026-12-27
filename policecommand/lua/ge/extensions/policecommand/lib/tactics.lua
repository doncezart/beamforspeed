-- The police team's brain: picks a play, gives every unit a job and changes both when things change.
-- Plain maths and no game calls, so it can be tested outside BeamNG.
--
-- Positions use the suspect's path (see pathframe.lua): s = metres ahead of the suspect, l = metres to its right.
--
-- Plays:  chase  follow it, nobody is close yet
--         box    get in front, beside and behind
--         press  the box is closed: slow it down, bumper to bumper
--         pin    it has stopped: touch it on all sides and hold it there
--         pit    one unit turns it round by its rear wheel, the others hang back
--         ram    the car behind bumps it
--         (boxIn)  next to the play: a box they agree on, one in front, one beside, one behind, nobody attacks meanwhile (boxin.lua)
--         rolling  cars ahead of it drive side by side and slow down together (rolling.lua)
--
-- A car ahead of the suspect that points the same way never turns round for it: it lets the suspect come and is the front car then.
-- Turning round costs about 12 s, so every plan counts it, and it is done where there is room: at a junction if one is near.
-- Strips and roadblocks (env.hazards): everybody takes the free passage or stops in front of them (hazards.lua), and with one ahead
-- of the suspect the others drop back and let it drive into the trap.
--
-- Striking goes on next to the box (self.fury, from the firm level up): whoever comes up behind or beside the suspect with room for it
-- attacks at once, falls back, and the next one is already on its way. See "Striking" below. The plays pit and ram of their own are
-- only used when fury is 0.
--
-- Solo jobs next to the play:  cutoff  drive another way round and stand in its way (the wrong way through a roundabout)
--                              block   it comes back towards us: stand in its way instead of turning round
--                              road    the roads are a shorter way to it than its own trail
--                              around  its trail is no good for this car (too steep, others got stuck there): wait on the nearest road
--                              lead    a fresh car ahead of the suspect: roll along until it catches up
--                              post    part of a roadblock: stand there until the suspect is through (roadblock.lua)
--                              gate    closes a side road, so that the suspect stays on the way to a trap (roadblock.lua)
--                              rolling part of a rolling roadblock (rolling.lua)
--                              side    wait in a side road and hit it from the side at the junction
--                              search  nobody sees the suspect: look where it may have gone
--
-- Two cars that cannot get past try it together: one on each side, and the one that gets a gap goes ("the squeeze", self.trick)

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local fitness = require('/lua/ge/extensions/policecommand/lib/fitness')
local arrest = require('/lua/ge/extensions/policecommand/lib/arrest')
local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')
local hazards = require('/lua/ge/extensions/policecommand/lib/hazards')
local priority = require('/lua/ge/extensions/policecommand/lib/priority')
local roadblock = require('/lua/ge/extensions/policecommand/lib/roadblock')
local roadline = require('/lua/ge/extensions/policecommand/lib/roadline')
local rolling = require('/lua/ge/extensions/policecommand/lib/rolling')
local habits = require('/lua/ge/extensions/policecommand/lib/habits')
local roles = require('/lua/ge/extensions/policecommand/lib/roles')
local boxin = require('/lua/ge/extensions/policecommand/lib/boxin')
local troubles = require('/lua/ge/extensions/policecommand/lib/trouble')
local rammer = require('/lua/ge/extensions/policecommand/lib/rammer')
local turnram = require('/lua/ge/extensions/policecommand/lib/turnram')

local cornerSpeed = roadnet.cornerSpeed
local sqrt, abs, min, max, atan2 = math.sqrt, math.abs, math.min, math.max, math.atan2
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end
-- stands in a roadblock: the others count on it being out of their way in time, see hazards.approach
local function posted(u) return u.solo and u.solo.job == 'post' and not u.solo.jammed and u.solo.move ~= 'ahead' end
local function sign(v) return v < 0 and -1 or 1 end
-- m from the nose to the place it steers for. At speed it has to be further ahead, or a car swings from side to side
local function aimAhead(speed) return clamp(speed * (0.72 + 0.2 * clamp((speed - 18) / 14, 0, 1)), 8, 75) end

M.CALM, M.FIRM, M.AGGRESSIVE = 1, 2, 3

local QUEUE = 0.08 -- s of distance in the queue through the gap of a roadblock: there they go bumper to bumper
local AVERAGE = {speed = 1, gap = 1, contact = 1, squeeze = 1, pit = 1, patience = 1, brave = 0.5} -- an officer nobody has told us about
local NO_HABITS = {dodge = 0, brakeCheck = 0, turn = 0, offRoad = 0, weave = 0, pass = 0, sure = 0}

local STYLE = {
  {patience = 1e9, catchUp = 12, closing = 2.0, laneChange = 1.8, passGap = 1.6, gapFront = 4, gapRear = 4, gapSide = 1.2}, -- calm: box only, no contact
  {patience = 22,  catchUp = 13, closing = 2.5, laneChange = 2.2, passGap = 1.2, gapFront = 3, gapRear = 3, gapSide = 0.9, press = 0.45},
  {patience = 11,  catchUp = 14, closing = 3.2, laneChange = 3.0, passGap = 0.9, gapFront = 2.5, gapRear = 2, gapSide = 0.7, press = 0.8, pit = true},
}

-- The way ahead for the driver, as x, y, x, y ...: it looks for obstacles along this line, bends included.
-- at(d) returns x, y of the place d metres on
local function wayAhead(u, at, from, speed)
  local list = u.path or {}
  for i = #list, 1, -1 do list[i] = nil end
  local far = clamp(speed * 1.5 + 9, 14, 58)
  local step = max(5, (far - from) / 6)
  -- A car that is still beside its line comes over to it bit by bit. With the whole step sideways in the first few metres the driver
  -- sees a sharp bend there and brakes.
  local offX, offY, ease = 0, 0, clamp(speed * 1.3, 8, 60)
  if speed > 10 then
    local ax, ay = at(0)
    local bx, by = at(5)
    local ex, ey = bx - ax, by - ay
    local len = sqrt(ex * ex + ey * ey)
    if len > 1 then
      ex, ey = ex / len, ey / len
      local half = (u.length or 4.8) * 0.5
      local off = (u.x + u.dx * half - ax) * ey - (u.y + u.dy * half - ay) * ex
      if abs(off) < 6 then offX, offY = ey * off, -ex * off end
    end
  end
  for d = from, far, step do
    local x, y = at(d)
    if d < ease then
      local t = d / ease
      local w = 1 - t * t * (3 - 2 * t)
      x, y = x + offX * w, y + offY * w
    end
    local n = #list
    list[n + 1], list[n + 2] = x, y
  end
  u.path = list
end

local Team = {}
Team.__index = Team

function M.new(level, random)
  return setmetatable({
    level = level, style = STYLE[level], random = random or math.random, play = 'chase', time = 0, planTimer = 0,
    stands = {time = 0, tries = 0}, soloTimer = 0, soloNext = 0, lastSaid = {}, cutoffs = 0, blocks = 0, boxFails = 0, pitFails = 0, closed = 0, open = 0, arrest = arrest.new(), events = {}, plays = {}, swaps = 0, hits = 0,
    trouble = troubles.new(), about = turnram.new(), escort = 0, weave = 0, tricks = 0, tricksWon = 0, trickAt = 0,
    traps = {}, openBy = {}, letBy = {}, passes = 0, tight = {}, where = {}, turns = 0, habit = NO_HABITS, limp = 0, fury = 0, hunted = 0, drift = 0, strikeIn = 0, strikes = 0, struck = {}, lastSide = -1, rollIn = 1, rollings = 0, units = {},
  }, Team)
end

function Team:setLevel(level) self.level, self.style = level, STYLE[level] end

function M.newUnit(id, name, length, width)
  return {id = id, name = name, length = length, width = width, contact = true, s = 0, l = 0, speed = 0, facing = 1, trim = 0, lineL = nil, slot = nil, text = '', errS = 0, errL = 0, err = math.huge}
end

-- event: see INTERFACES.md. unit: who says it. Orders come from the leader, reports from the car itself.
function Team:say(text, event, unit)
  self.events[#self.events + 1] = {time = self.time, text = text, event = event, seat = unit and unit.seat, team = unit and unit.team}
end

-- the same news again within a few seconds is no news
function Team:sayOnce(text, event, unit)
  if self.time - (self.lastSaid[text] or -99) > 6 then
    self.lastSaid[text] = self.time
    self:say(text, event, unit)
  end
end

-- who gives the order: the leader of the team that is nearest to the suspect
function Team:leader()
  local best, bestAway, team
  for _, u in ipairs(self.units) do
    local away = abs(u.s or 999) + abs(u.l or 0)
    if not u.out and (not best or away < bestAway) then best, bestAway = u, away end
  end
  team = best and best.team
  for _, u in ipairs(self.units) do if not u.out and u.lead and u.team == team then return u end end
  return best
end

local function measure(tracker, u)
  u.s, u.l = tracker:project(u.x, u.y, u.dx, u.dy, u.placed and u.s or nil)
  u.placed = true
  local _, _, _, dx, dy = tracker:pointAt(u.s, 0)
  u.facing = u.dx * dx + u.dy * dy
  -- on the suspect's road in front of it and pointing the same way: it only has to wait
  u.ahead = tracker.onRoad and u.s > 6 and u.s < 175 and u.facing > 0.3 and abs(u.l) < 12 and not u.offRoad or false
end

---------------------------------------------------------------------------------------------------
-- Choosing a play
---------------------------------------------------------------------------------------------------

-- What the radio says about a suspect that stands. A short stop is nothing to talk about; after a while it has stopped. Stuck is something
-- else: it wants to go and does not get anywhere, wheels spinning or engine pulling, for some seconds.
local STOPPED, STUCK = 4, 5 -- s
-- blind: nobody sees it, so nobody can say anything about it, and the count starts again when somebody does
function Team:standing(suspect, dt, blind)
  local st = self.stands
  if blind then st.time, st.tries, st.told, st.stuck = 0, 0, false, false return end
  if suspect.speed > 4.5 or not self.fled or self.caught then
    if st.told and suspect.speed > 4.5 and not self.caught then self:say(st.stuck and 'Suspect got free and is moving again' or 'Suspect is moving again', 'moving', self:nearestUnit()) end
    st.time, st.tries, st.told, st.stuck = 0, 0, false, false
    return
  end
  st.time = suspect.speed < 1.5 and st.time + dt or max(0, st.time - dt)
  local t = suspect.tele
  local trying = t and suspect.speed < 1 and (t.hand or 0) < 0.5 and ((t.throttle or 0) > 0.35 or (t.wheelSpeed or 0) > 2)
  st.tries = trying and st.tries + dt or max(0, st.tries - dt * 0.5)
  if not st.told and st.time > STOPPED and st.tries < 1.5 then
    st.told = true
    self:say('Suspect has stopped', 'stopped', self:nearestUnit())
  elseif not st.stuck and st.tries > STUCK then
    st.told, st.stuck = true, true
    self:say('Suspect is stuck and trying to get free', 'suspect_stuck', self:nearestUnit())
  end
end

-- Plans for a box or a PIT are only for somebody who is there: with nobody near the suspect they are neither made nor said
local CLOSE_WORK, CLOSE = {box = true, press = true, pit = true, ram = true, pin = true}, 60 -- m, as the crow flies
function Team:somebodyClose(reach)
  local s = self.suspectAt
  if not s then return true end
  reach = (reach or CLOSE) ^ 2
  for _, u in ipairs(self.units) do
    if not u.out and not u.joining and u.x and not (u.solo and u.solo.job ~= 'intercept') and (u.x - s.x) ^ 2 + (u.y - s.y) ^ 2 < reach then return true end
  end
  return false
end

function Team:setPlay(play, text, event, unit)
  if play ~= self.play then self.plays[play] = (self.plays[play] or 0) + 1 end
  self.play, self.playTime, self.planTimer, self.closed, self.open = play, 0, 0, 0, 0
  self.pit, self.ram, self.farFor, self.trick = nil, nil, 0, nil
  if text and (not CLOSE_WORK[play] or self:somebodyClose()) then self:sayOnce(text, event, unit or self:leader()) end
end

-- how likely each play is to be picked right now, as weights: box, PIT, bump
function Team:odds(suspect, notThis)
  local limp = self.limp > 0.3 and self.limp or 0 -- it can hardly drive any more: finish it
  local wBox = max(0.5, 3 - 1.2 * self.boxFails + 0.8 * self.pitFails)
  local able = self.canHit ~= false -- somebody close has a push bar
  local wPit = self.style.pit and able and not self.slippery and not self.bendy and suspect.speed > 9 and suspect.speed < 36 and max(0.3, 1.2 + 1.3 * self.boxFails - 1.0 * self.pitFails) * (1 + limp) or 0
  local wRam = self.level >= M.FIRM and able and suspect.speed > 6 and (0.4 + 0.4 * self.boxFails) * (1 + 2 * limp) or 0
  if notThis == 'box' then wBox = wBox * 0.2 elseif notThis == 'pit' then wPit = wPit * 0.2 elseif notThis == 'ram' then wRam = 0 end
  return wBox, wPit, wRam
end

function Team:decide(suspect, notThis)
  if not self:somebodyClose() then
    if self.play ~= 'chase' then self:setPlay('chase') end
    return
  end
  if suspect.speed < 3 then return self:setPlay('pin') end
  if self.fury > 0 then return self:setPlay('box', 'Set up the box', 'box') end -- the PITs and the pushing go on all the time then
  local wBox, wPit, wRam = self:odds(suspect, notThis)
  local pick = self.random() * (wBox + wPit + wRam)
  if pick < wBox then return self:setPlay('box', 'Set up the box', 'box') end
  if pick < wBox + wPit then return self:setPlay('pit', 'Set up a PIT', 'pit') end
  return self:setPlay('ram', 'Push it from behind', 'ram')
end

function Team:patience() return self.style.patience * (self.limp > 0.3 and 1 - 0.5 * self.limp or 1) end

-- the timer that ends the current play, for the window: what it counts, seconds so far, limit
function Team:clock()
  local play, t = self.play, self.playTime or 0
  if self.farFor and self.farFor > 0 and play ~= 'chase' then return 'Too far behind', self.farFor, 1 end
  if play == 'box' then
    if self.closed > 0 and self.level >= M.FIRM then return 'Box closed', self.closed, 1 end
    if self.style.patience < 1e6 then return 'Patience with the box', t, self:patience() end
  elseif play == 'press' then return 'Box has a gap', self.open, 1.2
  elseif play == 'pit' then
    if self.pit and self.pit.phase == 'after' then return 'Did the PIT work?', self.pit.time, 1.5 end
    return 'Patience with the PIT', t, 9
  elseif play == 'ram' then return 'Patience with bumping', t, 7 end
  return 'Time on this plan', t
end

-- which sides of the suspect are covered right now
local function coverage(units, suspect)
  local front, rear, side, touching = false, false, false, 0
  for _, u in ipairs(units) do
    local halfLen, halfWid = (u.length + suspect.length) * 0.5, (u.width + suspect.width) * 0.5
    local gapS, gapL = abs(u.s) - halfLen, abs(u.l) - halfWid
    if gapS < 0.7 and gapL < 0.7 then touching = touching + 1 end
    if abs(u.l) < 1.5 and gapS < 6.5 then
      if u.s > 0 then front = true else rear = true end
    elseif gapS < -1.5 and gapL < 2 then
      side = true
    end
  end
  return front, rear, side, touching
end

function Team:nearestUnit()
  local best, bestAway
  for _, u in ipairs(self.units) do
    local away = abs(u.s or 999) + abs(u.l or 0)
    if not u.out and (not best or away < bestAway) then best, bestAway = u, away end
  end
  return best
end

function Team:think(units, suspect, dt)
  self.suspectAt = suspect.x and suspect or nil
  local nearest = math.huge
  for _, u in ipairs(units) do nearest = min(nearest, abs(u.s) + abs(u.l)) end
  local front, rear, side, touching = coverage(units, suspect)
  local closed = front and (rear or side)
  self.nearest, self.touching, self.nosed = nearest, touching, front
  self.closed = closed and self.closed + dt or 0
  self.open = closed and 0 or self.open + dt
  local play = self.play
  if self.follow then
    if play ~= 'follow' then self:setPlay('follow') end
    self.escort, self.playTime = 0, (self.playTime or 0) + dt
    return
  elseif play == 'follow' then self:setPlay('chase') return end
  if self.trapAt and suspect.speed > 3 then -- a strip or a roadblock is coming up: no new plans, no contact, let it drive in there
    if play == 'pit' or play == 'ram' or play == 'press' then self:setPlay('box') end
    self.playTime, self.escort = 0, max(0, self.escort - dt)
    return
  end
  self.playTime = (self.playTime or 0) + dt
  if play == 'rolling' then return end -- see Team:roll
  local fury = self.fury

  -- driving behind it for a while without anybody getting in front
  local escorted = nearest < 40 and suspect.speed > 8 and not front and (play == 'box' or play == 'pit' or play == 'ram')
  self.escort = front and 0 or max(0, self.escort + (escorted and dt or -dt))
  self.farFor = nearest > 70 and (self.farFor or 0) + dt or 0
  if self.farFor > 1 then
    if play ~= 'chase' then self:setPlay('chase', 'Suspect is pulling away, close up', 'catch_up') end
  elseif play == 'chase' then
    if nearest < 40 and (suspect.speed > 3 or self.time > 5) then self:decide(suspect) end
  elseif play == 'box' then
    if suspect.speed < (fury > 0 and 3 or 2) and self.playTime > (fury > 0 and 0.3 or 1) and not self.noArrest then self:setPlay('pin', 'Surround it')
    elseif self.closed > 1 and self.level >= M.FIRM then self:setPlay('press', not self.boxIn and 'Box closed, slow it down' or nil, 'box_closed')
    elseif self.playTime > self:patience() and not front and not self.trick then
      self.boxFails = self.boxFails + 1
      self:decide(suspect, 'box')
    end
  elseif play == 'press' then
    if suspect.speed < 2 then self:setPlay('pin', 'Surround it')
    elseif self.open > 1.2 then
      self.boxFails, self.broke = self.boxFails + 1, (self.broke or 0) + 1
      if not self.boxIn then self:say('Suspect is out of the box', 'box_broken', self:nearestUnit()) end
      self:decide(suspect)
    end
  elseif play == 'pin' then
    if suspect.speed > 4.5 then
      if self.playTime > 2 then self.boxFails, self.broke = self.boxFails + 1, (self.broke or 0) + 1 end
      self:decide(suspect)
    end
  elseif play == 'pit' then
    local p = self.pit
    if suspect.speed < 2 then self:setPlay('pin', 'Surround it')
    elseif p and p.phase == 'after' then
      if suspect.slide > 0.45 or suspect.speed < p.speed * 0.6 then
        self.hits, self.pitFails = self.hits + 1, 0
        self:setPlay('box', 'PIT worked, close in', 'pit_worked', p.unit)
      elseif p.time > 1.5 then
        self.pitFails = self.pitFails + 1
        self:say('PIT did not work', 'pit_failed', p.unit)
        self:decide(suspect, 'pit')
      end
    elseif self.playTime > 9 and not (p and p.phase == 'strike') then
      self.pitFails = self.pitFails + 1
      self:decide(suspect, 'pit')
    end
  elseif play == 'ram' then
    if suspect.speed < 2 then self:setPlay('pin', 'Surround it')
    elseif self.ram and self.ram.hit and self.ram.hit > 0.8 then self:decide(suspect, 'ram')
    elseif self.playTime > 7 then self:decide(suspect, 'ram') end
  end
end

---------------------------------------------------------------------------------------------------
-- Handing out jobs
---------------------------------------------------------------------------------------------------

local function halfPack(u, suspect) return (u.length + suspect.length) * 0.5 end
-- metres from the middle of the suspect to the edge of what can be driven on: the road, and the shoulder where that is flat and free
local function room(env, side)
  if side < 0 then return env.roomLeft + (env.shoulderLeft or 0) end
  return env.roomRight + (env.shoulderRight or 0)
end

local CLOSE = 4 -- so many cars go right up to the suspect. More of them only get in each other's way
function Team:slots(units, suspect, env)
  local st, play, w = self.style, self.play, suspect.width
  local list = {}
  local function add(name, s, l, side) list[#list + 1] = {name = name, s = s, l = l, side = side} end
  local len, wid = (units[1].length + suspect.length) * 0.5, (units[1].width + w) * 0.5
  if play == 'rolling' then -- others close the road in front of it: keep off its bumper until they have it
    local on = self.plan and self.plan.phase ~= 'gather'
    add('rear', -len - (on and 3 or 14), 0)
    if on and #units >= 2 then add('side', -len * 0.6, wid + st.gapSide, true) end
    if on and #units >= 3 then add('side2', -len * 0.6, wid + st.gapSide, true) end
    for i = #list + 1, #units do add('cover' .. i, -len - 8 * i, 0) end
  elseif play == 'pit' then
    add('pit', -len + 1.6, 0)
    for i = 2, #units do add('cover' .. i, -len - (self.limp > 0.3 and 2 or 7) - 9 * (i - 1), 0) end
  elseif play == 'follow' then -- a traffic stop: lights on, right behind, nobody touches it
    for i = 1, #units do add('cover' .. i, -len - 4.5 - min(16, suspect.speed * 0.4) - 9 * (i - 1), 0) end
  elseif play == 'chase' then
    for i = 1, #units do add('chase' .. i, -len - 5 - 9 * (i - 1), 0) end
  elseif play == 'ram' then
    add('ram', -len, 0)
    if #units >= 2 then add('front', len + st.gapFront, 0) end
    for i = 3, #units do add('cover' .. i, -len - 7 - 9 * (i - 2), 0) end
  else
    local tight = play ~= 'box' or self.slow
    add('front', len + (tight and 0 or st.gapFront), 0)
    add('rear', -len - (tight and 0 or st.gapRear + 3 * self.fury), 0) -- a run-up for the next push
    local gap = tight and 0.1 or st.gapSide
    if #units >= 3 then add('side', 0, wid + gap, true) end
    if #units >= 4 then add('side2', 0, wid + gap, true) end
    for i = 5, #units do add('cover' .. i, -len - (8 - 2 * self.fury) * (i - 3), 0) end
  end
  for i = CLOSE + 1, #list do list[i].s = min(list[i].s, -len - 22 - 12 * (i - CLOSE - 1)) end -- the others wait on the road, each with room to turn
  return list
end

-- how long a unit needs for a slot, roughly in seconds
function Team:cost(u, slot, side, suspect, env)
  local l = slot.side and slot.l * side or slot.l
  if slot.name == 'pit' then l = 2.2 * side end
  local ds = slot.s - u.s
  local cost = abs(ds) / (ds > 0 and 7 or 5) + abs(l - u.l) * 0.35
  if u.facing < 0 then cost = cost + 6 end
  if slot.name == 'front' and u.s < 0 and max(room(env, -1), room(env, 1)) < 2.6 and suspect.speed > 8 then cost = cost + 8 end
  -- right on its tail with no room to pull out
  if slot.name == 'front' and suspect.speed < 4 and u.s < 0 and u.s > -halfPack(u, suspect) - 5 and abs(u.l) < 1.6 then cost = cost + 5 end
  if l ~= 0 and room(env, side) < 2.6 then cost = cost + 4 end
  if not u.contact and (slot.name == 'pit' or slot.name == 'ram') then cost = cost + 40 end -- no push bar
  if u.ahead and u.s > halfPack(u, suspect) + 1 then -- it is there already, the suspect comes to it
    cost = slot.name == 'front' and 0.02 * u.s or cost + 5
  end
  cost = cost - priority.bonus(u, slot.name, self.where)
  local o = u.officer
  if o then
    if slot.name == 'pit' then cost = cost - 6 * ((o.pit or 1) - 1) + (o.ordersOnly and 6 or 0)
    elseif slot.name == 'ram' then cost = cost - 4 * (o.contact - 1) + (o.ordersOnly and 6 or 0)
    elseif slot.name == 'front' then cost = cost - 1.5 * (o.brave - 0.5) end
  end
  if u.slot == slot.name and (not slot.side or u.side == side) then cost = cost - 2.2 end -- do not swap for small gains
  return cost
end

-- Who takes which place, so that all together lose the least time (the Hungarian method). costs[i][k]: unit i, place k; n units, m places, n <= m.
-- Trying all combinations was fine with six cars and stood still for minutes with ten. Returns {place of unit i}, and the sum
function M.match(costs, n, m)
  local u, v, p, way = {}, {}, {}, {}
  for i = 0, n do u[i] = 0 end
  for k = 0, m do v[k], p[k], way[k] = 0, 0, 0 end
  for i = 1, n do
    p[0] = i
    local at, least, done = 0, {}, {}
    for k = 0, m do least[k] = math.huge end
    repeat
      done[at] = true
      local row, step, nextAt = p[at], math.huge, 0
      for k = 1, m do
        if not done[k] then
          local c = costs[row][k] - u[row] - v[k]
          if c < least[k] then least[k], way[k] = c, at end
          if least[k] < step then step, nextAt = least[k], k end
        end
      end
      if step == math.huge then return end -- a cost that is no number
      for k = 0, m do
        if done[k] then u[p[k]], v[k] = u[p[k]] + step, v[k] - step else least[k] = least[k] - step end
      end
      at = nextAt
    until p[at] == 0
    repeat
      local from = way[at]
      p[at] = p[from]
      at = from
    until at == 0
  end
  local out, sum = {}, 0
  for k = 1, m do if p[k] ~= 0 then out[p[k]] = k sum = sum + costs[p[k]][k] end end
  return out, sum
end

function Team:assign(units, suspect, env)
  if not units[1] then return end
  local slots, n = self:slots(units, suspect, env), #units
  local best, bestCost, allCosts = nil, math.huge, {}
  for _, side in ipairs({-1, 1}) do
    local costs = {}
    for i, u in ipairs(units) do
      costs[i] = {}
      for k, slot in ipairs(slots) do costs[i][k] = self:cost(u, slot, slot.name == 'side2' and -side or side, suspect, env) end
    end
    allCosts[side] = costs
    local pick, sum = M.match(costs, n, #slots)
    if pick and sum < bestCost then
      best, bestCost = pick, sum
      best.side = side
    end
  end
  if not best then return end
  for i, u in ipairs(units) do
    local slot = slots[best[i]]
    u.options = {} -- what it weighed up, for the window: seconds it would take to fill each spot
    for k, other in ipairs(slots) do u.options[k] = {name = other.name, cost = max(0, allCosts[best.side][i][k]), taken = k == best[i]} end
    local side = slot.name == 'side2' and -best.side or best.side
    if u.slot and u.slot ~= slot.name and self.assignedPlay == self.play then self.swaps = self.swaps + 1 end
    if u.slot ~= slot.name then u.trim, u.through, u.passSide = 0, false, nil end
    u.slot, u.side, u.slotS, u.slotL = slot.name, side, slot.s, slot.side and slot.l * side or slot.l
  end
  self.assignedPlay = self.play
end

---------------------------------------------------------------------------------------------------
-- Driving one unit
---------------------------------------------------------------------------------------------------

local function sideWord(l) return l < 0 and 'left' or 'right' end

-- A car comes out of a side road. Will this colleague be in the junction at the same time? c: {main = points of the suspect's road,
-- at = m along it to the junction, enter = s until the car is on the road, its = s until the suspect gets there}.
-- Returns true or false, and how far it still is to the junction
function M.clash(c, o)
  if not c or not o.x then return false end
  local along = roadline.progress(c.main, o.x, o.y)
  local p, mx, my = roadline.at(c.main, along)
  if (o.x - p.x) ^ 2 + (o.y - p.y) ^ 2 > 12 * 12 then return false end -- on another road
  local d, long = c.at - along, (o.length or 4.8) * 0.5
  local v = (o.speed or 0) * ((o.dx or 0) * mx + (o.dy or 0) * my)
  if abs(v) < 3 then return abs(d) < 7 + long, d end -- stands there
  local from, to = (d - 5 - long) / v, (d + 5 + long) / v -- s until its nose is in, until its tail is out
  if from > to then from, to = to, from end
  return to > max(0, c.enter - 0.5) and from < c.its + 0.2, d
end

function Team:command(tracker, u, units, suspect, env, dt)
  local st, play = self.style, self.play
  local halfLen, halfWid = (u.length + suspect.length) * 0.5, (u.width + suspect.width) * 0.5
  local goalS, goalL, extra, push, look = u.slotS, u.slotL, 0, false, nil
  local brake -- top speed given by the play
  local waits -- moved over for the front car
  local text
  local kind = u.slot:match('^%a+')
  local officer, habit = u.officer or AVERAGE, self.habit
  local sure = habit.sure or 0
  if self.flank and self.flank.unit == u then return self:goForFlank(u, self.flank, suspect) end
  if kind == 'cover' and env.offRoad and not u.strike and not env.lost and suspect.speed < 11 then -- the first four go in after it, that is enough
    local away = (u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2
    if away < 70 * 70 and (not u.offRoad or away > 18 * 18) then return self:stay(u, u.offRoad and 'Keeping its distance' or 'Waiting for you on the road') end
  end
  if play == 'pin' and suspect.speed < 3 then return self:cover(tracker, u, units, suspect, env, kind, dt) end
  u.holding, u.nearFor = nil, 0
  if u.strike and u.strike.kind == 'head' then return self:headOn(u, units, suspect) end
  local trick = self.trick
  if trick and (trick.left == u or trick.right == u) then kind = 'prong' end
  local fury, slow = self.fury, self.slow
  local attack = u.strike
  local least -- it comes at least this much faster than the suspect
  local part = boxin.part(self.boxIn, u) -- its place in the box they agreed on
  local role = not part and not attack and kind ~= 'prong' and suspect.speed > 9 and not slow and (play == 'box' or play == 'chase') and u.role or nil
  if role and (role.name == 'block' or role.name == 'hound') then role = nil end -- those two are driven as always
  if attack then kind = attack.kind == 'pit' and 'pit' or 'ram' end
  -- It had contact: it stays on the bumper and does not start going round or falling back, unless a teammate is there already
  if fury > 0.2 and not attack and not part and not role and self.time < (u.tailUntil or 0) and u.s < -halfLen + 0.5 and u.s > -45 and suspect.speed > 11 and (kind == 'front' or kind == 'side' or kind == 'cover' or kind == 'chase') then
    local taken
    for _, other in ipairs(units) do if other ~= u and other.s > u.s and other.s < -halfLen + 1 and abs(other.l) < 2.5 then taken = true end end
    if not taken then kind, goalS, goalL = 'tail', -halfLen - 0.6, 0 end
  end

  -- One of them is about to come out of a side road: that place belongs to it. Next to the suspect or in front of it they get out of the way
  local coming = self.sideAt and self.time - self.sideAt < 0.3 and suspect.speed > 9 and not (attack and attack.phase == 'strike')
  local stopAt -- m to the junction it has to leave free
  local apart = clamp(suspect.speed * 1.05, 9, 52) -- m behind: enough to stop or steer round what is left there after the hit
  u.keepsClear = nil
  local c = self.crossing
  if not coming and c and c.unit ~= u and self.sideAt and self.time - self.sideAt < 3 and not c.unit.out and c.unit.speed < 18 and u.s < halfLen then
    -- it has just happened and that car still stands across the road: nobody rushes past there yet
    local _, d = M.clash(c, u)
    local gap = d and sqrt((c.unit.x - u.x) ^ 2 + (c.unit.y - u.y) ^ 2) or 0
    if d and d > 0 and gap < 14 + u.speed * 1.6 and (c.unit.x - u.x) * u.dx + (c.unit.y - u.y) * u.dy > 0 then
      kind, role, part, attack = 'cover', nil, nil, nil
      goalS, goalL, stopAt, text = -halfLen - apart, clamp(u.l, -2, 2), max(0, gap - 13), 'Waiting until the road is free'
    end
  end
  if coming and (u.s > -halfLen - apart or kind == 'front' or kind == 'side' or kind == 'prong' or part or attack) then
    kind, role, part, attack = 'cover', nil, nil, nil
    if u.s > halfLen + 6 then
      goalS, goalL, least = u.s + 20, clamp(u.l, -2, 2), 8 -- on ahead, past the junction before it all happens
      local bad, d = M.clash(self.crossing, u)
      if bad and d > 12 + u.speed * u.speed / (2 * 6 * (u.grip or env.grip or 1)) then u.keepsClear, stopAt, least = true, d - 12, nil end -- it would not make it
    else goalS, goalL = -halfLen - apart, u.s > -halfLen - 0.5 and sign(u.l) * max(abs(u.l), halfWid + 0.5) or 0 end
    text = u.keepsClear and 'Keeping the junction free' or 'Making room'
  elseif stopAt then -- see above
  elseif part then
    local p = self.boxIn.slots[part]
    kind = part == 'runner' and 'front' or part
    if p then goalS, goalL, extra, push, brake, least, text = p.s, p.l, p.extra, p.push, p.top, p.least, p.text else goalS, goalL, text = -halfLen - 5, 0, 'Getting into place' end
    if part == 'front' then u.through = u.s > halfLen * 0.5 elseif part == 'runner' then u.through = u.s > halfLen + 1.2 end
  elseif role then
    goalS, goalL, extra, push, brake, least, text = roles.goal(u, suspect, halfLen, halfWid, room(env, -1), room(env, 1), self.time, fury)
    kind = role.front and 'front' or role.name == 'pass' and 'front' or role.name == 'flank' and 'side' or role.name == 'feint' and 'side' or 'cover'
    if kind == 'front' then u.through = u.s > halfLen + 1.2 or role.front end
    if self.bendy and u.s < -halfLen + 1 and (kind == 'front' or kind == 'side') then goalS, goalL, push, least, text = -halfLen - 4, 0, false, nil, 'Waiting for a straight' end
  elseif attack then
    goalS, goalL, extra, push, look, least, text = self:strikeGoal(u, attack, suspect, halfLen, halfWid)
    if least and slow then least = least * suspect.speed / 11 end -- a slow one is to be stopped, not shoved along
  elseif kind == 'tail' then
    text, push, extra = 'Staying on your bumper', true, 0.5 + 0.5 * fury
  elseif kind == 'front' then
    text = play == 'pin' and 'Closing in on the front' or play == 'press' and 'Braking in front of you' or 'Blocking the front'
    if u.through then u.through = u.s > halfLen - 1.5 and abs(u.l) < 6 else u.through = u.s > halfLen + (self.level == M.AGGRESSIVE and 1.2 or 2.5) and abs(u.l) < 4.5 end
    if not u.through and self.bendy then
      goalS, text = -halfLen - 5, 'Waiting for a straight to pass'
    elseif not u.through then
      if u.s < -halfLen - 12 or not u.passSide then -- pick a side while there is still time
        -- the side with more room; it swerves to its favourite side to close the door, so rather the other one
        u.passSide = abs(u.l) > 1.3 and (u.race or 0) < 0.3 and u.s > -halfLen - 12 and sign(u.l) or (room(env, -1) + 1.5 * habit.dodge * sure >= room(env, 1) and -1 or 1)
      end
      goalL = u.passSide * (halfWid + st.passGap / officer.squeeze)
      text = 'Passing on your ' .. sideWord(goalL)
    elseif play == 'press' or play == 'pin' then
      local gap = u.s - halfLen
      push = true
      if suspect.speed > 2 then
        brake = suspect.speed - (gap > 1.5 and 1.5 or st.press or 0.5)
      end
      if gap > 12 then push = false end -- still on its way back to it
    else
      if suspect.speed > 6 then goalL = 1.3 * habit.dodge * sure end -- be where it likes to swerve to
      local gap = u.s - halfLen
      if fury > 0 and suspect.speed > 3 then goalL = clamp(goalL + self.drift * 0.6, -1.8, 1.8) end -- stay in front of its nose
      if fury > 0 and suspect.speed > 3 and gap > -1 and gap < 5 + suspect.speed * 0.5 then -- let it run into us
        push, text = true, 'Braking in your face'
        brake = suspect.speed - (gap > 1.5 and 2 + 4 * fury or 1.5 + 1.5 * fury)
      end
    end
  elseif kind == 'prong' then
    local side = trick.left == u and -1 or 1
    local gap = room(env, side) - suspect.width * 0.5 -- free road next to the suspect
    if trick.go == u and gap < u.width - 0.3 and u.s < 0 then trick.go = nil end -- it closed the door
    if not trick.go and gap > u.width + 0.25 and not (self.bendy and gap < u.width + 1) then
      trick.go = u
      trick.swaps = (trick.swaps or 0) + (trick.last and trick.last ~= u and 1 or 0)
      trick.last = u
    end
    goalL = side * (halfWid + 0.45)
    if trick.go == u then
      goalS, extra, text = halfLen + 3, 3.5, 'Going through on your ' .. sideWord(side)
    else
      goalS, text = -halfLen + 1.4, (trick.go and 'Keeping you busy on your ' or 'Crowding your ') .. sideWord(side)
    end
  elseif kind == 'side' then
    text = play == 'press' and 'Leaning on your ' .. sideWord(goalL) or play == 'pin' and 'Closing in on your ' .. sideWord(goalL) or 'Closing your ' .. sideWord(goalL)
    push = play ~= 'box' or slow
    if self.bendy and u.s < -halfLen then goalS, goalL, push, text = -halfLen - 5, 0, false, 'Waiting for a straight to pass' end
    for _, other in ipairs(units) do -- let the front car through first
      if fury < 0.4 and other.slot == 'front' and not other.through and other.passSide == u.side and other.s > -40 then
        goalS, push, text = min(goalS, other.s - other.length - 3), false, 'Waiting for the front car'
        if other.s < u.s then goalL, waits = 0, true end -- it is behind this one: out of its lane, or both wait for each other
      end
    end
  elseif kind == 'rear' then
    text = play == 'press' and 'Pushing from behind' or play == 'pin' and 'Closing in from behind' or 'Closing from behind'
    push = play ~= 'box' or slow
    if play == 'press' or slow then extra = slow and not self.nosed and 0 or 0.7 + fury
    elseif play == 'box' then
      goalS = goalS - 5 * (officer.gap - 1) + (self.limp > 0.3 and 1 or 0)
      if habit.brakeCheck * sure > 0.3 then -- it likes to stamp on the brakes: more room, and not right behind it
        goalS, goalL = goalS - 3, room(env, -1) >= room(env, 1) and -1 or 1
      end
    end
  elseif kind == 'ram' then
    self.ram = self.ram or {}
    text, push = 'Bumping you', true
    goalS, extra = -halfLen + 1, abs(u.l) < 0.9 and self.level == M.AGGRESSIVE and 2.5 or 1
    if u.s > -halfLen - 0.3 and abs(u.l) < 1.5 then self.ram.hit = self.ram.hit or 0 end
    if self.ram.hit then
      self.ram.hit = self.ram.hit + dt
      goalS, extra, text = -halfLen - 5, 0, 'Backing off'
    end
  elseif kind == 'pit' then
    local p = self.pit
    if not p or p.unit ~= u then
      local side = abs(u.l) > 1 and room(env, u.l) > 2.4 and sign(u.l) or (room(env, -1) >= room(env, 1) and -1 or 1)
      p = {unit = u, side = side, phase = 'line up', time = 0, ready = 0}
      self.pit = p
    end
    p.time = p.time + dt
    goalL = p.side * (halfWid + (u.s < -halfLen + 0.4 and 1.0 or 0.4)) -- pull out first, then close up
    text = 'Lining up a PIT on your ' .. sideWord(goalL)
    if p.phase == 'line up' then
      local lined = abs(goalS - u.s) < 0.8 and abs(goalL - u.l) < 0.7 and abs(u.speed - suspect.speed) < 3
      p.ready = lined and p.ready + dt or 0
      if p.ready > 0.25 then p.phase, p.time, p.speed = 'strike', 0, suspect.speed end
    elseif p.phase == 'strike' then
      text, push, look = 'PIT!', true, 7
      goalL, extra = -p.side * 1.2, 1.5
      if p.time > 1.4 or u.l * p.side < 0.4 then p.phase, p.time = 'after', 0 end
    else
      text, goalS = 'Backing off', -halfLen - 6
    end
  elseif kind == 'cover' then text = (coming or stopAt) and text or play == 'follow' and (suspect.speed < 2 and 'Stopping behind you' or 'Wants you to stop') or 'Hanging back, ready'
  else text = u.s > 5 and 'Turning back to you' or 'Chasing' end
  if u.ahead and not part and not role and u.s > halfLen + 14 then text, push = 'Letting you come closer', false end

  -- No moves round the outside of a bend: that is where the barrier is. Tuck in behind until the road is straight again.
  local turn = suspect.speed > 9 and not env.offRoad and tracker:turn(u.s - 12, u.s + 6 + u.speed * 1.1) or 0
  local outer = abs(turn) > 0.2 + 0.5 * clamp((20 - suspect.speed) / 8, 0, 1) and -sign(turn) or nil -- the outside of the bend: -1 left, 1 right
  if outer and goalL * outer > 0.8 and u.s < 1 - halfLen and not (attack and attack.phase == 'strike') and not (kind == 'pit' and self.pit and self.pit.phase == 'strike') then
    goalS, goalL, extra, push, least, text = min(goalS, -halfLen - 3), 0, min(extra, 0), false, nil, 'Waiting for the bend to end'
  end

  -- far behind, or the suspect left the road: drive exactly where it drove, that way is clear
  local shoulder -- it is meant to have two wheels off the road
  local strike = attack and attack.phase == 'strike' or not attack and kind == 'pit' and self.pit.phase == 'strike'
  local following = not attack and u.s < -28 - suspect.speed * 0.5 or not attack and (env.offRoad and u.s < -halfLen - 1 and suspect.speed > 7)
  if following then
    local place = 0 -- in the queue behind the suspect
    for _, other in ipairs(units) do
      if other ~= u and other.s > u.s and other.s < 0 and not (u.overtakes and u.overtakes.slow == other) then place = place + 1 end
    end
    goalS, goalL = -halfLen - 5 - 9 * place, 0
    if kind ~= 'chase' and kind ~= 'cover' or role then text = 'Catching up' end
    brake, least = nil, nil
  elseif not strike then
    -- stay on the road, also when the suspect has two wheels in the dirt
    local left, right = u.width * 0.5 - env.roomLeft, env.roomRight - u.width * 0.5
    if env.offRoad then left, right = min(0, left), max(0, right)
    elseif kind == 'prong' or kind == 'pit' or kind == 'side' or kind == 'front' and not u.through then -- two wheels on the shoulder to get past
      if goalL < left then left = max(goalL, left - (env.shoulderLeft or 0)) elseif goalL > right then right = min(goalL, right + (env.shoulderRight or 0)) end
    end
    shoulder = u.s > -25 and u.l > left - 0.6 and u.l < right + 0.6
    goalL = left < right and clamp(goalL, left, right) or (left + right) * 0.5
  end

  local grip = u.grip or env.grip or 1
  if self.trapAt and u.s < 0 and (suspect.speed > 3 or self.trapAt > 0) then -- the strip does not know who is who
    local place = 0
    for _, other in ipairs(units) do if other ~= u and other.s > u.s and other.s < 0 then place = place + 1 end end
    goalS, push, extra, brake, strike = min(goalS, -halfLen - (self.trapBack or 40) - 9 * place), false, 0, nil, false
    goalL = clamp(self.trapSide, u.width * 0.5 - env.roomLeft, max(u.width * 0.5 - env.roomLeft, env.roomRight - u.width * 0.5))
    text = self.trapBack and 'Lining up for the lane past the roadblock' or 'Dropping back, trap ahead'
  end
  -- a strip or a roadblock on its own way
  local trap, trapTop, lined = hazards.next(self.traps, u.s, u.length, u.seat), nil, false
  local straight -- down the lane past a roadblock, not where the suspect went
  if trap then
    local l
    local along, aside = hazards.axis(trap, u.x, u.y)
    straight = along and along > -45 and along < 6 and abs(aside) < 20 and hazards.fits(trap, u.width)
    l, trapTop = hazards.approach(trap, u.s, straight and trap.gapL + aside or u.l, u.speed, u.length, u.width, min(grip, env.grip or 1))
    if l then
      goalL, shoulder, lined = straight and u.l - aside or l, true, true
      text = trap.opens and hazards.fits(trap, u.width) and 'Straight past the roadblock' or hazards.fits(trap, u.width) and 'Going round the ' .. (trap.kind == 'strip' and 'spikes' or 'roadblock') or 'Waiting for the road to clear'
    end
  end

  -- never ask for the spot where the suspect is, only for one that touches it
  if not strike and abs(goalL) < halfWid - 0.1 and abs(goalS) < halfLen then
    local touch = push and 0 or 2
    goalS = (kind == 'front' and u.through) and halfLen + touch or -halfLen - touch
  end

  u.errS, u.errL = u.slotS - u.s, u.slotL - u.l
  u.err = sqrt(u.errS * u.errS + u.errL * u.errL)

  -- With the road to itself it takes the racing line instead of the suspect's, else it stays in its lane
  local behind = following and not env.offRoad -- only while catching up: close to the suspect the place behind it is worth more than a nicer line
  local free = behind and not waits and not env.offRoad and not u.offRoad and not trap and not self.trapAt and not u.yields and not u.overtakes and self:clearRoad(tracker, u, units, suspect)
  local want = free and clamp((-12 - u.s) / 12, 0, 1) or 0 -- close to the suspect it lines up with that instead
  local swap = not free and 1.5 or outer and 0.2 or 1 -- in a bend it keeps the line it has: letting go there means sliding to the outside
  u.race = (u.race or 0) + clamp(want - (u.race or 0), -swap * dt, swap * dt)
  local onLine = u.race
  local bow = onLine * tracker:race(u.s)
  local atL = u.l - bow -- where it is, measured from that line

  -- slide the wanted line sideways at a limited rate, starting from where the car really is
  local rate = strike and 9 or max((st.laneChange + ((attack or kind == 'front') and 2.5 * fury or 0)) * (kind == 'prong' and 1.5 or 1), trap and 3 or 0) * clamp(grip / 0.7, 0.5, 1)
  local from = clamp(u.lineL or atL, atL - 2.5, atL + 2.5)
  local lost = abs(atL - goalL) > 5.5 -- way off its line: head straight back to it
  if lost then from = goalL end
  -- a better car comes from behind: one makes room, the other one goes past
  local letBy = u.yields or u.overtakes
  if letBy and not trap and not attack then
    local off, half = self:beside(env, u, dt)
    if off then
      local edge = max(0, half - u.width * 0.5 - 0.25)
      goalL = u.l + (u.yields and edge or -edge) * letBy.side - off
      if u.yields then text, extra = 'Letting ' .. letBy.fast.name .. ' past', -2.5
      else text, extra = 'Passing ' .. letBy.slow.name, 4 end
    end
  end
  -- keep a door's width from teammates alongside; the one further back gives way
  local around -- a teammate that has come to a stop in the way
  for _, other in ipairs(units) do
    if other ~= u and not (trap and posted(other)) and suspect.speed > 6 and (other.speed < 3 or other.lame and not u.lame) and other.s > u.s and other.s - u.s < 30 and other.s < -8 and abs(other.l - goalL) < 3 then
      local side = other.l > (env.roomRight - env.roomLeft) * 0.5 and -1 or 1
      goalL, around = other.l + side * ((other.width + u.width) * 0.5 + 0.8), other
    elseif other ~= u and not lined and not strike and abs(other.s - u.s) < (other.length + u.length) * 0.5 + 1 and other.s > u.s then
      local clear = (other.width + u.width) * 0.5 + 0.5
      if abs(other.l - goalL) < clear then goalL = other.l + sign(u.l - other.l) * clear end
    end
  end
  local squeezed
  if not strike and not lined then -- people who just drive here: its line goes past them long before it gets there
    local past, soon = self:pastTraffic(tracker, u, goalL, onLine, env)
    if past then
      goalL, rate = past, max(rate, soon < 1.8 and 5 or 3.2)
      if soon < 2.4 and soon > 0 and abs(atL - past) > 0.7 and u.speed > 12 then squeezed = max(12, u.speed - 2 - 2.5 * min(2, abs(atL - past))) end -- not over there yet
    end
  end
  u.lineL = from + clamp(goalL - from, -rate * dt, rate * dt)

  -- closing speed along the path
  local errS = goalS - u.s
  local most = errS > 0 and min(22 + 8 * fury, (st.catchUp + 5 * fury) * officer.speed + max(0, errS - 50) * 0.5) or max(8, min(20, -errS / 6)) -- the suspect is there in about 7 s
  local closing = min(abs(errS) * (0.7 + 0.3 * fury), sqrt(2 * (st.closing + fury) * abs(errS)), most)
  if abs(errS) < 3 and not push then u.trim = clamp(u.trim + errS * 0.15 * dt, -2, 2) else u.trim = u.trim * max(0, 1 - dt) end
  local base = suspect.speed * clamp(1 + tracker.curvature * u.l, 0.7, 1.3) -- the outside of a bend is longer
  local speed = base + sign(errS) * closing + u.trim + extra
  if u.overtakes and errS < 0 then speed = max(speed, base + 2) end
  if u.ahead and errS < -30 then speed = max(speed, 4) end -- rolling along looks better than standing in the road, and it is quicker away
  if least and errS > -1 then speed = max(speed, base + least) end
  if push and suspect.speed < 3 then speed = min(speed, suspect.speed + (abs(errS) > 2.5 and 4 or 0.6 + fury)) end -- lean, do not ram

  -- slow for bends, except just behind the suspect, which has already shown that its speed is fine there
  local off = abs(atL - u.lineL)
  grip = grip * (off > 2.5 and not strike and 0.65 or 1) -- running wide: ease off until it is back on its line
  local corner, worst = tracker:cornerSpeed(u.s, u.speed, grip, env.gripAt, off < 2.5 and not u.offRoad and 1.04 + 0.05 * fury or nil,
    straight and function(path, s, l) return hazards.straight(trap, path:pointAt(s, l)) end or nil)
  corner = corner * (1 + (worst < 0.62 and 0.06 or 0.03) * fury) -- closer to what the tyres can do
  -- held in its lane with the bend going the other way: outside is the barrier, so it brakes earlier
  if behind and u.race < 0.5 and not env.offRoad then corner = corner * (1 - 0.08 * clamp(abs(tracker:race(u.s - 5 - u.speed)) + abs(tracker:race(u.s + 5 + u.speed)), 0, 1)) end
  local slick = worst < 0.62 -- snow, ice, mud: the suspect getting away with it proves nothing
  u.worst = worst
  -- close to the outer edge there is no room to slide: only as fast as the tyres hold, whatever the suspect got away with
  local edge = 0
  if outer then
    local room = (outer < 0 and env.roomLeft or env.roomRight) - outer * u.l - u.width * 0.5
    edge = clamp((1.8 - room) / 1.2, 0, 1)
    if edge > 0 then
      local safe = tracker:cornerSpeed(u.s, u.speed, u.grip or env.grip or 1, env.gripAt) * 1.02
      if safe < corner then corner = corner + (safe - corner) * edge end
    end
  end
  local limit -- what holds it back, for the window
  if speed > corner then speed, limit = (slick or u.s < -25 or u.s > 2 or outer and not strike) and corner or min(speed, corner * (1.1 + 0.08 * fury), max(corner, suspect.speed + 1 + (least and 0.7 * least or 1.5 * fury))), slick and 'a slippery bend' or 'the bend' end

  local passing = kind == 'pit' or kind == 'prong' or (kind == 'front' and not u.through)
  local function keepBehind(s, l, length, width, otherSpeed, margin, name)
    local gap = s - u.s - (length + u.length) * 0.5
    if s > u.s and gap > -2 and abs(l - u.l) < (width + u.width) * 0.5 + (passing and 0 or 0.2) and gap < 50 then
      local wanted = (push and 0.3 or 1.5) + (margin or 0)
      local most = otherSpeed + max(-7, min((gap - wanted) * 0.9, sqrt(min(6, 10 * worst) * max(0, gap - wanted))))
      if most < speed then speed, limit = most, name end
    end
  end
  if stopAt then
    local most = sqrt(2 * 5.5 * (u.grip or env.grip or 1) * max(0, stopAt))
    if most < speed then speed, limit = most, 'the junction ahead' end
  end
  if not (push and (play == 'press' or play == 'pin' or kind == 'ram' or strike or attack or slow)) or u.s < -halfLen - 8 and not attack then
    keepBehind(0, 0, suspect.length, suspect.width, suspect.speed, 0, 'the suspect ahead')
  end
  for _, other in ipairs(units) do
    if other ~= u and not (trap and posted(other)) and not ((other.stillFor or 0) > 2.5 and (other.trapped or suspect.speed > 3)) then -- a car that is not going anywhere is driven round, not queued behind
      local soon = other == around and other.lame and other.speed + 6 or min(other.speed, max(0, other.speed - 4, (other.wantSpeed or other.speed) + 2)) -- it may be about to brake
      local close = u.overtakes and u.overtakes.slow == other -- it is about to go past this one: no need for the full distance
      local inLine = lined and other.s < trap.s + 9 -- one after the other through the gap, whoever is further on goes first
      keepBehind(other.s, inLine and u.l or other.l, other.length, other.width, other == around and max(3, soon) or soon, suspect.speed > 4 and not close and not (part and boxin.part(self.boxIn, other)) and u.speed * (inLine and QUEUE or 0.2) * officer.gap + (other.strike and 4 or 0) or 0, other.name .. ' ahead')
    end
  end

  -- A dip of a moment, in a bend or because a teammate moves over, is no reason to touch the brakes. A real one comes through in a fifth of a second
  if limit and limit ~= 'the junction ahead' and u.s < 0 and u.s > -70 and u.calm and suspect.speed > 8 then speed = max(speed, min(u.calm, u.speed + 0.5) - 25 * dt) end
  u.calm = speed

  local before = speed
  u.offFor = u.offRoad and (u.offFor or 0) + dt or 0
  if u.offRoad and not shoulder and u.offFor > 0.8 then -- grass and ditches: no racing. But where the suspect has just driven it is known how fast that goes
    local rough = (u.offroader and 17 or 13) + 4 * fury
    local there = u.s < 0 and abs(atL) < 3 and tracker:offRoadAt(u.s) and tracker:drove(u.s)
    if there then rough = max(rough, min(33, there * (0.97 + 0.05 * fury) + 1)) end
    if env.offRoad then rough = max(rough, 14, min(u.offroader and 30 or 25, suspect.speed + 4)) end
    speed = min(speed, max(rough, u.speed - 2.5)) -- standing on the brakes on grass only turns it round
  end
  if speed < before then before, limit = speed, 'rough ground' end
  if off > 2.5 and u.s > -25 and not strike then speed = min(speed, max(5, suspect.speed)) end -- a PIT is meant to cross its line, and needs the push
  if speed < before then before, limit = speed, 'getting back on line' end
  if squeezed then speed = min(speed, squeezed) end
  if speed < before then before, limit = speed, 'other traffic' end
  if brake then speed = min(speed, brake) end
  if speed < before then before, limit = speed, 'braking the suspect' end
  if trapTop and trapTop < speed then speed, push, limit = trapTop, false, trap.kind == 'strip' and 'the spikes ahead' or 'the roadblock ahead' end
  if speed < 0 and not (brake and brake < 0) then speed = 0 end

  look = look or aimAhead(u.speed)
  if lost then look = max(look, min(30, abs(u.l - goalL) * 0.8)) end
  local nose = u.s + u.length * 0.5
  local function bend(...) if straight then return hazards.straight(trap, ...) end return ... end
  local function line(d) return bend(tracker:pointAt(nose + d, u.lineL + (onLine > 0 and onLine * tracker:race(nose + d) or 0))) end
  u.aimX, u.aimY, u.aimZ = line(look)
  wayAhead(u, line, max(4, look * 0.6), u.speed)

  u.wantSpeed, u.push, u.text, u.kind, u.limit, u.following, u.lost = speed, push, text, kind == 'ram' and 'push' or kind, limit, following, lost
  u.goalS, u.goalL = goalS, goalL
end

-- The civilians near the chase, seen along the suspect's way: once per frame for all police cars
local AHEAD_OF_IT = 4.2 -- s: so early its line moves over for somebody
function Team:readTraffic(tracker, units)
  local list, n = self.traffic or {}, 0
  self.traffic = list
  for _, c in ipairs(self.civilians or {}) do
    local near
    for _, u in ipairs(units) do if not u.out and (c.x - u.x) ^ 2 + (c.y - u.y) ^ 2 < 200 * 200 then near = true break end end
    if near then
      local s, l = tracker:project(c.x, c.y, c.dx, c.dy)
      if s and abs(l) < 8 then
        local x, y, _, dx, dy = tracker:pointAt(s, l)
        if x and (x - c.x) ^ 2 + (y - c.y) ^ 2 < 16 then
          n = n + 1
          local t = list[n] or {}
          list[n] = t
          t.s, t.l, t.v, t.wide, t.long = s, l, c.speed * (dx * c.dx + dy * c.dy), c.width or 1.9, c.length or 4.6
        end
      end
    end
  end
  for i = #list, n + 1, -1 do list[i] = nil end
end

-- Where its line has to be to get past the civilian it meets first, and in how many s that is. nil = it is past them already
function Team:pastTraffic(tracker, u, goalL, onLine, env)
  local first, soon
  for _, c in ipairs(self.traffic or {}) do
    local ds, closing = c.s - u.s, u.speed - c.v
    local long = (c.long + u.length) * 0.5
    local t = ds < long and 0 or (ds - long) / max(1, closing)
    if ds > -long - 1 and (closing > 1.5 or ds < long) and t < AHEAD_OF_IT and (not soon or t < soon) then
      local bow = onLine > 0 and onLine * tracker:race(c.s) or 0
      if abs(c.l - goalL - bow) < (c.wide + u.width) * 0.5 + 1 then first, soon = c, t end
    end
  end
  if not first then return end
  local clear = (first.wide + u.width) * 0.5 + 1 + 0.5 * clamp((u.speed - 20) / 15, 0, 1) -- m between the middles: more air when it is fast
  local bow = onLine > 0 and onLine * tracker:race(first.s) or 0
  local left, right = first.l - clear, first.l + clear
  -- the side where the suspect got past, unless it is beside this car already; off the road costs a lot
  local function cost(l)
    local out = max(0, u.width * 0.5 - env.roomLeft - l, l - env.roomRight + u.width * 0.5)
    return abs(l) + 0.6 * abs(l - u.l) + 3 * out + (soon < 0.3 and (l - first.l) * (u.l - first.l) < 0 and 50 or 0)
  end
  local l = cost(left) <= cost(right) and left or right
  for _, c in ipairs(self.traffic) do -- somebody on the other side as well: right between the two
    if c ~= first and abs(c.s - first.s) < 35 and (c.l - l) * (first.l - l) < 0 and abs(c.l - l) < clear then l = (c.l + first.l) * 0.5 end
  end
  return l - bow, soon
end

-- Is there nothing on the road ahead that comes the other way or stands in it? Then both lanes are free for this car.
function Team:clearRoad(tracker, u, units, suspect)
  local far = 25 + u.speed * 3
  local function blocks(o, still)
    local rx, ry = o.x - u.x, o.y - u.y
    local d2 = rx * rx + ry * ry
    if d2 > far * far * 4 then return false end
    local speed = still and 0 or o.speed or 0
    local toward = o.dx and speed > 3 and (o.dx * rx + o.dy * ry) < -0.3 * sqrt(d2) -- heading this way
    if d2 > far * far and not toward or speed >= 3 and not toward then return false end
    local s, l = tracker:project(o.x, o.y)
    return s > u.s - 3 and s < u.s + (toward and far * 2 or far) and abs(l) < 9
  end
  for _, o in ipairs(units) do if o ~= u and blocks(o) then return false end end
  for _, w in ipairs(self.wrecks or {}) do if w.x and blocks(w, true) then return false end end
  for _, c in ipairs(self.traffic or {}) do -- people who just drive here: both lanes are theirs as well
    local ds = c.s - u.s
    if ds > -8 and ds < 30 + max(0, u.speed - c.v) * 4.5 then return false end
  end
  return not blocks(suspect)
end

-- It stops where it is and keeps an eye on the suspect
function Team:stay(u, text)
  u.push, u.kind, u.goalS, u.goalL, u.lineL, u.limit, u.following, u.lost, u.path = false, 'cover', nil, 0, u.l, nil, nil, nil, nil
  u.errS, u.errL, u.err, u.holding, u.text = 0, 0, 0, true, text
  u.aimX, u.aimY, u.aimZ, u.wantSpeed = u.x + u.dx * 10, u.y + u.dy * 10, u.z, 0
end

-- The suspect stands still: drive up to it, stop a step away from it and stay there. No contact, that only pushes it free.
function Team:cover(tracker, u, units, suspect, env, kind, dt)
  local halfLen, halfWid = (u.length + suspect.length) * 0.5, (u.width + suspect.width) * 0.5
  local gap = self.fury > 0 and 0.5 or 1.5 -- m: hemmed in, but not shoved, that only sets it free
  local goalS, goalL = -halfLen - gap, 0
  u.path = nil
  local where = 'the back'
  if kind == 'front' then goalS, where = halfLen + gap, 'the front'
  elseif kind == 'side' then goalS, goalL, where = 0, u.side * (halfWid + min(gap, 1.2)), 'the ' .. sideWord(u.side) .. ' side'
  elseif kind == 'cover' then -- one behind the other. Who is close enough already stays there: turning round or backing up only makes a jam
    goalS, where = min(-halfLen - (self.fury > 0 and 6 or 9), u.slotS or 0), 'the road behind'
    if not u.offRoad and abs(u.s) < max(35, -goalS) and abs(u.s) > halfLen + 4 and abs(u.l) < 12 then return self:stay(u, u.s > 0 and 'Covering the road ahead' or 'Covering the road behind') end
  end
  local x, y, z = tracker:pointAt(goalS, goalL)
  local rx, ry = x - u.x, y - u.y
  local dist, toSuspect = sqrt(rx * rx + ry * ry), sqrt((suspect.x - u.x) ^ 2 + (suspect.y - u.y) ^ 2)
  u.push, u.kind, u.goalS, u.goalL, u.lineL, u.limit, u.following, u.lost = false, kind == 'ram' and 'push' or kind, goalS, goalL, u.l, nil, nil, nil
  u.errS, u.errL, u.err = goalS - u.s, goalL - u.l, dist

  u.nearFor = toSuspect < 14 and (u.nearFor or 0) + dt or 0
  if dist < gap or u.nearFor > 3 or toSuspect < (self.fury > 0 and 6.5 or 9) and u.nearFor > 0.8 then u.holding = true end -- close enough, no shuffling about
  if u.holding then
    -- say where it really is, not where it was meant to be
    where = u.s > halfLen - 1 and 'the front' or u.s < 1 - halfLen and 'the back' or 'the ' .. sideWord(u.l) .. ' side'
    u.text, u.goalS, u.err = 'Covering ' .. where, nil, 0
    u.aimX, u.aimY, u.aimZ, u.wantSpeed = u.x + u.dx * 10, u.y + u.dy * 10, u.z, 0
    return
  end
  u.text = 'Moving in on ' .. where
  local grip = u.grip or env.grip or 0.8
  local speed = min(16, sqrt(3 * grip * max(0, dist - 1)) + 0.8)
  if toSuspect < 12 then speed = min(speed, 3) end
  if toSuspect > 35 and abs(u.l) < 20 then -- still some way off: along the way the suspect came, or back along the road
    local ahead = u.s < 0 and 1 or -1
    local look = clamp(u.speed * 0.9, 9, 22)
    local side = u.offRoad and not env.offRoad and 0 or clamp(u.l, -2, 2)
    x, y, z = tracker:pointAt(u.s + ahead * look, side)
    wayAhead(u, function(d) return tracker:pointAt(u.s + ahead * (d + u.length * 0.5), side) end, look * 0.6, u.speed)
    speed = ahead > 0 and min((tracker:cornerSpeed(u.s, u.speed, grip, env.gripAt)), sqrt(2 * 4 * grip * max(0, toSuspect - 12)) + 4) or 14
  end
  if u.offRoad then speed = min(speed, 11) end
  local trap = hazards.next(self.traps, u.s, u.length, u.seat)
  if trap and u.s < 0 then
    local l, top = hazards.approach(trap, u.s, u.l, u.speed, u.length, u.width, grip)
    if l then -- not over the strip that is still lying behind it
      local look = clamp(u.speed * 0.9, 9, 22)
      x, y, z = tracker:pointAt(u.s + look, l)
      wayAhead(u, function(d) return tracker:pointAt(u.s + d + u.length * 0.5, l) end, look * 0.6, u.speed)
    end
    speed = min(speed, top)
  end
  if u.ahead and u.s < 48 and u.s > halfLen and kind == 'front' then -- in front of it and facing away: back up, that is quicker than turning
    x, y, z = tracker:pointAt(goalS, clamp(u.l, -1.5, 1.5))
    u.path = nil
    speed = -min(6, sqrt(3 * grip * max(0, dist - 1)) + 0.8)
    u.text = 'Backing up to it'
    for _, other in ipairs(units) do
      if other ~= u and other.s < u.s and other.s > 0 and u.s - other.s < (u.length + other.length) * 0.5 + 3 and abs(other.l - u.l) < 2.2 then speed, u.holding = 0, true end
    end
  end
  for _, other in ipairs(units) do -- leave room for the one in front
    if other ~= u then
      local ox, oy = other.x - u.x, other.y - u.y
      local along, aside = ox * u.dx + oy * u.dy, abs(ox * u.dy - oy * u.dx)
      if along > 0 and along < 40 and aside < 2.2 and (other.stillFor or 0) < 2.5 then speed = min(speed, other.speed + sqrt(4 * grip * max(0, along - 7))) end
      if along > 0 and along < 8 and aside < 2.2 and toSuspect < 22 then u.nearFor = u.nearFor + dt; speed = 0 if u.nearFor > 3 then u.holding = true end end
    end
  end
  u.aimX, u.aimY, u.aimZ, u.wantSpeed = x, y, z, speed
end

---------------------------------------------------------------------------------------------------
-- The squeeze: two cars against a suspect who keeps closing the door
---------------------------------------------------------------------------------------------------

function Team:squeeze(pack, suspect, env, dt)
  local trick = self.trick
  local halfLen = suspect.length * 0.5 + 2.5
  if trick then
    trick.time = trick.time + dt
    local here = 0
    for _, u in ipairs(pack) do if u == trick.left or u == trick.right then here = here + 1 end end
    local through = trick.left.s > halfLen + 1 and trick.left or trick.right.s > halfLen + 1 and trick.right
    if through then
      local other = through == trick.left and trick.right or trick.left
      through.slot, through.through, other.slot = 'front', true, 'rear'
      self.trick, self.escort, self.trickAt, self.tricksWon = nil, 0, self.time + 8, self.tricksWon + 1
      self:say(through.name .. ' is past, ' .. other.name .. ' behind it', 'passed', through)
      self.assignedPlay = nil
    elseif here < 2 or trick.time > 14 or self.play ~= 'box' or env.offRoad or suspect.speed < 6 or self.trapAt or min(trick.left.s, trick.right.s) < -45 then
      self.trick, self.trickAt, self.assignedPlay = nil, self.time + 6, nil
      if trick.time > 14 then self.wantAhead = true end
    end
    return
  end
  if self.level < M.FIRM or self.play ~= 'box' or self.escort < 5 or self.time < self.trickAt or env.offRoad or suspect.speed < 8 or self.trapAt or (self.bend or 0) > 1.1 then
    if self.escort > 25 then self.wantAhead = true elseif self.escort <= 0 then self.wantAhead = false end
    return
  end
  if room(env, -1) + room(env, 1) < suspect.width + 2.2 then -- there is no second lane: only somebody in front can help
    self.wantAhead = true
    return
  end
  local a, b
  for _, u in ipairs(pack) do
    if u.s < 0 and u.s > -40 and u.facing > 0.5 then
      if not a or u.s > a.s then a, b = u, a elseif not b or u.s > b.s then b = u end
    end
  end
  if not b then return end
  if a.l > b.l then a, b = b, a end
  self.trick = {left = a, right = b, time = 0}
  self.tricks = self.tricks + 1
  self:sayOnce(a.name .. ' take the left, ' .. b.name .. ' take the right', 'squeeze', self:leader())
end

---------------------------------------------------------------------------------------------------
-- Striking: whoever is behind or beside it with room for it attacks at once, then falls back while the next one comes
---------------------------------------------------------------------------------------------------

-- u.strike = {unit, kind, side, phase, time, ready}
--   kind   pit    nose beside its rear wheel, then turn into it
--          ram    straight into its tail, off the middle so that it turns
--          swipe  from beside it into its door, towards the edge of the road
--          head   it comes towards us and is slow: nose to nose instead of turning round
--   phase  line up  closing in   strike  contact   after  falling back, did it work?

local HEAT_FURY = {0.5, 0.6, 0.85, 1.05, 1.25}

-- One number for how hard they go at it: 0 = not at all, 1.5 = no limits. More with the heat and the longer it lasts.
-- env.heat = heat 1 to 5 (heat.tier), env.fury = factor from the difficulty setting (both optional)
function Team:setFury(env, dt)
  if self.level < M.FIRM then self.fury = 0 return end
  if self.fled and not env.lost then self.hunted = self.hunted + dt end
  local base = self.level == M.FIRM and 0.5 or max(0.8, HEAT_FURY[env.heat or 4] or 1)
  self.fury = clamp((base + min(0.3, self.hunted / 600)) * (env.fury or 1), 0, 1.5)
end

function Team:endStrike(u, wait)
  if u.strike and self.pit == u.strike then self.pit = nil end
  u.strike, u.strikeAgain = nil, self.time + wait
end

-- Where the attacker has to be: s, l, extra speed, push, metres to look ahead, least closing speed, words
function Team:strikeGoal(u, a, suspect, halfLen, halfWid)
  local fury, over = self.fury, u.s + halfLen
  if a.phase == 'after' then
    return -halfLen - 2.5 + 1.5 * fury, 0, 0.5 * fury, false, nil, nil, fury > 0.3 and 'Getting ready for the next hit' or 'Backing off'
  elseif a.kind == 'swipe' then
    return u.s + 1, a.side * 0.2, 0.5, true, 8, nil, 'Pushing you off to the ' .. (a.side < 0 and 'right' or 'left')
  elseif a.kind == 'ram' then
    return -halfLen + 1.5, a.side * 0.5, 0, true, nil, a.phase == 'strike' and 2 + 2 * fury or 4 + 4 * fury, a.phase == 'strike' and 'Ramming you' or 'Coming in to ram you'
  elseif a.phase == 'strike' then
    local slowly = clamp((22 - suspect.speed) / 10, 0, 1) -- the slower it is, the harder its tyres are to push away
    return -halfLen + 3.2, -a.side * (1.6 + 0.8 * slowly), 1.5 + 1.5 * slowly, true, 7 - 1.5 * slowly, 2.5 + 2 * fury + 1.5 * slowly, 'PIT!'
  end
  return -halfLen + 1.8, a.side * (halfWid + (over < 0 and 0.5 or 0.2)), 0, true, nil, over < -5 and 4 + 3 * fury or 2.5 + 2 * fury, 'Lining up a PIT on your ' .. (a.side < 0 and 'left' or 'right')
end

-- Straight at the nose of a suspect that is slow and points at us, and stay there
function Team:headOn(u, units, suspect)
  local rx, ry = suspect.x - u.x, suspect.y - u.y
  local dist = sqrt(rx * rx + ry * ry)
  local t = min(1.2, dist / max(4, u.speed + suspect.speed)) * 0.7
  u.aimX, u.aimY, u.aimZ = suspect.x + suspect.dx * (1 + suspect.speed * t), suspect.y + suspect.dy * (1 + suspect.speed * t), u.z
  local room = dist - (u.length + suspect.length) * 0.5
  local speed = min(4 + 4 * self.fury, 2.5 + sqrt(6 * max(0, room)))
  for _, other in ipairs(units) do
    local ox, oy = other.x - u.x, other.y - u.y
    local along = ox * u.dx + oy * u.dy
    if other ~= u and along > 0 and along < dist and abs(ox * u.dy - oy * u.dx) < 2.3 then speed = min(speed, other.speed + max(0, along - 6) * 0.7) end
  end
  u.wantSpeed, u.push, u.text, u.kind = speed, true, 'Nose to nose', 'push'
  u.path, u.limit, u.following, u.lost, u.goalS, u.goalL, u.lineL = nil, nil, nil, nil, nil, nil, nil
  u.errS, u.errL, u.err = 0, 0, dist
end

local OWN = {ram = true, intercept = true, free = true, post = true, gate = true, side = true, lead = true, search = true, around = true, rolling = true}

-- It turns round in the road: one of them goes for its flank, see turnram.lua. Without contact (heat 1 and 2) that one stands in its way
function Team:turnRound(units, suspect, env, dt)
  local w, f = self.about, self.flank
  local on = turnram.watch(w, suspect, dt)
  if f then
    local u = f.unit
    if u.solo and u.solo.job ~= 'free' then self:endSolo(u) end
    f.time = f.time + dt
    f.after = f.hit and (f.after or 0) + dt or nil
    if u.out or u.trapped or env.lost or self.caught or f.time > 6 or (f.after or 0) > 0.6 or not on and not f.hit then
      self.flank, w.again = nil, w.time + turnram.PAUSE * (f.hit and 1 or 0.4)
      u.strikeAgain = self.time + 1
    end
    return
  end
  if not on or env.lost or (env.unseen or 0) > 0.5 or self.caught or not self.fled or self.trapAt then return end
  local block = self.fury <= 0
  local u = turnram.pick(w, suspect, units, not block and self.fury <= 0.7)
  if not u or u.solo and OWN[u.solo.job] then return end
  if u.solo then self:endSolo(u) end
  if u.strike then self:endStrike(u, 0) end
  self.flank = {unit = u, time = 0, block = block}
  w.tries, self.strikes = w.tries + 1, self.strikes + (block and 0 or 1)
  self:sayOnce(block and u.name .. ' stops it from turning back' or 'Suspect turns back. ' .. u.name .. ' goes in', 'turns_back', u)
end

function Team:goForFlank(u, f, suspect)
  local x, y, speed, gap = turnram.aim(u, suspect, self.fury, f.block)
  if not f.block and gap < 0.4 then f.hit = true end
  u.aimX, u.aimY, u.aimZ = x, y, suspect.z or u.z
  u.wantSpeed, u.push, u.text, u.kind = speed, not f.block, f.block and 'Standing in your way' or 'Ramming you while you turn', f.block and 'front' or 'push'
  u.path, u.limit, u.following, u.lost, u.goalS, u.goalL, u.lineL, u.holding = nil, nil, nil, nil, nil, nil, nil, nil
  u.errS, u.errL, u.err = 0, 0, gap
end

function Team:strikeRound(pack, units, suspect, env, dt)
  local fury = self.fury
  local boxing = self.boxIn and self.boxIn.front and not self.boxIn.done -- they agreed on something else: nobody spoils it
  local go = fury > 0 and not boxing and not (self.sideAt and self.time - self.sideAt < 0.3) and not self.trapAt and not env.lost and not self.caught and suspect.speed > 5 and self.play ~= 'rolling'
  local tail, door = nil, nil -- who is at work there: one at its tail, one at its side
  for _, u in ipairs(units) do
    local a = u.strike
    if a then
      local halfLen, halfWid = (u.length + suspect.length) * 0.5, (u.width + suspect.width) * 0.5
      local over = u.s + halfLen -- metres its nose is past the tail of the suspect
      a.time = a.time + dt
      if a.kind == 'head' then
        if not go or u.solo or u.trapped or a.time > 5 or u.s < 0 or u.s > 35 or suspect.speed > 17 then self:endStrike(u, 0.3) end
      elseif not go or u.solo or u.trapped or u.facing < 0.3 or over < -12 - 9 * fury or abs(u.l) > 9 then self:endStrike(u, 1)
      elseif a.phase == 'line up' then
        local hit = a.kind == 'swipe' or over > -0.3 and abs(u.l) < halfWid - 0.3
        if hit and a.kind == 'pit' then a.kind = 'ram' end -- it moved over in front of us: then like this
        hit = hit or a.kind == 'pit' and over > 0.8 and abs(u.l) < halfWid + 1 and u.l * a.side > 0
        if hit then
          a.phase, a.time, a.speed = 'strike', 0, suspect.speed
          u.tailUntil = self.time + 12 -- it is there: it does not let go again
          self.struck[#self.struck + 1] = {time = self.time, unit = u}
        elseif a.time > 6 then self:endStrike(u, 0.5) end
      elseif a.phase == 'strike' then
        local long = a.kind == 'ram' and 0.7 or 1.4 + 0.6 * clamp((22 - suspect.speed) / 10, 0, 1)
        if a.time > long or a.kind == 'pit' and u.l * a.side < -0.4 or suspect.slide > 0.6 then a.phase, a.time = 'after', 0 end
      elseif suspect.slide > 0.45 or suspect.speed < a.speed * 0.6 then
        if a.kind == 'pit' then
          self.hits, self.pitFails = self.hits + 1, 0
          self:sayOnce('PIT worked, close in', 'pit_worked', u)
        end
        self:endStrike(u, 1)
      elseif a.time > 1.4 - 0.9 * fury then
        if a.kind == 'pit' then
          self.pitFails = self.pitFails + 1
          self:sayOnce('PIT did not work', 'pit_failed', u)
        end
        self:endStrike(u, max(0.3, 2 - 1.7 * fury))
      end
      a = u.strike
      if a and a.phase ~= 'after' and a.kind ~= 'head' then if a.kind == 'swipe' then door = u else tail = u end end
    end
  end
  self.strikeIn = self.strikeIn - dt
  if not go or self.trapSoon then return end
  if suspect.speed < 14 then
    local heads = 0
    for _, u in ipairs(units) do if u.strike and u.strike.kind == 'head' then heads = heads + 1 end end
    for _, u in ipairs(pack) do
      if heads < 2 and not self.flank and not u.strike and not u.trapped and u.facing < -0.4 and u.s > suspect.length and u.s < 30 and abs(u.l) < 5 and (u.contact or fury > 0.7) then
        u.strike = {unit = u, kind = 'head', side = 1, phase = 'strike', time = 0, ready = 0, speed = suspect.speed}
        heads, self.strikes = heads + 1, self.strikes + 1
      end
    end
  end
  if self.strikeIn > 0 or self.trick or self.crashed and self.time - self.crashed < 1.5 then return end

  local best, bestKind, bestSide, bestValue
  for _, u in ipairs(pack) do
    if not u.strike and not (self.flank and self.flank.unit == u) and (self.slow or roles.strikes(u)) and self.time > (u.strikeAgain or 0) and (u.contact or fury > 0.7) and u.facing > 0.6 and not u.trapped and (not u.offRoad or env.offRoad) then
      local halfLen, halfWid = (u.length + suspect.length) * 0.5, (u.width + suspect.width) * 0.5
      local over, aside = u.s + halfLen, abs(u.l) - halfWid
      local kind, side, value
      if over > 0.8 and u.s < halfLen - 1 then -- beside it already
        if aside < 2.2 and aside > -0.4 then
          side = sign(u.l)
          if u.s < -1 and self.style.pit and suspect.speed > 7 then kind = 'pit' elseif u.slot ~= 'front' or u.s < 0 then kind = 'swipe' end
          value = 20
        end
      elseif over <= 0.8 and over > -8 - 9 * fury and abs(u.l) < 6 and not tail then
        kind, side = self:strikeKind(u, suspect, env)
        value = over
        if kind then for _, other in ipairs(pack) do -- somebody in between
          if other ~= u and other.s > u.s and other.s < 0 and abs(other.l - (kind == 'pit' and side * halfWid or 0)) < 1.9 then kind = nil break end
        end end
      end
      if kind and (kind == 'swipe' and door or kind ~= 'swipe' and tail) then kind = nil end
      if kind and (not best or value > bestValue) then best, bestKind, bestSide, bestValue = u, kind, side, value end
    end
  end
  if not best then return end
  best.strike = {unit = best, kind = bestKind, side = bestSide, phase = 'line up', time = 0, ready = 0}
  best.lineL = nil
  self.strikes, self.strikeIn, self.lastSide = self.strikes + 1, max(0.2, 1.5 - fury), bestSide
  if bestKind == 'pit' then self.pit = best.strike end
  if self.time - (self.saidStrike or -99) > 9 then -- the radio does not need every single one
    self.saidStrike = self.time
    if bestKind == 'pit' then self:sayOnce('Set up a PIT', 'pit', self:leader())
    elseif bestKind == 'ram' then self:sayOnce('Push it from behind', 'ram', self:leader())
    else self:sayOnce(best.name .. ' pushes it off the road', 'strike', best) end
  end
  -- several cars one after the other
  while self.struck[1] and self.time - self.struck[1].time > 14 do table.remove(self.struck, 1) end
  if #self.struck >= 3 and self.time - (self.saidWave or -99) > 30 then
    for _, hit in ipairs(self.struck) do
      if hit.unit ~= self.struck[1].unit then
        self.saidWave = self.time
        self:say('One after the other, do not let up', 'wave', self:leader())
        break
      end
    end
  end
end

-- from now on these three only do that
function Team:boxStart(plan)
  for _, u in ipairs({plan.beside, plan.rear, plan.front}) do
    if u.strike then self:endStrike(u, 0) end
    u.tailUntil, u.lineL = 0, nil
  end
end

-- The box they agree on: every now and then, when there are enough cars and the road is straight and wide enough. See boxin.lua
function Team:boxRound(tracker, units, suspect, env, dt)
  local plan = self.boxIn
  local left, right = room(env, -1), room(env, 1)
  if plan then
    local was, front = plan.phase, plan.front
    if self.trapAt or env.lost or self.caught or self.plan or env.offRoad and plan.phase ~= 'hold' then plan.done, plan.why = true, 'Something else comes first'
    else boxin.update(plan, units, suspect, left, right, self.drift, self.fury, dt) end
    if plan.front and plan.front ~= front then
      self:boxStart(plan)
      self:say(plan.front.name .. ' takes the front, get into place', 'box', self:leader())
    end
    if plan.front and plan.front.solo and plan.front.s < 110 then self:endSolo(plan.front) plan.front.soloAgain = self.time + 15 end
    if plan.phase == 'hold' and was ~= 'hold' then
      self.boxesShut = (self.boxesShut or 0) + 1
      self:say('Box closed, slow it down', 'box_closed', plan.front)
    end
    if plan.done then
      self.boxIn, self.boxAgain = nil, self.time + (plan.won and 20 or was == 'hold' and 14 or 22) + 14 * self.random()
      self.boxWhy, self.boxRest = plan.why, self.time + 12
      self.boxEnds = self.boxEnds or {} -- for the recording: how each one ended
      self.boxEnds[#self.boxEnds + 1] = string.format('%.0f s: %s (%s)', self.time, plan.why, was)
      if was == 'hold' and not plan.won then self:say('Suspect is out of the box', 'box_broken', self:nearestUnit()) end
      if plan.won and self.play ~= 'pin' then self:setPlay('pin') end
    elseif plan.call then self.wantAhead = true end
    return
  end
  self.boxAgain = self.boxAgain or self.time + 12 + 10 * self.random()
  if self.fury <= 0 or self.time < self.boxAgain and not (self.time > (self.boxRest or 6) and boxin.chance(units, suspect)) or self.trapAt or self.trapSoon or env.lost or self.caught or self.plan or self.trick or env.offRoad or not self.fled then return end
  self.boxAgain, self.boxRest = max(self.boxAgain, self.time + 1.5), self.time + 1
  if tracker:bend(0, 40 + suspect.speed * 2) > 0.6 then return end
  plan = boxin.plan(units, suspect, left, right)
  if not plan then return end
  self.boxIn, self.boxes = plan, (self.boxes or 0) + 1
  if plan.front then self:boxStart(plan) end
  if plan.front then self:say(string.format('%s takes the front, %s the %s side, %s stays behind it', plan.front.name, plan.beside.name, plan.side < 0 and 'left' or 'right', plan.rear.name), 'box', self:leader())
  else self:say('We box it in. Dispatch, get somebody in front of it', 'box', self:leader()) end
end

-- PIT or ram for a car that comes from behind, and on which side
function Team:strikeKind(u, suspect, env)
  local _, wPit, wRam = self:odds(suspect)
  if self.slow and not self.nosed then -- from behind that only helps it along, as long as nobody is in front
    if suspect.speed < 7 or wPit <= 0 then return end
    wRam = 0
  end
  local need = suspect.width * 0.5 + u.width - 0.3
  local left, right = room(env, -1) > need, room(env, 1) > need
  if u.noBar then -- nothing in front to ram with
    if wPit <= 0 then return end
    wRam = 0
  end
  if wPit > 0 and (left or right) and self.random() * (wPit + wRam) < wPit then
    local side = left and right and (self.inner or abs(u.l) > 1.2 and sign(u.l) or -self.lastSide) or left and -1 or 1 -- in a bend from the inside: there is no barrier
    return 'pit', side
  end
  if wRam <= 0 then return end
  return 'ram', abs(u.l) > 0.3 and sign(u.l) or -self.lastSide
end

---------------------------------------------------------------------------------------------------
-- Solo jobs: other ways round, and standing in the way
---------------------------------------------------------------------------------------------------

function Team:endSolo(u)
  if u.solo then
    if u.solo.job ~= 'road' then u.soloAgain = self.time + (u.solo.loop and 2 or 6) end -- do something else first
    u.solo, u.slot, u.lineL, u.options = nil, nil, nil, nil
  end
end

-- a unit stands across the road at (x, y); the suspect is expected to come along (dx, dy)
local function newBlock(x, y, z, dx, dy, aside)
  return {job = 'block', x = x + dy * aside, y = y - dx * aside, z = z, dx = dx, dy = dy, time = 0, side = aside < 0 and -1 or 1}
end

-- jobs that end by themselves, with their own rules

-- Which cars are looking for a suspect nobody can see, and where. hideouts: places, best first
function Team:searchParty(units, env)
  local taken = {}
  for _, u in ipairs(units) do
    if u.solo and u.solo.job == 'search' then
      taken[u.solo.node or false] = true
      if not env.lost then self:endSolo(u) u.soloAgain = 0 end
    end
  end
  if not env.lost then return end
  self.looked = self.looked or {}
  for _, u in ipairs(units) do
    local solo = u.solo
    if (not solo or solo.job ~= 'search' and solo.job ~= 'post' and solo.job ~= 'gate' and solo.job ~= 'free' or solo.job == 'search' and solo.done) and not (env.patrol and env.patrol:busy()) then
      u.solo = {job = 'search', time = 0, till = self.time + 0.5}
      if env.patrol then env.patrol:send(u, units) end -- its next round through the area, see search.lua
      local pick, second
      for _, h in ipairs(env.hideouts or {}) do
        if not taken[h.node] and not self.looked[h.node] then
          second = second or h
          local p, apart = env.net and env.net.positions[h.node], true
          for node in pairs(taken) do -- not the same corner as somebody else
            local q = p and node and env.net.positions[node]
            if q and (p.x - q.x) ^ 2 + (p.y - q.y) ^ 2 < 120 * 120 then apart = false end
          end
          if apart then pick = h break end
        end
      end
      pick = pick or second
      if pick then
        self.looked[pick.node] = true
        local line = env.net and env.net:to(u, pick.node) -- one road search per car is plenty for one frame
        if line then
          taken[pick.node] = true
          u.solo.line, u.solo.node = line, pick.node
        end
      else self.looked = {} end -- been everywhere: start again
      if not u.solo.line and env.net then u.solo.line = env.net:turnPlace(u, 1700, (u.length + 6) * 0.5) end -- nothing for this one: on to the next junction, not standing about
      u.slot, u.lineL = nil, nil
    end
  end
end

-- How many cars may still leave the pack: somebody always stays on the suspect's tail.
local function spare(units)
  local n = 0
  for _, u in ipairs(units) do if not u.solo and not u.ahead then n = n + 1 end end
  return n - 1
end

-- Will the suspect come past this car, which is waiting ahead of it? nil = nobody can tell yet
local function comesBy(tracker, u, suspect, env)
  if u.ahead then return true end
  local rx, ry = u.x - suspect.x, u.y - suspect.y
  local away = sqrt(rx * rx + ry * ry)
  if away > 60 and rx * tracker.dx + ry * tracker.dy < -0.3 * away then return false end
  if away < 60 and not u.ahead then return false end
  local road = env.road
  if not road or not env.net then return end
  local pos, x, y, d = env.net.positions, suspect.x, suspect.y, 0
  for _, node in ipairs(road.ahead) do
    local p = pos[node]
    local ex, ey = p.x - x, p.y - y
    local len = sqrt(ex * ex + ey * ey)
    if len > 0.1 then
      local t = clamp(((u.x - x) * ex + (u.y - y) * ey) / len, 0, len)
      if (u.x - x - ex / len * t) ^ 2 + (u.y - y - ey / len * t) ^ 2 < 15 * 15 then return true end
    end
    x, y, d = p.x, p.y, d + len
  end
  if away < d * 0.8 then return false end -- the road ahead is known that far, and this car is not on it
end

function Team:soloJobs(tracker, units, suspect, env, dt) -- who leaves the pack for a job of its own
  local blocking = 0
  for _, u in ipairs(units) do
    if u.solo and u.solo.job == 'block' then blocking = blocking + 1 end
  end

  for _, u in ipairs(units) do
    if u.dark and not (u.solo and u.solo.job == 'side') then u.dark = nil end -- not hiding in a side road any more: lights on
    if u.trapped and not (u.solo and u.solo.job == 'free') then
      u.solo = {job = 'free', time = 0}
      -- next to a suspect that stands they all stand: nobody calls that stuck
      u.toldStuck = suspect.speed > 4
      if u.toldStuck then self:sayOnce(u.name .. ' is stuck, carry on without me', 'stuck', u) end
    elseif not u.trapped and u.solo and u.solo.job == 'free' then
      self:endSolo(u)
      if u.toldStuck then self:sayOnce(u.name .. ' is back', 'back', u) end
    end
    local solo = u.solo
    if solo and OWN[solo.job] then
      solo.time = solo.time + dt
      local rx, ry = u.x - suspect.x, u.y - suspect.y
      local away = sqrt(rx * rx + ry * ry)
      local coming = rx * tracker.dx + ry * tracker.dy > 0
      solo.lost = coming and 0 or (solo.lost or 0) + dt
      if solo.job == 'lead' then
        local by = comesBy(tracker, u, suspect, env)
        solo.off = by == false and (solo.off or 0) + dt or by and max(0, (solo.off or 0) - 2 * dt) or solo.off or 0
        if u.ahead and u.s < 40 or solo.off > 2 or solo.time > 120 then -- it is here, or it went another way
          self:endSolo(u)
          u.soloAgain = 0
        end
      elseif solo.job == 'intercept' then -- it was waiting at the side of the road and is off now, see roadblock.lua
        local by = comesBy(tracker, u, suspect, env)
        solo.off = by == false and (solo.off or 0) + dt or 0
        local level = away < 60 and u.s < (u.length + suspect.length) * 0.25 -- the suspect is next to it or past it: one of the pack from here on
        if solo.back then level = away < 30 end -- the suspect stopped short of it, so it drives back to it
        if level or solo.back and (suspect.speed > 7 or solo.time > 30) or not solo.back and (solo.off > 1.5 or solo.time > 16 or suspect.speed < 3) then
          self:endSolo(u)
          u.soloAgain = self.time + 3
          if level then u.tailUntil = self.time + 6 end
        end
      elseif solo.job == 'side' and (solo.done or solo.lost > 0.8 or solo.time > 40 or solo.went and self.time - solo.went > 7) then
        self:endSolo(u)
        u.soloAgain = self.time + 3
      elseif solo.job == 'rolling' and not (self.plan and self.plan.slots[u]) then self:endSolo(u) u.soloAgain = self.time + 3
      end
    elseif self.level < M.FIRM then -- calm: no solo tours
      if solo then self:endSolo(u) end
    elseif solo then
      solo.time = solo.time + dt
      local away = sqrt((u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2)
      if solo.job == 'block' then
        -- is it still coming this way?
        local toX, toY = solo.x - suspect.x, solo.y - suspect.y
        local coming = toX * tracker.dx + toY * tracker.dy > 0
        solo.lost = coming and (solo.lost or 0) * 0.9 or (solo.lost or 0) + dt
        if suspect.speed < 2 and away < 40 or solo.lost > (solo.loop and 2.5 or 0.7) or solo.time > 14 then self:endSolo(u) end
      elseif suspect.speed < 2 and away < 25 or solo.time > 40 then self:endSolo(u)
      end
    elseif not solo and tracker.onRoad and suspect.speed > 4 and u.facing < -0.2 and u.s > 15 and u.s < 170 and abs(u.l) < 12 and blocking < 2 and self.time > (u.soloAgain or 0) then
      -- the suspect turned and comes back towards us: no need to turn round first
      if blocking > 0 or self.random() < 0.4 then u.soloAgain = self.time + 5 -- this one lets it go past and turns round behind it
      else
      local s = max(u.s * 0.45, u.s - u.speed ^ 2 / (6 * (u.grip or env.grip or 0.8)) - 4)
      local x, y, z, dx, dy = tracker:pointAt(s, 0)
      u.solo = newBlock(x, y, z, dx, dy, blocking == 0 and 1 or -2.5)
      blocking = blocking + 1
      self.blocks = self.blocks + 1
      self:sayOnce(u.name .. ' blocks the road', 'block', u)
      end
    end
  end

  -- other ways round: look at one unit at a time, the road search is not free
  self.pace = max(suspect.speed, (self.pace or 0) - 1.5 * dt) -- how fast it has been going lately
  self.soloTimer = self.soloTimer - dt
  if not (env.net and env.road) or self.soloTimer > 0 then return end
  self.soloTimer = 0.2
  self.soloNext = self.soloNext % #units + 1
  local u = units[self.soloNext]
  local solo = u.solo
  if solo and (solo.job == 'block' or OWN[solo.job] and solo.job ~= 'around') then return end
  if u.ahead and not solo then return end -- the suspect comes to this one by itself
  local leave = spare(units)
  -- can this car follow the suspect's trail at all?
  local bad, why
  if env.offRoad or u.offRoad or solo and solo.job == 'around' or tracker:offRoadAt(max(u.s, -100)) or tracker:offRoadAt(-20) then
    bad, why = troubles.blocked(self.trouble, tracker, u, u.grip or env.grip or 0.8, self.time)
  end
  if bad then
    if not (solo and solo.job == 'around') or self.time > (solo.again or 0) then
      if not (solo and solo.job == 'around') then self:sayOnce(u.name .. ' can not follow there, ' .. why .. '. Going round', 'around', u) end
      local line, place = env.net:shadow(u, suspect.x, suspect.y, suspect.z or u.z)
      u.solo = {job = 'around', line = line, place = place, why = why, time = solo and solo.time or 0, again = self.time + 3}
      u.slot, u.lineL = nil, nil
    end
    return
  elseif solo and solo.job == 'around' then
    self:endSolo(u)
    u.soloAgain, solo = 0, nil
  end
  if self.level < M.FIRM then return end
  local nearer, cutters, taken = 0, 0, nil
  for _, other in ipairs(units) do
    if other ~= u then
      if abs(other.s) < abs(u.s) and not other.solo then nearer = nearer + 1 end
      if other.solo and (other.solo.job == 'cutoff' or other.solo.job == 'block') then cutters, taken = cutters + 1, taken or other.solo.node end
    end
  end
  local road = env.road
  if nearer == 0 and not (solo and solo.job == 'road') and abs(u.s) < 60 then return self:endSolo(u) end -- somebody has to stay on its tail
  if suspect.speed < 2 and abs(u.s) < 60 then return self:endSolo(u) end
  road.pace = self.pace
  local habit = self.habit
  local other = road.ahead[2] and abs(habit.turn) * (habit.sure or 0) > 0.35 and env.net:turnOff(road.n1, road.ahead, sign(habit.turn)) or nil -- where it usually turns
  local cut, length, lineBack = env.net:plan(u, road, road.ahead, u.grip or env.grip or 0.8, solo and solo.node, road.loop, 320 + min(600, 30 * max(0, self.escort - 5)), other) -- nobody gets past: look at longer ways round too
  local free = u.s < -halfPack(u, suspect) and (u.s < -12 or road.loop) or abs(u.l) > 12
  if cut and not (solo and solo.job == 'cutoff') and abs(u.s) < 150 then
    local _, _, _, dx, dy = cut.line:at(12)
    if dx * u.dx + dy * u.dy < -0.2 then cut = nil end -- it would have to turn round first: stay on its tail
  end
  -- One car tries the other way round, with a big pack a second one somewhere else. All the others stay on the tail: when everybody took the
  -- same short cut they stood in each other's way at one junction, and nobody was left behind the suspect.
  if cut and not (solo and solo.job == 'cutoff') and (cutters >= (#units >= 6 and 2 or 1) or taken and taken == cut.node) then cut = nil end
  if cut and (solo and solo.job == 'cutoff' or leave > 0 and free and self.time > (u.soloAgain or 0) and cut.early > 1.2 and suspect.speed > 6) then
    local new = not (solo and solo.job == 'cutoff')
    if new or solo.node ~= cut.node then
      u.solo = {job = 'cutoff', node = cut.node, line = cut.line, dirX = cut.dirX, dirY = cut.dirY, loop = cut.loop, time = new and 0 or solo.time}
    end
    if new then
      self.cutoffs = self.cutoffs + 1
      self:sayOnce(u.name .. (cut.loop and ' goes round the other way' or ' cuts it off'), cut.loop and 'other_way' or 'cutoff', u)
    end
    return
  end
  if solo and solo.job == 'cutoff' then
    solo.late = (solo.late or 0) + 1 -- one bad look is no reason to give up
    if solo.late < 4 then return end
    self:endSolo(u)
    solo = nil
  end
  -- its own trail is the long way round, or this car is nowhere near the trail
  local wrongWay = u.s < 0 and u.facing < -0.2 or u.s > 0 and u.facing > 0.2 -- the trail starts with a turn, too
  local trail = abs(u.s) + abs(u.l) + (wrongWay and roadnet.TURN or 0)
  if lineBack and length > 50 and (length < trail * 0.7 - 20 or abs(u.l) > 25) and (solo or leave > 0 or abs(u.s) > 120 or abs(u.l) > 25) then
    u.solo = {job = 'road', line = lineBack(), time = 0}
  elseif solo and solo.job == 'road' and (not length or length < 45 or length > trail * 0.9) then
    self:endSolo(u)
  end
end

-- The rolling roadblock: looks for a chance once a second and keeps it going. Two cars ahead of the suspect are enough.
function Team:roll(tracker, units, suspect, env, dt)
  local plan = self.plan
  if plan then
    rolling.update(plan, units, suspect, tracker, env, dt)
    if plan.closed and not plan.told then
      plan.told = true
      self:say('Road is closed, suspect stopped behind us', 'rolling_closed', plan.cars[1])
    end
    if plan.done or self.caught then
      for _, u in ipairs(units) do if u.solo and u.solo.job == 'rolling' then self:endSolo(u) u.soloAgain = self.time + 3 end end
      if plan.why and not plan.told and not self.caught then self:say(plan.why, plan.side and plan.side ~= 0 and 'passed' or nil, plan.cars[1]) end
      self.plan, self.rollIn = nil, 12
      if self.play == 'rolling' then self:decide(suspect) end
    elseif plan.closed and suspect.speed < 2 and self.play == 'rolling' then self:setPlay('pin', 'Surround it')
    elseif self.play ~= 'rolling' and suspect.speed > 4 then self:setPlay('rolling') end
    return
  end
  self.rollIn = self.rollIn - dt
  if self.rollIn > 0 then return end
  self.rollIn = 1
  if self.level < M.FIRM or self.trapAt or env.lost or #units < 3 then return end
  plan = rolling.plan(units, suspect, tracker, env)
  if not plan then return end
  if #plan.cars >= #units then return end -- somebody has to stay behind it
  self.plan, self.rollings = plan, self.rollings + 1
  for _, u in ipairs(plan.cars) do
    u.solo, u.slot, u.through = {job = 'rolling', time = 0}, nil, false
  end
  self:setPlay('rolling', 'Rolling roadblock, side by side and slow it down', 'rolling_start')
end

-- Drives one car along the suspect's road at a given speed and place sideways: the ones that wait ahead, the rolling roadblock.
function Team:along(tracker, u, units, env, goalL, speed, fixed, dt)
  local grip = u.grip or env.grip or 0.8
  local trap = hazards.next(self.traps, u.s, u.length, u.seat)
  if trap then
    local l, top = hazards.approach(trap, u.s, u.l, u.speed, u.length, u.width, grip)
    goalL = l or goalL
    if top < speed then speed, u.limit = top, 'the road ahead' end
  end
  local from = clamp(u.lineL or u.l, u.l - 2.5, u.l + 2.5)
  local rate = 3 * clamp(grip / 0.7, 0.5, 1) * dt
  u.lineL = fixed and goalL or from + clamp(goalL - from, -rate, rate)
  if not fixed then
    speed = min(speed, (tracker:cornerSpeed(u.s, u.speed, grip, env.gripAt)))
    for _, other in ipairs(units) do
      local gap = other.s - u.s - (other.length + u.length) * 0.5
      if other ~= u and not (trap and posted(other)) and gap > -2 and gap < 50 and abs(other.l - u.l) < (other.width + u.width) * 0.5 + 0.2 and (other.stillFor or 0) < 2.5 then
        speed = min(speed, other.speed + max(-7, min(gap - 3, sqrt(6 * grip * max(0, gap - 3)))))
      end
    end
  end
  local look = aimAhead(u.speed)
  local nose = u.s + u.length * 0.5
  wayAhead(u, function(d) return tracker:pointAt(nose + d, u.lineL) end, max(4, look * 0.6), u.speed)
  local x, y, z = tracker:pointAt(nose + look, u.lineL)
  return x, y, z, speed
end

-- The speed that lets the suspect arrive in about 7 s, for a car this far ahead of it
function Team:waitSpeed(away, suspect)
  return max(away > 40 and 4 or 0, suspect.speed - clamp((away - 10) / (6.5 - 1.5 * self.fury), 1.5, 20 - 5 * self.fury))
end

-- the nearest teammate in front of a searching car that stands or crawls
function Team:slowAhead(u, units)
  local best, bestAway
  for _, other in ipairs(units) do
    if other ~= u and other.speed < max(4, u.speed - 4) then
      local rx, ry = other.x - u.x, other.y - u.y
      local along, aside = rx * u.dx + ry * u.dy, abs(rx * u.dy - ry * u.dx)
      if along > -2 and along < 14 + u.speed * 1.3 and aside < 3.2 and (not best or along < bestAway) then best, bestAway = other, along end
    end
  end
  return best
end

function Team:soloCommand(tracker, u, units, suspect, env, dt)
  local solo, grip = u.solo, u.grip or env.grip or 0.8
  local speed, x, y, z
  local passing -- a searching car goes round this one
  u.push, u.kind, u.limit, u.following, u.lost, u.path = false, solo.job, nil, nil, nil, nil
  if solo.job == 'block' then
    local rx, ry = solo.x - u.x, solo.y - u.y
    local dist = sqrt(rx * rx + ry * ry)
    local along = abs(u.dx * solo.dx + u.dy * solo.dy)
    u.text = 'Blocking the road'
    x, y, z = solo.x, solo.y, solo.z
    speed = sqrt(2 * 4 * grip * max(0, dist - 5)) + 2.5
    if dist < 9 then -- swing across the road, then stand
      local side = (u.dx * solo.dy - u.dy * solo.dx) > 0 and -1 or 1
      if along > 0.9 then side = solo.side end
      x, y, speed = u.x + solo.dy * 12 * side + u.dx * 3, u.y - solo.dx * 12 * side + u.dy * 3, 4
      if along < 0.55 or dist < 1.5 or solo.set then solo.set, speed = true, 0 end
    end
    u.goalX, u.goalY = solo.x, solo.y
  elseif solo.job == 'post' or solo.job == 'gate' then
    local push, words
    u.goalX, u.path = nil, nil
    x, y, z, speed, push, words = roadblock.post(self, u, units, suspect, tracker, env, dt)
    if not x then -- done: back into the chase, from the next frame on
      self:endSolo(u)
      u.soloAgain = self.time + 1.5
      x, y, z, speed, words = u.x + u.dx * 12, u.y + u.dy * 12, u.z, min(u.speed, 6), 'Joining in'
      u.path = nil
    end
    u.push, u.text = push or false, words or u.text
    u.aimX, u.aimY, u.aimZ, u.wantSpeed, u.goalS = x, y, z, speed, nil
    u.errS, u.errL, u.err = 0, 0, math.huge
    return -- it looks out for the others itself
  elseif solo.job == 'rolling' then
    local slot = self.plan and self.plan.slots[u]
    if not slot then slot = {l = u.l, speed = u.speed} end
    x, y, z, speed = self:along(tracker, u, units, env, slot.l, slot.speed, true, dt)
    u.push, u.goalX, u.text = slot.push or false, nil, self.plan and self.plan.phase == 'gather' and 'Lining up side by side' or 'Closing the road with the others'
    u.aimX, u.aimY, u.aimZ, u.wantSpeed, u.goalS, u.goalL = x, y, z, speed, slot.s, slot.l
    u.errS, u.errL, u.err = 0, slot.l - u.l, abs(slot.l - u.l)
    return
  elseif solo.job == 'side' then -- everything on one card: be at the junction when the suspect is
    local j, line = solo.junction, solo.line
    local d = line:advance(u.x, u.y)
    local along = roadline.progress(solo.main, suspect.x, suspect.y)
    local p, mx, my = roadline.at(solo.main, along)
    local aside = (suspect.x - p.x) * my - (suspect.y - p.y) * mx -- metres right of the middle of its road
    local its = (j.at - along) / max(1, suspect.speed)           -- s until it is at the junction
    -- metres from this car's nose to the line the suspect drives on
    local left = j.reach + clamp(aside, -6, 6) * (my * j.inX - mx * j.inY) - d - u.length * 0.5
    local goal = solo.ram and left - suspect.width * 0.5 or left + 1.4 -- into its side, or across its lane
    local due = solo.ram and its + 0.07 + 0.5 / max(1, suspect.speed) or its - 0.55 -- behind the front axle, not in front of the car
    local pull = min(solo.pull or 6, 8 * grip)
    local v, most = u.speed, solo.most or 16.5
    local function takes(way) -- s for this many metres from the speed it has
      way = max(0, way)
      local run = max(0, (most * most - v * v) / (2 * pull))
      return way <= run and (sqrt(v * v + 2 * pull * way) - v) / pull or max(0, most - v) / pull + (way - run) / max(v, most)
    end
    local off = abs(aside) > 14
    -- a colleague who gets to the junction in the wrong moment, or the suspect has just hit something: driving into that hits the wrong one
    local crowd = self.crashed and self.time - self.crashed < 3
    if not off and its > 0 and its < 7 then -- the others make room, see Team:command
      self.sideAt = self.time
      local c = self.crossing or {}
      self.crossing = c
      c.unit, c.main, c.at, c.its = u, solo.main, j.at, its
      c.enter = max(0, solo.went and 0 or due - takes(goal)) + takes(left - 4.5) -- s until its nose is on the road
      for _, other in ipairs(units) do
        if other ~= u and not other.out and not other.keepsClear and M.clash(c, other) then crowd = true end
      end
    end
    local hand = (u.x - suspect.x) * my - (u.y - suspect.y) * mx > 0 and 1 or -1 -- the side of the road it comes from
    for _, other in ipairs(units) do
      if other ~= u and not other.out and other.s > -4 and other.s < 60 and abs(other.l) < 5 and other.speed > 3 and other.facing > 0 then
        -- how far from the line of the suspect its nose still is when the tail of the colleague is past the junction
        local gone = (its * suspect.speed - other.s + (other.length or 4.8) * 0.5) / other.speed
        local short = most * (its - gone) - (solo.ram and 0 or most * 0.55)
        if short < other.l * hand + 2 + 1.5 then crowd = true end -- half of each car, and air between them
      end
    end
    solo.offFor = off and (solo.offFor or 0) + dt or 0
    x, y, z = line:at(d + u.length * 0.5 + clamp(v * 0.6, 6, 12))
    u.goalX, u.goalY, u.text = j.x, j.y, 'Waiting in the side road'
    speed = 0
    if not solo.went then
      u.dark = true -- lights and siren off, see boxTest
      if its < 5 then u.ready = true end -- engine up
      if not off and not crowd and its > 0 and due - takes(goal) < 1.5 then solo.ready = true end -- it goes any moment: the suspect hears it
      if off and solo.offFor > 1 or its < 0 then solo.done = true -- it went another way
      elseif crowd then if due < takes(goal) - 0.5 then solo.done = true end -- not into that
      elseif suspect.speed > 8 and not off and due <= takes(goal) + 0.35 then
        if due > takes(goal) - 0.5 then
          solo.went, u.dark = self.time, nil
          self:sayOnce(u.name .. ' comes in from the side', 'side_go', u)
        else solo.done = true end -- too late for that
      end
    end
    if solo.went then
      u.launch, u.text = true, solo.ram and 'Coming in from the side!' or 'Blocking you from the side!'
      local late = takes(goal) - due
      local stops = v * v / (2 * 7 * grip) + v * 0.15 + 2.5 -- it could still stay out of it
      if not solo.stay and left > stops and (off or crowd or its < 0 or late > 0.6 or suspect.speed < 7 or due > takes(goal) + 2.5) then solo.stay = true end
      if solo.stay then
        u.text = 'Missed it, joining in'
        speed = left > 4 and sqrt(2 * 6 * grip * max(0, left - 4)) or 0
        if its < 0.2 or off or suspect.speed < 7 or v < 1 then solo.done = true end
      else
        speed = late > -0.1 and most or clamp(goal / max(0.2, due), 4, most) -- early: a bit slower
        if not solo.ram and its > -0.3 then speed = min(speed, sqrt(2 * 7 * grip * max(0, goal))) end -- stops in its lane
        u.push = true
      end
      if its < -(suspect.length + u.length) * 0.5 / max(1, suspect.speed) - 0.1 then solo.done = true end -- it is past
    end
  elseif solo.job == 'around' and not solo.line then
    u.text, u.goalX = 'Can not follow there, waiting', nil
    x, y, z, speed = u.x + u.dx * 10, u.y + u.dy * 10, u.z, 0
  elseif solo.job == 'search' and not solo.line then
    u.text, u.goalX = 'Looking around', nil
    solo.done = self.time > solo.till
    x, y, z, speed = u.x + u.dx * 10, u.y + u.dy * 10, u.z, 0
  elseif solo.job == 'ram' then -- head-on: one path, and it stays on that one, see rammer.lua
    local passed = rammer.update(solo, u, suspect, dt)
    local line = solo.line
    local d = line:advance(u.x, u.y)
    local shift = rammer.steer(solo, suspect, dt)
    local function at(on)
      local ax, ay, az, dx, dy = line:at(on)
      return ax + dy * shift, ay - dx * shift, az
    end
    local look = aimAhead(u.speed)
    x, y, z = at(d + u.length * 0.5 + look)
    wayAhead(u, function(on) return at(d + u.length * 0.5 + on) end, look * 0.6, u.speed)
    speed = min(rammer.TOP, 1.08 * (cornerSpeed(line, line.at, d, u.speed, grip, env.gripAt))) -- it risks more than the others
    if passed then
      u.text, speed = 'Driving on', min(speed, rammer.after(solo, u.speed, line.length - d, grip))
      if solo.gone > 25 and solo.away < 250 then self:endSolo(u) u.solo = nil end -- still there: then it joins the others
    else
      u.launch, u.text = solo.time < 4, 'Coming straight at you!'
      u.push = solo.eta < 1 -- nobody brakes now
    end
    u.goalX, u.goalY = suspect.x, suspect.y
    u.aimX, u.aimY, u.aimZ, u.wantSpeed, u.goalS = x, y, z, speed, nil
    u.errS, u.errL, u.err = 0, 0, math.huge
    return
  elseif solo.job == 'free' then
    u.text, u.goalX = 'Stuck, trying to get out', nil
    x, y, z = tracker:pointAt(u.s + 12, 0)
    speed = 12
  elseif solo.job == 'lead' and (u.ahead or not solo.line) then -- on the road the suspect is coming along
    local lane = env.lane or 1
    local half = (env.roomLeft + env.roomRight) * 0.5
    local middle = (env.roomRight - env.roomLeft) * 0.5
    -- in its own lane first, then in front of it
    local goalL = middle + lane * half * 0.45
    if u.s < 75 then goalL = goalL * clamp((u.s - 35) / 40, 0, 1) end
    u.text, u.goalX = u.s > 75 and 'Waiting for you up ahead' or 'Moving in front of you', nil
    x, y, z, speed = self:along(tracker, u, units, env, goalL, self:waitSpeed(u.s, suspect), false, dt)
  else
    local line = solo.line
    local d, off = line:advance(u.x, u.y)
    local look = aimAhead(u.speed)
    -- a strip or a roadblock on this way, and the lane for a car that waits
    local traps = hazards.place(solo.traps or {}, self.near, u.x, u.y, function(hx, hy) return line:place(hx, hy, d - 15, d + 200) end)
    solo.traps = traps
    local trap, top = hazards.next(traps, d, u.length, u.seat), nil
    local shift = 0
    if trap then
      local l
      l, top = hazards.approach(trap, d, line.side or 0, u.speed, u.length, u.width, grip)
      shift = l or 0
    elseif solo.job == 'search' and self:slowAhead(u, units) then -- a teammate dawdles there: go past it
      local other = self:slowAhead(u, units)
      local ax, ay, _, dx, dy = line:at(d + max(0, (other.x - u.x) * u.dx + (other.y - u.y) * u.dy))
      local ol = (other.x - ax) * dy - (other.y - ay) * dx
      shift, passing = ol + (ol > 0 and -1 or 1) * ((other.width + u.width) * 0.5 + 0.7), other
    elseif solo.job == 'intercept' then shift = solo.lane
    elseif solo.job == 'lead' then
      solo.lane = solo.lane or clamp(line.side or 0, -4, 4)
      shift = solo.lane
    end
    local was = solo.shift or line.side or 0
    solo.shift = was + clamp(shift - was, -3 * dt, 3 * dt)
    shift = solo.shift
    local function at(on)
      local ax, ay, az, dx, dy = line:at(on)
      return ax + dy * shift, ay - dx * shift, az
    end
    x, y, z = at(d + u.length * 0.5 + look)
    wayAhead(u, function(on) return at(d + u.length * 0.5 + on) end, look * 0.6, u.speed)
    local corner, worst = cornerSpeed(line, line.at, d, u.speed, grip, env.gripAt)
    speed, u.worst = min(corner * (1 + (worst < 0.62 and 0.06 or 0.03) * self.fury), 60), worst
    if top and top < speed then speed, u.limit = top, 'the road ahead' end
    if (off > 4 or u.offRoad) and solo.job ~= 'intercept' then speed = min(speed, 14) end
    local left = line.length - d
    if solo.job == 'cutoff' then
      u.text = solo.loop and 'Going round the other way' or 'Cutting you off'
      speed = min(speed, sqrt(2 * 4 * grip * max(0, left - 4)) + 3)
      if left < 10 then
        local bx, by, bz = line:at(line.length)
        local loop = solo.loop
        if not loop and u.dx * solo.dirX + u.dy * solo.dirY > 0.7 then -- ahead of it now and pointing the same way: be the front car
          u.solo = {job = 'lead', time = 0}
          self:sayOnce(u.name .. ' is ahead of it', 'ahead', u)
        else
          -- not always right across the middle: often it only takes one lane, and nobody knows which one until they see it
          local pick = loop and 1 or self.random()
          u.solo = newBlock(bx, by, bz, solo.dirX, solo.dirY, pick > 0.5 and 0 or pick > 0.25 and 2.4 or -2.4)
          u.solo.loop, u.solo.node = loop, solo.node
          self:sayOnce(u.name .. ' blocks the road', 'block', u)
        end
      end
    elseif solo.job == 'intercept' then -- flat out, but the suspect has to get past: then it is on its bumper
      u.launch, u.text = u.speed < 14, 'Moving to intercept'
      if solo.back then speed, u.text = min(speed, 16, sqrt(2 * 4 * grip * max(0, left - 8)) + 3), 'Coming back for you'
      else speed = min(speed, max(6, suspect.speed - 3)) end
    elseif solo.job == 'lead' then
      local away = sqrt((u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2)
      u.text = 'Waiting for you up ahead'
      speed = min(speed, self:waitSpeed(away, suspect), sqrt(4 * grip * max(0, left - 10)))
    elseif solo.job == 'around' then
      u.text = 'Going round by road'
      speed = left < 6 and 0 or min(speed, sqrt(2 * 4 * grip * left))
      if left < 14 then u.text = 'Waiting on the road for you' end
    elseif solo.job == 'search' then
      u.text = 'Searching for you'
      local hurry = self.level == M.AGGRESSIVE or (env.unseen or 99) < 20 -- it can not be far yet
      if solo.pace then hurry = not solo.clue end -- on patrol: at its own pace, and stopping only where something was seen
      speed = min(speed, solo.pace or hurry and 45 or 24, sqrt(2 * (hurry and 5 or 3) * grip * max(0, left - 3)) + (hurry and 5 or 1))
      if left < (hurry and 14 or 9) then solo.line, solo.till, solo.done = nil, self.time + 1.5, hurry end -- straight on to the next place
    else u.text = 'Taking a shorter way' end
    u.goalX, u.goalY = line:at(line.length)
  end
  for _, other in ipairs(units) do -- do not run into a teammate on the way
    if other ~= u then
      local rx, ry = other.x - u.x, other.y - u.y
      local along, aside = rx * u.dx + ry * u.dy, abs(rx * u.dy - ry * u.dx)
      local same = other.dx * u.dx + other.dy * u.dy > 0.5
      if passing == other then speed = min(speed, other.speed + 5 + max(0, along - 8) * 0.7) -- past it, with care
      elseif same and (other.stillFor or 0) < 2.5 and along > 0 and along < 45 and aside < 2.3 then speed = min(speed, other.speed + sqrt(5 * grip * max(0, along - 7 - u.speed * 0.25))) end
    end
  end
  u.aimX, u.aimY, u.aimZ, u.wantSpeed, u.goalS = x, y, z, speed, nil
  u.errS, u.errL, u.err = 0, 0, math.huge
end

---------------------------------------------------------------------------------------------------
-- Keeping out of each other's way
---------------------------------------------------------------------------------------------------

local TURN_SPACE = 14 -- m, room one car needs to turn round
local TURN_AIR = 3.2 -- m of road on top of its own length: with less it swings over the grass, or takes half a minute
local TURN_SLIDE = 0.9 -- s: and at speed it slides on for a while, sideways
local TOGETHER = 130  -- m: cars this close to each other do not all turn round at the same time
local TIGHT = 80      -- m around a place where a driver found no room to turn: the others need not try
local NEXT_PLACE = 150 -- m, how far a car drives on to turn round at a junction or a wide place

-- Where a car is on its road: metres right of the middle, the way it is pointing, and half the width of the road. Looked up now and then.
function Team:beside(env, u, dt)
  local b = u.besideRoad or {wait = 0}
  u.besideRoad = b
  b.wait = b.wait - dt
  if b.wait <= 0 then
    b.wait, b.half = 0.25, nil
    local n1, n2
    if env.net then n1, n2 = env.net.closest(u.x, u.y, u.z) end
    local p, q = n1 and env.net.positions[n1], n2 and env.net.positions[n2]
    if q then
      local ex, ey = q.x - p.x, q.y - p.y
      local len = max(0.01, sqrt(ex * ex + ey * ey))
      if ex * u.dx + ey * u.dy < 0 then ex, ey = -ex, -ey end
      b.x, b.y, b.dx, b.dy = p.x, p.y, ex / len, ey / len
      b.half = env.net:halfWidth(u) or (env.roomLeft + env.roomRight) * 0.5
    end
  end
  if b.half then return (u.x - b.x) * b.dy - (u.y - b.y) * b.dx, b.half end
end

-- is there room to turn round here? A driver who found none said so.
function Team:roomToTurn(u, env)
  if u.offRoad then return true end
  if u.doing == 'no room to turn' or u.noRoom then
    local known
    for _, p in ipairs(self.tight) do if (p.x - u.x) ^ 2 + (p.y - u.y) ^ 2 < 400 then known, p.time = true, self.time end end
    if not known then
      if #self.tight > 20 then table.remove(self.tight, 1) end
      self.tight[#self.tight + 1] = {x = u.x, y = u.y, time = self.time}
    end
    return false
  end
  for _, p in ipairs(self.tight) do if self.time - p.time < 120 and (p.x - u.x) ^ 2 + (p.y - u.y) ^ 2 < TIGHT * TIGHT then return false end end
  local half = env.net and env.net:halfWidth(u)
  return not half or half * 2 > u.length + TURN_AIR
end

-- Who turns round, and where. One or two at a time, the best placed first; the others make room, and where the road is too
-- narrow a car drives on to the next junction first.
function Team:turnOrder(units, env, dt)
  local list = {}
  for _, u in ipairs(units) do
    local rx, ry = u.aimX - u.x, u.aimY - u.y
    local angle = abs(atan2(rx * u.dy - ry * u.dx, rx * u.dx + ry * u.dy))
    local own = u.solo and (u.solo.job == 'ram' or u.solo.job == 'post' or u.solo.job == 'gate' or u.solo.job == 'block' and u.solo.set)
    u.turning = not own and u.wantSpeed > 0.5 and rx * rx + ry * ry > 9 and angle > (u.turning and 1 or 1.6)
    if u.turning then
      if not u.turnSince then u.turnSince, self.turns = self.time, self.turns + 1 end
      list[#list + 1] = u; u.path = nil
    else u.turnGo, u.turnWait, u.turnTo, u.turnSince, u.turnHere = nil, 0, nil, nil, nil end
  end
  table.sort(list, function(a, b)
    if (a.turnGo or false) ~= (b.turnGo or false) then return a.turnGo or false end
    if abs(a.s) ~= abs(b.s) then return abs(a.s) < abs(b.s) end
    return a.id < b.id
  end)
  for i, u in ipairs(list) do
    local first, going = nil, 0
    for k = 1, i - 1 do
      local other = list[k]
      local d2 = (other.x - u.x) ^ 2 + (other.y - u.y) ^ 2
      if other.turnGo and d2 < TOGETHER * TOGETHER then
        going = going + 1
        local space = TURN_SPACE + (u.speed + other.speed) * TURN_SLIDE
        if d2 < space * space or going > 1 then first = first or other end
      end
    end
    u.tightFor = u.turnHere and u.doing == 'no room to turn' and (u.tightFor or 0) + dt or 0
    if u.tightFor > 3 then u.turnHere, u.tightFor = nil, 0 end -- not here either: the next one
    -- on to a better place?
    if not u.turnTo and not u.turnHere and env.net and (u.turnAgain or 0) < self.time then
      u.turnAgain = self.time + 0.5
      local room = self:roomToTurn(u, env)
      local line, far = nil, nil
      if not room or first or not u.turnGo then line, far = env.net:turnPlace(u, room and not first and 45 or NEXT_PLACE, (u.length + 6) * 0.5) end
      if line then u.turnTo, u.turnGo = {line = line, far = far, time = 0, done = 0}, nil end
    end
    local to = u.turnTo
    if to then
      to.time = to.time + dt
      local line, grip = to.line, u.grip or env.grip or 0.8
      local d = line:advance(u.x, u.y)
      local left = line.length - d
      if left < 7 or to.time > 4 + to.far / 6 or u.offRoad then u.turnTo, u.turnHere = nil, true
      else
        local x, y, z = line:at(d + u.length * 0.5 + clamp(u.speed * 0.7, 7, 20))
        u.aimX, u.aimY, u.aimZ, u.push = x, y, z, false
        u.wantSpeed = min(17, sqrt(7 * grip * max(0, left - 4)) + 4, (cornerSpeed(line, line.at, d, u.speed, grip, env.gripAt)))
        wayAhead(u, function(on) return line:at(d + u.length * 0.5 + on) end, 5, u.speed)
        u.turning, u.text = false, 'Turning at the next junction'
        for _, other in ipairs(units) do -- not into a car that stands on the way there
          local rx, ry = other.x - u.x, other.y - u.y
          local along = rx * u.dx + ry * u.dy
          if other ~= u and along > 0 and along < 35 and abs(rx * u.dy - ry * u.dx) < 2.3 then u.wantSpeed = min(u.wantSpeed, other.speed + sqrt(5 * grip * max(0, along - 7))) end
        end
      end
    end
    if u.turnTo then -- on its way
    elseif not first or u.turnGo or (u.turnWait or 0) > 6 then
      u.turnGo = true
      u.text = 'Turning around'
    else
      u.turnWait = (u.turnWait or 0) + dt
      local free = true -- roll on to make room if nobody is in front
      for _, other in ipairs(units) do
        local rx, ry = other.x - u.x, other.y - u.y
        local along = rx * u.dx + ry * u.dy
        if other ~= u and along > 0 and along < 11 + u.speed and abs(rx * u.dy - ry * u.dx) < 2.6 then free = false end
      end
      u.aimX, u.aimY, u.wantSpeed, u.push = u.x + u.dx * 20, u.y + u.dy * 20, free and min(7, u.wantSpeed) or 0, not free
      u.text = 'Making room, ' .. first.name .. ' turns first'
    end
  end
end

-- The cars each driver has to steer round by itself: everything that is not driving along with it.
local ROUND = 24 -- m: whoever manoeuvres has to know everything that stands this near, also beside and behind it
local MOVES = {['turning around'] = true, ['getting unstuck'] = true, ['no room to turn'] = true, ['handbrake turn'] = true, ['backing up'] = true}
function Team:keepClear(units, suspect, tracker)
  for _, u in ipairs(units) do
    local list = u.cars or {}
    for i = #list, 1, -1 do list[i] = nil end
    local moves = u.turning or u.turnTo ~= nil or MOVES[u.doing] or false
    local contact = u.push and not (moves and u.speed < 8)
    local far = clamp(u.speed * u.speed / (14.7 * (u.grip or 0.8)) + u.speed + 16, 45, 160) -- something that stands still has to be known in time to stop
    local function add(x, y, dx, dy, speed, length, turning)
      local rx, ry = x - u.x, y - u.y
      local d2 = rx * rx + ry * ry
      if d2 > far * far or contact and d2 < 81 then return end
      if d2 > 45 * 45 and (speed > 2 or rx * u.dx + ry * u.dy < 0) then return end
      local along = dx * u.dx + dy * u.dy
      if along > 0.3 and speed > 3 and not u.turning and u.speed - speed < 6 then return end -- going the same way at about the same speed: braking looks after that, swerving ends in a pole
      local n = #list
      list[n + 1], list[n + 2], list[n + 3], list[n + 4], list[n + 5], list[n + 6] = x, y, dx, dy, speed, length
    end
    for _, other in ipairs(units) do
      if other ~= u then
        local x, y, off = roadblock.later(other) -- it will have backed up by then: no reason to brake
        if x and (off < 1 or (other.x - u.x) ^ 2 + (other.y - u.y) ^ 2 > 14 * 14) and not posted(u) then add(x, y, other.dx, other.dy, 0, other.length)
        else add(other.x, other.y, other.dx, other.dy, other.speed, other.length, other.turning) end
      end
    end
    -- people who just drive here: known earlier than a colleague, because nobody told them where he goes
    local n = 0
    for _, c in ipairs(self.civilians or {}) do
      local rx, ry = c.x - u.x, c.y - u.y
      local d2 = rx * rx + ry * ry
      if moves and d2 > 1 and d2 < ROUND * ROUND and n < 14 and (c.speed < 3 or rx * u.dx + ry * u.dy < 0) then -- all round, where they are now
        n = n + 1
        local k = #list
        list[k + 1], list[k + 2], list[k + 3], list[k + 4], list[k + 5], list[k + 6] = c.x, c.y, c.dx, c.dy, c.speed, c.length or 4.6
      elseif n < 8 and d2 > 1 and d2 < far * far then
        local ahead = rx * u.dx + ry * u.dy
        local closing = u.speed - c.speed * (c.dx * u.dx + c.dy * u.dy)
        if ahead > -8 and ahead < 14 + closing * 3.2 and abs(rx * u.dy - ry * u.dx) < 9 and (closing > 1.5 or d2 < 144) then
          n = n + 1
          local k = #list
          -- where he will be when the two of them meet, along the road when he is on it
          local x, y, wait = c.x, c.y, ahead > 8 and min(2.5, (ahead - 5) / max(4, closing)) or 0
          if wait > 0.2 and c.speed > 1 then
            local s, l, on = nil, nil, false
            if tracker and u.s then s, l = tracker:project(c.x, c.y, c.dx, c.dy, u.s + ahead) end
            if s and abs(l) < 7 and abs(s - u.s - ahead) < 25 then
              local wx, wy, _, px, py = tracker:pointAt(s, l)
              if wx and (wx - x) ^ 2 + (wy - y) ^ 2 < 9 then x, y = tracker:pointAt(s + c.speed * wait * ((px or 0) * c.dx + (py or 0) * c.dy > 0 and 1 or -1), l) on = true end
            end
            if not on then wait = min(wait, 0.8) x, y = x + c.dx * c.speed * wait, y + c.dy * c.speed * wait end
          end
          list[k + 1], list[k + 2], list[k + 3], list[k + 4], list[k + 5], list[k + 6] = x, y, c.dx, c.dy, c.speed, c.length or 4.6
        end
      end
    end
    for _, wreck in ipairs(self.wrecks or {}) do add(wreck.x, wreck.y, wreck.dx, wreck.dy, 0, wreck.length) end
    -- kind ram: only the heavy one that comes head-on, it does not steer round the suspect
    if not contact and u.kind ~= 'ram' and u.kind ~= 'push' and u.kind ~= 'pit' and suspect.x then add(suspect.x, suspect.y, suspect.dx, suspect.dy, suspect.speed, suspect.length) end
    u.cars = list
  end
end

local TRAP_SOON = 520 -- m

-- Strips and roadblocks: where they are on the suspect's path, and is it driving into one right now?
function Team:lookAhead(tracker, units, suspect, env)
  self.near = env.hazards -- as they are, for the cars that drive another way
  for _, h in ipairs(env.hazards or {}) do -- the entries are used again by dispatch, so set or clear it every time
    h.openGap, h.openWidth = nil, nil
    if h.kind == 'strip' and not h.gap and env.net then
      local key = h.x * 7919 + h.y -- a strip lies still: look it up once
      local known = self.openBy[key]
      if not known then known = {env.net:beside(h)}; self.openBy[key] = known end
      h.openGap, h.openWidth = known[1], known[2]
    end
  end
  hazards.place(self.traps, env.hazards, suspect.x, suspect.y, function(x, y)
    local s, l = tracker:project(x, y)
    local _, _, _, dx, dy = tracker:pointAt(s, 0)
    return s, l, dx, dy
  end)
  local at, side, lane, back
  for _, p in ipairs(self.traps) do
    if p.s > -2 and p.s < (p.opens and clamp(suspect.speed * 3.5, 30, 130) or p.h.shut and clamp(suspect.speed * 2, 30, 70) or 150) and not p.gate and (not at or p.s < at) then
      at, side, lane, back = p.s, p.waitL > p.l and 1 or p.waitL < p.l and -1 or 0, nil, nil
      -- a roadblock: far enough back that the lane is open when they get there, and lined up for it
      if p.opens then lane, back = hazards.through(p, 2), clamp(suspect.speed * 1.6, 8, 45) end
    end
  end
  self.trapSoon = false -- spikes further on, right in its way: no new attacks, a suspect that is turned round never gets there
  for _, h in ipairs(env.hazards or {}) do
    if h.kind == 'strip' then
      local rx, ry = h.x - suspect.x, h.y - suspect.y
      local d = sqrt(rx * rx + ry * ry)
      if d < TRAP_SOON and rx * tracker.dx + ry * tracker.dy > 0.9 * d then self.trapSoon = true end
    end
  end
  if not env.hazards and env.spikes then at, side = env.spikes, 0 end
  self.trapAt, self.trapSide, self.trapBack = at, lane or (side or 0) * 1.3, back
  for _, u in ipairs(units) do u.walls = hazards.walls(env.hazards, u.x, u.y, u.walls) end
end

-- A slow car does not hold up a better one
function Team:makeWay(tracker, units, suspect, env, dt)
  local w = self.where
  w.grip, w.offRoad, w.lane, w.bend = env.grip or 1, env.offRoad, env.lane or 1, clamp((self.bend or 0) / 1.2, 0, 1)
  if suspect.speed < 7 or self.trapAt then
    for i = #self.letBy, 1, -1 do local y = self.letBy[i]; y.slow.yields, y.fast.overtakes, self.letBy[i] = nil, nil, nil end
    return
  end
  local new = priority.giveWay(self.letBy, units, w, env.roomLeft + env.roomRight, function(s) return tracker:bend(s - 5, s + 45) < 0.4 end, self.time, dt)
  if new then
    self.passes = self.passes + 1
    if self.time - (self.saidWay or -99) > 15 then
      self.saidWay = self.time
      self:say(new.slow.name .. ' makes way for ' .. new.fast.name, 'give_way', new.slow)
    end
  end
end

-- units need x, y, z, dx, dy (nose), speed and grip. suspect needs x, y, dx, dy, speed, length, width and slide
-- (angle between nose and travel).
-- env: roomLeft / roomRight = metres of road beside the suspect's centre line, offRoad = it left the road,
--      net = roadnet of the map, road = {x, y, dx, dy, speed, n1, n2, ahead, loop} where the suspect is on it (both optional)
--      hazards, habits: see INTERFACES.md. lane = 1: they drive on the right here, -1 on the left
-- Fills in aimX, aimY, aimZ, wantSpeed, push, cars, path, walls and text for every unit.
function Team:update(tracker, units, suspect, env, dt)
  self.time = self.time + dt
  self.playTime = self.playTime or 0
  self.units, self.limp = units, suspect.limp or 0
  -- did it hit something just now? It lost a lot of speed at once: whoever drives on into that hits a colleague as well
  self.wasFast = max(suspect.speed, (self.wasFast or 0) - 14 * dt)
  if self.wasFast - suspect.speed > 6 then
    if not self.crashed or self.time - self.crashed > 1 then
      for _, u in ipairs(units) do if u.strike and u.strike.kind ~= 'head' and u.s < -(u.length + suspect.length) * 0.5 - 1 then self:endStrike(u, 1.5) end end
    end
    self.crashed, self.wasFast = self.time, suspect.speed
  end
  self.habit = env.habits and habits.guess(env.habits) or NO_HABITS
  -- the squeeze: is it swerving to keep them back?
  local offset = tracker.roadOffset
  if offset and self.lastOffset and dt > 0 then self.weave = self.weave + (min(6, abs(offset - self.lastOffset) / dt) - self.weave) * min(1, dt / 3) end
  local moved = offset and self.lastOffset and offset - self.lastOffset or 0
  if dt > 0 and abs(moved) < 1 then self.drift = self.drift + (clamp(moved / dt, -5, 5) - self.drift) * min(1, dt * 6) end
  self.lastOffset = offset
  self:setFury(env, dt)
  self.slow = self.fury > 0 and suspect.speed < 11 and not env.lost
  self.canHit, self.slippery = false, (env.grip or 1) < 0.5
  for _, u in ipairs(units) do
    measure(tracker, u)
    if u.contact and abs(u.s) + abs(u.l) < 60 then self.canHit = true end
    -- on a slope, wants to go up, does not: the next car need not try that
    local failing = u.offRoad and (u.climb or 0) > 0.12 and (u.wantSpeed or 0) > 4 and u.speed < 2.5
    u.slipFor = failing and (u.slipFor or 0) + dt or 0
    if u.slipFor > 1.6 then
      u.slipFor = 0
      troubles.add(self.trouble, u.x, u.y, self.time, 'too steep').count = 2
    end
    -- had to back out of a bank or a ditch by itself: the others need not try it there, and the second time it goes round by road as well
    local backing = u.doing == 'getting unstuck'
    if backing and not u.backing and u.offRoad then
      local alone = true
      for _, other in ipairs(units) do if other ~= u and not other.out and (other.x - u.x) ^ 2 + (other.y - u.y) ^ 2 < 64 then alone = false end end
      if alone then troubles.add(self.trouble, u.x, u.y, self.time, u.name .. ' got stuck there') end
    end
    u.backing = backing
    u.stillFor = u.speed < 0.7 and (u.stillFor or 0) + dt or 0
    u.fit = u.fit or fitness.new()
    local tele = u.tele
    local free = tele and tele.given and (u.doing == 'driving' or u.doing == 'avoiding an obstacle') and not (u.power and u.power.fast < 0.3) and not u.push
    fitness.update(u.fit, u.x, u.y, u.wantSpeed or 0, u.broken, dt, u.speed, free and min(tele.given, max(0, u.wantSpeed or 0)) or nil)
    if u.fit.lame and not u.lame then self:sayOnce(u.name .. ' has damage and can not keep up, go past it', 'stuck', u) end
    u.lame = u.fit.lame
    if u.fit.struggling and not u.trapped and u.offRoad then troubles.add(self.trouble, u.x, u.y, self.time, u.name .. ' got stuck there') end
    u.trapped, u.finished = u.fit.struggling, u.fit.finished
  end
  self:standing(suspect, dt, env.lost or (env.unseen or 0) > 1)
  if suspect.speed > 6 then self.fled = true end -- nobody is arrested for sitting in a parked car
  if self.caught and not self.final and suspect.speed > 4 and (suspect.x - self.arrest.x) ^ 2 + (suspect.y - self.arrest.y) ^ 2 > 100 then
    self.caught, self.arrest = false, arrest.new()
    self:say('Suspect is driving off again', 'moving', self:nearestUnit())
  end
  if env.lost and not self.caught then self.arrest.meter = max(0, self.arrest.meter - dt / 4) end -- nobody arrests what nobody sees
  if self.fled and not self.noArrest and (not env.lost or self.caught) and arrest.update(self.arrest, suspect.x, suspect.y, suspect.speed, units, dt) >= 1 then
    if not self.caught then
      self.caught = true
      self:say('Suspect in custody', 'arrest', self:leader())
    end
    for _, u in ipairs(units) do -- it is over: everybody stops where they are
      u.solo, u.push, u.goalS, u.text, u.cars, u.path = nil, false, nil, 'Suspect in custody', nil, nil
      u.aimX, u.aimY, u.aimZ, u.wantSpeed = u.x + u.dx * 10, u.y + u.dy * 10, u.z, 0
      u.errS, u.errL, u.err = 0, 0, math.huge
    end
    return
  end
  -- passing in a bend ends in the oncoming lane or the barrier
  local bend = suspect.speed > 6 and tracker:bend(0, 25 + suspect.speed * 1.6) or 0
  self.bendy = bend > (self.bendy and 0.4 or 0.55) + 0.3 * self.fury + 0.8 * clamp((20 - suspect.speed) / 8, 0, 1) -- in town there is always a bend
  local way = suspect.speed > 6 and tracker:turn(-8, 10 + suspect.speed * 1.5) or 0
  self.inner = abs(way) > 0.2 and sign(way) or nil -- the inside of the bend it is in: -1 left, 1 right
  self.bend = bend
  self:lookAhead(tracker, units, suspect, env)
  self:readTraffic(tracker, units)
  self:searchParty(units, env)
  if not env.lost then
    self.looked = nil
    self:soloJobs(tracker, units, suspect, env, dt)
    self:roll(tracker, units, suspect, env, dt)
    self:think(units, suspect, dt)
  elseif self.plan then
    self.plan = nil
    for _, u in ipairs(units) do if u.solo and u.solo.job == 'rolling' then self:endSolo(u) end end
  end
  self:turnRound(units, suspect, env, dt)
  self:boxRound(tracker, units, suspect, env, dt) -- before the pack is counted: it can bring a waiting car into it
  local pack, before = {}, self.packSize
  for _, u in ipairs(units) do if not u.solo then pack[#pack + 1] = u end end
  self.packSize = #pack
  self:squeeze(pack, suspect, env, dt)
  local calm = self.fury <= 0 or self.trapAt or env.lost or self.caught or suspect.speed < (self.roaming and 12 or 14) or env.offRoad or self.plan -- slow and in narrow streets everybody just goes for it
  self.roaming = not calm
  roles.update(pack, suspect, function(side) return room(env, side) end, self.time, not calm, self.random)
  self.roleTime = self.roleTime or {}
  for _, u in ipairs(pack) do if u.role then self.roleTime[u.role.name] = (self.roleTime[u.role.name] or 0) + dt end end
  self:strikeRound(pack, units, suspect, env, dt)
  self:makeWay(tracker, units, suspect, env, dt)
  self.planTimer = self.planTimer - dt
  local striking = self.pit and self.pit.phase ~= 'line up' and not self.pit.unit.solo
  if (self.planTimer <= 0 and not striking and not self.trick) or self.assignedPlay ~= self.play or before ~= #pack then
    self.planTimer = 0.4
    self:assign(pack, suspect, env)
  end
  for _, u in ipairs(units) do
    if u.solo then self:soloCommand(tracker, u, units, suspect, env, dt)
    else
      if not u.slot then self:assign(pack, suspect, env) end
      self:command(tracker, u, pack, suspect, env, dt)
    end
  end
  self:turnOrder(units, env, dt)
  self:keepClear(units, suspect, tracker)
end

return M
