-- Everything Beam for Speed asks the map and the other cars: where pumps and garages are, drawing their markers, which car can be taken.
-- Which places are picked is decided in lib/places.lua.

local M = {}

local places = require('/lua/ge/extensions/beamforspeed/lib/places')
local jobs = require('/lua/ge/extensions/beamforspeed/lib/jobs')
local wallet = require('/lua/ge/extensions/beamforspeed/lib/wallet')

local DRAW = 260                     -- m, markers further away are not drawn
-- the colours of all screens (style.js): a place is white and says its name, your own goal is orange
local INK, ACCENT = {0.957, 0.965, 0.973}, {1, 0.478, 0.184}
local COLORS = {fuel = INK, repair = INK, spray = INK, both = INK, courier = INK, hot = INK, getaway = INK, goal = ACCENT}
M.NAMES = {fuel = 'Gas station', repair = 'Repair garage', spray = 'Respray garage', both = 'Garage', courier = 'Courier job', hot = 'Hot delivery', getaway = 'Getaway job', goal = 'Goal'}
-- what the big map shows of a place, made by dev_tests/make_pictures.py
local OURS = '/ui/modules/apps/BeamForSpeedStyle/pictures/'
local PICTURES = {repair = OURS .. 'career.jpg', both = OURS .. 'career.jpg', spray = OURS .. 'build.jpg', job = OURS .. 'freeplay.jpg'}

local function try(what, fn, ...)
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  log('W', 'beamforspeed_main', what .. ' failed: ' .. tostring(a))
end

---------------------------------------------------------------------------------------------------
-- Finding the places, once per map
---------------------------------------------------------------------------------------------------

-- flat, open ground where a car fits
local function free(x, y, z, dx, dy)
  local low, high = math.huge, -math.huge
  for a = -1, 1 do
    for b = -1, 1 do
      local h = be:getSurfaceHeightBelow(vec3(x + dx * a * 2.6 + dy * b * 1.5, y + dy * a * 2.6 - dx * b * 1.5, z + 3))
      if not h or h < z - 3 then return false end
      low, high = math.min(low, h), math.max(high, h)
    end
  end
  if high - low > 0.6 then return false end
  local eye = vec3(x, y, high + 1)
  for i = 0, 7 do
    local a = i * math.pi / 4
    if castRayStatic(eye, vec3(math.cos(a), math.sin(a), 0), 3.4) < 3.4 then return false end
  end
  if castRayStatic(eye, vec3(0, 0, 1), 4) < 4 then return false end
  local _, _, dist = map.findClosestRoad(vec3(x, y, high))
  return dist and dist > 3 or false
end

local function pumps(level)
  local list = {}
  local all = freeroam_facilities and freeroam_facilities.getFacilities(level)
  for _, station in ipairs(all and all.gasStations or {}) do
    local electric = false
    for _, kind in ipairs(station.energyTypes or {}) do electric = electric or kind == 'electricEnergy' end
    for _, pair in ipairs(station.pumps or {}) do
      local area = scenetree.findObject(pair[1])
      if area then
        local pos, scale = area:getPosition(), area:getScale()
        list[#list + 1] = {x = pos.x, y = pos.y, z = pos.z, electric = electric, name = pair[1], station = station.id, reach = math.max(4, math.min(9, math.max(scale.x, scale.y) / 2 + 1.5))}
      end
    end
  end
  return places.stations(list)
end

-- dx, dy: along the parking space, the only way a car surely fits on it
local function spot(ps, rank, kind)
  local out = {x = ps.pos.x, y = ps.pos.y, z = ps.pos.z - 0.3, name = ps.name, rank = rank, kind = kind}
  local q = ps.rot
  if q and q.w then
    local x, y = 2 * (q.x * q.y - q.w * q.z), 1 - 2 * (q.x * q.x + q.z * q.z) -- the y axis of the space
    local flat = math.sqrt(x * x + y * y)
    if flat > 0.5 then out.dx, out.dy = x / flat, y / flat end
  end
  return out
end

-- Maps without garages of their own, looked through by hand: the parking spaces of the map that belong to a workshop or a dealer. Any other space
-- may be the drive of somebody's house (the first one of the round before was). home: where a new game starts
local KNOWN = {
  east_coast_usa = {['Parking 1704'] = 'home', ['Parking 2495'] = 'repair', ['Parking 2506'] = 'repair', ['Parking 2481'] = 'repair', -- the garages of Firwood, Smith's and Henderson's, a dealer
    ['Parking 2499'] = 'spray', ['Parking 1699'] = 'spray', ['Parking 2493'] = 'spray'}, -- the old barn, the warehouses, the off-road dealer
}

local function mapGarages(level, list)
  local all = freeroam_facilities and freeroam_facilities.getFacilities(level)
  for name, kind in pairs({garages = 'repair', dealerships = 'spray'}) do
    for _, f in ipairs(all and all[name] or {}) do
      local spots = f.parkingSpotNames and f.parkingSpotNames[1] and freeroam_facilities.getParkingSpotsForFacility(f)
      if spots and spots[1] then list[#list + 1] = spot(spots[1], kind == 'repair' and 1 or 2, kind) end
    end
  end
  local file = gameplay_sites_sitesManager.getCurrentLevelSitesFileByName('garages')
  local sites = file and gameplay_sites_sitesManager.loadSites(file)
  if sites and sites.parkingSpots.sorted[1] then list[#list + 1] = spot(sites.parkingSpots.sorted[1], 1, 'repair') end
end

local function atPolice(pos) -- the parking lot of a police station is no place for a garage
  for _, s in ipairs(require('/lua/ge/extensions/beamforspeed/lib/aftermath').STATIONS[getCurrentLevelIdentifier()] or {}) do
    if (pos.x - s[1]) ^ 2 + (pos.y - s[2]) ^ 2 < 60 ^ 2 then return true end
  end
end

local function parkingAreas(list)
  if not gameplay_city then return end
  gameplay_city.loadSites()
  local sites = gameplay_city.getSites()
  local all = sites and sites.parkingSpots.sorted or {}
  local known, found = KNOWN[tostring(getCurrentLevelIdentifier()):lower()], false
  if known then
    for _, ps in ipairs(all) do
      local kind = known[ps.name]
      if kind then
        local p = spot(ps, 1, kind == 'home' and 'repair' or kind)
        p.home, found = kind == 'home' or nil, true
        list[#list + 1] = p
      end
    end
    if found then return true end
  end
  local function lonely(a) -- a single space is somebody's drive, a parking lot has more of them
    local n = 0
    for _, b in ipairs(all) do
      local x, y = b.pos.x - a.pos.x, b.pos.y - a.pos.y
      if x * x + y * y < 625 then n = n + 1 end
    end
    return n < 3
  end
  for i = 1, #all, math.max(1, math.floor(#all / 150)) do
    local ps = all[i]
    local n1, n2, dist = map.findClosestRoad(ps.pos, 80)
    if n1 and dist < 70 and not atPolice(ps.pos) then
      local radius = map.getMap().nodes[n1].radius or 4
      list[#list + 1] = spot(ps, (dist > radius + 6 and 3 or 4) + (lonely(ps) and 2 or 0))
    end
  end
end

-- Returns the list of all places on this map: {x, y, z, kind = 'fuel' | 'repair' | 'spray' | 'both', name, reach, electric}.
-- A gas station is one place however many pumps it has; they are in spots = {{x, y, z, reach}}
function M.find()
  local level, list = getCurrentLevelIdentifier(), {}
  if not level then return list end
  local graph = map.getGraphpath()
  local function beside(busy) return graph and graph.graph and places.besideRoads(graph.graph, graph.positions, graph.radius, busy, free, 60) or {} end

  local fuel = try('Looking for gas stations', pumps, level) or {}
  if not fuel[1] then
    fuel = places.spread(try('Choosing places for pumps', beside, true) or {}, places.PUMPS, 500)
    for _, p in ipairs(fuel) do p.kind, p.any = 'fuel', true end
  end
  for _, p in ipairs(fuel) do list[#list + 1] = p end

  local garages = {}
  try('Looking for garages', mapGarages, level, garages)
  local known = try('Looking for parking areas', parkingAreas, garages)
  local picked = known and garages or places.spread(garages, places.GARAGES)
  if #picked < 4 then
    for _, p in ipairs(try('Choosing places for garages', beside, false) or {}) do garages[#garages + 1] = p end
    picked = places.spread(garages, places.GARAGES)
  end
  for _, p in ipairs(places.share(picked)) do list[#list + 1] = p end
  for i, p in ipairs(list) do p.id, p.reach = i, p.reach or places.REACH end
  return list
end

-- for the big map of the game
function M.onBigMap(list, elements)
  for _, p in ipairs(list) do
    if p.kind ~= 'fuel' or p.any then -- the map shows its own gas stations if the player wants that
      elements[#elements + 1] = {id = 'beamforspeed_' .. p.id, data = {type = 'beamforspeed'}, markerInfo = {bigmapMarker = {
        pos = vec3(p.x, p.y, p.z), icon = p.kind == 'fuel' and 'poi_fuel_round' or 'poi_garage_2_round', cardIcon = p.kind == 'fuel' and 'fuelPump' or 'info', name = M.NAMES[p.kind],
        description = 'Beam for Speed', thumbnail = PICTURES[p.kind] or PICTURES.job, previews = {PICTURES[p.kind] or PICTURES.job}}}}
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Jobs: where they can be, and the way by road
---------------------------------------------------------------------------------------------------

function M.jobPoints()
  local graph = map.getGraphpath()
  return graph and graph.graph and jobs.points(graph.graph, graph.positions, graph.radius) or {}
end

function M.roadLength(a, b) -- m by road between two nodes, nil when there is no way
  local path = a and b and map.getPath(a, b)
  if not path or #path < 2 or path[1] ~= a or path[#path] ~= b then return end
  return map.getPathLen(path)
end

function M.onRoad(x, y, z) -- the nearest road point, and whether we are on that road
  local n1, n2, dist = map.findClosestRoad(vec3(x, y, z))
  local node = n1 and map.getMap().nodes[n1]
  return n1, node and dist < (node.radius or 4) + 1 or false
end

function M.jobsOnBigMap(offers, elements)
  for i, o in ipairs(offers) do
    elements[#elements + 1] = {id = 'beamforspeed_job_' .. i, data = {type = 'beamforspeed'}, markerInfo = {bigmapMarker = {
      pos = vec3(o.x, o.y, o.z), icon = 'poi_delivery_round', cardIcon = 'info', name = M.NAMES[o.kind], description = 'Pays ' .. wallet.text(o.pay),
      thumbnail = PICTURES.job, previews = {PICTURES.job}}}}
  end
end

---------------------------------------------------------------------------------------------------
-- Markers
---------------------------------------------------------------------------------------------------

function M.draw(list, x, y)
  for _, p in ipairs(list) do
    local far = math.abs(p.x - x) + math.abs(p.y - y)
    if far < DRAW then
      if not p.a then -- made once and kept
        local c = COLORS[p.kind]
        p.a, p.b, p.c, p.d = vec3(p.x, p.y, p.z - 0.1), vec3(p.x, p.y, p.z + 0.12), vec3(p.x, p.y, p.z + 7), vec3(p.x, p.y, p.z + 3)
        p.disc, p.beam = ColorF(c[1], c[2], c[3], p.kind == 'goal' and 0.40 or 0.24), ColorF(c[1], c[2], c[3], p.kind == 'goal' and 0.20 or 0.09)
        p.white, p.back, p.label = ColorF(INK[1], INK[2], INK[3], 1), ColorI(11, 13, 16, 200), String(' ' .. M.NAMES[p.kind] .. ' ')
        p.size = p.kind == 'fuel' and not p.spots and math.min(3, p.reach * 0.6) or 3
        p.high = p.spots and vec3(p.x, p.y, p.z + 5) -- above the roof over the pumps
        for _, q in ipairs(p.spots or {}) do q.a, q.b, q.size = vec3(q.x, q.y, q.z - 0.1), vec3(q.x, q.y, q.z + 0.12), math.min(3, q.reach * 0.6) end
      end
      if p.spots then -- one sign for the station. The rings on the ground show from near where the car has to stand
        if far < 90 then for _, q in ipairs(p.spots) do debugDrawer:drawCylinder(q.a, q.b, q.size, p.disc) end end
      else debugDrawer:drawCylinder(p.a, p.b, p.size, p.disc) end
      debugDrawer:drawCylinder(p.b, p.c, 0.25, p.beam)
      if far < 120 then debugDrawer:drawTextAdvanced(p.high or p.d, p.label, p.white, true, false, p.back) end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- The player's own car
---------------------------------------------------------------------------------------------------

-- The game repairs a car by setting it back to new, here at the place where it stands
function M.repair(id)
  local veh = getObjectByID(id)
  if not veh then return false end
  local rot = quatFromDir(veh:getDirectionVector(), veh:getDirectionVectorUp())
  if veh:getDirectionVectorUp().z < 0.5 then rot = quatFromDir(vec3(veh:getDirectionVector().x, veh:getDirectionVector().y, 0):normalized(), vec3(0, 0, 1)) end
  spawn.safeTeleport(veh, veh:getPosition(), rot, nil, nil, nil, nil, true)
  return true
end

-- along the parking space, with the nose to the road
function M.along(place, road)
  local dir = vec3(place.dx, place.dy, 0)
  if road and (road.x - place.x) * place.dx + (road.y - place.y) * place.dy < 0 then dir = vec3(-place.dx, -place.dy, 0) end
  return dir
end

-- the mechanic: the car stands at this garage, whole again, along the road it came by
function M.tow(id, place)
  local veh = getObjectByID(id)
  if not veh or not place then return false end
  local x, y, z = place.x, place.y, place.z
  local hit = castRayStatic(vec3(x, y, z + 2), vec3(0, 0, -1), 6)
  if hit < 6 then z = z + 2 - hit end
  local n1, n2 = map.findClosestRoad(vec3(x, y, z))
  local nodes = map.getMap().nodes
  local a, b = n1 and nodes[n1], n2 and nodes[n2]
  local dir = a and b and a.pos and b.pos and b.pos - a.pos or veh:getDirectionVector()
  if place.dx then dir = M.along(place, a and b and (a.pos + b.pos) / 2) end
  dir = vec3(dir.x, dir.y, 0)
  if dir:length() < 0.01 then dir = vec3(0, 1, 0) end
  spawn.safeTeleport(veh, vec3(x, y, z + 0.3), quatFromDir(dir:normalized(), vec3(0, 0, 1)), nil, nil, nil, nil, true)
  return true
end

function M.paint(id, color)
  local paint = createVehiclePaint({x = color[1], y = color[2], z = color[3], w = 1}, {metallic = 0.6, roughness = 0.35, clearcoat = 1, clearcoatRoughness = 0.03})
  core_vehicle_colors.setVehiclePaint(1, paint, id)
end

function M.describe(id)
  local veh = getObjectByID(id)
  return veh and {model = veh:getJBeamFilename(), config = tostring(veh.partConfig or '')} or nil
end

return M
