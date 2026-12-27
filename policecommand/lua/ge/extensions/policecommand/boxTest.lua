-- AI police cars against one suspect: you, a fleeing AI driver, or a car on a measured test run.
-- lib/tactics.lua decides what the team does, the policecommand_driver extension in each car does the driving.
-- Console: policecommand_boxTest.openWindow()

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local pathframe = require('/lua/ge/extensions/policecommand/lib/pathframe')
local tactics = require('/lua/ge/extensions/policecommand/lib/tactics')
local roadline = require('/lua/ge/extensions/policecommand/lib/roadline')
local roadnet = require('/lua/ge/extensions/policecommand/lib/roadnet')
local minds = require('/lua/ge/extensions/policecommand/lib/minds')
local history = require('/lua/ge/extensions/policecommand/lib/history')
local voices = require('/lua/ge/extensions/policecommand/lib/voices')
local clipLengths = require('/lua/ge/extensions/policecommand/lib/clipLengths')
local heats = require('/lua/ge/extensions/policecommand/lib/heat')
local troubles = require('/lua/ge/extensions/policecommand/lib/trouble')
local surface = require('/lua/ge/extensions/policecommand/lib/surface')
local fleet = require('/lua/ge/extensions/policecommand/lib/fleet')
local dispatch = require('/lua/ge/extensions/policecommand/lib/dispatch')
local habits = require('/lua/ge/extensions/policecommand/lib/habits')
local officers = require('/lua/ge/extensions/policecommand/lib/officers')
local helicopter = require('/lua/ge/extensions/policecommand/helicopter')
local gadgetLib = require('/lua/ge/extensions/policecommand/lib/gadgets')
local gadgetView = require('/lua/ge/extensions/policecommand/gadgetView')
local hud = {lib = require('/lua/ge/extensions/policecommand/lib/hudFeed'), sight = require('/lua/ge/extensions/policecommand/lib/sight'), wait = 0, input = {}, seen = false} -- the display on the screen; seen: it says itself that it is there

local logTag = 'policecommand_boxTest'

-- pass mark from the build plan: within 2 m for 20 s, in 8 of 10 tries
local HOLD_ERROR, HOLD_TIME = 2, 20
local TRY_TIME = 75            -- s, one try ends here at the latest
local SETTLE_TIME = 2          -- s, cars drop onto their wheels after a teleport
local START_DIST = 45          -- m along the route, leaves room for the units behind the suspect
local TRACE_STEP = 0.25        -- s between trace lines in the result file
local FLEE_TIME = 180          -- s, a watched chase ends here at the latest

local SUSPECT = {model = 'fullsize'}
local UNITS = {                -- where the first ones start
  {back = 13, lane = 1},
  {back = 13, lane = 0},
  {back = 24, lane = 1},
}
-- one colour per seat; the name is always written next to it
local COLORS = {{0.31, 0.59, 0.93}, {0.82, 0.54, 0}, {0.13, 0.66, 0.47}, {0.84, 0.35, 0.60}, {0.55, 0.72, 0.18}, {0.62, 0.46, 0.92}, {0.80, 0.33, 0.20}, {0.25, 0.70, 0.75}, {0.45, 0.45, 0.85}, {0.70, 0.62, 0.20}, {0.36, 0.60, 0.36}, {0.75, 0.45, 0.45}, {0.40, 0.75, 0.90}, {0.90, 0.65, 0.45}} -- one per seat

local REPLACE_AFTER = 6        -- s before a fresh car is sent

local state = 'idle'           -- idle, garage (cars are being made), settle, run
local mode                     -- 'auto' (measured run), 'flee' (AI suspect tries to escape) or 'player' (you are the suspect)
local message = 'Ready.'
local tracker, team
local suspect                  -- {id, length, width, speed, slide}
local units = {}               -- see tactics.newUnit
local spawned = {}             -- [vehicle id] = true, only cars made by this mod
local wrecks = {}              -- disabled cars that were replaced, oldest first
local replacements = {}        -- {slot, wait, ahead}: police cars that are on their way
local chase = {units = units, wrecks = wrecks, replacements = replacements} -- what the dispatcher works with, see lib/dispatch.lua
local desk                     -- the dispatcher; it keeps its hidden cars from chase to chase
local garage                   -- what is still being made: {list, total, at, fresh, wait, go}
local spare                    -- the suspect's car, hidden between two chases
local learned = habits.new()    -- how this driver usually gets away, kept from chase to chase
local grips                    -- what is known about the ground, see lib/surface.lua
local route                    -- {nodes, points, length, radius, oneWay}
local net                      -- the whole road network, for cut-offs
local loop                     -- the roundabout or block the suspect is driving round, if any
local queue, results = {}, {}  -- speeds left to test, finished tries
local try
local timer = 0
local roadTimer = 0
local previousVehId
local previousWasHidden = false
local savedFile

local im = ui_imgui
local windowOpen = im.BoolPtr(true)
local triesPtr = im.IntPtr(3)
local squeezePtr = im.BoolPtr(false)
local replacePtr = im.BoolPtr(true)
local labelsPtr = im.BoolPtr(false) -- the player does not want them: only for tests, with the debug switch
local radioPtr = im.BoolPtr(true)
local spotsPtr = im.BoolPtr(false)
local policeMindPtr = im.BoolPtr(false)
local suspectMindPtr = im.BoolPtr(false)
local aimsPtr = im.BoolPtr(false)
local voicesPtr = im.BoolPtr(true)
local heatPtr = im.BoolPtr(true)
local startHeatPtr = im.IntPtr(1) -- 1 to 10
local maxCarsPtr = im.IntPtr(10)
local gadgetsPtr = im.BoolPtr(true) -- EMP and grappler
local toughPtr = im.IntPtr(2)   -- 1 normal, 2 hard, 3 ruthless: see fleet.tune
local airPtr = im.BoolPtr(true)
hud.on, hud.hide = im.BoolPtr(true), im.BoolPtr(true) -- the display; the game's own gauges make room
hud.stops = require('/lua/ge/extensions/policecommand/lib/pullover')
hud.blind = require('/lua/ge/extensions/policecommand/lib/blind') -- smoke of the suspect
function hud.room(x, y) if beamforspeed_main and beamforspeed_main.makeRoom then pcall(beamforspeed_main.makeRoom, x, y, 14) end end -- civilians nobody sees make way for a new car
function hud.jammed() return (chase.jam or 0) > 0 end -- its jammer is on: no radio
hud.sounds, hud.played = im.BoolPtr(true), {} -- the warning sounds, see lib/warnings.lua. played: how often each of them
-- On the channel of the radio voices: files on the channel of the menus are next to silent beside an engine
function hud.play(name)
  local file = '/art/sound/policecommand_fx/' .. name .. '.ogg'
  if not FS:fileExists(file) then return end -- a copy of the mod without this sound stays silent
  local ok, sound = pcall(function() return Engine.Audio.intercomPlayPacenote({filename = file}) end)
  if not ok or not sound then ok, sound = pcall(Engine.Audio.playOnce, 'AudioGui', file, {volume = 1}) end
  if not hud.played[name] then log(ok and sound and 'I' or 'W', logTag, 'warning sound ' .. name .. (ok and sound and ' played' or ' could not be played: ' .. tostring(sound))) end
  hud.played[name] = (hud.played[name] or 0) + 1
end
local levelPtr = im.IntPtr(tactics.AGGRESSIVE)

local VOICE_FOLDER = '/art/sound/policecommand/'
local radio                    -- the voice player, see lib/voices.lua
local past                     -- the last minute, see lib/history.lua
local testClip = 0

---------------------------------------------------------------------------------------------------
-- Helpers
---------------------------------------------------------------------------------------------------

local function say(text, level)
  message = text
  log(level or 'I', logTag, text)
end

local function command(id, text)
  local veh = getObjectByID(id)
  if veh then veh:queueLuaCommand(text) end
end

local function center(veh)
  local c = veh:getSpawnWorldOOBB():getCenter()
  return c.x, c.y, c.z
end

local function groundRotation(x, y, z, dx, dy)
  local up = map.surfaceNormal(vec3(x, y, z), 1.5) or vec3(0, 0, 1)
  local dir = vec3(dx, dy, 0)
  dir = dir - up * dir:dot(up)
  dir:normalize()
  return quatFromDir(dir, up)
end

local function groundPosition(x, y, z)
  local pos = vec3(x, y, z + 2)
  local ground = be:getSurfaceHeightBelow(pos)
  if ground and ground > z - 10 then pos.z = ground else pos.z = z end
  pos.z = pos.z + 0.3
  return pos
end

local function trafficSide() -- 1 = drive on the right, -1 = drive on the left
  return map.getRoadRules().rightHandDrive and -1 or 1
end

local function nearestRoute(pos, dir, wantedLength)
  local graphpath = map.getGraphpath()
  if not graphpath then return end
  local n1, n2, dist = map.findClosestRoad(pos)
  if not n1 or not n2 or dist > 30 then return end
  if not (graphpath.graph[n1] and graphpath.graph[n1][n2]) then return end
  local nodes, points, length, ends = roadline.build(graphpath.graph, graphpath.positions, n1, n2, dir.x, dir.y, wantedLength, nil, graphpath.radius)
  local edge = graphpath.graph[nodes[1]][nodes[2]]
  return {nodes = nodes, points = points, length = length, ends = ends, radius = graphpath.radius[nodes[1]] or 4, oneWay = edge.oneWay and true or false}
end

local function roadNetwork()
  local graphpath = map.getGraphpath()
  if not graphpath then return end
  return roadnet.newNet(graphpath.graph, graphpath.positions, function(x, y, z, reach)
    local n1, n2, dist = map.findClosestRoad(vec3(x, y, z))
    if n1 and n2 and dist < (reach or 60) then return n1, n2 end
  end, graphpath.radius)
end

---------------------------------------------------------------------------------------------------
-- Cars
---------------------------------------------------------------------------------------------------

-- centered: pos is the middle of the vehicle and not its reference point (a spike strip has that at one end)
-- The game looks for a free spot for everything it makes or moves. For a strip that search fails (and then the game says there is no
-- strip, although it lies there), or it shoves it away from the cars it belongs to. So strips skip it.
local function spawnCar(data, pos, rot, centered)
  local veh = core_vehicles.spawnNewVehicle(data.model, {
    config = data.config, pos = pos, rot = rot, autoEnterVehicle = false, canSpawnAnotherVehicleCheck = false, centeredPosition = centered,
    safeSpawn = data.model ~= 'spikestrip', additionalVehicleData = {beamforspeedNoScreen = true, beamforspeedClosed = true},
  })
  if not veh then return end
  local id = veh:getID()
  spawned[id] = true
  return id, veh:getInitialLength(), veh:getInitialWidth()
end

local UP = vec3(0, 0, 1) -- the middle of a vehicle has to start above the ground, the game then sets it down

local function placeCar(id, x, y, z, dx, dy)
  local veh = getObjectByID(id)
  if not veh then return end
  veh:setActive(1)
  if veh:getJBeamFilename() == 'spikestrip' then -- exactly there: its middle at this place, lying across the road
    local pos, rot = groundPosition(x, y, z), quat(0, 0, 1, 0) * groundRotation(x, y, z, dx, dy)
    local box = veh.initialNodePosBB
    if box then pos = pos + rot * veh:getInitialNodePosition(veh:getRefNodeId()) - rot * box:getCenter() end
    pos.z = pos.z - 0.2 -- groundPosition is 0.3 m up, for cars
    veh:setPosRot(pos.x, pos.y, pos.z, rot.x, rot.y, rot.z, rot.w)
    return
  end
  veh.playerUsable = true
  spawn.safeTeleport(veh, groundPosition(x, y, z) + UP, groundRotation(x, y, z, dx, dy), nil, nil, nil, true, true)
end

local function hideCar(id) -- hidden cars cost memory, but no computing time
  local veh = getObjectByID(id)
  if not veh then return end
  veh.playerUsable = false -- so that nobody switches into a car that is not there
  veh:setActive(0)
end

-- after a chase: everything is hidden and kept for the next one, making cars takes long
local function putAway(keep)
  gadgetView.clearFlares()
  if desk then
    desk:reset(keep)
    for i = #desk.hidden, 1, -1 do -- somebody may have deleted one during the chase
      if not getObjectByID(desk.hidden[i].id) then table.remove(desk.hidden, i) end
    end
  end
  if suspect and spawned[suspect.id] and getObjectByID(suspect.id) then
    hideCar(suspect.id)
    spare = suspect
  end
  table.clear(units)
  table.clear(wrecks)
  table.clear(replacements)
  suspect, chase.suspect, garage = nil, nil, nil
  helicopter.cleanup()
end

local function removeCars()
  local ids = {}
  for id in pairs(spawned) do ids[#ids + 1] = id end
  table.clear(spawned) -- first, so that onVehicleDestroyed does not treat this as a surprise
  for _, id in ipairs(ids) do
    local veh = getObjectByID(id)
    if veh then veh:delete() end
  end
  table.clear(units)
  table.clear(wrecks)
  table.clear(replacements)
  suspect, chase.suspect, desk, garage, spare = nil, nil, nil, nil, nil
  helicopter.cleanup()
end

local function restorePlayer()
  local veh = previousVehId and getObjectByID(previousVehId)
  if veh then
    if previousWasHidden then veh:setActive(1) end
    be:enterVehicle(0, veh)
  end
  previousVehId, previousWasHidden = nil, false
end

-- where the first cars start, around a suspect at (x, y) heading (dx, dy): its own place and theirs, each {x, y, z, dx, dy}
local function startPoses(pointAtDist, suspectDist, laneOffset)
  local function pose(back, side)
    local p, dx, dy = pointAtDist(suspectDist - back)
    local off = laneOffset + side
    return {p.x + dy * off, p.y - dx * off, p.z, dx, dy}
  end
  local poses = {}
  for i, u in ipairs(UNITS) do poses[i] = pose(u.back, u.lane * -trafficSide() * 3.7) end
  return pose(0, 0), poses
end

-- Is the ground beside the road something a car can go on? side: -1 left, 1 right. False for a drop, a bank or something solid.
local function openBeside(x, y, z, dx, dy, half, side)
  local function height(out) return be:getSurfaceHeightBelow(vec3(x + dy * out * side, y - dx * out * side, z + 1.5)) end
  local near, far = height(half - 0.3), height(half + 1.8)
  if math.abs(far - near) > 0.6 then return false end
  local from = vec3(x + dy * (half - 0.3) * side, y - dx * (half - 0.3) * side, near + 0.6)
  return castRayStatic(from, vec3(dy * side, -dx * side, 0), 2.1) > 2
end

local function makeDesk() -- see lib/dispatch.lua for what these have to do
  return dispatch.new(chase, {
    spawn = function(data, x, y, z, dx, dy) hud.room(x, y) return spawnCar(data, groundPosition(x, y, z) + UP, groundRotation(x, y, z, dx, dy), true) end,
    maySpawn = function() return state == 'idle' or state == 'garage' end, -- making a car stops the game for most of a second
    place = function(id, x, y, ...) hud.room(x, y) return placeCar(id, x, y, ...) end, hide = hideCar,
    remove = function(id)
      spawned[id] = nil
      local veh = getObjectByID(id)
      if veh then veh:delete() end
    end,
    command = command, seen = function(...) return M.seen(...) end, side = trafficSide,
    patrol = function(sus) -- the nearest patrol car of the traffic: {id, x, y, z, dx, dy, speed}, or nil
      local take = chase.world and chase.world.patrol
      if take then return take(sus.x, sus.y, 700) end
    end,
    recall = function() return hud.recall() end, log = function(text) log('I', logTag, text) end,
    route = function(x, y, z, dx, dy, length) return nearestRoute(vec3(x, y, z), vec3(dx, dy, 0), length) end,
    radius = function(x, y, z)
      local graphpath = map.getGraphpath()
      local n1, n2 = map.findClosestRoad(vec3(x, y, z))
      return graphpath and n1 and math.min(graphpath.radius[n1] or 4, graphpath.radius[n2] or 4)
    end,
    edges = function(x, y, z, dx, dy, half) return not openBeside(x, y, z, dx, dy, half, -1), not openBeside(x, y, z, dx, dy, half, 1) end,
    clear = function(ax, ay, az, bx, by, bz) -- from the driver's eyes to the roof of a car
      local eye, dir = vec3(ax, ay, az + 1.3), vec3(bx, by, bz + 1.2)
      dir = dir - eye
      local dist = dir:length()
      return dist < 1 or castRayStatic(eye, dir / dist, dist) >= dist - 1
    end,
    memory = function() -- GB
      local ok, mem = pcall(function() return Engine.Platform.getMemoryInfo() end)
      local free = ok and mem and tonumber(mem.availableBytes)
      return free and free > 0 and free / 1024 ^ 3 or nil
    end,
  })
end

-- One of our patrol cars that drives in the traffic, far away or out of sight, comes back into the garage. true when there was one
function hud.recall()
  local world = chase.world
  if not world or not desk then return false end
  if world.recall then
    local id = world.recall()
    return id and desk:takeBack(id) or false
  end
  local t = package.loaded['/lua/ge/extensions/beamforspeed/traffic']
  if not t or not t.lent or not t.reclaim then return false end
  for _, c in ipairs(t.lent()) do
    if desk.lent[c.id] and t.reclaim(c.id) then return desk:takeBack(c.id) end
  end
  return false
end

-- Makes all the cars a chase may need before it starts: every new one stops the game for most of a second. go: what comes after that.
local function openGarage(go)
  desk = desk or makeDesk()
  chase.maxCars, chase.tough = maxCarsPtr[0], toughPtr[0]
  local own = getPlayerVehicle(0)
  local x, y, z = center(own)
  local dir = own:getDirectionVector()
  local len = math.max(0.01, math.sqrt(dir.x * dir.x + dir.y * dir.y))
  local dx, dy = dir.x / len, dir.y / len
  local list = {}
  if mode == 'auto' then -- measured runs always use the same three cars
    local have = 0
    for _, c in ipairs(desk.hidden) do if c.car == 'interceptor' then have = have + 1 end end
    for _ = have + 1, #UNITS do list[#list + 1] = {kind = 'interceptor', data = fleet.KINDS.interceptor} end
  else
    local ready = chase.patrols and chase.made -- in the city all cars were made on the loading screen
    list = ready and {} or desk:garage(heatPtr[0] and startHeatPtr[0] or 5, heatPtr[0] and maxCarsPtr[0] or #UNITS)
    local g = desk.stocked or {}
    if not ready then log('I', logTag, string.format('Police garage: %d cars there, %d more of %d, %.1f GB free%s', g.cars or 0, g.new or 0, g.size or 0, g.free or -1, desk.crewText and string.format('; player %.0f hp per tonne: %s', chase.ratio or 0, desk.crewText) or '')) end
  end
  garage = {list = list, total = #list, at = 0, wait = 2, go = go, x = x - dx * 25, y = y - dy * 25, z = z, dx = dx, dy = dy}
  state = 'garage'
end

local function updateGarage()
  local g = garage
  g.wait = g.wait - 1
  if g.wait > 0 then return end
  if g.fresh then -- the last one has had a few frames to settle in
    desk:stock(g.fresh.id, g.fresh.kind, g.fresh.length, g.fresh.width)
    g.fresh = nil
  end
  g.at = g.at + 1
  local item = g.list[g.at]
  if not item then
    garage, state, chase.made = nil, 'idle', true
    return g.go()
  end
  local id, length, width = desk.G.spawn(item.data, g.x, g.y, g.z, g.dx, g.dy)
  if id then g.fresh = {id = id, kind = item.kind, length = length, width = width}
  else
    desk.missing[item.kind] = true
    log('W', logTag, 'could not make a ' .. item.kind)
  end
  g.wait = 4
  say(string.format('Getting the police cars ready: %d of %d. After this there are no more stops, and the next chase starts at once.', g.at, g.total))
end

-- In the city nobody appears next to the player: the patrol cars that are there join, or somebody comes from far away.
-- poses: a list of places out of sight, or nil
function hud.fromTheStreet(poses, size)
  local order, n = chase.order or {}, 0
  for _, entry in ipairs(order.units or {}) do
    if n < size and getObjectByID(entry.id) and desk:adopt(n + 1, entry) then n = n + 1 end
  end
  if n > 0 then return true end
  local p = poses and poses[1]
  return p and desk:join(1, desk:choose(), p[1], p[2], p[3], p[4], p[5]) ~= nil or false
end

local function spawnUnits(poses)
  officers.deal()
  local heated = mode ~= 'auto' and heatPtr[0]
  local from = chase.order and chase.order.heat or startHeatPtr[0]
  chase.heat = heated and heats.new(from) or nil
  chase.need = {speed = 20}
  local size = heated and math.min(#UNITS, heats.PLAN[from].size) or #UNITS
  if chase.patrols then return hud.fromTheStreet(poses, size) end
  for i = 1, size do
    local p = poses[i]
    local u = desk:join(i, desk:choose(), p[1], p[2], p[3], p[4], p[5])
    if not u then return i > 1 end
    u.joining = nil
  end
  return true
end

---------------------------------------------------------------------------------------------------
-- Radio voices
---------------------------------------------------------------------------------------------------

-- The game has a channel for voices in the driver's ear (the rally co-driver uses it): not tied to a place, and loud enough.
local function playClip(name)
  local file = VOICE_FOLDER .. name .. '.ogg'
  local ok, sound = pcall(function() return Engine.Audio.intercomPlayPacenote({filename = file}) end)
  local how = 'intercom'
  if not ok or not sound then
    ok, sound = pcall(Engine.Audio.playOnce, 'AudioGui', file, {volume = 1})
    how = 'menu sound'
  end
  local length = clipLengths[name] or 3.5
  log(ok and sound and 'I' or 'W', logTag, string.format('voice %s: %s, %.1f s', name, ok and sound and 'played as ' .. how or 'could not be played', length))
  return length
end

local function clipNames()
  local names = {}
  for _, file in ipairs(FS:findFiles(VOICE_FOLDER, '*.ogg', 0, true, false)) do
    local name = file:match('([^/\\]+)%.ogg$')
    if clipLengths[name] and not name:find('^[od]%d?_') then names[#names + 1] = name end -- o1_, d_: the first recordings, no longer used
  end
  table.sort(names)
  return names
end

local function updateVoices(dt)
  if not radio then radio = voices.new(clipNames(), playClip) end
  local begins = team.fled and not try.saidStart and mode ~= 'auto'
  if begins then -- who it is and what he has done, before anything else is said
    try.saidStart = true
    if chase.order and chase.order.line then team:say(chase.order.line, 'described', units[1]) end
  end
  if mode == 'auto' or not voicesPtr[0] or hud.jammed() then return radio:quiet() end
  radio:crew(units)
  if begins then radio:news({event = 'chase_on'}) end
  if try.refused then -- he was asked to stop, and did not
    radio:news({event = 'pursuit', seat = units[1] and units[1].seat})
    try.refused = nil
  end
  local pit = team.pit -- the moments nobody announces on the radio
  if pit and pit.phase ~= try.pitPhase and pit.phase == 'strike' then radio:news({event = 'pit_strike', seat = pit.unit and pit.unit.seat}) end
  try.pitPhase = pit and pit.phase
  radio:update(dt)
end

-- for the button: plays any clip
local function playNextClip()
  local names = clipNames() -- looked up again, so new files are found without a restart
  radio = nil
  if not names[1] then return say('No voice clips found.') end
  testClip = math.random(#names) -- there are hundreds, so any of them
  playClip(names[testClip])
  say(string.format('Playing %s, one of %d.', names[testClip], #names))
end

---------------------------------------------------------------------------------------------------
-- One try
---------------------------------------------------------------------------------------------------

local function newTry(speed)
  tracker = pathframe.newTracker()
  team = tactics.new(mode == 'auto' and tactics.CALM or levelPtr[0])
  team.noArrest = mode == 'auto'
  past = history.new()
  if radio then radio:reset() end
  suspect.tele, suspect.route = nil, nil
  for i, u in ipairs(units) do
    local x, y, z, dx, dy = u.x, u.y, u.z, u.dx, u.dy
    u = dispatch.newUnit(u.id, u.name, u.car, u.length, u.width, u.seat)
    u.x, u.y, u.z, u.dx, u.dy, units[i] = x, y, z, dx, dy, u
  end
  desk:leaders()
  grips = surface.new()
  chase.team, chase.lost, chase.unseen, chase.eyes, chase.fast, chase.offFor = team, false, 0, 0, 15, 0
  chase.clouds, chase.jam = nil, 0
  chase.decoy, chase.quiet = nil, 0
  chase.hazards, chase.habits, chase.tip, chase.callIn, chase.searching = nil, learned, 0, nil, false
  chase.patrol = require('/lua/ge/extensions/policecommand/lib/search').new(math.random, function(u, sus) return hud.sight.game():sees(u.x, u.y, u.z, sus.x, sus.y, sus.z) end) -- see lib/sight.lua
  chase.pullover, chase.met, chase.log, chase.how = require('/lua/ge/extensions/policecommand/lib/pullover').new(), false, {}, nil
  chase.lookout, chase.hideout, chase.lastSeen, chase.left = nil, 1, nil, nil
  chase.search = chase.patrol.view -- for the display: active, suspicion, x, y, radius, by
  helicopter.cleanup()
  if chase.gadgets then chase.gadgets:reset(true) end
  if chase.heat then team:setLevel(heats.PLAN[chase.heat.level].team) end
  try = {
    speedKmh = speed and math.floor(speed * 3.6 + 0.5) or nil, time = 0, held = 0, bestHeld = 0, formedAt = nil,
    contacts = 0, boxContacts = 0, touches = {}, touching = {}, sumSq = 0, samples = 0, worst = 0, frames = 0, realTime = 0,
    speedSum = 0, damageStart = {}, trace = {}, given = {}, pedals = {}, jobLog = {}, traceTimer = 0, squeeze = nil, heard = 0, caughtFor = 0, driverLog = {}, out = {}, heatLog = {}, touchedAt = {}, lostFor = 0, freezes = {}, hazards = {}, known = {},
  }
end

-- makes a pursuit car out of it, see fleet.tune
local function tuneUnit(u)
  if mode == 'auto' or not chase.heat or u.out then return end
  local ratio, most, press, boost = fleet.tune(u.car, chase.heat.tier, suspect and suspect.ratio, toughPtr[0])
  command(u.id, string.format('if policecommand_driver then policecommand_driver.tune(%.0f,%.2f,%.3f,%.2f) end', ratio, most, press, boost))
end
local function tuneUnits() for _, u in ipairs(units) do if not u.gone then tuneUnit(u) end end end

local function startUnit(u, speed)
  command(u.id, string.format('extensions.load("policecommand_driver") policecommand_driver.join(%d, %s)', mode == 'auto' and 1 or 2, tostring(speed)))
  u.wasDark = nil
  tuneUnit(u)
  local data = map.objects[u.id]
  try.damageStart[u.id] = data and data.damage or 0
end

local function startUnits()
  for _, u in ipairs(units) do if not u.joining then startUnit(u) end end -- the others start when they have settled, see updateRun
  command(suspect.id, 'extensions.load("policecommand_gadgets")')
  command(suspect.id, 'extensions.load("policecommand_watcher") policecommand_watcher.start()')
  if chase.heat and airPtr[0] then helicopter.prepare() end
end

---------------------------------------------------------------------------------------------------
-- Wrecked police cars and their replacements
---------------------------------------------------------------------------------------------------

-- the car stays where it is, switched off
local function retire(slot, text)
  local u = units[slot]
  if u.out then return end
  -- nothing wrong with it, it only got nowhere: when the chase ends it drives on (see Dispatch:reset)
  u.sound = not u.knocked and not u.broken and (u.downFor or 0) <= 0
  u.out, u.doing, u.text, u.trapped, u.finished = true, nil, text, nil, nil
  u.solo, u.slot, u.goalS, u.goalX, u.path = nil, nil, nil, nil, nil
  command(u.id, 'if policecommand_driver then policecommand_driver.disable() end')
  team.wrecks = team.wrecks or {}
  table.insert(team.wrecks, u) -- so that the others drive round it
  local replace = mode ~= 'auto' and replacePtr[0]
  -- one that wrecks itself on the way, out of sight of the suspect, has not been taken out by anybody
  local alone = u.knocked and try.time - (try.touchedAt[u.id] or -99) > 8 and suspect.x and (u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2 > 60 ^ 2
  team:say(u.name .. (alone and ' crashed far behind, go on without it' or u.knocked and string.format(' took a hit of %.0f g, the crew is out', u.knocked) or ' is disabled') .. (replace and not alone and '. Requesting another unit' or ''), alone and 'crashed' or u.knocked and 'knocked' or 'disabled', u)
  if replace then replacements[#replacements + 1] = {slot = slot, wait = chase.heat and heats.PLAN[chase.heat.level].wait or REPLACE_AFTER} end
  local mine = try.time - (try.touchedAt[u.id] or -99) < 8
  if chase.heat and mine then heats.add(chase.heat, 2.5, 'wrecked ' .. u.name) end
  if chase.log then chase.log[#chase.log + 1] = {what = 'disabled', id = u.id, mine = mine} end
  try.out[#try.out + 1] = {time = try.time, unit = u.name, why = text, x = u.x, y = u.y}
  if mode == 'flee' then -- the AI driver should run from a car that still chases it
    for _, other in ipairs(units) do
      if not other.out then command(suspect.id, string.format('ai.setTargetObjectID(%d)', other.id)) break end
    end
  end
end

local function seen(x, y, z, reach) -- reach: m, further away it is a dot in the distance
  local eye, at = core_camera.getPosition(), vec3(x, y, z + 1.2)
  local dir = at - eye
  local dist = dir:length()
  if dist < 60 then return true end
  if dist > (reach or 380) then return false end
  dir = dir / dist
  if dir:dot(core_camera.getForward()) < 0.4 then return false end
  return castRayStatic(eye, dir, dist) >= dist - 2
end

M.seen = seen

-- extra: a chase that is still going on
local function saveResults(extra)
  if not (results[1] or extra) then return end
  local list = results
  if extra then
    list = {}
    for i, r in ipairs(results) do list[i] = r end
    list[#list + 1] = extra
  end
  savedFile = savedFile or ('/policecommand/boxtest_' .. os.date('%Y-%m-%d_%H%M%S') .. '.json')
  jsonWriteFile(savedFile, {
    version = 8, level = getCurrentLevelIdentifier(), passRule = {error = HOLD_ERROR, time = HOLD_TIME}, tries = list,
    traceColumns = {'time', 'suspectSpeed', 'suspect x', 'y', 'heading', 'then for each unit: metres ahead of suspect', 'metres right of it', 'speed', 'wanted speed', 'driver (0 driving, 1 avoiding, 2 backing or unstuck, 3 turning)', 'x', 'y (a new car takes over the columns of the one it replaces)'},
    heatLogColumns = {'time', 'heat', 'level', 'seconds out of sight', 'police cars', 'grip', 'ground', 'suspect gets driven by its way out', 'frames per second', 'longest frame in ms', 'physics and vehicle Lua of one frame in ms', 'police awake with wrecks', 'most of them allowed when the computer is slow (0 = as planned)', 'police within 40 m', 'police off the road'},
    freezesColumns = {'time', 'seconds the picture stood still'},
    hazardsColumns = {'time', 'what', 'x', 'y', 'direction x', 'y', 'half width', 'suspect metres away'},
    jobLogColumns = {'time', 'unit', 'what it is doing for the team'},
    driverLogColumns = {'time', 'unit', 'driver', 'gear', 'speed', 'rpm', 'way out'},
  }, true)
end

local function beginNextTry()
  local speed = table.remove(queue, 1)
  if not speed then
    local passed = 0
    for _, r in ipairs(results) do if r.pass then passed = passed + 1 end end
    state = 'idle'
    restorePlayer() -- before the cars go, so the camera has somewhere to be
    putAway()
    if mode == 'flee' then say('Chase over: ' .. (results[1] and results[1].reason or '') .. '.')
    else say(string.format('Finished: %d of %d tries passed. Results saved to %s in your BeamNG user folder.', passed, #results, savedFile or '-')) end
    return
  end

  local offset = route.oneWay and 0 or route.radius * 0.5 * trafficSide()
  local sPose, uPoses = startPoses(function(d) return roadline.at(route.points, d) end, START_DIST, offset)
  if not suspect then
    if spare then
      suspect, spare = {id = spare.id, length = spare.length, width = spare.width, speed = 0}, nil
      placeCar(suspect.id, unpack(sPose))
    else
      local x, y, z, dx, dy = unpack(sPose)
      local id, length, width = spawnCar(SUSPECT, groundPosition(x, y, z) + UP, groundRotation(x, y, z, dx, dy), true)
      suspect = id and {id = id, length = length, width = width, speed = 0}
    end
    if not suspect or not spawnUnits(uPoses) then
      state = 'idle'
      table.clear(queue)
      restorePlayer()
      removeCars()
      say('Could not make the test cars. See the console for the reason.', 'E')
      return
    end
    be:enterVehicle(0, getObjectByID(suspect.id)) -- so the camera follows the chase
    local own = previousVehId and getObjectByID(previousVehId)
    if own then
      own:setActive(0) -- your own car would be parked in the way
      previousWasHidden = true
    end
  else
    command(suspect.id, 'ai.setMode("disabled")')
    placeCar(suspect.id, unpack(sPose))
    for i, u in ipairs(units) do
      command(u.id, 'if policecommand_driver then policecommand_driver.off() end ai.setMode("disabled")')
      placeCar(u.id, unpack(uPoses[i]))
    end
  end
  newTry(speed)
  try.targetSpeed = speed
  if mode == 'flee' then try.speedKmh = nil end
  state, timer = 'settle', SETTLE_TIME
  say(mode == 'flee' and 'The AI driver makes a run for it.' or string.format('Try %d: %d km/h', #results + 1, try.speedKmh))
end

local function crewList()
  local list = {}
  for i, u in ipairs(units) do
    local o = u.officer
    list[i] = {name = u.name, seat = u.seat, car = u.kind, lead = u.lead and true or nil, officer = o and (o.word or o.kind or o.name) or nil}
  end
  return list
end

-- How the computer copes, once a second in the recording: a full game log cannot hide it there
local pace = {time = 0, frames = 0, worst = 0, raw = {}}
M.countFrame = function(dtReal) pace.time, pace.frames, pace.worst = pace.time + dtReal, pace.frames + 1, math.max(pace.worst, dtReal) end
M.frameLine = function()
  local fps, worst = pace.time > 0 and math.floor(pace.frames / pace.time + 0.5) or 0, math.floor(pace.worst * 1000 + 0.5)
  pace.time, pace.frames, pace.worst = 0, 0, 0
  pcall(function() Engine.Debug.getLastPerformanceMetrics(pace.raw) end)
  local close, off = 0, 0
  for _, u in ipairs(units) do
    if not u.gone and u.x and suspect and suspect.x then
      if (u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2 < 1600 then close = close + 1 end
      if u.offRoad and not u.out then off = off + 1 end
    end
  end
  return fps, worst, math.floor((tonumber(pace.raw.PhysicsAndVLUA) or 0) * 10 + 0.5) / 10, desk and desk:awake() or #units, chase.fewer or 0, close, off
end

local function summary(reason)
  local pass = try.bestHeld >= HOLD_TIME
  local damage = 0
  for id, before in pairs(try.damageStart) do
    local data = map.objects[id]
    if data then damage = damage + math.max(0, (data.damage or 0) - before) end
  end
  local r = {
    mode = mode, speedKmh = try.speedKmh, pass = pass, reason = reason, contactsInBox = try.boxContacts, touches = try.touches, heldSeconds = try.bestHeld, formedAfter = try.formedAt,
    contacts = try.contacts, unitDamage = damage, worstError = try.worst,
    averageError = try.samples > 0 and math.sqrt(try.sumSq / try.samples) or nil,
    averageSuspectKmh = try.time > 0 and try.speedSum / try.time * 3.6 or 0,
    fps = try.realTime > 0 and try.frames / try.realTime or 0,
    squeezeStopped = try.squeeze and try.squeeze.stopped or nil, trace = try.trace, given = try.given, pedals = try.pedals, limits = try.limits,
    level = team.level, plays = team.plays, turnsAround = team.turns, gaveWay = team.passes, rollingBlocks = team.rollings, boxPlans = team.boxes, boxesShut = team.boxesShut, boxEnds = team.boxEnds, roles = team.roleTime, jobSwaps = team.swaps, cutoffs = team.cutoffs, blocks = team.blocks, driverLog = try.driverLog, jobLog = try.jobLog, out = try.out, joined = desk and desk.sent, heatLog = try.heatLog, heatNews = chase.heat and chase.heat.news, squeezes = team.tricks, squeezesWon = team.tricksWon, badPlaces = team.trouble, pitHits = team.hits, radio = team.events, caughtAt = try.caughtAt, grip = try.grip,
    freezes = try.freezes, hazards = try.hazards, limping = suspect and suspect.limp or nil, learned = mode ~= 'auto' and habits.words(learned) or nil, helicopterSaw = try.airSaw, gadgets = chase.gadgets and chase.gadgets:report() or nil, calls = try.tips, tough = toughPtr[0], suspectPower = suspect and suspect.power, suspectWeight = suspect and suspect.weight, crew = crewList(),
  }
  return r, pass, damage
end

local function record(reason)
  local r, pass, damage = summary(reason)
  results[#results + 1] = r
  saveResults()
  log('I', logTag, string.format('try %d, %d km/h: %s (%s), held %.1f s, formed after %s s, contacts %d (%d while boxed in), damage %.0f, %.0f fps',
    #results, r.speedKmh or 0, pass and 'PASS' or 'FAIL', reason, r.heldSeconds, r.formedAfter and string.format('%.1f', r.formedAfter) or '-', r.contacts, r.contactsInBox, damage, r.fps))
end

-- The recording is written when the chase is over. Also when the game is paused, so that it can be looked at in the middle of a chase
local pausedFor, savedAt = 0, 0
local function saveWhenPaused(dtReal, dtSim)
  if dtSim > 0 or state ~= 'run' or not try then pausedFor = 0 return end
  if try.time < savedAt then savedAt = 0 end -- a new chase
  local before = pausedFor
  pausedFor = pausedFor + dtReal
  if before > 0.5 or pausedFor <= 0.5 or try.time - savedAt < 5 then return end
  savedAt = try.time
  local ok, problem = pcall(function() saveResults((summary('still going on'))) end)
  log(ok and 'I' or 'E', logTag, ok and 'Paused: the recording so far is saved in ' .. tostring(savedFile) or 'The recording could not be saved: ' .. tostring(problem))
end

local function finishTry(reason)
  record(reason)
  beginNextTry()
end

---------------------------------------------------------------------------------------------------
-- Start and stop
---------------------------------------------------------------------------------------------------

-- The window, its key and what the police and the suspect think: only for whoever works on this
function hud.debug()
  local career = beamforspeed_career
  return career and career.debug and career.debug() and true or false
end

-- The display on the screen (ui/modules/apps/PoliceChaseHud). It shows itself when messages come and goes away when they stop.
function hud.send(dtReal, paused)
  hud.wait = hud.wait - dtReal
  if hud.wait > 0 or not suspect or not suspect.x or try.busted then return end
  hud.wait = 0.05
  hud.feed = hud.feed or hud.lib.new()
  local i, data = hud.input, map.objects[suspect.id]
  i.now, i.real, i.paused, i.hideStock = try.time, os.clock(), paused, hud.hide[0]
  i.suspect, i.units, i.coming, i.wrecked = suspect, units, #replacements, #wrecks
  i.damage = data and data.damage or nil
  hud.damageStart = hud.damageStart or i.damage
  i.damageStart = hud.damageStart
  i.heat, i.levels, i.names = chase.heat, heats.LEVELS, heats.NAMES
  i.unseen, i.lost, i.tip, i.lostFor = chase.unseen, chase.lost and (chase.tip or 0) <= 0, chase.tip, try.lostFor
  i.dropAt = chase.dropAt
  i.trail, i.giveUp = chase.heat and hud.trail() or nil, chase.heat and heats.giveUp(chase.heat) or nil
  i.search, i.lookout = chase.search, chase.lookout
  i.fled, i.caught, i.arrest = team.fled and true or false, team.caught and true or false, team.arrest.meter
  i.gadgets, i.air = chase.gadgets, helicopter.active() and helicopter.state() or nil
  i.sites, i.strips = desk and desk.sites, desk and desk.strips
  local entry = team.events[#team.events]
  if entry and not entry.who then
    entry.who = 'Command'
    for _, u in ipairs(units) do if entry.seat and u.seat == entry.seat then entry.who = u.name end end
  end
  i.radio, i.idle = entry, nil
  i.warnings, i.alert = hud.warnings and hud.warnings.list or nil, hud.warnings and hud.warnings.alert or nil
  hud.last = hud.feed:build(i)
  if not hud.last then return end
  guihooks.trigger('PoliceChaseHud', hud.last)
  hud.streets(suspect.x, suspect.y, i.real)
end
function hud.streets(x, y, real)
  local g = map.getGraphpath()
  local streets = g and hud.feed:roads(g.graph, g.positions, g.radius, x, y, real)
  if streets then guihooks.trigger('PoliceChaseRoads', streets) end
end

-- Between two chases, as long as Beam for Speed runs: only the player's own car
function hud.quiet(dtReal, paused)
  hud.wait = hud.wait - dtReal
  if hud.wait > 0 or (hud.hold or 0) > 0 then return end
  hud.wait = 0.05
  local veh = getPlayerVehicle(0)
  local data = veh and map.objects[veh:getID()]
  if not data or veh:getJBeamFilename() == 'unicycle' then return hud.away() end
  local i, id = hud.idleInput or {idle = true, suspect = {}}, veh:getID()
  hud.idleInput = i
  if i.car ~= id or not hud.feed then i.car, i.damageStart = id, data.damage end
  hud.feed = hud.feed or hud.lib.new()
  local x, y, z = center(veh)
  local dir, vel, s = veh:getDirectionVector(), veh:getVelocity(), i.suspect
  local flat = math.max(0.01, math.sqrt(dir.x * dir.x + dir.y * dir.y))
  s.id, s.x, s.y, s.z, s.dx, s.dy, s.vx, s.vy = id, x, y, z, dir.x / flat, dir.y / flat, vel.x, vel.y
  s.speed = math.sqrt(vel.x * vel.x + vel.y * vel.y)
  i.now, i.real, i.paused, i.hideStock, i.damage = os.clock(), os.clock(), paused, hud.hide[0], data.damage
  local message = hud.feed:build(i)
  if not message then return end
  hud.awake = true
  guihooks.trigger('PoliceChaseHud', message)
  hud.streets(x, y, i.real)
end
function hud.away() -- nothing to show any more
  if not hud.awake then return end
  hud.awake, hud.feed = false, nil
  guihooks.trigger('PoliceChaseHud', hud.lib.ending('stopped'))
end

-- what is about to happen to the player: sounds, marks and words
function hud.warn(dt)
  local w = hud.warnings
  if not w then
    w = require('/lua/ge/extensions/policecommand/lib/warnings').new(function(name)
      if hud.sounds[0] then hud.play(name) end
    end)
    hud.warnings, hud.S = w, {}
  end
  if hud.warnedTry ~= try then hud.warnedTry = try; w:reset() end
  local S, h = hud.S, chase.heat
  S.suspect, S.units, S.sites, S.gadgets = suspect, units, desk and desk.sites, chase.gadgets
  S.heat, S.heatName, S.lost, S.caught = h and h.level, h and heats.NAMES[h.level], chase.lost and (chase.tip or 0) <= 0, team.caught or not team.fled
  w:update(dt, S)
end
function hud.stop(how) -- 'escaped' or 'stopped'
  if hud.feed and hud.last then
    guihooks.trigger('PoliceChaseHud', hud.lib.ending(how, hud.last))
    hud.hold = how == 'escaped' and 5 or 0.2 -- s, the last words stay for a moment
  end
  hud.awake = false
  hud.feed, hud.last, hud.damageStart, hud.wait = nil, nil, nil, 0
end

local ENDS = {['You got away!'] = 'escaped', ['Busted.'] = 'busted', ['Fined.'] = 'fined', ['All police cars are out.'] = 'over'}
local function stop(text)
  local how = ENDS[text]
  hud.stop(how == 'escaped' and 'escaped' or 'stopped')
  local wasRunning = state ~= 'idle'
  if state == 'run' and try then record(text or 'stopped by you') end
  if chase.gadgets then chase.gadgets:reset() end
  if suspect then command(suspect.id, 'if policecommand_watcher then policecommand_watcher.stop() end if policecommand_fugitive then policecommand_fugitive.stop() end') end
  state = 'idle'
  table.clear(queue)
  if wasRunning and mode ~= 'player' then restorePlayer() end
  chase.how, chase.order, chase.lookout = how, nil, nil
  putAway(how and mode == 'player' and chase.world and chase.world.keep) -- in the city they drive home, and wrecks wait for the tow truck
  previousVehId, previousWasHidden = nil, false
  try, route, tracker, team, past = nil, nil, nil, nil, nil
  if text or wasRunning then say((text or 'Stopped.') .. (savedFile and ' Results saved.' or '')) end
end

local function canStart()
  if state ~= 'idle' then return false end
  if not getCurrentLevelIdentifier() then say('Load a map first.') return false end
  if gameplay_walk and gameplay_walk.isWalking() then say('Get into a car first.') return false end
  if gameplay_traffic and gameplay_traffic.getState() ~= 'off' then say('Turn traffic off first, so nothing gets in the way.') return false end
  if not getPlayerVehicle(0) then say('Spawn a car first and park it on a long, straight road.') return false end
  savedFile = nil
  return true
end

local function startAuto(speedsKmh, tries)
  if not canStart() then return end
  local own = getPlayerVehicle(0)
  local fastest = 0
  table.clear(queue)
  table.clear(results)
  for _, kmh in ipairs(speedsKmh) do
    fastest = math.max(fastest, kmh / 3.6)
    for _ = 1, tries do queue[#queue + 1] = kmh / 3.6 end
  end
  route = nearestRoute(own:getPosition(), own:getDirectionVector(), START_DIST + fastest * TRY_TIME)
  if not route or route.length < START_DIST + 300 then
    table.clear(queue)
    say(route and string.format('This road only runs straight for %d m. Try a highway.', route.length) or 'No road found here. Park on a road, facing the way to go.')
    route = nil
    return
  end
  if route.length < START_DIST + fastest * 50 then
    log('W', logTag, string.format('Road is %d m long, so the fastest tries may run out of road', route.length))
  end
  mode = 'auto'
  openGarage(function()
    previousVehId = own:getID()
    beginNextTry()
  end)
end

-- The suspect is on the move already: they come up the road behind it, one after the other and up to speed. nil when there is no road to do that on
local function posesBehind(x, y, z, dx, dy, speed)
  local back = nearestRoute(vec3(x, y, z), vec3(-dx, -dy, 0), 500)
  if not back then return end
  local from, poses = roadline.progress(back.points, x, y), {}
  local off = back.oneWay and 0 or back.radius * 0.5 * trafficSide()
  for i = 1, #UNITS do
    local d = from + math.max(45, speed * 1.4) + 14 * (i - 1)
    if d > back.length - 5 then return end
    local p, bx, by = roadline.at(back.points, d)
    poses[i] = {p.x - by * off, p.y + bx * off, p.z, -bx, -by} -- the route runs backwards, they do not
  end
  return poses
end

-- one place on the road that the player cannot see, far enough away, for a car that drives towards the player
function hud.farPoses(x, y, z, dx, dy)
  for _, way in ipairs({-1, 1}) do
    local road = nearestRoute(vec3(x, y, z), vec3(dx * way, dy * way, 0), 700)
    if road then
      local from = roadline.progress(road.points, x, y)
      local off = road.oneWay and 0 or road.radius * 0.5 * trafficSide()
      for d = 220, 640, 30 do
        if from + d > road.length - 5 or road.oneWay and way == 1 then break end
        local p, bx, by = roadline.at(road.points, from + d) -- the route leads away from the player, the car comes towards it
        local px, py = p.x - by * off, p.y + bx * off
        if (px - x) ^ 2 + (py - y) ^ 2 > 150 * 150 and not M.seen(px, py, p.z) and desk:free(px, py) then return {{px, py, p.z, -bx, -by}} end
      end
    end
  end
end

-- nobody could be sent from here: tried again in a second, the police know that something is up
local function chasePlayer()
  local own = getPlayerVehicle(0)
  if not own then return say('Get into a car first.') end
  table.clear(queue)
  table.clear(results)
  route = nil
  local x, y, z = center(own)
  local dir = own:getDirectionVector()
  local len = math.sqrt(dir.x * dir.x + dir.y * dir.y)
  local dx, dy = dir.x / len, dir.y / len
  local _, poses = startPoses(function(d) return {x = x + dx * d, y = y + dy * d, z = z}, dx, dy end, 0, 0)
  local speed = own:getVelocity():length()
  local moving = speed > 6 and posesBehind(x, y, z, dx, dy, speed)
  if chase.patrols then moving = hud.farPoses(x, y, z, dx, dy) end
  if not spawnUnits(moving or not chase.patrols and poses) then
    if chase.patrols then return hud.callAgain() end
    removeCars()
    say('Could not spawn the police cars. See the console for the reason.', 'E')
    return
  end
  suspect = {id = own:getID(), length = own:getInitialLength(), width = own:getInitialWidth(), speed = 0}
  be:enterVehicle(0, own)
  newTry(nil)
  state, timer = 'settle', (moving or chase.patrols) and 0.05 or SETTLE_TIME
  if chase.patrols then
    team.fled = speed > 6
    local by = {}
    for _, entry in ipairs(chase.order and chase.order.units or {}) do by[entry.id] = true end
    for _, u in ipairs(units) do if not by[u.id] then u.joining, u.start = 0.7, 20 end end
  elseif moving then for _, u in ipairs(units) do u.joining, u.start = 0.7, math.max(12, math.min(40, speed * 1.05)) end end
  say(moving and 'They are after you.' or 'Drive off when you like. They are after you.')
end

-- o, all optional: heat = level to start with, units = patrol cars that are there already ({id, car, length, width, x, y, z, dx, dy, speed}), why = for the log
local function startOnPlayer(o)
  if type(o) ~= 'table' then o = nil end
  if state ~= 'idle' and mode == 'player' then return M.raise(o and o.heat, o and o.why) end
  if not canStart() then return end
  mode, chase.order, hud.calls = 'player', o, 0
  openGarage(chasePlayer)
  return true
end
function hud.callAgain()
  hud.calls = (hud.calls or 0) + 1
  if hud.calls > 45 then
    chase.order = nil
    return say('No police car could get to you.', 'W')
  end
  garage, state = {list = {}, total = 0, at = 0, wait = 60, go = chasePlayer}, 'garage'
end

-- makes the police cars now, for a chase that starts later while the player drives: every new car stops the picture for a moment
local function prepare()
  if not canStart() then return false end
  mode = 'player'
  openGarage(function() say('Ready.') end)
  return true
end

-- an AI driver runs from the police while you watch
local function startFlee()
  if not canStart() then return end
  local own = getPlayerVehicle(0)
  table.clear(queue)
  table.clear(results)
  route = nearestRoute(own:getPosition(), own:getDirectionVector(), START_DIST + 200)
  if not route or route.length < START_DIST + 60 then
    route = nil
    return say('Park on a road with a bit of space in front of you first.')
  end
  mode = 'flee'
  openGarage(function()
    previousVehId = own:getID()
    queue[1] = 0
    beginNextTry()
  end)
end

local function squeeze()
  if state == 'run' and try and not try.squeeze then
    try.squeeze = {stillTime = 0}
    team:setLevel(tactics.FIRM)
  end
end

---------------------------------------------------------------------------------------------------
-- What you see
---------------------------------------------------------------------------------------------------

local PLAN = {follow = 'Traffic stop', chase = 'Catching up', box = 'Boxing you in', press = 'Slowing you down', pin = 'Surrounding you', pit = 'PIT manoeuvre', ram = 'Bumping you', rolling = 'Rolling roadblock in front of you'}

-- the police talk about "you"; with an AI suspect that has to be "it"
local function forViewer(text)
  if not text then return 'Working on it' end
  if mode == 'player' then return text end
  return (text:gsub('your', 'its'):gsub('you', 'it'))
end

local function updateLabels(dt)
  for _, u in ipairs(units) do
    local text = forViewer(u.text or '')
    if team.caught then text = 'Suspect in custody'
    elseif u.doing == 'getting unstuck' then text = 'Stuck, trying another way out'
    elseif u.doing == 'turning around' then text = 'Turning around'
    elseif u.doing == 'handbrake turn' then text = 'Handbrake turn!'
    elseif u.doing == 'no room to turn' then text = 'Too narrow to turn here, going on to a wider place'
    elseif u.doing == 'waiting at the spikes' then text = 'Waiting in front of the spikes'
    elseif u.doing == 'waiting, the road is blocked' then text = 'Waiting, the road is blocked'
    elseif u.doing == 'avoiding an obstacle' then text = text .. ' (dodging an obstacle)'
    elseif (u.stillFor or 0) > 2 and (u.wantSpeed or 0) > 1.5 then text = 'Held up' end
    -- only show what lasts, so the words do not flicker
    u.newFor = text == u.newText and (u.newFor or 0) + dt or 0
    u.newText = text
    if not u.label or u.newFor > 0.25 then u.label = text end
  end
  while try.heard < #team.events do
    try.heard = try.heard + 1
    local entry = team.events[try.heard]
    local text = forViewer(entry.text)
    log('I', logTag, string.format('radio %.1f s: %s', try.time, text))
    if entry.event == 'box' then -- the leader hands out the places
      entry.spots = {}
      for _, u in ipairs(units) do
        if u.seat and u.slot and not u.solo then entry.spots[u.seat] = u.slot:find('^side') and (u.side == -1 and 'left' or 'right') or (u.slot == 'front' or u.slot == 'rear') and u.slot or nil end
      end
    end
    if radio and voicesPtr[0] and mode ~= 'auto' then radio:news(entry) end
    if radioPtr[0] and mode ~= 'auto' and not hud.seen then ui_message('Police radio: ' .. text, 4, 'policecommand') end
  end
end

local function drawLabels()
  if labelsPtr[0] then
    local meter = team.arrest.meter
    if meter > 0.02 and team.fled and not hud.seen then
      local text = team.caught and ' In custody ' or string.format(' Arrest: %d%% ', math.floor(meter * 100))
      debugDrawer:drawTextAdvanced(vec3(suspect.x, suspect.y, tracker.z + 2.4), String(text), ColorF(1, 1, 1, 1), true, false, team.caught and ColorI(24, 120, 70, 210) or ColorI(170, 40, 34, 210))
    end
    for _, w in ipairs(wrecks) do
      debugDrawer:drawTextAdvanced(vec3(w.x, w.y, w.z + 1.6), String(string.format(' %s: disabled ', w.name)), ColorF(0.68, 0.70, 0.72, 1), true, false, ColorI(11, 13, 16, 170))
    end
  end
  for i, u in ipairs(units) do
    local c = COLORS[i]
    local color = ColorF(c[1], c[2], c[3], 1)
    if labelsPtr[0] and u.label and not u.gone then
      debugDrawer:drawTextAdvanced(vec3(u.x, u.y, u.z + 1.6), String(string.format(' %s: %s ', u.name, u.label)), color, true, false, ColorI(11, 13, 16, 200))
    end
    if u.gone then -- hidden, nothing to show
    elseif spotsPtr[0] and u.goalS then -- a car-sized box on the road where this unit wants to be
      local corners = {}
      local cx, cy, cz, cdx, cdy = tracker:pointAt(u.goalS, u.goalL)
      for k, q in ipairs({{0.5, -0.5}, {0.5, 0.5}, {-0.5, 0.5}, {-0.5, -0.5}}) do
        local x, y = cx + cdx * q[1] * u.length + cdy * q[2] * u.width, cy + cdy * q[1] * u.length - cdx * q[2] * u.width
        local ground = be:getSurfaceHeightBelow(vec3(x, y, cz + 1.5))
        if ground > cz then ground = cz - 0.6 end -- that is the roof of a car, not the road
        corners[k] = vec3(x, y, ground + 0.1)
      end
      for k = 1, 4 do debugDrawer:drawLine(corners[k], corners[k % 4 + 1], color) end
      local x, y, z = tracker:pointAt(u.goalS, u.goalL)
      debugDrawer:drawTextAdvanced(vec3(x, y, z), String(' ' .. u.name .. ' wants to be here '), color, true, false, ColorI(11, 13, 16, 170))
    elseif spotsPtr[0] and u.solo and u.goalX then
      local pos = vec3(u.goalX, u.goalY, u.z + 3)
      pos.z = be:getSurfaceHeightBelow(pos) + 1
      debugDrawer:drawTextAdvanced(pos, String(' ' .. u.name .. ' is going here '), color, true, false, ColorI(11, 13, 16, 170))
    end
  end
end

-- everything the two thinking windows need
local function view()
  return {
    mode = mode, team = team, units = units, suspect = suspect, tracker = tracker, try = try, history = past,
    replacements = replacements, wrecks = wrecks, colors = COLORS, heat = chase.heat, plan = chase.heat and heats.PLAN[chase.heat.level], maxCars = maxCarsPtr[0], lost = chase.lost, unseen = chase.lost and try and try.lostFor or chase.unseen, giveUp = chase.heat and heats.giveUp(chase.heat), supportIn = desk and desk.supportIn, ground = surface.word,
    air = helicopter.active() and helicopter.state() or nil, hazards = chase.hazards, learned = mode ~= 'auto' and habits.words(learned) or nil,
    say = forViewer, limit = mode == 'flee' and FLEE_TIME or nil, roadWidth = route and route.radius * 2,
  }
end

---------------------------------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------------------------------

local DOING = {['avoiding an obstacle'] = 1, ['getting unstuck'] = 2, ['backing up'] = 2, ['turning around'] = 3, ['handbrake turn'] = 3, ['no room to turn'] = 3, ['waiting at the spikes'] = 1, ['waiting, the road is blocked'] = 1}

-- Where each police car is on its road: middle line, direction, room left and right. One car per turn, looking up roads is not free;
-- a car that is turning round or clearing a roadblock gets every other turn.
local onRoadTimer, onRoadNext, urgentNext = 0, 0, false
-- How many metres next to the road are flat and empty, up to 5: only there a police car may swing out to turn round.
-- side: -1 left, 1 right. Looked at in three places, so that nothing between them is missed by a car's length.
local function flatBeside(x, y, z, dx, dy, half, side)
  local best = 8 -- as far as the driver may use it for one wide swing
  for along = -5, 5, 5 do
    local px, py = x + dx * along, y + dy * along
    local function height(out) return be:getSurfaceHeightBelow(vec3(px + dy * out * side, py - dx * out * side, z + 2)) end
    local before = height(half - 0.3)
    if math.abs(before - z) > 2 then return 0 end
    local from = vec3(px + dy * (half - 0.3) * side, py - dx * (half - 0.3) * side, before + 0.6)
    best = math.min(best, castRayStatic(from, vec3(dy * side, -dx * side, 0), 9) - 0.8)
    for out = 1, 8 do
      local now = height(half + out)
      if out > best then break end
      if math.abs(now - before) > 0.22 then best = out - 1 break end -- a ditch, a kerb or a slope
      before = now
    end
    if best < 1 then return 0 end
  end
  return best
end

local function updateOnRoad(dt)
  onRoadTimer = onRoadTimer - dt
  if onRoadTimer > 0 then return end
  onRoadTimer, onRoadNext, urgentNext = 0.05, onRoadNext % #units + 1, not urgentNext
  local u, graphpath = units[onRoadNext], map.getGraphpath()
  if urgentNext then
    local oldest
    for _, other in ipairs(units) do
      if not other.out and (DOING[other.doing] == 3 or other.solo and other.solo.job == 'post') and (not oldest or (other.roadAt or 0) < (oldest.roadAt or 0)) then oldest = other end
    end
    u = oldest or u
  end
  if not u or u.out or not graphpath then return end
  local n1, n2, dist = map.findClosestRoad(vec3(u.x, u.y, u.z))
  u.roadAt = try.time
  local p1, p2 = n1 and graphpath.positions[n1], n2 and graphpath.positions[n2]
  if not p1 or not p2 or dist > 25 then u.road, u.edges, u.offRoad = nil, nil, n1 ~= nil return end
  local ex, ey = p2.x - p1.x, p2.y - p1.y
  local len = math.max(0.1, math.sqrt(ex * ex + ey * ey))
  ex, ey = ex / len, ey / len
  local t = math.max(0, math.min(len, (u.x - p1.x) * ex + (u.y - p1.y) * ey))
  local r1, r2 = graphpath.radius[n1] or 4, graphpath.radius[n2] or 4
  local half = r1 + (r2 - r1) * t / len
  u.offRoad = dist > math.max(r1, r2) + 1
  if ex * u.dx + ey * u.dy < 0 then ex, ey = -ex, -ey end -- in the direction the car is facing
  local x, y = p1.x + (p2.x - p1.x) * t / len, p1.y + (p2.y - p1.y) * t / len
  local road = u.road or {}
  road[1], road[2], road[3], road[4], road[5], road[6] = x, y, ex, ey, half, half
  road[7], road[8] = flatBeside(x, y, u.z, ex, ey, half, -1), flatBeside(x, y, u.z, ex, ey, half, 1)
  u.road = road
  local edges = u.edges or {}
  edges.left, edges.right = openBeside(x, y, u.z, ex, ey, half, -1), openBeside(x, y, u.z, ex, ey, half, 1)
  u.edges = edges
end

-- Is there a shoulder next to the road ahead that a car can put two wheels on: flat and nothing standing on it?
local shoulderTimer, shoulderLeft, shoulderRight = 0, 0, 0
local function updateShoulders(dt)
  shoulderTimer = shoulderTimer - dt
  if shoulderTimer > 0 then return end
  shoulderTimer = 0.3
  shoulderLeft, shoulderRight = 0, 0
  if not route or tracker.wayOff or suspect.speed < 4 then return end
  local function height(x, y, z) return be:getSurfaceHeightBelow(vec3(x, y, z + 1.5)) end
  for _, side in ipairs({-1, 1}) do
    local ok, last = true, nil
    for d = -4, 38, 14 do
      local x, y, z, dx, dy = tracker:pointAt(d, (tracker.roadOffset or 0) * -1) -- on the middle of the road
      local edge, out = (route.radius - 0.4) * side, (route.radius + 1.3) * side
      local z1 = height(x + dy * edge, y - dx * edge, z)
      local px, py = x + dy * out, y - dx * out
      local z2 = height(px, py, z)
      if math.abs(z2 - z1) > 0.45 then ok = false break end
      local p = vec3(px, py, z2 + 0.6)
      if last then
        local dir = p - last
        local len = dir:length()
        if len > 0.5 and castRayStatic(last, dir / len, len) < len - 0.1 then ok = false break end
      end
      last = p
    end
    if side < 0 then shoulderLeft = ok and 1.3 or 0 else shoulderRight = ok and 1.3 or 0 end
  end
end

-- how much road there is on both sides of the suspect
local function surroundings()
  local env = {
    roomLeft = 5, roomRight = 5, offRoad = tracker.wayOff and true or false, grip = 1, spikes = desk.spikesAhead, hazards = chase.hazards, habits = learned, lane = trafficSide(), lost = chase.lost, tip = (chase.tip or 0) > 0, heat = chase.heat and chase.heat.tier or nil, fury = mode ~= 'auto' and ({0.6, 1, 1.4})[toughPtr[0]] or nil, unseen = chase.unseen, patrol = chase.lost and chase.patrol or nil,
    gripAt = function(x, y) return surface.at(grips, x, y) end,
  }
  local offset = tracker.roadOffset
  if route and offset then
    env.roomLeft, env.roomRight = route.radius + 0.3 + offset, route.radius + 0.3 - offset
    env.shoulderLeft, env.shoulderRight = shoulderLeft, shoulderRight
  end
  local sum, n = 0, 0
  for _, u in ipairs(units) do if u.grip and not u.out then sum, n = sum + u.grip, n + 1 end end
  if n > 0 then env.grip = math.max(0.35, sum / n) end
  if net and route and mode ~= 'auto' then
    local ahead = {}
    for i = 2, #route.nodes do ahead[i - 1] = route.nodes[i] end
    env.net = net
    env.road = {x = suspect.x, y = suspect.y, dx = tracker.dx, dy = tracker.dy, speed = suspect.speed, n1 = route.nodes[1], n2 = route.nodes[2], ahead = ahead, loop = loop}
  end
  return env
end

local function carList(cars)
  if not cars or not cars[1] then return '' end
  local out = {}
  for i, v in ipairs(cars) do out[i] = string.format('%.2f', v) end
  return table.concat(out, ',')
end

-- What a police car should be ready for: 1 = it waits, engine up, and has to be gone in a moment; 2 = go, now. See V/driver.lua
local WAITING = {lead = true, side = true, gate = true, post = true}
local function start(u)
  if u.launch then return 2 end
  if u.ready then return 1 end
  if (u.wantSpeed or 0) > 0.25 or not u.solo or not WAITING[u.solo.job] or not u.x or suspect.speed < 4 then return 0 end
  local d = math.sqrt((u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2)
  if d > 260 or d > suspect.speed * 7 + 30 then return 0 end
  u.ready = true
  return 1
end

-- The helicopter comes when it gets serious. As long as it sees the suspect, so does everybody.
local AIR_LEVEL, AIR_LEAVES = 6, 3
local function updateAir(dt)
  local heat = chase.heat
  if airPtr[0] and heat and team.fled and not team.caught and heat.level >= AIR_LEVEL then helicopter.start()
  elseif not airPtr[0] or not heat or not team.caught and heat.level <= AIR_LEAVES then helicopter.stop() end -- it flies off by itself
  if not helicopter.active() then return end
  suspect.radio = chase.eyes < 1.5 -- the cars on the ground tell it where to look
  suspect.path = route and route.points
  chase.airSees = helicopter.update(dt, suspect) and not hud.jammed()
  if chase.airSees then chase.unseen, try.airSaw = chase.lost and chase.unseen or 0, (try.airSaw or 0) + dt end
  local event, text = helicopter.news()
  if event then team:say(text, event) end
end

-- Drawing is only for the eyes: a fault there is reported once and must never stop the chase
local faults = {}
local function safely(name, fn, ...)
  local ok, problem = pcall(fn, ...)
  if ok or faults[name] then return end
  faults[name] = tostring(problem)
  log('E', 'policecommand', name .. ' can not be drawn: ' .. faults[name])
end

-- EMP and grappler
local gadgetSuspect = {}
local function updateGadgets(vx, vy, dir, dt, dtReal)
  if mode == 'auto' or not chase.heat then return end
  local gadgets = chase.gadgets or gadgetLib.new(gadgetView.game(command))
  chase.gadgets = gadgets
  if dt <= 0 then return end
  if team.caught then return gadgets:reset() end
  local s = gadgetSuspect
  s.id, s.x, s.y, s.z, s.dx, s.dy, s.vx, s.vy = suspect.id, suspect.x, suspect.y, suspect.z, dir.x, dir.y, vx, vy
  s.speed, s.length, s.width, s.mass = suspect.speed, suspect.length, suspect.width, suspect.weight
  if beamforspeed_main and beamforspeed_main.boost and mode == 'player' then s.boost, s.nitro = beamforspeed_main.boost() end
  local on = gadgetsPtr[0] and try.time > 10 and not team.follow and team.fled and not team.caught and not chase.lost and not hud.jammed()
  gadgets:update(dt, s, units, on and chase.heat.tier or 0)
  for _ = 1, 3 do
    local e = gadgets:news()
    if not e then break end
    team:say(e.text, e.event, e.unit)
  end
  for _, u in ipairs(units) do
    local x, y, z, speed = gadgets:orders(u.id) -- it stays behind the suspect while it charges, aims or pulls
    if x and not u.out then u.aimX, u.aimY, u.aimZ, u.wantSpeed, u.push, u.path = x, y, z, speed, true, nil end
    u.text = not u.out and gadgets:doing(u.id) or u.text
  end
  safely('The warnings', gadgetView.show, gadgets, s, dtReal, mode == 'flee' and forViewer or nil, hud.seen)
end

-- The beginning of a chase out of the traffic. turns: s the first ones have to turn round and get going, so long they know where it drives. sees: m a car behind it
-- sees ahead at first. grace: s they still count as seeing it while they turn round, and no longer. trail, time: s out of sight until it counts as lost, for the first s of the chase
hud.FIRST = {turns = 25, sees = 430, trail = 14, time = 45, grace = 4}
function hud.trail() -- s they keep the trail without seeing it
  local t = heats.SEARCH[chase.heat.level].trail
  return try.time < hud.FIRST.time and math.max(hud.FIRST.trail, t) or t
end
-- Heat, line of sight and what kind of cars are needed
local seenTimer, seenNext, heatTimer = 0, 0, 0
local function updateHeat(active, vx, vy, dt)
  local heat = chase.heat
  chase.fast = chase.fast + (math.max(8, suspect.speed) - chase.fast) * math.min(1, dt / 12)
  chase.offFor = tracker.wayOff and chase.offFor + dt or math.max(0, chase.offFor - 2 * dt)
  chase.need.speed, chase.need.offRoad = chase.fast, chase.offFor > 6
  if not heat or team.caught then
    chase.lost, chase.lookout = false, nil
    if chase.patrol then chase.patrol:stop(units) end
    updateAir(dt)
    return
  end

  -- can anybody see it? One police car per look.
  chase.unseen, chase.eyes = chase.unseen + dt, chase.eyes + dt -- anybody, and police cars only
  chase.hideIn = (chase.hideIn or 0) - dt
  if chase.hideIn <= 0 then -- how well the trees hide it: only off the road, and it takes a moment both ways
    chase.hideIn = 0.4
    local ok, now = pcall(helicopter.thicket, suspect.x, suspect.y, suspect.z)
    now = ok and now or 0
    suspect.hide = (suspect.hide or now) + (now - (suspect.hide or now)) * 0.3
  end
  seenTimer = seenTimer - dt
  if seenTimer <= 0 and active[1] and not chase.lost then -- in a search it is not that simple, see lib/search.lua
    seenTimer, seenNext = 0.12, seenNext % #active + 1
    local u = active[seenNext]
    local rx, ry = suspect.x - u.x, suspect.y - u.y
    local dist = math.sqrt(rx * rx + ry * ry)
    local infront = dist < 1 or (rx * u.dx + ry * u.dy) / dist > -0.2
    local smoke = dist > 9 and chase.clouds and chase.clouds[1] and (hud.blind.inside(chase.clouds, u.x, u.y, u.z) or hud.blind.between(chase.clouds, u.x, u.y, suspect.x, suspect.y))
    local woods = 1 - 0.8 * (suspect.hide or 0) -- they do not see far into a forest
    local ahead = hud.FIRST.sees - (hud.FIRST.sees - 280) * math.max(0, math.min(1, (try.time - 30) / 30)) -- they have only just seen it go: nobody takes his eyes off it yet
    if not smoke and (dist < 25 and math.abs(suspect.z - u.z) < 3 or dist < (infront and ahead or 70) * woods and hud.sight.game():sees(u.x, u.y, u.z, suspect.x, suspect.y, suspect.z)) then
      chase.unseen, chase.eyes = 0, 0
      -- Somebody is after it only when he drives the same way behind it. Who has just been passed sees it too, but first he has to turn round
      if chase.patrols and not chase.met and try.time > 1.5 then
        local toIt = dist < 1 and 1 or (rx * u.dx + ry * u.dy) / dist
        chase.met = suspect.speed < 5 and dist < 60 or toIt > 0.6 and (u.speed or 0) > 9 and u.dx * tracker.dx + u.dy * tracker.dy > 0
      end
    end
  end
  if seenTimer == 0.12 and chase.unseen > 1.5 and not chase.lost and chase.others and chase.others[1] then -- they have lost it, and a patrol comes the other way
    chase.otherNext = (chase.otherNext or 0) % #chase.others + 1
    local c = chase.others[chase.otherNext]
    local rx, ry = suspect.x - c.x, suspect.y - c.y
    local dist = math.sqrt(rx * rx + ry * ry)
    if c.patrol and not c.out and dist < 130 and math.abs(suspect.z - c.z) < 14 and (dist < 35 or rx * c.dx + ry * c.dy > 0.6 * dist)
      and hud.sight.game():sees(c.x, c.y, c.z, suspect.x, suspect.y, suspect.z) then chase.unseen, chase.eyes, chase.passer = 0, 0, c.key end
  end
  if chase.unseen == 0 and not chase.patrols then chase.met = true
  elseif chase.patrols and not chase.met and try.time < hud.FIRST.turns and chase.eyes < hud.FIRST.grace then chase.unseen = 0 end -- the first ones have to turn round, they have just seen where it went
  if not team.fled then chase.unseen, chase.eyes = 0, 0 end
  chase.airSees = false
  updateAir(dt)
  if chase.unseen == 0 and not chase.lost then -- this is what they know once they lose sight of it, and not where it has got to by the time they give up the trail
    local last = chase.lastSeen or {}
    chase.lastSeen = last
    last.x, last.y, last.z, last.dx, last.dy, last.at = suspect.x, suspect.y, suspect.z, tracker.dx, tracker.dy, try.time
  end
  local search = heats.SEARCH[heat.level]
  local patrol = chase.patrol
  if chase.lost then
    local touched = false
    for _, u in ipairs(active) do touched = touched or try.touching[u.id] end
    if patrol:update(dt, suspect, active, {level = heat.level, net = net, hideout = chase.hideout > 1, off = tracker.wayOff, air = chase.airSees, touched = touched, others = chase.others}) then
      chase.unseen, chase.eyes = 0, 0
      local by = patrol.view.by
      if by and by.patrol then chase.passer = by.key end -- a patrol of the traffic has found it: it comes along, see life.lua
    end
  end
  local lost = chase.unseen > hud.trail()
  if not lost then chase.tip, chase.callIn = 0, search.call
  else
    chase.tip = math.max(0, (chase.tip or 0) - dt)
    if chase.tip <= 0 and search.call and heats.worthACall(suspect.speed, tracker.wayOff) then
      chase.callIn = math.min(chase.callIn or search.call, search.call) - dt
      if chase.callIn <= 0 then
        chase.tip, chase.callIn, try.tips = search.know, search.call, (try.tips or 0) + 1
        patrol:call(chase.decoy or suspect) -- they know where it was at that moment, no more. Or where the other car like it was
        team:say('A caller has spotted you, all units head there', 'tip')
      end
    end
  end
  if lost and not chase.lost then
    local at = chase.decoy or chase.left or chase.lastSeen or suspect -- put somewhere else: they only know where it was
    patrol:start({x = at.x, y = at.y, z = at.z, dx = at.dx or tracker.dx, dy = at.dy or tracker.dy, speed = suspect.speed, moved = chase.left or chase.decoy}, heat.level, net)
    if at == chase.lastSeen then patrol:grow(math.max(0, try.time - at.at)) end
    chase.left = nil
    if not chase.searching then team:say('Lost sight of you. Spread out and search', 'visual_lost') end
    chase.searching = true
  elseif chase.searching and chase.unseen < 1 then
    chase.searching = false
    team:setPlay('chase', 'There you are, back on it', 'visual_back')
  end
  chase.lost = lost
  if lost then -- the circle on the map: where it was last seen, and how far it may have come since
    local l = chase.lookout or {since = try.time}
    l.x, l.y, l.r, chase.lookout = patrol.x, patrol.y, patrol.radius, l
  else
    chase.lookout = nil
    patrol:stop(units)
  end
  try.lostFor = lost and try.lostFor + (chase.tip > 0 and 0 or patrol:clock() * chase.hideout * dt) or 0 -- a call or somebody who thinks he saw something stops the clock

  if tracker.wayOff and suspect.speed > 8 then heats.add(heat, 0.03 * dt, 'off the road') end
  if route and route.against and suspect.speed > 8 then
    heats.add(heat, 0.06 * dt, 'wrong way')
    if not try.wrongWay then try.wrongWay = true; heats.add(heat, 1, 'driving against the traffic') end
  else try.wrongWay = false end
  if (team.broke or 0) > (try.broke or 0) then heats.add(heat, 1.5, 'broke out of the box') end
  try.broke = team.broke
  for _, u in ipairs(units) do -- past it, not only that it went home
    local site = u.solo and u.solo.job == 'post' and u.solo.site
    if site and site.passed and not site.counted then
      site.counted = true
      heats.add(heat, 2, 'got through a roadblock')
      chase.log[#chase.log + 1] = {what = 'roadblock'}
    end
  end

  local change = heats.update(heat, suspect.speed, chase.unseen, dt)
  if change then
    team:setLevel(heats.PLAN[heat.level].team)
    tuneUnits()
    team:say(change > 0 and 'Heat is up to level ' .. heat.level .. ': ' .. heats.NAMES[heat.level] or 'Heat is down to level ' .. heat.level .. ': ' .. heats.NAMES[heat.level], change > 0 and 'heat_up' or 'heat_down')
  end
  heatTimer = heatTimer - dt
  if heatTimer <= 0 and #try.heatLog < 1200 then
    heatTimer = 1
    try.heatLog[#try.heatLog + 1] = {math.floor(try.time + 0.5), math.floor(heat.points * 10) / 10, heat.level, math.floor(chase.unseen), #active, math.floor((suspect.grip or 1) * 100) / 100, suspect.ground or '', suspect.breakout or '', M.frameLine()}
  end
end

-- What the AI driver can see of roadblocks and spike strips: it has eyes as well
local sightTimer = 0
-- what the suspect has already seen, remembered by place: the entries of the hazard list are used again for other things
local function knownHazard(h)
  for _, k in ipairs(try.known) do
    if k.kind == h.kind and (k.x - h.x) ^ 2 + (k.y - h.y) ^ 2 < 64 then k.x, k.y = h.x, h.y return true end -- a car may have moved a little
  end
end

local function showHazards(dt)
  sightTimer = sightTimer - dt
  if sightTimer > 0 then return end
  sightTimer = 0.3
  local list = {}
  for _, h in ipairs(chase.hazards or {}) do
    local from, to = vec3(suspect.x, suspect.y, suspect.z + 0.8), vec3(h.x, h.y, h.z + 0.8)
    local dir = to - from
    local dist = dir:length()
    local known = knownHazard(h)
    if known or dist < 250 and (dist < 15 or castRayStatic(from, dir / dist, dist) > dist - 4) then
      if not known and #try.hazards < 100 then try.hazards[#try.hazards + 1] = {math.floor(try.time * 10) / 10, h.kind, h.x, h.y, h.dx, h.dy, h.half, math.floor(dist)} end
      if not known then try.known[#try.known + 1] = {kind = h.kind, x = h.x, y = h.y} end -- once seen it does not forget about it behind the next bend
      if dist < 300 then list[#list + 1] = string.format('%d,%.2f,%.2f,%.3f,%.3f,%.2f,%.2f,%.2f', h.kind == 'strip' and 1 or 2, h.x, h.y, h.dx, h.dy, h.half, h.gap or 99, h.width or 0) end
    end
  end
  local text = table.concat(list, ',')
  if text ~= '' or try.sawHazards then
    try.sawHazards = text ~= ''
    command(suspect.id, 'if policecommand_fugitive and policecommand_fugitive.hazards then policecommand_fugitive.hazards({' .. text .. '}) end')
  end
end

-- the game's AI pushes against whatever blocks it: a helper in its car takes over when it is stuck, and needs to know where the police are
local helpTimer, targetTimer = 0, 0
local function helpFugitive(active, dt)
  helpTimer, targetTimer = helpTimer - dt, targetTimer - dt
  suspect.breakout = suspect.breakoutAt and try.time - suspect.breakoutAt < 0.7 and suspect.breakout or nil
  if team.caught then
    if not try.helpOff then try.helpOff = true; command(suspect.id, 'if policecommand_fugitive then policecommand_fugitive.stop() end') end
    return
  end
  if try.helpOff then
    try.helpOff = false
    command(suspect.id, string.format('if policecommand_fugitive then policecommand_fugitive.start(%d) end', active[1] and active[1].id or -1))
  end
  if helpTimer <= 0 and suspect.speed < 6 then
    helpTimer = 0.2
    local list = {}
    for _, group in ipairs({units, wrecks}) do
      for _, u in ipairs(group) do
        if not u.gone and u.dx and (u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2 < 40 * 40 then list[#list + 1] = string.format('%.2f,%.2f,%.2f,%.2f,%.2f,%.2f', u.x, u.y, u.dx, u.dy, u.speed or 0, u.length) end
      end
    end
    command(suspect.id, 'if policecommand_fugitive then policecommand_fugitive.police({' .. table.concat(list, ',') .. '}) end')
  end
  if targetTimer <= 0 and active[1] then -- run from the nearest one
    targetTimer = 1.5
    local near, best, now = 1e9, nil, 1e9
    for _, u in ipairs(active) do
      local d = math.sqrt((u.x - suspect.x) ^ 2 + (u.y - suspect.y) ^ 2)
      if d < near then near, best = d, u.id end
      if u.id == try.runsFrom then now = d end
    end
    if best ~= try.runsFrom and now > near + 20 then
      try.runsFrom = best
      command(suspect.id, string.format('if policecommand_fugitive then policecommand_fugitive.setTarget(%d) end', best))
    end
  end
end

local function updateRun(dtReal, dtSim)
  local veh = getObjectByID(suspect.id)
  if not veh then return stop('The suspect car is gone, test stopped.') end
  local x, y, z = center(veh)
  local dir = veh:getDirectionVector()
  local vel = veh:getVelocity()
  suspect.speed = math.sqrt(vel.x * vel.x + vel.y * vel.y)
  suspect.slide = 0
  local flatNose = math.max(0.01, math.sqrt(dir.x * dir.x + dir.y * dir.y))
  suspect.x, suspect.y, suspect.z, suspect.dx, suspect.dy, suspect.vx, suspect.vy = x, y, z, dir.x / flatNose, dir.y / flatNose, vel.x, vel.y
  local tx, ty = dir.x, dir.y -- where it is going; at speed that is not always where the nose points
  if suspect.speed > 3 then
    tx, ty = vel.x / suspect.speed, vel.y / suspect.speed
    local flat = math.max(0.01, math.sqrt(dir.x * dir.x + dir.y * dir.y))
    suspect.slide = math.acos(math.max(-1, math.min(1, (tx * dir.x + ty * dir.y) / flat)))
  end

  if tracker:jumped(x, y, suspect.speed, dtSim) then -- the car was reset or moved: its old trail is useless, and so is the road it was on
    local ox, oy = tracker.x, tracker.y
    if chase.heat and team.fled and not team.caught and (x - ox) ^ 2 + (y - oy) ^ 2 > 80 * 80 then -- far away: nobody saw where it went
      chase.left = {x = ox, y = oy, z = tracker.z, dx = tracker.dx, dy = tracker.dy}
      chase.unseen, chase.eyes, chase.met, suspect.radio, suspect.hide = 99, 99, true, false, nil
      if chase.lost and chase.patrol then chase.lost = false chase.patrol:stop(units) end -- the search begins again, there
      helicopter.forget(suspect)
      log('I', 'policecommand', string.format('Put somewhere else, %.0f m away: they lose it', math.sqrt((x - ox) ^ 2 + (y - oy) ^ 2)))
    end
    tracker = pathframe.newTracker()
    roadTimer = 0
  end
  if mode ~= 'auto' then -- the road ahead of the suspect, looked up twice a second
    roadTimer = roadTimer - dtSim
    if roadTimer <= 0 then
      roadTimer = 0.5
      route = nearestRoute(veh:getPosition(), vec3(tx, ty, 0), 640)
      net = net or roadNetwork()
      chase.net = net
      local graphpath = map.getGraphpath()
      chase.graph, chase.positions = graphpath and graphpath.graph, graphpath and graphpath.positions
      if route and route.oneWay then -- the route always goes the right way, the suspect may not
        local a, b = route.points[1], route.points[2]
        route.against = (b[1] - a[1]) * tx + (b[2] - a[2]) * ty < 0
      end
      loop = net and route and net:loop(route.nodes[1], route.nodes[2], 260) or nil
    end
  end
  tracker:setRoad(route and route.points, route and route.radius, route and route.ends)
  tracker:update(x, y, z, tx, ty, suspect.speed, dtSim)
  chase.suspect, chase.tracker, chase.team, chase.maxCars, chase.replace = suspect, tracker, team, maxCarsPtr[0], mode ~= 'auto' and replacePtr[0]
  if mode ~= 'auto' then updateShoulders(dtSim) end

  local active = {} -- cars that can still drive
  local joining = false
  for i, u in ipairs(units) do
    if not u.gone then
      local uveh = getObjectByID(u.id)
      if not uveh then return stop('A police car is gone, test stopped.') end
      u.x, u.y, u.z = center(uveh)
      local nose = uveh:getDirectionVector()
      local flat = math.max(0.01, math.sqrt(nose.x * nose.x + nose.y * nose.y))
      u.dx, u.dy, u.climb = nose.x / flat, nose.y / flat, nose.z
      u.speed = math.min(120, uveh:getVelocity():length()) -- for a moment a car that was just placed has any speed
      local flipped = uveh:getDirectionVectorUp().z < 0.35
      u.downFor = flipped and (u.downFor or 0) + dtSim or 0
      if u.joining then
        joining = true
        u.joining = u.joining - dtSim
        if u.joining <= 0 then
          u.joining = nil
          startUnit(u, u.start)
          if mode == 'flee' and not active[1] then command(suspect.id, string.format('ai.setTargetObjectID(%d)', u.id)) end
        end
      elseif u.downFor > 3 then
        if u.offRoad then troubles.add(team.trouble, u.x, u.y, team.time, u.name .. ' rolled over there') end
        retire(i, 'Flipped over, disabled')
      elseif u.finished and not u.broken and suspect.speed < 5 and (u.x - x) ^ 2 + (u.y - y) ^ 2 < 45 * 45 then
        u.finished, u.fit = nil, nil -- it stands because the suspect stands: that is how an arrest looks
      elseif u.finished and not team.caught and not u.broken and desk and (u.x - x) ^ 2 + (u.y - y) ^ 2 > 80 * 80 and not M.seen(u.x, u.y, u.z) then
        -- it got nowhere and nobody sees it: back to the garage, it does not stay there as a wreck
        try.out[#try.out + 1] = {time = try.time, unit = u.name, why = 'Getting nowhere, taken out unseen', x = u.x, y = u.y}
        u.finished, u.fit = nil, nil
        desk:leave(u, i)
      elseif u.finished and not team.caught then
        retire(i, u.broken and 'Broken down, disabled' or 'Getting nowhere, disabled')
      end
      if not u.out and not u.joining then active[#active + 1] = u end
    end
  end
  for _, w in ipairs(wrecks) do
    local wveh = getObjectByID(w.id)
    if wveh then
      w.x, w.y, w.z = center(wveh)
      local nose = wveh:getDirectionVector() -- it gets pushed round, and the others have to know how it stands
      local flat = math.max(0.01, math.sqrt(nose.x * nose.x + nose.y * nose.y))
      w.dx, w.dy = nose.x / flat, nose.y / flat
    end
  end
  if not active[1] and not replacements[1] and not joining and not (chase.heat and replacePtr[0]) then return stop('All police cars are out.') end
  updateHeat(active, vel.x, vel.y, dtSim)
  -- a traffic stop: nobody touches the player as long as the heat is this low
  if mode == 'player' and chase.heat and chase.patrols then
    local pullover = chase.pullover
    team.follow = chase.heat.level <= hud.stops.LEVEL and not team.caught
    team.noArrest = team.follow and chase.heat.top <= hud.stops.LEVEL -- only a fine; who has been worse than that gets arrested
    if team.noArrest then
      local near = math.huge
      for _, u in ipairs(active) do near = math.min(near, math.sqrt((u.x - x) ^ 2 + (u.y - y) ^ 2)) end
      local news = hud.stops.update(pullover, suspect.speed, near, chase.unseen < 2, dtSim)
      if news == 'ignored' or news == 'left' then try.refused = true end
      if news == 'ignored' then heats.add(chase.heat, hud.stops.IGNORED, 'did not stop')
      elseif news == 'left' then heats.add(chase.heat, hud.stops.LEFT, 'drove off from the stop')
      elseif news == 'done' then return stop('Fined.') end
      if news then chase.log[#chase.log + 1] = {what = news} end
    end
  end
  if chase.heat and try.lostFor > heats.giveUp(chase.heat) then
    if mode == 'flee' then return finishTry('it got away') end
    return stop('You got away!')
  end
  if chase.decoy then
    chase.decoy.left = chase.decoy.left - dtSim
    if chase.decoy.left <= 0 then chase.decoy = nil team:say('That was the wrong car. All units, back to the search') end
  end
  chase.quiet = math.max(0, (chase.quiet or 0) - dtSim)
  if chase.quiet > 0 or hud.jammed() then -- nobody can call for anything: no roadblocks, no strips, nobody from a side road
    chase.jam = math.max(0, (chase.jam or 0) - dtSim)
    desk.supportIn, desk.sideIn, desk.spikesIn = math.max(desk.supportIn or 0, 3), math.max(desk.sideIn or 0, 3), math.max(desk.spikesIn or 0, 3)
  end
  if mode ~= 'auto' then desk:update(dtSim) end
  chase.hazards = desk.hazards and desk:hazards() or nil
  if mode == 'flee' then
    helpFugitive(active, dtSim)
    if not team.caught then showHazards(dtSim) end
  end
  updateOnRoad(dtSim)
  local env = surroundings()
  try.grip = env.grip
  for _, u in ipairs(units) do u.ready, u.launch = nil, nil end
  team.civilians = chase.civilians
  if active[1] then team:update(tracker, active, suspect, env, dtSim) end
  if mode ~= 'auto' and team.fled and not team.caught then habits.learn(learned, suspect, tracker, active, env, dtSim) end
  if (suspect.limp or 0) > 0.3 and not try.limping and team.fled and not chase.lost and (chase.unseen or 0) < 1 then
    try.limping = true
    team:say('You are limping. Keep the pressure on', 'limping')
  end

  updateGadgets(vel.x, vel.y, dir, dtSim, dtReal)
  if chase.clouds then for _, u in ipairs(active) do hud.blind.drive(u, suspect, chase.clouds, dtSim, math.random) end end
  local allIn = true
  local touchData = map.objects[suspect.id]
  for _, u in ipairs(units) do
    if not u.out and (u.dark or false) ~= (u.wasDark or false) then -- waits for the suspect without lights, and switches them on when it goes
      u.wasDark = u.dark
      command(u.id, 'electrics.set_lightbar_signal(' .. (u.dark and 0 or mode == 'auto' and 1 or 2) .. ')')
    end
    if not u.out and u.aimX then command(u.id, string.format('if policecommand_driver then policecommand_driver.drive(%.3f,%.3f,%.3f,%.3f,%s,{%s},{%s},{%s},{%s},%d) end', u.aimX, u.aimY, u.aimZ, u.wantSpeed, u.strike and u.strike.phase == 'strike' and u.strike.kind ~= 'head' and '2' or tostring(u.push), carList(u.cars), carList(u.path), carList(u.walls), carList(u.road), start(u))) end
    if u.out or (u.err or 99) > HOLD_ERROR then allIn = false end
    local touching = touchData and touchData.objectCollisions and touchData.objectCollisions[u.id] == 1 or false
    if touching and not try.touching[u.id] then
      try.contacts = try.contacts + 1
      try.touchedAt[u.id] = try.time
      if chase.heat and team.fled and u.dx then heats.ram(chase.heat, suspect, u) end
      if try.formedAt and not try.squeeze then try.boxContacts = try.boxContacts + 1 end
      if #try.touches < 200 then try.touches[#try.touches + 1] = {time = try.time, unit = u.name, job = u.text, suspectKmh = suspect.speed * 3.6, unitKmh = u.speed * 3.6, squeeze = try.squeeze ~= nil} end
    end
    try.touching[u.id] = touching
  end

  try.time, try.realTime, try.frames = try.time + dtSim, try.realTime + dtReal, try.frames + 1
  M.countFrame(dtReal)
  if dtReal > 0.15 and #try.freezes < 200 then try.freezes[#try.freezes + 1] = {math.floor(try.time * 10) / 10, math.floor(dtReal * 100) / 100} end
  try.speedSum = try.speedSum + suspect.speed * dtSim
  if suspect.speed < 5 then allIn = false end -- standing in formation is not holding a box
  try.held = allIn and try.held + dtSim or 0
  if not try.squeeze then try.bestHeld = math.max(try.bestHeld, try.held) end
  if allIn and not try.formedAt then try.formedAt = try.time end
  if try.formedAt and not try.squeeze then
    for _, u in ipairs(units) do
      try.sumSq, try.samples, try.worst = try.sumSq + u.err * u.err, try.samples + 1, math.max(try.worst, u.err)
    end
  end

  try.traceTimer = try.traceTimer - dtSim
  if try.traceTimer <= 0 and #try.trace < 2400 then
    try.traceTimer = TRACE_STEP
    local line = {try.time, suspect.speed, x, y, math.deg(math.atan2(dir.x, dir.y))}
    for _, u in ipairs(units) do
      local job = (u.out and 'out' or u.text or ''):gsub('%d+', '#')
      if job ~= u.jobLogged and #try.jobLog < 3000 then
        u.jobLogged = job
        try.jobLog[#try.jobLog + 1] = {math.floor(try.time * 10) / 10, u.name, job}
      end
      for _, v in ipairs({u.s or 0, u.l or 0, u.speed or 0, u.wantSpeed or 0, DOING[u.doing] or 0, u.x, u.y}) do line[#line + 1] = v end
    end
    for i, v in ipairs(line) do line[i] = math.floor(v * 100 + 0.5) / 100 end
    try.trace[#try.trace + 1] = line
    local given = {} -- the speed each driver really goes for, and whether the boost is on
    for i, u in ipairs(units) do given[i] = u.tele and math.floor((u.tele.given or 0) * 10 + 0.5) / 10 * (u.tele.boosting and -1 or 1) or 0 end
    try.given[#try.given + 1] = given
    -- steering, throttle (- = brake), how fast it turns and should turn in rad/s, what its tyres hold of what they should, m/s sideways, free m ahead
    local pedals = {}
    for _, u in ipairs(units) do
      local t = u.tele or {}
      for _, v in ipairs({t.steer or 0, (t.brake or 0) > 0.02 and -t.brake or t.throttle or 0, t.turning or 0, t.asked or 0, t.able or 1, t.sideways or 0, t.free or -1}) do pedals[#pedals + 1] = math.floor(v * 1000 + 0.5) / 1000 end
    end
    try.pedals[#try.pedals + 1] = pedals
    local limits = {} -- what holds each of them back
    for i, u in ipairs(units) do limits[i] = not u.out and u.limit or '' end
    try.limits = try.limits or {}
    try.limits[#try.limits + 1] = limits
  end

  updateLabels(dtReal)
  safely('The labels', drawLabels)
  if mode ~= 'auto' then safely('The flares', gadgetView.flares, desk.strips, suspect) end
  updateVoices(dtReal)
  if mode == 'player' then safely('The warning sounds', hud.warn, dtSim) end
  history.update(past, dtSim, team.caught and 'caught' or team.play, units, suspect.speed)
  local road = beamforspeed_main and beamforspeed_main.roadView
  if road and road.isOn() then minds.drawWorld(view(), true) elseif aimsPtr[0] and not beamforspeed_main then minds.drawWorld(view()) end
  if team.caught and not try.caughtAt then try.caughtAt = try.time end
  if mode ~= 'auto' then team.final = true end -- arrested is arrested: driving off again does not start it anew
  if mode == 'player' and try.caughtAt then
    if try.freed then return stop('Busted.')
    elseif not try.busted and try.time - try.caughtAt > 1.5 then
      hud.stop('busted')
      try.busted = true
    elseif try.time - try.caughtAt > 9 then return stop('Busted.') end
  end

  if try.squeeze then
    try.squeeze.stillTime = suspect.speed < 0.7 and try.squeeze.stillTime + dtSim or 0
    if try.squeeze.stillTime > 3 then try.squeeze.stopped = true end
  end

  if mode == 'flee' then
    try.caughtFor = team.caught and try.caughtFor + dtSim or 0
    if try.caughtFor > 3 then return finishTry(string.format('caught after %.0f s', try.caughtAt)) end
    if try.time > FLEE_TIME then return finishTry('not caught in time') end
  end
  if mode ~= 'auto' then return end
  local progress, total = roadline.progress(route.points, x, y)
  if try.squeeze then
    if try.squeeze.stopped then return finishTry('held, then stopped the suspect') end
  elseif try.bestHeld >= HOLD_TIME then
    if not squeezePtr[0] then return finishTry('held') end
    squeeze()
  end
  if total - progress < math.max(40, suspect.speed * 4) then return finishTry('road ran out') end
  if try.time > TRY_TIME then return finishTry('time ran out') end
end

local function drawWindow()
  im.SetNextWindowSize(im.ImVec2(440, 420), im.Cond_FirstUseEver)
  local look = require('/lua/ge/extensions/policecommand/lib/windowStyle')
  look.push()
  if im.Begin('Police Command', windowOpen) then
    im.TextWrapped(message)
    im.Separator()
    if state == 'idle' then
      im.Checkbox('Heat: the police react to what you do', heatPtr)
      if heatPtr[0] then
        im.SliderInt('Heat to start with', startHeatPtr, 1, heats.TOP)
        im.SliderInt('Police cars at once, at most', maxCarsPtr, 2, 10)
        im.Text('How tough the police are:')
        im.RadioButton2('Normal', toughPtr, 1)
        im.SameLine()
        im.RadioButton2('Hard', toughPtr, 2)
        im.SameLine()
        im.RadioButton2('Ruthless', toughPtr, 3)
        im.Checkbox('Helicopter from heat 6 on', airPtr)
        im.Checkbox('Gadgets: grappler and EMP', gadgetsPtr)
      else
        im.Text('How hard they try:')
        im.RadioButton2('Calm: box in, no contact', levelPtr, tactics.CALM)
        im.RadioButton2('Firm: also bump, slow down and pin', levelPtr, tactics.FIRM)
        im.RadioButton2('Aggressive: everything, PIT included', levelPtr, tactics.AGGRESSIVE)
      end
      if im.Button('Chase me') then startOnPlayer() end
      im.SameLine()
      if im.Button('Watch them chase an AI driver') then startFlee() end
      im.Separator()
      im.TextWrapped('Measured precision runs. Park on a long, straight road, facing the way to go.')
      if im.Button('Quick test: one try at 80 km/h') then startAuto({80}, 1) end
      im.SliderInt('Tries per speed', triesPtr, 1, 10)
      if im.Button('Full test: 50, 80 and 100 km/h') then startAuto({50, 80, 100}, triesPtr[0]) end
      im.Checkbox('Then squeeze the suspect to a stop', squeezePtr)
      im.Separator()
    elseif im.Button('Stop') then
      stop()
    end
    if im.Checkbox('Chase display on the screen', hud.on) and not hud.on[0] then hud.stop('stopped') end
    im.Checkbox('Hide the game\'s own gauges meanwhile', hud.hide)
    im.Checkbox('Warning sounds', hud.sounds)
    if im.Button('Let me hear one') then
      hud.sample = (hud.sample or 0) % 5 + 1
      hud.play(({'side', 'spikes', 'emp_4', 'grapple_throw', 'net_on'})[hud.sample])
    end
    im.Checkbox('Say above each police car what it is doing', labelsPtr)
    im.Checkbox('Police radio messages', radioPtr)
    im.Checkbox('Mark the spot each car is going for', spotsPtr)
    im.Checkbox('Window: what the police think', policeMindPtr)
    im.Checkbox('Window: what the suspect thinks', suspectMindPtr)
    if beamforspeed_main and beamforspeed_main.toggleRoadView then -- one and the same as Shift+K. This one alone showed the police in a chase and otherwise nothing
      aimsPtr[0] = beamforspeed_main.roadView ~= nil and beamforspeed_main.roadView.isOn()
      if im.Checkbox('Show the roads and where everybody wants to go (Shift+K)', aimsPtr) then beamforspeed_main.toggleRoadView() end
    else im.Checkbox('Show where the police want to go in a chase', aimsPtr) end
    im.Checkbox('Police radio voices', voicesPtr)
    if voicesPtr[0] then im.TextWrapped('Too loud or too quiet? Game options, Audio, Intercom.') end
    if state == 'idle' and im.Button('Play a voice clip') then playNextClip() end
    if state == 'idle' then im.Checkbox('Send a fresh car when one is wrecked', replacePtr) end
    if state == 'idle' and next(spawned) then
      if im.Button('Remove the hidden police cars') then removeCars() say('Removed. The next chase makes new ones first.') end
    end
    if state == 'run' and try then
      im.Separator()
      im.Text(string.format('Plan: %s   (suspect %.0f km/h)', forViewer(PLAN[team.play]), suspect.speed * 3.6))
      if chase.heat then im.Text(string.format('Heat %d of 10: %s', chase.heat.level, heats.NAMES[chase.heat.level])) end
      for _, u in ipairs(units) do if not u.gone then im.Text(string.format('%s: %s', u.name, u.label or '')) end end
      if mode == 'auto' then im.Text(string.format('In formation %.1f s (best %.1f)', try.held, try.bestHeld)) end
    end
    if results[1] then
      im.Separator()
      for i, r in ipairs(results) do
        if r.mode == 'auto' then
          im.Text(string.format('%2d. %3.0f km/h  %s  held %.0f s, touches %d, %s', i, r.speedKmh, r.pass and 'PASS' or 'FAIL', r.heldSeconds, r.contacts, r.reason))
        else
          im.Text(string.format('Chase: %s, touches %d, PITs landed %d', r.caughtAt and string.format('caught after %.0f s', r.caughtAt) or r.reason, r.contacts, r.pitHits))
        end
      end
    end
  end
  im.End()
  look.pop()
end

local function onUpdate(dtReal, dtSim)
  if state == 'garage' then updateGarage() end
  if state == 'idle' and mode == 'player' and not radio then radio = voices.new(clipNames(), playClip) end -- not in the first moment of a chase
  if dtSim == 0 then helicopter.pause() end
  saveWhenPaused(dtReal, dtSim)
  if (state == 'settle' or state == 'run') and dtSim > 0 then
    if state == 'settle' then
      timer = timer - dtSim
      if timer <= 0 then
        state, roadTimer = 'run', 0
        startUnits()
        if mode == 'flee' then
          command(suspect.id, string.format('ai.setMode("flee") ai.setTargetObjectID(%d) ai.driveInLane("off") extensions.load("policecommand_fugitive") policecommand_fugitive.start(%d)', units[2].id, units[2].id))
          try.runsFrom = units[2].id
        elseif mode == 'auto' then
          local _, _, _, first = roadline.at(route.points, START_DIST)
          -- Only road points well ahead. With one behind it, the AI starts a three-point turn.
          local veh, ahead = getObjectByID(suspect.id), {}
          local pos, dir = veh:getPosition(), veh:getDirectionVector()
          for i = first + 1, #route.nodes do
            local n = route.points[i]
            if ahead[1] or (n[1] - pos.x) * dir.x + (n[2] - pos.y) * dir.y > 8 then ahead[#ahead + 1] = route.nodes[i] end
          end
          command(suspect.id, string.format("ai.driveUsingPath({path = %s, routeSpeed = %.3f, routeSpeedMode = 'limit', driveInLane = 'on', avoidCars = 'off', aggression = 0.8})",
            serialize(ahead), try.targetSpeed))
        end
      end
    else
      updateRun(dtReal, dtSim)
    end
  end
  hud.hold = math.max(0, (hud.hold or 0) - dtReal)
  if hud.on[0] and state == 'run' and mode == 'player' and try and team and not (try.busted and hud.always) then -- once the arrest is told the car is shown as usual: else the display goes away until the last police car is, and the game's own comes up
    hud.awake = false
    safely('The display', hud.send, dtReal, dtSim == 0)
  elseif hud.on[0] and hud.always and getCurrentLevelIdentifier() then safely('The display', hud.quiet, dtReal, dtSim == 0)
  else hud.away() end
  local debug = hud.debug()
  if debug and windowOpen[0] and getCurrentLevelIdentifier() then drawWindow() end
  if debug and state == 'run' and try and past and units[1] and team.nearest then
    local v = view()
    if policeMindPtr[0] then minds.drawPolice(v, policeMindPtr) end
    if suspectMindPtr[0] then minds.drawSuspect(v, suspectMindPtr) end
  end
end

---------------------------------------------------------------------------------------------------
-- Hooks
---------------------------------------------------------------------------------------------------

local function onVehicleDestroyed(id)
  if spawned[id] then
    spawned[id] = nil
    if spare and spare.id == id then spare = nil return end
    if desk and desk:forget(id) then return end
    for i, w in ipairs(wrecks) do
      if w.id == id then
        table.remove(wrecks, i)
        for k, other in ipairs(team and team.wrecks or {}) do if other == w then table.remove(team.wrecks, k) break end end
        return
      end
    end
    stop('A test car was removed, test stopped.')
  elseif state ~= 'idle' and mode == 'player' and suspect and suspect.id == id then
    stop('Your car was removed, test stopped.')
  end
end

local function onClientEndMission() -- the map is closing and takes the cars with it
  hud.stop('stopped')
  gadgetView.clearFlares()
  if state == 'run' and try then pcall(record, 'the map was closed') end
  table.clear(spawned)
  table.clear(units)
  table.clear(wrecks)
  table.clear(replacements)
  table.clear(queue)
  desk, garage, spare, chase.heat, chase.lost, chase.suspect, chase.gadgets = nil, nil, nil, nil, false, nil, nil
  net, loop, radio, past = nil, nil, nil, nil
  state, suspect, try, route, tracker, team, previousVehId, previousWasHidden = 'idle', nil, nil, nil, nil, nil, nil, false
  chase.lookout = nil
  helicopter.cleanup()
  message = 'Ready.'
end

M.onUpdate = function(dtReal, dtSim)
  local clock = os.clockhp or os.clock
  local t = clock()
  onUpdate(dtReal, dtSim)
  M.ms = (M.ms or 0) * 0.98 + (clock() - t) * 20 -- per frame, for the log
end
M.onVehicleDestroyed = onVehicleDestroyed
M.onClientEndMission = onClientEndMission
M.onExtensionUnloaded = function() stop() removeCars() end

M.openWindow = function() if hud.debug() then windowOpen[0] = true end end
M.toggleWindow = function() if hud.debug() then windowOpen[0] = not windowOpen[0] end end
M.startAuto = startAuto        -- startAuto({50, 80}, 3)
M.startOnPlayer = startOnPlayer
M.startFlee = startFlee
M.squeeze = squeeze
M.unitDoing = function(id, doing, grip, gear, speed, rpm, way, broken) -- sent by the driver inside each police car
  for _, u in ipairs(units) do
    if u.id == id and not u.out then
      if try and try.driverLog and #try.driverLog < 1500 and (doing ~= u.doing or doing ~= 'driving') then
        table.insert(try.driverLog, {math.floor(try.time * 100 + 0.5) / 100, u.name, doing, gear, speed, rpm, way})
      end
      u.doing, u.grip, u.broken = doing, grip, (broken or 0) > 0
    end
  end
end
-- sent a few times per second by every police car, and by the suspect's car together with its planned route
-- How hard a hit has to be until the crew is out of it, in g over a tenth of a second and measured on their own car. A wall or a
-- colleague has to hit harder than the suspect: that happens to them all the time.
local KNOCK, KNOCK_SELF = 9, 16
M.jolt = function(id, g) -- sent by the driver inside each police car after a hard hit
  if not try or not team then return end
  for i, u in ipairs(units) do
    if u.id == id and not u.out and not u.gone then
      local rammed = try.touching[id] or try.time - (try.touchedAt[id] or -99) < 1
      try.jolts = try.jolts or {}
      if #try.jolts < 300 then try.jolts[#try.jolts + 1] = {time = try.time, unit = u.name, g = g, suspect = rammed and true or false} end
      if mode ~= 'auto' and g >= (rammed and KNOCK or KNOCK_SELF) and not require('/lua/ge/extensions/policecommand/lib/rammer').holds(u, g) then
        u.knocked = g
        retire(i, 'Knocked out')
      end
      return
    end
  end
end
M.telemetry = function(id, tele, route)
  if suspect and suspect.id == id then
    suspect.tele = tele
    suspect.grip, suspect.ground, suspect.limp = tele.grip, surface.word(tele.ground), tele.limp or 0
    if grips and suspect.x and tele.grip then surface.learn(grips, suspect.x, suspect.y, tele.grip) end
    if route then suspect.route = minds.readRoute(route) elseif route == false then suspect.route = false end
  end
  for _, u in ipairs(units) do
    if u.id == id and not u.gone then
      u.tele, u.ground = tele, surface.word(tele.ground)
      if grips and tele.x and tele.grip then surface.learn(grips, tele.x, tele.y, tele.grip) end
    end
  end
end
M.strength = function(id, power, weight) -- sent once by the suspect's car: horsepower and kg
  if suspect and suspect.id == id and weight > 0 then
    suspect.ratio, suspect.power, suspect.weight = power / weight * 1000, power, weight
    tuneUnits()
  end
end
M.fugitive = function(id, doing) -- sent by the helper in the suspect's car while it works its way out
  if suspect and suspect.id == id and try then suspect.breakout, suspect.breakoutAt = doing, try.time end
end
-- options({heat = false, startHeat = 3, maxCars = 6})
M.hudShown = function(yes) hud.seen = yes and true or false end -- sent by the display itself (ui/ui-vue/mods/policecommand/index.js)
M.options = function(o)
  if o.heat ~= nil then heatPtr[0] = o.heat end
  if o.startHeat then startHeatPtr[0] = math.max(1, math.min(heats.TOP, o.startHeat)) end
  if o.maxCars then maxCarsPtr[0] = o.maxCars end
  if o.labels ~= nil then labelsPtr[0] = o.labels end
  if o.gadgets ~= nil then gadgetsPtr[0] = o.gadgets end
  if o.tough then toughPtr[0] = o.tough end
  if o.minds ~= nil then policeMindPtr[0], suspectMindPtr[0] = o.minds, o.minds end
end
M.getChase = function() return chase, desk, team end
M.racing = function(yes) chase.racing = yes or nil end -- nobody closes a road then: the race needs it
M.fewer = function(n) chase.fewer = n and n > 0 and n or nil end -- so many police cars at most, wrecks and all: the computer cannot keep up. 0 = as planned
M.stop = stop
M.freed = function() if state == 'run' and mode == 'player' and try and team and team.caught then try.freed = true end end -- he has closed the page after an arrest
M.getResults = function() return results end
M.getState = function() return state, message end
-- for Beam for Speed (beamforspeed/main.lua)
M.prepare = prepare
M.getUnits = function() return units end
-- Beam for Speed, the city: patrol cars drive in the traffic, and after a chase nobody vanishes (see beamforspeed/life.lua)
-- w: patrol(x, y, reach) -> a patrol car taken out of the traffic, or nil;  keep(u, wreck) -> true when the city looks after this car now
-- patrols: how many ordinary patrol cars there are
-- reserve: GB of memory somebody else still needs.  ratio: hp per tonne of the player's car, if known: decides which cars are made
M.city = function(w, patrols, reserve, ratio)
  chase.world, chase.patrols, chase.reserve = w, w and (patrols or 4) or nil, w and reserve or nil
  chase.made, fleet.plain, chase.ratio = false, w and true or nil, w and ratio or nil
  if desk then desk.crew = nil end -- another mix
end
M.lendPatrols = function() -- all patrol cars that stand in the garage: a list of {id, car, length, width}
  local kinds = {}
  for i = 1, chase.patrols or 0 do local kind = fleet.PATROL[(i - 1) % #fleet.PATROL + 1] kinds[kind] = (kinds[kind] or 0) + 1 end
  for _, c in pairs(desk and desk.lent or {}) do if kinds[c.car] then kinds[c.car] = kinds[c.car] - 1 end end -- still out there
  return desk and state == 'idle' and desk:lend(kinds) or {}
end
M.lendUnmarked = function() -- one unmarked car out of the garage for somebody who hides beside the road: {id, car, length, width} or nil
  return desk and state == 'idle' and desk:lend({unmarked = 1})[1] or nil
end
M.takeBack = function(id) return desk and desk:takeBack(id) or false end -- this one is free again: hidden and repaired
M.allBack = function() -- everybody into the garage, wherever they are
  if not desk or state ~= 'idle' then return end
  local ids = {}
  for id in pairs(desk.lent) do ids[#ids + 1] = id end
  for _, id in ipairs(ids) do desk:takeBack(id) end
end
M.place = function(id, ...) if getObjectByID(id) then placeCar(id, ...) end end
-- Police cars that only pass by have eyes too. list: {key, x, y, z, dx, dy, patrol = true}, the same table every time. Returns the key of the one that has
-- just found it, once: whoever keeps the traffic lets it join
M.others = function(list)
  chase.others = list
  local key = chase.passer
  chase.passer = nil
  return key
end
M.standDown = function() if state == 'run' and mode == 'player' and not team.caught then stop('You got away!') end end -- not worth it any more
-- Everything a chase has changed on this car goes back: pedals, parking brake, gearbox, engine, lights. For whoever drives it from now on
M.release = function(id)
  if not getObjectByID(id) then return false end
  command(id, dispatch.RELEASE)
  return true
end
-- how much faster the time until they give up runs: 1 = as always, more in a good hideout. Nobody drives past there by chance then
M.hideout = function(factor) chase.hideout = math.max(1, math.min(5, tonumber(factor) or 1)) end
M.isOut = function(id) return desk and desk.lent[id] or nil end
M.progress = function() -- of the garage: part, how many
  if state == 'garage' and garage then return garage.total > 0 and (garage.at - 1) / garage.total or 1, garage.total end
  return 1, 0
end
M.raise = function(level, why) -- something worse has happened in the middle of a chase
  local h = chase.heat
  if state ~= 'run' or not h or not level then return false end
  if h.level < level then heats.add(h, heats.LEVELS[math.min(heats.TOP, level)] + 1 - h.points, why or 'reported') end
  return true
end
-- Somebody has reported him while they were looking for him: r = {x, y, z, dx, dy, hard = 0..1 how bad it was, line = for the radio}.
-- They know that place, not where he is now: the search begins again there. false: it changes nothing, they see him or cannot hear it
M.report = function(r)
  if state ~= 'run' or mode ~= 'player' or not chase.heat or not team.fled or team.caught or hud.jammed() then return false end
  if not chase.lost and chase.unseen < 4 then return false end
  local hard, last = math.max(0, math.min(1, r.hard or 0.4)), chase.lastSeen or {}
  chase.lastSeen, chase.left, chase.decoy = last, nil, nil
  last.x, last.y, last.z, last.dx, last.dy, last.at = r.x, r.y, r.z, r.dx or tracker.dx, r.dy or tracker.dy, try.time
  if chase.lost then
    chase.patrol:report(last, hard)
    try.lostFor = try.lostFor * math.max(0, 1 - 1.6 * hard)
  else chase.unseen = 1 end -- they were on the trail, and now they know it better
  chase.callIn = heats.SEARCH[chase.heat.level].call
  try.reports = (try.reports or 0) + 1
  team:say(r.line or 'Suspect reported here. Nearest units, respond', 'report')
  return true
end
M.offence = function(points, why) if state == 'run' and chase.heat and not team.caught then heats.add(chase.heat, points, why) end end
M.getStop = function() return state == 'run' and team and team.noArrest and team.follow and chase.pullover or nil end -- they want the player to stop, see lib/pullover.lua
M.setActiveCar = function(id, on) local veh = getObjectByID(id) if veh then veh:setActive(on and 1 or 0) end end
M.civilians = function(list) chase.civilians = list end -- other cars on the road {x, y, dx, dy, speed, length}, see beamforspeed/traffic.lua
M.playWarning = function(name) if hud.sounds[0] then hud.play(name) end end
M.powers = function(clouds, jam) chase.clouds, chase.jam = clouds, jam and math.max(chase.jam or 0, jam) or chase.jam end -- smoke in the air, s without radio
-- the player's crew, see beamforspeed/crewwork.lua
M.decoy = function(seconds, x, y, z) -- another car like his drives at x, y: for so long half of them follow that one, and a search goes there
  if state ~= 'run' or not suspect or team.caught then return false end
  chase.decoy = {left = seconds, x = x, y = y, z = z, dx = suspect.dx, dy = suspect.dy, speed = 20}
  if chase.lost and chase.patrol then chase.patrol:call(chase.decoy) end
  team:say('Suspect vehicle reported in two places. Split up, check both')
  return true
end
M.cool = function(levels, quiet) -- so many levels of heat less, and for so many seconds no roadblocks, strips or cars in side roads
  local h = chase.heat
  if state ~= 'run' or not h then return false end
  local to = math.max(1, h.level - levels)
  h.points = math.min(h.points, heats.LEVELS[to] + 1)
  heats.update(h, 0, 0, 0)
  chase.quiet = quiet or 0
  return true
end
local ahead, aheadPool = {}, {}
M.ahead = function() -- what stands in the way of the player: {kind = 'roadblock' or 'strip', x, y, z}. The same tables every time
  for i = #ahead, 1, -1 do ahead[i] = nil end
  if state ~= 'run' or not desk then return ahead end
  local function put(kind, s)
    local n = #ahead + 1
    local e = aheadPool[n] or {}
    aheadPool[n], ahead[n], e.kind, e.x, e.y, e.z = e, e, kind, s.x, s.y, s.z
  end
  for _, s in ipairs(desk.sites or {}) do if not s.passed and s.x and s.cars and s.cars[1] then put('roadblock', s) end end
  for _, s in ipairs(desk.strips or {}) do if s.x and not (s.site and s.site.cars and s.site.cars[1]) then put('strip', s) end end
  return ahead
end
M.showDisplay = function(yes) hud.always = yes and true or false end -- the display stays on between chases too
M.ownsCar = function(id) return spawned[id] or false end

return M
