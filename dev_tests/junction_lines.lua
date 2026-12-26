-- One car at a time over a junction of the real map, from every road into every other. Writes the ways for flow_picture.py, prints how sharp they are
-- python dev_tests/run_lua.py dev_tests/junction_lines.lua    env MOD, NODES = names with commas, OUT = file
local MOD = os.getenv('MOD') or 'policecommand'
package.path = '?.lua;' .. package.path
table.clear = require('table.clear')
local realRequire = require
require = function(n) return realRequire((n:gsub('^/lua/ge/extensions/', MOD .. '/lua/ge/extensions/'))) end
local R = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
local minds = require('/lua/ge/extensions/beamforspeed/lib/trafficmind')
local data = dofile('dev_tests/roads_east.lua')
local pos, rad, graph = {}, {}, {}
for id, p in pairs(data.nodes) do pos[id], rad[id], graph[id] = {x = p[1], y = p[2], z = p[3]}, p[4], {} end
for _, l in ipairs(data.links) do local d = {inNode = l[1], outNode = l[2], drivability = l[3], speedLimit = l[4], lanes = l[5], oneWay = l[6], type = l[11] and 'private' or nil} graph[l[1]][l[2]], graph[l[2]][l[1]] = d, d end
local net = R.new(graph, pos, rad, 1) net:build()
local seed = 7 local function dice() seed = (seed * 16807) % 2147483647 return seed / 2147483647 end
local out, n = os.getenv('OUT') and io.open(os.getenv('OUT'), 'w'), 0
for name in (os.getenv('NODES') or 'wp32'):gmatch('[^,]+') do
  local cx, cy = pos[name].x, pos[name].y
  for _, last in ipairs(net.edges) do
    if last.b.id == name then
      -- 60 m back on the straightest way
      local first, back = last, last.len
      local chain = {last}
      while back < 60 do
        local best
        for _, e in ipairs(net.edges) do if e.b == first.a and e ~= first.back and (not best or e.dx * first.dx + e.dy * first.dy > best.dx * first.dx + best.dy * first.dy) then best = e end end
        if not best then break end
        first, back = best, back + best.len table.insert(chain, 1, best)
      end
      for _, f in ipairs(last.b.out) do
        if f ~= last.back then
          local m = minds.new(net, {random = dice})
          local d = m:make(chain[1], math.max(0, back - 60), 1, 8, {length = 4.6, width = 1.9}, 'calm')
          d.wobble = 0
          for i = #d.plan, 1, -1 do d.plan[i] = nil end
          for i = 2, #chain do d.plan[#d.plan + 1] = chain[i] end
          d.plan[#d.plan + 1] = f
          m:enter(d) m:plan(d)
          n = n + 1
          local px, py, h, most, turned, way, slow = nil, nil, nil, 0, 0, 0, 99
          for tick = 1, 30 * 40 do
            m:update(1 / 30, {things = {}})
            if d.gone then break end
            if px then
              local step = math.sqrt((d.x - px) ^ 2 + (d.y - py) ^ 2)
              way = way + step
              if step > 0.01 then
                local now = math.atan2(d.y - py, d.x - px)
                if h then local by = math.abs((now - h + math.pi) % (2 * math.pi) - math.pi) turned = turned + by if way > 5 then most = math.max(most, by / step * 30 * step * 30 * step) end end
                h = now
              end
              slow = math.min(slow, d.v)
            end
            px, py = d.x, d.y
            if out then out:write(string.format('%d %.2f %.2f %.3f %.3f %.1f\n', n, d.x, d.y, d.hx, d.hy, d.v)) end
            if way > 115 then break end
          end
          local straight = math.deg(math.acos(math.max(-1, math.min(1, chain[1].dx * f.dx + chain[1].dy * f.dy))))
          print(string.format('%s %-9s -> %-9s bend %3.0f, steers %3.0f degrees in all, %.1f m/s2 at most, slowest %.0f km/h', name, last.a.id, f.b.id, straight, math.deg(turned), most, slow * 3.6))
        end
      end
    end
  end
end
if out then out:close() end
