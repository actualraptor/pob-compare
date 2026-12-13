-- PoB Compare: item comparison against the loaded build, using PoB's own calculator.
-- Requires HeadlessWrapper.lua to have run (globals: build, new, colorCodes, ...).
local M = {}

local function stripColors(s)
	return (s:gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", ""))
end

local function skillMetric(out)
	if not out then return 0, false end
	if out.Minion then
		local m = out.Minion
		return m.CombinedDPS or m.TotalDPS or 0, true
	end
	return out.CombinedDPS or out.TotalDPS or 0, false
end

local function groupName(group)
	local name = group.displayLabel or group.label or "?"
	local active = group.displaySkillList and group.displaySkillList[group.mainActiveSkill or 1]
	if active and active.activeEffect and active.activeEffect.grantedEffect then
		name = active.activeEffect.grantedEffect.name or name
	end
	return stripColors(name)
end

-- PoB's own "Equipping this item will give you" lines, captured from a fake tooltip.
local function pobLines(base, new)
	local tip = { lines = {} }
	function tip:AddLine(_, text) for l in (text .. "\n"):gmatch("(.-)\n") do table.insert(self.lines, l) end end
	function tip:AddSeparator() end
	build:AddStatComparesToTooltip(tip, base, new, "^7HEADER")
	local out, section = {}, nil
	for _, l in ipairs(tip.lines) do
		local plain = stripColors(l)
		if plain == "HEADER" then
		elseif plain == "Minion:" or plain == "Player:" then section = plain:sub(1, -2)
		elseif plain ~= "" then
			local good = l:find(colorCodes.POSITIVE, 1, true) ~= nil
			local bad = l:find(colorCodes.NEGATIVE, 1, true) ~= nil
			table.insert(out, { text = plain, good = good, bad = bad, section = section or "Player" })
		end
	end
	return out
end

local KEY_STATS = {
	{ "Life", "Life" }, { "EnergyShield", "Energy Shield" }, { "Mana", "Mana" }, { "Spirit", "Spirit" },
	{ "Armour", "Armour" }, { "Evasion", "Evasion" },
	{ "FireResist", "Fire Res", res = true }, { "ColdResist", "Cold Res", res = true },
	{ "LightningResist", "Lightning Res", res = true }, { "ChaosResist", "Chaos Res", res = true },
	{ "Str", "Str" }, { "Dex", "Dex" }, { "Int", "Int" },
	{ "MovementSpeedMod", "Move Speed", pct = true },
}

local function keyStats(base, new)
	local t = {}
	for _, k in ipairs(KEY_STATS) do
		local b, n = base[k[1]] or 0, new[k[1]] or 0
		local e = { key = k[1], label = k[2], before = b, after = n, res = k.res or nil, pct = k.pct or nil }
		if k.res then
			e.max = new[k[1] .. "Max"] or 75
			e.overcap = new[k[1] .. "OverCap"] or 0
		end
		table.insert(t, e)
	end
	return t
end

-- requirements as the game reports them ("Requires: Level 70, 120 Str, 120 (unmet) Int"), falling back to PoB's numbers.
-- Checked against your attributes with that slot EMPTY: an item's own stats can't help you meet its requirements.
local function requirementCheck(item, itemText, emptyOut)
	local r = item.requirements or {}
	local need = { level = r.level or 0, str = r.strMod or 0, dex = r.dexMod or 0, int = r.intMod or 0 }
	local lv, rest = itemText:match("Requires:? Level (%d+)([^\n]*)")
	if lv then
		need.level = tonumber(lv)
		for value, attribute in rest:gmatch("(%d+) ?%(?%a*%)? (%a%a%a)") do
			local a = attribute:lower()
			if need[a] then need[a] = tonumber(value) end
		end
	end
	local fails = {}
	if need.level > (build.characterLevel or 1) then table.insert(fails, string.format("Level %d (you are %d)", need.level, build.characterLevel or 1)) end
	for _, a in ipairs({ { "str", "Str" }, { "dex", "Dex" }, { "int", "Int" } }) do
		local have = math.floor(emptyOut[a[2]] or 0)
		if need[a[1]] > 0 and need[a[1]] > have then table.insert(fails, string.format("%d %s (you have %d)", need[a[1]], a[2], have)) end
	end
	return fails
end

-- PoB 0.25 bug workaround: sceptres (and other one-handed non-weapons) are missing from data.weaponTypeInfo,
-- so replacing Weapon 1 with one is treated as two-handed and silently unequips the off-hand.
-- Only CalcSetup's two-hand check looks these types up (they have no weaponData), so patch just for the call.
local function withOneHandFix(item, fn)
	local t = item and item.base and item.base.type
	local wti = data.weaponTypeInfo
	if t and not wti[t] and item.base.tags and item.base.tags.onehand then
		wti[t] = { oneHand = true, melee = false, flag = "None" }
		local ok, r = pcall(fn)
		wti[t] = nil
		if not ok then error(r, 0) end
		return r
	end
	return fn()
end
M.withOneHandFix = withOneHandFix

function M.compare(itemText, opts)
	opts = opts or {}
	itemText = itemText:gsub("\r\n", "\n")
	local ok, item = pcall(function() return new("Item"):Item(itemText) end)
	if not ok or not item or not item.base then
		return { error = "PoB doesn't recognise this item (currency, gems, quest items and some new 1.0 bases can't be compared).", detail = (not ok) and tostring(item) or nil }
	end
	if opts.quality20 then item:NormaliseQuality(); item:BuildModList() end
	local itemsTab = build.itemsTab
	pcall(function() itemsTab:UpdateSockets() end)
	local calcFunc, calcBase = build.calcsTab:GetMiscCalculator()
	local env = build.calcsTab.mainEnv
	local weaponSet = env and env.weaponSet or (itemsTab.activeItemSet and itemsTab.activeItemSet.weaponSet)

	local res = {
		item = { name = item.name, rarity = item.rarity, base = item.base and item.baseName or nil, type = item.type,
			corrupted = item.corrupted or nil },
		slots = {},
	}
	local unid = itemText:find("\nUnidentified%s*\n") or itemText:find("\nUnidentified%s*$")
	if unid then res.item.unidentified = true; res.item.name = "Unidentified " .. (item.baseName or item.name); res.warning = "Unidentified: only the base item is compared. Identify it for the real result." end

	-- slots this item can go in (same rules as PoB's tooltip)
	local slots = {}
	for slotName, slot in pairs(itemsTab.slots) do
		local shown = true
		if not slot.weaponSet and slot.shown then local s, v = pcall(slot.shown); shown = (not s) or v end
		if itemsTab:IsItemValidForSlot(item, slotName) and not slot.inactive and (not slot.weaponSet or slot.weaponSet == weaponSet) and shown then
			table.insert(slots, slot)
		end
	end
	-- 1.0 rule (PoB 0.25 allows it): a sceptre in the off-hand needs a one-handed martial weapon in the main hand,
	-- never another sceptre/wand/claw/spear or an empty main hand.
	if item.base.type == "Sceptre" then
		local okMain = { ["One Hand Axe"] = true, ["One Hand Mace"] = true, ["One Hand Sword"] = true, ["Thrusting One Hand Sword"] = true, Dagger = true, Flail = true, Spear = true }
		for i = #slots, 1, -1 do
			local sn = slots[i].slotName
			if sn:match("^Weapon 2") then
				local mainSlot = itemsTab.slots[(sn:gsub("^Weapon 2", "Weapon 1"))]
				local mainItem = mainSlot and itemsTab.items[mainSlot.selItemId]
				if not (mainItem and mainItem.base and okMain[mainItem.base.type]) then table.remove(slots, i) end
			end
		end
	end
	table.sort(slots, function(a, b) return (a.slotName or "") < (b.slotName or "") end)
	if #slots == 0 then
		res.error = (item.type == "Jewel") and "No jewel sockets are allocated on this build's passive tree." or ("No slot in this build can hold a " .. tostring(item.type or "this item") .. ".")
		return res
	end

	-- skills to evaluate: every enabled socket group with damage
	local groups = {}
	for i, g in ipairs(build.skillsTab.socketGroupList) do
		if g.enabled ~= false and g.displaySkillList and #g.displaySkillList > 0 then
			local baseOut = (i == build.mainSocketGroup) and calcBase or calcFunc({ mainSocketGroup = i })
			local dps, minion = skillMetric(baseOut)
			table.insert(groups, { index = i, name = groupName(g), base = baseOut, dps = dps, minion = minion, main = (i == build.mainSocketGroup) })
		end
	end

	local isJewel = item.type == "Jewel"
	for _, slot in ipairs(slots) do
		local selItem = itemsTab.items[slot.selItemId]
		local newOut = withOneHandFix(item, function() return calcFunc({ repSlotName = slot.slotName, repItem = item }) end)
		local entry = {
			slot = slot.label or slot.slotName,
			replacing = selItem and selItem.name or nil,
			replacingRarity = selItem and selItem.rarity or nil,
			pob = pobLines(calcBase, newOut),
			stats = keyStats(calcBase, newOut),
			requirements = requirementCheck(item, itemText, calcFunc({ repSlotName = slot.slotName })),
			skills = {},
		}
		for _, g in ipairs(groups) do
			local out = g.main and newOut or withOneHandFix(item, function() return calcFunc({ mainSocketGroup = g.index, repSlotName = slot.slotName, repItem = item }) end)
			local dps = skillMetric(out)
			if g.dps > 0 or dps > 0 then
				table.insert(entry.skills, { name = g.name, before = g.dps, after = dps, minion = g.minion or nil, main = g.main or nil,
					pct = (g.dps > 0) and (dps / g.dps * 100 - 100) or nil })
			end
		end
		local mainSkill = entry.skills[1]
		for _, s in ipairs(entry.skills) do if s.main then mainSkill = s end end
		entry.score = mainSkill and (mainSkill.after - mainSkill.before) / math.max(mainSkill.before, 1) or 0
		table.insert(res.slots, entry)
	end
	if isJewel and #res.slots > 3 then
		table.sort(res.slots, function(a, b) return a.score > b.score end)
		res.note = string.format("Showing the best 3 of %d jewel sockets.", #res.slots)
		for i = #res.slots, 4, -1 do table.remove(res.slots, i) end
	end
	return res
end

function M.summary()
	local o = build.calcsTab.mainOutput
	local groups = {}
	for i, g in ipairs(build.skillsTab.socketGroupList) do
		if g.enabled ~= false and g.displaySkillList and #g.displaySkillList > 0 then table.insert(groups, groupName(g)) end
	end
	return {
		name = build.buildName, level = build.characterLevel, class = build.spec and build.spec.curClassName,
		ascendancy = build.spec and build.spec.curAscendClassName, life = o.Life, es = o.EnergyShield, spirit = o.Spirit,
		fire = o.FireResist, cold = o.ColdResist, lightning = o.LightningResist, chaos = o.ChaosResist,
		mainSkill = build.skillsTab.socketGroupList[build.mainSocketGroup] and groupName(build.skillsTab.socketGroupList[build.mainSocketGroup]), skills = groups,
	}
end

return M
