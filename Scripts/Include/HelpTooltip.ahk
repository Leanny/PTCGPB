;-------------------------------------------------------------------------------
; HelpTooltip.ahk - Shared dark-themed hover tooltip helpers for GUI scripts
;-------------------------------------------------------------------------------

HelpTT_OnMouseMove(wParam, lParam, msg, hwnd) {
    global g_HelpTT, g_HelpTT_Last, g_HelpTT_Visible, g_HelpTT_WinHwnd
    if (IsFunc("WM_MOUSEMOVE")) {
        wmMove := Func("WM_MOUSEMOVE")
        wmMove.Call(wParam, lParam, msg, hwnd)
    }
    g_HelpTT_WinHwnd := DllCall("GetAncestor", "Ptr", hwnd, "UInt", 2, "Ptr")
    ctrl := A_GuiControl
    if (ctrl = g_HelpTT_Last)
        return
    g_HelpTT_Last := ctrl
    if (g_HelpTT_Visible)
        HelpTT_HideWindow()
    SetTimer, HelpTT_Hide, Off
    if (ctrl != "" && g_HelpTT.HasKey(ctrl))
        SetTimer, HelpTT_Show, -500
    else
        SetTimer, HelpTT_Show, Off
}

HelpTT_OnLButtonDown(wParam, lParam, msg, hwnd) {
    HelpTT_DismissForClick()
}

HelpTT_Dismiss() {
    global g_HelpTT_Last
    SetTimer, HelpTT_Show, Off
    SetTimer, HelpTT_Hide, Off
    SetTimer, HelpTT_WatchLeave, Off
    HelpTT_HideWindow()
    g_HelpTT_Last := ""
}

HelpTT_DismissForClick() {
    global g_HelpTT_Last
    clickedCtrl := A_GuiControl
    HelpTT_Dismiss()
    g_HelpTT_Last := clickedCtrl
}

HelpTT_Show:
    if (g_HelpTT_Last != "" && g_HelpTT.HasKey(g_HelpTT_Last)) {
        MouseGetPos,,, mWin
        if (!g_HelpTT_WinHwnd || mWin != g_HelpTT_WinHwnd) {
            g_HelpTT_Last := ""
            return
        }
        HelpTT_ShowWindow(g_HelpTT[g_HelpTT_Last])
        SetTimer, HelpTT_Hide, -15000
        SetTimer, HelpTT_WatchLeave, 150
    }
return

HelpTT_Hide:
    HelpTT_HideWindow()
return

HelpTT_WatchLeave:
    if (!g_HelpTT_Visible) {
        SetTimer, HelpTT_WatchLeave, Off
        return
    }
    MouseGetPos,,, mWin
    if (mWin != g_HelpTT_WinHwnd) {
        HelpTT_HideWindow()
        g_HelpTT_Last := ""
    }
return

; Dark-themed tooltip window matching the app style: no focus stealing
; (WS_EX_NOACTIVATE) and click-through (WS_EX_TRANSPARENT).
HelpTT_ShowWindow(text) {
    global g_HelpTT_Visible

    hHelpTTWin := 0
    widthOpt := ""
    Loop, 2 {
        Gui, HelpTTWin:Destroy
        Gui, HelpTTWin:New, +AlwaysOnTop -Caption +ToolWindow +Border +HwndhHelpTTWin +E0x08000020
        Gui, HelpTTWin:Margin, 12, 9
        Gui, HelpTTWin:Color, 151820
        Gui, HelpTTWin:Font, s9 cD8DEE9, Segoe UI
        Gui, HelpTTWin:Add, Text, BackgroundTrans %widthOpt%, %text%
        Gui, HelpTTWin:Show, Hide
        VarSetCapacity(rcTT, 16, 0)
        DllCall("GetWindowRect", "Ptr", hHelpTTWin, "Ptr", &rcTT)
        ttW := NumGet(rcTT, 8, "Int") - NumGet(rcTT, 0, "Int")
        ttH := NumGet(rcTT, 12, "Int") - NumGet(rcTT, 4, "Int")
        if (ttW <= Round(540 * A_ScreenDPI / 96.0) || widthOpt != "")
            break
        widthOpt := "w520" ; wrap overly wide tooltips on a second pass
    }

    ; Clamp to the work area of the monitor the mouse is on
    VarSetCapacity(pt, 8, 0)
    DllCall("GetCursorPos", "Ptr", &pt)
    mx := NumGet(pt, 0, "Int")
    my := NumGet(pt, 4, "Int")
    SysGet, monCount, MonitorCount
    foundMon := false
    Loop, %monCount% {
        SysGet, wa, MonitorWorkArea, %A_Index%
        if (mx >= waLeft && mx <= waRight && my >= waTop && my <= waBottom) {
            foundMon := true
            break
        }
    }
    if (!foundMon)
        SysGet, wa, MonitorWorkArea
    x := mx + 14
    y := my + 20
    if (x + ttW > waRight)
        x := waRight - ttW - 6
    if (y + ttH > waBottom)
        y := my - ttH - 12
    if (x < waLeft)
        x := waLeft + 6
    if (y < waTop)
        y := waTop + 6

    ; Rounded corners on Windows 11 (silently ignored on older systems)
    cornerPref := 3
    DllCall("dwmapi\DwmSetWindowAttribute", "Ptr", hHelpTTWin, "UInt", 33, "Int*", cornerPref, "UInt", 4)

    Gui, HelpTTWin:Show, x%x% y%y% NA
    WinSet, Transparent, 245, ahk_id %hHelpTTWin%
    g_HelpTT_Visible := 1
}

HelpTT_HideWindow() {
    global g_HelpTT_Visible
    SetTimer, HelpTT_WatchLeave, Off
    Gui, HelpTTWin:Destroy
    g_HelpTT_Visible := 0
}
