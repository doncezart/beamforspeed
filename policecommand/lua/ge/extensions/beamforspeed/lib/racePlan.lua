-- How a rival gets through the traffic: a plan and not a reflex. He looks about 11 s ahead, tries out in his head every way to drive there (left
-- of this one, right of that one, through the middle, or wait), takes the best one and stays with it. The plan is a line beside the racing line;
-- racePilot.lua drives along it. Several cars in a row come out as one manoeuvre, because swinging back in between costs him more than staying out.
-- Plain maths and no game calls. s and l as in raceRoute.lua, off = metres to the right of the racing line.

local M = {}

local sqrt, abs, min, max, floor, huge, atan2 = math.sqrt, math.abs, math.min, math.max, math.floor, math.huge, math.atan2
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local DT, STEPS = 0.5, 22      -- s per step, and how many
local CELL, REACH = 0.6, 12    -- m between two lines, and so many of them to each side
local WIDTH = REACH * 2 + 1
local GRID = 8                 -- m between two places where the possible speed is worked out
local EDGE = 1.15              -- m from the middle of his car to the edge of the road
local VERGE, SOFT = 0.3, 0.3  -- what a second with the wheels beside the road costs him, and every m further out
local BRAKE = 6.5              -- m/s2 he plans to brake with for somebody in front, on a dry road
M.LEAD = 0.3                      -- s: the car leans into a turn before the plan has it there. So nobody pulls out right behind the tail of one who comes
M.BOTH = 0.8                      -- a tyre that turns cannot brake as well: how much of that he counts on when somebody is in front of him in a bend
local HIT = 60                 -- what a crash costs in the plan
M.DT, M.STEPS = DT, STEPS
M.NEAR = 0.2                   -- m of air that is the very least
M.FAST = 0.006                 -- m of air more for every m/s he is faster than the other one

-- kinds of drivers: gap = m of air beside a car, meet = s of room to somebody who comes towards him, hurry = what a lost second costs,
-- brave = how little he minds the other side, hold = s and m he stays behind a car he cannot pass yet, cross = m/s over a junction with cars crossing,
-- blind = what a second on the other side costs him where he cannot see whether somebody comes,
-- pass = what it is worth to him to have one more behind him, trust = how much he counts on others moving over to their edge when he comes:
-- they do, see seesPlayer() in trafficmind.lua. stubborn = how much better waiting has to be before he lets others go first
M.STYLES = {
  calm = {gap = 0.5, meet = 0.6, hurry = 2.8, brave = 1.2, holdS = 0.25, holdM = 3, cross = 13, blind = 1.1, pass = 2.6, trust = 0.6, stubborn = 0.2},
  wild = {gap = 0.3, meet = 0.35, hurry = 3.6, brave = 1.8, holdS = 0.15, holdM = 2, cross = 18, blind = 0.4, pass = 4.5, trust = 0.8, stubborn = 0.8},
}

---------------------------------------------------------------------------------------------------
-- What the road is like
---------------------------------------------------------------------------------------------------

-- how much the racing line bends at a place, 1/m. Worked out once per place as soon as the line is laid
local function bendAt(r, i, line)
  local known = r.bent
  if not known then known = {} r.bent = known end
  local b = known[i]
  if b then return b end
  local s = i * GRID
  local _, _, _, ax, ay = line(r, s - 9)
  local _, _, _, bx, by = line(r, s + 9)
  b = atan2(ax * by - ay * bx, ax * bx + ay * by) / 18
  r.swings = r.swings or {}
  r.swings[i] = b -- the same with its side, + = to the left
  b = abs(b)
  if r.sweeps >= 90 then known[i] = b end
  return b
end
M.bendAt, M.GRID = bendAt, GRID
M.TIGHT, M.ACROSS = {16, 1.6}, 1 -- m more air between two cars that meet in a bend, for 1/m of bend, and m at most; and the part of it that is a must
M.OUTSIDE = 0.7
M.BUSY = 0.4
M.OFF = 0.02 -- how much slower a bend is for each m beside the racing line

-- where others may come from the side: s of the junctions
local function junctions(r)
  if r.joints then return r.joints end
  local list = {}
  for k = 2, #r.nodes - 1 do
    local ways = 0
    for _, edge in pairs(r.net.graph[r.nodes[k]] or {}) do if (edge.drivability or 1) >= 0.5 then ways = ways + 1 end end
    if ways > 2 and r.nodeS[k] then list[#list + 1] = r.nodeS[k] end
  end
  r.joints = list
  return list
end

-- how far he can see along the road, m: up to where the straight line to it leaves the road by more than a verge, or a crest hides it
local function sight(r, s, l, far)
  local x0, y0, z0 = r:at(s, l)
  local d = 40
  while d < far do
    local x1, y1, z1 = r:at(s + d, 0)
    local ex, ey = x1 - x0, y1 - y0
    local len = max(1, sqrt(ex * ex + ey * ey))
    for k = 1, 3 do
      local f = k * 0.25
      local mx, my, mz = r:at(s + d * f, 0)
      local side = abs((mx - x0) * ey - (my - y0) * ex) / len
      if side > r:halfAt(s + d * f) + 7 or mz > z0 + (z1 - z0) * f + 1.3 then return d - 15 end
    end
    d = d + 30
  end
  return far
end
M.sight = sight

---------------------------------------------------------------------------------------------------
-- Everybody else: where they will be
---------------------------------------------------------------------------------------------------

-- list: {s, l, v (along the road), w (across it), wide, long, keep}. Fills c.at[0..STEPS], where it is at every step
-- how far to the side it still goes to make room, in t seconds from now
local function gives(c, t, trust)
  if not c.gives then return 0 end
  local room = (c.half - c.wide * 0.5 - 0.15) * (abs(c.l) > 0.4 and (c.l < 0 and -1 or 1) or c.v < 0 and -1 or 1) - c.l
  return room * c.l < 0 and 0 or room * trust * clamp((t - 0.6) / 1.2, 0, 1)
end
M.gives = gives

-- Somebody who comes to this road from the side lets him go first, as long as he still can: he stops at the edge. Each car that drove anywhere on a side
-- road counted as one that crosses, and he braked from 130 to 70 for people who were only coming up to their stop line (owner's recordings)
M.YIELDS = 3 -- m/s2 an ordinary driver brakes with at such a place
local function halts(c)
  if not c.yields or c.l * c.w >= 0 then return end
  local at = c.half + c.wide * 0.5 + 0.3
  local room = abs(c.l) - at
  return room > 0 and c.w * c.w < 2 * M.YIELDS * room and (c.l < 0 and -at or at) or nil
end
local function across(c, t) -- where it is beside the middle of the road in t seconds
  local l = c.l + c.w * t
  if c.halt then return c.l > 0 and max(c.halt, l) or c.l <= 0 and min(c.halt, l) end
  return l
end
local function meets(c, me) -- is it on the road when he gets there?
  if c.halt then return false end
  local w, v, half = abs(c.w), max(me.v, 3), c.half + c.wide * 0.5
  local gap, reach = c.s - me.s, (c.long + me.length) * 0.5
  local come = c.l * c.w < 0
  local into, out = come and max(0, abs(c.l) - half) / w or 0, (come and abs(c.l) + half or max(0, half - abs(c.l))) / w
  if not come and abs(c.l) > half then return false end
  return (gap + reach) / v + 0.8 > into and (gap - reach) / v - 0.8 < out
end

local order = {}
local function foresee(list, n, me, r, trust)
  for i = #order, 1, -1 do order[i] = nil end
  for i = 1, n do
    local c = list[i]
    local at = c.at or {}
    c.at = at
    for k = 0, STEPS do at[k] = c.s + c.v * DT * k end
    c.crossing = abs(c.w) > 2 and abs(c.w) > abs(c.v) * 0.7
    c.halt = c.crossing and halts(c) or nil
    c.ahead = c.v > -1 and not c.crossing and not c.follows
    c.reach = (c.long + me.length) * 0.5 -- bumper to bumper
    c.side = (c.wide + me.width) * 0.5   -- flank to flank
    -- and to the side: an ordinary driver moves over to his edge when somebody comes flying. Not in the next moment, so what counts there is where he is now
    local side = c.lat or {}
    c.lat = side
    for k = 0, STEPS do side[k] = c.l + gives(c, k * DT, trust) end
    order[i] = c
  end
  table.sort(order, function(a, b) return a.s < b.s end)
  -- nobody drives through the one in front: a queue at a light stays a queue
  for i = n - 1, 1, -1 do
    local c = order[i]
    if c.v > 0.5 and not c.crossing then
      for j = i + 1, min(n, i + 5) do
        local d = order[j]
        if d.v < c.v and d.v > -0.5 and abs(d.l - c.l) < 1.7 and not d.crossing then
          local room = (d.long + c.long) * 0.5 + 2
          for k = 0, STEPS do c.at[k] = min(c.at[k], max(c.s, d.at[k] - room)) end
          break
        end
      end
    end
  end
  for i = 2, n do
    local c = order[i]
    if c.v < -0.5 and not c.crossing then
      for j = i - 1, max(1, i - 5), -1 do
        local d = order[j]
        if d.v > c.v and d.v < 0.5 and abs(d.l - c.l) < 1.7 and not d.crossing then
          local room = (d.long + c.long) * 0.5 + 2
          for k = 0, STEPS do c.at[k] = max(c.at[k], min(c.s, d.at[k] + room)) end
          break
        end
      end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- The search
---------------------------------------------------------------------------------------------------

local cost, posS, posV, from, caps, who, risk = {}, {}, {}, {}, {}, {}, {}
for k = 0, STEPS do cost[k], posS[k], posV[k], from[k], caps[k], who[k], risk[k] = {}, {}, {}, {}, {}, {}, {} end
local fast = {}

function M.new() return {S = {}, O = {}, V = {}, age = 99, n = 0} end

-- where the plan has him beside the racing line at s. nil: past its end
function M.offAt(plan, s)
  local S, O, n = plan.S, plan.O, plan.n
  if n < 1 then return 0 end
  if s <= S[0] then return O[0] end
  for k = 1, n do
    if s < S[k] then return O[k - 1] + (O[k] - O[k - 1]) * (s - S[k - 1]) / max(0.01, S[k] - S[k - 1]) end
  end
  return O[n]
end

-- Works out a new plan, into the same table.
-- me: {s, l, v, length, width}. q: {off = m beside the racing line where he drives now, slope = how that changes per m, rest = where he would like to
-- be when nothing is on (0 = the racing line), corner = grip he dares to use, grip, pull = hp per tonne, limit = function(s) m/s at most,
-- push = 0..1 how badly he wants to catch up, line = routes.raceLine}
-- plan.cap: m/s for whoever is in front right now, or nil. plan.cost
function M.search(plan, r, me, list, n, style, q)
  local grip = clamp(q.grip or 1, 0.3, 1.7)
  local brake = BRAKE * min(1.25, grip)
  local hurry = style.hurry * (1 + 0.3 * (q.push or 0))
  local gapWish = style.gap * (1 - 0.15 * (q.push or 0))
  local s0, v0 = me.s, max(me.v, 0)
  foresee(list, n, me, r, style.trust or 0)
  local spare = q.spare or 0 -- m beside the road he may use: stuck behind somebody who stands he takes the pavement, and minds his paint less
  local NEAR, FAST = spare > 0 and 0.05 or M.NEAR, M.FAST

  -- how fast the road lets him go
  local first = floor(s0 / GRID)
  local last = max(first + 2, min(first + 75, floor(r.length / GRID) + 1))
  for i = first, last do
    local b = bendAt(r, i, q.line)
    local v = b > 0.002 and sqrt(9.81 * q.corner / b) or 90
    fast[i - first] = min(v, q.limit(i * GRID))
  end
  for i = last - first - 1, 0, -1 do fast[i] = min(fast[i], sqrt(fast[i + 1] ^ 2 + 2 * 8 * min(1.4, grip) * GRID)) end
  local count = last - first
  local beside = clamp(me.l - r:raceAt(s0) - q.off, -2.5, 2.5)
  local watts = 745.7 * 0.75 * (q.pull or 200) / 1000

  -- somebody he cannot see yet may come round the bend: he counts on one
  local seen = s0 + sight(r, s0, me.l, 420)
  local unseen = min(r:limitAt(seen), 20)
  local joints = junctions(r)
  local cross -- where the nearest one goes across
  for i = 1, n do local c = list[i] if c.crossing and c.s > s0 and c.s < (cross or huge) and meets(c, me) then cross = c.s end end

  local hold = plan.n > 0 and (plan.age < 2 and 0.55 or 0.15) or 0
  local rest = q.rest or 0
  -- yields = he lets those go first who come towards him or across. Without it he goes, and is out of their way in time
  local function try(yields)
    local c0, s_0, v_0, f0 = cost[0], posS[0], posV[0], from[0]
    for i = 1, WIDTH * 5 do c0[i] = nil end
    local slide = clamp(floor((q.slope or 0) * v0 * DT / CELL + 0.5), -2, 2)
    local j0 = clamp(floor(q.off / CELL + 0.5), -REACH, REACH)
    local start = (j0 + REACH) * 5 + slide + 3
    c0[start], s_0[start], v_0[start], f0[start], risk[0][start] = 0, s0, v0, 0, 0

    for k = 0, STEPS - 1 do
      local ca, sa, va = cost[k], posS[k], posV[k]
      local cb, sb, vb, fb, pb, wb = cost[k + 1], posS[k + 1], posV[k + 1], from[k + 1], caps[k + 1], who[k + 1]
      local ra, rb = risk[k], risk[k + 1]
      for i = 1, WIDTH * 5 do cb[i] = nil end
      local time = k * DT
      for at = 1, WIDTH * 5 do
        local before = ca[at]
        if before then
          local j, m = floor((at - 1) / 5) - REACH, (at - 1) % 5 - 2
          local s, v = sa[at], va[at]
          local f = clamp((s + v * 0.25) / GRID - first, 0, count - 0.01)
          local fi = floor(f)
          local free = fast[fi] + (fast[fi + 1] - fast[fi]) * (f - fi)
          free = free * (1 - M.OFF * min(2, abs(j * CELL)))
          local want = free >= v and min(free, v + min(6 * min(1.2, grip), watts / max(v, 9)) * DT) or max(free, v - 7 * grip * DT)
          local half = r:halfAt(s)
          local edge = max(0, half - EDGE)
          local left, right = r:vergeAt(s)
          left, right = left < 0 and left or max(left, spare), right < 0 and right or max(right, spare)
          local here = clamp(r:raceAt(s) + (k == 0 and q.off or j * CELL), -edge - left, edge + right)
          local soft = abs(here) + me.width * 0.5 - half
          if soft > 0.3 then want = min(want, max(23 - 3 * soft, v - 5 * grip * DT)) end
          local slack = beside * 0.55 ^ k -- m he is still beside his line
          here = here + slack
          local tight = bendAt(r, first + fi, q.line) -- two cars that meet in a narrow corner stand across the road and need more of it
          local busy = v > 14 and min(1, tight * v * v / (9.81 * q.corner)) * M.BUSY or 0 -- the tyres have enough to do in a fast bend: no swerving there without need
          local eased = 1 -- of the brakes, on the way to somebody ahead
          if v > 12 and M.BOTH > 0 then
            local ahead = min(count, fi + floor(v * 0.8 / GRID) + 1)
            local used = min(0.95, (tight + bendAt(r, first + ahead, q.line)) * 0.5 * v * v / (9.81 * q.corner)) * M.BOTH
            eased = sqrt(1 - used * used)
          end
          tight = tight > 0.02 and min(M.TIGHT[2], tight * M.TIGHT[1]) or 0
          local most = v < 11 and 1 or 2 -- also from a standstill, whatever the grip
          for m2 = max(-most, m - 1), min(most, m + 1) do
            local j2 = j + m2
            if j2 >= -REACH and j2 <= REACH then
              local off = j2 * CELL
              local s2 = s + (v + want) * 0.5 * DT
              local h2 = r:halfAt(s2)
              local e2 = max(0, h2 - EDGE)
              local raw = r:raceAt(s2) + off
              local left2, right2 = r:vergeAt(s2)
              left2, right2 = left2 < 0 and left2 or max(left2, spare), right2 < 0 and right2 or max(right2, spare)
              local l2 = clamp(raw, -e2 - left2, e2 + right2) + slack * 0.55
              if raw < e2 + right2 + 0.45 and raw > -e2 - left2 - 0.45 or abs(off) < abs(j * CELL) or j2 == j then
                local extra, cap, by, bad = 0, huge, 0, 0
                -- whoever is in front of him there: how fast he may be behind them
                for i = 1, n do
                  local c = list[i]
                  local d = c.at[k] - s
                  if d > 0 and d < 12 + v * 7 and not c.follows then
                    local gap = d - c.reach
                    local vc = (c.at[k + 1] - c.at[k]) / DT
                    if c.crossing then
                      local t = time + max(0, gap) / max(v, 3)
                      local t2 = t + 2 * c.reach / max(v, 3)
                      local a, b = across(c, t), across(c, t2)
                      if yields and min(a, b) < l2 + c.side + 2 and max(a, b) > l2 - c.side - 2 then
                        local x = sqrt(2 * brake * max(0, gap - 3))
                        if x < cap then cap, by = x, i end
                      end
                    elseif abs(l2 - c.lat[k]) < c.side + NEAR then
                      local x
                      if vc > -1.5 then
                        vc = max(0, vc)
                        -- behind one that stands, or is about to, there has to be room to pull out: the less the further out he is already
                        local stay = vc < 6 and 1 + 2.6 * (c.side + NEAR - abs(l2 - c.lat[k])) or 0
                        if m2 == 0 then stay = max(stay, vc < 1 and 0 or style.holdM + vc * style.holdS) else stay = vc < 6 and 1 or 1.5 end
                        gap = gap - stay
                        x = gap > 0 and sqrt(vc * vc + 2 * brake * eased * gap) or max(0, vc + max(-4, gap * 0.6))
                        if m2 ~= 0 and gap > 0 then -- pulling out: no faster than that he is beside it before he is there
                          local steps = 2 + floor((c.side + NEAR - abs(l2 - c.lat[k])) / (CELL * (v < 11 and 1 or 2)))
                          x = min(x, vc + gap / (steps * DT))
                        end
                      elseif yields then x = sqrt(2 * brake * max(0, gap - 4) * max(0.15, v / (v - vc))) else x = huge end
                      if x < cap then cap, by = x, i end
                    end
                  end
                end
                local v2 = want
                if cap < want then
                  v2 = max(cap, v - 7.5 * min(1, grip) * DT, 0)
                  s2 = s + (v + v2) * 0.5 * DT
                end
                -- a car goes sideways only as far as it rolls: 0.45 m for every m
                local rolls = m2 == 0 or v > 8 or k < 2 and v < 2 and v2 > 0.4 and abs(m2) == 1 or abs(m2) * CELL <= 0.45 * (s2 - s) + 0.1
                -- does he touch anybody on the way there?
                for i = 1, rolls and n or 0 do
                  local c = list[i]
                  if not c.follows then
                    local d0, d1 = c.at[k] - s, c.at[k + 1] - s2
                    local lo, hi = min(d0, d1), max(d0, d1)
                    if c.ahead and d0 >= -c.reach and d1 < -c.reach then extra = extra - style.pass end -- one less in front of him
                    local vc = (d1 - d0) / DT + (v + v2) * 0.5
                    local coming = vc < -2 and not c.crossing
                    local pad = coming and style.meet * (v2 - vc) or 1
                    local after = coming and ((l2 - here) * (c.lat[k + 1] - here) > 0 and M.LEAD * (v2 - vc) or 0) or 1.5
                    if lo < c.reach + pad and hi > -c.reach - after then
                      local his = c.crossing and across(c, time + DT * 0.5) or c.lat[k + 1] + (abs(c.w) > 0.6 and c.w * min(time, 1.5) or 0)
                      local side = c.side + (c.crossing and abs(c.w) * DT * 0.5 or 0)
                      local air = min(abs(here - his), abs(l2 - his))
                      if (here - his) * (l2 - his) < 0 then air = 0 end
                      air = air - side
                      local wish = (coming and c.own and l2 - me.width * 0.5 > r:ownAt(s2) and 0.35 or gapWish) + c.keep + (coming and tight or 0) + FAST * clamp(v2 - max(vc, 0) - 5, 0, 25)
                      -- round the outside of somebody who comes the other way, along the ditch: never. On his own side of them, or through the middle
                      if coming and vc < -5 and abs(c.lat[k]) > 1 and l2 * c.lat[k] > 0 and abs(l2) > abs(c.lat[k]) and lo < c.reach and hi > -c.reach then bad = bad + HIT * M.OUTSIDE end
                      if air < wish then
                        local real = lo < c.reach and hi > -c.reach
                        if real then
                          if air < NEAR + (coming and tight * M.ACROSS or 0) then bad = bad + HIT * (1.15 - time / 12) * (air < 0 and 1 or 0.3) else extra = extra + 6 * (wish - air) / wish * DT end
                        elseif air < NEAR then
                          if coming then bad = bad + 12 * (hi > -c.reach and 1 - max(0, lo - c.reach) / pad or 1) else extra = extra + 0.5 end
                        end
                      end
                    end
                  end
                end
                local out = abs(l2) + me.width * 0.5 - h2
                if out > 0.2 then extra = extra + (VERGE + SOFT * out) * DT end
                -- the other side of the road
                if r:twoWay(s2) then
                  local own1, own2 = r:ownAt(s2)
                  local over = max(own1 - l2, l2 - own2) + me.width * 0.5
                  if over > 0.35 and r:openAt(s2) < 0.6 then -- where the line itself is over there it was looked at already: Route:open()
                    extra = extra + (0.22 + 0.06 * min(over, 4)) / style.brave * DT
                    if s2 + style.meet * v2 > seen - unseen * (time + DT) then extra = extra + style.blind * DT end -- nobody knows what comes there
                    for i = 1, #joints do if abs(joints[i] - s2) < 14 + v2 * 0.25 then extra = extra + 0.7 / style.brave * DT break end end
                  end
                end
                local own = k == 0 and hold * 0.5 or hold
                extra = extra + abs(off - rest) * (q.back or 0.25) * DT + (own > 0 and k < 12 and own * min(1.5, abs(off - M.offAt(plan, s2))) * DT or 0)
                extra = extra + abs(m2) * (0.08 + busy) + abs(m2 - m) * (0.1 + busy) + (m == 0 and m2 ~= 0 and 0.45 or 0) + (m * m2 < 0 and 1 or 0)
                -- what he loses: in m, not as a part of what the road allows, or on a fast road nobody is worth passing
                local could = min(max(free, v), v0 + 20)
                extra = extra + hurry * DT * max(0, could - (v + v2) * 0.5) / clamp(could, 6, 30)
                local total = before + extra + bad
                if k == STEPS - 1 then total = total + hurry * 1.5 * max(0, could - v2) / clamp(could, 6, 30) end
                local to = (j2 + REACH) * 5 + m2 + 3
                local old = cb[to]
                if rolls and (not old or total - v2 * 0.03 < old - vb[to] * 0.03) then cb[to], sb[to], vb[to], fb[to], pb[to], wb[to], rb[to] = total, s2, v2, at, cap, by, ra[at] + bad end
              end
            end
          end
        end
      end
    end
    local best, bestCost = nil, huge
    for i = 1, WIDTH * 5 do local c = cost[STEPS][i] if c and c < bestCost then best, bestCost = i, c end end
    return best, bestCost
  end
  local before = plan.n > 0 and M.offAt(plan, s0 + v0 * 2) or 0
  local S, O, V = {}, {}, {} -- small, and a few times a second
  local cap, by
  local function keep(best)
    cap, by = nil, nil
    for k = STEPS, 1, -1 do
      S[k], O[k], V[k] = posS[k][best], (floor((best - 1) / 5) - REACH) * CELL, posV[k][best]
      if k <= 2 then
        local c = caps[k][best] + (k == 2 and 2 or 0)
        if c < (cap or 200) then cap, by = c, list[who[k][best]] end
      end
      best = from[k][best]
    end
  end
  local best, bestCost = try(false)
  local yields, danger = false, best and risk[STEPS][best] or huge
  if best then keep(best) end
  if danger > 0.8 then
    local other, otherCost = try(true)
    if other and otherCost + (plan.yields and 0 or 0.6) + (style.stubborn or 0) < bestCost then
      best, bestCost, yields, danger = other, otherCost, true, risk[STEPS][other]
      keep(best)
    end
  end
  -- the one in front is written down: the list is filled anew every moment, and the same place in it is somebody else then
  if by then
    local b = plan.whom or {}
    plan.whom = b
    b.s, b.l, b.v, b.reach, b.side, b.who, b.crossing, b.long, b.wide = by.s, by.l, by.v, by.reach, by.side, by.who, by.crossing, by.long, by.wide
    by, plan.bump = b, b.s - b.reach
  end
  plan.S, plan.O, plan.V, plan.cap, plan.by, plan.yields, plan.danger = S, O, V, cap, by, yields, danger
  if not best then plan.n, plan.cost = 0, huge return plan end
  S[0], O[0], V[0] = s0, q.off, v0
  -- round the corners of it
  local last_ = O[0]
  for k = 1, STEPS - 1 do
    local now = O[k]
    O[k] = (last_ + 2 * now + O[k + 1]) * 0.25
    last_ = now
  end
  for k = 1, STEPS do S[k] = max(S[k], S[k - 1] + 0.05) end
  -- Through the middle of a gap. The search only knows places 0.6 m apart, and in a narrow gap that is the difference between clean and a mirror gone
  local A, B = plan.A or {}, plan.B or {} -- how far to the left and right of his line there is room between them, for his way: smoothWay.lua
  plan.A, plan.B = A, B
  A[0], B[0] = -huge, huge
  for k = 1, best and 12 or 0 do
    local q0 = r:raceAt(S[k])
    local l, lo, hi = q0 + O[k], -huge, huge
    for i = 1, n do
      local c = list[i]
      if not c.follows and not c.crossing and abs(c.at[k] - S[k]) < c.reach + 1.5 + abs(c.v - (V[k] or 0)) * DT * 0.6 then
        if c.lat[k] < l then lo = max(lo, c.lat[k] + c.side + c.keep) else hi = min(hi, c.lat[k] - c.side - c.keep) end
      end
    end
    A[k], B[k] = lo + 0.1 - q0, hi - 0.1 - q0
    local wide = max(0, r:halfAt(S[k]) - 1.0)
    local left, right = r:vergeAt(S[k])
    left, right = left < 0 and left or max(left, spare), right < 0 and right or max(right, spare)
    local a, b = max(lo, -wide - left), min(hi, wide + right)
    if (lo > -huge or hi < huge) and b > a - 0.4 then
      local air = min(style.gap, (b - a) * 0.5)
      O[k] = clamp(l, min(a + air, b - air), max(a + air, b - air)) - q0
    end
  end
  plan.n, plan.cost, plan.cross, plan.seen = STEPS, bestCost, cross, seen
  if abs(M.offAt(plan, s0 + v0 * 2) - before) > 1 then plan.age = 0 end
  return plan
end

return M
