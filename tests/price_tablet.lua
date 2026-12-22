-- items PoB doesn't know (tablets): base from the trade item list, mods from the trade stat list
dofile(os.getenv("WRAPPER"))
local json = require("dkjson")
local P = dofile(os.getenv("ENGINE") .. "/price.lua")
local items = { result = { { id = "map", entries = { { type = "Tablet" }, { type = "Irradiated Tablet" }, { type = "Temple Tablet" }, { type = "Ritual Tablet", name = "Freedom of Faith" } } } } }
local stats = { result = { { id = "explicit", entries = {
  { id = "explicit.stat_57434274", text = "#% increased Experience gain in Map" },
  { id = "explicit.stat_1468737867", text = "Map contains an additional Shrine" },
  { id = "explicit.stat_3042527515", text = "Map contains an additional Shrine" } } } } }
local calls = {}
local function http(method, url, body)
  calls[#calls + 1] = method .. " " .. url
  if url:find("data/items") then return 200, "", json.encode(items) end
  if url:find("data/stats") then return 500, "", "" end
  if url:find("/search/") then print("QUERY", body); return 200, "", json.encode({ id = "abc", total = 0, result = {} }) end
  return 404, "", ""
end
local f = io.open(os.getenv("ITEMS") .. "/" .. (os.getenv("TABLET") or "tablet") .. ".txt"); local t = f:read("*a"); f:close()
print(P.check(t, { league = "Conquerors of Wraeclast", maxWait = 0, status = os.getenv("STATUS") }, http))
print("CALLS", table.concat(calls, " | "))
