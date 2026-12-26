-- A policeman with a speed gun: now and then a patrol car stands beside a long straight stretch of a fast road. Whoever comes by too fast is
-- measured, has a few seconds to slow down, and is let go if he does. If not, the car comes after him.
-- Rules only, no game calls: life.lua finds the place, parks the car and asks the law.
--
--   local t = trap.new(random)
--   if trap.wants(t, dt, ok) then ... trap.stand(t, key, x, y, z) end    ok: this is a good moment for one
--   local news = trap.update(t, dt, me, fast, sees)    'laser', 'clear', 'caught', 'lost', 'gone' or nil

local M = {}

local max, sqrt = math.max, math.sqrt

M.FAST = 16                 -- m/s: the limit of the road has to be at least this (60 km/h: nearly half of East Coast USA, 80 km/h roads are rarely straight there)
M.CLEAR = 100               -- m of straight road before it, or he sees nobody long enough
M.REACH, M.LOSE = 250, 300  -- m: he measures from here on; further away than this he gives up
M.HIDDEN = 150              -- m: the one who hides sees the road only when they are near
M.BLIND, M.BLIND_HIDDEN = 1.2, 2.5 -- s without seeing him until the measuring was for nothing. The hidden one has the wall he hides behind in his way
M.HIDES = 0.5               -- how often it is an unmarked car in a hidden place instead of a patrol car beside the road
M.TIME = 3                  -- s to slow down, whatever he does
M.FIRST, M.EVERY = {45, 45}, {90, 90} -- s before the first one, and between two: at least, and up to so much more
M.MIN, M.MAX = 400, 1300    -- m from the player: out of sight
M.STAY, M.GONE = 240, 1300  -- s he waits for nobody; m from the player at which he packs up
M.LEVEL = 12                -- m up or down: another road

local function pause(t, p) t.phase, t.key, t.left, t.wait, t.hidden, t.hide, t.tries = 'none', nil, nil, p[1] + p[2] * t.random(), false, t.random() < M.HIDES, 0 end

function M.new(random)
  local t = {random = random or math.random, phase = 'none', time = 0, dist = 1e9, count = 0}
  pause(t, M.FIRST)
  return t
end

-- true: look for one place now. One try every 1.5 s, and a longer break after eight of them
function M.wants(t, dt, ok)
  if t.phase ~= 'none' then return false end
  t.wait = t.wait - dt
  if t.wait > 0 then return false end
  t.wait = 1.5
  if not ok then return false end
  t.tries = (t.tries or 0) + 1
  if t.tries % 8 == 0 then t.wait = 25 end -- no such road around here: do not go on asking
  return true
end

-- hidden: an unmarked car in a place where nobody notices it. The detector and the map know nothing of it, see secret()
function M.stand(t, key, x, y, z, hidden)
  t.hidden = hidden and true or false
  t.phase, t.key, t.x, t.y, t.z, t.time, t.unseen, t.quick, t.slow, t.count = 'waiting', key, x, y, z, 0, 0, 0, 0, t.count + 1
  t.shown, t.rest = false, 0
end

-- Does he still decide about the speed himself? So long the ordinary eyes of a patrol do not count, see range() in law.lua
function M.decides(t, key) return t.key == key and (t.phase == 'waiting' or t.phase == 'laser') end

-- Is there a speed gun the player can know of? 'gun': it stands there and waits for him, or has just dealt with him. Nobody knows of the hidden one before
-- its laser was on him
function M.known(t) return (t.phase == 'waiting' or t.phase == 'done') and not (t.hidden and not t.shown) and t.dist < M.LOSE end

-- Is this an unmarked car the player cannot know of yet? Once the laser was on him it is no secret any more
function M.secret(t, key) return t.key == key and t.hidden and t.phase == 'waiting' and not t.shown end

-- somebody took his car, or a chase came past
function M.away(t) pause(t, M.EVERY) end

-- me: {x, y, z, speed}; fast: he breaks the limit; sees: he can see him. dt may be long (five times a second is enough)
function M.update(t, dt, me, fast, sees)
  if t.phase == 'none' then return end
  t.time = t.time + dt
  t.dist = sqrt((me.x - t.x) ^ 2 + (me.y - t.y) ^ 2)
  if t.phase ~= 'laser' and (t.dist > M.GONE or t.time > M.STAY and t.dist > M.REACH * 1.6) then return 'gone' end
  if t.phase == 'laser' then
    t.unseen = sees and 0 or t.unseen + dt
    if t.unseen > (t.hidden and M.BLIND_HIDDEN or M.BLIND) or t.dist > M.LOSE then
      t.phase, t.left, t.rest, t.quick = 'waiting', nil, 4, 0
      return 'lost'
    end
    t.slow = fast and 0 or t.slow + dt
    if t.slow >= 0.4 then
      t.phase, t.left = 'done', nil
      return 'clear'
    end
    if fast then t.left = t.left - dt end
    if t.left <= 0 then
      t.phase, t.left = 'done', 0
      return 'caught'
    end
  elseif t.phase == 'waiting' then
    t.rest = max(0, (t.rest or 0) - dt)
    t.quick = fast and sees and t.rest == 0 and t.dist <= (t.hidden and M.HIDDEN or M.REACH) and t.quick + dt or 0
    if t.quick >= 0.3 then
      t.phase, t.left, t.unseen, t.slow, t.shown = 'laser', M.TIME, 0, 0, true
      return 'laser'
    end
  end
end

return M
