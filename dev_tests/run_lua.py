"""Runs a Lua file with the LuaJIT that ships with OBS (same Lua type as BeamNG). Usage: run_lua.py file.lua [args]
LUA51_DIR = another folder that holds a LuaJIT lua51.dll."""
import ctypes, os, sys
D = os.environ.get("LUA51_DIR", r"C:\Program Files\obs-studio\bin\64bit")
os.add_dll_directory(D)
L = ctypes.CDLL(os.path.join(D, "lua51.dll"))
P, C, I = ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int
for name, res, args in (("luaL_newstate", P, []), ("luaL_openlibs", None, [P]), ("luaL_loadstring", I, [P, C]),
                        ("lua_pcall", I, [P, I, I, I]), ("lua_tolstring", C, [P, I, P])):
    f = getattr(L, name); f.restype = res; f.argtypes = args
s = L.luaL_newstate(); L.luaL_openlibs(s)
argv = "{" + ",".join("[==[%s]==]" % a for a in sys.argv[2:]) + "}"
code = "arg=%s; local f,e=loadfile([==[%s]==]); if not f then error(e,0) end; local ok,err=xpcall(f,debug.traceback); io.stdout:flush(); if not ok then error(err,0) end" % (argv, sys.argv[1])
if L.luaL_loadstring(s, code.encode()) or L.lua_pcall(s, 0, 0, 0):
    print("LUA ERROR:", L.lua_tolstring(s, -1, None).decode(errors="replace")); sys.exit(1)
