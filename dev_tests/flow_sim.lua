-- How fluidly do the civilians drive on the real roads? Copies only, no game. Prints numbers, and writes the ways round one place for flow_picture.py
-- python dev_tests/run_lua.py dev_tests/flow_sim.lua    env MOD = folder with another version of the mod, AT = "x,y" middle of the place, N = cars, TIME = s, REACH = m, OUT = file, MAP = east/west
local MOD = os.getenv('MOD') or 'policecommand'
package.path = '?.lua;' .. package.path
table.clear = require('table.clear')
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
local R = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
local minds = require('/lua/ge/extensions/beamforspeed/lib/trafficmind')
local data = dofile('dev_tests/roads_' .. (os.getenv('MAP') or 'east') .. '.lua')
local pos, rad, graph = {}, {}, {}
for id, p in pairs(data.nodes) do pos[id], rad[id], graph[id] = {x = p[1], y = p[2], z = p[3]}, p[4], {} end
for _, l in ipairs(data.links) do local d = {inNode = l[1], outNode = l[2], drivability = l[3], speedLimit = l[4], lanes = l[5], oneWay = l[6], type = l[11] and 'private' or nil} graph[l[1]][l[2]], graph[l[2]][l[1]] = d, d end
local net = R.new(graph, pos, rad, 1) net:build()
local seed = tonumber(os.getenv('SEED') or 7)
local function dice() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
local ax, ay = (os.getenv('AT') or '775.3,-453.2'):match('([^,]+),(.+)') ax, ay = tonumber(ax), tonumber(ay)
local N, TIME, REACH = tonumber(os.getenv('N') or 60), tonumber(os.getenv('TIME') or 200), tonumber(os.getenv('REACH') or 450)
local m = minds.new(net, {random = dice})
local list = {}
local function put()
  local spots = {}
  local n = net:near(ax, ay, REACH, spots)
  for _ = 1, 60 do
    local e = spots[math.floor(dice() * n) + 1]
    if e and not e.trap and e.len > 6 then
      local s = 3 + dice() * (e.len - 6)
      local x, y = R.point(e, s, R.lane(e, s, 1))
      local ok = true
      for _, d in ipairs(list) do if d.x and (d.x - x) ^ 2 + (d.y - y) ^ 2 < 144 then ok = false break end end
      if ok then list[#list + 1] = m:add(e, s, 1, 6, {length = 4.6, width = 1.9}, 'calm') return end
    end
  end
end
for _ = 1, N do put() end
local crowds = require('/lua/ge/extensions/beamforspeed/lib/trafficcrowd')
WX, WY = (os.getenv('WAY') or '-0.069,0.998'):match('([^,]+),(.+)') WX, WY = tonumber(WX), tonumber(WY) -- the direction of the road at the player
MET = {came = 0, past = 0, time = 0, touch = 0, stops = 0}
local S, out = {things = {}}, os.getenv('OUT') and io.open(os.getenv('OUT'), 'w')
if os.getenv('ME') then -- the player stands there: x,y,dx,dy
  local x, y, dx, dy = os.getenv('ME'):match('([^,]+),([^,]+),([^,]+),([^,]+)')
  S.things[1] = {kind = 'me', x = tonumber(x), y = tonumber(y), z = 53, dx = tonumber(dx), dy = tonumber(dy), speed = 0, long = 4.6, wide = 1.9, length = 4.6, width = 1.9}
end
local DT = 1 / 30
local JERK, FAST = {}, {}
BENDS = os.getenv('BENDS') and {}
HITS = os.getenv('HITS') and {} -- count who drives into whom
local time, slide, slides, turn, turns, brakes, way, side, jerks, last, stands, why = 0, 0, 0, 0, 0, 0, 0, 0, 0, {}, 0, {}
for tick = 1, TIME / DT do
  m:update(DT, S)
  if HITS and os.getenv('HITS') == '3' and tick % 12 == 0 then
    for i = 1, #list do local d = list[i] if d.x then d.trail = d.trail or {} table.insert(d.trail, string.format('%.1f %s>%s s%.1f/%.1f xy %.1f %.1f v%.1f a%.1f lat%.2f by %s why %s whom %s hold %s arc %s at%.0f way%.0f goes %s', tick * DT, d.e.a.id, d.e.b.id, d.s, d.e.len, d.x, d.y, d.v, d.a or 0, d.lat, tostring(d.by), tostring(d.why), tostring(d.whom and d.whom.n), tostring(d.hold and true), tostring(d.arc and d.arc.on), d.arc and d.arc.at - d.odo or 0, d.arc and d.arc.way or 0, tostring(d.goes and true))) if #d.trail > 12 then table.remove(d.trail, 1) end end end
  end
  if HITS and tick % 3 == 0 and tick * DT > 8 then -- who drives into whom? Not whoever just stands in a queue
    for i = 1, #list do local a = list[i] if a.x then for k = i + 1, #list do local b = list[k]
      if b.x and (a.x - b.x) ^ 2 + (a.y - b.y) ^ 2 < 36 and math.max(a.v, b.v) > 1 and crowds.touch({x = a.x, y = a.y, dx = a.hx, dy = a.hy, v = 0, length = a.length - 0.2, width = a.width - 0.2}, {x = b.x, y = b.y, dx = b.hx, dy = b.hy, v = 0, length = b.length - 0.2, width = b.width - 0.2}, 0, 0) then
        local key = a.n .. ' ' .. b.n
        if not HITS[key] or tick - HITS[key] > 90 then
          HITS.n = (HITS.n or 0) + 1
          if os.getenv('HITS') == '3' then for _, d in ipairs({a, b}) do print('CAR ' .. d.n) for _, l in ipairs(d.trail or {}) do print('  ' .. l) end end print('---') end
          if os.getenv('HITS') == '2' then print(string.format('HIT %.1f s at %.0f %.0f: %s>%s lat %.2f v %.1f %s arc %s skirt %s | %s>%s lat %.2f v %.1f %s arc %s skirt %s', tick * DT, a.x, a.y, a.e.a.id, a.e.b.id, a.lat, a.v, tostring(a.by), tostring(a.arc and a.arc.on), tostring(a.skirts and true), b.e.a.id, b.e.b.id, b.lat, b.v, tostring(b.by), tostring(b.arc and b.arc.on), tostring(b.skirts and true))) end
        end
        HITS[key] = tick
      end end end end
  end
  for i = #list, 1, -1 do
    local d = list[i]
    if d.x then
      local l = last[d]
      if l then
        local vx, vy = (d.x - l.x) / DT, (d.y - l.y) / DT
        local v = math.sqrt(vx * vx + vy * vy)
        way, time = way + v * DT, time + DT
        if d.v < 0.3 then stands = stands + DT end
        if v > 2 and v < 60 then
          local fwd, across = vx * d.hx + vy * d.hy, vx * d.hy - vy * d.hx
          local a = math.abs(math.atan2(across, fwd)) -- it goes somewhere else than it points to
          slide, slides = slide + a * DT, slides + DT
          local spin = math.atan2(l.hx * d.hy - l.hy * d.hx, l.hx * d.hx + l.hy * d.hy) / DT
          local g = math.abs(spin * v)
          if g > 4.5 then turn = turn + DT local c = d.arc and d.arc.on and 'turn' or 'road' FAST[c] = (FAST[c] or 0) + DT end -- m/s2 to the side: nobody drives like that
          if math.abs(spin - (l.spin or spin)) / DT > 6 then jerks = jerks + 1 local c = d.arc and d.arc.on and 'turn' or (d.plan[1] and d.e.len - d.s < R.corner(d.e, d.plan[1]).cut or d.prev and d.s < R.corner(d.prev, d.e).cut) and 'kink' or 'road' if c == 'turn' then local u = (d.odo - d.arc.at) / d.arc.len c = u < 0.2 and 'turn starts' or u > 0.8 and 'turn ends' or 'turn' end if last[d].was and last[d].was:find('turn') and not c:find('turn') then c = 'after turn' end JERK[c] = (JERK[c] or 0) + 1 end l.was = d.arc and d.arc.on and 'turn' or 'road'
          l.spin = spin
        else l.spin = nil end
        if d.a < -1.5 and l.a >= -1.5 then brakes = brakes + 1 local w = d.by or '?' why[w] = (why[w] or 0) + 1 if w == 'bend' and BENDS then local e, f = d.e, d.plan[1] local c = f and R.corner(e, f) local k = string.format('%s-%s len %.0f vb %.0f kink %.0f next %s len %.0f va %.0f vb %.0f limit %.0f v %.0f', e.a.id, e.b.id, e.len, math.min(99, e.vb or 99), math.min(99, c and c.speed or 99), f and f.b.id or '-', f and f.len or 0, math.min(99, f and f.va or 99), math.min(99, f and f.vb or 99), e.limit, d.v) BENDS[#BENDS + 1] = k end end
        l.x, l.y, l.hx, l.hy, l.a = d.x, d.y, d.hx, d.hy, d.a
      else last[d] = {x = d.x, y = d.y, hx = d.hx, hy = d.hy, a = d.a} end
      local me = S.things[1]
      if me then
        local rx, ry = d.x - me.x, d.y - me.y
        local along, side = rx * d.hx + ry * d.hy, math.abs(rx * d.hy - ry * d.hx) -- along < 0: he is ahead
if not d.met and along > -34 and along < -26 and side < 8 and d.hx * WX + d.hy * WY > 0.9 then d.met, MET.came = tick, MET.came + 1 end
        if os.getenv('SNAP') and i == 1 and tick * DT == tonumber(os.getenv('SNAP')) then for _, o in ipairs(list) do if o.x and (o.x - me.x) ^ 2 + (o.y - me.y) ^ 2 < 2500 then print('SNAP', o.n, string.format('%.1f %.1f dir %.2f v %.1f by %s %s round %s no %s stuck %s gate %s', o.x - me.x, o.y - me.y, o.hy, o.v, o.by or '-', o.why or '-', tostring(o.round), tostring(o.no), tostring(o.stuck), tostring(o.gate or o.hold))) end end end
        if d.met and os.getenv('TRACE') and tick % 15 == 0 then print(string.format('%.1f car %d along %.1f lat %.2f want %.2f v %.1f a %.1f by %s mode %s skirt %s round %s side %s stuck %s no %s', tick * DT, d.n, along, d.lat, d.latWant or 0, d.v, d.a, d.by or '-', d.mode, tostring(d.skirtLat), tostring(d.round and true), tostring(d.side), tostring(d.stuck), tostring(d.no))) end
        if d.met then
          if d.v < 0.3 and not d.metStop then d.metStop = true MET.stops = MET.stops + 1 end
          if not d.metTouch and crowds.touch({x = d.x, y = d.y, dx = d.hx, dy = d.hy, v = 0, length = d.length - 0.1, width = d.width - 0.1}, {x = me.x, y = me.y, dx = me.dx, dy = me.dy, v = 0, length = 4.5, width = 1.8}, 0, 0) then d.metTouch = true if os.getenv('TRACE') then print('TOUCH', d.n, along, d.lat) end MET.touch = MET.touch + 1 end
          if along < 6 and d.mode == 'drive' then MET.slow = math.min(MET.slow or 99, d.v) end
          if along > 10 and rx * rx + ry * ry < 900 then MET.past, MET.time, d.met = MET.past + 1, MET.time + (tick - d.met) * DT, nil elseif rx * rx + ry * ry > 45 * 45 then d.met, d.metStop, d.metTouch = nil, nil, nil MET.came = MET.came - 1 end
        end
      end
      if out and tick % 6 == 0 and math.abs(d.x - ax) < 60 and math.abs(d.y - ay) < 60 then out:write(string.format('%d %.2f %.2f %.3f %.3f %.1f\n', d.n, d.x, d.y, d.hx, d.hy, d.v)) end
      if (d.x - ax) ^ 2 + (d.y - ay) ^ 2 > (REACH + 80) ^ 2 or d.hopeless then last[d] = nil m:remove(d) table.remove(list, i) put() end
    end
  end
end
if out then out:close() end
local w = {} for k, v in pairs(why) do w[#w + 1] = {k, v} end table.sort(w, function(a, b) return a[2] > b[2] end)
for i, v in ipairs(w) do w[i] = v[1] .. ' ' .. v[2] end
print(string.format('%-9s km/h %.1f, stands %.0f%%, points beside its way %.2f degrees, sudden steering %.1f per car and minute, corners too fast %.2f%%, brakes %.2f per car and minute (%s)', MOD:match('[^/]+$'):sub(-9), way / time * 3.6, stands / time * 100,
  math.deg(slide / slides), jerks / time * 60, turn / time * 100, brakes / time * 60, table.concat(w, ', ', 1, math.min(6, #w))))

if os.getenv('MORE') then for n, l in pairs({jerks = JERK, fast = FAST}) do io.write(n, ': ') for k, v in pairs(l) do io.write(k, ' ', string.format('%.0f', v), '  ') end print() end end
if S.things[1] then
  local me = S.things[1]
  print(string.format('%d came to him, %d went past, %.1f s from 30 m before to 10 m behind him, %d touched him, %d stopped', MET.came, MET.past, MET.time / math.max(1, MET.past), MET.touch, MET.stops))
end
if BENDS then table.sort(BENDS) for i = 1, #BENDS, 9 do print(BENDS[i]) end end

if HITS then print('drove into each other: ' .. (HITS.n or 0)) end
