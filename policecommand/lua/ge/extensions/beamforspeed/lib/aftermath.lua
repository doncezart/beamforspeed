-- After a chase nobody vanishes: police cars that still drive go on patrol again, some go back to the police station. Wrecks stay where they are, with their
-- hazard lights on, until the tow truck has fetched them. Out of the player's range they are simply cleared away.
-- Rules only and no game calls (G does those), so it can be tested outside BeamNG.
--
-- G: me() -> x, y;  pos(id) -> x, y, z, speed or nil when the car is gone;  seen(x, y, z) -> can the player see that place
--    drive(id, car, home) -> key: the car is part of the traffic from now on, or nil. home: it drives to the station, else it is on patrol;  back(id) -> true when the traffic has no use for it any more
--    stock(id): into the police garage;  hazards(id, on)
--    truck: nil or {free() -> bool, send(x, y, z) -> bool, near(x, y) -> bool: it stands next to it, away(): off again}

local M = {}

local OUT, FAR = 170, 380   -- m: out of range when nobody sees it, and in any case
M.STAY = 2                  -- so many go on patrol first
local HOOK = 7              -- s the tow truck needs
local CALL = 6              -- s before it is called
local WAIT = 240            -- s, then somebody else has fetched it
local LOOK = 25             -- m: this close the player would see the wreck disappear, whichever way he looks

function M.new(G) return {G = G, list = {}, timer = 0, homes = 0, towed = 0} end

local Set = {}

-- a police car the chase has no more use for
function M.add(a, id, car, wreck)
  local e = {id = id, car = car, wreck = wreck, time = 0}
  if wreck then a.G.hazards(id, true)
  else
    -- two of them stay on patrol here, of the others every second one is done for today
    local out = 0
    for _, o in ipairs(a.list) do if o.patrol then out = out + 1 end end
    a.turn = (a.turn or 0) + 1
    e.patrol = out < M.STAY or a.turn % 2 == 0
    e.key = a.G.drive(id, car, not e.patrol)
    if not e.key then return false end
  end
  a.list[#a.list + 1] = e
  return true
end

local function off(a, i)
  local e = table.remove(a.list, i)
  if a.tow == e then a.tow = nil if a.G.truck then a.G.truck.away() end end
  return e
end

function M.has(a, id) for _, e in ipairs(a.list) do if e.id == id then return e end end end

-- somebody else needs this car (a patrol car joins the next chase)
function M.drop(a, id) for i, e in ipairs(a.list) do if e.id == id then off(a, i) return true end end end

function M.counts(a)
  local home, wreck = 0, 0
  for _, e in ipairs(a.list) do if e.wreck then wreck = wreck + 1 else home = home + 1 end end
  return home, wreck
end

function M.update(a, dt)
  a.timer = a.timer + dt
  if a.timer < 0.5 then return end
  local step, G = a.timer, a.G
  a.timer = 0
  local mx, my = G.me()
  if not mx then return end
  for i = #a.list, 1, -1 do
    local e = a.list[i]
    e.time = e.time + step
    local x, y, z = G.pos(e.id)
    if not x then off(a, i)
    elseif not e.wreck then
      if G.back(e.id) then G.stock(e.id) off(a, i) a.homes = a.homes + 1 end
    else
      e.x, e.y, e.z = x, y, z
      local away = math.sqrt((x - mx) ^ 2 + (y - my) ^ 2)
      local hidden = away > FAR or away > LOOK and not G.seen(x, y, z)
      local gone = hidden and (away > OUT or e.time > WAIT)
      if a.tow == e then
        if G.truck.near(x, y) then
          e.hook = (e.hook or 0) + step
          if e.hook > HOOK and hidden or e.hook > 4 * HOOK and away > LOOK then gone = true a.towed = a.towed + 1 end
        elseif e.time - e.called > 90 then off(a, i) a.list[#a.list + 1] = e e.called = nil end -- it does not get there
      elseif not a.tow and G.truck and e.time > CALL and away < FAR and G.truck.free() and not e.failed then
        if G.truck.send(x, y, z) then a.tow, e.called, e.hook = e, e.time, 0 else e.failed = true end
      end
      if gone then G.stock(e.id) off(a, i) end
    end
  end
end

-- everything back at once: the mode ends
function M.clear(a) for i = #a.list, 1, -1 do local e = off(a, i) a.G.stock(e.id) end end

-- Where the police cars go: the police stations of the game's own maps, from their level files (x, y, z)
M.STATIONS = {
  east_coast_usa = {{387.5, 114.4, 54.1}},
  italy = {{-1066, 944, 389}, {1091.5, -695, 146.1}, {1169.7, 1160.6, 154.3}},
  west_coast_usa = {{-728, 762, 83.5}},
}

-- Parking spaces of these stations, from the same files: x, y, z, and the way a car stands in it (x, y)
M.PARKING = {
  east_coast_usa = {{393.9, 105.2, 53.9, -0.76, 0.65}, {394.2, 94.8, 53.7, 0.65, 0.76}, {370.1, 93.0, 54.0, -0.65, -0.76}},
  italy = {{-1045.0, 964.5, 386.0, 1, 0}, {1108.3, -686.1, 146.0, 0, 1}, {1122.7, -686.1, 146.0, 0, 1}},
  west_coast_usa = {{-720.3, 760.6, 82.7, -0.50, -0.86}, {-711.4, 760.5, 81.4, -0.46, -0.88}, {-702.5, 760.5, 80.1, -0.50, -0.86}},
}

-- the nearest one to a place. On other maps: the middle of the densest part of the road network. nodes: {{x, y, z, links = n}}
function M.station(level, x, y, nodes)
  local best, bestAway
  for _, s in ipairs(M.STATIONS[level] or {}) do
    local d = (s[1] - x) ^ 2 + (s[2] - y) ^ 2
    if not best or d < bestAway then best, bestAway = s, d end
  end
  if best then return best[1], best[2], best[3], true end
  local most
  local cells = {}
  for _, n in ipairs(nodes or {}) do -- junctions per square of 150 m
    if n.links >= 3 then
      local key = math.floor(n[1] / 150) * 10000 + math.floor(n[2] / 150)
      local c = cells[key] or {n = 0, at = n}
      cells[key], c.n = c, c.n + 1
      if not most or c.n > most.n then most = c end
    end
  end
  if most then return most.at[1], most.at[2], most.at[3], false end
end

return M
