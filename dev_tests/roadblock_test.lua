-- Roadblocks at speed: how much ground the pack loses at its own roadblock, the interceptor that waits at the side of the road, and
-- attacks out of a side road. Real tactics, dispatcher and driver on a made-up road with side roads, simple cars with dry tyres.
-- Usage: roadblock_test.lua [pass|chaser|side]   env MOD = another version (only 'pass' works with old ones), LOG=1, V=1
local MOD, LOG, V = os.getenv('MOD') or 'policecommand', os.getenv('LOG'), os.getenv('V')
package.path = MOD .. '/lua/ge/extensions/?.lua;' .. MOD .. '/lua/vehicle/?.lua;' .. package.path
local real = require
function require(n) return real((n:gsub('^/lua/ge/extensions/', ''))) end
local P = 'policecommand/lib/'
local Dispatch, Tactics, Path, Net, Road, Heat, Fleet, Guard = require(P .. 'dispatch'), require(P .. 'tactics'), require(P .. 'pathframe'), require(P .. 'roadnet'), require(P .. 'roadline'), require(P .. 'heat'), require(P .. 'fleet'), require(P .. 'roadblock')
local Driver = require('extensions/policecommand/driverCore')
local sqrt, abs, min, max, sin, cos, floor = math.sqrt, math.abs, math.min, math.max, math.sin, math.cos, math.floor
local function clamp(v, a, b) return max(a, min(b, v)) end
local GRIP, DT = 1.05, 1 / 40
local failed = 0
local SPEEDS = {60, 100, 150, 200, 250}; if os.getenv('KMH') then SPEEDS = {tonumber(os.getenv('KMH'))} end
local function check(name, ok, more) if not ok then failed = failed + 1 end print((ok and 'ok    ' or 'FAILED ') .. name .. (more and '  (' .. more .. ')' or '')) end

-- the main road goes north with a few gentle bends, a side road every 330 m, made of short pieces as on the real maps
local graph, pos, radii = {}, {}, {}
local function link(a, b) local e = {drivability = 1, inNode = a}; graph[a][b], graph[b][a] = e, e end
local function node(n, x, y, r) graph[n], pos[n], radii[n] = {}, {x = x, y = y, z = 0}, r end
local function build(R)
  graph, pos, radii = {}, {}, {}
  local x, h = 0, 0
  for i = 0, 400 do
    node('m' .. i, x, i * 30, R); h = 0.12 * sin(i / 9); x = x + math.tan(h) * 30
    if i > 0 then link('m' .. i - 1, 'm' .. i) end
    if i % 11 == 5 then
      local side = i % 2 == 0 and 1 or -1; local last = 'm' .. i
      for k = 1, 12 do local n = 's' .. i .. '_' .. k; node(n, pos['m' .. i].x + side * k * 14, i * 30 - k * 1.5, 3); link(last, n); last = n end
    end
  end
end
local function closest(x, y)
  local best, a, b = 1e9, nil, nil
  local function try(n1, n2) local p, q = pos[n1], pos[n2]; if not p or not q then return end
    local ex, ey = q.x - p.x, q.y - p.y; local t = clamp(((x - p.x) * ex + (y - p.y) * ey) / (ex * ex + ey * ey), 0, 1); local d = (p.x + ex * t - x) ^ 2 + (p.y + ey * t - y) ^ 2
    if d < best then best, a, b = d, n1, n2 end end
  local i = floor(y / 30)
  for k = i - 2, i + 2 do try('m' .. k, 'm' .. k + 1); if k % 11 == 5 then local last = 'm' .. k; for j = 1, 12 do local n = 's' .. k .. '_' .. j; try(last, n); last = n end end end
  return a, b, sqrt(best)
end
local function route(x, y, z, dx, dy, len) local a, b, d = closest(x, y); if not a or d > 30 then return end
  local nodes, points, length, ends = Road.build(graph, pos, a, b, dx, dy, len); return {nodes = nodes, points = points, length = length, radius = radii[nodes[1]], ends = ends} end

local OFF = {-1.6, 0, 1.6}
local function world(o) -- o: speed m/s, heat, radius, pack = {metres behind ...}, edges, seed
  math.randomseed(o.seed or 1); build(o.radius or 3.8)
  local W = {time = 0, bumps = 0, hits = {}, said = {}}
  local team = Tactics.new(3); team.noArrest = true
  local sus = {x = 0, y = 300, z = 0, dx = 0, dy = 1, vx = 0, vy = o.speed, speed = o.speed, length = 4.6, width = 1.9, slide = 0}
  local S = {units = {}, wrecks = {}, replacements = {}, suspect = sus, tracker = Path.newTracker(), team = team, heat = Heat.new(o.heat or 6), level = 3, need = {}, maxCars = 6, replace = false, graph = graph, positions = pos}
  local bodies, nextId = {}, 0
  local G = {place = function(id, x, y, z, dx, dy) bodies[id] = {x = x, y = y, dx = dx, dy = dy, v = 0, side = 0, drv = Driver.new(), gear = 1, wait = 0} end, hide = function(id) bodies[id] = nil end, remove = function() end, command = function() end,
    route = route, side = function() return 1 end, radius = function(x, y) return (radii[(closest(x, y))] or 3) end, seen = function(x, y) return (x - sus.x) ^ 2 + (y - sus.y) ^ 2 < 110 ^ 2 end,
    edges = function() local e = o.edges or {}; return e[1], e[2] end}
  local desk = Dispatch.new(S, G, math.random)
  W.team, W.sus, W.S, W.desk, W.bodies, W.G = team, sus, S, desk, bodies, G
  for _, k in ipairs(o.stock or {'interceptor', 'interceptor', 'interceptor', 'interceptor', 'interceptor', 'highway', 'highway', 'super', 'fast', 'van', 'heavy', 'suv', 'heavy'}) do nextId = nextId + 1; desk:stock(nextId, k, 4.9, 1.95) end
  local say = team.say; team.say = function(self, text, event, unit) W.said[#W.said + 1] = {W.time, text, event}; if LOG then print(string.format('   %.1f %s [%s]', W.time, text, event or '-')) end return say(self, text, event, unit) end
  local net = Net.newNet(graph, pos, closest, radii)
  for i, back in ipairs(o.pack or {}) do
    local u = desk:join(nil, 'interceptor', (i % 2 == 0 and 1.6 or -1.6), sus.y - back, 0, 0, 1); u.joining = nil; bodies[u.id].v = o.speed; W['p' .. i] = u
  end
  local path = {}; for i = 0, 400 do path[#path + 1] = {pos['m' .. i].x, pos['m' .. i].y, 0} end
  local at, lat, wasX, wasY = Road.progress(path, 0, 300), o.lat or 1.7, nil, nil
  W.lat = lat
  local function pose(d, l) local p, dx, dy = Road.at(path, d); return p.x + dy * l, p.y - dx * l, dx, dy end
  W.pose = pose
  local rt, timer = nil, 0
  function W.step()
    W.time = W.time + DT
    if W.steer then W.steer(W) end
    -- the suspect: at its speed, and through whatever is open
    local goal = o.lat or 1.7
    for _, h in ipairs(W.hazards or {}) do local d = (h.x - sus.x) * sus.dx + (h.y - sus.y) * sus.dy
      if h.gap and d > -4 and d < 20 + sus.speed * 2 and (h.x - sus.x) ^ 2 + (h.y - sus.y) ^ 2 < 200 ^ 2 then local hx, hy = pose(Road.progress(path, h.x, h.y), 0); goal = (h.x - hx) * h.dy - (h.y - hy) * h.dx + h.gap end end
    local d = goal - W.lat; local want = clamp((d < 0 and -1 or 1) * sqrt(2 * 5 * abs(d)), -6, 6); if abs(d) < 0.15 then want = d * 2 end -- no kinks: it swerves with 8 m/s2
    W.drift = (W.drift or 0) + clamp(want - (W.drift or 0), -8 * DT, 8 * DT); W.lat = W.lat + W.drift * DT
    if not W.offAt then at = at + sus.speed * DT; local x, y, dx, dy = pose(at, W.lat); local q = W.drift / max(5, sus.speed); dx, dy = dx + dy * q, dy - dx * q; local n = sqrt(dx * dx + dy * dy); dx, dy = dx / n, dy / n
      sus.vx, sus.vy = dx * sus.speed, dy * sus.speed; sus.x, sus.y, sus.dx, sus.dy = x, y, dx, dy
    else sus.x, sus.y, sus.dx, sus.dy = sus.x + W.offAt[1] * sus.speed * DT, sus.y + W.offAt[2] * sus.speed * DT, W.offAt[1], W.offAt[2]; sus.vx, sus.vy = sus.dx * sus.speed, sus.dy * sus.speed end
    W.at = at
    timer = timer - DT; if timer <= 0 then timer = 0.5; rt = route(sus.x, sus.y, 0, sus.dx, sus.dy, 640) end
    S.tracker:setRoad(rt and rt.points, rt and rt.radius, rt and rt.ends); S.tracker:update(sus.x, sus.y, 0, sus.dx, sus.dy, sus.speed, DT)
    if W.pin then for i, back in ipairs(o.pack or {}) do local b = bodies[W['p' .. i].id]; b.x, b.y, b.dx, b.dy = pose(at - back, 1.7); b.v, b.yaw = sus.speed, 0; b.drv = Driver.new() end end
    local act = {}
    for _, u in ipairs(S.units) do if not u.gone then local b = bodies[u.id]
      u.x, u.y, u.z, u.dx, u.dy, u.speed, u.grip = b.x, b.y, 0, b.dx, b.dy, abs(b.v), GRIP; u.doing = b.drv.doing
      if u.joining then u.joining = u.joining - DT; if u.joining <= 0 then u.joining = nil; if u.start and u.solo and u.solo.job == 'lead' then b.v = u.start end end end
      if not u.joining and not u.out then act[#act + 1] = u end end end
    desk:update(DT); W.hazards = desk:hazards()
    local off = S.tracker.roadOffset or 0; local R = rt and rt.radius or 4
    local env = {roomLeft = R + off, roomRight = R - off, shoulderLeft = 0.8, shoulderRight = 0.8, offRoad = false, grip = GRIP, net = net, hazards = W.hazards, lane = 1, heat = S.heat.level}
    if rt then local ahead = {}; for i = 2, #rt.nodes do ahead[i - 1] = rt.nodes[i] end; env.road = {x = sus.x, y = sus.y, dx = sus.dx, dy = sus.dy, speed = sus.speed, n1 = rt.nodes[1], n2 = rt.nodes[2], ahead = ahead} end
    for _, u in ipairs(S.units) do u.ready, u.launch = nil, nil end
    if act[1] then team:update(S.tracker, act, sus, env, DT) end
    for _, u in ipairs(act) do local b = bodies[u.id]; if b then
      assert(u.wantSpeed == u.wantSpeed and u.aimX == u.aimX, 'nan')
      local e = {x = b.x + b.dx * 2.45, y = b.y + b.dy * 2.45, dx = b.dx, dy = b.dy, speed = b.v, width = 1.95, length = 4.9, grip = GRIP}
      local mode, p, q, w = Driver.step(b.drv, e, {x = u.aimX, y = u.aimY, speed = u.wantSpeed, push = u.push, cars = u.cars, path = u.path, walls = u.walls}, function(_, _, d) return d end, DT, function() end)
      local steer, want, power = 0, 0, 1
      if mode == 'go' then local rx, ry = p - e.x, q - e.y; local l = max(0.1, sqrt(rx * rx + ry * ry)); steer = clamp((rx * b.dy - ry * b.dx) / l * (2 * 2.9 / max(6, l)) * 2.2, -0.6, 0.6); want = w; b.given = w
      else steer, want = p * 0.6, q * 12; power = 0.7 end
      local gear = want < -0.2 and -1 or want > 0.2 and 1 or b.gear
      if gear ~= b.gear and abs(b.v) < 0.5 then b.wait = b.wait + DT; want = 0; if b.wait > (u.ready and 0.4 or 0.6) then b.gear, b.wait = gear, 0 end end
      local a = (b.v < 13 and 8.5 or b.v < 35 and 6.5 or 4.5) * power
      b.v = b.v + clamp(want - b.v, (b.v > 0 and -9.5 or -5) * DT, (b.v < 0 and 9 or a) * DT)
      local most = 9.81 * GRIP / max(abs(b.v), 1); b.yaw = (b.yaw or 0) + (clamp(b.v / 2.9 * math.tan(steer), -most, most) - (b.yaw or 0)) * min(1, DT / 0.12)
      local c, s = cos(b.yaw * DT), sin(b.yaw * DT); b.dx, b.dy = b.dx * c + b.dy * s, b.dy * c - b.dx * s
      b.side = b.side * (1 - min(1, 3 * DT)); b.x, b.y = b.x + (b.dx * b.v + b.dy * b.side) * DT, b.y + (b.dy * b.v - b.dx * b.side) * DT
      u.hitFor = (u.hitFor or 9) + DT end end
    -- contact
    for i, u in ipairs(act) do local b = bodies[u.id]
      if b then for j = i + 1, #act do local c = bodies[act[j].id]
        if c and abs(b.x - c.x) < 6 and abs(b.y - c.y) < 6 then local hit
          for _, k in ipairs(OFF) do for _, m in ipairs(OFF) do if (b.x + b.dx * k - c.x - c.dx * m) ^ 2 + (b.y + b.dy * k - c.y - c.dy * m) ^ 2 < 1.8 ^ 2 then hit = true end end end
          if hit then local rx, ry = c.x - b.x, c.y - b.y; local l = max(0.1, sqrt(rx * rx + ry * ry)); local close = ((b.dx * b.v - c.dx * c.v) * rx + (b.dy * b.v - c.dy * c.v) * ry) / l
            if close > 2.5 and (u.hitFor > 1 or act[j].hitFor > 1) then W.bumps = W.bumps + 1; if LOG then print(string.format('   %.1f BUMP %.0f km/h %s [%s] %s [%s]', W.time, close * 3.6, u.name, u.text or '', act[j].name, act[j].text or '')) end end
            u.hitFor, act[j].hitFor = 0, 0; if close > 0 then local f, r = b, c; if ((c.x - b.x) * b.dx + (c.y - b.y) * b.dy) < 0 then f, r = c, b end; local mid = (b.v + c.v) / 2; b.v, c.v = mid, mid end
            b.x, b.y, c.x, c.y = b.x - rx / l * 0.06, b.y - ry / l * 0.06, c.x + rx / l * 0.06, c.y + ry / l * 0.06 end end end
      local hit; for _, k in ipairs(OFF) do for _, m in ipairs(OFF) do if (b.x + b.dx * k - sus.x - sus.dx * m) ^ 2 + (b.y + b.dy * k - sus.y - sus.dy * m) ^ 2 < 1.85 ^ 2 then hit = true end end end
      if hit then if not u.touched then W.hits[#W.hits + 1] = {time = W.time, u = u, across = abs((b.dx * sus.dy - b.dy * sus.dx) * b.v), along = (b.x - sus.x) * sus.dx + (b.y - sus.y) * sus.dy, speed = b.v} end; u.touched = true; b.v = min(b.v, max(0, sus.speed * 0.98)) else u.touched = nil end end end
    if W.watch then W.watch(W) end
  end
  function W.run(t, stop) for _ = 1, t / DT do W.step(); if stop and stop() then return true end end end
  function W.heard(event) for _, s in ipairs(W.said) do if s[3] == event then return s end end end
  function W.back(u) local p = Road.progress(path, u.x, u.y); return at - p end
  function W.quiet() S.heat.points = Heat.LEVELS[S.heat.level] + 1; desk.supportIn, desk.sideIn = 1e9, 1e9 end
  W.pin = true
  for _ = 1, 4 / DT do W.step() end W.quiet(); W.pin = nil; return W -- by then there is a trail to follow
end
local only = arg and arg[1]
WHY = os.getenv('WHY') and {} or nil -- what slows them down in front of the roadblock

if not only or only == 'pass' then
  print('-- the pack passes its own roadblock')
  local all, total = {n = 0, low = 0, lost = 0, stuck = 0, bumps = 0}, 0
  for _, kind in ipairs({'static', 'anticipating'}) do
    for _, kmh in ipairs(SPEEDS) do
      local n, low, lost, stuck, bumps = 0, 0, 0, 0, 0
      for _, c in ipairs({{3.8}, {3.8, {false, true}}, {5}, {5.6, {true, true}}, {3.3, {false, false}}}) do
        local W = world({speed = kmh / 3.6, heat = 6, radius = c[1], edges = c[2], pack = {14, 26, 40, 56}, seed = kmh})
        W.desk.random = function() return kind == 'static' and 0.99 or 0.0 end
        W.desk.poor = 99; W.S.heat.level = 5; W.desk.closedRoad = function() end
        if W.desk:roadblock() then
          local site = W.desk.sites[1]; W.S.heat.level = 6; W.quiet()
          local seen, before, start = {}, {}, W.bumps
          W.run(40, function() W.quiet()
            for i = 1, 4 do local u = W['p' .. i]
              if (site.eta or 99) < 4 and not before[i] then before[i] = W.back(u); seen[i] = 1e9 end
              local along = Guard.at(site, u.x, u.y); if before[i] and along > -120 and along < 10 then seen[i] = min(seen[i], u.speed)
                if WHY and u.wantSpeed < W.sus.speed - 2 then local k = (u.text or '') .. ' | ' .. (u.limit or '-'); WHY[k] = (WHY[k] or 0) + (W.sus.speed - u.speed) * DT end
                if WHY and u.speed > (Driver.given and 0 or 0) and W.bodies[u.id].given and W.bodies[u.id].given < u.wantSpeed - 2 then local k = 'DRIVER ' .. u.doing; WHY[k] = (WHY[k] or 0) + (u.wantSpeed - W.bodies[u.id].given) * DT end end
              if os.getenv('TR') and floor(W.time / DT + 0.5) % 10 == 0 and (site.eta or 99) < 5 and i <= 2 then print(string.format('TR %.1f eta %.1f %d al %.0f v %.0f want %.0f given %.0f lineL %.1f l %.1f [%s|%s|%s] block %.1f v %.1f', W.time, site.eta, i, along, u.speed * 3.6, u.wantSpeed * 3.6, (W.bodies[u.id].given or 0) * 3.6, u.lineL or 0, u.l, u.text, u.limit or '-', u.doing or '-', site.cars[1] and select(2, Guard.at(site, site.cars[1].x, site.cars[1].y)) or 0, site.cars[1] and site.cars[1].speed or 0)) end end
            if site.passed then W.after = (W.after or 0) + DT end return (W.after or 0) > 6 end)
          for i = 1, 4 do local u = W['p' .. i]; if before[i] and not u.solo or before[i] and site.passed then
            n = n + 1; local past = Guard.at(site, u.x, u.y) > 5; if not past then stuck = stuck + 1 end
            low = low + (past and seen[i] < 1e8 and seen[i] or 0); lost = lost + W.back(u) - before[i] end end
          bumps = bumps + W.bumps - start
          if V then print(string.format('      %s %d km/h radius %.1f %s: kind %s, slowest %.0f %.0f %.0f %.0f, bumps %d', kind, kmh, c[1], c[2] and tostring(c[2][1]) .. '/' .. tostring(c[2][2]) or '-', site.kind, (seen[1] or 0) * 3.6, (seen[2] or 0) * 3.6, (seen[3] or 0) * 3.6, (seen[4] or 0) * 3.6, W.bumps - start)) end
        elseif V then print('      no place', kind, kmh, c[1]) end
      end
      if n > 0 then print(string.format('      %-12s %3d km/h: %2d passages, slowest moment %3.0f km/h, %3.0f m lost, %d not past, %d bumps', kind, kmh, n, low / n * 3.6, lost / n, stuck, bumps))
        all.n, all.low, all.lost, all.stuck, all.bumps, total = all.n + n, all.low + low / (kmh / 3.6), all.lost + lost, all.stuck + stuck, all.bumps + bumps, total + 1 end
    end
  end
  if WHY then local l = {}; for k, v in pairs(WHY) do l[#l + 1] = {k, v} end; table.sort(l, function(a, b) return a[2] > b[2] end); for i = 1, min(14, #l) do print(string.format('      %6.0f m  %s', l[i][2], l[i][1])) end end
  local share = all.low / all.n
  print(string.format('      all: %d passages, slowest moment %.0f%% of the suspect\'s speed, %.0f m lost on average, %d not past, %d bumps', all.n, share * 100, all.lost / all.n, all.stuck, all.bumps))
  -- before this round 54 %, now 68 %. The aim was 70 %: this only guards against falling back
  check('the pack keeps most of its speed at its own roadblock', share > 0.63, string.format('%.0f%%', share * 100))
  check('everybody gets past', all.stuck <= all.n * 0.03, all.stuck .. ' of ' .. all.n)
end

if not only or only == 'chaser' then
  print('-- an interceptor waits at an angle and comes after the suspect')
  do
    local support, tight, worst, bad = require(P .. 'support'), 0, 99, 0
    for r = 2.3, 7, 0.1 do for _, side in ipairs({1, -1}) do for _, ground in ipairs({'nil', 'open', 'wall'}) do
      local g; if ground == 'open' then g = false elseif ground == 'wall' then g = true end
      local p = support.chaser({4.9, 1.95}, r, side, g, g)
      if p then worst = min(worst, p.open); if p.angle < math.rad(29.9) or p.angle > math.rad(50) or p.nose ~= -side or p.aside * side <= 0 then bad = bad + 1 end elseif ground == 'open' then tight = max(tight, r) end end end end
    check('30 to 50 degrees, tail to its own side, the rest of the road stays open', bad == 0 and worst >= 2.49, string.format('at least %.1f m open, open ground: from %.1f m road', worst, 2 * tight + 0.2))
    local only, seen = true, {}
    for tier = 1, 5 do for i = 1, 200 do local k = Fleet.choose(tier, {role = 'chaser'}, {}, {}, math.random); if Fleet.weight(k, tier, {role = 'chaser'}) > 0 then seen[k] = true; if Fleet.KINDS[k].slow or (Fleet.KINDS[k].fast or 0) < 0.5 then only = false end end end end
    check('only fast cars', only and seen.interceptor and seen.highway and seen.super and seen.fast and not seen.van)
    check('no fast car there: none is sent', Fleet.nearest(4, {role = 'chaser'}, {van = 2, heavy = 1, armored = 1}) == nil)
    local n = {}; for i = 1, 4000 do local k = support.pick(Heat.PLAN[6], math.random); n[k] = (n[k] or 0) + 1 end
    check('as often as the two other roadblocks together', abs(n.chaser / n.block - 1) < 0.2, string.format('%d and %d', n.chaser, n.block))
  end
  for _, radius in ipairs({3.8, 2.8}) do for _, kmh in ipairs({60, 100, 150, 200, 250}) do
    local W = world({speed = kmh / 3.6, heat = 5, radius = radius, seed = kmh, pack = {}})
    W.desk.random = function() return 0.99 end
    local ok = W.desk:chaser(); local u = W.S.units[1]
    if not ok then check(kmh .. ' km/h: placed', false) else
      local site = W.desk.sites[1]; local x0, y0 = u.x, u.y; local gone, etaAt, passed, close, atPass, gapAfter, best
      W.run(60, function() W.quiet()
        if not gone and u.solo and u.solo.job == 'intercept' then gone, etaAt = W.time, site.eta end
        local b = W.back(u)
        if gone and not passed and b > 0 then passed, atPass = W.time, u.speed end
        if passed then best = min(best or 1e9, b); gapAfter = b end
        return passed and W.time - passed > 8 end)
      check(string.format('%3d km/h, %.1f m road: starts, is passed, becomes one of the pack', kmh, 2 * radius), gone and passed and not (u.solo and u.solo.job == 'intercept'),
        gone and passed and string.format('starts %.1f s before, %.0f km/h when it is passed, %.0f m behind 8 s later, bumps %d', etaAt, atPass * 3.6, gapAfter, #W.hits))
      if passed and kmh <= 150 then check('       and is on its bumper after that', best < 25 and gapAfter < 40) end
    end
  end end
  do -- it stops in front of it, or turns off
    local W = world({speed = 25, heat = 5, seed = 3}); W.desk.random = function() return 0.99 end; assert(W.desk:chaser()); local u, site = W.S.units[1], W.desk.sites[1]
    W.run(40, function() W.quiet(); if site.away and site.away < 110 then W.sus.speed = max(0, W.sus.speed - 9 * DT) end if LOG and floor(W.time / DT) % 40 == 0 then print(W.time, W.back(u), u.text, u.solo and u.solo.job, u.wantSpeed, u.speed, W.sus.speed) end return W.sus.speed == 0 and W.back(u) > -25 end)
    check('the suspect stops in front of it: it comes', W.back(u) > -60 and not (u.solo and u.solo.job == 'post'), string.format('%.0f m away', -W.back(u)))
    W = world({speed = 25, heat = 5, seed = 4}); W.desk.random = function() return 0.99 end; assert(W.desk:chaser()); u, site = W.S.units[1], W.desk.sites[1]
    W.run(40, function() W.quiet(); if not W.offAt and site.away and site.away < 150 then W.offAt = {1, 0} end return not (u.solo and u.solo.job == 'post') and (W.after or 0) > 3 or not (u.solo and u.solo.job == 'post') and (function() W.after = (W.after or 0) + DT end)() end)
    check('the suspect turns off: it does not go on waiting', not (u.solo and (u.solo.job == 'post' or u.solo.job == 'intercept')), u.solo and u.solo.job or 'in the pack')
    W = world({speed = 25, heat = 7, seed = 5}); W.desk.random = function() return 0.1 end; assert(W.desk:chaser()); local a, b = W.desk.sites[1], W.desk.sites[2]
    local pa, pb = a and a.cars[1].solo.home, b and b.cars[1].solo.home
    check('two of them: one on each side, one behind the other', b and pa * pb < 0 and abs((b.x - a.x) * a.dx + (b.y - a.y) * a.dy) > 18)
    W = world({speed = 40, heat = 6, seed = 6, pack = {14, 26, 40}}); W.desk.random = function() return 0.99 end; assert(W.desk:chaser()); local s2 = W.desk.sites[1]; W.S.units[4].test = true
    local low = 1e9; W.run(40, function() W.quiet(); for i = 1, 3 do if (s2.eta or 99) < 4 then low = min(low, W['p' .. i].speed) end end; if (s2.eta or 99) < 4 then W.after = (W.after or 0) + DT end return (W.after or 0) > 8 end)
    check('the pack goes past it without braking much', low > 25 and W.bumps == 0, string.format('slowest %.0f of 144 km/h, %d bumps', low * 3.6, W.bumps))
  end
end

if not only or only == 'side' then
  print('-- out of a side road')
  for _, ram in ipairs({true, false}) do for _, kmh in ipairs({60, 100, 150, 200, 250}) do
    local n, launched, hits, close, warn, across, joined = 0, 0, 0, 0, 99, 0, 0
    for seed = 1, 6 do
      local W = world({speed = kmh / 3.6, heat = 6, seed = seed + kmh, lat = seed % 2 == 0 and 1.7 or -1.5})
      if W.desk:sideRoad() then
        n = n + 1; local u = W.S.units[1]; u.solo.ram = ram; local went, near, solo = nil, 1e9, u.solo
        W.run(45, function() W.quiet(); if solo.went and not went then went = W.time end
          if went and u.solo == solo then near = min(near, sqrt((u.x - W.sus.x) ^ 2 + (u.y - W.sus.y) ^ 2)) end
          if u.solo ~= solo then W.after = (W.after or 0) + DT end return (W.after or 0) > 3 or #W.hits > 0 end)
        if went then launched = launched + 1; local h = W.hits[1]
          if h then hits = hits + 1; warn = min(warn, h.time - went); across = max(across, h.across) end
          if near < 7 then close = close + 1 end end
        if W.time < 40 and u.solo ~= solo or #W.hits > 0 then joined = joined + 1 end
        if V then print(string.format('      %s %d: went %s, nearest %.1f m, hits %d%s', ram and 'ram' or 'block', kmh, tostring(went), near, #W.hits, W.hits[1] and string.format(', %.1f m ahead of its middle, %.0f km/h across', W.hits[1].along, W.hits[1].across * 3.6) or '')) end
      end
    end
    check(string.format('%s at %3d km/h: there at the same time', ram and 'into its side' or 'across its lane', kmh), n > 0 and launched == n and close >= n * 0.65 and joined == n and across < 17.5 and warn > 1,
      string.format('%d of %d within 7 m, %d touched, at most %.0f km/h across, at least %.1f s after its start', close, n, hits, across * 3.6, hits > 0 and warn or 0))
  end end
  -- the ways it can go wrong
  local function abort(name, change, speed) local W = world({speed = speed or 28, heat = 6, seed = 7}); assert(W.desk:sideRoad(), 'no side road'); local u = W.S.units[1]; local solo = u.solo; solo.ram = true
    W.run(45, function() W.quiet(); change(W, solo, u); if u.solo ~= solo then W.after = (W.after or 0) + DT end return (W.after or 0) > 4 end)
    check(name, u.solo ~= solo and #W.hits == 0 or W.sus.speed < 3 and u.solo ~= solo, string.format('%s, %d touched, after %.0f s', u.text, #W.hits, W.time)) end
  abort('brakes hard when it sees the car: that stays out of it and joins', function(W, solo) if solo.went and W.time - solo.went > 0.7 then W.sus.speed = max(6.5, W.sus.speed - 10 * DT) end end)
  abort('turns off before the junction', function(W, solo) if not W.offAt and solo.junction.at - Road.progress(solo.main, W.sus.x, W.sus.y) < 60 then W.offAt = {0.7, 0.714} end end)
  abort('stops in front of it', function(W, solo) if solo.junction.at - Road.progress(solo.main, W.sus.x, W.sus.y) < 90 then W.sus.speed = max(0, W.sus.speed - 9 * DT) end end)
  abort('puts its foot down: too late, joins behind it', function(W, solo) if solo.went then W.sus.speed = min(60, W.sus.speed + 20 * DT) end end)
  for _, gap in ipairs({6, 24}) do -- a colleague in front of the suspect: right on its nose it stays out of that, further away it goes behind it
    local W = world({speed = 30, heat = 6, seed = 7, pack = {-13}}); local mate = W.S.units[1]; assert(W.desk:sideRoad(), 'no side road'); local u; for _, c in ipairs(W.S.units) do if c.solo and c.solo.job == 'side' then u = c end end
    local solo = u.solo; solo.ram = true
    W.run(45, function() W.quiet(); local b = W.bodies[mate.id]; b.x, b.y, b.dx, b.dy, b.v = W.sus.x + W.sus.dx * gap, W.sus.y + W.sus.dy * gap, W.sus.dx, W.sus.dy, W.sus.speed; if u.solo ~= solo then W.after = (W.after or 0) + DT end return (W.after or 0) > 3 end)
    local mine = 0; for _, h in ipairs(W.hits) do if h.u == u then mine = mine + 1 end end
    if gap == 24 then check('24 m in front: it goes', solo.went ~= nil, u.text) else
    check('a colleague right in front of the suspect: it does not drive into the two', u.solo ~= solo and not solo.went and mine == 0, string.format('%s, went %s, %d touched', u.text, tostring(solo.went), mine)) end end
  for _, kind in ipairs({'plough', 'bulldog', 'van'}) do local n, near, across = 0, 0, 0
    for seed = 1, 4 do local W = world({speed = 40, heat = 10, seed = seed, stock = {kind}}); if W.desk:sideRoad() then n = n + 1; local u = W.S.units[1]; local solo, best = u.solo, 1e9; solo.ram = true; assert(u.car == kind)
      W.run(45, function() W.quiet(); if solo.went and u.solo == solo then best = min(best, sqrt((u.x - W.sus.x) ^ 2 + (u.y - W.sus.y) ^ 2)) end return u.solo ~= solo or #W.hits > 0 end); if best < 8 then near = near + 1 end; if W.hits[1] then across = max(across, W.hits[1].across) end end end
    check('heat 10, ' .. kind .. ' out of a side road', n > 0 and near >= n * 0.6 and across * 3.6 < 60, string.format('%d of %d there in time, at most %.0f km/h', near, n, across * 3.6)) end
  do local W = world({speed = 35, heat = 6, seed = 9, pack = {15, 30}}); local n = 0; W.desk.sideIn = 5
    W.run(100, function() W.S.heat.points = Heat.LEVELS[6] + 1; W.S.heat.level = 6; W.desk.supportIn = 1e9; W.team.fled = true; n = 0; for _, s in ipairs(W.said) do if s[3] == 'side_go' then n = n + 1 end end end)
    check('they keep coming, with a pause in between', n >= 1 and n <= 4, n .. ' in 100 s at heat 6') end
end
if not only or only == 'sidepack' then -- the attack out of a side road with the pack around the suspect, which loses most of its speed in the hit
  print('-- out of a side road, with the others around')
  local packs = {{8, 16, 30}, {-20, 9, 18}, {-60, 8, 20}, {-110, -30, 12}, {-2, 12, 24}, {-150, -80, 9}, {25, 40, 60}, {7, 7.5, 14}}
  local n, went, struck, bumps, hard, worst = 0, 0, 0, 0, 0, 0
  for k, pack in ipairs(packs) do for _, v in ipairs({28, 42, 55}) do for seed = 1, 2 do
    local W = world({speed = v, heat = 6, seed = seed + k * 7, pack = pack})
    if W.desk:sideRoad() then
      n = n + 1; local u; for _, c in ipairs(W.S.units) do if c.solo and c.solo.job == 'side' then u = c end end
      local solo, since, lastV, go, hit = u.solo, 0, {}, false, false
      W.run(45, function() W.quiet(); if solo.went then go = true end
        for _, h in ipairs(W.hits) do if h.u == u and not hit then hit = true; W.sus.speed = W.sus.speed * 0.4 end end
        if go or u.solo ~= solo then since = since + DT end
        if go then for _, a in ipairs(W.S.units) do local b = W.bodies[a.id]; if b then local now = b.v; local lost = (lastV[a.id] or now) - now; lastV[a.id] = now
          if lost * 3.6 > 12 and (a.hitFor or 9) < 0.1 then bumps = bumps + 1; worst = max(worst, lost * 3.6); if lost * 3.6 > 30 then hard = hard + 1 end end end end end
        return since > (go and 9 or 1) end)
      if go then went = went + 1 end; if hit then struck = struck + 1 end
      if V then print(string.format('      pack %d at %d m/s: went %s, hit %s, bumps so far %d', k, v, tostring(go), tostring(hit), bumps)) end
    end end end end
  check('they come, hit the suspect and not each other', went > n * 0.4 and hard <= went * 0.12, string.format('%d chances, %d went, %d hit it, police cars into each other: %d (%d hard, worst lost %.0f km/h)', n, went, struck, bumps, hard, worst))
end
if not only or only == 'shut' then -- the road straight on is closed behind a junction, from edge to edge
  print('-- a closed road behind a junction')
  local SIDE = 11 * 30
  for _, what in ipairs({'turns off', 'stops in front of it'}) do for _, kmh in ipairs({80, 130, 200}) do
    local n, touched, bumps, joined, cars, longest, closest_, warned, far = 0, 0, 0, 0, 0, 0, 1e9, 1e9, 0
    for seed = 1, 6 do
      local W = world({speed = kmh / 3.6, heat = 7, seed = seed + kmh, pack = {14, 30, 60}, radius = seed % 2 == 0 and 3.8 or 5.5})
      if W.desk:closedRoad() then
        n = n + 1
        local site, start = W.desk.sites[#W.desk.sites], W.bumps
        cars = max(cars, #site.cars); warned = min(warned, sqrt((site.x - W.sus.x) ^ 2 + (site.y - W.sus.y) ^ 2) / W.sus.speed)
        local J, best = nil, 1e9 -- the junction in front of it
        for i = 5, 400, 11 do local p = pos['m' .. i]; if p.y < site.y and site.y - p.y < best then J, best = i, site.y - p.y end end
        local side, after = J % 2 == 0 and 1 or -1, 0
        W.run(40, function() W.quiet()
          local go = sqrt((pos['m' .. J].x - W.sus.x) ^ 2 + (pos['m' .. J].y - W.sus.y) ^ 2)
          if what == 'turns off' then
            W.sus.speed = W.offAt and min(kmh / 3.6, W.sus.speed + 5 * DT) or min(W.sus.speed, sqrt(13 * 13 + 2 * 8 * max(0, go - 4)))
            if not W.offAt and pos['m' .. J].y - W.sus.y < 1 then W.offAt = {side * 0.9943, -0.1065} end
          else W.sus.speed = min(W.sus.speed, sqrt(2 * 8 * max(0, pos['m' .. J].y - 5 - W.sus.y))); if W.sus.speed < 0.5 then W.sus.speed = 0 end end
          for _, u in ipairs(site.cars) do closest_ = min(closest_, sqrt((u.x - W.sus.x) ^ 2 + (u.y - W.sus.y) ^ 2)) end
          local all = true
          for _, u in ipairs(site.cars) do if u.solo and u.solo.site == site then all = false end end
          if all or site.done then after = after + DT end
          if site.turned or site.stopped then W.since = (W.since or 0) + DT; if not all then longest = max(longest, W.since) end end
          if what == 'turns off' and W.offAt and after == 0 and site.turned then W.known = true end
          return after > 5 or W.offAt and abs(W.sus.x - pos['m' .. J].x) > 155 end)
        for _, h in ipairs(W.hits) do for _, u in ipairs(site.cars) do if h.u == u and what == 'turns off' and h.time < 1e9 and not (site.turned) then touched = touched + 1 end end end
        bumps = bumps + W.bumps - start; if site.turned or site.stopped then joined = joined + 1 end
        if V then print(string.format('      %s %d: %d cars, turned %s passed %s stopped %s, bumps %d, hits %d, longest %.1f', what, kmh, #site.cars, tostring(site.turned), tostring(site.passed), tostring(site.stopped), W.bumps - start, #W.hits, longest)) end
      end
    end
    check(string.format('it %s at %3d km/h', what, kmh), n > 2 and touched == 0 and joined == n and bumps <= n and longest < 14 and cars >= 2 and warned > 5,
      string.format('%d times, up to %d cars, %.0f s before it, they are in the chase after %.0f s, nearest %.0f m, %d bumps', n, cars, warned, longest, closest_, bumps))
  end end
  local W = world({speed = 30, heat = 7, seed = 3, pack = {14}}); W.S.racing = true; check('never in a race', not W.desk:closedRoad() and #W.desk.sites == 0)
end
print(failed == 0 and 'ALL OK' or failed .. ' FAILED'); if failed > 0 and os.exit then os.exit(1) end
