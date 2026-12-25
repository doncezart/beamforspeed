-- Two things the display needs from the player's car. The switches next to the speedometer (ESC, ABS, 4WD, differentials ...): the car itself says what it
-- has and how it stands (vehicle beamforspeed/controls.lua), here is which one is picked and what the two keys do. And where the car is, with every picture.
-- Part of beamforspeed_main, which hands it on as beamforspeed_main.cockpit.

local cards = require('/lua/ge/extensions/beamforspeed/carcard')

local M = {}

local HELLO = 2 -- s between two words to the car. A car that was built anew has forgotten everything: then it is loaded again

local car, list, picked, helloIn, wait, known = nil, {}, nil, 0, 0, false
local keys = {}
local pose, POSE = {}, 'BeamForSpeedPose'

local function command(text)
  local veh = car and getObjectByID(car)
  if veh then veh:queueLuaCommand(text) end
end

local function choose() -- the picked one is still there, or else the first one
  for i, c in ipairs(list) do if c.id == picked then return i end end
  picked = list[1] and list[1].id or nil
  return list[1] and 1 or nil
end

function M.start() car, list, picked, helloIn, wait, known = nil, {}, nil, 0, 0, false end

function M.stop()
  command('if beamforspeed_controls then extensions.unload("beamforspeed_controls") end')
  car, list, known = nil, {}, false
end

-- id: the car the player sits in, or nil
function M.update(dtReal, id)
  if id ~= car then
    command('if beamforspeed_controls then extensions.unload("beamforspeed_controls") end')
    car, list, helloIn, known = id, {}, 0, false
  end
  helloIn = helloIn - dtReal
  if car and helloIn <= 0 then
    helloIn = HELLO
    command(string.format('if not beamforspeed_controls then extensions.load("beamforspeed_controls") end if beamforspeed_controls then beamforspeed_controls.hello(%s) end', tostring(not known)))
  end
end

-- the car says what it has: {{id, name, state, tone}, ...}
function M.heard(id, said)
  if id ~= car then return end
  list, known = type(said) == 'table' and said or {}, true
  choose()
end

function M.next()
  local at = choose()
  if at then picked = list[at % #list + 1].id end
  return at ~= nil
end

function M.use()
  if not choose() then return false end
  command(string.format('if beamforspeed_controls then beamforspeed_controls.next(%q) end', picked))
  return true
end

-- puts what the display needs into its message
function M.fields(hud)
  choose()
  for _, c in ipairs(list) do c.pick = c.id == picked end
  hud.controls = list
  wait = wait - 1
  if wait <= 0 then -- as the player has set it, looked up now and then
    wait = 30
    local keyOf = core_input_bindings and core_input_bindings.getControlForAction
    keys.use, keys.next = keyOf and keyOf('beamforspeed_control') or ']', keyOf and keyOf('beamforspeed_nextControl') or '['
  end
  hud.controlsKey, hud.controlsNextKey = keys.use, keys.next
  hud.card = cards.fields() -- the panel beside a racer's car
end

-- Right before the picture is drawn: [clock, x, y, heading, camera, vx, vy]. The big messages come 15 times a second, and that is too few for a map that
-- turns with the car. x, y = the middle of the car, like everything else on the map.
-- While there is a panel beside a racer's car, four more: how, x, y, m, see M.place in carcard.lua
function M.pose(id)
  local veh = id and getObjectByID(id)
  if not veh then return end
  local c = veh:getSpawnWorldOOBB():getCenter()
  local dx, dy = veh:getDirectionVectorXYZ()
  local vx, vy = veh:getVelocityXYZ()
  local f = core_camera and core_camera.getForward and core_camera.getForward()
  local h = math.atan2(dx, dy)
  local look = f and math.atan2(f.x, f.y) or h
  local how, sx, sy, far = cards.place()
  if pose[2] == c.x and pose[3] == c.y and pose[4] == h and pose[5] == look and pose[8] == how and pose[9] == sx and pose[10] == sy then return end -- nothing moves, or the game stands still
  pose[1], pose[2], pose[3], pose[4], pose[5], pose[6], pose[7] = os.clock(), c.x, c.y, h, look, vx, vy
  pose[8], pose[9], pose[10], pose[11] = how, sx, sy, far
  guihooks.trigger(POSE, pose)
end

return M
