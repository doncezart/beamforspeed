package.path = package.path
local M = dofile('policecommand/lua/ge/extensions/beamforspeed/lib/meter.lua')
Engine = {Debug = {getLastPerformanceMetrics = function(t) t.Render, t.RenderShadows, t.Lua, t.FramePresent, t.UIimgui = 5, 3, 2, 0 / 0, 0.01 end}}
VariableRegistry = {get = function(k) return k:find('drawCalls') and '1200' or -1 end}
local m = M.new() for _ = 1, 100 do M.look(m, 0.02) end
local s = M.report(m) print(s)
local ok = s == 'Render 5.0, RenderShadows 3.0, Lua 2.0, 1200 draws, 1200 for shadows' and M.report(m) == nil
Engine, VariableRegistry = nil, nil m = M.new() for _ = 1, 100 do M.look(m, 0.02) end ok = ok and m.off and M.report(m) == nil
print(ok and 'RESULT: all ok' or 'RESULT: WRONG')
