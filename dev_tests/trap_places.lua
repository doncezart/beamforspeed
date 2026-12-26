-- how often does a try to place the speed gun work on the real map? python dev_tests/run_lua.py dev_tests/trap_places.lua
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local R = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
for _, map in ipairs({'east', 'west'}) do
  local data = dofile('dev_tests/roads_' .. map .. '.lua')
  local pos, rad, graph = {}, {}, {}
  for id, p in pairs(data.nodes) do pos[id], rad[id], graph[id] = {x = p[1], y = p[2], z = p[3]}, p[4], {} end
  for _, l in ipairs(data.links) do
    local d = {inNode = l[1], outNode = l[2], drivability = l[3], speedLimit = l[4], lanes = l[5], oneWay = l[6], type = l[11] and 'private' or nil}
    graph[l[1]][l[2]], graph[l[2]][l[1]] = d, d
  end
  local net = R.new(graph, pos, rad, 1) net:build()
  local by, all = {}, 0
  for _, e in ipairs(net.edges) do local k = math.floor(e.limit * 3.6 + 0.5) by[k] = (by[k] or 0) + e.len all = all + e.len end
  local s = {} for k, v in pairs(by) do s[#s + 1] = {k, v} end table.sort(s, function(a, b) return a[1] < b[1] end)
  io.write(map, ': ') for _, v in ipairs(s) do io.write(v[1], ' km/h ', string.format('%.0f%%  ', v[2] / all * 100)) end print()
  local long, n = 0, 0
  for _, e in ipairs(net.edges) do if e.limit >= 19 and e.len >= 60 then n, long = n + 1, long + e.len end end
  print(#net.edges .. ' pieces, fast and at least 60 m long: ' .. n .. ', share ' .. math.floor(long / all * 1000) / 10 .. '%')
end
