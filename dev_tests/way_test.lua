-- The way on the street: how much does the line swerve that the arrows are laid along? The game's own goes straight from one point of the map to the next, ours is the
-- smooth line of the race on the right side of the road. On the real roads of east_coast_usa. python dev_tests/run_lua.py dev_tests/way_test.lua
package.path = (os.getenv('MOD') or 'policecommand') .. '/lua/ge/extensions/?.lua;' .. package.path
local real = require; function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local bad = 0 local function check(ok, n) print((ok and 'ok    ' or 'FAIL  ') .. n) if not ok then bad = bad + 1 end end
local V = {} V.__index = V function V.set(v, x, y, z) v.x, v.y, v.z = x, y, z end
vec3 = function(x, y, z) return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V) end
ColorF = function(r, g, b, a) return {r = r, g = g, b = b, a = a} end
be = {getSurfaceHeightBelow = function(_, p) return p.z - 2.5 end}
local shown, wanted = 0, true
Engine = {Render = {DynamicDecalMgr = {addDecals = function(_, n) shown = n end}}}
settings = {getValue = function(n) return n == 'showNavigationGroundmarkers' and wanted end}
core_groundMarkers = {renderDecals = true}
local wayline = require('beamforspeed/wayline')
local map = io.open('dev_tests/roads_east.lua', 'rb') if not map then print('skipped: needs dev_tests/roads_east.lua, map data of the game') print('RESULT: all ok') return end map:close()
local D, graph, pos, radius = dofile('dev_tests/roads_east.lua'), {}, {}, {}
for id, n in pairs(D.nodes) do pos[id], radius[id], graph[id] = {x = n[1], y = n[2], z = n[3]}, n[4], {} end
for _, e in ipairs(D.links) do local d = {inNode = e[1], drivability = e[3], speedLimit = e[4], lanes = e[5], oneWay = e[6]} graph[e[1]][e[2]], graph[e[2]][e[1]] = d, d end
local net = require('beamforspeed/lib/raceRoute').new(graph, pos, radius, 1)
math.randomseed(tonumber(os.getenv('SEED') or 5))
local ids = {} for id in pairs(pos) do ids[#ids + 1] = id end table.sort(ids)
local function turn(a, b, c) -- degrees between two pieces
  local x1, y1, x2, y2 = b[1] - a[1], b[2] - a[2], c[1] - b[1], c[2] - b[2]
  return math.deg(math.atan2(x1 * y2 - y1 * x2, x1 * x2 + y1 * y2))
end
local function swerves(p) -- times it goes to one side and right back to the other within 24 m, by more than 4 degrees each; and the sharpest corner between two arrows
  local n, most, last, lastAt = 0, 0, 0, -99
  for i = 2, #p - 1 do
    local t = turn(p[i - 1], p[i], p[i + 1])
    most = math.max(most, math.abs(t))
    if math.abs(t) > 4 then if last * t < 0 and i - lastAt <= 8 then n = n + 1 end last, lastAt = t, i end
  end
  return n, most
end
local grid = {}
for _, e in ipairs(D.links) do local p, q = pos[e[1]], pos[e[2]]
  for i = math.floor(math.min(p.x, q.x) / 50) - 1, math.floor(math.max(p.x, q.x) / 50) + 1 do for j = math.floor(math.min(p.y, q.y) / 50) - 1, math.floor(math.max(p.y, q.y) / 50) + 1 do
    local k = i * 10000 + j grid[k] = grid[k] or {} table.insert(grid[k], e) end end
end
local function off(x, y) -- m outside of every road
  local best = 99
  for _, e in ipairs(grid[math.floor(x / 50) * 10000 + math.floor(y / 50)] or {}) do
    local p, q = pos[e[1]], pos[e[2]] local ex, ey = q.x - p.x, q.y - p.y
    local t = math.max(0, math.min(1, ((x - p.x) * ex + (y - p.y) * ey) / math.max(1e-6, ex * ex + ey * ey)))
    best = math.min(best, math.sqrt((p.x + ex * t - x) ^ 2 + (p.y + ey * t - y) ^ 2) - radius[e[1]] - (radius[e[2]] - radius[e[1]]) * t)
  end
  return best
end
local all, out, most, looked, wrong = 0, 0, 0, 0, 0
local km, theirs, ours, kinkT, kinkO, routes, junction = 0, 0, 0, 0, 0, 0, 0
local late
for _ = 1, 400 do
  local a = ids[math.random(#ids)]
  local b for id in pairs(graph[a]) do if not b or id < b then b = id end end -- not next(): its order changes from run to run
  local e = b and graph[a][b]
  if e and (e.drivability or 0) > 0.7 and not e.oneWay then
    local s = net:search(pos[a].x, pos[a].y, (pos[b].x - pos[a].x), (pos[b].y - pos[a].y), a, b, 2500, 30)
    if s then
      while not s:more(400) do end
      local goal = s:goal(1500, 1000, 2400, math.random)
      local r = goal and net:route(s:nodes(goal))
      if r and r.length > 800 then
        while not r:polish(200) do end
        routes, km = routes + 1, km + r.length / 1000
        local p = {} -- the game's way: 3 m steps on the straight pieces between the points of the map
        local rest = 0
        for i = 1, #r.nodes - 1 do
          local u, v = pos[r.nodes[i]], pos[r.nodes[i + 1]]
          local len = math.sqrt((v.x - u.x) ^ 2 + (v.y - u.y) ^ 2)
          while rest < len do p[#p + 1] = {u.x + (v.x - u.x) * rest / len, u.y + (v.y - u.y) * rest / len} rest = rest + 3 end
          rest = rest - len
        end
        local q = {}
        for d = 0, r.length - 1, 6 do -- the width of the road is that of the piece he is on
          local X, Y = r:at(d, 0) local best, h = 1e9, 0
          for i = 1, #r.nodes - 1 do
            local u, v = pos[r.nodes[i]], pos[r.nodes[i + 1]] local ex, ey = v.x - u.x, v.y - u.y
            local t = math.max(0, math.min(1, ((X - u.x) * ex + (Y - u.y) * ey) / math.max(1e-6, ex * ex + ey * ey)))
            local m = (u.x + ex * t - X) ^ 2 + (u.y + ey * t - Y) ^ 2
            if m < best then best, h = m, radius[r.nodes[i]] + (radius[r.nodes[i + 1]] - radius[r.nodes[i]]) * t end
          end
          looked = looked + 1 if math.abs(h - r:halfAt(d)) > 1 then wrong = wrong + 1 end
        end
        wayline.places(r, 8, math.floor(r.length / 3) - 8, q) for i, c in ipairs(q) do local o = off(c[1], c[2]) if o > 1 and os.getenv('OFF') then local d = 24 + (i - 1) * 3 local x, y = r:at(d, r:raceAt(d)) print(string.format('  off %.1f at %.0f %.0f, the line itself %.1f, moved %.1f', o, c[1], c[2], off(x, y), math.sqrt((x - c[1]) ^ 2 + (y - c[2]) ^ 2))) end all = all + 1 if o > 0 then out = out + 1 most = math.max(most, o) end end
        local n1, m1 = swerves(p) local n2, m2 = swerves(q)
        theirs, ours, kinkT, kinkO = theirs + n1, ours + n2, math.max(kinkT, m1), math.max(kinkO, m2)
        late = r
        if os.getenv('SHOW') then
          local last, lastAt = 0, -99
          for i = 2, #q - 1 do
            local t = turn(q[i - 1], q[i], q[i + 1])
            if math.abs(t) > 4 then
              if last * t < 0 and i - lastAt <= 8 then local d = 24 + (i - 1) * 3 print(string.format('  %.0f %.0f: %.1f then %.1f deg after %d m, own %.1f..%.1f half %.1f race %.1f', q[i][1], q[i][2], last, t, (i - lastAt) * 3, select(1, r:ownAt(d)), select(2, r:ownAt(d)), r:halfAt(d), r:raceAt(d))) end
              last, lastAt = t, i
            end
          end
        end
      end
    end
  end
  if routes >= 60 then break end
end
print(string.format('      %d routes, %.0f km. Swerves per km: the game\'s way %.1f, ours %.2f. Sharpest corner between two arrows: %.0f and %.0f degrees', routes, km, theirs / km, ours / km, kinkT, kinkO))
print(string.format('      %d of %d arrows lie outside of every road, at most by %.1f m', out, all, most))
check(out < all * 0.001 and most < 0.6, 'they lie on the road') check(looked > 5000 and wrong < looked * 0.001, 'the width is that of the road he is on: ' .. wrong .. ' of ' .. looked .. ' wrong') check(routes > 20, 'enough routes') check(ours < theirs * 0.15, 'ours swerves far less')
do -- the arrows themselves
  local r = late
  wayline.show(r, 0.5 * r.length + 40, r.length)
  local x, y = r:at(0.5 * r.length, 0)
  wayline.update(r, 0.5 * r.length, x, y) wayline.draw(0.02)
  local last, near = 0, 1e9
  for i = 1, shown do local d = wayline.pool[i] last = math.max(last, d.s) near = math.min(near, d.s) end
  check(shown > 30 and last > 0.5 * r.length + 100, 'it goes on past the checkpoint: ' .. math.floor(last - 0.5 * r.length) .. ' m ahead')
  check(near > 0.5 * r.length, 'none behind him')
  wayline.update(r, r.length - 30, x, y) wayline.draw(0.02) last = 0 for i = 1, shown do last = math.max(last, wayline.pool[i].s) end check(last <= r.length and shown <= 10, 'and ends at the finish') check(core_groundMarkers.renderDecals == false, 'the game does not lay its own as well')
  shown = 0 wayline.update(nil) wayline.draw(0.02) check(shown == 0 and core_groundMarkers.renderDecals, 'away from the road: the arrows of the game lead back')
  wanted = false wayline.update(r, 100, x, y) wayline.draw(0.02) check(shown == 0, 'the setting of the game for arrows on the road counts') wanted = true
  wayline.update(r, 100, x, y) wayline.hide() wayline.draw(0.02) check(shown == 0 and core_groundMarkers.renderDecals, 'over: gone, and the game lays its own again')
end
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' FAILURES')
