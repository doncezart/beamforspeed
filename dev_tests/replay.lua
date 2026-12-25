-- Runs the arrest meter and the fitness check over recorded chases. Usage: replay.lua <file made by replay.sh> ...
package.path = 'policecommand/lua/ge/extensions/policecommand/lib/?.lua;' .. package.path
local Fit, Arrest = require('fitness'), require('arrest')
for _, file in ipairs(arg) do
  local d = dofile(file); print('== ' .. d.name)
  local a, f, told, full, done = Arrest.new(), {Fit.new(), Fit.new(), Fit.new()}, {}, nil, {}
  local last = 0
  for _, r in ipairs(d.rows) do
    local dt = r[1] - last; last = r[1]
    if dt > 0 then
      local us = {}
      for k = 1, 3 do
        local o = 5 + (k - 1) * 7; local x, y, want = r[o + 6], r[o + 7], r[o + 4]
        if not done[k] then us[#us + 1] = {x = x, y = y}
          Fit.update(f[k], x, y, want, false, dt)
          if f[k].struggling ~= told[k] then told[k] = f[k].struggling; print(string.format('  %6.1f  car %d %s', r[1], k, told[k] and 'struggling' or 'fine')) end
          if f[k].finished then done[k] = true; print(string.format('  %6.1f  car %d GIVEN UP ON, would be replaced (x %.0f y %.0f)', r[1], k, x, y)) end end
      end
      if Arrest.update(a, r[3], r[4], r[2], us, dt) >= 1 and not full then full = r[1]; print(string.format('  %6.1f  CAUGHT with %d close', r[1], a.close)) end
    end
  end
end
