-- PoB Compare: upgrade search links. For a gear slot, builds a trade-site search (opened in your browser, where
-- you are logged in) for items that beat what you wear: a weighted sum of the stats your build wants
-- (uncapped resistances first, life, and attack damage for attack builds), with the minimum set to the score of
-- your equipped item, cheapest first. No trade API calls: nothing to whisper, no rate limits.
local dkjson = require("dkjson")
local U = {}

-- slot name in PoB -> label; rings are searched once and compared in both ring slots
U.SLOTS = {
	{ slot = "Helmet", label = "Helmet" },
	{ slot = "Body Armour", label = "Body Armour" },
	{ slot = "Gloves", label = "Gloves" },
	{ slot = "Boots", label = "Boots" },
	{ slot = "Amulet", label = "Amulet" },
	{ slot = "Ring 1", label = "Rings" },
	{ slot = "Belt", label = "Belt" },
}
local CATEGORY = {
	["Helmet"] = "armour.helmet", ["Body Armour"] = "armour.chest", ["Gloves"] = "armour.gloves", ["Boots"] = "armour.boots",
	["Amulet"] = "accessory.amulet", ["Ring 1"] = "accessory.ring", ["Belt"] = "accessory.belt",
}

-- trade stat hashes (from PoB's ModItem.lua tradeHashes)
local STAT = {
	fire = "3372524247", cold = "4220027924", lightning = "1671376347", allEle = "2901986750", chaos = "2923486259",
	life = "3299347043", es = "3489782002",
	physAttack = "3032590688", fireAttack = "1573130764", coldAttack = "4067062424", lightningAttack = "1754445556",
	attackSpeed = "681332047", moveSpeed = "2250533757", accuracy = "803737631", meleeLevels = "9187492",
}

local function clean(t) return (tostring(t or ""):gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", ""):gsub("[\t\r\n]", " ")) end
local function fmt(v)
	if not v then return "0" end
	if math.abs(v) >= 100 or v == math.floor(v) then return string.format("%.0f", v) end
	return string.format("%.1f", v)
end

-- what the build needs: resistance gaps, defence type, attack or not
function U.needs()
	local o = build.calcsTab.mainOutput
	local n = { res = {}, level = build.characterLevel or 1 }
	for _, e in ipairs({ { "fire", "FireResist" }, { "cold", "ColdResist" }, { "lightning", "LightningResist" } }) do
		local max = o[e[2] .. "Max"] or 75
		n.res[e[1]] = math.max(0, max - (o[e[2]] or 0))
	end
	n.chaosGap = math.max(0, (o.ChaosResistMax or 75) - (o.ChaosResist or 0))
	n.esBuild = (o.EnergyShield or 0) > (o.Life or 0) * 0.5
	local env = build.calcsTab.mainEnv
	local skill = env and env.player and env.player.mainSkill
	local types = skill and skill.activeEffect and skill.activeEffect.grantedEffect and skill.activeEffect.grantedEffect.skillTypes or {}
	local flags = skill and skill.skillFlags or {}
	n.attack = (flags.attack or types[SkillType.Attack]) and true or false
	n.melee = (flags.melee or types[SkillType.Melee]) and true or false
	n.str, n.dex, n.int = math.floor(o.Str or 0), math.floor(o.Dex or 0), math.floor(o.Int or 0)
	return n
end

-- weighted-sum search: the trade site sorts listings by the sum, so the first page is the best fit
function U.buildQuery(slotName, needs, opts)
	-- logged-out trade searches have a low complexity limit: keep it to the ~10 stats that matter most here
	local cand = {}
	local function w(id, weight, kind) if weight and weight > 0 then cand[#cand + 1] = { id = (kind or "explicit") .. ".stat_" .. id, weight = weight } end end
	local jewellery = slotName == "Ring 1" or slotName == "Amulet" or slotName == "Belt"
	local rw = {}
	local anyGap = false
	for _, k in ipairs({ "fire", "cold", "lightning" }) do
		rw[k] = needs.res[k] > 0 and 1 or 0.1
		if needs.res[k] > 0 then anyGap = true end
		w(STAT[k], rw[k])
	end
	w(STAT.allEle, rw.fire + rw.cold + rw.lightning)
	if needs.esBuild then w(STAT.es, 0.5); w(STAT.life, 0.2) else w(STAT.life, 0.5) end
	if needs.attack then
		local dmgSlot = slotName == "Ring 1" or slotName == "Gloves" or slotName == "Amulet"
		if slotName == "Ring 1" or slotName == "Gloves" then w(STAT.physAttack, 1.5) end
		if slotName == "Gloves" or slotName == "Ring 1" then w(STAT.attackSpeed, 1.5) end
		if needs.melee and (slotName == "Gloves" or slotName == "Amulet") then w(STAT.meleeLevels, 12) end
		if dmgSlot then
			w(STAT.lightningAttack, 0.8); w(STAT.coldAttack, 0.8); w(STAT.fireAttack, 0.8)
			w(STAT.accuracy, 0.03)
		end
	end
	w(STAT.chaos, needs.chaosGap > 0 and 0.25 or 0)
	if slotName == "Boots" then w(STAT.moveSpeed, 2) end
	-- ring implicits (Ruby/Sapphire/Topaz/Prismatic) carry resistances too
	if slotName == "Ring 1" then
		for _, k in ipairs({ "fire", "cold", "lightning" }) do if needs.res[k] > 0 then w(STAT[k], rw[k], "implicit") end end
	end
	local f = {}
	for i = 1, math.min(#cand, opts.maxStats or 9) do f[#f + 1] = { id = cand[i].id, value = { weight = cand[i].weight } } end
	local filters = {
		type_filters = { disabled = false, filters = { category = { option = CATEGORY[slotName] } } },
		req_filters = { disabled = false, filters = { lvl = { max = needs.level } } },
	}
	if opts.maxPrice and opts.maxPrice > 0 then
		filters.trade_filters = { disabled = false, filters = { price = { option = opts.currency or "exalted", max = opts.maxPrice } } }
	end
	local q = {
		query = { status = { option = opts.status or "available" }, filters = filters,
			stats = { { type = "weight", value = { min = opts.minWeight or 10 }, filters = f } } },
		sort = { ["statgroup.0"] = "desc" },
	}
	return q, anyGap
end


-- trade-stat weights as a map: "explicit.stat_123" -> weight
local function weightMap(q)
	local m = {}
	for _, f in ipairs(q.query.stats[1].filters) do m[f.id] = f.value.weight end
	return m
end

-- weighted score of an equipped item with the same weights the search uses
local buySimilar = LoadModule("Classes/CompareBuySimilar")
function U.itemScore(item, weights)
	if not item then return 0 end
	local entries = buySimilar.addModEntries(item, {
		{ list = item.implicitModLines, type = "implicit" },
		{ list = item.explicitModLines, type = "explicit" },
	})
	local score = 0
	for _, e in ipairs(entries) do
		for _, id in ipairs(e.tradeIds or {}) do
			if weights[id] and e.value and not e.isOption then
				score = score + weights[id] * (e.invert and -e.value or e.value)
				break
			end
		end
	end
	return score
end

-- the search link for one slot; returns url, info
function U.link(slotName, opts)
	opts = opts or {}
	local needs = U.needs()
	local q = U.buildQuery(slotName, needs, { maxStats = 30, minWeight = 1 })
	-- implicit versions of the resistances too (ring bases, Amber/Jade/Lapis amulets, belts)
	local extra = {}
	for _, f in ipairs(q.query.stats[1].filters) do
		local hash = f.id:match("^explicit%.stat_(%d+)$")
		if hash and (hash == STAT.fire or hash == STAT.cold or hash == STAT.lightning or hash == STAT.allEle or hash == STAT.life) then
			extra[#extra + 1] = { id = "implicit.stat_" .. hash, value = { weight = f.value.weight } }
		end
	end
	local seen = {}
	for _, f in ipairs(q.query.stats[1].filters) do seen[f.id] = true end
	for _, f in ipairs(extra) do if not seen[f.id] then q.query.stats[1].filters[#q.query.stats[1].filters + 1] = f; seen[f.id] = true end end
	local weights = weightMap(q)
	-- what you wear now; for rings, the weaker of the two (that's the one to replace)
	local itemsTab = build.itemsTab
	local function equipped(sn) local sl = itemsTab.slots[sn] return sl and itemsTab.items[sl.selItemId] end
	local cur, curScore = equipped(slotName), nil
	curScore = U.itemScore(cur, weights)
	if slotName == "Ring 1" then
		local r2 = equipped("Ring 2")
		local s2 = U.itemScore(r2, weights)
		if r2 and (not cur or s2 < curScore) then cur, curScore = r2, s2 end
	end
	local minScore = math.floor(curScore * (1 + (opts.margin or 0.1)) + 1)
	q.query.stats[1].value = { min = minScore }
	q.query.filters.trade_filters = nil
	q.sort = { price = "asc" }
	local league = opts.league or "Standard"
	local enc = league:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)
	local json = dkjson.encode(q)
	local qenc = json:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)
	local url = "https://www.pathofexile.com/trade2/search/poe2/" .. enc .. "?q=" .. qenc
	return url, { current = cur and cur.name, score = curScore, min = minScore, stats = #q.query.stats[1].filters }
end

-- display lines for one slot
function U.slotLines(slotName, opts)
	local label = slotName
	for _, s in ipairs(U.SLOTS) do if s.slot == slotName then label = s.label end end
	local url, info = U.link(slotName, opts)
	local out = {}
	out[#out + 1] = table.concat({ "S", "dim", clean(label .. (info.current and ("  ·  now: " .. info.current) or "  ·  empty")) }, "\t")
	out[#out + 1] = table.concat({ "N", "dim", string.format("Your item scores %s; search asks for %d+, cheapest first.", fmt(info.score), info.min) }, "\t")
	out[#out + 1] = table.concat({ "U", "good", "Open " .. label:lower() .. " search in browser", url }, "\t")
	return table.concat(out, "\n"), url, info
end

return U
