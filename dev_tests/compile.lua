-- Does every Lua file of the mod load? With a file name: only that one. Run: python dev_tests/run_lua.py dev_tests/compile.lua [file]
local files = {}
if arg and arg[1] then files[1] = arg[1] else
  local p = assert(io.popen('dir /s /b policecommand\\lua\\*.lua')) for line in p:lines() do files[#files + 1] = line end p:close()
  assert(#files > 40, 'only ' .. #files .. ' files found')
end
local bad = 0
for _, name in ipairs(files) do local f, e = loadfile(name) if not f then bad = bad + 1 print('FAIL  ' .. e) end end
print(bad == 0 and 'compiles: ' .. #files .. ' files' or bad .. ' of ' .. #files .. ' files do not load')
