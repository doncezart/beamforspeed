-- The panel beside a racer's car: what his car can do against the player's own, which race it shall be, and the key that asks him.
-- It is drawn by the display (BeamForSpeedHud/hud.js). From here comes when it is there (M.interest), what stands on it (M.fields, with the messages) and
-- where his car is in the picture (M.place, right before every picture, together with the place of the player's car: cockpit.lua).
-- No drawing here. The sums and the rules can be tested outside BeamNG: dev_tests/carcard_test.lua

local M = {}

local floor, max, min, sqrt, tan = math.floor, math.max, math.min, math.sqrt, math.tan

local USUAL = 1400                        -- kg of a car nobody knows the weight of
-- When the panel comes: the player is near, goes the same way and has come to about his speed, for a moment. It goes later than it comes, so it never flickers
M.COMES = {far = 60, diff = 32 / 3.6, time = 0.25}  -- m between the two cars, m/s, s
M.GOES = {far = 75, diff = 48 / 3.6, time = 0.8}   -- further away than this it is gone at once; faster or slower than him for so long: gone too

---------------------------------------------------------------------------------------------------
-- What a car can do, from its power and weight: the same sums for everybody, so the two cards can be compared
---------------------------------------------------------------------------------------------------

-- ratio: hp per tonne, weight: kg. Returns {hp, weight, top = km/h, sprint = s to 100 km/h}
function M.stats(ratio, weight)
  weight = weight or USUAL
  local hp = ratio * weight / 1000
  local watts = max(1, hp * 745.7 * 0.85)
  local v, t = 0, 0
  while v < 27.78 and t < 30 do
    v = v + max(0.05, min(6.2, watts * 0.8 / (weight * max(4, v))) - 0.12 - 0.0003 * v * v) * 0.05
    t = t + 0.05
  end
  local top = 100 -- m/s where the air and the tyres take all of the power
  for _ = 1, 6 do local need = 0.46 * top ^ 3 + 0.13 * weight * top top = top - (need - watts) / (1.38 * top * top + 0.13 * weight) end
  return {hp = floor(hp + 0.5), weight = floor(weight / 10 + 0.5) * 10, top = floor(top * 3.6 + 0.5), sprint = floor(t * 10 + 0.5) / 10}
end

local weights = {}
function M.weight(folder, config) -- kg from the info file of the game, nil: nobody knows
  if not folder or not config then return end
  local path = string.format('/vehicles/%s/info_%s.json', folder, tostring(config):match('([^/]+)%.pc$') or tostring(config))
  if weights[path] == nil then
    local ok, info = pcall(function() return jsonReadFile(path) end)
    weights[path] = ok and type(info) == 'table' and tonumber(info.Weight) or false
  end
  return weights[path] or nil
end

---------------------------------------------------------------------------------------------------
-- When it is there
---------------------------------------------------------------------------------------------------

-- s: a table it remembers things in, {on, key, time}. key: his, nil = there is nobody (or no time for him). far: m between the two, diff: m/s between their speeds,
-- same: they go about the same way. Returns the key while the player shows interest in him, else false
function M.interest(s, dt, key, far, diff, same)
  if key == nil or key ~= s.key then s.key, s.on, s.time = key, false, 0 end
  if key == nil then return false end
  diff = math.abs(diff)
  if not s.on then
    local C = M.COMES
    s.time = far <= C.far and same and diff <= C.diff and s.time + dt or 0
    if s.time >= C.time then s.on, s.time = true, 0 end
  else
    local G = M.GOES
    s.time = (not same or diff > G.diff) and s.time + dt or 0
    if far > G.far or s.time >= G.time then s.on, s.time = false, 0 end
  end
  return s.on and key or false
end

---------------------------------------------------------------------------------------------------
-- What stands on it and where
---------------------------------------------------------------------------------------------------

local now, alive = nil, 0                 -- the card, and for how many pictures it is there without being said again
local seen = {}                           -- what the display gets
local canvas, viewW, viewH, viewIn = nil, 0, 0, 0
local center = vec3()

-- Every frame: c = {key, id or x y z, title, tag, stats, mine = stats of the player's car or nil, go, goKey, kind, kindKey}, nil = no panel
function M.set(c)
  now, alive = c, c and 4 or 0
end

function M.sees(k) return now ~= nil and now.key == k end -- its panel is there: nobody has to say the same a second time

function M.fields() -- for the message of the display, or nil
  local c = now
  if not c then return end
  seen.id, seen.name, seen.style, seen.his, seen.mine = tostring(c.key), c.title or 'Racer', c.tag, c.stats, c.mine
  seen.go, seen.goKey, seen.kind, seen.kindKey, seen.dare = c.go, c.goKey, c.kind, c.kindKey, c.dare
  return seen
end

local function above(c) -- a place on the roof
  if c.id and be:getObjectByID(c.id) then
    local x, y, z = be:getObjectOOBBCenterXYZ(c.id)
    local ax, ay, az = be:getObjectOOBBHalfAxisXYZ(c.id, 2)
    if x and az then center:set(x, y, z + sqrt(ax * ax + ay * ay + az * az) + 0.12) return end
  end
  center:set(c.x, c.y, c.z + 1.55)
end

local function view() -- how big the picture is: asked now and then
  viewIn = viewIn - 1
  if viewIn > 0 and viewW > 0 then return end
  viewIn = 60
  canvas = canvas or scenetree and scenetree.findObject and scenetree.findObject('Canvas')
  if canvas and canvas.getWindowClientSizeXY then viewW, viewH = canvas:getWindowClientSizeXY() end
  if (not viewW or viewW <= 0) and ui_imgui then local v = ui_imgui.GetMainViewport() viewW, viewH = v.Size.x, v.Size.y end
  viewW, viewH = viewW or 0, viewH or 0
end

-- Right before the picture is drawn. Returns how it is to be seen (1 = there, 2 = he is out of the picture to the left, 3 = to the right), the place of his roof
-- in parts of the picture (0..1 from the left and from the top) and how far away he is. nil: no panel.
-- The sums are the ones of the game itself: core/vehicleTriggers.lua, worldPosToScreenPercent01
function M.place()
  local c = now
  if not c then return end
  alive = alive - 1
  if alive <= 0 then now = nil return end -- nobody says it any more (a menu, a garage)
  local pos, turn, fov = core_camera.getPosition(), core_camera.getQuat(), core_camera.getFovRad()
  view()
  if not pos or not turn or not fov or fov <= 0 or viewW <= 0 or viewH <= 0 then return end
  above(c)
  local fwd, up, right = turn * vec3(0, 1, 0), turn * vec3(0, 0, 1), turn * vec3(1, 0, 0)
  local rx, ry, rz = center.x - pos.x, center.y - pos.y, center.z - pos.z
  local deep, side, high = rx * fwd.x + ry * fwd.y + rz * fwd.z, rx * right.x + ry * right.y + rz * right.z, rx * up.x + ry * up.y + rz * up.z
  local far, half = sqrt(rx * rx + ry * ry + rz * rz), tan(fov * 0.5)
  if deep > 1.5 then
    local x, y = (1 + side / (deep * half * viewW / viewH)) * 0.5, (1 - high / (deep * half)) * 0.5
    if x > 0.01 and x < 0.99 and y > -0.1 and y < 1 then return 1, x, y, far end
  end
  return side < 0 and 2 or 3, side < 0 and 0 or 1, 0.4, far
end

return M
