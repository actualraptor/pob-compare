dofile(os.getenv("WRAPPER"))
local f = io.open(os.getenv("BUILDXML")); local x = f:read("*a"); f:close()
loadBuildFromXML(x, "Minion witch")
local C = dofile(os.getenv("ENGINE") .. "/compare.lua")
local bad = 0
for _, slotName in ipairs({"Weapon 1","Weapon 2","Helmet","Body Armour","Gloves","Boots","Amulet","Ring 1","Ring 2","Belt"}) do
  local it = build.itemsTab.items[build.itemsTab.slots[slotName].selItemId]
  local r = C.compare(it:BuildRaw())
  for _, s in ipairs(r.slots or {}) do
    if s.slot == slotName then
      local changes = {}
      for _, p in ipairs(s.pob) do changes[#changes+1] = p.text end
      for _, k in ipairs(s.skills) do if math.abs(k.after - k.before) > 0.01 then changes[#changes+1] = k.name end end
      print(string.format("%-12s %-35s %s", slotName, it.name, #changes == 0 and "OK (no change)" or ("CHANGED: " .. table.concat(changes, "; "))))
      if #changes > 0 then bad = bad + 1 end
    end
  end
  if r.error then print(slotName, "ERROR", r.error, r.detail) bad = bad + 1 end
end
print("round-trip failures:", bad)
local f2 = io.open(os.getenv("ITEMS") .. "/sceptre.txt"); local t = f2:read("*a"); f2:close()
local r = C.compare(t)
for _, s in ipairs(r.slots) do
  local o = {} for _, st in ipairs(s.stats) do if st.before ~= st.after then o[#o+1] = st.label .. " " .. st.before .. "->" .. st.after end end
  local sk = {} for _, k in ipairs(s.skills) do sk[#sk+1] = string.format("%s %.0f->%.0f", k.name, k.before, k.after) end
  print("SCEPTRE", s.slot, table.concat(o, ", "), "|", table.concat(sk, ", "))
end
