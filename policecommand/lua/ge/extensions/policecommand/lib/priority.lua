-- Which police car is the right one for what, and who lets whom past. A fast interceptor leads on a dry road, an off-road pickup
-- on a muddy one, a heavy truck is good behind the suspect and in the way of everybody else.
-- Plain maths and no game calls, so it can be tested outside BeamNG.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local abs, min, max = math.abs, math.min, math.max
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local NEUTRAL = {fast = 0.5, offroad = 0.4, heavy = 0.3} -- a car nobody has told us anything about
M.BETTER = 0.35      -- this much more pace is worth a manoeuvre: not for two cars of about the same kind
local BETWEEN = 3    -- s between two manoeuvres of the whole team
local AGAIN = 10     -- s before the same two do it again
local LONGEST = 7    -- s one of them may take

-- How well this car keeps up here, about 0 to 1.
-- where: grip (1 = dry road), offRoad (the chase has left the road), bend (0 = straight, 1 = one bend after the other)
function M.pace(u, where)
  local p = u.power or NEUTRAL
  local loose = where.offRoad and 1 or clamp((0.6 - (where.grip or 1)) / 0.25, 0, 0.8) * 0.5 -- snow and mud: all four wheels count
  local road = p.fast * (1 - 0.3 * (where.bend or 0)) + 0.1 - 0.25 * p.heavy
  local v = road * (1 - loose) + p.offroad * loose
  if u.broken then v = v - 0.6 end
  if u.trapped then v = v - 0.4 end
  if u.lame then v = v - 0.8 end
  return v - 0.4 * clamp(u.damage or 0, 0, 1)
end

-- how many seconds this car is worth more (or less) than an average one in this place. For Team:cost
function M.bonus(u, slot, where)
  if not u.power then return 0 end
  local kind = slot:match('^%a+')
  if kind == 'front' or kind == 'side' then return 5 * (M.pace(u, where) - 0.5) end
  if kind == 'rear' or kind == 'ram' or kind == 'pit' then return 2.5 * (u.power.heavy - 0.3) end
  return -M.pace(u, where) * 0.9 * (tonumber(slot:match('%d+')) or 1) -- in the queue the quick ones go first
end

-- Who has to let whom past right now? list: running manoeuvres {slow, fast, side, time}, kept by the team.
-- s = metres along the path (the suspect is at 0). straight(s) says whether the road is straight enough there. wide: metres of road
-- Returns a new manoeuvre if one starts.
function M.giveWay(list, units, where, wide, straight, time, dt)
  for i = #list, 1, -1 do
    local y = list[i]
    y.time = y.time + dt
    local a, b = y.slow, y.fast
    local past = b.s > a.s + (a.length + b.length) * 0.5 + 1
    if past or y.time > LONGEST or a.out or b.out or a.solo or b.solo or b.s < a.s - 45 or a.s > -9 then
      y.done, a.yields, b.overtakes = past, nil, nil
      table.remove(list, i)
    end
  end
  if list[1] or time - (list.last or -99) < BETWEEN then return end -- one at a time
  for _, a in ipairs(units) do
    if a.power and not a.solo and not a.yields and not a.overtakes and a.s < -14 and a.facing > 0.6 and a.speed > 4 then
      local pace = M.pace(a, where)
      for _, b in ipairs(units) do
        local gap = a.s - b.s - (a.length + b.length) * 0.5
        if b ~= a and b.power and not b.solo and not b.overtakes and not b.yields and b.facing > 0.6 and gap > -2 and gap < 26 and abs(a.l - b.l) < (a.width + b.width) * 0.5 + 0.6
          and M.pace(b, where) > pace + M.BETTER and b.speed > a.speed - 2.5 and wide > a.width + b.width + 0.7
          and (not a.gaveWay or time - (a.gaveWay[b.id] or -99) > AGAIN) and straight(a.s) then
          a.gaveWay = a.gaveWay or {}
          a.gaveWay[b.id] = time
          local y = {slow = a, fast = b, side = where.lane or 1, time = 0} -- the slow one keeps to the outside of its lane
          if (b.l - a.l) * y.side > 1.2 then y.side = -y.side end -- the other one is already coming past there
          a.yields, b.overtakes = y, y
          list[#list + 1], list.last = y, time
          return y
        end
      end
    end
  end
end

return M
