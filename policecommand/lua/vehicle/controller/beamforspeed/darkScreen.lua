-- Stands in for a dashboard that is drawn by a web page (see beamforspeed/lib/screens.lua). Every such page is a web browser of its own with
-- about 200 MB, and nobody looks at the dashboards of the police and the traffic. Sits the player in the car, the real one takes over.
local M = {}
M.type = 'auxiliary'
M.defaultOrder = 100000

local wait = 1

local function wake()
  M.updateGFX = nop
  local name, data = M.name, M.data or {}
  local file = data.bfsScreen
  if not file then return end
  data.bfsScreen, data.fileName = nil, file
  controller.unloadControllerExternal(name)
  controller.loadControllerExternal(file, name, data)
end

local asked = false
local function updateGFX(dt)
  if asked then return end
  wait = wait - dt
  if wait > 0 then return end
  wait = 1
  if playerInfo.anyPlayerSeated then
    asked = true
    obj:queueLuaCommand(string.format('local c = controller.getController(%q) if c and c.wake then c.wake() end', M.name)) -- not while the game goes through its list of controllers
  end
end

local function init(data) M.data = data end

M.init, M.initSecondStage, M.reset, M.updateGFX, M.wake = init, nop, nop, updateGFX, wake
M.setParameters, M.displayPopupMessage, M.clearPopupMessage, M.clearAllPopupMessages = nop, nop, nop, nop -- what others ask of a dashboard

return M
