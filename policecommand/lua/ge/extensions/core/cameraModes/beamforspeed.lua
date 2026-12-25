-- What the nitrous does to the picture: a wider view and a slight shake, on top of whatever camera is used.
-- The game runs every camera file in this folder that has a runningOrder. Without Beam for Speed, or without nitrous, it changes nothing.

local C = {}
C.__index = C

local WIDER, SHAKE = 11, 0.0022 -- degrees, rad

function C:init()
  self.isGlobal, self.isFilter, self.hidden = true, true, true
  self.runningOrder = 0.4 -- after the change from one camera to another, before the picture is made
  self.time = 0
end

function C:update(data)
  local mode = rawget(_G, 'beamforspeed_main')
  local push = mode and mode.camera and mode.camera.push or 0
  if push < 0.01 or data.openxrSessionRunning then return true end
  self.time = self.time + data.dt
  local t, a = self.time, SHAKE * push
  data.res.fov = math.min(130, data.res.fov + WIDER * push)
  data.res.rot = data.res.rot * quatFromEuler(a * math.sin(t * 61), a * 0.5 * math.sin(t * 47 + 1), a * 0.8 * math.sin(t * 53 + 2))
  return true
end

-- the same ending as in every camera of the game
return function(...)
  local o = ... or {}
  setmetatable(o, C)
  o:init()
  return o
end
