-- Where does the time of a frame go? The game measures it itself; this one looks twice a second and says once a minute what the average was. It only reads.
local M = {}
local floor = math.floor

local PHASES = {'Render', 'RenderShadows', 'RenderReflections', 'PreRender', 'PostRender', 'RenderMisc', 'OtherRender', 'FrameSecondary', 'PhysicsState', 'PhysicsAndVLUA', 'PhysicsNodes', 'PhysicsBeams', 'PhysicsLights', 'PhysicsOther', 'Lua', 'LuaPre', 'LuaGC', 'UImsgLoop', 'UIpixelsToGPU', 'UIframeJSmain',
  'UIframeJSvehicles', 'UImenuCompositor', 'UIimgui', 'FramePresent'}
local COUNTS = {{'$GFXDeviceStatistics::drawCalls', 'draws'}, {'$ShadowStats::drawCalls', 'for shadows'}, {'$GFXDeviceStatistics::polyCount', 'triangles'}, {'$lightMetrics::activeLights', 'lamps'}, {'$Scene::visibleObjectCount', 'objects in the picture'}}

function M.new() return {sum = {}, n = {}, wait = 0, raw = {}, off = false} end

local function add(m, key, v)
  if type(v) ~= 'number' or v ~= v or v < 0 or v == math.huge then return end
  m.sum[key], m.n[key] = (m.sum[key] or 0) + v, (m.n[key] or 0) + 1
end

function M.look(m, dt)
  m.wait = m.wait - dt
  if m.wait > 0 or m.off then return end
  m.wait = 0.5
  local ok = pcall(function()
    Engine.Debug.getLastPerformanceMetrics(m.raw)
    for _, k in ipairs(PHASES) do add(m, k, m.raw[k]) end
  end)
  local ok2 = pcall(function() for _, c in ipairs(COUNTS) do add(m, c[1], tonumber(VariableRegistry.get(c[1], -1))) end end)
  if not ok and not ok2 then m.off = true end -- another version of the game: nothing to read
end

local function limit() -- does the screen or a limit hold it back?
  local ok, why = pcall(function() local r = Engine.getCurrentFpsLimitReason() return type(r) == 'table' and jsonEncode(r) or tostring(r) end)
  return ok and why or nil
end

function M.report(m) -- in ms, those that matter, the longest first
  local list, words = {}, {}
  for _, k in ipairs(PHASES) do if m.n[k] then local v = m.sum[k] / m.n[k] if v >= 0.1 then list[#list + 1] = {k, v} end end end
  table.sort(list, function(a, b) return a[2] > b[2] end)
  for _, e in ipairs(list) do words[#words + 1] = string.format('%s %.1f', e[1], e[2]) end
  for _, c in ipairs(COUNTS) do if m.n[c[1]] then words[#words + 1] = string.format('%d %s', floor(m.sum[c[1]] / m.n[c[1]] + 0.5), c[2]) end end
  local held = words[1] and limit()
  if held then words[#words + 1] = 'held back by: ' .. held end
  m.sum, m.n = {}, {}
  return words[1] and table.concat(words, ', ') or nil
end

return M
