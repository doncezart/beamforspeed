-- A broken-down car and the tow truck in front of it at the edge of a real road (from a recording): nobody stays stuck beside them, however wide the truck is and
-- though a real car is up to 20 cm off its line. Run: python dev_tests/run_lua.py dev_tests/tow_test.lua
local f = assert(io.open('dev_tests/traffic_test.lua', 'rb')) local head = f:read('*a'):gsub('\r', '') f:close()
head = head:sub(1, assert(head:find("print('Roads')\n", 1, true)) - 1)
assert(loadstring(head .. [=[
local W = dofile('dev_tests/roads_east.lua')
local graph, pos, rad = {}, {}, {}
for id, p in pairs(W.nodes) do pos[id], rad[id], graph[id] = vec3(p[1], p[2], p[3]), p[4], {} end
for _, l in ipairs(W.links) do
  local function v(p) return p and vec3(p[1], p[2], p[3]) or nil end
  local d = {inNode = l[1], outNode = l[2], drivability = l[3], speedLimit = l[4], lanes = l[5], oneWay = l[6], inPos = v(l[7]), inRadius = l[8] or nil, outPos = v(l[9]), outRadius = l[10] or nil, type = l[11] and 'private' or nil}
  graph[l[1]][l[2]], graph[l[2]][l[1]] = d, d
end
local net = roads.new(graph, pos, rad, 1) net:build()
local Z for z = 0, 200, 5 do if net:closest(-461, 208, z, 0.64, -0.77, 14) then Z = z break end end
local jammed = 0 local ERR = tonumber(os.getenv('ERR') or 0.2)
for _, TW in ipairs({2.3, 2.6, 2.9, 3.2, 3.5}) do for _, TL in ipairs({6.2, 7.5}) do for seed = 1, 3 do
  math.randomseed(seed)
  local m = minds.new(net, {random = math.random})
  local e, s = net:closest(-461, 208, Z, 0.64, -0.77, 14)
  local e2, s2 = net:closest(-454, 199, Z, 0.64, -0.77, 14)
  local car1, truck = m:add(e, s, 1, 0, {length = 4.9, width = 1.9}, 'actor'), m:add(e2, s2, 1, 0, {length = TL, width = TW}, 'actor')
  local function lat(e, s, x, y) local px, py = roads.point(e, s, 0) local dx, dy = roads.dir(e, s) return (x - px) * dy - (y - py) * dx end
  for _, q in ipairs({{car1, e, s, -461, 208}, {truck, e2, s2, -454, 199}}) do q[1].mode, q[1].v, q[1].lat = 'park', 0, lat(q[2], q[3], q[4], q[5]) q[1].x, q[1].y, q[1].z, q[1].hx, q[1].hy = q[4], q[5], Z, 0.64, -0.77 end
  if seed == 9 then print(string.format('road half %.1f, lane middle %.1f of %d lanes, car at %.1f, truck at %.1f, piece of %.0f m, two-way %s', roads.half(e, s), roads.lane(e, s, 1), #e.lanes, car1.lat, truck.lat, e.len, tostring(e.two))) end
  local list = {}
  local x, y = -461, 208
  for i = 1, 6 do local a, b = net:closest(x - 0.64 * (20 + i * 22), y + 0.77 * (20 + i * 22), Z, 0.64, -0.77, 14) if a then list[#list + 1] = m:add(a, b, 1, 10, SIZE, 'calm') end end
  for i = 1, 4 do local a, b = net:closest(x + 0.64 * (60 + i * 40), y - 0.77 * (60 + i * 40), Z, -0.64, 0.77, 14) if a then m:add(a, b, 1, 10, SIZE, 'calm') end end
  local passed, why = {}, {}
  run(m, {things = {}}, 60, function(t)
    for i, d in ipairs(list) do
      if d.side and d.x and math.abs((d.x + 454) * 0.64 - (d.y - 199) * 0.77) < 25 and truck.lat - d.lat < 3.2 then if d.lat < d.side + ERR then d.lat = d.side + ERR end end -- a real car: a little off its line
      if d.x and (d.x + 454) * 0.64 - (d.y - 199) * 0.77 > 8 then passed[i] = passed[i] or t end
      if not passed[i] and d.x and d.v < 0.3 then why[i] = string.format('%.0f s: along %.1f right %.1f, why %s no %s round %s side %s gap %s', t, (d.x + 454) * 0.64 - (d.y - 199) * 0.77, -(d.x + 454) * 0.77 - (d.y - 199) * 0.64, tostring(d.why), tostring(d.no), tostring(d.round and d.round - d.odo), tostring(d.side), tostring(d.room)) end
    end
  end)
  local n, last = 0, 0 for i in pairs(list) do if passed[i] then n = n + 1 last = math.max(last, passed[i]) end end
  if n < #list then jammed = jammed + 1 print('truck', TW, TL, 'seed', seed, n .. ' of ' .. #list .. ' past, the last after', last)
  for i = 1, #list do if not passed[i] then print('   car', i, why[i]) break end end end
end end end check(jammed == 0, 'nobody is stuck beside the tow truck: ' .. jammed .. ' of 30 scenes')
print(string.format('%d ok, %d failed', good, bad)) if bad > 0 then error('failed', 0) end
]=]))()
