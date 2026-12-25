-- Makes a rigid shape out of the body of a car that stands there: what the graphics card draws, sorted by material and written down as
-- a model file (Collada). Plain maths and no game calls. See traffic.lua for where the numbers come from.
-- A shape has its zero point on the ground under the middle of the car, x to the right, y to the front, z up.

local M = {}

local sqrt, abs, min, max, floor = math.sqrt, math.abs, math.min, math.max, math.floor
local format, concat = string.format, table.concat

-- what nobody sees from outside while driving past
local INSIDE = {'interior', 'seat', 'dash', 'steer', 'suspension', 'susp_', 'caliper', 'disc', 'hub_', 'axle', 'engine', 'exhaust',
  'underbody', 'passenger', '_dmg', 'licenseplate', 'character', 'skeleton'}
-- a complete car of the game has far more inside than the simple ones of the traffic
local INSIDE_BIG = {'intake', 'radiator', 'transmission', 'driveshaft', 'halfshaft', 'differential', 'fueltank', 'battery', 'carpet', 'console', 'doorpanel',
  'headliner', 'firewall', 'pedal', 'gauge', 'radio', 'computer', 'laptop', 'partition', 'lever', 'handbrake', 'shifter', 'airbox', 'airfilter', 'headers', 'muffler',
  'oilpan', 'turbo', 'subframe', 'swaybar', 'tierod', 'coilover', 'shock', 'strut', 'spring', 'spindle', 'knuckle', 'brake_', 'brakedisc', 'rollcage', 'sunvisor', 'speaker'}
local NOT_DRAWN = {'invisible', '_dmg', 'licenseplate', 'mirrorinstance'}
-- outside, whatever else is in the name: a bumper of the mid-engined Covet, the struts of a big wing
local OUTSIDE = {'midengine', 'wing', 'splitter', 'hoodexit', 'headlightintake', 'hood_exhaust', 'insert_r'}
-- of a complete car: what one sees through its windows and rims. Only in the finest step, and coarse. Without it the police cars were empty shells
local THROUGH = {'seat', 'dash', 'steer', 'doorpanel', 'brakedisc', 'brake_disc', 'partition'}
local WHEEL = {'tires', 'tire_', 'wheels', 'wheel_', 'hubcap'}
-- how coarse: points closer together than this become one. The number is the size on the screen, in pixels, down to which it is used
M.LEVELS = {{name = 'near', size = 90}, {name = 'middle', size = 38, grid = 0.03}, {name = 'far', size = 16, grid = 0.07, least = 0.015}, {name = 'dot', size = 3, grid = 0.16, plain = true, least = 0.03}}
M.LEVELS_BIG = {{name = 'near', size = 90}, {name = 'middle', size = 38, grid = 0.04}, {name = 'far', size = 16, grid = 0.08, least = 0.015}, {name = 'dot', size = 3, grid = 0.18, plain = true, least = 0.03}}
-- least: a material with a smaller share of the triangles is left out there. Each is drawn on its own, however small it is: a police car had 22 of them from
-- afar, 14 for lettering, mirrors and gauges. Lamps and the windscreen always stay
M.NOTHING = 2      -- pixels: smaller than this nothing is drawn
M.BIG = 60000      -- triangles: from here on it is a complete car, and everything is made coarser
M.BIG_GRID = 0.022
M.INSIDE_GRID = 0.05
-- Two points become one only when they are near each other on the texture too, on both of its maps. Until Round L they did not have to be: wherever two
-- pieces of a texture meet, a triangle showed everything that lies between them. That tore the liveries and the lamps of all copies from about 50 m on
local function near2(uv, a, u, v, far) return abs(uv[a * 2 + 1] - u) < far and abs(uv[a * 2 + 2] - v) < far end
local function uvFar(grid) return 0.004 + grid * 0.2 end
local DETAILS = {'badge', 'lightglass', 'decal', 'sticker'} -- materials nobody can make out from afar

-- The game reads the size at which a level is used from the end of the name of its node. A '_' or '-' before the number is a MINUS there,
-- and a level with a size below zero is never drawn: that is why the copies could not be seen until Round J. Never put one there.
local function nodeName(part, size) return format('part%dm%d', part, size) end
M.nodeName = nodeName

local function any(name, list)
  for i = 1, #list do if name:find(list[i], 1, true) then return true end end
  return false
end

function M.new(big) return {groups = {}, order = {}, triangles = 0, tyres = {}, wheels = {}, big = big and true or false} end

local function cubeOf(x, y, z, nx, ny, nz, grid) -- which small cube a point is in. The two sides of a thin panel stay apart
  return ((floor(x / grid) + 512) * 1048576 + (floor(y / grid) + 512) * 1024 + floor(z / grid) + 512) * 8 + (nx > 0.3 and 4 or 0) + (ny > 0.3 and 2 or 0) + (nz > 0.3 and 1 or 0)
end

-- mesh: count, pos(i), normal(i), uv(i), uv2(i) (the second map, the one of the liveries; may be missing) in the car's own directions (right, front, up), index(k), all counted from 0
-- name: of the part. material: its name. first, count: which part of the index list
function M.add(shape, mesh, name, material, first, count)
  name = name:lower()
  if not material or material == 'invis' or any(material:lower(), NOT_DRAWN) or name:find('_dmg', 1, true) or name:find('licenseplate', 1, true) then return end
  local inside
  if (any(name, INSIDE) or shape.big and any(name, INSIDE_BIG)) and not any(name, OUTSIDE) then
    if not shape.big or not any(name, THROUGH) or name:find('steer', 1, true) and not name:find('steering_wheel', 1, true) and not name:find('steer_', 1, true) then return end
    inside = true
  end
  local wheel = any(name, WHEEL) and not name:find('spare', 1, true)
  local key = wheel and material .. '#wheel' or inside and material .. '#inside' or material -- wheels are small and round: they are kept finer from afar
  local g = shape.groups[key]
  if not g then
    g = {material = material, wheel = wheel, inside = inside, pos = {}, normal = {}, uv = {}, uv2 = {}, index = {}, points = 0}
    shape.groups[key] = g
    shape.order[#shape.order + 1] = g
  end
  local at = wheel and name:find('tire', 1, true) and {x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9, z0 = 1e9, z1 = -1e9, group = g} -- where this tyre is
  local seen, cubes, index = {}, nil, g.index
  if shape.big then -- made coarse while it is read: all of it would be hundreds of thousands of points
    cubes = g.cubes or {}
    g.cubes = cubes
  end
  local a, b
  local grid = inside and M.INSIDE_GRID or M.BIG_GRID
  local far = uvFar(grid)
  for k = first, first + count - 1 do
    local i = mesh.index(k)
    local mine = seen[i]
    if not mine then
      local x, y, z = mesh.pos(i)
      local nx, ny, nz = mesh.normal(i)
      local u1, v1 = mesh.uv(i)
      local u2, v2 = u1, v1
      if mesh.uv2 then
        u2, v2 = mesh.uv2(i)
        if not g.two and (abs(u2 - u1) > 0.001 or abs(v2 - v1) > 0.001) then g.two = true end
      end
      local cube = cubes and x == x and cubeOf(x, y, z, nx, ny, nz, grid)
      mine = cube and cubes[cube]
      while mine and not (near2(g.uv, mine, u1, v1, far) and near2(g.uv2, mine, u2, v2, far)) do mine = cubes[-1 - mine] end -- the next one in this cube
      if not mine then
        mine = g.points
        g.points = mine + 1
        local n, p, u = mine * 3, g.pos, g.uv
        p[n + 1], p[n + 2], p[n + 3] = x, y, z
        g.normal[n + 1], g.normal[n + 2], g.normal[n + 3] = nx, ny, nz
        u[mine * 2 + 1], u[mine * 2 + 2] = u1, v1
        g.uv2[mine * 2 + 1], g.uv2[mine * 2 + 2] = u2, v2
        if cube then cubes[-1 - mine], cubes[cube] = cubes[cube], mine end
      end
      seen[i] = mine
      if wheel then
        local t = shape.tyres
        t.low, t.front, t.rear = min(t.low or z, z), max(t.front or y, y), min(t.rear or y, y)
        if at then at.x0, at.x1, at.y0, at.y1, at.z0, at.z1, at.point = min(at.x0, x), max(at.x1, x), min(at.y0, y), max(at.y1, y), min(at.z0, z), max(at.z1, z), mine end
      end
    end
    local corner = (k - first) % 3
    if corner == 0 then a = mine elseif corner == 1 then b = mine
    elseif not cubes or a ~= b and b ~= mine and a ~= mine then
      local n = #index
      index[n + 1], index[n + 2], index[n + 3] = a, b, mine
      shape.triangles = shape.triangles + 1
    end
  end
  if at and at.y1 - at.y0 < 1.4 and at.y1 - at.y0 > 0.3 and at.x1 - at.x0 < 0.7 then shape.wheels[#shape.wheels + 1] = at end
end

-- The rims of the simple traffic cars are no part of the body: the game turns them as separate props. Without them a wheel is a black ring one can
-- look through (all copies until Round K). mesh.pos(i), mesh.normal(i): in the measures of the prop. turns = two ways to turn that into the
-- car's directions (the one of the game's exporter first), x, y, z = where the prop is. pieces = {{material, first, count}}.
-- It has to sit in one of the tyres: what does not fit is moved there. Returns true when it is a part of a wheel
function M.addProp(shape, mesh, name, pieces, turns, x, y, z)
  name = name:lower()
  if not any(name, WHEEL) or any(name, INSIDE) or mesh.count < 3 then return false end
  local best
  for _, turn in ipairs(turns) do
    local b = {turn = turn, x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9, z0 = 1e9, z1 = -1e9}
    for i = 0, mesh.count - 1 do
      local px, py, pz = turn(mesh.pos(i))
      b.x0, b.x1, b.y0, b.y1, b.z0, b.z1 = min(b.x0, px), max(b.x1, px), min(b.y0, py), max(b.y1, py), min(b.z0, pz), max(b.z1, pz)
    end
    if not best or (b.x1 - b.x0) < (best.x1 - best.x0) * 0.9 then best = b end -- a wheel is flat, seen from the front
  end
  local cx, cy, cz = x + (best.x0 + best.x1) / 2, y + (best.y0 + best.y1) / 2, z + (best.z0 + best.z1) / 2
  local tyre, near
  for _, w in ipairs(shape.wheels) do
    local wx, wy, wz = (w.x0 + w.x1) / 2, (w.y0 + w.y1) / 2, (w.z0 + w.z1) / 2
    local d = (wx - cx) ^ 2 + (wy - cy) ^ 2 + (wz - cz) ^ 2
    if not near or d < near then near, tyre = d, w end
  end
  if not tyre or near > 1.2 ^ 2 or best.y1 - best.y0 > (tyre.y1 - tyre.y0) * 1.15 then return false end
  y, z = y + (tyre.y0 + tyre.y1) / 2 - cy, z + (tyre.z0 + tyre.z1) / 2 - cz
  if cx < tyre.x0 - 0.05 or cx > tyre.x1 + 0.05 then x = x + (tyre.x0 + tyre.x1) / 2 - cx end
  local turn = best.turn
  local placed = {pos = function(i) local px, py, pz = turn(mesh.pos(i)) return px + x, py + y, pz + z end, normal = function(i) return turn(mesh.normal(i)) end, uv = mesh.uv, uv2 = mesh.uv2, index = mesh.index}
  for _, p in ipairs(pieces) do M.add(shape, placed, name, p[1], p[2], p[3]) end
  tyre.rim = true
  return true
end

-- A tyre without anything in it gets a plain dark cap. Returns how many needed one
function M.closeWheels(shape)
  local n = 0
  for _, w in ipairs(shape.wheels) do
    local cx, cy, cz, r = (w.x0 + w.x1) / 2, (w.y0 + w.y1) / 2, (w.z0 + w.z1) / 2, (w.y1 - w.y0) / 2 * 0.72
    local inside = 0
    for _, g in ipairs(shape.order) do
      if g.wheel and not w.rim then
        for i = 0, g.points - 1 do
          local x, y, z = g.pos[i * 3 + 1], g.pos[i * 3 + 2], g.pos[i * 3 + 3]
          if x > w.x0 - 0.1 and x < w.x1 + 0.1 and (y - cy) ^ 2 + (z - cz) ^ 2 < (r * 0.75) ^ 2 then inside = inside + 1 end
        end
      end
    end
    if not w.rim and inside < 12 then
      n = n + 1
      local side = cx > 0 and 1 or -1
      local face, u, v = side > 0 and w.x1 - 0.04 or w.x0 + 0.04, w.group.uv[w.point * 2 + 1], w.group.uv[w.point * 2 + 2]
      local index = {}
      for k = 1, 16 do -- both ways round: which side the game draws is not known here
        local l = k % 16 + 1
        local m = #index
        index[m + 1], index[m + 2], index[m + 3], index[m + 4], index[m + 5], index[m + 6] = 0, k, l, 0, l, k
      end
      M.add(shape, {pos = function(i)
        if i == 0 then return face - side * 0.05, cy, cz end
        local a = i / 16 * math.pi * 2
        return face, cy + math.cos(a) * r, cz + math.sin(a) * r
      end, normal = function() return side, 0, 0 end, uv = function() return u, v end, index = function(k) return index[k + 1] end}, 'wheel_cap', w.group.material, 0, #index)
    end
  end
  return n
end

-- Moves the zero point to the ground under the middle. Returns the measurements, or nil and what is wrong with it
function M.finish(shape)
  local x0, x1, y0, y1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
  for _, g in ipairs(shape.order) do
    for n = 1, g.points * 3, 3 do
      local x, y, z = g.pos[n], g.pos[n + 1], g.pos[n + 2]
      if not (x == x and y == y and z == z) then return nil, 'broken numbers' end
      x0, x1, y0, y1, z0, z1 = min(x0, x), max(x1, x), min(y0, y), max(y1, y), min(z0, z), max(z1, z)
    end
  end
  if shape.triangles < 800 then return nil, 'hardly any triangles' end
  if not shape.tyres.low then return nil, 'no wheels' end
  local ground, middle, side = shape.tyres.low, (y0 + y1) / 2, (x0 + x1) / 2
  local info = {length = y1 - y0, width = x1 - x0, height = z1 - ground, triangles = shape.triangles, up = -ground, front = middle, right = side}
  if info.length < 2.8 or info.length > 9 or info.width < 1.3 or info.width > 3 or info.height < 1 or info.height > 4 then
    return nil, format('odd size %.1f x %.1f x %.1f', info.length, info.width, info.height)
  end
  if ground > z0 + 0.45 then return nil, 'the wheels are not at the bottom' end
  if (shape.tyres.front - shape.tyres.rear) < info.length * 0.4 then return nil, 'the wheels are not in place' end
  for _, g in ipairs(shape.order) do
    for n = 1, g.points * 3, 3 do
      g.pos[n], g.pos[n + 1], g.pos[n + 2] = g.pos[n] - side, g.pos[n + 1] - middle, g.pos[n + 2] - ground
    end
  end
  return info
end

-- Do the normals fit the triangles? 1 = perfectly. The two lists of the game are not in the same directions, so the caller tries both ways
function M.agreement(shape)
  local sum, n = 0, 0
  for _, g in ipairs(shape.order) do
    local p, q, index = g.pos, g.normal, g.index
    for k = 1, #index - 2, 3 * max(1, floor(#index / 900)) do
      local a, b, c = index[k] * 3, index[k + 1] * 3, index[k + 2] * 3
      local ux, uy, uz = p[b + 1] - p[a + 1], p[b + 2] - p[a + 2], p[b + 3] - p[a + 3]
      local vx, vy, vz = p[c + 1] - p[a + 1], p[c + 2] - p[a + 2], p[c + 3] - p[a + 3]
      local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
      local len = sqrt(nx * nx + ny * ny + nz * nz)
      local ql = sqrt(q[a + 1] ^ 2 + q[a + 2] ^ 2 + q[a + 3] ^ 2)
      if len > 1e-9 and ql > 0.1 then
        sum, n = sum + abs(nx * q[a + 1] + ny * q[a + 2] + nz * q[a + 3]) / len / ql, n + 1
      end
    end
  end
  return n > 0 and sum / n or 0
end

-- fewer points: all within one small cube become one, triangles without an area go. places = the same table for all parts of a car: whatever is in
-- one cube goes to ONE place, also of another material and with another normal. Until Round K every normal had its own place: from afar the cars had
-- holes, missing windows and torn wheels, others at every step nearer
local function coarse(g, grid, places, shown)
  if not grid then return g end
  local out = {material = g.material, two = g.two, pos = {}, normal = {}, uv = {}, uv2 = {}, index = {}, points = 0}
  local cube, of, where, far, uv2 = {}, {}, {}, uvFar(grid), g.uv2 or g.uv
  places = places or {}
  local taken = places.taken or {} -- two triangles in one place would flicker: only the first one stays
  places.taken, places.count = taken, places.count or 0
  for i = 0, g.points - 1 do
    local n = i * 3
    local k = cubeOf(g.pos[n + 1], g.pos[n + 2], g.pos[n + 3], g.normal[n + 1], g.normal[n + 2], g.normal[n + 3], grid)
    local u1, v1, u2, v2 = g.uv[i * 2 + 1], g.uv[i * 2 + 2], uv2[i * 2 + 1], uv2[i * 2 + 2]
    local mine = cube[k]
    while mine and not (near2(out.uv, mine, u1, v1, far) and near2(out.uv2, mine, u2, v2, far)) do mine = cube[-1 - mine] end
    if not mine then
      mine = out.points
      cube[-1 - mine], cube[k], out.points = cube[k], mine, mine + 1
      local spot = floor(k / 8)
      local p = places[spot]
      if not p then
        places.count = places.count + 1
        p = {g.pos[n + 1], g.pos[n + 2], g.pos[n + 3], places.count}
        places[spot] = p
      end
      where[mine] = p[4]
      for j = 1, 3 do out.pos[mine * 3 + j], out.normal[mine * 3 + j] = p[j], g.normal[n + j] end
      out.uv[mine * 2 + 1], out.uv[mine * 2 + 2], out.uv2[mine * 2 + 1], out.uv2[mine * 2 + 2] = u1, v1, u2, v2
    end
    of[i] = mine
  end
  for k = 1, #g.index, 3 do
    local a, b, c = of[g.index[k]], of[g.index[k + 1]], of[g.index[k + 2]]
    local x, y, z = where[a], where[b], where[c]
    if x ~= y and y ~= z and x ~= z and (not shown or shown[(k + 2) / 3]) then
      if y < x and y < z then x, y, z = y, z, x elseif z < x and z < y then x, y, z = z, x, y end
      local key = (x * 65536 + y) * 65536 + z
      if not taken[key] then
        taken[key] = true
        local n = #out.index
        out.index[n + 1], out.index[n + 2], out.index[n + 3] = a, b, c
      end
    end
  end
  return out
end
M.coarse = coarse

-- Which triangles can be seen from outside at all? A car has a lot right behind its skin: the frames of the doors, the back of the grille, the housing of
-- the lamps. In the coarse steps that would lie in the same place as the paint, and the car would have black patches. Looks at it from 13 sides.
-- Returns for each group a list: number of the triangle -> true. Windows hide nothing
local CELL, DEEP = 0.025, 0.03
function M.visible(shape)
  local out = {}
  for i = 1, #shape.order do out[i] = {} end
  local views = {{0, 0, 1}}
  for k = 0, 7 do
    local a = (k + 0.5) * math.pi / 4
    views[#views + 1] = {math.cos(a) * 0.98, math.sin(a) * 0.98, 0.17}
    if k % 2 == 0 then views[#views + 1] = {math.cos(a - math.pi / 8) * 0.8, math.sin(a - math.pi / 8) * 0.8, 0.6} end
  end
  local depth = {}
  for _, w in ipairs(views) do
    local wx, wy, wz = w[1], w[2], w[3]
    local rx, ry = -wy, wx -- to the right of the picture
    local l = sqrt(rx * rx + ry * ry)
    if l < 0.01 then rx, ry = 1, 0 else rx, ry = rx / l, ry / l end
    local ux, uy, uz = -wz * ry, wz * rx, wx * ry - wy * rx -- and up
    local N = 512
    for i = 1, N * N do depth[i] = -1e9 end
    for pass = 1, 2 do
      for n, g in ipairs(shape.order) do
        local glass = g.inside or g.material:lower():find('glass', 1, true)
        if pass == 2 or not glass then
          local p, q, index, mine = g.pos, g.normal, g.index, out[n]
          for k = 1, #index, 3 do
            local a, b, c = index[k] * 3, index[k + 1] * 3, index[k + 2] * 3
            if pass == 1 then
              local ax, ay, ad = (p[a + 1] * rx + p[a + 2] * ry) / CELL + 256, (p[a + 1] * ux + p[a + 2] * uy + p[a + 3] * uz) / CELL + 256, p[a + 1] * wx + p[a + 2] * wy + p[a + 3] * wz
              local bx, by, bd = (p[b + 1] * rx + p[b + 2] * ry) / CELL + 256, (p[b + 1] * ux + p[b + 2] * uy + p[b + 3] * uz) / CELL + 256, p[b + 1] * wx + p[b + 2] * wy + p[b + 3] * wz
              local cx, cy, cd = (p[c + 1] * rx + p[c + 2] * ry) / CELL + 256, (p[c + 1] * ux + p[c + 2] * uy + p[c + 3] * uz) / CELL + 256, p[c + 1] * wx + p[c + 2] * wy + p[c + 3] * wz
              local area = (bx - ax) * (cy - ay) - (cx - ax) * (by - ay)
              if abs(area) > 1e-6 then
                for y = max(0, floor(min(ay, by, cy))), min(N - 1, floor(max(ay, by, cy))) do
                  for x = max(0, floor(min(ax, bx, cx))), min(N - 1, floor(max(ax, bx, cx))) do
                    local s = ((x + 0.5 - ax) * (cy - ay) - (cx - ax) * (y + 0.5 - ay)) / area
                    local t = ((bx - ax) * (y + 0.5 - ay) - (x + 0.5 - ax) * (by - ay)) / area
                    if s >= 0 and t >= 0 and s + t <= 1 then
                      local d, at = ad + (bd - ad) * s + (cd - ad) * t, y * N + x + 1
                      if d > depth[at] then depth[at] = d end
                    end
                  end
                end
              end
            elseif not mine[(k + 2) / 3] and (q[a + 1] + q[b + 1] + q[c + 1]) * wx + (q[a + 2] + q[b + 2] + q[c + 2]) * wy + (q[a + 3] + q[b + 3] + q[c + 3]) * wz > 0.3 then
              local x, y, z = (p[a + 1] + p[b + 1] + p[c + 1]) / 3, (p[a + 2] + p[b + 2] + p[c + 2]) / 3, (p[a + 3] + p[b + 3] + p[c + 3]) / 3
              local px, py = floor((x * rx + y * ry) / CELL + 256), floor((x * ux + y * uy + z * uz) / CELL + 256)
              if px < 0 or py < 0 or px >= N or py >= N or x * wx + y * wy + z * wz > depth[py * N + px + 1] - DEEP then mine[(k + 2) / 3] = true end
            end
          end
        end
      end
    end
  end
  return out
end

local function numbers(list, how)
  local out = {}
  for i = 1, #list do out[i] = format(how, list[i]) end
  return concat(out, ' ')
end

local function source(id, what, list, stride, how)
  local names = stride == 3 and {'X', 'Y', 'Z'} or {'S', 'T'}
  local params = {}
  for i, n in ipairs(names) do params[i] = '<param name="' .. n .. '" type="float"/>' end
  return format('<source id="%s-%s"><float_array id="%s-%s-list" count="%d">%s</float_array><technique_common><accessor source="#%s-%s-list" count="%d" stride="%d">%s</accessor></technique_common></source>\n',
    id, what, id, what, #list, numbers(list, how), id, what, #list / stride, stride, concat(params))
end

-- the model file. rename(material) = under which name the copy uses it
-- bigger: how much bigger than it is the game takes everything for, a setting of the player (Mesh quality: 0.5 to 2). Without it the finest step was
-- drawn at twice the distance on the highest setting
function M.text(shape, rename, bigger)
  local function pixels(size) return max(1, floor(size * (bigger or 1) + 0.5)) end
  local meshes, nodes, materials, effects, known = {}, {}, {}, {}, {}
  local counts, seen = {}, M.visible(shape)
  for l, level in ipairs(shape.big and M.LEVELS_BIG or M.LEVELS) do
    counts[l] = 0
    local places, wheels, coarser, sum = {}, {}, {}, 0
    for i, whole in ipairs(shape.order) do
      coarser[i] = not (level.plain and any(whole.material:lower(), DETAILS)) and not (whole.inside and level.grid) and coarse(whole, level.grid and level.grid * (whole.wheel and 0.5 or 1), whole.wheel and wheels or places, not whole.wheel and seen[i])
      sum = sum + (coarser[i] and #coarser[i].index or 0)
    end
    for i, whole in ipairs(shape.order) do
      local g, name = coarser[i], whole.material:lower()
      if g and #g.index > 0 and (not level.least or #g.index >= sum * level.least or name:find('windshield', 1, true) or name:find('light', 1, true) and not name:find('glass', 1, true)) then
        counts[l] = counts[l] + #g.index / 3
        local material = rename and rename(g.material) or g.material
        local id = format('part%d_%s', i, level.name)
        if not known[material] then
          known[material] = true
          effects[#effects + 1] = format('<effect id="%s-effect"><profile_COMMON><technique sid="common"><phong/></technique></profile_COMMON></effect>', material)
          materials[#materials + 1] = format('<material id="%s" name="%s"><instance_effect url="#%s-effect"/></material>', material, material, material)
        end
        meshes[#meshes + 1] = concat({format('<geometry id="%s" name="%s"><mesh>\n', id, id),
          source(id, 'pos', g.pos, 3, '%.3f'), source(id, 'normal', g.normal, 3, '%.2f'), source(id, 'uv', g.uv, 2, '%.4f'), g.two and source(id, 'uv2', g.uv2, 2, '%.4f') or '',
          format('<vertices id="%s-points"><input semantic="POSITION" source="#%s-pos"/></vertices>\n', id, id),
          format('<triangles material="%s" count="%d"><input semantic="VERTEX" source="#%s-points" offset="0"/><input semantic="NORMAL" source="#%s-normal" offset="0"/><input semantic="TEXCOORD" source="#%s-uv" offset="0" set="0"/>%s<p>',
            material, #g.index / 3, id, id, id, g.two and format('<input semantic="TEXCOORD" source="#%s-uv2" offset="0" set="1"/>', id) or ''), concat(g.index, ' '), '</p></triangles></mesh></geometry>\n'})
        nodes[#nodes + 1] = format('<node id="%s" name="%s"><instance_geometry url="#%s"><bind_material><technique_common><instance_material symbol="%s" target="#%s"><bind_vertex_input semantic="UVMap" input_semantic="TEXCOORD" input_set="0"/>%s</instance_material></technique_common></bind_material></instance_geometry></node>\n',
          nodeName(i, pixels(level.size)), nodeName(i, pixels(level.size)), id, material, material, g.two and '<bind_vertex_input semantic="UVMap2" input_semantic="TEXCOORD" input_set="1"/>' or '')
      end
    end
  end
  return concat({'<?xml version="1.0" encoding="utf-8"?>\n<COLLADA xmlns="http://www.collada.org/2005/11/COLLADASchema" version="1.4.1">\n',
    '<asset><unit name="meter" meter="1"/><up_axis>Z_UP</up_axis></asset>\n',
    '<library_effects>', concat(effects), '</library_effects>\n<library_materials>', concat(materials), '</library_materials>\n',
    '<library_geometries>', concat(meshes), '</library_geometries>\n',
    '<library_visual_scenes><visual_scene id="scene" name="scene"><node id="base00" name="base00"><node id="start01" name="start01">\n',
    concat(nodes), '</node>', format('<node id="nulldetail%d" name="nulldetail%d"/>', pixels(M.NOTHING), pixels(M.NOTHING)),
    '</node></visual_scene></library_visual_scenes>\n<scene><instance_visual_scene url="#scene"/></scene></COLLADA>\n'}), counts
end

return M
