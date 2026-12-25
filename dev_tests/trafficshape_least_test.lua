-- From afar a copy has only the materials that matter. run_lua.py
local real = require
require = function(n) return dofile('policecommand' .. n:gsub('^/lua', '/lua') .. '.lua') end
local ok1, S = pcall(dofile, 'policecommand/lua/ge/extensions/beamforspeed/lib/trafficshape.lua') assert(ok1, S)
require = real
local good = true
local function check(ok, what) good = good and ok print((ok and '  ok    ' or '  FAIL  ') .. what) end
local pts, idx = {}, {}
local function sheet(n, x0, z, size) -- a flat piece of n x n squares
  local first = #idx
  for i = 0, n - 1 do for j = 0, n - 1 do
    local x, y, d = x0 + i / n * size, j / n * size, size / n
    for _, t in ipairs({{0, 0}, {1, 0}, {1, 1}, {0, 0}, {1, 1}, {0, 1}}) do pts[#pts + 1] = {x + t[1] * d, y + t[2] * d, z} idx[#idx + 1] = #pts - 1 end
  end end
  return first, #idx - first
end
local parts = {{'paint', sheet(60, -1, 1, 4)}, {'lettering', sheet(2, 0, 1.01, 0.5)}, {'x_lights_on', sheet(2, 1, 1.02, 0.5)}, {'x_windshield', sheet(2, 1.5, 1.03, 0.5)}}
local source = {pos = function(i) local p = pts[i + 1] return p[1], p[2], p[3] end, normal = function() return 0, 0, 1 end, uv = function(i) local p = pts[i + 1] return p[1] / 5, p[2] / 5 end, index = function(k) return idx[k + 1] end}
local shape = S.new(false)
for _, p in ipairs(parts) do S.add(shape, source, 'body_' .. p[1], p[1], p[2], p[3]) end
S.finish(shape)
local text = S.text(shape)
local function at(level, material) for id, m in text:gmatch('<geometry id="part%d+_(%w+)".-<triangles material="([^"]+)"') do if id == level and m == material then return true end end return false end
check(at('near', 'lettering') and at('middle', 'lettering'), 'near: everything is there')
check(not at('far', 'lettering') and not at('dot', 'lettering'), 'from afar the lettering is not drawn')
check(at('far', 'paint') and at('dot', 'paint') and at('far', 'x_lights_on') and at('far', 'x_windshield'), 'paint, lamps and windscreen stay')
local function sizes(k) local l, seen = {}, {} for s in S.text(shape, nil, k):gmatch('part1m(%d+)"') do s = tonumber(s) if not seen[s] then seen[s] = true l[#l + 1] = s end end table.sort(l) l[#l + 1] = tonumber(S.text(shape, nil, k):match('nulldetail(%d+)')) return table.concat(l, ' ') end
print(sizes(0.5), sizes(1), sizes(2))
check(sizes(1) == '3 16 38 90 2' and sizes(2) == '6 32 76 180 4' and sizes(0.5) == '2 8 19 45 1', 'the steps follow the mesh setting')
print(good and 'RESULT: all ok' or 'RESULT: WRONG')
