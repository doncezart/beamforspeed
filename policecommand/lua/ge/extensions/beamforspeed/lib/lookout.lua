-- Somebody has called the police, and no police car has seen the player do it: they know the place of the crime and what the car looks like, and
-- nothing else. One or two patrols drive there and look around. Whoever left long ago is not found; whoever is still near may be seen by one of
-- them, or by any other patrol he meets, and only that starts a chase.
-- Rules only, no game calls. The place where the player is right now is used for one thing: whether a patrol that has him in view recognises him.
--
--   local a = lookout.new(random)
--   lookout.start(a, {x, y, z, heat, why, id = the car they look for})
--   local news, key = lookout.update(a, dt, W, G)      'seen' + the key of the patrol, 'over', or nil. A few times a second is enough
--   G: patrol(x, y, reach, n) -> key of a free patrol or nil;  goTo(key, x, y, z, urgent, done) -> true when it drives there;  free(key);
--      where(key) -> x, y, z or nil

local M = {}

local sqrt, min, max, abs, cos, sin, pi = math.sqrt, math.min, math.max, math.abs, math.cos, math.sin, math.pi

M.TIME, M.PER_HEAT = 90, 25   -- s they look for him, and so much more for each level
M.REACH = 2500                -- m from the place: patrols that come
M.AROUND = {120, 380}         -- m around the place in which they look, at first and in the end. It stays around the place
M.SIGHT, M.LEVEL = 95, 12     -- m: so near a patrol recognises the car; m up or down
M.LOOK = 1.5                  -- s it has to look at it
M.STOPS = 2                   -- s it stands and looks where it arrives
M.AGAIN = 6                   -- s until a patrol that could not go is asked again

function M.new(random) return {random = random or math.random, on = false, cars = {}, know = 0} end

function M.start(a, c)
  if a.on and (c.heat or 1) < a.heat then return false end -- one at a time, the worse one counts
  a.on, a.x, a.y, a.z, a.heat, a.why, a.id, a.time, a.know, a.askIn = true, c.x, c.y, c.z or 0, c.heat or 1, c.why, c.id, 0, 0, 0
  a.till = M.TIME + M.PER_HEAT * a.heat
  a.want = a.heat >= 2 and 2 or 1
  a.moved = true -- those who are on their way already go there now
  return true
end

function M.stop(a, G)
  if G then for i = 1, #a.cars do if G.where(a.cars[i].key) then G.free(a.cars[i].key) end end end
  a.on, a.know = false, 0
  for i = #a.cars, 1, -1 do a.cars[i] = nil end
end

local function send(a, u, G) -- first to the place, then somewhere around it
  local x, y = a.x, a.y
  if u.there then
    local r = M.AROUND[1] + (M.AROUND[2] - M.AROUND[1]) * min(1, a.time / a.till)
    local way, d = a.random() * 2 * pi, r * sqrt(a.random())
    x, y = x + cos(way) * d, y + sin(way) * d
  end
  u.busy = G.goTo(u.key, x, y, a.z, not u.there, function(_, ok) if ok ~= false then u.there = true end u.busy, u.wait = false, min(u.wait or 0, M.STOPS) end) and true or false
  u.wait = u.busy and 45 or M.AGAIN
end

function M.update(a, dt, W, G)
  if not a.on then return end
  a.time = a.time + dt
  if a.time > a.till then M.stop(a, G) return 'over' end
  for i = #a.cars, 1, -1 do
    local u = a.cars[i]
    if not G.where(u.key) then table.remove(a.cars, i)
    else
      if a.moved then u.there, u.busy = false, false end
      u.wait = (u.wait or 0) - dt
      if u.wait <= 0 or a.moved then send(a, u, G) end
    end
  end
  a.moved = false
  a.askIn = a.askIn - dt
  if #a.cars < a.want and a.askIn <= 0 and a.time < a.till - 30 then
    a.askIn = M.AGAIN
    local key = G.patrol(a.x, a.y, M.REACH, a.cars)
    if key then
      a.cars[#a.cars + 1] = {key = key}
      send(a, a.cars[#a.cars], G)
    end
  end
  -- does one of them see the car?
  local me, best, bestD = W.me, nil, M.SIGHT
  if me.id and me.id == a.id and not W.jammer then
    for i = 1, #W.cops do
      local c = W.cops[i]
      if c.patrol and not c.out and abs((c.z or 0) - (me.z or 0)) < M.LEVEL then
        local d = sqrt((c.x - me.x) ^ 2 + (c.y - me.y) ^ 2)
        if d < bestD and (not W.sees or W.sees(c)) then best, bestD = c, d end
      end
    end
  end
  if not best then a.know = max(0, a.know - 0.5 * dt / M.LOOK) return end
  a.know = a.know + dt / M.LOOK * (1.4 - 0.7 * bestD / M.SIGHT)
  if a.know < 1 then return end
  for i = #a.cars, 1, -1 do if a.cars[i].key == best.key then table.remove(a.cars, i) end end -- that one is the first of the chase
  M.stop(a, G)
  return 'seen', best.key
end

return M
