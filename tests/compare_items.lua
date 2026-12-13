dofile(os.getenv("WRAPPER"))
local json = require("dkjson")
local f = io.open(os.getenv("BUILDXML")); local x = f:read("*a"); f:close()
loadBuildFromXML(x, "Minion witch")
local C = dofile(os.getenv("ENGINE") .. "/compare.lua")
print(json.encode(C.summary()))
for _, n in ipairs({"ring","sceptre","helmet"}) do
  local f = io.open(os.getenv("ITEMS") .. "/" .. n .. ".txt"); local t = f:read("*a"); f:close()
  local t0 = os.clock()
  local r = C.compare(t)
  print("=====", n, string.format("%.2fs", os.clock() - t0))
  print(json.encode(r, { indent = true }))
end
