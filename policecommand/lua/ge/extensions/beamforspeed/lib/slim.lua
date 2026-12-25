-- Cars nobody sits in, made light: what cannot be seen from outside is not loaded. A police car has about 180 pieces of body and 20 to 120 moving ones, more
-- than half of them arms, springs, belts, hoses and pulleys, and each is drawn on its own, again for every shadow. Only pictures are left out: weight,
-- strength, engine and suspension are calculated as before.
-- The order for it is the one of screens.lua: additionalVehicleData = {beamforspeedNoScreen = true} for spawnNewVehicle, with beamforspeedClosed = true for
-- the cars nobody can get into
local M = {}
local min = math.min

-- never seen from outside, unless the bonnet is gone
local UNDER = {'_airbox', '_airfilter', '_radfan', 'radiator_fan', 'radiator_pipes', '_ac_unit', '_ac_belt', '_ac_pump', '_belt', '_pulley', '_accessor', '_hose', 'sensor_wire', '_oilcap', '_starter', '_alternator',
  '_exhaust_header', '_exhaust_manifold', '_exhaust_shield', '_heatshield', '_header_l', '_header_r', '_transmission', '_transfercase', '_differential', '_diff_', '_halfshaft', '_driveshaft', '_lowerarm', '_upperarm', '_shock', '_strut', '_spring',
  '_swaybar', '_tierod', '_toelink', '_trailingarm', '_steering_rack', '_steeringrack', '_steeringboot', '_subframe', '_fueltank', '_watertank', '_engine_mounts', '_engbay_stuff', '_intake_pipe', '_intake_na_pipe', '_hoodlatch', '_plastic_cover', '_coilover', '_radhose', 'steeringshaft', '_frontshaft', '_diff$', '_hub_link', '_hub_spindle', '_enginemounts', '_engbaycrap', '_shockmount', '_fuel_tank_', '_fuel_pipe', '_airduct', 'fuelfillerpipe', '_coolantlines'}
-- inside, too small to be made out through the glass. For cars nobody can get into
local INSIDE = {'needle', 'pedal', 'stalk', 'button', 'shifter', 'parkingbrake', 'handbrake', 'laptop_mount', '_dash_key', 'steering_column', 'headliner_lamp', '_gauges', 'gps_screen', 'gauges_screen', '_trunk_interior', 'glass_.*_int$', 'glass_int$', 'backlight_int$'}
-- outside after all, or made of light
local KEEP = {'light', 'lamp', 'glass_[lrf]', 'bumper', 'fender', 'hood', 'scoop', 'wing', 'spoiler', 'grille', 'wheel_', 'tire', 'roof', 'trunklid', 'enginelid', '_lid', 'cover', 'cage', 'strutbar', 'skirt', 'panel'}

local function find(name, list) for i = 1, #list do if name:find(list[i]) then return true end end return false end

function M.useless(mesh, closed) -- closed: nobody can get into it
  if type(mesh) ~= 'string' or mesh == 'SPOTLIGHT' or mesh == 'POINTLIGHT' then return false end
  local name = mesh:lower()
  if closed and find(name, INSIDE) then return true end
  if name:find('_hoodlatch') or name:find('_plastic_cover') then return true end
  return find(name, UNDER) and not find(name, KEEP)
end

-- the list of the game starts at 0 and has no holes
local function thin(list, closed)
  if type(list) ~= 'table' then return list, 0 end
  local out, n, gone, last = {}, 0, 0, -1
  for k in pairs(list) do if type(k) ~= 'number' then return list, 0 elseif k > last then last = k end end
  for i = 0, last do
    local row = list[i]
    if type(row) == 'table' then
      if M.useless(row.mesh, closed) then gone = gone + 1 else out[n], n = row, n + 1 end
    end
  end
  if n == 0 or gone == 0 then return list, 0 end
  return out, gone
end

-- A police car has 45 to 108 lamps that really light up the road, most of them side by side in the bar on its roof; a normal car has 5. Every one is calculated
-- in every frame. One for each part of the bar is left and shines for its neighbours, and two of every other kind. What glows on the car itself is not a lamp
-- but its glass, so the bar looks as before. None of them throws shadows: the shadow of a headlight is another picture of everything around it.
local BAR = {'lightbar', 'beacon', 'flasher', 'strobe'}
local MOST, BRIGHTER = 2, 2.2

local function isLamp(row) return type(row) == 'table' and (row.mesh == 'SPOTLIGHT' or row.mesh == 'POINTLIGHT') end

local function lamps(car)
  local list = car.props
  if type(list) ~= 'table' then return 0 end
  local kinds, order, last = {}, {}, -1
  for k in pairs(list) do if type(k) ~= 'number' then return 0 elseif k > last then last = k end end
  for i = 0, last do
    local row = list[i]
    if isLamp(row) and row.disable ~= true then
      local kind = tostring(row.func)
      if not kinds[kind] then kinds[kind] = {} order[#order + 1] = kind end
      table.insert(kinds[kind], i)
    end
  end
  local stays, all = {}, 0
  for n, kind in ipairs(order) do
    local at = kinds[kind]
    local bar = find(kind:lower(), BAR) and not kind:lower():find('beaconspin')
    all = all + #at
    if bar then stays[n % 2 == 1 and at[1] or at[#at]] = #at -- they look forward and back in turn
    else for i = 1, min(MOST, #at) do stays[i == 1 and at[1] or at[#at]] = #at / min(MOST, #at) end end
  end
  local out, n, left = {}, 0, 0
  for i = 0, last do
    local row = list[i]
    if type(row) == 'table' and (not isLamp(row) or stays[i]) then
      if isLamp(row) then
        local copy = {} -- the row may belong to the game's memory of this kind of car
        for key, value in pairs(row) do copy[key] = value end
        copy.lightCastShadows = false
        local more = min(BRIGHTER, stays[i])
        for _, key in ipairs({'lightBrightness', 'lightIntensityCd', 'lightIntensityLm'}) do if type(copy[key]) == 'number' then copy[key] = copy[key] * more end end
        row, left = copy, left + 1
      end
      out[n], n = row, n + 1
    end
  end
  car.props = out
  return all - left, all
end

-- car: what the game has read of it, config: how it was ordered. Called by the game, see main.lua. Returns how many pieces it does not load, and how many
-- of its lamps
function M.strip(car, config)
  local mark = type(config) == 'table' and config.additionalVehicleData
  if type(mark) ~= 'table' or not mark.beamforspeedNoScreen or type(car) ~= 'table' then return 0 end
  local closed, a, b = mark.beamforspeedClosed == true, nil, nil
  car.flexbodies, a = thin(car.flexbodies, closed)
  car.props, b = thin(car.props, closed)
  if closed then car.mirrors = nil end -- each would be a camera of its own
  local dark, all = lamps(car)
  return a + b, dark, all
end

return M
