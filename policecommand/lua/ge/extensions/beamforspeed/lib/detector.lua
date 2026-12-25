-- The radar detector: short beeps that come quicker the nearer a police car is, like a parking sensor, and a steady tone right at it. Two tones when a speed gun points
-- at the car, and only then there is something to see (detector.show): a patrol that drives about has no radar, its sign on the circle flashes instead. Silent as long as he drives properly. Numbers only, no game calls.
--
--   detector.see(d, kind, dist, reach, left, text)   what there is right now; kind nil: nothing. A few times a second
--   local sound = detector.update(d, dt)             the sound that is due now, or nil
--   detector.show(d, speed, limit)                   for the display, nil: off

local M = {}

local max, min, floor = math.max, math.min, math.floor

M.REACH = 300               -- m: from here on it answers to a patrol
M.RIGHT = 35                -- m: as near as it gets, the steady tone
M.SLOW, M.QUICK = 1.0, 0.15 -- s from beep to beep, far away and close
M.TONE, M.TONE_LONG = 0.95, 0.5 -- from this level on the steady tone; one piece of it, s
M.WAKE, M.HOLD = 0.3, 1.0   -- s until it answers, and until it is quiet again: a tree in between does not switch it off
M.PACE = 4                  -- how quickly the level follows, per s
M.SOUNDS = {patrol = 'detector_beep', laser = 'detector_laser', tone = 'detector_tone'}

function M.new() return {on = false, level = 0, want = 0, there = 0, away = 0, next = 0, out = {}} end

function M.levelOf(dist, reach) return max(0, min(1, 1 - (dist - M.RIGHT) / max(1, (reach or M.REACH) - M.RIGHT))) end
function M.gap(level) return M.SLOW * (M.QUICK / M.SLOW) ^ level end

function M.see(d, kind, dist, reach, left, text)
  d.found = kind ~= nil
  d.left = kind == 'laser' and left or nil
  if not kind then return end
  if d.kind ~= kind then d.kind, d.next = kind, min(d.next, 0.05) end
  d.text = text
  d.want = M.levelOf(dist, reach)
  if left then d.want = max(d.want, min(0.94, 1 - left / 4)) end -- the time runs out: quicker as well, wherever he is
end

function M.off(d) d.on, d.found, d.there, d.away, d.level, d.next, d.left, d.kind = false, false, 0, 0, 0, 0, nil, nil end

function M.update(d, dt)
  if d.found then d.there, d.away = d.there + dt, 0 else d.away = d.away + dt if not d.on or d.away > M.HOLD then d.there = 0 end end
  if not d.on then
    if not d.found or d.there < M.WAKE and d.kind ~= 'laser' then return end
    d.on, d.level, d.next = true, d.want, 0
  elseif d.away > M.HOLD then return M.off(d) end
  d.level = d.level + (d.want - d.level) * min(1, dt * M.PACE)
  if d.left then d.left = max(0, d.left - dt) end
  d.next = d.next - dt
  if d.next > 0 then return end
  if d.kind == 'laser' then d.next = max(0.24, M.gap(d.level)) return M.SOUNDS.laser end
  if d.level >= M.TONE then d.next = M.TONE_LONG return M.SOUNDS.tone end
  d.next = M.gap(d.level)
  return M.SOUNDS.patrol
end

-- It beeps for a patrol: how near he is, 0 to 1. nil: silent
function M.beeps(d) return d.on and d.kind == 'patrol' and floor(d.level * 20 + 0.5) / 20 or nil end

-- The speed gun and nothing else. speed and limit in m/s; the same table every time
function M.show(d, speed, limit)
  if not d.on or d.kind ~= 'laser' then return end
  local o = d.out
  o.kind, o.level, o.left, o.text = d.kind, floor(d.level * 100 + 0.5) / 100, d.left and floor(d.left * 10 + 0.5) / 10 or nil, d.text
  o.speed, o.limit = floor((speed or 0) * 3.6 + 0.5), limit and floor(limit * 3.6 + 0.5) or nil
  return o
end

return M
