-- What the driver has against the police: oil, smoke, a jammer for the radio and a pulse. How many are left, how they come back, which one is
-- picked, and what lies on the road or hangs in the air. Plain numbers and no game calls, so it can be tested outside BeamNG.

local M = {}

local min, max, floor = math.min, math.max, math.floor

-- count: how many at once. refill: s for one of them to come back. lasts: s it works
M.LIST = {
  {id = 'oil', name = 'Oil', count = 2, refill = 24, lasts = 0.9},     -- s of pouring
  {id = 'smoke', name = 'Smoke', count = 2, refill = 30, lasts = 2.4}, -- s of smoking
  {id = 'jammer', name = 'Jammer', count = 1, refill = 75, lasts = 12},
  {id = 'pulse', name = 'Pulse', count = 1, refill = 55, lasts = 0.5},
}
M.BONUS = 2.5               -- so much faster while you drift, drive against the traffic or have just missed somebody
M.OIL = {r = 2.6, every = 3.2, life = 28, grip = 0.22, slide = 1.6}  -- m, m between two of them, s, grip left on it, s it sticks to the tyres
M.SMOKE = {r = 6.5, every = 4.5, life = 7, high = 4}                   -- as wide and as long as one really cannot see through it, see smoke.datablocks.json
M.PULSE = {reach = 17, dead = 2.4, push = 6.5}                       -- m, s without engine, m/s2 away from you
M.MOST = {oil = 24, clouds = 64}

function M.new()
  local p = {pick = 1, items = {}, oil = {}, clouds = {}, time = 0, n = 0, list = {}}
  for i, k in ipairs(M.LIST) do
    p.items[i] = {kind = k, count = k.count, ready = 0, left = 0}
    p.list[i] = {id = k.id, name = k.name, icon = k.id}
  end
  return p
end

function M.next(p) p.pick = p.pick % #p.items + 1 return p.items[p.pick].kind end

-- Uses the one that is picked (or the one with this id). Returns its kind, or nil and why not
function M.use(p, id)
  local item = p.items[p.pick]
  for _, i in ipairs(p.items) do if i.kind.id == id then item = i end end
  if item.left > 0 then return nil, 'on' end
  if item.count < 1 then return nil, 'empty' end
  item.count, item.left, p.lastX = item.count - 1, item.kind.lasts, nil
  p.n = p.n + 1
  return item.kind
end

function M.on(p, id)
  for _, i in ipairs(p.items) do if i.kind.id == id then return i.left > 0 and i.left or false end end
  return false
end

local function drop(list, most, x, y, z, dx, dy, r, till)
  local d = #list >= most and table.remove(list, 1) or {}
  d.x, d.y, d.z, d.dx, d.dy, d.r, d.till, d.from = x, y, z, dx, dy, r, till, till
  list[#list + 1] = d
  return d
end

-- me: x, y, z, dx, dy, speed, length. bonus: true while the driving earns something. Returns true when a power has filled up
function M.update(p, dt, me, bonus)
  p.time, p.faster = p.time + dt, bonus
  local refilled = false
  for _, i in ipairs(p.items) do
    i.left = max(0, i.left - dt)
    if i.count < i.kind.count and i.left <= 0 then
      i.ready = i.ready + dt / i.kind.refill * (bonus and M.BONUS or 1)
      if i.ready >= 1 then i.ready, i.count, refilled = 0, i.count + 1, true end
    end
  end
  for _, list in ipairs({p.oil, p.clouds}) do
    for k = #list, 1, -1 do if p.time > list[k].till then table.remove(list, k) end end
  end
  local oil, smoke = M.on(p, 'oil'), M.on(p, 'smoke')
  if not me or not (oil or smoke) then return refilled end
  local way = p.lastX and math.sqrt((me.x - p.lastX) ^ 2 + (me.y - p.lastY) ^ 2) or 1e9
  local o = oil and M.OIL or M.SMOKE
  if way < o.every then return refilled end
  p.lastX, p.lastY = me.x, me.y
  local back = (me.length or 4.6) * 0.5 + 0.8
  local x, y = me.x - me.dx * back, me.y - me.dy * back
  if oil then drop(p.oil, M.MOST.oil, x, y, me.z, me.dx, me.dy, M.OIL.r, p.time + M.OIL.life) end
  if smoke then drop(p.clouds, M.MOST.clouds, x, y, me.z, me.dx, me.dy, M.SMOKE.r, p.time + M.SMOKE.life) end
  return refilled
end

-- the oil a car with these wheels is standing in or driving through, or nil
function M.inOil(p, x, y, dx, dy, length)
  local reach = (length or 4.8) * 0.5
  for _, d in ipairs(p.oil) do
    local rx, ry = d.x - x, d.y - y
    local along = max(-reach, min(reach, rx * dx + ry * dy))
    if (rx - dx * along) ^ 2 + (ry - dy * along) ^ 2 < (d.r + 0.5) ^ 2 then return d end
  end
end

-- for the display: the same table every time
function M.fields(p)
  for k, i in ipairs(p.items) do
    local f = p.list[k]
    f.wait = i.count < i.kind.count and math.ceil((1 - i.ready) * i.kind.refill / (p.faster and M.BONUS or 1)) or nil -- s until the next one
    f.count, f.max, f.ready = i.count, i.kind.count, i.count >= i.kind.count and 1 or floor(i.ready * 50) / 50
    f.on, f.left, f.pick = i.left > 0, i.left > 0 and floor(i.left / i.kind.lasts * 50) / 50 or nil, k == p.pick
  end
  return p.list
end

return M
