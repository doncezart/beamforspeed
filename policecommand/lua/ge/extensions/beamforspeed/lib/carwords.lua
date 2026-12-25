-- What the police say about a car: "White sports coupe, 156 in an 80 zone, in pursuit".
-- Plain words only and no game calls, so it can be tested outside BeamNG.

local M = {}

local max, min = math.max, math.min

-- the plain name of a paint. r, g, b: 0..1
function M.colour(r, g, b)
  r, g, b = tonumber(r), tonumber(g), tonumber(b)
  if not (r and g and b) then return end
  local high, low = max(r, g, b), min(r, g, b)
  local c = high - low
  if high < 0.05 then return 'black' end
  if c < 0.05 or c / high < 0.18 then return high < 0.08 and 'black' or high < 0.35 and 'grey' or high < 0.7 and 'silver' or 'white' end
  local hue = high == r and (g - b) / c % 6 or high == g and (b - r) / c + 2 or (r - g) / c + 4
  hue = hue * 60
  if hue >= 20 and hue < 60 and c / high < 0.4 and high > 0.45 then return 'beige' end
  local name = (hue < 12 or hue >= 340) and 'red' or hue < 38 and (high < 0.4 and 'brown' or 'orange') or hue < 68 and 'yellow' or hue < 165 and 'green' or hue < 195 and 'turquoise'
    or hue < 255 and 'blue' or hue < 292 and 'purple' or 'pink'
  return high < 0.27 and (name == 'red' or name == 'green' or name == 'blue') and 'dark ' .. name or name
end

local BODY = {coupe = 'coupe', sedan = 'saloon', hatchback = 'hatchback', liftback = 'hatchback', wagon = 'estate', ['shooting brake'] = 'coupe', suv = 'SUV', pickup = 'pickup', van = 'van', minivan = 'minivan',
  buggy = 'buggy', atv = 'quad bike', roadster = 'roadster', convertible = 'convertible', limousine = 'limousine', bus = 'bus', ambulance = 'ambulance', armored = 'armoured truck'}
M.SPORTS = 170 -- hp per tonne: from here on a coupe is a sports coupe

-- body, kind: "Body Style" and "Type" of the game's car list, may be missing. ratio: hp per tonne or nil
function M.body(body, kind, ratio)
  body = type(body) == 'string' and body:lower():gsub('^%s+', ''):gsub('%s+$', '') or ''
  local name = BODY[body] or (body:find('truck', 1, true) or kind == 'Truck' or kind == 'Heavy Machinery') and 'truck' or 'car'
  if (ratio or 0) >= M.SPORTS and (name == 'coupe' or name == 'car') then name = 'sports ' .. name end
  return name
end

function M.describe(colour, body) return (colour and colour .. ' ' or '') .. (body or 'car') end

local function first(text) return (text:gsub('^%l', string.upper)) end
local WHY = {['They recognised your car'] = 'known to the police', ['Known car'] = 'known to the police', ['A driver was hit'] = 'hit another driver', ['A bad crash'] = 'hit another driver', ['Somebody saw a bad crash'] = 'seen in a bad crash',
  ['Hit and run'] = 'hit and run', ['a call'] = 'reported by a caller', ['Revving at the police'] = 'provoking a patrol', ['You asked for it'] = false, ['Drove on the wrong side'] = 'on the wrong side of the road'}

-- the reason in the words of the radio, or nil
function M.reason(why)
  if type(why) ~= 'string' or why == '' then return end
  if WHY[why] ~= nil then return WHY[why] or nil end
  local speed = why:match('^Speeding: (.+)$')
  if speed then return speed end
  local what = why:match('^Robbery: (.+)$')
  if what then return 'robbery of a ' .. what end
  return (why:gsub('^%u', string.lower))
end

-- the first line of a pursuit
function M.pursuit(car, why)
  local reason = M.reason(why)
  return first((car or 'car') .. (reason and ', ' .. reason or '') .. ', in pursuit')
end

-- somebody has seen or suffered something while they were looking for him. by: 'driver', 'witness' or 'patrol'
function M.report(car, what, by)
  return string.format('%s, %s. Nearest units, respond', by == 'patrol' and 'Patrol reports a ' .. (car or 'car') or 'Caller reports a ' .. (car or 'car'), M.reason(what) or 'seen here')
end

return M
