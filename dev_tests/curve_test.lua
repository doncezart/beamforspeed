-- The curves of the roads (trafficroads.lua): python dev_tests/run_lua.py dev_tests/curve_test.lua
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', 'policecommand/lua/ge/extensions/'))) end
local R = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
local bad, good = 0, 0
local function check(ok, text) if ok then good = good + 1 else bad = bad + 1 end print((ok and 'ok    ' or 'FAIL  ') .. text) end
local function netOf(points, links, r)
  local pos, rad, graph = {}, {}, {}
  for id, p in pairs(points) do pos[id], rad[id], graph[id] = {x = p[1], y = p[2], z = 0}, r or 4, {} end
  for _, l in ipairs(links) do local d = {inNode = l[1], outNode = l[2], drivability = 1, speedLimit = 14, lanes = '-+'} graph[l[1]][l[2]], graph[l[2]][l[1]] = d, d end
  local net = R.new(graph, pos, rad, 1) net:build() return net
end
local function piece(net, a, b) for _, e in ipairs(net.edges) do if e.a.id == a and e.b.id == b then return e end end end

for _, way in ipairs({1, -1}) do -- a circle of 40 m, a point every 15 to 25 degrees, to the left and to the right
  local pts, links, w = {}, {}, 0
  for i = 1, 12 do pts['p' .. i] = {40 * math.cos(w) * way, 40 * math.sin(w)} w = w + math.rad(i % 2 == 0 and 25 or 15) if i > 1 then links[#links + 1] = {'p' .. (i - 1), 'p' .. i} end end
  local net = netOf(pts, links)
  local worst, kink, slow, gap = 0, 0, 1e9, 0
  for i = 3, 9 do
    for _, both in ipairs({{piece(net, 'p' .. i, 'p' .. (i + 1)), piece(net, 'p' .. (i + 1), 'p' .. (i + 2))}, {piece(net, 'p' .. (i + 2), 'p' .. (i + 1)), piece(net, 'p' .. (i + 1), 'p' .. i)}}) do
      local e, f = both[1], both[2]
      for q = 0, 10 do
        local x, y = R.point(e, e.len * q / 10, 0)
        worst = math.max(worst, math.abs(math.sqrt(x * x + y * y) - 40))
        slow = math.min(slow, R.bend(e, e.len * q / 10))
        for _, lat in ipairs({-3, 0, 3}) do
          local px, py = R.point(e, e.len * q / 10, lat)
          local s, l = R.project(e, px, py)
          gap = math.max(gap, math.abs(s - e.len * q / 10), math.abs(l - lat))
        end
      end
      kink = math.max(kink, math.acos(math.min(1, R.straight(e, f))))
      local x1, y1 = R.point(e, e.len, 2) local x2, y2 = R.point(f, 0, 2)
      gap = math.max(gap, math.sqrt((x1 - x2) ^ 2 + (y1 - y2) ^ 2))
    end
  end
  check(worst < 0.15, string.format('a circle: %.2f m beside it at most', worst))
  check(kink < 0.03, string.format('no kink from piece to piece: %.3f', kink))
  check(slow > 9 and slow < 12, string.format('taken at %.1f m/s (right: %.1f)', slow, math.sqrt(120)))
  check(gap < 0.05, string.format('there and back, and from piece to piece: %.3f m', gap))
end
do -- a long straight road into a bend stays straight
  local net = netOf({a = {0, 0}, b = {100, 0}, c = {112, 2}, d = {123, 6}, e = {133, 12}}, {{'a', 'b'}, {'b', 'c'}, {'c', 'd'}, {'d', 'e'}})
  local e, out = piece(net, 'a', 'b'), 0
  for s = 0, 100 do local _, y = R.point(e, s, 0) out = math.max(out, math.abs(y)) end
  check(out < 0.31, string.format('a long straight road stays straight: %.2f m', out))
end
do -- a crossing: straight on stays straight, turning is still a turn
  local net = netOf({m = {0, 0}, n = {0, 40}, s = {0, -40}, w = {-40, 0}, o = {40, 0}}, {{'m', 'n'}, {'m', 's'}, {'m', 'w'}, {'m', 'o'}})
  check(R.straight(piece(net, 's', 'm'), piece(net, 'm', 'n')) > 0.999 and math.abs(R.straight(piece(net, 's', 'm'), piece(net, 'm', 'o'))) < 0.01, 'a crossing of straight roads stays one')
end
-- the real maps
for _, map in ipairs({'east', 'west'}) do
  local f = loadfile('dev_tests/roads_' .. map .. '.lua')
  if f then
    local data, pos, rad, graph = f(), {}, {}, {}
    for id, p in pairs(data.nodes) do pos[id], rad[id], graph[id] = {x = p[1], y = p[2], z = p[3]}, p[4], {} end
    for _, l in ipairs(data.links) do local d = {inNode = l[1], outNode = l[2], drivability = l[3], speedLimit = l[4], lanes = l[5], oneWay = l[6], type = l[11] and 'private' or nil} graph[l[1]][l[2]], graph[l[2]][l[1]] = d, d end
    local net = R.new(graph, pos, rad, 1)
    local t = os.clock() net:build() t = os.clock() - t
    local before, now, n, out, wrong, bent = 0, 0, 0, 0, 0, 0
    for _, e in ipairs(net.edges) do
      if e.ma then bent = bent + 1 end
      for _, f in ipairs(e.b.out) do
        if f ~= e.back and #e.b.out <= 2 then
          n = n + 1
          before = before + math.acos(math.max(-1, math.min(1, e.dx * f.dx + e.dy * f.dy)))
          now = now + math.acos(math.max(-1, math.min(1, R.straight(e, f))))
        end
      end
      for q = 1, 9 do
        local x, y = R.point(e, e.len * q / 10, 0)
        local off = math.abs((x - e.x) * e.dy - (y - e.y) * e.dx)
        out = math.max(out, off)
        local px, py = R.point(e, e.len * q / 10, 2.5)
        local s, l = R.project(e, px, py)
        if math.abs(s - e.len * q / 10) > 0.3 or math.abs(l - 2.5) > 0.3 then wrong = wrong + 1 end
      end
    end
    print(string.format('%s: %d of %d pieces are curves, kinks %.1f -> %.1f degrees on average, %.1f m beside the straight line at most, built in %.0f ms, %d places not found again', map, bent, #net.edges, math.deg(before / n), math.deg(now / n), out, t * 1000, wrong))
    check(now < before * 0.35 and wrong < 20, map .. ': the kinks are gone')
  end
end
print(good .. ' ok, ' .. bad .. ' wrong')
if bad > 0 then os.exit(1) end
