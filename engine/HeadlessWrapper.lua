-- Headless host for Path of Building (PoE2): stubs the SimpleGraphic API so the calc engine runs without a window.
-- Run with the working directory set to the PoB install folder (the one containing Launch.lua).
local callbackTable = {}
local mainObject
function runCallback(name, ...)
	if callbackTable[name] then return callbackTable[name](...)
	elseif mainObject and mainObject[name] then return mainObject[name](mainObject, ...) end
end
function SetCallback(name, func) callbackTable[name] = func end
function GetCallback(name) return callbackTable[name] end
function SetMainObject(obj) mainObject = obj end

local imageHandleClass = {}
imageHandleClass.__index = imageHandleClass
function NewImageHandle() return setmetatable({}, imageHandleClass) end
function imageHandleClass:Load() self.valid = true end
function imageHandleClass:Unload() self.valid = false end
function imageHandleClass:IsValid() return self.valid end
function imageHandleClass:SetLoadingPriority() end
function imageHandleClass:ImageSize() return 1, 1 end

function RenderInit() end
function GetScreenSize() return 1920, 1080 end
function GetScreenScale() return 1 end
function GetVirtualScreenSize() return 1920, 1080 end
function GetDPIScaleOverridePercent() return 1 end
function SetDPIScaleOverridePercent() end
function SetClearColor() end
function SetDrawLayer() end
function SetViewport() end
function SetDrawColor() end
function DrawImage() end
function DrawImageQuad() end
function DrawString() end
function DrawStringWidth() return 1 end
function DrawStringCursorIndex() return 0 end
function StripEscapes(text) return (text:gsub("%^%d", ""):gsub("%^x%x%x%x%x%x%x", "")) end
function GetAsyncCount() return 0 end
function NewFileSearch() end
function SetWindowTitle() end
function GetCursorPos() return 0, 0 end
function SetCursorPos() end
function ShowCursor() end
function IsKeyDown() return false end
function Copy() end
function Paste() return "" end
function Deflate() return "" end
function Inflate() return "" end
local t0 = os.clock()
function GetTime() return math.floor((os.clock() - t0) * 1000) end
function GetScriptPath() return "" end
function GetRuntimePath() return "" end
function GetUserPath() return os.getenv("POB_USER_PATH") or os.getenv("TEMP") or "." end
function MakeDir() end
function RemoveDir() end
function SetWorkDir() end
function GetWorkDir() return "" end
function LaunchSubScript() end
function AbortSubScript() end
function IsSubScriptRunning() return false end
function LoadModule(fileName, ...)
	if not fileName:match("%.lua") then fileName = fileName .. ".lua" end
	local func, err = loadfile(fileName)
	if func then return func(...) end
	error("LoadModule() error loading '" .. fileName .. "': " .. err)
end
function PCall(func, ...)
	local ret = { pcall(func, ...) }
	if ret[1] then table.remove(ret, 1); return nil, unpack(ret) end
	return ret[2]
end
function PLoadModule(fileName, ...)
	if not fileName:match("%.lua") then fileName = fileName .. ".lua" end
	local func, err = loadfile(fileName)
	if func then return PCall(func, ...) end
	error("PLoadModule() error loading '" .. fileName .. "': " .. err)
end
function ConPrintf(fmt, ...) if os.getenv("POB_VERBOSE") then io.stderr:write(string.format(fmt, ...) .. "\n") end end
function ConPrintTable() end
function ConExecute() end
function ConClear() end
function SpawnProcess() end
function OpenURL() end
function SetProfiling() end
function Restart() end
function Exit() end
function TakeScreenshot() end
function GetCloudProvider() return nil, nil, nil end

local l_require = require
function require(name)
	if name == "lcurl.safe" or name == "lua-profiler" then return nil end
	return l_require(name)
end

package.path = "lua/?.lua;lua/?/init.lua;" .. package.path
do
	-- Launch.lua starts with a "#@ SimpleGraphic" header line that some LuaJIT builds refuse to parse
	local f = assert(io.open("Launch.lua", "rb")); local src = f:read("*a"); f:close()
	src = src:gsub("^#[^\n]*", "")
	assert(loadstring(src, "@Launch.lua"))()
end
mainObject.continuousIntegrationMode = false
-- never run the updater or write settings from the overlay
mainObject.CheckForUpdate = function() end
runCallback("OnInit")
if mainObject.main then mainObject.main.SaveSettings = function() end end
runCallback("OnFrame")
if mainObject.promptMsg then error("PoB startup failed: " .. tostring(mainObject.promptMsg)) end
build = mainObject.main.modes["BUILD"]

function loadBuildFromXML(xmlText, name)
	mainObject.main:SetMode("BUILD", false, name or "", xmlText)
	runCallback("OnFrame")
	build = mainObject.main.modes["BUILD"]
end
