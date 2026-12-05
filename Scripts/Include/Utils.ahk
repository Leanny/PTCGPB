;===============================================================================
; Utils.ahk - Utility Functions
;===============================================================================
; This file contains general-purpose utility functions used throughout the bot.
; These functions handle:
;   - Delays and timing
;   - File operations (read, download)
;   - Date/time calculations
;   - Array sorting and comparison
;   - Settings migration
;   - Mission checking logic
;   - MuMu version detection
;
; Dependencies: MumuHelper.ahk (getMuMuFolder); do not call LogToFile here - use AppendGPlog for GPlog.txt
;   (Utils is #included by LaunchAllMumu.ahk without Logging.ahk).
; Used by: Multiple modules throughout 1.ahk
;===============================================================================

#Include *i MumuHelper.ahk
#Include *i %A_ScriptDir%\Include\MumuHelper.ahk
#Include *i %A_ScriptDir%\..\Scripts\Include\MumuHelper.ahk

;-------------------------------------------------------------------------------
; Delay - Configurable delay based on global Delay setting
;-------------------------------------------------------------------------------
Delay(n) {
    prof := Prof_ScopeWithCaller(A_ThisFunc)
    global botConfig
    msTime := botConfig.get("Delay") * n
    Sleep, msTime
}

DelayH(ms) {
    prof := Prof_ScopeWithCaller(A_ThisFunc)
    StartTime := A_TickCount

    while (A_TickCount - StartTime < ms) {
        Sleep, 10
    }
}
;-------------------------------------------------------------------------------
; MonthToDays - Convert month number to days elapsed in year
;-------------------------------------------------------------------------------
MonthToDays(year, month) {
    static DaysInMonths := [31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
    days := 0
    Loop, % month - 1 {
        days += DaysInMonths[A_Index]
    }
    if (month > 2 && IsLeapYear(year))
        days += 1
    return days
}

;-------------------------------------------------------------------------------
; IsLeapYear - Check if a year is a leap year
;-------------------------------------------------------------------------------
IsLeapYear(year) {
    return (Mod(year, 4) = 0 && Mod(year, 100) != 0) || Mod(year, 400) = 0
}

;-------------------------------------------------------------------------------
; DownloadFile - Download file from URL to local path
;-------------------------------------------------------------------------------
DownloadFile(url, filename) {
    prof := Prof_Scope(A_ThisFunc)
    url := url  ; Change to your hosted .txt URL "https://pastebin.com/raw/vYxsiqSs"
    RegRead, proxyEnabled, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyEnable
    RegRead, proxyServer, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyServer
    localPath = %A_ScriptDir%\..\%filename% ; Change to the folder you want to save the file
    errored := false
    try {
        whr := ComObjCreate("WinHttp.WinHttpRequest.5.1")
        if (proxyEnabled)
            whr.SetProxy(2, proxyServer)
        whr.Open("GET", url, true)
        whr.Send()
        whr.WaitForResponse()
        ids := whr.ResponseText
    } catch {
        errored := true
    }
    if(!errored) {
        FileDelete, %localPath%
        FileAppend, %ids%, %localPath%
        return true
    }
    return !errored
}

;-------------------------------------------------------------------------------
; ReadFile - Read text file and return cleaned array of values
;-------------------------------------------------------------------------------
ReadFile(filename, numbers := false) {
    prof := Prof_Scope(A_ThisFunc)
    FileRead, content, %A_ScriptDir%\..\%filename%.txt

    if (!content)
        return false

    values := []
    for _, val in StrSplit(Trim(content), "`n") {
        cleanVal := RegExReplace(val, "[^a-zA-Z0-9_]") ; Remove non-alphanumeric characters
        if (cleanVal != "")
            values.Push(cleanVal)
    }

    return values.MaxIndex() ? values : false
}

;-------------------------------------------------------------------------------
; MigrateDeleteMethod - Migrate old delete method names to new format
;-------------------------------------------------------------------------------
MigrateDeleteMethod(oldMethod) {
    if (oldMethod = "13 Pack") {
        return "Create Bots (13P)"
    } else if (oldMethod = "Inject") {
        return "Inject 13P+"
    } else if (oldMethod = "Inject for Reroll") {
        return "Inject Wonderpick 96P+"
    } else if (oldMethod = "Inject Missions") {
        return "Inject 13P+"
    }
    return oldMethod
}

;-------------------------------------------------------------------------------
; getChangeDateTime - Calculate the server reset time in local timezone
;-------------------------------------------------------------------------------
getChangeDateTime() {
    offset := A_Now
    currenttimeutc := A_NowUTC
    EnvSub, offset, %currenttimeutc%, Hours   ;offset from local timezone to UTC

    resetTime := SubStr(A_Now, 1, 8) "060000" ;today at 6am [utc] zero seconds is the reset time at UTC
    resetTime += offset, Hours                ;reset time in local timezone

    ;find the closest reset time
    currentTime := A_Now
    timeToReset := resetTime
    EnvSub, timeToReset, %currentTime%, Hours
    if(timeToReset > 12) {
        resetTime += -1, Days
    } else if (timeToReset < -12) {
        resetTime += 1, Days
    }

    return resetTime
}

;-------------------------------------------------------------------------------
; getShowcaseLikesCycleKey - YYYYMMDD of the current server-reset day (06:00 UTC)
;-------------------------------------------------------------------------------
getShowcaseLikesCycleKey() {
    nowUTC := A_NowUTC
    resetUTC := SubStr(nowUTC, 1, 8) . "060000"
    if (nowUTC < resetUTC)
        resetUTC += -1, Days
    return SubStr(resetUTC, 1, 8)
}

;-------------------------------------------------------------------------------
; resetShowcaseLikesIfNewCycle - Shared daily showcase counter reset
;-------------------------------------------------------------------------------
resetShowcaseLikesIfNewCycle() {
    global botConfig

    botConfig.loadIniSectionFromSettingsFile("Extra")
    cycleKey := getShowcaseLikesCycleKey()
    storedKey := botConfig.get("showcaseLikesCycleKey")
    if (storedKey = cycleKey)
        return false

    botConfig.set("showcaseLikes", 5, "Extra")
    botConfig.set("showcaseLikesCycleKey", cycleKey, "Extra")
    botConfig.saveConfigToSettings("Extra")
    utilDir := RegExReplace(A_LineFile, "\\[^\\]+$")
    showcaseLogPath := utilDir . "\..\..\Logs\ShowcaseLog.txt"
    SplitPath, showcaseLogPath,, showcaseLogDir
    if !FileExist(showcaseLogDir)
        FileCreateDir, %showcaseLogDir%
    FormatTime, readableTime, %A_Now%, yyyy-MM-dd HH:mm:ss
    FileAppend, % "[" . readableTime . "] Showcase likes reset for daily cycle " . cycleKey . "`n", %showcaseLogPath%
    return true
}

;-------------------------------------------------------------------------------
; checkShouldDoMissions - Determine if missions should be executed
;-------------------------------------------------------------------------------
checkShouldDoMissions() {
    global botConfig, session

    if (session.get("missionDoneList")["beginnerMissionsDone"]) {
        return false
    }

    if (botConfig.get("deleteMethod") = "Create Bots (13P)") {
        return (!session.get("friendIDs") && botConfig.get("FriendID") = "" && session.get("accountOpenPacks") < session.get("maxAccountPackNum")) || (session.get("friendIDs") || botConfig.get("FriendID") != "")
    }
    else if (botConfig.get("deleteMethod") = "Inject Missions") {
        return true
    }
    else if (botConfig.get("deleteMethod") = "Inject 13P+" || botConfig.get("deleteMethod") = "Inject Wonderpick 96P+") {
        ; if(verboseLogging)
        ; LogToFile("Skipping missions for " . deleteMethod . " method - missions only run for 'Inject Missions'")
        return false
    }
    else {
        ; For non-injection methods (like regular delete methods)
        return (!session.get("friendIDs") && botConfig.get("FriendID") = "" && session.get("accountOpenPacks") < session.get("maxAccountPackNum")) || (session.get("friendIDs") || botConfig.get("FriendID") != "")
    }
}

;===============================================================================
; Array Sorting Functions
;===============================================================================

;-------------------------------------------------------------------------------
; SortArraysByProperty - Sort multiple parallel arrays by a property
;-------------------------------------------------------------------------------
SortArraysByProperty(fileNames, fileTimes, packCounts, property, ascending) {
    prof := Prof_Scope(A_ThisFunc)
    n := fileNames.MaxIndex()

    ; Create an array of indices for sorting
    indices := []
    Loop, %n% {
        indices.Push(A_Index)
    }

    ; Sort the indices based on the specified property
    if (property == "time") {
        if (ascending) {
            ; Sort by time ascending
            Sort(indices, Func("CompareIndicesByTimeAsc").Bind(fileTimes))
        } else {
            ; Sort by time descending
            Sort(indices, Func("CompareIndicesByTimeDesc").Bind(fileTimes))
        }
    } else if (property == "packs") {
        if (ascending) {
            ; Sort by pack count ascending
            Sort(indices, Func("CompareIndicesByPacksAsc").Bind(packCounts))
        } else {
            ; Sort by pack count descending
            Sort(indices, Func("CompareIndicesByPacksDesc").Bind(packCounts))
        }
    }

    ; Create temporary arrays for sorted values
    sortedFileNames := []
    sortedFileTimes := []
    sortedPackCounts := []

    ; Populate sorted arrays based on sorted indices
    Loop, %n% {
        idx := indices[A_Index]
        sortedFileNames.Push(fileNames[idx])
        sortedFileTimes.Push(fileTimes[idx])
        sortedPackCounts.Push(packCounts[idx])
    }

    ; Copy sorted values back to original arrays
    Loop, %n% {
        fileNames[A_Index] := sortedFileNames[A_Index]
        fileTimes[A_Index] := sortedFileTimes[A_Index]
        packCounts[A_Index] := sortedPackCounts[A_Index]
    }
}

;-------------------------------------------------------------------------------
; Sort - Helper function to sort an array using a custom comparison function
;-------------------------------------------------------------------------------
Sort(array, compareFunc) {
    prof := Prof_Scope(A_ThisFunc)
    QuickSort(array, 1, array.MaxIndex(), compareFunc)
    return array
}

;-------------------------------------------------------------------------------
; QuickSort - Iterative quicksort implementation
;-------------------------------------------------------------------------------
QuickSort(array, left, right, compareFunc) {
    prof := Prof_Scope(A_ThisFunc)
    ; Create a manual stack to avoid deep recursion
    stack := []
    stack.Push([left, right])

    ; Process all partitions iteratively
    while (stack.Length() > 0) {
        current := stack.Pop()
        currentLeft := current[1]
        currentRight := current[2]

        if (currentLeft < currentRight) {
            ; Use middle element as pivot
            pivotIndex := Floor((currentLeft + currentRight) / 2)
            pivotValue := array[pivotIndex]

            ; Move pivot to end
            temp := array[pivotIndex]
            array[pivotIndex] := array[currentRight]
            array[currentRight] := temp

            ; Move all elements smaller than pivot to the left
            storeIndex := currentLeft
            i := currentLeft
            while (i < currentRight) {
                if (compareFunc.Call(array[i], array[currentRight]) < 0) {
                    ; Swap elements
                    temp := array[i]
                    array[i] := array[storeIndex]
                    array[storeIndex] := temp
                    storeIndex++
                }
                i++
            }

            ; Move pivot to its final place
            temp := array[storeIndex]
            array[storeIndex] := array[currentRight]
            array[currentRight] := temp

            ; Push the larger partition first (optimization)
            if (storeIndex - currentLeft < currentRight - storeIndex) {
                stack.Push([storeIndex + 1, currentRight])
                stack.Push([currentLeft, storeIndex - 1])
            } else {
                stack.Push([currentLeft, storeIndex - 1])
                stack.Push([storeIndex + 1, currentRight])
            }
        }
    }
}

;===============================================================================
; Comparison Functions for Sorting
;===============================================================================

CompareIndicesByTimeAsc(times, a, b) {
    timeA := times[a]
    timeB := times[b]
    return timeA < timeB ? -1 : (timeA > timeB ? 1 : 0)
}

CompareIndicesByTimeDesc(times, a, b) {
    timeA := times[a]
    timeB := times[b]
    return timeB < timeA ? -1 : (timeB > timeA ? 1 : 0)
}

CompareIndicesByPacksAsc(packs, a, b) {
    packsA := packs[a]
    packsB := packs[b]
    return packsA < packsB ? -1 : (packsA > packsB ? 1 : 0)
}

CompareIndicesByPacksDesc(packs, a, b) {
    packsA := packs[a]
    packsB := packs[b]
    return packsB < packsA ? -1 : (packsB > packsA ? 1 : 0)
}

InitializeHiddenConsole() {
    previousHwnd := DllCall("GetForegroundWindow", "Ptr")

    if (!DllCall("GetConsoleWindow", "Ptr"))
        DllCall("AllocConsole")

    DllCall("SetConsoleTitle", "Str", A_ScriptFullPath)
    HideAllocatedConsole()
    SetTimer, HideAllocatedConsole, -1000

    RestorePreviousForegroundWindow(previousHwnd)
}

RestorePreviousForegroundWindow(previousHwnd) {
    if (!previousHwnd || !DllCall("IsWindow", "Ptr", previousHwnd) || !DllCall("IsWindowVisible", "Ptr", previousHwnd))
        return false

    if (DllCall("IsIconic", "Ptr", previousHwnd))
        return false

    return DllCall("SetForegroundWindow", "Ptr", previousHwnd)
}

HideAllocatedConsole() {
    consoleHwnd := DllCall("GetConsoleWindow", "Ptr")
    if (consoleHwnd) {
        DllCall("ShowWindow", "Ptr", consoleHwnd, "Int", 0)
        WinHide, ahk_id %consoleHwnd%
    }
}

GetScriptIniPathByName(scriptName) {
    scriptName := StrReplace(scriptName, ".ahk")
    if (RegExMatch(A_ScriptDir, "i)\\Include$"))
        return A_ScriptDir . "\..\" . scriptName . ".ini"
    return A_ScriptDir . "\" . scriptName . ".ini"
}

GetWindowRect(hwnd) {
    if (!hwnd || !DllCall("IsWindow", "Ptr", hwnd))
        return ""

    VarSetCapacity(rect, 16, 0)
    if (!DllCall("GetWindowRect", "Ptr", hwnd, "Ptr", &rect))
        return ""

    return {left: NumGet(rect, 0, "Int")
        , top: NumGet(rect, 4, "Int")
        , right: NumGet(rect, 8, "Int")
        , bottom: NumGet(rect, 12, "Int")}
}

RectsOverlap(rectA, rectB, minArea := 1024) {
    if (!IsObject(rectA) || !IsObject(rectB))
        return false

    left := (rectA.left > rectB.left) ? rectA.left : rectB.left
    top := (rectA.top > rectB.top) ? rectA.top : rectB.top
    right := (rectA.right < rectB.right) ? rectA.right : rectB.right
    bottom := (rectA.bottom < rectB.bottom) ? rectA.bottom : rectB.bottom

    overlapW := right - left
    overlapH := bottom - top
    return (overlapW > 0 && overlapH > 0 && (overlapW * overlapH) >= minArea)
}

IsIgnoredCoverWindow(hwnd, targetHwnd) {
    if (!hwnd || hwnd = targetHwnd)
        return true

    if (!DllCall("IsWindow", "Ptr", hwnd) || !DllCall("IsWindowVisible", "Ptr", hwnd))
        return true

    if (DllCall("IsIconic", "Ptr", hwnd))
        return true

    WinGetClass, winClass, ahk_id %hwnd%
    if (winClass = "Qt5156QWindowIcon" || winClass = "AutoHotkey" || winClass = "AutoHotkeyGUI" || winClass = "#32770")
        return true

    if (winClass = "Progman" || winClass = "WorkerW" || winClass = "Shell_TrayWnd" || winClass = "Button")
        return true

    WinGet, style, Style, ahk_id %hwnd%
    if (!(style & 0x10000000))
        return true

    WinGet, exStyle, ExStyle, ahk_id %hwnd%
    if (exStyle & 0x80)
        return true

    return false
}

CaptureMuMuCoverWindow(winTitle) {
    targetHwnd := WinExist(winTitle . " ahk_class Qt5156QWindowIcon")
    if (!targetHwnd)
        return ""

    targetRect := GetWindowRect(targetHwnd)
    if (!IsObject(targetRect))
        return ""

    WinGet, IDList, List
    Loop %IDList%
    {
        hwnd := IDList%A_Index%
        if (hwnd = targetHwnd)
            break

        if (IsIgnoredCoverWindow(hwnd, targetHwnd))
            continue

        coverRect := GetWindowRect(hwnd)
        if (RectsOverlap(targetRect, coverRect))
            return hwnd
    }

    return ""
}

StoreMuMuCoverWindow(winTitle, coverHwnd := "") {
    iniFile := GetScriptIniPathByName(winTitle)
    if (coverHwnd && DllCall("IsWindow", "Ptr", coverHwnd))
        IniWrite, %coverHwnd%, %iniFile%, WindowState, coverHwnd
    else
        IniDelete, %iniFile%, WindowState, coverHwnd
}

GetStoredMuMuCoverWindow(winTitle) {
    iniFile := GetScriptIniPathByName(winTitle)
    IniRead, coverHwnd, %iniFile%, WindowState, coverHwnd,
    if (coverHwnd && DllCall("IsWindow", "Ptr", coverHwnd))
        return coverHwnd
    return ""
}

ClearStoredMuMuCoverWindow(winTitle) {
    iniFile := GetScriptIniPathByName(winTitle)
    IniDelete, %iniFile%, WindowState, coverHwnd
}

GetMuMuCoverWindowForMaintenance(winTitle) {
    coverHwnd := GetStoredMuMuCoverWindow(winTitle)
    if (coverHwnd)
        return coverHwnd

    return CaptureMuMuCoverWindow(winTitle)
}

RestoreMuMuCoverWindow(coverHwnd, winTitle := "") {
    if (winTitle != "")
        ClearStoredMuMuCoverWindow(winTitle)

    if (!coverHwnd || !DllCall("IsWindow", "Ptr", coverHwnd) || !DllCall("IsWindowVisible", "Ptr", coverHwnd))
        return false

    if (DllCall("IsIconic", "Ptr", coverHwnd))
        return false

    ; Raise the previous covering window back above MuMu without stealing focus.
    return DllCall("SetWindowPos", "Ptr", coverHwnd, "Ptr", 0
        , "Int", 0, "Int", 0, "Int", 0, "Int", 0, "UInt", 0x53)
}

;-------------------------------------------------------------------------------
; SafeReload - Restart the script without race conditions
;-------------------------------------------------------------------------------
; Use AutoHotkey's built-in Reload path. Keep a small diagnostic trail, but do
; not spawn a separate replacement process from this common reload helper.
SafeReload(reason := "") {
    static reloadInProgress := false

    if (reloadInProgress) {
        LogReloadMessage("SafeReload re-entered; exiting current process | reason=" . reason)
        ExitApp
    }

    reloadInProgress := true
    currentPID := DllCall("GetCurrentProcessId", "UInt")
    LogReloadMessage("SafeReload requested | script=" . A_ScriptName . " | pid=" . currentPID . " | reason=" . reason)

    if(IsFunc("CleanupBeforeExit")) {
        OnExit("CleanupBeforeExit", 0)
        cleanupFn := Func("CleanupBeforeExit")
        cleanupFn.Call()
    }

    Reload
    Sleep, 1000
    if (ErrorLevel) {
        LogReloadMessage("Built-in Reload returned ErrorLevel=" . ErrorLevel . " | reason=" . reason)
        reloadInProgress := false
    }
}

LogReloadMessage(message) {
    if (IsFunc("LogToFile")) {
        logFn := Func("LogToFile")
        logFn.Call(message, "Reload.txt")
        ; Also in the script's own log, so its timeline shows why it restarted.
        logFn.Call("[info] " . message)
        return
    }

    logDir := ""
    if (IsFunc("getScriptBaseFolder")) {
        logDir := getScriptBaseFolder() . "\Logs"
    } else {
        logDir := A_ScriptDir . "\..\Logs"
        if (!FileExist(logDir) && FileExist(A_ScriptDir . "\..\..\Logs"))
            logDir := A_ScriptDir . "\..\..\Logs"
    }
    if (!FileExist(logDir))
        FileCreateDir, %logDir%

    logFile := logDir . "\Reload.txt"
    FormatTime, now,, yyyy-MM-dd HH:mm:ss
    FileAppend, % "[" . now . "] " . message . "`n", %logFile%
}

;-------------------------------------------------------------------------------
; getMumuInstanceNum - Get MuMu instance number from player name
;-------------------------------------------------------------------------------
getMumuInstanceNum(scriptName, mumuFolder) {
    if (scriptName == "") {
        return ""
    }

    ; Loop through all directories in the base folder
    Loop, Files, %mumuFolder%\vms\*, D
    {
        folder := A_LoopFileFullPath
        configFolder := folder "\configs"

        IfExist, %configFolder%
        {
            extraConfigFile := configFolder "\extra_config.json"

            IfExist, %extraConfigFile%
            {
                FileRead, extraConfigContent, %extraConfigFile%
                RegExMatch(extraConfigContent, """playerName"":\s*""(.*?)""", playerName)
                if (playerName1 == scriptName) {
                    RegExMatch(A_LoopFileFullPath, "[^-]+$", mumuNum)
                    return mumuNum
                }

            }
        }
    }
    return ""
}

;-------------------------------------------------------------------------------
; Run_ - Run as non-administrator (required for MuMu)
;-------------------------------------------------------------------------------
Run_(target, args:="", workdir:="") {
    try
        ShellRun(target, args, workdir)
    catch e
        Run % args="" ? target : target " " args, % workdir
}

;-------------------------------------------------------------------------------
; ShellRun - Shell execution helper for running as non-admin
; By Lexikos - http://creativecommons.org/publicdomain/zero/1.0/
;-------------------------------------------------------------------------------
ShellRun(prms*) {
    shellWindows := ComObjCreate("Shell.Application").Windows
    VarSetCapacity(_hwnd, 4, 0)
    desktop := shellWindows.FindWindowSW(0, "", 8, ComObj(0x4003, &_hwnd), 1)

    if ptlb := ComObjQuery(desktop
        , "{4C96BE40-915C-11CF-99D3-00AA004AE837}"
        , "{000214E2-0000-0000-C000-000000000046}") {
        if DllCall(NumGet(NumGet(ptlb+0)+15*A_PtrSize), "ptr", ptlb, "ptr*", psv:=0) = 0 {
            VarSetCapacity(IID_IDispatch, 16)
            NumPut(0x46000000000000C0, NumPut(0x20400, IID_IDispatch, "int64"), "int64")

            DllCall(NumGet(NumGet(psv+0)+15*A_PtrSize), "ptr", psv
                , "uint", 0, "ptr", &IID_IDispatch, "ptr*", pdisp:=0)

            shell := ComObj(9,pdisp,1).Application
            shell.ShellExecute(prms*)

            ObjRelease(psv)
        }
        ObjRelease(ptlb)
    }
}

CmdRet(sCmd, callBackFuncObj := "", encoding := "") {
    prof := Prof_Scope(A_ThisFunc)
    static HANDLE_FLAG_INHERIT := 0x00000001, flags := HANDLE_FLAG_INHERIT
        , STARTF_USESTDHANDLES := 0x100, CREATE_NO_WINDOW := 0x08000000

    (encoding = "" && encoding := "cp" . DllCall("GetOEMCP", "UInt"))
    DllCall("CreatePipe", "PtrP", hPipeRead, "PtrP", hPipeWrite, "Ptr", 0, "UInt", 0)
    DllCall("SetHandleInformation", "Ptr", hPipeWrite, "UInt", flags, "UInt", HANDLE_FLAG_INHERIT)

    VarSetCapacity(STARTUPINFO , siSize :=    A_PtrSize*4 + 4*8 + A_PtrSize*5, 0)
    NumPut(siSize              , STARTUPINFO)
    NumPut(STARTF_USESTDHANDLES, STARTUPINFO, A_PtrSize*4 + 4*7)
    NumPut(hPipeWrite          , STARTUPINFO, A_PtrSize*4 + 4*8 + A_PtrSize*3)
    NumPut(hPipeWrite          , STARTUPINFO, A_PtrSize*4 + 4*8 + A_PtrSize*4)

    VarSetCapacity(PROCESS_INFORMATION, A_PtrSize*2 + 4*2, 0)

    if !DllCall("CreateProcess", "Ptr", 0, "Str", sCmd, "Ptr", 0, "Ptr", 0, "UInt", true, "UInt", CREATE_NO_WINDOW
        , "Ptr", 0, "Ptr", 0, "Ptr", &STARTUPINFO, "Ptr", &PROCESS_INFORMATION)
    {
        DllCall("CloseHandle", "Ptr", hPipeRead)
        DllCall("CloseHandle", "Ptr", hPipeWrite)
        throw "CreateProcess is failed"
    }
    DllCall("CloseHandle", "Ptr", hPipeWrite)

    ; Watch the child process instead of waiting for the pipe to close: a background process
    ; it spawned (e.g. the adb server) can inherit the write end and keep it open forever.
    ; Exit state is sampled before draining, so all output written before exit is read.
    hProcess := NumGet(PROCESS_INFORMATION)
    VarSetCapacity(sTemp, 4096)
    Loop {
        exited := (DllCall("WaitForSingleObject", "Ptr", hProcess, "UInt", 0, "UInt") = 0)
        pipeOpen := true
        Loop {
            avail := 0
            if !DllCall("PeekNamedPipe", "Ptr", hPipeRead, "Ptr", 0, "UInt", 0, "Ptr", 0, "UIntP", avail, "Ptr", 0) {
                pipeOpen := false   ; every writer closed the pipe
                break
            }
            if (avail = 0)
                break
            nSize := 0
            if !DllCall("ReadFile", "Ptr", hPipeRead, "Ptr", &sTemp, "UInt", (avail < 4096 ? avail : 4096), "UIntP", nSize, "Ptr", 0) {
                pipeOpen := false
                break
            }
            sOutput .= stdOut := StrGet(&sTemp, nSize, encoding)
            ( callBackFuncObj && callBackFuncObj.Call(stdOut) )
        }
        if (exited || !pipeOpen)
            break
        DllCall("WaitForSingleObject", "Ptr", hProcess, "UInt", 15, "UInt")
    }
    DllCall("CloseHandle", "Ptr", NumGet(PROCESS_INFORMATION))
    DllCall("CloseHandle", "Ptr", NumGet(PROCESS_INFORMATION, A_PtrSize))
    DllCall("CloseHandle", "Ptr", hPipeRead)
    Return sOutput
}

writeMetricEpoch(scriptName, metricName) {
    if(InStr(scriptName, "Main"))
        return 0

    scriptName := StrReplace(scriptName, ".ahk")

    now := A_NowUTC
    EnvSub, now, 1970, seconds
    iniPath := GetScriptIniPathByName(scriptName)
    IniWrite, %now%, %iniPath%, Metrics, %metricName%
    return now
}

writeLastEndEpoch(scriptName) {
    return writeMetricEpoch(scriptName, "LastEndEpoch")
}

writeLastStartEpoch(scriptName) {
    if(InStr(scriptName, "Main"))
        return 0

    scriptName := StrReplace(scriptName, ".ahk")
    iniPath := GetScriptIniPathByName(scriptName)
    nowUtc := A_NowUTC
    IniWrite, %nowUtc%, %iniPath%, Metrics, LastStartTimeUTC
    EnvSub, nowUtc, 1970, seconds
    IniWrite, %nowUtc%, %iniPath%, Metrics, LastStartEpoch
    return nowUtc
}

; Stamp LastStartEpoch before the boot gate when a new run cycle begins (LastEnd >= LastStart).
markRunStartEpochIfPending(scriptName) {
    if(InStr(scriptName, "Main"))
        return 0

    scriptName := StrReplace(scriptName, ".ahk")
    iniPath := GetScriptIniPathByName(scriptName)
    IniRead, lastEnd, %iniPath%, Metrics, LastEndEpoch, 0
    IniRead, lastStart, %iniPath%, Metrics, LastStartEpoch, 0
    if ((lastEnd + 0) >= (lastStart + 0))
        return writeLastStartEpoch(scriptName)
    return lastStart + 0
}

writeLastActivityEpoch(scriptName, minIntervalMs := 0) {
    static lastWriteTick := Object()

    scriptName := StrReplace(scriptName, ".ahk")
    if (minIntervalMs > 0 && lastWriteTick.HasKey(scriptName) && (A_TickCount - lastWriteTick[scriptName]) < minIntervalMs)
        return 0

    lastWriteTick[scriptName] := A_TickCount
    return writeMetricEpoch(scriptName, "LastActivityEpoch")
}

clearLastActivityEpoch(scriptName) {
    if(InStr(scriptName, "Main"))
        return 0

    scriptName := StrReplace(scriptName, ".ahk")
    iniPath := GetScriptIniPathByName(scriptName)
    IniWrite, 0, %iniPath%, Metrics, LastActivityEpoch
    return 0
}

SerializeArray(arr) {
    str := ""
    for index, value in arr {
        str .= index . ":" . value . ", "
    }
    return RTrim(str, ",")
}

restartInstance(){
    prof := Prof_Scope(A_ThisFunc)
    global session

    coverHwnd := CaptureMuMuCoverWindow(session.get("scriptName"))
    StoreMuMuCoverWindow(session.get("scriptName"), coverHwnd)
    killInstance(session.get("scriptName"))
    Sleep, 2000
    launchInstance(session.get("scriptName"))
    Sleep, 5000
}

; PID of the instance's MuMuVMMHeadless.exe. The WMI process scan behind it takes ~400ms,
; so the PID is cached until that process exits (for example after an instance restart).
GetMuMuVMProcessId(scriptName) {
    static cache := {}, missCache := {}

    if (cache.HasKey(scriptName)) {
        cachedPID := cache[scriptName]
        Process, Exist, %cachedPID%
        if (ErrorLevel = cachedPID)
            return cachedPID
        cache.Delete(scriptName)
    }

    ; Don't repeat the slow WMI scan on every call when the VM wasn't found.
    if (missCache.HasKey(scriptName) && A_TickCount - missCache[scriptName] < 60000)
        return 0

    mumuFolder := getMuMuFolder()
    mumuInstanceNo := getMumuInstanceNum(scriptName, mumuFolder)

    ; The VM name is MuMuPlayerGlobal-<android>-<n> (12.0 = Android 12, 15.0 = Android 15).
    ; Android 12 VMs run in MuMuVMMHeadless.exe ("--comment <vm> --startvm"), which
    ; holds the GPU memory. Android 15 VMs have no headless process: the GPU memory
    ; sits in MuMuNxDevice.exe ("--vm <vm>"). Android 12 VMs also have a
    ; MuMuNxDevice.exe, so the headless process wins when both exist.
    vmPattern := "i)MuMuPlayer(Global)?-\d+\.\d+-" . mumuInstanceNo . "(\s|""|$)"

    objWMIService := ComObjGet("winmgmts:{impersonationLevel=impersonate}!\\.\root\cimv2")
    headlessPID := 0, devicePID := 0
    processQuery := "SELECT ProcessId, Name, CommandLine FROM Win32_Process WHERE Name = 'MuMuVMMHeadless.exe' OR Name = 'MuMuNxDevice.exe'"
    colProcesses := objWMIService.ExecQuery(processQuery)

    for objProcess in colProcesses {
        if (mumuInstanceNo = "" || !RegExMatch(objProcess.CommandLine, vmPattern))
            continue
        if (objProcess.Name = "MuMuVMMHeadless.exe")
            headlessPID := objProcess.ProcessId
        else if (!devicePID)
            devicePID := objProcess.ProcessId
    }

    TargetPID := headlessPID ? headlessPID : devicePID
    if (TargetPID) {
        cache[scriptName] := TargetPID
        missCache.Delete(scriptName)
    } else {
        missCache[scriptName] := A_TickCount
    }
    return TargetPID
}

GetVRAMByScriptName(scriptName) {
    prof := Prof_Scope(A_ThisFunc)
    TargetPID := GetMuMuVMProcessId(scriptName)
    if (!TargetPID)
        return 0
    VRAM_Result := GetGPUProcessMemory(TargetPID)

    if (VRAM_Result != "")
        return VRAM_Result
    else
        return 0
}

killInstance(instanceNum := "")
{
    killed := 0

    pID := checkInstance(instanceNum)
    if pID {
        Process, Close, %pID%
        killed := killed + 1
    }

    return killed
}

checkInstance(instanceNum := "")
{
    ret := WinExist(instanceNum . " ahk_class Qt5156QWindowIcon")
    if(ret)
    {
        WinGet, temp_pid, PID, ahk_id %ret%
        return temp_pid
    }

    return ""
}

launchInstance(instanceNum := "")
{
    mumuFolder := getMuMuFolder()

    if(instanceNum != "") {
        mumuNum := getMumuInstanceNum(instanceNum, mumuFolder)
        if(mumuNum != "") {
            mumuExe := mumuFolder . "\shell\MuMuPlayer.exe"
            if !FileExist(mumuExe)
                mumuExe := mumuFolder . "\nx_main\MuMuNxMain.exe"
            Run_(mumuExe, "-v " . mumuNum)
        }
    }
}

getScriptBaseFolder(){
    SplitPath, A_LineFile,, currentDir
    SplitPath, currentDir,, parentDir
    SplitPath, parentDir,, grandParentDir

    return grandParentDir
}

GetGPUMemoryByWMI(pid){
    ; First try WMI GPU perf counters (more stable across systems than PDH wildcard reads).
    try {
        objPerfWMI := ComObjGet("winmgmts:{impersonationLevel=impersonate}!\\.\root\cimv2")
        perfQuery := "SELECT LocalUsage FROM Win32_PerfFormattedData_GPUPerformanceCounters_GPUProcessMemory WHERE Name LIKE 'pid_" . pid . "%'"
        colPerf := objPerfWMI.ExecQuery(perfQuery)
        totalLocalUsage := 0
        sampleCount := 0
        for perfItem in colPerf {
            value := perfItem.LocalUsage + 0
            totalLocalUsage += value
            sampleCount++
        }
        if (sampleCount > 0 && totalLocalUsage > 0)
            return totalLocalUsage
    }
}

GetGPUMemoryByPDH(pid, bClose := false){
    static isExit := false
    static hModule := 0, hQuery := 0, hCounter := 0, currentPID := 0
    static PDH_FMT_LARGE := 0x400

    if(isExit)
        return 0.00

    if (bClose) {
        if (hQuery)
            DllCall("pdh\PdhCloseQuery", "Ptr", hQuery)
        if (hModule)
            DllCall("FreeLibrary", "Ptr", hModule)

        hModule := 0, hQuery := 0, hCounter := 0, currentPID := 0
        isExit := true
        return 0.00
    }

    if (!hQuery || currentPID != pid) {
        if (hQuery)
            DllCall("pdh\PdhCloseQuery", "Ptr", hQuery)

        if (!hModule)
            hModule := DllCall("LoadLibrary", "Str", "pdh.dll", "Ptr")

        DllCall("pdh\PdhOpenQuery", "Ptr", 0, "Ptr", 0, "Ptr*", hQuery)
        counterPath := "\GPU Process Memory(pid_" . pid . "_*)\Local Usage"
        DllCall("pdh\PdhAddEnglishCounterW", "Ptr", hQuery, "WStr", counterPath, "Ptr", 0, "Ptr*", hCounter)

        currentPID := pid
    }

    DllCall("pdh\PdhCollectQueryData", "Ptr", hQuery)

    bufferSize := 0
    itemCount := 0

    DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", hCounter, "UInt", PDH_FMT_LARGE, "UInt*", bufferSize, "UInt*", itemCount, "Ptr", 0)

    totalBytes := 0

    if (bufferSize > 0) {
        VarSetCapacity(itemBuffer, bufferSize, 0)
        status := DllCall("pdh\PdhGetFormattedCounterArrayW", "Ptr", hCounter, "UInt", PDH_FMT_LARGE, "UInt*", bufferSize, "UInt*", itemCount, "Ptr", &itemBuffer)

        if (status == 0) {
            offset := 0
            is64bit := (A_PtrSize == 8)
            itemSize := is64bit ? 24 : 16
            valueOffset := is64bit ? 16 : 8

            Loop, %itemCount% {
                val := NumGet(itemBuffer, offset + valueOffset, "Int64")
                totalBytes += val
                offset += itemSize
            }
        }
    }

    return totalBytes
}

GetGPUProcessMemory(pid) {
    mode := "PDH"

    gpuMemValue := GetGPUMemoryByPDH(pid)
    if(gpuMemValue = 0){
        mode := "WMI"
        gpuMemValue := GetGPUMemoryByWMI(pid)
    }

    if(gpuMemValue = 0)
        return {"Usage":0.00, "Mode":mode}
    else
        return {"Usage":Round(gpuMemValue / 1024 / 1024 / 1024, 2), "Mode":mode}
}

getScreenHandle(ParentTitle){
    WinGet, ControlList, ControlList, %ParentTitle%
    Loop, Parse, ControlList, `n
    {
        ControlGet, hCtrl, Hwnd,, %A_LoopField%, %ParentTitle%
        if (A_LoopField = "nemuwin1") {
            return hCtrl
        }
    }
}

FixInstanceScreen(instanceNo){
    instanceTitle := instanceNo . " ahk_class Qt5156QWindowIcon"
    SendMessage, 0x0005, 1, 0,, %instanceTitle%
    Sleep, 50
    SendMessage, 0x0005, 0, 0,, %instanceTitle%
    Sleep, 500
    YCoord := 532 + MuMuBias()
    WinMove, %instanceTitle%, , , , 283, %YCoord%
}

getMuMuHwnd(winTitle) {
    static cachedHwnd := 0

    if (cachedHwnd && WinExist("ahk_id " . cachedHwnd)) {
        return cachedHwnd
    }

    cachedHwnd := WinExist(winTitle . " ahk_class Qt5156QWindowIcon")
    return cachedHwnd
}

FormatMsToAgo(ms) {
    totalSec := ms // 1000
    if (totalSec < 1) return "Just now"

        m := totalSec // 60
    s := Mod(totalSec, 60)

    result := ""
    if (m > 0)
        result .= m "m "
    result .= s "s ago"

    return result
}

updateTotalTime(){
    global session

    totalSeconds := Round((A_TickCount - session.get("rerollStartTime")) / 1000) ; Total time in seconds

    session.set("hhours", Floor(totalSeconds / 3600)) ; Total Seconds
    session.set("mminutes", Floor(Mod(totalSeconds, 3600) / 60)) ; Total minutes
    session.set("sseconds", Mod(totalSeconds, 60)) ; Total remaining seconds
}

;-------------------------------------------------------------------------------
; AppendGPlog ? log under repo Logs\ (same folder as LogToFile in Logging.ahk).
; Utils.ahk is #included by scripts that do not load Logging.ahk (e.g. LaunchAllMumu),
; so we must not call LogToFile() here.
;-------------------------------------------------------------------------------
AppendGPlog(message) {
    utilDir := RegExReplace(A_LineFile, "\\[^\\]+$")
    logPath := utilDir . "\..\..\Logs\GPlog.txt"
    SplitPath, logPath,, logDir
    if !FileExist(logDir)
        FileCreateDir, %logDir%
    FormatTime, readableTime, %A_Now%, yyyy-MM-dd HH:mm:ss
    Loop, {
        FileAppend, % "[" readableTime "] " message "`n", %logPath%
        if !ErrorLevel
            break
        Sleep, 10
    }
}

;-------------------------------------------------------------------------------
; AppendFriendCodeToManualVipIds - solo reroll path: persist GP account for Main GP Test
; Uses the same "code | name | stars/5" format as vip_ids.txt when metadata exists.
;-------------------------------------------------------------------------------
AppendFriendCodeToManualVipIds(friendCodeRaw) {
    global session

    if (friendCodeRaw = "" || friendCodeRaw = "Unknown")
        return
    clean := RegExReplace(friendCodeRaw, "\D", "")
    if (!RegExMatch(clean, "^\d{16}$")) {
        AppendGPlog("AppendFriendCodeToManualVipIds: skip invalid code: " . friendCodeRaw)
        return
    }

    name := ""
    starCount := ""
    if (IsObject(session)) {
        if (session.get("manualVipValidity") = "Invalid") {
            AppendGPlog("Solo reroll: skipped manual_vip_ids.txt append for invalid GP: " . clean)
            return
        }
        name := Trim(session.get("manualVipName"))
        starCount := Trim(session.get("manualVipStarCount"))
    }
    if (name = "Unknown")
        name := ""

    lineToWrite := clean
    if (RegExMatch(starCount, "^\d+$"))
        lineToWrite := clean . " | " . name . " | " . starCount . "/5"

    manualPath := A_ScriptDir . "\..\manual_vip_ids.txt"
    if FileExist(manualPath) {
        FileRead, existing, %manualPath%
        found := false
        updated := false
        newContent := ""
        Loop, Parse, existing, `n, `r
        {
            line := Trim(A_LoopField)
            if (line = "")
                continue
            if InStr(line, " | ") {
                parts := StrSplit(line, " | ")
                lineDigits := RegExReplace(Trim(parts[1]), "\D", "")
            } else {
                lineDigits := RegExReplace(line, "\D", "")
            }
            if (lineDigits = clean) {
                found := true
                if (!InStr(line, " | ") && lineToWrite != clean) {
                    line := lineToWrite
                    updated := true
                }
            }
            newContent .= line . "`n"
        }
        if (found) {
            if (updated) {
                FileDelete, %manualPath%
                FileAppend, %newContent%, %manualPath%
                AppendGPlog("Solo reroll: updated manual_vip_ids.txt: " . lineToWrite)
            }
            else
                return
            return
        }
    }
    FileAppend, %lineToWrite%`n, %manualPath%
    AppendGPlog("Solo reroll: appended to manual_vip_ids.txt: " . lineToWrite)
}

HasVal(haystack, needle) {
    if !(IsObject(haystack)) || (haystack.Length() = 0)
        return 0
    for index, value in haystack
        if (value = needle)
            return index
    return 0
}

; Fast screen capture (RegionCap.dll) is off until RegionCap_SelfTest() has found a capture method that
; returns real pixels on this machine. 1.ahk runs the test only when the Tools & System setting
; useFastScreenCapture is on (default off); scripts that never run it always use the full-window capture.
; g_regionCapMode: 0 = off, 1 = WGC, 2 = DwmGetDxSharedSurface, 3 = DLL default order (DLL without HC_SetMode).
FastScreenCaptureEnabled() {
    global g_regionCapMode
    return (g_regionCapMode > 0)
}

; WGC is used on Windows 11 (build 22000+) only. Windows 10 can capture a window from 1903 on, but it
; cannot turn off the yellow capture border, and instances hung during boot with WGC on Windows 10.
RegionCap_WgcSupportedOS() {
    ver := StrSplit(A_OSVersion, ".")
    if (ver[1] > 10)
        return true
    return (ver[1] = 10 && ver[3] >= 22000)
}

; Loads RegionCap.dll once. "" when it is missing or can't be loaded.
RegionCap_LoadDll() {
    static path := "", tried := false
    if (tried)
        return path
    tried := true
    candidate := A_ScriptDir . "\Include\RegionCap.dll"
    if (!FileExist(candidate))
        candidate := A_ScriptDir . "\Scripts\Include\RegionCap.dll"
    if (FileExist(candidate) && DllCall("LoadLibrary", "Str", candidate, "Ptr"))
        path := candidate
    return path
}

; RegionCap.dll copies one client rectangle from MuMu's own surface.
; Returns "" while fast capture is off or the DLL can't be loaded; callers then use the full-window fallback.
RegionCap_DllPath() {
    if (!FastScreenCaptureEnabled())
        return ""
    return RegionCap_LoadDll()
}

; Finds out which RegionCap.dll method gives a real picture of the MuMu window on this machine and turns
; fast capture on with it (WGC preferred). On some setups a method reports success but returns MuMu's blank
; placeholder (plain white, see regioncap.png) or black, so each method copies random rectangles of the
; client area and the result is compared with a PrintWindow capture of the same rectangle.
; Returns the chosen g_regionCapMode (0 = none works, full-window capture is used).
RegionCap_SelfTest(hwnd) {
    global g_regionCapMode
    g_regionCapMode := 0
    infoFn := IsFunc("LogInfo") ? "LogInfo" : ""
    warnFn := IsFunc("LogWarn") ? "LogWarn" : ""
    dll := RegionCap_LoadDll()
    if (!dll) {
        if (warnFn)
            %warnFn%("Fast screen capture test: RegionCap.dll missing or not loadable; using full window capture")
        return 0
    }
    if (!hwnd) {
        if (warnFn)
            %warnFn%("Fast screen capture test: MuMu window not found; using full window capture")
        return 0
    }

    ; Old DLL builds have no HC_SetMode: the two methods can't be told apart, so test the DLL's own order.
    hasSetMode := false
    try hasSetMode := (DllCall(dll . "\HC_SetMode", "int", 0, "int") = 1 && !ErrorLevel)
    if (!hasSetMode) {
        if (warnFn)
            %warnFn%("Fast screen capture test: RegionCap.dll has no HC_SetMode; testing the default method order only")
        methods := [{mode: 3, name: "default order"}]
    } else {
        methods := []
        if (RegionCap_WgcSupportedOS())
            methods.Push({mode: 1, name: "WGC"})
        else if (infoFn)
            %infoFn%("Fast screen capture test: WGC skipped, needs Windows 11 (build 22000+) (OS=" . A_OSVersion . ")")
        methods.Push({mode: 2, name: "DwmGetDxSharedSurface"})
    }

    for idx, m in methods {
        if (hasSetMode)
            DllCall(dll . "\HC_SetMode", "int", m.mode, "int")
        result := RegionCap_TestMethod(dll, hwnd)
        if (infoFn)
            %infoFn%("Fast screen capture test: " . m.name . " -> " . result.text)
        if (result.ok) {
            g_regionCapMode := m.mode
            if (infoFn)
                %infoFn%("Fast screen capture enabled with " . m.name . " (OS=" . A_OSVersion . ")")
            return g_regionCapMode
        }
    }
    if (hasSetMode)
        DllCall(dll . "\HC_SetMode", "int", 2, "int") ; stop a WGC session the test may have left running
    if (warnFn)
        %warnFn%("Fast screen capture: no method returned a real picture (OS=" . A_OSVersion . "); using full window capture")
    return 0
}

; Up to 5 random rectangles; for each, a PrintWindow reference first (skipped when the reference itself is
; plain, e.g. a black loading screen), then the method's copy, which passes when it is not plain and at least
; half of its sampled pixels match the reference. A method passes when 2 rectangles in a row pass and fails
; on the first rectangle it gets wrong.
RegionCap_TestMethod(dll, hwnd) {
    VarSetCapacity(rc, 16, 0)
    DllCall("GetClientRect", "ptr", hwnd, "ptr", &rc)
    clientW := NumGet(rc, 8, "int"), clientH := NumGet(rc, 12, "int")
    if (clientW < 40 || clientH < 40)
        return {ok: false, text: "client area too small (" . clientW . "x" . clientH . ")"}

    passes := 0, tested := 0, text := ""
    Loop, 5 {
        w := clientW // 2, h := clientH // 3
        Random, x, 0, clientW - w
        Random, y, 0, clientH - h
        rect := x . "," . y . " " . w . "x" . h

        if (!RegionCap_PrintWindowRect(hwnd, x, y, w, h, ref)) {
            text := "PrintWindow reference failed"
            continue
        }
        if (RegionCap_IsPlain(ref, w, h)) {
            text := "reference at " . rect . " is plain, trying another rectangle"
            Sleep, 300
            continue
        }

        VarSetCapacity(buf, w * h * 4, 0)
        copied := false
        Loop, 3 { ; WGC needs a moment for the first frame after its session starts
            if (DllCall(dll . "\HC_Copy", "ptr", hwnd, "int", x, "int", y, "int", w, "int", h, "ptr", &buf, "int", w * 4, "int")) {
                copied := true
                break
            }
            Sleep, 200
        }
        tested++
        if (!copied)
            return {ok: false, text: "HC_Copy failed at " . rect . " (HC_Last=" . DllCall(dll . "\HC_Last", "int") . ")"}
        if (RegionCap_IsPlain(buf, w, h))
            return {ok: false, text: "blank picture at " . rect . " (color 0x" . Format("{:06X}", NumGet(buf, 0, "uint") & 0xFFFFFF) . ")"}
        match := RegionCap_MatchRatio(buf, ref, w, h)
        if (match < 0.5)
            return {ok: false, text: "picture at " . rect . " differs from PrintWindow (" . Round(match * 100) . "% match)"}
        passes++
        text := "ok, " . passes . " rectangle(s), last " . rect . " " . Round(match * 100) . "% match"
        if (passes >= 2)
            return {ok: true, text: text}
    }
    if (passes > 0)
        return {ok: true, text: text}
    return {ok: false, text: tested ? text : "inconclusive: " . text}
}

; PrintWindow of the client area, rectangle [x,y,w,h] copied into ByRef out as 32bpp top-down rows.
RegionCap_PrintWindowRect(hwnd, x, y, w, h, ByRef out) {
    VarSetCapacity(rc, 16, 0)
    DllCall("GetClientRect", "ptr", hwnd, "ptr", &rc)
    cw := NumGet(rc, 8, "int"), ch := NumGet(rc, 12, "int")
    if (x + w > cw || y + h > ch)
        return false
    hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
    VarSetCapacity(bi, 40, 0)
    NumPut(40, bi, 0, "uint"), NumPut(cw, bi, 4, "uint"), NumPut(-ch, bi, 8, "int")
    NumPut(1, bi, 12, "ushort"), NumPut(32, bi, 14, "ushort")
    hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", &bi, "uint", 0, "ptr*", bits:=0, "ptr", 0, "uint", 0, "ptr")
    obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
    ok := DllCall("PrintWindow", "ptr", hwnd, "ptr", hdc, "uint", 0x3) ; PW_CLIENTONLY | PW_RENDERFULLCONTENT
    if (ok) {
        VarSetCapacity(out, w * h * 4, 0)
        Loop, % h
            DllCall("RtlMoveMemory", "ptr", &out + (A_Index - 1) * w * 4, "ptr", bits + ((y + A_Index - 1) * cw + x) * 4, "uptr", w * 4)
    }
    DllCall("SelectObject", "ptr", hdc, "ptr", obm)
    DllCall("DeleteObject", "ptr", hbm)
    DllCall("DeleteDC", "ptr", hdc)
    return ok
}

; True when (almost) every sampled pixel has the same color: MuMu's blank placeholder, a black frame,
; or a reference rectangle without anything to compare.
RegionCap_IsPlain(ByRef buf, w, h) {
    first := NumGet(buf, 0, "uint") & 0xFFFFFF
    total := 0, diff := 0
    stepX := w // 24 ? w // 24 : 1, stepY := h // 24 ? h // 24 : 1
    y := 0
    while (y < h) {
        x := 0
        while (x < w) {
            total++
            if (RegionCap_ColorDist(NumGet(buf, (y * w + x) * 4, "uint"), first) > 30)
                diff++
            x += stepX
        }
        y += stepY
    }
    return (diff < total * 0.02)
}

; Share of sampled pixels whose color is close in both captures (alpha ignored).
RegionCap_MatchRatio(ByRef a, ByRef b, w, h) {
    total := 0, same := 0
    stepX := w // 24 ? w // 24 : 1, stepY := h // 24 ? h // 24 : 1
    y := 0
    while (y < h) {
        x := 0
        while (x < w) {
            off := (y * w + x) * 4
            total++
            if (RegionCap_ColorDist(NumGet(a, off, "uint"), NumGet(b, off, "uint")) <= 40)
                same++
            x += stepX
        }
        y += stepY
    }
    return total ? same / total : 0
}

RegionCap_ColorDist(c1, c2) {
    return Abs((c1 & 0xFF) - (c2 & 0xFF)) + Abs(((c1 >> 8) & 0xFF) - ((c2 >> 8) & 0xFF)) + Abs(((c1 >> 16) & 0xFF) - ((c2 >> 16) & 0xFF))
}

; Owned GDI+ bitmap of client pixels [x1,y1]..[x2,y2] inclusive. 0 on failure.
CaptureClientBitmap(hwnd, x1, y1, x2, y2) {
    static hdc := 0, hbm := 0, obm := 0, bits := 0, cw := 0, ch := 0
    dll := RegionCap_DllPath()
    if (!dll || !hwnd)
        return 0
    VarSetCapacity(rc, 16, 0)
    DllCall("GetClientRect", "ptr", hwnd, "ptr", &rc)
    clientW := NumGet(rc, 8, "int"), clientH := NumGet(rc, 12, "int")
    if (x1 < 0)
        x1 := 0
    if (y1 < 0)
        y1 := 0
    if (x2 > clientW - 1)
        x2 := clientW - 1
    if (y2 > clientH - 1)
        y2 := clientH - 1
    w := x2 - x1 + 1, h := y2 - y1 + 1
    if (w < 2 || h < 2)
        return 0
    if (w != cw || h != ch) {
        if (hdc) {
            DllCall("SelectObject", "ptr", hdc, "ptr", obm)
            DllCall("DeleteObject", "ptr", hbm)
            DllCall("DeleteDC", "ptr", hdc)
        }
        hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
        VarSetCapacity(bi, 40, 0)
        NumPut(40, bi, 0, "uint"), NumPut(w, bi, 4, "uint"), NumPut(-h, bi, 8, "int")
        NumPut(1, bi, 12, "ushort"), NumPut(32, bi, 14, "ushort"), NumPut(0, bi, 16, "uint")
        hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", &bi, "uint", 0, "ptr*", bits:=0, "ptr", 0, "uint", 0, "ptr")
        obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")
        cw := w, ch := h
    }
    if (!DllCall(dll . "\HC_Copy", "ptr", hwnd, "int", x1, "int", y1, "int", w, "int", h, "ptr", bits, "int", w * 4, "int"))
        return 0
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "ptr", hbm, "ptr", 0, "ptr*", pBitmap:=0)
    return pBitmap
}

; Same result as Gdip_ImageSearch on a full-window capture, reading only the rect.
; pNeedle is a GetNeedle() object or a raw bitmap pointer. yBias defaults to MuMuBias().
; instances 0 finds every match. Returned points are in full-window coordinates.
ImageSearchClient(pNeedle, x1, y1, x2, y2, variation, ByRef outPos, yBias := "", instances := 1, hwnd := "") {
    global session
    if (yBias = "")
        yBias := MuMuBias()
    y1 += yBias
    y2 += yBias
    needleBmp := IsObject(pNeedle) ? pNeedle.needle : pNeedle
    if (hwnd = "")
        hwnd := getMuMuHwnd(session.get("winTitle"))
    VarSetCapacity(rc, 16, 0)
    DllCall("GetClientRect", "ptr", hwnd, "ptr", &rc)
    clientW := NumGet(rc, 8, "int"), clientH := NumGet(rc, 12, "int")
    if (x1 < 0)
        x1 := 0
    if (y1 < 0)
        y1 := 0
    if (x2 > clientW - 1)
        x2 := clientW - 1
    if (y2 > clientH - 1)
        y2 := clientH - 1
    pBitmap := CaptureClientBitmap(hwnd, x1, y1, x2, y2)
    if (pBitmap) {
        ; Dynamic call: scripts that include Utils without Gdip_Imagesearch.ahk must still load.
        searchFn := "Gdip_ImageSearch"
        vRet := %searchFn%(pBitmap, needleBmp, outPos, 0, 0, x2 - x1, y2 - y1, variation, "", 1, instances)
        disposeFn := "Gdip_DisposeImage"
        %disposeFn%(pBitmap)
        ImageSearchClient_Shift(outPos, x1, y1)
        return vRet
    }
    static warned := false
    ; With fast capture off, RegionCap_SelfTest already logged why; the warning is only for a failing DLL.
    if (!warned && FastScreenCaptureEnabled()) {
        warned := true
        if (IsFunc("LogWarn")) {
            logFn := "LogWarn"
            %logFn%("Region capture unavailable; falling back to a full window capture")
        }
    }
    ; Shared full-window frame (owned by the cache, do not dispose here). One capture now serves the
    ; needle, the error popups and the extra checks of a pass instead of one capture per search.
    pBitmap := ImageFrameCache_Get(hwnd)
    if (!pBitmap)
        return 0
    searchFn := "Gdip_ImageSearch"
    vRet := %searchFn%(pBitmap, needleBmp, outPos, x1, y1, x2, y2, variation, "", 1, instances)
    return vRet
}

; Full-window frame cache for the ImageSearchClient fallback (RegionCap.dll missing or failing).
; A frame is reused for up to maxAgeMs and dropped on every input (ImageFrameCache_Invalidate is called
; by adbClick, adbInputEvent, adbSwipe, adbInput and adbGesture), so a search after a click never sees
; the screen from before it. Polling loops (100+ ms apart) still get a fresh frame each pass.
ImageFrameCache_Get(hwnd) {
    return ImageFrameCache_Op("get", hwnd)
}

ImageFrameCache_Invalidate() {
    ImageFrameCache_Op("invalidate")
}

ImageFrameCache_Op(op, hwnd := 0) {
    static frame := 0, frameHwnd := 0, frameTick := 0, maxAgeMs := 50
    disposeFn := "Gdip_DisposeImage"

    if (op = "invalidate") {
        if (frame)
            %disposeFn%(frame)
        frame := 0
        return 0
    }

    if (frame && frameHwnd = hwnd && (A_TickCount - frameTick) < maxAgeMs)
        return frame

    if (frame)
        %disposeFn%(frame)
    frame := from_window(hwnd)
    frameHwnd := hwnd
    frameTick := A_TickCount
    return frame
}

ImageSearchClient_Shift(ByRef outPos, x1, y1) {
    if (outPos = "")
        return
    rebuilt := ""
    Loop, Parse, outPos, `n, `r
    {
        if (!RegExMatch(A_LoopField, "(\d+)\s*,\s*(\d+)", m))
            continue
        line := (x1 + m1) . "," . (y1 + m2)
        if (rebuilt != "")
            rebuilt .= "`n"
        rebuilt .= line
    }
    outPos := rebuilt
}

CaptureClientArea(hwnd, x, y, w, h) {
    if (w < 2 || h < 2)
        return 0
    return CaptureClientBitmap(hwnd, x, y, x + w - 1, y + h - 1)
}

from_window(ByRef image) {
    prof := Prof_Scope(A_ThisFunc)
    ; Thanks tic - https://www.autohotkey.com/boards/viewtopic.php?t=6517

    ; Get the handle to the window.
    image := (hwnd := WinExist(image)) ? hwnd : image

    ; Restore the window if minimized! Must be visible for capture.
    if DllCall("IsIconic", "ptr", image)
        DllCall("ShowWindow", "ptr", image, "int", 4)

    ; Get the width and height of the client window.
    VarSetCapacity(Rect, 16) ; sizeof(RECT) = 16
    DllCall("GetClientRect", "ptr", image, "ptr", &Rect)
        , width  := NumGet(Rect, 8, "int")
        , height := NumGet(Rect, 12, "int")

    pFast := CaptureClientBitmap(image, 0, 0, width - 1, height - 1)
    if (pFast)
        return pFast

    ; struct BITMAPINFOHEADER - https://docs.microsoft.com/en-us/windows/win32/api/wingdi/ns-wingdi-bitmapinfoheader
    hdc := DllCall("CreateCompatibleDC", "ptr", 0, "ptr")
    VarSetCapacity(bi, 40, 0)                ; sizeof(bi) = 40
        , NumPut(       40, bi,  0,   "uint") ; Size
        , NumPut(    width, bi,  4,   "uint") ; Width
        , NumPut(  -height, bi,  8,    "int") ; Height - Negative so (0, 0) is top-left.
        , NumPut(        1, bi, 12, "ushort") ; Planes
        , NumPut(       32, bi, 14, "ushort") ; BitCount / BitsPerPixel
        , NumPut(        0, bi, 16,   "uint") ; Compression = BI_RGB
        , NumPut(        3, bi, 20,   "uint") ; Quality setting (3 = low quality, no anti-aliasing)
    hbm := DllCall("CreateDIBSection", "ptr", hdc, "ptr", &bi, "uint", 0, "ptr*", pBits:=0, "ptr", 0, "uint", 0, "ptr")
    obm := DllCall("SelectObject", "ptr", hdc, "ptr", hbm, "ptr")

    ; Print the window onto the hBitmap using an undocumented flag. https://stackoverflow.com/a/40042587
    DllCall("PrintWindow", "ptr", image, "ptr", hdc, "uint", 0x3) ; PW_CLIENTONLY | PW_RENDERFULLCONTENT
    ; Additional info on how this is implemented: https://www.reddit.com/r/windows/comments/8ffr56/altprintscreen/

    ; Convert the hBitmap to a Bitmap using a built in function as there is no transparency.
    DllCall("gdiplus\GdipCreateBitmapFromHBITMAP", "ptr", hbm, "ptr", 0, "ptr*", pBitmap:=0)

    ; Cleanup the hBitmap and device contexts.
    DllCall("SelectObject", "ptr", hdc, "ptr", obm)
    DllCall("DeleteObject", "ptr", hbm)
    DllCall("DeleteDC",     "ptr", hdc)

    return pBitmap
}

isSevtFileExist(){
    TargetPath := getScriptBaseFolder() . "\SpecialEvents\Events"

    FileCount := 0
    Loop, Files, %TargetPath%\*.sevt, F
    {
        FileCount++
    }

    return FileCount > 0
}

PromptClaimSpecialMissionsSevtMismatch(){
    global botConfig

    settingChanged := false

    if (isSevtFileExist() && !botConfig.get("claimSpecialMissions")) {
        MsgBox, 4, Setting Recommendation, A .sevt file was found, but the 'Claim Special Mission' setting is currently disabled.`n`nWould you like to enable and apply this setting now?
        IfMsgBox, Yes
        {
            botConfig.set("claimSpecialMissions", 1, "ToolsAndSystem")
            settingChanged := true
        }
    } else if (!isSevtFileExist() && botConfig.get("claimSpecialMissions")) {
        MsgBox, 48, Notice, The 'Claim Special Mission' option is enabled, but the required .sevt file is missing, so the event cannot be recognized.`n`nThis setting will be automatically disabled.
        botConfig.set("claimSpecialMissions", 0, "ToolsAndSystem")
        settingChanged := true
    }

    return settingChanged
}

getKeyList(obj, type := "LIST"){
    keyList := []
    if(type = "STRING")
        keyList := ""

    For k, v in obj {
        if(type = "LIST")
            keyList.Push(k)
        else if(type = "STRING")
            keyList .= k . ", "
    }

    return keyList
}

IsNumeric(var) {
    if var is number
        return true
    return false
}

HttpGet(url) {
    http := ComObjCreate("WinHttp.WinHttpRequest.5.1")
    http.Open("GET", url, false)
    http.Send()
    return http.ResponseText
}

ExtractJSONValue(json, key1, key2:="", ext:="") {
    ; Extract JSON string value using regex (handles commas and braces within values)
    needle := """" . key1 . """\s*:\s*""((?:[^""\\]|\\.)*)"""
    if (RegExMatch(json, needle, match))
        return match1
    ; Fallback for non-string values (numbers, booleans)
    needle := """" . key1 . """\s*:\s*([^,}\s]+)"
    if (RegExMatch(json, needle, match))
        return Trim(match1)
    return ""
}

KillAllScripts() {
    Process, Exist, Monitor.ahk
    if (ErrorLevel)
        Process, Close, %ErrorLevel%

    Loop, 50 {
        scriptName := A_Index . ".ahk"
        Process, Exist, %scriptName%
        if (ErrorLevel)
            Process, Close, %ErrorLevel%

        if (A_Index = 1) {
            Process, Exist, Main.ahk
            if (ErrorLevel)
                Process, Close, %ErrorLevel%

        } else {
            mainScript := "Main" . A_Index . ".ahk"
            Process, Exist, %mainScript%
            if (ErrorLevel)
                Process, Close, %ErrorLevel%
        }
    }

    Gui, PackStatusGUI:Destroy

    Return
}

VersionCompare(v1, v2) {
    v1 := RegExReplace(Trim(v1), "i)^v")
    v2 := RegExReplace(Trim(v2), "i)^v")
    v1 := StrSplit(v1, "+")[1]
    v2 := StrSplit(v2, "+")[1]

    dash1 := InStr(v1, "-")
    dash2 := InStr(v2, "-")
    pre1 := (dash1 ? SubStr(v1, dash1 + 1) : "")
    pre2 := (dash2 ? SubStr(v2, dash2 + 1) : "")
    core1 := (dash1 ? SubStr(v1, 1, dash1 - 1) : v1)
    core2 := (dash2 ? SubStr(v2, 1, dash2 - 1) : v2)

    v1Parts := StrSplit(core1, ".")
    v2Parts := StrSplit(core2, ".")

    Loop, % Max(v1Parts.MaxIndex(), v2Parts.MaxIndex()) {
        p1 := v1Parts[A_Index]
        p2 := v2Parts[A_Index]
        num1 := (p1 = "" ? 0 : p1 + 0)
        num2 := (p2 = "" ? 0 : p2 + 0)
        if (num1 > num2)
            return 1
        if (num1 < num2)
            return -1
    }

    if (pre1 = "" && pre2 != "")
        return 1
    if (pre1 != "" && pre2 = "")
        return -1
    if (pre1 = pre2)
        return 0

    pre1Parts := StrSplit(pre1, ".")
    pre2Parts := StrSplit(pre2, ".")
    Loop, % Max(pre1Parts.MaxIndex(), pre2Parts.MaxIndex()) {
        id1 := pre1Parts[A_Index]
        id2 := pre2Parts[A_Index]
        if (id1 = "")
            return -1
        if (id2 = "")
            return 1
        numeric1 := RegExMatch(id1, "^\d+$")
        numeric2 := RegExMatch(id2, "^\d+$")
        if (numeric1 && numeric2) {
            if ((id1 + 0) > (id2 + 0))
                return 1
            if ((id1 + 0) < (id2 + 0))
                return -1
        } else if (numeric1 != numeric2) {
            return (numeric1 ? -1 : 1)
        } else if (id1 != id2) {
            return (id1 > id2 ? 1 : -1)
        }
    }

    return 0
}

ShowCustomToolTip(text, x, y) {
    ToolTip, % text, % x, % y
}

HideCustomToolTip() {
    ToolTip
}

generateStatusText(){
    global session

    viewStr := "Total time: "
    viewStr .= session.get("hhours") . "h "
    viewStr .= session.get("mminutes") . "m "
    viewStr .= session.get("sseconds") . "s | "
    viewStr .= "Avg: " . session.get("aminutes") . "m "
    viewStr .= session.get("aseconds") . "s`n"
    viewStr .= "Runs: " . session.get("rerolls") . " | "
    viewStr .= "Packs: " . session.get("accountOpenPacks") . " | "
    viewStr .= "VRAM(" . session.get("VRAMUsage").Mode . "): " . session.get("VRAMUsage").Usage . " GB"

    return viewStr
}

findAdbPath(targetDir, preferAndroid15 := false) {
    return MuMuFindAdbPath(targetDir, preferAndroid15)
}
