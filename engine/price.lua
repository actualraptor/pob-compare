-- PoB Compare: price check through the official PoE2 trade API.
-- Query building uses PoB's own "Buy similar" mod -> trade-stat matching; rate limits use PoB's
-- TradeQueryRateLimiter, fed with GGG's X-Rate-Limit headers, so we never go over the limits.
-- HTTP is done by an injected function: http(method, url, body) -> status, headerText, bodyText, err
local dkjson = require("dkjson")
local P = {}

local HOST = "https://www.pathofexile.com/"
P.host = HOST
local limiter = new("TradeQueryRateLimiter"):TradeQueryRateLimiter()
local buySimilar = LoadModule("Classes/CompareBuySimilar")
local tradeHelpers = LoadModule("Classes/TradeHelpers")

local CURRENCY = {
	exalted = "Exalted", divine = "Divine", chaos = "Chaos", regal = "Regal", alch = "Alchemy", annul = "Annulment",
	transmute = "Transmutation", aug = "Augmentation", vaal = "Vaal", chance = "Chance", mirror = "Mirror",
	["gcp"] = "Gemcutter's", ["artificers"] = "Artificer's", ["wisdom"] = "Wisdom",
}
local function currencyName(c) return CURRENCY[c] or (c and (c:gsub("^%l", string.upper))) or "?" end

local function urlEncode(s)
	return (s:gsub("[^%w%-%._~]", function(c) return string.format("%%%02X", c:byte()) end))
end

local function lastHeaderBlock(h)
	h = (h or ""):gsub("\r\n", "\n")
	local last = h
	for block in (h .. "\n\n"):gmatch("(HTTP/[^\n]*\n.-)\n\n") do last = block end
	return last
end

-- one rate-limited request; returns status, body, err
local function request(http, kind, method, url, body, maxWaitSec)
	local policy = limiter:GetPolicyName(kind)
	local now = os.time()
	local nextTime = limiter:NextRequestTime(policy, now)
	if nextTime == 1956528000 then nextTime = now end -- "waiting for first response" marker; we are synchronous
	if nextTime > now then
		if nextTime - now > (maxWaitSec or 3) then
			return nil, nil, string.format("Trade site limit reached. Try again in %d s.", nextTime - now)
		end
		if HostSleep then HostSleep((nextTime - now) * 1000) end
	end
	local id = limiter:InsertRequest(policy)
	local status, headers, resp, err = http(method, url, body)
	limiter:FinishRequest(policy, id)
	if headers and headers ~= "" then
		local block = lastHeaderBlock(headers)
		pcall(limiter.UpdateFromHeader, limiter, block, policy)
	end
	if not status then return nil, nil, err or "No answer from the trade site (check your internet connection)." end
	if status == 429 then
		local ra = tonumber(((headers or ""):match("[Rr]etry%-[Aa]fter:%s*(%d+)"))) or 60
		return status, resp, string.format("Trade site limit reached. Try again in %d s.", ra)
	end
	return status, resp, nil
end

local function itemNameLines(itemText)
	local lines = {}
	for l in (itemText:gsub("\r\n", "\n") .. "\n"):gmatch("(.-)\n") do lines[#lines + 1] = l end
	local cls = itemText:match("Item Class: ([^\n\r]+)")
	local rarity = itemText:match("Rarity: ([^\n\r]+)")
	local i = 1
	while lines[i] and not lines[i]:find("^Rarity:") do i = i + 1 end
	local name1, name2 = lines[i + 1], lines[i + 2]
	if name2 == "--------" then name2 = nil end
	return cls, rarity, name1, name2
end

-- Build the trade query. relax = how many explicit mods may be missing.
function P.buildQuery(itemText, opts, relax)
	opts = opts or {}
	itemText = itemText:gsub("\r\n", "\n")
	local q = { query = { status = { option = opts.status or "available" }, stats = { { type = "and", filters = {} } }, filters = {} },
		sort = { price = "asc" } }
	local info = { mods = {}, skipped = {}, relax = relax or 0 }
	local cls, rarity, name1, name2 = itemNameLines(itemText)
	info.title = name2 and (name1 .. ", " .. name2) or name1
	local ok, item = pcall(function() return new("Item"):Item(itemText) end)
	if not ok or not item or not item.base then item = nil end
	local unid = itemText:find("\nUnidentified%s*\n") or itemText:find("\nUnidentified%s*$")

	local function clean(t) return (tostring(t or "?"):gsub("%^x%x%x%x%x%x%x", ""):gsub("%^%d", "")) end
	-- one row per searchable mod; the overlay shows them as tick boxes with an editable minimum
	local function addModFilters(defaultOn)
		local entries = buySimilar.addModEntries(item, {
			{ list = item.enchantModLines, type = "enchant" },
			{ list = item.explicitModLines, type = "explicit" },
		})
		local filters, idx = {}, 0
		info.entries = {}
		for _, e in ipairs(entries) do
			local line = clean(e.formattedLines and e.formattedLines[1])
			if #e.tradeIds == 0 then
				info.skipped[#info.skipped + 1] = line
			else
				idx = idx + 1
				local defMin
				if e.isOption then defMin = e.value
				elseif e.value and e.value > 0 then
					-- small values (+1 to +5 levels, charges...) must match exactly; bigger rolls at 85%
					defMin = (e.value <= 5) and e.value or math.floor(e.value * (opts.minPct or 0.85))
				end
				local on, mn = defaultOn, defMin
				if opts.sel then on = opts.sel.on[idx] == true; mn = opts.sel.min[idx] end
				info.entries[idx] = { label = line, on = on, min = mn, option = e.isOption }
				if on then
					local function f(id)
						local flt = { id = id }
						if e.isOption then
							flt.value = { min = e.value, max = e.value }
						elseif mn and mn > 0 then
							if e.invert then flt.value = { max = -mn } else flt.value = { min = mn } end
						end
						return flt
					end
					if #e.tradeIds == 1 then
						filters[#filters + 1] = f(e.tradeIds[1])
					else
						-- ambiguous text matches several trade stats: any of them counts
						local grp = { type = "count", value = { min = 1 }, filters = {} }
						for _, id in ipairs(e.tradeIds) do grp.filters[#grp.filters + 1] = f(id) end
						q.query.stats[#q.query.stats + 1] = grp
					end
					info.mods[#info.mods + 1] = line
				end
			end
		end
		-- automatic search: all but `relax` mods must match; your own picks: every ticked mod must match
		local need = opts.sel and #filters or math.max(1, #filters - (relax or 0))
		if #filters > 0 then q.query.stats[1] = { type = "count", value = { min = need }, filters = filters } end
		info.need, info.of = need, #filters
	end
	local ilvl = tonumber(itemText:match("Item Level: (%d+)"))
	-- level requirement as the game reports it ("Requires: Level 28 (unmet), 23 Int"), else PoB's number
	local reqLvl = tonumber(itemText:match("Requires:? Level (%d+)"))
	if not reqLvl and item and item.requirements and (item.requirements.level or 0) > 0 then reqLvl = item.requirements.level end
	-- option: only items with this level requirement or LOWER (low-level items with good rolls sell for more); off by default
	local function addLevelOption()
		if not reqLvl then return end
		local on = opts.sel and opts.lvlOn or false
		local v = opts.sel and opts.lvl or reqLvl
		if on and v then q.query.filters.req_filters = { filters = { lvl = { max = v } } } end
		info.options = info.options or {}
		info.options[#info.options + 1] = { key = "lvl", on = on, value = v, label = "Level requirement at most (item needs " .. reqLvl .. ")" }
	end

	if item and (item.rarity == "UNIQUE" or item.rarity == "RELIC") and not unid then
		q.query.name = (item.title or name1):gsub("^Foulborn%s+", "")
		q.query.type = item.baseName
		info.kind = "unique"
		addModFilters(false)   -- unique rolls are off by default; tick them to price a good roll
		addLevelOption()
	elseif item and item.rarity ~= "UNIQUE" then
		info.kind = "gear"
		local slot = item.GetPrimarySlot and pcall(item.GetPrimarySlot, item) and item:GetPrimarySlot() or nil
		local cat = slot and tradeHelpers.getTradeCategory(slot, item)
		if item.type == "Jewel" then cat = "jewel" end
		if cat then q.query.filters.type_filters = { filters = { category = { option = cat } } } end
		if unid or rarity == "Normal" or rarity == "NORMAL" then
			q.query.type = item.baseName
			info.kind = "base"
			if ilvl then q.query.filters.misc_filters = { filters = { ilvl = { min = ilvl } } } end
		else
			addModFilters(true)
			-- options: same base type (off), item level (off), biggest base defence (on, 85%)
			info.options = {}
			local useBase = opts.sel and opts.base or false
			if useBase then q.query.type = item.baseName end
			info.options[#info.options + 1] = { key = "base", on = useBase, label = "Same base: " .. tostring(item.baseName) }
			if ilvl then
				local on = opts.sel and opts.ilvlOn or false
				local v = opts.sel and opts.ilvl or ilvl
				if on and v then q.query.filters.misc_filters = { filters = { ilvl = { min = v } } } end
				info.options[#info.options + 1] = { key = "ilvl", on = on, value = v, label = "Item level at least" }
			end
			addLevelOption()
			-- option: crafting base. Only items of the same rarity with no more mods than the ticked ones,
			-- so a magic/rare with two great mods and open slots isn't priced against finished rares. Off by default.
			if item.rarity == "MAGIC" or item.rarity == "RARE" then
				local on = opts.sel and opts.craftOn or false
				if on then
					q.query.filters.type_filters = q.query.filters.type_filters or { filters = {} }
					q.query.filters.type_filters.filters.rarity = { option = item.rarity:lower() }
					q.query.stats[#q.query.stats + 1] = { type = "and", filters = {
						{ id = "pseudo.pseudo_number_of_affix_mods", value = { max = info.need or 0 } } } }
				end
				info.options[#info.options + 1] = { key = "craft", on = on, label = "Crafting base: same rarity, no mods beyond the ticked ones" }
			end
			if item.armourData and item.base and item.base.armour then
				local best, key
				for k, tk in pairs({ Armour = "ar", Evasion = "ev", EnergyShield = "es" }) do
					local v = item.armourData[k]
					if v and v > 0 and (not best or v > best) then best, key = v, tk end
				end
				if best then
					local defName = ({ ar = "Armour", ev = "Evasion", es = "Energy Shield" })[key]
					local on = true
					local v = math.floor(best * 0.85)
					if opts.sel then on = opts.defOn and true or false; v = opts.def or v end
					if on and v then
						q.query.filters.equipment_filters = { filters = { [key] = { min = v } } }
						info.defence = string.format("%s %d+", defName, v)
					end
					info.options[#info.options + 1] = { key = "def", on = on, value = v, label = defName .. " at least (item has " .. math.floor(best) .. ")" }
				end
			end
		end
	else
		-- not equipment PoB knows (currency, gems, waystones, fragments, new bases): search by name/base
		info.kind = "name"
		if rarity == "Unique" and name2 then q.query.name = name1; q.query.type = name2
		else q.query.type = name2 or name1 end
		local gemLevel = cls and cls:find("Gem") and tonumber(itemText:match("\nLevel: (%d+)"))
		if gemLevel then q.query.filters.misc_filters = { filters = { gem_level = { min = gemLevel } } }; info.gemLevel = gemLevel end
	end
	if next(q.query.filters) == nil then q.query.filters = nil end
	return q, info
end

local function ago(iso)
	local y, mo, d, h, mi, s = tostring(iso or ""):match("(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
	if not y then return "" end
	local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) })
	-- trade times are UTC; os.time() reads the table as local time, so correct by the local UTC offset
	local now = os.time()
	local utcNow = os.time(os.date("!*t", now))
	local diff = os.difftime(now, t) - os.difftime(now, utcNow)
	if diff < 3600 then return string.format("%d min", math.max(0, math.floor(diff / 60))) end
	if diff < 86400 then return string.format("%d h", math.floor(diff / 3600)) end
	return string.format("%d d", math.floor(diff / 86400))
end

local function fmtAmount(a)
	if not a then return "?" end
	if a == math.floor(a) then return string.format("%d", a) end
	return string.format("%.2f", a):gsub("0+$", ""):gsub("%.$", "")
end

-- Filter rows the overlay turns into tick boxes:  M = mod (index, on, min, label),  O = option (key, on, value, label)
local function addFilterRows(add, info)
	if not info.entries or (#info.entries == 0 and not info.options) then return end
	add("S", "dim", "Search filters  (tick, edit, then Search again)")
	for i, e in ipairs(info.entries) do
		add("M", e.on and "text" or "dim", i, e.on and 1 or 0, e.option and "" or (e.min or ""), e.label)
	end
	for _, m in ipairs(info.skipped or {}) do add("L", "dim", "(can't be searched) " .. m, "", "") end
	for _, o in ipairs(info.options or {}) do
		add("O", o.on and "text" or "dim", o.key, o.on and 1 or 0, o.value or "", o.label)
	end
	add("R", "good", "Search again")
end

-- Full price check. Returns display lines (same format as view.lua).
function P.check(itemText, opts, http)
	opts = opts or {}
	local league = opts.league or "Standard"
	local out = {}
	local function add(...) local t = { ... } for i = 1, #t do t[i] = tostring(t[i] or ""):gsub("[\t\r\n]", " ") end out[#out + 1] = table.concat(t, "\t") end
	local q, info = P.buildQuery(itemText, opts, opts.relax or 1)
	add("H", "title", info.title or "Item")
	if league:lower():find("ssf") or league:lower():find("solo self") then
		add("E", "bad", "Your build is in an SSF league, which has no trade. Set [trade] league= in settings.ini.")
		return table.concat(out, "\n")
	end
	local searchUrl = HOST .. "api/trade2/search/poe2/" .. urlEncode(league)
	local status, body, err = request(http, "search", "POST", searchUrl, dkjson.encode(q), opts.maxWait)
	local res = body and dkjson.decode(body)
	-- too narrow: one more try with one more mod allowed to be missing
	if not opts.sel and not err and res and res.total == 0 and info.of and info.of >= 3 and info.need > 2 then
		local q2, info2 = P.buildQuery(itemText, opts, (opts.relax or 1) + 1)
		local s2, b2, e2 = request(http, "search", "POST", searchUrl, dkjson.encode(q2), opts.maxWait)
		local r2 = b2 and dkjson.decode(b2)
		if not e2 and r2 and r2.result then q, info, status, body, res = q2, info2, s2, b2, r2 end
	end
	if err then add("E", "bad", err) return table.concat(out, "\n") end
	if not res or status ~= 200 then
		local msg = res and res.error and res.error.message or ("HTTP " .. tostring(status))
		add("E", "bad", "Trade search failed: " .. msg)
		return table.concat(out, "\n")
	end
	local link = HOST .. "trade2/search/poe2/" .. urlEncode(league) .. "/" .. tostring(res.id)
	add("C", "title", string.format("%s  ·  %s listed", league, tostring(res.total or 0)))
	if info.kind == "gear" and opts.sel then
		add("N", "dim", string.format("Your filters: %d mod%s%s", info.of or 0, (info.of == 1) and "" or "s", info.defence and (", " .. info.defence) or ""))
	elseif info.kind == "gear" then
		add("N", "dim", info.of and info.of > 0 and string.format("Matching at least %d of %d mods (85%%+ of your rolls)%s", info.need, info.of, info.defence and (", " .. info.defence) or "") or "Searching by item type only")
	elseif info.kind == "unique" then add("N", "dim", (info.of or 0) > 0 and "Same unique with your ticked rolls" or "Same unique, any rolls (tick rolls below to price a good one)")
	elseif info.kind == "base" then add("N", "dim", "Same base, item level or higher")
	else add("N", "dim", "Searching by name" .. (info.gemLevel and (", level " .. info.gemLevel .. "+") or "")) end
	if (res.total or 0) == 0 or not res.result or #res.result == 0 then
		add("V", "warn", "No similar items listed. Untick some mods or lower the minimums, then search again.")
		addFilterRows(add, info)
		add("U", "good", "Open this search on the trade site", link)
		return table.concat(out, "\n")
	end
	local ids = {}
	for i = 1, math.min(10, #res.result) do ids[#ids + 1] = res.result[i] end
	local fStatus, fBody, fErr = request(http, "fetch", "GET", HOST .. "api/trade2/fetch/" .. table.concat(ids, ",") .. "?query=" .. res.id, nil, opts.maxWait)
	local fres = fBody and dkjson.decode(fBody)
	if fErr or not fres or not fres.result then
		add("E", "bad", fErr or ("Couldn't read the listings (HTTP " .. tostring(fStatus) .. ")."))
		add("U", "good", "Open this search on the trade site", link)
		return table.concat(out, "\n")
	end
	local prices = {}
	for _, r in ipairs(fres.result) do
		if r and r.listing and r.listing.price then
			local p = r.listing.price
			prices[#prices + 1] = { amount = p.amount, currency = p.currency, age = ago(r.listing.indexed),
				ilvl = r.item and r.item.ilvl, seller = r.listing.account and r.listing.account.name }
		end
	end
	-- suggestion: the cheapest price that at least 3 of the cheapest listings agree with (skips lone lowballs)
	local counts, order = {}, {}
	for _, p in ipairs(prices) do
		local k = fmtAmount(p.amount) .. " " .. currencyName(p.currency)
		if not counts[k] then counts[k] = 0; order[#order + 1] = k end
		counts[k] = counts[k] + 1
	end
	if #prices >= 3 then
		local third = prices[3]
		add("V", "good", string.format("Sell around %s %s", fmtAmount(third.amount), currencyName(third.currency)))
		add("N", "dim", "(price of the 3rd cheapest listing, so one lowball doesn't set it)")
	elseif #prices > 0 then
		add("V", "warn", string.format("Only %d listed. Cheapest: %s %s", #prices, fmtAmount(prices[1].amount), currencyName(prices[1].currency)))
	end
	add("S", "dim", "Cheapest listings")
	for _, p in ipairs(prices) do
		add("L", "text", fmtAmount(p.amount) .. " " .. currencyName(p.currency), p.ilvl and ("ilvl " .. p.ilvl) or "", p.age)
	end
	addFilterRows(add, info)
	add("U", "good", "Open this search on the trade site", link)
	return table.concat(out, "\n")
end

return P
