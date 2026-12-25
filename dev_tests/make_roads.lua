-- Second half of make_roads.py: the game's own map.lua builds the graph out of the road objects of a level. arg = {roads, out}
local GAME = 'C:/Program Files (x86)/Steam/steamapps/common/BeamNG.drive/lua/'
package.path = GAME .. 'common/?.lua;' .. GAME .. 'common/libs/?.lua;' .. GAME .. '?.lua;' .. package.path
table.clear = require('table.clear') table.new = require('table.new')
nop = function() end
log = function(l, _, m) if l == 'E' then print(l, tostring(m):sub(1, 200)) end end
assert(pcall(dofile, GAME .. 'common/mathlib.lua'))
local input = assert(loadfile(arg[1]))()
local any any = setmetatable({}, {__index = function() return any end, __call = function() return any end})
local objects, roadNames, pointNames = {}, {}, {}
for i, r in ipairs(input.roads) do
  local name = r.name or tostring(i)
  if objects[name] then name = tostring(i) end
  if r.autoLanes == nil then r.autoLanes = true end
  if r.autoJunction == nil then r.autoJunction = true end
  local nodes = r.nodes
  function r:getEdgeCount() return 0 end
  function r:getNodeCount() return #nodes end
  function r:getNodePosition(k) local p = nodes[k + 1] return vec3(p[1], p[2], p[3]) end
  function r:getNodeWidth(k) return nodes[k + 1][4] end
  objects[name], roadNames[#roadNames + 1] = r, name
end
for _, p in ipairs(input.points) do
  function p:getPosition() return vec3(p.position[1], p.position[2], p.position[3]) end
  objects[p.name], pointNames[#pointNames + 1] = p, p.name
end
getSceneWaypointRadius = function(o) return math.max(o.scale[1], o.scale[2], o.scale[3]) end
scenetree = {findClassObjects = function(c) return c == 'DecalRoad' and roadNames or c == 'BeamNGWaypoint' and pointNames or {} end, findObject = function(n) return objects[n] end}
be = setmetatable({getTerrainDrivability = function() return 1 end, getSurfaceHeightBelow = function(_, p) return p.z end, sendToMailbox = nop}, {__index = function() return nop end})
settings = {getValue = function() return 'metric' end} extensions = any guihooks = {trigger = nop} profilerPushEvent, profilerPopEvent = nop, nop
path = {getPathLevelInfo = function() return '' end, split = function() return 'x/' end} getCurrentLevelIdentifier = function() return 'x' end getMissionFilename = function() return 'x/x' end
jsonReadFile = function() return {} end readFile = function() return input.json end
lpack = {encodeBinWorkBuffer = nop} LoadingManager = any
tableMerge = tableMerge or function(a, b) for k, v in pairs(b) do a[k] = v end return a end
tableSize = tableSize or function(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
tableIsEmpty = tableIsEmpty or function(t) return next(t) == nil end
tableKeys = tableKeys or function(t) local r = {} for k in pairs(t) do r[#r + 1] = k end return r end
trim = trim or function(s) return (s:gsub('^%s+', ''):gsub('%s+$', '')) end
split = split or function(s, d) local r = {} for p in (s .. d):gmatch('(.-)' .. d) do r[#r + 1] = p end return r end
json = require('ljson') -- the older reader: json.lua needs the LuaJIT of the game. Without it no bridge and no tunnel of map.json was there
hptimer = function() return {stop = function() return 0 end, stopAndReset = function() return 0 end, reset = nop} end
extensions = setmetatable({hook = nop}, {__index = function() return any end})
local map = assert(loadfile(GAME .. 'ge/map.lua'))()
map.reset()
local gp = map.getGraphpath()
local f, ids, n, links = assert(io.open(arg[2], 'wb')), {}, 0, 0
f:write('-- made by make_roads.py with the map.lua of the game. nodes = {name = {x, y, z, radius}}, links = {{in, out, drivability, limit, lanes, oneWay, inPos, inRadius, outPos, outRadius, gated}}\nreturn {\nnodes={')
local names = {}
for id in pairs(gp.graph) do names[#names + 1] = id end
table.sort(names)
for _, id in ipairs(names) do local p = gp.positions[id] n = n + 1 f:write(string.format('[%q]={%.2f,%.2f,%.2f,%.2f},', id, p.x, p.y, p.z, gp.radius[id])) end
f:write('},\nlinks={')
local function pos(p) return p and string.format('{%.2f,%.2f,%.2f}', p.x, p.y, p.z) or 'false' end
for _, id in ipairs(names) do
  local list = {}
  for o in pairs(gp.graph[id]) do list[#list + 1] = o end
  table.sort(list)
  for _, o in ipairs(list) do
    local d = gp.graph[id][o]
    if d.inNode == id then links = links + 1 f:write(string.format('{%q,%q,%.2f,%.3f,%q,%s,%s,%s,%s,%s,%s},', id, o, d.drivability, d.speedLimit, d.lanes, tostring(d.oneWay or false), pos(d.inPos), tostring(d.inRadius or false), pos(d.outPos), tostring(d.outRadius or false), tostring((d.gated or 0) > 0))) end
  end
end
f:write('}}\n') f:close()
print(n .. ' nodes, ' .. links .. ' links')
