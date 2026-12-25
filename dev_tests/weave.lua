-- Does a police car hold a straight line at speed? Several kinds of cars, a nudge, then 9 s along a lane. Env MOD, LOOK (function of speed), V, SHOW=kind
local MOD = os.getenv('MOD') or 'policecommand'
package.path = MOD .. '/lua/vehicle/extensions/?.lua;' .. package.path
local sin, cos, atan2, sqrt, abs, min, max = math.sin, math.cos, math.atan2, math.sqrt, math.abs, math.min, math.max
local function clamp(v, a, b) return max(a, min(b, v)) end
local V3 = {}; V3.__index = V3
function V3:set(x, y, z) self.x, self.y, self.z = x, y, z end
function V3:squaredLength() return self.x ^ 2 + self.y ^ 2 + self.z ^ 2 end
V3.__mul = function(a, k) return vec3(a.x * k, a.y * k, a.z * k) end
if type(vec3) ~= 'function' then function vec3(x, y, z) if type(x) == 'table' then x, y, z = x.x, x.y, x.z end return setmetatable({x = x or 0, y = y or 0, z = z or 0}, V3) end end
-- mass kg, power hp, izz (radius of gyration squared, m2), balance front/rear, lock rad, stiff (tyre slope), lag s of the steering, press as the tune gives it
local CARS = {
  suv     = {m = 2300, hp = 420, iz = 2.1, f = 0.92, r = 1.04, lock = 0.60, stiff = 9, lag = 0.07},
  sedan   = {m = 1900, hp = 450, iz = 1.9, f = 0.95, r = 1.03, lock = 0.60, stiff = 11, lag = 0.05},
  coupe   = {m = 1650, hp = 520, iz = 1.6, f = 0.98, r = 1.02, lock = 0.65, stiff = 14, lag = 0.04},
  super   = {m = 1500, hp = 640, iz = 1.35, f = 1.00, r = 1.01, lock = 0.70, stiff = 18, lag = 0.03},
  loose   = {m = 1550, hp = 640, iz = 1.35, f = 1.02, r = 0.98, lock = 0.75, stiff = 18, lag = 0.03}, -- one that likes to come round
}
local ORDER = {'suv', 'sedan', 'coupe', 'super', 'loose'}
local FPS, LATE = tonumber(os.getenv('FPS') or 50), tonumber(os.getenv('LATE') or 2) -- LATE: frames until a command arrives
local DT = 1 / FPS
local file = MOD .. '/lua/vehicle/extensions/policecommand/pursuit.lua'
local function driver(c)
  local env = setmetatable({}, {__index = _G})
  env.powertrain = {getDevicesByCategory = function() return {c.engine} end}
  env.obj = {calcBeamStats = function() return {total_weight = c.k.m} end}
  env.wheels = {wheels = c.wheels}
  env.thrusters = {applyAccel = function(a) c.fx, c.fy, c.fz = c.fx + a.x, c.fy + a.y, c.fz + a.z end}
  local f = assert(loadfile(file)); setfenv(f, env); local P = f(); P.reset(); P.setup(500, 2, 0.22, 3); return P
end
-- bend: 1/m of the road. what: 'nudge' | 'lane' (a change of lane) | 'bend'
local function run(kind, v0, what, mu, show)
  local k = CARS[kind]
  local c = {k = k, engine = {maxPower = k.hp, outputTorqueState = 1, maxTorqueRating = 500}, wheels = {}, fx = 0, fy = 0, fz = 0}
  for i = 0, 3 do c.wheels[i] = {isPropulsed = true, wheelSpeed = v0} end
  local P = driver(c)
  local x, y, h, vf, vr, r, st, d, thr, brk = 0, 0, 0, v0, 0, 0, 0, 0, 0, 0
  local LF, LR = 1.3, 1.45
  local queue, e = {}, {}
  if what == 'nudge' then x, h = 1.5, 0.03 end
  local worst, late, n, flips, was, spin, off = 0, 0, 0, 0, 0, false, 0
  -- the road: straight, or a bend that begins after 60 m and goes on
  local R = what == 'bend' and v0 * v0 / (0.62 * mu * 9.81) or nil
  local function lane(s) -- point and direction s metres along
    if not R or s < 60 then return 0, s, 0 end
    local a = (s - 60) / R; return R * (1 - cos(a)), 60 + R * sin(a), a end
  local s = 0
  for i = 1, 9 * FPS do
    local t = i * DT
    local dx, dy = sin(h), cos(h)
    local lx, ly, la = lane(s); for _ = 1, 3 do local ex, ey = x - lx, y - ly; s = s + ex * sin(la) + ey * cos(la); lx, ly, la = lane(s) end
    local over = (x - lx) * cos(la) - (y - ly) * sin(la)
    local goal = what == 'lane' and t > 1 and 3.5 or 0
    e.x, e.y, e.dx, e.dy, e.speed, e.side, e.width, e.length, e.nx, e.ny, e.nz, e.level = x + dx * 2.4, y + dy * 2.4, dx, dy, vf, vr, 1.9, 4.8, dx, dy, 0, true
    e.rawGrip = 1.7 * mu / 1.12; e.grip = P.grip(e.rawGrip, vf); e.dodge = false
    local look = AIM and AIM(vf) or clamp(vf * 0.72, 8, 38)
    local gx, gy, ga = lane(s + 2.4 + look); gx, gy = gx + goal * cos(ga), gy - goal * sin(ga)
    local steer, th, br = P.follow(e, gx, gy, what == 'bend' and v0 or v0 + 1, DT)
    c.fx, c.fy, c.fz = 0, 0, 0; P.push(e, nil, steer, DT)
    queue[#queue + 1] = {steer, th, br}; local q = #queue > LATE and table.remove(queue, 1) or {0, 0, 0}
    st = st + clamp(q[1] - st, -4 * DT, 4 * DT); thr = thr + (q[2] - thr) * min(1, DT / 0.15); brk = brk + (q[3] - brk) * min(1, DT / 0.08)
    for _ = 1, 10 do local H = DT / 10
      d = d + (st * k.lock - d) * min(1, H / k.lag)
      local v, g = max(1, vf), 9.81 - c.fz
      local ax = clamp(thr * k.hp * 735 * 0.85 / k.m / max(v, 15) - brk * mu * g, -mu * g, mu * g)
      local moved = ax * 0.5 / (LF + LR); local nf, nr = g * LR / (LF + LR) - moved, g * LF / (LF + LR) + moved
      local function tyre(a) return sin(1.35 * math.atan(k.stiff * a)) end
      local keep = sqrt(max(0.06, 1 - (ax / (mu * g)) ^ 2))
      local ff = mu * k.f * nf * tyre(d - atan2(vr + LF * r, v)) * keep
      local fr = mu * k.r * nr * tyre(-atan2(vr - LR * r, v)) * keep
      r = r + (ff * LF - fr * LR) / k.iz * H; vr = vr + (ff + fr - vf * r) * H
      vf = max(0, vf + (ax - 0.00035 * vf * vf - abs(ff * sin(d))) * H); h = h + r * H
      x, y = x + (sin(h) * vf + cos(h) * vr) * H, y + (cos(h) * vf - sin(h) * vr) * H
    end
    if abs(atan2(vr, max(1, vf))) > 0.6 then spin = true break end
    local want = R and s > 60 and vf / R or 0
    if t > 4 then late, n = late + (r - want) ^ 2, n + 1; worst = max(worst, abs(over - goal)) if (r - want) * was < 0 and abs(r - want) > 0.03 then flips = flips + 1 end if abs(r - want) > 0.03 then was = r - want end end
    off = max(off, abs(over - (what == 'lane' and clamp(over, 0, 3.5) or 0)))
    if show and i % 8 == 0 then print(string.format('  %.2f v %3.0f over %5.2f steer %5.2f r %5.2f asked %5.2f side %5.2f', t, vf * 3.6, over, steer, r, P.state().asked, vr)) end
  end
  return spin and 9 or sqrt(late / max(1, n)), worst, off, flips / 5, spin
end
if os.getenv('T') then AIM = function(v) return clamp(v * tonumber(os.getenv('T')), 8, tonumber(os.getenv('FAR') or 90)) end end
if os.getenv('SHOW') then run(os.getenv('SHOW'), tonumber(os.getenv('V') or 60), os.getenv('WHAT') or 'nudge', 1.12, true) return end
local bad, all = 0, 0
for _, what in ipairs({'nudge', 'lane', 'bend'}) do
  print(what .. ': sway rad/s after 4 s (most metres beside the line)   ' .. MOD)
  for _, kind in ipairs(ORDER) do local line = string.format('  %-6s', kind)
    for _, v in ipairs({20, 30, 40, 50, 60, 70}) do local q, w, off, _, spin = run(kind, v, what, 1.12); all = all + 1
      local ok = not spin and q < 0.03 and w < 1.2 and off < 3.2; if not ok then bad = bad + 1 end
      line = line .. string.format(' %3.0f: %s%s', v * 3.6, spin and 'SPIN     ' or string.format('%.3f %3.1f', q, off), ok and '  ' or '! ') end
    print(line) end
end
print(string.format('RESULT: %d of %d calm', all - bad, all))
