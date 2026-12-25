-- Which of the four kinds of damage a part belongs to, and how bad each kind is: tyres, engine, drive, body.
-- Plain numbers and words only and no game calls, so it can be tested outside BeamNG.

local M = {}

local min, max = math.min, math.max

-- words in the names of the game's parts, looked for in this order. The body is everything that is left
local BODY = {'strut_bar', 'cab_strut', 'steeringwheel', 'enginelid', 'engcover', 'radsupport', 'radiator_protection', 'fueltank', 'fifthwheel'}
local DRIVE = {'brake', 'suspension', 'coilover', 'strut', 'shock', 'spring', 'sway', 'steer', 'axle', 'diff', 'shaft', 'hub', 'transmission', 'transaxle', 'transfer', 'gearbox',
  'clutch', 'flywheel', 'converter', 'limitstrap', '4link', 'trailingarm', 'wishbone', 'controlarm', 'bogie', 'lowerarm', 'upperarm', 'airbump'}
local ENGINE = {'engine', 'radiator', 'intercooler', 'exhaust', 'muffler', 'header', 'manifold', 'intake', 'turbo', 'supercharger', 'oilpan', 'oilcooler', 'n2o', 'airfilter', 'downpipe', 'motor'}
local AWAY = {'midengine', 'rearengine', 'diffuser'} -- names that only sound like it

local known = {}
function M.of(path) -- the game's path of a part, its own name is at the end
  if not path then return 'body' end
  local kind = known[path]
  if kind then return kind end
  local name = (path:match('([^/]+)$') or path):lower()
  for _, w in ipairs(AWAY) do name = name:gsub(w, '') end
  local function has(list) for _, w in ipairs(list) do if name:find(w, 1, true) then return true end end end
  kind = has(BODY) and 'body' or has(DRIVE) and 'drive' or has(ENGINE) and 'engine' or 'body'
  known[path] = kind
  return kind
end

-- how much each thing the game knows about an engine takes from it, 1 = it is over
M.ENGINE = {engineDisabled = 1, engineLockedUp = 1, engineHydrolocked = 1, blockMelted = 1, catastrophicOverrevDamage = 0.9, catastrophicOverTorqueDamage = 0.9, cylinderWallsMelted = 0.5,
  headGasketDamaged = 0.35, pistonRingsDamaged = 0.35, rodBearingsDamaged = 0.35, radiatorLeak = 0.35, oilpanLeak = 0.35, oilRadiatorLeak = 0.3, mildOverrevDamage = 0.3, mildOverTorqueDamage = 0.3,
  impactDamage = 0.35, engineReducedTorque = 0.2, turbochargerDamaged = 0.4, superchargerDamaged = 0.4, inductionSystemDamaged = 0.2, exhaustBroken = 0.15}
M.DEVICE, M.BRAKE, M.WHEEL, M.PART = 0.35, 0.15, 0.3, 0.2 -- a broken shaft or gearbox, a molten brake, a wheel that came off, a badly bent part

-- several troubles together: each takes its share of what is still good, so it never gets past 1
function M.add(have, more) return 1 - (1 - have) * (1 - max(0, min(1, more))) end

M.WRECK, M.DENT = 45000, 300 -- the game's damage number of a wreck, and what is no damage yet
function M.body(number) return number < M.DENT and 0 or min(1, number / M.WRECK) ^ 0.7 end

return M
