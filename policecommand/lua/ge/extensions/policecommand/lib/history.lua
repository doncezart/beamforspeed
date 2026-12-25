-- The last minute of a chase, sampled four times a second, for the strips and the speed graph.

if jit then jit.off(true, true) end -- a steady cost: so much branching makes the compiler start over and over (measured at heat 10: 1.9 ms per frame like this, 4 to 5 ms with it)
local M = {}
M.SECONDS, M.STEP = 60, 0.25
local MAX = M.SECONDS / M.STEP

function M.new() return {timer = 0} end

-- one word for what a police car is busy with
function M.unitState(u)
  if u.gone then return 'none' end
  if u.out then return 'out' end
  if u.joining then return 'wait' end
  local d = u.doing
  if d == 'getting unstuck' or u.trapped then return 'stuck' end
  if d == 'turning around' or d == 'handbrake turn' or u.turnGo then return 'turn' end
  if d == 'avoiding an obstacle' then return 'dodge' end
  if u.holding or (u.wantSpeed or 0) < 0.5 then return 'hold' end
  if (u.stillFor or 0) > 1.5 or (u.turnWait or 0) > 0 then return 'wait' end
  return 'drive'
end

function M.update(h, dt, plan, units, speed)
  h.timer = h.timer - dt
  if h.timer > 0 then return end
  h.timer = h.timer + M.STEP
  if h.timer < 0 then h.timer = 0 end
  local line = {plan = plan, speed = speed}
  for i, u in ipairs(units) do line[i] = M.unitState(u) end
  h[#h + 1] = line
  if #h > MAX then table.remove(h, 1) end
end

-- calls draw(from, to, value) for every stretch with the same value; from and to are 0 (a minute ago) to 1 (now)
function M.stretches(h, key, draw)
  local n, first = #h, 1
  local shift = MAX - n
  for i = 2, n + 1 do
    if i > n or h[i][key] ~= h[first][key] then
      draw((shift + first - 1) / MAX, (shift + i - 1) / MAX, h[first][key])
      first = i
    end
  end
end

-- what was true at 0 to 1 of the minute
function M.at(h, f) return h[math.floor(f * MAX) + 1 - (MAX - #h)] end

return M
