-- What fuel costs and how the filling goes. The burning itself happens in the car, see vehicle beamforspeed/car.lua.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

local M = {}

local min, max, ceil = math.min, math.max, math.ceil

M.MINUTES = 28                    -- of hard driving with a full tank
M.LITRE, M.KWH = 1.6, 0.45        -- dollars
M.MJ_LITRE, M.MJ_KWH = 32, 3.6
M.FILL = 9                        -- s from empty to full: slow enough to stop where one wants to
M.LOW, M.VERY_LOW = 0.2, 0.08     -- the display warns
M.CAN, M.CAN_TIME, M.CAN_FEE = 0.1, 6, 60 -- help beside the road: a tenth of the tank, s it takes, dollars on top

-- dollars for a whole tank with so many MJ
function M.tankPrice(mj, electric) return (mj or 0) / (electric and M.MJ_KWH or M.MJ_LITRE) * (electric and M.KWH or M.LITRE) end

-- how many litres (or kWh) a part of the tank is
function M.litres(part, mj, electric) return part * (mj or 0) / (electric and M.MJ_KWH or M.MJ_LITRE) end

-- what filling it up costs now
function M.price(full, mj, electric) return ceil((1 - max(0, min(1, full))) * M.tankPrice(mj, electric)) end

-- One moment at the pump: how much goes in and what that costs, never more than there is room or money for.
function M.pour(full, mj, electric, money, dt)
  local add = min(dt / M.FILL, 1 - full)
  if add <= 0 then return 0, 0 end
  local whole = M.tankPrice(mj, electric)
  local cost = add * whole
  if cost > money then add, cost = whole > 0 and max(0, money) / whole or add, max(0, money) end
  return add, cost
end

function M.warning(full) return full <= 0.001 and 'empty' or full <= M.VERY_LOW and 'very low' or full <= M.LOW and 'low' or nil end

return M
