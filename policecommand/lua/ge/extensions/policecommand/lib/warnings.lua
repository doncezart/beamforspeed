-- What is about to happen to the driver of the suspect's car, a moment before it does: for the ears (a sound that gets faster or higher
-- the closer it is), for the circle on the display and for the big words at the top. Plain tables and no game calls.
--   local w = warnings.new(play)      play(name) plays art/sound/policecommand_fx/<name>.ogg
--   w:update(dt, S) -> list of {kind, level 0..1, eta s or nil, x, y, id, lane = 'left' 'middle' 'right' 'both' (rammer: where it comes)}; the same list every time, so do not keep it
--   w.alert = {n, text, sub, tone} or nil
-- S: suspect, units, sites, gadgets, heat (level), lost (they do not know where it is), caught. A car that hides in a side road is no
-- warning until it moves off.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}
local Warnings = {}
Warnings.__index = Warnings
local max, min, abs, sqrt, floor = math.max, math.min, math.abs, math.sqrt, math.floor
local function clamp(v, a, b) return v < a and a or v > b and b or v end

local NEAR = 9            -- m from its nose to the suspect's tail: from here on lining up counts
local EMP_NEAR = 12       -- m, the same for the bump with the EMP
local SOON = {rammer = 8, spikes = 8, block = 7, chaser = 6, side = 4} -- s before it: from here on it shows on the circle
local CHARGE = 0.31       -- s between two pieces of this sound, they overlap
local RATCHET = {0.95, 0.5} -- s between two cranks of the grappler, just begun and about to fire
local ORDER = {emp = 9, grapple = 8, rammer = 8.5, side = 7, ram = 6, spikes = 5, cutoff = 4, block = 3, chaser = 2}

function M.new(play)
  return setmetatable({play = play or function() end, list = {}, pool = {}, time = 0, chargeIn = 0, ratchetIn = 0, told = setmetatable({}, {__mode = 'k'}), heard = setmetatable({}, {__mode = 'k'}), n = 0, words = {}}, Warnings)
end

function Warnings:reset()
  self.told, self.heard = setmetatable({}, {__mode = 'k'}), setmetatable({}, {__mode = 'k'})
  self.alert, self.stunned, self.thrown, self.lost, self.pairAt = nil, nil, nil, nil, nil
  for i = #self.list, 1, -1 do self.list[i] = nil end
end

function Warnings:say(text, sub, tone)
  self.n = self.n + 1
  self.alert = {n = self.n, text = text, sub = sub, tone = tone or 'danger'}
end

function Warnings:add(kind, level, eta, x, y, id)
  local n = #self.list + 1
  local w = self.pool[n] or {}
  self.pool[n], self.list[n] = w, w
  w.kind, w.level, w.eta, w.x, w.y, w.id, w.lane = kind, clamp(level, 0, 1), eta, x, y, id, nil
  return w
end

local function tens(m) return floor(m / 10 + 0.5) * 10 end
local function sideOf(s, x, y) return (x - s.x) * s.dy - (y - s.y) * s.dx > 0 and 'right' or 'left' end

function Warnings:update(dt, S)
  local list, s = self.list, S.suspect
  for i = #list, 1, -1 do list[i] = nil end
  self.time = self.time + dt
  if not s or not s.x or S.caught then return list end
  local units, g, play, told = S.units or {}, S.gadgets, self.play, self.told
  local long = s.length or 4.6

  -- one that wants to touch: EMP, net, push. A push has no sound of its own, and neither has a car that cuts in
  local e, p = g and g.emp, g and g.strap
  for _, u in ipairs(units) do
    if not u.out and u.x and u.s then
      local gap = abs(u.s) - ((u.length or 4.8) + long) * 0.5 -- m between the two
      local a, solo = u.strike, u.solo
      if solo and solo.job == 'ram' then
        local eta = solo.eta or 99
        if not solo.passed and not u.joining and eta < SOON.rammer then
          self:add('rammer', max(0.1, 1 - eta / SOON.rammer), eta, u.x, u.y, u.id).lane = solo.lane
          if not told[solo.line] then
            told[solo.line] = true
            if not solo.pair or not self.pairAt or self.time - self.pairAt > 12 then
              self:say('RAMMER AHEAD', string.format('%s, %d m', solo.words or 'Head-on', tens(solo.away or 0)), 'danger')
              if solo.pair then self.pairAt = self.time end
            end
          end
        end
      elseif e and e.unit == u then self:add('emp', 1 - gap / EMP_NEAR, nil, u.x, u.y, u.id).level = clamp(1 - gap / EMP_NEAR, 0.1, 1)
      elseif p and p.unit == u and (p.on or p.fly or p.aim > 0.1) then self:add('grapple', (p.on or p.fly) and 1 or p.aim, nil, u.x, u.y, u.id)
      elseif a and a.phase ~= 'after' and gap < NEAR and abs(u.l or 0) < 5 then
        self:add('ram', a.phase == 'strike' and 1 or clamp(1 - gap / NEAR, 0.05, 0.95), nil, u.x, u.y, u.id)
      elseif solo and solo.job == 'side' and solo.ready and not solo.went and not solo.done and solo.junction then -- about to come out: the ears first
        if not self.heard[solo] then self.heard[solo] = true; play('side') end
      elseif solo and solo.job == 'side' and solo.went and not solo.stay and solo.junction then
        local away = sqrt((u.x - s.x) ^ 2 + (u.y - s.y) ^ 2)
        local eta = away / max(5, s.speed)
        if eta < SOON.side then self:add('side', 1 - eta / SOON.side, eta, u.x, u.y, u.id) end
        if not told[solo] then
          told[solo] = true
          if not self.heard[solo] then self.heard[solo] = true; play('side') end
          self:say('FROM THE ' .. sideOf(s, u.x, u.y):upper(), solo.ram and 'It wants to hit your side' or 'It wants to block you', 'danger')
        end
      elseif solo and solo.job == 'block' and u.s > 0 then
        local eta = max(0, gap) / max(5, s.speed)
        self:add('cutoff', 1 - eta / 6, eta, u.x, u.y, u.id)
      end
    end
  end

  -- what stands or lies on the road ahead
  for _, site in ipairs(S.sites or {}) do
    if not site.passed and not site.turned and not site.done and not site.gate and (site.along or -1) < 0 then
      local away = site.away or sqrt((site.x - s.x) ^ 2 + (site.y - s.y) ^ 2)
      local kind = site.spikes and 'spikes' or site.kind == 'chaser' and 'chaser' or 'block'
      local eta = site.eta and site.eta < 99 and site.eta or away / max(5, s.speed)
      if eta < SOON[kind] and not S.lost then self:add(kind, 1 - eta / SOON[kind], eta, site.x, site.y, site.cars and site.cars[1] and site.cars[1].id) end
      if not told[site] and away < (kind == 'spikes' and 700 or max(220, s.speed * SOON[kind])) and (kind == 'spikes' or not S.lost) then
        told[site] = true
        if kind == 'spikes' then play(kind) end -- the words are enough for a roadblock and an interceptor
        if kind == 'spikes' then self:say('SPIKES AHEAD', string.format('%s side, %d m', (site.lane or 1) > 0 and 'Right' or 'Left', tens(away)), 'danger')
        elseif kind == 'block' then self:say('ROADBLOCK AHEAD', string.format('%d m', tens(away)), 'danger')
        else self:say('INTERCEPTOR AHEAD', string.format('%d m, it waits for you', tens(away)), 'danger') end
      end
    end
  end

  -- the sounds that go on and on
  local top
  for _, w in ipairs(list) do if not top or ORDER[w.kind] + w.level > ORDER[top.kind] + top.level then top = w end end
  self.top = top
  self.chargeIn, self.ratchetIn = self.chargeIn - dt, self.ratchetIn - dt
  for _, w in ipairs(list) do
    if w.kind == 'emp' then
      if self.chargeIn <= 0 then self.chargeIn = CHARGE; play('emp_' .. 1 + floor(w.level * 5.99 * 0.999)) end
    elseif w.kind == 'grapple' and not (p.on or p.fly) and self.ratchetIn <= 0 then
      self.ratchetIn = RATCHET[1] + (RATCHET[2] - RATCHET[1]) * w.level
      play('grapple')
    end
  end
  -- what has just happened
  local stunned = g and (g.stun or 0) > 0 or false
  if stunned and not self.stunned then play('emp_hit') end -- the words stand at the bottom of the display: how long the power is gone
  self.stunned = stunned
  local thrown = p and (p.fly or p.on) and true or false
  if thrown and not self.thrown then play('grapple_throw') end
  self.thrown = thrown
  local lost = S.lost and true or false
  if self.lost ~= nil and lost ~= self.lost then
    if lost then self:say('THEY LOST YOU', 'Stay out of sight', 'good') else self:say('THEY SEE YOU', nil, 'bad') end
  end
  self.lost = lost
  return list
end

return M
