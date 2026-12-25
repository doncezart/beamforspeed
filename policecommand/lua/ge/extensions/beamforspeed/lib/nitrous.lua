-- The nitrous bar: how it empties and what fills it again.
-- Plain numbers only and no game calls, so it can be tested outside BeamNG.

local M = {}

local min, max, abs = math.min, math.max, math.abs

M.SECONDS = 6            -- a full bar at full push
M.START = 0.15           -- below this it does not start again after it ran dry, so it does not stutter
M.EMPTY = 5              -- s nothing comes back after the bottle ran empty
M.SLOW = 1 / 110         -- of the bar per second, always
M.FAST = 1 / 45          -- at FAST_AT m/s and more, on top
M.FAST_FROM, M.FAST_AT = 25, 60
M.DRIFT = 1 / 16         -- in a proper drift
M.ONCOMING = 1 / 26      -- on the wrong side of the road
M.MISS = 0.05            -- one near miss
M.MISS_AGAIN = 5         -- s until the same car counts again
M.WORD = 1.4             -- s the reason stays on the screen

function M.new()
  return {left = 1, held = false, on = false, dry = false, asked = false, used = false, note = nil, word = nil, wordFor = 0, rest = 0, missed = {}, clock = 0}
end

function M.hold(n, yes)
  n.asked = yes and not n.held or n.asked -- the key has just gone down, see note
  n.held = yes and true or false
end

-- what there is to hear, once: 'dry' (the key does nothing) or 'full' (it is full again)
function M.note(n)
  local note = n.note
  n.note = nil
  return note
end

local function say(n, word) n.word, n.wordFor = word, M.WORD end

-- how: speed m/s, side m/s sideways, ground 0..1, share 0..1 = what the car says it pushes, oncoming, blocked (EMP, no fuel)
-- Returns true while the car should push.
function M.update(n, how, dt)
  n.clock = n.clock + dt
  n.wordFor = max(0, n.wordFor - dt)
  if n.wordFor <= 0 then n.word = nil end
  n.rest = max(0, n.rest - dt)
  if n.dry and (not n.held or n.left >= M.START * 2) then n.dry = false end
  local go = n.held and not how.blocked and not n.dry and n.left > 0 and (n.on or n.left >= M.START * 0.5)
  if go then
    if (how.share or 0) > 0 then n.left = max(0, n.left - dt / M.SECONDS) end -- in the air nothing happens, so nothing is used
    if n.left <= 0 then go, n.dry, n.rest = false, true, M.EMPTY end
  elseif not how.blocked then
    local speed, gain = how.speed or 0, 0
    if speed > 3 then gain = M.SLOW end
    gain = gain + M.FAST * max(0, min(1, (speed - M.FAST_FROM) / (M.FAST_AT - M.FAST_FROM)))
    local side = abs(how.side or 0)
    if speed > 9 and side > 4 and side > speed * 0.22 and (how.ground or 1) > 0.5 then
      gain = gain + M.DRIFT
      say(n, 'DRIFT')
    end
    if how.oncoming and speed > 15 then
      gain = gain + M.ONCOMING
      say(n, 'ONCOMING')
    end
    if n.rest <= 0 then n.left = min(1, n.left + gain * dt) end
  end
  if n.asked and not go then n.note = 'dry' end
  n.asked = false
  if n.left < 0.9 then n.used = true elseif n.used and n.left >= 1 then n.used, n.note = false, n.note or 'full' end
  n.on = go
  return go
end

-- Another car at rx, ry (m from the middle of ours: ahead, to the right), closing: difference of the speeds in m/s.
function M.near(n, id, ahead, right, closing, speed, touching)
  if touching then n.missed[id] = n.clock return false end -- hitting it is no near miss
  if speed < 14 or closing < 8 or abs(ahead) > 3.5 or abs(right) > 3.4 then return false end
  if n.missed[id] and n.clock - n.missed[id] < M.MISS_AGAIN then return false end
  n.missed[id] = n.clock
  if n.rest <= 0 then n.left = min(1, n.left + M.MISS) end
  say(n, 'NEAR MISS')
  return true
end

return M
