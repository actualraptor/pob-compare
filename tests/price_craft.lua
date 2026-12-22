-- crafting-base option: rarity filter + max mod count only when ticked
dofile(os.getenv("WRAPPER"))
local json = require("dkjson")
local P = dofile(os.getenv("ENGINE") .. "/price.lua")
for _, n in ipairs({"magic_ring","ring"}) do
  local f = io.open(os.getenv("ITEMS") .. "/" .. n .. ".txt"); local t = f:read("*a"); f:close()
  for _, craft in ipairs({false, true}) do
    local q, info = P.buildQuery(t, { sel = { on = {true,true,true,true}, min = {} }, craftOn = craft }, 1)
    local keys = {} for _, o in ipairs(info.options or {}) do keys[#keys+1] = o.key .. "=" .. tostring(o.on) end
    print("=====", n, "craft=" .. tostring(craft), "need=" .. tostring(info.need), table.concat(keys, " "))
    print(json.encode({ filters = q.query.filters, stats = q.query.stats }))
  end
end
