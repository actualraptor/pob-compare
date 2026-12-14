; PoB Compare: hover an item in Path of Exile 2, press F2, see what it does to your Path of Building build.
; Requires AutoHotkey v2 (https://www.autohotkey.com). Settings live in settings.ini next to this script.
#Requires AutoHotkey v2.0
#SingleInstance Force
Persistent
SetWorkingDir A_ScriptDir
CoordMode "Mouse", "Screen"

global VERSION := "1.1.0"
global APP := "PoB Compare"
global INI := A_ScriptDir "\settings.ini"
global IPC := A_Temp "\PoBCompare"
global EnginePid := 0
global ReqId := 0
global OverlayGui := 0
global OverlayMouseX := 0, OverlayMouseY := 0
global OverlayNeedsGame := true
global OverlayMoved := false, OverlayLastX := 0, OverlayLastY := 0, OverlayCloseHwnd := 0
global PriceForm := 0             ; tick boxes / edits of the price window, for "Search again"
global OverlayClickable := Map()   ; controls that take clicks (close button, links), never start a drag
global PickerGui := 0

global PobDir := IniRead(INI, "paths", "pob", "")
global BuildsDir := IniRead(INI, "paths", "builds", "")
global GameLogs := IniRead(INI, "paths", "gamelogs", "")
global ActiveBuild := IniRead(INI, "build", "active", "auto")
global KeyCompare := IniRead(INI, "keys", "compare", "F2")
global KeyPicker := IniRead(INI, "keys", "picker", "^F2")
global KeyClipboard := IniRead(INI, "keys", "clipboard", "^+F2")
global KeyPrice := IniRead(INI, "keys", "price", "F3")
global KeyUpgrades := IniRead(INI, "keys", "upgrades", "F4")
global UpgradeMaxPrice := IniRead(INI, "upgrades", "max_price", "10")
global UpgradeCurrency := IniRead(INI, "upgrades", "currency", "exalted")
global TradeLeague := IniRead(INI, "trade", "league", "")
global TradeStatus := IniRead(INI, "trade", "status", "available")
global Quality20 := IniRead(INI, "options", "quality20", "0")
global CloseDistance := Integer(IniRead(INI, "options", "close_distance", "150"))
global Sticky := IniRead(INI, "options", "sticky", "1") = "1"

global COLORS := Map("text", "D8D8D8", "dim", "8C8C8C", "good", "4CFF88", "bad", "FF5E5E", "warn", "F2C440"
	, "title", "FFFFFF", "rare", "FFFF77", "unique", "D9813A", "magic", "8C8CFF", "normal", "C8C8C8")

GroupAdd "PoE", "ahk_class POEWindowClass"
GroupAdd "PoE", "ahk_exe PathOfExileSteam.exe"
GroupAdd "PoE", "ahk_exe PathOfExile.exe"
GroupAdd "PoE", "ahk_exe PathOfExile_x64.exe"
GroupAdd "PoE", "ahk_exe PathOfExile_x64Steam.exe"

SetupPaths()
SetupTray()
HotIfWinActive "ahk_group PoE"
Hotkey KeyCompare, CompareHovered
Hotkey KeyPrice, PriceHovered
HotIf
Hotkey KeyUpgrades, FindUpgrades
Hotkey KeyPicker, ShowPicker
Hotkey KeyClipboard, CompareClipboard
OnExit StopEngine
OnMessage 0x201, OverlayDrag   ; left mouse down: drag the compare window
OnMessage 0x232, (*) => RememberOverlayPos()   ; WM_EXITSIZEMOVE: drag finished
StartEngine()
TrayTip "Hover an item and press " KeyCompare " to compare, " KeyPrice " for prices. " KeyUpgrades " finds upgrades.  " KeyPicker " picks the build.", APP
return

; ---------------------------------------------------------------- setup

SetupPaths() {
	global PobDir, BuildsDir
	if !(PobDir != "" && FileExist(PobDir "\lua51.dll") && FileExist(PobDir "\Launch.lua")) {
		PobDir := ""
		for cand in [A_AppData "\Path of Building Community (PoE2)", A_ProgramFiles "\Path of Building Community (PoE2)"] {
			if FileExist(cand "\lua51.dll") && FileExist(cand "\Launch.lua") {
				PobDir := cand
				break
			}
		}
		if PobDir = "" {
			MsgBox "Couldn't find Path of Building (PoE2). Pick the folder that contains 'Path of Building-PoE2.exe'.", APP
			sel := DirSelect(, 0, "Path of Building (PoE2) install folder")
			if sel = "" || !FileExist(sel "\lua51.dll")
				ExitApp
			PobDir := sel
		}
		IniWrite PobDir, INI, "paths", "pob"
	}
	if !(BuildsDir != "" && DirExist(BuildsDir)) {
		BuildsDir := ""
		settings := A_MyDocuments "\Path of Building (PoE2)\Settings.xml"
		if FileExist(settings) {
			xml := FileRead(settings, "UTF-8")
			if RegExMatch(xml, 'buildPath="([^"]+)"', &m) && DirExist(m[1])
				BuildsDir := m[1]
		}
		if BuildsDir = "" && DirExist(A_MyDocuments "\Path of Building (PoE2)\Builds")
			BuildsDir := A_MyDocuments "\Path of Building (PoE2)\Builds"
		if BuildsDir = "" {
			MsgBox "Couldn't find your PoB builds folder. Pick the folder with your build .xml files.", APP
			sel := DirSelect(, 0, "Path of Building builds folder")
			if sel = ""
				ExitApp
			BuildsDir := sel
		}
		IniWrite RTrim(BuildsDir, "\/"), INI, "paths", "builds"
	}
	BuildsDir := RTrim(BuildsDir, "\/")
	PobDir := RTrim(PobDir, "\/")
}

FindGameLogs() {
	global GameLogs
	if GameLogs != "" && DirExist(GameLogs)
		return GameLogs
	try {
		exe := WinGetProcessPath("ahk_group PoE")
		SplitPath exe, , &dir
		if DirExist(dir "\logs") {
			GameLogs := dir "\logs"
			IniWrite GameLogs, INI, "paths", "gamelogs"
			return GameLogs
		}
	}
	for cand in [A_ProgramFiles " (x86)\Steam\steamapps\common\Path of Exile 2\logs", "C:\Program Files (x86)\Grinding Gear Games\Path of Exile 2\logs"] {
		if DirExist(cand) {
			GameLogs := cand
			IniWrite GameLogs, INI, "paths", "gamelogs"
			return GameLogs
		}
	}
	return ""
}

SetupTray() {
	tray := A_TrayMenu
	tray.Delete()
	tray.Add("Choose build...", ShowPicker)
	tray.Add("Open Path of Building", OpenPoB)
	tray.Add()
	tray.Add("Find upgrades on trade (" KeyUpgrades ")", FindUpgrades)
	tray.Add("Compare item on clipboard", CompareClipboard)
	tray.Add("Restart engine", RestartEngine)
	tray.Add("Show engine log", (*) => FileExist(IPC "\engine.log") ? Run('notepad.exe "' IPC '\engine.log"') : MsgBox("No log yet.", APP))
	tray.Add("Edit settings.ini", EditSettings)
	tray.Add("Reload (apply settings)", (*) => Reload())
	tray.Add()
	tray.Add("About / updates (v" VERSION ")", (*) => Run("https://github.com/actualraptor/pob-compare/releases"))
	tray.Add("Exit", (*) => ExitApp())
	tray.Default := "Choose build..."
	A_IconTip := APP " " VERSION
}

EditSettings(*) {
	if !FileExist(INI) {
		IniWrite KeyCompare, INI, "keys", "compare"
		IniWrite KeyPicker, INI, "keys", "picker"
		IniWrite KeyClipboard, INI, "keys", "clipboard"
		IniWrite KeyPrice, INI, "keys", "price"
		IniWrite KeyUpgrades, INI, "keys", "upgrades"
		IniWrite UpgradeMaxPrice, INI, "upgrades", "max_price"
		IniWrite UpgradeCurrency, INI, "upgrades", "currency"
		IniWrite TradeLeague, INI, "trade", "league"
		IniWrite TradeStatus, INI, "trade", "status"
		IniWrite Quality20, INI, "options", "quality20"
		IniWrite CloseDistance, INI, "options", "close_distance"
		IniWrite Sticky ? 1 : 0, INI, "options", "sticky"
	}
	Run 'notepad.exe "' INI '"'
}

OpenPoB(*) {
	exe := PobDir "\Path of Building-PoE2.exe"
	if FileExist(exe)
		Run '"' exe '"', PobDir
	else
		Run PobDir
}

; ---------------------------------------------------------------- engine

StartEngine() {
	global EnginePid
	DirCreate IPC
	for f in ["req.txt", "req.tmp", "resp.txt", "resp.tmp", "status.txt", "status.txt.tmp"]
		try FileDelete IPC "\" f
	exe := A_ScriptDir "\engine\pobengine.exe"
	script := A_ScriptDir "\engine\server.lua"
	if !FileExist(exe) || !FileExist(script) {
		MsgBox "The engine folder is missing next to this script (engine\pobengine.exe, engine\server.lua).", APP
		ExitApp
	}
	try FileDelete A_ScriptDir "\engine\pobengine-error.txt"
	cmd := Format('"{1}" "{2}" "{3}" "{4}" {5}', exe, PobDir, script, IPC, ProcessExist())
	Run cmd, A_ScriptDir "\engine", "Hide", &pid
	EnginePid := pid
}

StopEngine(*) {
	global EnginePid
	if EnginePid && ProcessExist(EnginePid)
		ProcessClose EnginePid
	EnginePid := 0
}

RestartEngine(*) {
	StopEngine()
	StartEngine()
	TrayTip "Engine restarted.", APP
}

; returns "" when ready, otherwise an error line for the overlay
WaitEngineReady(timeoutMs := 45000) {
	global EnginePid
	if !EnginePid || !ProcessExist(EnginePid)
		StartEngine()
	start := A_TickCount
	shown := false
	loop {
		if FileExist(IPC "\status.txt") {
			st := ""
			try st := FileRead(IPC "\status.txt", "UTF-8")
			if InStr(st, "ready=1") {
				if shown
					ToolTip
				return ""
			}
			if InStr(st, "ready=0") {
				ToolTip
				RegExMatch(st, "error=(.*)", &m)
				return "E`tbad`t" (m ? m[1] : "Engine failed to start.") "`nN`tdim`tTray menu: Show engine log / Restart engine."
			}
		}
		if EnginePid && !ProcessExist(EnginePid) {
			ToolTip
			err := FileExist(A_ScriptDir "\engine\pobengine-error.txt") ? FileRead(A_ScriptDir "\engine\pobengine-error.txt") : "The engine stopped."
			return "E`tbad`t" StrReplace(StrReplace(err, "`r"), "`n", " ") "`nN`tdim`tTray menu: Show engine log / Restart engine."
		}
		if !shown && A_TickCount - start > 400 {
			ToolTip APP ": loading Path of Building..."
			shown := true
		}
		if A_TickCount - start > timeoutMs {
			ToolTip
			return "E`tbad`tPath of Building is taking too long to load. Tray menu: Restart engine."
		}
		Sleep 50
	}
}

Request(cmd, item := "", extra := "", timeoutMs := 20000) {
	global ReqId
	err := WaitEngineReady()
	if err != ""
		return err
	ReqId += 1
	body := "id=" ReqId "`ncmd=" cmd "`n"
	if cmd = "compare" || cmd = "price" || cmd = "upgrade" {
		if ActiveBuild = "auto" || !FileExist(ActiveBuild)
			body .= "build=auto`n"
		else
			body .= "build=" ActiveBuild "`nstamp=" FileGetTime(ActiveBuild, "M") "`n"
		body .= "quality20=" Quality20 "`n"
		if cmd = "price" || cmd = "upgrade"
			body .= "league=" TradeLeague "`nstatus=" TradeStatus "`n"
	}
	logs := FindGameLogs()
	if logs != "" {
		for name in ["LatestClient.txt", "Client.txt"]
			if FileExist(logs "\" name)
				body .= "log=" logs "\" name "`n"
	}
	if cmd = "builds" || ((cmd = "compare" || cmd = "price" || cmd = "upgrade") && (ActiveBuild = "auto" || !FileExist(ActiveBuild))) {
		loop files BuildsDir "\*.xml", "R"
			body .= "file=" A_LoopFileFullPath "|" A_LoopFileTimeModified "`n"
	}
	body .= extra "---`n" item
	tmp := IPC "\req.tmp"
	try FileDelete tmp
	FileAppend body, tmp, "UTF-8-RAW"
	FileMove tmp, IPC "\req.txt", 1
	start := A_TickCount
	loop {
		if FileExist(IPC "\resp.txt") {
			txt := ""
			try txt := FileRead(IPC "\resp.txt", "UTF-8")
			if txt != "" {
				try FileDelete IPC "\resp.txt"
				nl := InStr(txt, "`n")
				if nl && SubStr(txt, 1, nl - 1) = "id=" ReqId
					return SubStr(txt, nl + 1)
			}
		}
		if A_TickCount - start > timeoutMs
			return "E`tbad`tNo answer from the engine. Tray menu: Restart engine."
		if EnginePid && !ProcessExist(EnginePid)
			return "E`tbad`tThe engine stopped. Tray menu: Show engine log."
		Sleep 15
	}
}

; ---------------------------------------------------------------- compare

CopyHoveredItem() {
	saved := ClipboardAll()
	A_Clipboard := ""
	Send "{Ctrl down}c{Ctrl up}"
	got := ClipWait(0.6)
	text := got ? A_Clipboard : ""
	A_Clipboard := saved
	saved := ""
	return text
}

CompareHovered(*) {
	if OverlayGui && !Sticky {
		CloseOverlay()
		return
	}
	text := CopyHoveredItem()
	if text = "" {
		Flash("Hover over an item first, then press " KeyCompare ".")
		return
	}
	ShowCompare(text)
}

PriceHovered(*) {
	if OverlayGui && !Sticky {
		CloseOverlay()
		return
	}
	text := CopyHoveredItem()
	if text = "" || !InStr(text, "Rarity:") {
		Flash("Hover over an item first, then press " KeyPrice ".")
		return
	}
	MouseGetPos &mx, &my
	ToolTip APP ": checking prices..."
	resp := Request("price", text)
	ToolTip
	ShowOverlay(resp, mx, my, true, text)
}

; "Search again" in the price window: send the ticked mods, minimums and options
PriceResearch(*) {
	global PriceForm
	if !PriceForm
		return
	sel := "", mins := ""
	for i, row in PriceForm.mods {
		sel .= (i > 1 ? "," : "") (row.cb.Value ? 1 : 0)
		mins .= (i > 1 ? "," : "") (row.ed ? Trim(row.ed.Value) : "")
	}
	extra := "sel=" sel "`nmins=" mins "`n"
	for key, row in PriceForm.opts {
		extra .= key "on=" (row.cb.Value ? 1 : 0) "`n"
		if key = "base"
			extra .= "base=" (row.cb.Value ? 1 : 0) "`n"
		else if row.ed
			extra .= key "=" Trim(row.ed.Value) "`n"
	}
	item := PriceForm.item
	try WinGetPos &wx, &wy, , , OverlayGui.Hwnd
	ToolTip APP ": searching..."
	resp := Request("price", item, extra)
	ToolTip
	ShowOverlay(resp, 0, 0, true, item, IsSet(wx) ? [wx, wy] : 0)
}

OpenLink(url, *) {
	if SubStr(url, 1, 4) != "http" {
		; not a web link: a trade whisper to paste in game chat
		A_Clipboard := url
		Flash("Whisper copied. Paste it in game chat (Enter, Ctrl+V).")
		return
	}
	try Run url
}

; search the trade site slot by slot for items that fill the build's gaps; results ranked by PoB
FindUpgrades(*) {
	global Sticky
	wasSticky := Sticky
	Sticky := true     ; the result list has links: it always stays open until you click ×
	try FindUpgradesRun()
	ToolTip
	Sticky := wasSticky
}

FindUpgradesRun() {
	static SLOTS := ["Helmet", "Body Armour", "Gloves", "Boots", "Amulet", "Ring 1", "Belt"]
	static LABELS := Map("Ring 1", "Rings")
	static COLS := Map("Helmet", "Armour", "Amulet", "Jewellery")
	static CLASS_SLOT := Map("Helmets", "Helmet", "Body Armours", "Body Armour", "Gloves", "Gloves", "Boots", "Boots"
		, "Amulets", "Amulet", "Rings", "Ring 1", "Belts", "Belt")
	MouseGetPos &mx, &my
	; hovering a piece of gear: search just that slot; otherwise every slot
	slots := SLOTS, single := false
	if WinActive("ahk_group PoE") {
		text := CopyHoveredItem()
		if text != "" && RegExMatch(text, "Item Class: ([^\r\n]+)", &m) && CLASS_SLOT.Has(m[1]) {
			slots := [CLASS_SLOT[m[1]]]
			single := true
		}
	}
	acc := "", pos := 0
	for i, slot in slots {
		label := LABELS.Has(slot) ? LABELS[slot] : slot
		ToolTip APP ": searching trade for " label (single ? "" : " (" i "/" slots.Length ")") "..."
		col := single ? label : (COLS.Has(slot) ? COLS[slot] : "")
		extra := "slot=" slot "`nmaxprice=" UpgradeMaxPrice "`ncurrency=" UpgradeCurrency "`ncol=" col "`n" (i = 1 ? "first=1`n" : "")
		resp := Request("upgrade", "", extra, 120000)
		if i = 1 && SubStr(resp, 1, 2) = "E`t" {
			ToolTip
			ShowOverlay(resp, mx, my, false)
			return
		}
		acc .= (acc = "" ? "" : "`n") resp
		if OverlayGui {
			try {
				WinGetPos &wx, &wy, , , OverlayGui.Hwnd
				pos := [wx, wy]
			}
		}
		ShowOverlay(acc, mx, my, false, "", pos)
	}
	ToolTip
}

CompareClipboard(*) {
	ShowCompare(A_Clipboard)
}

ShowCompare(text) {
	if !InStr(text, "Rarity:") {
		Flash("That doesn't look like an item.")
		return
	}
	MouseGetPos &mx, &my
	resp := Request("compare", text)
	ShowOverlay(resp, mx, my, WinActive("ahk_group PoE") ? true : false)
}

Flash(msg) {
	ToolTip msg
	SetTimer () => ToolTip(), -1800
}

; ---------------------------------------------------------------- overlay

ShowOverlay(resp, mx, my, needsGame := true, priceItem := "", atPos := 0) {
	global OverlayGui, OverlayMouseX, OverlayMouseY, OverlayNeedsGame, OverlayCloseHwnd, OverlayClickable, PriceForm
	if OverlayGui
		RememberOverlayPos(), CloseOverlay()
	OverlayClickable := Map()
	hasForm := InStr(resp, "`nM`t") || InStr(resp, "`nO`t") || SubStr(resp, 1, 2) = "M`t"
	PriceForm := (priceItem != "" && hasForm) ? { item: priceItem, mods: [], opts: Map() } : 0
	head := [], cols := [], foot := []
	for line in StrSplit(resp, "`n", "`r") {
		if line = ""
			continue
		p := StrSplit(line, "`t")
		kind := p[1]
		if kind = "C" {
			cols.Push([p])
		} else if kind = "F" {
			foot.Push(p)
		} else if cols.Length && (kind = "V" || kind = "S" || kind = "L" || kind = "U" || kind = "M" || kind = "O" || kind = "R" || (kind = "N" && cols.Length)) {
			cols[cols.Length].Push(p)
		} else {
			head.Push(p)
		}
	}
	colW := 340, gap := 18, pad := 14
	ncols := Max(cols.Length, 1)
	totalW := ncols * colW + (ncols - 1) * gap

	; sticky: clickable, draggable, never steals focus from the game (WS_EX_NOACTIVATE)
	; tooltip mode: click-through (WS_EX_TRANSPARENT)
	; a price window with tick boxes must be able to take keyboard focus (for typing minimums), so it is not
	; WS_EX_NOACTIVATE; it is still shown without stealing focus and only activates when you click into it
	exStyle := Sticky ? (PriceForm ? "" : "+E0x08000000") : "+E0x20"
	g := Gui("+AlwaysOnTop -Caption +ToolWindow " exStyle)
	g.BackColor := "16161A"
	g.MarginX := pad, g.MarginY := pad
	y := pad

	if Sticky {
		g.SetFont("s14 bold", "Segoe UI")
		xb := g.Add("Text", Format("x{1} y{2} w22 h24 +0x100 +0x80 Center c{3}", pad + totalW - 22, pad - 6, Col("dim")), "×")
		xb.OnEvent("Click", (*) => (RememberOverlayPos(), CloseOverlay()))
		OverlayCloseHwnd := xb.Hwnd
		OverlayClickable[xb.Hwnd] := true
	}
	headW := Sticky ? totalW - 28 : totalW
	for p in head {
		size := p[1] = "H" ? 12 : 10
		weight := p[1] = "H" ? "bold" : "norm"
		g.SetFont("s" size " " weight, "Segoe UI")
		c := g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", pad, y, headW, Col(p[2])), p.Length >= 3 ? p[3] : "")
		c.GetPos(, , , &h)
		y += h + 2
	}
	if !head.Length && Sticky
		y += 16
	if head.Length
		y += 6

	colTop := y, maxY := y
	for i, rows in cols {
		x := pad + (i - 1) * (colW + gap)
		cy := colTop
		for p in rows {
			kind := p[1], color := Col(p[2])
			t1 := p.Length >= 3 ? p[3] : "", t2 := p.Length >= 4 ? p[4] : "", t3 := p.Length >= 5 ? p[5] : ""
			if kind = "C" {
				g.SetFont("s10 bold", "Segoe UI")
				c := g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x, cy, colW, color), t1)
				c.GetPos(, , , &h)
				cy += h + 2
			} else if kind = "V" {
				g.SetFont("s11 bold", "Segoe UI")
				c := g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x, cy, colW, color), t1)
				c.GetPos(, , , &h)
				cy += h + 2
			} else if (kind = "M" || kind = "O") && PriceForm {
				; M: index, on, min, label    O: key, on, value, label
				t4 := p.Length >= 6 ? p[6] : ""
				g.SetFont("s9 norm", "Segoe UI")
				cb := g.Add("Checkbox", Format("x{1} y{2} w16 h18 {3}", x, cy + 1, t2 = "1" ? "Checked" : ""), "")
				g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x + 20, cy + 2, colW - 20 - 62, color), t4)
				ed := 0
				if !(kind = "O" && t1 = "base") && !(kind = "M" && t3 = "") {
					g.SetFont("s9 norm", "Segoe UI")
					ed := g.Add("Edit", Format("x{1} y{2} w56 h20 Number -E0x200 +Border Center", x + colW - 58, cy), t3)
				}
				if kind = "M"
					PriceForm.mods.Push({ cb: cb, ed: ed })
				else
					PriceForm.opts[t1] := { cb: cb, ed: ed }
				cy += 23
			} else if kind = "R" && PriceForm {
				cy += 4
				g.SetFont("s9 bold", "Segoe UI")
				btn := g.Add("Button", Format("x{1} y{2} w140 h26 Default", x, cy), t1)
				btn.OnEvent("Click", PriceResearch)
				g.SetFont("s9 norm", "Segoe UI")
				cy += 32
			} else if kind = "U" {
				cy += 6
				g.SetFont("s9 underline", "Segoe UI")
				lnk := g.Add("Text", Format("x{1} y{2} w{3} +0x100 +0x80 c{4}", x, cy, colW, Col("good")), t1 (Sticky ? "" : "  (link copied)"))
				if Sticky {
					lnk.OnEvent("Click", OpenLink.Bind(t2))
					OverlayClickable[lnk.Hwnd] := true
				}
				else
					A_Clipboard := t2
				cy += 18
				g.SetFont("s9 norm", "Segoe UI")
			} else if kind = "S" {
				cy += 5
				g.SetFont("s8 bold", "Segoe UI")
				g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x, cy, colW, Col("dim")), StrUpper(t1))
				cy += 16
			} else if kind = "L" {
				g.SetFont("s9 norm", "Segoe UI")
				if t2 = "" && t3 = "" {
					g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x, cy, colW, color), t1)
				} else {
					g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x, cy, 140, Col("text")), t1)
					g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x + 142, cy, 128, Col("text")), t2)
					g.Add("Text", Format("x{1} y{2} w{3} +0x80 Right c{4}", x + 272, cy, colW - 272, color), t3)
				}
				cy += 17
			} else {
				g.SetFont("s9 norm", "Segoe UI")
				c := g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", x, cy, colW, color), t1)
				c.GetPos(, , , &h)
				cy += h + 1
			}
		}
		maxY := Max(maxY, cy)
	}
	y := maxY + 6
	for p in foot {
		g.SetFont("s8 norm", "Segoe UI")
		g.Add("Text", Format("x{1} y{2} w{3} +0x80 c{4}", pad, y, totalW, Col(p[2])), p.Length >= 3 ? p[3] : "")
		y += 15
	}
	g.Add("Text", Format("x{1} y{2} w1 h1", pad, y), "")
	; show off-screen first so Windows reports the real (DPI-scaled) size, then move it next to the cursor
	g.Show("NoActivate AutoSize x-32000 y-32000")
	WinGetPos , , &w, &h, g.Hwnd

	; place next to the cursor, inside the monitor it is on
	mon := 1
	loop MonitorGetCount() {
		MonitorGet A_Index, &l, &t, &r, &b
		if mx >= l && mx < r && my >= t && my < b {
			mon := A_Index
			break
		}
	}
	MonitorGetWorkArea mon, &L, &T, &R, &B
	if IsObject(atPos) {
		x := atPos[1], yy := atPos[2]
	} else if Sticky && OverlayMoved {
		x := OverlayLastX, yy := OverlayLastY
	} else {
		x := (mx + 40 + w <= R) ? mx + 40 : mx - 40 - w
		x := Max(L, Min(x, R - w))
		yy := Max(T, Min(my - h // 3, B - h))
	}
	WinMove x, yy, , , g.Hwnd
	WinSetTransparent 238, g.Hwnd
	OverlayGui := g
	OverlayMouseX := mx, OverlayMouseY := my
	OverlayNeedsGame := needsGame
	if !Sticky
		SetTimer CheckOverlay, 80
}

; drag the compare window by holding the left mouse button anywhere on it
OverlayDrag(wParam, lParam, msg, hwnd) {
	global OverlayMoved
	if !OverlayGui || !Sticky
		return
	if OverlayClickable.Has(hwnd)
		return
	if hwnd != OverlayGui.Hwnd {
		cls := Buffer(64 * 2, 0)
		DllCall("GetClassNameW", "Ptr", hwnd, "Ptr", cls, "Int", 64)
		if StrGet(cls) != "Static"     ; tick boxes, edits and buttons keep their normal clicks
			return
	}
	if hwnd != OverlayGui.Hwnd && DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr") != OverlayGui.Hwnd
		return
	OverlayMoved := true
	PostMessage 0xA1, 2, 0, , OverlayGui.Hwnd   ; WM_NCLBUTTONDOWN on the caption = move
	return 0
}

RememberOverlayPos() {
	global OverlayLastX, OverlayLastY
	if OverlayGui && OverlayMoved {
		try {
			WinGetPos &ox, &oy, , , OverlayGui.Hwnd
			OverlayLastX := ox, OverlayLastY := oy
		}
	}
}

Col(name) {
	return COLORS.Has(name) ? COLORS[name] : COLORS["text"]
}

CheckOverlay() {
	if !OverlayGui {
		SetTimer CheckOverlay, 0
		return
	}
	MouseGetPos &mx, &my
	far := Abs(mx - OverlayMouseX) > CloseDistance || Abs(my - OverlayMouseY) > CloseDistance
	if far || (OverlayNeedsGame && !WinActive("ahk_group PoE"))
		CloseOverlay()
}

CloseOverlay() {
	global OverlayGui
	SetTimer CheckOverlay, 0
	if OverlayGui {
		try OverlayGui.Destroy()
		OverlayGui := 0
	}
}

; ---------------------------------------------------------------- build picker

ShowPicker(*) {
	global PickerGui
	if PickerGui {
		try PickerGui.Destroy()
		PickerGui := 0
	}
	resp := Request("builds")
	if SubStr(resp, 1, 2) = "E`t" {
		MsgBox StrSplit(resp, "`t")[3], APP
		return
	}
	g := Gui("+AlwaysOnTop", APP ": which build should items be compared with?")
	g.SetFont("s10", "Segoe UI")
	lv := g.Add("ListView", "w760 r14 -Multi", ["Build", "Class / level", "Character in game (from log)", "Saved"])
	paths := Map()
	autoName := ""
	lv.Add(, "Auto: the character I'm playing", "", "", "")
	for line in StrSplit(resp, "`n", "`r") {
		p := StrSplit(line, "`t")
		if p.Length < 7 || p[1] != "B"
			continue
		row := lv.Add(, p[3], p[4], p[5], p[6])
		paths[row] := p[2]
		if p[7] = "auto"
			autoName := p[3]
		if p[2] = ActiveBuild
			lv.Modify(row, "Select Focus")
	}
	lv.Modify(1, , "Auto: the character I'm playing" (autoName != "" ? "  (now: " autoName ")" : ""))
	if ActiveBuild = "auto" || !FileExist(ActiveBuild)
		lv.Modify(1, "Select Focus")
	lv.ModifyCol(1, 300), lv.ModifyCol(2, 150), lv.ModifyCol(3, 200), lv.ModifyCol(4, 100)
	use := g.Add("Button", "Default w150", "Use this build")
	pob := g.Add("Button", "x+10 w190", "Open Path of Building")
	g.SetFont("s9", "Segoe UI")
	g.Add("Text", "xm w760 c555555", "To update a build: open PoB, Import tab > Import (or re-import), then Ctrl+S. The overlay reloads it by itself. 'Character in game' comes from the game's log, so it only knows characters that levelled up recently.")
	pick := (*) => PickBuild(lv, paths, g)
	use.OnEvent("Click", pick)
	lv.OnEvent("DoubleClick", pick)
	pob.OnEvent("Click", OpenPoB)
	g.OnEvent("Escape", (*) => g.Destroy())
	g.OnEvent("Close", (*) => g.Destroy())
	PickerGui := g
	g.Show()
}

PickBuild(lv, paths, g) {
	global ActiveBuild, PickerGui
	row := lv.GetNext()
	if !row
		return
	ActiveBuild := paths.Has(row) ? paths[row] : "auto"
	IniWrite ActiveBuild, INI, "build", "active"
	g.Destroy()
	PickerGui := 0
	SplitPath ActiveBuild, , , , &name
	TrayTip "Comparing against: " (ActiveBuild = "auto" ? "Auto (the character you're playing)" : name), APP
}
