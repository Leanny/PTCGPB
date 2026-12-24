#Requires AutoHotkey v1.1
#SingleInstance off
;SetKeyDelay, -1, -1
SetMouseDelay, -1
SetDefaultMouseSpeed, 0
;SetWinDelay, -1
;SetControlDelay, -1
SetBatchLines, -1
SetTitleMatchMode, 3

#Include %A_ScriptDir%\..\Scripts\Include\MumuHelper.ahk
#Include %A_ScriptDir%\..\Scripts\Include\UiTheme.ahk

global adbShell, adbPath, adbPorts, adbHost, winTitle, folderPath, selectedFilePath, mumuFolder, headless, injectInProgress, injectMutex

; Dashboard runs own a settings snapshot until the friend worker has finished.
global injectIniPath := A_ScriptDir . "\InjectAccount.ini"
for argIndex, argValue in A_Args {
    if (argValue = "/run-config" && A_Args.HasKey(argIndex + 1)) {
        injectIniPath := A_Args[argIndex + 1]
        OnExit("CleanupInjectRun")
        break
    }
}

IniRead, winTitle, %injectIniPath%, UserSettings, winTitle, 1
IniRead, fileName, %injectIniPath%, UserSettings, fileName, name
IniRead, selectedFilePath, %injectIniPath%, UserSettings, selectedFilePath, ""
IniRead, sendFriendRequestAfterInject, %injectIniPath%, UserSettings, sendFriendRequestAfterInject, 0
IniRead, favoriteFriendIDsIni, %injectIniPath%, UserSettings, favoriteFriendIDs,
if (favoriteFriendIDsIni = "ERROR")
    favoriteFriendIDsIni := ""
IniRead, favoriteFriendLabelsIni, %injectIniPath%, UserSettings, favoriteFriendLabels,
if (favoriteFriendLabelsIni = "ERROR")
    favoriteFriendLabelsIni := ""
IniRead, injectSelectedFriendIDsIni, %injectIniPath%, UserSettings, injectSelectedFriendIDs,
if (injectSelectedFriendIDsIni = "ERROR")
    injectSelectedFriendIDsIni := ""
IniRead, injectExtraFriendIDsIni, %injectIniPath%, UserSettings, injectExtraFriendIDs,
if (injectExtraFriendIDsIni = "ERROR")
    injectExtraFriendIDsIni := ""
if (favoriteFriendIDsIni = "" && injectExtraFriendIDsIni != "") {
    favoriteFriendIDsIni := injectExtraFriendIDsIni
    if (injectSelectedFriendIDsIni = "")
        injectSelectedFriendIDsIni := injectExtraFriendIDsIni
}

settingsIniFriend := A_ScriptDir . "\..\Settings.ini"
IniRead, folderPath, %settingsIniFriend%, ToolsAndSystem, folderPath, C:\Program Files\Netease

favPick1 := 0
favPick2 := 0
favPick3 := 0
favPick4 := 0
favPick5 := 0
favPick6 := 0
favPick7 := 0
favPick8 := 0
favPick9 := 0
favPick10 := 0
favId1 := ""
favId2 := ""
favId3 := ""
favId4 := ""
favId5 := ""
favId6 := ""
favId7 := ""
favId8 := ""
favId9 := ""
favId10 := ""
favLabel1 := ""
favLabel2 := ""
favLabel3 := ""
favLabel4 := ""
favLabel5 := ""
favLabel6 := ""
favLabel7 := ""
favLabel8 := ""
favLabel9 := ""
favLabel10 := ""
LoadInjectFavoriteGuiState(favoriteFriendIDsIni, favoriteFriendLabelsIni, injectSelectedFriendIDsIni)

; --- Headless mode (called from the Card Dashboard HTML server) ---------
headless := false
Loop, %0%
{
    arg := %A_Index%
    if (arg = "/headless" || arg = "--headless" || arg = "-headless")
    {
        headless := true
        break
    }
}

if (headless)
{
    Gosub, RunInjectFlow
    ExitApp
}
; -------------------------------------------------------------------------

; Set a custom font and size for better appearance
Gui, Destroy
Gui, Font, s10, Segoe UI
Gui, Color, 0B0C0E, 15171B
Gui, Font, cDCDCDC  ; Light text color

; Add a title with warning styling
Gui, Add, Text, x10 y10 w450 cWhite, This tool is to INJECT (login to) the selected account.
Gui, Add, Text, x10 y+5 w450 cRed, It will LOG OUT OF any current account in that instance.
Gui, Add, Text, x10 y+5 w450 cWhite, Ensure you have the login info of the current account (either a .xml file, nintendo account link, etc.) or you will LOSE it.

; Create a horizontal line for visual separation
Gui, Add, Progress, x10 y+15 w450 h1 Background22262E c22262E, 100

; Instance section
instanceList := GetInstanceList(folderPath)
selectedIndex := 1
if (instanceList != "") {
    StringSplit, arr, instanceList, |
    Loop, %arr0%
    {
        if (arr%A_Index% = winTitle) {
            selectedIndex := A_Index
            break
        }
    }
}
Gui, Add, Text, x10 y+15 w450, Instance Name:
Gui, Add, DropDownList, x10 y+5 vwinTitle w340 Choose%selectedIndex% Background15171B cWhite, %instanceList%
Gui, Add, Button, x+10 yp w100 gRefreshInstances, Refresh

; File section
Gui, Add, Text, x10 y+15 w450 cDCDCDC, File Name (without spaces and without .xml):
Gui, Add, Edit, x10 y+5 vfileName w340 cE8E8E8 Background15171B, %fileName%
Gui, Add, Button, x+10 yp w100 gBrowseFile, Browse

; Folder section
Gui, Add, Text, x10 y+15 w450 cDCDCDC, MuMu Folder same as main script (C:\Program Files\Netease)
Gui, Add, Edit, x10 y+5 vfolderPath w450 cE8E8E8 Background15171B, %folderPath%

; Friend request options — 2 columns aligned to MuMu folder field (x10 + w450)
friendCheckText := "Send friend request(s) after inject"
sendFriendCheckOpt := sendFriendRequestAfterInject ? "Checked" : ""
Gui, Add, Checkbox, x10 y+12 vsendFriendRequestAfterInject %sendFriendCheckOpt% cDCDCDC, %friendCheckText%
Gui, Add, Text, x10 y+8 w450 cGray, Friends (saved). Check to send on this inject (max 10):
favGridX := 10
favGridW := 450
favGridRight := favGridX + favGridW
favColGap := 16
favColW := (favGridW - favColGap) // 2
favC1EndX := favGridX + favColW
favEditH := 22
favChkH := 16
favChkW := 16
favChkYOffset := (favEditH - favChkH) // 2
favNameOff := 20
favNameW := 67
favFieldGap := 4
favC1ChkX := favGridX
favC1NameX := favGridX + favNameOff
favC1IdX := favC1NameX + favNameW + favFieldGap
favC1IdW := favC1EndX - favC1IdX
favC2ChkX := favC1EndX + favColGap
favC2NameX := favC2ChkX + favNameOff
favC2IdX := favC2NameX + favNameW + favFieldGap
favC2IdW := favGridRight - favC2IdX
Gui, Font, s8 cGray
Gui, Add, Text, x%favC1NameX% y+4 w%favNameW% Center, Name
Gui, Add, Text, x%favC1IdX% yp w%favC1IdW% Center, Friend ID
Gui, Add, Text, x%favC2NameX% yp w%favNameW% Center, Name
Gui, Add, Text, x%favC2IdX% yp w%favC2IdW% Center, Friend ID
Gui, Font, s10 cDCDCDC
Loop, 5 {
    leftIdx := A_Index
    rightIdx := A_Index + 5
    labelVarL := "favLabel" . leftIdx
    idVarL := "favId" . leftIdx
    labelVarR := "favLabel" . rightIdx
    idVarR := "favId" . rightIdx
    pickVarL := "favPick" . leftIdx
    pickVarR := "favPick" . rightIdx
    pickOptL := %pickVarL% ? "Checked" : ""
    pickOptR := %pickVarR% ? "Checked" : ""
    ctrlLabelL := "FavLabel" . leftIdx
    ctrlIdL := "FavId" . leftIdx
    ctrlPickL := "FavPick" . leftIdx
    ctrlLabelR := "FavLabel" . rightIdx
    ctrlIdR := "FavId" . rightIdx
    ctrlPickR := "FavPick" . rightIdx
    labelValL := %labelVarL%
    idValL := %idVarL%
    labelValR := %labelVarR%
    idValR := %idVarR%
    Gui, Add, Edit, x%favC1NameX% y+4 w%favNameW% h%favEditH% v%ctrlLabelL% cE8E8E8 Background15171B, %labelValL%
    Gui, Add, Checkbox, x%favC1ChkX% yp+%favChkYOffset% w%favChkW% h%favChkH% v%ctrlPickL% %pickOptL% cDCDCDC
    Gui, Add, Edit, x%favC1IdX% yp-%favChkYOffset% w%favC1IdW% h%favEditH% v%ctrlIdL% Number Limit16 cE8E8E8 Background15171B, %idValL%
    Gui, Add, Edit, x%favC2NameX% yp w%favNameW% h%favEditH% v%ctrlLabelR% cE8E8E8 Background15171B, %labelValR%
    Gui, Add, Checkbox, x%favC2ChkX% yp+%favChkYOffset% w%favChkW% h%favChkH% v%ctrlPickR% %pickOptR% cDCDCDC
    Gui, Add, Edit, x%favC2IdX% yp-%favChkYOffset% w%favC2IdW% h%favEditH% v%ctrlIdR% Number Limit16 cE8E8E8 Background15171B, %idValR%
}

Gui, Add, Progress, x10 y+8 w450 h1 Background22262E c22262E, 100

Gui, Add, Text, x10 y+6 w450 vInjectStatusText c8FD18A, Ready.
Gui, Add, Progress, x10 y+4 w450 h8 vInjectProgress c4AAE3A Background15171B, 0
Gui, Add, Button, x130 y+8 w100 h40 vSubmitBtn gSaveSettings Default, Submit
Gui, Add, Button, x+10 yp w100 h40 vRunInstanceBtn gRunInstance, Run Instance

Ui_ApplyDarkTheme("1")
Ui_SetButtonAccent("1", "RunInstanceBtn", 0x12485B, 0x185C74, 0x0D3645, 0x2C7D9B, 0x429BB8)
Gui, Show, w470 AutoSize, Account Injection Tool ;'
ApplyInjectFriendEditPlaceholders()
Return

SetEditCueBanner(hwnd, bannerText) {
    static EM_SETCUEBANNER := 0x1501
    if (!hwnd)
        return
    DllCall("SendMessageW", "Ptr", hwnd, "UInt", EM_SETCUEBANNER, "Ptr", 1, "WStr", bannerText)
}

RegisterInjectFriendPlaceholder(ctrlName, placeholderText, currentValue) {
    if (Trim(currentValue) != "")
        return
    GuiControlGet, hwnd, Hwnd, %ctrlName%
    SetEditCueBanner(hwnd, placeholderText)
}

NormalizeInjectFriendEditValue(val, placeholder) {
    val := Trim(val)
    if (val = "" || val = placeholder)
        return ""
    return val
}

ApplyInjectFriendEditPlaceholders() {
    Loop, 10 {
        ctrlLabel := "FavLabel" . A_Index
        ctrlId := "FavId" . A_Index
        GuiControlGet, labelVal, , %ctrlLabel%
        GuiControlGet, idVal, , %ctrlId%
        RegisterInjectFriendPlaceholder(ctrlLabel, "Name", labelVal)
        RegisterInjectFriendPlaceholder(ctrlId, "16-digit Friend ID", idVal)
    }
}

OnGuiClose:
    ExitApp

GuiClose:
    ExitApp

BrowseFile:
    FileSelectFile, selectedFile, 3, , Select XML File, XML Files (*.xml)
    if (selectedFile != "")
    {
        SplitPath, selectedFile, fileNameNoExt, , , fileNameNoExtNoPath
        GuiControl,, fileName, %fileNameNoExtNoPath%
        selectedFilePath := selectedFile
    }
return

SaveSettings:
    if (injectInProgress)
        return
    Gui, Submit, NoHide
    if (!ValidateInjectFavoriteFriends())
        return
    if (sendFriendRequestAfterInject) {
        resolvedN := FriendRequestResolvedCount(InjectSelectedFriendIdsToCsv())
        if (resolvedN < 1) {
            MsgBox, 48, Friends, Send friend requests is enabled but no friends are checked.`n`nCheck at least one friend to send.
            return
        }
        if (resolvedN > 10) {
            MsgBox, 48, Friends, Maximum 10 friends per inject.`n`nYou have: %resolvedN%.
            return
        }
    }
    injectInProgress := 1
    SetInjectUiBusy(true)
    UpdateInjectUi("Saving settings...", 5)
    SaveInjectFriendIniSettings()
    ; fall through into RunInjectFlow

RunInjectFlow:
    ; Both dashboard and interactive launches must hold this through friend requests.
    instanceHwnd := WinExist(winTitle)
    if (instanceHwnd) {
        injectMutex := DllCall("CreateMutexW", "Ptr", 0, "Int", 0, "WStr", "Local\PTCGPB-Inject-" . instanceHwnd, "Ptr")
        if (!injectMutex || A_LastError = 183) {
            MsgBox, 48, Inject Account, An inject or friend-request flow is already running in instance %winTitle%.
            SetInjectUiBusy(false)
            injectInProgress := 0
            return
        }
    }
    UpdateInjectUi("Resolving MuMu folder...", 10)
    mumuFolder := MuMuResolveFolder(folderPath)

    UpdateInjectUi("Locating ADB and instance port...", 18)
    adbPath := MuMuFindAdbPath(mumuFolder)
    findAdbPorts(mumuFolder)

    if(!WinExist(winTitle)) {
        Msgbox, 16, , Can't find instance: %winTitle%. Make sure that instance is running.'
        UpdateInjectUi("Selected instance is not running.", 0)
        SetInjectUiBusy(false)
        injectInProgress := 0
        return
    }

    ; Use the same instance ordering and grid as the normal run (1.ahk).
    UpdateInjectUi("Positioning emulator window...", 14)
    mumuBias := 0
    if (InStr(FileExist(mumuFolder . "\nx_main"), "D"))
        mumuBias := 0
    else
        mumuBias := -4
    rowHeight := 40 + mumuBias + 492
    IniRead, columns, %settingsIniFriend%, General, Columns, 5
    IniRead, runMain, %settingsIniFriend%, General, runMain, 0
    IniRead, mains, %settingsIniFriend%, General, Mains, 0
    IniRead, rowGap, %settingsIniFriend%, ToolsAndSystem, RowGap, 105
    IniRead, startOffset, %settingsIniFriend%, ToolsAndSystem, StartOffset, 5
    IniRead, selectedMonitor, %settingsIniFriend%, ToolsAndSystem, SelectedMonitorIndex, 1
    selectedMonitor := RegExReplace(selectedMonitor, ":.*$")
    SysGet, Monitor, Monitor, %selectedMonitor%
    instanceIndex := RegExMatch(winTitle, "^\d+$") ? winTitle + 0 : 1
    if (runMain)
        instanceIndex += mains
    columns := Max(1, columns)
    currentRow := Floor((instanceIndex - 1) / columns)
    x := MonitorLeft + startOffset + (Mod((instanceIndex - 1), columns) * (283 - 6))
    y := MonitorTop + currentRow * (rowHeight + rowGap)
    hwnd := WinExist(winTitle . " ahk_class Qt5156QWindowIcon")
    if (hwnd) {
        WinSet, Style, -0xC00000, ahk_id %hwnd%
        WinMove, ahk_id %hwnd%, , %x%, %y%, 283, %rowHeight%
        WinSet, Style, +0xC00000, ahk_id %hwnd%
        WinSet, Redraw, , ahk_id %hwnd%
        SendMessage, 0x0005, 1, 0,, ahk_id %hwnd%
        Sleep, 50
        SendMessage, 0x0005, 0, 0,, ahk_id %hwnd%
        Sleep, 500
        fixY := 532 + mumuBias
        WinMove, ahk_id %hwnd%, , , , 283, %fixY%
    }

    if !FileExist(adbPath) {
        MsgBox, 16, , Double check your folder path! It should be the one that contains the MuMuPlayer 12 folder! `nDefault is just C:\Program Files\Netease
        UpdateInjectUi("Invalid MuMu folder path.", 0)
        SetInjectUiBusy(false)
        injectInProgress := 0
        return
    }

    if(!adbPorts) {
        Msgbox, 16, , Invalid port... Check the common issues section in the readme/github guide.
        UpdateInjectUi("Could not resolve ADB port.", 0)
        SetInjectUiBusy(false)
        injectInProgress := 0
        return
    }

    filePath := selectedFilePath
    if (filePath = "")
        filePath := A_ScriptDir . "\" . fileName . ".xml"

    if(!FileExist(filePath)) {
        Msgbox, 16, , Can't find XML file: %filePath% ;'
        UpdateInjectUi("XML file not found.", 0)
        SetInjectUiBusy(false)
        injectInProgress := 0
        return
    }
    UpdateInjectUi("Connecting to emulator...", 30)
    RunWait, %adbPath% connect %adbHost%:%adbPorts%,, Hide
    if (ErrorLevel != 0) {
        MsgBox, 16, , Failed to connect ADB on port %adbPorts%.
        UpdateInjectUi("Connection failed.", 0)
        SetInjectUiBusy(false)
        injectInProgress := 0
        return
    }
    RunWait, %adbPath% -s %adbHost%:%adbPorts% root,, Hide

    UpdateInjectUi("Injecting account data...", 45)
    if !loadAccount() {
        UpdateInjectUi("Inject failed.", 0)
        SetInjectUiBusy(false)
        injectInProgress := 0
        return
    }
    UpdateInjectUi("Account injected.", 85)

    ; Optional: send a friend request to the account whose code is set in
    ; Settings.ini ([General] FriendID). The worker script reuses the bot's
    ; image-search + ADB primitives (same as 1.ahk) and runs a focused
    ; friend-request flow only.
    if (sendFriendRequestAfterInject) {
        UpdateInjectUi("Sending friend request(s)...", 92)
        resolvedList := BuildResolvedFriendRequestList(InjectSelectedFriendIdsToCsv())
        IniWrite, %resolvedList%, %injectIniPath%, UserSettings, injectFriendRequestIds
        sendFRScript := A_ScriptDir . "\_SendFriendRequest.ahk"
        if (FileExist(sendFRScript)) {
            RunWait, "%A_AhkPath%" "%sendFRScript%" "%winTitle%" "%folderPath%" "%injectIniPath%"
        } else {
            MsgBox, 48, , Cannot find _SendFriendRequest.ahk next to _InjectAccount.ahk.
        }
    }
    UpdateInjectUi("Done.", 100)
    SetInjectUiBusy(false)
    injectInProgress := 0
return

CleanupInjectRun(exitReason, exitCode) {
    global injectIniPath
    FileDelete, %injectIniPath%
}

GetVmDisplayName(folder) {
    configFolder := folder "\configs"
    extraConfigFile := configFolder "\extra_config.json"

    if FileExist(extraConfigFile) {
        FileRead, fileContent, %extraConfigFile%
        RegExMatch(fileContent, """playerName"":\s*""(.*?)""", playerName)
        if (playerName1 != "")
            return playerName1
    }

    SplitPath, folder, folderName
    return folderName
}

findAdbPorts(mumuFolderParam) {
    global adbPorts, adbHost, winTitle
    ; Initialize variables
    adbPorts := 0
    adbHost := "127.0.0.1"
    matchedFolder := ""  ; Create an empty associative array for adbPorts
    mumuFolderPath = %mumuFolderParam%\vms\*
    if !FileExist(mumuFolderPath){
        MsgBox, 16, , Double check your folder path! It should be the one that contains the MuMuPlayer 12 folder! `nDefault is just C:\Program Files\Netease
        return
    }
    ; Loop through all directories in the base folder
    Loop, Files, %mumuFolderPath%, D  ; D flag to include directories only
    {
        folder := A_LoopFileFullPath
        configFolder := folder "\configs"  ; The config folder inside each directory
        displayName := GetVmDisplayName(folder)

        ; Check if config folder exists
        IfExist, %configFolder%
        {
            ; Define paths to vm_config.json and extra_config.json
            vmConfigFile := configFolder "\vm_config.json"
            extraConfigFile := configFolder "\extra_config.json"

            ; Check if vm_config.json exists and read adb host port
            IfExist, %vmConfigFile%
            {
                FileRead, vmConfigContent, %vmConfigFile%
                ; Parse the JSON for adb host port
                RegExMatch(vmConfigContent, """host_port"":\s*""(\d+)""", adbHostPort)
                adbPort := adbHostPort1  ; Capture the adb host port value
            }

            ; Check if extra_config.json exists and read playerName
            IfExist, %extraConfigFile%
            {
                FileRead, extraConfigContent, %extraConfigFile%
                ; Parse the JSON for playerName
                RegExMatch(extraConfigContent, """playerName"":\s*""(.*?)""", playerName)
                if(playerName1 = winTitle || displayName = winTitle) {
                    adbPorts := adbPort
                    matchedFolder := folder
                }
            }
            else if (displayName = winTitle) {
                adbPorts := adbPort
                matchedFolder := folder
            }
        }
    }

    ; Host-bridge mode: MuMu serves adb on the bridged IP/port, reported by MuMuManager for a running VM.
    if (matchedFolder != "" && RegExMatch(matchedFolder, "-(\d+)$", idx)) {
        info := InjectCaptureOutput(MuMuManagerCommandLine("info -v " . idx1))
        if (RegExMatch(info, """adb_host_ip""\s*:\s*""([^""]+)""", ipM) && RegExMatch(info, """adb_port""\s*:\s*""?(\d+)""?", portM)) {
            adbHost := ipM1
            ; Bridge mode: MuMu still reports the NAT port, but adb listens on 5555 on the bridged IP.
            adbPorts := (adbHost = "127.0.0.1" || adbHost = "localhost") ? portM1 : 5555
        }
    }
}

MuMuManagerCommandLine(args) {
    global mumuFolder
    managerPath := mumuFolder . "\shell\MuMuManager.exe"
    if (!FileExist(managerPath))
        managerPath := mumuFolder . "\nx_main\MuMuManager.exe"
    return """" . managerPath . """ " . args
}

InjectCaptureOutput(command) {
    try {
        exec := ComObjCreate("WScript.Shell").Exec(A_ComSpec . " /c " . command)
        return exec.StdOut.ReadAll()
    } catch {
        return ""
    }
}

RunAdbRootCommand(shellCommand) {
    global adbPath, adbPorts, adbHost
    q := Chr(34)
    sq := Chr(39)
    device := adbHost . ":" . adbPorts

    ; Prefer adb root shell. Nested su/sh -c hangs on MuMu Android 15.
    rootShellCommand := q . adbPath . q . " -s " . device . " shell " . sq . shellCommand . sq
    RunWait, %rootShellCommand%,, Hide
    if (ErrorLevel = 0)
        return 1

    suCommand := q . adbPath . q . " -s " . device . " shell su -c " . sq . shellCommand . sq
    RunWait, %suCommand%,, Hide
    if (ErrorLevel = 0)
        return 1

    nonRootCommand := q . adbPath . q . " -s " . device . " shell " . q . shellCommand . q
    RunWait, %nonRootCommand%,, Hide
    return (ErrorLevel = 0)
}

RunAdbPush(localPath, remotePath) {
    global adbPath, adbPorts, adbHost
    pushCommand := Chr(34) . adbPath . Chr(34) . " -s " . adbHost . ":" . adbPorts . " push " . Chr(34) . localPath . Chr(34) . " " . remotePath
    RunWait, %pushCommand%,, Hide
    return (ErrorLevel = 0)
}

ShowInjectStepError(stepName) {
    MsgBox, 16, , Inject failed at step:`n%stepName%
}

SetInjectUiBusy(isBusy) {
    global headless, injectMutex
    if (!isBusy && injectMutex) {
        DllCall("CloseHandle", "Ptr", injectMutex)
        injectMutex := 0
    }
    if (headless)
        return

    if (isBusy) {
        GuiControl, Disable, SubmitBtn
        GuiControl, Disable, RunInstanceBtn
    } else {
        GuiControl, Enable, SubmitBtn
        GuiControl, Enable, RunInstanceBtn
    }
}

UpdateInjectUi(statusText, progressValue := "") {
    global headless
    if (headless)
        return

    GuiControl,, InjectStatusText, %statusText%
    if (progressValue != "")
        GuiControl,, InjectProgress, %progressValue%
    Sleep, 10
}

loadAccount() {
    global adbShell, adbPath, adbPorts, fileName, selectedFilePath

    static UserPreferencesPath := "/data/data/jp.pokemon.pokemontcgp/files/UserPreferences/v1/"
    static UserPreferences := ["BattleUserPrefs"
        ,"FeedUserPrefs"
        ,"FilterConditionUserPrefs"
        ,"HomeBattleMenuUserPrefs"
        ,"MissionUserPrefs"
        ,"NotificationUserPrefs"
        ,"PackUserPrefs"
        ,"PvPBattleResumeUserPrefs"
        ,"RankMatchPvEResumeUserPrefs"
        ,"RankMatchUserPrefs"
        ,"SoloBattleResumeUserPrefs"
        ,"SortConditionUserPrefs"]

    UpdateInjectUi("Stopping app...", 50)
    if !RunAdbRootCommand("am force-stop jp.pokemon.pokemontcgp") {
        ShowInjectStepError("am force-stop")
        return 0
    }
    Sleep, 200

    ; Clear app data to ensure no previous account information remains
    UpdateInjectUi("Clearing old account...", 58)
    if !RunAdbRootCommand("rm -f /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml") {
        ShowInjectStepError("remove deviceAccount xml")
        return 0
    }
    Sleep, 200

    Loop, % UserPreferences.MaxIndex() {
        if !RunAdbRootCommand("rm -f " . UserPreferencesPath . UserPreferences[A_Index]) {
            ShowInjectStepError("clear user preferences")
            return 0
        }
        Sleep, 200
    }

    loadDir := selectedFilePath
    if (loadDir = "")
        loadDir := A_ScriptDir . "\" . fileName . ".xml"
    else {
        ; Don't append .xml if the path already ends with it
        SplitPath, loadDir, , , fileExt
        if (fileExt != "xml")
            loadDir := loadDir . ".xml"
    }

    ; Make sure the file exists before trying to push it
    if (!FileExist(loadDir)) {
        MsgBox, 16, Error, Cannot find the XML file: %loadDir%
        return 0
    }

    ; Push the file to the device with better error handling
    UpdateInjectUi("Uploading XML...", 68)
    if !RunAdbPush(loadDir, "/sdcard/deviceAccount.xml") {
        ShowInjectStepError("push deviceAccount xml")
        return 0
    }
    Sleep, 150

    ; Create the shared_prefs directory if it doesn't exist
    UpdateInjectUi("Applying account on device...", 74)
    if !RunAdbRootCommand("mkdir -p /data/data/jp.pokemon.pokemontcgp/shared_prefs") {
        ShowInjectStepError("create shared_prefs")
        return 0
    }
    Sleep, 100

    ; Copy the file with proper permissions
    if !RunAdbRootCommand("cp /sdcard/deviceAccount.xml /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml") {
        ShowInjectStepError("copy deviceAccount xml")
        return 0
    }
    Sleep, 100

    ; Set proper permissions and ownership (combined commands with shorter delay)
    if !RunAdbRootCommand("chmod 664 /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml && chown system:system /data/data/jp.pokemon.pokemontcgp/shared_prefs/deviceAccount:.xml") {
        ShowInjectStepError("chmod/chown deviceAccount xml")
        return 0
    }
    Sleep, 200

    ; Clean up and launch app (reduced delay between operations)
    if !RunAdbRootCommand("rm -f /sdcard/deviceAccount.xml") {
        ShowInjectStepError("cleanup temp xml")
        return 0
    }

    ; Clean up ptcgpb data before launching the app.
    RunAdbRootCommand("rm -f /data/data/jp.pokemon.pokemontcgp/files/UserPreferences/v1/MissionUserPrefs")
    UpdateInjectUi("Cleaning up account data...", 78)
    if (!StartInjectPtcgpbCleanup())
        UpdateInjectUi("Cleanup skipped or failed; launching game...", 80)
    ; Launch the app (same activity/flags as Scripts\Include\ADB.ahk startPTCGPApp)
    UpdateInjectUi("Launching game...", 80)
    if !RunAdbRootCommand("am start -W -n jp.pokemon.pokemontcgp/com.unity3d.player.UnityPlayerActivity -f 0x10018000") {
        Sleep, 100
        if !RunAdbRootCommand("am start -n jp.pokemon.pokemontcgp/com.unity3d.player.UnityPlayerActivity -f 0x20000000") {
            ShowInjectStepError("start Pokemon TCG Pocket")
            return 0
        }
    }

    return 1
}

StartInjectPtcgpbCleanup() {
    UpdateInjectUi("Checking ptcgpb helper...", 78)
    if (!EnsureInjectPtcgpbHelperInstalled()) {
        UpdateInjectUi("Could not install ptcgpb helper; continuing...", 80)
        return false
    }

    if (!RunAdbRootCommand("/data/ptcgp/ptcgpb cleanup")) {
        UpdateInjectUi("ptcgpb cleanup failed; continuing...", 80)
        return false
    }
    return true
}

EnsureInjectPtcgpbHelperInstalled() {
    global adbPath, adbPorts, adbHost

    remotePath := "/data/ptcgp/ptcgpb"
    minHelperSize := 2500000
    safeScriptName := RegExReplace(A_ScriptName, "[^A-Za-z0-9_.-]", "_")
    remoteTmpPath := "/data/ptcgp/ptcgpb." . safeScriptName . ".tmp"
    sdcardTmpPath := "/sdcard/ptcgpb-helper." . safeScriptName . ".tmp"
    localPath := A_Temp . "\ptcgpb-helper-android." . safeScriptName
    helperUrl := "https://leanny.github.io/ptcgpb-helper/ptcgpb-helper-android"

    UpdateInjectUi("Checking ptcgpb helper...", 78)
    RunAdbRootCommand("mkdir -p /data/ptcgp")
    remoteSize := RunAdbShellOutput("if [ -x " . remotePath . " ]; then wc -c < " . remotePath . "; else echo 0; fi")
    remoteSize := RegExReplace(Trim(StrReplace(remoteSize, "`r"), "`n`t "), "[^\d]")
    if (remoteSize >= minHelperSize)
        return true

    if (remoteSize > 0)
        RunAdbRootCommand("rm -f " . remotePath)

    UpdateInjectUi("Downloading ptcgpb helper...", 78)
    if (!DownloadInjectPtcgpbHelper(helperUrl, localPath))
        return false

    FileGetSize, helperSize, %localPath%
    if (helperSize < minHelperSize)
        return false

    if (!RunAdbPush(localPath, sdcardTmpPath))
        return false

    UpdateInjectUi("Installing ptcgpb helper...", 78)
    installCommand := "cp -f " . sdcardTmpPath . " " . remoteTmpPath
        . " && mv -f " . remoteTmpPath . " " . remotePath
        . " && chmod 777 " . remotePath
        . " && rm -f " . sdcardTmpPath
    if (!RunAdbRootCommand(installCommand))
        return false

    remoteSize := RunAdbShellOutput("if [ -x " . remotePath . " ]; then wc -c < " . remotePath . "; else echo 0; fi")
    remoteSize := RegExReplace(Trim(StrReplace(remoteSize, "`r"), "`n`t "), "[^\d]")
    return (remoteSize >= minHelperSize)
}

RunAdbShellOutput(shellCommand) {
    global adbPath, adbPorts, adbHost
    command := """" . adbPath . """ -s " . adbHost . ":" . adbPorts . " shell " . Chr(34) . shellCommand . Chr(34)
    try {
        shell := ComObjCreate("WScript.Shell")
        process := shell.Exec(command)
        return process.StdOut.ReadAll()
    } catch e {
        return ""
    }
}

DownloadInjectPtcgpbHelper(url, localPath) {
    proxyEnabled := 0
    proxyServer := ""
    try {
        RegRead, proxyEnabled, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyEnable
        RegRead, proxyServer, HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Internet Settings, ProxyServer
    } catch {
        proxyEnabled := 0
        proxyServer := ""
    }
    try {
        request := ComObjCreate("WinHttp.WinHttpRequest.5.1")
        if (proxyEnabled && proxyServer != "")
            request.SetProxy(2, proxyServer)
        request.SetTimeouts(10000, 10000, 30000, 120000)
        request.Open("GET", url, false)
        request.Send()
        if (request.Status != 200)
            return false

        if (FileExist(localPath))
            FileDelete, %localPath%
        stream := ComObjCreate("ADODB.Stream")
        stream.Type := 1
        stream.Open()
        stream.Write(request.ResponseBody)
        stream.SaveToFile(localPath, 2)
        stream.Close()
        return FileExist(localPath)
    } catch e {
        return false
    }
}

; New function to get instance list
GetInstanceList(baseFolder) {
    instanceList := ""
    mumuFolder := MuMuResolveFolder(baseFolder)

    ; Loop through all VM directories
    Loop, Files, %mumuFolder%\vms\*, D
    {
        folder := A_LoopFileFullPath
        displayName := GetVmDisplayName(folder)

        if (displayName != "") {
            if (instanceList != "")
                instanceList .= "|"
            instanceList .= displayName
        }
    }

    return instanceList
}

FriendListHasId(list, id) {
    if (!IsObject(list) || !list.MaxIndex())
        return false
    Loop, % list.MaxIndex()
    {
        if (list[A_Index] = id)
            return true
    }
    return false
}

SaveInjectFriendIniSettings() {
    global winTitle, fileName, folderPath, selectedFilePath, sendFriendRequestAfterInject, settingsIniFriend
    IniWrite, %winTitle%, %injectIniPath%, UserSettings, winTitle
    IniWrite, %fileName%, %injectIniPath%, UserSettings, fileName
    IniWrite, %folderPath%, %settingsIniFriend%, ToolsAndSystem, folderPath
    IniWrite, %selectedFilePath%, %injectIniPath%, UserSettings, selectedFilePath
    IniWrite, %sendFriendRequestAfterInject%, %injectIniPath%, UserSettings, sendFriendRequestAfterInject
    favoriteCsv := FavoriteFriendIdsToCsv()
    labelsPipe := FavoriteFriendLabelsToPipe()
    selectedCsv := InjectSelectedFriendIdsToCsv()
    resolvedList := BuildResolvedFriendRequestList(selectedCsv)
    IniWrite, %favoriteCsv%, %injectIniPath%, UserSettings, favoriteFriendIDs
    IniWrite, %labelsPipe%, %injectIniPath%, UserSettings, favoriteFriendLabels
    IniWrite, %selectedCsv%, %injectIniPath%, UserSettings, injectSelectedFriendIDs
    IniWrite, %selectedCsv%, %injectIniPath%, UserSettings, injectExtraFriendIDs
    IniWrite, %resolvedList%, %injectIniPath%, UserSettings, injectFriendRequestIds
}

LoadInjectFavoriteGuiState(favoriteIdsCsv, favoriteLabelsPipe, selectedIdsCsv) {
    global favPick1, favPick2, favPick3, favPick4, favPick5, favPick6, favPick7, favPick8, favPick9, favPick10
    global favId1, favId2, favId3, favId4, favId5, favId6, favId7, favId8, favId9, favId10
    global favLabel1, favLabel2, favLabel3, favLabel4, favLabel5, favLabel6, favLabel7, favLabel8, favLabel9, favLabel10

    ids := ParseInjectFriendCsvToArray(favoriteIdsCsv)
    labels := ParseInjectFriendLabelsPipe(favoriteLabelsPipe)
    selected := ParseInjectFriendCsvToArray(selectedIdsCsv)
    selectedHasAny := selected.MaxIndex() ? true : false

    Loop, 10 {
        id := ids[A_Index] ? ids[A_Index] : ""
        label := labels[A_Index] ? labels[A_Index] : ""
        idVar := "favId" . A_Index
        labelVar := "favLabel" . A_Index
        pickVar := "favPick" . A_Index
        %idVar% := id
        %labelVar% := label
        pick := 0
        if (id != "") {
            if (!selectedHasAny || FriendListHasId(selected, id))
                pick := 1
        }
        %pickVar% := pick
    }
}

ParseInjectFriendCsvToArray(rawCsv) {
    arr := []
    cleaned := RegExReplace(rawCsv, "[\r\n]+", ",")
    cleaned := RegExReplace(cleaned, "\|+", ",")
    cleaned := RegExReplace(cleaned, "[\t; ]+", ",")
    Loop {
        if (!InStr(cleaned, ",,"))
            break
        StringReplace, cleaned, cleaned, `,,`,, All
    }
    cleaned := Trim(cleaned, " `t,")
    Loop, Parse, cleaned, `,
    {
        id := Trim(A_LoopField)
        if (id = "")
            continue
        arr.Push(id)
    }
    return arr
}

ParseInjectFriendLabelsPipe(rawPipe) {
    arr := []
    Loop, Parse, rawPipe, |
    {
        arr.Push(Trim(A_LoopField))
    }
    return arr
}

FavoriteFriendIdsToCsv() {
    global favId1, favId2, favId3, favId4, favId5, favId6, favId7, favId8, favId9, favId10
    arr := [Trim(favId1), Trim(favId2), Trim(favId3), Trim(favId4), Trim(favId5), Trim(favId6), Trim(favId7), Trim(favId8), Trim(favId9), Trim(favId10)]
    out := ""
    Loop % arr.MaxIndex() {
        val := NormalizeInjectFriendEditValue(arr[A_Index], "16-digit Friend ID")
        if (val = "")
            continue
        if (out != "")
            out .= ","
        out .= val
    }
    return out
}

FavoriteFriendLabelsToPipe() {
    global favLabel1, favLabel2, favLabel3, favLabel4, favLabel5, favLabel6, favLabel7, favLabel8, favLabel9, favLabel10
    global favId1, favId2, favId3, favId4, favId5, favId6, favId7, favId8, favId9, favId10
    labels := [Trim(favLabel1), Trim(favLabel2), Trim(favLabel3), Trim(favLabel4), Trim(favLabel5), Trim(favLabel6), Trim(favLabel7), Trim(favLabel8), Trim(favLabel9), Trim(favLabel10)]
    ids := [Trim(favId1), Trim(favId2), Trim(favId3), Trim(favId4), Trim(favId5), Trim(favId6), Trim(favId7), Trim(favId8), Trim(favId9), Trim(favId10)]
    out := ""
    Loop % ids.MaxIndex() {
        id := NormalizeInjectFriendEditValue(ids[A_Index], "16-digit Friend ID")
        if (id = "")
            continue
        label := NormalizeInjectFriendEditValue(labels[A_Index], "Name")
        label := StrReplace(label, "|", " ")
        if (out != "")
            out .= "|"
        out .= label
    }
    return out
}

InjectSelectedFriendIdsToCsv() {
    global FavPick1, FavPick2, FavPick3, FavPick4, FavPick5, FavPick6, FavPick7, FavPick8, FavPick9, FavPick10
    global FavId1, FavId2, FavId3, FavId4, FavId5, FavId6, FavId7, FavId8, FavId9, FavId10
    out := ""
    Loop, 10 {
        pickVar := "FavPick" . A_Index
        idVar := "FavId" . A_Index
        if (!%pickVar%)
            continue
        id := NormalizeInjectFriendEditValue(Trim(%idVar%), "16-digit Friend ID")
        if (id = "")
            continue
        if (out != "")
            out .= ","
        out .= id
    }
    return out
}

ValidateInjectFavoriteFriends() {
    global FavId1, FavId2, FavId3, FavId4, FavId5, FavId6, FavId7, FavId8, FavId9, FavId10
    Loop, 10 {
        idVar := "FavId" . A_Index
        v := NormalizeInjectFriendEditValue(Trim(%idVar%), "16-digit Friend ID")
        if (v = "")
            continue
        if (!RegExMatch(v, "^\d{16}$")) {
            MsgBox, 48, Friends, Friend row %A_Index% must contain exactly 16 digits (numbers only).
            return false
        }
    }
    return true
}

BuildResolvedFriendRequestList(selectedCsv) {
    list := []
    cleaned := RegExReplace(selectedCsv, "[\r\n]+", ",")
    cleaned := RegExReplace(cleaned, "\|+", ",")
    cleaned := RegExReplace(cleaned, "[\t; ]+", ",")
    Loop {
        if (!InStr(cleaned, ",,"))
            break
        StringReplace, cleaned, cleaned, `,,`,, All
    }
    cleaned := Trim(cleaned, " `t,")
    Loop, Parse, cleaned, `,
    {
        id := Trim(A_LoopField)
        if (!RegExMatch(id, "^\d{16}$"))
            continue
        if (!FriendListHasId(list, id))
            list.Push(id)
    }
    out := ""
    maxN := list.MaxIndex() ? list.MaxIndex() : 0
    if (maxN > 10)
        maxN := 10
    Loop, %maxN% {
        if (out != "")
            out .= ","
        out .= list[A_Index]
    }
    return out
}

FriendRequestResolvedCount(selectedCsv) {
    resolved := BuildResolvedFriendRequestList(selectedCsv)
    if (resolved = "")
        return 0
    list := ParseInjectFriendCsvToArray(resolved)
    return list.MaxIndex() ? list.MaxIndex() : 0
}

; Refresh button handler
RefreshInstances:
    refreshedList := GetInstanceList(folderPath)
    GuiControl,, winTitle, |%refreshedList%
return

RunInstance:
    if (injectInProgress)
        return
    injectInProgress := 1
    SetInjectUiBusy(true)
    UpdateInjectUi("Starting selected instance...", 12)
    Gui, Submit, NoHide
    if (!ValidateInjectFavoriteFriends()) {
        SetInjectUiBusy(false)
        injectInProgress := 0
        return
    }
    SaveInjectFriendIniSettings()
    mumuFolder := MuMuResolveFolder(folderPath)
    ; Find the instance number matching the selected name
    instanceNum := ""
    Loop, Files, %mumuFolder%\vms\*, D
    {
        folder := A_LoopFileFullPath
        displayName := GetVmDisplayName(folder)
        if (displayName = winTitle) {
            RegExMatch(folder, "[^-]+$", instanceNum)
            break
        }
    }
    if (instanceNum != "") {
        mumuExe := mumuFolder . "\shell\MuMuPlayer.exe"
        if !FileExist(mumuExe)
            mumuExe := mumuFolder . "\nx_main\MuMuNxMain.exe"
        if FileExist(mumuExe) {
            Run, "%mumuExe%" -v "%instanceNum%"
            UpdateInjectUi("Instance launch command sent.", 100)
        } else {
            MsgBox, 16, Error, Could not find MuMuPlayer.exe at %mumuExe%
            UpdateInjectUi("Could not find MuMu executable.", 0)
        }
    }
    else {
        MsgBox, 16, Error, Could not find instance number for %winTitle%
        UpdateInjectUi("Selected instance not found in folder.", 0)
    }
    SetInjectUiBusy(false)
    injectInProgress := 0
return
