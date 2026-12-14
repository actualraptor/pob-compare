-- PoB Compare engine loop. Started by the overlay as:
--   pobengine.exe "<PoB folder>" "<engine folder>\server.lua" "<ipc folder>" <overlay pid>
-- Request file req.txt (written by rename, so never half-read):
--   key=value lines (id, cmd, build, stamp, log, file=path|stamp ...), then a line "---", then the item text.
-- Response file resp.txt: first line "id=<n>", then tab-separated display lines (see view.lua).
local ENGINE = (arg[0]:gsub("\\", "/")):match("^(.*)/[^/]*$") or "."
local IPC, PARENT = arg[1], tonumber(arg[2] or "")
local function path(n) return IPC .. "/" .. n end
local function readFile(p) local f = io.open(p, "rb"); if not f then return nil end local s = f:read("*a"); f:close(); return s end
local function writeAtomic(name, text)
	local tmp = path(name .. ".tmp")
	local f = assert(io.open(tmp, "wb")); f:write(text); f:close()
	os.remove(path(name)); assert(os.rename(tmp, path(name)))
end
local logf = io.open(path("engine.log"), "w")
local function log(...) if logf then logf:write(os.date("%H:%M:%S "), string.format(...), "\n"); logf:flush() end end
local sleep = HostSleep or function(ms) local t = os.clock() + ms / 1000; while os.clock() < t do end end

log("starting")
local ok, err = pcall(dofile, ENGINE .. "/HeadlessWrapper.lua")
if not ok then
	log("PoB failed to start: %s", tostring(err))
	writeAtomic("status.txt", "ready=0\nerror=Path of Building failed to start: " .. tostring(err):gsub("\n", " "))
	return
end
local C = dofile(ENGINE .. "/compare.lua")
local PRICE = dofile(ENGINE .. "/price.lua")
local UPG = dofile(ENGINE .. "/upgrades.lua")

-- HTTP through curl (built into Windows 10/11 as curl.exe). Settings go in a config file so nothing in
-- the URL is touched by the command shell. The engine's console is hidden, so no window flashes.
local CURL = (package.config:sub(1, 1) == "\\") and "curl.exe" or "curl"
local function fwd(p) return (p:gsub("\\", "/")) end
local function curlHttp(method, url, body)
	local cfg, hdr, out, bf = path("curl.cfg"), path("curl.hdr"), path("curl.out"), path("curl.body")
	os.remove(hdr); os.remove(out)
	local lines = {
		'url = "' .. url .. '"', "silent", "show-error", "max-time = 20",
		'user-agent = "PoBCompare/1.0 (personal price-check overlay)"',
		'header = "Accept: application/json"',
		'dump-header = "' .. fwd(hdr) .. '"', 'output = "' .. fwd(out) .. '"',
	}
	if method == "POST" then
		local f = assert(io.open(bf, "wb")); f:write(body or ""); f:close()
		lines[#lines + 1] = 'request = "POST"'
		lines[#lines + 1] = 'header = "Content-Type: application/json"'
		lines[#lines + 1] = 'data-binary = "@' .. fwd(bf) .. '"'
	end
	local f = assert(io.open(cfg, "wb")); f:write(table.concat(lines, "\n"), "\n"); f:close()
	local rc = os.execute(CURL .. ' -K "' .. cfg .. '"')
	local headers, resp = readFile(hdr), readFile(out)
	local status
	if headers then
		for code in headers:gmatch("HTTP/[%d%.]+ (%d+)") do status = tonumber(code) end
	end
	if not status then return nil, headers, resp, "Couldn't reach the trade site (curl exit " .. tostring(rc) .. "). Check your internet connection." end
	return status, headers, resp
end
local V = dofile(ENGINE .. "/view.lua")
local loaded = { path = nil, stamp = nil }

local function parseRequest(raw)
	raw = raw:gsub("\r\n", "\n")
	local head, body = raw:match("^(.-)\n%-%-%-\n(.*)$")
	head = head or raw
	local req = { files = {}, logs = {}, item = body or "" }
	for line in (head .. "\n"):gmatch("(.-)\n") do
		local k, v = line:match("^(%w+)=(.*)$")
		if k == "file" then
			local p, st = v:match("^(.*)|(%d+)$")
			if p then req.files[#req.files + 1] = { path = p, stamp = st } end
		elseif k == "log" then req.logs[#req.logs + 1] = v
		elseif k then req[k] = v end
	end
	return req
end

-- read the header of a PoB build file without loading it
local function buildInfo(p)
	local f = io.open(p, "rb"); if not f then return nil end
	local s = f:read("*a") or ""; f:close()
	local b = s:match("<Build ([^>]*)>") or ""
	local imp = s:match("<Import ([^>]*)>") or ""
	local function attr(str, a) return str:match(a .. '="([^"]*)"') end
	return {
		path = p, name = (p:gsub("\\", "/")):match("([^/]+)%.xml$") or p,
		level = tonumber(attr(b, "level") or ""), class = attr(b, "className"), asc = attr(b, "ascendClassName"),
		hash = attr(imp, "lastCharacterHash"),
	}
end

local function ensureBuild(p, stamp)
	if loaded.path == p and loaded.stamp == stamp then return true end
	local xmlText = readFile(p)
	if not xmlText then return nil, "Can't read build file: " .. p end
	local name = (p:gsub("\\", "/")):match("([^/]+)%.xml$") or "build"
	local t0 = os.clock()
	local lok, lerr = pcall(loadBuildFromXML, xmlText, name)
	if not lok or not build or not build.calcsTab or not build.calcsTab.mainOutput then
		loaded.path = nil
		return nil, "PoB couldn't load this build: " .. tostring(lerr or launch.promptMsg)
	end
	loaded.path, loaded.stamp = p, stamp
	log("loaded %s in %.2fs", name, os.clock() - t0)
	return true
end

-- list builds with their character and freshness; also used to pick the "auto" build
local function listBuilds(req)
	local chars = V.charLevels(req.logs)
	local list = {}
	for _, f in ipairs(req.files) do
		local info = buildInfo(f.path)
		if info and info.level then
			info.stamp = f.stamp
			info.charName, info.char = V.charForHash(chars, info.hash)
			info.age, info.ageSec = V.age(f.stamp)
			list[#list + 1] = info
		end
	end
	return list, chars
end

local function pickAuto(list)
	local best
	for _, b in ipairs(list) do
		if b.char and (not best or not best.char or b.char.seq > best.char.seq or (b.char.seq == best.char.seq and (b.stamp or "") > (best.stamp or ""))) then best = b end
	end
	if not best then
		for _, b in ipairs(list) do if not best or (b.stamp or "") > (best.stamp or "") then best = b end end
	end
	return best
end

local function freshnessWarnings(info)
	local w = {}
	if info and info.char and info.level and info.char.level > info.level then
		w[#w + 1] = string.format("PoB build is level %d, %s is level %d now. Re-import in PoB (Import tab), then save.", info.level, info.charName, info.char.level)
	end
	if info and info.ageSec and info.ageSec > 86400 then
		w[#w + 1] = "Build last saved " .. info.age .. "."
	end
	return w
end

-- pick the build (auto or chosen) and make sure it is loaded; returns info or nil, error
local function selectBuild(req)
	local info
	if req.build == "auto" then
		local list = listBuilds(req)
		info = pickAuto(list)
		if not info then return nil, "No PoB builds found. Pick your Builds folder in the tray menu." end
		req.build, req.stamp = info.path, info.stamp
	else
		local list = listBuilds({ files = { { path = req.build, stamp = req.stamp } }, logs = req.logs })
		info = list[1] or { path = req.build, name = req.build }
	end
	local bok, berr = ensureBuild(req.build, req.stamp)
	if not bok then return nil, berr end
	return info
end

-- the trade league: settings.ini, else the league the PoB build was imported from
local function leagueFor(req, info)
	if req.league and req.league ~= "" then return req.league end
	local p = info and info.path or (req.build ~= "auto" and req.build)
	if p then
		local f = io.open(p, "rb")
		if f then local s = f:read("*a"); f:close(); return s:match('<Import [^>]*lastLeague="([^"]+)"') end
	end
end

local function handle(req)
	if req.cmd == "ping" then return "N\tdim\tpong" end
	if req.cmd == "builds" then
		local list = listBuilds(req)
		table.sort(list, function(a, b) return (a.stamp or "") > (b.stamp or "") end)
		local auto = pickAuto(list)
		local lines = {}
		for _, b in ipairs(list) do
			local charTxt = b.charName and string.format("%s (now %d)", b.charName, b.char.level) or ""
			lines[#lines + 1] = table.concat({ "B", b.path, b.name, string.format("%s %s", b.asc or b.class or "", b.level and ("lvl " .. b.level) or ""), charTxt, b.age or "", (auto == b) and "auto" or "" }, "\t")
		end
		return table.concat(lines, "\n")
	end
	if req.cmd == "compare" then
		local info, berr = selectBuild(req)
		if not info then return "E\tbad\t" .. berr end
		local t0 = os.clock()
		local res = C.compare(req.item or "", { quality20 = req.quality20 == "1" })
		local ms = math.floor((os.clock() - t0) * 1000)
		local footer = string.format("vs %s  ·  %s lvl %s%s  ·  %d ms", info and info.name or "build", build.spec.curAscendClassName or build.spec.curClassName or "", tostring(build.characterLevel),
			(info and info.age) and ("  ·  saved " .. info.age) or "", ms)
		return V.render(res, { warnings = freshnessWarnings(info), footer = footer })
	end
	if req.cmd == "price" then
		local league = req.league ~= "" and req.league or nil
		if not league and req.build then
			local info
			if req.build == "auto" then info = pickAuto(listBuilds(req)) else info = buildInfo(req.build) end
			if info and info.path then
				local f = io.open(info.path, "rb")
				if f then local s = f:read("*a"); f:close(); league = s:match('<Import [^>]*lastLeague="([^"]+)"') end
			end
		end
		local t0 = os.clock()
		local popts = { league = league or "Standard", status = req.status ~= "" and req.status or nil, maxWait = tonumber(req.maxwait or "") or 3 }
		if req.sel then
			-- the player's own picks from the tick boxes: sel=1,0,1  mins=38,,25  (blank = no minimum)
			local sel = { on = {}, min = {} }
			local i = 0
			for v in (req.sel .. ","):gmatch("([^,]*),") do i = i + 1; sel.on[i] = (v == "1") end
			i = 0
			for v in ((req.mins or "") .. ","):gmatch("([^,]*),") do i = i + 1; sel.min[i] = tonumber(v) end
			popts.sel = sel
			popts.base = req.base == "1"
			popts.ilvlOn, popts.ilvl = req.ilvlon == "1", tonumber(req.ilvl or "")
			popts.defOn, popts.def = req.defon == "1", tonumber(req.def or "")
		end
		local r = PRICE.check(req.item or "", popts,
			req.mockhttp and req.mockhttp ~= "" and function(m, u, b) return curlHttp(m, req.mockhttp .. u:gsub("^https://www%.pathofexile%.com", ""), b) end or curlHttp)
		log("price check in %.2fs", os.clock() - t0)
		return r
	end
	if req.cmd == "upgrade" then
		local info, berr = selectBuild(req)
		if not info then return "E\tbad\t" .. berr end
		local league = leagueFor(req, info) or "Standard"
		if league:lower():find("ssf") or league:lower():find("solo self") then
			return "E\tbad\tYour build is in an SSF league, which has no trade. Set [trade] league= in settings.ini."
		end
		local lines = {}
		if req.first == "1" then
			local n = UPG.needs()
			local gaps = {}
			for _, k in ipairs({ "fire", "cold", "lightning" }) do if n.res[k] > 0 then gaps[#gaps + 1] = string.format("%s %d%% short", k, math.floor(n.res[k] + 0.5)) end end
			lines[#lines + 1] = "H\ttitle\tUpgrades for " .. tostring(info.name or "build") .. "  ·  level " .. tostring(build.characterLevel)
			lines[#lines + 1] = "N\tdim\t" .. (#gaps > 0 and ("Resistances: " .. table.concat(gaps, ", ") .. ". Searching for those first, then life and damage.") or "Resistances are capped: searching for life and damage.")
			lines[#lines + 1] = string.format("N\tdim\t%s  ·  up to %s %s  ·  ranked by PoB", league, tostring(req.maxprice or "?"), req.currency or "exalted")
		end
		if req.slot == "Helmet" then lines[#lines + 1] = "C\ttitle\tArmour"
		elseif req.slot == "Amulet" then lines[#lines + 1] = "C\ttitle\tJewellery" end
		local t0 = os.clock()
		local http = req.mockhttp and req.mockhttp ~= "" and function(m, u, b) return curlHttp(m, req.mockhttp .. u:gsub("^https://www%.pathofexile%.com", ""), b) end or curlHttp
		local r = UPG.slot(req.slot or "", {
			league = league, status = req.status ~= "" and req.status or nil,
			maxPrice = tonumber(req.maxprice or ""), currency = req.currency ~= "" and req.currency or nil,
			maxWait = tonumber(req.maxwait or "") or 30,
		}, http, PRICE.request, C.compare)
		log("upgrade %s in %.2fs", tostring(req.slot), os.clock() - t0)
		lines[#lines + 1] = r
		return table.concat(lines, "\n")
	end
	if req.cmd == "quit" then return "N\tdim\tbye" end
	return "E\tbad\tunknown command " .. tostring(req.cmd)
end

writeAtomic("status.txt", "ready=1\npob=" .. tostring(launch.versionNumber))
log("ready (PoB %s)", tostring(launch.versionNumber))
while true do
	local raw = readFile(path("req.txt"))
	if raw then
		os.remove(path("req.txt"))
		local req = parseRequest(raw)
		local hok, r = pcall(handle, req)
		if not hok then log("error: %s", tostring(r)); r = "E\tbad\tEngine error: " .. tostring(r):gsub("[\r\n\t]", " ") end
		writeAtomic("resp.txt", "id=" .. tostring(req.id or "") .. "\n" .. r)
		if req.cmd == "quit" then break end
	else
		if PARENT and HostAlive and not HostAlive(PARENT) then log("overlay gone, exiting") break end
		sleep(25)
	end
end
