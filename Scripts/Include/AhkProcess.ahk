; Helpers for finding and terminating AutoHotkey script processes by script name

killAHK(scriptName := "")
{
    killed := 0

    if(scriptName != "") {
        DetectHiddenWindows, On
        killedPIDs := {}
        killState := {hardKilled: false}
        killed += killAHKWindowsByClass(scriptName, "AutoHotkey", killedPIDs, killState)
        killed += killAHKWindowsByClass(scriptName, "#32770", killedPIDs, killState)
        killed += killAHKWindowsByClass(scriptName, "ConsoleWindowClass", killedPIDs, killState)
        killed += killAHKProcessesByCommandLine(scriptName, killedPIDs, killState)
        ; TerminateProcess leaves the tray icon behind until Explorer gets a
        ; mouse-move over it. Sweep the notification area so ghosts clear.
        if (killState.hardKilled)
            RefreshTrayIcons()
    }

    return killed
}

checkAHK(scriptName := "")
{
    cnt := 0

    if(scriptName != "") {
        DetectHiddenWindows, On
        seenPIDs := {}
        cnt += countAHKWindowsByClass(scriptName, "AutoHotkey", seenPIDs)
        cnt += countAHKWindowsByClass(scriptName, "#32770", seenPIDs)
        cnt += countAHKWindowsByClass(scriptName, "ConsoleWindowClass", seenPIDs)
        cnt += countAHKProcessesByCommandLine(scriptName, seenPIDs)
    }

    return cnt
}

killAHKWindowsByClass(scriptName, winClass, killedPIDs, killState)
{
    killed := 0
    WinGet, IDList, List, ahk_class %winClass%
    Loop %IDList%
    {
        ID:=IDList%A_Index%
        WinGetTitle, ATitle, ahk_id %ID%
        if (isAHKScriptWindowTitle(ATitle, scriptName)) {
            WinGet, ahkPID, PID, ahk_id %ID%
            if (ahkPID && !killedPIDs.HasKey(ahkPID)) {
                ; Prefer WM_CLOSE so OnExit runs and the script removes its own
                ; tray icon. Fall back to TerminateProcess if it stays stuck
                ; (blocked on ADB/native waits).
                WinClose, ahk_id %ID%
                Process, WaitClose, %ahkPID%, 3
                if (ErrorLevel) {
                    Process, Close, %ahkPID%
                    Process, WaitClose, %ahkPID%, 2
                    killState.hardKilled := true
                }
                killedPIDs[ahkPID] := true
                killed := killed + 1
            }
        }
    }

    return killed
}

countAHKWindowsByClass(scriptName, winClass, seenPIDs)
{
    cnt := 0
    WinGet, IDList, List, ahk_class %winClass%
    Loop %IDList%
    {
        ID:=IDList%A_Index%
        WinGetTitle, ATitle, ahk_id %ID%
        if (isAHKScriptWindowTitle(ATitle, scriptName)) {
            WinGet, ahkPID, PID, ahk_id %ID%
            if (ahkPID && !seenPIDs.HasKey(ahkPID)) {
                seenPIDs[ahkPID] := true
                cnt := cnt + 1
            }
        }
    }

    return cnt
}

killAHKProcessesByCommandLine(scriptName, killedPIDs, killState)
{
    killed := 0
    scriptNeedle := "\" . scriptName

    for process in ComObjGet("winmgmts:").ExecQuery("Select ProcessId, Name, CommandLine from Win32_Process Where Name like 'AutoHotkey%'")
    {
        commandLine := process.CommandLine
        if(commandLine != "" && InStr(commandLine, scriptNeedle)) {
            ahkPID := process.ProcessId
            if (ahkPID && !killedPIDs.HasKey(ahkPID)) {
                Process, Close, %ahkPID%
                Process, WaitClose, %ahkPID%, 2
                killState.hardKilled := true
                killedPIDs[ahkPID] := true
                killed := killed + 1
            }
        }
    }

    return killed
}

countAHKProcessesByCommandLine(scriptName, seenPIDs)
{
    cnt := 0
    scriptNeedle := "\" . scriptName

    for process in ComObjGet("winmgmts:").ExecQuery("Select ProcessId, Name, CommandLine from Win32_Process Where Name like 'AutoHotkey%'")
    {
        commandLine := process.CommandLine
        if(commandLine != "" && InStr(commandLine, scriptNeedle)) {
            ahkPID := process.ProcessId
            if (ahkPID && !seenPIDs.HasKey(ahkPID)) {
                seenPIDs[ahkPID] := true
                cnt := cnt + 1
            }
        }
    }

    return cnt
}

isAHKScriptWindowTitle(ATitle, scriptName)
{
    return (InStr(ATitle, "\" . scriptName) || ATitle = scriptName)
}

; Post WM_MOUSEMOVE across notification-area toolbars so Explorer drops icons
; whose owning process is already gone (classic "ghost tray icon" cleanup).
RefreshTrayIcons()
{
    WM_MOUSEMOVE := 0x200
    prevDetect := A_DetectHiddenWindows
    DetectHiddenWindows, On

    titles := ["ahk_class Shell_TrayWnd", "ahk_class NotifyIconOverflowWindow"]
    controls := ["ToolbarWindow321", "ToolbarWindow322", "ToolbarWindow323", "ToolbarWindow324", "TrayNotifyWnd1"]
    iconSizes := [16, 24, 32]

    for _, title in titles {
        for _, controlName in controls {
            for _, iconSize in iconSizes {
                ControlGetPos, , , wdTray, htTray, %controlName%, %title%
                if (ErrorLevel || wdTray = "" || htTray = "" || wdTray < 1 || htTray < 1)
                    continue
                half := iconSize // 2
                if (half < 8)
                    half := 8
                y := htTray - 10
                While (y > 0) {
                    x := wdTray - half
                    While (x > 0) {
                        point := (y << 16) + x
                        PostMessage, %WM_MOUSEMOVE%, 0, %point%, %controlName%, %title%
                        x -= half
                    }
                    y -= half
                }
            }
        }
    }

    DetectHiddenWindows, %prevDetect%
}
