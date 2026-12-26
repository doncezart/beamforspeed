-- The head of a rival in a race: which line, how fast, past whom and on which side. It works out the orders for the driver in the car
-- (V/policecommand/driver.lua), which steers, works the pedals and keeps clear of what is close by itself.
-- Plain maths and no game calls, so it can be tested outside BeamNG. s and l as in raceRoute.lua.

local M = {}

local routes = require('/lua/ge/extensions/beamforspeed/lib/raceRoute')
local plans = require('/lua/ge/extensions/beamforspeed/lib/racePlan')
local smooth = require('/lua/ge/extensions/beamforspeed/lib/smoothWay')

local sqrt, abs, min, max, floor, huge, atan2 = math.sqrt, math.abs, math.min, math.max, math.floor, math.huge, math.atan2
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

-- What kind of driver. corner: how much of what his tyres hold he uses in bends. brakes: the same for braking, so how late he does it. sees: m past the
-- place he can see to where he still counts on nobody coming. slips: s between two mistakes, about: then he is a bit too fast for one bend.
-- town, plus: how fast he goes at most, times the limit and m/s on top. How they get past others: STYLES in racePlan.lua
M.STYLES = {
  calm = {corner = 0.82, brakes = 0.65, sees = 15, slips = 90, town = 3.2, plus = 14, plan = plans.STYLES.calm},
  wild = {corner = 0.88, brakes = 0.71, sees = 45, slips = 45, town = 4, plus = 18, plan = plans.STYLES.wild},
}
-- The only help so that a race stays close. It goes one way: a rival who is well in front eases off, by as much as this. One who is behind
-- never gets more engine, more grip or a better place than his car has.
M.EASE = {from = 12, to = 25, corner = 0.92, pull = 0.75} -- s in front where it starts, where it is all of it, part of the grip in bends, part of the throttle

local TOP = 88            -- m/s, nobody goes faster than this
local SEEBACK = 40        -- m behind him he looks at
local PULL = 0.35 -- how much of what he is beside his line he steers against
local NEAREST = 6.5       -- m he aims ahead at least: further cuts a narrow corner, nearer runs wide
local LEAD = 0.22         -- s a car needs until it goes to the side after the wheels have turned
local THINK = 0.2         -- s between two looks at the plan
M.CAREFUL = 0.3     -- part of the grip he does without in a bend of 160 km/h and more; less in slower ones, none below 90
local ROOM = 2.6          -- m he always leaves free on one side when he covers his line
local LATE = 0.08         -- s from here until his car does it: one order in three frames, and one more frame on the way
local COVER, COVERS = 1.2, 4 -- m he moves over for that at most, and s between two such moves

-- skill: 0 to 1, for somebody with a name. nil: an ordinary racer. It is how much of the grip he uses, how late he brakes and how little he waits for the
-- player, nothing his car does not have. The last on the list (0.55) drives like a calm racer, the first (0.94) a bit better than a wild one. The gas is
-- the same for everybody: all of it. With less for the weaker ones every rival with a name was slower than a racer out of the traffic, and never used his nitrous
M.CLEAR, M.JOINT = 25, 7 -- m/s over a junction somebody crosses when the way is free by then, and m/s2 he counts on before it
local function skilled(style, skill)
  local base = M.STYLES[style] or M.STYLES.calm
  if not skill then return base end
  local s = {}
  for k, v in pairs(base) do s[k] = v end
  s.corner, s.brakes, s.town, s.plus, s.ease = 0.71 + 0.19 * skill, 0.55 + 0.18 * skill, base.town * (0.7 + 0.5 * skill), base.plus + 6 * skill, 1 - 0.6 * skill
  return s
end
function M.new(style, random, skill)
  return {style = skilled(style, skill), shift = 0, wish = 0, cover = 0, coverIn = 0, random = random or math.random, cars = {}, path = {}, road = {}, list = {}, wait = {}, cmd = {}, lost = 0,
    plan = plans.new(), thinkIn = 0, q = {}, mine = {}, events = {}}
end

-- a new route: what he knew about his place on the old one is worth nothing
function M.reroute(p) p.s, p.lost, p.laid, p.plan.n, p.thinkIn, p.passing = nil, 0, false, 0, 0, nil end

---------------------------------------------------------------------------------------------------
-- Who else is on the road
---------------------------------------------------------------------------------------------------

-- The game measures a car over its mirrors. In a gap the body counts: with the mirrors on both sides every gap looked 0.35 m narrower than it is
M.MIRRORS = 0.18
local function body(w) return max(min(w, 1.7), w - M.MIRRORS) end
M.body = body

-- me: {x, y, dx, dy, speed, length, width}. others: list of {id, x, y, dx, dy, speed, length, width, keep = m of extra air (optional)}
M.LEVEL, M.NOTICED = 3, 1.3 -- m up or down that are still the same road, and s before he is there by which a driver has begun to make room
local function look(p, r, me, others, n)
  local far = min(600, 150 + me.speed * 12)
  for i = 1, #others do
    local o = others[i]
    local rx, ry = o.x - me.x, o.y - me.y
    if o.id ~= me.id and rx * rx + ry * ry < far * far and (not o.z or not me.z or abs(o.z - me.z) < 5 + 0.12 * sqrt(rx * rx + ry * ry)) then
      local d = sqrt(rx * rx + ry * ry)
      local s, l, dx, dy = r:place(o.x, o.y, p.s + (rx * me.dx + ry * me.dy > 0 and d or -d) * 0.8, d * 0.4 + 40, 80)
      if s and s > p.s - SEEBACK and s < p.s + far then
        local half = r:halfAt(s)
        local along, across = o.speed * (o.dx * dx + o.dy * dy), o.speed * (o.dx * dy - o.dy * dx)
        -- on a bridge over this road, or on the road under this bridge: not here at all. A side road may climb
        local level = true
        if o.z then local _, _, z = r:at(s, 0) level = abs(o.z - z) < M.LEVEL + 0.06 * max(0, abs(l) - half) end
        if not level then
        elseif abs(l) < half + 1.5 or abs(l) < half + 25 and l * across < 0 and abs(across) > 1 or abs(l) < half + 75 and l * across < 0 and abs(across) > 4 and abs(along) < abs(across) then
          n = n + 1
          local c = p.list[n] or {}
          p.list[n] = c
          c.s, c.l, c.v, c.w, c.long, c.half = s, l, along, across, o.length or 4.6, half
          local lean = abs(o.dx * dy - o.dy * dx) -- standing across the road it is as wide as it is long
          local wide = body(o.width or 1.9)
          c.wide = wide + (c.long - wide) * lean
          c.gives = not o.keep and o ~= p.him and abs(along) > 2 -- the police and the one he races do not make room for him
          c.yields = not o.keep and o ~= p.him -- lets others go first where it comes out of a side road
          c.keep, c.who, c.key, c.meets = o.keep or 0, o, o.key or o.id or o, o.dx * dx + o.dy * dy < -0.4
          local own1, own2 = r:ownAt(s)
          c.own = l < own1 and l + c.wide * 0.5 < own1 + 0.4 -- on the side that is meant for him
          -- he counts on people moving over. Who has not begun to when he is nearly there has not seen him, and will not
          local far_, out = s - p.s - (c.long + me.length) * 0.5, across * (abs(l) > 0.4 and (l < 0 and -1 or 1) or along < 0 and -1 or 1)
          if c.gives and far_ > 0 and me.speed > along and far_ / (me.speed - along) < M.NOTICED and out < 0.15 then c.gives = false end
          local gap, reach, side = s - p.s, (c.long + me.length) * 0.5, abs(l - (p.l or 0)) - (c.wide + body(me.width)) * 0.5
          c.follows = gap < -reach and (side < 0.3 or along < me.speed - 1) or false -- behind him in his lane, or falling back: no business of his
        end
      end
    end
  end
  return n
end

---------------------------------------------------------------------------------------------------
-- Past the others
---------------------------------------------------------------------------------------------------

-- one line for the log when he goes past somebody, and how it ended. races.lua writes it down
local function tell(p, ...) if #p.events < 5 then p.events[#p.events + 1] = string.format(...) end end
local function follow(p, r, me, n)
  local v, now = me.speed, p.passing
  local plan = p.plan
  -- whom does the plan go past?
  local count, first = 0, nil
  for i = 1, n do
    local c = p.list[i]
    if not c.follows and not c.crossing and c.v > -1 and c.v < v + 8 and c.at then
      local gap = c.s - p.s
      if gap > 0 and gap < 25 + v * 3 and abs(c.l - r:raceAt(c.s)) < 2.2 then
        for k = 1, plan.n do
          if plan.S[k] > c.at[k] + c.reach then
            count = count + 1
            if not first or c.s < first.s then first = c end
            break
          end
        end
      end
    end
  end
  if not now then
    if first and first.s - p.s < first.reach + 12 + max(0, v - first.v) * 2 then
      local off, coming = plans.offAt(plan, first.s), nil
      for i = 1, n do local c = p.list[i] if c.v < -2 and c.s > p.s and (not coming or c.s < coming) then coming = c.s end end
      p.passing = {who = first.key, time = 0, side = r:raceAt(first.s) + off < first.l and 'left' or 'right', v = v, his = first.v, count = count, coming = coming and coming - p.s, seen = plan.seen and plan.seen - p.s or 0, lost = 0, tight = 9}
    end
    return
  end
  now.time = now.time + THINK
  now.count = max(now.count, count)
  local still
  for i = 1, n do
    local c = p.list[i]
    if abs(c.s - p.s) < (c.long + me.length) * 0.5 then now.tight = min(now.tight, abs(c.l - p.l) - (c.wide + body(me.width)) * 0.5) end
    if c.key == now.who then still = c end
  end
  local function over(how)
    tell(p, 'overtakes %d on the %s, %.0f against %.0f km/h, next one coming %s, sees %.0f m: %s after %.1f s, %s', now.count, now.side, now.v * 3.6, max(0, now.his) * 3.6, now.coming and string.format('%.0f m away', now.coming) or 'not in sight',
      now.seen, how, now.time, now.tight < 9 and string.format('%.1f m beside them at least', now.tight) or 'never beside them')
    p.passing = nil
  end
  if not still then return over('lost sight of it') end
  if p.s > still.s + (still.long + me.length) * 0.5 then
    if first and first.s - p.s < 15 + v * 1.5 then now.who, now.lost = first.key, 0 return end -- and the next one in the same go
    return over('done')
  end
  now.lost = count == 0 and now.lost + THINK or 0
  if now.lost > 1 then over('stayed behind, the gap closed') elseif now.time > 25 then over('gave it up') end
end

-- The one in front may cover his line a little when somebody comes up behind him: one calm move, always with room for a car on one side,
-- and never when they are beside him already.
local function cover(p, r, me, him, q, dt)
  p.coverIn = p.coverIn - dt
  if not him then p.cover = 0 return end
  local s, l = r:place(him.x, him.y, p.s - 20, 60)
  if not s then p.cover = 0 return end
  local gap = p.s - s - (me.length + (him.length or 4.6)) * 0.5
  if gap < 5 or gap > 32 or him.speed < me.speed - 3 then
    p.cover = p.cover * max(0, 1 - (gap >= 5 and 1 or 2) * dt) -- beside him: he makes room and does not close the door
    return
  end
  if p.coverIn > 0 then return end
  p.coverIn = COVERS
  local want = clamp(l - q, -COVER, COVER)
  local half, wide = r:halfAt(p.s), me.width * 0.5
  if r:twoWay(p.s) then -- never over to the other side for that
    local own1, own2 = r:ownAt(p.s)
    want = clamp(want, min(0, own1 + wide + 0.1 - q), max(0, own2 - wide - 0.1 - q))
  end
  p.cover = max(half - (q + want) - wide, half + (q + want) - wide) >= ROOM and want or 0
end

---------------------------------------------------------------------------------------------------
-- The orders
---------------------------------------------------------------------------------------------------

-- How fast he may be at s to get round everything ahead. grip, brakes: g sideways and g on the brakes. A tyre does both at once, as long as the two
-- together are no more than it holds: so he is still on the brakes while he turns in, and lets go of them as the bend gets tighter
-- And a car needs a moment to swing from one side to the other: SWING, m/s3. In fast bends one after the other that is what counts
local BIT, squares, bends = 6, {}, {}
M.SWING = 16
M.EARLY = 1
M.TURNING = 1.2 -- how early the bend he is in takes the brakes away from him
M.CUTTO = 24
M.CUTFAST = 0 -- and this part of it above that: on the real roads it brought nothing, and more spins
M.SOFT = 2.5 -- m/s2 on the brakes with wheels beside the road
M.HANDS, M.SETTLE = 5, 0.18 -- m/s to the side at 108 km/h, and s
M.CUT, M.CUTS = 2, 2 -- how much further out he aims in a narrow bend, for each m his curve would run inside his line, and m at most
-- The faster a bend, the less of the grip he uses: the back comes round there long before it is used up. By the speed of that bend, not by his own of
-- now: that let him off the moment he had slowed down a little, and he was on and off the brakes all the way
-- all: speed squared the grip alone would do. Returns speed squared
local SLOWER, FASTER = 25, 20 -- m/s where it starts, and over how many it is all there
M.LEAST = 0.6 -- and this part of it he always uses
local function careful(all)
  if all <= SLOWER * SLOWER then return all end
  local b = all * M.CAREFUL / FASTER
  local v = (sqrt(b * b + 4 * all * (1 + M.CAREFUL * SLOWER / FASTER)) - b) * 0.5
  return max(v * v, all * M.LEAST)
end
local function cornerSpeed(r, s, v, grip, brakes)
  local side, stop = 9.81 * grip, 2 * 9.81 * brakes * BIT
  local n = clamp(floor((v * v / (2 * 9.81 * brakes * 0.8) + 20) / BIT) + 1, 3, 90)
  local grid = plans.GRID
  for i = 0, n do
    local at = max(0, s + i * BIT) / grid
    local k = floor(at)
    local a, b = plans.bendAt(r, k, routes.raceLine), plans.bendAt(r, k + 1, routes.raceLine)
    bends[i] = a + (b - a) * (at - k)
    squares[i] = careful(side / max(bends[i], 0.0008))
    if i > 0 then squares[i] = squares[i] * M.EARLY end -- a bit in hand for where the bend begins: there he has to turn in, and let go of the brakes
    if k > 0 then
      plans.bendAt(r, k - 1, routes.raceLine)
      local sw = r.swings
      local more = abs((sw[k + 1] or 0) - (sw[k - 1] or 0)) / (2 * grid) -- how fast the bend changes, 1/m2
      if more > 0.00005 then squares[i] = min(squares[i], (M.SWING * grip / more) ^ (2 / 3)) end
    end
  end
  -- how hard he has to brake for it, m/s2: for the bend that asks for the most, from here to there
  local need = 0
  for i = 0, n do
    local a = (v * v - squares[i]) / (2 * max(i * BIT, v * 0.35, 4))
    if a > need then need = a end
  end
  for i = n - 1, 0, -1 do
    local next_ = squares[i + 1]
    local used = min(1, next_ * max(bends[i], bends[i + 1]) / side)
    squares[i] = min(squares[i], next_ + stop * max(0.1, sqrt(1 - used * used)))
  end
  -- In a bend already, and slow enough for all that comes: what the bend leaves of the tyres is all he may brake with
  local now = v * v * max(bends[0], bends[1]) / max(1, squares[0] * max(bends[0], 0.0008))
  if v * v < squares[0] then need = need * sqrt(max(0, 1 - min(1, now * M.TURNING) ^ 2)) end
  return sqrt(squares[0]), need
end
M.cornerSpeed = cornerSpeed

-- The foot on the brake. A driver does not chase a speed with it, he waits until it is worth it, steps on it once and holds what he needs to get there,
-- and lets go when he is through. need: m/s2 he has to lose now. most: what his brakes and his nerve are good for.
-- FROM, TO: parts of that where he steps on it and where he lets go. In between his foot is off both pedals
M.FROM, M.TO, M.FOLLOW = 0.7, 0.1, 0.65
M.LATER = 0.2 -- and so much later when he is really fast: a bend is still far off there, and the last of the straight is worth the most
local function stepOn(p, need, most, from)
  if p.brakes then if need < most * M.TO then p.brakes = nil end
  elseif need > most * from then p.brakes = true end
  return p.brakes and min(need, most * 1.25) or 0
end

-- His way over to where he wants to be: see smoothWay.lua. The time he takes for it comes from what his tyres have left over: a little when it is a
-- little, longer when it is far. late: s he looks ahead for the time his car takes to answer. It takes 0.2 and more, but looking that far ahead
-- (0.25), and with near = 1, every twitch of the car came back as an order, and it swung from side to side: race_drive_test.lua with DEAD=.08 LATE=.15 shows that. So he steers from where his car will be then. So he never has to brake for his own change of lanes, and a new plan bends the curve instead of moving the place he aims at
M.WAY = {least = 0.45, most = 1.5, part = 0.5, from = 7, sees = 6, late = 0.1, near = 0.25, wide = 40, round = 0, by = 1, learn = 0.5, calm = 0.5} -- s at least and at most, part of the free grip he takes for it, m/s from which on he drives so
M.LIFT = 1.4
-- The plan is made anew five times a second, and now and then one of them says `wait behind him` and the next one goes past again. In the recorded drive each
-- of those was a stab at the brakes from 110 km/h, and a second until he was back at speed. So he waits SURE s before he believes it, unless he has to lose more
-- than URGENT m/s2 already
M.SURE, M.URGENT = 0, 7
M.ALL = 0.9 -- and never more than this part of what the tyres hold, however good he is
M.SPARE, M.STUCK, M.SHUT = 1.3, 1.6, 2.5 -- m of pavement he uses after STUCK s behind somebody who stands; s until he wriggles out when he cannot go back either
M.SHIFTED = 0.06 -- part of the grip he does without for each m beside the racing line
M.STAYS = 0.12
M.SPAN = 0.45 -- s before and after a place that say how much his line bends there: shorter than a car takes to change lanes tells nothing
M.BESIDE = 0.1 -- and less of it for each m he is beside the racing line
M.ONLINE = 1.1 -- how much of the tyres the line he really drives may use, of what the bend may
M.BACK = 1.8 -- m/s sideways, back to the racing line
M.AIM = {0.72, 0.2} -- s he aims ahead, and how much more of that when he is fast
M.NEAR = {0.52, 0.1} -- the same with nobody around: then he can keep to his line exactly, and does not cut from one bend into the next
local function aimAhead(v, busy)
  local a, b = M.NEAR[1] + (M.AIM[1] - M.NEAR[1]) * busy, M.NEAR[2] + (M.AIM[2] - M.NEAR[2]) * busy
  return clamp(v * (a + b * clamp((v - 18) / 14, 0, 1)), 8, 75)
end

-- me: {id, x, y, z, dx, dy, speed, length, width, grip (1 = dry road)}. r: route. others: see look(). him: the player, the same fields
-- o: {lead = s he is in front of the player (nil or below 0: behind), cover = bool, top = m/s at most (optional), honest = bool (no easing)}
-- Returns the orders {x, y, z, speed, cars, path, road}, the same table every time, or nil when he is not on this route.
function M.drive(p, r, me, others, him, o, dt)
  local s, l = r:place(me.x, me.y, p.s, p.s and 60 + me.speed * 2)
  if not s then s, l = r:place(me.x, me.y) end
  if not s and p.s then s, l = r:place(me.x, me.y, p.s, 150, 120) end -- far out in a field: without orders he stood there for good
  if not s then p.lost = p.lost + dt return end
  p.s, p.l, p.lost = s, l, abs(l) > r:halfAt(s) + 12 and p.lost + dt or 0
  local cmd, v, style = p.cmd, max(0, me.speed), p.style

  p.him = him
  local n = look(p, r, me, others, 0)
  if him then
    p.pair = p.pair or {}
    p.pair[1] = him
    n = look(p, r, me, p.pair, n)
  end
  -- how fast
  local ease = o.honest and 0 or clamp(((o.lead or 0) - M.EASE.from) / (M.EASE.to - M.EASE.from), 0, 1) * (style.ease or 1)
  -- behind he takes a bit more of a risk, nothing else
  local push = o.honest and 0 or clamp((-(o.lead or 0) - 1.5) / 4, 0, 1)
  local nose = s + me.length * 0.5 + v * LATE
  -- Two wheels on the grass: the road ahead still holds what it held before. Told what the grass holds he stood on the brakes there, at 150 km/h, with
  -- one side of the car on grass: that turns every car round
  local over = abs(l) + me.width * 0.5 - r:halfAt(s)
  local holds = me.grip or 1
  if over < 0.2 then
    p.beside = max(0, (p.beside or 0) - dt)
    if p.beside == 0 then p.holds = (p.holds or holds) + (holds - (p.holds or holds)) * min(1, 2 * dt) end
  else p.beside = 0.8 end
  if p.beside > 0 then holds = max(holds, (p.holds or holds) * 0.92) end
  p.slipIn = (p.slipIn or (style.slips or 90) * (0.4 + p.random())) - dt
  if p.slipIn < -3 then p.slipIn = (style.slips or 90) * (0.5 + p.random()) end
  local grip = holds * style.corner * (1 - ease * (1 - M.EASE.corner)) * (1 + 0.05 * push) * (1 - M.SHIFTED * min(2, abs(p.shift))) -- beside the racing line the bend is tighter, and there is somebody next to him
  if p.slipIn < 0 and not o.honest then grip = grip * 1.07 end -- a mistake now and then: too late on the brakes
  local stops_ = 9.81 * holds * (style.brakes or 0.8) * (1 - 0.1 * ease)
  local speed, need = cornerSpeed(r, nose + v * 0.06, v, grip, stops_ / 9.81)
  speed = min(TOP, speed)
  if speed == TOP then p.why = 'free' else p.why = 'bend' end
  local crest = r:crestSpeed(nose, v)
  if crest < speed then speed, p.why = crest, 'crest' end
  local town = r:limitAt(s + v * 2) * style.town + style.plus
  if town < speed then speed, p.why = max(town, v - 2), 'town' end
  -- the back comes round, or he was hit: first straight again, then fast again
  local slide = abs(me.slide or 0)
  if slide > 0.2 and v > 8 then p.wild, p.calmTo = 1, max(8, v * 0.8) elseif p.wild then
    p.wild = p.wild - dt
    p.calmTo = (p.calmTo or v) + 5 * dt
    if p.wild <= 0 then p.wild = nil end
  end
  if p.wild and p.calmTo < speed then speed, p.why = p.calmTo, 'slide' end
  -- wheels beside the road: grass holds half as much, so slower, and gently back
  if over > 0.8 then
    local slow = max(9, 24 - over * 3)
    if M.SOFT > 0 and over < 3 and v > 14 then slow = max(slow, v - 1.2) end -- off the gas, and gently back onto it
    if slow < speed then speed, p.why = slow, 'verge' end
  end
  local other = speed < v and p.why ~= 'bend' and p.why ~= 'free' and v - speed or 0 -- m/s he is too fast for something that is no bend
  p.free = speed
  if ease > 0 then speed = min(speed, max(16, v + 5 - (5 - M.EASE.pull) * ease)) end -- the pedals follow the distance to the wanted speed: this is less than full throttle
  if o.top and o.top < speed then speed, p.why = max(0, o.top), 'told' other = max(other, v - speed) end

  -- The plan, a few times a second. In between he drives it
  local plan, q, mine = p.plan, p.q, p.mine
  local base = r:raceAt(s)
  -- how he moves: m to the side of his line for each m along it. By the way the car goes, not by where its nose points
  local flows = not p.back and v > M.WAY.from
  local drift, turns = 0, 0 -- turns: rad/s, + = to the right
  if v > 3 and p.hx and dt > 0 then
    p.turns = (p.turns or 0) + (clamp((me.dy * p.hx - me.dx * p.hy) / -dt, -1.5, 1.5) - (p.turns or 0)) * min(1, 12 * dt)
    turns = p.turns
  else p.turns = 0 end
  p.hx, p.hy = me.dx, me.dy
  if flows then
    local x1, y1 = r:at(s - 5, r:raceAt(s - 5))
    local x2, y2 = r:at(s + 5, r:raceAt(s + 5))
    local tx, ty = x2 - x1, y2 - y1
    local side, along = me.dx * ty - me.dy * tx, me.dx * tx + me.dy * ty
    drift = clamp(side / max(0.1, along) + clamp(me.slide or 0, -0.3, 0.3), -0.4, 0.4)
  end
  if not p.laid or abs(p.shift + base - l) > 3 then -- thrown off it: from where he is now
    local edge = r:halfAt(s) - 1.15
    p.shift, plan.n, p.laid, p.thinkIn = clamp((v > 14 and clamp(l, -edge, edge) or l) - base, -7, 7), 0, true, 0
  end
  plan.age = plan.age + dt
  p.thinkIn = p.thinkIn - dt
  if plan.n > 0 then
    local to = plans.offAt(plan, s)
    p.shift = p.shift + clamp(to - p.shift, -3.4 * dt, 3.4 * dt)
  else -- nobody there: back to the racing line, or in front of the player
    local rate = clamp(v * 0.14, 0.6, M.BACK) * dt
    p.shift = p.shift + clamp(p.cover - p.shift, -rate, rate)
  end
  -- where he thinks he is comes slowly after where he is: a plan made from every little slide goes along with it, and he ran wide in bends
  if flows then p.shift = p.shift + (clamp(l - base, -9, 9) - p.shift) * min(1, M.WAY.sees * dt) end
  if p.thinkIn <= 0 then
    p.thinkIn = THINK
    if r.near then r:open(s, v, p.list, n, s + plans.sight(r, s, l, 300) + (style.sees or 15), style.plan.meet) end
    local near = false -- anybody to think about?
    for i = 1, n do
      local c = p.list[i] -- who is met in 7 s at the earliest is no reason to leave the best line
      if not c.follows and (c.s - s < 45 + v or c.s - s < (v - c.v) * 7 or c.crossing and c.s - s < v * 5 + 40) then near = true break end
    end
    local straight = v > 10 -- only there he covers his line: in a bend he needs the best one
    for k = 0, 5 do if plans.bendAt(r, floor((s + v * 0.6 * k) / plans.GRID), routes.raceLine) * v * v > 2.5 then straight = false break end end
    if not straight then p.cover = 0 end
    if o.cover and straight and not near and abs(p.shift) < 0.8 then cover(p, r, me, him, base, THINK) elseif near then p.cover, p.coverIn = 0, max(p.coverIn - THINK, 1) end
    -- behind somebody he cannot pass he sits half a car to the side and has a look
    local peek = 0
    if plan.by and p.waits and p.waits > 0.8 and r:twoWay(s) then
      local own1 = r:ownAt(s)
      peek = clamp(own1 + me.width * 0.5 + 0.15 - base, -1.2, 0)
    end
    if near then
      mine.s, mine.l, mine.v, mine.length, mine.width = s, l, v, me.length, body(me.width)
      q.off, q.rest, q.corner, q.grip, q.pull, q.push, q.line = p.shift, peek, grip, me.grip or 1, o.pull, push, routes.raceLine
      q.spare = p.spare and p.spare > 0 and M.SPARE or 0
      q.slope = plan.n > 0 and (plans.offAt(plan, s + 4) - plans.offAt(plan, s)) / 4 or 0
      p.limit = p.limit or function(at) return min(TOP, p.way:limitAt(at) * p.style.town + p.style.plus) end
      p.way, q.limit = r, p.limit
      plans.search(plan, r, mine, p.list, n, style.plan, q)
    else plan.n, plan.cap, plan.by, plan.cross = 0, nil, nil, nil end
    p.waits = plan.by and plan.by.v > 1 and (p.waits or 0) + THINK or 0
    if plan.n > 0 and near then follow(p, r, me, n) else p.passing = nil end
    if plan.n > 0 then p.wish = plans.offAt(plan, s + max(8, v * 1.5)) else p.wish = p.cover end
  end
  local behind = 0 -- m/s2 he has to lose for whoever is in front
  local by = plan.by
  local capped = plan.cap and plan.cap < speed
  p.capped = capped and (p.capped or 0) + dt or 0
  if capped and p.capped < M.SURE and by and v > 8 then
    local vc = max(0, by.v)
    if (v > vc and (v - vc) ^ 2 / (2 * max(plan.bump - s, 1.5)) or 0) < M.URGENT then capped = false end
  end
  if capped then
    speed, p.why = plan.cap, 'traffic'
    if by and v > plan.cap then
      local vc = max(0, by.v)
      local gap = plan.bump - s
      behind = max(v - plan.cap - 1, v > vc and by.v > -1.5 and (v - vc) ^ 2 / (2 * max(gap, 1.5)) or 0)
    end
  end
  -- Bumper to bumper with somebody who stands, and no way past in the plan: now the driver in the car has to wriggle out, he can do that
  local jam = not p.back and v < 2.5 and plan.cap and plan.cap < 2 and plan.by and abs(plan.by.v) < 1.5
  p.jam = jam and (p.jam or 0) + dt or max(0, (p.jam or 0) - (v > 2.5 and 2 or 0.3) * dt)
  p.spare = p.jam > M.STUCK and 4 or max(0, (p.spare or 0) - dt) -- once begun he finishes it
  local spare = p.spare > 0 and M.SPARE or 0
  local function verge(at) local a, b = r:vergeAt(at) return a < 0 and a or max(a, spare), b < 0 and b or max(b, spare) end
  local out = p.jam > (p.shut and M.SHUT or 8)
  if out then speed = max(speed, 3.5) end
  -- Nose to nose, or no way past from so close: back a few metres, then there is room to go round
  p.backIn = max(0, (p.backIn or 0) - dt)
  if p.back then
    p.back = p.back - dt
    if p.backFrom and p.backFrom - s > p.backBy then p.back = min(p.back, 0) end -- enough room to go round
    if p.back <= 0 and (me.speed > -0.4 or p.back < -1.5) then p.back, p.backIn, p.jam, p.laid, p.thinkIn = nil, 5, 0, false, 0 end
  elseif jam and p.backIn == 0 and p.jam > 1.2 and plan.by.s - s < plan.by.reach + 4 then
    local free = true
    for i = 1, n do
      local c = p.list[i]
      if c.s < s and s - c.s < (c.long + me.length) * 0.5 + 6 and abs(c.l - l) < 2.6 then free = false end
    end
    p.shut = not free
    if free then p.back, p.backFrom, p.backBy = 3, s, plan.by.reach + 10 - (plan.by.s - s) end
  end
  -- over a junction while others cross it: with a look, and so that he can still stop
  local joint = plan.n > 0 and plan.cross
  if joint and joint > s then
    -- his way through is worked out already, behind the one or in front of him: he only takes the edge off. Without one: ready to stop
    local clear = (plan.danger or 1) < 0.05 and not plan.yields
    local look_ = sqrt((clear and M.CLEAR or style.plan.cross) ^ 2 + 2 * M.JOINT * max(0, joint - s - 12))
    if look_ < speed then speed, p.why = look_, 'junction' other = max(other, v - look_) end
  end
  -- The driver in the car is told only about those the plan does not clear. Told about everybody he takes them straight on, sees somebody come
  -- right at him round every bend and swerves: two heads at one wheel.
  local wait = p.wait
  for k in pairs(wait) do wait[k] = nil end
  for i = 1, n do
    local c = p.list[i]
    local gap = c.s - s
    local reach, side = (c.long + me.length) * 0.5, (c.wide + body(me.width)) * 0.5
    local closing = v - c.v
    local free = gap - reach
    local meet = free > 0 and (closing > 0.5 and free / closing or 99) or 0
    local at = c.v < -2 and s + v * meet or c.s
    local edge, left, right = max(0, r:halfAt(at) - 1.15), verge(at)
    local line_ = clamp(r:raceAt(at) + (plan.n > 0 and plans.offAt(plan, at) or p.shift), -edge - left, edge + right)
    local air, now = abs(line_ - c.l - plans.gives(c, meet, style.plan.trust or 0)) - side, abs(l - c.l) - side
    if out then break end
    if c.follows or c.crossing and meet > 1.2 or air > 0.12 and (meet > 0.8 or now > 0.05) then wait[c.who] = true
    elseif c.v > (plan.cap and -1.5 or 1.5) and free > 1.5 and closing * closing / 2 / free < 6 then wait[c.who] = true -- stays behind it, and can
    elseif c.v < -2 and meet > 1.6 then wait[c.who] = true end
  end
  if p.lost > 0 then speed = min(speed, 12) end -- beside the road: back to it first

  -- where to: along his line, coming back to it from where he is
  local half = r:halfAt(nose)
  -- With others around the plan changes several times a second: a hand that follows all of that closely throws the car from side to side
  p.busy = clamp((p.busy or 0) + (plan.n > 0 and (plan.by or abs(p.shift) > 0.3) and 4 or -0.7) * dt, 0, 1)
  local ahead = max(min(NEAREST, 3.6 + v * 0.6), v < 11 and v * 0.72 or aimAhead(v, p.busy))
  local blend = clamp(v * (plan.n > 0 and 0.95 or 1.3), 8, 60)
  local E, EH, e0, late, start = p.E, 1, 0, 0, 0
  if flows then
    if not E then E = {} p.E, p.wayP, p.wayW, p.wayLo, p.wayHi, p.wayK = E, {}, {}, {}, {}, {} end
    late = M.WAY.late
    local sx = s + v * late
    local at_ = 1
    -- how much his line itself bends to the right here
    local _, _, _, ax, ay = routes.raceLine(r, s - 6)
    local _, _, _, bx, by = routes.raceLine(r, sx + 6)
    local own_ = atan2(ay * bx - ax * by, ax * bx + ay * by) / (12 + v * late)
    start = sx - nose
    local P, W, lo, hi, n_ = p.wayP, p.wayW, p.wayLo, p.wayHi, smooth.N
    EH = max(1.5, v * 0.09)
    local K = p.wayK
    local _, _, _, kx, ky = routes.raceLine(r, sx - EH * 0.5)
    for i = 0, n_ - 1 do
      local _, _, _, x_, y_ = routes.raceLine(r, sx + (i + 0.5) * EH)
      K[i] = atan2(ky * x_ - kx * y_, kx * x_ + ky * y_) * EH
      kx, ky = x_, y_
    end
    for i = 1, n_ do
      local at = sx + i * EH
      local h, on = max(0, r:halfAt(at) - 1.15), r:raceAt(at)
      local left, right = verge(at)
      lo[i], hi[i] = min(-h - left - on, 0), max(h + right - on, 0)
      if plan.n > 0 then -- beside somebody the curve may not be a compromise
        while at_ < 12 and plan.S[at_] < at do at_ = at_ + 1 end
        if at_ <= 12 and plan.S[at_] >= at then
          local a, b = max(plan.A[at_ - 1], plan.A[at_]), min(plan.B[at_ - 1], plan.B[at_])
          if a <= b then lo[i], hi[i] = clamp(a, lo[i], hi[i]), clamp(b, lo[i], hi[i]) end
        end
      end
      P[i], W[i] = clamp(plan.n > 0 and plans.offAt(plan, at) or p.cover, lo[i], hi[i]), 1
    end
    -- alone he stays on the line, it is the fastest there is. Beside it, for somebody, the shortest way round them counts
    for i = 0, n_ - 1 do K[i] = K[i] * M.WAY.round * (M.WAY.by <= 0 and 1 or clamp(abs(P[max(1, i)]) / M.WAY.by, 0, 1)) end
    e0 = l - base + drift * v * late + 0.5 * (turns - own_ * v) * v * late * late
    drift = clamp(drift + (turns - own_ * v) * late, -0.4, 0.4)
    -- what the bend leaves of his tyres is what he may use to get over there
    local bend = max(plans.bendAt(r, floor(nose / plans.GRID), routes.raceLine), plans.bendAt(r, floor((nose + v * 0.6) / plans.GRID), routes.raceLine))
    local holds_ = grip * 9.81
    local left = sqrt(max(0, holds_ * holds_ - (bend * v * v) ^ 2))
    local far = abs(e0 - (plan.n > 0 and plans.offAt(plan, nose) or p.cover)) + abs(drift) * v * 0.5
    local long = clamp(sqrt(far / max(1, left * M.WAY.part)), M.WAY.least, M.WAY.most)
    p.long = (p.long or long) + (long - (p.long or long)) * min(1, 6 * dt)
    smooth.solve(E, P, W, lo, hi, e0, drift, max(4, p.long * v), EH, K)
  else p.long = nil end
  local function line(d)
    local at = nose + d
    if flows then
      local x = (d - start) / EH
      if x < 0 then return r:raceAt(at) + E[0] + drift * (d - start) end
      return r:raceAt(at) + smooth.at(E, x)
    end
    local h = max(0, r:halfAt(at) - 1.15)
    local off = p.shift
    if plan.n > 0 then off = plans.offAt(plan, at + (d > 0 and v * LEAD or 0)) + (p.shift - plans.offAt(plan, s)) * max(0, 1 - d / blend) end
    local left, right = verge(at)
    return clamp(r:raceAt(at) + off, -h - left, h + right)
  end
  local off = flows and l - base - (plan.n > 0 and plans.offAt(plan, s) or p.cover) or l - line(0)
  p.off = off
  local h, m = clamp(v * M.SPAN, 5, 24), -me.length * 0.5 - v * LATE
  local function bent(d)
    local x0, y0 = r:at(nose + d - h, line(d - h))
    local x1, y1 = r:at(nose + d, line(d))
    local x2, y2 = r:at(nose + d + h, line(d + h))
    local ax, ay, bx, by = x1 - x0, y1 - y0, x2 - x1, y2 - y1
    return abs(atan2(ay * bx - ax * by, ax * bx + ay * by)) / h
  end
  -- What he really drives can be tighter than the racing line, on the way back to it or beside somebody: slow enough for that too. And away from
  -- his line he needs some of the tyres to come back
  if v > 14 and not p.back then
    local stick = grip * 9.81 * min(M.ONLINE, M.ALL / style.corner) * (1 - M.BESIDE * clamp(abs(off) - 0.5, 0, 2))
    local stops, bite = 7 * min(1.3, grip), 0
    for i = 0, 5 do
      local d = v * 0.28 * i
      local k = bent(m + d)
      local all = careful(stick / max(k, 0.0005))
      local most = sqrt(all + 2 * stops * max(0, d - v * 0.15))
      if most < speed then speed, p.why = most, 'line' end
      bite = max(bite, (v * v - all) / (2 * max(d - v * 0.15, v * 0.35)))
    end
    -- the plan changes a few times a second, and each time its line has another kink for a moment: only what stays is worth the brakes
    p.bite = bite > (p.bite or 0) and (p.bite or 0) + (bite - (p.bite or 0)) * min(1, dt / M.STAYS) or bite
    need = max(need, p.bite)
    if p.why == 'line' then speed = max(speed, min(p.free or v, v - M.LIFT)) end -- off the throttle and a bit of brake: standing on them now would only turn him round
  end
  -- The plan jumps when it is made anew. His hands do not: the place he aims at goes over to the new one, and the faster he is, the calmer
  local aimed = line(ahead + (flows and v * late or 0))
  local aside = aimed - r:raceAt(nose + ahead + (flows and v * late or 0))
  if v > 14 and p.aside and M.HANDS > 0 and not flows then
    local most = M.HANDS * clamp(30 / v, 0.6, 1.5) * dt -- m/s to the side
    local to = p.aside + (aside - p.aside) * min(1, dt / M.SETTLE)
    to = clamp(to, p.aside - most, p.aside + most)
    aimed = aimed + to - aside
    aside = to
  end
  p.aside = aside
  cmd.x, cmd.y, cmd.z = r:at(nose + ahead + (flows and v * late or 0), aimed - (v > 3 and not flows and clamp(off * PULL, -1.2, 1.2) or 0))
  if not flows then p.more, p.asks = 0, nil end
  if flows then -- the bend from where he will be to there, asked for now
    local slip = clamp(me.slide or 0, -0.3, 0.3)
    local ux, uy = me.dx + me.dy * slip, me.dy - me.dx * slip
    local un = sqrt(ux * ux + uy * uy)
    ux, uy = ux / un, uy / un
    local half_, all_ = turns * late * 0.5, turns * late
    local mx, my = ux + uy * half_, uy - ux * half_
    local fx, fy = ux + uy * all_, uy - ux * all_
    local fn = sqrt(fx * fx + fy * fy)
    local function to(x, y)
      local rx, ry = x - me.x - mx * v * late, y - me.y - my * v * late
      return 2 * (rx * fy - ry * fx) / fn / max(16, rx * rx + ry * ry)
    end
    local curve = to(cmd.x, cmd.y)
    -- one curve to a place far ahead cuts across the inside of a narrow bend that only starts on the way there: the place half as far tells
    local near = M.WAY.near * clamp((M.WAY.wide - v) / 10, 0, 1)
    if near > 0 then
      local hx, hy = r:at(nose + ahead * 0.5 + v * late, line(ahead * 0.5 + v * late))
      curve = curve + (to(hx, hy) - curve) * near
    end
    -- A car turns less than it is asked to, the faster the less: above 70 km/h half of it, in the recorded drives. Asked for the right bend again and again
    -- it ran wide in all of them, a little more every moment. So what was missing is asked for on top, until it comes
    local asks, holds_ = curve * v * v, grip * 9.81
    p.asks = (p.asks or asks) + (asks - (p.asks or asks)) * min(1, dt / late)
    -- Slowly, and from what was missing over a moment (calm): the driver in the car corrects as well, and the car answers after a dead time. Learning 3 from every
    -- moment the two pushed each other up, and he swung from side to side twice a second for half the race
    p.lack = (p.lack or 0) + (p.asks - turns * v - (p.lack or 0)) * min(1, dt / M.WAY.calm)
    local missing, more = p.lack, p.more or 0
    if abs(asks + more) < holds_ or more * missing < 0 then more = more + missing * M.WAY.learn * dt end
    if abs(asks) < 1.5 then more = more * max(0, 1 - 2 * dt) end
    p.more = clamp(more, -holds_ * 0.5, holds_ * 0.5)
    curve = curve + p.more / max(25, v * v)
    local far_ = max(6, sqrt((cmd.x - me.x) ^ 2 + (cmd.y - me.y) ^ 2) - v * late)
    local side = clamp(curve * far_ * far_ * 0.5, -far_ * 0.9, far_ * 0.9)
    local along = sqrt(far_ * far_ - side * side)
    cmd.x, cmd.y = me.x + ux * along + uy * side, me.y + uy * along - ux * side
  end
  -- He steers in one curve to where he aims. In a narrow bend that curve runs inside his line, over the middle of the road, before he is there:
  -- then he aims further out by that much
  if v > 3 and not p.back and not flows then
    local mx, my = r:at(nose + ahead * 0.5, line(ahead * 0.5) - clamp(off * PULL, -1.2, 1.2))
    local function beside(x, y) return (x - me.x) * -me.dy + (y - me.y) * me.dx end
    local a = beside(cmd.x, cmd.y)
    local cut = a * 0.25 - beside(mx, my)
    cut = clamp(cut * M.CUT, -M.CUTS, M.CUTS) * clamp((M.CUTTO - v) / 6, M.CUTFAST, 1)
    if cut * a > 0 then cmd.x, cmd.y = cmd.x + me.dy * cut, cmd.y - me.dx * cut end
  end
  local path = p.path
  for i = #path, 1, -1 do path[i] = nil end
  local from, to = max(4, ahead * 0.6), clamp(v * 1.5 + 9, 14, 75)
  local step = max(5, (to - from) / 6)
  for d = from, to, step do
    local t = d / blend
    local w = not flows and t < 1 and abs(off) < 6 and v > 8 and 1 - t * t * (3 - 2 * t) or 0
    local x, y = r:at(nose + d, line(d) + off * w)
    path[#path + 1] = x
    path[#path + 1] = y
  end
  local road = p.road
  local x, y, _, dx, dy = r:at(nose, 0)
  road[1], road[2], road[3], road[4], road[5], road[6], road[7], road[8] = x, y, dx, dy, half, half, verge(nose)

  -- the cars he could touch, for the driver in the car
  local cars, m = p.cars, 0
  local reach = 30 + v * 2
  local function add(c)
    if c.id == me.id or m >= 60 then return end
    local rx, ry = c.x - me.x, c.y - me.y
    local a = rx * me.dx + ry * me.dy
    if a > -15 and a < reach and abs(rx * me.dy - ry * me.dx) < 14 then
      cars[m + 1], cars[m + 2], cars[m + 3], cars[m + 4], cars[m + 5], cars[m + 6] = c.x, c.y, c.dx, c.dy, c.speed, c.length or 4.6
      m = m + 6
    end
  end
  for i = 1, #others do if not wait[others[i]] then add(others[i]) end end
  if him and not wait[him] then add(him) end
  for i = #cars, m + 1, -1 do cars[i] = nil end

  if p.back then
    speed, p.why = p.back > 0 and -4 or 0, 'backing up' -- and stand before the next gear
    -- Straight back as he stands: he is half turned out already. Going back onto his line he stood behind the same car again
    local _, _, _, rx, ry = r:at(s, 0)
    local edge = max(0.5, half - 1.3)
    local side = clamp(l - 14 * (me.dx * ry - me.dy * rx), -edge, edge)
    cmd.x, cmd.y, cmd.z = r:at(max(0, s - 14), clamp(r:raceAt(s), -half, half))
    for i = #path, 1, -1 do path[i] = nil end
  end
  if p.back or out or v < 6 then p.brakes, cmd.slow = nil, -1 -- walking pace: the driver in the car does it by the speed
  else cmd.slow = stepOn(p, max(need, other, behind), stops_, behind > need and M.FOLLOW or M.FROM + M.LATER * clamp((v - 45) / 15, 0, 1)) end
  if M.SOFT > 0 and over > 0.3 and over < 3 and v > 14 and not p.back and behind < 5 and cmd.slow > M.SOFT then
    cmd.slow, speed = M.SOFT, max(speed, v - 3)
  end
  cmd.speed, cmd.cars, cmd.path, cmd.road = speed, cars, path, road
  return cmd
end

return M
