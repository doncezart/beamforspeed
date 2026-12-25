-- Does the police path keep to the road when the suspect only touches the dirt, and follow when it really leaves?
package.path = 'policecommand/lua/ge/extensions/?.lua;' .. package.path
local real = require; function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local Path = require('policecommand/lib/pathframe'); local bad
local road = {}; for i = 0, 60 do road[#road + 1] = {0, i * 20, 0} end
local function drive(side) -- side(y) = metres right of the centre line; returns how far the path 50 m behind strays
  local T, worst, x0 = Path.newTracker(), 0, side(0); local wayOff = false
  for y = 0, 700, 0.4 do T:setRoad(road, 4); local x = side(y); local dx = x - x0; x0 = x
    local L = math.sqrt(dx * dx + 0.16); T:update(x, y, 0, dx / L, 0.4 / L, 20, 0.02)
    if y > 200 then local px = T:pointAt(-50, 0); worst = math.max(worst, math.abs(px)); assert(px == px) end; wayOff = wayOff or T.wayOff end
  return worst, wayOff end
local function bump(h, from, to) return function(y) return (y < from or y > to) and 2 or 2 + (h - 2) * math.sin((y - from) / (to - from) * math.pi) end end
local function check(n, c, v) print(string.format('%s  %s (%.1f m from the centre line)', c and 'ok   ' or 'FAIL ', n, v)); bad = bad or not c end
local w, off = drive(bump(5.5, 300, 420)); check('two wheels in the dirt: police stay on the road', w < 3 and not off, w)
w, off = drive(bump(9, 300, 350)); check('short swerve round a pole: police stay on the road', w < 3 and not off, w)
w, off = drive(bump(25, 300, 600)); check('really leaves the road: police follow', w > 20 and off, w)
print(bad and 'RESULT: FAILURES' or 'RESULT: all ok')
