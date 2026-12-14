-- PoB Compare: upgrade finder. For each gear slot, searches the trade site for items that fill the build's
-- gaps (uncapped resistances first, then life and attack damage), fetches the best-weighted listings,
-- runs every listing through PoB's calculator (compare.lua) and ranks them by what they actually do.
-- HTTP and rate limits are shared with price.lua (PRICE.request).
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
	attackSpeed = "681332047", accuracy = "803737631", meleeLevels = "9187492",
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
		if slotName == "Ring 1" or slotName == "Gloves" then w(STAT.physAttack, 1.5) end
		if slotName == "Gloves" or slotName == "Ring 1" then w(STAT.attackSpeed, 1.5) end
		if needs.melee and (slotName == "Gloves" or slotName == "Amulet") then w(STAT.meleeLevels, 12) end
	end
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

-- trade listing JSON -> item text PoB can parse (same layout as PoB's own TradeQueryRequests)
local function modText(m)
	if type(m) == "table" then
		local s = ""
		for flag, on in pairs(m.flags or {}) do if on then s = s .. "{" .. flag .. "}" end end
		return s .. escapeGGGString(m.description or "")
	end
	return escapeGGGString(tostring(m))
end
function U.itemText(item)
	local L = {}
	local function add(s) L[#L + 1] = s end
	local props = {}
	for _, p in ipairs(item.properties or {}) do
		local name = escapeGGGString(p.name or "")
		if p.values and p.values[1] then props[name] = p.values[1][1] end
	end
	local rarity = item.rarity
	if not rarity then rarity = ({ [0] = "Normal", [1] = "Magic", [2] = "Rare", [3] = "Unique" })[item.frameType or 2] end
	add("Rarity: " .. tostring(rarity))
	if item.name and item.name ~= "" then add(escapeGGGString(item.name)) end
	add(escapeGGGString(item.typeLine or item.baseType or ""))
	if props["Charm Slots"] then add("Charm Slots: " .. props["Charm Slots"]) end
	if props["Spirit"] then add("Spirit: " .. props["Spirit"]) end
	if props["Armour"] then add("Armour: " .. props["Armour"]) end
	if props["Evasion Rating"] then add("Evasion: " .. props["Evasion Rating"]) end
	if props["Energy Shield"] then add("Energy Shield: " .. props["Energy Shield"]) end
	if item.ilvl then add("Item Level: " .. item.ilvl) end
	if props["Quality"] then add("Quality: " .. tostring(props["Quality"]):gsub("[^%d]", "")) end
	if item.sockets and #item.sockets > 0 then
		local s = {}
		for _ in ipairs(item.sockets) do s[#s + 1] = "S" end
		add("Sockets: " .. table.concat(s, " "))
	end
	for _, r in ipairs(item.requirements or {}) do
		if escapeGGGString(r.name or "") == "Level" and r.values and r.values[1] then add("LevelReq: " .. r.values[1][1]) end
	end
	local ench, rune, impl = item.enchantMods or {}, item.runeMods or {}, item.implicitMods or {}
	add("Implicits: " .. (#ench + #rune + #impl))
	for _, m in ipairs(ench) do add("{enchant}" .. modText(m)) end
	for _, m in ipairs(rune) do add("{enchant}{rune}" .. modText(m)) end
	for _, m in ipairs(impl) do add(modText(m)) end
	for _, key in ipairs({ "fracturedMods", "explicitMods", "desecratedMods", "craftedMods" }) do
		for _, m in ipairs(item[key] or {}) do add(modText(m)) end
	end
	if item.mirrored then add("Mirrored") end
	if item.corrupted then add("Corrupted") end
	return table.concat(L, "\n")
end

-- one candidate's value, from compare.lua's result for its best slot
local function rate(entry)
	local by = {}
	for _, st in ipairs(entry.stats or {}) do by[st.key] = st end
	local function d(k) local s = by[k] return s and (s.after - s.before) or 0 end
	local resGain = d("FireResist") + d("ColdResist") + d("LightningResist")
	local main
	for _, s in ipairs(entry.skills or {}) do if s.main then main = s end end
	main = main or (entry.skills or {})[1]
	local dpsPct = main and main.pct or 0
	local score = resGain + 0.3 * d("Life") + 0.3 * d("EnergyShield") + 1.5 * dpsPct + 0.25 * d("ChaosResist")
	return {
		score = score, res = resGain, life = d("Life"), es = d("EnergyShield"), chaos = d("ChaosResist"),
		dpsPct = dpsPct, skill = main and main.name, move = d("MovementSpeedMod"),
	}
end

local function currencyShort(c)
	return ({ exalted = "ex", divine = "div", chaos = "c", regal = "regal", alch = "alch", annul = "annul", aug = "aug", transmute = "transm" })[c] or tostring(c or "?")
end

-- search one slot; returns display lines (view.lua format)
function U.slot(slotName, opts, http, request, compare)
	opts = opts or {}
	local out = {}
	local function add(...) local t = { ... } for i = 1, #t do t[i] = clean(t[i]) end out[#out + 1] = table.concat(t, "\t") end
	local label = slotName
	for _, s in ipairs(U.SLOTS) do if s.slot == slotName then label = s.label end end
	if not CATEGORY[slotName] then add("E", "bad", "Can't search slot " .. slotName) return table.concat(out, "\n") end
	local itemsTab = build.itemsTab
	local cur = itemsTab.slots[slotName] and itemsTab.items[itemsTab.slots[slotName].selItemId]
	local needs = U.needs()
	local q = U.buildQuery(slotName, needs, opts)
	local league = opts.league or "Standard"
	local HOST = opts.host or "https://www.pathofexile.com/"
	local enc = league:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end)
	add("S", "dim", label .. (cur and ("  ·  now: " .. clean(cur.name)) or "  ·  empty"))
	local status, body, err, res
	if U.weightTooComplex then
		-- the full search already failed this session: go straight to the simple one (saves a rate-limited request)
		res = { error = { message = "too complex" } }
	else
		status, body, err = request(http, "search", "POST", HOST .. "api/trade2/search/poe2/" .. enc, dkjson.encode(q), opts.maxWait or 30)
		res = body and dkjson.decode(body)
	end
	-- "Query is too complex": logged-out searches (the app never logs in) get a much smaller budget, and a
	-- weighted sum is expensive. Fall back to one pseudo stat (total resistances, or total life when capped),
	-- sorted by that stat; PoB still does the real ranking of the results.
	local function tooComplex() return not err and res and res.error and tostring(res.error.message or ""):lower():find("complex") end
	local simple = false
	if tooComplex() then
		U.weightTooComplex = true
		local _, anyGap = U.buildQuery(slotName, needs, opts)
		local pid = anyGap and "pseudo.pseudo_total_elemental_resistance" or "pseudo.pseudo_total_life"
		q.query.stats = { { type = "and", filters = { { id = pid, value = { min = 1 } } } } }
		q.sort = { ["stat." .. pid] = "desc" }
		simple = anyGap and "total elemental resistance" or "total life"
		status, body, err = request(http, "search", "POST", HOST .. "api/trade2/search/poe2/" .. enc, dkjson.encode(q), opts.maxWait or 30)
		res = body and dkjson.decode(body)
	end
	if simple and not err and res and res.error then
		-- last resort (still too complex, or the pseudo stat isn't known): no stat filter, cheapest wearable items in the price range
		q.query.stats = nil
		q.sort = { price = "asc" }
		simple = "price only"
		status, body, err = request(http, "search", "POST", HOST .. "api/trade2/search/poe2/" .. enc, dkjson.encode(q), opts.maxWait or 30)
		res = body and dkjson.decode(body)
	end
	if simple and res and not res.error then add("N", "dim", "Simple search (" .. simple .. "): the trade site's logged-out limit is too small for the full one.") end
	if err then add("N", "bad", err) return table.concat(out, "\n") end
	if not res or status ~= 200 then
		add("N", "bad", "Search failed: " .. (res and res.error and res.error.message or ("HTTP " .. tostring(status))))
		return table.concat(out, "\n")
	end
	local link = HOST .. "trade2/search/poe2/" .. enc .. "/" .. tostring(res.id)
	if not res.result or #res.result == 0 then
		add("N", "dim", "Nothing listed in your price range.")
		add("U", "good", "Open search on the trade site", link)
		return table.concat(out, "\n")
	end
	local ids = {}
	for i = 1, math.min(opts.fetch or 10, #res.result) do ids[#ids + 1] = res.result[i] end
	local fStatus, fBody, fErr = request(http, "fetch", "GET", HOST .. "api/trade2/fetch/" .. table.concat(ids, ",") .. "?query=" .. res.id, nil, opts.maxWait or 30)
	local fres = fBody and dkjson.decode(fBody)
	if fErr or not fres or not fres.result then
		add("N", "bad", fErr or ("Couldn't read the listings (HTTP " .. tostring(fStatus) .. ")."))
		add("U", "good", "Open search on the trade site", link)
		return table.concat(out, "\n")
	end
	local cands = {}
	for _, r in ipairs(fres.result) do
		if r and r.item and r.listing then
			local text = U.itemText(r.item)
			local ok, cmp = pcall(compare, text, {})
			if ok and cmp and cmp.slots and #cmp.slots > 0 then
				local best
				for _, e in ipairs(cmp.slots) do
					if #(e.requirements or {}) == 0 then
						local rt = rate(e)
						rt.slot = e.slot
						if not best or rt.score > best.score then best = rt end
					end
				end
				if best and best.score > (opts.minScore or 1) then
					local p = r.listing.price or {}
					best.name = (r.item.name and r.item.name ~= "" and (escapeGGGString(r.item.name) .. ", ") or "") .. escapeGGGString(r.item.typeLine or "")
					best.rarity = (cmp.item and cmp.item.rarity) or "RARE"
					best.amount = (p.amount or 1e9) * (p.currency == "divine" and 100 or 1)
					best.price = p.amount and (fmt(p.amount) .. " " .. currencyShort(p.currency)) or "no price"
					best.whisper = r.listing.whisper
					cands[#cands + 1] = best
				end
			end
		end
	end
	table.sort(cands, function(a, b)
		if math.abs(a.score - b.score) > 0.5 then return a.score > b.score end
		return a.amount < b.amount
	end)
	if #cands == 0 then
		add("N", "dim", string.format("No upgrade among the %d best matches.", #ids))
	end
	local RAR = { NORMAL = "normal", MAGIC = "magic", RARE = "rare", UNIQUE = "unique" }
	for i = 1, math.min(opts.show or 3, #cands) do
		local c = cands[i]
		local gains = {}
		if math.abs(c.res) >= 1 then gains[#gains + 1] = string.format("%+d res", math.floor(c.res + 0.5)) end
		if math.abs(c.life) >= 1 then gains[#gains + 1] = string.format("%+d life", math.floor(c.life + 0.5)) end
		if math.abs(c.es) >= 1 then gains[#gains + 1] = string.format("%+d ES", math.floor(c.es + 0.5)) end
		if math.abs(c.chaos) >= 1 then gains[#gains + 1] = string.format("%+d chaos", math.floor(c.chaos + 0.5)) end
		add("N", RAR[c.rarity] or "text", string.format("%d. %s%s", i, c.name, (label == "Rings" and c.slot) and ("  (" .. c.slot .. ")") or ""))
		local dps = (math.abs(c.dpsPct) >= 0.1) and string.format("%+.1f%% DPS", c.dpsPct) or ""
		add("L", c.dpsPct < -0.1 and "bad" or "good", c.price, table.concat(gains, ", "), dps)
		if c.whisper then add("U", "good", "Copy whisper to clipboard", c.whisper) end
	end
	add("U", "good", "Open search on the trade site", link)
	return table.concat(out, "\n")
end

return U
