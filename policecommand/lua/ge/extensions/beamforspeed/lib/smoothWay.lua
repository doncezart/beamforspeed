-- The way a rival really takes: one smooth curve from where his car is, the way it moves now, over to the line he wants. The line under it comes from the
-- game's own AI roads (raceRoute.lua); this is about what lies on top of it: past somebody, back again, a new plan. Those jump, and a hand that follows them
-- swerves, and then he has to brake for his own swerve. So the curve is the one that stays as near as it can to where he wants to be and bends as little as it
-- can on the way: least squares, a band of five, solved at once.
-- e = m beside the racing line, + = to the right. Plain maths and no game calls.

local M = {}
local max, min = math.max, math.min

M.N = 28 -- places along it
local a, b, c, d, y = {}, {}, {}, {}, {}

-- E[0..N], m beside the line every h metres. from, slope: where he is and how that changes per m. long: m he takes to get over, about.
-- K[0..N-1], if there: how much the line itself bends to the right at each place, times h * h. Then the curve bends as little as it can on the road and not
-- beside the line: past somebody he drives straight on where the line would swing over in front of him.
-- P, W: where he wants to be at each place, and how much that counts (1). lo, hi: as far as he may go
function M.solve(E, P, W, lo, hi, from, slope, long, h, K)
  local n = M.N
  local soft = (long / h) ^ 4
  for round = 1, 3 do
    for i = 1, n do
      -- bends at i-1 (its last), i (the middle) and i+1 (its first)
      local s = soft * ((i == 1 and 2 or 1) + (i < n and 4 or 0) + (i < n - 1 and 1 or 0))
      a[i] = W[i] + s
      b[i] = i < n and soft * (-2 + (i < n - 1 and -2 or 0)) or 0
      c[i] = i < n - 1 and soft or 0
      d[i] = W[i] * P[i]
    end
    d[1] = d[1] + soft * (2 * (from + slope * h) + 2 * from) -- the first bend twice: he cannot turn the car on the spot
    d[2] = d[2] - soft * from
    if K then
      d[1] = d[1] - soft * K[0]
      for i = 1, n - 1 do
        local k = soft * K[i]
        if i > 1 then d[i - 1] = d[i - 1] - k end
        d[i], d[i + 1] = d[i] + 2 * k, d[i + 1] - k
      end
    end
    for i = 1, n do -- LDL'
      if i > 1 then
        local k = b[i - 1] / a[i - 1]
        a[i], b[i], d[i] = a[i] - k * b[i - 1], b[i] - k * c[i - 1], d[i] - k * d[i - 1]
        if i < n then
          k = c[i - 1] / a[i - 1]
          a[i + 1], d[i + 1] = a[i + 1] - k * c[i - 1], d[i + 1] - k * d[i - 1]
        end
      end
    end
    E[0] = from
    E[n] = d[n] / a[n]
    E[n - 1] = (d[n - 1] - b[n - 1] * E[n]) / a[n - 1]
    for i = n - 2, 1, -1 do E[i] = (d[i] - b[i] * E[i + 1] - c[i] * E[i + 2]) / a[i] end
    local over = false
    if round < 3 then
      for i = 2, n do
        local to = E[i] > hi[i] + 0.05 and hi[i] or E[i] < lo[i] - 0.05 and lo[i] or nil
        if to then P[i], W[i], over = to, soft * 4 + 1, true end
      end
    end
    if not over then break end
  end
  return E
end

function M.at(E, x) -- x: in places, not m
  local n = M.N
  if x <= 0 then return E[0] + (E[1] - E[0]) * x end
  if x >= n then return E[n] end
  local i = math.floor(x)
  -- through four points, or the curve would have a corner at every place
  local p1, p2 = E[i], E[i + 1]
  local p0, p3 = i > 0 and E[i - 1] or 2 * p1 - p2, i + 2 <= n and E[i + 2] or 2 * p2 - p1
  local t = x - i
  return p1 + 0.5 * t * (p2 - p0 + t * (2 * p0 - 5 * p1 + 4 * p2 - p3 + t * (3 * (p1 - p2) + p3 - p0)))
end

return M
