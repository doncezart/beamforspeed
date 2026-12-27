-- The way on the small map (beamforspeed/lib/smallmap.lua): race and directions. Run: python dev_tests/run_lua.py dev_tests/smallmap_test.lua
local lib = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/smallmap.lua')
local failed = 0
local function check(ok, name) if not ok then failed = failed + 1 end print((ok and '  ok    ' or '  FAIL  ') .. name) end
local function vec(x, y, z) return {x = x, y = y, z = z} end
local sent, count
local function send(p) sent, count = p, (count or 0) + 1 end
-- a road with bends, 6 km
local road = {at = function(_, s, l) return s, 60 * math.sin(s / 90) + l, 10 end, raceAt = function() return 1 end}
local function off(points, x, y) -- how far a place is from the line
  local best = 1e9
  for i = 1, #points - 3, 2 do
    local ax, ay, ex, ey = points[i], points[i + 1], points[i + 2] - points[i], points[i + 3] - points[i + 1]
    local t = math.max(0, math.min(1, ((x - ax) * ex + (y - ay) * ey) / (ex * ex + ey * ey)))
    best = math.min(best, math.sqrt((ax + ex * t - x) ^ 2 + (ay + ey * t - y) ^ 2))
  end
  return best
end
local o = lib.new()
lib.update(o, 0.1, road, 1000, 6000, nil, vec, send)
local worst = 0
for s = 1000, 1700, 5 do worst = math.max(worst, off(sent, s, 60 * math.sin(s / 90) + 1)) end
check(worst < 1.2, string.format('a race: the line lies on its road, %.1f m off at most', worst))
check(sent[1] > 985 and sent[1] <= 1000 and #sent / 2 < 60, string.format('from where he is on, with only %d points', #sent / 2))
local rest = lib.rest(o)
check(rest[1].pos.x > 985 and rest[#rest].pos.x == 6000 and rest[#rest].distToTarget == 0, 'the game gets all of it, up to the finish')
check(lib.rest(o) == rest, 'and the same table as long as he stands there')
count = 0 for _ = 1, 100 do lib.update(o, 0.1, road, 1000, 6000, nil, vec, send) end
check(count == 0, 'nothing new: nothing is sent')
count = 0 for i = 1, 100 do lib.update(o, 0.1, road, 1000 + i * 5, 6000, nil, vec, send) end
check(count > 10 and count <= 21, 'twice a second while he drives: ' .. count .. ' in 10 s')
lib.update(o, 1, road, nil, 6000, nil, vec, send) check(sent and sent[1] > 1480, 'off the road: it stays where he was')
lib.update(o, 1, road, 5995, 6000, nil, vec, send) check(sent and sent[#sent - 1] == 6000, 'the finish is the end of it')
local path = {} for i = 1, 200 do path[i] = {pos = vec(0, i * 10, 0), distToTarget = 2000 - i * 10} end
lib.update(o, 1, nil, nil, nil, path, vec, send)
check(sent[2] == 10 and sent[#sent] >= 900 and sent[#sent] <= 920 and lib.rest(o) == nil, 'no race: the directions of the game, and nothing extra for its own map')
lib.update(o, 1, nil, nil, nil, {}, vec, send) check(sent == false, 'no directions: the line goes')
count = 0 lib.update(o, 1, nil, nil, nil, nil, vec, send) check(count == 0, 'once')
local t = os.clock() for i = 1, 200 do lib.update(o, 1, road, i * 20, 6000, nil, vec, send) end
check((os.clock() - t) / 200 < 0.001, string.format('%.2f ms each time', (os.clock() - t) / 200 * 1000))
print(failed == 0 and 'ALL OK' or failed .. ' FAILED')
