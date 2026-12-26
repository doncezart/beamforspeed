-- The order at junctions (trafficjunction.lua). Run: python dev_tests/run_lua.py dev_tests/junction_test.lua
-- Copies only, on made-up junctions. How it does on the real roads: traffic_jam_test.lua. Its helpers are the first part of traffic_test.lua.
local f = assert(io.open('dev_tests/traffic_test.lua', 'rb')) local head = f:read('*a'):gsub('\r', '') f:close()
head = head:sub(1, assert(head:find("print('Roads')\n", 1, true)) - 1)
assert(loadstring(head .. [=[

-- n cars per arm, all start at once. Returns how many got through, the longest stand in s, how often two were in one place
local function rush(nodes, links, arms, n, things, seconds, o)
  o = o or {}
  local net = network(nodes, links)
  local m = minds.new(net, {random = dice, light = o.light})
  local list = {}
  for _, a in ipairs(arms) do -- {x, y at the far end, dx, dy towards the junction}
    for i = 1, n do
      local e, s = net:closest(a[1] + a[3] * i * 12 - a[4] * -2, a[2] + a[4] * i * 12 - a[3] * 2, 0, a[3], a[4], 6)
      list[#list + 1] = m:add(e, s, 1, 8, o.size and i == 2 and o.size or SIZE, 'calm')
    end
  end
  local S, stood, most, touched, through, moved, wrong = {things = things or {}}, {}, 0, 0, 0, {}, 0
  run(m, S, seconds, function(t)
    if o.each then o.each(t, S, m, list) end
    if m.frame % 15 ~= 0 then return end
    for i, d in ipairs(list) do
      if not d.gone and d.x then
        local far = sqrt(d.x * d.x + d.y * d.y)
        moved[i] = moved[i] or far < 12
        if moved[i] and far > 45 and not d.through then d.through, through = true, through + 1 end
        stood[i] = d.v < 0.3 and d.why ~= 'light' and d.mode == 'drive' and (stood[i] or 0) + 0.25 or 0
        most = max(most, stood[i])
        if far > 14 and far < 60 and d.lat < -0.3 and d.e.two and not d.round then wrong = wrong + 0.25 end
        if far > 150 and d.through then m:remove(d) end
        for k = i + 1, #list do local b = list[k] if b.x and not b.gone and not d.gone and crowds.touch({x = d.x, y = d.y, dx = d.hx, dy = d.hy, v = 0, length = d.length - 0.5, width = d.width - 0.4}, {x = b.x, y = b.y, dx = b.hx, dy = b.hy, v = 0, length = b.length - 0.5, width = b.width - 0.4}, 0, 0) then touched = touched + 1 if os.getenv('SHOW') then print(t, d.n, b.n, d.x, d.y, b.x, b.y, d.why, b.why) end end end
      end
    end
  end)
  return through, #list, most, touched, wrong
end
local function tell(name, limit, through, all, most, touched, wrong)
  check(through == all and most <= limit and touched == 0 and wrong < 2, string.format('%s: %d of %d through, nobody stands longer than %.0f s, %d looks at two in one place, %.0f s on the wrong side', name, through, all, most, touched, wrong))
end
local four = {c = {0, 0}, n = {0, 300}, s = {0, -300}, e = {300, 0}, w = {-300, 0}}
local cross = {{'s', 'c'}, {'c', 'n'}, {'w', 'c'}, {'c', 'e'}}
local arms = {{0, -300, 0, 1}, {0, 300, 0, -1}, {-300, 0, 1, 0}, {300, 0, -1, 0}}
tell('four roads, 10 cars on each', 60, rush(four, cross, arms, 10, nil, 240))
tell('a T junction', 60, rush({c = {0, 0}, n = {0, 300}, e = {300, 0}, w = {-300, 0}}, {{'c', 'n'}, {'w', 'c'}, {'c', 'e'}}, {arms[2], arms[3], arms[4]}, 10, nil, 240))
tell('two close junctions', 60, rush({c = {-6, 0}, d = {6, 0}, n = {-6, 300}, s = {6, -300}, e = {300, 0}, w = {-300, 0}}, {{'c', 'd'}, {'c', 'n'}, {'d', 's'}, {'w', 'c'}, {'d', 'e'}}, {{6, -300, 0, 1}, {-6, 300, 0, -1}, arms[3], arms[4]}, 8, nil, 240))
tell('a long truck in every queue', 60, rush(four, cross, arms, 8, nil, 240, {size = {length = 9, width = 2.4}}))
tell('a wreck in the middle', 90, rush(four, cross, arms, 6, {car('car', 1.5, 1.5, 0.7, 0.7, 0)}, 300))
tell('the player stands in it', 90, rush(four, cross, arms, 6, {car('me', 1.5, -2, 0, 1, 0)}, 300))
do
  local cop = car('cop', 0, -290, 0, 1, 0, true)
  local hit = 0
  local a, b, c, d2, e = rush(four, cross, {arms[3], arms[4]}, 8, {cop}, 200, {each = function(t, S, m, list)
    cop.speed = t > 8 and 22 or 0
    for _, d in ipairs(list) do if d.x and not d.gone and abs(d.x - cop.x) < 2 and abs(d.y - cop.y) < 3 then hit = hit + 1 end end
  end})
  check(hit == 0, 'a siren comes through and nobody is in its way')
  tell('and afterwards it goes on', 60, a, b, c, d2, e)
end
do
  local time, ran = 0, 0
  local function light(a) local ns = a == 'n' or a == 's' local g = time % 40 return (g < 17) == ns and g % 20 < 17 and 'go' or 'stop' end
  local was = {}
  local a, b, c, d2, e = rush(four, cross, arms, 8, nil, 300, {light = light, each = function(t, S, m, list)
    time = t
    -- 7.2 m: the front is half a metre over the line. Whoever waits there stands at 7.8 to 9
    for i, d in ipairs(list) do if d.x and not d.gone then local far = sqrt(d.x ^ 2 + d.y ^ 2) if was[i] and was[i] >= 7.2 and far < 7.2 and not d.through and light(d.e.a.id) == 'stop' and light(d.e.a.id) ~= 'go' and time % 20 > 5 and time % 20 < 16 then ran = ran + 1 end was[i] = far end end
  end})
  check(ran == 0, ran .. ' drove in at red')
  tell('with traffic lights', 60, a, b, c, d2, e)
end
do -- a real car stops in one go too: its view got shorter as it slowed down, so it forgot the junction, gave gas, saw it again, braked
  local a, flips, stood = nil, 0, nil
  rush(four, cross, {arms[1]}, 1, nil, 60, {light = function() return 'stop' end, each = function(t, S, m, list)
    local d = list[1]
    if a and a > 0.3 and d.a < -0.3 then flips = flips + 1 end
    a = d.a
    if d.a < -0.3 then d.v = max(0, d.v - 0.05) end -- like a real car whose brakes take more than was asked for
    if not stood and d.v < 0.3 then stood = t end
  end})
  check(flips <= 1 and stood and stood < 45, string.format('at red it brakes %d times and stands after %.0f s', flips, stood or -1))
end
print(string.format('\n%d ok, %d failed', good, bad))
if bad > 0 then error('failed') end
]=], '=junctions'))()
