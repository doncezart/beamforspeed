-- What the road builder knows about where a road ends, on small made-up roads.
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local real = require; function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local R, P = require('policecommand/lib/roadline'), require('policecommand/lib/pathframe')
local bad = 0; local function check(n, c, v) print((c and 'ok    ' or 'FAIL  ') .. n .. (v and ' (' .. tostring(v) .. ')' or '')); if not c then bad = bad + 1 end end
local function road(extra, w) local g, p, r = {}, {}, {}
  local function node(n, x, y, h) p[n] = {x = x, y = y, z = 0}; r[n] = h or 5; g[n] = g[n] or {} end
  local function link(a, b) g[a][b] = {drivability = 1}; g[b][a] = g[a][b] end
  for i = 0, 10 do node('s' .. i, 0, i * 30) if i > 0 then link('s' .. i - 1, 's' .. i) end end
  for _, e in ipairs(extra) do node(e[1], e[2], e[3], e[4]); link(e[5] or 's10', e[1]) end
  return g, p, r end
local function build(extra) local g, p, r = road(extra); local n, pts, len, ends = R.build(g, p, 's0', 's1', 0, 1, 640, nil, r); return n, pts, len, ends end
local tee = {{'l', -60, 300}, {'r', 60, 300}}
local n, pts, len, ends = build(tee); check('T-junction: known, 300 m away', ends and ends.why == 'junction' and len == 300 and ends.speed < 13)
local _, _, _, e2 = build({}); check('the road just ends', e2 and e2.why == 'end' and e2.speed < 6)
local n3, _, l3, e3 = build({{'r', 60, 300}, {'r2', 260, 300, nil, 'r'}, {'r3', 460, 300, nil, 'r2'}}); check('a sharp corner: the road goes on round it', #n3 > 11 and not e3 or l3 >= 640, l3)
local _, _, _, e4 = build({{'l', -60, 300}, {'r', 60, 300}, {'t', 0, 340, 1.8}, {'t2', 0, 800, 1.8, 't'}}); check('only a track goes on straight: slow there', e4 and e4.why == 'track' and e4.speed < 16)
local _, _, _, e5 = build({{'a', 0, 340}, {'a2', 0, 900, nil, 'a'}, {'r', 60, 300}}); check('a side road is no reason to slow down', e5 == nil)
local T = P.newTracker(); T:setRoad(pts, 5, ends); T:update(0, 20, 0, 0, 1, 50, 0.02)
local far, near = T:cornerSpeed(-40, 55, 1.6), T:cornerSpeed(225, 55, 1.6)
check('320 m before it: still fast', far > 45, math.floor(far * 3.6)); check('55 m before it: slow already', near < 24, math.floor(near * 3.6))
check('distance to it', T.endS and math.abs(T.endS - 280) < 4, T.endS)
print(bad == 0 and 'RESULT: all ok' or 'RESULT: ' .. bad .. ' FAILURES')
