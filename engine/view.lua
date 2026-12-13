-- Turns compare results into simple tab-separated display lines for the overlay.
-- Line kinds:  H header | W warning | N note | C column title | V verdict | S section | L row (label, value, delta) | E error
-- Second field is a colour name the overlay maps: text dim good bad warn title rare unique magic normal gem
local V = {}

local function fmtNum(v)
	if v == nil then return "0" end
	local a = math.abs(v)
	if a >= 1000 then return string.format("%.0f", v):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^(-?),", "%1") end
	if a >= 100 or math.floor(v) == v then return string.format("%.0f", v) end
	return string.format("%.1f", v)
end
local function delta(d, pctMode)
	if math.abs(d) < 0.05 then return "", "dim" end
	local s = (d > 0 and "+" or "-") .. fmtNum(math.abs(d)) .. (pctMode and "%" or "")
	return s, d > 0 and "good" or "bad"
end
local function clean(s) return (tostring(s or ""):gsub("[\t\r\n]", " ")) end

function V.charLevels(logPaths)
	-- name -> { level = n, seq = order seen (later = more recent) }
	local chars, seq = {}, 0
	for _, p in ipairs(logPaths or {}) do
		local f = io.open(p, "rb")
		if f then
			local size = f:seek("end")
			local start = math.max(0, size - 4 * 1024 * 1024)
			f:seek("set", start)
			local data = f:read("*a") or ""
			f:close()
			for name, level in data:gmatch("%] : ([^\r\n%(]-) %([^\r\n%)]+%) is now level (%d+)") do
				seq = seq + 1
				local lv = tonumber(level)
				local c = chars[name]
				if not c or lv >= c.level then chars[name] = { level = lv, seq = seq } else c.seq = seq end
			end
		end
	end
	return chars
end

function V.charForHash(chars, hash)
	if not hash or hash == "" then return nil end
	for name, c in pairs(chars) do
		if common.sha1(name) == hash then return name, c end
	end
end

-- parse YYYYMMDDHHMISS (AutoHotkey file time) into seconds-ago text
function V.age(stamp)
	local y, mo, d, h, mi, s = tostring(stamp or ""):match("^(%d%d%d%d)(%d%d)(%d%d)(%d%d)(%d%d)(%d%d)")
	if not y then return nil end
	local t = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) })
	local ago = os.difftime(os.time(), t)
	if ago < 3600 then return string.format("%d min ago", math.max(0, math.floor(ago / 60))), ago end
	if ago < 86400 then return string.format("%.0f h ago", ago / 3600), ago end
	return string.format("%.0f days ago", ago / 86400), ago
end

local RARITY = { NORMAL = "normal", MAGIC = "magic", RARE = "rare", UNIQUE = "unique", RELIC = "unique" }

local covered = {
	"^[%+%-][%d,%.]+ Total Life", "^[%+%-][%d,%.]+ Energy Shield", "^[%+%-][%d,%.]+ Total Mana", "^[%+%-][%d,%.]+ Spirit",
	"Resistance$", "^[%+%-][%d,%.]+ Strength", "^[%+%-][%d,%.]+ Dexterity", "^[%+%-][%d,%.]+ Intelligence",
	"^[%+%-][%d,%.]+ Armour", "^[%+%-][%d,%.]+ Evasion", "Movement Speed", "Total Spirit", "Unreserved Spirit",
	"^[%+%-]0%%? ", "^[%+%-]0%.0 ",
}
local function isCovered(text)
	for _, p in ipairs(covered) do if text:find(p) then return true end end
	return false
end

function V.render(res, ctx)
	local out = {}
	local function add(...) local t = { ... } for i = 1, #t do t[i] = clean(t[i]) end out[#out + 1] = table.concat(t, "\t") end
	ctx = ctx or {}
	if res.error and not res.slots then
		add("E", "bad", res.error)
		if res.detail then add("N", "dim", res.detail) end
	end
	if res.item then add("H", RARITY[res.item.rarity or ""] or "text", res.item.name or "?") end
	for _, w in ipairs(ctx.warnings or {}) do add("W", "warn", w) end
	if res.warning then add("W", "warn", res.warning) end
	if res.note then add("N", "dim", res.note) end
	if res.error and res.slots then add("E", "bad", res.error) end
	for _, slot in ipairs(res.slots or {}) do
		add("C", "title", slot.slot .. (slot.replacing and ("  ·  replacing " .. slot.replacing) or "  ·  empty slot"))
		-- verdict from the main skill
		local main
		for _, s in ipairs(slot.skills) do s.name = s.name:gsub(" Minion$", "") if s.main then main = s end end
		main = main or slot.skills[1]
		if main and main.before > 0 then
			local pct = main.pct or 0
			if pct > 0.05 then add("V", "good", string.format("▲ +%.1f%% %s DPS", pct, main.name))
			elseif pct < -0.05 then add("V", "bad", string.format("▼ %.1f%% %s DPS", pct, main.name))
			else add("V", "dim", "= no change to " .. main.name .. " DPS") end
		end
		for _, r in ipairs(slot.requirements or {}) do add("V", "bad", "Can't equip: needs " .. r) end
		if #slot.skills > 0 then
			add("S", "dim", "DPS" .. ((main and main.minion) and " (per minion)" or ""))
			for _, s in ipairs(slot.skills) do
				local d, c = delta(s.pct or 0, true)
				if s.before == 0 and s.after > 0 then d, c = "new", "good" end
				add("L", c, s.name, fmtNum(s.before) .. " → " .. fmtNum(s.after), d)
			end
		end
		local byKey = {}
		for _, st in ipairs(slot.stats) do byKey[st.key] = st end
		local function statRow(key, label, always)
			local st = byKey[key]
			if not st then return end
			if not always and math.abs(st.after - st.before) < 0.05 then return end
			local d, c = delta(st.after - st.before)
			local val = fmtNum(st.before) .. " → " .. fmtNum(st.after)
			if st.res then
				val = string.format("%s%% → %s%%", fmtNum(st.before), fmtNum(st.after))
				if st.after >= (st.max or 75) then val = val .. " max" elseif c ~= "bad" and st.after < (st.max or 75) then c = (c == "dim") and "warn" or c end
			end
			add("L", c, label or st.label, val, d)
		end
		add("S", "dim", "Defence")
		statRow("Life", nil, true); statRow("EnergyShield", nil, true); statRow("Spirit", nil, true); statRow("Mana")
		statRow("Armour"); statRow("Evasion"); statRow("MovementSpeedMod")
		add("S", "dim", "Resistances")
		statRow("FireResist", "Fire", true); statRow("ColdResist", "Cold", true); statRow("LightningResist", "Lightning", true); statRow("ChaosResist", "Chaos", true)
		local attrs = 0
		for _, k in ipairs({ "Str", "Dex", "Int" }) do local st = byKey[k] if st and math.abs(st.after - st.before) >= 0.5 then attrs = attrs + 1 end end
		if attrs > 0 then add("S", "dim", "Attributes"); statRow("Str", "Strength"); statRow("Dex", "Dexterity"); statRow("Int", "Intelligence") end
		local extra = {}
		for _, p in ipairs(slot.pob or {}) do
			if p.section == "Player" and not isCovered(p.text) then extra[#extra + 1] = p end
			if p.section == "Minion" and (p.text:find("Total Life") or p.text:find("Energy Shield")) then extra[#extra + 1] = { text = "Minion " .. p.text:gsub("^([%+%-][%d,%.]+) Total ", "%1 "), good = p.good, bad = p.bad } end
		end
		if #extra > 0 then
			add("S", "dim", "Other changes (PoB)")
			for i, p in ipairs(extra) do
				if i > 8 then add("N", "dim", string.format("… %d more in PoB", #extra - 8)) break end
				add("L", p.good and "good" or (p.bad and "bad" or "text"), p.text, "", "")
			end
		end
	end
	if ctx.footer then add("F", "dim", ctx.footer) end
	return table.concat(out, "\n")
end

return V
