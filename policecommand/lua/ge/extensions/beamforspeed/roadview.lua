-- Shows in the world what the mod knows and wants: the roads as the traffic sees them, junctions, how big it takes every car to be, the way
-- each of them is going to drive, and why it brakes. For finding out why somebody drives strangely. It only looks and never changes anything,
-- and while it is off it costs nothing. It also works while the game is paused and with the free camera: what counts is where the camera is.
-- main.lua calls M.update once per frame. Key: beamforspeed_roadView (Shift+K).

local roads = require('/lua/ge/extensions/beamforspeed/lib/trafficroads')
local windowStyle = require('/lua/ge/extensions/policecommand/lib/windowStyle')
if jit then jit.off(true, true) end -- as in trafficmind.lua
local M = {}

local im = ui_imgui
local C = windowStyle.C
local sqrt, abs, min, max, floor, format = math.sqrt, math.abs, math.min, math.max, math.floor, string.format
local function clamp(v, lo, hi) return v < lo and lo or (v > hi and hi or v) end

local CARS, WORDS, NODES = 160, 110, 70 -- m from the camera: cars with their way, words above cars, words at the nodes of the roads
local AIR = 0.35                        -- m to each side a driver wants free in front of him: leader() in trafficmind.lua
local HARD = 2.2                        -- m/s2: from here on it goes into the list
local OWN = 3.2                         -- m/s2 a real car loses although nobody told it to
local KEEP, LISTED = 45, 9              -- s a mark stays on the road, and how many the window lists

local open = im.BoolPtr(false)
local show = {}
local SWITCHES = {
  {'roads', 'Roads and lanes', true}, {'nodes', 'Coordinates, width and limit of the roads', true}, {'junctions', 'Junctions: who is in, who waits', true},
  {'unused', 'Roads the traffic does not use, and why', false}, {'cars', 'Size of the cars', true}, {'ways', 'Where they are going to drive', true},
  {'words', 'What they do and why', true}, {'police', 'Police: where they steer', true}, {'racer', 'Racer: his line and the gaps he measures', true},
  {'marks', 'Marks where somebody braked hard', true},
}
for _, s in ipairs(SWITCHES) do show[s[1]] = im.BoolPtr(s[3]) end
local reach = im.IntPtr(150)            -- m of road around the camera

local mind, net, S
local eye, look = vec3(), vec3(0, 1, 0)
local lines = setmetatable({}, {__mode = 'k'}) -- of a piece of road: places on the ground along it, looked up once
local budget = 0                        -- so many of them may be looked up in this frame
local pieces, seenNodes, seenPlaces = {}, {}, {}
local unused, unusedOf
local marks, listed, watch = {}, {}, {}
local clock, picked, kept = 0, nil, nil
local faults = {}

---------------------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------------------

local colors, backs = {}, nil
local function paint(c, a)
  a = a or 1
  local list = colors[c]
  if not list then list = {} colors[c] = list end
  local q = list[a]
  if not q then q = ColorF(c[1], c[2], c[3], a) list[a] = q end
  return q
end
local function line(a, b, wide, c, alpha) debugDrawer:drawLineInstance(a, b, wide, paint(c, alpha)) end
local function write(at, text, c)
  backs = backs or ColorI(11, 13, 16, 205)
  debugDrawer:drawTextAdvanced(at, String(' ' .. text .. ' '), paint(c or C.ink), true, false, backs)
end
local function ground(x, y, z) -- the road there. Never the roof of a car or a bridge above
  local h = be:getSurfaceHeightBelow(vec3(x, y, z + 1.2))
  return h > z - 2.5 and h < z + 1 and h or z
end
local function arrow(x, y, z, dx, dy, long, c, alpha)
  local tip = vec3(x + dx * long, y + dy * long, z)
  local bx, by, w = x + dx * long * 0.35, y + dy * long * 0.35, long * 0.3
  line(vec3(x, y, z), tip, 3, c, alpha)
  line(vec3(bx + dy * w, by - dx * w, z), tip, 3, c, alpha)
  line(vec3(bx - dy * w, by + dx * w, z), tip, 3, c, alpha)
end
local function box(x, y, z, dx, dy, long, wide, c, alpha)
  local l, w = long / 2, wide / 2
  local a, b = vec3(x + dx * l + dy * w, y + dy * l - dx * w, z), vec3(x + dx * l - dy * w, y + dy * l + dx * w, z)
  local d, e = vec3(x - dx * l - dy * w, y - dy * l + dx * w, z), vec3(x - dx * l + dy * w, y - dy * l - dx * w, z)
  line(a, b, 5, c, alpha) line(b, d, 3, c, alpha) line(d, e, 3, c, alpha) line(e, a, 3, c, alpha)
end
local function far2(x, y) return (x - eye.x) ^ 2 + (y - eye.y) ^ 2 end
local function km(v) return floor((v or 0) * 3.6 + 0.5) end

---------------------------------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------------------------------

-- what decides how fast he goes (d.by, see Mind:think), in words
local BY = {
  limit = 'free, up to his speed', ahead = 'car ahead', light = 'red light', bend = 'bend', turn = 'turn', ['slower road'] = 'slower road ahead', ['road ends'] = 'the road ends',
  shaken = 'careful after a crash', smoke = 'smoke', oil = 'oil', beside = 'wants back in lane, somebody is beside', narrow = 'squeezes past somebody', ['goes first'] = 'slowly, to end a jam',
  turner = 'somebody turns round', ['lets others past'] = 'lets others past a wreck', arrives = 'arrives where he wants to go', ['falls back'] = 'falls back, two side by side',
  behind = 'junction: the one ahead goes first', police = 'junction: police coming', player = 'junction: you are coming', looks = 'junction: something stands there',
  ['no way round'] = 'junction: no way round it', inside = 'junction: somebody is in it', ['no room'] = 'junction: no room behind it', first = 'junction: another one was first',
  aside = 'makes room for a fast car', pull = 'makes room for the police', stop = 'stopped for a crash', wreck = 'broken down', block = 'gets in your way', guard = 'gets in the way of the police',
  wait = 'waits', park = 'parked',
}
local function why(d)
  if d.backing then return 'reverses' end
  if d.turnWay or d.swing then return 'turns round' end
  if d.by == 'limit' and d.v0 and d.v > d.v0 + 1.5 then return 'too fast for this road' end
  return BY[d.by] or BY[d.mode] or tostring(d.by or d.mode)
end

-- why he is not simply in the middle of his lane
local function sideways(d)
  if d.turnWay or d.swing or d.backing then return end
  local a = d.arc
  if a and a.on then return a.px and 'round something in the junction' or nil end
  if d.round then return d.passing and 'overtakes' or 'goes round something' end
  if d.mode == 'aside' or d.mode == 'pull' or d.mode == 'stop' then return d.side and 'over to the side' or nil end
  if d.side then return d.goal and 'stops at the side' or 'over to the side' end
  if d.drunk then return 'drunk' end
  if d.hug then return 'keeps right, somebody comes on his side' end
  if d.beside then return 'cannot get back into his lane' end
end

local function nameOf(o)
  if not o then return '' end
  if o.key or o.n then return '#' .. tostring(o.key or o.n) end
  return o.kind == 'me' and 'you' or o.kind == 'cop' and 'police' or o.race and 'racer' or 'car ' .. tostring(o.id or '')
end

local function shade(d) -- by the pedals: red brakes hard, yellow slows down, green speeds up, blue stands
  if d.mode == 'wreck' then return C.soft end
  if (d.v or 0) < 0.4 and (d.a or 0) < 0.3 then return C.ice end
  local a = d.a or 0
  return a < -HARD and C.danger or a < -0.5 and C.caution or a > 0.4 and C.good or C.ink
end

---------------------------------------------------------------------------------------------------
-- Roads
---------------------------------------------------------------------------------------------------

local function alongRoad(e) -- places on the ground every 12 m or so, in a bend every 6: x and y come from the piece, the height is measured
  local q = lines[e]
  if q then return q end
  if budget <= 0 then return end
  budget = budget - 1
  local n = max(1, floor(e.len / (e.ma and abs(e.ma) + abs(e.mb) > 0.06 and 6 or 12) + 0.5))
  q = {n = n}
  for i = 0, n do
    local s = e.len * i / n
    local x, y, z = roads.point(e, s, 0)
    q[i] = {s = s, half = roads.half(e, s), z = ground(x, y, z) + 0.12}
  end
  lines[e] = q
  return q
end
local function along(e, q, i, lat)
  local p = q[i]
  local x, y = roads.point(e, p.s, lat)
  return vec3(x, y, p.z)
end

local function drawPiece(e)
  local q = alongRoad(e)
  if not q then return end
  local first = not e.back or tostring(e.a.id) < tostring(e.b.id) -- the edges belong to both directions: once
  local shut = e.trap
  for i = 1, q.n do
    if first then
      line(along(e, q, i - 1, -q[i - 1].half), along(e, q, i, -q[i].half), 4, C.ice, 0.75)
      line(along(e, q, i - 1, q[i - 1].half), along(e, q, i, q[i].half), 4, C.ice, 0.75)
      if e.two then line(along(e, q, i - 1, 0), along(e, q, i, 0), 2, C.caution, 0.6) end
    end
    for k = 1, #e.lanes do
      line(along(e, q, i - 1, roads.lane(e, q[i - 1].s, k)), along(e, q, i, roads.lane(e, q[i].s, k)), 1.5, shut and C.danger or C.ink, 0.45)
    end
  end
  if e.len > 6 then
    for k = 1, #e.lanes do
      local x, y = roads.point(e, e.len * 0.5, roads.lane(e, e.len * 0.5, k))
      local dx, dy = roads.dir(e, e.len * 0.5)
      arrow(x, y, q[floor(q.n / 2)].z + 0.05, dx, dy, 2.2, shut and C.danger or C.ink, 0.8)
    end
  end
end

local function drawRoads()
  local far = reach[0]
  local n = net:near(eye.x, eye.y, far, pieces)
  table.clear(seenNodes) table.clear(seenPlaces)
  for i = 1, n do
    local e = pieces[i]
    local s = clamp(roads.project(e, eye.x, eye.y), 0, e.len)
    local x, y, z = roads.point(e, s, 0)
    if far2(x, y) < far * far then
      if show.roads[0] then drawPiece(e) end
      if show.nodes[0] and e.len > 25 and (not e.back or tostring(e.a.id) < tostring(e.b.id)) then
        local mx, my, mz = roads.point(e, e.len / 2, 0)
        if far2(mx, my) < NODES * NODES then
          write(vec3(mx, my, mz + 0.8), format('%.0f m long, %.1f m wide, %d km/h, %s', e.len, roads.half(e, e.len / 2) * 2, km(e.limit), e.two and #e.lanes .. '+' .. #e.back.lanes .. ' lanes' or #e.lanes .. ' lanes one-way'), C.soft)
        end
      end
      for k = 1, 2 do
        local node = k == 1 and e.a or e.b
        if not seenNodes[node] then
          seenNodes[node] = true
          if show.nodes[0] and far2(node.x, node.y) < NODES * NODES then
            debugDrawer:drawSphere(vec3(node.x, node.y, node.z + 0.3), 0.22, paint(node.junction and C.accent or C.ice, 0.9))
            write(vec3(node.x, node.y, node.z + 1.2), format('%s   x %.0f  y %.0f  z %.0f   %.1f m wide', tostring(node.id), node.x, node.y, node.z, node.r * 2), node.junction and C.accent or C.ice)
          end
        end
        if node.place then seenPlaces[node.place] = true end
      end
      if show.junctions[0] and e.setback and e.b.place then -- where they stop: further back than the road is drawn, because others turn across there
        local at = max(0, e.len - e.setback)
        local ax, ay, az = roads.point(e, at, e.two and 0 or -roads.half(e, at))
        local bx, by, bz = roads.point(e, at, (e.two and net.side or 1) * roads.half(e, at))
        line(vec3(ax, ay, ground(ax, ay, az) + 0.15), vec3(bx, by, ground(bx, by, bz) + 0.15), 6, C.accent, 0.9)
      end
    end
  end
  if not show.junctions[0] then return end
  for place in pairs(seenPlaces) do
    local inside, asks, big, z = 0, 0, 0, place.nodes[1].z
    for _, node in ipairs(place.nodes) do big = max(big, sqrt((node.x - place.x) ^ 2 + (node.y - place.y) ^ 2) + max(3, node.r)) end
    for o in pairs(place.inside) do
      inside = inside + 1
      if o.x then line(vec3(place.x, place.y, z + 2), vec3(o.x, o.y, o.z + 1), 2, C.good, 0.8) end
    end
    for o in pairs(place.asks or {}) do
      asks = asks + 1
      if o.x then line(vec3(place.x, place.y, z + 2), vec3(o.x, o.y, o.z + 1), 2, C.caution, 0.6) end
    end
    local c = inside > 0 and C.good or C.accent
    local last
    for i = 0, 20 do
      local w = i / 20 * 2 * math.pi
      local p = vec3(place.x + math.cos(w) * big, place.y + math.sin(w) * big, z + 0.35)
      if last then line(last, p, 3, c, 0.8) end
      last = p
    end
    if inside + asks > 0 and far2(place.x, place.y) < WORDS * WORDS then write(vec3(place.x, place.y, z + 2.2), format('Junction: %d in it, %d on the way', inside, asks), c) end
  end
end

-- Roads of the map that are not in the net of the traffic. Looked up once per map
local function findUnused()
  local g = map.getGraphpath()
  unused, unusedOf = {}, net
  if not g or not g.graph then return end
  local used = {}
  for _, e in ipairs(net.edges) do used[tostring(e.a.id) .. '|' .. tostring(e.b.id)] = true end
  for a, links in pairs(g.graph) do
    for b, data in pairs(links) do
      local p, q, na, nb = g.positions[a], g.positions[b], tostring(a), tostring(b)
      if p and q and na < nb and not used[na .. '|' .. nb] and not used[nb .. '|' .. na] then
        local wide = min(g.radius[a] or 3, g.radius[b] or 3) * 2
        unused[#unused + 1] = {x = (p.x + q.x) / 2, y = (p.y + q.y) / 2, a = vec3(p.x, p.y, p.z + 0.4), b = vec3(q.x, q.y, q.z + 0.4),
          text = data.type == 'private' and 'private' or (data.drivability or 1) < 0.55 and format('rough track (%.2f)', data.drivability) or wide < 3.8 and format('too narrow, %.1f m', wide) or 'leads nowhere'}
      end
    end
  end
end
local function drawUnused()
  if unusedOf ~= net then findUnused() end
  local far = reach[0] ^ 2
  for i = 1, #unused do
    local u = unused[i]
    local d = far2(u.x, u.y)
    if d < far then
      line(u.a, u.b, 4, C.soft, 0.6)
      if d < WORDS * WORDS then write(vec3(u.x, u.y, (u.a.z + u.b.z) / 2 + 0.8), 'Not used: ' .. u.text, C.soft) end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Cars
---------------------------------------------------------------------------------------------------

local function drawWay(d, c, chosen)
  if d.swing or d.turnWay or d.backing or d.mode == 'wreck' or d.mode == 'park' then return end
  local far = clamp(d.v * d.v / 4 + 14, 14, chosen and 110 or 60) -- as far as he looks for junctions
  local n = floor(far / 3)
  local half = d.width / 2 + AIR
  local lx, ly, lz, lhx, lhy
  for i = 0, n do
    local x, y, z, hx, hy
    if i == 0 then x, y, z, hx, hy = d.x, d.y, d.z, d.hx, d.hy else x, y, z, hx, hy = mind:ahead(d, i * 3) end
    if not x then break end
    z = (chosen and ground(x, y, z) or z) + 0.3
    if lx then
      line(vec3(lx, ly, lz), vec3(x, y, z), chosen and 6 or 4, c, 0.95)
      line(vec3(lx + lhy * half, ly - lhx * half, lz), vec3(x + hy * half, y - hx * half, z), 1.5, c, 0.6)
      line(vec3(lx - lhy * half, ly + lhx * half, lz), vec3(x - hy * half, y + hx * half, z), 1.5, c, 0.6)
    end
    lx, ly, lz, lhx, lhy = x, y, z, hx, hy
  end
  if d.stop and d.stop < far then -- the line he has to stop at
    local x, y, z, hx, hy = mind:ahead(d, d.stop + d.length / 2)
    if x then line(vec3(x + hy * half, y - hx * half, z + 0.35), vec3(x - hy * half, y + hx * half, z + 0.35), 9, C.danger, 0.95) end
  end
  local b = d.body
  if d.real and b and b.aimX and (b.aimV or 0) > 0.3 then -- a real car: the place its driver is told to steer for
    local p = vec3(b.aimX, b.aimY, b.aimZ + 0.5)
    debugDrawer:drawSphere(p, 0.28, paint(C.accent, 0.9))
    line(vec3(d.x, d.y, d.z + 0.5), p, 1.5, C.accent, 0.7)
  end
end

local function drawDrivers()
  local D = mind.drivers
  for i = 1, #D do
    local d = D[i]
    local dist = d.x and not d.unseen and far2(d.x, d.y) or 1e12
    if dist < CARS * CARS then
      local c, chosen = shade(d), d == picked
      if show.cars[0] then box(d.x, d.y, d.z + 0.25, d.hx, d.hy, d.wreckLong or d.length, d.wreckWide or d.width, chosen and C.accent or c, d.real and 1 or 0.6) end
      if show.ways[0] then
        drawWay(d, c, chosen)
        local w = d.whom
        if w and w.x and w ~= d and (d.by == 'ahead' or d.stop) and (d.a or 0) < 0.3 then line(vec3(d.x, d.y, d.z + 1), vec3(w.x, w.y, w.z + 1), 2, C.danger, 0.7) end
      end
      if show.words[0] and dist < WORDS * WORDS then
        local text = format('%s  %d', nameOf(d), km(d.v))
        if d.mode ~= 'park' and d.v0 and abs(d.v0 - d.v) > 1 then text = format('%s > %d', text, km(max(0, d.v0))) end
        text = format('%s km/h  %s', text, why(d))
        if d.by ~= 'limit' and d.whom and d.whom ~= d and (d.by == 'ahead' or d.stop) then text = text .. ' ' .. nameOf(d.whom) end
        local aside = sideways(d)
        write(vec3(d.x, d.y, d.z + 2.1), text .. (aside and ', ' .. aside or ''), c)
        if show.cars[0] and dist < 45 * 45 then write(vec3(d.x, d.y, d.z + 1.55), format('%.2f x %.1f m, %s', d.width, d.length, d.real and 'real car' or 'copy'), C.soft) end
      end
    end
  end
end

local function drawThings() -- you, the police, parked cars: everything they have to keep clear of
  for i = 1, #S.things do
    local t = S.things[i]
    if t.x and far2(t.x, t.y) < CARS * CARS then
      local c = t.kind == 'me' and C.accent or t.kind == 'cop' and C.ice or C.soft
      box(t.x, t.y, t.z + 0.3, t.dx, t.dy, t.long, t.wide, c, 1)
      if show.words[0] and far2(t.x, t.y) < 60 * 60 then
        local where = t.e and format(', %.1f m %s of the middle', abs(t.lat or 0), (t.lat or 0) > 0 and 'right' or 'left') or ', on no road'
        write(vec3(t.x, t.y, t.z + (t.kind == 'me' and 1.9 or 1.5)), format('%s  %.2f x %.1f m%s%s', nameOf(t), t.wide, t.long, where, t.standsAt and format(', stands %.0f s', mind.time - t.standsAt) or ''), c)
      end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- Police and the racer
---------------------------------------------------------------------------------------------------

local function drawPolice()
  local p = policecommand_boxTest
  if not p or not p.getUnits then return end
  for _, u in ipairs(p.getUnits()) do
    if u.x and not u.gone and far2(u.x, u.y) < 250 * 250 then
      box(u.x, u.y, u.z + 0.3, u.dx or 0, u.dy or 1, u.length or 4.8, u.width or 2, C.ice, 1)
      if not u.out and u.aimX and (u.wantSpeed or 0) > 0.5 then
        local aim = vec3(u.aimX, u.aimY, ground(u.aimX, u.aimY, u.aimZ or u.z) + 0.5)
        line(vec3(u.x, u.y, u.z + 0.5), aim, 3, C.ice, 0.9)
        debugDrawer:drawSphere(aim, 0.35, paint(C.ice, 0.9))
      end
      write(vec3(u.x, u.y, u.z + 2.2), format('%s  %d > %d km/h  %s%s', tostring(u.name), km(u.speed), km(max(0, u.wantSpeed or 0)), tostring(u.label or u.text or ''), u.limit and not u.out and ', limited by ' .. tostring(u.limit) or ''), C.ice)
    end
  end
end

local RACER = {free = 'flat out', bend = 'bend', crest = 'crest', town = 'fast enough for this road', slide = 'catches a slide', verge = 'wheels off the road', traffic = 'traffic', junction = 'cars crossing', line = 'bend of his own line',
  told = 'told to', ['backing up'] = 'backs up'}
local function drawRacer()
  local races = package.loaded['/lua/ge/extensions/beamforspeed/races']
  local r = races and races.info and races.info()
  local p, h, way = r and r.pilot, r and r.his, r and r.way
  if not p or not h or not h.x or not way or not way.at then return end
  local cmd, plan, mine = p.cmd or {}, p.plan or {}, p.mine or {}
  local z = (h.z or eye.z) + 0.4
  local wide = mine.width or h.width or 1.8
  if far2(h.x, h.y) > 400 * 400 then return end
  box(h.x, h.y, z, h.dx, h.dy, h.length or 4.6, wide, C.accent, 1)
  if p.s then -- his whole line: the best way through the road, and how far beside it he goes for others
    local last
    local plans = require('/lua/ge/extensions/beamforspeed/lib/racePlan')
    for i = 0, 40 do
      local s = p.s + i * 5
      if s > way.length then break end
      local off = (plan.n or 0) > 0 and plans.offAt(plan, s) or p.shift or 0
      local x, y, qz = way:at(s, way:raceAt(s) + off)
      local at = vec3(x, y, ground(x, y, qz) + 0.35)
      if last then line(last, at, 5, C.accent, 0.9) end
      last = at
    end
    -- the gaps: from car to car or to the edge of what he may use, across the road
    for k = 1, (plan.n or 0) > 0 and plan.A and 12 or 0 do
      local a, b, s = plan.A[k], plan.B[k], plan.S[k]
      if a and b and s and s < way.length and (a > -50 or b < 50) then
        local base, half = way:raceAt(s), way:halfAt(s)
        local lo, hi = a > -50 and base + a - 0.1 - wide / 2 or -half, b < 50 and base + b + 0.1 + wide / 2 or half
        local x1, y1, z1 = way:at(s, lo)
        local x2, y2, z2 = way:at(s, hi)
        local c = hi - lo > wide + 0.6 and C.good or hi - lo > wide + 0.1 and C.caution or C.danger
        line(vec3(x1, y1, ground(x1, y1, z1) + 0.5), vec3(x2, y2, ground(x2, y2, z2) + 0.5), 5, c, 1)
        if k % 2 == 1 then write(vec3((x1 + x2) / 2, (y1 + y2) / 2, z1 + 1), format('%.1f m free, he is %.1f', max(0, hi - lo), wide), c) end
      end
    end
  end
  if cmd.x then debugDrawer:drawSphere(vec3(cmd.x, cmd.y, z + 0.2), 0.35, paint(C.danger, 0.9)) end
  local by = p.why == 'traffic' and plan.by and plan.by.who
  if by and by.x then line(vec3(h.x, h.y, z + 0.6), vec3(by.x, by.y, (by.z or z) + 1), 3, C.danger, 0.9) end
  write(vec3(h.x, h.y, z + 2), format('Racer  %d > %d km/h  %s%s', km(h.speed), km(cmd.speed), RACER[p.why] or tostring(p.why), by and ' ' .. nameOf(by) or ''), C.accent)
end

---------------------------------------------------------------------------------------------------
-- Who braked where
---------------------------------------------------------------------------------------------------

local function mark(d, text, v)
  local m = {time = clock, x = d.x, y = d.y, z = d.z, text = format('%s braked from %d km/h: %s', nameOf(d), km(v), text)}
  marks[#marks + 1] = m
  table.insert(listed, 1, m)
  listed[LISTED + 1] = nil
  if #marks > 60 then table.remove(marks, 1) end
  log('I', 'beamforspeed', format('Road view: %s, at x %.1f y %.1f z %.1f, road %s to %s, %.1f m right of the middle', m.text, d.x, d.y, d.z, tostring(d.e.a.id), tostring(d.e.b.id), d.lat or 0))
end

-- Everybody nearby: a new hard braking goes into the list. Real cars also when nobody asked for it: then they were hit, or it is the car: a gear change, a hill, the engine
local function lookForBrakes(dt)
  local D, me = mind.drivers, S.me
  if not me then return end
  for i = 1, #D do
    local d = D[i]
    if d.x and not d.unseen and (d.x - me.x) ^ 2 + (d.y - me.y) ^ 2 < CARS * CARS then
      local w = watch[d]
      if not w then w = {v = d.v, slow = 0, quiet = 0} watch[d] = w end
      if w.real ~= d.real then w.real, w.v, w.since = d.real, d.v, 0 end -- a copy has just become a car or the other way round: its speed jumps
      w.seen, w.since = clock, (w.since or 0) + dt
      local lost = (w.v - d.v) / max(dt, 0.001)
      w.v = d.v
      w.slow = w.slow + (lost - w.slow) * min(1, dt * 5)
      w.quiet = max(0, w.quiet - dt)
      local a = d.a or 0
      if a < -1 then w.told = clock end -- the car answers later
      local o = d.real and d.body and map.objects[d.body.id]
      local damage = o and o.damage or 0
      if w.damage and damage > w.damage + 1 then w.hit = clock end
      w.damage = damage
      if w.quiet == 0 and d.v > 2.5 and w.since > 1.5 then
        if a < -HARD then
          mark(d, why(d) .. ((d.by == 'ahead' or d.stop) and d.whom and d.whom ~= d and ' ' .. nameOf(d.whom) .. (d.room and format(', %.0f m', d.room) or '') or ''), d.v)
          w.quiet = 4
        elseif d.real and w.slow > OWN and clock - (w.told or -9) > 1 then
          mark(d, 'NOT TOLD TO: ' .. (clock - (w.hit or -9) < 1.5 and 'was hit' or w.since < 4 and 'has just become a real car' or format('the car itself (gear, hill, grip), asked for %.1f m/s2', a)), d.v)
          w.quiet = 4
        end
      end
    end
  end
  for d, w in pairs(watch) do if clock - w.seen > 3 then watch[d] = nil end end
end

local function drawMarks()
  for i = #marks, 1, -1 do
    local m = marks[i]
    if clock - m.time > KEEP then table.remove(marks, i)
    elseif far2(m.x, m.y) < CARS * CARS then
      line(vec3(m.x, m.y, m.z), vec3(m.x, m.y, m.z + 3.4), 4, C.danger, 0.8)
      if far2(m.x, m.y) < WORDS * WORDS then write(vec3(m.x, m.y, m.z + 3.5), format('%s (%.0f s ago)', m.text, clock - m.time), C.danger) end
    end
  end
end

---------------------------------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------------------------------

local function pick() -- the one in the middle of the picture, or the one that is kept
  if kept then
    if kept.x and not kept.gone and not kept.unseen then picked = kept return end
    kept = nil
  end
  local best, score
  for _, d in ipairs(mind.drivers) do
    if d.x and not d.unseen then
      local rx, ry, rz = d.x - eye.x, d.y - eye.y, d.z + 0.8 - eye.z
      local far = sqrt(rx * rx + ry * ry + rz * rz)
      if far < 250 and far > 1 then
        local c = (rx * look.x + ry * look.y + rz * look.z) / far
        if c > 0.96 then
          local s = (1 - c) * 400 + far * 0.03
          if not score or s < score then best, score = d, s end
        end
      end
    end
  end
  picked = best
end

local function text(words, c)
  im.PushStyleColor2(im.Col_Text, im.ImVec4((c or C.ink)[1], (c or C.ink)[2], (c or C.ink)[3], 1))
  im.TextWrapped(words)
  im.PopStyleColor(1)
end

local function details(d)
  text(format('%s  %s, %s, %s', nameOf(d), d.role ~= 'civil' and tostring(d.role) or tostring(d.kind), d.real and 'real car' or 'copy without physics', d.model and tostring(type(d.model) == 'table' and (d.model.name or d.model.model or '') or d.model) or ''), C.accent)
  text(format('Does: %s%s', why(d), sideways(d) and '. ' .. sideways(d) or ''))
  local w = d.whom
  if w and w ~= d then text(format('Because of: %s%s', nameOf(w), d.room and format(', %.1f m ahead', d.room) or ''), C.soft) end
  text(format('Speed %d km/h, wants at most %d, limit here %d. %s %.1f m/s2', km(d.v), km(d.v0), km(d.e.limit), (d.a or 0) < 0 and 'Brakes' or 'Gas', abs(d.a or 0)))
  if d.stop then text(format('Has to stop in %.1f m', d.stop)) end
  if d.real and d.body and d.body.aimV then text(format('The car itself is told to drive %d km/h', km(d.body.aimV)), C.soft) end
  text(format('Is %.2f m wide, %.1f m long. Looks for things in a strip of %.2f m', d.width, d.length, d.width + AIR * 2), C.soft)
  text(format('Position x %.1f  y %.1f  z %.1f', d.x, d.y, d.z), C.soft)
  text(format('On the road %s to %s, %.0f of %.0f m, lane %d of %d', tostring(d.e.a.id), tostring(d.e.b.id), d.s, d.e.len, d.lane or 1, #d.e.lanes), C.soft)
  text(format('%.2f m right of the middle, wants %.2f, lane is at %.2f%s', (d.lat or 0) + (d.offLat or 0), d.latWant or 0, roads.lane(d.e, d.s, d.lane or 1), abs(d.offLat or 0) > 0.4 and format('. OFF HIS LINE by %.2f m', d.offLat) or ''), abs(d.offLat or 0) > 0.4 and C.caution or C.soft)
  local f = d.plan and d.plan[1]
  if f then
    local k = roads.corner(d.e, f)
    text(format('Next: %s to %s, %d km/h%s', tostring(f.a.id), tostring(f.b.id), km(f.limit), k.speed < 60 and format(', the bend there allows %d', km(k.speed)) or ''), C.soft)
  end
  if d.no then text('Does not go round it: ' .. tostring(d.no), C.caution) end
end

local boxColor
local function drawWindow()
  im.SetNextWindowSize(im.ImVec2(460, 960), im.Cond_FirstUseEver)
  windowStyle.push()
  boxColor = boxColor or im.ImVec4(C.top[1], C.top[2], C.top[3], 1) -- a switch that is off, and a button, have to be seen here
  im.PushStyleColor2(im.Col_FrameBg, boxColor) im.PushStyleColor2(im.Col_Button, boxColor)
  if im.Begin('Road view: what the AI thinks', open) then
    if not mind then text('Nothing to show yet. Start Beam for Speed with traffic first.', C.soft)
    else
      for _, s in ipairs(SWITCHES) do im.Checkbox(s[2], show[s[1]]) end
      im.SliderInt('m of road', reach, 50, 400)
      im.Separator()
      text('Way of a car: green speeds up, white steady, yellow slows down, red brakes, blue stands. Orange ball: where a real car steers.', C.soft)
      text('Pause the game and use the free camera to look around.', C.soft)
      im.Separator()
      if picked and picked.x then
        details(picked)
        if im.Button(kept and 'Let this car go' or 'Keep this car') then kept = not kept and picked or nil end
      else text('Point the camera at a car to read everything about it.', C.soft) end
      im.Separator()
      local me = S.me
      if me and me.x then
        text(format('You: x %.1f  y %.1f  z %.1f, %.2f m wide', me.x, me.y, me.z, me.wide), C.accent)
        text(me.e and format('On the road %s to %s, %.1f m %s of the middle', tostring(me.e.a.id), tostring(me.e.b.id), abs(me.lat), me.lat > 0 and 'right' or 'left') or 'On no road the traffic knows', C.soft)
      end
      im.Separator()
      text('Braked hard near you:')
      if not listed[1] then text('Nobody yet', C.soft) end
      for _, m in ipairs(listed) do text(format('%.0f s ago  %s  (x %.0f y %.0f)', clock - m.time, m.text, m.x, m.y), C.soft) end
    end
  end
  im.End()
  im.PopStyleColor(2)
  windowStyle.pop()
end

---------------------------------------------------------------------------------------------------

local function part(what, fn, ...) -- one part that fails is one part less, and one line in the log
  if faults[what] then return end
  local ok, err = pcall(fn, ...)
  if not ok then
    faults[what] = true
    log('E', 'beamforspeed', 'Road view, ' .. what .. ': ' .. tostring(err))
  end
end

local function clear()
  table.clear(marks) table.clear(listed) table.clear(watch) table.clear(faults)
  picked, kept, unused, unusedOf = nil, nil, nil, nil
end

function M.update(dt)
  if not open[0] then
    if clock > 0 then clear() clock, mind, net, S = 0, nil, nil, nil end
    return
  end
  local was = mind
  local traffic = package.loaded['/lua/ge/extensions/beamforspeed/traffic']
  mind, net, S = nil, nil, nil
  if traffic and traffic.isReady() then mind, net, S = traffic.inside() end
  if mind ~= was then clear() end
  clock = clock + max(dt, 1e-6)
  if mind and net and S and S.me then
    eye:set(core_camera.getPosition())
    look:set(core_camera.getForward())
    budget = 25
    part('the car in the middle', pick)
    if dt > 0 then part('the brakes', lookForBrakes, dt) end
    if show.roads[0] or show.nodes[0] or show.junctions[0] then part('the roads', drawRoads) end
    if show.unused[0] then part('the other roads', drawUnused) end
    if show.cars[0] or show.ways[0] or show.words[0] then part('the drivers', drawDrivers) end
    if show.cars[0] then part('the other cars', drawThings) end
    if show.police[0] then part('the police', drawPolice) end
    if show.racer[0] then part('the racer', drawRacer) end
    if show.marks[0] then part('the marks', drawMarks) end
  else mind = nil end
  part('the window', drawWindow)
end

function M.toggle() open[0] = not open[0] end
function M.isOn() return open[0] end
M.open, M.show, M.listed = open, show, listed

return M
