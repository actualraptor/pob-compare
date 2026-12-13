# Test harness: runs a Lua entry script inside the PoB folder with LuaJIT (lupa), with a lua-utf8 stub.
import sys, os, lupa.luajit21 as lj
pob, script = sys.argv[1], sys.argv[2]
os.chdir(pob)
L = lj.LuaRuntime(unpack_returned_tuples=True)
L.execute(r'''
package.preload["lua-utf8"] = function()
  local u = {}
  for k, v in pairs(string) do u[k] = v end
  u.reverse = string.reverse
  u.find = function(s, p, i, plain) return string.find(s, p, i, plain and true or false) end
  return u
end
''')
L.globals().arg = L.table_from(sys.argv[2:])
L.execute('arg = {[0]=arg[1], unpack(arg, 2)}')
L.execute(open(script).read())
