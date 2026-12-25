-- Dashboards that are drawn by a web page cost a web browser each: about 200 MB of memory and a picture 25 times a second. With 30 cars of the police
-- and the traffic that was 6 GB (24 Dec 2026). So those cars get a stand-in, controller/beamforspeed/darkScreen.lua. Cars the player chose keep theirs.
local M = {} -- the order for it: additionalVehicleData = {beamforspeedNoScreen = true} for spawnNewVehicle

M.STANDIN = 'beamforspeed/darkScreen'

function M.isScreen(file)
  return file == 'beamNavigator' or file == 'gauges/genericGauges' or file == 'gauges/analogOdometer' or file:find('^%a+Gauges$') ~= nil
end

-- car: what the game has read of it so far, config: how it was ordered. Called by the game, see main.lua. Returns how many screens went dark
function M.strip(car, config)
  local mark = type(config) == 'table' and config.additionalVehicleData
  if type(mark) ~= 'table' or not mark.beamforspeedNoScreen or type(car) ~= 'table' or type(car.controller) ~= 'table' then return 0 end
  local list, n = {}, 0
  for k, row in pairs(car.controller) do
    if type(row) == 'table' and type(row.fileName) == 'string' and M.isScreen(row.fileName) then
      local copy = {} -- the row may belong to the game's memory of this kind of car: the player's own would go dark too
      for key, value in pairs(row) do copy[key] = value end
      copy.name = row.name or row.fileName
      copy.bfsScreen, copy.fileName = row.fileName, M.STANDIN
      list[k], n = copy, n + 1
    else
      list[k] = row
    end
  end
  if n > 0 then car.controller = list end
  return n
end

return M
