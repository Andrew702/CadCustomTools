; HAP_Fill.ahk - create Carrier HAP 4.9 spaces from HAP_Input.xlsx
; AutoHotkey v2. Settings and control names: hap_config.ini (same folder).
;
; For every selected row: right-click TEMPLATE in the Spaces list -> Duplicate
; -> General tab: Name, Floor Area, Avg Ceiling Height -> Walls tab: one row per
; non-zero exposure (Exposure, Gross Area, Window 1 Qty = Floor(area)) -> OK.
;
; Hotkeys:  F8  Probe the open Space Properties dialog -> logs\probe.txt
;           F9  Dry run the "From" row (fills the dialog, does not press OK)
;           Esc Stop after the current space
#Requires AutoHotkey v2.0
#SingleInstance Force
SetTitleMatchMode 2
CoordMode "Mouse", "Screen"
CoordMode "Pixel", "Screen"
SetControlDelay 20

global CFG := A_ScriptDir "\hap_config.ini"
global LOGDIR := A_ScriptDir "\logs"
global ORIENTS := ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
global gStop := false, gRunning := false
global gRows := [], gGui := "", gCtl := Map()

DirCreate LOGDIR
BuildGui()
return

; ---------------------------------------------------------------- config ---
Ini(key, section := "HAP", def := "") {
    v := IniRead(CFG, section, key, def)
    v := RegExReplace(v, "\s*;.*$")   ; drop trailing comments
    return Trim(v)
}

; ------------------------------------------------------------------ GUI ----
BuildGui() {
    global gGui, gCtl
    gGui := Gui("+AlwaysOnTop", "HAP Fill")
    gGui.SetFont("s9", "Segoe UI")
    gGui.AddText("xm", "Input:")
    gCtl["file"] := gGui.AddText("x+5 w330", Ini("OutputWorkbook", "Settings", "HAP_Input.xlsx"))
    gGui.AddButton("xm w90", "Load input").OnEvent("Click", (*) => LoadInput())
    gCtl["info"] := gGui.AddText("x+10 yp+4 w280", "(not loaded)")
    gGui.AddText("xm y+14", "Floor:")
    gCtl["floor"] := gGui.AddDropDownList("x+5 yp-3 w70", ["All"])
    gCtl["floor"].Choose(1)
    gCtl["floor"].OnEvent("Change", (*) => FloorChanged())
    gGui.AddText("x+15 yp+3", "Rows from:")
    gCtl["from"] := gGui.AddEdit("x+5 yp-3 w50 Number", "1")
    gGui.AddText("x+5 yp+3", "to:")
    gCtl["to"] := gGui.AddEdit("x+5 yp-3 w50 Number", "1")
    gCtl["skip"] := gGui.AddCheckbox("xm y+12 Checked", "Skip spaces that already exist in HAP")
    gCtl["resume"] := gGui.AddCheckbox("xm", "Resume: start after the last OK row in the log")
    gGui.AddButton("xm y+12 w110 Default", "Run").OnEvent("Click", (*) => Run(false))
    gGui.AddButton("x+8 w110", "Dry run (F9)").OnEvent("Click", (*) => Run(true))
    gGui.AddButton("x+8 w110", "Probe (F8)").OnEvent("Click", (*) => Probe())
    gCtl["status"] := gGui.AddText("xm y+12 w360 r3", "Load the input, then pick rows. Esc stops a run.")
    gGui.OnEvent("Close", (*) => ExitApp())
    gGui.Show()
}

SetStatus(t) {
    gCtl["status"].Value := t
}

FloorChanged() {
    f := gCtl["floor"].Text, lo := 0, hi := 0
    for r in gRows
        if (f = "All" || r["Floor"] = f) {
            lo := lo ? Min(lo, r["Row"]) : r["Row"]
            hi := Max(hi, r["Row"])
        }
    gCtl["from"].Value := lo, gCtl["to"].Value := hi
}

; ------------------------------------------------------------ read input ---
LoadInput() {
    global gRows
    path := A_ScriptDir "\" Ini("OutputWorkbook", "Settings", "HAP_Input.xlsx")
    if !FileExist(path)
        return MsgBox("Not found: " path "`nRun  python hap_prep.py  first.", "HAP Fill", 48)
    SetStatus("Reading " path " ...")
    xl := ComObject("Excel.Application")
    xl.DisplayAlerts := false
    try {
        wb := xl.Workbooks.Open(path, 0, true)
        ws := wb.Worksheets("HAP_Input")
        data := ws.UsedRange.Value
        nR := data.MaxIndex(1), nC := data.MaxIndex(2)
        col := Map()
        loop nC
            col[String(data[1, A_Index])] := A_Index
        for need in ["Row", "Floor", "SpaceName", "Area_m2", "Height_m", ORIENTS*]
            if !col.Has(need)
                throw Error("HAP_Input sheet has no column '" need "'")
        rows := [], floors := ["All"], seenF := Map()
        loop nR - 1 {
            i := A_Index + 1
            if (data[i, col["SpaceName"]] = "")
                continue
            r := Map()
            r["Row"] := Integer(data[i, col["Row"]])
            r["Floor"] := String(data[i, col["Floor"]])
            r["SpaceName"] := String(data[i, col["SpaceName"]])
            r["Area"] := data[i, col["Area_m2"]]
            r["Height"] := data[i, col["Height_m"]]
            walls := []
            for o in ORIENTS {
                v := data[i, col[o]]
                if (v != "" && v + 0 > 0)
                    walls.Push([o, v + 0])
            }
            r["Walls"] := walls
            rows.Push(r)
            if !seenF.Has(r["Floor"])
                seenF[r["Floor"]] := 1, floors.Push(r["Floor"])
        }
        wb.Close(false)
    } catch as e {
        try wb.Close(false)
        xl.Quit()
        return MsgBox("Could not read input:`n" e.Message, "HAP Fill", 16)
    }
    xl.Quit()
    xl := ""
    gRows := rows
    gCtl["floor"].Delete(), gCtl["floor"].Add(floors), gCtl["floor"].Choose(1)
    FloorChanged()
    gCtl["info"].Value := rows.Length " spaces, floors: " (floors.Length - 1)
    SetStatus("Loaded. Open the HAP project with the Spaces list showing.")
}

; ------------------------------------------------------------------ run ----
Run(dry) {
    global gStop, gRunning
    if gRunning
        return
    if !gRows.Length
        return MsgBox("Load the input first.", "HAP Fill", 48)
    f := gCtl["floor"].Text, lo := gCtl["from"].Value + 0, hi := gCtl["to"].Value + 0
    if gCtl["resume"].Value {
        last := LastOkRow()
        if (last >= lo)
            lo := last + 1
    }
    sel := [], names := Map()
    for r in gRows
        if ((f = "All" || r["Floor"] = f) && r["Row"] >= lo && r["Row"] <= hi)
            sel.Push(r)
    if dry && sel.Length
        sel := [sel[1]]
    if !sel.Length
        return MsgBox("No rows selected (" f ", rows " lo "-" hi ").", "HAP Fill", 48)
    maxLen := Ini("MaxNameLen", "Settings", 24) + 0
    for r in sel {
        n := r["SpaceName"]
        if names.Has(n)
            return MsgBox("Duplicate space name in selection: " n "`nFix the source workbook and re-run hap_prep.py.", "HAP Fill", 16)
        if (StrLen(n) > maxLen)
            return MsgBox("Name longer than " maxLen " chars: " n, "HAP Fill", 16)
        names[n] := 1
    }
    main := Ini("MainWinTitle")
    if !WinExist(main)
        return MsgBox("HAP is not open (" main ").", "HAP Fill", 16)
    if !dry && MsgBox("Create " sel.Length " spaces in HAP (rows " sel[1]["Row"] "-" sel[sel.Length]["Row"] ")?`n`nDon't touch mouse/keyboard while it runs. Esc stops.", "HAP Fill", 0x21) != "OK"
        return

    gStop := false, gRunning := true
    gGui.Hide()                   ; keep it off HAP's cells and away from real clicks
    ToolTip "HAP Fill running - Esc stops", A_ScreenWidth - 260, A_ScreenHeight - 80
    done := 0, skipped := 0
    cur := sel[1]                 ; v2 restores a for-loop variable when an error leaves the loop
    try {
        for r in sel {
            cur := r
            if gStop {
                SetStatus("Stopped by Esc before row " r["Row"] ". " done " created, " skipped " skipped.")
                break
            }
            SetStatus("Row " r["Row"] " " r["SpaceName"] " (" A_Index "/" sel.Length ")")
            if gCtl["skip"].Value && !dry && SpaceExists(r["SpaceName"]) {
                Log(r, "skipped", "already in HAP"), skipped++
                continue
            }
            DoSpace(r, dry)
            if dry {
                SetStatus("Dry run filled row " r["Row"] " " r["SpaceName"] ". Check the dialog, then Cancel it.")
                break
            }
            Log(r, "ok", r["Walls"].Length " walls"), done++
        }
        if !dry && !gStop
            SetStatus("Finished: " done " created, " skipped " skipped.")
    } catch as e {
        msg := e.Message (e.Extra != "" ? " (" e.Extra ")" : "") " [line " e.Line "]"
        Log(cur, "error", msg)
        SetStatus("STOPPED at row " cur["Row"] " " cur["SpaceName"] ":`n" msg)
        MsgBox("Stopped at row " cur["Row"] " (" cur["SpaceName"] "):`n`n" msg "`n`nThe HAP dialog is left as it is. Fix it, then run again from this row.", "HAP Fill", 16)
    }
    gRunning := false
    ToolTip
    gGui.Show()
}

DoSpace(r, dry) {
    main := Ini("MainWinTitle"), dlgT := Ini("DialogTitle")
    if WinExist(dlgT)
        throw Error("A Space Properties dialog is already open. Close it first.")
    WinActivate main
    WinWaitActive main, , 3
    Trace("=== row " r["Row"] " " r["SpaceName"] "  area=" r["Area"] " height=" r["Height"] " walls=" r["Walls"].Length
        . "  InputMode=" Ini("InputMode", "Settings", "click"))
    DuplicateTemplate()
    if !WinWait(dlgT, , Ini("DelayDialog", "Settings", 5000) / 1000)
        throw Error("Space Properties did not open after Duplicate.")
    dlg := WinExist(dlgT)
    Trace("  dialog open: " WinGetTitle(dlg))
    WinActivate dlg
    WinWaitActive dlg, , 3

    ; General tab
    SelectTab(dlg, "General")
    SetField(dlg, Ini("Name"), r["SpaceName"], false)
    SetField(dlg, Ini("FloorArea"), Num(r["Area"]), true)
    if (r["Height"] != "" && r["Height"] + 0 > 0)
        SetField(dlg, Ini("CeilingHeight"), Num(r["Height"]), true)

    ; Walls, Windows, Doors tab
    SelectTab(dlg, "Walls")
    notUsed := Ini("NotUsed", , "not used")
    winMode := Ini("WindowQtyMode", "Settings", "floor")
    walls := r["Walls"]
    if (walls.Length > 8)
        throw Error(walls.Length " exposures, HAP has 8 wall rows.")
    check := []                         ; cells to verify for red before OK
    loop 8 {
        k := A_Index
        cb := Ini("ExposureRow" k), gb := Ini("GrossRow" k), wb := Ini("Window1Row" k)
        if (k <= walls.Length) {
            ChooseExact(dlg, cb, walls[k][1])
            Trace("  row " k " exposure=" walls[k][1] " -> gross enabled=" ControlGetEnabled(gb, dlg)
                . " window1 enabled=" ControlGetEnabled(wb, dlg))
            SetField(dlg, gb, Num(walls[k][2]), true)
            check.Push([gb, "row " k " " walls[k][1] " Gross Area " Num(walls[k][2])])
            if (winMode = "floor") {
                SetField(dlg, wb, String(Floor(walls[k][2])), true)
                check.Push([wb, "row " k " " walls[k][1] " Window 1 Qty " Floor(walls[k][2])])
            }
        } else {
            ChooseExact(dlg, cb, notUsed)
            if (winMode = "floor" && ControlGetEnabled(wb, dlg))
                SetField(dlg, wb, "0", true)
        }
    }
    ; Andrew's manual fix, done up front: HAP's OK-time check fails unless each
    ; Gross Area cell is entered and left again AFTER its Window 1 Qty is set.
    if (Ini("TouchGrossAfterWindows", "Settings", 1) + 0) {
        for cell in check
            if InStr(cell[2], "Gross Area") {
                ClickCtl(dlg, cell[1])
                Send "{Tab}"
                Sleep Ini("DelayShort", "Settings", 150)
                Trace("  touch " cell[1] " (" cell[2] "): text='" ControlGetText(cell[1], dlg) "' focus->" FocusName(dlg))
            }
    }
    red := FixRed(dlg, check)
    SelectTab(dlg, "General")          ; leave the last field so HAP validates it
    red.Push(FixRed(dlg, [[Ini("Name"), "Name"], [Ini("FloorArea"), "Floor Area"], [Ini("CeilingHeight"), "Avg Ceiling Height"]])*)
    if red.Length {
        s := ""
        for t in red
            s .= "`n  - " t
        throw Error("HAP still shows these cells red after a click-in/click-out retry (OK not pressed):" s
            . "`nDetails: logs\HAP_Fill_trace.txt")
    }
    if dry
        return
    retries := Ini("OKRetries", "Settings", 2) + 0
    loop retries + 1 {
        ; try 1: click message to the button; retries: real mouse click on it
        ; (a posted click was once ignored with nothing red and no message)
        Trace("  pressing OK (try " A_Index (A_Index = 1 ? ", ControlClick" : ", mouse click") ")")
        if (A_Index = 1)
            ControlClick Ini("OKButton"), dlg, , , , "NA"
        else {
            WinActivate dlg
            WinWaitActive dlg, , 2
            ClickCtl(dlg, Ini("OKButton"))
        }
        if WinWaitClose(dlg, , 5)
            break
        msg := HapMessage()
        Trace("  dialog still open after OK. HAP message: " (msg = "" ? "(none)" : msg))
        Trace("  HAP windows: " HapWindows() "  active: " WinGetClass("A") " '" WinGetTitle("A") "'")
        CloseHapMessage()
        reds := RedCells(dlg)
        Trace("  red cells now: " (reds.Length ? Join(reds, ", ") : "(none found on the visible tab)"))
        if (A_Index > retries)
            throw Error("Space Properties did not close after OK." (msg ? "`nHAP says: " msg : "")
                . (reds.Length ? "`nRed cells: " Join(reds, ", ") : "")
                . "`nDetails: logs\HAP_Fill_trace.txt")
        for t in reds {                           ; same click-in / Tab-out fix
            nn := StrSplit(t, " ")[1]
            ClickCtl(dlg, nn)
            Send "{Tab}"
            Sleep Ini("DelayShort", "Settings", 150) * 2
            c := CellColor(dlg, nn)
            Trace("    fix " nn " -> color=" Format("0x{:06X}", c) (IsRed(c) ? " STILL RED" : " fixed"))
        }
    }
    Trace("  OK accepted")
    Sleep Ini("DelayAfterOK", "Settings", 600)
    if (msg := HapMessage())
        throw Error("HAP message after OK: " msg)
    if !SpaceExists(r["SpaceName"])
        throw Error("New space not found in the Spaces list after OK.")
}

; ----------------------------------------------------------- HAP helpers ---
DuplicateTemplate() {
    main := Ini("MainWinTitle"), lvNN := Ini("SpaceList")
    tmpl := Ini("TemplateName", "Settings", "TEMPLATE")
    hLV := ControlGetHwnd(lvNN, main)
    idx := ListIndexOf(tmpl)
    if !idx {
        items := LV_GetTexts(hLV), show := ""
        for t in items {
            if (A_Index > 5)
                break
            show .= (show = "" ? "" : ", ") "'" t "'"
        }
        throw Error("Template space '" tmpl "' not found in the Spaces list. The list has "
            . items.Length " items" (items.Length ? ": " show : "") ".")
    }
    SendMessage 0x1013, idx - 1, 0, hLV          ; LVM_ENSUREVISIBLE
    Sleep Ini("DelayShort", "Settings", 150)
    rc := LV_ItemRect(hLV, idx - 1)
    pt := Buffer(8), NumPut("Int", rc[1] + 12, "Int", (rc[2] + rc[4]) // 2, pt)
    DllCall("ClientToScreen", "Ptr", hLV, "Ptr", pt)
    x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")
    Click x, y                                   ; select
    Sleep Ini("DelayShort", "Settings", 150)
    Click x, y, "Right"                          ; context menu
    if !WinWait("ahk_class #32768", , 2)
        throw Error("Right-click menu did not appear on " tmpl ".")
    menuWin := WinExist("ahk_class #32768")
    n := MenuPosition(menuWin, "Duplicate")
    if !n
        throw Error("'Duplicate' not found in the right-click menu.")
    Send "{Down " n "}{Enter}"
}

; 1-based count of selectable items down to (and including) the given text
MenuPosition(menuWin, text) {
    hMenu := SendMessage(0x01E1, 0, 0, menuWin)    ; MN_GETHMENU
    if !hMenu
        return 1                                  ; assume Duplicate is first (SS5)
    cnt := DllCall("GetMenuItemCount", "Ptr", hMenu, "Int"), pos := 0
    buf := Buffer(512)
    loop cnt {
        len := DllCall("GetMenuStringW", "Ptr", hMenu, "UInt", A_Index - 1, "Ptr", buf, "Int", 255, "UInt", 0x400)
        t := len ? StrReplace(StrGet(buf), "&") : ""
        if (t = "")
            continue                              ; separator
        pos++
        if (t = text)
            return pos
    }
    return 0
}

ListIndexOf(name) {
    try hLV := ControlGetHwnd(Ini("SpaceList"), Ini("MainWinTitle"))
    catch
        throw Error("Spaces list (" Ini("SpaceList") ") not found. Click Spaces in the HAP tree.")
    for i, t in LV_GetTexts(hLV)
        if (t == name)
            return i
    return 0
}

; Column-1 text of every ListView item, read across processes.
; ListViewGetContent returns empty text for HAP49.exe (32-bit VB6) from 64-bit
; AutoHotkey, so the LVITEM struct is built for the target's bitness here.
; Tries LVM_GETITEMTEXTW, then LVM_GETITEMTEXTA (VB6 controls are often ANSI).
LV_GetTexts(hLV) {
    texts := []
    cnt := SendMessage(0x1004, 0, 0, hLV)        ; LVM_GETITEMCOUNT
    if (cnt <= 0)
        return texts
    pid := WinGetPID(hLV)
    hProc := DllCall("OpenProcess", "UInt", 0x438, "Int", 0, "UInt", pid, "Ptr")
    if !hProc
        throw Error("OpenProcess failed on HAP (run AutoHotkey with the same rights as HAP).")
    wow := 0
    if (A_PtrSize = 8)
        DllCall("IsWow64Process", "Ptr", hProc, "Int*", &wow)
    is32 := (A_PtrSize = 4) || wow
    off := is32 ? [20, 24] : [24, 32]            ; pszText, cchTextMax offsets
    structSz := 96, textSz := 1024
    rem := DllCall("VirtualAllocEx", "Ptr", hProc, "Ptr", 0, "UPtr", structSz + textSz, "UInt", 0x1000, "UInt", 4, "Ptr")
    item := Buffer(structSz, 0), txt := Buffer(textSz, 0)
    useA := false
    loop cnt {
        i := A_Index - 1, t := ""
        loop 2 {
            NumPut("UInt", 1, item, 0)           ; mask = LVIF_TEXT
            NumPut("Int", i, item, 4)            ; iItem
            NumPut("Int", 0, item, 8)            ; iSubItem
            if is32
                NumPut("UInt", rem + structSz, item, off[1])
            else
                NumPut("Ptr", rem + structSz, item, off[1])
            NumPut("Int", 255, item, off[2])
            DllCall("WriteProcessMemory", "Ptr", hProc, "Ptr", rem, "Ptr", item, "UPtr", structSz, "Ptr", 0)
            len := SendMessage(useA ? 0x102D : 0x1073, i, rem, hLV)   ; GETITEMTEXTA / W
            if (len > 0) {
                DllCall("ReadProcessMemory", "Ptr", hProc, "Ptr", rem + structSz, "Ptr", txt, "UPtr", textSz, "Ptr", 0)
                t := useA ? StrGet(txt, len, "CP0") : StrGet(txt, len, "UTF-16")
                break
            }
            if (i > 0 || useA)                   ; only switch to ANSI on the first item
                break
            useA := true
        }
        texts.Push(Trim(t))
    }
    DllCall("VirtualFreeEx", "Ptr", hProc, "Ptr", rem, "UPtr", 0, "UInt", 0x8000)
    DllCall("CloseHandle", "Ptr", hProc)
    return texts
}

SpaceExists(name) => ListIndexOf(name) > 0

; LVM_GETITEMRECT across processes (HAP49.exe is 32-bit)
LV_ItemRect(hLV, i) {
    pid := WinGetPID(hLV)
    hProc := DllCall("OpenProcess", "UInt", 0x438, "Int", 0, "UInt", pid, "Ptr")
    if !hProc
        throw Error("OpenProcess failed on HAP.")
    rem := DllCall("VirtualAllocEx", "Ptr", hProc, "Ptr", 0, "UPtr", 16, "UInt", 0x1000, "UInt", 4, "Ptr")
    rc := Buffer(16, 0), NumPut("Int", 2, rc)    ; LVIR_LABEL
    DllCall("WriteProcessMemory", "Ptr", hProc, "Ptr", rem, "Ptr", rc, "UPtr", 16, "Ptr", 0)
    ok := SendMessage(0x100E, i, rem, hLV)       ; LVM_GETITEMRECT
    DllCall("ReadProcessMemory", "Ptr", hProc, "Ptr", rem, "Ptr", rc, "UPtr", 16, "Ptr", 0)
    DllCall("VirtualFreeEx", "Ptr", hProc, "Ptr", rem, "UPtr", 0, "UInt", 0x8000)
    DllCall("CloseHandle", "Ptr", hProc)
    if !ok
        throw Error("Could not get the position of list item " i + 1 ".")
    return [NumGet(rc, 0, "Int"), NumGet(rc, 4, "Int"), NumGet(rc, 8, "Int"), NumGet(rc, 12, "Int")]
}

; SSTab: click the tab caption (offsets in [HAP] TabGeneralXY / TabWallsXY,
; relative to the tab control), then confirm via a control on that tab.
SelectTab(dlg, which) {
    tabNN := Ini("TabBar")
    xy := StrSplit(Ini("Tab" which "XY", , which = "General" ? "25,10" : "165,10"), ",")
    probeNN := which = "General" ? Ini("Name") : Ini("ExposureRow1")
    if OnVisibleTab(dlg, probeNN)
        return
    ControlClick tabNN, dlg, , , , "NA x" xy[1] " y" xy[2]
    Sleep Ini("DelayShort", "Settings", 150)
    if OnVisibleTab(dlg, probeNN)
        return
    ; fallback: real mouse click on the caption
    ControlGetPos &tx, &ty, , , tabNN, dlg
    WinGetClientPos &cx, &cy, , , dlg
    Click cx + tx + xy[1], cy + ty + xy[2]
    Sleep Ini("DelayShort", "Settings", 150) * 2
    if !OnVisibleTab(dlg, probeNN)
        throw Error("Could not switch to the " which " tab. Check Tab" which "XY in hap_config.ini (F8 Probe).")
}

; HAP keeps each tab's controls in a Frame that is hidden when the tab is not
; shown (probe: positions stay the same on every tab). IsWindowVisible is false
; when the control or any parent frame is hidden.
OnVisibleTab(dlg, nn) {
    return DllCall("IsWindowVisible", "Ptr", ControlGetHwnd(nn, dlg))
}

SetField(dlg, nn, value, numeric) {
    if !ControlGetEnabled(nn, dlg)
        throw Error("Field " nn " is disabled (value " value ").")
    mode := Ini("InputMode", "Settings", "click")
    if !WinActive(dlg) {
        WinActivate dlg
        WinWaitActive dlg, , 2
    }
    before := ControlGetText(nn, dlg)
    if (mode = "click") {
        ; exactly like a person: click into the cell, replace its text, Tab out
        ClickCtl(dlg, nn)
        SendMessage 0xB1, 0, -1, nn, dlg          ; EM_SETSEL all
        SendText value
    } else if (mode = "type") {
        ControlFocus nn, dlg
        SendMessage 0xB1, 0, -1, nn, dlg
        SendText value
    } else {
        ControlFocus nn, dlg
        ControlSetText value, nn, dlg
    }
    ; HAP only takes a value in when the field loses focus (VB LostFocus/Validate).
    Send "{Tab}"
    Sleep Ini("DelayShort", "Settings", 150)
    got := ControlGetText(nn, dlg)
    c := CellColor(dlg, nn)
    Trace("  " nn ": before='" before "' wrote='" value "' read='" got "' focus->" FocusName(dlg)
        . " color=" Format("0x{:06X}", c) (IsRed(c) ? "  <<< RED" : ""))
    if numeric ? (!IsNumber(got) || Abs(got - value) > 0.051) : (got !== value)
        throw Error("Field " nn ": wrote '" value "' but it reads '" got "'.")
}

; Clicks the middle of a control with the real mouse (dialog must be active)
ClickCtl(dlg, nn) {
    ControlGetPos &x, &y, &w, &h, nn, dlg
    WinGetClientPos &cx, &cy, , , dlg
    Click cx + x + w // 2, cy + y + h // 2
    Sleep 60
}

; Background colour near the right edge of a field (text is left-aligned there)
CellColor(dlg, nn) {
    ControlGetPos &x, &y, &w, &h, nn, dlg
    WinGetClientPos &cx, &cy, , , dlg
    return PixelGetColor(cx + x + w - 5, cy + y + h // 2)
}

IsRed(c) => ((c >> 16) & 0xFF) > 180 && ((c >> 8) & 0xFF) < 100 && (c & 0xFF) < 100

FocusName(dlg) {
    try return ControlGetClassNN(ControlGetFocus(dlg))
    return "?"
}

; For every [ClassNN, label] that HAP shows red: click in, Tab out (Andrew's
; manual fix), check again. Returns labels of cells that are still red.
FixRed(dlg, cells) {
    left := []
    for cell in cells {
        nn := cell[1]
        if !DllCall("IsWindowVisible", "Ptr", ControlGetHwnd(nn, dlg))
            continue
        c := CellColor(dlg, nn)
        Trace("  check " nn " (" cell[2] "): text='" ControlGetText(nn, dlg) "' color=" Format("0x{:06X}", c) (IsRed(c) ? " RED" : " ok"))
        if !IsRed(c)
            continue
        ClickCtl(dlg, nn)
        Send "{Tab}"
        Sleep Ini("DelayShort", "Settings", 150) * 2
        c := CellColor(dlg, nn)
        Trace("    retry click-in/Tab-out -> color=" Format("0x{:06X}", c) (IsRed(c) ? " STILL RED" : " fixed"))
        if IsRed(c)
            left.Push(cell[2] " (" nn ", text '" ControlGetText(nn, dlg) "')")
    }
    return left
}

; Every visible, enabled text box on the dialog that HAP has painted red,
; as "ClassNN 'text'" strings (the visible tab is the one HAP switched to).
RedCells(dlg) {
    out := []
    for nn in WinGetControls(dlg) {
        if !InStr(nn, "ThunderRT6TextBox")
            continue
        h := ControlGetHwnd(nn, dlg)
        if !DllCall("IsWindowVisible", "Ptr", h) || !ControlGetEnabled(h)
            continue
        if IsRed(CellColor(dlg, nn))
            out.Push(nn " '" ControlGetText(h) "'")
    }
    return out
}

; All visible top-level windows of HAP49.exe: "class 'title'" (spots surprise dialogs)
HapWindows() {
    s := ""
    for h in WinGetList("ahk_exe HAP49.exe")
        if DllCall("IsWindowVisible", "Ptr", h)
            s .= (s = "" ? "" : " | ") WinGetClass(h) " '" WinGetTitle(h) "'"
    return s = "" ? "(none)" : s
}

CloseHapMessage() {
    if (h := WinExist("ahk_class #32770 ahk_exe HAP49.exe")) {
        try ControlClick "Button1", h, , , , "NA"
        WinWaitClose h, , 2
        if WinExist(h) {
            WinActivate h
            Send "{Enter}"
            WinWaitClose h, , 2
        }
        Sleep Ini("DelayShort", "Settings", 150) * 2
    }
}

Join(arr, sep) {
    s := ""
    for v in arr
        s .= (A_Index > 1 ? sep : "") v
    return s
}

Trace(msg) {
    FileAppend FormatTime(, "HH:mm:ss") "." A_MSec " " msg "`n", LOGDIR "\HAP_Fill_trace.txt", "UTF-8"
}

ChooseExact(dlg, nn, text) {
    items := ControlGetItems(nn, dlg)
    for i, t in items
        if (Trim(t) = text && StrLen(Trim(t)) = StrLen(text)) {
            if (ControlGetIndex(nn, dlg) != i)
                ControlChooseIndex i, nn, dlg
            Sleep 30
            if (ControlGetIndex(nn, dlg) != i)
                throw Error("Exposure " nn ": could not select '" text "'.")
            return
        }
    throw Error("Exposure '" text "' is not in the list of " nn ".")
}

HapMessage() {
    if (h := WinExist("ahk_class #32770 ahk_exe HAP49.exe"))
        return StrReplace(Trim(WinGetText(h)), "`r`n", " | ")
    return ""
}

; Number -> short text: 13.630000001 -> "13.63", 4.0 -> "4"
Num(v) {
    s := Format("{:.2f}", v + 0)
    s := RegExReplace(s, "\.?0+$")
    return s = "" ? "0" : s
}

; ------------------------------------------------------------------ log ----
LogPath() => LOGDIR "\HAP_Fill_log.csv"

Log(r, status, detail) {
    p := LogPath()
    if !FileExist(p)
        FileAppend "time,row,floor,space,status,detail`n", p, "UTF-8"
    d := StrReplace(StrReplace(detail, '"', "'"), "`n", " ")
    FileAppend FormatTime(, "yyyy-MM-dd HH:mm:ss") "," r["Row"] "," r["Floor"] ',"' r["SpaceName"] '",' status ',"' d '"`n', p, "UTF-8"
}

LastOkRow() {
    p := LogPath(), last := 0
    if !FileExist(p)
        return 0
    loop read p {
        f := StrSplit(A_LoopReadLine, ",")
        if (f.Length >= 5 && (f[5] = "ok" || f[5] = "skipped") && IsInteger(f[2]))
            last := Max(last, f[2] + 0)
    }
    return last
}

; ---------------------------------------------------------------- probe ----
Probe() {
    dlgT := Ini("DialogTitle")
    if !(dlg := WinExist(dlgT))
        return ProbeList()
    out := "Probe " FormatTime(, "yyyy-MM-dd HH:mm:ss") "  " WinGetTitle(dlg) "`n"
    WinGetClientPos , , &cw, &ch, dlg
    out .= "client " cw "x" ch "`nClassNN`tx`ty`tw`th`tvisible`tenabled`ttext`n"
    for nn in WinGetControls(dlg) {
        ControlGetPos &x, &y, &w, &h, nn, dlg
        t := ""
        try t := ControlGetText(nn, dlg)
        vis := DllCall("IsWindowVisible", "Ptr", ControlGetHwnd(nn, dlg))
        out .= nn "`t" x "`t" y "`t" w "`t" h "`t" vis "`t" ControlGetEnabled(nn, dlg) "`t" StrReplace(t, "`r`n", " ") "`n"
    }
    p := LOGDIR "\probe.txt"
    FileAppend out "`n", p, "UTF-8"
    SetStatus("Probe written to " p)
}

; No dialog open: record what the script reads from the Spaces list
ProbeList() {
    main := Ini("MainWinTitle"), p := LOGDIR "\probe.txt"
    out := "Probe list " FormatTime(, "yyyy-MM-dd HH:mm:ss") "`n"
    if !WinExist(main) {
        out .= "HAP main window not found: " main "`n"
    } else {
        out .= "Main window: " WinGetTitle(main) "`n"
        for nn in WinGetControls(main)
            if InStr(nn, "ListView")
                out .= "  list control: " nn (DllCall("IsWindowVisible", "Ptr", ControlGetHwnd(nn, main)) ? " (visible)" : " (hidden)") "`n"
        try {
            hLV := ControlGetHwnd(Ini("SpaceList"), main)
            out .= Ini("SpaceList") " item count (LVM_GETITEMCOUNT): " SendMessage(0x1004, 0, 0, hLV) "`n"
            for i, t in LV_GetTexts(hLV)
                out .= "  " i ": '" t "'`n"
        } catch as e {
            out .= "Error: " e.Message "`n"
        }
    }
    FileAppend out "`n", p, "UTF-8"
    SetStatus("List probe written to " p)
}

; -------------------------------------------------------------- hotkeys ----
F8::Probe()
F9::Run(true)
#HotIf gRunning
Esc:: {
    global gStop := true
    SetStatus("Stopping after the current space...")
}
#HotIf
