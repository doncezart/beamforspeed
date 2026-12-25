-- The game side of the police gadgets (lib/gadgets.lua): the calls into the cars, the EMP, the net and its strap, the warnings and their sounds.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}

local im = ui_imgui
local min, max, sin, random = math.min, math.max, math.sin, math.random

---------------------------------------------------------------------------------------------------
-- What lib/gadgets.lua needs from the game
---------------------------------------------------------------------------------------------------

local LOAD = 'if not policecommand_gadgets then extensions.load("policecommand_gadgets") end '
M.LOAD = LOAD

-- command: function(vehicle id, lua text)
function M.game(command)
  return {
    touch = function(s, u) -- the game keeps a list of what every car touches
      local o = map.objects[s.id]
      return o and o.objectCollisions and o.objectCollisions[u.id] == 1 or false
    end,
    emp = function(s, seconds) command(s.id, LOAD .. string.format('policecommand_gadgets.emp(%.2f)', seconds)) end,
    pull = function(car, ax, ay, az, seconds, police)
      command(car.id, LOAD .. string.format('policecommand_gadgets.pull(%.3f,%.3f,%.3f,%.2f,%s)', ax, ay, az, seconds, tostring(police)))
    end,
    net = function(s, side, seconds) command(s.id, LOAD .. string.format('policecommand_gadgets.net(%d,%.2f)', side, seconds)) end,
    off = function(car) command(car.id, 'if policecommand_gadgets then policecommand_gadgets.stop() end') end,
  }
end

---------------------------------------------------------------------------------------------------
-- Sounds: the net grabs the wheel, or is off again. All the others come from lib/warnings.lua
---------------------------------------------------------------------------------------------------

local lastTime
local function sounds(g)
  local l = g.last
  if l and l.time ~= lastTime and l.gadget ~= 'emp' and policecommand_boxTest and policecommand_boxTest.playWarning then
    if l.result == 'hit' then policecommand_boxTest.playWarning('net_on')
    elseif l.result == 'off' then policecommand_boxTest.playWarning('net_off') end
  end
  lastTime = l and l.time
end

---------------------------------------------------------------------------------------------------
-- In the world
---------------------------------------------------------------------------------------------------

local clock = 0
local a, b, last, at = vec3(), vec3(), vec3(), vec3()

-- a crackling line between two points. wild: m it jumps about
local function arc(from, to, parts, wild, thick, color)
  last:set(from)
  for i = 1, parts do
    local t = i / parts
    local w = i < parts and wild * 4 * t * (1 - t) or 0
    at:set(from.x + (to.x - from.x) * t + (random() - 0.5) * 2 * w, from.y + (to.y - from.y) * t + (random() - 0.5) * 2 * w, from.z + (to.z - from.z) * t + (random() - 0.5) * 2 * w)
    debugDrawer:drawCylinder(last, at, thick, color)
    last:set(at)
  end
end

-- The grappler, like the real one: a frame on the push bar with two arms that fold down, a net of nylon webbing between them,
-- and a strap from the frame to the net. The net is thrown over the wheel, winds round the tyre and stays there as a tangle.
local WEB, DARK, STEEL = {0.80, 0.68, 0.34}, {0.52, 0.42, 0.20}, {0.10, 0.11, 0.12}
local function shade(c, red) return ColorF(c[1] + (0.9 - c[1]) * red, c[2] * (1 - 0.85 * red), c[3] * (1 - 0.85 * red), 1) end
local cos, pi, abs = math.cos, math.pi, math.abs
local hub = {x = 0, y = 0, z = 0, ax = 1, ay = 0, r = 0.33, half = 0.12} -- the wheel: middle, axle (level, to the right), radius, half its width
local caught = {}           -- of which car and side the wheel is known: id, side, index, r

-- nodes of the wheel at the back on that side, from the car itself; from its size when the game does not tell
local function findWheel(s, side)
  local veh = getObjectByID and getObjectByID(s.id)
  if not veh then return end
  if caught.id ~= s.id or caught.side ~= side then
    caught.id, caught.side, caught.index, caught.r = s.id, side, nil, nil
    local back
    local p = veh:getPosition()
    for i = 0, veh:getWheelCount() - 1 do
      local ids = veh:getWheelAxisNodes(i)
      local n = veh:getNodePosition(ids[1])
      local x, y = n.x + p.x - s.x, n.y + p.y - s.y
      local along, right = x * s.dx + y * s.dy, x * s.dy - y * s.dx
      if right * side > 0 and (not back or along < back) then back, caught.index = along, i end
    end
  end
  if not caught.index then return end
  local ids, p = veh:getWheelAxisNodes(caught.index), veh:getPosition()
  local n, m = veh:getNodePosition(ids[1]), veh:getNodePosition(ids[2])
  local x, y = n.x - m.x, n.y - m.y
  local wide = math.sqrt(x * x + y * y)
  if wide < 0.02 then return end
  if (x * s.dy - y * s.dx) < 0 then x, y = -x, -y end
  hub.x, hub.y, hub.z = p.x + (n.x + m.x) * 0.5, p.y + (n.y + m.y) * 0.5, p.z + (n.z + m.z) * 0.5
  hub.ax, hub.ay, hub.half = x / wide, y / wide, max(0.09, min(0.3, wide * 0.5))
  if not caught.r then
    at:set(hub.x, hub.y, hub.z)
    local ground = be:getSurfaceHeightBelow(at)
    caught.r = max(0.26, min(0.62, ground and hub.z - ground or 0.33))
  end
  hub.r = caught.r
  return true
end
local function wheelOf(s, side)
  local ok, found = pcall(findWheel, s, side)
  if ok and found then return end
  local back, out = (s.length or 4.8) * 0.5 - 0.95, ((s.width or 2) * 0.5 - 0.15) * side
  hub.x, hub.y, hub.z = s.x - s.dx * back + s.dy * out, s.y - s.dy * back - s.dx * out, s.z - 0.35
  hub.ax, hub.ay, hub.r, hub.half = s.dy, -s.dx, 0.33, 0.12
end

-- a place at the wheel: angle round the axle (0 = front, up = quarter), m from the axle, m to the right along it
local function atWheel(v, angle, r, side)
  local c = cos(angle) * r
  v:set(hub.x - hub.ay * c + hub.ax * side, hub.y + hub.ax * c + hub.ay * side, hub.z + sin(angle) * r)
end

-- The tangle. wrap 0..1: how far it is wound, hold 1..0: how much of it is left
local LOOPS, ROUND = 11, 12
local function tangle(wrap, hold)
  local light, dark = shade(WEB, 0), shade(DARK, 0)
  local r, half = hub.r, hub.half
  local turns = wrap * hold
  for i = 1, LOOPS do -- over the tread from one side of the wheel to the other, crooked
    if i / LOOPS <= turns + 0.05 then
      local angle = 2.4 + i * 2.4 -- not one after the other
      local skew = 0.35 * sin(i * 5.1)
      atWheel(a, angle - skew, r * (0.45 + 0.2 * abs(sin(i * 1.7))), -half - 0.03)
      atWheel(b, angle - skew * 0.4, r * 1.03, -half - 0.02)
      atWheel(last, angle + skew * 0.4, r * 1.03, half + 0.02)
      atWheel(at, angle + skew, r * (0.4 + 0.25 * abs(sin(i * 2.9))), half + 0.03)
      local color = i % 3 == 0 and dark or light
      debugDrawer:drawCylinder(a, b, 0.017, color)
      debugDrawer:drawCylinder(b, last, 0.017, color)
      debugDrawer:drawCylinder(last, at, 0.017, color)
    end
  end
  for band = -1, 1 do -- and round it, wound on as far as it has got
    local n = math.floor(ROUND * min(1, turns * 1.3 - 0.15 * abs(band)) + 0.5)
    for i = 0, n - 1 do
      local t, u = i / ROUND * 2 * pi + 2.6, (i + 1) / ROUND * 2 * pi + 2.6
      local w, w2 = band * half * 0.9 + 0.04 * sin(i * 2.1 + band), band * half * 0.9 + 0.04 * sin((i + 1) * 2.1 + band)
      atWheel(a, t, r * (1.05 - 0.12 * abs(band)), w)
      atWheel(b, u, r * (1.05 - 0.12 * abs(band)), w2)
      debugDrawer:drawCylinder(a, b, band == 0 and 0.02 or 0.015, band == 0 and dark or light)
    end
  end
end

local corner = {vec3(), vec3(), vec3(), vec3()} -- of the open net: left top, right top, left bottom, right bottom
local function between(v, x, y, hang)
  local p, q, o, w = corner[1], corner[2], corner[3], corner[4]
  local k, l, m, n = (1 - x) * (1 - y), x * (1 - y), (1 - x) * y, x * y
  v:set(p.x * k + q.x * l + o.x * m + w.x * n, p.y * k + q.y * l + o.y * m + w.y * n, p.z * k + q.z * l + o.z * m + w.z * n - hang * 4 * x * (1 - x))
end
local function openNet(hang)
  local light, dark = shade(WEB, 0), shade(DARK, 0)
  for i = 0, 6 do between(a, i / 6, 0, hang) between(b, i / 6, 1, hang) debugDrawer:drawCylinder(a, b, 0.013, light) end
  for j = 0, 3 do
    between(last, 0, j / 3, hang)
    for i = 1, 4 do between(at, i / 4, j / 3, hang) debugDrawer:drawCylinder(last, at, j % 3 == 0 and 0.02 or 0.013, j % 3 == 0 and dark or light) last:set(at) end
  end
end

-- Frame and arms of the police car. down 0..1: folded up against the bar, or down in front. Sets the corners of the net between them
local function frame(u, down)
  local n, steel = (u.length or 4.8) * 0.5, ColorF(STEEL[1], STEEL[2], STEEL[3], 1)
  local half, tilt = (u.width or 2) * 0.36, (1 - down) * 1.45
  local reach, low = cos(tilt) * 1.0, u.z - 0.12 + sin(tilt) * 0.85 - down * 0.15
  for k = -1, 1, 2 do
    local x, y = u.x + u.dx * n + u.dy * half * k, u.y + u.dy * n - u.dx * half * k
    a:set(x, y, u.z - 0.12)
    b:set(x + u.dx * reach, y + u.dy * reach, low)
    debugDrawer:drawCylinder(a, b, 0.035, steel)
    local i = k < 0 and 1 or 2
    corner[i]:set(b)
    corner[i + 2]:set(x + u.dx * reach * 0.35, y + u.dy * reach * 0.35, u.z - 0.12 + (low - u.z + 0.12) * 0.35 - down * 0.12)
  end
  a:set(u.x + u.dx * n - u.dy * half, u.y + u.dy * n + u.dx * half, u.z - 0.12)
  b:set(u.x + u.dx * n + u.dy * half, u.y + u.dy * n - u.dx * half, u.z - 0.12)
  debugDrawer:drawCylinder(a, b, 0.04, steel)
end

-- the net on its way from the arms to the wheel, open in the air and closing round it. t 0..1
local function flying(s, side, t)
  wheelOf(s, side)
  local up, wide = 0.55 * sin(t * pi), 0.55 + 0.35 * sin(t * pi)
  for i = 1, 4 do
    local x, z = (i % 2 == 0 and 1 or -1) * wide, i < 3 and 1.1 * hub.r or -0.9 * hub.r
    local c = corner[i]
    c:set(c.x + (hub.x + hub.ax * x - c.x) * t, c.y + (hub.y + hub.ay * x - c.y) * t, c.z + (hub.z + z - c.z) * t + up)
  end
  openNet(0.1 * (1 - t))
end

-- The strap: flat on the ground when it is loose, straight and trembling when it pulls, red before it breaks
local function strap(x, y, z, x2, y2, z2, pull, red)
  local sag, color = 0.4 * (1 - min(1, pull * 2)), shade(WEB, red)
  last:set(x, y, z)
  for i = 1, 8 do
    local t = i / 8
    local shake = (red > 0.5 or pull > 0.6) and i < 8 and (random() - 0.5) * 0.05 or 0
    at:set(x + (x2 - x) * t, y + (y2 - y) * t, z + (z2 - z) * t - sag * 4 * t * (1 - t) + shake)
    debugDrawer:drawCylinder(last, at, 0.024, color)
    last:set(at)
  end
end

local function grappler(g, s)
  local p, n = g.strap, g.net
  if p and p.unit.x and (p.on or p.fly or p.aim > 0.1) then
    local u = p.unit
    frame(u, p.on and 1 or p.fly and 1 or min(1, p.aim * 1.6))
    if p.fly then flying(s, p.side, p.fly)
    elseif not p.on then openNet(0.12) end
    if p.on or p.fly then
      wheelOf(s, p.side)
      local nose, t = (u.length or 4.8) * 0.5, p.on and 1 or p.fly
      local x, y, z = u.x + u.dx * nose, u.y + u.dy * nose, u.z - 0.12
      strap(x, y, z, x + (hub.x - x) * t, y + (hub.y - y) * t, z + (hub.z - hub.r * 0.4 - z) * t, p.pull, p.strain)
    end
  end
  if n then
    wheelOf(s, n.side)
    tangle(n.wrap, 0.35 + 0.65 * n.hold)
    if not n.tied then -- the torn end trails on the road
      local v = min(1, (s.speed or 0) / 8)
      strap(hub.x, hub.y, hub.z - hub.r * 0.5, hub.x - s.dx * (0.4 + 1.3 * v), hub.y - s.dy * (0.4 + 1.3 * v), hub.z - hub.r + 0.03, 1, 0)
    end
  else caught.id = nil end
end

-- suspect: the same table as in g:update
function M.draw(g, s, dt)
  if not s or not s.x then return end
  clock = clock + (dt or 0)
  local e = g.emp
  if e and e.unit.x then -- the push bar of the car that carries it crackles
    local u, half = e.unit, (e.unit.width or 2) * 0.42
    local x, y = u.x + u.dx * (u.length or 4.8) * 0.5, u.y + u.dy * (u.length or 4.8) * 0.5
    a:set(x + u.dy * half, y - u.dx * half, u.z)
    b:set(x - u.dy * half, y + u.dx * half, u.z)
    arc(a, b, 6, 0.14, 0.015, ColorF(0.35, 0.65, 1, 0.9))
    arc(a, b, 8, 0.22, 0.008, ColorF(0.8, 0.9, 1, 0.8))
  end
  local since = g.stunTime - g.stun
  if g.stun > 0 and since < 0.45 then -- the pulse, from where they touched
    local t = since / 0.45
    a:set(s.x - s.dx * (s.length or 4.8) * 0.5, s.y - s.dy * (s.length or 4.8) * 0.5, s.z)
    debugDrawer:drawSphere(a, 0.4 + 5.5 * t, ColorF(0.45, 0.72, 1, 0.45 * (1 - t)))
    debugDrawer:drawSphere(a, 0.2 + 2.5 * t, ColorF(0.85, 0.94, 1, 0.6 * (1 - t)))
  end
  if g.stun > 0 then -- sparks over the dead car
    local bright = ColorF(0.7, 0.85, 1, 0.3 + 0.6 * g.stun / g.stunTime)
    for _ = 1, 3 do
      local k, side = (random() - 0.5) * (s.length or 4.8), (random() - 0.5) * (s.width or 2)
      a:set(s.x + s.dx * k + s.dy * side, s.y + s.dy * k - s.dx * side, s.z + 0.2 + random() * 0.6)
      b:set(a.x + random() - 0.5, a.y + random() - 0.5, a.z + (random() - 0.3) * 0.6)
      arc(a, b, 3, 0.15, 0.012, bright)
    end
  end
  grappler(g, s)
end

---------------------------------------------------------------------------------------------------
-- The warnings
---------------------------------------------------------------------------------------------------

local look = require('/lua/ge/extensions/policecommand/lib/windowStyle')
local L = look.C
local INK, MUTED, BACK = L.ink, L.soft, L.ghost
local COLORS = {emp = L.caution, power = L.danger, aim = L.caution, strap = L.danger, strip = L.danger, good = L.good}
local KEEP = {EMP = true, PIT = true}
local function calm(s) -- "NET ON YOUR WHEEL" > "Net on your wheel"
  if s:find('%l') then return s end
  return (s:gsub('%a+', function(w) return KEEP[w] and w or w:lower() end):gsub('^%l', string.upper))
end
local WIDE, HIGH = 360, 62

local function paint(c, alpha) return im.GetColorU322(im.ImVec4(c[1], c[2], c[3], alpha or 1)) end

-- say: turns "you" into "it" when the player only watches (forViewer in boxTest), or nil
function M.warn(g, say)
  local list = g:warnings()
  if not list[1] then return end
  local scale = im.uiscale and im.uiscale[0] or 1
  local view, w, h = im.GetMainViewport(), WIDE * scale, HIGH * scale
  im.SetNextWindowPos(im.ImVec2(view.Pos.x + (view.Size.x - w) * 0.5, view.Pos.y + view.Size.y * 0.16), im.Cond_Always)
  im.SetNextWindowSize(im.ImVec2(w, h * #list + 8 * scale), im.Cond_Always)
  im.SetNextWindowBgAlpha(0.78)
  local flags = im.WindowFlags_NoTitleBar + im.WindowFlags_NoResize + im.WindowFlags_NoMove + im.WindowFlags_NoScrollbar + im.WindowFlags_NoInputs + im.WindowFlags_NoSavedSettings
    + im.WindowFlags_NoFocusOnAppearing + im.WindowFlags_NoDocking
  local ok, problem = true, nil
  look.push()
  if im.Begin('##policecommand_gadgets', nil, flags) then ok, problem = pcall(function()
    local draw, x, y = im.GetWindowDrawList(), view.Pos.x + (view.Size.x - w) * 0.5, view.Pos.y + view.Size.y * 0.16 + 4 * scale
    for _, line in ipairs(list) do
      local c = COLORS[line.kind] or INK
      local level = line.level and max(0, min(1, line.level))
      local flash = level and level > 0.6 and sin(clock * 28) > 0 and line.kind ~= 'power' -- hurry up
      im.SetWindowFontScale(1.5)
      im.ImDrawList_AddText1(draw, im.ImVec2(x + 14 * scale, y + 1 * scale), paint(flash and INK or c), calm(line.text))
      im.SetWindowFontScale(1)
      if line.by then im.ImDrawList_AddText1(draw, im.ImVec2(x + w - im.CalcTextSize(line.by).x - 12 * scale, y + 3 * scale), paint(MUTED), line.by) end
      if line.how then im.ImDrawList_AddText1(draw, im.ImVec2(x + 14 * scale, y + 27 * scale), paint(INK), say and say(line.how) or line.how) end
      if level then
        local x1, x2, y1, y2 = x + 14 * scale, x + w - 12 * scale, y + 49 * scale, y + 55 * scale
        im.ImDrawList_AddRectFilled(draw, im.ImVec2(x1, y1), im.ImVec2(x2, y2), paint(BACK), 3 * scale)
        im.ImDrawList_AddRectFilled(draw, im.ImVec2(x1, y1), im.ImVec2(x1 + (x2 - x1) * level, y2), paint(c), 3 * scale)
      end
      y = y + h
    end
  end) end
  im.End() -- always, or the game's whole user interface is upset
  look.pop()
  if not ok then error(problem, 0) end
end

---------------------------------------------------------------------------------------------------
-- Spike strips: light on the road, so that they can be seen in time
---------------------------------------------------------------------------------------------------

-- Pictures laid on the road, the way the game draws its own route arrows: they are handed over every frame and are gone when that stops.
-- Red over exactly the width of the strip, running out towards the driver, and pale arrows through the lane that is free. At night two
-- small red lamps at its ends as well. The pictures are made by dev_tests/make_strip_light.py.
local ART = 'art/strip/'
local SEEN, FULL = 150, 60               -- m before the strip: it begins to show, it is at its brightest
local STEP, SAMPLES = 6, 9               -- m between the places where the height of the road is measured, and how many of them
local PIECES, ARROWS = 8, 4
local LAMP = {radius = '7', color = '1 0.10 0.06 1', castShadows = 'false', isEnabled = 'false', intensity = '0'}
local LAMP_POWER = 1600                  -- lm
local BOX = 1.3                          -- m of height a picture reaches: enough for bumps, not enough for the body of a car on it

local decals, used = {}, 0               -- used again every frame
local roads = setmetatable({}, {__mode = 'k'}) -- of every strip: how the road before it runs
local lamps = {}                         -- ids of the lamps, two for every strip; false: could not be made
local lampOn, lampsLit = {}, 0
local simple                             -- the reason why it has to be done without pictures
local bright                             -- how bright it has to be against the daylight

local function limit(v) return v < 0 and 0 or v > 1 and 1 or v end
local function soft(v) v = limit(v) return v * v * (3 - 2 * v) end

local function picture(name, x, y, z, fx, fy, fz, width, length, r, g, b, alpha)
  if alpha < 0.012 then return end
  used = used + 1
  local d = decals[used]
  if not d then
    d = {position = vec3(), forwardVec = vec3(), normal = vec3(), scale = vec3(), color = ColorF(1, 1, 1, 1), fadeStart = 400, fadeEnd = 500}
    decals[used] = d
  end
  d.texture = ART .. name .. '.png'
  d.position:set(x, y, z)
  d.forwardVec:set(fx, fy, fz)
  d.normal:set(-fx * fz, -fy * fz, fx * fx + fy * fy) -- straight up from the slope
  d.scale:set(width, length, BOX)
  local c = d.color
  c.r, c.g, c.b, c.a = r, g, b, alpha
end

-- heights of the road in front of the strip, once: in the middle of the strip and in the middle of the free lane
local function survey(s)
  local site = s.site
  local open = site and site.spikes and not site.gate and site.open or nil -- at a roadblock the way through stays a secret
  local ox, oy = 0, 0
  if open and open.at and (open.width or 0) > 2 then
    local lat = (s.x - site.x) * s.dy - (s.y - site.y) * s.dx
    ox, oy = s.dy * (open.at - lat), -s.dx * (open.at - lat)
  else open = nil end
  local r = {ox = ox, oy = oy, width = open and open.width, strip = {}, lane = {}}
  for _, list in ipairs(open and {'strip', 'lane'} or {'strip'}) do
    local x0, y0, z = s.x + (list == 'lane' and ox or 0), s.y + (list == 'lane' and oy or 0), s.z
    for i = 0, SAMPLES do
      at:set(x0 - s.dx * STEP * i, y0 - s.dy * STEP * i, z + 1.5)
      local ground = be:getSurfaceHeightBelow(at)
      if ground and math.abs(ground - z) < 1.4 then z = ground end -- else a hole or something lying there: go on level
      r[list][i] = z
    end
  end
  return r
end

-- height and slope d metres before the strip
local function ground(list, d)
  local t = max(0, min(SAMPLES - 0.001, d / STEP))
  local i = math.floor(t)
  local a_, b_ = list[i], list[i + 1]
  return a_ + (b_ - a_) * (t - i), (a_ - b_) / STEP
end

local function lay(name, s, list, ox, oy, d, width, length, r, g, b_, alpha)
  local z, slope = ground(list, d)
  local n = 1 / math.sqrt(1 + slope * slope)
  picture(name, s.x + ox - s.dx * d, s.y + oy - s.dy * d, z, s.dx * n, s.dy * n, slope * n, width, length, r, g, b_, alpha)
end

local function lightUp(s, dist, level, t)
  local r = roads[s]
  if not r then r = survey(s) roads[s] = r end
  local k = bright
  local len = s.length
  -- From far away the road is seen at a flat angle: what lies on it has to be long to be seen at all. It draws in as you come closer.
  local reach = min(STEP * SAMPLES - 6, 10 + 0.38 * dist)
  local piece = reach / PIECES
  for i = 1, PIECES do -- the light in front of it, with a slow wave towards the strip
    local part = (i - 0.5) / PIECES
    local wave = 0.86 + 0.14 * sin((part * 1.6 + t * 0.9) * 2 * pi)
    lay('carpet', s, r.strip, 0, 0, (i - 0.5) * piece, len, piece * 2, 1.9 * k, 0.10 * k, 0.05 * k, level * 0.80 * (1 - part) ^ (1.35 - 0.6 * limit(dist / 120)) * wave)
  end
  local deep = 1.7 + dist * 0.03
  lay('band', s, r.strip, 0, 0, 0, len, deep, 2.3 * k, 0.16 * k, 0.08 * k, level * 0.95)
  -- a sheen that wanders over it from the outside to the free side
  local way = r.width and (r.ox * s.dy - r.oy * s.dx < 0 and -1 or 1) or 1
  local go = (t * 0.55) % 1.35
  local wide = len * 0.6
  local off = way * (go - 0.5) * (len - wide)
  if go < 1 then lay('glow', s, r.strip, s.dy * off, -s.dx * off, 0, wide, deep * 0.55, 2.6 * k, 0.80 * k, 0.55 * k, level * 0.50 * sin(go * pi)) end
  for side = -1, 1, 2 do -- both ends
    local e = side * (len * 0.5 - 0.1)
    lay('glow', s, r.strip, s.dy * e, -s.dx * e, 0, 4.6, 4.2 + dist * 0.03, 2.2 * k, 0.12 * k, 0.06 * k, level * 0.30)
  end
  if r.width then -- this way
    local long = 1 + min(1.6, dist / 60)
    for i = 1, ARROWS do
      local d = (i - 0.7) * 4.6 * long
      local wave = (t * 1.1 + i / ARROWS) % 1
      if d < STEP * SAMPLES then
        lay('arrow', s, r.lane, r.ox, r.oy, d, min(2.1, r.width * 0.5), 2.1 * long, 1.25 * k, 1.35 * k, 1.45 * k, level * (0.34 + 0.40 * (1 - wave) ^ 2) * (1 - 0.10 * i))
      end
    end
  end
end

local function makeLamp(i)
  local name = 'policecommand_strip_lamp_' .. i
  local old = scenetree.findObject(name) -- left over from before a reload of the scripts
  if old then old:delete() end
  local obj = createObject('PointLight')
  for field, value in pairs(LAMP) do obj:setField(field, 0, value) end
  obj.canSave = false
  obj:registerObject(name)
  return obj:getId()
end

-- one of the lamps. power 0..1; only told to the game when it changed enough to be seen
local function lamp(i, x, y, z, power)
  if lamps[i] == nil then
    local ok, id = pcall(makeLamp, i)
    lamps[i] = ok and id or false
  end
  if not lamps[i] then return end
  power = math.floor(power * 12 + 0.5) / 12
  if power == (lampOn[i] or 0) then return end
  local obj = scenetree.findObjectById(lamps[i])
  if not obj then lamps[i], lampOn[i] = nil, nil return end
  if power > 0 then
    at:set(x, y, z)
    obj:setPosition(at)
    obj:setField('intensity', 0, tostring(LAMP_POWER * power))
  end
  obj:setField('isEnabled', 0, power > 0 and 'true' or 'false')
  obj:postApply()
  lampOn[i] = power
end

local function isNight()
  local env = core_environment
  if env and env.getLightState then local light = env.getLightState() return light and light.isNight or false end
  local tod = env and env.getTimeOfDay and env.getTimeOfDay()
  return tod and tod.time and tod.time > 0.23 and tod.time < 0.77 or false -- 0 is noon, 0.5 midnight
end

local function lights(strips, suspect)
  local t, lit = os.clock(), 0
  used = 0
  for _, s in ipairs(strips) do
    local rx, ry = s.x - suspect.x, s.y - suspect.y
    local dist = math.sqrt(rx * rx + ry * ry)
    local along = rx * s.dx + ry * s.dy -- m to go; it is gone once the car is over it or past it
    if dist < SEEN and along > -2 then
      local level = soft((SEEN - dist) / 45) * (0.55 + 0.45 * soft((SEEN - dist) / (SEEN - FULL))) * limit((along + 2) / 4)
      if not bright then bright = isNight() and 0.55 or 1 end
      lightUp(s, dist, level, t)
      if bright < 1 then
        for side = -1, 1, 2 do
          lit = lit + 1
          local e = side * (s.length * 0.5 + 0.1)
          lamp(lit, s.x + s.dy * e, s.y - s.dx * e, roads[s].strip[0] + 0.55, level)
        end
      end
    end
  end
  if used == 0 then bright = nil end -- look at the time of day again for the next one
  for i = lit + 1, lampsLit do lamp(i, 0, 0, 0, 0) end
  lampsLit = lit
  if used > 0 then Engine.Render.DynamicDecalMgr.addDecals(decals, used) end
end

-- strips: desk.strips. Call it every frame, also when there are none
function M.flares(strips, suspect)
  strips = strips or {}
  if simple == nil then
    local ok, there = pcall(function() return Engine.Render.DynamicDecalMgr.addDecals and FS:fileExists(ART .. 'band.png') and FS:fileExists(ART .. 'carpet.png') end)
    simple = not (ok and there) and 'no pictures' or false
  end
  if not simple then
    local ok, problem = pcall(lights, strips, suspect)
    if ok then return end
    M.clearFlares()
    simple = tostring(problem) -- until the end of this chase
    log('W', 'policecommand', 'The light on the spike strips does not work, plain flares instead: ' .. simple)
  end
  for _, s in ipairs(strips) do -- the plain way
    if (s.x - suspect.x) ^ 2 + (s.y - suspect.y) ^ 2 < 350 * 350 then
      for i = -1, 1 do
        local off = i * s.length * 0.5
        a:set(s.x + s.dy * off, s.y - s.dx * off, s.z + 0.25)
        debugDrawer:drawSphere(a, 0.13 + random() * 0.05, ColorF(1, 0.25, 0.12, 0.95))
        debugDrawer:drawSphere(a, 0.45 + random() * 0.12, ColorF(1, 0.15, 0.08, 0.22))
      end
    end
  end
end

-- The chase is over or the map closes: the lamps go. The pictures are gone by themselves.
function M.clearFlares()
  for i, id in pairs(lamps) do
    if id then pcall(function() local obj = scenetree.findObjectById(id) if obj then obj:delete() end end) end
    lamps[i] = nil
  end
  lampOn, lampsLit, used, bright, simple = {}, 0, 0, nil, nil
end

-- everything in one call, once per frame after g:update. dt: real time. quiet: the display on the screen shows the warnings already
function M.show(g, suspect, dt, say, quiet)
  M.draw(g, suspect, dt)
  if not quiet then M.warn(g, say) end
  sounds(g)
end

return M
